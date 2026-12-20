// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Test} from "forge-std/Test.sol";
import {FreelanceEscrow} from "../../src/FreelanceEscrow.sol";

abstract contract Base is Test {
    FreelanceEscrow internal app;
    address internal client = address(0x1000);
    address internal worker = address(0x2000);
    address internal support = address(0x3000);
    address internal stranger = address(0x4000);

    function setUp() public {
        app = new FreelanceEscrow(support);
        vm.deal(client, 100 ether);
    }

    function createOrder() internal returns (uint256 id) {
        vm.prank(client);
        return app.createOrder{value: 10 ether}("Site", "Form works", block.timestamp + 1 days);
    }

    function createOtherOrder() internal returns (uint256 id) {
        vm.deal(stranger, 7 ether);
        vm.prank(stranger);
        return app.createOrder{value: 7 ether}("Logo", "SVG file", block.timestamp + 1 days);
    }

    function createWorkingOrder() internal returns (uint256 id) {
        id = createOrder();
        vm.prank(worker);
        app.takeOrder(id);
    }

    function createReviewOrder() internal returns (uint256 id) {
        id = createWorkingOrder();
        vm.prank(worker);
        app.submitResult(id, "https://example.org/v1");
    }

    function createRevisionRequest() internal returns (uint256 id) {
        id = createReviewOrder();
        vm.prank(client);
        app.requestRevision(id, "Form fails");
    }

    function createRevisingOrder() internal returns (uint256 id) {
        id = createRevisionRequest();
        vm.prank(worker);
        app.acceptRevision(id);
    }

    function createDisputedOrder() internal returns (uint256 id) {
        id = createWorkingOrder();
        vm.prank(client);
        app.openDispute(id, "Scope disagreement");
    }
}
