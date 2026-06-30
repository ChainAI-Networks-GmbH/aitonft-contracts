// SPDX-License-Identifier: MIT
pragma solidity 0.8.34;

import { IERC2981 } from "@openzeppelin/contracts@5.6.1/interfaces/IERC2981.sol";
import { IERC1155 } from "@openzeppelin/contracts@5.6.1/token/ERC1155/IERC1155.sol";
import { ReentrancyGuard } from "@openzeppelin/contracts@5.6.1/utils/ReentrancyGuard.sol";
import { PausableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/utils/PausableUpgradeable.sol";
import { OwnableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/access/OwnableUpgradeable.sol";
import { UUPSUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/proxy/utils/UUPSUpgradeable.sol";
import { EIP712Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/utils/cryptography/EIP712Upgradeable.sol";
import { SignatureChecker } from "@openzeppelin/contracts@5.6.1/utils/cryptography/SignatureChecker.sol";
import { MerkleProof } from "@openzeppelin/contracts@5.6.1/utils/cryptography/MerkleProof.sol";
import { Address } from "@openzeppelin/contracts@5.6.1/utils/Address.sol";
import { Math } from "@openzeppelin/contracts@5.6.1/utils/math/Math.sol";
import "../common/Errors.sol";

/**
 * @title AItoERC1155Listing — Off‑chain listing executor (ERC‑1155)
 * @author Eduard Bokshorn
 * @custom:security-contact security@aitonft.io
 * @notice Executes signed ERC‑1155 listings via EIP‑712, transfers tokens, and splits proceeds (royalties capped at 10%).
 * @dev UUPS upgradeable, pausable, nonReentrant; relies on ERC‑1155 calls plus seller balance/approval checks.
 */
contract AItoERC1155Listing is
    UUPSUpgradeable,
    ReentrancyGuard,
    OwnableUpgradeable,
    PausableUpgradeable,
    EIP712Upgradeable
{

    // ================= State Variables =================

    // Additional security address.
    address private _securityAddress;

    /** @notice Marketplace fee in basis points (e.g., 200 = 2%). */
    uint256 public marketFee;

    /** @notice Maximum orders allowed per settlement transaction. */
    uint256 public maxBatchSize;

    // ================= Off-Chain Order Matching Structures & Events =================

    /**
     * @notice Struct representing pure off-chain order terms for ERC1155 tokens.
     * @param tokenAddress The ERC1155 token address.
     * @param tokenId The token ID.
     * @param seller The seller's address.
     * @param price The sale price per token in wei.
     * @param quantity The number of tokens to sell.
     * @param expiresAt The expiration time of the order (UNIX timestamp).
     * @param nonce A unique bytes32 nonce to prevent replay attacks.
     * @param nonceVersion Seller nonce version; bumping it invalidates all older orders.
     */
    struct Order {
        address tokenAddress;
        uint256 tokenId;
        address seller;
        uint256 price;
        uint256 quantity;
        uint256 expiresAt;
        bytes32 nonce;
        uint256 nonceVersion;
    }

    /**
     * @notice Signed wallet hints and Merkle root for a multi-listing batch.
     * @dev Exactly one listing is authorized by a direct Order signature. OrderBatch
     *      requires at least two listings and a non-empty Merkle proof. Summary
     *      scalars are display hints and per-fill sanity bounds, not aggregate proofs.
     * @param seller Expected seller for every order in the batch.
     * @param orderCount Declared number of orders in the signed batch; checked only as at least 2.
     * @param totalValueWei Declared sum of all order total prices in the signed batch; checked as a lower bound for executed orders.
     * @param minPriceWei Declared lowest unit price in the batch; checked as a per-order lower bound.
     * @param latestExpiresAt Declared highest expiration timestamp in the batch; checked as a per-order upper bound.
     * @param root Merkle root of the order hashes.
     * @param salt Per-batch random salt to avoid correlating identical batches.
     */
    struct BatchSummary {
        address seller;
        uint256 orderCount;
        uint256 totalValueWei;
        uint256 minPriceWei;
        uint256 latestExpiresAt;
        bytes32 root;
        bytes32 salt;
    }

    /**
     * @notice Shared signature for one signed Merkle root and summary.
     * @param summary Wallet-readable signed batch summary.
     * @param signature Seller signature over OrderBatch(summary fields).
     */
    struct BatchProof {
        BatchSummary summary;
        bytes signature;
    }

    /**
     * @notice Per-order Merkle proof reference.
     * @param proofIndex Index into the calldata `proofs` array.
     * @param merkleProof Non-empty path from the order hash to the signed root.
     */
    struct ProofRef {
        uint256 proofIndex;
        bytes32[] merkleProof;
    }

    /** @notice Remaining unfilled quantity per order hash. */
    mapping(bytes32 => uint256) public remainingQuantities;
    /** @notice Used order hashes to prevent replay once fully filled/canceled. */
    mapping(bytes32 => bool) public usedOrderHashes;
    /** @notice Current nonce version per user (supports global cancel-all). */
    mapping(address => uint256) public nonceVersionByUser;
    /* solhint-disable gas-small-strings, max-line-length */
    string private constant DOMAIN_NAME = "AItoNFT.io";
    string private constant DOMAIN_VERSION = "1";
    bytes32 private constant ORDER_TYPEHASH = keccak256(
        "Order(address tokenAddress,uint256 tokenId,address seller,uint256 price,uint256 quantity,uint256 expiresAt,bytes32 nonce,uint256 nonceVersion)"
    );
    bytes32 private constant ORDER_BATCH_TYPEHASH = keccak256(
        "OrderBatch(address seller,uint256 orderCount,uint256 totalValueWei,uint256 minPriceWei,uint256 latestExpiresAt,bytes32 root,bytes32 salt)"
    );

    /* solhint-disable gas-indexed-events */
    /**
     * @notice Emitted when an order is matched and executed.
     * @param tokenAddress ERC1155 token address.
     * @param tokenId Token id transferred.
     * @param seller Order maker.
     * @param buyer Order taker.
     * @param totalPrice Total price paid (price × quantity).
     * @param quantity Quantity filled.
     * @param creatorPayment Creator royalty paid.
     * @param royaltyReceiver ERC-2981 royalty receiver.
     * @param marketPayment Marketplace fee paid.
     */
    event OrderMatched(
        address indexed tokenAddress,
        uint256 indexed tokenId,
        address seller,
        address buyer,
        uint256 totalPrice,
        uint256 quantity,
        uint256 creatorPayment,
        address royaltyReceiver,
        uint256 marketPayment
    );

    /**
     * @notice Emitted when an order is canceled.
     * @param orderHash EIP-712 order hash.
     */
    event OrderCanceled(bytes32 indexed orderHash);

    /**
     * @notice Emitted when a user invalidates all nonces by bumping nonce version.
     */
    event NonceVersionIncremented(address indexed user, uint256 previousVersion, uint256 newVersion);

    // ================= Initialization =================

    /**
     * @notice Initializes contract state.
     * @dev This function can only be called once.
     * @param securityAddress The additional security address.
     */
    function initialize(address securityAddress) external initializer {
        if (securityAddress == address(0)) revert ZeroAddress();
        __Ownable_init(msg.sender);
        __Pausable_init();
        __EIP712_init(DOMAIN_NAME, DOMAIN_VERSION);
        marketFee = 200; // 2%
        maxBatchSize = 10;
        _securityAddress = securityAddress;
    }

    /** @notice Disable initializer on implementation to prevent misuse. */
    constructor() {
        _disableInitializers();
    }

    // ================= Owner Functions =================

    /**
     * @notice Pauses the contract, disabling order matching.
     * @dev Only the owner can pause the contract.
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpauses the contract, re-enabling order matching.
     * @dev Only the owner can unpause the contract
     */
    function unpause() external onlyOwner {
        _unpause();
    }

    /**
     * @notice Modifier to restrict access to the owner or the additional security address.
     */
    modifier onlyOwnerOrSecurity() {
        if (!(msg.sender == owner() || msg.sender == _securityAddress)) revert NoPermission();
        _;
    }

    /**
     * @notice Updates the owner or security address.
     * @param newOwner The new owner address.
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
     * @notice Updates the market fee (max 300 basis points, i.e., 3%).
     * @param newMarketFee The new market fee.
     * @dev Only the owner can update the market fee.
     */
    function updateMarketFee(uint256 newMarketFee) external onlyOwner {
        if (newMarketFee > 300) revert MarketFeeTooHigh();
        marketFee = newMarketFee;
    }

    /**
     * @notice Updates the maximum batch size for processing orders.
     * @param _maxBatchSize The new maximum batch size.
     * @dev Only the owner can update this value.
     */
    function updateMaxBatchSize(uint256 _maxBatchSize) external onlyOwner {
        maxBatchSize = _maxBatchSize;
    }


    /* solhint-disable no-empty-blocks */
    /**
    * @notice Authorize upgrade to a new implementation.
    * @param newImplementation Address of new implementation.
    */
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}


    // ================= Off-Chain Order Matching Functions =================

    /* solhint-disable function-max-lines */
    /**
     * @notice Executes one or more off-chain orders with best-effort, all-or-nothing per order.
     * @param orders An array of off-chain orders.
     * @param signatures Per-order direct signatures. Non-empty means the order
     *        was signed directly as Order. Empty means refs/proofs must authorize
     *        the order through an OrderBatch.
     * @param refs Per-order references into `proofs` plus Merkle paths. Ignored
     *        for direct signatures.
     * @param proofs Shared OrderBatch summaries and signatures used by orders
     *        with empty direct signatures.
     * @param desiredQuantities Desired quantities per order. Each order executes only if the full desired quantity can be filled.
     * @param minSuccess Minimum number of orders that must fully execute; otherwise the whole tx reverts.
     * @dev One listing should use a direct Order signature. Multi-listing batches
     *      use OrderBatch proofs. Skips orders that fail pre-checks. A token
     *      transfer or ETH transfer revert still reverts the transaction.
     */
    function matchOrders(
        Order[] calldata orders,
        bytes[] calldata signatures,
        ProofRef[] calldata refs,
        BatchProof[] calldata proofs,
        uint256[] calldata desiredQuantities,
        uint256 minSuccess
    ) external payable nonReentrant whenNotPaused {
        if (orders.length == 0) revert NoOrdersProvided();
        if (orders.length > maxBatchSize) revert MaxBatchExceeded();
        if (orders.length != desiredQuantities.length) revert ArrayLengthMismatch();
        if (orders.length != signatures.length) revert ArrayLengthMismatch();
        if (orders.length != refs.length) revert ArrayLengthMismatch();
        if (proofs.length > orders.length) revert InvalidProofs();
        if (minSuccess == 0 || minSuccess > orders.length) revert InvalidMinSuccess();

        uint256 remainingValue = msg.value;
        uint256 successCount = 0;
        bool[] memory proofSignatureChecked = new bool[](proofs.length);
        bool[] memory proofSignatureValid = new bool[](proofs.length);

        for (uint256 i = 0; i < orders.length; ++i) {
            Order calldata order = orders[i];
            ProofRef calldata ref = refs[i];
            uint256 desiredQty = desiredQuantities[i];

            if (order.price == 0) {
                continue; // invalid pricing
            }
            if (desiredQty == 0) {
                continue; // nothing requested
            }
            if (order.quantity == 0) {
                continue; // nothing to sell
            }
            if (order.seller == msg.sender) {
                continue; // self-trade not allowed
            }

            bytes32 orderHash = _hashOrder(order);
            if (usedOrderHashes[orderHash]) {
                continue; // already used
            }
            // solhint-disable-next-line not-rely-on-time, gas-strict-inequalities
            if (block.timestamp >= order.expiresAt) {
                continue; // expired
            }
            if (nonceVersionByUser[order.seller] != order.nonceVersion) {
                continue; // stale nonce version
            }

            bytes calldata signature = signatures[i];
            if (signature.length != 0) {
                if (!_verifyHash(order.seller, orderHash, signature)) {
                    continue; // bad direct order signature
                }
            } else {
                // solhint-disable-next-line gas-strict-inequalities
                if (ref.proofIndex >= proofs.length) {
                    continue; // invalid proof reference
                }
                BatchProof calldata proof = proofs[ref.proofIndex];
                if (!_verifyBatchProofForOrder(order, orderHash, proof, ref.merkleProof)) {
                    continue; // bad shared proof
                }
                if (!_verifyBatchSignature(proof, ref.proofIndex, proofSignatureChecked, proofSignatureValid)) {
                    continue; // bad shared signature
                }
            }

            uint256 storedRemaining = remainingQuantities[orderHash];
            uint256 remainingForOrder = storedRemaining;
            if (remainingForOrder == 0) {
                remainingForOrder = order.quantity;
            }

            IERC1155 token = IERC1155(order.tokenAddress);
            uint256 sellerBal;
            // No Interface check to save gas; rely on try/catch
            try token.balanceOf(order.seller, order.tokenId) returns (uint256 bal) {
                sellerBal = bal;
            } catch {
                continue; // invalid interface
            }

            if (!_isApprovedForAll(token, order.seller)) {
                continue; // not approved
            }

            if (desiredQty > remainingForOrder) {
                continue;
            }
            if (sellerBal < desiredQty) {
                continue;
            }
            (bool costOk, uint256 cost) = Math.tryMul(order.price, desiredQty);
            if (!costOk) {
                continue;
            }
            if (remainingValue < cost) {
                continue;
            }

            uint256 newRemaining = remainingForOrder - desiredQty;
            if (storedRemaining == 0) {
                // First interaction: only write when there is a positive remainder
                if (newRemaining > 0) {
                    remainingQuantities[orderHash] = newRemaining;
                }
            } else {
                // Subsequent interactions: reflect the decremented remainder
                remainingQuantities[orderHash] = newRemaining;
            }
            if (newRemaining == 0) {
                usedOrderHashes[orderHash] = true;
            }

            _executeOrder(order, desiredQty, cost);

            unchecked {
                remainingValue -= cost;
                ++successCount;
            }
        }

        if (successCount < minSuccess) revert InsufficientPartialFill();

        if (remainingValue != 0) {
            Address.sendValue(payable(msg.sender), remainingValue);
        }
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

    /**
     * @notice Cancels an off-chain order.
     * @param order The order to cancel.
     * @dev Only the seller who created the order can cancel it.
     */
    function cancelOrder(Order calldata order) external nonReentrant {
        if (order.seller != msg.sender) revert OnlySellerCanCancel();
        bytes32 orderHash = _hashOrder(order);
        if (usedOrderHashes[orderHash]) revert OrderAlreadyUsed();

        // Do not clear remainingQuantities: cancelAllOrders cannot clear mapping entries,
        // so remaining quantity is treated as historical fill-state, not activity-state.
        usedOrderHashes[orderHash] = true;
        emit OrderCanceled(orderHash);
    }

    /**
     * @notice Invalidates all current and older nonces for the caller by bumping nonce version.
     */
    function cancelAllOrders() external nonReentrant {
        uint256 previousVersion = nonceVersionByUser[msg.sender];
        uint256 newVersion = previousVersion + 1;
        nonceVersionByUser[msg.sender] = newVersion;
        emit NonceVersionIncremented(msg.sender, previousVersion, newVersion);
    }

    /**
     * @notice Internal function to execute a single off-chain order using the specified fill quantity.
     * @param order The off-chain order.
     * @param fillQuantity The number of tokens to transfer (partial fill amount).
     * @param salePrice Total price for this fill.
     */
    function _executeOrder(Order calldata order, uint256 fillQuantity, uint256 salePrice) private {
        IERC1155 token = IERC1155(order.tokenAddress);
        address payable seller = payable(order.seller);

        // Calculate market fee.
        uint256 marketPayment = Math.mulDiv(salePrice, marketFee, 10_000);
        // Calculate royalty using the helper function.
        (uint256 creatorPayment, address royaltyRecipient) = _calculateRoyalty(order.tokenAddress, order.tokenId, salePrice);
        uint256 sellerProceeds = salePrice - marketPayment - creatorPayment;

        // Transfer tokens and funds based on the fill quantity.
        token.safeTransferFrom(order.seller, msg.sender, order.tokenId, fillQuantity, "");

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
            Address.sendValue(payable(seller), sellerProceeds);
        }

        emit OrderMatched(
            order.tokenAddress,
            order.tokenId,
            order.seller,
            msg.sender,
            salePrice,
            fillQuantity,
            creatorPayment,
            royaltyRecipient,
            marketPayment
        );
    }

    /**
     * @notice Internal function to hash an off-chain order using EIP‑712 structured data.
     * @param order The order to hash.
     * @return The EIP‑712 hash of the order.
     */
    function _hashOrder(Order calldata order) private view returns (bytes32) {
        return _hashTypedDataV4(keccak256(abi.encode(
            ORDER_TYPEHASH,
            order.tokenAddress,
            order.tokenId,
            order.seller,
            order.price,
            order.quantity,
            order.expiresAt,
            order.nonce,
            order.nonceVersion
        )));
    }

    /**
     * @notice Hashes a wallet-readable batch summary using EIP-712.
     * @param summary Merkle root plus user-visible batch constraints.
     * @return The typed-data digest for OrderBatch(summary fields).
     */
    function _hashOrderBatchSummary(BatchSummary calldata summary) private view returns (bytes32) {
        return _hashTypedDataV4(keccak256(abi.encode(
            ORDER_BATCH_TYPEHASH,
            summary.seller,
            summary.orderCount,
            summary.totalValueWei,
            summary.minPriceWei,
            summary.latestExpiresAt,
            summary.root,
            summary.salt
        )));
    }

    /**
     * @notice Checks ERC1155 operator approval without breaking best-effort batches.
     */
    function _isApprovedForAll(IERC1155 token, address seller) private view returns (bool) {
        try token.isApprovedForAll(seller, address(this)) returns (bool approved) {
            return approved;
        } catch {
            return false;
        }
    }

    /**
     * @notice Checks wallet-readable summary constraints and Merkle membership.
     * @param order The listing order.
     * @param orderHash The EIP‑712 hash of the order (= the Merkle leaf).
     * @param proof Shared root + signature material.
     * @param merkleProof Non-empty Merkle path from `orderHash` to `proof.root`.
     * @return True if summary constraints and membership check out.
     */
    function _verifyBatchProofForOrder(
        Order calldata order,
        bytes32 orderHash,
        BatchProof calldata proof,
        bytes32[] calldata merkleProof
    ) private pure returns (bool) {
        BatchSummary calldata summary = proof.summary;
        (bool orderTotalOk, uint256 orderTotalValue) = Math.tryMul(order.price, order.quantity);
        if (!orderTotalOk) return false;
        if (summary.seller != order.seller) return false;
        if (summary.orderCount < 2) return false;
        if (merkleProof.length == 0) return false;
        if (summary.minPriceWei == 0) return false;
        (bool minTotalOk, uint256 minTotalValue) = Math.tryMul(summary.minPriceWei, summary.orderCount);
        if (!minTotalOk || summary.totalValueWei < minTotalValue) return false;
        if (summary.totalValueWei < orderTotalValue) return false;
        if (order.price < summary.minPriceWei) return false;
        if (order.expiresAt > summary.latestExpiresAt) return false;
        if (!MerkleProof.verifyCalldata(merkleProof, summary.root, orderHash)) return false;
        return true;
    }

    /**
     * @notice Verifies one batch signature at most once per transaction.
     * @dev Memory-only cache. ERC-1271 validity is sampled once per proofIndex
     *      in this call and rechecked in the next transaction.
     */
    function _verifyBatchSignature(
        BatchProof calldata proof,
        uint256 proofIndex,
        bool[] memory proofSignatureChecked,
        bool[] memory proofSignatureValid
    ) private view returns (bool) {
        if (!proofSignatureChecked[proofIndex]) {
            BatchSummary calldata summary = proof.summary;
            proofSignatureValid[proofIndex] = _verifyHash(
                summary.seller,
                _hashOrderBatchSummary(summary),
                proof.signature
            );
            proofSignatureChecked[proofIndex] = true;
        }
        return proofSignatureValid[proofIndex];
    }

    /**
     * @notice EOA + deployed ERC-1271 signature check for an EIP-712 digest.
     * @dev EIP-6492 signatures are not supported on-chain.
     * @param signer Expected signer address.
     * @param hash The 32-byte digest the signature is supposed to cover.
     * @param signature The signature bytes (65-byte EOA or ERC-1271 payload).
     * @return True if the signature is valid for `signer` over `hash`.
     */
    function _verifyHash(address signer, bytes32 hash, bytes calldata signature) private view returns (bool) {
        return SignatureChecker.isValidSignatureNow(signer, hash, signature);
    }
}
