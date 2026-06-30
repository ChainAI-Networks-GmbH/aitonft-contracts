// SPDX-License-Identifier: MIT

// Specifies the Solidity compiler version
pragma solidity 0.8.34;

import { ReentrancyGuard } from "@openzeppelin/contracts@5.6.1/utils/ReentrancyGuard.sol";
import { OwnableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/access/OwnableUpgradeable.sol";
import { ERC1155Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/token/ERC1155/ERC1155Upgradeable.sol";
import { ERC2981Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/token/common/ERC2981Upgradeable.sol";
import { Address } from "@openzeppelin/contracts@5.6.1/utils/Address.sol";
import { Strings } from "@openzeppelin/contracts@5.6.1/utils/Strings.sol";
import "../common/Errors.sol";

/**
 * @title AItoERC1155DropCollection — User‑deployable ERC‑1155 collection with drops
 * @author Eduard Bokshorn
 * @custom:security-contact security@aitonft.io
 * @notice Standard ERC‑1155 with collection‑wide royalties and timed drops; supports owner single/batch mints and user drop purchases.
 * @dev Deployed as an EIP-1167 clone; token IDs start at 0; effects‑before‑interactions; royalties via ERC‑2981.
 *      Metadata is resolved in this order:
 *      (1) Per‑token override set by owner single mint
 *      (2) Drop mapping via packed `(dropId << 224) | suffix` per token id
 *      (3) Owner batch ranges (baseURI + derived suffix)
 *      For owner batch mints, only BatchRange {startId,endId,baseURI} is stored; suffix is derived as (tokenId - startId) + 1.
 *      Drop storage:
 *      - `drops[dropId].mintedPerToken[suffix]` serves as the first‑use sentinel (0 means uninitialized).`.
 *      - `_dropSuffixToTokenId[dropId][suffix]` assigns or reuses a tokenId for a drop+suffix.
 *      - `_dropPacked[tokenId]` holds the (dropId, suffix) pair and is written only once on the first assignment of that tokenId.
 *      Notes:
 *      - Owner batch calls must pass strictly sequential suffixes 1..n; values are validated but not stored.
 *      - Drop purchases do not require sequential suffixes, only uniqueness within the drop and adherence to caps.
 */
contract AItoERC1155DropCollection is
    ERC1155Upgradeable,
    OwnableUpgradeable,
    ReentrancyGuard,
    ERC2981Upgradeable
{
    // ============ State Variables ============

    using Strings for uint256;

    // Sequential token id counter starting at 0
    uint256 private _nextTokenId;
    uint256 private constant MAX_DROP_TIME_LIMIT = 90 days;
    
    /** @notice Human-readable collection name. */
    string public name;
    /** @notice Human-readable collection symbol. */
    string public symbol;

    // ====== Metadata storage ======

    // Mapping of tokenId => URI override (owner single mints)
    mapping(uint256 => string) private _tokenURIOverrides;
    // Batch structure and storage
    struct BatchRange { uint256 startId; uint256 endId; string baseURI; }
    BatchRange[] private _batches;
    // Mapping of dropId => suffix => tokenId (assigns a unique token id per suffix within a drop)
    mapping(uint256 => mapping(uint256 => uint256)) private _dropSuffixToTokenId;
    // Mapping of tokenId => packed drop data: [ dropId (upper 32 bits) | suffix (lower 224 bits) ]
    mapping(uint256 => uint256) private _dropPacked;
    uint256 private constant DROP_SHIFT = 224;
    uint256 private constant SUFFIX_MASK = type(uint224).max;

    /**
    * @notice Drop settings for a timed sale.
    * @param baseURI Base token URI (e.g., ipfs://CID/).
    * @param startTime Sale start timestamp (secs).
    * @param endTime Sale end timestamp (no mints ≥ this).
    * @param pricePerNFT Price per NFT (wei).
    * @param maxMintAmountPerUser Per-address mint cap.
    * @param active Whether the drop is active.
    * @param maxSupply Max NFTs for this drop.
    * @param supplyPerToken Max units per token id.
    * @param mintedPerToken Units minted per token id (suffix).
    * @param initializedItems Number of unique suffixes initialized.
    * @param mintedPerUser Mints per address.
    * @param minted Total minted in this drop.
    */
    struct Drop {
        string baseURI;
        uint256 startTime;
        uint256 endTime;
        uint256 pricePerNFT; 
        uint256 maxMintAmountPerUser; 
        bool active;
        uint256 maxSupply; 
        uint256 supplyPerToken; 
        mapping(uint256 => uint256) mintedPerToken; 
        uint256 initializedItems; 
        mapping(address => uint256) mintedPerUser; 
        uint256 minted; 
    }

    /** @notice Mapping of dropId => Drop details (private due to nested mappings). */
    mapping(uint256 => Drop) private drops;

    /** @notice Next drop id to assign (starts at 1) */
    uint256 public nextDropId;
    
    /** @notice Permanent baseURI reuse guard for drops. */
    mapping(bytes32 => bool) private _usedDropBaseURIHashes;

    // ============ Events ============

    /* solhint-disable gas-indexed-events */
    /**
     * @notice Emitted when a single token is minted by owner.
     * @param tokenId Newly minted token id.
     * @param creator Collection owner.
     * @param minter Caller who minted.
     * @param cid Metadata CID/URI.
     * @param amount Units minted.
     */
    event UserTokenMinted(
        uint256 indexed tokenId,
        address indexed creator,
        address minter,
        string cid,
        uint256 amount
    );

    /**
     * @notice Emitted when multiple tokens are minted by owner.
     * @param tokenIds Newly minted token ids.
     * @param creator Collection owner.
     * @param minter Caller who minted.
     * @param baseURI Shared base URI.
     * @param suffixes Numeric suffixes per token.
     * @param amounts Units per token id.
     * @param isDrop Whether this mint came from a drop purchase path.
     */
    event UserBatchTokenMinted(
        uint256[] tokenIds,
        address indexed creator,
        address minter,
        string baseURI,
        uint256[] suffixes,
        uint256[] amounts,
        bool isDrop
    );

    /**
     * @notice Emitted when a drop is created.
     * @param dropId New drop id.
     * @param creator Collection owner.
     * @param startTime Start timestamp.
     * @param endTime End timestamp.
     * @param pricePerNFT Price per unit.
     * @param maxMintAmountPerUser Max units per address for this drop.
     * @param maxSupply Max unique tokens for the drop.
     * @param supplyPerToken Max units per token id.
     * @param baseURI Drop base URI.
     */
    event DropCreated(
        uint256 indexed dropId,
        address indexed creator,
        uint256 startTime,
        uint256 endTime,
        uint256 pricePerNFT,
        uint256 maxMintAmountPerUser,
        uint256 maxSupply,
        uint256 supplyPerToken,
        string baseURI
    );

    /**
     * @notice Emitted when user mints from a drop.
     * @param dropId Drop id.
     * @param creator Collection owner.
     * @param buyer Buyer/minting address.
     * @param baseURI Drop base URI.
     * @param suffixes Token suffixes minted.
     * @param quantities Quantities per suffix.
     * @param pricePerNFT Price per unit used.
     */
    event DropPurchase(
        uint256 indexed dropId,
        address indexed creator,
        address buyer,
        string baseURI,
        uint256[] suffixes,
        uint256[] quantities,
        uint256 pricePerNFT
    );

    /**
     * @notice Emitted when a drop is cancelled.
     * @param dropId Drop id.
     * @param creator Collection owner.
     */
    event DropCancelled(uint256 indexed dropId, address indexed creator);

    /**
     * @notice Emitted when the owner updates collection-wide royalty.
     * @param owner Collection owner.
     * @param feeNumerator New royalty basis points.
     */
    event RoyaltyUpdated(address indexed owner, uint96 feeNumerator);

    // ============ Initialization ============

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
    * @notice Initialize a clone instance.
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

    /**
    * @notice Cancel a drop.
    * @param dropId The ID of the drop to cancel.
    */
    function cancelDrop(uint256 dropId) external onlyOwner {
        Drop storage drop = drops[dropId];
        if (!drop.active) revert DropNotActive();
        drop.active = false;
        emit DropCancelled(dropId, owner());
    }

    // ============ Core Logic ============

    /**
    * @notice Owner single mint: create a new token id with a metadata override and mint supply to the owner.
    * @param cid The content identifier for the token (stored as override).
    * @param quantity The quantity of the token to be minted.
    * @return newTokenId The ID of the newly minted token.
    */
    function mintToken(string calldata cid, uint256 quantity) external onlyOwner nonReentrant returns (uint256) {
        if (bytes(cid).length == 0) revert InvalidURI();
        if (quantity == 0) revert QuantityMustBeGtZero();

        // Increment token id (overflow protected by Solidity 0.8+)
        uint256 tokenId = ++_nextTokenId;
        _tokenURIOverrides[tokenId] = cid;

        _mint(msg.sender, tokenId, quantity, "");

        emit UserTokenMinted(tokenId, owner(), msg.sender, cid, quantity);

        return tokenId;
    }

    /**
    * @notice Owner batch mint using `_mintBatch` and a single BatchRange entry.
    * @dev `suffixes` must be strictly sequential (1..n); values are validated and not stored. 
    *The suffix for a given tokenId is derived from the BatchRange at read time.
    * @param baseURI The base URI for the batch (e.g., "ipfs://folderCID/").
    * @param suffixes An array of numeric suffixes to append to baseURI for each token (validated but not stored).
    * @param quantities An array of quantities for the tokens to be minted.
    * @return tokenIds An array of IDs for the newly minted tokens.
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

        emit UserBatchTokenMinted(tokenIds, owner(), msg.sender, baseURI, suffixes, quantities, false);

        return tokenIds;
    }

    /**
     * @notice Initiate a new drop with pricing, limits, and timing.
     * @param baseURI The base URI for the drop (e.g., "ipfs://folderCID/").
     * @param startTime The start time for the drop.
     * @param endTime The end time for the drop (no mints allowed at or after this timestamp).
     * @param pricePerNFT The price per unit in the drop.
     * @param maxMintAmountPerUser Cumulative maximum units a single address can mint in this drop.
     * @param maxSupply Total allowed unique tokens (suffixes) in this drop.
     * @param supplyPerToken Max units per token (per suffix) within the drop.
     * @dev Start-time checks use block.timestamp and are subject to small validator skew; this tolerance is accepted.
     *      UIs should avoid scheduling drops extremely close to the current time and include a small buffer.
     */
    function initiateDrop(
        string calldata baseURI,
        uint256 startTime,
        uint256 endTime,
        uint256 pricePerNFT,
        uint256 maxMintAmountPerUser,
        uint256 maxSupply,
        uint256 supplyPerToken
    ) external onlyOwner {
        /* solhint-disable function-max-lines, not-rely-on-time, gas-strict-inequalities */
        if (bytes(baseURI).length == 0) revert InvalidURI();
        if (startTime < block.timestamp + 23 hours) revert StartTooSoon();
        if (startTime > block.timestamp + MAX_DROP_TIME_LIMIT) revert StartTooLate();
        if (endTime <= startTime || endTime - startTime > MAX_DROP_TIME_LIMIT) revert InvalidEndTime();
        if (maxSupply == 0 || maxSupply > 10_000) revert InvalidMaxSupply();
        if (maxMintAmountPerUser == 0) revert QuantityMustBeGtZero();
        if (supplyPerToken == 0) revert QuantityMustBeGtZero();
        bytes32 baseURIHash = keccak256(bytes(baseURI));
        if (_usedDropBaseURIHashes[baseURIHash]) revert BaseURIAlreadyUsed();
        _usedDropBaseURIHashes[baseURIHash] = true;

        uint256 dropId = ++nextDropId;

        Drop storage newDrop = drops[dropId];
        newDrop.baseURI = baseURI;
        newDrop.startTime = startTime;
        newDrop.endTime = endTime;
        newDrop.pricePerNFT = pricePerNFT;
        newDrop.maxMintAmountPerUser = maxMintAmountPerUser;
        newDrop.active = true;
        newDrop.maxSupply = maxSupply;
        newDrop.supplyPerToken = supplyPerToken;

        emit DropCreated(dropId, owner(), startTime, endTime, pricePerNFT, maxMintAmountPerUser, maxSupply, supplyPerToken, baseURI);
    }

    /* solhint-disable function-max-lines, not-rely-on-time */
    /**
     * @notice Mint multiple tokens from a drop.
     * @param dropId Drop id to mint from.
     * @param suffixes Numeric suffixes for token ids.
     * @param mintQuantities Quantities per suffix.
     */
    function mintMultipleFromDrop(
        uint256 dropId,
        uint256[] calldata suffixes,
        uint256[] calldata mintQuantities
    ) external payable nonReentrant {
        if (suffixes.length != mintQuantities.length) revert ArrayLengthMismatch();
        Drop storage drop = drops[dropId];
        if (block.timestamp < drop.startTime) revert DropNotStarted();
        if (!drop.active) revert DropNotActive();
        if (block.timestamp >= drop.endTime) revert DropEnded();
        if (suffixes.length == 0) revert InvalidURI();
        if (suffixes.length > 100) revert MaxPerMintExceeded();

        uint256 totalRequested;
        for (uint256 i = 0; i < mintQuantities.length; ++i) {
            uint256 q = mintQuantities[i];

            if (q == 0) revert QuantityMustBeGtZero();
            totalRequested += q;
            uint256 s = suffixes[i];
            if (s == 0 || s > drop.maxSupply) revert SupplyLimitExceeded();
            uint256 mintedForS = drop.mintedPerToken[s];

            if (mintedForS == 0) {
                if (drop.initializedItems + 1 > drop.maxSupply) revert SupplyLimitExceeded();
                unchecked { ++drop.initializedItems; }
            }

            uint256 newMintedForS = mintedForS + q;
            if (newMintedForS > drop.supplyPerToken) revert QuantityExceeded();
            drop.mintedPerToken[s] = newMintedForS;
        }

        if (drop.mintedPerUser[msg.sender] + totalRequested > drop.maxMintAmountPerUser) revert UserLimitExceeded();
        uint256 expected = drop.pricePerNFT * totalRequested;
        if (msg.value < expected) revert InsufficientFunds();

        uint256 len = suffixes.length;
        uint256[] memory tokenIds = new uint256[](len);
        string memory base = drop.baseURI;

        for (uint256 i = 0; i < len; ++i) {
            uint256 s = suffixes[i];
            uint256 tokenId = _dropSuffixToTokenId[dropId][s];
            if (tokenId == 0) {
                tokenId = ++_nextTokenId;
                _dropSuffixToTokenId[dropId][s] = tokenId;      
                _dropPacked[tokenId] = (dropId << DROP_SHIFT) | s; 
            }
            tokenIds[i] = tokenId;
        }

        drop.mintedPerUser[msg.sender] += totalRequested;
        drop.minted += totalRequested;

        _mintBatch(msg.sender, tokenIds, mintQuantities, "");

        if (expected != 0) Address.sendValue(payable(owner()), expected);
        if (msg.value > expected) Address.sendValue(payable(msg.sender), msg.value - expected);

        emit UserBatchTokenMinted(tokenIds, owner(), msg.sender, base, suffixes, mintQuantities, true);
        emit DropPurchase(dropId, owner(), msg.sender, base, suffixes, mintQuantities, drop.pricePerNFT);
    }

    // ============ Helper & View Functions ============

    /**
     * @notice Ensure the provided suffixes are strictly sequential starting at 1.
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
     * @notice ERC1155 metadata resolver using per‑token override, drop mapping or batch composition.
     * @param tokenId token identifier
     * @return metadata URI string for tokenId
     */
    function uri(uint256 tokenId) public view override returns (string memory) {
        string memory ovr = _tokenURIOverrides[tokenId];
        if (bytes(ovr).length != 0) return ovr;

        // Check packed drop mapping first
        uint256 packed = _dropPacked[tokenId];
        if (packed != 0) {
            uint256 dId = packed >> DROP_SHIFT;
            uint256 sfx = packed & SUFFIX_MASK;
            Drop storage d = drops[dId];
            return string(abi.encodePacked(d.baseURI, sfx.toString()));
        }

        // Otherwise resolve via owner batch ranges using binary search and derive suffix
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
     * @notice Read basic drop details for UI without exposing internal mappings.
     * @param dropId The id of the drop to read.
     * @return baseURI Drop base URI.
     * @return startTime Drop start timestamp.
     * @return endTime Drop end timestamp.
     * @return pricePerNFT Price per unit in wei.
     * @return maxMintAmountPerUser Cumulative max units a single address may mint.
     * @return active Whether the drop is currently active.
     * @return maxSupply Maximum number of unique token ids (suffixes) in the drop.
     * @return supplyPerToken Maximum units per token id within the drop.
     * @return initializedItems Number of unique token ids minted at least once.
     * @return minted Total units minted so far across all token ids in the drop.
     */
    function getDrop(uint256 dropId)
        external
        view
        returns (
            string memory baseURI,
            uint256 startTime,
            uint256 endTime,
            uint256 pricePerNFT,
            uint256 maxMintAmountPerUser,
            bool active,
            uint256 maxSupply,
            uint256 supplyPerToken,
            uint256 initializedItems,
            uint256 minted
        )
    {
        Drop storage d = drops[dropId];
        return (
            d.baseURI,
            d.startTime,
            d.endTime,
            d.pricePerNFT,
            d.maxMintAmountPerUser,
            d.active,
            d.maxSupply,
            d.supplyPerToken,
            d.initializedItems,
            d.minted
        );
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
     * @notice Renouncing ownership is disabled for drop clones.
     * @dev Reverts so ownership can never be set to address(0). A renounced drop would
     *      lose all admin (drop management, royalty, mint) and, if a paid drop were live,
     *      would burn mint proceeds to address(0). Ownership can still be transferred;
     *      there is intentionally no recovery role.
     */
    function renounceOwnership() public override onlyOwner {
        revert RenounceOwnershipDisabled();
    }
}
