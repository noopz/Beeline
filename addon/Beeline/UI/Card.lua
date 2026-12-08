-- The step card. Rule: dead simple - the headline is the current action ("Fly to Westfall"), at most one sub-line
-- under it, and the reasons behind the "?" button.
--   header:   section (hub) + zone, route progress % and a hairline progress bar
--   current:  coloured accent strip, icon disc, title, details, distance; live objective bars for everything done
--             at this spot; target / use-item buttons; note or warning
--   timeline: the next few steps on a vertical line with coloured nodes
--   controls: icon buttons that fade in while the mouse is over the card
--   inside a dungeon (no coordinates in there): the dungeon's name, one sub-line and live bars for what your quest
--             log has to do in there - Card.FillDungeon; the rest behind the "?"; rows only for work in there
-- its words: UI/Card/Text.lua; its secure buttons: UI/Card/Secure.lua; its footer: UI/Card/Footer.lua
local _, ns = ...
local pcall = ns.PCall or pcall -- (a job never pauses under it: Core.lua)
local Style = ns.Style
local C = Style.C
local Card = ns.Card

local PAD, DIST_W = Card.PAD, Card.DIST_W
local f
-- the side rail (UI/Card/Rail.lua): RAILW its width on the card's left (0: hidden, or the card collapsed), LPAD the
-- content's left margin (Card.ApplyRail)
local RAILW, LPAD = 0, Card.PAD
-- the step's tool row (right-aligned under the distance): Map, and the quest icon buttons left of it
Card.TOOL, Card.TOOL_GAP, Card.MAP_W = 16, 4, 38

local function steps() return BeelineData and BeelineData.steps or {} end
local function section(i) local s = steps()[i]; local secs = BeelineData and BeelineData.sections; return s and secs and secs[s.sec] end
local plain, legKind, legText = Card.Plain, Card.LegKind, Card.LegText

-- Sizes on the card are measured as it is laid out, never fixed when it was built: a UI pack (DaylightUI) swaps in its
-- own, bigger fonts, and the game's are wider than the simulator's. At 60 the pick's All picks and I'm done were drawn
-- over Something else at fixed places. (tests/cardlayout_test.lua lays the card out at x1.25 and x1.4 font sizes.)
-- the lines font string fs takes as wrapped now (a line's step measured once per font: "Ag", then two of it)
local lineStep = {}
function Card.LinesOf(fs)
  local file, size = fs:GetFont()
  local k = tostring(file) .. ":" .. tostring(size)
  local m = lineStep[k]
  if not m then
    local t = fs:GetText()
    fs:SetText("Ag"); local h1 = fs:GetStringHeight() or 0
    fs:SetText("Ag\nAg"); local h2 = fs:GetStringHeight() or 0
    fs:SetText(t)
    m = { h1, math.max(1, h2 - h1) }; lineStep[k] = m
  end
  return 1 + math.max(0, math.floor(((fs:GetStringHeight() or 0) - m[1]) / m[2] + 0.5))
end
-- n lines at most: cut at a word, with "..." (the last resort: the words are kept short). Laid out again, it starts
-- from the whole text
function Card.CapLines(fs, n)
  local t = fs:GetText() or ""
  if t == fs.capCut then t = fs.capFull; fs:SetText(t) end
  fs.capCut, fs.capFull = nil, nil
  if Card.LinesOf(fs) <= n then return end
  local words = {}
  for w in t:gmatch("%S+") do words[#words + 1] = w end
  local cut = t
  for k = #words - 1, 1, -1 do
    cut = table.concat(words, " ", 1, k) .. "..."
    fs:SetText(cut)
    if Card.LinesOf(fs) <= n then break end
  end
  fs.capCut, fs.capFull = cut, t
end
-- a worded button as wide as its words in the font it has now (pad: the room around them, kept from the first fit)
function Card.Fit(b, pad)
  if pad then b.fitPad = pad end
  local sw = b.label and b.label:GetStringWidth() or 0
  if sw > 0 then b:SetWidth(math.ceil(sw) + (b.fitPad or 16)) end
end
-- a row of buttons in parent from x0 at y (main: left to right, onto a new line at right, the row's right edge) and
-- quiet links at its right end - on a line of their own under it when they don't fit; -> the y under it all
function Card.LinkRow(parent, x0, y, right, main, links, h)
  if not right or right <= 0 then right = (f:GetWidth() or ns.db.cardWidth) - PAD - LPAD end
  local x, any = x0, false
  for _, b in ipairs(main) do
    if b:IsShown() then
      local w = b:GetWidth()
      if any and x + w > right then y = y + h + 4; x = x0 end
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
      x = x + w + 6; any = true
    end
  end
  local shown, lw = {}, 0
  for _, b in ipairs(links) do if b:IsShown() then shown[#shown + 1] = b; lw = lw + b:GetWidth() + (#shown > 1 and 4 or 0) end end
  if #shown == 0 then return y + (any and h or 0) end
  local lh = shown[1]:GetHeight()
  if not any or x - 6 + 12 + lw <= right then
    local rx = right
    for k = #shown, 1, -1 do
      local b = shown[k]
      b:ClearAllPoints(); b:SetPoint("TOPLEFT", parent, "TOPLEFT", rx - b:GetWidth(), -(y + math.floor((h - lh) / 2)))
      rx = rx - b:GetWidth() - 4
    end
    return y + h
  end
  y, x = y + h + 4, x0
  for k, b in ipairs(shown) do
    local w = b:GetWidth()
    if k > 1 and x + w > right then y = y + lh + 2; x = x0 end
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    x = x + w + 10
  end
  return y + lh
end

local function build()
  PAD = Style.M.cardPad; Card.PAD = PAD -- (the skin's margin: Style.UseSkin ran before this)
  RAILW, LPAD = 0, PAD; Card.RAILW, Card.LPAD = RAILW, LPAD -- (the rail's room: Card.ApplyRail, once the card is built)
  f = CreateFrame("Frame", "BeelineCard", UIParent)
  f:SetSize(ns.db.cardWidth, 160)
  f:SetPoint("TOPRIGHT", UIParent, "RIGHT", -60, 230) -- (Card.DEFAULT_POS; Card.ApplyPos sets the real place)
  f:SetClampedToScreen(true); f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  -- movable in combat too: the card itself is not protected (its secure target / item buttons are their own frames
  -- on UIParent; moved in combat, they catch up when combat ends - Card.PlaceSecure). Out of combat they follow the
  -- card while it is dragged, from an OnUpdate set only while dragging.
  local function follow() if not InCombatLockdown() then Card.PlaceSecure() end end
  f:SetScript("OnDragStart", function(self) if not ns.db.locked then self:StartMoving(); self.dragging = true; self:SetScript("OnUpdate", follow) end end)
  f:SetScript("OnDragStop", function(self) self.dragging = nil; self:SetScript("OnUpdate", nil); self:StopMovingOrSizing(); Card.AnchorTop(); Card.PlaceSecure() end)
  Style.CardPanel(f)
  local HY = Style.M.cardHeadY -- (the skin can lift the header onto its title strip)

  -- header
  f.title = Style.Text(f, 11, C.gold, "OUTLINE"); f.title:SetPoint("TOPLEFT", PAD, -11 + HY); f.title:SetWordWrap(false)
  -- "?": why the card sends you here, in a line or two (UI/Explain.lua, worked out on the click). Always on the header,
  -- not in the hover bar: the moment you wonder is the moment you look at the card
  f.help = Style.Button(f, "?", 16, 16, function(self)
    -- (level 60: why the card's pick, part by part - UI/Card/Sixty.lua; inside a dungeon: what its card leaves out)
    if f.cur.six == "pick" then Card.PickHelp(self) elseif f.cur.dungeon then Card.DungeonHelp(self) elseif ns.Explain then ns.Explain.Show(self, ns.Engine.Shown and ns.Engine.Shown()) end
  end, "Why this step? Click to see.", C.gold)
  f.help:SetPoint("TOPRIGHT", -PAD + 4, -8 + HY)
  f.count = Style.Text(f, 10, C.dim); f.count:SetPoint("RIGHT", f.help, "LEFT", -6, 0); f.count:SetJustifyH("RIGHT")
  f.title:SetPoint("RIGHT", f.count, "LEFT", -8, 0)
  f.prog = CreateFrame("Frame", nil, f); f.prog:SetPoint("TOPLEFT", PAD, -28); f.prog:SetPoint("TOPRIGHT", -PAD, -28); f.prog:SetHeight(Style.M.progH)
  f.progFill = Style.Progress(f.prog)
  f.prog:SetScript("OnSizeChanged", function() Card.UpdateProgress() end)

  -- current step
  local cur = CreateFrame("Frame", nil, f); f.cur = cur
  cur:SetPoint("TOPLEFT", PAD, -40); cur:SetPoint("RIGHT", -PAD, 0); cur:SetHeight(60)
  Style.StepMark(f, cur, PAD) -- cur.accent, halo, disc, icon, check
  cur.dist = Style.Text(cur, 11, C.gold); cur.dist:SetPoint("TOPRIGHT", 0, -1); cur.dist:SetWidth(DIST_W); cur.dist:SetJustifyH("RIGHT"); cur.dist:SetWordWrap(false)
  cur.titleText = Style.Text(cur, 15, C.text); cur.titleText:SetPoint("TOPLEFT", cur.disc, "TOPRIGHT", 12, 1)
  cur.detail = Style.Text(cur, 11, C.sub); cur.detail:SetPoint("TOPLEFT", cur.titleText, "BOTTOMLEFT", 0, -4)
  cur.map = Style.Button(cur, "Map", Card.MAP_W, Card.TOOL, function() ns.ShowOnMap(ns.Engine.Shown()) end, "Open the world map where this step is (for a trip: where it takes you), its pin flashing", C.gold)
  cur.map:SetPoint("TOPRIGHT", cur, "TOPRIGHT", 0, -18)
  -- the step's quest buttons: small icons in a row left of Map (Card.Layout), with what they do in their tooltips.
  -- a red X, "not doing this quest": drops it from the route and future plans (warns first if later quests need it)
  cur.nope = Style.IconButton(cur, "btn-x", Card.TOOL, function() ns.Engine.Nope() end,
    { "Not doing this quest", "Drops it from your route and from future plans. If later quests need it, you're asked first. Undo brings it back." }, C.bad)
  -- a struck-through "!", "the giver doesn't offer it": the giver has nothing for you (no window opens, so the addon
  -- can't tell by itself). Off your route until you level up, like a giver who lists other quests but not this one
  cur.notOffered = Style.IconButton(cur, "btn-no-offer", Card.TOOL, function() ns.Engine.NotOffered() end,
    { "The giver doesn't offer it", "Click if the quest giver has nothing for you. This quest and the giver's others you could take now leave your route until your next level (a level or a quest you haven't done can be the reason), then they're tried again. Turned down a second time, a quest stays off until the game offers it. Its chain stays; Undo brings them back." })
  -- (a bigger glyph than the footer's buttons: smaller, the "!" under its stroke is a smudge)
  for _, b in ipairs({ cur.nope, cur.notOffered }) do b.icon:SetSize(Card.TOOL * 0.75, Card.TOOL * 0.75) end
  -- "not now": a stop the route took in from where you are (a hand-in while you're here) leaves the card until you move
  -- on; the plan's own next step comes back
  cur.notNow = Style.Button(cur, "not now", 60, 14, function() if ns.Next and ns.Next.Dismiss then ns.Next.Dismiss(ns.Engine.Shown and ns.Engine.Shown()) end end, "Skip this quest for now: the route goes back to its planned next step. It stays off for 15 minutes, until you leave the zone, level up or make progress on it.", C.dim, 10)
  -- "Later": on a dungeon or side trip, a pick-up you can take now put off with its follow-ups until your next level or
  -- your next start of the trip (Engine.Later; not a skip - Undo brings it back). A worded button in the tool row, left
  -- of the quest icons; its tooltip names the trip
  cur.later = Style.Button(cur, "Later", 40, Card.TOOL, function() ns.Engine.Later(ns.Engine.Shown and ns.Engine.Shown()) end, nil, C.sub, 10)
  Card.Fit(cur.later, 12)
  cur.later:HookScript("OnEnter", function(self) Style.ShowTip(self, Card.LaterTip()) end)
  cur.later:Hide()
  -- a quest newer than the original game: a short tag, its meaning on hover
  cur.fq = Style.Button(cur, "Forever Quest", 84, 14, function() end, "Added by WoW Forever. If the giver has nothing for you, it drops off your route by itself.", C.forever, 10)
  Card.Fit(cur.fq, 12)
  cur.fq:Hide()
  -- a chain-start step spliced in for a zone you picked: you can say no (Stitch.Refuse)
  cur.noChain = Style.Button(cur, "skip chain start", 90, 14, function() local s = steps()[ns.Engine.Shown() or 0]; if s and s.chainStart and ns.Stitch then ns.Stitch.Refuse(s.chainStart) end end, "Take this chain start off your route. It won't be added again.", C.dim, 10)
  Card.Fit(cur.noChain, 10)
  cur.noChain:Hide()
  -- the card switched you to a zone you're ready for (ns.Ready): "Off to Mount Hyjal" and Stay, a row under the headline
  cur.readyLine = Style.Text(cur, 11, C.gold)
  cur.readyStay = Style.Button(cur, "Stay", 50, 16, function() if ns.Ready then ns.Ready.Stay() end end, "Keep your plan's place. Asked again at your next level.", C.dim, 10)
  Card.Fit(cur.readyStay, 16)
  cur.readyLine:Hide(); cur.readyStay:Hide()
  -- an elite quest near you (ns.Elite): Yes / Skip under the question
  cur.eliteGroup = Style.Button(cur, "Yes", 50, 18, function() local e = cur.elite; if e and ns.Elite then ns.Elite.Yes(e.q) end end, "Add it to your route: where to pick it up, do it and hand it in.", C.good, 11)
  Card.Fit(cur.eliteGroup, 18)
  cur.eliteSkip = Style.Button(cur, "Skip", 50, 18, function() local e = cur.elite; if e and ns.Elite then ns.Elite.Skip(e.q, e.name) end end, "Not this level. Held, you can drop it from your log too.", C.dim, 11)
  Card.Fit(cur.eliteSkip, 18)
  cur.eliteGroup:Hide(); cur.eliteSkip:Hide()
  cur.bars = {}
  cur.heads = {} -- the dungeon state's quest names, one above each quest's bars
  cur.note = Style.Text(cur, 11, C.sub)
  -- target / use-item and the other mobs' Targets: secure buttons above the card (UI/Card/Secure.lua)
  Card.BuildSecure(f, cur)

  -- animations
  local out = cur:CreateAnimationGroup()
  local a1 = out:CreateAnimation("Alpha"); a1:SetFromAlpha(1); a1:SetToAlpha(0); a1:SetDuration(0.18); a1:SetStartDelay(0.32)
  local t1 = out:CreateAnimation("Translation"); t1:SetOffset(-16, 0); t1:SetDuration(0.18); t1:SetStartDelay(0.32)
  out:SetScript("OnFinished", function() cur:SetAlpha(0); Card.Fill(); Card.Layout(); cur.animIn:Play() end)
  cur.animOut = out
  local inn = cur:CreateAnimationGroup()
  local a2 = inn:CreateAnimation("Alpha"); a2:SetFromAlpha(0); a2:SetToAlpha(1); a2:SetDuration(0.22)
  local t2 = inn:CreateAnimation("Translation"); t2:SetOffset(16, 0); t2:SetDuration(0)
  local t3 = inn:CreateAnimation("Translation"); t3:SetOffset(-16, 0); t3:SetDuration(0.22); t3:SetSmoothing("OUT")
  inn:SetScript("OnPlay", function() cur:SetAlpha(1) end)
  inn:SetScript("OnFinished", function() cur:SetAlpha(1) end)
  cur.animIn = inn
  local pop = cur.check:CreateAnimationGroup()
  local p1 = pop:CreateAnimation("Alpha"); p1:SetFromAlpha(0); p1:SetToAlpha(1); p1:SetDuration(0.12)
  local p2 = pop:CreateAnimation("Scale"); p2:SetScaleFrom(0.4, 0.4); p2:SetScaleTo(1, 1); p2:SetDuration(0.2); p2:SetSmoothing("OUT")
  local p3 = pop:CreateAnimation("Alpha"); p3:SetFromAlpha(1); p3:SetToAlpha(0); p3:SetDuration(0.2); p3:SetStartDelay(0.32)
  cur.pop = pop

  -- timeline of the next steps
  f.line = Style.Divider(f, 0.09); f.line:SetWidth(1)
  f.rows = {}
  for i = 1, 5 do
    local r = CreateFrame("Button", nil, f); r:SetHeight(20)
    r.dot = Style.Dot(r, 9); r.dot:SetPoint("LEFT", 18.5, 0) -- centre lines up with the icon disc above
    r.text = Style.Text(r, 11, C.sub); r.text:SetPoint("LEFT", r.dot, "RIGHT", 16, 0); r.text:SetPoint("RIGHT"); r.text:SetWordWrap(false); r.text:SetJustifyV("MIDDLE")
    Style.Highlight(r, 0.035)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, btn) if self.index then ns.Engine.Look(self.index, btn) end end) -- (a trip's leg row: no step)
    r:SetScript("OnEnter", function(self) Card.Hover(true); GameTooltip:SetOwner(self, "ANCHOR_LEFT"); if not self.index then GameTooltip:SetText("Part of the trip on the card", 1, 1, 1); GameTooltip:AddLine("It moves up to the card when you get there.", 0.6, 0.65, 0.72, true); GameTooltip:Show(); return end GameTooltip:SetText("Click to look at this step", 1, 1, 1); GameTooltip:AddLine("Right-click: show it on the map", 0.6, 0.65, 0.72); GameTooltip:AddLine("Shift-click to jump here (skips what's before it - Undo brings it back)", 0.6, 0.65, 0.72, true); GameTooltip:Show() end)
    r:SetScript("OnLeave", function() GameTooltip:Hide(); Card.Hover(false) end)
    f.rows[i] = r
  end

  -- footer: the next zone on the left (Card.FooterText), controls on the right (UI/Card/Footer.lua)
  Card.BuildFooter(f)
  Card.BuildSixty(f) -- (level 60: What now? and the log's overview, UI/Card/Sixty.lua)
  -- the side rail on the card's left: Route, Where to?, Side trips, Log check, Options (UI/Card/Rail.lua)
  ns.Rail.Build(f); Card.ApplyRail()

  f:SetScript("OnEnter", function() Card.Hover(true) end)
  f:SetScript("OnLeave", function() Card.Hover(false) end)
  f:SetScript("OnHide", function() if InCombatLockdown() then Card.needPlace = true else cur.target:Hide(); cur.item:Hide(); for _, b in ipairs(cur.targets) do b:Hide() end end end)
  f:SetScript("OnShow", function() C_Timer.After(0, function() Card.PlaceSecure() end) end)

  Style.Scaled(f, "scale") -- the Beeline scale x the card's own
  Card.ApplyPos() -- at its saved place for this scale, or the default place if that's off the screen
  C_Timer.After(0, function() Card.ApplyPos() end)
end

-- next home base rows: zone, XP left and the level it reaches; the plan's pick gets a PLAN pill
local function choiceRow(k)
  local cur = f.cur
  cur.optRows = cur.optRows or {}
  local r = cur.optRows[k]
  if r then return r end
  r = CreateFrame("Button", nil, cur); r:SetHeight(40)
  r.bgParts = Style.RowBg(r, 8, 0.05)
  r.edge = Style.RowEdge(r, 2, 2, 5)
  Style.Highlight(r, 0.08, C.gold, 2)
  r.name = Style.Text(r, 13, C.text, "OUTLINE"); r.name:SetPoint("TOPLEFT", 12, -6); r.name:SetWordWrap(false)
  r.fast = Style.Pill(r, "PLAN", C.good)
  r.rate = Style.Text(r, 11, C.gold); r.rate:SetPoint("TOPRIGHT", -10, -7); r.rate:SetJustifyH("RIGHT")
  r.lvl = Style.Text(r, 10, C.dim); r.lvl:SetPoint("TOPRIGHT", r.rate, "BOTTOMRIGHT", 0, -3); r.lvl:SetJustifyH("RIGHT")
  r.next = Style.Text(r, 10, C.dim); r.next:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3); r.next:SetPoint("RIGHT", r.lvl, "LEFT", -6, 0); r.next:SetWordWrap(false)
  r:SetScript("OnClick", function(self) if self.zrow and ns.Paths and ns.Paths.Pick then ns.Paths.Pick(self.zrow) end end)
  r:SetScript("OnEnter", function(self)
    Card.Hover(true)
    local z = self.zrow
    if not z then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(z.zone, 1, 1, 1)
    GameTooltip:AddLine(z.best and "Back to plan: where your plan goes next" or "Make it your home base", 0.5, 0.55, 0.62, true)
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide(); Card.Hover(false) end)
  cur.optRows[k] = r
  return r
end

local function fillChoice()
  local cur = f.cur
  for _, r in ipairs(cur.optRows or {}) do r:Hide() end
  local ch = cur.choice
  if not (ch and ch.rows) then return end
  -- next home bases (a home base done for now): zone, XP left, the level it gets you to, a chain it continues
  for k, z in ipairs(ch.rows) do
    local r = choiceRow(k)
    r.zrow = z
    local zc = Style.ZoneColor(z.zone)
    r.name:SetText(Style.ShortZone(z.zone)); r.name:SetTextColor(zc[1], zc[2], zc[3])
    r.fast:ClearAllPoints(); r.fast:SetPoint("LEFT", r.name, "RIGHT", 7, 0); r.fast:SetShown(z.best and true or false)
    local P = ns.Paths
    r.rate:SetText(z.xpLeft and z.xpLeft > 0 and P and P.Short and ("~" .. P.Short(z.xpLeft) .. " XP") or "")
    r.lvl:SetText(z.xpLeft and z.xpLeft > 0 and P and P.ReachText and P.ReachText(z.xpLeft) or "")
    local away = z.tripSecs and P and P.Away and P.Away(z.tripSecs) or nil
    local reason = z.continues and ("continues " .. z.continues) or (z.handIns and z.handIns > 0 and (z.handIns .. " hand-in" .. (z.handIns == 1 and "" or "s") .. " waiting")) or nil
    r.next:SetText((away and reason) and (away .. " - " .. reason) or away or reason or "")
    local c = z.best and C.good or C.dim
    r.edge:SetVertexColor(c[1], c[2], c[3], z.best and 0.9 or 0.3)
    Style.SetRowBg(r.bgParts, 0.04)
    r:Show()
  end
end

local function setNote(text, color)
  local c = color or C.sub
  f.cur.note:SetText(text or ""); f.cur.note:SetTextColor(c[1], c[2], c[3])
end

-- an objective's words without its count (the bar shows that on the right), first ("0/1 Thing") or last ("Thing: 0/1")
local function countless(text) return ns.Util.Countless(text) end
local function objectiveBar(bar, s, o, kind, idx)
  bar.live = { s = s, kind = kind, idx = idx } -- (Card.Counts redraws it from this)
  if o and o.need and o.need > 0 then
    bar:Set(o.have / o.need, kind.color, countless(o.text), string.format("%d/%d", o.have, o.need))
  else
    bar:Set(o and o.finished and 1 or 0, kind.color, plain((Card.Describe(s))), "")
  end
  bar:Show()
end

-- Inside a dungeon: the game gives no coordinates in there, so no plan step can be pointed at. The card shows the
-- dungeon and what your quest log has for it instead (Dungeon.lua): one sub-line ("2 quests to do in here", "No quests
-- from your log in here") and a live bar per objective still to do. Everything else is behind the header's "?"
-- (Card.DungeonHelp): the quests done in there, the ones picked up inside, the ones you never picked up and who gives
-- them. No quest names in a line on the card face (a list of five quests and their givers under "Nothing in your
-- quest log is done in here" was "so much stuff to basically say, I don't have any quests in here" - a player). The
-- rows under the card show only work inside this instance (Card.InInstance). Walking out brings the normal card back.
Card.DUNGEON_BARS = 12 -- bars at most; quests past that are counted on one line, their names behind the "?"
-- with more than this many quests to do in there, the card is compact: one bar a quest and no names above them - a
-- quest of one objective is what to get and its count, one of several is its name and the parts done ("Legends of
-- Maraudon 1/4") - and at most DUNGEON_BARS_COMPACT bars, the rest counted. (A bar an objective and a name above each
-- quest, with 6 quests in Maraudon, filled half the screen: a player)
Card.DUNGEON_COMPACT = 2
Card.DUNGEON_BARS_COMPACT = 5
Card.DUNGEON_HELP_MAX = 8 -- names at most per list in the "?" ("+3 more" after them)
local function plural(n, one) return n .. " " .. one .. (n == 1 and "" or "s") end
function Card.FillDungeon(name, id, bar, look)
  local cur = f.cur
  local st = ns.Dungeon.State(id)
  local kind = Style.KIND.obj
  look(kind.color, "icon-kill")
  local left = 0
  for _, q in ipairs(st.quests) do if not q.ready then left = left + 1 end end
  local ready, over, inside = {}, {}, {}
  for _, e in ipairs(st.inside) do inside[e.q] = true end
  cur.dungeon = { name = name, id = id, done = st.done, total = st.total, st = st, ready = ready, over = over, inside = inside }
  cur.titleText:SetText(Style.Hex(Style.ZoneColor(name)) .. name .. "|r")
  if #st.quests == 0 then cur.detail:SetText("No quests from your log in here")
  elseif left == 0 then cur.detail:SetText(#st.quests == 1 and "Your quest for here is done" or string.format("All %d quests for here done", #st.quests))
  else cur.detail:SetText(string.format("%d quest%s to do in here%s", left, left == 1 and "" or "s", #st.quests > left and string.format(" - %d done", #st.quests - left) or "")) end
  cur.dist:SetText("")
  local function head(text)
    local n = cur.nbars + 1 -- sits above the next bar
    local h = cur.heads[n]
    if not h then h = Style.Text(cur, 11, C.text); h:SetWordWrap(false); h:SetJustifyH("LEFT"); cur.heads[n] = h end
    h:SetText(text); cur.headAt[n] = h
  end
  local compact = left > Card.DUNGEON_COMPACT
  local maxBars = compact and Card.DUNGEON_BARS_COMPACT or Card.DUNGEON_BARS
  for _, q in ipairs(st.quests) do
    local title = Style.Hex(C.gold) .. q.name .. "|r"
    if q.ready then
      ready[#ready + 1] = q -- (counted in the sub-line, named behind the "?")
    elseif cur.nbars + (compact and 1 or math.max(1, #q.objectives)) > maxBars then
      over[#over + 1] = q
    elseif compact and #q.objectives > 1 then
      -- one bar for the quest: its name and how many of its parts are done (each part's share of the bar as far as it got)
      local fin, frac = 0, 0
      for _, o in ipairs(q.objectives) do
        if o.finished then fin = fin + 1; frac = frac + 1 elseif o.need > 0 then frac = frac + o.have / o.need end
      end
      local b = bar(); b:Set(frac / #q.objectives, kind.color, q.name, string.format("%d/%d", fin, #q.objectives)); b:Show()
    else
      if not (compact and #q.objectives <= 1) then head(title) end
      if #q.objectives == 0 then local b = bar(); b:Set(0, kind.color, compact and (q.name .. " - see your quest log") or "See your quest log", ""); b:Show() end
      for _, o in ipairs(q.objectives) do
        local b = bar()
        if o.need > 0 then
          b:Set(o.finished and 1 or o.have / o.need, kind.color, countless(o.text), string.format("%d/%d", o.have, o.need))
        else
          b:Set(o.finished and 1 or 0, kind.color, o.text, "")
        end
        b:Show()
      end
    end
  end
  -- (the quests past the bars: a count, their names behind the "?")
  setNote(#over > 0 and ("+" .. plural(#over, "more quest") .. " - see ?") or "", C.dim)
  f.title:SetText("|cffff7a6b" .. name:upper() .. "|r  |cff8a93a6DUNGEON|r")
  Card.UpdateProgress()
  Card.SetButtons(nil)
end

-- the dungeon card's "?": what the card face leaves out -> { { text, color, nowrap }, ... } (a quest a line, unwrapped:
-- the tooltip is as wide as its widest line - every line wrapped, it was as narrow as the dungeon's name)
function Card.DungeonLines()
  local dg = f and f.cur and f.cur.dungeon
  if not dg then return {} end
  local out, st = {}, dg.st
  local function add(t, c, nowrap) out[#out + 1] = { t, c or C.sub, nowrap } end
  -- (one line a quest by its name: a quest of several copies - one per class, one per faction - is listed once)
  local function uniq(list)
    local u, seen = {}, {}
    for _, e in ipairs(list) do if not seen[e.name] then seen[e.name] = true; u[#u + 1] = e end end
    return u
  end
  local function names(list, from)
    for k, e in ipairs(list) do
      if k > Card.DUNGEON_HELP_MAX then add(string.format("  +%d more", #list - Card.DUNGEON_HELP_MAX), C.dim, true); break end
      add("  " .. e.name .. ((from and e.from) and ("|cff8e99ad - " .. e.from .. "|r") or ""), C.text, true)
    end
  end
  local inside, missed = uniq(st.inside), uniq(st.missed)
  if #st.quests == 0 then add("Nothing in your quest log is done in here.")
  elseif #dg.over > 0 then add("Also to do in here:", C.gold); names(dg.over) end
  if #dg.ready > 0 then add("Done - hand in outside:", C.good); names(dg.ready) end
  if #inside > 0 then add(plural(#inside, "quest") .. " to pick up in here:", C.gold); names(inside) end
  if #missed > 0 then add(plural(#missed, "quest") .. " here you never picked up:", C.dim); names(missed, true) end
  if #out == 1 and #st.quests == 0 then add("No other quests for here at your level.", C.dim) end
  return out
end
function Card.DungeonHelp(owner)
  local dg = f and f.cur and f.cur.dungeon
  GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
  GameTooltip:SetText(dg and dg.name or "Dungeon", C.gold[1], C.gold[2], C.gold[3])
  for _, l in ipairs(Card.DungeonLines()) do local c = l[2]; GameTooltip:AddLine(l[1], c[1], c[2], c[3], not l[3]) end
  GameTooltip:Show()
end
-- a step of work inside the dungeon you're in (the rows under the card in there): a quest of this dungeon picked up
-- inside, not yet in your log (the ones in your log are the card's bars already)
function Card.InInstance(j)
  local dg = f and f.cur and f.cur.dungeon
  local s = j and steps()[j]
  if not (dg and s and s.q and s.k == "accept") then return false end
  return dg.inside[s.q] == true and not ns.State.OnQuest(s.q)
end

-- the Later button's tooltip: the trip by its name (a dungeon's as the side trips window has it)
function Card.LaterTip()
  local d = BeelineData
  local name = d and ((d.dungeon and ns.Dungeons and ns.Dungeons.DisplayName(d)) or d.dungeonName or d.title) or "this"
  return { "Later", "Not this run: back on your next level or your next " .. name .. " trip. Its follow-ups wait with it." }
end

-- (Fill and Layout are each one read pass: a step's status worked out once for the whole draw - the rows under the
-- card, Card.NextRows, asked the steps Engine.Upcoming had just looked at)
local fillCard, layoutCard
function Card.Fill() if f then ns.Engine.ReadPass(fillCard) end end
function Card.Layout() if f then ns.Engine.ReadPass(layoutCard) end end
fillCard = function()
  if not f then return end
  local cur = f.cur
  local i = ns.Engine.Shown()
  for _, b in ipairs(cur.bars) do b:Hide(); b.live = nil end
  -- (pairs: the quest titles are kept by the number of the bar they sit over - 1, 4, 7 - with gaps ipairs stops at)
  for _, h in pairs(cur.heads) do h:Hide() end
  cur.headAt = {}
  local wasDungeon = cur.dungeon
  cur.dungeon = nil
  cur.doneData, cur.doneLvl, cur.celebrate, cur.doneSig = nil, nil, nil, nil -- (set again below while the plan stays finished: Card.UpdateInner)
  cur.nbars = 0
  cur.choice = nil; for _, r in ipairs(cur.optRows or {}) do r:Hide() end
  cur.map:Hide(); cur.nope:Hide(); cur.notOffered:Hide(); cur.notNow:Hide(); cur.later:Hide(); cur.fq:Hide(); cur.noChain:Hide()
  cur.readyLine:Hide(); cur.readyStay:Hide(); cur.ready = nil
  cur.eliteGroup:Hide(); cur.eliteSkip:Hide(); cur.elite = nil
  Card.HideSixty()
  local function bar() cur.nbars = cur.nbars + 1; local b = cur.bars[cur.nbars]; if not b then b = Style.Bar(cur); cur.bars[cur.nbars] = b end; return b end
  -- (kind: the step kind whose own mark this is, for a skin with the game's marks)
  local function look(color, glyph, kind) Style.PaintMark(cur, color, glyph, kind) end
  local data = BeelineData -- (the demo swaps in its own)
  -- inside a dungeon the card is about the dungeon (not while you look at another step, or in the demo)
  if not ns.Engine.view and not (ns.Demo and ns.Demo.active) and ns.Dungeon then
    local dname, did = ns.Dungeon.Inside()
    if did then Card.FillDungeon(dname, did, bar, look); return end
  end
  if wasDungeon then Card.Header(); Card.UpdateProgress() end -- back out: the plan's own header again
  if not data then
    look(C.dim, "icon-note"); cur.titleText:SetText("No route loaded"); cur.detail:SetText("/reload to load the plan for your race and class."); setNote("")
    Card.SetButtons(nil); return
  end
  -- clearing your log at 60 with its overview open (ClearLog.reviewing: right after you start, or the footer's Log): the
  -- zones to do and the drop advice, over the route (UI/Card/Sixty.lua)
  if ns.ClearLog and ns.ClearLog.reviewing and ns.Engine.Finishing() and not ns.Engine.view then
    look(C.gold, "icon-note"); Card.FillReview(cur.titleText, cur.detail); setNote("")
    Card.SetButtons(nil); return
  end
  -- a zone you picked with only quests left that wait (a level, an earlier quest): done for now
  local WAITING = { wait = true, blocked = true, later = true }
  -- (waiting as the engine's pick read it: with nothing to do now it falls back on the first step that waits, and a
  -- hand-in whose objective is in the stretch your place skips waits there ("later") while its own status reads
  -- "notready")
  local function waiting(j) return WAITING[ns.Engine.Status(j)] or (ns.Engine.forNow and j == ns.Engine.planned) end
  local forNow = data.zoneRoute and i and not ns.Engine.view and waiting(i) or false
  -- (the plan the same, when nothing on it is to do now - Engine.forNow)
  local planForNow = not forNow and i and not ns.Engine.view and ns.Engine.forNow and not (data.zoneRoute or data.dungeon or data.special or data.branch)
    and waiting(i) or false
  -- your best few zones now, to pick the next home base from (here: the zone you stand in too; your plan's next zone
  -- always, first: the way back to your plan)
  local function nextBases(here)
    local opts = {}
    local zc = ns.ZoneChoices and ns.ZoneChoices()
    if zc then
      local rows = {}
      for _, r in ipairs(zc.rows or {}) do if (r.route or r.planned) and (here or r.best or not r.here) then rows[#rows + 1] = r end end
      table.sort(rows, Card.BaseOrder)
      for k = 1, math.min(3, #rows) do opts[#opts + 1] = rows[k] end
    end
    return opts
  end
  -- (at level 60 the plan is done, whatever steps are left - Engine.Capped: no more questing, no next home base to level in)
  local maxed = ((UnitLevel and UnitLevel("player")) or 1) >= ns.Engine.MAX_LEVEL
  if planForNow then
    look(C.good, "icon-check")
    -- (the step waiting stays the plan's: it comes back as the card's step once it opens)
    local why, _, lv = ns.Engine.NotYet(i)
    -- (zone rows only: the plan's own row is where you are)
    local opts = {}
    for _, r in ipairs(nextBases(true)) do if r.route and (r.questsLeft or 0) > 0 then opts[#opts + 1] = r end end
    cur.titleText:SetText("Route done for now")
    cur.detail:SetText(((why == "level" and lv) and ("Its next step opens at level " .. lv .. ". ") or "Its next steps wait for earlier quests. ")
      .. (#opts > 0 and "Pick your next home base:" or "Other zones: Where to? on the card's rail."))
    if #opts > 0 then cur.choice = { rows = opts }; fillChoice() end
    setNote("")
    Card.SetButtons(nil); return
  end
  if not i or forNow then
    look(C.good, "icon-check")
    if data.dungeon then cur.titleText:SetText((data.dungeonName or "Dungeon") .. " route done"); cur.detail:SetText("Everything for it is handed in. \"Back to plan\" carries on leveling.")
    elseif data.zoneRoute then
      -- a zone you picked, done: its rows below offer where your planned route picks up (PLAN) and your best other
      -- zones; Where to? has the rest. (zoneDoneSince: the rows are drawn again when their trips are in, FR_ZONETRIPS)
      Card.zoneDoneSince = Card.zoneDoneSince or (GetTime and GetTime()) or 0
      -- (and where to go next: your best few zones now - the zone you work from is yours to pick, the card says when it's
      -- time to pick again)
      local later, openAt, byLevel = 0, nil, true
      if forNow then
        for j, t in ipairs(steps()) do
          if t.k == "accept" and WAITING[ns.Engine.Status(j)] then
            later = later + 1
            if t.minLevel and t.minLevel > ((UnitLevel and UnitLevel("player")) or 1) then openAt = math.min(openAt or 99, t.minLevel) else byLevel = false end
          end
        end
      end
      local opts = nextBases(false)
      cur.titleText:SetText((Style.ShortZone(data.zoneName or "Zone")) .. (forNow and " done for now" or " done"))
      local wait = ""
      if forNow and later > 0 then
        wait = later .. (later == 1 and " quest here opens " or " quests here open ") .. ((byLevel and openAt) and ("at " .. openAt) or "later") .. ". "
      end
      cur.detail:SetText(wait .. (#opts > 0 and "Pick your next home base:" or "Other zones: Where to? on the card's rail."))
      -- (clickable, so a zone can be picked from here)
      if #opts > 0 then cur.choice = { rows = opts }; fillChoice() end
    elseif not i and ns.Engine.planDone and not (data.special or data.branch) then
      -- the plan finished: at 60, done (no rows - nothing left to level); below it, your next home bases
      -- (Card.UpdateInner fills it once: refreshes standing here change nothing on it)
      cur.doneData, cur.doneLvl, cur.doneFin = data, (UnitLevel and UnitLevel("player")) or 1, ns.Engine.Finishing()
      if maxed then
        -- (level 60: the pick - one thing to do next, held until it's done. UI/Card/Sixty.lua over Endgame.lua; drawn
        -- again when your log changes, cur.doneSig, or the pick does, cur.pickSig)
        cur.celebrate = true
        cur.doneSig = ns.ClearLog and ns.ClearLog.Build().sig
        Card.FillPick(cur.titleText, cur.detail, look)
        cur.pickSig = Card.PickSig()
      else
        local opts = {}
        for _, r in ipairs(nextBases(true)) do if r.route and (r.questsLeft or 0) > 0 then opts[#opts + 1] = r end end
        cur.titleText:SetText("Route complete")
        cur.detail:SetText("You've finished your plan. " .. (#opts > 0 and "Pick your next home base:" or "Other zones: Where to? on the card's rail."))
        if #opts > 0 then cur.choice = { rows = opts }; fillChoice() end
      end
    else cur.titleText:SetText("Route complete"); cur.detail:SetText("That's the end of the plan.") end
    setNote("")
    Card.SetButtons(nil); return
  end
  Card.zoneDoneSince = nil -- (a step to show: the zone you picked is not done)
  -- switched to a zone you're ready for (ns.Ready): one line and Stay under the headline; the card is the way there
  -- an elite quest near you (ns.Elite): the headline asks about it; the arrow and the rows stay on your step until you answer
  local el = not ns.Engine.view and ns.Elite and ns.Elite.Suggest()
  if el then
    local head, sub = ns.Elite.Words(el)
    look(C.warn, "icon-note")
    cur.titleText:SetText(head); cur.detail:SetText(sub); setNote("")
    cur.elite = el
    cur.eliteGroup:Show(); cur.eliteSkip:Show()
    Card.SetButtons(steps()[i]); return
  end
  local sw = not ns.Engine.view and ns.Ready and ns.Ready.Switched()
  if sw then cur.readyLine:SetText("Off to " .. sw.zone); cur.readyLine:Show(); cur.readyStay:Show(); cur.ready = sw end
  local s = steps()[i]
  local kind = Style.Kind(s)
  local title, detail = Card.Describe(s)
  -- a trip: the leg you are on is the step you're on ("Fly to Westfall", then where it ends under it), not the far
  -- step it leads to or a list of legs
  local headTrip, headLegs = Card.TripHead(s)
  if headTrip then
    local head
    kind, title, head = Card.TripTitle(headLegs)
    detail = Card.TripGoal(s, headLegs, head)
    -- (to a flight master or flying from one: the headline names the flight path, who stands there goes under it, small)
    -- the headline is the town, the flight map's name ("Fly to Aerie Peak"); under it, small, its zone and who:
    -- "The Hinterlands - from Stormwind (Dungar Longdrink)"
    local l1 = headLegs[1]
    local sub = {}
    if l1.zone then sub[#sub + 1] = l1.zone end
    if l1.npc then sub[#sub + 1] = (l1.how == "fly" and l1.from) and ("from " .. l1.from .. " (" .. l1.npc .. ")") or (l1.npc .. ", flight master") end
    -- (two lines then, one each: a long goal drops its zone - Card.TripGoal's short form; wrapped, it made three)
    if #sub > 0 then
      if detail and #detail > Card.GOAL_SHORT then detail = Card.TripGoal(s, headLegs, head, true) end
      detail = "|cff8e99ad" .. table.concat(sub, " - ") .. "|r" .. (detail and ("\n" .. detail) or "")
    end
  end
  look(kind.color, kind.icon, kind)
  local status = ns.Engine.Status(i)
  local group = ns.Engine.Group(i)
  -- ("Do these here" only once you're there: on the way, the headline is the leg)
  local multi = s.k == "obj" and #group > 0 and not headTrip
  if multi then title = Style.Hex(kind.color) .. "Do these here|r" end
  cur.titleText:SetText(title)
  local bits = {}
  if detail and not multi then bits[#bits + 1] = detail end
  -- (the zone only when the header names another: repeating it wraps the coordinates)
  -- (a trip: not the far step's zone and coordinates - the detail says where it ends)
  do local sc = section(i); if s.zone and not headTrip and not (sc and sc.zone == s.zone) then bits[#bits + 1] = Style.ShortZone(ns.Util.ZoneShown(s.m, s.zone)) end end
  -- (an unknown step's spot is only its place in the order: no coordinates, no map button)
  -- ("67, 24" never breaks inside: a no-break space - the game wraps at spaces, and since Later widened the tool row a
  -- pick-up's "from Yorba Screwspigot - 67, 24" broke before the 24)
  if s.x and s.y and not s.unknown and not headTrip then bits[#bits + 1] = string.format("|cff8e99ad%.0f,\194\160%.0f|r", s.x * 100, s.y * 100) end
  -- the walking path knows the floor heights: say when the stop is upstairs (a tower top) or below (a cellar, a cave)
  -- (only indoors - outdoors a height difference is a hill, the same rule as the arrow)
  if s.z and s.z0 and math.abs(s.z - s.z0) >= 6 and ns.Arrow and ns.Arrow.Indoors and ns.Arrow.Indoors() then
    bits[#bits + 1] = string.format("|cff8fd3ff%s %d yd|r", s.z > s.z0 and "up" or "down", math.floor(math.abs(s.z - s.z0) + 0.5))
  end
  cur.detail:SetText(table.concat(bits, " - "))
  cur.map:SetShown((s.m and s.x and not s.unknown) or s.k == "fly" or false)
  cur.nope:SetShown((s.q and s.q > 0 and not ns.Engine.view) and true or false)
  -- (the plan's own step only for a no-progress quest from a visit you are past: Next.CanDismiss)
  cur.notNow:SetShown((not ns.Engine.view and ns.Engine.planned and ns.Next and ns.Next.CanDismiss and ns.Next.CanDismiss(i)) and true or false)
  cur.notOffered:SetShown((s.k == "accept" and s.q and s.q > 0 and not ns.Engine.view and not ns.State.OnQuest(s.q)) and true or false)
  cur.later:SetShown((s.k == "accept" and not ns.Engine.view and ns.Engine.CanLater and ns.Engine.CanLater(i)) and true or false)
  if s.k == "obj" and s.unknown then
    -- work the quest data lists none of: the game's own lines for the quest, as the quest log has them (none: one bar
    -- that says to look there)
    local q = ns.State.Quest(s.q)
    local objs = q and q.on and q.objectives or {}
    if #objs == 0 then local b = bar(); b:Set(0, kind.color, "See your quest log", ""); b:Show() end
    for n, o in ipairs(objs) do
      if o.need and o.need > 0 then objectiveBar(bar(), s, o, kind, n)
      else local b = bar(); b:Set(o.finished and 1 or 0, kind.color, o.text, ""); b:Show() end
    end
  elseif s.k == "obj" then
    objectiveBar(bar(), s, ns.Engine.ObjectiveFor(s), kind)
    for _, j in ipairs(group) do local g = steps()[j]; objectiveBar(bar(), g, ns.Engine.ObjectiveFor(g), Style.Kind(g)) end
  elseif s.k == "grind" then
    local need = UnitXPMax("player"); local b = bar(); b:Set(UnitXP("player") / need, kind.color, "Level " .. UnitLevel("player"), string.format("%d/%d", UnitXP("player"), need)); b:Show()
  end
  if ns.Engine.view then
    setNote("Just looking - your progress isn't changed.", C.sub)
  else
    Card.groundShown = nil
    local text, color = Card.StepNote(s, i, status, headTrip)
    -- a quest newer than the original game: the quest data for those is younger and can miss what unlocks them
    if s.k == "accept" and Card.IsNewQuest(s.q) then cur.fq:Show() end
    if s.chainStart and ns.Stitch and ns.Stitch.Refuse then cur.noChain:Show() end
    -- the same mobs nearer the quest giver, in fewer numbers (s.also = "Hillsbrad Foothills:16", route2.js): why the
    -- plan farms them further away
    local also = Card.AlsoNote(s)
    if also then text = (text and text ~= "") and (text .. "\n" .. also) or also end
    -- (a quest the plan has earlier, taken up again here, says so in it: "Skipped earlier: +2.8k XP for ~12 min")
    -- the one grounded line (Explain.Ground) in its place: why the card left the plan's step (a quest from behind you:
    -- where, what it pays, how long), or what the plan's own odd step connects to later. A trip's lines have it already
    -- (not while clearing your log at 60: no plan to have left, and no minutes - ClearLog.lua)
    local ground = not ns.Engine.finishNow and Card.groundShown ~= i and ns.Explain and ns.Explain.Ground(i)
    local side = ground and ("|cffffd25a" .. ground .. "|r") or nil
    if side then text = (text and text ~= "") and (side .. "\n" .. text) or side end
    -- live reordering picked this step because you are at it: that is exactly when its warnings and the full-log
    -- alert matter, so they stay, and the plan's own next step is a dim line under them
    -- a hand-in run here: say it - the moment the questing was for
    local run = ns.Next and ns.Next.Batch and ns.Next.Batch(i)
    if run then
      local rl = string.format("|cffffd100Hand-in run here: %d quests, about %s XP|r", run.n, BreakUpLargeNumbers and BreakUpLargeNumbers(run.xp) or tostring(run.xp))
      text = (text and text ~= "") and (rl .. "\n" .. text) or rl
    end
    -- (the options' "Step notes" off: hints go, warnings stay)
    if ns.db.cardNotes == false and color ~= C.warn and color ~= C.bad then text = "" end
    setNote(text, color)
  end
  cur.choice = nil
  fillChoice()
  Card.SetButtons(s)
end


-- The card hangs from its top: anchored elsewhere (as a drag can leave it), every change of height moves its top -
-- and the Target button, which sits above that top and can't move in combat, is left out of place. Out of combat only
-- (the card's anchor is ours, but it carries the secure buttons' place with it). A card never dragged hangs from its
-- top too (Card.DEFAULT_POS), and a place saved by an older version is made one.
-- Its place is kept in the game's own units (what it measures at scale 1), never in the card's scaled ones: the game
-- multiplies a frame's offsets by its scale, so a place saved at one scale would be off the screen at a bigger one.
-- { "ABS", left, top } in UIParent units.
function Card.AnchorTop()
  if not f or InCombatLockdown() then return end
  if Style.SavePos(f, "cardPos", "TOPLEFT") then Card.ApplyPos() end
end
-- set the card at its saved place for its current scale; off the screen (or no place yet), the default place
Card.DEFAULT_POS = { "TOPRIGHT", "RIGHT", -60, 230 }
function Card.ApplyPos()
  if not f or InCombatLockdown() then return end
  local p = ns.db.cardPos
  f:ClearAllPoints()
  if Style.PlaceSaved(f, "cardPos", "TOPLEFT") then -- (kept: Style.SavePos)
  elseif type(p) == "table" and p[1] and p[2] then
    f:SetPoint(p[1], UIParent, p[2], tonumber(p[3]) or 0, tonumber(p[4]) or 0) -- an older save: where it was...
    if f:GetLeft() and f:GetTop() then return Card.AnchorTop() end -- ...hung from its top from now on
  else
    local d = Card.DEFAULT_POS; f:SetPoint(d[1], UIParent, d[2], d[3], d[4])
  end
  if not Card.OnScreen() then Card.ResetPos(true) end
end
-- is enough of the card on the screen to grab? (a corner of it, in screen units)
function Card.OnScreen()
  local l, t, r, b = f:GetLeft(), f:GetTop(), f:GetRight(), f:GetBottom()
  if not (l and t and r and b) then return true end
  local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local W, H = UIParent:GetWidth(), UIParent:GetHeight()
  return r * s > 40 and l * s < W - 40 and t * s > 40 and b * s < H - 20
end
-- back to the default place (/bee card reset; or by itself when it was off the screen)
function Card.ResetPos(quiet)
  if not f or InCombatLockdown() then return end
  ns.db.cardPos = nil
  f:ClearAllPoints(); local d = Card.DEFAULT_POS; f:SetPoint(d[1], UIParent, d[2], d[3], d[4])
  if not quiet then f:Show(); ns.Print("Card back at its place, at the normal size.") elseif ns.Why then ns.Why("card", "the card was off the screen: put back at its place") end
  C_Timer.After(0, Card.PlaceSecure)
end


-- the rail shown or not (its tab, a collapsed card): the card's width and its content's left edge follow it. The
-- step keeps its room: the rail's width is added to the card's
function Card.ApplyRail()
  local w = ns.Rail.Width()
  if w == RAILW then return end
  RAILW, LPAD = w, PAD + w; Card.RAILW, Card.LPAD = RAILW, LPAD
  f:SetWidth(ns.db.cardWidth + w)
  -- (each of them anchored again whole, as build placed it, from the new left edge)
  local cur = f.cur
  f.title:ClearAllPoints(); f.title:SetPoint("TOPLEFT", LPAD, -11 + Style.M.cardHeadY); f.title:SetPoint("RIGHT", f.count, "LEFT", -8, 0)
  f.prog:ClearAllPoints(); f.prog:SetPoint("TOPLEFT", LPAD, -28); f.prog:SetPoint("TOPRIGHT", -PAD, -28)
  cur:ClearAllPoints(); cur:SetPoint("TOPLEFT", LPAD, -40); cur:SetPoint("RIGHT", -PAD, 0)
  cur.accent:ClearAllPoints(); cur.accent:SetPoint("TOPLEFT", f, "TOPLEFT", w, -40); cur.accent:SetPoint("BOTTOMLEFT", cur, "BOTTOMLEFT", -PAD, 0)
  if C_Timer then C_Timer.After(0, Card.PlaceSecure) end
end

local LINK_H = 14 -- the height of the small "not now" link
layoutCard = function()
  if not f then return end
  local cur = f.cur
  Card.ApplyRail(); ns.Rail.Update()
  local x0 = 50
  -- give text explicit widths so wrapped heights are measured correctly
  local inner = (f:GetWidth() or ns.db.cardWidth) - PAD - LPAD
  -- the tool row under the distance, from the right: Map, then the quest icons. The title and the detail line keep
  -- clear of it (the title runs beside it when it takes two lines).
  local toolW, tx = 0, 0
  if cur.map:IsShown() then toolW = Card.MAP_W; tx = Card.MAP_W + Card.TOOL_GAP end
  for _, b in ipairs({ cur.notOffered, cur.nope, cur.later }) do
    if b:IsShown() then
      if b == cur.later then Card.Fit(b) end
      b:ClearAllPoints(); b:SetPoint("TOPRIGHT", cur, "TOPRIGHT", -tx, -18)
      toolW = tx + (b == cur.later and b:GetWidth() or Card.TOOL); tx = toolW + Card.TOOL_GAP
    end
  end
  -- (a title that fits on its line takes it up to the distance: its line is above the tool row. One that wraps runs
  -- beside the tool row; the detail under two lines of it is already past the row and has the width back)
  -- (the level 60 pick has no distance: its headline takes the whole line)
  local wide = inner - x0 - ((cur.six == "pick") and 0 or DIST_W) - 4
  cur.titleText:SetWidth(wide)
  if cur.six ~= "pick" and (cur.titleText:GetStringWidth() or 0) > wide then cur.titleText:SetWidth(inner - x0 - math.max(DIST_W, toolW) - 4) end
  Card.CapLines(cur.titleText, 2)
  local past = toolW > 0 and cur.titleText:GetStringHeight() + 4 >= 18 + Card.TOOL
  cur.detail:SetWidth(inner - x0 - math.max(44, past and 0 or toolW + 6)); cur.note:SetWidth(inner - x0)
  local y = cur.titleText:GetStringHeight() + 4 + ((cur.detail:GetText() or "") ~= "" and cur.detail:GetStringHeight() or 0)
  y = math.max(y, 38)
  for k = 1, cur.nbars or 0 do
    local b = cur.bars[k]
    local h = cur.headAt and cur.headAt[k]
    if h then h:ClearAllPoints(); h:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -(y + 9)); h:SetPoint("RIGHT"); h:Show(); y = y + 9 + 11 end
    b:ClearAllPoints(); b:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -(y + 8)); b:SetPoint("RIGHT")
    y = y + 8 + 18
  end
  -- "not now": a row of its own under the title, detail and bars, from the text's left edge, as wide as its words.
  -- (Nothing of the Target / use-item buttons here: they float above the card - Card.PlaceSecure.)
  local nn = cur.notNow
  if nn:IsShown() then
    local sw = nn.label:GetStringWidth() or 0
    nn:SetWidth(math.min(inner - x0, sw > 0 and math.ceil(sw) + 14 or 60))
    y = y + 7
    nn:ClearAllPoints(); nn:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -y)
    y = y + LINK_H
  end
  if cur.eliteSkip:IsShown() then
    Card.Fit(cur.eliteGroup, 18); Card.Fit(cur.eliteSkip, 18)
    y = Card.LinkRow(cur, x0, y + 8, inner, { cur.eliteGroup, cur.eliteSkip }, {}, 18)
  end
  if cur.readyStay:IsShown() then
    y = y + 7
    Card.Fit(cur.readyStay, 16)
    -- (Stay right of the line when both fit, else under it)
    local lw = cur.readyLine:GetStringWidth() or 0
    cur.readyLine:ClearAllPoints(); cur.readyLine:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -(y + 2))
    cur.readyStay:ClearAllPoints()
    if x0 + lw + 8 + cur.readyStay:GetWidth() <= inner then
      cur.readyLine:SetWidth(0); cur.readyStay:SetPoint("LEFT", cur.readyLine, "RIGHT", 8, 0)
      y = y + 16
    else
      cur.readyLine:SetWidth(inner - x0)
      y = y + 2 + cur.readyLine:GetStringHeight() + 4
      cur.readyStay:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -y)
      y = y + 16
    end
  end
  -- (the tags after "not now" on its line, onto the next when they don't fit)
  local tags = {}
  for _, tagBtn in ipairs({ cur.fq, cur.noChain }) do if tagBtn:IsShown() then Card.Fit(tagBtn); tags[#tags + 1] = tagBtn end end
  if #tags > 0 then
    if nn:IsShown() then y = y - LINK_H; table.insert(tags, 1, nn) else y = y + 7 end
    y = Card.LinkRow(cur, x0, y, inner, tags, {}, LINK_H)
  end
  if (cur.note:GetText() or "") ~= "" then
    cur.note:ClearAllPoints(); cur.note:SetPoint("TOPLEFT", cur, "TOPLEFT", x0, -(y + 7))
    y = y + 7 + cur.note:GetStringHeight()
  end
  if cur.choice then
    for k = 1, #cur.choice.rows do
      local r = cur.optRows[k]
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", cur, "TOPLEFT", x0 - 6, -(y + (k == 1 and 10 or 5))); r:SetPoint("RIGHT", cur, "RIGHT", 0, 0)
      y = y + (k == 1 and 10 or 5) + 40
    end
  end
  y = Card.LayoutSixty(cur, x0, y)
  cur:SetHeight(y)
  local top = 40 + y + 14
  f.line:Hide()
  if ns.db.collapsed then
    for _, r in ipairs(f.rows) do r:Hide() end
    f.eta:Hide(); f.ret:Hide(); f.leave:Hide(); f.drop:Hide(); f.dropWanted = nil
    f.finish:Hide(); f.review:Hide()
    for _, b in pairs(f.btn) do b:Hide() end
    -- (and every row under the card: the reminders, offers and Undo; the side rail and its tab: Rail.Update)
    for _, row in pairs(Card.ExtraRows()) do row:Hide() end
    f.ctl:ClearAllPoints(); f.ctl:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD + 4, -top + 6)
    f.btn.min:Show(); f.btn.min:ClearAllPoints(); f.btn.min:SetPoint("RIGHT", f.ctl, "RIGHT")
    f:SetHeight(top + 8)
    C_Timer.After(0, Card.PlaceSecure)
    return
  end
  -- (the plan from its own place, not from the step on the card, which can be filed far ahead. The card's step
  -- itself isn't listed again)
  local shownI = ns.Engine.Shown()
  local base = ns.Engine.PlanAt and ns.Engine.PlanAt() or shownI
  -- (level 60, the hub on the card - What now?, the log's overview: no plan steps under it; the plan is over)
  local up = cur.six and {} or Card.NextRows(shownI, base, 8)
  local grouped = {}; for _, j in ipairs(ns.Engine.Group(ns.Engine.Shown() or 0)) do grouped[j] = true end
  local rows = {}
  -- a trip of several legs: the legs after the one on the card come first, one row each - you land, and the next one
  -- moves up to the card. Not a numbered list on the card itself: the headline stays the leg you're on
  local nShow = ns.db.showNext or 3
  if nShow > 0 and not cur.dungeon and shownI then
    local _, legs = Card.TripHead(steps()[shownI])
    if legs and legs[2] then
      for n = 2, math.min(#legs, 4) do rows[#rows + 1] = { leg = legs[n] } end
    end
  end
  local cap = math.min(#f.rows, nShow + #rows)
  -- (inside a dungeon: only work in there - Card.InInstance; the plan's steps out in the world come back as you walk out)
  for _, j in ipairs(up) do if not grouped[j] and #rows < cap and (not cur.dungeon or Card.InInstance(j)) then rows[#rows + 1] = j end end
  for k, r in ipairs(f.rows) do
    local i = rows[k]
    if type(i) == "table" then
      local l = i.leg
      local kind = legKind(l)
      r.index, r.base, r.cnt = nil, nil, nil
      r.dot:SetVertexColor(kind.color[1], kind.color[2], kind.color[3], 0.9)
      r.text:SetText((legText(l, kind))); r.text:SetAlpha(1 - (k - 1) * 0.15)
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", f, "TOPLEFT", LPAD - 4, -top); r:SetPoint("RIGHT", -PAD, 0); r:Show()
      top = top + 20
    elseif i then
      local s = steps()[i]; local kind = Style.Kind(s)
      r.index = i
      r.dot:SetVertexColor(kind.color[1], kind.color[2], kind.color[3], 0.9)
      -- objectives coming up show your live count, so half-done ones are obvious
      local o = s.k == "obj" and ns.Engine.ObjectiveFor(s)
      local cnt = o and o.need and o.need > 0 and string.format("  |cff8a93a6%d/%d|r", o.have or 0, o.need) or ""
      r.base, r.cnt = (Card.Describe(s)), cnt
      r.text:SetText(r.base .. cnt); r.text:SetAlpha(1 - (k - 1) * 0.2)
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", f, "TOPLEFT", LPAD - 4, -top); r:SetPoint("RIGHT", -PAD, 0); r:Show()
      top = top + 20
    else r:Hide() end
  end
  if #rows > 0 then
    -- vertical line from under the icon disc down to the last timeline dot
    local lastCentre = top - 10 -- top already moved past the last row
    f.line:Show(); f.line:ClearAllPoints()
    f.line:SetPoint("TOP", cur.disc, "BOTTOM", 0, -4)
    f.line:SetHeight(math.max(1, lastCentre - (40 + 38 + 4)))
  end
  top = top + 8
  Card.LayoutFooter(top)
end

function Card.UpdateProgress()
  if not f then return end
  -- inside a dungeon: its quests' objectives, done of all
  local dg = f.cur and f.cur.dungeon
  if dg then
    f.count:SetText(dg.total > 0 and string.format("%d/%d", dg.done, dg.total) or "")
    f.progFill:SetWidth(math.max(0.001, (f.prog:GetWidth() or 0) * (dg.total > 0 and dg.done / dg.total or 0)))
    return
  end
  local d = BeelineData
  -- (level 60 on your plan - What now? or finishing your log: the plan's stretch between flights is leveling's count,
  -- not yours; the footer says what's left)
  if d and not d.zoneRoute and ns.Rail.AtSixty() then
    f.count:SetText(""); f.progFill:SetWidth(0.001)
    return
  end
  -- progress through this zone (a fresh plan doesn't reset it to nothing; the whole plan is in /bee list)
  local done, total, zone = ns.Engine.LegProgress()
  if not (d and d.dungeon) then zone = nil end -- (the header line names it: "Leveling - Azshara"; a trip's names the trip)
  f.count:SetText(total > 0 and string.format("%s%d/%d", zone and (Style.ShortZone(zone) .. "  ") or "", done, total) or "")
  f.progFill:SetWidth(math.max(0.001, (f.prog:GetWidth() or 0) * (total > 0 and done / total or 0)))
end


-- the top line: the route you are on (Rail.HeaderText: "Leveling - Azshara", on a side trip the trip's name)
function Card.Header()
  local i = ns.Engine.Shown()
  local sec = i and section(i)
  local z = sec and sec.zone
  -- (a stop in another zone than its stretch - a hand-in pulled in on the way: that zone, not the stretch's)
  local st = i and steps()[i]
  if st and st.zone and z and st.zone ~= z then z = st.zone end
  f.title:SetText(ns.Rail.HeaderText(z))
end
-- A count moved ("Gnoll Paws: 3/8", State.lua FR_PROGRESS): only the bars and counts on the card change - its text,
-- height and buttons stay (a full redraw on every kill costs ms; this is a few bars).
function Card.Counts()
  if not f then return end
  local cur = f.cur
  if cur.dungeon or (cur.animOut and cur.animOut:IsPlaying()) then return Card.Update(false) end
  for n = 1, cur.nbars or 0 do
    local b = cur.bars[n]
    local L = b and b.live
    if L then
      local o
      if L.idx then local q = ns.State.Quest(L.s.q); o = q and q.on and q.objectives[L.idx] else o = ns.Engine.ObjectiveFor(L.s) end
      local sig = o and ((o.have or 0) .. "/" .. (o.need or 0) .. (o.finished and "f" or "") .. (o.text or "")) or ""
      if sig ~= b.liveSig then b.liveSig = sig; objectiveBar(b, L.s, o, L.kind, L.idx) end
    end
  end
  for _, r in ipairs(f.rows or {}) do
    local s = r:IsShown() and r.index and r.base and steps()[r.index]
    if s and s.k == "obj" then
      local o = ns.Engine.ObjectiveFor(s)
      local cnt = o and o.need and o.need > 0 and string.format("  |cff8a93a6%d/%d|r", o.have or 0, o.need) or ""
      if cnt ~= r.cnt then r.cnt = cnt; r.text:SetText(r.base .. cnt) end
    end
  end
end

function Card.Update(animate)
  if not f then return end
  local t0 = debugprofilestop and debugprofilestop()
  Card.UpdateInner(animate)
  if t0 and ns.Time then ns.Time("card", debugprofilestop() - t0) end
end
-- (timed: what a card redraw costs in your game shows in /bee report)
function Card.UpdateInner(animate)
  local i = ns.Engine.Shown()
  -- (inside a dungeon the header is the dungeon's: Card.FillDungeon)
  if not (f.cur.dungeon and ns.Dungeon and ns.Dungeon.Inside()) then Card.Header() end
  Card.UpdateProgress()
  f.eta:SetText((ns.db.cardZones ~= false or (BeelineData and BeelineData.dungeon)) and Card.FooterText(i) or "") -- (a dungeon route's parts show whatever the zones option)
  local cur = f.cur
  if animate then
    cur.animOut:Stop(); cur.animIn:Stop(); cur.pop:Stop()
    cur.pop:Play(); cur.animOut:Play()
  elseif not cur.animOut:IsPlaying() then
    -- (the plan finished and still is - same plan, same level, no step looked at, not in a dungeon or the demo: the card
    -- already says so; no FR_STEP refill. Laid out all the same: collapse / expand, the rail and a setting's width come
    -- through Card.Update - skipped too, a level 60 card collapsed stayed shrunk and the expand button did nothing)
    local data = BeelineData
    local same = not i and cur.doneData and cur.doneData == data and ns.Engine.planDone and not ns.Engine.view
      and not (ns.Demo and ns.Demo.active) and cur.doneLvl == ((UnitLevel and UnitLevel("player")) or 1)
      and not (ns.Dungeon and select(2, ns.Dungeon.Inside())) and cur.doneFin == ns.Engine.Finishing()
      and (not cur.doneSig or cur.doneSig == ns.ClearLog.Sig())
      and (cur.six ~= "pick" or cur.pickSig == Card.PickSig())
    if not same then Card.Fill() end
    Card.Layout()
  end
end
-- a footer row's data changed (reminder, offer, "also hand in", drop count): lay the card out again, once a frame.
-- Not FR_STEP: that re-runs the engine's step listeners, the pins, the list and the zones panel.
local repaint = ns.Debounce(0, function()
  if f and not f.cur.animOut:IsPlaying() then Card.Layout() end -- (the animation lays it out when it ends)
end)
function Card.Repaint() if f then repaint() end end
-- The rows under the card: what it takes next, in the order it will take it, n at most (step indices).
-- 1. the card on a trip: the step its last leg goes to (Engine.TripStop: the work by where you land - Mount Hyjal's
--    foothills by Bluebell, not the summit's flight path the visit was planned to open with);
-- 2. the solve's own order after the card's step (Next.res, when it is the solve for this card);
-- 3. the plan's order from its place.
-- A quest's step of one kind is listed once (a stop added for a chain start beside the plan's own: "Accept Cleansing
-- Winds" twice), the first the card takes; nor the card's own again. Looking at another step: the plan's order.
local rowsSeen, rowsUsed = {}, {}
function Card.NextRows(shownI, base, n)
  local E, list, out = ns.Engine, steps(), {}
  wipe(rowsSeen); wipe(rowsUsed)
  local function keyOf(j) local s = list[j]; return s and s.q and s.q > 0 and (s.k .. ":" .. s.q) or nil end
  local k0 = shownI and keyOf(shownI)
  if k0 then rowsSeen[k0] = true end
  local function add(j)
    if not j or j == shownI or rowsUsed[j] or #out >= n or not list[j] or E.IsDone(j) then return end
    local k = keyOf(j)
    if k then if rowsSeen[k] then return end rowsSeen[k] = true end
    rowsUsed[j] = true; out[#out + 1] = j
  end
  local cs = shownI and list[shownI]
  if cs and not E.view then
    if E.IsTrip(cs) and E.TripStop then
      local t = E.TripStop(cs)
      local idx = t and E._planIndex and E._planIndex().idx[t]
      add(idx)
    end
    local res = ns.Next and ns.Next.res
    if res and res.first and res.first.step == shownI then
      for _, st in ipairs(res.seq or {}) do if st.step then add(st.step) end end
    end
  end
  for _, j in ipairs(E.Upcoming(base and base ~= shownI and base - 1 or shownI, n + 6)) do add(j) end
  return out
end
-- the switch to a zone you're ready for the card shows (ns.Ready.Switched), or nil
function Card.ReadyShown() return f and f.cur and f.cur.ready or nil end

ns.On("FR_LOADED", function() build(); f:SetShown(not ns.db.hidden); Card.Update() end)
ns.On("FR_STEP_DONE", function() if f then Card.Update(true) end end)
ns.On("FR_STEP", function() Card.Update(false) end)
ns.On("FR_ZONETRIPS", function() if f and Card.zoneDoneSince then Card.Update(false) end end) -- (the next bases' trips are in)
ns.On("FR_PROGRESS", function() Card.Counts() end) -- (a count moved: "Gnoll Paws: 3/8")
ns.On("FR_DUNGEON", function() if f then Card.Update(false) end end) -- walked into or out of a dungeon
ns.On("FR_XP", function() local s = ns.Engine.CardAt() and steps()[ns.Engine.CardAt()]; if f and s and s.k == "grind" and not f.cur.animOut:IsPlaying() then Card.Fill(); Card.Layout() end end)
ns.On("FR_TOGGLE", function() if not f then return end; ns.db.hidden = not ns.db.hidden; f:SetShown(not ns.db.hidden) end)
-- a setting changed (Style applied the scale): the card's width and contents, the Target macro (out of combat; the
-- card refills the button then), and next frame the same place on the screen at the new scale. Not for the settings
-- of the arrow and the map pins
Card.OTHERS_KEYS = { arrow = true, arrowScale = true, gameNav = true, pins = true, pinCount = true, pathLine = true, meshLine = true,
  miniPin = true, miniPinScale = true, miniPath = true }
ns.On("FR_SETTINGS", function(key)
  if not f or Card.OTHERS_KEYS[key] then return end
  local i = ns.Engine.Shown and ns.Engine.Shown()
  if i and BeelineData then pcall(Card.SetButtons, BeelineData.steps[i]) end
  f:SetWidth(ns.db.cardWidth + RAILW); Card.Update()
  C_Timer.After(0, function() if f then Card.ApplyPos(); Card.PlaceSecure() end end)
end)
-- leg = the arrow points at a waypoint on the way (the flight master, the pier), not the step: say which, so
-- "40 yd" next to a step a zone away is not read as the distance to the step
-- (a ride points at the first place on the road there - a zone crossing, or a town on the way: "via")
local LEG_WORD = { fly = "FM ", via = "FM ", boat = "dock ", ride = "via " }
ns.On("FR_DISTANCE", function(yards, arrived, leg)
  if not f then return end
  local prefix = leg and LEG_WORD[leg] and ("|cff8a93a6" .. LEG_WORD[leg] .. "|r") or ""
  f.cur.dist:SetText(arrived and "|cff5cdc7ain the area|r" or (yards and (prefix .. Style.Distance(yards)) or ""))
end)
ns.On("PLAYER_REGEN_DISABLED", function() if f and ns.db.combatFade and f:IsShown() then UIFrameFadeOut(f, 0.25, f:GetAlpha(), 0.35) end end)
ns.On("PLAYER_REGEN_ENABLED", function() if f and f:GetAlpha() < 1 then UIFrameFadeIn(f, 0.25, f:GetAlpha(), 1) end end)

