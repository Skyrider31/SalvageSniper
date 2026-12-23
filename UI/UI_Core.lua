local addonName, NS = ...

local Tr = NS.Tr
local TrF = NS.TrF
local Data = NS.Data
local Core = NS.Core
local Scanner = NS.Scanner
local Disenchant = NS.Disenchant
local Selling = NS.Selling

local UI = {}
NS.UI = UI
UI.i18nBindings = {}

function UI:BindText(obj, fr, en)
    if not obj then
        return obj
    end
    self.i18nBindings[#self.i18nBindings + 1] = { obj = obj, fr = fr, en = en }
    local txt = Tr(fr, en)
    if obj.label and obj.label.SetText then
        obj.label:SetText(txt)
    elseif obj.SetText then
        obj:SetText(txt)
    end
    return obj
end

function UI:ApplyLanguage()
    if not self.isInitialized then
        return
    end
    for _, b in ipairs(self.i18nBindings) do
        local txt = Tr(b.fr, b.en)
        if b.obj.label and b.obj.label.SetText then
            b.obj.label:SetText(txt)
        elseif b.obj.SetText then
            b.obj:SetText(txt)
        end
    end
    if self.langBtn then
        self.langBtn.label:SetText(Core:GetLanguage())
    end
    if Scanner and Scanner.mode == "IDLE" then
        Scanner:SetStatus(Core:IsAHOpen() and Tr("Prêt — Connecté à l'Hôtel des Ventes", "Ready — Connected to Auction House") or Tr("Prêt — Ouvrez l'Hôtel des Ventes", "Ready — Open the Auction House"))
    end
    if Selling then
        Selling:ScanBags()
        if Core:IsAHOpen() then
            Selling:ParseOwnedAuctions()
        end
    end
    self:UpdateTabVisuals()
    self:UpdateTabLabels()
    self:UpdateControls()
    self:UpdateWheelFooter()
    self:UpdateStatsBadge()
    self:UpdateSalvagerTimer()
    self:UpdateBuySalvagerButton()
    self:UpdateTimestamp()
    self:RefreshConfigPanel()
    self:RefreshEssenceHintBox()
    if self.UpdateFeedSortHeaders then
        self:UpdateFeedSortHeaders()
    end
    self:RefreshFeed()
    self:UpdateDEControls()
    self:UpdateDEStatus()
    self:UpdateDESessionCard()
    self:UpdateDEFooter()
    self:RefreshDisenchantList()
    self:UpdateSellControls()
    self:UpdateSellFooter()
    self:RefreshSellingList()
    if self.RefreshAntiBait then
        self:RefreshAntiBait()
    end
    if self.RefreshDashboard then
        self:RefreshDashboard()
    end
    self:RefreshHintFrameLayout()
end

-- ============================================================================
-- Visual Theme (Dark Minimalist + Lime Accent)
-- ============================================================================
local COLORS = {
    bg          = { 0.078, 0.086, 0.098, 0.94 }, -- #141619
    surface     = { 0.106, 0.118, 0.137, 0.96 }, -- #1B1E23
    surfaceAlt  = { 0.125, 0.137, 0.161, 0.90 }, -- #202329
    rowHover    = { 0.157, 0.176, 0.212, 0.95 }, -- #282D36
    border      = { 0.165, 0.180, 0.208, 1.00 }, -- #2A2E35
    accent      = { 0.639, 0.902, 0.208, 1.00 }, -- #A3E635
    accentFill  = { 0.137, 0.200, 0.071, 0.95 }, -- #233312
    accentHover = { 0.180, 0.267, 0.094, 1.00 },
    amber       = { 0.961, 0.620, 0.043, 1.00 }, -- #F59E0B
    amberFill   = { 0.230, 0.160, 0.040, 0.95 },
    danger      = { 0.937, 0.267, 0.267, 1.00 }, -- #EF4444
    dangerFill  = { 0.250, 0.080, 0.080, 0.95 },
    text        = { 0.953, 0.957, 0.965, 1.00 }, -- #F3F4F6
    muted       = { 0.612, 0.639, 0.686, 1.00 }, -- #9CA3AF
    dim         = { 0.420, 0.447, 0.502, 1.00 }, -- #6B7280
}

local FLAT_BACKDROP = {
    bgFile   = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    tile     = false,
    edgeSize = 1,
    insets   = { left = 1, right = 1, top = 1, bottom = 1 },
}

local BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local SECURE_BACKDROP_TEMPLATE = BackdropTemplateMixin and "SecureActionButtonTemplate, BackdropTemplate" or "SecureActionButtonTemplate"

local WINDOW_WIDTH  = 640
local WINDOW_HEIGHT = 760
local TITLE_BAR_HEIGHT = 30
local TAB_BAR_HEIGHT = 34
local CONFIG_BODY_HEIGHT = 204
local ESSENCE_BODY_HEIGHT = 106
local FEED_ROW_HEIGHT = 30
local DE_ROW_HEIGHT = 32
local SELL_ROW_HEIGHT = 34

-- ============================================================================
-- Scaled Native Font Objects (inherits client localized font face + accents)
-- ============================================================================
local FONT_TITLE = "SalvageSniperFontTitle" -- 14px (titles & total gold)
local FONT_TEXT  = "SalvageSniperFontText"  -- 12px (rows, buttons, tabs)
local FONT_SUB   = "SalvageSniperFontSub"   -- 11px (headers, muted sub-lines)
local FONT_HUD   = "SalvageSniperFontHUD"   -- 18px OUTLINE (floating Salvager timer)

local function InitScaledFonts()
    local function MakeFont(name, baseObj, size, forcedFlags)
        local f = _G[name] or (CreateFont and CreateFont(name))
        if f and baseObj and f.CopyFontObject then
            f:CopyFontObject(baseObj)
            local path, _, flags = f:GetFont()
            if path and f.SetFont then
                f:SetFont(path, size, forcedFlags or flags or "")
            end
        end
    end
    MakeFont(FONT_TITLE, GameFontNormal, 14)
    MakeFont(FONT_TEXT, GameFontHighlightSmall, 12)
    MakeFont(FONT_SUB, GameFontDisableSmall, 11)
    MakeFont(FONT_HUD, GameFontNormal, 18, "OUTLINE")
end

InitScaledFonts()

UI.mainFrame = nil
UI.ahToggleBtn = nil
UI.activeTab = "SNIPER" -- "SNIPER", "DISENCHANT", or "SELLING"
UI.sellSubTab = "BAGS"  -- "BAGS" or "OWNED"
UI.tabButtons = {}
UI.configRows = {}
UI.essenceRows = {}
UI.feedRows = {}
UI.deRows = {}
UI.sellRows = {}
UI.wheelModButtons = {}
UI.deWheelModButtons = {}
UI.sellWheelModButtons = {}
UI.sellDurationButtons = {}
UI.sellStackButtons = {}
UI.sellUndercutButtons = {}
UI.scrollOffset = 0
UI.deScrollOffset = 0
UI.sellScrollOffset = 0
UI.isInitialized = false

-- ============================================================================
-- Low-level UI Factory Helpers
-- ============================================================================
local function ApplyDarkBackdrop(frame, bgColor, borderColor)
    if frame.SetBackdrop then
        frame:SetBackdrop(FLAT_BACKDROP)
        local bg = bgColor or COLORS.bg
        local bd = borderColor or COLORS.border
        frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
        frame:SetBackdropBorderColor(bd[1], bd[2], bd[3], bd[4])
    end
end

local function CreateFlatButton(parent, width, height, text)
    local btn = CreateFrame("Button", nil, parent, BACKDROP_TEMPLATE)
    btn:SetSize(width, height)
    ApplyDarkBackdrop(btn, COLORS.surface, COLORS.border)

    local label = btn:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    label:SetPoint("CENTER", 0, 0)
    label:SetText(text or "")
    label:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    btn.label = label

    btn.normalBg = COLORS.surface
    btn.hoverBg = COLORS.rowHover
    btn.normalBorder = COLORS.border
    btn.hoverBorder = COLORS.accent
    btn.normalText = COLORS.text
    btn.hoverText = nil

    btn:SetScript("OnEnter", function(self)
        if self:IsEnabled() then
            self:SetBackdropColor(self.hoverBg[1], self.hoverBg[2], self.hoverBg[3], self.hoverBg[4])
            self:SetBackdropBorderColor(self.hoverBorder[1], self.hoverBorder[2], self.hoverBorder[3], self.hoverBorder[4])
            if self.hoverText then
                self.label:SetTextColor(self.hoverText[1], self.hoverText[2], self.hoverText[3], 1)
            end
        end
        if self.onEnterTooltip then
            self:onEnterTooltip()
        end
    end)

    btn:SetScript("OnLeave", function(self)
        self:SetBackdropColor(self.normalBg[1], self.normalBg[2], self.normalBg[3], self.normalBg[4])
        self:SetBackdropBorderColor(self.normalBorder[1], self.normalBorder[2], self.normalBorder[3], self.normalBorder[4])
        if self.hoverText and self.normalText then
            self.label:SetTextColor(self.normalText[1], self.normalText[2], self.normalText[3], 1)
        end
        if self.onEnterTooltip then
            GameTooltip:Hide()
        end
    end)

    function btn:SetStyle(bg, hoverBg, border, hoverBorder, textColor, hoverTextColor)
        self.normalBg = bg or COLORS.surface
        self.hoverBg = hoverBg or COLORS.rowHover
        self.normalBorder = border or COLORS.border
        self.hoverBorder = hoverBorder or COLORS.accent
        self:SetBackdropColor(self.normalBg[1], self.normalBg[2], self.normalBg[3], self.normalBg[4])
        self:SetBackdropBorderColor(self.normalBorder[1], self.normalBorder[2], self.normalBorder[3], self.normalBorder[4])
        local tc = textColor or COLORS.text
        self.normalText = tc
        self.hoverText = hoverTextColor
        self.label:SetTextColor(tc[1], tc[2], tc[3], 1)
    end

    return btn
end

local function CreateMinimalCheckbox(parent, size)
    local box = CreateFrame("Button", nil, parent, BACKDROP_TEMPLATE)
    box:SetSize(size, size)
    ApplyDarkBackdrop(box, COLORS.bg, COLORS.border)

    local fill = box:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 3, -3)
    fill:SetPoint("BOTTOMRIGHT", -3, 3)
    fill:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    fill:Hide()
    box.fill = fill
    box.checked = false

    function box:SetChecked(val)
        self.checked = val and true or false
        if self.checked then
            self.fill:Show()
            self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        else
            self.fill:Hide()
            self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        end
    end

    function box:GetChecked()
        return self.checked
    end

    box:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    end)
    box:SetScript("OnLeave", function(self)
        self:SetChecked(self.checked)
    end)

    return box
end

-- Shared UI theme, constants, and factory helpers for UI submodules
UI.COLORS = COLORS
UI.FLAT_BACKDROP = FLAT_BACKDROP
UI.BACKDROP_TEMPLATE = BACKDROP_TEMPLATE
UI.SECURE_BACKDROP_TEMPLATE = SECURE_BACKDROP_TEMPLATE
UI.WINDOW_WIDTH = WINDOW_WIDTH
UI.WINDOW_HEIGHT = WINDOW_HEIGHT
UI.TITLE_BAR_HEIGHT = TITLE_BAR_HEIGHT
UI.TAB_BAR_HEIGHT = TAB_BAR_HEIGHT
UI.CONFIG_BODY_HEIGHT = CONFIG_BODY_HEIGHT
UI.ESSENCE_BODY_HEIGHT = ESSENCE_BODY_HEIGHT
UI.FEED_ROW_HEIGHT = FEED_ROW_HEIGHT
UI.DE_ROW_HEIGHT = DE_ROW_HEIGHT
UI.SELL_ROW_HEIGHT = SELL_ROW_HEIGHT
UI.FONT_TITLE = FONT_TITLE
UI.FONT_TEXT = FONT_TEXT
UI.FONT_SUB = FONT_SUB
UI.ApplyDarkBackdrop = ApplyDarkBackdrop
UI.CreateFlatButton = CreateFlatButton
UI.CreateMinimalCheckbox = CreateMinimalCheckbox

-- ============================================================================
-- Main Window Construction
-- ============================================================================
function UI:Initialize()
    Core:EnsureDB()
    if self.isInitialized or self.isInitializing then
        return
    end
    self.isInitializing = true
    InitScaledFonts()

    local f = CreateFrame("Frame", "SalvageSniperFrame", UIParent, BACKDROP_TEMPLATE)
    f:Hide()
    f:SetSize(WINDOW_WIDTH, WINDOW_HEIGHT)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    f:RegisterForDrag("LeftButton")
    ApplyDarkBackdrop(f, COLORS.bg, COLORS.border)

    f:SetScript("OnMouseWheel", function(_, delta)
        UI:HandleWindowMouseWheel(delta, false)
    end)

    -- Restore saved window position
    self:ApplySavedPosition(f)

    f:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        if Core.db then
            Core.db.ui = {
                point = point or "CENTER",
                relativePoint = relativePoint or "CENTER",
                x = math.floor((x or 0) + 0.5),
                y = math.floor((y or 0) + 0.5),
            }
        end
    end)

    f:SetScript("OnShow", function()
        if not UI.isInitialized then
            return
        end
        if UI.activeTab == "DISENCHANT" then
            Scanner:ClearWheelBindings()
            if Selling then Selling:ClearWheelBindings() end
            if Disenchant then
                Disenchant:ScanBags(false)
                Disenchant:UpdateWheelBindings()
            end
            UI:UpdateDEWheelPassThrough()
            UI:UpdateDEFooter()
            UI:RefreshDisenchantList()
        elseif UI.activeTab == "DASHBOARD" then
            Scanner:ClearWheelBindings()
            if Disenchant then Disenchant:ClearWheelBindings() end
            if Selling then Selling:ClearWheelBindings() end
            if UI.RefreshDashboard then
                UI:RefreshDashboard()
            end
        elseif UI.activeTab == "SELLING" then
            Scanner:ClearWheelBindings()
            if Disenchant then Disenchant:ClearWheelBindings() end
            if Selling then
                Selling:ScanBags()
                Selling:UpdateWheelBindings()
            end
            UI:UpdateSellControls()
            UI:UpdateSellFooter()
            UI:RefreshSellingList()
        else
            if Disenchant then Disenchant:ClearWheelBindings() end
            if Selling then Selling:ClearWheelBindings() end
            Scanner:UpdateWheelBindings()
            UI:UpdateWheelFooter()
            UI:RefreshFeed()
        end
    end)
    f:SetScript("OnHide", function()
        if not UI.isInitialized then
            return
        end
        Scanner:ClearWheelBindings()
        if Disenchant then Disenchant:ClearWheelBindings() end
        if Selling then Selling:ClearWheelBindings() end
        if UI.hintFrame and UI.hintFrame:IsShown() then
            UI.hintFrame:Hide()
        end
    end)

    self.mainFrame = f

    -- Allow closing with Escape key
    if UISpecialFrames then
        tinsert(UISpecialFrames, "SalvageSniperFrame")
    end

    self:BuildTitleBar(f)
    self:BuildTabBar(f)

    -- Tab 1 Content Container: Sniper HV
    local sniperTab = CreateFrame("Frame", nil, f)
    sniperTab:SetPoint("TOPLEFT", 0, -(TITLE_BAR_HEIGHT + TAB_BAR_HEIGHT))
    sniperTab:SetPoint("BOTTOMRIGHT", 0, 0)
    self.sniperTabFrame = sniperTab

    self:BuildActionBar(sniperTab)
    self:BuildConfigPanel(sniperTab)
    self:BuildWheelFooter(sniperTab)
    self:BuildFeedPanel(sniperTab)

    -- Tab 2 Content Container: Désenchantement
    local deTab = CreateFrame("Frame", nil, f)
    deTab:SetPoint("TOPLEFT", 0, -(TITLE_BAR_HEIGHT + TAB_BAR_HEIGHT))
    deTab:SetPoint("BOTTOMRIGHT", 0, 0)
    deTab:Hide()
    self.deTabFrame = deTab

    self:BuildDisenchantTab(deTab)

    -- Tab 3 Content Container: Ventes
    local sellTab = CreateFrame("Frame", nil, f)
    sellTab:SetPoint("TOPLEFT", 0, -(TITLE_BAR_HEIGHT + TAB_BAR_HEIGHT))
    sellTab:SetPoint("BOTTOMRIGHT", 0, 0)
    sellTab:Hide()
    self.sellTabFrame = sellTab

    self:BuildSellingTab(sellTab)

    -- Tab 4 Content Container: Anti-Bait Counter-Sniper
    local abTab = CreateFrame("Frame", nil, f)
    abTab:SetPoint("TOPLEFT", 0, -(TITLE_BAR_HEIGHT + TAB_BAR_HEIGHT))
    abTab:SetPoint("BOTTOMRIGHT", 0, 0)
    abTab:Hide()
    self.antiBaitTabFrame = abTab

    if self.BuildAntiBaitTab then
        self:BuildAntiBaitTab(abTab)
    end

    -- Tab 5 Content Container: Bilan / Dashboard
    local dashTab = CreateFrame("Frame", nil, f)
    dashTab:SetPoint("TOPLEFT", 0, -(TITLE_BAR_HEIGHT + TAB_BAR_HEIGHT))
    dashTab:SetPoint("BOTTOMRIGHT", 0, 0)
    dashTab:Hide()
    self.dashboardTabFrame = dashTab

    if self.BuildDashboardTab then
        self:BuildDashboardTab(dashTab)
    end

    self:BuildMinimapButton()
    self:BuildSalvagerHUD()
    self:BuildHintFrame()

    self.isInitializing = false
    self.isInitialized = true

    -- Sync initial state from SavedVariables
    self:ApplyConfigCollapsedState()
    self:ApplyEssenceCollapsedState()
    self:UpdateMarginControl()
    self:UpdateMinProfitControl()
    self:RefreshConfigPanel()
    self:RefreshEssenceHintBox()
    self:UpdateTimestamp()
    self:UpdateControls()
    self:UpdateWheelFooter()
    self:UpdateStatsBadge()
    self:UpdateSalvagerTimer()
    self:UpdateBuySalvagerButton()
    self:UpdateStatus(Scanner.statusText)
    if self.UpdateFeedSortHeaders then
        self:UpdateFeedSortHeaders()
    end
    self:RefreshFeed()
    self:UpdateDEControls()
    self:UpdateDESessionCard()
    self:UpdateDEFooter()
    self:UpdateSellControls()
    self:UpdateSellFooter()
    self:SelectTab(Core:IsAHOpen() and "SNIPER" or "DISENCHANT")
    self:ApplyLanguage()
end

function UI:ApplySavedPosition(frame)
    local target = frame or self.mainFrame
    if not target then
        return
    end
    target:ClearAllPoints()
    local pos = Core.db and Core.db.ui
    if pos and pos.point then
        target:SetPoint(pos.point, UIParent, pos.relativePoint or pos.point, pos.x or 0, pos.y or 0)
    else
        target:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
end

function UI:ResetPosition()
    self:ApplySavedPosition(self.mainFrame)
end

-- ============================================================================
-- Draggable Minimap Button (Zero-dependency, Classic Era + WoW Forever 12.x)
-- ============================================================================
local function SafeAtan2(y, x)
    if math.atan2 then
        return math.atan2(y, x)
    end
    if x > 0 then
        return math.atan(y / x)
    elseif x < 0 and y >= 0 then
        return math.atan(y / x) + math.pi
    elseif x < 0 and y < 0 then
        return math.atan(y / x) - math.pi
    elseif x == 0 and y > 0 then
        return math.pi / 2
    elseif x == 0 and y < 0 then
        return -math.pi / 2
    end
    return 0
end

function UI:UpdateMinimapButtonPosition()
    if not self.minimapBtn or not Minimap then
        return
    end
    local angleDeg = (Core.db and Core.db.minimap and Core.db.minimap.angle) or 225
    local rad = math.rad(angleDeg)
    local radius = ((Minimap:GetWidth() or 140) / 2) + 8
    local x = math.cos(rad) * radius
    local y = math.sin(rad) * radius
    self.minimapBtn:ClearAllPoints()
    self.minimapBtn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

function UI:UpdateMinimapButtonVisibility()
    if not self.minimapBtn then
        return
    end
    local hide = Core.db and Core.db.minimap and Core.db.minimap.hide
    if hide then
        self.minimapBtn:Hide()
    else
        self.minimapBtn:Show()
    end
end

function UI:UpdateMinimapBadge()
    if not self.minimapBtn or not self.minimapBtn.badgeDot then
        return
    end
    local dot = self.minimapBtn.badgeDot
    local ucCount = (Selling and Selling:GetOwnedSummary() and Selling:GetOwnedSummary().undercutCount) or 0
    local salvRem = Core and Core:GetSalvagerRemaining() or 0
    if ucCount > 0 then
        dot:SetColorTexture(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
        dot:Show()
    elseif salvRem > 0 then
        dot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        dot:Show()
    else
        dot:Hide()
    end
end

function UI:BuildMinimapButton()
    if self.minimapBtn or not Minimap then
        return
    end

    local btn = CreateFrame("Button", "SalvageSniperMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    -- Dark circular backing
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER", 0, 0)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetVertexColor(0.08, 0.09, 0.10, 0.95)

    -- Custom SalvageSniper cel-shaded emblem centered inside the minimap ring
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexture("Interface\\AddOns\\SalvageSniper\\Media\\Logo")
    icon:SetTexCoord(0.03, 0.97, 0.03, 0.97)
    if btn.CreateMaskTexture and icon.AddMaskTexture then
        local mask = btn:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(icon)
        icon:AddMaskTexture(mask)
    end
    btn.icon = icon

    -- Native Blizzard circular minimap ring border
    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    -- Small live indicator dot (lime when Salvager active, red when undercut on AH)
    local badgeDot = btn:CreateTexture(nil, "OVERLAY")
    badgeDot:SetSize(7, 7)
    badgeDot:SetPoint("TOPRIGHT", -3, -3)
    badgeDot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    badgeDot:Hide()
    btn.badgeDot = badgeDot

    btn:SetScript("OnDragStart", function(self)
        self.isDragging = true
        self:SetScript("OnUpdate", function(selfBtn)
            if not Minimap then return end
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale() or 1
            cx, cy = cx / scale, cy / scale
            local deg = math.deg(SafeAtan2(cy - my, cx - mx))
            if deg < 0 then
                deg = deg + 360
            end
            if Core.db and Core.db.minimap then
                Core.db.minimap.angle = math.floor(deg + 0.5)
            end
            UI:UpdateMinimapButtonPosition()
        end)
    end)

    btn:SetScript("OnDragStop", function(self)
        self.isDragging = false
        self:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnClick", function(self, button)
        if self.isDragging then
            return
        end
        if button == "RightButton" then
            if IsShiftKeyDown and IsShiftKeyDown() then
                UI:ShowTab("SELLING")
            else
                UI:ShowTab("DISENCHANT")
            end
        else
            UI:Toggle()
        end
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("|cffA3E635Salvage|r|cffF3F4F6Sniper|r")

        local rem = Core:GetSalvagerRemaining()
        if rem > 0 then
            local m = math.floor(rem / 60)
            local s = math.floor(rem % 60)
            GameTooltip:AddDoubleLine(Tr("Salvateur arcanique :", "Arcane Salvager:"), string.format("|cffA3E635%02d:%02d|r", m, s), 0.8, 0.8, 0.8, 1, 1, 1)
        end

        if Disenchant and #Disenchant.items > 0 then
            GameTooltip:AddDoubleLine(Tr("À désenchanter :", "To disenchant:"), string.format("|cffF3F4F6%d|r", #Disenchant.items), 0.8, 0.8, 0.8, 1, 1, 1)
        end

        if Selling then
            local owned = Selling:GetOwnedSummary()
            if owned and (owned.undercutCount or 0) > 0 then
                GameTooltip:AddDoubleLine(Tr("Enchères dépassées :", "Undercut auctions:"), string.format("|cffEF4444%d undercut|r", owned.undercutCount), 0.8, 0.8, 0.8, 1, 1, 1)
            end
        end

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("|cffA3E635Clic gauche|r : Ouvrir / fermer", "|cffA3E635Left-click|r: Toggle window"), 0.85, 0.87, 0.90)
        GameTooltip:AddLine(Tr("|cffA3E635Clic droit|r : Onglet Désenchantement", "|cffA3E635Right-click|r: Disenchant tab"), 0.85, 0.87, 0.90)
        GameTooltip:AddLine(Tr("|cffA3E635Shift + Clic droit|r : Onglet Ventes", "|cffA3E635Shift + Right-click|r: Selling tab"), 0.85, 0.87, 0.90)
        GameTooltip:AddLine(Tr("|cff9CA3AFGlisser|r : Déplacer autour de la minicarte", "|cff9CA3AFDrag|r: Move around minimap"), 0.65, 0.68, 0.73)
        GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    self.minimapBtn = btn
    self:UpdateMinimapButtonPosition()
    self:UpdateMinimapButtonVisibility()
end

-- ============================================================================
-- Floating Top-of-Screen Arcane Salvager Timer HUD (Large Draggable Icon)
-- ============================================================================
local function ResolveSalvagerIconTexture()
    local itemID = Core.SALVAGER_ITEM_ID
    if itemID then
        if C_Item and type(C_Item.GetItemIconByID) == "function" then
            local ok, tex = pcall(C_Item.GetItemIconByID, itemID)
            if ok and tex and tex ~= 0 then
                return tex
            end
        end
        if type(GetItemIcon) == "function" then
            local tex = GetItemIcon(itemID)
            if tex and tex ~= 0 then
                return tex
            end
        end
        if Data and Data.GetItemInfoInstant then
            local tex = select(5, Data.GetItemInfoInstant(itemID))
            if tex and tex ~= 0 then
                return tex
            end
        end
    end
    if C_Spell and type(C_Spell.GetSpellTexture) == "function" then
        local ok, tex = pcall(C_Spell.GetSpellTexture, 1263056)
        if ok and tex and tex ~= 0 then
            return tex
        end
    end
    return "Interface\\Icons\\INV_Enchant_Disenchant"
end

function UI:UpdateSalvagerHUDPosition()
    if not self.salvagerHUD then
        return
    end
    self.salvagerHUD:ClearAllPoints()
    local pos = Core.db and Core.db.salvagerHUD
    if pos and pos.point then
        self.salvagerHUD:SetPoint(pos.point, UIParent, pos.relativePoint or pos.point, pos.x or 0, pos.y or -64)
    else
        self.salvagerHUD:SetPoint("TOP", UIParent, "TOP", 0, -64)
    end
end

function UI:RefreshSalvagerHUDIcon()
    local tex = ResolveSalvagerIconTexture()
    if self.salvagerHUD and self.salvagerHUD.icon then
        self.salvagerHUD.icon:SetTexture(tex)
    end
    if self.buySalvagerIcon then
        self.buySalvagerIcon:SetTexture(tex)
    end
end

function UI:BuildSalvagerHUD()
    if self.salvagerHUD then
        return
    end

    local hud = CreateFrame("Button", "SalvageSniperSalvagerHUD", UIParent, BACKDROP_TEMPLATE)
    hud:SetSize(78, 102)
    hud:SetFrameStrata("MEDIUM")
    hud:SetFrameLevel(20)
    hud:SetClampedToScreen(true)
    hud:SetMovable(true)
    hud:EnableMouse(true)
    hud:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    hud:RegisterForDrag("LeftButton")
    ApplyDarkBackdrop(hud, COLORS.bg, COLORS.accent)

    -- Outer colored accent glow border (inner 1px frame around icon)
    local iconFrame = CreateFrame("Frame", nil, hud, BACKDROP_TEMPLATE)
    iconFrame:SetSize(66, 66)
    iconFrame:SetPoint("TOP", hud, "TOP", 0, -6)
    ApplyDarkBackdrop(iconFrame, { 0, 0, 0, 1 }, COLORS.accent)
    hud.iconFrame = iconFrame

    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetTexture(ResolveSalvagerIconTexture())
    hud.icon = icon

    -- Optional radial cooldown sweep over the 64x64 icon
    local okCD, cd = pcall(CreateFrame, "Cooldown", nil, iconFrame, "CooldownFrameTemplate")
    if okCD and cd then
        cd:SetAllPoints(icon)
        pcall(cd.SetDrawEdge, cd, true)
        pcall(cd.SetDrawSwipe, cd, true)
        pcall(cd.SetReverse, cd, true)
        pcall(cd.SetHideCountdownNumbers, cd, true)
        hud.cooldown = cd
    end

    -- Thin 4px progress bar right beneath the icon
    local barBg = hud:CreateTexture(nil, "BACKGROUND")
    barBg:SetSize(66, 4)
    barBg:SetPoint("TOP", iconFrame, "BOTTOM", 0, -3)
    barBg:SetColorTexture(0.05, 0.06, 0.07, 0.95)
    hud.barBg = barBg

    local barFill = hud:CreateTexture(nil, "ARTWORK")
    barFill:SetSize(66, 4)
    barFill:SetPoint("LEFT", barBg, "LEFT", 0, 0)
    barFill:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    hud.barFill = barFill

    -- Large bold outline countdown timer ("14:59")
    local timeText = hud:CreateFontString(nil, "OVERLAY", FONT_HUD)
    timeText:SetPoint("BOTTOM", hud, "BOTTOM", 0, 4)
    timeText:SetJustifyH("CENTER")
    timeText:SetText("15:00")
    timeText:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    hud.timeText = timeText

    -- Subtle alpha pulse during the final 30 seconds
    hud.pulsePhase = 0
    hud.isUrgent = false
    hud:SetScript("OnUpdate", function(self, elapsed)
        if not self.isUrgent then
            if self:GetAlpha() < 0.99 then
                self:SetAlpha(1)
            end
            return
        end
        self.pulsePhase = self.pulsePhase + (elapsed * 5.0)
        local a = 0.72 + (0.28 * ((math.sin(self.pulsePhase) + 1) * 0.5))
        self:SetAlpha(a)
    end)

    hud:SetScript("OnDragStart", function(self)
        self.wasDragged = true
        self:StartMoving()
    end)
    hud:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        if Core.db then
            Core.db.salvagerHUD = {
                point = point or "TOP",
                relativePoint = relativePoint or point or "TOP",
                x = math.floor((x or 0) + 0.5),
                y = math.floor((y or -64) + 0.5),
            }
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.05, function() self.wasDragged = false end)
        else
            self.wasDragged = false
        end
    end)

    hud:SetScript("OnClick", function(self, button)
        if self.wasDragged then
            self.wasDragged = false
            return
        end
        if button == "RightButton" then
            Core:ClearSalvagerTimer()
        elseif IsShiftKeyDown and IsShiftKeyDown() then
            Core:StartSalvagerTimer(Core.SALVAGER_DURATION, Tr("manuel", "manual"))
        else
            UI:ShowTab("DISENCHANT")
        end
    end)

    hud:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(Tr("Salvateur arcanique", "Arcane Salvager"), 0.64, 0.90, 0.21)
        local rem = Core:GetSalvagerRemaining()
        if rem > 0 then
            local m = math.floor(rem / 60)
            local s = math.floor(rem % 60)
            GameTooltip:AddDoubleLine(Tr("Temps restant :", "Time remaining:"), string.format("%02d:%02d", m, s), 0.85, 0.85, 0.85, 0.64, 0.90, 0.21)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("|cffA3E635Clic gauche|r : Ouvrir l'onglet Désenchantement", "|cffA3E635Left-click|r: Open Disenchant tab"), 0.85, 0.87, 0.90)
        GameTooltip:AddLine(Tr("|cffA3E635Shift + Clic gauche|r : Relancer 15:00", "|cffA3E635Shift + Left-click|r: Restart 15:00"), 0.85, 0.87, 0.90)
        GameTooltip:AddLine(Tr("|cffEF4444Clic droit|r : Arrêter et masquer", "|cffEF4444Right-click|r: Stop & hide"), 0.85, 0.87, 0.90)
        GameTooltip:AddLine(Tr("|cff9CA3AFGlisser|r : Déplacer n'importe où (/ss hud pour désactiver)", "|cff9CA3AFDrag|r: Move anywhere (/ss hud to toggle)"), 0.65, 0.68, 0.73)
        GameTooltip:Show()
    end)
    hud:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    hud:Hide()
    self.salvagerHUD = hud
    self:UpdateSalvagerHUDPosition()
    -- Request item data in background in case Salvager item icon is not cached yet
    if Core.SALVAGER_ITEM_ID and Data and Data.RequestLoadItemDataByID then
        Data.RequestLoadItemDataByID(Core.SALVAGER_ITEM_ID)
    end
end

function UI:UpdateSalvagerHUD()
    if not self.salvagerHUD then
        return
    end
    local hud = self.salvagerHUD
    local hudEnabled = (not Core.db) or (not Core.db.settings) or (Core.db.settings.salvagerHudEnabled ~= false)
    local rem = Core:GetSalvagerRemaining()

    if (not hudEnabled) or rem <= 0 then
        hud.isUrgent = false
        hud.lastCooldownExp = nil
        hud:SetAlpha(1)
        hud:Hide()
        return
    end

    local m = math.floor(rem / 60)
    local s = math.floor(rem % 60)
    hud.timeText:SetText(string.format("%02d:%02d", m, s))

    local color
    if rem <= 30 then
        color = COLORS.danger
        hud.isUrgent = true
    elseif rem <= 120 then
        color = COLORS.amber
        hud.isUrgent = false
    else
        color = COLORS.accent
        hud.isUrgent = false
    end

    hud.timeText:SetTextColor(color[1], color[2], color[3], 1)
    hud.barFill:SetColorTexture(color[1], color[2], color[3], 1)
    hud:SetBackdropBorderColor(color[1], color[2], color[3], 0.95)
    if hud.iconFrame then
        hud.iconFrame:SetBackdropBorderColor(color[1], color[2], color[3], 0.95)
    end

    local totalDur = Core.SALVAGER_DURATION or 900
    local frac = math.max(0.02, math.min(1, rem / totalDur))
    hud.barFill:SetWidth(math.max(2, math.floor((66 * frac) + 0.5)))

    -- Sync radial cooldown sweep whenever expiration timestamp changes
    local expAt = Core.charDB and Core.charDB.salvagerExpiresAt or 0
    if hud.cooldown and expAt > 0 and hud.lastCooldownExp ~= expAt then
        hud.lastCooldownExp = expAt
        local startTime = GetTime() - math.max(0, totalDur - rem)
        pcall(hud.cooldown.SetCooldown, hud.cooldown, startTime, totalDur)
    end

    if not hud:IsShown() then
        self:RefreshSalvagerHUDIcon()
        hud:Show()
    end
end

-- ============================================================================
-- Title Bar
-- ============================================================================
function UI:BuildTitleBar(parent)
    local header = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    header:SetHeight(TITLE_BAR_HEIGHT)
    header:SetPoint("TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", 0, 0)
    ApplyDarkBackdrop(header, COLORS.surface, COLORS.border)

    local title = header:CreateFontString(nil, "OVERLAY", FONT_TITLE)
    title:SetPoint("LEFT", 10, 0)
    title:SetText("|cffA3E635Salvage|r|cffF3F4F6Sniper|r")

    -- Live 15-minute Arcane Salvager countdown pill (auto-starts when deployed)
    local timerBtn = CreateFlatButton(header, 102, 22, Tr("Salvateur --:--", "Salvager --:--"))
    timerBtn:SetPoint("LEFT", title, "RIGHT", 6, 0)
    timerBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    timerBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.dim)
    timerBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Minuteur Salvateur arcanique (15 min)", "Arcane Salvager Timer (15 min)"), 0.64, 0.90, 0.21)
        local rem = Core:GetSalvagerRemaining()
        if rem > 0 then
            local m = math.floor(rem / 60)
            local s = math.floor(rem % 60)
            GameTooltip:AddDoubleLine(Tr("Temps restant :", "Time remaining:"), string.format("%02d:%02d", m, s), 0.8, 0.8, 0.8, 0.64, 0.90, 0.21)
        else
            GameTooltip:AddLine(Tr("S'enclenche automatiquement dès que vous posez votre Salvateur.", "Starts automatically as soon as you deploy your Arcane Salvager."), 0.8, 0.8, 0.8, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("Clic gauche : lancer/relancer 15:00  |  Clic droit : arrêter", "Left-click: start/reset 15:00  |  Right-click: stop"), 0.55, 0.58, 0.64)
        GameTooltip:Show()
    end
    timerBtn:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            Core:ClearSalvagerTimer()
        else
            Core:StartSalvagerTimer(Core.SALVAGER_DURATION, Tr("manuel", "manual"))
        end
    end)
    self.salvagerTimerBtn = timerBtn

    -- 1-Click Buy Arcane Salvager at AH button (right next to the timer pill)
    local buySalvagerBtn = CreateFlatButton(header, 88, 22, "+1 HV")
    buySalvagerBtn:SetPoint("LEFT", timerBtn, "RIGHT", 4, 0)
    buySalvagerBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    buySalvagerBtn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.muted)

    local buySalvIcon = buySalvagerBtn:CreateTexture(nil, "ARTWORK")
    buySalvIcon:SetSize(14, 14)
    buySalvIcon:SetPoint("LEFT", 4, 0)
    buySalvIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    buySalvIcon:SetTexture(ResolveSalvagerIconTexture())
    self.buySalvagerIcon = buySalvIcon

    buySalvagerBtn.label:ClearAllPoints()
    buySalvagerBtn.label:SetPoint("LEFT", buySalvIcon, "RIGHT", 3, 0)
    buySalvagerBtn.label:SetPoint("RIGHT", -3, 0)
    buySalvagerBtn.label:SetJustifyH("CENTER")

    buySalvagerBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Acheter 1x Récupérateur arcanique (HV)", "Buy 1x Arcane Salvager (AH)"), 0.64, 0.90, 0.21)
        local ownedCount = 0
        if C_Item and C_Item.GetItemCount then
            ownedCount = C_Item.GetItemCount(Core.SALVAGER_ITEM_ID, false, false, false) or 0
        elseif GetItemCount then
            ownedCount = GetItemCount(Core.SALVAGER_ITEM_ID) or 0
        end
        GameTooltip:AddDoubleLine(Tr("En sacs :", "In bags:"), tostring(ownedCount), 0.78, 0.81, 0.85, 1, 1, 1)

        local st = Scanner and Scanner.salvagerAH
        if st and st.price and st.price > 0 and st.available then
            GameTooltip:AddDoubleLine(Tr("Prix min HV :", "Lowest AH price:"), Data:FormatMoney(st.price), 0.78, 0.81, 0.85, 0.64, 0.90, 0.21)
            if (st.totalQty or 0) > 0 then
                GameTooltip:AddDoubleLine(Tr("Stock HV :", "AH stock:"), tostring(st.totalQty), 0.78, 0.81, 0.85, 0.9, 0.9, 0.9)
            end
        elseif Core:IsAHOpen() then
            GameTooltip:AddLine(Tr("Prix HV en attente — cliquez pour chercher/acheter.", "AH price pending — click to search/buy."), 0.8, 0.8, 0.8, true)
        else
            GameTooltip:AddLine(Tr("Ouvrez l'Hôtel des Ventes pour acheter un Récupérateur arcanique.", "Open the Auction House to buy an Arcane Salvager."), 0.75, 0.78, 0.82, true)
        end

        GameTooltip:AddLine(" ")
        if st and st.state == "CONFIRM_COMMODITY" then
            GameTooltip:AddLine(Tr("|cffA3E635Clic gauche : confirmer l'achat|r  |  Clic droit : annuler", "|cffA3E635Left-click: confirm purchase|r  |  Right-click: cancel"), 0.85, 0.88, 0.92)
        else
            GameTooltip:AddLine(Tr("Clic gauche : acheter 1 à l'HV  |  Clic droit : actualiser le prix", "Left-click: buy 1 at AH  |  Right-click: refresh price"), 0.55, 0.58, 0.64)
        end
        GameTooltip:Show()
    end
    buySalvagerBtn:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            if Scanner.salvagerAH and (Scanner.salvagerAH.state == "CONFIRM_COMMODITY" or Scanner.salvagerAH.state == "WAITING_PRICE") then
                Scanner:CancelSalvagerPurchase()
                Core:Print(Tr("Achat du Récupérateur arcanique annulé.", "Arcane Salvager purchase canceled."))
            else
                Scanner:QuerySalvagerAH(true)
            end
        else
            Scanner:BuyArcaneSalvager()
        end
    end)
    self.buySalvagerBtn = buySalvagerBtn

    -- Close button
    local closeBtn = CreateFlatButton(header, 24, 22, "×")
    closeBtn:SetPoint("RIGHT", -5, 0)
    closeBtn:SetStyle(COLORS.bg, COLORS.dangerFill, COLORS.border, COLORS.danger, COLORS.muted)
    closeBtn:SetScript("OnClick", function()
        parent:Hide()
    end)

    -- Compact Help / Guide toggle button (?)
    local helpBtnBg = { 0.118, 0.133, 0.161, 1.00 } -- #1E2229
    local helpBtn = CreateFlatButton(header, 18, 18, "?")
    helpBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    helpBtn:SetStyle(helpBtnBg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.muted, COLORS.accent)
    helpBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Guide & Astuces (EV, RNG et volumes conseillés)", "Guide & Tips (EV, RNG & recommended batch sizes)"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Cliquez pour afficher/masquer le guide rapide (/ss guide).", "Click to toggle the quick guide (/ss guide)."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end
    helpBtn:SetScript("OnClick", function()
        UI:ToggleHintFrame()
    end)
    self.helpBtn = helpBtn
    self.helpBtnBg = helpBtnBg

    -- Sound toggle pill
    local soundBtn = self:BindText(CreateFlatButton(header, 56, 22, "Son"), "Son", "Sound")
    soundBtn:SetPoint("RIGHT", helpBtn, "LEFT", -4, 0)
    soundBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Alerte sonore", "Sound Alert"), 1, 1, 1)
        GameTooltip:AddLine(Tr("Joue un son dès qu'un nouvel objet rentable apparaît.", "Plays a sound whenever a new profitable item is found."), 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end
    soundBtn:SetScript("OnClick", function()
        Core.db.settings.soundEnabled = not Core.db.settings.soundEnabled
        UI:UpdateControls()
    end)
    self.soundBtn = soundBtn

    -- Auto-pause on deal toggle pill
    local pauseBtn = CreateFlatButton(header, 82, 22, "Auto-Pause")
    pauseBtn:SetPoint("RIGHT", soundBtn, "LEFT", -4, 0)
    pauseBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Pause automatique sur trouvaille", "Auto-Pause on Deal"), 1, 1, 1)
        GameTooltip:AddLine(Tr("Met le sniper en pause dès qu'une bonne affaire est trouvée pour vous laisser acheter tranquillement.", "Pauses the sniper as soon as a deal is found so you can buy calmly."), 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end
    pauseBtn:SetScript("OnClick", function()
        Core.db.settings.pauseOnDeal = not Core.db.settings.pauseOnDeal
        UI:UpdateControls()
    end)
    self.pauseBtn = pauseBtn

    -- Continuous Loop vs Single-Pass toggle pill
    local loopBtn = self:BindText(CreateFlatButton(header, 58, 22, "Boucle"), "Boucle", "Loop")
    loopBtn:SetPoint("RIGHT", pauseBtn, "LEFT", -4, 0)
    loopBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Mode Boucle continue", "Continuous Loop Mode"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Activé : relance un nouveau passage toutes les 4s.\nDésactivé : fait 1 seul passage complet puis s'arrête avec le bilan.", "Enabled: starts a new pass every 4s.\nDisabled: runs 1 full pass and stops with a summary."), 0.75, 0.78, 0.82, true)
        GameTooltip:Show()
    end
    loopBtn:SetScript("OnClick", function()
        Core.db.settings.loopScan = not Core.db.settings.loopScan
        UI:UpdateControls()
    end)
    self.loopBtn = loopBtn

    -- Language toggle pill (FR / EN)
    local langBtn = CreateFlatButton(header, 30, 22, Core:GetLanguage())
    langBtn:SetPoint("RIGHT", loopBtn, "LEFT", -4, 0)
    langBtn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    langBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Langue : Français (FR)", "Language: English (EN)"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Cliquez pour passer l'interface en Anglais (EN) instantanément (/ss lang).", "Click to switch the UI to French (FR) instantly (/ss lang)."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end
    langBtn:SetScript("OnClick", function()
        Core:ToggleLanguage()
    end)
    self.langBtn = langBtn
end

-- ============================================================================
-- Top Tab Navigation Bar (Sniper HV | Désenchantement | Ventes | Bilan)
-- ============================================================================
function UI:BuildTabBar(parent)
    local bar = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    bar:SetHeight(TAB_BAR_HEIGHT)
    bar:SetPoint("TOPLEFT", 0, -TITLE_BAR_HEIGHT)
    bar:SetPoint("TOPRIGHT", 0, -TITLE_BAR_HEIGHT)
    ApplyDarkBackdrop(bar, COLORS.bg, COLORS.border)
    self.tabBar = bar

    local tabDefs = {
        { id = "SNIPER",     label = "Sniper HV",  icon = "Interface\\Icons\\INV_Misc_Spyglass_02",       width = 116 },
        { id = "DISENCHANT", label = "Désench.",   icon = "Interface\\Icons\\INV_Enchant_Disenchant",     width = 132 },
        { id = "SELLING",    label = "Ventes",     icon = "Interface\\Icons\\INV_Misc_Coin_01",           width = 136 },
        { id = "ANTIBAIT",   label = "Anti-Bait",  icon = "Interface\\Icons\\Ability_Hunter_SniperShot",  width = 112 },
        { id = "DASHBOARD",  label = "Bilan",      icon = "Interface\\Icons\\INV_Misc_Book_09",           width = nil },
    }

    local padX = 10
    local gap = 5
    local btnH = TAB_BAR_HEIGHT - 8
    self.tabButtons = {}

    local cursorX = padX
    for idx, def in ipairs(tabDefs) do
        local btn = CreateFrame("Button", nil, bar, BACKDROP_TEMPLATE)
        btn:SetHeight(btnH)
        if def.width then
            btn:SetPoint("LEFT", bar, "LEFT", cursorX, 0)
            btn:SetWidth(def.width)
            cursorX = cursorX + def.width + gap
        else
            btn:SetPoint("LEFT", bar, "LEFT", cursorX, 0)
            btn:SetPoint("RIGHT", bar, "RIGHT", -padX, 0)
        end
        ApplyDarkBackdrop(btn, COLORS.surfaceAlt, COLORS.border)

        local indicator = btn:CreateTexture(nil, "OVERLAY")
        indicator:SetHeight(2)
        indicator:SetPoint("BOTTOMLEFT", 1, 1)
        indicator:SetPoint("BOTTOMRIGHT", -1, 1)
        indicator:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        indicator:Hide()
        btn.indicator = indicator

        local label = btn:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        label:SetPoint("CENTER", 9, 0)
        label:SetText(def.label)
        btn.label = label

        local icon = btn:CreateTexture(nil, "ARTWORK")
        icon:SetSize(15, 15)
        icon:SetPoint("RIGHT", label, "LEFT", -6, 0)
        icon:SetTexture(def.icon)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn.icon = icon

        btn.tabId = def.id

        btn:SetScript("OnEnter", function(self)
            if UI.activeTab ~= self.tabId then
                self:SetBackdropColor(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], 1)
                self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.85)
                self.label:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
                if self.icon then self.icon:SetAlpha(1) end
            end
        end)
        btn:SetScript("OnLeave", function(self)
            UI:UpdateTabVisuals()
        end)
        btn:SetScript("OnClick", function()
            UI:SelectTab(def.id)
        end)

        self.tabButtons[def.id] = btn
    end
end

function UI:UpdateTabLabels()
    local sniperBtn = self.tabButtons["SNIPER"]
    if sniperBtn then
        sniperBtn.label:SetText(Tr("Sniper HV", "AH Sniper"))
    end

    local deBtn = self.tabButtons["DISENCHANT"]
    if deBtn and Disenchant then
        local count = #Disenchant.items
        if count > 0 then
            deBtn.label:SetText(TrF("Désench. (%d)", "Disenchant (%d)", count))
        else
            deBtn.label:SetText(Tr("Désench.", "Disenchant"))
        end
    end

    local abBtn = self.tabButtons["ANTIBAIT"]
    if abBtn then
        local abCount = (NS.AntiBait and NS.AntiBait.baits and #NS.AntiBait.baits) or 0
        if abCount > 0 then
            abBtn.label:SetText(string.format("Anti-Bait (|cffF59E0B%d|r)", abCount))
        else
            abBtn.label:SetText("Anti-Bait")
        end
    end

    local dashBtn = self.tabButtons["DASHBOARD"]
    if dashBtn then
        dashBtn.label:SetText(Tr("Bilan", "Dashboard"))
    end

    local sellBtn = self.tabButtons["SELLING"]
    if sellBtn and Selling then
        local totalUnits = Selling:GetFinancialSummary()
        local owned = Selling:GetOwnedSummary()
        local ownedCount = owned and owned.totalListings or 0
        local ucCount = owned and owned.undercutCount or 0
        if ucCount > 0 and totalUnits > 0 then
            sellBtn.label:SetText(TrF("Ventes (%d | |cffEF4444%d UC|r)", "Selling (%d | |cffEF4444%d UC|r)", totalUnits, ucCount))
        elseif ucCount > 0 then
            sellBtn.label:SetText(TrF("Ventes (|cffEF4444%d UC|r)", "Selling (|cffEF4444%d UC|r)", ucCount))
        elseif totalUnits > 0 then
            sellBtn.label:SetText(TrF("Ventes (%d)", "Selling (%d)", totalUnits))
        elseif ownedCount > 0 then
            sellBtn.label:SetText(TrF("Ventes (%d HV)", "Selling (%d AH)", ownedCount))
        else
            sellBtn.label:SetText(Tr("Ventes", "Selling"))
        end
    end
    self:UpdateMinimapBadge()
end

function UI:UpdateTabVisuals()
    for id, btn in pairs(self.tabButtons) do
        if id == self.activeTab then
            btn:SetBackdropColor(COLORS.accentFill[1], COLORS.accentFill[2], COLORS.accentFill[3], 1)
            btn:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
            btn.label:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
            if btn.icon then btn.icon:SetAlpha(1) end
            btn.indicator:Show()
        else
            btn:SetBackdropColor(0.133, 0.149, 0.176, 0.96)
            btn:SetBackdropBorderColor(0.245, 0.275, 0.325, 1)
            btn.label:SetTextColor(0.84, 0.86, 0.90, 1)
            if btn.icon then btn.icon:SetAlpha(0.82) end
            btn.indicator:Hide()
        end
    end
    self:UpdateTabLabels()
end

function UI:SelectTab(tabId)
    if tabId ~= "SNIPER" and tabId ~= "DISENCHANT" and tabId ~= "SELLING" and tabId ~= "ANTIBAIT" and tabId ~= "DASHBOARD" then
        tabId = "SNIPER"
    end
    self.activeTab = tabId

    if self.sniperTabFrame then self.sniperTabFrame:Hide() end
    if self.deTabFrame then self.deTabFrame:Hide() end
    if self.sellTabFrame then self.sellTabFrame:Hide() end
    if self.antiBaitTabFrame then self.antiBaitTabFrame:Hide() end
    if self.dashboardTabFrame then self.dashboardTabFrame:Hide() end

    if tabId == "SNIPER" then
        if Disenchant then Disenchant:ClearWheelBindings() end
        if Selling then Selling:ClearWheelBindings() end
        if self.sniperTabFrame then self.sniperTabFrame:Show() end
        Scanner:UpdateWheelBindings()
        self:UpdateWheelFooter()
        self:RefreshConfigPanel()
        self:RefreshEssenceHintBox()
        self:RefreshFeed()
    elseif tabId == "DISENCHANT" then
        Scanner:ClearWheelBindings()
        if Selling then Selling:ClearWheelBindings() end
        if self.deTabFrame then self.deTabFrame:Show() end
        if Disenchant then
            Disenchant:ScanBags(false)
            Disenchant:UpdateWheelBindings()
        end
        self:UpdateDEControls()
        self:UpdateDEFooter()
        self:UpdateDEStatus()
        self:RefreshDisenchantList()
    elseif tabId == "ANTIBAIT" then
        Scanner:ClearWheelBindings()
        if Disenchant then Disenchant:ClearWheelBindings() end
        if Selling then Selling:ClearWheelBindings() end
        if self.antiBaitTabFrame then self.antiBaitTabFrame:Show() end
        if NS.AntiBait and NS.AntiBait.ReevaluateCachedBaits then
            NS.AntiBait:ReevaluateCachedBaits()
        end
        if self.RefreshAntiBait then
            self:RefreshAntiBait()
        end
    elseif tabId == "DASHBOARD" then
        Scanner:ClearWheelBindings()
        if Disenchant then Disenchant:ClearWheelBindings() end
        if Selling then Selling:ClearWheelBindings() end
        if self.dashboardTabFrame then self.dashboardTabFrame:Show() end
        if self.RefreshDashboard then
            self:RefreshDashboard()
        end
    else
        -- SELLING tab
        Scanner:ClearWheelBindings()
        if Disenchant then Disenchant:ClearWheelBindings() end
        if self.sellTabFrame then self.sellTabFrame:Show() end
        if Selling then
            Selling:ScanBags()
            Selling:QueryOwnedAuctions()
            Selling:UpdateWheelBindings()
            -- If bags have 0 mats (and user isn't on Convert) but player has active or sold AH auctions, show "En vente HV" automatically
            local bagUnits = Selling:GetFinancialSummary()
            local owned = Selling:GetOwnedSummary()
            if self.sellSubTab ~= "CONVERT" and bagUnits == 0 and owned and ((owned.totalListings or 0) > 0 or (owned.soldCount or 0) > 0) then
                self.sellSubTab = "OWNED"
            end
            Selling:UpdateWheelBindings()
        end
        self:UpdateSellControls()
        self:UpdateSellFooter()
        self:RefreshEssenceHintBox()
        self:RefreshSellingList()
    end

    self:UpdateDEWheelPassThrough()
    self:UpdateTabVisuals()
end

function UI:ShowTab(tabId)
    Core:EnsureDB()
    if not self.isInitialized then
        self:Initialize()
    end
    self:AttachToAuctionFrame()
    self:SelectTab(tabId)
    self.mainFrame:Show()
end


-- ============================================================================
-- Dynamic Controls, Timestamp, Status & AH Attachment
-- ============================================================================
function UI:UpdateSalvagerTimer()
    local rem = Core:GetSalvagerRemaining()
    if self.salvagerTimerBtn then
        if rem > 0 then
            local m = math.floor(rem / 60)
            local s = math.floor(rem % 60)
            self.salvagerTimerBtn.label:SetText(TrF("Salvateur %02d:%02d", "Salvager %02d:%02d", m, s))
            if rem <= 30 then
                self.salvagerTimerBtn:SetStyle(COLORS.dangerFill, COLORS.dangerFill, COLORS.danger, COLORS.danger, COLORS.danger)
            elseif rem <= 120 then
                self.salvagerTimerBtn:SetStyle(COLORS.amberFill, COLORS.amberFill, COLORS.amber, COLORS.amber, COLORS.amber)
            else
                self.salvagerTimerBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
            end
        else
            self.salvagerTimerBtn.label:SetText(Tr("Salvateur --:--", "Salvager --:--"))
            self.salvagerTimerBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.dim)
        end
    end
    self:UpdateSalvagerHUD()
    self:UpdateMinimapBadge()
    if self.activeTab == "DISENCHANT" and self.mainFrame and self.mainFrame:IsShown() and self.UpdateDEQueueTime then
        self:UpdateDEQueueTime()
    end
end

function UI:UpdateBuySalvagerButton()
    local btn = self.buySalvagerBtn
    if not btn then
        return
    end
    local st = Scanner and Scanner.salvagerAH
    local ahOpen = Core:IsAHOpen()

    if not ahOpen then
        btn.label:SetText(Tr("+1 HV", "+1 AH"))
        btn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        return
    end

    if st and st.state == "CONFIRM_COMMODITY" then
        local p = st.pendingTotalPrice or st.price
        if p and p > 0 then
            btn.label:SetText("OK " .. Data:FormatMoney(p))
        else
            btn.label:SetText(Tr("Conf. ?", "Confirm"))
        end
        btn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
    elseif st and (st.state == "WAITING_PRICE" or st.state == "CONFIRMING" or st.state == "SEARCHING") then
        btn.label:SetText("...")
        btn:SetStyle(COLORS.amberFill, COLORS.amberFill, COLORS.amber, COLORS.amber, COLORS.amber)
    elseif st and st.available and st.price and st.price > 0 then
        btn.label:SetText(Data:FormatMoney(st.price))
        btn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.accent, COLORS.accent, COLORS.text)
    else
        btn.label:SetText(Tr("+1 HV", "+1 AH"))
        btn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    end
end

function UI:UpdateStatsBadge()
    if not self.statsBadge or not self.statsBadgeText then
        return
    end
    local s = Core.sessionStats
    local count = s and s.count or 0
    if count > 0 then
        self.statsBadgeText:SetText(TrF(
            "Achetés : |cffF3F4F6%d|r  |  |cffA3E635%s|r",
            "Bought: |cffF3F4F6%d|r  |  |cffA3E635%s|r",
            count,
            Data:FormatMoney(s.profit, true)
        ))
        self.statsBadge:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.55)
    else
        local totalCount = (Core.charDB and Core.charDB.stats and Core.charDB.stats.count) or 0
        if totalCount > 0 then
            self.statsBadgeText:SetText(TrF("Achetés : 0 |cff6B7280(total: %d)|r", "Bought: 0 |cff6B7280(total: %d)|r", totalCount))
        else
            self.statsBadgeText:SetText(Tr("Achetés : 0", "Bought: 0"))
        end
        self.statsBadge:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
    end
end

function UI:UpdateTimestamp()
    if not self.tsText or not Core.db then
        return
    end
    local ts = Core.db.lastMaterialsScan
    if ts and ts > 0 then
        self.tsText:SetText(Tr("MAJ : |cffF3F4F6", "Updated: |cffF3F4F6") .. Data:FormatTimestamp(ts) .. "|r")
    else
        self.tsText:SetText(Tr("MAJ : |cffF59E0BJamais|r", "Updated: |cffF59E0BNever|r"))
    end
end

function UI:UpdateStatus(text, rightText, progress)
    if not self.statusLabel or not self.statusDot then
        return
    end
    self.statusLabel:SetText(text or "")

    if self.statusRightLabel then
        self.statusRightLabel:SetText(rightText ~= nil and rightText or (Scanner.statusRightText or ""))
    end

    local mode = Scanner.mode
    local isCountdown = (mode == "SNIPER" and (Scanner.waitingNextCycleUntil or 0) > 0)

    if mode == "SNIPER" and not isCountdown then
        self.statusDot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        self.statusLabel:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    elseif isCountdown or mode == "MATERIALS" or mode == "PAUSED" or mode == "FOCUS" then
        self.statusDot:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        self.statusLabel:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    else
        self.statusDot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        self.statusLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    end

    if self.statusProgress and self.statusBar then
        local prog = progress ~= nil and progress or (Scanner.progress or 0)
        if prog > 0 then
            local maxW = math.max(10, (self.statusBar:GetWidth() or (WINDOW_WIDTH - 20)) - 2)
            self.statusProgress:SetWidth(math.max(2, math.floor(maxW * prog)))
            if isCountdown or mode == "MATERIALS" or mode == "PAUSED" then
                self.statusProgress:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 0.85)
            else
                self.statusProgress:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.90)
            end
            self.statusProgress:Show()
        else
            self.statusProgress:Hide()
        end
    end
end

function UI:UpdateControls()
    if not self.isInitialized or not Core.db then
        return
    end

    -- MAJ Compos button (turns amber "HV Neutre" when at a Neutral Goblin AH to confirm faction prices are locked)
    if Scanner.mode == "MATERIALS" then
        self.scanBtn.label:SetText(Tr("Stop MAJ...", "Stop Scan..."))
        self.scanBtn:SetStyle(COLORS.amberFill, COLORS.dangerFill, COLORS.amber, COLORS.danger, COLORS.amber)
    elseif Core:IsNeutralAH() then
        self.scanBtn.label:SetText(Tr("HV Neutre", "Neutral AH"))
        self.scanBtn:SetStyle(COLORS.amberFill, COLORS.amberFill, COLORS.amber, COLORS.amber, COLORS.amber)
    else
        self.scanBtn.label:SetText(Tr("MAJ Compos", "Scan Mats"))
        self.scanBtn:SetStyle(COLORS.surface, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.text)
    end

    -- Start / Stop / Resume Sniper button
    if Scanner.mode == "SNIPER" then
        self.sniperBtn.label:SetText("Stop Sniper")
        self.sniperBtn:SetStyle(COLORS.dangerFill, COLORS.dangerFill, COLORS.danger, COLORS.danger, COLORS.danger)
    elseif Scanner.mode == "PAUSED" then
        self.sniperBtn.label:SetText(Tr("Reprendre Sniper", "Resume Sniper"))
        self.sniperBtn:SetStyle(COLORS.amberFill, COLORS.accentHover, COLORS.amber, COLORS.accent, COLORS.amber)
    else
        self.sniperBtn.label:SetText("Start Sniper")
        self.sniperBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
    end

    -- Sound toggle pill
    if Core.db.settings.soundEnabled then
        self.soundBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
    else
        self.soundBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
    end

    -- Auto-Pause toggle pill
    if Core.db.settings.pauseOnDeal then
        self.pauseBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
    else
        self.pauseBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
    end

    -- Loop toggle pill
    if self.loopBtn then
        if Core.db.settings.loopScan then
            self.loopBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            self.loopBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end

    -- Auto-Scan materials on AH open pill
    if self.autoScanBtn then
        if Core:IsNeutralAH() and Core.db.settings.autoScanMatsOnAH then
            self.autoScanBtn:SetStyle(COLORS.amberFill, COLORS.rowHover, COLORS.amber, COLORS.accent, COLORS.amber)
        elseif Core.db.settings.autoScanMatsOnAH then
            self.autoScanBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            self.autoScanBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end

    -- Auto-Open window on AH open pill
    if self.autoOpenBtn then
        if Core.db.settings.autoOpenOnAH ~= false then
            self.autoOpenBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            self.autoOpenBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end

    -- Arcane Salvager EV Mode pill (ALWAYS / AUTO / OFF)
    if self.salvagerModeBtn then
        local mode = Core:GetSalvagerEVMode()
        if mode == "ALWAYS" then
            self.salvagerModeBtn.label:SetText(Tr("Salv.: Toujours", "Salv: Always"))
            self.salvagerModeBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        elseif mode == "AUTO" then
            local active = Core:HasActiveSalvagerBuff()
            if active then
                self.salvagerModeBtn.label:SetText(Tr("Salv.: Auto (ON)", "Salv: Auto (ON)"))
                self.salvagerModeBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
            else
                self.salvagerModeBtn.label:SetText(Tr("Salv.: Auto (OFF)", "Salv: Auto (OFF)"))
                self.salvagerModeBtn:SetStyle(COLORS.amberFill, COLORS.rowHover, COLORS.amber, COLORS.accent, COLORS.amber)
            end
        else
            self.salvagerModeBtn.label:SetText(Tr("Salv.: Non (Base)", "Salv: Off (Base)"))
            self.salvagerModeBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end

    -- Snipe filter mode segmented buttons (ARMOR | WEAPONS | BOTH)
    if self.snipeFilterButtons then
        local mode = Core:GetSnipeFilterMode()
        for id, btn in pairs(self.snipeFilterButtons) do
            if id == mode then
                if id == "WEAPONS" then
                    btn:SetStyle(COLORS.amberFill, COLORS.amberFill, COLORS.amber, COLORS.amber, COLORS.amber)
                else
                    btn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
                end
            else
                btn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
            end
        end
    end

    -- Mousewheel buy checkbox & 3-way modifier selector
    if self.wheelCheck then
        self.wheelCheck:SetChecked(Core.db.settings.wheelBuyEnabled)
    end
    local activeMod = Core.db.settings.wheelBuyModifier or "CTRL"
    for modId, mBtn in pairs(self.wheelModButtons) do
        if modId == activeMod then
            if Core.db.settings.wheelBuyEnabled then
                mBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
            else
                mBtn:SetStyle(COLORS.rowHover, COLORS.rowHover, COLORS.muted, COLORS.accent, COLORS.text)
            end
        else
            mBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.dim)
        end
    end
end

function UI:AttachToAuctionFrame()
    if self.ahToggleBtn then
        return
    end

    local targetFrame = AuctionHouseFrame or AuctionFrame
    if not targetFrame then
        return
    end

    local btn = CreateFlatButton(targetFrame, 110, 21, "|cffA3E635Salvage|rSniper")
    if AuctionHouseFrame and targetFrame == AuctionHouseFrame then
        -- Modern AuctionHouseFrame (WoW Forever): NineSlice uses frameLevel ~500, so elevate above it
        btn:SetPoint("TOPRIGHT", targetFrame, "TOPRIGHT", -28, -2)
        btn:SetFrameLevel(math.max(targetFrame:GetFrameLevel() + 20, 520))
    else
        -- Legacy Classic Era AuctionFrame
        btn:SetPoint("TOPRIGHT", targetFrame, "TOPRIGHT", -28, -12)
        btn:SetFrameLevel(targetFrame:GetFrameLevel() + 15)
    end
    btn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)

    btn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("SalvageSniper", 0.64, 0.90, 0.21)
        GameTooltip:AddLine("Ouvrir ou fermer le Sniper de Désenchantement (/ss).", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end

    btn:SetScript("OnClick", function()
        UI:Toggle()
    end)

    self.ahToggleBtn = btn
end

function UI:OnAuctionHouseShow()
    self:UpdateTimestamp()
    self:RefreshConfigPanel()
    self:RefreshEssenceHintBox()
    self:UpdateControls()
    self:UpdateWheelFooter()
    self:UpdateBuySalvagerButton()
    if Selling then
        Selling:ScanBags()
    end
    self:UpdateSellControls()
    self:UpdateSellFooter()
    self:RefreshSellingList()
    if self.RefreshAntiBait then
        self:RefreshAntiBait()
    end

    -- Auto-open SalvageSniper when opening the Auction House
    if Core.db and Core.db.settings and Core.db.settings.autoOpenOnAH ~= false and self.mainFrame then
        if not self.mainFrame:IsShown() then
            local targetTab
            if self.activeTab == "SELLING" or self.activeTab == "ANTIBAIT" or self.activeTab == "DASHBOARD" then
                targetTab = self.activeTab
            else
                targetTab = "SNIPER"
            end
            self:UpdateMarginControl()
            self:UpdateMinProfitControl()
            self:UpdateStatsBadge()
            self:UpdateSalvagerTimer()
            self:RefreshFeed()
            self:SelectTab(targetTab)
            self.mainFrame:Show()
        end
    end
end

function UI:OnAuctionHouseClosed()
    self:UpdateControls()
    self:UpdateWheelFooter()
    self:UpdateBuySalvagerButton()
    self:UpdateSellControls()
    self:UpdateSellFooter()
    self:RefreshSellingList()
    if self.RefreshAntiBait then
        self:RefreshAntiBait()
    end
end

function UI:Toggle()
    Core:EnsureDB()
    if not self.isInitialized then
        self:Initialize()
    end
    self:AttachToAuctionFrame()
    if self.mainFrame:IsShown() then
        self.mainFrame:Hide()
    else
        -- Keep Ventes, Anti-Bait or Bilan tab if user was on it; otherwise Sniper HV at AH, Désenchantement away from AH
        local targetTab
        if self.activeTab == "SELLING" or self.activeTab == "ANTIBAIT" or self.activeTab == "DASHBOARD" then
            targetTab = self.activeTab
        else
            targetTab = Core:IsAHOpen() and "SNIPER" or "DISENCHANT"
        end
        if Core:IsAHOpen() and Scanner.mode == "IDLE" then
            Scanner:SetStatus(Tr("Prêt — Connecté à l'Hôtel des Ventes", "Ready — Connected to Auction House"))
        end
        self:UpdateTimestamp()
        self:UpdateMarginControl()
        self:UpdateMinProfitControl()
        self:UpdateStatsBadge()
        self:UpdateSalvagerTimer()
        self:RefreshConfigPanel()
        self:RefreshEssenceHintBox()
        self:UpdateControls()
        self:UpdateWheelFooter()
        self:RefreshFeed()
        self:SelectTab(targetTab)
        self.mainFrame:Show()
    end
end

