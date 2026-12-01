-- Shortest Path Forever (github.com/cjber/shortest-path-forever: an addon of its own, never bundled with Beeline) can
-- guide you to the card's step: an option (Options > Map, off by default) that sends the step's place to it as a
-- journey, so its planner (walks, flights, boats, portals) and its arrow lead the way there. The idea and a first
-- version came from a pull request to Beeline by gokberkgunes (#2).
--
-- Its API: ShortestPathForever.API, version 2 (docs/api.md there). One held stop per step: it never "arrives" by
-- itself - Beeline sends the next step when the card moves on. An objective step names its quest (questID), so
-- Shortest Path steps aside while you stand in the quest's area; its stop pin is left off (stopMarkers = false):
-- Beeline's own pins mark the steps.
--   - A journey someone else started (the player's own, another addon's) comes first: Beeline waits for it to end,
--     then sends the step again. A journey of Beeline's the player cleared stays cleared until the card's step
--     changes.
--   - While it leads, the game's waypoint and quest focus are Shortest Path's (UI/GameNav.lua keeps its hands off),
--     and Beeline's arrow steps aside while Shortest Path is guiding (UI/Arrow.lua).
--   - Shortest Path keeps no addon's journey over a /reload: the step is sent again once the world is up, after its
--     own resume (2 s), so a journey the player kept wins.
-- Event-driven only (the card's step, the plan, the game's quest markers, combat ending): nothing per frame.
local ADDON, ns = ...
local SP = {}
ns.ShortestPath = SP

SP.NAME = "ShortestPathForever"
SP.SETTLE = 3     -- seconds after the first loading screen before the first send
SP.RETRIES = 10   -- sends refused in a row (no position yet, just after a loading screen) before giving up on a step
SP.KIND = { accept = "pickup", turnin = "turnin", obj = "objective" } -- its stop kinds: the game's mark on its pin

-- its API, when it is installed, enabled and loaded (it is not load-on-demand: there once the world is up)
function SP.API()
  local g = rawget(_G, "ShortestPathForever")
  local a = type(g) == "table" and g.API
  if type(a) ~= "table" or (a.version ~= 1 and a.version ~= 2) then return nil end
  if type(a.NavigateRoute) ~= "function" or type(a.CurrentStop) ~= "function" or type(a.Cancel) ~= "function"
    or type(a.Ended) ~= "function" or type(a.Active) ~= "function" or type(a.Subscribe) ~= "function" then return nil end
  return a
end
function SP.Available() return SP.API() ~= nil end
-- Shortest Path leads: the option on and the addon there (the game's waypoint and focus are its own then)
function SP.Leading() return (ns.db and ns.db.shortestPath and SP.API()) and true or false end
-- it is guiding now (whoever's journey it is) while it leads: Beeline's arrow steps aside
function SP.Guiding()
  if not SP.Leading() then return false end
  local ok, on = pcall(SP.API().Active)
  return ok and on and true or false
end

local ready = false            -- the world is up and Shortest Path has had its turn
local sent                     -- what was last sent: { step, m, x, y }
local refused, failed = nil, 0 -- the step whose sends were refused, and how many times in a row

local function plainText(s)
  local ok, t = pcall(function() return ns.Card.Describe(s) end)
  if not ok or type(t) ~= "string" then return s.name or s.text end
  t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
  return t
end

-- the card's step and the place to send for it (its own, the first one with a place after a flight, or the game's
-- quest marker for a step with none)
function SP.Target()
  local i = ns.Engine and ns.Engine.CardAt and ns.Engine.CardAt()
  local list = BeelineData and BeelineData.steps
  local s = i and list and list[i]
  if not s or s.k == "hearth" then return nil end
  local _, pin = ns.MapSpot(i)
  local t = pin and list[pin]
  if t and t.unknown then t = nil end
  if not t and ns.Arrow and ns.Arrow.GameSpot then t = ns.Arrow.GameSpot(pin and list[pin] or s) end
  if t and t.m and t.x and t.y then return s, t end
  return nil
end

-- the stop sent for place t (the card's step s)
function SP.Stop(s, t, a)
  local stop = { map = t.m, x = t.x, y = t.y, title = plainText(t), hold = true }
  if type(t.z) == "number" and a.version == 2 and (a.minor or 0) >= 4 then stop.z = t.z end -- (heights: version 2.4 on)
  local kind = SP.KIND[t.k]
  if kind then stop.kind = kind end
  if t.k == "obj" and t.q then stop.questID = t.q; stop.radius = math.max(12, t.r or 40) end
  return stop
end

local request
local function update()
  local a = SP.API()
  if not (a and ready and ns.db) then return end
  local okOwned, owned = pcall(a.CurrentStop, ADDON)
  owned = okOwned and owned or nil
  local s, t
  if ns.db.shortestPath then s, t = SP.Target() end
  if not s then
    -- the option off, or nothing on the card to go to: Beeline's journey ends
    sent = nil
    if owned then pcall(a.Cancel, ADDON) end
    return
  end
  local same = sent and sent.step == s and sent.m == t.m and sent.x == t.x and sent.y == t.y
  if same and owned then return end
  if not owned then
    -- cleared by the player: left so until the card's step changes
    if same then
      local okE, why = pcall(a.Ended, ADDON)
      if okE and why == "cleared" then return end
    end
    -- someone else's journey under way: sent when it ends (the subscription below)
    if a.JourneyState then
      local okS, st = pcall(a.JourneyState)
      if okS and type(st) == "table" and st.busy and st.owner ~= ADDON then return end
    else
      local okA, act = pcall(a.Active)
      if okA and act then return end
    end
  end
  if InCombatLockdown and InCombatLockdown() then return end -- (PLAYER_REGEN_ENABLED sends again)
  local opts = (a.version == 2 and (a.minor or 0) >= 8) and { stopMarkers = false } or nil
  local ok, done = pcall(a.NavigateRoute, ADDON, { SP.Stop(s, t, a) }, opts)
  if ok and done then
    sent, refused, failed = { step = s, m = t.m, x = t.x, y = t.y }, nil, 0
    if ns.Why then ns.Why("spf", "sent: " .. tostring(t.name or t.text or t.k)) end
  else
    -- refused: no player position yet (just after a loading screen), most often - tried again a few times
    sent = nil
    if refused ~= s then refused, failed = s, 0 end
    failed = failed + 1
    if failed <= SP.RETRIES then C_Timer.After(1, request) end
  end
end
request = ns.Debounce(0, ns.Guard("shortest path", update))
SP.Request = request

local subscribed = false
local function subscribe()
  local a = not subscribed and SP.API()
  if not a then return end
  subscribed = true
  pcall(a.Subscribe, function(changes)
    -- (guiding started or stopped: Beeline's arrow shows or steps aside)
    if not changes or changes.active or changes.started or changes.ended then ns.Fire("FR_SPF") end
    if not changes or changes.ended or changes.stop then request() end
  end)
end

ns.On("PLAYER_ENTERING_WORLD", function()
  if ready then subscribe(); request(); return end
  C_Timer.After(SP.SETTLE, function() ready = true; subscribe(); request(); ns.Fire("FR_SPF") end)
end)
ns.On("FR_SETTINGS", function(key)
  if key ~= nil and key ~= "shortestPath" then return end
  if key == "shortestPath" then sent = nil end
  -- (the arrow takes this key itself, Arrow.RETARGET_KEYS; Shortest Path's own news says when guiding starts or stops)
  request()
end)
for _, e in ipairs({ "FR_STEP", "FR_ROUTE_CHANGED", "FR_SPOTS", "QUEST_POI_UPDATE", "PLAYER_REGEN_ENABLED" }) do
  ns.On(e, function() if ready and ns.db and ns.db.shortestPath then request() end end)
end

-- (tests: a fresh start)
function SP._Reset(isReady)
  ready, sent, refused, failed, subscribed = isReady and true or false, nil, nil, 0, false
end
