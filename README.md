<p align="center">
  <img src="docs/logo.png" alt="Sundry logo" width="128" height="128">
</p>

<h1 align="center">Sundry</h1>

<p align="center"><em>All Sorts, but one Addon</em></p>

<p align="center">
  Many small tweaks for <strong>World of Warcraft: Forever</strong> in one addon,<br>
  each with its own switch, set up in the game's own options.
</p>

---

## What it does

Sundry bundles the small things you would otherwise install ten addons for. Every module and every single
feature can be switched on and off in Esc > Options > AddOns > Sundry (pages Loot & merchants, Windows, Bags, Menu &
action bars, Tooltip & unit frames, Chat & messages, Automation, Camera, sound & travel and Actions; laid out like Fray and Mundi). Comfort features start on,
everything that acts on its own (automation) starts off.

### Loot & merchants
- **Fast loot**: takes all loot at once (with auto loot; the auto loot key still works).
- Sell junk at merchants (up to 12 per visit, with a summary): grey items and an **own junk list** of any
  quality, never the items on the keep list. **Alt + left click in the bags** puts an item on the right list;
  both lists have a window (`/sundry lists`).
- **Restock list**: items bought up to an amount at every merchant, managed in its own window (drag items in,
  set the amount, remove them, take over another character's list; `/sundry restock`), by Alt + right click on a
  merchant item or on an item in the bags. Missing items are **taken from the bank first** when it opens, and a
  note warns when an item of the list runs low.
- **History** of sales, purchases, repairs, trades and mail for all characters, searchable in a window
  (`/sundry history`), and one line in the chat after every trade.
- Repair automatically, optionally from the guild bank first, and a warning when durability gets low.
- Alt + click on a merchant item buys a full stack, with a question above a price you choose.
- Fills in DELETE when you destroy a good item.
- Quality borders and **durability in percent** on the character window, bind on pickup confirmed without the
  popup when you are alone.

### Windows
- **Drag Blizzard's windows** (character, spellbook, talents, quest log, friends, merchant, bank, mail, auction
  house, professions, trainer, macros, key bindings, collections, ...), optionally only while holding a key.
- **Positions are kept** for all characters, per character or until logout. Windows you never moved stay where
  Blizzard puts them. The bag windows can be moved too, by their title bar and portrait (right click there
  opens Blizzard's bag menu). The windowed world map moves by its title bar; the full screen map stays put.
- Ctrl + mouse wheel changes a window's size, Shift + Ctrl + right click resets it.
- Windows stay on the screen.

### Bags
- **Slots filled from the top left**: the empty cells of a partly filled row go to the bottom right.
- **Reagent bag in the bag window**, as its own area below the combined bag, opening and closing with it.
- **Bag bar** without its outer frame, in a direction you choose, fading until mouseover, and an arrow next to
  the backpack that **folds the bag slots and the key ring away**.
- **Buttons in the bag window** next to the close button: bank view, lists and history, each one switchable.
- **Bank view** (button in the bag window or `/sundry bank`): the bank of every character as it was the last
  time it was open, their bags, the warband bank (where there is one) and the gold of all characters, with a
  **search over all characters**.
- **Item count of all characters in the tooltip** (bags, bank, mailbox and equipped), gold of all characters on the money in the bag
  window and the **junk value** of all characters, item level, a glow for new items and Blizzard's junk coin on junk on the bag slots, reagents into the bank when it opens (optional).

### Menu & action bars
- **Micro menu without its outer frame**, fading until mouseover, single buttons hidden; the others **close
  up** in a direction you choose. The buttons keep Blizzard's look.
- Key binding and macro texts on the action buttons, the action bar art, red buttons when out of range.

### Tooltip & unit frames
- At the mouse, hidden in combat (a key shows it anyway), class coloured names, the unit's target, health bar,
  item and spell IDs.
- Class coloured health bars and the combat text on the portraits.
- **Coloured names over players**: group, friends, guild and other friendly players each get a colour (or their
  class colour), optionally without the health bar. This works on the nameplates of friendly players (switch on the
  same page); the name the game draws without a nameplate cannot be changed by addons, and in dungeons, raids,
  battlegrounds and arenas the game closes friendly nameplates to addons.

### Chat & messages
- **Arrow keys walk through what you sent**, without Alt, and the sent messages survive a reload or logout.
- Clickable web links with a box to copy them, short channel names ("[1]"), hidden chat buttons, the input box
  above the chat, more lines per window and a window to copy the chat.
- Red error messages (not enough energy, out of range, ...) hidden in combat, always or all of them.
- **Keyword alert**: your name or words of your list are coloured in the chat, with a sound (`/sundry alert`).
  Optional spam filter for repeated lines and gold seller adverts.

### Automation (all off by default, hold Shift to pause)
- **Accept and turn in quests** as two switches, with the kinds of quests to accept: normal, repeatable, low
  level, group, dungeon and raid, PvP, timed, escort and shared quests. Rewards to choose are left to you or the
  one with the highest sell value is taken.
- Skip the only option of vendors, flight masters, innkeepers, trainers and bankers.
- Decline duels and guild invites, accept group invites from friends and resurrections.
- "Take all" button in the mailbox and "Learn all" button at trainers.
- **Recipient list** in the mailbox: your characters, players you grouped with lately and your friends.

### Profiles, setup and other addons
- **Named profiles** that switch at once, with copy, delete, export and import as text (`/sundry profiles`).
- A welcome window on the first start (`/sundry setup`) and a "What's new" window after updates.
- Plays nicely with others: when Bagnon, Bartender, ElvUI, Prat, BlizzMove or a similar addon is loaded, Sundry turns its matching part off once and tells you.

### Camera, sound & travel
- **Flight time bar**: where you are flying and how long it still takes (each route is measured on its first
  flight, routes not flown yet are estimated from their length); the flight map shows the time in the tooltip of
  each destination.
- Larger camera distance, a screenshot on level up, muted sounds from a list, `/rl`.

### More
- A classic minimap button with the Sundry logo, the same frame as Fray's and Mundi's; Mundi can collect it into
  its addon button window. Entry in the addon compartment.
- Optional own settings per character.
- English and German.

## Installation

1. Download the latest release or clone this repository.
2. Place the folder in `World of Warcraft\_forever_\Interface\AddOns\` so that it is called exactly **`Sundry`**
   (it must contain `Sundry.toc`).
3. Start the game (or `/reload`) and enable *Sundry* in the addon list.

## Usage

Type `/sundry` to open the settings.

| Command | What it does |
|---|---|
| `/sundry` | Open the settings |
| `/sundry help` | List all commands |
| `/sundry bank` | Bank view: bank, bags and gold of all characters |
| `/sundry search <text>` | Search the bags and banks of all characters |
| `/sundry windows reset` | Forget all window positions |
| `/sundry restock` | Restock list window (`add`, `remove`, `list` as text) |
| `/sundry lists` | Junk and keep list window |
| `/sundry junk add \| remove <item>` | Items that are never sold |
| `/sundry history [text]` | History of sales, purchases, trades, mail and repairs |
| `/sundry alert [add \| remove <word>]` | Keyword alert in the chat |
| `/sundry mute \| unmute <sound ID>` | Muted sounds |
| `/sundry copy` | Copy the chat |
| `/sundry flights` | List the measured flight times to copy them |
| `/sundry inspect` | List the frame under the mouse and its textures |
| `/sundry reset` | Reset all settings (asks first) |
| `/rl` | Reload the UI |

## How it stays out of trouble

- **Taint.** Sundry only adds to Blizzard's code (`hooksecurefunc`, `HookScript`) and never replaces it. Windows are
  never opened or closed by Sundry, only made draggable and put back where they were saved after Blizzard placed
  them. Protected windows are not moved in combat; a pending restore runs when combat ends. Blizzard's art is hidden
  with its alpha, not with `Hide()`, so Blizzard's own updates do not bring it back.
- **Secret values.** Where the client hides names, unit data or chat text (in combat, in instances), the features
  that would read them simply leave those out.
- **Unknown client details.** Every Blizzard frame or function Sundry uses is checked first; what this client does not
  have is skipped. `/sundry inspect` lists the frame under the mouse with its textures, to find names that differ.

## Credits and licences

- Sundry is released under the [MIT License](LICENSE).
- Sundry's only own file is the logo; everything else is the game's own interface art and fonts.
- *World of Warcraft* is a trademark of Blizzard Entertainment, Inc. This project is not affiliated with or endorsed by Blizzard.

<br>

<sub>Disclaimer: this addon was created with the help of Claude Code (Anthropic).</sub>
