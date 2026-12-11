# Arachnid Medic/Inventory/Shopkeeper

A RedM resource for Red Dead Redemption 2 built for VORP Core, VORP Inventory, and oxmysql.

It includes the 1899 equipment and grid inventory, carry-weight bands, injury and treatment system, `/calldoctor` dispatch, medic-only treatment desk, separate VORP Stores trade screen, shopkeeper stock and ledger tools, and chest, wagon, and saddlebag storage.

## Download

- Installable archive: [arachnid_medic_inventory_shopkeeper.zip](releases/arachnid_medic_inventory_shopkeeper.zip)
- Resource source and setup guide: [arachnid_medic_inventory_shopkeeper](arachnid_medic_inventory_shopkeeper/README.md)

Copy the resource folder into your server resources and add `ensure arachnid_medic_inventory_shopkeeper` after oxmysql, vorp_core, and vorp_inventory in your server config.

When a medic accepts a call, the patient pin and GPS route appear on the RDR2 in-game map. The medic desk does not contain a map panel.