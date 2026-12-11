# Arachnid Medic/Inventory/Shopkeeper

A RedM NUI resource for VORP Core and VORP Inventory, branded Arachnid Medic/Inventory/Shopkeeper and dressed for the American frontier in 1899. It keeps the Tarkov-inspired equipment layout and 2D slot grid, with coat pockets, a cartridge bandolier, a canvas satchel, period-appropriate clothing and medical supplies, and persistent body-part injuries.

## Requirements

- RedM FXServer
- `vorp_core`
- `vorp_inventory` with item mutation/capacity exports and the weapon `giveWeapon`, `subWeapon`, `deleteWeapon`, `createWeapon`, and `canCarryWeapons` exports for firearm exchanges and pickups
- `oxmysql`

## Install

1. Copy this folder into your server resources, for example `resources/[VORP]/arachnid_medic_inventory_shopkeeper`.
2. Ensure `oxmysql`, `vorp_core`, and `vorp_inventory` start before `arachnid_medic_inventory_shopkeeper`:

   ```cfg
   ensure oxmysql
   ensure vorp_core
   ensure vorp_inventory
   ensure arachnid_medic_inventory_shopkeeper
   ```

3. Run `sql/items.sql` once to add the sample medical and gear items to a standard VORP `items` table. If your table uses a different schema, add the listed item names through your existing item-management process.
4. In `config.lua`, set `Config.BaseWeightLimitKg` to the carry limit used by your VORP characters. VORP remains authoritative for item ownership and weight checks when items enter or leave inventory. The display converts that limit to pounds for the period setting; change `Config.WeightDisplayUnit` and `Config.WeightDisplayFactor` if your server uses another convention. The custom UI also enforces item footprints, equipment slots, and container space during moves.
5. Restart the resource. It creates the medical, storage, world-drop, shop catalog, till, and ledger tables through oxmysql on startup.

Open with `/fieldkit` or the `I` key. If VORP already binds `I` to its inventory, change `Config.OpenKey` or move the VORP binding so the two interfaces do not open together.

## Doctor dispatch

- `/medicduty` toggles duty for the configured VORP jobs (`doctor` and `medic` by default).
- `/medicduty` reveals the **DOCTOR DESK** tab in the field kit for authorized medics. The desk is part of the medic's inventory menu; regular characters do not get the tab. `/medicmenu` opens that same field kit desk directly for an on-duty medic.
- Incoming calls can be accepted or dismissed from the desk. A medic can only claim one call at a time.
- A downed character can use `/calldoctor`. The request includes their name and coordinates, goes to every medic on duty, and expires after the configured timeout. `/canceldoctor` cancels an unclaimed request.
- Accepting a call places a doctor pin on the RDR2 world map and draws a RedM GPS route to the caller. The medic must reach the patient and choose **Treat Patient** to finish the call.
- A medic who has accepted a call can choose one of their own configured medical items, select a body area, and apply it while the patient is still down. The item is consumed from the medic's VORP inventory. **Revive Patient** is a separate action, so medics can stabilize the caller before bringing them back.
- Reviving checks VORP's dead state, then uses `Core.Player.Revive` and the optional `Core.Player.Heal` call. Remaining injuries stay recorded, so applied remedies matter after the patient gets back up. VORP Core documents both server functions and the `character.isdead` value in its [Core API reference](https://docs.vorp-core.com/api-reference/core).

Remedies are taken from `Config.Items` entries with a `medical` effect. Set `Config.Medics.DeadTreatDistance` to change how close the medic must be.

Change the allowed jobs, call cooldown, timeout, and treatment distance under `Config.Medics`. Duty and dispatch calls are kept in server memory; they clear when a medic disconnects or changes character. Your death resource must use VORP's dead state for `/calldoctor` to pass its server-side check.

## Shop trade screen

The resource includes a buy/sell interface and a sample Valentine general store catalog. A shop interaction opens this as a separate full-screen trade menu; the character inventory is not shown behind or beside it. The server checks the player's distance, configured catalog, available cash, carry capacity, and inventory quantities before a transaction. Purchases use VORP cash (currency type `0`); sales are available only for entries with a `sellPrice`. `/arachnidtrade` is a location-gated setup command and works only inside the configured shop radius.

The trade screen includes Tarkov-style vertical filter buttons for **All**, **Arms**, **Gear**, **Medicine**, **Provisions**, and **Other**. The trading-post catalog and your pack have independent filters; catalog categories are set in `Config.Shops` and owned-item categories come from the matching shop entry or `Config.Items` kind.

### Shopkeeper desk

- `/shopkeeper` opens a separate management screen at the nearest configured store. The default allowed jobs are `shopkeeper` and `storekeeper`; set `Config.Shopkeeper.Jobs`, `Groups`, or a shop-specific `keeperJobs` table to match your server.
- Authorized shopkeepers can set shelf counts, order restocks, change sale and buy-back prices, close or reopen the post, and review the sales ledger. The customer trade screen also shows a **KEEPER DESK** button for authorized jobs.
- Shelf stock, prices, opening status, till balance, and the ledger persist in MySQL. The first visit seeds configured prices and `DefaultStock` (25 by default), and starts the till at `$500` by default. Existing database values remain in effect after restarts.
- Restocks are paid from the shop till at `RestockCostFactor` (35% by default) of the customer sale price. Customer purchases add money to the till; customer sales are limited by the till balance. The ledger records purchases, sales, restocks, shelf adjustments, and price changes.
- Each trading post needs a matching entry in `Config.Shops` and the VORP Stores map. Copy your desired item catalog into the config; the custom stock and price tables seed from that config the first time, then keep their own persistent balances.

### Chests, wagons, and saddlebags

The storage screen moves regular VORP items between the player's pack and an oxmysql-backed container. Storage weight and grid space are checked before a transfer; VORP still checks carry capacity when items are withdrawn. Saddlebags are private to the current character.

Add fixed chest, wagon, or other prop interaction points under `Config.Storage.Points`. The resource draws an **E** prompt at each configured coordinate; choose `scope = 'shared'` for one shared container or `scope = 'character'` for a private container. Example:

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

Set the coordinates to your prop's interaction point. A target resource can instead call `exports.arachnid_medic_inventory_shopkeeper:OpenStorage('valentine_depot')`; the server checks the player against that configured point. Call `exports.arachnid_medic_inventory_shopkeeper:OpenSaddlebag(horseNetworkId)` from your horse interaction after it has checked horse ownership. `/saddlebags` opens the current mounted horse's personal bag. If `AllowedModels` is populated, it must include the model names your horse resource uses.

### Connect VORP Stores

VORP Stores' current client open event performs its own `OpenCategory` call. To switch that interaction to this interface, edit `vorp_stores/client/client.lua`. Inside its existing `AddEventHandler("vorp_stores:Client:OpenShop", ...)`, find the successful-distance branch immediately before `__StoreInUse = storeId` and `OpenCategory(storeId)`. Replace those two lines with:

```lua
if exports.arachnid_medic_inventory_shopkeeper:OpenVorpStore(storeId) then
    return
end

__StoreInUse = storeId
OpenCategory(storeId)
```

Map VORP store IDs to custom shop IDs in `Config.VorpStoreMap`; the sample maps `Valentine` to `valentine_general`. Their coordinates must also fit the matching entry's `radius` in `Config.Shops`. This hook replaces the VORP Stores menu for mapped shops. The custom interface uses its own configured item list, prices, and cash trades, so copy the desired VORP catalog into `Config.Shops` and keep those prices current. Unmapped VORP shops continue to use their regular VORP menu. VORP Inventory's current API documents the item add/remove and carry-capacity exports this screen calls in its [inventory API reference](https://docs.vorp-core.com/api-reference/inventory).

## Inventory behavior

- VORP Inventory remains the item database and weight authority.
- Right-click a carried item to give it to a player within 3 meters or drop it nearby. Dropped goods, including firearms, are stored as world pickups and can be collected with **E**; pickup distance and lifetime are configurable.
- Use the **$** purse button to give or drop cash, gold, or trade tokens. Nearby-player selection, currency balances, VORP item capacity, and drop pickup distance are validated server-side.
- Configure player trades and ground drops under `Config.PlayerActions` in `config.lua`.
- Grid coordinates and rotation are saved in each VORP item’s `frontier_layout` metadata. VORP weapon layouts are saved by character and weapon ID in this resource’s medical state record.
- The carried grid is 12×9. Coat pockets are always available at 4×1. Configured clothing and gear can unlock extra grids and add to the carry limit. The sample wool duster adds a 4×2 pocket grid and 2.5 kg; the canvas vest adds a 3×2 pocket grid and 1.5 kg. The satchel and bandolier also add their configured storage grids and carry bonuses.
- Drag items between grids or onto an equipment slot. Press `R` before dropping to rotate an item.
- Use **Organize** above the carried goods grid to repack items into their preferred containers while keeping equipped gear in place.
- The quick-use strip can be assigned by dragging a medical item onto a numbered slot.
- VORP retains firearm ownership and equip behavior; its weapons appear as sized, illustrated pieces in the field kit and contribute to displayed carry weight. Weapon pieces can be moved and rotated in the grid without changing the VORP loadout.

The weight bar is green through 85%, yellow above 85%, and red at or beyond the equipped carry limit. Red disables walking, running, and horse movement inputs until the player gets back under the limit. The server refreshes the displayed weight every 10 seconds so changes from other inventory resources are reflected.

Use the gear icon to set the interface typeface, letter size, and screen coverage. Preferences are stored in the player's local resource KVP.

### Clothing capacity and server setup

Clothing and gear capacity is data-driven in `Config.Items`. Any equipped entry can set `carryBonusKg` and `storage = { container, width, height, label }`. Its extra grid appears while equipped. Move all goods out of that grid before taking the garment or pack off. Add the item to your VORP item table as usual, then customize its slot, grid dimensions, weight bonus, and label in this config. For example:

```lua
custom_coat = {
    label = 'Reinforced Trail Coat', width = 2, height = 2, weight = 2.0,
    slot = 'armor', kind = 'equipment', carryBonusKg = 3.0,
    storage = { container = 'trailCoatPockets', width = 4, height = 2, label = 'TRAIL COAT POCKETS' }
}
```

Set `Config.BaseWeightLimitKg` to the normal VORP limit. VORP's own carry check remains authoritative when other resources add items, and current VORP inventory APIs do not expose a per-character weight-limit setter. If players need to receive items above the base limit while wearing capacity gear, raise the VORP-wide limit to the largest equipped limit your gear can grant; this resource then enforces the currently worn limit on field-kit item moves and applies the red immobility band at that live limit. Other inventory-adding resources should also check the current gear limit if you want them to block external additions above it.

The sample items are rolled bandages, a surgeon's case, a wooden splint, laudanum tincture, carbolic antiseptic, hardtack, a canteen, revolver cartridges, a canvas satchel, a leather bandolier, and period clothing. `Config.Weapons` assigns distinct footprints and silhouettes to VORP revolvers, repeaters, rifles, shotguns, bows, and knives. Add or edit entries in `Config.Items` to define item footprints, `shape` artwork, preferred containers, equipment slots, storage sizes, weights for items missing database weight, and medical effects. Unknown VORP items default to a 1×1 footprint.

## Medical behavior

Medical records are stored by VORP character ID in MySQL. Each character has seven body-part health values, bleeding, broken-limb, pain, and infection flags. Bleeding reduces the affected part's health on a timer. Period medical supplies are consumed through VORP Inventory only when their configured effect can help the selected body part.

The medical panel is a separate injury model. It does not replace VORP's native player health, death, or revive flow. Connect your combat or damage resource with the server exports below to apply injuries from gameplay.

Bleeding applies periodic body-part damage. Fracture, pain, and infection are tracked and treatable flags; movement and VORP core health are not changed by those flags unless another resource reads the medical state and applies its own effects.

```lua
-- Apply 20 damage to a character's right leg and mark it bleeding and painful.
exports.arachnid_medic_inventory_shopkeeper:ApplyInjury(playerId, 'rightLeg', 20, {
    bleed = true,
    pain = true
})

-- Read the loaded character's saved body-part condition.
local medicalState = exports.arachnid_medic_inventory_shopkeeper:GetMedicalState(playerId)

-- Heal 15 thorax health and clear bleeding.
exports.arachnid_medic_inventory_shopkeeper:HealInjury(playerId, 'thorax', 15, {
    bleed = true
})
```

The exports are server-side and should be called by trusted resources. Valid body-part IDs are `head`, `thorax`, `abdomen`, `leftArm`, `rightArm`, `leftLeg`, and `rightLeg`.

## Configuration

Edit `config.lua` for the command/key, weight thresholds and display units, body parts and treatment items, medic jobs and call timing, equipment slots, item footprints and gear capacity, storage points and horse rules, shop catalog/prices, shopkeeper jobs, and save timing. The defaults are sample values for a VORP server; replace job names, coordinates, store IDs, allowed horse models, and item names to match the resources on your server.
