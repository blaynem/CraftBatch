# Changelog overview

Each addon has its own version and its own changelog. This page is the summary.

## Current versions

| Addon | Version | Date | Changelog |
| --- | --- | --- | --- |
| CraftBatch | 0.5.0 | 2026-12-24 | [CraftBatch/CHANGELOG.md](CraftBatch/CHANGELOG.md) |
| CraftWatch | 0.4.0 | 2026-12-23 | [CraftWatch/CHANGELOG.md](CraftWatch/CHANGELOG.md) |
| GearStash | 0.1.0 | 2026-12-22 | [GearStash/CHANGELOG.md](GearStash/CHANGELOG.md) |

## All releases

| Date | Addon | Version | What changed |
| --- | --- | --- | --- |
| 2026-12-24 | CraftBatch | 0.5.0 | Graphs: which items are worth your time, item comparison, day by day |
| 2026-12-24 | CraftBatch | 0.4.0 | Auction history, time listed per sale, customer's mats and tip reminder |
| 2026-12-23 | CraftWatch | 0.4.0 | Saved chat messages: click one, then Enter to send |
| 2026-12-23 | CraftWatch | 0.3.0 | Sold / No sale buttons, and how many chats end in a sale |
| 2026-12-22 | CraftBatch | 0.3.0 | Cost on the sell tab, alt counts in the plan, stock buttons, TSM removed |
| 2026-12-22 | CraftWatch | 0.2.0 | First version in this repo |
| 2026-12-22 | GearStash | 0.1.0 | First version |
| 2026-12-15 | CraftBatch | 0.2.0 | AH deposits, vendor purchases, unknown costs marked |
| 2026-12-15 | CraftBatch | 0.1.0 | First version |

## How versions work

Basic [semver](https://semver.org), `MAJOR.MINOR.PATCH`:

- **MAJOR**: saved data or settings from the last version stop working, or a feature you'd rely on is gone
- **MINOR**: something new, or something works differently
- **PATCH**: bug fixes only

While an addon is on `0.x`, breaking changes go in a MINOR bump. `1.0.0` is when it's considered stable.

## Releasing a new version

1. Change `## Version:` in the addon's `.toc`. That's the number the game shows
2. Add the version, date (YYYY-MM-DD), and changes to the top of the addon's `CHANGELOG.md`
3. Update both tables on this page

Changes to the docs don't need a new version.
