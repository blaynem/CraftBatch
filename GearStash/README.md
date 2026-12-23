# GearStash

Shows the gear in your bank next to the character panel's slot flyout, so you can see at a glance what you already have for your other specs before you roll Need.

[Changelog](CHANGELOG.md) | [All addons in this repo](../README.md)

## Goals

- Save you a trip to the bank to check whether you already have something for a slot
- Show which of those items belong to your equipment sets
- Just look: it doesn't equip or move anything, rate gear, or show your alts' banks

## Setup

1. Copy the `GearStash` folder into `World of Warcraft\_forever_\Interface\AddOns`
2. Restart the game, then open your bank once on each character. The game only lets addons read the bank while it's open, so GearStash saves a snapshot on every visit

## Use

![Slot flyout with an "In your bank" strip under it](screenshots/slot-flyout.png)

Open the slot flyout on your character panel. A strip under it lists the bank items that fit that slot:

- Hover an item for its tooltip, plus the equipment sets it's in
- A green check marks items that are in one of your equipment sets
- No strip means nothing in your bank fits that slot. If you haven't opened the bank yet, it reminds you to
- It goes by slot only, so it can list gear you can't equip

There are no commands or settings.
