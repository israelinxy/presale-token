// SPDX-License-Identifier: MIT

pragma solidity 0.8.24;

import "../../lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";

/**
 * @title MockERC20
 * @notice Mock ERC20 token used for testing the presale contract.
 * @dev Allows unrestricted token minting for testing purposes only.
 */
contract MockERC20 is ERC20 {
    /**
     * @notice Initializes the token name and symbol.
     */
    constructor() ERC20("GALLIPAT", "GLT") {}

    /**
     * @notice Mints tokens to the specified address.
     * @param to_ Address that receives the minted tokens.
     * @param amount_ Amount of tokens to mint.
     */
    function mint(address to_, uint256 amount_) external {
        _mint(to_, amount_);
    }
}
