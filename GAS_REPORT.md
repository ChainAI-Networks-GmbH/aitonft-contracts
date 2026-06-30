# Gas Report

Snapshot date: 2026-05-07
Network: Hardhat
Tooling: Node + viem (explicit send with fixed gas caps)

This report summarizes standardized local gas measurements across the AItoNFT smart contracts.

## Usage of ERC721A and Custom URI storage

- ERC721A batch minting stores ownership once at batch start and infers for sequential IDs, cutting SSTOREs while still emitting per‑token Transfer events.
- Custom URI ranges keep baseURI + bounds only; tokenURI derives base + id suffix off-chain style, minimizing storage.

## Results

### AIC Credits — AICreditsSale (upgradeable)

| step                            |       gas |
| ------------------------------- | --------: |
| deploy (implementation)         | 1,360,610 |
| initialize(0.001 native token, security) |   136,779 |
| setPricePerCredit(0.002 native token)    |    28,618 |
| setPriceTiers([100,1000,3000])  |   182,672 |
| buyCredits(150) with tiers      |    47,938 |
| clearPriceTiers()               |    46,915 |
| buyCredits(3)                   |    40,946 |
| buyCredits(1)                   |    40,946 |
| setOwnerOrSecurity(setSecurity) |    29,284 |
| setOwnerOrSecurity(setOwner)    |    31,092 |
| pause()                         |    46,827 |
| unpause()                       |    24,668 |

### ERC721Factory (non-upgradeable)

| step                                 |       gas |
| ------------------------------------ | --------: |
| deployUserCollectionImplementation   | 3,313,601 |
| deployFactory                        |   683,689 |
| createToken                          |   257,715 |
| setOwnerOrSecurity(setSecurity)      |    29,374 |
| setOwnerOrSecurity(setOwner)         |    31,197 |
| pause()                              |    27,651 |
| unpause()                            |    27,437 |

### ERC1155Factory (non-upgradeable)

| step                                 |       gas |
| ------------------------------------ | --------: |
| deployUserCollectionImplementation   | 2,936,993 |
| deployFactory                        |   683,689 |
| createToken(UserColl)                |   215,414 |
| setOwnerOrSecurity(setSecurity)      |    29,146 |
| setOwnerOrSecurity(setOwner)         |    30,969 |
| pause()                              |    27,651 |
| unpause()                            |    27,437 |
| createToken(UserColl2)               |   215,438 |

### ERC721DropFactory (non-upgradeable)

| step                                 |       gas |
| ------------------------------------ | --------: |
| deployDropImplementation             | 4,164,645 |
| deployDropFactory                    |   683,701 |
| createToken                          |   257,747 |
| setOwnerOrSecurity(setSecurity)      |    29,374 |
| setOwnerOrSecurity(setOwner)         |    31,197 |
| pause()                              |    27,651 |
| unpause()                            |    27,437 |

### ERC1155DropFactory (non-upgradeable)

| step                                 |       gas |
| ------------------------------------ | --------: |
| deployDropImplementation             | 3,822,721 |
| deployDropFactory                    |   683,713 |
| createToken(DropColl)                |   215,458 |
| setOwnerOrSecurity(setSecurity)      |    29,146 |
| setOwnerOrSecurity(setOwner)         |    30,969 |
| pause()                              |    27,651 |
| unpause()                            |    27,437 |
| createToken(DropColl2)               |   215,482 |

### ERC721Token (upgradeable)

Core functions

| step                            |       gas |
| ------------------------------- | --------: |
| deployImplementation            | 3,960,345 |
| deployProxy+init                |   319,587 |
| mintToken(royalty500)           |   199,696 |
| updateMaxMintTokens(20)         |    33,935 |
| setOwnerOrSecurity(setSecurity) |    34,370 |
| setOwnerOrSecurity(setOwner)    |    36,171 |
| pause()                         |    51,773 |
| unpause()                       |    29,570 |

mintMultipleTokens matrix (royalties = 0)

| count |     gas |
| ----: | ------: |
|     2 | 214,693 |
|     3 | 201,346 |
|     4 | 205,098 |
|     5 | 208,851 |
|    10 | 227,616 |
|    25 | 283,910 |
|    50 | 377,806 |
|   100 | 565,719 |

### ERC1155Token (upgradeable)

Core functions

| step                            |       gas |
| ------------------------------- | --------: |
| deployImplementation            | 3,480,923 |
| deployProxy+init                |   276,585 |
| mintToken(royalty500,amount1)   |   196,128 |
| updateMaxMintTokens(20)         |    33,847 |
| setOwnerOrSecurity(setSecurity) |    34,262 |
| setOwnerOrSecurity(setOwner)    |    36,096 |
| pause()                         |    51,729 |
| unpause()                       |    29,570 |

mintMultipleTokens matrix (royalties = 0, amount = 1)

| count |       gas |
| ----: | --------: |
|     2 |   235,994 |
|     3 |   244,454 |
|     4 |   270,015 |
|     5 |   295,576 |
|    10 |   423,381 |
|    25 |   806,823 |
|    50 | 1,445,981 |
|   100 | 2,724,627 |

### ERC721UserCollection (non-upgradeable, clone-deployed via factory)

Core functions

| step                         |       gas |
| ---------------------------- | --------: |
| deployImplementation         | 3,313,601 |
| deployClone+init             |   299,198 |
| updateCollectionRoyalty(600) |    35,364 |
| mintToken                    |   173,417 |

mintMultipleTokens matrix

| count |     gas |
| ----: | ------: |
|     2 | 205,038 |
|     3 | 190,458 |
|     4 | 192,978 |
|     5 | 195,499 |
|    10 | 208,100 |
|    25 | 245,907 |
|    50 | 308,928 |
|   100 | 435,008 |

### ERC1155UserCollection (non-upgradeable, clone-deployed via factory, amount = 1)

Core functions

| step                         |       gas |
| ---------------------------- | --------: |
| deployImplementation         | 2,936,993 |
| deployClone+init             |   256,861 |
| updateCollectionRoyalty(600) |    35,364 |
| mintToken(qty1)              |   169,676 |

mintMultipleTokens matrix (amount = 1)

| count |       gas |
| ----: | --------: |
|     2 |   225,339 |
|     3 |   232,347 |
|     4 |   256,456 |
|     5 |   280,564 |
|    10 |   401,109 |
|    25 |   762,742 |
|    50 | 1,365,536 |
|   100 | 2,571,246 |

### ERC721DropCollection (non-upgradeable, clone-deployed via factory)

Core functions

| step                 |       gas |
| -------------------- | --------: |
| deployImplementation | 4,164,645 |
| deployClone+init     |   299,182 |
| mintToken (owner)    |   176,816 |
| initiateDrop         |   237,428 |

Owner mintMultipleTokens

| count |     gas |
| ----: | ------: |
|     2 | 210,359 |
|     3 | 196,410 |
|     4 | 199,562 |
|     5 | 202,713 |
|    10 | 218,470 |
|    25 | 265,750 |
|    50 | 344,568 |
|   100 | 502,278 |

Drop mintMultipleFromDrop (price = 0)

| count |       gas |
| ----: | --------: |
|     2 |   212,034 |
|     3 |   187,030 |
|     4 |   213,326 |
|    10 |   371,105 |
|    25 |   765,558 |
|    50 | 1,423,000 |
|   100 | 2,737,958 |

### ERC1155DropCollection (non-upgradeable, clone-deployed via factory)

Core functions

| step                         |       gas |
| ---------------------------- | --------: |
| deployImplementation         | 3,822,721 |
| deployClone+init             |   256,905 |
| updateCollectionRoyalty(600) |    32,564 |
| mintToken (owner, amount=1)  |   173,445 |
| initiateDrop                 |   282,562 |

Owner mintMultipleTokens (amount = 1)

| count |       gas |
| ----: | --------: |
|     2 |   254,463 |
|     3 |   262,329 |
|     4 |   287,295 |
|     5 |   312,261 |
|    10 |   437,093 |
|    25 |   811,607 |
|    50 | 1,435,852 |
|   100 | 2,684,557 |

Drop mintMultipleFromDrop (amount = 1, price = 0)

| count |       gas |
| ----: | --------: |
|     2 |   328,465 |
|     3 |   370,568 |
|     4 |   463,972 |
|     5 |   557,388 |
|    10 | 1,024,410 |
|    25 | 2,425,492 |
|    50 | 4,760,685 |
|   100 | 9,431,273 |

### ERC721Listing (upgradeable)

| Scenario | Orders | Gas | Gas per order |
| --- | ---: | ---: | ---: |
| shared-signature | 3 | 296,857 | 98,952 |
| shared-signature | 5 | 436,563 | 87,312 |
| shared-signature | 7 | 573,100 | 81,871 |
| shared-signature | 10 | 781,633 | 78,163 |
| unique-signature-per-order | 1 | 164,267 | 164,267 |
| unique-signature-per-order | 3 | 317,199 | 105,733 |
| unique-signature-per-order | 5 | 470,324 | 94,064 |
| unique-signature-per-order | 7 | 623,423 | 89,060 |
| unique-signature-per-order | 10 | 853,162 | 85,316 |

Core functions

| step                            |       gas |
| ------------------------------- | --------: |
| deployListingImpl               | 2,584,486 |
| deployListingProxy+init         |   300,454 |
| updateMarketFee(150)            |    28,784 |
| updateMaxBatchSize(5)           |    30,532 |
| setOwnerOrSecurity(setSecurity) |    34,192 |
| setOwnerOrSecurity(setOwner)    |    36,012 |
| cancelOrder                     |    61,201 |
| pause()                         |    51,629 |
| unpause()                       |    29,492 |

### ERC721Bidding (upgradeable)

Core functions

| step                            |       gas |
| ------------------------------- | --------: |
| deployBiddingImpl               | 2,906,368 |
| deployBiddingProxy+init         |   278,341 |
| updateMarketFee(250)            |    33,586 |
| setOwnerOrSecurity(setSecurity) |    34,413 |
| setOwnerOrSecurity(setOwner)    |    36,238 |
| matchOrders                     |   185,801 |
| cancelBidderOrder               |    62,580 |
| cancelSellerOrder               |    63,241 |
| pause()                         |    51,642 |
| unpause()                       |    29,461 |

### ERC1155Listing (upgradeable)

| Scenario | Orders | Gas | Gas per order |
| --- | ---: | ---: | ---: |
| shared-signature | 3 | 330,244 | 110,081 |
| shared-signature | 5 | 509,628 | 101,925 |
| shared-signature | 7 | 685,721 | 97,960 |
| shared-signature | 10 | 954,096 | 95,409 |
| unique-signature-per-order | 1 | 158,130 | 158,130 |
| unique-signature-per-order | 3 | 350,566 | 116,855 |
| unique-signature-per-order | 5 | 543,017 | 108,603 |
| unique-signature-per-order | 7 | 735,601 | 105,085 |
| unique-signature-per-order | 10 | 1,024,502 | 102,450 |

Core functions

| step                            |       gas |
| ------------------------------- | --------: |
| deployListingImpl               | 2,658,774 |
| deployListingProxy+init         |   300,432 |
| updateMarketFee(150)            |    33,574 |
| updateMaxBatchSize(5)           |    30,532 |
| setOwnerOrSecurity(setSecurity) |    34,170 |
| setOwnerOrSecurity(setOwner)    |    35,990 |
| cancelOrder                     |    61,543 |
| pause()                         |    51,629 |
| unpause()                       |    29,492 |

### ERC1155Bidding (upgradeable)

Core functions

| step                            |       gas |
| ------------------------------- | --------: |
| deployBiddingImpl               | 3,020,422 |
| deployBiddingProxy+init         |   278,341 |
| updateMarketFee(250)            |    33,614 |
| setOwnerOrSecurity(setSecurity) |    34,413 |
| setOwnerOrSecurity(setOwner)    |    36,238 |
| matchOrders                     |   180,547 |
| cancelBidderOrder               |    62,980 |
| cancelSellerOrder               |    63,279 |
| pause()                         |    51,648 |
| unpause()                       |    29,461 |
