# 06 — NFT Marketplace

## What is the topic?

An NFT marketplace is a place where people list their NFTs for sale and other
people buy them with ETH (like OpenSea, but a smaller version). In this
assignment, the marketplace contract itself is written from scratch, and a
minimal ERC721 (`MinimalNft`) is also included in `src/` for testing. No
external library is used.

## How does the contract work?

Contracts: `src/NftMarketplace.sol` and `src/MinimalNft.sol`

**Listing flow:**

1. The seller first **approves** the marketplace on the NFT contract
   (`nft.approve(marketplace, tokenId)` or `setApprovalForAll`). Without
   approval, listing is not possible — it reverts with
   `NftMarketplace__NotApprovedForMarketplace`.
2. **`listItem(nftAddress, tokenId, price)`** — it checks that the price is
   greater than 0, the caller is the actual owner, and the item is not already
   listed. The NFT stays in the seller's wallet (there is no escrow); only the
   listing record is saved and the `ItemListed` event is emitted.
3. With **`updateListing(...)`**, the seller can change the price, and with
   **`cancelListing(...)`**, the seller can end the listing. Only the seller
   can do either of these; otherwise, it reverts with
   `NftMarketplace__NotSeller`.

**Buying flow — `buyItem(nftAddress, tokenId)` payable:**

- If `msg.value` is less than the price, it reverts with
  `NftMarketplace__PriceNotMet`.
- **Checks-Effects-Interactions:** first, the listing is deleted and the money
  is added to `s_proceeds` (effects); then, the NFT is sent to the buyer using
  `transferFrom`, and any extra money sent (excess) is returned to the buyer
  (interactions).
- **Marketplace fee:** the fee is expressed in basis points (100 bps = 1%; at
  deployment, 250 bps = 2.5%). For example, on a 1 ETH sale, 0.025 ETH goes to
  the marketplace owner and 0.975 ETH goes to the seller. The owner can change
  the fee using `setFeeBps`, but only up to a maximum of 10% (1000 bps).

**Withdraw — `withdrawProceeds()`:**

The money is not sent to the seller immediately; this is the **pull-payment
pattern**. The seller withdraws their earnings whenever they want. The balance
is set to zero first, and then the ETH is sent — this prevents a reentrancy
attack from working. On top of that, a `nonReentrant` lock is also applied to
both `buyItem` and `withdrawProceeds`.

**Events:** `ItemListed`, `ItemBought`, `ItemCancelled`, `ListingUpdated`,
`ProceedsWithdrawn`, `FeeUpdated` — the frontend uses these events to display
listings.

## Files

- `src/NftMarketplace.sol` — marketplace contract
- `src/MinimalNft.sol` — a small ERC721 for testing
- `test/NftMarketplaceTest.t.sol` — Foundry tests (including a reentrancy
  attacker test)
- `script/DeployNftMarketplace.s.sol` — deploy script
- `foundry.toml` — Foundry config (solc 0.8.24)

## How to run the Forge tests?

```bash
cd 06-nft-marketplace
export PATH="$HOME/.foundry/bin:$PATH"
forge test          # all tests
forge test -vv      # with more detail
forge build         # compile only
```

Deploy script (simulation; for an actual deployment, `--broadcast` and a key
are required):

```bash
forge script script/DeployNftMarketplace.s.sol
```

## Viva / testing questions and answers

**Question 1: Why is approval required before listing?**
Answer: The NFT stays in the seller's wallet. At the time of purchase, the
marketplace has to call `transferFrom` on behalf of the seller, and in ERC721
this is only possible if the owner has approved the marketplace. Without
approval, the listing would be useless, so it is checked at listing time.

**Question 2: Why is the money not sent to the seller immediately? Why must
the seller withdraw it?**
Answer: This is the pull-payment pattern. If ETH were sent to the seller
inside the buy function and the seller were a malicious contract, it could
revert on receive and block the sale, or attempt reentrancy. Accumulating the
proceeds and letting the seller withdraw them is safer.

**Question 3: What are basis points (bps)? What percentage is 250 bps?**
Answer: 1 bps = 0.01%, so 100 bps = 1% and 250 bps = 2.5%. Solidity does not
have decimal numbers, so percentages are stored in bps:
`fee = price * feeBps / 10000`.

**Question 4: How is a reentrancy attack prevented here?**
Answer: In two ways. First, checks-effects-interactions: the state is updated
first (the listing is deleted and the proceeds are set to zero), and the
external call happens afterwards. Second, the `nonReentrant` lock blocks
re-entry while the function is running. In the test, an attacker contract tries
to withdraw again during withdrawal and receives payment only once.

**Question 5: What happens if the seller transfers the NFT to someone else
after listing it?**
Answer: The listing record will remain, but `transferFrom` will fail at the
time of purchase (because the seller is no longer the owner and the approval is
gone), so the whole buy transaction will revert and the buyer's money will stay
safe. Real marketplaces listen to events and remove such listings from the
frontend.

**Question 6 (bonus): What if the buyer sends more ETH than the price?**
Answer: The excess is refunded. Only the price is deducted, and the fee is
charged on that amount.
