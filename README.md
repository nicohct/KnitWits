# 🧶 Knit Wits

**A guild crafting directory for World of Warcraft: Forever.**
See who in your guild has each profession, browse every recipe like the auction house, and find out who can craft what, with the materials you need.

*[Leer en español](#español)*

![Recipe catalog with detail pane](docs/screenshots/catalog.png)

---

## Features

- **Guild directory.** Every member with their professions, online members first. It also lists members without the addon, using the game's guild profession list.
- **Member recipes.** Click a member to see everything they can craft. Use **My recipes** to see your own list the way the guild sees it.
- **Recipe catalog.** **All recipes** shows the full catalog of each profession, including recipes that nobody in the guild knows yet.
  - An auction-house style filter by item type and subtype, plus an "Only known in the guild" option.
  - Item level and required level columns, with names in their quality color.
  - Click a column title to sort.

  ![Auction-house style type filter](docs/screenshots/filter.png)
- **Detail pane.** Shows who can craft the selected item (online first) and its materials, with how many of each you already carry. It has buttons to whisper the crafter or link the item.
- **Works with the auction house.**
  - Shift-click a material or item to put it in the auction house search, the same as from your bags.
  - If you use [Auctionator](https://www.curseforge.com/wow/addons/auctionator), the **Search missing in AH** button searches every material you are missing at once.
- **Dressing room.** Ctrl-click any equippable item to see how it looks on your character.
- **Tooltips.** Any item tooltip shows **Guild crafters** and the materials needed.
- **Resizable window**, a minimap button and the addon compartment entry.
- **English and Spanish**, chosen automatically from your game client.

| Guild directory | Your own recipes |
|---|---|
| ![Guild members and their professions](docs/screenshots/members.png) | ![Your own recipe list](docs/screenshots/my-recipes.png) |

*Screenshots are illustrative mockups of the addon's window. All character names are made up.*

## Installation

1. Download the latest version with **Code → Download ZIP** (or from Releases, once there are some).
2. Unzip it and rename the folder to `KnitWits` (GitHub names it `KnitWits-main`).
3. Copy it into `World of Warcraft\_forever_\Interface\AddOns\`.
4. Restart the game or type `/reload`.

Requires the WoW Forever client (1.60.1, Interface 16001). Auctionator is optional.

## Usage

| Command | What it does |
|---|---|
| `/kn` | Opens or closes the directory (you can also use the minimap button) |
| `/kn scan` | Re-reads your professions |
| `/kn sync` | Asks the guild for fresh data |
| `/kn status` | Shows how many members, addon users and recipes are known |
| `/kn resetpos` | Moves the window back to the center |

`/knitwits` works too.

**Getting your recipes in:** open each of your profession windows once. Knit Wits reads your recipes, their materials and the profession's full catalog, then shares them with the guild.

**Members without the addon:** right-click them to write a whisper asking for their profession link. When you click a guild member's profession link, Knit Wits saves their recipes, so they show up in searches even if that person doesn't use the addon.

## How it shares data

- It shares only professions, recipes and recipe materials, and only with your guild, through the game's hidden addon channel.
- Your alts are grouped with a random id. No BattleTag or account data is shared.
- It is built for big guilds (hundreds of characters with alts):
  - Startup is staggered, so not everyone sends at once.
  - Members swap short summaries and send only what changed.
  - Messages are queued under the game's rate limit.
  - Nothing is sent during combat or encounters.
- Members who leave the guild, or who haven't logged in for 60 days, are removed.

## Blizzard policy

Knit Wits uses only the official addon API. It reads game data, shows it and shares it through addon messages. It does not automate any action: whispers, links and auction house searches only happen when you click.

## Known limitations

- The WoW Forever server doesn't share profession levels in the guild list, and it doesn't let you open other members' recipes from the guild window. Members without the addon show their professions but not their levels.
- The game only gives recipe materials while a profession window is open, so materials appear once someone has opened that profession.

## Roadmap

- Guild crafting order board (open, accepted, ready, delivered).
- Material cost estimates through Auctionator.
- Optional guild bank storage for reagents, toggled by officers.

## Contributing

Issues and pull requests are welcome. If you report a bug, include your game language and the steps to reproduce it.

## License

[MIT](LICENSE)

---

## Español

**Directorio de profesiones de la guild para World of Warcraft: Forever.**
Muestra quién de la guild tiene cada profesión, te deja recorrer todas las recetas como en la casa de subastas y te dice quién puede fabricar cada cosa y con qué materiales.

### Funciones

- **Directorio de la guild:** cada miembro con sus profesiones, primero los conectados. También aparecen los que no tienen el addon.
- **Recetas de cada miembro:** haz clic en un miembro para ver su lista. Con **Mis recetas** ves la tuya tal como la ve la guild.
- **Catálogo de recetas** (botón **Todas las recetas**):
  - Filtro estilo casa de subastas por tipo y subtipo, y la opción "Solo conocidas en la guild".
  - Columnas de nivel de objeto y nivel requerido.
  - Clic en el título de una columna para ordenar.
- **Panel de detalle:** quién lo fabrica, sus materiales y cuántos tienes. Tiene botones para susurrar al fabricante o enlazar el ítem.
- **Casa de subastas:**
  - Mayús-clic en un material lo pone en el buscador.
  - Con Auctionator, el botón **Buscar faltantes** busca de una vez todos los materiales que te faltan.
- **Probador:** Control-clic en un ítem equipable para ver cómo se vería puesto.
- **Tooltips** con los fabricantes de la guild y los materiales.
- Inglés y español según el idioma del juego.

### Instalación

1. Descarga el ZIP con **Code → Download ZIP**.
2. Descomprímelo y cambia el nombre de la carpeta a `KnitWits`.
3. Cópiala en `World of Warcraft\_forever_\Interface\AddOns\`.
4. Reinicia el juego o escribe `/reload`.

### Uso

- `/kn`: abre o cierra la ventana.
- `/kn scan`: vuelve a leer tus profesiones.
- `/kn sync`: pide datos frescos a la guild.
- `/kn status`: muestra cuántos miembros, usuarios del addon y recetas se conocen.
- `/kn resetpos`: devuelve la ventana al centro.

Abre una vez la ventana de cada una de tus profesiones para que tus recetas y sus materiales se compartan con la guild.

### Normas de Blizzard

Solo usa la API oficial de addons. Lee datos, los muestra y los comparte por mensajes de addon. No automatiza nada: susurros, enlaces y búsquedas ocurren solo cuando haces clic.
