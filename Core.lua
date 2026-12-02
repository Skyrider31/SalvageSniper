local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF
local Data = NS.Data
local Core = {}
NS.Core = Core

-- Global reference for debugging / macros if desired
_G.SalvageSniper = NS

Core.isAHOpen = false
Core.db = nil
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

--- Ensures SavedVariables DB is initialized even if invoked early.
function Core:EnsureDB()
    if not self.db then
        self:InitDB()
    end
    return self.db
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

    -- Global margin (0%..80%, step 5%, default 20%)
    if type(db.globalMargin) ~= "number" then
        db.globalMargin = Data.GLOBAL_MARGIN_DEFAULT
    else
        local snapped = math.floor((db.globalMargin / Data.GLOBAL_MARGIN_STEP) + 0.5) * Data.GLOBAL_MARGIN_STEP
        if snapped < Data.GLOBAL_MARGIN_MIN then
            snapped = Data.GLOBAL_MARGIN_MIN
        elseif snapped > Data.GLOBAL_MARGIN_MAX then
            snapped = Data.GLOBAL_MARGIN_MAX
        end
        db.globalMargin = snapped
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

    if type(db.stats) ~= "table" then
        db.stats = {
            count = 0,
            spent = 0,
            evTotal = 0,
            profit = 0,
        }
    else
        db.stats.count = db.stats.count or 0
        db.stats.spent = db.stats.spent or 0
        db.stats.evTotal = db.stats.evTotal or 0
        db.stats.profit = db.stats.profit or 0
    end

    if type(db.salvagerExpiresAt) ~= "number" then
        db.salvagerExpiresAt = 0
    end

    if type(db.marketPrices) ~= "table" then
        db.marketPrices = {}
    end

    if type(db.ownedAuctions) ~= "table" then
        db.ownedAuctions = {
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

    if type(db.deSession) ~= "table" then
        db.deSession = {
            disenchanted = 0,
            loot = {},
            expectedEV = 0,
            npcValue = 0,
            spent = 0,
            boughtCount = 0,
            startedAt = time(),
        }
    else
        db.deSession.disenchanted = db.deSession.disenchanted or 0
        if type(db.deSession.loot) ~= "table" then
            db.deSession.loot = {}
        end
        db.deSession.expectedEV = db.deSession.expectedEV or 0
        db.deSession.npcValue = db.deSession.npcValue or 0
        db.deSession.spent = db.deSession.spent or 0
        db.deSession.boughtCount = db.deSession.boughtCount or 0
        db.deSession.startedAt = db.deSession.startedAt or time()
    end

    self.db = db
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
    local val = tonumber(newMargin) or Data.GLOBAL_MARGIN_DEFAULT
    val = math.floor((val / Data.GLOBAL_MARGIN_STEP) + 0.5) * Data.GLOBAL_MARGIN_STEP
    if val < Data.GLOBAL_MARGIN_MIN then
        val = Data.GLOBAL_MARGIN_MIN
    elseif val > Data.GLOBAL_MARGIN_MAX then
        val = Data.GLOBAL_MARGIN_MAX
    end

    local prev = self.db.globalMargin
    if val == prev then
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

function Core:AdjustGlobalMargin(deltaSteps)
    local current = self:GetGlobalMargin()
    local step = (deltaSteps or 0) * Data.GLOBAL_MARGIN_STEP
    return self:SetGlobalMargin(current + step, false)
end

function Core:GetBracketMetrics(bracketId)
    if not self.db then
        return nil, nil, {}, false
    end
    local margin = self:GetGlobalMargin()
    local ev, missing, isComplete = Data:CalculateBracketEV(bracketId, self.db.prices)
    local maxBuyout = Data:CalculateMaxBuyout(ev, margin)
    return ev, maxBuyout, missing, isComplete
end

-- ============================================================================
-- Arcane Salvager 15-Minute Auto-Timer
-- ============================================================================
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
    if type(name) ~= "string" or name == "" then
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
    if not spellID then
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
    self:EnsureDB()
    local dur = durationSeconds or self.SALVAGER_DURATION
    self.db.salvagerExpiresAt = time() + math.floor(dur + 0.5)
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
end

--- Clears/stops the Arcane Salvager timer.
function Core:ClearSalvagerTimer()
    self:EnsureDB()
    self.db.salvagerExpiresAt = 0
    self.salvagerWarnedOneMin = false
    self.salvagerExpiredNotified = false
    if NS.UI then
        NS.UI:UpdateSalvagerTimer()
    end
end

--- Returns remaining seconds (> 0 if active), or 0 if inactive/expired.
function Core:GetSalvagerRemaining()
    if not self.db or not self.db.salvagerExpiresAt or self.db.salvagerExpiresAt <= 0 then
        return 0
    end
    local rem = self.db.salvagerExpiresAt - time()
    if rem <= 0 then
        return 0
    end
    return rem
end

--- Checks player spells & buffs for Arcane Salvager deployment.
function Core:CheckSalvagerSpellCast(unit, spellID)
    if unit ~= "player" then
        return
    end
    if self:IsSalvagerPlacementSpell(spellID) then
        self:StartSalvagerTimer(self.SALVAGER_DURATION, Tr("posé", "placed"))
    end
end

--- Fallback check on player aura gain (in case placed by item/aura without matching cast ID).
function Core:CheckSalvagerAura()
    if self:GetSalvagerRemaining() > 0 then
        return
    end

    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
            if not aura then
                break
            end
            if self.SALVAGER_SPELL_IDS[aura.spellId] or MatchesSalvagerName(aura.name) then
                local dur = self.SALVAGER_DURATION
                if aura.expirationTime and aura.expirationTime > 0 then
                    local left = aura.expirationTime - GetTime()
                    if left > 10 and left <= (self.SALVAGER_DURATION + 5) then
                        dur = left
                    end
                end
                self:StartSalvagerTimer(dur, Tr("buff détecté", "buff detected"))
                return
            end
        end
    elseif UnitBuff then
        for i = 1, 40 do
            local name, _, _, _, _, expTime, _, _, _, spellId = UnitBuff("player", i)
            if not name then
                break
            end
            if self.SALVAGER_SPELL_IDS[spellId] or MatchesSalvagerName(name) then
                local dur = self.SALVAGER_DURATION
                if expTime and expTime > 0 then
                    local left = expTime - GetTime()
                    if left > 10 and left <= (self.SALVAGER_DURATION + 5) then
                        dur = left
                    end
                end
                self:StartSalvagerTimer(dur, Tr("buff détecté", "buff detected"))
                return
            end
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

    if not Core.db or not Core.db.salvagerExpiresAt or Core.db.salvagerExpiresAt <= 0 then
        return
    end

    local rem = Core.db.salvagerExpiresAt - time()
    if rem <= 0 then
        Core.db.salvagerExpiresAt = 0
        if not Core.salvagerExpiredNotified then
            Core.salvagerExpiredNotified = true
            Core:Print(Tr("|cffEF4444Votre Salvateur arcanique (15 min) vient d'expirer !|r", "|cffEF4444Your Arcane Salvager (15 min) has expired!|r"))
            if Core.db.settings and Core.db.settings.soundEnabled and PlaySound then
                PlaySound((SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master")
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

    -- Persistent lifetime stats
    local total = self.db.stats
    total.count = (total.count or 0) + 1
    total.spent = (total.spent or 0) + buyout
    total.evTotal = (total.evTotal or 0) + ev
    total.profit = (total.profit or 0) + profit

    -- Track material spend in active Disenchant session (persists across /reload)
    if type(self.db.deSession) == "table" then
        self.db.deSession.spent = (self.db.deSession.spent or 0) + buyout
        self.db.deSession.boughtCount = (self.db.deSession.boughtCount or 0) + 1
    end

    if NS.UI then
        NS.UI:UpdateStatsBadge()
        NS.UI:UpdateDESessionCard()
    end
end

function Core:ResetStats(includeAllTime)
    self:EnsureDB()
    self.sessionStats = {
        count = 0,
        spent = 0,
        evTotal = 0,
        profit = 0,
        byBracket = {},
        recent = {},
    }
    if includeAllTime then
        self.db.stats = {
            count = 0,
            spent = 0,
            evTotal = 0,
            profit = 0,
        }
        self:Print(Tr("Statistiques d'achats (session + cumul total) réinitialisées.", "Purchase stats (session + all-time) reset."))
    else
        self:Print(Tr("Compteur d'achats de la session réinitialisé.", "Session purchase counter reset."))
    end
    if NS.UI then
        NS.UI:UpdateStatsBadge()
    end
end

function Core:PrintStatsReport()
    self:EnsureDB()
    local s = self.sessionStats
    local t = self.db.stats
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
    elseif cmd == "scan" or cmd == "compos" or cmd == "mats" then
        if NS.Scanner then
            NS.Scanner:StartMaterialScan()
        end
    elseif cmd == "start" then
        if NS.Scanner then
            NS.Scanner:StartSniper()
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
    elseif cmd == "stats" then
        self:PrintStatsReport()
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
        self.db.minimap = { hide = false, angle = 225 }
        if NS.UI then
            NS.UI:ResetPosition()
            NS.UI:UpdateMinimapButtonPosition()
            NS.UI:UpdateMinimapButtonVisibility()
        end
        self:Print(Tr("Position de la fenêtre réinitialisée.", "Window position reset."))
    elseif cmd == "help" then
        self:Print(Tr("Commandes disponibles :", "Available commands:"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss|r — Ouvrir/fermer la fenêtre SalvageSniper", "  |cffA3E635/ss|r — Toggle SalvageSniper window"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss guide|r / |cffA3E635/ss tips|r — Ouvrir/fermer le guide & astuces (EV, RNG, lots)", "  |cffA3E635/ss guide|r / |cffA3E635/ss tips|r — Toggle the Guide & Tips popup (EV, RNG, batches)"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss minimap|r — Afficher/masquer l'icône autour de la minicarte", "  |cffA3E635/ss minimap|r — Show/hide the minimap button"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss lang [fr|en]|r — Changer la langue (Français / English)", "  |cffA3E635/ss lang [fr|en]|r — Switch language (French / English)"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss de|r — Ouvrir directement l'onglet Désenchantement", "  |cffA3E635/ss de|r — Open the Disenchant tab"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss sell|r / |cffA3E635/ss ventes|r — Ouvrir l'onglet Ventes", "  |cffA3E635/ss sell|r — Open the Selling tab"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss tooltip [on|off]|r — Infobulles prix HV sur les composants", "  |cffA3E635/ss tooltip [on|off]|r — Toggle AH price tooltips on materials"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss detooltip [on|off]|r — Infobulles EV DE sur les armures vertes", "  |cffA3E635/ss detooltip [on|off]|r — Toggle DE EV tooltips on green armor"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss debug [on|off]|r — Rapport prix & mode debug", "  |cffA3E635/ss debug [on|off]|r — Print price report & toggle debug logs"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss timer [reset]|r — Lancer (15:00) ou arrêter le minuteur Salvateur", "  |cffA3E635/ss timer [reset]|r — Start (15:00) or stop the Salvager timer"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss stats|r / |cffA3E635/ss resetstats [all]|r / |cffA3E635/ss resetde|r — Statistiques", "  |cffA3E635/ss stats|r / |cffA3E635/ss resetstats [all]|r / |cffA3E635/ss resetde|r — Stats & DE session"))
        DEFAULT_CHAT_FRAME:AddMessage(Tr("  |cffA3E635/ss scan|r / |cffA3E635/ss start|r / |cffA3E635/ss stop|r — Scanner ou sniper l'HV", "  |cffA3E635/ss scan|r / |cffA3E635/ss start|r / |cffA3E635/ss stop|r — Scan mats or run sniper"))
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
SafeRegisterEvent(eventFrame, "UNIT_SPELLCAST_START")
SafeRegisterEvent(eventFrame, "UNIT_SPELLCAST_STOP")
SafeRegisterEvent(eventFrame, "UNIT_SPELLCAST_INTERRUPTED")
SafeRegisterEvent(eventFrame, "UNIT_SPELLCAST_SUCCEEDED")
SafeRegisterEvent(eventFrame, "LOOT_OPENED")
SafeRegisterEvent(eventFrame, "LOOT_CLOSED")
SafeRegisterEvent(eventFrame, "MODIFIER_STATE_CHANGED")
SafeRegisterEvent(eventFrame, "UNIT_AURA")
SafeRegisterEvent(eventFrame, "PLAYER_MONEY")
SafeRegisterEvent(eventFrame, "CHAT_MSG_SYSTEM")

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
        Data:PreloadMaterials()
        if NS.UI then
            NS.UI:Initialize()
            if AuctionHouseFrame or AuctionFrame then
                NS.UI:AttachToAuctionFrame()
            end
        end
    elseif event == "AUCTION_HOUSE_SHOW" then
        Core:EnsureDB()
        Core.isAHOpen = true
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
    elseif event == "AUCTION_HOUSE_CLOSED" then
        Core.isAHOpen = false
        if NS.Scanner then
            NS.Scanner:OnAuctionHouseClosed()
        end
        if NS.Selling then
            NS.Selling:OnAuctionHouseClosed()
        end
        if NS.UI then
            NS.UI:OnAuctionHouseClosed()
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
    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        if NS.Scanner then
            NS.Scanner:OnModernCommoditySearchUpdated(arg1)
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
        if arg1 == "player" then
            Core:CheckSalvagerAura()
        end
    elseif event == "PLAYER_MONEY" then
        if NS.UI and NS.UI.isInitialized and NS.UI.activeTab == "SELLING" then
            NS.UI:RefreshSellingList()
        end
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
    elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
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
