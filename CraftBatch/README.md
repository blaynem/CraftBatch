# CraftBatch

A crafting helper for WoW Forever that remembers what you paid for your mats, so you know what to charge when posting on the Auction House.

Ever buy a pile of mats, craft a bunch of stuff, then go to sell it three days later with no clue what it cost you? Yeah, same. That's why this exists.

[Changelog](CHANGELOG.md) | [All addons in this repo](../README.md)

## Goals

- Remember what you paid for your mats, and carry that cost through to the finished item
- Show that cost where you need it: on the sell tab, in tooltips, and next to each sale
- Tell you what to buy for your next crafting session, and what it'll cost
- Do it all in the background, with nothing to start or fill in

What it doesn't try to do: be a perfect ledger, buy or post anything for you, or track gear you buy or flip.

**Note**: You'll want [Auctionator](https://www.curseforge.com/wow/addons/auctionator) installed too. That's where all of the current AH prices come from. Without it your purchases and sales are still tracked, but there are no AH prices, profit estimates in the window and tooltips, or shopping list costs.

## What does it do?

Tracking is always on, there's nothing to start. Just play the game.

- Tracks mats you buy from the AH and vendors, and what you paid for them
- Works out what each craft cost you, including mats you crafted yourself
- Shows your cost and profit right on the sell tab while you're pricing something you crafted (Auctionator's and the default one)
- Adds what you paid to the tooltips of your mats and crafted items, plus your profit or loss at the current AH price on the crafted ones
- Logs sales of your crafted items, and the profit on each, when you collect the AH mail or trade one for gold
- Plans your crafts and gives you a shopping list, minus what you already have
- Tracks AH deposits on everything you post, not just crafts, so you can see what those undercutting wars are really costing you

## Installation

1. Download this repo (Code -> Download ZIP) and unzip it
2. Copy the `CraftBatch` folder (the one with `CraftBatch.toc` directly inside of it) into your addons folder
    - Example: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns`
3. Install [Auctionator](https://www.curseforge.com/wow/addons/auctionator) if you don't have it
4. Restart the game, then type `/cb` to open the window

CurseForge is coming eventually!

## How to use it

1. Run an Auctionator scan so there are prices to work with
2. Open your profession, pick a recipe, and press `+` under the window to add it to your plan (shift-click for 5)
3. Type `/cb plan` to see what you need to buy
4. Buy the mats and craft away
5. Go to post your items, and your cost and profit will be sitting there on the sell tab
6. Collect your gold from the mailbox and the sale gets logged

### Batches

Everything you buy and craft goes into a batch, which is just a way to group a crafting session together. One is created for you automatically. Hit `New Batch` any time you want a fresh section, the old ones are kept.

### Plan

The shopping list counts what's in your bags, bank, and mail, and on your alts too (same realm, ruleset, and faction, and not items bound to them). If you know the recipe for a mat and it's cheaper to craft than to buy, it'll tell you that instead.

**Note**: It only knows about what it has seen. Log in to each alt and open their bank and mailbox once so they get counted.

![The craft plan, with crafted counts, mat cost, AH price and profit for each item, and the shopping list](screenshots/plan.png)

Open an item to see its mats and the best price for each:

![A planned item opened to show its materials](screenshots/plan-materials.png)

### Stock

Crafted items you haven't sold yet. If a count is ever off, use the `-` / `+` buttons to fix it (shift-click for 5).

![Crafted items on hand, with mat cost, AH price and profit](screenshots/stock.png)

Open an item to see what you paid for its mats, next to what they cost now:

![A stock item opened to show what its materials cost](screenshots/stock-materials.png)

### Sales

Every sale, what the mats cost, and the profit. Click a row to see the breakdown.

If you crafted something with the customer's mats and got a tip, open that trade and click **Customer's mats**. The mats stop counting as your cost. Click again to undo.

Trades paid far below what the mats cost show up at the top under **Was this a tip?**, so you don't miss any. Pick **Customer's mats** or **Not a tip**.

![A sale opened to show the AH cut, materials and profit](screenshots/sale-breakdown.png)

### AH Costs

Deposits paid, returned, and lost for good from cancelled or expired auctions. An auction counts as expired if you haven't collected a sale for it within 3 days of it ending. If you collect it later than that, it's corrected.

Hover an item's icon to see how its auctions ended over the last 90 days, and how long it's listed for each one sold. That counts the time on auctions you cancelled too, so reposting doesn't make an item look faster than it is.

![AH deposits paid, returned and lost, with a breakdown per item](screenshots/ah-costs.png)

### Graphs

Helps you pick what to spend your time on, over the last 7 days, 30 days, or everything.

- **Where to spend time**: every item by how many you sell a day and the profit on each. The color around the icon is how often you cancel for each sale: green is up to 2, yellow up to 3.5, red is more
- **Compare items**: a bar for each item, by profit a day, profit each, sold a day, or cancels per sale
- **One item**: its sales, price, and profit day by day. Click an item in the other two to open it here

Tips aren't included, and items with fewer than 5 sales are faded. On 7 and 30 days, lost deposits are only subtracted once that many days of them are recorded, the note at the bottom tells you.

## What do the symbols mean?

- `*` - We didn't see you buy this mat (farmed it, bought it before installing, etc), so it's costed at the AH price when you crafted
- `?` - No price was known for a mat, so the real cost is higher than what's shown
- `C` - (when you open an item in the plan) Cheaper to craft it yourself than to buy it

## Commands

`/cb` and `/craftbatch` both work.

| Command | What it does |
| --- | --- |
| `/cb` | Open / close the window |
| `/cb help` | List the commands |
| `/cb start [name]` | Start a new batch, name is optional |
| `/cb end` | End the current batch |
| `/cb plan` | Open the plan |
| `/cb plan clear` | Clear the whole plan |
| `/cb plan cleardone` | Remove finished crafts from the plan |
| `/cb fees` | Open AH costs |
| `/cb graphs` | Open the graphs |
| `/cb market` | Cost mats with no tracked purchase at the AH price (default) |
| `/cb zero` | Cost mats with no tracked purchase at zero |
| `/cb faction` | Use the 5% faction AH cut for profit estimates (default) |
| `/cb neutral` | Use the 15% neutral AH cut for profit estimates |
| `/cb forget <name>` | Stop counting a character's items, until you play it again |
| `/cb clearstock` | Clear tracked stock |
| `/cb clearsales` | Clear the sales log |
| `/cb reset` | Delete all batches, stock, sales, and AH costs (does nothing until you type `/cb reset confirm`) |

**Warning**: `clearstock`, `clearsales`, and `plan clear` don't ask first, and there's no undo!

## Good to know

- This isn't meant to be a perfect ledger. The goal is to remember what you paid.
- Open each of your professions once after installing. That's how it learns your recipes, and which vendor and single-item AH purchases count as mats (until then, everything you buy does). Stackable goods from the AH are always logged, mat or not.
- Only buyouts are tracked. If you win an auction with a lower bid, that purchase isn't logged.
- Crafts that don't make an item (like enchants) aren't tracked.
- If you sell, trade, or use up mats without crafting them, their tooltip still counts them as unused. The shopping list isn't affected, it looks at what you really have.
- Trading one kind of crafted item for only gold is logged as a sale. If the trade has anything else mixed in, the items are just removed from your stock.
- Crafting with a customer's mats still counts as using yours until you mark the trade with **Customer's mats**. If your tracked mats run out early because of it, later crafts use the AH price.
- This is made for WoW Forever. It isn't built for Retail or Classic.

## Found a bug?

Open an issue or a PR! If some numbers look off, let us know what you bought / crafted / sold and what you expected to see.