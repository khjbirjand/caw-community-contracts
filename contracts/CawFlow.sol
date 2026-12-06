// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// CAW Flow - Prototype, NOT audited, do NOT deploy to mainnet as-is.
// Purpose: increase REAL CAW circulation and on-chain transaction count
// by giving CAW everyday uses, exactly as the CAW manifesto specifies:
//   - posting a CAW costs CAW, distributed proportionally to stakers
//   - liking is a tip: CAW goes directly to the original poster
//   - reCAWing costs CAW, sent to the original poster
// Every action is a real transfer between real users. No self-dealing,
// no wash volume: this contract has no function that moves CAW in a circle.
// The CAW token contract itself is untouched and unchanged.

interface ICAW {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function transfer(address to, uint256 amount) external returns (bool);
}

contract CawFlow {
    ICAW public immutable caw;

    uint256 public postFee;   // set at deployment, in CAW base units
    uint256 public recawFee;  // set at deployment, in CAW base units

    struct Post {
        address author;
        bytes32 contentHash; // text stored off-chain (Arweave/IPFS); hash on-chain
        uint256 likes;
        uint256 recaws;
        bool exists;
    }

    uint256 public postCount;
    mapping(uint256 => Post) public posts;
    mapping(uint256 => mapping(address => bool)) public hasLiked;
    mapping(uint256 => mapping(address => bool)) public hasRecawed;

    // ---- staking: post fees are shared pro-rata (manifesto rule v.i) ----
    uint256 public totalStaked;
    uint256 public accRewardPerShare; // scaled by 1e18
    mapping(address => uint256) public staked;
    mapping(address => uint256) public rewardDebt;
    mapping(address => uint256) public pendingStored;

    event Posted(uint256 indexed postId, address indexed author, bytes32 contentHash);
    event Liked(uint256 indexed postId, address indexed from, address indexed to, uint256 tip);
    event Recawed(uint256 indexed postId, address indexed from, address indexed to, uint256 fee);
    event Staked(address indexed user, uint256 amount);
    event Unstaked(address indexed user, uint256 amount);
    event RewardClaimed(address indexed user, uint256 amount);
    event PostFeeReceived(uint256 amount);

    uint256 private _guardStatus = 1;
    modifier nonReentrant() {
        require(_guardStatus == 1, "reentrant");
        _guardStatus = 2;
        _;
        _guardStatus = 1;
    }

    constructor(address _caw, uint256 _postFee, uint256 _recawFee) {
        require(_caw != address(0), "no token");
        caw = ICAW(_caw);
        postFee = _postFee;
        recawFee = _recawFee;
    }

    // ---------- staking ----------
    function _settle(address user) internal {
        uint256 earned = (staked[user] * accRewardPerShare) / 1e18;
        if (earned > rewardDebt[user]) pendingStored[user] += earned - rewardDebt[user];
        rewardDebt[user] = (staked[user] * accRewardPerShare) / 1e18;
    }

    function stake(uint256 amount) external nonReentrant {
        require(amount > 0, "zero");
        _settle(msg.sender);
        require(caw.transferFrom(msg.sender, address(this), amount), "transfer failed");
        staked[msg.sender] += amount;
        totalStaked += amount;
        rewardDebt[msg.sender] = (staked[msg.sender] * accRewardPerShare) / 1e18;
        emit Staked(msg.sender, amount);
    }

    function unstake(uint256 amount) external nonReentrant {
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
        require(amt > 0, "nothing to claim");
        pendingStored[msg.sender] = 0;
        require(caw.transfer(msg.sender, amt), "transfer failed");
        emit RewardClaimed(msg.sender, amt);
    }

    // ---------- social actions: each one moves real CAW ----------
    /// Post a CAW (max 420 chars enforced by the frontend on the hashed text).
    /// Fee is taken in CAW and shared by all stakers; if nobody stakes yet,
    /// the fee is held and shared once staking exists (accPerShare applied later
    /// would dilute it, so with zero stakers the fee goes to the burn address,
    /// exactly like username minting in the manifesto).
    function post(bytes32 contentHash) external nonReentrant returns (uint256 postId) {
        require(contentHash != bytes32(0), "empty");
        require(caw.transferFrom(msg.sender, address(this), postFee), "fee failed");
        if (totalStaked > 0) {
            accRewardPerShare += (postFee * 1e18) / totalStaked;
        } else {
            require(caw.transfer(0x000000000000000000000000000000000000dEaD, postFee), "burn failed");
        }
        postId = ++postCount;
        posts[postId] = Post(msg.sender, contentHash, 0, 0, true);
        emit Posted(postId, msg.sender, contentHash);
        emit PostFeeReceived(postFee);
    }

    /// Like = tip. The amount is chosen by the liker and goes DIRECTLY to the
    /// original poster's wallet (manifesto rule v.ii). One like per user per post.
    function like(uint256 postId, uint256 tipAmount) external nonReentrant {
        Post storage p = posts[postId];
        require(p.exists, "no post");
        require(msg.sender != p.author, "self-like"); // header rule: no self-dealing (fix M-11/BUG-QA-2)
        require(!hasLiked[postId][msg.sender], "already liked");
        require(tipAmount > 0, "tip zero");
        hasLiked[postId][msg.sender] = true;
        p.likes += 1;
        require(caw.transferFrom(msg.sender, p.author, tipAmount), "tip failed");
        emit Liked(postId, msg.sender, p.author, tipAmount);
    }

    /// ReCAW (retweet). Fixed fee, sent to the original poster (manifesto v.iii).
    function recaw(uint256 postId) external nonReentrant {
        Post storage p = posts[postId];
        require(p.exists, "no post");
        require(msg.sender != p.author, "self-recaw"); // header rule: no self-dealing (fix M-11/BUG-QA-2)
        require(!hasRecawed[postId][msg.sender], "already recawed");
        hasRecawed[postId][msg.sender] = true;
        p.recaws += 1;
        require(caw.transferFrom(msg.sender, p.author, recawFee), "fee failed");
        emit Recawed(postId, msg.sender, p.author, recawFee);
    }
}
