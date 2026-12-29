# LFM-Box 3.3.5 Warmane Chat Filter

A chat filter for **World of Warcraft 3.3.5a** (Wrath of the Lich King).
LFM-Box reads group, PvP, trade, boost, guild and social posts and scam warnings from chat and sorts them into one window, one entry per player.

![The LFM-Box window with its menu open](images/window.png)

## Download

Get the zip from the [latest release](../../releases/latest).

1. Unzip it into `World of Warcraft\Interface\AddOns`, so that you have `Interface\AddOns\LFMBox\LFMBox.toc`.
2. Restart the game. Do this after an update too, because `/reload` does not load new files.

The folder is called `LFMBox`. Keep that name, or the game will not load the addon.

## What it does

- Reads `/yell` and the numbered channels you pick, and sorts posts into the tabs on the left.
- Keeps one entry per player on each tab. Spam does not add lines, and a changed post updates the entry.
- Removes a post 5 minutes after the player last repeated it.
- Shows the raid, gearscore, reserved items and wanted roles, with specs in class colors.

| Tab | What it lists |
|---|---|
| LFM | Raid groups, with a tab per raid, and one Dungeons tab for all dungeons |
| PvP | Arena partners and teams, battlegrounds, Wintergrasp, world PvP, duels and honor groups |
| WTB | Players who want to buy |
| WTS | Players who sell |
| Boost | Boosts and raid runs for sale |
| Guild | Guild recruitment |
| Social | Giveaways, streams, videos and Discord servers |
| Scam | Warnings about scammers and ninja looters. The accused player gets a red line; click it to copy the name. These are claims by other players, and the addon does not check them |

WTB and WTS list each item on its own line, with the amount and price behind it. Click a linked item for its tooltip, just like in chat. Shift-click and Ctrl-click work too.

Web links in a post, such as Twitch, YouTube or Discord, get their own blue line. Click it, then press Ctrl+C to copy the link.

![The WTB tab in the game](images/ingame-wtb.png)

Marks on the LFM tab:

| Mark | Meaning |
|---|---|
| Shield | Tank |
| Cross | Healer |
| Sword | Melee |
| Bow | Ranged |
| Sword and bow | Any damage dealer |
| Question mark | Class wanted, role not clear |

## Using it

- **Left-click a name** to whisper that player.
- **Right-click a name**, then press Ctrl+C, to copy it.
- **Menu** has Clear, Reset, the list of channels to scan, which new posts to show while the window is closed, and which posts to hide from chat.
- **The minimap button** opens and closes the window. Drag it to move it.

### Hide from chat

Under **Menu**, tick the kinds of posts you want out of your chat box: LFM, PvP, WTB, WTS, Boost, Guild, Social or Scam. They still show in LFM-Box. Nothing is hidden until you tick it.

Only clear ads from the channels you scan are hidden. If the addon is not sure, the message stays in chat, and so do your own posts.

**Other faction in /yell** hides yells in languages your character does not understand, such as `[Common] BOR V VIL ...` for a Horde player.

### Floating box

While the window is closed, a small movable box shows each new or changed post for 10 seconds. Under **Menu**, tick the kinds you want to see: LFM, PvP, WTB, WTS, Boost, Guild, Social or Scam. It starts with LFM only, and with none ticked the box stays away. Posts that arrive meanwhile wait for their turn.

![The floating box in the game](images/ingame-floating-box.png)

| Command | What it does |
|---|---|
| `/lfb` | Open or close the window |
| `/lfb channel 1` | Start or stop scanning a channel |
| `/lfb clear` | Empty the list |
| `/lfb reset` | Put the window, floating box and minimap button back |

The first picture is drawn from the addon's code with made-up players. The other two are screenshots from the game, taken with version 1.12.

This is an unofficial, fan-made addon. It is not affiliated with Warmane or Blizzard Entertainment.
