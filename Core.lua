local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF
local Data = NS.Data
local Core = {}
NS.Core = Core

-- Global reference for debugging / macros if desired
_G.SalvageSniper = NS

Core.isAHOpen = false
Core.isNeutralAH = false
Core.NEUTRAL_AH_NPC_IDS = {
    [9856]  = true, -- Auctioneer O'reely (Booty Bay)
    [15682] = true, -- Auctioneer Kresky (Booty Bay)
    [15683] = true, -- Auctioneer Graves (Booty Bay)
    [9858]  = true, -- Auctioneer Beardo (Gadgetzan)
    [15684] = true, -- Auctioneer Blax Bottlerocket (Gadgetzan)
    [15686] = true, -- Auctioneer Caliban (Gadgetzan)
    [9859]  = true, -- Auctioneer Wabang (Everlook)
}
Core.NEUTRAL_AH_MAP_IDS = {
    [1434] = true, -- Stranglethorn Vale (Classic)
    [210]  = true, -- Cape of Stranglethorn (Modern)
    [1446] = true, -- Tanaris (Classic)
    [71]   = true, -- Tanaris (Modern)
    [1452] = true, -- Winterspring (Classic)
    [83]   = true, -- Winterspring (Modern)
}
Core.db = nil
Core.charDB = nil
Core.useModernAH = (type(C_AuctionHouse) == "table" and type(C_AuctionHouse.SendBrowseQuery) == "function")
Core.SALVAGER_DURATION = 15 * 60 -- 15 minutes (900 seconds)
Core.SALVAGER_ITEM_ID = 279985
Core.SALVAGER_SPELL_IDS = {
    [1263056] = true,
    [1307223] = true,
}
Core.salvagerWarnedOneMin = false
Core.salvagerExpiredNotified = false
Core.sessionStats = {
    count = 0,
    spent = 0,
    evTotal = 0,
    profit = 0,
    byBracket = {},
    recent = {},
}

--- Live check for whether either modern AuctionHouseFrame or legacy AuctionFrame is open.
function Core:IsAHOpen()
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
        self.isAHOpen = true
        return true
    end
    if AuctionFrame and AuctionFrame:IsShown() then
        self.isAHOpen = true
        return true
    end
    return self.isAHOpen and true or false
end

Core.NEUTRAL_AH_SUBZONES = {
    ["booty bay"] = true,
    ["baie-du-butin"] = true,
    ["gadgetzan"] = true,
    ["everlook"] = true,
    ["long-guet"] = true,
}

--- Detects whether the currently opened Auction House is a Neutral Goblin AH
--- (Booty Bay / Gadgetzan / Everlook) via NPC ID, zone map ID, and subzone fallback.
--- Note: We intentionally do NOT rely on UnitFactionGroup("npc"), because Faction Goblin
--- auctioneers like Auctioneer Grimful in Orgrimmar can return nil/Neutral faction!
function Core:DetectNeutralAH()
    -- 1. Direct Neutral Goblin Auctioneer NPC Creature ID check (100% locale-independent)
    if UnitGUID then
        local guid = UnitGUID("npc")
        if type(guid) == "string" and guid ~= "" then
            local npcID = tonumber(guid:match("Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
                or tonumber(select(6, strsplit("-", guid)))
            if npcID and self.NEUTRAL_AH_NPC_IDS[npcID] then
                self.isNeutralAH = true
                return true
            end
        end
    end

    -- 2. Zone Map ID check (only Stranglethorn / Tanaris / Winterspring host Neutral AHs;
    --    no Faction capital city is in NEUTRAL_AH_MAP_IDS)
    if C_Map and C_Map.GetBestMapForUnit then
        local mapID = C_Map.GetBestMapForUnit("player")
        if mapID and self.NEUTRAL_AH_MAP_IDS[mapID] then
            self.isNeutralAH = true
            return true
        end
    end

    -- 3. Subzone fallback (safety net if C_Map returns nil on an older/custom client)
    if GetSubZoneText then
        local sub = GetSubZoneText()
        if type(sub) == "string" and self.NEUTRAL_AH_SUBZONES[sub:lower()] then
            self.isNeutralAH = true
            return true
        end
    end

    self.isNeutralAH = false
    return false
end

--- Returns true when the player is currently interacting with a Neutral Auction House.
function Core:IsNeutralAH()
    if not self:IsAHOpen() then
        return false
    end
    return self.isNeutralAH and true or false
end

--- Ensures SavedVariables DB (account + per-character) is initialized even if invoked early.
function Core:EnsureDB()
    if not self.db or not self.charDB then
        self:InitDB()
    end
    return self.db
end

--- Ensures per-character SavedVariables DB (SalvageSniperCharDB) is initialized.
function Core:EnsureCharDB()
    if not self.charDB then
        self:InitDB()
    end
    return self.charDB
end

--- Returns the current player's display name (without realm).
function Core:GetCharacterName()
    local name = UnitName and UnitName("player") or nil
    if name and name ~= "" and name ~= "Unknown" then
        return name
    end
    return Tr("Perso", "Char")
end

--- Returns a stable "Name-Realm" key for the current character.
function Core:GetCharacterKey()
    local name = self:GetCharacterName()
    local realm = (GetRealmName and GetRealmName()) or ""
    if realm ~= "" then
        return name .. "-" .. realm
    end
    return name
end

--- Safe cross-client check (WoW Forever 12.x + Classic Era) for whether this character knows Disenchant (Enchanting).
function Core:PlayerKnowsDisenchant()
    local DE_SPELL_ID = 13262
    if C_SpellBook then
        if type(C_SpellBook.IsSpellKnown) == "function" then
            local ok, known = pcall(C_SpellBook.IsSpellKnown, DE_SPELL_ID)
            if ok and known then
                return true
            end
        end
        if type(C_SpellBook.IsSpellInSpellBook) == "function" then
            local ok, known = pcall(C_SpellBook.IsSpellInSpellBook, DE_SPELL_ID)
            if ok and known then
                return true
            end
        end
    end
    if type(IsPlayerSpell) == "function" then
        local ok, known = pcall(IsPlayerSpell, DE_SPELL_ID)
        if ok and known then
            return true
        end
    end
    if type(IsSpellKnown) == "function" then
        local ok, known = pcall(IsSpellKnown, DE_SPELL_ID)
        if ok and known then
            return true
        end
    end
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local p1, p2 = GetProfessions()
        for _, profIdx in ipairs({ p1, p2 }) do
            if profIdx then
                local ok, _, _, _, _, _, _, skillLine = pcall(GetProfessionInfo, profIdx)
                if ok and skillLine == 333 then -- Enchanting
                    return true
                end
            end
        end
    end
    return false
end

local PREFIX = "|cffA3E635[SalvageSniper]|r "
local DEBUG_PREFIX = "|cff60A5FA[SS Debug]|r "

-- ============================================================================
-- Chat & Debug Output
-- ============================================================================
function Core:Print(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
    end
end

function Core:Debug(msg)
    if self.db and self.db.settings and self.db.settings.debugMode then
        if DEFAULT_CHAT_FRAME then
            DEFAULT_CHAT_FRAME:AddMessage(DEBUG_PREFIX .. tostring(msg))
        end
    end
end

-- ============================================================================
-- SavedVariables Initialization
-- ============================================================================
function Core:InitDB()
    if type(SalvageSniperDB) ~= "table" then
        SalvageSniperDB = {}
    end

    local db = SalvageSniperDB

    if type(db.prices) ~= "table" then
        db.prices = {}
    end

    if type(db.brackets) ~= "table" then
        db.brackets = {}
    end

    -- Global margin (0%..80%, exact integer allowed, +/- steps by 5% or 1% with Shift, default 20%)
    if type(db.globalMargin) ~= "number" then
        db.globalMargin = Data.GLOBAL_MARGIN_DEFAULT
    else
        local clamped = math.floor(db.globalMargin + 0.5)
        if clamped < Data.GLOBAL_MARGIN_MIN then
            clamped = Data.GLOBAL_MARGIN_MIN
        elseif clamped > Data.GLOBAL_MARGIN_MAX then
            clamped = Data.GLOBAL_MARGIN_MAX
        end
        db.globalMargin = clamped
    end

    -- Minimum flat profit floor in silver (0 = disabled, combined with globalMargin %)
    if type(db.minProfitSilver) ~= "number" then
        db.minProfitSilver = Data.MIN_PROFIT_SILVER_DEFAULT
    else
        local clamped = math.floor(db.minProfitSilver + 0.5)
        if clamped < Data.MIN_PROFIT_SILVER_MIN then
            clamped = Data.MIN_PROFIT_SILVER_MIN
        elseif clamped > Data.MIN_PROFIT_SILVER_MAX then
            clamped = Data.MIN_PROFIT_SILVER_MAX
        end
        db.minProfitSilver = clamped
    end

    for _, bracket in ipairs(Data.BRACKETS) do
        if type(db.brackets[bracket.id]) ~= "table" then
            db.brackets[bracket.id] = {
                enabled = bracket.defaultEnabled,
            }
        else
            local cfg = db.brackets[bracket.id]
            if cfg.enabled == nil then
                cfg.enabled = bracket.defaultEnabled
            end
        end
    end

    if type(db.settings) ~= "table" then
        db.settings = {}
    end
    if db.settings.soundEnabled == nil then
        db.settings.soundEnabled = true
    end
    if db.settings.pauseOnDeal == nil then
        db.settings.pauseOnDeal = true
    end
    if db.settings.loopScan == nil then
        db.settings.loopScan = true
    end
    if db.settings.autoScanMatsOnAH == nil then
        db.settings.autoScanMatsOnAH = true
    end
    if db.settings.autoOpenOnAH == nil then
        db.settings.autoOpenOnAH = true
    end
    if db.settings.snipeWeapons == nil then
        db.settings.snipeWeapons = false
    end
    local validSnipeFilterModes = { ARMOR = true, BOTH = true, WEAPONS = true }
    if not validSnipeFilterModes[db.settings.snipeFilterMode] then
        db.settings.snipeFilterMode = db.settings.snipeWeapons and "BOTH" or "ARMOR"
    end
    db.settings.snipeWeapons = (db.settings.snipeFilterMode ~= "ARMOR")
    local validSalvagerEvModes = { ALWAYS = true, AUTO = true, OFF = true }
    if not validSalvagerEvModes[db.settings.salvagerEvMode] then
        db.settings.salvagerEvMode = "ALWAYS"
    end
    local validFeedSorts = { PROFIT = true, DISCOUNT = true, ILVL = true, BUYOUT = true, NAME = true }
    if not validFeedSorts[db.settings.feedSortBy] then
        db.settings.feedSortBy = "PROFIT"
    end
    if db.settings.feedSortDir ~= "ASC" and db.settings.feedSortDir ~= "DESC" then
        db.settings.feedSortDir = "DESC"
    end
    if db.settings.salvagerHudEnabled == nil then
        db.settings.salvagerHudEnabled = true
    end
    if db.settings.debugMode == nil then
        db.settings.debugMode = false
    end
    if db.settings.language ~= "FR" and db.settings.language ~= "EN" then
        db.settings.language = NS.Locale and NS.Locale:GetDefaultLanguage() or "FR"
    end
    if NS.Locale then
        NS.Locale:SetLanguage(db.settings.language)
    end
    if db.settings.configCollapsed == nil then
        db.settings.configCollapsed = false
    end
    if db.settings.essenceCollapsed == nil then
        db.settings.essenceCollapsed = false
    end
    local validMods = { DIRECT = true, NONE = true, CTRL = true, SHIFT = true }
    if db.settings.wheelBuyEnabled == nil then
        db.settings.wheelBuyEnabled = false
    end
    if not validMods[db.settings.wheelBuyModifier] then
        db.settings.wheelBuyModifier = "CTRL"
    end
    if db.settings.deWheelEnabled == nil then
        db.settings.deWheelEnabled = false
    end
    if not validMods[db.settings.deWheelModifier] then
        db.settings.deWheelModifier = "CTRL"
    end
    if db.settings.deIncludeWeaponsJewelry == nil then
        db.settings.deIncludeWeaponsJewelry = false
    end
    if db.settings.deIncludeRares == nil then
        db.settings.deIncludeRares = false
    end
    if db.settings.sellWheelEnabled == nil then
        db.settings.sellWheelEnabled = false
    end
    if not validMods[db.settings.sellWheelModifier] then
        db.settings.sellWheelModifier = "CTRL"
    end
    if db.settings.sellDuration ~= 1 and db.settings.sellDuration ~= 2 and db.settings.sellDuration ~= 3 then
        db.settings.sellDuration = 2 -- 24h default
    end
    if db.settings.sellStackMode ~= "MAX" and db.settings.sellStackMode ~= "5" and db.settings.sellStackMode ~= "1" then
        db.settings.sellStackMode = "MAX"
    end
    if db.undercutMode ~= "ALIGN" and db.undercutMode ~= "COPPER" and db.undercutMode ~= "SILVER" then
        db.undercutMode = "COPPER"
    end
    if type(db.undercutValue) ~= "number" or db.undercutValue < 0 then
        db.undercutValue = 1 -- -1 pc default
    end
    if db.enableTooltip == nil then
        db.enableTooltip = true
    end
    if db.enableDETooltip == nil then
        db.enableDETooltip = true
    end

    if type(db.ui) ~= "table" then
        db.ui = {
            point = "CENTER",
            relativePoint = "CENTER",
            x = 0,
            y = 40,
        }
    end

    if type(db.salvagerHUD) ~= "table" then
        db.salvagerHUD = {
            point = "TOP",
            relativePoint = "TOP",
            x = 0,
            y = -64,
        }
    end

    if type(db.minimap) ~= "table" then
        db.minimap = {
            hide = false,
            angle = 225,
        }
    else
        if db.minimap.hide == nil then
            db.minimap.hide = false
        end
        if type(db.minimap.angle) ~= "number" then
            db.minimap.angle = 225
        end
    end

    if type(db.marketPrices) ~= "table" then
        db.marketPrices = {}
    end
    if type(db.priceHistory) ~= "table" then
        db.priceHistory = {}
    end

    if db.settings.dashboardPeriod ~= "SESSION"
        and db.settings.dashboardPeriod ~= "7D"
        and db.settings.dashboardPeriod ~= "14D"
        and db.settings.dashboardPeriod ~= "30D"
        and db.settings.dashboardPeriod ~= "ALL" then
        db.settings.dashboardPeriod = "14D"
    end
    if db.settings.dashboardChartMode ~= "CUMUL"
        and db.settings.dashboardChartMode ~= "DAILY"
        and db.settings.dashboardChartMode ~= "EV_VS_REAL"
        and db.settings.dashboardChartMode ~= "MAT_PRICES" then
        db.settings.dashboardChartMode = "CUMUL"
    end
    if not (type(db.settings.dashboardMatKey) == "string" and Data.MATERIALS_BY_KEY[db.settings.dashboardMatKey]) then
        db.settings.dashboardMatKey = "greater_eternal"
    end
    if db.settings.dashboardMatView ~= "TREND" and db.settings.dashboardMatView ~= "HOURLY" then
        db.settings.dashboardMatView = "TREND"
    end
    if type(db.settings.antiBaitMinDiscount) ~= "number" or db.settings.antiBaitMinDiscount < 5 or db.settings.antiBaitMinDiscount > 60 then
        db.settings.antiBaitMinDiscount = 15
    end
    if type(db.settings.antiBaitMaxBudgetGold) ~= "number" or db.settings.antiBaitMaxBudgetGold < 1 then
        db.settings.antiBaitMaxBudgetGold = 50
    end
    if db.settings.antiBaitScope ~= "ALL" and db.settings.antiBaitScope ~= "ESS_SHARDS" and db.settings.antiBaitScope ~= "ESSENCES" then
        db.settings.antiBaitScope = "ALL"
    end

    -- Per-character SavedVariables (stats, DE session, active AH listings, profit ledger, Salvager timer)
    if type(SalvageSniperCharDB) ~= "table" then
        SalvageSniperCharDB = {}
    end
    local cdb = SalvageSniperCharDB

    if type(cdb.stats) ~= "table" then
        cdb.stats = {
            count = 0,
            spent = 0,
            evTotal = 0,
            profit = 0,
        }
    else
        cdb.stats.count = cdb.stats.count or 0
        cdb.stats.spent = cdb.stats.spent or 0
        cdb.stats.evTotal = cdb.stats.evTotal or 0
        cdb.stats.profit = cdb.stats.profit or 0
    end

    if type(cdb.salvagerExpiresAt) ~= "number" then
        cdb.salvagerExpiresAt = 0
    end

    if type(cdb.ownedAuctions) ~= "table" then
        cdb.ownedAuctions = {
            items = {},
            listings = {},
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
    end

    local nowTs = time()
    local todayKey = self:GetDateKey(nowTs)
    local dailyResetKey = self:GetDailyResetKey(nowTs)
    if type(cdb.deSession) ~= "table" then
        cdb.deSession = {
            disenchanted = 0,
            loot = {},
            expectedEV = 0,
            npcValue = 0,
            spent = 0,
            boughtCount = 0,
            matchedSpent = 0,
            matchedCount = 0,
            pendingCostByItem = {},
            startedAt = nowTs,
            lastActivityAt = nowTs,
            lastDEAt = 0,
            dateKey = todayKey,
        }
    else
        cdb.deSession.disenchanted = cdb.deSession.disenchanted or 0
        if type(cdb.deSession.loot) ~= "table" then
            cdb.deSession.loot = {}
        end
        cdb.deSession.expectedEV = cdb.deSession.expectedEV or 0
        cdb.deSession.npcValue = cdb.deSession.npcValue or 0
        cdb.deSession.spent = cdb.deSession.spent or 0
        cdb.deSession.boughtCount = cdb.deSession.boughtCount or 0
        cdb.deSession.matchedSpent = cdb.deSession.matchedSpent or 0
        cdb.deSession.matchedCount = cdb.deSession.matchedCount or 0
        -- Drop legacy bracket-only queue (which mixed expensive Weapons with cheaper Armors)
        cdb.deSession.pendingCostQueue = nil
        if type(cdb.deSession.pendingCostByItem) ~= "table" then
            cdb.deSession.pendingCostByItem = {}
        end
        cdb.deSession.startedAt = cdb.deSession.startedAt or nowTs
        cdb.deSession.lastActivityAt = cdb.deSession.lastActivityAt or cdb.deSession.startedAt or nowTs
        cdb.deSession.lastDEAt = cdb.deSession.lastDEAt or ((cdb.deSession.disenchanted > 0) and cdb.deSession.lastActivityAt or 0)
        cdb.deSession.dateKey = cdb.deSession.dateKey or self:GetDateKey(cdb.deSession.lastActivityAt)
    end

    if type(cdb.deDailySession) ~= "table" then
        local seed = (cdb.deSession.disenchanted or 0) > 0
            and (self:GetDailyResetKey(cdb.deSession.lastActivityAt or nowTs) == dailyResetKey)
        local seedLoot = {}
        if seed and type(cdb.deSession.loot) == "table" then
            for k, v in pairs(cdb.deSession.loot) do
                seedLoot[k] = v
            end
        end
        cdb.deDailySession = {
            disenchanted = seed and (cdb.deSession.disenchanted or 0) or 0,
            loot = seedLoot,
            expectedEV = seed and (cdb.deSession.expectedEV or 0) or 0,
            npcValue = seed and (cdb.deSession.npcValue or 0) or 0,
            spent = seed and (cdb.deSession.spent or 0) or 0,
            boughtCount = seed and (cdb.deSession.boughtCount or 0) or 0,
            matchedSpent = seed and (cdb.deSession.matchedSpent or 0) or 0,
            matchedCount = seed and (cdb.deSession.matchedCount or 0) or 0,
            batches = seed and 1 or 0,
            startedAt = seed and (cdb.deSession.startedAt or nowTs) or nowTs,
            lastActivityAt = seed and (cdb.deSession.lastActivityAt or nowTs) or nowTs,
            dailyKey = dailyResetKey,
        }
    else
        local ds = cdb.deDailySession
        ds.disenchanted = ds.disenchanted or 0
        if type(ds.loot) ~= "table" then
            ds.loot = {}
        end
        ds.expectedEV = ds.expectedEV or 0
        ds.npcValue = ds.npcValue or 0
        ds.spent = ds.spent or 0
        ds.boughtCount = ds.boughtCount or 0
        ds.matchedSpent = ds.matchedSpent or 0
        ds.matchedCount = ds.matchedCount or 0
        ds.batches = ds.batches or 0
        ds.startedAt = ds.startedAt or nowTs
        ds.lastActivityAt = ds.lastActivityAt or ds.startedAt or nowTs
        ds.dailyKey = ds.dailyKey or self:GetDailyResetKey(ds.lastActivityAt)
    end

    if type(cdb.history) ~= "table" then
        cdb.history = {
            days = {},
            sessionPoints = {},
            seededFromLegacy = false,
        }
    else
        if type(cdb.history.days) ~= "table" then
            cdb.history.days = {}
        end
        if type(cdb.history.sessionPoints) ~= "table" then
            cdb.history.sessionPoints = {}
        end
    end

    self.db = db
    self.charDB = cdb
    self:SeedHistoryFromLegacyIfNeeded()
end

--- One-time smart migration from legacy account-wide SalvageSniperDB fields into
--- per-character SalvageSniperCharDB. Called on PLAYER_LOGIN so spellbook checks work:
--- if legacy data contains Disenchants, only an Enchanter claims it so non-enchanter
--- alts (e.g. a Rogue) start completely clean without inheriting the Enchanter's stats.
function Core:TryMigrateLegacyCharData()
    self:EnsureDB()
    local db = self.db
    local cdb = self.charDB
    if db.legacyCharMigrated then
        return false
    end

    local legHist = type(db.history) == "table" and db.history or nil
    local legStats = type(db.stats) == "table" and db.stats or nil
    local legDE = type(db.deSession) == "table" and db.deSession or nil
    local legOwned = type(db.ownedAuctions) == "table" and db.ownedAuctions or nil

    local hasLegacyDE = false
    if legDE and (legDE.disenchanted or 0) > 0 then
        hasLegacyDE = true
    end
    if not hasLegacyDE and legHist and type(legHist.days) == "table" then
        for _, d in pairs(legHist.days) do
            if type(d) == "table" and ((d.deCount or 0) > 0 or (d.deLootNet or 0) > 0) then
                hasLegacyDE = true
                break
            end
        end
    end

    local hasAnyLegacy = hasLegacyDE
        or (legStats and ((legStats.count or 0) > 0 or (legStats.spent or 0) > 0))
        or (legOwned and (legOwned.updatedAt or 0) > 0)
        or (legHist and type(legHist.days) == "table" and next(legHist.days) ~= nil)

    if not hasAnyLegacy then
        -- Nothing to migrate; mark done and clean up legacy keys if any
        db.legacyCharMigrated = true
        db.history = nil
        db.stats = nil
        db.deSession = nil
        db.ownedAuctions = nil
        db.salvagerExpiresAt = nil
        return false
    end

    -- Wait for an Enchanter to claim legacy data that includes Disenchants
    if hasLegacyDE and not self:PlayerKnowsDisenchant() then
        return false
    end

    -- Only migrate into an empty character DB (never overwrite existing per-char progress)
    local charHasData = ((cdb.stats.count or 0) > 0)
        or ((cdb.deSession.disenchanted or 0) > 0)
        or (next(cdb.history.days) ~= nil)
    if not charHasData then
        if legStats then
            cdb.stats = legStats
        end
        if legDE then
            cdb.deSession = legDE
        end
        if legOwned then
            cdb.ownedAuctions = legOwned
        end
        if legHist then
            cdb.history = legHist
            if type(cdb.history.days) ~= "table" then cdb.history.days = {} end
            if type(cdb.history.sessionPoints) ~= "table" then cdb.history.sessionPoints = {} end
        end
        if type(db.salvagerExpiresAt) == "number" and db.salvagerExpiresAt > time() then
            cdb.salvagerExpiresAt = db.salvagerExpiresAt
        end
        self:SeedHistoryFromLegacyIfNeeded()
    end

    db.legacyCharMigrated = self:GetCharacterKey()
    db.history = nil
    db.stats = nil
    db.deSession = nil
    db.ownedAuctions = nil
    db.salvagerExpiresAt = nil
    return true
end

-- ============================================================================
-- Convenience Accessors
-- ============================================================================
function Core:GetLanguage()
    if self.db and self.db.settings and (self.db.settings.language == "FR" or self.db.settings.language == "EN") then
        return self.db.settings.language
    end
    return (NS.Locale and NS.Locale:GetLanguage()) or "FR"
end

function Core:SetLanguage(lang, silent)
    self:EnsureDB()
    local normalized = (lang == "FR" or lang == "fr" or lang == "frFR") and "FR" or "EN"
    self.db.settings.language = normalized
    if NS.Locale then
        NS.Locale:SetLanguage(normalized)
    end
    if NS.UI then
        NS.UI:ApplyLanguage()
    end
    if not silent then
        if normalized == "FR" then
            self:Print("Langue définie sur |cffA3E635Français (FR)|r.")
        else
            self:Print("Language set to |cffA3E635English (EN)|r.")
        end
    end
    return normalized
end

function Core:ToggleLanguage()
    local nextLang = (self:GetLanguage() == "FR") and "EN" or "FR"
    return self:SetLanguage(nextLang, false)
end

function Core:GetBracketConfig(bracketId)
    if not self.db or not self.db.brackets then
        return nil
    end
    return self.db.brackets[bracketId]
end

function Core:GetEnabledBrackets()
    local list = {}
    if not self.db then
        return list
    end
    for _, bracket in ipairs(Data.BRACKETS) do
        local cfg = self.db.brackets[bracket.id]
        if cfg and cfg.enabled then
            list[#list + 1] = bracket
        end
    end
    return list
end

function Core:GetGlobalMargin()
    if self.db and type(self.db.globalMargin) == "number" then
        return self.db.globalMargin
    end
    return Data.GLOBAL_MARGIN_DEFAULT
end

function Core:SetGlobalMargin(newMargin, silent)
    self:EnsureDB()
    local val = tonumber(newMargin)
    if not val then
        return false
    end
    val = math.floor(val + 0.5)
    if val < Data.GLOBAL_MARGIN_MIN then
        val = Data.GLOBAL_MARGIN_MIN
    elseif val > Data.GLOBAL_MARGIN_MAX then
        val = Data.GLOBAL_MARGIN_MAX
    end

    local prev = self.db.globalMargin
    if val == prev then
        if NS.UI then
            NS.UI:UpdateMarginControl()
        end
        return false
    end

    self.db.globalMargin = val

    if not silent and PlaySound then
        local clickSound = (SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856
        PlaySound(clickSound, "Master")
    end

    if NS.Scanner then
        NS.Scanner:OnGlobalMarginChanged()
    end
    if NS.UI then
        NS.UI:UpdateMarginControl()
        NS.UI:RefreshConfigPanel()
        NS.UI:RefreshFeed()
    end

    self:Debug(string.format("Marge globale modifiée : %d%%", val))
    return true
end

function Core:AdjustGlobalMargin(deltaSteps, stepSize)
    local current = self:GetGlobalMargin()
    local unitStep = stepSize or Data.GLOBAL_MARGIN_STEP
    local step = (deltaSteps or 0) * unitStep
    return self:SetGlobalMargin(current + step, false)
end

function Core:GetMinProfitSilver()
    if self.db and type(self.db.minProfitSilver) == "number" then
        return self.db.minProfitSilver
    end
    return Data.MIN_PROFIT_SILVER_DEFAULT
end

function Core:GetMinProfitCopper()
    return self:GetMinProfitSilver() * 100
end

function Core:SetMinProfitSilver(newSilver, silent)
    self:EnsureDB()
    local val = tonumber(newSilver)
    if not val then
        return false
    end
    val = math.floor(val + 0.5)
    if val < Data.MIN_PROFIT_SILVER_MIN then
        val = Data.MIN_PROFIT_SILVER_MIN
    elseif val > Data.MIN_PROFIT_SILVER_MAX then
        val = Data.MIN_PROFIT_SILVER_MAX
    end

    local prev = self.db.minProfitSilver
    if val == prev then
        if NS.UI and NS.UI.UpdateMinProfitControl then
            NS.UI:UpdateMinProfitControl()
        end
        return false
    end

    self.db.minProfitSilver = val

    if not silent and PlaySound then
        local clickSound = (SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856
        PlaySound(clickSound, "Master")
    end

    if NS.Scanner then
        NS.Scanner:OnGlobalMarginChanged()
    end
    if NS.UI then
        if NS.UI.UpdateMinProfitControl then
            NS.UI:UpdateMinProfitControl()
        end
        NS.UI:RefreshConfigPanel()
        NS.UI:RefreshFeed()
    end

    self:Debug(string.format("Profit minimum modifié : %ds", val))
    return true
end

function Core:AdjustMinProfitSilver(deltaSteps, stepSize)
    local current = self:GetMinProfitSilver()
    local unitStep = stepSize or Data.MIN_PROFIT_SILVER_STEP
    local step = (deltaSteps or 0) * unitStep
    return self:SetMinProfitSilver(current + step, false)
end

function Core:GetSnipeFilterMode()
    local mode = self.db and self.db.settings and self.db.settings.snipeFilterMode
    if mode == "ARMOR" or mode == "BOTH" or mode == "WEAPONS" then
        return mode
    end
    if self.db and self.db.settings and self.db.settings.snipeWeapons then
        return "BOTH"
    end
    return "ARMOR"
end

function Core:SetSnipeFilterMode(mode)
    self:EnsureDB()
    if mode ~= "ARMOR" and mode ~= "BOTH" and mode ~= "WEAPONS" then
        mode = "ARMOR"
    end
    self.db.settings.snipeFilterMode = mode
    self.db.settings.snipeWeapons = (mode ~= "ARMOR")
    if NS.UI then
        NS.UI:UpdateControls()
        NS.UI:RefreshConfigPanel()
    end
    return mode
end

function Core:CycleSnipeFilterMode()
    local cur = self:GetSnipeFilterMode()
    local nextMode = (cur == "ARMOR" and "BOTH") or (cur == "BOTH" and "WEAPONS") or "ARMOR"
    return self:SetSnipeFilterMode(nextMode)
end

function Core:GetSalvagerEVMode()
    local mode = self.db and self.db.settings and self.db.settings.salvagerEvMode
    if mode == "AUTO" or mode == "OFF" or mode == "ALWAYS" then
        return mode
    end
    return "ALWAYS"
end

function Core:OnSalvagerEVStateChanged()
    if NS.Scanner then
        NS.Scanner:OnGlobalMarginChanged()
    end
    if NS.Disenchant and NS.UI and NS.UI.isInitialized then
        NS.Disenchant:ScanBags(false)
    end
    if NS.UI then
        NS.UI:UpdateControls()
        NS.UI:RefreshConfigPanel()
        NS.UI:RefreshFeed()
    end
end

function Core:SetSalvagerEVMode(mode, silent)
    self:EnsureDB()
    local m = (type(mode) == "string") and mode:upper() or "ALWAYS"
    if m ~= "ALWAYS" and m ~= "AUTO" and m ~= "OFF" then
        return false
    end
    self.db.settings.salvagerEvMode = m
    self.lastAutoSalvagerActive = self:IsSalvagerEVEnabled()

    if not silent and PlaySound then
        local clickSound = (SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856
        PlaySound(clickSound, "Master")
    end

    self:OnSalvagerEVStateChanged()
    return true
end

function Core:CycleSalvagerEVMode()
    local cur = self:GetSalvagerEVMode()
    if cur == "ALWAYS" then
        return self:SetSalvagerEVMode("AUTO", false)
    elseif cur == "AUTO" then
        return self:SetSalvagerEVMode("OFF", false)
    else
        return self:SetSalvagerEVMode("ALWAYS", false)
    end
end

function Core:GetBracketMetrics(bracketId, isWeapon)
    if not self.db then
        return nil, nil, {}, false
    end
    local margin = self:GetGlobalMargin()
    local minProfitCopper = self:GetMinProfitCopper()
    local useSalvager = self:IsSalvagerEVEnabled()
    local ev, missing, isComplete = Data:CalculateBracketEV(bracketId, self.db.prices, isWeapon, useSalvager)
    local maxBuyout = Data:CalculateMaxBuyout(ev, margin, minProfitCopper)
    return ev, maxBuyout, missing, isComplete
end

--- Records a freshly scanned material unit price while maintaining a bait-resistant
--- rolling reference price (refPrice) so sudden -15%+ bait traps never poison the baseline.
--- When `verifiedMarketWall` is true (live commodity order book confirmed no bait trap), `refPrice` adapts immediately.
function Core:RecordMaterialPrice(matKey, rawPrice, nowTs, verifiedMarketWall)
    self:EnsureDB()
    local price = math.floor((tonumber(rawPrice) or 0) + 0.5)
    if not matKey or price <= 0 then
        return
    end
    local ts = nowTs or time()
    local prev = self.db.prices[matKey]
    local prevRef = (type(prev) == "table" and type(prev.refPrice) == "number" and prev.refPrice > 0) and prev.refPrice or nil
    local prevPrice = (type(prev) == "table" and type(prev.price) == "number" and prev.price > 0) and prev.price or nil
    local prevRefTs = (type(prev) == "table" and type(prev.refUpdatedAt) == "number" and prev.refUpdatedAt > 0)
        and prev.refUpdatedAt
        or (type(prev) == "table" and prev.updatedAt or 0)

    local refPrice = prevRef or prevPrice or price
    local refUpdatedAt = (prevRefTs and prevRefTs > 0) and prevRefTs or ts

    local isLikelyBait = false
    if verifiedMarketWall then
        -- Live commodity order book verified no bait trap: accept the real market wall price immediately
        refPrice = price
        refUpdatedAt = ts
    elseif refPrice > 0 then
        local ageSec = math.max(0, ts - refUpdatedAt)
        if price >= math.floor(refPrice * 0.85) then
            -- Normal market movement: smooth EMA update (or full reset if stale >= 6h)
            if ageSec >= 6 * 3600 then
                refPrice = price
                refUpdatedAt = ts
            elseif ageSec >= 60 then
                refPrice = math.floor((refPrice * 0.75) + (price * 0.25) + 0.5)
                refUpdatedAt = ts
            end
        elseif ageSec >= 4 * 3600 then
            -- Genuine sustained market drop (>= 4h old reference): adapt gradually
            refPrice = math.floor((refPrice * 0.50) + (price * 0.50) + 0.5)
            refUpdatedAt = ts
        else
            -- Sudden drop (< 85% of recent refPrice): keep refPrice intact so repeated scans during a bait don't poison it
            isLikelyBait = true
        end
    end

    self.db.prices[matKey] = {
        price = price,
        refPrice = refPrice,
        refUpdatedAt = refUpdatedAt,
        updatedAt = ts,
        available = true,
    }

    -- Record clean (non-bait, non-outlier) price point into lightweight 30-day & 24h hourly history
    -- Never pollute faction price history when at a Neutral Goblin AH
    local isExtremeSpike = (refPrice > 0 and prevRef ~= nil and price > math.floor(refPrice * 2.50))
    if not isLikelyBait and not isExtremeSpike and not self:IsNeutralAH() then
        self:RecordPriceHistoryPoint(matKey, price, ts)
    end

    -- Revoke prior manual bait confirmation if price dropped even lower
    if NS.Selling and NS.Selling.manualOverrides and prevPrice and price < prevPrice then
        NS.Selling.manualOverrides[matKey] = nil
    end
end

-- ============================================================================
-- Material Price History (30-day Hourly Buckets + 24h Clock Profile & Trend)
-- ============================================================================
local PRICE_HISTORY_RETENTION_SEC = 30 * 86400 -- 30 days
local PRICE_HISTORY_MAX_POINTS = 320           -- Cap per material (~150KB total across 22 mats)

function Core:RecordPriceHistoryPoint(matKey, price, nowTs)
    if not matKey or not price or price <= 0 then
        return
    end
    self:EnsureDB()
    if type(self.db.priceHistory) ~= "table" then
        self.db.priceHistory = {}
    end
    local h = self.db.priceHistory[matKey]
    if type(h) ~= "table" then
        h = { points = {}, byHour = {} }
        self.db.priceHistory[matKey] = h
    end
    if type(h.points) ~= "table" then
        h.points = {}
    end
    if type(h.byHour) ~= "table" then
        h.byHour = {}
    end

    local ts = nowTs or time()
    local hourEpoch = math.floor(ts / 3600) * 3600

    -- 1. Aggregate into 1 bucket per clock hour so repeated AH scans never bloat SavedVariables
    local pts = h.points
    local last = pts[#pts]
    if last and last.t == hourEpoch then
        local n = (last.n or 1) + 1
        last.p = math.floor((((last.p or price) * (n - 1)) + price) / n + 0.5)
        last.lo = math.min(last.lo or price, price)
        last.hi = math.max(last.hi or price, price)
        last.n = n
    else
        pts[#pts + 1] = {
            t = hourEpoch,
            p = price,
            lo = price,
            hi = price,
            n = 1,
        }
        -- Prune entries older than 30 days or above max cap
        local cutoff = ts - PRICE_HISTORY_RETENTION_SEC
        while #pts > PRICE_HISTORY_MAX_POINTS or (#pts > 1 and (pts[1].t or 0) < cutoff) do
            table.remove(pts, 1)
        end
    end

    -- 2. Update 24-hour clock profile (0..23 local hour) at most once per unique clock hour
    local hourOfDay = tonumber(date("%H", ts)) or 0
    local hb = h.byHour[hourOfDay]
    if type(hb) ~= "table" then
        h.byHour[hourOfDay] = {
            ema = price,
            n = 1,
            lastEpoch = hourEpoch,
        }
    elseif hb.lastEpoch == hourEpoch then
        -- Smoothly refine current hour's observation without double-counting the same day
        local curAvg = (last and last.p) or price
        if (hb.n or 1) <= 1 then
            hb.ema = curAvg
        else
            local prevEma = hb.prevEma or hb.ema or curAvg
            local alpha = (hb.n <= 4) and (1 / hb.n) or 0.25
            hb.ema = math.floor((prevEma * (1 - alpha)) + (curAvg * alpha) + 0.5)
        end
    else
        local prevEma = hb.ema or price
        local n = (hb.n or 0) + 1
        local alpha = (n <= 4) and (1 / n) or 0.25
        hb.prevEma = prevEma
        hb.ema = math.floor((prevEma * (1 - alpha)) + (price * alpha) + 0.5)
        hb.n = n
        hb.lastEpoch = hourEpoch
    end
end

--- Computes historical price series, 24h hourly profile, trend %, best hour to sell,
--- and a Sell-Now / Hold / Fair advisor for any tracked enchanting material.
function Core:GetMaterialPriceTrend(matKey, period)
    self:EnsureDB()
    local nowTs = time()
    local currentPrice = Data:GetMaterialPrice(matKey, self.db.prices)
    local h = (type(self.db.priceHistory) == "table" and type(self.db.priceHistory[matKey]) == "table") and self.db.priceHistory[matKey] or nil
    local allPts = (h and type(h.points) == "table") and h.points or {}
    local byHour = (h and type(h.byHour) == "table") and h.byHour or {}

    local windowSec = nil
    if period == "SESSION" then
        windowSec = 24 * 3600
    elseif period == "7D" then
        windowSec = 7 * 86400
    elseif period == "14D" then
        windowSec = 14 * 86400
    elseif period == "30D" then
        windowSec = 30 * 86400
    end
    local cutoff = windowSec and (nowTs - windowSec) or 0

    local series = {}
    local sumP = 0
    local minP, maxP = nil, nil
    for i = 1, #allPts do
        local pt = allPts[i]
        if pt and pt.p and pt.p > 0 and (pt.t or 0) >= cutoff then
            local lbl = (period == "SESSION") and date("%Hh", pt.t) or date("%d/%m", pt.t)
            series[#series + 1] = {
                kind = "PRICE_POINT",
                t = pt.t,
                label = lbl,
                fullLabel = date("%d/%m %H:00", pt.t),
                price = pt.p,
                lo = pt.lo or pt.p,
                hi = pt.hi or pt.p,
                samples = pt.n or 1,
            }
            sumP = sumP + pt.p
            if not minP or pt.p < minP then minP = pt.p end
            if not maxP or pt.p > maxP then maxP = pt.p end
        end
    end

    -- Fallback: if the selected short window is empty but older history exists, include all points
    if #series == 0 and #allPts > 0 then
        for i = 1, #allPts do
            local pt = allPts[i]
            if pt and pt.p and pt.p > 0 then
                series[#series + 1] = {
                    kind = "PRICE_POINT",
                    t = pt.t,
                    label = date("%d/%m", pt.t),
                    fullLabel = date("%d/%m %H:00", pt.t),
                    price = pt.p,
                    lo = pt.lo or pt.p,
                    hi = pt.hi or pt.p,
                    samples = pt.n or 1,
                }
                sumP = sumP + pt.p
                if not minP or pt.p < minP then minP = pt.p end
                if not maxP or pt.p > maxP then maxP = pt.p end
            end
        end
    end

    local sampleCount = #series
    local avgPrice = (sampleCount > 0) and math.floor((sumP / sampleCount) + 0.5) or currentPrice
    local deltaPct = nil
    if currentPrice and currentPrice > 0 and avgPrice and avgPrice > 0 and sampleCount >= 2 then
        deltaPct = ((currentPrice - avgPrice) / avgPrice) * 100
    end

    -- Momentum slope: compare recent third vs earlier two-thirds
    local slopePct = nil
    if sampleCount >= 4 then
        local splitIdx = math.max(1, math.floor(sampleCount * 0.65))
        local earlySum, earlyN, lateSum, lateN = 0, 0, 0, 0
        for i = 1, sampleCount do
            if i <= splitIdx then
                earlySum = earlySum + series[i].price
                earlyN = earlyN + 1
            else
                lateSum = lateSum + series[i].price
                lateN = lateN + 1
            end
        end
        if earlyN > 0 and lateN > 0 and earlySum > 0 then
            local earlyAvg = earlySum / earlyN
            local lateAvg = lateSum / lateN
            slopePct = ((lateAvg - earlyAvg) / earlyAvg) * 100
        end
    end

    -- Build 24-hour clock profile (00h..23h)
    local hourSeries = {}
    local hoursObserved = 0
    local hourSum = 0
    local bestHour, bestHourPrice = nil, nil
    local worstHour, worstHourPrice = nil, nil
    for hr = 0, 23 do
        local hb = byHour[hr]
        local p = (type(hb) == "table" and type(hb.ema) == "number" and hb.ema > 0) and hb.ema or nil
        local n = (type(hb) == "table" and hb.n) or 0
        if p then
            hoursObserved = hoursObserved + 1
            hourSum = hourSum + p
            if not bestHourPrice or p > bestHourPrice then
                bestHour = hr
                bestHourPrice = p
            end
            if not worstHourPrice or p < worstHourPrice then
                worstHour = hr
                worstHourPrice = p
            end
        end
        hourSeries[#hourSeries + 1] = {
            kind = "HOUR_BAR",
            hour = hr,
            label = string.format("%02dh", hr),
            fullLabel = string.format("%02d:00 - %02d:59", hr, hr),
            price = p or 0,
            hasData = (p ~= nil),
            samples = n,
        }
    end

    local hourOverallAvg = (hoursObserved > 0) and (hourSum / hoursObserved) or nil
    local bestHourDiffPct = nil
    if bestHourPrice and hourOverallAvg and hourOverallAvg > 0 and hoursObserved >= 3 then
        bestHourDiffPct = ((bestHourPrice - hourOverallAvg) / hourOverallAvg) * 100
    end

    -- Mark best & worst hours on hourSeries for chart highlighting
    for _, hs in ipairs(hourSeries) do
        hs.isBest = (hoursObserved >= 3 and bestHour ~= nil and hs.hour == bestHour)
        hs.isWorst = (hoursObserved >= 3 and worstHour ~= nil and hs.hour == worstHour and worstHour ~= bestHour)
        hs.isCurrentHour = (hs.hour == (tonumber(date("%H", nowTs)) or -1))
    end

    -- Actionable Sell / Hold / Fair advisor
    local advice = "NEED_DATA"
    local adviceText = Tr("Collecte en cours (scannez l'HV plusieurs fois)", "Gathering data (scan AH over a few hours)")
    local adviceColor = "|cff9CA3AF"
    if deltaPct ~= nil then
        if deltaPct >= 5 then
            advice = "SELL"
            adviceColor = "|cffA3E635"
            adviceText = TrF("VENDRE (+%.0f%% vs moy.)", "SELL NOW (+%.0f%% vs avg)", deltaPct)
        elseif deltaPct <= -5 then
            advice = "HOLD"
            adviceColor = "|cffF59E0B"
            if bestHour ~= nil and hoursObserved >= 3 and bestHourDiffPct and bestHourDiffPct >= 2 then
                adviceText = TrF("ATTENDRE (%.0f%% · pic %02dh)", "HOLD (%.0f%% · peak %02dh)", deltaPct, bestHour)
            else
                adviceText = TrF("ATTENDRE (%.0f%% vs moy.)", "HOLD (%.0f%% vs avg)", deltaPct)
            end
        else
            advice = "FAIR"
            adviceColor = "|cff60A5FA"
            if bestHour ~= nil and hoursObserved >= 3 and bestHourDiffPct and bestHourDiffPct >= 4 then
                adviceText = TrF("PRIX NORMAL (pic %02dh +%d%%)", "FAIR PRICE (peak %02dh +%d%%)", bestHour, math.floor(bestHourDiffPct + 0.5))
            else
                adviceText = Tr("PRIX NORMAL (dans la moyenne)", "FAIR PRICE (near average)")
            end
        end
    end

    return {
        matKey = matKey,
        currentPrice = currentPrice,
        avgPrice = avgPrice,
        minPrice = minP,
        maxPrice = maxP,
        sampleCount = sampleCount,
        deltaPct = deltaPct,
        slopePct = slopePct,
        bestHour = bestHour,
        bestHourPrice = bestHourPrice,
        bestHourDiffPct = bestHourDiffPct,
        worstHour = worstHour,
        worstHourPrice = worstHourPrice,
        hoursObserved = hoursObserved,
        advice = advice,
        adviceText = adviceText,
        adviceColor = adviceColor,
        series = series,
        hourSeries = hourSeries,
    }
end

-- ============================================================================
-- Arcane Salvager 15-Minute Auto-Timer
-- ============================================================================
local function IsSecretValue(val)
    if issecretvalue and issecretvalue(val) then
        return true
    end
    if issecrettable and type(val) == "table" and issecrettable(val) then
        return true
    end
    if canaccessvalue and not canaccessvalue(val) then
        return true
    end
    return false
end

function Core:IsSecretValue(val)
    return IsSecretValue(val)
end

--- Returns the highest equipped player bag index, including the Reagent / Profession Bag slot (bag 5)
--- on WoW Forever / Retail 12.x clients so Enchanting Bags (e.g. Enchanted Mageweave Pouch) are scanned.
function Core:GetMaxBagIndex()
    local maxBag = NUM_BAG_SLOTS or 4
    if NUM_TOTAL_EQUIPPED_BAG_SLOTS and NUM_TOTAL_EQUIPPED_BAG_SLOTS > maxBag then
        maxBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS
    end
    if NUM_REAGENTBAG_SLOTS and NUM_REAGENTBAG_SLOTS > 0 then
        local total = (NUM_BAG_SLOTS or 4) + NUM_REAGENTBAG_SLOTS
        if total > maxBag then
            maxBag = total
        end
    end
    if Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag and Enum.BagIndex.ReagentBag > maxBag then
        maxBag = Enum.BagIndex.ReagentBag
    end
    return maxBag
end

local function GetSpellNameCompat(spellID)
    if not spellID then
        return nil
    end
    if C_Spell and C_Spell.GetSpellName then
        local n = C_Spell.GetSpellName(spellID)
        if n and n ~= "" then
            return n
        end
    end
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(spellID)
        if info and info.name and info.name ~= "" then
            return info.name
        end
    end
    if GetSpellInfo then
        return GetSpellInfo(spellID)
    end
    return nil
end

local function MatchesSalvagerName(name)
    if IsSecretValue(name) or type(name) ~= "string" or name == "" then
        return false
    end
    local lower = name:lower()
    if lower:find("arcane salvager", 1, true)
        or lower:find("salvateur", 1, true)
        or lower:find("salvageur", 1, true)
        or lower:find("r\195\169cup\195\169rateur arcanique", 1, true)
        or lower:find("recuperateur arcanique", 1, true) then
        return true
    end
    return false
end

--- Checks dynamically whether a cast spellID corresponds to placing the Arcane Salvager.
function Core:IsSalvagerPlacementSpell(spellID)
    if IsSecretValue(spellID) or not spellID then
        return false
    end
    if self.SALVAGER_SPELL_IDS[spellID] then
        return true
    end

    -- Resolve the spell attached to Arcane Salvager itemID (279985) dynamically
    local itemSpellName, itemSpellID
    if C_Item and C_Item.GetItemSpell then
        itemSpellName, itemSpellID = C_Item.GetItemSpell(self.SALVAGER_ITEM_ID)
    elseif GetItemSpell then
        itemSpellName, itemSpellID = GetItemSpell(self.SALVAGER_ITEM_ID)
    end
    if itemSpellID and itemSpellID == spellID then
        self.SALVAGER_SPELL_IDS[spellID] = true
        return true
    end

    local castName = GetSpellNameCompat(spellID)
    if MatchesSalvagerName(castName) then
        self.SALVAGER_SPELL_IDS[spellID] = true
        return true
    end
    if itemSpellName and castName and itemSpellName == castName then
        self.SALVAGER_SPELL_IDS[spellID] = true
        return true
    end

    return false
end

--- Starts (or restarts) the 15-minute Arcane Salvager countdown.
function Core:StartSalvagerTimer(durationSeconds, sourceLabel)
    local cdb = self:EnsureCharDB()
    local dur = durationSeconds or self.SALVAGER_DURATION
    cdb.salvagerExpiresAt = time() + math.floor(dur + 0.5)
    self.salvagerWarnedOneMin = (dur <= 60)
    self.salvagerExpiredNotified = false

    local mins = math.floor(dur / 60)
    local secs = math.floor(dur % 60)
    self:Print(TrF(
        "Minuteur Salvateur démarré : |cffA3E635%02d:%02d|r%s",
        "Arcane Salvager timer started: |cffA3E635%02d:%02d|r%s",
        mins,
        secs,
        sourceLabel and (" (" .. sourceLabel .. ")") or ""
    ))

    if NS.UI then
        NS.UI:UpdateSalvagerTimer()
    end
    if self:GetSalvagerEVMode() == "AUTO" then
        self.lastAutoSalvagerActive = true
        self:OnSalvagerEVStateChanged()
    end
end

--- Clears/stops the Arcane Salvager timer.
function Core:ClearSalvagerTimer()
    local cdb = self:EnsureCharDB()
    cdb.salvagerExpiresAt = 0
    self.salvagerWarnedOneMin = false
    self.salvagerExpiredNotified = false
    if NS.UI then
        NS.UI:UpdateSalvagerTimer()
    end
    if self:GetSalvagerEVMode() == "AUTO" then
        self.lastAutoSalvagerActive = self:HasActiveSalvagerBuff()
        self:OnSalvagerEVStateChanged()
    end
end

--- Returns remaining seconds (> 0 if active), or 0 if inactive/expired.
function Core:GetSalvagerRemaining()
    if not self.charDB or not self.charDB.salvagerExpiresAt or self.charDB.salvagerExpiresAt <= 0 then
        return 0
    end
    local rem = self.charDB.salvagerExpiresAt - time()
    if rem <= 0 then
        return 0
    end
    return rem
end

--- Safely scans player helpful auras for an active Arcane Salvager buff (WoW 12.0 secret-safe).
--- @return boolean found, number|nil remainingSeconds
function Core:ScanPlayerSalvagerAura()
    if (InCombatLockdown and InCombatLockdown())
        or (UnitAffectingCombat and UnitAffectingCombat("player")) then
        return false, nil
    end
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
        return false, nil
    end

    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok then
                break
            end
            if not IsSecretValue(aura) then
                if not aura then
                    break
                end
                local spellId = aura.spellId
                local name = aura.name
                local expTime = aura.expirationTime
                local matched = false
                if not IsSecretValue(spellId) and spellId and self.SALVAGER_SPELL_IDS[spellId] then
                    matched = true
                elseif not IsSecretValue(name) and name and MatchesSalvagerName(name) then
                    matched = true
                end
                if matched then
                    local dur = self.SALVAGER_DURATION
                    if not IsSecretValue(expTime) and expTime and expTime > 0 then
                        local left = expTime - GetTime()
                        if left > 10 and left <= (self.SALVAGER_DURATION + 5) then
                            dur = left
                        end
                    end
                    return true, dur
                end
            end
        end
    elseif UnitBuff then
        for i = 1, 40 do
            local ok, name, _, _, _, _, expTime, _, _, _, spellId = pcall(UnitBuff, "player", i)
            if not ok then
                break
            end
            if not IsSecretValue(name) and not name then
                break
            end
            local matched = false
            if not IsSecretValue(spellId) and spellId and self.SALVAGER_SPELL_IDS[spellId] then
                matched = true
            elseif not IsSecretValue(name) and name and MatchesSalvagerName(name) then
                matched = true
            end
            if matched then
                local dur = self.SALVAGER_DURATION
                if not IsSecretValue(expTime) and expTime and expTime > 0 then
                    local left = expTime - GetTime()
                    if left > 10 and left <= (self.SALVAGER_DURATION + 5) then
                        dur = left
                    end
                end
                return true, dur
            end
        end
    end

    return false, nil
end

--- Returns true if the player currently has an active Arcane Salvager buff or 15-min timer.
function Core:HasActiveSalvagerBuff()
    if self:GetSalvagerRemaining() > 0 then
        return true
    end
    local found = self:ScanPlayerSalvagerAura()
    return found and true or false
end

--- Returns whether Arcane Salvager (+1 max bound on green dust/essence) should be included in EV calculations.
function Core:IsSalvagerEVEnabled()
    local mode = self:GetSalvagerEVMode()
    if mode == "ALWAYS" then
        return true
    elseif mode == "OFF" then
        return false
    end
    return self:HasActiveSalvagerBuff()
end

--- Checks player spells & buffs for Arcane Salvager deployment.
function Core:CheckSalvagerSpellCast(unit, spellID)
    if IsSecretValue(unit) or unit ~= "player" then
        return
    end
    if IsSecretValue(spellID) or not spellID then
        return
    end
    if self:IsSalvagerPlacementSpell(spellID) then
        self:StartSalvagerTimer(self.SALVAGER_DURATION, Tr("posé", "placed"))
        if NS.Disenchant and NS.Disenchant.OnSalvagerPlaced then
            NS.Disenchant:OnSalvagerPlaced()
        end
    end
end

--- Fallback check on player aura gain/loss (starts timer if gained, updates AUTO EV mode if changed).
function Core:CheckSalvagerAura()
    local found, dur = self:ScanPlayerSalvagerAura()
    if found and self:GetSalvagerRemaining() <= 0 then
        self:StartSalvagerTimer(dur or self.SALVAGER_DURATION, Tr("buff détecté", "buff detected"))
        if (not dur or dur >= (self.SALVAGER_DURATION - 60)) and NS.Disenchant and NS.Disenchant.OnSalvagerPlaced then
            NS.Disenchant:OnSalvagerPlaced()
        end
        return
    end
    if self:GetSalvagerEVMode() == "AUTO" then
        local active = (self:GetSalvagerRemaining() > 0) or found
        if self.lastAutoSalvagerActive ~= active then
            self.lastAutoSalvagerActive = active
            self:OnSalvagerEVStateChanged()
        end
    end
end

-- Ticker for 1-minute warning, expiry notification, and live UI update
local salvagerTicker = CreateFrame("Frame")
local salvagerAccum = 0

salvagerTicker:SetScript("OnUpdate", function(_, elapsed)
    salvagerAccum = salvagerAccum + elapsed
    if salvagerAccum < 0.5 then
        return
    end
    salvagerAccum = 0

    if not Core.charDB or not Core.charDB.salvagerExpiresAt or Core.charDB.salvagerExpiresAt <= 0 then
        return
    end

    local rem = Core.charDB.salvagerExpiresAt - time()
    if rem <= 0 then
        Core.charDB.salvagerExpiresAt = 0
        if not Core.salvagerExpiredNotified then
            Core.salvagerExpiredNotified = true
            Core:Print(Tr("|cffEF4444Votre Salvateur arcanique (15 min) vient d'expirer !|r", "|cffEF4444Your Arcane Salvager (15 min) has expired!|r"))
            if Core.db.settings and Core.db.settings.soundEnabled and PlaySound then
                PlaySound((SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master")
            end
            if Core:GetSalvagerEVMode() == "AUTO" then
                Core.lastAutoSalvagerActive = Core:HasActiveSalvagerBuff()
                Core:OnSalvagerEVStateChanged()
            end
        end
    elseif rem <= 60 and not Core.salvagerWarnedOneMin then
        Core.salvagerWarnedOneMin = true
        Core:Print(Tr("|cffF59E0BSalvateur arcanique : plus qu'1 minute restante !|r", "|cffF59E0BArcane Salvager: 1 minute remaining!|r"))
        if Core.db.settings and Core.db.settings.soundEnabled and PlaySound then
            PlaySound((SOUNDKIT and SOUNDKIT.MAP_PING) or 3175, "Master")
        end
    end

    if NS.UI then
        NS.UI:UpdateSalvagerTimer()
    end
end)

-- ============================================================================
-- Purchase Statistics (Session + Persistent All-Time)
-- ============================================================================
function Core:RecordPurchase(deal)
    if not deal then
        return
    end
    self:EnsureDB()

    local buyout = deal.buyoutPrice or 0
    local ev = deal.ev or 0
    local profit = deal.estimatedProfit or (ev - buyout)

    -- Session stats
    local s = self.sessionStats
    s.count = s.count + 1
    s.spent = s.spent + buyout
    s.evTotal = s.evTotal + ev
    s.profit = s.profit + profit

    if deal.bracketId then
        if not s.byBracket[deal.bracketId] then
            s.byBracket[deal.bracketId] = { count = 0, spent = 0, profit = 0 }
        end
        local b = s.byBracket[deal.bracketId]
        b.count = b.count + 1
        b.spent = b.spent + buyout
        b.profit = b.profit + profit
    end

    table.insert(s.recent, 1, {
        itemLink = deal.itemLink,
        itemName = deal.itemName or "Objet",
        itemLevel = deal.itemLevel or 0,
        buyoutPrice = buyout,
        estimatedProfit = profit,
        boughtAt = time(),
    })
    while #s.recent > 10 do
        table.remove(s.recent)
    end

    -- Persistent per-character lifetime stats
    local cdb = self:EnsureCharDB()
    local total = cdb.stats
    total.count = (total.count or 0) + 1
    total.spent = (total.spent or 0) + buyout
    total.evTotal = (total.evTotal or 0) + ev
    total.profit = (total.profit or 0) + profit

    -- Track material spend in active Disenchant batch & Daily (03h) session (exact itemID FIFO)
    if NS.Disenchant and NS.Disenchant.CheckSessionAutoReset then
        NS.Disenchant:CheckSessionAutoReset(true)
    end
    if type(cdb.deSession) == "table" then
        local nowTs = time()
        cdb.deSession.spent = (cdb.deSession.spent or 0) + buyout
        cdb.deSession.boughtCount = (cdb.deSession.boughtCount or 0) + 1
        cdb.deSession.lastActivityAt = nowTs
        cdb.deSession.dateKey = self:GetDateKey(nowTs)
        cdb.deSession.pendingCostQueue = nil
        if type(cdb.deSession.pendingCostByItem) ~= "table" then
            cdb.deSession.pendingCostByItem = {}
        end
        local itemID = (type(deal.itemID) == "number" and deal.itemID > 0) and deal.itemID
            or (deal.itemLink and tonumber(deal.itemLink:match("item:(%d+)")))
            or nil
        if itemID and itemID > 0 and buyout > 0 then
            if type(cdb.deSession.pendingCostByItem[itemID]) ~= "table" then
                cdb.deSession.pendingCostByItem[itemID] = {}
            end
            local q = cdb.deSession.pendingCostByItem[itemID]
            q[#q + 1] = { price = buyout, ts = nowTs }
            while #q > 200 do
                table.remove(q, 1)
            end
        end
        if type(cdb.deDailySession) == "table" then
            cdb.deDailySession.spent = (cdb.deDailySession.spent or 0) + buyout
            cdb.deDailySession.boughtCount = (cdb.deDailySession.boughtCount or 0) + 1
            cdb.deDailySession.lastActivityAt = nowTs
            cdb.deDailySession.dailyKey = self:GetDailyResetKey(nowTs)
        end
    end

    -- Record into persistent daily + session profit ledger
    self:RecordHistoryPurchase(deal)

    if NS.UI then
        NS.UI:UpdateStatsBadge()
        NS.UI:UpdateDESessionCard()
        if NS.UI.RefreshDashboard then
            NS.UI:RefreshDashboard()
        end
    end
end

function Core:ResetStats(includeAllTime)
    local cdb = self:EnsureCharDB()
    self.sessionStats = {
        count = 0,
        spent = 0,
        evTotal = 0,
        profit = 0,
        byBracket = {},
        recent = {},
    }
    self.sessionSales = {
        count = 0,
        units = 0,
        net = 0,
        byMat = {},
    }
    if includeAllTime then
        cdb.stats = {
            count = 0,
            spent = 0,
            evTotal = 0,
            profit = 0,
        }
        self:Print(TrF("Statistiques d'achats (%s : session + cumul total) réinitialisées.", "Purchase stats (%s: session + all-time) reset.", self:GetCharacterName()))
    else
        self:Print(Tr("Compteur d'achats de la session réinitialisé.", "Session purchase counter reset."))
    end
    if NS.UI then
        NS.UI:UpdateStatsBadge()
        if NS.UI.RefreshDashboard then
            NS.UI:RefreshDashboard()
        end
    end
end

function Core:PrintStatsReport()
    local cdb = self:EnsureCharDB()
    local s = self.sessionStats
    local t = cdb.stats
    self:Print(TrF(
        "Session : |cffF3F4F6%d|r objet%s | Dépensé : %s | Profit estimé : |cffA3E635%s|r",
        "Session: |cffF3F4F6%d|r item%s | Spent: %s | Est. profit: |cffA3E635%s|r",
        s.count,
        s.count > 1 and "s" or "",
        Data:FormatMoney(s.spent),
        Data:FormatMoney(s.profit, true)
    ))
    self:Print(TrF(
        "Cumul total : |cffF3F4F6%d|r objet%s | Dépensé : %s | Profit estimé : |cffA3E635%s|r",
        "All-time: |cffF3F4F6%d|r item%s | Spent: %s | Est. profit: |cffA3E635%s|r",
        t.count,
        t.count > 1 and "s" or "",
        Data:FormatMoney(t.spent),
        Data:FormatMoney(t.profit, true)
    ))
end

-- ============================================================================
-- Profit & RNG History Ledger (Daily Buckets + Live Session Curve)
-- ============================================================================
local MAX_HISTORY_DAYS = 90
local MAX_SESSION_POINTS = 100

function Core:GetDateKey(ts)
    return date("%Y-%m-%d", ts or time())
end

--- Daily reset key rolling over at 03:00 AM local time (used by the Daily DE Session).
function Core:GetDailyResetKey(ts)
    return date("%Y-%m-%d", (ts or time()) - (3 * 3600))
end

function Core:GetShortDateLabel(ts)
    return date("%d/%m", ts or time())
end

function Core:ComputeMethodProfit(boughtCount, spent, estProfit, deCount, deExpectedEV, deLootNet, deNpcValue)
    boughtCount = boughtCount or 0
    spent = spent or 0
    estProfit = estProfit or 0
    deCount = deCount or 0
    deExpectedEV = deExpectedEV or 0
    deLootNet = deLootNet or 0
    deNpcValue = deNpcValue or 0

    if boughtCount > 0 or spent > 0 then
        -- Exact both mid-batch and post-batch:
        -- estProfit + (deLootNet - deExpectedEV) == deLootNet - spent when all bought items are disenchanted.
        local luck = (deCount > 0 and deLootNet > 0) and (deLootNet - deExpectedEV) or 0
        return estProfit + luck
    elseif deCount > 0 or deLootNet > 0 then
        -- Pure farm/bag disenchanting with no sniper spend: net gain over vendor price
        return deLootNet - deNpcValue
    end
    return 0
end

function Core:EnsureHistoryDB()
    local cdb = self:EnsureCharDB()
    if type(cdb.history) ~= "table" then
        cdb.history = {
            days = {},
            sessionPoints = {},
            seededFromLegacy = true,
        }
    end
    if type(cdb.history.days) ~= "table" then
        cdb.history.days = {}
    end
    if type(cdb.history.sessionPoints) ~= "table" then
        cdb.history.sessionPoints = {}
    end
    return cdb.history
end

function Core:GetOrCreateDayHistory(ts)
    local h = self:EnsureHistoryDB()
    local nowTs = ts or time()
    local key = self:GetDateKey(nowTs)
    local day = h.days[key]
    if type(day) ~= "table" then
        day = {
            dateKey = key,
            timestamp = nowTs,
            boughtCount = 0,
            spent = 0,
            boughtEV = 0,
            estProfit = 0,
            deCount = 0,
            deExpectedEV = 0,
            deNpcValue = 0,
            deLootNet = 0,
            loot = {},
            lootVal = {},
            byBracket = {},
            salesCount = 0,
            salesUnits = 0,
            salesNet = 0,
            salesByMat = {},
        }
        h.days[key] = day
    else
        day.dateKey = key
        day.timestamp = day.timestamp or nowTs
        day.boughtCount = day.boughtCount or 0
        day.spent = day.spent or 0
        day.boughtEV = day.boughtEV or 0
        day.estProfit = day.estProfit or 0
        day.deCount = day.deCount or 0
        day.deExpectedEV = day.deExpectedEV or 0
        day.deNpcValue = day.deNpcValue or 0
        day.deLootNet = day.deLootNet or 0
        day.salesCount = day.salesCount or 0
        day.salesUnits = day.salesUnits or 0
        day.salesNet = day.salesNet or 0
        if type(day.loot) ~= "table" then day.loot = {} end
        if type(day.lootVal) ~= "table" then day.lootVal = {} end
        if type(day.byBracket) ~= "table" then day.byBracket = {} end
        if type(day.salesByMat) ~= "table" then day.salesByMat = {} end
    end
    return day
end

function Core:PruneOldHistory()
    local h = self:EnsureHistoryDB()
    local cutoffKey = self:GetDateKey(time() - (MAX_HISTORY_DAYS * 86400))
    for k in pairs(h.days) do
        if type(k) == "string" and k < cutoffKey then
            h.days[k] = nil
        end
    end
end

function Core:SeedHistoryFromLegacyIfNeeded()
    local h = self:EnsureHistoryDB()
    if h.seededFromLegacy then
        return
    end
    h.seededFromLegacy = true

    if next(h.days) ~= nil then
        return
    end

    local cdb = self:EnsureCharDB()
    local de = cdb.deSession
    local st = cdb.stats
    local hasDE = type(de) == "table" and ((de.disenchanted or 0) > 0 or (de.boughtCount or 0) > 0 or (de.spent or 0) > 0)
    local hasStats = type(st) == "table" and ((st.count or 0) > 0 or (st.spent or 0) > 0)

    if hasDE then
        local day = self:GetOrCreateDayHistory(de.startedAt or time())
        day.boughtCount = de.boughtCount or 0
        day.spent = de.spent or 0
        day.deCount = de.disenchanted or 0
        day.deExpectedEV = de.expectedEV or 0
        day.deNpcValue = de.npcValue or 0
        if type(st) == "table" and (st.count or 0) >= day.boughtCount and (st.spent or 0) >= day.spent then
            day.boughtCount = st.count or day.boughtCount
            day.spent = st.spent or day.spent
            day.boughtEV = st.evTotal or 0
            day.estProfit = st.profit or (day.boughtEV - day.spent)
        elseif day.deExpectedEV > 0 and day.spent > 0 then
            day.boughtEV = day.deExpectedEV
            day.estProfit = day.deExpectedEV - day.spent
        end
        local lootNet = 0
        if type(de.loot) == "table" then
            for matKey, qty in pairs(de.loot) do
                if qty and qty > 0 then
                    day.loot[matKey] = qty
                    local unitP = Data:GetEffectiveMaterialPrice(matKey, self.db.prices)
                        or Data:GetMaterialPrice(matKey, self.db.prices)
                        or 0
                    lootNet = lootNet + math.floor((unitP * qty * Data.AH_TAX_MULTIPLIER) + 0.5)
                end
            end
        end
        day.deLootNet = lootNet
    elseif hasStats then
        local day = self:GetOrCreateDayHistory(time())
        day.boughtCount = st.count or 0
        day.spent = st.spent or 0
        day.boughtEV = st.evTotal or 0
        day.estProfit = st.profit or (day.boughtEV - day.spent)
    end
end

function Core:AppendSessionHistoryPoint(kind, deltaProfit, deltaEV, deltaReal)
    local h = self:EnsureHistoryDB()
    local pts = h.sessionPoints
    local prev = pts[#pts]
    local nowTs = time()

    local cumProfit = (prev and prev.cumProfit or 0) + (deltaProfit or 0)
    local cumEV = (prev and prev.cumEV or 0) + (deltaEV or 0)
    local cumReal = (prev and prev.cumReal or 0) + (deltaReal or 0)
    local stepIdx = (prev and prev.stepIdx or 0) + 1

    -- Coalesce rapid-fire events occurring in the exact same second for cleaner curves
    if prev and prev.ts == nowTs and prev.kind == kind then
        prev.deltaProfit = (prev.deltaProfit or 0) + (deltaProfit or 0)
        prev.deltaEV = (prev.deltaEV or 0) + (deltaEV or 0)
        prev.deltaReal = (prev.deltaReal or 0) + (deltaReal or 0)
        prev.cumProfit = cumProfit
        prev.cumEV = cumEV
        prev.cumReal = cumReal
        prev.events = (prev.events or 1) + 1
    else
        pts[#pts + 1] = {
            ts = nowTs,
            kind = kind,
            stepIdx = stepIdx,
            events = 1,
            deltaProfit = deltaProfit or 0,
            deltaEV = deltaEV or 0,
            deltaReal = deltaReal or 0,
            cumProfit = cumProfit,
            cumEV = cumEV,
            cumReal = cumReal,
        }
        while #pts > MAX_SESSION_POINTS do
            table.remove(pts, 1)
        end
    end
end

function Core:RecordHistoryPurchase(deal)
    if not deal then
        return
    end
    local buyout = deal.buyoutPrice or 0
    local ev = deal.ev or 0
    local profit = deal.estimatedProfit or (ev - buyout)

    local day = self:GetOrCreateDayHistory(time())
    day.boughtCount = day.boughtCount + 1
    day.spent = day.spent + buyout
    day.boughtEV = day.boughtEV + ev
    day.estProfit = day.estProfit + profit

    if deal.bracketId then
        local b = day.byBracket[deal.bracketId]
        if not b then
            b = { count = 0, spent = 0, ev = 0, profit = 0 }
            day.byBracket[deal.bracketId] = b
        end
        b.count = b.count + 1
        b.spent = b.spent + buyout
        b.ev = b.ev + ev
        b.profit = b.profit + profit
    end

    self:AppendSessionHistoryPoint("BUY", profit, ev, 0)
    self:PruneOldHistory()
end

function Core:RecordHistoryDECast(evCopper, npcCopper)
    local ev = evCopper or 0
    local npc = npcCopper or 0
    local day = self:GetOrCreateDayHistory(time())
    day.deCount = day.deCount + 1
    day.deExpectedEV = day.deExpectedEV + ev
    day.deNpcValue = day.deNpcValue + npc
    -- Track pending DE cast EV so next loot delta computes accurate RNG step
    self.lastHistoryDECastEV = (self.lastHistoryDECastEV or 0) + ev
    self.lastHistoryDECastNPC = (self.lastHistoryDECastNPC or 0) + npc
    self:PruneOldHistory()
end

function Core:RecordHistoryDELoot(gainedDeltas, totalGainedNet, gainedNetByMat)
    if type(gainedDeltas) ~= "table" then
        return
    end
    local day = self:GetOrCreateDayHistory(time())
    for matKey, qty in pairs(gainedDeltas) do
        if qty and qty > 0 then
            day.loot[matKey] = (day.loot[matKey] or 0) + qty
            local matNet = (type(gainedNetByMat) == "table" and gainedNetByMat[matKey]) or nil
            if not matNet then
                local unitP = Data:GetEffectiveMaterialPrice(matKey, self.db and self.db.prices)
                    or Data:GetMaterialPrice(matKey, self.db and self.db.prices)
                    or 0
                matNet = math.floor((unitP * qty * Data.AH_TAX_MULTIPLIER) + 0.5)
            end
            if matNet and matNet > 0 then
                day.lootVal[matKey] = (day.lootVal[matKey] or 0) + matNet
            end
        end
    end
    local net = totalGainedNet or 0
    day.deLootNet = day.deLootNet + net

    local castEV = self.lastHistoryDECastEV or 0
    local castNPC = self.lastHistoryDECastNPC or 0
    self.lastHistoryDECastEV = 0
    self.lastHistoryDECastNPC = 0

    local deltaProfit
    if day.boughtCount > 0 or day.spent > 0 then
        -- Only add the RNG luck adjustment (lootNet - castEV) so we never double-count sniper estProfit
        deltaProfit = net - castEV
    else
        deltaProfit = net - castNPC
    end
    self:AppendSessionHistoryPoint("DE", deltaProfit, castEV, net)

    if NS.UI and NS.UI.RefreshDashboard then
        NS.UI:RefreshDashboard()
    end
end

-- ============================================================================
-- Real AH Sales Tracking via Mailbox Invoices (22 Enchanting Materials)
-- ============================================================================
Core.inboxSaleCache = {}
Core.sessionSales = {
    count = 0,
    units = 0,
    net = 0,
    byMat = {},
}

local function CleanItemNameForMatch(raw)
    if type(raw) ~= "string" or raw == "" then
        return nil
    end
    local s = raw:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    s = s:gsub("^%[", ""):gsub("%]$", "")
    -- Strip trailing stack suffix like " (20)" or " (x20)" or " x20"
    s = s:gsub("%s*%([xX×]?%d+%)$", "")
    s = s:gsub("%s+[xX×]%d+$", "")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then
        return nil
    end
    return s:lower()
end

--- Matches an AH mailbox invoice item name (FR/EN localized) against the 22 tracked enchanting materials.
function Core:MatchMaterialByName(rawName)
    local target = CleanItemNameForMatch(rawName)
    if not target then
        return nil
    end
    for _, mat in ipairs(Data.MATERIALS) do
        local localized = Data.GetItemInfo(mat.itemID)
        if not localized and C_Item and C_Item.GetItemNameByID then
            localized = C_Item.GetItemNameByID(mat.itemID)
        end
        if localized and CleanItemNameForMatch(localized) == target then
            return mat.key
        end
        if mat.fallbackName and CleanItemNameForMatch(mat.fallbackName) == target then
            return mat.key
        end
        local disp = Data:GetMaterialDisplayName(mat.key)
        if disp and CleanItemNameForMatch(disp) == target then
            return mat.key
        end
    end
    return nil
end

function Core:ExtractMailboxSaleEntry(mailIndex)
    if not mailIndex or not GetInboxHeaderInfo or not GetInboxInvoiceInfo then
        return nil
    end
    local _, _, _, subject, money = GetInboxHeaderInfo(mailIndex)
    if not money or money <= 0 then
        return nil
    end
    local invoiceType, itemName, _, bid, buyout, deposit, consignment, _, _, _, count = GetInboxInvoiceInfo(mailIndex)
    if invoiceType ~= "seller" then
        return nil
    end

    local matKey = self:MatchMaterialByName(itemName)
    if not matKey and type(subject) == "string" then
        local afterColon = subject:match(":%s*(.+)$")
        if afterColon then
            matKey = self:MatchMaterialByName(afterColon)
        end
    end
    if not matKey then
        return nil
    end

    local qty = (type(count) == "number" and count > 0) and count or nil
    if not qty and type(subject) == "string" then
        local parsed = subject:match("%([xX×]?(%d+)%)%s*$")
        if parsed then
            qty = tonumber(parsed)
        end
    end
    if not qty and type(itemName) == "string" then
        local parsed = itemName:match("%([xX×]?(%d+)%)%s*$")
        if parsed then
            qty = tonumber(parsed)
        end
    end
    qty = (qty and qty > 0) and math.floor(qty + 0.5) or 1

    -- Exclude refunded deposit so net matches actual AH revenue (-5% cut) 1:1
    local net
    if type(buyout) == "number" and buyout > 0 then
        net = math.max(0, math.floor((buyout - (consignment or 0)) + 0.5))
    elseif type(bid) == "number" and bid > 0 then
        net = math.max(0, math.floor((bid - (consignment or 0)) + 0.5))
    else
        net = math.max(0, math.floor((money - (deposit or 0)) + 0.5))
    end
    if net <= 0 then
        return nil
    end

    return {
        matKey = matKey,
        qty = qty,
        net = net,
        money = money,
        collected = false,
    }
end

function Core:ScanInboxSales()
    local cache = {}
    if GetInboxNumItems then
        local numItems = GetInboxNumItems() or 0
        for i = 1, numItems do
            local entry = self:ExtractMailboxSaleEntry(i)
            if entry then
                cache[i] = entry
            end
        end
    end
    self.inboxSaleCache = cache
end

function Core:ClearInboxSaleCache()
    self.inboxSaleCache = {}
end

function Core:RecordRealMaterialSale(matKey, qty, netCopper)
    if not matKey or not qty or qty <= 0 or not netCopper or netCopper <= 0 then
        return
    end
    local day = self:GetOrCreateDayHistory(time())
    day.salesCount = (day.salesCount or 0) + 1
    day.salesUnits = (day.salesUnits or 0) + qty
    day.salesNet = (day.salesNet or 0) + netCopper
    local sm = day.salesByMat[matKey]
    if type(sm) ~= "table" then
        sm = { qty = 0, net = 0 }
        day.salesByMat[matKey] = sm
    end
    sm.qty = (sm.qty or 0) + qty
    sm.net = (sm.net or 0) + netCopper

    local ss = self.sessionSales
    if type(ss) ~= "table" then
        ss = { count = 0, units = 0, net = 0, byMat = {} }
        self.sessionSales = ss
    end
    ss.count = (ss.count or 0) + 1
    ss.units = (ss.units or 0) + qty
    ss.net = (ss.net or 0) + netCopper
    local ssm = ss.byMat[matKey]
    if type(ssm) ~= "table" then
        ssm = { qty = 0, net = 0 }
        ss.byMat[matKey] = ssm
    end
    ssm.qty = (ssm.qty or 0) + qty
    ssm.net = (ssm.net or 0) + netCopper

    self:PruneOldHistory()
    self:Debug(string.format("Vente réelle encaissée : %dx %s -> %s nets", qty, matKey, Data:FormatMoneyPlain(netCopper)))

    if NS.UI and NS.UI.RefreshDashboard and NS.UI.activeTab == "DASHBOARD" then
        NS.UI:RefreshDashboard()
    end
end

function Core:OnMailMoneyTaken(mailIndex)
    if not mailIndex then
        return
    end
    local entry = self.inboxSaleCache and self.inboxSaleCache[mailIndex]
    if not entry then
        entry = self:ExtractMailboxSaleEntry(mailIndex)
        if entry then
            self.inboxSaleCache[mailIndex] = entry
        end
    end
    if not entry or entry.collected or not entry.matKey or (entry.net or 0) <= 0 then
        return
    end
    -- Mark collected immediately before recording so AutoLootMailItem + TakeInboxMoney or rapid clicks never double-count
    entry.collected = true
    self:RecordRealMaterialSale(entry.matKey, entry.qty, entry.net)
end

if hooksecurefunc then
    if TakeInboxMoney then
        hooksecurefunc("TakeInboxMoney", function(mailIndex)
            Core:OnMailMoneyTaken(mailIndex)
        end)
    end
    if AutoLootMailItem then
        hooksecurefunc("AutoLootMailItem", function(mailIndex)
            Core:OnMailMoneyTaken(mailIndex)
        end)
    end
end

--- Builds an aggregated snapshot + chronological series for the Dashboard tab.
--- @param period string "SESSION" | "7D" | "14D" | "30D" | "ALL"
function Core:GetHistorySummary(period)
    local h = self:EnsureHistoryDB()
    period = period or (self.db.settings and self.db.settings.dashboardPeriod) or "14D"

    local out = {
        period = period,
        boughtCount = 0,
        spent = 0,
        boughtEV = 0,
        estProfit = 0,
        deCount = 0,
        deExpectedEV = 0,
        deNpcValue = 0,
        deLootNet = 0,
        salesCount = 0,
        salesUnits = 0,
        salesNet = 0,
        realCashflow = 0,
        timingDelta = nil,
        timingPct = nil,
        methodProfit = 0,
        cashflowProfit = 0,
        roiPct = nil,
        luckDelta = nil,
        luckPct = nil,
        activeDays = 0,
        series = {},
        brackets = {},
        topMats = {},
    }

    local bracketMap = {}
    local matMap = {}
    local lootValMap = {}
    local salesMatMap = {}

    local function AccumulateDay(day)
        if not day then
            return
        end
        local hasActivity = ((day.boughtCount or 0) > 0) or ((day.deCount or 0) > 0) or ((day.deLootNet or 0) > 0) or ((day.salesNet or 0) > 0)
        if hasActivity then
            out.activeDays = out.activeDays + 1
        end
        out.boughtCount = out.boughtCount + (day.boughtCount or 0)
        out.spent = out.spent + (day.spent or 0)
        out.boughtEV = out.boughtEV + (day.boughtEV or 0)
        out.estProfit = out.estProfit + (day.estProfit or 0)
        out.deCount = out.deCount + (day.deCount or 0)
        out.deExpectedEV = out.deExpectedEV + (day.deExpectedEV or 0)
        out.deNpcValue = out.deNpcValue + (day.deNpcValue or 0)
        out.deLootNet = out.deLootNet + (day.deLootNet or 0)
        out.salesCount = out.salesCount + (day.salesCount or 0)
        out.salesUnits = out.salesUnits + (day.salesUnits or 0)
        out.salesNet = out.salesNet + (day.salesNet or 0)

        if type(day.byBracket) == "table" then
            for bId, b in pairs(day.byBracket) do
                local agg = bracketMap[bId]
                if not agg then
                    agg = { bracketId = bId, count = 0, spent = 0, ev = 0, profit = 0 }
                    bracketMap[bId] = agg
                end
                agg.count = agg.count + (b.count or 0)
                agg.spent = agg.spent + (b.spent or 0)
                agg.ev = agg.ev + (b.ev or 0)
                agg.profit = agg.profit + (b.profit or 0)
            end
        end

        if type(day.loot) == "table" then
            for matKey, qty in pairs(day.loot) do
                if qty and qty > 0 then
                    matMap[matKey] = (matMap[matKey] or 0) + qty
                end
            end
        end

        if type(day.lootVal) == "table" then
            for matKey, val in pairs(day.lootVal) do
                if val and val > 0 then
                    lootValMap[matKey] = (lootValMap[matKey] or 0) + val
                end
            end
        end

        if type(day.salesByMat) == "table" then
            for matKey, sm in pairs(day.salesByMat) do
                if type(sm) == "table" and (sm.qty or 0) > 0 and (sm.net or 0) > 0 then
                    local agg = salesMatMap[matKey]
                    if not agg then
                        agg = { qty = 0, net = 0 }
                        salesMatMap[matKey] = agg
                    end
                    agg.qty = agg.qty + (sm.qty or 0)
                    agg.net = agg.net + (sm.net or 0)
                end
            end
        end
    end

    if period == "SESSION" then
        -- Use this character's live session stats + active DE session
        local cdb = self:EnsureCharDB()
        local s = self.sessionStats
        local de = cdb.deSession
        local today = h.days[self:GetDateKey(time())]

        out.boughtCount = (de and de.boughtCount and de.boughtCount > 0) and de.boughtCount or (s and s.count or 0)
        out.spent = (de and de.spent and de.spent > 0) and de.spent or (s and s.spent or 0)
        if out.boughtCount > 0 then
            out.boughtEV = (s and s.evTotal and s.evTotal > 0) and s.evTotal or (today and today.boughtEV or 0)
            out.estProfit = (s and s.profit and s.count > 0) and s.profit or (today and today.estProfit or 0)
        end
        out.deCount = (de and de.disenchanted) or 0
        out.deExpectedEV = (de and de.expectedEV) or 0
        out.deNpcValue = (de and de.npcValue) or 0
        out.activeDays = (out.boughtCount > 0 or out.deCount > 0) and 1 or 0

        if type(de and de.loot) == "table" then
            local lootNet = 0
            for matKey, qty in pairs(de.loot) do
                if qty and qty > 0 then
                    matMap[matKey] = qty
                    local unitP = Data:GetEffectiveMaterialPrice(matKey, self.db.prices)
                        or Data:GetMaterialPrice(matKey, self.db.prices)
                        or 0
                    local matNet = math.floor((unitP * qty * Data.AH_TAX_MULTIPLIER) + 0.5)
                    lootNet = lootNet + matNet
                    lootValMap[matKey] = (today and type(today.lootVal) == "table" and today.lootVal[matKey]) or matNet
                end
            end
            out.deLootNet = lootNet
        end

        -- Include real AH mailbox sales collected during this session
        local ss = self.sessionSales
        if type(ss) == "table" and (ss.net or 0) > 0 then
            out.salesCount = ss.count or 0
            out.salesUnits = ss.units or 0
            out.salesNet = ss.net or 0
            if type(ss.byMat) == "table" then
                for matKey, sm in pairs(ss.byMat) do
                    if type(sm) == "table" and (sm.qty or 0) > 0 and (sm.net or 0) > 0 then
                        salesMatMap[matKey] = { qty = sm.qty, net = sm.net }
                    end
                end
            end
        end

        if s and type(s.byBracket) == "table" and next(s.byBracket) ~= nil then
            for bId, b in pairs(s.byBracket) do
                bracketMap[bId] = {
                    bracketId = bId,
                    count = b.count or 0,
                    spent = b.spent or 0,
                    ev = (b.spent or 0) + (b.profit or 0),
                    profit = b.profit or 0,
                }
            end
        elseif out.boughtCount > 0 and today and type(today.byBracket) == "table" then
            for bId, b in pairs(today.byBracket) do
                bracketMap[bId] = {
                    bracketId = bId,
                    count = b.count or 0,
                    spent = b.spent or 0,
                    ev = b.ev or 0,
                    profit = b.profit or 0,
                }
            end
        end

        -- Build intraday series from sessionPoints
        local pts = h.sessionPoints or {}
        if #pts > 0 then
            for idx, pt in ipairs(pts) do
                out.series[#out.series + 1] = {
                    label = date("%H:%M", pt.ts or time()),
                    fullLabel = string.format("#%d (%s)", idx, date("%H:%M:%S", pt.ts or time())),
                    kind = pt.kind,
                    profit = pt.deltaProfit or 0,
                    cumProfit = pt.cumProfit or 0,
                    ev = pt.deltaEV or 0,
                    real = pt.deltaReal or 0,
                    cumEV = pt.cumEV or 0,
                    cumReal = pt.cumReal or 0,
                    events = pt.events or 1,
                }
            end
        elseif out.boughtCount > 0 or out.deCount > 0 then
            local mp = self:ComputeMethodProfit(out.boughtCount, out.spent, out.estProfit, out.deCount, out.deExpectedEV, out.deLootNet, out.deNpcValue)
            out.series[1] = {
                label = Tr("Auj.", "Today"),
                fullLabel = self:GetDateKey(time()),
                kind = "SUMMARY",
                profit = mp,
                cumProfit = mp,
                ev = out.deExpectedEV > 0 and out.deExpectedEV or out.boughtEV,
                real = out.deLootNet,
                cumEV = out.deExpectedEV > 0 and out.deExpectedEV or out.boughtEV,
                cumReal = out.deLootNet,
                boughtCount = out.boughtCount,
                deCount = out.deCount,
                spent = out.spent,
            }
        end
    else
        -- Multi-day window ("7D", "14D", "30D", "ALL")
        local dayKeys = {}
        if period == "ALL" then
            for k in pairs(h.days) do
                dayKeys[#dayKeys + 1] = k
            end
            table.sort(dayKeys)
            -- Cap visual bars to last 30 recorded days while totals still aggregate all days
            local runningProfit = 0
            local runningEV = 0
            local runningReal = 0
            local startVisual = math.max(1, #dayKeys - 29)
            for idx, k in ipairs(dayKeys) do
                local d = h.days[k]
                AccumulateDay(d)
                local dp = self:ComputeMethodProfit(d.boughtCount, d.spent, d.estProfit, d.deCount, d.deExpectedEV, d.deLootNet, d.deNpcValue)
                local dev = (d.deExpectedEV and d.deExpectedEV > 0) and d.deExpectedEV or (d.boughtEV or 0)
                local dreal = d.deLootNet or 0
                runningProfit = runningProfit + dp
                runningEV = runningEV + dev
                runningReal = runningReal + dreal
                if idx >= startVisual then
                    local shortLbl = k:sub(9, 10) .. "/" .. k:sub(6, 7)
                    out.series[#out.series + 1] = {
                        label = shortLbl,
                        fullLabel = k,
                        profit = dp,
                        cumProfit = runningProfit,
                        ev = dev,
                        real = dreal,
                        cumEV = runningEV,
                        cumReal = runningReal,
                        spent = d.spent or 0,
                        boughtCount = d.boughtCount or 0,
                        deCount = d.deCount or 0,
                        deExpectedEV = d.deExpectedEV or 0,
                        deLootNet = d.deLootNet or 0,
                        estProfit = d.estProfit or 0,
                        salesNet = d.salesNet or 0,
                        salesUnits = d.salesUnits or 0,
                    }
                end
            end
        else
            local numDays = (period == "7D" and 7) or (period == "30D" and 30) or 14
            local nowTs = time()
            local runningProfit = 0
            local runningEV = 0
            local runningReal = 0
            for offset = numDays - 1, 0, -1 do
                local ts = nowTs - (offset * 86400)
                local k = self:GetDateKey(ts)
                local d = h.days[k]
                if d then
                    AccumulateDay(d)
                end
                local dp = d and self:ComputeMethodProfit(d.boughtCount, d.spent, d.estProfit, d.deCount, d.deExpectedEV, d.deLootNet, d.deNpcValue) or 0
                local dev = d and (((d.deExpectedEV or 0) > 0 and d.deExpectedEV) or (d.boughtEV or 0)) or 0
                local dreal = d and (d.deLootNet or 0) or 0
                runningProfit = runningProfit + dp
                runningEV = runningEV + dev
                runningReal = runningReal + dreal
                out.series[#out.series + 1] = {
                    label = self:GetShortDateLabel(ts),
                    fullLabel = k,
                    profit = dp,
                    cumProfit = runningProfit,
                    ev = dev,
                    real = dreal,
                    cumEV = runningEV,
                    cumReal = runningReal,
                    spent = d and (d.spent or 0) or 0,
                    boughtCount = d and (d.boughtCount or 0) or 0,
                    deCount = d and (d.deCount or 0) or 0,
                    deExpectedEV = d and (d.deExpectedEV or 0) or 0,
                    deLootNet = d and (d.deLootNet or 0) or 0,
                    estProfit = d and (d.estProfit or 0) or 0,
                    salesNet = d and (d.salesNet or 0) or 0,
                    salesUnits = d and (d.salesUnits or 0) or 0,
                }
            end
        end
    end

    out.methodProfit = self:ComputeMethodProfit(
        out.boughtCount, out.spent, out.estProfit,
        out.deCount, out.deExpectedEV, out.deLootNet, out.deNpcValue
    )
    out.cashflowProfit = out.deLootNet - out.spent
    out.realCashflow = out.salesNet - out.spent
    if out.spent > 0 then
        out.roiPct = (out.methodProfit / out.spent) * 100
    end
    if out.deExpectedEV > 0 and out.deLootNet > 0 then
        out.luckDelta = out.deLootNet - out.deExpectedEV
        out.luckPct = (out.luckDelta / out.deExpectedEV) * 100
    end

    -- Build sorted bracket profitability array
    for bId, agg in pairs(bracketMap) do
        local def = Data.BRACKETS_BY_ID[bId]
        local marginPct = (agg.ev > 0) and ((agg.profit / agg.ev) * 100) or 0
        out.brackets[#out.brackets + 1] = {
            bracketId = bId,
            label = def and def.label or bId,
            count = agg.count,
            spent = agg.spent,
            ev = agg.ev,
            profit = agg.profit,
            marginPct = marginPct,
        }
    end
    table.sort(out.brackets, function(a, b)
        if a.profit ~= b.profit then
            return a.profit > b.profit
        end
        return a.count > b.count
    end)

    -- Build sorted top looted materials array + compute real-sale timing bonus vs DE-time valuation
    local totalMatNet = 0
    local timingBaselineTotal = 0
    local timingActualTotal = 0
    for matKey, sm in pairs(salesMatMap) do
        if sm.qty > 0 and sm.net > 0 then
            local deQty = matMap[matKey] or 0
            local deVal = lootValMap[matKey] or 0
            if deQty > 0 and deVal > 0 then
                local deUnitNet = deVal / deQty
                timingBaselineTotal = timingBaselineTotal + math.floor((deUnitNet * sm.qty) + 0.5)
                timingActualTotal = timingActualTotal + sm.net
            end
        end
    end
    if timingBaselineTotal > 0 and timingActualTotal > 0 then
        out.timingDelta = timingActualTotal - timingBaselineTotal
        out.timingPct = (out.timingDelta / timingBaselineTotal) * 100
    end

    for matKey, qty in pairs(matMap) do
        local mat = Data.MATERIALS_BY_KEY[matKey]
        if mat and qty > 0 then
            local unitP = Data:GetEffectiveMaterialPrice(matKey, self.db.prices)
                or Data:GetMaterialPrice(matKey, self.db.prices)
                or 0
            local netVal = math.floor((unitP * qty * Data.AH_TAX_MULTIPLIER) + 0.5)
            totalMatNet = totalMatNet + netVal
            local tex = select(5, Data.GetItemInfoInstant(mat.itemID))
            local sm = salesMatMap[matKey]
            local soldQty = (sm and sm.qty) or 0
            local soldNet = (sm and sm.net) or 0
            local soldUnitNet = (soldQty > 0) and math.floor((soldNet / soldQty) + 0.5) or nil
            local deVal = lootValMap[matKey] or 0
            local deUnitNet = (deVal > 0 and qty > 0) and math.floor((deVal / qty) + 0.5) or nil
            local matTimingDelta, matTimingPct = nil, nil
            if soldQty > 0 and soldNet > 0 and deUnitNet and deUnitNet > 0 then
                local expectedSold = math.floor(((deVal / qty) * soldQty) + 0.5)
                if expectedSold > 0 then
                    matTimingDelta = soldNet - expectedSold
                    matTimingPct = (matTimingDelta / expectedSold) * 100
                end
            end
            out.topMats[#out.topMats + 1] = {
                matKey = matKey,
                itemID = mat.itemID,
                name = Data:GetMaterialDisplayName(matKey),
                texture = tex,
                qty = qty,
                unitPrice = unitP,
                netValue = netVal,
                sharePct = 0,
                soldQty = soldQty,
                soldNet = soldNet,
                soldUnitNet = soldUnitNet,
                deUnitNet = deUnitNet,
                timingDelta = matTimingDelta,
                timingPct = matTimingPct,
            }
        end
    end
    for _, m in ipairs(out.topMats) do
        m.sharePct = (totalMatNet > 0) and ((m.netValue / totalMatNet) * 100) or 0
    end
    table.sort(out.topMats, function(a, b)
        if a.netValue ~= b.netValue then
            return a.netValue > b.netValue
        end
        return a.qty > b.qty
    end)

    return out
end

function Core:ResetHistory(clearAllDays)
    local cdb = self:EnsureCharDB()
    local h = self:EnsureHistoryDB()
    h.sessionPoints = {}
    self.lastHistoryDECastEV = 0
    self.lastHistoryDECastNPC = 0

    -- Always clear active session counters & DE session so "Session" view resets cleanly to 0
    self.sessionStats = {
        count = 0,
        spent = 0,
        evTotal = 0,
        profit = 0,
        byBracket = {},
        recent = {},
    }
    self.sessionSales = {
        count = 0,
        units = 0,
        net = 0,
        byMat = {},
    }
    local existingByItem = (type(cdb.deSession) == "table" and type(cdb.deSession.pendingCostByItem) == "table" and not clearAllDays)
        and cdb.deSession.pendingCostByItem or {}
    local resetNow = time()
    cdb.deSession = {
        disenchanted = 0,
        loot = {},
        expectedEV = 0,
        npcValue = 0,
        spent = 0,
        boughtCount = 0,
        matchedSpent = 0,
        matchedCount = 0,
        pendingCostByItem = existingByItem,
        startedAt = resetNow,
        lastActivityAt = resetNow,
        lastDEAt = 0,
        dateKey = self:GetDateKey(resetNow),
    }
    if clearAllDays then
        cdb.deDailySession = {
            disenchanted = 0,
            loot = {},
            expectedEV = 0,
            npcValue = 0,
            spent = 0,
            boughtCount = 0,
            matchedSpent = 0,
            matchedCount = 0,
            batches = 0,
            startedAt = resetNow,
            lastActivityAt = resetNow,
            dailyKey = self:GetDailyResetKey(resetNow),
        }
    end
    if NS.Disenchant then
        NS.Disenchant.sessionDisenchanted = 0
        NS.Disenchant.activeDEItem = nil
        NS.Disenchant.deLootWindowUntil = 0
    end

    local charName = self:GetCharacterName()
    if clearAllDays then
        h.days = {}
        cdb.stats = {
            count = 0,
            spent = 0,
            evTotal = 0,
            profit = 0,
        }
        self:Print(TrF(
            "Historique complet réinitialisé pour |cffA3E635%s|r (session + tous les jours + cumul).",
            "Full profit history reset for |cffA3E635%s|r (session + all days + lifetime).",
            charName
        ))
    else
        self:Print(TrF(
            "Session en cours réinitialisée pour |cffA3E635%s|r (historique journalier conservé — |cffF59E0BShift + Clic|r pour tout effacer).",
            "Current session reset for |cffA3E635%s|r (daily history preserved — |cffF59E0BShift + Click|r to clear all).",
            charName
        ))
    end

    if NS.UI then
        NS.UI:UpdateStatsBadge()
        NS.UI:UpdateDEStatus()
        NS.UI:UpdateDESessionCard()
        if NS.UI.RefreshDashboard then
            NS.UI:RefreshDashboard()
        end
    end
end

-- ============================================================================
-- Debug Report (/ss debug)
-- ============================================================================
function Core:PrintDebugReport()
    if not self.db then
        return
    end

    self:Print(string.format("=== Rapport Debug : Prix des %d Composants ===", #Data.MATERIALS))
    for _, mat in ipairs(Data.MATERIALS) do
        local entry = self.db.prices[mat.key]
        local displayName = Data:GetMaterialDisplayName(mat.key)
        if entry and entry.price and entry.price > 0 then
            local statusTag = (entry.available == false) and " |cffF59E0B(dernier connu, absent HV)|r" or ""
            local tsText = entry.updatedAt and (" [" .. Data:FormatTimestamp(entry.updatedAt) .. "]") or ""
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "  |cff9CA3AF[%d]|r %s : %s%s%s",
                mat.itemID,
                displayName,
                Data:FormatMoney(entry.price),
                tsText,
                statusTag
            ))
        else
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "  |cff9CA3AF[%d]|r %s : |cffEF4444Non scanné|r",
                mat.itemID,
                displayName
            ))
        end
    end

    self:Print("=== Arbitrage d'Essences (net -5% HV) ===")
    for _, pair in ipairs(Data.ESSENCE_PAIRS) do
        local arb = Data:CalculateEssenceArbitrage(pair, self.db.prices)
        if arb.action == "COMBINE" or arb.action == "SPLIT" then
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "  %s : |cffA3E635%s|r %s |cff86EFAC(+%.0f%%)|r  |cff9CA3AF(Sup: %s | 3xInf: %s)|r",
                pair.label,
                arb.recommendation,
                Data:FormatMoney(arb.netGain, true),
                arb.gainPct,
                Data:FormatMoney(arb.greaterPrice),
                Data:FormatMoney(arb.threeLesser)
            ))
        elseif arb.action == "EQUAL" then
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "  %s : |cff9CA3AFÉquivalent|r  (Sup: %s | 3xInf: %s)",
                pair.label,
                Data:FormatMoney(arb.greaterPrice),
                Data:FormatMoney(arb.threeLesser)
            ))
        else
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "  %s : |cff6B7280Non scanné|r",
                pair.label
            ))
        end
    end

    local globalMargin = self:GetGlobalMargin()
    self:Print(string.format("=== EV Calculées (Arcane Salvager, marge globale %d%%, -5%% HV) ===", globalMargin))
    for _, bracket in ipairs(Data.BRACKETS) do
        local cfg = self.db.brackets[bracket.id]
        local ev, maxBuyout, missing, isComplete = self:GetBracketMetrics(bracket.id)
        local activeTag = (cfg and cfg.enabled) and "|cffA3E635[ON]|r" or "|cff6B7280[OFF]|r"
        local missingNote = ""
        if not isComplete and #missing > 0 then
            missingNote = " |cffF59E0B(manquant: " .. table.concat(missing, ", ") .. ")|r"
        end
        DEFAULT_CHAT_FRAME:AddMessage(string.format(
            "  %s ilvl %s (niv.%d-%d) | EV: %s | Marge: %d%% | Max: %s%s",
            activeTag,
            bracket.label,
            bracket.minReqLevel,
            bracket.maxReqLevel,
            Data:FormatMoney(ev),
            globalMargin,
            Data:FormatMoney(maxBuyout),
            missingNote
        ))
    end
end

-- ============================================================================
-- Sound Alert
-- ============================================================================
function Core:PlayDealAlert()
    if not self.db or not self.db.settings.soundEnabled then
        return
    end
    local soundID = (SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960
    if PlaySound then
        PlaySound(soundID, "Master")
    end
end

-- ============================================================================
-- Slash Commands (/ss, /salvagesniper)
-- ============================================================================
function Core:HandleSlashCommand(input)
    self:EnsureDB()
    local msg = strtrim and strtrim(input or "") or (input or ""):gsub("^%s*(.-)%s*$", "%1")
    local cmd, arg = msg:match("^(%S+)%s*(.-)$")
    cmd = cmd and cmd:lower() or ""
    arg = arg and arg:lower() or ""

    if cmd == "" then
        if NS.UI then
            NS.UI:Toggle()
        end
    elseif cmd == "de" or cmd == "disenchant" then
        if NS.UI then
            NS.UI:ShowTab("DISENCHANT")
        end
    elseif cmd == "sell" or cmd == "ventes" or cmd == "vente" then
        if NS.UI then
            NS.UI:ShowTab("SELLING")
        end
    elseif cmd == "convert" or cmd == "essences" or cmd == "essence" then
        if NS.UI then
            NS.UI.sellSubTab = "CONVERT"
            NS.UI:ShowTab("SELLING")
        end
    elseif cmd == "antibait" or cmd == "bait" or cmd == "appat" then
        if NS.UI then
            NS.UI:ShowTab("ANTIBAIT")
        end
    elseif cmd == "lang" or cmd == "langue" or cmd == "language" then
        if arg == "fr" or arg == "french" or arg == "frfr" then
            self:SetLanguage("FR", false)
        elseif arg == "en" or arg == "english" or arg == "enus" then
            self:SetLanguage("EN", false)
        else
            self:ToggleLanguage()
        end
    elseif cmd == "detooltip" or cmd == "dett" then
        if arg == "on" then
            self.db.enableDETooltip = true
        elseif arg == "off" then
            self.db.enableDETooltip = false
        else
            self.db.enableDETooltip = not self.db.enableDETooltip
        end
        local stateStr = self.db.enableDETooltip and Tr("|cffA3E635ACTIVÉES|r", "|cffA3E635ENABLED|r") or Tr("|cffEF4444DÉSACTIVÉES|r", "|cffEF4444DISABLED|r")
        self:Print(Tr("Infobulles EV DE (armures vertes) : ", "DE EV tooltips (green armor): ") .. stateStr)
        if NS.UI then
            NS.UI:UpdateDEControls()
        end
    elseif cmd == "tooltip" or cmd == "tt" then
        if arg == "on" then
            self.db.enableTooltip = true
        elseif arg == "off" then
            self.db.enableTooltip = false
        else
            self.db.enableTooltip = not self.db.enableTooltip
        end
        local stateStr = self.db.enableTooltip and Tr("|cffA3E635ACTIVÉES|r", "|cffA3E635ENABLED|r") or Tr("|cffEF4444DÉSACTIVÉES|r", "|cffEF4444DISABLED|r")
        self:Print(Tr("Infobulles prix HV : ", "AH price tooltips: ") .. stateStr)
        if NS.UI then
            NS.UI:UpdateSellControls()
        end
    elseif cmd == "debug" then
        if arg == "on" then
            self.db.settings.debugMode = true
        elseif arg == "off" then
            self.db.settings.debugMode = false
        else
            self.db.settings.debugMode = not self.db.settings.debugMode
        end
        local stateStr = self.db.settings.debugMode and Tr("|cffA3E635ACTIVÉ|r", "|cffA3E635ENABLED|r") or Tr("|cffEF4444DÉSACTIVÉ|r", "|cffEF4444DISABLED|r")
        self:Print(Tr("Mode debug verbeux : ", "Verbose debug mode: ") .. stateStr)
        self:PrintDebugReport()
    elseif cmd == "autoscan" or cmd == "automaj" then
        if arg == "on" then
            self.db.settings.autoScanMatsOnAH = true
        elseif arg == "off" then
            self.db.settings.autoScanMatsOnAH = false
        else
            self.db.settings.autoScanMatsOnAH = not self.db.settings.autoScanMatsOnAH
        end
        local stateStr = self.db.settings.autoScanMatsOnAH and Tr("|cffA3E635ACTIVÉE|r", "|cffA3E635ENABLED|r") or Tr("|cffEF4444DÉSACTIVÉE|r", "|cffEF4444DISABLED|r")
        self:Print(Tr("MAJ auto des composants à l'ouverture de l'HV : ", "Auto-scan materials on AH open: ") .. stateStr)
        if NS.UI then
            NS.UI:UpdateControls()
        end
    elseif cmd == "autoopen" then
        if arg == "on" then
            self.db.settings.autoOpenOnAH = true
        elseif arg == "off" then
            self.db.settings.autoOpenOnAH = false
        else
            self.db.settings.autoOpenOnAH = not self.db.settings.autoOpenOnAH
        end
        local stateStr = self.db.settings.autoOpenOnAH and Tr("|cffA3E635ACTIVÉE|r", "|cffA3E635ENABLED|r") or Tr("|cffEF4444DÉSACTIVÉE|r", "|cffEF4444DISABLED|r")
        self:Print(Tr("Ouverture auto à l'HV : ", "Auto-open on AH open: ") .. stateStr)
        if NS.UI then
            NS.UI:UpdateControls()
        end
    elseif cmd == "weapons" or cmd == "armes" then
        if arg == "armor" or arg == "armures" or arg == "off" then
            self:SetSnipeFilterMode("ARMOR")
        elseif arg == "both" or arg == "all" or arg == "on" then
            self:SetSnipeFilterMode("BOTH")
        elseif arg == "weapons" or arg == "armes" or arg == "only" then
            self:SetSnipeFilterMode("WEAPONS")
        else
            self:CycleSnipeFilterMode()
        end
        local mode = self:GetSnipeFilterMode()
        local label = (mode == "WEAPONS") and Tr("|cffF59E0BArmes seules|r", "|cffF59E0BWeapons only|r")
            or ((mode == "BOTH") and Tr("|cffA3E635Armures + Armes|r", "|cffA3E635Armor + Weapons|r")
            or Tr("|cff9CA3AFArmures seules|r", "|cff9CA3AFArmor only|r"))
        self:Print(Tr("Filtre Sniper HV : ", "AH Sniper filter: ") .. label)
    elseif cmd == "salvagermode" or cmd == "salvmode" then
        if arg == "always" or arg == "toujours" or arg == "on" then
            self:SetSalvagerEVMode("ALWAYS", false)
        elseif arg == "auto" then
            self:SetSalvagerEVMode("AUTO", false)
        elseif arg == "off" or arg == "non" or arg == "base" then
            self:SetSalvagerEVMode("OFF", false)
        else
            self:CycleSalvagerEVMode()
        end
        local m = self:GetSalvagerEVMode()
        self:Print(TrF("Mode EV Arcane Salvager : |cffA3E635%s|r", "Arcane Salvager EV mode: |cffA3E635%s|r", m))
    elseif cmd == "scan" or cmd == "compos" or cmd == "mats" then
        if NS.Scanner then
            NS.Scanner:StartMaterialScan()
        end
    elseif cmd == "start" then
        if NS.Scanner then
            NS.Scanner:StartSniper()
        end
    elseif cmd == "margin" or cmd == "marge" then
        local num = tonumber(arg)
        if num then
            self:SetGlobalMargin(num, false)
            self:Print(TrF("Marge globale réglée à |cffA3E635%d%%|r.", "Global margin set to |cffA3E635%d%%|r.", self:GetGlobalMargin()))
        else
            self:Print(TrF("Marge globale actuelle : |cffA3E635%d%%|r (usage : /ss margin 0..80).", "Current global margin: |cffA3E635%d%%|r (usage: /ss margin 0..80).", self:GetGlobalMargin()))
        end
    elseif cmd == "stop" then
        if NS.Scanner then
            NS.Scanner:StopAll(Tr("Arrêté par commande /ss stop", "Stopped via /ss stop"))
        end
    elseif cmd == "timer" or cmd == "salvateur" or cmd == "salvager" then
        if arg == "stop" or arg == "reset" or arg == "off" then
            self:ClearSalvagerTimer()
            self:Print(Tr("Minuteur Salvateur arrêté.", "Salvager timer stopped."))
        else
            self:StartSalvagerTimer(self.SALVAGER_DURATION, Tr("manuel", "manual"))
        end
    elseif cmd == "hud" or cmd == "salvagerhud" then
        if arg == "on" then
            self.db.settings.salvagerHudEnabled = true
        elseif arg == "off" then
            self.db.settings.salvagerHudEnabled = false
        else
            self.db.settings.salvagerHudEnabled = not self.db.settings.salvagerHudEnabled
        end
        local stateStr = self.db.settings.salvagerHudEnabled and Tr("|cffA3E635AFFICHÉ|r", "|cffA3E635SHOWN|r") or Tr("|cffEF4444MASQUÉ|r", "|cffEF4444HIDDEN|r")
        self:Print(Tr("Icône flottante Salvateur (haut d'écran) : ", "Floating Arcane Salvager HUD icon: ") .. stateStr)
        if NS.UI then
            NS.UI:UpdateSalvagerTimer()
        end
    elseif cmd == "stats" or cmd == "dashboard" or cmd == "bilan" or cmd == "graph" then
        if NS.UI then
            NS.UI:ShowTab("DASHBOARD")
        end
        if cmd == "stats" then
            self:PrintStatsReport()
        end
    elseif cmd == "resetstats" then
        self:ResetStats(arg == "all" or arg == "total")
    elseif cmd == "resetde" then
        if NS.Disenchant then
            NS.Disenchant:ResetSession()
        end
    elseif cmd == "guide" or cmd == "tips" or cmd == "astuces" then
        if NS.UI then
            NS.UI:ToggleHintFrame()
        end
    elseif cmd == "minimap" or cmd == "map" then
        self.db.minimap.hide = not (self.db.minimap.hide and true or false)
        if NS.UI then
            NS.UI:UpdateMinimapButtonVisibility()
        end
        local stateStr = (not self.db.minimap.hide) and Tr("|cffA3E635AFFICHÉE|r", "|cffA3E635SHOWN|r") or Tr("|cffEF4444MASQUÉE|r", "|cffEF4444HIDDEN|r")
        self:Print(Tr("Icône minicarte : ", "Minimap icon: ") .. stateStr)
    elseif cmd == "reset" then
        self.db.ui = { point = "CENTER", relativePoint = "CENTER", x = 0, y = 40 }
        self.db.salvagerHUD = { point = "TOP", relativePoint = "TOP", x = 0, y = -64 }
        self.db.minimap = { hide = false, angle = 225 }
        if NS.UI then
            NS.UI:ResetPosition()
            NS.UI:UpdateSalvagerHUDPosition()
            NS.UI:UpdateMinimapButtonPosition()
            NS.UI:UpdateMinimapButtonVisibility()
        end
        self:Print(Tr("Position des fenêtres réinitialisée.", "Window & HUD positions reset."))
    elseif cmd == "help" then
        self:Print(Tr("Commandes disponibles :", "Available commands:"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss|r — Ouvrir/fermer la fenêtre SalvageSniper", "  |cffA3E635/ss|r — Toggle SalvageSniper window"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss guide|r / |cffA3E635/ss tips|r — Ouvrir/fermer le guide & astuces (EV, RNG, lots)", "  |cffA3E635/ss guide|r / |cffA3E635/ss tips|r — Toggle the Guide & Tips popup (EV, RNG, batches)"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss minimap|r — Afficher/masquer l'icône autour de la minicarte", "  |cffA3E635/ss minimap|r — Show/hide the minimap button"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss lang [fr|en]|r — Changer la langue (Français / English)", "  |cffA3E635/ss lang [fr|en]|r — Switch language (French / English)"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss de|r — Ouvrir directement l'onglet Désenchantement", "  |cffA3E635/ss de|r — Open the Disenchant tab"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss sell|r / |cffA3E635/ss ventes|r — Ouvrir l'onglet Ventes", "  |cffA3E635/ss sell|r — Open the Selling tab"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss convert|r / |cffA3E635/ss essences|r — Ouvrir la file de conversion d'essences (molette / HV ouvert)", "  |cffA3E635/ss convert|r / |cffA3E635/ss essences|r — Open the Essence Conversion Queue (mousewheel / AH-open safe)"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss stats|r / |cffA3E635/ss bilan|r — Ouvrir le tableau de bord & graphique de profits", "  |cffA3E635/ss stats|r / |cffA3E635/ss dashboard|r — Open the Profit & RNG Dashboard tab"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss tooltip [on|off]|r — Infobulles prix HV sur les composants", "  |cffA3E635/ss tooltip [on|off]|r — Toggle AH price tooltips on materials"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss detooltip [on|off]|r — Infobulles EV DE sur les armures vertes", "  |cffA3E635/ss detooltip [on|off]|r — Toggle DE EV tooltips on green armor"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss debug [on|off]|r — Rapport prix & mode debug", "  |cffA3E635/ss debug [on|off]|r — Print price report & toggle debug logs"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss timer [reset]|r — Lancer (15:00) ou arrêter le minuteur Salvateur", "  |cffA3E635/ss timer [reset]|r — Start (15:00) or stop the Salvager timer"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss hud [on|off]|r — Afficher/masquer le gros icône minuteur Salvateur en haut de l'écran", "  |cffA3E635/ss hud [on|off]|r — Show/hide the large Arcane Salvager HUD icon at the top of the screen"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss stats|r / |cffA3E635/ss resetstats [all]|r / |cffA3E635/ss resetde|r — Statistiques", "  |cffA3E635/ss stats|r / |cffA3E635/ss resetstats [all]|r / |cffA3E635/ss resetde|r — Stats & DE session"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss scan|r / |cffA3E635/ss start|r / |cffA3E635/ss stop|r — Scanner ou sniper l'HV", "  |cffA3E635/ss scan|r / |cffA3E635/ss start|r / |cffA3E635/ss stop|r — Scan mats or run sniper"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss margin <0-80>|r — Régler la marge globale manuellement (ex: /ss margin 7)", "  |cffA3E635/ss margin <0-80>|r — Set exact global margin manually (e.g. /ss margin 7)"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss autoscan [on|off]|r — MAJ auto des prix composants à l'ouverture de l'HV", "  |cffA3E635/ss autoscan [on|off]|r — Auto-scan material prices on AH open"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss autoopen [on|off]|r — Ouvrir automatiquement SalvageSniper à l'ouverture de l'HV", "  |cffA3E635/ss autoopen [on|off]|r — Auto-open SalvageSniper when opening the AH"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss weapons [on|off]|r — Inclure armes & bijoux verts désenchantables dans le Sniper HV", "  |cffA3E635/ss weapons [on|off]|r — Include disenchantable green weapons & jewelry in AH Sniper"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss salvagermode [always|auto|off]|r — Mode calcul EV Salvateur (Toujours/Auto/Non)", "  |cffA3E635/ss salvagermode [always|auto|off]|r — Arcane Salvager EV mode (Always/Auto/Off)"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss reset|r — Réinitialiser la position de la fenêtre", "  |cffA3E635/ss reset|r — Reset window position"))
    else
        self:Print(Tr("Commande inconnue. Tapez |cffA3E635/ss help|r pour la liste des commandes.", "Unknown command. Type |cffA3E635/ss help|r for available commands."))
    end
end

SLASH_SALVAGESNIPER1 = "/ss"
SLASH_SALVAGESNIPER2 = "/salvagesniper"
SlashCmdList["SALVAGESNIPER"] = function(msg)
    Core:HandleSlashCommand(msg)
end

-- ============================================================================
-- Central Event Frame
-- ============================================================================
local eventFrame = CreateFrame("Frame")
Core.eventFrame = eventFrame

local function SafeRegisterEvent(frame, eventName)
    pcall(frame.RegisterEvent, frame, eventName)
end

local function SafeRegisterUnitEvent(frame, eventName, unit)
    if frame.RegisterUnitEvent then
        local ok = pcall(frame.RegisterUnitEvent, frame, eventName, unit)
        if ok then
            return
        end
    end
    SafeRegisterEvent(frame, eventName)
end

-- Core universal events
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_SHOW")
SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_CLOSED")
SafeRegisterEvent(eventFrame, "PLAYER_REGEN_DISABLED")
SafeRegisterEvent(eventFrame, "PLAYER_REGEN_ENABLED")
SafeRegisterEvent(eventFrame, "GET_ITEM_INFO_RECEIVED")
SafeRegisterEvent(eventFrame, "ITEM_DATA_LOAD_RESULT")
SafeRegisterEvent(eventFrame, "BAG_UPDATE_DELAYED")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_START", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_STOP", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_INTERRUPTED", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_SUCCEEDED", "player")
SafeRegisterEvent(eventFrame, "LOOT_OPENED")
SafeRegisterEvent(eventFrame, "LOOT_CLOSED")
SafeRegisterEvent(eventFrame, "MODIFIER_STATE_CHANGED")
SafeRegisterUnitEvent(eventFrame, "UNIT_AURA", "player")
SafeRegisterEvent(eventFrame, "PLAYER_MONEY")
SafeRegisterEvent(eventFrame, "CHAT_MSG_SYSTEM")
SafeRegisterEvent(eventFrame, "MAIL_SHOW")
SafeRegisterEvent(eventFrame, "MAIL_INBOX_UPDATE")
SafeRegisterEvent(eventFrame, "MAIL_CLOSED")

-- Modern C_AuctionHouse events (WoW Forever / 12.x engine)
if Core.useModernAH then
    SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
    SafeRegisterEvent(eventFrame, "COMMODITY_SEARCH_RESULTS_UPDATED")
    SafeRegisterEvent(eventFrame, "ITEM_SEARCH_RESULTS_UPDATED")
    SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    SafeRegisterEvent(eventFrame, "ITEM_KEY_ITEM_INFO_RECEIVED")
    SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_AUCTION_CREATED")
    SafeRegisterEvent(eventFrame, "OWNED_AUCTIONS_UPDATED")
    SafeRegisterEvent(eventFrame, "AUCTION_CANCELED")
    SafeRegisterEvent(eventFrame, "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION")
    SafeRegisterEvent(eventFrame, "COMMODITY_PRICE_UPDATED")
    SafeRegisterEvent(eventFrame, "COMMODITY_PRICE_UNAVAILABLE")
    SafeRegisterEvent(eventFrame, "COMMODITY_PURCHASE_SUCCEEDED")
    SafeRegisterEvent(eventFrame, "COMMODITY_PURCHASE_FAILED")
else
    -- Legacy Classic Era AH events
    SafeRegisterEvent(eventFrame, "AUCTION_ITEM_LIST_UPDATE")
    SafeRegisterEvent(eventFrame, "AUCTION_OWNED_LIST_UPDATE")
end

eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
    if event == "ADDON_LOADED" then
        if arg1 == addonName then
            Core:InitDB()
            Data:PreloadMaterials()
            local apiLabel = Core.useModernAH and "C_AuctionHouse" or "Classic Legacy"
            Core:Print(TrF(
                "Chargé (%s). Tapez |cffA3E635/ss|r pour ouvrir l'interface (ou ouvrez l'HV).",
                "Loaded (%s). Type |cffA3E635/ss|r to open the UI (or open the AH).",
                apiLabel
            ))
        elseif arg1 == "Blizzard_AuctionUI" or arg1 == "Blizzard_AuctionHouseUI" then
            if NS.UI then
                NS.UI:AttachToAuctionFrame()
            end
        end
    elseif event == "PLAYER_LOGIN" then
        Core:EnsureDB()
        Core:TryMigrateLegacyCharData()
        Data:PreloadMaterials()
        if NS.Selling and NS.Selling.LoadOwnedSnapshot then
            NS.Selling:LoadOwnedSnapshot()
        end
        if NS.Disenchant and NS.Disenchant.EnsureSessionDB then
            NS.Disenchant:EnsureSessionDB()
        end
        if NS.UI then
            NS.UI:Initialize()
            if AuctionHouseFrame or AuctionFrame then
                NS.UI:AttachToAuctionFrame()
            end
        end
    elseif event == "AUCTION_HOUSE_SHOW" then
        Core:EnsureDB()
        Core.isAHOpen = true
        Core:DetectNeutralAH()
        Data:PreloadMaterials()
        if NS.UI then
            NS.UI:Initialize()
            NS.UI:AttachToAuctionFrame()
            NS.UI:OnAuctionHouseShow()
        end
        if NS.Scanner then
            NS.Scanner:OnAuctionHouseShow()
        end
        if NS.Selling then
            NS.Selling:OnAuctionHouseShow()
        end
        if _G.SalvageSniperAPI and _G.SalvageSniperAPI.FireAHStateChanged then
            _G.SalvageSniperAPI:FireAHStateChanged(true)
        end
    elseif event == "AUCTION_HOUSE_CLOSED" then
        Core.isAHOpen = false
        Core.isNeutralAH = false
        if NS.Scanner then
            NS.Scanner:OnAuctionHouseClosed()
        end
        if NS.Selling then
            NS.Selling:OnAuctionHouseClosed()
        end
        if NS.AntiBait then
            NS.AntiBait:OnAuctionHouseClosed()
        end
        if NS.UI then
            NS.UI:OnAuctionHouseClosed()
        end
        if _G.SalvageSniperAPI and _G.SalvageSniperAPI.FireAHStateChanged then
            _G.SalvageSniperAPI:FireAHStateChanged(false)
        end
    elseif event == "AUCTION_OWNED_LIST_UPDATE" or event == "AUCTION_HOUSE_AUCTION_CREATED" or event == "OWNED_AUCTIONS_UPDATED" then
        if NS.Selling then
            NS.Selling:OnAuctionPostedOrUpdated()
        end
    elseif event == "AUCTION_CANCELED" then
        if NS.Selling then
            NS.Selling:OnAuctionCanceled(arg1)
        end
    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
        if NS.Scanner then
            NS.Scanner:OnAuctionListUpdate()
        end
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
        if NS.Scanner then
            NS.Scanner:OnModernBrowseResultsUpdated(false)
        end
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        if NS.Scanner then
            NS.Scanner:OnModernBrowseResultsUpdated(true, arg1)
        end
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        if NS.Scanner then
            NS.Scanner:OnModernItemSearchUpdated(arg1)
        end
        if NS.Selling and NS.Selling.OnItemSearchResultsUpdated then
            NS.Selling:OnItemSearchResultsUpdated(arg1)
        end
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        if NS.Scanner then
            NS.Scanner:OnModernCommoditySearchUpdated(arg1)
        end
        if NS.Selling and NS.Selling.OnCommoditySearchResultsUpdated then
            NS.Selling:OnCommoditySearchResultsUpdated(arg1)
        end
        if NS.AntiBait and NS.AntiBait.OnCommoditySearchResultsUpdated then
            NS.AntiBait:OnCommoditySearchResultsUpdated(arg1)
        end
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        if NS.Scanner then
            NS.Scanner:OnModernThrottleReady()
        end
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        if NS.Scanner then
            NS.Scanner:OnModernThrottleDropped()
        end
    elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
        if NS.Scanner then
            NS.Scanner:OnModernAuctionNotification(arg1, arg2)
        end
    elseif event == "COMMODITY_PRICE_UPDATED" then
        if NS.Scanner and NS.Scanner.OnCommodityPriceUpdated then
            NS.Scanner:OnCommodityPriceUpdated(arg1, arg2)
        end
        if NS.AntiBait and NS.AntiBait.OnCommodityPriceUpdated then
            NS.AntiBait:OnCommodityPriceUpdated(arg1, arg2)
        end
    elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
        if NS.Scanner and NS.Scanner.OnCommodityPriceUnavailable then
            NS.Scanner:OnCommodityPriceUnavailable()
        end
        if NS.AntiBait and NS.AntiBait.OnCommodityPriceUnavailable then
            NS.AntiBait:OnCommodityPriceUnavailable()
        end
    elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
        if NS.Scanner and NS.Scanner.OnCommodityPurchaseSucceeded then
            NS.Scanner:OnCommodityPurchaseSucceeded()
        end
        if NS.AntiBait and NS.AntiBait.OnCommodityPurchaseSucceeded then
            NS.AntiBait:OnCommodityPurchaseSucceeded()
        end
    elseif event == "COMMODITY_PURCHASE_FAILED" then
        if NS.Scanner and NS.Scanner.OnCommodityPurchaseFailed then
            NS.Scanner:OnCommodityPurchaseFailed()
        end
        if NS.AntiBait and NS.AntiBait.OnCommodityPurchaseFailed then
            NS.AntiBait:OnCommodityPurchaseFailed()
        end
    elseif event == "CHAT_MSG_SYSTEM" then
        if NS.Scanner then
            NS.Scanner:OnSystemMessage(arg1)
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        if NS.Scanner then
            NS.Scanner:OnEnterCombat()
        end
        if NS.Disenchant then
            NS.Disenchant:OnEnterCombat()
        end
        if NS.Selling then
            NS.Selling:OnEnterCombat()
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if NS.Scanner then
            NS.Scanner:OnLeaveCombat()
        end
        if NS.Disenchant then
            NS.Disenchant:OnLeaveCombat()
        end
        if NS.Selling then
            NS.Selling:OnLeaveCombat()
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        if NS.Disenchant then
            NS.Disenchant:OnBagUpdateDelayed()
        end
        if NS.Selling then
            NS.Selling:OnBagUpdateDelayed()
        end
    elseif event == "UNIT_SPELLCAST_START" then
        if NS.Disenchant then
            NS.Disenchant:OnSpellcastStart(arg1, arg2, arg3)
        end
    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if NS.Disenchant then
            NS.Disenchant:OnSpellcastStop(arg1, arg2, arg3)
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        Core:CheckSalvagerSpellCast(arg1, arg3)
        if NS.Disenchant then
            NS.Disenchant:OnSpellcastSucceeded(arg1, arg2, arg3)
        end
    elseif event == "UNIT_AURA" then
        if not IsSecretValue(arg1) and arg1 == "player" then
            Core:CheckSalvagerAura()
        end
    elseif event == "PLAYER_MONEY" then
        if NS.UI and NS.UI.isInitialized and NS.UI.activeTab == "SELLING" then
            NS.UI:RefreshSellingList()
        end
    elseif event == "MAIL_SHOW" or event == "MAIL_INBOX_UPDATE" then
        Core:ScanInboxSales()
    elseif event == "MAIL_CLOSED" then
        Core:ClearInboxSaleCache()
    elseif event == "LOOT_OPENED" then
        if NS.Disenchant then
            NS.Disenchant:OnLootOpened()
        end
    elseif event == "LOOT_CLOSED" then
        if NS.Disenchant then
            NS.Disenchant:OnLootClosed()
        end
    elseif event == "MODIFIER_STATE_CHANGED" then
        if NS.Disenchant then
            NS.Disenchant:OnModifierStateChanged(arg1, arg2)
        end
        if NS.Selling then
            NS.Selling:OnModifierStateChanged(arg1, arg2)
        end
    elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
        if arg1 == Core.SALVAGER_ITEM_ID and NS.UI and NS.UI.RefreshSalvagerHUDIcon then
            NS.UI:RefreshSalvagerHUDIcon()
        end
        if NS.Scanner then
            NS.Scanner:OnItemInfoReceived(arg1, arg2)
        end
        if NS.Disenchant then
            NS.Disenchant:OnItemInfoReceived(arg1, arg2)
        end
        if NS.Selling then
            NS.Selling:OnItemInfoReceived(arg1, arg2)
        end
    end
end)

-- ============================================================================
-- Public Plugin Extension API (for companion mods like SalvageSniper_Gather)
-- ============================================================================
local API = {
    version = 1,
    extraScanSources = {},
    priceCallbacks = {},
    ahCallbacks = {},
}
_G.SalvageSniperAPI = API

function API:RegisterExtraScanItemIDs(sourceKey, itemIDs)
    if type(sourceKey) ~= "string" or sourceKey == "" then
        return
    end
    Core:EnsureDB()
    if type(Core.db.extraScanSources) ~= "table" then
        Core.db.extraScanSources = {}
    end
    if type(itemIDs) ~= "table" then
        self.extraScanSources[sourceKey] = nil
        Core.db.extraScanSources[sourceKey] = nil
        return
    end
    local clean = {}
    local seen = {}
    for _, id in ipairs(itemIDs) do
        local num = tonumber(id)
        if num and num > 0 and not seen[num] then
            seen[num] = true
            clean[#clean + 1] = num
        end
    end
    self.extraScanSources[sourceKey] = clean
    Core.db.extraScanSources[sourceKey] = clean
end

function API:GetExtraScanItemIDs()
    Core:EnsureDB()
    local out = {}
    local seen = {}
    local function CollectFrom(tbl)
        if type(tbl) ~= "table" then
            return
        end
        for _, list in pairs(tbl) do
            if type(list) == "table" then
                for _, id in ipairs(list) do
                    local num = tonumber(id)
                    if num and num > 0 and not seen[num] then
                        seen[num] = true
                        out[#out + 1] = num
                    end
                end
            end
        end
    end
    CollectFrom(self.extraScanSources)
    CollectFrom(Core.db and Core.db.extraScanSources)
    return out
end

function API:GetMarketPrice(itemID)
    Core:EnsureDB()
    local id = tonumber(itemID)
    if not id then
        return nil, 0, 0
    end
    local mp = Core.db and type(Core.db.marketPrices) == "table" and Core.db.marketPrices[id] or nil
    if type(mp) == "table" and type(mp.price) == "number" and mp.price > 0 then
        return mp.price, mp.updatedAt or 0, mp.totalQty or 0
    end
    local mat = Data.MATERIALS_BY_ID and Data.MATERIALS_BY_ID[id] or nil
    if mat and Core.db and type(Core.db.prices) == "table" then
        local pe = Core.db.prices[mat.key]
        if type(pe) == "table" and type(pe.price) == "number" and pe.price > 0 then
            return pe.price, pe.updatedAt or 0, 0
        end
    end
    return nil, 0, 0
end

function API:GetLastMaterialsScan()
    return (Core.db and Core.db.lastMaterialsScan) or 0
end

function API:IsAHOpen()
    return Core:IsAHOpen()
end

function API:GetMaxBagIndex()
    return Core:GetMaxBagIndex()
end

function API:GetLanguage()
    return Core:GetLanguage()
end

function API:FormatMoney(copper, showSign, showCopper)
    return Data:FormatMoney(copper, showSign, showCopper)
end

function API:FormatMoneyPlain(copper)
    return Data:FormatMoneyPlain(copper)
end

function API:FormatTimestamp(ts)
    return Data:FormatTimestamp(ts)
end

function API:TriggerMaterialScan()
    if not Core:IsAHOpen() then
        return false
    end
    if NS.Scanner and NS.Scanner.StartMaterialScan then
        NS.Scanner:StartMaterialScan()
        return true
    end
    return false
end

function API:RegisterOnPricesUpdated(sourceKey, fn)
    if type(sourceKey) == "string" and type(fn) == "function" then
        self.priceCallbacks[sourceKey] = fn
    end
end

function API:FirePricesUpdated()
    for _, fn in pairs(self.priceCallbacks) do
        pcall(fn)
    end
end

function API:RegisterOnAHStateChanged(sourceKey, fn)
    if type(sourceKey) == "string" and type(fn) == "function" then
        self.ahCallbacks[sourceKey] = fn
    end
end

function API:FireAHStateChanged(isOpen)
    for _, fn in pairs(self.ahCallbacks) do
        pcall(fn, isOpen)
    end
end
