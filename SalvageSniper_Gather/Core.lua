local addonName, G = ...

local Data = G.Data
local Core = {}
G.Core = Core

-- ============================================================================
-- Localization & API Helpers
-- ============================================================================
local function GetAPI()
    return _G.SalvageSniperAPI
end

local function IsFR()
    local api = GetAPI()
    if api and api.GetLanguage then
        return api:GetLanguage() == "FR"
    end
    return (GetLocale and GetLocale() == "frFR") or false
end

local function Tr(fr, en)
    return IsFR() and fr or en
end

local function TrF(fr, en, ...)
    return string.format(Tr(fr, en), ...)
end

G.Tr = Tr
G.TrF = TrF

local COIN_GOLD   = "|TInterface\\MoneyFrame\\UI-GoldIcon:11:11:1:0|t"
local COIN_SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:11:11:1:0|t"
local COIN_COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:11:11:1:0|t"

function Core:FormatMoney(copper, showSign, showCopper)
    local api = GetAPI()
    if api and api.FormatMoney then
        return api:FormatMoney(copper, showSign, showCopper)
    end
    copper = math.floor((tonumber(copper) or 0) + 0.5)
    local neg = copper < 0
    local abs = math.abs(copper)
    local g = math.floor(abs / 10000)
    local s = math.floor((abs % 10000) / 100)
    local c = abs % 100
    local sign = neg and "-" or ((showSign and abs > 0) and "+" or "")
    if g > 0 then
        if showCopper and c > 0 then
            return string.format("%s%d%s %02d%s %02d%s", sign, g, COIN_GOLD, s, COIN_SILVER, c, COIN_COPPER)
        elseif s > 0 then
            return string.format("%s%d%s %02d%s", sign, g, COIN_GOLD, s, COIN_SILVER)
        end
        return string.format("%s%d%s", sign, g, COIN_GOLD)
    elseif s > 0 then
        if c > 0 then
            return string.format("%s%d%s %02d%s", sign, s, COIN_SILVER, c, COIN_COPPER)
        end
        return string.format("%s%d%s", sign, s, COIN_SILVER)
    end
    return string.format("%s%d%s", sign, c, COIN_COPPER)
end

function Core:FormatDuration(sec)
    sec = math.max(0, math.floor(tonumber(sec) or 0))
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then
        return string.format("%dh%02d:%02d", h, m, s)
    end
    return string.format("%02d:%02d", m, s)
end

function Core:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffA3E635[SS Gather]|r " .. tostring(msg))
end

-- ============================================================================
-- Container API Compatibility (Classic Era + WoW Forever 12.x)
-- ============================================================================
local function GetContainerNumSlotsCompat(bag)
    if C_Container and C_Container.GetContainerNumSlots then
        return C_Container.GetContainerNumSlots(bag) or 0
    elseif GetContainerNumSlots then
        return GetContainerNumSlots(bag) or 0
    end
    return 0
end

local function GetContainerItemCompat(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info then
            return info.itemID, info.stackCount or 1
        end
        return nil, 0
    elseif GetContainerItemInfo then
        local _, count, _, _, _, _, link, _, _, itemID = GetContainerItemInfo(bag, slot)
        if not itemID and link then
            itemID = tonumber(link:match("item:(%d+)"))
        end
        return itemID, count or 0
    end
    return nil, 0
end

local function GetMaxBagIndex()
    local api = GetAPI()
    if api and api.GetMaxBagIndex then
        return api:GetMaxBagIndex()
    end
    local maxBag = NUM_BAG_SLOTS or 4
    if NUM_TOTAL_EQUIPPED_BAG_SLOTS and NUM_TOTAL_EQUIPPED_BAG_SLOTS > maxBag then
        maxBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS
    end
    return maxBag
end

-- ============================================================================
-- SavedVariables & Runtime State
-- ============================================================================
Core.bagSnapshot = {}
Core.suppressUntil = 0
Core.bagsReady = false

function Core:EnsureDB()
    if type(SalvageSniperGatherDB) ~= "table" then
        SalvageSniperGatherDB = {}
    end
    local db = SalvageSniperGatherDB
    if type(db.enabledProfs) ~= "table" then
        db.enabledProfs = {
            HERB = true,
            MINING = false,
            SKINNING = false,
            BUFFS = false,
        }
    end
    if db.enabledProfs.BUFFS == nil then db.enabledProfs.BUFFS = false end
    if db.hudVisible == nil then db.hudVisible = true end
    if db.hudExpanded == nil then db.hudExpanded = false end
    if db.enableTooltip == nil then db.enableTooltip = true end
    if type(db.discoveredItems) ~= "table" then
        db.discoveredItems = {}
    end
    self.db = db

    if type(SalvageSniperGatherCharDB) ~= "table" then
        SalvageSniperGatherCharDB = {}
    end
    local cdb = SalvageSniperGatherCharDB
    if type(cdb.session) ~= "table" then
        cdb.session = {
            items = {},
            elapsedSec = 0,
            isRunning = false,
            isPaused = false,
            lastTickAt = 0,
            startedAt = 0,
        }
    end
    if type(cdb.session.items) ~= "table" then
        cdb.session.items = {}
    end
    self.charDB = cdb
    return db, cdb
end

function Core:IsProfessionEnabled(profKey)
    self:EnsureDB()
    return self.db.enabledProfs[profKey] and true or false
end

function Core:SetProfessionEnabled(profKey, enabled, silent)
    self:EnsureDB()
    if not Data.ITEMS_BY_PROF[profKey] then
        return
    end
    self.db.enabledProfs[profKey] = enabled and true or false
    self:SyncExtraScanItems()
    self:CaptureBagSnapshot()
    self.bagsReady = true
    if G.UI and G.UI.Refresh then
        G.UI:Refresh()
    end
    if not silent then
        local label = profKey
        for _, p in ipairs(Data.PROFESSIONS) do
            if p.key == profKey then
                label = Tr(p.nameFR, p.nameEN)
                break
            end
        end
        self:Print(TrF(
            "%s : %s (sera inclus au prochain scan HV de SalvageSniper).",
            "%s: %s (included in next SalvageSniper AH scan).",
            label,
            enabled and Tr("|cffA3E635Activé|r", "|cffA3E635Enabled|r") or Tr("|cff9CA3AFDésactivé|r", "|cff9CA3AFDisabled|r")
        ))
    end
end

function Core:ToggleProfession(profKey)
    self:SetProfessionEnabled(profKey, not self:IsProfessionEnabled(profKey), false)
end

function Core:IsItemTracked(itemID)
    if not itemID then
        return false, nil
    end
    local info = Data.ITEM_BY_ID[itemID]
    if info then
        return self:IsProfessionEnabled(info.prof), info
    end
    -- Dynamic fallback: catches custom WoW Forever herbs, leathers & ores/gems automatically
    local dynProf = Data:DetectDynamicProfession(itemID)
    if dynProf then
        self:EnsureDB()
        local bucket = self.db.discoveredItems[dynProf]
        if type(bucket) ~= "table" then
            bucket = {}
            self.db.discoveredItems[dynProf] = bucket
        end
        if not bucket[itemID] then
            bucket[itemID] = true
            self:SyncExtraScanItems()
        end
        return self:IsProfessionEnabled(dynProf), { itemID = itemID, prof = dynProf }
    end
    return false, nil
end

--- Registers all active gathering itemIDs into SalvageSniper's fast AH SearchForItemKeys scan.
function Core:SyncExtraScanItems()
    self:EnsureDB()
    for _, prof in ipairs(Data.PROFESSIONS) do
        if self.db.enabledProfs[prof.key] then
            Data:PreloadProfession(prof.key)
        end
    end
    local ids = self:GetEnabledItemIDs()
    local api = GetAPI()
    if api and api.RegisterExtraScanItemIDs then
        api:RegisterExtraScanItemIDs("Gather", ids)
    end
end

function Core:GetItemPrice(itemID)
    local api = GetAPI()
    if api and api.GetMarketPrice then
        local p, ts, qty = api:GetMarketPrice(itemID)
        if p and p > 0 then
            return p, ts, qty
        end
    end
    local id = tonumber(itemID)
    if id and type(SalvageSniperDB) == "table" and type(SalvageSniperDB.marketPrices) == "table" then
        local mp = SalvageSniperDB.marketPrices[id]
        if type(mp) == "table" and type(mp.price) == "number" and mp.price > 0 then
            return mp.price, mp.updatedAt or 0, mp.totalQty or 0
        end
    end
    -- Optional fallback: read Auctionator's cached AH price if installed
    if id and Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID then
        local ok, p = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, "SalvageSniper_Gather", id)
        if ok and type(p) == "number" and p > 0 then
            return math.floor(p + 0.5), 0, 0
        end
    end
    return nil, 0, 0
end

function Core:IsAHOpen()
    if (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or (AuctionFrame and AuctionFrame:IsShown()) then
        return true
    end
    local api = GetAPI()
    if api and api.IsAHOpen and api:IsAHOpen() then
        return true
    end
    return false
end

function Core:GetEnabledItemIDs()
    self:EnsureDB()
    local ids = {}
    local seen = {}
    for _, prof in ipairs(Data.PROFESSIONS) do
        if self.db.enabledProfs[prof.key] then
            local list = Data.ITEMS_BY_PROF[prof.key]
            if list then
                for _, item in ipairs(list) do
                    if item.itemID and not seen[item.itemID] then
                        seen[item.itemID] = true
                        ids[#ids + 1] = item.itemID
                    end
                end
            end
            local disc = self.db.discoveredItems and self.db.discoveredItems[prof.key]
            if type(disc) == "table" then
                for itemID in pairs(disc) do
                    local num = tonumber(itemID)
                    if num and num > 0 and not seen[num] then
                        seen[num] = true
                        ids[#ids + 1] = num
                    end
                end
            end
        end
    end
    return ids
end

-- Standalone fallback scan via C_AuctionHouse.SearchForItemKeys (works even if main SalvageSniper predates SalvageSniperAPI)
Core.directScan = {
    active = false,
    batches = nil,
    batchIdx = 0,
    found = {},
    totalItems = 0,
}

function Core:DispatchNextDirectBatch()
    local ds = self.directScan
    if not ds.active or not self:IsAHOpen() then
        ds.active = false
        return
    end
    if not (C_AuctionHouse and C_AuctionHouse.SearchForItemKeys and C_AuctionHouse.MakeItemKey) then
        ds.active = false
        return
    end
    local batch = ds.batches and ds.batches[ds.batchIdx]
    if not batch or #batch == 0 then
        self:FinishDirectScan()
        return
    end
    if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
        if C_Timer and C_Timer.After then
            C_Timer.After(0.25, function()
                Core:DispatchNextDirectBatch()
            end)
        end
        return
    end
    local sorts = { { sortOrder = (Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price) or 0, reverseSort = false } }
    C_AuctionHouse.SearchForItemKeys(batch, sorts)
end

function Core:OnDirectBrowseResults(isAdded, addedResults)
    local ds = self.directScan
    if not ds.active or not C_AuctionHouse then
        return
    end
    local results = isAdded and addedResults or (C_AuctionHouse.GetBrowseResults and C_AuctionHouse.GetBrowseResults())
    if type(results) == "table" then
        for _, res in ipairs(results) do
            local ik = res.itemKey
            if ik and ik.itemID and res.minPrice and res.minPrice > 0 and (res.totalQuantity or 0) > 0 then
                local prev = ds.found[ik.itemID]
                if not prev or res.minPrice < prev.price then
                    ds.found[ik.itemID] = {
                        price = math.floor(res.minPrice + 0.5),
                        totalQty = res.totalQuantity or 0,
                    }
                end
            end
        end
    end
    if ds.batches and ds.batchIdx < #ds.batches then
        ds.batchIdx = ds.batchIdx + 1
        if C_Timer and C_Timer.After then
            C_Timer.After(0.20, function()
                Core:DispatchNextDirectBatch()
            end)
        else
            self:DispatchNextDirectBatch()
        end
    else
        self:FinishDirectScan()
    end
end

function Core:FinishDirectScan()
    local ds = self.directScan
    ds.active = false
    if type(SalvageSniperDB) ~= "table" then
        SalvageSniperDB = {}
    end
    if type(SalvageSniperDB.marketPrices) ~= "table" then
        SalvageSniperDB.marketPrices = {}
    end
    local now = time()
    local count = 0
    for itemID, info in pairs(ds.found or {}) do
        if info and info.price and info.price > 0 then
            count = count + 1
            local prev = SalvageSniperDB.marketPrices[itemID]
            SalvageSniperDB.marketPrices[itemID] = {
                price = info.price,
                totalQty = info.totalQty or 0,
                updatedAt = now,
                tiers = prev and prev.tiers or nil,
                tiersUpdatedAt = 0,
            }
        end
    end
    self:Print(TrF(
        "Prix récolte mis à jour (%d/%d trouvés à l'HV).",
        "Gathering prices updated (%d/%d found on AH).",
        count,
        ds.totalItems or 0
    ))
    if G.UI and G.UI.Refresh then
        G.UI:Refresh()
    end
end

function Core:TriggerScan()
    if not self:IsAHOpen() then
        self:Print(Tr("|cffF59E0BOuvrez l'Hôtel des Ventes pour actualiser les prix.|r", "|cffF59E0BOpen the Auction House to refresh prices.|r"))
        return false
    end
    local api = GetAPI()
    if api and api.TriggerMaterialScan then
        self:SyncExtraScanItems()
        if api:TriggerMaterialScan() then
            self:Print(Tr("Scan HV lancé via SalvageSniper...", "AH scan started via SalvageSniper..."))
            return true
        end
    end
    -- Fallback direct scan when main SalvageSniper doesn't expose SalvageSniperAPI yet
    if C_AuctionHouse and C_AuctionHouse.SearchForItemKeys and C_AuctionHouse.MakeItemKey then
        local ids = self:GetEnabledItemIDs()
        if #ids == 0 then
            self:Print(Tr("|cffF59E0BActivez au moins un métier (H / M / D) avant de scanner.|r", "|cffF59E0BEnable at least one profession (H / M / S) before scanning.|r"))
            return false
        end
        local batches = {}
        local batch = {}
        for _, id in ipairs(ids) do
            batch[#batch + 1] = C_AuctionHouse.MakeItemKey(id)
            if #batch >= 35 then
                batches[#batches + 1] = batch
                batch = {}
            end
        end
        if #batch > 0 then
            batches[#batches + 1] = batch
        end
        self.directScan = {
            active = true,
            batches = batches,
            batchIdx = 1,
            found = {},
            totalItems = #ids,
        }
        self:Print(TrF("Scan HV récolte en cours (%d objets)...", "Scanning gathering AH prices (%d items)...", #ids))
        self:DispatchNextDirectBatch()
        return true
    end
    self:Print(Tr("|cffEF4444Impossible de lancer le scan HV sur ce client.|r", "|cffEF4444Unable to start AH scan on this client.|r"))
    return false
end

-- ============================================================================
-- Bag Scanning & Farm Session Tracking
-- ============================================================================
function Core:ScanCurrentBags()
    local counts = {}
    local maxBag = GetMaxBagIndex()
    for bag = 0, maxBag do
        local slots = GetContainerNumSlotsCompat(bag)
        for slot = 1, slots do
            local itemID, count = GetContainerItemCompat(bag, slot)
            if itemID and count and count > 0 and self:IsItemTracked(itemID) then
                counts[itemID] = (counts[itemID] or 0) + count
            end
        end
    end
    return counts
end

function Core:CaptureBagSnapshot()
    self.bagSnapshot = self:ScanCurrentBags()
end

function Core:GetNonFarmBlockReason()
    if MailFrame and MailFrame:IsShown() then
        return "MAIL"
    end
    if BankFrame and BankFrame:IsShown() then
        return "BANK"
    end
    if GuildBankFrame and GuildBankFrame:IsShown() then
        return "GUILDBANK"
    end
    if TradeFrame and TradeFrame:IsShown() then
        return "TRADE"
    end
    if MerchantFrame and MerchantFrame:IsShown() then
        return "MERCHANT"
    end
    if (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or (AuctionFrame and AuctionFrame:IsShown()) then
        return "AH_FRAME"
    end
    local api = GetAPI()
    if api and api.IsAHOpen and api:IsAHOpen() then
        return "AH_API"
    end
    if not self.bagsReady then
        return "LOADING"
    end
    if GetTime() < (self.suppressUntil or 0) then
        return "COOLDOWN"
    end
    return nil
end

function Core:IsNonFarmTransferActive()
    return self:GetNonFarmBlockReason() ~= nil
end

function Core:GetSessionElapsedSeconds()
    local _, cdb = self:EnsureDB()
    local s = cdb.session
    local total = s.elapsedSec or 0
    if s.isRunning and not s.isPaused and (s.lastTickAt or 0) > 0 then
        local delta = math.max(0, time() - s.lastTickAt)
        -- Cap huge offline jumps if player logged out while session was running
        if delta > 1800 then
            delta = 0
            s.lastTickAt = time()
        end
        total = total + delta
    end
    return total
end

function Core:TogglePause()
    local _, cdb = self:EnsureDB()
    local s = cdb.session
    local now = time()
    if not s.isRunning then
        s.isRunning = true
        s.isPaused = false
        s.startedAt = (s.startedAt and s.startedAt > 0) and s.startedAt or now
        s.lastTickAt = now
    elseif s.isPaused then
        s.isPaused = false
        s.lastTickAt = now
    else
        s.elapsedSec = self:GetSessionElapsedSeconds()
        s.isPaused = true
        s.lastTickAt = now
    end
    if G.UI and G.UI.Refresh then
        G.UI:Refresh()
    end
end

function Core:ResetSession(silent)
    local _, cdb = self:EnsureDB()
    cdb.session = {
        items = {},
        elapsedSec = 0,
        isRunning = false,
        isPaused = false,
        lastTickAt = 0,
        startedAt = 0,
    }
    self:CaptureBagSnapshot()
    self.bagsReady = true
    if G.UI and G.UI.Refresh then
        G.UI:Refresh()
    end
    if not silent then
        self:Print(Tr("Session de récolte réinitialisée.", "Gathering session reset."))
    end
end

function Core:OnBagUpdateDelayed()
    local _, cdb = self:EnsureDB()
    local current = self:ScanCurrentBags()

    if self:IsNonFarmTransferActive() then
        self.bagSnapshot = current
        if G.UI and G.UI.Refresh then
            G.UI:Refresh()
        end
        return
    end

    local s = cdb.session
    local gainedAny = false
    for itemID, qty in pairs(current) do
        local prev = self.bagSnapshot[itemID] or 0
        if qty > prev then
            local delta = qty - prev
            s.items[itemID] = (s.items[itemID] or 0) + delta
            gainedAny = true
        end
    end
    self.bagSnapshot = current

    if gainedAny then
        local now = time()
        if not s.isRunning then
            s.isRunning = true
            s.isPaused = false
            s.startedAt = now
            s.lastTickAt = now
        elseif s.isPaused then
            -- Auto-resume when actively harvesting again
            s.isPaused = false
            s.lastTickAt = now
        end
    end

    if G.UI and G.UI.Refresh then
        G.UI:Refresh()
    end
end

local function BuildValuationList(itemCounts)
    local rows = {}
    local totalUnits = 0
    local totalNet = 0
    local pricedUnits = 0
    local missingItems = 0
    local latestScan = 0

    for itemID, qty in pairs(itemCounts or {}) do
        if qty and qty > 0 and Core:IsItemTracked(itemID) then
            totalUnits = totalUnits + qty
            local unitPrice, updatedAt = Core:GetItemPrice(itemID)
            local netVal = 0
            if unitPrice and unitPrice > 0 then
                netVal = math.floor((unitPrice * qty * Data.AH_TAX_MULTIPLIER) + 0.5)
                totalNet = totalNet + netVal
                pricedUnits = pricedUnits + qty
                if updatedAt and updatedAt > latestScan then
                    latestScan = updatedAt
                end
            else
                missingItems = missingItems + 1
            end
            rows[#rows + 1] = {
                itemID = itemID,
                name = Data:GetItemDisplayName(itemID),
                icon = Data:GetItemIcon(itemID),
                qty = qty,
                unitPrice = unitPrice or 0,
                netValue = netVal,
                hasPrice = (unitPrice ~= nil and unitPrice > 0),
                updatedAt = updatedAt or 0,
            }
        end
    end

    table.sort(rows, function(a, b)
        if a.netValue ~= b.netValue then
            return a.netValue > b.netValue
        end
        if a.qty ~= b.qty then
            return a.qty > b.qty
        end
        return a.itemID < b.itemID
    end)

    return {
        rows = rows,
        totalUnits = totalUnits,
        totalNet = totalNet,
        pricedUnits = pricedUnits,
        missingItems = missingItems,
        latestScan = latestScan,
    }
end

function Core:GetSummary()
    local _, cdb = self:EnsureDB()
    local s = cdb.session
    local sessionVal = BuildValuationList(s.items)
    local bagCounts = self:ScanCurrentBags()
    local bagsVal = BuildValuationList(bagCounts)
    local elapsedSec = self:GetSessionElapsedSeconds()
    local gph = 0
    if elapsedSec >= 10 and sessionVal.totalNet > 0 then
        gph = math.floor(((sessionVal.totalNet * 3600) / elapsedSec) + 0.5)
    end
    local api = GetAPI()
    local lastScan = (bagsVal.latestScan > 0 and bagsVal.latestScan)
        or (sessionVal.latestScan > 0 and sessionVal.latestScan)
        or (api and api.GetLastMaterialsScan and api:GetLastMaterialsScan())
        or 0

    return {
        session = sessionVal,
        bags = bagsVal,
        elapsedSec = elapsedSec,
        isRunning = s.isRunning and true or false,
        isPaused = s.isPaused and true or false,
        gph = gph,
        lastScan = lastScan,
    }
end

-- ============================================================================
-- Lightweight Gathering Material Tooltips
-- ============================================================================
local function AppendGatherTooltip(tooltip, itemID)
    if not Core.db or Core.db.enableTooltip == false then
        return
    end
    if not itemID or tooltip.ssGatherProcessed then
        return
    end
    local tracked = Core:IsItemTracked(itemID)
    if not tracked then
        return
    end
    tooltip.ssGatherProcessed = true

    local unitPrice, updatedAt = Core:GetItemPrice(itemID)
    tooltip:AddLine(" ")
    tooltip:AddLine(Tr("|cffA3E635SalvageSniper Gather — Prix HV|r", "|cffA3E635SalvageSniper Gather — AH Price|r"))
    if not unitPrice or unitPrice <= 0 then
        tooltip:AddLine(Tr("Aucun prix HV scanné (ouvrez l'HV > Scan HV)", "No AH price scanned (open AH > Scan AH)"), 0.61, 0.64, 0.69)
        return
    end

    local netUnit = math.floor((unitPrice * Data.AH_TAX_MULTIPLIER) + 0.5)
    tooltip:AddDoubleLine(Tr("Prix HV (min) :", "AH min price:"), Core:FormatMoney(unitPrice, false, true), 0.78, 0.81, 0.85, 1, 1, 1)
    tooltip:AddDoubleLine(Tr("Net / u. (-5% HV) :", "Net / unit (-5% AH):"), Core:FormatMoney(netUnit, false, true), 0.78, 0.81, 0.85, 1, 1, 1)

    local bagCount = Core.bagSnapshot[itemID] or 0
    if bagCount > 0 then
        local totalNet = math.floor((unitPrice * bagCount * Data.AH_TAX_MULTIPLIER) + 0.5)
        tooltip:AddDoubleLine(
            TrF("|cffA3E635En sacs (x%d) :|r", "|cffA3E635In bags (x%d):|r", bagCount),
            "|cffA3E635" .. Core:FormatMoney(totalNet) .. Tr(" nets|r", " net|r"),
            0.64, 0.90, 0.21, 0.64, 0.90, 0.21
        )
    end
    local api = GetAPI()
    if api and api.FormatTimestamp and updatedAt and updatedAt > 0 then
        tooltip:AddLine(Tr("Dernier scan HV : ", "Last AH scan: ") .. api:FormatTimestamp(updatedAt), 0.50, 0.53, 0.59)
    end
end

local function InitTooltipHooks()
    if GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipCleared", function(self)
            self.ssGatherProcessed = nil
        end)
    end
    if ItemRefTooltip and ItemRefTooltip.HookScript then
        ItemRefTooltip:HookScript("OnTooltipCleared", function(self)
            self.ssGatherProcessed = nil
        end)
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then
                return
            end
            local itemID = data and data.id
            if not itemID and tooltip.GetItem then
                local _, link = tooltip:GetItem()
                if link then
                    itemID = tonumber(link:match("item:(%d+)"))
                end
            end
            if itemID then
                AppendGatherTooltip(tooltip, itemID)
            end
        end)
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetItem", function(self)
            local _, link = self:GetItem()
            local itemID = link and tonumber(link:match("item:(%d+)"))
            if itemID then
                AppendGatherTooltip(self, itemID)
            end
        end)
    end
end

-- ============================================================================
-- Slash Commands (/ssg, /ssgather)
-- ============================================================================
function Core:HandleSlash(msg)
    self:EnsureDB()
    local cmd = (msg or ""):match("^%s*(%S*)")
    cmd = (cmd or ""):lower()

    if cmd == "" or cmd == "toggle" or cmd == "hud" then
        if G.UI and G.UI.Toggle then
            G.UI:Toggle()
        end
    elseif cmd == "herb" or cmd == "herbs" or cmd == "plantes" then
        self:ToggleProfession("HERB")
    elseif cmd == "mine" or cmd == "mining" or cmd == "minage" then
        self:ToggleProfession("MINING")
    elseif cmd == "skin" or cmd == "skinning" or cmd == "depecage" then
        self:ToggleProfession("SKINNING")
    elseif cmd == "buff" or cmd == "buffs" or cmd == "farm" then
        self:ToggleProfession("BUFFS")
    elseif cmd == "pause" or cmd == "play" then
        self:TogglePause()
    elseif cmd == "reset" then
        self:ResetSession(false)
    elseif cmd == "scan" then
        self:TriggerScan()
    elseif cmd == "tooltip" then
        self.db.enableTooltip = not self.db.enableTooltip
        self:Print(Tr("Infobulles récolte : ", "Gather tooltips: ") .. (self.db.enableTooltip and "|cffA3E635ON|r" or "|cffEF4444OFF|r"))
    elseif cmd == "debug" then
        local api = GetAPI()
        local extraCount = (api and api.GetExtraScanItemIDs) and #api:GetExtraScanItemIDs() or 0
        local sum = self:GetSummary()
        self:Print(string.format(
            "API=%s | extraIDs=%d | block=%s | bags=%d u. (%d sans prix) | session=%d u. (%d sans prix)",
            api and ("v" .. tostring(api.version or 1)) or "NIL (SalvageSniper non à jour !)",
            extraCount,
            tostring(self:GetNonFarmBlockReason() or "NONE"),
            sum.bags.totalUnits,
            sum.bags.missingItems,
            sum.session.totalUnits,
            sum.session.missingItems
        ))
        for i = 1, math.min(6, #sum.bags.rows) do
            local r = sum.bags.rows[i]
            self:Print(string.format("  [%d] %dx %s -> price=%s", r.itemID, r.qty, r.name, r.hasPrice and self:FormatMoney(r.unitPrice) or "NIL"))
        end
    else
        self:Print(Tr("Commandes disponibles :", "Available commands:"))
        DEFAULT_CHAT_FRAME:AddMessage("  |cffA3E635/ssg|r — " .. Tr("Afficher / masquer le HUD récolte", "Show / hide Gather HUD"))
        DEFAULT_CHAT_FRAME:AddMessage("  |cffA3E635/ssg herb|r / |cffA3E635mining|r / |cffA3E635skin|r / |cffA3E635buffs|r — " .. Tr("Activer / désactiver une catégorie", "Toggle a tracking category"))
        DEFAULT_CHAT_FRAME:AddMessage("  |cffA3E635/ssg pause|r / |cffA3E635reset|r — " .. Tr("Mettre en pause ou réinitialiser la session", "Pause or reset farm session"))
        DEFAULT_CHAT_FRAME:AddMessage("  |cffA3E635/ssg scan|r — " .. Tr("Actualiser les prix HV (à l'HV)", "Refresh AH prices (at AH)"))
        DEFAULT_CHAT_FRAME:AddMessage("  |cffA3E635/ssg tooltip|r — " .. Tr("Activer / désactiver les infobulles prix HV", "Toggle AH price tooltips"))
    end
end

SLASH_SALVAGESNIPERGATHER1 = "/ssg"
SLASH_SALVAGESNIPERGATHER2 = "/ssgather"
SlashCmdList["SALVAGESNIPERGATHER"] = function(msg)
    Core:HandleSlash(msg)
end

-- ============================================================================
-- Event Wiring
-- ============================================================================
local eventFrame = CreateFrame("Frame")
local function SafeRegister(ev)
    pcall(eventFrame.RegisterEvent, eventFrame, ev)
end

SafeRegister("ADDON_LOADED")
SafeRegister("PLAYER_LOGIN")
SafeRegister("PLAYER_ENTERING_WORLD")
SafeRegister("BAG_UPDATE_DELAYED")
SafeRegister("MAIL_SHOW")
SafeRegister("MAIL_CLOSED")
SafeRegister("BANKFRAME_OPENED")
SafeRegister("BANKFRAME_CLOSED")
SafeRegister("TRADE_SHOW")
SafeRegister("TRADE_CLOSED")
SafeRegister("MERCHANT_SHOW")
SafeRegister("MERCHANT_CLOSED")
SafeRegister("AUCTION_HOUSE_SHOW")
SafeRegister("AUCTION_HOUSE_CLOSED")
SafeRegister("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
SafeRegister("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
SafeRegister("PLAYER_LOGOUT")

eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then
            Core:EnsureDB()
            InitTooltipHooks()
        end
    elseif event == "PLAYER_LOGIN" then
        Core:EnsureDB()
        -- Freeze elapsedSec cleanly if previous session was left running across reload/logout
        local s = Core.charDB.session
        if s.isRunning and not s.isPaused then
            s.lastTickAt = time()
        end
        Core:SyncExtraScanItems()
        Core.bagsReady = false
        Core.suppressUntil = GetTime() + 2.5
        Core:CaptureBagSnapshot()
        if C_Timer and C_Timer.After then
            C_Timer.After(2.5, function()
                Core:CaptureBagSnapshot()
                Core.bagsReady = true
                if G.UI and G.UI.Refresh then
                    G.UI:Refresh()
                end
            end)
        else
            Core.bagsReady = true
        end

        local api = GetAPI()
        if not api then
            Core:Print(Tr(
                "|cffF59E0BAttention : SalvageSniperAPI introuvable — mettez à jour le dossier principal SalvageSniper (Core.lua / Scanner.lua) pour scanner les prix de récolte à l'HV !|r",
                "|cffF59E0BWarning: SalvageSniperAPI not found — update the main SalvageSniper folder (Core.lua / Scanner.lua) to scan gathering prices at the AH!|r"
            ))
        end
        if api and api.RegisterOnPricesUpdated then
            api:RegisterOnPricesUpdated("Gather", function()
                if G.UI and G.UI.Refresh then
                    G.UI:Refresh()
                end
            end)
        end
        if api and api.RegisterOnAHStateChanged then
            api:RegisterOnAHStateChanged("Gather", function(isOpen)
                if not isOpen then
                    Core.suppressUntil = GetTime() + 1.5
                end
                if G.UI and G.UI.Refresh then
                    G.UI:Refresh()
                end
            end)
        end

        if G.UI and G.UI.Initialize then
            G.UI:Initialize()
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Suppress bag-load burst after login, /reload, portals or instance loading screens
        Core.bagsReady = false
        Core.suppressUntil = GetTime() + 2.5
        Core:CaptureBagSnapshot()
        if C_Timer and C_Timer.After then
            C_Timer.After(2.5, function()
                Core:CaptureBagSnapshot()
                Core.bagsReady = true
                if G.UI and G.UI.Refresh then
                    G.UI:Refresh()
                end
            end)
        else
            Core.bagsReady = true
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        Core:OnBagUpdateDelayed()
    elseif event == "MAIL_CLOSED" or event == "BANKFRAME_CLOSED" or event == "TRADE_CLOSED" or event == "MERCHANT_CLOSED" then
        Core.suppressUntil = GetTime() + 1.0
        Core:CaptureBagSnapshot()
    elseif event == "MAIL_SHOW" or event == "BANKFRAME_OPENED" or event == "TRADE_SHOW" or event == "MERCHANT_SHOW" then
        Core:CaptureBagSnapshot()
    elseif event == "AUCTION_HOUSE_SHOW" then
        Core:CaptureBagSnapshot()
        if G.UI and G.UI.Refresh then
            G.UI:Refresh()
        end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        Core.directScan.active = false
        Core.suppressUntil = GetTime() + 1.0
        Core:CaptureBagSnapshot()
        if G.UI and G.UI.Refresh then
            G.UI:Refresh()
        end
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        if Core.directScan and Core.directScan.active then
            Core:OnDirectBrowseResults(false)
        end
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        if Core.directScan and Core.directScan.active then
            Core:OnDirectBrowseResults(true, arg1)
        end
    elseif event == "PLAYER_LOGOUT" then
        if Core.charDB and Core.charDB.session then
            local s = Core.charDB.session
            if s.isRunning and not s.isPaused then
                s.elapsedSec = Core:GetSessionElapsedSeconds()
                s.lastTickAt = time()
            end
        end
    end
end)
