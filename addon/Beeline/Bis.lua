-- Best in slot at 60: what other gear addons say about the hub's dungeon drops and quest rewards, when you have one.
-- Beeline ships no gear lists of its own (they are editorial) and never copies theirs: it asks the addon you have, at
-- the moment the hub's Dungeons view is drawn, and works fully without any of them.
--   Forever Leveling BiS (ForeverLevelingBiS_API, its public API, version 4+): GetGain(link) - how much an item gains
--     over what you wear, for your spec; gain >= UPGRADE_GAIN is its own upgrade arrow. OnChanged(fn): its settings
--     changed.
--   BiS-Tooltip (no API: its globals, read with care): Bistooltip_items[itemID] = { { class_name, spec_name, ... } },
--     BistooltipAddon.playerClassName / playerSpecs (your class and specs, its names), Bistooltip_horde_to_ali (a Horde
--     item's Alliance twin, the id its lists use). The level-60 lists: "on your BiS list".
--   Pawn (PawnGetItemData, PawnIsItemAnUpgrade once PawnIsInitialized): an upgrade by your scales.
-- With none: quest rewards are judged by ClearLog.Upgrade (item level against what you wear in that slot), and the
-- Dungeons view says once, dimly, which addon to get (Bis.INSTALL). Never on the card.
-- Every read is in pcall and type-checked: a broken or changed global is "not installed". Results are kept per item
-- until your gear changes (PLAYER_EQUIPMENT_CHANGED) or Forever Leveling BiS says its settings did.
local _, ns = ...
local Bis = {}
ns.Bis = Bis

Bis.FLB_MIN_VERSION = 4
Bis.INSTALL = "Want best-in-slot picks? Get Forever Leveling BiS (CurseForge): the dungeons then show which drops and quest rewards beat what you wear."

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
local function pawn()
  if not get("PawnIsInitialized") then return false end
  return type(get("PawnGetItemData")) == "function" and type(get("PawnIsItemAnUpgrade")) == "function"
end
-- what you have: { list = "BiS-Tooltip" | nil (a BiS list), gain = "Forever Leveling BiS" | "Pawn" | nil (upgrades) }
function Bis.Sources()
  local list = bistip() and "BiS-Tooltip" or nil
  local gain = (flb() and "Forever Leveling BiS") or (pawn() and "Pawn") or nil
  return { list = list, gain = gain }
end
-- has a gear addon of the kind the install line is for (a list or Forever Leveling BiS): no line then
function Bis.HasList() local s = Bis.Sources(); return s.list ~= nil or s.gain == "Forever Leveling BiS" end

-- the cache: per item, until your gear or Forever Leveling BiS's settings change
local cache = {}
function Bis.Forget() cache = {} end
ns.On("PLAYER_EQUIPMENT_CHANGED", Bis.Forget)
local hooked
local function hook(A)
  if hooked == A or type(A.OnChanged) ~= "function" then return end
  if pcall(A.OnChanged, Bis.Forget) then hooked = A end
end
local function link(id)
  local l = GetItemInfo and select(2, pc(GetItemInfo, id))
  return type(l) == "string" and l or ("item:" .. id)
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

-- does item id beat what you wear? -> true, false, or nil (not known yet: the game hasn't the item, or the addon is
-- loading it). Forever Leveling BiS first, then Pawn, then ClearLog.Upgrade (item level in that slot)
function Bis.Beats(id)
  local c = cache[id]
  if c ~= nil then return c end
  local v
  local A = flb()
  if A then
    hook(A)
    local ok, gain, loading = pcall(A.GetGain, link(id))
    if ok then
      if loading then return nil end
      local need = tonumber(pc(function() return A.UPGRADE_GAIN end)) or 0.05
      v = type(gain) == "number" and gain >= need or false
    end
  end
  if v == nil and pawn() then
    local ok, up = pcall(function()
      local item = G.PawnGetItemData(link(id))
      if not item then return nil end
      return G.PawnIsItemAnUpgrade(item) ~= nil
    end)
    if ok and up ~= nil then v = up end
  end
  if v == nil and ns.ClearLog and ns.ClearLog.Upgrade then
    local ok, up = pcall(ns.ClearLog.Upgrade, link(id))
    if ok then v = up end
  end
  if v ~= nil then cache[id] = v end
  return v
end

local function ids(str) local out = {}; for x in tostring(str or ""):gmatch("%d+") do out[#out + 1] = tonumber(x) end; return out end
-- dungeon r's gear for you (SixtyData.lua: what drops in there, what its quests reward): { onList = n (drops on your BiS
-- list), better = n (drops that beat what you wear, by Forever Leveling BiS or Pawn), rewards = { { item, q } } (quest
-- rewards that beat what you wear), quests = the quests looked at }. Asked when the Dungeons view is drawn.
function Bis.Dungeon(r, quests)
  local out = { onList = 0, better = 0, rewards = {} }
  local src = Bis.Sources()
  for _, id in ipairs(ids((ns.SIXTY_DROPS or {})[r.dungeonName or ""])) do
    if src.list then if Bis.OnList(id) then out.onList = out.onList + 1 end
    elseif src.gain then if Bis.Beats(id) then out.better = out.better + 1 end end
  end
  for q in pairs(quests or {}) do
    if not ns.State.IsCompleted(q) then
      for _, id in ipairs(ids((ns.SIXTY_QUEST_ITEMS or {})[q])) do
        if Bis.Beats(id) then out.rewards[#out.rewards + 1] = { item = id, q = q }; break end
      end
    end
  end
  table.sort(out.rewards, function(a, b) return a.q < b.q end)
  return out
end
-- the lines under a dungeon in the hub's view: "3 drops on your BiS list", "Quest reward beats what you wear: X" (at
-- most two), or nothing
function Bis.Lines(r, quests)
  local d = Bis.Dungeon(r, quests)
  local lines = {}
  if d.onList > 0 then lines[#lines + 1] = d.onList .. (d.onList == 1 and " drop on your BiS list" or " drops on your BiS list")
  elseif d.better > 0 then lines[#lines + 1] = d.better .. (d.better == 1 and " drop beats what you wear" or " drops beat what you wear") end
  for k = 1, math.min(2, #d.rewards) do
    local rw = d.rewards[k]
    local name = (ns.Hub and ns.Hub.ItemName(rw.item, "an item")) or "an item"
    lines[#lines + 1] = name .. " beats what you wear (" .. ((ns.ClearLog and ns.ClearLog.Title(rw.q)) or ("quest " .. rw.q)) .. ")"
  end
  return lines
end
