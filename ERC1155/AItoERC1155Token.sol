// SPDX-License-Identifier: MIT

// Specifies the Solidity compiler version.
pragma solidity 0.8.34;

import { ReentrancyGuard } from "@openzeppelin/contracts@5.6.1/utils/ReentrancyGuard.sol";
import { OwnableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/access/OwnableUpgradeable.sol";
import { PausableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/utils/PausableUpgradeable.sol";
import { UUPSUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/proxy/utils/UUPSUpgradeable.sol";
import { ERC1155Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/token/ERC1155/ERC1155Upgradeable.sol";
import { ERC2981Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/token/common/ERC2981Upgradeable.sol";
import { Strings } from "@openzeppelin/contracts@5.6.1/utils/Strings.sol";
import "../common/Errors.sol";

/**
 * @title AItoERC1155Token — Upgradeable ERC‑1155 (multiples)
 * @author Eduard Bokshorn
 * @custom:security-contact security@aitonft.io
 * @notice UUPS‑upgradeable ERC‑1155 supporting single mints with per‑token URI overrides and batch mints via 
           baseURI + sequential numeric suffixes.
 * @dev Storage is minimized for metadata:
 *      - For single mints, a per‑token URI override is stored.
 *      - For batch mints, only a BatchRange {startId,endId,baseURI} is stored; 
 *        the suffix for each token is derived as (tokenId - startId) + 1.
 *      - Batch calls must pass strictly sequential suffixes 1..n; the values are validated but not stored.
 *      Royalties: if a non‑zero royalty is provided, a per‑token ERC‑2981 royalty is set. 
 *      When zero, the token leaves per‑token royalty unset (falls back to a collection default if configured via future upgrades).
 */
contract AItoERC1155Token is
    UUPSUpgradeable,
    OwnableUpgradeable,
    ReentrancyGuard,
    ERC1155Upgradeable,
    ERC2981Upgradeable,
    PausableUpgradeable
{

    // ============ State Variables ============
    
    using Strings for uint256;
    
    // Sequential token id counter starting at 0; first minted id will be 1.
    uint256 private _nextTokenId;

    /** @notice Maximum number of token types that can be minted in a single transaction. */
    uint256 public maxMintPerBatch;

    /** @notice Human‑readable collection name. */
    string public name;

    /** @notice Human‑readable collection symbol. */
    string public symbol;

    // Governance assumption: `owner()` and `_securityAddress` are intended to be
    // separate Safe multisigs with at least 2-of-3 signers.
    // Secondary privileged address for recovery/emergency operations.
    address private _securityAddress;

    // ====== Metadata storage ======
    
    // Mapping of tokenId => URI override (used for single mints)
    mapping(uint256 => string) private _tokenURIOverrides;
    // Batch structure and storage
    struct BatchRange { uint256 startId; uint256 endId; string baseURI; }
    BatchRange[] private _batches;

    // ============ Events ============

    /* solhint-disable gas-indexed-events */
    /**
     * @notice Emitted when a new token type is minted via single mint.
     * @param tokenId The newly minted token id.
     * @param creator The creator (message sender) address.
     * @param cid The token metadata URI or CID string (stored as override).
     * @param royaltyAmount Royalty in basis points set for this token id (0 = no per‑token override set).
     * @param amount Amount minted for this token id.
     */
    event TokenMinted(
        uint256 indexed tokenId,
        address indexed creator,
        string cid,
        uint256 royaltyAmount,
        uint256 amount
    );

    /**
     * @notice Emitted when multiple token types are minted using batch mode.
     * @param tokenIds The array of newly minted token ids.
     * @param creator The creator (message sender) address.
     * @param minter The minter address (same as creator here).
     * @param baseURI The shared base URI used to compose token metadata.
     * @param suffixes The numeric suffix per token id used to compose the final URI. Must be 1..n for the call.
     * @param royaltyAmounts The royalty basis points for each token id (0 leaves per‑token royalty unset).
     * @param amounts The minted amounts for each token id.
     */
    event BatchTokenMinted(
        uint256[] tokenIds,
        address indexed creator,
        address minter,
        string baseURI,
        uint256[] suffixes,
        uint256[] royaltyAmounts,
        uint256[] amounts
    );

    // ============ Initialization ============
    
    /**
     * @notice Initialize contract state.
     * @param securityAddress Additional security address (non-zero).
     */
    function initialize(address securityAddress) public initializer {
        if (securityAddress == address(0)) revert ZeroAddress();
        __ERC1155_init("");
        __Ownable_init(msg.sender);
        __ERC2981_init();
        __Pausable_init();
        name = "AITONFTMultiples";
        symbol = "AINFT+";
        _securityAddress = securityAddress;
        maxMintPerBatch = 100;
    }

   /**
    * @notice Disable initialization on the implementation contract.
    * @dev Upgradeable pattern: prevents misuse of the implementation.
    */
    constructor() {
        _disableInitializers();
    }

    // ============ Owner & Security Functions ============

    /**
     * @notice Pauses the contract, disabling new mints.
     * @dev Only the owner can pause the contract. This is for emergency use.
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpauses the contract, enabling new mints.
     * @dev Only the owner can unpause the contract.
     */
    function unpause() external onlyOwner {
        _unpause();
    }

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
     * @notice Updates the maximum limit for batch minting.
     * @param _maxMintTokens The new maximum number of tokens that can be minted at once.
     */
    function updateMaxMintTokens(uint256 _maxMintTokens) external onlyOwner {
        maxMintPerBatch = _maxMintTokens;
    }

    /* solhint-disable no-empty-blocks */
    /**
     * @notice Authorize upgrade to a new implementation.
     * @param newImplementation Address of new implementation.
     */
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}

    // ============ Core Logic ============

    /**
    * @notice Mint a new token type with a per‑token URI override.
    * @param tokenURI The token metadata URI (CID or URL).
    * @param royaltyAmount Royalty in basis points (max 1_000). When 0, no per‑token royalty override is set.
    * @param amount The number of units to mint.
    * @return newTokenId The ID of the newly minted token type.
    */
    function mintToken(
        string calldata tokenURI,
        uint256 royaltyAmount,
        uint256 amount
    ) external nonReentrant whenNotPaused returns (uint256) {
        if (bytes(tokenURI).length == 0) revert InvalidURI();
        if (royaltyAmount > 1_000) revert RoyaltyTooHigh();
        if (amount == 0) revert QuantityMustBeGtZero();

        // Increment and retrieve new token id (overflow safe in 0.8+)
        uint256 newTokenId = ++_nextTokenId;

        _tokenURIOverrides[newTokenId] = tokenURI;

        if (royaltyAmount != 0) {
            _setTokenRoyalty(newTokenId, msg.sender, uint96(royaltyAmount));
        }

        _mint(msg.sender, newTokenId, amount, "");

        emit TokenMinted(newTokenId, msg.sender, tokenURI, royaltyAmount, amount);

        return newTokenId;
    }

    /**
    * @notice Batch mint multiple token types using a single BatchRange entry.
    * @dev Suffixes must be strictly sequential starting at 1 (1..n) for each call; they are validated and not stored.
    *      The final URI for tokenId in this batch becomes `string.concat(baseURI, ((tokenId - startId) + 1).toString())`.
    * @param baseURI Shared base URI (e.g., "ipfs://<CID>/").
    * @param suffixes Numeric suffix per token to compose metadata URI (must be 1..n for this call).
    * @param royaltyAmounts Royalties in basis points per token type (max 1_000).
    * @param amounts Amounts to mint per token type.
    * @return tokenIds IDs of the newly minted token types.
    */
    function mintMultipleTokens(
        string calldata baseURI,
        uint256[] calldata suffixes,
        uint256[] calldata royaltyAmounts,
        uint256[] calldata amounts
    ) external nonReentrant whenNotPaused returns (uint256[] memory) {
        if (bytes(baseURI).length == 0 || suffixes.length == 0) revert InvalidURI();
        if (!(suffixes.length == royaltyAmounts.length && suffixes.length == amounts.length)) revert ArrayLengthMismatch();
        if (suffixes.length > maxMintPerBatch) revert MaxPerMintExceeded();

        _requireSequential(suffixes);

        uint256[] memory tokenIds = new uint256[](suffixes.length);
        uint256 length = suffixes.length;
        uint256 startId = _nextTokenId;

        for (uint256 i = 0; i < length; ++i) {
            if (royaltyAmounts[i] > 1_000) revert RoyaltyTooHigh();
            if (amounts[i] == 0) revert QuantityMustBeGtZero();
            tokenIds[i] = startId + i + 1;
            if (royaltyAmounts[i] != 0) {
                _setTokenRoyalty(tokenIds[i], msg.sender, uint96(royaltyAmounts[i]));
            }
        }

        _nextTokenId = startId + length;

        _batches.push(BatchRange({ startId: startId + 1, endId: _nextTokenId, baseURI: baseURI }));

        _mintBatch(msg.sender, tokenIds, amounts, "");

        emit BatchTokenMinted(tokenIds, msg.sender, msg.sender, baseURI, suffixes, royaltyAmounts, amounts);
        
        return tokenIds;
    }
    
    // ============ Helper & View Functions ============

    /**
     * @notice Ensure the provided suffixes are strictly sequential starting at 1 (1..n for each call).
     * @dev Accepts calldata to avoid unnecessary memory copies from external functions.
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
     * @notice Checks if the contract supports a given interface.
     * @param interfaceId The bytes4 interface identifier, as per ERC-165.
     * @return bool True if the contract supports the given interface, false otherwise.
     */
    function supportsInterface(bytes4 interfaceId) public view virtual override(ERC1155Upgradeable, ERC2981Upgradeable) returns (bool) {
        return ERC1155Upgradeable.supportsInterface(interfaceId) || ERC2981Upgradeable.supportsInterface(interfaceId);
    }

    /**
     * @notice ERC1155 metadata resolver using per‑token override or batch composition.
     * @dev Resolution order: (1) per‑token override, (2) batch range via binary search and derived suffix.
     *      Reverts InvalidURI if the token id is unknown to both.
     * @param tokenId Token identifier to resolve.
     * @return metadata URI string for tokenId.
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
}
