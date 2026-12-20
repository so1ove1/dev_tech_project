// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Base} from "./utils/Base.sol";
import {RejectingReceiver} from "./utils/RejectingReceiver.sol";
import {ReentrantReceiver} from "./utils/ReentrantReceiver.sol";
import {FreelanceEscrow} from "../src/FreelanceEscrow.sol";

contract PaymentTest is Base {
    function testAcceptAndWithdraw() public {
        uint256 workEnd = block.timestamp + 1 days;
        vm.prank(client);
        uint256 id = app.createOrder{value: 10 ether}("Site", "Form works", workEnd);
        vm.prank(worker);
        app.takeOrder(id);
        vm.prank(worker);
        app.submitResult(id, "https://example.org/v1");
        vm.prank(client);
        app.acceptWork(id);

        assertEq(app.credits(worker), 10 ether);
        uint256 balance = worker.balance;
        vm.prank(worker);
        app.withdraw();
        assertEq(worker.balance, balance + 10 ether);
        assertEq(app.credits(worker), 0);
    }

    function testAcceptWhileAwaitingResponseRemovesClaims() public {
        uint256 id = createRevisionRequest();
        vm.prank(client);
        app.acceptWork(id);
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Completed));
        assertEq(app.credits(worker), 10 ether);
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.acceptRevision(id);
    }

    function testAcceptWhileRevisingRemovesClaims() public {
        uint256 id = createRevisingOrder();
        vm.prank(client);
        app.acceptWork(id);
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Completed));
        assertEq(app.credits(worker), 10 ether);
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.submitResult(id, "late");
    }

    function testAcceptRejectsWorkingDisputedAndForeignActor() public {
        uint256 id = createWorkingOrder();
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.acceptWork(id);
        vm.prank(worker);
        app.submitResult(id, "link");
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.acceptWork(id);
        vm.prank(client);
        app.openDispute(id, "problem");
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.acceptWork(id);
    }

    function testClaimBlockedBeforeDeadlineAndAccruedAtDeadline() public {
        uint256 id = createReviewOrder();
        uint256 end = app.getOrder(id).reviewEnd;
        vm.warp(end - 1);
        assertFalse(app.canClaim(id));
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.ReviewNotEnded.selector);
        app.claimPayment(id);
        assertEq(app.getOrder(id).reserve, 10 ether);

        vm.warp(end);
        assertTrue(app.canClaim(id));
        vm.prank(worker);
        app.claimPayment(id);
        FreelanceEscrow.Order memory order = app.getOrder(id);
        assertEq(uint256(order.state), uint256(FreelanceEscrow.State.Completed));
        assertEq(order.reserve, 0);
        assertEq(app.credits(worker), 10 ether);
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.claimPayment(id);
    }

    function testLateClaimAddsToEarlierCreditUntilWithdrawal() public {
        uint256 first = createReviewOrder();
        vm.prank(client);
        app.acceptWork(first);
        uint256 second = createReviewOrder();
        vm.warp(app.getOrder(second).reviewEnd + 1);
        uint256 balance = worker.balance;
        vm.prank(worker);
        app.claimPayment(second);
        assertEq(worker.balance, balance);
        assertEq(app.credits(worker), 20 ether);
        vm.prank(worker);
        app.withdraw();
        assertEq(worker.balance, balance + 20 ether);
        assertEq(app.credits(worker), 0);
        assertEq(address(app).balance, 0);
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.NothingToWithdraw.selector);
        app.withdraw();
    }

    function testClaimBlockedWhileAwaitingResponse() public {
        uint256 id = createRevisionRequest();
        vm.warp(app.getOrder(id).reviewEnd + 1);
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.claimPayment(id);
        assertFalse(app.canClaim(id));
        assertEq(app.getOrder(id).reserve, 10 ether);
    }

    function testClaimBlockedWhileRevising() public {
        uint256 id = createRevisingOrder();
        vm.warp(app.getOrder(id).reviewEnd + 1);
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.claimPayment(id);
        assertFalse(app.canClaim(id));
        assertEq(app.getOrder(id).reserve, 10 ether);
    }

    function testClaimBlockedByDisputeRegardlessOfTime() public {
        uint256 id = createReviewOrder();
        vm.prank(client);
        app.openDispute(id, "problem");
        vm.warp(app.getOrder(id).reviewEnd + 1);
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.claimPayment(id);
        assertFalse(app.canClaim(id));
        assertEq(app.getOrder(id).reserve, 10 ether);
    }

    function testForeignClaimCannotTakePayment() public {
        uint256 id = createReviewOrder();
        vm.warp(app.getOrder(id).reviewEnd);
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.claimPayment(id);
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.NothingToWithdraw.selector);
        app.withdraw();
        assertEq(app.getOrder(id).reserve, 10 ether);
    }

    function testClaimCreditsReceiverAndFailedWithdrawalCanBeRetried() public {
        RejectingReceiver receiver = new RejectingReceiver(app);
        uint256 id = createOrder();
        receiver.takeOrder(id);
        receiver.submitResult(id);
        uint256 other = createOtherOrder();
        vm.warp(app.getOrder(id).reviewEnd);
        receiver.claimPayment(id);
        assertEq(address(receiver).balance, 0);
        vm.expectRevert(FreelanceEscrow.TransferFailed.selector);
        receiver.withdraw();
        assertEq(app.credits(address(receiver)), 10 ether);
        assertEq(app.getOrder(other).reserve, 7 ether);
        assertEq(address(app).balance, 17 ether);
        receiver.setReject(false);
        receiver.withdraw();
        assertEq(address(receiver).balance, 10 ether);
        assertEq(app.credits(address(receiver)), 0);
        assertEq(address(app).balance, 7 ether);
    }

    function testReentryCannotDoubleWithdrawOrConsumeOtherReserve() public {
        ReentrantReceiver receiver = new ReentrantReceiver(app);
        uint256 id = createOrder();
        receiver.takeOrder(id);
        receiver.submitResult(id);
        uint256 other = createOtherOrder();
        vm.prank(client);
        app.acceptWork(id);
        receiver.withdraw();
        assertEq(receiver.blocked(), true);
        assertEq(address(receiver).balance, 10 ether);
        assertEq(app.credits(address(receiver)), 0);
        assertEq(app.getOrder(other).reserve, 7 ether);
        assertEq(address(app).balance, 7 ether);
    }
}
