-- GearStash: the gear in your bank, shown next to the character panel's slot flyout.
--
-- The bank can only be read while it's open, so each visit saves a snapshot per character
-- (GearStashDB.chars[key].bank). Hovering a slot's flyout then lists the snapshot's items that
-- fit that slot, with the equipment sets each one belongs to. Look only: nothing is equipped
-- or moved from here.

local ADDON = ...

local SIZE, GAP, COLS, PAD = 30, 4, 5, 8
local GRACE = 0.3   -- s the strip stays after the flyout closes, so the mouse can cross over

-- Inventory slot -> the item types that go in it.
local SLOT_TYPES = {
  [1] = { "INVTYPE_HEAD" },
  [2] = { "INVTYPE_NECK" },
  [3] = { "INVTYPE_SHOULDER" },
  [4] = { "INVTYPE_BODY" },
  [5] = { "INVTYPE_CHEST", "INVTYPE_ROBE" },
  [6] = { "INVTYPE_WAIST" },
  [7] = { "INVTYPE_LEGS" },
  [8] = { "INVTYPE_FEET" },
  [9] = { "INVTYPE_WRIST" },
  [10] = { "INVTYPE_HAND" },
  [11] = { "INVTYPE_FINGER" },
  [12] = { "INVTYPE_FINGER" },
  [13] = { "INVTYPE_TRINKET" },
  [14] = { "INVTYPE_TRINKET" },
  [15] = { "INVTYPE_CLOAK" },
  [16] = { "INVTYPE_WEAPON", "INVTYPE_2HWEAPON", "INVTYPE_WEAPONMAINHAND" },
  [17] = { "INVTYPE_WEAPONOFFHAND", "INVTYPE_SHIELD", "INVTYPE_HOLDABLE", "INVTYPE_WEAPON" },
  [18] = { "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN", "INVTYPE_RELIC" },
  [19] = { "INVTYPE_TABARD" },
}
local GEAR = {}   -- every item type worth saving
for _, types in pairs(SLOT_TYPES) do
  for _, t in ipairs(types) do GEAR[t] = true end
end

local me                -- this character's saved record
local bankOpen = false

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
-- Forever: first names aren't unique, UnitName gives the surname as its second value.
local function CharKey()
  local name, surname = UnitName("player")
  if not name or name == UNKNOWNOBJECT then return nil end
  if surname and surname ~= "" then name = name .. " " .. surname end
  return (GetRealmName() or "?") .. "/" .. name
end

local function Me()
  if me then return me end
  local key = GearStashDB and CharKey()
  if not key then return nil end
  GearStashDB.chars[key] = GearStashDB.chars[key] or { bank = {} }
  me = GearStashDB.chars[key]
  return me
end

---------------------------------------------------------------------------
-- Reading the bank (same bag numbering as CraftBatch, checked on Forever)
---------------------------------------------------------------------------
-- Forever: the backpack (0), the bags, the reagent bag, and after those the bank tabs.
local function LastBag()
  local inv = Constants and Constants.InventoryConstants
  return (NUM_BAG_SLOTS or 4) + (inv and inv.NumReagentBagSlots or 0)
end

local function BankBags()
  local inv = Constants and Constants.InventoryConstants
  local n = inv and inv.NumCharacterBankSlots or NUM_BANKBAGSLOTS or 6
  local bags = {}
  if BANK_CONTAINER then bags[1] = BANK_CONTAINER end
  for bag = LastBag() + 1, LastBag() + n do bags[#bags + 1] = bag end
  return bags
end

local function EquipLoc(itemID)
  local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  return get and select(4, get(itemID))
end

local function ScanBank()
  local c = Me()
  if not (c and bankOpen and C_Container) then return end
  local items, slots = {}, 0
  for _, bag in ipairs(BankBags()) do
    local size = C_Container.GetContainerNumSlots(bag) or 0
    slots = slots + size
    for slot = 1, size do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.itemID and info.hyperlink then
        local loc = EquipLoc(info.itemID)
        if loc and GEAR[loc] then
          items[#items + 1] = { link = info.hyperlink, id = info.itemID, loc = loc,
            q = info.quality, icon = info.iconFileID }
        end
      end
    end
  end
  -- (no slots at all: the game didn't hand us the bank, keep the old snapshot)
  if slots > 0 then c.bank, c.at = items, time() end
end

---------------------------------------------------------------------------
-- Equipment sets
---------------------------------------------------------------------------
-- { [itemID] = { "Resto", "Boomy" } }
local function SetsByItem()
  local out = {}
  local S = C_EquipmentSet
  if not (S and S.GetEquipmentSetIDs and S.GetItemIDs) then return out end
  for _, setID in ipairs(S.GetEquipmentSetIDs() or {}) do
    local name = S.GetEquipmentSetInfo and S.GetEquipmentSetInfo(setID)
    name = name or ("Set " .. setID)
    for _, id in pairs(S.GetItemIDs(setID) or {}) do
      if type(id) == "number" and id > 0 then
        local list = out[id] or {}
        out[id] = list
        if list[#list] ~= name then list[#list + 1] = name end   -- (two rings: one entry)
      end
    end
  end
  return out
end

---------------------------------------------------------------------------
-- The strip under the flyout
---------------------------------------------------------------------------
local strip, buttons = nil, {}
local closedAt          -- when the flyout closed while the strip stayed up

local function QualityColor(q)
  local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

local function Button_OnEnter(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetHyperlink(self.link)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("In your bank", 0.4, 0.7, 1)
  if self.sets then
    GameTooltip:AddLine("Equipment set: " .. table.concat(self.sets, ", "), 0.4, 1, 0.4, true)
  end
  GameTooltip:Show()
end

local function GetButton(i)
  local b = buttons[i]
  if b then return b end
  b = CreateFrame("Button", nil, strip)
  b:SetSize(SIZE, SIZE)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.border = b:CreateTexture(nil, "OVERLAY")
  b.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
  b.border:SetBlendMode("ADD")
  b.border:SetPoint("CENTER")
  b.border:SetSize(SIZE * 1.8, SIZE * 1.8)
  b.setMark = b:CreateTexture(nil, "OVERLAY", nil, 2)
  b.setMark:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
  b.setMark:SetSize(12, 12)
  b.setMark:SetPoint("BOTTOMRIGHT", 2, -2)
  b:SetScript("OnEnter", Button_OnEnter)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  buttons[i] = b
  return b
end

local function MakeStrip()
  strip = CreateFrame("Frame", "GearStashStrip", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  strip:SetClampedToScreen(true)
  strip:Hide()
  if strip.SetBackdrop then
    strip:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    strip:SetBackdropColor(0, 0, 0, 0.9)
  end
  strip.title = strip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  strip.title:SetPoint("TOPLEFT", PAD, -PAD)
  strip.title:SetJustifyH("LEFT")
  -- Stays up while the mouse is on it, so its tooltips can be read after the flyout closes.
  strip:SetScript("OnUpdate", function(self)
    if EquipmentFlyoutFrame and EquipmentFlyoutFrame:IsShown() then closedAt = nil return end
    if self:IsMouseOver() then closedAt = nil return end
    closedAt = closedAt or GetTime()
    if GetTime() - closedAt > GRACE then self:Hide() end
  end)
end

local function Fill(slot)
  local fits = {}
  for _, t in ipairs(SLOT_TYPES[slot]) do fits[t] = true end
  if slot == 17 and not (CanDualWield and CanDualWield()) then fits.INVTYPE_WEAPON = nil end

  local c = Me()
  local list = {}
  for _, it in ipairs(c and c.bank or {}) do
    if fits[it.loc] then list[#list + 1] = it end
  end

  if not (c and c.at) then
    strip.title:SetText("Bank: open your bank once on this character")
  elseif #list == 0 then
    return false
  else
    strip.title:SetText("In your bank")
  end

  local sets = SetsByItem()
  for i, it in ipairs(list) do
    local b = GetButton(i)
    local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", PAD + col * (SIZE + GAP), -(PAD + 16 + row * (SIZE + GAP)))
    b.link, b.sets = it.link, sets[it.id]
    b.icon:SetTexture(it.icon or select(5, ((C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant)(it.id)))
    if it.q and it.q >= 2 then
      b.border:SetVertexColor(QualityColor(it.q))
      b.border:Show()
    else
      b.border:Hide()
    end
    b.setMark:SetShown(b.sets ~= nil)
    b:Show()
  end
  for i = #list + 1, #buttons do buttons[i]:Hide() end

  local cols = math.max(1, math.min(COLS, #list))
  local rows = math.ceil(#list / COLS)
  local w = PAD * 2 + cols * SIZE + (cols - 1) * GAP
  strip:SetWidth(math.max(w, strip.title:GetStringWidth() + PAD * 2))
  strip:SetHeight(PAD * 2 + 16 + (rows > 0 and rows * SIZE + (rows - 1) * GAP or 0))
  return true
end

local function OnFlyoutShow(itemButton)
  local slot = itemButton and itemButton.GetID and itemButton:GetID()
  local flyout = EquipmentFlyoutFrame
  if not (slot and SLOT_TYPES[slot] and flyout) then
    if strip then strip:Hide() end
    return
  end
  if not strip then MakeStrip() end
  if not Fill(slot) then strip:Hide() return end
  local anchor = flyout.buttonFrame or flyout
  strip:SetFrameStrata(flyout:GetFrameStrata())
  strip:SetFrameLevel(flyout:GetFrameLevel() + 20)
  strip:ClearAllPoints()
  strip:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, 0)
  closedAt = nil
  strip:Show()
end

if EquipmentFlyout_Show then
  hooksecurefunc("EquipmentFlyout_Show", function(itemButton) pcall(OnFlyoutShow, itemButton) end)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local queued = false
local function ScanSoon()
  if queued then return end
  queued = true
  C_Timer.After(0.3, function() queued = false ScanBank() end)
end

local f = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "BAG_UPDATE_DELAYED",
  "PLAYERBANKSLOTS_CHANGED" }) do
  pcall(f.RegisterEvent, f, e)
end
f:SetScript("OnEvent", function(_, event, arg)
  if event == "ADDON_LOADED" then
    if arg == ADDON then
      GearStashDB = GearStashDB or {}
      GearStashDB.chars = GearStashDB.chars or {}
    end
  elseif event == "BANKFRAME_OPENED" then
    bankOpen = true
    ScanSoon()
  elseif event == "BANKFRAME_CLOSED" then
    -- (no read here: the bank may already be gone, and an empty read would wipe the snapshot)
    bankOpen = false
  elseif bankOpen then
    ScanSoon()
  end
end)
