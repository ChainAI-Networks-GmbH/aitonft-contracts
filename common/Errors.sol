// SPDX-License-Identifier: MIT

/**
 * @title Common custom errors for AItoNFT.io smart contracts
 * @custom:security-contact security@aitonft.io
 * @notice Centralized catalog of custom errors used across ERC721, ERC1155, marketplace, and factory contracts.
 * @dev Using custom errors saves gas vs. revert strings and enables frontend decoding by error selector.
 *      Each error below is annotated with the condition that triggers it; descriptions are verified
 *      against the actual `revert` sites in the production contracts.
 */
pragma solidity 0.8.34;

/// @notice Provided address is the zero address.
error ZeroAddress();
/// @notice Implementation address is not a contract (code.length == 0).
error InvalidImplementation();
/// @notice Caller is neither the owner nor the security address.
error NoPermission();
/// @notice New market fee exceeds 300 bps (3% protocol cap).
error MarketFeeTooHigh();
/// @notice Caller is not the bidder designated in the matched order(s).
error NotDesignatedBidder();
/// @notice Seller and bidder orders refer to different token contract addresses.
error TokenAddressMismatch();
/// @notice Seller and bidder orders refer to different token ids.
error TokenIdMismatch();
/// @notice Seller and bidder orders specify different prices.
error PriceMismatch();
/// @notice Seller and bidder orders specify different quantities (ERC1155).
error QuantityMismatch();
/// @notice Seller and bidder orders specify different seller addresses.
error SellerMismatch();
/// @notice Buyer/bidder and seller are the same address.
error SelfTradeNotAllowed();
/// @notice Seller-order's bound `bidderOrderHash` does not match the recomputed bidder-order hash.
error OrderHashMismatch();
/// @notice Order hash has already been consumed (filled or cancelled) and cannot be reused.
error OrderAlreadyUsed();
/// @notice Seller's signature does not recover to the seller address.
error InvalidSellerSignature();
/// @notice Bidder's signature does not recover to the bidder address.
error InvalidBidderSignature();
/// @notice msg.value is less than the price required by the matched seller order.
error InsufficientValueSent();
/// @notice msg.value is less than the total cost required for the mint or credit purchase.
error InsufficientFunds();
/// @notice Order price must be strictly greater than zero.
error PriceMustBeGtZero();
/// @notice Quantity / amount input must be strictly greater than zero.
error QuantityMustBeGtZero();
/// @notice Mint would push the per-token tally beyond the drop's `supplyPerToken` cap.
error QuantityExceeded();
/// @notice Target contract does not advertise the ERC721 interface via ERC-165.
error InvalidERC721Interface();
/// @notice Target contract does not advertise the ERC1155 interface via ERC-165.
error InvalidERC1155Interface();
/// @notice Seller no longer owns the ERC721 token (or lacks the ERC1155 quantity) to fulfill the order.
error NotOwnerOrInsufficientBalance();
/// @notice Marketplace contract is not approved to transfer the seller's token.
error MarketplaceNotApproved();
/// @notice No orders were provided in the batch.
error NoOrdersProvided();
/// @notice Number of orders exceeds the configured `maxBatchSize`.
error MaxBatchExceeded();
/// @notice Number of tokens to mint in one call exceeds the per-call mint limit.
error MaxPerMintExceeded();
/// @notice Input arrays have mismatched lengths.
error ArrayLengthMismatch();
/// @notice Collection name is empty or exceeds 50 UTF-8 bytes.
error InvalidName();
/// @notice Collection symbol is empty or exceeds 6 UTF-8 bytes.
error InvalidSymbol();
/// @notice Royalty exceeds the protocol maximum of 1_000 bps (10%).
error RoyaltyTooHigh();
/// @notice Drop `startTime` is less than 23 hours after the current block time.
error StartTooSoon();
/// @notice Drop `startTime` is further out than `MAX_DROP_TIME_LIMIT` allows.
error StartTooLate();
/// @notice Drop `maxSupply` is zero or exceeds 10_000.
error InvalidMaxSupply();
/// @notice Referenced drop has been cancelled or has not been started.
error DropNotActive();
/// @notice More `OrderBatch` proofs were supplied than orders.
error InvalidProofs();
/// @notice `minSuccess` is zero or greater than the number of submitted orders.
error InvalidMinSuccess();
/// @notice Caller has reached the per-user mint limit for this drop.
error UserLimitExceeded();
/// @notice Operation would exceed the drop's `maxSupply` (unique-token-id cap).
error SupplyLimitExceeded();
/// @notice Suffix has already been minted in this drop and cannot be reused (ERC721).
error ItemNotAvailable();
/// @notice Only the order's seller may cancel it.
error OnlySellerCanCancel();
/// @notice Only the order's bidder may cancel it.
error OnlyBidderCanCancel();
/// @notice Drop has not started yet (block.timestamp < `startTime`).
error DropNotStarted();
/// @notice Drop has already ended (block.timestamp >= `endTime`).
error DropEnded();
/// @notice Drop `baseURI` has already been used by a previous drop in this collection.
error BaseURIAlreadyUsed();
/// @notice Seller order's deadline has passed (block.timestamp >= `expiresAt`).
error SellerOrderExpired();
/// @notice Bidder order's deadline has passed (block.timestamp >= `expiresAt`).
error BidderOrderExpired();
/// @notice Drop `endTime` is not strictly after `startTime`, or duration exceeds `MAX_DROP_TIME_LIMIT`.
error InvalidEndTime();
/// @notice Provided URI / baseURI is empty.
error InvalidURI();
/// @notice Price-tier thresholds must be strictly increasing.
error ThresholdsNotStrictlyIncreasing();
/// @notice Credits purchase amount exceeds `MAX_CREDITS_PER_PURCHASE`.
error MaxCreditsPerPurchaseExceeded();
/// @notice Fewer orders fully executed than the caller's required `minSuccess`.
error InsufficientPartialFill();
/// @notice Bidder order's `nonceVersion` does not match the bidder's current on-chain nonceVersion (mass-cancel was performed).
error InvalidNonceVersion();
/// @notice renounceOwnership() is disabled on drop clones (would orphan admin and burn live-drop proceeds).
error RenounceOwnershipDisabled();
