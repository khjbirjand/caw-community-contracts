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

interface ICAW {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
}

contract CawMarket {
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
    address[] public stakerList; // registry, used to draw dispute juries
    mapping(address => bool) public isStakerListed;

    // ---------- dispute jury (staker arbitration) ----------
    // On a dispute, 5 stakers (never the buyer or seller) are drawn from the
    // registry and vote after seeing both sides' evidence hashes. Majority
    // wins the FULL amount (minus a 1% jury fee shared by majority voters).
    // NOTE: juror drawing uses blockhash in this prototype, which miners can
    // influence - production must use a VRF (e.g. Chainlink) before mainnet.
    uint256 public constant VOTING_PERIOD = 7 days;
    uint256 public constant JURY_FEE_BPS = 100; // 1.00% of the sale price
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
    }
    uint256 public listingCount;
    mapping(uint256 => Listing) public listings;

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

    constructor(address _caw, uint256 _tier1, uint256 _tier2, uint256 _tier3) {
        caw = ICAW(_caw);
        tier1 = _tier1; tier2 = _tier2; tier3 = _tier3;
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

    function stake(uint256 amount) external {
        require(amount > 0, "zero");
        _settle(msg.sender);
        require(caw.transferFrom(msg.sender, address(this), amount), "transfer failed");
        if (!isStakerListed[msg.sender]) {
            isStakerListed[msg.sender] = true;
            stakerList.push(msg.sender);
        }
        staked[msg.sender] += amount;
        totalStaked += amount;
        rewardDebt[msg.sender] = (staked[msg.sender] * accRewardPerShare) / 1e18;
        emit Staked(msg.sender, amount);
    }

    function unstake(uint256 amount) external {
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

    function claimReward() external {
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
        listings[id] = Listing(msg.sender, address(0), price, metaHash, 0, 0, false, State.Active);
        emit Listed(id, msg.sender, price);
    }

    function cancelListing(uint256 id) external {
        Listing storage l = listings[id];
        require(l.state == State.Active && l.seller == msg.sender, "not cancellable");
        l.state = State.Cancelled;
        emit ListingCancelled(id);
    }

    /// Buy: buyer's CAW moves into escrow. This is transfer #1 of the sale.
    function buy(uint256 id) external {
        Listing storage l = listings[id];
        require(l.state == State.Active, "not active");
        require(l.seller != msg.sender, "own listing");
        require(caw.transferFrom(msg.sender, address(this), l.price), "payment failed");
        l.buyer = msg.sender;
        l.escrowedAt = block.timestamp;
        l.state = State.Escrowed;
        emit Bought(id, msg.sender, l.price);
    }

    /// Buyer confirms delivery: escrow releases to the seller minus the
    /// seller's tier fee. This is transfer #2, plus the fee split.
    function confirmReceipt(uint256 id) external {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.buyer == msg.sender, "not buyer");
        _release(id);
    }

    /// If the buyer goes silent, the seller can claim after 14 days.
    /// Silence is treated as delivery: money is never stuck forever.
    /// Blocked while a dispute is open (see openDispute).
    function claimAfterTimeout(uint256 id) external {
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
    function openDispute(uint256 id) external {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.buyer == msg.sender, "not buyer");
        require(!l.disputed, "already disputed");
        l.disputed = true;
        l.disputedAt = block.timestamp;
        emit DisputeOpened(id, msg.sender);
        _drawJury(id);
    }

    /// Draw up to 5 jurors from the staker registry, starting at a
    /// blockhash-derived offset, skipping the buyer, the seller, and
    /// anyone whose stake has fallen to zero.
    function _drawJury(uint256 id) internal {
        Listing storage l = listings[id];
        uint256 n = stakerList.length;
        if (n == 0) return;
        uint256 start = uint256(keccak256(abi.encodePacked(blockhash(block.number - 1), id, block.timestamp))) % n;
        uint256 picked = 0;
        for (uint256 i = 0; i < n && picked < 5; i++) {
            address cand = stakerList[(start + i) % n];
            if (cand == l.buyer || cand == l.seller) continue;
            if (staked[cand] == 0) continue;
            disputeJurors[id].push(cand);
            isJuror[id][cand] = true;
            picked++;
        }
        emit JurySelected(id, picked);
    }

    function jurorCount(uint256 id) public view returns (uint256) {
        return disputeJurors[id].length;
    }

    /// Parties attach evidence (tracking code, delivery photo, chat log)
    /// as a hash; the documents themselves live off-chain for the jurors.
    function submitEvidence(uint256 id, bytes32 evidenceHash) external {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.disputed, "no dispute");
        require(block.timestamp < l.disputedAt + VOTING_PERIOD, "voting closed");
        if (msg.sender == l.buyer) buyerEvidence[id] = evidenceHash;
        else if (msg.sender == l.seller) sellerEvidence[id] = evidenceHash;
        else revert("not a party");
        emit EvidenceSubmitted(id, msg.sender, evidenceHash);
    }

    function voteJury(uint256 id, bool forBuyer) external {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.disputed, "no dispute");
        require(isJuror[id][msg.sender], "not juror");
        require(jurorVote[id][msg.sender] == 0, "already voted");
        require(block.timestamp < l.disputedAt + VOTING_PERIOD, "voting closed");
        jurorVote[id][msg.sender] = forBuyer ? 1 : 2;
        if (forBuyer) votesForBuyer[id]++; else votesForSeller[id]++;
        emit JurorVoted(id, msg.sender, forBuyer);
    }

    /// Majority wins the full amount. Jury fee (1%) is shared only by the
    /// jurors who voted with the majority - voting carelessly or not at
    /// all earns nothing. Callable once voting has ended or every juror
    /// has voted. A tie or zero votes falls back to the 50/50 split.
    function resolveByJury(uint256 id) external {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.disputed, "no dispute");
        uint256 jc = disputeJurors[id].length;
        require(jc > 0, "no jury");
        uint256 cast = votesForBuyer[id] + votesForSeller[id];
        bool allIn = cast == jc;
        bool timeUp = block.timestamp >= l.disputedAt + VOTING_PERIOD;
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

        if (buyerWon) {
            l.state = State.Refunded;
            _payJury(id, winCode, juryFee, winners);
            require(caw.transfer(l.buyer, l.price - juryFee), "refund failed");
            emit Refunded(id, l.buyer, l.price - juryFee);
        } else {
            l.state = State.Released;
            uint256 fee = (l.price * feeBpsFor(l.seller)) / 10_000;
            uint256 toBurn = fee / 2;
            uint256 toStakers = fee - toBurn;
            if (toStakers > 0) {
                if (totalStaked > 0) accRewardPerShare += (toStakers * 1e18) / totalStaked;
                else toBurn += toStakers;
            }
            _payJury(id, winCode, juryFee, winners);
            if (toBurn > 0) require(caw.transfer(BURN, toBurn), "burn failed");
            require(caw.transfer(l.seller, l.price - fee - juryFee), "payout failed");
            emit Released(id, l.seller, l.price - fee - juryFee, fee);
        }
        emit JuryResolved(id, buyerWon, juryFee);
    }

    function _payJury(uint256 id, uint8 winCode, uint256 juryFee, uint256 winners) internal {
        if (winners == 0 || juryFee == 0) return;
        uint256 each = juryFee / winners;
        uint256 jc = disputeJurors[id].length;
        for (uint256 i = 0; i < jc; i++) {
            address j = disputeJurors[id][i];
            if (jurorVote[id][j] == winCode) {
                require(caw.transfer(j, each), "juror pay failed");
            }
        }
    }

    /// Fallback only: no jury, no votes, or a tied vote after 30 days.
    /// A clear jury majority can never be bypassed by waiting for the split.
    function settleDisputeSplit(uint256 id) external {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.disputed, "no dispute");
        require(votesForBuyer[id] == votesForSeller[id], "jury decided");
        require(block.timestamp >= l.disputedAt + 30 days, "too early");
        require(msg.sender == l.buyer || msg.sender == l.seller, "not a party");
        l.state = State.Released;
        uint256 toBuyer = l.price / 2;
        uint256 toSeller = l.price - toBuyer;
        require(caw.transfer(l.buyer, toBuyer), "buyer split failed");
        require(caw.transfer(l.seller, toSeller), "seller split failed");
        emit DisputeSplit(id, toBuyer, toSeller);
    }

    /// Seller can refund the buyer in full at any time while escrowed
    /// (e.g. item unavailable). Honest sellers build reputation this way.
    function refundBuyer(uint256 id) external {
        Listing storage l = listings[id];
        require(l.state == State.Escrowed && l.seller == msg.sender, "not seller");
        l.state = State.Refunded;
        require(caw.transfer(l.buyer, l.price), "refund failed");
        emit Refunded(id, l.buyer, l.price);
    }

    function _release(uint256 id) internal {
        Listing storage l = listings[id];
        l.state = State.Released;
        uint256 fee = (l.price * feeBpsFor(l.seller)) / 10_000;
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
        if (toBurn > 0) require(caw.transfer(BURN, toBurn), "burn failed");
        require(caw.transfer(l.seller, net), "payout failed");
        emit Released(id, l.seller, net, fee);
    }
}
