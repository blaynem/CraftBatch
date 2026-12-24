# CraftWatch

Watches Trade and General (and any channel you tick) for people asking for the recipes you tagged, then opens a small reply window. It never sends anything on its own: a whisper goes out only when you press Enter.

[Changelog](CHANGELOG.md) | [All addons in this repo](../README.md)

## Goals

Trade chat moves fast, and it's easy to miss the one person asking for something you can craft. CraftWatch aims to:

- Catch those requests for you, and skip other crafters' ads
- Keep each customer's request, whispers and status in one place until the craft is done
- Stay out of the way in combat, in dungeons, and in your normal chat

What it doesn't do: reply or advertise for you, change your normal chat windows, or track mats, prices or tips.

## Setup

1. Copy the `CraftWatch` folder into `World of Warcraft\_forever_\Interface\AddOns`
2. Restart the game, then open your profession window once on each crafter, so CraftWatch learns your recipes. Any profession works, but only recipes that make an item are learned (so no enchants)
3. Click Settings in the CraftWatch window (or `/cwatch settings`) and tick the recipes to watch on the Recipes tab
4. Optional: add your own keywords per recipe ("devilsaur gloves", "wild leather"...)

Recipes and settings are shared by all your characters. There's also an "Any leatherworking request" entry you can tick, for people who just ask for a leatherworker.

Channels are picked on the Channels tab. Names match from the start, so "trade" covers every Trade channel.

| Recipes | Words |
| --- | --- |
| ![Recipes tab: tick recipes to watch and add keywords](screenshots/settings-recipes.png) | ![Words tab: request words and ad words](screenshots/settings-words.png) |
| **Channels** | **General** |
| ![Channels tab: pick which channels are watched](screenshots/settings-channels.png) | ![General tab: greeting, sound, quiet mode and ignored players](screenshots/settings-general.png) |

## How it matches

- A line needs a request word (LF, WTB, need, anyone...) plus a linked item that one of your tagged recipes makes, the recipe or item name, or one of your keywords. An option on the Words tab lets a linked item count without the request word
- Lines with ad words (WTS, LFW, "I can make"...) are always skipped, so other crafters' ads don't count. "Anyone selling..." is treated as someone buying
- Add short keywords for how people really ask ("devilsaur", "devilsaur set"). The full name already matches with or without apostrophes, in any case, singular or plural ("hillmans cloak", "Brawler Leather Hood", "dark leather boot"); shorter nicknames need a keyword
- The window shows why a line matched; "Not a request" removes it and lets you add an ad word or drop the keyword that caused it. "Ignore" skips that person's requests from now on (undo on the General tab)
- Both word lists can be edited on the Words tab

## The reply window

![The reply window, showing a request and the whispers that followed](screenshots/reply-window.png)

- One conversation per person: their request, then your whispers back and forth. The list holds 13; finished ones and the oldest unanswered requests drop off first
- Item links show their tooltip when you hover them; shift-click one in the window while you're typing to put it in the reply box
- The message box starts with your greeting ("yo, i can make that"); change it on the General tab
- Each conversation has a status you click through: New, Talking, Waiting on mats, Ready (right-click goes back). "Sold" or "No sale" finishes it and moves it to the bottom, where you can click its status to switch between the two, or "Remove" it
- The bottom of the window shows how many chats ended in a sale in the last 7 days; hover it for today and all time. Only chats where you both whispered count, and removing a conversation keeps its result. A "thanks!" within 30 minutes is still the same chat; after that, or with a new request, it counts as a new one. Ignoring someone mid-chat counts as no sale
- Someone you're already talking to doesn't ping you again when they repost, and a quiet "seen in Trade" note shows up when they post in chat
- The list shows how long ago each one was active; new requests older than 20 minutes are greyed out
- Coming back from AFK prints how many people reached out
- Names show in their class colour. Click a name to reply
- Forever doesn't let addons send chat, so clicking the reply box shows the game's own chat box right there, already whispering that person (with your greeting in it). Enter sends it like any whisper, Escape keeps your text as a draft, and the box goes back to your chat window as soon as you're done. Shift-clicking items from your bags works there as usual. CraftWatch puts no hooks on chat. Like any whisper, your chat box remembers the person afterwards. Where addons are allowed to send, the reply box whispers directly
- The window doesn't take keyboard focus: click the box to type
- In combat the window waits until combat ends. Quiet mode (and automatically in dungeons and raids) collects requests without sound or popup; the minimap button turns blue, and pink when someone is waiting. It's grey while paused
- Sound, waiting for combat, opening on a whisper, auto-quiet and the minimap button can all be changed on the General tab

## Saved messages

For the trade messages you post often. A macro counts the hidden part of every link towards its 255 characters; a saved message only has to fit in the chat box.

- Send the message once as usual, then open Messages (right-click the minimap button, the button in the reply window, or `/cwatch messages`) and click "Save my last message". Links are kept
- Click a saved message: your chat box opens with the channel and text filled in. Enter sends it, Escape cancels. Nothing is sent or repeated on its own
- "Edit" changes the name, channel and text. Drop an item from your bags on the text to link it. For other links, change the message in the chat box, send it, then click "Use my last message"
- Channels are found by name, so it still works when Trade's number changes
- Each one shows when it was last sent
- Saved per character, up to 12, since a profession link belongs to the character who made it
- Like any channel message, your chat box stays on that channel afterwards

## Commands

`/cwatch` and `/craftwatch` both work.

- `/cwatch` opens or closes the reply window (or left-click the minimap button)
- `/cwatch settings` opens settings (or the Settings button in the reply window)
- `/cwatch messages` opens or closes your saved messages (or right-click the minimap button)
- `/cwatch channels` lists your channels and which are watched
- `/cwatch pause` stops or resumes watching (or shift-click the minimap button)
- `/cwatch quiet` turns quiet mode on or off: requests are collected without sound or popup
- `/cwatch test` shows a made-up request so you can try the window
- `/cwatch help` lists the commands
