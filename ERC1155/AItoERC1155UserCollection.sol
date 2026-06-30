// SPDX-License-Identifier: MIT

// Specifies the Solidity compiler version
pragma solidity 0.8.34;

import { ReentrancyGuard } from "@openzeppelin/contracts@5.6.1/utils/ReentrancyGuard.sol";
import { OwnableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/access/OwnableUpgradeable.sol";
import { ERC1155Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/token/ERC1155/ERC1155Upgradeable.sol";
import { ERC2981Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/token/common/ERC2981Upgradeable.sol";
import { Strings } from "@openzeppelin/contracts@5.6.1/utils/Strings.sol";
import "../common/Errors.sol";

/**
 * @title AItoERC1155UserCollection — User‑deployable ERC‑1155 collection
 * @author Eduard Bokshorn
 * @custom:security-contact security@aitonft.io
 * @notice Standard ERC‑1155 with collection‑wide royalties; supports single mints with per‑token URI overrides and batch mints
 *         using baseURI + sequential numeric suffixes.
 * @dev Metadata storage is minimized:
 *      - Single mints store an override in `_tokenURIOverrides`.
 *      - Batch mints append a BatchRange {startId,endId,baseURI}; suffix per token is derived as (tokenId - startId) + 1 at read time.
 *      - The provided suffix array must be strictly sequential (1..n) and is validated but not stored.
 *      Deployed as an EIP-1167 clone; the bare implementation locks itself via _disableInitializers().
 */
contract AItoERC1155UserCollection is
    ERC1155Upgradeable,
    OwnableUpgradeable,
    ReentrancyGuard,
    ERC2981Upgradeable
{

    // ============ State Variables ============

    using Strings for uint256;

    // Sequential token id counter starting at 0
    uint256 private _nextTokenId;

    /** @notice Human-readable collection name. */
    string public name;
    /** @notice Human-readable collection symbol. */
    string public symbol;

    // ====== Metadata storage ======

    // Mapping of tokenId => URI override (used for single mints)
    mapping(uint256 => string) private _tokenURIOverrides;
    // Batch structure and storage
    struct BatchRange { uint256 startId; uint256 endId; string baseURI; }
    BatchRange[] private _batches;

    // ============ Events ============

    /* solhint-disable gas-indexed-events */
    /**
     * @notice Emitted when the collection-wide royalty is updated.
     * @param owner Collection owner.
     * @param feeNumerator New royalty in basis points.
     */
    event RoyaltyUpdated(address indexed owner, uint96 feeNumerator);

    // ============ Initialization ============

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() { _disableInitializers(); }

    /**
     * @notice Initialize a new clone. Called once by the factory immediately after cloning.
     * @param _name The collection name.
     * @param _symbol The collection symbol.
     * @param initialOwner The address of the initial owner; must not be zero.
     * @param initialRoyalty The default royalty in basis points (max 1_000 = 10%).
     */
    function initialize(
        string memory _name,
        string memory _symbol,
        address initialOwner,
        uint96 initialRoyalty
    ) external initializer {
        if (initialOwner == address(0)) revert ZeroAddress();
        if (initialRoyalty > 1_000) revert RoyaltyTooHigh();
        __ERC1155_init("");
        __Ownable_init(initialOwner);
        __ERC2981_init();
        name = _name;
        symbol = _symbol;
        _setDefaultRoyalty(initialOwner, initialRoyalty);
    }

    // ============ Owner & Security Functions ============

    /**
    * @notice Update the collection-wide royalty information.
    * @dev Ownership transfer does not automatically move the ERC-2981 receiver;
    *      the new owner should call this after transfer if royalties should point to them.
    * @param feeNumerator Royalty fee in basis points (max 1_000 = 10%).
    */
    function updateCollectionRoyalty(uint96 feeNumerator) external onlyOwner {
        if (feeNumerator > 1_000) revert RoyaltyTooHigh();
        _setDefaultRoyalty(owner(), feeNumerator);
        emit RoyaltyUpdated(owner(), feeNumerator);
    }

    // ============ Core Logic ============

    /**
     * @notice Mint a new token ID with a metadata override and mint supply to the owner.
     * @param cid The content identifier for the token metadata (full URI/CID; stored as override).
     * @param quantity The quantity of units to mint.
     * @return tokenId The newly created token ID.
     */
    function mintToken(string calldata cid, uint256 quantity) external onlyOwner nonReentrant returns (uint256) {
        if (bytes(cid).length == 0) revert InvalidURI();
        if (quantity == 0) revert QuantityMustBeGtZero();

        // Increment token id (overflow protected by Solidity 0.8+)
        uint256 tokenId = ++_nextTokenId;

        _tokenURIOverrides[tokenId] = cid;

        _mint(msg.sender, tokenId, quantity, "");

        return tokenId;
    }

    /**
     * @notice Batch mint new token IDs using a baseURI and numeric suffixes.
     * @dev Suffixes must be strictly sequential starting at 1 (1..n). Only a single BatchRange is recorded; no per‑token storage.
     * @param baseURI Shared base path (e.g., "ipfs://<CID>/").
     * @param suffixes Numeric suffix per token to compose metadata URI (validated but not stored).
     * @param quantities Quantities per token id.
     * @return tokenIds Newly created token ids.
     */
    function mintMultipleTokens(
        string calldata baseURI,
        uint256[] calldata suffixes,
        uint256[] calldata quantities
    ) external onlyOwner nonReentrant returns (uint256[] memory) {
        if (bytes(baseURI).length == 0 || suffixes.length == 0) revert InvalidURI();
        if (!(suffixes.length == quantities.length)) revert ArrayLengthMismatch();
        if (suffixes.length > 100) revert MaxPerMintExceeded();

        _requireSequential(suffixes);

        uint256[] memory tokenIds = new uint256[](suffixes.length);
        uint256 length = suffixes.length;
        uint256 startId = _nextTokenId;

        for (uint256 i = 0; i < length; ++i) {
            if (quantities[i] == 0) revert QuantityMustBeGtZero();
            tokenIds[i] = startId + i + 1;
        }
        _nextTokenId = startId + length;

        _batches.push(BatchRange({ startId: startId + 1, endId: _nextTokenId, baseURI: baseURI }));

        _mintBatch(msg.sender, tokenIds, quantities, "");

        return tokenIds;
    }

    // ============ Helper & View Functions ============

    /**
     * @notice Ensure the provided suffixes are strictly sequential starting at 1 (1..n for each call).
     */
    function _requireSequential(uint256[] calldata suffixes) internal pure {
        if (suffixes.length == 0) revert InvalidURI();
        uint256 base = suffixes[0];
        if (base != 1) revert InvalidURI();
        for (uint256 i = 1; i < suffixes.length; ++i) {
            if (suffixes[i] != base + i) revert InvalidURI();
        }
    }

    /**
     * @notice ERC1155 metadata resolver using per‑token override or batch composition.
     * @dev Resolution order: (1) per‑token override, (2) batch range via binary search using derived suffix.
     *      Reverts InvalidURI if no override/batch is found for the id.
     * @param tokenId Token id to resolve.
     * @return uri_ Resolved metadata URI.
     */
    function uri(uint256 tokenId) public view override returns (string memory) {
        string memory ovr = _tokenURIOverrides[tokenId];
        if (bytes(ovr).length != 0) return ovr;

        uint256 idx = _findBatchIndex(tokenId);

        BatchRange storage b = _batches[idx];
        uint256 suffix = (tokenId - b.startId) + 1;

        return string(abi.encodePacked(b.baseURI, suffix.toString()));
    }

    /**
     * @notice Binary search for the batch containing the given tokenId.
     * @param tokenId Token id to find.
     * @return idx Index of the batch in _batches.
     */
    function _findBatchIndex(uint256 tokenId) internal view returns (uint256 idx) {
        uint256 lo = 0;
        uint256 hi = _batches.length;
        while (lo < hi) {
            uint256 mid = lo + ((hi - lo) >> 1);
            BatchRange storage b = _batches[mid];
            if (tokenId < b.startId) {
                hi = mid;
            } else if (tokenId > b.endId) {
                lo = mid + 1;
            } else {
                return mid;
            }
        }
        revert InvalidURI();
    }

    /**
    * @notice Overridden function to indicate which interfaces are supported.
    * @param interfaceId The ID of the interface to check for support.
    * @return bool True if the interface is supported, false otherwise.
    */
    function supportsInterface(bytes4 interfaceId) public view virtual override(ERC1155Upgradeable, ERC2981Upgradeable) returns (bool) {
        return ERC1155Upgradeable.supportsInterface(interfaceId) || ERC2981Upgradeable.supportsInterface(interfaceId);
    }

    /**
     * @notice Renouncing ownership is disabled for user collection clones.
     * @dev Reverts so ownership can never be set to address(0), which would permanently
     *      orphan all admin (minting, royalty updates). Ownership can still be
     *      transferred; there is intentionally no recovery role.
     */
    function renounceOwnership() public override onlyOwner {
        revert RenounceOwnershipDisabled();
    }
}
