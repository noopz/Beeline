-- DungeonJournal (the ForeverDungeonJournal addon), when it is there: a dungeon's bosses in kill order and each boss's
-- loot, for the run sheets (Endgame.RunSheet) and the gear (Bis.Dungeon: drops QuestieDB lacks, Magister's Mantle from
-- Ras Frostwhisper). Read live from its namespace (it puts it in the global ForeverDungeonJournal_NS): .DB[dungeon] =
-- { bosses = { { name, npcID, loot = { { itemID, ... } }, trash } } } in the journal's order, .ORDER (its dungeons, in
-- order), .LocalizeBossName (its boss names in your language). Nothing copied: asked when a sheet or the gear needs it,
-- kept for the session (its data is static).
-- Which of its dungeons are ours: the ones whose bosses stand in ours (SixtyRuns.lua's creatures, by NPC id - a wing,
-- "Dire Maul: East", is part of our "Dire Maul"); one with no boss of ours, by its own key.
-- Without it: our data (QuestieDB), no kill order.
local _, ns = ...
local Ext = ns.Ext
local J = {}
ns.Journal = J

J.ADDON = "ForeverDungeonJournal"
J.SOURCE = "DungeonJournal"
local KEY = "DungeonJournal"

-- its namespace, checked: nil when it isn't there or isn't what we read
local function fdj()
  if Ext.IsOff(KEY) or not Ext.Loaded(J.ADDON) then return nil end
  local F = Ext.Get("ForeverDungeonJournal_NS")
  local db = Ext.Field(F, "DB")
  if type(db) ~= "table" then Ext.Off(KEY, "no ForeverDungeonJournal_NS.DB"); return nil end
  return F, db
end
function J.Has() return fdj() ~= nil end

-- (its dungeons in its order: .ORDER, then any others by name)
local function order(F, db)
  local out, seen = {}, {}
  local o = Ext.Field(F, "ORDER")
  if type(o) == "table" then for _, k in ipairs(o) do if type(k) == "string" and type(db[k]) == "table" and not seen[k] then seen[k] = true; out[#out + 1] = k end end end
  local rest = {}
  for k, v in pairs(db) do if type(k) == "string" and type(v) == "table" and not seen[k] then rest[#rest + 1] = k end end
  table.sort(rest)
  for _, k in ipairs(rest) do out[#out + 1] = k end
  return out
end
-- a boss's name in your language (its own strings), else its English one
local function bossName(F, name)
  local f = Ext.Field(F, "LocalizeBossName")
  if type(f) == "function" then local ok, n = pcall(f, name); if ok and type(n) == "string" and n ~= "" then return n end end
  return name
end

-- dungeon dname's bosses as the journal has them -> { { npc (or nil), name, items = { id... }, order }, trash = { id... },
-- wings = { its keys } }, or nil (not there, or no dungeon of its is ours). Kept for the session.
local cache = {}
function J.Dungeon(dname)
  if not dname then return nil end
  local c = cache[dname]
  if c ~= nil then return c or nil end
  local F, db = fdj()
  if not F then return nil end
  local ours = {}
  for _, e in ipairs((ns.SIXTY_BOSSES or {})[dname] or {}) do if e.npc then ours[e.npc] = true end end
  local ok, out = pcall(function()
    local res = { bosses = {}, trash = {}, wings = {} }
    local seenItem = {}
    for _, key in ipairs(order(F, db)) do
      local d = db[key]
      local bosses = d.bosses
      local mine = key == dname
      if not mine and type(bosses) == "table" then
        for _, b in ipairs(bosses) do if type(b) == "table" and b.npcID and ours[tonumber(b.npcID)] then mine = true; break end end
      end
      if mine and type(bosses) == "table" then
        res.wings[#res.wings + 1] = key
        for _, b in ipairs(bosses) do
          if type(b) == "table" and type(b.name) == "string" and not b.recipeTab then
            local items = {}
            for _, it in ipairs(type(b.loot) == "table" and b.loot or {}) do
              local id = type(it) == "table" and tonumber(it[1])
              if id then items[#items + 1] = id end
            end
            if b.trash then for _, id in ipairs(items) do if not seenItem[id] then seenItem[id] = true; res.trash[#res.trash + 1] = id end end
            else
              res.bosses[#res.bosses + 1] = { npc = tonumber(b.npcID), name = bossName(F, b.name), items = items, order = #res.bosses + 1 }
            end
          end
        end
      end
    end
    return res
  end)
  if not ok then Ext.Off(KEY, out); cache[dname] = false; return nil end
  if #out.bosses == 0 then cache[dname] = false; return nil end
  cache[dname] = out
  return out
end
-- every item it has dropping in dname (bosses and trash) -> { id... } (empty without it)
function J.Items(dname)
  local d = J.Dungeon(dname)
  if not d then return {} end
  local out, seen = {}, {}
  for _, b in ipairs(d.bosses) do for _, id in ipairs(b.items) do if not seen[id] then seen[id] = true; out[#out + 1] = id end end end
  for _, id in ipairs(d.trash) do if not seen[id] then seen[id] = true; out[#out + 1] = id end end
  return out
end
function J.Forget() cache = {} end -- (tests)

Ext.Help({ key = KEY, name = "DungeonJournal", order = 1, has = J.Has,
  what = "kill order and every boss's loot" })
