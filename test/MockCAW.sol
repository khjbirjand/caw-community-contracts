// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// TEST ONLY minimal ERC-20 stand-in for CAW, used by the local test
// suite. It is not the real CAW token. NEVER deploy it on a live
// network: mint() is permissionless by design for tests, so a deployed
// copy would be a worthless, freely mintable token that could be
// mistaken for CAW.
contract MockCAW {
    string public name = "Mock CAW";
    string public symbol = "CAW";
    uint8 public decimals = 18;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
        totalSupply += amount;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "balance");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(balanceOf[from] >= amount, "balance");
        require(allowance[from][msg.sender] >= amount, "allowance");
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}
