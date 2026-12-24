-- CraftBatch: detects AH buyouts, vendor purchases, crafts, auction sales and trades.

local ADDON, ns = ...

local function Now() return GetTime() end

---------------------------------------------------------------------------
-- AH purchases on the MODERN auction house (WoW Forever uses C_AuctionHouse).
--
-- Commodities (stackable mats: herbs, ore, cloth...):
--   StartCommoditiesPurchase -> COMMODITY_PRICE_UPDATED (price) ->
--   ConfirmCommoditiesPurchase -> COMMODITY_PURCHASE_SUCCEEDED / _FAILED
--   The cost is the total the AH quoted for that purchase. (Comparing your gold before and
--   after would also catch deposits or other purchases made at the same moment.)
-- Items (non-stackable, or listed individually): C_AuctionHouse.PlaceBid(auctionID, bid).
--   Confirmed by AUCTION_HOUSE_PURCHASE_COMPLETED, or by the "You won an auction for ..."
--   message. Only materials of recipes you know are logged, not gear you buy or flip.
-- These hooks catch purchases made from the Blizzard AH window, Auctionator and other addons.
---------------------------------------------------------------------------
local commodity          -- the last price quote asked for: { itemID, qty, total }
local confirmed = {}     -- confirmed purchases waiting for the server, oldest first
local recentCommodity    -- the last commodity bought, so its chat message isn't counted twice
local pendingItemBids = {}

local function OnStartCommodities(itemID, qty)
  commodity = { itemID = itemID, qty = qty, t = Now() }
end

local function OnCommodityPrice(unitPrice, totalPrice)
  if commodity then commodity.total = totalPrice end
end

local function DropStaleConfirmed()
  while confirmed[1] and Now() - confirmed[1].t > 30 do table.remove(confirmed, 1) end
end

local function OnConfirmCommodities(itemID, qty)
  local q = commodity
  if not (q and q.itemID == itemID) then q = {} end
  commodity = nil
  qty = qty or q.qty or 1
  DropStaleConfirmed()
  confirmed[#confirmed + 1] = {
    itemID = itemID, qty = qty, money = GetMoney(), t = Now(),
    total = (q.qty == nil or q.qty == qty) and q.total or nil,   -- the quote was for this quantity
  }
end

local function OnCommoditySucceeded()
  DropStaleConfirmed()
  local c = table.remove(confirmed, 1)
  if not c then return end
  recentCommodity = { itemID = c.itemID, t = Now() }
  ns.OnTheWay(c.itemID, c.qty)
  if c.total and c.total > 0 then
    ns.RecordPurchase(c.itemID, c.qty, c.total)
    return
  end
  -- No quote seen: give the money update a moment to arrive, then take what was spent.
  C_Timer.After(0.5, function()
    local delta = c.money - GetMoney()
    if delta > 0 then ns.RecordPurchase(c.itemID, c.qty, delta) end
  end)
end

local function OnCommodityFailed()
  DropStaleConfirmed()
  if confirmed[1] then table.remove(confirmed, 1) else commodity = nil end
end

local function OnPlaceBidModern(auctionID, bid)
  if not (bid and bid > 0) then return end
  local p = { auctionID = auctionID, bid = bid, t = Now() }
  -- Learn the item and quantity now, while the auction is still listed.
  if C_AuctionHouse.GetAuctionInfoByID then
    local ok, info = pcall(C_AuctionHouse.GetAuctionInfoByID, auctionID)
    if ok and type(info) == "table" then
      -- A plain bid (below buyout) isn't won now: its price would be wrong. Skip it.
      if info.buyoutAmount and bid < info.buyoutAmount then return end
      p.itemID = info.itemKey and info.itemKey.itemID
      p.qty = info.quantity
    end
  end
  pendingItemBids[#pendingItemBids + 1] = p
end

local BID_WAIT = 60   -- s to wait for the answer to a buyout

local function RecordItemBuy(itemID, qty, price)
  ns.OnTheWay(itemID, qty)   -- it comes by mail, whatever it is
  if ns.IsReagent(itemID) then ns.RecordPurchase(itemID, qty, price) end
end

local function OnPurchaseCompleted(auctionID)
  for i, p in ipairs(pendingItemBids) do
    if p.auctionID == auctionID then
      if not p.itemID then return end   -- item unknown: the chat message will name it
      table.remove(pendingItemBids, i)
      RecordItemBuy(p.itemID, p.qty or 1, p.bid)
      return
    end
  end
end

-- "You won an auction for [Item]" (Forever may add "x20 for 1g 2s"): item ID and count.
local WON_PREFIX = (type(ERR_AUCTION_WON_S) == "string" and ERR_AUCTION_WON_S or "You won an auction for %s"):match("^(.-)%%s")
local function ParseAuctionWon(msg)
  if not (WON_PREFIX and WON_PREFIX ~= "" and type(msg) == "string") then return nil end
  local at = msg:find(WON_PREFIX, 1, true)
  if not at then return nil end
  local rest = msg:sub(at + #WON_PREFIX)
  local itemID = ns.ItemIDFromLink(rest)
  if not itemID then
    local name = rest:match("^%[(.-)%]") or rest:match("^(.-)%s*[xX]%s*%d+") or rest:gsub("[%.%s]+$", "")
    itemID = ns.ItemIDFromLink(select(2, ns.GetItemInfo(name)))
  end
  local after = rest:match("|h|r(.*)$") or rest:match("%](.*)$") or rest
  local count = tonumber(after:match("^%s*[xX×]%s*(%d+)"))
  return itemID, count
end

local function OnSystemMessage(msg)
  local itemID, count = ParseAuctionWon(msg)
  if not itemID then return end
  -- Commodity already recorded from its own events
  if recentCommodity and recentCommodity.itemID == itemID and Now() - recentCommodity.t < 10 then return end
  -- Commodity purchase confirmed but its success event not here yet: those events record it.
  for _, c in ipairs(confirmed) do
    if c.itemID == itemID then return end
  end
  for i = #pendingItemBids, 1, -1 do
    if Now() - pendingItemBids[i].t > BID_WAIT then table.remove(pendingItemBids, i) end
  end
  -- The bid for this item; if the item wasn't known at bid time, the oldest unknown one.
  local pick
  for i, p in ipairs(pendingItemBids) do
    if p.itemID == itemID then pick = i break end
  end
  if not pick then
    for i, p in ipairs(pendingItemBids) do
      if not p.itemID then pick = i break end
    end
  end
  if not pick then return end  -- a plain bid won later: price unknown here
  local p = table.remove(pendingItemBids, pick)
  RecordItemBuy(itemID, count or p.qty or 1, p.bid)
end

---------------------------------------------------------------------------
-- Vendor purchases of materials (Rune Thread...). The quantity given to BuyMerchantItem is
-- sometimes units and sometimes stacks, so we count what really arrives in the bags.
---------------------------------------------------------------------------
local vendorBuys = {}   -- [itemID] = { unit, have, t }

local function BagCount(itemID)
  local get = (C_Item and C_Item.GetItemCount) or GetItemCount
  return get and get(itemID) or 0
end

local function OnBuyMerchant(index)
  local price, stack, extended
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local info = C_MerchantFrame.GetItemInfo(index)
    if info then price, stack, extended = info.price, info.stackCount, info.hasExtendedCost end
  elseif GetMerchantItemInfo then
    local _
    _, _, price, stack, _, _, _, extended = GetMerchantItemInfo(index)
  end
  if extended or not (price and price > 0) then return end
  local itemID = (GetMerchantItemID and GetMerchantItemID(index)) or ns.ItemIDFromLink(GetMerchantItemLink(index))
  if not (itemID and ns.db and ns.IsReagent(itemID)) then return end
  local v = vendorBuys[itemID]
  if not v then
    v = { have = BagCount(itemID) }
    vendorBuys[itemID] = v
  end
  v.unit, v.t = price / math.max(1, stack or 1), Now()
end

-- Bags settled: log what arrived since the last look.
local function OnBagsChanged()
  for itemID, v in pairs(vendorBuys) do
    local have = BagCount(itemID)
    local got = have - v.have
    v.have = have
    if got > 0 and Now() - v.t <= 5 then ns.RecordPurchase(itemID, got, math.floor(v.unit * got + 0.5)) end
    if Now() - v.t > 5 then vendorBuys[itemID] = nil end
  end
end

---------------------------------------------------------------------------
-- AH buyouts on the classic AH (PlaceAuctionBid), kept in case Forever switches.
-- The hook remembers the buyout; the purchase is confirmed when money drops.
---------------------------------------------------------------------------
local pendingBuys = {}
local lastMoney

local function OnPlaceBid(listType, index, bid)
  if not GetAuctionItemInfo then return end
  local info = { GetAuctionItemInfo(listType, index) }
  local count, buyout, itemID = info[3], info[10], info[17]
  if not itemID and GetAuctionItemLink then
    itemID = ns.ItemIDFromLink(GetAuctionItemLink(listType, index))
  end
  -- Only buyouts are settled immediately; plain bids are won (or not) later.
  if not (itemID and buyout and buyout > 0 and bid and bid >= buyout) then return end
  pendingBuys[#pendingBuys + 1] = { itemID = itemID, qty = count or 1, price = bid, t = Now() }
end

local function OnMoneyChanged()
  local money = GetMoney()
  local delta = (lastMoney or money) - money
  lastMoney = money
  if delta <= 0 or #pendingBuys == 0 then return end

  -- Drop stale entries (bid failed: outbid, auction gone, not enough money...)
  for i = #pendingBuys, 1, -1 do
    if Now() - pendingBuys[i].t > 15 then table.remove(pendingBuys, i) end
  end
  -- Exact match first (the usual case: one buyout, one money event)
  for i, p in ipairs(pendingBuys) do
    if p.price == delta then
      table.remove(pendingBuys, i)
      ns.RecordPurchase(p.itemID, p.qty, p.price)
      return
    end
  end
  -- Several buyouts merged into one money event: settle oldest first
  local left = delta
  while #pendingBuys > 0 and pendingBuys[1].price <= left do
    local p = table.remove(pendingBuys, 1)
    left = left - p.price
    ns.RecordPurchase(p.itemID, p.qty, p.price)
  end
end

---------------------------------------------------------------------------
-- Crafting (Forever uses the modern profession window: C_TradeSkillUI).
-- On a successful recipe cast we cost the reagents, then wait for the
-- "You create: ..." message to learn how many items were made.
---------------------------------------------------------------------------
local pendingCrafts = {}   -- { itemID, cost, est, min, t, done }
local recentCreated = {}   -- created messages that arrived before the cast event

local function ToPattern(fmt)
  if type(fmt) ~= "string" then return nil end
  fmt = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  fmt = fmt:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. fmt .. "$"
end
local CREATED_MULTI = ToPattern(LOOT_ITEM_CREATED_SELF_MULTIPLE or "You create: %sx%d.")
local CREATED_ONE = ToPattern(LOOT_ITEM_CREATED_SELF or "You create: %s.")

local function ParseCreated(msg)
  local link, n = msg:match(CREATED_MULTI)
  if not link then link = msg:match(CREATED_ONE) n = 1 end
  local itemID = ns.ItemIDFromLink(link)
  if itemID then return itemID, tonumber(n) or 1 end
end

local function FinishCraft(p, qty)
  if p.done then return end
  p.done = true
  qty = math.max(qty, p.min)   -- the message can report part of it (output split over two stacks)
  for i, q in ipairs(pendingCrafts) do
    if q == p then table.remove(pendingCrafts, i) break end
  end
  ns.RecordCraftOutput(p.itemID, qty, p.cost, p.est, p.detail)
end

local function ReadSchematic(recipeID)
  local T = C_TradeSkillUI
  if not (T and T.GetRecipeSchematic) then return nil end
  if T.GetRecipeInfo then
    local ok, info = pcall(T.GetRecipeInfo, recipeID)
    if not (ok and info) then return nil end
  end
  local ok, s = pcall(T.GetRecipeSchematic, recipeID, false)
  if not (ok and s and s.outputItemID) then return nil end   -- enchants etc. make no item
  local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1
  local reagents = {}
  for _, slot in ipairs(s.reagentSlotSchematics or {}) do
    local r = slot.reagents and slot.reagents[1]
    if r and r.itemID and (slot.reagentType == basic or slot.required) then
      reagents[#reagents + 1] = { r.itemID, slot.quantityRequired or 1 }
    end
  end
  return s.outputItemID, reagents, s.quantityMin or 1, s.quantityMax or s.quantityMin or 1
end

local function OnSpellSucceeded(spellID)
  if not (spellID and ns.db) then return end
  local itemID, reagents, minMade = ReadSchematic(spellID)
  if not itemID then return end
  local cost, est, detail = ns.RecordCraftCost(reagents)
  if ns.PlanCrafted then pcall(ns.PlanCrafted, spellID) end
  local p = { itemID = itemID, cost = cost or 0, est = est or 0, min = minMade, detail = detail, t = Now() }

  -- "You create" already arrived?
  for i, c in ipairs(recentCreated) do
    if c.itemID == itemID and Now() - c.t < 2 then
      table.remove(recentCreated, i)
      ns.RecordCraftOutput(itemID, math.max(c.qty, p.min), p.cost, p.est, p.detail)
      return
    end
  end
  pendingCrafts[#pendingCrafts + 1] = p
  -- Fallback if the message never shows (chat filtered by another addon)
  C_Timer.After(3, function() FinishCraft(p, p.min) end)
end

local function OnLootMessage(msg)
  local itemID, qty = ParseCreated(msg)
  if not itemID then return end
  for _, p in ipairs(pendingCrafts) do
    if p.itemID == itemID and not p.done then
      FinishCraft(p, qty)
      return
    end
  end
  recentCreated[#recentCreated + 1] = { itemID = itemID, qty = qty, t = Now() }
  if #recentCreated > 10 then table.remove(recentCreated, 1) end
end

---------------------------------------------------------------------------
-- Sales: logged when you take the money from an "Auction successful" mail.
---------------------------------------------------------------------------
-- The same mail can be "taken" several times (an addon's "Open All" can go over the inbox again when
-- a take didn't go through), so each mail is logged once. Mails have no ID: a mail is
-- recognised by item, price, quantity, buyer and the time it was sent. Several identical
-- mails can be real (one buyer, two items), so we log at most as many as the inbox has
-- shown at the same time.
local MAIL_SAME = 300               -- s of slack in the sent time (it is worked out from daysLeft)
local MAIL_FORGET = 35 * 86400      -- mails are gone from the inbox after 30 days

local function ReadSale(index)
  local invoiceType, itemName, buyer, bid, _, _, consignment, _, _, _, count = GetInboxInvoiceInfo(index)
  if invoiceType ~= "seller" or not itemName then return nil end
  local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(index)
  if not money or money <= 0 then return nil end
  local qty = tonumber(count)
  if not qty or qty < 1 then qty = tonumber(subject and subject:match("%((%d+)%)%s*$")) or 1 end
  return {
    name = itemName, buyer = buyer or "", bid = bid or money, cut = consignment or 0,
    qty = qty, money = money, sent = time() + (daysLeft or 0) * 86400,
    -- When the AH sent it, about when it sold (mails last 30 days).
    mailed = daysLeft and daysLeft > 0 and math.floor(time() + (daysLeft - 30) * 86400) or nil,
  }
end

local function SameMail(a, b)
  return a.name == b.name and a.bid == b.bid and a.qty == b.qty
    -- (the buyer's name can arrive later than the mail)
    and (a.buyer == b.buyer or a.buyer == "" or b.buyer == "")
    and math.abs(a.sent - b.sent) <= MAIL_SAME
end

-- True the first time this mail is taken.
local function FirstTake(sale)
  local visible = 0
  for i = 1, (GetInboxNumItems and GetInboxNumItems()) or 0 do
    local other = ReadSale(i)
    if other and SameMail(sale, other) then visible = visible + 1 end
  end
  local list, seen = ns.db.mailSeen, nil
  for i = #list, 1, -1 do
    if SameMail(sale, list[i]) then seen = list[i] break end
    if time() - list[i].t > MAIL_FORGET then table.remove(list, i) end
  end
  if not seen then
    seen = { name = sale.name, bid = sale.bid, qty = sale.qty, buyer = sale.buyer, sent = sale.sent,
      t = time(), max = 1, logged = 0 }
    list[#list + 1] = seen
  end
  if seen.buyer == "" then seen.buyer = sale.buyer end
  seen.max = math.max(seen.max, visible)
  if seen.logged >= seen.max then return false end
  seen.logged = seen.logged + 1
  return true
end

local function OnTakeInboxMoney(index)
  if not (ns.db and GetInboxInvoiceInfo and GetInboxHeaderInfo) then return end
  local sale = ReadSale(index)
  if not (sale and FirstTake(sale)) then return end
  -- What came on top of the price minus the AH cut is the deposit, given back.
  if ns.FeeSold then ns.FeeSold(sale.name, math.max(0, sale.money - (sale.bid - sale.cut)), sale) end
  local itemID = ns.StockIDByName(sale.name)
  if not itemID then return end  -- not something we crafted
  ns.RecordSale(itemID, sale.name, sale.qty, sale.bid, sale.cut, nil, nil, sale.mailed)
end

---------------------------------------------------------------------------
-- Trades. A crafted item you trade away leaves stock, whatever you get back.
-- Only a plain sale is logged in Sales: one kind of item from you, money and nothing else
-- from them. Anything else (materials as part of the payment, several items...) just takes
-- the items out of stock. The trade is read when someone accepts (the window is already
-- empty once it completes) and applied on the "Trade complete" message.
---------------------------------------------------------------------------
local TRADE_SLOTS = 6    -- slot 7 is "will not be traded" (enchants, lockboxes): it stays yours
local trade

local function OnTradeAccept(player, target)
  trade = nil   -- anything changed after an accept clears the accepts: read it again
  if player ~= 1 and target ~= 1 then return end
  local items = {}
  for i = 1, TRADE_SLOTS do
    local itemID = ns.ItemIDFromLink(GetTradePlayerItemLink(i))
    if itemID then
      local _, _, count = GetTradePlayerItemInfo(i)
      items[itemID] = (items[itemID] or 0) + (tonumber(count) or 1)
    end
  end
  if not next(items) then return end
  local money = tonumber(GetTargetTradeMoney()) or 0
  local sale = money > 0 and (tonumber(GetPlayerTradeMoney()) or 0) == 0
    and not GetTradePlayerItemLink(TRADE_SLOTS + 1) and not GetTradeTargetItemLink(TRADE_SLOTS + 1)
    and next(items, (next(items))) == nil
  for i = 1, TRADE_SLOTS do
    if GetTradeTargetItemLink(i) then sale = false end   -- part of the payment is an item
  end
  local buyer = UnitName("NPC")   -- the trade partner
  if issecretvalue and issecretvalue(buyer) then buyer = nil end
  trade = { items = items, money = money, buyer = buyer, sale = sale }
end

local function OnTradeComplete()
  local t = trade
  trade = nil
  if not t then return end
  if t.sale then
    local itemID, qty = next(t.items)
    if ns.RecordSale(itemID, ns.ItemName(itemID, ns.db.stock[itemID] and ns.db.stock[itemID].name), qty, t.money, 0, "trade", t.buyer) then
      return
    end
  end
  for itemID, qty in pairs(t.items) do
    local n = ns.db.stock[itemID] and ns.RemoveStock(itemID, qty) or 0
    if n > 0 then
      ns.Print(string.format("traded %s x%d: taken out of stock (no sale logged).%s",
        ns.ItemName(itemID, ns.db.stock[itemID].name), n,
        ns.StockQty(itemID) > 0 and " The + button in Stock puts it back." or ""))
    end
  end
end

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------
if PlaceAuctionBid then hooksecurefunc("PlaceAuctionBid", function(...) pcall(OnPlaceBid, ...) end) end
if BuyMerchantItem then hooksecurefunc("BuyMerchantItem", function(...) pcall(OnBuyMerchant, ...) end) end
if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", function(...) pcall(OnTakeInboxMoney, ...) end) end
-- "Open All" addons and shift-click on a mail loot through AutoLootMailItem instead
if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", function(...) pcall(OnTakeInboxMoney, ...) end) end
local AH = C_AuctionHouse
if AH then
  if AH.StartCommoditiesPurchase then
    hooksecurefunc(AH, "StartCommoditiesPurchase", function(...) pcall(OnStartCommodities, ...) end)
  end
  if AH.ConfirmCommoditiesPurchase then
    hooksecurefunc(AH, "ConfirmCommoditiesPurchase", function(...) pcall(OnConfirmCommodities, ...) end)
  end
  if AH.PlaceBid then
    hooksecurefunc(AH, "PlaceBid", function(...) pcall(OnPlaceBidModern, ...) end)
  end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_MONEY")
f:RegisterEvent("CHAT_MSG_LOOT")
f:RegisterEvent("CHAT_MSG_SYSTEM")
f:RegisterEvent("BAG_UPDATE_DELAYED")
-- Modern AH and trade events (registered safely in case the client lacks one)
for _, e in ipairs({ "COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
  "AUCTION_HOUSE_PURCHASE_COMPLETED",
  "TRADE_SHOW", "TRADE_ACCEPT_UPDATE", "UI_INFO_MESSAGE" }) do
  pcall(f.RegisterEvent, f, e)
end
if not pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player") then
  f:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
end
f:SetScript("OnEvent", function(_, event, a1, a2, a3)
  if event == "ADDON_LOADED" and a1 == ADDON then
    ns.InitDB()
    ns.HookTooltips()
    ns.CreateUI()
  elseif event == "PLAYER_LOGIN" then
    lastMoney = GetMoney()
  elseif event == "PLAYER_MONEY" then
    OnMoneyChanged()
  elseif event == "CHAT_MSG_LOOT" then
    -- (in dungeons/combat some chat text is "secret": reading it errors)
    if not (issecretvalue and issecretvalue(a1)) then pcall(OnLootMessage, a1) end
  elseif event == "CHAT_MSG_SYSTEM" then
    if not (issecretvalue and issecretvalue(a1)) then pcall(OnSystemMessage, a1) end
  elseif event == "COMMODITY_PRICE_UPDATED" then
    OnCommodityPrice(a1, a2)
  elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
    OnCommoditySucceeded()
  elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
    OnPurchaseCompleted(a1)
  elseif event == "BAG_UPDATE_DELAYED" then
    if next(vendorBuys) then OnBagsChanged() end
  elseif event == "TRADE_SHOW" then
    trade = nil
  elseif event == "TRADE_ACCEPT_UPDATE" then
    pcall(OnTradeAccept, a1, a2)
  elseif event == "UI_INFO_MESSAGE" then
    -- a1 is the message type; nothing to read unless a sale is waiting
    if trade and LE_GAME_ERR_TRADE_COMPLETE and a1 == LE_GAME_ERR_TRADE_COMPLETE then pcall(OnTradeComplete) end
  elseif event == "COMMODITY_PURCHASE_FAILED" then
    OnCommodityFailed()
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    if a1 == "player" then OnSpellSucceeded(a3) end
  end
end)
