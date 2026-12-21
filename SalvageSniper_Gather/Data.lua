local _, G = ...

local Data = {}
G.Data = Data

local GetItemInfoCompat = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstantCompat = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local RequestLoadItemDataByIDCompat = C_Item and C_Item.RequestLoadItemDataByID

Data.AH_TAX_MULTIPLIER = 0.95

-- Ordered profession definitions
Data.PROFESSIONS = {
    {
        key = "HERB",
        shortFR = "H",
        shortEN = "H",
        nameFR = "Herboristerie",
        nameEN = "Herbalism",
        color = "|cff86EFAC",
    },
    {
        key = "MINING",
        shortFR = "M",
        shortEN = "M",
        nameFR = "Minage",
        nameEN = "Mining",
        color = "|cff93C5FD",
    },
    {
        key = "SKINNING",
        shortFR = "D",
        shortEN = "S",
        nameFR = "Dépeçage",
        nameEN = "Skinning",
        color = "|cffFCD34D",
    },
    {
        key = "BUFFS",
        shortFR = "B",
        shortEN = "B",
        nameFR = "Buffs / Farm",
        nameEN = "Raid Buffs / Farm",
        color = "|cffF472B6",
    },
}

-- Classic Era / WoW Forever gathering item databases (itemID -> English fallback; client localizes automatically)
Data.ITEMS_BY_PROF = {
    HERB = {
        { itemID = 765,   name = "Silverleaf" },
        { itemID = 2447,  name = "Peacebloom" },
        { itemID = 2449,  name = "Earthroot" },
        { itemID = 785,   name = "Mageroyal" },
        { itemID = 2450,  name = "Briarthorn" },
        { itemID = 2452,  name = "Swiftthistle" },
        { itemID = 3820,  name = "Stranglekelp" },
        { itemID = 2453,  name = "Bruiseweed" },
        { itemID = 3355,  name = "Wild Steelbloom" },
        { itemID = 3369,  name = "Grave Moss" },
        { itemID = 3356,  name = "Kingsblood" },
        { itemID = 3357,  name = "Liferoot" },
        { itemID = 3818,  name = "Fadeleaf" },
        { itemID = 3821,  name = "Goldthorn" },
        { itemID = 3358,  name = "Khadgar's Whisker" },
        { itemID = 3819,  name = "Wintersbite" },
        { itemID = 4625,  name = "Firebloom" },
        { itemID = 8831,  name = "Purple Lotus" },
        { itemID = 8836,  name = "Arthas' Tears" },
        { itemID = 8838,  name = "Sungrass" },
        { itemID = 8839,  name = "Blindweed" },
        { itemID = 8845,  name = "Ghost Mushroom" },
        { itemID = 8846,  name = "Gromsblood" },
        { itemID = 13464, name = "Golden Sansam" },
        { itemID = 13463, name = "Dreamfoil" },
        { itemID = 13465, name = "Mountain Silversage" },
        { itemID = 13466, name = "Plaguebloom" },
        { itemID = 13467, name = "Icecap" },
        { itemID = 13468, name = "Black Lotus" },
        { itemID = 19726, name = "Bloodvine" },
        { itemID = 8153,  name = "Wildvine" },
        { itemID = 248821, name = "Demonsage" }, -- WoW Forever custom herb (Sauge démoniaque)
        { itemID = 248822, name = "Death Lotus" }, -- WoW Forever custom herb (Lotus de mort)
        { itemID = 248823, name = "Marefoil" }, -- WoW Forever custom herb (Hantefeuille)
    },
    MINING = {
        { itemID = 2770,  name = "Copper Ore" },
        { itemID = 2771,  name = "Tin Ore" },
        { itemID = 2775,  name = "Silver Ore" },
        { itemID = 2772,  name = "Iron Ore" },
        { itemID = 2776,  name = "Gold Ore" },
        { itemID = 3858,  name = "Mithril Ore" },
        { itemID = 7911,  name = "Truesilver Ore" },
        { itemID = 10620, name = "Thorium Ore" },
        { itemID = 11370, name = "Dark Iron Ore" },
        { itemID = 2835,  name = "Rough Stone" },
        { itemID = 2836,  name = "Coarse Stone" },
        { itemID = 2838,  name = "Heavy Stone" },
        { itemID = 7912,  name = "Solid Stone" },
        { itemID = 12365, name = "Dense Stone" },
        { itemID = 774,   name = "Malachite" },
        { itemID = 818,   name = "Tigerseye" },
        { itemID = 1210,  name = "Shadowgem" },
        { itemID = 1206,  name = "Moss Agate" },
        { itemID = 1705,  name = "Lesser Moonstone" },
        { itemID = 1529,  name = "Jade" },
        { itemID = 3864,  name = "Citrine" },
        { itemID = 7909,  name = "Aquamarine" },
        { itemID = 7910,  name = "Star Ruby" },
        { itemID = 9262,  name = "Black Vitriol" },
        { itemID = 12363, name = "Arcane Crystal" },
        { itemID = 12361, name = "Blue Sapphire" },
        { itemID = 12799, name = "Large Opal" },
        { itemID = 12364, name = "Huge Emerald" },
        { itemID = 12800, name = "Azerothian Diamond" },
        { itemID = 11382, name = "Blood of the Mountain" },
    },
    SKINNING = {
        { itemID = 2934,  name = "Ruined Leather Scraps" },
        { itemID = 2318,  name = "Light Leather" },
        { itemID = 2319,  name = "Medium Leather" },
        { itemID = 4234,  name = "Heavy Leather" },
        { itemID = 4304,  name = "Thick Leather" },
        { itemID = 8170,  name = "Rugged Leather" },
        { itemID = 783,   name = "Light Hide" },
        { itemID = 4232,  name = "Medium Hide" },
        { itemID = 4235,  name = "Heavy Hide" },
        { itemID = 8169,  name = "Thick Hide" },
        { itemID = 8171,  name = "Rugged Hide" },
        { itemID = 15417, name = "Devilsaur Leather" },
        { itemID = 17012, name = "Core Leather" },
        { itemID = 15419, name = "Warbear Leather" },
        { itemID = 8368,  name = "Thick Wolfhide" },
        { itemID = 15416, name = "Black Dragonscale" },
        { itemID = 15415, name = "Blue Dragonscale" },
        { itemID = 15412, name = "Green Dragonscale" },
        { itemID = 15414, name = "Red Dragonscale" },
        { itemID = 8165,  name = "Worn Dragonscale" },
        { itemID = 7286,  name = "Black Whelp Scale" },
        { itemID = 7287,  name = "Red Whelp Scale" },
        { itemID = 8154,  name = "Scorpid Scale" },
        { itemID = 15408, name = "Heavy Scorpid Scale" },
        { itemID = 8167,  name = "Turtle Scale" },
    },
    BUFFS = {
        -- Blasted Lands Raid Buffs (R.O.I.D.S., Scorpok, Lung Juice, Spirit of Boar, Gizzard Gum & Draenethyst)
        { itemID = 8391,  name = "Snickerfang Jowl" },
        { itemID = 8392,  name = "Blasted Boar Lung" },
        { itemID = 8393,  name = "Scorpok Pincer" },
        { itemID = 8394,  name = "Basilisk Brain" },
        { itemID = 8396,  name = "Vulture Gizzard" },
        { itemID = 8244,  name = "Flawless Draenethyst Sphere" },
        -- Winterspring, Consumables & High-Value Elemental / Raid Farm Drops
        { itemID = 12820, name = "Winterfall Firewater" },
        { itemID = 12431, name = "Winterfall E'ko" },
        { itemID = 12436, name = "Frostmaul E'ko" },
        { itemID = 20520, name = "Dark Rune" },
        { itemID = 20424, name = "Sandworm Meat" },
        { itemID = 18512, name = "Larval Acid" },
        { itemID = 12811, name = "Righteous Orb" },
        { itemID = 13926, name = "Golden Pearl" },
        { itemID = 7067,  name = "Elemental Earth" },
        { itemID = 7068,  name = "Elemental Fire" },
        { itemID = 7070,  name = "Elemental Water" },
        { itemID = 7076,  name = "Essence of Earth" },
        { itemID = 7078,  name = "Essence of Fire" },
        { itemID = 7080,  name = "Essence of Water" },
        { itemID = 7082,  name = "Essence of Air" },
        { itemID = 12803, name = "Living Essence" },
        { itemID = 12808, name = "Essence of Undeath" },
    },
}

-- Fast lookup by itemID
Data.ITEM_BY_ID = {}
for profKey, list in pairs(Data.ITEMS_BY_PROF) do
    for _, entry in ipairs(list) do
        entry.prof = profKey
        Data.ITEM_BY_ID[entry.itemID] = entry
    end
end

local TRADEGOODS_CLASS_ID = (Enum and Enum.ItemClass and Enum.ItemClass.Tradegoods) or 7
local SUBCLASS_JEWELCRAFTING = (Enum and Enum.ItemTradegoodsSubclass and Enum.ItemTradegoodsSubclass.Jewelcrafting) or 4
local SUBCLASS_LEATHER = (Enum and Enum.ItemTradegoodsSubclass and Enum.ItemTradegoodsSubclass.Leather) or 6
local SUBCLASS_METALSTONE = (Enum and Enum.ItemTradegoodsSubclass and Enum.ItemTradegoodsSubclass.Metalstone) or 7
local SUBCLASS_HERB = (Enum and Enum.ItemTradegoodsSubclass and Enum.ItemTradegoodsSubclass.Herb) or 9

--- Dynamically classifies any unlisted/custom WoW Forever gathering item by its WoW Trade Goods subclass.
--- Automatically catches all custom herbs (e.g. Demonsage), custom leathers, and custom ores/gems!
function Data:DetectDynamicProfession(itemID)
    if not itemID or not GetItemInfoInstantCompat then
        return nil
    end
    local _, _, _, _, _, classID, subClassID = GetItemInfoInstantCompat(itemID)
    if classID ~= TRADEGOODS_CLASS_ID then
        return nil
    end
    if subClassID == SUBCLASS_HERB then
        return "HERB"
    elseif subClassID == SUBCLASS_LEATHER then
        return "SKINNING"
    elseif (subClassID == SUBCLASS_METALSTONE or subClassID == SUBCLASS_JEWELCRAFTING) and itemID >= 100000 then
        return "MINING"
    end
    return nil
end

function Data:GetItemDisplayName(itemID)
    local info = self.ITEM_BY_ID[itemID]
    local localized = GetItemInfoCompat and GetItemInfoCompat(itemID) or nil
    if not localized and C_Item and C_Item.GetItemNameByID then
        localized = C_Item.GetItemNameByID(itemID)
    end
    return localized or (info and info.name) or ("Item #" .. tostring(itemID))
end

function Data:GetItemIcon(itemID)
    if GetItemInfoInstantCompat then
        local _, _, _, _, tex = GetItemInfoInstantCompat(itemID)
        if tex then
            return tex
        end
    end
    return "Interface\\Icons\\INV_Misc_QuestionMark"
end

function Data:PreloadProfession(profKey)
    local list = self.ITEMS_BY_PROF[profKey]
    if not list then
        return
    end
    for _, entry in ipairs(list) do
        if RequestLoadItemDataByIDCompat then
            RequestLoadItemDataByIDCompat(entry.itemID)
        elseif GetItemInfoCompat then
            GetItemInfoCompat(entry.itemID)
        end
    end
end
