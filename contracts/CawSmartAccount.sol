// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// CAW Upgrade V1 - Prototype, NOT audited, do NOT deploy to mainnet as-is.
// CawSmartAccount: the secure-identity fix for CAW.
// Old model: whoever holds the username NFT controls account + funds + DMs.
// New model: funds live here, controlled by an owner KEY (not the NFT),
// with 2-of-3 guardian recovery behind a 7-day timelock, limited session
// keys for daily actions, and a stored SLH-DSA public-key hash (pqKeyHash)
// so post-quantum recovery can be switched on in V2 without migration.

contract CawSmartAccount {
    address public owner;
    bytes32 public pqKeyHash; // hash of the owner's SLH-DSA (SPHINCS+) public key

    address[3] public guardians;
    uint256 public constant RECOVERY_DELAY = 7 days;

    struct Recovery {
        address newOwner;
        bytes32 newPqKeyHash;
        uint256 executableAt;
        uint256 approvals; // bitmask over guardian indices
        bool active;
    }
    Recovery public recovery;

    struct SessionKey {
        uint256 dailyLimit;
        uint256 spentToday;
        uint256 dayStart;
        uint256 expiresAt;
        bool active;
    }
    mapping(address => SessionKey) public sessionKeys;

    event OwnerChanged(address indexed oldOwner, address indexed newOwner);
    event RecoveryStarted(address indexed newOwner, uint256 executableAt);
    event RecoveryApproved(address indexed guardian);
    event RecoveryCancelled();
    event RecoveryExecuted(address indexed newOwner);
    event SessionKeySet(address indexed key, uint256 dailyLimit, uint256 expiresAt);
    event SessionKeyRevoked(address indexed key);
    event Executed(address indexed to, uint256 value);

    modifier onlyOwner() {
        require(msg.sender == owner, "not owner");
        _;
    }

    constructor(address _owner, bytes32 _pqKeyHash, address[3] memory _guardians) {
        owner = _owner;
        pqKeyHash = _pqKeyHash;
        guardians = _guardians;
    }

    // ---------- daily use ----------
    /// Owner, or a session key within its daily limit and expiry.
    /// Session keys can never change owner/guardians (those are onlyOwner).
    function execute(address to, uint256 value, bytes calldata data) external returns (bytes memory) {
        if (msg.sender != owner) {
            SessionKey storage s = sessionKeys[msg.sender];
            require(s.active && block.timestamp <= s.expiresAt, "session invalid");
            if (block.timestamp >= s.dayStart + 1 days) {
                s.dayStart = block.timestamp;
                s.spentToday = 0;
            }
            require(s.spentToday + value <= s.dailyLimit, "over daily limit");
            s.spentToday += value;
        }
        (bool ok, bytes memory ret) = to.call{value: value}(data);
        require(ok, "call failed");
        emit Executed(to, value);
        return ret;
    }

    function setSessionKey(address key, uint256 dailyLimit, uint256 expiresAt) external onlyOwner {
        sessionKeys[key] = SessionKey(dailyLimit, 0, block.timestamp, expiresAt, true);
        emit SessionKeySet(key, dailyLimit, expiresAt);
    }

    function revokeSessionKey(address key) external onlyOwner {
        sessionKeys[key].active = false;
        emit SessionKeyRevoked(key);
    }

    function rotateOwnerKey(address newOwner, bytes32 newPqKeyHash) external onlyOwner {
        emit OwnerChanged(owner, newOwner);
        owner = newOwner;
        pqKeyHash = newPqKeyHash;
    }

    // ---------- recovery: 2-of-3 guardians + 7-day timelock ----------
    function _guardianIndex(address g) internal view returns (int256) {
        for (uint256 i = 0; i < 3; i++) if (guardians[i] == g) return int256(i);
        return -1;
    }

    function startRecovery(address newOwner, bytes32 newPqKeyHash) external {
        require(_guardianIndex(msg.sender) >= 0, "not guardian");
        recovery = Recovery(newOwner, newPqKeyHash, block.timestamp + RECOVERY_DELAY, 0, true);
        recovery.approvals = 1 << uint256(_guardianIndex(msg.sender));
        emit RecoveryStarted(newOwner, recovery.executableAt);
        emit RecoveryApproved(msg.sender);
    }

    function approveRecovery() external {
        require(recovery.active, "no recovery");
        int256 idx = _guardianIndex(msg.sender);
        require(idx >= 0, "not guardian");
        recovery.approvals |= 1 << uint256(idx);
        emit RecoveryApproved(msg.sender);
    }

    function cancelRecovery() external onlyOwner {
        require(recovery.active, "no recovery");
        delete recovery;
        emit RecoveryCancelled();
    }

    function approvalsCount() public view returns (uint256 n) {
        uint256 a = recovery.approvals;
        while (a != 0) { n += a & 1; a >>= 1; }
    }

    function executeRecovery() external {
        require(recovery.active, "no recovery");
        require(approvalsCount() >= 2, "need 2-of-3");
        require(block.timestamp >= recovery.executableAt, "timelock");
        address old = owner;
        owner = recovery.newOwner;
        pqKeyHash = recovery.newPqKeyHash;
        delete recovery;
        emit OwnerChanged(old, owner);
        emit RecoveryExecuted(owner);
    }

    receive() external payable {}
}
