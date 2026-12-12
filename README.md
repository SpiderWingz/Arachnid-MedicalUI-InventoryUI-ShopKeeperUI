# Arachnid Medic / Inventory / Shopkeeper

An 1899 themed RedM resource for VORP Core, VORP Inventory, and oxmysql. It contains a grid-based personal inventory, weight and equipment storage, medical injuries and supplies, medic call dispatch and town travel, an independent buy/sell screen, shopkeeper stock and ledger tools, and chest/saddlebag storage.

## Install it

1. Download this repository or the [installable ZIP](releases/arachnid_medic_inventory_shopkeeper.zip).
2. Copy the `arachnid_medic_inventory_shopkeeper` folder into your server's `resources` directory.
3. Check that `oxmysql`, `vorp_core`, and `vorp_inventory` work on your server.
4. Add these lines to `server.cfg`, after the dependencies:

   ```cfg
   ensure oxmysql
   ensure vorp_core
   ensure vorp_inventory
   ensure arachnid_medic_inventory_shopkeeper
   ```

5. Open [`config.lua`](arachnid_medic_inventory_shopkeeper/config.lua). Set the inventory key and weight, VORP job names, store coordinates, item names, and commands to match your server.
6. Run [`sql/items.sql`](arachnid_medic_inventory_shopkeeper/sql/items.sql) once if it matches your VORP item table. The resource creates its own additional MySQL tables when it starts.
7. Restart the resource, then use `/fieldkit` or the configured key in game.

## Configure the whole resource

The [step-by-step server setup and configuration guide](arachnid_medic_inventory_shopkeeper/README.md) covers every system: inventory sizes and weight, item definitions and PNG images, medical supplies and medic jobs, doctor dispatch, shop catalogs and VORP Stores, shopkeeper permissions, chest/saddlebag storage, player give/drop actions, UI settings, and troubleshooting.

PNG item artwork is controlled by the server owner through `config.lua` and resource files. Players cannot upload images from in game. Put item PNGs in `html/images/items/` and weapon PNGs in `html/images/weapons/`; matching lowercase filenames are picked up automatically.

When a medic accepts a doctor call, the GPS marker and route appear on the RDR2 in-game map. The custom interface has no separate map panel.

