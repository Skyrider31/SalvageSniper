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
Data.ARMOR_CLASS_ID = (Enum and Enum.ItemClass and Enum.ItemClass.Armor) or 4
Data.QUALITY_UNCOMMON = (Enum and Enum.ItemQuality and Enum.ItemQuality.Uncommon) or 2

-- Standard disenchantable armor slots ONLY (excludes rings, necks, trinkets,
-- shields, off-hands, shirts, tabards, relics, and all weapons).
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

-- ============================================================================
-- 19 Enchanting Materials (15 base + 4 lesser essences, strictly by Classic itemID)
-- Fallback labels are only for debug/UI before the client cache warms up;
-- all AH queries dynamically fetch the localized name via GetItemInfo(itemID).
-- ============================================================================
Data.MATERIALS = {
    { key = "soul_dust",        itemID = 11083, fallbackName = "Soul Dust" },
    { key = "vision_dust",      itemID = 11137, fallbackName = "Vision Dust" },
    { key = "dream_dust",       itemID = 11176, fallbackName = "Dream Dust" },
    { key = "illusion_dust",    itemID = 16204, fallbackName = "Illusion Dust" },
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
-- 8 Item-Level Brackets & Arcane Salvager EV Coefficients (Uncommon Armor)
-- Each EV formula is: sum(materialPrice * coeff) * 0.95
-- ============================================================================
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
        components = {
            { key = "soul_dust",        coeff = 1.5,        prob = 75, displayKey = "soul_dust",        displayAvg = 1.5  },
            { key = "greater_astral",   coeff = 0.4,        prob = 20, displayKey = "greater_astral",   displayAvg = 0.4  },
            { key = "large_glimmering", coeff = 0.05,       prob = 5,  displayKey = "large_glimmering", displayAvg = 0.05 },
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
        components = {
            { key = "soul_dust",        coeff = 3.0,        prob = 75, displayKey = "soul_dust",        displayAvg = 3.0  },
            { key = "greater_mystic",   coeff = 0.33 * 0.4, prob = 20, displayKey = "lesser_mystic",    displayAvg = 0.4  },
            { key = "small_glimmering", coeff = 0.05,       prob = 5,  displayKey = "small_glimmering", displayAvg = 0.05 },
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
        components = {
            { key = "vision_dust",      coeff = 1.5,        prob = 75, displayKey = "vision_dust",      displayAvg = 1.5  },
            { key = "greater_mystic",   coeff = 0.4,        prob = 20, displayKey = "greater_mystic",   displayAvg = 0.4  },
            { key = "large_glowing",    coeff = 0.05,       prob = 5,  displayKey = "large_glowing",    displayAvg = 0.05 },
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
        components = {
            { key = "vision_dust",      coeff = 3.0,        prob = 75, displayKey = "vision_dust",      displayAvg = 3.0  },
            { key = "greater_nether",   coeff = 0.33 * 0.4, prob = 20, displayKey = "lesser_nether",    displayAvg = 0.4  },
            { key = "small_glowing",    coeff = 0.05,       prob = 5,  displayKey = "small_glowing",    displayAvg = 0.05 },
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
        components = {
            { key = "dream_dust",       coeff = 1.5,        prob = 75, displayKey = "dream_dust",       displayAvg = 1.5  },
            { key = "greater_nether",   coeff = 0.4,        prob = 20, displayKey = "greater_nether",   displayAvg = 0.4  },
            { key = "large_radiant",    coeff = 0.05,       prob = 5,  displayKey = "large_radiant",    displayAvg = 0.05 },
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
        components = {
            { key = "dream_dust",       coeff = 3.0,        prob = 75, displayKey = "dream_dust",       displayAvg = 3.0  },
            { key = "greater_eternal",  coeff = 0.33 * 0.4, prob = 20, displayKey = "lesser_eternal",   displayAvg = 0.4  },
            { key = "small_radiant",    coeff = 0.05,       prob = 5,  displayKey = "small_radiant",    displayAvg = 0.05 },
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
        components = {
            { key = "illusion_dust",    coeff = 1.5,        prob = 75, displayKey = "illusion_dust",    displayAvg = 1.5  },
            { key = "greater_eternal",  coeff = 0.4,        prob = 20, displayKey = "greater_eternal",  displayAvg = 0.4  },
            { key = "large_brilliant",  coeff = 0.05,       prob = 5,  displayKey = "large_brilliant",  displayAvg = 0.05 },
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
        components = {
            { key = "illusion_dust",    coeff = 3.0,        prob = 75, displayKey = "illusion_dust",    displayAvg = 3.0  },
            { key = "greater_eternal",  coeff = 0.6,        prob = 20, displayKey = "greater_eternal",  displayAvg = 0.6  },
            { key = "large_brilliant",  coeff = 0.05,       prob = 5,  displayKey = "large_brilliant",  displayAvg = 0.05 },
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

--- Validates whether an item is a standard uncommon (green) armor piece eligible for DE sniping.
--- @return boolean isValid, number|nil itemLevel, table|nil bracket
function Data:ValidateArmorItem(itemLinkOrID, auctionQuality)
    if auctionQuality ~= nil and auctionQuality ~= self.QUALITY_UNCOMMON then
        return false, nil, nil
    end

    local _, _, itemRarity, itemLevel, _, _, _, _, itemEquipLoc, _, _, classID = self.GetItemInfo(itemLinkOrID)
    if not itemLevel then
        -- Item info not cached yet
        return nil, nil, nil
    end

    if itemRarity ~= self.QUALITY_UNCOMMON then
        return false, itemLevel, nil
    end

    if classID ~= self.ARMOR_CLASS_ID then
        return false, itemLevel, nil
    end

    if not itemEquipLoc or not self.ALLOWED_EQUIP_LOCS[itemEquipLoc] then
        return false, itemLevel, nil
    end

    local bracket = self:GetBracketForItemLevel(itemLevel)
    if not bracket then
        return false, itemLevel, nil
    end

    return true, itemLevel, bracket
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

--- Returns the optimal effective resale price (in copper) for a material,
--- accounting for free Lesser <-> Greater essence conversion:
---   effectiveGreater = math.max(greaterPrice, lesserPrice * 3)
---   effectiveLesser  = effectiveGreater / 3
--- @return number|nil effectivePrice, boolean usedConversion
function Data:GetEffectiveMaterialPrice(key, pricesTable)
    local greaterPair = self.ESSENCE_PAIR_BY_GREATER_KEY[key]
    if greaterPair then
        local greaterPrice = self:GetMaterialPrice(greaterPair.greaterKey, pricesTable)
        local lesserPrice = self:GetMaterialPrice(greaterPair.lesserKey, pricesTable)
        if greaterPrice and lesserPrice then
            local threeLesser = lesserPrice * 3
            if threeLesser > greaterPrice then
                return threeLesser, true
            end
            return greaterPrice, false
        elseif greaterPrice then
            return greaterPrice, false
        elseif lesserPrice then
            return lesserPrice * 3, true
        end
        return nil, false
    end

    local lesserPair = self.ESSENCE_PAIR_BY_LESSER_KEY[key]
    if lesserPair then
        local effectiveGreater = self:GetEffectiveMaterialPrice(lesserPair.greaterKey, pricesTable)
        if effectiveGreater then
            local rawLesser = self:GetMaterialPrice(lesserPair.lesserKey, pricesTable)
            local effectiveLesser = effectiveGreater / 3
            local usedConv = (not rawLesser) or (effectiveLesser > rawLesser)
            return effectiveLesser, usedConv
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
        local netGain = math.floor(((greaterPrice - threeLesser) * self.AH_TAX_MULTIPLIER) + 0.5)
        local gainPct = ((greaterPrice - threeLesser) / threeLesser) * 100
        return {
            pair = pair,
            action = "COMBINE",
            recommendation = Tr("Combiner (3 Inf -> 1 Sup)", "Combine (3 Lesser -> 1 Greater)"),
            netGain = netGain,
            gainPct = gainPct,
            lesserPrice = lesserPrice,
            greaterPrice = greaterPrice,
            threeLesser = threeLesser,
            effectiveGreater = effectiveGreater,
        }
    elseif threeLesser > (greaterPrice * threshold) then
        local netGain = math.floor(((threeLesser - greaterPrice) * self.AH_TAX_MULTIPLIER) + 0.5)
        local gainPct = ((threeLesser - greaterPrice) / greaterPrice) * 100
        return {
            pair = pair,
            action = "SPLIT",
            recommendation = Tr("Diviser (1 Sup -> 3 Inf)", "Split (1 Greater -> 3 Lesser)"),
            netGain = netGain,
            gainPct = gainPct,
            lesserPrice = lesserPrice,
            greaterPrice = greaterPrice,
            threeLesser = threeLesser,
            effectiveGreater = effectiveGreater,
        }
    else
        return {
            pair = pair,
            action = "EQUAL",
            recommendation = Tr("Équivalent", "Equal"),
            netGain = 0,
            gainPct = 0,
            lesserPrice = lesserPrice,
            greaterPrice = greaterPrice,
            threeLesser = threeLesser,
            effectiveGreater = effectiveGreater,
        }
    end
end

--- Calculates Expected Value (in copper, after 5% AH tax) for a given bracket.
--- Uses optimal essence conversion values (math.max(greater, lesser * 3)).
--- Missing material prices default conservatively to 0 so we never overestimate EV,
--- and missing keys are returned in the second return value.
--- @param bracketId string
--- @param pricesTable table
--- @return number|nil evCopper, table missingKeys, boolean isComplete
function Data:CalculateBracketEV(bracketId, pricesTable)
    local bracket = self.BRACKETS_BY_ID[bracketId]
    if not bracket then
        return nil, {}, false
    end

    local rawSum = 0
    local missing = {}
    local foundAny = false

    for _, comp in ipairs(bracket.components) do
        local unitPrice = self:GetEffectiveMaterialPrice(comp.key, pricesTable)
        if unitPrice and unitPrice > 0 then
            rawSum = rawSum + (unitPrice * comp.coeff)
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

--- Calculates maximum buyout price for a given EV and margin percentage.
function Data:CalculateMaxBuyout(evCopper, marginPercent)
    if not evCopper or evCopper <= 0 then
        return nil
    end
    local margin = tonumber(marginPercent) or 0
    if margin < 0 then
        margin = 0
    elseif margin > 99 then
        margin = 99
    end
    return math.floor((evCopper * (1 - (margin / 100))) + 0.5)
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

--- Formats a copper amount as compact colored gold/silver/copper string (e.g. "1g 24s" or "42s 50c").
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
            return string.format("%s|cffFFD700%dg|r |cffC7C7CF%ds|r |cffEDA55F%dc|r", sign, gold, silver, cop)
        elseif silver > 0 then
            return string.format("%s|cffFFD700%dg|r |cffC7C7CF%ds|r", sign, gold, silver)
        else
            return string.format("%s|cffFFD700%dg|r", sign, gold)
        end
    elseif silver > 0 then
        if cop > 0 then
            return string.format("%s|cffC7C7CF%ds|r |cffEDA55F%dc|r", sign, silver, cop)
        else
            return string.format("%s|cffC7C7CF%ds|r", sign, silver)
        end
    else
        return string.format("%s|cffEDA55F%dc|r", sign, cop)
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
