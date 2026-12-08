-- The route engine, side quests: a quest giver next to you with a quest your plan could not hold. Loaded right after
-- Engine.lua, so its event handlers run in the same order as before the split.
local _, ns = ...
local Engine = ns.Engine
local State = ns.State
local function steps() return BeelineData and BeelineData.steps or {} end
local HBD = LibStub("HereBeDragons-2.0")
local wpos = ns.Util.WPos

----------------------------------------------------------------------------------------------------------------
-- A quest giver right next to you with a quest your plan could not hold (ns.SIDE_QUESTS, QuestData.lua: the giver in
-- a capital, or an objective in another zone than the giver - the planner takes a leg's quests from the givers in the
-- leg's zones and drops one with an objective outside them).
-- The rule, kept small: you stand within SIDE_NEAR_YD of the giver; the quest is yours to take (side, class, level,
-- what comes before it) and near your level; it is not on your route, not "not doing", not turned down by the giver;
-- every objective lies within SIDE_OBJ_YD of a stop still ahead (while the quest is not gray there) and so does the
-- hand-in, or it is where you are. One offer at a time: a pick-up as the next step, with the reason on the card and in
-- the why log. Walk on (SIDE_HOLD_YD) and it is passed; come back and it is there again. Once it is in your log its
-- objectives become stops where they cost least; the hand-in is added when it is finished (applyInserts).
----------------------------------------------------------------------------------------------------------------
Engine.SIDE_NEAR_YD = 60   -- the giver is this close: "right here"
Engine.SIDE_HOLD_YD = 150  -- the offer stands while you are within this of the giver
Engine.SIDE_OBJ_YD = 800   -- an objective (or the hand-in) is on your route within this of a stop ahead (~4 min there and back on foot)
Engine.SIDE_BELOW = 3      -- the quest at most this many levels below you (full XP, or close to)
Engine.SIDE_ABOVE = 3      -- ... or above you
Engine.SIDE_LATE = 4       -- a stop ahead counts while the plan has you at most this many levels above the quest
Engine.SIDE_XP = 25        -- XP per quest level it must give: a 230 XP errand at 28 is not worth a line on the card
local function sideMine(d) return State.ForMe(d.f, d.cl, d.rc) end
Engine.SideMine = sideMine -- (ItemQuests.lua: the same check for a quest an item starts)
local sideIndex -- [map] = { quest ids whose giver stands there }
local function sideOn(m)
  if not sideIndex or sideIndex.src ~= ns.SIDE_QUESTS then
    sideIndex = { src = ns.SIDE_QUESTS }
    for q, d in pairs(ns.SIDE_QUESTS or {}) do local gm = d.g[2]; sideIndex[gm] = sideIndex[gm] or {}; table.insert(sideIndex[gm], q) end
  end
  return sideIndex[m] or {}
end
local function yardsOf(m, x, y, px, py, pinst)
  local a, b, inst = HBD:GetWorldCoordinatesFromZone(x, y, m)
  if not a or inst ~= pinst then return nil end
  return math.sqrt((a - px) ^ 2 + (b - py) ^ 2), a, b
end
local mapNameOf = ns.Util.MapName
Engine.SIDE_LEVEL_DIP = 5  -- the most a plan's planned level drops along it, with a margin
-- the quests a step list has steps for, built once per list (SideFits asks "is it on your route?" about once a second).
-- Not a side pick-up offered here: that one is not the plan's, and its quest is still not "on your route"
local qsOf = { list = nil, gen = 0, set = nil }
local function questsOf(list)
  if qsOf.list ~= list or qsOf.gen ~= (list._gen or 0) then
    local set = {}
    for _, s in ipairs(list) do if s.q and not s.side then set[s.q] = true end end
    qsOf.list, qsOf.gen, qsOf.set = list, list._gen or 0, set
  end
  return qsOf.set
end
-- Does this quest fit your route? -> true, the zones its objectives are in; or false and why not
function Engine.SideFits(q)
  local d = ns.SIDE_QUESTS and ns.SIDE_QUESTS[q]
  if not d then return false, "not a side quest" end
  -- (yours already, or on your route: asked first - a quest finished and in your log was logged "little XP" every
  -- two minutes while you stood at its giver)
  if State.IsCompleted(q) or State.OnQuest(q) then return false, "yours already" end
  local list = steps()
  if questsOf(list)[q] then return false, "on your route" end
  local lvl = UnitLevel("player") or 1
  if not sideMine(d) then return false, "not for you" end
  if lvl < d.r then return false, "needs level " .. d.r end
  if d.l < lvl - Engine.SIDE_BELOW or d.l > lvl + Engine.SIDE_ABOVE then return false, "not near your level" end
  if d.xp < Engine.SIDE_XP * d.l then return false, "little XP" end
  if ns.Nope(q) then return false, "you are not doing it" end
  local needs = ns.Avail and ns.Avail.Needs and ns.Avail.Needs(q)
  if needs then return false, needs end
  if ns.Avail and ns.Avail.Unavailable(q) then return false, "the giver has nothing for you" end
  -- (nor a giver who won't talk to you, or who you said has nothing for you at this level: Avail.GiverOff - after Furze
  -- turned an Azshara tester down, Elder Bramblesnap's side quest was offered next, and he wouldn't talk either)
  if ns.Avail and ns.Avail.GiverOff and ns.Avail.GiverOff(d.g[1]) then return false, d.g[1] .. " won't give you anything now" end
  if ns.char.skipped["accept:" .. q .. ":" .. d.n .. "#1"] or (ns.char.skipQ and ns.char.skipQ[q]) then return false, "you skipped it" end
  for _, p in ipairs(d.pre or {}) do if not State.IsCompleted(p) then return false, "something comes before it" end end
  if d.any then
    local one = false
    for _, p in ipairs(d.any) do one = one or State.IsCompleted(p) end
    if not one then return false, "something comes before it" end
  end
  for _, x in ipairs(d.ex or {}) do if State.IsCompleted(x) or State.OnQuest(x) then return false, "not with a quest you have or did" end end
  if State.LogFull and State.LogFull() then return false, "your quest log is full" end
  -- the stops still ahead of you, by zone - while the quest is not gray there
  -- (from the plan's own next step: the card may be on a later one you happen to stand at)
  local ahead, from = {}, Engine.planned or Engine.current or 1
  -- (only stops at most SIDE_LATE levels above the quest; planned level never drops by more than SIDE_LEVEL_DIP
  -- along a plan, so the walk stops past that)
  local cap, top = d.l + Engine.SIDE_LATE, 0
  -- (and only on its objectives' and hand-in's maps: a far step's status is dear, ~4 ms)
  local maps = { [d.e[2]] = true }
  for _, o in ipairs(d.o or {}) do for k = 3, #o do maps[o[k][1]] = true end end
  for j = from, #list do
    local s = list[j]
    if s.lvl and s.lvl > top then top = s.lvl; if top > cap + Engine.SIDE_LEVEL_DIP then break end end
    local L = s.m and maps[s.m] and (s.lvl or Engine.PlanLevel(j))
    if s.m and maps[s.m] and s.x and not s.side and not s.unknown and (not L or L <= cap) and Engine.Status(j) ~= "done" then
      local w = wpos(s) -- (each step's world spot, worked out once: Util.WPos)
      if w then ahead[s.m] = ahead[s.m] or {}; table.insert(ahead[s.m], w) end
    end
  end
  local function near(m, x, y)
    for _, w in ipairs(ahead[m] or {}) do
      local dd = yardsOf(m, x, y, w[1], w[2], w[3])
      if dd and dd <= Engine.SIDE_OBJ_YD then return true end
    end
    return false
  end
  local zones, seen = {}, {}
  for _, o in ipairs(d.o or {}) do
    local at
    for k = 3, #o do local p = o[k]; if near(p[1], p[2], p[3]) then at = p[1]; break end end
    if not at then return false, o[2] .. " is nowhere near your route" end
    if not seen[at] then seen[at] = true; zones[#zones + 1] = mapNameOf(at) end
  end
  -- the hand-in: where you are (nothing to fetch), or near a stop ahead
  local here = State.Position()
  if not ((not d.o and d.e[2] == here) or near(d.e[2], d.e[3], d.e[4])) then return false, "its hand-in (" .. d.e[1] .. ") is nowhere near your route" end
  return true, zones
end
local sideSteps, sideAt, sideX, sideY = {}, -100, nil, nil -- the pick-ups offered on this step list; when and where you last looked around
-- the answers not worth a line in /bee why: not yours to take, or yours already
Engine.SIDE_QUIET = { ["not for you"] = true, ["yours already"] = true, ["on your route"] = true, ["in your log"] = true, ["not near your level"] = true }
local sideNo = {} -- [quest] = when it last did not fit (asked again after SIDE_AGAIN s: the answer walks the whole route)
Engine.SIDE_AGAIN = 30
local function forgetSide() wipe(sideSteps); wipe(sideNo); sideAt = -100 end
ns.On("FR_ROUTE_CHANGED", forgetSide)
ns.OnFreshSession(forgetSide)
-- called with the focus, about once a second with your position (force: look now)
function Engine.SideOffer(px, py, pinst, force)
  local d = BeelineData
  if not (ns.SIDE_QUESTS and px and Engine.current and d and d.steps) or d.dungeon or d.special or d.branch or Engine.view then return false end
  local now = GetTime and GetTime() or 0
  -- (again after 3 s, or as soon as you have moved 10 yd: walking up to a giver is noticed at once)
  if not force and now - sideAt < 3 and sideX and (px - sideX) ^ 2 + (py - sideY) ^ 2 < 100 then return false end
  sideAt, sideX, sideY = now, px, py
  if sideSteps.list ~= d.steps then wipe(sideSteps); wipe(sideNo); sideSteps.list = d.steps end -- (another step list: its own offers)
  local changed, standing = false, false
  for k = #sideSteps, 1, -1 do
    local s = sideSteps[k]
    if State.OnQuest(s.q) or State.IsCompleted(s.q) then table.remove(sideSteps, k)
    else
      local dd = yardsOf(s.m, s.x, s.y, px, py, pinst)
      local away = not (dd and dd <= Engine.SIDE_HOLD_YD)
      if away ~= (s.away or false) then s.away = away; changed = true end
      standing = standing or not away
    end
  end
  if not standing and not (ns.Is(UnitOnTaxi, "player") or ns.Is(UnitIsDeadOrGhost, "player") or ns.Is(IsInInstance)) then
    local pm = State.Position()
    local best, bestD, bestZones
    for _, q in ipairs(sideOn(pm)) do
      local g = ns.SIDE_QUESTS[q].g
      local dd = yardsOf(g[2], g[3], g[4], px, py, pinst)
      if dd and dd <= Engine.SIDE_NEAR_YD and (not bestD or dd < bestD) then
        local offered = false
        for _, s in ipairs(sideSteps) do offered = offered or s.q == q end
        local ok, zones = false, nil
        if not offered and (force or not sideNo[q] or now - sideNo[q] >= Engine.SIDE_AGAIN) then
          ok, zones = Engine.SideFits(q)
          sideNo[q] = not ok and now or nil
          -- (why not, for the quests you could take: answered in /bee why)
          if not ok and not Engine.SIDE_QUIET[zones] and ns.Why then
            ns.Why("side", ns.SIDE_QUESTS[q].n .. " (" .. g[1] .. ", right here) is not offered: " .. tostring(zones))
          end
        end
        if ok then best, bestD, bestZones = q, dd, zones end
      end
    end
    if best then
      local sq = ns.SIDE_QUESTS[best]
      local where = #bestZones > 0 and ("what it asks for (" .. table.concat(bestZones, ", ") .. ") is on your route") or ("it is handed in right here (" .. sq.e[1] .. ")")
      -- (sq.u: work the quest data lists nothing for, so nothing can be said about where it is)
      local note = sq.u and (sq.n .. " is offered here (follow your quest log for where). " .. sq.xp .. " xp.")
        or ("Not in your plan, but you are right here: " .. where .. ". " .. sq.xp .. " xp.")
      if sq.u then where = "follow your quest log for where" end
      local step = { k = "accept", q = best, name = sq.n, level = sq.l, npc = sq.g[1], m = sq.g[2], x = sq.g[3], y = sq.g[4], r = 6, inserted = true, side = true, note = note }
      local why = string.format("%s is %d yd away and %s; a plan cannot hold a quest like this (the giver in a city, or an objective in another zone than the giver)", sq.g[1], bestD, where)
      -- as the plan's next step (a step you are standing at and the card holds stays first)
      if Engine.InsertStop(step, px, py, pinst, { at = Engine.planned or Engine.current, why = why }) then sideSteps[#sideSteps + 1] = step; changed = true end
    end
  end
  if changed then Engine.Refresh() end
  return changed
end
-- a side quest in your log (one this rule offered, or any other of that kind you picked up): a stop for each objective
-- still open, where it costs least; and its hand-in when it is finished and the plan has no place for it.
-- A quest an item starts (ns.ITEM_QUESTS, offered by ItemQuests.lua) is fitted in the same way: no plan can count on
-- its drop either.
local sideMiss = {}
local function sideData(q) return (ns.SIDE_QUESTS and ns.SIDE_QUESTS[q]) or (ns.ITEM_QUESTS and ns.ITEM_QUESTS[q]) end
local function sideStops()
  local list = steps()
  local d = BeelineData
  if not ((ns.SIDE_QUESTS or ns.ITEM_QUESTS) and d and #list > 0 and Engine.current) or d.dungeon or d.special or d.branch then return false end
  local added = false
  local zoneMaps -- (lazy: a picked zone's maps, Stitch.ZoneMaps; false on your plan)
  local px, py, pinst = HBD:GetPlayerWorldPosition()
  -- (also the ones in your log from before the addon knew about them, picked up by hand)
  ns.char.side = ns.char.side or {}
  for _, t in ipairs({ ns.SIDE_QUESTS or {}, ns.ITEM_QUESTS or {} }) do
    for q in pairs(t) do if not ns.char.side[q] and State.OnQuest(q) then ns.char.side[q] = true end end
  end
  -- (collect the quests first, then walk them pausing in a route job: a quest picked up meanwhile is not added to
  -- the table being walked)
  local qs = {}; for q in pairs(ns.char.side) do qs[#qs + 1] = q end
  for _, q in ipairs(qs) do
    ns.MaybeYield()
    local sq = sideData(q)
    -- (what its stops say they are for: the item that started it, or a side quest you picked up)
    local _, itemName = next((sq and sq.it) or {})
    local forWhat = itemName and ("the quest your " .. itemName .. " started") or "the side quest you picked up"
    if not sq or State.IsCompleted(q) then ns.char.side[q] = nil
    elseif State.OnQuest(q) and not (ns.Nope(q)) then
      -- (a quest the plan has steps of its own for is the plan's)
      local has, planned = {}, false
      for _, s in ipairs(list) do if s.q == q then has[s.k .. ":" .. tostring(s.match or "")] = true; planned = planned or (s.k ~= "accept" and not s.side) end end
      if planned then -- nothing to add
      elseif State.QuestReady(q) then
        if sq.e and not has["turnin:"] and not (BeelineEnders and BeelineEnders[q]) then
          local step = { k = "turnin", q = q, name = sq.n, level = sq.l, npc = sq.e[1], m = sq.e[2], x = sq.e[3], y = sq.e[4], r = 6, inserted = true, side = true, note = "Added: you finished this one on the way." }
          -- (weighed like the plan's own finished quests: waiting for the cheapest spot can lose more XP than going now)
          local opts
          if tonumber(sq.l) and Engine.HandInNow then
            local now, lost, secs = Engine.HandInNow(step, tonumber(sq.l), Engine.InsertStop(step, px, py, pinst, { dry = true }))
            if now then opts = { at = now, why = string.format("worth going now: waiting would lose ~%d XP, ~%d min there and back", lost, math.floor(2 * secs / 60 + 0.5)) } end
          end
          if Engine.InsertStop(step, px, py, pinst, opts) then added = true end
        end
      else
        -- (each objective's log line by its place in the list, when the list is the whole log - QuestieDB's order is the
        -- game's: a client in another language has no words to match. On an English one the words overrule it)
        local whole = sq.o and not sq.u and #sq.o == #((State.Quest(q) or {}).objectives or {})
        for k, o in ipairs(sq.o or {}) do
          local open = Engine.ObjectiveFor({ q = q, match = o[2], o = whole and k or nil }, true)
          -- (no place last time: not asked again until the route changes, you move 60 yd or 30 s pass - otherwise every
          -- quest log event re-ran the whole search)
          local mk = q .. ":" .. o[2]
          local miss = sideMiss[mk]
          local recent = miss and miss.list == list and px and miss.x and (px - miss.x) ^ 2 + (py - miss.y) ^ 2 < 3600 and GetTime() - miss.t < 30
          if not has["obj:" .. o[2]] and not (open and open.finished) and not recent then
            local function stop(p)
              return { k = "obj", q = q, name = sq.n, level = sq.l, text = o[1] .. " " .. o[2], match = o[2], o = whole and k or nil, loot = o[1] == "Collect" or nil, m = p[1], x = p[2], y = p[3], r = 60, inserted = true, side = true,
                note = "For " .. forWhat .. ": here it costs least." }
            end
            -- (only while the quest is worth it: up to the last step the plan has you at most SIDE_LATE levels above it)
            local last -- (a plan without levels: anywhere)
            for j in ipairs(list) do local L = Engine.PlanLevel(j); if L then last = last or 0; if L <= sq.l + Engine.SIDE_LATE then last = j end end end
            -- (on a zone you picked, only on that zone's maps, like the quests you carry there (Stitch.Carried): a
            -- side objective in the next zone over must not lead you out. Back on your plan it is fitted again)
            if d.zoneRoute and zoneMaps == nil then zoneMaps = (ns.Stitch and ns.Stitch.ZoneMaps and ns.Stitch.ZoneMaps(d)) or false end
            local best, bestCost
            for k = 3, #o do
              if not zoneMaps or zoneMaps[o[k][1]] then
                local at, cost = Engine.InsertStop(stop(o[k]), px, py, pinst, { dry = true, maxCost = 2.5 * Engine.SIDE_OBJ_YD, maxIndex = last })
                if at and (not best or (cost or math.huge) < bestCost) then best, bestCost = o[k], cost or math.huge end
              end
            end
            -- (never a long way round: with no place close to the route yet, it waits - asked again as you go)
            if best and Engine.InsertStop(stop(best), px, py, pinst, { maxCost = 2.5 * Engine.SIDE_OBJ_YD, maxIndex = last, why = "a side quest in your log (" .. sq.n .. "): where it costs least" }) then
              added = true; sideMiss[mk] = nil
            else
              -- (said once per step list: it was retried, and logged, every 30 s or 60 yd)
              local told = miss and miss.told == list
              sideMiss[mk] = { list = list, x = px, y = py, t = GetTime(), told = list }
              if not told and ns.Why then ns.Why("side", sq.n .. ": no place on your route for " .. o[2] .. " yet") end
            end
          end
        end
      end
    end
  end
  return added
end

----------------------------------------------------------------------------------------------------------------
-- Any other quest in your log the route has no steps for: a follow-up your plan left out (Gyromast's Revenge, taken
-- at the hand-in of Gyromast's Retrieval - the plan's chain ends there), a quest you picked up yourself. Its stops come
-- from the game, as at level 60's "Finish what's left" (ClearLog.Stops): its objective lines by index, each placed by
-- the plan's data when it has a step of the quest, else by the game's own quest marker on your map (Spots.Marker), else
-- where the game routes you for it (C_QuestLog.GetNextWaypoint); its hand-in from the plan's hand-in spots
-- (BeelineEnders: then Inserts.lua adds it once finished, as for any quest), else the game's marker once it is finished.
-- Each stop is added where it costs least on your route, as a side quest's are (InsertStop, the same bound: never a long
-- way round), and from there it is a prize like any added stop: the solve does it now when its XP (the game's level for
-- it, Engine.QuestXP) beats the way there - right here it does, across the zone it waits for the plan to pass by.
-- Not: a quest the game tags for a group, a dungeon or a raid (GetQuestTagInfo), an elite quest of the card's own list
-- (Elite.lua asks), one you said you're not doing, a gray one that leads nowhere (Engine.GrayDrop), and not on a side
-- trip. Once per log change (FR_STATE) and after a login or a route change (Engine.PASSES, with the side quests).
----------------------------------------------------------------------------------------------------------------
Engine.LOG_TAG_SKIP = { [1] = true, [62] = true, [81] = true } -- the game's quest tags: Group, Raid, Dungeon
local logTag = {} -- [quest] = its tag ID (0: none), asked once a session
local logMemo = {} -- [quest] = { list, sig }: its stops fitted for this route and this much progress (nothing to do again)
local logMiss = {} -- [quest:kind:objective] = { list, x, y, t }: no place on the route last time (asked again as for side quests)
local function tagOf(q)
  local t = logTag[q]
  if t == nil then
    local ok, id = pcall(GetQuestTagInfo, q)
    if ok and type(id) == "table" then id = id.tagID end
    t = (ok and tonumber(id)) or 0
    logTag[q] = t
  end
  return t
end
local planQs = { list = nil, gen = -1, set = nil } -- the quests the route has steps of its own for (any kind)
local function routeQuests(list)
  if planQs.list ~= list or planQs.gen ~= (list._gen or 0) then
    local set = {}
    for _, s in ipairs(list) do if s.q and not s.logq then set[s.q] = true end end
    planQs.list, planQs.gen, planQs.set = list, list._gen or 0, set
  end
  return planQs.set
end
local function logStops()
  local list = steps()
  local d = BeelineData
  if not (d and #list > 0 and Engine.current and ns.ClearLog and ns.ClearLog.Stops) or d.dungeon or d.special or d.branch then return false end
  local set = State.LogSet and State.LogSet()
  if not set then return false end
  local onRoute = routeQuests(list)
  local me = UnitLevel and UnitLevel("player") or 1
  local px, py, pinst = HBD:GetPlayerWorldPosition()
  local pm = State.Position()
  local added = false
  local zoneMaps -- (lazy: on a zone you picked, only its maps - as a side quest's stops)
  local qs = {}
  for q in pairs(set) do
    if not onRoute[q] and not sideData(q) and not (ns.ELITE_QUESTS and ns.ELITE_QUESTS[q]) and not State.IsCompleted(q) and not ns.Nope(q)
      and not Engine.LOG_TAG_SKIP[tagOf(q)] and not (ns.ClearLog.Dungeon and ns.ClearLog.Dungeon(q)) then
      qs[#qs + 1] = q
    end
  end
  table.sort(qs) -- (one order every time: the stops go in the same way after a /reload)
  local levels = {} -- (the game's level for each: its log line)
  if #qs > 0 then
    local _, lv = State.LogRead() -- (as read once per log change, while the log is as it was read)
    if lv then for id, l in pairs(lv) do levels[id] = tonumber(l) end
    else for _, id, l in State.LogQuests() do levels[id] = tonumber(l) end end
  end
  local lastFor = {} -- [quest level] = the last step the plan has you at most SIDE_LATE levels above it (one walk per level)
  for _, q in ipairs(qs) do
    ns.MaybeYield()
    local ql = levels[q] or (ns.QuestLevel and ns.QuestLevel(q))
    local gray = type(ql) == "number" and Engine.GrayDrop and Engine.GrayDrop(q, me, ql) == true
    -- (its progress and your level: unchanged since its stops were all fitted on this route - nothing to look at, no
    -- walk over the route per log update)
    local Qs = State.Quest(q)
    local sig = me .. (State.QuestReady(q) and ":r" or ":")
    for _, o in ipairs((Qs and Qs.objectives) or {}) do sig = sig .. (o.finished and "1" or "0") end
    local memo = logMemo[q]
    if memo and memo.list == list and memo.sig == sig then gray = true end
    local allIn = true
    if not gray then
      local stops = ns.ClearLog.Stops(q, ns.ClearLog.Title(q)) -- (its name in your language: the game's, else our data's)
      local ready = State.QuestReady(q)
      -- (only while the quest is worth it: up to the last step the plan has you at most SIDE_LATE levels above it)
      local lastI = type(ql) == "number" and lastFor[ql] or nil
      if type(ql) == "number" and lastFor[ql] == nil then
        for j in ipairs(list) do local L = Engine.PlanLevel(j); if L then lastI = lastI or 0; if L <= ql + Engine.SIDE_LATE then lastI = j end end end
        lastFor[ql] = lastI or false
      end
      lastI = lastI or nil
      for _, s in ipairs(stops) do
        -- (a hand-in the plan's spots know: Inserts.lua adds it when the quest is finished, priced as any)
        local skip = (s.k == "turnin" and (not ready or (BeelineEnders and BeelineEnders[q]))) or (s.k == "obj" and ready)
        -- (a place the game gave for a stop the data has none for: the marker on your map first, Spots.Marker)
        if not skip and s.unknown and ns.Spots and ns.Spots.Marker and pm then
          local mx, my = ns.Spots.Marker(q, pm)
          if mx then s.m, s.x, s.y, s.unknown = pm, mx, my, nil end
        end
        if not skip and s.m and s.x and not s.unknown then
          if d.zoneRoute and zoneMaps == nil then zoneMaps = (ns.Stitch and ns.Stitch.ZoneMaps and ns.Stitch.ZoneMaps(d)) or false end
          local mk = q .. ":" .. s.k .. ":" .. tostring(s.o or "")
          local miss = logMiss[mk]
          local recent = miss and miss.list == list and px and miss.x and (px - miss.x) ^ 2 + (py - miss.y) ^ 2 < 3600 and GetTime() - miss.t < 30
          if recent then allIn = false end
          if not recent and not (zoneMaps and not zoneMaps[s.m]) then
            s.clearLog, s.inserted, s.side, s.logq, s.level = nil, true, true, true, ql
            s.note = s.k == "turnin" and "Added: you finished this one on the way." or "In your quest log, not in your plan: here it costs least."
            if s.k == "obj" then s.match = s.match or s.text end
            local why = "a quest in your log the plan has no steps for (" .. tostring(s.name) .. "): where it costs least"
            local ok = Engine.InsertStop(s, px, py, pinst, { maxCost = 2.5 * Engine.SIDE_OBJ_YD, maxIndex = lastI, why = why })
            -- (no place on the way - the plan leaves for good: now, when its XP pays for going there and back and the
            -- work at your pace (Engine.XpPerSec), as a finished quest's hand-in is weighed, Engine.HandInNow. Then the
            -- solve prices it against what comes next like any added stop)
            if not ok and s.m == pm and type(ql) == "number" and Engine.QuestXP and Engine.XpPerSec and ns.Travel and ns.Travel.Plan then
              local pmx, pmy = select(2, State.Position())
              local _, secs = ns.Travel.Plan({ m = pm, x = pmx, y = pmy }, { m = s.m, x = s.x, y = s.y }, { hearth = false })
              local work = (s.k == "obj" and (ns.Next and ns.Next.SERVICE and ns.Next.SERVICE.obj or 90)) or 10
              local xp = Engine.QuestXP(ql, me)
              if secs and xp > Engine.XpPerSec(me) * (2 * secs + work) then
                ok = Engine.InsertStop(s, px, py, pinst, { at = Engine.planned or Engine.current, why = string.format("%s: no place on the way, worth going now (~%d XP for ~%d min there and back)", tostring(s.name), xp, math.floor((2 * secs + work) / 60 + 0.5)) })
              end
            end
            if ok then
              added = true; logMiss[mk] = nil
            else
              allIn = false
              local told = miss and miss.told == list
              logMiss[mk] = { list = list, x = px, y = py, t = GetTime(), told = list }
              if not told and ns.Why then ns.Why("side", tostring(s.name) .. ": no place on your route for " .. tostring(s.text or s.k) .. " yet") end
            end
          end
        end
      end
      if allIn then logMemo[q] = { list = list, sig = sig } else logMemo[q] = nil end
    end
  end
  return added
end
Engine.LogStops = logStops
ns.On("FR_ROUTE_CHANGED", function() wipe(logMiss); wipe(logMemo) end)
ns.OnFreshSession(function() wipe(logMiss); wipe(logTag); wipe(logMemo) end)
Engine.SideStops = function() local a = sideStops(); local b = logStops(); return a or b end
ns.On("QUEST_ACCEPTED", function(a, b)
  local q = type(b) == "number" and b or a
  if q and sideData(q) and ns.char then ns.char.side = ns.char.side or {}; ns.char.side[q] = true end
end)
ns.On("FR_STATE", function() if Engine.SideStops() then Engine.Refresh() end end)
-- (and after a login or a route change: Engine.PASSES)
