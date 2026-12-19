// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Base} from "./utils/Base.sol";
import {FreelanceEscrow} from "../src/FreelanceEscrow.sol";

contract OrderTest is Base {
    function testCreateKeepsConditionsAndFullReserve() public {
        uint256 id = createOrder();
        FreelanceEscrow.Order memory order = app.getOrder(id);
        assertEq(id, 1);
        assertEq(order.client, client);
        assertEq(order.freelancer, address(0));
        assertEq(order.amount, 10 ether);
        assertEq(order.reserve, 10 ether);
        assertEq(order.workEnd, block.timestamp + 1 days);
        assertEq(order.description, "Site");
        assertEq(order.expectedResult, "Form works");
        assertEq(uint256(order.state), uint256(FreelanceEscrow.State.Open));
        assertEq(address(app).balance, 10 ether);
    }

    function testCreateRejectsMissingInputsAndSupport() public {
        vm.expectRevert(FreelanceEscrow.InvalidSupport.selector);
        new FreelanceEscrow(address(0));
        vm.expectRevert(FreelanceEscrow.InvalidAmount.selector);
        app.createOrder("A", "B", block.timestamp + 1);
        vm.deal(address(this), 10 ether);
        vm.expectRevert(FreelanceEscrow.EmptyText.selector);
        app.createOrder{value: 1}("", "B", block.timestamp + 1);
        vm.expectRevert(FreelanceEscrow.EmptyText.selector);
        app.createOrder{value: 1}("A", "", block.timestamp + 1);
        vm.expectRevert(FreelanceEscrow.InvalidDeadline.selector);
        app.createOrder{value: 1}("A", "B", block.timestamp);
        vm.deal(support, 1 ether);
        vm.prank(support);
        vm.expectRevert(FreelanceEscrow.SupportCannotTrade.selector);
        app.createOrder{value: 1}("A", "B", block.timestamp + 1);
        assertEq(app.orderCount(), 0);
    }

    function testTakeOnceRejectsOwnOrderAndSupport() public {
        uint256 id = createOrder();
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.CannotTakeOwnOrder.selector);
        app.takeOrder(id);
        vm.prank(support);
        vm.expectRevert(FreelanceEscrow.SupportCannotTrade.selector);
        app.takeOrder(id);
        vm.prank(worker);
        app.takeOrder(id);
        assertEq(app.getOrder(id).freelancer, worker);
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Working));
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.takeOrder(id);
        assertEq(app.getOrder(id).reserve, 10 ether);
    }

    function testCancelCreditsOnlyClientAndOnlyWhileOpen() public {
        uint256 id = createOrder();
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.cancelOrder(id);
        vm.prank(client);
        app.cancelOrder(id);
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Cancelled));
        assertEq(app.getOrder(id).reserve, 0);
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.cancelOrder(id);
        uint256 next = createWorkingOrder();
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.cancelOrder(next);
        assertEq(app.credits(client), 10 ether);
        uint256 balance = client.balance;
        vm.prank(client);
        app.withdraw();
        assertEq(client.balance, balance + 10 ether);
        assertEq(app.getOrder(next).reserve, 10 ether);
    }

    function testLateSubmissionStartsFullReview() public {
        uint256 id = createWorkingOrder();
        uint256 submittedAt = app.getOrder(id).workEnd + 1;
        vm.warp(submittedAt);
        vm.prank(worker);
        app.submitResult(id, "https://example.org/v1");
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Review));
        assertEq(app.getOrder(id).reviewEnd, submittedAt + 72 hours);
        assertEq(app.getSubmissions(id).length, 1);
        assertEq(app.getSubmissions(id)[0].submittedAt, submittedAt);
        assertEq(address(app).balance, 10 ether);
    }

    function testSubmitRejectsForeignAccountEmptyLinkAndReplacement() public {
        uint256 id = createWorkingOrder();
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.submitResult(id, "link");
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.EmptyText.selector);
        app.submitResult(id, "");
        vm.prank(worker);
        app.submitResult(id, "first");
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.submitResult(id, "second");
        assertEq(app.getSubmissions(id).length, 1);
    }

    function testMissingOrderIsRejected() public {
        vm.expectRevert(FreelanceEscrow.OrderNotFound.selector);
        app.getOrder(0);
        vm.expectRevert(FreelanceEscrow.OrderNotFound.selector);
        app.getOrder(1);
    }
}
