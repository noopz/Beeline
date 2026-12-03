-- Where an objective step's work really is: the game's own quest marker beats the quest data.
--
-- QuestieDB is often wrong for Forever's new content. Feathers in Flight (95027, Mount Hyjal) has its Tainted Hyjal Owl
-- spawns in the far east (73.7, 77.1); the game marks the quest's area round Malorne's Retreat in the west, and that
-- is where the feathers are. For an objective step of a quest in your log, not complete, that the game marks on the
-- step's map (C_QuestLog.GetQuestsOnMap: the quest POI its world map and tracker show), when the marker is more than
-- FAR_YD from every spot the plan has for that quest's open objectives on that map, the marker becomes the step's spot.
--
-- The step itself is moved (its x and y; the plan's own spot kept as s.planSpot, with its walking path s.wp and height
-- s.z, which belong to the plan's spot), as Boats.lua does for a learned pier: the card's pricing (Next, Horizon,
-- Travel.WalkYd), the map pin, the arrow, the map line and the step nearest your kills (Engine/Focus) all read s.x and
-- s.y, so they agree without each asking the game. Moved back when the marker comes within NEAR_YD of the plan's spot,
-- and when the quest is complete (the game then marks the hand-in) or leaves your log. Nothing marked: nothing changes.
--
-- Not C_QuestLog.GetNextWaypoint: it is where the game routes you on the way to a quest on another map (a portal, a
-- zone crossing), not the objective, so on the step's map it would be the wrong place.
--
-- Run on the game's marker and log events (QUEST_POI_UPDATE, the full look FR_STATE, a zone change, a route change),
-- once per burst, never per frame or per kill: the quests in your log (read once per log change by State), the plan's
-- objective steps of each (Engine.ObjStepsOf, indexed per list), one GetQuestsOnMap per map they are on. A spot that
-- moves marks the list changed (Engine.StepsChanged) and drops what was priced from the old spot.
-- A step whose work the quest data has no place for (s.unknown: the planner put it at the giver) takes the game's marker
-- whenever the game marks its quest on that map (Mount Hyjal's Summit Sentries, Blind Vengeance, The Experimental
-- Method...: the user, 2026-12-01, game-api-first); it stays an unknown step (done when the quest is ready), with a place.
-- What the game showed is kept for the planner: Learn.NotePoi (BeelineDB.learn.poi, tools/learn-poi.js). Every marker of an unknown
-- step is kept, the others when far from the plan's spot.
local _, ns = ...
local pcall = ns.PCall or pcall -- (a job never pauses under it: Core.lua)
local Spots = {}
ns.Spots = Spots
local HBD = LibStub("HereBeDragons-2.0")
local plain = ns.Util.Plain

Spots.FAR_YD = 250  -- yards (world, straight): the game's marker this far from the plan's spots wins
Spots.NEAR_YD = 200 -- back within this of the plan's spot: the plan's spot again (a margin: no flip at the edge)
Spots.MOVE_YD = 60  -- a moved spot follows the marker only when the marker moved more than this (objectives done shift it)
Spots.R = 40        -- the moved step's radius at least this (the marker is the middle of an area, not a spawn)
Spots.DELAY = 0.25  -- seconds: a burst of events is one look
-- quests whose game marker is known not to be the objective's place (tools/poi-reviewed.json, reviewed against Wowhead
-- Forever's spawns): the plan's spot stays. Cleansing Winds (Mount Hyjal): the marker at 43.0,37.2 has no Mountain
-- Squallclimber near it; the plan's spot (by Marn Euhorn, from Wowhead Forever's 47 spawns) is right
Spots.WRONG = { [92017] = true }
Spots.gen = 0       -- bumped on every move (tests, /bee why)
Spots.looks = 0     -- looks taken (tests, perf)

local moved = setmetatable({}, { __mode = "k" }) -- [step] = its quest
local noted = {} -- markers recorded for the planner this session: [quest:map:x:y] = true

-- the game's markers on map m: { [questID] = { x, y } }, or nil (no API, nothing marked)
local function markersOn(m)
  local api = C_QuestLog and C_QuestLog.GetQuestsOnMap
  if type(api) ~= "function" or type(m) ~= "number" then return nil end
  local ok, list = pcall(api, m)
  if not ok or type(list) ~= "table" then return nil end
  local out
  for _, e in ipairs(list) do
    local q, x, y = type(e) == "table" and plain(e.questID), type(e) == "table" and plain(e.x), type(e) == "table" and plain(e.y)
    if type(q) == "number" and type(x) == "number" and type(y) == "number" and x > 0 and x < 1 and y > 0 and y < 1 then
      out = out or {}
      if not out[q] then out[q] = { x, y } end
    end
  end
  return out
end
-- the game's marker for quest q on map m: x, y, or nil
function Spots.Marker(q, m)
  local t = q and markersOn(m)
  local p = t and t[q]
  if p then return p[1], p[2] end
end

local function yd(m, x1, y1, x2, y2)
  local a, b, i = HBD:GetWorldCoordinatesFromZone(x1, y1, m)
  local c, d, j = HBD:GetWorldCoordinatesFromZone(x2, y2, m)
  if not (a and c) or i ~= j then return nil end
  return math.sqrt((a - c) ^ 2 + (b - d) ^ 2)
end

-- what was worked out from the step's old spot goes
local function forget(s)
  ns.Util.ForgetWPos(s)
  local E = ns.Engine
  if E and E.ForgetTrip then E.ForgetTrip(s) end
  if ns.Next and ns.Next.ForgetSpot then ns.Next.ForgetSpot(s) end
end
-- move step s to (x, y) on its map, or (no x) back to the plan's spot
local function place(s, x, y)
  if x then
    if not s.planSpot then s.planSpot = { x = s.x, y = s.y, r = s.r, wp = s.wp, z = s.z } end
    s.x, s.y, s.wp, s.z = x, y, nil, nil
    s.r = math.max(tonumber(s.planSpot.r) or 0, Spots.R)
    moved[s] = s.q
  else
    local p = s.planSpot
    if not p then return end
    s.x, s.y, s.r, s.wp, s.z = p.x, p.y, p.r, p.wp, p.z
    s.planSpot, moved[s] = nil, nil
  end
  forget(s)
end
-- the plan's own spot for step s (moved or not): x, y
function Spots.PlanSpot(s)
  local p = s and s.planSpot
  if p then return p.x, p.y end
  return s and s.x, s and s.y
end
function Spots.Moved(s) return s and s.planSpot ~= nil or false end
-- a step with a place on its map: not an unknown one, or one the game's marker placed (Map button, trips)
function Spots.Known(s) return s ~= nil and (not s.unknown or s.planSpot ~= nil) end

local function say(q, s, x, y, d)
  if not ns.Why then return end
  local name = s.name or s.text or ("quest " .. q)
  if x then
    ns.Why("spot", string.format("%s: the game marks it at %.1f, %.1f, %d yd from the quest data's spot (%.1f, %.1f) - going by the game", tostring(name), x * 100, y * 100, math.floor((d or 0) + 0.5), (s.planSpot and s.planSpot.x or s.x) * 100, (s.planSpot and s.planSpot.y or s.y) * 100))
  else
    ns.Why("spot", tostring(name) .. ": back to the quest data's spot")
  end
end

-- the quests in your log: State's set, read once per log change (no game call of its own when the refresh read it)
local function logQuests()
  local S = ns.State
  local set = S.LogSet and S.LogSet()
  if set then return set end
  set = {}
  for _, id in S.LogQuests() do set[id] = true end
  return set
end

-- -> true when any step's spot changed
function Spots.Resolve()
  local list = BeelineData and BeelineData.steps
  local E, S = ns.Engine, ns.State
  if not (list and E and E.ObjStepsOf and S) then return false end
  Spots.looks = Spots.looks + 1
  local changed = false
  -- (without the API nothing is looked at: moved steps stay as they are)
  if type(C_QuestLog and C_QuestLog.GetQuestsOnMap) == "function" then
    local maps = {}
    local function markers(m) local t = maps[m]; if t == nil then t = markersOn(m) or false; maps[m] = t end; return t or nil end
    for q in pairs(logQuests()) do
      local Q = S.Quest(q)
      if Q and Q.on and not Q.complete and not Spots.WRONG[q] then
        local by, unk
        for _, j in ipairs(E.ObjStepsOf(q)) do
          local s = list[j]
          if s and s.m and s.x and s.y and s.unknown then
            -- work the quest data has no place for (an unknown step, at its giver): the game's marker is its place
            unk = unk or {}; unk[#unk + 1] = s
          elseif s and s.m and s.x and s.y and not (E.InsideOf and E.InsideOf(s)) then
            local ob = E.ObjectiveFor and E.ObjectiveFor(s)
            if not (ob and ob.finished) then
              by = by or {}
              local g = by[s.m]; if not g then g = {}; by[s.m] = g end
              g[#g + 1] = s
            end
          end
        end
        -- an unknown step goes by the game's marker whenever the game marks the quest on its map (the giver it stands at
        -- is no place of the work: Summit Sentries' stones, Blind Vengeance's tower), and the marker is kept for the
        -- planner (learn-poi.js: a place for the work the quest data lacks)
        for _, s in ipairs(unk or {}) do
          local p = (markers(s.m) or {})[q]
          if p then
            local d = s.planSpot and yd(s.m, s.x, s.y, p[1], p[2])
            if not s.planSpot or (d and d > Spots.MOVE_YD) then
              local px, py = Spots.PlanSpot(s)
              place(s, p[1], p[2]); changed = true; say(q, s, p[1], p[2], yd(s.m, px, py, p[1], p[2]))
            end
            local nk = q .. ":" .. s.m .. ":" .. math.floor(p[1] * 200) .. ":" .. math.floor(p[2] * 200)
            if not noted[nk] and ns.Learn and ns.Learn.NotePoi then
              noted[nk] = true
              local px, py = Spots.PlanSpot(s)
              ns.Learn.NotePoi(q, s.m, p[1], p[2], px, py)
            end
          end
        end
        for m, group in pairs(by or {}) do
          local p = (markers(m) or {})[q]
          if p then
            -- the game agrees with a spot of the plan's (for one of the quest's open objectives there): the plan's spots
            local near, far, ok = false, nil, true
            for _, s in ipairs(group) do
              local px, py = Spots.PlanSpot(s)
              local d = yd(m, px, py, p[1], p[2])
              if not d then ok = false; break end
              if d <= (s.planSpot and Spots.NEAR_YD or Spots.FAR_YD) then near = true end
              far = (far and far < d) and far or d
            end
            if ok then
              for _, s in ipairs(group) do
                if near then
                  if s.planSpot then place(s); changed = true; say(q, s) end
                else
                  local d = s.planSpot and yd(m, s.x, s.y, p[1], p[2])
                  if not s.planSpot or (d and d > Spots.MOVE_YD) then
                    place(s, p[1], p[2]); changed = true; say(q, s, p[1], p[2], far)
                  end
                end
              end
              -- (kept once per marker a session: the record dedupes, this keeps the look from asking again)
              local nk = q .. ":" .. m .. ":" .. math.floor(p[1] * 200) .. ":" .. math.floor(p[2] * 200)
              if not near and not noted[nk] and ns.Learn and ns.Learn.NotePoi then
                noted[nk] = true
                local px, py = Spots.PlanSpot(group[1])
                ns.Learn.NotePoi(q, m, p[1], p[2], px, py)
              end
            end
          end
        end
      end
    end
  end
  -- complete, handed in or dropped: the plan's spot again (the game marks the hand-in now, not the work)
  local back
  for s, q in pairs(moved) do
    local Q = S.Quest(q)
    if not (Q and Q.on and not Q.complete) then back = back or {}; back[#back + 1] = s end
  end
  -- (a step of another route - the plan, left for a zone pick - goes back too, but changes nothing on this one)
  local function onList(s) for _, j in ipairs(E.ObjStepsOf(s.q)) do if list[j] == s then return true end end return false end
  for _, s in ipairs(back or {}) do
    place(s)
    if onList(s) then changed = true; say(s.q, s) end
  end
  if changed then
    Spots.gen = Spots.gen + 1
    E.StepsChanged(list)
    ns.Fire("FR_SPOTS")
    if E.RefreshBg then E.RefreshBg() end
  end
  return changed
end

-- (the look waits while a route change's passes move the steps' numbers: Engine.Idle)
-- (due: when the look was asked for; one asked for long ago and never run - a timer the tests' clock dropped - is asked
-- for again)
local due = nil
local function look()
  due = nil
  local ok, err = pcall(Spots.Resolve)
  if not ok and ns.LogError then pcall(ns.LogError, "spots", err) end
end
function Spots.Soon()
  local now = GetTime()
  if due and math.abs(now - due) < 5 then return end
  due = now
  local E = ns.Engine
  C_Timer.After(Spots.DELAY, (E and E.Idle) and E.Idle(look) or look)
end
Spots._moved, Spots._noted = moved, noted
function Spots._Reset() due = nil end -- (tests: a look a dropped clock never ran)

ns.On("FR_LOADED", function() Spots.Soon() end)
ns.On("QUEST_POI_UPDATE", function() Spots.Soon() end)
ns.On("FR_STATE", function() Spots.Soon() end)
ns.On("ZONE_CHANGED_NEW_AREA", function() Spots.Soon() end)
ns.On("FR_ROUTE_CHANGED", function() Spots.Soon() end)
