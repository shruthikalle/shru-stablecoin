pragma solidity ^0.8.18;
import {DecentralizedStableCoin} from "./DecentralizedStableCoin.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/interfaces/AggregatorV3Interface.sol";

/**
 * @title DSC Engine
 * @author Srishruthik Alle
 * @notice
 * This simple implementation has tokens that maintain a
 *  1 token == $1 PEG
 * This stablecojn has the properties:
 * - Exogenous Collateral
 * Dollar Pegged
 * algorthiically pegged
 *
 * Similar to DAI. If DAI had no goverenance, no fees, and was only bakced by
 * WETH, WBTC
 * LOSELY based on MaakerDAO (DAI) system
 */
contract DSCEngine is ReentrancyGuard {
    //Errors

    error DSCEngine__AmountMustBeMoreThanZero();
    error DSCEngine__TokenAddressesAndPriceFeedAddressesMustBeSameLength();
    error DSCEngine__TokenNotAllowed();
    error DSCEngine__FailedToTransferCollateral();
    error DSCEngine__HealthFactorIsBelowThreshold();
    error DSCEngine__FailedToMintShruCoin();
    // state variables

    mapping(address token => address priceFeed) private s_priceFeeds;
    mapping(address user => mapping(address token => uint256 amount)) private s_collateralDeposited;
    mapping(address user => uint256 amountShruCoinMinted) private s_shruCoinMinted;
    address[] private s_collateralTokens;
    DecentralizedStableCoin private immutable i_shruCoin;

    // EVENTS
    event CollateralDeposited(address indexed user, address indexed tokenCollateralAddress, uint256 amountCollateral);
    // Modifiers
    modifier moreThanZero(uint256 amount) {
        if (amount <= 0) {
            revert DSCEngine__AmountMustBeMoreThanZero();
        }
        _;
    }

    modifier isAllowedToken(address token) {
        if (s_priceFeeds[token] == address(0)) {
            revert DSCEngine__TokenNotAllowed();
        }
        _;
    }

    //Constructor

    constructor(address[] memory tokenAddresses, address[] memory priceFeedAddresses, address shruAddress) {
        if (tokenAddresses.length != priceFeedAddresses.length) {
            revert DSCEngine__TokenAddressesAndPriceFeedAddressesMustBeSameLength();
        } // todo

        for (uint256 i = 0; i < tokenAddresses.length; i++) {
            s_priceFeeds[tokenAddresses[i]] = priceFeedAddresses[i];
            s_collateralTokens.push(tokenAddresses[i]);
        }
        i_shruCoin = DecentralizedStableCoin(shruAddress);
    }

    function depositCollateralAndMintShruCoinForCollateral(address tokenCollateralAddress, uint256 amountCollateral, uint256 amountShru) external {
        depositCollateral(tokenCollateralAddress, amountCollateral);
        mintShru(amountShru);
    }

    /**
     * @notice
     * @param tokenCollateralAddress  The address of the collateral token (e.g., WETH, WBTC)
     * @param amountCollateral The amount of collateral to be deposited (in the smallest unit, e.g., wei for ETH)
     */
    function depositCollateral(address tokenCollateralAddress, uint256 amountCollateral)
        public
        moreThanZero(amountCollateral)
        isAllowedToken(tokenCollateralAddress)
        nonReentrant
    {
        s_collateralDeposited[msg.sender][tokenCollateralAddress] += amountCollateral;
        emit CollateralDeposited(msg.sender, tokenCollateralAddress, amountCollateral);
        bool success = IERC20(tokenCollateralAddress).transferFrom(msg.sender, address(this), amountCollateral);

        if (!success) {
            revert DSCEngine__FailedToTransferCollateral();
        }
    }
    // 
    function redeemCollateral(address tokenCollateralAddress, uint256 amountCollateral) external nonReentrant moreThanZero(amountCollateral) isAllowedToken(tokenCollateralAddress) {
        s_collateralDeposited[msg.sender][tokenCollateralAddress] -= amountCollateral;
        _revertIfHealthFactorIsBroken(msg.sender);
        bool success = IERC20(tokenCollateralAddress).transfer(msg.sender, amountCollateral);
        if (!success) {
            revert DSCEngine__FailedToTransferCollateral();
        }


    }

    function mintShru(uint256 amountToMint) public moreThanZero(amountToMint) nonReentrant {
        s_shruCoinMinted[msg.sender] += amountToMint;
        // if they minted too much ($150 DSC, $100ETH)
        _revertIfHealthFactorIsBroken(msg.sender);
        bool minted = i_shruCoin.mint(msg.sender, amountToMint);
        if (!minted) {
            revert DSCEngine__FailedToMintShruCoin();
        }
    }

    function redeemCollateralToShruCoin() external {}
    function burnShruCoin() external {}

    function liquidate() external {
        //liquidate if Wrapped asset > ShruCoin

        // we set a threshold for liqudation to make sure
        // lets do 150
    }

    

    // private + internal functions
    function _getAccountInformation(address user)
        private
        view
        returns (uint256 totalShruMinted, uint256 collateralValueInUsd)
    {
        totalShruMinted = s_shruCoinMinted[user];
        collateralValueInUsd = getAccountCollateralValueInUsd(user);
    }

    /*
    *
    *
    */
    function _healthFactor(address user) private view returns (uint256) {
        (uint256 totalShruMinted, uint256 collateralValueInUsd) = _getAccountInformation(user);
        if (totalShruMinted == 0) return type(uint256).max;
        uint256 SHRUCOIN_LIQUIDATION_THRESHOLD = 50; //200%
        uint256 collateralAdjustedForThreshold = (collateralValueInUsd * 100) / SHRUCOIN_LIQUIDATION_THRESHOLD;
        return (collateralAdjustedForThreshold * 1e18) / totalShruMinted;
    }

    function _revertIfHealthFactorIsBroken(address user) internal view {
        uint256 healthFactor = _healthFactor(user);
        if (healthFactor < 1e18) {
            revert DSCEngine__HealthFactorIsBelowThreshold();
        }
    }

    // public + External functions

    function getAccountCollateralValueInUsd(address user) public view returns (uint256 totalCollateralValueInUsd) {
        for (uint256 i = 0; i < s_collateralTokens.length; i++) {
            address token = s_collateralTokens[i];
            uint256 amount = s_collateralDeposited[user][token];
            totalCollateralValueInUsd += getUsdValue(token, amount);
        }
    }

    function getUsdValue(address token, uint256 amount) public view returns (uint256) {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(s_priceFeeds[token]);
        (, int256 price,,,) = priceFeed.latestRoundData();
        return uint256(price) * 1e10 * amount / 1e18;
    }

    function getTokenAmountFromUsd(address token, uint256 usdAmountInWei) public view returns (uint256) {
        AggregatorV3Interface priceFeed = AggregatorV3Interface(s_priceFeeds[token]);
        (, int256 price,,,) = priceFeed.latestRoundData();
        return usdAmountInWei * 1e18 / (uint256(price) * 1e10);
    }

    function getAccountInformation(address user) public view returns (uint256 totalShruMinted, uint256 collateralValueInUsd) {
        return _getAccountInformation(user);
    }

    function getHealthFactor(address user) public view returns (uint256) {
        return _healthFactor(user);
    }
}
