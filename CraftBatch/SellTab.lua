-- CraftBatch: cost and profit message on the auction house sell tabs, so the craft cost is visible
-- while setting a price. Works on Auctionator's Selling tab and the default Sell tab.
local ADDON, ns = ...

local function Color(hex, s) return "|cff" .. hex .. s .. "|r" end

-- Short money for a glance: the two biggest units, without zeros ("1g 50s", "5s").
local function Short(c)
  c = math.floor(c + 0.5)
  if c >= 10000 then c = math.floor(c / 100 + 0.5) * 100 end
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if cp > 0 or #out == 0 then out[#out + 1] = cp .. "c" end
  return table.concat(out, " ")
end

-- "Cost 1g 50s   +40s": what one cost you, and the profit (green) or loss (red) on each at the
-- entered unit price, after the AH cut (nil/0 = no price yet).
-- Same average cost as the item tooltip. nil for items that aren't in the crafted stock.
function ns.SellMessage(itemID, price)
  if not (ns.db and itemID) then return nil end
  local qty, unit = ns.StockQty(itemID)
  if qty <= 0 or not unit then return nil end
  local unknown = false
  for _, lot in ipairs(ns.db.stock[itemID].lots) do unknown = unknown or lot.unk end
  -- ? = a material had no known price, so the real cost is higher (as in the window).
  local text = "Cost " .. Short(unit) .. (unknown and Color("ff4444", "?") or "")
  if price and price > 0 then
    local profit = ns.AfterCut(price) - unit
    text = text .. "   " .. (profit >= 0 and Color("33ff33", "+" .. Short(profit))
      or Color("ff4444", "-" .. Short(-profit)))
  end
  return text
end

-- Adds the message to a sell frame. read() returns the selected itemID and the unit price.
-- Polled, because both the item and the typed price change without an event to listen for;
-- it's a child of the sell frame, so it only runs while that tab is open.
local function Attach(parent, read, place)
  if not parent or parent.craftBatchMsg then return end
  local f = CreateFrame("Frame", nil, parent)
  parent.craftBatchMsg = f
  f:SetSize(1, 1)
  f:SetPoint("TOPLEFT")
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  place(f.text)
  local elapsed = 1
  f:SetScript("OnShow", function() elapsed = 1 end)
  f:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 0.1 then return end
    elapsed = 0
    local ok, itemID, price = pcall(read)
    f.text:SetText(ok and ns.SellMessage(itemID, price) or "")
  end)
end

local function Setup()
  -- Auctionator: on the title line, right after the item name.
  local sale = AuctionatorSellingFrame and AuctionatorSellingFrame.SaleItemFrame
  if sale and sale.TitleArea and sale.Price then
    Attach(sale, function()
      return sale.itemInfo and sale.itemInfo.itemID, sale.Price:GetAmount()
    end, function(text)
      text:SetPoint("LEFT", sale.TitleArea.Text, "RIGHT", 14, 0)
    end)
  end

  -- Default Sell tab: under the post button. One frame for items, one for commodities.
  for _, key in ipairs({ "ItemSellFrame", "CommoditiesSellFrame" }) do
    local sell = AuctionHouseFrame and AuctionHouseFrame[key]
    if sell and sell.PostButton and sell.GetItem then
      Attach(sell, function()
        local location = sell:GetItem()
        if not (location and C_Item.DoesItemExist(location)) then return nil end
        return C_Item.GetItemID(location), sell.PriceInput and sell.PriceInput:GetAmount()
      end, function(text)
        text:SetPoint("TOP", sell.PostButton, "BOTTOM", 0, -10)
      end)
    end
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("AUCTION_HOUSE_SHOW")
-- Auctionator builds its tabs on this one, the first time the auction house opens; hence also
-- the one-frame wait. Setup skips frames that already have the message.
pcall(ev.RegisterEvent, ev, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
ev:SetScript("OnEvent", function() C_Timer.After(0, Setup) end)
