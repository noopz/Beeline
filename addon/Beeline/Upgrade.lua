-- Does a dungeon drop beat what you wear? Beeline's own answer when no gear addon is there to give one (Bis.lua asks
-- Forever Leveling BiS, then Pawn, then this). Plain on purpose:
--   - usable by your class: armor no heavier than your class wears at 60, a shield, relic or weapon your class can use
--     (a weapon skill you have learnt - IsPlayerSpell - counts too), your level enough for it;
--   - better than what you wear in that slot by a simple stat weight per class and talent tree (the tree with most
--     points: GetTalentTabInfo); a ring or trinket against the weaker of yours, a two-hander against both hands.
-- Every fact about an item is the game's: GetItemInfo (name, level needed, slot), GetItemInfoInstant (class and
-- subclass), GetItemStats (its stats, by the game's keys - Forever gives hit and crit as ratings: 10 hit rating is 1%,
-- 14 crit rating 1%). An item the game hasn't loaded yet is asked for (C_Item.RequestLoadItemDataByID) and answered
-- when it is there: Upgrade.Pending() names the items asked for; GET_ITEM_INFO_RECEIVED for one fires FR_GEAR_INFO.
-- Effects the stats don't carry ("Use:", "Chance on hit:", most trinkets) count nothing: those are the gear addons' job.
-- Cost: nothing while you play. An item's facts and score are kept for the session (its stats don't change; the
-- scores are dropped when your talents change); what you wear is read again after PLAYER_EQUIPMENT_CHANGED.
local _, ns = ...
local Upgrade = {}
ns.Upgrade = Upgrade

local function call(fn, ...) if type(fn) ~= "function" then return nil end local r = { pcall(fn, ...) }; if not r[1] then return nil end return unpack(r, 2) end
local function itemInfo(x) return call(ns.GetItemInfo or GetItemInfo, x) end
local function instant(x) return call((C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant, x) end
local function stats(link) return call(ns.GetItemStats or GetItemStats, link) end

-- an item's slot (its equip location) -> the inventory slots it goes in
Upgrade.SLOTS = { INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
  INVTYPE_WEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16, 17 },
  INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
  INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 } }
local RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true }
local OFFHAND = { INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }

-- armor (item class 4) by subclass: 1 cloth, 2 leather, 3 mail, 4 plate - the heaviest a class wears at 60; 6 shield,
-- 7 libram, 8 idol, 9 totem - who carries one
Upgrade.ARMOR = { WARRIOR = 4, PALADIN = 4, HUNTER = 3, SHAMAN = 3, ROGUE = 2, DRUID = 2 }
Upgrade.ARMOR_FOR = { [6] = { WARRIOR = true, PALADIN = true, SHAMAN = true }, [7] = { PALADIN = true }, [8] = { DRUID = true }, [9] = { SHAMAN = true } }
-- weapons (item class 2) by subclass: 0 1H axe, 1 2H axe, 2 bow, 3 gun, 4 1H mace, 5 2H mace, 6 polearm, 7 1H sword,
-- 8 2H sword, 10 staff, 13 fist, 14 miscellaneous, 15 dagger, 16 thrown, 18 crossbow, 19 wand, 20 fishing pole - the
-- ones each class's trainers teach; and the weapon skill's spell, for a skill learnt some other way
local function set(...) local t = {}; for _, v in ipairs({ ... }) do t[v] = true end; return t end
Upgrade.WEAPONS = {
  WARRIOR = set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),
  PALADIN = set(0, 1, 4, 5, 6, 7, 8),
  HUNTER = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),
  ROGUE = set(2, 3, 4, 7, 13, 15, 16, 18),
  PRIEST = set(4, 10, 15, 19),
  SHAMAN = set(0, 1, 4, 5, 10, 13, 15),
  MAGE = set(7, 10, 15, 19),
  WARLOCK = set(7, 10, 15, 19),
  DRUID = set(4, 5, 10, 13, 15),
}
Upgrade.WEAPON_SKILL = { [0] = 196, [1] = 197, [2] = 264, [3] = 266, [4] = 198, [5] = 199, [6] = 200, [7] = 201, [8] = 202,
  [10] = 227, [13] = 15590, [15] = 1180, [16] = 2567, [18] = 5011, [19] = 5009 }

-- the weights: per stat point (the game's stat keys); dps = a melee weapon's damage per second, rdps = a ranged
-- weapon's (a wand's for casters). Beeline's own simple ones: enough to tell a clear upgrade, no more.
local S = { str = "ITEM_MOD_STRENGTH_SHORT", agi = "ITEM_MOD_AGILITY_SHORT", sta = "ITEM_MOD_STAMINA_SHORT", int = "ITEM_MOD_INTELLECT_SHORT",
  spi = "ITEM_MOD_SPIRIT_SHORT", ap = "ITEM_MOD_ATTACK_POWER_SHORT", rap = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT",
  fap = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT", sp = "ITEM_MOD_SPELL_POWER_SHORT", dmg = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
  heal = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", mp5 = "ITEM_MOD_MANA_REGENERATION_SHORT", hit = "ITEM_MOD_HIT_RATING_SHORT",
  crit = "ITEM_MOD_CRIT_RATING_SHORT", shit = "ITEM_MOD_HIT_SPELL_RATING_SHORT", scrit = "ITEM_MOD_CRIT_SPELL_RATING_SHORT",
  def = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", dodge = "ITEM_MOD_DODGE_RATING_SHORT", parry = "ITEM_MOD_PARRY_RATING_SHORT",
  block = "ITEM_MOD_BLOCK_RATING_SHORT", bv = "ITEM_MOD_BLOCK_VALUE_SHORT", armor = "RESISTANCE0_NAME" }
local SCHOOLS = { "ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT", "ITEM_MOD_FIRE_DAMAGE_DONE_SHORT", "ITEM_MOD_FROST_DAMAGE_DONE_SHORT",
  "ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT", "ITEM_MOD_NATURE_DAMAGE_DONE_SHORT", "ITEM_MOD_HOLY_DAMAGE_DONE_SHORT" }
local function weights(t, school)
  local w = {}
  for k, v in pairs(t) do if S[k] then w[S[k]] = v else w[k] = v end end
  for _, key in ipairs(SCHOOLS) do w[key] = school end
  return w
end
Upgrade.WEIGHTS = {
  melee = weights({ str = 1, agi = 0.7, sta = 0.3, ap = 0.5, hit = 1, crit = 0.8, armor = 0.005, dps = 3, rdps = 0.3 }),
  agile = weights({ agi = 1, str = 0.4, sta = 0.3, ap = 0.5, hit = 1, crit = 0.8, armor = 0.005, dps = 3, rdps = 0.3 }),
  ranged = weights({ agi = 1, int = 0.2, sta = 0.3, ap = 0.4, rap = 0.5, hit = 1, crit = 0.8, armor = 0.005, dps = 0.5, rdps = 3 }),
  feral = weights({ agi = 1, str = 0.8, sta = 0.5, ap = 0.5, fap = 0.5, hit = 1, crit = 0.8, armor = 0.02 }),
  tank = weights({ sta = 1, str = 0.5, agi = 0.6, armor = 0.04, def = 1.2, dodge = 1, parry = 1, block = 0.7, bv = 0.3, hit = 0.4, ap = 0.1, dps = 1, rdps = 0.2 }),
  caster = weights({ int = 0.5, spi = 0.2, sta = 0.3, sp = 1, dmg = 1, shit = 1, hit = 1, scrit = 0.7, crit = 0.7, mp5 = 0.6, rdps = 0.5 }, 0.6),
  healer = weights({ int = 0.6, spi = 0.4, sta = 0.2, sp = 1, heal = 1, scrit = 0.5, crit = 0.5, mp5 = 1, rdps = 0.2 }),
}
-- each class's talent trees, in the talent window's order -> the weights; [0] when no points are spent
Upgrade.ROLES = {
  WARRIOR = { [0] = "melee", "melee", "melee", "tank" },
  PALADIN = { [0] = "melee", "healer", "tank", "melee" },
  HUNTER = { [0] = "ranged", "ranged", "ranged", "ranged" },
  ROGUE = { [0] = "agile", "agile", "agile", "agile" },
  PRIEST = { [0] = "healer", "healer", "healer", "caster" },
  SHAMAN = { [0] = "melee", "caster", "melee", "healer" },
  MAGE = { [0] = "caster", "caster", "caster", "caster" },
  WARLOCK = { [0] = "caster", "caster", "caster", "caster" },
  DRUID = { [0] = "feral", "caster", "feral", "healer" },
}
-- an upgrade beats what you wear by this much at least (and by MIN_GAIN points): no flip for a point of stamina
Upgrade.MIN_SHARE = 0.03
Upgrade.MIN_GAIN = 1

local function class() local _, c = call(UnitClass, "player"); return c end
local function level() return call(UnitLevel, "player") or 60 end

-- your role: { key (WEIGHTS), tree = the talent tree's name in your language (or nil) }, read once until your talents
-- change
local role
function Upgrade.Role()
  if role then return role end
  local cls = class() or ""
  local roles = Upgrade.ROLES[cls] or { [0] = "melee" }
  local best, bestN, bestName = 0, 0, nil
  for i = 1, (call(GetNumTalentTabs) or 0) do
    local r = { call(GetTalentTabInfo, i) }
    -- (the classic client: name, icon, points; newer ones: id, name, description, icon, points)
    local name, n
    if type(r[1]) == "string" then name, n = r[1], r[3] else name, n = r[2], r[5] end
    n = tonumber(n) or 0
    if n > bestN then best, bestN, bestName = i, n, type(name) == "string" and name or nil end
  end
  role = { key = roles[best] or roles[0], tree = bestName }
  return role
end

-- what the game says about item x (an id or a link), kept for the session: { id, link, name, loc, classID, sub, req }
-- or nil while the game hasn't it (asked for: Upgrade.Pending)
local facts, pending = {}, {}
local listening
local function listen()
  if listening then return end
  listening = true
  ns.On("GET_ITEM_INFO_RECEIVED", function(id)
    id = tonumber(id)
    if id and pending[id] then pending[id] = nil; ns.Fire("FR_GEAR_INFO", id) end
  end)
end
function Upgrade.Facts(id)
  local f = facts[id]
  if f then return f end
  local name, link, quality, _, req, _, _, _, loc, _, _, _, _, bind = itemInfo(id)
  if type(name) ~= "string" or name == "" then
    pending[id] = true
    listen()
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return nil
  end
  pending[id] = nil
  local _, _, _, loc2, _, classID, sub = instant(id)
  f = { id = id, link = type(link) == "string" and link or ("item:" .. id), name = name, loc = (loc ~= "" and loc) or loc2 or "",
    classID = classID, sub = sub, req = tonumber(req) or 0, quality = tonumber(quality), bind = tonumber(bind) }
  facts[id] = f
  return f
end
function Upgrade.Pending() return pending end

-- can your class use it (and your level)?
function Upgrade.Usable(f)
  if not f then return false end
  if f.req > level() then return false end
  local cls = class() or ""
  if f.classID == 4 then
    local sub = f.sub or 0
    if sub >= 1 and sub <= 4 and f.loc ~= "INVTYPE_CLOAK" then return sub <= (Upgrade.ARMOR[cls] or 1) end
    local who = Upgrade.ARMOR_FOR[sub]
    if who then return who[cls] == true end
    return true
  elseif f.classID == 2 then
    local sub = f.sub or -1
    if sub == 14 or sub == 20 then return true end
    if (Upgrade.WEAPONS[cls] or {})[sub] then return true end
    local spell = Upgrade.WEAPON_SKILL[sub]
    return spell ~= nil and (call(IsPlayerSpell, spell) or call(IsSpellKnown, spell)) == true
  end
  return true
end

-- an item's worth by your weights (its link: a worn one carries its random suffix)
local function score(link, loc, sub, w)
  local st = stats(link)
  if type(st) ~= "table" then return 0 end
  local s = 0
  for k, v in pairs(st) do
    if type(v) == "number" then
      if k == "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" then s = s + v * ((RANGED[loc] and (w.rdps or 0)) or (w.dps or 0))
      else s = s + v * (w[k] or 0) end
    end
  end
  return s
end
local scores = {}
function Upgrade.Score(f)
  local s = scores[f.id]
  if s then return s end
  s = score(f.link, f.loc, f.sub, Upgrade.WEIGHTS[Upgrade.Role().key] or Upgrade.WEIGHTS.melee)
  scores[f.id] = s
  return s
end

-- what you wear: { [slot] = { score, loc } }, read once per change of your gear
local worn
local function wornSlot(slot)
  worn = worn or {}
  local e = worn[slot]
  if e then return e end
  local link = call(GetInventoryItemLink, "player", slot)
  if type(link) ~= "string" or link == "" then e = { score = 0, loc = "" }
  else
    local _, _, _, loc, _, _, sub = instant(link)
    e = { score = score(link, loc, sub, Upgrade.WEIGHTS[Upgrade.Role().key] or Upgrade.WEIGHTS.melee), loc = loc or "" }
  end
  worn[slot] = e
  return e
end
-- what f would replace: its worth, or nil when it can't go in (an off hand beside a two-hander)
local function replaces(f)
  local loc = f.loc
  if loc == "INVTYPE_2HWEAPON" then return wornSlot(16).score + wornSlot(17).score end
  if OFFHAND[loc] then
    if wornSlot(16).loc == "INVTYPE_2HWEAPON" then return nil end
    return wornSlot(17).score
  end
  if loc == "INVTYPE_WEAPON" then
    -- (a one-hander: the main hand, or the off hand's weapon when it is the weaker of two)
    local mh, oh = wornSlot(16), wornSlot(17)
    if oh.loc == "INVTYPE_WEAPON" or oh.loc == "INVTYPE_WEAPONOFFHAND" then return math.min(mh.score, oh.score) end
    return mh.score
  end
  local slots = Upgrade.SLOTS[loc]
  if not slots then return nil end
  local low
  for _, slot in ipairs(slots) do local s = wornSlot(slot).score; low = (low and low < s) and low or s end
  return low
end

-- does item id beat what you wear, by the weights? -> true/false and its gain (a share over what it replaces), or nil
-- (the game hasn't the item yet)
function Upgrade.Judge(id)
  local f = Upgrade.Facts(id)
  if not f then return nil end
  if not Upgrade.SLOTS[f.loc] or not Upgrade.Usable(f) then return false, 0 end
  local have = replaces(f)
  if not have then return false, 0 end
  local s = Upgrade.Score(f)
  local gain = s - have
  if s <= 0 or gain < Upgrade.MIN_GAIN or gain < have * Upgrade.MIN_SHARE then return false, 0 end
  return true, gain / math.max(have, 1)
end
-- the slot's name in your language (the game's word for the item's equip location: INVTYPE_ROBE -> "Chest")
function Upgrade.SlotName(f)
  local g = f and f.loc ~= "" and _G[f.loc]
  return type(g) == "string" and g ~= "" and g or nil
end

function Upgrade.ForgetGear() worn = nil end
function Upgrade.ForgetTalents() role, scores, worn = nil, {}, nil end
function Upgrade.ForgetAll() facts, pending, scores, role, worn = {}, {}, {}, nil, nil end -- (tests)
ns.On("PLAYER_EQUIPMENT_CHANGED", Upgrade.ForgetGear)
for _, e in ipairs({ "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE" }) do ns.On(e, function() Upgrade.ForgetTalents(); if ns.Bis then ns.Bis.Forget() end end) end
