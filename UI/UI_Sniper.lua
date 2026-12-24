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
-- Zone 1: Top Action Bar + Wheel Buy Strip + Status Strip (Sniper HV Tab)
-- ============================================================================
function UI:BuildActionBar(parent)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(94)
    bar:SetPoint("TOPLEFT", 10, -6)
    bar:SetPoint("TOPRIGHT", -10, -6)
    self.actionBar = bar

    -- Button: MAJ Compos
    local scanBtn = CreateFlatButton(bar, 98, 28, Tr("MAJ Compos", "Scan Mats"))
    scanBtn:SetPoint("TOPLEFT", 0, 0)
    scanBtn.onEnterTooltip = function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        if Core:IsNeutralAH() then
            GameTooltip:SetText(Tr("HV Neutre — Prix faction verrouillés", "Neutral AH — Faction Prices Locked"), 0.96, 0.62, 0.04)
            GameTooltip:AddLine(Tr("Le scan automatique et manuel des composants est bloqué à l'HV Neutre (Baie-du-Butin / Gadgetzan / Long-Guet) pour ne pas écraser tes prix ni polluer ton historique de faction.", "Automatic and manual material scans are blocked at the Neutral AH (Booty Bay / Gadgetzan / Everlook) so your faction prices and price history stay clean."), 0.85, 0.85, 0.85, true)
            GameTooltip:AddLine(Tr("Le Sniper évalue automatiquement les objets neutres avec tes prix de faction (-5% HV).", "AH Sniper evaluates Neutral gear directly against your cached faction AH prices (-5% AH)."), 0.64, 0.90, 0.21, true)
            GameTooltip:AddLine(Tr("Shift + Clic : forcer quand même un scan des prix neutres (sans polluer l'historique).", "Shift + Click: force a Neutral material scan anyway (without polluting price history)."), 0.65, 0.69, 0.74, true)
        else
            GameTooltip:SetText(TrF("Scanner les %d composants", "Scan all %d materials", #Data.MATERIALS), 0.64, 0.90, 0.21)
            GameTooltip:AddLine(Tr("Récupère le prix unitaire minimum en achat immédiat à l'HV (poussières, éclats, essences inférieures & supérieures).", "Fetches the lowest AH buyout unit price for dusts, shards, lesser & greater essences."), 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end
    scanBtn:SetScript("OnClick", function()
        if Scanner.mode == "MATERIALS" then
            Scanner:StopAll(Tr("Scan composants annulé", "Material scan canceled"))
        else
            local forceNeutral = (IsShiftKeyDown and IsShiftKeyDown()) and true or false
            Scanner:StartMaterialScan(forceNeutral)
        end
    end)
    self.scanBtn = scanBtn

    -- Timestamp badge (hoverable to inspect all material prices)
    local tsFrame = CreateFrame("Frame", nil, bar, BACKDROP_TEMPLATE)
    tsFrame:SetSize(116, 28)
    tsFrame:SetPoint("LEFT", scanBtn, "RIGHT", 4, 0)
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

    -- Toggle pill: Auto-Scan materials on AH open
    local autoScanBtn = self:BindText(CreateFlatButton(bar, 70, 28, "Auto MAJ"), "Auto MAJ", "Auto Scan")
    autoScanBtn:SetPoint("LEFT", tsFrame, "RIGHT", 4, 0)
    autoScanBtn.onEnterTooltip = function(self)
        local active = Core.db and Core.db.settings and Core.db.settings.autoScanMatsOnAH
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetText(Tr("MAJ auto à l'ouverture de l'HV", "Auto-Scan on AH Open"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Met automatiquement à jour le prix de tous les composants (poussières, essences, éclats) dès que vous ouvrez l'Hôtel des Ventes.", "Automatically refreshes all material prices (dusts, essences, shards) whenever you open the Auction House."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(active and Tr("|cffA3E635Activé|r — Cliquez pour désactiver", "|cffA3E635Enabled|r — Click to disable") or Tr("|cff9CA3AFDésactivé|r — Cliquez pour activer", "|cff9CA3AFDisabled|r — Click to enable"), 0.85, 0.85, 0.85)
        GameTooltip:Show()
    end
    autoScanBtn:SetScript("OnClick", function()
        Core:EnsureDB()
        Core.db.settings.autoScanMatsOnAH = not Core.db.settings.autoScanMatsOnAH
        UI:UpdateControls()
    end)
    self.autoScanBtn = autoScanBtn

    -- Toggle pill: Auto-Open SalvageSniper window when opening the AH
    local autoOpenBtn = self:BindText(CreateFlatButton(bar, 68, 28, "Auto-Ouv."), "Auto-Ouv.", "Auto Open")
    autoOpenBtn:SetPoint("LEFT", autoScanBtn, "RIGHT", 4, 0)
    autoOpenBtn.onEnterTooltip = function(self)
        local active = (Core.db and Core.db.settings and Core.db.settings.autoOpenOnAH ~= false)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetText(Tr("Ouverture auto à l'HV", "Auto-Open on AH"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Ouvre automatiquement la fenêtre SalvageSniper dès que vous ouvrez l'Hôtel des Ventes. Désactivez pour l'ouvrir uniquement au clic (bouton HV ou /ss).", "Automatically opens SalvageSniper whenever you open the Auction House. Disable to open it manually (AH button or /ss)."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(active and Tr("|cffA3E635Activé|r — Cliquez pour désactiver", "|cffA3E635Enabled|r — Click to disable") or Tr("|cff9CA3AFDésactivé|r — Cliquez pour activer", "|cff9CA3AFDisabled|r — Click to enable"), 0.85, 0.85, 0.85)
        GameTooltip:Show()
    end
    autoOpenBtn:SetScript("OnClick", function()
        Core:EnsureDB()
        Core.db.settings.autoOpenOnAH = (Core.db.settings.autoOpenOnAH == false)
        UI:UpdateControls()
    end)
    self.autoOpenBtn = autoOpenBtn

    -- Cycle pill: Arcane Salvager EV mode (ALWAYS / AUTO / OFF) — supports Bank Alt sniping
    local salvagerModeBtn = CreateFlatButton(bar, 124, 28, Tr("Salv.: Toujours", "Salv: Always"))
    salvagerModeBtn:SetPoint("LEFT", autoOpenBtn, "RIGHT", 4, 0)
    salvagerModeBtn.onEnterTooltip = function(self)
        local mode = Core:GetSalvagerEVMode()
        local enabled = Core:IsSalvagerEVEnabled()
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetText(Tr("Bonus Arcane Salvager dans l'EV", "Arcane Salvager EV Bonus"), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Applique le bonus +1 max (1-2 -> 1-3, moy. +0.5) sur les poussières & essences des objets VERTS (jamais sur les bleus ni éclats).", "Applies the +1 max bound bonus (1-2 -> 1-3, avg +0.5) on green Dust & Essence (never on rares or shards)."), 0.85, 0.88, 0.92, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("|cffA3E635Toujours|r : idéal Bank Alt (snipe avec EV Salvateur même sans buff).", "|cffA3E635Always|r: ideal for Bank Alts (always includes Salvager EV)."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(Tr("|cffF59E0BAuto|r : actif uniquement quand votre buff / timer Salvateur est en cours.", "|cffF59E0BAuto|r: active only while your Salvager buff / timer is up."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(Tr("|cff9CA3AFOff|r : désenchantement Classic de base (sans feu de camp).", "|cff9CA3AFOff|r: base Classic disenchant EV (no campfire bonus)."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(
            Tr("Mode actuel :", "Current mode:"),
            string.format("%s (%s)", mode, enabled and Tr("|cffA3E635EV +Salvateur|r", "|cffA3E635Salvager ON|r") or Tr("|cff9CA3AFEV Base|r", "|cff9CA3AFBase EV|r")),
            0.7, 0.73, 0.78, 1, 1, 1
        )
        GameTooltip:AddLine(Tr("Cliquez pour changer (Toujours -> Auto -> Off).", "Click to cycle (Always -> Auto -> Off)."), 0.55, 0.58, 0.64)
        GameTooltip:Show()
    end
    salvagerModeBtn:SetScript("OnClick", function()
        Core:CycleSalvagerEVMode()
    end)
    self.salvagerModeBtn = salvagerModeBtn

    -- Button: Start / Stop Sniper
    local sniperBtn = CreateFlatButton(bar, 124, 28, "Start Sniper")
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

    -- Collapsible Header Button (left side; stops before Armor/Weps/Both, min profit, and global margin widgets)
    local toggleHeader = CreateFrame("Button", nil, container)
    toggleHeader:SetHeight(24)
    toggleHeader:SetPoint("TOPLEFT", 0, 0)
    toggleHeader:SetPoint("TOPRIGHT", -424, 0)

    local chevron = toggleHeader:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    chevron:SetPoint("LEFT", 8, 0)
    chevron:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    self.configChevron = chevron

    local headerTitle = self:BindText(toggleHeader:CreateFontString(nil, "OVERLAY", FONT_TEXT), "Tranches d'ilvl", "ilvl Brackets")
    headerTitle:SetPoint("LEFT", chevron, "RIGHT", 6, 0)
    headerTitle:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)

    local activeSummary = toggleHeader:CreateFontString(nil, "OVERLAY", FONT_SUB)
    activeSummary:SetPoint("LEFT", headerTitle, "RIGHT", 6, 0)
    activeSummary:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    self.configSummary = activeSummary

    toggleHeader:SetScript("OnClick", function()
        Core.db.settings.configCollapsed = not Core.db.settings.configCollapsed
        UI:ApplyConfigCollapsedState()
    end)

    -- Global Margin Stepper + Direct Manual Input: Marge: [-] [ 20 % ] [+]
    -- Click value to type any exact % (0..80), +/- or wheel for 5% steps (Shift for 1% steps)
    local marginWidget = CreateFrame("Frame", nil, container)
    marginWidget:SetSize(148, 20)
    marginWidget:SetPoint("TOPRIGHT", -6, -2)
    marginWidget:EnableMouse(true)
    marginWidget:EnableMouseWheel(true)
    self.marginWidget = marginWidget

    -- Minimum Flat Profit Filter (Silver, combined with Margin %): Min: [ 0 (silver coin) ]
    -- 0 = disabled; click to type exact silver amount or scroll (+/-5s, Shift +/-1s)
    local minProfitWidget = CreateFrame("Frame", nil, container)
    minProfitWidget:SetSize(90, 20)
    minProfitWidget:SetPoint("RIGHT", marginWidget, "LEFT", -6, 0)
    minProfitWidget:EnableMouse(true)
    minProfitWidget:EnableMouseWheel(true)
    self.minProfitWidget = minProfitWidget

    local function ShowMinProfitTooltip(owner)
        local curSilver = Core:GetMinProfitSilver()
        local curCopper = curSilver * 100
        GameTooltip:SetOwner(owner, "ANCHOR_TOP")
        if curSilver > 0 then
            GameTooltip:SetText(TrF("Profit minimum (%s)", "Minimum Profit (%s)", Data:FormatMoney(curCopper)), 0.64, 0.90, 0.21)
        else
            GameTooltip:SetText(Tr("Profit minimum (désactivé)", "Minimum Profit (Off)"), 0.64, 0.90, 0.21)
        end
        GameTooltip:AddLine(Tr("Cumulé avec la Marge % : un objet doit respecter la marge % ET rapporter au moins ce montant net.", "Combined with Margin %: an item must satisfy BOTH the margin % AND at least this flat profit."), 0.85, 0.88, 0.92, true)
        GameTooltip:AddLine(Tr("Utile pour ignorer les petits profits qui consomment le temps du Salvateur.", "Useful to skip low-silver flips that eat up Arcane Salvager time."), 0.72, 0.76, 0.82, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("Cliquez pour saisir un montant en pièces d'argent (0 = désactivé, ex. 15 = 15s, 100 = 1g).", "Click to type a silver amount (0 = off, e.g. 15 = 15s, 100 = 1g)."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(Tr("Molette : crans de 5s (Shift + molette : 1s).", "Mousewheel: 5s steps (Shift + wheel: 1s)."), 0.6, 0.63, 0.68, true)
        GameTooltip:Show()
    end

    local function StepMinProfit(dir, tooltipOwner)
        if UI.minProfitEditBox and UI.minProfitEditBox:HasFocus() then
            UI.minProfitEditBox:ClearFocus()
        end
        local step = (IsShiftKeyDown and IsShiftKeyDown()) and 1 or Data.MIN_PROFIT_SILVER_STEP
        Core:AdjustMinProfitSilver(dir, step)
        if GameTooltip:IsOwned(minProfitWidget)
            or (UI.minProfitValueBox and GameTooltip:IsOwned(UI.minProfitValueBox))
            or (UI.minProfitEditBox and GameTooltip:IsOwned(UI.minProfitEditBox))
            or (tooltipOwner and GameTooltip:IsOwned(tooltipOwner)) then
            ShowMinProfitTooltip(tooltipOwner or UI.minProfitValueBox or minProfitWidget)
        end
    end

    minProfitWidget:SetScript("OnMouseWheel", function(_, delta)
        if delta > 0 then
            StepMinProfit(1)
        elseif delta < 0 then
            StepMinProfit(-1)
        end
    end)

    local minValueBox = CreateFrame("Frame", nil, minProfitWidget, BACKDROP_TEMPLATE)
    minValueBox:SetSize(60, 20)
    minValueBox:SetPoint("RIGHT", 0, 0)
    ApplyDarkBackdrop(minValueBox, COLORS.bg, COLORS.border)
    minValueBox:EnableMouse(true)
    minValueBox:EnableMouseWheel(true)

    local silverUnitText = minValueBox:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    silverUnitText:SetPoint("RIGHT", -4, 0)
    silverUnitText:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
    silverUnitText:SetText(Data.COIN_SILVER)

    local minProfitEditBox = CreateFrame("EditBox", nil, minValueBox)
    minProfitEditBox:SetPoint("TOPLEFT", 4, 0)
    minProfitEditBox:SetPoint("BOTTOMRIGHT", silverUnitText, "BOTTOMLEFT", -2, 0)
    minProfitEditBox:SetAutoFocus(false)
    minProfitEditBox:SetNumeric(true)
    minProfitEditBox:SetMaxLetters(4)
    minProfitEditBox:SetJustifyH("RIGHT")
    minProfitEditBox:SetFontObject(FONT_TEXT)
    minProfitEditBox:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    minProfitEditBox:SetText("0")
    minProfitEditBox:EnableMouseWheel(true)

    self.minProfitValueBox = minValueBox
    self.minProfitEditBox = minProfitEditBox

    local function CommitMinProfit(editBox)
        local raw = editBox:GetText() or ""
        local parsed = tonumber(raw)
        if parsed ~= nil then
            Core:SetMinProfitSilver(parsed, false)
        elseif raw == "" then
            Core:SetMinProfitSilver(0, false)
        end
        UI:UpdateMinProfitControl()
    end

    minProfitEditBox:SetScript("OnEditFocusGained", function(self)
        minValueBox:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        self:SetText(tostring(Core:GetMinProfitSilver()))
        self:HighlightText()
    end)
    minProfitEditBox:SetScript("OnEditFocusLost", function(self)
        minValueBox:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        CommitMinProfit(self)
    end)
    minProfitEditBox:SetScript("OnEnterPressed", function(self)
        CommitMinProfit(self)
        self:ClearFocus()
    end)
    minProfitEditBox:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(Core:GetMinProfitSilver()))
        self:ClearFocus()
    end)
    minProfitEditBox:SetScript("OnEnter", function()
        minValueBox:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        ShowMinProfitTooltip(minValueBox)
    end)
    minProfitEditBox:SetScript("OnLeave", function(self)
        if not self:HasFocus() then
            minValueBox:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        end
        GameTooltip:Hide()
    end)
    minProfitEditBox:SetScript("OnMouseWheel", function(_, delta)
        StepMinProfit(delta > 0 and 1 or -1, minValueBox)
    end)

    minValueBox:SetScript("OnMouseDown", function()
        minProfitEditBox:SetFocus()
    end)
    minValueBox:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        ShowMinProfitTooltip(self)
    end)
    minValueBox:SetScript("OnLeave", function(self)
        if not minProfitEditBox:HasFocus() then
            self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        end
        GameTooltip:Hide()
    end)
    minValueBox:SetScript("OnMouseWheel", function(self, delta)
        StepMinProfit(delta > 0 and 1 or -1, self)
    end)

    local minProfitLabel = self:BindText(minProfitWidget:CreateFontString(nil, "OVERLAY", FONT_SUB), "Min:", "Min:")
    minProfitLabel:SetPoint("RIGHT", minValueBox, "LEFT", -4, 0)
    minProfitLabel:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)

    -- 3 distinct segmented filter buttons: Armures | Armes | Les 2 (Armor | Weps | Both)
    self.snipeFilterButtons = {}
    local filterDefs = {
        {
            id = "BOTH",
            fr = "Les 2",
            en = "Both",
            width = 46,
            tipTitleFr = "Armures + Armes (et Bijoux)",
            tipTitleEn = "Armor + Weapons (and Jewelry)",
            tipFr = "Snipe les armures, bijoux/boucliers (EV 75% Poussière) ET lance une passe dédiée pour les armes vertes (EV 75% Essence).",
            tipEn = "Snipes armor, jewelry/shields (75% Dust EV) AND runs a dedicated pass for green weapons (75% Essence EV).",
        },
        {
            id = "WEAPONS",
            fr = "Armes",
            en = "Weps",
            width = 52,
            tipTitleFr = "Armes vertes uniquement (75% Essence)",
            tipTitleEn = "Green Weapons Only (75% Essence)",
            tipFr = "Scan ultra-rapide ciblé uniquement sur les armes vertes désenchantables. Le tableau des tranches affiche directement l'EV Arme en ambre.",
            tipEn = "Ultra-fast scan targeting disenchantable green weapons only. The bracket table displays Weapon EV directly in amber.",
        },
        {
            id = "ARMOR",
            fr = "Armures",
            en = "Armor",
            width = 58,
            tipTitleFr = "Armures vertes uniquement (75% Poussière)",
            tipTitleEn = "Green Armor Only (75% Dust)",
            tipFr = "Snipe uniquement les pièces d'armure verte classiques (Tissu / Cuir / Mailles / Plaques).",
            tipEn = "Snipes classic green armor slots only (Cloth / Leather / Mail / Plate).",
        },
    }
    local prevFilterBtn = nil
    for _, def in ipairs(filterDefs) do
        local fBtn = self:BindText(CreateFlatButton(container, def.width, 20, def.fr), def.fr, def.en)
        if not prevFilterBtn then
            fBtn:SetPoint("RIGHT", minProfitWidget, "LEFT", -8, 0)
        else
            fBtn:SetPoint("RIGHT", prevFilterBtn, "LEFT", -2, 0)
        end
        fBtn.onEnterTooltip = function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(Tr(def.tipTitleFr, def.tipTitleEn), 0.64, 0.90, 0.21)
            GameTooltip:AddLine(Tr(def.tipFr, def.tipEn), 0.85, 0.88, 0.92, true)
            if def.id ~= "ARMOR" then
                GameTooltip:AddLine(Tr("Exclut automatiquement les baguettes/outils craftés non désenchantables.", "Automatically excludes non-disenchantable crafted wands/tools."), 0.68, 0.72, 0.78, true)
            end
            GameTooltip:Show()
        end
        fBtn:SetScript("OnClick", function()
            Core:SetSnipeFilterMode(def.id)
        end)
        self.snipeFilterButtons[def.id] = fBtn
        prevFilterBtn = fBtn
    end

    local function GetMarginWheelOrClickStep()
        return (IsShiftKeyDown and IsShiftKeyDown()) and 1 or Data.GLOBAL_MARGIN_STEP
    end

    local function ShowMarginTooltip(owner)
        GameTooltip:SetOwner(owner, "ANCHOR_TOP")
        GameTooltip:SetText(TrF("Marge globale (%d %%)", "Global Margin (%d%%)", Core:GetGlobalMargin()), 0.64, 0.90, 0.21)
        GameTooltip:AddLine(Tr("Cliquez sur le nombre pour saisir une marge exacte (0 à 80 %) puis Entrée.", "Click the number to type an exact margin (0 to 80%) and press Enter."), 0.85, 0.88, 0.92, true)
        GameTooltip:AddLine(Tr("Molette ou +/- : crans de 5 % (Shift + clic/molette : crans de 1 %).", "Mousewheel or +/-: 5% steps (Shift + click/wheel: 1% steps)."), 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine(Tr("Appliquée immédiatement à toutes les tranches.", "Applied immediately to all brackets."), 0.6, 0.63, 0.68, true)
        GameTooltip:Show()
    end

    local function StepMargin(dir, tooltipOwner)
        if UI.marginEditBox and UI.marginEditBox:HasFocus() then
            UI.marginEditBox:ClearFocus()
        end
        Core:AdjustGlobalMargin(dir, GetMarginWheelOrClickStep())
        if GameTooltip:IsOwned(marginWidget)
            or (UI.marginValueBox and GameTooltip:IsOwned(UI.marginValueBox))
            or (UI.marginEditBox and GameTooltip:IsOwned(UI.marginEditBox))
            or (tooltipOwner and GameTooltip:IsOwned(tooltipOwner)) then
            ShowMarginTooltip(tooltipOwner or UI.marginValueBox or marginWidget)
        end
    end

    marginWidget:SetScript("OnMouseWheel", function(_, delta)
        if delta > 0 then
            StepMargin(1)
        elseif delta < 0 then
            StepMargin(-1)
        end
    end)

    local plusBtn = CreateFlatButton(marginWidget, 20, 20, "+")
    plusBtn:SetPoint("RIGHT", 0, 0)
    plusBtn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    plusBtn:EnableMouseWheel(true)
    plusBtn:SetScript("OnClick", function()
        StepMargin(1, plusBtn)
    end)
    plusBtn:SetScript("OnMouseWheel", function(_, delta)
        StepMargin(delta > 0 and 1 or -1, plusBtn)
    end)
    plusBtn.onEnterTooltip = ShowMarginTooltip
    self.marginPlusBtn = plusBtn

    local valueBox = CreateFrame("Frame", nil, marginWidget, BACKDROP_TEMPLATE)
    valueBox:SetSize(46, 20)
    valueBox:SetPoint("RIGHT", plusBtn, "LEFT", -3, 0)
    ApplyDarkBackdrop(valueBox, COLORS.bg, COLORS.border)
    valueBox:EnableMouse(true)
    valueBox:EnableMouseWheel(true)

    local pctText = valueBox:CreateFontString(nil, "OVERLAY", FONT_TEXT)
    pctText:SetPoint("RIGHT", -5, 0)
    pctText:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
    pctText:SetText("%")

    local marginEditBox = CreateFrame("EditBox", nil, valueBox)
    marginEditBox:SetPoint("TOPLEFT", 4, 0)
    marginEditBox:SetPoint("BOTTOMRIGHT", pctText, "BOTTOMLEFT", -2, 0)
    marginEditBox:SetAutoFocus(false)
    marginEditBox:SetNumeric(true)
    marginEditBox:SetMaxLetters(2)
    marginEditBox:SetJustifyH("RIGHT")
    marginEditBox:SetFontObject(FONT_TEXT)
    marginEditBox:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
    marginEditBox:SetText("20")
    marginEditBox:EnableMouseWheel(true)

    self.marginValueBox = valueBox
    self.marginEditBox = marginEditBox

    local function CommitCustomMargin(editBox)
        local raw = editBox:GetText() or ""
        local parsed = tonumber(raw)
        if parsed ~= nil then
            Core:SetGlobalMargin(parsed, false)
        end
        UI:UpdateMarginControl()
    end

    marginEditBox:SetScript("OnEditFocusGained", function(self)
        valueBox:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        self:SetText(tostring(Core:GetGlobalMargin()))
        self:HighlightText()
    end)
    marginEditBox:SetScript("OnEditFocusLost", function(self)
        valueBox:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        CommitCustomMargin(self)
    end)
    marginEditBox:SetScript("OnEnterPressed", function(self)
        CommitCustomMargin(self)
        self:ClearFocus()
    end)
    marginEditBox:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(Core:GetGlobalMargin()))
        self:ClearFocus()
    end)
    marginEditBox:SetScript("OnEnter", function()
        valueBox:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        ShowMarginTooltip(valueBox)
    end)
    marginEditBox:SetScript("OnLeave", function(self)
        if not self:HasFocus() then
            valueBox:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        end
        GameTooltip:Hide()
    end)
    marginEditBox:SetScript("OnMouseWheel", function(_, delta)
        StepMargin(delta > 0 and 1 or -1, valueBox)
    end)

    valueBox:SetScript("OnMouseDown", function()
        marginEditBox:SetFocus()
    end)
    valueBox:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        ShowMarginTooltip(self)
    end)
    valueBox:SetScript("OnLeave", function(self)
        if not marginEditBox:HasFocus() then
            self:SetBackdropBorderColor(COLORS.border[1], COLORS.border[2], COLORS.border[3], 1)
        end
        GameTooltip:Hide()
    end)
    valueBox:SetScript("OnMouseWheel", function(self, delta)
        StepMargin(delta > 0 and 1 or -1, self)
    end)

    local minusBtn = CreateFlatButton(marginWidget, 20, 20, "-")
    minusBtn:SetPoint("RIGHT", valueBox, "LEFT", -3, 0)
    minusBtn:SetStyle(COLORS.bg, COLORS.accentFill, COLORS.border, COLORS.accent, COLORS.text)
    minusBtn:EnableMouseWheel(true)
    minusBtn:SetScript("OnClick", function()
        StepMargin(-1, minusBtn)
    end)
    minusBtn:SetScript("OnMouseWheel", function(_, delta)
        StepMargin(delta > 0 and 1 or -1, minusBtn)
    end)
    minusBtn.onEnterTooltip = ShowMarginTooltip
    self.marginMinusBtn = minusBtn

    local marginLabel = self:BindText(marginWidget:CreateFontString(nil, "OVERLAY", FONT_SUB), "Marge:", "Margin:")
    marginLabel:SetPoint("RIGHT", minusBtn, "LEFT", -4, 0)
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
            local useSalvager = Core:IsSalvagerEVEnabled()
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(string.format("Tranche ilvl %s (niv. %d-%d)", bracket.label, bracket.minReqLevel, bracket.maxReqLevel), 0.64, 0.90, 0.21)
            GameTooltip:AddLine(
                useSalvager
                    and Tr("Formule Arcane Salvager (-5% taxe HV) :", "Arcane Salvager formula (-5% AH cut):")
                    or Tr("Formule Classic de base (-5% taxe HV) :", "Base Classic formula (-5% AH cut):"),
                0.75, 0.78, 0.82
            )
            for _, comp in ipairs(bracket.components) do
                local matName = Data:GetMaterialDisplayName(comp.key)
                local activeCoeff = useSalvager and comp.coeff or (comp.baseCoeff or comp.coeff)
                local unitP, usedConv = Data:GetEffectiveMaterialPrice(comp.key, Core.db and Core.db.prices)
                local rightStr
                if unitP then
                    rightStr = Data:FormatMoney(unitP * activeCoeff)
                    if usedConv then
                        rightStr = rightStr .. " |cffA3E635(3xInf)|r"
                    end
                else
                    rightStr = "|cffEF4444Manquant|r"
                end
                GameTooltip:AddDoubleLine(
                    string.format("  %.3gx %s", activeCoeff, matName),
                    rightStr,
                    0.9, 0.9, 0.9, 1, 1, 1
                )
            end
            local ev, maxB = Core:GetBracketMetrics(bracket.id, false)
            local minProfitCopper = Core:GetMinProfitCopper()
            local ruleSuffix = (minProfitCopper > 0)
                and string.format("-%d%%, min +%s", Core:GetGlobalMargin(), Data:FormatMoney(minProfitCopper))
                or string.format("-%d%%", Core:GetGlobalMargin())
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(Tr("EV Armure (x0.95)", "Armor EV (x0.95)"), Data:FormatMoney(ev), 0.64, 0.90, 0.21, 1, 1, 1)
            GameTooltip:AddDoubleLine(
                TrF("Achat max Armure (%s)", "Armor Max Buyout (%s)", ruleSuffix),
                (ev and maxB == 0 and minProfitCopper > 0) and Tr("|cffEF4444— (< min)|r", "|cffEF4444— (< min)|r") or Data:FormatMoney(maxB),
                0.9, 0.9, 0.9, 1, 1, 1
            )
            if Core.db and Core.db.settings and Core.db.settings.snipeWeapons then
                local evW, maxW = Core:GetBracketMetrics(bracket.id, true)
                GameTooltip:AddLine(" ")
                GameTooltip:AddDoubleLine(Tr("EV Arme 75% Ess. (x0.95)", "Weapon EV 75% Ess. (x0.95)"), Data:FormatMoney(evW), 0.96, 0.62, 0.04, 1, 1, 1)
                GameTooltip:AddDoubleLine(
                    TrF("Achat max Arme (%s)", "Weapon Max Buyout (%s)", ruleSuffix),
                    (evW and maxW == 0 and minProfitCopper > 0) and Tr("|cffEF4444— (< min)|r", "|cffEF4444— (< min)|r") or Data:FormatMoney(maxW),
                    0.9, 0.9, 0.9, 1, 1, 1
                )
            end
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
    local margin = Core:GetGlobalMargin()
    if self.marginEditBox and not self.marginEditBox:HasFocus() then
        self.marginEditBox:SetText(tostring(margin))
    end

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

function UI:UpdateMinProfitControl()
    local minSilver = Core:GetMinProfitSilver()
    if self.minProfitEditBox then
        if not self.minProfitEditBox:HasFocus() then
            self.minProfitEditBox:SetText(tostring(minSilver))
        end
        if minSilver > 0 then
            self.minProfitEditBox:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        else
            self.minProfitEditBox:SetTextColor(COLORS.muted[1], COLORS.muted[2], COLORS.muted[3], 1)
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

            local filterMode = Core:GetSnipeFilterMode()
            local showWeaponEV = (filterMode == "WEAPONS")
            local ev, maxBuyout, _, isComplete = Core:GetBracketMetrics(bracket.id, showWeaponEV)
            local evStr = Data:FormatMoney(ev)
            if ev and not isComplete then
                evStr = evStr .. " |cffF59E0B*|r"
            end
            if showWeaponEV then
                row.evText:SetText("|cffF59E0B" .. evStr .. "|r")
            else
                row.evText:SetText(evStr)
            end
            if ev and maxBuyout == 0 and Core:GetMinProfitCopper() > 0 then
                row.maxText:SetText("|cff6B7280— (< min)|r")
            elseif showWeaponEV then
                row.maxText:SetText("|cffF59E0B" .. Data:FormatMoney(maxBuyout) .. "|r")
            else
                row.maxText:SetText(Data:FormatMoney(maxBuyout))
            end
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
                GameTooltip:AddDoubleLine(Tr("Recommandation :", "Recommendation:"), "|cffA3E635" .. arb.recommendation .. "|r", 0.75, 0.78, 0.82, 1, 1, 1)
                GameTooltip:AddDoubleLine(
                    Tr("Stock DE (déjà possédé, -5%) :", "Own stock / DE (-5% AH):"),
                    string.format("|cffA3E635%s (+%.1f%%)|r", Data:FormatMoney(arb.netGain, true), arb.gainPct),
                    0.75, 0.78, 0.82, 1, 1, 1
                )
                if arb.flipNetGain ~= nil then
                    local flipCol = (arb.flipNetGain > 0) and "|cffA3E635" or "|cffEF4444"
                    local flipNote = (arb.flipNetGain <= 0) and Tr(" (seuil > 5.3%)", " (needs > 5.3%)") or ""
                    GameTooltip:AddDoubleLine(
                        Tr("Flip achat HV -> revente (-5%) :", "AH buy -> flip resell (-5%):"),
                        string.format("%s%s (%+.1f%%)|r|cff6B7280%s|r", flipCol, Data:FormatMoney(arb.flipNetGain, true), arb.flipRoiPct or 0, flipNote),
                        0.75, 0.78, 0.82, 1, 1, 1
                    )
                end
            elseif arb and arb.action == "EQUAL" then
                GameTooltip:AddDoubleLine(Tr("Recommandation :", "Recommendation:"), Tr("|cff9CA3AFÉquivalent (écart < 2%)|r", "|cff9CA3AFEqual (spread < 2%)|r"), 0.75, 0.78, 0.82, 1, 1, 1)
            else
                GameTooltip:AddLine(Tr("Lancez « MAJ Compos » pour comparer Inférieure et Supérieure.", "Run 'Scan Mats' to compare Lesser and Greater essences."), 0.65, 0.68, 0.73, true)
            end

            if arb and arb.effectiveGreater then
                GameTooltip:AddDoubleLine(Tr("Valeur EV optimale (Sup) :", "Optimal EV value (Greater):"), Data:FormatMoney(arb.effectiveGreater), 0.60, 0.64, 0.70, 0.9, 0.9, 0.9)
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
    statsBadge:RegisterForClicks("LeftButtonUp", "RightButtonUp")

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

        -- Persistent per-character all-time totals
        if Core.charDB and Core.charDB.stats then
            local t = Core.charDB.stats
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(TrF("Cumul total (%s) :", "All-time totals (%s):", Core:GetCharacterName()), 0.80, 0.83, 0.88)
            GameTooltip:AddDoubleLine(
                TrF("  %d objet%s", "  %d item%s", t.count or 0, (t.count or 0) > 1 and "s" or ""),
                TrF("Dépensé %s | Profit |cffA3E635%s|r", "Spent %s | Profit |cffA3E635%s|r", Data:FormatMoney(t.spent or 0), Data:FormatMoney(t.profit or 0, true)),
                0.75, 0.78, 0.82, 1, 1, 1
            )
        end

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(Tr("Clic gauche : ouvrir le Bilan & graphique  |  Clic droit : réinitialiser (Shift = tout)", "Left-click: open Dashboard & graph  |  Right-click: reset (Shift = all-time)"), 0.52, 0.56, 0.62)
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
        if button == "LeftButton" then
            UI:SelectTab("DASHBOARD")
        elseif button == "RightButton" then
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

    -- Clickable Sortable Column Headers
    local colBar = CreateFrame("Frame", nil, panel)
    colBar:SetHeight(18)
    colBar:SetPoint("TOPLEFT", 4, -25)
    colBar:SetPoint("TOPRIGHT", -14, -25)

    self.feedSortButtons = {}

    local function AddSortableFeedCol(sortKey, fr, en, x, width, align, rightClickSortKey)
        local btn = CreateFrame("Button", nil, colBar)
        btn:SetPoint("LEFT", x, 0)
        btn:SetSize(width, 18)
        btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        local fs = btn:CreateFontString(nil, "OVERLAY", FONT_SUB)
        fs:SetAllPoints()
        fs:SetJustifyH(align or "LEFT")
        fs:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

        btn.fs = fs
        btn.sortKey = sortKey
        btn.rightClickSortKey = rightClickSortKey
        btn.labelFr = fr
        btn.labelEn = en

        btn:SetScript("OnEnter", function(self)
            self.fs:SetTextColor(COLORS.text[1], COLORS.text[2], COLORS.text[3], 1)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local title = Tr(self.labelFr, self.labelEn)
            GameTooltip:SetText(TrF("Trier par %s", "Sort by %s", title), 0.64, 0.90, 0.21)
            if self.rightClickSortKey == "DISCOUNT" then
                GameTooltip:AddLine(Tr("Clic gauche : trier par profit en or (croissant / décroissant).", "Left-click: sort by gold profit (asc / desc)."), 0.85, 0.88, 0.92, true)
                GameTooltip:AddLine(Tr("Clic droit : trier par % de marge / remise (croissant / décroissant).", "Right-click: sort by % discount / margin (asc / desc)."), 0.8, 0.8, 0.8, true)
            else
                GameTooltip:AddLine(Tr("Cliquez pour trier (recliquez pour inverser l'ordre).", "Click to sort (click again to reverse order)."), 0.8, 0.8, 0.8, true)
            end
            GameTooltip:AddLine(Tr("L'achat à la molette achète toujours la 1re ligne triée.", "Wheel Fast-Buy always buys the top sorted deal."), 0.55, 0.58, 0.64, true)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function()
            GameTooltip:Hide()
            UI:UpdateFeedSortHeaders()
        end)
        btn:SetScript("OnClick", function(self, mouseBtn)
            if mouseBtn == "RightButton" and self.rightClickSortKey then
                Scanner:SetFeedSort(self.rightClickSortKey)
            else
                Scanner:SetFeedSort(self.sortKey)
            end
        end)

        UI.feedSortButtons[#UI.feedSortButtons + 1] = btn
    end

    AddSortableFeedCol("NAME",   "Objet",         "Item",        6,   254, "LEFT")
    AddSortableFeedCol("ILVL",   "ilvl",          "ilvl",        264, 40,  "CENTER")
    AddSortableFeedCol("BUYOUT", "Achat",         "Buyout",      308, 92,  "RIGHT")
    AddSortableFeedCol("PROFIT", "Profit estimé", "Est. Profit", 404, 116, "RIGHT", "DISCOUNT")

    local actionCol = UI:BindText(colBar:CreateFontString(nil, "OVERLAY", FONT_SUB), "Action", "Action")
    actionCol:SetPoint("LEFT", 526, 0)
    actionCol:SetWidth(72)
    actionCol:SetJustifyH("CENTER")
    actionCol:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)

    self:UpdateFeedSortHeaders()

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
            if self.deal.isWeapon then
                GameTooltip:AddLine(Tr("|cffF59E0BSalvageSniper — Analyse DE Arme (75% Essence)|r", "|cffF59E0BSalvageSniper — Weapon DE Analysis (75% Essence)|r"))
            else
                GameTooltip:AddLine(Tr("|cffA3E635SalvageSniper — Analyse DE|r", "|cffA3E635SalvageSniper — DE Analysis|r"))
            end
            if NS.Tooltip and NS.Tooltip.AppendDEComponentLines then
                NS.Tooltip:AppendDEComponentLines(GameTooltip, self.deal.bracketId, self.deal.isWeapon, false, self.deal.itemLevel)
            end
            local fmtCoins = function(c, s) return Data:FormatMoney(c, s) end
            GameTooltip:AddDoubleLine(Tr("Tranche ilvl :", "ilvl bracket:"), string.format("%d (%s)", self.deal.itemLevel, self.deal.bracketLabel), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("EV nette (-5%) :", "Net EV (-5%):"), fmtCoins(self.deal.ev), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(Tr("Prix d'achat :", "Buyout price:"), fmtCoins(self.deal.buyoutPrice), 0.75, 0.78, 0.82, 1, 1, 1)
            GameTooltip:AddDoubleLine(
                Tr("Profit estimé :", "Est. profit:"),
                string.format("%s |cffA3E635(+%.0f%%)|r", fmtCoins(self.deal.estimatedProfit, true), self.deal.discountPct),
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

function UI:UpdateFeedSortHeaders()
    if not self.feedSortButtons then
        return
    end
    local sortBy, sortDir = Scanner:GetFeedSort()
    local arrow = (sortDir == "ASC") and " ^" or " v"
    for _, btn in ipairs(self.feedSortButtons) do
        local base = Tr(btn.labelFr, btn.labelEn)
        if btn.sortKey == sortBy then
            btn.fs:SetText(base .. arrow)
            btn.fs:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        elseif btn.rightClickSortKey and btn.rightClickSortKey == sortBy then
            btn.fs:SetText(base .. " %" .. arrow)
            btn.fs:SetTextColor(COLORS.accent[1], COLORS.accent[2], COLORS.accent[3], 1)
        else
            btn.fs:SetText(base)
            btn.fs:SetTextColor(COLORS.dim[1], COLORS.dim[2], COLORS.dim[3], 1)
        end
    end
end

function UI:RefreshFeed()
    if not self.isInitialized or not self.emptyText then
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
            local displayName = deal.itemLink or ("|cff1EFF00" .. (deal.itemName or "Objet") .. "|r")
            if deal.isWeapon then
                displayName = "|cffF59E0B[W]|r " .. displayName
            end
            row.nameText:SetText(displayName)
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

