-- CraftBatch: what each of your characters has, so the plan knows what is left to buy.
--
-- Saved per character in db.chars[key]:
--   bags  { [itemID] = qty }   read whenever the bags change
--   bank  { [itemID] = qty }   read while the bank is open
--   mail  { [itemID] = qty }   read while the mailbox is open
--   way   { { id, qty, t, wait } }  on its way to the mailbox: AH purchases, cancelled
--         auctions and letters from your other characters, counted from the moment they happen
--   mailMore  letters the mailbox holds that the game didn't show (it lists a limited number)
-- An item must never count as both "on the way" and "in the mail": when the mail shows more of
-- an item than last time, that many are taken off the way list.
-- The character being played uses the game's live bag and bank counts; the saved ones are for
-- when you're on another character.

local ADDON, ns = ...

local ARRIVE = 600          -- s after which AH mail has surely arrived: if it's not in the
                            -- mailbox by then, it was already taken
local ARRIVE_LETTER = 4200  -- the same for a letter from another character (may take an hour)
local FORGET = 30 * 86400   -- the game deletes mail after 30 days

local me                    -- the record of the character being played
local mailOpen, bankOpen = false, false

---------------------------------------------------------------------------
-- Characters
---------------------------------------------------------------------------
-- Forever: first names aren't unique, UnitName gives the surname as its second value.
local function FullName()
  local name, surname = UnitName("player")
  if surname and surname ~= "" then
    local c = Constants and Constants.CharacterNameSeparatorConsts
    return name .. (c and c.CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname, name
  end
  return name, name
end

-- Characters that can mail each other: same realm, ruleset (all of Forever's rulesets can share
-- one realm name) and faction.
local function Group()
  local parts = { GetRealmName() or "?", UnitFactionGroup("player") or "?" }
  local rules = Enum and Enum.GameRule
  if rules and C_GameRules and C_GameRules.IsGameRuleActive then
    for _, k in ipairs({ "HardcoreRuleset", "RPRuleset", "PvPRuleset" }) do
      local ok, on = false, nil
      if rules[k] then ok, on = pcall(C_GameRules.IsGameRuleActive, rules[k]) end
      if ok and on then parts[#parts + 1] = k end
    end
  end
  return table.concat(parts, "/")
end

local function Me()
  if me or not ns.db then return me end
  local full, first = FullName()
  if not full or full == UNKNOWNOBJECT then return nil end
  local group = Group()
  local key = group .. "/" .. full
  local c = ns.db.chars[key]
  if not c then
    c = { bags = {}, bank = {}, mail = {}, way = {} }
    ns.db.chars[key] = c
  end
  c.name, c.first, c.group = full, first, group
  me = c
  return c
end

local function Squash(s) return (tostring(s or ""):gsub("%s+", ""):lower()) end

-- Your character a letter to `recipient` goes to (first name, or name and surname, with or
-- without "-Realm"). nil for anyone else, or a first name that several of them have.
local function FindChar(recipient)
  local own = Me()
  if not own then return nil end
  local to = Squash(recipient)
  for _, want in ipairs({ to, (to:gsub("%-.*$", "")) }) do
    local byFirst, n = nil, 0
    for _, c in pairs(ns.db.chars) do
      if c ~= own and c.group == own.group then
        if Squash(c.name) == want then return c end
        if Squash(c.first) == want then byFirst, n = c, n + 1 end
      end
    end
    if n == 1 then return byFirst end
  end
end

-- /cb forget <name>: stop counting a character (deleted, transferred...).
function ns.ForgetChar(name)
  local want = Squash(name)
  local found, n
  n = 0
  for key, c in pairs(ns.db.chars) do
    if c ~= Me() and (Squash(c.name) == want or Squash(c.first) == want) then found, n = key, n + 1 end
  end
  if n ~= 1 then return nil, n end
  local full = ns.db.chars[found].name
  ns.db.chars[found] = nil
  ns.RefreshPlan()
  return full
end

---------------------------------------------------------------------------
-- On the way to the mailbox
---------------------------------------------------------------------------
local function AddWay(c, itemID, qty, wait)
  if not (c and itemID and qty and qty > 0) then return end
  c.way[#c.way + 1] = { id = itemID, qty = qty, t = time(), wait = wait }
  ns.RefreshPlan()
end

-- Something this character will get by mail: an AH purchase or a cancelled auction.
function ns.OnTheWay(itemID, qty)
  if ns.db then AddWay(Me(), itemID, qty, ARRIVE) end
end

-- `n` of an item showed up in the mailbox: take them off the way list, oldest first.
local function Arrived(c, itemID, n)
  local i = 1
  while n > 0 and i <= #c.way do
    local w = c.way[i]
    if w.id == itemID then
      local take = math.min(n, w.qty)
      w.qty, n = w.qty - take, n - take
    end
    if w.qty <= 0 then table.remove(c.way, i) else i = i + 1 end
  end
end

---------------------------------------------------------------------------
-- Reading the mailbox, bags and bank
---------------------------------------------------------------------------
-- The mailbox's items, how many letters aren't shown, and whether all of it could be read.
local function ReadInbox()
  local shown, total = GetInboxNumItems()
  shown = shown or 0
  local out, complete = {}, true
  for i = 1, shown do
    local _, _, _, _, _, cod, _, hasItem = GetInboxHeaderInfo(i)
    -- (cash on delivery: not yours until you pay for it)
    if hasItem and not (cod and cod > 0) then
      local any = false
      for a = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
        local name, id, _, count, _, _, isCurrency = GetInboxItem(i, a)
        if type(id) ~= "number" and GetInboxItemLink then id = ns.ItemIDFromLink(GetInboxItemLink(i, a)) end
        if isCurrency then any = true
        elseif id then
          any = true
          out[id] = (out[id] or 0) + math.max(1, count or 1)
        elseif name then
          complete = false
        end
      end
      if not any then complete = false end   -- the game hasn't loaded its items yet
    end
  end
  return out, math.max(0, (total or shown) - shown), complete
end

local function ScanMail(try)
  local c = Me()
  if not (c and mailOpen and GetInboxNumItems) then return end
  local now, more, complete = ReadInbox()
  if not complete and (try or 0) < 5 then
    C_Timer.After(0.5, function() ScanMail((try or 0) + 1) end)
    return
  end
  for id, n in pairs(now) do
    local new = n - (c.mail[id] or 0)
    if new > 0 then Arrived(c, id, new) end
  end
  -- With the whole mailbox in view, anything that should have arrived long ago was taken.
  for i = #c.way, 1, -1 do
    local age = time() - c.way[i].t
    if age > FORGET or (more == 0 and complete and age > (c.way[i].wait or ARRIVE)) then table.remove(c.way, i) end
  end
  c.mail, c.mailMore, c.mailAt = now, more > 0 and more or nil, time()
  ns.RefreshPlan()
end

-- Unbound items in the bags first..last (and `extra`). nil if the game shows no slots at all.
local function ReadBags(first, last, extra)
  local out, slots = {}, 0
  local function Read(bag)
    local size = C_Container.GetContainerNumSlots(bag) or 0
    slots = slots + size
    for slot = 1, size do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      -- (bound items can't be sent to the character that needs them)
      if info and info.itemID and not info.isBound then
        out[info.itemID] = (out[info.itemID] or 0) + (info.stackCount or 1)
      end
    end
  end
  for bag = first, last do Read(bag) end
  if extra then Read(extra) end
  return slots > 0 and out or nil
end

-- Forever: the backpack (0), the bags, the reagent bag, and after those the bank tabs.
local function LastBag()
  local inv = Constants and Constants.InventoryConstants
  return (NUM_BAG_SLOTS or 4) + (inv and inv.NumReagentBagSlots or 0)
end

local function ScanBags()
  local c = Me()
  if not (c and C_Container) then return end
  c.bags = ReadBags(0, LastBag()) or c.bags
  if bankOpen then
    local inv = Constants and Constants.InventoryConstants
    local n = inv and inv.NumCharacterBankSlots or NUM_BANKBAGSLOTS or 6
    local bank = ReadBags(LastBag() + 1, LastBag() + n, BANK_CONTAINER)
    if bank then c.bank, c.bankAt = bank, time() end
  end
  ns.RefreshPlan()
end

---------------------------------------------------------------------------
-- What you have
---------------------------------------------------------------------------
local function WayQty(c, itemID)
  local n = 0
  for _, w in ipairs(c.way) do
    if w.id == itemID and time() - w.t <= FORGET then n = n + w.qty end
  end
  return n
end

-- Total over your characters, and where it is: { bags, bank, mail, way = this character's,
-- alts = all others together, chars = { { name, qty, mail } } }.
function ns.Have(itemID)
  local get = (C_Item and C_Item.GetItemCount) or GetItemCount
  local bags = get and get(itemID) or 0
  local total = get and get(itemID, true, false, true) or bags
  local h = { bags = bags, bank = math.max(0, total - bags), mail = 0, way = 0, alts = 0, chars = {} }
  local own = Me()
  if own then
    h.mail, h.way = own.mail[itemID] or 0, WayQty(own, itemID)
    for _, c in pairs(ns.db.chars) do
      if c ~= own and c.group == own.group then
        local mail = (c.mail[itemID] or 0) + WayQty(c, itemID)
        local qty = (c.bags[itemID] or 0) + (c.bank[itemID] or 0) + mail
        if qty > 0 then
          h.alts = h.alts + qty
          h.chars[#h.chars + 1] = { name = c.name, qty = qty, mail = mail }
        end
      end
    end
    table.sort(h.chars, function(a, b) return a.name < b.name end)
  end
  return h.bags + h.bank + h.mail + h.way + h.alts, h
end

-- Why the counts could be off, as a line for the shopping list. nil if they're complete.
function ns.InventoryNote()
  local c = Me()
  if not c then return nil end
  if not c.mailAt then return "Open your mailbox once on this character so its mail is counted." end
  if c.mailMore then
    return string.format("%d more letters don't fit in your mailbox's list: their items aren't counted yet.", c.mailMore)
  end
end

---------------------------------------------------------------------------
-- Letters to your other characters: read when sent, counted once the game confirms.
---------------------------------------------------------------------------
local letter
local function OnSendMail(recipient)
  letter = nil
  if not ns.db or (issecretvalue and issecretvalue(recipient)) then return end
  if GetSendMailCOD and (GetSendMailCOD() or 0) > 0 then return end
  local to = FindChar(recipient)
  if not to then return end
  local items = {}
  for i = 1, ATTACHMENTS_MAX_SEND or 12 do
    local _, id, _, count = GetSendMailItem(i)
    if type(id) ~= "number" then id = ns.ItemIDFromLink(GetSendMailItemLink(i)) end
    if id then items[#items + 1] = { id, math.max(1, count or 1) } end
  end
  letter = { to = to, items = items }
end
if SendMail then hooksecurefunc("SendMail", function(...) pcall(OnSendMail, ...) end) end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
-- Changes come in bursts: read once they settle.
local function Soon(delay, fn)
  local queued = false
  return function()
    if queued then return end
    queued = true
    C_Timer.After(delay, function() queued = false fn() end)
  end
end
local MailSoon, BagsSoon = Soon(0.3, ScanMail), Soon(0.3, ScanBags)

local f = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
  "PLAYERBANKSLOTS_CHANGED", "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_FAILED" }) do
  pcall(f.RegisterEvent, f, e)
end
f:SetScript("OnEvent", function(_, event)
  if event == "MAIL_SHOW" then mailOpen = true
  elseif event == "MAIL_CLOSED" then mailOpen = false
  elseif event == "MAIL_INBOX_UPDATE" then
    if mailOpen then MailSoon() end
  elseif event == "MAIL_SEND_SUCCESS" then
    local l = letter
    letter = nil
    for _, it in ipairs(l and l.items or {}) do AddWay(l.to, it[1], it[2], ARRIVE_LETTER) end
  elseif event == "MAIL_FAILED" then letter = nil
  else
    if event == "BANKFRAME_OPENED" then bankOpen = true
    elseif event == "BANKFRAME_CLOSED" then bankOpen = false end
    BagsSoon()
  end
end)
