-- CraftBatch: craft planning.
--
-- The plan is a list of recipes and how many times you want to craft each. From it we
-- work out the materials needed, subtract what this character has (bags + bank + mail,
-- as TSM counts them), and list what to buy and what it costs at the AH now.
-- A material you can craft yourself (Cured Rugged Hide...) is costed both ways: bought
-- on the AH and crafted from its own materials. The cheaper one is used for the totals.
-- Recipes are added with the +/- under the profession window.

local ADDON, ns = ...

local T = C_TradeSkillUI
local BASIC = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1

local function IsSecret(v) return issecretvalue and issecretvalue(v) end

-- Recipe -> { recipeID, itemID, name, makes, reagents = { {itemID, qty} } }, or nil if it
-- makes no item or takes no items.
local function Schematic(recipeID)
  if not (T and T.GetRecipeSchematic and type(recipeID) == "number") then return nil end
  local ok, s = pcall(T.GetRecipeSchematic, recipeID, false)
  if not (ok and type(s) == "table" and type(s.outputItemID) == "number") then return nil end
  local reagents = {}
  for _, slot in ipairs(s.reagentSlotSchematics or {}) do
    local r = slot.reagents and slot.reagents[1]
    if r and type(r.itemID) == "number" and (slot.reagentType == BASIC or slot.required) then
      reagents[#reagents + 1] = { r.itemID, slot.quantityRequired or 1 }
    end
  end
  if #reagents == 0 then return nil end
  return {
    recipeID = recipeID, itemID = s.outputItemID, name = s.name,
    makes = math.max(1, s.quantityMin or 1), reagents = reagents,
  }
end

---------------------------------------------------------------------------
-- Known recipes, by the item they make (so intermediates can be costed as crafted).
-- Read while a profession window is open; kept between sessions.
---------------------------------------------------------------------------
local lastScan, lastKey = 0, nil
local function ScanRecipes()
  if not (ns.db and T) then return end
  -- Someone else's linked profession, or an NPC crafter: not your recipes.
  if T.IsTradeSkillLinked and select(2, pcall(T.IsTradeSkillLinked)) == true then return end
  if T.IsNPCCrafting and select(2, pcall(T.IsNPCCrafting)) == true then return end
  local getAll = T.GetAllRecipeIDs or T.GetFilteredRecipeIDs
  if not (getAll and T.GetRecipeInfo) then return end
  local ok, ids = pcall(getAll)
  if not (ok and type(ids) == "table" and #ids > 0) then return end
  -- The same list again soon after (it updates on every craft): skip.
  local key = #ids .. ":" .. tostring(ids[1]) .. ":" .. tostring(ids[#ids])
  if key == lastKey and GetTime() - lastScan < 60 then return end
  lastScan, lastKey = GetTime(), key
  for _, id in ipairs(ids) do
    local okI, info = pcall(T.GetRecipeInfo, id)
    if okI and type(info) == "table" and info.learned then
      local s = Schematic(id)
      if s then
        local cur = ns.db.recipes[s.itemID]
        if not cur or cur.recipeID == id then ns.db.recipes[s.itemID] = s end
      end
    end
  end
end

---------------------------------------------------------------------------
-- What you have: bags, bank and mailbox of this character (TSM's counts).
-- Without TSM: bags and bank from the game (no mail).
---------------------------------------------------------------------------
local function TSMCount(fn, itemID)
  local f = TSM_API and TSM_API[fn]
  if not f then return nil end
  local ok, n = pcall(f, "i:" .. itemID)
  if ok and type(n) == "number" then return n end
end

function ns.Have(itemID)
  local bags = TSMCount("GetBagQuantity", itemID)
  local bank = TSMCount("GetBankQuantity", itemID)
  local mail = TSMCount("GetMailQuantity", itemID)
  if not bags then
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    bags = get and (get(itemID) or 0) or 0
    local total = get and (get(itemID, true, false, true) or bags) or bags
    bank = total - bags
  end
  bank, mail = bank or 0, mail or 0
  return bags + bank + mail, bags, bank, mail
end

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------
function ns.PlanCount(recipeID)
  local p = recipeID and ns.db.plan[recipeID]
  return p and p.crafts or 0
end

function ns.PlanAdd(recipeID, delta)
  if not (ns.db and recipeID) then return end
  local p = ns.db.plan[recipeID]
  if not p then
    if delta <= 0 then return end
    p = Schematic(recipeID)
    if not p then ns.Print("that recipe doesn't make an item from materials.") return end
    p.crafts = 0
    ns.db.plan[recipeID] = p
    ns.db.recipes[p.itemID] = ns.db.recipes[p.itemID] or p
  end
  p.crafts = p.crafts + delta
  if p.crafts <= 0 then ns.db.plan[recipeID] = nil end
  if (p.done or 0) > p.crafts then p.done = p.crafts end
  ns.Refresh()
  if ns.UpdateProfessionWidget then ns.UpdateProfessionWidget() end
end

-- Crafts of a plan entry still to do.
function ns.PlanLeft(p)
  return math.max(0, p.crafts - (p.done or 0))
end

-- Called on every successful craft: counts it against the plan.
function ns.PlanCrafted(recipeID)
  local p = ns.db and ns.db.plan[recipeID]
  if not p then return end
  p.done = math.min(p.crafts, (p.done or 0) + 1)
  if p.done == p.crafts then ns.Print(ns.ItemName(p.itemID, p.name) .. ": plan done (" .. p.crafts .. " crafts).") end
  ns.Refresh()
end

-- Remove finished entries from the plan.
function ns.PlanClearDone()
  for rid, p in pairs(ns.db.plan) do
    if ns.PlanLeft(p) == 0 then ns.db.plan[rid] = nil end
  end
  ns.Refresh()
  if ns.UpdateProfessionWidget then ns.UpdateProfessionWidget() end
end

function ns.PlanClear()
  wipe(ns.db.plan)
  ns.Refresh()
  if ns.UpdateProfessionWidget then ns.UpdateProfessionWidget() end
end

-- Cost of one item made by `rec`, from the AH prices of its materials. nil if a price is missing.
function ns.CraftUnitCost(rec)
  local total = 0
  for _, r in ipairs(rec.reagents) do
    if r[1] == rec.itemID then return nil end
    local p = ns.MarketPrice(r[1])
    if not p then return nil end
    total = total + p * r[2]
  end
  return total / (rec.makes or 1)
end

-- Best price for one unit of a material: AH, or crafting it if you know the recipe and
-- that's cheaper. Returns price, "buy"/"craft" (price nil if unknown).
function ns.BestPrice(itemID)
  local ah = ns.MarketPrice(itemID)
  local rec = ns.db.recipes[itemID]
  local cu = rec and ns.CraftUnitCost(rec)
  if cu and (not ah or cu < ah) then return cu, "craft" end
  return ah, "buy"
end

-- Material cost of one craft of plan entry `p`, at best prices. nil if a price is missing.
function ns.PlanCraftCost(p)
  local total = 0
  for _, r in ipairs(p.reagents) do
    local price = ns.BestPrice(r[1])
    if not price then return nil end
    total = total + price * r[2]
  end
  return total
end

-- The shopping list. Returns rows (sorted by name), total AH cost, and whether any
-- price was missing. Row: { id, name, need, have, bags, bank, mail, short, buy, ah, cost,
-- craft = { rec, crafts, ah, craftUnit, best } for materials you can craft }.
function ns.PlanCompute()
  local need, order = {}, {}
  local function Add(id, n)
    if not need[id] then need[id] = 0 order[#order + 1] = id end
    need[id] = need[id] + n
  end
  -- Items the plan already makes count as "have" for recipes that use them.
  local planned = {}
  for _, p in pairs(ns.db.plan) do
    -- Only the crafts still to do (finished ones already used their materials).
    local left = ns.PlanLeft(p)
    planned[p.itemID] = (planned[p.itemID] or 0) + left * p.makes
    for _, r in ipairs(p.reagents) do Add(r[1], r[2] * left) end
  end
  local haveCache = {}
  local function HaveOf(id)
    local h = haveCache[id]
    if not h then h = { ns.Have(id) } haveCache[id] = h end
    return h[1] + (planned[id] or 0), h
  end

  -- Craftable materials: decide buy vs craft; if crafting, its own materials join the list.
  local craft = {}
  for _ = 1, 10 do
    local changed = false
    for i = 1, #order do
      local id = order[i]
      local rec = ns.db.recipes[id]
      if rec then
        local c = craft[id]
        if not c then
          local ah, cu = ns.MarketPrice(id), ns.CraftUnitCost(rec)
          c = { rec = rec, crafts = 0, ah = ah, craftUnit = cu,
                best = (cu and (not ah or cu < ah)) and "craft" or "buy" }
          craft[id] = c
        end
        if c.best == "craft" then
          local short = need[id] - HaveOf(id)
          local n = short > 0 and math.ceil(short / rec.makes) or 0
          local d = n - c.crafts
          if d ~= 0 then
            c.crafts = n
            changed = true
            for _, r in ipairs(rec.reagents) do Add(r[1], r[2] * d) end
          end
        end
      end
    end
    if not changed then break end
  end

  local rows, total, missing = {}, 0, false
  for _, id in ipairs(order) do
    if need[id] > 0 then
      local have, h = HaveOf(id)
      local row = {
        id = id, name = ns.ItemName(id), need = need[id], have = have,
        bags = h[2], bank = h[3], mail = h[4], planned = planned[id],
        short = math.max(0, need[id] - have), craft = craft[id],
      }
      if row.craft and row.craft.best == "craft" then
        row.buy = 0
      else
        row.buy = row.short
        row.ah = ns.MarketPrice(id)
        if row.ah then
          row.cost = row.ah * row.buy
          total = total + row.cost
        elseif row.buy > 0 then
          missing = true
        end
      end
      rows[#rows + 1] = row
    end
  end
  table.sort(rows, function(a, b) return a.name < b.name end)
  return rows, total, missing
end

---------------------------------------------------------------------------
-- +/- under the profession window (bottom-left; SKTools uses the bottom-right).
---------------------------------------------------------------------------
local widget

local function ShownRecipeID()
  local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
  local form = page and page.SchematicForm
  if not (form and form.GetRecipeInfo) then return nil end
  local ok, info = pcall(form.GetRecipeInfo, form)
  local id = ok and type(info) == "table" and info.recipeID
  if IsSecret(id) or type(id) ~= "number" then return nil end
  return id
end

function ns.UpdateProfessionWidget()
  if not (widget and ns.db) then return end
  local id = ShownRecipeID()
  widget.recipeID = id
  widget.count:SetText(id and ns.PlanCount(id) or "-")
end

local function SmallButton(parent, text, w)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22)
  b:SetText(text)
  return b
end

local function ButtonTip(b, title, ...)
  local lines = { ... }
  b:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(title, 1, 1, 1)
    for _, l in ipairs(lines) do GameTooltip:AddLine(l, 0.7, 0.7, 0.7) end
    GameTooltip:Show()
  end)
  b:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Step(delta)
  if not (widget and widget.recipeID) then ns.Print("select a recipe first.") return end
  if IsShiftKeyDown() then delta = delta * 5 end
  ns.PlanAdd(widget.recipeID, delta)
end

local function SetupWidget()
  if widget then return end
  local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
  if not page then return end
  widget = CreateFrame("Frame", nil, page)
  widget:SetSize(236, 28)
  widget:SetPoint("TOPLEFT", ProfessionsFrame, "BOTTOMLEFT", 6, -2)
  local bg = widget:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.65)

  local label = widget:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  label:SetPoint("LEFT", 8, 0)
  label:SetText("CraftBatch plan")

  local minus = SmallButton(widget, "-", 24)
  minus:SetPoint("LEFT", label, "RIGHT", 8, 0)
  minus:SetScript("OnClick", function() Step(-1) end)
  ButtonTip(minus, "Plan one craft less", "Shift-click: 5 less")

  widget.count = widget:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  widget.count:SetPoint("LEFT", minus, "RIGHT", 2, 0)
  widget.count:SetWidth(30)
  widget.count:SetJustifyH("CENTER")

  local plus = SmallButton(widget, "+", 24)
  plus:SetPoint("LEFT", widget.count, "RIGHT", 2, 0)
  plus:SetScript("OnClick", function() Step(1) end)
  ButtonTip(plus, "Plan one more craft", "Shift-click: 5 more")

  local open = SmallButton(widget, "Plan", 48)
  open:SetPoint("LEFT", plus, "RIGHT", 6, 0)
  open:SetScript("OnClick", function() ns.ShowPlan() end)
  ButtonTip(open, "Open the plan", "Materials to buy for everything planned.")

  -- Follow the selected recipe (cheap check, a few times a second while shown).
  local elapsed = 0
  widget:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 0.25 then return end
    elapsed = 0
    if ShownRecipeID() ~= widget.recipeID then ns.UpdateProfessionWidget() end
  end)
  widget:SetScript("OnShow", ns.UpdateProfessionWidget)
  ns.UpdateProfessionWidget()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("TRADE_SKILL_SHOW")
ev:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
ev:SetScript("OnEvent", function(_, event, name)
  if event == "ADDON_LOADED" then
    if name == "Blizzard_Professions" then C_Timer.After(0, SetupWidget) end
  elseif event == "PLAYER_LOGIN" then
    if ProfessionsFrame then SetupWidget() end
  else
    SetupWidget()
    -- After the list settles; ScanRecipes itself limits how often it runs.
    C_Timer.After(1, function() pcall(ScanRecipes) end)
  end
end)
