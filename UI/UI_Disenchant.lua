local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF
local Data = NS.Data
local Core = NS.Core
local Scanner = NS.Scanner
local Disenchant = NS.Disenchant
local Selling = NS.Selling
local UI = NS.UI

local COLORS = UI.COLORS
local FLAT_BACKDROP = UI.FLAT_BACKDROP
local BACKDROP_TEMPLATE = UI.BACKDROP_TEMPLATE
local SECURE_BACKDROP_TEMPLATE = UI.SECURE_BACKDROP_TEMPLATE

local WINDOW_WIDTH = UI.WINDOW_WIDTH
local WINDOW_HEIGHT = UI.WINDOW_HEIGHT
local TITLE_BAR_HEIGHT = UI.TITLE_BAR_HEIGHT
local TAB_BAR_HEIGHT = UI.TAB_BAR_HEIGHT
local CONFIG_BODY_HEIGHT = UI.CONFIG_BODY_HEIGHT
local ESSENCE_BODY_HEIGHT = UI.ESSENCE_BODY_HEIGHT
local FEED_ROW_HEIGHT = UI.FEED_ROW_HEIGHT
local DE_ROW_HEIGHT = UI.DE_ROW_HEIGHT
local SELL_ROW_HEIGHT = UI.SELL_ROW_HEIGHT

local FONT_TITLE = UI.FONT_TITLE
local FONT_TEXT = UI.FONT_TEXT
local FONT_SUB = UI.FONT_SUB

local ApplyDarkBackdrop = UI.ApplyDarkBackdrop
local CreateFlatButton = UI.CreateFlatButton
local CreateMinimalCheckbox = UI.CreateMinimalCheckbox
-- ============================================================================
-- TAB 2: Disenchant Helper (Désenchantement)
-- ============================================================================
function UI:BuildDisenchantTab(parent)
    -- Top Action Bar (4 compact rows: buttons, filters, DE wheel, summary)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(122)
    bar:SetPoint("TOPLEFT", 10, -6)
    bar:SetPoint("TOPRIGHT", -10, -6)
    self.deActionBar = bar

    -- Row 1: Refresh + Quick Select buttons
    local refreshBtn = self:BindText(CreateFlatButton(bar, 130, 28, "Rafraîchir sacs"), "Rafraîchir sacs", "Refresh Bags")
    refreshBtn:SetPoint("TOPLEFT", 0, 0)
    refreshBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
    refreshBtn:SetScript("OnClick", function()
        if Disenchant then
            Disenchant:ScanBags(false)
        end
    end)

    local autoBtn = self:BindText(CreateFlatButton(bar, 148, 28, "Auto (DE > PNJ)"), "Auto (DE > PNJ)", "Auto (DE > Vendor)")
    autoBtn:SetPoint("LEFT", refreshBtn, "RIGHT", 6, 0)
    autoBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetText(Tr("Sélection automatique", "Auto Selection"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Coche tous les objets où EV DE >= prix marchand PNJ, et décoche ceux où vendre au PNJ rapporte plus.", "Checks all items where DE EV >= vendor sell price, and unchecks items worth more at a vendor."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end
    autoBtn:SetScript("OnClick", function()
        if Disenchant then
            Disenchant:ApplyQuickSelect("AUTO")
        end
    end)

    local allBtn = self:BindText(CreateFlatButton(bar, 104, 28, "Tout cocher"), "Tout cocher", "Check All")
    allBtn:SetPoint("LEFT", autoBtn, "RIGHT", 6, 0)
    allBtn:SetScript("OnClick", function()
        if Disenchant then
            Disenchant:ApplyQuickSelect("ALL")
        end
    end)

    local noneBtn = self:BindText(CreateFlatButton(bar, 114, 28, "Tout décocher"), "Tout décocher", "Uncheck All")
    noneBtn:SetPoint("TOPRIGHT", 0, 0)
    noneBtn:SetScript("OnClick", function()
        if Disenchant then
            Disenchant:ApplyQuickSelect("NONE")
        end
    end)

    -- Row 2: Optional filters strip (Weapons/Jewelry + Rares)
    local filterStrip = CreateFrame("Frame", nil, bar, BACKDROP_TEMPLATE)
    filterStrip:SetHeight(24)
    filterStrip:SetPoint("TOPLEFT", 0, -34)
    filterStrip:SetPoint("TOPRIGHT", 0, -34)
    ApplyDarkBackdrop(filterStrip, COLORS.surfaceAlt, COLORS.border)

    local wjCheck = CreateMinimalCheckbox(filterStrip, 14)
    wjCheck:SetPoint("LEFT", 8, 0)
    self.deWJCheck = wjCheck

    local wjBtn = CreateFrame("Button", nil, filterStrip)
    wjBtn:SetSize(224, 20)
    wjBtn:SetPoint("LEFT", wjCheck, "RIGHT", 6, 0)
    local wjLabel = self:BindText(wjBtn:CreateFontString(nil, "OVERLAY", FONT_TEXT), "Inclure armes / bijoux verts", "Include green weapons / jewelry")
    wjLabel:SetPoint("LEFT", 0, 0)
    wjLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    local function ToggleWJ()
        Core.db.settings.deIncludeWeaponsJewelry = not Core.db.settings.deIncludeWeaponsJewelry
        UI:UpdateDEControls()
        if Disenchant then
            Disenchant:ScanBags(false)
        end
    end
    wjCheck:SetScript("OnClick", ToggleWJ)
    wjBtn:SetScript("OnClick", ToggleWJ)

    local rareCheck = CreateMinimalCheckbox(filterStrip, 14)
    rareCheck:SetPoint("LEFT", 300, 0)
    self.deRareCheck = rareCheck

    local rareBtn = CreateFrame("Button", nil, filterStrip)
    rareBtn:SetSize(224, 20)
    rareBtn:SetPoint("LEFT", rareCheck, "RIGHT", 6, 0)
    local rareLabel = self:BindText(rareBtn:CreateFontString(nil, "OVERLAY", FONT_TEXT), "Inclure objets Rares (Bleu)", "Include Rare items (Blue)")
    rareLabel:SetPoint("LEFT", 0, 0)
    rareLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    local function ToggleRares()
        Core.db.settings.deIncludeRares = not Core.db.settings.deIncludeRares
        UI:UpdateDEControls()
        if Disenchant then
            Disenchant:ScanBags(false)
        end
    end
    rareCheck:SetScript("OnClick", ToggleRares)
    rareBtn:SetScript("OnClick", ToggleRares)

    -- Row 3: DE Mousewheel strip (Checkbox + Libre / Survol / Ctrl / Shift)
    local deWheelStrip = CreateFrame("Frame", nil, bar, BACKDROP_TEMPLATE)
    deWheelStrip:SetHeight(26)
    deWheelStrip:SetPoint("TOPLEFT", 0, -62)
    deWheelStrip:SetPoint("TOPRIGHT", 0, -62)
    ApplyDarkBackdrop(deWheelStrip, COLORS.surfaceAlt, COLORS.border)

    local deWheelCheck = CreateMinimalCheckbox(deWheelStrip, 15)
    deWheelCheck:SetPoint("LEFT", 8, 0)
    self.deWheelCheck = deWheelCheck

    local deWheelLblBtn = CreateFrame("Button", nil, deWheelStrip)
    deWheelLblBtn:SetSize(148, 22)
    deWheelLblBtn:SetPoint("LEFT", deWheelCheck, "RIGHT", 6, 0)
    local deWheelLbl = self:BindText(deWheelLblBtn:CreateFontString(nil, "OVERLAY", FONT_TEXT), "DE à la molette", "Wheel Disenchant")
    deWheelLbl:SetPoint("LEFT", 0, 0)
    deWheelLbl:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)

    local function ToggleDEWheel()
        Core.db.settings.deWheelEnabled = not Core.db.settings.deWheelEnabled
        if Disenchant then
            if not Core.db.settings.deWheelEnabled then
                Disenchant:ClearWheelBindings()
            else
                Disenchant:UpdateWheelBindings()
            end
        end
        UI:UpdateDEControls()
        UI:UpdateDEWheelPassThrough()
        UI:UpdateDEFooter()
        UI:RefreshDisenchantList()
    end
    deWheelCheck:SetScript("OnClick", ToggleDEWheel)
    deWheelLblBtn:SetScript("OnClick", ToggleDEWheel)
    deWheelLblBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetText(Tr("Désenchantement rapide à la molette", "Mousewheel Fast Disenchant"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("1 cran de molette = 1 clic sécurisé sur SalvageSniperDisenchantBtn pour désenchanter le 1er objet coché.", "1 wheel notch = 1 secure click on SalvageSniperDisenchantBtn to disenchant the top checked item."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    deWheelLblBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local modDefs = {
        { id = "SHIFT",  fr = "Shift",  en = "Shift", width = 50, tipFr = "Shift + Molette (haut ou bas)", tipEn = "Shift + Scroll (up or down)" },
        { id = "CTRL",   fr = "Ctrl",   en = "Ctrl",  width = 46, tipFr = "Ctrl + Molette (permet toujours de scroller la liste)", tipEn = "Ctrl + Scroll (keeps normal list scrolling)" },
        { id = "NONE",   fr = "Survol", en = "Hover", width = 58, tipFr = "Aucune touche : actif uniquement lorsque la souris survole cette fenêtre", tipEn = "No key needed: active only while hovering this window" },
        { id = "DIRECT", fr = "Libre",  en = "Free",  width = 50, tipFr = "Aucune touche requise : la molette seule désenchante partout à l'écran tant que cet onglet est ouvert", tipEn = "No key needed: scrolling anywhere disenchants while this tab is open" },
    }

    self.deWheelModButtons = {}
    local prevBtn = nil
    for _, def in ipairs(modDefs) do
        local mBtn = self:BindText(CreateFlatButton(deWheelStrip, def.width, 20, def.fr), def.fr, def.en)
        if not prevBtn then
            mBtn:SetPoint("RIGHT", -6, 0)
        else
            mBtn:SetPoint("RIGHT", prevBtn, "LEFT", -4, 0)
        end
        mBtn.onEnterTooltip = function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(Tr("Modificateur DE : ", "DE modifier: ") .. Tr(def.fr, def.en), 0.64, 0.90, 0.21)
            GameTooltip:AddLine(Tr(def.tipFr, def.tipEn), 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end
        mBtn:SetScript("OnClick", function()
            Core.db.settings.deWheelModifier = def.id
            if Disenchant then
                Disenchant:UpdateWheelBindings()
            end
            UI:UpdateDEControls()
            UI:UpdateDEWheelPassThrough()
            UI:UpdateDEFooter()
            UI:RefreshDisenchantList()
        end)
        self.deWheelModButtons[def.id] = mBtn
        prevBtn = mBtn
    end

    local modHint = self:BindText(deWheelStrip:CreateFontString(nil, "OVERLAY", FONT_SUB), "Modif. :", "Mod:")
    modHint:SetPoint("RIGHT", prevBtn, "LEFT", -6, 0)
    modHint:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

    -- Row 4: Summary & Status strip
    local sumStrip = CreateFrame("Frame", nil, bar, BACKDROP_TEMPLATE)
    sumStrip:SetHeight(24)
    sumStrip:SetPoint("BOTTOMLEFT", 0, 2)
    sumStrip:SetPoint("BOTTOMRIGHT", 0, 2)
    ApplyDarkBackdrop(sumStrip, COLORS.surface, COLORS.border)

    local sumText = sumStrip:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    sumText:SetPoint("LEFT", 8, 0)
    sumText:SetJustifyH("LEFT")
    sumText:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    sumText:SetText("0 sélectionnés  |  EV totale : " .. Data:FormatMoney(0))
    self.deSummaryText = sumText

    local deStatusText = sumStrip:CreateFontString(nil, "OVERLAY", FONT_SUB)
    deStatusText:SetPoint("RIGHT", -8, 0)
    deStatusText:SetJustifyH("RIGHT")
    deStatusText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    deStatusText:SetText("Prêt")
    self.deStatusText = deStatusText

    -- Bottom DE Wheel Reminder Footer
    local deFooter = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    deFooter:SetHeight(22)
    deFooter:SetPoint("BOTTOMLEFT", 10, 8)
    deFooter:SetPoint("BOTTOMRIGHT", -10, 8)
    ApplyDarkBackdrop(deFooter, COLORS.surface, COLORS.border)

    local fDot = deFooter:CreateTexture(nil, "OVERLAY")
    fDot:SetSize(6, 6)
    fDot:SetPoint("LEFT", 8, 0)
    fDot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    deFooter.dot = fDot

    local fText = deFooter:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    fText:SetPoint("LEFT", fDot, "RIGHT", 6, 0)
    fText:SetPoint("RIGHT", -8, 0)
    fText:SetJustifyH("LEFT")
    deFooter.text = fText
    deFooter:Hide()
    self.deWheelFooter = deFooter

    -- Disenchant Session Summary Card with Sub-Tabs: [ Salvateur (15m) ] [ Jour · 03h ]
    local sessCard = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    sessCard:SetHeight(78)
    sessCard:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
    sessCard:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -6)
    ApplyDarkBackdrop(sessCard, COLORS.surface, COLORS.border)
    sessCard:EnableMouse(true)
    self.deSessionCard = sessCard

    -- Top sub-tab strip inside the session card
    local sessTabBar = CreateFrame("Frame", nil, sessCard)
    sessTabBar:SetHeight(24)
    sessTabBar:SetPoint("TOPLEFT", 1, -1)
    sessTabBar:SetPoint("TOPRIGHT", -1, -1)
    local sessTabBg = sessTabBar:CreateTexture(nil, "BACKGROUND")
    sessTabBg:SetAllPoints()
    sessTabBg:SetColorTexture(COLORS.bg[1], COLORS.bg[2], COLORS.bg[3], 0.55)

    local sessTabDiv = sessCard:CreateTexture(nil, "ARTWORK")
    sessTabDiv:SetHeight(1)
    sessTabDiv:SetPoint("TOPLEFT", 1, -25)
    sessTabDiv:SetPoint("TOPRIGHT", -1, -25)
    sessTabDiv:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 0.85)

    local tabSalvBtn = CreateFlatButton(sessTabBar, 134, 18, Tr("Salvateur (15m)", "Salvager (15m)"))
    tabSalvBtn:SetPoint("LEFT", 6, 0)
    tabSalvBtn:SetScript("OnClick", function()
        if Disenchant then Disenchant:SetSessionView("SALVAGER") end
    end)
    tabSalvBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Session Salvateur (15 min / pose)", "Salvager Session (15m / deploy)"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Suit les gains de ton Salvateur en cours. Se réinitialise automatiquement quand tu poses un nouveau Salvateur arcanique ou après 15 min sans désenchantement (tout en conservant la file FIFO des objets achetés).", "Tracks gains for your current Arcane Salvager. Auto-resets whenever you deploy a new Salvager or after 15 min without disenchanting (while keeping your pre-bought Sniper FIFO queue)."), 0.82, 0.85, 0.90, true)
        GameTooltip:Show()
    end
    self.deSessTabSalvBtn = tabSalvBtn

    local tabDailyBtn = CreateFlatButton(sessTabBar, 126, 18, Tr("Jour · 03h", "Daily · 3 AM"))
    tabDailyBtn:SetPoint("LEFT", tabSalvBtn, "RIGHT", 4, 0)
    tabDailyBtn:SetScript("OnClick", function()
        if Disenchant then Disenchant:SetSessionView("DAILY") end
    end)
    tabDailyBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Session du Jour (reset à 03h00)", "Daily Session (resets at 3:00 AM)"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Cumule tous tes désenchantements et profits de la journée sur ce personnage, avec remise à zéro automatique chaque matin à 03h00 (heure locale).", "Accumulates all disenchants and profits for the day on this character, automatically resetting every morning at 3:00 AM local time."), 0.82, 0.85, 0.90, true)
        GameTooltip:Show()
    end
    self.deSessTabDailyBtn = tabDailyBtn

    local sessResetBtn = self:BindText(CreateFlatButton(sessTabBar, 66, 18, "Nouveau"), "Nouveau", "Reset")
    sessResetBtn:SetPoint("RIGHT", -6, 0)
    sessResetBtn:SetStyle(COLORS.bg, COLORS.dangerFill, COLORS.border, COLORS.danger, COLORS.muted)
    sessResetBtn.onEnterTooltip = function(self)
        local isDaily = Disenchant and (Disenchant:GetSessionView() == "DAILY")
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if isDaily then
            GameTooltip:SetText(Tr("Réinitialiser la session du Jour (03h)", "Reset Daily Session (3 AM)"), 0.94, 0.27, 0.27)
            GameTooltip:AddLine(Tr("Remet à zéro le compteur journalier affiché ici. La session Salvateur et l'historique complet dans Bilan sont conservés.", "Resets today's DE summary shown here. Your current Salvager session and full Dashboard history are preserved."), 0.8, 0.8, 0.8, true)
        else
            GameTooltip:SetText(Tr("Démarrer une nouvelle session Salvateur (/ss resetde)", "Start a fresh Salvager session (/ss resetde)"), 0.94, 0.27, 0.27)
            GameTooltip:AddLine(Tr("Remet à zéro la session Salvateur (auto-reset aussi à la pose d'un Salvateur ou après 15 min d'inactivité). La session Jour (03h) et le Bilan sont conservés.", "Resets the current Salvager session (also auto-resets on new Salvager deploy or 15m idle). Your Daily (3 AM) session and Dashboard history are preserved."), 0.8, 0.8, 0.8, true)
            GameTooltip:AddLine(Tr("Shift + Clic : vide aussi la file des achats Sniper en attente.", "Shift + Click: also clears the pending Sniper buy queue."), 0.65, 0.69, 0.74, true)
        end
        GameTooltip:Show()
    end
    sessResetBtn:SetScript("OnClick", function()
        if Disenchant then
            local clearQueue = (IsShiftKeyDown and IsShiftKeyDown()) and true or false
            Disenchant:ResetSession(nil, clearQueue)
        end
    end)
    self.deSessionResetBtn = sessResetBtn

    local sessRuleHint = sessTabBar:CreateFontString(nil, "OVERLAY", FONT_SUB)
    sessRuleHint:SetPoint("RIGHT", sessResetBtn, "LEFT", -8, 0)
    sessRuleHint:SetJustifyH("RIGHT")
    sessRuleHint:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    sessRuleHint:SetText(Tr("Auto : pose Salv. / 15m", "Auto: deploy / 15m"))
    self.deSessionRuleHint = sessRuleHint

    local sessLine1 = sessCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    sessLine1:SetPoint("TOPLEFT", 10, -32)
    sessLine1:SetPoint("RIGHT", -10, 0)
    sessLine1:SetJustifyH("LEFT")
    if sessLine1.SetWordWrap then sessLine1:SetWordWrap(false) end
    sessLine1:SetText("Salvateur : 0 objet  ·  Loot (-5%) : |cffA3E635" .. Data:FormatMoney(0) .. "|r")
    sessLine1:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self.deSessionLine1 = sessLine1

    local sessLine2 = sessCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    sessLine2:SetPoint("BOTTOMLEFT", 10, 8)
    sessLine2:SetPoint("RIGHT", -96, 0)
    sessLine2:SetJustifyH("LEFT")
    if sessLine2.SetWordWrap then sessLine2:SetWordWrap(false) end
    sessLine2:SetText("Dépensé (Sniper) : " .. Data:FormatMoney(0) .. "  ->  Désenchantez des objets pour suivre vos gains.")
    sessLine2:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.deSessionLine2 = sessLine2

    local sessHint = self:BindText(sessCard:CreateFontString(nil, "OVERLAY", FONT_SUB), "Détail (survol)", "Hover for details")
    sessHint:SetPoint("BOTTOMRIGHT", -8, 8)
    sessHint:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

    sessCard:SetScript("OnEnter", function(self)
        if not Disenchant then return end
        local s = Disenchant:GetSessionSummary()
        local isDaily = (s.viewMode == "DAILY")
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(
            isDaily and Tr("Bilan DE du Jour (reset auto 03h00)", "Daily Disenchant Summary (resets 3:00 AM)")
                or Tr("Bilan DE Salvateur (reset pose / 15 min)", "Salvager Disenchant Summary (resets on deploy / 15m)"),
            0.64, 0.90, 0.21
        )
        GameTooltip:AddDoubleLine(Tr("Objets désenchantés :", "Items disenchanted:"), tostring(s.disenchanted), 0.8, 0.8, 0.8, 1, 1, 1)
        if isDaily and (s.batches or 0) > 0 then
            GameTooltip:AddDoubleLine(Tr("Sessions Salvateur aujourd'hui :", "Salvager sessions today:"), tostring(s.batches), 0.72, 0.76, 0.82, 1, 1, 1)
        end
        GameTooltip:AddDoubleLine(Tr("Composants obtenus :", "Materials looted:"), TrF("%d u.  ->  |cffA3E635%s|r nets (-5%%)", "%d u.  ->  |cffA3E635%s|r net (-5%%)", s.totalLootUnits, Data:FormatMoney(s.totalLootNet)), 0.8, 0.8, 0.8, 1, 1, 1)
        if s.matchedSpent > 0 then
            GameTooltip:AddDoubleLine(
                TrF("Coût des DE (%d objets) :", "Cost of DE'd (%d items):", s.matchedCount),
                Data:FormatMoney(s.matchedSpent),
                0.8, 0.8, 0.8, 1, 1, 1
            )
            local pColor = (s.profitVsSpent >= 0) and "|cffA3E635" or "|cffEF4444"
            local roiStr = s.roiPct and string.format(" (%+.0f%%)", s.roiPct) or ""
            GameTooltip:AddDoubleLine(
                Tr("Profit réel (sur ces DE) :", "Realized profit (on DE'd):"),
                pColor .. Data:FormatMoney(s.profitVsSpent, true) .. roiStr .. "|r",
                0.64, 0.90, 0.21, 1, 1, 1
            )
        end
        if s.pendingBuysCount > 0 then
            GameTooltip:AddDoubleLine(
                Tr("Achats en attente de DE :", "Sniper buys awaiting DE:"),
                TrF("%d objets (%s)", "%d items (%s)", s.pendingBuysCount, Data:FormatMoney(s.pendingBuysCost)),
                0.7, 0.73, 0.78, 0.9, 0.9, 0.9
            )
        elseif s.matchedSpent == 0 then
            GameTooltip:AddDoubleLine(Tr("Achats Sniper liés :", "Linked Sniper buys:"), Tr("|cff6B72800 (Bank Alt ou loot donjon)|r", "|cff6B72800 (Bank Alt or dungeon loot)|r"), 0.7, 0.7, 0.7, 1, 1, 1)
        end
        if s.npcValue > 0 then
            local npcColor = (s.profitVsNpc >= 0) and "|cffA3E635" or "|cffF59E0B"
            GameTooltip:AddDoubleLine(Tr("Gain vs revente PNJ :", "Gain vs vendor:"), npcColor .. Data:FormatMoney(s.profitVsNpc, true) .. "|r (" .. Tr("PNJ : ", "Vendor: ") .. Data:FormatMoney(s.npcValue) .. ")", 0.7, 0.73, 0.78, 1, 1, 1)
        end
        if s.luckDelta then
            local luckColor = (s.luckDelta >= 0) and "|cffA3E635" or "|cffF59E0B"
            local luckPctStr = s.luckPct and string.format(" (%+.0f%%)", s.luckPct) or ""
            GameTooltip:AddDoubleLine(Tr("Écart vs EV théorique (RNG) :", "Diff vs expected EV (RNG):"), luckColor .. Data:FormatMoney(s.luckDelta, true) .. luckPctStr .. "|r (EV: " .. Data:FormatMoney(s.expectedEV) .. ")", 0.7, 0.73, 0.78, 1, 1, 1)
        end
        if #s.breakdown > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(
                isDaily and Tr("Composants lootés aujourd'hui :", "Materials looted today:")
                    or Tr("Composants lootés sur cette session :", "Materials looted this session:"),
                0.64, 0.90, 0.21
            )
            for _, b in ipairs(s.breakdown) do
                GameTooltip:AddDoubleLine(
                    string.format("  %dx %s", b.qty, b.name),
                    Data:FormatMoney(b.netValue),
                    0.9, 0.9, 0.9, 1, 1, 1
                )
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(
            isDaily and Tr("Reset automatique à 03h00 (historique Bilan conservé).", "Auto-resets daily at 3:00 AM (Dashboard history kept).")
                or Tr("Reset auto à la pose d'un Salvateur ou après 15 min sans DE (Jour & Bilan conservés).", "Auto-resets on Salvager deploy or after 15m without DE (Daily & Dashboard kept)."),
            0.55, 0.58, 0.64
        )
        GameTooltip:Show()
    end)
    sessCard:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    -- Bag Item List Panel
    local panel = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    panel:SetPoint("TOPLEFT", sessCard, "BOTTOMLEFT", 0, -6)
    panel:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, 10)
    ApplyDarkBackdrop(panel, COLORS.surface, COLORS.border)
    self.deListPanel = panel

    local header = CreateFrame("Frame", nil, panel)
    header:SetHeight(22)
    header:SetPoint("TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", 0, 0)

    local listTitle = header:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    listTitle:SetPoint("LEFT", 8, 0)
    listTitle:SetText("Objets dans les sacs (0)")
    listTitle:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self.deListTitle = listTitle

    local deCountLabel = header:CreateFontString(nil, "OVERLAY", FONT_SUB)
    deCountLabel:SetPoint("RIGHT", -8, 0)
    deCountLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    deCountLabel:SetText("")
    self.deSessionCountLabel = deCountLabel

    -- Discrete toggle: Infobulles EV DE (SalvageSniperDB.enableDETooltip)
    -- Anchored dynamically to deCountLabel's left edge so it never overlaps at any UI scale.
    local deTTLblBtn = CreateFrame("Button", nil, header)
    deTTLblBtn:SetSize(124, 18)
    deTTLblBtn:SetPoint("RIGHT", deCountLabel, "LEFT", -14, 0)
    local deTTLbl = self:BindText(deTTLblBtn:CreateFontString(nil, "OVERLAY", FONT_SUB), "Infobulles EV DE", "DE EV Tooltips")
    deTTLbl:SetPoint("RIGHT", 0, 0)
    deTTLbl:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    local deTTCheck = CreateMinimalCheckbox(header, 12)
    deTTCheck:SetPoint("RIGHT", deTTLbl, "LEFT", -5, 0)
    self.deTooltipCheck = deTTCheck

    local function ToggleDETooltipSetting()
        Core.db.enableDETooltip = not (Core.db.enableDETooltip ~= false)
        UI:UpdateDEControls()
    end
    deTTCheck:SetScript("OnClick", ToggleDETooltipSetting)
    deTTLblBtn:SetScript("OnClick", ToggleDETooltipSetting)
    deTTLblBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Infobulles EV DE (/ss detooltip)", 0.64, 0.90, 0.21)
        GameTooltip:AddLine("Affiche les probabilités DE (Arcane Salvager), l'EV nette, le seuil Sniper et la recommandation DE vs PNJ au survol des armures vertes.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    deTTLblBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local div = panel:CreateTexture(nil, "ARTWORK")
    div:SetHeight(1)
    div:SetPoint("TOPLEFT", 1, -22)
    div:SetPoint("TOPRIGHT", -1, -22)
    div:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)

    -- Column headers
    local colBar = CreateFrame("Frame", nil, panel)
    colBar:SetHeight(18)
    colBar:SetPoint("TOPLEFT", 4, -23)
    colBar:SetPoint("TOPRIGHT", -14, -23)

    local function AddDECol(fr, en, x, width, align)
        local fs = UI:BindText(colBar:CreateFontString(nil, "OVERLAY", FONT_SUB), fr, en)
        fs:SetPoint("LEFT", x, 0)
        fs:SetWidth(width)
        fs:SetJustifyH(align or "LEFT")
        fs:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    end

    AddDECol("Sel.", "Sel.", 2, 30, "CENTER")
    AddDECol("Objet (Sac, Slot)", "Item (Bag, Slot)", 36, 274, "LEFT")
    AddDECol("ilvl", "ilvl", 314, 40, "CENTER")
    AddDECol("PNJ  /  EV DE", "Vendor / DE EV", 358, 174, "RIGHT")
    AddDECol("Action", "Action", 538, 60, "CENTER")

    -- Scrollable list area
    local listArea = CreateFrame("Frame", nil, panel)
    listArea:SetPoint("TOPLEFT", 4, -42)
    listArea:SetPoint("BOTTOMRIGHT", -14, 4)
    listArea:EnableMouseWheel(true)
    listArea:SetScript("OnMouseWheel", function(_, delta)
        UI:ScrollDisenchantList(-delta)
    end)
    self.deListArea = listArea

    -- Minimal custom scrollbar
    local scrollTrack = CreateFrame("Frame", nil, panel, BACKDROP_TEMPLATE)
    scrollTrack:SetWidth(6)
    scrollTrack:SetPoint("TOPRIGHT", -4, -42)
    scrollTrack:SetPoint("BOTTOMRIGHT", -4, 4)
    ApplyDarkBackdrop(scrollTrack, COLORS.bg, COLORS.border)
    self.deScrollTrack = scrollTrack

    local scrollThumb = scrollTrack:CreateTexture(nil, "OVERLAY")
    scrollThumb:SetWidth(4)
    scrollThumb:SetPoint("TOP", scrollTrack, "TOP", 0, -1)
    scrollThumb:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.55)
    scrollThumb:Hide()
    self.deScrollThumb = scrollThumb

    local emptyText = listArea:CreateFontString(nil, "OVERLAY", FONT_SUB)
    emptyText:SetPoint("CENTER", 0, 4)
    emptyText:SetJustifyH("CENTER")
    emptyText:SetText("Aucun objet désenchantable trouvé dans vos sacs.\nAchetez des armures vertes à l'HV ou activez les filtres ci-dessus.")
    emptyText:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self.deEmptyText = emptyText

    -- Pre-allocate 17 pooled rows with SecureActionButtonTemplate DE buttons
    self.deRows = {}
    for i = 1, 17 do
        self.deRows[i] = self:CreateDisenchantRow(listArea, i)
    end
end

function UI:CreateDisenchantRow(parent, idx)
    local row = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    row:SetHeight(DE_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -((idx - 1) * DE_ROW_HEIGHT))
    row:SetPoint("TOPRIGHT", 0, -((idx - 1) * DE_ROW_HEIGHT))
    row:EnableMouse(true)
    if row.SetBackdrop then
        row:SetBackdrop(FLAT_BACKDROP)
        row:SetBackdropColor(0, 0, 0, 0)
        row:SetBackdropBorderColor(0, 0, 0, 0)
    end

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    local isAlt = (idx % 2 == 0)
    if isAlt then
        bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.55)
    else
        bg:SetColorTexture(0, 0, 0, 0)
    end
    row.bg = bg
    row.isAlt = isAlt
    row.isDETarget = false

    -- Individual checkbox
    local cb = CreateMinimalCheckbox(row, 14)
    cb:SetPoint("LEFT", 9, 0)
    cb:SetScript("OnClick", function()
        if row.item and Disenchant then
            Disenchant:ToggleItemChecked(row.item)
        end
    end)
    row.checkbox = cb

    -- Item icon
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", 34, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    -- Item link + (Bag, Slot)
    local nameText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    nameText:SetWidth(248)
    nameText:SetJustifyH("LEFT")
    if nameText.SetWordWrap then
        nameText:SetWordWrap(false)
    end
    row.nameText = nameText

    -- ilvl
    local ilvlText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    ilvlText:SetPoint("LEFT", 314, 0)
    ilvlText:SetWidth(40)
    ilvlText:SetJustifyH("CENTER")
    ilvlText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    row.ilvlText = ilvlText

    -- NPC vs EV DE comparison
    local valueText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    valueText:SetPoint("LEFT", 358, 0)
    valueText:SetWidth(174)
    valueText:SetJustifyH("RIGHT")
    row.valueText = valueText

    -- Individual direct-click Secure DE Button
    local deBtn = CreateFrame("Button", nil, row, SECURE_BACKDROP_TEMPLATE)
    deBtn:SetSize(56, 22)
    deBtn:SetPoint("LEFT", 540, 0)
    ApplyDarkBackdrop(deBtn, COLORS.accentFill, COLORS.accent)
    deBtn:RegisterForClicks("LeftButtonUp")
    deBtn:SetAttribute("type", "macro")
    deBtn:SetAttribute("macrotext", "")

    local deLbl = deBtn:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    deLbl:SetPoint("CENTER", 0, 0)
    deLbl:SetText("DE")
    deLbl:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    deBtn.label = deLbl

    deBtn:SetScript("OnEnter", function(self)
        self:SetBackdropColor(COLORS.accentHover[1], COLORS.accentHover[2], COLORS.accentHover[3], 1)
        if row.item then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Désenchanter cet objet", 0.64, 0.90, 0.21)
            GameTooltip:AddLine(string.format("Lance %s sur Sac %d, Emplacement %d.", Disenchant:GetDisenchantSpellName(), row.item.bag, row.item.slot), 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end
    end)
    deBtn:SetScript("OnLeave", function(self)
        if row.item and row.item.isNpcBetter then
            self:SetBackdropColor(COLORS.amberFill[1], COLORS.amberFill[2], COLORS.amberFill[3], COLORS.amberFill[4])
        else
            self:SetBackdropColor(COLORS.accentFill[1], COLORS.accentFill[2], COLORS.accentFill[3], COLORS.accentFill[4])
        end
        GameTooltip:Hide()
    end)
    row.deBtn = deBtn

    -- Row hover tooltip (full WoW item tooltip + DE vs NPC analysis)
    row:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], COLORS.rowHover[4])
        if self.item then
            local it = self.item
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            if it.itemLink then
                GameTooltip.ssSuppressHook = true
                GameTooltip:SetHyperlink(it.itemLink)
                GameTooltip.ssSuppressHook = false
            else
                GameTooltip:SetText(it.itemName or "Objet")
            end
            GameTooltip:AddLine(" ")
            if it.isRare then
                GameTooltip:AddLine(Tr("|cff60A5FASalvageSniper — Désenchantement Rare (100% Éclat)|r", "|cff60A5FASalvageSniper — Rare Disenchant (100% Shard)|r"))
            elseif it.isWeapon then
                GameTooltip:AddLine(Tr("|cffF59E0BSalvageSniper — Désenchantement Arme (75% Essence)|r", "|cffF59E0BSalvageSniper — Weapon Disenchant (75% Essence)|r"))
            else
                GameTooltip:AddLine(Tr("|cffA3E635SalvageSniper — Désenchantement|r", "|cffA3E635SalvageSniper — Disenchant|r"))
            end
            if NS.Tooltip and NS.Tooltip.AppendDEComponentLines then
                NS.Tooltip:AppendDEComponentLines(GameTooltip, it.bracketId, it.isWeapon, it.isRare, it.itemLevel)
            end
            local fmtCoins = function(c, s) return Data:FormatMoney(c, s) end
            GameTooltip:AddDoubleLine(Tr("Position sac :", "Bag slot:"), string.format("Sac %d, Slot %d", it.bag, it.slot), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine("Item Level :", string.format("%d%s", it.itemLevel, it.bracketLabel and (" (" .. it.bracketLabel .. ")") or ""), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Revente PNJ :", "Vendor sell:"), fmtCoins(it.sellPrice), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("EV Désenchantement (-5%) :", "Disenchant EV (-5%):"), fmtCoins(it.ev), 0.75, 0.78, 0.82, 1, 1, 1)
            if it.ev and it.ev > 0 then
                local diff = it.ev - (it.sellPrice or 0)
                if diff >= 0 then
                    GameTooltip:AddDoubleLine(Tr("Verdict :", "Verdict:"), "|cffA3E635" .. Tr("Rentable (DE ", "Profitable (DE ") .. fmtCoins(diff, true) .. Tr(" vs PNJ)|r", " vs Vendor)|r"), 0.75, 0.78, 0.82, 1, 1, 1)
                else
                    GameTooltip:AddDoubleLine(Tr("Verdict :", "Verdict:"), "|cffF59E0B" .. Tr("PNJ > DE (vendre au marchand : ", "Vendor > DE (sell to vendor: ") .. fmtCoins(-diff, true) .. ")|r", 0.96, 0.62, 0.04, 1, 1, 1)
                end
            end
            if not it.isStandardGreenArmor then
                GameTooltip:AddLine("Note : arme, bijou ou objet Rare — table de DE indicative.", 0.96, 0.62, 0.04, true)
            end
            GameTooltip:Show()
        end
    end)

    row:SetScript("OnLeave", function(self)
        if self.isDETarget then
            self.bg:SetColorTexture(COLORS.accentFill[1], COLORS.accentFill[2], COLORS.accentFill[3], 0.65)
        elseif self.isAlt then
            self.bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.55)
        else
            self.bg:SetColorTexture(0, 0, 0, 0)
        end
        GameTooltip:Hide()
    end)

    row:Hide()
    return row
end

function UI:GetVisibleDERowCount()
    if not Core.db then
        return 12
    end
    local sessH = (self.deSessionCard and self.deSessionCard:GetHeight()) or 78
    if sessH < 20 then
        sessH = 78
    end
    local contentH = WINDOW_HEIGHT - TITLE_BAR_HEIGHT - TAB_BAR_HEIGHT
    local topOffset = 6 + 122 + 6 + sessH + 6
    local bottomReserved = Core.db.settings.deWheelEnabled and 38 or 10
    local listAreaH = (contentH - topOffset - bottomReserved) - 46
    return math.max(1, math.min(#self.deRows, math.floor(listAreaH / DE_ROW_HEIGHT)))
end

function UI:ScrollDisenchantList(delta)
    if not Disenchant then
        return
    end
    local total = #Disenchant.items
    local visible = self:GetVisibleDERowCount()
    local maxOffset = math.max(0, total - visible)
    self.deScrollOffset = math.max(0, math.min(maxOffset, self.deScrollOffset + delta))
    self:RefreshDisenchantList()
end

--- Lets mousewheel events pass through to SetOverrideBindingClick
--- (SalvageSniperDisenchantBtn on Disenchant tab, SalvageSniperConvertBtn on Selling -> Convert)
--- whenever the user holds the configured modifier (or in Hover/Free mode).
function UI:UpdateDEWheelPassThrough()
    if not self.isInitialized or not self.mainFrame then
        return
    end

    local dePassThrough = false
    if self.activeTab == "DISENCHANT" and Disenchant and Disenchant:IsWheelModeEligible() then
        local mod = Core.db.settings.deWheelModifier or "CTRL"
        if mod == "DIRECT" or mod == "NONE" then
            dePassThrough = true
        elseif mod == "CTRL" and IsControlKeyDown and IsControlKeyDown() then
            dePassThrough = true
        elseif mod == "SHIFT" and IsShiftKeyDown and IsShiftKeyDown() then
            dePassThrough = true
        end
    end

    local convPassThrough = false
    if self.activeTab == "SELLING" and self.sellSubTab == "CONVERT" and Selling and Selling:IsWheelModeEligible() then
        local mod = Core.db.settings.sellWheelModifier or "CTRL"
        if mod == "DIRECT" or mod == "NONE" then
            convPassThrough = true
        elseif mod == "CTRL" and IsControlKeyDown and IsControlKeyDown() then
            convPassThrough = true
        elseif mod == "SHIFT" and IsShiftKeyDown and IsShiftKeyDown() then
            convPassThrough = true
        end
    end

    if self.deListArea then
        self.deListArea:EnableMouseWheel(not dePassThrough)
    end
    if self.sellListArea then
        self.sellListArea:EnableMouseWheel(not convPassThrough)
    end
    self.mainFrame:EnableMouseWheel(not (dePassThrough or convPassThrough))
end

function UI:UpdateDEControls()
    if not self.isInitialized or not Core.db then
        return
    end

    if self.deWJCheck then
        self.deWJCheck:SetChecked(Core.db.settings.deIncludeWeaponsJewelry)
    end
    if self.deRareCheck then
        self.deRareCheck:SetChecked(Core.db.settings.deIncludeRares)
    end
    if self.deWheelCheck then
        self.deWheelCheck:SetChecked(Core.db.settings.deWheelEnabled)
    end
    if self.deTooltipCheck then
        self.deTooltipCheck:SetChecked(Core.db.enableDETooltip ~= false)
    end

    local activeMod = Core.db.settings.deWheelModifier or "CTRL"
    for modId, mBtn in pairs(self.deWheelModButtons) do
        if modId == activeMod then
            if Core.db.settings.deWheelEnabled then
                mBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
            else
                mBtn:SetStyle(COLORS.rowHover, COLORS.rowHover, COLORS.muted, COLORS.accent, COLORS.text)
            end
        else
            mBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end
end

function UI:UpdateDEStatus()
    if not self.deStatusText or not Disenchant then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        self.deStatusText:SetText(Tr("|cffEF4444En combat|r", "|cffEF4444In combat|r"))
    elseif Disenchant.isCasting or (UnitCastingInfo and UnitCastingInfo("player")) then
        self.deStatusText:SetText(Tr("|cffA3E635Incantation...|r", "|cffA3E635Casting...|r"))
    elseif Disenchant.isLooting or (LootFrame and LootFrame:IsShown()) then
        self.deStatusText:SetText(Tr("|cffF59E0BButin ouvert|r", "|cffF59E0BLoot open|r"))
    else
        self.deStatusText:SetText(Tr("|cff9CA3AFPrêt|r", "|cff9CA3AFReady|r"))
    end

    if self.deSessionCountLabel then
        local s = Disenchant:GetSessionSummary()
        local salvC = s and s.salvagerCount or 0
        local dayC = s and s.dailyCount or 0
        if dayC > 0 and dayC ~= salvC then
            self.deSessionCountLabel:SetText(TrF(
                "Salv. : |cffA3E635%d|r  ·  Jour : |cffF3F4F6%d|r",
                "Salv.: |cffA3E635%d|r  ·  Day: |cffF3F4F6%d|r",
                salvC,
                dayC
            ))
        elseif salvC > 0 or dayC > 0 then
            self.deSessionCountLabel:SetText(TrF("Désenchantés : |cffA3E635%d|r", "Disenchanted: |cffA3E635%d|r", math.max(salvC, dayC)))
        else
            self.deSessionCountLabel:SetText("")
        end
    end
end

function UI:UpdateDESessionCard()
    if not self.deSessionLine1 or not self.deSessionLine2 or not Disenchant then
        return
    end
    local s = Disenchant:GetSessionSummary()
    local isDaily = (s.viewMode == "DAILY")

    if self.deSessTabSalvBtn then
        local salvLbl = (s.salvagerCount > 0)
            and TrF("Salvateur (%d)", "Salvager (%d)", s.salvagerCount)
            or Tr("Salvateur (15m)", "Salvager (15m)")
        self.deSessTabSalvBtn.label:SetText(salvLbl)
        if not isDaily then
            self.deSessTabSalvBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            self.deSessTabSalvBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
        end
    end
    if self.deSessTabDailyBtn then
        local dayLbl = (s.dailyCount > 0)
            and TrF("Jour · 03h (%d)", "Daily · 3AM (%d)", s.dailyCount)
            or Tr("Jour · 03h", "Daily · 3 AM")
        self.deSessTabDailyBtn.label:SetText(dayLbl)
        if isDaily then
            self.deSessTabDailyBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            self.deSessTabDailyBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
        end
    end
    if self.deSessionRuleHint then
        self.deSessionRuleHint:SetText(
            isDaily and Tr("Reset auto : 03h00", "Auto-reset: 3:00 AM")
                or Tr("Auto : pose Salv. / 15m", "Auto: deploy / 15m")
        )
    end

    local prefixFR = isDaily and "Jour (03h)" or "Salvateur"
    local prefixEN = isDaily and "Daily (3 AM)" or "Salvager"
    self.deSessionLine1:SetText(TrF(
        "%s : |cffF3F4F6%d|r objet%s  ·  Loot (-5%%) : |cffA3E635%s|r (%d u.)",
        "%s: |cffF3F4F6%d|r item%s  ·  Loot (-5%%): |cffA3E635%s|r (%d u.)",
        NS.Locale:IsFR() and prefixFR or prefixEN,
        s.disenchanted,
        s.disenchanted > 1 and "s" or "",
        Data:FormatMoney(s.totalLootNet),
        s.totalLootUnits
    ))

    if s.disenchanted > 0 and s.matchedSpent > 0 then
        local pColor = (s.profitVsSpent >= 0) and "|cffA3E635" or "|cffEF4444"
        local roiStr = s.roiPct and string.format(" (%+.0f%%)", s.roiPct) or ""
        local pendingNote = (s.pendingBuysCount > 0)
            and TrF("  |cff9CA3AF(reste %d)|r", "  |cff9CA3AF(%d left)|r", s.pendingBuysCount)
            or ""
        self.deSessionLine2:SetText(TrF(
            "Coût (%d DE) : |cffF3F4F6%s|r  ->  Profit : %s%s%s|r%s",
            "Cost (%d DE): |cffF3F4F6%s|r  ->  Profit: %s%s%s|r%s",
            s.matchedCount,
            Data:FormatMoney(s.matchedSpent),
            pColor,
            Data:FormatMoney(s.profitVsSpent, true),
            roiStr,
            pendingNote
        ))
    elseif s.disenchanted > 0 and s.expectedEV > 0 then
        local luckStr = ""
        if s.luckDelta then
            local luckColor = (s.luckDelta >= 0) and "|cffA3E635" or "|cffF59E0B"
            local pctStr = s.luckPct and string.format(" (%+.0f%%)", s.luckPct) or ""
            luckStr = TrF("  ->  RNG : %s%s%s|r", "  ->  RNG: %s%s%s|r", luckColor, Data:FormatMoney(s.luckDelta, true), pctStr)
        end
        local npcStr = ""
        if s.npcValue > 0 then
            local npcColor = (s.profitVsNpc >= 0) and "|cffA3E635" or "|cffF59E0B"
            npcStr = TrF("  ·  vs PNJ : %s%s|r", "  ·  vs Vendor: %s%s|r", npcColor, Data:FormatMoney(s.profitVsNpc, true))
        end
        self.deSessionLine2:SetText(TrF(
            "EV attendue : |cffF3F4F6%s|r%s%s",
            "Expected EV: |cffF3F4F6%s|r%s%s",
            Data:FormatMoney(s.expectedEV),
            luckStr,
            npcStr
        ))
    elseif s.disenchanted == 0 and s.pendingBuysCount > 0 then
        self.deSessionLine2:SetText(TrF(
            "En attente : |cffF3F4F6%d|r achat%s Sniper (|cffF3F4F6%s|r) — profit calculé dès le 1er DE.",
            "Pending: |cffF3F4F6%d|r Sniper buy%s (|cffF3F4F6%s|r) — profit tracks from your 1st DE.",
            s.pendingBuysCount,
            s.pendingBuysCount > 1 and "s" or "",
            Data:FormatMoney(s.pendingBuysCost)
        ))
    elseif s.disenchanted > 0 then
        self.deSessionLine2:SetText(Tr("Survolez cette carte pour le détail complet des composants obtenus.", "Hover this card for full looted material breakdown."))
    else
        self.deSessionLine2:SetText(
            isDaily and Tr("Prêt — cumul journalier remis à zéro chaque matin à 03h00.", "Ready — daily total auto-resets every morning at 3:00 AM.")
                or Tr("Prêt — auto-reset à la pose du Salvateur ou après 15 min sans DE.", "Ready — auto-resets on Salvager deploy or after 15m without DE.")
        )
    end
end

function UI:UpdateDEFooter()
    if not self.deWheelFooter or not self.deListPanel or not Core.db then
        return
    end

    local enabled = Core.db.settings.deWheelEnabled
    local mod = Core.db.settings.deWheelModifier or "CTRL"
    local topAnchor = self.deSessionCard or self.deActionBar

    if not enabled then
        self.deWheelFooter:Hide()
        self.deListPanel:ClearAllPoints()
        self.deListPanel:SetPoint("TOPLEFT", topAnchor, "BOTTOMLEFT", 0, -6)
        self.deListPanel:SetPoint("BOTTOMRIGHT", self.deTabFrame, "BOTTOMRIGHT", -10, 10)
        return
    end

    self.deWheelFooter:Show()
    self.deListPanel:ClearAllPoints()
    self.deListPanel:SetPoint("TOPLEFT", topAnchor, "BOTTOMLEFT", 0, -6)
    self.deListPanel:SetPoint("BOTTOMRIGHT", self.deWheelFooter, "TOPRIGHT", 0, 6)

    local modText = "Ctrl + Scroll"
    if mod == "SHIFT" then
        modText = "Shift + Scroll"
    elseif mod == "NONE" then
        modText = Tr("Scroll (survol)", "Scroll (hover)")
    elseif mod == "DIRECT" then
        modText = Tr("Scroll libre (sans touche)", "Free scroll (no key)")
    end

    if InCombatLockdown and InCombatLockdown() then
        ApplyDarkBackdrop(self.deWheelFooter, COLORS.surface, COLORS.danger)
        self.deWheelFooter.dot:SetColorTexture(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
        self.deWheelFooter.text:SetTextColor(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
        self.deWheelFooter.text:SetText(Tr("Molette DE suspendue en combat", "DE Wheel suspended in combat"))
    elseif Disenchant and Disenchant.wheelBindingsActive then
        ApplyDarkBackdrop(self.deWheelFooter, COLORS.accentFill, COLORS.accent)
        self.deWheelFooter.dot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        self.deWheelFooter.text:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        self.deWheelFooter.text:SetText(Tr("Molette DE active : ", "DE Wheel active: ") .. modText .. Tr(" -> désenchante le 1er objet", " -> disenchants top checked item"))
    elseif Disenchant and Disenchant:IsWheelModeEligible() and mod == "NONE" then
        ApplyDarkBackdrop(self.deWheelFooter, COLORS.amberFill, COLORS.amber)
        self.deWheelFooter.dot:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        self.deWheelFooter.text:SetTextColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        self.deWheelFooter.text:SetText(Tr("Molette DE prête : survolez cette fenêtre + Scroll pour désenchanter", "DE Wheel ready: hover this window + Scroll to disenchant"))
    else
        ApplyDarkBackdrop(self.deWheelFooter, COLORS.surface, COLORS.border)
        self.deWheelFooter.dot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        self.deWheelFooter.text:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
        self.deWheelFooter.text:SetText(Tr("Molette DE en veille (", "DE Wheel standby (") .. modText .. ")")
    end
end

local DISENCHANT_SPELL_ID = 13262
local DE_CAST_SECONDS_DEFAULT = 3 -- Base back-to-back Disenchant cast duration

--- Reads the live cast time of Disenchant (13262) from the WoW Spell API.
--- Automatically adapts if an equipped item (e.g. Enchantresses' Spire 287025 once active)
--- or haste effect reduces Disenchant cast time, while staying accurate at 3.0s otherwise.
local function GetDisenchantCastSeconds()
    local castMs = nil
    if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
        local info = C_Spell.GetSpellInfo(DISENCHANT_SPELL_ID)
        if type(info) == "table" and type(info.castTime) == "number" then
            castMs = info.castTime
        end
    elseif type(GetSpellInfo) == "function" then
        castMs = select(4, GetSpellInfo(DISENCHANT_SPELL_ID))
    end
    if type(castMs) == "number" and castMs >= 500 and castMs <= 6000 then
        return castMs / 1000
    end
    return DE_CAST_SECONDS_DEFAULT
end

local function FormatDEQueueETA(sec)
    sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then
        return string.format("~%dh%02d", h, m)
    end
    return string.format("~%d:%02d", m, s)
end

function UI:UpdateDEQueueTime()
    if not self.isInitialized or not Disenchant then
        return
    end
    local total = #Disenchant.items
    local selCount, totalEV = Disenchant:GetSelectionSummary()
    local rem = Core:GetSalvagerRemaining()
    local castSec = GetDisenchantCastSeconds()

    local function BuildETATag(count)
        if not count or count <= 0 then
            return ""
        end
        local estSec = count * castSec
        local etaStr = FormatDEQueueETA(estSec)
        if rem and rem > 0 then
            if estSec > rem then
                return " |cffF59E0B" .. etaStr .. " (> Salv.)|r"
            else
                return " |cffA3E635" .. etaStr .. "|r"
            end
        end
        return " |cff9CA3AF" .. etaStr .. "|r"
    end

    if self.deSummaryText then
        local etaPart = (selCount > 0) and ("  | " .. BuildETATag(selCount):gsub("^%s+", "")) or ""
        if NS.Locale:IsFR() then
            self.deSummaryText:SetText(string.format(
                "%d sélectionné%s  |  EV totale : %s%s",
                selCount,
                selCount > 1 and "s" or "",
                Data:FormatMoney(totalEV),
                etaPart
            ))
        else
            self.deSummaryText:SetText(string.format(
                "%d selected  |  Total EV: %s%s",
                selCount,
                Data:FormatMoney(totalEV),
                etaPart
            ))
        end
    end

    if self.deListTitle then
        local listCount = (selCount > 0) and selCount or total
        local etaSuffix = (listCount > 0) and (" ·" .. BuildETATag(listCount)) or ""
        self.deListTitle:SetText(TrF("Objets dans les sacs (%d)", "Items in bags (%d)", total) .. etaSuffix)
    end
end

function UI:RefreshDisenchantList()
    if not self.isInitialized or not Disenchant then
        return
    end

    local items = Disenchant.items
    local total = #items
    local visible = self:GetVisibleDERowCount()
    local maxOffset = math.max(0, total - visible)
    if self.deScrollOffset > maxOffset then
        self.deScrollOffset = maxOffset
    end

    -- Update summary, estimated DE queue time & headers
    self:UpdateDEQueueTime()
    self:UpdateDEStatus()
    self:UpdateDESessionCard()

    if total == 0 then
        local s = Disenchant:GetSessionSummary()
        if s and s.disenchanted > 0 then
            local lines = {}
            local profitLine = ""
            if s.matchedSpent > 0 then
                local pCol = (s.profitVsSpent >= 0) and "|cffA3E635" or "|cffEF4444"
                local roiStr = s.roiPct and string.format(" (%+.0f%%)", s.roiPct) or ""
                profitLine = TrF("\nCoût (%d DE) : %s  ->  Profit réel : %s%s%s|r", "\nCost (%d DE): %s  ->  Realized profit: %s%s%s|r", s.matchedCount, Data:FormatMoney(s.matchedSpent), pCol, Data:FormatMoney(s.profitVsSpent, true), roiStr)
            elseif s.luckDelta then
                local lCol = (s.luckDelta >= 0) and "|cffA3E635" or "|cffF59E0B"
                local pctStr = s.luckPct and string.format(" (%+.0f%%)", s.luckPct) or ""
                profitLine = TrF("\nEV attendue : %s  ->  RNG : %s%s%s|r", "\nExpected EV: %s  ->  RNG: %s%s%s|r", Data:FormatMoney(s.expectedEV), lCol, Data:FormatMoney(s.luckDelta, true), pctStr)
            end
            local titleTag = (s.viewMode == "DAILY")
                and Tr("Session du Jour (03h)", "Daily Session (3 AM)")
                or Tr("Session Salvateur", "Salvager Session")
            lines[#lines + 1] = TrF(
                "|cffF3F4F6%s : %d objet%s désenchanté%s  ->  |cffA3E635%s|r nets (-5%%)|r%s",
                "|cffF3F4F6%s: %d item%s disenchanted  ->  |cffA3E635%s|r net (-5%%)|r%s",
                titleTag,
                s.disenchanted,
                s.disenchanted > 1 and "s" or "",
                NS.Locale:IsFR() and (s.disenchanted > 1 and "s" or "") or Data:FormatMoney(s.totalLootNet),
                NS.Locale:IsFR() and Data:FormatMoney(s.totalLootNet) or profitLine,
                NS.Locale:IsFR() and profitLine or ""
            )
            if #s.breakdown > 0 then
                local parts = {}
                for idx = 1, math.min(6, #s.breakdown) do
                    local b = s.breakdown[idx]
                    parts[#parts + 1] = string.format("%dx %s (%s)", b.qty, b.name, Data:FormatMoney(b.netValue))
                end
                lines[#lines + 1] = "|cff9CA3AF" .. table.concat(parts, "  ·  ") .. "|r"
            end
            lines[#lines + 1] = Tr("Passez dans l'onglet « Ventes » pour mettre vos composants en vente.", "Switch to the 'Selling' tab to post your materials on the AH.")
            self.deEmptyText:SetWidth(540)
            self.deEmptyText:SetText(table.concat(lines, "\n\n"))
        else
            self.deEmptyText:SetWidth(540)
            self.deEmptyText:SetText(Tr("Aucun objet désenchantable trouvé dans vos sacs.\nAchetez des armures vertes à l'HV ou activez les filtres ci-dessus.", "No disenchantable items found in your bags.\nBuy green armor on the AH or enable the filters above."))
        end
        self.deEmptyText:Show()
    else
        self.deEmptyText:Hide()
    end

    local firstTarget = Disenchant:GetFirstCheckedItem()
    local highlightTarget = (firstTarget ~= nil) and (Core.db and Core.db.settings.deWheelEnabled)
    local inCombat = (InCombatLockdown and InCombatLockdown()) and true or false

    for i = 1, #self.deRows do
        local row = self.deRows[i]
        local dataIdx = self.deScrollOffset + i
        local item = (i <= visible) and items[dataIdx] or nil

        if item then
            row.item = item
            row.isDETarget = (highlightTarget and item == firstTarget)
            row.checkbox:SetChecked(item.checked)
            row.icon:SetTexture(item.texture or "Interface\\Icons\\INV_Misc_QuestionMark")

            local posTag = TrF(" |cff6B7280(S%d:%d)|r", " |cff6B7280(B%d:%d)|r", item.bag, item.slot)
            row.nameText:SetText((item.itemLink or item.itemName or Tr("Objet", "Item")) .. posTag)
            row.ilvlText:SetText(tostring(item.itemLevel or "?"))

            if item.ev and item.ev > 0 then
                if item.isNpcBetter then
                    row.valueText:SetText(TrF(
                        "|cffF59E0BPNJ > DE|r  %s / |cffF59E0B%s|r",
                        "|cffF59E0BVendor > DE|r  %s / |cffF59E0B%s|r",
                        Data:FormatMoney(item.sellPrice),
                        Data:FormatMoney(item.ev)
                    ))
                else
                    row.valueText:SetText(string.format(
                        "|cff9CA3AF%s|r / |cffA3E635%s|r",
                        Data:FormatMoney(item.sellPrice),
                        Data:FormatMoney(item.ev)
                    ))
                end
            else
                row.valueText:SetText(string.format("|cff9CA3AF%s|r / |cff6B7280—|r", Data:FormatMoney(item.sellPrice)))
            end

            -- Highlight first checked target for wheel DE
            if row.isDETarget then
                if row.SetBackdropBorderColor then
                    row:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
                end
                row.bg:SetColorTexture(COLORS.accentFill[1], COLORS.accentFill[2], COLORS.accentFill[3], 0.65)
            else
                if row.SetBackdropBorderColor then
                    row:SetBackdropBorderColor(0, 0, 0, 0)
                end
                if row.isAlt then
                    row.bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.55)
                else
                    row.bg:SetColorTexture(0, 0, 0, 0)
                end
            end

            -- Style and bind individual secure DE button (only out of combat)
            if item.isNpcBetter then
                ApplyDarkBackdrop(row.deBtn, COLORS.amberFill, COLORS.amber)
                row.deBtn.label:SetTextColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
            else
                ApplyDarkBackdrop(row.deBtn, COLORS.accentFill, COLORS.accent)
                row.deBtn.label:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
            end
            if not inCombat then
                row.deBtn:SetAttribute("macrotext", Disenchant:BuildMacroText(item.bag, item.slot))
            end

            row:Show()
        else
            row.item = nil
            row.isDETarget = false
            if row.SetBackdropBorderColor then
                row:SetBackdropBorderColor(0, 0, 0, 0)
            end
            if not inCombat then
                row.deBtn:SetAttribute("macrotext", "")
            end
            row:Hide()
        end
    end

    -- Update custom scrollbar thumb
    if self.deScrollThumb and self.deScrollTrack then
        if total > visible then
            local trackH = self.deScrollTrack:GetHeight() or 460
            local thumbH = math.max(20, math.floor(trackH * (visible / total)))
            local ratio = (maxOffset > 0) and (self.deScrollOffset / maxOffset) or 0
            local topOffset = math.floor((trackH - thumbH - 2) * ratio) + 1
            self.deScrollThumb:SetHeight(thumbH)
            self.deScrollThumb:ClearAllPoints()
            self.deScrollThumb:SetPoint("TOP", self.deScrollTrack, "TOP", 0, -topOffset)
            self.deScrollThumb:Show()
        else
            self.deScrollThumb:Hide()
        end
    end
end

