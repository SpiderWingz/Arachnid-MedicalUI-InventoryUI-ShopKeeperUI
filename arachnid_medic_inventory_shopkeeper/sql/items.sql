-- Optional seed for the standard VORP `items` table.
-- INSERT IGNORE leaves existing item definitions untouched.
INSERT IGNORE INTO `items` (`item`, `label`, `limit`, `can_remove`, `type`, `usable`, `desc`, `weight`) VALUES
('rolled_bandage', 'Rolled Bandage', 20, 1, 'item_standard', 0, 'Clean linen for binding a wound.', 0.15),
('surgeon_case', 'Surgeon''s Case', 5, 1, 'item_standard', 0, 'A leather case of field medical supplies.', 0.65),
('wooden_splint', 'Wooden Splint', 10, 1, 'item_standard', 0, 'A wooden support for a broken limb.', 0.30),
('laudanum_tincture', 'Laudanum Tincture', 10, 1, 'item_standard', 0, 'A small bottle of laudanum for pain.', 0.18),
('carbolic_antiseptic', 'Carbolic Antiseptic', 10, 1, 'item_standard', 0, 'A bottle of carbolic solution for cleaning wounds.', 0.25),
('hardtack', 'Hardtack', 20, 1, 'item_standard', 0, 'A dry biscuit made for a long journey.', 0.40),
('canteen', 'Canteen', 10, 1, 'item_standard', 0, 'A filled metal canteen.', 0.70),
('revolver_cartridges', 'Revolver Cartridges', 100, 1, 'item_standard', 0, 'A paper box of revolver cartridges.', 0.35),
('canvas_satchel', 'Canvas Satchel', 1, 1, 'item_standard', 0, 'A roomy canvas bag for provisions and personal effects.', 1.40),
('leather_bandolier', 'Leather Bandolier', 1, 1, 'item_standard', 0, 'A leather cartridge belt worn across the chest.', 1.10),
('leather_holster', 'Leather Holster', 1, 1, 'item_standard', 0, 'A belt holster for a sidearm.', 0.55),
('wool_hat', 'Wool Hat', 1, 1, 'item_standard', 0, 'A well-worn wool hat.', 0.30),
('cotton_bandana', 'Cotton Bandana', 1, 1, 'item_standard', 0, 'A cotton bandana for dust and cold.', 0.12),
('wool_duster', 'Wool Duster', 1, 1, 'item_standard', 0, 'A long wool traveling coat.', 1.60),
('canvas_vest', 'Canvas Vest', 1, 1, 'item_standard', 0, 'A plain canvas waistcoat.', 0.80),
('spectacles', 'Wire-Rim Spectacles', 1, 1, 'item_standard', 0, 'A pair of wire-rim spectacles.', 0.08);
