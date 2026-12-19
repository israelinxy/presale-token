// SPDX-License-Identifier: MIT

pragma solidity 0.8.24;

import "../lib/forge-std/src/Test.sol";
import "../src/Presale.sol";
import "./mocks/MockERC20.sol";

contract PresaleTest is Test {
    Presale presale;
    MockERC20 saleToken;

    address saleTokenAddress_;
    address usdtAddress_ = 0xFd086bC7CD5C481DCC9C85ebE478A1C0b69FCbb9;
    address usdcAddress_ = 0xaf88d065e77c8cC2239327C5EDb3A432268e5831;
    address fundsReceiverAdress_;
    address dataFeedAddress_ = 0x639Fe6ab55C921f74e7fac1ee960C0B6293ba612;

    address user;

    uint256 maxSellingAmount_ = 30000000 * 1e18;
    uint256[3][3] phases_;
    uint256 startingTime_;
    uint256 endingTime_;

    function setUp() public {
        string memory arbitrumRPCUrl = vm.envString("ARBITRUM_RPC_URL");
        vm.createSelectFork(arbitrumRPCUrl);

        fundsReceiverAdress_ = makeAddr("fundsReceiver");
        user = makeAddr("buyer");

        assertEq(fundsReceiverAdress_.code.length, 0);
        assertEq(user.code.length, 0);

        phases_[0] = [10000000 * 1e18, 0.0005 * 1e6, block.timestamp + 1000];
        phases_[1] = [20000000 * 1e18, 0.001 * 1e6, block.timestamp + 3000];
        phases_[2] = [30000000 * 1e18, 0.0015 * 1e6, block.timestamp + 5000];

        startingTime_ = block.timestamp;
        endingTime_ = block.timestamp + 5000;

        saleToken = new MockERC20();
        saleTokenAddress_ = address(saleToken);

        saleToken.mint(address(this), maxSellingAmount_);

        // Predict the address of the next deployed contract.
        uint64 nonce = vm.getNonce(address(this));
        address predictedPresaleAddress = vm.computeCreateAddress(address(this), nonce);

        // Approve the presale contract before deployment.
        saleToken.approve(predictedPresaleAddress, maxSellingAmount_);

        // Deploy the presale using CREATE.
        presale = new Presale(
            saleTokenAddress_,
            usdtAddress_,
            usdcAddress_,
            fundsReceiverAdress_,
            dataFeedAddress_,
            maxSellingAmount_,
            phases_,
            startingTime_,
            endingTime_
        );

        // Verify that the predicted and deployed addresses match.
        assertEq(address(presale), predictedPresaleAddress);
    }

    // =============================================================
    //                         CONSTRUCTOR
    // =============================================================

    function testConstructor() public view {
        assertEq(presale.owner(), address(this));
        assertEq(presale.saleTokenAddress(), saleTokenAddress_);
        assertEq(presale.usdtAddress(), usdtAddress_);
        assertEq(presale.usdcAddress(), usdcAddress_);
        assertEq(presale.fundsReceiverAdress(), fundsReceiverAdress_);
        assertEq(presale.dataFeedAddress(), dataFeedAddress_);
        assertEq(presale.maxSellingAmount(), maxSellingAmount_);
        assertEq(presale.startingTime(), startingTime_);
        assertEq(presale.endingTime(), endingTime_);
        assertEq(presale.totalSold(), 0);
        assertEq(presale.currentPhase(), 0);
        assertEq(saleToken.balanceOf(address(presale)), maxSellingAmount_);

        for (uint256 i = 0; i < 3; i++) {
            for (uint256 j = 0; j < 3; j++) {
                assertEq(presale.phases(i, j), phases_[i][j]);
            }
        }
    }

    function testRevertIncorrectPresaleTimes() public {
        vm.expectRevert("Incorrect presale times");
        new Presale(
            saleTokenAddress_,
            usdtAddress_,
            usdcAddress_,
            fundsReceiverAdress_,
            dataFeedAddress_,
            maxSellingAmount_,
            phases_,
            startingTime_,
            startingTime_
        );
    }

    // =============================================================
    //                          BLACKLIST
    // =============================================================

    function testBlacklistAndRemoveBlacklist() public {
        presale.blacklist(user);
        assertTrue(presale.isBlacklisted(user));

        presale.removeBlacklist(user);
        assertFalse(presale.isBlacklisted(user));
    }

    // =============================================================
    //                     STABLECOIN PURCHASES
    // =============================================================

    function testBuyWithStableCoin() public {
        uint256 amount = 100 * 1e6;
        uint256 expectedTokens = 200000 * 1e18;

        deal(usdtAddress_, user, amount);
        deal(usdcAddress_, user, amount);

        uint256 initialUSDTBalance = IERC20(usdtAddress_).balanceOf(fundsReceiverAdress_);
        uint256 initialUSDCBalance = IERC20(usdcAddress_).balanceOf(fundsReceiverAdress_);

        vm.startPrank(user);

        IERC20(usdtAddress_).approve(address(presale), amount);
        presale.buyWithStableCoin(usdtAddress_, amount);

        IERC20(usdcAddress_).approve(address(presale), amount);
        presale.buyWithStableCoin(usdcAddress_, amount);

        vm.stopPrank();

        assertEq(presale.userTokenBalance(user), expectedTokens * 2);
        assertEq(presale.totalSold(), expectedTokens * 2);
        assertEq(IERC20(usdtAddress_).balanceOf(fundsReceiverAdress_), initialUSDTBalance + amount);
        assertEq(IERC20(usdcAddress_).balanceOf(fundsReceiverAdress_), initialUSDCBalance + amount);
        assertEq(IERC20(usdtAddress_).balanceOf(user), 0);
        assertEq(IERC20(usdcAddress_).balanceOf(user), 0);
    }

    function testRevertBuyWithStableCoinBlacklisted() public {
        presale.blacklist(user);

        vm.expectRevert("User is blacklisted");
        vm.prank(user);
        presale.buyWithStableCoin(usdtAddress_, 100 * 1e6);
    }

    function testRevertBuyWithStableCoinInactivePresale() public {
        vm.warp(startingTime_ - 1);

        vm.expectRevert("Presale is not active");
        vm.prank(user);
        presale.buyWithStableCoin(usdtAddress_, 100 * 1e6);

        vm.warp(endingTime_ + 1);

        vm.expectRevert("Presale is not active");
        vm.prank(user);
        presale.buyWithStableCoin(usdtAddress_, 100 * 1e6);
    }

    function testRevertBuyWithInvalidStableCoin() public {
        vm.expectRevert("Invalid payment token");
        vm.prank(user);
        presale.buyWithStableCoin(saleTokenAddress_, 100 * 1e18);
    }

    function testRevertBuyWithStableCoinZeroAmount() public {
        vm.expectRevert("Invalid payment amount");
        vm.prank(user);
        presale.buyWithStableCoin(usdtAddress_, 0);
    }

    function testRevertBuyWithStableCoinPhaseLimitExceeded() public {
        uint256 amount = 6000 * 1e6;

        vm.expectRevert("Phase selling limit exceeded");
        vm.prank(user);
        presale.buyWithStableCoin(usdtAddress_, amount);
    }

    // =============================================================
    //                        ETH PURCHASES
    // =============================================================

    function testBuyWithEther() public {
        uint256 amount = 1 ether;
        uint256 expectedTokens = 4000000 * 1e18;

        mockOraclePrice(2000 * 1e8, block.timestamp);

        vm.deal(user, amount);
        vm.deal(fundsReceiverAdress_, 0);

        vm.prank(user);
        presale.buyWithEther{value: amount}();

        assertEq(presale.userTokenBalance(user), expectedTokens);
        assertEq(presale.totalSold(), expectedTokens);
        assertEq(fundsReceiverAdress_.balance, amount);
        assertEq(user.balance, 0);
        assertEq(address(presale).balance, 0);
    }

    function testRevertBuyWithEtherBlacklisted() public {
        presale.blacklist(user);
        vm.deal(user, 1 ether);

        vm.expectRevert("User is blacklisted");
        vm.prank(user);
        presale.buyWithEther{value: 1 ether}();
    }

    function testRevertBuyWithEtherInactivePresale() public {
        vm.deal(user, 1 ether);
        vm.warp(startingTime_ - 1);

        vm.expectRevert("Presale is not active");
        vm.prank(user);
        presale.buyWithEther{value: 1 ether}();

        vm.warp(endingTime_ + 1);

        vm.expectRevert("Presale is not active");
        vm.prank(user);
        presale.buyWithEther{value: 1 ether}();
    }

    function testRevertBuyWithEtherZeroAmount() public {
        vm.expectRevert("Invalid payment amount");
        vm.prank(user);
        presale.buyWithEther{value: 0}();
    }

    // =============================================================
    //                         PHASE CHANGES
    // =============================================================

    function testPhaseChangeByTime() public {
        uint256 amount = 100 * 1e6;

        deal(usdtAddress_, user, amount * 3);

        vm.startPrank(user);
        IERC20(usdtAddress_).approve(address(presale), amount * 3);

        presale.buyWithStableCoin(usdtAddress_, amount);

        assertEq(presale.currentPhase(), 0);
        assertEq(presale.userTokenBalance(user), 200000 * 1e18);

        vm.warp(startingTime_ + 1000);

        presale.buyWithStableCoin(usdtAddress_, amount);

        assertEq(presale.currentPhase(), 1);
        assertEq(presale.userTokenBalance(user), 300000 * 1e18);

        vm.warp(startingTime_ + 3000);

        presale.buyWithStableCoin(usdtAddress_, amount);

        uint256 phase2Tokens = amount * 1e12 * 1e6 / phases_[2][1];

        assertEq(presale.currentPhase(), 2);
        assertEq(presale.userTokenBalance(user), 300000 * 1e18 + phase2Tokens);

        vm.stopPrank();
    }

    function testPhaseChangeByAmount() public {
        uint256 phase0Amount = 5000 * 1e6;
        uint256 phase1Amount = 10000 * 1e6;
        uint256 phase2Amount = 15000 * 1e6;
        uint256 totalAmount = phase0Amount + phase1Amount + phase2Amount;

        deal(usdtAddress_, user, totalAmount);

        vm.startPrank(user);
        IERC20(usdtAddress_).approve(address(presale), totalAmount);

        presale.buyWithStableCoin(usdtAddress_, phase0Amount);

        assertEq(presale.currentPhase(), 1);
        assertEq(presale.totalSold(), 10000000 * 1e18);

        presale.buyWithStableCoin(usdtAddress_, phase1Amount);

        assertEq(presale.currentPhase(), 2);
        assertEq(presale.totalSold(), 20000000 * 1e18);

        presale.buyWithStableCoin(usdtAddress_, phase2Amount);

        assertEq(presale.currentPhase(), 2);
        assertEq(presale.totalSold(), maxSellingAmount_);

        vm.stopPrank();

        assertEq(presale.userTokenBalance(user), maxSellingAmount_);
    }

    // =============================================================
    //                            CLAIM
    // =============================================================

    function testClaim() public {
        uint256 amount = 100 * 1e6;
        uint256 expectedTokens = 200000 * 1e18;

        deal(usdtAddress_, user, amount);

        vm.startPrank(user);
        IERC20(usdtAddress_).approve(address(presale), amount);
        presale.buyWithStableCoin(usdtAddress_, amount);

        vm.warp(endingTime_ + 1);
        presale.claim();

        assertEq(saleToken.balanceOf(user), expectedTokens);
        assertEq(presale.userTokenBalance(user), 0);
        assertEq(saleToken.balanceOf(address(presale)), maxSellingAmount_ - expectedTokens);

        vm.stopPrank();
    }

    function testRevertClaimBeforeEnd() public {
        vm.expectRevert("Presale not ended");
        vm.prank(user);
        presale.claim();
    }

    // =============================================================
    //                         PRICE ORACLE
    // =============================================================

    function testRevertOracleInvalidPrice() public {
        mockOraclePrice(-1, block.timestamp);

        vm.expectRevert("Invalid oracle price");
        presale.getEtherPrice();

        mockOraclePrice(0, block.timestamp);

        vm.expectRevert("Invalid oracle price");
        presale.getEtherPrice();
    }

    function testRevertOracleInvalidTimestamp() public {
        mockOraclePrice(2000 * 1e8, 0);

        vm.expectRevert("Invalid oracle timestamp");
        presale.getEtherPrice();

        mockOraclePrice(2000 * 1e8, block.timestamp + 1);

        vm.expectRevert("Invalid oracle timestamp");
        presale.getEtherPrice();
    }

    function testRevertOracleStalePrice() public {
        mockOraclePrice(2000 * 1e8, block.timestamp - 3601);

        vm.expectRevert("Stale oracle price");
        presale.getEtherPrice();
    }

    // =============================================================
    //                     EMERGENCY WITHDRAWALS
    // =============================================================

    function testEmergencyERC20Withdraw() public {
        uint256 amount = 100 * 1e6;

        deal(usdtAddress_, address(presale), amount);

        uint256 initialBalance = IERC20(usdtAddress_).balanceOf(address(this));

        presale.emergencyERC20Withdraw(usdtAddress_, amount);

        assertEq(IERC20(usdtAddress_).balanceOf(address(this)), initialBalance + amount);
        assertEq(IERC20(usdtAddress_).balanceOf(address(presale)), 0);
    }

    function testRevertEmergencyERC20WithdrawSaleToken() public {
        vm.expectRevert("Cannot withdraw presale tokens");
        presale.emergencyERC20Withdraw(saleTokenAddress_, 1e18);
    }

    function testEmergencyETHWithdraw() public {
        uint256 amount = 1 ether;

        vm.deal(address(presale), amount);

        uint256 initialBalance = address(this).balance;

        presale.emergencyETHWithdraw();

        assertEq(address(this).balance, initialBalance + amount);
        assertEq(address(presale).balance, 0);
    }

    // =============================================================
    //                        HELPER FUNCTIONS
    // =============================================================

    /**
     * @notice Mocks the Chainlink ETH/USD price feed response.
     * @param price_ Mock ETH price with 8 decimals.
     * @param updatedAt_ Mock price update timestamp.
     */
    function mockOraclePrice(int256 price_, uint256 updatedAt_) private {
        vm.mockCall(
            dataFeedAddress_,
            abi.encodeWithSelector(IAggregator.latestRoundData.selector),
            abi.encode(uint80(1), price_, updatedAt_, updatedAt_, uint80(1))
        );
    }

    /// @notice Allows the test contract to receive ETH.
    receive() external payable {}
}
