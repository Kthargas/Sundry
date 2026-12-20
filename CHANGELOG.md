# Changelog

## 1.4.3 - 2026-12-20

- **Fix: barber shop.** Sundry treated the barber shop like a normal window: a drag to turn your character moved the whole screen, Ctrl + mouse wheel changed its size, and that was kept for the next visit. So the barber shop could open too large or shifted, with the Accept button out of reach. Sundry leaves the barber shop to Blizzard now and forgets what it had saved for it.

## 1.4.2 - 2026-12-16

- **Buff reminder off by default.** It is switched off once when you update, also if it was on; switch it on again on the Camera, sound & travel page (Reminder) if you want it.

## 1.4.1 - 2026-12-12

- Options, Actions page: a description that wraps to several lines no longer runs into the next row; each row is now as tall as its text.

## 1.4.0 - 2026-12-12

- **Auction price in the item tooltip**: the lowest buyout Sundry has seen at the auction house, with how long ago (times the stack when there is one). Sundry notes the prices while you browse or search the auction house, per realm and faction; nothing is scanned, bought or posted on its own. Prices older than two weeks are forgotten. With Auctionator installed, its price is used. Tooltip page, can be switched off.
- **Quest experience in the quest log**: the tooltip of a quest shows the experience it gives and what share of your level that is, and the experience of all quests in your log together. Not at the highest level. Tooltip page, can be switched off.
- **Buff reminder**: out of combat, icons at the top of the screen show what is missing: your own class buffs (Arcane Intellect, Fortitude, Mark of the Wild, a blessing, Battle Shout in a group, Demon Skin or Armor, Inner Fire, Lightning Shield), poison or weapon imbue on your weapon (Rogues and Shamans from level 20), and Hunter ammunition below 200. A click on a buff casts it. Hidden in combat. Misc page, can be switched off.

## 1.3.1 - 2026-12-06

- **Fix: bag windows in one layer.** Blizzard keeps the single bag windows in a shared holder, but the combined bag was a window of its own that raised itself each time it opened. So the single bags went behind other windows (auction house, Auctionator) while the combined bag sometimes stayed in front of them. Sundry now puts the combined bag into the same layer as the single bags: a click on a bag brings all bags to the front, a click on another window puts them behind it. Back to Blizzard's way when the Bags module is off.
- The bank view, the list window and the history are normal windows now (same layer as the bags and Blizzard's panels) instead of floating above everything.

## 1.3.0 - 2026-12-01

- **Coin on junk**: Blizzard's small gold coin (the one its bag window shows only at a merchant) sits on everything the automatic sale would sell, in the bag window, Blizzard's bank window and Sundry's bank view. On the Bags page, on by default. On junk the coin takes the place of the item level.
- **Own junk list**: Alt + left click on an item in the bags makes it junk, whatever its quality: it gets the coin and is sold with the grey items. On a grey item the same click keeps it (keep list). Both lists are tabs of the list window (`/sundry lists`, or the button below "Sell grey items automatically"). After Blizzard's sort button, items on the junk list go into the last slots, right in front of the grey items, one move each (switchable on the Bags page).
- **Restock list window** (`/sundry restock`, Actions, or the button below "Restock at merchants"): drag an item from the bags or a merchant in, or add it by ID or link, change the amount in the row, remove it with the red X. "Take over" adds the list of another character. Opened at a merchant, it docks next to the merchant window. Adding an item while a merchant is open buys it at once.
- **Alt + right click in the bags** puts an item on the restock list (again: takes it off).
- **Restock from the bank** (switchable): when the bank opens, what the list is missing in the bags is taken from the bank first. Shift pauses it.
- **Running low**: a note when an item of the restock list falls below a share of its amount (25 % by default, slider on the Loot & merchants page).
- **History** (`/sundry history`, Actions): sales, purchases, repairs, trades and mail of all characters in a window with tabs, a search and "only this character". Sales at one merchant within seconds are one entry. After a trade, one line in the chat with what you gave and got. Both switchable; "Clear" on the Actions page.
- **Junk value** of all characters (bags and bank, as last seen) in the gold tooltip and on the Gold tab of the bank view.
- **Recipient list in the mailbox**: a button next to the name box lists your characters on this realm, players you grouped with lately and your friends.
- **Durability in percent** on the equipment slots of the character window (yellow below 50 %, red below 20 %).
- **Keyword alert** in the chat (`/sundry alert`): your name and the words of your list are coloured in the channels, say, guild and group, with Blizzard's whisper sound and a blinking task bar icon. A window for the words.
- **Self test** (`/sundry test`): checks what Sundry needs from the client, the bags, lists and windows, and shows a log to copy together with the trace of Sundry's last steps (`/sundry debug` turns the trace on).
- **Spam filter** (off by default): hides lines the same player repeats within a minute, and gold seller adverts.
- **Lists and History buttons in the bag window**, next to the bank button: they open the list window (restock, junk, keep) and the history. Each one can be switched off on the Bags page.

## 1.2.1 - 2026-11-29

- **Fix: grey items are sold automatically again.** The sale checked whether Blizzard's merchant window was already shown at the very moment the merchant opened; when it was not shown yet, nothing was sold. Sundry now follows the merchant events itself and starts a moment later.
- Grey items whose price was not in the item cache yet were skipped; they are sold too now.
- Before each sale Sundry checks that the slot still holds the same grey item, so moving items around while selling can never sell something else.
- An error while repairing no longer stops the sale and the restock.

## 1.2.0 - 2026-11-29

- **Welcome window** on the first start: which areas Sundry takes care of, the most popular features, bank view and minimap button, in three steps. `/sundry setup` opens it again.
- **What's new** after an update: a small window lists the changes (can be switched off).
- **Named profiles**: choose the profile in the options, switching works at once without a reload. Create, copy, delete, export and import profiles as text (Actions > Profiles, `/sundry profiles`). "Own settings for this character" becomes a profile named after the character.
- **Other addons**: when an addon is loaded that does the same job (Bagnon, Baganator, AdiBags, ArkInventory, BetterBags, Bartender4, Dominos, ElvUI, BlizzMove, MoveAny, TipTac, Prat, Chattynator and others), Sundry turns its matching settings off once and says so in chat. Turned back on, they stay on.
- **Item counts in the tooltip** include the mailbox (as it was when last open) and equipped items. Both can be switched off.
- **Restock**: items on a character's list are bought up to the chosen amount at every merchant that sells them. Alt + right click on a merchant item adds it, or `/sundry restock add <item> <count>`.
- **Gold statistics** in the gold tooltip and the Gold tab: what this character gained or spent this session, today and in the last 7 days.
- **Mail report**: when you close the mailbox, one line with the gold and items you took (also with Blizzard's "Open all").
- **System windows can be moved**: game menu (Esc), settings, chat settings, colour picker and the old option windows.
- "Sell grey items" is now called "Sell grey items automatically": Sundry sells them by itself when a merchant opens, no click needed.
- The Actions page scrolls.
- The minimap button and the profile and welcome windows come from Kit, the groundwork Sundry shares with Fray and Mundi.

## 1.1.0 - 2026-11-29

- **Bank view** (button in the bag window, `/sundry bank`): the bank of every character as it was the last time it was open, slot by slot like Blizzard's bank window (built from its own templates: frame, item slots, search box, tabs, money), the bags of every character, the warband bank only where the client has one, and the gold of all characters. "Forget" removes a character that no longer exists.
- **Search** in the bank view (`/sundry search <text>`): dims what does not match, like Blizzard's search, and names the other characters that have it.
- **Item count in the tooltip**: how many of an item each character has in the bags and in the bank, and the total.
- **Gold of all characters** in the tooltip of the money in the bag window.
- **Bag window**: item level on weapons and armour, in the colour of their rarity, and a gold glow on new items until the mouse was over them.
- **Reagents into the bank** when it opens (off by default, Shift skips it).
- **Durability warning** when an equipped item falls below a percentage you choose (25 % by default), once until you repair.
- **Windows**: the windowed world map can be moved by its title bar and keeps its position like the other windows (Shift + Ctrl + right click on the title bar resets it). The full screen map stays where Blizzard puts it.
- **Bags**: the bag window keeps Sundry's layout in combat too (slots filled from the top left, reagent bag docked). Before, every bag opened in combat showed Blizzard's layout until combat ended.

## 1.0.0 - 2026-11-27

First release.

- **Loot & merchants**: fast loot, selling grey items (with a keep list), repairing (guild bank optional), Alt + click buys a full stack, DELETE filled in, quality borders on the character window, bind on pickup confirmed when alone.
- **Windows**: drag Blizzard's windows (including the bag windows by their title bar and portrait; right click there opens the bag menu), positions kept for all characters, per character or until logout, Ctrl + mouse wheel scales, Shift + Ctrl + right click resets.
- **Bags**: slots filled from the top left, reagent bag docked below the combined bag; bag bar without its outer frame, in a direction you choose, fading, and an arrow that folds the bag slots and the key ring away.
- **Menu & action bars**: micro menu without its outer frame, fading, single buttons hidden while the others close up in a direction you choose; key binding and macro texts, action bar art, out of range colour. The buttons keep Blizzard's look.
- **Tooltip & unit frames**: tooltip at the mouse, hidden in combat, class colours, the unit's target, health bar, item and spell IDs; class coloured health bars, combat text on the portraits.
- **Chat & messages**: arrow keys walk through sent messages (kept over a reload), clickable links, short channel names, hidden buttons, input box on top, more lines, copy window; red error messages filtered.
- **Automation** (off by default, Shift pauses): accept and turn in quests separately, with the kinds of quests to accept and the reward choice; gossip, duels, guild invites, group invites from friends, resurrections, "Take all" for mail, "Learn all" at trainers.
- **Camera, sound & travel**: flight time bar with a countdown (measured or estimated routes) and the flight time in the flight map tooltips, `/sundry flights` to export measured routes; larger camera distance, screenshot on level up, muted sounds, `/rl`.
- Options in the game's settings window, minimap button and addon compartment entry, own settings per character, `/sundry inspect`, English and German.
