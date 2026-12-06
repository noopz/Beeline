-- Level 60: the endgame hub. At 60 there is no leveling left; the What now? card (UI/Card/Sixty.lua) lists what is:
--   a) Finish what's left (ClearLog.lua)                     - the quests still in your log
--   b) Dungeons  - dungeon keys (a key's side trip; a key that drops inside), and the dungeons whose quests are worth a
--                  run at 60: their quests are level DUNGEON_LEVEL or more, or they carry part of an attunement, a key, a
--                  class quest or a reward worth having
--   c) Attunements - every raid and dungeon attunement of the plan, done or not (the game's completed quests)
--   e) Class quests - the class trips left, the epic mount first
--   f) Special rewards - pets, toys and trinkets worth a trip, from quest chains you skipped while leveling (the plan's
--                  reward trips made for 60, "sixty") and from dungeon quests (SixtyData.lua: SIXTY_REWARDS)
-- Each item: what it is (its name), a count (quests done of all), where its next step is, and why it is worth it in
-- plain words ("Scholomance key", "part of the Onyxia's Lair attunement", "warlock epic mount"). No time anywhere: at 60
-- you're bored. Picking one starts its trip (ns.EnterDungeonRoute), as the side trips window does.
-- Cost: nothing while you play. The lists are worked out when the card or the window asks (the What now? fill, a side
-- trips view drawn) and kept until a quest is picked up, handed in or dropped, your level or the plan's routes change.
local _, ns = ...
local Hub = {}
ns.Hub = Hub

Hub.DUNGEON_LEVEL = 55 -- a dungeon trip whose quests are this level or more is a level-60 dungeon
Hub.KEY_LEVEL = 50      -- a key trip whose quests are below this opens a dungeon you have outgrown (Scepter of Celebras:
                        -- Maraudon): not listed at 60
Hub.WHY_MAX = 1        -- reasons on a dungeon's line; more: "..." after it, the whole list behind its "?" (it.whyAll)

local function level() return (UnitLevel and UnitLevel("player")) or 1 end
function Hub.AtCap(lvl) return (lvl or level()) >= ((ns.Engine and ns.Engine.MAX_LEVEL) or 60) end

-- a side trip's kind (class, attune, key, reward) or "dungeon"
local function kind(r) return (ns.Dungeons and ns.Dungeons.Kind(r)) or (r.special and (r.group or "reward") or "dungeon") end

-- which side trips there are for you at a level: a trip made for the hub (sixty) only at 60; at 60 a reward that pays
-- in XP (the Cozy Sleeping Bag: every reward trip not made for 60) is no reward any more. The side trips window, its
-- counts on the rail and the hub all ask this.
function Hub.Shown(r, lvl)
  if r.sixty then return Hub.AtCap(lvl) end
  if r.special and kind(r) == "reward" and Hub.AtCap(lvl) then return false end
  return true
end

-- the generation: moved by a pick-up, a hand-in or a drop (what the lists depend on, with your level and the routes)
local gen = 0
for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" }) do ns.On(e, function() gen = gen + 1 end) end
function Hub.Forget() gen = gen + 1 end

-- quests (a set: a trip's, ns.QuestIds): done (the game's completed quests), all, in your log
local function progress(qs)
  local done, total, inLog = 0, 0, 0
  for q in pairs(qs) do
    if q > 0 then
      total = total + 1
      if ns.State.IsCompleted(q) then done = done + 1 elseif ns.State.OnQuest(q) then inLog = inLog + 1 end
    end
  end
  return done, total, inLog
end
-- A dungeon trip's quests worth doing at 60: the ones not gray at 60 (their level over Engine.GrayAt), the ones the
-- hub names (extra: a reward's quest, a quest an attunement or key chain shares), and the lead-ins those need in the
-- trip (the plan's BeelineUnlocks, the quest data's QUEST_PRE). The trip's other lead-ins are for quests you'd skip at
-- 60: not counted. The part from levels is worked out once per trip (r._sixty); it unpacks the trip's steps.
local function leadIns(set, inTrip, q, depth)
  if set[q] or not inTrip[q] or depth > 25 then return end
  set[q] = true
  for _, p in ipairs((ns.Engine.PrereqsOf and ns.Engine.PrereqsOf(q)) or {}) do leadIns(set, inTrip, p, depth + 1) end
  local P = ns.QUEST_PRE and ns.QUEST_PRE[q]
  if P then
    for _, p in ipairs(P.g or {}) do leadIns(set, inTrip, p, depth + 1) end
    for _, p in ipairs(P.s or {}) do leadIns(set, inTrip, p, depth + 1) end
  end
end
local function worthAt60(r, extra)
  local inTrip = ns.QuestIds(r)
  if not r._sixty then
    local lv = {}
    for _, s in ipairs(ns.Steps(r)) do
      local l = tonumber(s.level)
      if s.q and s.q > 0 and l then lv[s.q] = math.max(lv[s.q] or 0, l) end
    end
    local gray, base = ns.Engine.GrayAt(ns.Engine.MAX_LEVEL or 60), {}
    for q in pairs(inTrip) do if q > 0 and (lv[q] or 0) > gray then leadIns(base, inTrip, q, 0) end end
    r._sixty = base
  end
  local set = {}
  for q in pairs(r._sixty) do set[q] = true end
  for q in pairs(extra or {}) do leadIns(set, inTrip, q, 0) end
  return set
end
Hub.WorthAt60 = worthAt60

-- the trip's next step: the first one of a quest not done yet -> its zone, the quest's name (the game's, in your
-- language, when it knows it)
local function nextStep(r)
  for _, s in ipairs(ns.Steps(r)) do
    local q = s.q
    if q and q > 0 and (s.k == "accept" or s.k == "obj" or s.k == "turnin") and not ns.State.IsCompleted(q) then
      local zone = s.zone or (s.m and ns.Util.MapName(s.m)) or nil
      local name = (ns.ClearLog and ns.ClearLog.Title(q)) or s.name
      return zone, name
    end
  end
end

-- where an item's next step is (its zone), and that step's quest name: worked out once, when first shown
function Hub.Place(it)
  if not it.placed then it.placed = true; it.place, it.nextName = nextStep(it.route) end
  return it.place, it.nextName
end
-- the side trips (not dungeons) that share a quest with dungeon trip r: "part of the Onyxia's Lair attunement"
local function partOf(r, specials)
  local out = {}
  local qs = ns.QuestIds(r)
  for _, sp in ipairs(specials) do
    for q in pairs(ns.QuestIds(sp)) do
      if q > 0 and qs[q] and not ns.State.IsCompleted(q) then out[#out + 1] = sp; break end
    end
  end
  return out
end
-- an item's name in your language (the game's), else our data's English one - and the game asked to load it, so the
-- next look has it
local function itemName(id, fallback)
  if not GetItemInfo then return fallback end
  local ok, n = pcall(GetItemInfo, id)
  if ok and type(n) == "string" and n ~= "" and n ~= UNKNOWN then return n end
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return fallback
end
Hub.ItemName = itemName

-- the dungeon trip that carries quest q (a reward of a dungeon quest: SIXTY_REWARDS)
local function tripOf(q, dungeons)
  for _, r in ipairs(dungeons) do if ns.QuestIds(r)[q] then return r end end
end

local memo, memoGen, memoRoutes, memoLvl
-- -> { dungeons = { items }, attune = { items }, class = { items }, reward = { items } }; an item:
--   { route, kind, name, done, total, inLog, finished, why, key = true (a key trip), item (a reward's item id) };
--   where its next step is: Hub.Place(item) (worked out when shown - it unpacks the trip's steps)
function Hub.Build()
  local routes, lvl = ns.Routes(), level()
  if memo and memoGen == gen and memoRoutes == routes and memoLvl == lvl then return memo end
  local out = { dungeons = {}, attune = {}, class = {}, reward = {} }
  local dungeons, specials = {}, {}
  for _, r in ipairs(ns.DungeonRoutes()) do
    if Hub.Shown(r, lvl) then
      if r.special then specials[#specials + 1] = r else dungeons[#dungeons + 1] = r end
    end
  end
  local function item(r, k)
    local done, total, inLog = progress(ns.QuestIds(r))
    return { route = r, kind = k, name = (ns.Dungeons and ns.Dungeons.DisplayName(r)) or r.dungeonName or r.title, done = done, total = total,
      inLog = inLog, finished = total > 0 and done >= total, why = r.tag }
  end
  -- the side trips
  for _, r in ipairs(specials) do
    local k = kind(r)
    local it = item(r, k)
    if k == "key" and (tonumber(r.questLevel) or 0) < Hub.KEY_LEVEL then -- (outgrown)
    elseif k == "attune" then out.attune[#out.attune + 1] = it
    elseif not it.finished then
      if k == "key" then it.key = true; out.dungeons[#out.dungeons + 1] = it
      elseif k == "class" then out.class[#out.class + 1] = it
      else out.reward[#out.reward + 1] = it end
    end
  end
  -- the dungeons worth a run at 60: their own quests' level, or what they carry
  local others = {}
  for _, sp in ipairs(specials) do
    local k = kind(sp)
    if (k ~= "reward" or sp.sixty) and not (k == "key" and (tonumber(sp.questLevel) or 0) < Hub.KEY_LEVEL) then others[#others + 1] = sp end
  end
  local rewardIn = {}
  for _, rw in ipairs(ns.SIXTY_REWARDS or {}) do
    local r = tripOf(rw.q, dungeons)
    if r and not ns.State.IsCompleted(rw.q) then
      rewardIn[r] = rewardIn[r] or {}
      table.insert(rewardIn[r], rw)
      -- (f: the reward itself, its route the dungeon's trip)
      local it = item(r, "reward")
      it.name, it.item, it.why = itemName(rw.item, rw.name), rw.item, rw.why .. ", in " .. it.name
      it.done, it.total, it.finished = 0, 1, false
      it.place, it.placed = (ns.Dungeons and ns.Dungeons.DisplayName(r)) or r.dungeonName, true
      out.reward[#out.reward + 1] = it
    end
  end
  for _, r in ipairs(dungeons) do
    local why, extra, qs = {}, {}, ns.QuestIds(r)
    local endgame = (tonumber(r.questLevel) or 0) >= Hub.DUNGEON_LEVEL
    -- (a key that drops inside: only in a dungeon worth a run at 60 - the Workshop Key is no reason for Gnomeregan)
    for _, k in ipairs(endgame and (ns.SIXTY_KEYS or {})[r.dungeonName or ""] or {}) do why[#why + 1] = itemName(k.item, k.name) .. " drops here" end
    for _, sp in ipairs(partOf(r, others)) do
      why[#why + 1] = kind(sp) == "class" and (sp.tag or "a class quest") or ("part of the " .. (sp.tag or sp.dungeonName or "trip"))
      for q in pairs(ns.QuestIds(sp)) do if qs[q] then extra[q] = true end end
    end
    for _, rw in ipairs(rewardIn[r] or {}) do why[#why + 1] = itemName(rw.item, rw.name) .. " (" .. rw.why .. ")"; extra[rw.q] = true end
    -- (its count: the quests worth doing at 60 and the lead-ins they need, not the whole trip)
    local done, total, inLog = progress(worthAt60(r, extra))
    local it = { route = r, kind = "dungeon", name = (ns.Dungeons and ns.Dungeons.DisplayName(r)) or r.dungeonName or r.title,
      done = done, total = total, inLog = inLog, finished = false }
    if done < total and (endgame or #why > 0) then
      do
        it.whyAll = #why > 1 and table.concat(why, ", ") or nil
        local cut = #why > Hub.WHY_MAX
        while #why > Hub.WHY_MAX do table.remove(why) end
        it.why = #why > 0 and (table.concat(why, ", ") .. (cut and "..." or "")) or nil
        it.strong = #why > 0
        out.dungeons[#out.dungeons + 1] = it
      end
    end
  end
  -- the order: keys, then the dungeons with a reason, then by their quests' level (highest first); attunements not
  -- done first, in the plan's order; class quests made for 60 (the epic mount) first, then by level; rewards as listed
  local at = {}
  for i, r in ipairs(ns.DungeonRoutes()) do at[r] = i end
  table.sort(out.dungeons, function(a, b)
    if (a.key or false) ~= (b.key or false) then return a.key == true end
    if (a.strong or false) ~= (b.strong or false) then return a.strong == true end
    local qa, qb = tonumber(a.route.questLevel) or 0, tonumber(b.route.questLevel) or 0
    if qa ~= qb then return qa > qb end
    return (at[a.route] or 0) < (at[b.route] or 0)
  end)
  table.sort(out.attune, function(a, b)
    if a.finished ~= b.finished then return not a.finished end
    return (at[a.route] or 0) < (at[b.route] or 0)
  end)
  table.sort(out.class, function(a, b)
    local sa, sb = a.route.sixty and true or false, b.route.sixty and true or false
    if sa ~= sb then return sa end
    local la, lb = tonumber(a.route.needsLevel) or 0, tonumber(b.route.needsLevel) or 0
    if la ~= lb then return la < lb end
    return (at[a.route] or 0) < (at[b.route] or 0)
  end)
  memo, memoGen, memoRoutes, memoLvl = out, gen, routes, lvl
  return out
end

-- how many items each section lists (the attunements: the ones not done) and their sum: the rail's side trips count
-- at 60 (UI/Dungeons.lua, Dungeons.Counts)
function Hub.Counts()
  local b = Hub.Build()
  local att = 0
  for _, it in ipairs(b.attune) do if not it.finished then att = att + 1 end end
  local out = { dungeons = #b.dungeons, attune = att, class = #b.class, reward = #b.reward }
  return out, out.dungeons + out.attune + out.class + out.reward
end

-- a section's line under its row on the What now? card: counts and places, no time
--   dungeons: "2 keys, 5 dungeons"  attune: "1 of 3 done"  class: "Dreadsteed - Burning Steppes"  reward: "Worg Carrier and 3 more"
local function plural(n, one, many) return n .. " " .. (n == 1 and one or many) end
local function firstAndMore(list)
  local it = list[1]
  if not it then return nil end
  if #list == 1 then local where = Hub.Place(it); return it.name .. (where and (" - " .. where) or "") end
  return it.name .. " and " .. (#list - 1) .. " more"
end
function Hub.Line(section)
  local b = Hub.Build()
  local list = b[section] or {}
  if section == "dungeons" then
    local keys = 0
    for _, it in ipairs(list) do if it.key then keys = keys + 1 end end
    local parts = {}
    if keys > 0 then parts[#parts + 1] = plural(keys, "key", "keys") end
    if #list - keys > 0 then parts[#parts + 1] = plural(#list - keys, "dungeon", "dungeons") end
    return #parts > 0 and table.concat(parts, ", ") or "Nothing left"
  elseif section == "attune" then
    local done = 0
    for _, it in ipairs(list) do if it.finished then done = done + 1 end end
    if #list == 0 then return "None in your plan" end
    if done == #list then return "All done" end
    return done .. " of " .. #list .. " done"
  end
  return firstAndMore(list) or "Nothing left"
end
-- the hub's sections on the What now? card, in order: { key (a side trips view), name, tip }
Hub.ROWS = {
  { key = "dungeons", name = "Dungeons", tip = "Dungeon keys, and the dungeons whose quests are worth a run at 60: keys, attunements, rewards. Opens the list; pick one to get its route." },
  { key = "attune", name = "Attunements", tip = "Molten Core, Onyxia's Lair, Blackwing Lair: how far you are with each. Opens the list; pick one to get its route." },
  { key = "class", name = "Class quests", tip = "Your class quests left, your epic mount first. Opens the list; pick one to get its route." },
  { key = "reward", name = "Special rewards", tip = "Pets, toys and trinkets from quests you skipped. Opens the list; pick one to get its route." },
}
-- has the section anything to show (the attunements: any, done or not)
function Hub.Has(section) return #(Hub.Build()[section] or {}) > 0 end
-- the side trips window on that section's view
function Hub.Open(section) if ns.Dungeons then ns.Dungeons.Show(section) end end
-- the item of the hub that is route r (the side trips window's line for it at 60)
function Hub.ItemOf(r)
  local b = Hub.Build()
  for _, k in ipairs({ "dungeons", "attune", "class", "reward" }) do
    for _, it in ipairs(b[k]) do if it.route == r and not it.item then return it end end
  end
end
