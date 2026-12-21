-- Elite quests: optional extras, never plan steps. "Add the elite quests at this point but have them be optional - if
-- you pick it up and end up nearby or on the way, suggest on the card to find a group, or drop it / skip it; it would be
-- better to end Hyjal with extra quests in the log than to run dry." The quests are ns.ELITE_QUESTS (EliteQuests.lua,
-- tools/gen-elite-quests.js: every objective mob an elite, or loot in an elite camp (tools/lib/elite-camp.js), any level,
-- not in a dungeon - from level 54 only until 3.22.2, so the card added Forced Disarmament and Death to the Dragonmaw,
-- level-30 elite camps, to a level-29 rogue's route as quests in the log the plan had no steps for).
--   - a pick-up is offered only while the quest is takeable and not gray to you (Engine.GrayAt), and never under quest
--     difficulty Easier (Engine.EasierOn: a soloing player); one you hold is still asked about there, so Skip can drop it.
--   - a plan step of one is done for the plan (Engine statusRaw, Elite.OffPlan): not in your log, or in it and not kept;
--   - near you (Elite.NEAR_YD of its giver as you pass, of its work or hand-in when you hold it) the card asks: headline
--     "Elite: <quest>", sub-line "Group quest - do it?", buttons Yes and Skip.
--   - the optional reputation quests of a zone script ride the same list (e[17]: the reputation's name; Mount Hyjal's
--     Barkskin Burrow, the user 2026-12-01: "the burrow ones since that's a rep grind that we should flag as optional"):
--     "Barkskin Burrow: <quest>", "Reputation quest - do it?"; one below the standing it needs isn't offered (Avail).
--   - Yes (Elite.Yes): kept (ns.char.eliteKeep). Its real stops join your route where they cost least (Engine.InsertStop,
--     as a finished quest's hand-in does): the pick-up at its giver unless it is in your log, each objective not yet done
--     at its spot, then the hand-in. From then on they are steps like any other (card, list, pins, arrow). A plan with
--     the quest's own steps gets those back instead. Fitted again after a login or a route change (Engine.PASSES).
--   - Skip (Elite.Skip): off until your next level; held, a popup asks to drop it from the log too.
--   - only on your plan's own path and a zone route: a dungeon trip, an attunement, a special (class quest, pet, key)
--     and a branch keep their elite quests as their own steps, and a quest of one of your plan's trips is the trip's
--     (never offered on your path).
--   - the Hyjal switch's XP never counts them (ns.Ready.XpFrom).
local _, ns = ...
local Elite = {}
ns.Elite = Elite
Elite.NEAR_YD = 250   -- yards: its giver, work or hand-in this close is "near you / on your way"
local HBD = LibStub and LibStub("HereBeDragons-2.0", true)

local function level() return (UnitLevel and UnitLevel("player")) or 1 end
local function store(k) local c = ns.char; if not c then return {} end c[k] = c[k] or {}; return c[k] end
function Elite.Is(q) return q ~= nil and ns.ELITE_QUESTS ~= nil and ns.ELITE_QUESTS[q] ~= nil end
-- (kept: you said Yes - or "Find a group" before, the same flag)
function Elite.Kept(q) return ns.char ~= nil and ns.char.eliteKeep ~= nil and ns.char.eliteKeep[q] == true end
function Elite.Skipped(q) local s = ns.char and ns.char.eliteSkip; return s ~= nil and s[q] ~= nil and s[q] == level() end
-- your plan's path or a zone route: where elites are extras. A trip (dungeon, attunement, special) or a branch: its own
local function mainPath(d) return d ~= nil and not (d.dungeon or d.special or d.branch) end
-- the quests of your plan's trips (dungeon runs, attunements, specials): theirs, never offered on your path
local tripQ = { src = nil, set = nil }
function Elite.OnTrip(q)
  local rs = ns.Routes and ns.Routes()
  if tripQ.src ~= rs then
    local set = {}
    for _, r in ipairs(rs or {}) do if r.dungeon then for id in pairs(ns.QuestIds(r)) do if Elite.Is(id) then set[id] = true end end end end
    tripQ.src, tripQ.set = rs, set
  end
  return tripQ.set[q] == true
end
-- a plan step of quest q is off the plan: an elite, not kept (or skipped this level), on your path or a zone route.
-- s (the step, when asked about one): a stop folded in from a side trip (Engine.MergeSideTrips) is that trip's
function Elite.OffPlan(q, s)
  if not Elite.Is(q) then return false end
  if not mainPath(BeelineData) or (s and s.mergedFrom) then return false end
  if Elite.Skipped(q) then return true end
  -- (one in your log and finished: no group left to find, its hand-in is a plain stop. Hidden, the card flew a level-47
  -- warlock from Thorium Point to the Hinterlands past The Flame's Casing's hand-in, 283 yd off, and The Undermarket's
  -- beside it, to come back for them later: 12 min, pick-audit --validate's sg-47 - since 3.22.2 put level-50 elites on
  -- the list. Skip still hides it)
  if ns.State.OnQuest(q) and ns.State.QuestReady(q) then return false end
  return not Elite.Kept(q)
end
local function sideOk(e)
  local side = e[4]
  if side == "AH" or not UnitFactionGroup then return true end
  local f = UnitFactionGroup("player")
  return (f == "Alliance" and side:find("A", 1, true) ~= nil) or (f == "Horde" and side:find("H", 1, true) ~= nil)
end
local function wd(m, x, y)
  if not (HBD and m) then return nil end
  local a, b, c = HBD:GetWorldCoordinatesFromZone(x, y, m)
  return a and { a, b, c } or nil
end
local function yd(p, w) if not (p and w and p[3] == w[3]) then return nil end return math.sqrt((p[1] - w[1]) ^ 2 + (p[2] - w[2]) ^ 2) end
-- the elites near where you are: (by the map you're on) -> { q, name, kind = "pick" | "work" | "turnin", m, x, y, d }
local byMap
local function index()
  if byMap and byMap.src == ns.ELITE_QUESTS then return byMap end
  byMap = { src = ns.ELITE_QUESTS }
  for q, e in pairs(ns.ELITE_QUESTS or {}) do
    for _, m in ipairs({ e[5], e[8], e[11] }) do
      local l = byMap[m]; if not l then l = {}; byMap[m] = l end
      if l[#l] ~= q then l[#l + 1] = q end
    end
  end
  return byMap
end
-- what the card asks about now, or nil: nothing near, already answered (Yes: its stops are on your route; Skip: not
-- this level), or you're in a fight, inside, on a flight, on a trip or looking at another step
function Elite.Suggest()
  if not ns.ELITE_QUESTS or not ns.char then return nil end
  if not mainPath(BeelineData) then return nil end
  if ns.Is(IsInInstance) or ns.Is(UnitOnTaxi, "player") or ns.Is(InCombatLockdown) or ns.Is(UnitAffectingCombat, "player") then return nil end
  local L = level()
  if L >= 60 then return nil end
  local E = ns.Engine
  local easier = E and E.EasierOn and E.EasierOn()
  local gray = E and E.GrayAt and E.GrayAt(L) or -1
  local pm, px, py = ns.State.Position()
  if not pm then return nil end
  local me = wd(pm, px, py)
  if not me then return nil end
  local S = ns.State
  local best
  for _, q in ipairs(index()[pm] or {}) do
    local e = ns.ELITE_QUESTS[q]
    -- (done is asked of the game: only for a quest you hold, or one whose pick-up is in your level window - since every
    -- level's elites are on the list, a map holds many more, and asking first cost 27 quest-API calls a hand-in)
    if not Elite.Skipped(q) and not Elite.Kept(q) and sideOk(e) and not Elite.OnTrip(q) then
      local cand
      local on = S.OnQuest(q)
      if on and S.IsCompleted(q) then cand = nil
      elseif on then
        -- (held: by its work, or by its hand-in - finished or not, you hand it in there)
        local w = { kind = "work", m = e[8], x = e[9], y = e[10] }
        local t = { kind = "turnin", m = e[11], x = e[12], y = e[13] }
        if S.QuestReady(q) then cand = t
        else
          local dw, dt = w.m == pm and yd(me, wd(w.m, w.x, w.y)), t.m == pm and yd(me, wd(t.m, t.x, t.y))
          cand = (dw and (not dt or dw <= dt)) and w or t
        end
      -- (a pick-up only when it's takeable: your level, its earlier quests, a giver who offers it)
      -- (not gray, and never under Easier: offered as a group quest only to a player who may want one)
      elseif not easier and L >= (e[3] or 0) and e[2] <= L + 4 and e[2] > gray and not S.IsCompleted(q) and not (ns.Nope and ns.Nope(q)) and not (ns.char.skipQ and ns.char.skipQ[q])
        and (not S.PrereqsMet or S.PrereqsMet(q)) and not (ns.Avail and ns.Avail.Unavailable and ns.Avail.Unavailable(q)) then
        cand = { kind = "pick", m = e[5], x = e[6], y = e[7] }
      end
      if cand and cand.m == pm then
        local dd = yd(me, wd(cand.m, cand.x, cand.y))
        if dd and dd <= Elite.NEAR_YD and (not best or dd < best.d) then cand.q, cand.name, cand.d = q, e[1], dd; best = cand end
      end
    end
  end
  return best
end
-- the card's words: headline, sub-line (one short question; the buttons are Yes and Skip)
-- (an optional reputation quest, its reputation's name in e[17]: "Barkskin Burrow: <quest>", "Reputation quest - do it?")
function Elite.Words(s)
  local e = ns.ELITE_QUESTS and ns.ELITE_QUESTS[s.q]
  local done = s.kind == "turnin" and ns.State.QuestReady(s.q)
  if e and e[17] then return e[17] .. ": " .. s.name, done and "Reputation quest, done - hand it in?" or "Reputation quest - do it?" end
  return "Elite: " .. s.name, done and "Group quest, done - hand it in?" or "Group quest - do it?"
end
-- the words for a stop you said Yes to (a group quest, or an optional reputation one)
local function kindWords(q) local e = ns.ELITE_QUESTS and ns.ELITE_QUESTS[q]; return (e and e[17]) and "a reputation quest" or "a group quest" end

----------------------------------------------------------------------------------------------------------------
-- Yes: the quest's stops on your route, where they cost least
----------------------------------------------------------------------------------------------------------------
Elite.NOTE = "A group quest you said Yes to."
Elite.NOTE_REP = "A reputation quest you said Yes to (optional: not counted toward 60)."
Elite.TOGETHER_YD = 300 -- yards: a stop goes right after the quest's stop before it unless elsewhere saves more than this
-- you stand by the stop: within NEAR_YD of it, by world position
local function hereFirst(step, px, py, pinst)
  if not px then return false end
  local d = yd({ px, py, pinst }, wd(step.m, step.x, step.y))
  return d ~= nil and d <= Elite.NEAR_YD
end
local function planHas(list, q) for _, s in ipairs(list) do if s.q == q and not s.elite then return true end end return false end
-- the stops of kept quest q still to add -> how many were added
local function fit(q, list, px, py, pinst)
  local E, S = ns.Engine, ns.State
  local e = ns.ELITE_QUESTS[q]
  if not e or S.IsCompleted(q) or Elite.Skipped(q) or (ns.Nope and ns.Nope(q)) then return 0 end
  -- (your plan has the quest's own steps: Yes brought them back - Elite.OffPlan)
  if planHas(list, q) then return 0 end
  local on = S.OnQuest(q)
  local ready = on and S.QuestReady(q)
  local added, after = 0, nil -- after: the last stop added or found (the next one goes after it)
  local why = kindWords(q) .. " you said Yes to (" .. e[1] .. "): where it costs least"
  local function put(step, spots)
    step.q, step.name, step.level, step.inserted, step.elite, step.note = q, e[1], e[2], true, true, e[17] and Elite.NOTE_REP or Elite.NOTE
    local minI = after and after + 1 or nil
    -- (of an objective's spots, the cheapest: priced dry first)
    if spots and #spots > 1 then
      local best, bestCost
      for _, p in ipairs(spots) do
        step.m, step.x, step.y = p[1], p[2], p[3]
        local at, cost = E.InsertStop(step, px, py, pinst, { dry = true, minIndex = minI })
        if at and (not best or (cost or math.huge) < bestCost) then best, bestCost = p, cost or math.huge end
      end
      if not best then return nil end
      step.m, step.x, step.y = best[1], best[2], best[3]
    elseif spots then step.m, step.x, step.y = spots[1][1], spots[1][2], spots[1][3] end
    -- (right after the stop before it when that costs at most TOGETHER_YD more than the cheapest gap: a group's work
    -- done in one go. The cheapest gap alone put Amalgamated Marrow's slime, a yard from the Bone Pile, 74 steps later
    -- where the route passes by again, and the card went 970 yd off to Disturbed Grave after the pick-up)
    local opts = { minIndex = minI, why = why }
    if not minI and hereFirst(step, px, py, pinst) then
      -- (the quest's first stop with you by it (the card asks within NEAR_YD): from where you are, the very next step,
      -- when that costs at most TOGETHER_YD more than the cheapest gap. The cheapest alone put Amalgamated Marrow's
      -- pick-up, under your feet at the Bone Pile, 68 steps later where the plan passes it again (0.3 yd there against
      -- 1.4 yd now), and the card went 970 yd off to Disturbed Grave)
      local cur, p = E.current, E.planned
      local base = (p and cur and p > cur and list[p]) and p or cur
      if base then
        local _, cAny = E.InsertStop(step, px, py, pinst, { dry = true })
        local atNow, cNow = E.InsertStop(step, px, py, pinst, { dry = true, maxIndex = base })
        -- (and before the card's step when the card shows one ahead of that place - the solve's pick, a step the plan has
        -- before it: Marrow's pick-up went in after Feathers in Flight, 1,120 yd off, and the card went there first)
        local shownI = E.CardAt and E.CardAt()
        if atNow and shownI and shownI < atNow and list[shownI] then atNow = shownI end
        if atNow and cNow and (not cAny or cNow <= cAny + Elite.TOGETHER_YD) then opts = { at = atNow, why = kindWords(q) .. " you said Yes to (" .. e[1] .. "): you are by it" } end
      end
    elseif minI then
      local _, cAny = E.InsertStop(step, px, py, pinst, { dry = true, minIndex = minI })
      local atNext, cNext = E.InsertStop(step, px, py, pinst, { dry = true, minIndex = minI, maxIndex = minI })
      if atNext and cNext and (not cAny or cNext <= cAny + Elite.TOGETHER_YD) then opts = { at = atNext, why = kindWords(q) .. " you said Yes to (" .. e[1] .. "): with its other stops" } end
    end
    local n0 = #list
    local at = E.InsertStop(step, px, py, pinst, opts)
    if at then after = math.max(after or 0, at); if #list > n0 then added = added + 1 end end
    return at
  end
  -- the pick-up at its giver, unless it is in your log
  if not on and not put({ k = "accept", npc = e[14], m = e[5], x = e[6], y = e[7], r = 6 }) then return added end
  -- each objective not yet done, at its spot (none once it's finished)
  if not ready then
    for _, o in ipairs(e[16] or {}) do
      local open = on and E.ObjectiveFor({ q = q, match = o[3], o = o[1] }, true)
      if not (open and open.finished) then
        local spots = {}; for k = 4, #o do spots[#spots + 1] = o[k] end
        put({ k = "obj", text = o[2] .. " " .. o[3], match = o[3], target = o[2] == "Kill" and o[3] or nil, loot = o[2] == "Collect" or nil, o = o[1], r = 60 }, spots)
      end
    end
  end
  -- the hand-in, after them
  put({ k = "turnin", npc = e[15], m = e[11], x = e[12], y = e[13], r = 6 })
  return added
end
-- the pass (Engine.PASSES: after a login, a /reload or a route change - added stops are not saved, they are fitted
-- again): every kept elite's stops, on your path or a zone route. only: just that quest. -> true when a stop was added
function Elite.Stops(only)
  local d = BeelineData
  local keep = ns.char and ns.char.eliteKeep
  if not (ns.ELITE_QUESTS and keep and next(keep) and mainPath(d) and d.steps and ns.Engine.current) then return false end
  local px, py, pinst
  if HBD then px, py, pinst = HBD:GetPlayerWorldPosition() end
  local qs = {}
  for q, v in pairs(keep) do if v == true and (not only or q == only) and Elite.Is(q) then qs[#qs + 1] = q end end
  table.sort(qs) -- (the same order every time)
  local added = 0
  for _, q in ipairs(qs) do
    if ns.MaybeYield then ns.MaybeYield() end
    added = added + fit(q, d.steps, px, py, pinst)
  end
  return added > 0
end
ns.Engine.EliteStops = Elite.Stops
-- (after your side quests, before side trips are merged)
table.insert(ns.Engine.PASSES, 3, { "elite", "EliteStops" })
-- Yes: you're doing it - its stops join your route; the card stops asking
function Elite.Yes(q)
  if not q then return end
  store("eliteKeep")[q] = true
  if ns.char.eliteSkip then ns.char.eliteSkip[q] = nil end
  if ns.Why then ns.Why("path", "elite " .. q .. ": Yes - its stops are on your route") end
  ns.Engine.StateChanged()
  local ok, err = pcall(Elite.Stops, q)
  if not ok and ns.LogError then ns.LogError("elite", err) end
  ns.Engine.Refresh()
end
Elite.Keep = Elite.Yes -- (the old name: "Find a group")
-- "Skip": off until your next level; one you hold, a popup asks to drop it from the log too
function Elite.Skip(q, name)
  if not q then return end
  store("eliteSkip")[q] = level()
  if ns.char.eliteKeep then ns.char.eliteKeep[q] = nil end
  if ns.Why then ns.Why("path", "elite " .. q .. ": skipped until the next level") end
  ns.Engine.StateChanged(); ns.Engine.Refresh()
  if ns.State.OnQuest(q) and StaticPopup_Show then StaticPopup_Show("BEELINE_ELITE_DROP", name or ("quest " .. q), nil, { id = q, title = name }) end
end
-- Yes in the popup: abandoned in the game (the quest log check's own abandon: not in combat)
function Elite.Drop(q, name)
  if ns.LogCheck and ns.LogCheck.Abandon then ns.LogCheck.Abandon(q, name, "an elite quest you skipped") end
end
if StaticPopupDialogs then
  StaticPopupDialogs["BEELINE_ELITE_DROP"] = {
    text = "Also remove %s from your quest log?", button1 = YES or "Yes", button2 = NO or "No", timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function(self, data) if data then Elite.Drop(data.id, data.title) end end,
  }
end
