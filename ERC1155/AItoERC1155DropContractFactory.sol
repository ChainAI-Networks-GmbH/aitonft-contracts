// SPDX-License-Identifier: MIT

// Specifies the Solidity compiler version.
pragma solidity 0.8.34;

// Import statements for dependencies.
import { AItoERC1155DropCollection } from "./AItoERC1155DropCollection.sol";
import { Clones } from "@openzeppelin/contracts@5.6.1/proxy/Clones.sol";
import { Ownable } from "@openzeppelin/contracts@5.6.1/access/Ownable.sol";
import { Pausable } from "@openzeppelin/contracts@5.6.1/utils/Pausable.sol";
import "../common/Errors.sol";

/**
 * @title AItoERC1155DropContractFactory — Deploy ERC‑1155 drop collections
 * @author Eduard Bokshorn
 * @custom:security-contact security@aitonft.io
 * @notice Pausable factory to deploy AItoERC1155DropCollection with name, symbol, and collection‑wide royalty.
 */
contract AItoERC1155DropContractFactory is Ownable, Pausable {

    // ============ State Variables ============

    // Governance assumption: `owner()` and `_securityAddress` are intended to be
    // separate Safe multisigs with at least 2-of-3 signers.
    // Additional security address.
    address private _securityAddress;

    /// @notice The ERC1155 drop collection implementation all clones delegate to.
    address public immutable implementation;

    // ============ Events ============
    
    /* solhint-disable gas-indexed-events */
    /**
     * @notice Emitted when a new ERC1155 drop collection contract is created.
     * @param creator The EOA or contract that created the drop collection.
     * @param contractAddress The address of the newly deployed drop collection.
     * @param name The name provided for the collection.
     * @param symbol The symbol provided for the collection.
     * @param initialRoyalty Initial collection-wide royalty in basis points (max 1_000).
     */
    event DropContractCreated(address indexed creator, address indexed contractAddress, string name, string symbol, uint96 initialRoyalty);

    // ============ Initialization ============
    
    /* solhint-disable func-visibility */
    /**
     * @notice Initialize the factory with a security address and the pre-deployed implementation.
     * @param securityAddress Additional privileged address (non‑zero).
     * @param implementation_ Pre-deployed AItoERC1155DropCollection implementation address (non-zero).
     */
    constructor(address securityAddress, address implementation_) Ownable(msg.sender) {
        if (securityAddress == address(0)) revert ZeroAddress();
        if (implementation_ == address(0)) revert ZeroAddress();
        if (implementation_.code.length == 0) revert InvalidImplementation();
        _securityAddress = securityAddress;
        implementation = implementation_;
    }

    // ============ Owner & Security Functions ============
    
    /**
     * @notice Pause the contract to stop creating new tokens.
     * @dev Only the owner can pause the contract. Only for emergency use.
     */
    function pause() external onlyOwner {
        _pause();
    }

    /**
     * @notice Unpause the contract to resume creating new tokens.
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

    // ============ Core Logic ============

    /**
     * @notice Create a new AItoERC1155DropCollection contract.
     * @param name The name of the new ERC1155 token (1–50 UTF-8 bytes).
     * @param symbol The symbol of the new ERC1155 token (1–6 UTF-8 bytes).
     * @param initialRoyalty Initial collection-wide royalty in basis points (max 1_000 = 10%).
     * @dev The new contract's ownership is transferred to the message sender.
     */
    function createToken(string calldata name, string calldata symbol, uint96 initialRoyalty) external whenNotPaused {
        uint256 nameLength = bytes(name).length;
        uint256 symbolLength = bytes(symbol).length;

        if (nameLength == 0 || nameLength > 50) revert InvalidName();
        if (symbolLength == 0 || symbolLength > 6) revert InvalidSymbol();
        if (initialRoyalty > 1_000) revert RoyaltyTooHigh();

        address clone = Clones.clone(implementation);
        AItoERC1155DropCollection(clone).initialize(name, symbol, msg.sender, initialRoyalty);

        emit DropContractCreated(msg.sender, clone, name, symbol, initialRoyalty);
    }
}
