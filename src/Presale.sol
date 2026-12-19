// SPDX-License-Identifier: MIT

pragma solidity 0.8.24;

import "../lib/openzeppelin-contracts/contracts/access/Ownable.sol";
import "../lib/openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import "../lib/openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import "./interfaces/IAggregator.sol";

/**
 * @title Presale
 * @notice Allows users to purchase presale tokens using ETH, USDT or USDC.
 * @dev Consists of three phases with different prices, cumulative selling limits and expiration times.
 */
contract Presale is Ownable {
    using SafeERC20 for IERC20;

    address public saleTokenAddress;
    address public usdtAddress;
    address public usdcAddress;
    address public fundsReceiverAdress;
    address public dataFeedAddress;

    uint256 public maxSellingAmount;
    uint256 public startingTime;
    uint256 public endingTime;
    uint256 public totalSold;
    uint256 public currentPhase;
    uint256 public constant MAX_PRICE_AGE = 1 hours;

    // [cumulative selling limit, token price, ending time]
    uint256[3][3] public phases;

    mapping(address => bool) public isBlacklisted;
    mapping(address => uint256) public userTokenBalance;

    /**
     * @notice Emitted when a user purchases presale tokens.
     * @param user Address of the buyer.
     * @param amount Amount of presale tokens purchased.
     */
    event tokenBuy(address user, uint256 amount);

    /**
     * @notice Initializes the presale and deposits the tokens for sale.
     * @param saleTokenAddress_ Address of the presale token.
     * @param usdtAddress_ Address of the USDT token.
     * @param usdcAddress_ Address of the USDC token.
     * @param fundsReceiverAdress_ Address that receives purchase funds.
     * @param dataFeedAddress_ Address of the ETH/USD price feed.
     * @param maxSellingAmount_ Maximum amount of tokens available for sale.
     * @param phases_ Configuration of the three presale phases.
     * @param startingTime_ Presale starting timestamp.
     * @param endingTime_ Presale ending timestamp.
     */
    constructor(
        address saleTokenAddress_,
        address usdtAddress_,
        address usdcAddress_,
        address fundsReceiverAdress_,
        address dataFeedAddress_,
        uint256 maxSellingAmount_,
        uint256[3][3] memory phases_,
        uint256 startingTime_,
        uint256 endingTime_
    ) Ownable(msg.sender) {
        saleTokenAddress = saleTokenAddress_;
        usdtAddress = usdtAddress_;
        usdcAddress = usdcAddress_;
        fundsReceiverAdress = fundsReceiverAdress_;
        dataFeedAddress = dataFeedAddress_;
        maxSellingAmount = maxSellingAmount_;
        phases = phases_;
        startingTime = startingTime_;
        endingTime = endingTime_;

        require(endingTime > startingTime, "Incorrect presale times");
        IERC20(saleTokenAddress_).safeTransferFrom(msg.sender, address(this), maxSellingAmount);
    }

    /**
     * @notice Adds a user to the blacklist.
     * @dev Only callable by the contract owner.
     * @param user_ Address to blacklist.
     */
    function blacklist(address user_) external onlyOwner {
        isBlacklisted[user_] = true;
    }

    /**
     * @notice Removes a user from the blacklist.
     * @dev Only callable by the contract owner.
     * @param user_ Address to remove from the blacklist.
     */
    function removeBlacklist(address user_) external onlyOwner {
        isBlacklisted[user_] = false;
    }

    /**
     * @notice Updates the current phase based on its expiration time.
     * @dev Multiple expired phases can be skipped.
     */
    function updatePhaseByTime() private {
        while (currentPhase < 2 && block.timestamp >= phases[currentPhase][2]) {
            currentPhase++;
        }
    }

    /**
     * @notice Validates the purchase against the current phase limit.
     * @dev Advances to the next phase when the current limit is reached.
     * @param amount_ Amount of presale tokens being purchased.
     */
    function checkCurrentPhase(uint256 amount_) private {
        require(amount_ > 0, "Invalid token amount");
        require(totalSold + amount_ <= phases[currentPhase][0], "Phase selling limit exceeded");

        if (currentPhase < 2 && totalSold + amount_ == phases[currentPhase][0]) {
            currentPhase++;
        }
    }

    /**
     * @notice Purchases presale tokens using USDT or USDC.
     * @dev Normalizes stablecoin amounts to 18 decimals.
     * @param tokenUsedToBuy_ Address of the payment token.
     * @param amount_ Amount of stablecoins used for the purchase.
     */
    function buyWithStableCoin(address tokenUsedToBuy_, uint256 amount_) external {
        require(!isBlacklisted[msg.sender], "User is blacklisted");
        require(block.timestamp >= startingTime && block.timestamp <= endingTime, "Presale is not active");
        require(tokenUsedToBuy_ == usdtAddress || tokenUsedToBuy_ == usdcAddress, "Invalid payment token");
        require(amount_ > 0, "Invalid payment amount");

        updatePhaseByTime();

        uint256 tokenAmountToReceive;

        if (ERC20(tokenUsedToBuy_).decimals() == 18) {
            tokenAmountToReceive = amount_ * 1e6 / phases[currentPhase][1];
        } else {
            tokenAmountToReceive =
                amount_ * 10 ** (18 - ERC20(tokenUsedToBuy_).decimals()) * 1e6 / phases[currentPhase][1];
        }

        checkCurrentPhase(tokenAmountToReceive);

        totalSold += tokenAmountToReceive;
        require(totalSold <= maxSellingAmount, "Sold out");

        userTokenBalance[msg.sender] += tokenAmountToReceive;

        IERC20(tokenUsedToBuy_).safeTransferFrom(msg.sender, fundsReceiverAdress, amount_);

        emit tokenBuy(msg.sender, tokenAmountToReceive);
    }

    /**
     * @notice Purchases presale tokens using ETH.
     * @dev Converts ETH into USD using the configured price feed.
     */
    function buyWithEther() external payable {
        require(!isBlacklisted[msg.sender], "User is blacklisted");
        require(block.timestamp >= startingTime && block.timestamp <= endingTime, "Presale is not active");
        require(msg.value > 0, "Invalid payment amount");

        updatePhaseByTime();

        uint256 usdValue = msg.value * getEtherPrice() / 1e18;
        uint256 tokenAmountToReceive = usdValue * 1e6 / phases[currentPhase][1];

        checkCurrentPhase(tokenAmountToReceive);

        totalSold += tokenAmountToReceive;
        require(totalSold <= maxSellingAmount, "Sold out");

        userTokenBalance[msg.sender] += tokenAmountToReceive;

        (bool success,) = fundsReceiverAdress.call{value: msg.value}("");
        require(success, "Transfer fail");

        emit tokenBuy(msg.sender, tokenAmountToReceive);
    }

    /**
     * @notice Allows users to claim purchased tokens after the presale.
     * @dev Clears the user's balance before transferring the tokens.
     */
    function claim() external {
        require(block.timestamp > endingTime, "Presale not ended");

        uint256 amount = userTokenBalance[msg.sender];
        delete userTokenBalance[msg.sender];

        IERC20(saleTokenAddress).safeTransfer(msg.sender, amount);
    }

    /**
     * @notice Returns the latest ETH/USD price.
     * @dev Assumes the price feed uses 8 decimals and normalizes it to 18 decimals.
     * @return ETH price in USD with 18 decimals.
     */
    function getEtherPrice() public view returns (uint256) {
        (, int256 price,, uint256 updatedAt,) = IAggregator(dataFeedAddress).latestRoundData();

        require(price > 0, "Invalid oracle price");
        require(updatedAt > 0 && updatedAt <= block.timestamp, "Invalid oracle timestamp");
        require(block.timestamp - updatedAt <= MAX_PRICE_AGE, "Stale oracle price");

        return uint256(price) * 1e10;
    }

    /**
     * @notice Allows the owner to recover ERC20 tokens.
     * @dev Presale tokens cannot be withdrawn using this function.
     * @param tokenAddress_ Address of the token to withdraw.
     * @param amount_ Amount of tokens to withdraw.
     */
    function emergencyERC20Withdraw(address tokenAddress_, uint256 amount_) external onlyOwner {
        require(tokenAddress_ != saleTokenAddress, "Cannot withdraw presale tokens");

        IERC20(tokenAddress_).safeTransfer(msg.sender, amount_);
    }

    /**
     * @notice Allows the owner to recover ETH held by the contract.
     * @dev Only callable by the contract owner.
     */
    function emergencyETHWithdraw() external onlyOwner {
        uint256 balance = address(this).balance;

        (bool success,) = msg.sender.call{value: balance}("");
        require(success, "Transfer fail");
    }
}
