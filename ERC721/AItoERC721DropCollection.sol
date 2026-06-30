// SPDX-License-Identifier: MIT

// Specifies the Solidity compiler version
pragma solidity 0.8.34;

import { ReentrancyGuard } from "@openzeppelin/contracts@5.6.1/utils/ReentrancyGuard.sol";
import { OwnableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/access/OwnableUpgradeable.sol";
import { ERC2981Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/token/common/ERC2981Upgradeable.sol";
import { Address } from "@openzeppelin/contracts@5.6.1/utils/Address.sol";
import { BitMaps } from "@openzeppelin/contracts@5.6.1/utils/structs/BitMaps.sol";
import { Strings } from "@openzeppelin/contracts@5.6.1/utils/Strings.sol";
import { ERC721AUpgradeable } from "erc721a-upgradeable@4.3.0/contracts/ERC721AUpgradeable.sol";
import "../common/Errors.sol";

/**
 * @title AItoERC721DropCollection — ERC721A‑based collection with timed drops
 * @author Eduard Bokshorn
 * @custom:security-contact security@aitonft.io
 * @notice ERC721A collection with collection‑wide royalties and timed drops; supports single/batch owner mints and user drop purchases.
 * @dev Deployed as an EIP-1167 clone; token IDs start at 1; effects‑before‑interactions; royalties via ERC‑2981.
 *      Metadata is resolved in this order:
 *      (1) Per‑token override set by owner single mint
 *      (2) Drop mapping via packed `(dropId << 224) | suffix` per token id
 *      (3) Owner batch ranges (baseURI + derived suffix)
 *      For owner batch mints, only BatchRange {startId,endId,baseURI} is stored; suffix is derived as `(tokenId - startId) + 1`.
 *      Drop storage:
 *      - `_drops[dropId].used` is a BitMap marking used suffixes within that drop (ensures uniqueness of each suffix/token).
 *      - `_dropPacked[tokenId]` holds the `(dropId, suffix)` pair so tokenURI can resolve in O(1) without scanning.
 *      Notes:
 *      - Owner batch calls must pass strictly sequential suffixes 1..n; values are validated but not stored.
 *      - Drop purchases do not require sequential suffixes, only uniqueness within the drop and adherence to caps.
 */
contract AItoERC721DropCollection is ERC721AUpgradeable, OwnableUpgradeable, ReentrancyGuard, ERC2981Upgradeable {

    // ============ State Variables ============

    using Strings for uint256;
    using BitMaps for BitMaps.BitMap;

    uint256 private constant MAX_DROP_TIME_LIMIT = 90 days;

    // ====== Metadata storage ======

    // Mapping of tokenId => URI override
    mapping(uint256 => string) private _tokenURIOverrides;
    // Mapping of tokenId => packed drop data: [ dropId (upper 32 bits) | suffix (lower 224 bits) ]
    mapping(uint256 => uint256) private _dropPacked;
    uint256 private constant DROP_SHIFT = 224;
    uint256 private constant SUFFIX_MASK = type(uint224).max;
    // Batch structure and storage
    struct BatchRange { uint256 startId; uint256 endId; string baseURI; }
    BatchRange[] private _batches;

    /**
    * @notice Drop settings for a timed sale.
    * @param baseURI Base token URI (e.g., ipfs://CID/).
    * @param startTime Sale start timestamp (secs).
    * @param endTime Sale end timestamp (no mints ≥ this).
    * @param pricePerNFT Price per NFT (wei).
    * @param maxMintAmountPerUser Per-address mint cap.
    * @param active Whether the drop is active.
    * @param maxSupply Max NFTs for this drop.
    * @param mintedPerUser Mints per address.
    * @param minted Total minted in this drop.
    * @param used BitMap of used suffixes within this drop.
    */
    struct Drop {
        string baseURI;
        uint256 startTime;
        uint256 endTime;
        uint256 pricePerNFT;
        uint256 maxMintAmountPerUser;
        bool active;
        uint256 maxSupply;
        mapping(address => uint256) mintedPerUser;
        uint256 minted;
        BitMaps.BitMap used; 
    }

    /** @notice Mapping of drop id → drop details (private due to nested mappings/BitMap). */
    mapping(uint256 => Drop) private _drops;
 
    /** @notice Next drop id to assign */
    uint256 public nextDropId;
    
    /** @notice Permanent baseURI reuse guard for drops. */
    mapping(bytes32 => bool) private _usedDropBaseURIHashes;

    // ============ Events ============

    /* solhint-disable gas-indexed-events */
    /**
     * @notice Emitted when a single token is minted by owner.
     * @param tokenId Newly minted token id.
     * @param creator Collection owner.
     * @param minter Minter address.
     * @param tokenURI Token URI.
     */
    event UserTokenMinted(
        uint256 indexed tokenId,
        address indexed creator,
        address minter,
        string tokenURI
    );

    /**
     * @notice Emitted when multiple tokens are minted by owner.
     * @param tokenIds Newly minted token ids.
     * @param creator Collection owner.
     * @param minter Minter address.
     * @param baseURI Shared base URI.
     * @param suffixes Numeric suffixes per token id.
     * @param isDrop Whether this mint came from a drop purchase path.
     */
    event MultipleTokenMinted(
        uint256[] tokenIds,
        address indexed creator,
        address minter,
        string baseURI, 
        uint256[] suffixes,
        bool isDrop
    );

    /**
     * @notice Emitted when a drop is created.
     * @param dropId New drop id.
     * @param creator Collection owner.
     * @param startTime Start timestamp.
     * @param endTime End timestamp.
     * @param pricePerNFT Price per NFT.
     * @param maxMintAmountPerUser Max per address.
     * @param maxSupply Max supply.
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
        string baseURI
    );

    /**
     * @notice Emitted when user purchases from drop.
     * @param dropId Drop id.
     * @param creator Collection owner.
     * @param buyer Buyer address.
     * @param baseURI Drop base URI.
     * @param suffixes Minted suffixes.
     * @param pricePerNFT Price per NFT.
     */
    event DropPurchase(
        uint256 indexed dropId,
        address indexed creator,
        address buyer,
        string baseURI,
        uint256[] suffixes,
        uint256 pricePerNFT
    );

    /**
     * @notice Emitted when a drop is cancelled.
     * @param dropId Drop id.
     * @param creator Collection owner.
     */
    event DropCancelled(uint256 indexed dropId, address indexed creator);

    /* solhint-disable gas-indexed-events */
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
    * @param name_ The collection name.
    * @param symbol_ The collection symbol.
    * @param initialOwner The address of the initial owner; must not be zero.
    * @param initialRoyalty The default royalty in basis points (max 1_000 = 10%).
    */
    function initialize(
        string memory name_,
        string memory symbol_,
        address initialOwner,
        uint96 initialRoyalty
    ) external initializer initializerERC721A() {
        if (initialOwner == address(0)) revert ZeroAddress();
        if (initialRoyalty > 1_000) revert RoyaltyTooHigh();
        __ERC721A_init(name_, symbol_);
        __Ownable_init(initialOwner);
        __ERC2981_init();
        _setDefaultRoyalty(initialOwner, initialRoyalty);
    }

    // ============ Owner & Security Functions ============

    /**
    * @notice Cancel a drop.
    * @param dropId The ID of the drop to cancel.
    */
    function cancelDrop(uint256 dropId) external onlyOwner {
        Drop storage drop = _drops[dropId];
        if (!drop.active) revert DropNotActive();
        drop.active = false;
        emit DropCancelled(dropId, owner());    
    }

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
    * @notice External function to mint a new token. Only accessible by the owner.
    * @param uri_ The URI for the token's metadata.
    * @return newTokenId The ID of the newly minted token.
    */
    function mintToken(string calldata uri_) external onlyOwner nonReentrant returns (uint256) {
        if (bytes(uri_).length == 0) revert InvalidURI();

        uint256 newTokenId = _next();
        _tokenURIOverrides[newTokenId] = uri_;

        _mintAgnostic(msg.sender, 1);

        emit UserTokenMinted(newTokenId, owner(), msg.sender, uri_);

        return newTokenId;
    }

    /**
    * @notice Mint multiple tokens with a shared baseURI and per‑token numeric suffixes. Only owner.
    * @param baseURI The shared base URI for the batch (e.g., "ipfs://<CID>/").
    * @param suffixes Numeric suffixes appended to baseURI for each token.
    * @return tokenIds An array of IDs for the newly minted tokens.
    */
    function mintMultipleTokens(
        string calldata baseURI,
        uint256[] calldata suffixes
    ) external onlyOwner nonReentrant returns (
        uint256[] memory
    ) {
        if (bytes(baseURI).length == 0 || suffixes.length == 0) revert InvalidURI();
        if (suffixes.length > 100) revert MaxPerMintExceeded();
        _requireSequential(suffixes);

        uint256 qty = suffixes.length;
        uint256[] memory tokenIds = new uint256[](qty);
        uint256 startId = _next();

        for (uint256 i = 0; i < qty; ++i) tokenIds[i] = startId + i;

        _batches.push(BatchRange({ startId: startId, endId: startId + qty - 1, baseURI: baseURI }));

        _mintAgnostic(msg.sender, qty);

        emit MultipleTokenMinted(tokenIds, owner(), msg.sender, baseURI, suffixes, false);

        return tokenIds;
    }

    /* solhint-disable function-max-lines, not-rely-on-time, gas-strict-inequalities */
    /**
    * @notice Initiates a drop by setting the baseURI and basic parameters.
    * @param baseURI The base URI of the drop (e.g., "ipfs://<CID>/").
    * @param startTime The start time for the drop.
    * @param endTime The end time for the drop (no mints allowed at or after this timestamp).
    * @param pricePerNFT The price per NFT in the drop.
    * @param maxMintAmountPerUser The maximum amount of NFTs a user can mint from the drop.
    * @param maxSupply The maximum number of NFTs that can be minted in the drop.
    * @dev Start‑time checks use block.timestamp and are subject to small validator skew; this tolerance is accepted.
    *      UIs should avoid scheduling drops extremely close to the current time and include a small buffer.
    */
    function initiateDrop(
        string calldata baseURI,
        uint256 startTime,
        uint256 endTime,
        uint256 pricePerNFT,
        uint256 maxMintAmountPerUser,
        uint256 maxSupply
    ) external onlyOwner {
        if (bytes(baseURI).length == 0) revert InvalidURI();
        if (startTime < block.timestamp + 23 hours) revert StartTooSoon();
        if (startTime > block.timestamp + MAX_DROP_TIME_LIMIT) revert StartTooLate();
        if (endTime <= startTime || endTime - startTime > MAX_DROP_TIME_LIMIT) revert InvalidEndTime();
        if (maxSupply == 0 || maxSupply > 10_000) revert InvalidMaxSupply();
        if (maxMintAmountPerUser == 0) revert QuantityMustBeGtZero();
        bytes32 baseURIHash = keccak256(bytes(baseURI));
        if (_usedDropBaseURIHashes[baseURIHash]) revert BaseURIAlreadyUsed();
        _usedDropBaseURIHashes[baseURIHash] = true;

        uint256 dropId = ++nextDropId;

        Drop storage newDrop = _drops[dropId];
        newDrop.baseURI = baseURI;
        newDrop.startTime = startTime;
        newDrop.endTime = endTime;
        newDrop.pricePerNFT = pricePerNFT;
        newDrop.maxMintAmountPerUser = maxMintAmountPerUser;
        newDrop.active = true;
        newDrop.maxSupply = maxSupply;

        emit DropCreated(dropId, owner(), startTime, endTime, pricePerNFT, maxMintAmountPerUser, maxSupply, baseURI);
    }

    /**
    * @notice Mint multiple tokens from a drop.
    * @param dropId The ID of the drop to mint from.
    * @param suffixes Numeric suffixes that, when appended to the drop's baseURI, form the token URI for each token.
    * @dev Enforces [startTime, endTime) and per‑address/supply caps; ensures suffix uniqueness via BitMap.
    *      Packs (dropId, suffix) per token so tokenURI can resolve drop URIs in O(1) without extra storage reads.
    *      UIs should avoid submitting transactions right at the boundary and include a small buffer.
    */
    function mintMultipleFromDrop(
        uint256 dropId,
        uint256[] calldata suffixes
    ) external payable nonReentrant {
        Drop storage drop = _drops[dropId];
        if (block.timestamp < drop.startTime) revert DropNotStarted();
        if (!drop.active) revert DropNotActive();
        if (block.timestamp >= drop.endTime) revert DropEnded();
        if (suffixes.length == 0) revert InvalidURI();
        if (suffixes.length > 100) revert MaxPerMintExceeded();
        if (drop.minted + suffixes.length > drop.maxSupply) revert SupplyLimitExceeded();
        if (drop.mintedPerUser[msg.sender] + suffixes.length > drop.maxMintAmountPerUser) revert UserLimitExceeded();

        string memory base = drop.baseURI;

        for (uint256 i = 0; i < suffixes.length; ++i) {
            uint256 s = suffixes[i];
            if (s == 0 || s > drop.maxSupply) revert SupplyLimitExceeded();
            if (drop.used.get(s)) revert ItemNotAvailable();
            drop.used.set(s);
        }

        uint256 length = suffixes.length;
        uint256[] memory tokenIds = new uint256[](length);

        uint256 totalCost = drop.pricePerNFT * length;
        if (totalCost != 0) {
            if (msg.value < totalCost) revert InsufficientFunds();
        }

        drop.mintedPerUser[msg.sender] += length;
        drop.minted += length;

        uint256 startIdDrop = _next();
        for (uint256 i = 0; i < length; ++i) {
            uint256 tid = startIdDrop + i;
            _dropPacked[tid] = (dropId << DROP_SHIFT) | suffixes[i];
            tokenIds[i] = tid;
        }

        _mintAgnostic(msg.sender, length);

        if (totalCost != 0) {
            Address.sendValue(payable(owner()), totalCost);
        }

        if (msg.value > totalCost) {
            Address.sendValue(payable(msg.sender), msg.value - totalCost);
        }

        emit MultipleTokenMinted(tokenIds, owner(), msg.sender, base, suffixes, true);
        emit DropPurchase(dropId, owner(), msg.sender, base, suffixes, drop.pricePerNFT);
    }

    /**
     * @notice Mint helper that chooses between _mint and _safeMint based on recipient type.
     * @param to Recipient address.
     * @param qty Number of tokens to mint.
     */
    function _mintAgnostic(address to, uint256 qty) internal {
        if (to.code.length == 0) {
            _mint(to, qty);
        } else {
            _safeMint(to, qty);
        }
    }

    // ============ Helper & View Functions ============

    /**
    * @notice Override to start token IDs at 1 instead of 0.
    * @return The starting token ID.
    */
    function _startTokenId() internal view virtual override returns (uint256) { return 1; }

    /**
     * @notice Get the next token ID to be minted.
     * @return The next token ID.
     */
    function _next() internal view returns (uint256) { return _nextTokenId(); }

    /**
     * @notice Ensure the provided suffixes are strictly sequential.
     * @param suffixes Array of numeric suffixes.
     * @return base The base (first) suffix.
     */
    function _requireSequential(uint256[] calldata suffixes) internal pure returns (uint256 base) {
        base = suffixes[0];
        if (base != 1) revert InvalidURI();
        for (uint256 i = 1; i < suffixes.length; ++i) {
            if (suffixes[i] != base + i) revert InvalidURI();
        }
    }

    /**
    * @notice Resolve token metadata URI in order: per‑token override → drop(baseURI+suffix) → owner batch(baseURI+derived suffix).
    * @param tokenId Token id whose metadata URI is requested.
    * @return uri The resolved token metadata URI.
    */
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        if (!_exists(tokenId)) revert URIQueryForNonexistentToken();

        // 1. Check for per-token override
        string memory ovr = _tokenURIOverrides[tokenId];
        if (bytes(ovr).length != 0) return ovr;

        // 2. Check for drop-based URI
        uint256 packed = _dropPacked[tokenId];
        if (packed != 0) {
            uint256 dId = packed >> DROP_SHIFT;
            uint256 sfx = packed & SUFFIX_MASK;
            Drop storage d = _drops[dId];
            if (sfx == 0) revert InvalidURI();
            return string(abi.encodePacked(d.baseURI, sfx.toString()));
        }

        // 3. Resolve via owner batch ranges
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
     * @notice Read basic drop details for UI without exposing internal mappings/bitmap.
     * @param dropId The id of the drop to read.
     * @return baseURI Drop base URI
     * @return startTime Start timestamp
     * @return endTime End timestamp
     * @return pricePerNFT Price per NFT
     * @return maxMintAmountPerUser Max per address
     * @return active Whether the drop is active
     * @return maxSupply Max supply for the drop
     * @return minted Total minted so far in the drop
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
            uint256 minted
        )
    {
        Drop storage d = _drops[dropId];
        return (
            d.baseURI,
            d.startTime,
            d.endTime,
            d.pricePerNFT,
            d.maxMintAmountPerUser,
            d.active,
            d.maxSupply,
            d.minted
        );
    }

    /**
    * @notice Overridden function to indicate which interfaces are supported.
    * @param interfaceId The ID of the interface to check for support.
    * @return bool True if the interface is supported, false otherwise.
    */
    function supportsInterface(bytes4 interfaceId) public view virtual override(ERC721AUpgradeable, ERC2981Upgradeable) returns (bool) {
        return ERC721AUpgradeable.supportsInterface(interfaceId) || ERC2981Upgradeable.supportsInterface(interfaceId);
    } 

    /**
    * @notice Burn cleanup hook for ERC721A; deletes per‑token overrides and packed drop data on burn.
    * @param from Sender address; zero on mint.
    * @param to Recipient address; zero on burn.
    * @param startTokenId First token id being transferred/burned.
    * @param quantity Number of tokens transferred/burned.
    */
    function _afterTokenTransfers(
        address from,
        address to,
        uint256 startTokenId,
        uint256 quantity
    ) internal override {
        super._afterTokenTransfers(from, to, startTokenId, quantity);
        if (to == address(0)) {
            uint256 end = startTokenId + quantity;
            for (uint256 tid = startTokenId; tid < end; ++tid) {
                if (bytes(_tokenURIOverrides[tid]).length != 0) delete _tokenURIOverrides[tid];
                if (_dropPacked[tid] != 0) delete _dropPacked[tid];
            }
        }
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
