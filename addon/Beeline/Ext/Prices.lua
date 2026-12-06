-- Auctionator, when it is there: what a run's bind-on-equip boss drops sell for, as a modest "gold" payoff of the run
-- (Endgame.lua: the drops' prices over each boss's item count, summed - one boss item each kill, chances even). Read
-- through its public API, Auctionator.API.v1.GetAuctionPriceByItemID("Beeline", itemID) (copper, or nil: never seen);
-- kept per item for the session, dropped when it says its prices changed (RegisterForDBUpdate). Bind on equip is the
-- game's (GetItemInfo's bindType 2).
local _, ns = ...
local Ext = ns.Ext
local P = {}
ns.Prices = P

P.ADDON, P.SOURCE, P.CALLER = "Auctionator", "Auctionator", "Beeline"
local KEY = "Auctionator"

local function api()
  if Ext.IsOff(KEY) or not Ext.Loaded(P.ADDON) then return nil end
  local A = Ext.Field(Ext.Get("Auctionator"), "API", "v1")
  if type(A) ~= "table" or type(A.GetAuctionPriceByItemID) ~= "function" then Ext.Off(KEY, "no Auctionator.API.v1"); return nil end
  return A
end
function P.Has() return api() ~= nil end

local cache, hooked = {}, false
local gen = 0
function P.Gen() return gen end
function P.Forget() cache = {}; gen = gen + 1 end
-- item id's price on the auction house (copper), or nil
function P.Price(id)
  local c = cache[id]
  if c ~= nil then return c or nil end
  local A = api()
  if not A then return nil end
  if not hooked and type(A.RegisterForDBUpdate) == "function" then
    hooked = pcall(A.RegisterForDBUpdate, P.CALLER, function() P.Forget(); if ns.Endgame then ns.Endgame.Forget() end end)
  end
  local ok, v = pcall(A.GetAuctionPriceByItemID, P.CALLER, id)
  if not ok then Ext.Off(KEY, v); return nil end
  v = tonumber(v)
  cache[id] = (v and v > 0) and v or false
  return cache[id] or nil
end
-- copper as "12g" / "45s"
function P.Gold(copper)
  if (copper or 0) >= 10000 then return math.floor(copper / 10000 + 0.5) .. "g" end
  return math.max(1, math.floor((copper or 0) / 100 + 0.5)) .. "s"
end

Ext.Help({ key = KEY, name = "Auctionator", order = 7, has = P.Has,
  what = "what a run's BoE drops sell for" })
