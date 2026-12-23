local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF
local Data = NS.Data
local Core = NS.Core

local AntiBait = {}
NS.AntiBait = AntiBait

-- ============================================================================
-- Constants & Defaults
-- ============================================================================
AntiBait.DISCOUNT_MIN = 5
AntiBait.DISCOUNT_MAX = 60
AntiBait.DISCOUNT_DEFAULT = 15       -- Minimum % below real market wall to flag as bait
AntiBait.MAX_BUDGET_OPTIONS = { 10, 25, 50, 100, 250 } -- Gold cap per single bait purchase
AntiBait.MAX_BUDGET_DEFAULT = 50     -- 50g safety cap default
AntiBait.MIN_PROFIT_SILVER_DEFAULT = 5 -- Minimum net profit (5s) after 5% AH cut

local QUERY_STEP_DELAY = 0.28        -- Fast modern AH throttle pacing between commodity queries
local LOOP_RESTART_DELAY = 1.80      -- Pause between full passes over watched materials
local QUERY_TIMEOUT = 5.0            -- Recover if a commodity query drops silently
local PURCHASE_CONFIRM_TTL = 15.0    -- Auto-cancel unconfirmed commodity purchase after 15s

-- ============================================================================
-- Runtime State
-- ============================================================================
AntiBait.isScanning = false
AntiBait.scanScope = "ALL"           -- "ALL" (22), "ESS_SHARDS" (18), "ESSENCES" (10)
AntiBait.watchList = {}              -- Ordered array of Data.MATERIALS entries for current pass
AntiBait.scanIdx = 0
AntiBait.cycleCount = 0
AntiBait.awaitingItemID = nil
AntiBait.querySentAt = 0
AntiBait.nextQueryAt = 0
AntiBait.waitingNextCycleUntil = 0
AntiBait.statusText = Tr("Prêt — Ouvrez l'HV pour traquer les appâts", "Ready — Open the AH to hunt baits")
AntiBait.statusRightText = ""
AntiBait.progress = 0

AntiBait.baits = {}                  -- Array of detected live bait deals, sorted by estNetProfit desc
AntiBait.baitsByItemID = {}          -- [itemID] = deal entry
AntiBait.alertedSigs = {}            -- Prevent duplicate alert sounds for identical unchanged bait
AntiBait.pendingDirectSnipeID = nil  -- Set when user clicks "Snipe" from Selling tab on a material needing fresh tiers
AntiBait.pendingRefreshItemID = nil  -- Item to re-query right after a successful bait purchase
AntiBait.pendingRefreshAt = 0

-- Active 2-click Blizzard commodity purchase state (strictly 1 click = 1 API call)
AntiBait.activePurchase = nil        -- { itemID, matKey, itemName, qty, maxUnitPrice, maxTotalPrice, wallPrice, pendingUnitPrice, pendingTotalPrice, state, startedAt, confirmExpiresAt }

-- Session counters (in-memory)
AntiBait.sessionStats = {
    count = 0,
    units = 0,
    spent = 0,
    estProfit = 0,
}

-- ============================================================================
-- Settings Accessors
-- ============================================================================
function AntiBait:GetMinDiscountPct()
    local v = Core.db and Core.db.settings and Core.db.settings.antiBaitMinDiscount
    if type(v) == "number" and v >= self.DISCOUNT_MIN and v <= self.DISCOUNT_MAX then
        return math.floor(v + 0.5)
    end
    return self.DISCOUNT_DEFAULT
end

function AntiBait:SetMinDiscountPct(pct)
    Core:EnsureDB()
    local v = tonumber(pct)
    if not v then
        return false
    end
    v = math.floor(v + 0.5)
    if v < self.DISCOUNT_MIN then
        v = self.DISCOUNT_MIN
    elseif v > self.DISCOUNT_MAX then
        v = self.DISCOUNT_MAX
    end
    Core.db.settings.antiBaitMinDiscount = v
    self:ReevaluateCachedBaits()
    if NS.UI and NS.UI.RefreshAntiBait then
        NS.UI:RefreshAntiBait()
    end
    return true
end

function AntiBait:GetMaxBudgetGold()
    local v = Core.db and Core.db.settings and Core.db.settings.antiBaitMaxBudgetGold
    if type(v) == "number" and v >= 1 and v <= 5000 then
        return math.floor(v + 0.5)
    end
    return self.MAX_BUDGET_DEFAULT
end

function AntiBait:SetMaxBudgetGold(gold)
    Core:EnsureDB()
    local v = tonumber(gold)
    if not v or v < 1 then
        return false
    end
    Core.db.settings.antiBaitMaxBudgetGold = math.min(5000, math.floor(v + 0.5))
    self:ReevaluateCachedBaits()
    if NS.UI and NS.UI.RefreshAntiBait then
        NS.UI:RefreshAntiBait()
    end
    return true
end

function AntiBait:GetScope()
    local s = Core.db and Core.db.settings and Core.db.settings.antiBaitScope
    if s == "ALL" or s == "ESS_SHARDS" or s == "ESSENCES" then
        return s
    end
    return "ALL"
end

function AntiBait:SetScope(scope)
    if scope ~= "ALL" and scope ~= "ESS_SHARDS" and scope ~= "ESSENCES" then
        return
    end
    Core:EnsureDB()
    Core.db.settings.antiBaitScope = scope
    self.scanScope = scope
    self.watchList = self:BuildWatchList()
    if self.scanIdx > #self.watchList then
        self.scanIdx = 0
    end
    if NS.UI and NS.UI.RefreshAntiBait then
        NS.UI:RefreshAntiBait()
    end
end

function AntiBait:BuildWatchList()
    local scope = self:GetScope()
    local list = {}
    for _, mat in ipairs(Data.MATERIALS) do
        local isDust = mat.key:find("_dust") ~= nil
        local isEssence = (Data.ESSENCE_PAIR_BY_GREATER_KEY[mat.key] ~= nil)
            or (Data.ESSENCE_PAIR_BY_LESSER_KEY[mat.key] ~= nil)
        if scope == "ALL" then
            list[#list + 1] = mat
        elseif scope == "ESSENCES" and isEssence then
            list[#list + 1] = mat
        elseif scope == "ESS_SHARDS" and (not isDust) then
            list[#list + 1] = mat
        end
    end
    return list
end

local function IsModernThrottleReady()
    if C_AuctionHouse and type(C_AuctionHouse.IsThrottledMessageSystemReady) == "function" then
        return C_AuctionHouse.IsThrottledMessageSystemReady()
    end
    return true
end

function AntiBait:SetStatus(text, rightText, progress)
    self.statusText = text or ""
    if rightText ~= nil then
        self.statusRightText = rightText
    end
    if progress ~= nil then
        self.progress = math.max(0, math.min(1, progress))
    end
    if NS.UI and NS.UI.UpdateAntiBaitStatus then
        NS.UI:UpdateAntiBaitStatus()
    end
end

-- ============================================================================
-- Order-Book Wall & Bait Detection Engine
-- ============================================================================
local function ComputeRealMarketWall(tiers, totalQty, matKey)
    if type(tiers) ~= "table" or #tiers < 2 or not totalQty or totalQty <= 0 then
        return nil
    end
    -- Require a meaningful volume wall behind any bait (higher qty for dusts, smaller for expensive essences/shards).
    -- Uses ~30% of listed volume clamped to [4..25] for essences/shards and [10..60] for dusts.
    local isDust = matKey and (matKey:find("_dust") ~= nil)
    local minWall = isDust and 10 or 4
    local maxWall = isDust and 60 or 25
    local targetCum = math.max(minWall, math.min(maxWall, math.floor((totalQty * 0.30) + 0.5)))

    local cum = 0
    for i = 1, #tiers do
        local t = tiers[i]
        cum = cum + (t.qty or 0)
        if cum >= targetCum then
            return t.price
        end
    end
    return tiers[#tiers].price
end

--- Evaluates a material's live commodity order book (tiers) for counter-bait snipe opportunities.
--- Returns a bait deal table or nil if the market is normal.
function AntiBait:EvaluateMaterialTiers(mat, tiers, totalQty)
    if not mat or type(tiers) ~= "table" or #tiers == 0 or not totalQty or totalQty <= 0 then
        return nil
    end

    local t1 = tiers[1]
    if not t1 or not t1.price or t1.price <= 0 or not t1.qty or t1.qty <= 0 then
        return nil
    end

    local wallPrice = ComputeRealMarketWall(tiers, totalQty, mat.key)
    local priceEntry = (Core.db and Core.db.prices and type(Core.db.prices[mat.key]) == "table") and Core.db.prices[mat.key] or nil
    local refPrice = (priceEntry and type(priceEntry.refPrice) == "number" and priceEntry.refPrice > 0) and priceEntry.refPrice or nil

    -- Conservative resale reference: ALWAYS anchor on the real live AH wall behind the bait
    -- (never assume you can resell higher than the actual wall currently sitting on the AH).
    local marketPrice = wallPrice
    if not marketPrice or marketPrice <= t1.price then
        return nil
    end

    local minDiscountPct = self:GetMinDiscountPct()
    local maxBuyUnitPrice = math.floor((marketPrice * (1 - (minDiscountPct / 100))) + 0.5)
    if t1.price > maxBuyUnitPrice then
        return nil
    end

    -- Resale value per unit after 5% AH cut (slightly undercut wall by 1c)
    local resaleUnitNet = math.floor(((marketPrice - 1) * Data.AH_TAX_MULTIPLIER) + 0.5)
    if resaleUnitNet <= t1.price then
        return nil
    end

    -- Collect all units priced at or below maxBuyUnitPrice, strictly capped by Max Budget
    local maxBudgetCopper = self:GetMaxBudgetGold() * 10000
    local buyQty = 0
    local totalCost = 0
    local highestBaitUnit = t1.price

    for i = 1, #tiers do
        local t = tiers[i]
        if t.price and t.price <= maxBuyUnitPrice and t.price < resaleUnitNet and (t.qty or 0) > 0 then
            local remainingBudget = maxBudgetCopper - totalCost
            if remainingBudget < t.price then
                break
            end
            local affordable = math.floor(remainingBudget / t.price)
            local take = math.min(t.qty, affordable)
            if take > 0 then
                buyQty = buyQty + take
                totalCost = totalCost + (take * t.price)
                if t.price > highestBaitUnit then
                    highestBaitUnit = t.price
                end
            end
            if take < t.qty then
                break
            end
        else
            break
        end
    end

    if buyQty <= 0 or totalCost <= 0 then
        return nil
    end

    local estResaleNetTotal = resaleUnitNet * buyQty
    local estNetProfit = estResaleNetTotal - totalCost
    local minProfitCopper = self.MIN_PROFIT_SILVER_DEFAULT * 100
    if estNetProfit < minProfitCopper then
        return nil
    end

    local avgUnitCost = math.floor((totalCost / buyQty) + 0.5)
    local discountPct = ((marketPrice - avgUnitCost) / marketPrice) * 100
    local roiPct = (estNetProfit / totalCost) * 100

    local itemName, itemLink, _, _, _, _, _, _, _, itemTexture = Data.GetItemInfo(mat.itemID)
    if not itemTexture then
        itemTexture = select(5, Data.GetItemInfoInstant(mat.itemID))
    end

    -- Classify classic small bait trap (<= 3 units) vs mispriced bulk stack
    local isClassicTrap = (t1.qty <= 3)

    return {
        itemID = mat.itemID,
        matKey = mat.key,
        itemName = itemName or mat.fallbackName,
        itemLink = itemLink,
        texture = itemTexture,
        baitQty = buyQty,
        tier1Qty = t1.qty,
        totalMarketQty = totalQty,
        minUnitPrice = t1.price,
        maxUnitPrice = highestBaitUnit,
        avgUnitPrice = avgUnitCost,
        totalCost = totalCost,
        wallPrice = marketPrice,
        refPrice = refPrice,
        resaleUnitNet = resaleUnitNet,
        estNetProfit = estNetProfit,
        discountPct = discountPct,
        roiPct = roiPct,
        isClassicTrap = isClassicTrap,
        foundAt = time(),
        sig = string.format("%d:%d:%d", mat.itemID, t1.price, buyQty),
    }
end

function AntiBait:SortBaits()
    table.sort(self.baits, function(a, b)
        if a.estNetProfit ~= b.estNetProfit then
            return a.estNetProfit > b.estNetProfit
        end
        if a.discountPct ~= b.discountPct then
            return a.discountPct > b.discountPct
        end
        return a.itemID < b.itemID
    end)
end

function AntiBait:UpsertBait(itemID, deal)
    local isNew = false
    if deal then
        local prev = self.baitsByItemID[itemID]
        if not prev or prev.sig ~= deal.sig then
            if not self.alertedSigs[deal.sig] then
                self.alertedSigs[deal.sig] = true
                isNew = true
            end
        end
        self.baitsByItemID[itemID] = deal
    else
        self.baitsByItemID[itemID] = nil
    end

    local list = {}
    for _, d in pairs(self.baitsByItemID) do
        list[#list + 1] = d
    end
    self.baits = list
    self:SortBaits()

    if isNew then
        Core:PlayDealAlert()
        Core:Print(TrF(
            "|cffF59E0BAppât détecté !|r %dx %s à |cffA3E635%s|r (-%.0f%% vs mur %s -> |cffA3E635+%s|r net)",
            "|cffF59E0BBait spotted!|r %dx %s at |cffA3E635%s|r (-%.0f%% vs wall %s -> |cffA3E635+%s|r net)",
            deal.baitQty,
            deal.itemLink or deal.itemName,
            Data:FormatMoney(deal.minUnitPrice),
            deal.discountPct,
            Data:FormatMoney(deal.wallPrice),
            Data:FormatMoney(deal.estNetProfit)
        ))
    end

    if NS.UI then
        if NS.UI.UpdateTabLabels then
            NS.UI:UpdateTabLabels()
        end
        if NS.UI.RefreshAntiBait then
            NS.UI:RefreshAntiBait()
        end
    end
end

function AntiBait:ReevaluateCachedBaits()
    if not Core.db or type(Core.db.marketPrices) ~= "table" then
        return
    end
    local freshByID = {}
    for _, mat in ipairs(Data.MATERIALS) do
        local mp = Core.db.marketPrices[mat.itemID]
        if mp and type(mp.tiers) == "table" and #mp.tiers >= 2 and (mp.tiersUpdatedAt or 0) > 0 then
            local deal = self:EvaluateMaterialTiers(mat, mp.tiers, mp.totalQty or 0)
            if deal then
                freshByID[mat.itemID] = deal
            end
        end
    end
    self.baitsByItemID = freshByID
    local list = {}
    for _, d in pairs(freshByID) do
        list[#list + 1] = d
    end
    self.baits = list
    self:SortBaits()
    if NS.UI and NS.UI.UpdateTabLabels then
        NS.UI:UpdateTabLabels()
    end
end

function AntiBait:ClearBaits()
    self.baits = {}
    self.baitsByItemID = {}
    self.alertedSigs = {}
    if NS.UI then
        if NS.UI.UpdateTabLabels then
            NS.UI:UpdateTabLabels()
        end
        if NS.UI.RefreshAntiBait then
            NS.UI:RefreshAntiBait()
        end
    end
end

-- ============================================================================
-- Continuous Commodity Loop Scanner (Modern AH C_AuctionHouse)
-- ============================================================================
function AntiBait:StartScan()
    Core:EnsureDB()
    if not Core:IsAHOpen() then
        Core:Print(Tr("|cffEF4444Ouvrez l'Hôtel des Ventes pour lancer le scanner Anti-Bait.|r", "|cffEF4444Open the Auction House to start the Anti-Bait scanner.|r"))
        return false
    end
    if not (Core.useModernAH and C_AuctionHouse and type(C_AuctionHouse.SendSearchQuery) == "function") then
        Core:Print(Tr("|cffF59E0BLe scanner Anti-Bait nécessite l'HV moderne (commodities) de WoW Forever.|r", "|cffF59E0BThe Anti-Bait scanner requires WoW Forever's modern commodity Auction House.|r"))
        return false
    end

    -- Coordinate cleanly with Armor Sniper so they never fight for AH throttle slots
    if NS.Scanner and NS.Scanner.mode ~= "IDLE" then
        NS.Scanner:StopAll(Tr("Sniper mis en pause (Anti-Bait actif)", "Sniper paused (Anti-Bait active)"))
    end

    self.watchList = self:BuildWatchList()
    if #self.watchList == 0 then
        return false
    end

    self.isScanning = true
    self.scanIdx = 0
    self.cycleCount = 1
    self.awaitingItemID = nil
    self.querySentAt = 0
    self.waitingNextCycleUntil = 0
    self.nextQueryAt = GetTime() + 0.05
    self.alertedSigs = {}

    self:SetStatus(
        TrF("Scan Anti-Bait #%d (%d compos)...", "Anti-Bait pass #%d (%d mats)...", self.cycleCount, #self.watchList),
        string.format("0/%d", #self.watchList),
        0
    )

    if NS.UI and NS.UI.RefreshAntiBait then
        NS.UI:RefreshAntiBait()
    end
    return true
end

function AntiBait:StopScan(reason)
    local wasScanning = self.isScanning
    self.isScanning = false
    self.awaitingItemID = nil
    self.querySentAt = 0
    self.nextQueryAt = 0
    self.waitingNextCycleUntil = 0
    if reason then
        self:SetStatus(reason, "", 0)
    elseif wasScanning then
        self:SetStatus(Tr("Anti-Bait arrêté", "Anti-Bait stopped"), "", 0)
    end
    if NS.UI and NS.UI.RefreshAntiBait then
        NS.UI:RefreshAntiBait()
    end
end

function AntiBait:ToggleScan()
    if self.isScanning then
        self:StopScan()
    else
        self:StartScan()
    end
end

function AntiBait:QuerySingleMaterial(itemID)
    if not itemID or not Core:IsAHOpen() or not (Core.useModernAH and C_AuctionHouse and C_AuctionHouse.SendSearchQuery) then
        return false
    end
    if not IsModernThrottleReady() then
        return false
    end
    local itemKey
    if C_AuctionHouse.MakeItemKey then
        itemKey = C_AuctionHouse.MakeItemKey(itemID, 0, 0, 0)
    else
        itemKey = { itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
    end
    local sorts = {}
    if Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price then
        sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
    end
    local ok = pcall(C_AuctionHouse.SendSearchQuery, itemKey, sorts, false)
    if ok then
        self.awaitingItemID = itemID
        self.querySentAt = GetTime()
        return true
    end
    return false
end

function AntiBait:DispatchNextQuery()
    if not self.isScanning or not Core:IsAHOpen() then
        return
    end
    -- Yield throttle completely while user is confirming a bait purchase
    if self.activePurchase then
        return
    end
    if self.awaitingItemID then
        return
    end
    if not IsModernThrottleReady() then
        return
    end

    if #self.watchList == 0 then
        self.watchList = self:BuildWatchList()
    end
    if #self.watchList == 0 then
        self:StopScan()
        return
    end

    self.scanIdx = self.scanIdx + 1
    if self.scanIdx > #self.watchList then
        self.scanIdx = 0
        self.cycleCount = self.cycleCount + 1
        local loopOn = Core.db and Core.db.settings and Core.db.settings.loopScan
        if loopOn then
            self.waitingNextCycleUntil = GetTime() + LOOP_RESTART_DELAY
            self:SetStatus(
                TrF("Passage #%d terminé (%d appât(s)) — Relance...", "Pass #%d done (%d bait(s)) — Restarting...", self.cycleCount - 1, #self.baits),
                string.format("%d/%d", #self.watchList, #self.watchList),
                1
            )
        else
            self:StopScan(TrF("Scan terminé — %d appât(s) trouvé(s)", "Scan complete — %d bait(s) found", #self.baits))
        end
        return
    end

    local mat = self.watchList[self.scanIdx]
    if self:QuerySingleMaterial(mat.itemID) then
        self:SetStatus(
            TrF("Passage #%d — %s...", "Pass #%d — %s...", self.cycleCount, Data:GetMaterialDisplayName(mat.key)),
            string.format("%d/%d", self.scanIdx, #self.watchList),
            self.scanIdx / #self.watchList
        )
    else
        -- Retry shortly if query couldn't send
        self.scanIdx = self.scanIdx - 1
        self.nextQueryAt = GetTime() + 0.35
    end
end

-- ============================================================================
-- Commodity Search Result Ingestion (shared across Anti-Bait, Selling & Sniper!)
-- ============================================================================
function AntiBait:OnCommoditySearchResultsUpdated(eventItemID)
    if not Core.useModernAH or not C_AuctionHouse then
        return
    end
    local itemID = eventItemID or self.awaitingItemID or self.pendingDirectSnipeID
    if not itemID then
        return
    end

    local mat = Data.MATERIALS_BY_ID[itemID]
    if self.awaitingItemID == itemID then
        self.awaitingItemID = nil
        self.querySentAt = 0
        self.nextQueryAt = GetTime() + QUERY_STEP_DELAY
    end
    if not mat then
        return
    end

    local num = (C_AuctionHouse.GetNumCommoditySearchResults and C_AuctionHouse.GetNumCommoditySearchResults(itemID)) or 0
    local tierMap = {}
    local totalQty = 0
    local minPrice = nil

    for i = 1, num do
        local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
        if info and info.unitPrice and info.unitPrice > 0 and (info.quantity or 0) > 0 then
            local p = math.floor(info.unitPrice + 0.5)
            local q = info.quantity or 0
            totalQty = totalQty + q
            if not minPrice or p < minPrice then
                minPrice = p
            end
            tierMap[p] = (tierMap[p] or 0) + q
        end
    end

    local tiers = {}
    for p, q in pairs(tierMap) do
        tiers[#tiers + 1] = { price = p, qty = q }
    end
    table.sort(tiers, function(a, b)
        return a.price < b.price
    end)

    -- Evaluate live order book BEFORE recording price so we know whether tier 1 is a bait or a real market wall
    local prevRecordedPrice = Core.db and Core.db.prices and Data:GetMaterialPrice(mat.key, Core.db.prices) or nil
    local deal = self:EvaluateMaterialTiers(mat, tiers, totalQty)
    local hasLiveWallTrap = false
    if #tiers >= 2 and (tiers[1].qty or 0) <= 3 and (tiers[1].price or 0) > 0 and (tiers[2].price or 0) > 0 then
        if tiers[1].price < math.floor(tiers[2].price * 0.85) then
            hasLiveWallTrap = true
        end
    end
    local isVerifiedRealWall = (deal == nil and not hasLiveWallTrap and #tiers >= 1 and minPrice ~= nil and minPrice > 0)

    -- Keep marketPrices & material prices fresh; if the live order book proved there is NO bait trap,
    -- update refPrice immediately so genuine market drops unlock in the Selling tab instead of looping!
    -- Never overwrite faction material prices or history when scanning at a Neutral Goblin AH.
    local now = time()
    if minPrice and minPrice > 0 and not Core:IsNeutralAH() then
        Core:RecordMaterialPrice(mat.key, minPrice, now, isVerifiedRealWall)
        if type(Core.db.marketPrices) ~= "table" then
            Core.db.marketPrices = {}
        end
        Core.db.marketPrices[itemID] = {
            price = minPrice,
            totalQty = totalQty,
            updatedAt = now,
            tiers = tiers,
            tiersUpdatedAt = now,
        }
    end

    -- If user clicked Snipe from a locked Selling row and a small <=3 unit bait trap exists (even below Anti-Bait min profit),
    -- synthesize a direct clearing deal so they can still clear the trap in 2 clicks.
    if not deal and self.pendingDirectSnipeID == itemID and hasLiveWallTrap then
        local t1, t2 = tiers[1], tiers[2]
        local itemName, itemLink, _, _, _, _, _, _, _, itemTexture = Data.GetItemInfo(mat.itemID)
        if not itemTexture then
            itemTexture = select(5, Data.GetItemInfoInstant(mat.itemID))
        end
        local resaleUnitNet = math.floor(((t2.price - 1) * Data.AH_TAX_MULTIPLIER) + 0.5)
        local totalCost = t1.price * t1.qty
        deal = {
            itemID = mat.itemID,
            matKey = mat.key,
            itemName = itemName or mat.fallbackName,
            itemLink = itemLink,
            texture = itemTexture,
            baitQty = t1.qty,
            tier1Qty = t1.qty,
            totalMarketQty = totalQty,
            minUnitPrice = t1.price,
            maxUnitPrice = t1.price,
            avgUnitPrice = t1.price,
            totalCost = totalCost,
            wallPrice = t2.price,
            resaleUnitNet = resaleUnitNet,
            estNetProfit = math.max(0, (resaleUnitNet * t1.qty) - totalCost),
            discountPct = ((t2.price - t1.price) / t2.price) * 100,
            roiPct = (totalCost > 0) and (((resaleUnitNet * t1.qty) - totalCost) / totalCost) * 100 or 0,
            isClassicTrap = true,
            foundAt = now,
            sig = string.format("%d:%d:%d", mat.itemID, t1.price, t1.qty),
        }
    end

    self:UpsertBait(itemID, deal)

    -- Refresh Selling tab if user is viewing it (e.g. bait cleared or genuine market wall verified)
    if NS.Selling and NS.UI and NS.UI.activeTab == "SELLING" then
        NS.Selling:ScanBags()
    end

    -- If user clicked "Snipe" directly from a locked Selling row and we needed fresh tiers first:
    if self.pendingDirectSnipeID == itemID then
        self.pendingDirectSnipeID = nil
        if deal then
            Core:Print(TrF(
                "|cffF59E0BAppât vérifié :|r %dx %s à %s (mur %s) — recliquez sur |cffA3E635Snipe|r pour lancer l'achat !",
                "|cffF59E0BBait verified:|r %dx %s at %s (wall %s) — click |cffA3E635Snipe|r again to start purchase!",
                deal.baitQty,
                deal.itemLink or deal.itemName,
                Data:FormatMoney(deal.minUnitPrice),
                Data:FormatMoney(deal.wallPrice)
            ))
        elseif isVerifiedRealWall and prevRecordedPrice and minPrice <= prevRecordedPrice then
            local tier1Qty = (tiers[1] and tiers[1].qty) or totalQty or 0
            Core:Print(TrF(
                "|cffA3E635Aucun appât (vrai mur HV : %d u. à %s)|r — prix de référence mis à jour, prêt à poster !",
                "|cffA3E635No bait found (real AH wall: %d u. at %s)|r — reference price updated, ready to post!",
                tier1Qty,
                Data:FormatMoney(minPrice)
            ))
        else
            Core:Print(TrF(
                "|cffA3E635L'appât a déjà disparu — prix mis à jour (%s) !|r",
                "|cffA3E635Bait is already gone — price refreshed (%s)!|r",
                minPrice and Data:FormatMoney(minPrice) or "?"
            ))
        end
        if NS.UI and NS.UI.RefreshSellingList then
            NS.UI:RefreshSellingList()
        end
    end
end

-- ============================================================================
-- Safe 2-Click Commodity Counter-Bait Purchase (100% ToS Compliant)
-- ============================================================================
function AntiBait:IsPurchasePendingForItem(itemID)
    local p = self.activePurchase
    if not p then
        return false, nil
    end
    if itemID and p.itemID ~= itemID then
        return false, nil
    end
    return true, p.state
end

function AntiBait:CancelActivePurchase(silent)
    local p = self.activePurchase
    if not p then
        return
    end
    if C_AuctionHouse and type(C_AuctionHouse.CancelCommoditiesPurchase) == "function" then
        pcall(C_AuctionHouse.CancelCommoditiesPurchase)
    end
    self.activePurchase = nil
    if not silent then
        Core:Print(Tr("Achat contre-appât annulé.", "Counter-bait purchase canceled."))
    end
    if NS.UI then
        if NS.UI.RefreshAntiBait then
            NS.UI:RefreshAntiBait()
        end
        if NS.UI.RefreshSellingList then
            NS.UI:RefreshSellingList()
        end
    end
end

--- Triggered strictly by a physical user click on a bait row (Anti-Bait tab or Selling shortcut).
--- Click 1: StartCommoditiesPurchase(itemID, qty) -> server locks current lowest price.
--- Click 2: ConfirmCommoditiesPurchase(itemID, qty) -> completes purchase if price is still a bait!
function AntiBait:BuyOrConfirmDeal(deal)
    if not deal or not deal.itemID then
        return false
    end
    if not Core:IsAHOpen() then
        Core:Print(Tr("|cffEF4444Ouvrez l'Hôtel des Ventes pour acheter cet appât.|r", "|cffEF4444Open the Auction House to buy this bait.|r"))
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        Core:Print(Tr("|cffEF4444Impossible d'acheter en combat.|r", "|cffEF4444Cannot buy auctions in combat.|r"))
        return false
    end
    if not (Core.useModernAH and C_AuctionHouse and C_AuctionHouse.StartCommoditiesPurchase and C_AuctionHouse.ConfirmCommoditiesPurchase) then
        Core:Print(Tr("|cffEF4444Achat commodity indisponible sur ce client.|r", "|cffEF4444Commodity purchase unavailable on this client.|r"))
        return false
    end

    local now = GetTime()
    local p = self.activePurchase

    -- 1. If user clicked Confirm on an already-locked purchase for this exact item -> Click 2!
    if p and p.itemID == deal.itemID and p.state == "CONFIRM_COMMODITY" then
        if p.confirmExpiresAt and now > p.confirmExpiresAt then
            self:CancelActivePurchase(true)
            Core:Print(Tr("|cffF59E0BDélai de confirmation expiré — recliquez pour relancer.|r", "|cffF59E0BConfirmation timed out — click again to retry.|r"))
            return false
        end
        local total = p.pendingTotalPrice or p.maxTotalPrice or 0
        if GetMoney and total > 0 and GetMoney() < total then
            self:CancelActivePurchase(true)
            Core:Print(Tr("|cffEF4444Fonds insuffisants pour acheter cet appât.|r", "|cffEF4444Not enough gold to buy this bait.|r"))
            return false
        end
        p.state = "CONFIRMING"
        if NS.Scanner then
            NS.Scanner.lastBidSentAt = now
        end
        C_AuctionHouse.ConfirmCommoditiesPurchase(p.itemID, p.qty)
        if NS.UI then
            if NS.UI.RefreshAntiBait then NS.UI:RefreshAntiBait() end
            if NS.UI.RefreshSellingList then NS.UI:RefreshSellingList() end
        end
        return true
    end

    -- Cancel any stale/different pending purchase before starting a new one
    if p then
        self:CancelActivePurchase(true)
    end
    -- Also cancel any active Arcane Salvager commodity purchase so they never collide on COMMODITY_PRICE_UPDATED
    if NS.Scanner and NS.Scanner.salvagerAH and NS.Scanner.salvagerAH.state ~= "IDLE" then
        NS.Scanner:CancelSalvagerPurchase()
    end

    if not IsModernThrottleReady() then
        Core:Print(Tr("|cffF59E0BHV occupé — recliquez dans un instant !|r", "|cffF59E0BAH busy — click again in a moment!|r"))
        return false
    end

    local qty = math.max(1, deal.baitQty or 1)
    local maxTotal = deal.totalCost or (deal.maxUnitPrice * qty)
    if GetMoney and maxTotal > 0 and GetMoney() < maxTotal then
        -- Trim quantity down to what player can afford right now
        local affordable = math.floor(GetMoney() / math.max(1, deal.maxUnitPrice or deal.minUnitPrice))
        if affordable <= 0 then
            Core:Print(Tr("|cffEF4444Fonds insuffisants pour acheter cet appât.|r", "|cffEF4444Not enough gold to buy this bait.|r"))
            return false
        end
        qty = math.min(qty, affordable)
        maxTotal = qty * (deal.maxUnitPrice or deal.minUnitPrice)
    end

    self.activePurchase = {
        itemID = deal.itemID,
        matKey = deal.matKey,
        itemName = deal.itemLink or deal.itemName,
        qty = qty,
        maxUnitPrice = deal.maxUnitPrice or deal.minUnitPrice,
        maxTotalPrice = maxTotal,
        wallPrice = deal.wallPrice,
        resaleUnitNet = deal.resaleUnitNet,
        state = "WAITING_PRICE",
        startedAt = now,
        confirmExpiresAt = now + PURCHASE_CONFIRM_TTL,
    }
    if NS.Scanner then
        NS.Scanner.lastBidSentAt = now
    end

    C_AuctionHouse.StartCommoditiesPurchase(deal.itemID, qty)

    if NS.UI then
        if NS.UI.RefreshAntiBait then NS.UI:RefreshAntiBait() end
        if NS.UI.RefreshSellingList then NS.UI:RefreshSellingList() end
    end
    return true
end

--- Shortcut called from a locked bait row in the Selling tab.
--- Uses live deal if already analyzed, otherwise fetches live commodity tiers first.
function AntiBait:SnipeBaitForMaterial(matKey, itemID)
    if not itemID then
        local mat = matKey and Data.MATERIALS_BY_KEY[matKey]
        itemID = mat and mat.itemID or nil
    end
    if not itemID then
        return false
    end

    -- If already confirming this exact item, complete click 2 immediately!
    local p = self.activePurchase
    if p and p.itemID == itemID and p.state == "CONFIRM_COMMODITY" then
        local deal = self.baitsByItemID[itemID] or {
            itemID = p.itemID,
            matKey = p.matKey,
            itemName = p.itemName,
            baitQty = p.qty,
            minUnitPrice = p.maxUnitPrice,
            maxUnitPrice = p.maxUnitPrice,
            totalCost = p.maxTotalPrice,
            wallPrice = p.wallPrice,
            resaleUnitNet = p.resaleUnitNet,
        }
        return self:BuyOrConfirmDeal(deal)
    end

    -- Check if we already have a fresh analyzed bait deal (<= 20s old)
    local deal = self.baitsByItemID[itemID]
    if deal and (time() - (deal.foundAt or 0)) <= 20 then
        return self:BuyOrConfirmDeal(deal)
    end

    -- Otherwise fetch fresh live commodity tiers from AH first
    if not Core:IsAHOpen() then
        Core:Print(Tr("|cffEF4444Ouvrez l'Hôtel des Ventes pour sniper cet appât.|r", "|cffEF4444Open the Auction House to snipe this bait.|r"))
        return false
    end
    self.pendingDirectSnipeID = itemID
    if self:QuerySingleMaterial(itemID) then
        Core:Print(Tr("Vérification du mur HV en direct...", "Checking live AH order book..."))
        return true
    else
        self.pendingDirectSnipeID = nil
        Core:Print(Tr("|cffF59E0BHV occupé — réessayez dans un instant.|r", "|cffF59E0BAH busy — try again in a moment.|r"))
        return false
    end
end

function AntiBait:OnCommodityPriceUpdated(updatedUnitPrice, updatedTotalPrice)
    local p = self.activePurchase
    if not p or (p.state ~= "WAITING_PRICE" and p.state ~= "CONFIRM_COMMODITY") then
        return
    end

    local unitP = updatedUnitPrice or (updatedTotalPrice and p.qty > 0 and math.floor((updatedTotalPrice / p.qty) + 0.5)) or 0
    local totalP = updatedTotalPrice or (unitP * p.qty)

    -- CRITICAL ANTI-TRAP GUARD:
    -- Abort immediately if the bait was already bought/canceled and the server returned normal wall price!
    local maxSafeUnit = math.floor((p.wallPrice * (1 - (self:GetMinDiscountPct() / 100))) + 0.5)
    local stillProfitable = (p.resaleUnitNet and unitP > 0 and unitP < p.resaleUnitNet)
    if unitP <= 0 or (unitP > maxSafeUnit and unitP > p.maxUnitPrice) or (not stillProfitable) then
        self:CancelActivePurchase(true)
        self:UpsertBait(p.itemID, nil)
        self.pendingRefreshItemID = p.itemID
        self.pendingRefreshAt = GetTime() + 0.45
        Core:Print(TrF(
            "|cffF59E0BAppât déjà parti !|r Prix remonté à %s — achat annulé par sécurité.",
            "|cffF59E0BBait already gone!|r Price jumped to %s — purchase safely canceled.",
            Data:FormatMoney(unitP)
        ))
        return
    end

    p.pendingUnitPrice = unitP
    p.pendingTotalPrice = totalP
    p.state = "CONFIRM_COMMODITY"
    p.confirmExpiresAt = GetTime() + PURCHASE_CONFIRM_TTL

    local estProfit = (p.resaleUnitNet * p.qty) - totalP
    Core:Print(TrF(
        "|cffA3E635Appât verrouillé :|r %dx %s pour %s (profit net est. +%s) — recliquez sur |cffA3E635Confirmer !|r",
        "|cffA3E635Bait locked:|r %dx %s for %s (est. net profit +%s) — click |cffA3E635Confirm!|r",
        p.qty,
        p.itemName,
        Data:FormatMoney(totalP),
        Data:FormatMoney(math.max(0, estProfit))
    ))

    if NS.UI then
        if NS.UI.RefreshAntiBait then NS.UI:RefreshAntiBait() end
        if NS.UI.RefreshSellingList then NS.UI:RefreshSellingList() end
    end
end

function AntiBait:OnCommodityPriceUnavailable()
    local p = self.activePurchase
    if not p then
        return
    end
    local itemID = p.itemID
    self.activePurchase = nil
    self:UpsertBait(itemID, nil)
    Core:Print(Tr("|cffF59E0BAppât indisponible (déjà acheté par quelqu'un d'autre).|r", "|cffF59E0BBait unavailable (already snapped up).|r"))
    if NS.UI then
        if NS.UI.RefreshAntiBait then NS.UI:RefreshAntiBait() end
        if NS.UI.RefreshSellingList then NS.UI:RefreshSellingList() end
    end
end

function AntiBait:OnCommodityPurchaseSucceeded()
    local p = self.activePurchase
    if not p or p.state ~= "CONFIRMING" then
        return
    end
    local paid = p.pendingTotalPrice or p.maxTotalPrice or 0
    local estProfit = math.max(0, ((p.resaleUnitNet or 0) * p.qty) - paid)

    self.sessionStats.count = self.sessionStats.count + 1
    self.sessionStats.units = self.sessionStats.units + (p.qty or 0)
    self.sessionStats.spent = self.sessionStats.spent + paid
    self.sessionStats.estProfit = self.sessionStats.estProfit + estProfit

    local itemID = p.itemID
    local qty = p.qty
    local itemName = p.itemName
    self.activePurchase = nil
    self:UpsertBait(itemID, nil)

    Core:Print(TrF(
        "|cffA3E635Appât volé !|r %dx %s acheté pour %s (profit net est. |cffA3E635+%s|r) — prix HV réactualisé.",
        "|cffA3E635Bait stolen!|r Bought %dx %s for %s (est. net profit |cffA3E635+%s|r) — refreshing AH price.",
        qty,
        itemName,
        Data:FormatMoney(paid),
        Data:FormatMoney(estProfit)
    ))

    -- Re-query this material shortly so Selling unlocks back to normal market price immediately
    self.pendingRefreshItemID = itemID
    self.pendingRefreshAt = GetTime() + 0.55

    if NS.UI then
        if NS.UI.RefreshAntiBait then NS.UI:RefreshAntiBait() end
        if NS.UI.RefreshSellingList then NS.UI:RefreshSellingList() end
    end
end

function AntiBait:OnCommodityPurchaseFailed()
    local p = self.activePurchase
    if not p or (p.state ~= "CONFIRMING" and p.state ~= "WAITING_PRICE") then
        return
    end
    local itemID = p.itemID
    self.activePurchase = nil
    self:UpsertBait(itemID, nil)
    self.pendingRefreshItemID = itemID
    self.pendingRefreshAt = GetTime() + 0.50
    Core:Print(Tr("|cffEF4444Achat contre-appât annulé ou expiré (le prix a changé).|r", "|cffEF4444Counter-bait purchase failed (price changed).|r"))
    if NS.UI then
        if NS.UI.RefreshAntiBait then NS.UI:RefreshAntiBait() end
        if NS.UI.RefreshSellingList then NS.UI:RefreshSellingList() end
    end
end

function AntiBait:OnAuctionHouseClosed()
    self:StopScan(Tr("Prêt — Ouvrez l'HV pour traquer les appâts", "Ready — Open the AH to hunt baits"))
    self.pendingDirectSnipeID = nil
    self.pendingRefreshItemID = nil
    self.pendingRefreshAt = 0
    if self.activePurchase then
        self:CancelActivePurchase(true)
    end
end

-- ============================================================================
-- Background Scheduler Ticker
-- ============================================================================
local tickerFrame = CreateFrame("Frame")
local tickAccum = 0

tickerFrame:SetScript("OnUpdate", function(_, elapsed)
    tickAccum = tickAccum + elapsed
    if tickAccum < 0.08 then
        return
    end
    tickAccum = 0

    local now = GetTime()

    -- Expire stale unconfirmed purchase cleanly
    if AntiBait.activePurchase and AntiBait.activePurchase.confirmExpiresAt
        and now > AntiBait.activePurchase.confirmExpiresAt then
        AntiBait:CancelActivePurchase(true)
    end

    if not Core:IsAHOpen() then
        return
    end

    -- Post-purchase / post-abort price refresh so Selling tab immediately unlocks
    if AntiBait.pendingRefreshItemID and now >= (AntiBait.pendingRefreshAt or 0)
        and (not AntiBait.activePurchase) and (not AntiBait.awaitingItemID) then
        local id = AntiBait.pendingRefreshItemID
        AntiBait.pendingRefreshItemID = nil
        AntiBait.pendingRefreshAt = 0
        AntiBait:QuerySingleMaterial(id)
        return
    end

    if not AntiBait.isScanning then
        return
    end

    -- Timeout recovery for dropped commodity search responses
    if AntiBait.awaitingItemID and (now - (AntiBait.querySentAt or 0)) >= QUERY_TIMEOUT then
        AntiBait.awaitingItemID = nil
        AntiBait.nextQueryAt = now + 0.30
    end

    if AntiBait.waitingNextCycleUntil and AntiBait.waitingNextCycleUntil > 0 then
        if now >= AntiBait.waitingNextCycleUntil then
            AntiBait.waitingNextCycleUntil = 0
            AntiBait.nextQueryAt = now
        else
            return
        end
    end

    if (not AntiBait.awaitingItemID) and (not AntiBait.activePurchase) and now >= (AntiBait.nextQueryAt or 0) then
        AntiBait:DispatchNextQuery()
    end
end)
