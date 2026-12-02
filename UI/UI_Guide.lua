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

