-- Forever Books (the HandyNotes_ForeverBooks plugin), when it is there: the books of Forever's library you haven't found
-- yet, as one Fun candidate ("Find books in <zone>"). It has no API; Beeline reads what it hands HandyNotes, both public:
--   its options table (AceConfigRegistry's "HandyNotes" -> args.plugins.args.ForeverBooks.args.collection.args): one
--     toggle a book, .name its title (its own strings), .get() found or not;
--   its map pins (HandyNotes.plugins.ForeverBooks:GetNodes2(uiMapID)): a pin with a book still to find has its own icon,
--     one with every book found the ready-check tick - so the zones with books left, as its map shows them.
-- Asked when the Level 60 plan is worked out, kept until your bags change (it marks a book found from your bags).
local _, ns = ...
local Ext = ns.Ext
local B = {}
ns.Books = B

B.ADDON, B.SOURCE = "HandyNotes_ForeverBooks", "Forever Books"
B.FOUND_ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"
local KEY = "ForeverBooks"

-- (found once, kept: AceConfigRegistry checks the whole options table on every ask)
local found
local function parts()
  if Ext.IsOff(KEY) or not Ext.Loaded(B.ADDON) then return nil end
  if found then return found[1], found[2] end
  local LS = Ext.Get("LibStub")
  local get = Ext.Field(LS, "GetLibrary")
  local okR, reg = false, nil
  if type(get) == "function" then okR, reg = pcall(get, LS, "AceConfigRegistry-3.0", true) end
  if not okR then reg = nil end
  local HN = Ext.Get("HandyNotes")
  local handler = Ext.Field(HN, "plugins", "ForeverBooks")
  if type(reg) ~= "table" or type(reg.GetOptionsTable) ~= "function" or type(handler) ~= "table" or type(handler.GetNodes2) ~= "function" then
    Ext.Off(KEY, "no HandyNotes plugin ForeverBooks"); return nil
  end
  local ok, opts = pcall(reg.GetOptionsTable, reg, "HandyNotes", "dialog", "Beeline")
  local books = ok and Ext.Field(opts, "args", "plugins", "args", "ForeverBooks", "args", "collection", "args")
  if type(books) ~= "table" then return nil end -- (HandyNotes not set up yet: ask again later)
  found = { books, handler }
  return books, handler
end
function B.Has() return parts() ~= nil end

-- (its toggles: how many books there are, how many not found)
local function count(books)
  local left, total = 0, 0
  for _, t in pairs(books) do
    if type(t) == "table" and type(t.get) == "function" then
      total = total + 1
      if not t.get() then left = left + 1 end
    end
  end
  return left, total
end
local cache, dirty
local gen = 0
-- (a bag change may be a book found: counted again when next asked, the answer dropped only when the count moved)
function B.Gen()
  if dirty and cache then
    dirty = false
    local books = parts()
    local ok, left = false, nil
    if books then ok, left = pcall(count, books) end
    if not ok or left ~= cache.left then cache = nil; gen = gen + 1 end
  end
  return gen
end
function B.Forget() cache = nil; found = nil; gen = gen + 1 end
ns.On("BAG_UPDATE_DELAYED", function() dirty = true end)
-- -> { left, total, zones = { { map, name, pins } } (the most pins with a book left first) }, or nil
function B.State()
  if cache ~= nil then return cache or nil end
  local books, handler = parts()
  if not books then return nil end
  local ok, res = pcall(function()
    local left, total = count(books)
    local zones = {}
    if left > 0 then
      for _, map in ipairs(Ext.Zones()) do
        local n = 0
        local iter, st, v = handler:GetNodes2(map, false)
        if type(iter) == "function" then
          for _ = 1, 200 do
            local coord, _, icon = iter(st, v)
            if coord == nil then break end
            v = coord
            if icon ~= B.FOUND_ICON then n = n + 1 end
          end
        end
        if n > 0 then zones[#zones + 1] = { map = map, name = ns.Util.MapName(map), pins = n } end
      end
      table.sort(zones, function(a, b) if a.pins ~= b.pins then return a.pins > b.pins end return a.map < b.map end)
    end
    return { left = left, total = total, zones = zones }
  end)
  if not ok then Ext.Off(KEY, res); cache = false; return nil end
  if res.total == 0 then cache = false; return nil end
  cache = res
  return res
end

Ext.Help({ key = KEY, name = "HandyNotes: Forever Books", order = 6, has = B.Has,
  what = "the library books left to find" })
