# CraftWatch

Watches Trade and General (and any channel you tick) for people asking for the recipes you tagged, then opens a small reply window. It never sends anything on its own: a whisper goes out only when you press Enter.

## Setup

1. Copy the `CraftWatch` folder into `World of Warcraft\_forever_\Interface\AddOns`
2. Open your Leatherworking window once on each crafter, so CraftWatch learns your recipes
3. Right-click the minimap button (or `/cwatch settings`) and tick the recipes to watch on the Recipes tab
4. Optional: add your own keywords per recipe ("devilsaur gloves", "wild leather"...)

## How it matches

- A line needs a request word (LF, WTB, need, anyone...) plus a linked item that one of your tagged recipes makes, the recipe or item name, or one of your keywords
- Lines with ad words (WTS, LFW, "I can make"...) are always skipped, so other crafters' ads don't count
- Add short keywords for how people really ask ("devilsaur", "devilsaur set"). The full name already matches with or without apostrophes, in any case, singular or plural ("hillmans cloak", "Brawler Leather Hood", "dark leather boot"); shorter nicknames need a keyword
- The window shows why a line matched; "Not a request" removes it and lets you add an ad word or drop the keyword that caused it
- Both word lists can be edited on the Words tab

## The reply window

- One conversation per person: their request, then your whispers back and forth
- Item links show their tooltip when you hover them; shift-click one in the window to put it in the reply box
- The message box starts with your greeting ("yo, i can make that"); change it on the General tab
- Each conversation has a status you click through: New, Talking, Waiting on mats, Ready. "Done" moves it to the bottom; "Remove" deletes it
- Someone you're already talking to doesn't ping you again when they repost, and a quiet "seen in Trade" note shows up when they post in chat
- The list shows how old each request is; old new requests are greyed out
- Coming back from AFK prints how many people reached out
- Names show in their class colour. Click a name to reply
- Forever doesn't let addons send chat, so clicking the reply box shows the game's own chat box right there, already whispering that person (with your greeting in it). Enter sends it like any whisper, Escape keeps your text as a draft, and the box goes back to your chat window as soon as you're done. Shift-clicking items from your bags works there as usual. CraftWatch puts no hooks on chat. Like any whisper, your chat box remembers the person afterwards. Where addons are allowed to send, the reply box whispers directly
- The window doesn't take keyboard focus: click the box to type
- In combat it waits until combat ends. Quiet mode (and automatically in dungeons and raids) collects requests without sound or popup; the minimap button turns blue, and pink when someone is waiting

## Commands

- `/cwatch` opens or closes the reply window (or left-click the minimap button)
- `/cwatch settings` opens settings (or right-click the minimap button)
- `/cwatch channels` lists your channels and which are watched
- `/cwatch pause` stops or resumes watching (or shift-click the minimap button)
- `/cwatch quiet` collects requests without sound or popup
- `/cwatch test` shows a made-up request so you can try the window
