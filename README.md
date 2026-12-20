# CraftBatch

A crafting helper for WoW Forever that remembers what you paid for your mats, so you know what to charge when posting on the Auction House.

Ever buy a pile of mats, craft a bunch of stuff, then go to sell it three days later with no clue what it cost you? Yeah, same. That's why this exists.

**Note**: You'll want [Auctionator](https://www.curseforge.com/wow/addons/auctionator) installed too. That's where all of the current AH prices come from. Without it your purchases are still tracked, but there are no prices, profit estimates, or shopping list costs.

## What does it do?

Tracking is always on, there's nothing to start. Just play the game.

- Tracks mats you buy from the AH and vendors, and what you paid for them
- Works out what each craft cost you, including mats you crafted yourself
- Shows your cost and profit right on the sell tab while you're setting a price (Auctionator's and the default one)
- Adds what you paid, and your profit or loss at the current AH price, to item tooltips
- Logs your sales and the profit on each when you collect the AH mail, or trade an item for gold
- Plans your crafts and gives you a shopping list, minus what you already have
- Tracks AH deposits, so you can see what those undercutting wars are really costing you

## Installation

1. Download this repo (Code -> Download ZIP) and unzip it
2. Copy the `CraftBatch` folder (the one with `CraftBatch.toc` directly inside of it) into your addons folder
    - Example: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns`
3. Install [Auctionator](https://www.curseforge.com/wow/addons/auctionator) if you don't have it
4. Restart the game, then type `/cb` to open the window

CurseForge is coming eventually!

## How to use it

1. Run an Auctionator scan so there are prices to work with
2. Open your profession, pick a recipe, and press `+` under the window to add it to your plan
3. Type `/cb plan` to see what you need to buy
4. Buy the mats and craft away
5. Go to post your items, and your cost and profit will be sitting there on the sell tab
6. Collect your gold from the mailbox and the sale gets logged

### Batches

Everything you buy and craft goes into a batch, which is just a way to group a crafting session together. One is created for you automatically. Hit "New Batch" any time you want a fresh section, the old ones are kept.

### Plan

The shopping list counts what's in your bags, bank, and mail, and on your alts too. If it's cheaper to craft a mat than to buy it, it'll tell you that instead.

**Note**: It only knows about what it has seen. Log in to each alt and open their bank and mailbox once so they get counted.

### Stock

Crafted items you haven't sold yet. If a count is ever off, use the `-` / `+` buttons to fix it.

### Sales

Every sale, what the mats cost, and the profit. Click a row to see the breakdown.

### AH Costs

Deposits paid, returned, and lost for good from cancelled or expired auctions.

## What do the symbols mean?

- `*` - We didn't see you buy this mat (farmed it, bought it before installing, etc), so it's costed at the AH price when you crafted
- `?` - No price was known for a mat, so the real cost is higher than what's shown
- `C` - Cheaper to craft it yourself than to buy it

## Commands

`/cb` and `/craftbatch` both work.

| Command | What it does |
| --- | --- |
| `/cb` | Open / close the window |
| `/cb help` | List the commands |
| `/cb start [name]` | Start a new batch, name is optional |
| `/cb end` | End the current batch |
| `/cb plan` | Open the plan |
| `/cb plan clear` | Clear the plan |
| `/cb plan cleardone` | Remove finished crafts from the plan |
| `/cb fees` | Open AH costs |
| `/cb market` | Cost mats with no tracked purchase at the AH price (default) |
| `/cb zero` | Cost mats with no tracked purchase at zero |
| `/cb faction` | Use the 5% faction AH cut for profit estimates (default) |
| `/cb neutral` | Use the 15% neutral AH cut for profit estimates |
| `/cb forget <name>` | Stop counting a character's items, until you play it again |
| `/cb clearstock` | Clear tracked stock |
| `/cb clearsales` | Clear the sales log |
| `/cb reset` | Delete all batches, stock, sales, and AH costs (asks you to confirm) |

**Warning**: `clearstock` and `clearsales` don't ask first, and there's no undo!

## Good to know

- This isn't meant to be a perfect ledger. The goal is to remember what you paid.
- Open each of your professions once after installing. That's how it learns your recipes, and which purchases count as mats.
- Trading one kind of crafted item for only gold is logged as a sale. If the trade has anything else mixed in, the items are just removed from your stock.
- Crafting for tips with someone else's mats isn't handled yet.
- This is made for WoW Forever. It isn't built for Retail or Classic.

## Found a bug?

Open an issue or a PR! If some numbers look off, let us know what you bought / crafted / sold and what you expected to see.

# AI Disclaimer

This was vibecoded with claude. I've been using it for a week or so and i've been updating it slowly. 