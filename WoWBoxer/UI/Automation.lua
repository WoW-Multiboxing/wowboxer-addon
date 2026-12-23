--[[ WoWBoxer – the Automation bookmark (docs/automation-ui.md, docs/automation-policy.md §2): how many automations are on,
  a preset row (Off, Recommended, Everything, Custom) and one card per group with one switch and one line. Customize
  opens a card in place with its single switches, dropdowns and extras; one card is open at a time. Options live in
  WoWBoxerDB.settings.auto (account-wide); the groups and presets are in Auto.lua. Everything here waits for Save. ]]
local _, ns = ...
local UI, W = ns.UI, ns.Widgets
local AP = {}
ns.AutomationPage = AP
local tab = { key = "automation", label = "Automation", icon = "Trade_Engineering",
  tip = "What WoWBoxer does by itself for your squad: invites, quests, dialogs, resurrections, summons, the vendor." }
--- Rail state word: OFF when nothing is on, BASIC while only the built-in defaults are (resurrections, summons, alerts).
function tab.badge()
  if not ns.Auto or ns.Auto.anyOn() then return end
  return ns.Auto.count() == 0 and "OFF" or "BASIC", "warn"
end

local function AU() return ns.Auto end
local function settings() return ns.Core.db.settings end

--- Set "Accept from"; Everyone warns first.
function AP.setFrom(v)
  if v == "everyone" then
    UI.Popup("Anyone can then invite you, share quests or summon you.", {
      { "Use Everyone", function()
          ns.Draft.wrap(function() settings().acceptFrom = "everyone" end)
          ns.Core.log("info", "automation: accept from everyone"); UI.Refresh() end,
        "Every automation that accepts something does it for anyone." },
      { "Cancel", function() UI.Refresh() end, "Keeps your choice." } })
    return
  end
  settings().acceptFrom = v
  ns.Core.log("info", "automation: accept from " .. v)
  UI.Refresh()
end

-- ------------------------------------------------------------------ sizes and texts
local TOP, GAP = 64, 5            -- the first card's top, the room between cards
local HEAD, HEAD_OPEN = 56, 43    -- a card's own row: all closed, one open
local PITCH, PAD = 33, 6          -- a row inside an open card, the room under the last one
local FULL, HALF, STEP = 652, 322, 330
local TEXT_X = 62                 -- where a switch row's name starts (right of the switch)
-- one short line per switch: what happens, short enough to show whole (the tooltip has the full text)
local LINE = {
  invite = "When a squad member invites you.",
  autoInvite = "Adds who is missing.",
  questShared = "Takes quests the squad shares.",
  questAny = "Also quests the leader didn't take.",
  share = "Leader: shares every new quest.",
  turnin = "Hands in finished quests.",
  dialog = "Picks what the leader picks.",
  flyLeader = "Talk to a flight master to follow.",
  res = "From a squad member.",
  summon = "When a squad member summons you.",
  rolecheck = "When your squad leads the group.",
  sell = "Grey items, your list.",
  repair = "Keeps at least 1 gold.",
  restock = "Buys candles, ankhs, ammo and so on.",
  whispers = "Followers' whispers reach the leader.",
  followWarn = "When a follower stops.",
  questCheck = "When a follower misses a quest.",
  autoEquip = "Better gear.",
  chat = "One chat line per automatic action.",
}
-- what each preset means, beside the row
local PRESET_LINE = {
  start = "Only the basics are on – try Recommended.",
  off = "Nothing happens by itself.",
  recommended = "A good set for any squad.",
  everything = "Also gear, greed, reagents and flights.",
  custom = "Your own mix.",
}
AP.PRESETS = {
  { "off", "Off", "Turns every automation off. Your own mix is remembered under Custom." },
  { "recommended", "Recommended", "Invites, quests, dialogs, resurrections, summons, role checks, selling junk, repairing and all alerts. " ..
    "Not: Accept any quest, Restock reagents, Auto-equip, Auto greed, Fly where leader flew, Revive together, Loot method." },
  { "everything", "Everything", "Turns every automation on, also the ones that equip gear, roll Greed, spend gold on reagents and " ..
    "abandon quests without asking." },
  { "custom", "Custom", "Your own mix. Lights up by itself when you change a switch; after another preset, a click brings your mix back." },
}

--- The full help of a dropdown option (Abandon together, Quest givers): what each choice does, for the tooltip.
local function modesTip(o)
  local t = { o[3] }
  for _, m in ipairs(AU().MODES[o.modes].list) do t[#t + 1] = m[2] .. ": " .. m[3] end
  return table.concat(t, "\n")
end
local function modeValues(mode) local v = {}; for _, m in ipairs(mode.list) do v[#v + 1] = { m[1], m[2], m[3] } end return v end

--- Open one card (nil: close all).
function AP.openGroup(key)
  AP.open = key
  W.closeMenus()
  UI.Refresh()
end
--- A click in the preset row.
function AP.pick(name)
  local done = false
  ns.Draft.wrap(function() done = AU().pickPreset(name) end)
  if done then ns.Core.log("info", "automation preset: " .. name) end
  -- Custom with no mix to bring back: show where the single switches are
  if name == "custom" and not done and not AP.open then AP.open = AU().GROUPS[1][1] end
  UI.Refresh()
end

-- ------------------------------------------------------------------ the rows inside an open card
--- A row's frame: name and one muted line at x; returns card, label, line.
local function rowCard(body, width, x)
  local card = W.card(body)
  card:SetSize(width, PITCH - 3)
  local label = W.line(card, "GameFontNormal", 12, W.GOLD)
  ns.Widgets.role(label, "bold", 12)
  label:SetPoint("TOPLEFT", card, "TOPLEFT", x, -2)
  label.wbxCopy = "label"
  local line = W.line(card, "GameFontHighlightSmall", 10, W.MUTED)
  line:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", x, 2)
  line.wbxCopy = "data"
  return card, label, line
end
--- A row with a dropdown at the right (full width, or `width`): the name and one line saying what the value does.
local function dropRow(body, name, dd, ddW, width)
  width = width or FULL
  local c = { dd = dd }
  c.card, c.label, c.line = rowCard(body, width, 10)
  c.label:SetText(name)
  c.label:SetWidth(width - ddW - 26); c.line:SetWidth(width - ddW - 26)
  dd:SetPoint("RIGHT", c.card, "RIGHT", -8, 0)
  return c
end
local function modeRow(body, o)
  local mode = AU().MODES[o.modes]
  local dd = W.dropdown(body, { width = 240, values = function() return modeValues(mode) end,
    get = function() return mode.get() end,
    set = function(v) if mode.set(v) then ns.Core.log("info", "automation " .. o[1] .. " " .. v) end UI.Refresh() end })
  W.ddTip(dd, o[2], function() return modesTip(o) end)
  local c = dropRow(body, o[2], dd, 240)
  c.key, c.opt, c.mode = o[1], o, mode
  return c
end
--- A half-width row with a switch, and its extras (a small button or dropdown) when it has any.
local function tickRow(p, body, o, sub)
  local card, _, line = rowCard(body, HALF, TEXT_X)
  local c = W.toggle(body, o[2], function(_, v)
    AU().set(o[1], v); ns.Core.log("info", "automation " .. o[1] .. (v and " on" or " off")); UI.Refresh()
  end)
  c.key, c.opt, c.card, c.line = o[1], o, card, line
  c:SetPoint("LEFT", card, "LEFT", 10, 0)
  c.label:ClearAllPoints()
  c.label:SetPoint("TOPLEFT", card, "TOPLEFT", TEXT_X, -2)
  W.role(c.label, "bold", 12)
  c.label:SetWordWrap(false); if c.label.SetMaxLines then c.label:SetMaxLines(1) end
  c.label.wbxTrunc = true
  if c.word then
    -- ON / OFF at the right of the row; the row lifts while ON (docs/ui-redesign.md §2)
    c.word:ClearAllPoints()
    c.word:SetPoint("RIGHT", card, "RIGHT", -10, 0)
    c.wbxRow = card
    c.wbxPaint(c)
  end
  if sub and sub.modes then
    -- a small dropdown for an extra with choices (Loot method inside Invite the squad, owner 14 Dec 2026)
    local mode = AU().MODES[sub.modes]
    c.sub = W.dropdown(body, { width = 104, values = function() return modeValues(mode) end,
      get = function() return mode.get() end,
      set = function(v) ns.Draft.wrap(function() if mode.set(v) then ns.Core.log("info", "automation " .. sub[1] .. " " .. v) end end); UI.Refresh() end })
    W.ddTip(c.sub, sub[2], function() return modesTip(sub) end)
    c.sub.key, c.sub.isMode = sub[1], true
  elseif sub then
    -- a small on/off button for the extra (Warning sound inside Follow warning)
    local names = sub[7] or { "Sound on", "Sound off" }
    c.sub = W.button(body, names[1], 72, 18, function()
      -- a setting like the switches: waits for Save (Draft.lua)
      ns.Draft.wrap(function()
        local v = not AU().on(sub[1]); AU().set(sub[1], v)
        ns.Core.log("info", "automation " .. sub[1] .. (v and " on" or " off"))
      end)
      UI.Refresh()
    end, { sub[2], sub[3] })
    c.sub.key, c.sub.names = sub[1], names
  end
  if c.sub then c.sub:SetPoint("RIGHT", card, "RIGHT", -44, 0) end
  if o[1] == "autoEquip" then
    -- the gear judge and Spec for gear (docs/auto-equip-flb.md) on a page of their own
    c.gear = W.button(body, "Gear…", 50, 18, function() UI.Select("gear") end,
      { "Gear", "The gear judge (Forever Leveling BiS or WoWBoxer's own rules) and this character's Spec for gear." })
    c.gear:SetPoint("RIGHT", c.sub or card, c.sub and "LEFT" or "RIGHT", c.sub and -4 or -44, 0)
    p.gearBtn = c.gear
  end
  W.tip(c, o[2], o[3])
  if AU().ACCEPTS[o[1]] then
    -- Advanced: this row's own "Accept from"
    c.own = W.dropdown(body, { width = 84,
      values = function() local v = { { "default", "Like the others" } }; for _, f in ipairs(AU().FROM) do if f[1] ~= "everyone" then v[#v + 1] = { f[1], f[2] } end end return v end,
      get = function() local t = settings().acceptOverride; return (type(t) == "table" and t[o[1]]) or "default" end,
      set = function(v) settings().acceptOverride = type(settings().acceptOverride) == "table" and settings().acceptOverride or {}
        settings().acceptOverride[o[1]] = v ~= "default" and v or nil; UI.Refresh() end })
    c.own:SetPoint("RIGHT", card, "RIGHT", -38, 0)
    W.ddTip(c.own, "Accept from (this one)", "Advanced: this automation uses its own choice instead of the card's Accept from.")
  end
  return c
end

--- Quest reward: a setting of Turn in quests, half a row.
local function rewardRow(p, body, place)
  p.reward = W.dropdown(body, { width = 170,
    values = function() return { { "leader", "The leader's pick", "Followers take the reward the leader took." },
      { "value", "Best vendor value", "Takes the reward that sells for most." }, { "ask", "Ask me", "You pick the reward yourself." } } end,
    get = function() return AU().rewardRule() end, set = function(v) settings().autoReward = v; UI.Refresh() end })
  W.ddTip(p.reward, "Quest reward", "When a quest offers a choice: the leader's pick, the best vendor value, or ask.")
  local r = dropRow(body, "Quest reward", p.reward, 170, HALF)
  r.line:SetText("If you can choose.")
  place(r.card)
end

-- ------------------------------------------------------------------ a group's card
local function buildGroup(p, g, subs)
  local c = { key = g[1], group = g }
  c.card = W.card(p)
  c.toggle = W.toggle(c.card, g[2], function(_, v)
    AU().setGroup(g[1], v); ns.Core.log("info", "automation group " .. g[1] .. (v and " on" or " off")); UI.Refresh()
  end)
  c.toggle:SetPoint("LEFT", c.card, "LEFT", 12, 0)
  c.label, c.word = c.toggle.label, c.toggle.word
  W.role(c.label, "bold", 14)
  c.label:ClearAllPoints()
  c.label:SetPoint("BOTTOMLEFT", c.card, "LEFT", 72, 0)
  c.label.wbxCopy = "label"
  c.line = W.line(c.card, "GameFontHighlightSmall", 11, W.MUTED)
  c.line:SetPoint("TOPLEFT", c.card, "LEFT", 72, -3)
  c.line:SetWidth(390)
  c.line.wbxCopy = "data"
  c.more = W.button(c.card, "Customize", 92, 22, function() AP.openGroup(AP.open ~= g[1] and g[1] or nil) end,
    { "Customize", "Shows or hides this card's single switches." })
  c.more:SetPoint("RIGHT", c.card, "RIGHT", -10, 0)
  if c.word then
    c.word:ClearAllPoints()
    c.word:SetPoint("RIGHT", c.more, "LEFT", -12, 0)
    c.toggle.wbxRow = c.card
  end
  c.count = W.text(c.card, "GameFontHighlightSmall", 11, W.MUTED, "RIGHT")
  c.count:SetPoint("RIGHT", c.more, "LEFT", -42, 0)
  c.count.wbxCopy = "status"
  W.tip(c.toggle, g[2], "Off: everything in this card stops, and WoWBoxer remembers your choices. On: they come back.")

  -- the rows: switches two in a row, dropdowns over the full width
  c.body = CreateFrame("Frame", nil, p)
  local row, col = 0, 0
  local function place(card, full)
    if full and col == 1 then row, col = row + 1, 0 end
    card:SetPoint("TOPLEFT", c.body, "TOPLEFT", col * STEP, -row * PITCH)
    if full or col == 1 then row, col = row + 1, 0 else col = 1 end
  end
  for _, k in ipairs(g[4]) do
    if k == "abandon" then rewardRow(p, c.body, place) end -- beside Follow dialogs
    local o = AU().BY_KEY[k]
    if o.modes then
      local m = modeRow(c.body, o)
      p.modes[#p.modes + 1] = m; p[o.modes] = m
      place(m.card, true)
    else
      local t = tickRow(p, c.body, o, subs[k])
      p.ticks[#p.ticks + 1] = t
      place(t.card)
    end
  end
  if g[1] == "group" then
    p.from = W.dropdown(c.body, { width = 240,
      values = function() local v = {}; for _, f in ipairs(AU().FROM) do v[#v + 1] = { f[1], f[2] } end return v end,
      get = function() return AU().acceptFrom() end, set = function(v) AP.setFrom(v) end })
    W.ddTip(p.from, "Accept from", "Whose invites, resurrections, summons and role checks are accepted: your WoWBoxer squad in your party (safest), also your friends and guild, or everyone.")
    local r = dropRow(c.body, "Accept from", p.from, 240)
    r.line:SetText("Whose invites, resurrections, summons and role checks.")
    place(r.card, true)
  end
  c.bodyH = (row + (col == 1 and 1 or 0)) * PITCH + PAD
  c.body:SetSize(FULL, c.bodyH)
  c.body:Hide()
  return c
end

function tab.build(p)
  p.title = W.text(p, "GameFontNormalLarge", 15, W.GOLD)
  p.title:SetPoint("TOPLEFT", 2, -2)
  p.title:SetText("Automation")
  p.title.wbxCopy = "label"
  p.summary = W.text(p, "GameFontHighlight", 13, W.TEXT)
  p.summary:SetPoint("LEFT", p.title, "RIGHT", 14, 0)
  p.summary.wbxCopy = "status"
  p.sub = W.text(p, "GameFontHighlightSmall", nil, W.MUTED, "RIGHT")
  p.sub:SetPoint("TOPRIGHT", p, "TOPRIGHT", -6, -5)
  p.sub:SetText("Hold Shift to skip once")
  p.sub.wbxCopy = "hint"
  p.presets = W.segmented(p, AP.PRESETS, function() return AU().presetNow() end, AP.pick, 13)
  p.presets:SetPoint("TOPLEFT", 0, -30)
  p.preset = {}
  for _, b in ipairs(p.presets.buttons) do p.preset[b.value] = b end
  p.presetLine = W.text(p, "GameFontHighlightSmall", 11, W.MUTED)
  p.presetLine:SetPoint("LEFT", p.presets, "RIGHT", 12, 0)
  p.presetLine.wbxCopy = "sentence"
  p.ticks, p.modes, p.groups = {}, {}, {}
  local subs = {}
  for _, o in ipairs(AU().OPTIONS) do if o[6] then subs[o[6]] = o end end
  for i, g in ipairs(AU().GROUPS) do p.groups[i] = buildGroup(p, g, subs); p.groups[g[1]] = p.groups[i] end
  AP.panel = p
  AP.frame = p
end

-- ------------------------------------------------------------------ refresh
local function lineColor(fs, warn)
  if warn then fs:SetTextColor(1, 0.45, 0.2) else fs:SetTextColor(W.MUTED[1], W.MUTED[2], W.MUTED[3]) end
end
--- Auto-equip's warning (the gear judge and the squad role disagree) while it is on.
local function gearWarning() return ns.GearJudge and AU().on("autoEquip") and ns.GearJudge.cardLine() or nil end

local function refreshGroups(p)
  local y = TOP
  local head = AP.open and HEAD_OPEN or HEAD
  for _, c in ipairs(p.groups) do
    local open = AP.open == c.key
    local n, all = AU().count(c.key)
    c.card:ClearAllPoints()
    c.card:SetPoint("TOPLEFT", 0, -y)
    c.card:SetSize(672, head)
    c.toggle:SetChecked(n > 0)
    c.count:SetText(n .. " of " .. all)
    W.setLabel(c.more, open and "Close" or "Customize")
    -- a closed card still says what needs attention inside it
    local text, warn = c.group[3], nil
    if c.key == "loot" then warn = gearWarning(); text = warn or text
    elseif c.key == "group" and AU().acceptFrom() ~= "squad" then
      warn = AU().acceptFrom() == "everyone"
      text = "Accepts from: " .. AU().FROM_SHORT[AU().acceptFrom()]
    end
    c.line:SetText(text); lineColor(c.line, warn)
    c.body:ClearAllPoints()
    c.body:SetPoint("TOPLEFT", 20, -(y + head + 3))
    c.body:SetShown(open)
    y = y + head + GAP + (open and c.bodyH or 0)
  end
end

local function refreshTick(c, adv)
  local o = c.opt
  c:SetChecked(AU().on(c.key))
  local text = LINE[c.key] or o[3]
  if AU().ACCEPTS[c.key] and AU().acceptFrom(c.key) ~= "squad" then text = "Accepts from: " .. AU().FROM_SHORT[AU().acceptFrom(c.key)] end
  local warn = c.key == "autoEquip" and gearWarning()
  c.line:SetText(warn or text); lineColor(c.line, warn)
  if c.own then c.own:SetShown(adv and true or false); c.own.Refresh() end
  if c.sub and c.sub.isMode then c.sub.Refresh()
  elseif c.sub then W.setLabel(c.sub, AU().on(c.sub.key) and c.sub.names[1] or c.sub.names[2]) end
  -- Advanced: the row's own Accept from sits at the right, the small button left of it; the text ends before them
  local both = c.sub and c.own and adv
  if c.sub then
    c.sub:ClearAllPoints()
    if both then c.sub:SetPoint("RIGHT", c.own, "LEFT", -4, 0) else c.sub:SetPoint("RIGHT", c.card, "RIGHT", -44, 0) end
  end
  local right = 44
  if c.own and adv then right = 38 + (c.own:GetWidth() or 84) end
  if c.sub then right = right + (c.sub:GetWidth() or 72) + (both and 4 or 0) end
  if c.gear then right = right + (c.gear:GetWidth() or 50) + 4 end
  local width = HALF - right - TEXT_X - 4
  c.line:SetWidth(width); c.label:SetWidth(width)
end

function tab.refresh(p)
  local adv = ns.Advanced and ns.Advanced.on()
  local n, all = AU().count()
  p.summary:SetText(n .. " of " .. all .. " on")
  p.presets.Refresh()
  p.presetLine:SetText(PRESET_LINE[AU().presetNow()])
  p.from.Refresh(); p.reward.Refresh()
  refreshGroups(p)
  for _, c in ipairs(p.modes) do
    c.dd.Refresh()
    local v = c.mode.get()
    for _, m in ipairs(c.mode.list) do if m[1] == v then c.line:SetText(m[3]) end end
  end
  for _, c in ipairs(p.ticks) do refreshTick(c, adv) end
end

--- Open the Automation bookmark.
function AP.Open() UI.Open("automation") end
function AP.Refresh() if AP.panel and AP.panel:IsShown() then tab.refresh(AP.panel) end end

UI.RegisterTab(tab)
return AP
