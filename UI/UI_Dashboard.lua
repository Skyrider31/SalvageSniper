local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF
local Data = NS.Data
local Core = NS.Core
local UI = NS.UI

local COLORS = UI.COLORS
local BACKDROP_TEMPLATE = UI.BACKDROP_TEMPLATE
local FONT_TITLE = UI.FONT_TITLE
local FONT_TEXT = UI.FONT_TEXT
local FONT_SUB = UI.FONT_SUB
local ApplyDarkBackdrop = UI.ApplyDarkBackdrop
local CreateFlatButton = UI.CreateFlatButton

-- ============================================================================
-- TAB 4: Profit & RNG Dashboard (Tableau de bord + Graphique PO)
-- ============================================================================
local MAX_CHART_COLS = 30
local MAX_BRACKET_ROWS = 8
local MAX_MAT_ROWS = 8
local GRID_LINE_COUNT = 5

local COLOR_BLUE = { 0.376, 0.647, 0.980, 1.00 } -- #60A5FA

--- Formats copper compactly with native coin icons for Y-axis ticks & compact KPI pills.
local function FormatAxisMoney(copper)
    if not copper or math.abs(copper) < 1 then
        return "0" .. Data.COIN_GOLD_SMALL
    end
    local sign = copper < 0 and "-" or ""
    local absC = math.abs(copper)
    if absC >= 100000 then
        -- >= 10g -> whole gold
        return string.format("%s%d%s", sign, math.floor((absC / 10000) + 0.5), Data.COIN_GOLD_SMALL)
    elseif absC >= 10000 then
        -- 1g..9.9g -> 1 decimal gold
        local g = absC / 10000
        if math.abs(g - math.floor(g + 0.5)) < 0.05 then
            return string.format("%s%d%s", sign, math.floor(g + 0.5), Data.COIN_GOLD_SMALL)
        end
        return string.format("%s%.1f%s", sign, g, Data.COIN_GOLD_SMALL)
    elseif absC >= 100 then
        return string.format("%s%d%s", sign, math.floor((absC / 100) + 0.5), Data.COIN_SILVER_SMALL)
    else
        return string.format("%s%d%s", sign, math.floor(absC + 0.5), Data.COIN_COPPER_SMALL)
    end
end

--- Downsamples a long series (e.g. 100 session points) into at most maxPts visual slots
--- while preserving chronological order and cumulative totals cleanly.
local function DownsampleSeries(series, maxPts)
    local n = #series
    if n <= maxPts then
        return series
    end
    local out = {}
    local bucketSize = n / maxPts
    for i = 1, maxPts do
        local startIdx = math.floor((i - 1) * bucketSize) + 1
        local endIdx = math.min(n, math.floor(i * bucketSize))
        if endIdx < startIdx then
            endIdx = startIdx
        end
        local lastPt = series[endIdx]
        local sumProfit, sumEV, sumReal, sumSpent, sumBought, sumDE, sumEvents = 0, 0, 0, 0, 0, 0, 0
        for j = startIdx, endIdx do
            local p = series[j]
            sumProfit = sumProfit + (p.profit or 0)
            sumEV = sumEV + (p.ev or 0)
            sumReal = sumReal + (p.real or 0)
            sumSpent = sumSpent + (p.spent or 0)
            sumBought = sumBought + (p.boughtCount or 0)
            sumDE = sumDE + (p.deCount or 0)
            sumEvents = sumEvents + (p.events or 1)
        end
        out[#out + 1] = {
            label = lastPt.label,
            fullLabel = string.format("%s -> %s", series[startIdx].fullLabel or "", lastPt.fullLabel or ""),
            kind = lastPt.kind,
            profit = sumProfit,
            cumProfit = lastPt.cumProfit or 0,
            ev = sumEV,
            real = sumReal,
            cumEV = lastPt.cumEV or 0,
            cumReal = lastPt.cumReal or 0,
            spent = sumSpent,
            boughtCount = sumBought,
            deCount = sumDE,
            events = sumEvents,
        }
    end
    return out
end

--- Computes a clean rounded Y-axis range [minVal, maxVal] that always includes 0.
local function ComputeAxisRange(minVal, maxVal)
    minVal = math.min(0, minVal or 0)
    maxVal = math.max(0, maxVal or 0)
    if maxVal == 0 and minVal == 0 then
        return 0, 10000 -- 0g .. 1g default empty scale
    end

    local span = maxVal - minVal
    -- Add 12% headroom so peak bars/dots never collide with top border
    if maxVal > 0 then
        maxVal = maxVal + (span * 0.12)
    end
    if minVal < 0 then
        minVal = minVal - (span * 0.12)
    end

    -- Snap max magnitude to a nice round silver/gold step
    local totalSpan = maxVal - minVal
    local rawStep = totalSpan / (GRID_LINE_COUNT - 1)
    local niceSteps = {
        25, 50, 100, 250, 500, 1000, 2500, 5000,
        10000, 20000, 25000, 50000, 100000, 200000,
        250000, 500000, 1000000, 2500000, 5000000, 10000000,
    }
    local step = niceSteps[#niceSteps]
    for _, s in ipairs(niceSteps) do
        if s >= rawStep then
            step = s
            break
        end
    end

    local niceMin = (minVal < 0) and (-math.ceil(math.abs(minVal) / step) * step) or 0
    local niceMax = (maxVal > 0) and (math.ceil(maxVal / step) * step) or 0
    if niceMax <= niceMin then
        niceMax = niceMin + step
    end
    return niceMin, niceMax
end

function UI:GetDashboardPeriod()
    if Core.db and Core.db.settings and Core.db.settings.dashboardPeriod then
        return Core.db.settings.dashboardPeriod
    end
    return "14D"
end

function UI:GetDashboardChartMode()
    if Core.db and Core.db.settings and Core.db.settings.dashboardChartMode then
        return Core.db.settings.dashboardChartMode
    end
    return "CUMUL"
end

function UI:SetDashboardPeriod(period)
    Core:EnsureDB()
    Core.db.settings.dashboardPeriod = period
    self:RefreshDashboard()
end

function UI:SetDashboardChartMode(mode)
    Core:EnsureDB()
    Core.db.settings.dashboardChartMode = mode
    self:RefreshDashboard()
end

function UI:GetDashboardMatKey()
    if Core.db and Core.db.settings and type(Core.db.settings.dashboardMatKey) == "string"
        and Data.MATERIALS_BY_KEY[Core.db.settings.dashboardMatKey] then
        return Core.db.settings.dashboardMatKey
    end
    return "greater_eternal"
end

function UI:SetDashboardMatKey(matKey)
    if not matKey or not Data.MATERIALS_BY_KEY[matKey] then
        return
    end
    Core:EnsureDB()
    Core.db.settings.dashboardMatKey = matKey
    self:RefreshDashboard()
end

function UI:CycleDashboardMat(delta)
    local cur = self:GetDashboardMatKey()
    local curIdx = 1
    for i, m in ipairs(Data.MATERIALS) do
        if m.key == cur then
            curIdx = i
            break
        end
    end
    local n = #Data.MATERIALS
    local nextIdx = ((curIdx - 1 + (delta or 1)) % n) + 1
    self:SetDashboardMatKey(Data.MATERIALS[nextIdx].key)
end

function UI:GetDashboardMatView()
    if Core.db and Core.db.settings and (Core.db.settings.dashboardMatView == "TREND" or Core.db.settings.dashboardMatView == "HOURLY") then
        return Core.db.settings.dashboardMatView
    end
    return "TREND"
end

function UI:SetDashboardMatView(view)
    if view ~= "TREND" and view ~= "HOURLY" then
        return
    end
    Core:EnsureDB()
    Core.db.settings.dashboardMatView = view
    self:RefreshDashboard()
end

local function CreateKPICard(parent, accentColor)
    local card = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    ApplyDarkBackdrop(card, COLORS.surface, COLORS.border)
    card:EnableMouse(true)

    local topBar = card:CreateTexture(nil, "ARTWORK")
    topBar:SetHeight(2)
    topBar:SetPoint("TOPLEFT", 1, -1)
    topBar:SetPoint("TOPRIGHT", -1, -1)
    topBar:SetColorTexture(accentColor[1], accentColor[2], accentColor[3], 0.85)
    card.topBar = topBar

    local title = card:CreateFontString(nil, "OVERLAY", FONT_SUB)
    title:SetPoint("TOPLEFT", 8, -8)
    title:SetPoint("TOPRIGHT", -8, -8)
    title:SetJustifyH("LEFT")
    title:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    card.title = title

    local val = card:CreateFontString(nil, "OVERLAY", FONT_TITLE)
    val:SetPoint("TOPLEFT", 8, -24)
    val:SetPoint("TOPRIGHT", -8, -24)
    val:SetJustifyH("LEFT")
    val:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    card.valueText = val

    local sub = card:CreateFontString(nil, "OVERLAY", FONT_SUB)
    sub:SetPoint("BOTTOMLEFT", 8, 7)
    sub:SetPoint("BOTTOMRIGHT", -8, 7)
    sub:SetJustifyH("LEFT")
    sub:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    card.subText = sub

    card:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.75)
        if self.onHoverTooltip then
            self:onHoverTooltip()
        end
    end)
    card:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        GameTooltip:Hide()
    end)

    return card
end

function UI:BuildDashboardTab(parent)
    self.dashPeriodButtons = {}
    self.dashModeButtons = {}
    self.dashChartCols = {}
    self.dashGridLines = {}
    self.dashBracketRows = {}
    self.dashMatRows = {}

    -- ========================================================================
    -- 1. Top Filter & Chart Mode Bar
    -- ========================================================================
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(30)
    bar:SetPoint("TOPLEFT", 10, -8)
    bar:SetPoint("TOPRIGHT", -10, -8)
    self.dashTopBar = bar

    local periodDefs = {
        { id = "SESSION", fr = "Session", en = "Session", w = 50 },
        { id = "7D",      fr = "7j",      en = "7d",      w = 26 },
        { id = "14D",     fr = "14j",     en = "14d",     w = 30 },
        { id = "30D",     fr = "30j",     en = "30d",     w = 30 },
        { id = "ALL",     fr = "Tout",    en = "All",     w = 34 },
    }
    local curX = 0
    for _, def in ipairs(periodDefs) do
        local btn = self:BindText(CreateFlatButton(bar, def.w, 24, def.fr), def.fr, def.en)
        btn:SetPoint("LEFT", bar, "LEFT", curX, 0)
        btn:SetScript("OnClick", function()
            UI:SetDashboardPeriod(def.id)
        end)
        self.dashPeriodButtons[def.id] = btn
        curX = curX + def.w + 3
    end

    -- Separator dot/line
    local sep = bar:CreateTexture(nil, "ARTWORK")
    sep:SetSize(1, 18)
    sep:SetPoint("LEFT", bar, "LEFT", curX + 2, 0)
    sep:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)

    local modeX = curX + 8
    local modeDefs = {
        { id = "CUMUL",      fr = "Cumul",   en = "Cumul.",  w = 54 },
        { id = "DAILY",      fr = "Jour",    en = "Daily",   w = 44 },
        { id = "EV_VS_REAL", fr = "EV/Réel", en = "EV/Real", w = 58 },
        { id = "MAT_PRICES", fr = "Prix",    en = "Prices",  w = 48 },
    }
    for _, def in ipairs(modeDefs) do
        local btn = self:BindText(CreateFlatButton(bar, def.w, 24, def.fr), def.fr, def.en)
        btn:SetPoint("LEFT", bar, "LEFT", modeX, 0)
        btn:SetScript("OnClick", function()
            UI:SetDashboardChartMode(def.id)
        end)
        self.dashModeButtons[def.id] = btn
        modeX = modeX + def.w + 3
    end

    -- Reset History Button (right aligned)
    local resetBtn = self:BindText(CreateFlatButton(bar, 54, 24, "Reset"), "Reset", "Reset")
    resetBtn:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
    resetBtn:SetStyle(COLORS.bg, COLORS.dangerFill, COLORS.border, COLORS.danger, COLORS.muted, COLORS.danger)
    resetBtn.onEnterTooltip = function(btn)
        local charName = Core:GetCharacterName()
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:AddLine(TrF("Réinitialiser le bilan (%s)", "Reset Dashboard (%s)", charName), COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
        GameTooltip:AddLine(Tr("Clic gauche : réinitialise uniquement la session en cours (conserve l'historique journalier).", "Left-click: resets current session only (keeps daily history)."), 0.85, 0.85, 0.85, true)
        GameTooltip:AddLine(Tr("Shift + Clic : efface TOUT l'historique de ce personnage (session + tous les jours + cumul).", "Shift + Click: clears ALL history for this character (session + all days + lifetime)."), 0.94, 0.27, 0.27, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("N'affecte pas vos autres personnages ni les prix HV scannés.", "Does not affect your other characters or scanned AH prices."), 0.65, 0.69, 0.74, true)
        GameTooltip:Show()
    end
    resetBtn:SetScript("OnClick", function()
        local clearAll = (IsShiftKeyDown and IsShiftKeyDown()) and true or false
        Core:ResetHistory(clearAll)
    end)
    self.dashResetBtn = resetBtn

    -- Active character badge (between mode buttons and Reset)
    local charBadge = CreateFrame("Frame", nil, bar, BACKDROP_TEMPLATE)
    charBadge:SetHeight(24)
    charBadge:SetPoint("LEFT", bar, "LEFT", modeX + 4, 0)
    charBadge:SetPoint("RIGHT", resetBtn, "LEFT", -6, 0)
    ApplyDarkBackdrop(charBadge, COLORS.bg, COLORS.border)
    charBadge:EnableMouse(true)

    local charBadgeText = charBadge:CreateFontString(nil, "OVERLAY", FONT_SUB)
    charBadgeText:SetPoint("LEFT", 6, 0)
    charBadgeText:SetPoint("RIGHT", -6, 0)
    charBadgeText:SetJustifyH("CENTER")
    charBadgeText:SetWordWrap(false)
    charBadgeText:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    charBadge.text = charBadgeText

    charBadge:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.75)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(TrF("Statistiques par personnage : %s", "Per-character stats: %s", Core:GetCharacterName()), COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
        GameTooltip:AddLine(Tr("Le Bilan, les Ventes HV et la session DE sont isolés pour ce personnage.", "Dashboard, AH Sales and DE session are isolated to this character."), 0.85, 0.85, 0.85, true)
        GameTooltip:AddLine(Tr("Les prix HV scannés et vos réglages restent partagés sur tout le compte.", "Scanned AH prices and settings remain shared across your account."), 0.65, 0.69, 0.74, true)
        GameTooltip:Show()
    end)
    charBadge:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        GameTooltip:Hide()
    end)
    self.dashCharBadge = charBadge

    -- ========================================================================
    -- 2. KPI Summary Cards Row (4 cards)
    -- ========================================================================
    local kpiRow = CreateFrame("Frame", nil, parent)
    kpiRow:SetHeight(68)
    kpiRow:SetPoint("TOPLEFT", 10, -44)
    kpiRow:SetPoint("TOPRIGHT", -10, -44)
    self.dashKPIRow = kpiRow

    local kpiGap = 6
    local kpiW = math.floor((620 - (kpiGap * 3)) / 4)

    local cardProfit = CreateKPICard(kpiRow, COLORS.accent)
    cardProfit:SetSize(kpiW, 68)
    cardProfit:SetPoint("TOPLEFT", 0, 0)
    self:BindText(cardProfit.title, "PROFIT MÉTHODE", "METHOD PROFIT")
    self.dashCardProfit = cardProfit

    local cardFlow = CreateKPICard(kpiRow, COLOR_BLUE)
    cardFlow:SetSize(kpiW, 68)
    cardFlow:SetPoint("TOPLEFT", kpiW + kpiGap, 0)
    self:BindText(cardFlow.title, "DÉPENSÉ  ->  LOOT", "SPENT -> LOOT")
    self.dashCardFlow = cardFlow

    local cardRNG = CreateKPICard(kpiRow, COLORS.amber)
    cardRNG:SetSize(kpiW, 68)
    cardRNG:SetPoint("TOPLEFT", (kpiW + kpiGap) * 2, 0)
    self:BindText(cardRNG.title, "CHANCE RNG", "RNG LUCK")
    self.dashCardRNG = cardRNG

    local cardVol = CreateKPICard(kpiRow, COLORS.muted)
    cardVol:SetPoint("TOPLEFT", (kpiW + kpiGap) * 3, 0)
    cardVol:SetPoint("BOTTOMRIGHT", 0, 0)
    self:BindText(cardVol.title, "VOLUME & MOY.", "VOLUME & AVG")
    self.dashCardVol = cardVol

    -- ========================================================================
    -- 3. Interactive Gold Profit Graph Card
    -- ========================================================================
    local graphCard = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    graphCard:SetHeight(284)
    graphCard:SetPoint("TOPLEFT", 10, -118)
    graphCard:SetPoint("TOPRIGHT", -10, -118)
    ApplyDarkBackdrop(graphCard, COLORS.surface, COLORS.border)
    self.dashGraphCard = graphCard

    local graphTitle = graphCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    graphTitle:SetPoint("TOPLEFT", 10, -8)
    graphTitle:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self.dashGraphTitle = graphTitle

    local legendText = graphCard:CreateFontString(nil, "OVERLAY", FONT_SUB)
    legendText:SetPoint("TOPRIGHT", -10, -9)
    legendText:SetJustifyH("RIGHT")
    legendText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.dashLegendText = legendText

    -- Compact Material Price History Controls Bar (shown only in MAT_PRICES mode)
    local matBar = CreateFrame("Frame", nil, graphCard)
    matBar:SetHeight(22)
    matBar:SetPoint("TOPLEFT", 10, -27)
    matBar:SetPoint("TOPRIGHT", -10, -27)
    matBar:Hide()
    self.dashMatBar = matBar

    local matPrevBtn = CreateFlatButton(matBar, 20, 20, "<")
    matPrevBtn:SetPoint("LEFT", 0, 0)
    matPrevBtn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    matPrevBtn:SetScript("OnClick", function()
        UI:CycleDashboardMat(-1)
    end)

    local matBox = CreateFrame("Button", nil, matBar, BACKDROP_TEMPLATE)
    matBox:SetSize(200, 20)
    matBox:SetPoint("LEFT", matPrevBtn, "RIGHT", 3, 0)
    ApplyDarkBackdrop(matBox, COLORS.bg, COLORS.border)
    matBox:EnableMouse(true)
    matBox:EnableMouseWheel(true)
    matBox:SetScript("OnMouseWheel", function(_, delta)
        UI:CycleDashboardMat(delta > 0 and -1 or 1)
    end)
    matBox:SetScript("OnClick", function()
        UI:CycleDashboardMat(1)
    end)
    matBox:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Sélecteur de composant", "Material Selector"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Molette ou clic : changer de composant (ou cliquez sur un composant dans le tableau en bas à droite).", "Mousewheel or click: switch material (or click any material in the bottom-right table)."), 0.85, 0.88, 0.92, true)
        GameTooltip:Show()
    end)
    matBox:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        GameTooltip:Hide()
    end)

    local matIcon = matBox:CreateTexture(nil, "ARTWORK")
    matIcon:SetSize(14, 14)
    matIcon:SetPoint("LEFT", 4, 0)
    matIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    self.dashMatIcon = matIcon

    local matNameTxt = matBox:CreateFontString(nil, "OVERLAY", FONT_SUB)
    matNameTxt:SetPoint("LEFT", matIcon, "RIGHT", 5, 0)
    matNameTxt:SetPoint("RIGHT", -4, 0)
    matNameTxt:SetJustifyH("LEFT")
    matNameTxt:SetWordWrap(false)
    matNameTxt:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self.dashMatNameText = matNameTxt

    local matNextBtn = CreateFlatButton(matBar, 20, 20, ">")
    matNextBtn:SetPoint("LEFT", matBox, "RIGHT", 3, 0)
    matNextBtn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    matNextBtn:SetScript("OnClick", function()
        UI:CycleDashboardMat(1)
    end)

    -- Right sub-view pills: Trend | By Hour (0-23h)
    self.dashMatViewButtons = {}
    local hourlyBtn = self:BindText(CreateFlatButton(matBar, 82, 20, "Par heure"), "Par heure", "By Hour")
    hourlyBtn:SetPoint("RIGHT", 0, 0)
    hourlyBtn:SetScript("OnClick", function()
        UI:SetDashboardMatView("HOURLY")
    end)
    self.dashMatViewButtons["HOURLY"] = hourlyBtn

    local trendBtn = self:BindText(CreateFlatButton(matBar, 72, 20, "Tendance"), "Tendance", "Trend")
    trendBtn:SetPoint("RIGHT", hourlyBtn, "LEFT", -3, 0)
    trendBtn:SetScript("OnClick", function()
        UI:SetDashboardMatView("TREND")
    end)
    self.dashMatViewButtons["TREND"] = trendBtn

    local adviceTxt = matBar:CreateFontString(nil, "OVERLAY", FONT_SUB)
    adviceTxt:SetPoint("LEFT", matNextBtn, "RIGHT", 8, 0)
    adviceTxt:SetPoint("RIGHT", trendBtn, "LEFT", -6, 0)
    adviceTxt:SetJustifyH("CENTER")
    adviceTxt:SetWordWrap(false)
    self.dashMatAdviceText = adviceTxt

    -- Inner plot area (leaves 56px left for Y-axis ticks, 26px bottom for X-axis labels)
    local plot = CreateFrame("Frame", nil, graphCard, BACKDROP_TEMPLATE)
    plot:SetPoint("TOPLEFT", 58, -30)
    plot:SetPoint("BOTTOMRIGHT", -12, 26)
    ApplyDarkBackdrop(plot, COLORS.bg, COLORS.border)
    self.dashPlot = plot

    -- Horizontal gridlines + Y-axis labels
    for i = 1, GRID_LINE_COUNT do
        local gl = plot:CreateTexture(nil, "BACKGROUND")
        gl:SetHeight(1)
        gl:SetColorTexture(1, 1, 1, 0.06)

        local yLbl = graphCard:CreateFontString(nil, "OVERLAY", FONT_SUB)
        yLbl:SetWidth(50)
        yLbl:SetJustifyH("RIGHT")
        yLbl:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

        self.dashGridLines[i] = { line = gl, label = yLbl }
    end

    -- Zero reference line (brighter when negative values exist)
    local zeroLine = plot:CreateTexture(nil, "BORDER")
    zeroLine:SetHeight(1)
    zeroLine:SetColorTexture(1, 1, 1, 0.24)
    zeroLine:Hide()
    self.dashZeroLine = zeroLine

    -- Pre-allocate chart column widgets (bars, area fill, dots, lines, hover bands, X labels)
    local hasNativeLine = (type(plot.CreateLine) == "function")
    for i = 1, MAX_CHART_COLS do
        local col = {}

        local hit = CreateFrame("Button", nil, plot)
        hit:EnableMouse(true)
        hit:Hide()
        col.hit = hit

        local hoverBand = hit:CreateTexture(nil, "BACKGROUND")
        hoverBand:SetAllPoints(hit)
        hoverBand:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.08)
        hoverBand:Hide()
        col.hoverBand = hoverBand

        local barA = plot:CreateTexture(nil, "ARTWORK")
        barA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.85)
        barA:Hide()
        col.barA = barA

        local barB = plot:CreateTexture(nil, "ARTWORK")
        barB:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 0.78)
        barB:Hide()
        col.barB = barB

        if hasNativeLine then
            local lineA = plot:CreateLine(nil, "OVERLAY")
            lineA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
            lineA:SetThickness(2)
            lineA:Hide()
            col.lineA = lineA

            local lineB = plot:CreateLine(nil, "OVERLAY")
            lineB:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 0.75)
            lineB:SetThickness(1.5)
            lineB:Hide()
            col.lineB = lineB
        end

        local dotA = plot:CreateTexture(nil, "OVERLAY")
        dotA:SetSize(6, 6)
        dotA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        dotA:Hide()
        col.dotA = dotA

        local dotB = plot:CreateTexture(nil, "OVERLAY")
        dotB:SetSize(5, 5)
        dotB:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 0.90)
        dotB:Hide()
        col.dotB = dotB

        local xLbl = graphCard:CreateFontString(nil, "OVERLAY", FONT_SUB)
        xLbl:SetJustifyH("CENTER")
        xLbl:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        xLbl:Hide()
        col.xLbl = xLbl

        hit:SetScript("OnEnter", function(self)
            hoverBand:Show()
            if col.pt then
                UI:ShowDashboardPointTooltip(self, col.pt)
            end
        end)
        hit:SetScript("OnLeave", function()
            hoverBand:Hide()
            GameTooltip:Hide()
        end)

        self.dashChartCols[i] = col
    end

    -- Empty state message inside plot
    local emptyText = plot:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    emptyText:SetPoint("CENTER", 0, 0)
    emptyText:SetWidth(440)
    emptyText:SetJustifyH("CENTER")
    emptyText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    emptyText:Hide()
    self.dashEmptyText = emptyText

    -- ========================================================================
    -- 4. Bottom Split Row: Bracket Profitability (left) + Top Mats Looted (right)
    -- ========================================================================
    local bottomY = -408
    local halfW = 307

    -- Left Card: Bracket Profitability
    local brCard = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    brCard:SetWidth(halfW)
    brCard:SetPoint("TOPLEFT", 10, bottomY)
    brCard:SetPoint("BOTTOMLEFT", 10, 10)
    ApplyDarkBackdrop(brCard, COLORS.surface, COLORS.border)
    self.dashBracketCard = brCard

    local brTitle = brCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    brTitle:SetPoint("TOPLEFT", 10, -8)
    brTitle:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self:BindText(brTitle, "Rentabilité par palier (ilvl)", "Profit by Bracket (ilvl)")

    local brSub = brCard:CreateFontString(nil, "OVERLAY", FONT_SUB)
    brSub:SetPoint("TOPRIGHT", -10, -9)
    brSub:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self.dashBracketSub = brSub

    -- Column header strip
    local brHdr = CreateFrame("Frame", nil, brCard)
    brHdr:SetHeight(18)
    brHdr:SetPoint("TOPLEFT", 8, -28)
    brHdr:SetPoint("TOPRIGHT", -8, -28)
    local brHdrBg = brHdr:CreateTexture(nil, "BACKGROUND")
    brHdrBg:SetAllPoints()
    brHdrBg:SetColorTexture(COLORS.bg[1], COLORS.bg[2], COLORS.bg[3], 0.85)

    local brCol1 = brHdr:CreateFontString(nil, "OVERLAY", FONT_SUB)
    brCol1:SetPoint("LEFT", 6, 0)
    brCol1:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self:BindText(brCol1, "Palier", "Bracket")

    local brCol2 = brHdr:CreateFontString(nil, "OVERLAY", FONT_SUB)
    brCol2:SetPoint("LEFT", 80, 0)
    brCol2:SetWidth(36)
    brCol2:SetJustifyH("RIGHT")
    brCol2:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self:BindText(brCol2, "Qté", "Qty")

    local brCol3 = brHdr:CreateFontString(nil, "OVERLAY", FONT_SUB)
    brCol3:SetPoint("LEFT", 120, 0)
    brCol3:SetWidth(78)
    brCol3:SetJustifyH("RIGHT")
    brCol3:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self:BindText(brCol3, "Dépensé", "Spent")

    local brCol4 = brHdr:CreateFontString(nil, "OVERLAY", FONT_SUB)
    brCol4:SetPoint("RIGHT", -6, 0)
    brCol4:SetWidth(88)
    brCol4:SetJustifyH("RIGHT")
    brCol4:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self:BindText(brCol4, "Profit est.", "Est. Profit")

    local brEmpty = brCard:CreateFontString(nil, "OVERLAY", FONT_SUB)
    brEmpty:SetPoint("CENTER", 0, -14)
    brEmpty:SetWidth(260)
    brEmpty:SetJustifyH("CENTER")
    brEmpty:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    brEmpty:Hide()
    self.dashBracketEmpty = brEmpty

    for i = 1, MAX_BRACKET_ROWS do
        local row = CreateFrame("Button", nil, brCard)
        row:SetHeight(24)
        row:SetPoint("TOPLEFT", 8, -48 - ((i - 1) * 26))
        row:SetPoint("TOPRIGHT", -8, -48 - ((i - 1) * 26))
        row:EnableMouse(true)
        row:Hide()

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], (i % 2 == 0) and 0.45 or 0.15)
        row.bg = bg

        local fill = row:CreateTexture(nil, "BORDER")
        fill:SetPoint("TOPLEFT", 0, 0)
        fill:SetPoint("BOTTOMLEFT", 0, 0)
        fill:SetWidth(1)
        fill:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.14)
        row.fill = fill

        local lbl = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        lbl:SetPoint("LEFT", 6, 0)
        lbl:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
        row.lbl = lbl

        local qty = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
        qty:SetPoint("LEFT", 80, 0)
        qty:SetWidth(36)
        qty:SetJustifyH("RIGHT")
        qty:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
        row.qty = qty

        local spent = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
        spent:SetPoint("LEFT", 120, 0)
        spent:SetWidth(78)
        spent:SetJustifyH("RIGHT")
        spent:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
        row.spent = spent

        local prof = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        prof:SetPoint("RIGHT", -6, 0)
        prof:SetWidth(88)
        prof:SetJustifyH("RIGHT")
        row.prof = prof

        row:SetScript("OnEnter", function(self)
            self.bg:SetColorTexture(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], 0.85)
            if self.data then
                local b = self.data
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine("ilvl " .. (b.label or ""), COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
                GameTooltip:AddDoubleLine(Tr("Objets achetés :", "Items bought:"), tostring(b.count), 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Total dépensé :", "Total spent:"), Data:FormatMoney(b.spent), 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("EV nette totale :", "Total net EV:"), Data:FormatMoney(b.ev), 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Profit estimé :", "Est. profit:"), "|cffA3E635" .. Data:FormatMoney(b.profit, true) .. "|r", 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Marge moyenne :", "Avg. margin:"), string.format("%.1f%%", b.marginPct or 0), 0.78, 0.81, 0.85, 0.64, 0.90, 0.21)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function(self)
            self.bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], (i % 2 == 0) and 0.45 or 0.15)
            GameTooltip:Hide()
        end)

        self.dashBracketRows[i] = row
    end

    -- Right Card: Top Materials Looted (DE)
    local matCard = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    matCard:SetPoint("TOPLEFT", brCard, "TOPRIGHT", 6, 0)
    matCard:SetPoint("BOTTOMRIGHT", -10, 10)
    ApplyDarkBackdrop(matCard, COLORS.surface, COLORS.border)
    self.dashMatCard = matCard

    local matTitle = matCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    matTitle:SetPoint("TOPLEFT", 10, -8)
    matTitle:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self:BindText(matTitle, "Top composants lootés (DE)", "Top Looted Mats (DE)")

    local matSub = matCard:CreateFontString(nil, "OVERLAY", FONT_SUB)
    matSub:SetPoint("TOPRIGHT", -10, -9)
    matSub:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    self.dashMatSub = matSub

    -- Column header strip
    local matHdr = CreateFrame("Frame", nil, matCard)
    matHdr:SetHeight(18)
    matHdr:SetPoint("TOPLEFT", 8, -28)
    matHdr:SetPoint("TOPRIGHT", -8, -28)
    local matHdrBg = matHdr:CreateTexture(nil, "BACKGROUND")
    matHdrBg:SetAllPoints()
    matHdrBg:SetColorTexture(COLORS.bg[1], COLORS.bg[2], COLORS.bg[3], 0.85)

    local mCol1 = matHdr:CreateFontString(nil, "OVERLAY", FONT_SUB)
    mCol1:SetPoint("LEFT", 6, 0)
    mCol1:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self:BindText(mCol1, "Composant", "Material")

    local mCol2 = matHdr:CreateFontString(nil, "OVERLAY", FONT_SUB)
    mCol2:SetPoint("RIGHT", -96, 0)
    mCol2:SetWidth(48)
    mCol2:SetJustifyH("RIGHT")
    mCol2:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self:BindText(mCol2, "Qté", "Qty")

    local mCol3 = matHdr:CreateFontString(nil, "OVERLAY", FONT_SUB)
    mCol3:SetPoint("RIGHT", -6, 0)
    mCol3:SetWidth(88)
    mCol3:SetJustifyH("RIGHT")
    mCol3:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self:BindText(mCol3, "Valeur (-5%)", "Net (-5%)")

    local matEmpty = matCard:CreateFontString(nil, "OVERLAY", FONT_SUB)
    matEmpty:SetPoint("CENTER", 0, -14)
    matEmpty:SetWidth(260)
    matEmpty:SetJustifyH("CENTER")
    matEmpty:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    matEmpty:Hide()
    self.dashMatEmpty = matEmpty

    for i = 1, MAX_MAT_ROWS do
        local row = CreateFrame("Button", nil, matCard)
        row:SetHeight(24)
        row:SetPoint("TOPLEFT", 8, -48 - ((i - 1) * 26))
        row:SetPoint("TOPRIGHT", -8, -48 - ((i - 1) * 26))
        row:EnableMouse(true)
        row:Hide()

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], (i % 2 == 0) and 0.45 or 0.15)
        row.bg = bg

        local fill = row:CreateTexture(nil, "BORDER")
        fill:SetPoint("TOPLEFT", 0, 0)
        fill:SetPoint("BOTTOMLEFT", 0, 0)
        fill:SetWidth(1)
        fill:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.14)
        row.fill = fill

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("LEFT", 4, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.icon = icon

        local name = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
        name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
        name:SetPoint("RIGHT", row, "RIGHT", -148, 0)
        name:SetJustifyH("LEFT")
        name:SetWordWrap(false)
        name:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
        row.name = name

        local qty = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
        qty:SetPoint("RIGHT", -96, 0)
        qty:SetWidth(48)
        qty:SetJustifyH("RIGHT")
        qty:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
        row.qty = qty

        local val = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
        val:SetPoint("RIGHT", -6, 0)
        val:SetWidth(88)
        val:SetJustifyH("RIGHT")
        row.val = val

        row:SetScript("OnEnter", function(self)
            self.bg:SetColorTexture(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], 0.85)
            if self.data then
                local m = self.data
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(m.name or "", COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
                GameTooltip:AddDoubleLine(Tr("Quantité lootée :", "Looted quantity:"), "x" .. tostring(m.qty), 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Prix unitaire HV :", "AH unit price:"), Data:FormatMoney(m.unitPrice), 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Valeur nette (-5% HV) :", "Net value (-5% AH):"), "|cffA3E635" .. Data:FormatMoney(m.netValue) .. "|r", 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Part des gains DE :", "Share of DE loot:"), string.format("%.1f%%", m.sharePct or 0), 0.78, 0.81, 0.85, 0.64, 0.90, 0.21)
                if (m.soldQty or 0) > 0 and (m.soldNet or 0) > 0 then
                    GameTooltip:AddLine(" ")
                    local unitTag = m.soldUnitNet and (" (" .. Data:FormatMoney(m.soldUnitNet) .. "/u.)") or ""
                    GameTooltip:AddDoubleLine(
                        Tr("Encaissé (Boîte) :", "Real sold (Mail):"),
                        string.format("|cff60A5FAx%d -> %s|r%s", m.soldQty, Data:FormatMoney(m.soldNet), unitTag),
                        0.78, 0.81, 0.85, 1, 1, 1
                    )
                    if m.deUnitNet and m.deUnitNet > 0 then
                        GameTooltip:AddDoubleLine(Tr("Moy. nette au DE :", "Avg. net at DE:"), Data:FormatMoney(m.deUnitNet) .. "/u.", 0.65, 0.69, 0.74, 0.90, 0.92, 0.95)
                    end
                    if m.timingDelta ~= nil and m.timingPct ~= nil then
                        local tc = (m.timingDelta >= 0) and "|cffA3E635" or "|cffF59E0B"
                        GameTooltip:AddDoubleLine(
                            Tr("Timing vente vs DE :", "Sale timing vs DE:"),
                            string.format("%s%s (%+.1f%%)|r", tc, Data:FormatMoney(m.timingDelta, true), m.timingPct),
                            0.65, 0.69, 0.74, 1, 1, 1
                        )
                    end
                end
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(Tr("Cliquez pour voir la courbe de prix & meilleure heure.", "Click to inspect price history & best hour to sell."), 0.60, 0.65, 0.72, true)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnClick", function(self)
            if self.data and self.data.matKey then
                Core:EnsureDB()
                Core.db.settings.dashboardMatKey = self.data.matKey
                Core.db.settings.dashboardChartMode = "MAT_PRICES"
                UI:RefreshDashboard()
            end
        end)
        row:SetScript("OnLeave", function(self)
            self.bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], (i % 2 == 0) and 0.45 or 0.15)
            GameTooltip:Hide()
        end)

        self.dashMatRows[i] = row
    end
end

function UI:ShowDashboardPointTooltip(owner, pt)
    if not pt then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:AddLine(pt.fullLabel or pt.label or "", COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])

    local mode = self:GetDashboardChartMode()
    if mode == "MAT_PRICES" then
        if pt.kind == "HOUR_BAR" then
            if pt.hasData then
                GameTooltip:AddDoubleLine(Tr("Prix moyen à cette heure :", "Avg. price at this hour:"), Data:FormatMoney(pt.price, false, true), 0.78, 0.81, 0.85, 1, 1, 1)
                GameTooltip:AddDoubleLine(Tr("Observations (heures) :", "Observations (hours):"), tostring(pt.samples or 1), 0.78, 0.81, 0.85, 0.85, 0.87, 0.90)
                if pt.isBest then
                    GameTooltip:AddLine(Tr("|cffA3E635★ Meilleure heure historique pour vendre !|r", "|cffA3E635★ Best historical hour to sell!|r"))
                elseif pt.isWorst then
                    GameTooltip:AddLine(Tr("|cffF59E0BHeure la plus basse en moyenne.|r", "|cffF59E0BLowest average hour.|r"))
                end
                if pt.isCurrentHour then
                    GameTooltip:AddLine(Tr("|cff60A5FA• Heure actuelle|r", "|cff60A5FA• Current hour|r"))
                end
            else
                GameTooltip:AddLine(Tr("Aucune donnée enregistrée sur cette tranche horaire.", "No price scans recorded at this hour yet."), 0.65, 0.69, 0.74, true)
            end
        else
            GameTooltip:AddDoubleLine(Tr("Prix moyen :", "Average price:"), Data:FormatMoney(pt.price, false, true), 0.78, 0.81, 0.85, 0.64, 0.90, 0.21)
            if pt.lo and pt.hi and pt.lo ~= pt.hi then
                GameTooltip:AddDoubleLine(Tr("Plage (min – max) :", "Range (min – max):"), string.format("%s – %s", Data:FormatMoney(pt.lo, false, true), Data:FormatMoney(pt.hi, false, true)), 0.78, 0.81, 0.85, 1, 1, 1)
            end
            GameTooltip:AddDoubleLine(Tr("Scans agrégés :", "Scans aggregated:"), tostring(pt.samples or 1), 0.65, 0.69, 0.74, 0.85, 0.87, 0.90)
        end
        GameTooltip:Show()
        return
    elseif mode == "CUMUL" then
        GameTooltip:AddDoubleLine(Tr("Profit cumulé :", "Cumulative profit:"), Data:FormatMoney(pt.cumProfit, true), 0.78, 0.81, 0.85, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("Variation :", "Delta:"), Data:FormatMoney(pt.profit, true), 0.78, 0.81, 0.85, 1, 1, 1)
        if (pt.cumEV or 0) > 0 then
            GameTooltip:AddDoubleLine(Tr("EV cumulée :", "Cumulative EV:"), Data:FormatMoney(pt.cumEV), 0.78, 0.81, 0.85, 0.96, 0.62, 0.04)
        end
        if (pt.cumReal or 0) > 0 then
            GameTooltip:AddDoubleLine(Tr("Loot réel cumulé :", "Cumulative real loot:"), Data:FormatMoney(pt.cumReal), 0.78, 0.81, 0.85, 0.64, 0.90, 0.21)
        end
    elseif mode == "EV_VS_REAL" then
        GameTooltip:AddDoubleLine(Tr("EV théorique :", "Theoretical EV:"), Data:FormatMoney(pt.ev), 0.78, 0.81, 0.85, 0.96, 0.62, 0.04)
        GameTooltip:AddDoubleLine(Tr("Loot réel (-5% HV) :", "Real loot (-5% AH):"), Data:FormatMoney(pt.real), 0.78, 0.81, 0.85, 0.64, 0.90, 0.21)
        if (pt.ev or 0) > 0 and (pt.real or 0) > 0 then
            local diff = pt.real - pt.ev
            local pct = (diff / pt.ev) * 100
            local c = diff >= 0 and "|cffA3E635" or "|cffF59E0B"
            GameTooltip:AddDoubleLine(Tr("Écart RNG :", "RNG delta:"), string.format("%s%s (%+.1f%%)|r", c, Data:FormatMoney(diff, true), pct), 0.78, 0.81, 0.85, 1, 1, 1)
        end
    else
        GameTooltip:AddDoubleLine(Tr("Profit net méthode :", "Method net profit:"), Data:FormatMoney(pt.profit, true), 0.78, 0.81, 0.85, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("Cumul sur la période :", "Running total:"), Data:FormatMoney(pt.cumProfit, true), 0.78, 0.81, 0.85, 0.64, 0.90, 0.21)
    end

    if (pt.boughtCount or 0) > 0 or (pt.deCount or 0) > 0 or (pt.salesNet or 0) > 0 then
        GameTooltip:AddLine(" ")
        if (pt.boughtCount or 0) > 0 then
            GameTooltip:AddDoubleLine(Tr("Achats Sniper :", "Sniper buys:"), string.format("%d (%s)", pt.boughtCount, Data:FormatMoney(pt.spent)), 0.65, 0.69, 0.74, 1, 1, 1)
        end
        if (pt.deCount or 0) > 0 then
            GameTooltip:AddDoubleLine(Tr("Objets désenchantés :", "Items disenchanted:"), tostring(pt.deCount), 0.65, 0.69, 0.74, 1, 1, 1)
        end
        if (pt.salesNet or 0) > 0 then
            GameTooltip:AddDoubleLine(
                Tr("Ventes encaissées (Boîte) :", "Real sales (Mail):"),
                string.format("|cff60A5FA%s|r (%d u.)", Data:FormatMoney(pt.salesNet), pt.salesUnits or 0),
                0.65, 0.69, 0.74, 1, 1, 1
            )
        end
    end
    GameTooltip:Show()
end

function UI:UpdateDashboardControls()
    local period = self:GetDashboardPeriod()
    local mode = self:GetDashboardChartMode()

    for id, btn in pairs(self.dashPeriodButtons or {}) do
        if id == period then
            btn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            btn:SetStyle(COLORS.surface, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.muted)
        end
    end

    for id, btn in pairs(self.dashModeButtons or {}) do
        if id == mode then
            btn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            btn:SetStyle(COLORS.surface, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.muted)
        end
    end

    local matView = self:GetDashboardMatView()
    for id, btn in pairs(self.dashMatViewButtons or {}) do
        if id == matView then
            btn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            btn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.muted)
        end
    end
end

function UI:RenderMaterialPriceGraph(period)
    local matKey = self:GetDashboardMatKey()
    local mat = Data.MATERIALS_BY_KEY[matKey]
    local matView = self:GetDashboardMatView()
    local trend = Core:GetMaterialPriceTrend(matKey, period)

    if self.dashMatBar then
        self.dashMatBar:Show()
    end
    self.dashPlot:ClearAllPoints()
    self.dashPlot:SetPoint("TOPLEFT", 58, -54)
    self.dashPlot:SetPoint("BOTTOMRIGHT", -12, 26)

    if self.dashMatIcon and mat then
        local tex = select(5, Data.GetItemInfoInstant(mat.itemID))
        self.dashMatIcon:SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
    end
    if self.dashMatNameText then
        self.dashMatNameText:SetText(Data:GetMaterialDisplayName(matKey))
    end
    if self.dashMatAdviceText then
        self.dashMatAdviceText:SetText((trend.adviceColor or "|cff9CA3AF") .. (trend.adviceText or "") .. "|r")
    end

    local matName = Data:GetMaterialDisplayName(matKey)
    if matView == "HOURLY" then
        self.dashGraphTitle:SetText(TrF("Prix moyen par heure (00h–23h) — %s", "Avg. Price by Hour (00h–23h) — %s", matName))
        self.dashLegendText:SetText(Tr("|cffA3E635■ Pic|r  |cff60A5FA■ Maint.|r  |cffF59E0B■ Bas|r", "|cffA3E635■ Peak|r  |cff60A5FA■ Now|r  |cffF59E0B■ Low|r"))
    else
        local curStr = trend.currentPrice and ("|cffF3F4F6" .. Data:FormatMoney(trend.currentPrice) .. "|r") or "—"
        local avgStr = trend.avgPrice and ("|cffF3F4F6" .. Data:FormatMoney(trend.avgPrice) .. "|r") or "—"
        self.dashGraphTitle:SetText(TrF("Historique de prix — %s", "Price History — %s", matName))
        self.dashLegendText:SetText(TrF("Actuel : %s  |  Moy. : %s", "Now: %s  |  Avg: %s", curStr, avgStr))
    end

    -- Clear all columns first
    for i = 1, MAX_CHART_COLS do
        local col = self.dashChartCols[i]
        col.pt = nil
        col.hit:Hide()
        col.hoverBand:Hide()
        col.barA:Hide()
        col.barB:Hide()
        col.dotA:Hide()
        col.dotB:Hide()
        col.xLbl:Hide()
        if col.lineA then col.lineA:Hide() end
        if col.lineB then col.lineB:Hide() end
    end
    self.dashZeroLine:Hide()

    local plotW = self.dashPlot:GetWidth()
    local plotH = self.dashPlot:GetHeight()
    if not plotW or plotW < 50 then plotW = 550 end
    if not plotH or plotH < 50 then plotH = 204 end

    local padTop = 10
    local padBottom = 10
    local usableH = math.max(40, plotH - padTop - padBottom)

    local series = {}
    local minVal, maxVal = nil, nil
    if matView == "HOURLY" then
        series = trend.hourSeries or {}
        for _, pt in ipairs(series) do
            if pt.hasData and pt.price > 0 then
                if not minVal or pt.price < minVal then minVal = pt.price end
                if not maxVal or pt.price > maxVal then maxVal = pt.price end
            end
        end
    else
        -- Downsample price points cleanly if > MAX_CHART_COLS
        local raw = trend.series or {}
        if #raw <= MAX_CHART_COLS then
            series = raw
        else
            local bucket = #raw / MAX_CHART_COLS
            for i = 1, MAX_CHART_COLS do
                local sIdx = math.floor((i - 1) * bucket) + 1
                local eIdx = math.min(#raw, math.floor(i * bucket))
                if eIdx < sIdx then eIdx = sIdx end
                local sum, lo, hi, cnt = 0, nil, nil, 0
                for j = sIdx, eIdx do
                    local p = raw[j]
                    sum = sum + (p.price or 0)
                    cnt = cnt + (p.samples or 1)
                    if not lo or (p.lo or p.price) < lo then lo = p.lo or p.price end
                    if not hi or (p.hi or p.price) > hi then hi = p.hi or p.price end
                end
                local avgP = math.floor((sum / (eIdx - sIdx + 1)) + 0.5)
                series[#series + 1] = {
                    kind = "PRICE_POINT",
                    label = raw[eIdx].label,
                    fullLabel = raw[sIdx].fullLabel .. " -> " .. raw[eIdx].fullLabel,
                    price = avgP,
                    lo = lo,
                    hi = hi,
                    samples = cnt,
                }
            end
        end
        for _, pt in ipairs(series) do
            if pt.price and pt.price > 0 then
                if not minVal or pt.price < minVal then minVal = pt.price end
                if not maxVal or pt.price > maxVal then maxVal = pt.price end
            end
        end
    end

    -- Compute zoomed Y-axis so price variations (e.g. 3g 40s..3g 95s) are clearly visible!
    local yMin, yMax = 0, 10000
    if minVal and maxVal and maxVal > 0 then
        if matView == "HOURLY" then
            yMin = math.max(0, math.floor(minVal * 0.80))
            yMax = math.ceil(maxVal * 1.12)
        else
            local span = math.max(maxVal - minVal, math.floor(maxVal * 0.12))
            yMin = math.max(0, math.floor(minVal - (span * 0.35)))
            yMax = math.ceil(maxVal + (span * 0.35))
        end
        if yMax <= yMin then
            yMax = yMin + 100
        end
    end
    local range = math.max(1, yMax - yMin)

    local function ValueToY(val)
        local ratio = (val - yMin) / range
        if ratio < 0 then ratio = 0 elseif ratio > 1 then ratio = 1 end
        return padBottom + (ratio * usableH)
    end

    for i = 1, GRID_LINE_COUNT do
        local g = self.dashGridLines[i]
        local frac = (i - 1) / (GRID_LINE_COUNT - 1)
        local val = yMin + (frac * range)
        local y = padBottom + (frac * usableH)
        g.line:ClearAllPoints()
        g.line:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", 1, y)
        g.line:SetPoint("BOTTOMRIGHT", self.dashPlot, "BOTTOMRIGHT", -1, y)
        g.line:Show()
        g.label:ClearAllPoints()
        g.label:SetPoint("RIGHT", self.dashPlot, "BOTTOMLEFT", -6, y)
        g.label:SetText(FormatAxisMoney(val))
        g.label:Show()
    end

    if not minVal or #series == 0 then
        self.dashEmptyText:SetText(Tr(
            "Aucun historique pour ce composant.\nChaque scan « MAJ Compos », ouverture HV (Auto MAJ) ou scan Anti-Bait enregistre automatiquement un point horaire (filtré anti-appât) !",
            "No price history recorded for this material yet.\nEvery 'Scan Mats', AH open (Auto Scan), or Anti-Bait pass automatically logs a bait-filtered hourly price point!"
        ))
        self.dashEmptyText:Show()
        return
    end
    self.dashEmptyText:Hide()

    -- Show average reference dashed/subtle horizontal line
    if trend.avgPrice and trend.avgPrice >= yMin and trend.avgPrice <= yMax then
        local yAvg = ValueToY(trend.avgPrice)
        self.dashZeroLine:ClearAllPoints()
        self.dashZeroLine:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", 1, yAvg)
        self.dashZeroLine:SetPoint("BOTTOMRIGHT", self.dashPlot, "BOTTOMRIGHT", -1, yAvg)
        self.dashZeroLine:Show()
    end

    local n = #series
    local padX = 12
    local usableW = math.max(40, plotW - (padX * 2))
    local colW = usableW / n
    local lastCenterX = padX + ((n - 1) * colW) + (colW * 0.5)
    local minLabelGap = (matView == "HOURLY") and 40 or 46
    local lastLabelX = nil
    local prevX, prevY = nil, nil

    for i = 1, n do
        local pt = series[i]
        local col = self.dashChartCols[i]
        col.pt = pt

        local leftX = padX + ((i - 1) * colW)
        local centerX = leftX + (colW * 0.5)

        col.hit:ClearAllPoints()
        col.hit:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", leftX, 1)
        col.hit:SetSize(math.max(6, colW), plotH - 2)
        col.hit:Show()

        local showLabel = false
        if matView == "HOURLY" then
            showLabel = (pt.hour % 3 == 0) or (pt.hour == 23)
        else
            if i == 1 then
                showLabel = true
            elseif i == n then
                showLabel = (not lastLabelX) or ((centerX - lastLabelX) >= 38)
            elseif lastLabelX and (centerX - lastLabelX) >= minLabelGap and (lastCenterX - centerX) >= minLabelGap then
                showLabel = true
            end
        end
        if showLabel then
            col.xLbl:ClearAllPoints()
            col.xLbl:SetPoint("TOP", self.dashPlot, "BOTTOMLEFT", centerX, -5)
            col.xLbl:SetText(pt.label or "")
            col.xLbl:Show()
            lastLabelX = centerX
        end

        if matView == "HOURLY" then
            if pt.hasData and pt.price > 0 then
                local y = ValueToY(pt.price)
                local barW = math.max(5, math.min(colW * 0.72, 18))
                local h = math.max(3, y - padBottom)
                col.barA:ClearAllPoints()
                col.barA:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", centerX - (barW * 0.5), padBottom)
                col.barA:SetSize(barW, h)
                if pt.isBest then
                    col.barA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.95)
                elseif pt.isCurrentHour then
                    col.barA:SetColorTexture(COLOR_BLUE[1], COLOR_BLUE[2], COLOR_BLUE[3], 0.90)
                elseif pt.isWorst then
                    col.barA:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 0.85)
                else
                    col.barA:SetColorTexture(0.55, 0.62, 0.70, 0.60)
                end
                col.barA:Show()
            end
        else
            local val = pt.price or 0
            local y = ValueToY(val)
            local areaW = math.max(3, math.min(colW - 2, 24))
            local h = math.max(2, y - padBottom)
            col.barA:ClearAllPoints()
            col.barA:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", centerX - (areaW * 0.5), padBottom)
            col.barA:SetSize(areaW, h)
            col.barA:SetColorTexture(COLOR_BLUE[1], COLOR_BLUE[2], COLOR_BLUE[3], 0.14)
            col.barA:Show()

            if prevX and col.lineA then
                col.lineA:ClearAllPoints()
                col.lineA:SetStartPoint("BOTTOMLEFT", self.dashPlot, prevX, prevY)
                col.lineA:SetEndPoint("BOTTOMLEFT", self.dashPlot, centerX, y)
                col.lineA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
                col.lineA:Show()
            end

            col.dotA:ClearAllPoints()
            col.dotA:SetPoint("CENTER", self.dashPlot, "BOTTOMLEFT", centerX, y)
            col.dotA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
            col.dotA:Show()

            prevX, prevY = centerX, y
        end
    end
end

function UI:RenderDashboardGraph(summary)
    if not self.dashPlot then
        return
    end

    local period = summary.period
    local mode = self:GetDashboardChartMode()

    if mode == "MAT_PRICES" then
        self:RenderMaterialPriceGraph(period)
        return
    end

    if self.dashMatBar then
        self.dashMatBar:Hide()
    end
    self.dashPlot:ClearAllPoints()
    self.dashPlot:SetPoint("TOPLEFT", 58, -30)
    self.dashPlot:SetPoint("BOTTOMRIGHT", -12, 26)

    local periodLabels = {
        SESSION = Tr("Session en cours", "Current Session"),
        ["7D"]  = Tr("7 derniers jours", "Last 7 Days"),
        ["14D"] = Tr("14 derniers jours", "Last 14 Days"),
        ["30D"] = Tr("30 derniers jours", "Last 30 Days"),
        ALL     = Tr("Historique complet", "All-Time History"),
    }
    local pLabel = periodLabels[period] or period

    if mode == "CUMUL" then
        self.dashGraphTitle:SetText(TrF("Évolution cumulée des gains — %s", "Cumulative Gold Profit — %s", pLabel))
        self.dashLegendText:SetText(Tr("|cffA3E635■ Profit cumulé|r", "|cffA3E635■ Cumulative profit|r"))
    elseif mode == "EV_VS_REAL" then
        self.dashGraphTitle:SetText(TrF("EV Théorique vs Loot Réel (-5%% HV) — %s", "Theoretical EV vs Real Loot (-5%% AH) — %s", pLabel))
        self.dashLegendText:SetText(Tr("|cffF59E0B■ EV théorique|r   |cffA3E635■ Loot réel|r", "|cffF59E0B■ Theoretical EV|r   |cffA3E635■ Real loot|r"))
    else
        self.dashGraphTitle:SetText(TrF("Gains nets par période — %s", "Net Profit per Period — %s", pLabel))
        self.dashLegendText:SetText(Tr("|cffA3E635■ Positif|r   |cffEF4444■ Négatif|r", "|cffA3E635■ Positive|r   |cffEF4444■ Negative|r"))
    end

    -- Clear all columns first
    for i = 1, MAX_CHART_COLS do
        local col = self.dashChartCols[i]
        col.pt = nil
        col.hit:Hide()
        col.hoverBand:Hide()
        col.barA:Hide()
        col.barB:Hide()
        col.dotA:Hide()
        col.dotB:Hide()
        col.xLbl:Hide()
        if col.lineA then col.lineA:Hide() end
        if col.lineB then col.lineB:Hide() end
    end
    self.dashZeroLine:Hide()

    local rawSeries = summary.series or {}
    local series = DownsampleSeries(rawSeries, MAX_CHART_COLS)
    local hasAnyNonZero = false
    for _, pt in ipairs(series) do
        if (pt.profit or 0) ~= 0 or (pt.cumProfit or 0) ~= 0 or (pt.ev or 0) ~= 0 or (pt.real or 0) ~= 0 then
            hasAnyNonZero = true
            break
        end
    end

    local plotW = self.dashPlot:GetWidth()
    local plotH = self.dashPlot:GetHeight()
    if not plotW or plotW < 50 then plotW = 550 end
    if not plotH or plotH < 50 then plotH = 228 end

    local padTop = 10
    local padBottom = 10
    local usableH = math.max(40, plotH - padTop - padBottom)

    -- Compute Y-axis min/max
    local minVal, maxVal = 0, 0
    if hasAnyNonZero then
        for _, pt in ipairs(series) do
            if mode == "CUMUL" then
                local v = pt.cumProfit or 0
                if v < minVal then minVal = v end
                if v > maxVal then maxVal = v end
            elseif mode == "EV_VS_REAL" then
                local v1 = pt.ev or 0
                local v2 = pt.real or 0
                if v1 > maxVal then maxVal = v1 end
                if v2 > maxVal then maxVal = v2 end
            else
                local v = pt.profit or 0
                if v < minVal then minVal = v end
                if v > maxVal then maxVal = v end
            end
        end
    end

    local niceMin, niceMax = ComputeAxisRange(minVal, maxVal)
    local range = niceMax - niceMin
    if range <= 0 then range = 1 end

    local function ValueToY(val)
        local ratio = (val - niceMin) / range
        if ratio < 0 then ratio = 0 elseif ratio > 1 then ratio = 1 end
        return padBottom + (ratio * usableH)
    end

    -- Layout horizontal gridlines & Y-axis labels
    for i = 1, GRID_LINE_COUNT do
        local g = self.dashGridLines[i]
        local frac = (i - 1) / (GRID_LINE_COUNT - 1)
        local val = niceMin + (frac * range)
        local y = padBottom + (frac * usableH)

        g.line:ClearAllPoints()
        g.line:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", 1, y)
        g.line:SetPoint("BOTTOMRIGHT", self.dashPlot, "BOTTOMRIGHT", -1, y)
        g.line:Show()

        g.label:ClearAllPoints()
        g.label:SetPoint("RIGHT", self.dashPlot, "BOTTOMLEFT", -6, y)
        g.label:SetText(FormatAxisMoney(val))
        g.label:Show()
    end

    if not hasAnyNonZero or #series == 0 then
        self.dashEmptyText:SetText(Tr(
            "Aucune donnée sur cette période.\nAchète des pièces dans « Sniper HV » ou désenchante dans « Désenchantement » pour voir ta courbe de gains !",
            "No data for this period yet.\nSnipe armor in 'AH Sniper' or disenchant in 'Disenchant' to see your gold profit graph!"
        ))
        self.dashEmptyText:Show()
        return
    end
    self.dashEmptyText:Hide()

    local yZero = ValueToY(0)
    if niceMin < 0 then
        self.dashZeroLine:ClearAllPoints()
        self.dashZeroLine:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", 1, yZero)
        self.dashZeroLine:SetPoint("BOTTOMRIGHT", self.dashPlot, "BOTTOMRIGHT", -1, yZero)
        self.dashZeroLine:Show()
    end

    local n = #series
    local padX = 12
    local usableW = math.max(40, plotW - (padX * 2))
    local colW = usableW / n
    local lastCenterX = padX + ((n - 1) * colW) + (colW * 0.5)
    local minLabelGap = 46
    local lastLabelX = nil

    local prevX, prevY = nil, nil

    for i = 1, n do
        local pt = series[i]
        local col = self.dashChartCols[i]
        col.pt = pt

        local leftX = padX + ((i - 1) * colW)
        local centerX = leftX + (colW * 0.5)

        -- Full-column hover zone
        col.hit:ClearAllPoints()
        col.hit:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", leftX, 1)
        col.hit:SetSize(math.max(6, colW), plotH - 2)
        col.hit:Show()

        -- X-Axis tick label (pixel-clearance spaced so adjacent dates never overlap)
        local showLabel = false
        if i == 1 then
            showLabel = true
        elseif i == n then
            showLabel = (not lastLabelX) or ((centerX - lastLabelX) >= 38)
        elseif lastLabelX and (centerX - lastLabelX) >= minLabelGap and (lastCenterX - centerX) >= minLabelGap then
            showLabel = true
        end
        if showLabel then
            col.xLbl:ClearAllPoints()
            col.xLbl:SetPoint("TOP", self.dashPlot, "BOTTOMLEFT", centerX, -5)
            col.xLbl:SetText(pt.label or "")
            col.xLbl:Show()
            lastLabelX = centerX
        end

        if mode == "CUMUL" then
            local val = pt.cumProfit or 0
            local y = ValueToY(val)

            -- Translucent area fill column between yZero and y
            local areaW = math.max(3, math.min(colW - 2, 26))
            local bottomY = math.min(yZero, y)
            local h = math.abs(y - yZero)
            if h >= 1 then
                col.barA:ClearAllPoints()
                col.barA:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", centerX - (areaW * 0.5), bottomY)
                col.barA:SetSize(areaW, h)
                if val >= 0 then
                    col.barA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.16)
                else
                    col.barA:SetColorTexture(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 0.16)
                end
                col.barA:Show()
            end

            -- Connecting line from previous point
            if prevX and col.lineA then
                col.lineA:ClearAllPoints()
                col.lineA:SetStartPoint("BOTTOMLEFT", self.dashPlot, prevX, prevY)
                col.lineA:SetEndPoint("BOTTOMLEFT", self.dashPlot, centerX, y)
                if val >= 0 then
                    col.lineA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
                else
                    col.lineA:SetColorTexture(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
                end
                col.lineA:Show()
            end

            -- Point dot
            col.dotA:ClearAllPoints()
            col.dotA:SetPoint("CENTER", self.dashPlot, "BOTTOMLEFT", centerX, y)
            if val >= 0 then
                col.dotA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
            else
                col.dotA:SetColorTexture(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
            end
            col.dotA:Show()

            prevX, prevY = centerX, y
        elseif mode == "EV_VS_REAL" then
            local evVal = pt.ev or 0
            local realVal = pt.real or 0
            local pairW = math.max(3, math.min((colW * 0.40), 16))
            local gap = 2

            if evVal > 0 then
                local yEV = ValueToY(evVal)
                local hEV = math.max(2, yEV - yZero)
                col.barB:ClearAllPoints()
                col.barB:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", centerX - pairW - (gap * 0.5), yZero)
                col.barB:SetSize(pairW, hEV)
                col.barB:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 0.82)
                col.barB:Show()
            end

            if realVal > 0 then
                local yReal = ValueToY(realVal)
                local hReal = math.max(2, yReal - yZero)
                col.barA:ClearAllPoints()
                col.barA:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", centerX + (gap * 0.5), yZero)
                col.barA:SetSize(pairW, hReal)
                col.barA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.90)
                col.barA:Show()
            end
        else
            -- DAILY bar mode
            local val = pt.profit or 0
            if val ~= 0 then
                local y = ValueToY(val)
                local barW = math.max(4, math.min(colW * 0.68, 28))
                local bottomY = math.min(yZero, y)
                local h = math.max(2, math.abs(y - yZero))
                col.barA:ClearAllPoints()
                col.barA:SetPoint("BOTTOMLEFT", self.dashPlot, "BOTTOMLEFT", centerX - (barW * 0.5), bottomY)
                col.barA:SetSize(barW, h)
                if val >= 0 then
                    col.barA:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.88)
                else
                    col.barA:SetColorTexture(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 0.85)
                end
                col.barA:Show()
            end
        end
    end
end

function UI:RefreshDashboard()
    if not self.isInitialized or not self.dashPlot then
        return
    end

    self:UpdateDashboardControls()
    if self.dashCharBadge and self.dashCharBadge.text then
        self.dashCharBadge.text:SetText("|cffA3E635•|r " .. Core:GetCharacterName())
    end

    local period = self:GetDashboardPeriod()
    local summary = Core:GetHistorySummary(period)

    -- 1. KPI Card 1: Method Profit
    local mp = summary.methodProfit or 0
    local mpColor = (mp >= 0) and "|cffA3E635" or "|cffEF4444"
    self.dashCardProfit.valueText:SetText(mpColor .. Data:FormatMoney(mp, true) .. "|r")
    if summary.roiPct then
        local roiColor = (summary.roiPct >= 0) and "|cffA3E635" or "|cffEF4444"
        self.dashCardProfit.subText:SetText(string.format("ROI %s%+.1f%%|r", roiColor, summary.roiPct))
    elseif summary.deCount > 0 and summary.spent == 0 then
        self.dashCardProfit.subText:SetText(Tr("Gain net vs PNJ", "Net gain vs vendor"))
    else
        self.dashCardProfit.subText:SetText(Tr("En attente de données", "Waiting for data"))
    end
    self.dashCardProfit.onHoverTooltip = function(card)
        GameTooltip:SetOwner(card, "ANCHOR_TOP")
        GameTooltip:AddLine(Tr("Détail du Profit Méthode", "Method Profit Breakdown"), COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
        GameTooltip:AddDoubleLine(Tr("Profit estimé Sniper (EV - Achat) :", "Sniper est. profit (EV - Buy):"), Data:FormatMoney(summary.estProfit, true), 0.78, 0.81, 0.85, 1, 1, 1)
        if summary.luckDelta then
            GameTooltip:AddDoubleLine(Tr("Ajustement RNG (Loot - EV) :", "RNG adjustment (Loot - EV):"), Data:FormatMoney(summary.luckDelta, true), 0.78, 0.81, 0.85, 1, 1, 1)
        end
        GameTooltip:AddDoubleLine(Tr("Profit Méthode total :", "Total Method Profit:"), "|cffA3E635" .. Data:FormatMoney(mp, true) .. "|r", 0.78, 0.81, 0.85, 1, 1, 1)
        if summary.timingDelta ~= nil and summary.timingPct ~= nil then
            local tc = (summary.timingDelta >= 0) and "|cffA3E635" or "|cffF59E0B"
            GameTooltip:AddDoubleLine(
                Tr("Timing vente réel (Boîte vs DE) :", "Real sale timing (Mail vs DE):"),
                string.format("%s%s (%+.1f%%)|r", tc, Data:FormatMoney(summary.timingDelta, true), summary.timingPct),
                0.78, 0.81, 0.85, 1, 1, 1
            )
            GameTooltip:AddDoubleLine(
                Tr("Profit ajusté timing :", "Timing-adjusted profit:"),
                Data:FormatMoney(mp + summary.timingDelta, true),
                0.78, 0.81, 0.85, 1, 1, 1
            )
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("Équivaut exactement à (Loot Net - Dépensé) une fois tous les achats désenchantés.", "Equals exactly (Net Loot - Spent) once all bought items are disenchanted."), 0.65, 0.69, 0.74, true)
        GameTooltip:Show()
    end

    -- 2. KPI Card 2: Spent -> Net Loot (+ Real Mailbox Sales)
    if summary.spent > 0 or summary.deLootNet > 0 or (summary.salesNet or 0) > 0 then
        self.dashCardFlow.valueText:SetText(string.format("%s |cff6B7280->|r %s", FormatAxisMoney(summary.spent), FormatAxisMoney(summary.deLootNet)))
        if (summary.salesNet or 0) > 0 then
            if summary.timingPct ~= nil then
                local tc = (summary.timingPct >= 0) and "|cffA3E635" or "|cffF59E0B"
                self.dashCardFlow.subText:SetText(TrF(
                    "Boîte : |cff60A5FA%s|r (%s%+.1f%%|r)",
                    "Sold: |cff60A5FA%s|r (%s%+.1f%%|r)",
                    FormatAxisMoney(summary.salesNet),
                    tc,
                    summary.timingPct
                ))
            else
                self.dashCardFlow.subText:SetText(TrF(
                    "Boîte : |cff60A5FA%s|r",
                    "Sold: |cff60A5FA%s|r",
                    FormatAxisMoney(summary.salesNet)
                ))
            end
        else
            local cf = summary.cashflowProfit or 0
            local cfColor = (cf >= 0) and "|cffA3E635" or "|cffF59E0B"
            self.dashCardFlow.subText:SetText(TrF("Flux : %s%s|r", "Flow: %s%s|r", cfColor, Data:FormatMoney(cf, true)))
        end
    else
        self.dashCardFlow.valueText:SetText("|cff6B7280—|r")
        self.dashCardFlow.subText:SetText(Tr("Aucun flux", "No flow yet"))
    end
    self.dashCardFlow.onHoverTooltip = function(card)
        GameTooltip:SetOwner(card, "ANCHOR_TOP")
        GameTooltip:AddLine(Tr("Flux Dépenses, DE & Ventes Réelles", "Spend, DE & Real Sales Cashflow"), COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
        GameTooltip:AddDoubleLine(Tr("Dépensé au Sniper :", "Spent sniping:"), Data:FormatMoney(summary.spent), 0.78, 0.81, 0.85, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("EV nette des achats :", "Bought net EV:"), Data:FormatMoney(summary.boughtEV), 0.78, 0.81, 0.85, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("Valeur loot DE (-5% HV) :", "DE loot value (-5% AH):"), Data:FormatMoney(summary.deLootNet), 0.78, 0.81, 0.85, 0.64, 0.90, 0.21)
        GameTooltip:AddDoubleLine(Tr("Flux DE (Loot - Dépensé) :", "DE cashflow (Loot - Spent):"), Data:FormatMoney(summary.cashflowProfit, true), 0.78, 0.81, 0.85, 1, 1, 1)
        GameTooltip:AddLine(" ")
        if (summary.salesNet or 0) > 0 then
            GameTooltip:AddDoubleLine(
                Tr("Ventes encaissées (Boîte) :", "Real sales collected (Mail):"),
                string.format("|cff60A5FA%s|r (%d u. · %d)", Data:FormatMoney(summary.salesNet), summary.salesUnits or 0, summary.salesCount or 0),
                0.78, 0.81, 0.85, 1, 1, 1
            )
            GameTooltip:AddDoubleLine(
                Tr("Flux encaissé (Boîte - Dépensé) :", "Real cashflow (Mail - Spent):"),
                Data:FormatMoney(summary.realCashflow or 0, true),
                0.78, 0.81, 0.85, 1, 1, 1
            )
            if summary.timingDelta ~= nil and summary.timingPct ~= nil then
                local tc = (summary.timingDelta >= 0) and "|cffA3E635" or "|cffF59E0B"
                GameTooltip:AddDoubleLine(
                    Tr("Timing vente (Boîte vs prix DE) :", "Sale timing (Mail vs DE price):"),
                    string.format("%s%s (%+.1f%%)|r", tc, Data:FormatMoney(summary.timingDelta, true), summary.timingPct),
                    0.78, 0.81, 0.85, 1, 1, 1
                )
            end
            GameTooltip:AddLine(Tr("Le flux encaissé varie selon le stock encore en sacs ou en vente à l'HV.", "Real cashflow fluctuates while materials remain in bags or listed on AH."), 0.60, 0.65, 0.72, true)
        else
            GameTooltip:AddLine(Tr("Ouvrez votre boîte aux lettres pour encaisser vos ventes HV : l'or réel et le bonus de timing s'afficheront ici automatiquement.", "Collect your AH sales from the mailbox to automatically track real gold collected and your sale timing bonus."), 0.60, 0.65, 0.72, true)
        end
        GameTooltip:Show()
    end

    -- 3. KPI Card 3: RNG Luck
    if summary.luckPct and summary.luckDelta then
        local lc = (summary.luckDelta >= 0) and "|cffA3E635" or "|cffF59E0B"
        self.dashCardRNG.valueText:SetText(string.format("%s%+.1f%%|r", lc, summary.luckPct))
        self.dashCardRNG.subText:SetText(string.format("%s%s|r %s", lc, Data:FormatMoney(summary.luckDelta, true), Tr("vs EV", "vs EV")))
    else
        self.dashCardRNG.valueText:SetText("|cff6B7280—|r")
        self.dashCardRNG.subText:SetText(Tr("Désenchante pour mesurer", "Disenchant to measure"))
    end
    self.dashCardRNG.onHoverTooltip = function(card)
        GameTooltip:SetOwner(card, "ANCHOR_TOP")
        GameTooltip:AddLine(Tr("Mesure de Chance RNG (Loi des grands nombres)", "RNG Luck Meter (Law of Large Numbers)"), COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
        GameTooltip:AddDoubleLine(Tr("EV théorique désenchantée :", "Disenchanted theoretical EV:"), Data:FormatMoney(summary.deExpectedEV), 0.78, 0.81, 0.85, 0.96, 0.62, 0.04)
        GameTooltip:AddDoubleLine(Tr("Loot réel net (-5% HV) :", "Real net loot (-5% AH):"), Data:FormatMoney(summary.deLootNet), 0.78, 0.81, 0.85, 0.64, 0.90, 0.21)
        if summary.luckDelta then
            GameTooltip:AddDoubleLine(Tr("Écart RNG :", "RNG variance:"), Data:FormatMoney(summary.luckDelta, true), 0.78, 0.81, 0.85, 1, 1, 1)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("Plus le volume d'objets désenchantés augmente, plus cet écart converge vers 0%.", "As your disenchant volume grows, this variance converges toward 0%."), 0.65, 0.69, 0.74, true)
        GameTooltip:Show()
    end

    -- 4. KPI Card 4: Volume & Average
    local volCount = math.max(summary.boughtCount or 0, summary.deCount or 0)
    self.dashCardVol.valueText:SetText(TrF("|cffF3F4F6%d|r DE  |cff6B7280/|r |cffF3F4F6%d|r ach.", "|cffF3F4F6%d|r DE  |cff6B7280/|r |cffF3F4F6%d|r buy", summary.deCount or 0, summary.boughtCount or 0))
    if volCount > 0 then
        local avgPerItem = math.floor((mp / volCount) + 0.5)
        local avgColor = (avgPerItem >= 0) and "|cffA3E635" or "|cffEF4444"
        self.dashCardVol.subText:SetText(TrF("Moy. %s%s|r / objet", "Avg. %s%s|r / item", avgColor, Data:FormatMoney(avgPerItem, true)))
    else
        self.dashCardVol.subText:SetText(Tr("0 jour actif", "0 active days"))
    end
    self.dashCardVol.onHoverTooltip = function(card)
        GameTooltip:SetOwner(card, "ANCHOR_TOP")
        GameTooltip:AddLine(Tr("Activité & Cumul Total", "Activity & Lifetime Totals"), COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
        GameTooltip:AddDoubleLine(Tr("Jours actifs (période) :", "Active days (period):"), tostring(summary.activeDays or 0), 0.78, 0.81, 0.85, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("Achats période :", "Period buys:"), tostring(summary.boughtCount or 0), 0.78, 0.81, 0.85, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("Désenchantés période :", "Period disenchants:"), tostring(summary.deCount or 0), 0.78, 0.81, 0.85, 1, 1, 1)
        local lt = Core.charDB and Core.charDB.stats
        if lt and (lt.count or 0) > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(TrF("Achats cumulés (%s) :", "Lifetime buys (%s):", Core:GetCharacterName()), tostring(lt.count), 0.65, 0.69, 0.74, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Profit Sniper cumulé :", "Lifetime Sniper profit:"), "|cffA3E635" .. Data:FormatMoney(lt.profit, true) .. "|r", 0.65, 0.69, 0.74, 1, 1, 1)
        end
        GameTooltip:Show()
    end

    -- 5. Graph
    self:RenderDashboardGraph(summary)

    -- 6. Left Bottom Card: Brackets
    local brackets = summary.brackets or {}
    self.dashBracketSub:SetText(TrF("%d palier%s", "%d bracket%s", #brackets, #brackets > 1 and "s" or ""))
    if #brackets == 0 then
        self.dashBracketEmpty:SetText(Tr("Aucun achat Sniper sur cette période.", "No Sniper purchases in this period."))
        self.dashBracketEmpty:Show()
    else
        self.dashBracketEmpty:Hide()
    end
    local maxBrProfit = 1
    for _, b in ipairs(brackets) do
        if (b.profit or 0) > maxBrProfit then
            maxBrProfit = b.profit
        end
    end
    for i = 1, MAX_BRACKET_ROWS do
        local row = self.dashBracketRows[i]
        local b = brackets[i]
        if b then
            row.data = b
            row.lbl:SetText("ilvl " .. (b.label or ""))
            row.qty:SetText(tostring(b.count))
            row.spent:SetText(Data:FormatMoney(b.spent))
            local pc = (b.profit >= 0) and "|cffA3E635" or "|cffEF4444"
            row.prof:SetText(pc .. Data:FormatMoney(b.profit, true) .. "|r")
            local pct = math.max(0.03, math.min(1, (b.profit or 0) / maxBrProfit))
            row.fill:SetWidth(math.max(2, math.floor((291) * pct)))
            row:Show()
        else
            row.data = nil
            row:Hide()
        end
    end

    -- 7. Right Bottom Card: Top Mats Looted
    local mats = summary.topMats or {}
    if summary.deLootNet > 0 then
        self.dashMatSub:SetText(Data:FormatMoney(summary.deLootNet) .. Tr(" nets", " net"))
    else
        self.dashMatSub:SetText("")
    end
    if #mats == 0 then
        self.dashMatEmpty:SetText(Tr("Aucun composant looté sur cette période.", "No materials looted in this period."))
        self.dashMatEmpty:Show()
    else
        self.dashMatEmpty:Hide()
    end
    local maxMatNet = 1
    for _, m in ipairs(mats) do
        if (m.netValue or 0) > maxMatNet then
            maxMatNet = m.netValue
        end
    end
    for i = 1, MAX_MAT_ROWS do
        local row = self.dashMatRows[i]
        local m = mats[i]
        if m then
            row.data = m
            row.icon:SetTexture(m.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.name:SetText(m.name or "")
            row.qty:SetText("x" .. tostring(m.qty))
            row.val:SetText("|cffA3E635" .. Data:FormatMoney(m.netValue) .. "|r")
            local pct = math.max(0.03, math.min(1, (m.netValue or 0) / maxMatNet))
            row.fill:SetWidth(math.max(2, math.floor((291) * pct)))
            row:Show()
        else
            row.data = nil
            row:Hide()
        end
    end
end
