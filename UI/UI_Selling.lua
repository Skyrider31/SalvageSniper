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

local function FormatMailCountdown(sec)
    sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
    if sec >= 3600 then
        local h = math.floor(sec / 3600)
        local m = math.floor((sec % 3600) / 60)
        return string.format("%dh%02dm", h, m)
    end
    local m = math.floor(sec / 60)
    local s = sec % 60
    return string.format("%02d:%02d", m, s)
end

local function BuildSoldSummaryLine(owned)
    local soldCount = owned and owned.soldCount or 0
    if soldCount <= 0 then
        return Tr("Vendu (boîte) : 0  ->  |cff6B7280", "Sold (mail): 0  ->  |cff6B7280") .. Data:FormatMoney(0) .. "|r"
    end
    local soldUnits = owned.soldUnits or 0
    local soldNet = owned.soldNet or 0
    local etaSuffix = ""
    local eta = Selling and Selling:GetSoldDeliveryETA()
    if eta then
        if eta.allRem <= 0 then
            etaSuffix = Tr("  ·  |cffA3E635tout prêt !|r", "  ·  |cffA3E635all ready!|r")
        else
            local clockStr = date and date("%H:%M", eta.allAt) or ""
            local clockTag = (clockStr ~= "") and (" |cff6B7280(" .. clockStr .. ")|r") or ""
            etaSuffix = TrF(
                "  ·  tout dans |cffF3F4F6%s|r%s",
                "  ·  all in |cffF3F4F6%s|r%s",
                FormatMailCountdown(eta.allRem),
                clockTag
            )
        end
    end
    return TrF(
        "Vendu (boîte) : |cff60A5FA%d|r (%d u.)  ->  |cff60A5FA+%s|r nets%s",
        "Sold (mail): |cff60A5FA%d|r (%d u.)  ->  |cff60A5FA+%s|r net%s",
        soldCount,
        soldUnits,
        Data:FormatMoney(soldNet),
        etaSuffix
    )
end

local function FormatSoldRowCountdown(o)
    if o and o.deliverAt and o.deliverAt > 0 then
        local rem = math.max(0, o.deliverAt - time())
        if rem <= 0 then
            return Tr("|cffA3E635Prêt (Boîte)|r", "|cffA3E635Ready (Mail)|r")
        end
        return "|cff60A5FA" .. Tr("Boîte ", "Mail ") .. FormatMailCountdown(rem) .. "|r"
    end
    return "|cff60A5FA" .. ((o and o.timeLeftLabel) or Tr("En route", "In transit")) .. "|r"
end

-- ============================================================================
-- TAB 3: Selling & Undercut Helper (Ventes)
-- ============================================================================
function UI:BuildSellingTab(parent)
    -- 1. Top Financial Summary Card (Bags + Active AH + Pending Mail + Total Net Worth)
    local sumCard = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    sumCard:SetHeight(84)
    sumCard:SetPoint("TOPLEFT", 10, -6)
    sumCard:SetPoint("TOPRIGHT", -10, -6)
    ApplyDarkBackdrop(sumCard, COLORS.surface, COLORS.border)
    sumCard:EnableMouse(true)
    self.sellSummaryCard = sumCard

    local bagLineText = sumCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    bagLineText:SetPoint("TOPLEFT", 10, -6)
    bagLineText:SetJustifyH("LEFT")
    bagLineText:SetText("En sacs : 0 compos  ->  |cffA3E635" .. Data:FormatMoney(0) .. "|r nets")
    bagLineText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.sellBagLineText = bagLineText

    local ownedLineText = sumCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    ownedLineText:SetPoint("TOPLEFT", 10, -24)
    ownedLineText:SetJustifyH("LEFT")
    ownedLineText:SetText("En vente HV : 0 ench.  ->  |cffA3E635" .. Data:FormatMoney(0) .. "|r nets")
    ownedLineText:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self.sellOwnedLineText = ownedLineText

    local soldLineText = sumCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    soldLineText:SetPoint("TOPLEFT", 10, -42)
    soldLineText:SetJustifyH("LEFT")
    soldLineText:SetText("Vendu (boîte aux lettres) : 0  ->  |cff60A5FA" .. Data:FormatMoney(0) .. "|r nets")
    soldLineText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.sellSoldLineText = soldLineText

    local totalLineText = sumCard:CreateFontString(nil, "OVERLAY", FONT_TITLE)
    totalLineText:SetPoint("BOTTOMLEFT", 10, 7)
    totalLineText:SetJustifyH("LEFT")
    totalLineText:SetText("Or total estimé : |cffD9F99D" .. Data:FormatMoney(0) .. "|r")
    totalLineText:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self.sellNetGainText = totalLineText

    sumCard:SetScript("OnEnter", function(self)
        if not Selling then return end
        local pocketGold = (GetMoney and GetMoney()) or 0
        local _, _, checkedNet = Selling:GetFinancialSummary()
        local owned = Selling:GetOwnedSummary()
        local ownedNet = owned and owned.totalNet or 0
        local soldNet = owned and owned.soldNet or 0
        local grandTotal = pocketGold + checkedNet + ownedNet + soldNet

        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(Tr("Bilan estimé de votre or total", "Estimated Total Gold Summary"), 0.64, 0.90, 0.21)
        GameTooltip:AddDoubleLine(Tr("Or actuel sur vous :", "Current gold on hand:"), Data:FormatMoney(pocketGold), 0.85, 0.87, 0.90, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("Compos en sacs (-5% HV) :", "Materials in bags (-5% AH):"), Data:FormatMoney(checkedNet), 0.75, 0.78, 0.82, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("Enchères actives HV (-5% HV) :", "Active AH listings (-5% AH):"), Data:FormatMoney(ownedNet), 0.75, 0.78, 0.82, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("Vendu en route boîte (-5% HV) :", "Sold pending mail (-5% AH):"), Data:FormatMoney(soldNet), 0.38, 0.65, 0.98, 1, 1, 1)
        local eta = Selling:GetSoldDeliveryETA()
        if eta then
            if eta.nextRem > 0 and eta.nextRem < eta.allRem then
                local nextClock = date and date("%H:%M", eta.nextAt) or ""
                GameTooltip:AddDoubleLine(
                    Tr("  Prochaine livraison :", "  Next mail arrives:"),
                    string.format("%s%s", FormatMailCountdown(eta.nextRem), nextClock ~= "" and (" (" .. nextClock .. ")") or ""),
                    0.60, 0.65, 0.72, 0.85, 0.88, 0.92
                )
            end
            if eta.allRem <= 0 then
                GameTooltip:AddDoubleLine(
                    Tr("  Tout récupérable :", "  All gold ready:"),
                    Tr("|cffA3E635Tout prêt en boîte !|r", "|cffA3E635All ready in mailbox!|r"),
                    0.60, 0.65, 0.72, 1, 1, 1
                )
            else
                local allClock = date and date("%H:%M", eta.allAt) or ""
                GameTooltip:AddDoubleLine(
                    Tr("  Tout récupérable dans :", "  All gold ready in:"),
                    string.format("|cff60A5FA%s|r%s", FormatMailCountdown(eta.allRem), allClock ~= "" and (" |cff9CA3AF(" .. allClock .. ")|r") or ""),
                    0.60, 0.65, 0.72, 1, 1, 1
                )
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(Tr("Or total estimé :", "Est. total gold:"), "|cffA3E635" .. Data:FormatMoney(grandTotal) .. "|r", 0.64, 0.90, 0.21, 1, 1, 1)
        GameTooltip:Show()
    end)
    sumCard:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local priceAgeText = sumCard:CreateFontString(nil, "OVERLAY", FONT_SUB)
    priceAgeText:SetPoint("TOPRIGHT", -10, -7)
    priceAgeText:SetJustifyH("RIGHT")
    priceAgeText:SetText(Tr("Prix : Jamais", "Prices: Never"))
    priceAgeText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.sellPriceAgeText = priceAgeText

    local pocketRightText = sumCard:CreateFontString(nil, "OVERLAY", FONT_SUB)
    pocketRightText:SetPoint("TOPRIGHT", -10, -24)
    pocketRightText:SetJustifyH("RIGHT")
    pocketRightText:SetText(Tr("Sur vous : |cffF3F4F6", "On hand: |cffF3F4F6") .. Data:FormatMoney(0) .. "|r")
    pocketRightText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.sellPocketText = pocketRightText

    local refreshPricesBtn = self:BindText(CreateFlatButton(sumCard, 126, 24, "Actualiser prix"), "Actualiser prix", "Refresh prices")
    refreshPricesBtn:SetPoint("BOTTOMRIGHT", -8, 6)
    refreshPricesBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
    refreshPricesBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(Tr("Actualiser les prix HV & ventes actives", "Refresh AH prices & active listings"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(TrF("Lance un scan rapide des %d composants et met à jour la liste de vos enchères en cours et vendues.", "Scans all %d materials and refreshes your active & sold auctions.", #Data.MATERIALS), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end
    refreshPricesBtn:SetScript("OnClick", function()
        if Selling then Selling:QueryOwnedAuctions() end
        local forceNeutral = (IsShiftKeyDown and IsShiftKeyDown()) and true or false
        Scanner:StartMaterialScan(forceNeutral)
    end)
    self.sellRefreshPricesBtn = refreshPricesBtn

    -- 2. Optional Essence Arbitrage Synergy Banner (dynamically shown/hidden)
    local arbBanner = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    arbBanner:SetHeight(26)
    arbBanner:SetPoint("TOPLEFT", sumCard, "BOTTOMLEFT", 0, -5)
    arbBanner:SetPoint("TOPRIGHT", sumCard, "BOTTOMRIGHT", 0, -5)
    ApplyDarkBackdrop(arbBanner, COLORS.amberFill, COLORS.amber)
    arbBanner:EnableMouse(true)

    local arbQueueBtn = self:BindText(CreateFlatButton(arbBanner, 56, 20, "File ->"), "File ->", "Queue ->")
    arbQueueBtn:SetPoint("RIGHT", -4, 0)
    arbQueueBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.amber, COLORS.accent, COLORS.amber, COLORS.accent)
    arbQueueBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(Tr("Ouvrir la file de conversion", "Open Essence Convert Queue"), 0.96, 0.62, 0.04)
        GameTooltip:AddLine(Tr("Bascule sur le sous-onglet « Convert. » pour convertir tes essences en masse à la molette (fonctionne même HV ouvert).", "Switches to the 'Convert' sub-tab to mass-convert your essences with the mouse wheel (works even with the AH open)."), 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end
    arbQueueBtn:SetScript("OnClick", function()
        UI.sellSubTab = "CONVERT"
        UI.sellScrollOffset = 0
        if Selling then Selling:UpdateWheelBindings() end
        UI:UpdateDEWheelPassThrough()
        UI:UpdateSellFooter()
        UI:RefreshSellingList()
    end)
    self.sellBannerQueueBtn = arbQueueBtn

    -- Direct 1-click SecureActionButton on the banner (/use item:<id>, works with AH open!)
    local arbConvBtn = CreateFrame("Button", "SalvageSniperBannerConvertBtn", arbBanner, SECURE_BACKDROP_TEMPLATE)
    arbConvBtn:SetSize(112, 20)
    arbConvBtn:SetPoint("RIGHT", arbQueueBtn, "LEFT", -4, 0)
    ApplyDarkBackdrop(arbConvBtn, COLORS.accentFill, COLORS.accent)
    arbConvBtn:RegisterForClicks("LeftButtonUp")
    arbConvBtn:SetAttribute("type", "macro")
    arbConvBtn:SetAttribute("macrotext", "")

    local arbConvLbl = arbConvBtn:CreateFontString(nil, "OVERLAY", FONT_SUB)
    arbConvLbl:SetPoint("CENTER", 0, 0)
    arbConvLbl:SetText(Tr("Convertir (0)", "Convert (0)"))
    arbConvLbl:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    arbConvBtn.label = arbConvLbl

    arbConvBtn:SetScript("OnEnter", function(self)
        self:SetBackdropColor(COLORS.accentHover[1], COLORS.accentHover[2], COLORS.accentHover[3], 1)
        local target = Selling and Selling:GetFirstRecommendedConvertItem()
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(Tr("Conversion rapide d'essence (1 clic)", "Quick Essence Convert (1 click)"), 0.64, 0.90, 0.21)
        if target then
            local actionStr = (target.action == "COMBINE")
                and TrF("Combiner 3x %s -> 1x %s", "Combine 3x %s -> 1x %s", target.sourceName, target.targetName)
                or TrF("Diviser 1x %s -> 3x %s", "Split 1x %s -> 3x %s", target.sourceName, target.targetName)
            GameTooltip:AddLine(actionStr, 0.95, 0.96, 0.97, true)
            GameTooltip:AddLine(TrF("Conversions restantes : x%d", "Remaining conversions: x%d", target.clicks or 0), 0.78, 0.81, 0.85)
        end
        GameTooltip:AddLine(Tr("Fonctionne même avec l'HV ouvert et sans bouger la souris (insensible aux addons de sacs).", "Works even with the AH open and without moving your mouse (immune to bag-addon shifting)."), 0.64, 0.90, 0.21, true)
        GameTooltip:Show()
    end)
    arbConvBtn:SetScript("OnLeave", function(self)
        self:SetBackdropColor(COLORS.accentFill[1], COLORS.accentFill[2], COLORS.accentFill[3], 1)
        GameTooltip:Hide()
    end)
    self.sellBannerConvertBtn = arbConvBtn

    local arbText = arbBanner:CreateFontString(nil, "OVERLAY", FONT_SUB)
    arbText:SetPoint("LEFT", 8, 0)
    arbText:SetPoint("RIGHT", arbConvBtn, "LEFT", -6, 0)
    arbText:SetJustifyH("LEFT")
    if arbText.SetWordWrap then
        arbText:SetWordWrap(false)
    end
    arbText:SetTextColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
    arbBanner.text = arbText

    arbBanner:SetScript("OnEnter", function(self)
        if not Selling or #Selling.arbitrageTips == 0 then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(Tr("Opportunités de conversion d'essences en sacs", "Bag Essence Conversion Opportunities"), 0.96, 0.62, 0.04)
        for _, tip in ipairs(Selling.arbitrageTips) do
            GameTooltip:AddLine("• " .. tip.text, 0.95, 0.96, 0.97, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("Cliquez sur « Convertir » pour convertir 1 par 1, ou sur « File -> » pour utiliser la molette.", "Click 'Convert' to convert 1 by 1, or 'Queue ->' to scroll-wheel convert."), 0.64, 0.90, 0.21, true)
        GameTooltip:Show()
    end)
    arbBanner:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    arbBanner:Hide()
    self.sellArbitrageBanner = arbBanner

    -- 3. Quick Settings Bar (Undercut + Duration/Stacks + Post Wheel)
    local settingsBar = CreateFrame("Frame", nil, parent)
    settingsBar:SetHeight(84)
    settingsBar:SetPoint("TOPLEFT", sumCard, "BOTTOMLEFT", 0, -5)
    settingsBar:SetPoint("TOPRIGHT", sumCard, "BOTTOMRIGHT", 0, -5)
    self.sellSettingsBar = settingsBar

    -- Row 1: Undercut selector (Aligner | -1 pc | -1 pa | custom box + unit)
    local ucStrip = CreateFrame("Frame", nil, settingsBar, BACKDROP_TEMPLATE)
    ucStrip:SetHeight(26)
    ucStrip:SetPoint("TOPLEFT", 0, 0)
    ucStrip:SetPoint("TOPRIGHT", 0, 0)
    ApplyDarkBackdrop(ucStrip, COLORS.surfaceAlt, COLORS.border)

    local ucLabel = self:BindText(ucStrip:CreateFontString(nil, "OVERLAY", FONT_SUB), "Undercut :", "Undercut:")
    ucLabel:SetPoint("LEFT", 8, 0)
    ucLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    local ucPresets = {
        { id = "ALIGN",    fr = "0 (Aligner)",               en = "0 (Match)",                 width = 88, mode = "ALIGN",  val = 0 },
        { id = "COPPER_1", fr = "-1" .. Data.COIN_COPPER,    en = "-1" .. Data.COIN_COPPER,    width = 48, mode = "COPPER", val = 1 },
        { id = "SILVER_1", fr = "-1" .. Data.COIN_SILVER,    en = "-1" .. Data.COIN_SILVER,    width = 48, mode = "SILVER", val = 1 },
    }
    self.sellUndercutButtons = {}
    local prevUC = ucLabel
    for _, p in ipairs(ucPresets) do
        local b = self:BindText(CreateFlatButton(ucStrip, p.width, 20, p.fr), p.fr, p.en)
        b:SetPoint("LEFT", prevUC, "RIGHT", 5, 0)
        b:SetScript("OnClick", function()
            Core.db.undercutMode = p.mode
            Core.db.undercutValue = p.val
            UI:UpdateSellControls()
            if Selling then Selling:ScanBags() end
        end)
        self.sellUndercutButtons[p.id] = b
        prevUC = b
    end

    -- Custom undercut unit toggle (copper / silver coin icon) + numeric input box on the right
    local ucUnitBtn = CreateFlatButton(ucStrip, 28, 20, Data.COIN_COPPER)
    ucUnitBtn:SetPoint("RIGHT", -6, 0)
    ucUnitBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Unité d'undercut personnalisé", "Custom Undercut Unit"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Cliquez pour basculer entre cuivre (pc) et argent (pa).", "Click to toggle between copper (c) and silver (s)."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end
    ucUnitBtn:SetScript("OnClick", function()
        if Core.db.undercutMode == "SILVER" then
            Core.db.undercutMode = "COPPER"
        else
            Core.db.undercutMode = "SILVER"
        end
        if (Core.db.undercutValue or 0) <= 0 then
            Core.db.undercutValue = 1
        end
        UI:UpdateSellControls()
        if Selling then Selling:ScanBags() end
    end)
    self.sellUCUnitBtn = ucUnitBtn

    local ucBox = CreateFrame("EditBox", nil, ucStrip, BACKDROP_TEMPLATE)
    ucBox:SetSize(44, 20)
    ucBox:SetPoint("RIGHT", ucUnitBtn, "LEFT", -3, 0)
    ucBox:SetAutoFocus(false)
    ucBox:SetNumeric(true)
    ucBox:SetMaxLetters(4)
    ucBox:SetJustifyH("CENTER")
    ucBox:SetFontObject(FONT_TEXT)
    ApplyDarkBackdrop(ucBox, COLORS.bg, COLORS.border)
    self.sellUCBox = ucBox

    local ucCustomLbl = self:BindText(ucStrip:CreateFontString(nil, "OVERLAY", FONT_SUB), "Perso. : -", "Custom: -")
    ucCustomLbl:SetPoint("RIGHT", ucBox, "LEFT", -5, 0)
    ucCustomLbl:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

    local function CommitCustomUndercut(self)
        local v = tonumber(self:GetText()) or 0
        if v <= 0 then
            Core.db.undercutMode = "ALIGN"
            Core.db.undercutValue = 0
        else
            if Core.db.undercutMode == "ALIGN" then
                Core.db.undercutMode = "COPPER"
            end
            Core.db.undercutValue = v
        end
        self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        UI:UpdateSellControls()
        if Selling then Selling:ScanBags() end
    end

    ucBox:SetScript("OnEditFocusGained", function(self)
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        self:HighlightText()
    end)
    ucBox:SetScript("OnEditFocusLost", CommitCustomUndercut)
    ucBox:SetScript("OnEnterPressed", function(self)
        CommitCustomUndercut(self)
        self:ClearFocus()
    end)
    ucBox:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(Core.db and Core.db.undercutValue or 1))
        self:ClearFocus()
    end)

    -- Row 2: Duration (12h / 24h / 48h) + Stack Size (Max / x5 / x1)
    local dsStrip = CreateFrame("Frame", nil, settingsBar, BACKDROP_TEMPLATE)
    dsStrip:SetHeight(26)
    dsStrip:SetPoint("TOPLEFT", 0, -29)
    dsStrip:SetPoint("TOPRIGHT", 0, -29)
    ApplyDarkBackdrop(dsStrip, COLORS.surfaceAlt, COLORS.border)

    local durLbl = self:BindText(dsStrip:CreateFontString(nil, "OVERLAY", FONT_SUB), "Durée :", "Duration:")
    durLbl:SetPoint("LEFT", 8, 0)
    durLbl:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    local durDefs = {
        { id = 1, label = "12h" },
        { id = 2, label = "24h" },
        { id = 3, label = "48h" },
    }
    self.sellDurationButtons = {}
    local prevDur = durLbl
    for _, d in ipairs(durDefs) do
        local b = CreateFlatButton(dsStrip, 44, 20, d.label)
        b:SetPoint("LEFT", prevDur, "RIGHT", 4, 0)
        b:SetScript("OnClick", function()
            Core.db.settings.sellDuration = d.id
            UI:UpdateSellControls()
        end)
        self.sellDurationButtons[d.id] = b
        prevDur = b
    end

    local stackDefs = {
        { id = "1",   label = "x1",          width = 38 },
        { id = "5",   label = "x5",          width = 38 },
        { id = "MAX", label = "Max (20/10)", width = 90 },
    }
    self.sellStackButtons = {}
    local prevStk = nil
    for _, s in ipairs(stackDefs) do
        local b = CreateFlatButton(dsStrip, s.width, 20, s.label)
        if not prevStk then
            b:SetPoint("RIGHT", -6, 0)
        else
            b:SetPoint("RIGHT", prevStk, "LEFT", -4, 0)
        end
        b:SetScript("OnClick", function()
            Core.db.settings.sellStackMode = s.id
            UI:UpdateSellControls()
            if Selling then Selling:ScanBags() end
        end)
        self.sellStackButtons[s.id] = b
        prevStk = b
    end

    local stkLbl = self:BindText(dsStrip:CreateFontString(nil, "OVERLAY", FONT_SUB), "Piles :", "Stacks:")
    stkLbl:SetPoint("RIGHT", prevStk, "LEFT", -6, 0)
    stkLbl:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    -- Row 3: Poster / Annuler à la molette + 4-way modifier selector
    local sellWheelStrip = CreateFrame("Frame", nil, settingsBar, BACKDROP_TEMPLATE)
    sellWheelStrip:SetHeight(26)
    sellWheelStrip:SetPoint("TOPLEFT", 0, -58)
    sellWheelStrip:SetPoint("TOPRIGHT", 0, -58)
    ApplyDarkBackdrop(sellWheelStrip, COLORS.surfaceAlt, COLORS.border)

    local sellWheelCheck = CreateMinimalCheckbox(sellWheelStrip, 15)
    sellWheelCheck:SetPoint("LEFT", 8, 0)
    self.sellWheelCheck = sellWheelCheck

    local sellWheelLblBtn = CreateFrame("Button", nil, sellWheelStrip)
    sellWheelLblBtn:SetSize(222, 22)
    sellWheelLblBtn:SetPoint("LEFT", sellWheelCheck, "RIGHT", 6, 0)
    local sellWheelLbl = self:BindText(sellWheelLblBtn:CreateFontString(nil, "OVERLAY", FONT_TEXT), "Poster / Annuler / Convertir molette", "Wheel Post / Cancel / Convert")
    sellWheelLbl:SetPoint("LEFT", 0, 0)
    sellWheelLbl:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)

    local function ToggleSellWheel()
        Core.db.settings.sellWheelEnabled = not Core.db.settings.sellWheelEnabled
        if Selling then
            if not Core.db.settings.sellWheelEnabled then
                Selling:ClearWheelBindings()
            else
                Selling:UpdateWheelBindings()
            end
        end
        UI:UpdateSellControls()
        UI:UpdateSellFooter()
        UI:RefreshSellingList()
    end
    sellWheelCheck:SetScript("OnClick", ToggleSellWheel)
    sellWheelLblBtn:SetScript("OnClick", ToggleSellWheel)

    local modDefs = {
        { id = "SHIFT",  fr = "Shift",  en = "Shift", width = 50, tipFr = "Shift + Molette", tipEn = "Shift + Scroll" },
        { id = "CTRL",   fr = "Ctrl",   en = "Ctrl",  width = 46, tipFr = "Ctrl + Molette (recommandé)", tipEn = "Ctrl + Scroll (recommended)" },
        { id = "NONE",   fr = "Survol", en = "Hover", width = 58, tipFr = "Aucune touche : au survol de cette fenêtre", tipEn = "No key needed: while hovering this window" },
        { id = "DIRECT", fr = "Libre",  en = "Free",  width = 50, tipFr = "Aucune touche : partout à l'écran à l'HV", tipEn = "No key needed: anywhere on screen at AH" },
    }
    self.sellWheelModButtons = {}
    local prevM = nil
    for _, def in ipairs(modDefs) do
        local mBtn = self:BindText(CreateFlatButton(sellWheelStrip, def.width, 20, def.fr), def.fr, def.en)
        if not prevM then
            mBtn:SetPoint("RIGHT", -6, 0)
        else
            mBtn:SetPoint("RIGHT", prevM, "LEFT", -4, 0)
        end
        mBtn.onEnterTooltip = function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(Tr("Modificateur Vente : ", "Selling modifier: ") .. Tr(def.fr, def.en), 0.64, 0.90, 0.21)
            GameTooltip:AddLine(Tr(def.tipFr, def.tipEn), 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end
        mBtn:SetScript("OnClick", function()
            Core.db.settings.sellWheelModifier = def.id
            if Selling then Selling:UpdateWheelBindings() end
            UI:UpdateSellControls()
            UI:UpdateSellFooter()
            UI:RefreshSellingList()
        end)
        self.sellWheelModButtons[def.id] = mBtn
        prevM = mBtn
    end

    local mHint = self:BindText(sellWheelStrip:CreateFontString(nil, "OVERLAY", FONT_SUB), "Modif. :", "Mod:")
    mHint:SetPoint("RIGHT", prevM, "LEFT", -6, 0)
    mHint:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

    -- 4. Bottom Sell Wheel Footer
    local sellFooter = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    sellFooter:SetHeight(22)
    sellFooter:SetPoint("BOTTOMLEFT", 10, 8)
    sellFooter:SetPoint("BOTTOMRIGHT", -10, 8)
    ApplyDarkBackdrop(sellFooter, COLORS.surface, COLORS.border)

    local sDot = sellFooter:CreateTexture(nil, "OVERLAY")
    sDot:SetSize(6, 6)
    sDot:SetPoint("LEFT", 8, 0)
    sDot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    sellFooter.dot = sDot

    local sText = sellFooter:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    sText:SetPoint("LEFT", sDot, "RIGHT", 6, 0)
    sText:SetPoint("RIGHT", -8, 0)
    sText:SetJustifyH("LEFT")
    sellFooter.text = sText
    sellFooter:Hide()
    self.sellWheelFooter = sellFooter

    -- 4B. Collapsible Essence Arbitrage Panel (Conversion Essences) inside Ventes tab
    self:BuildEssenceHintBox(parent, settingsBar)

    -- 5. Scrollable Bag Components List Panel
    local panel = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    panel:SetPoint("TOPLEFT", self.essenceContainer, "BOTTOMLEFT", 0, -6)
    panel:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, 10)
    ApplyDarkBackdrop(panel, COLORS.surface, COLORS.border)
    self.sellListPanel = panel

    local header = CreateFrame("Frame", nil, panel)
    header:SetHeight(26)
    header:SetPoint("TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", 0, 0)

    -- Segmented sub-view selector: En sacs (N) | En vente (N) | Convert. (N)
    local bagsTabBtn = CreateFlatButton(header, 86, 20, "En sacs (0)")
    bagsTabBtn:SetPoint("LEFT", 6, 0)
    bagsTabBtn:SetScript("OnClick", function()
        UI.sellSubTab = "BAGS"
        UI.sellScrollOffset = 0
        if Selling then Selling:UpdateWheelBindings() end
        UI:UpdateDEWheelPassThrough()
        UI:UpdateSellFooter()
        UI:RefreshSellingList()
    end)
    self.sellBagsSubBtn = bagsTabBtn

    local ownedTabBtn = CreateFlatButton(header, 112, 20, "En vente (0)")
    ownedTabBtn:SetPoint("LEFT", bagsTabBtn, "RIGHT", 4, 0)
    ownedTabBtn:SetScript("OnClick", function()
        UI.sellSubTab = "OWNED"
        UI.sellScrollOffset = 0
        if Selling then
            Selling:QueryOwnedAuctions()
            Selling:UpdateWheelBindings()
        end
        UI:UpdateDEWheelPassThrough()
        UI:UpdateSellFooter()
        UI:RefreshSellingList()
    end)
    self.sellOwnedSubBtn = ownedTabBtn

    local convertTabBtn = CreateFlatButton(header, 96, 20, "Convert. (0)")
    convertTabBtn:SetPoint("LEFT", ownedTabBtn, "RIGHT", 4, 0)
    convertTabBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("File de conversion d'essences (3:1)", "Essence Conversion Queue (3:1)"), 0.96, 0.62, 0.04)
        GameTooltip:AddLine(Tr("Convertis tes essences inférieures <-> supérieures à la molette ou en 1 clic, même avec l'HV ouvert et sans souci de déplacement dans les sacs.", "Convert lesser <-> greater essences with the mouse wheel or 1 click—works even with the AH open and immune to bag-addon shifting."), 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
    end
    convertTabBtn:SetScript("OnClick", function()
        UI.sellSubTab = "CONVERT"
        UI.sellScrollOffset = 0
        if Selling then
            Selling:ScanBags()
            Selling:UpdateWheelBindings()
        end
        UI:UpdateDEWheelPassThrough()
        UI:UpdateSellFooter()
        UI:RefreshSellingList()
    end)
    self.sellConvertSubBtn = convertTabBtn

    local refBagBtn = self:BindText(CreateFlatButton(header, 66, 18, "Actualiser"), "Actualiser", "Refresh")
    refBagBtn:SetPoint("RIGHT", -6, 0)
    refBagBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.muted)
    refBagBtn:SetScript("OnClick", function()
        if Selling then
            Selling:ScanBags()
            Selling:QueryOwnedAuctions()
        end
        if UI.sellSubTab == "OWNED" and Core:IsAHOpen() then
            if Scanner and Scanner.mode == "IDLE" then
                Scanner:StartMaterialScan()
            elseif Selling then
                Selling:QueueUndercutDepthScan(true)
            end
        end
    end)

    -- OWNED sub-tab header controls: Annuler UC (N) + quick filter pills (Tous | UC | Vendus)
    local cancelUCBtn = CreateFlatButton(header, 108, 20, Tr("Annuler UC (0)", "Cancel UC (0)"))
    cancelUCBtn:SetPoint("RIGHT", refBagBtn, "LEFT", -4, 0)
    cancelUCBtn:SetStyle(COLORS.bg, COLORS.dangerFill, COLORS.border, COLORS.danger, COLORS.dim)
    cancelUCBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Annuler le prochain undercut (1 clic)", "Cancel Next Undercut (1 click)"), 0.94, 0.27, 0.27)
        GameTooltip:AddLine(Tr("Annule 1 enchère dépassée (la plus rentable en premier). Récupérez ensuite les objets à la boîte aux lettres pour les remettre en vente.", "Cancels 1 undercut auction (highest value first). Retrieve the items from your mailbox to repost them."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(Tr("Astuce : activez la molette ci-dessus pour enchaîner les annulations au scroll.", "Tip: enable wheel mode above to rapidly cancel undercuts by scrolling."), 0.64, 0.90, 0.21, true)
        GameTooltip:Show()
    end
    cancelUCBtn:SetScript("OnClick", function()
        if Selling then Selling:CancelNextUndercut(false) end
    end)
    cancelUCBtn:Hide()
    self.sellCancelUCBtn = cancelUCBtn

    local ownedFilterDefs = {
        { id = "SOLD",     fr = "Vendus", en = "Sold", width = 46 },
        { id = "UNDERCUT", fr = "UC",     en = "UC",   width = 28 },
        { id = "ALL",      fr = "Tous",   en = "All",  width = 36 },
    }
    self.sellOwnedFilterButtons = {}
    local prevF = cancelUCBtn
    for idx, fDef in ipairs(ownedFilterDefs) do
        local fBtn = self:BindText(CreateFlatButton(header, fDef.width, 18, fDef.fr), fDef.fr, fDef.en)
        fBtn:SetPoint("RIGHT", prevF, "LEFT", (idx == 1) and -5 or -3, 0)
        fBtn:SetScript("OnClick", function()
            if Selling then
                Selling.ownedFilter = fDef.id
                UI.sellScrollOffset = 0
                UI:RefreshSellingList()
            end
        end)
        fBtn:Hide()
        self.sellOwnedFilterButtons[fDef.id] = fBtn
        prevF = fBtn
    end

    -- CONVERT sub-tab header controls: Auto (Rentable) | Aucun
    local convNoneBtn = self:BindText(CreateFlatButton(header, 48, 18, "Aucun"), "Aucun", "None")
    convNoneBtn:SetPoint("RIGHT", refBagBtn, "LEFT", -4, 0)
    convNoneBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
    convNoneBtn:SetScript("OnClick", function()
        if Selling then Selling:ApplyConvertQuickSelect("NONE") end
    end)
    convNoneBtn:Hide()
    self.sellConvNoneBtn = convNoneBtn

    local convAutoBtn = self:BindText(CreateFlatButton(header, 102, 18, "Auto (Rentable)"), "Auto (Rentable)", "Auto (Profitable)")
    convAutoBtn:SetPoint("RIGHT", convNoneBtn, "LEFT", -4, 0)
    convAutoBtn:SetStyle(COLORS.amberFill, COLORS.accentFill, COLORS.amber, COLORS.accent, COLORS.amber, COLORS.accent)
    convAutoBtn:SetScript("OnClick", function()
        if Selling then Selling:ApplyConvertQuickSelect("AUTO") end
    end)
    convAutoBtn:Hide()
    self.sellConvAutoBtn = convAutoBtn

    local uncheckBtn = self:BindText(CreateFlatButton(header, 46, 18, "Aucun"), "Aucun", "None")
    uncheckBtn:SetPoint("RIGHT", refBagBtn, "LEFT", -4, 0)
    uncheckBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
    uncheckBtn:SetScript("OnClick", function()
        if Selling then Selling:SetAllChecked(false) end
    end)
    self.sellUncheckBtn = uncheckBtn

    local checkBtn = self:BindText(CreateFlatButton(header, 38, 18, "Tout"), "Tout", "All")
    checkBtn:SetPoint("RIGHT", uncheckBtn, "LEFT", -4, 0)
    checkBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.muted)
    checkBtn:SetScript("OnClick", function()
        if Selling then Selling:SetAllChecked(true) end
    end)
    self.sellCheckBtn = checkBtn

    -- Discrete toggle: Infobulles prix HV (SalvageSniperDB.enableTooltip)
    local ttLblBtn = CreateFrame("Button", nil, header)
    ttLblBtn:SetSize(92, 18)
    ttLblBtn:SetPoint("RIGHT", checkBtn, "LEFT", -4, 0)
    local ttLbl = self:BindText(ttLblBtn:CreateFontString(nil, "OVERLAY", FONT_SUB), "Infobulles HV", "AH Tooltips")
    ttLbl:SetPoint("RIGHT", 0, 0)
    ttLbl:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.sellTTLblBtn = ttLblBtn

    local ttCheck = CreateMinimalCheckbox(header, 14)
    ttCheck:SetPoint("RIGHT", ttLblBtn, "LEFT", -4, 0)
    self.sellTooltipCheck = ttCheck

    local function ToggleTooltipSetting()
        Core.db.enableTooltip = not (Core.db.enableTooltip ~= false)
        UI:UpdateSellControls()
    end
    ttCheck:SetScript("OnClick", ToggleTooltipSetting)
    ttLblBtn:SetScript("OnClick", ToggleTooltipSetting)
    ttLblBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Infobulles prix HV (/ss tooltip)", "AH Price Tooltips (/ss tooltip)"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Affiche automatiquement le prix HV, l'undercut, le gain net et l'arbitrage d'essences dans l'infobulle native des composants.", "Automatically shows AH price, undercut, net revenue and essence arbitrage in native material tooltips."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    ttLblBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local div = panel:CreateTexture(nil, "ARTWORK")
    div:SetHeight(1)
    div:SetPoint("TOPLEFT", 1, -26)
    div:SetPoint("TOPRIGHT", -1, -26)
    div:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)

    -- Column headers for "En sacs" (602px usable row width)
    local colBar = CreateFrame("Frame", nil, panel)
    colBar:SetHeight(18)
    colBar:SetPoint("TOPLEFT", 4, -27)
    colBar:SetPoint("TOPRIGHT", -14, -27)
    self.sellBagsColBar = colBar

    local function AddCol(parentBar, fr, en, x, width, align)
        local fs = UI:BindText(parentBar:CreateFontString(nil, "OVERLAY", FONT_SUB), fr, en)
        fs:SetPoint("LEFT", x, 0)
        fs:SetWidth(width)
        fs:SetJustifyH(align or "LEFT")
        fs:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    end

    AddCol(colBar, "Sel.", "Sel.", 2, 28, "CENTER")
    AddCol(colBar, "Composant (Qté)", "Material (Qty)", 32, 208, "LEFT")
    AddCol(colBar, "HV -> Ton prix", "AH -> Your price", 244, 138, "RIGHT")
    AddCol(colBar, "Piles", "Stacks", 386, 64, "CENTER")
    AddCol(colBar, "Net (-5%)", "Net (-5%)", 454, 78, "RIGHT")
    AddCol(colBar, "Action", "Action", 536, 62, "CENTER")

    -- Column headers for "En vente HV" (602px usable row width)
    local ownedColBar = CreateFrame("Frame", nil, panel)
    ownedColBar:SetHeight(18)
    ownedColBar:SetPoint("TOPLEFT", 4, -27)
    ownedColBar:SetPoint("TOPRIGHT", -14, -27)
    ownedColBar:Hide()
    self.sellOwnedColBar = ownedColBar

    AddCol(ownedColBar, "Objet (Qté)", "Item (Qty)", 4, 218, "LEFT")
    AddCol(ownedColBar, "Ton prix / Min HV", "Your price / AH Min", 226, 146, "RIGHT")
    AddCol(ownedColBar, "Temps", "Time", 376, 74, "CENTER")
    AddCol(ownedColBar, "Net (-5%)", "Net (-5%)", 454, 78, "RIGHT")
    AddCol(ownedColBar, "Action", "Action", 536, 62, "CENTER")

    -- Column headers for "Convertir" (602px usable row width)
    local convertColBar = CreateFrame("Frame", nil, panel)
    convertColBar:SetHeight(18)
    convertColBar:SetPoint("TOPLEFT", 4, -27)
    convertColBar:SetPoint("TOPRIGHT", -14, -27)
    convertColBar:Hide()
    self.sellConvertColBar = convertColBar

    AddCol(convertColBar, "Sel.", "Sel.", 2, 28, "CENTER")
    AddCol(convertColBar, "Conversion d'essence", "Essence Conversion", 32, 260, "LEFT")
    AddCol(convertColBar, "En sacs (Clics)", "In bags (Clicks)", 296, 114, "RIGHT")
    AddCol(convertColBar, "Gain net (-5%)", "Net Gain (-5%)", 414, 110, "RIGHT")
    AddCol(convertColBar, "Action", "Action", 528, 70, "CENTER")

    local listArea = CreateFrame("Frame", nil, panel)
    listArea:SetPoint("TOPLEFT", 4, -46)
    listArea:SetPoint("BOTTOMRIGHT", -14, 4)
    listArea:EnableMouseWheel(true)
    listArea:SetScript("OnMouseWheel", function(_, delta)
        if UI.sellSubTab == "CONVERT" then
            UI:ScrollSellingList(-delta)
            return
        end
        if Selling and Selling:IsWheelModeEligible() and Selling:IsWheelModifierPressed() then
            if UI.sellSubTab == "OWNED" then
                Selling:CancelNextUndercut(true)
            else
                Selling:PostFirstCheckedItem(true)
            end
            return
        end
        UI:ScrollSellingList(-delta)
    end)
    self.sellListArea = listArea

    local scrollTrack = CreateFrame("Frame", nil, panel, BACKDROP_TEMPLATE)
    scrollTrack:SetWidth(6)
    scrollTrack:SetPoint("TOPRIGHT", -4, -46)
    scrollTrack:SetPoint("BOTTOMRIGHT", -4, 4)
    ApplyDarkBackdrop(scrollTrack, COLORS.bg, COLORS.border)
    self.sellScrollTrack = scrollTrack

    local scrollThumb = scrollTrack:CreateTexture(nil, "OVERLAY")
    scrollThumb:SetWidth(4)
    scrollThumb:SetPoint("TOP", scrollTrack, "TOP", 0, -1)
    scrollThumb:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.55)
    scrollThumb:Hide()
    self.sellScrollThumb = scrollThumb

    local emptyText = listArea:CreateFontString(nil, "OVERLAY", FONT_SUB)
    emptyText:SetPoint("CENTER", 0, 4)
    emptyText:SetJustifyH("CENTER")
    emptyText:SetText("Aucun composant d'enchantement trouvé dans vos sacs.\nDésenchantez des objets dans l'onglet « Désenchantement » pour remplir votre stock.")
    emptyText:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self.sellEmptyText = emptyText

    self.sellRows = {}
    self.ownedRows = {}
    self.convertRows = {}
    for i = 1, 16 do
        self.sellRows[i] = self:CreateSellingRow(listArea, i)
        self.ownedRows[i] = self:CreateOwnedAuctionRow(listArea, i)
    end
    for i = 1, 8 do
        self.convertRows[i] = self:CreateConvertRow(listArea, i)
    end
end

function UI:CreateConvertRow(parent, idx)
    local row = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    row:SetHeight(SELL_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -((idx - 1) * SELL_ROW_HEIGHT))
    row:SetPoint("TOPRIGHT", 0, -((idx - 1) * SELL_ROW_HEIGHT))
    row:EnableMouse(true)
    if row.SetBackdrop then
        row:SetBackdrop(FLAT_BACKDROP)
        row:SetBackdropColor(0, 0, 0, 0)
        row:SetBackdropBorderColor(0, 0, 0, 0)
    end

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    row.isAlt = (idx % 2 == 0)
    if row.isAlt then
        bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.55)
    else
        bg:SetColorTexture(0, 0, 0, 0)
    end
    row.bg = bg

    local cb = CreateMinimalCheckbox(row, 15)
    cb:SetPoint("LEFT", 8, 0)
    cb:SetScript("OnClick", function()
        if row.entry and Selling then
            Selling:ToggleConvertChecked(row.entry)
        end
    end)
    row.checkbox = cb

    local srcIcon = row:CreateTexture(nil, "ARTWORK")
    srcIcon:SetSize(18, 18)
    srcIcon:SetPoint("LEFT", 32, 0)
    srcIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.srcIcon = srcIcon

    local arrowText = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
    arrowText:SetPoint("LEFT", srcIcon, "RIGHT", 3, 0)
    arrowText:SetText("->")
    arrowText:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

    local dstIcon = row:CreateTexture(nil, "ARTWORK")
    dstIcon:SetSize(18, 18)
    dstIcon:SetPoint("LEFT", arrowText, "RIGHT", 3, 0)
    dstIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.dstIcon = dstIcon

    local nameText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    nameText:SetPoint("LEFT", dstIcon, "RIGHT", 7, 0)
    nameText:SetWidth(202)
    nameText:SetJustifyH("LEFT")
    if nameText.SetWordWrap then
        nameText:SetWordWrap(false)
    end
    row.nameText = nameText

    local stockText = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
    stockText:SetPoint("LEFT", 296, 0)
    stockText:SetWidth(114)
    stockText:SetJustifyH("RIGHT")
    stockText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    row.stockText = stockText

    local gainText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    gainText:SetPoint("LEFT", 414, 0)
    gainText:SetWidth(110)
    gainText:SetJustifyH("RIGHT")
    row.gainText = gainText

    -- Direct-click Secure Convert Button (/use item:<sourceItemID>, works with AH open!)
    local convBtn = CreateFrame("Button", nil, row, SECURE_BACKDROP_TEMPLATE)
    convBtn:SetSize(68, 22)
    convBtn:SetPoint("LEFT", 529, 0)
    ApplyDarkBackdrop(convBtn, COLORS.amberFill, COLORS.amber)
    convBtn:RegisterForClicks("LeftButtonUp")
    convBtn:SetAttribute("type", "macro")
    convBtn:SetAttribute("macrotext", "")

    local convLbl = convBtn:CreateFontString(nil, "OVERLAY", FONT_SUB)
    convLbl:SetPoint("CENTER", 0, 0)
    convLbl:SetText(Tr("Convertir", "Convert"))
    convLbl:SetTextColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
    convBtn.label = convLbl

    convBtn:SetScript("OnEnter", function(self)
        if row.entry and row.entry.isRecommended then
            self:SetBackdropColor(COLORS.accentHover[1], COLORS.accentHover[2], COLORS.accentHover[3], 1)
            self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        else
            self:SetBackdropColor(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], 1)
            self:SetBackdropBorderColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        end
        if row.entry then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(Tr("Convertir 1x (clic sécurisé)", "Convert 1x (secure click)"), 0.64, 0.90, 0.21)
            GameTooltip:AddLine(TrF("/use %s (fonctionne même HV ouvert)", "/use %s (works even with AH open)", row.entry.sourceName or ""), 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end
    end)
    convBtn:SetScript("OnLeave", function(self)
        if row.entry and row.entry.isRecommended then
            self:SetBackdropColor(COLORS.accentFill[1], COLORS.accentFill[2], COLORS.accentFill[3], 1)
            self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        else
            self:SetBackdropColor(COLORS.bg[1], COLORS.bg[2], COLORS.bg[3], 1)
            self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        end
        GameTooltip:Hide()
    end)
    row.convBtn = convBtn

    row:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], 0.95)
        if self.entry then
            local e = self.entry
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local title = (e.action == "COMBINE")
                and TrF("Combiner : 3x %s -> 1x %s", "Combine: 3x %s -> 1x %s", e.sourceName, e.targetName)
                or TrF("Diviser : 1x %s -> 3x %s", "Split: 1x %s -> 3x %s", e.sourceName, e.targetName)
            GameTooltip:SetText(title, e.isRecommended and 0.64 or 0.96, e.isRecommended and 0.90 or 0.62, e.isRecommended and 0.21 or 0.04)
            GameTooltip:AddDoubleLine(Tr("En sacs :", "In bags:"), string.format("%d (%s)", e.sourceCount or 0, TrF("%d clics", "%d clicks", e.clicks or 0)), 0.78, 0.81, 0.85, 1, 1, 1)
            if e.hasPrices then
                local c = (e.gainPerClick >= 0) and "|cffA3E635" or "|cffEF4444"
                GameTooltip:AddDoubleLine(Tr("Stock DE (déjà possédé, -5%) :", "Own stock / DE (-5% AH):"), string.format("%s%s (%+.1f%%)|r", c, Data:FormatMoney(e.gainPerClick, true), e.gainPct or 0), 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Total stock DE :", "Total (own stock):"), c .. Data:FormatMoney(e.totalGain, true) .. "|r", 0.78, 0.81, 0.85, 1, 1, 1)
                if e.flipPerClick ~= nil then
                    local fc = (e.flipPerClick > 0) and "|cffA3E635" or "|cffEF4444"
                    local fNote = (e.flipPerClick <= 0) and Tr(" (seuil > 5.3%)", " (needs > 5.3%)") or ""
                    GameTooltip:AddDoubleLine(Tr("Flip achat HV -> revente (-5%) :", "AH buy -> flip resell (-5%):"), string.format("%s%s (%+.1f%%)|r|cff6B7280%s|r", fc, Data:FormatMoney(e.flipPerClick, true), e.flipRoiPct or 0, fNote), 0.78, 0.81, 0.85, 1, 1, 1)
                end
            else
                GameTooltip:AddLine(Tr("Scannez les prix HV pour calculer la rentabilité.", "Scan AH prices to calculate profitability."), 0.65, 0.69, 0.74, true)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(Tr("Cochez la ligne pour l'inclure dans la file molette (compatible HV ouvert).", "Check this row to include it in the mousewheel queue (works with AH open)."), 0.64, 0.90, 0.21, true)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(self)
        if self.isConvertTarget then
            self.bg:SetColorTexture(COLORS.amberFill[1], COLORS.amberFill[2], COLORS.amberFill[3], 0.65)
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

function UI:CreateOwnedAuctionRow(parent, idx)
    local row = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    row:SetHeight(SELL_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -((idx - 1) * SELL_ROW_HEIGHT))
    row:SetPoint("TOPRIGHT", 0, -((idx - 1) * SELL_ROW_HEIGHT))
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
    row.isCancelTarget = false
    row.isUndercutRow = false

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", 4, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local nameText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    nameText:SetWidth(186)
    nameText:SetJustifyH("LEFT")
    if nameText.SetWordWrap then
        nameText:SetWordWrap(false)
    end
    row.nameText = nameText

    -- Two-line price cell: top = your unit price, bottom = cheapest AH price (+ undercut qty) / status
    local unitText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    unitText:SetPoint("TOPRIGHT", row, "TOPLEFT", 372, -3)
    unitText:SetWidth(154)
    unitText:SetJustifyH("RIGHT")
    row.unitText = unitText

    local marketText = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
    marketText:SetPoint("BOTTOMRIGHT", row, "BOTTOMLEFT", 372, 3)
    marketText:SetWidth(154)
    marketText:SetJustifyH("RIGHT")
    row.marketText = marketText

    local timeText = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
    timeText:SetPoint("LEFT", 376, 0)
    timeText:SetWidth(74)
    timeText:SetJustifyH("CENTER")
    timeText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    row.timeText = timeText

    local netText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    netText:SetPoint("LEFT", 454, 0)
    netText:SetWidth(78)
    netText:SetJustifyH("RIGHT")
    row.netText = netText

    local cancelBtn = CreateFlatButton(row, 62, 22, "Annuler")
    cancelBtn:SetPoint("LEFT", 536, 0)
    cancelBtn:SetScript("OnClick", function()
        if row.owned and Selling then
            Selling:CancelOwnedAuction(row.owned, false)
        end
    end)
    cancelBtn.onEnterTooltip = function(self)
        if not row.owned then return end
        local o = row.owned
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not Core:IsAHOpen() then
            GameTooltip:SetText(Tr("Hôtel des Ventes fermé", "Auction House closed"), 0.94, 0.27, 0.27)
            GameTooltip:AddLine(Tr("Ouvrez l'Hôtel des Ventes pour annuler cette enchère.", "Open the Auction House to cancel this auction."), 0.8, 0.8, 0.8, true)
        elseif o.isUndercut then
            GameTooltip:SetText(Tr("Enchère dépassée (Undercut)", "Auction Undercut"), 0.94, 0.27, 0.27)
            GameTooltip:AddDoubleLine(Tr("Ton prix :", "Your price:"), Data:FormatMoney(o.unitPrice, false, true), 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Min. HV actuel :", "Current AH min:"), Data:FormatMoney(o.marketLowest, false, true), 0.96, 0.62, 0.04, 1, 1, 1)
            if o.undercutAheadQty and o.undercutAheadQty > 0 then
                GameTooltip:AddDoubleLine(Tr("Items devant toi :", "Items ahead of you:"), "|cffF59E0B" .. tostring(o.undercutAheadQty) .. " u.|r", 0.96, 0.62, 0.04, 1, 1, 1)
            end
            GameTooltip:AddLine(Tr("Cliquez pour annuler cette vente (les objets iront dans votre boîte aux lettres).", "Click to cancel this listing (items will be sent to your mailbox)."), 0.75, 0.78, 0.82, true)
        else
            GameTooltip:SetText(Tr("Annuler cette enchère (1 clic)", "Cancel this auction (1 click)"), 0.96, 0.62, 0.04)
            GameTooltip:AddLine(Tr("Votre prix est actuellement le meilleur (ou non scanné). Cliquez pour annuler quand même.", "Your price is currently the lowest (or not scanned). Click to cancel anyway."), 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end
    row.cancelBtn = cancelBtn

    local soldBadge = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    soldBadge:SetPoint("LEFT", 536, 0)
    soldBadge:SetWidth(62)
    soldBadge:SetJustifyH("CENTER")
    soldBadge:SetText("|cff4ADE80VENDU|r")
    soldBadge:Hide()
    row.soldBadge = soldBadge

    row:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], COLORS.rowHover[4])
        if self.owned then
            local o = self.owned
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            if o.itemLink then
                GameTooltip.ssSuppressHook = true
                GameTooltip:SetHyperlink(o.itemLink)
                GameTooltip.ssSuppressHook = false
            else
                GameTooltip:SetText(o.itemName or "Enchère")
            end
            GameTooltip:AddLine(" ")
            if o.isSold then
                GameTooltip:AddLine(Tr("|cff4ADE80SalvageSniper — Vendu (en route boîte aux lettres)|r", "|cff4ADE80SalvageSniper — Sold (on its way to mail)|r"))
                GameTooltip:AddDoubleLine(Tr("Quantité vendue :", "Quantity sold:"), "x" .. tostring(o.quantity or 1), 0.75, 0.78, 0.82, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Prix unitaire :", "Unit price:"), Data:FormatMoney(o.unitPrice), 0.75, 0.78, 0.82, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Or net à recevoir (-5%) :", "Net gold incoming (-5%):"), "|cff60A5FA" .. Data:FormatMoney(o.totalNet) .. "|r", 0.38, 0.65, 0.98, 1, 1, 1)
                if o.timeLeftLabel then
                    GameTooltip:AddDoubleLine(Tr("Livraison boîte :", "Mail ETA:"), o.timeLeftLabel, 0.75, 0.78, 0.82, 0.38, 0.65, 0.98)
                end
            else
                GameTooltip:AddLine(Tr("|cffA3E635SalvageSniper — En vente à l'HV|r", "|cffA3E635SalvageSniper — Listed on AH|r"))
                GameTooltip:AddDoubleLine(Tr("Quantité :", "Quantity:"), "x" .. tostring(o.quantity or 1), 0.75, 0.78, 0.82, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Ton prix unitaire :", "Your unit price:"), Data:FormatMoney(o.unitPrice, false, true), 0.75, 0.78, 0.82, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Valeur brute :", "Gross value:"), Data:FormatMoney(o.totalGross), 0.75, 0.78, 0.82, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Gain net estimé (-5%) :", "Est. net payout (-5%):"), "|cffA3E635" .. Data:FormatMoney(o.totalNet) .. "|r", 0.64, 0.90, 0.21, 1, 1, 1)
                if o.marketLowest and o.marketLowest > 0 then
                    if o.isUndercut then
                        local diff = (o.unitPrice or 0) - o.marketLowest
                        GameTooltip:AddDoubleLine(Tr("Statut marché :", "Market status:"), "|cffEF4444UNDERCUT (min AH: " .. Data:FormatMoney(o.marketLowest, false, true) .. ")|r", 0.94, 0.27, 0.27, 1, 1, 1)
                        if diff > 0 then
                            GameTooltip:AddDoubleLine(Tr("Écart unitaire :", "Unit spread:"), "|cffF59E0B+" .. Data:FormatMoney(diff, false, true) .. Tr(" au-dessus|r", " above|r"), 0.75, 0.78, 0.82, 1, 1, 1)
                        end
                        if o.undercutAheadQty and o.undercutAheadQty > 0 then
                            GameTooltip:AddDoubleLine(Tr("Items devant toi (undercut) :", "Items undercutting you:"), "|cffF59E0B" .. tostring(o.undercutAheadQty) .. " u.|r", 0.96, 0.62, 0.04, 1, 1, 1)
                            if o.undercutWallCost and o.undercutWallCost > 0 then
                                GameTooltip:AddDoubleLine(Tr("Coût rachat de l'undercut :", "Cost to buy out undercut:"), Data:FormatMoney(o.undercutWallCost), 0.75, 0.78, 0.82, 0.95, 0.96, 0.97)
                            end
                        end
                    else
                        GameTooltip:AddDoubleLine(Tr("Statut marché :", "Market status:"), Tr("|cffA3E635Meilleur prix HV|r", "|cffA3E635Lowest AH price|r"), 0.64, 0.90, 0.21, 1, 1, 1)
                    end
                    if o.samePriceOtherQty and o.samePriceOtherQty > 0 then
                        GameTooltip:AddDoubleLine(Tr("Même prix (autres vendeurs) :", "Same price (other sellers):"), tostring(o.samePriceOtherQty) .. " u.", 0.75, 0.78, 0.82, 0.85, 0.87, 0.90)
                    end
                    if o.marketTotalQty and o.marketTotalQty > 0 then
                        GameTooltip:AddDoubleLine(Tr("Volume total HV :", "Total AH volume:"), tostring(o.marketTotalQty) .. " u.", 0.75, 0.78, 0.82, 0.85, 0.87, 0.90)
                    end
                else
                    GameTooltip:AddDoubleLine(Tr("Statut marché :", "Market status:"), Tr("|cff6B7280Cliquez sur « Actualiser prix » pour vérifier|r", "|cff6B7280Click 'Refresh prices' to check|r"), 0.6, 0.6, 0.6, 1, 1, 1)
                end
            end
            GameTooltip:Show()
        end
    end)

    row:SetScript("OnLeave", function(self)
        if self.isCancelTarget then
            self.bg:SetColorTexture(COLORS.dangerFill[1], COLORS.dangerFill[2], COLORS.dangerFill[3], 0.70)
        elseif self.isUndercutRow then
            self.bg:SetColorTexture(COLORS.dangerFill[1], COLORS.dangerFill[2], COLORS.dangerFill[3], 0.32)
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

function UI:CreateSellingRow(parent, idx)
    local row = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    row:SetHeight(SELL_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -((idx - 1) * SELL_ROW_HEIGHT))
    row:SetPoint("TOPRIGHT", 0, -((idx - 1) * SELL_ROW_HEIGHT))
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
    row.isSellTarget = false

    local cb = CreateMinimalCheckbox(row, 14)
    cb:SetPoint("LEFT", 7, 0)
    cb:SetScript("OnClick", function()
        if row.entry and Selling then
            Selling:ToggleItemChecked(row.entry)
        end
    end)
    row.checkbox = cb

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", 32, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local nameText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    nameText:SetWidth(182)
    nameText:SetJustifyH("LEFT")
    if nameText.SetWordWrap then
        nameText:SetWordWrap(false)
    end
    row.nameText = nameText

    local priceText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    priceText:SetPoint("LEFT", 244, 0)
    priceText:SetWidth(138)
    priceText:SetJustifyH("RIGHT")
    row.priceText = priceText

    local trendText = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
    trendText:SetPoint("LEFT", 244, -7)
    trendText:SetWidth(138)
    trendText:SetJustifyH("RIGHT")
    trendText:Hide()
    row.trendText = trendText

    -- Clickable per-row stack size override pill
    local stackBtn = CreateFlatButton(row, 64, 20, "1x1")
    stackBtn:SetPoint("LEFT", 386, 0)
    stackBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.muted)
    stackBtn.onEnterTooltip = function(self)
        if not row.entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Découpage des piles", 0.64, 0.90, 0.21)
        GameTooltip:AddLine("Configuration : " .. (row.entry.stackLabel or ""), 0.9, 0.9, 0.9)
        GameTooltip:AddLine("Cliquez pour surcharger ce composant (Max -> x5 -> x1 -> Global).", 0.65, 0.68, 0.74, true)
        GameTooltip:Show()
    end
    stackBtn:SetScript("OnClick", function()
        if row.entry and Selling then
            Selling:CycleRowStackOverride(row.entry)
        end
    end)
    row.stackBtn = stackBtn

    local netText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    netText:SetPoint("LEFT", 454, 0)
    netText:SetWidth(78)
    netText:SetJustifyH("RIGHT")
    row.netText = netText

    local postBtn = CreateFlatButton(row, 60, 22, "Poster")
    postBtn:SetPoint("LEFT", 537, 0)
    postBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    postBtn:SetScript("OnClick", function(_, button)
        if not row.entry then
            return
        end
        local e = row.entry
        if e.isSuspicious and not e.manualOverride and Core.useModernAH and NS.AntiBait and e.lowestBuyout and e.lowestBuyout > 0 then
            if button == "RightButton" then
                if NS.AntiBait:IsPurchasePendingForItem(e.itemID) then
                    NS.AntiBait:CancelActivePurchase(false)
                end
            else
                NS.AntiBait:SnipeBaitForMaterial(e.matKey, e.itemID)
            end
            return
        end
        if Selling then
            Selling:PostItem(e, false)
        end
    end)
    postBtn.onEnterTooltip = function(self)
        if not row.entry then return end
        local e = row.entry
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not Core:IsAHOpen() then
            GameTooltip:SetText(Tr("Hôtel des Ventes fermé", "Auction House closed"), 0.94, 0.27, 0.27)
            GameTooltip:AddLine(Tr("Ouvrez l'Hôtel des Ventes pour mettre en vente.", "Open the Auction House to post auctions."), 0.8, 0.8, 0.8, true)
        elseif e.isSuspicious and not e.manualOverride then
            GameTooltip:SetText(Tr("Protection anti-appât active", "Bait protection active"), 0.96, 0.62, 0.04)
            GameTooltip:AddLine(Tr("Raison : ", "Reason: ") .. (e.suspiciousReason or Tr("Prix suspect", "Suspicious price")), 0.95, 0.95, 0.95)
            if e.suspiciousDetail then
                GameTooltip:AddLine(e.suspiciousDetail, 0.96, 0.72, 0.24, true)
            end
            if Core.useModernAH and NS.AntiBait and e.lowestBuyout and e.lowestBuyout > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(Tr("|cffA3E635Clic gauche (Snipe) :|r vérifie et achète l'appât (2 clics sécurisés) puis débloque le vrai prix !", "|cffA3E635Left-click (Snipe):|r verifies & buys the bait (safe 2-click) then restores the real price!"), 0.85, 0.92, 0.85, true)
            end
            GameTooltip:AddLine(Tr("Ou cochez la case à gauche pour vendre malgré tout à ce prix.", "Or check the box on the left to sell at this price anyway."), 0.72, 0.76, 0.82, true)
        else
            GameTooltip:SetText(Tr("Mettre en vente (1 clic)", "Post auction (1 click)"), 0.64, 0.90, 0.21)
            GameTooltip:AddDoubleLine(Tr("Prix unitaire :", "Unit price:"), Data:FormatMoney(e.unitSellPrice), 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Piles :", "Stacks:"), e.stackLabel or "", 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Revenu net estimé :", "Est. net payout:"), Data:FormatMoney(e.totalNet), 0.64, 0.90, 0.21, 1, 1, 1)
        end
        GameTooltip:Show()
    end
    row.postBtn = postBtn

    row:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], COLORS.rowHover[4])
        if self.entry then
            local e = self.entry
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            if e.itemLink then
                GameTooltip.ssSuppressHook = true
                GameTooltip:SetHyperlink(e.itemLink)
                GameTooltip.ssSuppressHook = false
            else
                GameTooltip:SetText(e.itemName or "Composant")
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(Tr("|cffA3E635SalvageSniper — Mise en vente|r", "|cffA3E635SalvageSniper — Posting|r"))
            GameTooltip:AddDoubleLine(Tr("Quantité en sacs :", "Quantity in bags:"), "x" .. tostring(e.totalCount), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Prix min. HV :", "AH min price:"), Data:FormatMoney(e.lowestBuyout, false, true), 0.75, 0.78, 0.82, 1, 1, 1)
            if e.refPrice and e.refPrice > 0 then
                GameTooltip:AddDoubleLine(Tr("Prix habituel (réf.) :", "Usual price (ref.):"), Data:FormatMoney(e.refPrice, false, true), 0.65, 0.69, 0.74, 0.85, 0.87, 0.90)
            end
            GameTooltip:AddDoubleLine(Tr("Ton prix (undercut) :", "Your price (undercut):"), Data:FormatMoney(e.unitSellPrice, false, true), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Revente PNJ :", "Vendor sell:"), Data:FormatMoney(e.sellPrice), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Revenu net (-5% HV) :", "Net payout (-5% AH):"), "|cffA3E635" .. Data:FormatMoney(e.totalNet) .. "|r", 0.64, 0.90, 0.21, 1, 1, 1)
            if e.matKey and Core.GetMaterialPriceTrend then
                local trend = Core:GetMaterialPriceTrend(e.matKey, "7D")
                if trend and trend.sampleCount >= 2 then
                    GameTooltip:AddDoubleLine(
                        Tr("Tendance (7j) :", "Trend (7d):"),
                        (trend.adviceColor or "|cff9CA3AF") .. (trend.adviceText or "") .. "|r",
                        0.75, 0.78, 0.82, 1, 1, 1
                    )
                    if trend.avgPrice and trend.avgPrice > 0 then
                        local rangeStr = Data:FormatMoney(trend.avgPrice, false, true)
                        if trend.minPrice and trend.maxPrice and trend.minPrice < trend.maxPrice then
                            rangeStr = rangeStr .. " |cff6B7280(" .. Data:FormatMoney(trend.minPrice) .. " - " .. Data:FormatMoney(trend.maxPrice) .. ")|r"
                        end
                        GameTooltip:AddDoubleLine(Tr("Moyenne 7j :", "7d average:"), rangeStr, 0.65, 0.69, 0.74, 0.90, 0.92, 0.95)
                    end
                    if trend.bestHour ~= nil and trend.hoursObserved >= 3 and trend.bestHourPrice then
                        local diffTag = (trend.bestHourDiffPct and trend.bestHourDiffPct >= 1) and string.format(" (+%.0f%%)", trend.bestHourDiffPct) or ""
                        GameTooltip:AddDoubleLine(
                            Tr("Meilleure heure :", "Best hour to sell:"),
                            string.format("|cffA3E635%02dh|r |cff9CA3AF(%s%s)|r", trend.bestHour, Data:FormatMoney(trend.bestHourPrice), diffTag),
                            0.65, 0.69, 0.74, 1, 1, 1
                        )
                    end
                end
                GameTooltip:AddLine(Tr("|cff6B7280Clic droit : voir le graphique historique des prix|r", "|cff6B7280Right-click: open historical price chart|r"))
            end
            if e.isSuspicious then
                GameTooltip:AddLine(Tr("Alerte : ", "Warning: ") .. (e.suspiciousReason or Tr("Prix suspect", "Suspicious price")) .. (e.manualOverride and Tr(" (validé manuellement)", " (manually confirmed)") or Tr(" — bloqué par sécurité", " — safety locked")), 0.96, 0.62, 0.04, true)
                if e.suspiciousDetail then
                    GameTooltip:AddLine(e.suspiciousDetail, 0.96, 0.72, 0.24, true)
                end
            end
            GameTooltip:Show()
        end
    end)

    row:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" and self.entry and self.entry.matKey then
            if UI.SetDashboardMatKey and UI.SetDashboardChartMode then
                Core:EnsureDB()
                Core.db.settings.dashboardMatKey = self.entry.matKey
                Core.db.settings.dashboardChartMode = "MAT_PRICES"
                UI:SelectTab("DASHBOARD")
            end
        end
    end)

    row:SetScript("OnLeave", function(self)
        if self.isSellTarget then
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

function UI:GetVisibleSellRowCount()
    if not Core.db then
        return 9
    end
    local contentH = WINDOW_HEIGHT - TITLE_BAR_HEIGHT - TAB_BAR_HEIGHT
    local hasArb = (Selling and #Selling.arbitrageTips > 0)
    local essH = Core.db.settings.essenceCollapsed and 22 or (22 + ESSENCE_BODY_HEIGHT)
    local topOffset = 6 + 84 + (hasArb and 29 or 0) + 5 + 84 + 6 + essH + 6
    local bottomReserved = Core.db.settings.sellWheelEnabled and 38 or 10
    local listAreaH = (contentH - topOffset - bottomReserved) - 50
    return math.max(1, math.min(#self.sellRows, math.floor(listAreaH / SELL_ROW_HEIGHT)))
end

function UI:ScrollSellingList(delta)
    if not Selling then return end
    local total
    if self.sellSubTab == "OWNED" then
        total = #Selling:GetFilteredOwnedListings()
    elseif self.sellSubTab == "CONVERT" then
        total = #Selling.convertItems
    else
        total = #Selling.items
    end
    local visible = self:GetVisibleSellRowCount()
    local maxOffset = math.max(0, total - visible)
    self.sellScrollOffset = math.max(0, math.min(maxOffset, self.sellScrollOffset + delta))
    self:RefreshSellingList()
end

function UI:UpdateSellControls()
    if not self.isInitialized or not Core.db then
        return
    end

    -- Undercut preset highlight & custom box sync
    local ucMode = Core.db.undercutMode or "COPPER"
    local ucVal = Core.db.undercutValue or 1
    local activePreset = nil
    if ucMode == "ALIGN" or ucVal == 0 then
        activePreset = "ALIGN"
    elseif ucMode == "COPPER" and ucVal == 1 then
        activePreset = "COPPER_1"
    elseif ucMode == "SILVER" and ucVal == 1 then
        activePreset = "SILVER_1"
    end

    for id, btn in pairs(self.sellUndercutButtons) do
        if id == activePreset then
            btn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            btn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end

    if self.sellUCBox and not self.sellUCBox:HasFocus() then
        self.sellUCBox:SetText(tostring(ucMode == "ALIGN" and 0 or ucVal))
    end
    if self.sellUCUnitBtn then
        self.sellUCUnitBtn.label:SetText(ucMode == "SILVER" and Data.COIN_SILVER or Data.COIN_COPPER)
        if activePreset == nil then
            self.sellUCUnitBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            self.sellUCUnitBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
        end
    end

    -- Duration buttons
    local dur = Core.db.settings.sellDuration or 2
    for id, btn in pairs(self.sellDurationButtons) do
        if id == dur then
            btn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            btn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end

    -- Stack buttons
    local stk = Core.db.settings.sellStackMode or "MAX"
    for id, btn in pairs(self.sellStackButtons) do
        if id == stk then
            btn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            btn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end

    -- Sell wheel checkbox & modifier pills
    if self.sellWheelCheck then
        self.sellWheelCheck:SetChecked(Core.db.settings.sellWheelEnabled)
    end
    if self.sellTooltipCheck then
        self.sellTooltipCheck:SetChecked(Core.db.enableTooltip ~= false)
    end
    local activeMod = Core.db.settings.sellWheelModifier or "CTRL"
    for modId, mBtn in pairs(self.sellWheelModButtons) do
        if modId == activeMod then
            if Core.db.settings.sellWheelEnabled then
                mBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
            else
                mBtn:SetStyle(COLORS.rowHover, COLORS.rowHover, COLORS.muted, COLORS.accent, COLORS.text)
            end
        else
            mBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end
end

function UI:UpdateSellFooter()
    if not self.sellWheelFooter or not self.sellListPanel or not Core.db then
        return
    end

    local enabled = Core.db.settings.sellWheelEnabled
    local mod = Core.db.settings.sellWheelModifier or "CTRL"

    local topAnchor = self.essenceContainer or self.sellSettingsBar

    if not enabled then
        self.sellWheelFooter:Hide()
        self.sellListPanel:ClearAllPoints()
        self.sellListPanel:SetPoint("TOPLEFT", topAnchor, "BOTTOMLEFT", 0, -6)
        self.sellListPanel:SetPoint("BOTTOMRIGHT", self.sellTabFrame, "BOTTOMRIGHT", -10, 10)
        return
    end

    self.sellWheelFooter:Show()
    self.sellListPanel:ClearAllPoints()
    self.sellListPanel:SetPoint("TOPLEFT", topAnchor, "BOTTOMLEFT", 0, -6)
    self.sellListPanel:SetPoint("BOTTOMRIGHT", self.sellWheelFooter, "TOPRIGHT", 0, 6)

    local modText = "Ctrl + Scroll"
    if mod == "SHIFT" then
        modText = "Shift + Scroll"
    elseif mod == "NONE" then
        modText = Tr("Scroll (survol)", "Scroll (hover)")
    elseif mod == "DIRECT" then
        modText = Tr("Scroll libre (sans touche)", "Free scroll (no key)")
    end

    local isOwned = (self.sellSubTab == "OWNED")
    local isConvert = (self.sellSubTab == "CONVERT")
    local ownedSummary = Selling and Selling:GetOwnedSummary() or nil
    local ucCount = ownedSummary and ownedSummary.undercutCount or 0
    local convSummary = Selling and Selling:GetConvertSummary() or nil
    local convClicks = convSummary and convSummary.checkedClicks or 0

    if InCombatLockdown and InCombatLockdown() then
        ApplyDarkBackdrop(self.sellWheelFooter, COLORS.surface, COLORS.danger)
        self.sellWheelFooter.dot:SetColorTexture(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
        self.sellWheelFooter.text:SetTextColor(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
        self.sellWheelFooter.text:SetText(isConvert and Tr("Molette Conversion suspendue en combat", "Conversion Wheel suspended in combat") or Tr("Molette Vente suspendue en combat", "Selling Wheel suspended in combat"))
    elseif Selling and Selling.wheelBindingsActive then
        if isConvert then
            local col = (convClicks > 0) and COLORS.amber or COLORS.muted
            local fill = (convClicks > 0) and COLORS.amberFill or COLORS.surface
            ApplyDarkBackdrop(self.sellWheelFooter, fill, col)
            self.sellWheelFooter.dot:SetColorTexture(col[1], col[2], col[3], 1)
            self.sellWheelFooter.text:SetTextColor(col[1], col[2], col[3], 1)
            if convClicks > 0 then
                self.sellWheelFooter.text:SetText(TrF("Molette Conversion active : %s pour convertir (%d restant%s · fonctionne HV ouvert)", "Convert Wheel active: %s to convert (%d left · works with AH open)", modText, convClicks, convClicks > 1 and "s" or ""))
            else
                self.sellWheelFooter.text:SetText(Tr("Molette Conversion active — cochez une essence ci-dessus pour convertir", "Convert Wheel active — check an essence above to convert"))
            end
        elseif isOwned then
            local col = (ucCount > 0) and COLORS.danger or COLORS.accent
            local fill = (ucCount > 0) and COLORS.dangerFill or COLORS.accentFill
            ApplyDarkBackdrop(self.sellWheelFooter, fill, col)
            self.sellWheelFooter.dot:SetColorTexture(col[1], col[2], col[3], 1)
            self.sellWheelFooter.text:SetTextColor(col[1], col[2], col[3], 1)
            self.sellWheelFooter.text:SetText(TrF("Molette Annulation active : %s pour annuler le prochain undercut (%d)", "Cancel Wheel active: %s to cancel next undercut (%d)", modText, ucCount))
        else
            ApplyDarkBackdrop(self.sellWheelFooter, COLORS.accentFill, COLORS.accent)
            self.sellWheelFooter.dot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
            self.sellWheelFooter.text:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
            self.sellWheelFooter.text:SetText(Tr("Molette Vente active : ", "Selling Wheel active: ") .. modText .. Tr(" pour poster le 1er composant coché", " to post top checked material"))
        end
    elseif (not isConvert) and (not Core:IsAHOpen()) then
        ApplyDarkBackdrop(self.sellWheelFooter, COLORS.surface, COLORS.border)
        self.sellWheelFooter.dot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        self.sellWheelFooter.text:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
        self.sellWheelFooter.text:SetText(isOwned and Tr("Molette Annulation en veille — ouvrez l'HV pour annuler", "Cancel Wheel standby — open AH to cancel") or Tr("Molette Vente en veille — ouvrez l'HV pour poster", "Selling Wheel standby — open AH to post"))
    elseif Selling and Selling:IsWheelModeEligible() and mod == "NONE" then
        ApplyDarkBackdrop(self.sellWheelFooter, COLORS.amberFill, COLORS.amber)
        self.sellWheelFooter.dot:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        self.sellWheelFooter.text:SetTextColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        if isConvert then
            self.sellWheelFooter.text:SetText(TrF("Molette Conversion prête : survolez cette fenêtre + Scroll (%d restants)", "Convert Wheel ready: hover this window + Scroll (%d left)", convClicks))
        else
            self.sellWheelFooter.text:SetText(isOwned and Tr("Molette prête : survolez cette fenêtre + Scroll pour annuler un undercut", "Wheel ready: hover this window + Scroll to cancel an undercut") or Tr("Molette Vente prête : survolez cette fenêtre + Scroll pour poster", "Selling Wheel ready: hover this window + Scroll to post"))
        end
    else
        ApplyDarkBackdrop(self.sellWheelFooter, COLORS.surface, COLORS.border)
        self.sellWheelFooter.dot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        self.sellWheelFooter.text:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
        local prefix = isConvert and Tr("Molette Conversion prête (", "Convert Wheel ready (")
            or (isOwned and Tr("Molette Annulation prête (", "Cancel Wheel ready (") or Tr("Molette Vente prête (", "Selling Wheel ready ("))
        self.sellWheelFooter.text:SetText(prefix .. modText .. ")")
    end
end

function UI:RefreshSellingList()
    if not self.isInitialized or not Selling then
        return
    end

    -- 1. Update Top Financial Summary Card (Pocket Gold + Bags + Active AH + Pending Mail)
    local pocketGold = (GetMoney and GetMoney()) or 0
    local totalUnits, checkedUnits, checkedNet = Selling:GetFinancialSummary()
    local owned = Selling:GetOwnedSummary()
    local ownedListings = owned and owned.totalListings or 0
    local ownedUnits = owned and owned.totalUnits or 0
    local ownedNet = owned and owned.totalNet or 0
    local undercutCount = owned and owned.undercutCount or 0
    local soldCount = owned and owned.soldCount or 0
    local soldUnits = owned and owned.soldUnits or 0
    local soldNet = owned and owned.soldNet or 0
    local grandTotal = pocketGold + checkedNet + ownedNet + soldNet

    if self.sellBagLineText then
        self.sellBagLineText:SetText(TrF(
            "En sacs : |cffF3F4F6%d|r (%d sél.)  ->  |cffA3E635%s|r nets",
            "In bags: |cffF3F4F6%d|r (%d sel.)  ->  |cffA3E635%s|r net",
            totalUnits,
            checkedUnits,
            Data:FormatMoney(checkedNet)
        ))
    end
    if self.sellOwnedLineText then
        if undercutCount > 0 then
            self.sellOwnedLineText:SetText(TrF(
                "En vente HV : |cffF3F4F6%d|r ench. · |cffEF4444%d undercut|r  ->  |cffA3E635%s|r nets",
                "Listed AH: |cffF3F4F6%d|r · |cffEF4444%d undercut|r  ->  |cffA3E635%s|r net",
                ownedListings,
                undercutCount,
                Data:FormatMoney(ownedNet)
            ))
        else
            self.sellOwnedLineText:SetText(TrF(
                "En vente HV : |cffF3F4F6%d|r ench. (%d u.)  ->  |cffA3E635%s|r nets",
                "Listed AH: |cffF3F4F6%d|r (%d u.)  ->  |cffA3E635%s|r net",
                ownedListings,
                ownedUnits,
                Data:FormatMoney(ownedNet)
            ))
        end
    end
    if self.sellSoldLineText then
        self.sellSoldLineText:SetText(BuildSoldSummaryLine(owned))
    end
    if self.sellPocketText then
        self.sellPocketText:SetText(Tr("Sur vous : |cffF3F4F6", "On hand: |cffF3F4F6") .. Data:FormatMoney(pocketGold) .. "|r")
    end
    if self.sellNetGainText then
        self.sellNetGainText:SetText(Tr("Or total estimé : |cffD9F99D", "Est. total gold: |cffD9F99D") .. Data:FormatMoney(grandTotal) .. "|r")
    end
    if self.sellPriceAgeText and Core.db then
        local ts = Core.db.lastMaterialsScan
        if ts and ts > 0 then
            self.sellPriceAgeText:SetText(Tr("Prix : |cffF3F4F6", "Prices: |cffF3F4F6") .. Data:FormatTimestamp(ts) .. "|r")
        else
            self.sellPriceAgeText:SetText(Tr("Prix : |cffF59E0BJamais|r", "Prices: |cffF59E0BNever|r"))
        end
    end

    -- 2. Show/hide Essence Arbitrage Synergy banner and anchor settingsBar dynamically
    local convSummary = Selling:GetConvertSummary() or {}
    local recClicks = convSummary.recommendedClicks or 0
    local totalConvClicks = convSummary.totalClicks or 0

    if self.sellArbitrageBanner and self.sellSettingsBar then
        if #Selling.arbitrageTips > 0 then
            self.sellArbitrageBanner.text:SetText(Selling.arbitrageTips[1].text)
            if self.sellBannerConvertBtn then
                self.sellBannerConvertBtn.label:SetText(TrF("Convertir (x%d)", "Convert (x%d)", recClicks > 0 and recClicks or totalConvClicks))
            end
            Selling:UpdateConvertSecureTargets()
            self.sellArbitrageBanner:Show()
            self.sellSettingsBar:ClearAllPoints()
            self.sellSettingsBar:SetPoint("TOPLEFT", self.sellArbitrageBanner, "BOTTOMLEFT", 0, -5)
            self.sellSettingsBar:SetPoint("TOPRIGHT", self.sellArbitrageBanner, "BOTTOMRIGHT", 0, -5)
        else
            self.sellArbitrageBanner:Hide()
            self.sellSettingsBar:ClearAllPoints()
            self.sellSettingsBar:SetPoint("TOPLEFT", self.sellSummaryCard, "BOTTOMLEFT", 0, -5)
            self.sellSettingsBar:SetPoint("TOPRIGHT", self.sellSummaryCard, "BOTTOMRIGHT", 0, -5)
        end
    end

    -- 3. Sub-tab button visuals & header buttons
    local isOwnedView = (self.sellSubTab == "OWNED")
    local isConvertView = (self.sellSubTab == "CONVERT")
    local ahOpen = Core:IsAHOpen()
    if self.sellBagsSubBtn and self.sellOwnedSubBtn then
        self.sellBagsSubBtn.label:SetText(TrF("En sacs (%d)", "In bags (%d)", #Selling.items))
        if undercutCount > 0 then
            self.sellOwnedSubBtn.label:SetText(TrF("En vente (%d·|cffEF4444%d|r)", "Listed (%d·|cffEF4444%d|r)", ownedListings, undercutCount))
        else
            self.sellOwnedSubBtn.label:SetText(TrF("En vente (%d)", "Listed (%d)", ownedListings))
        end
        if self.sellConvertSubBtn then
            if recClicks > 0 then
                self.sellConvertSubBtn.label:SetText(TrF("Convert. (|cffF59E0B%d|r)", "Convert (|cffF59E0B%d|r)", recClicks))
            elseif totalConvClicks > 0 then
                self.sellConvertSubBtn.label:SetText(TrF("Convert. (%d)", "Convert (%d)", totalConvClicks))
            else
                self.sellConvertSubBtn.label:SetText(Tr("Convert.", "Convert"))
            end
        end

        self.sellBagsSubBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
        self.sellOwnedSubBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
        if self.sellConvertSubBtn then
            if recClicks > 0 and not isConvertView then
                self.sellConvertSubBtn:SetStyle(COLORS.amberFill, COLORS.rowHover, COLORS.amber, COLORS.accent, COLORS.amber)
            else
                self.sellConvertSubBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
            end
        end

        if isOwnedView then
            self.sellOwnedSubBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        elseif isConvertView and self.sellConvertSubBtn then
            self.sellConvertSubBtn:SetStyle(COLORS.amberFill, COLORS.accentFill, COLORS.amber, COLORS.accent, COLORS.amber)
        else
            self.sellBagsSubBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        end
    end

    if self.sellCheckBtn and self.sellUncheckBtn then
        if isOwnedView then
            self.sellCheckBtn:Hide()
            self.sellUncheckBtn:Hide()
            if self.sellTTLblBtn then self.sellTTLblBtn:Hide() end
            if self.sellTooltipCheck then self.sellTooltipCheck:Hide() end
            if self.sellConvAutoBtn then self.sellConvAutoBtn:Hide() end
            if self.sellConvNoneBtn then self.sellConvNoneBtn:Hide() end
            if self.sellCancelUCBtn then
                self.sellCancelUCBtn:Show()
                self.sellCancelUCBtn.label:SetText(TrF("Annuler UC (%d)", "Cancel UC (%d)", undercutCount))
                if ahOpen and undercutCount > 0 then
                    self.sellCancelUCBtn:SetStyle(COLORS.dangerFill, COLORS.dangerFill, COLORS.danger, COLORS.danger, COLORS.danger)
                else
                    self.sellCancelUCBtn:SetStyle(COLORS.bg, COLORS.bg, COLORS.border, COLORS.border, COLORS.dim)
                end
            end
            if self.sellOwnedFilterButtons then
                local activeF = Selling.ownedFilter or "ALL"
                for fId, fBtn in pairs(self.sellOwnedFilterButtons) do
                    fBtn:Show()
                    if fId == activeF then
                        if fId == "UNDERCUT" and undercutCount > 0 then
                            fBtn:SetStyle(COLORS.dangerFill, COLORS.dangerFill, COLORS.danger, COLORS.danger, COLORS.danger)
                        else
                            fBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
                        end
                    else
                        fBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
                    end
                end
            end
        elseif isConvertView then
            self.sellCheckBtn:Hide()
            self.sellUncheckBtn:Hide()
            if self.sellTTLblBtn then self.sellTTLblBtn:Hide() end
            if self.sellTooltipCheck then self.sellTooltipCheck:Hide() end
            if self.sellCancelUCBtn then self.sellCancelUCBtn:Hide() end
            if self.sellOwnedFilterButtons then
                for _, fBtn in pairs(self.sellOwnedFilterButtons) do
                    fBtn:Hide()
                end
            end
            if self.sellConvAutoBtn then self.sellConvAutoBtn:Show() end
            if self.sellConvNoneBtn then self.sellConvNoneBtn:Show() end
        else
            self.sellCheckBtn:Show()
            self.sellUncheckBtn:Show()
            if self.sellTTLblBtn then self.sellTTLblBtn:Show() end
            if self.sellTooltipCheck then self.sellTooltipCheck:Show() end
            if self.sellCancelUCBtn then self.sellCancelUCBtn:Hide() end
            if self.sellConvAutoBtn then self.sellConvAutoBtn:Hide() end
            if self.sellConvNoneBtn then self.sellConvNoneBtn:Hide() end
            if self.sellOwnedFilterButtons then
                for _, fBtn in pairs(self.sellOwnedFilterButtons) do
                    fBtn:Hide()
                end
            end
        end
    end

    if self.sellBagsColBar and self.sellOwnedColBar then
        self.sellBagsColBar:Hide()
        self.sellOwnedColBar:Hide()
        if self.sellConvertColBar then self.sellConvertColBar:Hide() end
        if isOwnedView then
            self.sellOwnedColBar:Show()
        elseif isConvertView and self.sellConvertColBar then
            self.sellConvertColBar:Show()
        else
            self.sellBagsColBar:Show()
        end
    end

    local visible = self:GetVisibleSellRowCount()

    -- 4C. Render "Convertir" sub-view (Essence Conversion Queue)
    if isConvertView then
        for i = 1, #self.sellRows do
            self.sellRows[i]:Hide()
        end
        for i = 1, #self.ownedRows do
            self.ownedRows[i]:Hide()
        end

        local list = Selling.convertItems or {}
        local total = #list
        local maxOffset = math.max(0, total - visible)
        if self.sellScrollOffset > maxOffset then
            self.sellScrollOffset = maxOffset
        end

        if total == 0 then
            self.sellEmptyText:SetText(Tr(
                "Aucune essence convertible trouvée dans vos sacs.\nIl faut au moins 3 Essences inférieures (pour combiner) ou 1 Essence supérieure (pour diviser).",
                "No convertible essences found in your bags.\nRequires at least 3 Lesser Essences (to combine) or 1 Greater Essence (to split)."
            ))
            self.sellEmptyText:Show()
        else
            self.sellEmptyText:Hide()
        end

        local firstTarget = Selling:GetFirstCheckedConvertItem()
        local inCombat = (InCombatLockdown and InCombatLockdown()) and true or false

        for i = 1, #self.convertRows do
            local row = self.convertRows[i]
            local dataIdx = self.sellScrollOffset + i
            local entry = (i <= visible) and list[dataIdx] or nil

            if entry then
                row.entry = entry
                row.isConvertTarget = (firstTarget ~= nil and entry == firstTarget)
                row.checkbox:SetChecked(entry.checked)
                row.srcIcon:SetTexture(entry.sourceTexture or "Interface\\Icons\\INV_Misc_QuestionMark")
                row.dstIcon:SetTexture(entry.targetTexture or "Interface\\Icons\\INV_Misc_QuestionMark")

                if entry.action == "COMBINE" then
                    row.nameText:SetText(TrF(
                        "|cffF3F4F63x Inf.|r %s |cff6B7280->|r |cffA3E6351x Sup.|r",
                        "|cffF3F4F63x Lesser|r %s |cff6B7280->|r |cffA3E6351x Greater|r",
                        entry.tierLabel or ""
                    ))
                else
                    row.nameText:SetText(TrF(
                        "|cffF3F4F61x Sup.|r %s |cff6B7280->|r |cffA3E6353x Inf.|r",
                        "|cffF3F4F61x Greater|r %s |cff6B7280->|r |cffA3E6353x Lesser|r",
                        entry.tierLabel or ""
                    ))
                end

                row.stockText:SetText(TrF(
                    "|cffF3F4F6%d|r |cff9CA3AF(x%d)|r",
                    "|cffF3F4F6%d|r |cff9CA3AF(x%d)|r",
                    entry.sourceCount or 0,
                    entry.clicks or 0
                ))

                if not entry.hasPrices then
                    row.gainText:SetText(Tr("|cff6B7280Prix HV ?|r", "|cff6B7280AH price?|r"))
                elseif entry.isRecommended then
                    row.gainText:SetText(string.format("|cffA3E635%s|r |cff9CA3AF(+%.0f%%)|r", Data:FormatMoney(entry.totalGain, true), entry.gainPct or 0))
                elseif math.abs(entry.gainPct or 0) < 2 then
                    row.gainText:SetText(Tr("|cff9CA3AFÉquivalent|r", "|cff9CA3AFEqual|r"))
                else
                    row.gainText:SetText("|cffEF4444" .. Data:FormatMoney(entry.totalGain, true) .. "|r")
                end

                if not inCombat then
                    row.convBtn:SetAttribute("type", "macro")
                    row.convBtn:SetAttribute("macrotext", Selling:BuildConvertMacroText(entry))
                end
                row.convBtn.label:SetText(Tr("Convertir", "Convert"))
                if entry.isRecommended then
                    row.convBtn:SetBackdropColor(COLORS.accentFill[1], COLORS.accentFill[2], COLORS.accentFill[3], 1)
                    row.convBtn:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
                    row.convBtn.label:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
                else
                    row.convBtn:SetBackdropColor(COLORS.bg[1], COLORS.bg[2], COLORS.bg[3], 1)
                    row.convBtn:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
                    row.convBtn.label:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
                end

                if row.isConvertTarget then
                    if row.SetBackdropBorderColor then
                        row:SetBackdropBorderColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
                    end
                    row.bg:SetColorTexture(COLORS.amberFill[1], COLORS.amberFill[2], COLORS.amberFill[3], 0.65)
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

                row:Show()
            else
                row.entry = nil
                row.isConvertTarget = false
                if row.SetBackdropBorderColor then
                    row:SetBackdropBorderColor(0, 0, 0, 0)
                end
                if not inCombat then
                    row.convBtn:SetAttribute("macrotext", "")
                end
                row:Hide()
            end
        end

        if self.sellScrollThumb and self.sellScrollTrack then
            self.sellScrollThumb:Hide()
        end
        return
    end

    -- Hide convertRows when rendering OWNED or BAGS
    for i = 1, #(self.convertRows or {}) do
        self.convertRows[i]:Hide()
    end

    -- 4A. Render "En vente HV" sub-view (individual auctions: UNDERCUT -> OK -> SOLD)
    if isOwnedView then
        for i = 1, #self.sellRows do
            self.sellRows[i]:Hide()
        end

        local list = Selling:GetFilteredOwnedListings() or {}
        local total = #list
        local maxOffset = math.max(0, total - visible)
        if self.sellScrollOffset > maxOffset then
            self.sellScrollOffset = maxOffset
        end

        if total == 0 then
            local filterMode = Selling.ownedFilter or "ALL"
            if filterMode == "UNDERCUT" then
                self.sellEmptyText:SetText(Tr("Aucune enchère dépassée (undercut) !\nCliquez sur « Actualiser prix » pour revérifier le marché HV.", "No undercut auctions!\nClick 'Refresh prices' to re-check the AH market."))
            elseif filterMode == "SOLD" then
                self.sellEmptyText:SetText(Tr("Aucune vente en attente de livraison boîte aux lettres.", "No sold auctions pending mailbox delivery."))
            elseif ahOpen then
                self.sellEmptyText:SetText(Tr("Aucune enchère active ou vendue détectée à l'Hôtel des Ventes.\nPostez vos composants depuis « En sacs » ou cliquez sur « Actualiser ».", "No active or sold auctions found on the AH.\nPost materials from 'In bags' or click 'Refresh'."))
            else
                self.sellEmptyText:SetText(Tr("Aucune enchère enregistrée.\nOuvrez l'Hôtel des Ventes pour synchroniser vos ventes en cours.", "No auctions cached.\nOpen the Auction House to sync your active listings."))
            end
            self.sellEmptyText:Show()
        else
            self.sellEmptyText:Hide()
        end

        local firstUndercut = Selling:GetFirstUndercutListing()

        for i = 1, #self.ownedRows do
            local row = self.ownedRows[i]
            local dataIdx = self.sellScrollOffset + i
            local o = (i <= visible) and list[dataIdx] or nil
            if o then
                row.owned = o
                row.isCancelTarget = (firstUndercut ~= nil and o == firstUndercut)
                row.isUndercutRow = (not o.isSold and o.isUndercut) and true or false
                row.icon:SetTexture(o.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
                row.nameText:SetText(string.format("|cffF3F4F6%dx|r %s", o.quantity or 1, o.itemLink or o.itemName))

                local showExactCopper = (not o.isSold) and o.isUndercut and o.marketLowest and o.unitPrice
                    and (math.floor(o.unitPrice / 100) == math.floor(o.marketLowest / 100))
                row.unitText:SetText(Data:FormatMoney(o.unitPrice, false, showExactCopper))

                if o.isSold then
                    row.marketText:SetText(Tr("|cff4ADE80Vendu|r", "|cff4ADE80Sold|r"))
                    row.timeText:SetText(FormatSoldRowCountdown(o))
                    row.netText:SetText("|cff60A5FA+" .. Data:FormatMoney(o.totalNet) .. "|r")
                    row.cancelBtn:Hide()
                    row.soldBadge:SetText(Tr("|cff4ADE80VENDU|r", "|cff4ADE80SOLD|r"))
                    row.soldBadge:Show()
                else
                    if o.isUndercut and o.marketLowest and o.marketLowest > 0 then
                        local minStr = "|cffEF4444Min: " .. Data:FormatMoney(o.marketLowest, false, showExactCopper) .. "|r"
                        if o.undercutAheadQty and o.undercutAheadQty > 0 then
                            row.marketText:SetText(minStr .. " |cffF59E0B(x" .. tostring(o.undercutAheadQty) .. ")|r")
                        elseif Selling and Selling:IsDepthPendingForItem(o.itemID) then
                            row.marketText:SetText(minStr .. " |cff9CA3AF(...)|r")
                        else
                            row.marketText:SetText(minStr)
                        end
                    elseif o.marketLowest and o.marketLowest > 0 then
                        row.marketText:SetText(Tr("|cffA3E635Meilleur prix|r", "|cffA3E635Best price|r"))
                    else
                        row.marketText:SetText(Tr("|cff6B7280Prix HV ?|r", "|cff6B7280AH price?|r"))
                    end
                    row.timeText:SetText("|cff9CA3AF" .. (o.timeLeftLabel or "—") .. "|r")
                    row.netText:SetText("|cffA3E635" .. Data:FormatMoney(o.totalNet) .. "|r")
                    row.soldBadge:Hide()
                    row.cancelBtn:Show()

                    local cancelLbl = Tr("Annuler", "Cancel")
                    if o.pendingCancel then
                        row.cancelBtn.label:SetText("...")
                        row.cancelBtn:SetStyle(COLORS.bg, COLORS.bg, COLORS.border, COLORS.border, COLORS.dim)
                    elseif not ahOpen then
                        row.cancelBtn.label:SetText(cancelLbl)
                        row.cancelBtn:SetStyle(COLORS.bg, COLORS.bg, COLORS.border, COLORS.border, COLORS.dim)
                    elseif o.isUndercut then
                        row.cancelBtn.label:SetText(cancelLbl)
                        row.cancelBtn:SetStyle(COLORS.dangerFill, COLORS.dangerFill, COLORS.danger, COLORS.danger, COLORS.danger)
                    else
                        row.cancelBtn.label:SetText(cancelLbl)
                        row.cancelBtn:SetStyle(COLORS.bg, COLORS.dangerFill, COLORS.border, COLORS.danger, COLORS.muted)
                    end
                end

                -- Highlight top undercut row with red border, other undercut rows with subtle tint
                if row.isCancelTarget then
                    if row.SetBackdropBorderColor then
                        row:SetBackdropBorderColor(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
                    end
                    row.bg:SetColorTexture(COLORS.dangerFill[1], COLORS.dangerFill[2], COLORS.dangerFill[3], 0.70)
                elseif row.isUndercutRow then
                    if row.SetBackdropBorderColor then
                        row:SetBackdropBorderColor(0, 0, 0, 0)
                    end
                    row.bg:SetColorTexture(COLORS.dangerFill[1], COLORS.dangerFill[2], COLORS.dangerFill[3], 0.32)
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

                row:Show()
            else
                row.owned = nil
                row.isCancelTarget = false
                row.isUndercutRow = false
                if row.SetBackdropBorderColor then
                    row:SetBackdropBorderColor(0, 0, 0, 0)
                end
                row:Hide()
            end
        end

        if self.sellScrollThumb and self.sellScrollTrack then
            if total > visible then
                local trackH = self.sellScrollTrack:GetHeight() or 340
                local thumbH = math.max(20, math.floor(trackH * (visible / total)))
                local ratio = (maxOffset > 0) and (self.sellScrollOffset / maxOffset) or 0
                local topOffset = math.floor((trackH - thumbH - 2) * ratio) + 1
                self.sellScrollThumb:SetHeight(thumbH)
                self.sellScrollThumb:ClearAllPoints()
                self.sellScrollThumb:SetPoint("TOP", self.sellScrollTrack, "TOP", 0, -topOffset)
                self.sellScrollThumb:Show()
            else
                self.sellScrollThumb:Hide()
            end
        end
        return
    end

    -- 4B. Render "En sacs" sub-view
    for i = 1, #self.ownedRows do
        self.ownedRows[i]:Hide()
    end

    local items = Selling.items
    local total = #items
    local maxOffset = math.max(0, total - visible)
    if self.sellScrollOffset > maxOffset then
        self.sellScrollOffset = maxOffset
    end

    if total == 0 then
        self.sellEmptyText:SetText(Tr("Aucun composant d'enchantement trouvé dans vos sacs.\nDésenchantez des objets dans l'onglet « Désenchantement » pour remplir votre stock.", "No enchanting materials found in your bags.\nDisenchant items in the 'Disenchant' tab to build stock."))
        self.sellEmptyText:Show()
    else
        self.sellEmptyText:Hide()
    end

    local ahOpen = Core:IsAHOpen()
    local firstReady = Selling:GetFirstReadyItem()

    for i = 1, #self.sellRows do
        local row = self.sellRows[i]
        local dataIdx = self.sellScrollOffset + i
        local entry = (i <= visible) and items[dataIdx] or nil

        if entry then
            row.entry = entry
            row.isSellTarget = (firstReady ~= nil and entry == firstReady)
            row.checkbox:SetChecked(entry.checked)
            row.icon:SetTexture(entry.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.nameText:SetText(string.format("|cffF3F4F6%dx|r %s", entry.totalCount, entry.itemLink or entry.itemName))

            if entry.isSuspicious and not entry.manualOverride then
                row.priceText:SetText("|cffF59E0B" .. (entry.suspiciousReason or "Prix suspect") .. "|r")
            elseif entry.lowestBuyout and entry.unitSellPrice then
                if entry.lowestBuyout == entry.unitSellPrice then
                    row.priceText:SetText(Data:FormatMoney(entry.unitSellPrice))
                else
                    row.priceText:SetText(string.format("|cff6B7280%s|r -> %s", Data:FormatMoney(entry.lowestBuyout), Data:FormatMoney(entry.unitSellPrice)))
                end
            else
                row.priceText:SetText("|cffF59E0BAbsent HV|r")
            end

            -- Subtle Sell/Hold trend + peak-hour subline when history is available
            local showTrendSub = false
            if row.trendText and not (entry.isSuspicious and not entry.manualOverride)
                and entry.matKey and Core.GetMaterialPriceTrend then
                local trend = Core:GetMaterialPriceTrend(entry.matKey, "7D")
                if trend and trend.sampleCount >= 2 and trend.deltaPct ~= nil then
                    local hrTag = (trend.bestHour ~= nil and trend.hoursObserved >= 3)
                        and string.format(" · %02dh", trend.bestHour) or ""
                    if trend.advice == "SELL" then
                        row.trendText:SetText(TrF("|cffA3E635Vendre +%.0f%%%s|r", "|cffA3E635Sell +%.0f%%%s|r", trend.deltaPct, hrTag))
                        showTrendSub = true
                    elseif trend.advice == "HOLD" then
                        row.trendText:SetText(TrF("|cffF59E0BAttendre %.0f%%%s|r", "|cffF59E0BHold %.0f%%%s|r", trend.deltaPct, hrTag))
                        showTrendSub = true
                    elseif trend.bestHour ~= nil and trend.hoursObserved >= 3 then
                        row.trendText:SetText(TrF("|cff60A5FAMoy. · pic %02dh|r", "|cff60A5FAAvg · peak %02dh|r", trend.bestHour))
                        showTrendSub = true
                    end
                end
            end
            if row.trendText then
                row.priceText:ClearAllPoints()
                if showTrendSub then
                    row.priceText:SetPoint("LEFT", 250, 6)
                    row.trendText:Show()
                else
                    row.priceText:SetPoint("LEFT", 250, 0)
                    row.trendText:Hide()
                end
            end

            row.stackBtn.label:SetText(entry.stackLabel or "")
            if entry.stackOverridden then
                row.stackBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
            else
                row.stackBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.muted)
            end

            if entry.totalNet and entry.totalNet > 0 then
                row.netText:SetText("|cffA3E635" .. Data:FormatMoney(entry.totalNet) .. "|r")
            else
                row.netText:SetText("|cff6B7280—|r")
            end

            -- Highlight first ready-to-post row with lime border
            if row.isSellTarget then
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

            -- Style Poster button based on AH state & bait protection
            local canPostNow = ahOpen and (not entry.pending) and (entry.unitSellPrice and entry.unitSellPrice > 0) and ((not entry.isSuspicious) or entry.manualOverride)
            local postLbl = Tr("Poster", "Post")
            if canPostNow then
                row.postBtn.label:SetText(postLbl)
                row.postBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
            elseif entry.isSuspicious and not entry.manualOverride then
                local canSnipeBait = ahOpen and Core.useModernAH and NS.AntiBait and entry.lowestBuyout and entry.lowestBuyout > 0
                if canSnipeBait then
                    local isPend, pState = NS.AntiBait:IsPurchasePendingForItem(entry.itemID)
                    if isPend and pState == "CONFIRM_COMMODITY" then
                        row.postBtn.label:SetText(Tr("Conf.!", "Conf.!"))
                        row.postBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
                    elseif isPend then
                        row.postBtn.label:SetText("...")
                        row.postBtn:SetStyle(COLORS.bg, COLORS.bg, COLORS.border, COLORS.border, COLORS.dim)
                    else
                        row.postBtn.label:SetText(Tr("Snipe", "Snipe"))
                        row.postBtn:SetStyle(COLORS.amberFill, COLORS.accentHover, COLORS.amber, COLORS.accent, COLORS.amber)
                    end
                else
                    row.postBtn.label:SetText(Tr("Bloqué", "Locked"))
                    row.postBtn:SetStyle(COLORS.amberFill, COLORS.amberFill, COLORS.amber, COLORS.amber, COLORS.amber)
                end
            else
                row.postBtn.label:SetText(entry.pending and "..." or postLbl)
                row.postBtn:SetStyle(COLORS.bg, COLORS.bg, COLORS.border, COLORS.border, COLORS.dim)
            end

            row:Show()
        else
            row.entry = nil
            row.isSellTarget = false
            if row.SetBackdropBorderColor then
                row:SetBackdropBorderColor(0, 0, 0, 0)
            end
            row:Hide()
        end
    end

    if self.sellScrollThumb and self.sellScrollTrack then
        if total > visible then
            local trackH = self.sellScrollTrack:GetHeight() or 360
            local thumbH = math.max(20, math.floor(trackH * (visible / total)))
            local ratio = (maxOffset > 0) and (self.sellScrollOffset / maxOffset) or 0
            local topOffset = math.floor((trackH - thumbH - 2) * ratio) + 1
            self.sellScrollThumb:SetHeight(thumbH)
            self.sellScrollThumb:ClearAllPoints()
            self.sellScrollThumb:SetPoint("TOP", self.sellScrollTrack, "TOP", 0, -topOffset)
            self.sellScrollThumb:Show()
        else
            self.sellScrollThumb:Hide()
        end
    end
end

--- Lightweight 1-second refresh for pending mailbox delivery countdowns (summary line + visible sold rows).
function UI:UpdateSoldDeliveryCountdown()
    if not self.isInitialized or not Selling then
        return
    end
    local owned = Selling:GetOwnedSummary()
    if self.sellSoldLineText then
        self.sellSoldLineText:SetText(BuildSoldSummaryLine(owned))
    end
    if self.sellSubTab == "OWNED" and self.ownedRows then
        for i = 1, #self.ownedRows do
            local row = self.ownedRows[i]
            if row and row:IsShown() and row.owned and row.owned.isSold and row.timeText then
                row.timeText:SetText(FormatSoldRowCountdown(row.owned))
            end
        end
    end
end
