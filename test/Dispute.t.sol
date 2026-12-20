// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Base} from "./utils/Base.sol";
import {FreelanceEscrow} from "../src/FreelanceEscrow.sol";

contract DisputeTest is Base {
    function testReviewDisputeOneSecondBeforeDeadline() public {
        uint256 id = createReviewOrder();
        vm.warp(app.getOrder(id).reviewEnd - 1);
        vm.prank(client);
        app.openDispute(id, "problem");
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Disputed));
    }

    function testReviewDisputeAtAndAfterDeadline() public {
        uint256 id = createReviewOrder();
        uint256 end = app.getOrder(id).reviewEnd;
        vm.warp(end);
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.ReviewEnded.selector);
        app.openDispute(id, "problem");

        vm.warp(end + 1);
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.ReviewEnded.selector);
        app.openDispute(id, "problem");
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Review));
    }

    function testDisputeBlocksLateResponse() public {
        uint256 id = createRevisionRequest();
        vm.warp(app.getOrder(id).responseEnd + 1);
        vm.prank(client);
        app.openDispute(id, "No progress");
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.acceptRevision(id);
        assertEq(app.getOrder(id).reserve, 10 ether);
        assertEq(app.credits(client), 0);
    }

    function testDisputeBlocksLateResubmission() public {
        uint256 id = createRevisingOrder();
        vm.warp(app.getOrder(id).revisionEnd + 1);
        vm.prank(client);
        app.openDispute(id, "No progress");
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.submitResult(id, "late");
        assertEq(app.getOrder(id).reserve, 10 ether);
        assertEq(app.credits(worker), 0);
    }

    function testStatementsKeepAuthorsAndOnlyPartiesMayAppend() public {
        uint256 id = createDisputedOrder();
        vm.prank(client);
        app.addStatement(id, "client evidence");
        vm.prank(worker);
        app.addStatement(id, "worker evidence");
        FreelanceEscrow.Statement[] memory list = app.getStatements(id);
        assertEq(list.length, 2);
        assertEq(list[0].author, client);
        assertEq(list[1].author, worker);
        assertEq(list[0].text, "client evidence");
        assertEq(list[1].text, "worker evidence");
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.addStatement(id, "x");
        vm.prank(support);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.addStatement(id, "x");
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.EmptyText.selector);
        app.addStatement(id, "");
        vm.prank(support);
        app.resolveDispute(id, 3 ether, "decision");
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.addStatement(id, "x");
    }

    function testResolutionRefundsEverythingToClient() public {
        uint256 id = createDisputedOrder();
        vm.prank(support);
        app.resolveDispute(id, 0, "Full refund");

        assertEq(app.credits(worker), 0);
        assertEq(app.credits(client), 10 ether);
        assertEq(app.getOrder(id).reserve, 0);
    }

    function testResolutionPaysEverythingToWorker() public {
        uint256 id = createDisputedOrder();
        vm.prank(support);
        app.resolveDispute(id, 10 ether, "Full payment");

        assertEq(app.credits(worker), 10 ether);
        assertEq(app.credits(client), 0);
        assertEq(app.getOrder(id).reserve, 0);
        vm.prank(support);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.resolveDispute(id, 0, "Again");
    }

    function testDisputeAndDecisionRejectForeignActorsStatesAndAmounts() public {
        uint256 id = createOrder();
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.openDispute(id, "problem");
        vm.prank(worker);
        app.takeOrder(id);
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.openDispute(id, "problem");
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.EmptyText.selector);
        app.openDispute(id, "");
        vm.prank(client);
        app.openDispute(id, "problem");
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.openDispute(id, "again");
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.resolveDispute(id, 1, "x");
        vm.prank(support);
        vm.expectRevert(FreelanceEscrow.InvalidAmount.selector);
        app.resolveDispute(id, 10 ether + 1, "x");
        vm.prank(support);
        vm.expectRevert(FreelanceEscrow.EmptyText.selector);
        app.resolveDispute(id, 0, "");
        assertEq(app.getOrder(id).reserve, 10 ether);
    }

    function testSplitOfOddAmountKeepsAnotherClientsReserve() public {
        uint256 other = createOtherOrder();
        vm.prank(client);
        uint256 id = app.createOrder{value: 11 wei}("Site", "Form works", block.timestamp + 1 days);
        vm.prank(worker);
        app.takeOrder(id);
        vm.prank(worker);
        app.openDispute(id, "Scope disagreement");
        vm.prank(support);
        app.resolveDispute(id, 5 wei, "Evidence reviewed");

        assertEq(app.getDispute(id).decision, "Evidence reviewed");
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Resolved));
        assertEq(app.getOrder(id).reserve, 0);
        assertEq(app.credits(worker), 5 wei);
        assertEq(app.credits(client), 6 wei);

        uint256 clientBalance = client.balance;
        vm.prank(client);
        app.withdraw();
        vm.prank(worker);
        app.withdraw();

        assertEq(client.balance, clientBalance + 6 wei);
        assertEq(worker.balance, 5 wei);
        assertEq(app.credits(worker), 0);
        assertEq(app.credits(client), 0);
        assertEq(app.getOrder(other).reserve, 7 ether);
        assertEq(address(app).balance, 7 ether);
    }
}
