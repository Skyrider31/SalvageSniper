local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF
local Data = NS.Data
local Core = NS.Core
local Selling = NS.Selling

local Tooltip = {}
NS.Tooltip = Tooltip

-- ============================================================================
-- Helpers
-- ============================================================================
local ICON_GOLD   = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t"
local ICON_SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t"
local ICON_COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t"

local function FormatCoins(copper, showSign)
    if copper == nil then
        return "|cff6B7280—|r"
    end
    local raw = math.floor(copper + 0.5)
    local sign = ""
    if raw < 0 then
        sign = "-"
    elseif showSign and raw > 0 then
        sign = "+"
    end
    local abs = math.abs(raw)
    local g = math.floor(abs / 10000)
    local s = math.floor((abs % 10000) / 100)
    local c = abs % 100
    if g > 0 then
        if s > 0 then
            return string.format("%s|cffFFFFFF%d|r%s |cffFFFFFF%02d|r%s", sign, g, ICON_GOLD, s, ICON_SILVER)
        end
        return string.format("%s|cffFFFFFF%d|r%s", sign, g, ICON_GOLD)
    elseif s > 0 then
        if c > 0 then
            return string.format("%s|cffFFFFFF%d|r%s |cffFFFFFF%02d|r%s", sign, s, ICON_SILVER, c, ICON_COPPER)
        end
        return string.format("%s|cffFFFFFF%d|r%s", sign, s, ICON_SILVER)
    end
    return string.format("%s|cffFFFFFF%d|r%s", sign, c, ICON_COPPER)
end

function Tooltip:FormatCoins(copper, showSign)
    return FormatCoins(copper, showSign)
end

local function GetMaterialIconTag(matKey)
    local mat = matKey and Data.MATERIALS_BY_KEY and Data.MATERIALS_BY_KEY[matKey]
    if mat and mat.itemID then
        local tex = select(5, Data.GetItemInfoInstant(mat.itemID))
        if tex then
            return string.format("|T%s:13:13:0:0:64:64:4:60:4:60|t ", tostring(tex))
        end
    end
    return ""
end

local function GetComponentQtyRangeTag(comp, useSalvager)
    local prob = comp and comp.prob or 0
    if prob <= 5 then
        return "x1"
    end
    local baseAvg = (comp.baseDisplayAvg or comp.baseCoeff or 0) / math.max(0.01, prob / 100)
    if baseAvg >= 3.2 then
        return useSalvager and "x2-6" or "x2-5"
    elseif baseAvg >= 2.2 then
        return useSalvager and "x2-4" or "x2-3"
    end
    return useSalvager and "x1-3" or "x1-2"
end

--- Extracts (itemID, itemLink) cleanly across both WoW Forever 12.x and Classic Era.
local function ExtractItemFromTooltip(tooltip, tooltipData)
    local itemID = nil
    local itemLink = nil

    if tooltip and type(tooltip.GetItem) == "function" then
        local _, link = tooltip:GetItem()
        if link then
            itemLink = link
            local instantID = Data.GetItemInfoInstant(link)
            if instantID and instantID > 0 then
                itemID = instantID
            else
                local parsed = link:match("item:(%d+)")
                if parsed then
                    itemID = tonumber(parsed)
                end
            end
        end
    end

    if (not itemID) and type(tooltipData) == "table" and type(tooltipData.id) == "number" and tooltipData.id > 0 then
        itemID = tooltipData.id
    end
    if (not itemLink) and type(tooltipData) == "table" and type(tooltipData.hyperlink) == "string" then
        itemLink = tooltipData.hyperlink
    end

    return itemID, itemLink
end

-- ============================================================================
-- 1. Enchanting Material Selling Tooltip (19 materials)
-- ============================================================================
function Tooltip:AddMaterialTooltip(tooltip, mat, itemID)
    if Core.db and Core.db.enableTooltip == false then
        return
    end

    tooltip.ssProcessed = true

    -- Separator + Lime Green Header
    tooltip:AddLine(" ")
    tooltip:AddLine(Tr("|cffA3E635SalvageSniper — Estimation de vente|r", "|cffA3E635SalvageSniper — Selling Estimate|r"))

    local prices = Core.db and Core.db.prices
    local entry = prices and prices[mat.key]
    local lowestBuyout = Data:GetMaterialPrice(mat.key, prices)

    if not lowestBuyout or lowestBuyout <= 0 then
        tooltip:AddLine(Tr("Aucun prix HV scanné (ouvre l'HV > MAJ Compos)", "No AH price scanned (open AH > Scan Mats)"), 0.61, 0.64, 0.69)
        tooltip:Show()
        return
    end

    local unitSellPrice = Selling:CalculateUnitSellPrice(lowestBuyout) or lowestBuyout
    local undercutLabel = Selling:GetUndercutLabel()
    local netUnit = math.floor((unitSellPrice * Data.AH_TAX_MULTIPLIER) + 0.5)

    tooltip:AddDoubleLine(
        Tr("Prix HV actuel (min) :", "Current AH min:"),
        FormatCoins(lowestBuyout),
        0.78, 0.81, 0.85, 1, 1, 1
    )
    tooltip:AddDoubleLine(
        TrF("Ton prix unitaire (%s) :", "Your unit price (%s):", undercutLabel),
        FormatCoins(unitSellPrice),
        0.78, 0.81, 0.85, 1, 1, 1
    )
    tooltip:AddDoubleLine(
        Tr("Gain net / unité (-5% HV) :", "Net / unit (-5% AH):"),
        FormatCoins(netUnit),
        0.78, 0.81, 0.85, 1, 1, 1
    )

    -- Bag stock summary
    local totalInBags = Selling:GetBagCountForItemID(itemID)
    if totalInBags > 0 then
        local totalNet = math.floor((unitSellPrice * totalInBags * Data.AH_TAX_MULTIPLIER) + 0.5)
        tooltip:AddDoubleLine(
            TrF("|cffA3E635Tout vendre (x%d) :|r", "|cffA3E635Sell all (x%d):|r", totalInBags),
            "|cffA3E635" .. FormatCoins(totalNet) .. Tr(" nets|r", " net|r"),
            0.64, 0.90, 0.21, 0.64, 0.90, 0.21
        )
    else
        tooltip:AddLine(Tr("En sacs : 0", "In bags: 0"), 0.55, 0.58, 0.64)
    end

    -- Historical trend & best-hour advisor (7-day rolling window)
    if Core.GetMaterialPriceTrend then
        local trend = Core:GetMaterialPriceTrend(mat.key, "7D")
        if trend and trend.sampleCount >= 2 then
            tooltip:AddDoubleLine(
                Tr("Tendance (7j) :", "Trend (7d):"),
                (trend.adviceColor or "|cff9CA3AF") .. (trend.adviceText or "") .. "|r",
                0.78, 0.81, 0.85, 1, 1, 1
            )
            if trend.avgPrice and trend.avgPrice > 0 then
                local avgLine = FormatCoins(trend.avgPrice)
                if trend.minPrice and trend.maxPrice and trend.minPrice < trend.maxPrice then
                    avgLine = avgLine .. " |cff6B7280(" .. FormatCoins(trend.minPrice) .. " - " .. FormatCoins(trend.maxPrice) .. ")|r"
                end
                tooltip:AddDoubleLine(
                    Tr("Moyenne 7j :", "7d average:"),
                    avgLine,
                    0.65, 0.69, 0.74, 0.90, 0.92, 0.95
                )
            end
            if trend.bestHour ~= nil and trend.hoursObserved >= 3 and trend.bestHourPrice then
                local diffTag = (trend.bestHourDiffPct and trend.bestHourDiffPct >= 1) and string.format(" (+%.0f%%)", trend.bestHourDiffPct) or ""
                tooltip:AddDoubleLine(
                    Tr("Meilleure heure :", "Best hour to sell:"),
                    string.format("|cffA3E635%02dh|r |cff9CA3AF(%s%s)|r", trend.bestHour, FormatCoins(trend.bestHourPrice), diffTag),
                    0.65, 0.69, 0.74, 1, 1, 1
                )
            end
        end
    end

    -- Essence arbitrage reminder
    local pair = Data.ESSENCE_PAIR_BY_GREATER_KEY[mat.key] or Data.ESSENCE_PAIR_BY_LESSER_KEY[mat.key]
    if pair then
        local arb = Data:CalculateEssenceArbitrage(pair, prices)
        if arb and (arb.action == "SPLIT" or arb.action == "COMBINE") and arb.netGain and arb.netGain > 0 then
            tooltip:AddLine(TrF(
                "|cffF59E0BArbitrage conseillé :|r |cffA3E635%s (+%s nets/Sup)|r",
                "|cffF59E0BRecommended arbitrage:|r |cffA3E635%s (+%s net/Greater)|r",
                arb.recommendation,
                FormatCoins(arb.netGain)
            ), 1, 1, 1, true)
        end
    end

    -- Scan freshness
    local updatedAt = (type(entry) == "table" and entry.updatedAt) or (Core.db and Core.db.lastMaterialsScan)
    tooltip:AddLine(Tr("Prix HV : ", "AH Prices: ") .. Data:FormatTimestamp(updatedAt), 0.50, 0.53, 0.59)

    tooltip:Show()
end

--- Appends per-component DE probabilities, material names, average yields & net gold contributions
--- to any GameTooltip (shared across Bag/AH tooltips, Sniper deal rows, and Disenchant bag rows).
function Tooltip:AppendDEComponentLines(tooltip, bracketId, isWeapon, isRare, itemLevel)
    if not tooltip then
        return
    end
    if isRare then
        local shardKey
        if itemLevel and itemLevel >= 21 and itemLevel <= 25 then
            shardKey = "small_glimmering"
        else
            local br = bracketId and Data.BRACKETS_BY_ID[bracketId] or (itemLevel and Data:GetBracketForItemLevel(itemLevel))
            shardKey = br and br.rareShardKey or nil
        end
        if shardKey then
            local matName = Data:GetMaterialDisplayName(shardKey)
            local iconTag = GetMaterialIconTag(shardKey)
            local unitP = Data:GetMaterialPrice(shardKey, Core.db and Core.db.prices)
            local netVal = unitP and math.floor((unitP * Data.AH_TAX_MULTIPLIER) + 0.5) or nil
            tooltip:AddDoubleLine(
                string.format("%s|cff60A5FA100%%|r %s |cff9CA3AFx1|r", iconTag, matName),
                netVal and FormatCoins(netVal) or "|cff6B7280—|r",
                0.90, 0.92, 0.95, 1, 1, 1
            )
        end
        return
    end

    local bracket = (bracketId and Data.BRACKETS_BY_ID[bracketId]) or (itemLevel and Data:GetBracketForItemLevel(itemLevel))
    if not bracket then
        return
    end

    local useSalvager = Core:IsSalvagerEVEnabled()
    local comps = (isWeapon and bracket.weaponComponents) or bracket.components
    -- Display highest-probability component first so the main drop stands out immediately
    local ordered = {}
    for _, c in ipairs(comps) do
        ordered[#ordered + 1] = c
    end
    table.sort(ordered, function(a, b)
        return (a.prob or 0) > (b.prob or 0)
    end)

    for _, comp in ipairs(ordered) do
        local displayKey = comp.displayKey or comp.key
        local matName = Data:GetMaterialDisplayName(displayKey)
        local iconTag = GetMaterialIconTag(displayKey)
        local prob = comp.prob or 0
        local activeCoeff = useSalvager and comp.coeff or (comp.baseCoeff or comp.coeff)
        local rangeTag = GetComponentQtyRangeTag(comp, useSalvager)
        local unitEffPrice = Data:GetEffectiveMaterialPrice(comp.key, Core.db and Core.db.prices)
        local contribNet = unitEffPrice and math.floor((unitEffPrice * activeCoeff * Data.AH_TAX_MULTIPLIER) + 0.5) or nil

        local probColor = (prob >= 70) and "|cffA3E635" or ((prob >= 15) and "|cffF3F4F6" or "|cff9CA3AF")
        tooltip:AddDoubleLine(
            string.format("%s%s%d%%|r %s |cff9CA3AF%s|r", iconTag, probColor, prob, matName, rangeTag),
            contribNet and FormatCoins(contribNet) or "|cff6B7280—|r",
            0.90, 0.92, 0.95, 1, 1, 1
        )
    end
end

-- ============================================================================
-- 2. Uncommon Green Armor Disenchanting Tooltip (Arcane Salvager EV)
-- ============================================================================
function Tooltip:AddDisenchantTooltip(tooltip, itemLink, itemID)
    if Core.db and Core.db.enableDETooltip == false then
        return
    end

    local lookup = itemLink or itemID
    if not lookup then
        return
    end

    local isValidItem, itemLevel, bracket, isWeapon = Data:ValidateSnipeItem(lookup, nil, true)
    if not isValidItem or not bracket then
        return
    end

    local _, _, _, _, _, _, _, _, _, _, sellPrice = Data.GetItemInfo(lookup)
    sellPrice = sellPrice or 0

    tooltip.ssProcessed = true

    -- Separator + Lime Green Header
    local useSalvager = Core:IsSalvagerEVEnabled()
    local modeTag = useSalvager and "Arcane Salvager" or Tr("Base sans Salvateur", "Base / No Salvager")
    tooltip:AddLine(" ")
    if isWeapon then
        tooltip:AddLine(TrF("|cffA3E635SalvageSniper — Désenchantement Arme (%s)|r", "|cffA3E635SalvageSniper — Weapon Disenchant (%s)|r", modeTag))
    else
        tooltip:AddLine(TrF("|cffA3E635SalvageSniper — Désenchantement (%s)|r", "|cffA3E635SalvageSniper — Disenchant (%s)|r", modeTag))
    end

    local evNet, maxBuyout = Core:GetBracketMetrics(bracket.id, isWeapon)
    if not evNet or evNet <= 0 then
        tooltip:AddLine(Tr("Prix HV manquants (ouvre l'HV > MAJ Compos)", "Missing AH prices (open AH > Scan Mats)"), 0.61, 0.64, 0.69)
        tooltip:Show()
        return
    end

    -- Drop probabilities & average quantities (highest probability first, Arcane Salvager aware)
    self:AppendDEComponentLines(tooltip, bracket.id, isWeapon, false, itemLevel)

    -- Net EV, Sniper Max Buyout & NPC Sell Price
    tooltip:AddDoubleLine(
        Tr("EV nette DE (-5% HV) :", "Net DE EV (-5% AH):"),
        "|cffD9F99D" .. FormatCoins(evNet) .. "|r",
        0.78, 0.81, 0.85, 1, 1, 1
    )
    local minProfitCopper = Core:GetMinProfitCopper()
    if maxBuyout and maxBuyout > 0 then
        local limitLabel
        if minProfitCopper > 0 then
            limitLabel = TrF(
                "Achat max Sniper (-%d%%, min +%s) :",
                "Sniper max buyout (-%d%%, min +%s):",
                Core:GetGlobalMargin(),
                FormatCoins(minProfitCopper)
            )
        else
            limitLabel = TrF("Achat max Sniper (-%d%%) :", "Sniper max buyout (-%d%%):", Core:GetGlobalMargin())
        end
        tooltip:AddDoubleLine(
            limitLabel,
            FormatCoins(maxBuyout),
            0.78, 0.81, 0.85, 1, 1, 1
        )
    elseif maxBuyout == 0 and minProfitCopper > 0 then
        tooltip:AddDoubleLine(
            Tr("Achat max Sniper :", "Sniper max buyout:"),
            TrF("|cffEF4444Sous profit min (+%s)|r", "|cffEF4444Below min profit (+%s)|r", FormatCoins(minProfitCopper)),
            0.78, 0.81, 0.85, 1, 1, 1
        )
    end
    if sellPrice > 0 then
        tooltip:AddDoubleLine(
            Tr("Prix marchand PNJ :", "Vendor sell price:"),
            FormatCoins(sellPrice),
            0.78, 0.81, 0.85, 1, 1, 1
        )
    end

    -- Clear DE vs NPC Recommendation
    if evNet >= sellPrice then
        local gainVsNpc = evNet - sellPrice
        if sellPrice > 0 then
            tooltip:AddLine(
                Tr("|cffA3E635Recommandation : Désenchanter (+", "|cffA3E635Recommendation: Disenchant (+") .. FormatCoins(gainVsNpc) .. Tr(" vs PNJ)|r", " vs Vendor)|r"),
                0.64, 0.90, 0.21
            )
        else
            tooltip:AddLine(
                Tr("|cffA3E635Recommandation : Désenchanter|r", "|cffA3E635Recommendation: Disenchant|r"),
                0.64, 0.90, 0.21
            )
        end
    else
        local gainVsDE = sellPrice - evNet
        tooltip:AddLine(
            Tr("|cffFB923CRecommandation : Vendre au PNJ (+", "|cffFB923CRecommendation: Sell to Vendor (+") .. FormatCoins(gainVsDE) .. " vs DE)|r",
            0.98, 0.57, 0.24
        )
    end

    -- Multi-copy bag total when player holds > 1 copy in bags
    local bagCount = Data.GetItemCount(lookup)
    if bagCount > 1 then
        tooltip:AddLine(TrF(
            "En sacs (x%d) : EV totale %s  |  PNJ %s",
            "In bags (x%d): Total EV %s  |  Vendor %s",
            bagCount,
            FormatCoins(evNet * bagCount),
            FormatCoins(sellPrice * bagCount)
        ), 0.72, 0.76, 0.82)
    end

    tooltip:Show()
end

-- ============================================================================
-- Main Tooltip Dispatcher
-- ============================================================================
function Tooltip:OnTooltipSetItem(tooltip, tooltipData)
    if not tooltip or tooltip.ssProcessed or tooltip.ssSuppressHook then
        return
    end

    local itemID, itemLink = ExtractItemFromTooltip(tooltip, tooltipData)
    if not itemID and not itemLink then
        return
    end

    -- Route 1: One of the 19 tracked enchanting materials
    local mat = itemID and Data.MATERIALS_BY_ID[itemID] or nil
    if mat then
        self:AddMaterialTooltip(tooltip, mat, itemID)
        return
    end

    -- Route 2: Eligible Uncommon (Green) standard armor for Disenchanting
    self:AddDisenchantTooltip(tooltip, itemLink, itemID)
end

-- ============================================================================
-- Hook Installation (Dual Engine: WoW Forever 12.x + Classic Era)
-- ============================================================================
local function ResetTooltipFlag(self)
    self.ssProcessed = false
end

local function HookClearScripts(tt)
    if not tt or not tt.HasScript then
        return
    end
    if tt:HasScript("OnTooltipCleared") then
        tt:HookScript("OnTooltipCleared", ResetTooltipFlag)
    end
    if tt:HasScript("OnHide") then
        tt:HookScript("OnHide", ResetTooltipFlag)
    end
end

HookClearScripts(GameTooltip)
HookClearScripts(ItemRefTooltip)

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
    -- Modern WoW 10.0.2+ / WoW Forever 12.x
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip == GameTooltip or tooltip == ItemRefTooltip then
            Tooltip:OnTooltipSetItem(tooltip, data)
        end
    end)
else
    -- Legacy Classic Era (1.15.x)
    local function HookLegacySetItem(tt)
        if tt and tt.HasScript and tt:HasScript("OnTooltipSetItem") then
            tt:HookScript("OnTooltipSetItem", function(self)
                Tooltip:OnTooltipSetItem(self, nil)
            end)
        end
    end
    HookLegacySetItem(GameTooltip)
    HookLegacySetItem(ItemRefTooltip)
end
