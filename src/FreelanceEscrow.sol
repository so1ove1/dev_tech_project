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

    error OrderNotFound();
    error WrongState();
    error Unauthorized();
    error InvalidSupport();
    error EmptyText();
    error InvalidDeadline();
    error InvalidAmount();
    error ReviewNotEnded();
    error NothingToWithdraw();
    error TransferFailed();
    error ReentrantCall();
    error SupportCannotTrade();
    error CannotTakeOwnOrder();

    event OrderCreated(uint256 indexed orderId, address indexed actor, uint256 amount);
    event OrderTaken(uint256 indexed orderId, address indexed actor);
    event ResultSubmitted(uint256 indexed orderId, address indexed actor, uint256 version);
    event WorkAccepted(uint256 indexed orderId, address indexed actor, uint256 amount);
    event PaymentClaimed(uint256 indexed orderId, address indexed actor, uint256 amount);
    event Withdrawn(address indexed actor, uint256 amount);

    uint256 public constant REVIEW_PERIOD = 72 hours;
    address public immutable support;
    uint256 public orderCount;
    mapping(address => uint256) public credits;
    mapping(uint256 => Order) private orders;
    mapping(uint256 => Submission[]) private submissions;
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

    function canClaim(uint256 id) external view returns (bool) {
        Order storage order = findOrder(id);
        return order.state == State.Review && block.timestamp >= order.reviewEnd;
    }

    function findOrder(uint256 id) private view returns (Order storage) {
        if (id == 0 || id > orderCount) revert OrderNotFound();
        return orders[id];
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
