-- CraftWatch: the reply window. One thread per person: their request, then the whispers
-- both ways. Nothing is sent until you press Enter in the message box.

local ADDON, ns = ...

local MAX_THREADS, MAX_LINES = 13, 80
local REALERT_SECS = 600   -- a repost from the same person within this time doesn't ping again
local SEEN_SECS = 600      -- at most one "seen in Trade" line per thread in this time
local OLD_SECS = 1200      -- new requests older than this are greyed out
local NEW_CHAT_SECS = 1800 -- a finished chat picked up again after this long counts as a new one
local frame, msgs, box, header, sub, empty
local selected      -- thread table
local pending       -- show after combat
local shownDraft    -- thread whose draft is in the box
local rows = {}
local borrowed      -- the game's chat box while it sits in this window (see Sending)
local ReturnChatBox, BorrowChatBox

local STATUS = {
  new = { "New", "|cffffd100" },
  talking = { "Talking", "|cff80c0ff" },
  waiting = { "Waiting on mats", "|cffff9933" },
  ready = { "Ready", "|cff40ff40" },
  done = { "Done", "|cff808080" },
}
-- How a finished chat ended. Ones finished before 0.3.0 have no outcome and show as Done.
local OUTCOME = {
  sold = { "Sold", "|cff40ff40" },
  nosale = { "No sale", "|cffb0b0b0" },
}
local CYCLE = { "new", "talking", "waiting", "ready" }

---------------------------------------------------------------------------
-- Threads
---------------------------------------------------------------------------
local function Threads() return ns.db.threads end

-- The thread for a sender. Names come as "First Surname"; a first-name-only match is used
-- only when one side has no surname, so Bob-Smith never lands in Bob-Jones's thread.
local function FindThread(who)
  local lower = who:lower()
  for _, t in ipairs(Threads()) do
    if t.target:lower() == lower then return t end
  end
  local first, rest = ns.SplitSender(who)
  first = first:lower()
  local found
  for _, t in ipairs(Threads()) do
    local tFirst, tRest = ns.SplitSender(t.target)
    if tFirst:lower() == first and (not rest or not tRest) then
      if found then return nil end
      found = t
    end
  end
  return found
end
ns.FindThread = FindThread

local function HasConversation(t)
  for _, l in ipairs(t.lines) do
    if l.kind == "in" or l.kind == "out" then return true end
  end
  return false
end

-- Over the limit: drop the oldest Done thread, else the oldest New one nobody has talked
-- in. Conversations in progress are never dropped.
local function Trim()
  local all = Threads()
  while #all > MAX_THREADS do
    local drop
    for i = #all, 1, -1 do
      if all[i].status == "done" and all[i] ~= selected then drop = i break end
    end
    if not drop then
      for i = #all, 1, -1 do
        local t = all[i]
        if t.status == "new" and t ~= selected and not HasConversation(t) then drop = i break end
      end
    end
    if not drop then break end
    table.remove(all, drop)
  end
end

local function Touch(t)
  t.updated = time()
  local all = Threads()
  for i, x in ipairs(all) do
    if x == t then table.remove(all, i) break end
  end
  table.insert(all, 1, t)
  Trim()
end

local function AddLine(t, kind, text, channel)
  t.lines[#t.lines + 1] = { at = time(), kind = kind, text = text, channel = channel }
  while #t.lines > MAX_LINES do table.remove(t.lines, 1) end
end

function ns.UnreadCount()
  local n = 0
  for _, t in ipairs(ns.db and Threads() or {}) do
    if t.unread then n = n + 1 end
  end
  return n
end

local function Changed()
  if ns.UpdateMinimap then ns.UpdateMinimap() end
end

-- Active threads (newest first), then Done ones.
local function Ordered()
  local out = {}
  for _, t in ipairs(Threads()) do if t.status ~= "done" then out[#out + 1] = t end end
  for _, t in ipairs(Threads()) do if t.status == "done" then out[#out + 1] = t end end
  return out
end

local function StatusOf(t)
  return (t.status == "done" and OUTCOME[t.outcome]) or STATUS[t.status] or STATUS.new
end

---------------------------------------------------------------------------
-- Sales: one record per finished chat, kept apart from the threads so the numbers survive
-- Remove and the thread limit.
-- ns.db.sales = { { id, at, who, key, what, sold }, ... }   t.saleId = this chat's record
---------------------------------------------------------------------------
-- A real chat: whispers both ways since this round of it began.
local function Talked(t)
  local since, got, sent = t.roundAt or 0, false, false
  for _, l in ipairs(t.lines) do
    if l.at >= since then
      if l.kind == "in" then got = true elseif l.kind == "out" then sent = true end
    end
  end
  return got and sent
end

local function SaleOf(t)
  if not t.saleId then return nil end
  local sales = ns.db.sales
  for i = #sales, 1, -1 do
    if sales[i].id == t.saleId then return sales[i] end
  end
end

-- Saves how this chat ended. Marking the same chat again corrects its record.
local function RecordSale(t, sold, at)
  if t.test then return end
  local rec = SaleOf(t)
  if rec then rec.sold = sold return end
  if not Talked(t) then return end
  ns.db.saleSeq = (ns.db.saleSeq or 0) + 1
  t.saleId = ns.db.saleSeq
  table.insert(ns.db.sales, { id = t.saleId, at = at or time(), who = t.target, key = t.entryKey,
    what = t.entryKey and ns.EntryName(t.entryKey) or nil, sold = sold })
end

-- The same person, but a new piece of business: its outcome counts separately.
local function NewRound(t)
  t.roundAt, t.saleId, t.outcome = time(), nil, nil
end

-- Sold and finished chats since a time.
local function SalesSince(since)
  local sold, total = 0, 0
  for _, r in ipairs(ns.db.sales) do
    if r.at >= since then
      total = total + 1
      if r.sold then sold = sold + 1 end
    end
  end
  return sold, total
end
ns.SalesSince = SalesSince

local function Percent(sold, total) return math.floor(sold / total * 100 + 0.5) .. "%" end

local function Age(secs)
  if secs < 60 then return "now" end
  if secs < 3600 then return math.floor(secs / 60) .. "m" end
  if secs < 86400 then return math.floor(secs / 3600) .. "h" end
  return math.floor(secs / 86400) .. "d"
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local COLORS = {
  req = { 1, 0.82, 0.70 },
  ["in"] = { 1, 0.5, 1 },
  out = { 0.72, 0.6, 1 },
  seen = { 0.65, 0.65, 0.75 },
  sys = { 0.6, 0.6, 0.6 },
}

-- The name in its class colour (when known), as chat shows it.
local function NameText(t)
  local hex = t.class and ns.ClassHex(t.class)
  return hex and ("|c" .. hex .. t.name .. "|r") or t.name
end

local function PlayerLink(t)
  return "|Hplayer:" .. t.target .. "|h[" .. NameText(t) .. "]|h"
end

local function ShortChannel(name)
  return (tostring(name or ""):gsub("^%d+%.%s*", ""))
end

local function FormatLine(t, l)
  local stamp = "|cff808080" .. date("%H:%M", l.at) .. "|r "
  if l.kind == "req" then
    return stamp .. "[" .. ShortChannel(l.channel) .. "] " .. PlayerLink(t) .. ": " .. l.text
  elseif l.kind == "seen" then
    return stamp .. "seen in " .. ShortChannel(l.channel) .. ": " .. l.text
  elseif l.kind == "in" then
    return stamp .. PlayerLink(t) .. " whispers: " .. l.text
  elseif l.kind == "out" then
    return stamp .. "To " .. PlayerLink(t) .. ": " .. l.text
  end
  return stamp .. l.text
end

local function DrawMessages()
  if not msgs then return end
  msgs:Clear()
  if not selected then return end
  for _, l in ipairs(selected.lines) do
    local c = COLORS[l.kind] or COLORS.sys
    msgs:AddMessage(FormatLine(selected, l), c[1], c[2], c[3])
  end
  msgs:ScrollToBottom()
end

local function WhyText(t)
  if t.test then return "test request" end
  if t.how == "link" then return "matched: linked item" end
  if t.term then return "matched: \"" .. t.term .. "\"" end
  return nil
end

local function DrawHeader()
  if not selected then
    header:SetText("")
    sub:SetText("")
    return
  end
  header:SetText(NameText(selected))
  local what = selected.entryKey and ns.EntryName(selected.entryKey) or "something"
  local why = WhyText(selected)
  sub:SetText(string.format("asked for |cffffd100%s|r in %s%s", what, ShortChannel(selected.channel),
    why and ("  |cff808080(" .. why .. ")|r") or ""))
  local st = StatusOf(selected)
  frame.status:SetText(st[2] .. st[1] .. "|r")
  local done = selected.status == "done"
  frame.sold:SetShown(not done)
  frame.noSale:SetShown(not done)
  frame.remove:SetShown(done)
  frame.ignore:ClearAllPoints()
  frame.ignore:SetPoint("RIGHT", done and frame.remove or frame.sold, "LEFT", -4, 0)
end

local function DrawStats()
  local sold, total = SalesSince(time() - 7 * 86400)
  frame.stats.text:SetText(total == 0 and "Last 7 days: no finished chats yet"
    or string.format("Last 7 days: |cffffffff%d sold|r of %d chat%s (%s)", sold, total, total == 1 and "" or "s",
      Percent(sold, total)))
  frame.stats:SetWidth(math.max(frame.stats.text:GetStringWidth() or 0, 60))
end

local function DrawList()
  local ordered = Ordered()
  local now = time()
  for i = 1, MAX_THREADS do
    local row, t = rows[i], ordered[i]
    if t then
      row.thread = t
      local st = StatusOf(t)
      local faded = t.status == "done" or (t.status == "new" and now - (t.updated or now) > OLD_SECS)
      row.text:SetText((t.unread and "|cffff80ff* |r" or "") .. (faded and ("|cff808080" .. t.name .. "|r") or NameText(t)))
      row.age:SetText(st[2] .. (t.status == "new" and "" or ((t.status == "waiting" and "Waiting" or st[1]) .. " ")) .. "|r|cff808080"
        .. Age(now - (t.updated or now)) .. "|r")
      row.sel:SetShown(t == selected)
      row:Show()
    else
      row.thread = nil
      row:Hide()
    end
  end
  frame.more:SetShown(#ordered > MAX_THREADS)
  frame.more:SetText(string.format("+%d more", #ordered - MAX_THREADS))
end

local function DrawEmpty()
  if selected then empty:Hide() return end
  local chans = {}
  for prefix in pairs(ns.db.channels) do chans[#chans + 1] = prefix end
  table.sort(chans)
  local state = "Watching chat."
  if ns.db.settings.paused then state = "|cffff6060Paused|r: chat is not being watched."
  elseif ns.IsQuiet() then state = "|cff80c0ffQuiet|r: requests are collected without sound or popup." end
  empty:SetText(string.format(
    "No requests yet.\n\n%s\n\nWatching %d tagged recipe%s in: %s\n\nTag recipes and keywords in Settings (right-click the minimap button, or /cwatch settings). /cwatch test shows a made-up request.",
    state, ns.WatchCount(), ns.WatchCount() == 1 and "" or "s", #chans > 0 and table.concat(chans, ", ") or "no channels"))
  empty:Show()
end

local function Redraw()
  if not frame then return end
  if selected and FindThread(selected.target) ~= selected then selected = nil end
  if borrowed and borrowed.thread ~= selected then pcall(borrowed.eb.ClearFocus, borrowed.eb); ReturnChatBox() end
  DrawList()
  DrawHeader()
  DrawMessages()
  DrawEmpty()
  DrawStats()
  local on = selected ~= nil
  for _, w in ipairs({ box, frame.status, frame.ignore, frame.notRequest, msgs }) do w:SetShown(on) end
  if not on then frame.sold:Hide(); frame.noSale:Hide(); frame.remove:Hide() end
  if on and shownDraft ~= selected then box:SetText(selected.draft or "") end
  shownDraft = on and selected or nil
end

function ns.RefreshPopup()
  if frame and frame:IsShown() then Redraw() end
end

local function Select(t)
  if borrowed then pcall(borrowed.eb.ClearFocus, borrowed.eb); ReturnChatBox() end
  if selected and box then selected.draft = box:GetText() end
  selected = t
  if t then t.unread = nil end
  Redraw()
  Changed()
end

---------------------------------------------------------------------------
-- Sending (only from a click or Enter)
---------------------------------------------------------------------------
-- Forever doesn't let addons send chat (C_ChatInfo.AreOutgoingAddonChatMessagesRestricted;
-- LayerSwap says "restricted on this realm"). So when that is on, the game's own chat box is
-- shown inside this window instead of the CraftWatch box, opened on a whisper to the person
-- the way the game itself does it, and your own Enter sends it as normal chat would. It goes
-- back where it was as soon as it loses focus. CraftWatch puts no hooks on the game's box:
-- it only watches it from its own frame while it is borrowed.
-- Where addons may send, the CraftWatch box whispers directly.

local function Restricted()
  local f = C_ChatInfo and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f)
  return ok and not ns.IsSecret(v) and v == true
end

local refusedThisSession -- a direct whisper was refused: use the game's box from now on

local function UseGameBox() return refusedThisSession or Restricted() end

-- The game's whisper command for a name: Forever whispers a "First Surname" with /cw (what
-- the game itself puts in the chat box when you click such a name); a one-word name uses /w.
local function WhisperCommand(target)
  return (target:find(" ", 1, true) and "/cw " or "/w ") .. target .. " "
end

local function GameChatBox()
  local f = (ChatFrameUtil and ChatFrameUtil.GetActiveWindow) or ChatEdit_GetActiveWindow
  local eb = type(f) == "function" and select(2, pcall(f)) or nil
  if type(eb) ~= "table" then eb = DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox end
  if type(eb) ~= "table" then eb = _G.ChatFrame1EditBox end
  return type(eb) == "table" and eb or nil
end

local function Read(eb, method)
  local ok, v = pcall(eb[method], eb)
  if ok and not ns.IsSecret(v) then return v end
end

-- borrowed = { eb, thread, points, strata, last, focused } while the game's box sits here.
local watcher = CreateFrame("Frame")
watcher:Hide()

ReturnChatBox = function()
  local b = borrowed
  if not b then return end
  borrowed = nil
  watcher:Hide()
  pcall(function()
    b.eb:ClearAllPoints()
    for _, p in ipairs(b.points) do b.eb:SetPoint(unpack(p)) end
    if b.strata then b.eb:SetFrameStrata(b.strata) end
  end)
  if box then box:SetAlpha(1) end
  -- What was last in the box stays as the draft. If it went out, the whisper's echo clears it.
  local t = b.thread
  if t and b.last then
    t.draft = b.last
    t.pendingText = b.last ~= "" and b.last or nil
    if selected == t and box then box:SetText(b.last) end
  end
end

-- Put it back once it has lost focus or closed (Enter, Escape, a click elsewhere).
watcher:SetScript("OnUpdate", function()
  local b = borrowed
  if not b then watcher:Hide() return end
  -- Only text seen while it still has focus counts: Enter and Escape empty it as they close
  -- it, but deleting it yourself (still typing) empties the draft too.
  local focus = Read(b.eb, "HasFocus")
  if focus then
    b.focused = true
    local txt = Read(b.eb, "GetText")
    if type(txt) == "string" and not txt:find("^/") then b.last = txt end
  end
  if (b.focused and not focus) or not Read(b.eb, "IsShown") or not (frame and frame:IsShown()) then
    ReturnChatBox()
  elseif GetTime() - b.at > 2 and not b.focused then
    ReturnChatBox() -- never opened
  end
end)

-- For Messages.lua, which opens the same box in its normal place.
ns.GameChatBox, ns.ReadBox = GameChatBox, Read
function ns.ReleaseChatBox()
  if borrowed then pcall(borrowed.eb.ClearFocus, borrowed.eb); ReturnChatBox() end
end

local function WhisperMode(eb)
  local kind = type(eb.GetChatType) == "function" and Read(eb, "GetChatType") or nil
  if kind == nil then
    local ok, v = pcall(eb.GetAttribute, eb, "chatType")
    if ok and not ns.IsSecret(v) then kind = v end
  end
  return kind == "WHISPER"
end

-- Opens the game's chat box over the CraftWatch box, whispering t, with `text` in it.
BorrowChatBox = function(t, text)
  local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
  if not (t and type(open) == "function") then return false end
  if borrowed then ReturnChatBox() end
  box:ClearFocus()
  box:SetAlpha(0)
  text = text or ""
  -- One frame later, as LayerSwap opens the chat box on Forever.
  C_Timer.After(0, function()
    if not (frame and frame:IsShown() and selected == t) then box:SetAlpha(1) return end
    if not pcall(open, WhisperCommand(t.target), DEFAULT_CHAT_FRAME) then box:SetAlpha(1) return end
    local eb = GameChatBox()
    if not eb then box:SetAlpha(1) return end
    local b = { eb = eb, thread = t, points = {}, last = text, at = GetTime() }
    for i = 1, (eb:GetNumPoints() or 0) do b.points[i] = { eb:GetPoint(i) } end
    b.strata = eb:GetFrameStrata()
    borrowed = b
    eb:ClearAllPoints()
    eb:SetPoint("TOPLEFT", box, "TOPLEFT", -8, 4)
    eb:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 4, -4)
    eb:SetFrameStrata("DIALOG")
    watcher:Show()
    -- Once the game has turned the command into a whisper, add the text. If it hasn't after a
    -- moment, the text goes after the command, which Enter runs just the same.
    if text == "" then return end
    local tries = 0
    local function Fill()
      if borrowed ~= b then return end
      tries = tries + 1
      if not WhisperMode(eb) and tries < 10 then C_Timer.After(0.05, Fill) return end
      pcall(eb.Insert, eb, text)
    end
    C_Timer.After(0, Fill)
  end)
  return true
end

-- Not sent and no chat box: the text goes back in the CraftWatch box and the thread says so.
local function Refused(t, text, why)
  t.pendingText = nil
  t.draft = text
  if selected == t and box and (box:GetText() or "") == "" then box:SetText(text) end
  AddLine(t, "sys", why .. " Not sent: your text is back in the box.")
  if frame then Redraw() end
end

-- The game turned down a direct whisper: use its chat box from now on (this session).
local function SwitchToChatBox(t, text, why)
  t.pendingText = nil
  if not refusedThisSession then
    refusedThisSession = true
    AddLine(t, "sys", why .. " Replies now use the game's chat box, shown in this window: press Enter to send.")
    if frame then Redraw() end
  end
  if selected ~= t or not BorrowChatBox(t, text) then Refused(t, text, why) end
end

local sending -- { thread, text, at } while a direct send is in flight

local function Send()
  if not selected then return end
  local t = selected
  local text = (box:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if t.test then
    if text == "" then return end
    AddLine(t, "out", text)
    AddLine(t, "sys", "(test: nothing was sent)")
    box:SetText("")
    t.draft = ""
    if t.status == "new" then t.status = "talking" end
    Redraw()
    return
  end
  if UseGameBox() then
    if not BorrowChatBox(t, text) then Refused(t, text, "Couldn't open the chat box.") end
    return
  end
  if text == "" then return end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  sending = { thread = t, text = text, at = GetTime() }
  local ok, err = pcall(send, text, "WHISPER", nil, t.target)
  if not ok then
    sending = nil
    if ns.db.settings.debug and not ns.IsSecret(err) then ns.Print("error:", tostring(err)) end
    SwitchToChatBox(t, text, "The game refused the whisper from this window.")
    return
  end
  -- Like chat: the box empties and keeps focus.
  t.pendingText = text
  t.draft = ""
  if box.AddHistoryLine then box:AddHistoryLine(text) end
  box:SetText("")
end

-- Clicking into the CraftWatch box opens the game's box there instead, where it is needed.
local function OnBoxFocus()
  if selected and not selected.test and not borrowed and UseGameBox() then
    BorrowChatBox(selected, (box:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""))
  end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function OnHyperlinkEnter(self, link)
  if type(link) ~= "string" or link:match("^player") then return end
  GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
  if pcall(GameTooltip.SetHyperlink, GameTooltip, link) then GameTooltip:Show() else GameTooltip:Hide() end
end

local function OnHyperlinkClick(self, link, text, button)
  if IsModifiedClick and IsModifiedClick("CHATLINK") and not tostring(link):match("^player") then
    if borrowed then pcall(borrowed.eb.Insert, borrowed.eb, text) return end
    if box:HasFocus() then box:Insert(text) return end
  end
  -- A name: reply to them here. The game's player menu and whisper are not opened from this
  -- window, so normal chat never runs through CraftWatch.
  if tostring(link):match("^player") then
    if selected and box:IsShown() then box:SetFocus() end
    return
  end
  -- Items: hovering shows the tooltip; Shift-click (above) puts the link in this box. The
  -- game's item-link handler is not called, since it can write to the normal chat box.
end

local function Tip(widget, text)
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(type(text) == "function" and text() or text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", GameTooltip_Hide)
end

local function SmallButton(text, w, onClick)
  local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  b:SetSize(w, 20)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

-- Sold / No sale: finish the chat and save how it ended.
local function Finish(outcome)
  local t = selected
  if not t then return end
  t.status, t.outcome, t.unread = "done", outcome, nil
  RecordSale(t, outcome == "sold")
  Touch(t)
  Redraw()
  Changed()
end

local function CycleStatus(dir)
  if not selected then return end
  if selected.status == "done" then
    selected.outcome = selected.outcome == "sold" and "nosale" or "sold"
    RecordSale(selected, selected.outcome == "sold", selected.updated)
    Redraw()
    return
  end
  local i = 1
  for k, s in ipairs(CYCLE) do if s == selected.status then i = k end end
  i = ((i - 1 + dir) % #CYCLE) + 1
  selected.status = CYCLE[i]
  Redraw()
end

local function Build()
  frame = CreateFrame("Frame", "CraftWatchFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(600, 408)
  frame:SetPoint("CENTER", 0, 120)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(f)
    f:StopMovingOrSizing()
    local p, _, rp, x, y = f:GetPoint()
    ns.db.settings.popupPos = { p, rp, x, y }
  end)
  frame:SetClampedToScreen(true)
  frame:SetFrameStrata("HIGH")
  frame:SetToplevel(true)
  frame:Hide()
  tinsert(UISpecialFrames, "CraftWatchFrame")
  local pos = ns.db.settings.popupPos
  if pos then frame:ClearAllPoints(); frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) end

  local title = frame.TitleText or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  if not frame.TitleText then title:SetPoint("TOP", 0, -5) end
  title:SetText("CraftWatch")

  local settingsBtn = SmallButton("Settings", 72, function() ns.ToggleSettings() end)
  settingsBtn:SetPoint("TOPLEFT", 10, -28)
  local messagesBtn = SmallButton("Messages", 74, function() ns.ToggleMessages() end)
  messagesBtn:SetPoint("LEFT", settingsBtn, "RIGHT", 4, 0)
  Tip(messagesBtn, "Your saved chat messages: click one, then press Enter to send it")

  -- Thread list
  local list = CreateFrame("Frame", nil, frame)
  list:SetPoint("TOPLEFT", 10, -52)
  list:SetPoint("BOTTOMLEFT", 10, 28)
  list:SetWidth(150)
  for i = 1, MAX_THREADS do
    local row = CreateFrame("Button", nil, list)
    row:SetSize(150, 22)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 23)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(1, 0.82, 0, 0.18)
    row.age = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.age:SetPoint("RIGHT", -4, 0)
    row.age:SetJustifyH("RIGHT")
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 6, 0)
    row.text:SetPoint("RIGHT", row.age, "LEFT", -4, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnClick", function(self) if self.thread then Select(self.thread) end end)
    rows[i] = row
  end
  frame.more = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.more:SetPoint("BOTTOMLEFT", 6, 2)

  local divider = frame:CreateTexture(nil, "ARTWORK")
  divider:SetColorTexture(1, 1, 1, 0.12)
  divider:SetPoint("TOPLEFT", list, "TOPRIGHT", 4, 0)
  divider:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 4, 0)
  divider:SetWidth(1)

  -- Bottom: how many chats ended in a sale
  local stats = CreateFrame("Frame", nil, frame)
  frame.stats = stats
  stats:SetPoint("BOTTOMLEFT", 16, 9)
  stats:SetSize(200, 14)
  stats:EnableMouse(true)
  stats.text = stats:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  stats.text:SetPoint("LEFT")
  stats:SetScript("OnEnter", function(self)
    local midnight = date("*t")
    midnight.hour, midnight.min, midnight.sec = 0, 0, 0
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Chats that ended in a sale", 1, 0.82, 0)
    for _, p in ipairs({ { "Today", time(midnight) }, { "Last 7 days", time() - 7 * 86400 }, { "All time", 0 } }) do
      local sold, total = SalesSince(p[2])
      GameTooltip:AddDoubleLine(p[1], total == 0 and "none yet"
        or string.format("%d of %d   %s", sold, total, Percent(sold, total)), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddLine("Counts chats marked Sold or No sale where you both whispered.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
  end)
  stats:SetScript("OnLeave", GameTooltip_Hide)

  -- Top-right: Ignore, then Sold + No sale (Remove once finished)
  frame.noSale = SmallButton("No sale", 64, function() Finish("nosale") end)
  frame.noSale:SetPoint("TOPRIGHT", -10, -28)
  Tip(frame.noSale, "Finished without a sale (it moves to the bottom of the list)")
  frame.sold = SmallButton("Sold", 56, function() Finish("sold") end)
  frame.sold:SetPoint("RIGHT", frame.noSale, "LEFT", -4, 0)
  Tip(frame.sold, "Finished with a sale (it moves to the bottom of the list)")
  frame.remove = SmallButton("Remove", 64, function()
    if selected and selected.status == "done" then ns.CloseThread(selected) end
  end)
  frame.remove:SetPoint("TOPRIGHT", -10, -28)
  Tip(frame.remove, "Delete this finished conversation. Its result stays in your numbers.")

  frame.ignore = SmallButton("Ignore", 64, function()
    if not selected or selected.test then return end
    ns.db.ignorePlayers[selected.target:lower()] = true
    ns.Print(selected.name .. "'s requests will be skipped (undo in Settings > General).")
    if selected.status ~= "done" and not selected.saleId then RecordSale(selected, false) end
    ns.CloseThread(selected)
    if ns.RefreshSettings then ns.RefreshSettings() end
  end)
  frame.ignore:SetPoint("RIGHT", frame.sold, "LEFT", -4, 0)
  Tip(frame.ignore, "Skip this person's requests from now on")

  -- Header: name, why it matched
  header = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  header:SetPoint("TOPLEFT", list, "TOPRIGHT", 14, 22)
  header:SetPoint("RIGHT", frame.ignore, "LEFT", -8, 0)
  header:SetJustifyH("LEFT")
  header:SetWordWrap(false)
  sub = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", list, "TOPRIGHT", 14, 0)
  sub:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
  sub:SetJustifyH("LEFT")
  sub:SetWordWrap(false)

  -- Status + Not a request
  frame.status = SmallButton("New", 130, function(_, button) CycleStatus(button == "RightButton" and -1 or 1) end)
  frame.status:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  frame.status:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, -16)
  Tip(frame.status, function()
    if selected and selected.status == "done" then
      return "How this chat ended. Click to switch between Sold and No sale."
        .. ((selected.test or SaleOf(selected) or Talked(selected)) and "" or "\nNot in your numbers: you haven't both whispered.")
    end
    return "Where this craft is at. Left-click: next step. Right-click: back.\nNew > Talking > Waiting on mats > Ready"
  end)

  frame.notRequest = SmallButton("Not a request", 110, function() ns.NotARequest(selected) end)
  frame.notRequest:SetPoint("LEFT", frame.status, "RIGHT", 6, 0)
  Tip(frame.notRequest, "Remove this, and optionally tune the words so lines like it are skipped")

  -- Messages, with hoverable links
  msgs = CreateFrame("ScrollingMessageFrame", nil, frame)
  msgs:SetPoint("TOPLEFT", list, "TOPRIGHT", 14, -44)
  msgs:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 62)
  msgs:SetFontObject(ChatFontNormal)
  msgs:SetJustifyH("LEFT")
  msgs:SetFading(false)
  msgs:SetMaxLines(200)
  if msgs.SetIndentedWordWrap then msgs:SetIndentedWordWrap(true) end
  msgs:SetHyperlinksEnabled(true)
  msgs:EnableMouse(true)
  msgs:EnableMouseWheel(true)
  msgs:SetScript("OnMouseWheel", function(self, delta)
    if delta > 0 then self:ScrollUp() else self:ScrollDown() end
  end)
  msgs:SetScript("OnHyperlinkEnter", OnHyperlinkEnter)
  msgs:SetScript("OnHyperlinkLeave", GameTooltip_Hide)
  msgs:SetScript("OnHyperlinkClick", OnHyperlinkClick)

  -- Message box (Enter sends)

  box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
  box:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 20, 2)
  box:SetPoint("RIGHT", frame, "RIGHT", -18, 0)
  box:SetHeight(22)
  box:SetAutoFocus(false)
  box:SetMaxLetters(255)
  box:SetFontObject(ChatFontNormal)
  box:SetScript("OnEnterPressed", Send)
  box:SetScript("OnEditFocusGained", OnBoxFocus)
  if box.SetHistoryLines then box:SetHistoryLines(32) end
  if box.SetAltArrowKeyMode then box:SetAltArrowKeyMode(false) end
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnTextChanged", function(self, user)
    if user and selected then selected.draft = self:GetText() end
  end)

  empty = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  empty:SetPoint("TOPLEFT", list, "TOPRIGHT", 20, -10)
  empty:SetPoint("RIGHT", frame, "RIGHT", -20, 0)
  empty:SetJustifyH("LEFT")
  empty:SetJustifyV("TOP")
  empty:SetSpacing(2)

  -- Ages in the list tick over while the window is open.
  local tick = 0
  frame:SetScript("OnUpdate", function(_, dt)
    tick = tick + dt
    if tick >= 30 then tick = 0; DrawList() end
  end)
  frame:SetScript("OnShow", function()
    pending = nil
    if selected then selected.unread = nil end
    Redraw()
    Changed()
  end)
  frame:SetScript("OnHide", function()
    if borrowed then pcall(borrowed.eb.ClearFocus, borrowed.eb); ReturnChatBox() end
      if selected and box then selected.draft = box:GetText() end
    box:ClearFocus()
  end)
end

local function Ensure()
  if not frame then Build() end
end

---------------------------------------------------------------------------
-- Opening
---------------------------------------------------------------------------
local function Alert()
  if not ns.db.settings.sound or ns.IsQuiet() then return end
  local id = SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081
  pcall(PlaySound, id, "Master")
end

-- Show the window now, after combat if that's the setting, or not at all in quiet mode.
local function Open()
  Ensure()
  if frame:IsShown() then Redraw() return end
  if ns.IsQuiet() then return end
  if ns.db.settings.waitCombat and InCombatLockdown() then
    pending = true
    return
  end
  frame:Show()
end

function ns.OnCombatEnd()
  if pending then
    pending = nil
    Ensure()
    frame:Show()
  end
end

function ns.TogglePopup()
  Ensure()
  if frame:IsShown() then frame:Hide() else
    if not selected then selected = Ordered()[1] end
    frame:Show()
  end
end

function ns.PopupShown() return frame ~= nil and frame:IsShown() end

function ns.CloseThread(t)
  if not t then return end
  local all = Threads()
  for i, x in ipairs(all) do
    if x == t then table.remove(all, i) break end
  end
  if selected == t then selected = Ordered()[1] end
  Redraw()
  Changed()
end

---------------------------------------------------------------------------
-- "Not a request": remove, and optionally tune the words
---------------------------------------------------------------------------
local function EditBoxOf(dialog)
  return dialog.editBox or dialog.EditBox or (dialog.GetEditBox and dialog:GetEditBox())
end

local function AddIgnoreWord(word)
  word = (word or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if word == "" then return end
  table.insert(ns.db.settings.ignore, word)
  ns.RebuildWatch()
  ns.Print("lines with \"" .. word .. "\" will be skipped (Settings > Words).")
  if ns.RefreshSettings then ns.RefreshSettings() end
end

local function UserKeyword(t)
  if not (t and t.how == "text" and t.term and t.entryKey) then return nil end
  for i, k in ipairs(ns.db.keywords[t.entryKey] or {}) do
    if ns.Matcher.Term(k) == t.term then return i, k end
  end
  return nil
end

local function SetupDialogs()
  if not StaticPopupDialogs or StaticPopupDialogs.CRAFTWATCH_NOT_REQUEST then return end
  local base = {
    text = "Removed. To skip lines like this, add a word from it to the ad words (optional):",
    button1 = "Add word",
    button2 = "Just remove",
    hasEditBox = true,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    OnAccept = function(self)
      local eb = EditBoxOf(self)
      AddIgnoreWord(eb and eb:GetText())
    end,
    EditBoxOnEnterPressed = function(self)
      AddIgnoreWord(self:GetText())
      self:GetParent():Hide()
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
  }
  StaticPopupDialogs.CRAFTWATCH_NOT_REQUEST = base
  local withKeyword = {}
  for k, v in pairs(base) do withKeyword[k] = v end
  withKeyword.text = "Removed. It matched your keyword \"%s\". Drop that keyword, or add a word from the line to the ad words:"
  withKeyword.button3 = "Drop keyword"
  withKeyword.OnAlt = function(_, data)
    if not data then return end
    local list = ns.db.keywords[data.key] or {}
    for i, k in ipairs(list) do
      if k == data.word then table.remove(list, i) break end
    end
    ns.RebuildWatch()
    ns.Print("dropped keyword \"" .. data.word .. "\".")
    if ns.RefreshSettings then ns.RefreshSettings() end
  end
  StaticPopupDialogs.CRAFTWATCH_NOT_REQUEST_KW = withKeyword
end

function ns.NotARequest(t)
  if not t then return end
  local _, kw = UserKeyword(t)
  local key = t.entryKey
  ns.CloseThread(t)
  if t.test or not StaticPopup_Show then return end
  SetupDialogs()
  if kw then
    StaticPopup_Show("CRAFTWATCH_NOT_REQUEST_KW", kw, nil, { key = key, word = kw })
  else
    StaticPopup_Show("CRAFTWATCH_NOT_REQUEST")
  end
end

---------------------------------------------------------------------------
-- From Core.lua
---------------------------------------------------------------------------
-- A matched request: { sender, text, channel, key, how, term, test }
function ns.OnRequest(req)
  local t = FindThread(req.sender)
  local fresh = not t
  if fresh then
    t = { target = req.sender, name = ns.DisplayName(req.sender), lines = {}, status = "new",
          draft = ns.db.settings.greeting or "", test = req.test }
  end
  local reopened = t.status == "done"
  if reopened or t.saleId then NewRound(t) end
  if reopened then t.status = "new"; t.draft = ns.db.settings.greeting or "" end
  t.status = t.status or "new"
  t.entryKey = req.key or t.entryKey
  t.channel = req.channel
  t.how, t.term = req.how, req.term
  t.class = (not req.test and ns.ClassOf(req.guid)) or t.class
  AddLine(t, "req", req.text, req.channel)
  Touch(t)
  Ensure()
  -- Ping only for a new request: not for someone you're already dealing with, and not
  -- again for the same person within a few minutes.
  local loud = req.test or (t.status == "new" and (fresh or reopened or time() - (t.alertAt or 0) > REALERT_SECS))
  local viewing = frame:IsShown() and selected == t
  if loud then
    t.alertAt = time()
    if not frame:IsShown() or not selected then selected = t end
  end
  if not (frame:IsShown() and selected == t) then t.unread = true end
  if viewing then t.unread = nil end
  if loud then
    Alert()
    Open()
  end
  Redraw()
  Changed()
end

-- Someone you're dealing with posted in a channel (any line, not a request): a quiet note.
function ns.OnSeen(sender, text, channel)
  if not (ns.db and #Threads() > 0) then return end
  local t = FindThread(sender)
  if not t or t.status == "new" or t.status == "done" then return end
  if time() - (t.seenAt or 0) < SEEN_SECS then return end
  t.seenAt = time()
  AddLine(t, "seen", text, channel)
  if not (frame and frame:IsShown() and selected == t) then t.unread = true end
  if frame then Redraw() end
  Changed()
end

-- A whisper to or from someone; only kept if there is a thread with them.
function ns.OnWhisper(who, text, outgoing, guid)
  if not ns.db then return end
  local t = FindThread(who)
  if not t then return end
  if not outgoing then t.class = ns.ClassOf(guid) or t.class end
  -- A "thanks!" right after the sale is still that chat; much later it's a new one.
  if (t.status == "done" or t.saleId) and time() - (t.updated or 0) > NEW_CHAT_SECS then
    NewRound(t)
    if t.status == "done" then t.status = "talking" end
  end
  AddLine(t, outgoing and "out" or "in", text)
  Touch(t)
  if outgoing then
    if t.status == "new" then t.status = "talking" end
    -- Confirmed: clear the box if it still holds what was sent.
    if t.pendingText and t.pendingText == text then
      if t.draft == text then t.draft = "" end
      if selected == t and box and box:GetText() == text then box:SetText("") end
      t.pendingText = nil
    end
    if sending and sending.thread == t then sending = nil end
    if frame then Redraw() end
    Changed()
    return
  end
  Ensure()
  if t.status == "done" then t.status = "talking" end
  if not (frame:IsShown() and selected == t) then t.unread = true end
  if not frame:IsShown() and ns.db.settings.openOnWhisper then
    selected = t
    Alert()
    Open()
  end
  Redraw()
  Changed()
end

---------------------------------------------------------------------------
-- Blocked sends, offline players, "while you were away"
---------------------------------------------------------------------------
local function Pattern(fmt)
  if type(fmt) ~= "string" then return nil end
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)")
  return "^" .. p .. "$"
end

local awaySince
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_ACTION_BLOCKED")
ev:RegisterEvent("ADDON_ACTION_FORBIDDEN")
ev:RegisterEvent("CHAT_MSG_SYSTEM")
ev:RegisterEvent("PLAYER_FLAGS_CHANGED")
ev:SetScript("OnEvent", function(_, event, a1, a2)
  if not ns.db then return end
  if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
    -- The game held back our whisper (it doesn't raise an error).
    if ns.IsSecret(a1) or a1 ~= ADDON or not sending or GetTime() - sending.at > 2 then return end
    if type(a2) == "string" and not ns.IsSecret(a2) and not a2:find("ChatMessage", 1, true) then return end
    local s = sending
    sending = nil
    SwitchToChatBox(s.thread, s.text, "The game held back the whisper from this window.")
  elseif event == "CHAT_MSG_SYSTEM" then
    local text = ns.Str(a1)
    local p = text and Pattern(ERR_CHAT_PLAYER_NOT_FOUND_S)
    local who = p and text:match(p)
    local t = who and FindThread(who)
    if not t then return end
    AddLine(t, "sys", t.name .. " is not online: the whisper was not delivered.")
    t.pendingText = nil
    if frame then Redraw() end
  elseif event == "PLAYER_FLAGS_CHANGED" then
    if a1 ~= "player" or not UnitIsAFK then return end
    local ok, afk = pcall(UnitIsAFK, "player")
    if not ok or ns.IsSecret(afk) then return end
    if afk then
      awaySince = awaySince or time()
    elseif awaySince then
      local n = 0
      for _, t in ipairs(Threads()) do
        for _, l in ipairs(t.lines) do
          if (l.kind == "req" or l.kind == "in") and l.at >= awaySince then n = n + 1 break end
        end
      end
      awaySince = nil
      if n > 0 then
        ns.Print(string.format("%d %s while you were away. /cwatch to see.", n, n == 1 and "person reached out" or "people reached out"))
      end
    end
  end
end)
