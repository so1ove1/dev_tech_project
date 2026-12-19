// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

contract FreelanceEscrow {
    enum State {
        Open,
        Working,
        Review,
        AwaitingResponse,
        Revising,
        Disputed,
        Completed,
        Cancelled,
        Resolved
    }

    struct Order {
        address client;
        address freelancer;
        uint256 amount;
        uint256 reserve;
        State state;
        string description;
        string expectedResult;
        uint256 workEnd;
        uint256 createdAt;
        uint256 reviewEnd;
        uint256 responseEnd;
        uint256 revisionEnd;
    }

    struct Submission {
        string resultUrl;
        uint256 submittedAt;
    }

    struct Revision {
        uint256 submissionVersion;
        string issues;
        uint256 requestedAt;
        uint256 responseEnd;
        uint256 responseAt;
        bool accepted;
        string refusalReason;
        uint256 revisionEnd;
    }

    struct Dispute {
        address opener;
        string reason;
        uint256 openedAt;
        uint256 resolvedAt;
        uint256 freelancerAmount;
        string decision;
    }

    struct Statement {
        address author;
        string text;
        uint256 createdAt;
    }

    error OrderNotFound();
    error WrongState();
    error Unauthorized();
    error InvalidSupport();
    error EmptyText();
    error InvalidDeadline();
    error InvalidAmount();
    error ReviewEnded();
    error ReviewNotEnded();
    error NothingToWithdraw();
    error TransferFailed();
    error ReentrantCall();
    error SupportCannotTrade();
    error CannotTakeOwnOrder();

    event OrderCreated(uint256 indexed orderId, address indexed actor, uint256 amount);
    event OrderTaken(uint256 indexed orderId, address indexed actor);
    event OrderCancelled(uint256 indexed orderId, address indexed actor, uint256 amount);
    event ResultSubmitted(uint256 indexed orderId, address indexed actor, uint256 version);
    event WorkAccepted(uint256 indexed orderId, address indexed actor, uint256 amount);
    event PaymentClaimed(uint256 indexed orderId, address indexed actor, uint256 amount);
    event RevisionRequested(uint256 indexed orderId, address indexed actor, uint256 version);
    event RevisionAccepted(uint256 indexed orderId, address indexed actor);
    event RevisionRejected(uint256 indexed orderId, address indexed actor);
    event DisputeOpened(uint256 indexed orderId, address indexed actor);
    event StatementAdded(uint256 indexed orderId, address indexed actor);
    event DisputeResolved(
        uint256 indexed orderId, address indexed actor, uint256 freelancerAmount, uint256 clientAmount
    );
    event Withdrawn(address indexed actor, uint256 amount);

    uint256 public constant REVIEW_PERIOD = 72 hours;
    uint256 public constant RESPONSE_PERIOD = 24 hours;
    uint256 public constant REVISION_PERIOD = 72 hours;
    address public immutable support;
    uint256 public orderCount;
    mapping(address => uint256) public credits;
    mapping(uint256 => Order) private orders;
    mapping(uint256 => Submission[]) private submissions;
    mapping(uint256 => Revision[]) private revisions;
    mapping(uint256 => Dispute) private disputes;
    mapping(uint256 => Statement[]) private statements;
    bool private entered;

    constructor(address supportAddress) {
        if (supportAddress == address(0)) revert InvalidSupport();
        support = supportAddress;
    }

    function createOrder(string calldata description, string calldata expectedResult, uint256 workEnd)
        external
        payable
        returns (uint256 id)
    {
        if (msg.sender == support) revert SupportCannotTrade();
        if (msg.value == 0) revert InvalidAmount();
        if (bytes(description).length == 0) revert EmptyText();
        if (bytes(expectedResult).length == 0) revert EmptyText();
        if (workEnd <= block.timestamp) revert InvalidDeadline();
        orderCount += 1;
        id = orderCount;
        Order storage order = orders[id];
        order.client = msg.sender;
        order.state = State.Open;
        order.amount = msg.value;
        order.reserve = msg.value;
        order.description = description;
        order.expectedResult = expectedResult;
        order.workEnd = workEnd;
        order.createdAt = block.timestamp;
        emit OrderCreated(id, msg.sender, msg.value);
        return id;
    }

    function takeOrder(uint256 id) external {
        Order storage order = findOrder(id);
        if (msg.sender == support) revert SupportCannotTrade();
        if (msg.sender == order.client) revert CannotTakeOwnOrder();
        if (order.state != State.Open) revert WrongState();
        order.freelancer = msg.sender;
        order.state = State.Working;
        emit OrderTaken(id, msg.sender);
    }

    function cancelOrder(uint256 id) external {
        Order storage order = findOrder(id);
        if (msg.sender != order.client) revert Unauthorized();
        if (order.state != State.Open) revert WrongState();
        settle(order, State.Cancelled, 0);
        emit OrderCancelled(id, msg.sender, order.amount);
    }

    function submitResult(uint256 id, string calldata resultUrl) external {
        Order storage order = findOrder(id);
        if (msg.sender != order.freelancer) revert Unauthorized();
        if (order.state != State.Working && order.state != State.Revising) revert WrongState();
        if (bytes(resultUrl).length == 0) revert EmptyText();
        submissions[id].push(Submission(resultUrl, block.timestamp));
        order.reviewEnd = block.timestamp + REVIEW_PERIOD;
        order.state = State.Review;
        emit ResultSubmitted(id, msg.sender, submissions[id].length);
    }

    function acceptWork(uint256 id) external {
        Order storage order = findOrder(id);
        if (msg.sender != order.client) revert Unauthorized();
        if (order.state != State.Review && order.state != State.AwaitingResponse && order.state != State.Revising) {
            revert WrongState();
        }
        settle(order, State.Completed, order.amount);
        emit WorkAccepted(id, msg.sender, order.amount);
    }

    function claimPayment(uint256 id) external {
        Order storage order = findOrder(id);
        if (msg.sender != order.freelancer) revert Unauthorized();
        if (order.state != State.Review) revert WrongState();
        if (block.timestamp < order.reviewEnd) revert ReviewNotEnded();
        settle(order, State.Completed, order.amount);
        emit PaymentClaimed(id, msg.sender, order.amount);
    }

    function requestRevision(uint256 id, string calldata issues) external {
        Order storage order = findOrder(id);
        if (msg.sender != order.client) revert Unauthorized();
        if (order.state != State.Review) revert WrongState();
        if (block.timestamp >= order.reviewEnd) revert ReviewEnded();
        if (bytes(issues).length == 0) revert EmptyText();
        order.responseEnd = block.timestamp + RESPONSE_PERIOD;
        Revision storage revision = revisions[id].push();
        revision.submissionVersion = submissions[id].length;
        revision.issues = issues;
        revision.requestedAt = block.timestamp;
        revision.responseEnd = order.responseEnd;
        order.state = State.AwaitingResponse;
        emit RevisionRequested(id, msg.sender, revision.submissionVersion);
    }

    function acceptRevision(uint256 id) external {
        Order storage order = findOrder(id);
        if (msg.sender != order.freelancer) revert Unauthorized();
        if (order.state != State.AwaitingResponse) revert WrongState();
        order.revisionEnd = block.timestamp + REVISION_PERIOD;
        Revision storage revision = revisions[id][revisions[id].length - 1];
        revision.responseAt = block.timestamp;
        revision.accepted = true;
        revision.revisionEnd = order.revisionEnd;
        order.state = State.Revising;
        emit RevisionAccepted(id, msg.sender);
    }

    function rejectRevision(uint256 id, string calldata reason) external {
        Order storage order = findOrder(id);
        if (msg.sender != order.freelancer) revert Unauthorized();
        if (order.state != State.AwaitingResponse) revert WrongState();
        if (bytes(reason).length == 0) revert EmptyText();
        Revision storage revision = revisions[id][revisions[id].length - 1];
        revision.responseAt = block.timestamp;
        revision.refusalReason = reason;
        startDispute(id, order, reason);
        emit RevisionRejected(id, msg.sender);
    }

    function openDispute(uint256 id, string calldata reason) external {
        Order storage order = findOrder(id);
        if (msg.sender != order.client && msg.sender != order.freelancer) revert Unauthorized();
        if (order.state == State.Review) {
            if (block.timestamp >= order.reviewEnd) revert ReviewEnded();
        } else if (
            order.state != State.Working && order.state != State.AwaitingResponse && order.state != State.Revising
        ) {
            revert WrongState();
        }
        if (bytes(reason).length == 0) revert EmptyText();
        startDispute(id, order, reason);
    }

    function addStatement(uint256 id, string calldata text) external {
        Order storage order = findOrder(id);
        if (msg.sender != order.client && msg.sender != order.freelancer) revert Unauthorized();
        if (order.state != State.Disputed) revert WrongState();
        if (bytes(text).length == 0) revert EmptyText();
        statements[id].push(Statement(msg.sender, text, block.timestamp));
        emit StatementAdded(id, msg.sender);
    }

    function resolveDispute(uint256 id, uint256 freelancerAmount, string calldata decision) external {
        Order storage order = findOrder(id);
        if (msg.sender != support) revert Unauthorized();
        if (order.state != State.Disputed) revert WrongState();
        if (freelancerAmount > order.amount) revert InvalidAmount();
        if (bytes(decision).length == 0) revert EmptyText();
        Dispute storage dispute = disputes[id];
        dispute.resolvedAt = block.timestamp;
        dispute.freelancerAmount = freelancerAmount;
        dispute.decision = decision;
        settle(order, State.Resolved, freelancerAmount);
        emit DisputeResolved(id, msg.sender, freelancerAmount, order.amount - freelancerAmount);
    }

    function withdraw() external {
        if (entered) revert ReentrantCall();
        uint256 amount = credits[msg.sender];
        if (amount == 0) revert NothingToWithdraw();
        entered = true;
        credits[msg.sender] = 0;
        (bool sent,) = msg.sender.call{value: amount}("");
        if (!sent) revert TransferFailed();
        entered = false;
        emit Withdrawn(msg.sender, amount);
    }

    function getOrder(uint256 id) external view returns (Order memory) {
        return findOrder(id);
    }

    function getSubmissions(uint256 id) external view returns (Submission[] memory) {
        findOrder(id);
        return submissions[id];
    }

    function getRevisions(uint256 id) external view returns (Revision[] memory) {
        findOrder(id);
        return revisions[id];
    }

    function getDispute(uint256 id) external view returns (Dispute memory) {
        findOrder(id);
        return disputes[id];
    }

    function getStatements(uint256 id) external view returns (Statement[] memory) {
        findOrder(id);
        return statements[id];
    }

    function canClaim(uint256 id) external view returns (bool) {
        Order storage order = findOrder(id);
        return order.state == State.Review && block.timestamp >= order.reviewEnd;
    }

    function findOrder(uint256 id) private view returns (Order storage) {
        if (id == 0 || id > orderCount) revert OrderNotFound();
        return orders[id];
    }

    function startDispute(uint256 id, Order storage order, string memory reason) private {
        order.state = State.Disputed;
        Dispute storage dispute = disputes[id];
        dispute.opener = msg.sender;
        dispute.reason = reason;
        dispute.openedAt = block.timestamp;
        emit DisputeOpened(id, msg.sender);
    }

    function settle(Order storage order, State state, uint256 freelancerAmount) private {
        uint256 amount = order.reserve;
        order.reserve = 0;
        order.state = state;
        uint256 clientAmount = amount - freelancerAmount;
        if (freelancerAmount > 0) {
            credits[order.freelancer] += freelancerAmount;
        }
        if (clientAmount > 0) {
            credits[order.client] += clientAmount;
        }
    }
}
