// SPDX-License-Identifier: MIT
pragma solidity ^0.8.18;

import {Test, console} from "forge-std/Test.sol";
import {DeployShru} from "../../script/DeployShru.s.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {ERC20Mock} from "@openzeppelin/contracts/mocks/token/ERC20Mock.sol";

contract DSCEngineTest is Test {
    DeployShru deployer;
    DecentralizedStableCoin shruCoin;
    DSCEngine engine;
    HelperConfig helperConfig;

    address wethUsdPriceFeed;
    address wbtcUsdPriceFeed;
    address weth;
    address wbtc;

    address public USER = makeAddr("user");
    uint256 public constant AMOUNT_COLLATERAL = 10 ether;
    uint256 public constant STARTING_ERC20_BALANCE = 10 ether;

    function setUp() public {
        deployer = new DeployShru();
        (shruCoin, engine, helperConfig) = deployer.run();
        (wethUsdPriceFeed, wbtcUsdPriceFeed, weth, wbtc,) = helperConfig.activeNetworkConfig();

        ERC20Mock(weth).mint(USER, STARTING_ERC20_BALANCE);
    }

    ////////////////////
    // Constructor    //
    ////////////////////

    address[] public tokenAddresses;
    address[] public priceFeedAddresses;

    function testRevertsIfTokenLengthDoesntMatchPriceFeeds() public {
        tokenAddresses.push(weth);
        priceFeedAddresses.push(wethUsdPriceFeed);
        priceFeedAddresses.push(wbtcUsdPriceFeed);
        vm.expectRevert(DSCEngine.DSCEngine__TokenAddressesAndPriceFeedAddressesMustBeSameLength.selector);
        new DSCEngine(tokenAddresses, priceFeedAddresses, address(shruCoin));
    }

    ////////////////////
    // Price Tests    //
    ////////////////////

    function testGetUsdValue() public view {
        uint256 ethAmount = 15e18;
        // 15e18 * $2000/ETH = $30,000e18
        uint256 expectedUsd = 30000e18;
        uint256 actualUsd = engine.getUsdValue(weth, ethAmount);
        assertEq(actualUsd, expectedUsd);
    }

    function testGetTokenAmountFromUsd() public view {
        uint256 usdAmount = 100 ether;
        // $100 / $2000 per ETH = 0.05 ETH
        uint256 expectedWeth = 0.05 ether;
        uint256 actualWeth = engine.getTokenAmountFromUsd(weth, usdAmount);
        assertEq(actualWeth, expectedWeth);
    }

    ///////////////////////////////
    // depositCollateral Tests   //
    ///////////////////////////////

    function testRevertsIfCollateralZero() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        vm.expectRevert(DSCEngine.DSCEngine__AmountMustBeMoreThanZero.selector);
        engine.depositCollateral(weth, 0);
        vm.stopPrank();
    }

    function testRevertsWithUnapprovedCollateral() public {
        ERC20Mock fakeToken = new ERC20Mock();
        fakeToken.mint(USER, AMOUNT_COLLATERAL);
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__TokenNotAllowed.selector);
        engine.depositCollateral(address(fakeToken), AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    modifier depositedCollateral() {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
        _;
    }

    function testCanDepositCollateralAndGetAccountInfo() public depositedCollateral {
        (uint256 totalShruMinted, uint256 collateralValueInUsd) = engine.getAccountInformation(USER);
        uint256 expectedTotalShruMinted = 0;
        uint256 expectedCollateralValueInUsd = engine.getUsdValue(weth, AMOUNT_COLLATERAL);
        assertEq(totalShruMinted, expectedTotalShruMinted);
        assertEq(collateralValueInUsd, expectedCollateralValueInUsd);
    }

    function testDepositCollateralEmitsEvent() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        vm.expectEmit(true, true, false, true);
        emit DSCEngine.CollateralDeposited(USER, weth, AMOUNT_COLLATERAL);
        engine.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    ///////////////////////////////
    // mintShru Tests            //
    ///////////////////////////////

    function testRevertsIfMintAmountIsZero() public depositedCollateral {
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__AmountMustBeMoreThanZero.selector);
        engine.mintShru(0);
        vm.stopPrank();
    }

    function testCanMintShru() public depositedCollateral {
        vm.startPrank(USER);
        // collateral = 10 ETH = $20,000. At 200% ratio, can mint max $10,000
        engine.mintShru(100 ether);
        vm.stopPrank();
        assertEq(shruCoin.balanceOf(USER), 100 ether);
    }

    function testRevertsIfMintBreaksHealthFactor() public depositedCollateral {
        // 10 ETH = $20,000, adjusted collateral = $40,000 (threshold math), max mintable = $40,000
        // minting $40,001 breaks health factor below 1e18
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__HealthFactorIsBelowThreshold.selector);
        engine.mintShru(40001 ether);
        vm.stopPrank();
    }

    ///////////////////////////////
    // redeemCollateral Tests    //
    ///////////////////////////////

    function testRevertsRedeemIfHealthFactorBreaks() public depositedCollateral {
        vm.startPrank(USER);
        engine.mintShru(5000 ether);
        // trying to redeem all collateral while having debt breaks health factor
        vm.expectRevert(DSCEngine.DSCEngine__HealthFactorIsBelowThreshold.selector);
        engine.redeemCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    function testCanRedeemCollateral() public depositedCollateral {
        vm.startPrank(USER);
        engine.redeemCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
        assertEq(ERC20Mock(weth).balanceOf(USER), STARTING_ERC20_BALANCE);
    }

    ///////////////////////////////
    // Health Factor Tests       //
    ///////////////////////////////

    function testHealthFactorIsMaxWhenNoDebt() public depositedCollateral {
        uint256 healthFactor = engine.getHealthFactor(USER);
        assertEq(healthFactor, type(uint256).max);
    }

    function testHealthFactorIsCorrect() public depositedCollateral {
        vm.startPrank(USER);
        engine.mintShru(5000 ether);
        vm.stopPrank();
        // collateral = 10 ETH = $20,000
        // collateralAdjusted = (20000e18 * 100) / 50 = 40000e18
        // health factor = 40000e18 * 1e18 / 5000e18 = 8e18
        uint256 healthFactor = engine.getHealthFactor(USER);
        assertEq(healthFactor, 8e18);
    }

    /////////////////////////////////////////////
    // depositCollateralAndMintShru Tests      //
    /////////////////////////////////////////////

    function testCanDepositAndMintInOneTransaction() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(engine), AMOUNT_COLLATERAL);
        engine.depositCollateralAndMintShruCoinForCollateral(weth, AMOUNT_COLLATERAL, 100 ether);
        vm.stopPrank();
        assertEq(shruCoin.balanceOf(USER), 100 ether);
    }
}
