-- CraftWatch: saved chat messages. Clicking one opens the game's chat box with the channel
-- and text filled in; nothing goes out until you press Enter there. No timers, no repeats,
-- one message per click. Saved per character, since a profession link belongs to its crafter.

local _, ns = ...
local ui = ns.ui

local MAX_MESSAGES = 12
local CHAT_MAX = 255     -- characters the chat box takes, counted as they show
local ROW_H, TOP_H, EDITOR_H = 24, 62, 212

local frame, editor
local rows = {}
local editing -- the message open in the editor

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
-- { list = { { name, channel, text, sentAt }, ... }, last = { text, channel } }
local function Store()
  local key = ns.CharKey()
  if not key then return nil end
  ns.db.messages = ns.db.messages or {}
  local s = ns.db.messages[key]
  if not s then s = { list = {} }; ns.db.messages[key] = s end
  return s
end

local function IndexOf(m)
  local s = Store()
  for i, other in ipairs(s and s.list or {}) do if other == m then return i end end
end

-- One line, no spaces around it.
local function Clean(text)
  return (text:gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Text as it shows in chat: links without the hidden part.
local function Plain(text)
  return (text:gsub("|H.-|h", ""):gsub("|h", ""):gsub("|cn.-:", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
ns.PlainText = Plain

local function Length(text)
  local plain = Plain(Clean(text))
  return strlenutf8 and strlenutf8(plain) or #plain
end

---------------------------------------------------------------------------
-- Channels, by name: the number can differ per character and zone
---------------------------------------------------------------------------
local function BaseName(key) return key:match("^(.-)%s+%-%s") or key end -- "trade - city" -> "trade"

-- The joined channel a saved name means now: that exact one, or one of the same kind.
local function FindChannel(key)
  if not key then return nil end
  local joined = ns.JoinedChannels()
  for _, c in ipairs(joined) do if ns.ChannelKey(c.name) == key then return c end end
  for _, c in ipairs(joined) do
    if BaseName(ns.ChannelKey(c.name)) == BaseName(key) then return c end
  end
end

local function DefaultChannel()
  local c = FindChannel("trade") or ns.JoinedChannels()[1]
  return c and ns.ChannelKey(c.name) or "trade"
end

local function ChannelLabel(key)
  local c = FindChannel(key)
  if c then return c.id .. ". " .. c.name end
  return (key or "?") .. " (not joined)"
end

---------------------------------------------------------------------------
-- Your own channel messages (from Core)
---------------------------------------------------------------------------
function ns.OnMyMessage(text, channel)
  local s = Store()
  local key = ns.ChannelKey(channel)
  if not (s and key) then return end
  s.last = { text = text, channel = key }
  local plain = Plain(Clean(text))
  for _, m in ipairs(s.list) do
    if Plain(Clean(m.text)) == plain and BaseName(m.channel) == BaseName(key) then m.sentAt = time() end
  end
  if frame and frame:IsShown() then ns.RefreshMessages() end
end

---------------------------------------------------------------------------
-- Putting one in the chat box
---------------------------------------------------------------------------
local function PutInChat(m)
  local text = Clean(m.text)
  if text == "" then ns.Print("that message is empty. Click Edit to write it.") return end
  local c = FindChannel(m.channel)
  if not c then ns.Print("you're not in the " .. m.channel .. " channel right now.") return end
  local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
  if type(open) ~= "function" then ns.Print("couldn't open the chat box.") return end
  if ns.ReleaseChatBox then ns.ReleaseChatBox() end -- the reply window may be holding it
  if editor then editor.name:ClearFocus(); editor.text.edit:ClearFocus() end
  -- One frame later, as for replies.
  C_Timer.After(0, function()
    if not pcall(open, "/" .. c.id .. " " .. text, DEFAULT_CHAT_FRAME) then
      ns.Print("couldn't open the chat box.")
      return
    end
    C_Timer.After(0.1, function()
      local eb = ns.GameChatBox()
      local now = eb and ns.ReadBox(eb, "GetText")
      if type(now) == "string" and now ~= "" and not Plain(now):find(Plain(text), 1, true) then
        ns.Print("check the chat box before pressing Enter: the message may have been cut short.")
      end
    end)
  end)
end

---------------------------------------------------------------------------
-- Changing the list
---------------------------------------------------------------------------
local function Edit(m)
  editing = m
  if editor then
    editor.name:ClearFocus(); editor.text.edit:ClearFocus()
    editor.name:SetText(m and m.name or "")
    editor.text.edit:SetText(m and m.text or "")
    editor.delete.sure = nil
    editor.delete:SetText("Delete")
  end
  ns.RefreshMessages()
end

local function Add(text, channel)
  local s = Store()
  if not s then return end
  if #s.list >= MAX_MESSAGES then ns.Print("you can save up to " .. MAX_MESSAGES .. " messages.") return end
  local m = { name = "Message " .. (#s.list + 1), channel = channel or DefaultChannel(), text = text or "" }
  s.list[#s.list + 1] = m
  Edit(m)
end

local function LastMessage()
  local s = Store()
  if s and s.last then return s.last end
  ns.Print("no message from you seen yet. Send it once in a channel, then click this.")
end

local function Move(dir)
  local s, i = Store(), IndexOf(editing)
  if not (i and s.list[i + dir]) then return end
  s.list[i], s.list[i + dir] = s.list[i + dir], s.list[i]
  ns.RefreshMessages()
end

local function CycleChannel(dir)
  local joined = ns.JoinedChannels()
  if not editing or #joined == 0 then return end
  local current, i = FindChannel(editing.channel), nil
  for k, c in ipairs(joined) do if current and c.id == current.id then i = k end end
  i = i and ((i - 1 + dir) % #joined) + 1 or 1
  editing.channel = ns.ChannelKey(joined[i].name)
  ns.RefreshMessages()
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function Ago(at)
  if not at then return "" end
  local secs = time() - at
  if secs < 60 then return "just sent" end
  if secs < 3600 then return math.floor(secs / 60) .. "m ago" end
  if secs < 86400 then return math.floor(secs / 3600) .. "h ago" end
  return math.floor(secs / 86400) .. "d ago"
end

local function Tip(widget, text)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", GameTooltip_Hide)
end

local function DrawCount()
  local n = Length(editing.text)
  editor.count:SetText(string.format("%s%d of %d characters|r", n > CHAT_MAX and "|cffff4040" or "|cff999999", n, CHAT_MAX))
end

local function BuildRow(i)
  local row = CreateFrame("Button", nil, frame)
  row:SetPoint("TOPLEFT", 12, -TOP_H - (i - 1) * ROW_H)
  row:SetSize(316, ROW_H - 2)
  row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  row.sel = row:CreateTexture(nil, "BACKGROUND")
  row.sel:SetAllPoints()
  row.age = ui.Label(row, "", "GameFontDisableSmall")
  row.age:SetPoint("RIGHT", -6, 0)
  row.text = ui.Label(row, "", "GameFontHighlight")
  row.text:SetPoint("LEFT", 6, 0)
  row.text:SetPoint("RIGHT", row.age, "LEFT", -6, 0)
  row.text:SetWordWrap(false)
  row:SetScript("OnClick", function(self) PutInChat(self.message) end)
  row:SetScript("OnEnter", function(self)
    local m = self.message
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(m.name, 1, 0.82, 0)
    GameTooltip:AddLine(ChannelLabel(m.channel), 0.6, 0.6, 0.6)
    GameTooltip:AddLine(m.text ~= "" and m.text or "(empty)", 1, 1, 1, true)
    GameTooltip:AddLine("Click to put it in the chat box, then press Enter to send.", 0.5, 0.75, 1, true)
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", GameTooltip_Hide)
  row.edit = ui.Button(row, "Edit", 50, function()
    if editing == row.message then Edit(nil) else Edit(row.message) end
  end)
  row.edit:SetPoint("LEFT", row, "RIGHT", 6, 0)
  rows[i] = row
  return row
end

local function BuildEditor()
  local e = CreateFrame("Frame", nil, frame)
  editor = e
  e:SetPoint("BOTTOMLEFT", 12, 10)
  e:SetPoint("BOTTOMRIGHT", -12, 10)
  e:SetHeight(EDITOR_H - 10)

  local nameLabel = ui.Label(e, "Name")
  nameLabel:SetPoint("TOPLEFT", 4, -6)
  e.name = ui.Input(e, 130, function(text)
    if editing then editing.name = text; ns.RefreshMessages() end
  end)
  e.name:SetMaxLetters(40)
  e.name:SetPoint("LEFT", nameLabel, "RIGHT", 10, 0)

  e.channel = ui.Button(e, "", 180, function(_, button) CycleChannel(button == "RightButton" and -1 or 1) end)
  e.channel:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  e.channel:SetPoint("LEFT", e.name, "RIGHT", 10, 0)
  Tip(e.channel, "Where it goes. Left-click: next channel you're in. Right-click: back.")

  e.text = ui.MultiBox(e, 372, 104, function(text)
    if editing then editing.text = text; DrawCount() end
  end)
  e.text:SetPoint("TOPLEFT", 0, -30)
  -- One chat line: Enter finishes instead of adding a line.
  e.text.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  -- Dropping an item from your bags adds its link.
  local function Drop()
    local kind, _, link = GetCursorInfo()
    if kind ~= "item" or type(link) ~= "string" or not editing then return end
    ClearCursor()
    e.text.edit:Insert(link)
    editing.text = e.text.edit:GetText()
    DrawCount()
  end
  for _, w in ipairs({ e.text, e.text.edit }) do
    w:SetScript("OnReceiveDrag", Drop)
    w:SetScript("OnMouseUp", Drop)
  end

  e.count = ui.Label(e, "", "GameFontHighlightSmall")
  e.count:SetPoint("TOPLEFT", e.text, "BOTTOMLEFT", 4, -4)
  local hint = ui.Label(e, "Saved as you type. Drop bag items here to link them.", "GameFontDisableSmall")
  hint:SetPoint("TOPRIGHT", e.text, "BOTTOMRIGHT", -4, -4)

  local replace = ui.Button(e, "Use my last message", 146, function()
    local last = editing and LastMessage()
    if not last then return end
    editing.text, editing.channel = last.text, last.channel
    Edit(editing)
  end)
  replace:SetPoint("BOTTOMLEFT", 0, 0)
  Tip(replace, "Replace this text with the last thing you said in a channel. Handy for changing links: click the message, change it in the chat box, send it, then click this.")
  local up = ui.Button(e, "Up", 44, function() Move(-1) end)
  up:SetPoint("LEFT", replace, "RIGHT", 4, 0)
  local down = ui.Button(e, "Down", 54, function() Move(1) end)
  down:SetPoint("LEFT", up, "RIGHT", 4, 0)
  e.delete = ui.Button(e, "Delete", 70, function(self)
    if not self.sure then self.sure = true; self:SetText("Sure?") return end
    local i = IndexOf(editing)
    if i then table.remove(Store().list, i) end
    Edit(nil)
  end)
  e.delete:SetPoint("BOTTOMRIGHT", 0, 0)
end

local function Build()
  frame = CreateFrame("Frame", "CraftWatchMessages", UIParent, "BasicFrameTemplateWithInset")
  frame:SetWidth(396)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  -- Kept by its top-left corner, so it grows downwards when the editor opens.
  local function Place(x, y)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
  end
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(f)
    f:StopMovingOrSizing()
    local x, y = f:GetLeft(), f:GetTop()
    Place(x, y)
    ns.db.settings.messagesPos = { x, y }
  end)
  frame:SetClampedToScreen(true)
  frame:SetFrameStrata("HIGH")
  frame:SetToplevel(true)
  frame:Hide()
  tinsert(UISpecialFrames, "CraftWatchMessages")
  local pos = ns.db.settings.messagesPos
  if pos then Place(pos[1], pos[2]) else frame:SetPoint("TOP", UIParent, "CENTER", 0, 200) end

  local title = frame.TitleText or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  if not frame.TitleText then title:SetPoint("TOP", 0, -5) end
  title:SetText("CraftWatch Messages")

  local save = ui.Button(frame, "Save my last message", 160, function()
    local last = LastMessage()
    if last then Add(last.text, last.channel) end
  end)
  save:SetPoint("TOPLEFT", 12, -30)
  Tip(save, "Saves the last thing you said in a channel, links included")
  local new = ui.Button(frame, "New", 60, function() Add() end)
  new:SetPoint("LEFT", save, "RIGHT", 6, 0)

  frame.none = ui.Label(frame, "Send a message in Trade once as usual, then click \"Save my last message\". Links are kept.",
    "GameFontHighlightSmall")
  frame.none:SetPoint("TOPLEFT", 16, -TOP_H - 2)
  frame.none:SetWidth(360)

  BuildEditor()

  local tick = 0
  frame:SetScript("OnUpdate", function(_, dt)
    tick = tick + dt
    if tick >= 20 then tick = 0; ns.RefreshMessages() end
  end)
  frame:SetScript("OnShow", function() ns.RefreshMessages() end)
end

function ns.RefreshMessages()
  if not frame then return end
  local s = Store()
  local list = s and s.list or {}
  if editing and not IndexOf(editing) then editing = nil end
  for i, m in ipairs(list) do
    local row = rows[i] or BuildRow(i)
    row.message = m
    row.text:SetText(m.name ~= "" and m.name or "(no name)")
    row.age:SetText(Ago(m.sentAt))
    row.sel:SetColorTexture(1, 0.82, 0, editing == m and 0.18 or 0.05)
    row.edit:SetText(editing == m and "Close" or "Edit")
    row:Show()
  end
  for i = #list + 1, #rows do rows[i]:Hide() end
  frame.none:SetShown(#list == 0)
  editor:SetShown(editing ~= nil)
  if editing then
    editor.channel:SetText(ChannelLabel(editing.channel))
    DrawCount()
  end
  frame:SetHeight(TOP_H + math.max(#list, 1) * ROW_H + 14 + (editing and EDITOR_H or 0))
end

function ns.ToggleMessages()
  if not frame then Build() end
  frame:SetShown(not frame:IsShown())
end
