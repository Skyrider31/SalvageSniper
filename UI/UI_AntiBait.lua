local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF
local Data = NS.Data
local Core = NS.Core
local AntiBait = NS.AntiBait
local UI = NS.UI

local COLORS = UI.COLORS
local BACKDROP_TEMPLATE = UI.BACKDROP_TEMPLATE
local FONT_TITLE = UI.FONT_TITLE
local FONT_TEXT = UI.FONT_TEXT
local FONT_SUB = UI.FONT_SUB
local ApplyDarkBackdrop = UI.ApplyDarkBackdrop
local CreateFlatButton = UI.CreateFlatButton

-- ============================================================================
-- TAB: Anti-Bait Counter-Sniper (Traque des appâts & erreurs de prix HV)
-- ============================================================================
local ANTIBAIT_ROW_HEIGHT = 34
local MAX_ANTIBAIT_ROWS = 14

function UI:BuildAntiBaitTab(parent)
    self.abScopeButtons = {}
    self.abBudgetButtons = {}
    self.abRows = {}
    self.abScrollOffset = 0

    -- ========================================================================
    -- Zone 1: Top Action & Controls Bar
    -- ========================================================================
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(94)
    bar:SetPoint("TOPLEFT", 10, -6)
    bar:SetPoint("TOPRIGHT", -10, -6)
    self.abActionBar = bar

    -- Row 1: Scope selector (All 22 / Ess+Shards 18 / Essences 10) + Start/Stop button
    local scopeDefs = {
        { id = "ALL",        fr = "Tout (22)",         en = "All (22)",          w = 88,  tipFr = "Scanne les 22 composants d'enchantement (poussières, essences, éclats) en ~6s.", tipEn = "Scans all 22 enchanting materials (dusts, essences, shards) in ~6s." },
        { id = "ESS_SHARDS", fr = "Ess. + Éclats (18)", en = "Ess. + Shards (18)", w = 132, tipFr = "Scanne les 10 Essences et 8 Éclats (ignore les poussières bas prix) en ~5s.", tipEn = "Scans all 10 Essences & 8 Shards (skips low-value dusts) in ~5s." },
        { id = "ESSENCES",   fr = "Essences (10)",     en = "Essences (10)",     w = 108, tipFr = "Mode turbo : boucle sur les 10 Essences uniquement en ~3s (cible #1 des baiters).", tipEn = "Turbo mode: loops on all 10 Essences only in ~3s (#1 baiter target)." },
    }
    local scopeX = 0
    for _, def in ipairs(scopeDefs) do
        local btn = self:BindText(CreateFlatButton(bar, def.w, 28, def.fr), def.fr, def.en)
        btn:SetPoint("TOPLEFT", scopeX, 0)
        btn.onEnterTooltip = function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:SetText(Tr(def.fr, def.en), 0.64, 0.90, 0.21)
            GameTooltip:AddLine(Tr(def.tipFr, def.tipEn), 0.85, 0.88, 0.92, true)
            GameTooltip:Show()
        end
        btn:SetScript("OnClick", function()
            if AntiBait then
                AntiBait:SetScope(def.id)
            end
        end)
        self.abScopeButtons[def.id] = btn
        scopeX = scopeX + def.w + 5
    end

    local startBtn = CreateFlatButton(bar, 152, 28, Tr("Start Anti-Bait", "Start Anti-Bait"))
    startBtn:SetPoint("TOPRIGHT", 0, 0)
    startBtn:SetScript("OnClick", function()
        if AntiBait then
            AntiBait:ToggleScan()
        end
    end)
    self.abStartBtn = startBtn

    -- Row 2: Threshold (-15%..60%) + Max Budget safety cap strip
    local cfgStrip = CreateFrame("Frame", nil, bar, BACKDROP_TEMPLATE)
    cfgStrip:SetHeight(26)
    cfgStrip:SetPoint("TOPLEFT", 0, -34)
    cfgStrip:SetPoint("TOPRIGHT", 0, -34)
    ApplyDarkBackdrop(cfgStrip, COLORS.surfaceAlt, COLORS.border)

    local discLabel = self:BindText(cfgStrip:CreateFontString(nil, "OVERLAY", FONT_SUB), "Seuil appât :", "Bait threshold:")
    discLabel:SetPoint("LEFT", 8, 0)
    discLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    local discMinus = CreateFlatButton(cfgStrip, 20, 20, "-")
    discMinus:SetPoint("LEFT", discLabel, "RIGHT", 6, 0)
    discMinus:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    discMinus:SetScript("OnClick", function()
        if AntiBait then
            AntiBait:SetMinDiscountPct(AntiBait:GetMinDiscountPct() - 5)
        end
    end)
    self.abDiscMinus = discMinus

    local discBox = CreateFrame("Frame", nil, cfgStrip, BACKDROP_TEMPLATE)
    discBox:SetSize(50, 20)
    discBox:SetPoint("LEFT", discMinus, "RIGHT", 3, 0)
    ApplyDarkBackdrop(discBox, COLORS.bg, COLORS.border)
    discBox:EnableMouse(true)
    discBox:EnableMouseWheel(true)

    local discText = discBox:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    discText:SetPoint("CENTER", 0, 0)
    discText:SetTextColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
    discText:SetText("-15%")
    self.abDiscText = discText

    discBox:SetScript("OnMouseWheel", function(_, delta)
        if AntiBait then
            local step = (IsShiftKeyDown and IsShiftKeyDown()) and 1 or 5
            AntiBait:SetMinDiscountPct(AntiBait:GetMinDiscountPct() + (delta > 0 and step or -step))
        end
    end)
    discBox:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Décote minimum sous le vrai mur du marché", "Minimum discount below real market wall"), 0.96, 0.62, 0.04)
        GameTooltip:AddLine(Tr("Un composant est signalé comme appât si le palier 1 est au moins ce % sous le vrai mur de volume juste derrière (et rentable après -5% HV).", "A material is flagged as a bait when tier 1 sits at least this % below the real volume wall behind it (and profitable after 5% AH cut)."), 0.85, 0.88, 0.92, true)
        GameTooltip:AddLine(Tr("Molette ou +/- : crans de 5% (Shift : 1%).", "Mousewheel or +/-: 5% steps (Shift: 1%)."), 0.65, 0.69, 0.74)
        GameTooltip:Show()
    end)
    discBox:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        GameTooltip:Hide()
    end)

    local discPlus = CreateFlatButton(cfgStrip, 20, 20, "+")
    discPlus:SetPoint("LEFT", discBox, "RIGHT", 3, 0)
    discPlus:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    discPlus:SetScript("OnClick", function()
        if AntiBait then
            AntiBait:SetMinDiscountPct(AntiBait:GetMinDiscountPct() + 5)
        end
    end)
    self.abDiscPlus = discPlus

    -- Right side of strip: Max Budget cap per snipe (10g / 25g / 50g / 100g / 250g)
    local prevBudBtn = nil
    local budgets = (AntiBait and AntiBait.MAX_BUDGET_OPTIONS) or { 10, 25, 50, 100, 250 }
    for idx = #budgets, 1, -1 do
        local g = budgets[idx]
        local bBtn = CreateFlatButton(cfgStrip, g >= 100 and 46 or 40, 20, tostring(g) .. Data.COIN_GOLD_SMALL)
        if not prevBudBtn then
            bBtn:SetPoint("RIGHT", -6, 0)
        else
            bBtn:SetPoint("RIGHT", prevBudBtn, "LEFT", -3, 0)
        end
        bBtn.onEnterTooltip = function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(TrF("Budget max par snipe : %s", "Max budget per snipe: %s", Data:FormatMoney(g * 10000)), 0.64, 0.90, 0.21)
            GameTooltip:AddLine(Tr("Plafond de sécurité par achat pour ne jamais dépenser plus que prévu sur un gros mur.", "Safety cap per purchase so you never overspend on a large mispriced wall."), 0.82, 0.85, 0.90, true)
            GameTooltip:Show()
        end
        bBtn:SetScript("OnClick", function()
            if AntiBait then
                AntiBait:SetMaxBudgetGold(g)
            end
        end)
        self.abBudgetButtons[g] = bBtn
        prevBudBtn = bBtn
    end

    local budLabel = self:BindText(cfgStrip:CreateFontString(nil, "OVERLAY", FONT_SUB), "Budget max :", "Max budget:")
    budLabel:SetPoint("RIGHT", prevBudBtn, "LEFT", -6, 0)
    budLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    -- Row 3: Status strip + progress bar
    local statusBar = CreateFrame("Frame", nil, bar, BACKDROP_TEMPLATE)
    statusBar:SetHeight(26)
    statusBar:SetPoint("BOTTOMLEFT", 0, 2)
    statusBar:SetPoint("BOTTOMRIGHT", 0, 2)
    ApplyDarkBackdrop(statusBar, COLORS.surface, COLORS.border)
    self.abStatusBar = statusBar

    local progFill = statusBar:CreateTexture(nil, "ARTWORK")
    progFill:SetHeight(2)
    progFill:SetPoint("BOTTOMLEFT", 1, 1)
    progFill:SetWidth(1)
    progFill:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 0.90)
    progFill:Hide()
    self.abStatusProgress = progFill

    local dot = statusBar:CreateTexture(nil, "OVERLAY")
    dot:SetSize(7, 7)
    dot:SetPoint("LEFT", 8, 1)
    dot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self.abStatusDot = dot

    local statusRight = statusBar:CreateFontString(nil, "OVERLAY", FONT_SUB)
    statusRight:SetPoint("RIGHT", -8, 1)
    statusRight:SetWidth(90)
    statusRight:SetJustifyH("RIGHT")
    statusRight:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.abStatusRight = statusRight

    local statusLabel = statusBar:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    statusLabel:SetPoint("LEFT", dot, "RIGHT", 7, 1)
    statusLabel:SetPoint("RIGHT", statusRight, "LEFT", -6, 0)
    statusLabel:SetJustifyH("LEFT")
    if statusLabel.SetWordWrap then
        statusLabel:SetWordWrap(false)
    end
    statusLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.abStatusLabel = statusLabel

    -- ========================================================================
    -- Zone 2: Live Baits Feed Panel
    -- ========================================================================
    local panel = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    panel:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
    panel:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, 10)
    ApplyDarkBackdrop(panel, COLORS.surface, COLORS.border)
    self.abFeedPanel = panel

    -- Header bar
    local hdr = CreateFrame("Frame", nil, panel)
    hdr:SetHeight(24)
    hdr:SetPoint("TOPLEFT", 0, 0)
    hdr:SetPoint("TOPRIGHT", 0, 0)

    local feedTitle = hdr:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    feedTitle:SetPoint("LEFT", 8, 0)
    feedTitle:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    feedTitle:SetText(Tr("Appâts détectés (0)", "Baits spotted (0)"))
    self.abFeedTitle = feedTitle

    local clearBtn = self:BindText(CreateFlatButton(hdr, 54, 18, "Vider"), "Vider", "Clear")
    clearBtn:SetPoint("RIGHT", -6, 0)
    clearBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
    clearBtn:SetScript("OnClick", function()
        if AntiBait then
            AntiBait:ClearBaits()
        end
    end)

    local statsBadge = CreateFrame("Frame", nil, hdr, BACKDROP_TEMPLATE)
    statsBadge:SetHeight(18)
    statsBadge:SetWidth(205)
    statsBadge:SetPoint("RIGHT", clearBtn, "LEFT", -6, 0)
    ApplyDarkBackdrop(statsBadge, COLORS.bg, COLORS.border)
    local statsText = statsBadge:CreateFontString(nil, "OVERLAY", FONT_SUB)
    statsText:SetPoint("CENTER", 0, 0)
    statsText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.abStatsText = statsText

    local hDiv = panel:CreateTexture(nil, "ARTWORK")
    hDiv:SetHeight(1)
    hDiv:SetPoint("TOPLEFT", 1, -24)
    hDiv:SetPoint("TOPRIGHT", -1, -24)
    hDiv:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)

    -- Column headers
    local colHdr = CreateFrame("Frame", nil, panel)
    colHdr:SetHeight(18)
    colHdr:SetPoint("TOPLEFT", 4, -26)
    colHdr:SetPoint("TOPRIGHT", -4, -26)

    local function AddCol(fr, en, x, w, align)
        local fs = UI:BindText(colHdr:CreateFontString(nil, "OVERLAY", FONT_SUB), fr, en)
        fs:SetPoint("LEFT", x, 0)
        fs:SetWidth(w)
        fs:SetJustifyH(align or "LEFT")
        fs:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    end
    AddCol("Composant (Qté)", "Material (Qty)", 6, 200, "LEFT")
    AddCol("Prix appât", "Bait price", 210, 82, "RIGHT")
    AddCol("Mur marché", "Market wall", 296, 102, "RIGHT")
    AddCol("Profit net", "Net profit", 402, 108, "RIGHT")
    AddCol("Action", "Action", 516, 86, "CENTER")

    local listArea = CreateFrame("Frame", nil, panel)
    listArea:SetPoint("TOPLEFT", 4, -46)
    listArea:SetPoint("BOTTOMRIGHT", -4, 4)
    listArea:EnableMouseWheel(true)
    listArea:SetScript("OnMouseWheel", function(_, delta)
        local total = AntiBait and #AntiBait.baits or 0
        local visible = math.max(1, math.floor((listArea:GetHeight() or 300) / ANTIBAIT_ROW_HEIGHT))
        local maxOff = math.max(0, total - visible)
        UI.abScrollOffset = math.max(0, math.min(maxOff, (UI.abScrollOffset or 0) - delta))
        UI:RefreshAntiBait()
    end)
    self.abListArea = listArea

    local emptyText = listArea:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    emptyText:SetPoint("CENTER", 0, 12)
    emptyText:SetWidth(460)
    emptyText:SetJustifyH("CENTER")
    emptyText:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self.abEmptyText = emptyText

    -- Pre-create rows
    for i = 1, MAX_ANTIBAIT_ROWS do
        local row = CreateFrame("Frame", nil, listArea, BACKDROP_TEMPLATE)
        row:SetHeight(ANTIBAIT_ROW_HEIGHT - 2)
        row:SetPoint("TOPLEFT", 0, -((i - 1) * ANTIBAIT_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", 0, -((i - 1) * ANTIBAIT_ROW_HEIGHT))
        ApplyDarkBackdrop(row, { 0, 0, 0, 0 }, { 0, 0, 0, 0 })
        row:EnableMouse(true)
        row.isAlt = (i % 2 == 0)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0)
        row.bg = bg

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(22, 22)
        icon:SetPoint("LEFT", 6, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.icon = icon

        local nameText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
        nameText:SetWidth(174)
        nameText:SetJustifyH("LEFT")
        nameText:SetWordWrap(false)
        row.nameText = nameText

        local baitPriceText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        baitPriceText:SetPoint("LEFT", 210, 0)
        baitPriceText:SetWidth(82)
        baitPriceText:SetJustifyH("RIGHT")
        row.baitPriceText = baitPriceText

        local wallText = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
        wallText:SetPoint("LEFT", 296, 0)
        wallText:SetWidth(102)
        wallText:SetJustifyH("RIGHT")
        wallText:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
        row.wallText = wallText

        local profitText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        profitText:SetPoint("LEFT", 402, 0)
        profitText:SetWidth(108)
        profitText:SetJustifyH("RIGHT")
        row.profitText = profitText

        local buyBtn = CreateFlatButton(row, 84, 22, Tr("Snipe", "Snipe"))
        buyBtn:SetPoint("RIGHT", -6, 0)
        buyBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        buyBtn:SetScript("OnClick", function(_, button)
            if not row.deal or not AntiBait then
                return
            end
            if button == "RightButton" then
                local isPend = AntiBait:IsPurchasePendingForItem(row.deal.itemID)
                if isPend then
                    AntiBait:CancelActivePurchase(false)
                end
            else
                AntiBait:BuyOrConfirmDeal(row.deal)
            end
        end)
        row.buyBtn = buyBtn

        row:SetScript("OnEnter", function(self)
            self.bg:SetColorTexture(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], COLORS.rowHover[4])
            if self.deal then
                local d = self.deal
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(
                    (d.isClassicTrap and Tr("|cffF59E0B[APPÂT]|r ", "|cffF59E0B[BAIT]|r ") or Tr("|cffA3E635[LOT BAS]|r ", "|cffA3E635[LOW LOT]|r "))
                    .. (d.itemLink or d.itemName)
                )
                GameTooltip:AddDoubleLine(Tr("Quantité à sniper :", "Quantity to snipe:"), string.format("x%d (palier 1 : x%d)", d.baitQty, d.tier1Qty), 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Prix unitaire appât :", "Bait unit price:"), Data:FormatMoney(d.minUnitPrice, false, true), 0.78, 0.81, 0.85, 0.64, 0.90, 0.21)
                GameTooltip:AddDoubleLine(Tr("Coût total :", "Total cost:"), Data:FormatMoney(d.totalCost), 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Mur du marché :", "Real market wall:"), string.format("%s (-%.0f%%)", Data:FormatMoney(d.wallPrice, false, true), d.discountPct), 0.78, 0.81, 0.85, 0.96, 0.62, 0.04)
                GameTooltip:AddDoubleLine(Tr("Revente nette (-5%) :", "Net resale (-5%):"), Data:FormatMoney(d.resaleUnitNet * d.baitQty), 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Profit net estimé :", "Est. net profit:"), string.format("|cffA3E635%s (+%.0f%% ROI)|r", Data:FormatMoney(d.estNetProfit, true), d.roiPct), 0.64, 0.90, 0.21, 1, 1, 1)
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(Tr("Clic gauche (x2) : verrouille puis confirme l'achat sécurisé.", "Left-click (x2): locks price then confirms safe purchase."), 0.72, 0.76, 0.82, true)
                GameTooltip:AddLine(Tr("Garde-fou : si le prix remonte avant confirmation, l'achat s'annule tout seul.", "Safety guard: if price jumps before confirm, purchase auto-cancels."), 0.58, 0.62, 0.68, true)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function(self)
            if self.isConfirming then
                self.bg:SetColorTexture(COLORS.accentFill[1], COLORS.accentFill[2], COLORS.accentFill[3], 0.65)
            elseif self.isAlt then
                self.bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.55)
            else
                self.bg:SetColorTexture(0, 0, 0, 0)
            end
            GameTooltip:Hide()
        end)

        row:Hide()
        self.abRows[i] = row
    end
end

function UI:UpdateAntiBaitStatus()
    if not self.abStatusLabel or not AntiBait then
        return
    end
    self.abStatusLabel:SetText(AntiBait.statusText or "")
    if self.abStatusRight then
        self.abStatusRight:SetText(AntiBait.statusRightText or "")
    end
    if self.abStatusDot then
        if AntiBait.isScanning then
            self.abStatusDot:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        elseif #AntiBait.baits > 0 then
            self.abStatusDot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        else
            self.abStatusDot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        end
    end
    if self.abStatusProgress and self.abStatusBar then
        if AntiBait.isScanning and AntiBait.progress and AntiBait.progress > 0 then
            local maxW = math.max(1, (self.abStatusBar:GetWidth() or 600) - 2)
            self.abStatusProgress:SetWidth(math.max(2, math.floor(maxW * AntiBait.progress)))
            self.abStatusProgress:Show()
        else
            self.abStatusProgress:Hide()
        end
    end
end

function UI:RefreshAntiBait()
    if not self.isInitialized or not self.abFeedPanel or not AntiBait then
        return
    end

    local ahOpen = Core:IsAHOpen()

    -- Scope buttons
    local curScope = AntiBait:GetScope()
    for id, btn in pairs(self.abScopeButtons or {}) do
        if id == curScope then
            btn:SetStyle(COLORS.amberFill, COLORS.accentHover, COLORS.amber, COLORS.accent, COLORS.amber)
        else
            btn:SetStyle(COLORS.surfaceAlt, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
        end
    end

    -- Start / Stop button
    if self.abStartBtn then
        if AntiBait.isScanning then
            self.abStartBtn.label:SetText(Tr("Stop Anti-Bait", "Stop Anti-Bait"))
            self.abStartBtn:SetStyle(COLORS.dangerFill, COLORS.dangerFill, COLORS.danger, COLORS.danger, COLORS.danger)
        elseif ahOpen and Core.useModernAH then
            self.abStartBtn.label:SetText(Tr("Start Anti-Bait", "Start Anti-Bait"))
            self.abStartBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            self.abStartBtn.label:SetText(Tr("Start Anti-Bait", "Start Anti-Bait"))
            self.abStartBtn:SetStyle(COLORS.bg, COLORS.bg, COLORS.border, COLORS.border, COLORS.dim)
        end
    end

    -- Discount threshold & Budget buttons
    if self.abDiscText then
        self.abDiscText:SetText(string.format("-%d%%", AntiBait:GetMinDiscountPct()))
    end
    local curBudget = AntiBait:GetMaxBudgetGold()
    for g, btn in pairs(self.abBudgetButtons or {}) do
        if g == curBudget then
            btn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            btn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end

    -- Stats badge & title
    local baits = AntiBait.baits or {}
    local total = #baits
    if self.abFeedTitle then
        self.abFeedTitle:SetText(TrF("Appâts détectés (%d)", "Baits spotted (%d)", total))
    end
    if self.abStatsText then
        local st = AntiBait.sessionStats
        self.abStatsText:SetText(TrF(
            "Volés : |cffF3F4F6%d|r (%d u.)  |  |cffA3E635%s|r",
            "Stolen: |cffF3F4F6%d|r (%d u.)  |  |cffA3E635%s|r",
            st.count or 0,
            st.units or 0,
            Data:FormatMoney(st.estProfit or 0, true)
        ))
    end

    self:UpdateAntiBaitStatus()

    -- Empty state
    if self.abEmptyText then
        if total == 0 then
            if not Core.useModernAH then
                self.abEmptyText:SetText(Tr("Le mode Anti-Bait nécessite l'Hôtel des Ventes moderne (commodities) de WoW Forever.", "Anti-Bait requires WoW Forever's modern commodity Auction House."))
            elseif AntiBait.isScanning then
                self.abEmptyText:SetText(TrF(
                    "Surveillance en cours (Passage #%d)...\nDès qu'un baiter pose un composant >= %d%% sous le vrai mur du marché, il apparaîtra ici.",
                    "Hunting baits (Pass #%d)...\nAs soon as a baiter lists a material >= %d%% below the real market wall, it will appear here.",
                    AntiBait.cycleCount or 1,
                    AntiBait:GetMinDiscountPct()
                ))
            else
                self.abEmptyText:SetText(Tr(
                    "Cliquez sur « Start Anti-Bait » à l'HV pour scanner en boucle les composants d'enchantement et voler les appâts sous-évalués (achat sécurisé en 2 clics).",
                    "Click 'Start Anti-Bait' at the AH to continuously scan enchanting materials and snap up underpriced baits (safe 2-click purchase)."
                ))
            end
            self.abEmptyText:Show()
        else
            self.abEmptyText:Hide()
        end
    end

    local visible = math.max(1, math.min(#self.abRows, math.floor(((self.abListArea and self.abListArea:GetHeight()) or 320) / ANTIBAIT_ROW_HEIGHT)))
    local maxOff = math.max(0, total - visible)
    if (self.abScrollOffset or 0) > maxOff then
        self.abScrollOffset = maxOff
    end

    for i = 1, #self.abRows do
        local row = self.abRows[i]
        local deal = (i <= visible) and baits[(self.abScrollOffset or 0) + i] or nil
        if deal then
            local isPend, pState = AntiBait:IsPurchasePendingForItem(deal.itemID)
            row.deal = deal
            row.isConfirming = (isPend and pState == "CONFIRM_COMMODITY")
            row.icon:SetTexture(deal.texture or "Interface\\Icons\\INV_Misc_QuestionMark")

            local tag = deal.isClassicTrap and "|cffF59E0B[APPÂT]|r " or "|cffA3E635[LOT]|r "
            row.nameText:SetText(string.format("%s|cffF3F4F6%dx|r %s", tag, deal.baitQty, deal.itemLink or deal.itemName))
            row.baitPriceText:SetText(Data:FormatMoney(deal.minUnitPrice))
            row.wallText:SetText(string.format("%s |cffF59E0B(-%.0f%%)|r", Data:FormatMoney(deal.wallPrice), deal.discountPct))
            row.profitText:SetText(string.format("|cffA3E635%s|r", Data:FormatMoney(deal.estNetProfit, true)))

            if row.isConfirming then
                row:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
                row.bg:SetColorTexture(COLORS.accentFill[1], COLORS.accentFill[2], COLORS.accentFill[3], 0.65)
                row.buyBtn.label:SetText(Tr("Confirmer!", "Confirm!"))
                row.buyBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
            elseif isPend then
                row:SetBackdropBorderColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 0.9)
                row.bg:SetColorTexture(COLORS.amberFill[1], COLORS.amberFill[2], COLORS.amberFill[3], 0.45)
                row.buyBtn.label:SetText("...")
                row.buyBtn:SetStyle(COLORS.bg, COLORS.bg, COLORS.border, COLORS.border, COLORS.dim)
            else
                row:SetBackdropBorderColor(0, 0, 0, 0)
                if row.isAlt then
                    row.bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.55)
                else
                    row.bg:SetColorTexture(0, 0, 0, 0)
                end
                row.buyBtn.label:SetText(Tr("Snipe", "Snipe"))
                if ahOpen then
                    row.buyBtn:SetStyle(COLORS.amberFill, COLORS.accentHover, COLORS.amber, COLORS.accent, COLORS.amber)
                else
                    row.buyBtn:SetStyle(COLORS.bg, COLORS.bg, COLORS.border, COLORS.border, COLORS.dim)
                end
            end
            row:Show()
        else
            row.deal = nil
            row.isConfirming = false
            row:SetBackdropBorderColor(0, 0, 0, 0)
            row:Hide()
        end
    end
end
