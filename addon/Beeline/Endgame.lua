-- Level 60: one ranked plan. At 60 there is no leveling left; the card recommends one thing to do next, as it does
-- while leveling ("Run Scholomance"), and the Level 60 window lists every candidate best first (UI/Plan60.lua).
-- A candidate is one thing you could go and do:
--   run     - a dungeon run: its quests worth doing at 60, and the side trips its quests are part of (a key, an
--             attunement, a class chain)
--   key, attune, class, fun - a side trip's next step: a dungeon key, a raid attunement, a class chain (the epic mount
--             first), a fun reward (Hub.lua lists them; Fun only for a companion pet, a mount or mount speed, a toy or
--             real utility: SixtyRuns.lua's SIXTY_FUN - never a stat trinket)
--   finish  - the quests in your log worth finishing (ClearLog.lua)
-- DungeonJournal, when it is there (Ext/Journal.lua: optional, read live, never copied), gives the run sheets their
-- kill order. Without it, our data (QuestieDB), no kill order.
-- Each gets one score, the sum of plain parts (Endgame.W):
--   unlock  - each side trip it moves on: a key or attunement step W.key / W.attune, the epic mount's W.class (an older
--             class chain W.classOld), a pet, toy or trinket W.fun; a key that drops inside W.keyDrop
--   quests  - W.quest a quest worth doing at 60 (at most W.questCap); your log: W.logBase (loose ends first: quests you
--             already carry, worth finishing, before a new trip), W.log a quest, W.logGood a good reward
--   distance - minus W.far per 1000 yards (straight) to its next place, another continent CROSS_YD; at most W.farCap
-- Ties: by the candidate's key (deterministic). No time anywhere: counts, places and reasons in plain words.
-- Card commitment: the card's pick (ns.char.pick60) holds until it is done (a chain handed in, a run you went in and
-- came out of, a log cleared), it can't be done any more (gone from the list), or you ask for something else (Next)
-- or pick another one (Choose). A pick passed over this session (Next, a run done) comes back only when every other
-- one has been passed too.
-- Cost: nothing while you play. Worked out when the card or the window asks (once per change: a quest picked up,
-- handed in or dropped, a new zone - Endgame.Forget), never per frame.
local _, ns = ...
local Endgame = {}
ns.Endgame = Endgame
local HBD = LibStub and LibStub("HereBeDragons-2.0", true)

Endgame.W = { key = 30, attune = 30, class = 40, classOld = 15, fun = 12, keyDrop = 15,
  quest = 2, questCap = 16, log = 3, logGood = 4, logBase = 200, far = 1.5, farCap = 15 }
Endgame.CROSS_YD = 8000
Endgame.ICONS = 6       -- payout icons on a candidate at most
Endgame.FILTERS = {
  { key = "all", label = "All" }, { key = "key", label = "Keys" }, { key = "attune", label = "Attunements" },
  { key = "class", label = "Class" }, { key = "fun", label = "Fun" },
}
Endgame.SOURCE = { journal = "DungeonJournal" }

local function call(fn, ...) if type(fn) ~= "function" then return nil end local r = { pcall(fn, ...) }; if not r[1] then return nil end return unpack(r, 2) end
local function plural(n, one, many) return n .. " " .. (n == 1 and one or (many or (one .. "s"))) end
local function ids(str) local out = {}; for x in tostring(str or ""):gmatch("%d+") do out[#out + 1] = tonumber(x) end; return out end
local function done(q) return ns.State.IsCompleted(q) and true or false end
local function kindOf(r) return (ns.Dungeons and ns.Dungeons.Kind(r)) or (r.special and (r.group or "reward") or "dungeon") end
local function zoneOf(s) return s and (s.zone or (s.m and ns.Util.MapName(s.m))) or nil end
-- a quest's title in your language when the game knows it, else our data's
local function title(q, fallback) return ns.Util.QuestTitle(q, fallback) or (ns.ClearLog and ns.ClearLog.Title(q)) or ("quest " .. q) end

-- a side trip's short name: "Dreadsteed (warlock 60)" -> "Dreadsteed", "Skeleton Key (Scholomance)" -> "Skeleton Key"
-- (our data's names; the trip's tag says what it is)
function Endgame.Short(r)
  local n = (ns.Dungeons and ns.Dungeons.DisplayName(r)) or r.dungeonName or r.title or "?"
  local s = n:gsub("%s*%b()%s*$", "")
  return s ~= "" and s or n
end
-- the dungeon a key trip opens: the part in brackets of its name, when it names one of the plan's dungeons
-- ("Seal of Ascension (Upper Blackrock Spire key)" opens Blackrock Spire)
function Endgame.KeyFor(r, dname)
  local inside = tostring(r.dungeonName or ""):match("%((.-)%)%s*$")
  return inside ~= nil and dname ~= nil and inside:find(dname, 1, true) ~= nil
end

----------------------------------------------------------------------------------------------------------------
-- where: a trip's next place, and how far it is
----------------------------------------------------------------------------------------------------------------
-- the trip's next step with a place on the map (its first quest step not done; with none, its run step): the step
local function nextStep(r, only)
  local run
  for _, s in ipairs(ns.Steps(r)) do
    local q = s.q
    if q and q > 0 and (not only or only[q]) and (s.k == "accept" or s.k == "obj" or s.k == "turnin") and not done(q) and s.m then return s end
    if not run and ns.Engine.RunDungeon and ns.Engine.RunDungeon(s) and s.m then run = s end
  end
  return run
end
Endgame.NextStep = nextStep
-- where you are (world coordinates), or nil
function Endgame.Here()
  if not HBD then return nil end
  local x, y, inst = HBD:GetPlayerWorldPosition()
  return x and { x, y, inst } or nil
end
-- yards from you (nil: where you are or where it is unknown - no penalty)
local function yardsTo(s, at)
  local w = s and ns.Util.WPos(s)
  if not (w and at) then return nil end
  if w[3] ~= at[3] then return Endgame.CROSS_YD end
  return math.sqrt((w[1] - at[1]) ^ 2 + (w[2] - at[2]) ^ 2)
end

----------------------------------------------------------------------------------------------------------------
-- who stands inside a dungeon
----------------------------------------------------------------------------------------------------------------
-- dungeon r's bosses, unpacked once a change: { { npc, name, boss, quests = { [q] = true }, order }, ordered = true
-- when in kill order }. With DungeonJournal (Ext/Journal.lua): its bosses in its order (order = their place), each with
-- our data's quests for that creature; then the other creatures of ours in there (no order). Without it: our data
-- (SixtyRuns.lua), no kill order.
local bossCache = {}
function Endgame.Bosses(dname)
  local b = bossCache[dname or ""]
  if b then return b end
  b = {}
  local ours = (ns.SIXTY_BOSSES or {})[dname or ""] or {}
  local J = ns.Journal and ns.Journal.Dungeon(dname)
  local used = {}
  if J then
    local byNpc = {}
    for _, e in ipairs(ours) do if e.npc then byNpc[e.npc] = e end end
    for _, jb in ipairs(J.bosses) do
      local e = jb.npc and byNpc[jb.npc]
      local qs = {}
      if e then
        used[e] = true
        for _, q in ipairs(ids(e.quests)) do qs[q] = true end
      end
      b[#b + 1] = { npc = jb.npc, name = jb.name, boss = true, quests = qs, order = jb.order }
    end
    b.ordered, b.source = true, Endgame.SOURCE.journal
  end
  for _, e in ipairs(ours) do
    if not used[e] then
      local qs = {}
      for _, q in ipairs(ids(e.quests)) do qs[q] = true end
      b[#b + 1] = { npc = e.npc, name = e.name, boss = e.boss and true or false, quests = qs }
    end
  end
  bossCache[dname or ""] = b
  return b
end

----------------------------------------------------------------------------------------------------------------
-- the candidates
----------------------------------------------------------------------------------------------------------------
local UNLOCK = { key = "key", attune = "attune", class = "class", reward = "fun" }
Endgame.KIND_WHY = { key = "a dungeon key", attune = "a raid attunement", class = "a class quest", fun = "something fun" }
-- a side trip's unlock value and its words: "Dreadsteed step" (why: "your epic mount")
local function unlockOf(sp)
  local k = UNLOCK[kindOf(sp)] or "fun"
  local W = Endgame.W
  local pts = (k == "class" and not sp.sixty) and W.classOld or W[k]
  -- (why, in words: the trip's tag - "warlock epic mount", "Scholomance key"; a tag that is just its name says what kind)
  local name = (ns.Dungeons and ns.Dungeons.DisplayName(sp)) or sp.dungeonName or ""
  local why = sp.tag
  if not why or why == name or why == Endgame.Short(sp) then why = Endgame.KIND_WHY[k] or Endgame.Short(sp) end
  -- (the payoff's words short: "Molten Core step" for "Molten Core attunement" - the "?" says it in full)
  local short = Endgame.Short(sp):gsub(" attunement$", "")
  return { kind = k, tag = k, pts = pts, text = short .. " step", why = why, route = sp }
end
-- the fun a reward trip pays out (SixtyRuns.lua's SIXTY_FUN: a companion pet, a mount or mount speed, a toy, real
-- utility - from the item's own facts, never its words): every one of its quests' rewards that is fun, in its order
local function funItems(r)
  local out, seen = {}, {}
  for _, s in ipairs(ns.Steps(r)) do
    if s.q and s.k == "turnin" and not seen[s.q] then
      seen[s.q] = true
      for _, id in ipairs(ids((ns.SIXTY_CHAIN_ITEMS or {})[s.q])) do if (ns.SIXTY_FUN or {})[id] then out[#out + 1] = { id = id, kind = "reward" } end end
    end
  end
  return out
end
-- the items a side trip pays out (SixtyRuns.lua: its quests' rewards), last quest first
local function chainItems(r)
  local out, seen = {}, {}
  local qs = {}
  for _, s in ipairs(ns.Steps(r)) do if s.q and s.k == "turnin" and not seen[s.q] then seen[s.q] = true; qs[#qs + 1] = s.q end end
  for k = #qs, 1, -1 do
    for _, id in ipairs(ids((ns.SIXTY_CHAIN_ITEMS or {})[qs[k]])) do out[#out + 1] = { id = id, kind = "chain" } end
    if #out > 0 then break end
  end
  return out
end
local function finishParts(c)
  local parts = c.parts
  table.sort(parts, function(a, b) if a.pts ~= b.pts then return a.pts > b.pts end return a.text < b.text end)
  local s = 0
  for _, p in ipairs(parts) do s = s + p.pts end
  c.score = math.floor(s * 10 + 0.5) / 10
  -- the strongest reason (the row's one line) and up to three payoffs (the card's sub-line)
  c.pay = {}
  for _, p in ipairs(parts) do
    if p.pts > 0 and p.kind ~= "dist" and p.kind ~= "log" then
      if not c.reason then c.reason = ((p.why or p.text):gsub("^%l", string.upper)) end
      if #c.pay < 3 then c.pay[#c.pay + 1] = p.text end
    end
  end
  c.tags = c.tags or {}
  for _, p in ipairs(parts) do if p.tag and p.pts > 0 then c.tags[p.tag] = true end end
  return c
end
local function distPart(c, s, at)
  local yd = yardsTo(s, at)
  if not yd then return end
  local pts = -math.min(Endgame.W.farCap, Endgame.W.far * yd / 1000)
  if pts > -0.5 then return end
  local zone = zoneOf(s)
  c.parts[#c.parts + 1] = { kind = "dist", pts = pts, text = yd >= Endgame.CROSS_YD and ("another continent" .. (zone and (": " .. zone) or "")) or ("far: " .. (zone or "away")),
    why = "far away" }
end
-- a dungeon run (a dungeon trip r)
local function runCandidate(r, others, at)
  local H = ns.Hub
  local dname = r.dungeonName
  local c = { key = "run:" .. r.id, kind = "run", route = r, name = (ns.Dungeons and ns.Dungeons.DisplayName(r)) or dname or r.title, parts = {}, items = {}, tags = {}, chains = {} }
  c.short = c.name
  local extra = {}
  local qs = ns.QuestIds(r)
  -- the side trips it moves on
  for _, sp in ipairs(H.PartOf(r, others)) do
    local u = unlockOf(sp)
    -- (a reward trip moves on only for its fun: none, not a payoff)
    local fun = u.kind == "fun" and funItems(sp) or nil
    if not fun or #fun > 0 then
      c.parts[#c.parts + 1] = u
      c.chains[#c.chains + 1] = sp
      for q in pairs(ns.QuestIds(sp)) do if qs[q] then extra[q] = true end end
      for _, it in ipairs(fun or chainItems(sp)) do c.items[#c.items + 1] = it end
    end
  end

  -- a key that drops in there (only in a dungeon worth a run at 60)
  local endgame = (tonumber(r.questLevel) or 0) >= H.DUNGEON_LEVEL
  for _, k in ipairs(endgame and (ns.SIXTY_KEYS or {})[dname or ""] or {}) do
    c.parts[#c.parts + 1] = { kind = "unlock", tag = "key", pts = Endgame.W.keyDrop, text = H.ItemName(k.item, k.name), why = H.ItemName(k.item, k.name) .. " drops here" }
    c.items[#c.items + 1] = { id = k.item, kind = "key" }
  end
  -- a reward worth a trip (a pet, a trinket) from one of its quests
  for _, rw in ipairs(ns.SIXTY_REWARDS or {}) do
    if qs[rw.q] and not done(rw.q) and (ns.SIXTY_FUN or {})[rw.item] then
      extra[rw.q] = true
      local n = H.ItemName(rw.item, rw.name)
      c.parts[#c.parts + 1] = { kind = "unlock", tag = "fun", pts = Endgame.W.fun, text = n, why = n .. " (" .. rw.why .. ")" }
      c.items[#c.items + 1] = { id = rw.item, kind = "reward" }
    end
  end
  -- its quests worth doing at 60
  local worth = H.WorthAt60(r, extra)
  c.worth = worth
  local left = 0
  for q in pairs(worth) do if q > 0 and not done(q) then left = left + 1 end end
  c.left = left
  if left > 0 then
    c.parts[#c.parts + 1] = { kind = "quests", pts = math.min(Endgame.W.questCap, Endgame.W.quest * left), text = plural(left, "quest") .. " worth doing", why = plural(left, "quest") .. " worth doing" }
  end
  local any = false
  for _, p in ipairs(c.parts) do if p.pts > 0 then any = true end end
  if not any then return nil end
  c.step = nextStep(r, worth)
  c.place = zoneOf(c.step)
  distPart(c, c.step, at)
  c.headline = "Run " .. c.name
  return finishParts(c)
end

-- a side trip's next step (a key, an attunement, a class chain, a reward chain)
local function chainCandidate(r, at)
  local k = UNLOCK[kindOf(r)] or "fun"
  local c = { key = "chain:" .. r.id, kind = k, route = r, name = (ns.Dungeons and ns.Dungeons.DisplayName(r)) or r.dungeonName or r.title, parts = {}, items = {}, tags = {} }
  c.short = Endgame.Short(r)
  local u = unlockOf(r)
  u.text = k == "fun" and c.short or u.text
  c.parts[#c.parts + 1] = u
  -- (a reward trip is Fun only for a pet, a mount, a toy or real utility - and shows only those; a stat trinket or
  -- low-level gear is gear, behind the gear gate)
  if k == "fun" then
    local fun = funItems(r)
    if #fun == 0 then return nil end
    for _, it in ipairs(fun) do c.items[#c.items + 1] = it end
  else
    for _, it in ipairs(chainItems(r)) do c.items[#c.items + 1] = it end
  end
  c.track = Endgame.Track(r)
  c.step = c.track.cur and c.track.cur.step or nextStep(r)
  c.place = zoneOf(c.step)
  distPart(c, c.step, at)
  local verb = (c.track.at or 1) > 1 and "Continue " or "Start "
  -- (the headline is the action; where it is goes on the line under it: "Continue Dreadsteed" over "Burning Steppes")
  c.headline = verb .. c.short
  c.where = c.place
  return finishParts(c)
end

-- the quests in your log worth finishing
local function finishCandidate(at)
  local CL = ns.ClearLog
  if not CL then return nil end
  local b = CL.Build()
  local n = #b.route
  if n == 0 then return nil end
  local c = { key = "finish", kind = "finish", name = "Finish what's left", parts = {}, items = {}, tags = {} }
  local good, seen = {}, {}
  -- (what they pay: rep, an attunement - not gear, and not gold: no gold at 60, a quest's money is no reason to go)
  for _, it in ipairs(b.route) do for _, g in ipairs(it.good or {}) do if not seen[g] and g ~= "an upgrade" and g ~= "gold" then seen[g] = true; good[#good + 1] = g end end end
  c.parts[#c.parts + 1] = { kind = "log", pts = Endgame.W.logBase, text = "in your log", why = "already in your log: loose ends first" }
  c.parts[#c.parts + 1] = { kind = "quests", pts = Endgame.W.log * n, text = plural(n, "quest"), why = plural(n, "quest") .. " worth finishing" }
  for _, g in ipairs(good) do
    c.parts[#c.parts + 1] = { kind = "reward", pts = Endgame.W.logGood, text = g, why = g .. " from your log" }
  end
  local first = b.route[1]
  local zone = b.zones[1] and b.zones[1].name
  c.place = zone
  if first and first.w and at then
    local yd = (first.w[3] ~= at[3]) and Endgame.CROSS_YD or math.sqrt((first.w[1] - at[1]) ^ 2 + (first.w[2] - at[2]) ^ 2)
    local pts = -math.min(Endgame.W.farCap, Endgame.W.far * yd / 1000)
    if pts <= -0.5 then c.parts[#c.parts + 1] = { kind = "dist", pts = pts, text = "far: " .. (zone or "away"), why = "far away" } end
  end
  -- (the headline is the action; where you start goes on the line under it: "Finish 25 quests" over "Winterspring first")
  c.headline = "Finish " .. plural(n, "quest")
  c.where = zone and (#b.zones == 1 and ("in " .. zone) or (zone .. " first")) or nil
  c.zones = #b.zones
  finishParts(c)
  -- (under "Finish 2 quests", after where: not the count again - what they pay, and how many are ready to hand in)
  local ready = 0
  for _, it in ipairs(b.route) do if it.ready then ready = ready + 1 end end
  c.pay = {}
  for k = 1, math.min(2, #good) do c.pay[k] = good[k] end
  if ready > 0 then c.pay[#c.pay + 1] = ready .. " ready to hand in" end
  return c
end

local gen = 0
function Endgame.Forget() gen = gen + 1; bossCache = {} end
for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "ZONE_CHANGED_NEW_AREA", "FR_ROUTE_CHANGED", "PLAYER_LEVEL_UP" }) do
  ns.On(e, Endgame.Forget)
end

local memo, memoGen, memoHub, memoRoutes, memoLog
-- every candidate for you, best first -> { cand, ... }
function Endgame.Ranked()
  local H = ns.Hub
  local logSig = ns.ClearLog and ns.ClearLog.Sig() or ""
  if memo and memoGen == gen and memoHub == H.Gen() and memoRoutes == ns.Routes() and memoLog == logSig then return memo end
  local at = Endgame.Here()
  local out = {}
  local specials, dungeons = {}, {}
  for _, r in ipairs(ns.DungeonRoutes()) do
    if H.Shown(r) then if r.special then specials[#specials + 1] = r else dungeons[#dungeons + 1] = r end end
  end
  local others = H.Others(specials)
  for _, r in ipairs(others) do
    local k = kindOf(r)
    local left = false
    for q in pairs(ns.QuestIds(r)) do if q > 0 and not done(q) then left = true; break end end
    if left then out[#out + 1] = chainCandidate(r, at) end
  end
  -- (the reward trips made for 60 are in others; an XP reward is not shown at 60: Hub.Shown)
  for _, r in ipairs(dungeons) do local c = runCandidate(r, others, at); if c then out[#out + 1] = c end end
  local fin = finishCandidate(at)
  if fin then out[#out + 1] = fin end
  table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.key < b.key end)
  for i, c in ipairs(out) do c.rank = i end
  memo, memoGen, memoHub, memoRoutes, memoLog = out, gen, H.Gen(), ns.Routes(), logSig
  return out
end
-- the candidates a filter chip shows (all: every one)
function Endgame.Filter(key, list)
  list = list or Endgame.Ranked()
  if not key or key == "all" then return list end
  local out = {}
  for _, c in ipairs(list) do if c.tags[key] then out[#out + 1] = c end end
  return out
end
-- the strongest reason of a kind (a filter chip's: key, attune, class, fun), else the strongest of all
function Endgame.ReasonFor(c, tag)
  if tag and tag ~= "all" then
    for _, p in ipairs(c.parts) do if p.tag == tag and p.pts > 0 then return ((p.why or p.text):gsub("^%l", string.upper)) end end
  end
  return c.reason
end
function Endgame.Find(key)
  for _, c in ipairs(Endgame.Ranked()) do if c.key == key then return c end end
end

----------------------------------------------------------------------------------------------------------------
-- the card's pick, and its commitment
----------------------------------------------------------------------------------------------------------------
local passed = {} -- (this session: picks you asked to pass over, runs you've done)
function Endgame.Passed() return passed end
local function store() return ns.char end
-- the pick the card shows: the one held, else the best not passed over (all passed: the best again)
function Endgame.Pick()
  local c = store()
  if not c then return nil end
  local list = Endgame.Ranked()
  local p = c.pick60
  if p and not p.done then
    for _, cand in ipairs(list) do if cand.key == p.key then return cand end end
  end
  if p then
    -- (done or impossible: gone - a run done is passed over this session)
    if p.done then passed[p.key] = true end
    c.pick60 = nil
  end
  for _, cand in ipairs(list) do if not passed[cand.key] then c.pick60 = { key = cand.key }; return cand end end
  if list[1] then
    wipe(passed)
    c.pick60 = { key = list[1].key }
    return list[1]
  end
end
local function changed() ns.Fire("FR_ENDGAME"); if ns.Card and ns.Card.Update then ns.Card.Update() end end
-- "Something else": the next-best pick, the one shown passed over
function Endgame.Next()
  local cur = Endgame.Pick()
  if cur then passed[cur.key] = true end
  if ns.char then ns.char.pick60 = nil end
  Endgame.Pick()
  changed()
end
-- a pick you chose (the window's Go, a row): held from now on
function Endgame.Choose(key)
  if not (ns.char and key) then return end
  ns.char.pick60 = { key = key }
  passed[key] = nil
  changed()
end
-- Go: the pick's trip (the side trips' machinery), your log's quests, held as the pick
function Endgame.Go(c)
  if not c then return end
  if ns.char then ns.char.pick60 = { key = c.key } end
  if c.kind == "finish" then ns.ClearLog.Start()
  elseif c.route then ns.EnterDungeonRoute(c.route.id) end
  ns.Fire("FR_ENDGAME")
end
-- a run you picked is done once you've been in its dungeon and come out
ns.On("FR_DUNGEON", function()
  local p = ns.char and ns.char.pick60
  if not (p and p.key and p.key:sub(1, 4) == "run:") then return end
  local name = ns.Dungeon and ns.Dungeon.Here()
  local c = Endgame.Find(p.key)
  local dname = c and c.route and c.route.dungeonName
  if name and dname and ns.Engine.SamePlace and ns.Engine.SamePlace(dname, name) then p.inside = true
  elseif not name and p.inside then p.done = true end
end)
function Endgame.ResetSession() wipe(passed) end -- (tests)

----------------------------------------------------------------------------------------------------------------
-- step tracks: an attunement's or a class chain's quests as dots, the current one named and where it is
----------------------------------------------------------------------------------------------------------------
-- -> { steps = { { q, name, done, cur, step (where it is next), zone } }, at (the current's place in it), cur, total, ndone }
function Endgame.Track(r)
  local order, by = {}, {}
  for _, s in ipairs(ns.Steps(r)) do
    local q = s.q
    if q and q > 0 and (s.k == "accept" or s.k == "obj" or s.k == "turnin") then
      local e = by[q]
      if not e then e = { q = q, name = s.name, steps = {} }; by[q] = e; order[#order + 1] = e end
      e.steps[#e.steps + 1] = s
    end
  end
  local out = { steps = {}, total = #order, ndone = 0 }
  for i, e in ipairs(order) do
    local first = e.steps[1]
    local t = { q = e.q, name = title(e.q, e.name), done = done(e.q), zone = (ns.Engine.InsideOf and ns.Engine.InsideOf(first)) or zoneOf(first) }
    if t.done then out.ndone = out.ndone + 1
    elseif not out.cur then
      -- (where it is next: its hand-in when ready, its objective while in your log, else where it's picked up)
      local want = ns.State.QuestReady(e.q) and "turnin" or (ns.State.OnQuest(e.q) and "obj") or "accept"
      local pick
      for _, s in ipairs(e.steps) do if s.k == want then pick = s; break end end
      pick = pick or e.steps[1]
      t.cur, t.step = true, pick
      t.zone = (ns.Engine.InsideOf and ns.Engine.InsideOf(pick)) or zoneOf(pick)
      out.cur, out.at = t, i
    end
    out.steps[#out.steps + 1] = t
  end
  return out
end

----------------------------------------------------------------------------------------------------------------
-- the run sheet: a dungeon run's before, inside (by boss) and after
----------------------------------------------------------------------------------------------------------------
-- an NPC's name in your language when the game has it (its unit tooltip), else our data's English one
local npcNames = {}
function Endgame.NpcName(npc, fallback)
  if not npc then return fallback end
  local n = npcNames[npc]
  if n ~= nil then return n or fallback end
  local tip = C_TooltipInfo and C_TooltipInfo.GetHyperlink and call(C_TooltipInfo.GetHyperlink, "unit:Creature-0-0-0-0-" .. npc .. "-0000000000")
  local line = type(tip) == "table" and tip.lines and tip.lines[1]
  n = type(line) == "table" and type(line.leftText) == "string" and line.leftText ~= "" and line.leftText or nil
  npcNames[npc] = n or false
  return n or fallback
end
-- steps grouped by place: { { zone, npcs = { { npc, rows = { { k, q, name, text } } } } } } - a zone once, in the order the
-- trip first goes there; in it each NPC once (an objective out in the open: npc ""), one row per quest and kind
local function grouped(list)
  local out, byZone, seen = {}, {}, {}
  for _, s in ipairs(list) do
    local key = s.k .. ":" .. s.q
    if not seen[key] then
      seen[key] = true
      local zone, npc = zoneOf(s) or "", s.npc or ""
      local z = byZone[zone]
      if not z then z = { zone = zone, npcs = {}, by = {} }; byZone[zone] = z; out[#out + 1] = z end
      local n = z.by[npc]
      if not n then n = { npc = npc, rows = {} }; z.by[npc] = n; z.npcs[#z.npcs + 1] = n end
      n.rows[#n.rows + 1] = { k = s.k, q = s.q, name = title(s.q, s.name), text = s.k == "obj" and s.text or nil }
    end
  end
  for _, z in ipairs(out) do z.by = nil end
  return out
end
-- a quest's lead-ins still to do, on this trip or anywhere else (the plan's BeelineUnlocks, the quest data's QUEST_PRE),
-- all the way back: a dungeon set's quest behind another dungeon's chain is a long chain however little of it is here
local function preOf(q)
  local out = {}
  for _, p in ipairs((ns.Engine.PrereqsOf and ns.Engine.PrereqsOf(q)) or {}) do out[#out + 1] = p end
  local P = ns.QUEST_PRE and ns.QUEST_PRE[q]
  if P then
    for _, p in ipairs(P.g or {}) do out[#out + 1] = p end
    for _, p in ipairs(P.s or {}) do out[#out + 1] = p end
  end
  return out
end
local function leadIns(q, inTrip, set, depth)
  set, depth = set or {}, depth or 0
  if depth > 25 then return set end
  for _, p in ipairs(preOf(q)) do
    if not done(p) and not set[p] then set[p] = true; leadIns(p, inTrip, set, depth + 1) end
  end
  return set
end
local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end
-- the run sheet's focus: a quest done in this dungeon with at most this many lead-ins still to do is the run's own (its
-- pick-ups and hand-ins on the sheet); one with more is a longer chain that only touches the dungeon (one line, folded)
Endgame.SHORT_LEADINS = 1
-- -> { name, needs = { { name, route, cur, items } } (keys you don't have yet),
--      before = groups (the run's own quests: their pick-ups, lead-ins and outside work), after = groups (their hand-ins),
--      chains = { { q, name, n (quests left in it), cur = { name, zone } } } (the longer chains, folded),
--      inside = { bosses = { { npc, name, boss, quests = { {q, name, step} } } }, rest = { quests } },
--      ordered (true: in kill order, from DungeonJournal; false: our data has none), source (who gave the order) }
-- Inside: in kill order when DungeonJournal gives it, else bosses first, then the other creatures in there ("also in
-- there"); one with nothing for you isn't listed.
function Endgame.RunSheet(c)
  local r = c.route
  local worth = c.worth or ns.Hub.WorthAt60(r)
  local B = Endgame.Bosses(r.dungeonName)
  local out = { name = c.name, before = {}, after = {}, needs = {}, chains = {}, inside = { bosses = {}, rest = { quests = {} } }, ordered = B.ordered and true or false, source = B.source }
  -- the keys it needs that you haven't got yet (the plan's key trips naming this dungeon, not done)
  for _, sp in ipairs(ns.DungeonRoutes()) do
    if sp.special and kindOf(sp) == "key" and Endgame.KeyFor(sp, r.dungeonName) then
      local tr = Endgame.Track(sp)
      local its = chainItems(sp)
      -- (the key itself in your bags or bank: not needed first - the game's count)
      local mine = its[1] and (tonumber(call(GetItemCount, its[1].id, true)) or 0) > 0
      if tr.cur and not mine then out.needs[#out.needs + 1] = { name = Endgame.Short(sp), route = sp, cur = tr.cur, items = its } end
    end
  end
  local list = ns.Steps(r)
  local inTrip = ns.QuestIds(r)
  local firstRun
  for i, s in ipairs(list) do if ns.Engine.RunDungeon(s) then firstRun = i; break end end
  -- the quests with work in there: the run's own (few lead-ins) or a longer chain
  local inside = {}
  for _, s in ipairs(list) do
    local q = s.q
    if q and q > 0 and worth[q] and not done(q) and s.k == "obj" and ns.Engine.InsideOf(s) and not inside[q] then inside[q] = s end
  end
  -- (by name: the dungeon set's quests come once for each class - one of them long makes all of them a chain)
  local lead, long = {}, {}
  for q, s in pairs(inside) do
    lead[q] = leadIns(q, inTrip)
    if count(lead[q]) > Endgame.SHORT_LEADINS then long[title(q, s.name)] = true end
  end
  -- (a step of a side trip this run moves on - the Dreadsteed's in Scholomance: shown at its boss as the payoff it is,
  -- its long way there not listed)
  local payoff = {}
  for _, sp in ipairs(c.chains or {}) do for q in pairs(ns.QuestIds(sp)) do payoff[q] = Endgame.Short(sp) end end
  local own, shown, chainNames = {}, {}, {}
  for q, s in pairs(inside) do
    local name = title(q, s.name)
    if not long[name] then
      own[q], shown[q] = true, true
      for p in pairs(lead[q]) do if inTrip[p] then own[p] = true end end
    elseif payoff[q] then shown[q] = payoff[q]
    else
      if not chainNames[name] then
        chainNames[name] = true
        -- (where it goes on: its first step not done)
        local first
        for _, t in ipairs(list) do if t.q and (lead[q][t.q] or t.q == q) and not done(t.q) and t.m and (t.k == "accept" or t.k == "turnin" or t.k == "obj") then first = t; break end end
        out.chains[#out.chains + 1] = { q = q, name = name, n = count(lead[q]) + 1, cur = first and { name = title(first.q, first.name), zone = zoneOf(first) } or nil }
      end
    end
  end
  table.sort(out.chains, function(a, b) if a.n ~= b.n then return a.n < b.n end return a.name < b.name end)
  local pre, post = {}, {}
  for i, s in ipairs(list) do
    local q = s.q
    if q and q > 0 and own[q] and not done(q) and not (s.k == "obj" and ns.Engine.InsideOf(s)) then
      if firstRun and i > firstRun and s.k == "turnin" and inside[q] then post[#post + 1] = s
      elseif (s.k == "accept" and not ns.State.OnQuest(q)) or (s.k ~= "accept" and (not firstRun or i < firstRun)) then pre[#pre + 1] = s end
    end
  end
  out.before, out.after = grouped(pre), grouped(post)
  -- inside, by boss: the run's own quests there
  local placed = {}
  for _, b in ipairs(B) do
    local e = { npc = b.npc, name = Endgame.NpcName(b.npc, b.name), boss = b.boss, quests = {}, order = b.order }
    local named = {}
    for q, s in pairs(inside) do
      if b.quests[q] and shown[q] then
        placed[q] = true
        local n = title(q, s.name)
        if not named[n] then named[n] = true; e.quests[#e.quests + 1] = { q = q, name = n, step = type(shown[q]) == "string" and shown[q] or nil } end
      end
    end
    if #e.quests > 0 then
      table.sort(e.quests, function(a, x) return a.q < x.q end)
      out.inside.bosses[#out.inside.bosses + 1] = e
    end
  end
  -- (bosses first, then the others in there; each by how much it has for you)
  local function rank(e) return e.boss and 1 or 2 end
  -- (in kill order, when we know it: the bosses in it first, in its order; the others after, as without it)
  table.sort(out.inside.bosses, function(a, b)
    if (a.order ~= nil) ~= (b.order ~= nil) then return a.order ~= nil end
    if a.order and b.order then return a.order < b.order end
    local ra, rb = rank(a), rank(b)
    if ra ~= rb then return ra < rb end
    local na, nb = #a.quests, #b.quests
    if na ~= nb then return na > nb end
    return (a.npc or 0) < (b.npc or 0)
  end)
  for _, e in ipairs(out.inside.bosses) do e.rank = rank(e) end
  for q, s in pairs(inside) do if shown[q] and not placed[q] then out.inside.rest.quests[#out.inside.rest.quests + 1] = { q = q, name = title(q, s.name) } end end
  table.sort(out.inside.rest.quests, function(a, b) return a.q < b.q end)
  return out
end

----------------------------------------------------------------------------------------------------------------
-- the "?": why this one, in plain words, and how the plan ranks
----------------------------------------------------------------------------------------------------------------
local function signed(p) local n = math.floor(math.abs(p) + 0.5); return (p < 0 and "-" or "+") .. n end
-- the other addon a candidate's facts came from: "Kill order from DungeonJournal."
function Endgame.Sources(c)
  local out = {}
  if c.kind == "run" and c.route then
    local B = Endgame.Bosses(c.route.dungeonName)
    if B.source then out[#out + 1] = "Kill order from " .. B.source .. "." end
  end
  return out
end
Endgame.HOW = "How it's ranked: unlocks (a key, attunement or class step, a fun reward) + quests worth doing - distance. The card keeps its pick until it's done, can't be done, or you ask for something else."
-- -> { { text, color key } } (a Style.C token: "good", "bad", "sub", "dim")
function Endgame.Explain(c)

  local L = {}
  if not c then return { { "Nothing left worth a trip: every key, attunement and chain in your plan is done.", "sub" } } end
  for _, p in ipairs(c.parts) do
    L[#L + 1] = { signed(p.pts) .. "  " .. (p.why or p.text), p.pts < 0 and "bad" or "good" }
  end
  L[#L + 1] = { "= " .. math.floor(c.score + 0.5), "text" }
  if c.detail then L[#L + 1] = { c.detail, "sub" } end
  -- (where the facts came from: the other addon that gave them)
  for _, s in ipairs(Endgame.Sources(c)) do L[#L + 1] = { s, "dim" } end
  L[#L + 1] = { Endgame.HOW, "dim" }

  return L
end
