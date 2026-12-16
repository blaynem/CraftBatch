-- CraftBatch: detects AH buyouts, crafts, auction sales and trade sales.

local ADDON, ns = ...

local function Now() return GetTime() end

---------------------------------------------------------------------------
-- AH purchases on the MODERN auction house (WoW Forever uses C_AuctionHouse).
--
-- Commodities (stackable mats: herbs, ore, cloth...):
--   StartCommoditiesPurchase -> COMMODITY_PRICE_UPDATED (price) ->
--   ConfirmCommoditiesPurchase -> COMMODITY_PURCHASE_SUCCEEDED / _FAILED
--   The cost is the money that actually left your bags.
-- Items (non-stackable, or listed individually): C_AuctionHouse.PlaceBid(auctionID, bid).
--   The item and quantity come from the "You won an auction for ..." message that follows.
-- These hooks catch purchases made from the Blizzard AH window, Auctionator and TSM.
---------------------------------------------------------------------------
local commodity          -- the commodity purchase in progress
local recentCommodity    -- the last commodity bought, so its chat message isn't counted twice
local pendingItemBids = {}

local function OnStartCommodities(itemID, qty)
  commodity = { itemID = itemID, qty = qty, t = Now() }
end

local function OnCommodityPrice(unitPrice, totalPrice)
  if commodity then commodity.total = totalPrice end
end

local function OnConfirmCommodities(itemID, qty)
  if not (commodity and commodity.itemID == itemID) then commodity = { itemID = itemID } end
  commodity.qty = qty or commodity.qty or 1
  commodity.money = GetMoney()
  commodity.confirmed = true
  commodity.t = Now()
end

local function OnCommoditySucceeded()
  local c = commodity
  commodity = nil
  if not (c and c.confirmed) then return end
  recentCommodity = { itemID = c.itemID, t = Now() }
  -- Give the money update a moment to arrive, then charge what was actually spent.
  C_Timer.After(0.5, function()
    local delta = c.money - GetMoney()
    local price = (delta > 0) and delta or c.total
    if price and price > 0 then ns.RecordPurchase(c.itemID, c.qty, price) end
  end)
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
  if commodity and commodity.confirmed and commodity.itemID == itemID then return end
  for i = #pendingItemBids, 1, -1 do
    if Now() - pendingItemBids[i].t > 15 then table.remove(pendingItemBids, i) end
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
  ns.RecordPurchase(itemID, count or p.qty or 1, p.bid)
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
      ns.RecordCraftOutput(itemID, c.qty, p.cost, p.est, p.detail)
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
local lastMailKey, lastMailGen
local mailGen = 0   -- bumped on every MAIL_INBOX_UPDATE

local function OnTakeInboxMoney(index)
  if not (GetInboxInvoiceInfo and GetInboxHeaderInfo) then return end
  local invoiceType, itemName, _, bid, _, _, consignment, _, _, _, count = GetInboxInvoiceInfo(index)
  if invoiceType ~= "seller" or not itemName then return end
  local _, _, sender, subject, money, _, daysLeft = GetInboxHeaderInfo(index)
  if not money or money <= 0 then return end

  local key = table.concat({ tostring(subject), tostring(money), tostring(daysLeft) }, "|")
  -- The same mail taken twice before the inbox updated (double-click, or two hooks)
  -- counts once. TSM "Open All" waits for the update between mails, so identical
  -- sales mails are still each counted.
  if key == lastMailKey and mailGen == lastMailGen then return end
  lastMailKey, lastMailGen = key, mailGen

  local qty = tonumber(count)
  if not qty or qty < 1 then qty = tonumber(subject and subject:match("%((%d+)%)%s*$")) or 1 end
  local itemID = ns.StockIDByName(itemName)
  if not itemID then return end  -- not something we crafted
  ns.RecordSale(itemID, itemName, qty, bid or money, consignment or 0)
end

---------------------------------------------------------------------------
-- Trade sales: a crafted item traded to another player for money.
-- TSM has no public API for its "record this trade?" prompt, so this watches the same
-- game events TSM does, with the same rules: you give one kind of item and no money,
-- they give money and no items. The trade is read when someone accepts (the window is
-- already empty once it completes). On the "Trade complete" message you are asked whether
-- it was a sale, a tip (they brought the mats) or neither; nothing is logged before that.
---------------------------------------------------------------------------
local TRADE_SLOTS = 6    -- slot 7 is "will not be traded" (enchants, lockboxes)
local trade

local function OnTradeAccept(player, target)
  trade = nil   -- anything changed after an accept clears the accepts: read it again
  if player ~= 1 and target ~= 1 then return end
  if GetTradePlayerItemLink(TRADE_SLOTS + 1) or GetTradeTargetItemLink(TRADE_SLOTS + 1) then return end
  if (tonumber(GetPlayerTradeMoney()) or 0) > 0 then return end
  local money = tonumber(GetTargetTradeMoney()) or 0
  if money <= 0 then return end

  local items = {}
  for i = 1, TRADE_SLOTS do
    if GetTradeTargetItemLink(i) then return end   -- part of the payment is an item
    local itemID = ns.ItemIDFromLink(GetTradePlayerItemLink(i))
    if itemID then
      local _, _, count = GetTradePlayerItemInfo(i)
      items[itemID] = (items[itemID] or 0) + (tonumber(count) or 1)
    end
  end
  if not next(items) then return end
  local buyer = UnitName("NPC")   -- the trade partner
  if issecretvalue and issecretvalue(buyer) then buyer = nil end
  trade = { items = items, money = money, buyer = buyer }
end

local askQueue = {}   -- completed trades waiting for an answer, the one on screen first
local AskNext

local function Answer(via)
  local t = askQueue[1]
  if not t or t.answered then return end
  t.answered = true
  if not via then return end
  local s = ns.db.stock[t.itemID]
  if not ns.RecordSale(t.itemID, ns.ItemName(t.itemID, s and s.name), t.qty, t.money, 0, via, t.buyer) then
    ns.Print("trade not logged: no crafting cost is known for that item.")
  end
end

StaticPopupDialogs["CRAFTBATCH_TRADE"] = {
  text = "%s",
  button1 = "Sale",
  button2 = "Don't log",
  button3 = "Tip",
  OnAccept = function() Answer("trade") end,
  OnAlt = function() Answer("tip") end,
  OnCancel = function() Answer(nil) end,
  OnHide = function()
    table.remove(askQueue, 1)
    C_Timer.After(0, function() AskNext() end)   -- after this popup is fully closed
  end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = false,   -- closing other windows with Escape must not drop the trade
  preferredIndex = 3,
}

function AskNext()
  local t = askQueue[1]
  if not t or t.shown then return end
  t.shown = true
  local s = ns.db.stock[t.itemID]
  local text = string.format("CraftBatch: you traded %s x%d to %s for %s.\n\nSale: your mats, their cost is subtracted.\nTip: they brought the mats, it is all profit.",
    ns.ItemName(t.itemID, s and s.name), t.qty, t.buyer or "someone", ns.Money(t.money))
  if not StaticPopup_Show("CRAFTBATCH_TRADE", text) then
    table.remove(askQueue, 1)
    ns.Print("trade not logged: the sale/tip question could not be shown.")
    AskNext()
  end
end

local function OnTradeComplete()
  local t = trade
  trade = nil
  if not t then return end
  local itemID, qty = next(t.items)
  if next(t.items, itemID) then
    -- One payment for different items: no way to tell what each one sold for.
    for id in pairs(t.items) do
      if ns.db.stock[id] then
        ns.Print("trade not logged: several different items were sold for one payment.")
        return
      end
    end
    return
  end
  if not ns.db.stock[itemID] then return end   -- not something you crafted
  askQueue[#askQueue + 1] = { itemID = itemID, qty = qty, money = t.money, buyer = t.buyer }
  AskNext()
end

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------
if PlaceAuctionBid then hooksecurefunc("PlaceAuctionBid", function(...) pcall(OnPlaceBid, ...) end) end
if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", function(...) pcall(OnTakeInboxMoney, ...) end) end
-- TSM "Open All" and shift-click on a mail loot through AutoLootMailItem instead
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
f:RegisterEvent("MAIL_INBOX_UPDATE")
-- Modern AH and trade events (registered safely in case the client lacks one)
for _, e in ipairs({ "COMMODITY_PRICE_UPDATED", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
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
  elseif event == "MAIL_INBOX_UPDATE" then
    mailGen = mailGen + 1
  elseif event == "TRADE_SHOW" then
    trade = nil
  elseif event == "TRADE_ACCEPT_UPDATE" then
    pcall(OnTradeAccept, a1, a2)
  elseif event == "UI_INFO_MESSAGE" then
    -- a1 is the message type; nothing to read unless a sale is waiting
    if trade and LE_GAME_ERR_TRADE_COMPLETE and a1 == LE_GAME_ERR_TRADE_COMPLETE then pcall(OnTradeComplete) end
  elseif event == "COMMODITY_PURCHASE_FAILED" then
    commodity = nil
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    if a1 == "player" then OnSpellSucceeded(a3) end
  end
end)
