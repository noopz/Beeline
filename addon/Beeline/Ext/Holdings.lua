-- What you already own: an upgrade you already have isn't one to go and get (Bis.Dungeon leaves it out, the "?" says
-- where it is). The first answer there:
--   LOF (LootOptimizer Forever, its global LOF): its Holdings, every character of yours on this realm and faction -
--     LOF_DB.holdings.scopes[LOF.Resolver.Holdings.GetScopeKey()].chars[name].loc.{bag,bank,mail}["<itemID>[:suffix]"] =
--     { n, b = 1 when bound }. Yours anywhere; an alt's only when not bound (it can be sent to you).
--   Syndicator (its public API, Syndicator.API): your character's bags, bank and mail (its raw record:
--     GetCharacter(GetCurrentCharacter()), item records { itemID, isBound }); an alt's unbound ones the same way.
--   The game: GetItemCount(id, true) - your bags and bank.
-- Read when asked; an index of everything owned, built once and kept until their data changes (LOF's
-- Holdings.GetDataVersion() moving, Syndicator's BagCacheUpdate / MailCacheUpdate), or your bags change.
local _, ns = ...
local Ext = ns.Ext
local H = {}
ns.Holdings = H

H.LOF, H.SYN = "LOF", "Syndicator"
local function call(fn, ...) if type(fn) ~= "function" then return nil end local r = { pcall(fn, ...) }; if not r[1] then return nil end return unpack(r, 2) end

-- LOF's holdings resolver and its data, checked
local function lof()
  if Ext.IsOff(H.LOF) or not Ext.Loaded("LOF") then return nil end
  local L = Ext.Get("LOF")
  local R = Ext.Field(L, "Resolver", "Holdings")
  if type(Ext.Field(L, "db")) ~= "table" then return nil end -- (not initialised yet: ask again later)
  if type(R) ~= "table" or type(R.GetScopeKey) ~= "function" or type(R.GetPlayerName) ~= "function" then Ext.Off(H.LOF, "no LOF.Resolver.Holdings"); return nil end
  return R
end
local function syn()
  if Ext.IsOff(H.SYN) or not Ext.Loaded("Syndicator") then return nil end
  local A = Ext.Field(Ext.Get("Syndicator"), "API")
  if type(A) ~= "table" or type(A.GetCurrentCharacter) ~= "function" or type(A.GetCharacter) ~= "function" or type(A.GetAllCharacters) ~= "function" then
    Ext.Off(H.SYN, "no Syndicator.API"); return nil
  end
  if type(A.IsReady) == "function" and not call(A.IsReady) then return nil end
  return A
end
-- which one answers now: "LOF", "Syndicator" or nil (the game only)
function H.Source() if lof() then return H.LOF end if syn() then return H.SYN end return nil end

-- the index: [itemID] = { where = "bank" | "bags" | "mail" | <an alt's name> }
local index, indexVer, hooked
local function forget() index = nil end
H.Forget = forget
ns.On("BAG_UPDATE_DELAYED", forget)
ns.On("PLAYER_EQUIPMENT_CHANGED", forget)
local function hookSyn()
  if hooked then return end
  local reg = Ext.Field(Ext.Get("Syndicator"), "CallbackRegistry")
  if type(reg) ~= "table" or type(reg.RegisterCallback) ~= "function" then return end
  for _, e in ipairs({ "BagCacheUpdate", "MailCacheUpdate", "CharacterDeleted" }) do pcall(reg.RegisterCallback, reg, e, forget, H) end
  hooked = true
end

local WHERE = { bag = "bags", bank = "bank", mail = "mail" }
local function fromLof(R)
  local idx = {}
  local ok, err = pcall(function()
    local scope = R.GetScopeKey()
    local me = R.GetPlayerName()
    local chars = Ext.Field(Ext.Get("LOF"), "db").holdings.scopes[scope].chars
    for name, node in pairs(chars) do
      local loc = type(node) == "table" and node.loc
      if type(loc) == "table" then
        for k, where in pairs(WHERE) do
          for key, e in pairs(type(loc[k]) == "table" and loc[k] or {}) do
            local id = tonumber(tostring(key):match("^(%d+)"))
            if id and type(e) == "table" and (tonumber(e.n) or 0) > 0 then
              if name == me then idx[id] = { where = where }
              elseif not e.b and not idx[id] then idx[id] = { where = name } end
            end
          end
        end
      end
    end
  end)
  if not ok then Ext.Off(H.LOF, err); return nil end
  return idx
end
local function fromSyn(A)
  hookSyn()
  local idx = {}
  local ok, err = pcall(function()
    local me = A.GetCurrentCharacter()
    for _, key in ipairs(A.GetAllCharacters() or {}) do
      local c = A.GetCharacter(key)
      if type(c) == "table" then
        local name = (type(c.details) == "table" and c.details.character) or key
        local function slots(t, where)
          for _, bag in pairs(type(t) == "table" and t or {}) do
            for _, it in pairs(type(bag) == "table" and bag or {}) do
              local id = type(it) == "table" and tonumber(it.itemID)
              if id then
                if key == me then idx[id] = { where = where }
                elseif not it.isBound and not idx[id] then idx[id] = { where = name } end
              end
            end
          end
        end
        slots(c.bags, "bags"); slots(c.bank, "bank")
        slots({ c.mail }, "mail")
      end
    end
  end)
  if not ok then Ext.Off(H.SYN, err); return nil end
  return idx
end

-- do you own item id already? -> where ("bags", "bank", "mail", "yours" (bags or bank) or an alt's name) and who said so ("LOF", "Syndicator",
-- nil: the game), or nil
function H.Owned(id)
  local R = lof()
  local ver = R and call(R.GetDataVersion) or nil
  if index and R and ver ~= indexVer then index = nil end
  if not index then
    local src
    if R then index, src = fromLof(R), H.LOF; indexVer = ver end
    if not index then local A = syn(); if A then index, src = fromSyn(A), H.SYN end end
    index = index or {}
    index.src = src
  end
  local e = index[id]
  if e then return e.where, index.src end
  local n = call(Ext.Get("GetItemCount"), id, true)
  if (tonumber(n) or 0) > 0 then return "yours", nil end
  return nil
end
-- where, in words: "in your bank", "on Alt"
local WORDS = { bags = "in your bags", bank = "in your bank", mail = "in your mail", yours = "in your bags or bank" }
function H.Words(where) return WORDS[where] or ("on " .. tostring(where)) end

Ext.Help({ key = H.LOF, name = "LootOptimizer Forever", order = 3, has = function() return H.Source() == H.LOF end,
  what = "skips upgrades you already own; its stat weights", gear = true })
