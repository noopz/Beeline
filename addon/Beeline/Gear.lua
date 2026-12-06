-- /bee gear: what you wear, as text to copy - every slot with its full item link (enchant and random suffix included),
-- the item's ID, name and item level, the lines of the game's own tooltip for it (C_TooltipInfo: in your language, as
-- the game shows them, enchants and set bonuses too) and its stats (GetItemStats), then the stats added up. Every name is
-- the game's: slots from its global strings (HEADSLOT...), stats from ITEM_MOD_*_SHORT, items from GetItemInfo - so it
-- reads right in every language. Shown in the report box (UI/Report.lua, Report.ShowText).
-- Gear.Links() is what the character snapshot (State.lua: snapshot.gearLinks) and /bee report carry.
local _, ns = ...
local Gear = {}
ns.Gear = Gear

-- the equipment slots by their number, with the game's token for each slot's name
Gear.SLOTS = { "HEADSLOT", "NECKSLOT", "SHOULDERSLOT", "SHIRTSLOT", "CHESTSLOT", "WAISTSLOT", "LEGSSLOT", "FEETSLOT", "WRISTSLOT",
  "HANDSSLOT", "FINGER0SLOT", "FINGER1SLOT", "TRINKET0SLOT", "TRINKET1SLOT", "BACKSLOT", "MAINHANDSLOT", "SECONDARYHANDSLOT",
  "RANGEDSLOT", "TABARDSLOT" }

local function call(fn, ...) if type(fn) ~= "function" then return nil end local r = { pcall(fn, ...) }; if not r[1] then return nil end return unpack(r, 2) end
local function slotName(i) local t = Gear.SLOTS[i]; local g = t and _G[t]; return type(g) == "string" and g ~= "" and g or (t or ("slot " .. i)) end
-- a stat's name in your language: the game's global string for its key (ITEM_MOD_STAMINA_SHORT -> "Stamina")
local function statName(key) local g = _G[key]; return type(g) == "string" and g ~= "" and g or key end
-- the item string inside a link ("item:12345:enchant:...:suffix..."): what the link says about the item, without its colour and name
function Gear.ItemString(link) return type(link) == "string" and link:match("(item:[%-%d:]+)") or nil end
-- -> id, enchant, random suffix (numbers; 0 when none) from an item link
function Gear.Parts(link)
  local s = Gear.ItemString(link)
  if not s then return nil end
  local f = {}
  for v in (s:sub(6) .. ":"):gmatch("([^:]*):") do f[#f + 1] = tonumber(v) or 0 end
  return f[1], f[2] or 0, f[7] or 0
end

-- -> { [slot] = link } of what you wear
function Gear.Links()
  local out = {}
  for slot = 1, #Gear.SLOTS do
    local link = call(GetInventoryItemLink, "player", slot)
    if type(link) == "string" and link ~= "" then out[slot] = link end
  end
  return out
end

-- -> { { slot, slotName, link, id, name, ilvl, lines = { tooltip lines }, stats = { [key] = value } } ... } for every
-- slot (link nil when empty), and the totals { [key] = value }
function Gear.Read()
  local list, totals = {}, {}
  local links = Gear.Links()
  for slot = 1, #Gear.SLOTS do
    local e = { slot = slot, slotName = slotName(slot), link = links[slot] }
    if e.link then
      e.id = Gear.Parts(e.link)
      local name, _, _, ilvl = call(ns.GetItemInfo, e.link)
      e.name = name
      e.ilvl = call(C_Item and C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo, e.link) or ilvl
      e.lines = {}
      local tip = call(C_TooltipInfo and C_TooltipInfo.GetInventoryItem, "player", slot)
      for k, l in ipairs((type(tip) == "table" and tip.lines) or {}) do
        local left, right = l.leftText, l.rightText
        -- (the first line is the item's name: said already)
        if k > 1 and type(left) == "string" and left ~= "" then e.lines[#e.lines + 1] = (type(right) == "string" and right ~= "") and (left .. "  " .. right) or left end
      end
      e.stats = {}
      local st = call(ns.GetItemStats, e.link)
      if type(st) == "table" then
        for key, v in pairs(st) do if type(v) == "number" then e.stats[key] = v; totals[key] = (totals[key] or 0) + v end end
      end
    end
    list[#list + 1] = e
  end
  return list, totals
end

local function sortedStats(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return statName(a) < statName(b) end)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = string.format("%s %s", statName(k), tostring(t[k])) end
  return out
end

-- the text the box shows
function Gear.Text()
  local list, totals = Gear.Read()
  local _, class = UnitClass("player")
  local L = { string.format("Beeline gear %s | %s %s | level %s", tostring(ns.VERSION or ""), tostring(select(2, UnitRace("player")) or ""), tostring(class or ""), tostring(UnitLevel("player") or "")) }
  for _, e in ipairs(list) do
    if not e.link then L[#L + 1] = string.format("%s: -", e.slotName)
    else
      L[#L + 1] = string.format("%s: %s | id %s | %s | ilvl %s", e.slotName, e.link, tostring(e.id or "?"), tostring(e.name or "?"), tostring(e.ilvl or "?"))
      for _, l in ipairs(e.lines) do L[#L + 1] = "    " .. l end
      local st = sortedStats(e.stats)
      if #st > 0 then L[#L + 1] = "    = " .. table.concat(st, ", ") end
    end
  end
  local tot = sortedStats(totals)
  L[#L + 1] = (TOTAL or "Total") .. ": " .. (#tot > 0 and table.concat(tot, ", ") or "-")
  return table.concat(L, "\n")
end

function Gear.Show()
  local text = Gear.Text()
  if ns.Report and ns.Report.ShowText then
    ns.Report.ShowText("Gear", "Press Ctrl+C to copy. Every slot with its item link, item level, the game's tooltip lines and stats, then the totals.", text)
  else
    for line in (text .. "\n"):gmatch("(.-)\n") do ns.Print(line) end
  end
  return text
end
