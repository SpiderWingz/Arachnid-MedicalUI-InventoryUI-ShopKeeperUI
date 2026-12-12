Config = {}

Config.OpenCommand = 'fieldkit'
Config.OpenKey = 'I'
Config.Title = 'ARACHNID MEDIC / INVENTORY / SHOPKEEPER'

-- Item PNGs are installed by the server owner in html/images/items or html/images/weapons.
-- With AutoByName enabled, an item named rolled_bandage uses
-- html/images/items/rolled_bandage.png; a weapon uses its lower-case weapon name.
-- Set image = 'images/items/my_custom_icon.png' in a Config.Items entry to override it.
-- Clients cannot upload or register images in game. PNGs must be included by fxmanifest.lua.
Config.Images = {
    Enabled = true,
    AutoByName = true,
    ItemDirectory = 'images/items',
    WeaponDirectory = 'images/weapons'
}

-- Default look and personal accessibility settings. Each player can still change font and
-- screen size from the gear menu; these defaults and limits are controlled by the server.
Config.UI = {
    Title = Config.Title,
    Brand = 'ARACHNID',
    Subtitle = 'FIELD KIT',
    Edition = 'WESTERN TERRITORY / 1899',
    DefaultFont = 'condensed', -- condensed, serif, mono
    DefaultFontScale = 1.0,
    MinFontScale = 0.85,
    MaxFontScale = 1.2,
    DefaultScreenScale = 1.0,
    MinScreenScale = 0.70,
    MaxScreenScale = 1.0,
    Theme = {
        ink = '#ded3bd',
        muted = '#897d68',
        faint = '#514438',
        accent = '#b98b4e',
        accentBright = '#dfb875',
        green = '#9b9a6e',
        red = '#ad5845',
        blue = '#a88c66',
        panel = 'rgba(25, 18, 13, .95)',
        line = 'rgba(195, 153, 91, .27)'
    }
}

-- Match this to the carry limit configured in your VORP inventory.
-- VORP remains authoritative when items are added or removed.
Config.BaseWeightLimitKg = 35.0
Config.WeightDisplayUnit = 'LB'
Config.WeightDisplayFactor = 2.20462
Config.WeightBands = { WarnAtPercent = 85, ImmobileAtPercent = 100 }

-- Player trades and ground drops. VORP Inventory remains authoritative for item capacity.
Config.PlayerActions = {
    Enabled = true,
    MaxGiveDistance = 3.0,
    DropPickupDistance = 1.8,
    DropVisibleDistance = 14.0,
    DropLifetimeMinutes = 60,
    MaxTransferAmount = 10000
}

-- Prop stashes use the UI in this resource and persist independently of VORP item layouts.
-- Add coordinates for fixed chests/wagons here, or call the OpenStorage export from a target script.
Config.Storage = {
    Command = 'fieldstorage',
    Width = 9,
    Height = 7,
    MaxWeightKg = 55.0,
    InteractDistance = 2.0,
    Points = {},
    Saddlebags = { Enabled = true, Width = 8, Height = 5, MaxWeightKg = 25.0, Distance = 4.0, Command = 'saddlebags', AllowedModels = {} }
}

Config.BodyParts = {
    { id = 'head', label = 'HEAD' },
    { id = 'thorax', label = 'CHEST' },
    { id = 'abdomen', label = 'GUT' },
    { id = 'leftArm', label = 'LEFT ARM' },
    { id = 'rightArm', label = 'RIGHT ARM' },
    { id = 'leftLeg', label = 'LEFT LEG' },
    { id = 'rightLeg', label = 'RIGHT LEG' }
}

Config.EquipmentSlots = {
    { id = 'headwear', label = 'HEADWEAR', column = 1, row = 1 },
    { id = 'face', label = 'BANDANA', column = 2, row = 1 },
    { id = 'armor', label = 'COAT', column = 3, row = 1 },
    { id = 'vest', label = 'VEST', column = 1, row = 2 },
    { id = 'eyewear', label = 'EYEWEAR', column = 3, row = 2 },
    { id = 'holster', label = 'HOLSTER', column = 1, row = 3 },
    { id = 'rig', label = 'BANDOLIER', column = 2, row = 3 },
    { id = 'backpack', label = 'SATCHEL', column = 3, row = 3 }
}
Config.EquipmentGrid = { columns = 3, rows = 3 }

Config.Containers = {
    body = { label = 'CARRIED GOODS', width = 12, height = 9 },
    pockets = { label = 'COAT POCKETS', width = 4, height = 1 }
}

-- Item sizes, equipment slots, and medical effects are keyed by the VORP item name.
-- Unknown VORP items appear as 1x1 grid items and retain their database weight.
Config.Items = {
    rolled_bandage = {
        label = 'Rolled Bandage', width = 1, height = 2, weight = 0.15,
        preferred = 'pockets', kind = 'medical', shape = 'bandage',
        medical = { heal = 8, stopBleed = true }
    },
    surgeon_case = {
        label = "Surgeon's Case", width = 2, height = 3, weight = 0.65,
        preferred = 'body', kind = 'medical',
        medical = { heal = 38, stopBleed = true, clearPain = true }
    },
    wooden_splint = {
        label = 'Wooden Splint', width = 1, height = 2, weight = 0.3,
        preferred = 'body', kind = 'medical',
        medical = { heal = 4, clearFracture = true }
    },
    laudanum_tincture = {
        label = 'Laudanum Tincture', width = 1, height = 1, weight = 0.18,
        preferred = 'pockets', kind = 'medical', shape = 'bottle',
        medical = { clearPain = true }
    },
    carbolic_antiseptic = {
        label = 'Carbolic Antiseptic', width = 1, height = 2, weight = 0.25,
        preferred = 'pockets', kind = 'medical', shape = 'bottle',
        medical = { stopBleed = true, clearInfection = true }
    },
    hardtack = {
        label = 'Hardtack', width = 1, height = 1, weight = 0.4,
        preferred = 'body', kind = 'provisions', shape = 'ration'
    },
    canteen = {
        label = 'Canteen', width = 2, height = 2, weight = 0.7,
        preferred = 'body', kind = 'provisions', shape = 'bottle'
    },
    revolver_cartridges = {
        label = 'Revolver Cartridges', width = 1, height = 2, weight = 0.35,
        preferred = 'body', kind = 'ammunition', shape = 'ammo'
    },
    canvas_satchel = {
        label = 'Canvas Satchel', width = 2, height = 3, weight = 1.4,
        slot = 'backpack', kind = 'equipment',
        shape = 'satchel', carryBonusKg = 5.0,
        storage = { container = 'backpack', width = 8, height = 6, label = 'SATCHEL' }
    },
    leather_bandolier = {
        label = 'Leather Bandolier', width = 3, height = 2, weight = 1.1,
        slot = 'rig', kind = 'equipment', carryBonusKg = 2.0,
        shape = 'satchel',
        storage = { container = 'rig', width = 8, height = 3, label = 'CARTRIDGE BANDOLIER' }
    },
    leather_holster = {
        label = 'Leather Holster', width = 2, height = 2, weight = 0.55,
        slot = 'holster', kind = 'equipment'
    },
    wool_hat = {
        label = 'Wool Hat', width = 2, height = 1, weight = 0.3,
        slot = 'headwear', kind = 'equipment'
    },
    cotton_bandana = {
        label = 'Cotton Bandana', width = 1, height = 1, weight = 0.12,
        slot = 'face', kind = 'equipment'
    },
    wool_duster = {
        label = 'Wool Duster', width = 2, height = 2, weight = 1.6,
        slot = 'armor', kind = 'equipment', carryBonusKg = 2.5,
        storage = { container = 'dusterPockets', width = 4, height = 2, label = 'DUSTER POCKETS' }
    },
    canvas_vest = {
        label = 'Canvas Vest', width = 2, height = 2, weight = 0.8,
        slot = 'vest', kind = 'equipment', carryBonusKg = 1.5,
        storage = { container = 'vestPockets', width = 3, height = 2, label = 'VEST POCKETS' }
    },
    spectacles = {
        label = 'Wire-Rim Spectacles', width = 1, height = 1, weight = 0.08,
        slot = 'eyewear', kind = 'equipment'
    }
}

-- VORP keeps firearms in its weapon loadout instead of the standard item list.
-- These definitions size and illustrate each weapon in the same inventory grid.
Config.Weapons = {
    WEAPON_REVOLVER_CATTLEMAN = { label = 'Cattleman Revolver', width = 2, height = 2, weight = 1.05, shape = 'revolver' },
    WEAPON_REVOLVER_SCHOFIELD = { label = 'Schofield Revolver', width = 2, height = 2, weight = 1.15, shape = 'revolver' },
    WEAPON_REVOLVER_DOUBLEACTION = { label = 'Double-Action Revolver', width = 2, height = 2, weight = 1.0, shape = 'revolver' },
    WEAPON_REVOLVER_LEMAT = { label = 'LeMat Revolver', width = 2, height = 2, weight = 1.25, shape = 'revolver' },
    WEAPON_REVOLVER_NAVY = { label = 'Navy Revolver', width = 2, height = 2, weight = 1.3, shape = 'revolver' },
    WEAPON_PISTOL_VOLCANIC = { label = 'Volcanic Pistol', width = 2, height = 2, weight = 1.35, shape = 'revolver' },
    WEAPON_PISTOL_MAUSER = { label = 'Mauser Pistol', width = 2, height = 2, weight = 1.0, shape = 'revolver' },
    WEAPON_PISTOL_SEMIAUTO = { label = 'Semi-Automatic Pistol', width = 2, height = 2, weight = 0.95, shape = 'revolver' },
    WEAPON_REPEATER_CARBINE = { label = 'Carbine Repeater', width = 1, height = 5, weight = 3.2, shape = 'rifle' },
    WEAPON_REPEATER_WINCHESTER = { label = 'Winchester Repeater', width = 1, height = 5, weight = 3.5, shape = 'rifle' },
    WEAPON_REPEATER_LANCASTER = { label = 'Lancaster Repeater', width = 1, height = 5, weight = 3.6, shape = 'rifle' },
    WEAPON_REPEATER_EVANS = { label = 'Evans Repeater', width = 1, height = 5, weight = 3.8, shape = 'rifle' },
    WEAPON_RIFLE_VARMINT = { label = 'Varmint Rifle', width = 1, height = 5, weight = 2.7, shape = 'rifle' },
    WEAPON_RIFLE_SPRINGFIELD = { label = 'Springfield Rifle', width = 1, height = 6, weight = 4.1, shape = 'rifle' },
    WEAPON_RIFLE_BOLTACTION = { label = 'Bolt-Action Rifle', width = 1, height = 6, weight = 4.3, shape = 'rifle' },
    WEAPON_SHOTGUN_SAWEDOFF = { label = 'Sawed-Off Shotgun', width = 2, height = 3, weight = 2.1, shape = 'shotgun' },
    WEAPON_SHOTGUN_DOUBLEBARREL = { label = 'Double-Barrel Shotgun', width = 1, height = 5, weight = 3.4, shape = 'shotgun' },
    WEAPON_SHOTGUN_PUMP = { label = 'Pump-Action Shotgun', width = 1, height = 5, weight = 3.7, shape = 'shotgun' },
    WEAPON_SHOTGUN_REPEATING = { label = 'Repeating Shotgun', width = 1, height = 5, weight = 3.8, shape = 'shotgun' },
    WEAPON_SHOTGUN_SEMIAUTO = { label = 'Semi-Automatic Shotgun', width = 1, height = 5, weight = 3.9, shape = 'shotgun' },
    WEAPON_BOW = { label = 'Hunting Bow', width = 1, height = 5, weight = 1.6, shape = 'bow' },
    WEAPON_MELEE_KNIFE = { label = 'Hunting Knife', width = 1, height = 2, weight = 0.35, shape = 'knife' }
}

Config.QuickSlotCount = 6
Config.BleedTickSeconds = 25
Config.BleedDamage = 3
Config.SaveIntervalSeconds = 60

-- Medic duty is controlled by this resource. Job names are matched exactly after lowercasing.
Config.Medics = {
    DutyCommand = 'medicduty',
    MenuCommand = 'medicmenu',
    CallCommand = 'calldoctor',
    CancelCommand = 'canceldoctor',
    Jobs = { doctor = true, medic = true },
    CallCooldownSeconds = 180,
    CallTimeoutSeconds = 900,
    TreatDistance = 4.0,
    DeadTreatDistance = 4.0,
    ReviveWithFullHealth = true,
    Teleport = {
        Enabled = true,
        RequireAlive = true,
        AllowDuringCall = false,
        CooldownSeconds = 30,
        FadeDurationMs = 350,
        BringHorse = true,
        -- Edit coordinates and headings to match your server's map or custom interiors.
        Destinations = {
            { id = 'van_horn', label = 'VAN HORN', region = 'NEW HANOVER', coords = vector3(2983.451, 430.152, 51.175), heading = 90.0 },
            { id = 'annesburg', label = 'ANNESBURG', region = 'NEW HANOVER', coords = vector3(2904.366, 1248.808, 44.875), heading = 90.0 },
            { id = 'valentine', label = 'VALENTINE', region = 'NEW HANOVER', coords = vector3(-351.12, 777.59, 115.93), heading = 237.0 },
            { id = 'saint_denis', label = 'SAINT DENIS', region = 'LEMOYNE', coords = vector3(2615.96, -1262.17, 52.56), heading = 0.0 },
            { id = 'rhodes', label = 'RHODES', region = 'LEMOYNE', coords = vector3(1347.22, -1318.23, 76.86), heading = 48.0 },
            { id = 'strawberry', label = 'STRAWBERRY', region = 'WEST ELIZABETH', coords = vector3(-1767.76, -411.26, 155.05), heading = 326.0 },
            { id = 'armadillo', label = 'ARMADILLO', region = 'NEW AUSTIN', coords = vector3(-3659.38, -2608.91, -14.08), heading = 47.0 },
            { id = 'tumbleweed', label = 'TUMBLEWEED', region = 'NEW AUSTIN', coords = vector3(-5498.97, -2950.61, -1.62), heading = 182.0 },
            { id = 'sisika', label = 'SISIKA PENITENTIARY', region = 'SISIKA ISLAND', coords = vector3(3339.23, -670.12, 45.83), heading = 0.0 }
        }
    }
}

-- Use exports.arachnid_medic_inventory_shopkeeper:OpenShop('valentine_general') from your shop interaction.
-- Add shop entries here, set the matching item names in Config.Items/VORP, and change prices as needed.
Config.ShopCommand = 'arachnidtrade'
Config.ShopMaxQuantity = 25
Config.Shopkeeper = {
    MenuCommand = 'shopkeeper',
    Jobs = { shopkeeper = true, storekeeper = true },
    Groups = {},
    DefaultStock = 25,
    MaxStock = 500,
    InitialTill = 500.0,
    RestockCostFactor = 0.35,
    LedgerRows = 100
}
-- VORP Stores IDs mapped to this resource's custom shop IDs.
Config.VorpStoreMap = {
    Valentine = 'valentine_general'
}
Config.Shops = {
    valentine_general = {
        label = 'VALENTINE GENERAL STORE',
        coords = vector3(-324.628, 803.9818, 116.88),
        radius = 8.0,
        items = {
            { name = 'hardtack', label = 'Hardtack', category = 'provisions', description = 'A dry biscuit made for a long journey.', buyPrice = 1.25, sellPrice = 0.35 },
            { name = 'canteen', label = 'Canteen', category = 'provisions', description = 'A filled metal canteen.', buyPrice = 3.00, sellPrice = 0.90 },
            { name = 'rolled_bandage', label = 'Rolled Bandage', category = 'medicine', description = 'Clean linen for binding a wound.', buyPrice = 2.00, sellPrice = 0.65 },
            { name = 'laudanum_tincture', label = 'Laudanum Tincture', category = 'medicine', description = 'A small bottle for easing pain.', buyPrice = 4.00, sellPrice = 1.20 },
            { name = 'carbolic_antiseptic', label = 'Carbolic Antiseptic', category = 'medicine', description = 'Carbolic solution for cleaning wounds.', buyPrice = 5.00, sellPrice = 1.50 },
            { name = 'revolver_cartridges', label = 'Revolver Cartridges', category = 'arms', description = 'A paper box of revolver cartridges.', buyPrice = 2.50, sellPrice = 0.75 },
            { name = 'canvas_satchel', label = 'Canvas Satchel', category = 'gear', description = 'A roomy bag for provisions and personal effects.', buyPrice = 18.00 },
            { name = 'leather_bandolier', label = 'Leather Bandolier', category = 'gear', description = 'A leather cartridge belt worn across the chest.', buyPrice = 14.00 }
        }
    }
}

