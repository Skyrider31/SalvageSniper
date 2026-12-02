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
    self:UpdateTimestamp()
    self:RefreshConfigPanel()
    self:RefreshEssenceHintBox()
    self:RefreshFeed()
    self:UpdateDEControls()
    self:UpdateDEStatus()
    self:UpdateDESessionCard()
    self:UpdateDEFooter()
    self:RefreshDisenchantList()
    self:UpdateSellControls()
    self:UpdateSellFooter()
    self:RefreshSellingList()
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
local ESSENCE_BODY_HEIGHT = 86
local FEED_ROW_HEIGHT = 30
local DE_ROW_HEIGHT = 32
local SELL_ROW_HEIGHT = 34

-- ============================================================================
-- Scaled Native Font Objects (inherits client localized font face + accents)
-- ============================================================================
local FONT_TITLE = "SalvageSniperFontTitle" -- 14px (titles & total gold)
local FONT_TEXT  = "SalvageSniperFontText"  -- 12px (rows, buttons, tabs)
local FONT_SUB   = "SalvageSniperFontSub"   -- 11px (headers, muted sub-lines)

local function InitScaledFonts()
    local function MakeFont(name, baseObj, size)
        local f = _G[name] or (CreateFont and CreateFont(name))
        if f and baseObj and f.CopyFontObject then
            f:CopyFontObject(baseObj)
            local path, _, flags = f:GetFont()
            if path and f.SetFont then
                f:SetFont(path, size, flags or "")
            end
        end
    end
    MakeFont(FONT_TITLE, GameFontNormal, 14)
    MakeFont(FONT_TEXT, GameFontHighlightSmall, 12)
    MakeFont(FONT_SUB, GameFontDisableSmall, 11)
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

-- ============================================================================
-- Main Window Construction
-- ============================================================================
function UI:Initialize()
    Core:EnsureDB()
    if self.isInitialized then
        return
    end
    self.isInitialized = true
    InitScaledFonts()

    local f = CreateFrame("Frame", "SalvageSniperFrame", UIParent, BACKDROP_TEMPLATE)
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
        Scanner:ClearWheelBindings()
        if Disenchant then Disenchant:ClearWheelBindings() end
        if Selling then Selling:ClearWheelBindings() end
        if UI.hintFrame and UI.hintFrame:IsShown() then
            UI.hintFrame:Hide()
        end
    end)

    f:Hide()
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
    self:BuildMinimapButton()
    self:BuildHintFrame()

    -- Sync initial state from SavedVariables
    self:ApplyConfigCollapsedState()
    self:ApplyEssenceCollapsedState()
    self:UpdateMarginControl()
    self:RefreshConfigPanel()
    self:RefreshEssenceHintBox()
    self:UpdateTimestamp()
    self:UpdateControls()
    self:UpdateWheelFooter()
    self:UpdateStatsBadge()
    self:UpdateSalvagerTimer()
    self:UpdateStatus(Scanner.statusText)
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

    -- Disenchant icon cleanly centered inside the minimap ring
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexture("Interface\\Icons\\INV_Enchant_Disenchant")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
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
    local timerBtn = CreateFlatButton(header, 126, 22, Tr("Salvateur --:--", "Salvager --:--"))
    timerBtn:SetPoint("LEFT", title, "RIGHT", 10, 0)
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
    helpBtn:SetPoint("RIGHT", closeBtn, "LEFT", -5, 0)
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
    local soundBtn = self:BindText(CreateFlatButton(header, 62, 22, "Son"), "Son", "Sound")
    soundBtn:SetPoint("RIGHT", helpBtn, "LEFT", -5, 0)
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
    local pauseBtn = CreateFlatButton(header, 88, 22, "Auto-Pause")
    pauseBtn:SetPoint("RIGHT", soundBtn, "LEFT", -5, 0)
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
    local loopBtn = self:BindText(CreateFlatButton(header, 66, 22, "Boucle"), "Boucle", "Loop")
    loopBtn:SetPoint("RIGHT", pauseBtn, "LEFT", -5, 0)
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
    local langBtn = CreateFlatButton(header, 34, 22, Core:GetLanguage())
    langBtn:SetPoint("RIGHT", loopBtn, "LEFT", -5, 0)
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
-- Top Tab Navigation Bar (Sniper HV | Désenchantement | Ventes)
-- ============================================================================
function UI:BuildTabBar(parent)
    local bar = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    bar:SetHeight(TAB_BAR_HEIGHT)
    bar:SetPoint("TOPLEFT", 0, -TITLE_BAR_HEIGHT)
    bar:SetPoint("TOPRIGHT", 0, -TITLE_BAR_HEIGHT)
    ApplyDarkBackdrop(bar, COLORS.bg, COLORS.border)
    self.tabBar = bar

    local tabDefs = {
        { id = "SNIPER",     label = "Sniper HV",       icon = "Interface\\Icons\\INV_Misc_Spyglass_02" },
        { id = "DISENCHANT", label = "Désenchantement", icon = "Interface\\Icons\\INV_Enchant_Disenchant" },
        { id = "SELLING",    label = "Ventes",          icon = "Interface\\Icons\\INV_Misc_Coin_01" },
    }

    local padX = 10
    local gap = 6
    local innerW = WINDOW_WIDTH - (padX * 2) - (gap * 2)
    local tabW = math.floor(innerW / 3)
    local btnH = TAB_BAR_HEIGHT - 8
    self.tabButtons = {}

    for idx, def in ipairs(tabDefs) do
        local btn = CreateFrame("Button", nil, bar, BACKDROP_TEMPLATE)
        btn:SetHeight(btnH)
        if idx == 1 then
            btn:SetPoint("LEFT", bar, "LEFT", padX, 0)
            btn:SetWidth(tabW)
        elseif idx == 2 then
            btn:SetPoint("LEFT", bar, "LEFT", padX + tabW + gap, 0)
            btn:SetWidth(tabW)
        else
            btn:SetPoint("LEFT", bar, "LEFT", padX + (tabW + gap) * 2, 0)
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
            deBtn.label:SetText(TrF("Désenchantement (%d)", "Disenchant (%d)", count))
        else
            deBtn.label:SetText(Tr("Désenchantement", "Disenchant"))
        end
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
    if tabId ~= "SNIPER" and tabId ~= "DISENCHANT" and tabId ~= "SELLING" then
        tabId = "SNIPER"
    end
    self.activeTab = tabId

    if self.sniperTabFrame then self.sniperTabFrame:Hide() end
    if self.deTabFrame then self.deTabFrame:Hide() end
    if self.sellTabFrame then self.sellTabFrame:Hide() end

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
    else
        -- SELLING tab
        Scanner:ClearWheelBindings()
        if Disenchant then Disenchant:ClearWheelBindings() end
        if self.sellTabFrame then self.sellTabFrame:Show() end
        if Selling then
            Selling:ScanBags()
            Selling:QueryOwnedAuctions()
            Selling:UpdateWheelBindings()
            -- If bags have 0 mats but player has active or sold AH auctions, show "En vente HV" automatically
            local bagUnits = Selling:GetFinancialSummary()
            local owned = Selling:GetOwnedSummary()
            if bagUnits == 0 and owned and ((owned.totalListings or 0) > 0 or (owned.soldCount or 0) > 0) then
                self.sellSubTab = "OWNED"
            end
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
-- Zone 1: Top Action Bar + Wheel Buy Strip + Status Strip (Sniper HV Tab)
-- ============================================================================
function UI:BuildActionBar(parent)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(94)
    bar:SetPoint("TOPLEFT", 10, -6)
    bar:SetPoint("TOPRIGHT", -10, -6)
    self.actionBar = bar

    -- Button: MAJ Compos
    local scanBtn = CreateFlatButton(bar, 128, 28, Tr("MAJ Compos", "Scan Mats"))
    scanBtn:SetPoint("TOPLEFT", 0, 0)
    scanBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetText(TrF("Scanner les %d composants", "Scan all %d materials", #Data.MATERIALS), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Récupère le prix unitaire minimum en achat immédiat à l'HV (poussières, éclats, essences inférieures & supérieures).", "Fetches the lowest AH buyout unit price for dusts, shards, lesser & greater essences."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end
    scanBtn:SetScript("OnClick", function()
        if Scanner.mode == "MATERIALS" then
            Scanner:StopAll(Tr("Scan composants annulé", "Material scan canceled"))
        else
            Scanner:StartMaterialScan()
        end
    end)
    self.scanBtn = scanBtn

    -- Timestamp badge (hoverable to inspect all material prices)
    local tsFrame = CreateFrame("Frame", nil, bar, BACKDROP_TEMPLATE)
    tsFrame:SetSize(196, 28)
    tsFrame:SetPoint("LEFT", scanBtn, "RIGHT", 6, 0)
    ApplyDarkBackdrop(tsFrame, COLORS.surfaceAlt, COLORS.border)
    tsFrame:EnableMouse(true)

    local tsText = tsFrame:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    tsText:SetPoint("LEFT", 8, 0)
    tsText:SetPoint("RIGHT", -8, 0)
    tsText:SetJustifyH("LEFT")
    tsText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.tsText = tsText

    tsFrame:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetText(TrF("Prix des %d composants (unitaire min.)", "Prices of %d materials (lowest unit)", #Data.MATERIALS), 0.64, 0.90, 0.21)
        if Core.db then
            for _, mat in ipairs(Data.MATERIALS) do
                local name = Data:GetMaterialDisplayName(mat.key)
                local entry = Core.db.prices[mat.key]
                local priceStr
                if entry and entry.price and entry.price > 0 then
                    priceStr = Data:FormatMoney(entry.price)
                    if entry.available == false then
                        priceStr = priceStr .. " |cffF59E0B*|r"
                    end
                else
                    priceStr = Tr("|cffEF4444Non scanné|r", "|cffEF4444Not scanned|r")
                end
                GameTooltip:AddDoubleLine(name, priceStr, 0.9, 0.9, 0.9, 1, 1, 1)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("Tapez /ss debug pour tout afficher dans le chat.", "Type /ss debug to print all prices in chat."), 0.55, 0.58, 0.64)
        GameTooltip:Show()
    end)
    tsFrame:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        GameTooltip:Hide()
    end)

    -- Button: Start / Stop Sniper
    local sniperBtn = CreateFlatButton(bar, 156, 28, "Start Sniper")
    sniperBtn:SetPoint("TOPRIGHT", 0, 0)
    sniperBtn:SetScript("OnClick", function()
        Scanner:ToggleSniper()
    end)
    self.sniperBtn = sniperBtn

    -- Row 2: Mousewheel Fast-Buy Strip (TSM / Forever Forge style)
    local wheelStrip = CreateFrame("Frame", nil, bar, BACKDROP_TEMPLATE)
    wheelStrip:SetHeight(26)
    wheelStrip:SetPoint("TOPLEFT", 0, -34)
    wheelStrip:SetPoint("TOPRIGHT", 0, -34)
    ApplyDarkBackdrop(wheelStrip, COLORS.surfaceAlt, COLORS.border)

    local wheelCheck = CreateMinimalCheckbox(wheelStrip, 15)
    wheelCheck:SetPoint("LEFT", 8, 0)
    self.wheelCheck = wheelCheck

    local wheelLabelBtn = CreateFrame("Button", nil, wheelStrip)
    wheelLabelBtn:SetHeight(22)
    wheelLabelBtn:SetWidth(156)
    wheelLabelBtn:SetPoint("LEFT", wheelCheck, "RIGHT", 6, 0)

    local wheelLabel = self:BindText(wheelLabelBtn:CreateFontString(nil, "OVERLAY", FONT_TEXT), "Achat à la molette", "Wheel Fast-Buy")
    wheelLabel:SetPoint("LEFT", 0, 0)
    wheelLabel:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self.wheelLabel = wheelLabel

    local function ToggleWheelBuy()
        Core.db.settings.wheelBuyEnabled = not Core.db.settings.wheelBuyEnabled
        if not Core.db.settings.wheelBuyEnabled then
            Scanner:ClearWheelBindings()
        else
            Scanner:UpdateWheelBindings()
        end
        UI:UpdateControls()
        UI:UpdateWheelFooter()
        UI:RefreshFeed()
    end

    wheelCheck:SetScript("OnClick", ToggleWheelBuy)
    wheelLabelBtn:SetScript("OnClick", ToggleWheelBuy)
    wheelLabelBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetText(Tr("Achat rapide à la molette", "Mousewheel Fast-Buy"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("1 cran de molette = 1 événement matériel = 1 appel PlaceBid sur le 1er objet disponible (meilleur profit).", "1 wheel notch = 1 hardware event = 1 PlaceBid call on the top available deal (highest profit)."), 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    wheelLabelBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    -- 4-way modifier selector: Libre (sans touche) / Survol / Ctrl / Shift
    local modDefs = {
        { id = "SHIFT",  fr = "Shift",  en = "Shift", width = 50, tipFr = "Shift + Molette (haut ou bas)", tipEn = "Shift + Scroll (up or down)" },
        { id = "CTRL",   fr = "Ctrl",   en = "Ctrl",  width = 46, tipFr = "Ctrl + Molette (ne gêne pas le zoom ni le scroll)", tipEn = "Ctrl + Scroll (keeps normal zoom and scrolling)" },
        { id = "NONE",   fr = "Survol", en = "Hover", width = 58, tipFr = "Aucune touche : actif uniquement lorsque la souris survole cette fenêtre", tipEn = "No key needed: active only while hovering this window" },
        { id = "DIRECT", fr = "Libre",  en = "Free",  width = 50, tipFr = "Aucune touche requise : la molette seule achète partout à l'écran tant que le Sniper est actif", tipEn = "No key needed: scrolling anywhere on screen buys while Sniper is active" },
    }

    self.wheelModButtons = {}
    local prevModBtn = nil
    for _, def in ipairs(modDefs) do
        local mBtn = self:BindText(CreateFlatButton(wheelStrip, def.width, 20, def.fr), def.fr, def.en)
        if not prevModBtn then
            mBtn:SetPoint("RIGHT", -6, 0)
        else
            mBtn:SetPoint("RIGHT", prevModBtn, "LEFT", -4, 0)
        end
        mBtn.modId = def.id
        mBtn.onEnterTooltip = function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(Tr("Modificateur molette : ", "Wheel modifier: ") .. Tr(def.fr, def.en), 0.64, 0.90, 0.21)
            GameTooltip:AddLine(Tr(def.tipFr, def.tipEn), 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end
        mBtn:SetScript("OnClick", function()
            Core.db.settings.wheelBuyModifier = def.id
            Scanner:UpdateWheelBindings()
            UI:UpdateControls()
            UI:UpdateWheelFooter()
            UI:RefreshFeed()
        end)
        self.wheelModButtons[def.id] = mBtn
        prevModBtn = mBtn
    end

    local modHint = self:BindText(wheelStrip:CreateFontString(nil, "OVERLAY", FONT_SUB), "Modif. :", "Mod:")
    modHint:SetPoint("RIGHT", prevModBtn, "LEFT", -6, 0)
    modHint:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

    -- Row 3: Status bar strip + thin progress bar + right counter
    local statusBar = CreateFrame("Frame", nil, bar, BACKDROP_TEMPLATE)
    statusBar:SetHeight(26)
    statusBar:SetPoint("BOTTOMLEFT", 0, 2)
    statusBar:SetPoint("BOTTOMRIGHT", 0, 2)
    ApplyDarkBackdrop(statusBar, COLORS.surface, COLORS.border)
    self.statusBar = statusBar

    local progFill = statusBar:CreateTexture(nil, "ARTWORK")
    progFill:SetHeight(2)
    progFill:SetPoint("BOTTOMLEFT", 1, 1)
    progFill:SetWidth(1)
    progFill:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.90)
    progFill:Hide()
    self.statusProgress = progFill

    local dot = statusBar:CreateTexture(nil, "OVERLAY")
    dot:SetSize(7, 7)
    dot:SetPoint("LEFT", 8, 1)
    dot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self.statusDot = dot

    local statusRight = statusBar:CreateFontString(nil, "OVERLAY", FONT_SUB)
    statusRight:SetPoint("RIGHT", -8, 1)
    statusRight:SetWidth(104)
    statusRight:SetJustifyH("RIGHT")
    statusRight:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    statusRight:SetText("")
    self.statusRightLabel = statusRight

    local statusLabel = statusBar:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    statusLabel:SetPoint("LEFT", dot, "RIGHT", 7, 1)
    statusLabel:SetPoint("RIGHT", statusRight, "LEFT", -6, 0)
    statusLabel:SetJustifyH("LEFT")
    if statusLabel.SetWordWrap then
        statusLabel:SetWordWrap(false)
    end
    statusLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.statusLabel = statusLabel
end

-- ============================================================================
-- Zone 2: Collapsible Bracket Configuration Panel + Global Margin Stepper
-- ============================================================================
function UI:BuildConfigPanel(parent)
    local container = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    container:SetPoint("TOPLEFT", self.actionBar, "BOTTOMLEFT", 0, -4)
    container:SetPoint("TOPRIGHT", self.actionBar, "BOTTOMRIGHT", 0, -4)
    container:SetHeight(24 + CONFIG_BODY_HEIGHT)
    ApplyDarkBackdrop(container, COLORS.surface, COLORS.border)
    self.configContainer = container

    -- Collapsible Header Button (left side; stops before the global margin widget)
    local toggleHeader = CreateFrame("Button", nil, container)
    toggleHeader:SetHeight(24)
    toggleHeader:SetPoint("TOPLEFT", 0, 0)
    toggleHeader:SetPoint("TOPRIGHT", -176, 0)

    local chevron = toggleHeader:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    chevron:SetPoint("LEFT", 8, 0)
    chevron:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    self.configChevron = chevron

    local headerTitle = self:BindText(toggleHeader:CreateFontString(nil, "OVERLAY", FONT_TEXT), "Configuration des tranches d'ilvl", "ilvl Bracket Configuration")
    headerTitle:SetPoint("LEFT", chevron, "RIGHT", 6, 0)
    headerTitle:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)

    local activeSummary = toggleHeader:CreateFontString(nil, "OVERLAY", FONT_SUB)
    activeSummary:SetPoint("LEFT", headerTitle, "RIGHT", 8, 0)
    activeSummary:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.configSummary = activeSummary

    toggleHeader:SetScript("OnClick", function()
        Core.db.settings.configCollapsed = not Core.db.settings.configCollapsed
        UI:ApplyConfigCollapsedState()
    end)

    -- Global Margin Stepper Widget: Marge : [-] [ 20 % ] [+]
    -- Scrollable by 5% steps (0%..80%) + clickable - / + buttons
    local marginWidget = CreateFrame("Frame", nil, container)
    marginWidget:SetSize(168, 20)
    marginWidget:SetPoint("TOPRIGHT", -6, -2)
    marginWidget:EnableMouse(true)
    marginWidget:EnableMouseWheel(true)
    self.marginWidget = marginWidget

    local function ShowMarginTooltip(owner)
        GameTooltip:SetOwner(owner, "ANCHOR_TOP")
        GameTooltip:SetText(TrF("Marge globale (%d %%)", "Global Margin (%d%%)", Core:GetGlobalMargin()), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Molette de la souris ou +/- pour ajuster la marge par crans de 5 %.", "Mousewheel or +/- to adjust margin in 5% steps."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(Tr("Plage : 0 % à 80 % — appliquée immédiatement à toutes les tranches.", "Range: 0% to 80% — applied immediately to all brackets."), 0.6, 0.63, 0.68, true)
        GameTooltip:Show()
    end

    marginWidget:SetScript("OnMouseWheel", function(_, delta)
        if delta > 0 then
            Core:AdjustGlobalMargin(1)
        elseif delta < 0 then
            Core:AdjustGlobalMargin(-1)
        end
        if GameTooltip:IsOwned(marginWidget) or GameTooltip:IsOwned(UI.marginValueBox) then
            ShowMarginTooltip(UI.marginValueBox or marginWidget)
        end
    end)

    local plusBtn = CreateFlatButton(marginWidget, 20, 20, "+")
    plusBtn:SetPoint("RIGHT", 0, 0)
    plusBtn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    plusBtn:EnableMouseWheel(true)
    plusBtn:SetScript("OnClick", function()
        Core:AdjustGlobalMargin(1)
    end)
    plusBtn:SetScript("OnMouseWheel", function(_, delta)
        Core:AdjustGlobalMargin(delta > 0 and 1 or -1)
    end)
    plusBtn.onEnterTooltip = ShowMarginTooltip
    self.marginPlusBtn = plusBtn

    local valueBox = CreateFrame("Frame", nil, marginWidget, BACKDROP_TEMPLATE)
    valueBox:SetSize(50, 20)
    valueBox:SetPoint("RIGHT", plusBtn, "LEFT", -3, 0)
    ApplyDarkBackdrop(valueBox, COLORS.bg, COLORS.border)
    valueBox:EnableMouse(true)
    valueBox:EnableMouseWheel(true)

    local valueText = valueBox:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    valueText:SetPoint("CENTER", 0, 0)
    valueText:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    valueText:SetText("20 %")
    self.marginValueBox = valueBox
    self.marginValueText = valueText

    valueBox:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        ShowMarginTooltip(self)
    end)
    valueBox:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        GameTooltip:Hide()
    end)
    valueBox:SetScript("OnMouseWheel", function(self, delta)
        Core:AdjustGlobalMargin(delta > 0 and 1 or -1)
        ShowMarginTooltip(self)
    end)

    local minusBtn = CreateFlatButton(marginWidget, 20, 20, "-")
    minusBtn:SetPoint("RIGHT", valueBox, "LEFT", -3, 0)
    minusBtn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    minusBtn:EnableMouseWheel(true)
    minusBtn:SetScript("OnClick", function()
        Core:AdjustGlobalMargin(-1)
    end)
    minusBtn:SetScript("OnMouseWheel", function(_, delta)
        Core:AdjustGlobalMargin(delta > 0 and 1 or -1)
    end)
    minusBtn.onEnterTooltip = ShowMarginTooltip
    self.marginMinusBtn = minusBtn

    local marginLabel = self:BindText(marginWidget:CreateFontString(nil, "OVERLAY", FONT_SUB), "Marge :", "Margin:")
    marginLabel:SetPoint("RIGHT", minusBtn, "LEFT", -5, 0)
    marginLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    -- Divider line below header
    local divider = container:CreateTexture(nil, "ARTWORK")
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", 1, -24)
    divider:SetPoint("TOPRIGHT", -1, -24)
    divider:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
    self.configDivider = divider

    -- Body holding 4 clean column headers + 8 bracket rows
    local body = CreateFrame("Frame", nil, container)
    body:SetPoint("TOPLEFT", 4, -26)
    body:SetPoint("BOTTOMRIGHT", -4, 4)
    self.configBody = body

    local colY = -2
    local function AddColHeader(fr, en, x, width, align)
        local fs = UI:BindText(body:CreateFontString(nil, "OVERLAY", FONT_SUB), fr, en)
        fs:SetPoint("TOPLEFT", x, colY)
        fs:SetWidth(width)
        fs:SetJustifyH(align or "LEFT")
        fs:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    end

    AddColHeader("Actif", "On", 6, 44, "CENTER")
    AddColHeader("Tranche ilvl (Niv.)", "ilvl Bracket (Lvl)", 58, 224, "LEFT")

    -- EV (-5% HV/AH) column header with RNG & batch-size tooltip
    local evColHover = CreateFrame("Frame", nil, body)
    evColHover:SetPoint("TOPLEFT", 290, colY)
    evColHover:SetSize(150, 16)
    evColHover:EnableMouse(true)

    local evColFs = UI:BindText(evColHover:CreateFontString(nil, "OVERLAY", FONT_SUB), "EV (-5% HV)", "EV (-5% AH)")
    evColFs:SetAllPoints()
    evColFs:SetJustifyH("RIGHT")
    evColFs:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

    evColHover:SetScript("OnEnter", function(self)
        evColFs:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("EV (-5% HV)", "EV (-5% AH)"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(
            Tr(
                "Moyenne statistique basée sur le RNG (avec bonus Salvateur +50 %). Travaillez par lots de 100+ objets (niv. 41-50) ou 200+ (niv. 51-60) pour lisser la variance.",
                "Statistical average based on RNG (with +50% Salvager bonus). Work in batches of 100+ items (lvl 41-50) or 200+ (lvl 51-60) to smooth out variance."
            ),
            0.85, 0.87, 0.90, true
        )
        GameTooltip:Show()
    end)
    evColHover:SetScript("OnLeave", function()
        evColFs:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        GameTooltip:Hide()
    end)

    AddColHeader("Achat max", "Max Buyout", 448, 154, "RIGHT")

    -- 8 Bracket Rows (4 simplified columns)
    self.configRows = {}
    for idx, bracket in ipairs(Data.BRACKETS) do
        local row = CreateFrame("Frame", nil, body)
        row:SetHeight(22)
        row:SetPoint("TOPLEFT", 0, -20 - ((idx - 1) * 22))
        row:SetPoint("TOPRIGHT", 0, -20 - ((idx - 1) * 22))

        if idx % 2 == 0 then
            local stripe = row:CreateTexture(nil, "BACKGROUND")
            stripe:SetAllPoints()
            stripe:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.55)
        end

        -- Checkbox
        local cb = CreateMinimalCheckbox(row, 15)
        cb:SetPoint("LEFT", 20, 0)
        cb:SetScript("OnClick", function()
            local cfg = Core:GetBracketConfig(bracket.id)
            if cfg then
                cfg.enabled = not cfg.enabled
                UI:RefreshConfigPanel()
            end
        end)

        -- Full-width hover zone for EV formula breakdown tooltip
        local infoHover = CreateFrame("Frame", nil, row)
        infoHover:SetPoint("LEFT", 58, 0)
        infoHover:SetSize(546, 21)
        infoHover:EnableMouse(true)

        local label = infoHover:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        label:SetPoint("LEFT", 0, 0)
        label:SetWidth(224)
        label:SetJustifyH("LEFT")

        local evText = infoHover:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        evText:SetPoint("LEFT", 232, 0)
        evText:SetWidth(150)
        evText:SetJustifyH("RIGHT")

        local maxText = infoHover:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        maxText:SetPoint("LEFT", 390, 0)
        maxText:SetWidth(154)
        maxText:SetJustifyH("RIGHT")

        infoHover:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(string.format("Tranche ilvl %s (niv. %d-%d)", bracket.label, bracket.minReqLevel, bracket.maxReqLevel), 0.64, 0.90, 0.21)
            GameTooltip:AddLine("Formule Arcane Salvager (-5% taxe HV) :", 0.75, 0.78, 0.82)
            for _, comp in ipairs(bracket.components) do
                local matName = Data:GetMaterialDisplayName(comp.key)
                local unitP, usedConv = Data:GetEffectiveMaterialPrice(comp.key, Core.db and Core.db.prices)
                local rightStr
                if unitP then
                    rightStr = Data:FormatMoney(unitP * comp.coeff)
                    if usedConv then
                        rightStr = rightStr .. " |cffA3E635(3xInf)|r"
                    end
                else
                    rightStr = "|cffEF4444Manquant|r"
                end
                GameTooltip:AddDoubleLine(
                    string.format("  %.3gx %s", comp.coeff, matName),
                    rightStr,
                    0.9, 0.9, 0.9, 1, 1, 1
                )
            end
            local ev, maxB = Core:GetBracketMetrics(bracket.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("EV nette (x0.95)", Data:FormatMoney(ev), 0.64, 0.90, 0.21, 1, 1, 1)
            GameTooltip:AddDoubleLine(string.format("Achat max (-%d%%)", Core:GetGlobalMargin()), Data:FormatMoney(maxB), 0.9, 0.9, 0.9, 1, 1, 1)
            GameTooltip:Show()
        end)
        infoHover:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)

        self.configRows[bracket.id] = {
            bracket = bracket,
            checkbox = cb,
            label = label,
            evText = evText,
            maxText = maxText,
        }
    end
end

function UI:UpdateMarginControl()
    if not self.marginValueText then
        return
    end
    local margin = Core:GetGlobalMargin()
    self.marginValueText:SetText(string.format("%d %%", margin))

    if self.marginMinusBtn then
        if margin <= Data.GLOBAL_MARGIN_MIN then
            self.marginMinusBtn:SetStyle(COLORS.bg, COLORS.bg, COLORS.border, COLORS.border, COLORS.dim)
        else
            self.marginMinusBtn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
        end
    end
    if self.marginPlusBtn then
        if margin >= Data.GLOBAL_MARGIN_MAX then
            self.marginPlusBtn:SetStyle(COLORS.bg, COLORS.bg, COLORS.border, COLORS.border, COLORS.dim)
        else
            self.marginPlusBtn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
        end
    end
end

function UI:ApplyConfigCollapsedState()
    if not self.configContainer or not Core.db then
        return
    end
    local collapsed = Core.db.settings.configCollapsed
    if collapsed then
        self.configBody:Hide()
        self.configDivider:Hide()
        self.configContainer:SetHeight(24)
        self.configChevron:SetText(">")
    else
        self.configBody:Show()
        self.configDivider:Show()
        self.configContainer:SetHeight(24 + CONFIG_BODY_HEIGHT)
        self.configChevron:SetText("v")
    end

    -- Re-layout feed rows because the feed viewport height changes
    if self.feedListArea then
        self:LayoutFeedRows()
        self:RefreshFeed()
    end
end

function UI:RefreshConfigPanel()
    if not self.isInitialized or not Core.db then
        return
    end

    local activeCount = 0
    for _, bracket in ipairs(Data.BRACKETS) do
        local row = self.configRows[bracket.id]
        local cfg = Core:GetBracketConfig(bracket.id)
        if row and cfg then
            if cfg.enabled then
                activeCount = activeCount + 1
            end
            row.checkbox:SetChecked(cfg.enabled)

            if cfg.enabled then
                row.label:SetText(TrF("|cffF3F4F6ilvl %s|r |cff9CA3AF(niv.%d-%d)|r", "|cffF3F4F6ilvl %s|r |cff9CA3AF(lvl %d-%d)|r", bracket.label, bracket.minReqLevel, bracket.maxReqLevel))
            else
                row.label:SetText(TrF("|cff6B7280ilvl %s (niv.%d-%d)|r", "|cff6B7280ilvl %s (lvl %d-%d)|r", bracket.label, bracket.minReqLevel, bracket.maxReqLevel))
            end

            local ev, maxBuyout, _, isComplete = Core:GetBracketMetrics(bracket.id)
            local evStr = Data:FormatMoney(ev)
            if ev and not isComplete then
                evStr = evStr .. " |cffF59E0B*|r"
            end
            row.evText:SetText(evStr)
            row.maxText:SetText(Data:FormatMoney(maxBuyout))
        end
    end

    if self.configSummary then
        self.configSummary:SetText(string.format("(%d/%d)", activeCount, #Data.BRACKETS))
    end
end

-- ============================================================================
-- Hint Box: Essence Arbitrage (Conversion Essences)
-- ============================================================================
function UI:BuildEssenceHintBox(parent, anchorFrame)
    local anchor = anchorFrame or self.sellSettingsBar or self.configContainer
    local container = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    container:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
    container:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -6)
    container:SetHeight(22 + ESSENCE_BODY_HEIGHT)
    ApplyDarkBackdrop(container, COLORS.surface, COLORS.border)
    self.essenceContainer = container

    -- Collapsible header
    local toggleHeader = CreateFrame("Button", nil, container)
    toggleHeader:SetHeight(22)
    toggleHeader:SetPoint("TOPLEFT", 0, 0)
    toggleHeader:SetPoint("TOPRIGHT", 0, 0)

    local chevron = toggleHeader:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    chevron:SetPoint("LEFT", 8, 0)
    chevron:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    self.essenceChevron = chevron

    local headerTitle = self:BindText(toggleHeader:CreateFontString(nil, "OVERLAY", FONT_TEXT), "Conversion Essences", "Essence Arbitrage")
    headerTitle:SetPoint("LEFT", chevron, "RIGHT", 6, 0)
    headerTitle:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)

    local summary = toggleHeader:CreateFontString(nil, "OVERLAY", FONT_SUB)
    summary:SetPoint("RIGHT", -8, 0)
    summary:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.essenceSummary = summary

    toggleHeader:SetScript("OnClick", function()
        Core.db.settings.essenceCollapsed = not Core.db.settings.essenceCollapsed
        UI:ApplyEssenceCollapsedState()
    end)

    local divider = container:CreateTexture(nil, "ARTWORK")
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", 1, -22)
    divider:SetPoint("TOPRIGHT", -1, -22)
    divider:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
    self.essenceDivider = divider

    local body = CreateFrame("Frame", nil, container)
    body:SetPoint("TOPLEFT", 4, -25)
    body:SetPoint("BOTTOMRIGHT", -4, 3)
    self.essenceBody = body

    self.essenceRows = {}
    for idx, pair in ipairs(Data.ESSENCE_PAIRS) do
        local row = CreateFrame("Frame", nil, body)
        row:SetHeight(20)
        row:SetPoint("TOPLEFT", 0, -((idx - 1) * 20))
        row:SetPoint("TOPRIGHT", 0, -((idx - 1) * 20))
        row:EnableMouse(true)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        local isAlt = (idx % 2 == 0)
        if isAlt then
            bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.50)
        else
            bg:SetColorTexture(0, 0, 0, 0)
        end
        row.bg = bg
        row.isAlt = isAlt
        row.pair = pair
        row.arbitrage = nil

        local tierText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        tierText:SetPoint("LEFT", 6, 0)
        tierText:SetWidth(88)
        tierText:SetJustifyH("LEFT")
        tierText:SetText(pair.label .. " :")
        tierText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
        row.tierText = tierText

        local actionText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        actionText:SetPoint("LEFT", tierText, "RIGHT", 6, 0)
        actionText:SetWidth(310)
        actionText:SetJustifyH("LEFT")
        row.actionText = actionText

        local gainText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
        gainText:SetPoint("RIGHT", -6, 0)
        gainText:SetWidth(186)
        gainText:SetJustifyH("RIGHT")
        row.gainText = gainText

        row:SetScript("OnEnter", function(self)
            self.bg:SetColorTexture(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], COLORS.rowHover[4])
            local arb = self.arbitrage
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Arbitrage Essence : " .. pair.label, 0.64, 0.90, 0.21)

            local greaterName = Data:GetMaterialDisplayName(pair.greaterKey)
            local lesserName = Data:GetMaterialDisplayName(pair.lesserKey)
            GameTooltip:AddDoubleLine(greaterName .. " (1x) :", Data:FormatMoney(arb and arb.greaterPrice), 0.9, 0.9, 0.9, 1, 1, 1)
            GameTooltip:AddDoubleLine(lesserName .. " (1x) :", Data:FormatMoney(arb and arb.lesserPrice), 0.9, 0.9, 0.9, 1, 1, 1)
            GameTooltip:AddDoubleLine("3 x " .. lesserName .. " :", Data:FormatMoney(arb and arb.threeLesser), 0.9, 0.9, 0.9, 1, 1, 1)

            GameTooltip:AddLine(" ")
            if arb and (arb.action == "COMBINE" or arb.action == "SPLIT") then
                GameTooltip:AddDoubleLine("Recommandation :", "|cffA3E635" .. arb.recommendation .. "|r", 0.75, 0.78, 0.82, 1, 1, 1)
                GameTooltip:AddDoubleLine(
                    "Gain net / Sup (-5% HV) :",
                    string.format("%s |cffA3E635(+%.0f%%)|r", Data:FormatMoney(arb.netGain, true), arb.gainPct),
                    0.75, 0.78, 0.82, 1, 1, 1
                )
            elseif arb and arb.action == "EQUAL" then
                GameTooltip:AddDoubleLine("Recommandation :", "|cff9CA3AFÉquivalent (écart < 2%)|r", 0.75, 0.78, 0.82, 1, 1, 1)
            else
                GameTooltip:AddLine("Lancez « MAJ Compos » pour comparer Inférieure et Supérieure.", 0.65, 0.68, 0.73, true)
            end

            if arb and arb.effectiveGreater then
                GameTooltip:AddDoubleLine("Valeur EV optimale (Sup) :", Data:FormatMoney(arb.effectiveGreater), 0.60, 0.64, 0.70, 0.9, 0.9, 0.9)
            end
            GameTooltip:Show()
        end)

        row:SetScript("OnLeave", function(self)
            if self.isAlt then
                self.bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.50)
            else
                self.bg:SetColorTexture(0, 0, 0, 0)
            end
            GameTooltip:Hide()
        end)

        self.essenceRows[pair.id] = row
    end
end

function UI:ApplyEssenceCollapsedState()
    if not self.essenceContainer or not Core.db then
        return
    end
    local collapsed = Core.db.settings.essenceCollapsed
    if collapsed then
        self.essenceBody:Hide()
        self.essenceDivider:Hide()
        self.essenceContainer:SetHeight(22)
        self.essenceChevron:SetText(">")
    else
        self.essenceBody:Show()
        self.essenceDivider:Show()
        self.essenceContainer:SetHeight(22 + ESSENCE_BODY_HEIGHT)
        self.essenceChevron:SetText("v")
    end

    if self.sellListPanel then
        self:RefreshSellingList()
    end
end

function UI:RefreshEssenceHintBox()
    if not self.isInitialized or not Core.db then
        return
    end

    local profitableCount = 0
    local scannedCount = 0

    for _, pair in ipairs(Data.ESSENCE_PAIRS) do
        local row = self.essenceRows[pair.id]
        if row then
            row.tierText:SetText(Data:GetEssencePairLabel(pair) .. " :")
            local arb = Data:CalculateEssenceArbitrage(pair, Core.db.prices)
            row.arbitrage = arb

            if arb.action == "COMBINE" or arb.action == "SPLIT" then
                profitableCount = profitableCount + 1
                scannedCount = scannedCount + 1
                row.tierText:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
                row.actionText:SetText("|cffA3E635" .. arb.recommendation .. "|r")
                row.gainText:SetText(string.format(
                    "|cffA3E635%s|r |cff86EFAC(+%.0f%%)|r",
                    Data:FormatMoney(arb.netGain, true),
                    arb.gainPct
                ))
            elseif arb.action == "EQUAL" then
                scannedCount = scannedCount + 1
                row.tierText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
                row.actionText:SetText(Tr("|cff6B7280Équivalent|r", "|cff6B7280Equal|r"))
                row.gainText:SetText("")
            else
                row.tierText:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
                row.actionText:SetText(Tr("|cff6B7280Non scanné|r", "|cff6B7280Not scanned|r"))
                row.gainText:SetText("")
            end
        end
    end

    if self.essenceSummary then
        if profitableCount > 0 then
            self.essenceSummary:SetText(TrF(
                "|cffA3E635%d arbitrage%s rentable%s|r",
                "|cffA3E635%d profitable arbitrage%s|r",
                profitableCount,
                profitableCount > 1 and "s" or "",
                profitableCount > 1 and "s" or ""
            ))
        elseif scannedCount > 0 then
            self.essenceSummary:SetText(Tr("|cff6B7280Équivalent|r", "|cff6B7280Equal|r"))
        else
            self.essenceSummary:SetText(Tr("|cff6B7280En attente MAJ|r", "|cff6B7280Waiting for scan|r"))
        end
    end
end

-- ============================================================================
-- Bottom Wheel Mode Reminder Strip
-- ============================================================================
function UI:BuildWheelFooter(parent)
    local footer = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    footer:SetHeight(22)
    footer:SetPoint("BOTTOMLEFT", 10, 8)
    footer:SetPoint("BOTTOMRIGHT", -10, 8)
    ApplyDarkBackdrop(footer, COLORS.surface, COLORS.border)

    local dot = footer:CreateTexture(nil, "OVERLAY")
    dot:SetSize(6, 6)
    dot:SetPoint("LEFT", 8, 0)
    dot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    footer.dot = dot

    local text = footer:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    text:SetPoint("LEFT", dot, "RIGHT", 6, 0)
    text:SetPoint("RIGHT", -8, 0)
    text:SetJustifyH("LEFT")
    footer.text = text

    footer:Hide()
    self.wheelFooter = footer
end

function UI:UpdateWheelFooter()
    if not self.wheelFooter or not self.feedPanel or not Core.db then
        return
    end

    local enabled = Core.db.settings.wheelBuyEnabled
    local mod = Core.db.settings.wheelBuyModifier or "CTRL"

    if not enabled then
        self.wheelFooter:Hide()
        self.feedPanel:ClearAllPoints()
        self.feedPanel:SetPoint("TOPLEFT", self.configContainer, "BOTTOMLEFT", 0, -6)
        self.feedPanel:SetPoint("BOTTOMRIGHT", self.sniperTabFrame, "BOTTOMRIGHT", -10, 10)
        self:LayoutFeedRows()
        return
    end

    self.wheelFooter:Show()
    self.feedPanel:ClearAllPoints()
    self.feedPanel:SetPoint("TOPLEFT", self.configContainer, "BOTTOMLEFT", 0, -6)
    self.feedPanel:SetPoint("BOTTOMRIGHT", self.wheelFooter, "TOPRIGHT", 0, 6)
    self:LayoutFeedRows()

    local modText = "Ctrl + Scroll"
    if mod == "SHIFT" then
        modText = "Shift + Scroll"
    elseif mod == "NONE" then
        modText = Tr("Scroll (survol)", "Scroll (hover)")
    elseif mod == "DIRECT" then
        modText = Tr("Scroll libre (sans touche)", "Free scroll (no key)")
    end

    if Scanner.wheelBindingsActive then
        ApplyDarkBackdrop(self.wheelFooter, COLORS.accentFill, COLORS.accent)
        self.wheelFooter.dot:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        self.wheelFooter.text:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        self.wheelFooter.text:SetText(Tr("Molette active : ", "Wheel active: ") .. modText .. Tr(" pour acheter le 1er item", " to buy the top deal"))
    elseif InCombatLockdown and InCombatLockdown() then
        ApplyDarkBackdrop(self.wheelFooter, COLORS.surface, COLORS.danger)
        self.wheelFooter.dot:SetColorTexture(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
        self.wheelFooter.text:SetTextColor(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
        self.wheelFooter.text:SetText(Tr("Molette suspendue en combat", "Wheel suspended in combat"))
    elseif Scanner:IsWheelModeEligible() and mod == "NONE" then
        ApplyDarkBackdrop(self.wheelFooter, COLORS.amberFill, COLORS.amber)
        self.wheelFooter.dot:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        self.wheelFooter.text:SetTextColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        self.wheelFooter.text:SetText(Tr("Molette prête : survolez cette fenêtre + Scroll pour acheter le 1er item", "Wheel ready: hover this window + Scroll to buy the top deal"))
    else
        ApplyDarkBackdrop(self.wheelFooter, COLORS.surface, COLORS.border)
        self.wheelFooter.dot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        self.wheelFooter.text:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
        self.wheelFooter.text:SetText(Tr("Molette en veille (", "Wheel standby (") .. modText .. Tr(") — démarrez le Sniper à l'HV", ") — start Sniper at AH"))
    end
end

-- ============================================================================
-- Zone 3: Sniper Feed (Scrollable Results + 1-Click Buy)
-- ============================================================================
function UI:BuildFeedPanel(parent)
    local panel = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    panel:SetPoint("TOPLEFT", self.configContainer, "BOTTOMLEFT", 0, -6)
    panel:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, 10)
    ApplyDarkBackdrop(panel, COLORS.surface, COLORS.border)
    self.feedPanel = panel

    -- Feed header
    local header = CreateFrame("Frame", nil, panel)
    header:SetHeight(24)
    header:SetPoint("TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", 0, 0)

    local feedTitle = header:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    feedTitle:SetPoint("LEFT", 8, 0)
    feedTitle:SetText("Bonnes affaires (0)")
    feedTitle:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self.feedTitle = feedTitle

    local clearBtn = self:BindText(CreateFlatButton(header, 52, 18, "Vider"), "Vider", "Clear")
    clearBtn:SetPoint("RIGHT", -6, 0)
    clearBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
    clearBtn:SetScript("OnClick", function()
        Scanner:ClearDeals()
    end)

    -- Purchase Tracker Badge (Session count + estimated profit, hover for full breakdown, right-click to reset)
    local statsBadge = CreateFrame("Button", nil, header, BACKDROP_TEMPLATE)
    statsBadge:SetHeight(18)
    statsBadge:SetWidth(220)
    statsBadge:SetPoint("RIGHT", clearBtn, "LEFT", -6, 0)
    ApplyDarkBackdrop(statsBadge, COLORS.bg, COLORS.border)
    statsBadge:RegisterForClicks("RightButtonUp")

    local statsText = statsBadge:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    statsText:SetPoint("LEFT", 7, 0)
    statsText:SetPoint("RIGHT", -7, 0)
    statsText:SetJustifyH("CENTER")
    statsText:SetText(Tr("Achetés : 0", "Bought: 0"))
    statsText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.statsBadge = statsBadge
    self.statsBadgeText = statsText

    local function ShowStatsTooltip(owner)
        GameTooltip:SetOwner(owner, "ANCHOR_TOP")
        GameTooltip:SetText(Tr("Suivi des achats (SalvageSniper)", "Purchase Tracker (SalvageSniper)"), 0.64, 0.90, 0.21)

        local s = Core.sessionStats
        GameTooltip:AddLine(Tr("Session actuelle :", "Current session:"), 0.95, 0.96, 0.97)
        GameTooltip:AddDoubleLine(Tr("  Objets achetés :", "  Items bought:"), tostring(s.count), 0.75, 0.78, 0.82, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("  Total dépensé :", "  Total spent:"), Data:FormatMoney(s.spent), 0.75, 0.78, 0.82, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("  Valeur DE estimée :", "  Est. DE value:"), Data:FormatMoney(s.evTotal), 0.75, 0.78, 0.82, 1, 1, 1)
        local roiStr = (s.spent > 0) and string.format(" (+%.0f%%)", (s.profit / s.spent) * 100) or ""
        GameTooltip:AddDoubleLine(
            Tr("  Profit estimé :", "  Est. profit:"),
            string.format("|cffA3E635%s%s|r", Data:FormatMoney(s.profit, true), roiStr),
            0.64, 0.90, 0.21, 1, 1, 1
        )

        -- Per-bracket breakdown for this session
        local hasBracketStats = false
        for _, bracket in ipairs(Data.BRACKETS) do
            local bs = s.byBracket[bracket.id]
            if bs and bs.count > 0 then
                if not hasBracketStats then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine(Tr("Par tranche (session) :", "By bracket (session):"), 0.80, 0.83, 0.88)
                    hasBracketStats = true
                end
                GameTooltip:AddDoubleLine(
                    string.format("  ilvl %s :", bracket.label),
                    string.format("%dx  (%s)", bs.count, Data:FormatMoney(bs.profit, true)),
                    0.75, 0.78, 0.82, 0.95, 0.96, 0.97
                )
            end
        end

        -- Recent purchases (up to 5)
        if #s.recent > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(Tr("Derniers achats :", "Recent purchases:"), 0.80, 0.83, 0.88)
            local maxRecent = math.min(5, #s.recent)
            for i = 1, maxRecent do
                local rec = s.recent[i]
                GameTooltip:AddDoubleLine(
                    "  " .. (rec.itemLink or rec.itemName),
                    string.format("%s |cffA3E635(%s)|r", Data:FormatMoney(rec.buyoutPrice), Data:FormatMoney(rec.estimatedProfit, true)),
                    0.9, 0.9, 0.9, 1, 1, 1
                )
            end
        end

        -- Persistent all-time totals
        if Core.db and Core.db.stats then
            local t = Core.db.stats
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(Tr("Cumul total (toutes sessions) :", "All-time totals:"), 0.80, 0.83, 0.88)
            GameTooltip:AddDoubleLine(
                TrF("  %d objet%s", "  %d item%s", t.count or 0, (t.count or 0) > 1 and "s" or ""),
                TrF("Dépensé %s | Profit |cffA3E635%s|r", "Spent %s | Profit |cffA3E635%s|r", Data:FormatMoney(t.spent or 0), Data:FormatMoney(t.profit or 0, true)),
                0.75, 0.78, 0.82, 1, 1, 1
            )
        end

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("Clic droit : réinitialiser la session  |  Shift + Clic droit : tout réinitialiser", "Right-click: reset session  |  Shift + Right-click: reset all-time"), 0.52, 0.56, 0.62)
        GameTooltip:Show()
    end

    statsBadge:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        ShowStatsTooltip(self)
    end)
    statsBadge:SetScript("OnLeave", function(self)
        local count = Core.sessionStats and Core.sessionStats.count or 0
        if count > 0 then
            self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.55)
        else
            self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        end
        GameTooltip:Hide()
    end)
    statsBadge:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            local resetAll = (IsShiftKeyDown and IsShiftKeyDown()) and true or false
            Core:ResetStats(resetAll)
            if GameTooltip:IsOwned(self) then
                ShowStatsTooltip(self)
            end
        end
    end)

    local div1 = panel:CreateTexture(nil, "ARTWORK")
    div1:SetHeight(1)
    div1:SetPoint("TOPLEFT", 1, -24)
    div1:SetPoint("TOPRIGHT", -1, -24)
    div1:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)

    -- Column headers
    local colBar = CreateFrame("Frame", nil, panel)
    colBar:SetHeight(18)
    colBar:SetPoint("TOPLEFT", 4, -25)
    colBar:SetPoint("TOPRIGHT", -14, -25)

    local function AddFeedCol(fr, en, x, width, align)
        local fs = UI:BindText(colBar:CreateFontString(nil, "OVERLAY", FONT_SUB), fr, en)
        fs:SetPoint("LEFT", x, 0)
        fs:SetWidth(width)
        fs:SetJustifyH(align or "LEFT")
        fs:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    end

    AddFeedCol("Objet", "Item", 6, 254, "LEFT")
    AddFeedCol("ilvl", "ilvl", 264, 40, "CENTER")
    AddFeedCol("Achat", "Buyout", 308, 92, "RIGHT")
    AddFeedCol("Profit estimé", "Est. Profit", 404, 116, "RIGHT")
    AddFeedCol("Action", "Action", 526, 72, "CENTER")

    -- Scrollable list area
    local listArea = CreateFrame("Frame", nil, panel)
    listArea:SetPoint("TOPLEFT", 4, -44)
    listArea:SetPoint("BOTTOMRIGHT", -14, 4)
    listArea:EnableMouseWheel(true)
    listArea:SetScript("OnMouseWheel", function(_, delta)
        UI:HandleWindowMouseWheel(delta, true)
    end)
    self.feedListArea = listArea

    -- Custom minimal dark scrollbar track + thumb
    local scrollTrack = CreateFrame("Frame", nil, panel, BACKDROP_TEMPLATE)
    scrollTrack:SetWidth(6)
    scrollTrack:SetPoint("TOPRIGHT", -4, -44)
    scrollTrack:SetPoint("BOTTOMRIGHT", -4, 4)
    ApplyDarkBackdrop(scrollTrack, COLORS.bg, COLORS.border)
    self.scrollTrack = scrollTrack

    local scrollThumb = scrollTrack:CreateTexture(nil, "OVERLAY")
    scrollThumb:SetWidth(4)
    scrollThumb:SetPoint("TOP", scrollTrack, "TOP", 0, -1)
    scrollThumb:SetColorTexture(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 0.55)
    scrollThumb:Hide()
    self.scrollThumb = scrollThumb

    -- Empty state label
    local emptyText = listArea:CreateFontString(nil, "OVERLAY", FONT_SUB)
    emptyText:SetPoint("CENTER", 0, 4)
    emptyText:SetJustifyH("CENTER")
    emptyText:SetText("Aucune bonne affaire détectée.\nCliquez sur « MAJ Compos » puis « Start Sniper » à l'HV.")
    emptyText:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    self.emptyText = emptyText

    -- Pre-allocate maximum pool of feed rows (enough when both config & essence panels are collapsed)
    self.feedRows = {}
    for i = 1, 18 do
        self.feedRows[i] = self:CreateFeedRow(listArea, i)
    end

    self:LayoutFeedRows()
end

function UI:CreateFeedRow(parent, idx)
    local row = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    row:SetHeight(FEED_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -((idx - 1) * FEED_ROW_HEIGHT))
    row:SetPoint("TOPRIGHT", 0, -((idx - 1) * FEED_ROW_HEIGHT))
    row:EnableMouse(true)
    if row.SetBackdrop then
        row:SetBackdrop(FLAT_BACKDROP)
        row:SetBackdropColor(0, 0, 0, 0)
        row:SetBackdropBorderColor(0, 0, 0, 0)
    end

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    if idx % 2 == 0 then
        bg:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.55)
    else
        bg:SetColorTexture(0, 0, 0, 0)
    end
    row.bg = bg
    row.isAlt = (idx % 2 == 0)
    row.isWheelTarget = false

    -- Item icon
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("LEFT", 4, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    -- Item link / name
    local nameText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    nameText:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    nameText:SetWidth(230)
    nameText:SetJustifyH("LEFT")
    if nameText.SetWordWrap then
        nameText:SetWordWrap(false)
    end
    row.nameText = nameText

    -- ilvl badge
    local ilvlText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    ilvlText:SetPoint("LEFT", 264, 0)
    ilvlText:SetWidth(40)
    ilvlText:SetJustifyH("CENTER")
    ilvlText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    row.ilvlText = ilvlText

    -- Buyout price
    local priceText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    priceText:SetPoint("LEFT", 308, 0)
    priceText:SetWidth(92)
    priceText:SetJustifyH("RIGHT")
    row.priceText = priceText

    -- Estimated profit (+gold/silver +%)
    local profitText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    profitText:SetPoint("LEFT", 404, 0)
    profitText:SetWidth(116)
    profitText:SetJustifyH("RIGHT")
    row.profitText = profitText

    -- 1-Click Manual Buy / Focus Button (Blizzard ToS Compliant)
    local buyBtn = CreateFlatButton(row, 72, 22, "Acheter")
    buyBtn:SetPoint("LEFT", 526, 0)
    buyBtn:SetScript("OnClick", function()
        if row.deal then
            Scanner:BuyOrFocusDeal(row.deal)
        end
    end)
    buyBtn.onEnterTooltip = function(self)
        if not row.deal then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if row.deal.isLiveOnPage then
            GameTooltip:SetText("Achat immédiat (1 clic)", 0.64, 0.90, 0.21)
            GameTooltip:AddLine("Appelle PlaceAuctionBid sur cette enchère vérifiée.", 0.8, 0.8, 0.8, true)
        else
            GameTooltip:SetText("Recibler cette enchère", 0.96, 0.62, 0.04)
            GameTooltip:AddLine("Cette enchère n'est plus sur la page HV active. Cliquez pour la recharger avant d'acheter.", 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end
    row.buyBtn = buyBtn

    -- Row hover highlight & full WoW item tooltip
    row:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(COLORS.rowHover[1], COLORS.rowHover[2], COLORS.rowHover[3], COLORS.rowHover[4])
        if self.deal then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            if self.deal.itemLink then
                GameTooltip.ssSuppressHook = true
                GameTooltip:SetHyperlink(self.deal.itemLink)
                GameTooltip.ssSuppressHook = false
            else
                GameTooltip:SetText(self.deal.itemName or "Objet")
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(Tr("|cffA3E635SalvageSniper — Analyse DE|r", "|cffA3E635SalvageSniper — DE Analysis|r"))
            GameTooltip:AddDoubleLine(Tr("Tranche ilvl :", "ilvl bracket:"), string.format("%d (%s)", self.deal.itemLevel, self.deal.bracketLabel), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("EV nette (-5%) :", "Net EV (-5%):"), Data:FormatMoney(self.deal.ev), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Prix d'achat :", "Buyout price:"), Data:FormatMoney(self.deal.buyoutPrice), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(
                Tr("Profit estimé :", "Est. profit:"),
                string.format("%s |cffA3E635(+%.0f%%)|r", Data:FormatMoney(self.deal.estimatedProfit, true), self.deal.discountPct),
                0.64, 0.90, 0.21, 1, 1, 1
            )
            if self.deal.owner and self.deal.owner ~= "" then
                GameTooltip:AddDoubleLine(Tr("Vendeur :", "Seller:"), self.deal.owner, 0.6, 0.63, 0.68, 0.9, 0.9, 0.9)
            end
            GameTooltip:Show()
        end
    end)

    row:SetScript("OnLeave", function(self)
        if self.isWheelTarget then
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

function UI:GetVisibleFeedRowCount()
    if not Core.db then
        return 10
    end
    local contentH = WINDOW_HEIGHT - TITLE_BAR_HEIGHT - TAB_BAR_HEIGHT
    local cfgH = Core.db.settings.configCollapsed and 24 or (24 + CONFIG_BODY_HEIGHT)
    local topOffset = 6 + 94 + 4 + cfgH + 6
    local bottomReserved = Core.db.settings.wheelBuyEnabled and 38 or 10
    local listAreaH = (contentH - topOffset - bottomReserved) - 48
    return math.max(1, math.min(#self.feedRows, math.floor(listAreaH / FEED_ROW_HEIGHT)))
end

function UI:LayoutFeedRows()
    local visibleCount = self:GetVisibleFeedRowCount()
    for i, row in ipairs(self.feedRows) do
        if i > visibleCount then
            row:Hide()
        end
    end
end

function UI:HandleWindowMouseWheel(delta, allowFeedScroll)
    -- Sniper HV tab wheel buy
    if self.activeTab == "SNIPER" and Scanner:IsWheelModeEligible() and Scanner:IsWheelModifierPressed() then
        Scanner:BuyFirstAvailableDeal()
        return
    end
    -- Ventes tab wheel post (En sacs) or wheel cancel next undercut (En vente HV)
    if self.activeTab == "SELLING" and Selling and Selling:IsWheelModeEligible() and Selling:IsWheelModifierPressed() then
        if self.sellSubTab == "OWNED" then
            Selling:CancelNextUndercut(true)
        else
            Selling:PostFirstCheckedItem(true)
        end
        return
    end
    if allowFeedScroll then
        self:ScrollFeed(-delta)
    end
end

function UI:ScrollFeed(delta)
    local total = #Scanner.deals
    local visible = self:GetVisibleFeedRowCount()
    local maxOffset = math.max(0, total - visible)
    self.scrollOffset = math.max(0, math.min(maxOffset, self.scrollOffset + delta))
    self:RefreshFeed()
end

function UI:RefreshFeed()
    if not self.isInitialized then
        return
    end

    local deals = Scanner.deals
    local total = #deals
    local visible = self:GetVisibleFeedRowCount()
    local maxOffset = math.max(0, total - visible)
    if self.scrollOffset > maxOffset then
        self.scrollOffset = maxOffset
    end

    if self.feedTitle then
        self.feedTitle:SetText(TrF("Bonnes affaires (%d)", "Deals (%d)", total))
    end

    if total == 0 then
        if Scanner.mode == "SNIPER" and (Scanner.waitingNextCycleUntil or 0) == 0 then
            self.emptyText:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
            self.emptyText:SetText(TrF(
                "Analyse en cours (Passage #%d — %d armures lues)...\nLes objets sous votre prix d'achat max apparaîtront ici.",
                "Scanning (Pass #%d — %d armor read)...\nItems below your max buyout will appear here.",
                Scanner.cycleCount or 1,
                Scanner.cycleArmorsScanned or 0
            ))
        elseif Scanner.mode == "SNIPER" and (Scanner.waitingNextCycleUntil or 0) > 0 and Scanner.lastScanSummary then
            self.emptyText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
            self.emptyText:SetText(TrF(
                "Passage #%d terminé : %d armures analysées — aucune bonne affaire.\nRelance automatique dans quelques secondes (ou désactivez « Boucle »).",
                "Pass #%d complete: %d armor scanned — no deals found.\nRestarting automatically in a few seconds (or disable 'Loop').",
                Scanner.lastScanSummary.cycle or 1,
                Scanner.lastScanSummary.armors or 0
            ))
        elseif Scanner.lastScanSummary then
            self.emptyText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
            self.emptyText:SetText(TrF(
                "Scan terminé : %d armures analysées — aucune sous vos seuils d'achat max.\nBaissez la marge %% ou cochez d'autres tranches pour élargir.",
                "Scan done: %d armor scanned — none below your max buyout.\nLower the margin %% or enable more brackets to broaden results.",
                Scanner.lastScanSummary.armors or 0
            ))
        else
            self.emptyText:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
            self.emptyText:SetText(Tr("Prêt. Cliquez sur « MAJ Compos » puis « Start Sniper » à l'HV.", "Ready. Click 'Scan Mats' then 'Start Sniper' at the AH."))
        end
        self.emptyText:Show()
    else
        self.emptyText:Hide()
    end

    local wheelHighlightDeal = nil
    if Scanner:IsWheelModeEligible() then
        wheelHighlightDeal = Scanner:GetNextWheelBuyDeal()
    end

    for i = 1, #self.feedRows do
        local row = self.feedRows[i]
        local dataIdx = self.scrollOffset + i
        local deal = (i <= visible) and deals[dataIdx] or nil

        if deal then
            row.deal = deal
            row.isWheelTarget = (wheelHighlightDeal ~= nil and deal == wheelHighlightDeal)
            row.icon:SetTexture(deal.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.nameText:SetText(deal.itemLink or ("|cff1EFF00" .. (deal.itemName or "Objet") .. "|r"))
            row.ilvlText:SetText(tostring(deal.itemLevel or "?"))
            row.priceText:SetText(Data:FormatMoney(deal.buyoutPrice))
            row.profitText:SetText(string.format(
                "|cffA3E635%s|r |cff86EFAC(+%.0f%%)|r",
                Data:FormatMoney(deal.estimatedProfit, true),
                deal.discountPct or 0
            ))

            if row.isWheelTarget then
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

            if deal.isLiveOnPage then
                row.buyBtn.label:SetText(Tr("Acheter", "Buy"))
                row.buyBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
            else
                row.buyBtn.label:SetText(Tr("Cibler", "Focus"))
                row.buyBtn:SetStyle(COLORS.amberFill, COLORS.rowHover, COLORS.amber, COLORS.amber, COLORS.amber)
            end

            row:Show()
        else
            row.deal = nil
            row.isWheelTarget = false
            if row.SetBackdropBorderColor then
                row:SetBackdropBorderColor(0, 0, 0, 0)
            end
            row:Hide()
        end
    end

    -- Update custom scrollbar thumb
    if self.scrollThumb and self.scrollTrack then
        if total > visible then
            local trackH = self.scrollTrack:GetHeight() or 160
            local thumbH = math.max(20, math.floor(trackH * (visible / total)))
            local ratio = (maxOffset > 0) and (self.scrollOffset / maxOffset) or 0
            local topOffset = math.floor((trackH - thumbH - 2) * ratio) + 1
            self.scrollThumb:SetHeight(thumbH)
            self.scrollThumb:ClearAllPoints()
            self.scrollThumb:SetPoint("TOP", self.scrollTrack, "TOP", 0, -topOffset)
            self.scrollThumb:Show()
        else
            self.scrollThumb:Hide()
        end
    end
end

-- ============================================================================
-- Dynamic Controls, Timestamp, Status & AH Attachment
-- ============================================================================
function UI:UpdateSalvagerTimer()
    if not self.salvagerTimerBtn then
        return
    end
    local rem = Core:GetSalvagerRemaining()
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
    self:UpdateMinimapBadge()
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
        local totalCount = (Core.db and Core.db.stats and Core.db.stats.count) or 0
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

    -- MAJ Compos button
    if Scanner.mode == "MATERIALS" then
        self.scanBtn.label:SetText(Tr("Stop MAJ...", "Stop Scan..."))
        self.scanBtn:SetStyle(COLORS.amberFill, COLORS.dangerFill, COLORS.amber, COLORS.danger, COLORS.amber)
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
    if Selling then
        Selling:ScanBags()
    end
    self:UpdateSellControls()
    self:UpdateSellFooter()
    self:RefreshSellingList()
end

function UI:OnAuctionHouseClosed()
    self:UpdateControls()
    self:UpdateWheelFooter()
    self:UpdateSellControls()
    self:UpdateSellFooter()
    self:RefreshSellingList()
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
        -- Keep Ventes tab if user was on it; otherwise Sniper HV at AH, Désenchantement away from AH
        local targetTab
        if self.activeTab == "SELLING" then
            targetTab = "SELLING"
        else
            targetTab = Core:IsAHOpen() and "SNIPER" or "DISENCHANT"
        end
        if Core:IsAHOpen() and Scanner.mode == "IDLE" then
            Scanner:SetStatus(Tr("Prêt — Connecté à l'Hôtel des Ventes", "Ready — Connected to Auction House"))
        end
        self:UpdateTimestamp()
        self:UpdateMarginControl()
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

-- ============================================================================
-- Floating Bilingual Guide / Tips Popup (SalvageSniperHintFrame)
-- ============================================================================
function UI:UpdateHelpButtonVisual()
    if not self.helpBtn then
        return
    end
    local isOpen = self.hintFrame and self.hintFrame:IsShown()
    local baseBg = self.helpBtnBg or { 0.118, 0.133, 0.161, 1.00 }
    if isOpen then
        self.helpBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent, COLORS.accent)
    else
        self.helpBtn:SetStyle(baseBg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.muted, COLORS.accent)
    end
end

function UI:PositionHintFrame()
    if not self.hintFrame then
        return
    end
    self.hintFrame:ClearAllPoints()
    local main = self.mainFrame
    if main and main:IsShown() then
        local mainRight = main:GetRight()
        local uiWidth = (UIParent and UIParent:GetWidth()) or 1280
        local hintW = self.hintFrame:GetWidth() or 380
        if mainRight and (mainRight + 8 + hintW) <= (uiWidth - 8) then
            self.hintFrame:SetPoint("TOPLEFT", main, "TOPRIGHT", 8, 0)
            return
        end
    end
    self.hintFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
end

function UI:RefreshHintFrameLayout()
    if not self.hintFrame then
        return
    end
    local h1 = 80
    if self.hintBlock1Text then
        local sh = self.hintBlock1Text:GetStringHeight() or 0
        h1 = math.max(76, math.ceil(sh) + 34)
    end
    if self.hintBlock1 then
        self.hintBlock1:SetHeight(h1)
    end

    local h2 = 140
    if self.hintBlock2 then
        self.hintBlock2:SetHeight(h2)
    end

    local h3 = 76
    if self.hintBlock3Text then
        local sh = self.hintBlock3Text:GetStringHeight() or 0
        h3 = math.max(72, math.ceil(sh) + 34)
    end
    if self.hintBlock3 then
        self.hintBlock3:SetHeight(h3)
    end

    local totalH = 36 + h1 + 8 + h2 + 8 + h3 + 10
    self.hintFrame:SetHeight(math.max(330, totalH))
end

function UI:BuildHintFrame()
    if self.hintFrame then
        return self.hintFrame
    end

    local HINT_WIDTH = 380
    local hf = CreateFrame("Frame", "SalvageSniperHintFrame", UIParent, BACKDROP_TEMPLATE)
    hf:SetSize(HINT_WIDTH, 340)
    hf:SetFrameStrata("DIALOG")
    hf:SetClampedToScreen(true)
    hf:SetMovable(true)
    hf:EnableMouse(true)
    hf:RegisterForDrag("LeftButton")
    ApplyDarkBackdrop(hf, COLORS.bg, COLORS.border)

    hf:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    hf:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    hf:SetScript("OnShow", function()
        UI:RefreshHintFrameLayout()
        UI:UpdateHelpButtonVisual()
    end)
    hf:SetScript("OnHide", function()
        UI:UpdateHelpButtonVisual()
    end)

    if UISpecialFrames then
        tinsert(UISpecialFrames, "SalvageSniperHintFrame")
    end

    -- Title bar
    local header = CreateFrame("Frame", nil, hf, BACKDROP_TEMPLATE)
    header:SetHeight(28)
    header:SetPoint("TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", 0, 0)
    ApplyDarkBackdrop(header, COLORS.surface, COLORS.border)

    local titleFs = self:BindText(
        header:CreateFontString(nil, "OVERLAY", FONT_TEXT),
        "|cffA3E635Guide & Astuces|r  |cff6B7280— SalvageSniper|r",
        "|cffA3E635Guide & Tips|r  |cff6B7280— SalvageSniper|r"
    )
    titleFs:SetPoint("LEFT", 10, 0)

    local closeBtn = CreateFlatButton(header, 20, 18, "×")
    closeBtn:SetPoint("RIGHT", -5, 0)
    closeBtn:SetStyle(COLORS.bg, COLORS.dangerFill, COLORS.border, COLORS.danger, COLORS.muted)
    closeBtn:SetScript("OnClick", function()
        hf:Hide()
    end)

    -- ------------------------------------------------------------------------
    -- Block 1: Understanding EV & RNG
    -- ------------------------------------------------------------------------
    local block1 = CreateFrame("Frame", nil, hf, BACKDROP_TEMPLATE)
    block1:SetPoint("TOPLEFT", 10, -36)
    block1:SetPoint("TOPRIGHT", -10, -36)
    block1:SetHeight(82)
    ApplyDarkBackdrop(block1, COLORS.surface, COLORS.border)
    self.hintBlock1 = block1

    local b1Title = self:BindText(
        block1:CreateFontString(nil, "OVERLAY", FONT_TEXT),
        "1. Comprendre l'EV et le RNG",
        "1. Understanding EV & RNG"
    )
    b1Title:SetPoint("TOPLEFT", 10, -8)
    b1Title:SetPoint("TOPRIGHT", -10, -8)
    b1Title:SetJustifyH("LEFT")
    b1Title:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)

    local b1Body = self:BindText(
        block1:CreateFontString(nil, "OVERLAY", FONT_SUB),
        "L'EV affichée est une moyenne statistique (75 % Poussière, 20 % Essence, 5 % Éclat + bonus Salvateur), pas un gain garanti sur chaque objet isolé. Il faut désenchanter par lots pour lisser le RNG et atteindre la marge prévue.",
        "Displayed EV is a statistical average (75% Dust, 20% Essence, 5% Shard + Salvager bonus), not a guaranteed payout per single item. Disenchant in batches to smooth out RNG variance and reach your target margin."
    )
    b1Body:SetPoint("TOPLEFT", 10, -25)
    b1Body:SetPoint("TOPRIGHT", -10, -25)
    b1Body:SetWidth(340)
    b1Body:SetJustifyH("LEFT")
    b1Body:SetWordWrap(true)
    if b1Body.SetSpacing then
        b1Body:SetSpacing(2)
    end
    b1Body:SetTextColor(0.85, 0.87, 0.90, 1)
    self.hintBlock1Text = b1Body

    -- ------------------------------------------------------------------------
    -- Block 2: Recommended Batch Sizes & Margins (3-row mini-table)
    -- ------------------------------------------------------------------------
    local block2 = CreateFrame("Frame", nil, hf, BACKDROP_TEMPLATE)
    block2:SetPoint("TOPLEFT", block1, "BOTTOMLEFT", 0, -8)
    block2:SetPoint("TOPRIGHT", block1, "BOTTOMRIGHT", 0, -8)
    block2:SetHeight(140)
    ApplyDarkBackdrop(block2, COLORS.surface, COLORS.border)
    self.hintBlock2 = block2

    local b2Title = self:BindText(
        block2:CreateFontString(nil, "OVERLAY", FONT_TEXT),
        "2. Volumes & Marges recommandés par lot",
        "2. Recommended Batch Sizes & Margins"
    )
    b2Title:SetPoint("TOPLEFT", 10, -8)
    b2Title:SetPoint("TOPRIGHT", -10, -8)
    b2Title:SetJustifyH("LEFT")
    b2Title:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)

    -- Table column headers
    local hdrY = -26
    local function AddHintColHdr(fr, en, x, width, align)
        local fs = self:BindText(block2:CreateFontString(nil, "OVERLAY", FONT_SUB), fr, en)
        fs:SetPoint("TOPLEFT", x, hdrY)
        fs:SetWidth(width)
        fs:SetJustifyH(align or "LEFT")
        fs:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
    end
    AddHintColHdr("Tranche", "Bracket", 10, 118, "LEFT")
    AddHintColHdr("Lot conseillé", "Batch Size", 130, 108, "LEFT")
    AddHintColHdr("Marge / Variance", "Margin / Variance", 240, 110, "RIGHT")

    local tblDivider = block2:CreateTexture(nil, "ARTWORK")
    tblDivider:SetHeight(1)
    tblDivider:SetPoint("TOPLEFT", 8, -40)
    tblDivider:SetPoint("TOPRIGHT", -8, -40)
    tblDivider:SetColorTexture(COLORS.border[1], COLORS.border[2], COLORS.border[3], 0.85)

    local batchRows = {
        {
            ilvl = "ilvl 26–45",
            lvlFr = "niv. 21–40",
            lvlEn = "lvl 21–40",
            volFr = "150–300+ items",
            volEn = "150–300+ items",
            volSubFr = nil,
            volSubEn = nil,
            marginFr = "Marge 10–15 %",
            marginEn = "Margin 10–15%",
            noteFr = "Variance très faible",
            noteEn = "Very low variance",
            marginColor = COLORS.accent,
            noteColor = { 0.525, 0.937, 0.675, 1 },
        },
        {
            ilvl = "ilvl 46–55",
            lvlFr = "niv. 41–50",
            lvlEn = "lvl 41–50",
            volFr = "100–150 items",
            volEn = "100–150 items",
            volSubFr = "(~4 sacs)",
            volSubEn = "(~4 bags)",
            marginFr = "Marge 10–15 %",
            marginEn = "Margin 10–15%",
            noteFr = "Meilleur équilibre",
            noteEn = "Best balance",
            marginColor = COLORS.accent,
            noteColor = COLORS.accent,
        },
        {
            ilvl = "ilvl 56–65",
            lvlFr = "niv. 51–60",
            lvlEn = "lvl 51–60",
            volFr = "200+ items min.",
            volEn = "200+ items min.",
            volSubFr = nil,
            volSubEn = nil,
            marginFr = "Marge 25–30 %",
            marginEn = "Margin 25–30%",
            noteFr = "Forte volatilité",
            noteEn = "High volatility",
            marginColor = COLORS.amber,
            noteColor = COLORS.amber,
        },
    }

    for idx, r in ipairs(batchRows) do
        local row = CreateFrame("Frame", nil, block2)
        row:SetHeight(30)
        row:SetPoint("TOPLEFT", 8, -43 - ((idx - 1) * 30))
        row:SetPoint("TOPRIGHT", -8, -43 - ((idx - 1) * 30))

        if idx % 2 == 0 then
            local stripe = row:CreateTexture(nil, "BACKGROUND")
            stripe:SetAllPoints()
            stripe:SetColorTexture(COLORS.surfaceAlt[1], COLORS.surfaceAlt[2], COLORS.surfaceAlt[3], 0.65)
        end

        local c1Top = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
        c1Top:SetPoint("TOPLEFT", 2, -2)
        c1Top:SetWidth(118)
        c1Top:SetJustifyH("LEFT")
        c1Top:SetText(r.ilvl)
        c1Top:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)

        local c1Sub = self:BindText(row:CreateFontString(nil, "OVERLAY", FONT_SUB), r.lvlFr, r.lvlEn)
        c1Sub:SetPoint("TOPLEFT", 2, -15)
        c1Sub:SetWidth(118)
        c1Sub:SetJustifyH("LEFT")
        c1Sub:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

        local c2Top = self:BindText(row:CreateFontString(nil, "OVERLAY", FONT_SUB), r.volFr, r.volEn)
        if r.volSubFr then
            c2Top:SetPoint("TOPLEFT", 122, -2)
            local c2Sub = self:BindText(row:CreateFontString(nil, "OVERLAY", FONT_SUB), r.volSubFr, r.volSubEn)
            c2Sub:SetPoint("TOPLEFT", 122, -15)
            c2Sub:SetWidth(108)
            c2Sub:SetJustifyH("LEFT")
            c2Sub:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
        else
            c2Top:SetPoint("LEFT", 122, 0)
        end
        c2Top:SetWidth(108)
        c2Top:SetJustifyH("LEFT")
        c2Top:SetTextColor(0.85, 0.87, 0.90, 1)

        local c3Top = self:BindText(row:CreateFontString(nil, "OVERLAY", FONT_SUB), r.marginFr, r.marginEn)
        c3Top:SetPoint("TOPRIGHT", -2, -2)
        c3Top:SetWidth(114)
        c3Top:SetJustifyH("RIGHT")
        c3Top:SetTextColor(r.marginColor[1], r.marginColor[2], r.marginColor[3], 1)

        local c3Sub = self:BindText(row:CreateFontString(nil, "OVERLAY", FONT_SUB), r.noteFr, r.noteEn)
        c3Sub:SetPoint("TOPRIGHT", -2, -15)
        c3Sub:SetWidth(114)
        c3Sub:SetJustifyH("RIGHT")
        c3Sub:SetTextColor(r.noteColor[1], r.noteColor[2], r.noteColor[3], 1)
    end

    -- ------------------------------------------------------------------------
    -- Block 3: Profit Habits
    -- ------------------------------------------------------------------------
    local block3 = CreateFrame("Frame", nil, hf, BACKDROP_TEMPLATE)
    block3:SetPoint("TOPLEFT", block2, "BOTTOMLEFT", 0, -8)
    block3:SetPoint("TOPRIGHT", block2, "BOTTOMRIGHT", 0, -8)
    block3:SetHeight(76)
    ApplyDarkBackdrop(block3, COLORS.surface, COLORS.border)
    self.hintBlock3 = block3

    local b3Title = self:BindText(
        block3:CreateFontString(nil, "OVERLAY", FONT_TEXT),
        "3. Réflexes rentabilité",
        "3. Profit Habits"
    )
    b3Title:SetPoint("TOPLEFT", 10, -8)
    b3Title:SetPoint("TOPRIGHT", -10, -8)
    b3Title:SetJustifyH("LEFT")
    b3Title:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)

    local b3Body = self:BindText(
        block3:CreateFontString(nil, "OVERLAY", FONT_SUB),
        "• Arbitrage Essences : vérifiez toujours l'encart Conversion (1 Sup. <-> 3 Inf.) avant de vendre (+4 % à +10 % nets).\n• Anti-appât : actualisez les prix compos avant de poster vos ventes.",
        "• Essence Arbitrage: always check the Conversion panel (1 Greater <-> 3 Lesser) before listing (+4% to +10% net).\n• Anti-bait: refresh material prices right before posting your auctions."
    )
    b3Body:SetPoint("TOPLEFT", 10, -25)
    b3Body:SetPoint("TOPRIGHT", -10, -25)
    b3Body:SetWidth(340)
    b3Body:SetJustifyH("LEFT")
    b3Body:SetWordWrap(true)
    if b3Body.SetSpacing then
        b3Body:SetSpacing(3)
    end
    b3Body:SetTextColor(0.85, 0.87, 0.90, 1)
    self.hintBlock3Text = b3Body

    hf:Hide()
    self.hintFrame = hf
    self:RefreshHintFrameLayout()
    return hf
end

function UI:ToggleHintFrame()
    Core:EnsureDB()
    if not self.isInitialized then
        self:Initialize()
    end
    if not self.hintFrame then
        self:BuildHintFrame()
    end
    if self.hintFrame:IsShown() then
        self.hintFrame:Hide()
    else
        self:PositionHintFrame()
        self:RefreshHintFrameLayout()
        self.hintFrame:Show()
    end
end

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
    sumText:SetText("0 sélectionnés  |  EV totale : 0c")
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

    -- Disenchant Session Summary Card (Real Looted Mats Value vs Material Spend)
    local sessCard = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    sessCard:SetHeight(54)
    sessCard:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
    sessCard:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -6)
    ApplyDarkBackdrop(sessCard, COLORS.surface, COLORS.border)
    sessCard:EnableMouse(true)
    self.deSessionCard = sessCard

    local sessLine1 = sessCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    sessLine1:SetPoint("TOPLEFT", 10, -8)
    sessLine1:SetPoint("RIGHT", -74, 0)
    sessLine1:SetJustifyH("LEFT")
    if sessLine1.SetWordWrap then sessLine1:SetWordWrap(false) end
    sessLine1:SetText("Session DE : 0 objet  ·  Compos obtenus (-5%) : |cffA3E6350c|r")
    sessLine1:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self.deSessionLine1 = sessLine1

    local sessLine2 = sessCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    sessLine2:SetPoint("BOTTOMLEFT", 10, 8)
    sessLine2:SetPoint("RIGHT", -96, 0)
    sessLine2:SetJustifyH("LEFT")
    if sessLine2.SetWordWrap then sessLine2:SetWordWrap(false) end
    sessLine2:SetText("Dépensé (Sniper) : 0c  ->  Désenchantez des objets pour suivre vos gains.")
    sessLine2:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.deSessionLine2 = sessLine2

    local sessResetBtn = CreateFlatButton(sessCard, 56, 20, "Reset")
    sessResetBtn:SetPoint("TOPRIGHT", -8, -7)
    sessResetBtn:SetStyle(COLORS.bg, COLORS.dangerFill, COLORS.border, COLORS.danger, COLORS.muted)
    sessResetBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Réinitialiser la session DE (/ss resetde)", 0.94, 0.27, 0.27)
        GameTooltip:AddLine("Remet à zéro le compteur d'objets désenchantés, les composants obtenus et les dépenses Sniper de cette session.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end
    sessResetBtn:SetScript("OnClick", function()
        if Disenchant then Disenchant:ResetSession() end
    end)
    self.deSessionResetBtn = sessResetBtn

    local sessHint = self:BindText(sessCard:CreateFontString(nil, "OVERLAY", FONT_SUB), "Détail (survol)", "Hover for details")
    sessHint:SetPoint("BOTTOMRIGHT", -8, 8)
    sessHint:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

    sessCard:SetScript("OnEnter", function(self)
        if not Disenchant then return end
        local s = Disenchant:GetSessionSummary()
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(Tr("Bilan de la session de désenchantement", "Disenchant Session Summary"), 0.64, 0.90, 0.21)
        GameTooltip:AddDoubleLine(Tr("Objets désenchantés :", "Items disenchanted:"), tostring(s.disenchanted), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine(Tr("Composants obtenus :", "Materials looted:"), TrF("%d u.  ->  |cffA3E635%s|r nets (-5%%)", "%d u.  ->  |cffA3E635%s|r net (-5%%)", s.totalLootUnits, Data:FormatMoney(s.totalLootNet)), 0.8, 0.8, 0.8, 1, 1, 1)
        if s.spent > 0 then
            GameTooltip:AddDoubleLine(
                TrF("Dépensé Sniper (%d achats) :", "Sniper spent (%d buys):", s.boughtCount),
                Data:FormatMoney(s.spent),
                0.8, 0.8, 0.8, 1, 1, 1
            )
            local pColor = (s.profitVsSpent >= 0) and "|cffA3E635" or "|cffEF4444"
            local roiStr = s.roiPct and string.format(" (%+.0f%%)", s.roiPct) or ""
            GameTooltip:AddDoubleLine(
                Tr("Profit net estimé :", "Est. net profit:"),
                pColor .. Data:FormatMoney(s.profitVsSpent, true) .. roiStr .. "|r",
                0.64, 0.90, 0.21, 1, 1, 1
            )
        else
            GameTooltip:AddDoubleLine(Tr("Dépensé Sniper HV :", "Sniper AH spent:"), Tr("|cff6B72800c (aucun achat Sniper enregistré)|r", "|cff6B72800c (no Sniper purchases recorded)|r"), 0.7, 0.7, 0.7, 1, 1, 1)
        end
        if s.npcValue > 0 then
            local npcColor = (s.profitVsNpc >= 0) and "|cffA3E635" or "|cffF59E0B"
            GameTooltip:AddDoubleLine(Tr("Gain vs revente PNJ :", "Gain vs vendor:"), npcColor .. Data:FormatMoney(s.profitVsNpc, true) .. "|r (" .. Tr("PNJ : ", "Vendor: ") .. Data:FormatMoney(s.npcValue) .. ")", 0.7, 0.73, 0.78, 1, 1, 1)
        end
        if s.luckDelta then
            local luckColor = (s.luckDelta >= 0) and "|cffA3E635" or "|cffF59E0B"
            GameTooltip:AddDoubleLine(Tr("Écart vs EV théorique :", "Diff vs theoretical EV:"), luckColor .. Data:FormatMoney(s.luckDelta, true) .. "|r (EV: " .. Data:FormatMoney(s.expectedEV) .. ")", 0.7, 0.73, 0.78, 1, 1, 1)
        end
        if #s.breakdown > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(Tr("Composants lootés cette session :", "Materials looted this session:"), 0.64, 0.90, 0.21)
            for _, b in ipairs(s.breakdown) do
                GameTooltip:AddDoubleLine(
                    string.format("  %dx %s", b.qty, b.name),
                    Data:FormatMoney(b.netValue),
                    0.9, 0.9, 0.9, 1, 1, 1
                )
            end
        end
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
    local deTTLblBtn = CreateFrame("Button", nil, header)
    deTTLblBtn:SetSize(112, 18)
    deTTLblBtn:SetPoint("RIGHT", -126, 0)
    local deTTLbl = self:BindText(deTTLblBtn:CreateFontString(nil, "OVERLAY", FONT_SUB), "Infobulles EV DE", "DE EV Tooltips")
    deTTLbl:SetPoint("RIGHT", 0, 0)
    deTTLbl:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    local deTTCheck = CreateMinimalCheckbox(header, 12)
    deTTCheck:SetPoint("RIGHT", deTTLblBtn, "LEFT", -4, 0)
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
            GameTooltip:AddLine("|cffA3E635SalvageSniper — Désenchantement|r")
            GameTooltip:AddDoubleLine("Position sac :", string.format("Sac %d, Slot %d", it.bag, it.slot), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine("Item Level :", string.format("%d%s", it.itemLevel, it.bracketLabel and (" (" .. it.bracketLabel .. ")") or ""), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine("Revente PNJ :", Data:FormatMoney(it.sellPrice), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine("EV Désenchantement (-5%) :", Data:FormatMoney(it.ev), 0.75, 0.78, 0.82, 1, 1, 1)
            if it.ev and it.ev > 0 then
                local diff = it.ev - (it.sellPrice or 0)
                if diff >= 0 then
                    GameTooltip:AddDoubleLine("Verdict :", "|cffA3E635Rentable (DE " .. Data:FormatMoney(diff, true) .. " vs PNJ)|r", 0.75, 0.78, 0.82, 1, 1, 1)
                else
                    GameTooltip:AddDoubleLine("Verdict :", "|cffF59E0BPNJ > DE (vendre au marchand : " .. Data:FormatMoney(-diff, true) .. ")|r", 0.96, 0.62, 0.04, 1, 1, 1)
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
        return 13
    end
    local contentH = WINDOW_HEIGHT - TITLE_BAR_HEIGHT - TAB_BAR_HEIGHT
    local topOffset = 6 + 122 + 6 + 54 + 6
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

--- Lets mousewheel events pass through to SetOverrideBindingClick (SalvageSniperDisenchantBtn)
--- whenever the user holds the configured modifier (or in Survol mode) on the Disenchantment tab.
function UI:UpdateDEWheelPassThrough()
    if not self.isInitialized or not self.mainFrame then
        return
    end

    local passThrough = false
    if self.activeTab == "DISENCHANT" and Disenchant and Disenchant:IsWheelModeEligible() then
        local mod = Core.db.settings.deWheelModifier or "CTRL"
        if mod == "DIRECT" or mod == "NONE" then
            passThrough = true
        elseif mod == "CTRL" and IsControlKeyDown and IsControlKeyDown() then
            passThrough = true
        elseif mod == "SHIFT" and IsShiftKeyDown and IsShiftKeyDown() then
            passThrough = true
        end
    end

    if self.deListArea then
        self.deListArea:EnableMouseWheel(not passThrough)
    end
    self.mainFrame:EnableMouseWheel(not passThrough)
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
        local c = Disenchant.sessionDisenchanted or 0
        if c > 0 then
            self.deSessionCountLabel:SetText(TrF("Désenchantés : |cffA3E635%d|r", "Disenchanted: |cffA3E635%d|r", c))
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
    self.deSessionLine1:SetText(TrF(
        "Session DE : |cffF3F4F6%d|r objet%s  ·  Compos obtenus (-5%%) : |cffA3E635%s|r (%d u.)",
        "DE Session: |cffF3F4F6%d|r item%s  ·  Mats looted (-5%%): |cffA3E635%s|r (%d u.)",
        s.disenchanted,
        s.disenchanted > 1 and "s" or "",
        Data:FormatMoney(s.totalLootNet),
        s.totalLootUnits
    ))

    if s.spent > 0 then
        local pColor = (s.profitVsSpent >= 0) and "|cffA3E635" or "|cffEF4444"
        local roiStr = s.roiPct and string.format(" (%+.0f%%)", s.roiPct) or ""
        self.deSessionLine2:SetText(TrF(
            "Dépensé (%d achats) : |cffF3F4F6%s|r  ->  Gain estimé : %s%s%s|r",
            "Spent (%d buys): |cffF3F4F6%s|r  ->  Est. profit: %s%s%s|r",
            s.boughtCount,
            Data:FormatMoney(s.spent),
            pColor,
            Data:FormatMoney(s.profitVsSpent, true),
            roiStr
        ))
    elseif s.disenchanted > 0 and s.npcValue > 0 then
        local npcColor = (s.profitVsNpc >= 0) and "|cffA3E635" or "|cffF59E0B"
        self.deSessionLine2:SetText(TrF(
            "Dépensé (Sniper) : 0c  ·  vs PNJ : %s%s|r  (EV théorique : %s)",
            "Spent (Sniper): 0c  ·  vs Vendor: %s%s|r  (Expected EV: %s)",
            npcColor,
            Data:FormatMoney(s.profitVsNpc, true),
            Data:FormatMoney(s.expectedEV)
        ))
    elseif s.disenchanted > 0 then
        self.deSessionLine2:SetText(Tr("Dépensé (Sniper) : 0c  ·  Survolez cette carte pour le détail des composants.", "Spent (Sniper): 0c  ·  Hover this card for full material breakdown."))
    else
        self.deSessionLine2:SetText(Tr("Dépensé (Sniper) : 0c  ->  Achetez via Sniper HV puis désenchantez pour suivre le profit.", "Spent (Sniper): 0c  ->  Buy via AH Sniper then disenchant to track profit."))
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
        self.deWheelFooter.text:SetText(Tr("Molette DE active : ", "DE Wheel active: ") .. modText .. Tr(" pour désenchanter le 1er objet coché", " to disenchant top checked item"))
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

    -- Update summary & headers
    local selCount, totalEV = Disenchant:GetSelectionSummary()
    if self.deSummaryText then
        self.deSummaryText:SetText(TrF(
            "%d sélectionné%s  |  EV totale : %s",
            "%d selected  |  Total EV: %s",
            selCount,
            NS.Locale:IsFR() and (selCount > 1 and "s" or "") or Data:FormatMoney(totalEV),
            NS.Locale:IsFR() and Data:FormatMoney(totalEV) or ""
        ))
    end
    if self.deListTitle then
        self.deListTitle:SetText(TrF("Objets dans les sacs (%d)", "Items in bags (%d)", total))
    end
    self:UpdateDEStatus()
    self:UpdateDESessionCard()

    if total == 0 then
        local s = Disenchant:GetSessionSummary()
        if s and s.disenchanted > 0 then
            local lines = {}
            local profitLine = ""
            if s.spent > 0 then
                local pCol = (s.profitVsSpent >= 0) and "|cffA3E635" or "|cffEF4444"
                local roiStr = s.roiPct and string.format(" (%+.0f%%)", s.roiPct) or ""
                profitLine = TrF("\nDépensé : %s  ->  Profit net estimé : %s%s%s|r", "\nSpent: %s  ->  Est. net profit: %s%s%s|r", Data:FormatMoney(s.spent), pCol, Data:FormatMoney(s.profitVsSpent, true), roiStr)
            end
            lines[#lines + 1] = TrF(
                "|cffF3F4F6Session DE : %d objet%s désenchanté%s  ->  |cffA3E635%s|r nets (-5%%)|r%s",
                "|cffF3F4F6DE Session: %d item%s disenchanted  ->  |cffA3E635%s|r net (-5%%)|r%s",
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
    bagLineText:SetText("En sacs : 0 compos  ->  |cffA3E6350c|r nets")
    bagLineText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.sellBagLineText = bagLineText

    local ownedLineText = sumCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    ownedLineText:SetPoint("TOPLEFT", 10, -24)
    ownedLineText:SetJustifyH("LEFT")
    ownedLineText:SetText("En vente HV : 0 ench.  ->  |cffA3E6350c|r nets")
    ownedLineText:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    self.sellOwnedLineText = ownedLineText

    local soldLineText = sumCard:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    soldLineText:SetPoint("TOPLEFT", 10, -42)
    soldLineText:SetJustifyH("LEFT")
    soldLineText:SetText("Vendu (boîte aux lettres) : 0  ->  |cff60A5FA0c|r nets")
    soldLineText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.sellSoldLineText = soldLineText

    local totalLineText = sumCard:CreateFontString(nil, "OVERLAY", FONT_TITLE)
    totalLineText:SetPoint("BOTTOMLEFT", 10, 7)
    totalLineText:SetJustifyH("LEFT")
    totalLineText:SetText("Or total estimé : |cffD9F99D0c|r")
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
    pocketRightText:SetText(Tr("Sur vous : 0c", "On hand: 0c"))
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
        Scanner:StartMaterialScan()
    end)
    self.sellRefreshPricesBtn = refreshPricesBtn

    -- 2. Optional Essence Arbitrage Synergy Banner (dynamically shown/hidden)
    local arbBanner = CreateFrame("Frame", nil, parent, BACKDROP_TEMPLATE)
    arbBanner:SetHeight(24)
    arbBanner:SetPoint("TOPLEFT", sumCard, "BOTTOMLEFT", 0, -5)
    arbBanner:SetPoint("TOPRIGHT", sumCard, "BOTTOMRIGHT", 0, -5)
    ApplyDarkBackdrop(arbBanner, COLORS.amberFill, COLORS.amber)
    arbBanner:EnableMouse(true)

    local arbText = arbBanner:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    arbText:SetPoint("LEFT", 8, 0)
    arbText:SetPoint("RIGHT", -8, 0)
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
        GameTooltip:SetText("Opportunités de conversion d'essences en sacs", 0.96, 0.62, 0.04)
        for _, tip in ipairs(Selling.arbitrageTips) do
            GameTooltip:AddLine("• " .. tip.text, 0.95, 0.96, 0.97, true)
        end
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
        { id = "ALIGN",    fr = "0 (Aligner)", en = "0 (Match)", width = 88, mode = "ALIGN",  val = 0 },
        { id = "COPPER_1", fr = "-1 pc",       en = "-1c",       width = 54, mode = "COPPER", val = 1 },
        { id = "SILVER_1", fr = "-1 pa",       en = "-1s",       width = 54, mode = "SILVER", val = 1 },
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

    -- Custom undercut unit toggle (pc / pa) + numeric input box on the right
    local ucUnitBtn = CreateFlatButton(ucStrip, 32, 20, "pc")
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
    sellWheelLblBtn:SetSize(184, 22)
    sellWheelLblBtn:SetPoint("LEFT", sellWheelCheck, "RIGHT", 6, 0)
    local sellWheelLbl = self:BindText(sellWheelLblBtn:CreateFontString(nil, "OVERLAY", FONT_TEXT), "Poster / Annuler molette", "Wheel Post / Cancel")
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

    -- Segmented sub-view selector: En sacs (N) | En vente HV (N)
    local bagsTabBtn = CreateFlatButton(header, 96, 20, "En sacs (0)")
    bagsTabBtn:SetPoint("LEFT", 6, 0)
    bagsTabBtn:SetScript("OnClick", function()
        UI.sellSubTab = "BAGS"
        UI.sellScrollOffset = 0
        UI:UpdateSellFooter()
        UI:RefreshSellingList()
    end)
    self.sellBagsSubBtn = bagsTabBtn

    local ownedTabBtn = CreateFlatButton(header, 132, 20, "En vente HV (0)")
    ownedTabBtn:SetPoint("LEFT", bagsTabBtn, "RIGHT", 4, 0)
    ownedTabBtn:SetScript("OnClick", function()
        UI.sellSubTab = "OWNED"
        UI.sellScrollOffset = 0
        if Selling then Selling:QueryOwnedAuctions() end
        UI:UpdateSellFooter()
        UI:RefreshSellingList()
    end)
    self.sellOwnedSubBtn = ownedTabBtn

    local refBagBtn = self:BindText(CreateFlatButton(header, 72, 18, "Actualiser"), "Actualiser", "Refresh")
    refBagBtn:SetPoint("RIGHT", -6, 0)
    refBagBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.muted)
    refBagBtn:SetScript("OnClick", function()
        if Selling then
            Selling:ScanBags()
            Selling:QueryOwnedAuctions()
        end
        if UI.sellSubTab == "OWNED" and Core:IsAHOpen() and Scanner and Scanner.mode == "IDLE" then
            Scanner:StartMaterialScan()
        end
    end)

    -- OWNED sub-tab header controls: Annuler undercut (N) + quick filter pills (Tous | UC | Vendus)
    local cancelUCBtn = CreateFlatButton(header, 146, 20, Tr("Annuler undercut (0)", "Cancel undercut (0)"))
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
        { id = "SOLD",     fr = "Vendus", en = "Sold", width = 54 },
        { id = "UNDERCUT", fr = "UC",     en = "UC",   width = 34 },
        { id = "ALL",      fr = "Tous",   en = "All",  width = 42 },
    }
    self.sellOwnedFilterButtons = {}
    local prevF = cancelUCBtn
    for idx, fDef in ipairs(ownedFilterDefs) do
        local fBtn = self:BindText(CreateFlatButton(header, fDef.width, 18, fDef.fr), fDef.fr, fDef.en)
        fBtn:SetPoint("RIGHT", prevF, "LEFT", (idx == 1) and -6 or -3, 0)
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

    local uncheckBtn = self:BindText(CreateFlatButton(header, 50, 18, "Aucun"), "Aucun", "None")
    uncheckBtn:SetPoint("RIGHT", refBagBtn, "LEFT", -4, 0)
    uncheckBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
    uncheckBtn:SetScript("OnClick", function()
        if Selling then Selling:SetAllChecked(false) end
    end)
    self.sellUncheckBtn = uncheckBtn

    local checkBtn = self:BindText(CreateFlatButton(header, 44, 18, "Tout"), "Tout", "All")
    checkBtn:SetPoint("RIGHT", uncheckBtn, "LEFT", -4, 0)
    checkBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.accent, COLORS.muted)
    checkBtn:SetScript("OnClick", function()
        if Selling then Selling:SetAllChecked(true) end
    end)
    self.sellCheckBtn = checkBtn

    -- Discrete toggle: Infobulles prix HV (SalvageSniperDB.enableTooltip)
    local ttLblBtn = CreateFrame("Button", nil, header)
    ttLblBtn:SetSize(104, 18)
    ttLblBtn:SetPoint("RIGHT", checkBtn, "LEFT", -6, 0)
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
    AddCol(colBar, "Composant (Qté)", "Material (Qty)", 32, 214, "LEFT")
    AddCol(colBar, "HV -> Ton prix", "AH -> Your price", 250, 132, "RIGHT")
    AddCol(colBar, "Piles", "Stacks", 386, 68, "CENTER")
    AddCol(colBar, "Net (-5%)", "Net (-5%)", 458, 74, "RIGHT")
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

    local listArea = CreateFrame("Frame", nil, panel)
    listArea:SetPoint("TOPLEFT", 4, -46)
    listArea:SetPoint("BOTTOMRIGHT", -14, 4)
    listArea:EnableMouseWheel(true)
    listArea:SetScript("OnMouseWheel", function(_, delta)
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
    for i = 1, 16 do
        self.sellRows[i] = self:CreateSellingRow(listArea, i)
        self.ownedRows[i] = self:CreateOwnedAuctionRow(listArea, i)
    end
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
    nameText:SetWidth(192)
    nameText:SetJustifyH("LEFT")
    if nameText.SetWordWrap then
        nameText:SetWordWrap(false)
    end
    row.nameText = nameText

    -- Two-line price cell: top = your unit price, bottom = cheapest AH price / status
    local unitText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    unitText:SetPoint("TOPRIGHT", row, "TOPLEFT", 372, -3)
    unitText:SetWidth(146)
    unitText:SetJustifyH("RIGHT")
    row.unitText = unitText

    local marketText = row:CreateFontString(nil, "OVERLAY", FONT_SUB)
    marketText:SetPoint("BOTTOMRIGHT", row, "BOTTOMLEFT", 372, 3)
    marketText:SetWidth(146)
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
            GameTooltip:SetText("Hôtel des Ventes fermé", 0.94, 0.27, 0.27)
            GameTooltip:AddLine("Ouvrez l'Hôtel des Ventes pour annuler cette enchère.", 0.8, 0.8, 0.8, true)
        elseif o.isUndercut then
            GameTooltip:SetText("Enchère dépassée (Undercut)", 0.94, 0.27, 0.27)
            GameTooltip:AddDoubleLine("Ton prix :", Data:FormatMoney(o.unitPrice), 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine("Min. HV actuel :", Data:FormatMoney(o.marketLowest), 0.96, 0.62, 0.04, 1, 1, 1)
            GameTooltip:AddLine("Cliquez pour annuler cette vente (les objets iront dans votre boîte aux lettres).", 0.75, 0.78, 0.82, true)
        else
            GameTooltip:SetText("Annuler cette enchère (1 clic)", 0.96, 0.62, 0.04)
            GameTooltip:AddLine("Votre prix est actuellement le meilleur (ou non scanné). Cliquez pour annuler quand même.", 0.8, 0.8, 0.8, true)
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
                    else
                        GameTooltip:AddDoubleLine(Tr("Statut marché :", "Market status:"), Tr("|cffA3E635Meilleur prix HV|r", "|cffA3E635Lowest AH price|r"), 0.64, 0.90, 0.21, 1, 1, 1)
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
    nameText:SetWidth(188)
    nameText:SetJustifyH("LEFT")
    if nameText.SetWordWrap then
        nameText:SetWordWrap(false)
    end
    row.nameText = nameText

    local priceText = row:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    priceText:SetPoint("LEFT", 250, 0)
    priceText:SetWidth(132)
    priceText:SetJustifyH("RIGHT")
    row.priceText = priceText

    -- Clickable per-row stack size override pill
    local stackBtn = CreateFlatButton(row, 66, 20, "1x1")
    stackBtn:SetPoint("LEFT", 387, 0)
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
    netText:SetPoint("LEFT", 458, 0)
    netText:SetWidth(74)
    netText:SetJustifyH("RIGHT")
    row.netText = netText

    local postBtn = CreateFlatButton(row, 60, 22, "Poster")
    postBtn:SetPoint("LEFT", 537, 0)
    postBtn:SetScript("OnClick", function()
        if row.entry and Selling then
            Selling:PostItem(row.entry, false)
        end
    end)
    postBtn.onEnterTooltip = function(self)
        if not row.entry then return end
        local e = row.entry
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not Core:IsAHOpen() then
            GameTooltip:SetText("Hôtel des Ventes fermé", 0.94, 0.27, 0.27)
            GameTooltip:AddLine("Ouvrez l'Hôtel des Ventes pour mettre en vente.", 0.8, 0.8, 0.8, true)
        elseif e.isSuspicious and not e.manualOverride then
            GameTooltip:SetText("Protection anti-appât active", 0.96, 0.62, 0.04)
            GameTooltip:AddLine("Raison : " .. (e.suspiciousReason or "Prix suspect"), 0.9, 0.9, 0.9)
            GameTooltip:AddLine("Cochez la case à gauche pour valider manuellement ce prix.", 0.75, 0.78, 0.82, true)
        else
            GameTooltip:SetText("Mettre en vente (1 clic)", 0.64, 0.90, 0.21)
            GameTooltip:AddDoubleLine("Prix unitaire :", Data:FormatMoney(e.unitSellPrice), 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine("Piles :", e.stackLabel or "", 0.8, 0.8, 0.8, 1, 1, 1)
            GameTooltip:AddDoubleLine("Revenu net estimé :", Data:FormatMoney(e.totalNet), 0.64, 0.90, 0.21, 1, 1, 1)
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
            GameTooltip:AddDoubleLine(Tr("Ton prix (undercut) :", "Your price (undercut):"), Data:FormatMoney(e.unitSellPrice, false, true), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Revente PNJ :", "Vendor sell:"), Data:FormatMoney(e.sellPrice), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Revenu net (-5% HV) :", "Net payout (-5% AH):"), "|cffA3E635" .. Data:FormatMoney(e.totalNet) .. "|r", 0.64, 0.90, 0.21, 1, 1, 1)
            if e.isSuspicious then
                GameTooltip:AddLine(Tr("Alerte : ", "Warning: ") .. (e.suspiciousReason or Tr("Prix suspect", "Suspicious price")) .. (e.manualOverride and Tr(" (validé manuellement)", " (manually confirmed)") or Tr(" — bloqué par sécurité", " — safety locked")), 0.96, 0.62, 0.04, true)
            end
            GameTooltip:Show()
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
    local total = (self.sellSubTab == "OWNED") and #Selling:GetFilteredOwnedListings() or #Selling.items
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
        self.sellUCUnitBtn.label:SetText(ucMode == "SILVER" and Tr("pa", "s") or Tr("pc", "c"))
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
    local ownedSummary = Selling and Selling:GetOwnedSummary() or nil
    local ucCount = ownedSummary and ownedSummary.undercutCount or 0

    if InCombatLockdown and InCombatLockdown() then
        ApplyDarkBackdrop(self.sellWheelFooter, COLORS.surface, COLORS.danger)
        self.sellWheelFooter.dot:SetColorTexture(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
        self.sellWheelFooter.text:SetTextColor(COLORS.danger[1], COLORS.danger[2], COLORS.danger[3], 1)
        self.sellWheelFooter.text:SetText(Tr("Molette Vente suspendue en combat", "Selling Wheel suspended in combat"))
    elseif Selling and Selling.wheelBindingsActive then
        if isOwned then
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
    elseif not Core:IsAHOpen() then
        ApplyDarkBackdrop(self.sellWheelFooter, COLORS.surface, COLORS.border)
        self.sellWheelFooter.dot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        self.sellWheelFooter.text:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
        self.sellWheelFooter.text:SetText(isOwned and Tr("Molette Annulation en veille — ouvrez l'HV pour annuler", "Cancel Wheel standby — open AH to cancel") or Tr("Molette Vente en veille — ouvrez l'HV pour poster", "Selling Wheel standby — open AH to post"))
    elseif Selling and Selling:IsWheelModeEligible() and mod == "NONE" then
        ApplyDarkBackdrop(self.sellWheelFooter, COLORS.amberFill, COLORS.amber)
        self.sellWheelFooter.dot:SetColorTexture(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        self.sellWheelFooter.text:SetTextColor(COLORS.amber[1], COLORS.amber[2], COLORS.amber[3], 1)
        self.sellWheelFooter.text:SetText(isOwned and Tr("Molette prête : survolez cette fenêtre + Scroll pour annuler un undercut", "Wheel ready: hover this window + Scroll to cancel an undercut") or Tr("Molette Vente prête : survolez cette fenêtre + Scroll pour poster", "Selling Wheel ready: hover this window + Scroll to post"))
    else
        ApplyDarkBackdrop(self.sellWheelFooter, COLORS.surface, COLORS.border)
        self.sellWheelFooter.dot:SetColorTexture(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        self.sellWheelFooter.text:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
        self.sellWheelFooter.text:SetText((isOwned and Tr("Molette Annulation prête (", "Cancel Wheel ready (") or Tr("Molette Vente prête (", "Selling Wheel ready (")) .. modText .. ")")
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
        if soldCount > 0 then
            self.sellSoldLineText:SetText(TrF(
                "Vendu (boîte) : |cff60A5FA%d|r (%d u.)  ->  |cff60A5FA+%s|r nets",
                "Sold (mail): |cff60A5FA%d|r (%d u.)  ->  |cff60A5FA+%s|r net",
                soldCount,
                soldUnits,
                Data:FormatMoney(soldNet)
            ))
        else
            self.sellSoldLineText:SetText(Tr("Vendu (boîte) : 0  ->  |cff6B72800c|r", "Sold (mail): 0  ->  |cff6B72800c|r"))
        end
    end
    if self.sellPocketText then
        self.sellPocketText:SetText(Tr("Sur vous : ", "On hand: ") .. Data:FormatMoney(pocketGold))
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
    if self.sellArbitrageBanner and self.sellSettingsBar then
        if #Selling.arbitrageTips > 0 then
            self.sellArbitrageBanner.text:SetText(Selling.arbitrageTips[1].text)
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
    local ahOpen = Core:IsAHOpen()
    if self.sellBagsSubBtn and self.sellOwnedSubBtn then
        self.sellBagsSubBtn.label:SetText(TrF("En sacs (%d)", "In bags (%d)", #Selling.items))
        if undercutCount > 0 then
            self.sellOwnedSubBtn.label:SetText(TrF("En vente (%d · |cffEF4444%d|r)", "Listed (%d · |cffEF4444%d|r)", ownedListings, undercutCount))
        else
            self.sellOwnedSubBtn.label:SetText(TrF("En vente HV (%d)", "Listed AH (%d)", ownedListings))
        end
        if isOwnedView then
            self.sellBagsSubBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
            self.sellOwnedSubBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
        else
            self.sellBagsSubBtn:SetStyle(COLORS.accentFill, COLORS.accentHover, COLORS.accent, COLORS.accent, COLORS.accent)
            self.sellOwnedSubBtn:SetStyle(COLORS.bg, COLORS.rowHover, COLORS.border, COLORS.muted, COLORS.muted)
        end
    end

    if self.sellCheckBtn and self.sellUncheckBtn then
        if isOwnedView then
            self.sellCheckBtn:Hide()
            self.sellUncheckBtn:Hide()
            if self.sellTTLblBtn then self.sellTTLblBtn:Hide() end
            if self.sellTooltipCheck then self.sellTooltipCheck:Hide() end
            if self.sellCancelUCBtn then
                self.sellCancelUCBtn:Show()
                self.sellCancelUCBtn.label:SetText(TrF("Annuler undercut (%d)", "Cancel undercut (%d)", undercutCount))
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
        else
            self.sellCheckBtn:Show()
            self.sellUncheckBtn:Show()
            if self.sellTTLblBtn then self.sellTTLblBtn:Show() end
            if self.sellTooltipCheck then self.sellTooltipCheck:Show() end
            if self.sellCancelUCBtn then self.sellCancelUCBtn:Hide() end
            if self.sellOwnedFilterButtons then
                for _, fBtn in pairs(self.sellOwnedFilterButtons) do
                    fBtn:Hide()
                end
            end
        end
    end

    if self.sellBagsColBar and self.sellOwnedColBar then
        if isOwnedView then
            self.sellBagsColBar:Hide()
            self.sellOwnedColBar:Show()
        else
            self.sellBagsColBar:Show()
            self.sellOwnedColBar:Hide()
        end
    end

    local visible = self:GetVisibleSellRowCount()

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
                    row.timeText:SetText("|cff60A5FA" .. (o.timeLeftLabel or Tr("En route", "In transit")) .. "|r")
                    row.netText:SetText("|cff60A5FA+" .. Data:FormatMoney(o.totalNet) .. "|r")
                    row.cancelBtn:Hide()
                    row.soldBadge:SetText(Tr("|cff4ADE80VENDU|r", "|cff4ADE80SOLD|r"))
                    row.soldBadge:Show()
                else
                    if o.isUndercut and o.marketLowest and o.marketLowest > 0 then
                        row.marketText:SetText("|cffEF4444Min: " .. Data:FormatMoney(o.marketLowest, false, showExactCopper) .. "|r")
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
                row.postBtn.label:SetText(Tr("Bloqué", "Locked"))
                row.postBtn:SetStyle(COLORS.amberFill, COLORS.amberFill, COLORS.amber, COLORS.amber, COLORS.amber)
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
