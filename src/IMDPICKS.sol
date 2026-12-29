// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @notice Fixed-supply ERC-20 with the standard 18 decimals.
contract IMDPICKS is ERC20 {
    uint256 private constant SUPPLY = 1_000_000_000 * 10 ** 18;

    /// @dev The launch factory is the immediate deployer and handles all distribution.
    constructor() ERC20("IMDPICKS", "IMDPICKS") {
        _mint(msg.sender, SUPPLY);
    }
}
