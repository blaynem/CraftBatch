# CraftBatch changelog

How versions work is in the [main changelog](../CHANGELOG.md). Newest first.

## 0.5.0 - 2026-12-24

### Added

- Graphs: which items are worth your time (sold a day, profit each and cancels per sale), a comparison of all items, and one item day by day. Also `/cb graphs`
- Lost deposits are kept per auction, so the 7 and 30 day graphs can subtract them once that many days are recorded
- The open tab at the top of the window is marked

## 0.4.0 - 2026-12-24

### Added

- "Customer's mats" button on traded sales, for crafts where they gave you the mats and tipped you. The mats no longer count as your cost. Works on old sales, and can be undone
- "Show older sales" at the bottom of Sales, which used to stop at the newest 200
- "Was this a tip?" at the top of Sales, for trades paid under a quarter of what the mats cost. Nothing changes until you pick an answer
- Remembers how each auction ended (sold, cancelled or expired), with its price and times, for 90 days. Hover an item's icon in AH Costs to see how long it's listed per sale, reposts included. Only counts auctions that end from now on
- Sales remember when the AH sent the money, not just when you collected it, and when the item was crafted

### Changed

- The count under the profession window shows crafted and planned ("1/3"), and updates as you craft

### Fixed

- A sale collected more than 3 days after the auction ended no longer stays counted as expired
- Items you take down to 0 in Stock disappear right away instead of after a reload

## 0.3.0 - 2026-12-22

Covers everything since 0.2.0. The changes landed between 2026-12-16 and 2026-12-19, while the addon still said 0.2.0.

### Added

- Your cost and profit on the sell tab while you set a price (Auctionator's and the default one)
- The plan counts what your alts have, plus items on their way in the mail
- `/cb forget <name>` to stop counting a character
- `-` / `+` buttons in Stock to fix a count by hand (shift-click for 5)
- The window updates when Auctionator gets new prices

### Changed

- The shopping list only shows what's left to buy or craft. Mats you have enough of are folded away
- Mats with no tracked purchase are costed at the AH price instead of TSM's average buy price
- Any trade takes the crafted items out of your stock. Only one kind of item for only gold is logged as a sale
- Item tooltips in the window show over the icon only

### Removed

- TradeSkillMaster support. Prices come from Auctionator only

## 0.2.0 - 2026-12-15

### Added

- AH deposit tracking: paid, returned, and lost
- Vendor purchases of mats are tracked
- Costs missing a mat price are marked with `?` instead of counting that mat as free
- `/cb reset` to delete all recorded data

### Changed

- Single-item AH purchases are only tracked if a recipe you know uses them (stackable goods are always tracked)
- A trade for gold is logged as a sale right away, without the sale / tip question

### Fixed

- A sale mail that gets taken twice is only logged once

## 0.1.0 - 2026-12-15

- First version: purchase and craft cost tracking, batches, stock, sales, and the crafting plan
