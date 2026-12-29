// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IMDPICKS} from "../src/IMDPICKS.sol";
import {Vm} from "./helpers/Vm.sol";

uint256 constant FIXED_SUPPLY = 1_000_000_000e18;
uint256 constant ACTORS = 3;

contract IMDPICKSHandler {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    IMDPICKS public immutable token;
    address[ACTORS] public actors;
    mapping(address => uint256) public expectedBalance;
    mapping(address => mapping(address => uint256)) public expectedAllowance;
    bool public unexpectedCallResult;

    constructor() {
        token = new IMDPICKS();
        actors = [address(this), address(0xA11CE), address(0xB0B)];
        uint256 share = FIXED_SUPPLY / ACTORS;
        expectedBalance[address(this)] = FIXED_SUPPLY;
        for (uint256 i = 1; i < ACTORS; ++i) {
            require(token.transfer(actors[i], share));
            _move(address(this), actors[i], share);
        }
    }

    function transfer(uint8 senderIndex, uint8 recipientIndex, uint256 seed) external {
        address from = actors[senderIndex % ACTORS];
        address to = actors[recipientIndex % ACTORS];
        uint256 balance = expectedBalance[from];
        uint256 amount = _amount(balance, seed);
        bool allowed = amount <= balance;
        _callAs(from, abi.encodeCall(token.transfer, (to, amount)), allowed);
        if (allowed) _move(from, to, amount);
    }

    function approve(uint8 ownerIndex, uint8 spenderIndex, uint256 seed) external {
        address owner = actors[ownerIndex % ACTORS];
        address spender = actors[spenderIndex % ACTORS];
        uint256 amount = _amount(expectedBalance[owner], seed);
        _callAs(owner, abi.encodeCall(token.approve, (spender, amount)), true);
        expectedAllowance[owner][spender] = amount;
    }

    function transferFrom(uint8 ownerIndex, uint8 spenderIndex, uint8 recipientIndex, uint256 seed) external {
        address owner = actors[ownerIndex % ACTORS];
        address spender = actors[spenderIndex % ACTORS];
        address to = actors[recipientIndex % ACTORS];
        uint256 grant = expectedAllowance[owner][spender];
        uint256 balance = expectedBalance[owner];
        uint256 limit = grant < balance ? grant : balance;
        uint256 amount = _amount(limit, seed);
        bool allowed = amount <= limit;
        _callAs(spender, abi.encodeCall(token.transferFrom, (owner, to, amount)), allowed);
        if (allowed) {
            _move(owner, to, amount);
            if (grant != type(uint256).max) expectedAllowance[owner][spender] = grant - amount;
        }
    }

    // Sample both sides of the spending limit as well as amounts in its interior.
    // The limit is capped by a modeled balance, even for an infinite approval.
    function _amount(uint256 limit, uint256 seed) private pure returns (uint256) {
        uint256 mode = seed % 8;
        if (mode == 0) return 0;
        if (mode == 1) return 1;
        if (mode == 2) return limit;
        if (mode == 3) return limit + 1;
        if (mode == 4) return type(uint256).max;
        return (seed / 8) % (limit + 1);
    }

    function _move(address from, address to, uint256 amount) private {
        expectedBalance[from] -= amount;
        expectedBalance[to] += amount;
    }

    function _callAs(address sender, bytes memory data, bool shouldSucceed) private {
        vm.prank(sender);
        (bool success, bytes memory result) = address(token).call(data);
        // Keep mismatches observable even when Foundry allows handler reverts.
        if (success != shouldSucceed || (success && keccak256(result) != keccak256(abi.encode(true)))) {
            unexpectedCallResult = true;
        }
    }
}

contract IMDPICKSInvariantTest {
    IMDPICKSHandler private handler;
    IMDPICKS private token;

    function setUp() public {
        handler = new IMDPICKSHandler();
        token = handler.token();
    }

    // Foundry uses this hook to direct every action through the modeled accounts.
    function targetContracts() public view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    /// forge-config: default.invariant.runs = 256
    /// forge-config: default.invariant.depth = 64
    function invariant_fixedSupplyBalancesAndSpendingAuthority() public view {
        require(!handler.unexpectedCallResult(), "token call disagreed with its spending limit or return value");
        uint256 sum;
        for (uint256 i; i < ACTORS; ++i) {
            address owner = handler.actors(i);
            uint256 balance = token.balanceOf(owner);
            require(balance == handler.expectedBalance(owner), "holder balance differs from expected");
            sum += balance;
            for (uint256 j; j < ACTORS; ++j) {
                address spender = handler.actors(j);
                require(
                    token.allowance(owner, spender) == handler.expectedAllowance(owner, spender), "allowance mismatch"
                );
            }
        }
        require(token.totalSupply() == FIXED_SUPPLY, "supply changed after deployment");
        require(sum == FIXED_SUPPLY, "holder balances do not conserve supply");
    }
}
