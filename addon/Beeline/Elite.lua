-- Elite quests: optional extras, never plan steps. "Add the elite quests at this point but have them be optional - if
-- you pick it up and end up nearby or on the way, suggest on the card to find a group, or drop it / skip it; it would be
-- better to end Hyjal with extra quests in the log than to run dry." The quests are ns.ELITE_QUESTS (EliteQuests.lua,
-- tools/gen-elite-quests.js: every objective mob an elite, from level 54, not in a dungeon).
--   - a plan step of one is done for the plan (Engine statusRaw, Elite.OffPlan): not in your log, or in it and not kept;
--   - near you (Elite.NEAR_YD of its giver as you pass, of its work or hand-in when you hold it) the card's headline
--     suggests it: "Elite: <quest>", "Find a group" (kept: its steps are plan steps again, and the card keeps suggesting
--     it here) and "Skip" (off until your next level; held, a popup asks to drop it from the log too).
--   - the Hyjal switch's XP never counts them (ns.Ready.XpFrom).
local _, ns = ...
local Elite = {}
ns.Elite = Elite
Elite.NEAR_YD = 250   -- yards: its giver, work or hand-in this close is "near you / on your way"
Elite.MIN_LEVEL = 54
local HBD = LibStub and LibStub("HereBeDragons-2.0", true)

local function level() return (UnitLevel and UnitLevel("player")) or 1 end
local function store(k) local c = ns.char; if not c then return {} end c[k] = c[k] or {}; return c[k] end
function Elite.Is(q) return q ~= nil and ns.ELITE_QUESTS ~= nil and ns.ELITE_QUESTS[q] ~= nil end
function Elite.Kept(q) return ns.char ~= nil and ns.char.eliteKeep ~= nil and ns.char.eliteKeep[q] == true end
function Elite.Skipped(q) local s = ns.char and ns.char.eliteSkip; return s ~= nil and s[q] ~= nil and s[q] == level() end
-- a plan step of quest q is off the plan: an elite, not kept (or skipped this level), on your plan or a zone route
-- (a dungeon or side trip is a group's by design)
function Elite.OffPlan(q)
  if not Elite.Is(q) then return false end
  local d = BeelineData
  if d and (d.dungeon or d.special) then return false end
  if Elite.Skipped(q) then return true end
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
-- what the card suggests now, or nil (nothing near, or you're in a fight / inside / looking at another step)
function Elite.Suggest()
  if not ns.ELITE_QUESTS or not ns.char then return nil end
  local d = BeelineData
  if not d or d.dungeon or d.special then return nil end
  if ns.Is(IsInInstance) then return nil end
  local L = level()
  if L < Elite.MIN_LEVEL - 2 or L >= 60 then return nil end
  local pm, px, py = ns.State.Position()
  if not pm then return nil end
  local me = wd(pm, px, py)
  if not me then return nil end
  local S = ns.State
  local best
  for _, q in ipairs(index()[pm] or {}) do
    local e = ns.ELITE_QUESTS[q]
    if not Elite.Skipped(q) and not S.IsCompleted(q) and sideOk(e) then
      local cand
      if S.OnQuest(q) then
        if S.QuestReady(q) then cand = { kind = "turnin", m = e[11], x = e[12], y = e[13] }
        else cand = { kind = "work", m = e[8], x = e[9], y = e[10] } end
      -- (a pick-up only when it's takeable: your level, its earlier quests, a giver who offers it)
      elseif L >= (e[3] or 0) and e[2] <= L + 4 and not (ns.Nope and ns.Nope(q)) and not (ns.char.skipQ and ns.char.skipQ[q])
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
-- the card's words: headline, sub-line
function Elite.Words(s)
  local head = "Elite: " .. s.name
  if s.kind == "pick" then return head, Elite.Kept(s.q) and "Its giver is here" or "Its giver is here - group up for it" end
  if s.kind == "turnin" then return head, "Done - hand it in here" end
  return head, Elite.Kept(s.q) and "With your group: it's here" or "Group up, or skip it"
end
-- "Find a group": you're taking it on - its steps are plan steps again, and the card keeps suggesting it here
function Elite.Keep(q)
  if not q then return end
  store("eliteKeep")[q] = true
  if ns.char.eliteSkip then ns.char.eliteSkip[q] = nil end
  if ns.Why then ns.Why("path", "elite " .. q .. ": kept - with a group") end
  ns.Engine.StateChanged(); ns.Engine.Refresh()
end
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
