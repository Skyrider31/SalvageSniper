local _, G = ...

local Data = G.Data
local Core = G.Core
local Tr = G.Tr
local TrF = G.TrF

local UI = {}
G.UI = UI

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local FLAT_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local COLORS = {
    bg         = { 0.086, 0.098, 0.118, 0.94 },
    surface    = { 0.125, 0.141, 0.169, 0.96 },
    surfaceAlt = { 0.149, 0.169, 0.204, 0.90 },
    border     = { 0.235, 0.263, 0.310, 1.00 },
    accent     = { 0.639, 0.902, 0.208, 1.00 }, -- #A3E635
    accentFill = { 0.155, 0.235, 0.090, 0.95 },
    amber      = { 0.961, 0.620, 0.043, 1.00 },
    amberFill  = { 0.250, 0.175, 0.055, 0.95 },
    text       = { 0.953, 0.961, 0.973, 1.00 },
    muted      = { 0.612, 0.639, 0.686, 1.00 },
    dim        = { 0.420, 0.447, 0.502, 1.00 },
    rowHover   = { 0.176, 0.200, 0.243, 0.95 },
}

local HUD_WIDTH = 256
local COLLAPSED_HEIGHT = 114
local DETAIL_ROW_H = 18
local MAX_DETAIL_ROWS = 6

local function ApplyBackdrop(frame, bg, border)
    if frame.SetBackdrop then
        frame:SetBackdrop(FLAT_BACKDROP)
        frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
        frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4] or 1)
    end
end

local function CreateBtn(parent, w, h, labelText)
    local btn = CreateFrame("Button", nil, parent, BACKDROP_TEMPLATE)
    btn:SetSize(w, h)
    ApplyBackdrop(btn, COLORS.surface, COLORS.border)

    local lbl = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("CENTER", 0, 0)
    lbl:SetText(labelText or "")
    lbl:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    btn.label = lbl

    btn._bg = COLORS.surface
    btn._hoverBg = COLORS.rowHover
    btn._border = COLORS.border
    btn._hoverBorder = COLORS.accent
    btn._textColor = COLORS.text

    function btn:SetStyle(bg, hoverBg, border, hoverBorder, textColor)
        self._bg = bg or COLORS.surface
        self._hoverBg = hoverBg or COLORS.rowHover
        self._border = border or COLORS.border
        self._hoverBorder = hoverBorder or COLORS.accent
        self._textColor = textColor or COLORS.text
        ApplyBackdrop(self, self._bg, self._border)
        self.label:SetTextColor(self._textColor[1], self._textColor[2], self._textColor[3], 1)
    end

    btn:SetScript("OnEnter", function(self)
        ApplyBackdrop(self, self._hoverBg, self._hoverBorder)
        if self.onHoverTooltip then
            self:onHoverTooltip()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        ApplyBackdrop(self, self._bg, self._border)
        if self.onHoverTooltip then
            GameTooltip:Hide()
        end
    end)
    return btn
end

function UI:Initialize()
    if self.frame then
        return
    end
    Core:EnsureDB()

    local f = CreateFrame("Frame", "SalvageSniperGatherHUD", UIParent, BACKDROP_TEMPLATE)
    f:SetSize(HUD_WIDTH, COLLAPSED_HEIGHT)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        Core.db.hudPoint = {
            point = point or "CENTER",
            relPoint = relPoint or "CENTER",
            x = math.floor((x or 0) + 0.5),
            y = math.floor((y or 0) + 0.5),
        }
    end)
    ApplyBackdrop(f, COLORS.bg, COLORS.border)

    local pos = Core.db.hudPoint
    if type(pos) == "table" and pos.point then
        f:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    else
        f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -24, -220)
    end

    -- ========================================================================
    -- 1. Header Bar (Title + H/M/D Profession Toggles + Close)
    -- ========================================================================
    local header = CreateFrame("Frame", nil, f)
    header:SetHeight(24)
    header:SetPoint("TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", 0, 0)

    local hBg = header:CreateTexture(nil, "BACKGROUND")
    hBg:SetAllPoints()
    hBg:SetColorTexture(COLORS.surface[1], COLORS.surface[2], COLORS.surface[3], 1)

    local hLine = header:CreateTexture(nil, "BORDER")
    hLine:SetHeight(1)
    hLine:SetPoint("BOTTOMLEFT", 0, 0)
    hLine:SetPoint("BOTTOMRIGHT", 0, 0)
    hLine:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)

    local title = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("LEFT", 8, 0)
    title:SetText("|cffF3F4F6SS|r |cffA3E635Gather|r")

    local closeBtn = CreateBtn(header, 18, 18, "x")
    closeBtn:SetPoint("RIGHT", -4, 0)
    closeBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.amber, COLORS.muted)
    closeBtn:SetScript("OnClick", function()
        UI:Hide()
    end)
    closeBtn.onHoverTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Masquer le HUD (/ssg pour rouvrir)", "Hide HUD (/ssg to reopen)"), 0.95, 0.96, 0.97)
        GameTooltip:Show()
    end

    -- 3 compact profession toggle pills right-to-left before close button
    self.profButtons = {}
    local rightAnchor = closeBtn
    for i = #Data.PROFESSIONS, 1, -1 do
        local prof = Data.PROFESSIONS[i]
        local pBtn = CreateBtn(header, 20, 18, Tr(prof.shortFR, prof.shortEN))
        pBtn:SetPoint("RIGHT", rightAnchor, "LEFT", -3, 0)
        pBtn:SetScript("OnClick", function()
            Core:ToggleProfession(prof.key)
        end)
        pBtn.onHoverTooltip = function(self)
            local active = Core:IsProfessionEnabled(prof.key)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(Tr(prof.nameFR, prof.nameEN), COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
            GameTooltip:AddLine(
                active and Tr("|cffA3E635Actif|r — inclus dans le suivi & le scan HV.", "|cffA3E635Active|r — tracked & included in AH scan.")
                    or Tr("|cff9CA3AFInactif|r — cliquez pour activer ce métier.", "|cff9CA3AFInactive|r — click to enable this profession."),
                0.85, 0.88, 0.92, true
            )
            GameTooltip:Show()
        end
        self.profButtons[prof.key] = pBtn
        rightAnchor = pBtn
    end

    -- ========================================================================
    -- 2. Main Session & Bags Readout (Hoverable for full item breakdown)
    -- ========================================================================
    local body = CreateFrame("Frame", nil, f)
    body:SetHeight(62)
    body:SetPoint("TOPLEFT", 8, -26)
    body:SetPoint("TOPRIGHT", -8, -26)
    body:EnableMouse(true)
    body:SetScript("OnEnter", function(self)
        UI:ShowSummaryTooltip(self)
    end)
    body:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    self.body = body

    local sessionGold = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    sessionGold:SetPoint("TOPLEFT", 0, -4)
    sessionGold:SetJustifyH("LEFT")
    self.sessionGoldText = sessionGold

    local gphText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    gphText:SetPoint("TOPRIGHT", 0, -6)
    gphText:SetJustifyH("RIGHT")
    self.gphText = gphText

    local dot = body:CreateTexture(nil, "OVERLAY")
    dot:SetSize(6, 6)
    dot:SetPoint("TOPLEFT", 1, -28)
    dot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self.statusDot = dot

    local timerText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    timerText:SetPoint("LEFT", dot, "RIGHT", 5, 0)
    timerText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.timerText = timerText

    local countText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    countText:SetPoint("TOPRIGHT", 0, -24)
    countText:SetJustifyH("RIGHT")
    countText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.countText = countText

    local sep = body:CreateTexture(nil, "BORDER")
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT", 0, -41)
    sep:SetPoint("TOPRIGHT", 0, -41)
    sep:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 0.7)

    local bagsText = body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bagsText:SetPoint("TOPLEFT", 0, -46)
    bagsText:SetPoint("TOPRIGHT", 0, -46)
    bagsText:SetJustifyH("LEFT")
    self.bagsText = bagsText

    -- ========================================================================
    -- 3. Expandable Top-Items Detail Drawer
    -- ========================================================================
    local drawer = CreateFrame("Frame", nil, f)
    drawer:SetPoint("TOPLEFT", 8, -90)
    drawer:SetPoint("TOPRIGHT", -8, -90)
    drawer:SetHeight(1)
    drawer:Hide()
    self.drawer = drawer

    self.detailRows = {}
    for i = 1, MAX_DETAIL_ROWS do
        local row = CreateFrame("Frame", nil, drawer)
        row:SetHeight(DETAIL_ROW_H)
        row:SetPoint("TOPLEFT", 0, -((i - 1) * DETAIL_ROW_H))
        row:SetPoint("TOPRIGHT", 0, -((i - 1) * DETAIL_ROW_H))
        row:Hide()

        local rBg = row:CreateTexture(nil, "BACKGROUND")
        rBg:SetAllPoints()
        rBg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], (i % 2 == 0) and 0.45 or 0.15)

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(14, 14)
        icon:SetPoint("LEFT", 2, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.icon = icon

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", icon, "RIGHT", 4, 0)
        nameTxt:SetPoint("RIGHT", -80, 0)
        nameTxt:SetJustifyH("LEFT")
        nameTxt:SetWordWrap(false)
        row.nameText = nameTxt

        local valTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        valTxt:SetPoint("RIGHT", -3, 0)
        valTxt:SetWidth(76)
        valTxt:SetJustifyH("RIGHT")
        row.valText = valTxt

        self.detailRows[i] = row
    end

    -- ========================================================================
    -- 4. Bottom Action Bar (Start/Pause, Reset, Scan HV, Expand)
    -- ========================================================================
    local footer = CreateFrame("Frame", nil, f)
    footer:SetHeight(22)
    footer:SetPoint("BOTTOMLEFT", 6, 4)
    footer:SetPoint("BOTTOMRIGHT", -6, 4)

    local pauseBtn = CreateBtn(footer, 62, 20, Tr("Pause", "Pause"))
    pauseBtn:SetPoint("LEFT", 0, 0)
    pauseBtn:SetScript("OnClick", function()
        Core:TogglePause()
    end)
    self.pauseBtn = pauseBtn

    local resetBtn = CreateBtn(footer, 52, 20, Tr("Reset", "Reset"))
    resetBtn:SetPoint("LEFT", pauseBtn, "RIGHT", 4, 0)
    resetBtn:SetScript("OnClick", function()
        Core:ResetSession(false)
    end)
    self.resetBtn = resetBtn

    local scanBtn = CreateBtn(footer, 76, 20, Tr("Scan HV", "Scan AH"))
    scanBtn:SetPoint("LEFT", resetBtn, "RIGHT", 4, 0)
    scanBtn:SetScript("OnClick", function()
        Core:TriggerScan()
    end)
    scanBtn.onHoverTooltip = function(self)
        local ahOpen = Core:IsAHOpen()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Actualiser les prix HV", "Refresh AH Prices"), COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])
        if ahOpen then
            GameTooltip:AddLine(Tr("Scanne toutes les catégories activées (H/M/D/B) en ~1-2s et partage les prix sur tout le compte.", "Scans all enabled categories (H/M/S/B) in ~1-2s and shares prices account-wide."), 0.85, 0.88, 0.92, true)
        else
            GameTooltip:AddLine(Tr("Ouvrez l'Hôtel des Ventes sur n'importe quel perso pour actualiser les prix.", "Open the Auction House on any character to refresh prices."), 0.85, 0.88, 0.92, true)
        end
        GameTooltip:Show()
    end
    self.scanBtn = scanBtn

    local expandBtn = CreateBtn(footer, 24, 20, "v")
    expandBtn:SetPoint("RIGHT", 0, 0)
    expandBtn:SetScript("OnClick", function()
        Core.db.hudExpanded = not Core.db.hudExpanded
        UI:Refresh()
    end)
    expandBtn.onHoverTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Afficher / masquer la liste détaillée", "Expand / collapse item list"), 0.95, 0.96, 0.97)
        GameTooltip:Show()
    end
    self.expandBtn = expandBtn

    -- 1-second smooth ticker for active timer & g/h
    local elapsedAcc = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsedAcc = elapsedAcc + dt
        if elapsedAcc >= 1.0 then
            elapsedAcc = 0
            if Core.charDB and Core.charDB.session and Core.charDB.session.isRunning and not Core.charDB.session.isPaused then
                UI:Refresh()
            end
        end
    end)

    self.frame = f
    if Core.db.hudVisible == false then
        f:Hide()
    else
        f:Show()
    end
    self:Refresh()
end

function UI:Show()
    Core:EnsureDB()
    Core.db.hudVisible = true
    if not self.frame then
        self:Initialize()
    end
    self.frame:Show()
    self:Refresh()
end

function UI:Hide()
    Core:EnsureDB()
    Core.db.hudVisible = false
    if self.frame then
        self.frame:Hide()
    end
end

function UI:Toggle()
    if self.frame and self.frame:IsShown() then
        self:Hide()
    else
        self:Show()
    end
end

function UI:ShowSummaryTooltip(owner)
    local sum = Core:GetSummary()
    local api = _G.SalvageSniperAPI
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    GameTooltip:AddLine(Tr("SalvageSniper Gather — Estimation HV (-5%)", "SalvageSniper Gather — AH Estimate (-5%)"), COLORS.accent[1], COLORS.accent[2], COLORS.accent[3])

    -- Session section
    GameTooltip:AddDoubleLine(
        Tr("Session récoltée :", "Session gathered:"),
        string.format("|cffA3E635%s|r (%d u.)", Core:FormatMoney(sum.session.totalNet), sum.session.totalUnits),
        0.78, 0.81, 0.85, 1, 1, 1
    )
    if sum.gph > 0 then
        GameTooltip:AddDoubleLine(Tr("Rythme estimé :", "Estimated pace:"), "|cffA3E635" .. Core:FormatMoney(sum.gph) .. "/h|r", 0.78, 0.81, 0.85, 1, 1, 1)
    end
    if #sum.session.rows > 0 then
        local limit = math.min(8, #sum.session.rows)
        for i = 1, limit do
            local r = sum.session.rows[i]
            local valStr = r.hasPrice and ("|cffA3E635" .. Core:FormatMoney(r.netValue) .. "|r") or Tr("|cff6B7280(sans prix)|r", "|cff6B7280(no price)|r")
            GameTooltip:AddDoubleLine(string.format("  %dx %s", r.qty, r.name), valStr, 0.88, 0.90, 0.94, 1, 1, 1)
        end
    end

    -- Bags section
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(
        Tr("Total actuel en sacs :", "Current total in bags:"),
        string.format("|cff60A5FA%s|r (%d u.)", Core:FormatMoney(sum.bags.totalNet), sum.bags.totalUnits),
        0.78, 0.81, 0.85, 1, 1, 1
    )
    if #sum.bags.rows > 0 then
        local limit = math.min(10, #sum.bags.rows)
        for i = 1, limit do
            local r = sum.bags.rows[i]
            local unitStr = r.hasPrice and (" |cff6B7280(" .. Core:FormatMoney(r.unitPrice) .. "/u.)|r") or ""
            local valStr = r.hasPrice and (Core:FormatMoney(r.netValue) .. unitStr) or Tr("|cffF59E0BAbsent scan HV|r", "|cffF59E0BNot scanned yet|r")
            GameTooltip:AddDoubleLine(string.format("  %dx %s", r.qty, r.name), valStr, 0.82, 0.85, 0.90, 0.95, 0.96, 0.97)
        end
    end

    if sum.bags.missingItems > 0 or sum.session.missingItems > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("|cffF59E0BCertains objets n'ont pas encore de prix HV — lancez un Scan HV (ou MAJ Compos).|r", "|cffF59E0BSome items have no AH price yet — run Scan AH (or Scan Mats).|r"), 1, 1, 1, true)
    end

    if api and api.FormatTimestamp then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("Dernier scan HV : ", "Last AH scan: ") .. api:FormatTimestamp(sum.lastScan), 0.55, 0.58, 0.64)
    end
    GameTooltip:Show()
end

function UI:Refresh()
    if not self.frame then
        return
    end

    -- Update profession toggle pills
    for _, prof in ipairs(Data.PROFESSIONS) do
        local btn = self.profButtons[prof.key]
        if btn then
            btn.label:SetText(Tr(prof.shortFR, prof.shortEN))
            if Core:IsProfessionEnabled(prof.key) then
                btn:SetStyle(COLORS.accentFill, COLORS.accentFill, COLORS.accent, COLORS.accent, COLORS.accent)
            else
                btn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.dim)
            end
        end
    end

    local sum = Core:GetSummary()

    -- Session gold + g/h
    if sum.session.totalNet > 0 then
        self.sessionGoldText:SetText("|cffA3E635" .. Core:FormatMoney(sum.session.totalNet, true) .. "|r")
    else
        self.sessionGoldText:SetText("|cff9CA3AF" .. Core:FormatMoney(0) .. "|r")
    end

    if sum.gph > 0 then
        self.gphText:SetText("|cffA3E635" .. Core:FormatMoney(sum.gph) .. "/h|r")
    elseif sum.isRunning then
        self.gphText:SetText("|cff6B7280--/h|r")
    else
        self.gphText:SetText(Tr("|cff6B7280Prêt|r", "|cff6B7280Ready|r"))
    end

    -- Status dot + timer + item count
    if sum.isRunning and not sum.isPaused then
        self.statusDot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    elseif sum.isPaused then
        self.statusDot:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
    else
        self.statusDot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    end
    self.timerText:SetText(Core:FormatDuration(sum.elapsedSec))
    self.countText:SetText(TrF("%d récolté%s", "%d gathered", sum.session.totalUnits, sum.session.totalUnits > 1 and "s" or ""))

    -- Bags valuation strip
    local warnTag = (sum.bags.missingItems > 0) and " |cffF59E0B(!)|r" or ""
    if sum.bags.totalUnits > 0 then
        self.bagsText:SetText(TrF(
            "Sacs (%d) : |cff60A5FA%s|r nets%s",
            "Bags (%d): |cff60A5FA%s|r net%s",
            sum.bags.totalUnits,
            Core:FormatMoney(sum.bags.totalNet),
            warnTag
        ))
    else
        self.bagsText:SetText(Tr("|cff6B7280Sacs : aucun compo suivi|r", "|cff6B7280Bags: no tracked mats|r"))
    end

    -- Buttons state
    if not sum.isRunning then
        self.pauseBtn.label:SetText(Tr("Démarrer", "Start"))
        self.pauseBtn:SetStyle(COLORS.surface, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    elseif sum.isPaused then
        self.pauseBtn.label:SetText(Tr("Reprendre", "Resume"))
        self.pauseBtn:SetStyle(COLORS.amberFill, COLORS.accentFill, COLORS.amber, COLORS.accent, COLORS.amber)
    else
        self.pauseBtn.label:SetText(Tr("Pause", "Pause"))
        self.pauseBtn:SetStyle(COLORS.surface, COLORS.rowHover, COLORS.border, COLORS.amber, COLORS.text)
    end

    local ahOpen = Core:IsAHOpen()
    self.scanBtn.label:SetText(Tr("Scan HV", "Scan AH"))
    if ahOpen then
        self.scanBtn:SetStyle(COLORS.accentFill, COLORS.accentFill, COLORS.accent, COLORS.accent, COLORS.accent)
    else
        self.scanBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.border, COLORS.dim)
    end

    -- Expandable detail rows (shows Session items when > 0, otherwise current Bags items)
    local expanded = Core.db and Core.db.hudExpanded
    self.expandBtn.label:SetText(expanded and "^" or "v")
    if expanded then
        local srcRows = (#sum.session.rows > 0) and sum.session.rows or sum.bags.rows
        local shown = math.min(MAX_DETAIL_ROWS, #srcRows)
        if shown > 0 then
            self.drawer:SetHeight(shown * DETAIL_ROW_H + 4)
            self.drawer:Show()
            for i = 1, MAX_DETAIL_ROWS do
                local row = self.detailRows[i]
                local r = srcRows[i]
                if i <= shown and r then
                    row.icon:SetTexture(r.icon)
                    row.nameText:SetText(string.format("|cff9CA3AF%dx|r %s", r.qty, r.name))
                    if r.hasPrice then
                        row.valText:SetText("|cffA3E635" .. Core:FormatMoney(r.netValue) .. "|r")
                    else
                        row.valText:SetText("|cffF59E0B?|r")
                    end
                    row:Show()
                else
                    row:Hide()
                end
            end
            self.frame:SetHeight(COLLAPSED_HEIGHT + (shown * DETAIL_ROW_H) + 6)
        else
            self.drawer:Hide()
            self.frame:SetHeight(COLLAPSED_HEIGHT)
        end
    else
        self.drawer:Hide()
        self.frame:SetHeight(COLLAPSED_HEIGHT)
    end
end
