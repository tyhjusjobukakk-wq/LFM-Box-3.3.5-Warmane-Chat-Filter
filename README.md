# LFM-Box 3.3.5 Warmane Chat Filter

A raid group finder for **World of Warcraft 3.3.5a** (Wrath of the Lich King).
LFM-Box reads LFM posts from chat and lists them in one window, one entry per player.

![The LFM-Box window](images/window.png)

## Download

Get the zip from the [latest release](../../releases/latest).

1. Unzip it into `World of Warcraft\Interface\AddOns`, so that you have `Interface\AddOns\LFMBox\LFMBox.toc`.
2. Restart the game, or type `/reload` if you are updating.

The folder is called `LFMBox`. Keep that name, or the game will not load the addon.

## What it does

- Finds raid posts such as "LFM ICC 25 need 2 healers" in `/yell` and in the numbered channels you pick.
- Keeps one entry per player. Spam does not add lines, and a changed post updates the entry.
- Removes a post 5 minutes after the player last repeated it.
- Shows the raid, gearscore, reserved items and wanted roles, with specs in class colors.
- Gives each raid its own tab.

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
- **Menu** has Clear, Reset and the list of channels to scan.
- **The minimap button** opens and closes the window. Drag it to move it.

While the window is closed, a small movable box shows each new or changed post for 10 seconds. Posts that arrive meanwhile wait for their turn.

![The floating box, with two posts taking turns](images/floating-box.png)

| Command | What it does |
|---|---|
| `/lfb` | Open or close the window |
| `/lfb channel 1` | Start or stop scanning a channel |
| `/lfb clear` | Empty the list |
| `/lfb reset` | Put the window, floating box and minimap button back |

The pictures are drawn from the addon's code with made-up players. They are not in-game screenshots.

This is an unofficial, fan-made addon. It is not affiliated with Warmane or Blizzard Entertainment.
