// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {CawMarket} from "../contracts/CawMarket.sol";
import {MockJurorRandomness} from "./MockJurorRandomness.sol";
import {MockCAW} from "./MockCAW.sol";

// Minimal cheatcode surface, so the suite needs no external libraries.
interface Vm {
    function warp(uint256 newTimestamp) external;
    function prank(address msgSender) external;
    function expectRevert() external;
}

contract CawMarketJuryTest {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 internal constant PRICE = 10_000;
    uint256 internal constant STAKE = 1_000;
    address internal constant BURN = 0x000000000000000000000000000000000000dEaD;

    MockCAW internal token;
    MockJurorRandomness internal mock;
    CawMarket internal market;

    address internal seller = address(0xA1);
    address internal buyer = address(0xB1);
    address internal outsider = address(0xD1);
    address[] internal jurorPool; // 7 candidate jurors

    function setUp() public {
        token = new MockCAW();
        mock = new MockJurorRandomness();
        // tiers far above the test stake, so every test seller pays the 2% base fee
        market = new CawMarket(address(token), 10_000, 50_000, 100_000, address(mock));
        mock.setConsumer(address(market));

        for (uint256 i = 0; i < 7; i++) {
            jurorPool.push(address(uint160(0xC1 + i)));
        }

        address[9] memory actors;
        actors[0] = seller;
        actors[1] = buyer;
        for (uint256 i = 0; i < 7; i++) actors[2 + i] = jurorPool[i];
        for (uint256 i = 0; i < actors.length; i++) {
            token.mint(actors[i], 100_000);
            vm.prank(actors[i]);
            token.approve(address(market), type(uint256).max);
            vm.prank(actors[i]);
            market.stake(STAKE); // buyer & seller stake too: they must be EXCLUDED from juries
        }
    }

    // ---------- helpers ----------
    function _assertTrue(bool c, string memory m) internal pure {
        require(c, m);
    }

    function _assertEq(uint256 a, uint256 b, string memory m) internal pure {
        require(a == b, m);
    }

    function _escrowedListing() internal returns (uint256 id) {
        vm.prank(seller);
        id = market.list(PRICE, bytes32(uint256(1)));
        vm.prank(buyer);
        market.buy(id);
    }

    function _disputedListing() internal returns (uint256 id) {
        id = _escrowedListing();
        vm.prank(buyer);
        market.openDispute(id);
    }

    function _drawnListing(uint256 word) internal returns (uint256 id) {
        id = _disputedListing();
        mock.fulfill(market.juryRequestId(id), word);
    }

    function _vote(uint256 id, uint256 jurorIdx, bool forBuyer) internal {
        vm.prank(market.disputeJurors(id, jurorIdx));
        market.voteJury(id, forBuyer);
    }

    function _state(uint256 id) internal view returns (CawMarket.State st) {
        (, , , , , , , st, ) = market.listings(id);
    }

    // ---------- tests ----------
    function testNoJuryBeforeFulfill() public {
        uint256 id = _disputedListing();
        _assertEq(market.jurorCount(id), 0, "jury must wait for the randomness callback");
        _assertTrue(market.juryRequestId(id) > 0, "randomness must have been requested");
        // a staker cannot vote before being drawn
        vm.prank(jurorPool[0]);
        vm.expectRevert();
        market.voteJury(id, true);
    }

    function testJuryDrawExcludesPartiesAndPicksFive() public {
        uint256 id = _drawnListing(123_456);
        _assertEq(market.jurorCount(id), 5, "exactly 5 jurors");
        for (uint256 i = 0; i < 5; i++) {
            address j = market.disputeJurors(id, i);
            _assertTrue(j != buyer && j != seller, "party must never be a juror");
            _assertTrue(market.isJuror(id, j), "juror flag set");
            _assertTrue(market.staked(j) > 0, "juror must be an active staker");
        }
    }

    function testFulfillOnlyFromProviderAndOnlyOnce() public {
        uint256 id = _disputedListing();
        vm.prank(outsider);
        vm.expectRevert();
        market.fulfillJurors(id, 42);
        uint256 req = market.juryRequestId(id);
        mock.fulfill(req, 42);
        vm.expectRevert();
        mock.fulfill(req, 43); // request is closed after first fulfilment
    }

    function testBuyerWinsMajority() public {
        uint256 id = _drawnListing(777);
        _vote(id, 0, true);
        _vote(id, 1, true);
        _vote(id, 2, true);
        _vote(id, 3, false);
        _vote(id, 4, false);

        uint256 buyerBefore = token.balanceOf(buyer);
        address majJuror = market.disputeJurors(id, 0);
        address minJuror = market.disputeJurors(id, 3);
        uint256 majBefore = token.balanceOf(majJuror);
        uint256 minBefore = token.balanceOf(minJuror);

        market.resolveByJury(id);

        _assertTrue(_state(id) == CawMarket.State.Refunded, "buyer win refunds");
        _assertEq(token.balanceOf(buyer) - buyerBefore, PRICE - 100, "buyer gets price minus 1% jury fee");
        _assertEq(token.balanceOf(majJuror) - majBefore, 33, "majority juror gets 100/3 of the jury fee");
        _assertEq(token.balanceOf(minJuror) - minBefore, 0, "minority juror gets nothing");
    }

    function testSellerWinsMajority() public {
        uint256 id = _drawnListing(999);
        _vote(id, 0, false);
        _vote(id, 1, false);
        _vote(id, 2, false);
        _vote(id, 3, true);
        _vote(id, 4, true);

        uint256 sellerBefore = token.balanceOf(seller);
        uint256 burnBefore = token.balanceOf(BURN);
        market.resolveByJury(id);

        _assertTrue(_state(id) == CawMarket.State.Released, "seller win releases");
        // price - 2% sale fee (200) - 1% jury fee (100)
        _assertEq(token.balanceOf(seller) - sellerBefore, PRICE - 200 - 100, "seller payout net of both fees");
        _assertEq(token.balanceOf(BURN) - burnBefore, 100, "half the sale fee burns");
    }

    function testVotingDeadlineRunsFromDrawNotFromDispute() public {
        uint256 id = _disputedListing();
        vm.warp(block.timestamp + 3 days); // provider takes 3 days to answer
        mock.fulfill(market.juryRequestId(id), 55);
        vm.warp(block.timestamp + 5 days); // 8 days after dispute, 5 after draw
        _vote(id, 0, true); // must still be open: the 7 days run from the draw
        _assertEq(market.votesForBuyer(id), 1, "late-draw vote counted");
    }

    function testDisputeFreezesAutoRelease() public {
        uint256 id = _disputedListing();
        vm.warp(block.timestamp + 15 days);
        vm.prank(seller);
        vm.expectRevert();
        market.claimAfterTimeout(id);
    }

    function testNonJurorAndDoubleVoteRevert() public {
        uint256 id = _drawnListing(31_337);
        vm.prank(outsider);
        vm.expectRevert();
        market.voteJury(id, true);
        _vote(id, 0, true);
        vm.prank(market.disputeJurors(id, 0));
        vm.expectRevert();
        market.voteJury(id, false);
    }

    function testNoJuryFallsBackToSplitAfter30Days() public {
        uint256 id = _disputedListing(); // randomness never fulfilled
        vm.expectRevert();
        market.resolveByJury(id); // no jury -> cannot resolve by jury
        uint256 buyerBefore = token.balanceOf(buyer);
        uint256 sellerBefore = token.balanceOf(seller);
        vm.warp(block.timestamp + 30 days);
        vm.prank(buyer);
        market.settleDisputeSplit(id);
        _assertEq(token.balanceOf(buyer) - buyerBefore, PRICE / 2, "buyer half");
        _assertEq(token.balanceOf(seller) - sellerBefore, PRICE / 2, "seller half");
    }
}
