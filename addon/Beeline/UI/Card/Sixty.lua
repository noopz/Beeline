-- The card at level 60. No time anywhere ("at 60 you're bored"): counts, places and plain reasons only. As while
-- leveling, the card is one thing to do:
--   the pick   - Endgame.lua's best candidate, held until it's done (card commitment): the headline is the action and
--                its place ("Run Scholomance", "Finish 2 quests in Western Plaguelands", "Continue Dreadsteed in
--                Burning Steppes"), one line under it with at most three payoffs ("Skeleton Key step - 3 upgrades -
--                Dreadsteed step"), a strip of the items it pays (the game's icons; hover: the game's tooltip with the
--                compare tooltip), Go (its trip, or your log's quests) and Something else (the next-best pick). Why this
--                one is behind the header's "?" (Card.PickHelp); every pick ranked is in the Level 60 window ("All
--                picks"); "I'm done" tucks the card away.
--   Clear my log (ClearLog.reviewing: right after you start it, and from the footer's Log button) - the zones to do and
--                how many quests each, then "Drop these?": a row per quest not worth it, its reason, Keep and Drop;
--                Go (on to the route) and Undo (the last Keep or Drop).
local _, ns = ...
local Style = ns.Style
local C = Style.C
local Card = ns.Card
local f

Card.SIXTY_ZONES = 6 -- zone lines at most on the overview ("+2 more zones" under them)
Card.SIXTY_DROPS = 4 -- drop rows at most at a time (the next come up as you answer)
Card.PICK_ICON = 24  -- the payout icons' size
Card.PICK_SEP = "  \194\183  " -- between the payoffs on the line under the headline (a middle dot)

-- shown when wanted (the fill's say), and only on an expanded card: a collapsed card is tucked away ("I'm done") -
-- Card.LayoutSixty shows them again on expanding, with no refill (the finished card is filled once: Card.UpdateInner)
local function want(x, on) x.sixWant = on and true or false; x:SetShown(x.sixWant) end
local function each(cur, fn)
  for _, t in ipairs({ cur.sixLines or {}, cur.sixDrops or {}, cur.pickIcons or {} }) do for _, x in pairs(t) do fn(x) end end
  if cur.sixGo then fn(cur.sixGo); fn(cur.sixUndo); fn(cur.sixHead) end
  if cur.pickGo then fn(cur.pickGo); fn(cur.pickElse); fn(cur.pickAll); fn(cur.pickDone) end
end

local function line(k)
  local cur = f.cur
  cur.sixLines = cur.sixLines or {}
  local l = cur.sixLines[k]
  if l then return l end
  l = Style.Text(cur, 11, C.sub); l:SetWordWrap(false); l:Hide()
  cur.sixLines[k] = l
  return l
end
local function dropRow(k)
  local cur = f.cur
  cur.sixDrops = cur.sixDrops or {}
  local r = cur.sixDrops[k]
  if r then return r end
  r = CreateFrame("Frame", nil, cur); r:SetHeight(32)
  r.drop = Style.Button(r, "Drop", 44, 18, function(self) local it = self:GetParent().it; if it then ns.ClearLog.Drop(it.q, it.name) end end,
    "Leave it out. Asks whether to remove it from your quest log too.", C.bad, 10)
  r.drop:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -2)
  r.keep = Style.Button(r, "Keep", 44, 18, function(self) local it = self:GetParent().it; if it then ns.ClearLog.Keep(it.q) end end,
    "Do it anyway: it joins the route.", C.good, 10)
  r.keep:SetPoint("RIGHT", r.drop, "LEFT", -6, 0)
  r.name = Style.Text(r, 11, C.text); r.name:SetPoint("TOPLEFT", 0, -1); r.name:SetPoint("RIGHT", r.keep, "LEFT", -6, 0); r.name:SetWordWrap(false)
  r.why = Style.Text(r, 10, C.dim); r.why:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3); r.why:SetPoint("RIGHT", r.keep, "LEFT", -6, 0); r.why:SetWordWrap(false)
  r:Hide()
  cur.sixDrops[k] = r
  return r
end
-- the payout strip's icon k (made when first needed)
local function icon(k)
  local cur = f.cur
  cur.pickIcons = cur.pickIcons or {}
  local b = cur.pickIcons[k]
  if b then return b end
  b = Style.ItemIcon(cur, Card.PICK_ICON)
  b.onEnter = function() Card.Hover(true) end
  b.onLeave = function() Card.Hover(false) end
  b:Hide()
  cur.pickIcons[k] = b
  return b
end
local function fit(b, pad) b:SetWidth(math.ceil(b.label:GetStringWidth()) + pad) end

-- the frames, made with the card
function Card.BuildSixty(frame)
  f = frame
  local cur = f.cur
  cur.sixGo = Style.Button(cur, "Start", 50, 18, function() ns.ClearLog.Review(false) end, "On to the quests worth doing, nearest first. The ones you didn't keep stay in your log, off the route.", C.good, 11)
  fit(cur.sixGo, 24)
  cur.sixUndo = Style.Button(cur, "Undo", 50, 18, function() ns.ClearLog.Undo() end, "Take back your last Keep or Drop.", C.dim, 11)
  fit(cur.sixUndo, 18)
  cur.sixGo:Hide(); cur.sixUndo:Hide()
  cur.sixHead = Style.Text(cur, 11, C.gold); cur.sixHead:SetWordWrap(false); cur.sixHead:Hide()
  -- the pick's buttons: Go, Something else; quiet links at the right: All picks, I'm done
  cur.pickGo = Style.Button(cur, "Go", 54, 20, function() ns.Endgame.Go(cur.pick) end,
    "Gets you a route for it: what to pick up on the way, where it is, then the hand-ins (your log: its quests worth finishing, nearest first). Your plan is kept.", C.good, 12)
  fit(cur.pickGo, 30)
  cur.pickElse = Style.Button(cur, "Something else", 110, 20, function() ns.Endgame.Next() end,
    "Shows the next-best pick instead. This one comes back when you've passed over the rest.", C.sub, 11)
  fit(cur.pickElse, 22)
  cur.pickAll = Style.Button(cur, "All picks", 60, 16, function() if ns.Plan60 then ns.Plan60.Show() end end,
    "Opens the Level 60 window: everything worth doing, best first, with filters.", C.dim, 10)
  fit(cur.pickAll, 10)
  cur.pickDone = Style.Button(cur, "I'm done", 60, 16, function() ns.ClearLog.Done() end, "Tucks the card away. Its expand button brings it back.", C.dim, 10)
  fit(cur.pickDone, 10)
  for _, b in ipairs({ cur.pickGo, cur.pickElse, cur.pickAll, cur.pickDone }) do b:Hide() end
end
function Card.HideSixty()
  local cur = f and f.cur
  if not cur then return end
  cur.six, cur.pick = nil, nil
  each(cur, function(x) want(x, false) end)
end

-- the card's pick (Endgame.Pick: held until it's done or you ask for something else). title / detail: the card's text
-- lines, look(color, glyph): its mark
function Card.FillPick(title, detail, look)
  local E = ns.Endgame
  local cur = f.cur
  cur.six = "pick"
  local c = E.Pick()
  cur.pick = c
  if not c then
    look(C.good, "icon-check")
    title:SetText("All done at 60")
    detail:SetText("Nothing in your plan is left worth a trip.")
    want(cur.pickDone, true)
    return
  end
  look(Style.BadgeColor(c.kind), Style.BadgeGlyph(c.kind))
  title:SetText(c.headline)
  -- (one line: the payoffs that fit, strongest first - the rest are behind the "?")
  local room = (f:GetWidth() or ns.db.cardWidth) - Card.PAD - (Card.LPAD or Card.PAD) - 94
  detail:SetWidth(0)
  local n0 = #c.pay
  repeat
    local parts = {}
    for k = 1, n0 do parts[k] = c.pay[k] end
    detail:SetText(table.concat(parts, Card.PICK_SEP))
    n0 = n0 - 1
  until n0 < 1 or (detail:GetStringWidth() or 0) <= room
  local n = math.min(#c.items, ns.Endgame.ICONS)
  for k = 1, n do
    local it = c.items[k]
    local b = icon(k)
    Style.SetItemIcon(b, it.id, it.kind == "up")
    want(b, true)
  end
  for k = n + 1, #(cur.pickIcons or {}) do want(cur.pickIcons[k], false) end
  want(cur.pickGo, true); want(cur.pickElse, #E.Ranked() > 1); want(cur.pickAll, true); want(cur.pickDone, true)
end
-- the pick's signature: the card fills again when it changes (Card.UpdateInner)
function Card.PickSig()
  local p = ns.char and ns.char.pick60
  return tostring(p and p.key) .. ":" .. tostring(ns.Endgame and #ns.Endgame.Ranked() or 0)
end
-- the header's "?" on the pick: why this one, part by part, and how the plan ranks
function Card.PickHelp(owner)
  local c = f and f.cur and f.cur.pick
  GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
  GameTooltip:SetText(c and ("Why " .. c.headline .. "?") or "Level 60", C.gold[1], C.gold[2], C.gold[3])
  for _, l in ipairs(ns.Endgame.Explain(c)) do local col = C[l[2]] or C.sub; GameTooltip:AddLine(l[1], col[1], col[2], col[3], true) end
  GameTooltip:Show()
end

-- the first step of finishing what's left: the quests that look not worth doing, each with Keep and Drop
function Card.FillReview(title, detail)
  local CL = ns.ClearLog
  local b = CL.Build()
  local cur = f.cur
  cur.six = "review"
  local n = #b.drop
  if n > 0 then
    title:SetText("Before you start")
    detail:SetText(n == 1 and "This one looks not worth doing. Keep it if you want it." or (n .. " look not worth doing. Keep any you want."))
  else
    -- (nothing to decide - the footer's Log: what's left, zone by zone)
    title:SetText("Finish what's left")
    detail:SetText(#b.route > 0 and CL.LeftText() or "Nothing worth doing is left")
    for k, z in ipairs(b.zones) do
      if k > Card.SIXTY_ZONES then
        local l = line(k); l:SetText("+" .. (#b.zones - Card.SIXTY_ZONES) .. " more zones"); l:SetTextColor(unpack(C.dim)); want(l, true)
        break
      end
      local l = line(k)
      l:SetText(Style.ShortZone(z.name) .. "  " .. Style.Hex(C.gold) .. z.n .. "|r")
      l:SetTextColor(unpack(C.sub)); want(l, true)
    end
  end
  if #b.drop > 0 then
    cur.sixHead:SetText("Not worth it?"); want(cur.sixHead, true)
    for k = 1, math.min(#b.drop, Card.SIXTY_DROPS) do
      local it = b.drop[k]
      local r = dropRow(k)
      r.it = it
      r.name:SetText(it.name)
      r.why:SetText(it.why .. ((#it.good > 0) and (" - " .. table.concat(it.good, ", ")) or ""))
      want(r, true)
    end
    if #b.drop > Card.SIXTY_DROPS then local l = line(Card.SIXTY_ZONES + 2); l:SetText("+" .. (#b.drop - Card.SIXTY_DROPS) .. " more"); l:SetTextColor(unpack(C.dim)); want(l, true) end
  end
  want(cur.sixGo, true)
  want(cur.sixUndo, CL.last ~= nil)
end

-- the parts under the headline: Card.Layout's part (x0: the text's left edge), -> y below them
function Card.LayoutSixty(cur, x0, y)
  local col = ns.db.collapsed
  each(cur, function(x) x:SetShown(x.sixWant == true and not col) end)
  if not cur.six or col then return y end
  if cur.six == "pick" then
    -- the payout strip, then Go and Something else, the quiet links at the right
    local icons = cur.pickIcons or {}
    local x, any = x0, false
    for _, b in ipairs(icons) do
      if b:IsShown() then
        if not any then y = y + 8; any = true end
        b:ClearAllPoints(); b:SetPoint("TOPLEFT", cur, "TOPLEFT", x, -y)
        x = x + Card.PICK_ICON + 6
      end
    end
    if any then y = y + Card.PICK_ICON end
    y = y + 10
    local left = cur.pickGo:IsShown() and cur.pickGo or nil
    if left then
      cur.pickGo:ClearAllPoints(); cur.pickGo:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -y)
      if cur.pickElse:IsShown() then cur.pickElse:ClearAllPoints(); cur.pickElse:SetPoint("LEFT", cur.pickGo, "RIGHT", 6, 0) end
    end
    cur.pickDone:ClearAllPoints(); cur.pickDone:SetPoint("TOPRIGHT", cur, "TOPRIGHT", 0, -(y + 2))
    if cur.pickAll:IsShown() then cur.pickAll:ClearAllPoints(); cur.pickAll:SetPoint("RIGHT", cur.pickDone, "LEFT", -4, 0) end
    return y + 20
  end
  local lines = cur.sixLines or {}
  local first = true
  for k = 1, Card.SIXTY_ZONES + 1 do
    local l = lines[k]
    if l and l:IsShown() then
      y = y + (first and 8 or 2); first = false
      l:ClearAllPoints(); l:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -y); l:SetPoint("RIGHT", cur, "RIGHT", 0, 0)
      y = y + 14
    end
  end
  if cur.sixHead:IsShown() then
    y = y + 10
    cur.sixHead:ClearAllPoints(); cur.sixHead:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -y); y = y + 16
    for _, r in ipairs(cur.sixDrops or {}) do
      if r:IsShown() then
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -(y + 2)); r:SetPoint("RIGHT", cur, "RIGHT", 0, 0)
        y = y + 2 + 32
      end
    end
    local more = lines[Card.SIXTY_ZONES + 2]
    if more and more:IsShown() then more:ClearAllPoints(); more:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -y); y = y + 14 end
  end
  if cur.sixGo:IsShown() then
    y = y + 10
    cur.sixGo:ClearAllPoints(); cur.sixGo:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -y)
    if cur.sixUndo:IsShown() then cur.sixUndo:ClearAllPoints(); cur.sixUndo:SetPoint("LEFT", cur.sixGo, "RIGHT", 8, 0) end
    y = y + 18
  end
  return y
end

-- the pick moved on (Something else, a pick chosen in the window, the list worked out again): the card fills again
ns.On("FR_ENDGAME", function() if f and f.cur.six == "pick" and ns.Card.Update then ns.Card.Update() end end)
