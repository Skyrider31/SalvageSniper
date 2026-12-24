local addonName, NS = ...

local Tr = NS.Tr
local Data = NS.Data
local Core = NS.Core

local Disenchant = {}
NS.Disenchant = Disenchant

-- ============================================================================
-- Constants & API Compatibility Wrappers (WoW Forever 12.x + Classic Era)
-- ============================================================================
local DISENCHANT_SPELL_ID = 13262
local WEAPON_CLASS_ID = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2
local QUALITY_RARE = (Enum and Enum.ItemQuality and Enum.ItemQuality.Rare) or 3

-- Non-disenchantable equippable/container slots (strictly excluded)
local EXCLUDED_EQUIP_LOCS = {
    [""]            = true,
    INVTYPE_NON_EQUIP = true,
    INVTYPE_BODY    = true, -- Shirt
    INVTYPE_TABARD  = true, -- Tabard
    INVTYPE_BAG     = true, -- Bag
    INVTYPE_AMMO    = true, -- Ammo
    INVTYPE_QUIVER  = true, -- Quiver
}

local function GetContainerNumSlotsCompat(bag)
    if C_Container and C_Container.GetContainerNumSlots then
        return C_Container.GetContainerNumSlots(bag) or 0
    elseif GetContainerNumSlots then
        return GetContainerNumSlots(bag) or 0
    end
    return 0
end

local function GetContainerItemLinkCompat(bag, slot)
    if C_Container and C_Container.GetContainerItemLink then
        return C_Container.GetContainerItemLink(bag, slot)
    elseif GetContainerItemLink then
        return GetContainerItemLink(bag, slot)
    end
    return nil
end

local function IsContainerItemLockedCompat(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        return info and info.isLocked and true or false
    elseif GetContainerItemInfo then
        local _, _, locked = GetContainerItemInfo(bag, slot)
        return locked and true or false
    end
    return false
end

local function GetContainerItemCountAndIDCompat(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if not info then
            return 0, nil
        end
        return info.stackCount or 1, info.itemID
    elseif GetContainerItemInfo then
        local _, count = GetContainerItemInfo(bag, slot)
        local link = GetContainerItemLink and GetContainerItemLink(bag, slot) or nil
        if not link then
            return 0, nil
        end
        local itemID = tonumber(link:match("item:(%d+)"))
        return count or 1, itemID
    end
    return 0, nil
end

local function CountBagMaterials()
    local counts = {}
    local maxBag = Core:GetMaxBagIndex()
    for bag = 0, maxBag do
        local numSlots = GetContainerNumSlotsCompat(bag)
        for slot = 1, numSlots do
            local count, itemID = GetContainerItemCountAndIDCompat(bag, slot)
            if count and count > 0 and itemID then
                local mat = Data.MATERIALS_BY_ID[itemID]
                if mat then
                    counts[mat.key] = (counts[mat.key] or 0) + count
                end
            end
        end
    end
    return counts
end

--- Retrieves localized Disenchant spell name (FR/EN compatible across 12.x and Classic Era).
function Disenchant:GetDisenchantSpellName()
    if C_Spell and C_Spell.GetSpellName then
        local name = C_Spell.GetSpellName(DISENCHANT_SPELL_ID)
        if name and name ~= "" then
            return name
        end
    end
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(DISENCHANT_SPELL_ID)
        if info and info.name and info.name ~= "" then
            return info.name
        end
    end
    if GetSpellInfo then
        local name = GetSpellInfo(DISENCHANT_SPELL_ID)
        if name and name ~= "" then
            return name
        end
    end
    return "Disenchant"
end

-- ============================================================================
-- State
-- ============================================================================
Disenchant.items = {}                 -- Array of disenchantable bag items
Disenchant.checkedState = {}          -- [bag..":"..slot..":"..itemLink] = boolean
Disenchant.secureBtn = nil            -- SalvageSniperDisenchantBtn (SecureActionButtonTemplate)
Disenchant.wheelOwner = nil           -- Dedicated owner frame for ClearOverrideBindings
Disenchant.wheelBindingsActive = false
Disenchant.wheelBoundModifier = nil
Disenchant.pendingWheelClear = false
Disenchant.pendingTargetUpdate = false
Disenchant.isCasting = false
Disenchant.isLooting = false
Disenchant.sessionDisenchanted = 0
Disenchant.needsRescanOnCache = false
Disenchant.lastBagMatCounts = nil     -- Baseline snapshot of enchanting mats in bags for DE loot delta
Disenchant.deLootWindowUntil = 0      -- Active window after a DE cast to attribute bag mat gains
Disenchant.activeDEItem = nil         -- Item currently being disenchanted (ev, sellPrice)
Disenchant.pendingMailMats = {}       -- Enchanting mats actively being looted from mailbox (excluded from DE delta)

-- ============================================================================
-- Secure Action Button & Override Binding Management
-- ============================================================================
function Disenchant:InitSecureButton()
    if self.secureBtn then
        return
    end

    local owner = CreateFrame("Frame", "SalvageSniperDEWheelOwner", UIParent)
    self.wheelOwner = owner

    -- Secure button for mousewheel disenchanting (1 wheel notch = 1 secure macro click)
    local btn = CreateFrame("Button", "SalvageSniperDisenchantBtn", UIParent, "SecureActionButtonTemplate")
    btn:SetSize(1, 1)
    btn:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", -250, -250)
    -- Register BOTH Up and Down so ActionButtonUseKeyDown works in either setting
    btn:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    btn:SetAttribute("type", "macro")
    btn:SetAttribute("macrotext", "")
    btn:Show()
    self.secureBtn = btn
end

--- Builds the exact macrotext to cast Disenchant on a specific (bag, slot).
function Disenchant:BuildMacroText(bag, slot)
    if bag == nil or slot == nil then
        return ""
    end
    local spellName = self:GetDisenchantSpellName()
    return "/cast " .. spellName .. "\n/use " .. tostring(bag) .. " " .. tostring(slot)
end

--- Returns true while a disenchant cast is active or the loot window is open.
function Disenchant:IsBusy()
    if self.isCasting then
        return true
    end
    if UnitCastingInfo and UnitCastingInfo("player") then
        return true
    end
    if self.isLooting or (LootFrame and LootFrame:IsShown()) then
        return true
    end
    return false
end

--- Returns the first checked bag item eligible for mousewheel disenchanting.
function Disenchant:GetFirstCheckedItem()
    for _, item in ipairs(self.items) do
        if item.checked and not item.isLocked then
            return item
        end
    end
    -- Fallback if all checked items are currently locked (keep first checked highlighted)
    for _, item in ipairs(self.items) do
        if item.checked then
            return item
        end
    end
    return nil
end

--- Updates SalvageSniperDisenchantBtn's macrotext to point to the first checked item.
--- Never mutates secure attributes during combat lockdown or while casting/looting.
function Disenchant:UpdateSecureTarget()
    self:InitSecureButton()

    if InCombatLockdown and InCombatLockdown() then
        self.pendingTargetUpdate = true
        return
    end

    -- Spam protection: freeze target while casting or while loot window is open
    if self:IsBusy() then
        self.pendingTargetUpdate = true
        return
    end

    self.pendingTargetUpdate = false
    local target = self:GetFirstCheckedItem()
    if target then
        local macro = self:BuildMacroText(target.bag, target.slot)
        self.secureBtn:SetAttribute("type", "macro")
        self.secureBtn:SetAttribute("macrotext", macro)
    else
        self.secureBtn:SetAttribute("macrotext", "")
    end
end

--- Returns true if all high-level conditions for Disenchant wheel mode are met.
function Disenchant:IsWheelModeEligible()
    if not Core.db or not Core.db.settings or not Core.db.settings.deWheelEnabled then
        return false
    end
    if not (NS.UI and NS.UI.mainFrame and NS.UI.mainFrame:IsShown()) then
        return false
    end
    if NS.UI.activeTab ~= "DISENCHANT" then
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        return false
    end
    return true
end

--- Returns true if override bindings should be active right now.
function Disenchant:ShouldWheelBeBoundNow()
    if not self:IsWheelModeEligible() then
        return false
    end
    local mod = Core.db.settings.deWheelModifier or "CTRL"
    if mod == "NONE" then
        return (MouseIsOver and NS.UI and NS.UI.mainFrame and MouseIsOver(NS.UI.mainFrame)) and true or false
    end
    -- "DIRECT" (free wheel anywhere, no key), "CTRL", "SHIFT"
    return true
end

--- Strictly clears all Disenchant wheel override bindings.
function Disenchant:ClearWheelBindings()
    if InCombatLockdown and InCombatLockdown() then
        self.pendingWheelClear = true
        return
    end
    self.pendingWheelClear = false
    if self.wheelOwner and ClearOverrideBindings then
        ClearOverrideBindings(self.wheelOwner)
    end
    local wasActive = self.wheelBindingsActive
    self.wheelBindingsActive = false
    self.wheelBoundModifier = nil
    if wasActive then
        Core:Debug("Raccourcis DE molette désactivés (ClearOverrideBindings).")
    end
    if NS.UI then
        NS.UI:UpdateDEWheelPassThrough()
        NS.UI:UpdateDEFooter()
        NS.UI:RefreshDisenchantList()
    end
end

--- Synchronizes SetOverrideBindingClick / ClearOverrideBindings for Disenchant mode.
function Disenchant:UpdateWheelBindings()
    self:InitSecureButton()
    self:UpdateSecureTarget()

    if InCombatLockdown and InCombatLockdown() then
        if self.wheelBindingsActive then
            self.pendingWheelClear = true
        end
        if NS.UI then
            NS.UI:UpdateDEFooter()
        end
        return
    end

    if self:ShouldWheelBeBoundNow() then
        local mod = Core.db.settings.deWheelModifier or "CTRL"
        if not self.wheelBindingsActive or self.wheelBoundModifier ~= mod then
            if ClearOverrideBindings then
                ClearOverrideBindings(self.wheelOwner)
            end
            local prefix = ""
            if mod == "CTRL" then
                prefix = "CTRL-"
            elseif mod == "SHIFT" then
                prefix = "SHIFT-"
            end
            if SetOverrideBindingClick then
                SetOverrideBindingClick(self.wheelOwner, true, prefix .. "MOUSEWHEELUP", "SalvageSniperDisenchantBtn", "LeftButton")
                SetOverrideBindingClick(self.wheelOwner, true, prefix .. "MOUSEWHEELDOWN", "SalvageSniperDisenchantBtn", "LeftButton")
                self.wheelBindingsActive = true
                self.wheelBoundModifier = mod
                self.pendingWheelClear = false
                Core:Debug("Raccourcis DE molette activés : " .. prefix .. "MOUSEWHEELUP/DOWN -> SalvageSniperDisenchantBtn")
            end
            if NS.UI then
                NS.UI:UpdateDEWheelPassThrough()
                NS.UI:UpdateDEFooter()
                NS.UI:RefreshDisenchantList()
            end
        end
    else
        if self.wheelBindingsActive or self.pendingWheelClear then
            self:ClearWheelBindings()
        elseif NS.UI then
            NS.UI:UpdateDEWheelPassThrough()
            NS.UI:UpdateDEFooter()
        end
    end
end

-- ============================================================================
-- Bag Scanning & EV vs NPC Valuation
-- ============================================================================
local function MakeSlotKey(bag, slot, itemLink)
    return tostring(bag) .. ":" .. tostring(slot) .. ":" .. tostring(itemLink or "")
end

--- Scans player bags 0..4 for disenchantable items, calculates EV vs NPC sellPrice,
--- preserves manual checkbox selections, and updates secure target.
function Disenchant:ScanBags(forceAutoSelection)
    Core:EnsureDB()
    self:EnsureSessionDB()
    if not self.lastBagMatCounts then
        self.lastBagMatCounts = CountBagMaterials()
    end

    local includeWeaponsJewelry = Core.db.settings.deIncludeWeaponsJewelry and true or false
    local includeRares = Core.db.settings.deIncludeRares and true or false
    local found = {}
    local activeKeys = {}
    local hasUncached = false

    local maxBag = Core:GetMaxBagIndex()
    for bag = 0, maxBag do
        local numSlots = GetContainerNumSlotsCompat(bag)
        for slot = 1, numSlots do
            local itemLink = GetContainerItemLinkCompat(bag, slot)
            if itemLink then
                local itemName, _, itemRarity, itemLevel, _, _, _, _, itemEquipLoc, itemTexture, sellPrice, classID = Data.GetItemInfo(itemLink)

                if not itemName then
                    hasUncached = true
                    local itemID = tonumber(itemLink:match("item:(%d+)"))
                    if itemID then
                        Data.RequestLoadItemDataByID(itemID)
                    end
                else
                    local isEquippable = (classID == Data.ARMOR_CLASS_ID or classID == WEAPON_CLASS_ID)
                        and itemEquipLoc and not EXCLUDED_EQUIP_LOCS[itemEquipLoc]

                    if isEquippable and not Data:IsNonDisenchantable(itemLink) then
                        local isStandardArmor = (classID == Data.ARMOR_CLASS_ID) and (Data.ALLOWED_EQUIP_LOCS[itemEquipLoc] == true)
                        local isExtraArmor = (classID == Data.ARMOR_CLASS_ID) and (Data.ALLOWED_EXTRA_ARMOR_EQUIP_LOCS[itemEquipLoc] == true)
                        local isDisenchantWeapon = (classID == WEAPON_CLASS_ID) and (Data.ALLOWED_WEAPON_EQUIP_LOCS[itemEquipLoc] == true)
                        local snipeWeapons = Core.db and Core.db.settings and Core.db.settings.snipeWeapons and true or false
                        local isGreen = (itemRarity == Data.QUALITY_UNCOMMON)
                        local isRare = (itemRarity == QUALITY_RARE)

                        local passesFilter = false
                        if isGreen then
                            if isStandardArmor or includeWeaponsJewelry or (snipeWeapons and (isDisenchantWeapon or isExtraArmor)) then
                                passesFilter = true
                            end
                        elseif isRare and includeRares then
                            if isStandardArmor or includeWeaponsJewelry then
                                passesFilter = true
                            end
                        end

                        if passesFilter then
                            local bracket = Data:GetBracketForItemLevel(itemLevel)
                            local ev = nil
                            if isRare then
                                -- Rare (Blue) items always yield 100% a Shard and NEVER get the Arcane Salvager bonus
                                ev = Data:CalculateRareEV(itemLevel, Core.db.prices)
                            elseif bracket then
                                ev = Data:CalculateBracketEV(bracket.id, Core.db.prices, isDisenchantWeapon, Core:IsSalvagerEVEnabled())
                            end

                            local npcPrice = sellPrice or 0
                            local isNpcBetter = (ev ~= nil and ev > 0 and ev < npcPrice)
                            local defaultChecked = (ev ~= nil and ev > 0 and ev >= npcPrice)
                            local slotKey = MakeSlotKey(bag, slot, itemLink)
                            activeKeys[slotKey] = true

                            local isChecked
                            if forceAutoSelection or self.checkedState[slotKey] == nil then
                                isChecked = defaultChecked
                                self.checkedState[slotKey] = isChecked
                            else
                                isChecked = self.checkedState[slotKey]
                            end

                            local diff = (ev or 0) - npcPrice
                            found[#found + 1] = {
                                slotKey = slotKey,
                                bag = bag,
                                slot = slot,
                                itemLink = itemLink,
                                itemName = itemName,
                                texture = itemTexture,
                                itemRarity = itemRarity,
                                itemLevel = itemLevel or 0,
                                classID = classID,
                                equipLoc = itemEquipLoc,
                                isStandardGreenArmor = (isGreen and isStandardArmor),
                                bracketId = bracket and bracket.id or nil,
                                bracketLabel = bracket and bracket.label or nil,
                                sellPrice = npcPrice,
                                ev = ev,
                                diff = diff,
                                isNpcBetter = isNpcBetter,
                                checked = isChecked,
                                isLocked = IsContainerItemLockedCompat(bag, slot),
                            }
                        end
                    end
                end
            end
        end
    end

    -- Prune stale checkedState entries for slots whose items were disenchanted or moved
    for k in pairs(self.checkedState) do
        if not activeKeys[k] then
            self.checkedState[k] = nil
        end
    end

    -- Sort: checked items first, then highest net advantage over NPC descending, then bag/slot
    table.sort(found, function(a, b)
        if a.checked ~= b.checked then
            return a.checked
        end
        if a.diff ~= b.diff then
            return a.diff > b.diff
        end
        if a.bag ~= b.bag then
            return a.bag < b.bag
        end
        return a.slot < b.slot
    end)

    self.items = found
    self.needsRescanOnCache = hasUncached

    self:UpdateSecureTarget()

    if NS.UI then
        NS.UI:UpdateTabLabels()
        NS.UI:RefreshDisenchantList()
    end
end

--- Toggles selection for a single bag item and updates secure target.
function Disenchant:ToggleItemChecked(item)
    if not item then
        return
    end
    item.checked = not item.checked
    self.checkedState[item.slotKey] = item.checked
    self:UpdateSecureTarget()
    if NS.UI then
        NS.UI:RefreshDisenchantList()
    end
end

--- Quick-select actions: "AUTO" (EV >= PNJ), "ALL", "NONE".
function Disenchant:ApplyQuickSelect(mode)
    for _, item in ipairs(self.items) do
        if mode == "ALL" then
            item.checked = true
        elseif mode == "NONE" then
            item.checked = false
        else
            -- AUTO: check if EV_DE >= sellPrice
            item.checked = (item.ev ~= nil and item.ev > 0 and item.ev >= (item.sellPrice or 0))
        end
        self.checkedState[item.slotKey] = item.checked
    end

    table.sort(self.items, function(a, b)
        if a.checked ~= b.checked then
            return a.checked
        end
        if a.diff ~= b.diff then
            return a.diff > b.diff
        end
        if a.bag ~= b.bag then
            return a.bag < b.bag
        end
        return a.slot < b.slot
    end)

    self:UpdateSecureTarget()
    if NS.UI then
        NS.UI:RefreshDisenchantList()
    end
end

--- Computes summary metrics for currently selected bag items.
--- @return number selectedCount, number totalEV, number totalSellPrice
function Disenchant:GetSelectionSummary()
    local count = 0
    local totalEV = 0
    local totalSell = 0
    for _, item in ipairs(self.items) do
        if item.checked then
            count = count + 1
            totalEV = totalEV + (item.ev or 0)
            totalSell = totalSell + (item.sellPrice or 0)
        end
    end
    return count, totalEV, totalSell
end

-- ============================================================================
-- Disenchant Session Tracking (Real Looted Mats + Profit vs Material Spend)
-- ============================================================================
local function GetInboxAttachmentMatAndCount(mailIndex, attachIndex)
    if not mailIndex or not attachIndex then
        return nil, 0, false
    end
    local hasAttachment = false
    local itemID = nil
    if GetInboxItemLink then
        local link = GetInboxItemLink(mailIndex, attachIndex)
        if link then
            hasAttachment = true
            itemID = tonumber(link:match("item:(%d+)"))
        end
    end
    local count = nil
    if GetInboxItem then
        local name, r2, r3, r4 = GetInboxItem(mailIndex, attachIndex)
        if name then
            hasAttachment = true
        end
        -- Modern (1.14+ / 12.x): name, itemID, texture, count, quality, canUse
        -- Legacy: name, texture, count, quality, canUse
        if type(r2) == "number" and Data.MATERIALS_BY_ID[r2] then
            itemID = itemID or r2
            count = (type(r4) == "number" and r4 > 0) and r4 or 1
        elseif type(r4) == "number" and r4 > 0 then
            count = r4
        elseif type(r3) == "number" and r3 > 0 then
            count = r3
        end
    end
    if not itemID then
        return nil, 0, hasAttachment
    end
    local mat = Data.MATERIALS_BY_ID[itemID]
    if not mat then
        return nil, 0, hasAttachment
    end
    return mat.key, count or 1, true
end

local function RecordPendingMailMat(matKey, qty)
    if not matKey or not qty or qty <= 0 then
        return
    end
    Disenchant.pendingMailMats = Disenchant.pendingMailMats or {}
    Disenchant.pendingMailMats[#Disenchant.pendingMailMats + 1] = {
        matKey = matKey,
        qty = qty,
        expiresAt = GetTime() + 3.0,
    }
end

local function ConsumePendingMailMats(pending, deltas, now)
    if not pending or #pending == 0 then
        return
    end
    local kept = {}
    for i = 1, #pending do
        local entry = pending[i]
        if entry.expiresAt >= now and entry.qty > 0 then
            local d = deltas[entry.matKey] or 0
            if d > 0 then
                local used = math.min(d, entry.qty)
                deltas[entry.matKey] = d - used
                entry.qty = entry.qty - used
            end
            if entry.qty > 0 then
                kept[#kept + 1] = entry
            end
        end
    end
    Disenchant.pendingMailMats = kept
end

-- Track enchanting materials explicitly taken from the mailbox so players can keep the
-- mailbox open while disenchanting bought gear without counting returned mat auctions as DE loot.
if hooksecurefunc then
    if TakeInboxItem then
        hooksecurefunc("TakeInboxItem", function(mailIndex, attachIndex)
            if not mailIndex then
                return
            end
            if attachIndex then
                local matKey, qty = GetInboxAttachmentMatAndCount(mailIndex, attachIndex)
                if matKey and qty > 0 then
                    RecordPendingMailMat(matKey, qty)
                end
            else
                local maxAttach = ATTACHMENTS_MAX_RECEIVE or 16
                for idx = 1, maxAttach do
                    local matKey, qty, hasAttachment = GetInboxAttachmentMatAndCount(mailIndex, idx)
                    if hasAttachment then
                        if matKey and qty > 0 then
                            RecordPendingMailMat(matKey, qty)
                        end
                        break
                    end
                end
            end
        end)
    end
    if AutoLootMailItem then
        hooksecurefunc("AutoLootMailItem", function(mailIndex)
            if not mailIndex then
                return
            end
            local maxAttach = ATTACHMENTS_MAX_RECEIVE or 16
            for idx = 1, maxAttach do
                local matKey, qty = GetInboxAttachmentMatAndCount(mailIndex, idx)
                if matKey and qty > 0 then
                    RecordPendingMailMat(matKey, qty)
                end
            end
        end)
    end
end

local DE_SALVAGER_IDLE_RESET_SEC = 15 * 60 -- 15 minutes DE inactivity auto-reset for Salvager session
local DE_PENDING_COST_TTL_SEC = 48 * 3600  -- 48 hours TTL for un-disenchanted Sniper buys

local function PrunePendingCostByItem(byItem, nowTs)
    if type(byItem) ~= "table" then
        return {}
    end
    local cutoff = (nowTs or time()) - DE_PENDING_COST_TTL_SEC
    for itemID, q in pairs(byItem) do
        if type(q) ~= "table" then
            byItem[itemID] = nil
        else
            local writeIdx = 1
            for i = 1, #q do
                local e = q[i]
                local price = type(e) == "table" and e.price or (type(e) == "number" and e or nil)
                local ts = type(e) == "table" and (e.ts or nowTs) or nowTs
                if price and price > 0 and ts >= cutoff then
                    q[writeIdx] = { price = price, ts = ts }
                    writeIdx = writeIdx + 1
                end
            end
            for i = writeIdx, #q do
                q[i] = nil
            end
            if #q == 0 then
                byItem[itemID] = nil
            end
        end
    end
    return byItem
end

local function CreateFreshDESession(nowTs, preserveByItem)
    local ts = nowTs or time()
    return {
        disenchanted = 0,
        loot = {},
        expectedEV = 0,
        npcValue = 0,
        spent = 0,
        boughtCount = 0,
        matchedSpent = 0,
        matchedCount = 0,
        pendingCostByItem = (type(preserveByItem) == "table") and PrunePendingCostByItem(preserveByItem, ts) or {},
        startedAt = ts,
        lastActivityAt = ts,
        lastDEAt = 0,
        dateKey = Core:GetDateKey(ts),
    }
end

local function CreateFreshDailyDESession(nowTs)
    local ts = nowTs or time()
    return {
        disenchanted = 0,
        loot = {},
        expectedEV = 0,
        npcValue = 0,
        spent = 0,
        boughtCount = 0,
        matchedSpent = 0,
        matchedCount = 0,
        batches = 0,
        startedAt = ts,
        lastActivityAt = ts,
        dailyKey = Core:GetDailyResetKey(ts),
    }
end

function Disenchant:GetSessionView()
    local v = Core.db and Core.db.settings and Core.db.settings.deSessionView
    if v == "DAILY" then
        return "DAILY"
    end
    return "SALVAGER"
end

function Disenchant:SetSessionView(viewMode)
    Core:EnsureDB()
    Core.db.settings.deSessionView = (viewMode == "DAILY") and "DAILY" or "SALVAGER"
    if NS.UI then
        NS.UI:UpdateDEStatus()
        NS.UI:UpdateDESessionCard()
        if #self.items == 0 then
            NS.UI:RefreshDisenchantList()
        end
    end
end

--- Called when a new Arcane Salvager is placed: starts a fresh 15-min Salvager DE session
--- while preserving pending Sniper FIFO purchase costs AND keeping the Daily (03:00) session intact.
function Disenchant:OnSalvagerPlaced()
    local nowTs = time()
    if self.lastSalvagerResetAt and (nowTs - self.lastSalvagerResetAt) < 30 then
        return false
    end
    self.lastSalvagerResetAt = nowTs

    local cdb = Core:EnsureCharDB()
    self:CheckSessionAutoReset(true)
    local s = cdb.deSession
    local d = cdb.deDailySession

    if type(s) == "table" and (s.disenchanted or 0) > 0 then
        cdb.deSession = CreateFreshDESession(nowTs, s.pendingCostByItem)
        self.sessionDisenchanted = 0
        self.activeDEItem = nil
        self.deLootWindowUntil = 0
        self.lastBagMatCounts = CountBagMaterials()
        if type(d) == "table" then
            d.batches = (d.batches or 0) + 1
        end
        Core:Print(Tr(
            "Nouvelle session DE Salvateur démarrée (session Jour 03h conservée).",
            "Started fresh Salvager DE session (Daily 3 AM session preserved)."
        ))
        if NS.UI then
            NS.UI:UpdateDEStatus()
            NS.UI:UpdateDESessionCard()
            if #self.items == 0 then
                NS.UI:RefreshDisenchantList()
            end
        end
        return true
    elseif type(s) == "table" then
        s.startedAt = nowTs
        s.lastActivityAt = nowTs
        if type(d) == "table" and (d.batches or 0) == 0 then
            d.batches = 1
        end
    end
    return false
end

--- Automatically resets:
---   1) Daily DE session strictly at 03:00 local time (Core:GetDailyResetKey)
---   2) Salvager DE session after >= 15 min of DE inactivity (preserving pendingCostQueue so pre-bought items still match!)
function Disenchant:CheckSessionAutoReset(silent)
    local cdb = Core:EnsureCharDB()
    local nowTs = time()
    local todayKey = Core:GetDateKey(nowTs)
    local dailyKey = Core:GetDailyResetKey(nowTs)
    local didReset = false

    -- 1. Daily (03:00) session auto-reset
    if type(cdb.deDailySession) ~= "table" then
        cdb.deDailySession = CreateFreshDailyDESession(nowTs)
    else
        local ds = cdb.deDailySession
        local dsHasData = ((ds.disenchanted or 0) > 0)
            or ((ds.matchedCount or 0) > 0)
            or ((ds.boughtCount or 0) > 0)
        if ds.dailyKey ~= nil and ds.dailyKey ~= dailyKey then
            cdb.deDailySession = CreateFreshDailyDESession(nowTs)
            if dsHasData and not silent then
                Core:Print(Tr(
                    "Session DE du jour réinitialisée (reset quotidien 03h00 — historique Bilan conservé).",
                    "Daily DE session reset (3:00 AM daily reset — Dashboard history preserved)."
                ))
            end
            didReset = true
        elseif not dsHasData then
            ds.dailyKey = dailyKey
            ds.lastActivityAt = ds.lastActivityAt or nowTs
        end
    end

    -- 2. Salvager (15m) session auto-reset
    if type(cdb.deSession) ~= "table" then
        cdb.deSession = CreateFreshDESession(nowTs)
        self.sessionDisenchanted = 0
        return didReset
    end

    local s = cdb.deSession
    local hasDE = ((s.disenchanted or 0) > 0) or ((s.matchedCount or 0) > 0)
    if not hasDE then
        s.dateKey = todayKey
        s.lastActivityAt = s.lastActivityAt or nowTs
        return didReset
    end

    local lastDE = (s.lastDEAt and s.lastDEAt > 0) and s.lastDEAt or s.lastActivityAt or s.startedAt or nowTs
    local isNewDailyCycle = (Core:GetDailyResetKey(lastDE) ~= dailyKey)
    local isIdleExpired = ((nowTs - lastDE) >= DE_SALVAGER_IDLE_RESET_SEC)

    if isNewDailyCycle or isIdleExpired then
        -- Preserve exact-itemID pending buys (pruned to 48h TTL) so pre-bought Sniper items still match
        cdb.deSession = CreateFreshDESession(nowTs, s.pendingCostByItem)
        self.sessionDisenchanted = 0
        self.activeDEItem = nil
        self.deLootWindowUntil = 0
        self.pendingMailMats = {}
        self.lastBagMatCounts = CountBagMaterials()
        if not silent then
            Core:Print(Tr(
                "Nouvelle session DE Salvateur démarrée (inactif > 15 min — session Jour & Bilan conservés).",
                "Started a fresh Salvager DE session (> 15m idle — Daily session & Dashboard preserved)."
            ))
        end
        return true
    end

    return didReset
end

function Disenchant:EnsureSessionDB()
    local cdb = Core:EnsureCharDB()
    self:CheckSessionAutoReset(false)
    local s = cdb.deSession
    if type(s.loot) ~= "table" then
        s.loot = {}
    end
    -- Drop legacy bracket-only queue (mixed Weapons & Armors); use exact itemID FIFO instead
    s.pendingCostQueue = nil
    if type(s.pendingCostByItem) ~= "table" then
        s.pendingCostByItem = {}
    end
    s.matchedSpent = s.matchedSpent or 0
    s.matchedCount = s.matchedCount or 0
    self.sessionDisenchanted = s.disenchanted or 0

    local d = cdb.deDailySession
    if type(d) ~= "table" then
        d = CreateFreshDailyDESession(time())
        cdb.deDailySession = d
    end
    if type(d.loot) ~= "table" then
        d.loot = {}
    end
    d.matchedSpent = d.matchedSpent or 0
    d.matchedCount = d.matchedCount or 0
    d.batches = d.batches or 0
    return s, d
end

--- Detects enchanting materials gained in bags right after a Disenchant cast (catches
--- auto-loot AND Arcane Salvager bonus procs without relying on fragile chat parsing).
function Disenchant:CollectDELootDelta()
    local current = CountBagMaterials()
    if not self.lastBagMatCounts then
        self.lastBagMatCounts = current
        return false
    end

    local prev = self.lastBagMatCounts
    self.lastBagMatCounts = current

    local deltas = {}
    local hasPositive = false
    for _, mat in ipairs(Data.MATERIALS) do
        local d = (current[mat.key] or 0) - (prev[mat.key] or 0)
        if d ~= 0 then
            deltas[mat.key] = d
            if d > 0 then
                hasPositive = true
            end
        end
    end

    -- Subtract enchanting materials explicitly looted from the mailbox (e.g. returned auctions)
    -- even outside the DE window so they are consumed immediately and never affect a later DE cast.
    local now = GetTime()
    if self.pendingMailMats and #self.pendingMailMats > 0 then
        ConsumePendingMailMats(self.pendingMailMats, deltas, now)
    end

    local inWindow = (now <= (self.deLootWindowUntil or 0))
    local bankOpen = (BankFrame and BankFrame:IsShown()) and true or false
    if (not inWindow) or bankOpen or (not hasPositive) then
        return false
    end

    -- Exclude manual essence combine/split (3 lesser <-> 1 greater) inside the DE window
    for _, pair in ipairs(Data.ESSENCE_PAIRS) do
        local dg = deltas[pair.greaterKey] or 0
        local dl = deltas[pair.lesserKey] or 0
        if (dg > 0 and dl < 0) or (dg < 0 and dl > 0) then
            deltas[pair.greaterKey] = 0
            deltas[pair.lesserKey] = 0
        end
    end

    local s, d = self:EnsureSessionDB()
    local gainedAny = false
    local gainedDeltas = {}
    local gainedNetByMat = {}
    local gainedNet = 0
    for matKey, delta in pairs(deltas) do
        if delta > 0 then
            s.loot[matKey] = (s.loot[matKey] or 0) + delta
            if d and d.loot then
                d.loot[matKey] = (d.loot[matKey] or 0) + delta
            end
            gainedDeltas[matKey] = delta
            local unitP = Data:GetEffectiveMaterialPrice(matKey, Core.db.prices)
                or Data:GetMaterialPrice(matKey, Core.db.prices)
                or 0
            local matNet = math.floor((unitP * delta * Data.AH_TAX_MULTIPLIER) + 0.5)
            gainedNetByMat[matKey] = matNet
            gainedNet = gainedNet + matNet
            gainedAny = true
        end
    end

    if gainedAny then
        local nowTs = time()
        s.lastActivityAt = nowTs
        if d then
            d.lastActivityAt = nowTs
            d.dailyKey = Core:GetDailyResetKey(nowTs)
        end
        if Core.RecordHistoryDELoot then
            Core:RecordHistoryDELoot(gainedDeltas, gainedNet, gainedNetByMat)
        end
        if NS.UI then
            NS.UI:UpdateDESessionCard()
            if #self.items == 0 then
                NS.UI:RefreshDisenchantList()
            end
        end
    end
    return gainedAny
end

--- Computes full Disenchant session summary valued at live AH prices (-5% AH cut).
--- viewMode: "SALVAGER" (15m / Salvager placement) or "DAILY" (03:00 daily reset).
function Disenchant:GetSessionSummary(viewMode)
    local sSalv, sDaily = self:EnsureSessionDB()
    local mode = (viewMode == "DAILY" or viewMode == "SALVAGER") and viewMode or self:GetSessionView()
    local bucket = (mode == "DAILY") and sDaily or sSalv

    local totalUnits = 0
    local totalGross = 0
    local totalNet = 0
    local breakdown = {}

    for _, mat in ipairs(Data.MATERIALS) do
        local qty = (bucket.loot and bucket.loot[mat.key]) or 0
        if qty > 0 then
            local unitPrice = Data:GetEffectiveMaterialPrice(mat.key, Core.db.prices)
                or Data:GetMaterialPrice(mat.key, Core.db.prices)
                or 0
            local gross = unitPrice * qty
            local net = math.floor((gross * Data.AH_TAX_MULTIPLIER) + 0.5)
            totalUnits = totalUnits + qty
            totalGross = totalGross + gross
            totalNet = totalNet + net
            breakdown[#breakdown + 1] = {
                matKey = mat.key,
                itemID = mat.itemID,
                name = Data:GetMaterialDisplayName(mat.key),
                qty = qty,
                unitPrice = unitPrice,
                netValue = net,
            }
        end
    end

    table.sort(breakdown, function(a, b)
        if a.netValue ~= b.netValue then
            return a.netValue > b.netValue
        end
        return a.qty > b.qty
    end)

    local spent = bucket.spent or 0
    local boughtCount = bucket.boughtCount or 0
    local disenchanted = bucket.disenchanted or 0
    local expectedEV = bucket.expectedEV or 0
    local npcValue = bucket.npcValue or 0

    -- Count remaining Sniper purchases not yet disenchanted (exact-itemID FIFO queue on sSalv)
    local pendingBuysCount = 0
    local pendingBuysCost = 0
    if type(sSalv.pendingCostByItem) == "table" then
        PrunePendingCostByItem(sSalv.pendingCostByItem, time())
        for _, q in pairs(sSalv.pendingCostByItem) do
            if type(q) == "table" then
                for _, entry in ipairs(q) do
                    local price = type(entry) == "table" and entry.price or (type(entry) == "number" and entry or nil)
                    if price and price > 0 then
                        pendingBuysCount = pendingBuysCount + 1
                        pendingBuysCost = pendingBuysCost + price
                    end
                end
            end
        end
    end

    -- Cost strictly matched to ACTUALLY disenchanted items by exact itemID (never mixes weapons/armor or crafts!)
    local matchedCount = bucket.matchedCount or 0
    local matchedSpent = bucket.matchedSpent or 0

    local profitVsSpent = (matchedSpent > 0) and (totalNet - matchedSpent) or 0
    local roiPct = (matchedSpent > 0) and ((profitVsSpent / matchedSpent) * 100) or nil
    local luckDelta = (expectedEV > 0 and totalUnits > 0) and (totalNet - expectedEV) or nil
    local luckPct = (luckDelta ~= nil and expectedEV > 0) and ((luckDelta / expectedEV) * 100) or nil

    return {
        viewMode = mode,
        disenchanted = disenchanted,
        salvagerCount = sSalv.disenchanted or 0,
        dailyCount = sDaily.disenchanted or 0,
        batches = sDaily.batches or 0,
        boughtCount = boughtCount,
        spent = spent,
        matchedCount = matchedCount,
        matchedSpent = matchedSpent,
        pendingBuysCount = pendingBuysCount,
        pendingBuysCost = pendingBuysCost,
        expectedEV = expectedEV,
        npcValue = npcValue,
        totalLootUnits = totalUnits,
        totalLootGross = totalGross,
        totalLootNet = totalNet,
        profitVsSpent = profitVsSpent,
        roiPct = roiPct,
        profitVsNpc = totalNet - npcValue,
        luckDelta = luckDelta,
        luckPct = luckPct,
        startedAt = bucket.startedAt or time(),
        breakdown = breakdown,
    }
end

function Disenchant:ResetSession(viewMode, clearPendingQueue)
    local cdb = Core:EnsureCharDB()
    local mode = (viewMode == "DAILY" or viewMode == "SALVAGER") and viewMode or self:GetSessionView()
    local nowTs = time()
    if mode == "DAILY" then
        cdb.deDailySession = CreateFreshDailyDESession(nowTs)
        if clearPendingQueue and type(cdb.deSession) == "table" then
            cdb.deSession.pendingCostByItem = {}
        end
        Core:Print(Tr(
            "Session DE du jour (03h) réinitialisée (l'historique Bilan reste conservé).",
            "Daily DE session (3 AM) reset (Dashboard history is preserved)."
        ))
    else
        local keepByItem = (not clearPendingQueue and type(cdb.deSession) == "table") and cdb.deSession.pendingCostByItem or nil
        cdb.deSession = CreateFreshDESession(nowTs, keepByItem)
        self.sessionDisenchanted = 0
        self.activeDEItem = nil
        self.deLootWindowUntil = 0
        self.pendingMailMats = {}
        self.lastBagMatCounts = CountBagMaterials()
        if clearPendingQueue then
            Core:Print(Tr(
                "Session DE Salvateur + file d'achats en attente réinitialisées (Jour & Bilan conservés).",
                "Salvager DE session + pending buy queue cleared (Daily & Dashboard preserved)."
            ))
        else
            Core:Print(Tr(
                "Nouvelle session DE Salvateur démarrée (session Jour & Bilan conservés).",
                "New Salvager DE session started (Daily session & Dashboard history preserved)."
            ))
        end
    end
    if NS.UI then
        NS.UI:UpdateDEStatus()
        NS.UI:UpdateDESessionCard()
        NS.UI:RefreshDisenchantList()
        if NS.UI.RefreshDashboard then
            NS.UI:RefreshDashboard()
        end
    end
end

-- ============================================================================
-- Game Event Handlers
-- ============================================================================
function Disenchant:OnBagUpdateDelayed()
    self:CollectDELootDelta()
    -- Refresh bag list whenever bags change (if UI initialized)
    if NS.UI and NS.UI.isInitialized then
        self:ScanBags(false)
    end
end

function Disenchant:OnSpellcastStart(unit, _, spellID)
    if Core:IsSecretValue(unit) or unit ~= "player" then
        return
    end
    if Core:IsSecretValue(spellID) then
        return
    end
    if spellID == DISENCHANT_SPELL_ID then
        self.isCasting = true
        self:CollectDELootDelta()
        -- Identify the item currently being disenchanted (locked slot first, fallback first checked)
        self.activeDEItem = nil
        for _, item in ipairs(self.items) do
            if IsContainerItemLockedCompat(item.bag, item.slot) then
                self.activeDEItem = { itemID = item.itemID, ev = item.ev or 0, sellPrice = item.sellPrice or 0, bracketId = item.bracketId, isWeapon = item.isWeapon }
                break
            end
        end
        if not self.activeDEItem then
            local fallback = self:GetFirstCheckedItem()
            if fallback then
                self.activeDEItem = { itemID = fallback.itemID, ev = fallback.ev or 0, sellPrice = fallback.sellPrice or 0, bracketId = fallback.bracketId, isWeapon = fallback.isWeapon }
            end
        end
        if NS.UI then
            NS.UI:UpdateDEStatus()
        end
    end
end

function Disenchant:OnSpellcastStop(unit, _, spellID)
    if Core:IsSecretValue(unit) or unit ~= "player" then
        return
    end
    if Core:IsSecretValue(spellID) then
        return
    end
    if self.isCasting and (spellID == nil or spellID == DISENCHANT_SPELL_ID) then
        self.isCasting = false
        self.activeDEItem = nil
        if not self:IsBusy() and self.pendingTargetUpdate then
            self:UpdateSecureTarget()
        end
        if NS.UI then
            NS.UI:UpdateDEStatus()
            NS.UI:RefreshDisenchantList()
        end
    end
end

function Disenchant:OnSpellcastSucceeded(unit, _, spellID)
    if Core:IsSecretValue(unit) or unit ~= "player" then
        return
    end
    if Core:IsSecretValue(spellID) then
        return
    end
    if spellID == DISENCHANT_SPELL_ID then
        self.isCasting = false
        self.deLootWindowUntil = GetTime() + 4.5
        local s, d = self:EnsureSessionDB()
        local nowTs = time()
        s.disenchanted = (s.disenchanted or 0) + 1
        s.lastActivityAt = nowTs
        s.lastDEAt = nowTs
        s.dateKey = Core:GetDateKey(nowTs)
        self.sessionDisenchanted = s.disenchanted
        if d then
            d.disenchanted = (d.disenchanted or 0) + 1
            d.lastActivityAt = nowTs
            d.dailyKey = Core:GetDailyResetKey(nowTs)
            if (d.batches or 0) == 0 then
                d.batches = 1
            end
        end
        local castEV = 0
        local castNPC = 0
        if self.activeDEItem then
            castEV = self.activeDEItem.ev or 0
            castNPC = self.activeDEItem.sellPrice or 0
            s.expectedEV = (s.expectedEV or 0) + castEV
            s.npcValue = (s.npcValue or 0) + castNPC
            if d then
                d.expectedEV = (d.expectedEV or 0) + castEV
                d.npcValue = (d.npcValue or 0) + castNPC
            end

            -- Pop exact FIFO purchase cost by itemID (never mixes weapons/armor or crafts!)
            local itemID = self.activeDEItem.itemID
            if itemID and type(s.pendingCostByItem) == "table" and type(s.pendingCostByItem[itemID]) == "table" and #s.pendingCostByItem[itemID] > 0 then
                local q = s.pendingCostByItem[itemID]
                local entry = table.remove(q, 1)
                if #q == 0 then
                    s.pendingCostByItem[itemID] = nil
                end
                local cost = type(entry) == "table" and entry.price or (type(entry) == "number" and entry or nil)
                if type(cost) == "number" and cost > 0 then
                    s.matchedSpent = (s.matchedSpent or 0) + cost
                    s.matchedCount = (s.matchedCount or 0) + 1
                    if d then
                        d.matchedSpent = (d.matchedSpent or 0) + cost
                        d.matchedCount = (d.matchedCount or 0) + 1
                    end
                end
            end

            self.activeDEItem = nil
        end
        if Core.RecordHistoryDECast then
            Core:RecordHistoryDECast(castEV, castNPC)
        end
        self:CollectDELootDelta()
        -- Rescan bags cleanly (if loot isn't blocking; otherwise LOOT_CLOSED / BAG_UPDATE_DELAYED will finish it)
        if not self:IsBusy() then
            self:ScanBags(false)
        end
        if NS.UI then
            NS.UI:UpdateDEStatus()
            NS.UI:UpdateDESessionCard()
        end
    end
end

function Disenchant:OnLootOpened()
    self.isLooting = true
    if NS.UI then
        NS.UI:UpdateDEStatus()
    end
end

function Disenchant:OnLootClosed()
    self.isLooting = false
    self:CollectDELootDelta()
    if not self:IsBusy() then
        self:ScanBags(false)
    end
    if NS.UI then
        NS.UI:UpdateDEStatus()
        NS.UI:UpdateDESessionCard()
    end
end

function Disenchant:OnEnterCombat()
    self:ClearWheelBindings()
    if NS.UI then
        NS.UI:UpdateDEStatus()
    end
end

function Disenchant:OnLeaveCombat()
    if self.pendingTargetUpdate then
        self:UpdateSecureTarget()
    end
    self:UpdateWheelBindings()
    if NS.UI then
        NS.UI:UpdateDEStatus()
        NS.UI:RefreshDisenchantList()
    end
end

function Disenchant:OnModifierStateChanged()
    if NS.UI and NS.UI.activeTab == "DISENCHANT" then
        NS.UI:UpdateDEWheelPassThrough()
    end
end

function Disenchant:OnItemInfoReceived()
    if self.needsRescanOnCache and NS.UI and NS.UI.mainFrame and NS.UI.mainFrame:IsShown() then
        self.needsRescanOnCache = false
        self:ScanBags(false)
    end
end

-- Responsive hover polling for "NONE" (window-hover only) DE wheel mode
local deHoverTicker = CreateFrame("Frame")
local deHoverAccum = 0

deHoverTicker:SetScript("OnUpdate", function(_, elapsed)
    if not (Core.db and Core.db.settings and Core.db.settings.deWheelEnabled
        and Core.db.settings.deWheelModifier == "NONE") then
        return
    end
    if not (NS.UI and NS.UI.mainFrame and NS.UI.mainFrame:IsShown() and NS.UI.activeTab == "DISENCHANT") then
        return
    end

    deHoverAccum = deHoverAccum + elapsed
    if deHoverAccum < 0.08 then
        return
    end
    deHoverAccum = 0
    Disenchant:UpdateWheelBindings()
end)
