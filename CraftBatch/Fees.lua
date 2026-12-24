-- CraftBatch: auction house deposits, so you can see what posting and cancelling costs.
--
-- Every auction you post (any item, not only crafts) is remembered with its deposit:
--   * cancelled          -> the deposit is lost (plus the cancel fee if it had a bid)
--   * sold, mail taken   -> the deposit came back (what the mail paid above price - AH cut)
--   * ended and never collected for EXPIRE_AFTER -> counted as expired, deposit lost
-- Auctions posted before tracking started are unknown: their cancels are counted, but no
-- deposit is guessed for them.
--
-- How each auction ended is kept for KEEP in db.auctions, to learn how fast things sell and
-- at what price: { id = itemID, qty, price = per item, t = posted, ends, done, how }, where
-- how is "sold", "cancelled" or "expired". dep = deposit lost on it (kept since
-- db.depSince). A stack that sells in parts gives one per part.

local ADDON, ns = ...

local HOUR = 3600
local DURATIONS = { 2 * HOUR, 8 * HOUR, 24 * HOUR }   -- WoW Forever's auction lengths
local EXPIRE_AFTER = 3 * 24 * HOUR                    -- time to pick up the sale mail
local KEEP = 90 * 24 * HOUR                           -- how long finished auctions are kept
local MAIL_DELAY = 2 * HOUR                           -- a sale mail can come this long after the auction's end
local WAIT = 15                                       -- s to wait for the server's answer

local function Now() return GetTime() end

local function Entry(itemID)
  local items = ns.db.fees.items
  local e = items[itemID]
  if not e then
    e = { posts = 0, paid = 0, back = 0, cancels = 0, lost = 0, expired = 0, unknown = 0 }
    items[itemID] = e
  end
  e.name = ns.ItemName(itemID, e.name)
  return e
end

---------------------------------------------------------------------------
-- Ledger
---------------------------------------------------------------------------
-- Keep how an open auction (or `qty` of it) ended.
-- Returns the record.
local function LogAuction(rec, how, done, qty, price)
  local a = { id = rec.itemID, qty = qty or rec.qty, price = price or rec.price,
    t = rec.t, ends = rec.ends, done = done, how = how }
  table.insert(ns.db.auctions, a)
  return a
end

-- qty: items in this auction, price: what you asked per item.
function ns.FeePosted(itemID, deposit, duration, auctionID, qty, price)
  local e = Entry(itemID)
  e.posts, e.paid = e.posts + 1, e.paid + deposit
  local rec = { id = auctionID, itemID = itemID, dep = deposit, t = time(), ends = time() + (DURATIONS[duration] or DURATIONS[3]),
    qty = qty, price = price }
  table.insert(ns.db.fees.open, rec)
  ns.Refresh()
  return rec
end

-- The open auction that was cancelled: by its ID, else the oldest one of that item.
local function FindOpen(auctionID, itemID)
  local open = ns.db.fees.open
  for i, r in ipairs(open) do
    if auctionID and r.id == auctionID then return i end
  end
  for i, r in ipairs(open) do
    -- (one with a different known ID is another auction)
    if itemID and r.itemID == itemID and not (auctionID and r.id) then return i end
  end
end

function ns.FeeCancelled(auctionID, itemID, cancelCost)
  local i = FindOpen(auctionID, itemID)
  local rec = i and table.remove(ns.db.fees.open, i)
  itemID = rec and rec.itemID or itemID
  if not itemID then return end
  local e = Entry(itemID)
  e.cancels = e.cancels + 1
  e.lost = e.lost + (rec and rec.dep or 0) + (cancelCost or 0)
  if rec then LogAuction(rec, "cancelled", time()).dep = rec.dep + (cancelCost or 0)
  else e.unknown = e.unknown + 1 end
  ns.Refresh()
end

-- How badly an open auction fits a sale: posted after it sold, then another price.
local function Mismatch(r, unit, mailed)
  local n = 0
  if mailed and r.t > mailed + 300 then n = 4 end   -- (sent times are a little off)
  if not r.price then n = n + 1                     -- posted before prices were kept
  elseif math.abs(r.price - unit) >= 1 then n = n + 2 end
  return n
end

local function IsNamed(itemID, name)
  local e = ns.db.fees.items[itemID]
  return e and (e.name == name or ns.GetItemInfo(itemID) == name)
end

-- The sale was collected so late that its auction already counted as expired: correct that.
-- Returns true if there was one.
local function SoldAfterAll(itemName, refund, sale, unit)
  if not sale.mailed then return false end
  local list = ns.db.auctions
  for i, a in ipairs(list) do
    if a.how == "expired" and sale.mailed >= a.t - 300 and sale.mailed <= a.ends + MAIL_DELAY
      and (not a.price or math.abs(a.price - unit) < 1) and IsNamed(a.id, itemName) then
      local e, dep = ns.db.fees.items[a.id], a.dep or 0
      local back, lost = math.min(refund, dep), nil
      e.back, e.lost = e.back + back, e.lost - back
      if a.qty and a.qty > sale.qty then   -- only part of the stack sold
        a.qty, a.dep = a.qty - sale.qty, dep - back
      else
        e.expired, lost = e.expired - 1, dep - back
        table.remove(list, i)
      end
      table.insert(list, { id = a.id, qty = sale.qty, price = unit, t = a.t, ends = a.ends,
        done = math.max(a.t, sale.mailed), how = "sold", dep = lost })
      return true
    end
  end
  return false
end

-- A sale mail was collected: `refund` is the deposit it gave back, `sale` the mail
-- { qty, bid = total price, mailed = when it was sent }.
function ns.FeeSold(itemName, refund, sale)
  local open, best = ns.db.fees.open, nil
  local unit = sale.bid / sale.qty
  for i, r in ipairs(open) do
    if IsNamed(r.itemID, itemName) then
      -- The auction posted at that price, then with the deposit closest to the refund,
      -- oldest first.
      local m, d = Mismatch(r, unit, sale.mailed), math.abs(r.dep - refund)
      if not best or m < best.m or (m == best.m and d < best.d) then
        best = { i = i, m = m, d = d, rec = r, e = ns.db.fees.items[r.itemID] }
      end
    end
  end
  if (not best or best.m >= 2) and SoldAfterAll(itemName, refund, sale, unit) then
    ns.Refresh()
    return
  end
  if not best then return end   -- posted before tracking started
  local rec, e = best.rec, best.e
  local a = LogAuction(rec, "sold", math.max(rec.t, sale.mailed or time()), sale.qty, unit)
  local back = math.min(refund, rec.dep)
  e.back = e.back + back
  rec.dep = rec.dep - back
  -- Part of a stack can sell on its own: the rest of the deposit stays with the auction.
  local over = back == 0 or rec.dep < 1
  if rec.qty then
    rec.qty = rec.qty - sale.qty
    over = rec.qty <= 0
  end
  if over then
    e.lost, a.dep = e.lost + rec.dep, rec.dep
    table.remove(open, best.i)
  end
  ns.Refresh()
end

-- Auctions long over with no sale collected: they expired.
function ns.FeeExpire()
  local open, now = ns.db.fees.open, time()
  for i = #open, 1, -1 do
    local r = open[i]
    if now - r.ends > EXPIRE_AFTER then
      local e = Entry(r.itemID)
      e.expired, e.lost = e.expired + 1, e.lost + r.dep
      LogAuction(r, "expired", r.ends).dep = r.dep
      table.remove(open, i)
    end
  end
end

-- Forget auctions that ended more than KEEP ago.
function ns.PruneAuctions()
  local old, list, n = time() - KEEP, ns.db.auctions, 0
  for i = 1, #list do
    local a = list[i]
    list[i] = nil
    if a.done >= old then n = n + 1 list[n] = a end
  end
end

-- How auctions ended, per item: { [itemID] = { sold, cancelled, expired = counts, listed =
-- total time listed (s, times the quantity), qty = items sold, perSale = listed / qty } }.
-- Counting all the time listed, whatever came of it, means cancelling and reposting
-- doesn't make an item look faster than it is.
function ns.AuctionStats()
  local out, now = {}, time()
  local function Add(id, from, to, qty)
    local s = out[id]
    if not s then s = { sold = 0, cancelled = 0, expired = 0, listed = 0, qty = 0 } out[id] = s end
    s.listed = s.listed + math.max(0, to - from) * (qty or 1)
    return s
  end
  for _, a in ipairs(ns.db.auctions) do
    local s = Add(a.id, a.t, a.done, a.qty)
    s[a.how] = s[a.how] + 1
    if a.how == "sold" then s.qty = s.qty + (a.qty or 1) end
  end
  for _, r in ipairs(ns.db.fees.open) do Add(r.itemID, r.t, math.min(now, r.ends), r.qty) end
  for _, s in pairs(out) do
    if s.qty > 0 then s.perSale = s.listed / s.qty end
  end
  return out
end

-- Totals: posts, cancels, deposits paid, returned, lost, still up, ended but not settled,
-- and cancels of auctions whose deposit isn't known.
function ns.FeeTotals()
  local t = { posts = 0, cancels = 0, paid = 0, back = 0, lost = 0, up = 0, ended = 0, unknown = 0 }
  for _, e in pairs(ns.db.fees.items) do
    for _, k in ipairs({ "posts", "cancels", "paid", "back", "lost", "unknown" }) do t[k] = t[k] + e[k] end
  end
  for _, r in ipairs(ns.db.fees.open) do
    if time() < r.ends then t.up = t.up + r.dep else t.ended = t.ended + r.dep end
  end
  return t
end

---------------------------------------------------------------------------
-- Posting: hook -> AUCTION_HOUSE_AUCTION_CREATED (one per auction; several items posted
-- at once also report progress with AUCTION_MULTISELL_UPDATE).
---------------------------------------------------------------------------
local AH = C_AuctionHouse
local posting, cancelling

-- price: what you ask per item
local function OnPost(location, duration, qty, isCommodity, price)
  if not (ns.db and location) then return end
  local itemID = C_Item.GetItemID(location)
  if not itemID then return end
  qty = qty or 1
  local ok, dep
  if isCommodity then ok, dep = pcall(AH.CalculateCommodityDeposit, itemID, duration, qty)
  else ok, dep = pcall(AH.CalculateItemDeposit, location, duration, qty) end
  if not (ok and type(dep) == "number") then dep = nil end
  posting = {
    itemID = itemID, duration = duration, t = Now(), money = GetMoney(), deposit = dep,
    auctions = isCommodity and 1 or qty,   -- a commodity stack is one auction
    each = isCommodity and qty or 1, price = price and price > 0 and price or nil,
    created = 0, recs = {},
  }
end

local function AddPosted(p, auctionID)
  local rec = ns.FeePosted(p.itemID, (p.deposit or 0) / p.auctions, p.duration, auctionID, p.each, p.price)
  p.recs[#p.recs + 1] = rec
  if not p.deposit and p.auctions == 1 then
    -- The game didn't quote a deposit: take what left your bags.
    C_Timer.After(0.5, function()
      local paid = p.money - GetMoney()
      if paid > 0 then
        rec.dep = paid
        local e = Entry(p.itemID)
        e.paid = e.paid + paid
        ns.Refresh()
      end
    end)
  end
end

local function OnCreated(auctionID)
  local p = posting
  if not (p and Now() - p.t < WAIT) then return end
  if type(auctionID) ~= "number" or auctionID == 0 then auctionID = nil end
  p.t = Now()
  p.created = p.created + 1
  if p.created > p.auctions then return end
  if p.recs[p.created] then p.recs[p.created].id = auctionID   -- progress event came first
  else AddPosted(p, auctionID) end
end

local function OnMultisell(created)
  local p = posting
  if not (p and type(created) == "number" and Now() - p.t < WAIT) then return end
  p.t = Now()
  while #p.recs < math.min(created, p.auctions) do AddPosted(p) end
end

---------------------------------------------------------------------------
-- Cancelling: hook -> AUCTION_CANCELED. On Forever that event says 0 for your own cancel,
-- so the auction is the one from the hook.
---------------------------------------------------------------------------
local function OnCancel(auctionID)
  if not (ns.db and auctionID) then return end
  cancelling = { id = auctionID, t = Now() }
  local ok, cost = pcall(AH.GetCancelCost, auctionID)
  if ok and type(cost) == "number" then cancelling.cost = cost end
  if AH.GetNumOwnedAuctions and AH.GetOwnedAuctionInfo then
    for i = 1, AH.GetNumOwnedAuctions() do
      local info = AH.GetOwnedAuctionInfo(i)
      if info and info.auctionID == auctionID then
        cancelling.qty = info.quantity
        cancelling.itemID = info.itemKey and info.itemKey.itemID
        break
      end
    end
  end
end

local function OnCancelled(auctionID)
  local c = cancelling
  if not c or Now() - c.t > WAIT then return end
  if auctionID and auctionID ~= 0 and auctionID ~= c.id then return end   -- another auction
  cancelling = nil
  ns.FeeCancelled(c.id, c.itemID, c.cost)
  ns.OnTheWay(c.itemID, c.qty)   -- it comes back by mail
end

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------
if AH then
  local function Hook(name, fn)
    if AH[name] then hooksecurefunc(AH, name, function(...) pcall(fn, ...) end) end
  end
  local function Item(location, duration, qty, bid, buyout)
    OnPost(location, duration, qty, false, buyout and buyout > 0 and buyout or bid)
  end
  local function Commodity(location, duration, qty, price) OnPost(location, duration, qty, true, price) end
  Hook("PostItem", Item)
  Hook("PostCommodity", Commodity)
  -- (the same post again, after the game asked to confirm it)
  Hook("ConfirmPostItem", Item)
  Hook("ConfirmPostCommodity", Commodity)
  Hook("CancelAuction", OnCancel)
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
for _, e in ipairs({ "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_MULTISELL_UPDATE", "AUCTION_MULTISELL_FAILURE",
  "AUCTION_HOUSE_POST_ERROR", "AUCTION_CANCELED" }) do
  pcall(f.RegisterEvent, f, e)
end
f:SetScript("OnEvent", function(_, event, a1)
  if event == "PLAYER_LOGIN" then ns.FeeExpire() ns.PruneAuctions()
  elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then OnCreated(a1)
  elseif event == "AUCTION_MULTISELL_UPDATE" then OnMultisell(a1)
  elseif event == "AUCTION_CANCELED" then OnCancelled(a1)
  else posting = nil end   -- the post failed
end)
