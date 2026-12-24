-- CraftBatch: window and slash commands.
-- The window is a list of rows. Item rows show the item's icon; hovering the icon shows
-- the item tooltip (with Auctionator's price and CraftBatch's cost lines), and
-- shift-click links the item in chat.

local ADDON, ns = ...
local M = function(c) return ns.Money(c) end

local WIDTH, ROW_H = 690, 22
local SIDE = 190          -- width of the batch list on the left
-- Column layout: x offset, width, justify. Column 1 is the item name (after the icon).
local COLS = {
  { 42, 196, "LEFT" },
  { 240, 50, "RIGHT" },
  { 294, 76, "RIGHT" },
  { 374, 78, "RIGHT" },
  { 456, 78, "RIGHT" },
  { 538, 78, "RIGHT" },
}

local frame, child, startBtn, sideChild
local rows, used = {}, 0
local expanded = {}   -- [key] = true for rows whose details are open

local function Color(hex, s) return "|cff" .. hex .. s .. "|r" end
local function Gold(s) return Color("ffd100", s) end
local function Grey(s) return Color("999999", s) end
-- A cost that is missing a material nobody knows a price for.
local function Cost(v, unknown) return M(v) .. (unknown and Color("ff4444", "?") or "") end
local function ProfitColor(v) return Color(v >= 0 and "33ff33" or "ff4444", M(v)) end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
-- Tooltip for row `r`, anchored to `owner`. withItem: include the item tooltip.
local function ShowRowTip(r, owner, withItem)
  local itemID = withItem and r.itemID
  if not (itemID or r.tip) then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if itemID then
    if GameTooltip.SetItemByID then GameTooltip:SetItemByID(itemID)
    else GameTooltip:SetHyperlink("item:" .. itemID) end
  end
  for _, line in ipairs(r.tip or {}) do GameTooltip:AddLine(line, 1, 1, 1, true) end
  GameTooltip:Show()
end

-- Hovering the row. Item rows only show a tooltip over their icon (r.hover).
local function RowOnEnter(self)
  if not self.iconTip then ShowRowTip(self, self, true) end
end

local function RowOnClick(self)
  if self.itemID and IsModifiedClick and IsModifiedClick("CHATLINK") then
    local link = select(2, ns.GetItemInfo(self.itemID))
    if link then ChatEdit_InsertLink(link) end
  elseif self.onClick then
    self.onClick()
  end
end

local function GetRow()
  used = used + 1
  local r = rows[used]
  if not r then
    r = CreateFrame("Button", nil, child)
    r:SetSize(WIDTH - 50, ROW_H)
    r:SetPoint("TOPLEFT", 0, -(used - 1) * ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bg:SetColorTexture(0, 0, 0, 0.35)
    r.toggle = r:CreateTexture(nil, "ARTWORK")
    r.toggle:SetSize(14, 14)
    r.toggle:SetPoint("LEFT", 2, 0)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.08)
    r.cols = {}
    for i, spec in ipairs(COLS) do
      local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetPoint("LEFT", spec[1], 0)
      fs:SetWidth(spec[2])
      fs:SetJustifyH(spec[3])
      fs:SetWordWrap(false)
      r.cols[i] = fs
    end
    -- Small -/+ buttons at the right end of the name column (plan rows)
    r.minus = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
    r.minus:SetSize(20, 18)
    r.minus:SetText("-")
    r.minus:SetPoint("LEFT", 192, 0)
    r.plus = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
    r.plus:SetSize(20, 18)
    r.plus:SetText("+")
    r.plus:SetPoint("LEFT", 214, 0)
    -- Button in the details of a row (traded sales)
    r.action = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
    r.action:SetSize(130, 18)
    r.action:SetPoint("LEFT", 58, 0)
    -- Second button next to it (trades that look like a tip)
    r.action2 = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
    r.action2:SetSize(100, 18)
    r.action2:SetPoint("LEFT", 192, 0)
    -- Line through the name (finished plan entries)
    r.strike = r:CreateTexture(nil, "OVERLAY", nil, 7)
    r.strike:SetColorTexture(0.8, 0.8, 0.8, 0.9)
    r.strike:SetHeight(1)
    r.full = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.full:SetPoint("LEFT", 6, 0)
    r.full:SetWidth(WIDTH - 60)
    r.full:SetJustifyH("LEFT")
    r.full:SetWordWrap(false)
    -- Hover area over the icon, the only place item rows show their tooltip.
    -- A button so clicks still open the row / shift-click links the item.
    r.hover = CreateFrame("Button", nil, r)
    r.hover:RegisterForClicks("LeftButtonUp")
    r.hover:SetScript("OnEnter", function(self) ShowRowTip(r, self, true) end)
    r.hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.hover:SetScript("OnClick", function() RowOnClick(r) end)
    r.hover:Hide()
    r:SetScript("OnEnter", RowOnEnter)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", RowOnClick)
    r:RegisterForClicks("LeftButtonUp")
    rows[used] = r
  end
  r.itemID, r.tip, r.onClick, r.iconTip = nil, nil, nil, nil
  r.hover:Hide()
  r.icon:Hide()
  r.icon:SetSize(18, 18)
  r.icon:ClearAllPoints()
  r.icon:SetPoint("LEFT", 20, 0)
  r.cols[1]:ClearAllPoints()
  r.cols[1]:SetPoint("LEFT", COLS[1][1], 0)
  r.cols[1]:SetWidth(COLS[1][2])
  r.toggle:Hide()
  r.minus:Hide()
  r.plus:Hide()
  r.action:Hide()
  r.action2:Hide()
  r.strike:Hide()
  r.strike:ClearAllPoints()
  r.strike:SetPoint("LEFT", r.cols[1], "LEFT", -1, 0)
  r.icon:SetDesaturated(false)
  r.bg:Hide()
  r.hl:Hide()
  r.full:SetText("")
  for _, fs in ipairs(r.cols) do fs:SetText("") end
  r:Show()
  return r
end

-- A line of free text across the whole row.
local function AddText(text)
  local r = GetRow()
  r.full:SetText(text or "")
  return r
end

-- Column labels for the section below.
local function AddHeader(...)
  local r = GetRow()
  for i = 1, select("#", ...) do r.cols[i]:SetText(Gold(select(i, ...) or "")) end
  return r
end

-- A row of values. itemID (optional) adds the icon and the item tooltip.
local function AddRow(itemID, ...)
  local r = GetRow()
  r.itemID = itemID
  if itemID then
    r.icon:SetTexture(ns.ItemIcon(itemID))
    r.icon:Show()
    r.hl:Show()
  end
  for i = 1, select("#", ...) do r.cols[i]:SetText(select(i, ...) or "") end
  return r
end

local function Clickable(r, onClick, tip)
  r.onClick, r.tip = onClick, tip
  r.hl:Show()
  return r
end

-- Make a row open/close a details section under it. Returns true if it is open.
local function Expandable(r, key)
  local open = expanded[key]
  r.toggle:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
  r.toggle:Show()
  r.hl:Show()
  r.onClick = function()
    expanded[key] = not expanded[key] or nil
    ns.Refresh()
  end
  return open
end

-- Indented rows on a dark background, for the details under an open row.
local function Indent(r)
  r.bg:Show()
  r.icon:SetSize(14, 14)
  r.icon:ClearAllPoints()
  r.icon:SetPoint("LEFT", 40, 0)
  r.cols[1]:ClearAllPoints()
  r.cols[1]:SetPoint("LEFT", 58, 0)
  r.cols[1]:SetWidth(COLS[1][2] - 16)
  return r
end

local function AddDetailHeader(...)
  local r = Indent(GetRow())
  for i = 1, select("#", ...) do r.cols[i]:SetText(Color("c8a560", select(i, ...) or "")) end
  return r
end

local function AddDetailRow(itemID, ...)
  return Indent(AddRow(itemID, ...))
end

local function AddDetailText(text)
  local r = Indent(GetRow())
  r.cols[1]:SetWidth(WIDTH - 120)
  r.cols[1]:SetText(text)
  return r
end

-- Material breakdown. `acc` = { [reagentID] = { qty, cost, est } } totalled over
-- `units` crafted items; shown per item.
local function ReagentDetails(acc, units)
  if not acc or not next(acc) or not units or units <= 0 then
    AddDetailText(Grey("No material details recorded (crafted before this was tracked)."))
    return
  end
  AddDetailHeader("Material", "Qty ea", "Paid ea", "Cost / item", "AH now ea", "AH / item")
  local list = {}
  for rid, r in pairs(acc) do list[#list + 1] = { id = rid, r = r, name = ns.ItemName(rid) } end
  table.sort(list, function(a, b) return a.r.cost > b.r.cost end)
  local total, totalNow, anyEst, missingNow, anyUnknown = 0, 0, false, false, false
  for _, e in ipairs(list) do
    local r = e.r
    local qtyEa = r.qty / units
    local paidEa = r.qty > 0 and r.cost / r.qty or 0
    local costPerItem = r.cost / units
    local now = ns.MarketPrice(e.id)
    total = total + costPerItem
    if now then totalNow = totalNow + now * qtyEa else missingNow = true end
    local paid = M(paidEa)
    if r.est > 0 then paid = paid .. Color("ff9933", "*") anyEst = true end
    if (r.unk or 0) > 0 then paid = paid .. Color("ff4444", "?") anyUnknown = true end
    AddDetailRow(e.id, e.name, (qtyEa % 1 == 0) and qtyEa or string.format("%.2f", qtyEa),
      paid, M(costPerItem), now and M(now) or Grey("-"), now and M(now * qtyEa) or Grey("-"))
  end
  local line = "Materials per item: " .. Gold(M(total))
  if totalNow > 0 then
    line = line .. "     Same mats at AH now: " .. M(totalNow) .. (missingNow and Grey(" (some prices missing)") or "")
  end
  AddDetailText(line)
  if anyEst then AddDetailText(Color("ff9933", "*") .. Grey(" no tracked purchase: costed at the AH price when crafted")) end
  if anyUnknown then AddDetailText(Color("ff4444", "?") .. Grey(" no price known when crafted: not in the cost, so the real profit is lower")) end
end

-- Every purchase of a material in a batch.
local function PurchaseDetails(itemID, m)
  if not (m.buys and #m.buys > 0) then
    AddDetailText(Grey("No purchase details recorded (bought before this was tracked)."))
    return
  end
  AddDetailHeader("Bought", "Qty", "Price ea", "Total", "", "")
  local lo, hi
  for _, p in ipairs(m.buys) do
    local ea = p.price / p.qty
    lo, hi = math.min(lo or ea, ea), math.max(hi or ea, ea)
    AddDetailRow(itemID, date("%m/%d %H:%M", p.t), p.qty, M(ea), M(p.price), "", "")
  end
  local now = ns.MarketPrice(itemID)
  local line = string.format("Avg %s   Low %s   High %s", Gold(M(m.spent / m.bought)), M(lo), M(hi))
  if now then line = line .. "   AH now " .. M(now) end
  AddDetailText(line)
end

---------------------------------------------------------------------------
-- Views
---------------------------------------------------------------------------
local function SortedByName(t)
  local list = {}
  for id, v in pairs(t) do list[#list + 1] = { id = id, v = v, name = ns.ItemName(id, v.name) } end
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

local function BatchIDs()
  local ids = {}
  for id in pairs(ns.db.batches) do ids[#ids + 1] = id end
  table.sort(ids)
  return ids
end

-- Totals for a batch: money spent on mats, mat cost that went into crafts, sales.
local function BatchTotals(b)
  local spent, usedCost, crafted = 0, 0, 0
  for _, m in pairs(b.mats) do spent = spent + m.spent end
  for _, c in pairs(b.crafts) do
    -- Intermediates used in other crafts (Cured Rugged Hide -> armor) count once, inside
    -- the final item: subtract their quantity and the cost they passed on.
    usedCost = usedCost + c.matCost - (c.usedCost or 0)
    crafted = crafted + c.qty - (c.usedQty or 0)
  end
  usedCost = usedCost - (b.sold.customerMats or 0)   -- not your materials
  local net = b.sold.gross - b.sold.cut
  return spent, usedCost, crafted, net, net - b.sold.matCost
end

local function ShowBatch(id)
  ns.db.ui.view, ns.db.ui.viewBatch = "batch", id
  ns.Refresh()
end

local function BatchesView()
  local ids = BatchIDs()
  AddText(Gold("ALL BATCHES") .. Grey("   (click a batch to open it)"))
  if #ids == 0 then AddText("Nothing yet. Buy materials on the AH or craft something; tracking is automatic.") return end
  AddHeader("Batch", "Crafted", "Mats spent", "Mats in crafts", "Sold (net)", "Profit")
  local tSpent, tUsed, tNet, tProfit = 0, 0, 0, 0
  for i = #ids, 1, -1 do
    local b = ns.db.batches[ids[i]]
    local spent, usedCost, crafted, net, profit = BatchTotals(b)
    tSpent, tUsed, tNet, tProfit = tSpent + spent, tUsed + usedCost, tNet + net, tProfit + profit
    local label = b.name .. (ns.db.active == b.id and Color("33ff33", " (running)") or "")
    local r = AddRow(nil, label, crafted, M(spent), M(usedCost), M(net), b.sold.qty > 0 and ProfitColor(profit) or Grey("-"))
    Clickable(r, function() ShowBatch(b.id) end, {
      b.name,
      "Started " .. date("%m/%d %H:%M", b.started) .. (b.ended and ("  Ended " .. date("%m/%d %H:%M", b.ended)) or ""),
    })
  end
  AddText("")
  AddRow(nil, Gold("Total"), "", Gold(M(tSpent)), Gold(M(tUsed)), Gold(M(tNet)), ProfitColor(tProfit))
end

local function BatchView(b)
  if not b then
    AddText("Nothing tracked yet.")
    AddText("Buy materials on the AH and craft: tracking is automatic, no need to start anything.")
    return
  end
  local spent, usedCost, crafted, net, profit = BatchTotals(b)
  local status = ns.db.active == b.id and Color("33ff33", "RUNNING")
    or Grey("ended " .. date("%m/%d %H:%M", b.ended or 0))
  AddText(Gold(b.name) .. "   " .. status .. Grey("   started " .. date("%m/%d %H:%M", b.started)))
  AddText(string.format("Spent on materials: %s     Mat cost in crafts: %s     Crafted: %d",
    Gold(M(spent)), M(usedCost), crafted))
  AddText(string.format("Sold: %d  for %s net     Profit on sold items: %s",
    b.sold.qty, M(net), b.sold.qty > 0 and ProfitColor(profit) or Grey("-")))
  AddText("")

  AddText(Gold("MATERIALS BOUGHT"))
  AddHeader("Item", "Qty", "Avg price", "Spent", "Used", "Left")
  local any = false
  for _, e in ipairs(SortedByName(b.mats)) do
    local m = e.v
    if m.bought > 0 then
      any = true
      local r = AddRow(e.id, e.name, m.bought, M(m.spent / m.bought), M(m.spent), m.used, m.onHand)
      if Expandable(r, "mat:" .. b.id .. ":" .. e.id) then PurchaseDetails(e.id, m) end
    end
  end
  if any then
    AddRow(nil, Gold("Total spent on materials"), "", "", Gold(M(spent)), "", "")
  else
    AddText(Grey("  No purchases yet."))
  end
  AddText("")

  -- Split: items used as reagents in other crafts vs. the ones made to sell.
  local finals, inters = {}, {}
  for _, e in ipairs(SortedByName(b.crafts)) do
    if (e.v.usedQty or 0) > 0 then inters[#inters + 1] = e else finals[#finals + 1] = e end
  end

  AddText(Gold("CRAFTED TO SELL"))
  AddHeader("Item", "Qty", "Mats ea", "Mats total", "AH price", "Profit ea")
  for _, e in ipairs(finals) do
    local c = e.v
    local unit = c.qty > 0 and c.matCost / c.qty or 0
    local market = ns.MarketPrice(e.id)
    local r = AddRow(e.id, e.name, c.qty, Cost(unit, c.unknown), Cost(c.matCost, c.unknown), market and M(market) or Grey("-"),
      market and ProfitColor(ns.AfterCut(market) - unit) or Grey("-"))
    if c.estCost > 0 then
      r.tip = { " ", Grey(string.format("%s of the mat cost is estimated (reagents with no tracked purchase).", M(c.estCost))) }
    end
    if Expandable(r, "craft:" .. b.id .. ":" .. e.id) then ReagentDetails(c.reagents, c.qty) end
  end
  if #finals == 0 then AddText(Grey("  Nothing crafted yet.")) end

  if #inters > 0 then
    AddText("")
    AddText(Gold("USED IN OTHER CRAFTS") .. Grey("   (leftovers are in Stock, ready to sell)"))
    AddHeader("Item", "Made", "Used", "Left", "Mats ea", "Left value")
    for _, e in ipairs(inters) do
      local c = e.v
      local unit = c.qty > 0 and c.matCost / c.qty or 0
      local left = 0   -- still in stock from this batch (not used, not sold)
      local s = ns.db.stock[e.id]
      for _, lot in ipairs(s and s.lots or {}) do
        if lot.batch == b.id then left = left + lot.qty end
      end
      local r = AddRow(e.id, e.name, c.qty, c.usedQty, left, M(unit), left > 0 and M(unit * left) or Grey("-"))
      r.tip = { " ", Grey(string.format("%d went into other crafts at %s each; that cost is counted in those items.", c.usedQty, M(unit))) }
      if Expandable(r, "craft:" .. b.id .. ":" .. e.id) then ReagentDetails(c.reagents, c.qty) end
    end
  end
end

local function StockButtons(r, itemID)
  r.cols[1]:SetWidth(COLS[1][2] - 50)
  r.minus:SetScript("OnClick", function()
    ns.RemoveStock(itemID, IsShiftKeyDown() and 5 or 1)
  end)
  r.plus:SetScript("OnClick", function()
    ns.AddStock(itemID, IsShiftKeyDown() and 5 or 1)
  end)
  r.minus:Show()
  r.plus:Show()
end

local function StockView()
  AddText(Gold("CRAFTED ITEMS ON HAND") .. Grey("   (not yet sold; -/+ to fix a count by hand, shift-click = 5)"))
  AddHeader("Item", "Qty", "Mats ea", "Mats total", "AH price", "Profit ea")
  local any = false
  for _, e in ipairs(SortedByName(ns.db.stock)) do
    local qty, unit = ns.StockQty(e.id)
    if qty > 0 then
      any = true
      local market = ns.MarketPrice(e.id)
      local unknown = false
      for _, lot in ipairs(e.v.lots) do unknown = unknown or lot.unk end
      local r = AddRow(e.id, e.name, qty, Cost(unit, unknown), Cost(unit * qty, unknown), market and M(market) or Grey("-"),
        market and ProfitColor(ns.AfterCut(market) - unit) or Grey("-"))
      StockButtons(r, e.id)
      if Expandable(r, "stock:" .. e.id) then
        local acc = {}
        for _, lot in ipairs(e.v.lots) do ns.AddReagents(acc, ns.LotReagents(lot, e.id), lot.qty) end
        ReagentDetails(acc, qty)
      end
    end
  end
  if not any then AddText(Grey("  Nothing tracked.")) end
end

-- Button to say whose materials a traded item was made with.
local function CustomerMatsButton(s)
  local tip = s.customerMats ~= nil
  local r = AddDetailText(Grey(tip and "Made with the customer's mats, the money is a tip." or "Click if they gave you the mats and the money was a tip."))
  r.cols[1]:SetPoint("LEFT", 196, 0)
  r.cols[1]:SetWidth(WIDTH - 260)
  r.action:SetText(tip and "Used my mats" or "Customer's mats")
  r.action:SetScript("OnClick", function() ns.SetCustomerMats(s, not tip) end)
  r.action:Show()
end

-- Trades that were probably tips, on top of Sales whatever their age.
local function TipQuestions(sales)
  local any = false
  for i = #sales, 1, -1 do
    local s = sales[i]
    if ns.LooksLikeTip(s) then
      if not any then
        any = true
        AddText(Gold("WAS THIS A TIP?") .. Grey("   (you got far less than the mats cost)"))
        AddHeader("Item", "Qty", "Sold for", "Net", "Mats", "Profit")
      end
      AddRow(s.itemID, ns.ItemName(s.itemID, s.name), s.qty, M(s.gross), M(s.net), Cost(s.matCost, s.unknown), ProfitColor(s.profit))
      local r = AddDetailText(Grey("Traded" .. (s.buyer and (" to " .. s.buyer) or "") .. " " .. date("%m/%d %H:%M", s.t)))
      r.cols[1]:SetPoint("LEFT", 302, 0)
      r.cols[1]:SetWidth(WIDTH - 366)
      r.action:SetText("Customer's mats")
      r.action:SetScript("OnClick", function() ns.SetCustomerMats(s, true) end)
      r.action:Show()
      r.action2:SetText("Not a tip")
      r.action2:SetScript("OnClick", function() ns.SetNotTip(s) end)
      r.action2:Show()
    end
  end
  if any then AddText("") end
end

local function Duration(s)
  if s < 3600 then return string.format("%dm", math.floor(s / 60)) end
  return string.format("%dh %dm", math.floor(s / 3600), math.floor(s % 3600 / 60))
end

local SALES_PAGE = 200
local salesShown = SALES_PAGE   -- "Show older" adds another page
local function SalesView()
  local sales = ns.db.sales
  TipQuestions(sales)
  AddText(Gold("SALES") .. Grey("   (newest first; open a trade to mark it as a tip made with the customer's mats)"))
  if #sales == 0 then AddText(Grey("  No sales logged yet.")) return end
  local total = 0
  for _, r in ipairs(sales) do total = total + r.profit end
  local lost = ns.FeeTotals().lost
  AddText("Total profit: " .. ProfitColor(total) .. (lost > 0
    and ("     " .. Color("ff4444", "Lost deposits: " .. M(lost)) .. "     After AH losses: " .. ProfitColor(total - lost)) or ""))
  AddHeader("Item", "Qty", "Sold for", "Net", "Mats", "Profit")
  local first = math.max(1, #sales - salesShown + 1)
  for i = #sales, first, -1 do
    local s = sales[i]
    local traded = s.via == "trade"
    local tip = s.customerMats ~= nil   -- made with the customer's materials
    local how = traded and ((tip and "Tip" or "Traded") .. (s.buyer and ((tip and " from " or " to ") .. s.buyer) or "")) or "Sold"
    local cutText = traded and "no AH cut" or ("AH cut " .. M(s.cut))
    local r = AddRow(s.itemID, ns.ItemName(s.itemID, s.name), s.qty, M(s.gross), M(s.net),
      tip and Grey("customer's") or Cost(s.matCost, s.unknown), ProfitColor(s.profit))
    r.tip = {
      " ",
      how .. " " .. date("%m/%d %H:%M", s.t),
      tip and "Made with the customer's mats" or string.format("Mats %s ea  |  %s", M(s.unitMatCost), cutText),
    }
    if s.made then r.tip[#r.tip + 1] = "Sold about " .. Duration(math.max(0, (s.mailed or s.t) - s.made)) .. " after crafting" end
    if s.untracked and not tip then r.tip[#r.tip + 1] = Grey(string.format("%d not in tracked stock: costed at the last known material cost.", s.untracked)) end
    if Expandable(r, "sale:" .. i .. ":" .. s.t) then
      AddDetailText(string.format("%s %s     Sold for %s     %s     Net %s",
        how, date("%m/%d %H:%M", s.t), M(s.gross), cutText, M(s.net)))
      if not tip then ReagentDetails(s.reagents, s.qty) end
      if traded then CustomerMatsButton(s) end
      AddDetailText("Profit: " .. ProfitColor(s.profit) .. string.format("   (%s ea)", M(s.profit / s.qty)))
    end
  end
  if first > 1 then
    Clickable(AddText(Gold(string.format("Show older sales (%d more)", first - 1))), function()
      salesShown = salesShown + SALES_PAGE
      ns.Refresh()
    end)
  end
end

-- What posting and cancelling auctions cost.
local function FeesView()
  ns.FeeExpire()
  local t = ns.FeeTotals()
  AddText(Gold("AH DEPOSITS") .. Grey("   (what undercutting wars cost: a cancelled auction loses its deposit)"))
  AddText(string.format("Posted %d   Cancelled %d     Deposits paid: %s     Returned on sales: %s",
    t.posts, t.cancels, M(t.paid), M(t.back)))
  AddText("Lost for good: " .. ProfitColor(-t.lost) .. string.format("     Still on auctions that are up: %s     Ended, not settled yet: %s", M(t.up), M(t.ended)))
  if t.unknown > 0 then
    AddText(Grey(string.format("  %d cancelled auctions were posted before tracking: their deposits are not included.", t.unknown)))
  end
  AddText("")
  local list, profit, stats = {}, {}, ns.AuctionStats()
  for _, s in ipairs(ns.db.sales) do profit[s.itemID] = (profit[s.itemID] or 0) + s.profit end
  for id, e in pairs(ns.db.fees.items) do list[#list + 1] = { id = id, e = e, name = ns.ItemName(id, e.name) } end
  if #list == 0 then AddText(Grey("  Nothing posted yet.")) return end
  table.sort(list, function(a, b)
    if a.e.lost ~= b.e.lost then return a.e.lost > b.e.lost end
    return a.name < b.name
  end)
  AddHeader("Item", "Posts", "Cancelled", "Deposits", "Lost", "Net profit")
  for _, l in ipairs(list) do
    local e, p = l.e, profit[l.id]
    local r = AddRow(l.id, l.name, e.posts, e.cancels, M(e.paid), M(e.lost), p and ProfitColor(p - e.lost) or Grey("-"))
    r.tip = { " ", "Deposits returned on sales: " .. M(e.back), "Expired auctions: " .. e.expired,
      "Net profit = profit on logged sales minus lost deposits" }
    local st = stats[l.id]
    if st then
      r.tip[#r.tip + 1] = string.format("Last 90 days: %d sold, %d cancelled, %d expired", st.sold, st.cancelled, st.expired)
      r.tip[#r.tip + 1] = st.perSale
        and string.format("Listed %s per item sold, %.1f cancels per sale", Duration(st.perSale), st.cancelled / st.sold)
        or string.format("Listed %s in total, none sold yet", Duration(st.listed))
    end
  end
end

---------------------------------------------------------------------------
-- Plan: what you want to craft, and the materials to buy for it.
---------------------------------------------------------------------------
local function PlanButtons(r, recipeID)
  r.cols[1]:SetWidth(COLS[1][2] - 50)
  r.minus:SetScript("OnClick", function() ns.PlanAdd(recipeID, IsShiftKeyDown() and -5 or -1) end)
  r.plus:SetScript("OnClick", function() ns.PlanAdd(recipeID, IsShiftKeyDown() and 5 or 1) end)
  r.minus:Show()
  r.plus:Show()
end

local function Qty(n) return (n % 1 == 0) and tostring(n) or string.format("%.2f", n) end

-- One craft of a plan entry: each material, its best price and whether that's buying or crafting.
local function PlanEntryDetails(p)
  AddDetailHeader("Material (1 craft)", "Qty", "Best ea", "Cost", "AH ea", "Crafted ea")
  for _, rg in ipairs(p.reagents) do
    local id, n = rg[1], rg[2]
    local best, how = ns.BestPrice(id)
    local ah = ns.MarketPrice(id)
    local rec = ns.db.recipes[id]
    local cu = rec and ns.CraftUnitCost(rec)
    local bestText = best and (M(best) .. (how == "craft" and Color("33ff33", " C") or "")) or Grey("-")
    AddDetailRow(id, ns.ItemName(id), n, bestText, best and M(best * n) or Grey("-"),
      ah and M(ah) or Grey("-"), cu and M(cu) or Grey("-"))
  end
  AddDetailText(Grey(Color("33ff33", "C") .. " = cheaper to craft yourself than to buy"))
end

-- A craftable material: buying vs crafting it, cheapest on top, crafting broken down.
local function CraftOptionDetails(row)
  local c = row.craft
  local rec = c.rec
  local forQty = math.max(row.short, 0)
  local nCrafts = math.ceil(forQty / rec.makes)
  local opts = {
    { kind = "buy", label = "Buy on AH", price = c.ah },
    { kind = "craft", label = string.format("If crafted (1 craft makes %d)", rec.makes), price = c.craftUnit },
  }
  table.sort(opts, function(a, b)
    if a.price and b.price then return a.price < b.price end
    return a.price ~= nil
  end)
  AddDetailHeader("Option", "", "Price ea", forQty > 0 and ("For " .. forQty) or "", "", "")
  for i, o in ipairs(opts) do
    local label = o.label .. ((i == 1 and o.price) and Color("33ff33", "  best") or "")
    AddDetailRow(nil, label, "", o.price and M(o.price) or Grey("no price"),
      (o.price and forQty > 0) and M(o.price * forQty) or "", "", "")
    if o.kind == "craft" then
      for _, rg in ipairs(rec.reagents) do
        local id, n = rg[1], rg[2]
        local ah = ns.MarketPrice(id)
        local needN = n * nCrafts
        local r = AddDetailRow(id, ns.ItemName(id), n .. "/craft", ah and M(ah) or Grey("-"),
          (ah and needN > 0) and M(ah * needN) or "", needN > 0 and ("need " .. needN) or "", "")
        r.icon:SetPoint("LEFT", 56, 0)
        r.cols[1]:SetPoint("LEFT", 74, 0)
      end
    end
  end
  if c.best == "craft" and nCrafts > 0 then
    AddDetailText(Grey(string.format("Planned: craft %d (its materials are in the shopping list).", nCrafts)))
  end
end

local function PlanView()
  local plan = ns.db.plan
  AddText(Gold("CRAFT PLAN") .. Grey("   (+/- here or under the profession window; shift-click = 5)"))
  local list = {}
  for rid, p in pairs(plan) do
    list[#list + 1] = { rid = rid, p = p, name = ns.ItemName(p.itemID, p.name), left = ns.PlanLeft(p) }
  end
  -- Still to craft first, finished ones at the bottom.
  table.sort(list, function(a, b)
    if (a.left == 0) ~= (b.left == 0) then return a.left > 0 end
    return a.name < b.name
  end)
  if #list == 0 then
    AddText(Grey("  Nothing planned. Open a profession, pick a recipe, and press + under the window."))
    return
  end
  AddHeader("Item", "Crafted", "Makes", "Mats ea", "AH ea", "Profit ea")
  local planCost, missingCost, anyDone = 0, false, false
  for _, e in ipairs(list) do
    local p = e.p
    local done = p.done or 0
    local made = p.crafts * p.makes
    local perCraft = ns.PlanCraftCost(p)
    local unit = perCraft and perCraft / p.makes
    local ah = ns.MarketPrice(p.itemID)
    if perCraft then planCost = planCost + perCraft * e.left elseif e.left > 0 then missingCost = true end
    local finished = e.left == 0
    local progress = finished and Color("33ff33", "done")
      or (done > 0 and (Color("33ff33", done) .. "/" .. p.crafts) or ("0/" .. p.crafts))
    local r = AddRow(p.itemID, finished and Grey(e.name) or e.name, progress, made,
      unit and M(unit) or Grey("-"), ah and M(ah) or Grey("-"),
      (ah and unit) and ProfitColor(ns.AfterCut(ah) - unit) or Grey("-"))
    PlanButtons(r, e.rid)
    if finished then
      anyDone = true
      r.icon:SetDesaturated(true)
      r.strike:SetPoint("RIGHT", r.cols[1], "LEFT", math.min(r.cols[1]:GetStringWidth(), r.cols[1]:GetWidth()), 0)
      r.strike:Show()
    end
    if Expandable(r, "plan:" .. e.rid) then PlanEntryDetails(p) end
  end
  AddText(string.format("Materials for what's left to craft (at best prices): %s%s",
    Gold(M(planCost)), missingCost and Grey("  (some prices missing)") or ""))
  if anyDone then
    Clickable(AddText(Color("33ff33", "  [Remove finished]") .. Grey("  click to clear crafted items from the plan")),
      function() ns.PlanClearDone() end)
  end
  AddText("")

  local rows, total, missing = ns.PlanCompute()
  -- Only what still needs doing is listed; materials you have enough of are folded away.
  local todo, ready = {}, {}
  for _, row in ipairs(rows) do
    local toCraft = row.craft and row.craft.best == "craft"
    row.toCraft = toCraft and row.craft.crafts > 0
    if row.toCraft or row.buy > 0 then todo[#todo + 1] = row else ready[#ready + 1] = row end
  end
  -- To buy first, then to craft (each already sorted by name).
  local ordered = {}
  for _, row in ipairs(todo) do if not row.toCraft then ordered[#ordered + 1] = row end end
  for _, row in ipairs(todo) do if row.toCraft then ordered[#ordered + 1] = row end end

  local function ShopRow(row, isReady)
    local action = ""
    if row.toCraft then action = Color("33ff33", "craft " .. row.craft.crafts)
    elseif not isReady then action = Color("ffd100", Qty(row.buy)) end
    local cost = ""
    if not isReady and not row.toCraft then cost = row.cost and M(row.cost) or Grey("no price") end
    local w = row.where
    local r = AddRow(row.id, isReady and Grey(row.name) or row.name,
      w.mail + w.way > 0 and Color("66ccff", Qty(w.mail + w.way)) or "", w.alts > 0 and Color("66ccff", Qty(w.alts)) or "",
      Grey(Qty(row.have) .. " / " .. Qty(row.need)), action, cost)
    r.tip = { " ", string.format("Need %s, have %s", Qty(row.need), Qty(row.have)),
      string.format("Bags %d   Bank %d   Mail %d   On the way %d", w.bags, w.bank, w.mail, w.way) }
    for _, c in ipairs(w.chars) do
      r.tip[#r.tip + 1] = string.format("%s: %d", c.name, c.qty) .. (c.mail > 0 and string.format(" (%d in mail)", c.mail) or "")
    end
    if row.planned and row.planned > 0 then r.tip[#r.tip + 1] = string.format("Plan makes %d", row.planned) end
    if row.ah then r.tip[#r.tip + 1] = "AH price: " .. M(row.ah) .. " each" end
    if row.craft and Expandable(r, "shop:" .. row.id) then CraftOptionDetails(row) end
  end

  AddText(Gold("SHOPPING LIST"))
  local note = ns.InventoryNote()
  if note then AddText(Color("ff9933", "  " .. note)) end
  if #ordered > 0 then
    AddHeader("Material", "Mail", "Alts", "Have / need", "To buy", "Cost")
    for _, row in ipairs(ordered) do ShopRow(row) end
    AddRow(nil, Gold("Total"), "", "", "", "", Gold(M(total)))
    if missing then AddText(Grey("  Some materials have no AH price, so the total is low.")) end
  else
    AddText(Color("33ff33", "  You have everything you need."))
  end
  if #ready > 0 then
    local r = AddRow(nil, Grey(string.format("Already have enough (%d)", #ready)))
    if Expandable(r, "shop:ready") then
      for _, row in ipairs(ready) do ShopRow(row, true) end
    end
  end
end

function ns.ShowPlan()
  if not frame then return end
  ns.db.ui.view = "plan"
  if frame:IsShown() then frame.BringToFront() ns.Refresh() else frame:Show() end
end

---------------------------------------------------------------------------
-- Batch list on the left: newest first, click one to view it.
---------------------------------------------------------------------------
local SIDE_ROW_H = 38
local sideRows = {}

local function SideRow(i)
  local r = sideRows[i]
  if r then return r end
  r = CreateFrame("Button", nil, sideChild)
  r:SetSize(SIDE - 30, SIDE_ROW_H - 2)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * SIDE_ROW_H)
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints()
  r.sel = r:CreateTexture(nil, "BORDER")
  r.sel:SetAllPoints()
  r.sel:SetColorTexture(1, 0.82, 0, 0.18)
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.08)
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  r.name:SetPoint("TOPLEFT", 6, -5)
  r.name:SetWidth(SIDE - 42)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)
  r.when = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.when:SetPoint("BOTTOMLEFT", 6, 5)
  r.when:SetJustifyH("LEFT")
  r.when:SetWidth(96)
  r.when:SetWordWrap(false)
  r.spent = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.spent:SetPoint("BOTTOMRIGHT", -4, 5)
  r.spent:SetJustifyH("RIGHT")
  r:SetScript("OnClick", function(self) if self.batchID then ShowBatch(self.batchID) end end)
  r:SetScript("OnEnter", function(self)
    local b = self.batchID and ns.db.batches[self.batchID]
    if not b then return end
    local spent, usedCost, crafted, net, profit = BatchTotals(b)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(b.name)
    GameTooltip:AddDoubleLine("Started", date("%m/%d/%Y %H:%M", b.started), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Ended", b.ended and date("%m/%d/%Y %H:%M", b.ended) or "running", 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Spent on materials", M(spent), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Crafted", crafted, 1, 1, 1, 1, 1, 1)
    if b.sold.qty > 0 then GameTooltip:AddDoubleLine("Profit on sold items", M(profit), 1, 1, 1, 1, 1, 1) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  sideRows[i] = r
  return r
end

local function RefreshSide()
  local ids = BatchIDs()
  local selected = (ns.db.ui.view or "batch") == "batch" and (ns.db.ui.viewBatch or ns.db.active or ids[#ids])
  local n = 0
  for i = #ids, 1, -1 do
    local b = ns.db.batches[ids[i]]
    n = n + 1
    local r = SideRow(n)
    r.batchID = b.id
    local running = ns.db.active == b.id
    r.name:SetText(running and Color("33ff33", b.name) or b.name)
    r.when:SetText(date("%m/%d %H:%M", b.started) .. (running and Color("33ff33", "  now") or ""))
    local spentC = BatchTotals(b)
    r.spent:SetText(Grey(spentC >= 10000 and (math.floor(spentC / 10000) .. "g") or M(spentC)))
    r.bg:SetColorTexture(1, 1, 1, n % 2 == 0 and 0.03 or 0.06)
    r.sel:SetShown(selected == b.id)
    r:Show()
  end
  for i = n + 1, #sideRows do sideRows[i]:Hide() end
  sideChild:SetHeight(math.max(1, n * SIDE_ROW_H))
  sideChild.empty:SetShown(n == 0)
end

-- Show a button as the open tab: lit up, with a gold line along the bottom.
function ns.MarkTab(b, open)
  if not b.line then
    b.line = b:CreateTexture(nil, "OVERLAY")
    b.line:SetColorTexture(1, 0.82, 0, 1)
    b.line:SetPoint("BOTTOMLEFT", 4, 1)
    b.line:SetPoint("BOTTOMRIGHT", -4, 1)
    b.line:SetHeight(2)
  end
  b.line:SetShown(open)
  if open then b:LockHighlight() else b:UnlockHighlight() end
end

local tabs = {}   -- [view] = its button at the top of the window

function ns.Refresh()
  if not (frame and frame:IsShown()) then return end
  RefreshSide()
  used = 0
  local view = ns.db.ui.view or "batch"
  for v, b in pairs(tabs) do ns.MarkTab(b, v == view) end
  -- (after an update the game may not load a new file until it is restarted)
  if ns.ShowGraphs then ns.ShowGraphs(view == "graphs") end
  if view == "graphs" and ns.ShowGraphs then return end   -- drawn on its own frame (Graphs.lua)
  if view == "graphs" then AddText("Restart the game to load the graphs.")
  elseif view == "batches" then BatchesView()
  elseif view == "sales" then SalesView()
  elseif view == "fees" then FeesView()
  elseif view == "stock" then StockView()
  elseif view == "plan" then PlanView()
  else
    local ids = BatchIDs()
    local id = ns.db.ui.viewBatch or ns.db.active or ids[#ids]
    BatchView(id and ns.db.batches[id])
  end
  do
    -- The item tooltip only over the icon, not the name or the rest of the line.
    for i = 1, used do
      local r = rows[i]
      if r.itemID then
        r.iconTip = true
        r.hover:ClearAllPoints()
        r.hover:SetAllPoints(r.icon)
        r.hover:Show()
      end
    end
  end
  for i = used + 1, #rows do rows[i]:Hide() end
  child:SetHeight(math.max(1, used * ROW_H))
end

-- For inventory changes: only the plan shows those counts.
function ns.RefreshPlan()
  if frame and frame:IsShown() and ns.db.ui.view == "plan" then ns.Refresh() end
end

-- Item names arrive from the server after the first request: refresh once they do.
local refreshQueued
local function QueueRefresh()
  if refreshQueued then return end
  refreshQueued = true
  C_Timer.After(0.3, function() refreshQueued = false ns.Refresh() end)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function Button(parent, label, width, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(label)
  b:SetScript("OnClick", onClick)
  return b
end

local function StepBatch(dir)
  local ids = BatchIDs()
  if #ids == 0 then return end
  local cur = ns.db.ui.viewBatch or ns.db.active or ids[#ids]
  for i, id in ipairs(ids) do
    if id == cur then ShowBatch(ids[math.max(1, math.min(#ids, i + dir))]) return end
  end
  ShowBatch(ids[#ids])
end

local function SetView(v) ns.db.ui.view = v ns.Refresh() end

function ns.CreateUI()
  frame = CreateFrame("Frame", "CraftBatchFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(WIDTH + SIDE, 500)
  frame:SetPoint("CENTER")
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetClampedToScreen(true)
  -- Front/back like a normal window: clicking it brings it to the front (above
  -- Auctionator windows too, which sit in higher layers); clicking any other window or
  -- the world drops it back to the normal layer, where Blizzard's windows (AH,
  -- professions) come back over it when clicked.
  frame:SetFrameStrata("MEDIUM")
  frame:SetToplevel(true)
  local function BringToFront()
    if frame:GetFrameStrata() ~= "DIALOG" then frame:SetFrameStrata("DIALOG") end
    frame:Raise()
  end
  local function SendBack()
    if frame:GetFrameStrata() ~= "MEDIUM" then frame:SetFrameStrata("MEDIUM") end
  end
  frame:HookScript("OnMouseDown", BringToFront)
  local clicks = CreateFrame("Frame")
  if pcall(clicks.RegisterEvent, clicks, "GLOBAL_MOUSE_DOWN") then
    clicks:SetScript("OnEvent", function()
      if not frame:IsShown() then return end
      if frame:IsMouseOver() then BringToFront() else SendBack() end
    end)
  end
  frame.BringToFront = BringToFront
  frame:Hide()
  tinsert(UISpecialFrames, "CraftBatchFrame")

  local title = frame.TitleText or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  if not frame.TitleText then title:SetPoint("TOP", 0, -5) end
  title:SetText("CraftBatch")

  -- Tracking is always on; this just starts a new section (the old one is kept).
  startBtn = Button(frame, "New Batch", 100, function() ns.StartBatch() end)
  startBtn:SetPoint("TOPLEFT", 12, -30)

  local batchesBtn = Button(frame, "Batches", 74, function() SetView("batches") end)
  batchesBtn:SetPoint("LEFT", startBtn, "RIGHT", 12, 0)
  local prev = Button(frame, "<", 26, function() StepBatch(-1) end)
  prev:SetPoint("LEFT", batchesBtn, "RIGHT", 8, 0)
  local batchBtn = Button(frame, "Batch", 66, function() SetView("batch") end)
  batchBtn:SetPoint("LEFT", prev, "RIGHT", 2, 0)
  local nextB = Button(frame, ">", 26, function() StepBatch(1) end)
  nextB:SetPoint("LEFT", batchBtn, "RIGHT", 2, 0)
  local stockBtn = Button(frame, "Stock", 66, function() SetView("stock") end)
  stockBtn:SetPoint("LEFT", nextB, "RIGHT", 8, 0)
  local salesBtn = Button(frame, "Sales", 66, function() SetView("sales") end)
  salesBtn:SetPoint("LEFT", stockBtn, "RIGHT", 2, 0)
  local planBtn = Button(frame, "Plan", 66, function() SetView("plan") end)
  planBtn:SetPoint("LEFT", salesBtn, "RIGHT", 8, 0)
  local feesBtn = Button(frame, "AH Costs", 78, function() SetView("fees") end)
  feesBtn:SetPoint("LEFT", planBtn, "RIGHT", 2, 0)
  local graphsBtn = Button(frame, "Graphs", 66, function() SetView("graphs") end)
  graphsBtn:SetPoint("LEFT", feesBtn, "RIGHT", 2, 0)

  tabs = { batches = batchesBtn, batch = batchBtn, stock = stockBtn, sales = salesBtn, plan = planBtn,
    fees = feesBtn, graphs = graphsBtn }

  local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 16 + SIDE, -60)
  scroll:SetPoint("BOTTOMRIGHT", -32, 12)
  child = CreateFrame("Frame", nil, scroll)
  child:SetSize(WIDTH - 50, 1)
  scroll:SetScrollChild(child)
  if ns.CreateGraphs then ns.CreateGraphs(frame, scroll) end

  -- Batch list (left side)
  local sideLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  sideLabel:SetPoint("TOPLEFT", 14, -62)
  sideLabel:SetText("Batches")
  local sideScroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
  sideScroll:SetPoint("TOPLEFT", 12, -80)
  sideScroll:SetPoint("BOTTOMLEFT", 12, 12)
  sideScroll:SetWidth(SIDE - 28)
  sideChild = CreateFrame("Frame", nil, sideScroll)
  sideChild:SetSize(SIDE - 30, 1)
  sideScroll:SetScrollChild(sideChild)
  sideChild.empty = sideChild:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  sideChild.empty:SetPoint("TOPLEFT", 4, -4)
  sideChild.empty:SetWidth(SIDE - 40)
  sideChild.empty:SetJustifyH("LEFT")
  sideChild.empty:SetText("No batches yet.")
  local divider = frame:CreateTexture(nil, "ARTWORK")
  divider:SetColorTexture(1, 1, 1, 0.12)
  divider:SetWidth(1)
  divider:SetPoint("TOPLEFT", SIDE + 8, -60)
  divider:SetPoint("BOTTOMLEFT", SIDE + 8, 10)

  frame:SetScript("OnShow", function(self) self.BringToFront() ns.Refresh() end)
  frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  -- New AH prices. Auctionator saves them after a full scan, after any search (its Shopping
  -- tab or the default AH search) and when its Selling tab looks an item up; prices are read
  -- from it on every redraw, so redraw then. Its callback covers scans and searches (it
  -- fires once the prices are saved); the Selling tab saves on these item lookups.
  for _, e in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED" }) do
    pcall(frame.RegisterEvent, frame, e)
  end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if api and api.RegisterForDBUpdate then
    pcall(api.RegisterForDBUpdate, ns.CALLER, function() if frame:IsShown() then QueueRefresh() end end)
  end
  frame:SetScript("OnEvent", function(_, event, _, success)
    if not frame:IsShown() then return end
    if event == "GET_ITEM_INFO_RECEIVED" then
      if success ~= false then QueueRefresh() end
    else
      QueueRefresh()
    end
  end)
end

function ns.Toggle()
  if frame:IsShown() then frame:Hide() else frame:Show() end
end

SLASH_CRAFTBATCH1 = "/craftbatch"
SLASH_CRAFTBATCH2 = "/cb"
SlashCmdList.CRAFTBATCH = function(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "start" then ns.StartBatch(rest)
  elseif cmd == "end" or cmd == "stop" then ns.EndBatch()
  elseif cmd == "market" or cmd == "zero" then
    ns.db.settings.costUntracked = cmd
    ns.Print("reagents with no tracked purchase are now costed at " .. (cmd == "market" and "the current AH price." or "zero."))
  elseif cmd == "plan" then
    local sub = rest:lower()
    if sub == "clear" then ns.PlanClear() ns.Print("plan cleared.")
    elseif sub == "cleardone" then ns.PlanClearDone() ns.Print("finished crafts removed from the plan.")
    else ns.ShowPlan() end
  elseif cmd == "forget" then
    local name, n = ns.ForgetChar(rest)
    if name then ns.Print(name .. " is no longer counted (until you play it again).")
    elseif n > 1 then ns.Print("several characters match: use the full name.")
    else ns.Print("no other character by that name. Use /cb forget <name>.") end
  elseif cmd == "fees" or cmd == "graphs" then
    ns.db.ui.view = cmd
    if frame:IsShown() then frame.BringToFront() ns.Refresh() else frame:Show() end
  elseif cmd == "reset" then
    if rest:lower() == "confirm" then
      ns.ResetData()
      ns.Print("all recorded data cleared. Recipes, plan and settings were kept.")
    else
      ns.Print("this deletes all batches, stock, sales and AH costs for good. Type /cb reset confirm to do it.")
    end
  elseif cmd == "clearstock" then
    wipe(ns.db.stock) ns.Print("tracked stock cleared.") ns.Refresh()
  elseif cmd == "clearsales" then
    wipe(ns.db.sales) ns.Print("sales log cleared.") ns.Refresh()
  elseif cmd == "neutral" or cmd == "faction" then
    ns.db.settings.ahCut = cmd == "neutral" and 0.15 or 0.05
    ns.Print(string.format("profit estimates now use the %s AH cut (%d%%).", cmd, ns.db.settings.ahCut * 100))
    ns.Refresh()
  elseif cmd == "help" then
    ns.Print("tracking is always on. /cb  toggle window | /cb start [name] (new batch) | /cb end | /cb plan | /cb plan clear | /cb plan cleardone | /cb market | /cb zero | /cb faction | /cb neutral | /cb fees (AH deposits) | /cb graphs | /cb forget <name> (stop counting a character) | /cb clearstock | /cb clearsales | /cb reset")
  else
    ns.Toggle()
  end
end
