<div align="center">

# Lootbox

**Master loot that hands itself out, using your own filters.**

A World of Warcraft addon for Wrath of the Lich King (3.3.5a)

[Features](#features) • [Installation](#installation) • [Getting started](#getting-started) • [How loot is handled](#how-loot-is-handled) • [Commands](#commands)

</div>

Being master looter means clicking through the same choices on every corpse. Lootbox lets you decide once who gets what: open a corpse and each item goes to the right player.

## Features

- **Filters** by item quality, bind on equip or use, unique, or specific items, each with its own recipient
- **Auto loot** as soon as you open a corpse, which you can switch off at any time
- **Loot history** of what went to whom, including hand-outs you make manually
- **Export and import** to share filters with another player as a string of text
- **Self-cleaning assignments**: when someone leaves the group, their items come back to you
- **Fits your UI**: looks like the game's own panels, with a skin for ElvUI if you use it

## Installation

1. Download or clone this repository.
2. Put the folder in your game directory as `Interface/AddOns/Lootbox`. The folder must be named `Lootbox`.
3. Restart the game, and check that **Lootbox** is enabled under **AddOns** on the character selection screen.

## Getting started

1. Type `/lb` or click the bag button on the minimap.
2. Open the **Filters** tab on the right side of the window, then click **Edit** and **Add**.
3. Name the filter and choose what it matches. To add a specific item, drag it onto the **+** slot, or click the slot and shift-click the item or type its ID.
4. Pick a recipient under **Give to**: yourself, a group member, or **Leave on corpse**.
5. Set **Everything else goes to** for items no filter matches. By default they go to you.
6. As master looter, open a corpse.

For example:

| Filter     | Matches                       | Goes to         |
| ---------- | ----------------------------- | --------------- |
| Shards     | a list of crafting materials  | your enchanter  |
| BoEs       | epic items that bind on equip or use | your guild bank |
| Vendor junk | a list of items nobody wants  | Leave on corpse |

> [!TIP]
> Filters are checked from top to bottom and the first match wins, so put the specific ones first. Use the arrows in edit mode to reorder them.

## How loot is handled

A filter matches an item that is on its list, **or** that fits its rule. The rule combines the ticked qualities with the **bind on equip or use** and **unique** conditions.

Some loot can't be handed out through master loot, or shouldn't be:

| Loot | What happens |
| ---- | ------------ |
| Coins | Looted as usual |
| Emblems | You loot your own |
| Items below the loot threshold, or in chests and on skinned corpses with nobody to pick | You take them, unless a filter assigns them to someone else or they are set to stay |
| Unique items you already have the maximum of | Left on the corpse |
| Items whose recipient can't receive them | Left on the corpse |

Lootbox says in chat what it gave out, and why it left something behind.

> [!NOTE]
> Auto loot only acts while you are the master looter. It can only check your own bags for unique items, so if another player already has one, the item stays on the corpse and you get a message.

## Commands

`/lootbox` and `/lb` are interchangeable.

| Command       | Action                                  |
| ------------- | --------------------------------------- |
| `/lb`         | Open or close the window                |
| `/lb loot`    | Hand out the loot on the open corpse    |
| `/lb on`      | Turn auto loot on                       |
| `/lb off`     | Turn auto loot off                      |
| `/lb minimap` | Show the minimap button again           |

Drag the minimap button to move it, or middle-click to hide it.

## Sharing filters

In the **Filters** tab, **Export** gives you a string to copy and **Import** reads one back. Recipients are not included, since they belong to your raid: after an import, everything goes to the master looter until you pick new ones.

> [!IMPORTANT]
> Importing replaces your current filters. Lootbox asks for confirmation first.

## Saved data

Filters and settings are shared by all characters on your account. Loot history is kept per character, holds the last 200 hand-outs, survives `/reload`, and starts over when you join your next group.

## Development

The addon is plain Lua with no build step. A self-check covers loot routing, filter import and export, group changes and history, and runs outside the game:

```sh
lua5.1 test.lua
```

| File          | Contents                                  |
| ------------- | ----------------------------------------- |
| `Lootbox.lua` | Filter matching, looting, history, events |
| `UI.lua`      | The main window                           |
| `Dialogs.lua` | Popups                                    |
| `Share.lua`   | Export and import                         |
| `Minimap.lua` | Minimap button                            |
| `Skin.lua`    | ElvUI skin                                |
