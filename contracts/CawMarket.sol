// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// CAW Market - Prototype, NOT audited, do NOT deploy to mainnet as-is.
// Purpose: REAL CAW circulation from a REAL benefit.
// Benefit created: people can buy and sell goods and services in CAW with
// trustless escrow - no middleman can run away with the money, because the
// contract holds the CAW until the buyer confirms delivery.
// Every sale moves real CAW between a real buyer and a real seller:
//   buy = CAW into escrow, confirm = CAW to seller, plus a small fee.
// Fee design (funded by real trades only - CAW cannot be minted):
//   base fee 2% of the sale, split 50% to stakers / 50% burned.
// Staker benefit (the reason to hold and lock CAW instead of dumping it):
//   staking here lowers YOUR selling fee by tier and earns you a pro-rata
//   share of every fee the market collects.
// The CAW token contract itself is untouched and unchanged.

import {IJurorRandomness, IJurorRandomnessConsumer} from "./IJurorRandomness.sol";

interface ICAW {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
}

contract CawMarket is IJurorRandomnessConsumer {
    ICAW public immutable caw;
    address public constant BURN = 0x000000000000000000000000000000000000dEaD;
    uint256 public constant AUTO_RELEASE_AFTER = 14 days;

    // staking tiers: staked amount thresholds are deployment parameters
    uint256 public tier1; // fee 150 bps
    uint256 public tier2; // fee 100 bps
    uint256 public tier3; // fee  50 bps
    uint256 public constant BASE_FEE_BPS = 200; // 2.00%

    uint256 public totalStaked;
    uint256 public accRewardPerShare; // scaled 1e18
    mapping(address => uint256) public staked;
    mapping(address => uint256) public rewardDebt;
    mapping(address => uint256) public pendingStored;
    mapping(address => uint256) public stakeUpdatedAt; // last stake-increase time (jury eligibility snapshot)
    mapping(address => uint256) public activeJuryDuties; // >0 while serving on an unresolved jury (unstake locked)
    mapping(address => uint256) public claimable; // pull-payment fallback credits (see _pay)
    address[] public stakerList; // registry, used to draw dispute juries
    mapping(address => bool) public isStakerListed;

    // ---------- dispute jury (staker arbitration) ----------
    // On a dispute, 5 stakers (never the buyer or seller) are drawn from the
    // registry and vote after seeing both sides' evidence hashes. Majority
    // wins the FULL amount (minus a 1% jury fee shared by majority voters).
    // Juror selection NEVER uses blockhash / prevrandao / timestamp: the
    // draw seed is a verifiable random word requested from the
    // IJurorRandomness provider at dispute-open time (Chainlink VRF in
    // production; a clearly-labelled mock in local tests only) and
    // delivered asynchronously via fulfillJurors(). The 7-day voting
    // period starts when the jury is actually drawn, so provider latency
    // cannot eat the jurors' time. If no jury is ever drawn, the dispute
    // still settles via the 30-day 50/50 fallback - funds never lock.
    IJurorRandomness public immutable juryRandomness;
    uint256 public constant VOTING_PERIOD = 7 days;
    uint256 public constant JURY_FEE_BPS = 100; // 1.00% of the sale price
    uint256 public constant MIN_JUROR_STAKE = 1_000; // minimum stake for jury eligibility (deployment parameter)
    uint256 public constant MIN_JURORS_TO_RESOLVE = 3; // quorum: fewer drawn jurors than this cannot decide an escrow
    uint256 public constant MAX_DRAW_PROBES = 200; // hard cap on jury-draw probes (VRF callback gas bound)
    mapping(uint256 => uint256) public juryRequestId; // listing => randomness request id
    mapping(uint256 => bool) public juryDrawn;
    mapping(uint256 => uint256) public juryDrawnAt;
    mapping(uint256 => address[]) public disputeJurors;
    mapping(uint256 => mapping(address => bool)) public isJuror;
    mapping(uint256 => mapping(address => uint8)) public jurorVote; // 1=buyer, 2=seller
    mapping(uint256 => uint256) public votesForBuyer;
    mapping(uint256 => uint256) public votesForSeller;
    mapping(uint256 => bytes32) public buyerEvidence;
    mapping(uint256 => bytes32) public sellerEvidence;

    enum State { Active, Escrowed, Released, Refunded, Cancelled }
    struct Listing {
        address seller;
        address buyer;
        uint256 price;
        bytes32 metaHash; // product/service description stored off-chain
        uint256 escrowedAt;
        uint256 disputedAt;
        bool disputed;
        State state;
        uint256 feeBps; // seller fee tier snapshotted at buy() time (0 = not bought yet)
    }
    uint256 public listingCount;
    mapping(uint256 => Listing) public listings;

    event JuryRequested(uint256 indexed id, uint256 requestId);
    event JurySelected(uint256 indexed id, uint256 jurorCount);
    event EvidenceSubmitted(uint256 indexed id, address indexed party, bytes32 evidenceHash);
    event JurorVoted(uint256 indexed id, address indexed juror, bool forBuyer);
    event JuryResolved(uint256 indexed id, bool buyerWon, uint256 juryFee);
    event DisputeOpened(uint256 indexed id, address indexed buyer);
    event DisputeSplit(uint256 indexed id, uint256 toBuyer, uint256 toSeller);
    event Listed(uint256 indexed id, address indexed seller, uint256 price);
    event Bought(uint256 indexed id, address indexed buyer, uint256 price);
    event Released(uint256 indexed id, address indexed seller, uint256 net, uint256 fee);
    event Refunded(uint256 indexed id, address indexed buyer, uint256 amount);
    event ListingCancelled(uint256 indexed id);
    event Staked(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);
    event ClaimableCredited(address indexed user, uint256 amount);
    event ClaimableClaimed(address indexed user, uint256 amount);

    // Minimal reentrancy guard (production review fix L-7): the CAW token
    // is a plain ERC-20 today, but value-moving entry points must stay safe
    // even if a hook-bearing token were ever wired in by mistake.
    uint256 private _guardStatus = 1;
    modifier nonReentrant() {
        require(_guardStatus == 1, "reentrant");
        _guardStatus = 2;
        _;
        _guardStatus = 1;
    }

    constructor(address _caw, uint256 _tier1, uint256 _tier2, uint256 _tier3, address _juryRandomness) {
        require(_caw != address(0), "no token");
        require(_juryRandomness != address(0), "no randomness provider");
        require(0 < _tier1 && _tier1 < _tier2 && _tier2 < _tier3, "tiers must increase");
        caw = ICAW(_caw);
        juryRandomness = IJurorRandomness(_juryRandomness);
        tier1 = _tier1; tier2 = _tier2; tier3 = _tier3;
    }

    /// Push-with-pull-fallback payment: try to transfer; if the payee's
    /// transfer reverts (e.g. a frozen/blacklisted address in a real token),
    /// credit `claimable` instead of reverting the whole resolution, so one
    /// bad payee can never lock an escrow forever (fix C-2). The payee can
    /// withdraw the credit later via claimClaimable().
    function _pay(address to, uint256 amount) internal {
        if (amount == 0) return;
        bool ok = false;
        try caw.transfer(to, amount) returns (bool s) { ok = s; } catch { ok = false; }
        if (!ok) {
            claimable[to] += amount;
            emit ClaimableCredited(to, amount);
        }
    }

    function claimClaimable() external nonReentrant {
        uint256 amt = claimable[msg.sender];
        require(amt > 0, "nothing");
        claimable[msg.sender] = 0;
        require(caw.transfer(msg.sender, amt), "transfer failed");
        emit ClaimableClaimed(msg.sender, amt);
    }

    function _releaseJurors(uint256 id) internal {
        uint256 jc = disputeJurors[id].length;
        for (uint256 i = 0; i < jc; i++) {
            address j = disputeJurors[id][i];
            if (activeJuryDuties[j] > 0) activeJuryDuties[j]--;
        }
    }

    // ---------- fee tiers: the holding benefit ----------
    function feeBpsFor(address user) public view returns (uint256) {
        uint256 s = staked[user];
        if (s >= tier3 && tier3 > 0) return 50;
        if (s >= tier2 && tier2 > 0) return 100;
        if (s >= tier1 && tier1 > 0) return 150;
        return BASE_FEE_BPS;
    }

    // ---------- staking (same reward pattern as CawFlow) ----------
    function _settle(address user) internal {
        uint256 earned = (staked[user] * accRewardPerShare) / 1e18;
        if (earned > rewardDebt[user]) pendingStored[user] += earned - rewardDebt[user];
        rewardDebt[user] = (staked[user] * accRewardPerShare) / 1e18;
    }

    function stake(uint256 amount) external nonReentrant {
        require(amount > 0, "zero");
        _settle(msg.sender);
        require(caw.transferFrom(msg.sender, address(this), amount), "transfer failed");
        if (!isStakerListed[msg.sender]) {
            isStakerListed[msg.sender] = true;
            stakerList.push(msg.sender);
        }
        staked[msg.sender] += amount;
        totalStaked += amount;
        stakeUpdatedAt[msg.sender] = block.timestamp;
        rewardDebt[msg.sender] = (staked[msg.sender] * accRewardPerShare) / 1e18;
        emit Staked(msg.sender, amount);
    }

    function unstake(uint256 amount) external nonReentrant {
        require(activeJuryDuties[msg.sender] == 0, "juror duty active");
        require(staked[msg.sender] >= amount, "insufficient");
        _settle(msg.sender);
        staked[msg.sender] -= amount;
        totalStaked -= amount;
        rewardDebt[msg.sender] = (staked[msg.sender] * accRewardPerShare) / 1e18;
        require(caw.transfer(msg.sender, amount), "transfer failed");
        emit Unstaked(msg.sender, amount);
    }

    function pendingReward(address user) public view returns (uint256) {
        uint256 earned = (staked[user] * accRewardPerShare) / 1e18;
        uint256 extra = earned > rewardDebt[user] ? earned - rewardDebt[user] : 0;
        return pendingStored[user] + extra;
    }

    function claimReward() external nonReentrant {
        _settle(msg.sender);
        uint256 amt = pendingStored[msg.sender];
        require(amt > 0, "nothing");
        pendingStored[msg.sender] = 0;
        require(caw.transfer(msg.sender, amt), "transfer failed");
        emit RewardClaimed(msg.sender, amt);
    }

    // ---------- marketplace with escrow ----------
    function list(uint256 price, bytes32 metaHash) external returns (uint256 id) {
        require(price > 0, "price zero");
        id = ++listingCount;
        listings[id] = Listing(msg.sender, address(0), price, metaHash, 0, 0, false, State.Active, 0);
        emit Listed(id, msg.sender, price);
    }

    function cancelListing(uint256 id) external {
        Listing storage l = listings[id];
        require(l.state == State.Active && l.seller == msg.sender, "not cancellable");
        l.state = State.Cancelled;
        emit ListingCancelled(id);
    }

    /// Buy: buyer's CAW moves into escrow. This is transfer #1 of the sale.
    function buy(uint256 id) external nonReentrant {
        Listing storage l = listings[id];
        require(l.state == State.Active, "not active");
        require(l.seller != msg.sender, "own listing");
        require(caw.transferFrom(msg.sender, address(this), l.price), "payment failed");
        l.feeBps = feeBpsFor(l.seller); // snapshot: later stake changes cannot move this sale's fee (fix M-3)
        l.buyer = msg.sender;
        l.escrowedAt = block.timestamp;
        l.state = State.Escrowed;
        emit Bought(id, msg.sender, l.price);
    }

    /// Buyer confirms delivery: escrow releases to the seller minus the
    /// seller's tier fee. This is transfer #2, plus the fee split.
    function confirmReceipt(uint256 id) external nonReentrant {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.buyer == msg.sender, "not buyer");
        require(!l.disputed, "disputed: jury path only"); // fix M-1: no bypassing a jury once a dispute is open
        _release(id);
    }

    /// If the buyer goes silent, the seller can claim after 14 days.
    /// Silence is treated as delivery: money is never stuck forever.
    /// Blocked while a dispute is open (see openDispute).
    function claimAfterTimeout(uint256 id) external nonReentrant {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.seller == msg.sender, "not seller");
        require(!l.disputed, "disputed");
        require(block.timestamp >= l.escrowedAt + AUTO_RELEASE_AFTER, "too early");
        _release(id);
    }

    /// Buyer protection: if the item never arrived or is wrong, the buyer
    /// opens a dispute BEFORE the 14 days end. This freezes the automatic
    /// release. Resolution paths, with no central arbiter:
    ///   - seller refunds in full (refundBuyer), or
    ///   - buyer confirms after all (confirmReceipt), or
    ///   - 30 days pass with no agreement: anyone settles a 50/50 split.
    function openDispute(uint256 id) external nonReentrant {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.buyer == msg.sender, "not buyer");
        require(!l.disputed, "already disputed");
        // Fix H-1: the dispute window closes when the 14-day auto-release
        // matures; after that the buyer can no longer freeze a release.
        require(block.timestamp < l.escrowedAt + AUTO_RELEASE_AFTER, "dispute window closed");
        l.disputed = true;
        l.disputedAt = block.timestamp;
        emit DisputeOpened(id, msg.sender);
        // Ask the randomness provider for the jury-draw seed. The word is
        // unknowable at this moment (that is the whole point of a VRF), so
        // nobody - buyer, seller, juror or block producer - can time or
        // steer the dispute to land on a favourable jury. The draw itself
        // happens in fulfillJurors() when the provider calls back.
        if (stakerList.length > 0) {
            // Fix H-6: a failing randomness provider must never block the
            // dispute itself. The freeze applies immediately; if the request
            // fails, the dispute still settles via the 30-day split and the
            // draw can be re-requested with reRequestJury().
            try juryRandomness.requestRandomness(id) returns (uint256 reqId) {
                juryRequestId[id] = reqId;
                emit JuryRequested(id, reqId);
            } catch {}
        }
    }

    /// Re-request a jury draw for a dispute whose draw never landed
    /// (provider failure or a draw that found no eligible jurors).
    /// Permissionless: it can only re-ask the configured provider.
    function reRequestJury(uint256 id) external {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.disputed, "no dispute");
        require(!juryDrawn[id], "jury already drawn");
        require(block.timestamp >= l.disputedAt + 1 days, "too early");
        try juryRandomness.requestRandomness(id) returns (uint256 reqId) {
            juryRequestId[id] = reqId;
            emit JuryRequested(id, reqId);
        } catch {}
    }

    /// Randomness provider callback: draw up to 5 jurors from the staker
    /// registry, starting at an offset derived from the delivered random
    /// word, skipping the buyer, the seller, and anyone whose stake has
    /// fallen to zero. Only the configured provider may call this, and
    /// only once per dispute.
    function fulfillJurors(uint256 id, uint256 randomWord) external nonReentrant {
        require(msg.sender == address(juryRandomness), "only randomness provider");
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.disputed, "no dispute");
        require(!juryDrawn[id], "jury already drawn");
        require(juryRequestId[id] != 0, "no request for this dispute"); // fix M-6: bind callback to a real request
        uint256 n = stakerList.length;
        uint256 picked = 0;
        if (n > 0) {
            // Fix M-4 + H-5: sample WITHOUT replacement using the documented
            // keccak256(word, counter) expansion (independent draws, not a
            // contiguous registry block), with a hard probe cap so the VRF
            // callback can never run out of gas on a large registry.
            // Eligibility is snapshotted at dispute-open time (fix H-4): the
            // candidate's stake must meet MIN_JUROR_STAKE now and must have
            // been in place at or before the dispute opened (stakeUpdatedAt),
            // so nobody can stake into a known dispute's jury pool.
            uint256[5] memory chosen;
            uint256 counter = 0;
            while (picked < 5 && counter < MAX_DRAW_PROBES) {
                uint256 idx = uint256(keccak256(abi.encode(randomWord, counter))) % n;
                counter++;
                bool dup = false;
                for (uint256 j = 0; j < picked; j++) if (chosen[j] == idx) { dup = true; break; }
                if (dup) continue;
                address cand = stakerList[idx];
                if (cand == l.buyer || cand == l.seller) continue;
                if (staked[cand] < MIN_JUROR_STAKE) continue;
                if (stakeUpdatedAt[cand] > l.disputedAt) continue;
                chosen[picked] = idx;
                disputeJurors[id].push(cand);
                isJuror[id][cand] = true;
                activeJuryDuties[cand]++;
                picked++;
            }
        }
        // Fix M-7: a draw that found nobody does NOT count as drawn - the
        // dispute stays eligible for reRequestJury() instead of being
        // stuck with an empty jury forever.
        if (picked > 0) {
            juryDrawn[id] = true;
            juryDrawnAt[id] = block.timestamp;
        }
        emit JurySelected(id, picked);
    }

    /// End of the evidence/voting window for a dispute. Once a jury is
    /// drawn, the 7 days run from the draw; before that (provider still
    /// pending, or no stakers at all) they run from the dispute opening,
    /// exactly as in the original prototype.
    function votingDeadline(uint256 id) public view returns (uint256) {
        Listing storage l = listings[id];
        uint256 start = juryDrawn[id] ? juryDrawnAt[id] : l.disputedAt;
        return start + VOTING_PERIOD;
    }

    function jurorCount(uint256 id) public view returns (uint256) {
        return disputeJurors[id].length;
    }

    /// Parties attach evidence (tracking code, delivery photo, chat log)
    /// as a hash; the documents themselves live off-chain for the jurors.
    function submitEvidence(uint256 id, bytes32 evidenceHash) external {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.disputed, "no dispute");
        require(block.timestamp < votingDeadline(id), "voting closed");
        // Fix L-3: evidence freezes once the first juror has voted, so the
        // record jurors judged can never be rewritten mid-vote.
        require(votesForBuyer[id] + votesForSeller[id] == 0, "evidence frozen");
        if (msg.sender == l.buyer) buyerEvidence[id] = evidenceHash;
        else if (msg.sender == l.seller) sellerEvidence[id] = evidenceHash;
        else revert("not a party");
        emit EvidenceSubmitted(id, msg.sender, evidenceHash);
    }

    function voteJury(uint256 id, bool forBuyer) external nonReentrant {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.disputed, "no dispute");
        require(isJuror[id][msg.sender], "not juror");
        require(jurorVote[id][msg.sender] == 0, "already voted");
        require(block.timestamp < votingDeadline(id), "voting closed");
        jurorVote[id][msg.sender] = forBuyer ? 1 : 2;
        if (forBuyer) votesForBuyer[id]++; else votesForSeller[id]++;
        emit JurorVoted(id, msg.sender, forBuyer);
    }

    /// Majority wins the full amount. Jury fee (1%) is shared only by the
    /// jurors who voted with the majority - voting carelessly or not at
    /// all earns nothing. Callable once voting has ended or every juror
    /// has voted. A tie or zero votes falls back to the 50/50 split.
    function resolveByJury(uint256 id) external nonReentrant {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.disputed, "no dispute");
        uint256 jc = disputeJurors[id].length;
        require(jc >= MIN_JURORS_TO_RESOLVE, "quorum not met"); // fix M-7
        uint256 cast = votesForBuyer[id] + votesForSeller[id];
        bool allIn = cast == jc;
        bool timeUp = block.timestamp >= votingDeadline(id);
        require(allIn || timeUp, "voting open");
        require(cast > 0, "no votes");
        require(votesForBuyer[id] != votesForSeller[id], "tie: use split");
        bool buyerWon = votesForBuyer[id] > votesForSeller[id];

        uint256 juryFee = (l.price * JURY_FEE_BPS) / 10_000;
        uint8 winCode = buyerWon ? 1 : 2;
        uint256 winners = 0;
        for (uint256 i = 0; i < jc; i++) {
            if (jurorVote[id][disputeJurors[id][i]] == winCode) winners++;
        }

        _releaseJurors(id);
        if (buyerWon) {
            l.state = State.Refunded;
            _payJury(id, winCode, juryFee, winners);
            _pay(l.buyer, l.price - juryFee);
            emit Refunded(id, l.buyer, l.price - juryFee);
        } else {
            l.state = State.Released;
            _payoutSellerAfterJury(id, winCode, juryFee, winners);
        }
        emit JuryResolved(id, buyerWon, juryFee);
    }

    /// Seller-wins branch of resolveByJury, extracted unchanged into its
    /// own frame: seller receives the price minus their tier sale fee and
    /// minus the jury fee; the sale fee splits half burn / half stakers,
    /// exactly as in _release.
    function _payoutSellerAfterJury(uint256 id, uint8 winCode, uint256 juryFee, uint256 winners) internal {
        Listing storage l = listings[id];
        uint256 bps = l.feeBps != 0 ? l.feeBps : feeBpsFor(l.seller);
        uint256 fee = (l.price * bps) / 10_000;
        uint256 toBurn = fee / 2;
        uint256 toStakers = fee - toBurn;
        if (toStakers > 0) {
            if (totalStaked > 0) accRewardPerShare += (toStakers * 1e18) / totalStaked;
            else toBurn += toStakers;
        }
        _payJury(id, winCode, juryFee, winners);
        _pay(BURN, toBurn);
        _pay(l.seller, l.price - fee - juryFee);
        emit Released(id, l.seller, l.price - fee - juryFee, fee);
    }

    function _payJury(uint256 id, uint8 winCode, uint256 juryFee, uint256 winners) internal {
        if (winners == 0 || juryFee == 0) return;
        uint256 each = juryFee / winners;
        uint256 jc = disputeJurors[id].length;
        for (uint256 i = 0; i < jc; i++) {
            address j = disputeJurors[id][i];
            if (jurorVote[id][j] == winCode) {
                _pay(j, each); // fix C-2: one reverting juror cannot block resolution
            }
        }
    }

    /// Fallback only: no jury, no votes, or a tied vote after 30 days.
    /// A clear jury majority can never be bypassed by waiting for the split.
    function settleDisputeSplit(uint256 id) external nonReentrant {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.disputed, "no dispute");
        require(votesForBuyer[id] == votesForSeller[id], "jury decided");
        require(block.timestamp >= l.disputedAt + 30 days, "too early");
        // Fix H-2: the split can only fire once voting is actually over;
        // a slow VRF draw must not let a party grab 50/50 mid-vote on an
        // interim tie.
        require(!juryDrawn[id] || block.timestamp >= votingDeadline(id), "voting open");
        // Fix M-2: permissionless once conditions are met - the recipients
        // are hard-coded to buyer/seller, so a third-party caller gains
        // nothing and abandoned escrows can always be settled.
        l.state = State.Released;
        _releaseJurors(id);
        uint256 toBuyer = l.price / 2;
        uint256 toSeller = l.price - toBuyer;
        _pay(l.buyer, toBuyer);
        _pay(l.seller, toSeller);
        emit DisputeSplit(id, toBuyer, toSeller);
    }

    /// Seller can refund the buyer in full at any time while escrowed
    /// (e.g. item unavailable). Honest sellers build reputation this way.
    function refundBuyer(uint256 id) external nonReentrant {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.seller == msg.sender, "not seller");
        require(!l.disputed, "disputed: jury path only"); // fix M-1
        l.state = State.Refunded;
        _pay(l.buyer, l.price);
        emit Refunded(id, l.buyer, l.price);
    }

    function _release(uint256 id) internal {
        Listing storage l = listings[id];
        l.state = State.Released;
        uint256 bps = l.feeBps != 0 ? l.feeBps : feeBpsFor(l.seller);
        uint256 fee = (l.price * bps) / 10_000;
        uint256 net = l.price - fee;
        uint256 toBurn = fee / 2;
        uint256 toStakers = fee - toBurn;
        if (toStakers > 0) {
            if (totalStaked > 0) {
                accRewardPerShare += (toStakers * 1e18) / totalStaked;
            } else {
                toBurn += toStakers; // no stakers yet: whole fee burns
            }
        }
        _pay(BURN, toBurn);
        _pay(l.seller, net);
        emit Released(id, l.seller, net, fee);
    }
}
