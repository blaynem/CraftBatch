-- CraftBatch: data model and accounting.
--
-- Tracking is always on. Purchases and crafts go into the current batch (one is started
-- automatically when needed; "New Batch" just starts a new section).
--   * AH buyouts and vendor purchases are added to the batch's material pool (qty, total
--     spent, avg price)
--   * each craft consumes reagents from the material pools, oldest batch first, at what
--     you paid; reagents with no tracked purchase are costed at the
--     current AH price (marked "est."); with no price at all the cost is marked unknown
--     instead of silently counting as free
--   * crafted items go into a FIFO stock of lots, each carrying its material cost
-- Sales are logged whenever you collect an "Auction successful" mail for an item in stock,
-- or trade one to another player for money. AH deposits are tracked in Fees.lua.

local ADDON, ns = ...
ns.CALLER = "CraftBatch"

local function Print(...)
  print("|cff33ff99CraftBatch|r:", ...)
end
ns.Print = Print

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
function ns.InitDB()
  CraftBatchDB = CraftBatchDB or {}
  local db = CraftBatchDB
  db.version = 1
  db.batches = db.batches or {}   -- [id] = batch
  db.stock = db.stock or {}       -- [itemID] = { name = , lots = { {qty, unitCost, batch, made} } }
  db.sales = db.sales or {}       -- array of sale records, oldest first
  db.nextId = db.nextId or 1
  db.ui = db.ui or {}
  db.plan = db.plan or {}         -- [recipeID] = { crafts, itemID, name, makes, reagents = { {itemID, qty} } }
  db.recipes = db.recipes or {}   -- [outputItemID] = { recipeID, name, makes, reagents } (learned recipes)
  db.chars = db.chars or {}       -- what each character has (see Inventory.lua)
  db.mailSeen = db.mailSeen or {} -- sale mails already logged (see Tracking.lua)
  db.fees = db.fees or {}         -- AH deposits (see Fees.lua)
  db.fees.items = db.fees.items or {}
  db.fees.open = db.fees.open or {}
  db.auctions = db.auctions or {} -- finished auctions, oldest first (see Fees.lua)
  db.depSince = db.depSince or time()   -- since when finished auctions keep their lost deposit
  db.settings = db.settings or {}
  if db.settings.costUntracked == nil then db.settings.costUntracked = "market" end
  -- AH cut on WoW Forever: 5% at the faction AHs, 15% at the neutral (goblin) AH.
  if db.settings.ahCut == nil then db.settings.ahCut = 0.05 end
  ns.db = db
end

-- What you keep from selling at `price` after the AH cut. Used by every profit estimate.
-- (The deposit isn't subtracted: it's refunded when the item sells.)
function ns.AfterCut(price)
  local cut = (ns.db and ns.db.settings.ahCut) or 0.05
  return price * (1 - cut)
end

function ns.ActiveBatch()
  local db = ns.db
  return db and db.active and db.batches[db.active] or nil
end

function ns.StartBatch(name)
  local db = ns.db
  if ns.ActiveBatch() then ns.EndBatch() end
  local id = db.nextId
  db.nextId = id + 1
  db.batches[id] = {
    id = id,
    name = (name and name ~= "") and name or ("Batch " .. id),
    started = time(),
    mats = {},    -- [itemID] = { name, bought, spent, onHand, onHandCost, used, usedCost }
    crafts = {},  -- [itemID] = { name, qty, matCost, estCost }
    sold = { qty = 0, gross = 0, cut = 0, matCost = 0 },
  }
  db.active = id
  db.ui.viewBatch = id
  Print("started " .. db.batches[id].name .. ".")
  ns.Refresh()
end

function ns.EndBatch()
  local b = ns.ActiveBatch()
  if not b then return end
  b.ended = time()
  ns.db.active = nil
  Print("ended " .. b.name .. ".")
  ns.Refresh()
end

-- Wipe everything recorded (purchases, crafts, stock, sales, AH fees, auctions). Known recipes, the
-- plan, the settings and what your characters have stay. mailSeen stays too, so old sale
-- mails aren't logged again.
function ns.ResetData()
  local db = ns.db
  wipe(db.batches) wipe(db.stock) wipe(db.sales)
  db.fees = { items = {}, open = {} }
  wipe(db.auctions)
  db.depSince = time()
  db.active, db.nextId = nil, 1
  db.ui.viewBatch = nil
  ns.Refresh()
end

-- The batch to record into: the running one, or a new one if none is running.
function ns.CurrentBatch()
  if not ns.ActiveBatch() then ns.StartBatch() end
  return ns.ActiveBatch()
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
function ns.Money(c)
  if not c then return "?" end
  local neg = c < 0
  c = math.floor(math.abs(c) + 0.5)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out
  if g > 0 then out = string.format("%dg %02ds %02dc", g, s, cp)
  elseif s > 0 then out = string.format("%ds %02dc", s, cp)
  else out = string.format("%dc", cp) end
  return (neg and "-" or "") .. out
end

-- WoW Forever only has C_Item.GetItemInfo (the old global GetItemInfo is gone).
local GetItemInfoCompat = (C_Item and C_Item.GetItemInfo) or GetItemInfo
function ns.GetItemInfo(item)
  if not (GetItemInfoCompat and item) then return nil end
  return GetItemInfoCompat(item)
end

function ns.ItemName(itemID, fallback)
  local name = ns.GetItemInfo(itemID)
    or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID))
  if name then return name end
  -- Not cached yet: ask the server; the UI refreshes on GET_ITEM_INFO_RECEIVED.
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
  if fallback and fallback ~= "Loading..." and not fallback:find("^item:") then return fallback end
  return "Loading..."
end

function ns.ItemIcon(itemID)
  local icon = (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID))
    or (GetItemIcon and GetItemIcon(itemID))
  return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

function ns.ItemIDFromLink(link)
  return link and tonumber(link:match("item:(%d+)"))
end

-- Current AH price (per unit, copper). From Auctionator.
function ns.MarketPrice(itemID)
  if not itemID then return nil end
  if Auctionator and Auctionator.API and Auctionator.API.v1 then
    local ok, p = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, ns.CALLER, itemID)
    if ok and p and p > 0 then return p end
  end
  return nil
end

-- Cost per unit for a reagent with no tracked purchase: the current AH price.
-- nil if it isn't known.
function ns.UntrackedPrice(itemID)
  if ns.db.settings.costUntracked ~= "market" then return 0 end
  return ns.MarketPrice(itemID)   -- nil: no price known anywhere
end

-- Is this item a material in any recipe you know or planned?
-- (With no recipe seen yet we can't tell: yes.)
function ns.IsReagent(itemID)
  if not next(ns.db.recipes) then return true end
  for _, list in ipairs({ ns.db.recipes, ns.db.plan }) do
    for _, rec in pairs(list) do
      for _, r in ipairs(rec.reagents or {}) do
        if r[1] == itemID then return true end
      end
    end
  end
  return false
end

-- Purchased materials still unused, over all batches: qty, average paid.
function ns.MatOnHand(itemID)
  local q, cost = 0, 0
  for _, b in pairs(ns.db.batches) do
    local m = b.mats[itemID]
    if m and m.onHand > 0 then q, cost = q + m.onHand, cost + m.onHandCost end
  end
  return q, q > 0 and cost / q or nil
end

---------------------------------------------------------------------------
-- Purchases
---------------------------------------------------------------------------
function ns.RecordPurchase(itemID, qty, price)
  if not (ns.db and itemID and qty and qty > 0 and price) then return end
  local b = ns.CurrentBatch()
  local m = b.mats[itemID]
  if not m then
    m = { bought = 0, spent = 0, onHand = 0, onHandCost = 0, used = 0, usedCost = 0 }
    b.mats[itemID] = m
  end
  m.name = ns.ItemName(itemID, m.name)
  m.bought = m.bought + qty
  m.spent = m.spent + price
  m.onHand = m.onHand + qty
  m.onHandCost = m.onHandCost + price
  m.buys = m.buys or {}
  m.buys[#m.buys + 1] = { t = time(), qty = qty, price = price }
  Print(string.format("bought %s x%d for %s (avg %s ea)", m.name, qty, ns.Money(price), ns.Money(m.spent / m.bought)))
  ns.Refresh()
end

---------------------------------------------------------------------------
-- Crafting
---------------------------------------------------------------------------
-- Consume `qty` of a reagent. Returns cost, the estimated part of it, and how many units
-- had no known price at all (they add 0 to the cost, so the caller must flag them).
local function ConsumeReagent(itemID, qty)
  local cost, est, unknown = 0, 0, 0
  -- Materials you bought, oldest batch first, at the average you paid in that batch.
  for id = 1, ns.db.nextId - 1 do
    if qty <= 0 then break end
    local mb = ns.db.batches[id]
    local m = mb and mb.mats[itemID]
    if m and m.onHand > 0 then
      local take = math.min(qty, m.onHand)
      local unit = m.onHandCost / m.onHand
      cost = cost + unit * take
      m.onHand = m.onHand - take
      m.onHandCost = m.onHandCost - unit * take
      if m.onHand <= 0 then m.onHand, m.onHandCost = 0, 0 end
      m.used = m.used + take
      m.usedCost = m.usedCost + unit * take
      qty = qty - take
    end
  end
  -- Something you crafted earlier (e.g. Cured Rugged Hide made into armor): take it out
  -- of the tracked stock at what it really cost, oldest first.
  local s = ns.db.stock[itemID]
  while qty > 0 and s and #s.lots > 0 do
    local lot = s.lots[1]
    local take = math.min(qty, lot.qty)
    cost = cost + lot.unitCost * take
    est = est + (lot.unitEst or 0) * take
    if lot.unk then unknown = unknown + take end
    -- Mark them as used in crafts on the batch that made them (intermediate, not for sale)
    local lb = ns.db.batches[lot.batch]
    local made = lb and lb.crafts[itemID]
    if made then
      made.usedQty = (made.usedQty or 0) + take
      made.usedCost = (made.usedCost or 0) + lot.unitCost * take
    end
    lot.qty = lot.qty - take
    qty = qty - take
    if lot.qty <= 0 then table.remove(s.lots, 1) end
  end
  if qty > 0 then
    -- No tracked purchase left (bought while not tracked, farmed, mailed from an alt...).
    local unit = ns.UntrackedPrice(itemID)
    if unit then
      cost = cost + unit * qty
      est = est + unit * qty
    else
      unknown = unknown + qty
    end
  end
  return cost, est, unknown
end

-- reagents: array of { itemID, qty }. Returns total cost, the estimated part, and the
-- per-reagent detail { { itemID, qty, cost, est, unknownQty } }.
function ns.RecordCraftCost(reagents)
  if not ns.db then return nil end
  local total, est, detail = 0, 0, {}
  for _, r in ipairs(reagents) do
    local c, e, u = ConsumeReagent(r[1], r[2])
    total, est = total + c, est + e
    detail[#detail + 1] = { r[1], r[2], c, e, u }
  end
  return total, est, detail
end

-- Per-unit material breakdown of an item crafted in a batch:
-- { [reagentID] = { qty, cost, est, unk = all per item } } or nil. Batch average: only for
-- lots made before lots carried their own breakdown.
function ns.UnitReagents(batchID, itemID)
  local b = ns.db.batches[batchID]
  local c = b and b.crafts[itemID]
  if not (c and c.reagents and c.qty > 0) then return nil end
  local out = {}
  for rid, r in pairs(c.reagents) do
    out[rid] = { qty = r.qty / c.qty, cost = r.cost / c.qty, est = r.est / c.qty, unk = (r.unk or 0) / c.qty }
  end
  return out
end

-- Add `n` units' worth of a per-unit breakdown into `acc`.
function ns.AddReagents(acc, unit, n)
  for rid, r in pairs(unit or {}) do
    local a = acc[rid]
    if not a then a = { qty = 0, cost = 0, est = 0, unk = 0 } acc[rid] = a end
    a.qty, a.cost, a.est = a.qty + r.qty * n, a.cost + r.cost * n, a.est + r.est * n
    a.unk = (a.unk or 0) + (r.unk or 0) * n
  end
  return acc
end

-- What one unit of a stock lot was made from.
function ns.LotReagents(lot, itemID)
  return lot.reagents or ns.UnitReagents(lot.batch, itemID)
end

-- Add crafted output to the batch and the stock.
function ns.RecordCraftOutput(itemID, qty, cost, est, detail)
  if not (ns.db and itemID and qty and qty > 0) then return end
  local b = ns.CurrentBatch()
  local c = b.crafts[itemID]
  if not c then
    c = { qty = 0, matCost = 0, estCost = 0 }
    b.crafts[itemID] = c
  end
  c.name = ns.ItemName(itemID, c.name)
  c.qty = c.qty + qty
  c.matCost = c.matCost + cost
  c.estCost = c.estCost + (est or 0)
  c.reagents = c.reagents or {}
  local unitReagents, unknown = {}, false
  for _, d in ipairs(detail or {}) do
    local unk = d[5] or 0
    if unk > 0 then unknown = true end
    ns.AddReagents(unitReagents, { [d[1]] = { qty = d[2], cost = d[3], est = d[4], unk = unk } }, 1 / qty)
    local r = c.reagents[d[1]]
    if not r then r = { qty = 0, cost = 0, est = 0 } c.reagents[d[1]] = r end
    r.qty, r.cost, r.est = r.qty + d[2], r.cost + d[3], r.est + d[4]
    r.unk = (r.unk or 0) + unk
  end
  if unknown then
    c.unknown = true
    Print(c.name .. ": a material has no known price, so its cost is too low. Marked with ? in the window.")
  end

  local s = ns.db.stock[itemID]
  if not s then
    s = { lots = {} }
    ns.db.stock[itemID] = s
  end
  s.name = c.name
  local unit, unitEst = cost / qty, (est or 0) / qty
  local last = s.lots[#s.lots]
  if last and last.batch == b.id and last.reagents and math.abs(last.unitCost - unit) < 0.5
    and (last.unk or false) == unknown and last.made and time() - last.made < 3600 then
    -- Same price and session: one lot, averaged so no copper is gained or lost.
    local total = last.qty + qty
    local merged = ns.AddReagents({}, last.reagents, last.qty / total)
    last.reagents = ns.AddReagents(merged, unitReagents, qty / total)
    last.unitCost = (last.unitCost * last.qty + cost) / total
    last.unitEst = ((last.unitEst or 0) * last.qty + (est or 0)) / total
    last.made = math.floor((last.made * last.qty + time() * qty) / total)
    last.qty = total
  else
    s.lots[#s.lots + 1] = { qty = qty, unitCost = unit, unitEst = unitEst, unk = unknown or nil,
      batch = b.id, made = time(), reagents = next(unitReagents) and unitReagents or nil }
  end
  ns.Refresh()
end

function ns.StockQty(itemID)
  local s = ns.db.stock[itemID]
  if not s then return 0, nil end
  local q, cost = 0, 0
  for _, lot in ipairs(s.lots) do q, cost = q + lot.qty, cost + lot.qty * lot.unitCost end
  return q, q > 0 and cost / q or nil
end

-- Take units out of stock without logging a sale (traded away, or the - button), oldest
-- first like a sale. They are kept in s.removed so + can put them back
-- (while the item is still listed: at 0 it leaves the Stock view). Returns how many.
local MAX_REMOVED = 20
function ns.RemoveStock(itemID, qty)
  local s = ns.db.stock[itemID]
  if not s then return 0 end
  s.removed = s.removed or {}
  local left = qty or 1
  while left > 0 and s.lots[1] do
    local lot = s.lots[1]
    local take = math.min(left, lot.qty)
    local copy = {}
    for k, v in pairs(lot) do copy[k] = v end
    copy.qty = take
    s.removed[#s.removed + 1] = copy
    lot.qty = lot.qty - take
    left = left - take
    if lot.qty <= 0 then table.remove(s.lots, 1) end
  end
  while #s.removed > MAX_REMOVED do table.remove(s.removed, 1) end
  ns.Refresh()
  return (qty or 1) - left
end

-- The + button: put back the units removed last, at what they cost. With none to put back,
-- one more at the newest lot's cost.
function ns.AddStock(itemID, qty)
  local s = ns.db.stock[itemID]
  if not s then return end
  for _ = 1, qty or 1 do
    local r = s.removed and s.removed[#s.removed]
    if r then
      r.qty = r.qty - 1
      if r.qty <= 0 then table.remove(s.removed) end
      local first = s.lots[1]
      if first and first.batch == r.batch and first.unitCost == r.unitCost and first.made == r.made then
        first.qty = first.qty + 1
      else
        local lot = {}
        for k, v in pairs(r) do lot[k] = v end
        lot.qty = 1
        table.insert(s.lots, 1, lot)   -- it was taken from the front
      end
    elseif s.lots[#s.lots] then
      s.lots[#s.lots].qty = s.lots[#s.lots].qty + 1
    end
  end
  ns.Refresh()
end

---------------------------------------------------------------------------
-- Sales
---------------------------------------------------------------------------
function ns.StockIDByName(name)
  if not name then return nil end
  for itemID, s in pairs(ns.db.stock) do
    if s.name == name or ns.GetItemInfo(itemID) == name then return itemID end
  end
  local link = select(2, ns.GetItemInfo(name))
  local id = ns.ItemIDFromLink(link)
  if id and ns.db.stock[id] then return id end
  -- Not in stock (/cb clearstock) but crafted in a batch: still a sale to log.
  for _, b in pairs(ns.db.batches) do
    for itemID, c in pairs(b.crafts) do
      if itemID == id or c.name == name then return itemID end
    end
  end
  return nil
end

-- gross: sale price, cut: AH commission. Only logged for items you crafted.
-- via: "trade" for a player trade (nil = auction house), buyer: who you traded with,
-- mailed: when the AH sent the money (`t` is when you collected it).
function ns.RecordSale(itemID, name, qty, gross, cut, via, buyer, mailed)
  local s = ns.db.stock[itemID]
  local lots = s and s.lots or {}
  qty = qty or 1
  -- Units beyond the tracked stock (crafted outside a batch): cost them at the most
  -- recent batch's average for this item, and credit them to that batch so the batch and
  -- sales totals agree. With no cost known at all, don't log a fake 100%-profit sale.
  local fallbackUnit, fallbackBatch, craftName
  for id = ns.db.nextId - 1, 1, -1 do
    local c = ns.db.batches[id] and ns.db.batches[id].crafts[itemID]
    if c and c.qty > 0 then fallbackUnit, fallbackBatch, craftName = c.matCost / c.qty, id, c.name break end
  end
  if #lots == 0 and not fallbackUnit then return false end
  local left, matCost, unknown = qty, 0, false
  local perBatch = {}   -- [batchID] = { qty, matCost }
  local lastUnit, lastBatch
  local reagents = {}
  local made, madeQty = 0, 0   -- when they were crafted (lots from before that was kept don't know)
  local function Take(batchID, n, unit)
    matCost = matCost + n * unit
    local p = perBatch[batchID]
    if not p then p = { qty = 0, cost = 0 } perBatch[batchID] = p end
    p.qty, p.cost = p.qty + n, p.cost + n * unit
  end
  while left > 0 and #lots > 0 do
    local lot = lots[1]
    local take = math.min(left, lot.qty)
    Take(lot.batch, take, lot.unitCost)
    ns.AddReagents(reagents, ns.LotReagents(lot, itemID), take)
    lastUnit, lastBatch = lot.unitCost, lot.batch
    if lot.unk then unknown = true end
    if lot.made then made, madeQty = made + lot.made * take, madeQty + take end
    lot.qty = lot.qty - take
    left = left - take
    if lot.qty <= 0 then table.remove(lots, 1) end
  end
  local untracked = left
  if left > 0 then Take(lastBatch or fallbackBatch, left, lastUnit or fallbackUnit) end

  local net = gross - (cut or 0)
  local batchIDs, batchCosts = {}, {}
  for id, p in pairs(perBatch) do
    batchIDs[#batchIDs + 1] = id
    batchCosts[id] = p.cost
    local b = ns.db.batches[id]
    if b then
      local share = p.qty / qty
      b.sold.qty = b.sold.qty + p.qty
      b.sold.gross = b.sold.gross + gross * share
      b.sold.cut = b.sold.cut + (cut or 0) * share
      b.sold.matCost = b.sold.matCost + p.cost
    end
  end
  table.sort(batchIDs)

  local rec = {
    t = time(), itemID = itemID, name = name or (s and s.name) or craftName, qty = qty,
    gross = gross, cut = cut or 0, net = net,
    matCost = matCost, unitMatCost = matCost / qty, profit = net - matCost,
    batches = table.concat(batchIDs, ","),
    batchCosts = batchCosts,                          -- [batchID] = its share of matCost
    via = via, buyer = buyer, mailed = mailed,
    made = madeQty == qty and math.floor(made / qty) or nil,   -- when it was crafted (average)
    untracked = untracked > 0 and untracked or nil,   -- units sold beyond the tracked stock
    unknown = unknown or nil,                         -- a material had no known price
    reagents = next(reagents) and reagents or nil, -- totals for the units sold
  }
  table.insert(ns.db.sales, rec)
  Print(string.format("%s %s x%d for %s (net %s) | mats %s | profit %s",
    via == "trade" and "traded" or "sold", rec.name, qty, ns.Money(gross), ns.Money(net), ns.Money(matCost), ns.Money(rec.profit)))
  if untracked > 0 then
    Print(string.format("%d of those weren't in tracked stock: costed at the last known material cost.", untracked))
  end
  if ns.LooksLikeTip(rec) then Print("was that a tip, made with their mats? You can mark it at the top of Sales.") end
  ns.Refresh()
  return true
end

-- A trade paid far below what the mats cost was probably a tip for a craft made with the
-- customer's materials. Only a hint: nothing changes until you say so (sale.notTip = you
-- said it was a normal sale).
local TIP_BELOW = 0.25   -- share of the material cost
function ns.LooksLikeTip(sale)
  return sale.via == "trade" and not sale.customerMats and not sale.notTip
    and sale.matCost > 0 and sale.gross < sale.matCost * TIP_BELOW
end

function ns.SetNotTip(sale)
  sale.notTip = true
  ns.Refresh()
end

-- Mark a traded sale as made with the customer's materials (the money was a tip), or undo
-- that. The craft was costed as if the materials were yours: take that cost out of the sale
-- and its batches. It is kept in sale.customerMats so it can be put back.
function ns.SetCustomerMats(sale, on)
  if sale.via ~= "trade" or (sale.customerMats ~= nil) == on then return end
  local cost = on and sale.matCost or sale.customerMats
  local costs = sale.batchCosts
  if not costs then   -- logged before the split was kept: share it evenly
    local ids = {}
    for id in tostring(sale.batches or ""):gmatch("%d+") do ids[#ids + 1] = tonumber(id) end
    costs = {}
    for _, id in ipairs(ids) do costs[id] = cost / #ids end
  end
  for id, c in pairs(costs) do
    local b = ns.db.batches[id]
    if b then
      local change = on and c or -c
      b.sold.matCost = b.sold.matCost - change
      b.sold.customerMats = (b.sold.customerMats or 0) + change
    end
  end
  sale.customerMats = on and cost or nil
  sale.matCost = on and 0 or cost
  sale.unitMatCost = sale.matCost / sale.qty
  sale.profit = sale.net - sale.matCost
  ns.Refresh()
end

---------------------------------------------------------------------------
-- Tooltip lines (Auctionator already shows the AH price; we add our cost data)
---------------------------------------------------------------------------
local function AddTooltipLines(tooltip, itemID)
  if not (itemID and ns.db) then return end
  local qty, unit = ns.StockQty(itemID)
  local matQty, matUnit = ns.MatOnHand(itemID)
  if qty <= 0 and matQty <= 0 then return end

  tooltip:AddLine(" ")
  tooltip:AddLine("CraftBatch", 0.2, 1, 0.6)
  local ahNow = ns.MarketPrice(itemID)
  tooltip:AddDoubleLine("  Current AH price (ea)", ahNow and ns.Money(ahNow) or "no data", 1, 1, 1, 1, 1, 1)
  if qty > 0 then
    -- Something you crafted: what it cost you vs. what it sells for now.
    tooltip:AddDoubleLine("  You paid (ea)", ns.Money(unit) .. "  [" .. qty .. " on hand]", 1, 1, 1, 1, 1, 1)
    local market = ns.MarketPrice(itemID)
    if market and unit then
      local net = ns.AfterCut(market)
      local profit = net - unit
      tooltip:AddDoubleLine(string.format("  AH now, after %d%% cut", ns.db.settings.ahCut * 100), ns.Money(net), 1, 1, 1, 1, 1, 1)
      if profit >= 0 then
        tooltip:AddDoubleLine("  Profit (ea)", ns.Money(profit), 1, 1, 1, 0.2, 1, 0.2)
      else
        tooltip:AddDoubleLine("  Loss (ea)", ns.Money(profit), 1, 0.2, 0.2, 1, 0.2, 0.2)
        tooltip:AddLine("  Selling now is under what you paid!", 1, 0.2, 0.2)
      end
    end
  end
  if matQty > 0 then
    tooltip:AddDoubleLine("  Avg paid (mats)", ns.Money(matUnit) .. "  [" .. matQty .. " unused]", 1, 1, 1, 1, 1, 1)
  end
end

function ns.HookTooltips()
  if TooltipDataProcessor and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
      if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
      if tooltip.craftBatchDone then return end   -- the post-call can fire twice per build
      tooltip.craftBatchDone = true
      local id = data and data.id
      if not id and tooltip.GetItem then id = ns.ItemIDFromLink(select(2, tooltip:GetItem())) end
      AddTooltipLines(tooltip, id)
    end)
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
      tt:HookScript("OnTooltipCleared", function(self) self.craftBatchDone = nil end)
    end
  else
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
      tt:HookScript("OnTooltipSetItem", function(self)
        AddTooltipLines(self, ns.ItemIDFromLink(select(2, self:GetItem())))
      end)
    end
  end
end
