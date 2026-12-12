# Meridia on Roblox

A Roblox version of Meridia: the planet view with every city, 77 farms, ranches, mines and factories, a warehouse, a market and saving. The game data (goods, prices, recipes, cities) comes straight from `index.html` through `tools/export_data.js`, so prices match the web game.

## Open it in Roblox Studio
1. Download `Meridia.rbxlx` and double-click it (or File > Open in Studio).
2. Press **Play**. The planet view opens; drag to spin, scroll or pinch to zoom, tap a gold dot to pick a city.
3. To save progress in Studio: Game Settings > Security > turn on **Enable Studio Access to API Services** (only after publishing once).

## Publish to Roblox
File > Publish to Roblox, pick a name, then set the game to Public in Creator Hub when you're ready.

## One-time setup
- **Earth picture:** Studio > View > Asset Manager > Import `earth.jpg`. Right-click it > Copy Asset ID, then paste it into `ReplicatedStorage.Shared.Config` → `EarthTexture = "rbxassetid://…"`.
- **Your dev import:** `Config.DevUsernames` already lists `Vanzmtl` (add user ids to `DevUserIds` if you rename the account). Then an **Import** tab shows on your phone only. In the web game's Dev tab press **Copy save for Roblox** and paste the code there. Cash, businesses and stock come over; other systems stay on the web save.
- **Item models (optional):** import the `.glb` files from `meridia models` (Studio > 3D Importer), name each model by its key (`cattle`, `oil`…) and put them in a folder `ReplicatedStorage.ItemModels`. They then show in the Market.

## How it plays
- Every game day (60 s, `Config.DaySeconds`) each business uses its inputs from your warehouse, makes its outputs and charges upkeep.
- Factories with missing inputs run part-way. Buy inputs in Market > Buy inputs, or build the farms that make them.
- Mines need the city's deposit; without it they run at half speed.
- Sell stock by hand or switch on Auto-sell per good.

## For developers
- `src/` holds the Luau code; `default.project.json` is a Rojo project. Rebuild the place with `rojo build -o Meridia.rbxlx`.
- Rerun `node tools/export_data.js` after changing goods, businesses or cities in the web game.
