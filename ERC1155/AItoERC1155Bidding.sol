// SPDX-License-Identifier: MIT
pragma solidity 0.8.34;

import { IERC2981 } from "@openzeppelin/contracts@5.6.1/interfaces/IERC2981.sol";
import { IERC1155 } from "@openzeppelin/contracts@5.6.1/token/ERC1155/IERC1155.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts@5.6.1/utils/ReentrancyGuard.sol";
import { PausableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/utils/PausableUpgradeable.sol";
import { OwnableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/access/OwnableUpgradeable.sol";
import { UUPSUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/proxy/utils/UUPSUpgradeable.sol";
import { SignatureChecker } from "@openzeppelin/contracts@5.6.1/utils/cryptography/SignatureChecker.sol";
import { Address } from "@openzeppelin/contracts@5.6.1/utils/Address.sol";
import { EIP712Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/utils/cryptography/EIP712Upgradeable.sol";
import "../common/Errors.sol";

/**
 * @title AItoERC1155Bidding — Off‑chain bidding executor (ERC‑1155)
 * @author Eduard Bokshorn
 * @custom:security-contact security@aitonft.io
 * @notice Matches signed Seller/Bidder orders via EIP‑712, transfers tokens, and splits proceeds (royalties capped at 10%).
 * @dev UUPS upgradeable, pausable, nonReentrant; validates ERC‑1155 support, approvals, balances, and designated bidder.
 */
contract AItoERC1155Bidding is 
    UUPSUpgradeable, 
    ReentrancyGuard,
    OwnableUpgradeable, 
    PausableUpgradeable, 
    EIP712Upgradeable 
{
    // ============ State Variables ============

    /** @notice Marketplace fee in basis points (e.g., 200 = 2%). */
    uint256 public marketFee;

    // Governance assumption: `owner()` and `_securityAddress` are intended to be
    // separate Safe multisigs with at least 2-of-3 signers.
    // Additional security address.
    address private _securityAddress;

    /** @notice Used order hashes to prevent replay once matched/canceled. */
    mapping(bytes32 => bool) public usedOrderHashes;
    /** @notice Current nonce version per bidder (supports bid cancel-all). */
    mapping(address => uint256) public nonceVersionByUser;

    /* solhint-disable gas-small-strings, max-line-length */
    string private constant DOMAIN_NAME = "AItoNFT.io";
    string private constant DOMAIN_VERSION = "1";
    bytes32 private constant SELLER_ORDER_TYPEHASH = keccak256(
        "SellerOrder(address tokenAddress,uint256 tokenId,address seller,address bidder,uint256 price,uint256 quantity,uint256 expiresAt,bytes32 nonce,bytes32 bidderOrderHash)"
    );
    bytes32 private constant BIDDER_ORDER_TYPEHASH = keccak256(
        "BidderOrder(address tokenAddress,uint256 tokenId,address seller,address bidder,uint256 price,uint256 quantity,uint256 expiresAt,bytes32 nonce,uint256 nonceVersion)"
    );

    // Bidding stays per-order; no OrderBatch(root) — matches are 1:1, nothing to amortize.

    // ============ Order Structures ============

    /**
     * @notice Off‑chain seller order signed by the seller.
     * @param tokenAddress The ERC‑1155 token contract address.
     * @param tokenId The token identifier.
     * @param seller The address of the seller.
     * @param bidder The address of the designated bidder allowed to execute the order.
     * @param price The sale price in Wei.
     * @param quantity The number of tokens for sale.
     * @param expiresAt Unix timestamp until which the order is valid.
     * @param signature The seller’s signature.
     * @param nonce A unique bytes32 nonce to prevent replay.
     * @param bidderOrderHash The expected hash of the corresponding bidder order.
     */
    struct SellerOrder {
        address tokenAddress;
        uint256 tokenId;
        address seller;
        address bidder;
        uint256 price;
        uint256 quantity;
        uint256 expiresAt;
        bytes signature;
        bytes32 nonce;
        bytes32 bidderOrderHash;
    }

    /**
     * @notice Off‑chain bidder order signed by the bidder.
     * @param tokenAddress The ERC‑1155 token contract address.
     * @param tokenId The token identifier.
     * @param seller The seller's address.
     * @param bidder The address of the bidder.
     * @param price The bid price in Wei.
     * @param quantity The number of tokens desired.
     * @param expiresAt Unix timestamp until which the order is valid.
     * @param signature The bidder’s signature.
     * @param nonce A unique bytes32 nonce to prevent replay.
     * @param nonceVersion Bidder nonce version; bumping it invalidates older bidder orders.
     */
    struct BidderOrder {
        address tokenAddress;
        uint256 tokenId;
        address seller;
        address bidder;
        uint256 price;
        uint256 quantity;
        uint256 expiresAt;
        bytes signature;
        bytes32 nonce;
        uint256 nonceVersion;
    }

    // ============ Events ============

    /* solhint-disable gas-indexed-events */
    /**
     * @notice Emitted when a seller order and a bidder order are successfully matched.
     * @param tokenAddress The ERC‑1155 token contract address.
     * @param tokenId The token identifier.
     * @param seller The seller’s address.
     * @param bidder The bidder’s address.
     * @param price The agreed sale price.
     * @param quantity The number of tokens transferred.
     * @param creatorPayment The royalty amount paid to the creator (if applicable).
     * @param royaltyReceiver ERC-2981 royalty receiver.
     * @param marketPayment The marketplace fee.
     */
    event OrderMatched(
        address indexed tokenAddress,
        uint256 indexed tokenId,
        address seller,
        address bidder,
        uint256 price,
        uint256 quantity,
        uint256 creatorPayment,
        address royaltyReceiver,
        uint256 marketPayment
    );

    /**
     * @notice Emitted when an order is cancelled.
     * @param orderHash The hash of the cancelled order.
     */
    event OrderCanceled(bytes32 indexed orderHash);
    /**
     * @notice Emitted when a user invalidates all nonces by bumping nonce version.
     */
    event NonceVersionIncremented(address indexed user, uint256 previousVersion, uint256 newVersion);

    // ============ Initialization ============

    /**
     * @notice Initializes the contract.
     * @param securityAddress The additional security address.
     */
    function initialize(address securityAddress) external initializer {
    if (securityAddress == address(0)) revert ZeroAddress();
        __Ownable_init(msg.sender);
        __Pausable_init();
        __EIP712_init(DOMAIN_NAME, DOMAIN_VERSION);
        marketFee = 200; // 2%
        _securityAddress = securityAddress;
    }

    /**
     * @notice Disable initializer on the implementation to prevent misuse.
     */
    constructor() {
        _disableInitializers();
    }

    // ============ Owner & Security Functions ============

    /**
     * @notice Pauses the contract (disables matching).
     * @dev Only the owner can pause.
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpauses the contract.
     * @dev Only the owner can unpause.
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    /**
     * @notice Modifier to restrict functions to the owner or the additional security address.
     */
    modifier onlyOwnerOrSecurity() {
    if (!(msg.sender == owner() || msg.sender == _securityAddress)) revert NoPermission();
        _;
    }

    /**
     * @notice Update the owner or security address.
     * @param newOwner The new owner.
     * @param newSecurityAddress The new security address.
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
     * @notice Updates the market fee.
     * @param newMarketFee The new market fee in basis points (max 300, i.e., 3%).
     * @dev Only the owner can update the fee.
     */
    function updateMarketFee(uint256 newMarketFee) external onlyOwner {
    if (newMarketFee > 300) revert MarketFeeTooHigh();
        marketFee = newMarketFee;
    }


    /* solhint-disable no-empty-blocks */
    /**
     * @notice Internal function to authorize an upgrade.
     * @param newImplementation Address of the new implementation.
     * @dev Only the owner can authorize upgrades.
     */
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}

    // ============ Off‑Chain Order Matching Functions ============

    /* solhint-disable function-max-lines, not-rely-on-time */
    /**
     * @notice Matches a seller order and a bidder order.
     * @param sellerOrder The seller’s off‑chain order.
     * @param bidderOrder The bidder’s off‑chain order.
     */
    function matchOrders(SellerOrder calldata sellerOrder, BidderOrder calldata bidderOrder) external payable nonReentrant whenNotPaused {
        // Ensure the caller matches the bidder specified in both orders.
        if (msg.sender != sellerOrder.bidder) revert NotDesignatedBidder();
        if (msg.sender != bidderOrder.bidder) revert NotDesignatedBidder();

        // Ensure both orders refer to the same token details, price, quantity, and seller.
        if (sellerOrder.tokenAddress != bidderOrder.tokenAddress) revert TokenAddressMismatch();
        if (sellerOrder.tokenId != bidderOrder.tokenId) revert TokenIdMismatch();
        if (sellerOrder.price != bidderOrder.price) revert PriceMismatch();
        if (sellerOrder.quantity != bidderOrder.quantity) revert QuantityMismatch();
        if (sellerOrder.quantity == 0) revert QuantityMustBeGtZero();
        if (sellerOrder.seller != bidderOrder.seller) revert SellerMismatch();
        if (sellerOrder.seller == sellerOrder.bidder) revert SelfTradeNotAllowed();

        // Check expiration.
        // solhint-disable-next-line not-rely-on-time, gas-strict-inequalities
        if (block.timestamp >= sellerOrder.expiresAt) revert SellerOrderExpired();
        // solhint-disable-next-line not-rely-on-time, gas-strict-inequalities
        if (block.timestamp >= bidderOrder.expiresAt) revert BidderOrderExpired();

        // Compute order hashes.
        bytes32 sellerOrderHash = _hashSellerOrder(sellerOrder);
        bytes32 bidderOrderHash = _hashBidderOrder(bidderOrder);

        if (sellerOrder.bidderOrderHash != bidderOrderHash) revert OrderHashMismatch();

        // Ensure neither order has been used already.
        if (usedOrderHashes[sellerOrderHash]) revert OrderAlreadyUsed();
        if (usedOrderHashes[bidderOrderHash]) revert OrderAlreadyUsed();
        if (nonceVersionByUser[bidderOrder.bidder] != bidderOrder.nonceVersion) revert InvalidNonceVersion();

        // Verify signatures.
        if (!_verifySellerOrder(sellerOrder, sellerOrderHash)) revert InvalidSellerSignature();
        if (!_verifyBidderOrder(bidderOrder, bidderOrderHash)) revert InvalidBidderSignature();

        // Ensure seller holds enough tokens with proper approval.
        IERC1155 token = IERC1155(sellerOrder.tokenAddress);
        // No Interface check to safe gas
        try token.balanceOf(sellerOrder.seller, sellerOrder.tokenId) returns (uint256 balance) {
            if (balance < sellerOrder.quantity) revert NotOwnerOrInsufficientBalance();
        } catch {
            revert InvalidERC1155Interface();
        }
        if (!token.isApprovedForAll(sellerOrder.seller, address(this))) revert MarketplaceNotApproved();

        // Mark orders as used.
        usedOrderHashes[sellerOrderHash] = true;
        usedOrderHashes[bidderOrderHash] = true;

        uint256 salePrice = sellerOrder.price * sellerOrder.quantity;

        // Check that the ETH sent matches the sale price.
        if (sellerOrder.price == 0) revert PriceMustBeGtZero();
        if (msg.value < salePrice) revert InsufficientValueSent();

        uint256 marketPayment = (salePrice * marketFee) / 10_000;
        // Calculate royalty using the helper.
        (uint256 creatorPayment, address royaltyRecipient) = _calculateRoyalty(sellerOrder.tokenAddress, sellerOrder.tokenId, salePrice);
        uint256 sellerProceeds = salePrice - marketPayment - creatorPayment;

        // Transfer tokens from seller to bidder.
        token.safeTransferFrom(sellerOrder.seller, msg.sender, sellerOrder.tokenId, sellerOrder.quantity, "");

        // Distribute funds.
        if (marketPayment != 0) {
            Address.sendValue(payable(owner()), marketPayment);
        }

        // Try royalty with a small gas stipend; if it fails, give to seller
        if (creatorPayment != 0 && royaltyRecipient != address(0)) {
            uint256 originalCreatorPayment = creatorPayment;
            (bool ok, ) = payable(royaltyRecipient).call{value: originalCreatorPayment, gas: 50_000}("");
            if (!ok) {
                sellerProceeds += originalCreatorPayment;
                creatorPayment = 0; 
            }
        }

        if (sellerProceeds != 0) {
            Address.sendValue(payable(sellerOrder.seller), sellerProceeds);
        }

        // Refund any excess ETH sent.
        if (msg.value > salePrice) {
            Address.sendValue(payable(msg.sender), msg.value - salePrice);
        }

        emit OrderMatched(
            sellerOrder.tokenAddress,
            sellerOrder.tokenId,
            sellerOrder.seller,
            msg.sender,
            salePrice,
            sellerOrder.quantity,
            creatorPayment,
            royaltyRecipient,
            marketPayment
        );
    }

    /**
     * @notice Helper function to safely calculate the royalty payment (capped at 10% of sale price)
     * @param tokenAddress The ERC‑1155 token contract address.
     * @param tokenId The token identifier.
     * @param salePrice The total sale price (price × quantity).
     * @return creatorPayment The royalty amount to be paid (≤ 10% of salePrice).
     * @return royaltyRecipient The ERC-2981 recipient.
     */
    function _calculateRoyalty(
        address tokenAddress,
        uint256 tokenId,
        uint256 salePrice
    ) internal view returns (uint256 creatorPayment, address royaltyRecipient) {
        // Query royalty info (try/catch guards against non-conforming implementations)
        try IERC2981(tokenAddress).royaltyInfo(tokenId, salePrice) returns (address recipient, uint256 amount) {
            if (recipient == address(0)) {
                return (0, address(0));
            }
            uint256 cap = salePrice / 10; 
            creatorPayment   = amount > cap ? cap : amount;
            royaltyRecipient = recipient;
        } catch {
            return (0, address(0));
        }
    }

    // ============ Order Cancellation Functions ============

    /**
     * @notice Cancels a seller order.
     * @param sellerOrder The seller order to cancel.
     * @dev Only the seller can cancel their order. Seller acceptances are canceled individually.
     */
    function cancelSellerOrder(SellerOrder calldata sellerOrder) external nonReentrant {
        if (sellerOrder.seller != msg.sender) revert OnlySellerCanCancel();
        bytes32 sellerOrderHash = _hashSellerOrder(sellerOrder);
        if (usedOrderHashes[sellerOrderHash]) revert OrderAlreadyUsed();
        usedOrderHashes[sellerOrderHash] = true;
        emit OrderCanceled(sellerOrderHash);
    }

    /**
     * @notice Cancels a bidder order.
     * @param bidderOrder The bidder order to cancel.
     * @dev Only the bidder can cancel their order.
     */
    function cancelBidderOrder(BidderOrder calldata bidderOrder) external nonReentrant {
        if (bidderOrder.bidder != msg.sender) revert OnlyBidderCanCancel();
        bytes32 bidderOrderHash = _hashBidderOrder(bidderOrder);
        if (usedOrderHashes[bidderOrderHash]) revert OrderAlreadyUsed();
        usedOrderHashes[bidderOrderHash] = true;
        emit OrderCanceled(bidderOrderHash);
    }

    /**
     * @notice Invalidates all current and older bidder orders for the caller.
     */
    function cancelAllBidderOrders() external nonReentrant {
        uint256 previousVersion = nonceVersionByUser[msg.sender];
        uint256 newVersion = previousVersion + 1;
        nonceVersionByUser[msg.sender] = newVersion;
        emit NonceVersionIncremented(msg.sender, previousVersion, newVersion);
    }

    // ============ Internal Functions for Hashing and Signature Verification ============

    /**
     * @notice Returns the EIP‑712 hash of a SellerOrder.
     * @param order The seller order.
     * @return The hash of the seller order.
     */
    function _hashSellerOrder(SellerOrder calldata order) internal view returns (bytes32) {
        return _hashTypedDataV4(keccak256(abi.encode(
            SELLER_ORDER_TYPEHASH,
            order.tokenAddress,
            order.tokenId,
            order.seller,
            order.bidder,
            order.price,
            order.quantity,
            order.expiresAt,
            order.nonce,
            order.bidderOrderHash
        )));
    }

    /**
     * @notice Returns the EIP‑712 hash of a BidderOrder.
     * @param order The bidder order.
     * @return The hash of the bidder order.
     */
    function _hashBidderOrder(BidderOrder calldata order) internal view returns (bytes32) {
        return _hashTypedDataV4(keccak256(abi.encode(
            BIDDER_ORDER_TYPEHASH,
            order.tokenAddress,
            order.tokenId,
            order.seller,
            order.bidder,
            order.price,
            order.quantity,
            order.expiresAt,
            order.nonce,
            order.nonceVersion
        )));
    }

    /**
     * @notice Verifies the signature of a seller order.
     * @param order The seller order.
     * @param orderHash The EIP‑712 hash of the order.
     * @return True if the signature is valid.
     */
    function _verifySellerOrder(SellerOrder calldata order, bytes32 orderHash) internal view returns (bool) {
        return _isValidSignature(order.seller, orderHash, order.signature);
    }

    /**
     * @notice Verifies the signature of a bidder order.
     * @param order The bidder order.
     * @param orderHash The EIP‑712 hash of the order.
     * @return True if the signature is valid.
     */
    function _verifyBidderOrder(BidderOrder calldata order, bytes32 orderHash) internal view returns (bool) {
        return _isValidSignature(order.bidder, orderHash, order.signature);
    }

    /**
     * @notice Verifies EOA and deployed ERC-1271 signatures.
     * @dev EIP-6492 signatures are not supported on-chain.
     * @param signer Expected signer address.
     * @param orderHash The EIP-712 typed data hash.
     * @param signature The provided signature bytes.
     */
    function _isValidSignature(address signer, bytes32 orderHash, bytes memory signature) private view returns (bool) {
        return SignatureChecker.isValidSignatureNow(signer, orderHash, signature);
    }
}
