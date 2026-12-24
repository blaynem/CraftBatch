-- CraftWatch: settings window. Tabs: Recipes (tags + keywords), Words, Channels, General.

local _, ns = ...
local M = ns.Matcher

local frame
local tabs, pages = {}, {}
local current = "recipes"

---------------------------------------------------------------------------
-- Small widget helpers
---------------------------------------------------------------------------
local function Label(parent, text, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
  fs:SetJustifyH("LEFT")
  fs:SetText(text or "")
  return fs
end

local function Check(parent, text, onClick)
  local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  c:SetSize(24, 24)
  c.label = Label(c, text, "GameFontHighlight")
  c.label:SetPoint("LEFT", c, "RIGHT", 2, 0)
  c:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
  return c
end

local function Button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 100, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function Input(parent, w, onChange)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(w, 22)
  e:SetAutoFocus(false)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnTextChanged", function(self, user) if user then onChange(self:GetText()) end end)
  return e
end

-- Multi-line text box with a border and scrolling. onChange(text) on every edit.
local function MultiBox(parent, w, h, onChange)
  local holder = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  holder:SetSize(w, h)
  if holder.SetBackdrop then
    holder:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                         edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                         tile = true, tileSize = 16, edgeSize = 14,
                         insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    holder:SetBackdropColor(0, 0, 0, 0.6)
    holder:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
  end
  local scroll = CreateFrame("ScrollFrame", nil, holder, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 6, -6)
  scroll:SetPoint("BOTTOMRIGHT", -26, 6)
  local e = CreateFrame("EditBox", nil, scroll)
  e:SetMultiLine(true)
  e:SetAutoFocus(false)
  e:SetFontObject(ChatFontNormal)
  e:SetWidth(w - 36)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnTextChanged", function(self, user) if user then onChange(self:GetText()) end end)
  scroll:SetScrollChild(e)
  holder:EnableMouse(true)
  holder:SetScript("OnMouseDown", function() e:SetFocus() end)
  holder.edit = e
  return holder
end

ns.ui = { Label = Label, Button = Button, Input = Input, MultiBox = MultiBox } -- also used by Messages.lua

local function SetIfIdle(edit, text)
  if not edit:HasFocus() then edit:SetText(text or "") end
end

local function Changed()
  ns.RebuildWatch()
  if ns.UpdateMinimap then ns.UpdateMinimap() end
end

---------------------------------------------------------------------------
-- Recipes tab
---------------------------------------------------------------------------
local R = {}

local function RecipeEntries()
  local out, filter = {}, (R.search and R.search:GetText() or ""):lower()
  local function keep(name, key)
    if R.onlyTagged and not ns.db.watch[key] then return false end
    return filter == "" or name:lower():find(filter, 1, true) ~= nil
  end
  if keep(ns.EntryName(ns.GENERAL_KEY), ns.GENERAL_KEY) then
    out[#out + 1] = { key = ns.GENERAL_KEY, name = ns.EntryName(ns.GENERAL_KEY), prof = "" }
  end
  local recipes = {}
  for id, r in pairs(ns.db.recipes) do
    local name = ns.EntryName(id)
    if keep(name, id) then recipes[#recipes + 1] = { key = id, name = name, prof = r.prof or "" } end
  end
  table.sort(recipes, function(a, b)
    if a.prof ~= b.prof then return a.prof < b.prof end
    return a.name < b.name
  end)
  for _, e in ipairs(recipes) do out[#out + 1] = e end
  return out
end

local function DrawDetail()
  local key = R.selected
  local d = R.detail
  if key == nil then
    d.title:SetText("Pick a recipe on the left")
    d.info:SetText("Tick a recipe to watch for it. Click its name to add your own keywords.")
    d.words:Hide(); d.wordsLabel:Hide(); d.watch:Hide()
    return
  end
  d.words:Show(); d.wordsLabel:Show(); d.watch:Show()
  d.title:SetText(ns.EntryName(key))
  d.watch:SetChecked(ns.db.watch[key] and true or false)
  local lines = {}
  if key == ns.GENERAL_KEY then
    lines[#lines + 1] = "Matches someone asking for a leatherworker in general (\"LF LW\", \"any leatherworker?\")."
  else
    local r = ns.db.recipes[key] or {}
    local also = {}
    if r.name then also[#also + 1] = "\"" .. r.name .. "\"" end
    if r.itemName and r.itemName ~= r.name then also[#also + 1] = "\"" .. r.itemName .. "\"" end
    lines[#lines + 1] = "Already matches: a linked item, and the name " .. table.concat(also, " / ") .. "."
    local chars = {}
    for c in pairs(r.chars or {}) do chars[#chars + 1] = c end
    table.sort(chars)
    if #chars > 0 then lines[#lines + 1] = "Known by: " .. table.concat(chars, ", ") end
  end
  lines[#lines + 1] = "Text matches also need a request word (LF, WTB, need...), see the Words tab."
  d.info:SetText(table.concat(lines, "\n"))
  -- A different recipe than the box shows: always replace the text, even mid-typing.
  local text = table.concat(ns.db.keywords[key] or {}, "\n")
  if R.shownKey ~= key then d.words.edit:SetText(text) else SetIfIdle(d.words.edit, text) end
  R.shownKey = key
end

local function DrawRecipeList()
  local entries = RecipeEntries()
  local child = R.child
  R.rows = R.rows or {}
  for i, e in ipairs(entries) do
    local row = R.rows[i]
    if not row then
      row = CreateFrame("Button", nil, child)
      row:SetSize(250, 22)
      row:SetPoint("TOPLEFT", 0, -(i - 1) * 22)
      row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
      row.sel = row:CreateTexture(nil, "BACKGROUND")
      row.sel:SetAllPoints()
      row.sel:SetColorTexture(1, 0.82, 0, 0.18)
      row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
      row.check:SetSize(22, 22)
      row.check:SetPoint("LEFT", 0, 0)
      row.check:SetScript("OnClick", function(self)
        ns.db.watch[row.key] = self:GetChecked() and true or nil
        Changed()
        if R.selected == row.key then DrawDetail() end
      end)
      row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.text:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
      row.text:SetPoint("RIGHT", -4, 0)
      row.text:SetJustifyH("LEFT")
      row.text:SetWordWrap(false)
      row:SetScript("OnClick", function(self)
        R.detail.words.edit:ClearFocus()
        R.selected = self.key
        DrawRecipeList()
        DrawDetail()
      end)
      R.rows[i] = row
    end
    row.key = e.key
    local prof = (e.prof ~= "" and e.prof ~= "Leatherworking") and (" |cff808080(" .. e.prof .. ")|r") or ""
    row.text:SetText(e.name .. prof)
    row.check:SetChecked(ns.db.watch[e.key] and true or false)
    row.sel:SetShown(R.selected == e.key)
    row:Show()
  end
  for i = #entries + 1, #R.rows do R.rows[i]:Hide() end
  child:SetHeight(math.max(1, #entries * 22))
  local learned = next(ns.db.recipes) ~= nil
  R.none:SetShown(not learned)
end

local function BuildRecipes(page)
  local search = Label(page, "Search")
  search:SetPoint("TOPLEFT", 4, -4)
  R.search = Input(page, 160, function() DrawRecipeList() end)
  R.search:SetPoint("LEFT", search, "RIGHT", 10, 0)

  local only = Check(page, "Tagged only", function(on) R.onlyTagged = on; DrawRecipeList() end)
  only:SetPoint("LEFT", R.search, "RIGHT", 10, 0)

  local scroll = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 0, -32)
  scroll:SetPoint("BOTTOMLEFT", 0, 0)
  scroll:SetWidth(254)
  R.child = CreateFrame("Frame", nil, scroll)
  R.child:SetSize(250, 1)
  scroll:SetScrollChild(R.child)

  R.none = Label(page, "Open your Leatherworking window once (on each crafter) so CraftWatch can learn your recipes.",
    "GameFontHighlightSmall")
  R.none:SetPoint("TOPLEFT", 4, -60)
  R.none:SetWidth(240)

  local d = {}
  R.detail = d
  d.title = Label(page, "", "GameFontNormalLarge")
  d.title:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 34, 0)
  d.title:SetPoint("RIGHT", page, "RIGHT", -4, 0)
  d.watch = Check(page, "Watch for this", function(on)
    if R.selected == nil then return end
    ns.db.watch[R.selected] = on or nil
    Changed()
    DrawRecipeList()
  end)
  d.watch:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", -4, -6)
  d.info = Label(page, "", "GameFontHighlightSmall")
  d.info:SetPoint("TOPLEFT", d.watch, "BOTTOMLEFT", 4, -6)
  d.info:SetPoint("RIGHT", page, "RIGHT", -4, 0)
  d.info:SetSpacing(2)
  d.wordsLabel = Label(page, "Your keywords (one per line or comma separated):")
  d.wordsLabel:SetPoint("TOPLEFT", d.info, "BOTTOMLEFT", 0, -12)
  d.words = MultiBox(page, 280, 150, function(text)
    if R.selected == nil then return end
    ns.db.keywords[R.selected] = M.CleanList(text)
    Changed()
  end)
  d.words:SetPoint("TOPLEFT", d.wordsLabel, "BOTTOMLEFT", 0, -6)

  page.Refresh = function()
    DrawRecipeList()
    DrawDetail()
  end
end

---------------------------------------------------------------------------
-- Words tab
---------------------------------------------------------------------------
local function BuildWords(page)
  local s = ns.db.settings
  local reqLabel = Label(page, "Request words: one of these must be in the line")
  reqLabel:SetPoint("TOPLEFT", 4, -4)
  local req = MultiBox(page, 270, 230, function(text)
    s.request = M.CleanList(text)
    Changed()
  end)
  req:SetPoint("TOPLEFT", reqLabel, "BOTTOMLEFT", 0, -6)

  local ignLabel = Label(page, "Ad words: lines with any of these are skipped")
  ignLabel:SetPoint("LEFT", reqLabel, "LEFT", 290, 0)
  local ign = MultiBox(page, 270, 230, function(text)
    s.ignore = M.CleanList(text)
    Changed()
  end)
  ign:SetPoint("TOPLEFT", ignLabel, "BOTTOMLEFT", 0, -6)

  local resetReq = Button(page, "Reset", 80, function()
    s.request = { unpack(ns.DEFAULT_REQUEST) }
    req.edit:SetText(table.concat(s.request, "\n"))
    Changed()
  end)
  resetReq:SetPoint("TOPLEFT", req, "BOTTOMLEFT", 0, -6)
  local resetIgn = Button(page, "Reset", 80, function()
    s.ignore = { unpack(ns.DEFAULT_IGNORE) }
    ign.edit:SetText(table.concat(s.ignore, "\n"))
    Changed()
  end)
  resetIgn:SetPoint("TOPLEFT", ign, "BOTTOMLEFT", 0, -6)

  local link = Check(page, "A linked item counts even without a request word (ads are still skipped)", function(on)
    s.linkNeedsRequest = not on
    Changed()
  end)
  link:SetPoint("TOPLEFT", resetReq, "BOTTOMLEFT", -4, -10)

  local note = Label(page, "Words match whole words, any case: \"lf\" matches \"LF\" but not \"self\".", "GameFontHighlightSmall")
  note:SetPoint("TOPLEFT", link, "BOTTOMLEFT", 4, -8)

  page.Refresh = function()
    SetIfIdle(req.edit, table.concat(s.request, "\n"))
    SetIfIdle(ign.edit, table.concat(s.ignore, "\n"))
    link:SetChecked(not s.linkNeedsRequest)
  end
end

---------------------------------------------------------------------------
-- Channels tab
---------------------------------------------------------------------------
local function WatchedNames()
  local out = {}
  for prefix in pairs(ns.db.channels) do out[#out + 1] = prefix end
  table.sort(out)
  return out
end

local function BuildChannels(page)
  local joinedLabel = Label(page, "Channels you are in now")
  joinedLabel:SetPoint("TOPLEFT", 4, -4)
  local checks = {}
  local namesBox

  local namesLabel = Label(page, "Watched channel names")
  namesLabel:SetPoint("LEFT", joinedLabel, "LEFT", 290, 0)
  namesBox = MultiBox(page, 270, 180, function(text)
    local t = {}
    for _, n in ipairs(M.CleanList(text)) do t[n:lower()] = true end
    ns.db.channels = t
    for _, c in ipairs(checks) do if c:IsShown() and c.name then c:SetChecked(ns.ChannelWatched(c.name)) end end
  end)
  namesBox:SetPoint("TOPLEFT", namesLabel, "BOTTOMLEFT", 0, -6)
  local help = Label(page,
    "One per line. A name matches every channel that starts with it, so \"trade\" covers \"Trade - City\" and any other Trade channel, including ones you join later.",
    "GameFontHighlightSmall")
  help:SetPoint("TOPLEFT", namesBox, "BOTTOMLEFT", 0, -6)
  help:SetWidth(270)
  help:SetSpacing(2)

  local function Draw()
    local joined = ns.JoinedChannels()
    for i, c in ipairs(joined) do
      local cb = checks[i]
      if not cb then
        cb = Check(page, "", function(on)
          ns.SetChannelWatched(checks[i].name, on)
          SetIfIdle(namesBox.edit, table.concat(WatchedNames(), "\n"))
          for _, other in ipairs(checks) do
            if other:IsShown() and other.name then other:SetChecked(ns.ChannelWatched(other.name)) end
          end
        end)
        cb:SetPoint("TOPLEFT", joinedLabel, "BOTTOMLEFT", -4, -6 - (i - 1) * 24)
        checks[i] = cb
      end
      cb.name = c.name
      cb.label:SetText(c.id .. ". " .. c.name)
      cb:SetChecked(ns.ChannelWatched(c.name))
      cb:Show(); cb.label:Show()
    end
    for i = #joined + 1, #checks do checks[i]:Hide(); checks[i].label:Hide(); checks[i].name = nil end
    SetIfIdle(namesBox.edit, table.concat(WatchedNames(), "\n"))
  end
  page:RegisterEvent("CHANNEL_UI_UPDATE")
  page:SetScript("OnEvent", function() if page:IsVisible() then Draw() end end)
  page.Refresh = Draw
end

---------------------------------------------------------------------------
-- General tab
---------------------------------------------------------------------------
local function BuildGeneral(page)
  local s = ns.db.settings
  local gl = Label(page, "Greeting (put in the reply box, you can change it before sending)")
  gl:SetPoint("TOPLEFT", 4, -4)
  local greet = Input(page, 400, function(text) s.greeting = text end)
  greet:SetMaxLetters(255)
  greet:SetPoint("TOPLEFT", gl, "BOTTOMLEFT", 6, -4)

  local opts = {
    { "sound", "Play a sound when a request is found" },
    { "waitCombat", "In combat, wait until combat ends to open the window" },
    { "openOnWhisper", "Open the window when someone you are talking to whispers back" },
    { "quiet", "Quiet: collect requests without sound or popup (minimap button turns blue)" },
    { "quietInInstance", "Be quiet automatically in dungeons and raids" },
    { "paused", "Pause watching chat (requests are not collected)" },
  }
  local checks, prev = {}, greet
  for i, o in ipairs(opts) do
    local c = Check(page, o[2], function(on)
      s[o[1]] = on
      ns.StateChanged()
    end)
    c:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", i == 1 and -10 or 0, i == 1 and -10 or -2)
    c.key = o[1]
    checks[#checks + 1] = c
    prev = c
  end
  local mm = Check(page, "Show the minimap button", function(on) ns.SetMinimapShown(on) end)
  mm:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -2)

  local il = Label(page, "Ignored players (one per line)")
  il:SetPoint("TOPLEFT", mm, "BOTTOMLEFT", 4, -12)
  local ign = MultiBox(page, 270, 100, function(text)
    local t = {}
    for _, n in ipairs(M.CleanList(text)) do t[n:lower()] = true end
    ns.db.ignorePlayers = t
  end)
  ign:SetPoint("TOPLEFT", il, "BOTTOMLEFT", 0, -6)

  local test = Button(page, "Show a test request", 160, function() ns.Test() end)
  test:SetPoint("TOPLEFT", ign, "TOPRIGHT", 20, 0)

  page.Refresh = function()
    SetIfIdle(greet, s.greeting)
    for _, c in ipairs(checks) do c:SetChecked(s[c.key] and true or false) end
    mm:SetChecked(not ns.db.minimap.hide)
    local names = {}
    for n in pairs(ns.db.ignorePlayers) do names[#names + 1] = n end
    table.sort(names)
    SetIfIdle(ign.edit, table.concat(names, "\n"))
  end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local TABS = {
  { "recipes", "Recipes", BuildRecipes },
  { "words", "Words", BuildWords },
  { "channels", "Channels", BuildChannels },
  { "general", "General", BuildGeneral },
}

local function ShowTab(key)
  current = key
  for k, p in pairs(pages) do p:SetShown(k == key) end
  for k, b in pairs(tabs) do
    if k == key then b:LockHighlight() else b:UnlockHighlight() end
  end
  if pages[key].Refresh then pages[key].Refresh() end
end

local function Build()
  frame = CreateFrame("Frame", "CraftWatchSettings", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(620, 460)
  frame:SetPoint("CENTER", 40, -20)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetClampedToScreen(true)
  frame:SetFrameStrata("HIGH")
  frame:SetToplevel(true)
  frame:Hide()
  tinsert(UISpecialFrames, "CraftWatchSettings")

  local title = frame.TitleText or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  if not frame.TitleText then title:SetPoint("TOP", 0, -5) end
  title:SetText("CraftWatch Settings")

  local prev
  for _, t in ipairs(TABS) do
    local key = t[1]
    local b = Button(frame, t[2], 100, function() ShowTab(key) end)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 12, -30) end
    tabs[key] = b
    prev = b

    local page = CreateFrame("Frame", nil, frame)
    page:SetPoint("TOPLEFT", 14, -60)
    page:SetPoint("BOTTOMRIGHT", -14, 12)
    page:Hide()
    t[3](page)
    pages[key] = page
  end

  frame:SetScript("OnShow", function() ShowTab(current) end)
end

function ns.ToggleSettings(tab)
  if not frame then Build() end
  if tab then current = tab end
  if frame:IsShown() and not tab then frame:Hide() else
    frame:Show()
    ShowTab(current)
  end
end

function ns.RefreshSettings()
  if frame and frame:IsShown() and pages[current] and pages[current].Refresh then pages[current].Refresh() end
end

---------------------------------------------------------------------------
-- Options > AddOns entry: a button that opens the window above.
---------------------------------------------------------------------------
function ns.RegisterOptionsPanel()
  local panel = CreateFrame("Frame")
  panel.name = "CraftWatch"
  local t = Label(panel, "CraftWatch", "GameFontNormalLarge")
  t:SetPoint("TOPLEFT", 16, -16)
  local d = Label(panel, "Recipes, keywords, channels and the greeting are set in CraftWatch's own window.",
    "GameFontHighlight")
  d:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -8)
  local b = Button(panel, "Open CraftWatch settings", 200, function()
    if SettingsPanel and SettingsPanel:IsShown() and HideUIPanel then HideUIPanel(SettingsPanel) end
    ns.ToggleSettings("recipes")
  end)
  b:SetPoint("TOPLEFT", d, "BOTTOMLEFT", 0, -12)
  if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
    local category = Settings.RegisterCanvasLayoutCategory(panel, "CraftWatch")
    Settings.RegisterAddOnCategory(category)
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
  end
end
