-- Legacy Forever (the LegacyForever addon), when it is there: the Legacy challenges you haven't finished that you can
-- move on in a zone - a natural goal at 60. Read through its public API (the global LegacyForever.API, version 2):
--   API.Targets(uiMapID, limit) -> { { key, text, kind ("explore" | "instance"), achievementID, achievementName,
--     points, quantity, required, place = { map, x, y } } } or nil, "none" | "loading" | "invalid" - at most 5 a zone;
--     names and texts are the game's (GetAchievementInfo / GetAchievementCriteriaInfo), in your language.
--   API.Navigate(map, key): its own way there (the Go of a Legacy row).
--   API.Subscribe(fn): fn(changes) after progress changes - our answer is dropped then.
-- Endgame.lua makes a "legacy" candidate of the zones with the most to do (Legacy.ZONES at most), under the Fun chip.
-- Asked over every zone of the world map (Ext.Zones) once when the Level 60 plan is worked out; after it says its progress
-- moved, only the zone you are in is asked again.
local _, ns = ...
local Ext = ns.Ext
local L = {}
ns.Legacy = L

L.ADDON, L.SOURCE = "LegacyForever", "Legacy Forever"
L.MIN_VERSION = 2
L.ZONES = 3 -- candidates at most (the zones with the most you can do)
local KEY = "LegacyForever"

local function api()
  if Ext.IsOff(KEY) or not Ext.Loaded(L.ADDON) then return nil end
  local A = Ext.Field(Ext.Get("LegacyForever"), "API")
  if type(A) ~= "table" then Ext.Off(KEY, "no LegacyForever.API"); return nil end
  local v = tonumber(Ext.Field(A, "version")) or 0
  if v < L.MIN_VERSION or type(A.Targets) ~= "function" then Ext.Off(KEY, "LegacyForever.API version " .. v); return nil end
  return A
end
function L.Has() return api() ~= nil end

local byMap, subscribed, stale
local gen = 0
function L.Gen() return gen end
function L.Forget() byMap = nil; stale = nil; gen = gen + 1 end
-- (its progress moved: almost always where you are - that zone asked again when next wanted, not the whole world)
local function moved() stale = true; gen = gen + 1; if ns.Endgame then ns.Endgame.Forget() end end
local function subscribe(A)
  if subscribed or type(A.Subscribe) ~= "function" then return end
  if pcall(A.Subscribe, function(ch) if type(ch) ~= "table" or ch.progress or ch.tracked then moved() end end) then subscribed = true end
end
-- one zone's targets -> its entry, or nil; false: the API broke
local function zoneOf(A, map)
  local ok, list = pcall(A.Targets, map, 5)
  if not ok then Ext.Off(KEY, list); return false end
  if type(list) ~= "table" or #list == 0 then return nil end
  local z = { map = map, name = ns.Util.MapName(map), targets = {}, challenges = {}, points = 0 }
  local seen = {}
  for _, t in ipairs(list) do
    if type(t) == "table" and type(t.key) == "string" and type(t.text) == "string" then
      z.targets[#z.targets + 1] = t
      local n = type(t.achievementName) == "string" and t.achievementName or nil
      if n and not seen[n] then seen[n] = true; z.challenges[#z.challenges + 1] = n end
      z.points = z.points + (tonumber(t.points) or 0)
    end
  end
  if #z.targets > 0 and z.name then return z end
  return nil
end
-- the zone of the world map you are in (your map, or the zone above it), or nil
local function hereZone()
  local M = Ext.Get("C_Map")
  local best = Ext.Field(M, "GetBestMapForUnit")
  local info = Ext.Field(M, "GetMapInfo")
  if type(best) ~= "function" then return nil end
  local ok, m = pcall(best, "player")
  local set = {}
  for _, z in ipairs(Ext.Zones()) do set[z] = true end
  for _ = 1, 6 do
    if not (ok and m) then return nil end
    if set[m] then return m end
    if type(info) ~= "function" then return nil end
    local ok2, i = pcall(info, m)
    m = ok2 and type(i) == "table" and i.parentMapID or nil
  end
end

-- the zones with something to do -> { { map, name (the game's), targets = { ...its targets... }, challenges = { names },
-- points } }, the most first; {} without it. The whole world once; then, after its progress moved, the zone you are in.
function L.Zones()
  local A = api()
  if not A then return {} end
  subscribe(A)
  if byMap and stale then
    stale = nil
    local m = hereZone()
    if m then
      local z = zoneOf(A, m)
      if z == false then return {} end
      byMap[m] = z
    else byMap = nil end
  end
  if not byMap then
    byMap = {}
    for _, map in ipairs(Ext.Zones()) do
      local z = zoneOf(A, map)
      if z == false then byMap = nil; return {} end
      byMap[map] = z
    end
  end
  local out = {}
  for _, z in pairs(byMap) do out[#out + 1] = z end
  table.sort(out, function(a, b) if #a.targets ~= #b.targets then return #a.targets > #b.targets end return a.map < b.map end)
  return out
end
-- its way to a target (Go)
function L.Navigate(map, key)
  local A = api()
  if not A or type(A.Navigate) ~= "function" then return false end
  local ok, done = pcall(A.Navigate, map, key)
  return ok and done and true or false
end

Ext.Help({ key = KEY, name = "Legacy Forever", order = 4, has = L.Has,
  what = "your Legacy challenges, zone by zone" })
