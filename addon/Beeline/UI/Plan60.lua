-- The Level 60 window: one ranked plan in place of the four side trips views (at 60 only; below 60 they stay as they
-- are). Every candidate Endgame.lua finds, best first, with filter chips (All, Keys, Attunements, Class, Fun).
-- A row: its kind's badge, its name, one reason (the strongest), what it pays (the game's item icons, the game's tooltip
-- with the compare tooltip on hover) or, for a chain, its step track (a dot a quest, the current one named and where it
-- is), "?" (why, part by part) and Go. No counts of quests on a row; no time anywhere.
-- A row's click opens its sheet in the same panel: a dungeon's run sheet (Before: the pick-ups and what they need, by
-- place; Inside: by boss, your quests there - in kill order with DungeonJournal, else not; After: the hand-ins), a
-- chain's steps. Back returns to the list. Under the list, without DungeonJournal, one quiet line: what it would add.
-- Cost: drawn when shown (Endgame.Ranked is worked out once per change); redrawn when the plan changes (FR_ENDGAME) -
-- once for a burst.
local _, ns = ...
local Style = ns.Style
local C = Style.C
local Plan60 = {}
ns.Plan60 = Plan60

Plan60.filter = "all"   -- the chip on
Plan60.sheet = nil      -- the candidate whose sheet is open (its key), or nil: the list
local ICON, ROW_ICON = 20, 30
local panel, host, W
local rows, chips = {}, {}

local function plural(n, one, many) return n .. " " .. (n == 1 and one or (many or (one .. "s"))) end
local function atCap() return ns.Hub and ns.Hub.AtCap() end
function Plan60.Shown() return ns.Window.IsShown("plan60") end

----------------------------------------------------------------------------------------------------------------
-- pools: text lines, item icons, dots - handed out in order each draw, the rest hidden
----------------------------------------------------------------------------------------------------------------
local function pool(make)
  local p = { n = 0, list = {} }
  function p.take(parent) p.n = p.n + 1; local x = p.list[p.n]; if not x then x = make(parent); p.list[p.n] = x end; x:Show(); return x end
  function p.reset() for k = 1, #p.list do p.list[k]:Hide() end; p.n = 0 end
  return p
end
local texts, icons, dots, lines, hits
local function text(size, color, flags)
  local fs = texts.take()
  fs:SetFontObject(Style.Font(size, flags)); fs:SetTextColor(color[1], color[2], color[3]); fs:SetWordWrap(false); fs:SetWidth(0)
  if fs.SetMaxLines then fs:SetMaxLines(0) end
  fs:ClearAllPoints()
  return fs
end

----------------------------------------------------------------------------------------------------------------
-- a step track: a dot a quest, done ones filled, the current one bigger in gold, a line through them
----------------------------------------------------------------------------------------------------------------
local function track(parent, tr, x, y, width)
  local n = #tr.steps
  if n == 0 then return 0 end
  local gap = math.min(16, math.max(7, (width - 12) / math.max(1, n - 1)))
  local ln = lines.take(); ln:ClearAllPoints()
  ln:SetPoint("LEFT", parent, "TOPLEFT", x + 4, -(y + 6)); ln:SetSize(math.max(1, gap * (n - 1)), 1)
  Style.Paint(ln, C.dim, 0.5)
  for k, st in ipairs(tr.steps) do
    local d = dots.take()
    local size = st.cur and 11 or 7
    d:SetSize(size, size); d:ClearAllPoints()
    d:SetPoint("CENTER", parent, "TOPLEFT", x + 4 + (k - 1) * gap, -(y + 6))
    if st.done then Style.Paint(d, C.good, 1) elseif st.cur then Style.Paint(d, C.gold, 1) else Style.Paint(d, C.dim, 0.7) end
  end
  return gap * (n - 1) + 12
end
Plan60.Track = track

----------------------------------------------------------------------------------------------------------------
-- the list
----------------------------------------------------------------------------------------------------------------
local function row(k)
  local r = rows[k]
  if r then return r end
  r = CreateFrame("Button", nil, host)
  r:SetWidth(W)
  r.bg = Style.RowBg(r, 10, 0.035)
  r.edge = Style.RowEdge(r, 3, 1, 8)
  Style.Highlight(r, 0.05, C.white, 2)
  r.badge = Style.Badge(r, ROW_ICON); r.badge:SetPoint("TOPLEFT", 12, -10)
  r.name = Style.Text(r, 13, C.text, "OUTLINE"); r.name:SetPoint("TOPLEFT", 52, -9); r.name:SetWordWrap(false)
  r.reason = Style.Text(r, 11, C.gold); r.reason:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -4); r.reason:SetWordWrap(false)
  r.next = Style.Text(r, 10, C.sub); r.next:SetWordWrap(false)
  r.go = Style.Button(r, "Go", 46, 22, function(self) local c = self:GetParent().cand; if c then Plan60.Go(c) end end, nil, C.good, 12)
  r.go:SetPoint("TOPRIGHT", r, "TOPRIGHT", -10, -10)
  r.info = Style.Button(r, "?", 22, 22, nil, nil)
  r.info:SetPoint("RIGHT", r.go, "LEFT", -6, 0)
  r.info:SetScript("OnEnter", function(self) Plan60.Why(self, self:GetParent().cand) end)
  r.info:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r.info:SetScript("OnClick", function(self) Plan60.Why(self, self:GetParent().cand) end)
  r.mine = Style.Pill(r, "ON YOUR CARD", C.good); r.mine:Hide()
  r.icons = {}
  r:SetScript("OnClick", function(self) if self.cand and self.cand.kind ~= "finish" then Plan60.Open(self.cand.key) end end)
  rows[k] = r
  return r
end
local function rowIcon(r, k)
  local b = r.icons[k]
  if not b then b = Style.ItemIcon(r, ICON); r.icons[k] = b end
  return b
end
-- the "?" on a row: why, part by part
function Plan60.Why(owner, c)
  if not c then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(c.headline or c.name, C.gold[1], C.gold[2], C.gold[3])
  for _, l in ipairs(ns.Endgame.Explain(c)) do local col = C[l[2]] or C.sub; GameTooltip:AddLine(l[1], col[1], col[2], col[3], true) end
  GameTooltip:Show()
end
function Plan60.Go(c)
  ns.Endgame.Go(c)
  ns.Window.Hide()
end
-- one candidate's row at yc -> the row's height
local function drawRow(k, c, yc, mineKey)
  local r = row(k)
  r.cand = c
  local col = Style.BadgeColor(c.kind)
  r.edge:SetVertexColor(col[1], col[2], col[3], 0.8)
  Style.PaintBadge(r.badge, c.kind)
  local nameW = W - 52 - 10 - 46 - 6 - 22 - 10
  r.name:SetText(c.name); r.name:SetWidth(0)
  local mine = c.key == mineKey
  if mine then nameW = nameW - (r.mine:GetWidth() + 8) end
  r.name:SetWidth(math.min(nameW, math.ceil(r.name:GetStringWidth() or 0) + 2))
  r.mine:SetShown(mine)
  if mine then r.mine:ClearAllPoints(); r.mine:SetPoint("LEFT", r.name, "RIGHT", 8, 0) end
  r.reason:SetWidth(W - 52 - 96)
  r.reason:SetText(ns.Dungeons.FitLine(r.reason, ns.Endgame.ReasonFor(c, Plan60.filter) or "", W - 52 - 96))
  local y = 9 + 15 + 4 + 13
  -- what it pays (icons) or its step track
  for _, b in ipairs(r.icons) do b:Hide() end
  r.next:Hide()
  if c.track and c.track.cur and (c.kind == "key" or c.kind == "attune" or c.kind == "class") then
    y = y + 6
    local tw = track(r, c.track, 52, y, 120)
    local cur = c.track.cur
    r.next:ClearAllPoints(); r.next:SetPoint("LEFT", r, "TOPLEFT", 52 + tw + 6, -(y + 6))
    r.next:SetWidth(0)
    local room = W - 52 - tw - 6 - 14 - (#c.items > 0 and (ICON + 6) * math.min(#c.items, 2) or 0)
    r.next:SetText(ns.Dungeons.FitLine(r.next, Style.Hex(C.text) .. cur.name .. "|r" .. (cur.zone and ("  " .. Style.Hex(C.dim) .. Style.ShortZone(cur.zone) .. "|r") or ""), room))
    r.next:SetWidth(room); r.next:Show()
    -- (the chain's own payout, the key or amulet, at the end of its line)
    for n = 1, math.min(#c.items, 2) do
      local b = rowIcon(r, n); b:Show()
      Style.SetItemIcon(b, c.items[n].id)
      b:ClearAllPoints(); b:SetPoint("TOPRIGHT", r, "TOPRIGHT", -12 - (n - 1) * (ICON + 6), -(y - 4))
    end
    y = y + 14
  elseif #c.items > 0 then
    y = y + 6
    for n = 1, math.min(#c.items, ns.Endgame.ICONS) do
      local b = rowIcon(r, n); b:Show()
      Style.SetItemIcon(b, c.items[n].id)
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", r, "TOPLEFT", 52 + (n - 1) * (ICON + 5), -y)
    end
    y = y + ICON
  end
  local h = math.max(54, y + 10)
  r:SetHeight(h)
  r:ClearAllPoints(); r:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -yc); r:Show()
  return h
end
local function drawList()
  local list = ns.Endgame.Filter(Plan60.filter)
  local p = ns.char and ns.char.pick60
  local mineKey = p and p.key
  local yc = 30
  host.empty:SetShown(#list == 0)
  if #list == 0 then
    host.empty:ClearAllPoints(); host.empty:SetPoint("TOPLEFT", host, "TOPLEFT", 2, -yc)
    host.empty:SetText(Plan60.filter == "all" and "Nothing in your plan is left worth a trip." or "Nothing of this kind left for you.")
    yc = yc + 24
  end
  for k, c in ipairs(list) do yc = yc + drawRow(k, c, yc, mineKey) + 6 end
  for k = #list + 1, #rows do rows[k]:Hide() end
  -- (without DungeonJournal: one quiet line, what it would add - never on the card)
  if ns.Journal and not ns.Journal.Has() then
    local fs = text(10, C.dim); fs:SetPoint("TOPLEFT", host, "TOPLEFT", 2, -(yc + 2))
    fs:SetText(ns.Dungeons.FitLine(fs, ns.Journal.HINT, W - 4))
    yc = yc + 18
  end
  return yc
end

----------------------------------------------------------------------------------------------------------------
-- a sheet: a dungeon's run sheet, a chain's steps
----------------------------------------------------------------------------------------------------------------
local VERB = { accept = "Pick up", turnin = "Hand in", obj = "Do" }
local function head(t, y, sub)
  local fs = text(12, C.gold, "OUTLINE"); fs:SetPoint("TOPLEFT", host, "TOPLEFT", 2, -y); fs:SetText(t)
  if sub then local s = text(10, C.dim); s:SetPoint("LEFT", fs, "RIGHT", 8, 0); s:SetText(sub) end
  return y + 20
end
local function plain(t, y, size, color, x)
  local fs = text(size or 11, color or C.sub); fs:SetPoint("TOPLEFT", host, "TOPLEFT", x or 14, -y)
  fs:SetText(ns.Dungeons.FitLine(fs, t, W - (x or 14) - 4))
  return y + (size or 11) + 5
end
local function iconRow(list, y, x)
  local n = 0
  for _, it in ipairs(list) do
    n = n + 1
    local b = icons.take(host); b:SetSize(ICON, ICON)
    Style.SetItemIcon(b, it.id)
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", host, "TOPLEFT", (x or 14) + (n - 1) * (ICON + 5), -y)
  end
  return n > 0 and (y + ICON + 6) or y
end
-- The run sheet's places, at most Plan60.PLACE_MAX lines: one zone - its who-and-what lines, the zone in a column of
-- its own on the first (more than PLACE_MAX of them: one line of counts); more zones - a line each, its counts
-- ("Eastern Plaguelands  3 pick-ups, 1 hand-in"), the quests on hover; more zones than lines: the last line "+N more
-- places", them on hover
Plan60.PLACE_MAX = 3
local ZONE_W = 128
local COUNT = { accept = { "pick-up", "pick-ups" }, turnin = { "hand-in", "hand-ins" }, obj = { "thing to do", "things to do" } }
-- a zone's lines: { text } per who-and-kind, and its counts
local function zoneLines(g)
  local lines, counts, order = {}, {}, {}
  for _, n in ipairs(g.npcs) do
    local kinds, by = {}, {}
    for _, r in ipairs(n.rows) do
      local what = r.k == "obj" and (r.text or r.name) or r.name
      local e = by[r.k]
      if not e then e = { k = r.k, names = {}, seen = {} }; by[r.k] = e; kinds[#kinds + 1] = e end
      if not e.seen[what] then
        e.seen[what] = true; e.names[#e.names + 1] = what
        if not counts[r.k] then counts[r.k] = 0; order[#order + 1] = r.k end
        counts[r.k] = counts[r.k] + 1
      end
    end
    for i, e in ipairs(kinds) do
      local who = (i == 1 and n.npc ~= "") and (Style.Hex(C.sub) .. n.npc .. "|r  ") or ""
      local verb = e.k == "obj" and "" or (Style.Hex(C.dim) .. VERB[e.k]:lower() .. "|r  ")
      lines[#lines + 1] = { text = who .. verb .. Style.Hex(C.text) .. table.concat(e.names, ", ") .. "|r", plain = (n.npc ~= "" and (n.npc .. ": ") or "") .. VERB[e.k] .. " " .. table.concat(e.names, ", ") }
    end
  end
  local parts = {}
  for _, k in ipairs(order) do parts[#parts + 1] = counts[k] .. " " .. COUNT[k][counts[k] == 1 and 1 or 2] end
  return lines, table.concat(parts, ", ")
end
-- a line's hover: its tip lines
local function hover(y, tip)
  local h = hits.take(host)
  h:ClearAllPoints(); h:SetPoint("TOPLEFT", host, "TOPLEFT", 14, -y); h:SetSize(W - 18, 15)
  h.tip = tip
end
local function zoneName(z, y)
  local zn = text(11, Style.ZoneColor(z.zone)); zn:SetPoint("TOPLEFT", host, "TOPLEFT", 14, -y)
  zn:SetText(ns.Dungeons.FitLine(zn, Style.ShortZone(z.zone ~= "" and z.zone or "?"), ZONE_W - 8))
end
local function places(gs, y)
  local all = {}
  for k, g in ipairs(gs) do local lines, sum = zoneLines(g); all[k] = { zone = g.zone, lines = lines, sum = sum } end
  local MAX = Plan60.PLACE_MAX
  if #all == 1 then
    local z = all[1]
    zoneName(z, y)
    if #z.lines <= MAX then
      for _, l in ipairs(z.lines) do y = plain(l.text, y, 11, C.text, 14 + ZONE_W) - 1 end
    else
      local fs = text(11, C.sub); fs:SetPoint("TOPLEFT", host, "TOPLEFT", 14 + ZONE_W, -y); fs:SetText(z.sum)
      local tip = { Style.ShortZone(z.zone) }
      for _, l in ipairs(z.lines) do tip[#tip + 1] = l.plain end
      hover(y, tip)
      y = y + 15
    end
    return y + 4
  end
  for i, z in ipairs(all) do
    if i == MAX and #all > MAX then
      local fs = text(11, C.dim); fs:SetPoint("TOPLEFT", host, "TOPLEFT", 14, -y)
      fs:SetText("+" .. (#all - MAX + 1) .. " more places")
      local tip = {}
      for k = i, #all do tip[#tip + 1] = Style.ShortZone(all[k].zone) .. ": " .. all[k].sum end
      hover(y, tip)
      y = y + 15
      break
    end
    zoneName(z, y)
    local fs = text(11, C.sub); fs:SetPoint("TOPLEFT", host, "TOPLEFT", 14 + ZONE_W, -y); fs:SetText(z.sum)
    local tip = { Style.ShortZone(z.zone) }
    for _, l in ipairs(z.lines) do tip[#tip + 1] = l.plain end
    hover(y, tip)
    y = y + 15
  end
  return y + 4
end
local function sheetHeader(c, y)
  host.back:ClearAllPoints(); host.back:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -y); host.back:Show()
  host.sheetGo.cand = c
  host.sheetGo:ClearAllPoints(); host.sheetGo:SetPoint("TOPRIGHT", host, "TOPRIGHT", -2, -y); host.sheetGo:Show()
  local t = text(15, C.text, "OUTLINE"); t:SetPoint("TOPLEFT", host, "TOPLEFT", 2, -(y + 30)); t:SetText(c.name)
  y = y + 30 + 20
  local s = text(11, C.gold); s:SetPoint("TOPLEFT", host, "TOPLEFT", 2, -y)
  if c.kind == "run" then
    -- (the payoffs that fit on the line, strongest first)
    local n = #c.pay
    repeat
      local parts = {}
      for k = 1, n do parts[k] = c.pay[k] end
      s:SetText(table.concat(parts, ns.Card.PICK_SEP))
      n = n - 1
    until n < 1 or (s:GetStringWidth() or 0) <= W - 8
  else s:SetText(c.reason or "") end
  if (s:GetText() or "") ~= "" then y = y + 18 end
  return y + 6
end
local ROW_NAME, ROW_GAP = 20, 4
-- The run sheet, at a glance (about 14 lines before anything folded): what you need first (a line), Before (at most
-- PLACE_MAX lines), Inside - the Plan60.BOSSES bosses with the most for you, a line each: its name, your quest there
-- (one; "+1" for more); in kill order when DungeonJournal gives it; then "+N
-- more bosses" (open on click) and "Anywhere inside" (one line, its quests on hover) -, After (at most PLACE_MAX lines)
-- and the longer chains (one folded line). Where a fact came from is in the row's "?", not here.
Plan60.BOSSES = 5
-- (how much a boss has for you: a step of a side trip most, then a quest)
local function bossValue(b)
  local v = #b.quests * 3
  for _, q in ipairs(b.quests) do if q.step then v = v + 6 end end
  return v
end
local function drawRun(c, y)
  local sh = ns.Endgame.RunSheet(c)
  -- what you need first: a line, the key's icon and its next step
  for k, nd in ipairs(sh.needs) do
    if k > 1 then break end
    local b = nd.items[1] and icons.take(host)
    if b then b:SetSize(16, 16); Style.SetItemIcon(b, nd.items[1].id); b:ClearAllPoints(); b:SetPoint("TOPLEFT", host, "TOPLEFT", 2, -(y - 1)) end
    local x = b and 22 or 2
    local fs = text(11, C.gold); fs:SetPoint("TOPLEFT", host, "TOPLEFT", x, -y)
    fs:SetText(ns.Dungeons.FitLine(fs, "First: " .. nd.name .. (#sh.needs > 1 and (" +" .. (#sh.needs - 1)) or "") .. Style.Hex(C.dim) .. "  next: |r" .. Style.Hex(C.text) .. nd.cur.name .. "|r"
      .. (nd.cur.zone and (Style.Hex(C.dim) .. ", " .. Style.ShortZone(nd.cur.zone) .. "|r") or ""), W - x - 4))
    y = y + 20
  end
  y = head("Before", y, #sh.before == 0 and "nothing to pick up" or nil)
  y = places(sh.before, y)
  y = head("Inside", y, (#sh.inside.bosses > 0 and sh.ordered) and "in kill order" or nil)
  local rest = sh.inside.rest
  if #sh.inside.bosses == 0 and #rest.quests == 0 then y = plain("Nothing of yours in there.", y, 11, C.dim) end
  -- (the bosses with the most for you, shown in their order: kill order, or the most first)
  local list = sh.inside.bosses
  local pick = {}
  if Plan60.bossesOpen or #list <= Plan60.BOSSES then
    for k, b in ipairs(list) do pick[k] = b end
  else
    local by = {}
    for k, b in ipairs(list) do by[k] = { b = b, k = k, v = bossValue(b) } end
    table.sort(by, function(a, x) if a.v ~= x.v then return a.v > x.v end return a.k < x.k end)
    local keep = {}
    for k = 1, Plan60.BOSSES do keep[by[k].b] = true end
    for _, b in ipairs(list) do if keep[b] then pick[#pick + 1] = b end end
  end
  for _, b in ipairs(pick) do
    -- (a side trip's step there first - the payoff, in gold; else your quest there; more: "+1")
    local q
    for _, x in ipairs(b.quests) do if x.step then q = x; break end end
    q = q or b.quests[1]
    local plus = #b.quests > 1 and (" +" .. (#b.quests - 1)) or ""
    local qs = q and (q.step and (Style.Hex(C.gold) .. "  " .. q.step .. " step" .. plus .. "|r") or (Style.Hex(C.dim) .. "  " .. q.name .. plus .. "|r")) or ""
    local fs = text(12, b.boss and C.text or C.sub); fs:SetPoint("LEFT", host, "TOPLEFT", 14, -(y + ROW_NAME / 2))
    fs:SetText(ns.Dungeons.FitLine(fs, b.name .. qs, W - 24))
    y = y + ROW_NAME + ROW_GAP
  end
  -- (the rest of them: one line, open on click)
  local hidden = #list - #pick
  local mb = host.moreBosses
  if hidden > 0 or (Plan60.bossesOpen and #list > Plan60.BOSSES) then
    mb:ClearAllPoints(); mb:SetPoint("TOPLEFT", host, "TOPLEFT", 10, -y); mb:Show()
    mb.label:SetText(Plan60.bossesOpen and "- fewer bosses" or ("+" .. hidden .. " more " .. (hidden == 1 and "boss" or "bosses")))
    mb:SetWidth(math.ceil(mb.label:GetStringWidth() or 0) + 12)
    y = y + 18
  end
  -- anywhere inside: one line, its quests on hover
  if #rest.quests > 0 then
    local fs = text(12, C.sub); fs:SetPoint("LEFT", host, "TOPLEFT", 14, -(y + ROW_NAME / 2))
    fs:SetText("Anywhere inside" .. Style.Hex(C.dim) .. "  " .. plural(#rest.quests, "quest") .. "|r")
    local tip = { "Anywhere inside" }
    for _, q in ipairs(rest.quests) do tip[#tip + 1] = q.name end
    local h = hits.take(host)
    h:ClearAllPoints(); h:SetPoint("TOPLEFT", host, "TOPLEFT", 14, -y); h:SetSize(W - 24, ROW_NAME)
    h.tip = tip
    y = y + ROW_NAME + ROW_GAP
  end
  y = y + 2
  y = head("After", y, #sh.after == 0 and "nothing to hand in" or nil)
  y = places(sh.after, y)
  -- the longer chains that only touch this dungeon: one line, open on click
  if #sh.chains > 0 then
    local names = {}
    for k, ch in ipairs(sh.chains) do names[k] = ch.name end
    local b = host.chains
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", host, "TOPLEFT", 2, -(y + 2)); b:SetSize(W - 4, 18); b:Show()
    b.label:SetText(ns.Dungeons.FitLine(b.label, (Plan60.chainsOpen and "- " or "+ ") .. "Longer chains (" .. #sh.chains .. "): " .. table.concat(names, ", "), W - 16))
    y = y + 24
    if Plan60.chainsOpen then
      for _, ch in ipairs(sh.chains) do
        y = plain(Style.Hex(C.text) .. ch.name .. "|r" .. (ch.cur and (Style.Hex(C.dim) .. "  next: " .. ch.cur.name .. (ch.cur.zone and (", " .. Style.ShortZone(ch.cur.zone)) or "") .. "|r") or ""), y, 11, C.text, 14)
      end
    end
  end
  return y
end
-- A chain's steps, at a glance: its payout icons, the dots, "3 of 11 done", the step you're on with its place, the next
-- Plan60.NEXT_STEPS dimmed; the rest behind "All steps" (open on click)
Plan60.NEXT_STEPS = 2
local function drawChain(c, y)
  local tr = c.track
  -- (what it pays: its key or amulet, a pet or a toy)
  if #c.items > 0 then y = iconRow(c.items, y, 2) + 4 end
  if not tr then return y end
  y = head("Steps", y, tr.ndone .. " of " .. tr.total .. " done")
  track(host, tr, 16, y, W - 40)
  y = y + 22
  if Plan60.stepsOpen then
    for _, st in ipairs(tr.steps) do
      local col = st.done and C.dim or (st.cur and C.gold or C.text)
      local mark = st.done and (Style.Hex(C.good) .. "done|r  ") or (st.cur and (Style.Hex(C.gold) .. "now|r  ") or "")
      local where = (not st.done and st.zone) and (Style.Hex(C.dim) .. "  " .. Style.ShortZone(st.zone) .. "|r") or ""
      y = plain(mark .. Style.Hex(col) .. st.name .. "|r" .. where, y, 11, col, 14)
    end
  else
    local shown = 0
    for i = tr.at or (tr.total + 1), tr.total do
      local st = tr.steps[i]
      if shown > Plan60.NEXT_STEPS then break end
      local cur = shown == 0
      local col = cur and C.gold or C.dim
      local where = st.zone and (Style.Hex(cur and C.sub or C.dim) .. "  " .. Style.ShortZone(st.zone) .. "|r") or ""
      y = plain((cur and (Style.Hex(C.gold) .. "now  |r") or "") .. Style.Hex(col) .. st.name .. "|r" .. where, y, cur and 12 or 11, col, cur and 14 or 24)
      shown = shown + 1
    end
  end
  if tr.total > Plan60.NEXT_STEPS + 1 then
    local b = host.allSteps
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", host, "TOPLEFT", 10, -(y + 2)); b:Show()
    b.label:SetText(Plan60.stepsOpen and "- fewer steps" or ("All steps (" .. tr.total .. ")"))
    b:SetWidth(math.ceil(b.label:GetStringWidth() or 0) + 12)
    y = y + 22
  end
  return y
end
local function drawSheet(c)
  local y = sheetHeader(c, 0)
  if c.kind == "run" then y = drawRun(c, y) else y = drawChain(c, y) end
  return y + 8
end

----------------------------------------------------------------------------------------------------------------
-- the panel
----------------------------------------------------------------------------------------------------------------
local function build(p)
  panel = p
  W = ns.Window.INNER - 8
  Style.ScrollList(p, ns.Window.INNER, 60)
  p.scroll:SetPoint("TOPLEFT", 0, 0); p.scroll:SetPoint("BOTTOMRIGHT", -8, 4)
  p.track:SetPoint("TOPRIGHT", 2, 0); p.track:SetPoint("BOTTOMRIGHT", 2, 4)
  host = CreateFrame("Frame", nil, p.content); host:SetPoint("TOPLEFT", 0, 0); host:SetSize(W, 10)
  texts = pool(function() return Style.Text(host, 11, C.sub) end)
  icons = pool(function() return Style.ItemIcon(host, ICON) end)
  dots = pool(function() local d = Style.Dot(host, 7); return d end)
  lines = pool(function() return Style.Fill(host, "ARTWORK") end)
  -- (a folded place's quests, on hover)
  hits = pool(function()
    local h = CreateFrame("Frame", nil, host); h:EnableMouse(true)
    h:SetScript("OnEnter", function(self) if self.tip then Style.ShowTip(self, self.tip) end end)
    h:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return h
  end)
  -- the chips
  local x = 0
  for _, fl in ipairs(ns.Endgame.FILTERS) do
    local key = fl.key
    local b = Style.Chip(host, fl.label, function() Plan60.filter = key; Plan60.sheet = nil; Plan60.Redraw(true) end)
    b:SetPoint("TOPLEFT", host, "TOPLEFT", x, 0)
    x = x + b:GetWidth() + 5
    chips[key] = b
  end
  host.empty = Style.Text(host, 11, C.dim)
  host.back = Style.Button(host, "< Back", 64, 22, function() Plan60.sheet = nil; Plan60.Redraw(true) end, nil, C.sub, 11)
  host.sheetGo = Style.Button(host, "Go", 46, 22, function(self) if self.cand then Plan60.Go(self.cand) end end, nil, C.good, 12)
  host.back:Hide(); host.sheetGo:Hide()
  -- (the run sheet's longer chains: one line, open on click)
  host.chains = Style.Button(host, "", W - 4, 18, function() Plan60.chainsOpen = not Plan60.chainsOpen; Plan60.Redraw(false) end, "Quest chains that only touch this dungeon: their steps are mostly elsewhere. Click to list them.", C.sub, 11)
  host.chains.label:ClearAllPoints(); host.chains.label:SetPoint("LEFT", 6, 0); host.chains.label:SetJustifyH("LEFT")
  host.chains:Hide()
  -- (the run sheet's other bosses, a chain's other steps: one line each, open on click)
  host.moreBosses = Style.Button(host, "", 120, 16, function() Plan60.bossesOpen = not Plan60.bossesOpen; Plan60.Redraw(false) end, "The other bosses with something for you.", C.sub, 10)
  host.allSteps = Style.Button(host, "", 120, 16, function() Plan60.stepsOpen = not Plan60.stepsOpen; Plan60.Redraw(false) end, "Every step of the chain.", C.sub, 10)
  for _, b in ipairs({ host.moreBosses, host.allSteps }) do b.label:ClearAllPoints(); b.label:SetPoint("LEFT", 6, 0); b.label:SetJustifyH("LEFT"); b:Hide() end
end
function Plan60.Host() return host end
-- what is drawn and what shows without scrolling (tests: the text budget)
function Plan60.Extent() return host and host:GetHeight() or 0, panel and panel.scroll and panel.scroll:GetHeight() or 0 end
-- the text budget a view keeps at the default window size, in lines of text (tests/textbudget_test.lua): a run sheet
-- (the Back row, its name and payoffs, four heads and about 14 lines under them), a chain's steps, a list row
Plan60.BUDGET = { run = 22, chain = 9, row = 3 }
function Plan60.Rows() return rows end
function Plan60.Chips() return chips end
-- draws the list or the open sheet; top: from the top again
function Plan60.Redraw(top)
  if not (host and Plan60.Shown()) then return end
  texts.reset(); icons.reset(); dots.reset(); lines.reset(); hits.reset(); host.chains:Hide(); host.moreBosses:Hide(); host.allSteps:Hide()
  host.back:Hide(); host.sheetGo:Hide(); host.empty:Hide()
  local c = Plan60.sheet and ns.Endgame.Find(Plan60.sheet)
  if Plan60.sheet and not c then Plan60.sheet = nil end
  for key, b in pairs(chips) do Style.PaintChip(b, key == Plan60.filter); b:SetShown(c == nil) end
  local h
  if c then
    for _, r in ipairs(rows) do r:Hide() end
    ns.Window.SetIntro(c.kind == "run" and "Before, inside and after the run: your quests there." or "Its steps, the one you're on named and where it is.")
    h = drawSheet(c)
  else
    ns.Window.SetIntro("Best first, from your keys, chains and quests. Hover an icon for the item.")
    h = drawList()
  end
  host:SetHeight(math.max(h, 1)); panel.content:SetHeight(math.max(h, 1))
  panel.setScroll(top and 0 or panel.scroll:GetVerticalScroll())
end
-- a candidate's sheet (its key)
function Plan60.Open(key) Plan60.sheet = key; Plan60.chainsOpen, Plan60.bossesOpen, Plan60.stepsOpen = false, false, false; Plan60.Redraw(true) end
-- the window on the plan (a filter: that chip; a key: that candidate's sheet)
function Plan60.Show(filter, key)
  if filter then Plan60.filter = filter end
  Plan60.sheet = key
  ns.Window.Show("plan60")
end
function Plan60.Toggle()
  if Plan60.Shown() then ns.Window.Hide() else Plan60.Show() end
end

ns.Window.Register("plan60", { label = "Level 60", icon = "icon-star", color = C.gold, title = "Level 60",
  tip = "Everything worth doing at 60, best first: dungeon runs, keys, attunements, class chains and fun.", group = 2, order = 9, panel = "plan60",
  build = build, avail = function() return atCap() and true or false end,
  show = function() Plan60.Redraw(true) end })

local due = false
local function soon()
  if due or not Plan60.Shown() then return end
  due = true
  C_Timer.After(0.2, function() due = false; Plan60.Redraw(false) end)
end
for _, e in ipairs({ "FR_ENDGAME", "PLAYER_EQUIPMENT_CHANGED", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "FR_ROUTE_CHANGED" }) do ns.On(e, soon) end
