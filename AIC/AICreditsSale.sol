// SPDX-License-Identifier: MIT

// Specifies the Solidity compiler version.
pragma solidity 0.8.34;

// Import statements for OpenZeppelin contracts used as dependencies.
import { PausableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/utils/PausableUpgradeable.sol";
import { OwnableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/access/OwnableUpgradeable.sol";
import { UUPSUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/proxy/utils/UUPSUpgradeable.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts@5.6.1/utils/ReentrancyGuard.sol";
import { Address } from "@openzeppelin/contracts@5.6.1/utils/Address.sol";
import "../common/Errors.sol";

/**
 * @title AICreditsSale — Upgradeable credits seller
 * @author Eduard Bokshorn
 * @custom:security-contact security@aitonft.io
 * @notice UUPS‑upgradeable, pausable contract to sell platform credits; owner can set price and withdraw proceeds.
 */
contract AICreditsSale is OwnableUpgradeable, PausableUpgradeable, UUPSUpgradeable, ReentrancyGuard {

    // ============ State Variables ============

    // Hard cap per buyCredits call.
    uint256 public constant MAX_CREDITS_PER_PURCHASE = 10_000_000;

    // Base/default price per credit (wei per credit).
    uint256 private _pricePerCredit;

    // Tiered pricing structure for bulk purchases.
    struct PriceTier { uint256 threshold; uint256 unitPrice; }
    PriceTier[] private _priceTiers;

    // Governance assumption: `owner()` and `_securityAddress` are intended to be
    // separate Safe multisigs with at least 2-of-3 signers.
    // Additional security address.
    address private _securityAddress;

    // ============ Events ============

    /* solhint-disable gas-indexed-events */
    /**
     * @notice Emitted when credits are purchased.
     * @param buyer The purchaser.
     * @param amount Number of credits.
     * @param totalPrice Total price paid.
     */
    event CreditsPurchased(address indexed buyer, uint256 amount, uint256 totalPrice);

    // ============ Initialization ============

    /**
     * @notice Initialize contract with the initial price per credit.
     * @param initialPricePerCredit The initial price for each credit.
     * @param additionalAddress Additional security address.
     * @dev This function replaces the constructor to allow for contract upgradeability.
     */
    function initialize(uint256 initialPricePerCredit, address additionalAddress) external initializer {
        if (additionalAddress == address(0)) revert ZeroAddress();
        __Ownable_init(msg.sender);
        __Pausable_init();
        _securityAddress = additionalAddress;
        _pricePerCredit = initialPricePerCredit;
    }

    /**
     * @notice Disable initialization on the implementation to prevent misuse.
     */
    constructor() {
        _disableInitializers();
    }

    // ============ Owner & Security Functions ============

    /**
     * @notice Modifier to check if the caller is the owner or the additional address.
     */
    modifier onlyOwnerOrSecurity() {
        if (!(msg.sender == owner() || msg.sender == _securityAddress)) revert NoPermission();
        _;
    }

    /**
     * @notice Sets a new owner or an additional address based on the caller.
     * @param newOwner The new owner of the contract.
     * @param newSecurityAddress The new additional address.
     */
    function setOwnerOrSecurityAddress(address newOwner, address newSecurityAddress) public onlyOwnerOrSecurity {
        if (msg.sender == owner()) {
            if (newSecurityAddress == address(0)) revert ZeroAddress();
            _securityAddress = newSecurityAddress;
        } else if (msg.sender == _securityAddress) {
            if (newOwner == address(0)) revert ZeroAddress();
            _transferOwnership(newOwner);
        }
    }

    /**
     * @notice Sets a new price per credit.
     * @param newPrice The new price per credit.
     * @dev This function can only be called by the owner of the contract.
     */
    function setPricePerCredit(uint256 newPrice) public onlyOwner {
        _pricePerCredit = newPrice;
    }

    /**
     * @notice Set or replace the full tier table. Arrays must be same length and thresholds strictly increasing.
     * @param thresholds Minimum inclusive credits for each tier (e.g., [100, 1000, 3000]).
     * @param unitPrices Unit price in WEI per credit for each threshold (e.g., [1 ether, 0.99 ether, 0.95 ether]).
     * @dev Example: passing threshold 3000 with unitPrice 0.95 ether means when buying >= 3000 credits,
     *      the unit price is 0.95 ether per credit. The last matching tier applies.
     */
    function setPriceTiers(uint256[] calldata thresholds, uint256[] calldata unitPrices) external onlyOwner {
        if (thresholds.length != unitPrices.length) revert ArrayLengthMismatch();
        delete _priceTiers;
        uint256 last = 0;
        for (uint256 i = 0; i < thresholds.length; ++i) {
            uint256 th = thresholds[i];
            if (th == 0) revert QuantityMustBeGtZero();
            /* solhint-disable gas-strict-inequalities */
            if (i > 0 && th <= last) revert ThresholdsNotStrictlyIncreasing();
            last = th;
            _priceTiers.push(PriceTier({ threshold: th, unitPrice: unitPrices[i] }));
        }
    }

    /**
     * @notice Remove all configured price tiers.
     */
    function clearPriceTiers() external onlyOwner {
        delete _priceTiers;
    }

    /**
     * @notice Pauses the contract, disabling the ability to purchase credits.
     * @dev Only the owner can pause the contract.
     */
    function pause() public onlyOwner {
        _pause();
    }

    /**
     * @notice Unpauses the contract, enabling the ability to purchase credits.
     * @dev Only the owner can unpause the contract.
     */
    function unpause() public onlyOwner {
        _unpause();
    }

    /* solhint-disable no-empty-blocks */
    /**
     * @notice Internal function to authorize a new implementation for upgrade.
     * @param newImplementation The address of the new contract implementation.
     * @dev This function overrides the one in UUPSUpgradeable to ensure only the owner can perform upgrades.
     */
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}


    // ============ Core Logic ============

    /**
     * @notice Allows users to buy credits by paying the chain's native token.
     * @param amountOfCredits The number of credits to purchase.
     * @dev This function is pausable, ensuring it can be disabled in case of issues.
     */
    function buyCredits(uint256 amountOfCredits) public payable whenNotPaused nonReentrant {
        if (amountOfCredits == 0) revert QuantityMustBeGtZero();
        if (amountOfCredits > MAX_CREDITS_PER_PURCHASE) revert MaxCreditsPerPurchaseExceeded();
        uint256 unitPrice = _getUnitPriceFor(amountOfCredits);
        uint256 totalPrice = unitPrice * amountOfCredits;
        if (msg.value < totalPrice) revert InsufficientFunds();

        if (totalPrice != 0) {
            Address.sendValue(payable(owner()), totalPrice);
        }

        // Refund any excess payment.
        if (msg.value > totalPrice) {
            Address.sendValue(payable(msg.sender), msg.value - totalPrice);
        }

        emit CreditsPurchased(msg.sender, amountOfCredits, totalPrice);
    }

    // ============ Helper & View Functions ============

    /**
     * @notice Get the unit price per credit (wei) that applies for a given quantity, considering configured tiers.
     * @param quantity Amount of credits to be purchased.
     * @return unitPrice Price per credit that would apply for this quantity.
     */
    function getPricePerCredit(uint256 quantity) public view returns (uint256 unitPrice) {
        return _getUnitPriceFor(quantity);
    }

    /**
     * @notice Internal helper to determine unit price for a given quantity based on tiers.
     * @param quantity Amount of credits to be purchased.
     * @return unitPrice Price per credit that applies for this quantity.
     */
    function _getUnitPriceFor(uint256 quantity) internal view returns (uint256 unitPrice) {
        unitPrice = _pricePerCredit;
        // Walk ascending thresholds; last match wins.
        for (uint256 i = 0; i < _priceTiers.length; ++i) {
             /* solhint-disable gas-strict-inequalities */
            if (quantity >= _priceTiers[i].threshold) {
                unitPrice = _priceTiers[i].unitPrice;
            } else {
                break;
            }
        }
    }
}
