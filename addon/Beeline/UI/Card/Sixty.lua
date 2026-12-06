-- The card at level 60 (ClearLog.lua): "What now?" and the log's overview while you clear it. No time anywhere ("at 60
-- you're bored"): counts and places only. Kept short: a headline, one line under it, rows to click.
--   What now?  - the endgame hub (Hub.lua): Finish what's left ("14 quests in 4 zones"), then a row per section that has
--                something - Dungeons, Attunements, Class quests, Special rewards (each opens its side trips view: the items, a
--                count, where, why; pick one for its route) - and I'm done (the card tucked away). The rows: the
--                hub's sections at 2-5, I'm done always the last. After clearing: "All done - what now?".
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

-- shown when wanted (the fill's say), and only on an expanded card: a collapsed What now? is tucked away ("I'm done") -
-- Card.LayoutSixty shows them again on expanding, with no refill (the finished card is filled once: Card.UpdateInner)
local function want(x, on) x.sixWant = on and true or false; x:SetShown(x.sixWant) end
local function each(cur, fn)
  for _, t in ipairs({ cur.sixOpts or {}, cur.sixLines or {}, cur.sixDrops or {} }) do for _, x in pairs(t) do fn(x) end end
  if cur.sixGo then fn(cur.sixGo); fn(cur.sixUndo); fn(cur.sixHead) end
end

local function option(k)
  local cur = f.cur
  cur.sixOpts = cur.sixOpts or {}
  local r = cur.sixOpts[k]
  if r then return r end
  r = CreateFrame("Button", nil, cur); r:SetHeight(36)
  r.bgParts = Style.RowBg(r, 8, 0.05)
  r.edge = Style.RowEdge(r, 2, 2, 5)
  Style.Highlight(r, 0.08, C.gold, 2)
  r.name = Style.Text(r, 13, C.text, "OUTLINE"); r.name:SetPoint("TOPLEFT", 12, -5); r.name:SetWordWrap(false)
  r.sub = Style.Text(r, 10, C.dim); r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3); r.sub:SetPoint("RIGHT", -10, 0); r.sub:SetWordWrap(false)
  r:SetScript("OnClick", function(self) if self.run and self.enabled then self.run() end end)
  r:SetScript("OnEnter", function(self)
    Card.Hover(true)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(self.tip[1], 1, 1, 1)
    if self.tip[2] then GameTooltip:AddLine(self.tip[2], 0.72, 0.76, 0.84, true) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide(); Card.Hover(false) end)
  r:Hide()
  cur.sixOpts[k] = r
  return r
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

-- the frames, made with the card
function Card.BuildSixty(frame)
  f = frame
  local cur = f.cur
  cur.sixGo = Style.Button(cur, "Start", 50, 18, function() ns.ClearLog.Review(false) end, "On to the quests worth doing, nearest first. The ones you didn't keep stay in your log, off the route.", C.good, 11)
  cur.sixGo:SetWidth(math.ceil(cur.sixGo.label:GetStringWidth()) + 24)
  cur.sixUndo = Style.Button(cur, "Undo", 50, 18, function() ns.ClearLog.Undo() end, "Take back your last Keep or Drop.", C.dim, 11)
  cur.sixUndo:SetWidth(math.ceil(cur.sixUndo.label:GetStringWidth()) + 18)
  cur.sixGo:Hide(); cur.sixUndo:Hide()
  cur.sixHead = Style.Text(cur, 11, C.gold); cur.sixHead:SetWordWrap(false); cur.sixHead:Hide()
end
function Card.HideSixty()
  local cur = f and f.cur
  if not cur then return end
  cur.six = nil
  for _, t in ipairs({ cur.sixOpts or {}, cur.sixLines or {}, cur.sixDrops or {} }) do for _, x in pairs(t) do want(x, false) end end
  if cur.sixGo then want(cur.sixGo, false); want(cur.sixUndo, false); want(cur.sixHead, false) end
end

local function fillOption(k, name, sub, run, tip, enabled)
  local r = option(k)
  r.name:SetText(name); r.sub:SetText(sub or ""); r.run, r.tip, r.enabled = run, tip, enabled ~= false
  r.name:SetTextColor(unpack(r.enabled and C.text or C.dim))
  -- (the first row shown in green: Finish what's left, or the hub's first section with an empty log)
  local first = true
  for j = 1, k - 1 do local o = f.cur.sixOpts and f.cur.sixOpts[j]; if o and o.sixWant then first = false end end
  local c = (first and r.enabled) and C.good or C.dim
  r.edge:SetVertexColor(c[1], c[2], c[3], first and 0.9 or 0.3)
  Style.SetRowBg(r.bgParts, 0.04)
  want(r, true)
end
-- What now? (cleared: the log cleared). title / detail: the card's own text lines
function Card.FillWhatNow(title, detail, cleared)
  local CL = ns.ClearLog
  local b = CL.Build()
  title:SetText(Style.Hex(C.gold) .. (cleared and "All done - what now?" or "Level 60 - what now?") .. "|r")
  detail:SetText(cleared and "Nothing worth doing is left in your log." or "You made it! Pick one:")
  f.cur.six = "whatnow"
  -- (an empty log: no row - a section with nothing in it has none)
  if b.count > 0 then
    fillOption(1, "Finish what's left", CL.Preview(), CL.Start, { "Finish what's left", "Takes you through the quests still in your log, nearest first. If some look not worth doing, it lists them first so you can drop them - or keep them." })
  else want(option(1), false) end
  -- (the hub's sections: a row each that has something, its line the counts and places - Hub.Line)
  local H = ns.Hub
  for k, row in ipairs(H.ROWS) do
    if H.Has(row.key) then fillOption(k + 1, row.name, H.Line(row.key), function() H.Open(row.key) end, { row.name, row.tip })
    else want(option(k + 1), false) end
  end
  fillOption(#H.ROWS + 2, "I'm done", "Tuck the card away", CL.Done, { "I'm done", "Collapses the card. Its expand button brings it back." })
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

-- the rows under the headline: Card.Layout's part (x0: the text's left edge), -> y below them
function Card.LayoutSixty(cur, x0, y)
  local col = ns.db.collapsed
  each(cur, function(x) x:SetShown(x.sixWant == true and not col) end)
  if not cur.six or col then return y end
  local firstOpt = true
  for _, r in ipairs(cur.sixOpts or {}) do
    if r:IsShown() then
      local gap = firstOpt and 10 or 5; firstOpt = false
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", cur, "TOPLEFT", x0 - 6, -(y + gap)); r:SetPoint("RIGHT", cur, "RIGHT", 0, 0)
      y = y + gap + 36
    end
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
