local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF
local Data = NS.Data
local Core = NS.Core

local Selling = {}
NS.Selling = Selling

-- ============================================================================
-- Constants & Conservative Safe Floor Prices (in copper) for Bait Protection
-- Any AH lowestBuyout < 40% of its floor (or < NPC sellPrice) is flagged as
-- suspicious and disabled from auto-posting until manually validated.
-- ============================================================================
local SAFE_FLOOR_PRICES = {
    soul_dust        = 200,   -- 2s floor (40% = 80c)
    vision_dust      = 350,   -- 3.5s
    dream_dust       = 600,   -- 6s
    illusion_dust    = 1500,  -- 15s
    lesser_magic     = 100,   -- 1s
    greater_magic    = 300,   -- 3s
    lesser_astral    = 300,   -- 3s
    greater_astral   = 900,   -- 9s
    lesser_mystic    = 500,   -- 5s
    greater_mystic   = 1500,  -- 15s
    lesser_nether    = 1000,  -- 10s
    greater_nether   = 3000,  -- 30s
    lesser_eternal   = 3000,  -- 30s
    greater_eternal  = 9000,  -- 90s
    small_glimmering = 800,   -- 8s
    large_glimmering = 1500,  -- 15s
    small_glowing    = 1200,  -- 12s
    large_glowing    = 2500,  -- 25s
    small_radiant    = 2500,  -- 25s
    large_radiant    = 4500,  -- 45s
    small_brilliant  = 3000,  -- 30s
    large_brilliant  = 8000,  -- 80s
}

-- ============================================================================
-- Container API Compatibility Wrappers (WoW Forever 12.x + Classic Era)
-- ============================================================================
local function GetContainerNumSlotsCompat(bag)
    if C_Container and C_Container.GetContainerNumSlots then
        return C_Container.GetContainerNumSlots(bag) or 0
    elseif GetContainerNumSlots then
        return GetContainerNumSlots(bag) or 0
    end
    return 0
end

local function GetContainerItemInfoCompat(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if not info then
            return nil, 0, false, nil
        end
        return info.hyperlink, info.stackCount or 1, info.isLocked and true or false, info.itemID
    elseif GetContainerItemInfo then
        local _, count, locked = GetContainerItemInfo(bag, slot)
        local link = GetContainerItemLink and GetContainerItemLink(bag, slot) or nil
        if not link then
            return nil, 0, false, nil
        end
        local itemID = tonumber(link:match("item:(%d+)"))
        return link, count or 1, locked and true or false, itemID
    end
    return nil, 0, false, nil
end

local function PickupContainerItemCompat(bag, slot)
    if C_Container and C_Container.PickupContainerItem then
        C_Container.PickupContainerItem(bag, slot)
    elseif PickupContainerItem then
        PickupContainerItem(bag, slot)
    end
end

-- ============================================================================
-- State
-- ============================================================================
Selling.items = {}                 -- Array of grouped bag enchanting materials
Selling.ownedItems = {}            -- Legacy/grouped active AH auctions (kept for compat)
Selling.ownedListings = {}         -- Array of individual owned auctions (UNDERCUT -> OK -> SOLD)
Selling.ownedFilter = "ALL"        -- "ALL" | "UNDERCUT" | "SOLD"
Selling.ownedStats = {
    totalListings = 0,
    totalUnits = 0,
    totalGross = 0,
    totalNet = 0,
    undercutCount = 0,
    undercutUnits = 0,
    soldCount = 0,
    soldUnits = 0,
    soldGross = 0,
    soldNet = 0,
    updatedAt = 0,
}
Selling.checkedState = {}          -- [matKey] = boolean
Selling.manualOverrides = {}       -- [matKey] = true if user manually approved a suspicious line
Selling.stackOverrides = {}        -- [matKey] = "MAX" | "5" | "1" | nil (nil = follow global)
Selling.depthQueue = {}            -- Distinct itemIDs queued for undercut volume depth lookup
Selling.depthInFlightItemID = nil
Selling.depthSentAt = 0
Selling.depthCheckedAt = {}        -- [itemID] = time() of last depth check
Selling.pendingUntil = {}          -- [itemID] = GetTime() + cooldown to prevent double-post on rapid scroll
Selling.pendingCancelIDs = {}      -- [auctionID or legacyKey] = GetTime() + cooldown to prevent double-cancel
Selling.recentlyCanceledIDs = {}   -- [auctionID] = GetTime() + 15 tombstone so stale client AH cache never resurrects canceled rows
Selling.lastCancelAuctionID = nil
Selling.pendingOwnedQueryAt = 0    -- Deferred retry timestamp when QueryOwnedAuctions hits AH throttle right after cancel
Selling.arbitrageTips = {}         -- Array of actionable essence conversion tips for items in bags
Selling.convertItems = {}          -- Array of convertible essence rows in bags (for Convert sub-tab & wheel)
Selling.convertCheckedState = {}   -- [pairId..":"..action] = boolean
Selling.convertSummary = {
    recommendedClicks = 0,
    checkedClicks = 0,
    totalClicks = 0,
    recommendedGain = 0,
    checkedGain = 0,
}
Selling.postBtn = nil              -- SalvageSniperPostBtn
Selling.convertBtn = nil           -- SalvageSniperConvertBtn (SecureActionButtonTemplate)
Selling.pendingConvertTargetUpdate = false
Selling.wheelOwner = nil           -- Dedicated owner frame for ClearOverrideBindings
Selling.wheelBindingsActive = false
Selling.wheelBoundModifier = nil
Selling.wheelBoundTarget = nil
Selling.pendingWheelClear = false
Selling.sessionPostedCount = 0
Selling.needsRescanOnCache = false

-- ============================================================================
-- Dedicated Wheel Post Button & Override Binding Management
-- 1 wheel notch = 1 hardware event = 1 post call (Blizzard ToS compliant)
-- ============================================================================
function Selling:InitPostButton()
    if self.postBtn then
        return
    end

    local owner = CreateFrame("Frame", "SalvageSniperSellWheelOwner", UIParent)
    self.wheelOwner = owner

    local btn = CreateFrame("Button", "SalvageSniperPostBtn", UIParent)
    btn:SetSize(1, 1)
    btn:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -300, -300)
    btn:RegisterForClicks("AnyDown", "AnyUp")
    local lastPostClick = 0
    btn:SetScript("OnClick", function()
        local now = GetTime()
        if (now - lastPostClick) < 0.05 then
            return
        end
        lastPostClick = now
        if NS.UI and NS.UI.sellSubTab == "OWNED" then
            Selling:CancelNextUndercut(true)
        else
            Selling:PostFirstCheckedItem(true)
        end
    end)
    btn:Show()
    self.postBtn = btn
    self:InitConvertButton()
end

--- Dedicated SecureActionButton for mousewheel essence conversion (/use item:<id>).
--- Targets by itemID (immune to bag-addon layout shifts) and bypasses AH right-click hijack.
function Selling:InitConvertButton()
    if self.convertBtn then
        return
    end

    local cbtn = CreateFrame("Button", "SalvageSniperConvertBtn", UIParent, "SecureActionButtonTemplate")
    cbtn:SetSize(1, 1)
    cbtn:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -320, -320)
    -- Register LeftButtonDown only so 1 wheel notch executes strictly 1 /use conversion
    cbtn:RegisterForClicks("LeftButtonDown")
    cbtn:SetAttribute("type", "macro")
    cbtn:SetAttribute("macrotext", "")
    cbtn:Show()
    self.convertBtn = cbtn
end

function Selling:BuildConvertMacroText(entry)
    if not entry or not entry.sourceItemID then
        return ""
    end
    return "/use item:" .. tostring(entry.sourceItemID)
end

function Selling:GetFirstCheckedConvertItem()
    for _, entry in ipairs(self.convertItems) do
        if entry.checked and (entry.clicks or 0) > 0 then
            return entry
        end
    end
    return nil
end

function Selling:GetFirstRecommendedConvertItem()
    for _, entry in ipairs(self.convertItems) do
        if entry.isRecommended and (entry.clicks or 0) > 0 then
            return entry
        end
    end
    return self:GetFirstCheckedConvertItem()
end

function Selling:GetConvertSummary()
    return self.convertSummary
end

--- Updates macrotext on SalvageSniperConvertBtn and the Selling banner quick-convert button.
--- Strictly never mutates secure attributes during combat lockdown.
function Selling:UpdateConvertSecureTargets()
    self:InitConvertButton()

    if InCombatLockdown and InCombatLockdown() then
        self.pendingConvertTargetUpdate = true
        return
    end

    self.pendingConvertTargetUpdate = false

    local wheelTarget = self:GetFirstCheckedConvertItem()
    if self.convertBtn then
        self.convertBtn:SetAttribute("type", "macro")
        self.convertBtn:SetAttribute("macrotext", wheelTarget and self:BuildConvertMacroText(wheelTarget) or "")
    end

    if NS.UI and NS.UI.sellBannerConvertBtn then
        local bannerTarget = self:GetFirstRecommendedConvertItem()
        NS.UI.sellBannerConvertBtn:SetAttribute("type", "macro")
        NS.UI.sellBannerConvertBtn:SetAttribute("macrotext", bannerTarget and self:BuildConvertMacroText(bannerTarget) or "")
    end
end

function Selling:IsWheelModifierPressed()
    local mod = (Core.db and Core.db.settings and Core.db.settings.sellWheelModifier) or "CTRL"
    if mod == "CTRL" then
        return (IsControlKeyDown and IsControlKeyDown()) and true or false
    elseif mod == "SHIFT" then
        return (IsShiftKeyDown and IsShiftKeyDown()) and true or false
    end
    return true
end

function Selling:IsWheelModeEligible()
    if not Core.db or not Core.db.settings or not Core.db.settings.sellWheelEnabled then
        return false
    end
    if not (NS.UI and NS.UI.mainFrame and NS.UI.mainFrame:IsShown()) then
        return false
    end
    if NS.UI.activeTab ~= "SELLING" then
        return false
    end
    -- Essence conversion works both with the AH open AND away from the AH
    local isConvertTab = (NS.UI.sellSubTab == "CONVERT")
    if (not isConvertTab) and (not Core:IsAHOpen()) then
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        return false
    end
    return true
end

function Selling:ShouldWheelBeBoundNow()
    if not self:IsWheelModeEligible() then
        return false
    end
    local mod = Core.db.settings.sellWheelModifier or "CTRL"
    if mod == "NONE" then
        return (MouseIsOver and NS.UI and NS.UI.mainFrame and MouseIsOver(NS.UI.mainFrame)) and true or false
    end
    return true
end

function Selling:ClearWheelBindings()
    if InCombatLockdown and InCombatLockdown() then
        self.pendingWheelClear = true
        return
    end
    self.pendingWheelClear = false
    if self.wheelOwner and ClearOverrideBindings then
        ClearOverrideBindings(self.wheelOwner)
    end
    local wasActive = self.wheelBindingsActive
    self.wheelBindingsActive = false
    self.wheelBoundModifier = nil
    self.wheelBoundTarget = nil
    if wasActive then
        Core:Debug("Raccourcis Vente molette désactivés (ClearOverrideBindings).")
    end
    if NS.UI then
        NS.UI:UpdateDEWheelPassThrough()
        NS.UI:UpdateSellFooter()
        NS.UI:RefreshSellingList()
    end
end

function Selling:UpdateWheelBindings()
    self:InitPostButton()
    self:UpdateConvertSecureTargets()

    if InCombatLockdown and InCombatLockdown() then
        if self.wheelBindingsActive then
            self.pendingWheelClear = true
        end
        if NS.UI then
            NS.UI:UpdateSellFooter()
        end
        return
    end

    if self:ShouldWheelBeBoundNow() then
        local mod = Core.db.settings.sellWheelModifier or "CTRL"
        local isConvertTab = (NS.UI and NS.UI.sellSubTab == "CONVERT")
        local targetBtnName = isConvertTab and "SalvageSniperConvertBtn" or "SalvageSniperPostBtn"
        if not self.wheelBindingsActive or self.wheelBoundModifier ~= mod or self.wheelBoundTarget ~= targetBtnName then
            if ClearOverrideBindings then
                ClearOverrideBindings(self.wheelOwner)
            end
            local prefix = ""
            if mod == "CTRL" then
                prefix = "CTRL-"
            elseif mod == "SHIFT" then
                prefix = "SHIFT-"
            end
            if SetOverrideBindingClick then
                SetOverrideBindingClick(self.wheelOwner, true, prefix .. "MOUSEWHEELUP", targetBtnName, "LeftButton")
                SetOverrideBindingClick(self.wheelOwner, true, prefix .. "MOUSEWHEELDOWN", targetBtnName, "LeftButton")
                self.wheelBindingsActive = true
                self.wheelBoundModifier = mod
                self.wheelBoundTarget = targetBtnName
                self.pendingWheelClear = false
                Core:Debug("Raccourcis Vente molette activés : " .. prefix .. "MOUSEWHEELUP/DOWN -> " .. targetBtnName)
            end
            if NS.UI then
                NS.UI:UpdateDEWheelPassThrough()
                NS.UI:UpdateSellFooter()
                NS.UI:RefreshSellingList()
            end
        end
    else
        if self.wheelBindingsActive or self.pendingWheelClear then
            self:ClearWheelBindings()
        elseif NS.UI then
            NS.UI:UpdateDEWheelPassThrough()
            NS.UI:UpdateSellFooter()
        end
    end
end

-- ============================================================================
-- Undercut, Bait Protection & Stack Plan Calculations
-- ============================================================================
function Selling:GetUndercutLabel()
    local mode = (Core.db and Core.db.undercutMode) or "COPPER"
    local val = (Core.db and Core.db.undercutValue) or 1
    if mode == "ALIGN" or val <= 0 then
        return Tr("aligné", "match")
    elseif mode == "SILVER" then
        return string.format("-%d%s", val, Data.COIN_SILVER)
    else
        return string.format("-%d%s", val, Data.COIN_COPPER)
    end
end

--- Counts total units of a specific itemID currently in player bags (including Reagent/Enchanting bag).
function Selling:GetBagCountForItemID(targetItemID)
    if not targetItemID then
        return 0
    end
    local total = 0
    local maxBag = Core:GetMaxBagIndex()
    for bag = 0, maxBag do
        local numSlots = GetContainerNumSlotsCompat(bag)
        for slot = 1, numSlots do
            local link, count, _, itemID = GetContainerItemInfoCompat(bag, slot)
            if (link or itemID) and count and count > 0 then
                if not itemID and link then
                    itemID = tonumber(link:match("item:(%d+)"))
                end
                if itemID == targetItemID then
                    total = total + count
                end
            end
        end
    end
    return total
end

function Selling:CalculateUnitSellPrice(lowestBuyout)
    if not lowestBuyout or lowestBuyout <= 0 then
        return nil
    end
    local mode = (Core.db and Core.db.undercutMode) or "COPPER"
    local val = (Core.db and Core.db.undercutValue) or 1

    if mode == "ALIGN" or val <= 0 then
        return math.floor(lowestBuyout + 0.5)
    elseif mode == "SILVER" then
        return math.max(1, math.floor(lowestBuyout - (val * 100) + 0.5))
    else
        -- COPPER
        return math.max(1, math.floor(lowestBuyout - val + 0.5))
    end
end

local BAIT_DROP_THRESHOLD = 0.85 -- Flag >= 15% sudden drop vs rolling ref, essence pair, or depth wall
local BAIT_WALL_MAX_QTY = 3      -- Tiny 1..3 unit listing >= 15% below next price tier = classic bait

--- Evaluates whether an AH price is missing or suspiciously low (4-layer dynamic bait protection):
---   1. Static safety floor & NPC vendor check
---   2. Rolling historical reference price drop (>= 15% below recent normal price)
---   3. Essence conversion cross-check (>= 15% below 3x Lesser or Greater/3, guarded against inflated partner)
---   4. Live commodity depth wall check (<= 3 units listed >= 15% below tier 2)
--- @return boolean isSuspicious, string|nil shortReason, string|nil detailReason, number|nil refPrice
function Selling:CheckBaitProtection(matKey, lowestBuyout, unitSellPrice, npcSellPrice, itemID)
    if not lowestBuyout or lowestBuyout <= 0 then
        return true, Tr("Absent HV", "Not on AH"), nil, nil
    end
    if npcSellPrice and npcSellPrice > 0 and lowestBuyout < npcSellPrice then
        return true, Tr("Sous prix PNJ", "Below vendor"), nil, nil
    end
    if not unitSellPrice or unitSellPrice <= 0 then
        return true, Tr("Prix invalide", "Invalid price"), nil, nil
    end
    if npcSellPrice and npcSellPrice > 0 and unitSellPrice < npcSellPrice then
        return true, Tr("Undercut < PNJ", "Undercut < vendor"), nil, nil
    end

    local priceEntry = (Core.db and Core.db.prices and type(Core.db.prices[matKey]) == "table") and Core.db.prices[matKey] or nil
    local refPrice = (priceEntry and type(priceEntry.refPrice) == "number" and priceEntry.refPrice > 0) and priceEntry.refPrice or nil

    -- Layer 1: Static extreme safety floor
    local floorPrice = SAFE_FLOOR_PRICES[matKey]
    if floorPrice and lowestBuyout < math.floor(floorPrice * 0.40) then
        return true, Tr("Appât ? (plancher)", "Bait? (floor)"), TrF("Prix HV (%s) très inférieur au plancher de sécurité.", "AH price (%s) is far below the safety floor.", Data:FormatMoneyPlain(lowestBuyout)), refPrice
    end

    -- Layer 2: Dynamic rolling reference price drop (>= 15%)
    if refPrice and lowestBuyout < math.floor(refPrice * BAIT_DROP_THRESHOLD) then
        local dropPct = math.floor((((refPrice - lowestBuyout) / refPrice) * 100) + 0.5)
        local shortMsg = TrF("Appât ? (-%d%%)", "Bait? (-%d%%)", dropPct)
        local detailMsg = TrF(
            "Chute brutale de -%d%% : %s vs prix habituel %s.",
            "Sudden -%d%% drop: %s vs usual price %s.",
            dropPct,
            Data:FormatMoneyPlain(lowestBuyout),
            Data:FormatMoneyPlain(refPrice)
        )
        return true, shortMsg, detailMsg, refPrice
    end

    -- Layer 3: Essence pair cross-check (1 Greater <-> 3 Lesser free conversion)
    if Core.db and Core.db.prices then
        local greaterPair = Data.ESSENCE_PAIR_BY_GREATER_KEY[matKey]
        if greaterPair then
            local lesserP = Data:GetMaterialPrice(greaterPair.lesserKey, Core.db.prices)
            local lesserEntry = Core.db.prices[greaterPair.lesserKey]
            local lesserRef = (type(lesserEntry) == "table" and type(lesserEntry.refPrice) == "number" and lesserEntry.refPrice > 0) and lesserEntry.refPrice or nil
            local partnerInflated = (lesserP and lesserRef and lesserP > math.floor(lesserRef * 1.30)) and true or false
            if lesserP and lesserP > 0 and not partnerInflated then
                local equivGreater = lesserP * 3
                if lowestBuyout < math.floor(equivGreater * BAIT_DROP_THRESHOLD) then
                    local dropPct = math.floor((((equivGreater - lowestBuyout) / equivGreater) * 100) + 0.5)
                    local shortMsg = TrF("Appât ? (-%d%% conv.)", "Bait? (-%d%% conv.)", dropPct)
                    local detailMsg = TrF(
                        "Prix (%s) inférieur de -%d%% à 3x Inférieure (%s).",
                        "Price (%s) is -%d%% below 3x Lesser (%s).",
                        Data:FormatMoneyPlain(lowestBuyout),
                        dropPct,
                        Data:FormatMoneyPlain(equivGreater)
                    )
                    return true, shortMsg, detailMsg, equivGreater
                end
            end
        else
            local lesserPair = Data.ESSENCE_PAIR_BY_LESSER_KEY[matKey]
            if lesserPair then
                local greaterP = Data:GetMaterialPrice(lesserPair.greaterKey, Core.db.prices)
                local greaterEntry = Core.db.prices[lesserPair.greaterKey]
                local greaterRef = (type(greaterEntry) == "table" and type(greaterEntry.refPrice) == "number" and greaterEntry.refPrice > 0) and greaterEntry.refPrice or nil
                local partnerInflated = (greaterP and greaterRef and greaterP > math.floor(greaterRef * 1.30)) and true or false
                if greaterP and greaterP > 0 and not partnerInflated then
                    local equivLesser = math.floor((greaterP / 3) + 0.5)
                    if equivLesser > 0 and lowestBuyout < math.floor(equivLesser * BAIT_DROP_THRESHOLD) then
                        local dropPct = math.floor((((equivLesser - lowestBuyout) / equivLesser) * 100) + 0.5)
                        local shortMsg = TrF("Appât ? (-%d%% conv.)", "Bait? (-%d%% conv.)", dropPct)
                        local detailMsg = TrF(
                            "Prix (%s) inférieur de -%d%% à Supérieure / 3 (%s).",
                            "Price (%s) is -%d%% below Greater / 3 (%s).",
                            Data:FormatMoneyPlain(lowestBuyout),
                            dropPct,
                            Data:FormatMoneyPlain(equivLesser)
                        )
                        return true, shortMsg, detailMsg, equivLesser
                    end
                end
            end
        end
    end

    -- Layer 4: Live commodity depth wall check (1..3 bait units >= 15% below tier 2)
    if itemID and Core.db and Core.db.marketPrices and Core.db.marketPrices[itemID] then
        local mp = Core.db.marketPrices[itemID]
        local tiers = type(mp.tiers) == "table" and mp.tiers or nil
        local tiersFresh = tiers and #tiers >= 2 and (mp.tiersUpdatedAt or 0) > 0 and (mp.tiersUpdatedAt >= (mp.updatedAt or 0))
        if tiersFresh then
            local t1, t2 = tiers[1], tiers[2]
            if t1 and t2 and t1.price and t2.price and t2.price > 0
                and t1.price == lowestBuyout
                and (t1.qty or 0) > 0 and (t1.qty or 0) <= BAIT_WALL_MAX_QTY
                and t1.price < math.floor(t2.price * BAIT_DROP_THRESHOLD) then
                local dropPct = math.floor((((t2.price - t1.price) / t2.price) * 100) + 0.5)
                local shortMsg = TrF("Appât ? (x%d -%d%%)", "Bait? (x%d -%d%%)", t1.qty, dropPct)
                local detailMsg = TrF(
                    "Seulement %d unité(s) à %s (-%d%% sous le palier suivant à %s).",
                    "Only %d unit(s) at %s (-%d%% below next tier at %s).",
                    t1.qty,
                    Data:FormatMoneyPlain(t1.price),
                    dropPct,
                    Data:FormatMoneyPlain(t2.price)
                )
                return true, shortMsg, detailMsg, t2.price
            end
        end
    end

    return false, nil, nil, refPrice
end

function Selling:GetEffectiveStackMode(matKey)
    return self.stackOverrides[matKey] or (Core.db and Core.db.settings.sellStackMode) or "MAX"
end

--- Computes how a material's totalCount will be split into stacks.
--- @return number stackSize, number fullStacks, number remainder, string label
function Selling:CalculateStackPlan(totalCount, maxStack, stackMode)
    local maxS = (maxStack and maxStack > 0) and maxStack or 20
    local targetSize
    if stackMode == "1" then
        targetSize = 1
    elseif stackMode == "5" then
        targetSize = math.min(5, maxS)
    else
        targetSize = maxS
    end

    if totalCount <= targetSize then
        return totalCount, 1, 0, string.format("1x%d", totalCount)
    end

    local fullStacks = math.floor(totalCount / targetSize)
    local remainder = totalCount % targetSize
    if remainder > 0 then
        return targetSize, fullStacks, remainder, string.format("%dx%d + %d", fullStacks, targetSize, remainder)
    else
        return targetSize, fullStacks, 0, string.format("%dx%d", fullStacks, targetSize)
    end
end

-- ============================================================================
-- Bag Scan for All 19 Enchanting Materials + Essence Arbitrage Synergy
-- ============================================================================
function Selling:ScanBags()
    Core:EnsureDB()

    local grouped = {} -- [matKey] = { mat, totalCount, slots, sampleLink }
    local hasUncached = false
    local maxBag = Core:GetMaxBagIndex()

    for bag = 0, maxBag do
        local numSlots = GetContainerNumSlotsCompat(bag)
        for slot = 1, numSlots do
            local link, count, locked, itemID = GetContainerItemInfoCompat(bag, slot)
            if (link or itemID) and count and count > 0 then
                if not itemID and link then
                    itemID = tonumber(link:match("item:(%d+)"))
                end
                local mat = itemID and Data.MATERIALS_BY_ID[itemID] or nil
                if mat then
                    local g = grouped[mat.key]
                    if not g then
                        g = {
                            mat = mat,
                            totalCount = 0,
                            slots = {},
                            sampleLink = link,
                        }
                        grouped[mat.key] = g
                    elseif not g.sampleLink and link then
                        g.sampleLink = link
                    end
                    g.totalCount = g.totalCount + count
                    g.slots[#g.slots + 1] = {
                        bag = bag,
                        slot = slot,
                        count = count,
                        isLocked = locked,
                    }
                end
            end
        end
    end

    local results = {}
    local now = GetTime()

    for _, mat in ipairs(Data.MATERIALS) do
        local g = grouped[mat.key]
        if g and g.totalCount > 0 then
            local itemName, itemLink, _, _, _, _, _, itemStackCount, _, itemTexture, sellPrice = Data.GetItemInfo(g.sampleLink or mat.itemID)
            if not itemName then
                hasUncached = true
                Data.RequestLoadItemDataByID(mat.itemID)
            end

            local lowestBuyout = Data:GetMaterialPrice(mat.key, Core.db.prices)
            local unitSellPrice = self:CalculateUnitSellPrice(lowestBuyout)
            local isSuspicious, suspiciousReason, suspiciousDetail, refPrice = self:CheckBaitProtection(mat.key, lowestBuyout, unitSellPrice, sellPrice or 0, mat.itemID)
            local manualOverride = self.manualOverrides[mat.key] and true or false

            -- Default checkbox logic: checked if safe, unchecked if suspicious unless manually overridden
            local isChecked
            if isSuspicious and not manualOverride then
                isChecked = false
            elseif self.checkedState[mat.key] ~= nil then
                isChecked = self.checkedState[mat.key]
            else
                isChecked = true
                self.checkedState[mat.key] = true
            end

            local stackMode = self:GetEffectiveStackMode(mat.key)
            local fallbackMax = (mat.key:find("greater_") or mat.key:find("lesser_")) and 10 or 20
            local maxStack = (itemStackCount and itemStackCount > 0) and itemStackCount or fallbackMax
            local stackSize, fullStacks, remainder, stackLabel = self:CalculateStackPlan(g.totalCount, maxStack, stackMode)

            local totalNet = 0
            if unitSellPrice and unitSellPrice > 0 then
                totalNet = math.floor((unitSellPrice * g.totalCount * Data.AH_TAX_MULTIPLIER) + 0.5)
            end

            local isPending = (self.pendingUntil[mat.itemID] and self.pendingUntil[mat.itemID] > now) and true or false

            results[#results + 1] = {
                matKey = mat.key,
                itemID = mat.itemID,
                itemName = itemName or mat.fallbackName,
                itemLink = itemLink or g.sampleLink,
                texture = itemTexture or select(5, Data.GetItemInfoInstant(mat.itemID)),
                totalCount = g.totalCount,
                slots = g.slots,
                maxStack = maxStack,
                sellPrice = sellPrice or 0,
                lowestBuyout = lowestBuyout,
                unitSellPrice = unitSellPrice,
                totalNet = totalNet,
                isSuspicious = isSuspicious,
                suspiciousReason = suspiciousReason,
                suspiciousDetail = suspiciousDetail,
                refPrice = refPrice,
                manualOverride = manualOverride,
                checked = isChecked,
                stackMode = stackMode,
                stackOverridden = (self.stackOverrides[mat.key] ~= nil),
                stackSize = stackSize,
                fullStacks = fullStacks,
                remainder = remainder,
                stackLabel = stackLabel,
                pending = isPending,
            }
        end
    end

    -- Sort by highest net revenue descending so the most valuable stacks post first
    table.sort(results, function(a, b)
        if a.checked ~= b.checked then
            return a.checked
        end
        if a.totalNet ~= b.totalNet then
            return a.totalNet > b.totalNet
        end
        return a.totalCount > b.totalCount
    end)

    self.items = results
    self.needsRescanOnCache = hasUncached

    -- Compute Essence Arbitrage Synergy tips based on what the player ACTUALLY holds in bags
    self.arbitrageTips = {}
    for _, pair in ipairs(Data.ESSENCE_PAIRS) do
        local arb = Data:CalculateEssenceArbitrage(pair, Core.db.prices)
        if arb and arb.netGain and arb.netGain > 0 then
            local greaterBag = grouped[pair.greaterKey]
            local lesserBag = grouped[pair.lesserKey]
            if arb.action == "SPLIT" and greaterBag and greaterBag.totalCount >= 1 then
                local qty = greaterBag.totalCount
                local gain = arb.netGain * qty
                local tierLbl = Data:GetEssencePairLabel(pair)
                self.arbitrageTips[#self.arbitrageTips + 1] = {
                    pair = pair,
                    action = "SPLIT",
                    gain = gain,
                    text = TrF(
                        "Conseil : Divise %d Essence%s %s sup. avant de vendre (+%s nets)",
                        "Tip: Split %d Greater %s Essence%s before selling (+%s net)",
                        qty,
                        NS.Locale:IsFR() and (qty > 1 and "s" or "") or tierLbl,
                        NS.Locale:IsFR() and tierLbl:lower() or (qty > 1 and "s" or ""),
                        Data:FormatMoney(gain)
                    ),
                }
            elseif arb.action == "COMBINE" and lesserBag and lesserBag.totalCount >= 3 then
                local numCombines = math.floor(lesserBag.totalCount / 3)
                local gain = arb.netGain * numCombines
                local tierLbl = Data:GetEssencePairLabel(pair)
                self.arbitrageTips[#self.arbitrageTips + 1] = {
                    pair = pair,
                    action = "COMBINE",
                    gain = gain,
                    text = TrF(
                        "Conseil : Combine %d Essences %s inf. en %d sup. avant de vendre (+%s nets)",
                        "Tip: Combine %d Lesser %s Essences into %d Greater before selling (+%s net)",
                        numCombines * 3,
                        NS.Locale:IsFR() and tierLbl:lower() or tierLbl,
                        numCombines,
                        Data:FormatMoney(gain)
                    ),
                }
            end
        end
    end

    table.sort(self.arbitrageTips, function(a, b)
        return a.gain > b.gain
    end)

    -- Build interactive Essence Conversion Queue (all convertible essences in bags)
    self:BuildConvertQueue(grouped)
    self:UpdateConvertSecureTargets()

    if NS.UI then
        NS.UI:UpdateTabLabels()
        NS.UI:RefreshSellingList()
    end
end

--- Builds the essence conversion queue from current bag stock & live AH arbitrage.
--- Pre-checks profitable arbitrages by default and prevents COMBINE+SPLIT ping-pong on the same pair.
function Selling:BuildConvertQueue(grouped)
    local rows = {}
    local activeKeys = {}
    local recClicks, chkClicks, totClicks = 0, 0, 0
    local recGain, chkGain = 0, 0

    for _, pair in ipairs(Data.ESSENCE_PAIRS) do
        local arb = Data:CalculateEssenceArbitrage(pair, Core.db.prices)
        local lesserMat = Data.MATERIALS_BY_KEY[pair.lesserKey]
        local greaterMat = Data.MATERIALS_BY_KEY[pair.greaterKey]
        local lesserCount = (grouped[pair.lesserKey] and grouped[pair.lesserKey].totalCount) or 0
        local greaterCount = (grouped[pair.greaterKey] and grouped[pair.greaterKey].totalCount) or 0
        local tierLbl = Data:GetEssencePairLabel(pair)

        local lesserTex = lesserMat and select(5, Data.GetItemInfoInstant(lesserMat.itemID)) or nil
        local greaterTex = greaterMat and select(5, Data.GetItemInfoInstant(greaterMat.itemID)) or nil
        local lesserName = Data:GetMaterialDisplayName(pair.lesserKey)
        local greaterName = Data:GetMaterialDisplayName(pair.greaterKey)

        local function PushOption(action, clicks, sourceCount, sourceMat, sourceName, sourceTex, targetMat, targetName, targetTex)
            local rowKey = pair.id .. ":" .. action
            local oppKey = pair.id .. ":" .. ((action == "COMBINE") and "SPLIT" or "COMBINE")
            activeKeys[rowKey] = true

            local isRecommended = (arb and arb.action == action and arb.netGain and arb.netGain > 0) and true or false
            local gainPerClick = 0
            local gainPct = 0
            local flipPerClick = 0
            local flipRoiPct = 0
            if arb and arb.greaterPrice and arb.threeLesser and arb.greaterPrice > 0 and arb.threeLesser > 0 then
                if action == "COMBINE" then
                    gainPerClick = math.floor(((arb.greaterPrice - arb.threeLesser) * Data.AH_TAX_MULTIPLIER) + 0.5)
                    gainPct = ((arb.greaterPrice - arb.threeLesser) / arb.threeLesser) * 100
                    flipPerClick = math.floor(((arb.greaterPrice * Data.AH_TAX_MULTIPLIER) - arb.threeLesser) + 0.5)
                    flipRoiPct = (flipPerClick / arb.threeLesser) * 100
                else
                    gainPerClick = math.floor(((arb.threeLesser - arb.greaterPrice) * Data.AH_TAX_MULTIPLIER) + 0.5)
                    gainPct = ((arb.threeLesser - arb.greaterPrice) / arb.greaterPrice) * 100
                    flipPerClick = math.floor(((arb.threeLesser * Data.AH_TAX_MULTIPLIER) - arb.greaterPrice) + 0.5)
                    flipRoiPct = (flipPerClick / arb.greaterPrice) * 100
                end
            end
            local totalGain = gainPerClick * clicks
            local totalFlipGain = flipPerClick * clicks

            local isChecked
            if self.convertCheckedState[rowKey] ~= nil then
                isChecked = self.convertCheckedState[rowKey]
            else
                isChecked = isRecommended
                self.convertCheckedState[rowKey] = isChecked
            end
            -- Safety guard: never allow both COMBINE and SPLIT checked on the same essence tier
            if isChecked and self.convertCheckedState[oppKey] then
                if isRecommended then
                    self.convertCheckedState[oppKey] = false
                else
                    isChecked = false
                    self.convertCheckedState[rowKey] = false
                end
            end

            totClicks = totClicks + clicks
            if isRecommended then
                recClicks = recClicks + clicks
                recGain = recGain + totalGain
            end
            if isChecked then
                chkClicks = chkClicks + clicks
                chkGain = chkGain + totalGain
            end

            rows[#rows + 1] = {
                rowKey = rowKey,
                oppKey = oppKey,
                pair = pair,
                tierLabel = tierLbl,
                action = action,
                clicks = clicks,
                sourceCount = sourceCount,
                sourceKey = sourceMat.key,
                sourceItemID = sourceMat.itemID,
                sourceName = sourceName,
                sourceTexture = sourceTex,
                targetKey = targetMat.key,
                targetItemID = targetMat.itemID,
                targetName = targetName,
                targetTexture = targetTex,
                isRecommended = isRecommended,
                gainPerClick = gainPerClick,
                gainPct = gainPct,
                totalGain = totalGain,
                flipPerClick = flipPerClick,
                flipRoiPct = flipRoiPct,
                totalFlipGain = totalFlipGain,
                hasPrices = (arb and arb.action ~= "MISSING") and true or false,
                checked = isChecked,
            }
        end

        if lesserMat and greaterMat and lesserCount >= 3 then
            PushOption("COMBINE", math.floor(lesserCount / 3), lesserCount, lesserMat, lesserName, lesserTex, greaterMat, greaterName, greaterTex)
        end
        if lesserMat and greaterMat and greaterCount >= 1 then
            PushOption("SPLIT", greaterCount, greaterCount, greaterMat, greaterName, greaterTex, lesserMat, lesserName, lesserTex)
        end
    end

    -- Prune stale checked keys for essences no longer in bags
    for k in pairs(self.convertCheckedState) do
        if not activeKeys[k] then
            self.convertCheckedState[k] = nil
        end
    end

    table.sort(rows, function(a, b)
        if a.checked ~= b.checked then
            return a.checked
        end
        if a.isRecommended ~= b.isRecommended then
            return a.isRecommended
        end
        if a.totalGain ~= b.totalGain then
            return a.totalGain > b.totalGain
        end
        return a.clicks > b.clicks
    end)

    self.convertItems = rows
    self.convertSummary = {
        recommendedClicks = recClicks,
        checkedClicks = chkClicks,
        totalClicks = totClicks,
        recommendedGain = recGain,
        checkedGain = chkGain,
    }
end

function Selling:ToggleConvertChecked(entry)
    if not entry then
        return
    end
    local nextState = not entry.checked
    entry.checked = nextState
    self.convertCheckedState[entry.rowKey] = nextState

    -- Prevent COMBINE + SPLIT ping-pong on the exact same essence tier
    if nextState and entry.oppKey then
        self.convertCheckedState[entry.oppKey] = false
        for _, other in ipairs(self.convertItems) do
            if other.rowKey == entry.oppKey then
                other.checked = false
            end
        end
    end

    -- Recompute checked summary counts
    local chkClicks, chkGain = 0, 0
    for _, item in ipairs(self.convertItems) do
        if item.checked then
            chkClicks = chkClicks + (item.clicks or 0)
            chkGain = chkGain + (item.totalGain or 0)
        end
    end
    self.convertSummary.checkedClicks = chkClicks
    self.convertSummary.checkedGain = chkGain

    self:UpdateConvertSecureTargets()
    if NS.UI then
        NS.UI:UpdateSellFooter()
        NS.UI:RefreshSellingList()
    end
end

--- Quick-select for Convert sub-tab: "AUTO" (profitable arbitrages only) or "NONE".
function Selling:ApplyConvertQuickSelect(mode)
    local chkClicks, chkGain = 0, 0
    for _, entry in ipairs(self.convertItems) do
        local state = (mode == "AUTO") and (entry.isRecommended and true or false) or false
        entry.checked = state
        self.convertCheckedState[entry.rowKey] = state
        if state then
            chkClicks = chkClicks + (entry.clicks or 0)
            chkGain = chkGain + (entry.totalGain or 0)
        end
    end
    self.convertSummary.checkedClicks = chkClicks
    self.convertSummary.checkedGain = chkGain

    self:UpdateConvertSecureTargets()
    if NS.UI then
        NS.UI:UpdateSellFooter()
        NS.UI:RefreshSellingList()
    end
end

--- Computes total items and estimated net revenue across bags / checked entries.
function Selling:GetFinancialSummary()
    local totalUnitsInBags = 0
    local checkedUnits = 0
    local checkedNet = 0
    local totalNetAll = 0

    for _, entry in ipairs(self.items) do
        totalUnitsInBags = totalUnitsInBags + entry.totalCount
        totalNetAll = totalNetAll + (entry.totalNet or 0)
        if entry.checked then
            checkedUnits = checkedUnits + entry.totalCount
            checkedNet = checkedNet + (entry.totalNet or 0)
        end
    end

    return totalUnitsInBags, checkedUnits, checkedNet, totalNetAll
end

function Selling:ToggleItemChecked(entry)
    if not entry then
        return
    end
    if entry.isSuspicious and not entry.checked then
        -- User is explicitly validating a suspicious-price line manually
        if not entry.unitSellPrice or entry.unitSellPrice <= 0 then
            Core:Print(Tr("|cffF59E0BImpossible de cocher : aucun prix HV scanné pour ", "|cffF59E0BCannot check: no AH price scanned for ") .. (entry.itemLink or entry.itemName) .. Tr(". Cliquez sur « Actualiser prix » d'abord.|r", ". Click 'Refresh prices' first.|r"))
            return
        end
        self.manualOverrides[entry.matKey] = true
        entry.manualOverride = true
        entry.checked = true
        self.checkedState[entry.matKey] = true
    else
        entry.checked = not entry.checked
        self.checkedState[entry.matKey] = entry.checked
        if not entry.checked then
            self.manualOverrides[entry.matKey] = nil
            entry.manualOverride = false
        end
    end

    if NS.UI then
        NS.UI:RefreshSellingList()
    end
end

function Selling:SetAllChecked(state)
    for _, entry in ipairs(self.items) do
        if state then
            -- Never auto-check suspicious lines on "Tout cocher" (bait protection!)
            if not entry.isSuspicious then
                entry.checked = true
                self.checkedState[entry.matKey] = true
            end
        else
            entry.checked = false
            self.checkedState[entry.matKey] = false
            self.manualOverrides[entry.matKey] = nil
            entry.manualOverride = false
        end
    end
    if NS.UI then
        NS.UI:RefreshSellingList()
    end
end

--- Cycles per-row stack override: Global -> MAX -> 5 -> 1 -> Global.
function Selling:CycleRowStackOverride(entry)
    if not entry then
        return
    end
    local cur = self.stackOverrides[entry.matKey]
    if cur == nil then
        self.stackOverrides[entry.matKey] = "MAX"
    elseif cur == "MAX" then
        self.stackOverrides[entry.matKey] = "5"
    elseif cur == "5" then
        self.stackOverrides[entry.matKey] = "1"
    else
        self.stackOverrides[entry.matKey] = nil
    end
    self:ScanBags()
end

--- Returns the first checked, valid, non-pending item ready to post.
function Selling:GetFirstReadyItem()
    local now = GetTime()
    for _, entry in ipairs(self.items) do
        local isLockedPending = entry.pending or (self.pendingUntil[entry.itemID] and self.pendingUntil[entry.itemID] > now)
        local canPost = entry.checked
            and (not isLockedPending)
            and (entry.unitSellPrice and entry.unitSellPrice > 0)
            and ((not entry.isSuspicious) or entry.manualOverride)
        if canPost then
            return entry
        end
    end
    return nil
end

-- ============================================================================
-- Posting Mechanics (Dual Backend: WoW Forever C_AuctionHouse + Classic Era)
-- Strictly 1 physical click / wheel notch = 1 posting call
-- ============================================================================
function Selling:PostFirstCheckedItem(fromWheel)
    if not Core:IsAHOpen() then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local entry = self:GetFirstReadyItem()
    if not entry then
        return
    end
    self:PostItem(entry, fromWheel)
end

function Selling:PostItem(entry, fromWheel)
    if not entry then
        return
    end
    if not Core:IsAHOpen() then
        Core:Print(Tr("|cffEF4444Ouvrez l'Hôtel des Ventes pour mettre vos composants en vente.|r", "|cffEF4444Open the Auction House to post your materials.|r"))
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        Core:Print(Tr("|cffEF4444Impossible de poster en combat.|r", "|cffEF4444Cannot post auctions in combat.|r"))
        return
    end
    if entry.isSuspicious and not entry.manualOverride then
        Core:Print(Tr("|cffF59E0BProtection anti-appât : cochez manuellement ", "|cffF59E0BBait protection: manually check ") .. (entry.itemLink or entry.itemName) .. Tr(" pour confirmer ce prix.|r", " to confirm this price.|r"))
        return
    end
    if not entry.unitSellPrice or entry.unitSellPrice <= 0 then
        Core:Print(Tr("|cffEF4444Aucun prix valide pour ", "|cffEF4444No valid price for ") .. (entry.itemLink or entry.itemName) .. Tr(". Lancez « Actualiser prix ».|r", ". Click 'Refresh prices'.|r"))
        return
    end

    local now = GetTime()
    if entry.pending or (self.pendingUntil[entry.itemID] and self.pendingUntil[entry.itemID] > now) then
        return
    end

    -- Find best unlocked bag slot containing this material
    local chosenSlot = nil
    for _, s in ipairs(entry.slots) do
        if not s.isLocked and s.count > 0 then
            if not chosenSlot or s.count > chosenSlot.count then
                chosenSlot = s
            end
        end
    end
    if not chosenSlot then
        Core:Print("|cffF59E0BEmplacement temporairement verrouillé, réessayez dans un instant.|r")
        return
    end

    local duration = (Core.db and Core.db.settings.sellDuration) or 2 -- 1=12h, 2=24h, 3=48h
    local unitPrice = entry.unitSellPrice

    -- Mark pending immediately to prevent rapid-scroll double-posts before BAG_UPDATE_DELAYED
    entry.pending = true
    self.pendingUntil[entry.itemID] = now + 1.5

    if Core.useModernAH and C_AuctionHouse and ItemLocation then
        -- Modern C_AuctionHouse (WoW Forever 12.x)
        local itemLoc = ItemLocation:CreateFromBagAndSlot(chosenSlot.bag, chosenSlot.slot)
        if not itemLoc or not itemLoc:IsValid() then
            entry.pending = false
            self.pendingUntil[entry.itemID] = nil
            self:ScanBags()
            return
        end

        local postQty
        if entry.stackMode == "1" then
            postQty = 1
        elseif entry.stackMode == "5" then
            postQty = math.min(5, entry.totalCount)
        else
            -- MAX mode on modern commodity AH: post all units cleanly at once
            postQty = entry.totalCount
        end

        local isCommodity = true
        if C_AuctionHouse.GetItemCommodityStatus and Enum and Enum.ItemCommodityStatus then
            local status = C_AuctionHouse.GetItemCommodityStatus(itemLoc)
            if status == Enum.ItemCommodityStatus.Item then
                isCommodity = false
            end
        end

        if isCommodity and C_AuctionHouse.PostCommodity then
            C_AuctionHouse.PostCommodity(itemLoc, duration, postQty, unitPrice)
        elseif C_AuctionHouse.PostItem then
            postQty = math.min(postQty, chosenSlot.count)
            C_AuctionHouse.PostItem(itemLoc, duration, nil, unitPrice * postQty)
        else
            entry.pending = false
            self.pendingUntil[entry.itemID] = nil
            Core:Print("|cffEF4444API de mise en vente indisponible sur ce client.|r")
            return
        end

        self.sessionPostedCount = self.sessionPostedCount + postQty
        Core:Print(TrF(
            "En vente%s : %dx %s à %s /u (net ~%s)",
            "Posted%s: %dx %s at %s ea (net ~%s)",
            fromWheel and Tr(" (molette)", " (wheel)") or "",
            postQty,
            entry.itemLink or entry.itemName,
            Data:FormatMoney(unitPrice),
            Data:FormatMoney(math.floor((unitPrice * postQty * Data.AH_TAX_MULTIPLIER) + 0.5))
        ))
    else
        -- Legacy Classic Era AH API (StartAuction)
        if not (AuctionFrame and AuctionFrame:IsShown()) or not StartAuction or not ClickAuctionSellItemButton then
            entry.pending = false
            self.pendingUntil[entry.itemID] = nil
            Core:Print("|cffEF4444Ouvrez l'Hôtel des Ventes Classic pour poster.|r")
            return
        end

        if ClearCursor then
            ClearCursor()
        end
        PickupContainerItemCompat(chosenSlot.bag, chosenSlot.slot)
        ClickAuctionSellItemButton()
        if ClearCursor then
            ClearCursor()
        end

        -- Post full stacks of target stackSize (or remainder if totalCount < targetSize)
        local stackSize = entry.stackSize
        local numStacks = entry.fullStacks
        if stackSize > entry.totalCount then
            stackSize = entry.totalCount
            numStacks = 1
        end
        if numStacks < 1 then
            numStacks = 1
        end

        local stackBuyout = unitPrice * stackSize
        StartAuction(stackBuyout, stackBuyout, duration, stackSize, numStacks)

        local postedTotal = stackSize * numStacks
        self.sessionPostedCount = self.sessionPostedCount + postedTotal
        Core:Print(string.format(
            "En vente%s : %dx%d %s à %s /u (%s / pile)",
            fromWheel and " (molette)" or "",
            numStacks,
            stackSize,
            entry.itemLink or entry.itemName,
            Data:FormatMoney(unitPrice),
            Data:FormatMoney(stackBuyout)
        ))
    end

    if NS.UI then
        NS.UI:RefreshSellingList()
    end
end

-- ============================================================================
-- Owned Auctions Tracking, Live Undercut Detection & Safe Cancellation
-- Supports both WoW Forever (C_AuctionHouse) and Classic Era Legacy AH
-- ============================================================================
local function FormatOwnedTimeLeft(seconds, band, isSold)
    if isSold then
        if type(seconds) == "number" and seconds > 0 then
            if seconds >= 3600 then
                return TrF("Boîte %dh%02d", "Mail %dh%02d", math.floor(seconds / 3600), math.floor((seconds % 3600) / 60))
            end
            return TrF("Boîte %02d:%02d", "Mail %02d:%02d", math.floor(seconds / 60), math.floor(seconds % 60))
        end
        return Tr("En route", "In transit")
    end
    if type(seconds) == "number" and seconds > 0 then
        if seconds >= 3600 then
            return string.format("%dh%02d", math.floor(seconds / 3600), math.floor((seconds % 3600) / 60))
        elseif seconds >= 60 then
            return string.format("%dm", math.floor(seconds / 60))
        else
            return "<1m"
        end
    end
    if band == 0 or band == 1 then
        return "<2h"
    elseif band == 2 then
        return "2-12h"
    elseif band == 3 or band == 4 then
        return ">12h"
    end
    return "—"
end

local function GetMarketDataForOwned(itemID, matKey)
    local marketLow = nil
    local marketQty = 0
    local tiers = nil
    local tiersUpdatedAt = 0
    local marketUpdatedAt = 0
    if matKey and Core.db and Core.db.prices then
        marketLow = Data:GetMaterialPrice(matKey, Core.db.prices)
    end
    if itemID and Core.db and Core.db.marketPrices and Core.db.marketPrices[itemID] then
        local mp = Core.db.marketPrices[itemID]
        if (not marketLow or marketLow <= 0) and mp.price and mp.price > 0 then
            marketLow = mp.price
        end
        marketQty = mp.totalQty or 0
        tiers = type(mp.tiers) == "table" and mp.tiers or nil
        tiersUpdatedAt = mp.tiersUpdatedAt or 0
        marketUpdatedAt = mp.updatedAt or 0
    end
    return marketLow, marketQty, tiers, tiersUpdatedAt, marketUpdatedAt
end

--- Computes how many competitor units are listed strictly below myUnitPrice (undercutting),
--- plus total gold cost to buy out those undercuts and competitor units at the exact same price.
local function ComputeUndercutDepth(tiers, myUnitPrice)
    if type(tiers) ~= "table" or #tiers == 0 or not myUnitPrice or myUnitPrice <= 0 then
        return nil, nil, nil, nil
    end
    local aheadQty = 0
    local aheadCost = 0
    local samePriceOtherQty = 0
    local minPrice = nil
    for _, t in ipairs(tiers) do
        local p = t and t.price or 0
        local q = t and t.qty or 0
        local oq = t and t.ownerQty or 0
        if p > 0 and q > 0 then
            if not minPrice or p < minPrice then
                minPrice = p
            end
            local otherQty = math.max(0, q - oq)
            if p < myUnitPrice then
                aheadQty = aheadQty + otherQty
                aheadCost = aheadCost + (otherQty * p)
            elseif p == myUnitPrice then
                samePriceOtherQty = samePriceOtherQty + otherQty
            end
        end
    end
    return aheadQty, aheadCost, samePriceOtherQty, minPrice
end

function Selling:IsDepthPendingForItem(itemID)
    if not itemID then
        return false
    end
    if self.depthInFlightItemID == itemID then
        return true
    end
    for _, qID in ipairs(self.depthQueue) do
        if qID == itemID then
            return true
        end
    end
    return false
end

function Selling:QueueUndercutDepthScan(force)
    if not Core.useModernAH or not Core:IsAHOpen() or not C_AuctionHouse
        or type(C_AuctionHouse.SendSearchQuery) ~= "function"
        or type(C_AuctionHouse.MakeItemKey) ~= "function" then
        return
    end
    Core:EnsureDB()

    local now = time()
    local queued = {}
    if self.depthInFlightItemID then
        queued[self.depthInFlightItemID] = true
    end
    for _, id in ipairs(self.depthQueue) do
        queued[id] = true
    end

    local addedAny = false
    for _, o in ipairs(self.ownedListings) do
        if not o.isSold and o.isUndercut and o.itemID and not queued[o.itemID] then
            local mp = Core.db.marketPrices and Core.db.marketPrices[o.itemID]
            local tiersTs = mp and (mp.tiersUpdatedAt or 0) or 0
            local marketTs = mp and (mp.updatedAt or 0) or 0
            local lastTry = self.depthCheckedAt[o.itemID] or 0
            local needsFresh = force or (tiersTs == 0) or (tiersTs < marketTs)
            if needsFresh and (force or (now - lastTry) >= 12) then
                queued[o.itemID] = true
                self.depthQueue[#self.depthQueue + 1] = o.itemID
                addedAny = true
            end
        end
    end

    if addedAny and NS.UI then
        NS.UI:RefreshSellingList()
    end
end

function Selling:ApplyDepthTiersForItem(itemID, tiers, minPrice, totalQty)
    if not itemID or type(tiers) ~= "table" then
        return
    end
    Core:EnsureDB()
    local now = time()
    if type(Core.db.marketPrices) ~= "table" then
        Core.db.marketPrices = {}
    end
    local prev = Core.db.marketPrices[itemID]
    local resolvedMin = (minPrice and minPrice > 0) and math.floor(minPrice + 0.5) or (prev and prev.price or nil)
    local resolvedTotal = (totalQty and totalQty > 0) and totalQty or (prev and prev.totalQty or 0)

    Core.db.marketPrices[itemID] = {
        price = resolvedMin,
        totalQty = resolvedTotal,
        updatedAt = now,
        tiers = tiers,
        tiersUpdatedAt = now,
    }
    self.depthCheckedAt[itemID] = now

    -- Keep enchanting material cache aligned if this item is one of the 20 tracked materials
    local mat = Data.MATERIALS_BY_ID[itemID]
    if mat and resolvedMin and resolvedMin > 0 then
        Core:RecordMaterialPrice(mat.key, resolvedMin, now)
    end

    local wasInFlight = (self.depthInFlightItemID == itemID)
    if wasInFlight then
        self.depthInFlightItemID = nil
        self.depthSentAt = 0
    end

    -- Re-evaluate owned listings if player has any active auction for this item
    local hasOwned = false
    for _, o in ipairs(self.ownedListings) do
        if not o.isSold and o.itemID == itemID then
            hasOwned = true
            break
        end
    end
    if hasOwned or wasInFlight then
        self:RefreshOwnedMarketStatus(true)
    end
end

function Selling:CountOwnedUnitsAtPrice(itemID, unitPrice)
    local sum = 0
    for _, o in ipairs(self.ownedListings) do
        if not o.isSold and o.itemID == itemID and o.unitPrice == unitPrice then
            sum = sum + (o.quantity or 0)
        end
    end
    return sum
end

function Selling:OnCommoditySearchResultsUpdated(itemID)
    if not itemID or not Core.useModernAH or not C_AuctionHouse then
        return
    end
    local isRelevant = (self.depthInFlightItemID == itemID)
    if not isRelevant then
        for _, o in ipairs(self.ownedListings) do
            if not o.isSold and o.itemID == itemID then
                isRelevant = true
                break
            end
        end
    end
    if not isRelevant then
        return
    end

    local num = C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0
    local tiers = {}
    local minPrice = nil
    local totalQty = 0
    for i = 1, num do
        local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
        if info and info.unitPrice and info.unitPrice > 0 and (info.quantity or 0) > 0 then
            totalQty = totalQty + info.quantity
            if not minPrice or info.unitPrice < minPrice then
                minPrice = info.unitPrice
            end
            if #tiers < 30 then
                local ownerQty = 0
                if type(info.numOwnerItems) == "number" then
                    ownerQty = info.numOwnerItems
                elseif info.containsOwnerItem then
                    ownerQty = math.min(info.quantity, self:CountOwnedUnitsAtPrice(itemID, info.unitPrice))
                end
                tiers[#tiers + 1] = {
                    price = info.unitPrice,
                    qty = info.quantity,
                    ownerQty = ownerQty,
                }
            end
        end
    end

    self:ApplyDepthTiersForItem(itemID, tiers, minPrice, totalQty)
end

function Selling:OnItemSearchResultsUpdated(itemKey)
    local itemID = (type(itemKey) == "table" and itemKey.itemID) or (type(itemKey) == "number" and itemKey) or nil
    if not itemID or self.depthInFlightItemID ~= itemID or not C_AuctionHouse then
        return
    end

    local ik = (type(itemKey) == "table") and itemKey or C_AuctionHouse.MakeItemKey(itemID)
    local num = C_AuctionHouse.GetNumItemSearchResults(ik) or 0
    local tierMap = {}
    local minPrice = nil
    local totalQty = 0
    for i = 1, num do
        local info = C_AuctionHouse.GetItemSearchResultInfo(ik, i)
        if info and info.buyoutAmount and info.buyoutAmount > 0 then
            local q = (info.quantity and info.quantity > 0) and info.quantity or 1
            local up = math.floor((info.buyoutAmount / q) + 0.5)
            totalQty = totalQty + q
            if not minPrice or up < minPrice then
                minPrice = up
            end
            local t = tierMap[up]
            if not t then
                t = { price = up, qty = 0, ownerQty = 0 }
                tierMap[up] = t
            end
            t.qty = t.qty + q
            if info.containsOwnerItem then
                t.ownerQty = t.ownerQty + q
            end
        end
    end

    local tiers = {}
    for _, t in pairs(tierMap) do
        tiers[#tiers + 1] = t
    end
    table.sort(tiers, function(a, b) return a.price < b.price end)
    while #tiers > 30 do
        table.remove(tiers)
    end

    self:ApplyDepthTiersForItem(itemID, tiers, minPrice, totalQty)
end

function Selling:StepUndercutDepthQueue()
    if not Core.useModernAH or not Core:IsAHOpen() or not C_AuctionHouse then
        return
    end

    local nowGt = GetTime()
    -- Recover cleanly if an in-flight depth query timed out
    if self.depthInFlightItemID then
        if (nowGt - (self.depthSentAt or 0)) >= 5.0 then
            self.depthCheckedAt[self.depthInFlightItemID] = time()
            self.depthInFlightItemID = nil
            self.depthSentAt = 0
            if NS.UI then
                NS.UI:RefreshSellingList()
            end
        else
            return
        end
    end

    if #self.depthQueue == 0 then
        return
    end

    -- Never interfere while Scanner is running a Sniper or Material scan
    if NS.Scanner and (NS.Scanner.mode ~= "IDLE" or NS.Scanner.awaitingResponse or NS.Scanner.pendingQuery) then
        return
    end

    if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
        return
    end

    local nextID = table.remove(self.depthQueue, 1)
    if not nextID then
        return
    end

    self.depthInFlightItemID = nextID
    self.depthSentAt = nowGt
    self.depthCheckedAt[nextID] = time()

    local order = (Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price) or 0
    local sorts = { { sortOrder = order, reverseSort = false } }
    local ok = pcall(C_AuctionHouse.SendSearchQuery, C_AuctionHouse.MakeItemKey(nextID), sorts, false)
    if not ok then
        self.depthInFlightItemID = nil
        self.depthSentAt = 0
    end
end

local function GetStatusSortRank(listing)
    if listing.isSold then
        return 3
    elseif listing.isUndercut then
        return 1
    else
        return 2
    end
end

local function SortOwnedListings(list)
    table.sort(list, function(a, b)
        local ra = GetStatusSortRank(a)
        local rb = GetStatusSortRank(b)
        if ra ~= rb then
            return ra < rb
        end
        if a.isSold then
            local ta = a.timeLeftSeconds or 999999
            local tb = b.timeLeftSeconds or 999999
            if ta ~= tb then
                return ta < tb
            end
        end
        if (a.totalNet or 0) ~= (b.totalNet or 0) then
            return (a.totalNet or 0) > (b.totalNet or 0)
        end
        return (a.unitPrice or 0) > (b.unitPrice or 0)
    end)
end

local function GetCancelKey(listing)
    if listing.auctionID then
        return listing.auctionID
    end
    if listing.ownerIndex then
        return "legacy:" .. tostring(listing.ownerIndex)
    end
    return nil
end

--- Recomputes undercut status, sort order, and stats across Selling.ownedListings.
function Selling:RefreshOwnedMarketStatus(skipDepthQueue)
    Core:EnsureDB()
    local nowGt = GetTime()
    local updatedAt = self.ownedStats.updatedAt or time()
    if updatedAt <= 0 then
        updatedAt = time()
    end
    local totalListings = 0
    local totalUnits = 0
    local totalGross = 0
    local totalNet = 0
    local undercutCount = 0
    local undercutUnits = 0
    local soldCount = 0
    local soldUnits = 0
    local soldGross = 0
    local soldNet = 0
    local soldMinDeliverAt = nil
    local soldMaxDeliverAt = nil

    for _, o in ipairs(self.ownedListings) do
        local cKey = GetCancelKey(o)
        o.pendingCancel = (cKey and self.pendingCancelIDs[cKey] and self.pendingCancelIDs[cKey] > nowGt) and true or false
        if o.isSold then
            o.isUndercut = false
            o.undercutAheadQty = nil
            o.undercutWallCost = nil
            o.samePriceOtherQty = nil
            o.status = "SOLD"
            soldCount = soldCount + 1
            soldUnits = soldUnits + (o.quantity or 0)
            soldGross = soldGross + (o.totalGross or 0)
            soldNet = soldNet + (o.totalNet or 0)
            if o.deliverAt and o.deliverAt > 0 then
                -- Keep previously computed exact delivery timestamp
            elseif o.timeLeftSeconds and o.timeLeftSeconds > 0 then
                o.deliverAt = updatedAt + math.floor(o.timeLeftSeconds + 0.5)
            end
            if o.deliverAt and o.deliverAt > 0 then
                if not soldMinDeliverAt or o.deliverAt < soldMinDeliverAt then
                    soldMinDeliverAt = o.deliverAt
                end
                if not soldMaxDeliverAt or o.deliverAt > soldMaxDeliverAt then
                    soldMaxDeliverAt = o.deliverAt
                end
            end
        else
            local marketLow, marketQty, tiers, tiersTs, marketTs = GetMarketDataForOwned(o.itemID, o.matKey)
            local aheadQty, aheadCost, samePriceOtherQty, tierMin = ComputeUndercutDepth(tiers, o.unitPrice)
            if tiersTs > 0 and tiersTs >= marketTs and tierMin and tierMin > 0 then
                marketLow = tierMin
            end
            o.marketLowest = marketLow
            o.marketTotalQty = marketQty
            o.undercutAheadQty = aheadQty
            o.undercutWallCost = aheadCost
            o.samePriceOtherQty = samePriceOtherQty
            o.isUndercut = (marketLow and marketLow > 0 and o.unitPrice and o.unitPrice > marketLow) and true or false
            if o.isUndercut and tiersTs > 0 and tiersTs >= marketTs and aheadQty == 0 then
                o.isUndercut = false
            end
            o.status = o.isUndercut and "UNDERCUT" or "OK"
            totalListings = totalListings + 1
            totalUnits = totalUnits + (o.quantity or 0)
            totalGross = totalGross + (o.totalGross or 0)
            totalNet = totalNet + (o.totalNet or 0)
            if o.isUndercut then
                undercutCount = undercutCount + 1
                undercutUnits = undercutUnits + (o.quantity or 0)
            end
        end
    end

    SortOwnedListings(self.ownedListings)

    self.ownedStats = {
        totalListings = totalListings,
        totalUnits = totalUnits,
        totalGross = totalGross,
        totalNet = totalNet,
        undercutCount = undercutCount,
        undercutUnits = undercutUnits,
        soldCount = soldCount,
        soldUnits = soldUnits,
        soldGross = soldGross,
        soldNet = soldNet,
        soldMinDeliverAt = soldMinDeliverAt,
        soldMaxDeliverAt = soldMaxDeliverAt,
        updatedAt = updatedAt,
    }

    local cdb = Core:EnsureCharDB()
    cdb.ownedAuctions = {
        items = self.ownedItems,
        listings = self.ownedListings,
        totalListings = totalListings,
        totalUnits = totalUnits,
        totalGross = totalGross,
        totalNet = totalNet,
        undercutCount = undercutCount,
        undercutUnits = undercutUnits,
        soldCount = soldCount,
        soldUnits = soldUnits,
        soldGross = soldGross,
        soldNet = soldNet,
        soldMinDeliverAt = soldMinDeliverAt,
        soldMaxDeliverAt = soldMaxDeliverAt,
        updatedAt = updatedAt,
    }

    if not skipDepthQueue and undercutCount > 0 then
        self:QueueUndercutDepthScan(false)
    end

    if NS.UI then
        NS.UI:UpdateTabLabels()
        NS.UI:UpdateSellFooter()
        NS.UI:RefreshSellingList()
    end
end

--- Loads last persisted owned auctions snapshot for this character (so totals stay visible away from AH).
function Selling:LoadOwnedSnapshot()
    local cdb = Core:EnsureCharDB()
    local saved = cdb.ownedAuctions
    if type(saved) == "table" then
        self.ownedItems = saved.items or {}
        self.ownedListings = saved.listings or {}
        self.ownedStats = {
            totalListings = saved.totalListings or 0,
            totalUnits = saved.totalUnits or 0,
            totalGross = saved.totalGross or 0,
            totalNet = saved.totalNet or 0,
            undercutCount = saved.undercutCount or 0,
            undercutUnits = saved.undercutUnits or 0,
            soldCount = saved.soldCount or 0,
            soldUnits = saved.soldUnits or 0,
            soldGross = saved.soldGross or 0,
            soldNet = saved.soldNet or 0,
            soldMinDeliverAt = saved.soldMinDeliverAt,
            soldMaxDeliverAt = saved.soldMaxDeliverAt,
            updatedAt = saved.updatedAt or 0,
        }
    end
end

--- Returns live mailbox delivery ETA across all pending sold auctions:
--- { allRem, nextRem, allAt, nextAt } or nil when unavailable.
function Selling:GetSoldDeliveryETA()
    local owned = self:GetOwnedSummary()
    if not owned or (owned.soldCount or 0) <= 0 then
        return nil
    end
    local maxAt = owned.soldMaxDeliverAt
    local minAt = owned.soldMinDeliverAt
    if (not maxAt or maxAt <= 0) and self.ownedListings then
        local baseTs = (owned.updatedAt and owned.updatedAt > 0) and owned.updatedAt or time()
        for _, o in ipairs(self.ownedListings) do
            if o.isSold then
                local dAt = (o.deliverAt and o.deliverAt > 0) and o.deliverAt
                    or (o.timeLeftSeconds and o.timeLeftSeconds > 0 and (baseTs + math.floor(o.timeLeftSeconds + 0.5)))
                if dAt and dAt > 0 then
                    if not minAt or dAt < minAt then minAt = dAt end
                    if not maxAt or dAt > maxAt then maxAt = dAt end
                end
            end
        end
    end
    if not maxAt or maxAt <= 0 then
        return nil
    end
    local now = time()
    local allRem = math.max(0, maxAt - now)
    local nextRem = (minAt and minAt > 0) and math.max(0, minAt - now) or allRem
    return {
        allRem = allRem,
        nextRem = nextRem,
        allAt = maxAt,
        nextAt = (minAt and minAt > 0) and minAt or maxAt,
    }
end

--- Requests fresh owned auctions from the AH server when AH is open.
function Selling:QueryOwnedAuctions(skipCacheFallback)
    if not Core:IsAHOpen() then
        self:LoadOwnedSnapshot()
        return false
    end

    if Core.useModernAH and C_AuctionHouse and type(C_AuctionHouse.QueryOwnedAuctions) == "function" then
        local ready = (not C_AuctionHouse.IsThrottledMessageSystemReady) or C_AuctionHouse.IsThrottledMessageSystemReady()
        if ready then
            self.pendingOwnedQueryAt = 0
            pcall(C_AuctionHouse.QueryOwnedAuctions, {})
            return true
        end
        -- Schedule an automatic retry as soon as AH throttle clears (critical right after CancelAuction!)
        self.pendingOwnedQueryAt = GetTime() + 0.35
        if not skipCacheFallback then
            self:ParseOwnedAuctions()
        end
        return false
    elseif GetOwnerAuctionItems then
        pcall(GetOwnerAuctionItems, 0)
        return true
    end

    self:ParseOwnedAuctions()
    return false
end

--- Reads active & sold player-owned auctions from client AH cache as individual rows,
--- evaluates live undercut status, and persists a snapshot in SavedVariables.
function Selling:ParseOwnedAuctions()
    Core:EnsureDB()
    if not Core:IsAHOpen() then
        self:LoadOwnedSnapshot()
        return
    end

    local listings = {}
    local nowGt = GetTime()

    local function PushListing(auctionID, ownerIndex, itemID, itemLink, fallbackName, texture, qty, unitPrice, grossPrice, timeLeftSec, timeLeftBand, isSold)
        qty = qty or 1
        if qty <= 0 or not grossPrice or grossPrice <= 0 then
            return
        end
        -- Never resurrect an auction that was just canceled while waiting for server OWNED_AUCTIONS_UPDATED
        if auctionID and not isSold and self.recentlyCanceledIDs[auctionID] and self.recentlyCanceledIDs[auctionID] > nowGt then
            return
        end
        local netPrice = math.floor((grossPrice * Data.AH_TAX_MULTIPLIER) + 0.5)
        local mat = itemID and Data.MATERIALS_BY_ID[itemID] or nil
        local itemName, resolvedLink, _, _, _, _, _, _, _, resolvedTex
        if itemLink or itemID then
            itemName, resolvedLink, _, _, _, _, _, _, _, resolvedTex = Data.GetItemInfo(itemLink or itemID)
        end
        if not resolvedTex and itemID then
            resolvedTex = select(5, Data.GetItemInfoInstant(itemID))
        end

        local cKey = auctionID or (ownerIndex and ("legacy:" .. tostring(ownerIndex))) or nil
        local isPending = (cKey and self.pendingCancelIDs[cKey] and self.pendingCancelIDs[cKey] > nowGt) and true or false

        listings[#listings + 1] = {
            auctionID = auctionID,
            ownerIndex = ownerIndex,
            itemID = itemID,
            matKey = mat and mat.key or nil,
            itemName = itemName or fallbackName or (itemID and ("Item #" .. itemID)) or "Objet",
            itemLink = resolvedLink or itemLink,
            texture = texture or resolvedTex,
            quantity = qty,
            unitPrice = unitPrice,
            totalGross = grossPrice,
            totalNet = netPrice,
            isSold = isSold and true or false,
            timeLeftSeconds = timeLeftSec,
            timeLeftBand = timeLeftBand,
            timeLeftLabel = FormatOwnedTimeLeft(timeLeftSec, timeLeftBand, isSold),
            marketLowest = nil,
            marketTotalQty = 0,
            isUndercut = false,
            status = isSold and "SOLD" or "OK",
            pendingCancel = isPending,
        }
    end

    if Core.useModernAH and C_AuctionHouse then
        local rawList = nil
        if type(C_AuctionHouse.GetOwnedAuctions) == "function" then
            rawList = C_AuctionHouse.GetOwnedAuctions()
        elseif type(C_AuctionHouse.GetNumOwnedAuctions) == "function" and type(C_AuctionHouse.GetOwnedAuctionInfo) == "function" then
            rawList = {}
            local n = C_AuctionHouse.GetNumOwnedAuctions() or 0
            for i = 1, n do
                rawList[#rawList + 1] = C_AuctionHouse.GetOwnedAuctionInfo(i)
            end
        end

        if type(rawList) == "table" then
            local statusSold = (Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold) or 1
            for _, info in ipairs(rawList) do
                if info then
                    local qty = info.quantity or 1
                    local rawPrice = (info.buyoutAmount and info.buyoutAmount > 0 and info.buyoutAmount)
                        or (info.bidAmount and info.bidAmount > 0 and info.bidAmount)
                        or 0
                    local ik = info.itemKey
                    local itemID = ik and ik.itemID or nil
                    if rawPrice > 0 and qty > 0 then
                        local isSold = (info.status == statusSold)
                        local unitPrice, grossPrice
                        if isSold then
                            -- In C_AuctionHouse OwnedAuctionInfo, when status == Sold,
                            -- buyoutAmount is ALREADY the total gross sale price for the entire sold quantity!
                            grossPrice = rawPrice
                            unitPrice = math.floor((rawPrice / qty) + 0.5)
                        else
                            -- When status == Active, buyoutAmount is per-unit for commodities
                            -- (and for quantity == 1 non-commodities, unit * 1 == total).
                            unitPrice = rawPrice
                            grossPrice = rawPrice * qty
                        end
                        local ikInfo = (ik and C_AuctionHouse.GetItemKeyInfo) and C_AuctionHouse.GetItemKeyInfo(ik) or nil
                        PushListing(
                            info.auctionID,
                            nil,
                            itemID,
                            info.itemLink,
                            ikInfo and ikInfo.itemName or nil,
                            ikInfo and ikInfo.iconFileID or nil,
                            qty,
                            unitPrice,
                            grossPrice,
                            info.timeLeftSeconds,
                            info.timeLeft,
                            isSold
                        )
                    end
                end
            end
        end
    elseif GetNumAuctionItems and GetAuctionItemInfo then
        -- Legacy Classic Era AH ("owner" tab)
        local numOwned = GetNumAuctionItems("owner") or 0
        for i = 1, numOwned do
            local name, texture, count, _, _, _, _, minBid, _, buyoutPrice, bidAmount, _, _, _, _, saleStatus, itemId = GetAuctionItemInfo("owner", i)
            local qty = (count and count > 0) and count or 1
            local gross = (buyoutPrice and buyoutPrice > 0) and buyoutPrice or (bidAmount and bidAmount > 0 and bidAmount) or minBid or 0
            local link = GetAuctionItemLink and GetAuctionItemLink("owner", i) or nil
            local resolvedID = (type(itemId) == "number" and itemId > 0) and itemId or (link and tonumber(link:match("item:(%d+)")))
            local unitP = math.floor((gross / qty) + 0.5)
            local timeBand = GetAuctionItemTimeLeft and GetAuctionItemTimeLeft("owner", i) or nil
            local isSold = (saleStatus == 1)
            PushListing(nil, i, resolvedID, link, name, texture, qty, unitP, gross, nil, timeBand, isSold)
        end
    end

    self.ownedListings = listings
    self.ownedItems = listings
    self.ownedStats.updatedAt = time()
    self:RefreshOwnedMarketStatus()
end

function Selling:GetOwnedSummary()
    if self.ownedStats.updatedAt == 0 and Core.charDB and Core.charDB.ownedAuctions and (Core.charDB.ownedAuctions.updatedAt or 0) > 0 then
        self:LoadOwnedSnapshot()
    end
    return self.ownedStats
end

--- Returns filtered view of ownedListings ("ALL" | "UNDERCUT" | "SOLD").
function Selling:GetFilteredOwnedListings(filterMode)
    local mode = filterMode or self.ownedFilter or "ALL"
    if mode == "ALL" then
        return self.ownedListings
    end
    local filtered = {}
    for _, o in ipairs(self.ownedListings) do
        if mode == "UNDERCUT" and o.isUndercut and not o.isSold then
            filtered[#filtered + 1] = o
        elseif mode == "SOLD" and o.isSold then
            filtered[#filtered + 1] = o
        end
    end
    return filtered
end

--- Returns the first active undercut auction ready to be cancelled (highest value first).
function Selling:GetFirstUndercutListing()
    local nowGt = GetTime()
    for _, o in ipairs(self.ownedListings) do
        if not o.isSold and o.isUndercut then
            local cKey = GetCancelKey(o)
            local isLocked = o.pendingCancel or (cKey and self.pendingCancelIDs[cKey] and self.pendingCancelIDs[cKey] > nowGt)
            if not isLocked then
                return o
            end
        end
    end
    return nil
end

--- Cancels the top undercut auction (1 click / 1 wheel notch = 1 CancelAuction call).
function Selling:CancelNextUndercut(fromWheel)
    if not Core:IsAHOpen() then
        if not fromWheel then
            Core:Print(Tr("|cffEF4444Ouvrez l'Hôtel des Ventes pour annuler vos enchères.|r", "|cffEF4444Open the Auction House to cancel auctions.|r"))
        end
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        if not fromWheel then
            Core:Print(Tr("|cffEF4444Impossible d'annuler une enchère en combat.|r", "|cffEF4444Cannot cancel auctions in combat.|r"))
        end
        return false
    end
    local target = self:GetFirstUndercutListing()
    if not target then
        if not fromWheel then
            Core:Print(Tr("Aucune enchère dépassée (undercut) à annuler.", "No undercut auctions to cancel."))
        end
        return false
    end
    return self:CancelOwnedAuction(target, fromWheel)
end

--- Safely cancels a single player-owned auction (Modern C_AuctionHouse + Classic Era fallback).
function Selling:CancelOwnedAuction(listing, fromWheel)
    if not listing or listing.isSold then
        return false
    end
    if not Core:IsAHOpen() then
        Core:Print("|cffEF4444Ouvrez l'Hôtel des Ventes pour annuler cette enchère.|r")
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        Core:Print("|cffEF4444Impossible d'annuler en combat.|r")
        return false
    end

    local nowGt = GetTime()
    local cKey = GetCancelKey(listing)
    if listing.pendingCancel or (cKey and self.pendingCancelIDs[cKey] and self.pendingCancelIDs[cKey] > nowGt) then
        return false
    end

    if Core.useModernAH and C_AuctionHouse and type(C_AuctionHouse.CancelAuction) == "function" then
        if not listing.auctionID then
            Core:Print("|cffF59E0BEnchère non synchronisée : cliquez sur « Actualiser » à l'HV.|r")
            self:QueryOwnedAuctions()
            return false
        end
        if type(C_AuctionHouse.CanCancelAuction) == "function" and not C_AuctionHouse.CanCancelAuction(listing.auctionID) then
            Core:Print("|cffF59E0BCette enchère ne peut pas être annulée (actualisation en cours).|r")
            self:QueryOwnedAuctions()
            return false
        end

        listing.pendingCancel = true
        self.pendingCancelIDs[listing.auctionID] = nowGt + 2.5
        self.lastCancelAuctionID = listing.auctionID
        C_AuctionHouse.CancelAuction(listing.auctionID)
    elseif type(CancelAuction) == "function" and GetNumAuctionItems and GetAuctionItemInfo then
        -- Legacy Classic Era: verify ownerIndex still points to the same auction before cancelling
        local matchedIdx = nil
        local function MatchesOwnerRow(idx)
            local _, _, count, _, _, _, _, minBid, _, buyoutPrice, bidAmount, _, _, _, _, saleStatus, itemId = GetAuctionItemInfo("owner", idx)
            if not count or saleStatus == 1 then
                return false
            end
            local gross = (buyoutPrice and buyoutPrice > 0) and buyoutPrice or (bidAmount and bidAmount > 0 and bidAmount) or minBid or 0
            if count ~= listing.quantity or gross ~= listing.totalGross then
                return false
            end
            if listing.itemID and type(itemId) == "number" and itemId > 0 and itemId ~= listing.itemID then
                return false
            end
            return true
        end

        if listing.ownerIndex and MatchesOwnerRow(listing.ownerIndex) then
            matchedIdx = listing.ownerIndex
        else
            local numOwned = GetNumAuctionItems("owner") or 0
            for i = 1, numOwned do
                if MatchesOwnerRow(i) then
                    matchedIdx = i
                    break
                end
            end
        end

        if not matchedIdx then
            Core:Print("|cffF59E0BEnchère introuvable dans la liste (déjà vendue ou annulée). Actualisation...|r")
            self:QueryOwnedAuctions()
            return false
        end

        listing.pendingCancel = true
        self.pendingCancelIDs["legacy:" .. tostring(matchedIdx)] = nowGt + 2.5
        CancelAuction(matchedIdx)
    else
        Core:Print("|cffEF4444API d'annulation indisponible sur ce client.|r")
        return false
    end

    local reasonStr = ""
    if listing.isUndercut and listing.marketLowest and listing.marketLowest > 0 then
        reasonStr = TrF(" — dépassé par %s", " — undercut by %s", Data:FormatMoney(listing.marketLowest, false, true))
    end
    Core:Print(TrF(
        "Annulation%s : %dx %s (%s /u%s)",
        "Canceling%s: %dx %s (%s ea%s)",
        fromWheel and Tr(" (molette)", " (wheel)") or "",
        listing.quantity or 1,
        listing.itemLink or listing.itemName or Tr("Objet", "Item"),
        Data:FormatMoney(listing.unitPrice, false, true),
        reasonStr
    ))

    if NS.UI then
        NS.UI:RefreshSellingList()
    end
    return true
end

function Selling:OnAuctionCanceled(auctionID)
    local resolvedID = auctionID or self.lastCancelAuctionID
    if self.lastCancelAuctionID and self.lastCancelAuctionID == resolvedID then
        self.lastCancelAuctionID = nil
    end
    if resolvedID then
        self.pendingCancelIDs[resolvedID] = nil
        self.recentlyCanceledIDs[resolvedID] = GetTime() + 15.0
        -- Remove immediately for instant visual feedback
        for i = #self.ownedListings, 1, -1 do
            if self.ownedListings[i].auctionID == resolvedID then
                table.remove(self.ownedListings, i)
                break
            end
        end
        self:RefreshOwnedMarketStatus()
    else
        self.pendingCancelIDs = {}
    end
    if Core:IsAHOpen() then
        -- Defer server owned-list refresh slightly so AH throttle is open and never reads stale cache
        self.pendingOwnedQueryAt = GetTime() + 0.45
    end
    self:ScanBags()
end

-- ============================================================================
-- Game Event Handlers
-- ============================================================================
function Selling:OnAuctionHouseShow()
    self:InitPostButton()
    self:ScanBags()
    self:QueryOwnedAuctions()
    self:UpdateWheelBindings()
end

function Selling:OnAuctionHouseClosed()
    self.pendingUntil = {}
    self.pendingCancelIDs = {}
    self.recentlyCanceledIDs = {}
    self.lastCancelAuctionID = nil
    self.pendingOwnedQueryAt = 0
    self.depthQueue = {}
    self.depthInFlightItemID = nil
    self.depthSentAt = 0
    -- Re-evaluate wheel bindings: clears BAGS/OWNED wheel, keeps CONVERT wheel active away from AH
    self:UpdateWheelBindings()
    if NS.UI then
        NS.UI:RefreshSellingList()
        NS.UI:UpdateSellFooter()
    end
end

function Selling:OnAuctionPostedOrUpdated()
    self.pendingUntil = {}
    self.pendingCancelIDs = {}
    if NS.UI and NS.UI.isInitialized then
        self:ScanBags()
        self:ParseOwnedAuctions()
    end
end

function Selling:OnBagUpdateDelayed()
    self.pendingUntil = {}
    if NS.UI and NS.UI.isInitialized then
        self:ScanBags()
    end
end

function Selling:OnEnterCombat()
    self:ClearWheelBindings()
end

function Selling:OnLeaveCombat()
    if self.pendingConvertTargetUpdate then
        self:UpdateConvertSecureTargets()
    end
    self:UpdateWheelBindings()
    if NS.UI then
        NS.UI:RefreshSellingList()
    end
end

function Selling:OnModifierStateChanged()
    if NS.UI and NS.UI.activeTab == "SELLING" and NS.UI.sellSubTab == "CONVERT" then
        NS.UI:UpdateDEWheelPassThrough()
    end
end

function Selling:OnItemInfoReceived()
    if self.needsRescanOnCache and NS.UI and NS.UI.mainFrame and NS.UI.mainFrame:IsShown() then
        self.needsRescanOnCache = false
        self:ScanBags()
    end
end

-- Hover polling for "NONE" (window-hover only) sell wheel mode + undercut depth queue + live sold mail ETA
local sellHoverTicker = CreateFrame("Frame")
local sellHoverAccum = 0
local sellDepthAccum = 0
local sellMailEtaAccum = 0

sellHoverTicker:SetScript("OnUpdate", function(_, elapsed)
    if Core.useModernAH and Selling.pendingOwnedQueryAt and Selling.pendingOwnedQueryAt > 0 and Core:IsAHOpen() then
        if GetTime() >= Selling.pendingOwnedQueryAt then
            if (not C_AuctionHouse.IsThrottledMessageSystemReady) or C_AuctionHouse.IsThrottledMessageSystemReady() then
                Selling.pendingOwnedQueryAt = 0
                pcall(C_AuctionHouse.QueryOwnedAuctions, {})
            else
                Selling.pendingOwnedQueryAt = GetTime() + 0.25
            end
        end
    end

    if Core.useModernAH and (#Selling.depthQueue > 0 or Selling.depthInFlightItemID) then
        sellDepthAccum = sellDepthAccum + elapsed
        if sellDepthAccum >= 0.20 then
            sellDepthAccum = 0
            Selling:StepUndercutDepthQueue()
        end
    end

    if NS.UI and NS.UI.mainFrame and NS.UI.mainFrame:IsShown() and NS.UI.activeTab == "SELLING" then
        if (Selling.ownedStats and (Selling.ownedStats.soldCount or 0) > 0) and NS.UI.UpdateSoldDeliveryCountdown then
            sellMailEtaAccum = sellMailEtaAccum + elapsed
            if sellMailEtaAccum >= 1.0 then
                sellMailEtaAccum = 0
                NS.UI:UpdateSoldDeliveryCountdown()
            end
        end
    else
        sellMailEtaAccum = 0
        return
    end

    if not (Core.db and Core.db.settings and Core.db.settings.sellWheelEnabled
        and Core.db.settings.sellWheelModifier == "NONE") then
        return
    end
    sellHoverAccum = sellHoverAccum + elapsed
    if sellHoverAccum < 0.08 then
        return
    end
    sellHoverAccum = 0
    Selling:UpdateWheelBindings()
end)
