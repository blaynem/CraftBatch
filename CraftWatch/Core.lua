-- CraftWatch: watches chat channels for people asking for recipes you tagged, and opens
-- a reply window. It never sends anything on its own: a whisper only goes out when you
-- press Enter in the CraftWatch window.

local ADDON, ns = ...
local M = ns.Matcher

local function Print(...)
  print("|cffd9a066CraftWatch|r:", ...)
end
ns.Print = Print

-- WoW Forever can hand addons "secret" chat values (issecretvalue): they can't be read,
-- compared or indexed without an error, so any line carrying one is skipped.
local function IsSecret(v)
  if type(issecretvalue) ~= "function" then return false end
  local ok, s = pcall(issecretvalue, v)
  return ok and s == true
end
ns.IsSecret = IsSecret

local function Str(v)
  if IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
  return v
end
ns.Str = Str

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
-- Words that say "I want something". Words a crafter uses about themselves (lw, craft,
-- make...) are left out on purpose: they'd match crafters' own ads and chatter.
local DEFAULT_REQUEST = {
  "lf", "lfm", "wtb", "buying", "need", "needs", "needing", "looking for", "anyone",
  "anybody", "can someone", "can somebody", "who can", "who makes", "iso",
}
-- Words that say "I'm selling / offering". A line with any of these is never a request.
local DEFAULT_IGNORE = {
  "wts", "selling", "for sale", "lfw", "lf work", "lf job", "lf jobs", "lfj",
  "i can make", "i make", "i can craft", "i craft", "pst for", "tips appreciated", "taking orders",
}
ns.DEFAULT_REQUEST, ns.DEFAULT_IGNORE = DEFAULT_REQUEST, DEFAULT_IGNORE

-- Entries that aren't one recipe: general requests for a leatherworker.
ns.GENERAL_KEY = "general"
local DEFAULT_GENERAL = { "leatherworker", "leatherworking", "lw" }

function ns.InitDB()
  CraftWatchDB = CraftWatchDB or {}
  local db = CraftWatchDB
  db.recipes = db.recipes or {}     -- [recipeID] = { itemID, name, itemName, prof, chars = { [char] = true } }
  db.watch = db.watch or {}         -- [key] = true   (key = recipeID, or ns.GENERAL_KEY)
  db.keywords = db.keywords or {}   -- [key] = { "words", ... } as typed
  db.channels = db.channels or { ["trade"] = true, ["general"] = true } -- lower-case name prefixes
  db.ignorePlayers = db.ignorePlayers or {} -- [lower-case first name or full sender] = true
  db.threads = db.threads or {}     -- see Popup.lua
  db.sales = db.sales or {}         -- how finished chats ended, see Popup.lua
  db.minimap = db.minimap or {}     -- LibDBIcon position / hide
  db.settings = db.settings or {}
  local s = db.settings
  if s.greeting == nil then s.greeting = "yo, i can make that" end
  if s.sound == nil then s.sound = true end
  if s.waitCombat == nil then s.waitCombat = true end
  if s.openOnWhisper == nil then s.openOnWhisper = true end
  s.chatBox = nil -- 0.2.x experiment (hosting the game chat box): removed, chat outside CraftWatch is left alone
  if s.linkNeedsRequest == nil then s.linkNeedsRequest = true end
  if s.paused == nil then s.paused = false end
  if s.quiet == nil then s.quiet = false end
  if s.quietInInstance == nil then s.quietInInstance = true end
  -- Version 1 shipped word lists that caused false alarms: replace them (once).
  if (db.version or 1) < 2 then
    s.request, s.ignore = nil, nil
    s.linkNeedsRequest = true
  end
  db.version = 2
  if s.dedupeMinutes == nil then s.dedupeMinutes = 5 end
  s.request = s.request or { unpack(DEFAULT_REQUEST) }
  s.ignore = s.ignore or { unpack(DEFAULT_IGNORE) }
  if db.keywords[ns.GENERAL_KEY] == nil then db.keywords[ns.GENERAL_KEY] = { unpack(DEFAULT_GENERAL) } end
  ns.db = db
end

-- Pause / quiet changed: update everything that shows it.
function ns.StateChanged()
  if ns.UpdateMinimap then ns.UpdateMinimap() end
  if ns.RefreshSettings then ns.RefreshSettings() end
  if ns.RefreshPopup then ns.RefreshPopup() end
end

-- Quiet: requests are still collected, but no sound and no popup (minimap badge only).
function ns.IsQuiet()
  local s = ns.db.settings
  if s.quiet then return true end
  if s.quietInInstance and IsInInstance then
    local ok, inside = pcall(IsInInstance)
    if ok and not IsSecret(inside) and inside then return true end
  end
  return false
end

---------------------------------------------------------------------------
-- Who am I
---------------------------------------------------------------------------
function ns.CharKey()
  local first, surname = UnitName("player")
  first, surname = Str(first), Str(surname)
  if not first then return nil end
  return surname and (first .. " " .. surname) or first
end

-- Sender as chat gives it ("First Surname" on Forever; "Name-Realm" elsewhere) -> first name, rest.
function ns.SplitSender(sender)
  local first, rest = string.match(sender, "^([^%s%-]+)[%s%-]+(.+)$")
  if first then return first, rest end
  return sender, nil
end

-- A player's class ("ROGUE") from their GUID, or nil (unknown, or a secret value).
function ns.ClassOf(guid)
  if IsSecret(guid) or type(guid) ~= "string" or guid == "" or type(GetPlayerInfoByGUID) ~= "function" then return nil end
  local ok, _, cls = pcall(GetPlayerInfoByGUID, guid)
  if ok and not IsSecret(cls) and type(cls) == "string" and cls ~= "" then return cls end
  return nil
end

-- "ffRRGGBB" for a class, or nil.
function ns.ClassHex(cls)
  if type(cls) ~= "string" then return nil end
  if C_ClassColor and type(C_ClassColor.GetClassColor) == "function" then
    local ok, c = pcall(C_ClassColor.GetClassColor, cls)
    if ok and type(c) == "table" and c.GenerateHexColor then return c:GenerateHexColor() end
  end
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
  if type(c) ~= "table" then return nil end
  return c.colorStr or string.format("ff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
end

function ns.DisplayName(sender)
  local first, rest = ns.SplitSender(sender)
  return rest and (first .. " " .. rest) or first
end

local function IsMe(sender, guid)
  local myGuid = Str(UnitGUID and UnitGUID("player"))
  guid = Str(guid)
  if guid and myGuid then return guid == myGuid end
  local first, surname = UnitName("player")
  first, surname = Str(first), Str(surname)
  local sFirst, sRest = ns.SplitSender(sender)
  if not first or sFirst ~= first then return false end
  return not sRest or not surname or sRest == surname
end

function ns.IsIgnored(sender)
  local first = ns.SplitSender(sender)
  local list = ns.db.ignorePlayers
  return list[sender:lower()] or list[first:lower()] or false
end

---------------------------------------------------------------------------
-- What is watched: built from the saved tags whenever they change.
---------------------------------------------------------------------------
local watchList, words

local function AddTerm(terms, seen, text)
  local t = M.Term(text or "")
  if t ~= "" and not seen[t] then seen[t] = true; terms[#terms + 1] = t end
end

function ns.EntryName(key)
  if key == ns.GENERAL_KEY then return "Any leatherworking request" end
  local r = ns.db.recipes[key]
  return r and (r.itemName or r.name) or ("Recipe " .. tostring(key))
end

function ns.RebuildWatch()
  local db = ns.db
  watchList = {}
  for key in pairs(db.watch) do
    local terms, seen = {}, {}
    local e = { key = key, terms = terms }
    if key ~= ns.GENERAL_KEY then
      local r = db.recipes[key]
      if r then
        e.recipeID, e.itemID = key, r.itemID
        AddTerm(terms, seen, r.name)
        AddTerm(terms, seen, r.itemName)
      end
    end
    for _, k in ipairs(db.keywords[key] or {}) do AddTerm(terms, seen, k) end
    if e.recipeID or #terms > 0 then watchList[#watchList + 1] = e end
  end
  local s = db.settings
  words = { request = M.SplitList(table.concat(s.request, ",")), ignore = M.SplitList(table.concat(s.ignore, ",")),
            linkNeedsRequest = s.linkNeedsRequest }
end

function ns.WatchCount()
  return watchList and #watchList or 0
end

---------------------------------------------------------------------------
-- Channels
---------------------------------------------------------------------------
-- "2. Trade - City" / "Trade - City" -> "trade - city"
function ns.ChannelKey(name)
  name = Str(name)
  if not name then return nil end
  return (name:gsub("^%d+%.%s*", ""):lower())
end

function ns.ChannelWatched(name)
  local key = ns.ChannelKey(name)
  if not key then return false end
  for prefix in pairs(ns.db.channels) do
    if key:sub(1, #prefix) == prefix then return true end
  end
  return false
end

function ns.SetChannelWatched(name, on)
  local key = ns.ChannelKey(name)
  if not key then return end
  if on then
    ns.db.channels[key] = true
  else
    for prefix in pairs(ns.db.channels) do
      if key:sub(1, #prefix) == prefix then ns.db.channels[prefix] = nil end
    end
  end
end

-- Channels you are in: { { id = 2, name = "Trade - City" }, ... }
function ns.JoinedChannels()
  local out = {}
  if type(GetChannelList) ~= "function" then return out end
  local ok, list = pcall(function() return { GetChannelList() } end)
  if not ok then return out end
  for i = 1, #list, 3 do
    local id, name = list[i], Str(list[i + 1])
    if name and not IsSecret(id) then out[#out + 1] = { id = id, name = name } end
  end
  return out
end

---------------------------------------------------------------------------
-- Learning your recipes (while a profession window is open)
---------------------------------------------------------------------------
local T = C_TradeSkillUI

local function ProfessionName()
  if not (T and T.GetBaseProfessionInfo) then return nil end
  local ok, info = pcall(T.GetBaseProfessionInfo)
  if not (ok and type(info) == "table") then return nil end
  return Str(info.parentProfessionName) or Str(info.professionName)
end

local function ItemName(itemID)
  if not (C_Item and C_Item.GetItemInfo) then return nil end
  local ok, name = pcall(C_Item.GetItemInfo, itemID)
  return ok and Str(name) or nil
end

local lastScan, lastKey = 0, nil
local function ScanRecipes()
  if not (ns.db and T and T.GetRecipeSchematic and T.GetRecipeInfo) then return end
  if T.IsTradeSkillLinked and select(2, pcall(T.IsTradeSkillLinked)) == true then return end
  if T.IsNPCCrafting and select(2, pcall(T.IsNPCCrafting)) == true then return end
  if T.IsTradeSkillGuild and select(2, pcall(T.IsTradeSkillGuild)) == true then return end
  local getAll = T.GetAllRecipeIDs or T.GetFilteredRecipeIDs
  if not getAll then return end
  local ok, ids = pcall(getAll)
  if not (ok and type(ids) == "table" and #ids > 0) then return end
  local key = #ids .. ":" .. tostring(ids[1]) .. ":" .. tostring(ids[#ids])
  if key == lastKey and GetTime() - lastScan < 60 then return end
  lastScan, lastKey = GetTime(), key

  local char, prof = ns.CharKey(), ProfessionName() or "Profession"
  local added = 0
  for _, id in ipairs(ids) do
    local okI, info = pcall(T.GetRecipeInfo, id)
    if okI and type(info) == "table" and info.learned then
      local okS, s = pcall(T.GetRecipeSchematic, id, false)
      if okS and type(s) == "table" and type(s.outputItemID) == "number" then
        local r = ns.db.recipes[id]
        if not r then
          r = { chars = {} }
          ns.db.recipes[id] = r
          added = added + 1
        end
        r.itemID, r.prof = s.outputItemID, prof
        r.name = Str(s.name) or Str(info.name) or r.name
        r.itemName = ItemName(s.outputItemID) or r.itemName
        if char then r.chars[char] = true end
      end
    end
  end
  if added > 0 then
    Print(string.format("learned %d %s recipe%s. Tag the ones to watch in /cwatch settings.", added, prof,
      added == 1 and "" or "s"))
  end
  ns.RebuildWatch()
  if ns.RefreshSettings then ns.RefreshSettings() end
end

-- Item names that weren't loaded when the recipes were learned.
local function FillItemNames()
  local changed = false
  for _, r in pairs(ns.db.recipes) do
    if not r.itemName and r.itemID then
      local n = ItemName(r.itemID)
      if n then r.itemName, changed = n, true end
    end
  end
  if changed then ns.RebuildWatch() end
  return changed
end

---------------------------------------------------------------------------
-- Chat
---------------------------------------------------------------------------
local recent = {} -- [sender .. text] = time seen

local function Dedupe(sender, text)
  local now = GetTime()
  local window = (ns.db.settings.dedupeMinutes or 5) * 60
  for k, t in pairs(recent) do
    if now - t > window then recent[k] = nil end
  end
  local k = sender:lower() .. "\001" .. M.Normalize(text)
  if recent[k] then return true end
  recent[k] = now
  return false
end

-- Exposed for /cwatch test.
function ns.CheckLine(text, sender, channelName, guid, test)
  if not watchList then ns.RebuildWatch() end
  local hit = M.Check(text, watchList, words)
  if not hit then return false end
  if not test then
    if IsMe(sender, guid) or ns.IsIgnored(sender) or Dedupe(sender, text) then return false end
  end
  ns.OnRequest({ sender = sender, text = text, channel = channelName, key = hit.entry.key,
                 guid = guid,
                 how = hit.how, term = hit.term, test = test })
  return true
end

local function OnChannel(text, sender, channelName, zoneChannelID, baseName, guid)
  text, sender = Str(text), Str(sender)
  if not (text and sender) then return end
  local base = Str(baseName) or Str(channelName)
  if not base then return end
  if ns.OnMyMessage and IsMe(sender, guid) then ns.OnMyMessage(text, base) end
  if ns.db.settings.paused then return end
  local channel = Str(channelName) or base
  local matched = ns.ChannelWatched(base) and ns.CheckLine(text, sender, channel, guid)
  -- Not a request: still note it if it's someone you're in the middle of a craft with.
  if not matched and ns.OnSeen then ns.OnSeen(sender, text, channel) end
end

local function OnWhisper(event, text, who, guid)
  text, who = Str(text), Str(who)
  if not (text and who and ns.OnWhisper) then return end
  ns.OnWhisper(who, text, event == "CHAT_MSG_WHISPER_INFORM", guid)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return end
    ns.InitDB()
    ns.RebuildWatch()
    self:UnregisterEvent("ADDON_LOADED")
    for _, e in ipairs({ "PLAYER_LOGIN", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "CHAT_MSG_CHANNEL",
                         "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM", "PLAYER_REGEN_ENABLED",
                         "GET_ITEM_INFO_RECEIVED", "PLAYER_ENTERING_WORLD" }) do
      self:RegisterEvent(e)
    end
  elseif event == "PLAYER_LOGIN" then
    if ns.SetupMinimap then pcall(ns.SetupMinimap) end
    if ns.RegisterOptionsPanel then pcall(ns.RegisterOptionsPanel) end
    for _, r in pairs(ns.db.recipes) do
      if not r.itemName and r.itemID and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, r.itemID)
      end
    end
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
    C_Timer.After(1, function() pcall(ScanRecipes) end)
  elseif event == "CHAT_MSG_CHANNEL" then
    local text, sender, _, channelName, _, _, zoneChannelID, _, baseName, _, _, guid = ...
    local ok, err = pcall(OnChannel, text, sender, channelName, zoneChannelID, baseName, guid)
    if not ok and ns.db.settings.debug and not IsSecret(err) then Print("error:", tostring(err)) end
  elseif event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_WHISPER_INFORM" then
    local text, who, _, _, _, _, _, _, _, _, _, guid = ...
    pcall(OnWhisper, event, text, who, guid)
  elseif event == "PLAYER_REGEN_ENABLED" then
    if ns.OnCombatEnd then ns.OnCombatEnd() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    ns.StateChanged() -- in or out of an instance: quiet may have changed
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if FillItemNames() and ns.RefreshSettings then ns.RefreshSettings() end
  end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function Help()
  Print("commands:")
  print("  /cwatch - open or close the reply window")
  print("  /cwatch settings - recipes, keywords, channels, greeting")
  print("  /cwatch messages - your saved chat messages")
  print("  /cwatch channels - list your channels and which are watched")
  print("  /cwatch pause - stop or resume watching")
  print("  /cwatch quiet - collect requests without sound or popup")
  print("  /cwatch test - show a made-up request, to try the window")
end

-- Not "/cw": Forever uses /cw to whisper a "First Surname" name (clicking a name or Whisper on a
-- portrait puts "/cw Name" in the chat box). Taking it breaks every whisper.
SLASH_CRAFTWATCH1, SLASH_CRAFTWATCH2 = "/cwatch", "/craftwatch"
SlashCmdList.CRAFTWATCH = function(msg)
  local cmd = (msg or ""):lower():match("^%s*(%S*)") or ""
  if cmd == "" then
    ns.TogglePopup()
  elseif cmd == "settings" or cmd == "config" or cmd == "options" then
    ns.ToggleSettings()
  elseif cmd == "messages" or cmd == "msg" then
    ns.ToggleMessages()
  elseif cmd == "channels" then
    Print("your channels (watched ones in green):")
    for _, c in ipairs(ns.JoinedChannels()) do
      local on = ns.ChannelWatched(c.name)
      print(string.format("  %s%d. %s|r%s", on and "|cff40ff40" or "|cff999999", c.id, c.name, on and "" or " (not watched)"))
    end
    print("  Tick channels in /cwatch settings > Channels.")
  elseif cmd == "pause" then
    ns.db.settings.paused = not ns.db.settings.paused
    Print(ns.db.settings.paused and "paused: chat is not being watched." or "watching chat again.")
    ns.StateChanged()
  elseif cmd == "quiet" then
    ns.db.settings.quiet = not ns.db.settings.quiet
    Print(ns.db.settings.quiet and "quiet: requests are collected without sound or popup."
      or "quiet off: requests pop up again.")
    ns.StateChanged()
  elseif cmd == "test" then
    ns.Test()
  elseif cmd == "debug" then
    ns.db.settings.debug = not ns.db.settings.debug
    Print("debug", ns.db.settings.debug and "on" or "off")
  else
    Help()
  end
end

-- A made-up request using the first watched recipe, so the window can be tried.
function ns.Test()
  if not watchList then ns.RebuildWatch() end
  local e = watchList[1]
  local text
  if e and e.itemID then
    local link
    if C_Item and C_Item.GetItemInfo then
      local ok, _, l = pcall(C_Item.GetItemInfo, e.itemID)
      link = ok and Str(l) or nil
    end
    text = "LF someone to craft " .. (link or ns.EntryName(e.key)) .. ", have mats + tip"
  elseif e then
    text = "LF " .. ((e.terms[1]) or "leatherworker") .. " please"
  else
    text = "LF leatherworker, anyone?"
    Print("nothing is tagged yet, so this test only shows the window. Tag recipes in /cwatch settings.")
  end
  if not ns.CheckLine(text, "CraftWatch-Test", "Test", nil, true) then
    ns.OnRequest({ sender = "CraftWatch-Test", text = text, channel = "Test", test = true })
  end
end
