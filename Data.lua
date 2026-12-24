local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF

local Data = {}
NS.Data = Data

-- ============================================================================
-- API compatibility wrappers (WoW Forever 12.x / Classic Era 1.15.x)
-- ============================================================================
local GetItemInfoCompat = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstantCompat = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetItemCountCompat = (C_Item and C_Item.GetItemCount) or GetItemCount
local RequestLoadItemDataByIDCompat = C_Item and C_Item.RequestLoadItemDataByID

Data.GetItemInfo = function(item)
    if GetItemInfoCompat then
        return GetItemInfoCompat(item)
    end
    return nil
end

Data.GetItemInfoInstant = function(item)
    if GetItemInfoInstantCompat then
        return GetItemInfoInstantCompat(item)
    end
    return nil
end

Data.GetItemCount = function(item)
    if GetItemCountCompat then
        return GetItemCountCompat(item, false) or 0
    end
    return 0
end

Data.RequestLoadItemDataByID = function(itemID)
    if RequestLoadItemDataByIDCompat then
        RequestLoadItemDataByIDCompat(itemID)
    elseif GetItemInfoCompat then
        -- Calling GetItemInfo triggers an asynchronous server cache query
        GetItemInfoCompat(itemID)
    end
end

-- ============================================================================
-- Constants
-- ============================================================================
Data.AH_TAX_MULTIPLIER = 0.95
Data.GLOBAL_MARGIN_MIN = 0
Data.GLOBAL_MARGIN_MAX = 80
Data.GLOBAL_MARGIN_STEP = 5
Data.GLOBAL_MARGIN_DEFAULT = 20
Data.MIN_PROFIT_SILVER_MIN = 0
Data.MIN_PROFIT_SILVER_MAX = 9999
Data.MIN_PROFIT_SILVER_STEP = 5
Data.MIN_PROFIT_SILVER_DEFAULT = 0
Data.ARMOR_CLASS_ID = (Enum and Enum.ItemClass and Enum.ItemClass.Armor) or 4
Data.WEAPON_CLASS_ID = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2
Data.QUALITY_UNCOMMON = (Enum and Enum.ItemQuality and Enum.ItemQuality.Uncommon) or 2

-- Standard disenchantable armor slots (75% Dust / 20% Essence / 5% Shard).
-- Note: INVTYPE_ROBE is included because cloth/leather chest robes use it.
Data.ALLOWED_EQUIP_LOCS = {
    INVTYPE_HEAD     = true, -- Tête
    INVTYPE_SHOULDER = true, -- Épaules
    INVTYPE_CHEST    = true, -- Torse
    INVTYPE_ROBE     = true, -- Torse (Robes)
    INVTYPE_WAIST    = true, -- Taille
    INVTYPE_LEGS     = true, -- Jambes
    INVTYPE_FEET     = true, -- Pieds
    INVTYPE_WRIST    = true, -- Poignets
    INVTYPE_HAND     = true, -- Mains
    INVTYPE_CLOAK    = true, -- Dos
}

-- Extra disenchantable jewelry, shields & off-hands (Armor classID=4 -> 75% Dust / 20% Essence / 5% Shard).
-- Strictly excludes shirts (INVTYPE_BODY), tabards (INVTYPE_TABARD), relics (INVTYPE_RELIC).
Data.ALLOWED_EXTRA_ARMOR_EQUIP_LOCS = {
    INVTYPE_NECK     = true, -- Cou
    INVTYPE_FINGER   = true, -- Doigt (Anneaux)
    INVTYPE_TRINKET  = true, -- Bijou
    INVTYPE_SHIELD   = true, -- Bouclier
    INVTYPE_HOLDABLE = true, -- Tenu en main gauche
}

-- Standard disenchantable weapon slots (excludes thrown, relics, ammo, non-equip, off-hand frills).
Data.ALLOWED_WEAPON_EQUIP_LOCS = {
    INVTYPE_WEAPON         = true, -- One-Hand
    INVTYPE_2HWEAPON       = true, -- Two-Hand
    INVTYPE_WEAPONMAINHAND = true, -- Main Hand
    INVTYPE_WEAPONOFFHAND  = true, -- Off Hand weapon
    INVTYPE_RANGED         = true, -- Bows
    INVTYPE_RANGEDRIGHT    = true, -- Guns, Crossbows, Wands
}

-- Disenchantable weapon subClassIDs ONLY (explicitly excludes 14=Misc/Tools, 16=Thrown, 20=Fishing Poles).
Data.ALLOWED_WEAPON_SUBCLASSES = {
    [0]  = true, -- Axe 1H
    [1]  = true, -- Axe 2H
    [2]  = true, -- Bow
    [3]  = true, -- Gun
    [4]  = true, -- Mace 1H
    [5]  = true, -- Mace 2H
    [6]  = true, -- Polearm
    [7]  = true, -- Sword 1H
    [8]  = true, -- Sword 2H
    [10] = true, -- Staff
    [13] = true, -- Fist Weapon
    [15] = true, -- Dagger
    [18] = true, -- Crossbow
    [19] = true, -- Wand
}

-- Known crafted / special items that can NEVER be disenchanted (fast pre-cache exclusion;
-- dynamic tooltip + crafted-wand scanning in Data:IsNonDisenchantable catches all others including custom WoW Forever wands).
Data.NON_DISENCHANTABLE_ITEM_IDS = {
    [11287]  = true, -- Lesser Magic Wand (Enchanting craft)
    [11288]  = true, -- Greater Magic Wand (Enchanting craft)
    [11289]  = true, -- Lesser Mystic Wand (Enchanting craft)
    [11290]  = true, -- Greater Mystic Wand (Enchanting craft)
    [249232] = true, -- Lesser Eternal Wand (WoW Forever Enchanting craft)
    [249233] = true, -- Greater Eternal Wand (WoW Forever Enchanting craft)
    [249234] = true, -- Dreambough Wand (WoW Forever Enchanting craft)
    [249385] = true, -- Brilliant Wand (WoW Forever Enchanting craft)
}

-- ============================================================================
-- 22 Enchanting Materials (Classic + Magic Essences for ilvl 26-30 weapons)
-- Fallback labels are only for debug/UI before the client cache warms up;
-- all AH queries dynamically fetch the localized name via GetItemInfo(itemID).
-- ============================================================================
Data.MATERIALS = {
    { key = "soul_dust",        itemID = 11083, fallbackName = "Soul Dust" },
    { key = "vision_dust",      itemID = 11137, fallbackName = "Vision Dust" },
    { key = "dream_dust",       itemID = 11176, fallbackName = "Dream Dust" },
    { key = "illusion_dust",    itemID = 16204, fallbackName = "Illusion Dust" },
    { key = "lesser_magic",     itemID = 10938, fallbackName = "Lesser Magic Essence" },
    { key = "greater_magic",    itemID = 10939, fallbackName = "Greater Magic Essence" },
    { key = "lesser_astral",    itemID = 10998, fallbackName = "Lesser Astral Essence" },
    { key = "greater_astral",   itemID = 11082, fallbackName = "Greater Astral Essence" },
    { key = "lesser_mystic",    itemID = 11134, fallbackName = "Lesser Mystic Essence" },
    { key = "greater_mystic",   itemID = 11135, fallbackName = "Greater Mystic Essence" },
    { key = "lesser_nether",    itemID = 11174, fallbackName = "Lesser Nether Essence" },
    { key = "greater_nether",   itemID = 11175, fallbackName = "Greater Nether Essence" },
    { key = "lesser_eternal",   itemID = 16202, fallbackName = "Lesser Eternal Essence" },
    { key = "greater_eternal",  itemID = 16203, fallbackName = "Greater Eternal Essence" },
    { key = "large_glimmering", itemID = 11084, fallbackName = "Large Glimmering Shard" },
    { key = "small_glimmering", itemID = 10978, fallbackName = "Small Glimmering Shard" },
    { key = "large_glowing",    itemID = 11139, fallbackName = "Large Glowing Shard" },
    { key = "small_glowing",    itemID = 11138, fallbackName = "Small Glowing Shard" },
    { key = "large_radiant",    itemID = 11178, fallbackName = "Large Radiant Shard" },
    { key = "small_radiant",    itemID = 11177, fallbackName = "Small Radiant Shard" },
    { key = "small_brilliant",  itemID = 14343, fallbackName = "Small Brilliant Shard" },
    { key = "large_brilliant",  itemID = 14344, fallbackName = "Large Brilliant Shard" },
}

Data.MATERIALS_BY_KEY = {}
Data.MATERIALS_BY_ID = {}
for _, mat in ipairs(Data.MATERIALS) do
    Data.MATERIALS_BY_KEY[mat.key] = mat
    Data.MATERIALS_BY_ID[mat.itemID] = mat
end

-- ============================================================================
-- Essence Arbitrage Pairs (ordered highest tier -> lowest tier for UI display)
-- ============================================================================
Data.ESSENCE_ARBITRAGE_THRESHOLD = 1.02 -- 2% minimum spread before recommending conversion

Data.ESSENCE_PAIRS = {
    { id = "eternal", label = "Éternelle", labelEn = "Eternal", lesserKey = "lesser_eternal", greaterKey = "greater_eternal" },
    { id = "nether",  label = "Néant",     labelEn = "Nether",  lesserKey = "lesser_nether",  greaterKey = "greater_nether"  },
    { id = "mystic",  label = "Mystique",  labelEn = "Mystic",  lesserKey = "lesser_mystic",  greaterKey = "greater_mystic"  },
    { id = "astral",  label = "Astrale",   labelEn = "Astral",  lesserKey = "lesser_astral",  greaterKey = "greater_astral"  },
    { id = "magic",   label = "Magie",     labelEn = "Magic",   lesserKey = "lesser_magic",   greaterKey = "greater_magic"   },
}

function Data:GetEssencePairLabel(pair)
    if not pair then
        return ""
    end
    return Tr(pair.label, pair.labelEn or pair.label)
end

Data.ESSENCE_PAIR_BY_GREATER_KEY = {}
Data.ESSENCE_PAIR_BY_LESSER_KEY = {}
for _, pair in ipairs(Data.ESSENCE_PAIRS) do
    Data.ESSENCE_PAIR_BY_GREATER_KEY[pair.greaterKey] = pair
    Data.ESSENCE_PAIR_BY_LESSER_KEY[pair.lesserKey] = pair
end

-- ============================================================================
-- 8 Item-Level Brackets & EV Coefficients (Uncommon Armor 75/20/5, Weapon 20/75/5, Rare 100% Shard)
-- Arcane Salvager rule (WoW Forever): +1 on max bound for Uncommon Dust & Essence ONLY
--   (1-2 -> 1-3 avg 2.0 vs base 1.5; 2-5 -> 2-6 avg 4.0 vs base 3.5; 2-3 -> 2-4 avg 3.0 vs base 2.5).
--   Never applies to Shards or Rare (Blue) items.
-- Each EV formula is: sum(materialPrice * coeff) * 0.95
-- ============================================================================
local THIRD = 1 / 3

Data.BRACKETS = {
    {
        id = "26_30",
        label = "26-30",
        minIlvl = 26,
        maxIlvl = 30,
        minReqLevel = 21,
        maxReqLevel = 25,
        defaultMargin = 20,
        defaultEnabled = false,
        rareShardKey = "large_glimmering",
        components = {
            { key = "soul_dust",        coeff = 1.5,          baseCoeff = 1.125,          prob = 75, displayKey = "soul_dust",        displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "greater_astral",   coeff = 0.4,          baseCoeff = 0.3,            prob = 20, displayKey = "greater_astral",   displayAvg = 0.4,  baseDisplayAvg = 0.3   },
            { key = "large_glimmering", coeff = 0.05,         baseCoeff = 0.05,           prob = 5,  displayKey = "large_glimmering", displayAvg = 0.05, baseDisplayAvg = 0.05  },
        },
        weaponComponents = {
            -- WoW Forever client 1.60.1.70755: ilvl 26-30 uncommon weapons drop 75% Greater Magic Essence (NOT Greater Astral!)
            { key = "soul_dust",        coeff = 0.4,          baseCoeff = 0.3,            prob = 20, displayKey = "soul_dust",        displayAvg = 0.4,  baseDisplayAvg = 0.3   },
            { key = "greater_magic",    coeff = 1.5,          baseCoeff = 1.125,          prob = 75, displayKey = "greater_magic",    displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "large_glimmering", coeff = 0.05,         baseCoeff = 0.05,           prob = 5,  displayKey = "large_glimmering", displayAvg = 0.05, baseDisplayAvg = 0.05  },
        },
    },
    {
        id = "31_35",
        label = "31-35",
        minIlvl = 31,
        maxIlvl = 35,
        minReqLevel = 26,
        maxReqLevel = 30,
        defaultMargin = 20,
        defaultEnabled = false,
        rareShardKey = "small_glowing",
        components = {
            { key = "soul_dust",        coeff = 3.0,          baseCoeff = 2.625,          prob = 75, displayKey = "soul_dust",        displayAvg = 3.0,  baseDisplayAvg = 2.625 },
            { key = "greater_mystic",   coeff = THIRD * 0.4,  baseCoeff = THIRD * 0.3,    prob = 20, displayKey = "lesser_mystic",    displayAvg = 0.4,  baseDisplayAvg = 0.3   },
            { key = "small_glowing",    coeff = 0.05,         baseCoeff = 0.05,           prob = 5,  displayKey = "small_glowing",    displayAvg = 0.05, baseDisplayAvg = 0.05  },
        },
        weaponComponents = {
            { key = "soul_dust",        coeff = 0.8,          baseCoeff = 0.7,            prob = 20, displayKey = "soul_dust",        displayAvg = 0.8,  baseDisplayAvg = 0.7   },
            { key = "greater_mystic",   coeff = THIRD * 1.5,  baseCoeff = THIRD * 1.125,  prob = 75, displayKey = "lesser_mystic",    displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "small_glowing",    coeff = 0.05,         baseCoeff = 0.05,           prob = 5,  displayKey = "small_glowing",    displayAvg = 0.05, baseDisplayAvg = 0.05  },
        },
    },
    {
        id = "36_40",
        label = "36-40",
        minIlvl = 36,
        maxIlvl = 40,
        minReqLevel = 31,
        maxReqLevel = 35,
        defaultMargin = 20,
        defaultEnabled = false,
        rareShardKey = "large_glowing",
        components = {
            { key = "vision_dust",      coeff = 1.5,          baseCoeff = 1.125,          prob = 75, displayKey = "vision_dust",      displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "greater_mystic",   coeff = 0.4,          baseCoeff = 0.3,            prob = 20, displayKey = "greater_mystic",   displayAvg = 0.4,  baseDisplayAvg = 0.3   },
            { key = "large_glowing",    coeff = 0.05,         baseCoeff = 0.05,           prob = 5,  displayKey = "large_glowing",    displayAvg = 0.05, baseDisplayAvg = 0.05  },
        },
        weaponComponents = {
            { key = "vision_dust",      coeff = 0.4,          baseCoeff = 0.3,            prob = 20, displayKey = "vision_dust",      displayAvg = 0.4,  baseDisplayAvg = 0.3   },
            { key = "greater_mystic",   coeff = 1.5,          baseCoeff = 1.125,          prob = 75, displayKey = "greater_mystic",   displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "large_glowing",    coeff = 0.05,         baseCoeff = 0.05,           prob = 5,  displayKey = "large_glowing",    displayAvg = 0.05, baseDisplayAvg = 0.05  },
        },
    },
    {
        id = "41_45",
        label = "41-45",
        minIlvl = 41,
        maxIlvl = 45,
        minReqLevel = 36,
        maxReqLevel = 40,
        defaultMargin = 20,
        defaultEnabled = false,
        rareShardKey = "small_radiant",
        components = {
            { key = "vision_dust",      coeff = 3.0,          baseCoeff = 2.625,          prob = 75, displayKey = "vision_dust",      displayAvg = 3.0,  baseDisplayAvg = 2.625 },
            { key = "greater_nether",   coeff = THIRD * 0.4,  baseCoeff = THIRD * 0.3,    prob = 20, displayKey = "lesser_nether",    displayAvg = 0.4,  baseDisplayAvg = 0.3   },
            { key = "small_radiant",    coeff = 0.05,         baseCoeff = 0.05,           prob = 5,  displayKey = "small_radiant",    displayAvg = 0.05, baseDisplayAvg = 0.05  },
        },
        weaponComponents = {
            { key = "vision_dust",      coeff = 0.8,          baseCoeff = 0.7,            prob = 20, displayKey = "vision_dust",      displayAvg = 0.8,  baseDisplayAvg = 0.7   },
            { key = "greater_nether",   coeff = THIRD * 1.5,  baseCoeff = THIRD * 1.125,  prob = 75, displayKey = "lesser_nether",    displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "small_radiant",    coeff = 0.05,         baseCoeff = 0.05,           prob = 5,  displayKey = "small_radiant",    displayAvg = 0.05, baseDisplayAvg = 0.05  },
        },
    },
    {
        id = "46_50",
        label = "46-50",
        minIlvl = 46,
        maxIlvl = 50,
        minReqLevel = 41,
        maxReqLevel = 45,
        defaultMargin = 25,
        defaultEnabled = false,
        rareShardKey = "large_radiant",
        components = {
            { key = "dream_dust",       coeff = 1.5,          baseCoeff = 1.125,          prob = 75, displayKey = "dream_dust",       displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "greater_nether",   coeff = 0.4,          baseCoeff = 0.3,            prob = 20, displayKey = "greater_nether",   displayAvg = 0.4,  baseDisplayAvg = 0.3   },
            { key = "large_radiant",    coeff = 0.05,         baseCoeff = 0.05,           prob = 5,  displayKey = "large_radiant",    displayAvg = 0.05, baseDisplayAvg = 0.05  },
        },
        weaponComponents = {
            { key = "dream_dust",       coeff = 0.4,          baseCoeff = 0.3,            prob = 20, displayKey = "dream_dust",       displayAvg = 0.4,  baseDisplayAvg = 0.3   },
            { key = "greater_nether",   coeff = 1.5,          baseCoeff = 1.125,          prob = 75, displayKey = "greater_nether",   displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "large_radiant",    coeff = 0.05,         baseCoeff = 0.05,           prob = 5,  displayKey = "large_radiant",    displayAvg = 0.05, baseDisplayAvg = 0.05  },
        },
    },
    {
        id = "51_55",
        label = "51-55",
        minIlvl = 51,
        maxIlvl = 55,
        minReqLevel = 46,
        maxReqLevel = 50,
        defaultMargin = 20,
        defaultEnabled = true,
        rareShardKey = "small_brilliant",
        components = {
            -- WoW Forever client 1.60.1.70755: ilvl 51-55 armor = 75% Dust / 22% Lesser Eternal / 3% Small Brilliant Shard
            { key = "dream_dust",       coeff = 3.0,          baseCoeff = 2.625,          prob = 75, displayKey = "dream_dust",       displayAvg = 3.0,  baseDisplayAvg = 2.625 },
            { key = "greater_eternal",  coeff = THIRD * 0.44, baseCoeff = THIRD * 0.33,   prob = 22, displayKey = "lesser_eternal",   displayAvg = 0.44, baseDisplayAvg = 0.33  },
            { key = "small_brilliant",  coeff = 0.03,         baseCoeff = 0.03,           prob = 3,  displayKey = "small_brilliant",  displayAvg = 0.03, baseDisplayAvg = 0.03  },
        },
        weaponComponents = {
            -- WoW Forever client 1.60.1.70755: ilvl 51-55 weapons = 22% Dust / 75% Lesser Eternal / 3% Small Brilliant Shard
            { key = "dream_dust",       coeff = 0.88,         baseCoeff = 0.77,           prob = 22, displayKey = "dream_dust",       displayAvg = 0.88, baseDisplayAvg = 0.77  },
            { key = "greater_eternal",  coeff = THIRD * 1.5,  baseCoeff = THIRD * 1.125,  prob = 75, displayKey = "lesser_eternal",   displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "small_brilliant",  coeff = 0.03,         baseCoeff = 0.03,           prob = 3,  displayKey = "small_brilliant",  displayAvg = 0.03, baseDisplayAvg = 0.03  },
        },
    },
    {
        id = "56_60",
        label = "56-60",
        minIlvl = 56,
        maxIlvl = 60,
        minReqLevel = 51,
        maxReqLevel = 55,
        defaultMargin = 30,
        defaultEnabled = false,
        rareShardKey = "large_brilliant",
        components = {
            -- WoW Forever client 1.60.1.70755: ilvl 56-60 armor = 75% Illusion Dust / 22% Greater Eternal / 3% Large Brilliant Shard
            { key = "illusion_dust",    coeff = 1.5,          baseCoeff = 1.125,          prob = 75, displayKey = "illusion_dust",    displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "greater_eternal",  coeff = 0.44,         baseCoeff = 0.33,           prob = 22, displayKey = "greater_eternal",  displayAvg = 0.44, baseDisplayAvg = 0.33  },
            { key = "large_brilliant",  coeff = 0.03,         baseCoeff = 0.03,           prob = 3,  displayKey = "large_brilliant",  displayAvg = 0.03, baseDisplayAvg = 0.03  },
        },
        weaponComponents = {
            -- WoW Forever client 1.60.1.70755: ilvl 56-60 weapons = 22% Illusion Dust / 75% Greater Eternal / 3% Large Brilliant Shard
            { key = "illusion_dust",    coeff = 0.44,         baseCoeff = 0.33,           prob = 22, displayKey = "illusion_dust",    displayAvg = 0.44, baseDisplayAvg = 0.33  },
            { key = "greater_eternal",  coeff = 1.5,          baseCoeff = 1.125,          prob = 75, displayKey = "greater_eternal",  displayAvg = 1.5,  baseDisplayAvg = 1.125 },
            { key = "large_brilliant",  coeff = 0.03,         baseCoeff = 0.03,           prob = 3,  displayKey = "large_brilliant",  displayAvg = 0.03, baseDisplayAvg = 0.03  },
        },
    },
    {
        id = "61_65",
        label = "61-65",
        minIlvl = 61,
        maxIlvl = 65,
        minReqLevel = 56,
        maxReqLevel = 60,
        defaultMargin = 30,
        defaultEnabled = false,
        rareShardKey = "large_brilliant",
        components = {
            -- WoW Forever client 1.60.1.70755: ilvl 61+ armor = 75% Illusion Dust / 22% Greater Eternal (2-3) / 3% Large Brilliant Shard
            { key = "illusion_dust",    coeff = 3.0,          baseCoeff = 2.625,          prob = 75, displayKey = "illusion_dust",    displayAvg = 3.0,  baseDisplayAvg = 2.625 },
            { key = "greater_eternal",  coeff = 0.66,         baseCoeff = 0.55,           prob = 22, displayKey = "greater_eternal",  displayAvg = 0.66, baseDisplayAvg = 0.55  },
            { key = "large_brilliant",  coeff = 0.03,         baseCoeff = 0.03,           prob = 3,  displayKey = "large_brilliant",  displayAvg = 0.03, baseDisplayAvg = 0.03  },
        },
        weaponComponents = {
            -- WoW Forever client 1.60.1.70755: ilvl 61+ weapons = 22% Illusion Dust / 75% Greater Eternal (2-3) / 3% Large Brilliant Shard
            { key = "illusion_dust",    coeff = 0.88,         baseCoeff = 0.77,           prob = 22, displayKey = "illusion_dust",    displayAvg = 0.88, baseDisplayAvg = 0.77  },
            { key = "greater_eternal",  coeff = 2.25,         baseCoeff = 1.875,          prob = 75, displayKey = "greater_eternal",  displayAvg = 2.25, baseDisplayAvg = 1.875 },
            { key = "large_brilliant",  coeff = 0.03,         baseCoeff = 0.03,           prob = 3,  displayKey = "large_brilliant",  displayAvg = 0.03, baseDisplayAvg = 0.03  },
        },
    },
}

Data.BRACKETS_BY_ID = {}
for _, bracket in ipairs(Data.BRACKETS) do
    Data.BRACKETS_BY_ID[bracket.id] = bracket
end

-- ============================================================================
-- Helper & EV Calculation Functions
-- ============================================================================

--- Preloads all 15 enchanting materials into the client item cache.
function Data:PreloadMaterials()
    for _, mat in ipairs(self.MATERIALS) do
        self.RequestLoadItemDataByID(mat.itemID)
    end
end

--- Returns the localized name of a material from its itemID, or nil if not cached.
function Data:GetLocalizedMaterialName(itemID)
    local name = self.GetItemInfo(itemID)
    return name
end

--- Returns localized name if cached, otherwise fallback label for UI/debug display.
function Data:GetMaterialDisplayName(key)
    local mat = self.MATERIALS_BY_KEY[key]
    if not mat then
        return tostring(key)
    end
    local localized = self.GetItemInfo(mat.itemID)
    return localized or mat.fallbackName
end

--- Returns the bracket definition matching an exact item level (ilvl), or nil.
function Data:GetBracketForItemLevel(ilvl)
    if not ilvl then
        return nil
    end
    for _, bracket in ipairs(self.BRACKETS) do
        if ilvl >= bracket.minIlvl and ilvl <= bracket.maxIlvl then
            return bracket
        end
    end
    return nil
end

local nonDisenchantableCache = {}
local scanTooltip = nil

local function IsSecretText(val)
    if issecretvalue and issecretvalue(val) then
        return true
    end
    if canaccessvalue and not canaccessvalue(val) then
        return true
    end
    return false
end

local CREATED_BY_PATTERN = nil
if type(ITEM_CREATED_BY) == "string" and ITEM_CREATED_BY ~= "" then
    local stripped = ITEM_CREATED_BY:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    CREATED_BY_PATTERN = "^" .. stripped:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", ".+") .. "$"
end

local function LineSaysCraftedBy(text)
    if IsSecretText(text) or type(text) ~= "string" or text == "" then
        return false
    end
    local clean = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    if CREATED_BY_PATTERN and clean:match(CREATED_BY_PATTERN) then
        return true
    end
    local lower = clean:lower()
    if lower:find("<made by ", 1, true)
        or lower:find("<fabriqu\195\169 par ", 1, true)
        or lower:find("<fabrique par ", 1, true)
        or lower:find("<hergestellt von ", 1, true)
        or lower:find("<creado por ", 1, true) then
        return true
    end
    return false
end

local function LineSaysNonDisenchantable(text)
    if IsSecretText(text) or type(text) ~= "string" or text == "" then
        return false
    end
    if ITEM_DISENCHANT_NOT_DISENCHANTABLE and ITEM_DISENCHANT_NOT_DISENCHANTABLE ~= ""
        and text:find(ITEM_DISENCHANT_NOT_DISENCHANTABLE, 1, true) then
        return true
    end
    local lower = text:lower()
    if lower:find("cannot be disenchanted", 1, true)
        or lower:find("ne peut pas \195\170tre d\195\169senchant\195\169", 1, true)
        or lower:find("ne peut pas etre desenchante", 1, true)
        or lower:find("impossible \195\160 d\195\169senchanter", 1, true) then
        return true
    end
    return false
end

--- Checks whether an item is flagged as non-disenchantable (e.g. crafted Enchanter wands,
--- vendor/custom crafted weapons with "Cannot be disenchanted", fishing poles, thrown, tools).
--- Caches confirmed results per itemID for zero repeated overhead.
function Data:IsNonDisenchantable(itemLinkOrID)
    if not itemLinkOrID then
        return false
    end

    local itemID
    if type(itemLinkOrID) == "number" then
        itemID = itemLinkOrID
    elseif type(itemLinkOrID) == "string" then
        itemID = tonumber(itemLinkOrID:match("item:(%d+)"))
    end

    if itemID then
        if self.NON_DISENCHANTABLE_ITEM_IDS[itemID] then
            return true
        end
        if nonDisenchantableCache[itemID] ~= nil then
            return nonDisenchantableCache[itemID]
        end
    end

    -- Quick instant check for non-disenchantable weapon subclasses (Fishing Poles, Thrown, Misc Tools)
    -- and custom WoW Forever Enchanting crafted wands (all Vanilla world-drop wands have itemID < 200000;
    -- Enchanting wands do not display "Cannot be disenchanted" on their tooltip).
    local _, _, _, equipLoc, _, classID, subClassID = self.GetItemInfoInstant(itemLinkOrID)
    local isWand = (classID == self.WEAPON_CLASS_ID and subClassID == 19)
    if classID == self.WEAPON_CLASS_ID then
        if not equipLoc or not self.ALLOWED_WEAPON_EQUIP_LOCS[equipLoc]
            or (subClassID ~= nil and not self.ALLOWED_WEAPON_SUBCLASSES[subClassID]) then
            if itemID then
                nonDisenchantableCache[itemID] = true
            end
            return true
        end
        if isWand and itemID and itemID >= 200000 then
            nonDisenchantableCache[itemID] = true
            return true
        end
    end

    local isFullLink = (type(itemLinkOrID) == "string")

    -- Modern C_TooltipInfo scan (WoW Forever / 12.x engine)
    if C_TooltipInfo then
        local ok, tipData = false, nil
        if isFullLink and C_TooltipInfo.GetHyperlink then
            ok, tipData = pcall(C_TooltipInfo.GetHyperlink, itemLinkOrID)
        elseif itemID and C_TooltipInfo.GetItemByID then
            ok, tipData = pcall(C_TooltipInfo.GetItemByID, itemID)
        end
        if ok and type(tipData) == "table" and type(tipData.lines) == "table" and #tipData.lines >= 2 then
            local isPlaceholder = false
            for i = 1, #tipData.lines do
                local line = tipData.lines[i]
                if line then
                    if LineSaysNonDisenchantable(line.leftText) or LineSaysNonDisenchantable(line.rightText)
                        or (isWand and (LineSaysCraftedBy(line.leftText) or LineSaysCraftedBy(line.rightText))) then
                        if itemID then
                            nonDisenchantableCache[itemID] = true
                        end
                        return true
                    end
                    if i == 1 and RETRIEVING_ITEM_INFO and not IsSecretText(line.leftText)
                        and line.leftText == RETRIEVING_ITEM_INFO then
                        isPlaceholder = true
                    end
                end
            end
            if itemID and not isPlaceholder and (not isWand or isFullLink) then
                nonDisenchantableCache[itemID] = false
            end
            return false
        end
    end

    -- Legacy Classic Era hidden GameTooltip fallback
    if CreateFrame and WorldFrame then
        if not scanTooltip then
            scanTooltip = CreateFrame("GameTooltip", "SalvageSniperScanTooltip", nil, "GameTooltipTemplate")
            scanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
        end
        local link = isFullLink and itemLinkOrID or (itemID and ("item:" .. tostring(itemID)) or nil)
        if link then
            scanTooltip:ClearLines()
            local ok = pcall(scanTooltip.SetHyperlink, scanTooltip, link)
            if ok then
                local numLines = scanTooltip:NumLines() or 0
                if numLines >= 2 then
                    local isPlaceholder = false
                    for i = 1, numLines do
                        local fs = _G["SalvageSniperScanTooltipTextLeft" .. i]
                        local txt = fs and fs:GetText()
                        if LineSaysNonDisenchantable(txt) or (isWand and LineSaysCraftedBy(txt)) then
                            if itemID then
                                nonDisenchantableCache[itemID] = true
                            end
                            return true
                        end
                        if i == 1 and RETRIEVING_ITEM_INFO and txt == RETRIEVING_ITEM_INFO then
                            isPlaceholder = true
                        end
                    end
                    if itemID and not isPlaceholder and (not isWand or isFullLink) then
                        nonDisenchantableCache[itemID] = false
                    end
                end
            end
        end
    end

    return false
end

--- Fast check whether an itemID/link is an eligible armor or (optionally) disenchantable weapon/jewelry class/slot.
--- @return boolean isEligible, boolean isWeapon
function Data:IsEligibleSnipeClass(itemLinkOrID, includeWeaponsAndJewelry)
    local _, _, _, equipLoc, _, classID, subClassID = self.GetItemInfoInstant(itemLinkOrID)
    if classID == self.ARMOR_CLASS_ID and equipLoc then
        if self.ALLOWED_EQUIP_LOCS[equipLoc] then
            return true, false
        end
        if includeWeaponsAndJewelry and self.ALLOWED_EXTRA_ARMOR_EQUIP_LOCS[equipLoc] then
            return true, false
        end
    end
    if includeWeaponsAndJewelry and classID == self.WEAPON_CLASS_ID
        and equipLoc and self.ALLOWED_WEAPON_EQUIP_LOCS[equipLoc]
        and (subClassID == nil or self.ALLOWED_WEAPON_SUBCLASSES[subClassID]) then
        return true, true
    end
    return false, false
end

--- Validates whether an item is an uncommon (green) armor or (optionally) weapon/jewelry eligible for DE sniping.
--- Automatically excludes items that cannot be disenchanted (crafted wands/weapons/trinkets with "Cannot be disenchanted",
--- fishing poles, thrown weapons, tools, shirts, tabards, relics).
--- @return boolean|nil isValid, number|nil itemLevel, table|nil bracket, boolean isWeapon
function Data:ValidateSnipeItem(itemLinkOrID, auctionQuality, includeWeaponsAndJewelry)
    if auctionQuality ~= nil and auctionQuality ~= self.QUALITY_UNCOMMON then
        return false, nil, nil, false
    end

    local _, _, itemRarity, itemLevel, _, _, _, _, itemEquipLoc, _, _, classID, subClassID = self.GetItemInfo(itemLinkOrID)
    if not itemLevel then
        -- Item info not cached yet
        return nil, nil, nil, false
    end

    if itemRarity ~= self.QUALITY_UNCOMMON then
        return false, itemLevel, nil, false
    end

    local isWeapon = false
    if classID == self.ARMOR_CLASS_ID then
        local validSlot = itemEquipLoc and (
            self.ALLOWED_EQUIP_LOCS[itemEquipLoc]
            or (includeWeaponsAndJewelry and self.ALLOWED_EXTRA_ARMOR_EQUIP_LOCS[itemEquipLoc])
        )
        if not validSlot then
            return false, itemLevel, nil, false
        end
    elseif includeWeaponsAndJewelry and classID == self.WEAPON_CLASS_ID then
        if not itemEquipLoc or not self.ALLOWED_WEAPON_EQUIP_LOCS[itemEquipLoc] then
            return false, itemLevel, nil, false
        end
        if subClassID ~= nil and not self.ALLOWED_WEAPON_SUBCLASSES[subClassID] then
            return false, itemLevel, nil, false
        end
        isWeapon = true
    else
        return false, itemLevel, nil, false
    end

    if self:IsNonDisenchantable(itemLinkOrID) then
        return false, itemLevel, nil, isWeapon
    end

    local bracket = self:GetBracketForItemLevel(itemLevel)
    if not bracket then
        return false, itemLevel, nil, isWeapon
    end

    return true, itemLevel, bracket, isWeapon
end

--- Validates whether an item is a standard uncommon (green) armor piece eligible for DE sniping.
--- @return boolean|nil isValid, number|nil itemLevel, table|nil bracket
function Data:ValidateArmorItem(itemLinkOrID, auctionQuality)
    local isValid, itemLevel, bracket = self:ValidateSnipeItem(itemLinkOrID, auctionQuality, false)
    return isValid, itemLevel, bracket
end

--- Extracts raw unit price (in copper) for a material key from the DB prices table.
function Data:GetMaterialPrice(key, pricesTable)
    if not pricesTable then
        return nil
    end
    local entry = pricesTable[key]
    if type(entry) == "table" then
        if entry.price and entry.price > 0 then
            return entry.price
        end
        return nil
    elseif type(entry) == "number" and entry > 0 then
        return entry
    end
    return nil
end

--- Returns the realistic liquid resale price (in copper) for a material:
---   - Greater Essences: valued at their actual Greater AH price (never inflated by illiquid 3x Lesser);
---     only falls back to 3x Lesser if Greater is missing from the AH.
---   - Lesser Essences: valued via free liquid Combine (Greater / 3) when Greater exists
---     (or raw Lesser price if Greater is missing), keeping EV and Real Loot 100% aligned.
--- Note: Splitting 1 Greater -> 3 Lesser is still surfaced as an optional bonus tip in the Essence Arbitrage panel.
--- @return number|nil effectivePrice, boolean usedConversion
function Data:GetEffectiveMaterialPrice(key, pricesTable)
    local greaterPair = self.ESSENCE_PAIR_BY_GREATER_KEY[key]
    if greaterPair then
        local greaterPrice = self:GetMaterialPrice(greaterPair.greaterKey, pricesTable)
        if greaterPrice then
            return greaterPrice, false
        end
        local lesserPrice = self:GetMaterialPrice(greaterPair.lesserKey, pricesTable)
        if lesserPrice then
            return lesserPrice * 3, true
        end
        return nil, false
    end

    local lesserPair = self.ESSENCE_PAIR_BY_LESSER_KEY[key]
    if lesserPair then
        local greaterPrice = self:GetMaterialPrice(lesserPair.greaterKey, pricesTable)
        local rawLesser = self:GetMaterialPrice(lesserPair.lesserKey, pricesTable)
        if greaterPrice then
            local combinedLesser = greaterPrice / 3
            local usedConv = (not rawLesser) or (combinedLesser > rawLesser)
            return combinedLesser, usedConv
        elseif rawLesser then
            return rawLesser, false
        end
        return nil, false
    end

    return self:GetMaterialPrice(key, pricesTable), false
end

--- Computes arbitrage recommendation for a single essence tier pair.
--- Returns a result table with action ("COMBINE", "SPLIT", "EQUAL", "MISSING"),
--- recommendation text, netGain (copper, after 5% AH cut), gainPct, and prices.
function Data:CalculateEssenceArbitrage(pair, pricesTable)
    local lesserPrice = self:GetMaterialPrice(pair.lesserKey, pricesTable)
    local greaterPrice = self:GetMaterialPrice(pair.greaterKey, pricesTable)

    if not lesserPrice or not greaterPrice then
        return {
            pair = pair,
            action = "MISSING",
            recommendation = Tr("Non scanné", "Not scanned"),
            netGain = nil,
            gainPct = nil,
            lesserPrice = lesserPrice,
            greaterPrice = greaterPrice,
            threeLesser = lesserPrice and (lesserPrice * 3) or nil,
            effectiveGreater = self:GetEffectiveMaterialPrice(pair.greaterKey, pricesTable),
        }
    end

    local threeLesser = lesserPrice * 3
    local threshold = self.ESSENCE_ARBITRAGE_THRESHOLD
    local effectiveGreater = math.max(greaterPrice, threeLesser)

    if greaterPrice > (threeLesser * threshold) then
        -- Case A (Own stock / DE): you already own the mats & pay 5% AH cut either way -> (sell - base) * 0.95
        local netGain = math.floor(((greaterPrice - threeLesser) * self.AH_TAX_MULTIPLIER) + 0.5)
        local gainPct = ((greaterPrice - threeLesser) / threeLesser) * 100
        -- Case B (AH Buy-to-Flip): buy 3 Lesser at 100%, resell 1 Greater at 95% -> (sell * 0.95) - buy
        local flipNetGain = math.floor(((greaterPrice * self.AH_TAX_MULTIPLIER) - threeLesser) + 0.5)
        local flipRoiPct = (flipNetGain / threeLesser) * 100
        return {
            pair = pair,
            action = "COMBINE",
            recommendation = Tr("Combiner (3 Inf -> 1 Sup)", "Combine (3 Lesser -> 1 Greater)"),
            netGain = netGain,
            gainPct = gainPct,
            flipNetGain = flipNetGain,
            flipRoiPct = flipRoiPct,
            lesserPrice = lesserPrice,
            greaterPrice = greaterPrice,
            threeLesser = threeLesser,
            effectiveGreater = effectiveGreater,
        }
    elseif threeLesser > (greaterPrice * threshold) then
        local netGain = math.floor(((threeLesser - greaterPrice) * self.AH_TAX_MULTIPLIER) + 0.5)
        local gainPct = ((threeLesser - greaterPrice) / greaterPrice) * 100
        local flipNetGain = math.floor(((threeLesser * self.AH_TAX_MULTIPLIER) - greaterPrice) + 0.5)
        local flipRoiPct = (flipNetGain / greaterPrice) * 100
        return {
            pair = pair,
            action = "SPLIT",
            recommendation = Tr("Diviser (1 Sup -> 3 Inf)", "Split (1 Greater -> 3 Lesser)"),
            netGain = netGain,
            gainPct = gainPct,
            flipNetGain = flipNetGain,
            flipRoiPct = flipRoiPct,
            lesserPrice = lesserPrice,
            greaterPrice = greaterPrice,
            threeLesser = threeLesser,
            effectiveGreater = effectiveGreater,
        }
    else
        local buyBase = math.min(greaterPrice, threeLesser)
        local sellHigh = math.max(greaterPrice, threeLesser)
        local flipNetGain = (buyBase > 0) and math.floor(((sellHigh * self.AH_TAX_MULTIPLIER) - buyBase) + 0.5) or 0
        local flipRoiPct = (buyBase > 0) and ((flipNetGain / buyBase) * 100) or 0
        return {
            pair = pair,
            action = "EQUAL",
            recommendation = Tr("Équivalent", "Equal"),
            netGain = 0,
            gainPct = 0,
            flipNetGain = flipNetGain,
            flipRoiPct = flipRoiPct,
            lesserPrice = lesserPrice,
            greaterPrice = greaterPrice,
            threeLesser = threeLesser,
            effectiveGreater = effectiveGreater,
        }
    end
end

--- Calculates Expected Value (in copper, after 5% AH tax) for an Uncommon (Green) bracket.
--- Uses optimal essence conversion values (math.max(greater, lesser * 3)).
--- Pass isWeapon=true for uncommon green weapons (20% Dust / 75% Essence / 5% Shard).
--- Pass useSalvager=false for base Classic DE quantities without Arcane Salvager (+1 max bound).
--- Missing material prices default conservatively to 0 so we never overestimate EV,
--- and missing keys are returned in the second return value.
--- @param bracketId string
--- @param pricesTable table
--- @param isWeapon boolean|nil
--- @param useSalvager boolean|nil
--- @return number|nil evCopper, table missingKeys, boolean isComplete
function Data:CalculateBracketEV(bracketId, pricesTable, isWeapon, useSalvager)
    local bracket = self.BRACKETS_BY_ID[bracketId]
    if not bracket then
        return nil, {}, false
    end

    local withSalvager = (useSalvager ~= false)
    local comps = (isWeapon and bracket.weaponComponents) or bracket.components
    local rawSum = 0
    local missing = {}
    local foundAny = false

    for _, comp in ipairs(comps) do
        local unitPrice = self:GetEffectiveMaterialPrice(comp.key, pricesTable)
        local c = withSalvager and comp.coeff or (comp.baseCoeff or comp.coeff)
        if unitPrice and unitPrice > 0 then
            rawSum = rawSum + (unitPrice * c)
            foundAny = true
        else
            missing[#missing + 1] = comp.key
        end
    end

    if not foundAny then
        return nil, missing, false
    end

    local evCopper = math.floor((rawSum * self.AH_TAX_MULTIPLIER) + 0.5)
    return evCopper, missing, (#missing == 0)
end

--- Calculates Expected Value (in copper, after 5% AH tax) for a Rare (Blue, quality == 3) item.
--- Rare items yield 100% a Shard by ilvl bracket and NEVER receive the Arcane Salvager bonus.
function Data:CalculateRareEV(itemLevel, pricesTable)
    if not itemLevel or itemLevel <= 0 then
        return nil, nil
    end
    local shardKey
    if itemLevel >= 21 and itemLevel <= 25 then
        shardKey = "small_glimmering"
    else
        local bracket = self:GetBracketForItemLevel(itemLevel)
        shardKey = bracket and bracket.rareShardKey or nil
    end
    if not shardKey then
        return nil, nil
    end
    local unitPrice = self:GetMaterialPrice(shardKey, pricesTable)
    if not unitPrice or unitPrice <= 0 then
        return nil, shardKey
    end
    return math.floor((unitPrice * self.AH_TAX_MULTIPLIER) + 0.5), shardKey
end

--- Calculates maximum buyout price for a given EV, margin percentage, and optional minimum flat profit (copper).
--- Both constraints are combined: buyout <= EV * (1 - margin%) AND buyout <= EV - minProfitCopper.
--- Returns 0 when EV cannot satisfy minProfitCopper (so no auction qualifies).
function Data:CalculateMaxBuyout(evCopper, marginPercent, minProfitCopper)
    if not evCopper or evCopper <= 0 then
        return nil
    end
    local margin = tonumber(marginPercent) or 0
    if margin < 0 then
        margin = 0
    elseif margin > 99 then
        margin = 99
    end
    local maxByMargin = math.floor((evCopper * (1 - (margin / 100))) + 0.5)
    local minProfit = tonumber(minProfitCopper) or 0
    if minProfit > 0 then
        local maxByProfit = math.floor((evCopper - minProfit) + 0.5)
        if maxByProfit < maxByMargin then
            maxByMargin = maxByProfit
        end
    end
    if maxByMargin < 0 then
        return 0
    end
    return maxByMargin
end

--- Calculates estimated profit (copper) and profit percentage relative to EV and buyout.
--- @return number profitCopper, number discountPct, number roiPct
function Data:CalculateProfit(evCopper, buyoutPrice)
    if not evCopper or evCopper <= 0 or not buyoutPrice or buyoutPrice <= 0 then
        return 0, 0, 0
    end
    local profitCopper = evCopper - buyoutPrice
    local discountPct = (profitCopper / evCopper) * 100
    local roiPct = (profitCopper / buyoutPrice) * 100
    return profitCopper, discountPct, roiPct
end

-- Native WoW coin icons (work identically across WoW Forever 12.x & Classic Era 1.15.x)
Data.COIN_GOLD         = "|TInterface\\MoneyFrame\\UI-GoldIcon:11:11:1:0|t"
Data.COIN_SILVER       = "|TInterface\\MoneyFrame\\UI-SilverIcon:11:11:1:0|t"
Data.COIN_COPPER       = "|TInterface\\MoneyFrame\\UI-CopperIcon:11:11:1:0|t"
Data.COIN_GOLD_SMALL   = "|TInterface\\MoneyFrame\\UI-GoldIcon:10:10:1:0|t"
Data.COIN_SILVER_SMALL = "|TInterface\\MoneyFrame\\UI-SilverIcon:10:10:1:0|t"
Data.COIN_COPPER_SMALL = "|TInterface\\MoneyFrame\\UI-CopperIcon:10:10:1:0|t"

--- Formats a copper amount with native WoW gold/silver/copper coin icons.
--- Inherits caller color (no internal |r color resets), so outer lime/red/blue/amber/white wrappers apply cleanly.
function Data:FormatMoney(copper, showSign, showCopper)
    if copper == nil then
        return "|cff6B7280—|r"
    end

    local amount = math.floor(copper + 0.5)
    local sign = ""
    if amount < 0 then
        sign = "-"
        amount = math.abs(amount)
    elseif showSign and amount > 0 then
        sign = "+"
    end

    local gold = math.floor(amount / 10000)
    local silver = math.floor((amount % 10000) / 100)
    local cop = amount % 100

    if gold > 0 then
        if showCopper and cop > 0 then
            return string.format("%s%d%s %02d%s %02d%s", sign, gold, Data.COIN_GOLD, silver, Data.COIN_SILVER, cop, Data.COIN_COPPER)
        elseif silver > 0 then
            return string.format("%s%d%s %02d%s", sign, gold, Data.COIN_GOLD, silver, Data.COIN_SILVER)
        else
            return string.format("%s%d%s", sign, gold, Data.COIN_GOLD)
        end
    elseif silver > 0 then
        if cop > 0 then
            return string.format("%s%d%s %02d%s", sign, silver, Data.COIN_SILVER, cop, Data.COIN_COPPER)
        else
            return string.format("%s%d%s", sign, silver, Data.COIN_SILVER)
        end
    else
        return string.format("%s%d%s", sign, cop, Data.COIN_COPPER)
    end
end

--- Formats a copper amount in plain text for chat/debug logs.
function Data:FormatMoneyPlain(copper)
    if copper == nil then
        return "N/A"
    end
    local amount = math.floor(copper + 0.5)
    local sign = amount < 0 and "-" or ""
    amount = math.abs(amount)
    local gold = math.floor(amount / 10000)
    local silver = math.floor((amount % 10000) / 100)
    local cop = amount % 100

    if gold > 0 then
        return string.format("%s%dg %02ds %02dc", sign, gold, silver, cop)
    elseif silver > 0 then
        return string.format("%s%ds %02dc", sign, silver, cop)
    else
        return string.format("%s%dc", sign, cop)
    end
end

--- Formats a Unix timestamp into a compact human-readable label.
function Data:FormatTimestamp(ts)
    if not ts or ts <= 0 then
        return Tr("Jamais", "Never")
    end
    local elapsed = time() - ts
    if elapsed < 60 then
        return Tr("à l'instant", "just now")
    elseif elapsed < 3600 then
        return TrF("il y a %dm", "%dm ago", math.floor(elapsed / 60))
    elseif elapsed < 86400 then
        return date("%H:%M", ts)
    else
        return date("%d/%m %H:%M", ts)
    end
end
