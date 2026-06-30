// SPDX-License-Identifier: MIT

// Specifies the Solidity compiler version
pragma solidity 0.8.34;

import { ReentrancyGuard } from "@openzeppelin/contracts@5.6.1/utils/ReentrancyGuard.sol";
import { OwnableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/access/OwnableUpgradeable.sol";
import { ERC2981Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/token/common/ERC2981Upgradeable.sol";
import { ERC721AUpgradeable } from "erc721a-upgradeable@4.3.0/contracts/ERC721AUpgradeable.sol";
import { Strings } from "@openzeppelin/contracts@5.6.1/utils/Strings.sol";
import "../common/Errors.sol";

/**
 * @title AItoERC721UserCollection — ERC721A‑based user collection
 * @author Eduard Bokshorn
 * @custom:security-contact security@aitonft.io
 * @notice ERC721A with collection‑wide royalties; supports single and batch mints with URI overrides or batch ranges.
 * @dev Metadata storage is minimized:
 *      - Single mints store an override in `_tokenURIOverrides`.
 *      - Batch mints append a BatchRange {startId,endId,baseURI}; suffix per token is derived as (tokenId - startId) + 1 at read time.
 *      Token IDs start at 1.
 *      Deployed as an EIP-1167 clone; the bare implementation locks itself via _disableInitializers().
 */
contract AItoERC721UserCollection is ERC721AUpgradeable, OwnableUpgradeable, ReentrancyGuard, ERC2981Upgradeable {

    // ============ State Variables ============

    using Strings for uint256;

    // ====== Metadata storage ======

    // Mapping of tokenId => URI override
    mapping(uint256 => string) private _tokenURIOverrides;
    // Batch structure and storage
    struct BatchRange { uint256 startId; uint256 endId; string baseURI; }
    BatchRange[] private _batches;

    // ============ Events ============

    /* solhint-disable gas-indexed-events */
    /**
     * @notice Emitted when the collection-wide royalty is updated.
     * @param owner Collection owner.
     * @param feeNumerator New royalty basis points.
     */
    event RoyaltyUpdated(address indexed owner, uint96 feeNumerator);

    // ============ Initialization ============

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() { _disableInitializers(); }

    /**
     * @notice Initialize a new clone. Called once by the factory immediately after cloning.
     * @param name_ Name of the collection.
     * @param symbol_ Symbol of the collection.
     * @param initialOwner Initial owner of the collection (non-zero).
     * @param initialRoyalty Initial collection-wide royalty in basis points (max 1_000 = 10%).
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
    * @notice Mint a new token. Only owner.
    * @param uri_ Token metadata URI.
    * @return newTokenId Newly minted token id.
    */
    function mintToken(string calldata uri_) external onlyOwner nonReentrant returns (uint256) {
        if (bytes(uri_).length == 0) revert InvalidURI();

        uint256 newTokenId = _next();
        _tokenURIOverrides[newTokenId] = uri_;

        _mintAgnostic(msg.sender, 1);

        return newTokenId;
    }

    /**
    * @notice Mint multiple tokens using a shared base URI and numeric suffixes.
    * @param baseURI Shared base URI (e.g., "ipfs://<CID>/").
    * @param suffixes Numeric suffix appended to baseURI per token.
    * @return tokenIds Newly minted token ids in mint order.
    */
    function mintMultipleTokens(
        string calldata baseURI,
        uint256[] calldata suffixes
    ) external onlyOwner nonReentrant returns (uint256[] memory) {
        if (bytes(baseURI).length == 0 || suffixes.length == 0) revert InvalidURI();
        if (suffixes.length > 100) revert MaxPerMintExceeded();

        _requireSequential(suffixes);

        uint256 qty = suffixes.length;
        uint256[] memory tokenIds = new uint256[](qty);
        uint256 startId = _next();

        for (uint256 i = 0; i < qty; ++i) tokenIds[i] = startId + i;

        _batches.push(BatchRange({ startId: startId, endId: startId + qty - 1, baseURI: baseURI }));

        _mintAgnostic(msg.sender, qty);

        return tokenIds;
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
    * @notice Get token metadata URI for a given tokenId.
    * @param tokenId Token id to resolve.
    * @return uri Resolved metadata URI.
    * @dev If a per‑token override exists it is returned; otherwise compose batch baseURI + derived numeric suffix.
    */
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        if (!_exists(tokenId)) revert URIQueryForNonexistentToken();

        // 1. Check for per-token override
        string memory ovr = _tokenURIOverrides[tokenId];
        if (bytes(ovr).length != 0) {
            return ovr;
        }

        // 2. Resolve via owner batch ranges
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
    * @notice Check which interfaces are supported.
    * @param interfaceId The ID of the interface to check for support.
    * @return bool True if the interface is supported, false otherwise.
    */
    function supportsInterface(bytes4 interfaceId) public view virtual override(ERC721AUpgradeable, ERC2981Upgradeable) returns (bool) {
        return ERC721AUpgradeable.supportsInterface(interfaceId) || ERC2981Upgradeable.supportsInterface(interfaceId);
    }

    /**
    * @notice Burn cleanup hook for ERC721A; deletes per-token overrides on burn.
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
                if (bytes(_tokenURIOverrides[tid]).length != 0) {
                    delete _tokenURIOverrides[tid];
                }
            }
        }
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
