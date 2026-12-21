// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {FreelanceEscrow} from "../../src/FreelanceEscrow.sol";

contract ReentrantReceiver {
    FreelanceEscrow private immutable app;
    bool public blocked;

    constructor(FreelanceEscrow escrow) {
        app = escrow;
    }

    function takeOrder(uint256 id) external {
        app.takeOrder(id);
    }

    function submitResult(uint256 id) external {
        app.submitResult(id, "https://example.org/result");
    }

    function withdraw() external {
        app.withdraw();
    }

    receive() external payable {
        try app.withdraw() {}
        catch {
            blocked = true;
        }
    }
}
