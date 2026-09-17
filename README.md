# AItoNFT Smart Contracts

MIT License • Solidity 0.8.34

This repository contains the public Solidity contracts for the AItoNFT on-chain system. It is structured as a technical reference for reviewers and integrators.

- AIC: upgradeable credits sale contract for purchasing platform credits with the chain's native token
- ERC721: upgradeable single-token contract, non-upgradeable user collections, non-upgradeable drop collections, and upgradeable marketplace executors (listing and bidding)
- ERC1155: upgradeable multi-token contract, non-upgradeable user collections, non-upgradeable drop collections, and upgradeable marketplace executors (listing and bidding)
- common: centralized custom errors used throughout the system

Marketplace execution is signature-based via EIP-712. Orders use replay protection and cancellation controls; listings support seller-side nonceVersion invalidation, and bidding supports bidder-side nonceVersion invalidation. Royalties follow ERC-2981 and are capped at 10% of sale price in all execution paths. Market fee is capped at 3% and configurable through access-controlled administration.

## Deployed contracts

Mainnet addresses used by aitonft.io. Upgradeable contracts (AICreditsSale, core tokens, listing and bidding executors) are listed by their proxy address, which is the address to integrate against. User and drop collections are deployed per creator through the factories and are not listed here.

| Contract | Ethereum (1) | Polygon (137) | Base (8453) | Robinhood Chain (4663) |
| --- | --- | --- | --- | --- |
| AICreditsSale | [`0xA7b7…6F60`](https://etherscan.io/address/0xA7b7fAD40ec74cE3DeB44a680aBeab610e9d6F60) | [`0x22cF…5BbB`](https://polygonscan.com/address/0x22cF893a32D7ec8258054B0c7954EC8f88615BbB) | [`0x498e…1D17`](https://basescan.org/address/0x498eF42b6E8cb3BDd456BAab1D1e569310C61D17) | [`0xD88B…C025`](https://robinhoodchain.blockscout.com/address/0xD88Bc234Df67775750862ca9d28ac0f351c7C025) |
| AItoERC721Token | [`0x3D0d…Bf90`](https://etherscan.io/address/0x3D0d091b9ca2821C23A20bfB3F7A3780C35bBf90) | [`0x1F5b…e82A`](https://polygonscan.com/address/0x1F5bE3f7d87CD30349Dd547825812B7bCe23e82A) | [`0xB83D…7F48`](https://basescan.org/address/0xB83DC2D8F991AC4bff9B44F7Cf8163e543127F48) | [`0x7a47…239C`](https://robinhoodchain.blockscout.com/address/0x7a4734EA74f64054680BD955eD96bD1BCa75239C) |
| AItoERC721Listing | [`0xfA9c…53c0`](https://etherscan.io/address/0xfA9cdd8f0Fa830586ADbaE94aD54b48C9a5253c0) | [`0xd232…207b`](https://polygonscan.com/address/0xd23282248D5b922d7CEDeb8181CBFaCB4c4B207b) | [`0x6425…f36f`](https://basescan.org/address/0x6425c0ec7F24E7A1b3223FB66C9CC091E5Adf36f) | [`0xe5EA…2f03`](https://robinhoodchain.blockscout.com/address/0xe5EA3726356Ae18E4aB13c8b560AA09d6FCf2f03) |
| AItoERC721Bidding | [`0xAC01…8300`](https://etherscan.io/address/0xAC0199d426EfBf7A1c520C16F965BfF6C4808300) | [`0x0a7E…e992`](https://polygonscan.com/address/0x0a7E41F51fD341913d80b4033cD36B66314De992) | [`0xe989…a42B`](https://basescan.org/address/0xe9894cdE694e11e2f19483A923932d03170ea42B) | [`0xe906…A051`](https://robinhoodchain.blockscout.com/address/0xe90657D074cb539770E1dC650e323f981489A051) |
| AItoERC721ContractFactory | [`0x1eb7…8Dd0`](https://etherscan.io/address/0x1eb7d7204231c9F4814373cbf37Dc70ec3558Dd0) | [`0xF6cc…49cF`](https://polygonscan.com/address/0xF6ccBA02ce88AD19bDBb54b5f2cBA3E8b7D449cF) | [`0x4594…Bfa7`](https://basescan.org/address/0x45945729019bD22a77CBad2B12b58877526eBfa7) | [`0x826d…30cD`](https://robinhoodchain.blockscout.com/address/0x826de4D7aCD0c1c8042b5000f895C18CFc7c30cD) |
| AItoERC721DropContractFactory | [`0x83D5…f415`](https://etherscan.io/address/0x83D5a3676e7ab7c702Db5dBdC6aB6db24f7Cf415) | [`0xE166…0A85`](https://polygonscan.com/address/0xE166dBE9F57173Ae1a166dA3A2246D47Dbca0A85) | [`0x1487…8781`](https://basescan.org/address/0x148774e4Cd6a06fA06Ad7718bF8b5026E5af8781) | [`0x3A53…462E`](https://robinhoodchain.blockscout.com/address/0x3A535BaD7187d53dB5530d0ed2c7B39da0d5462E) |
| AItoERC1155Token | [`0x31f9…f914`](https://etherscan.io/address/0x31f9f4939CFA7e75Ee7316A948bD06c26A66f914) | [`0xd4bE…B578`](https://polygonscan.com/address/0xd4bE8Bf95aAb1E8207e857EAD7CC8a5BBA4dB578) | [`0x23ba…D36B`](https://basescan.org/address/0x23baE18be0f50f708C48838e520B1962Bde0D36B) | [`0x712f…038e`](https://robinhoodchain.blockscout.com/address/0x712f8F575e9ba55E3aD001510E298dCb46Af038e) |
| AItoERC1155Listing | [`0xfd26…b339`](https://etherscan.io/address/0xfd26b918f30b829e8E6D37218670F49ca201b339) | [`0x02e8…8209`](https://polygonscan.com/address/0x02e8FdbBeE180C9b0edf251714D62A07A60F8209) | [`0xA5d4…2c32`](https://basescan.org/address/0xA5d48dc3DfF2a5d8C6686ADb8Ae8f00E3EFF2c32) | [`0x9B92…368D`](https://robinhoodchain.blockscout.com/address/0x9B92c2cf49DE624e588d9A8047A058253b80368D) |
| AItoERC1155Bidding | [`0x35B9…386e`](https://etherscan.io/address/0x35B98E893a85Cbfb9E9C104B8Ca2c72001B6386e) | [`0xa472…A2c5`](https://polygonscan.com/address/0xa4723d11C6112f7E7c7629cC1d75ceBF8a34A2c5) | [`0x9b8b…004F`](https://basescan.org/address/0x9b8b3749Efd5FB6831AcC96F1FFA0D6eC9A9004F) | [`0xE9BC…746a`](https://robinhoodchain.blockscout.com/address/0xE9BCAFaCAE9816D5851815B5584c479C88bA746a) |
| AItoERC1155ContractFactory | [`0x01e1…0f17`](https://etherscan.io/address/0x01e1f3cf8a30b6e1cf0d3d37a07c355d9a990f17) | [`0x58Ea…06C9`](https://polygonscan.com/address/0x58Ea8089048F9E929c2eB5380C1374F27A6306C9) | [`0x90E1…5Ebf`](https://basescan.org/address/0x90E1541F121c50628f37A5B878ED545C89325Ebf) | [`0x02A8…722b`](https://robinhoodchain.blockscout.com/address/0x02A878a9f36b05fa6717dca37EC40d3A2199722b) |
| AItoERC1155DropContractFactory | [`0xb83d…7f48`](https://etherscan.io/address/0xb83dc2d8f991ac4bff9b44f7cf8163e543127f48) | [`0x3D0d…Bf90`](https://polygonscan.com/address/0x3D0d091b9ca2821C23A20bfB3F7A3780C35bBf90) | [`0x33a5…ebdb`](https://basescan.org/address/0x33a5a87d9B8ef778B71724b37d2a22E397C7ebdb) | [`0x63Dd…f3A6`](https://robinhoodchain.blockscout.com/address/0x63Dd880c503187329d2F534a6344aEd113fff3A6) |

## Repository structure

contracts/

- common/
  - Errors.sol — Centralized custom errors used by all contracts
- AIC/
  - AICreditsSale.sol — UUPS upgradeable credits sale contract for native-token payments
- ERC721/
  - AItoERC721Token.sol — UUPS upgradeable ERC721A with per-token URI overrides and batch URI ranges
  - AItoERC721UserCollection.sol — Non-upgradeable ERC721A collection (owner mints only)
  - AItoERC721DropCollection.sol — Non-upgradeable ERC721A with timed drops and on-chain suffix uniqueness (BitMaps)
  - AItoERC721Listing.sol — UUPS upgradeable EIP-712 off-chain listing executor (buyer takes)
  - AItoERC721Bidding.sol — UUPS upgradeable EIP-712 off-chain bidding executor (seller and bidder orders)
  - AItoERC721ContractFactory.sol — Factory to deploy user ERC721 collections
  - AItoERC721DropContractFactory.sol — Factory to deploy ERC721 drop collections
- ERC1155/
  - AItoERC1155Token.sol — UUPS upgradeable ERC1155 with per-token URI overrides and batch URI ranges
  - AItoERC1155UserCollection.sol — Non-upgradeable ERC1155 collection (owner mints only)
  - AItoERC1155DropCollection.sol — Non-upgradeable ERC1155 with timed drops and per-suffix supply accounting
  - AItoERC1155Listing.sol — UUPS upgradeable EIP-712 off-chain listing executor (partial fills supported)
  - AItoERC1155Bidding.sol — UUPS upgradeable EIP-712 off-chain bidding executor with quantity
  - AItoERC1155ContractFactory.sol — Factory to deploy user ERC1155 collections
  - AItoERC1155DropContractFactory.sol — Factory to deploy ERC1155 drop collections

## Standards and libraries

- ERC-721 (ERC721A) and ERC-1155 (OpenZeppelin): token standards for single and multi-token collections
- ERC-2981: royalty standard, used by tokens and collections; capped to 10% during marketplace executions
- EIP-712: typed data signatures for all marketplace orders (listings and bids)
- EIP-1167: minimal proxy cloning standard used by the collection factory contracts
- ERC-1271: contract wallet signature validation supported in all signature paths
- UUPS (OpenZeppelin): upgradeability for marketplace executors, tokens, and the credits sale contract
- Ownable, Pausable, ReentrancyGuard (OpenZeppelin): access control, circuit breakers, and reentrancy protection

Solidity version is pinned at 0.8.34. License is MIT.

## System architecture at a glance

- Credits: AICreditsSale (upgradeable) sells platform credits for the chain's native token with optional tiered pricing
- Tokens: Upgradeable “core” ERC721/1155 tokens for platform needs; non-upgradeable user collections and drop collections for creators
- Marketplace executors: Upgradeable contracts that verify EIP-712 listings/bids and perform transfers and fund splits on-chain
- Factories: Minimal Ownable+Pausable EIP-1167 clone factories to deploy user/drop collections with collection-wide royalty
- Common errors: All reverts use Errors.sol custom errors for consistent, gas-efficient error handling

High-level data flow (marketplace):

[ Off-chain signatures ] → [ On-chain executor validates and executes ] →

- Token transfer (safeTransferFrom)
- Payouts: marketplace fee + creator royalty (capped, safe-call) + seller proceeds
- Replay protection via usedOrderHashes, order nonces, seller-side listing nonceVersion, and bidder-side bidding nonceVersion

### Visual system map

```mermaid
flowchart TD
    classDef actor fill:#f5efe4,stroke:#45392c,color:#241d17,stroke-width:1.5px
    classDef protocol fill:#e7f0ec,stroke:#295043,color:#17342b,stroke-width:1.5px
    classDef asset fill:#f7efe6,stroke:#8c5b2a,color:#4a2d10,stroke-width:1.5px
    classDef market fill:#e7eef8,stroke:#2c4f79,color:#1b3450,stroke-width:1.5px
    classDef payout fill:#f4e8ee,stroke:#8a4062,color:#471c30,stroke-width:1.5px

    User[Creator / Trader / Buyer]:::actor

    %% ── Layer 1: Credits ──
    User -->|buy credits| Credits[AICreditsSale]:::payout

    %% ── Layer 2: Direct minting ──
    User -->|mint| ERC721Token[AItoERC721Token]:::protocol
    User -->|mint| ERC1155Token[AItoERC1155Token]:::protocol

    %% ── Layer 3: Factories → Collections ──
    User -->|deploy collection| Factories

    subgraph Factories[Collection factories]
        direction LR
        F721[ERC721 Factory]:::protocol
        F721Drop[ERC721 Drop Factory]:::protocol
        F1155[ERC1155 Factory]:::protocol
        F1155Drop[ERC1155 Drop Factory]:::protocol
    end

    Factories --> Collections

    subgraph Collections[Creator-owned collections]
        direction LR
        C721[UserCollection 721]:::asset
        C721Drop[DropCollection 721]:::asset
        C1155[UserCollection 1155]:::asset
        C1155Drop[DropCollection 1155]:::asset
    end

    %% ── Layer 4: All mintable assets feed into settlement ──
    ERC721Token --> Assets
    ERC1155Token --> Assets
    Collections --> Assets

    subgraph Assets[Tradeable assets]
        direction LR
        A721[ERC721 assets]:::asset
        A1155[ERC1155 assets]:::asset
    end

    %% ── Layer 5: Marketplace ──
    User -->|sign orders| Orders[Off-chain EIP-712 orders]:::market
    Orders --> Executors

    subgraph Executors[Marketplace executors]
        direction LR
        L721[ERC721 Listing]:::market
        B721[ERC721 Bidding]:::market
        L1155[ERC1155 Listing]:::market
        B1155[ERC1155 Bidding]:::market
    end

    %% ── Layer 6: Settlement ──
    Executors -->|transfer assets| Assets
    Executors -->|split value| Payouts

    subgraph Payouts[Payout distribution]
        direction LR
        Fee[Market fee]:::payout
        Royalty[Creator royalty]:::payout
        Seller[Seller proceeds]:::payout
    end
```

Note: the system map focuses on the AItoNFT-native contract families and settlement paths. The signed-orders and payout boxes are logical process elements, not separate protocol contracts.

### Contract family matrix

| Family                       | Upgradeable | Created by              | Main role                                                         | Typical user interaction                                    |
| ---------------------------- | ----------- | ----------------------- | ----------------------------------------------------------------- | ----------------------------------------------------------- |
| Credits sale                 | Yes         | Protocol deployment     | Sells off-chain platform credits for native token                 | Buyer sends chain native token and receives off-chain credits |
| Core ERC721 / ERC1155 tokens | Yes         | Protocol deployment     | Protocol-level mint contracts                                     | User mints directly into the core contracts                 |
| User collections             | No          | Factory-deployed clones | Creator-owned collections with owner-only minting                 | Creator deploys a collection and mints own inventory        |
| Drop collections             | No          | Factory-deployed clones | Creator-owned primary-sale contracts with drop windows and limits | Creator launches timed sales; buyers mint from active drops |
| Listing executors            | Yes         | Protocol deployment     | Settle seller-signed listings on-chain                            | Buyer submits payment and signed listing data               |
| Bidding executors            | Yes         | Protocol deployment     | Settle matched seller and bidder orders on-chain                  | Bidder executes against a seller-signed acceptance          |

### Understanding the system in one sentence per layer

- `AICreditsSale` handles credit purchases, not NFT settlement.
- Token and collection contracts define ownership, minting, metadata, and royalties.
- Factory contracts create new creator-owned collection instances.
- Marketplace executors do not mint assets; they validate signed orders and settle trades.

## Contracts overview

### AIC Credits

- AICreditsSale (in contracts/AIC/AICreditsSale.sol)
  - UUPS upgradeable, Ownable, Pausable, ReentrancyGuard
  - Buy credits by sending the chain's native token; configurable base price and optional tiered prices
  - Purchase payments are forwarded to the contract owner during the buy flow; excess native-token payment is refunded
  - Administrative role updates are restricted through contract access control

### ERC721 stack

- AItoERC721Token (upgradeable)

  - ERC721AUpgradeable, ERC2981Upgradeable, UUPS, Ownable, Pausable, ReentrancyGuard
  - Mint single tokens with per-token URI override; batch mint using baseURI + derived numeric suffixes
  - Optional per-token royalty set on mint (cap enforced at execution time)
  - tokenId starts at 1; maxMintPerBatch default 100

- AItoERC721UserCollection (non-upgradeable)

  - ERC721A, ERC2981, Ownable, ReentrancyGuard
  - Owner-only single/batch mints; collection-wide royalty

- AItoERC721DropCollection (non-upgradeable, drops)

  - ERC721A, ERC2981, Ownable, ReentrancyGuard
  - Timed drops with start/end windows, price, per-user caps, max supply
  - On-chain uniqueness per drop via BitMaps; packed (dropId,suffix) per token for O(1) URI resolution
  - Owner-only single/batch mints and drop configuration

- AItoERC721Listing (upgradeable executor)

  - Exactly one listing signs EIP-712 Order directly; two or more listings sign an OrderBatch summary plus a Merkle root over Order leaves
  - Buyer submits orders, direct signatures or proof references, BatchProof entries, and native-token payment; executor verifies direct signatures or Merkle membership plus batch signatures
  - Royalties via ERC-2981 capped at 10%; market fee capped at 3%
  - usedOrderHashes prevents replay; approvals and token ownership are validated
  - Supports per-order cancellation and seller-side bulk invalidation via nonceVersion

- AItoERC721Bidding (upgradeable executor)

  - Two-order system: SellerOrder and BidderOrder signed independently
  - Orders cross-validated; caller must be the designated bidder in both
  - SellerOrder binds the expected bidder order hash
  - Transfers and payouts as in listings; replay protection for both orders
  - BidderOrder supports bidder-side bulk invalidation via nonceVersion

- Factories
  - AItoERC721ContractFactory: Deploys AItoERC721UserCollection
  - AItoERC721DropContractFactory: Deploys AItoERC721DropCollection
  - Both are Ownable and Pausable

### ERC1155 stack

- AItoERC1155Token (upgradeable)

  - ERC1155Upgradeable, ERC2981Upgradeable, UUPS, Ownable, Pausable, ReentrancyGuard
  - Mint single token ids with per-token URI overrides; batch mint using baseURI + derived numeric suffixes
  - Optional per-token royalty set on mint; maxMintPerBatch default 100

- AItoERC1155UserCollection (non-upgradeable)

  - ERC1155, ERC2981, Ownable, ReentrancyGuard
  - Owner-only single/batch mints; collection-wide royalty

- AItoERC1155DropCollection (non-upgradeable, drops)

  - ERC1155, ERC2981, Ownable, ReentrancyGuard
  - Timed drops with start/end windows, price, per-user caps, max unique items, supply-per-token caps
  - Maps drop suffixes to (possibly new) token ids; packs (dropId,suffix) for O(1) URI resolution

- AItoERC1155Listing (upgradeable executor)

  - Exactly one listing signs EIP-712 Order directly; two or more listings sign an OrderBatch summary plus a Merkle root over Order leaves; supports partial fills
  - Buyer submits orders, direct signatures or proof references, BatchProof entries, desiredQuantities[], and native-token payment
  - desiredQuantities[] specifies per-order fill
  - Per-order remainingQuantities tracked; usedOrderHashes marks fully filled/canceled
  - Approvals and token balances are validated
  - Supports per-order cancellation and seller-side bulk invalidation via nonceVersion

- AItoERC1155Bidding (upgradeable executor)

  - Two-order system with quantity; caller must be bidder in both
  - SellerOrder binds the expected bidder order hash
  - Transfers and payouts as in 721; replay protection for both orders
  - BidderOrder supports bidder-side bulk invalidation via nonceVersion

- Factories
  - AItoERC1155ContractFactory: Deploys AItoERC1155UserCollection
  - AItoERC1155DropContractFactory: Deploys AItoERC1155DropCollection
  - Ownable and Pausable

### Common

- Errors.sol
  - Centralized custom errors for gas-efficient, consistent revert reasons across all contracts
  - Includes marketplace, minting, drop, and validation errors (e.g., MarketFeeTooHigh, InvalidURI, OrderAlreadyUsed)

## Marketplace flows (EIP-712)

### Visual execution flows

#### Listing flow

```mermaid
sequenceDiagram
    participant Seller
    participant Buyer
    participant Executor as Listing Executor
    participant Token as ERC721 / ERC1155 Token
    participant Royalty as Royalty Recipient
    participant Market as Fee Recipient

    Seller->>Seller: Sign Order directly for one listing, or OrderBatch summary + Merkle root for 2+ listings
    Buyer->>Executor: Submit orders + direct signatures/proof refs + batch proofs + payment
    loop For each submitted order
        Executor->>Executor: Verify expiry, nonceVersion, replay state, and direct or batch authorization
        Executor->>Executor: Verify batch authorization when used
        Executor->>Token: Verify ownership or balance and approval
        alt Order is executable
            Executor->>Token: Transfer asset to buyer
            Note right of Executor: For ERC1155 listings, remaining quantity is reduced until the order is fully consumed
            Executor->>Market: Pay marketplace fee
            Executor->>Royalty: Apply royalty settlement when applicable
            Executor->>Seller: Pay remaining proceeds
            opt Excess payment was sent
                Executor-->>Buyer: Refund excess
            end
        else Order is invalid, stale, expired, or unapproved
            Note right of Executor: Order is skipped in batch execution
        end
    end
    alt Successful fills are below minimum required
        Executor-->>Buyer: Revert whole transaction
    end
```

#### Bidding flow

```mermaid
sequenceDiagram
    participant Seller
    participant Bidder
    participant Executor as Bidding Executor
    participant Token as ERC721 / ERC1155 Token
    participant Royalty as Royalty Recipient
    participant Market as Fee Recipient

    Seller->>Seller: Sign seller order off-chain
    Bidder->>Bidder: Sign bidder order off-chain
    Bidder->>Executor: Submit both signed orders + payment
    Executor->>Executor: Cross-check both orders and bidder-order binding
    Executor->>Executor: Verify signatures, expiry, bidder nonceVersion, replay state
    Executor->>Token: Verify seller ownership or balance and approval
    alt Orders are consistent and executable
        Executor->>Token: Transfer asset to bidder
        Executor->>Market: Pay marketplace fee
        Executor->>Royalty: Apply royalty settlement when applicable
        Executor->>Seller: Pay remaining proceeds
        opt Excess payment was sent
            Executor-->>Bidder: Refund excess
        end
    else Orders mismatch or validation fails
        Executor-->>Bidder: Revert execution
    end
```

Domain

- name: "AItoNFT.io"
- version: "1"
- chainId and verifyingContract are injected by EIP712Upgradeable internally

Listing typed data

```solidity
// ERC721
Order(address tokenAddress,uint256 tokenId,address seller,uint256 price,uint256 expiresAt,bytes32 nonce,uint256 nonceVersion)

// ERC1155
Order(address tokenAddress,uint256 tokenId,address seller,uint256 price,uint256 quantity,uint256 expiresAt,bytes32 nonce,uint256 nonceVersion)

// Shared by ERC721 and ERC1155 listing executors
OrderBatch(
    address seller,
    uint256 orderCount,
    uint256 totalValueWei,
    uint256 minPriceWei,
    uint256 latestExpiresAt,
    bytes32 root,
    bytes32 salt
)
```

For exactly one listing, the seller signs Order directly so wallet UIs can show the exact token, price, nonce version, and expiration. For two or more listings, the seller signs the OrderBatch summary; on-chain batch proofs require `orderCount >= 2` and a non-empty Merkle path, so a one-leaf OrderBatch is not executable. Each Order hash is a Merkle leaf under `root`.

`orderCount`, `totalValueWei`, `minPriceWei`, and `latestExpiresAt` are wallet-readable signed summary fields. Batch listings use a signed summary and Merkle proofs; settlement verifies submitted proof data against the signed summary.

ERC721 Listing

- Order fields: tokenAddress, tokenId, seller, price, expiresAt, nonce, nonceVersion
- OrderBatch fields signed by the seller for multi-listing batches: seller, orderCount, totalValueWei, minPriceWei, latestExpiresAt, root, salt
- Buyer submits orders[], signatures[], refs[], proofs[], minSuccess, and native-token payment
- Each ProofRef points to one BatchProof and provides the Merkle path from the Order hash to the signed root
- Executor verifies: direct Order signature or summary constraints plus Merkle membership plus batch signature (EOA ECDSA or ERC-1271), expiry, nonceVersion, replay state, approvals, and seller ownership
- Transfers NFT; pays market fee (<= 3%), royalty (<= 10% cap), and seller
- Refunds excess native token; marks order hash as used
- Seller can invalidate all older listing orders through seller-side nonceVersion invalidation

ERC1155 Listing (partial fills)

- Order fields: tokenAddress, tokenId, seller, price, quantity, expiresAt, nonce, nonceVersion
- OrderBatch fields signed by the seller for multi-listing batches: seller, orderCount, totalValueWei, minPriceWei, latestExpiresAt, root, salt
- Buyer submits orders[], signatures[], refs[], proofs[], desiredQuantities[], minSuccess, and native-token payment
- Each ProofRef points to one BatchProof and provides the Merkle path from the Order hash to the signed root
- Executor verifies: direct Order signature or summary constraints plus Merkle membership plus batch signature (EOA ECDSA or ERC-1271), expiry, nonceVersion, replay state, approvals, balances, desired quantity, and remaining quantity
- Tracks remainingQuantities per order; marks order used when remaining becomes zero
- Seller can invalidate all older listing orders through seller-side nonceVersion invalidation

ERC721/1155 Bidding

- Two orders: SellerOrder and BidderOrder; hashes must match; caller must be bidder in both
- SellerOrder binds the expected bidderOrderHash
- ERC721 SellerOrder fields: tokenAddress, tokenId, seller, bidder, price, expiresAt, nonce, bidderOrderHash
- ERC721 BidderOrder fields: tokenAddress, tokenId, seller, bidder, price, expiresAt, nonce, nonceVersion
- ERC1155 SellerOrder fields: tokenAddress, tokenId, seller, bidder, price, quantity, expiresAt, nonce, bidderOrderHash
- ERC1155 BidderOrder fields: tokenAddress, tokenId, seller, bidder, price, quantity, expiresAt, nonce, nonceVersion
- Cross-validate tokenAddress, tokenId, seller, price (and quantity for 1155)
- Verify signatures (EOA/1271) and expiry; check approvals/ownership/balances
- Execute transfer and payouts; mark both hashes used; refund excess native token
- Bidder can invalidate all older bidder orders through bidder-side nonceVersion invalidation

Royalty handling

- Queries ERC-2981; caps royalty at 10% of sale price
- If a royalty transfer fails, that amount is added to seller proceeds and settlement continues.
- For user/drop collections, ERC-2981 royalty receiver is updated explicitly through owner-only `updateCollectionRoyalty`. Ownership transfer does not automatically move the royalty receiver; the new owner should call `updateCollectionRoyalty` after taking ownership if royalties should point to them.

## Metadata model (storage-minimizing)

- Single mints store a per-token URI override
- Batch mints record a single BatchRange {startId, endId, baseURI}; per-token suffix is derived as (tokenId - startId) + 1 at read time
- Drop collections pack (dropId, suffix) per token id for O(1) resolution without scanning

Benefits: minimal storage writes on batch mint; quick tokenURI resolution; clean semantics for overriding vs batch/drops.

## Security model and invariants

- Access control: Ownable throughout; administrative functions are restricted by contract access control
- Pausability: Marketplace executors, tokens, and credits sale can be paused by owner for emergency stops
- Reentrancy: All state-changing external flows are nonReentrant; effects-before-interactions ordering followed
- Signature safety: EIP-712 typed data; ERC-1271 support for contract wallets; usedOrderHashes, order nonces, seller-side listing nonceVersion, and bidder-side bidding nonceVersion block replay/cancellation reuse
- Interface probing: Executors validate token behavior through concrete ownerOf/balanceOf calls with try/catch instead of relying on interface declarations
- Royalty cap: Enforced at 10% of sale price across executors regardless of token-side configuration
- Market fee cap: Enforced at 3% (300 bps); configurable through access-controlled administration
- Time checks: Expirations and drop windows use block.timestamp

## Parameters and limits (defaults)

- Marketplace fee: 200 bps (2%) default; max 300 bps (3%)
- Royalty cap: max 10% of sale price
- Max batch size (executors): 10 orders per transaction
- Max mint per batch (tokens/collections): 100
- Drops: start-time, max-window, supply, and per-user limits are enforced

## Events by contract

| Contract                         | Custom events                                                                                               |
| -------------------------------- | ----------------------------------------------------------------------------------------------------------- |
| `AICreditsSale`                  | `CreditsPurchased`                                                                                          |
| `AItoERC721Token`                | `TokenMinted`, `MultipleTokenMinted`                                                                        |
| `AItoERC1155Token`               | `TokenMinted`, `BatchTokenMinted`                                                                           |
| `AItoERC721UserCollection`       | `RoyaltyUpdated`                                                                                            |
| `AItoERC1155UserCollection`      | `RoyaltyUpdated`                                                                                            |
| `AItoERC721DropCollection`       | `UserTokenMinted`, `MultipleTokenMinted`, `DropCreated`, `DropPurchase`, `DropCancelled`, `RoyaltyUpdated`  |
| `AItoERC1155DropCollection`      | `UserTokenMinted`, `UserBatchTokenMinted`, `DropCreated`, `DropPurchase`, `DropCancelled`, `RoyaltyUpdated` |
| `AItoERC721Listing`              | `OrderMatched`, `OrderCanceled`, `NonceVersionIncremented`                                                  |
| `AItoERC1155Listing`             | `OrderMatched`, `OrderCanceled`, `NonceVersionIncremented`                                                  |
| `AItoERC721Bidding`              | `OrderMatched`, `OrderCanceled`, `NonceVersionIncremented`                                                  |
| `AItoERC1155Bidding`             | `OrderMatched`, `OrderCanceled`, `NonceVersionIncremented`                                                  |
| `AItoERC721ContractFactory`      | `ContractCreated`                                                                                           |
| `AItoERC1155ContractFactory`     | `ContractCreated`                                                                                           |
| `AItoERC721DropContractFactory`  | `DropContractCreated`                                                                                       |
| `AItoERC1155DropContractFactory` | `DropContractCreated`                                                                                       |

## Interfaces and supportsInterface

- Tokens and collections compose supportsInterface from their base standards (ERC721A/1155) and ERC2981
- Executors validate token behavior through concrete token methods with try/catch (ownerOf, balanceOf) instead of relying on interface declarations

## License

All contracts are released under the MIT license.

## Security contact

security@aitonft.io
