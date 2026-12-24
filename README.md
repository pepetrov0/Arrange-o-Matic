<div align="center">
  <img src="assets/logo.svg" width="92" alt="Arrange-o-Matic logo">
</div>

# Arrange-o-Matic

*Packs and clusters your bag items into tidy grid blocks — bags, bank and guild bank, laid out the way your bag windows actually look.*

![World of Warcraft WotLK 3.3.5a](https://img.shields.io/static/v1?style=flat-square&label=WoW&message=WotLK%203.3.5a&color=a335ee)
![Addon version](https://img.shields.io/static/v1?style=flat-square&label=addon&message=v1.15.2&color=2ea043)
![Lua 5.1](https://img.shields.io/static/v1?style=flat-square&label=Lua&message=5.1&color=000080)

⭐ If you find this addon useful, star it on GitHub — it helps others discover it!

[Features](#features) • [Installation](#installation) • [Usage](#usage) • [How it works](#how-it-works)

---

Arrange-o-Matic is a lightweight organizer addon for the Wrath of the Lich King client. It draws the usable slots of your containers as grids — one per bag window with the stock Blizzard UI, or one combined grid if you use a single-window bag addon — and re-packs your items into compact blocks: several stacks of the same item stay together, single items are grouped by category, and free space is pushed out of the way: towards the bottom of each window and, in the stock UI, into your first bags — right where your newest loot tends to pile up.

> [!NOTE]
> Built for the 3.3.5a client (Interface 30300). It uses only the standard Blizzard item APIs — a single Lua file, no libraries, no dependencies.

## Features

- **Grid packing** – every group of items is laid out as a near-square block; free space always collects towards the bottom of each window.
- **Stack packing** – before arranging, partial stacks of the same item are combined — bags, bank and guild bank alike: the fullest stack is topped up from the emptiest ones, so at most one partial stack per item is left. Each merge is a regular pick-up-and-drop run through the same checks as every other move (a remainder left on the cursor goes straight back to the slot it came from), and the emptied slots count as free space right away. `/aom pack off` turns packing off, `/aom pack on` turns it back on (on by default).
- **Follows your bag layout** – two window modes, stored with your settings:
  - **`ui default`** – the stock Blizzard windows, arranged exactly as they appear: each bag is its own 4-column grid, the main bank is a 7×4 grid, bank bags are 4 columns each. Clusters that fit your largest bag go whole into the first window (in fill order) that keeps them in one block; anything larger is always split over several bags (the main bank doesn't count as a bag), with the pieces filling in the usual order — last bag first — so the main bank receives items only once every bank bag is full. The free space ends up in the backpack and your first bags: right where new loot lands.
  - **`ui single`** – all of your bags (or the whole bank) as one combined N-column grid, for single-window bag addons.
- **Bags, bank and guild bank** – the backpack, all bag slots, the bank (including bank bags) and any guild bank tab you can open. Specialized bags (quivers, herb bags, ammo pouches…) and the keyring are left untouched.
- **Smart clusters** – items occupying several slots (e.g. 8× Dreaming Glory) form one block; remaining single-stack items are grouped by broad type (default) or by type/subtype — your choice.
- **Hearthstone pinned** – when arranging your bags, the Hearthstone always ends up in the first cell of the top row of the first window being filled: the top-left of your last bag with the default UI, the left end of the combined grid with a single-window bag addon.
- **Quick stack** – with the bank or guild bank open, `/aom stack` (or its toolbox button) deposits the items from your bags that are already stored there: partial stacks are topped up, the rest goes into free slots; a bag stack that doesn't fit completely stays in your bags. In the guild bank it goes through every tab you can view and deposit into, then returns to the one you had open. Your favorites stay in your bags unless you turn on stacking them (gear menu or `/aom stackfavs on`; off by default). Soulbound, quest and conjured items are never put in the guild bank; specialized bags are skipped on both sides. It can arrange afterwards (gear menu, or `/aom stackarrange`): the bank, your bags or both; at the guild bank each tab is arranged right after its deposits.
- **Soul Shards to soul bags** – Soul Shards in your regular bags are moved into free slots of your soul bags first (bags and bank); any that don't fit are arranged with everything else.
- **Trash at the far end** – when arranging your bags, grey (poor-quality) items are pulled out of their groups and packed into one unbroken run of slots at the opposite end from the Hearthstone: the bottom-right of the backpack, running leftwards and upwards (spilling into bag 1 if needed) with the default UI, or slot 1 onwards — the bottom-right of the combined grid — with a single-window bag addon. Easy to find at a vendor. `/aom trash off` turns it off (on by default).
- **Favorites** – per character. `/aom fav snapshot` makes everything (non-grey) in your bags right now your favorites; `/aom fav add`/`remove` adjust the list (shift-click items into the command). While you have any favorites, every other item counts as unwanted: when arranging your bags it goes in one unbroken run right before the greys, sorted by category and then by item, so the far end reads greys → unwanted → (free space and) your favorites. With no favorites, bags are arranged as before. Favorite items get an "Arrange-o-Matic: favorite" line in their tooltip.
- **Auto-arrange** – `/aom auto on` arranges your bags by itself a few seconds after they change once you are idle: alive, out of combat, bags closed, no loot window or loot roll, no vendor/bank/guild bank/mail/trade/auction/NPC/quest/character/crafting/socketing window open, not casting, nothing on the cursor. Once a run has started, casting and opening your bags no longer stop it; entering combat, dying, picking up an item or opening a vendor, bank, mail, trade, loot or similar window does, and it tries again later. Off by default; `/aom delay <seconds>` sets how long you must be idle first (default 5).
- **Safe execution** – every arrangement move and stack merge is verified before and after (quick stack deposits, where the server picks the slot, are checked on the bag side); the run aborts cleanly if something changes mid-sort instead of shuffling items around. Cancel any time with `/aom stop`.
- **Saved settings** – window mode, grid width, grouping, stack-packing, trash and auto settings are stored per account; favorites per character.

## Installation

Copy (or clone) the addon into your client's `Interface/AddOns` directory — the folder must be named exactly `ArrangeOMatic`:

```text
World of Warcraft/
└── Interface/
    └── AddOns/
        └── ArrangeOMatic/
            ├── ArrangeOMatic.toc
            └── *.lua   (Core, Scan, Planner, Auto, Executor, Favorites, Toolbox, Slash, Events)
```

Then restart the client (or use `/reload` while in game). Settings are stored per account in `WTF/Account/<your account>/SavedVariables/ArrangeOMatic.lua`.

## Usage

Type in any chat input:

| Command | Description |
| --- | --- |
| `/aom` or `/arrangeomatic` | Arrange your bags |
| `/aom help` | Every command explained, with your current settings |
| `/aom bank` | Arrange the bank — the bank window must be open |
| `/aom gbank` | Arrange the guild bank tab you're currently viewing |
| `/aom ui default` | Follow the stock Blizzard UI: one grid per bag window (default) |
| `/aom ui single` | Treat all of your bags as one combined grid (for single-window bag addons) |
| `/aom ui` | Show the current setting |
| `/aom columns <n>` | Set the combined-grid width to `<n>` columns (1–40, saved; default 10) — used by `ui single` only |
| `/aom groups type` | Group single items by broad type only (default) |
| `/aom groups subtype` | Group single items by type and subtype |
| `/aom pack on\|off` | Stack packing: combine partial stacks of the same item before arranging (default on) — `/aom pack` alone shows the current setting |
| `/aom trash on\|off` | Gather grey items at the far end of your bags, opposite the Hearthstone (default on) — `/aom trash` alone shows the current setting |
| `/aom fav snapshot` | Make every (non-grey) item in your bags right now a favorite, replacing the old list (per character) |
| `/aom fav add <item>` / `/aom fav remove <item>` | Add / remove favorites: shift-click one or more items into the command, or give item IDs |
| `/aom fav list` / `/aom fav clear` | Show your favorites / remove them all |
| `/aom auto on\|off` | Arrange your bags automatically whenever you are idle and out of combat (default off) — `/aom auto` alone shows the current setting |
| `/aom delay <seconds>` | How long you must be idle before auto mode arranges your bags, 1–60 (default 5) — `/aom delay` alone shows the current value |
| `/aom toolbox on\|off\|reset` | Show a small draggable toolbox while your bags, bank or guild bank are open (default on); `reset` restores its default position |
| `/aom stack` | Quick stack: deposit the bag items the open bank or guild bank already holds |
| `/aom gbank all` | Arrange every guild bank tab you can move items on (or right-click the guild bank button) |
| `/aom stackfavs on\|off` | Let quick stack deposit favorites too (default off) |
| `/aom stackarrange none\|bags\|bank\|both` | What quick stack arranges after depositing (default none; at the guild bank, `bank` means the tabs that received items) |
| `/aom stop` | Cancel an arrangement in progress |

**Toolbox:** whenever your bags, bank or guild bank are open, a small bar of icon buttons appears: arrange bags, bank and guild bank (the last two only while that window is open), quick stack (while a bank or guild bank is open; while a run is in progress its button turns into a stop button), two favorites squares, and a settings gear. Hover any icon for an explanation. Drag an item from your bags onto the green square to make it a favorite, or onto the red one to remove it. The gear opens a dropdown with every setting (pack, junk, auto and its delay, bag layout, columns, grouping, favorites, quick stack favorites and arranging after it). Right-click the guild bank button to arrange every tab you can move items on, one by one (items don't move between tabs). Drag the bar to move it; the position is saved. It is skinned to match ElvUI when it is loaded.

While sorting, nothing is printed to chat: a small click-through dialog centered horizontally at two-thirds of the screen height shows **Arrange-o-Matic: Sorting** with a progress bar (skinned to match ElvUI when it is loaded). When the run ends, the dialog shows the final report for a few seconds and fades out, e.g. (with the default `ui` setting):

```text
Arrange-o-Matic: Bags Arranged

36 moves
4 stack merges, 0 to soul bags
80 slots, 5 bag windows, 21 clusters
```

(In `ui single` the report shows the combined grid instead, e.g. `80 slots, 10 columns, ...`.) If a run is stopped, the title reads **Arrange-o-Matic: Stopped** with the reason below it and also printed to chat. The figure in parentheses is how many partial stacks it will merge first; with `/aom pack off` it reads `(0 stack merges)`.

> [!NOTE]
> Stack packing needs an item's maximum stack size, which the client only knows once it has seen that item. Items whose info hasn't been cached yet are left untouched for that run — run `/aom` again and they're packed too.

> [!NOTE]
> With the default `ui` the Blizzard windows have fixed widths — 4 columns per bag, 7×4 for the main bank — so `/aom columns` has no effect there (the addon reminds you). The guild bank never uses it either: its grid width is fixed at 7 (see *How it works*).

> [!TIP]
> Using a single-window bag addon (Bagnon & friends)? Run `/aom ui single` once and set the width to match it, e.g. `/aom columns 12` — the combined grid was the addon's original behaviour and has become opt-in with this version. If the sort feels too fine-grained, `/aom groups type` produces fewer, bigger groups.

> [!IMPORTANT]
> `/aom bank` and `/aom gbank` only work while the corresponding window is open. On guild bank tabs where you lack deposit rights, moves can fail — the addon warns you up front.

## How it works

All general-purpose slots of the target container are read as **one linear list** — the backpack followed by bags 1–4, the 28 main bank slots followed by the 7 bank bags, or the 98 slots of the open guild bank tab — and mapped onto the windows you actually see (`ui default`: one grid per bag; `ui single`: one combined grid). With stack packing on, partial stacks are merged first; arranging then runs on the packed result. Every itemID occupying two or more slots forms **one cluster**, laid out as a block as close to square as possible; remaining single-stack items are grouped by category (broad type, or type/subtype with `/aom groups subtype`), largest clusters first:

```text
bag 2 — the last bag, filled first    bag 1                 backpack — loot lands here
┌───┬───┬───┬───┐                     ┌───┬───┬───┬───┐     ┌───┬───┬───┬───┐
│ # │ p │ p │ · │                     │ h │ h │ s │ s │     │ · │ · │ · │ · │
├───┼───┼───┼───┤                     ├───┼───┼───┼───┤     ├───┼───┼───┼───┤
│ p │ p │ p │ · │                     │ h │ h │ s │ · │     │ · │ · │ · │ · │
├───┼───┼───┼───┤                     ├───┼───┼───┼───┤     ├───┼───┼───┼───┤
│ p │ p │ p │ o │                     │ · │ · │ · │ · │     │ · │ · │ · │ · │
├───┼───┼───┼───┤                     ├───┼───┼───┼───┤     ├───┼───┼───┼───┤
│ o │ o │ o │ o │                     │ · │ · │ · │ · │     │ · │ · │ · │ · │
└───┴───┴───┴───┘                     └───┴───┴───┴───┘     └───┴───┴───┴───┘

# Hearthstone (pinned)   p potion stacks   h herb stacks   s single items   · free slot
```

*(A real layout produced by the planner in `ui default`, three bags shown in fill order — last bag first. The Hearthstone is pinned to the top-left cell of the last bag; the largest clusters take it and the remaining bags in turn, and the backpack ends up empty: that's where new loot lands.)*

The plan depends only on the item counts — never on where the items currently sit — so running the command again on an already-arranged set of bags makes no moves at all. The layout is turned into a short list of two-slot swaps, executed a few per second through the standard pickup API, each verified before and after: two stacks of the same itemID are never swapped directly (the game would merge them) — they trade destinations instead. If the contents change while sorting, an item lock never clears, or the window is closed, the run aborts with a chat message — run the command again and it finishes the job. A cluster that can't sit in a window as one solid block is split as compactly as possible, with a note in the final report.

Guild bank tabs are drawn column by column (14 columns × 7 rows in 3.3.5a), so `/aom gbank` always uses a fixed 7-column grid, whatever your settings say.

> [!NOTE]
> The layout planner is pure Lua with zero game-API calls; `ArrangeOMatic.BuildMoves(...)` and `ArrangeOMatic.BuildMerges(...)` (the stack packing) are both exposed globally, so layouts and stack merges can be unit-tested outside the game client.

## License

[MIT](LICENSE)
