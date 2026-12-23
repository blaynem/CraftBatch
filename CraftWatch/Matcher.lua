-- CraftWatch: decides whether a chat line is someone asking for a watched recipe.
-- Pure Lua (no game API), so it can be tested outside the game.

local _, ns = ...
ns = ns or {}

local M = {}
ns.Matcher = M

-- Lower case, links reduced to their visible name, colour codes removed, a possessive
-- "'s" dropped ("devilsaur's" -> "devilsaur"), other apostrophes dropped, and every
-- other non-letter/digit turned into a space. Padded with spaces so a phrase can be
-- found as whole words with " term ".
function M.Normalize(text)
  if type(text) ~= "string" then return " " end
  local s = text
  s = s:gsub("|H.-|h%[?(.-)%]?|h", "%1")      -- links -> their name
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("|T.-|t", " "):gsub("|A.-|a", " ") -- textures, atlases
  s = s:gsub("\226\128[\152\153]", "'"):gsub("\194\180", "'") -- curly quotes and accents typed as apostrophes
  s = s:lower()
  s = s:gsub("['`]s([^%w])", "%1"):gsub("['`]s$", "")
  s = s:gsub("['`]", "")
  s = s:gsub("[^%w]+", " ")
  s = s:gsub("%s+", " ")
  return " " .. s:gsub("^ ", ""):gsub(" $", "") .. " "
end

-- Normalized term without the padding ("" if nothing is left).
function M.Term(text)
  local n = M.Normalize(text)
  return (n:gsub("^ ", ""):gsub(" $", ""))
end

-- Does normalized text `norm` contain `term` (already a Term) as whole words?
function M.HasTerm(norm, term)
  if type(term) ~= "string" or term == "" then return false end
  return norm:find(" " .. term .. " ", 1, true) ~= nil
end

-- Forgiving form for recipe names: a word's trailing "s" is dropped (not "ss", not short words),
-- so "brawlers"/"brawler's"/"brawler" and "glove"/"gloves" all meet. `norm` is padded or a Term.
local function LooseWord(w)
  if #w > 5 and w:sub(-4) == "sses" then return w:sub(1, -3) end -- harnesses -> harness
  if #w > 3 and w:sub(-1) == "s" and w:sub(-2, -2) ~= "s" then return w:sub(1, -2) end
end
function M.Loose(norm)
  return (norm:gsub("%w+", LooseWord))
end
local looseTerm = {} -- recipe terms are few and fixed, so their loose form is kept
local function LooseTerm(term)
  local c = looseTerm[term]
  if not c then c = M.Loose(term); looseTerm[term] = c end
  return c
end

local function AnyTerm(norm, list)
  for _, term in ipairs(list or {}) do
    if M.HasTerm(norm, term) then return term end
  end
  return nil
end
M.AnyTerm = AnyTerm

-- Item IDs and spell/enchant IDs linked in a line.
function M.Links(text)
  local items, spells = {}, {}
  if type(text) ~= "string" then return items, spells end
  for id in text:gmatch("|Hitem:(%d+)") do items[tonumber(id)] = true end
  for id in text:gmatch("|Henchant:(%d+)") do spells[tonumber(id)] = true end
  for id in text:gmatch("|Hspell:(%d+)") do spells[tonumber(id)] = true end
  return items, spells
end

local BUYING = { "is anyone selling", "is anybody selling", "anyone selling", "anybody selling",
  "someone selling", "somebody selling", "who is selling", "who selling", "whos selling", "who sells" }

-- Checks one chat line.
--   watch: array of { key, recipeID, itemID, terms = { Term, ... } } (only watched entries)
--   words: { request = { Term... }, ignore = { Term... }, linkNeedsRequest = bool }
-- Returns nil, or { entry = watch entry, how = "link" | "text", term = matched text }.
function M.Check(text, watch, words)
  if type(text) ~= "string" or text == "" then return nil end
  words = words or {}
  local norm = M.Normalize(text)
  -- "anyone selling X?" is someone buying: keep "selling" from marking it as an ad.
  for _, p in ipairs(BUYING) do
    norm = norm:gsub(" " .. p .. " ", " " .. p:gsub(" ?selling$", ""):gsub(" sells$", "") .. " wtb ")
  end
  -- Adverts (WTS, LFW...) are never requests, even when they link the item.
  if AnyTerm(norm, words.ignore) then return nil end
  local asking = AnyTerm(norm, words.request) ~= nil

  local items, spells = M.Links(text)
  if next(items) or next(spells) then
    for _, e in ipairs(watch or {}) do
      if (e.itemID and items[e.itemID]) or (e.recipeID and spells[e.recipeID]) then
        if asking or not words.linkNeedsRequest then return { entry = e, how = "link" } end
      end
    end
  end

  if not asking then return nil end
  -- Longest term first, so "devilsaur gauntlets" beats a plain "devilsaur" keyword.
  -- Compared in the forgiving form, so "hillmans cloak" finds "Hillman's Cloak".
  local loose = M.Loose(norm)
  local best, bestTerm
  for _, e in ipairs(watch or {}) do
    for _, term in ipairs(e.terms or {}) do
      if (not bestTerm or #term > #bestTerm) and M.HasTerm(loose, LooseTerm(term)) then best, bestTerm = e, term end
    end
  end
  if best then return { entry = best, how = "text", term = bestTerm } end
  return nil
end

-- "a, b ,c" -> { Term(a), Term(b), Term(c) } (empty parts dropped, duplicates removed).
function M.SplitList(text)
  local out, seen = {}, {}
  if type(text) ~= "string" then return out end
  for part in text:gmatch("[^,\n]+") do
    local t = M.Term(part)
    if t ~= "" and not seen[t] then seen[t] = true; out[#out + 1] = t end
  end
  return out
end

-- Raw words as the person typed them, trimmed, for showing back in an edit box.
function M.CleanList(text)
  local out, seen = {}, {}
  if type(text) ~= "string" then return out end
  for part in text:gmatch("[^,\n]+") do
    local t = part:gsub("^%s+", ""):gsub("%s+$", "")
    local key = t:lower()
    if t ~= "" and not seen[key] then seen[key] = true; out[#out + 1] = t end
  end
  return out
end

return M
