// SPDX-License-Identifier: MIT

// Specifies the Solidity compiler version.
pragma solidity 0.8.34;

// Import statements for dependencies.
import { ReentrancyGuard } from "@openzeppelin/contracts@5.6.1/utils/ReentrancyGuard.sol";
import { OwnableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/access/OwnableUpgradeable.sol";
import { PausableUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/utils/PausableUpgradeable.sol";
import { UUPSUpgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/proxy/utils/UUPSUpgradeable.sol";
import { ERC2981Upgradeable } from "@openzeppelin/contracts-upgradeable@5.6.1/token/common/ERC2981Upgradeable.sol";
import { Strings } from "@openzeppelin/contracts@5.6.1/utils/Strings.sol";
import "erc721a-upgradeable@4.3.0/contracts/ERC721AUpgradeable.sol";
import "../common/Errors.sol";

/**
 * @title AItoERC721Token — Upgradeable ERC721A (singles + batches)
 * @author Eduard Bokshorn
 * @custom:security-contact security@aitonft.io
 * @notice UUPS‑upgradeable ERC721A with optional ERC‑2981 royalties; supports single and batch mints 
           with URI overrides or batch ranges.
 * @dev Storage is minimized for metadata:
 *      - For single mints, a per‑token URI override is stored.
 *      - For batch mints, only a BatchRange {startId,endId,baseURI} is stored; 
 *        the suffix for each token is derived as (tokenId - startId) + 1.
 *      - Batch calls must pass strictly sequential suffixes 1..n; the values are validated but not stored.
 *      Token IDs start at 1. Royalties: if a non‑zero royalty is provided, a per‑token ERC‑2981 royalty is set. 
 *      When zero, the token leaves per‑token royalty unset (falls back to a collection default if configured via future upgrades).
 */
contract AItoERC721Token is
    UUPSUpgradeable,
    ERC721AUpgradeable,
    OwnableUpgradeable,
    ReentrancyGuard,
    ERC2981Upgradeable,
    PausableUpgradeable
{

    // ============ State Variables ============
    
    using Strings for uint256;

    // Governance assumption: `owner()` and `_securityAddress` are intended to be
    // separate Safe multisigs with at least 2-of-3 signers.
    // Secondary privileged address for recovery/emergency operations.
    address private _securityAddress;

    /** @notice Maximum number of tokens allowed per batch mint */
    uint256 public maxMintPerBatch;

    // ============ Events ============
    
    /* solhint-disable gas-indexed-events */
    /**
     * @notice Emitted when a token is minted
     * @param tokenId Newly minted token id.
     * @param creator Creator/minter.
     * @param tokenURI Metadata URI.
     * @param royaltyAmount Royalty basis points.
     */
    event TokenMinted(uint256 indexed tokenId, address indexed creator, string tokenURI, uint256 royaltyAmount);

    /**
     * @notice Emitted when multiple tokens are minted in a batch
     * @param tokenIds Newly minted token ids.
     * @param creator Creator/minter.
     * @param baseURI Shared base URI.
     * @param suffixes Numeric suffixes per token id.
     * @param royaltyAmounts Royalty basis points per token id.
     */
    event MultipleTokenMinted(
        uint256[] tokenIds,
        address indexed creator,
        string baseURI, 
        uint256[] suffixes,
        uint256[] royaltyAmounts
    );

    // ============ Initialization ============

    /**
     * @notice Initialize contract state.
     * @dev Callable once. Sets name/symbol, owner, and default limits.
     * @param securityAddress Additional security address (cannot be zero).
     */
    function initialize(address securityAddress) public initializer initializerERC721A() {
        if (securityAddress == address(0)) revert ZeroAddress();
        __ERC721A_init("AITONFTSingles", "AINFT");
        __Ownable_init(msg.sender);
        __ERC2981_init();
        __Pausable_init();
        _securityAddress = securityAddress;
        maxMintPerBatch = 100;
    }

    // ====== Metadata storage ======
    
    // Mapping of tokenId => URI override
    mapping(uint256 => string) private _tokenURIOverrides;

    // Batch structure and storage
    struct BatchRange { uint256 startId; uint256 endId; string baseURI; }
    BatchRange[] private _batches;

    /**
     * @notice Disable initialization on the implementation to prevent misuse.
     */
    constructor() {
        _disableInitializers();
    }

    // ============ Owner & Security Functions ============

    /**
     * @notice Pause the contract to disallow new mints.
     * @dev Only owner; emergency use.
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpause the contract to re-enable new mints.
     * @dev Only owner.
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
     * @notice Update security address (by owner) or transfer ownership (by security).
     * @param newOwner New contract owner if called by security (non-zero).
     * @param newSecurityAddress New security address if called by owner (non-zero).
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
    * @notice Update the maximum number of tokens that can be minted per batch.
    * @param _maxMintTokens New per-batch mint limit.
    */
    function updateMaxMintTokens(uint256 _maxMintTokens) external onlyOwner {
        maxMintPerBatch = _maxMintTokens;
    }
    
    /* solhint-disable no-empty-blocks */
    /**
    * @notice UUPS upgrade authorization hook.
    * @param newImplementation Address of the new implementation.
    * @dev Restricted to owner.
    */
    function _authorizeUpgrade(address newImplementation) internal onlyOwner override {}

    // ============ Core Logic ============

    /**
    * @notice Mint a new token.
    * @param uri Token metadata URI.
    * @param royaltyAmount Royalty in basis points (max 1_000 = 10%).
    * @return newTokenId Newly minted token id.
    */
    function mintToken(string calldata uri, uint256 royaltyAmount) external nonReentrant whenNotPaused returns (uint256 newTokenId) {
        if (bytes(uri).length == 0) revert InvalidURI();
        if (royaltyAmount > 1_000) revert RoyaltyTooHigh();

        uint256 startId = _next();      
        newTokenId = startId;
        _tokenURIOverrides[newTokenId] = uri;
        if (royaltyAmount != 0) _setTokenRoyalty(newTokenId, msg.sender, uint96(royaltyAmount));

        _mintAgnostic(msg.sender, 1);   

        emit TokenMinted(newTokenId, msg.sender, uri, royaltyAmount);

        return newTokenId;
    }

    /**
    * @notice Mint multiple tokens in a single transaction.
    * @param baseURI Shared base URI (e.g., "ipfs://<CID>/").
    * @param suffixes Numeric suffix appended to baseURI per token.
    * @param royaltyAmounts Royalties in basis points per token (max 1_000 = 10%).
    * @return tokenIds Newly minted token ids in mint order.
    */
    function mintMultipleTokens(
        string calldata baseURI,
        uint256[] calldata suffixes,
        uint256[] calldata royaltyAmounts
    ) external nonReentrant whenNotPaused returns (uint256[] memory tokenIds) {
        if (bytes(baseURI).length == 0 || suffixes.length == 0) revert InvalidURI();
        if (suffixes.length != royaltyAmounts.length) revert ArrayLengthMismatch();
        if (suffixes.length > maxMintPerBatch) revert MaxPerMintExceeded();

        _requireSequential(suffixes); 

        uint256 qty = suffixes.length;
        uint256 startId = _next();
        tokenIds = new uint256[](qty);

        for (uint256 i; i < qty; ++i) {
            if (royaltyAmounts[i] > 1_000) revert RoyaltyTooHigh();
            uint256 id = startId + i;
            tokenIds[i] = id;
            if (royaltyAmounts[i] != 0) _setTokenRoyalty(id, msg.sender, uint96(royaltyAmounts[i]));
        }

        _batches.push(BatchRange({ startId: startId, endId: startId + qty - 1, baseURI: baseURI }));

        _mintAgnostic(msg.sender, qty); 

        emit MultipleTokenMinted(tokenIds, msg.sender, baseURI, suffixes, royaltyAmounts);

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
    function _startTokenId() internal pure override returns (uint256) { return 1; }

    /**
     * @notice Get the next token ID to be minted.
     * @return The next token ID.
     */
    function _next() internal view returns (uint256) {
        return _nextTokenId();
    }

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
    * @param tokenId Token id to query.
    * @return The token metadata URI.
    * @dev If a per‑token override exists it is returned; otherwise compose batch baseURI + derived numeric suffix.
    */
    function tokenURI(uint256 tokenId) public view virtual override returns (string memory) {
        if (!_exists(tokenId)) revert URIQueryForNonexistentToken();

        // 1. Check for per-token override
        string memory ovr = _tokenURIOverrides[tokenId];
        if (bytes(ovr).length != 0) return ovr;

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
    * @notice Check if the contract supports a given interface.
    * @param interfaceId The bytes4 interface id as per ERC-165.
    * @return True if supported.
    * @dev Both ERC721 and ERC2981 implement supportsInterface; override to compose the check.
    */
    function supportsInterface(bytes4 interfaceId) public view virtual override(ERC721AUpgradeable, ERC2981Upgradeable) returns (bool) {
        return ERC721AUpgradeable.supportsInterface(interfaceId) || ERC2981Upgradeable.supportsInterface(interfaceId);
    }

    /**
     * @notice After token transfer hook to clean up per-token URI overrides on burn.
     * @param from Sender address; zero on mint.
     * @param to Recipient address; zero on burn.
     * @param startTokenId Token id being transferred/burned.
     * @param quantity Number of tokens transferred/burned.
     */
    function _afterTokenTransfers(
        address from,
        address to,
        uint256 startTokenId,
        uint256 quantity
    ) internal virtual override {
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
}
