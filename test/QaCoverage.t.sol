// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// QA coverage extension (added by QA review, 2026-12-05).
// Covers paths the original 9-test jury suite does not touch:
// CawMarket happy paths / fee tiers / staking, all of CawFlow,
// all of CawNameRegistry, and all of CawSmartAccount.
// One test (testNameCostFloorAndMonotonicity) is EXPECTED TO FAIL:
// it asserts the pricing invariant documented in CawNameRegistry
// ("floor at base") and exposes a real contract bug. See QA report.

import {CawMarket} from "../contracts/CawMarket.sol";
import {CawFlow} from "../contracts/CawFlow.sol";
import {CawNameRegistry} from "../contracts/CawNameRegistry.sol";
import {CawSmartAccount} from "../contracts/CawSmartAccount.sol";
import {MockJurorRandomness} from "./MockJurorRandomness.sol";
import {MockCAW} from "./MockCAW.sol";

interface Vm {
    function warp(uint256 newTimestamp) external;
    function prank(address msgSender) external;
    function expectRevert() external;
    function deal(address account, uint256 newBalance) external;
}

contract QaCoverageTest {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    uint256 internal constant PRICE = 10_000;
    uint256 internal constant STAKE = 1_000;
    address internal constant BURN = 0x000000000000000000000000000000000000dEaD;

    MockCAW internal token;
    MockJurorRandomness internal mock;
    CawMarket internal market;
    CawFlow internal flow;
    CawNameRegistry internal registry;

    address internal seller = address(0xA1);
    address internal buyer = address(0xB1);
    address internal outsider = address(0xD1);
    address internal staker1 = address(0xE1);
    address internal author = address(0xF1);
    address internal fan = address(0xF2);
    address internal nameUser = address(0xF3);
    address internal nameUser2 = address(0xF4);
    address[] internal jurorPool; // 7

    function setUp() public {
        token = new MockCAW();
        mock = new MockJurorRandomness();
        market = new CawMarket(address(token), 10_000, 50_000, 100_000, address(mock));
        mock.setConsumer(address(market));
        flow = new CawFlow(address(token), 100, 50); // postFee 100, recawFee 50
        registry = new CawNameRegistry(address(token));

        for (uint256 i = 0; i < 7; i++) jurorPool.push(address(uint160(0xC1 + i)));

        address[] memory actors = new address[](15);
        actors[0] = seller; actors[1] = buyer; actors[2] = outsider;
        actors[3] = staker1; actors[4] = author; actors[5] = fan;
        actors[6] = nameUser; actors[7] = nameUser2;
        for (uint256 i = 0; i < 7; i++) actors[8 + i] = jurorPool[i];
        for (uint256 i = 0; i < actors.length; i++) {
            token.mint(actors[i], 2_000_000_000);
            vm.prank(actors[i]); token.approve(address(market), type(uint256).max);
            vm.prank(actors[i]); token.approve(address(flow), type(uint256).max);
            vm.prank(actors[i]); token.approve(address(registry), type(uint256).max);
        }
    }

    // ---------- helpers ----------
    function _assertTrue(bool c, string memory m) internal pure { require(c, m); }
    function _assertEq(uint256 a, uint256 b, string memory m) internal pure { require(a == b, m); }
    function _assertEqAddr(address a, address b, string memory m) internal pure { require(a == b, m); }

    function _stake(address who, uint256 amt) internal {
        vm.prank(who);
        market.stake(amt);
    }

    function _escrowed() internal returns (uint256 id) {
        vm.prank(seller);
        id = market.list(PRICE, bytes32(uint256(1)));
        vm.prank(buyer);
        market.buy(id);
    }

    function _drawn(uint256 word) internal returns (uint256 id) {
        _stake(seller, STAKE);
        _stake(buyer, STAKE);
        for (uint256 i = 0; i < 7; i++) _stake(jurorPool[i], STAKE);
        id = _escrowed();
        vm.prank(buyer);
        market.openDispute(id);
        mock.fulfill(market.juryRequestId(id), word);
    }

    function _vote(uint256 id, uint256 idx, bool forBuyer) internal {
        vm.prank(market.disputeJurors(id, idx));
        market.voteJury(id, forBuyer);
    }

    function _state(uint256 id) internal view returns (CawMarket.State st) {
        (, , , , , , , st, ) = market.listings(id);
    }

    // ================= CawMarket: happy paths =================

    function testConfirmReceiptHappyPathFeeSplitAndRewards() public {
        _stake(seller, STAKE);
        _stake(staker1, STAKE); // total staked 2000
        uint256 id = _escrowed();
        uint256 sellerBefore = token.balanceOf(seller);
        uint256 burnBefore = token.balanceOf(BURN);
        vm.prank(buyer);
        market.confirmReceipt(id);
        _assertTrue(_state(id) == CawMarket.State.Released, "released on confirm");
        _assertEq(token.balanceOf(seller) - sellerBefore, PRICE - 200, "seller gets price minus 2% base fee");
        _assertEq(token.balanceOf(BURN) - burnBefore, 100, "half the fee burns");
        // other half (100) is shared pro-rata: two equal stakers -> 50 each
        _assertEq(market.pendingReward(staker1), 50, "staker share of fee");
        _assertEq(market.pendingReward(seller), 50, "seller-as-staker share of fee");
        uint256 stakerBefore = token.balanceOf(staker1);
        vm.prank(staker1);
        market.claimReward();
        _assertEq(token.balanceOf(staker1) - stakerBefore, 50, "claim pays pending reward");
        _assertEq(market.pendingReward(staker1), 0, "pending cleared after claim");
    }

    function testClaimAfterTimeoutHappyPathAndTooEarly() public {
        uint256 id = _escrowed();
        vm.warp(block.timestamp + 13 days);
        vm.prank(seller);
        vm.expectRevert();
        market.claimAfterTimeout(id); // too early
        vm.warp(block.timestamp + 1 days); // exactly 14 days
        uint256 sellerBefore = token.balanceOf(seller);
        vm.prank(seller);
        market.claimAfterTimeout(id);
        _assertTrue(_state(id) == CawMarket.State.Released, "auto-released at 14 days");
        _assertEq(token.balanceOf(seller) - sellerBefore, PRICE - 200, "seller paid net of 2% (no stakers)");
        // with zero stakers the staker half of the fee must burn too: total burn 200
        _assertEq(token.balanceOf(BURN), 200, "whole fee burns when nobody stakes");
    }

    function testRefundBuyerFullAndCancelListing() public {
        // cancel: only seller, only while Active; a cancelled listing cannot be bought
        vm.prank(seller);
        uint256 cid = market.list(PRICE, bytes32(uint256(7)));
        vm.prank(buyer);
        vm.expectRevert();
        market.cancelListing(cid); // not the seller
        vm.prank(seller);
        market.cancelListing(cid);
        _assertTrue(_state(cid) == CawMarket.State.Cancelled, "cancelled state");
        vm.prank(buyer);
        vm.expectRevert();
        market.buy(cid);

        // refund: full price back to buyer, no fee taken
        uint256 id = _escrowed();
        vm.prank(buyer);
        vm.expectRevert();
        market.refundBuyer(id); // only seller may refund
        uint256 buyerBefore = token.balanceOf(buyer);
        vm.prank(seller);
        market.refundBuyer(id);
        _assertTrue(_state(id) == CawMarket.State.Refunded, "refunded state");
        _assertEq(token.balanceOf(buyer) - buyerBefore, PRICE, "buyer refunded in full");
    }

    function testBuyAndListGuards() public {
        vm.prank(seller);
        vm.expectRevert();
        market.list(0, bytes32(uint256(1))); // zero price
        vm.prank(seller);
        uint256 id = market.list(PRICE, bytes32(uint256(1)));
        vm.prank(seller);
        vm.expectRevert();
        market.buy(id); // own listing
        vm.prank(buyer);
        market.buy(id);
        vm.prank(outsider);
        vm.expectRevert();
        market.buy(id); // already escrowed
        vm.prank(outsider);
        vm.expectRevert();
        market.confirmReceipt(id); // only the buyer confirms
    }

    function testFeeTiersAndTieredPayout() public {
        address t1u = address(0x71);
        address t2u = address(0x72);
        address t3u = address(0x73);
        address[3] memory us = [t1u, t2u, t3u];
        for (uint256 i = 0; i < 3; i++) {
            token.mint(us[i], 500_000);
            vm.prank(us[i]);
            token.approve(address(market), type(uint256).max);
        }
        _assertEq(market.feeBpsFor(outsider), 200, "no stake = base 200 bps");
        _stake(t1u, 9_999);
        _assertEq(market.feeBpsFor(t1u), 200, "below tier1 = base fee");
        vm.prank(t1u); market.stake(1); // exactly 10_000
        _assertEq(market.feeBpsFor(t1u), 150, "tier1 = 150 bps");
        _stake(t2u, 50_000);
        _assertEq(market.feeBpsFor(t2u), 100, "tier2 = 100 bps");
        _stake(t3u, 100_000);
        _assertEq(market.feeBpsFor(t3u), 50, "tier3 = 50 bps");
        vm.prank(t3u); market.unstake(1); // drops to 99_999
        _assertEq(market.feeBpsFor(t3u), 100, "unstaking drops the tier");
        vm.prank(t3u); market.stake(1); // back to tier3
        // integration: tier3 seller actually pays only 0.5% on a sale
        vm.prank(t3u);
        uint256 id = market.list(PRICE, bytes32(uint256(3)));
        vm.prank(buyer);
        market.buy(id);
        uint256 before = token.balanceOf(t3u);
        vm.prank(buyer);
        market.confirmReceipt(id);
        _assertEq(token.balanceOf(t3u) - before, PRICE - 50, "tier3 seller net of 0.5% fee");
    }

    function testMarketStakeUnstakeAndClaimGuards() public {
        vm.prank(staker1);
        vm.expectRevert();
        market.stake(0); // zero stake
        _stake(staker1, 5_000);
        _assertEq(market.staked(staker1), 5_000, "stake recorded");
        _assertEq(market.totalStaked(), 5_000, "totalStaked tracked");
        vm.prank(staker1);
        vm.expectRevert();
        market.unstake(5_001); // more than staked
        uint256 before = token.balanceOf(staker1);
        vm.prank(staker1);
        market.unstake(2_000);
        _assertEq(token.balanceOf(staker1) - before, 2_000, "unstake returns tokens");
        _assertEq(market.staked(staker1), 3_000, "stake reduced");
        vm.prank(staker1);
        vm.expectRevert();
        market.claimReward(); // nothing accrued yet
    }

    // ================= CawMarket: dispute paths not in the original suite =================

    function testEvidenceSubmissionAndGuards() public {
        _stake(seller, STAKE);
        uint256 id = _escrowed();
        vm.prank(buyer);
        market.openDispute(id);
        vm.prank(buyer);
        market.submitEvidence(id, bytes32(uint256(111)));
        vm.prank(seller);
        market.submitEvidence(id, bytes32(uint256(222)));
        _assertEq(uint256(market.buyerEvidence(id)), 111, "buyer evidence stored");
        _assertEq(uint256(market.sellerEvidence(id)), 222, "seller evidence stored");
        vm.prank(outsider);
        vm.expectRevert();
        market.submitEvidence(id, bytes32(uint256(333))); // not a party
        vm.warp(block.timestamp + 8 days); // past voting deadline (no jury drawn)
        vm.prank(buyer);
        vm.expectRevert();
        market.submitEvidence(id, bytes32(uint256(444))); // voting closed
    }

    function testDisputeGuards() public {
        uint256 id = _escrowed();
        vm.prank(seller);
        vm.expectRevert();
        market.openDispute(id); // only buyer
        vm.prank(buyer);
        market.openDispute(id);
        vm.prank(buyer);
        vm.expectRevert();
        market.openDispute(id); // already disputed
    }

    function testJuryTieFallsBackToSplit() public {
        uint256 id = _drawn(4242);
        _vote(id, 0, true); _vote(id, 1, true);
        _vote(id, 2, false); _vote(id, 3, false); // 2-2, 5th abstains
        vm.warp(block.timestamp + 7 days);
        vm.expectRevert();
        market.resolveByJury(id); // tie cannot resolve by jury
        vm.warp(block.timestamp + 23 days); // 30 days after dispute
        uint256 bBefore = token.balanceOf(buyer);
        uint256 sBefore = token.balanceOf(seller);
        vm.prank(seller);
        market.settleDisputeSplit(id);
        _assertEq(token.balanceOf(buyer) - bBefore, PRICE / 2, "tie split: buyer half");
        _assertEq(token.balanceOf(seller) - sBefore, PRICE / 2, "tie split: seller half");
    }

    function testMajorityVerdictCannotBeBypassedBySplit() public {
        uint256 id = _drawn(99);
        _vote(id, 0, true); _vote(id, 1, true); _vote(id, 2, true);
        _vote(id, 3, false); _vote(id, 4, false);
        vm.warp(block.timestamp + 30 days);
        vm.prank(buyer);
        vm.expectRevert();
        market.settleDisputeSplit(id); // jury already decided 3-2
    }

    function testResolveByJuryTooEarlyAndNoVotes() public {
        uint256 id = _drawn(7);
        _vote(id, 0, true); // only 1 of 5 votes, deadline not reached
        vm.expectRevert();
        market.resolveByJury(id);
        uint256 id2 = _drawn(8);
        vm.warp(block.timestamp + 7 days); // deadline passes with zero votes
        vm.expectRevert();
        market.resolveByJury(id2);
    }

    function testJurorDrawSkipsZeroStakeStakers() public {
        _stake(seller, STAKE);
        _stake(buyer, STAKE);
        for (uint256 i = 0; i < 7; i++) _stake(jurorPool[i], STAKE);
        // first juror fully unstakes before the dispute: still in stakerList, stake 0
        vm.prank(jurorPool[0]);
        market.unstake(STAKE);
        uint256 id = _escrowed();
        vm.prank(buyer);
        market.openDispute(id);
        mock.fulfill(market.juryRequestId(id), 0); // word 0 -> walk starts at list head
        _assertEq(market.jurorCount(id), 5, "still draws 5 jurors");
        for (uint256 i = 0; i < 5; i++) {
            _assertTrue(market.disputeJurors(id, i) != jurorPool[0], "zero-stake staker skipped");
        }
    }

    // ================= CawFlow (no tests existed) =================

    function testFlowPostFeeSharedToStakersAndClaim() public {
        vm.prank(staker1);
        flow.stake(1_000);
        vm.prank(author);
        uint256 pid = flow.post(bytes32(uint256(0xAA)));
        _assertEq(pid, 1, "first post id");
        _assertEq(flow.postCount(), 1, "postCount");
        (address pa, , uint256 likes, uint256 recaws, bool exists) = flow.posts(pid);
        _assertEqAddr(pa, author, "post author");
        _assertEq(likes, 0, "no likes yet");
        _assertEq(recaws, 0, "no recaws yet");
        _assertTrue(exists, "post exists");
        _assertEq(flow.pendingReward(staker1), 100, "sole staker earns whole post fee");
        uint256 before = token.balanceOf(staker1);
        vm.prank(staker1);
        flow.claimReward();
        _assertEq(token.balanceOf(staker1) - before, 100, "flow reward claimed");
        vm.prank(author);
        vm.expectRevert();
        flow.post(bytes32(0)); // empty content hash
    }

    function testFlowPostFeeBurnsWhenNoStakers() public {
        CawFlow flow2 = new CawFlow(address(token), 100, 50);
        vm.prank(author);
        token.approve(address(flow2), type(uint256).max);
        uint256 burnBefore = token.balanceOf(BURN);
        vm.prank(author);
        flow2.post(bytes32(uint256(0xBB)));
        _assertEq(token.balanceOf(BURN) - burnBefore, 100, "fee burns with zero stakers");
        _assertEq(token.balanceOf(address(flow2)), 0, "nothing held by flow2");
    }

    function testFlowLikeTipDirectAndGuards() public {
        vm.prank(author);
        uint256 pid = flow.post(bytes32(uint256(0xCC)));
        uint256 authorBefore = token.balanceOf(author);
        vm.prank(fan);
        flow.like(pid, 250);
        _assertEq(token.balanceOf(author) - authorBefore, 250, "tip goes directly to author");
        (, , uint256 likes, , ) = flow.posts(pid);
        _assertEq(likes, 1, "like counted");
        _assertTrue(flow.hasLiked(pid, fan), "hasLiked set");
        vm.prank(fan);
        vm.expectRevert();
        flow.like(pid, 250); // double like
        vm.prank(outsider);
        vm.expectRevert();
        flow.like(pid, 0); // zero tip
        vm.prank(outsider);
        vm.expectRevert();
        flow.like(999, 10); // nonexistent post
    }

    function testFlowRecawPaysAuthorAndGuards() public {
        vm.prank(author);
        uint256 pid = flow.post(bytes32(uint256(0xDD)));
        uint256 authorBefore = token.balanceOf(author);
        vm.prank(fan);
        flow.recaw(pid);
        _assertEq(token.balanceOf(author) - authorBefore, 50, "recaw fee to author");
        (, , , uint256 recaws, ) = flow.posts(pid);
        _assertEq(recaws, 1, "recaw counted");
        vm.prank(fan);
        vm.expectRevert();
        flow.recaw(pid); // double recaw
        vm.prank(outsider);
        vm.expectRevert();
        flow.recaw(999); // nonexistent post
    }

    function testFlowStakeUnstakeGuards() public {
        vm.prank(fan);
        vm.expectRevert();
        flow.stake(0);
        vm.prank(fan);
        flow.stake(400);
        vm.prank(fan);
        vm.expectRevert();
        flow.unstake(401);
        uint256 before = token.balanceOf(fan);
        vm.prank(fan);
        flow.unstake(400);
        _assertEq(token.balanceOf(fan) - before, 400, "flow unstake returns tokens");
        vm.prank(fan);
        vm.expectRevert();
        flow.claimReward(); // nothing to claim
    }

    // Documents current behaviour flagged in the QA report: CawFlow's header
    // promises "no self-dealing", yet an author can like/recaw their own post;
    // the transfer is circular (to self), so engagement counts rise for free.
    // BUG-QA-2 (fixed in production review): self-like / self-recaw now
    // revert, enforcing the contract header's "no self-dealing" rule.
    function testFlowSelfLikeAndSelfRecawRevert() public {
        vm.prank(author);
        uint256 pid = flow.post(bytes32(uint256(0xEE)));
        vm.prank(author);
        vm.expectRevert();
        flow.like(pid, 250); // tip to self: blocked
        vm.prank(author);
        vm.expectRevert();
        flow.recaw(pid); // fee to self: blocked
        (, , uint256 likes, uint256 recaws, ) = flow.posts(pid);
        _assertEq(likes, 0, "self-like not counted");
        _assertEq(recaws, 0, "self-recaw not counted");
    }

    // ================= CawNameRegistry (no tests existed) =================

    function testNameValidateRules() public view {
        _assertTrue(registry.validateName("abc123"), "lowercase+digits valid");
        _assertTrue(registry.validateName("a"), "1 char valid");
        _assertTrue(!registry.validateName(""), "empty invalid");
        _assertTrue(!registry.validateName("Abc"), "uppercase invalid");
        _assertTrue(!registry.validateName("a_b"), "underscore invalid");
        _assertTrue(!registry.validateName("a-b"), "dash invalid");
        _assertTrue(registry.validateName("abcdefghijklmnopqrstuvwxyz012345"), "32 chars valid");
        _assertTrue(!registry.validateName("abcdefghijklmnopqrstuvwxyz0123456"), "33 chars invalid");
    }

    // EXPECTED TO FAIL — exposes BUG-QA-1 in CawNameRegistry.nameCost.
    // Documented intent (contract comment): "shorter names cost more ...
    // halving roughly per extra char, floor at base" and len>=20 returns
    // base (1_000_000). So every name must cost >= 1_000_000 and cost must
    // be non-increasing in length. Actual code returns
    // base * 2**(20-len) / 2**10, which for lengths 11..19 is BELOW base
    // (19 chars -> 1_953) and jumps back up to 1_000_000 at 20 chars.
    function testNameCostFloorAndMonotonicity() public view {
        _assertEq(registry.nameCost("abcdefghijklmnopqrst"), 1_000_000, "20 chars = base");
        _assertTrue(registry.nameCost("abcdefghijklmnopqrs") >= 1_000_000, "19 chars must respect floor at base");
        _assertTrue(
            registry.nameCost("abcdefghij") >= registry.nameCost("abcdefghijk"),
            "cost must not increase with length"
        );
    }

    function testNameMintBurnsCostAndDuplicateReverts() public {
        uint256 cost = registry.nameCost("alice1"); // 6 chars
        uint256 burnBefore = token.balanceOf(BURN);
        vm.prank(nameUser);
        registry.mint("alice1");
        _assertEq(token.balanceOf(BURN) - burnBefore, cost, "mint burns the name cost");
        _assertEqAddr(registry.ownerOfName(keccak256(bytes("alice1"))), nameUser, "owner recorded");
        vm.prank(nameUser2);
        vm.expectRevert();
        registry.mint("alice1"); // taken
        vm.prank(nameUser2);
        vm.expectRevert();
        registry.mint("Bad Name"); // invalid characters
    }

    function testNameTransferSeversAccountLink() public {
        vm.prank(nameUser);
        registry.mint("bob22");
        bytes32 h = keccak256(bytes("bob22"));
        address acct = address(0xACC0);
        vm.prank(nameUser);
        registry.linkAccountFor(h, acct); // H-7 fix: only the name owner can link
        _assertEqAddr(registry.accountOfName(h), acct, "account linked");
        _assertTrue(registry.nameOfAccount(acct) == h, "reverse link set");
        vm.prank(nameUser2);
        vm.expectRevert();
        registry.transferName("bob22", nameUser2); // not the owner
        vm.prank(nameUser);
        registry.transferName("bob22", nameUser2);
        _assertEqAddr(registry.ownerOfName(h), nameUser2, "name moved to new owner");
        _assertEqAddr(registry.accountOfName(h), address(0), "link severed on transfer");
        _assertTrue(registry.nameOfAccount(acct) == bytes32(0), "reverse link severed");
        vm.prank(nameUser2);
        vm.expectRevert();
        registry.transferName("bob22", address(0)); // zero recipient
    }

    function testNameLinkUnlinkGuards() public {
        address acct = address(0xACC1);
        vm.prank(acct);
        vm.expectRevert();
        registry.linkAccount(keccak256(bytes("ghost1"))); // name does not exist
        vm.prank(nameUser);
        registry.mint("carol7");
        bytes32 h = keccak256(bytes("carol7"));
        vm.prank(acct);
        vm.expectRevert();
        registry.linkAccount(h); // H-7 fix: a random account can no longer hijack a link
        vm.prank(nameUser);
        registry.linkAccountFor(h, acct); // the name owner links the account
        address acct2 = address(0xACC2);
        vm.prank(acct2);
        vm.expectRevert();
        registry.linkAccountFor(h, acct2); // not the name owner (and name already linked)
        vm.prank(acct2);
        vm.expectRevert();
        registry.unlinkAccount(); // acct2 is not linked
        vm.prank(acct);
        registry.unlinkAccount();
        _assertEqAddr(registry.accountOfName(h), address(0), "unlinked");
    }

    // ================= CawSmartAccount (no tests existed) =================

    function _newAccount(address owner_) internal returns (CawSmartAccount acct) {
        address[3] memory g = [address(0x61), address(0x62), address(0x63)];
        acct = new CawSmartAccount(owner_, bytes32(uint256(0x9991)), g);
        vm.deal(address(acct), 10 ether);
    }

    function testSmartAccountOwnerExecuteAndSessionKeyLimits() public {
        address owner_ = address(0x51);
        address session = address(0x52);
        address recip = address(0x53);
        CawSmartAccount acct = _newAccount(owner_);
        vm.prank(owner_);
        acct.execute(recip, 1 ether, "");
        _assertEq(recip.balance, 1 ether, "owner execute moves ETH");
        vm.prank(session);
        vm.expectRevert();
        acct.setSessionKey(session, 2 ether, block.timestamp + 1 days); // only owner
        vm.prank(owner_);
        acct.setSessionKey(session, 2 ether, block.timestamp + 1 days);
        vm.prank(session);
        acct.execute(recip, 1.5 ether, "");
        _assertEq(recip.balance, 2.5 ether, "session key within daily limit");
        vm.prank(session);
        vm.expectRevert();
        acct.execute(recip, 1 ether, ""); // 1.5 + 1 > 2 ether daily limit
        vm.prank(owner_);
        acct.revokeSessionKey(session);
        vm.prank(session);
        vm.expectRevert();
        acct.execute(recip, 0.1 ether, ""); // revoked
        address stranger = address(0x54);
        vm.prank(stranger);
        vm.expectRevert();
        acct.execute(recip, 0.1 ether, ""); // neither owner nor session key
    }

    function testSmartAccountRecoveryTwoOfThreeWithTimelock() public {
        address owner_ = address(0x51);
        address newOwner = address(0x55);
        CawSmartAccount acct = _newAccount(owner_);
        vm.prank(outsider);
        vm.expectRevert();
        acct.startRecovery(newOwner, bytes32(0)); // not a guardian
        vm.prank(address(0x61));
        acct.startRecovery(newOwner, bytes32(uint256(0x9992)));
        _assertEq(acct.approvalsCount(), 1, "starter counts as first approval");
        vm.expectRevert();
        acct.executeRecovery(); // only 1 of 3 approvals
        vm.prank(address(0x62));
        acct.approveRecovery();
        _assertEq(acct.approvalsCount(), 2, "2-of-3 reached");
        vm.expectRevert();
        acct.executeRecovery(); // timelock still running
        vm.warp(block.timestamp + 7 days);
        acct.executeRecovery(); // anyone may execute once conditions hold
        _assertEqAddr(acct.owner(), newOwner, "owner rotated by recovery");
    }

    function testSmartAccountRecoveryCancelAndOwnerRotation() public {
        address owner_ = address(0x51);
        CawSmartAccount acct = _newAccount(owner_);
        vm.prank(address(0x61));
        acct.startRecovery(address(0x55), bytes32(0));
        vm.prank(owner_);
        acct.cancelRecovery();
        vm.prank(address(0x62));
        vm.expectRevert();
        acct.approveRecovery(); // no active recovery
        vm.prank(outsider);
        vm.expectRevert();
        acct.rotateOwnerKey(address(0x56), bytes32(0)); // only owner
        vm.prank(owner_);
        acct.rotateOwnerKey(address(0x56), bytes32(uint256(0x9993)));
        _assertEqAddr(acct.owner(), address(0x56), "owner key rotated");
    }

    // ============ Production-review security regressions ============

    // H-1: a dispute can no longer be opened after the 14-day window.
    function testReviewDisputeAfter14DaysReverts() public {
        uint256 id = _escrowed();
        vm.warp(block.timestamp + 14 days);
        vm.prank(buyer);
        vm.expectRevert();
        market.openDispute(id);
    }

    // H-2: with a slow draw (day 25), the 30-day split is blocked while
    // voting is still open, then works after the voting deadline on a tie.
    function testReviewSplitBlockedWhileVotingOpen() public {
        _stake(seller, STAKE);
        _stake(buyer, STAKE);
        for (uint256 i = 0; i < 7; i++) _stake(jurorPool[i], STAKE);
        uint256 id = _escrowed();
        vm.prank(buyer);
        market.openDispute(id);
        vm.warp(block.timestamp + 25 days); // very slow VRF fulfilment
        mock.fulfill(market.juryRequestId(id), 7);
        vm.warp(block.timestamp + 5 days); // = dispute + 30d, voting open until draw + 7d
        vm.expectRevert();
        market.settleDisputeSplit(id); // interim 0-0 tie must NOT settle mid-vote
        vm.warp(block.timestamp + 2 days + 1); // past voting deadline, still tied
        market.settleDisputeSplit(id); // now the fallback works, permissionlessly
        _assertTrue(_state(id) == CawMarket.State.Released, "split settled after voting closed");
    }

    // C-1: a session key cannot call a token contract (asset drain path)
    // unless the owner explicitly allowlisted that (target, selector).
    function testReviewSessionKeyCannotDrainTokens() public {
        address owner_ = address(0x51);
        address session = address(0x52);
        CawSmartAccount acct = _newAccount(owner_);
        token.mint(address(acct), 500_000);
        vm.prank(owner_);
        acct.setSessionKey(session, 2 ether, block.timestamp + 1 days);
        bytes memory drain = abi.encodeWithSignature("transfer(address,uint256)", outsider, 500_000);
        vm.prank(session);
        vm.expectRevert();
        acct.execute(address(token), 0, drain); // value 0, but NOT allowlisted
        vm.prank(owner_);
        acct.setSessionCallAllowed(address(token), bytes4(drain), true);
        uint256 outBefore = token.balanceOf(outsider);
        vm.prank(session);
        acct.execute(address(token), 0, drain); // explicitly allowlisted: works
        _assertEq(token.balanceOf(outsider) - outBefore, 500_000, "allowlisted call executed");
    }

    // M-8: a second guardian cannot reset an in-progress recovery.
    function testReviewRecoveryCannotBeResetWhileActive() public {
        address owner_ = address(0x51);
        CawSmartAccount acct = _newAccount(owner_);
        vm.prank(address(0x61));
        acct.startRecovery(address(0x55), bytes32(0));
        vm.prank(address(0x62));
        vm.expectRevert();
        acct.startRecovery(address(0x56), bytes32(0)); // reset attempt blocked
        _assertEq(acct.approvalsCount(), 1, "original recovery untouched");
    }
}
