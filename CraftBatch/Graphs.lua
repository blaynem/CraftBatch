-- CraftBatch: graphs of your sales, to see which items are worth your time.
--   * map:     every item by how many you sell a day and the profit on each, coloured by how
--              often you cancel (and repost) for each sale
--   * compare: one bar per item, for one number at a time
--   * item:    one item day by day
-- Tips (crafts made with the customer's materials) are left out and totalled apart.

local ADDON, ns = ...

local DAY = 86400
local FEW = 5             -- fewer sales than this: shown faded
local MAX_DAYS = 60       -- most days drawn for one item

local BLUE = { 0.20, 0.55, 0.93 }
local GREEN, YELLOW, RED = { 0.04, 0.67, 0.14 }, { 0.98, 0.70, 0.08 }, { 0.86, 0.24, 0.24 }
local GRID, FADED = { 0.25, 0.25, 0.25 }, { 0.5, 0.5, 0.5 }
local LITTLE, SOME = 2, 3.5   -- cancels per sale: up to 2 is little reposting, up to 3.5 some

local function Grey(s) return "|cff999999" .. s .. "|r" end

-- Short money: 142g, 9.8g, 45s
local function Gold(c)
  local a, sign = math.abs(c), c < 0 and "-" or ""
  if a < 50 then return "0" end
  if a >= 9950 and a % 10000 == 0 then return sign .. string.format("%dg", a / 10000) end
  if a >= 999500 then return sign .. string.format("%.0fg", a / 10000) end
  if a >= 9950 then return sign .. string.format("%.1fg", a / 10000) end
  return sign .. string.format("%.0fs", a / 100)
end
local function Num(n) return string.format(n >= 100 and "%.0f" or "%.1f", n) end

---------------------------------------------------------------------------
-- Numbers
---------------------------------------------------------------------------
-- When it sold: when the AH sent the money, else when you collected it.
local function SoldAt(s) return s.mailed or s.t end

-- Per item sold in the last `days` days (nil = everything recorded):
--   { id, name, qty, profit, days, perDay, each, profitDay, cancels = per sale or nil }
-- Also returns the tips (count, gold) and whether lost deposits and cancels are known for
-- those days. If not, profits are before deposits and cancels are the all-time average.
function ns.GraphStats(days)
  local db, now = ns.db, time()
  local from = days and now - days * DAY or 0
  local first, items, tips = {}, {}, { qty = 0, money = 0 }
  local start = now   -- of everything recorded
  for _, b in pairs(db.batches) do
    start = math.min(start, b.started)
    for id in pairs(b.crafts) do first[id] = math.min(first[id] or b.started, b.started) end
  end
  local known = not days or math.max(from, start) >= db.depSince
  local function Add(t, s)
    t.qty, t.profit = t.qty + s.qty, t.profit + s.profit
    if s.via ~= "trade" then t.ah = t.ah + s.qty end
  end
  local all = {}   -- items sold on the AH over all time, for the average cancels
  for _, s in ipairs(db.sales) do
    local at, id = SoldAt(s), s.itemID
    if s.customerMats then
      if at >= from then tips.qty, tips.money = tips.qty + s.qty, tips.money + s.net end
    else
      first[id] = math.min(first[id] or at, at)
      if s.via ~= "trade" then all[id] = (all[id] or 0) + s.qty end
      if at >= from then
        local e = items[id]
        if not e then
          e = { id = id, name = ns.ItemName(id, s.name), qty = 0, ah = 0, profit = 0 }
          items[id] = e
        end
        Add(e, s)
        e.unknown = e.unknown or s.unknown
      end
    end
  end

  local lost, cancels = {}, {}
  if days and known then
    for _, a in ipairs(db.auctions) do
      if a.done >= from then
        lost[a.id] = (lost[a.id] or 0) + (a.dep or 0)
        if a.how == "cancelled" then cancels[a.id] = (cancels[a.id] or 0) + 1 end
      end
    end
  else
    for id, f in pairs(db.fees.items) do
      if not days then lost[id] = f.lost end
      cancels[id] = f.cancels
    end
  end

  local list = {}
  for id, e in pairs(items) do
    e.profit = e.profit - (lost[id] or 0)
    e.days = math.max(1, (now - math.max(from, first[id])) / DAY)
    e.perDay, e.each, e.profitDay = e.qty / e.days, e.profit / e.qty, e.profit / e.days
    local sold = (days and known) and e.ah or all[id]
    if sold and sold > 0 and db.fees.items[id] then e.cancels = (cancels[id] or 0) / sold end
    list[#list + 1] = e
  end
  table.sort(list, function(a, b)
    if a.profitDay ~= b.profitDay then return a.profitDay > b.profitDay end
    return a.id < b.id
  end)
  return list, tips, known
end

-- One item day by day, oldest first, up to today: { t, qty, price, each } (price and each
-- are averages per item, nil on days without a sale). Profit is before deposits.
function ns.GraphDays(itemID, days)
  local byDay, oldest = {}, nil
  for _, s in ipairs(ns.db.sales) do
    if s.itemID == itemID and not s.customerMats then
      local at = SoldAt(s)
      local key = date("%Y%m%d", at)
      local d = byDay[key]
      if not d then d = { qty = 0, gross = 0, profit = 0 } byDay[key] = d end
      d.qty, d.gross, d.profit = d.qty + s.qty, d.gross + s.gross, d.profit + s.profit
      oldest = math.min(oldest or at, at)
    end
  end
  local n = date("*t", time())
  local noon = time({ year = n.year, month = n.month, day = n.day, hour = 12 })   -- safe from clock changes
  local count = days or (oldest and math.floor((noon - oldest) / DAY + 0.5) + 1 or 1)
  count = math.max(1, math.min(MAX_DAYS, count))
  local out = {}
  for i = count - 1, 0, -1 do
    local t = noon - i * DAY
    local d = byDay[date("%Y%m%d", t)]
    out[#out + 1] = { t = t, qty = d and d.qty or 0, price = d and d.gross / d.qty, each = d and d.profit / d.qty }
  end
  return out
end

---------------------------------------------------------------------------
-- Drawing: everything is placed from the top left corner and reused on the next draw.
---------------------------------------------------------------------------
local W, H = 632, 428
local G, listFrame
local pools = {}

local function Take(kind, make)
  local p = pools[kind]
  if not p then p = { n = 0 } pools[kind] = p end
  p.n = p.n + 1
  local o = p[p.n]
  if not o then o = make() p[p.n] = o end
  o:Show()
  return o
end

local function Clear()
  for _, p in pairs(pools) do
    for i = 1, p.n do
      if GameTooltip:GetOwner() == p[i] then GameTooltip:Hide() end
      p[i]:Hide()
    end
    p.n = 0
  end
end

local function Rect(x, y, w, h, c, alpha)
  local t = Take("rect", function() return G:CreateTexture(nil, "ARTWORK") end)
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", x, -y)
  t:SetSize(math.max(1, w), math.max(1, h))
  t:SetColorTexture(c[1], c[2], c[3], alpha or 1)
  return t
end

-- side: which side of the text sits at x ("LEFT", "RIGHT" or "CENTER"); y is its middle.
local function Text(x, y, text, side, width)
  local f = Take("text", function()
    local fs = G:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetWordWrap(false)
    return fs
  end)
  side = side or "LEFT"
  f:ClearAllPoints()
  f:SetPoint(side, G, "TOPLEFT", x, -y)
  f:SetWidth(width or 0)
  f:SetJustifyH(side)
  f:SetText(text)
  return f
end

local function Line(x1, y1, x2, y2, c)
  if not G.CreateLine then return end
  local l = Take("line", function() return G:CreateLine(nil, "ARTWORK") end)
  l:SetThickness(2)
  l:SetColorTexture(c[1], c[2], c[3], 1)
  l:SetStartPoint("TOPLEFT", G, x1, -y1)
  l:SetEndPoint("TOPLEFT", G, x2, -y2)
end

-- An area to hover and click. tip: list of lines, the first one is the title.
local function OnEnter(self)
  if self.raise then self:Raise() end
  if self.hl then self.hl:Show() end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  for i, line in ipairs(self.tip) do
    if i == 1 then GameTooltip:AddLine(line) else GameTooltip:AddLine(line, 1, 1, 1) end
  end
  GameTooltip:Show()
end
local function OnLeave(self)
  if self.hl then self.hl:Hide() end
  GameTooltip:Hide()
end

local function NewHit()
  local b = CreateFrame("Button", nil, G)
  b:SetScript("OnEnter", OnEnter)
  b:SetScript("OnLeave", OnLeave)
  b:SetScript("OnClick", function(self) if self.onClick then self.onClick() end end)
  return b
end

local function Place(b, x, y, w, h, tip, onClick)
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", x, -y)
  b:SetSize(w, h)
  b.tip, b.onClick = tip, onClick
end

local function Hit(x, y, w, h, tip, onClick)
  local b = Take("hit", function()
    local b = NewHit()
    b.hl = b:CreateTexture(nil, "BACKGROUND")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 1, 1, 0.08)
    return b
  end)
  b.hl:Hide()
  Place(b, x, y, w, h, tip, onClick)
end

-- An item's icon with a coloured edge, centred on x, y.
local DOT = 22
local function Dot(x, y, itemID, c, faded, tip, onClick)
  local b = Take("dot", function()
    local b = NewHit()
    b.raise = true
    b.edge = b:CreateTexture(nil, "BACKGROUND")
    b.edge:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 3, -3)
    b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    return b
  end)
  Place(b, x - DOT / 2, y - DOT / 2, DOT, DOT, tip, onClick)
  b.edge:SetColorTexture(c[1], c[2], c[3], 1)
  b.icon:SetTexture(ns.ItemIcon(itemID))
  b:SetAlpha(faded and 0.45 or 1)
end

local function Icon(x, y, itemID)
  local t = Take("icon", function() return G:CreateTexture(nil, "ARTWORK") end)
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", x, -y)
  t:SetSize(16, 16)
  t:SetTexture(ns.ItemIcon(itemID))
end

local function Btn(x, y, w, label, selected, onClick)
  local b = Take("button", function() return CreateFrame("Button", nil, G, "UIPanelButtonTemplate") end)
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", x, -y)
  b:SetSize(w, 20)
  b:SetText(label)
  b:SetScript("OnClick", onClick)
  ns.MarkTab(b, selected)
end

---------------------------------------------------------------------------
-- Views
---------------------------------------------------------------------------
local METRICS = {
  { key = "profitDay", label = "Profit a day", show = Gold },
  { key = "each", label = "Profit each", show = Gold },
  { key = "perDay", label = "Sold a day", show = Num },
  { key = "cancels", label = "Cancels per sale", show = Num, low = true },   -- low = less is better
}

local function UI() return ns.db.ui end
local function Set(key, value)
  UI()[key] = value
  ns.Refresh()
end
local function OpenItem(id)
  UI().graphItem, UI().graph = id, "item"
  ns.Refresh()
end

local function Effort(e)
  if not e.cancels then return FADED end
  return e.cancels <= LITTLE and GREEN or e.cancels <= SOME and YELLOW or RED
end

local function ItemTip(e, known, days)
  local before = known and "" or Grey(" (before deposits)")
  local tip = { e.name,
    string.format("Sold %s a day  (%d in %s days)", Num(e.perDay), e.qty, Num(e.days)),
    "Profit each: " .. Gold(e.each) .. before,
    "Profit a day: " .. Gold(e.profitDay) .. before,
  }
  if e.cancels then
    tip[#tip + 1] = "Cancels per sale: " .. Num(e.cancels) .. ((days and not known) and Grey(" (all time)") or "")
  end
  if e.unknown then tip[#tip + 1] = "Some mats had no known price: the real profit is lower." end
  if e.qty < FEW then tip[#tip + 1] = Grey("Only a few sales, so don't read too much into it.") end
  tip[#tip + 1] = Grey("Click for its sales day by day.")
  return tip
end

local TICKS = { 1000, 500, 200, 100, 50, 20, 10, 5, 2, 1, 0.5, 0.2, 0.1, 0.05, 0.02, 0.01 }

-- Square root scales: most items sit at the low end, this spreads them out.
local function MapView(list, known, days)
  Text(0, 36, "Further right sells more, higher up pays more. The top right is the best use of your time.", "LEFT", W)
  local L, R, T, B = 46, W - 16, 68, 372
  local maxX, maxY = 0.1, 100
  for _, e in ipairs(list) do maxX, maxY = math.max(maxX, e.perDay), math.max(maxY, e.each) end
  maxX, maxY = maxX * 1.15, maxY * 1.2
  local function X(v) return L + (R - L) * math.sqrt(math.max(0, v) / maxX) end
  local function Y(v) return B - (B - T) * math.sqrt(math.max(0, v) / maxY) end

  Rect(L, B, R - L, 1, FADED)
  Rect(L, T, 1, B - T, FADED)
  Text(L - 6, B, "0", "RIGHT")
  Text(L, B + 12, "0", "CENTER")
  local lastX, lastY = R + 40, T - 28
  for _, v in ipairs(TICKS) do
    local x, y = X(v), Y(v * 10000)
    if v <= maxX and x - L >= 36 and lastX - x >= 36 then
      Rect(x, T, 1, B - T, GRID)
      Text(x, B + 12, tostring(v), "CENTER")
      lastX = x
    end
    if v * 10000 <= maxY and B - y >= 24 and y - lastY >= 24 then
      Rect(L, y, R - L, 1, GRID)
      Text(L - 6, y, Gold(v * 10000), "RIGHT")
      lastY = y
    end
  end
  Text(L, 56, Grey("Profit each"), "LEFT")
  Text(R, B + 26, Grey("Sold a day"), "RIGHT")

  -- Best earners last, so they end up on top.
  for i = #list, 1, -1 do
    local e = list[i]
    -- (at a loss: sits on the bottom line)
    Dot(X(e.perDay), math.min(Y(e.each), B - DOT / 2), e.id, Effort(e), e.qty < FEW, ItemTip(e, known, days), function() OpenItem(e.id) end)
  end

  local x = L
  Text(x, B + 26, Grey("Cancels per sale:"), "LEFT")
  x = x + 100
  for _, k in ipairs({ { GREEN, "up to " .. LITTLE }, { YELLOW, "up to " .. SOME }, { RED, "more" }, { FADED, "unknown" } }) do
    Rect(x, B + 21, 10, 10, k[1])
    Text(x + 15, B + 26, k[2], "LEFT")
    x = x + 76
  end
end

local ROWS, ROW = 16, 20
local offset = 0
local function CompareView(list, known, days)
  local m = METRICS[1]
  for _, k in ipairs(METRICS) do if k.key == UI().graphMetric then m = k end end
  local x = 0
  for _, k in ipairs(METRICS) do
    Btn(x, 28, 112, k.label, k == m, function() offset = 0 Set("graphMetric", k.key) end)
    x = x + 114
  end
  local rows, lo, hi = {}, 0, 0
  for _, e in ipairs(list) do
    local v = e[m.key]
    if v then
      rows[#rows + 1] = e
      lo, hi = math.min(lo, v), math.max(hi, v)
    end
  end
  table.sort(rows, function(a, b)
    local va, vb = a[m.key], b[m.key]
    if va ~= vb then
      if m.low then return va < vb end
      return va > vb
    end
    return a.id < b.id
  end)
  if #rows == 0 then Text(0, 70, Grey("Nothing to show yet.")) return end
  offset = math.max(0, math.min(offset, #rows - ROWS))

  local L, R, T = 204, W - 56, 58
  local span = math.max(hi - lo, 0.001)
  local zero = L + (R - L) * -lo / span
  for i = 1, math.min(ROWS, #rows - offset) do
    local e = rows[i + offset]
    local v, y = e[m.key], T + (i - 1) * ROW
    local len = (R - L) * math.abs(v) / span
    Hit(0, y, W, ROW, ItemTip(e, known, days), function() OpenItem(e.id) end)
    Icon(2, y + 2, e.id)
    Text(24, y + ROW / 2, e.qty < FEW and Grey(e.name) or e.name, "LEFT", L - 30)
    Rect(v < 0 and zero - len or zero, y + 4, len, ROW - 8, v < 0 and RED or BLUE, e.qty < FEW and 0.45 or 1)
    Text((v < 0 and zero or zero + len) + 5, y + ROW / 2, m.show(v), "LEFT")
  end
  Rect(zero, T, 1, math.min(ROWS, #rows - offset) * ROW, FADED)
  if #rows > ROWS then
    Text(W, T + ROWS * ROW + 10, Grey(string.format("%d-%d of %d, scroll for more", offset + 1, math.min(#rows, offset + ROWS), #rows)), "RIGHT")
  end
end

-- The next round number up.
local function Nice(v)
  if v <= 0 then return 1 end
  local p = 10 ^ math.floor(math.log(v) / math.log(10))
  for _, k in ipairs({ 1, 1.5, 2, 3, 4, 5, 6, 8, 10 }) do
    if k * p >= v * 0.9999 then return k * p end
  end
  return 10 * p
end

local function ItemView(list, days)
  local id = UI().graphItem or (list[1] and list[1].id)
  if not id then Text(0, 70, Grey("Nothing sold yet.")) return end
  local data, name = ns.GraphDays(id, days), nil
  for _, s in ipairs(ns.db.sales) do if s.itemID == id then name = s.name end end
  Icon(0, 29, id)
  Text(22, 37, "|cffffd100" .. ns.ItemName(id, name) .. "|r" .. Grey("   (pick another one in the other two graphs)"), "LEFT", W - 24)

  local L, R = 52, W - 6
  local step = (R - L) / #data
  local bar = math.max(2, math.min(24, step - 2))
  local function Mid(i) return L + (i - 0.5) * step end
  local maxQty, maxEach, minEach, loPrice, hiPrice = 1, 0, 0, nil, nil
  for _, d in ipairs(data) do
    maxQty = math.max(maxQty, d.qty)
    if d.price then
      maxEach, minEach = math.max(maxEach, d.each), math.min(minEach, d.each)
      loPrice, hiPrice = math.min(loPrice or d.price, d.price), math.max(hiPrice or d.price, d.price)
    end
  end

  local PH = 88   -- height of one graph
  -- Title, then the scale: value -> y, with labelled lines at `marks`.
  local function Panel(top, title, lo, hi, marks, show)
    Text(L, top - 10, Grey(title), "LEFT")
    local function Y(v) return top + PH * (1 - (v - lo) / (hi - lo)) end
    for _, v in ipairs(marks) do
      Rect(L, Y(v), R - L, 1, v == 0 and FADED or GRID)
      Text(L - 6, Y(v), show(v), "RIGHT")
    end
    return Y
  end

  local top = maxQty <= 10 and maxQty or math.ceil(Nice(maxQty))
  local Y1 = Panel(74, "Sold", 0, top, { 0, top }, function(v) return tostring(v) end)
  for i, d in ipairs(data) do
    if d.qty > 0 then Rect(Mid(i) - bar / 2, Y1(d.qty), bar, Y1(0) - Y1(d.qty), BLUE) end
  end

  if loPrice then
    local pad = math.max((hiPrice - loPrice) * 0.15, hiPrice * 0.02, 1)
    local Y2 = Panel(190, "Average sale price", loPrice - pad, hiPrice + pad,
      hiPrice - loPrice > hiPrice * 0.005 and { loPrice, hiPrice } or { hiPrice }, Gold)
    local px, py
    for i, d in ipairs(data) do
      if d.price then
        local x, y = Mid(i), Y2(d.price)
        if px then Line(px, py, x, y, BLUE) end
        Rect(x - 4, y - 4, 8, 8, BLUE)
        px, py = x, y
      end
    end

    local hi, lo = maxEach > 0 and Nice(maxEach) or 0, minEach < 0 and -Nice(-minEach) or 0
    if hi == lo then hi = 100 end
    local marks = { 0 }
    -- (skip a label that would sit on top of the zero line's)
    if hi > (hi - lo) * 0.15 then marks[#marks + 1] = hi end
    if -lo > (hi - lo) * 0.15 then marks[#marks + 1] = lo end
    local Y3 = Panel(306, "Profit each, before deposits", lo, hi, marks, Gold)
    for i, d in ipairs(data) do
      if d.each then
        Rect(Mid(i) - bar / 2, Y3(math.max(0, d.each)), bar, math.abs(Y3(d.each) - Y3(0)), d.each < 0 and RED or BLUE)
      end
    end
  end

  local every = math.ceil(40 / step)
  for i, d in ipairs(data) do
    if (#data - i) % every == 0 then Text(Mid(i), 306 + PH + 12, date("%m/%d", d.t), "CENTER") end
    Hit(L + (i - 1) * step, 60, step, 306 + PH - 60, d.price and { date("%m/%d", d.t), "Sold: " .. d.qty,
      "Average price: " .. Gold(d.price), "Profit each: " .. Gold(d.each) } or { date("%m/%d", d.t), "Nothing sold" })
  end
end

local VIEWS = { { "map", "Where to spend time", 146 }, { "compare", "Compare items", 110 }, { "item", "One item", 80 } }
local RANGES = { { 7, "7 days" }, { 30, "30 days" }, { 0, "All" } }

local function Draw()
  Clear()
  local view, range = UI().graph or "map", UI().graphDays or 7
  local x = 0
  for _, v in ipairs(VIEWS) do
    Btn(x, 0, v[3], v[2], v[1] == view, function() Set("graph", v[1]) end)
    x = x + v[3] + 2
  end
  x = W - 3 * 64
  for _, r in ipairs(RANGES) do
    Btn(x, 0, 62, r[2], r[1] == range, function() Set("graphDays", r[1]) end)
    x = x + 64
  end

  local days = range > 0 and range or nil
  local list, tips, known = ns.GraphStats(days)
  if view == "item" then ItemView(list, days) return end
  if #list == 0 then
    Text(0, 70, Grey(days and "Nothing sold in these days." or "Nothing sold yet."))
    return
  end
  if view == "compare" then CompareView(list, known, days) else MapView(list, known, days) end
  local note = known and "Profit is after lost deposits." or
    string.format("Profit is before lost deposits until %d days of them are recorded. Cancels are all time.", days)
  if tips.qty > 0 then note = note .. string.format("  Tips not included: %s from %d.", Gold(tips.money), tips.qty) end
  Text(0, H - 7, Grey(note), "LEFT", W)
end

---------------------------------------------------------------------------
-- The frame: covers the list of rows while the graphs are open.
---------------------------------------------------------------------------
function ns.CreateGraphs(parent, scroll)
  listFrame = scroll
  G = CreateFrame("Frame", nil, parent)
  G:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, 0)
  G:SetSize(W, H)
  G:EnableMouseWheel(true)
  G:SetScript("OnMouseWheel", function(_, delta)
    if UI().graph ~= "compare" then return end
    offset = math.max(0, offset - delta * 3)
    ns.Refresh()
  end)
  G:Hide()
end

function ns.ShowGraphs(show)
  listFrame:SetShown(not show)
  G:SetShown(show)
  if show then Draw() end
end
