local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF
local Data = NS.Data
local Core = NS.Core

local Scanner = {}
NS.Scanner = Scanner

-- ============================================================================
-- Constants & State
-- ============================================================================
local POLL_INTERVAL        = 0.05  -- Throttle check interval
local QUERY_TIMEOUT        = 8.0   -- Seconds before recovering if AH event drops
local CACHE_RETRY_INTERVAL = 0.40  -- Retry interval while waiting for GetItemInfo cache
local MAX_CACHE_RETRIES    = 8     -- Max cache retries per material (legacy)
local PAGE_REPARSE_DELAY   = 0.35  -- Delay to re-parse page when green items are uncached
local MAX_PAGE_REPARSES    = 2     -- Max re-parses per legacy sniper page
local MAX_MAT_PAGES_FOUND  = 3     -- Max pages to scan per material once buyout found (legacy)
local MAX_MAT_PAGES_EMPTY  = 8     -- Max pages to scan per material if bid-only (legacy)
local PAGE_STEP_DELAY      = 0.20  -- Small breathing delay between legacy queries
local BUY_PRIORITY_YIELD   = 2.50  -- Pause background sniper queries while user is clicking/scrolling to buy
local DETAIL_DELAY_WITH_DEALS = 0.25 -- Gentle pacing once deals are live so AH throttle stays open for instant buys
local THROTTLE_DROP_RETRY  = 0.35  -- Fast retry delay if AH server drops a throttled query
local CYCLE_RESTART_DELAY  = 4.00  -- Visible countdown (seconds) before starting next loop pass
local MAX_BROWSE_RESULTS   = 1500  -- Safety cap for modern browse pagination
local AUTO_SCAN_DELAY      = 0.45  -- Brief delay on AH open so owned-auctions query settles first
local AUTO_SCAN_COOLDOWN_MODERN = 15   -- Anti-bounce cooldown (sec) on Modern AH (1 fast query)
local AUTO_SCAN_COOLDOWN_LEGACY = 300  -- Cooldown (sec) on Legacy Classic AH (multi-query scan)

Scanner.mode = "IDLE"              -- "IDLE", "MATERIALS", "SNIPER", "PAUSED", "FOCUS"
Scanner.statusText = Tr("Prêt — Ouvrez l'Hôtel des Ventes", "Ready — Open the Auction House")
Scanner.statusRightText = ""
Scanner.progress = 0               -- 0.0 to 1.0 for live UI progress bar
Scanner.awaitingResponse = false
Scanner.querySentAt = 0
Scanner.pendingQuery = nil
Scanner.nextQueryTime = 0
Scanner.currentQuerySeq = 0
Scanner.pendingAutoMatScanAt = 0
Scanner.pendingSalvagerQueryAt = 0
Scanner.salvagerAH = {
    state = "IDLE",          -- "IDLE", "SEARCHING", "WAITING_PRICE", "CONFIRM_COMMODITY", "CONFIRMING"
    price = nil,
    totalQty = 0,
    available = false,
    isCommodity = nil,       -- true = stackable commodity, false = individual item (1-click PlaceBid)
    auctionID = nil,
    pendingTotalPrice = nil,
    confirmExpiresAt = 0,
    fetchedAt = 0,
}

-- Pass / Cycle telemetry for clear UI feedback (start, progress, end, nothing found)
Scanner.cycleCount = 0
Scanner.cycleArmorsScanned = 0
Scanner.waitingNextCycleUntil = 0
Scanner.lastScanSummary = nil      -- { cycle, armors, dealsFound, finishedAt }

-- Legacy material scan state
Scanner.matIndex = 0
Scanner.matPage = 0
Scanner.matMinUnit = nil
Scanner.matFoundBuyout = false
Scanner.matCacheRetries = 0
Scanner.matWaitCacheUntil = 0

-- Modern C_AuctionHouse state
Scanner.modernAction = nil         -- "MATS_BROWSE", "MATS_MORE", "MATS_SINGLE", "SNIPER_BROWSE", "SNIPER_MORE", "SNIPER_DETAIL"
Scanner.lastModernQuery = nil      -- Last dispatched modern query (for fast retry on throttle drop)
Scanner.immediateDispatchScheduled = false
Scanner.modernMatFound = {}        -- [itemID] = minPrice
Scanner.modernBrowseCursor = 0
Scanner.modernCandidateQueue = {}
Scanner.modernCandidateIdx = 0
Scanner.modernBracketDeals = {}
Scanner.modernPageHasNewDeal = false
Scanner.modernBracketAlertPlayed = false
Scanner.pendingAuctionIDs = {}     -- [auctionID] = true to prevent rapid-scroll double buys

-- Sniper loop state (shared / legacy)
Scanner.activeBrackets = {}
Scanner.bracketIdx = 1
Scanner.sniperPage = 0
Scanner.sniperTotalPages = 1
Scanner.pageReparseCount = 0
Scanner.pageReparseAt = 0
Scanner.pendingReparse = false
Scanner.pageHasNewDeal = false

-- Focus (re-target) state (legacy AH)
Scanner.focusDeal = nil

-- Sniper Feed results & alert deduplication
Scanner.deals = {}                 -- Array of profitable auction records (sorted by profit desc)
Scanner.alertedKeys = {}           -- Set of deal keys already alerted with PlaySound
Scanner.pendingListIndices = {}    -- [listIndex] = expireTime (legacy AH)
Scanner.pendingPurchases = {}      -- FIFO queue of sent bids awaiting server confirmation
Scanner.lastBidSentAt = 0          -- Throttle guard to prevent dropped bids during rapid scroll
Scanner.buyPriorityUntil = 0       -- Pause background sniper queries until this timestamp so PlaceBid always wins AH throttle
Scanner.receivedModernWonEvent = false -- Prevents any double-confirm between formatted notification and CHAT_MSG_SYSTEM

-- Mousewheel fast-buy binding state (TSM / Forever Forge style)
Scanner.wheelOwner = nil
Scanner.wheelBuyBtn = nil
Scanner.wheelBindingsActive = false
Scanner.wheelBoundModifier = nil
Scanner.pendingWheelClear = false

-- ============================================================================
-- Dedicated Mousewheel Buy Button & Override Binding Management
-- Strictly Blizzard ToS compliant: 1 wheel notch = 1 hardware event = 1 Bid/Buyout
-- ============================================================================
function Scanner:InitWheelBuyButton()
    if self.wheelBuyBtn then
        return
    end

    local owner = CreateFrame("Frame", "SalvageSniperWheelOwner", UIParent)
    self.wheelOwner = owner

    -- Dedicated offscreen button invoked by SetOverrideBindingClick
    -- Register BOTH AnyDown and AnyUp (modern 10.x/12.x WoW dispatches wheel binds on Down)
    -- with same-frame dedup so 1 wheel notch ALWAYS fires strictly 1 PlaceBid/PlaceAuctionBid.
    local btn = CreateFrame("Button", "SalvageSniperWheelBuyBtn", UIParent)
    btn:SetSize(1, 1)
    btn:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -200, -200)
    btn:RegisterForClicks("AnyDown", "AnyUp")
    local lastWheelClickTime = 0
    btn:SetScript("OnClick", function()
        local now = GetTime()
        if (now - lastWheelClickTime) < 0.03 then
            return
        end
        lastWheelClickTime = now
        Scanner:BuyFirstAvailableDeal()
    end)
    btn:Show()
    self.wheelBuyBtn = btn
end

--- Checks whether the configured wheel modifier key is currently held down.
function Scanner:IsWheelModifierPressed()
    local mod = (Core.db and Core.db.settings and Core.db.settings.wheelBuyModifier) or "CTRL"
    if mod == "CTRL" then
        return (IsControlKeyDown and IsControlKeyDown()) and true or false
    elseif mod == "SHIFT" then
        return (IsShiftKeyDown and IsShiftKeyDown()) and true or false
    end
    -- "DIRECT" (free wheel anywhere) or "NONE" (hover window): no modifier key required
    return true
end

function Scanner:IsWheelModeEligible()
    if not Core.db or not Core.db.settings or not Core.db.settings.wheelBuyEnabled then
        return false
    end
    if not Core:IsAHOpen() then
        return false
    end
    if self.mode ~= "SNIPER" and self.mode ~= "PAUSED" and not (self.mode == "IDLE" and #self.deals > 0) then
        return false
    end
    if not (NS.UI and NS.UI.mainFrame and NS.UI.mainFrame:IsShown()) then
        return false
    end
    if NS.UI.activeTab and NS.UI.activeTab ~= "SNIPER" then
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        return false
    end
    return true
end

function Scanner:ShouldWheelBeBoundNow()
    if not self:IsWheelModeEligible() then
        return false
    end
    local mod = Core.db.settings.wheelBuyModifier or "CTRL"
    -- Never hijack the wheel while hovering the global margin stepper widget
    if (mod == "NONE" or mod == "DIRECT") and MouseIsOver and NS.UI and NS.UI.marginWidget and MouseIsOver(NS.UI.marginWidget) then
        return false
    end
    if mod == "NONE" then
        return (MouseIsOver and NS.UI and NS.UI.mainFrame and MouseIsOver(NS.UI.mainFrame)) and true or false
    end
    -- "DIRECT", "CTRL", "SHIFT": bound globally while eligible
    return true
end

function Scanner:ClearWheelBindings()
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
    if wasActive then
        Core:Debug("Raccourcis molette désactivés (ClearOverrideBindings).")
    end
    if NS.UI then
        NS.UI:UpdateWheelFooter()
        NS.UI:RefreshFeed()
    end
end

function Scanner:UpdateWheelBindings()
    self:InitWheelBuyButton()

    if InCombatLockdown and InCombatLockdown() then
        if self.wheelBindingsActive then
            self.pendingWheelClear = true
        end
        if NS.UI then
            NS.UI:UpdateWheelFooter()
        end
        return
    end

    if self:ShouldWheelBeBoundNow() then
        local mod = Core.db.settings.wheelBuyModifier or "CTRL"
        if not self.wheelBindingsActive or self.wheelBoundModifier ~= mod then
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
                SetOverrideBindingClick(self.wheelOwner, true, prefix .. "MOUSEWHEELUP", "SalvageSniperWheelBuyBtn", "LeftButton")
                SetOverrideBindingClick(self.wheelOwner, true, prefix .. "MOUSEWHEELDOWN", "SalvageSniperWheelBuyBtn", "LeftButton")
                self.wheelBindingsActive = true
                self.wheelBoundModifier = mod
                self.pendingWheelClear = false
                Core:Debug("Raccourcis molette activés : " .. prefix .. "MOUSEWHEELUP/DOWN -> SalvageSniperWheelBuyBtn")
            end
            if NS.UI then
                NS.UI:UpdateWheelFooter()
                NS.UI:RefreshFeed()
            end
        end
    else
        if self.wheelBindingsActive or self.pendingWheelClear then
            self:ClearWheelBindings()
        elseif NS.UI then
            NS.UI:UpdateWheelFooter()
        end
    end
end

function Scanner:OnEnterCombat()
    self:ClearWheelBindings()
end

function Scanner:OnLeaveCombat()
    self:UpdateWheelBindings()
end

function Scanner:GetNextWheelBuyDeal()
    for _, deal in ipairs(self.deals) do
        if not deal.pending and deal.isLiveOnPage then
            return deal
        end
    end
    return nil
end

function Scanner:BuyFirstAvailableDeal()
    if not self:IsWheelModeEligible() then
        return
    end

    local deal = self:GetNextWheelBuyDeal()
    if not deal then
        return
    end

    self:BuyOrFocusDeal(deal, true)
end

-- ============================================================================
-- Shared Helpers & Sorting
-- ============================================================================
function Scanner:SetStatus(text, rightText, progress)
    self.statusText = text
    if rightText ~= nil then
        self.statusRightText = rightText
    end
    if progress ~= nil then
        self.progress = math.max(0, math.min(1, progress))
    end
    if NS.UI then
        NS.UI:UpdateStatus(self.statusText, self.statusRightText, self.progress)
    end
end

function Scanner:NotifyStateChanged()
    self:UpdateWheelBindings()
    if NS.UI then
        NS.UI:UpdateControls()
        NS.UI:UpdateStatus(self.statusText, self.statusRightText, self.progress)
        NS.UI:UpdateWheelFooter()
        NS.UI:RefreshFeed()
    end
end

function Scanner:GetFeedSort()
    local sortBy = (Core.db and Core.db.settings and Core.db.settings.feedSortBy) or "PROFIT"
    local sortDir = (Core.db and Core.db.settings and Core.db.settings.feedSortDir) or "DESC"
    return sortBy, sortDir
end

function Scanner:SetFeedSort(sortKey, forceDir)
    Core:EnsureDB()
    local valid = { PROFIT = true, DISCOUNT = true, ILVL = true, BUYOUT = true, NAME = true }
    if not valid[sortKey] then
        sortKey = "PROFIT"
    end
    local curKey, curDir = self:GetFeedSort()
    local newDir
    if forceDir == "ASC" or forceDir == "DESC" then
        newDir = forceDir
    elseif sortKey == curKey then
        newDir = (curDir == "DESC") and "ASC" or "DESC"
    else
        -- Natural default direction per column
        if sortKey == "BUYOUT" or sortKey == "NAME" then
            newDir = "ASC"
        else
            newDir = "DESC"
        end
    end

    Core.db.settings.feedSortBy = sortKey
    Core.db.settings.feedSortDir = newDir

    if PlaySound then
        local clickSound = (SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856
        PlaySound(clickSound, "Master")
    end

    self:SortDeals()
    if NS.UI then
        NS.UI.scrollOffset = 0
        if NS.UI.UpdateFeedSortHeaders then
            NS.UI:UpdateFeedSortHeaders()
        end
        NS.UI:RefreshFeed()
    end
end

function Scanner:SortDeals()
    local sortBy, sortDir = self:GetFeedSort()
    local asc = (sortDir == "ASC")

    table.sort(self.deals, function(a, b)
        if sortBy == "ILVL" then
            local ia = a.itemLevel or 0
            local ib = b.itemLevel or 0
            if ia ~= ib then
                if asc then return ia < ib else return ia > ib end
            end
        elseif sortBy == "BUYOUT" then
            local ba = a.buyoutPrice or 0
            local bb = b.buyoutPrice or 0
            if ba ~= bb then
                if asc then return ba < bb else return ba > bb end
            end
        elseif sortBy == "DISCOUNT" then
            local da = a.discountPct or 0
            local db = b.discountPct or 0
            if da ~= db then
                if asc then return da < db else return da > db end
            end
        elseif sortBy == "NAME" then
            local na = (a.itemName or ""):lower()
            local nb = (b.itemName or ""):lower()
            if na ~= nb then
                if asc then return na < nb else return na > nb end
            end
        else
            -- "PROFIT" (default)
            local pa = a.estimatedProfit or 0
            local pb = b.estimatedProfit or 0
            if pa ~= pb then
                if asc then return pa < pb else return pa > pb end
            end
        end

        -- Deterministic secondary tie-breakers (strict weak ordering)
        local pa = a.estimatedProfit or 0
        local pb = b.estimatedProfit or 0
        if pa ~= pb then
            return pa > pb
        end
        local da = a.discountPct or 0
        local db = b.discountPct or 0
        if da ~= db then
            return da > db
        end
        local ba = a.buyoutPrice or 0
        local bb = b.buyoutPrice or 0
        if ba ~= bb then
            return ba < bb
        end
        local ia = a.itemLevel or 0
        local ib = b.itemLevel or 0
        if ia ~= ib then
            return ia > ib
        end
        return (a.key or "") < (b.key or "")
    end)
end

function Scanner:RemoveDealByKey(key)
    for idx, d in ipairs(self.deals) do
        if d.key == key then
            table.remove(self.deals, idx)
            break
        end
    end
    if self.mode == "IDLE" and #self.deals == 0 then
        self:UpdateWheelBindings()
    end
    if NS.UI then
        NS.UI:RefreshFeed()
    end
end

function Scanner:ClearDeals()
    self.deals = {}
    self.alertedKeys = {}
    self.pendingAuctionIDs = {}
    if self.mode == "IDLE" then
        self:UpdateWheelBindings()
    end
    if NS.UI then
        NS.UI:RefreshFeed()
    end
end

--- Immediately applies a new globalMargin to existing deals in the Sniper Feed.
function Scanner:OnGlobalMarginChanged()
    if #self.deals == 0 then
        return
    end
    local filtered = {}
    for _, deal in ipairs(self.deals) do
        local ev, maxBuyout = Core:GetBracketMetrics(deal.bracketId, deal.isWeapon)
        if ev and maxBuyout and maxBuyout > 0 and deal.buyoutPrice <= maxBuyout then
            local profitCopper, discountPct, roiPct = Data:CalculateProfit(ev, deal.buyoutPrice)
            deal.ev = ev
            deal.maxBuyout = maxBuyout
            deal.estimatedProfit = profitCopper
            deal.discountPct = discountPct
            deal.roiPct = roiPct
            filtered[#filtered + 1] = deal
        end
    end
    self.deals = filtered
    self:SortDeals()
end

local function GetHighestEnabledMaxBuyout(includeWeapons)
    local highest = 0
    local hasAnyComputed = false
    for _, bracket in ipairs(Data.BRACKETS) do
        local cfg = Core:GetBracketConfig(bracket.id)
        if cfg and cfg.enabled then
            local _, maxB = Core:GetBracketMetrics(bracket.id, false)
            if maxB ~= nil then
                hasAnyComputed = true
                if maxB > highest then
                    highest = maxB
                end
            end
            if includeWeapons then
                local _, maxW = Core:GetBracketMetrics(bracket.id, true)
                if maxW ~= nil then
                    hasAnyComputed = true
                    if maxW > highest then
                        highest = maxW
                    end
                end
            end
        end
    end
    return highest, hasAnyComputed
end

-- ============================================================================
-- Auction House Open / Close Lifecycle
-- ============================================================================
function Scanner:OnAuctionHouseShow()
    self:InitWheelBuyButton()
    self.pendingAutoMatScanAt = 0

    if Core:IsNeutralAH() then
        self:SetStatus(Tr("HV Neutre — Prix faction verrouillés (prêt à sniper)", "Neutral AH — Faction prices locked (ready to snipe)"), "", 0)
        Core:Print(Tr(
            "|cffF59E0BHV Neutre détecté :|r MAJ auto des composants ignorée pour protéger tes prix de faction. Le Sniper utilise tes prix de faction (-5% HV).",
            "|cffF59E0BNeutral AH detected:|r Auto-scan skipped to protect your faction material prices. AH Sniper will evaluate Neutral gear against your cached faction prices (-5% AH)."
        ))
        self:NotifyStateChanged()
        return
    end

    local autoEnabled = Core.db and Core.db.settings and Core.db.settings.autoScanMatsOnAH
    local lastScan = (Core.db and Core.db.lastMaterialsScan) or 0
    local cooldown = Core.useModernAH and AUTO_SCAN_COOLDOWN_MODERN or AUTO_SCAN_COOLDOWN_LEGACY
    local shouldAutoScan = autoEnabled and self.mode == "IDLE" and (lastScan == 0 or (time() - lastScan) >= cooldown)

    if shouldAutoScan then
        self.pendingAutoMatScanAt = GetTime() + AUTO_SCAN_DELAY
        self:SetStatus(Tr("HV ouvert — MAJ auto des composants...", "AH open — Auto-scanning materials..."), "", 0)
    else
        self:SetStatus(Tr("Prêt — Connecté à l'Hôtel des Ventes", "Ready — Connected to Auction House"), "", 0)
        if Core.useModernAH then
            self.pendingSalvagerQueryAt = GetTime() + 0.65
        end
    end
    self:NotifyStateChanged()
end

function Scanner:OnAuctionHouseClosed()
    self.pendingAutoMatScanAt = 0
    self.pendingSalvagerQueryAt = 0
    if self.salvagerAH then
        self.salvagerAH.state = "IDLE"
        self.salvagerAH.auctionID = nil
        self.salvagerAH.pendingTotalPrice = nil
        self.salvagerAH.confirmExpiresAt = 0
    end
    self.pendingQuery = nil
    self.awaitingResponse = false
    self.pendingReparse = false
    self.focusDeal = nil
    self.modernAction = nil
    self.lastModernQuery = nil
    self.modernCandidateQueue = {}
    self.waitingNextCycleUntil = 0
    self.pendingListIndices = {}
    self.pendingAuctionIDs = {}
    self.buyPriorityUntil = 0
    self.mode = "IDLE"
    self:ClearWheelBindings()
    for _, deal in ipairs(self.deals) do
        deal.isLiveOnPage = false
    end
    self:SetStatus(Tr("Hôtel des Ventes fermé", "Auction House closed"), "", 0)
    if NS.UI then
        NS.UI:RefreshFeed()
    end
    self:NotifyStateChanged()
end

function Scanner:StopAll(reason)
    self.pendingAutoMatScanAt = 0
    self.pendingQuery = nil
    self.awaitingResponse = false
    self.pendingReparse = false
    self.focusDeal = nil
    self.modernAction = nil
    self.lastModernQuery = nil
    self.modernCandidateQueue = {}
    self.waitingNextCycleUntil = 0
    self.mode = "IDLE"
    self:UpdateWheelBindings()
    self:SetStatus(reason or (Core:IsAHOpen() and Tr("Arrêté — Prêt", "Stopped — Ready") or Tr("Hôtel des Ventes fermé", "Auction House closed")), "", 0)
    self:NotifyStateChanged()
end

--- Handles the end of a full pass across all active brackets (both Modern & Legacy AH).
function Scanner:OnSniperCycleCompleted()
    local dealsCount = #self.deals
    local armors = self.cycleArmorsScanned or 0

    self.lastScanSummary = {
        cycle = self.cycleCount,
        armors = armors,
        dealsFound = dealsCount,
        finishedAt = time(),
    }

    local dealsLabel = (dealsCount == 0)
        and Tr("0 trouvaille", "0 deals")
        or TrF("%d bonne%s affaire%s", "%d deal%s", dealsCount, dealsCount > 1 and "s" or "", dealsCount > 1 and "s" or "")

    -- If Loop mode is disabled: stop cleanly and display clear end-of-scan summary
    if not (Core.db and Core.db.settings and Core.db.settings.loopScan) then
        self.pendingQuery = nil
        self.awaitingResponse = false
        self.modernAction = nil
        self.waitingNextCycleUntil = 0
        self.mode = "IDLE"
        self:ClearWheelBindings()
        self:SetStatus(
            TrF("Scan terminé : %d armures analysées — %s", "Scan done: %d armor scanned — %s", armors, dealsLabel),
            Tr("Fini", "Done"),
            1
        )
        self:NotifyStateChanged()
        return
    end

    -- Loop mode enabled: show clear pass summary + visible countdown before next pass
    self.pendingQuery = nil
    self.modernAction = nil
    self.waitingNextCycleUntil = GetTime() + CYCLE_RESTART_DELAY
    self:SetStatus(
        TrF("Passage #%d fini : %d armures, %s — Relance dans %ds", "Pass #%d done: %d armor, %s — Restart in %ds", self.cycleCount, armors, dealsLabel, math.ceil(CYCLE_RESTART_DELAY)),
        TrF("Passage #%d", "Pass #%d", self.cycleCount),
        1
    )
    if NS.UI then
        NS.UI:RefreshFeed()
    end
end

-- ============================================================================
-- MODERN C_AUCTIONHOUSE BACKEND (WoW Forever / 12.x Engine)
-- ============================================================================
local function IsModernThrottleReady()
    if C_AuctionHouse and type(C_AuctionHouse.IsThrottledMessageSystemReady) == "function" then
        return C_AuctionHouse.IsThrottledMessageSystemReady()
    end
    return true
end

local function MakePriceSort(useBuyout)
    local order = 0
    if Enum and Enum.AuctionHouseSortOrder then
        if useBuyout and Enum.AuctionHouseSortOrder.Buyout then
            order = Enum.AuctionHouseSortOrder.Buyout
        elseif Enum.AuctionHouseSortOrder.Price then
            order = Enum.AuctionHouseSortOrder.Price
        end
    end
    return {
        { sortOrder = order, reverseSort = false },
    }
end

function Scanner:DispatchModernQuery(query)
    if not Core:IsAHOpen() or not C_AuctionHouse then
        return false
    end
    if query and (query.kind == "SNIPER_DETAIL" or query.kind == "SNIPER_MORE" or query.kind == "SNIPER_BROWSE") then
        local yieldUntil = math.max(self.buyPriorityUntil or 0, (self.lastBidSentAt or 0) + BUY_PRIORITY_YIELD)
        if GetTime() < yieldUntil then
            self.nextQueryTime = math.max(self.nextQueryTime or 0, yieldUntil)
            return false
        end
    end
    if not IsModernThrottleReady() then
        return false
    end

    self.currentQuerySeq = self.currentQuerySeq + 1
    self.awaitingResponse = true
    self.querySentAt = GetTime()
    self.modernAction = query.kind
    self.lastModernQuery = query

    if query.kind == "MATS_BROWSE" then
        Core:Debug(string.format("C_AuctionHouse.SearchForItemKeys (%d compos)...", #query.itemKeys))
        C_AuctionHouse.SearchForItemKeys(query.itemKeys, MakePriceSort(false))
    elseif query.kind == "MATS_MORE" or query.kind == "SNIPER_MORE" then
        Core:Debug("C_AuctionHouse.RequestMoreBrowseResults()...")
        C_AuctionHouse.RequestMoreBrowseResults()
    elseif query.kind == "MATS_SINGLE" then
        local itemKey = C_AuctionHouse.MakeItemKey(query.itemID)
        Core:Debug(string.format("C_AuctionHouse.SendSearchQuery compo [%d]...", query.itemID))
        C_AuctionHouse.SendSearchQuery(itemKey, MakePriceSort(false), false)
    elseif query.kind == "SNIPER_BROWSE" then
        local filters = {}
        if Enum and Enum.AuctionHouseFilter and Enum.AuctionHouseFilter.UncommonQuality then
            filters[1] = Enum.AuctionHouseFilter.UncommonQuality
        end
        local armorClass = Data.ARMOR_CLASS_ID
        local clothSub   = (Enum and Enum.ItemArmorSubclass and Enum.ItemArmorSubclass.Cloth)   or 1
        local leatherSub = (Enum and Enum.ItemArmorSubclass and Enum.ItemArmorSubclass.Leather) or 2
        local mailSub    = (Enum and Enum.ItemArmorSubclass and Enum.ItemArmorSubclass.Mail)    or 3
        local plateSub   = (Enum and Enum.ItemArmorSubclass and Enum.ItemArmorSubclass.Plate)   or 4
        local filterMode = Core:GetSnipeFilterMode()
        local includeWeapons = (filterMode ~= "ARMOR")
        local phase = query.phase or ((filterMode == "WEAPONS") and "WEAPON" or "ARMOR")
        local classFilters
        local phaseLabel
        if phase == "WEAPON" then
            -- Dedicated Weapon browse pass so higher-priced profitable weapons (75% Essence EV)
            -- are never buried past MAX_BROWSE_RESULTS behind cheaper green armors.
            classFilters = {
                { classID = Data.WEAPON_CLASS_ID },
            }
            phaseLabel = "Armes"
        elseif includeWeapons then
            -- All armor subclasses (Cloth/Leather/Mail/Plate + Rings/Necks/Trinkets/Off-hands/Shields)
            classFilters = {
                { classID = armorClass },
            }
            phaseLabel = "Armures & Bijoux"
        else
            classFilters = {
                { classID = armorClass, subClassID = clothSub },
                { classID = armorClass, subClassID = leatherSub },
                { classID = armorClass, subClassID = mailSub },
                { classID = armorClass, subClassID = plateSub },
            }
            phaseLabel = "Armures"
        end
        local browseQuery = {
            searchString = "",
            minLevel = query.minLevel,
            maxLevel = query.maxLevel,
            filters = filters,
            itemClassFilters = classFilters,
            sorts = MakePriceSort(false),
        }
        Core:Debug(string.format(
            "C_AuctionHouse.SendBrowseQuery %s niv.%d-%d...",
            phaseLabel,
            query.minLevel or 0,
            query.maxLevel or 0
        ))
        C_AuctionHouse.SendBrowseQuery(browseQuery)
    elseif query.kind == "SNIPER_DETAIL" then
        Core:Debug(string.format("C_AuctionHouse.SendSearchQuery detail itemID=%d...", query.itemKey.itemID or 0))
        C_AuctionHouse.SendSearchQuery(query.itemKey, MakePriceSort(true), false)
    else
        self.awaitingResponse = false
        return false
    end

    return true
end

function Scanner:TryDispatchPendingModernQuery()
    if not Core.useModernAH or not Core:IsAHOpen() then
        return false
    end
    if not self.pendingQuery or self.awaitingResponse or GetTime() < (self.nextQueryTime or 0) then
        return false
    end
    local q = self.pendingQuery
    self.pendingQuery = nil
    if not self:DispatchModernQuery(q) then
        -- Restore only if nothing else replaced pendingQuery in the meantime
        if not self.pendingQuery then
            self.pendingQuery = q
        end
        return false
    end
    return true
end

function Scanner:ScheduleImmediateModernDispatch()
    if self.immediateDispatchScheduled then
        return
    end
    if C_Timer and C_Timer.After then
        self.immediateDispatchScheduled = true
        C_Timer.After(0, function()
            self.immediateDispatchScheduled = false
            self:TryDispatchPendingModernQuery()
        end)
    end
end

-- --- Modern Material Scan ---
function Scanner:StartModernMaterialScan()
    self.mode = "MATERIALS"
    self.modernMatFound = {}
    self.modernMatTotalQty = {}
    self.modernBrowseCursor = 0
    self.matIndex = 1

    if type(C_AuctionHouse.SearchForItemKeys) == "function" and type(C_AuctionHouse.MakeItemKey) == "function" then
        local itemKeys = {}
        local seenIDs = {}
        for _, mat in ipairs(Data.MATERIALS) do
            itemKeys[#itemKeys + 1] = C_AuctionHouse.MakeItemKey(mat.itemID)
            seenIDs[mat.itemID] = true
        end
        -- Also include Arcane Salvager so its live AH price appears on the 1-click buy button
        if Core.SALVAGER_ITEM_ID and not seenIDs[Core.SALVAGER_ITEM_ID] then
            itemKeys[#itemKeys + 1] = C_AuctionHouse.MakeItemKey(Core.SALVAGER_ITEM_ID)
            seenIDs[Core.SALVAGER_ITEM_ID] = true
        end
        -- Also include any active player-owned auction items so undercut status is fresh for ALL listings
        if NS.Selling and type(NS.Selling.ownedListings) == "table" then
            for _, listing in ipairs(NS.Selling.ownedListings) do
                if listing and not listing.isSold and listing.itemID and not seenIDs[listing.itemID] and #itemKeys < 60 then
                    itemKeys[#itemKeys + 1] = C_AuctionHouse.MakeItemKey(listing.itemID)
                    seenIDs[listing.itemID] = true
                end
            end
        end
        -- Also include extra itemIDs registered by companion plugins (e.g. SalvageSniper_Gather)
        self.modernExtraItemIDs = {}
        if _G.SalvageSniperAPI and _G.SalvageSniperAPI.GetExtraScanItemIDs then
            local extras = _G.SalvageSniperAPI:GetExtraScanItemIDs()
            for _, extraID in ipairs(extras) do
                if extraID and not seenIDs[extraID] then
                    itemKeys[#itemKeys + 1] = C_AuctionHouse.MakeItemKey(extraID)
                    seenIDs[extraID] = true
                    self.modernExtraItemIDs[#self.modernExtraItemIDs + 1] = extraID
                end
            end
        end

        -- Chunk into safe batches of at most 35 keys so each SearchForItemKeys fits cleanly in 1 browse page (<50)
        local MAX_KEYS_PER_BATCH = 35
        self.modernMatBatches = {}
        local batch = {}
        for _, ik in ipairs(itemKeys) do
            batch[#batch + 1] = ik
            if #batch >= MAX_KEYS_PER_BATCH then
                self.modernMatBatches[#self.modernMatBatches + 1] = batch
                batch = {}
            end
        end
        if #batch > 0 then
            self.modernMatBatches[#self.modernMatBatches + 1] = batch
        end
        self.modernMatBatchIdx = 1

        self:SetStatus(TrF("MAJ Compos (%d items via C_AuctionHouse)...", "Scanning Mats (%d items via C_AuctionHouse)...", #itemKeys))
        self.pendingQuery = {
            kind = "MATS_BROWSE",
            itemKeys = self.modernMatBatches[1] or itemKeys,
        }
        self.nextQueryTime = GetTime()
    else
        -- Sequential fallback via SendSearchQuery
        self:QueueNextModernSingleMaterial()
    end

    self:NotifyStateChanged()
end

function Scanner:QueueNextModernSingleMaterial()
    if self.mode ~= "MATERIALS" then
        return
    end
    if self.matIndex > #Data.MATERIALS then
        self:FinalizeModernMaterialScan()
        return
    end
    local mat = Data.MATERIALS[self.matIndex]
    self:SetStatus(TrF("MAJ Compos (%d/%d) : %s...", "Scanning Mats (%d/%d): %s...", self.matIndex, #Data.MATERIALS, Data:GetMaterialDisplayName(mat.key)))
    self.pendingQuery = {
        kind = "MATS_SINGLE",
        itemID = mat.itemID,
    }
    self.nextQueryTime = GetTime() + PAGE_STEP_DELAY
end

function Scanner:FinalizeModernMaterialScan()
    local now = time()
    local foundCount = 0

    for _, mat in ipairs(Data.MATERIALS) do
        local price = self.modernMatFound[mat.itemID]
        if price and price > 0 then
            foundCount = foundCount + 1
            Core:RecordMaterialPrice(mat.key, price, now)
            Core:Debug(string.format("Compo [%d] %s = %s", mat.itemID, Data:GetMaterialDisplayName(mat.key), Data:FormatMoneyPlain(price)))
        else
            local existing = Core.db.prices[mat.key]
            if existing and existing.price and existing.price > 0 then
                existing.available = false
                Core:Debug(string.format("Compo [%d] %s : absent HV (ancien prix conservé)", mat.itemID, Data:GetMaterialDisplayName(mat.key)))
            else
                Core.db.prices[mat.key] = {
                    price = nil,
                    updatedAt = now,
                    available = false,
                }
                Core:Debug(string.format("Compo [%d] %s : introuvable à l'HV", mat.itemID, Data:GetMaterialDisplayName(mat.key)))
            end
        end
    end

    if type(Core.db.marketPrices) ~= "table" then
        Core.db.marketPrices = {}
    end
    for scannedID, scannedPrice in pairs(self.modernMatFound) do
        if scannedPrice and scannedPrice > 0 then
            local prev = Core.db.marketPrices[scannedID]
            Core.db.marketPrices[scannedID] = {
                price = math.floor(scannedPrice + 0.5),
                totalQty = (self.modernMatTotalQty and self.modernMatTotalQty[scannedID]) or 0,
                updatedAt = now,
                -- Preserve previous tiers briefly for smooth UI while Selling refreshes undercut depth
                tiers = prev and prev.tiers or nil,
                tiersUpdatedAt = 0,
            }
        end
    end

    Core.db.lastMaterialsScan = now
    -- Update Arcane Salvager live AH snapshot from the browse batch
    if Core.SALVAGER_ITEM_ID and self.salvagerAH then
        local salvPrice = self.modernMatFound[Core.SALVAGER_ITEM_ID]
        local salvQty = (self.modernMatTotalQty and self.modernMatTotalQty[Core.SALVAGER_ITEM_ID]) or 0
        if salvPrice and salvPrice > 0 then
            self.salvagerAH.price = math.floor(salvPrice + 0.5)
            self.salvagerAH.totalQty = salvQty
            self.salvagerAH.available = true
            self.salvagerAH.fetchedAt = GetTime()
        else
            self.salvagerAH.available = false
            self.salvagerAH.totalQty = 0
        end
        -- Schedule a quick detail query while idle so non-commodity auctionID is ready for 1-click PlaceBid
        self.pendingSalvagerQueryAt = GetTime() + 0.50
    end

    self.mode = "IDLE"
    self.modernAction = nil
    self.pendingQuery = nil
    self.awaitingResponse = false

    local totalMats = #Data.MATERIALS
    local extraTotal = (type(self.modernExtraItemIDs) == "table") and #self.modernExtraItemIDs or 0
    local extraFound = 0
    if extraTotal > 0 then
        for _, eid in ipairs(self.modernExtraItemIDs) do
            if self.modernMatFound[eid] and self.modernMatFound[eid] > 0 then
                extraFound = extraFound + 1
            end
        end
    end
    local extraSuffix = (extraTotal > 0)
        and TrF(" + %d/%d récolte", " + %d/%d gather", extraFound, extraTotal)
        or ""
    self:SetStatus(TrF("MAJ Compos terminée (%d/%d trouvés%s) — Prêt", "Mat scan complete (%d/%d found%s) — Ready", foundCount, totalMats, extraSuffix), "OK", 1)
    Core:Print(TrF("Prix des composants mis à jour (%d/%d disponibles à l'HV%s).", "Material prices updated (%d/%d available on AH%s).", foundCount, totalMats, extraSuffix))

    if NS.UI and NS.UI.UpdateBuySalvagerButton then
        NS.UI:UpdateBuySalvagerButton()
    end

    if Core.db.settings.debugMode then
        Core:PrintDebugReport()
    end
    if NS.UI then
        NS.UI:RefreshConfigPanel()
        NS.UI:RefreshEssenceHintBox()
        NS.UI:UpdateTimestamp()
        NS.UI:UpdateDESessionCard()
        if NS.UI.RefreshDashboard then
            NS.UI:RefreshDashboard()
        end
    end
    if NS.Selling then
        NS.Selling:ScanBags()
        NS.Selling:RefreshOwnedMarketStatus()
    end
    if _G.SalvageSniperAPI and _G.SalvageSniperAPI.FirePricesUpdated then
        _G.SalvageSniperAPI:FirePricesUpdated()
    end
    self:NotifyStateChanged()
end

function Scanner:OnModernCommoditySearchUpdated(itemID)
    if itemID and itemID == Core.SALVAGER_ITEM_ID then
        self:HandleSalvagerCommodityResults(itemID)
    end
    if self.mode ~= "MATERIALS" or self.modernAction ~= "MATS_SINGLE" then
        return
    end
    local mat = Data.MATERIALS[self.matIndex]
    if not mat or (itemID and itemID ~= mat.itemID) then
        return
    end

    self.awaitingResponse = false
    local num = C_AuctionHouse.GetNumCommoditySearchResults(mat.itemID) or 0
    local minUnit = nil
    for i = 1, num do
        local info = C_AuctionHouse.GetCommoditySearchResultInfo(mat.itemID, i)
        if info and info.unitPrice and info.unitPrice > 0 and (info.quantity or 0) > 0 then
            if not minUnit or info.unitPrice < minUnit then
                minUnit = info.unitPrice
            end
        end
    end
    if minUnit then
        self.modernMatFound[mat.itemID] = minUnit
    end

    self.matIndex = self.matIndex + 1
    self:QueueNextModernSingleMaterial()
end

-- --- Modern Sniper Scan ---
function Scanner:QueueModernSniperBracket(delay)
    if self.mode ~= "SNIPER" then
        return
    end

    local enabled = Core:GetEnabledBrackets()
    if #enabled == 0 then
        self:StopAll(Tr("Aucune tranche active — Sniper arrêté", "No active brackets — Sniper stopped"))
        return
    end
    self.activeBrackets = enabled
    if self.bracketIdx > #self.activeBrackets then
        self.bracketIdx = 1
    end

    local bracket = self.activeBrackets[self.bracketIdx]
    local totalBrackets = #self.activeBrackets
    local filterMode = Core:GetSnipeFilterMode()
    local initialPhase = (filterMode == "WEAPONS") and "WEAPON" or "ARMOR"
    self.modernBrowsePhase = initialPhase
    self.modernBrowseCursor = 0
    self.modernCandidateQueue = {}
    self.modernCandidateIdx = 0
    self.modernBracketDeals = {}
    self.modernPageHasNewDeal = false
    self.modernBracketAlertPlayed = false
    self.waitingNextCycleUntil = 0

    local baseProg = (self.bracketIdx - 1) / math.max(1, totalBrackets)
    local stepProg = baseProg + (0.15 / math.max(1, totalBrackets))
    self:SetStatus(
        TrF("Passage #%d — Requête HV niv.%d-%d...", "Pass #%d — Querying AH lvl %d-%d...", self.cycleCount, bracket.minReqLevel, bracket.maxReqLevel),
        TrF("Tranche %d/%d", "Bracket %d/%d", self.bracketIdx, totalBrackets),
        stepProg
    )

    self.pendingQuery = {
        kind = "SNIPER_BROWSE",
        phase = initialPhase,
        minLevel = bracket.minReqLevel,
        maxLevel = bracket.maxReqLevel,
    }
    self.nextQueryTime = GetTime() + (delay or PAGE_STEP_DELAY)
end

function Scanner:AdvanceModernSniperBracket()
    if self.mode ~= "SNIPER" then
        return
    end
    self.bracketIdx = self.bracketIdx + 1
    if self.bracketIdx > #self.activeBrackets then
        self.bracketIdx = 1
        self:OnSniperCycleCompleted()
    else
        self:QueueModernSniperBracket(PAGE_STEP_DELAY)
    end
end

local function EvaluateModernCandidateFromCache(ik, minPrice, isWeapon)
    if not ik or not ik.itemID then
        return false, nil
    end
    if Data:IsNonDisenchantable(ik.itemID) then
        return false, nil
    end
    local _, _, itemRarity, itemLevel = Data.GetItemInfo(ik.itemID)
    if itemRarity == nil and C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo then
        local keyInfo = C_AuctionHouse.GetItemKeyInfo(ik)
        if keyInfo and keyInfo.quality ~= nil then
            itemRarity = keyInfo.quality
        end
    end
    if itemRarity ~= nil and itemRarity ~= Data.QUALITY_UNCOMMON then
        return false, nil
    end

    local effItemLevel = (itemLevel and itemLevel > 0) and itemLevel
        or ((ik.itemLevel and ik.itemLevel > 0) and ik.itemLevel or nil)
    if effItemLevel then
        local itemBracket = Data:GetBracketForItemLevel(effItemLevel)
        if not itemBracket then
            return false, nil
        end
        local cfg = Core:GetBracketConfig(itemBracket.id)
        if not (cfg and cfg.enabled) then
            return false, nil
        end
        local ev, maxBuyout = Core:GetBracketMetrics(itemBracket.id, isWeapon)
        if ev and maxBuyout and maxBuyout > 0 and minPrice <= maxBuyout then
            return true, (ev - minPrice)
        end
        return false, nil
    end

    -- Still uncached: keep for inspection and warm item cache
    Data.RequestLoadItemDataByID(ik.itemID)
    return true, nil
end

function Scanner:QueueNextModernCandidateDetail()
    if self.mode ~= "SNIPER" then
        return
    end

    local bracket = self.activeBrackets[self.bracketIdx]
    if not bracket then
        return
    end

    -- Skip any previously-uncached candidate that has since resolved in client cache
    -- and no longer qualifies for an enabled bracket/price.
    local cand = nil
    while true do
        self.modernCandidateIdx = self.modernCandidateIdx + 1
        if self.modernCandidateIdx > #self.modernCandidateQueue then
            -- Finished inspecting all profitable candidates for this bracket
            self:FinalizeModernBracketDeals(bracket)
            return
        end
        local nextCand = self.modernCandidateQueue[self.modernCandidateIdx]
        if nextCand and not nextCand.isKnownBracket then
            local keep, estProfit = EvaluateModernCandidateFromCache(nextCand.itemKey, nextCand.minPrice or 0, nextCand.isWeapon)
            if not keep then
                nextCand = nil
            elseif estProfit ~= nil then
                nextCand.isKnownBracket = true
                nextCand.estProfit = estProfit
            end
        end
        if nextCand then
            cand = nextCand
            break
        end
    end

    local totalBrackets = math.max(1, #self.activeBrackets)
    local baseProg = (self.bracketIdx - 1) / totalBrackets
    local detailRatio = self.modernCandidateIdx / math.max(1, #self.modernCandidateQueue)
    local prog = baseProg + ((0.65 + (0.30 * detailRatio)) / totalBrackets)
    self:SetStatus(
        TrF(
            "Passage #%d — Vérif. piste %d/%d (niv.%d-%d)...",
            "Pass #%d — Checking match %d/%d (lvl %d-%d)...",
            self.cycleCount,
            self.modernCandidateIdx,
            #self.modernCandidateQueue,
            bracket.minReqLevel,
            bracket.maxReqLevel
        ),
        TrF("%d armures", "%d armor", self.cycleArmorsScanned),
        prog
    )

    self.pendingQuery = {
        kind = "SNIPER_DETAIL",
        itemKey = cand.itemKey,
    }
    local now = GetTime()
    if #self.deals > 0 then
        -- Gentle pacing while unbought deals are already visible so Blizzard's AH throttle
        -- bucket stays open for instant PlaceBid clicks/scrolls.
        self.nextQueryTime = math.max(now + DETAIL_DELAY_WITH_DEALS, self.buyPriorityUntil or 0)
    else
        self.nextQueryTime = self.buyPriorityUntil or 0
        self:ScheduleImmediateModernDispatch()
    end
end

function Scanner:FinalizeModernBracketDeals(bracket)
    -- Merge deals: keep deals from other brackets, replace deals from THIS bracket
    -- (excluding any streamed deals the user already bought during the scan).
    local newKeys = {}
    local freshDeals = {}
    for _, d in ipairs(self.modernBracketDeals) do
        if d and not d.pending and not self.pendingAuctionIDs[d.auctionID] and not newKeys[d.key] then
            newKeys[d.key] = true
            freshDeals[#freshDeals + 1] = d
        end
    end

    local merged = {}
    for _, existing in ipairs(self.deals) do
        if existing.queryBracketId ~= bracket.id and not newKeys[existing.key]
            and not existing.pending and not self.pendingAuctionIDs[existing.auctionID] then
            merged[#merged + 1] = existing
        end
    end
    for _, d in ipairs(freshDeals) do
        merged[#merged + 1] = d
    end

    self.deals = merged
    self:SortDeals()

    if NS.UI then
        NS.UI:RefreshFeed()
    end

    if self.modernPageHasNewDeal then
        if not self.modernBracketAlertPlayed then
            self.modernBracketAlertPlayed = true
            Core:PlayDealAlert()
        end
        if Core.db.settings.pauseOnDeal then
            self.mode = "PAUSED"
            self.pendingQuery = nil
            self.modernAction = nil
            self.lastModernQuery = nil
            self.waitingNextCycleUntil = 0
            self.lastScanSummary = {
                cycle = self.cycleCount,
                armors = self.cycleArmorsScanned,
                dealsFound = #self.deals,
                finishedAt = time(),
            }
            self:SetStatus(
                TrF(
                    "Trouvaille ! %d affaire%s (niv.%d-%d) — En pause",
                    "Deal found! %d deal%s (lvl %d-%d) — Paused",
                    #self.deals,
                    #self.deals > 1 and "s" or "",
                    bracket.minReqLevel,
                    bracket.maxReqLevel
                ),
                TrF("%d armures", "%d armor", self.cycleArmorsScanned),
                1
            )
            self:NotifyStateChanged()
            return
        end
    end

    self:AdvanceModernSniperBracket()
end

function Scanner:OnModernBrowseResultsUpdated(isAdded, addedResults)
    if not Core:IsAHOpen() or not self.awaitingResponse then
        return
    end

    -- 1. Material Scan Browse Results
    if self.mode == "MATERIALS" and (self.modernAction == "MATS_BROWSE" or self.modernAction == "MATS_MORE") then
        self.awaitingResponse = false
        local results = isAdded and addedResults or C_AuctionHouse.GetBrowseResults()
        if type(results) == "table" then
            for _, res in ipairs(results) do
                local ik = res.itemKey
                if ik and ik.itemID and res.minPrice and res.minPrice > 0 and (res.totalQuantity or 0) > 0 then
                    local prev = self.modernMatFound[ik.itemID]
                    if not prev or res.minPrice < prev then
                        self.modernMatFound[ik.itemID] = res.minPrice
                    end
                    self.modernMatTotalQty = self.modernMatTotalQty or {}
                    self.modernMatTotalQty[ik.itemID] = (self.modernMatTotalQty[ik.itemID] or 0) + (res.totalQuantity or 0)
                end
            end
        end

        if C_AuctionHouse.HasFullBrowseResults and not C_AuctionHouse.HasFullBrowseResults() then
            self.pendingQuery = { kind = "MATS_MORE" }
            self.nextQueryTime = 0
            self:ScheduleImmediateModernDispatch()
        elseif self.modernMatBatches and (self.modernMatBatchIdx or 1) < #self.modernMatBatches then
            self.modernMatBatchIdx = (self.modernMatBatchIdx or 1) + 1
            local nextBatch = self.modernMatBatches[self.modernMatBatchIdx]
            self.progress = math.min(0.95, (self.modernMatBatchIdx - 1) / math.max(1, #self.modernMatBatches))
            self.pendingQuery = {
                kind = "MATS_BROWSE",
                itemKeys = nextBatch,
            }
            self.nextQueryTime = GetTime() + 0.15
            self:ScheduleImmediateModernDispatch()
        else
            self.modernMatBatches = nil
            self.modernMatBatchIdx = 0
            self:FinalizeModernMaterialScan()
        end
        return
    end

    -- 2. Sniper Browse Results
    if self.mode == "SNIPER" and (self.modernAction == "SNIPER_BROWSE" or self.modernAction == "SNIPER_MORE") then
        self.awaitingResponse = false
        local bracket = self.activeBrackets[self.bracketIdx]
        if not bracket then
            return
        end

        local allResults = C_AuctionHouse.GetBrowseResults() or {}
        local startIdx = self.modernBrowseCursor + 1
        local totalLoaded = #allResults
        local filterMode = Core:GetSnipeFilterMode()
        local includeWeapons = (filterMode ~= "ARMOR")
        local isWeaponPhase = (self.modernBrowsePhase == "WEAPON")
        local highestMaxBuyout, hasAnyMax = GetHighestEnabledMaxBuyout(isWeaponPhase)
        local validArmorCount = 0
        local seenKeys = {}
        for _, c in ipairs(self.modernCandidateQueue) do
            seenKeys[c.sig] = true
        end

        -- NOTE: Do NOT break early on minPrice > highestMaxBuyout!
        -- On WoW Forever / modern AH, browse results for random-suffix items are often
        -- grouped by name/itemKey rather than strictly monotonic by minPrice.
        for i = startIdx, totalLoaded do
            local res = allResults[i]
            local ik = res and res.itemKey
            local minPrice = res and res.minPrice
            local qty = res and res.totalQuantity or 0

            if ik and ik.itemID and minPrice and minPrice > 0 and qty > 0 then
                local isEligible, isWeapon = Data:IsEligibleSnipeClass(ik.itemID, includeWeapons)
                if filterMode == "WEAPONS" and not isWeapon then
                    isEligible = false
                end
                if isEligible and not Data:IsNonDisenchantable(ik.itemID) then
                    validArmorCount = validArmorCount + 1
                    if (not hasAnyMax) or (highestMaxBuyout > 0 and minPrice <= highestMaxBuyout) then
                        local shouldInspect, estProfit = EvaluateModernCandidateFromCache(ik, minPrice, isWeapon)
                        if shouldInspect then
                            local sig = string.format("%d:%d:%d", ik.itemID, ik.itemLevel or 0, ik.itemSuffix or 0)
                            if not seenKeys[sig] then
                                seenKeys[sig] = true
                                self.modernCandidateQueue[#self.modernCandidateQueue + 1] = {
                                    sig = sig,
                                    itemKey = ik,
                                    minPrice = minPrice,
                                    estProfit = estProfit,
                                    isWeapon = isWeapon,
                                    isKnownBracket = (estProfit ~= nil),
                                }
                            end
                        end
                    end
                end
            end
        end

        self.modernBrowseCursor = totalLoaded
        self.cycleArmorsScanned = (self.cycleArmorsScanned or 0) + validArmorCount

        local hasFull = (not C_AuctionHouse.HasFullBrowseResults) or C_AuctionHouse.HasFullBrowseResults()
        Core:Debug(string.format(
            "Browse niv.%d-%d : %d chargés (%d armures sur ce lot, %d pistes <= max) full=%s",
            bracket.minReqLevel,
            bracket.maxReqLevel,
            totalLoaded,
            validArmorCount,
            #self.modernCandidateQueue,
            tostring(hasFull)
        ))

        local totalBrackets = math.max(1, #self.activeBrackets)
        local baseProg = (self.bracketIdx - 1) / totalBrackets
        local browseFrac = hasFull and 0.65 or math.min(0.58, 0.25 + (totalLoaded / 800) * 0.33)
        self:SetStatus(
            TrF(
                "Passage #%d — %d armures lues (%d piste%s)...",
                "Pass #%d — %d armor read (%d match%s)...",
                self.cycleCount,
                self.cycleArmorsScanned,
                #self.modernCandidateQueue,
                NS.Locale:IsFR() and (#self.modernCandidateQueue > 1 and "s" or "") or (#self.modernCandidateQueue > 1 and "es" or "")
            ),
            TrF("Tranche %d/%d", "Bracket %d/%d", self.bracketIdx, totalBrackets),
            baseProg + (browseFrac / totalBrackets)
        )
        if NS.UI then
            NS.UI:RefreshFeed()
        end

        if (not hasFull) and (totalLoaded < MAX_BROWSE_RESULTS) then
            self.pendingQuery = { kind = "SNIPER_MORE" }
            self.nextQueryTime = 0
            self:ScheduleImmediateModernDispatch()
            return
        end

        -- When "BOTH" (Armor + Weapons) is active, run a dedicated Weapon-only browse pass right after Armor
        -- so profitable weapons (higher EV) are never truncated behind 1,500 lower-priced armors.
        if filterMode == "BOTH" and self.modernBrowsePhase ~= "WEAPON" then
            self.modernBrowsePhase = "WEAPON"
            self.modernBrowseCursor = 0
            self.pendingQuery = {
                kind = "SNIPER_BROWSE",
                phase = "WEAPON",
                minLevel = bracket.minReqLevel,
                maxLevel = bracket.maxReqLevel,
            }
            self.nextQueryTime = 0
            self:ScheduleImmediateModernDispatch()
            return
        end

        if #self.modernCandidateQueue > 0 then
            -- Re-evaluate uncached candidates now that browse pages gave the client time to cache them,
            -- dropping wrong-bracket / wrong-quality items before issuing any SendSearchQuery.
            local filtered = {}
            for _, c in ipairs(self.modernCandidateQueue) do
                if c.isKnownBracket then
                    filtered[#filtered + 1] = c
                else
                    local keep, estProfit = EvaluateModernCandidateFromCache(c.itemKey, c.minPrice or 0, c.isWeapon)
                    if keep then
                        c.estProfit = estProfit
                        c.isKnownBracket = (estProfit ~= nil)
                        filtered[#filtered + 1] = c
                    end
                end
            end
            self.modernCandidateQueue = filtered
        end

        if #self.modernCandidateQueue > 0 then
            -- Inspect confirmed highest-profit & cheapest candidates FIRST so best deals appear immediately.
            table.sort(self.modernCandidateQueue, function(a, b)
                if a.isKnownBracket ~= b.isKnownBracket then
                    return a.isKnownBracket
                end
                if a.isKnownBracket then
                    local pa = a.estProfit or 0
                    local pb = b.estProfit or 0
                    if pa ~= pb then
                        return pa > pb
                    end
                end
                return (a.minPrice or 0) < (b.minPrice or 0)
            end)
            self.modernCandidateIdx = 0
            self:QueueNextModernCandidateDetail()
        else
            self:FinalizeModernBracketDeals(bracket)
        end
    end
end

function Scanner:OnModernItemSearchUpdated(eventItemKey)
    if eventItemKey and eventItemKey.itemID == Core.SALVAGER_ITEM_ID then
        self:HandleSalvagerItemResults(eventItemKey)
    end
    if self.mode ~= "SNIPER" or self.modernAction ~= "SNIPER_DETAIL" or not self.awaitingResponse then
        return
    end

    local cand = self.modernCandidateQueue[self.modernCandidateIdx]
    local bracket = self.activeBrackets[self.bracketIdx]
    if not cand or not bracket then
        self.awaitingResponse = false
        return
    end

    -- Ignore unrelated item search events if another addon queried a different item
    if eventItemKey and eventItemKey.itemID and cand.itemKey.itemID and eventItemKey.itemID ~= cand.itemKey.itemID then
        return
    end

    self.awaitingResponse = false
    local itemKey = cand.itemKey
    local num = C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0
    local streamedAny = false

    local filterMode = Core:GetSnipeFilterMode()
    local includeWeapons = (filterMode ~= "ARMOR")

    for i = 1, num do
        local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
        if info and info.auctionID and not self.pendingAuctionIDs[info.auctionID]
            and not info.containsOwnerItem
            and info.buyoutAmount and info.buyoutAmount > 0 then

            local lookupTarget = info.itemLink or itemKey.itemID
            local isValidItem, itemLevel, itemBracket, isWeapon = Data:ValidateSnipeItem(lookupTarget, Data.QUALITY_UNCOMMON, includeWeapons)

            -- Fallback if ValidateSnipeItem couldn't resolve uncached itemLevel yet
            if isValidItem == nil and itemKey.itemLevel and itemKey.itemLevel > 0 then
                local isEligible, fallbackWeapon = Data:IsEligibleSnipeClass(itemKey.itemID, includeWeapons)
                if isEligible and not Data:IsNonDisenchantable(lookupTarget) then
                    itemLevel = itemKey.itemLevel
                    itemBracket = Data:GetBracketForItemLevel(itemLevel)
                    isValidItem = (itemBracket ~= nil)
                    isWeapon = fallbackWeapon
                end
            end

            if isValidItem and itemBracket and (filterMode ~= "WEAPONS" or isWeapon) then
                local cfg = Core:GetBracketConfig(itemBracket.id)
                if cfg and cfg.enabled then
                    local ev, maxBuyout = Core:GetBracketMetrics(itemBracket.id, isWeapon)
                    if ev and maxBuyout and maxBuyout > 0 and info.buyoutAmount <= maxBuyout then
                        local profitCopper, discountPct, roiPct = Data:CalculateProfit(ev, info.buyoutAmount)
                        local dealKey = "ah:" .. tostring(info.auctionID)
                        local itemName, _, _, _, _, _, _, _, _, itemTexture = Data.GetItemInfo(lookupTarget)
                        if not itemTexture then
                            itemTexture = select(5, Data.GetItemInfoInstant(itemKey.itemID))
                        end
                        local ownerName = (type(info.owners) == "table" and info.owners[1]) or ""

                        local deal = {
                            key = dealKey,
                            isModernAH = true,
                            isWeapon = isWeapon and true or false,
                            auctionID = info.auctionID,
                            itemID = itemKey.itemID,
                            itemName = itemName or ("Item #" .. tostring(itemKey.itemID)),
                            itemLink = info.itemLink,
                            texture = itemTexture,
                            itemLevel = itemLevel,
                            bracketId = itemBracket.id,
                            bracketLabel = itemBracket.label,
                            queryBracketId = bracket.id,
                            count = info.quantity or 1,
                            minBid = info.bidAmount or info.minBid or 0,
                            buyoutPrice = info.buyoutAmount,
                            ev = ev,
                            maxBuyout = maxBuyout,
                            estimatedProfit = profitCopper,
                            discountPct = discountPct,
                            roiPct = roiPct,
                            owner = ownerName,
                            isLiveOnPage = true,
                            foundAt = time(),
                        }

                        self.modernBracketDeals[#self.modernBracketDeals + 1] = deal

                        -- Stream deal live into self.deals immediately so the user doesn't wait
                        -- for hundreds of detail queries (especially at 0% margin) before seeing/buying deals.
                        local replaced = false
                        for idx, existing in ipairs(self.deals) do
                            if existing.key == dealKey then
                                self.deals[idx] = deal
                                replaced = true
                                break
                            end
                        end
                        if not replaced then
                            self.deals[#self.deals + 1] = deal
                        end
                        streamedAny = true

                        if not self.alertedKeys[dealKey] then
                            self.alertedKeys[dealKey] = true
                            self.modernPageHasNewDeal = true
                            Core:Debug(string.format(
                                "SNIPE! %s (ilvl %d [%s]) — Achat: %s | EV: %s | Profit: +%s (+%.0f%%) [aucID=%d]",
                                deal.itemLink or deal.itemName,
                                deal.itemLevel,
                                deal.bracketLabel,
                                Data:FormatMoneyPlain(deal.buyoutPrice),
                                Data:FormatMoneyPlain(deal.ev),
                                Data:FormatMoneyPlain(deal.estimatedProfit),
                                deal.discountPct,
                                deal.auctionID
                            ))
                        end
                    end
                end
            end
        end
    end

    if streamedAny then
        self:SortDeals()
        if NS.UI then
            NS.UI:RefreshFeed()
        end
        if self.modernPageHasNewDeal and not self.modernBracketAlertPlayed then
            self.modernBracketAlertPlayed = true
            Core:PlayDealAlert()
        end
    end

    self:QueueNextModernCandidateDetail()
end

function Scanner:OnModernThrottleReady()
    self:TryDispatchPendingModernQuery()
end

-- ============================================================================
-- LEGACY CLASSIC ERA BACKEND (QueryAuctionItems / GetAuctionItemInfo)
-- ============================================================================
local function UsesModernClassicQueryAPI()
    if type(AuctionCategories) == "table" then
        return true
    end
    if type(GetAuctionItemClasses) == "function" then
        return false
    end
    return true
end

local function GetArmorFilterData()
    local armorClassID = Data.ARMOR_CLASS_ID
    if type(AuctionCategories) == "table" then
        for _, cat in ipairs(AuctionCategories) do
            if type(cat) == "table" and type(cat.filters) == "table" then
                for _, f in ipairs(cat.filters) do
                    if f.classID == armorClassID and f.subClassID == nil and f.inventoryType == nil then
                        return cat.filters
                    end
                end
            end
        end
    end
    return {
        { classID = armorClassID },
    }
end

local function ExtractAuctionItemID(itemIdReturn, itemLink)
    if type(itemIdReturn) == "number" and itemIdReturn > 0 then
        return itemIdReturn
    end
    if type(itemLink) == "string" then
        local parsed = itemLink:match("item:(%d+)")
        if parsed then
            return tonumber(parsed)
        end
    end
    return nil
end

local function ApplyLegacyAuctionSort(sortColumn)
    if type(SortAuctionClearSort) == "function" and type(SortAuctionSetSort) == "function" then
        pcall(SortAuctionClearSort, "list")
        pcall(SortAuctionSetSort, "list", sortColumn, false)
    end
end

local function ClampQueryText(str)
    if not str or #str <= 63 then
        return str or "", false
    end
    local cut = 63
    while cut > 1 do
        local b = string.byte(str, cut + 1)
        if b and b >= 128 and b < 192 then
            cut = cut - 1
        else
            break
        end
    end
    return string.sub(str, 1, cut), true
end

function Scanner:DispatchLegacyQuery(query)
    if not Core:IsAHOpen() or not CanSendAuctionQuery or not QueryAuctionItems then
        return false
    end
    if not CanSendAuctionQuery() then
        return false
    end

    self.currentQuerySeq = self.currentQuerySeq + 1
    self.awaitingResponse = true
    self.querySentAt = GetTime()

    local safeName, wasTruncated = ClampQueryText(query.name or "")
    local exactMatch = (query.exactMatch and not wasTruncated) and true or false

    if UsesModernClassicQueryAPI() then
        local filterData = query.armorOnly and GetArmorFilterData() or nil
        QueryAuctionItems(
            safeName,
            query.minLevel,
            query.maxLevel,
            query.page or 0,
            false,
            query.quality,
            false,
            exactMatch,
            filterData
        )
    else
        local classIndex = query.armorOnly and 2 or 0
        QueryAuctionItems(
            safeName,
            query.minLevel,
            query.maxLevel,
            0,
            classIndex,
            0,
            query.page or 0,
            false,
            query.quality
        )
    end

    return true
end

-- --- Legacy Material Scan ---
function Scanner:StartLegacyMaterialScan()
    ApplyLegacyAuctionSort("unitprice")
    self.mode = "MATERIALS"
    self.matIndex = 1
    self.matPage = 0
    self.matMinUnit = nil
    self.matFoundBuyout = false
    self.matCacheRetries = 0
    self.matWaitCacheUntil = 0
    self:QueueNextLegacyMaterialStep()
    self:NotifyStateChanged()
end

function Scanner:QueueNextLegacyMaterialStep()
    if self.mode ~= "MATERIALS" then
        return
    end
    if self.matIndex > #Data.MATERIALS then
        Core.db.lastMaterialsScan = time()
        self.mode = "IDLE"
        self.pendingQuery = nil
        self.awaitingResponse = false
        local totalMats = #Data.MATERIALS
        self:SetStatus(string.format("MAJ Compos terminée (%d/%d) — Prêt", totalMats, totalMats))
        Core:Print(string.format("Prix des %d composants mis à jour.", totalMats))
        if Core.db.settings.debugMode then
            Core:PrintDebugReport()
        end
        if NS.UI then
            NS.UI:RefreshConfigPanel()
            NS.UI:RefreshEssenceHintBox()
            NS.UI:UpdateTimestamp()
            NS.UI:UpdateDESessionCard()
            if NS.UI.RefreshDashboard then
                NS.UI:RefreshDashboard()
            end
        end
        if NS.Selling then
            NS.Selling:ScanBags()
            NS.Selling:RefreshOwnedMarketStatus()
        end
        self:NotifyStateChanged()
        return
    end

    local mat = Data.MATERIALS[self.matIndex]
    local localizedName = Data:GetLocalizedMaterialName(mat.itemID)
    if not localizedName then
        if self.matCacheRetries < MAX_CACHE_RETRIES then
            self.matCacheRetries = self.matCacheRetries + 1
            Data.RequestLoadItemDataByID(mat.itemID)
            self.matWaitCacheUntil = GetTime() + CACHE_RETRY_INTERVAL
            self:SetStatus(string.format("Cache item [%d] (%d/%d)...", mat.itemID, self.matIndex, #Data.MATERIALS))
            return
        else
            self.matIndex = self.matIndex + 1
            self.matPage = 0
            self.matMinUnit = nil
            self.matFoundBuyout = false
            self.matCacheRetries = 0
            self:QueueNextLegacyMaterialStep()
            return
        end
    end

    self.matWaitCacheUntil = 0
    self:SetStatus(string.format(
        "MAJ Compos (%d/%d) : %s%s",
        self.matIndex,
        #Data.MATERIALS,
        localizedName,
        self.matPage > 0 and string.format(" (p.%d)", self.matPage + 1) or ""
    ))

    self.pendingQuery = {
        name = localizedName,
        minLevel = nil,
        maxLevel = nil,
        page = self.matPage,
        quality = nil,
        exactMatch = true,
        armorOnly = false,
    }
    self.nextQueryTime = GetTime() + PAGE_STEP_DELAY
end

function Scanner:HandleLegacyMaterialListUpdate()
    local mat = Data.MATERIALS[self.matIndex]
    if not mat then
        return
    end

    local numBatch, totalAuctions = GetNumAuctionItems("list")
    numBatch = numBatch or 0
    totalAuctions = totalAuctions or 0
    if self.matPage == 0 then
        self.matTierMap = {}
        self.matTotalQty = 0
    end
    local playerName = UnitName and UnitName("player") or ""

    for i = 1, numBatch do
        local _, _, count, _, _, _, _, _, _, buyoutPrice, _, _, _, owner, _, _, itemId = GetAuctionItemInfo("list", i)
        local itemLink = GetAuctionItemLink("list", i)
        local resolvedID = ExtractAuctionItemID(itemId, itemLink)

        if resolvedID == mat.itemID and buyoutPrice and buyoutPrice > 0 and count and count > 0 then
            local unitPrice = math.floor((buyoutPrice / count) + 0.5)
            if not self.matMinUnit or unitPrice < self.matMinUnit then
                self.matMinUnit = unitPrice
            end
            self.matFoundBuyout = true
            self.matTotalQty = (self.matTotalQty or 0) + count
            local t = self.matTierMap[unitPrice]
            if not t then
                t = { price = unitPrice, qty = 0, ownerQty = 0 }
                self.matTierMap[unitPrice] = t
            end
            t.qty = t.qty + count
            if owner and owner ~= "" and playerName ~= "" and owner == playerName then
                t.ownerQty = t.ownerQty + count
            end
        end
    end

    local totalPages = math.max(1, math.ceil(totalAuctions / 50))
    local nextPage = self.matPage + 1
    local maxPagesToScan = self.matFoundBuyout and MAX_MAT_PAGES_FOUND or MAX_MAT_PAGES_EMPTY

    if nextPage < totalPages and nextPage < maxPagesToScan then
        self.matPage = nextPage
        self:QueueNextLegacyMaterialStep()
        return
    end

    local now = time()
    if self.matMinUnit and self.matMinUnit > 0 then
        Core:RecordMaterialPrice(mat.key, self.matMinUnit, now)
        if type(Core.db.marketPrices) ~= "table" then
            Core.db.marketPrices = {}
        end
        local tiers = {}
        for _, t in pairs(self.matTierMap or {}) do
            tiers[#tiers + 1] = t
        end
        table.sort(tiers, function(a, b) return a.price < b.price end)
        while #tiers > 30 do
            table.remove(tiers)
        end
        Core.db.marketPrices[mat.itemID] = {
            price = math.floor(self.matMinUnit + 0.5),
            totalQty = self.matTotalQty or 0,
            updatedAt = now,
            tiers = tiers,
            tiersUpdatedAt = now,
        }
    else
        local existing = Core.db.prices[mat.key]
        if existing and existing.price and existing.price > 0 then
            existing.available = false
        else
            Core.db.prices[mat.key] = { price = nil, updatedAt = now, available = false }
        end
    end

    if NS.UI then
        NS.UI:RefreshConfigPanel()
        NS.UI:RefreshEssenceHintBox()
    end

    self.matIndex = self.matIndex + 1
    self.matPage = 0
    self.matMinUnit = nil
    self.matFoundBuyout = false
    self.matCacheRetries = 0
    self:QueueNextLegacyMaterialStep()
end

-- --- Legacy Sniper Loop ---
function Scanner:QueueLegacySniperPage(delay)
    if self.mode ~= "SNIPER" then
        return
    end

    local enabled = Core:GetEnabledBrackets()
    if #enabled == 0 then
        self:StopAll(Tr("Aucune tranche active — Sniper arrêté", "No active brackets — Sniper stopped"))
        return
    end
    self.activeBrackets = enabled
    if self.bracketIdx > #self.activeBrackets then
        self.bracketIdx = 1
        self.sniperPage = 0
    end

    local bracket = self.activeBrackets[self.bracketIdx]
    local pageDisplay = self.sniperPage + 1
    local totalDisplay = (self.sniperPage == 0) and "?" or tostring(self.sniperTotalPages)

    self:SetStatus(string.format("Scan %d-%d (page %d/%s)...", bracket.minReqLevel, bracket.maxReqLevel, pageDisplay, totalDisplay))

    self.pageReparseCount = 0
    self.pendingReparse = false
    self.pageHasNewDeal = false
    local filterMode = Core:GetSnipeFilterMode()
    local includeWeapons = (filterMode ~= "ARMOR")
    self.pendingQuery = {
        name = "",
        minLevel = bracket.minReqLevel,
        maxLevel = bracket.maxReqLevel,
        page = self.sniperPage,
        quality = Data.QUALITY_UNCOMMON,
        exactMatch = false,
        armorOnly = (filterMode == "ARMOR"),
    }
    self.nextQueryTime = GetTime() + (delay or PAGE_STEP_DELAY)
end

function Scanner:AdvanceLegacySniperCursor()
    if self.mode ~= "SNIPER" then
        return
    end
    if (self.sniperPage + 1) < self.sniperTotalPages then
        self.sniperPage = self.sniperPage + 1
        self:QueueLegacySniperPage(PAGE_STEP_DELAY)
    else
        self.sniperPage = 0
        self.sniperTotalPages = 1
        self.bracketIdx = self.bracketIdx + 1
        if self.bracketIdx > #self.activeBrackets then
            self.bracketIdx = 1
            self:OnSniperCycleCompleted()
        else
            self:QueueLegacySniperPage(PAGE_STEP_DELAY)
        end
    end
end

local function BuildLegacyDealKey(itemID, buyoutPrice, owner, count, occurrence)
    return string.format("%d:%d:%s:%d:%d", itemID or 0, buyoutPrice or 0, owner or "", count or 1, occurrence or 1)
end

function Scanner:HandleLegacySniperListUpdate()
    local bracket = self.activeBrackets[self.bracketIdx]
    if not bracket then
        return
    end

    local numBatch, totalAuctions = GetNumAuctionItems("list")
    numBatch = numBatch or 0
    totalAuctions = totalAuctions or 0
    self.sniperTotalPages = math.max(1, math.ceil(totalAuctions / 50))

    self:SetStatus(string.format("Scan %d-%d (page %d/%d)...", bracket.minReqLevel, bracket.maxReqLevel, self.sniperPage + 1, self.sniperTotalPages))

    local uncachedCount = 0
    local foundOnPage = {}
    local foundKeysOnPage = {}
    local sigOccurrence = {}
    local hasBrandNewDeal = false

    local filterMode = Core:GetSnipeFilterMode()
    local includeWeapons = (filterMode ~= "ARMOR")

    for i = 1, numBatch do
        local name, texture, count, quality, _, reqLevel, _, minBid, _, buyoutPrice, _, _, _, owner, _, _, itemId = GetAuctionItemInfo("list", i)
        local itemLink = GetAuctionItemLink("list", i)
        local resolvedID = ExtractAuctionItemID(itemId, itemLink)

        if quality == Data.QUALITY_UNCOMMON and buyoutPrice and buyoutPrice > 0 and resolvedID then
            local lookupTarget = itemLink or resolvedID
            local isValidItem, itemLevel, itemBracket, isWeapon = Data:ValidateSnipeItem(lookupTarget, quality, includeWeapons)

            if isValidItem == nil then
                uncachedCount = uncachedCount + 1
                Data.RequestLoadItemDataByID(resolvedID)
            elseif isValidItem and itemBracket and (filterMode ~= "WEAPONS" or isWeapon) then
                local bracketCfg = Core:GetBracketConfig(itemBracket.id)
                if bracketCfg and bracketCfg.enabled then
                    local ev, maxBuyout = Core:GetBracketMetrics(itemBracket.id, isWeapon)
                    if ev and maxBuyout and maxBuyout > 0 and buyoutPrice <= maxBuyout then
                        local profitCopper, discountPct, roiPct = Data:CalculateProfit(ev, buyoutPrice)
                        local baseSig = string.format("%d:%d:%s:%d", resolvedID, buyoutPrice, owner or "", count or 1)
                        local occ = (sigOccurrence[baseSig] or 0) + 1
                        sigOccurrence[baseSig] = occ
                        local dealKey = BuildLegacyDealKey(resolvedID, buyoutPrice, owner, count, occ)

                        local deal = {
                            key = dealKey,
                            isModernAH = false,
                            isWeapon = isWeapon and true or false,
                            itemID = resolvedID,
                            itemName = name or (Data.GetItemInfo(lookupTarget)) or ("Item #" .. resolvedID),
                            itemLink = itemLink,
                            texture = texture or select(10, Data.GetItemInfo(lookupTarget)),
                            itemLevel = itemLevel,
                            reqLevel = reqLevel or 0,
                            bracketId = itemBracket.id,
                            bracketLabel = itemBracket.label,
                            queryBracketId = bracket.id,
                            queryPage = self.sniperPage,
                            count = count or 1,
                            minBid = minBid or 0,
                            buyoutPrice = buyoutPrice,
                            ev = ev,
                            maxBuyout = maxBuyout,
                            estimatedProfit = profitCopper,
                            discountPct = discountPct,
                            roiPct = roiPct,
                            owner = owner or "",
                            listIndex = i,
                            querySeq = self.currentQuerySeq,
                            isLiveOnPage = true,
                            foundAt = time(),
                        }

                        foundOnPage[#foundOnPage + 1] = deal
                        foundKeysOnPage[dealKey] = true

                        if not self.alertedKeys[dealKey] then
                            self.alertedKeys[dealKey] = true
                            hasBrandNewDeal = true
                        end
                    end
                end
            end
        end
    end

    local merged = {}
    for _, existing in ipairs(self.deals) do
        local samePageSlot = (existing.queryBracketId == bracket.id and existing.queryPage == self.sniperPage)
        if not samePageSlot and not foundKeysOnPage[existing.key] then
            existing.isLiveOnPage = false
            merged[#merged + 1] = existing
        end
    end
    for _, d in ipairs(foundOnPage) do
        merged[#merged + 1] = d
    end

    self.deals = merged
    self:SortDeals()

    if NS.UI then
        NS.UI:RefreshFeed()
    end

    if hasBrandNewDeal then
        self.pageHasNewDeal = true
        Core:PlayDealAlert()
    end

    if uncachedCount > 0 and self.pageReparseCount < MAX_PAGE_REPARSES then
        self.pageReparseCount = self.pageReparseCount + 1
        self.pendingReparse = true
        self.pageReparseAt = GetTime() + PAGE_REPARSE_DELAY
        return
    end

    if self.pageHasNewDeal and Core.db.settings.pauseOnDeal then
        self.mode = "PAUSED"
        self.pendingQuery = nil
        self:SetStatus(string.format("Trouvaille ! En pause (%d-%d p.%d/%d)", bracket.minReqLevel, bracket.maxReqLevel, self.sniperPage + 1, self.sniperTotalPages))
        self:NotifyStateChanged()
        return
    end

    self:AdvanceLegacySniperCursor()
end

function Scanner:FocusOnLegacyDeal(deal)
    if not Core:IsAHOpen() or not deal then
        return
    end
    local bracket = Data.BRACKETS_BY_ID[deal.bracketId]
    self.pendingQuery = nil
    self.awaitingResponse = false
    self.pendingReparse = false
    self.mode = "FOCUS"
    self.focusDeal = deal

    ApplyLegacyAuctionSort("buyout")
    self:SetStatus("Ciblage : " .. (deal.itemName or "item") .. "...")

    self.pendingQuery = {
        name = deal.itemName or "",
        minLevel = bracket and bracket.minReqLevel or nil,
        maxLevel = bracket and bracket.maxReqLevel or nil,
        page = 0,
        quality = Data.QUALITY_UNCOMMON,
        exactMatch = true,
        armorOnly = true,
    }
    self.nextQueryTime = GetTime()
    self:NotifyStateChanged()
end

function Scanner:HandleLegacyFocusListUpdate()
    local target = self.focusDeal
    self.focusDeal = nil
    self.mode = "PAUSED"

    self:RefreshFeedLiveStatus()
    if target and target.isLiveOnPage then
        self:SetStatus("Ciblé ! Cliquez sur « Acheter » pour acheter")
    else
        if target then
            self:RemoveDealByKey(target.key)
        end
        self:SetStatus("Enchère déjà vendue ou introuvable")
        Core:Print("|cffF59E0BCet objet n'est plus disponible à ce prix à l'HV.|r")
    end
    if NS.UI then
        NS.UI:RefreshFeed()
    end
    self:NotifyStateChanged()
end

function Scanner:FindLegacyLiveIndexForDeal(deal)
    if not Core:IsAHOpen() or not deal or not GetNumAuctionItems then
        return nil
    end
    local numBatch = GetNumAuctionItems("list") or 0
    if numBatch <= 0 then
        return nil
    end

    local now = GetTime()
    local function MatchesAt(idx)
        if idx < 1 or idx > numBatch then
            return false
        end
        local pendingUntil = self.pendingListIndices[idx]
        if pendingUntil and pendingUntil > now then
            return false
        end
        local _, _, count, quality, _, _, _, _, _, buyoutPrice, _, _, _, owner, _, _, itemId = GetAuctionItemInfo("list", idx)
        local itemLink = GetAuctionItemLink("list", idx)
        local resolvedID = ExtractAuctionItemID(itemId, itemLink)
        if resolvedID ~= deal.itemID or quality ~= Data.QUALITY_UNCOMMON or buyoutPrice ~= deal.buyoutPrice then
            return false
        end
        if (count or 1) ~= (deal.count or 1) then
            return false
        end
        if deal.owner and deal.owner ~= "" and owner and owner ~= "" and owner ~= deal.owner then
            return false
        end
        if deal.itemLink and itemLink and itemLink ~= deal.itemLink then
            return false
        end
        return true
    end

    if deal.listIndex and MatchesAt(deal.listIndex) then
        return deal.listIndex
    end
    for i = 1, numBatch do
        if MatchesAt(i) then
            return i
        end
    end
    return nil
end

function Scanner:RefreshFeedLiveStatus()
    if Core.useModernAH then
        local open = Core:IsAHOpen()
        for _, deal in ipairs(self.deals) do
            deal.isLiveOnPage = open and (not deal.pending) and (deal.auctionID ~= nil)
        end
        return
    end

    if not Core:IsAHOpen() then
        for _, deal in ipairs(self.deals) do
            deal.isLiveOnPage = false
        end
        return
    end

    for _, deal in ipairs(self.deals) do
        local liveIdx = self:FindLegacyLiveIndexForDeal(deal)
        if liveIdx then
            deal.listIndex = liveIdx
            deal.isLiveOnPage = true
        else
            deal.isLiveOnPage = false
        end
    end
end

-- ============================================================================
-- PUBLIC UNIFIED ENTRY POINTS (Work seamlessly on Modern & Legacy AH)
-- ============================================================================
function Scanner:StartMaterialScan(forceNeutral)
    Core:EnsureDB()
    self.pendingAutoMatScanAt = 0
    if not Core:IsAHOpen() then
        Core:Print(Tr("|cffEF4444Ouvrez l'Hôtel des Ventes avant de scanner les composants.|r", "|cffEF4444Open the Auction House before scanning materials.|r"))
        self:SetStatus(Tr("Erreur : ouvrez l'HV d'abord", "Error: open the AH first"))
        return
    end

    if Core:IsNeutralAH() and not forceNeutral then
        Core:Print(Tr(
            "|cffF59E0BHV Neutre :|r scan des composants bloqué pour ne pas écraser tes prix de faction. Maintiens |cffF3F4F6Shift + Clic|r sur « HV Neutre » pour forcer un scan.",
            "|cffF59E0BNeutral AH:|r material scan blocked to protect your faction AH prices. Hold |cffF3F4F6Shift + Click|r on 'Neutral AH' if you really want to force a scan."
        ))
        self:SetStatus(Tr("HV Neutre — Prix faction verrouillés (Shift+Clic pour forcer)", "Neutral AH — Faction prices locked (Shift+Click to force)"))
        return
    end

    if NS.AntiBait and NS.AntiBait.isScanning then
        NS.AntiBait:StopScan()
    end
    self:StopAll()
    Data:PreloadMaterials()

    if Core.useModernAH then
        self:StartModernMaterialScan()
    else
        self:StartLegacyMaterialScan()
    end
end

function Scanner:StartSniper()
    Core:EnsureDB()
    self.pendingAutoMatScanAt = 0
    if not Core:IsAHOpen() then
        Core:Print(Tr("|cffEF4444Ouvrez l'Hôtel des Ventes avant de lancer le Sniper.|r", "|cffEF4444Open the Auction House before starting the Sniper.|r"))
        self:SetStatus(Tr("Erreur : ouvrez l'HV d'abord", "Error: open the AH first"))
        return
    end

    local enabledBrackets = Core:GetEnabledBrackets()
    if #enabledBrackets == 0 then
        Core:Print(Tr("|cffF59E0BAucune tranche d'ilvl activée. Cochez au moins une tranche dans la configuration.|r", "|cffF59E0BNo ilvl brackets enabled. Check at least one bracket in configuration.|r"))
        self:SetStatus(Tr("Aucune tranche sélectionnée", "No bracket selected"))
        return
    end
    if NS.AntiBait and NS.AntiBait.isScanning then
        NS.AntiBait:StopScan()
    end

    local hasValidEV = false
    for _, bracket in ipairs(enabledBrackets) do
        local ev = Core:GetBracketMetrics(bracket.id)
        if ev and ev > 0 then
            hasValidEV = true
            break
        end
    end

    if not hasValidEV then
        Core:Print(Tr("|cffF59E0BAucun prix de composant disponible. Cliquez sur « MAJ Compos » d'abord.|r", "|cffF59E0BNo material prices available. Click 'Scan Mats' first.|r"))
        self:SetStatus(Tr("Scannez les composants d'abord", "Scan materials first"))
        return
    end

    local resumingFromPause = (self.mode == "PAUSED")

    self.pendingQuery = nil
    self.awaitingResponse = false
    self.pendingReparse = false
    self.focusDeal = nil
    self.modernAction = nil
    self.waitingNextCycleUntil = 0
    self.mode = "SNIPER"
    self.activeBrackets = enabledBrackets

    if not resumingFromPause then
        self.cycleCount = 1
        self.cycleArmorsScanned = 0
    end

    if Core.useModernAH then
        if not resumingFromPause then
            self.bracketIdx = 1
            self.alertedKeys = {}
            self:QueueModernSniperBracket(0)
        else
            self:AdvanceModernSniperBracket()
        end
    else
        ApplyLegacyAuctionSort("buyout")
        if not resumingFromPause then
            self.bracketIdx = 1
            self.sniperPage = 0
            self.sniperTotalPages = 1
            self.alertedKeys = {}
            self:QueueLegacySniperPage(0)
        else
            self:AdvanceLegacySniperCursor()
        end
    end

    self:NotifyStateChanged()
end

function Scanner:ToggleSniper()
    if self.mode == "SNIPER" then
        self:StopAll(Tr("Sniper arrêté", "Sniper stopped"))
    else
        self:StartSniper()
    end
end

-- ============================================================================
-- Purchase Confirmation Helpers (Only count purchases truly won on the server)
-- ============================================================================
local PENDING_PURCHASE_TTL = 15.0
local MIN_BID_INTERVAL = 0.18

local function CleanItemName(str)
    if type(str) ~= "string" then
        return ""
    end
    local cleaned = str:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    cleaned = cleaned:gsub("|H.-|h%[(.-)%]|h", "%1")
    cleaned = cleaned:gsub("^%s*(.-)%s*$", "%1"):gsub("%.$", "")
    return cleaned:lower()
end

local AUCTION_WON_PATTERN = nil
if type(ERR_AUCTION_WON_S) == "string" and ERR_AUCTION_WON_S ~= "" then
    local esc = ERR_AUCTION_WON_S:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    AUCTION_WON_PATTERN = "^" .. esc:gsub("%%%%s", "(.+)") .. "$"
end

local function ExtractWonAuctionItemName(msg)
    if type(msg) ~= "string" or msg == "" then
        return nil
    end
    if AUCTION_WON_PATTERN then
        local m = msg:match(AUCTION_WON_PATTERN)
        if m and m ~= "" then
            return m
        end
    end
    -- Fallback patterns for FR & EN clients in case global string differs
    local fr = msg:match("^Vous avez gagn.+ les ench.+res pour (.+)$")
    if fr and fr ~= "" then
        return fr
    end
    local en = msg:match("^You won an auction for (.+)$")
    if en and en ~= "" then
        return en
    end
    return nil
end

function Scanner:PrunePendingPurchases()
    local now = GetTime()
    for i = #self.pendingPurchases, 1, -1 do
        local entry = self.pendingPurchases[i]
        if (not entry) or (now - (entry.sentAt or 0)) > PENDING_PURCHASE_TTL then
            table.remove(self.pendingPurchases, i)
        end
    end
end

function Scanner:EnqueuePendingPurchase(deal, fromWheel)
    self:PrunePendingPurchases()
    local baseName = deal.itemID and Data.GetItemInfo(deal.itemID) or nil
    self.pendingPurchases[#self.pendingPurchases + 1] = {
        deal = deal,
        fromWheel = fromWheel and true or false,
        sentAt = GetTime(),
        cleanName = CleanItemName(deal.itemName or ""),
        cleanBaseName = CleanItemName(baseName or ""),
    }
end

function Scanner:ConfirmPendingPurchaseByName(wonRaw)
    self:PrunePendingPurchases()
    if #self.pendingPurchases == 0 then
        return false
    end

    local wonClean = CleanItemName(wonRaw or "")
    local matchIdx = nil

    if wonClean ~= "" then
        -- Pass 1: exact match on itemName or base itemName (FIFO order)
        for i, entry in ipairs(self.pendingPurchases) do
            if entry.cleanName == wonClean or (entry.cleanBaseName ~= "" and entry.cleanBaseName == wonClean) then
                matchIdx = i
                break
            end
        end

        -- Pass 2: prefix / substring match (handles WoW random suffixes like "de l'ours")
        if not matchIdx then
            for i, entry in ipairs(self.pendingPurchases) do
                if (entry.cleanName ~= "" and (entry.cleanName:find(wonClean, 1, true) or wonClean:find(entry.cleanName, 1, true)))
                    or (entry.cleanBaseName ~= "" and (entry.cleanBaseName:find(wonClean, 1, true) or wonClean:find(entry.cleanBaseName, 1, true))) then
                    matchIdx = i
                    break
                end
            end
        end
    else
        -- Notification had no text payload: confirm oldest pending purchase in FIFO queue
        matchIdx = 1
    end

    if not matchIdx then
        return false
    end

    local confirmed = table.remove(self.pendingPurchases, matchIdx)
    local deal = confirmed.deal
    Core:RecordPurchase(deal)
    Core:Print(TrF(
        "Achat confirmé (#%d) : %s pour %s (profit estimé %s)",
        "Purchase confirmed (#%d): %s for %s (est. profit %s)",
        Core.sessionStats.count,
        deal.itemLink or deal.itemName,
        Data:FormatMoney(deal.buyoutPrice),
        Data:FormatMoney(deal.estimatedProfit, true)
    ))
    return true
end

--- Modern C_AuctionHouse confirmation (WoW Forever 12.x):
--- Fires with Enum.AuctionHouseNotification.AuctionWon (2) and the won item name.
function Scanner:OnModernAuctionNotification(notificationType, textArg)
    local wonType = (Enum and Enum.AuctionHouseNotification and Enum.AuctionHouseNotification.AuctionWon) or 2
    if notificationType ~= wonType then
        return
    end
    self.receivedModernWonEvent = true
    Core:Debug("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION (AuctionWon) : " .. tostring(textArg))
    self:ConfirmPendingPurchaseByName(textArg)
end

--- Legacy Classic Era confirmation (1.15.x): parses ERR_AUCTION_WON_S from CHAT_MSG_SYSTEM.
function Scanner:OnSystemMessage(msg)
    if self.receivedModernWonEvent or #self.pendingPurchases == 0 then
        return
    end
    local wonRaw = ExtractWonAuctionItemName(msg)
    if not wonRaw then
        return
    end
    self:ConfirmPendingPurchaseByName(wonRaw)
end

function Scanner:OnModernThrottleDropped()
    Core:Debug("Message HV ignoré par le throttle serveur (AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED).")
    if Core.useModernAH and Core:IsAHOpen() and self.awaitingResponse and self.lastModernQuery
        and (self.mode == "SNIPER" or self.mode == "MATERIALS") then
        self.awaitingResponse = false
        self.pendingQuery = self.lastModernQuery
        self.nextQueryTime = GetTime() + THROTTLE_DROP_RETRY
    end
end

-- ============================================================================
-- Arcane Salvager 1-Click AH Purchase (Modern Commodity & Item Support)
-- ============================================================================
function Scanner:QuerySalvagerAH(forceEvenIfBusy)
    if not Core.useModernAH or not Core:IsAHOpen() or not C_AuctionHouse or not C_AuctionHouse.MakeItemKey then
        return false
    end
    if (not forceEvenIfBusy) and (self.mode ~= "IDLE" or self.awaitingResponse) then
        return false
    end
    if not IsModernThrottleReady() then
        self.pendingSalvagerQueryAt = GetTime() + 0.40
        return false
    end
    local itemKey = C_AuctionHouse.MakeItemKey(Core.SALVAGER_ITEM_ID)
    if self.salvagerAH and self.salvagerAH.state == "IDLE" then
        self.salvagerAH.state = "SEARCHING"
    end
    C_AuctionHouse.SendSearchQuery(itemKey, MakePriceSort(true), false)
    if NS.UI and NS.UI.UpdateBuySalvagerButton then
        NS.UI:UpdateBuySalvagerButton()
    end
    return true
end

function Scanner:HandleSalvagerCommodityResults(itemID)
    local st = self.salvagerAH
    if not st or not C_AuctionHouse then
        return
    end
    st.isCommodity = true
    st.auctionID = nil
    st.fetchedAt = GetTime()

    local num = C_AuctionHouse.GetNumCommoditySearchResults and (C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0) or 0
    local bestPrice = nil
    local totalQty = 0
    for i = 1, num do
        local info = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
        if info and info.unitPrice and info.unitPrice > 0 and (info.quantity or 0) > 0 then
            totalQty = totalQty + info.quantity
            if not bestPrice or info.unitPrice < bestPrice then
                bestPrice = info.unitPrice
            end
        end
    end

    if bestPrice then
        st.price = bestPrice
        st.totalQty = totalQty
        st.available = true
    else
        st.available = false
        st.totalQty = 0
    end
    if st.state == "SEARCHING" then
        st.state = "IDLE"
    end
    if NS.UI and NS.UI.UpdateBuySalvagerButton then
        NS.UI:UpdateBuySalvagerButton()
    end
end

function Scanner:HandleSalvagerItemResults(itemKey)
    local st = self.salvagerAH
    if not st or not C_AuctionHouse then
        return
    end
    st.isCommodity = false
    st.fetchedAt = GetTime()

    local num = C_AuctionHouse.GetNumItemSearchResults and (C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0) or 0
    local bestPrice = nil
    local bestAuctionID = nil
    local totalQty = 0
    for i = 1, num do
        local info = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
        if info and info.auctionID and not self.pendingAuctionIDs[info.auctionID]
            and not info.containsOwnerItem and info.buyoutAmount and info.buyoutAmount > 0 then
            totalQty = totalQty + (info.quantity or 1)
            if not bestPrice or info.buyoutAmount < bestPrice then
                bestPrice = info.buyoutAmount
                bestAuctionID = info.auctionID
            end
        end
    end

    if bestPrice and bestAuctionID then
        st.price = bestPrice
        st.auctionID = bestAuctionID
        st.totalQty = totalQty
        st.available = true
    else
        st.auctionID = nil
        st.available = false
        st.totalQty = 0
    end
    if st.state == "SEARCHING" then
        st.state = "IDLE"
    end
    if NS.UI and NS.UI.UpdateBuySalvagerButton then
        NS.UI:UpdateBuySalvagerButton()
    end
end

function Scanner:OnCommodityPriceUpdated(updatedUnitPrice, updatedTotalPrice)
    local st = self.salvagerAH
    if not st or (st.state ~= "WAITING_PRICE" and st.state ~= "CONFIRM_COMMODITY") then
        return
    end
    st.isCommodity = true
    st.price = updatedUnitPrice or st.price
    st.pendingTotalPrice = updatedTotalPrice or updatedUnitPrice or st.price
    st.available = true
    st.state = "CONFIRM_COMMODITY"
    st.confirmExpiresAt = GetTime() + 15.0

    Core:Print(TrF(
        "Récupérateur arcanique à |cffA3E635%s|r — recliquez sur le bouton pour confirmer l'achat !",
        "Arcane Salvager at |cffA3E635%s|r — click the button again to confirm purchase!",
        Data:FormatMoney(st.pendingTotalPrice or 0)
    ))
    if NS.UI and NS.UI.UpdateBuySalvagerButton then
        NS.UI:UpdateBuySalvagerButton()
    end
end

function Scanner:OnCommodityPriceUnavailable()
    local st = self.salvagerAH
    if not st or (st.state ~= "WAITING_PRICE" and st.state ~= "CONFIRM_COMMODITY") then
        return
    end
    st.state = "IDLE"
    st.available = false
    st.pendingTotalPrice = nil
    Core:Print(Tr("|cffEF4444Aucun Récupérateur arcanique disponible à l'HV actuellement.|r", "|cffEF4444No Arcane Salvager currently available on the AH.|r"))
    if NS.UI and NS.UI.UpdateBuySalvagerButton then
        NS.UI:UpdateBuySalvagerButton()
    end
end

function Scanner:OnCommodityPurchaseSucceeded()
    local st = self.salvagerAH
    if not st or st.state ~= "CONFIRMING" then
        return
    end
    local paid = st.pendingTotalPrice or st.price or 0
    st.state = "IDLE"
    st.pendingTotalPrice = nil
    st.confirmExpiresAt = 0
    Core:Print(TrF(
        "|cffA3E635Achat confirmé : 1x Récupérateur arcanique pour %s !|r",
        "|cffA3E635Purchased: 1x Arcane Salvager for %s!|r",
        Data:FormatMoney(paid)
    ))
    self.pendingSalvagerQueryAt = GetTime() + 0.60
    if NS.UI and NS.UI.UpdateBuySalvagerButton then
        NS.UI:UpdateBuySalvagerButton()
    end
end

function Scanner:OnCommodityPurchaseFailed()
    local st = self.salvagerAH
    if not st or (st.state ~= "CONFIRMING" and st.state ~= "WAITING_PRICE") then
        return
    end
    st.state = "IDLE"
    st.pendingTotalPrice = nil
    st.confirmExpiresAt = 0
    Core:Print(Tr("|cffEF4444Achat du Récupérateur arcanique annulé ou échoué (prix modifié). Réessayez.|r", "|cffEF4444Arcane Salvager purchase failed (price changed). Try again.|r"))
    if NS.UI and NS.UI.UpdateBuySalvagerButton then
        NS.UI:UpdateBuySalvagerButton()
    end
end

function Scanner:CancelSalvagerPurchase()
    local st = self.salvagerAH
    if not st then
        return
    end
    if C_AuctionHouse and C_AuctionHouse.CancelCommoditiesPurchase
        and (st.state == "CONFIRM_COMMODITY" or st.state == "WAITING_PRICE") then
        pcall(C_AuctionHouse.CancelCommoditiesPurchase)
    end
    st.state = "IDLE"
    st.pendingTotalPrice = nil
    st.confirmExpiresAt = 0
    if NS.UI and NS.UI.UpdateBuySalvagerButton then
        NS.UI:UpdateBuySalvagerButton()
    end
end

--- Triggered strictly by a physical user click on the Buy Arcane Salvager button.
function Scanner:BuyArcaneSalvager()
    if not Core:IsAHOpen() then
        Core:Print(Tr("|cffEF4444Ouvrez l'Hôtel des Ventes pour acheter un Récupérateur arcanique.|r", "|cffEF4444Open the Auction House to buy an Arcane Salvager.|r"))
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        Core:Print(Tr("|cffEF4444Impossible d'acheter en combat.|r", "|cffEF4444Cannot buy while in combat.|r"))
        return
    end

    local now = GetTime()
    self.buyPriorityUntil = now + BUY_PRIORITY_YIELD

    if not Core.useModernAH or not C_AuctionHouse then
        Core:Print(Tr("|cffF59E0BAchat 1-clic du Récupérateur réservé à l'HV moderne (C_AuctionHouse).|r", "|cffF59E0B1-click Salvager buy requires the modern AH (C_AuctionHouse).|r"))
        return
    end

    local st = self.salvagerAH
    if not st then
        return
    end

    -- Clear expired commodity confirmation state
    if st.state == "CONFIRM_COMMODITY" and st.confirmExpiresAt and now > st.confirmExpiresAt then
        self:CancelSalvagerPurchase()
    end

    -- 1. Confirming an active commodity purchase (2nd click required by Blizzard API)
    if st.state == "CONFIRM_COMMODITY" and C_AuctionHouse.ConfirmCommoditiesPurchase then
        local total = st.pendingTotalPrice or st.price or 0
        if GetMoney and total > 0 and GetMoney() < total then
            self:CancelSalvagerPurchase()
            Core:Print(Tr("|cffEF4444Fonds insuffisants pour acheter le Récupérateur arcanique.|r", "|cffEF4444Not enough gold to buy an Arcane Salvager.|r"))
            return
        end
        st.state = "CONFIRMING"
        self.lastBidSentAt = now
        C_AuctionHouse.ConfirmCommoditiesPurchase(Core.SALVAGER_ITEM_ID, 1)
        if NS.UI and NS.UI.UpdateBuySalvagerButton then
            NS.UI:UpdateBuySalvagerButton()
        end
        return
    end

    if not IsModernThrottleReady() then
        Core:Print(Tr("|cffF59E0BHV occupé — scan mis en pause, recliquez dans un instant !|r", "|cffF59E0BAH busy — scan paused, click again in a moment!|r"))
        return
    end

    -- 2. Non-commodity item with a cached cheapest auctionID -> TRUE 1-click PlaceBid!
    if st.isCommodity == false and st.auctionID and st.price and st.price > 0
        and not self.pendingAuctionIDs[st.auctionID] then
        if GetMoney and GetMoney() < st.price then
            Core:Print(Tr("|cffEF4444Fonds insuffisants pour acheter le Récupérateur arcanique.|r", "|cffEF4444Not enough gold to buy an Arcane Salvager.|r"))
            return
        end
        local auctionID = st.auctionID
        local price = st.price
        self.lastBidSentAt = now
        self.pendingAuctionIDs[auctionID] = true
        st.auctionID = nil
        C_AuctionHouse.PlaceBid(auctionID, price)
        Core:Print(TrF(
            "|cffA3E635Achat envoyé : 1x Récupérateur arcanique pour %s !|r",
            "|cffA3E635Purchase sent: 1x Arcane Salvager for %s!|r",
            Data:FormatMoney(price)
        ))
        self.pendingSalvagerQueryAt = now + 0.65
        if NS.UI and NS.UI.UpdateBuySalvagerButton then
            NS.UI:UpdateBuySalvagerButton()
        end
        return
    end

    -- Detect commodity status from client cache if not yet known
    if st.isCommodity == nil and C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.MakeItemKey then
        local keyInfo = C_AuctionHouse.GetItemKeyInfo(C_AuctionHouse.MakeItemKey(Core.SALVAGER_ITEM_ID))
        if keyInfo and keyInfo.isCommodity ~= nil then
            st.isCommodity = keyInfo.isCommodity and true or false
        end
    end
    if st.isCommodity == nil then
        local _, _, _, _, _, _, _, stackCount = Data.GetItemInfo(Core.SALVAGER_ITEM_ID)
        if stackCount and stackCount > 1 then
            st.isCommodity = true
        end
    end

    -- 3. Commodity item -> start purchase flow (locks lowest unit price on server)
    if st.isCommodity == true and C_AuctionHouse.StartCommoditiesPurchase then
        if NS.AntiBait and NS.AntiBait.activePurchase then
            NS.AntiBait:CancelActivePurchase(true)
        end
        st.state = "WAITING_PRICE"
        self.lastBidSentAt = now
        C_AuctionHouse.StartCommoditiesPurchase(Core.SALVAGER_ITEM_ID, 1)
        if NS.UI and NS.UI.UpdateBuySalvagerButton then
            NS.UI:UpdateBuySalvagerButton()
        end
        return
    end

    -- 4. Fallback / fresh search for non-commodity auctionID
    if self:QuerySalvagerAH(true) then
        Core:Print(Tr("Recherche du Récupérateur arcanique le moins cher à l'HV...", "Searching cheapest Arcane Salvager on the AH..."))
    end
end

--- Triggered strictly by a physical user mouse click or mousewheel notch.
--- Executes at most ONE C_AuctionHouse.PlaceBid / PlaceAuctionBid call.
function Scanner:BuyOrFocusDeal(deal, fromWheel)
    if not deal or deal.pending then
        return
    end

    if not Core:IsAHOpen() then
        Core:Print(Tr("|cffEF4444L'Hôtel des Ventes doit être ouvert pour acheter.|r", "|cffEF4444The Auction House must be open to buy.|r"))
        return
    end

    if GetMoney and GetMoney() < deal.buyoutPrice then
        Core:Print(Tr("|cffEF4444Fonds insuffisants pour acheter ", "|cffEF4444Not enough gold to buy ") .. (deal.itemLink or deal.itemName) .. ".|r")
        return
    end

    local now = GetTime()

    -- Modern C_AuctionHouse purchase by unique server auctionID
    if Core.useModernAH and deal.isModernAH and deal.auctionID then
        -- Immediately yield background sniper queries (even if this first click hits an in-flight
        -- query) so the scanner NEVER steals the next AH throttle slot from your purchase!
        self.buyPriorityUntil = now + BUY_PRIORITY_YIELD

        -- Do NOT remove the deal or drop a doomed PlaceBid if AH throttle is busy!
        -- Keeping the deal at the top lets the very next click/scroll succeed cleanly.
        if C_AuctionHouse and type(C_AuctionHouse.IsThrottledMessageSystemReady) == "function"
            and not C_AuctionHouse.IsThrottledMessageSystemReady() then
            if not fromWheel then
                if self.mode == "SNIPER" then
                    Core:Print(Tr("|cffF59E0BScan en pause (2,5s) pour libérer l'HV — recliquez pour acheter !|r", "|cffF59E0BScan paused (2.5s) to free AH throttle — click again to buy!|r"))
                else
                    Core:Print(Tr("|cffF59E0BHV occupé (latence serveur) — réessayez dans un instant.|r", "|cffF59E0BAH busy (server throttle) — try again in a moment.|r"))
                end
            end
            return
        end
        if (now - (self.lastBidSentAt or 0)) < MIN_BID_INTERVAL then
            return
        end

        self.lastBidSentAt = now
        deal.pending = true
        self.pendingAuctionIDs[deal.auctionID] = true
        self:RemoveDealByKey(deal.key)
        self:EnqueuePendingPurchase(deal, fromWheel)

        -- 1 physical click / wheel notch = 1 PlaceBid call (strictly Blizzard ToS compliant)
        -- Purchase stats are only recorded when the server confirms via ERR_AUCTION_WON_S.
        C_AuctionHouse.PlaceBid(deal.auctionID, deal.buyoutPrice)
        Core:Debug(string.format(
            "PlaceBid%s envoyé (auctionID=%s) : %s pour %s",
            fromWheel and " (molette)" or "",
            tostring(deal.auctionID),
            deal.itemName or "?",
            Data:FormatMoneyPlain(deal.buyoutPrice)
        ))

        if NS.UI then
            NS.UI:RefreshFeed()
        end
        return
    end

    -- Legacy Classic Era AH purchase by live-verified list index
    local liveIndex = self:FindLegacyLiveIndexForDeal(deal)
    if liveIndex then
        if (now - (self.lastBidSentAt or 0)) < MIN_BID_INTERVAL then
            return
        end

        self.lastBidSentAt = now
        deal.pending = true
        self.pendingListIndices[liveIndex] = now + 2.5
        self:RemoveDealByKey(deal.key)
        self:EnqueuePendingPurchase(deal, fromWheel)

        PlaceAuctionBid("list", liveIndex, deal.buyoutPrice)
        Core:Debug(string.format(
            "PlaceAuctionBid%s envoyé (index=%d) : %s pour %s",
            fromWheel and " (molette)" or "",
            liveIndex,
            deal.itemName or "?",
            Data:FormatMoneyPlain(deal.buyoutPrice)
        ))

        self:RefreshFeedLiveStatus()
        if NS.UI then
            NS.UI:RefreshFeed()
        end
    elseif not fromWheel then
        self:FocusOnLegacyDeal(deal)
    end
end

-- ============================================================================
-- Event Dispatchers & OnUpdate Queue Driver
-- ============================================================================
function Scanner:OnAuctionListUpdate()
    if Core.useModernAH or not Core:IsAHOpen() then
        return
    end

    self.pendingListIndices = {}

    if self.awaitingResponse then
        self.awaitingResponse = false
        if self.mode == "MATERIALS" then
            self:HandleLegacyMaterialListUpdate()
        elseif self.mode == "SNIPER" then
            self:HandleLegacySniperListUpdate()
        elseif self.mode == "FOCUS" then
            self:HandleLegacyFocusListUpdate()
        end
    else
        self:RefreshFeedLiveStatus()
        if NS.UI then
            NS.UI:RefreshFeed()
        end
    end
end

function Scanner:OnItemInfoReceived(itemID)
    if (not Core.useModernAH) and self.mode == "MATERIALS" and self.matWaitCacheUntil > 0 then
        local mat = Data.MATERIALS[self.matIndex]
        if mat and mat.itemID == itemID and Data:GetLocalizedMaterialName(itemID) then
            self.matWaitCacheUntil = 0
            self:QueueNextLegacyMaterialStep()
        end
    end
end

local ticker = CreateFrame("Frame")
local elapsedAccum = 0
local hoverAccum = 0

ticker:SetScript("OnUpdate", function(_, elapsed)
    -- Responsive hover check for "NONE" (window-hover) or "DIRECT" (margin-widget guard) wheel mode
    if Core.db and Core.db.settings and Core.db.settings.wheelBuyEnabled
        and (Core.db.settings.wheelBuyModifier == "NONE" or Core.db.settings.wheelBuyModifier == "DIRECT")
        and Core:IsAHOpen() then
        hoverAccum = hoverAccum + elapsed
        if hoverAccum >= 0.08 then
            hoverAccum = 0
            Scanner:UpdateWheelBindings()
        end
    end

    elapsedAccum = elapsedAccum + elapsed
    if elapsedAccum < POLL_INTERVAL then
        return
    end
    elapsedAccum = 0

    if not Core:IsAHOpen() then
        return
    end

    local now = GetTime()

    -- -1. Deferred automatic material price refresh right after AH opens (never at Neutral AH)
    if Scanner.pendingAutoMatScanAt and Scanner.pendingAutoMatScanAt > 0 and now >= Scanner.pendingAutoMatScanAt then
        Scanner.pendingAutoMatScanAt = 0
        if (not Core:IsNeutralAH()) and Scanner.mode == "IDLE" and Core.db and Core.db.settings and Core.db.settings.autoScanMatsOnAH then
            Scanner:StartMaterialScan()
        end
        return
    end

    -- -0.5. Deferred lightweight Arcane Salvager AH lookup while idle (readies 1-click buy price/auctionID)
    if Scanner.pendingSalvagerQueryAt and Scanner.pendingSalvagerQueryAt > 0 and now >= Scanner.pendingSalvagerQueryAt then
        if Scanner.mode == "IDLE" and not Scanner.awaitingResponse then
            Scanner.pendingSalvagerQueryAt = 0
            Scanner:QuerySalvagerAH(false)
            return
        end
    end

    -- Expire stale commodity confirmation state cleanly
    if Scanner.salvagerAH and Scanner.salvagerAH.state == "CONFIRM_COMMODITY"
        and Scanner.salvagerAH.confirmExpiresAt and Scanner.salvagerAH.confirmExpiresAt > 0
        and now > Scanner.salvagerAH.confirmExpiresAt then
        Scanner:CancelSalvagerPurchase()
    end

    -- 0. Visible countdown between loop passes
    if Scanner.mode == "SNIPER" and Scanner.waitingNextCycleUntil > 0 then
        local remaining = Scanner.waitingNextCycleUntil - now
        if remaining <= 0 then
            Scanner.waitingNextCycleUntil = 0
            Scanner.cycleCount = (Scanner.cycleCount or 0) + 1
            Scanner.cycleArmorsScanned = 0
            if Core.useModernAH then
                Scanner:QueueModernSniperBracket(0)
            else
                Scanner:QueueLegacySniperPage(0)
            end
        else
            local summary = Scanner.lastScanSummary
            local armors = summary and summary.armors or 0
            local dealsCount = #Scanner.deals
            local dealsLabel = (dealsCount == 0)
                and Tr("0 trouvaille", "0 deals")
                or TrF("%d affaire%s", "%d deal%s", dealsCount, dealsCount > 1 and "s" or "")
            local ratio = math.max(0, math.min(1, remaining / CYCLE_RESTART_DELAY))
            Scanner:SetStatus(
                TrF("Passage #%d fini : %d armures, %s — Relance dans %ds", "Pass #%d done: %d armor, %s — Restart in %ds", Scanner.cycleCount, armors, dealsLabel, math.ceil(remaining)),
                TrF("Passage #%d", "Pass #%d", Scanner.cycleCount),
                ratio
            )
        end
        return
    end

    -- 1. Legacy material item-name cache wait
    if (not Core.useModernAH) and Scanner.mode == "MATERIALS" and Scanner.matWaitCacheUntil > 0 and now >= Scanner.matWaitCacheUntil then
        Scanner.matWaitCacheUntil = 0
        Scanner:QueueNextLegacyMaterialStep()
        return
    end

    -- 2. Legacy deferred page re-parse
    if (not Core.useModernAH) and Scanner.mode == "SNIPER" and Scanner.pendingReparse and now >= Scanner.pageReparseAt then
        Scanner.pendingReparse = false
        Scanner:HandleLegacySniperListUpdate()
        return
    end

    -- 3. Response timeout recovery
    if Scanner.awaitingResponse then
        if (now - Scanner.querySentAt) >= QUERY_TIMEOUT then
            Core:Debug("Timeout sur la requête HV — reprise de la file...")
            Scanner.awaitingResponse = false
            if Core.useModernAH then
                if Scanner.mode == "MATERIALS" then
                    if Scanner.modernAction == "MATS_SINGLE" then
                        Scanner.matIndex = Scanner.matIndex + 1
                        Scanner:QueueNextModernSingleMaterial()
                    else
                        Scanner:FinalizeModernMaterialScan()
                    end
                elseif Scanner.mode == "SNIPER" then
                    if Scanner.modernAction == "SNIPER_DETAIL" then
                        Scanner:QueueNextModernCandidateDetail()
                    else
                        Scanner:AdvanceModernSniperBracket()
                    end
                end
            else
                if Scanner.mode == "MATERIALS" then
                    Scanner:QueueNextLegacyMaterialStep()
                elseif Scanner.mode == "SNIPER" then
                    Scanner:AdvanceLegacySniperCursor()
                elseif Scanner.mode == "FOCUS" then
                    Scanner.focusDeal = nil
                    Scanner.mode = "IDLE"
                    Scanner:SetStatus("Timeout lors du ciblage")
                    Scanner:NotifyStateChanged()
                end
            end
        end
        return
    end

    -- 4. Dispatch queued query when AH throttle is ready
    if Scanner.pendingQuery and now >= Scanner.nextQueryTime then
        if Core.useModernAH then
            Scanner:TryDispatchPendingModernQuery()
        else
            if Scanner:DispatchLegacyQuery(Scanner.pendingQuery) then
                Scanner.pendingQuery = nil
            end
        end
    end
end)
