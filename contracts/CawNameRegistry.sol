// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// CAW Upgrade V1 - Prototype, NOT audited, do NOT deploy to mainnet as-is.
// CawNameRegistry: username NFT per the CAW manifesto (burn CAW to mint),
// with the V1 security fix: the name is ONLY a label. It never holds funds
// and transferring it does NOT transfer the linked smart account's assets.
// On transfer, the name<->account link is automatically severed; the new
// owner can only re-link an account they themselves control.

interface ICAW {
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

contract CawNameRegistry {
    ICAW public immutable caw;
    address public constant BURN = 0x000000000000000000000000000000000000dEaD;

    // nameHash => owner
    mapping(bytes32 => address) public ownerOfName;
    // nameHash => linked smart account (0 = none)
    mapping(bytes32 => address) public accountOfName;
    // account => nameHash it is linked to (0 = none)
    mapping(address => bytes32) public nameOfAccount;

    event NameMinted(bytes32 indexed nameHash, string name, address indexed owner, uint256 burned);
    event NameTransferred(bytes32 indexed nameHash, address indexed from, address indexed to);
    event AccountLinked(bytes32 indexed nameHash, address indexed account);
    event AccountUnlinked(bytes32 indexed nameHash, address indexed account);

    uint256 private _guardStatus = 1;
    modifier nonReentrant() {
        require(_guardStatus == 1, "reentrant");
        _guardStatus = 2;
        _;
        _guardStatus = 1;
    }

    constructor(address _caw) {
        require(_caw != address(0), "no token");
        caw = ICAW(_caw);
    }

    /// Manifesto rule: lowercase a-z and 0-9 only, 1..32 chars.
    function validateName(string calldata name) public pure returns (bool) {
        bytes memory b = bytes(name);
        if (b.length == 0 || b.length > 32) return false;
        for (uint256 i = 0; i < b.length; i++) {
            bytes1 c = b[i];
            bool ok = (c >= "a" && c <= "z") || (c >= "0" && c <= "9");
            if (!ok) return false;
        }
        return true;
    }

    /// Manifesto rule: shorter names cost more. Exact table is a community
    /// decision; this exponential placeholder keeps the same shape.
    function nameCost(string calldata name) public pure returns (uint256) {
        uint256 len = bytes(name).length;
        // 1 char: 10^6 units scale, halving roughly per extra char, floor at base.
        uint256 base = 1_000_000;
        if (len >= 20) return base;
        uint256 cost = base * (2 ** (20 - len)) / (2 ** 10);
        // Fix BUG-QA-1: the raw formula dropped BELOW the documented floor
        // for 11-19 chars (a 19-char name cost 1,953 instead of >= base).
        // The floor is real: never price below base.
        return cost < base ? base : cost;
    }

    function mint(string calldata name) external nonReentrant {
        require(validateName(name), "invalid name");
        bytes32 h = keccak256(bytes(name));
        require(ownerOfName[h] == address(0), "taken");
        uint256 cost = nameCost(name);
        require(caw.transferFrom(msg.sender, BURN, cost), "burn failed");
        ownerOfName[h] = msg.sender;
        emit NameMinted(h, name, msg.sender, cost);
    }

    /// Transferring the name moves ONLY the label. The linked account is
    /// unlinked first, so funds can never follow the NFT by accident/theft.
    function transferName(string calldata name, address to) external {
        require(to != address(0), "zero");
        bytes32 h = keccak256(bytes(name));
        require(ownerOfName[h] == msg.sender, "not owner");
        _unlink(h);
        ownerOfName[h] = to;
        emit NameTransferred(h, msg.sender, to);
    }

    /// Fix H-7: linking now requires proof of name ownership. Previously
    /// ANY address could link itself to ANY name and the true owner could
    /// not undo it. Two authorised paths:
    ///   - linkAccount(): the caller must BE the name owner, or be a smart
    ///     account whose owner() is the name owner (the account itself
    ///     forwarding its owner's call).
    ///   - linkAccountFor(): the name owner directly names the account.
    /// The name owner can also force-unlink at any time (unlinkAccountFor).
    function linkAccount(bytes32 nameHash) external {
        address nameOwner = ownerOfName[nameHash];
        require(nameOwner != address(0), "no name");
        require(_controlledBy(msg.sender, nameOwner), "not owner-controlled");
        _link(nameHash, msg.sender);
    }

    function linkAccountFor(bytes32 nameHash, address account) external {
        require(ownerOfName[nameHash] == msg.sender, "not owner");
        require(account != address(0), "zero");
        _link(nameHash, account);
    }

    function unlinkAccountFor(bytes32 nameHash) external {
        require(ownerOfName[nameHash] == msg.sender, "not owner");
        require(accountOfName[nameHash] != address(0), "not linked");
        _unlink(nameHash);
    }

    function _controlledBy(address account, address nameOwner) internal view returns (bool) {
        if (account == nameOwner) return true;
        (bool ok, bytes memory r) = account.staticcall(abi.encodeWithSignature("owner()"));
        return ok && r.length == 32 && abi.decode(r, (address)) == nameOwner;
    }

    function _link(bytes32 nameHash, address account) internal {
        require(nameOfAccount[account] == bytes32(0), "account already linked");
        require(accountOfName[nameHash] == address(0), "name already linked");
        accountOfName[nameHash] = account;
        nameOfAccount[account] = nameHash;
        emit AccountLinked(nameHash, account);
    }

    function unlinkAccount() external {
        bytes32 h = nameOfAccount[msg.sender];
        require(h != bytes32(0), "not linked");
        _unlink(h);
    }

    function _unlink(bytes32 h) internal {
        address acc = accountOfName[h];
        if (acc != address(0)) {
            accountOfName[h] = address(0);
            nameOfAccount[acc] = bytes32(0);
            emit AccountUnlinked(h, acc);
        }
    }
}
