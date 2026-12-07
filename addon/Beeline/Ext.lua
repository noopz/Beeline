-- Other addons that know things worth having at 60, read live as optional, guarded integrations (Ext/*.lua). Beeline
-- never copies their data (not into this repo, not into our saved variables): it reads it when the card or the Level
-- 60 window asks, keeps the answer for the session, and drops it on their own update events where they have any.
-- Without one, Beeline works fully; the Level 60 window's help link lists the ones missing, a line each with what it
-- adds (Ext.Missing).
-- The rules every integration keeps:
--   - is the addon loaded (C_AddOns.IsAddOnLoaded or IsAddOnLoaded), then every global and field type-checked before
--     use, every call in pcall (Ext.Try);
--   - a broken or changed shape switches the integration off for the session with one why-line (Ext.Off, /bee why);
--   - names from the game or from the other addon's own localized strings, never English text matching;
--   - nothing runs until asked: no events of ours, no work at login.
local _, ns = ...
local Ext = {}
ns.Ext = Ext

local G = _G
-- a global, or nil (never an error: a protected or odd _G answers nil)
function Ext.Get(name) local ok, v = pcall(rawget, G, name); return ok and v or nil end
-- a field of a table, or nil (a table with an erroring metatable answers nil)
function Ext.Field(t, ...)
  for _, k in ipairs({ ... }) do
    if type(t) ~= "table" then return nil end
    local ok, v = pcall(function() return t[k] end)
    if not ok then return nil end
    t = v
  end
  return t
end
-- is addon loaded? (C_AddOns, or the older global)
function Ext.Loaded(addon)
  local f = Ext.Field(Ext.Get("C_AddOns"), "IsAddOnLoaded") or Ext.Get("IsAddOnLoaded")
  if type(f) ~= "function" then return false end
  local ok, a = pcall(f, addon)
  return ok and a and true or false
end

-- integrations switched off this session: key -> why (one line in /bee why each)
local off = {}
function Ext.Off(key, why)
  if off[key] then return end
  off[key] = tostring(why or "?")
  if ns.Why then ns.Why("ext", key .. ": off for this session - " .. off[key]) end
end
function Ext.IsOff(key) return off[key] end
function Ext.Reset() off = {} end -- (tests)
-- fn(...) in pcall: its results, or nil with the integration switched off
function Ext.Try(key, fn, ...)
  if type(fn) ~= "function" then Ext.Off(key, "not a function"); return nil end
  local r = { pcall(fn, ...) }
  if not r[1] then Ext.Off(key, r[2]); return nil end
  return unpack(r, 2)
end

-- the help list: each integration says who it is and what it adds; has() tells whether it is there and working
-- { key, name (the addon's title), what (what Beeline then shows), order, has = function }
local help = {}
function Ext.Help(e) help[#help + 1] = e; table.sort(help, function(a, b) return (a.order or 99) < (b.order or 99) end) end
function Ext.HelpList() return help end
-- the ones missing (or switched off), best first; a gear one (e.gear) only while gear upgrades are on (Bis.On)
function Ext.Missing()
  local out = {}
  local gear = ns.Bis and ns.Bis.On() or false
  for _, e in ipairs(help) do
    local ok, has = pcall(e.has)
    if e.gear and not gear then ok, has = true, true end
    if not (ok and has) then out[#out + 1] = e end
  end
  return out
end

-- the world's zones (uiMapIDs of Kalimdor's and the Eastern Kingdoms' zone maps), from the game, once
Ext.CONTINENTS = { 1414, 1415 }
local zones
function Ext.Zones()
  if zones then return zones end
  zones = {}
  local kids = Ext.Field(Ext.Get("C_Map"), "GetMapChildrenInfo")
  if type(kids) ~= "function" then return zones end
  local seen = {}
  for _, c in ipairs(Ext.CONTINENTS) do
    local ok, list = pcall(kids, c, 3) -- (Enum.UIMapType.Zone)
    if ok and type(list) == "table" then
      for _, m in ipairs(list) do
        local id = type(m) == "table" and tonumber(m.mapID)
        if id and not seen[id] then seen[id] = true; zones[#zones + 1] = id end
      end
    end
  end
  table.sort(zones)
  return zones
end
function Ext.ForgetZones() zones = nil end -- (tests)
