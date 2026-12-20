// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Base} from "./utils/Base.sol";
import {FreelanceEscrow} from "../src/FreelanceEscrow.sol";

contract RevisionTest is Base {
    function testRequestRevisionOneSecondBeforeDeadline() public {
        uint256 id = createReviewOrder();
        uint256 requestedAt = app.getOrder(id).reviewEnd - 1;
        vm.warp(requestedAt);
        vm.prank(client);
        app.requestRevision(id, "errors");
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.AwaitingResponse));
        assertEq(app.getOrder(id).responseEnd, requestedAt + 24 hours);
        assertEq(app.getRevisions(id)[0].submissionVersion, 1);
        assertEq(app.getRevisions(id)[0].issues, "errors");
        assertEq(app.getOrder(id).reserve, 10 ether);
    }

    function testRequestRevisionAtAndAfterDeadline() public {
        uint256 id = createReviewOrder();
        uint256 end = app.getOrder(id).reviewEnd;
        vm.warp(end);
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.ReviewEnded.selector);
        app.requestRevision(id, "errors");

        vm.warp(end + 1);
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.ReviewEnded.selector);
        app.requestRevision(id, "errors");
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Review));
        assertEq(app.getOrder(id).reserve, 10 ether);
    }

    function testLateResponseAndResubmissionBeforeDispute() public {
        uint256 id = createRevisionRequest();
        uint256 responseAt = app.getOrder(id).responseEnd + 1;
        vm.warp(responseAt);
        vm.prank(worker);
        app.acceptRevision(id);
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Revising));
        assertEq(app.getRevisions(id)[0].accepted, true);
        assertEq(app.getRevisions(id)[0].responseAt, responseAt);
        assertEq(app.getOrder(id).revisionEnd, responseAt + 72 hours);

        uint256 submittedAt = app.getOrder(id).revisionEnd + 1;
        vm.warp(submittedAt);
        vm.prank(worker);
        app.submitResult(id, "https://example.org/v2");

        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Review));
        assertEq(app.getOrder(id).reviewEnd, submittedAt + 72 hours);
        assertEq(app.getOrder(id).reserve, 10 ether);
        assertEq(app.getSubmissions(id)[1].submittedAt, submittedAt);
    }

    function testRejectRevisionOneSecondAfterDeadline() public {
        uint256 id = createRevisionRequest();
        uint256 responseAt = app.getOrder(id).responseEnd + 1;
        vm.warp(responseAt);
        vm.prank(worker);
        app.rejectRevision(id, "Outside scope");
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Disputed));
        assertEq(app.getRevisions(id)[0].refusalReason, "Outside scope");
        assertEq(app.getRevisions(id)[0].responseAt, responseAt);
        assertEq(app.getRevisions(id)[0].accepted, false);
        assertEq(app.getDispute(id).opener, worker);
    }

    function testRevisionsKeepHistoryAndRestartReviewBeforePayment() public {
        uint256 id = createRevisionRequest();
        uint256 responseEnd = app.getOrder(id).responseEnd;
        vm.warp(responseEnd);
        vm.prank(worker);
        app.acceptRevision(id);
        uint256 revisionEnd = app.getOrder(id).revisionEnd;
        assertEq(revisionEnd, responseEnd + 72 hours);

        vm.warp(revisionEnd);
        vm.prank(worker);
        app.submitResult(id, "https://example.org/v2");
        assertEq(app.getOrder(id).reviewEnd, revisionEnd + 72 hours);

        FreelanceEscrow.Submission[] memory versions = app.getSubmissions(id);
        assertEq(versions.length, 2);
        assertEq(versions[0].resultUrl, "https://example.org/v1");
        assertEq(versions[1].resultUrl, "https://example.org/v2");
        assertEq(app.getRevisions(id)[0].issues, "Form fails");

        vm.prank(client);
        app.acceptWork(id);
        assertEq(uint256(app.getOrder(id).state), uint256(FreelanceEscrow.State.Completed));
        assertEq(app.credits(worker), 10 ether);
        vm.prank(worker);
        app.withdraw();
        assertEq(worker.balance, 10 ether);
        assertEq(app.credits(worker), 0);
        assertEq(address(app).balance, 0);
    }

    function testRevisionRejectsWrongActorStateAndEmptyText() public {
        uint256 id = createReviewOrder();
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.requestRevision(id, "error");
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.EmptyText.selector);
        app.requestRevision(id, "");
        vm.prank(client);
        app.requestRevision(id, "error");
        vm.prank(client);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.requestRevision(id, "changed");
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.acceptRevision(id);
        vm.prank(stranger);
        vm.expectRevert(FreelanceEscrow.Unauthorized.selector);
        app.rejectRevision(id, "reason");
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.EmptyText.selector);
        app.rejectRevision(id, "");
        vm.prank(worker);
        app.acceptRevision(id);
        vm.prank(worker);
        vm.expectRevert(FreelanceEscrow.WrongState.selector);
        app.acceptRevision(id);
    }
}
