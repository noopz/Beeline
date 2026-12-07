-- Gear at 60: which of the hub's dungeon drops (and dungeon quest rewards) beat what you wear right now - the answer to
-- "based on what I have, which dungeons should I run". Beeline ships no gear lists of its own (they are editorial) and
-- never copies another addon's: it asks the addon you have, at the moment the hub's Dungeons view is drawn, and works
-- fully without any of them.
-- What drops where: our data (SixtyData.lua, from QuestieDB: the gear whose droppers all stand in that dungeon). The
-- game's own journal is not used: this client carries the Encounter Journal's functions, but the Forever dungeon
-- journal addon ships loot tables of its own and reads only encounters from it - no sign the game's loot lists are
-- filled for Forever's dungeons. Everything about an item is the game's (Upgrade.lua: GetItemInfo, GetItemStats).
-- Who judges "beats what you wear", the first one there:
--   Forever Leveling BiS (ForeverLevelingBiS_API, its public API, version 4+): GetGain(link) - how much an item gains
--     over what you wear, for your spec; gain >= UPGRADE_GAIN is its own upgrade arrow. OnChanged(fn): its settings
--     changed.
--   Pawn (PawnGetItemData, PawnIsItemAnUpgrade once PawnIsInitialized): an upgrade by your scales.
--   LootOptimizer Forever (its global LOF, after it has loaded: LOF.db; LOF.Resolver.Upgrade.GetTooltipInfo(link) ->
--     nil (its advisor off, not gear, not loaded yet) or { self = { percent, emptySlot } when it beats what you wear }):
--     an upgrade by its stat weights, its percent over the item it replaces as the gain.
--   Beeline's simple stat weights per class and talent tree (Upgrade.lua).
-- Every one of them only for an item your class can use (Upgrade.Usable: armor type, weapon skills, level).
-- BiS-Tooltip (no API: its globals, read with care): Bistooltip_items[itemID] = { { class_name, spec_name, ... } },
--   BistooltipAddon.playerClassName / playerSpecs (your class and specs, its names), Bistooltip_horde_to_ali (a Horde
--   item's Alliance twin, the id its lists use): "on your BiS list", behind the dungeon's "?".
-- What drops where also takes in DungeonJournal's loot tables when it is there (Ext/Journal.lua). An upgrade you already
-- own (Ext/Holdings.lua: LOF's Holdings, Syndicator, your bags and bank) is left out, counted as owned.
-- No list addon: the Level 60 window's help link says which addon to get (Bis.INSTALL, Ext.lua). Never on the card.
-- Every read is in pcall and type-checked: a broken or changed global is "not installed". Results are kept per item
-- and per dungeon until your gear changes (PLAYER_EQUIPMENT_CHANGED), your talents change or Forever Leveling BiS says
-- its settings did; an item the game hadn't yet is answered when it arrives (FR_GEAR_INFO: the view is drawn again).
local _, ns = ...
local Bis = {}
ns.Bis = Bis

Bis.FLB_MIN_VERSION = 4
Bis.INSTALL = "Want best-in-slot picks? Get Forever Leveling BiS (CurseForge): the dungeons then show which drops and quest rewards beat what you wear."
Bis.NAMES_MAX = 3 -- upgrades named on a dungeon's line; all of them behind its "?"

local G = _G
local function get(name) local ok, v = pcall(rawget, G, name); return ok and v or nil end
local function pc(fn, ...) local r = { pcall(fn, ...) }; if not r[1] then return nil end return unpack(r, 2) end

-- the sources there are now (asked each time: cheap - a few globals)
local function flb()
  local A = get("ForeverLevelingBiS_API")
  if type(A) ~= "table" then return nil end
  local okV, v = pcall(function() return tonumber(A.version) or 1 end)
  if not okV or v < Bis.FLB_MIN_VERSION or type(A.GetGain) ~= "function" then return nil end
  return A
end
local function bistip()
  local items, add = get("Bistooltip_items"), get("BistooltipAddon")
  if type(items) ~= "table" or type(add) ~= "table" then return nil end
  local okC, cls, specs = pcall(function() return add.playerClassName, add.playerSpecs end)
  if not okC or type(cls) ~= "string" or type(specs) ~= "table" then return nil end
  return items, cls, specs
end
-- LootOptimizer Forever's upgrade advisor, checked (nil before it has loaded or when its shape isn't what we read)
local function lofUp()
  if ns.Ext.IsOff("LOF upgrades") or not ns.Ext.Loaded("LOF") then return nil end
  local L = get("LOF")
  if type(ns.Ext.Field(L, "db")) ~= "table" then return nil end
  local U = ns.Ext.Field(L, "Resolver", "Upgrade")
  if type(U) ~= "table" or type(U.GetTooltipInfo) ~= "function" then ns.Ext.Off("LOF upgrades", "no LOF.Resolver.Upgrade.GetTooltipInfo"); return nil end
  return U
end
Bis.LOF_EMPTY_GAIN = 0.1 -- (an empty slot filled: LOF gives no percent)
local function pawn()
  if not get("PawnIsInitialized") then return false end
  return type(get("PawnGetItemData")) == "function" and type(get("PawnIsItemAnUpgrade")) == "function"
end
-- what you have: { list = "BiS-Tooltip" | nil (a BiS list), gain = "Forever Leveling BiS" | "Pawn" | nil (upgrades) }
function Bis.Sources()
  local list = bistip() and "BiS-Tooltip" or nil
  local gain = (flb() and "Forever Leveling BiS") or (pawn() and "Pawn") or (lofUp() and "LootOptimizer Forever") or nil
  return { list = list, gain = gain }
end
-- has a gear addon of the kind the install line is for (a list or Forever Leveling BiS): no line then
function Bis.HasList() local s = Bis.Sources(); return s.list ~= nil or s.gain == "Forever Leveling BiS" end

-- The gate: gear upgrades at 60 are experimental, off until you turn them on (ns.db.gearUpgrades: the options, or the
-- Level 60 window's quiet link), and only while a BiS addon is loaded - a curated list is what they stand on; Pawn,
-- LootOptimizer Forever and Beeline's weights only add to it. Off: no gear anywhere at 60 (Endgame.lua: no gear part, no
-- upgrade icons, no Gear chip). Without a BiS addon the switch doesn't turn on: it says which to install (Bis.GUIDE).
Bis.GUIDE = "Install BiS-Tooltip or Forever Leveling BiS to see which dungeons drop your best-in-slot gear."
-- the BiS addon loaded now, by its name, or nil
function Bis.ListAddon()
  if flb() then return "Forever Leveling BiS" end
  if bistip() then return "BiS-Tooltip" end
  return nil
end
-- are gear upgrades on? (the setting, and a BiS addon there)
function Bis.On() return (ns.db and ns.db.gearUpgrades == true and Bis.ListAddon() ~= nil) and true or false end
-- turn them on or off -> true, or false and the line saying what to install (on without a BiS addon: stays off)
function Bis.SetOn(on)
  if on and not Bis.ListAddon() then return false, Bis.GUIDE end
  ns.db.gearUpgrades = on and true or false
  Bis.Forget()
  ns.Fire("FR_SETTINGS", "gearUpgrades")
  return true
end
-- how upgrades are judged now, in words for the "?": Forever Leveling BiS, your Pawn scales, or Beeline's weights
function Bis.Method()
  local s = Bis.Sources()
  if s.gain == "Forever Leveling BiS" then return "judged by Forever Leveling BiS" end
  if s.gain == "Pawn" then return "judged by your Pawn scales" end
  if s.gain == "LootOptimizer Forever" then return "judged by LootOptimizer Forever's stat weights" end
  local role = ns.Upgrade and ns.Upgrade.Role()
  return "judged by Beeline's simple stat weights for " .. ((role and role.tree) or "your class")
end

-- the caches: per item (a verdict and its gain) and per dungeon, until your gear or talents or Forever Leveling BiS's
-- settings change
local cache, dungeons = {}, {}
function Bis.Forget() cache, dungeons = {}, {} end
ns.On("PLAYER_EQUIPMENT_CHANGED", Bis.Forget)
-- (an item the game hadn't: its dungeons are worked out again)
ns.On("FR_GEAR_INFO", function() dungeons = {} end)
local hooked
local function hook(A)
  if hooked == A or type(A.OnChanged) ~= "function" then return end
  if pcall(A.OnChanged, Bis.Forget) then hooked = A end
end

-- is item id on your BiS list (BiS-Tooltip: your class and one of your specs)? -> true, false, or nil (no list)
function Bis.OnList(id)
  local items, cls, specs = bistip()
  if not items then return nil end
  local ok, on = pcall(function()
    local entries = items[id]
    if type(entries) ~= "table" then
      local h2a = get("Bistooltip_horde_to_ali")
      local twin = type(h2a) == "table" and h2a[id] or nil
      entries = twin and items[twin] or nil
    end
    if type(entries) ~= "table" then return false end
    for _, e in ipairs(entries) do
      if type(e) == "table" and e.class_name == cls and specs[e.spec_name] then return true end
    end
    return false
  end)
  if not ok then return nil end
  return on
end

-- does item id beat what you wear? -> true/false and its gain (for the order: the judge's own measure), or nil (not
-- known yet: the game hasn't the item, or the addon is loading it). Only an item your class can use; then Forever
-- Leveling BiS, Pawn, Beeline's weights
function Bis.Judge(id)
  local c = cache[id]
  if c then return c[1], c[2] end
  local U = ns.Upgrade
  local f = U.Facts(id)
  if not f then return nil end
  local v, gain
  if not U.Usable(f) then v, gain = false, 0 end
  local A = v == nil and flb()
  if A then
    hook(A)
    local ok, g, loading = pcall(A.GetGain, f.link)
    if ok then
      if loading then return nil end
      local need = tonumber(pc(function() return A.UPGRADE_GAIN end)) or 0.05
      if type(g) == "number" then v, gain = g >= need, g else v, gain = false, 0 end
    end
  end
  if v == nil and pawn() then
    local ok, up, g = pcall(function()
      local item = G.PawnGetItemData(f.link)
      if not item then return nil end
      local t = G.PawnIsItemAnUpgrade(item)
      local best = 0
      if type(t) == "table" then
        for _, e in ipairs(t) do local p = type(e) == "table" and tonumber(e.PercentUpgrade) or nil; if p and p > best then best = p end end
      end
      return t ~= nil, best
    end)
    if ok and up ~= nil then v, gain = up, g end
  end
  if v == nil then
    local LU = lofUp()
    if LU then
      local ok, info = pcall(LU.GetTooltipInfo, f.link)
      if not ok then ns.Ext.Off("LOF upgrades", info)
      elseif type(info) == "table" then
        local me = info.self
        if type(me) == "table" then
          local p = tonumber(me.percent)
          v, gain = true, p and (p / 100) or Bis.LOF_EMPTY_GAIN
        else v, gain = false, 0 end
      end
    end
  end
  if v == nil then v, gain = U.Judge(id) end
  if v == nil then return nil end
  cache[id] = { v, gain or 0 }
  return v, gain or 0
end
function Bis.Beats(id) return (Bis.Judge(id)) end

local function ids(str) local out = {}; for x in tostring(str or ""):gmatch("%d+") do out[#out + 1] = tonumber(x) end; return out end
-- dungeon r's gear for you (SixtyData.lua: what drops in there, what its quests reward): { up = { { item, name, slot,
-- gain, onList } } (drops that beat what you wear, best first), onList = n (drops on your BiS list), rewards = { { item,
-- q } } (quest rewards that beat what you wear), pending = n (items the game hasn't yet) }. Worked out when the
-- Dungeons view is drawn, kept per dungeon (once nothing is pending).
function Bis.Dungeon(r, quests)
  local d = dungeons[r]
  if d then return d end
  local out = { up = {}, onList = 0, rewards = {}, pending = 0, owned = {}, journal = 0 }
  local U = ns.Upgrade
  -- (our data's drops, then the ones only DungeonJournal has)
  local list, seen = ids((ns.SIXTY_DROPS or {})[r.dungeonName or ""]), {}
  for _, id in ipairs(list) do seen[id] = true end
  for _, id in ipairs(ns.Journal and ns.Journal.Items(r.dungeonName) or {}) do
    if not seen[id] then seen[id] = true; list[#list + 1] = id; out.journal = out.journal + 1 end
  end
  local H = ns.Holdings
  for _, id in ipairs(list) do
    local listed = Bis.OnList(id)
    if listed then out.onList = out.onList + 1 end
    local v, gain = Bis.Judge(id)
    if v == nil then out.pending = out.pending + 1
    elseif v then
      local f = U.Facts(id)
      -- (one you own already: not one to go and get)
      local where, src
      if H then where, src = H.Owned(id) end
      if where then out.owned[#out.owned + 1] = { item = id, name = f and f.name or ("item " .. id), where = where, src = src }
      else out.up[#out.up + 1] = { item = id, name = f and f.name or ("item " .. id), slot = U.SlotName(f), gain = gain or 0, onList = listed or nil } end
    end
  end
  table.sort(out.up, function(a, b) if a.gain ~= b.gain then return a.gain > b.gain end return a.item < b.item end)
  for q in pairs(quests or {}) do
    if not ns.State.IsCompleted(q) then
      for _, id in ipairs(ids((ns.SIXTY_QUEST_ITEMS or {})[q])) do
        local v = Bis.Judge(id)
        if v == nil then out.pending = out.pending + 1 elseif v then out.rewards[#out.rewards + 1] = { item = id, q = q }; break end
      end
    end
  end
  table.sort(out.rewards, function(a, b) return a.q < b.q end)
  if out.pending == 0 then dungeons[r] = out end
  return out
end
local function named(u) return u.name .. (u.slot and (" (" .. u.slot .. ")") or "") end
-- the line under a dungeon in the hub's view (one, short): "3 upgrades here: Robe of the Void (Chest), Band of X
-- (Finger), ...", else "2 drops on your BiS list"; then a quest reward that beats what you wear: "X beats what you wear
-- (quest)" (at most two). -> a list of parts (the view joins them on one line)
function Bis.Lines(r, quests)
  local d = Bis.Dungeon(r, quests)
  local lines = {}
  local n = #d.up
  if n > 0 then
    local names = {}
    for k = 1, math.min(Bis.NAMES_MAX, n) do names[k] = named(d.up[k]) end
    lines[1] = n .. (n == 1 and " upgrade here: " or " upgrades here: ") .. table.concat(names, ", ") .. (n > Bis.NAMES_MAX and ", ..." or "")
  elseif d.onList > 0 then lines[1] = d.onList .. (d.onList == 1 and " drop on your BiS list" or " drops on your BiS list") end
  for k = 1, math.min(2, #d.rewards) do
    local rw = d.rewards[k]
    local name = (ns.Hub and ns.Hub.ItemName(rw.item, "an item")) or "an item"
    lines[#lines + 1] = name .. " beats what you wear (" .. ((ns.ClearLog and ns.ClearLog.Title(rw.q)) or ("quest " .. rw.q)) .. ")"
  end
  return lines
end
-- behind the dungeon's "?": every upgrade with its slot, and how they were judged; nil when there is none
function Bis.Details(r, quests)
  local d = Bis.Dungeon(r, quests)
  if #d.up == 0 then return nil end
  local L = { "Upgrades for what you wear now (" .. Bis.Method() .. "):" }
  for _, u in ipairs(d.up) do L[#L + 1] = "  " .. u.name .. (u.slot and (" - " .. u.slot) or "") .. (u.onList and " (on your BiS list)" or "") end
  return table.concat(L, "\n")
end
-- (the Level 60 window's help list: the gear addons, when none of their kind is there)
-- (gear = true: listed only while gear upgrades are on - off, the window's gear link says what to install)
ns.Ext.Help({ key = "FLB", name = "Forever Leveling BiS", order = 2, has = function() return Bis.HasList() end,
  what = "best-in-slot upgrade picks", gear = true })
ns.Ext.Help({ key = "Pawn", name = "Pawn", order = 5, has = function() return Bis.Sources().gain ~= nil end,
  what = "your own stat scales judge upgrades", gear = true })
