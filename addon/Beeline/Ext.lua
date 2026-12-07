-- Another addon that knows something worth having at 60, read live as an optional, guarded integration (Ext/Journal.lua:
-- DungeonJournal's kill order for the run sheets). Beeline never copies its data (not into this repo, not into our
-- saved variables): it reads it when the Level 60 window asks and keeps the answer for the session. Without it, Beeline
-- works fully; the Level 60 window says in one quiet line what it would add.
-- The rules every integration keeps:
--   - is the addon loaded (C_AddOns.IsAddOnLoaded or IsAddOnLoaded), then every global and field type-checked before
--     use, every call in pcall;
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
