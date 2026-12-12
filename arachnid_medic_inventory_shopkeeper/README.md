# Arachnid Medic / Inventory / Shopkeeper

RedM resource for Red Dead Redemption 2, VORP Core, VORP Inventory, and oxmysql. The interface is styled for 1899 and includes a separate equipment inventory, medical system, medic dispatch desk, independent trading screen, shopkeeper management, and prop storage.

## Step-by-step installation

1. **Install the dependencies.** Your server must already have `oxmysql`, `vorp_core`, and `vorp_inventory` installed and working. Firearm trades also need the VORP Inventory weapon exports listed under [Requirements and compatibility](#requirements-and-compatibility).
2. **Download and install this resource.** Copy the `arachnid_medic_inventory_shopkeeper` folder into a server resource folder, such as `resources/[VORP]/`. Do not rename the folder unless you also change the VORP Stores integration and export calls.
3. **Add the start order.** Put this in `server.cfg` after the dependencies:

   ```cfg
   ensure oxmysql
   ensure vorp_core
   ensure vorp_inventory
   ensure arachnid_medic_inventory_shopkeeper
   ```

4. **Add the example items to VORP.** Run [`sql/items.sql`](sql/items.sql) once if its schema matches your VORP `items` table. Otherwise, create those item names in your normal item manager. Add any custom item names there too. The resource creates its medical, storage, drop, shop, till, and ledger tables through oxmysql when it starts.
5. **Set the main options in `config.lua`.** Start with `Config.OpenCommand`, `Config.OpenKey`, and `Config.BaseWeightLimitKg`. Match the weight limit to VORP Inventory. Then set job names, coordinates, commands, and item names to the values used by your server.
6. **Configure the features you plan to use.** Follow [Configure each system](#configure-each-system) below. You can start with the inventory and turn on the medic desk, shops, storage, and image catalog as each one is ready.
7. **Connect VORP Stores if you want the custom shop screen.** Follow [Connect VORP Stores](#connect-vorp-stores). Store menus remain a separate screen from the personal inventory.
8. **Restart the resource and check it in game.** Use `/fieldkit` or the configured key. Test with a character that has the matching VORP items and job. Check the server console for missing dependencies or export errors.

## Configure each system

All options live in `config.lua`. Values are server-side resource settings; players cannot change server jobs, item definitions, prices, image mappings, or permissions from the UI.

### Personal inventory and item layout

- `Config.Containers` sets the carried goods and coat pocket grid sizes.
- `Config.Items` defines item labels, sizes, weights, preferred containers, equipment slots, item shapes, medical effects, storage capacity, and optional images.
- `Config.Weapons` defines weapon labels, footprints, weights, shapes, and optional images. VORP owns the firearm loadout.
- `Config.EquipmentSlots` controls equipment labels and their column/row in the traveler panel. `Config.EquipmentGrid` sets the panel dimensions.
- `Config.QuickSlotCount` sets the number of quick-use slots.
- `Config.OpenCommand` and `Config.OpenKey` set the open command and key. Change the key if VORP Inventory already binds it.

An item that is missing from `Config.Items` still appears as a 1×1 supply and can use an automatically named PNG image. Add a definition to customize it.

### Item and weapon PNGs — server-owner managed

Only the server owner or the person with server resource-file access can add or map images. Players have no image upload control. Keep images inside the resource so clients receive the same approved art.

1. Make a transparent-background PNG, preferably square or portrait, and keep it reasonably small (for example, 256×256).
2. Put item PNGs in `html/images/items/`. Put firearm PNGs in `html/images/weapons/`.
3. Name the PNG after the exact VORP item name in lowercase. For example, `rolled_bandage` becomes `html/images/items/rolled_bandage.png`; `WEAPON_REVOLVER_CATTLEMAN` becomes `html/images/weapons/weapon_revolver_cattleman.png`.
4. Leave `Config.Images.AutoByName = true` to use that naming rule. The UI automatically displays a configured image in the carried inventory, equipped slots, storage, shop catalog, player sell list, and shopkeeper stock list. If the PNG is missing, the item's shape illustration or label is used.
5. To use a different filename, set `image` in the item's `Config.Items` or `Config.Weapons` entry. Use a path relative to `html/`, such as:

   ```lua
   rolled_bandage = {
       label = 'Rolled Bandage', width = 1, height = 2, weight = 0.15,
       image = 'images/items/linen_dressing.png',
       preferred = 'pockets', kind = 'medical', shape = 'bandage',
       medical = { heal = 8, stopBleed = true }
   }
   ```

6. For a shop-specific picture, add `image = 'images/items/my_icon.png'` to that article in `Config.Shops[shopId].items`. This only changes the shop listing; the VORP inventory item still uses its `Config.Items` image.
7. `Config.Images.Enabled` disables all PNGs. `AutoByName` controls the automatic name lookup. `ItemDirectory` and `WeaponDirectory` change the automatic lookup folders. If you change the folders, add matching PNG globs to the `files` list in `fxmanifest.lua` so RedM downloads those files.
8. Restart the resource after adding or changing files. PNG paths must be local paths below `html/`; remote URLs and parent-directory paths are rejected.

### Weight and capacity

- `Config.BaseWeightLimitKg` should match VORP's carry limit.
- `Config.WeightDisplayUnit` and `Config.WeightDisplayFactor` set the displayed unit.
- `Config.WeightBands.WarnAtPercent` sets the green-to-yellow threshold; `ImmobileAtPercent` sets the red threshold. Red blocks walking and horse movement controls.
- Any equipped item can set `carryBonusKg` and `storage = { container, width, height, label }`. Move goods out before unequipping the storage gear.

VORP remains the authority for item ownership and its configured carry limit. The current VORP Inventory API does not expose a per-character weight-limit setter. If clothing capacity raises the UI limit, set VORP's global limit high enough for the largest loadout and use this resource's equipped limit for its own inventory moves.

Example capacity gear:

```lua
trail_coat = {
    label = 'Reinforced Trail Coat', width = 2, height = 2, weight = 2.0,
    slot = 'armor', kind = 'equipment', carryBonusKg = 3.0,
    storage = { container = 'trailCoatPockets', width = 4, height = 2, label = 'TRAIL COAT POCKETS' }
}
```

### Medicine and doctor dispatch

1. Set `Config.Medics.Jobs` to the exact lowercase VORP job names that may serve as medics.
2. Set the duty, desk, caller, and cancellation commands in `Config.Medics` if desired.
3. Define remedies in `Config.Items` with a `medical` table. Effects include `heal`, `stopBleed`, `clearFracture`, `clearPain`, and `clearInfection`.
4. Start your injury/death resources and this resource. A downed player uses `/calldoctor`. On-duty medics accept or dismiss requests from the **DOCTOR DESK** tab inside their field kit. Accepting adds a GPS route and marker to the medic's RDR2 world map. It does not add a map to this UI.
5. Use the **TOWN TRAVEL** list on the doctor desk to teleport to Van Horn, Annesburg, Valentine, Saint Denis, Rhodes, Strawberry, Armadillo, Tumbleweed, or Sisika Penitentiary. Only an authorized on-duty medic can request a trip, and the server only accepts destination IDs present in `config.lua`.
6. A medic can treat a downed patient using the medic's own configured remedy items, then revive separately.

`Config.Medics` controls call cooldown, expiry, treatment distance, job names, and revive defaults. `Config.Medics.Teleport` controls town travel: enable it, require the medic to be alive, allow or block travel while answering a patient, set a travel cooldown, set screen fade duration, and choose whether to bring the medic's horse. Each entry under `Destinations` configures the button label, region, `vector3` arrival point, and heading. Coordinates are starting points; adjust them for your server's map or custom interiors. Use the [RedM map coordinate picker](https://redm.fivemad.com/docs/tools/coords-picker) to tune arrival positions. `Config.BodyParts`, `Config.BleedTickSeconds`, and `Config.BleedDamage` tune injury behavior. The injury panel is this resource's medical state; connect combat damage to the provided injury exports if your damage script should create injuries.

### Shops, buying, and selling

1. Add a shop to `Config.Shops` with a unique ID, label, `vector3` coordinates, interaction radius, and `items` list.
2. Each shop article uses a VORP item name plus optional label, category, description, `buyPrice`, `sellPrice`, stock, and image. A missing `sellPrice` means the shop will not buy that item.
3. Set `Config.ShopCommand` and `Config.ShopMaxQuantity` as needed. `/arachnidtrade` opens only at a configured shop; scripts can call `exports.arachnid_medic_inventory_shopkeeper:OpenShop('shop_id')`.
4. The trade screen is independent of the person's inventory screen. Its vertical filter buttons sort the configured `arms`, `gear`, `medicine`, `provisions`, and `other` categories.
5. For VORP Stores, map each VORP store ID to the custom shop ID in `Config.VorpStoreMap`, then follow [Connect VORP Stores](#connect-vorp-stores).

`Config.Shopkeeper` sets permitted jobs/groups, stock limits, starting stock and till, restock price, and ledger size. Shop stock, prices, opening status, till, and ledger persist in MySQL after first setup.

### Chests, wagons, and saddlebags

- `Config.Storage` sets the fixed storage command, default sizes, weight, and interaction distance.
- Add static props or chest locations under `Config.Storage.Points`. Set a point's `scope` to `shared` or `character`, then optionally override its grid and weight.
- `Config.Storage.Saddlebags` sets saddlebag command, dimensions, weight, distance, and optional allowed horse models.
- A target script can call `exports.arachnid_medic_inventory_shopkeeper:OpenStorage('storage_id')` or `OpenSaddlebag(horseNetworkId)`. The resource checks proximity and character ownership.

Example fixed storage:

```lua
Config.Storage.Points = {
    valentine_depot = {
        label = 'DEPOT CHEST',
        coords = vector3(-324.0, 803.0, 116.9),
        radius = 2.0,
        scope = 'shared',
        width = 9,
        height = 7,
        maxWeightKg = 55.0
    }
}
```

### Player transfers and settings

- `Config.PlayerActions` controls item/currency give and drop, distance limits, pickup range, drop lifetime, and transfer quantity.
- Players right-click a carried item to give or drop it. The purse button handles cash, gold, and configured VORP currency. The server validates recipients and transfers.
- `Config.UI` controls the edition text, brand, default personal font/size, allowed size ranges, and the main palette. Players can adjust font and screen coverage with the gear icon; their preferences save locally.
- `Config.SaveIntervalSeconds` controls medical-state saves. Review all other command and distance values in `config.lua` before opening the resource to players.

## Connect VORP Stores

VORP Stores opens its own catalog in `vorp_stores/client/client.lua`. To route a mapped store into this separate trade screen, find the successful-distance branch inside `AddEventHandler("vorp_stores:Client:OpenShop", ...)` immediately before `__StoreInUse = storeId` and `OpenCategory(storeId)`. Replace those two lines with:

```lua
if exports.arachnid_medic_inventory_shopkeeper:OpenVorpStore(storeId) then
    return
end

__StoreInUse = storeId
OpenCategory(storeId)
```

Only stores in `Config.VorpStoreMap` are redirected. Copy their desired articles and current prices to `Config.Shops`; this UI trades against its own configured catalog and prices.

## Requirements and compatibility

- RedM FXServer, `vorp_core`, `vorp_inventory`, and `oxmysql`.
- VORP Inventory item add/remove/capacity exports for item trades and storage transfers.
- Firearm transfer/pickup uses VORP Inventory's `giveWeapon`, `subWeapon`, `deleteWeapon`, `createWeapon`, and `canCarryWeapons` exports.
- The server's death resource must update VORP's dead state for the `/calldoctor` server check to recognize a downed caller.

## Medical exports

```lua
exports.arachnid_medic_inventory_shopkeeper:ApplyInjury(playerId, 'rightLeg', 20, {
    bleed = true,
    pain = true
})

local condition = exports.arachnid_medic_inventory_shopkeeper:GetMedicalState(playerId)

exports.arachnid_medic_inventory_shopkeeper:HealInjury(playerId, 'thorax', 15, {
    bleed = true
})
```

Valid body-part IDs are `head`, `thorax`, `abdomen`, `leftArm`, `rightArm`, `leftLeg`, and `rightLeg`. These exports are server-side and should be called only by trusted resources.

## Troubleshooting

- **Inventory opens alongside VORP's:** change `Config.OpenKey` or unbind VORP Inventory's matching key.
- **PNG does not display:** check the lowercase filename, `.png` extension, path under `html/`, `Config.Images.Enabled`, and the `files` list in `fxmanifest.lua`; then restart the resource and reconnect the client.
- **Shop interaction opens VORP's old screen:** confirm the VORP Stores hook and `Config.VorpStoreMap` entry, and ensure the custom shop coordinates/radius match.
- **A remedy is not usable:** verify the item exists in VORP, has a `Config.Items` entry with a `medical` effect, and can help the selected body part.
- **Weight differs from VORP:** check the configured base limit, display factor, item weights, and any external inventory scripts. VORP's own limit remains authoritative for external item grants.
- **No medic desk:** set the player's VORP job to an entry in `Config.Medics.Jobs`, then toggle duty with the configured command.

For changes, edit `config.lua`, keep a backup of your server's current VORP settings, and restart this resource. The sample names, coordinates, prices, weights, and jobs are intended as starting values; adjust them to your server.

