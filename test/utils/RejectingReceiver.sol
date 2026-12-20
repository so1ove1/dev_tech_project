// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {FreelanceEscrow} from "../../src/FreelanceEscrow.sol";

contract RejectingReceiver {
    FreelanceEscrow private immutable app;
    bool public reject = true;

    constructor(FreelanceEscrow escrow) {
        app = escrow;
    }

    function takeOrder(uint256 id) external {
        app.takeOrder(id);
    }

    function submitResult(uint256 id) external {
        app.submitResult(id, "https://example.org/result");
    }

    function claimPayment(uint256 id) external {
        app.claimPayment(id);
    }

    function setReject(bool value) external {
        reject = value;
    }

    function withdraw() external {
        app.withdraw();
    }

    receive() external payable {
        if (reject) revert();
    }
}
