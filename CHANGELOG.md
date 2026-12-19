# Changelog

## 0.1.9
- The recipe catalog is the main view: every recipe in the game, each with who in the guild can craft it, or "Nobody in the guild can craft this".
- Bundled catalog (Data.lua) with Blacksmithing, Cooking, First Aid and Mining, with materials, read from the Forever client. Built with tools/catalog.py.
- Fixed: Mining stored Blacksmithing recipes.

## 0.1.8
- Ctrl-click an item (list, detail pane or materials) to preview it in the dressing room.

## 0.1.7
- Auction-house style catalog filter: item type, subtype and "Only known in the guild".
- Item level and required level columns; names in quality color.
- Click a column title to sort.

## 0.1.6
- Recipe materials are cached when a profession is opened and shared inside the catalog (protocol 2).

## 0.1.5
- Shift-click materials to search them in the auction house; "Search missing in AH" via Auctionator.
- Item names are cached (fixes names flickering to numbers).

## 0.1.4
- Detail pane with crafters and materials; shared catalog of every recipe per profession.

## 0.1.3
- Member recipe lists and "My recipes".

## 0.1.2
- Whisper template to ask for a profession link; clicking a guild member's profession link saves their recipes.

## 0.1.1
- Fixes for WoW Forever names with surnames; members are remembered while offline; resizable window.

## 0.1.0
- First version: guild directory, recipe search, tooltips, addon-channel sync.
