--[[ WoWBoxer – the Automation page's new layout, beta (owner, 23 Dec 2026; docs/automation-ui.md): big preset buttons,
  four groups and one large tile per automation with an icon, a name, one line and a switch. A second view of the same
  saved settings as the classic page (UI/Automation.lua, the default): switching never changes what is on. Everything
  here waits for Save. The groups and presets are in Auto.lua. ]]
local _, ns = ...
local UI, W = ns.UI, ns.Widgets
local AT = {}
ns.AutomationTiles = AT

local function AU() return ns.Auto end
local function AP() return ns.AutomationPage end
local function T() return ns.Theme end
local function settings() return ns.Core.db.settings end
local function log(text) ns.Core.log("info", "automation " .. text) end

local TILE_W, TILE_H, GAP = 328, 66, 8
local TOP = 140                    -- the first row of tiles
local TEXT_X, TEXT_W = 64, 196     -- a tile's text: right of the icon, left of the switch
-- icon and the one line under the name (the tooltip has the full text); every icon exists on all three clients
local TILE = {
  questGivers = { "INV_Misc_Note_01" },
  turnin = { "INV_Misc_Coin_02", "Hands in finished quests." },
  questShared = { "INV_Misc_Note_02", "Takes quests the squad shares." },
  share = { "INV_Letter_15", "Leader: shares every new quest." },
  questAny = { "INV_Misc_Map_01", "Also what the leader skipped." },
  dialog = { "Ability_Spy", "Picks what the leader picks." },
  abandon = { "Ability_Vanish" },
  invite = { "INV_Misc_GroupNeedMore", "From your squad." },
  autoInvite = { "INV_Misc_GroupLooking", "Leader: adds who is missing." },
  res = { "Spell_Holy_Resurrection", "From your squad." },
  summon = { "Spell_Shadow_Twilight", "From your squad." },
  rolecheck = { "INV_Shield_06", "When your squad leads." },
  flyLeader = { "Ability_Mount_Wyvern_01", "Talk to a flight master to go." },
  sell = { "INV_Misc_Bag_10", "Grey items and your sell list." },
  repair = { "Trade_BlackSmithing", "Keeps at least 1 gold." },
  restock = { "INV_Misc_Candle_01", "Buys your class reagents." },
  autoEquip = { "INV_Chest_Plate06", "Puts on better gear." },
  greed = { "INV_Misc_Gem_01" },
  followWarn = { "Ability_Rogue_Sprint", "When a follower stops." },
  questCheck = { "Ability_Tracking", "When a follower misses a quest." },
  whispers = { "INV_Scroll_03", "Followers' whispers to the leader." },
  chat = { "INV_Misc_Horn_01", "One chat line per action." },
}
-- what a dropdown's choice does, short enough to show whole (else the choice's own line from Auto.lua)
local MODE_LINE = {
  questGivers = { squad = "All hand in, the leader takes and shares.", all = "Followers accept the leader's quests.",
    followers = "You pick; followers accept the same." },
  greed = { smart = "Also better items you can't use.", ["2"] = "Greed on green and below.", ["3"] = "Greed on blue and below.", ["4"] = "Greed on epic and below." },
}
AT.PRESETS = {
  { "off", "Off", "Nothing by itself", "Turns every automation off. Your own mix is remembered under Custom." },
  { "recommended", "Recommended", "Good for any squad", "Invites, quests, dialogs, resurrections, summons, role checks, selling junk, repairing and all alerts. " ..
    "Not: Accept any quest, Restock reagents, Auto-equip, Auto greed, Fly where leader flew, Revive together, Loot method." },
  { "everything", "Everything", "Every automation on", "Turns every automation on, also the ones that equip gear, roll Greed, spend gold on reagents and " ..
    "abandon quests without asking." },
  { "custom", "Custom", "Your own mix", "Lights up by itself when you change a tile. After another preset, a click brings your own mix back." },
}

--- A big flat button: paints its box and title for normal, hover and selected.
local function bigButton(p, w, h, onClick)
  local b = CreateFrame("Button", nil, p)
  b:SetSize(w, h)
  function b.paint()
    local pair = T().state("secondary", T().stateOf(b.dim, false, b.wbxSelected, b.wbxHovering))
    local border = b.dim and "disEdge" or (b.wbxSelected and "goldHi" or (b.flat and "none" or "ctrlEdge"))
    T().box(b, (b.flat and not b.wbxSelected and not b.wbxHovering) and "none" or pair[1], b.flat and "none" or border, 6)
    b.title:SetTextColor(T().rgb(pair[2]))
  end
  W.onHover(b, b.paint, b.paint)
  b:SetScript("OnClick", onClick)
  return b
end

--- A click on a preset.
function AT.pick(name)
  local done = false
  ns.Draft.wrap(function() done = AU().pickPreset(name) end)
  if done then log("preset: " .. name) end
  UI.Refresh()
end
--- Show one group's tiles.
function AT.openGroup(key)
  AT.group = key
  W.closeMenus()
  UI.Refresh()
end

-- ------------------------------------------------------------------ a tile
--- The tile itself: icon, name, one line, the word ON / OFF.
local function newTile(body, icon, name)
  local c = { card = W.card(body) }
  c.card:SetSize(TILE_W, TILE_H)
  c.icon = W.icon(c.card, 40, true)
  c.icon:SetPoint("LEFT", 12, 0)
  W.setIcon(c.icon, icon)
  c.label = W.line(c.card, "GameFontNormal", 14, W.PARCHMENT)
  W.role(c.label, "bold", 14)
  c.label:SetWidth(TEXT_W)
  c.label:SetText(name)
  c.line = W.line(c.card, "GameFontHighlightSmall", 11, W.MUTED)
  c.line:SetWidth(TEXT_W)
  c.line.wbxCopy = "data"
  return c
end
--- Two lines of text in the middle, or at the top with controls under them.
local function layText(c, controls)
  if controls then
    c.label:SetPoint("TOPLEFT", TEXT_X, -6)
    c.line:SetPoint("TOPLEFT", TEXT_X, -23)
  else
    c.label:SetPoint("BOTTOMLEFT", c.card, "LEFT", TEXT_X, 1)
    c.line:SetPoint("TOPLEFT", c.card, "LEFT", TEXT_X, -4)
  end
end
--- On: lifted, green edge, icon in colour. Off: flat, icon grey.
local function paintTile(c, on)
  local edge = c.toggle and c.toggle.wbxHovering and "goldHi" or (on and "onLine" or "lineSoft")
  T().paint(c.card, on and "panel3" or "panel", edge)
  c.label:SetTextColor(T().rgb(on and "parchment" or "muted"))
  if c.icon.SetDesaturated then c.icon:SetDesaturated(not on) end
  c.icon:SetAlpha(on and 1 or 0.55)
end
local function modeValues(mode) local v = {}; for _, m in ipairs(mode.list) do v[#v + 1] = { m[1], m[2], m[3] } end return v end
local function modeDropdown(parent, o, width)
  local mode = AU().MODES[o.modes]
  local dd = W.dropdown(parent, { width = width, values = function() return modeValues(mode) end, get = function() return mode.get() end,
    set = function(v) ns.Draft.wrap(function() if mode.set(v) then log(o[1] .. " " .. v) end end); UI.Refresh() end })
  W.ddTip(dd, o[2], function() return AP().modesTip(o) end)
  dd.key, dd.isMode = o[1], true
  return dd
end

--- An automation with choices: a dropdown under its line, no switch.
local function modeTile(p, body, o)
  local c = newTile(body, TILE[o[1]] and TILE[o[1]][1], o[2])
  c.key, c.opt, c.mode = o[1], o, AU().MODES[o.modes]
  layText(c, true)
  c.line:SetWidth(TILE_W - TEXT_X - 12)
  c.dd = modeDropdown(c.card, o, TILE_W - TEXT_X - 12)
  c.dd:SetPoint("BOTTOMLEFT", TEXT_X, 4)
  p.modes[#p.modes + 1] = c
  p[o.modes] = c
  return c
end
--- An automation with a switch. The whole tile is the click area; its extras lie on top of it.
local function switchTile(p, body, o, sub)
  local info = TILE[o[1]] or {}
  local c = newTile(body, info[1], o[2])
  c.key, c.opt, c.text = o[1], o, info[2] or o[3]
  local t = W.toggle(c.card, "", function(_, v) AU().set(o[1], v); log(o[1] .. (v and " on" or " off")); UI.Refresh() end)
  c.toggle = t
  t:SetPoint("TOPRIGHT", -12, -12)
  t.word:ClearAllPoints()
  t.word:SetPoint("TOP", t, "BOTTOM", 0, -3)
  t:SetHitRectInsets(-(TILE_W - 12 - 46), -12, -12, -(TILE_H - 12 - 24))
  W.onHover(t, function() paintTile(c, AU().on(c.key)) end, function() paintTile(c, AU().on(c.key)) end)
  W.tip(t, o[2], o[3])
  c.extras = {}
  local function extra(f) f:SetFrameLevel(t:GetFrameLevel() + 5); c.extras[#c.extras + 1] = f; return f end
  if sub and sub.modes then c.sub = extra(modeDropdown(c.card, sub, 130))
  elseif sub then
    local names = sub[7] or { "Sound on", "Sound off" }
    c.sub = extra(W.button(c.card, names[1], 72, 20, function()
      ns.Draft.wrap(function() local v = not AU().on(sub[1]); AU().set(sub[1], v); log(sub[1] .. (v and " on" or " off")) end)
      UI.Refresh()
    end, { sub[2], sub[3] }))
    c.sub.key, c.sub.names = sub[1], names
  end
  if o[1] == "autoEquip" then
    p.gearBtn = extra(W.button(c.card, "Gear…", 60, 20, function() UI.Select("gear") end,
      { "Gear", "The gear judge (Forever Leveling BiS or WoWBoxer's own rules) and this character's Spec for gear." }))
  elseif o[1] == "turnin" then
    p.reward = extra(W.dropdown(c.card, { width = 190,
      values = function() return { { "leader", "Reward: the leader's pick", "Followers take the reward the leader took." },
        { "value", "Reward: best vendor value", "Takes the reward that sells for most." }, { "ask", "Reward: ask me", "You pick the reward yourself." } } end,
      get = function() return AU().rewardRule() end, set = function(v) settings().autoReward = v; UI.Refresh() end }))
    W.ddTip(p.reward, "Quest rewards", "When a quest offers a choice: the leader's pick, the best vendor value, or ask.")
  end
  if AU().ACCEPTS[o[1]] then
    -- Advanced: this automation's own "Accept from"
    c.own = extra(W.dropdown(c.card, { width = 98,
      values = function() local v = { { "default", "Like the others" } }; for _, f in ipairs(AU().FROM) do if f[1] ~= "everyone" then v[#v + 1] = { f[1], f[2] } end end return v end,
      get = function() local x = settings().acceptOverride; return (type(x) == "table" and x[o[1]]) or "default" end,
      set = function(v) settings().acceptOverride = type(settings().acceptOverride) == "table" and settings().acceptOverride or {}
        settings().acceptOverride[o[1]] = v ~= "default" and v or nil; UI.Refresh() end }))
    W.ddTip(c.own, "Accept from (this one)", "Advanced: this automation uses its own choice instead of the Accept from tile.")
  end
  p.ticks[#p.ticks + 1] = c
  return c
end
--- Whom the accepting automations react to: a setting, so no ON / OFF.
local function fromTile(p, body)
  local c = newTile(body, "INV_Misc_Eye_01", "Accept from")
  layText(c, true)
  c.line:SetText("Whose invites, summons and so on.")
  p.from = W.dropdown(c.card, { width = TILE_W - TEXT_X - 12,
    values = function() local v = {}; for _, f in ipairs(AU().FROM) do v[#v + 1] = { f[1], f[2] } end return v end,
    get = function() return AU().acceptFrom() end, set = function(v) AP().setFrom(v) end })
  p.from:SetPoint("BOTTOMLEFT", TEXT_X, 4)
  W.ddTip(p.from, "Accept from", "Whose invites, resurrections, summons and role checks are accepted: your WoWBoxer squad in your party (safest), also your friends and guild, or everyone.")
  return c
end

-- ------------------------------------------------------------------ the page
function AT.build(panel)
  local p = CreateFrame("Frame", nil, panel)
  p:SetAllPoints(panel)
  p:Hide()
  p.title = W.text(p, "GameFontNormalLarge", 15, W.GOLD)
  p.title:SetPoint("TOPLEFT", 2, -2)
  p.title:SetText("Automation")
  p.title.wbxCopy = "label"
  p.summary = W.text(p, "GameFontHighlight", 13, W.PARCHMENT)
  p.summary:SetPoint("LEFT", p.title, "RIGHT", 12, 0)
  p.summary.wbxCopy = "status"
  p.sub = W.text(p, "GameFontHighlightSmall", nil, W.MUTED)
  p.sub:SetPoint("LEFT", p.summary, "RIGHT", 12, 0)
  p.sub:SetText("Hold Shift to skip once")
  p.sub.wbxCopy = "hint"
  p.back = W.button(p, "Classic layout", 100, 20, function() AP().setTiles(false) end,
    { "Classic layout", "Back to the page as it was. Your choices stay as they are." })
  p.back:SetPoint("TOPRIGHT", panel, "TOPLEFT", 664, 0)

  p.preset = {}
  for i, x in ipairs(AT.PRESETS) do
    local b = bigButton(p, 160, 48, function() AT.pick(x[1]) end)
    b:SetPoint("TOPLEFT", (i - 1) * 168, -30)
    b.title = W.text(b, "GameFontNormal", 15, W.PARCHMENT, "CENTER")
    W.role(b.title, "bold", 15)
    b.title:SetPoint("TOP", 0, -8)
    b.title:SetText(x[2])
    b.title.wbxCopy = "label"
    b.line = W.text(b, "GameFontHighlightSmall", 11, W.MUTED, "CENTER")
    b.line:SetPoint("BOTTOM", 0, 7)
    b.line:SetText(x[3])
    b.line.wbxCopy = "hint"
    W.tip(b, x[2], x[4])
    p.preset[x[1]] = b
  end

  p.ticks, p.modes, p.tabs, p.bodies = {}, {}, {}, {}
  local subs = {}
  for _, o in ipairs(AU().OPTIONS) do if o[6] then subs[o[6]] = o end end
  for i, g in ipairs(AU().GROUPS) do
    local b = bigButton(p, 160, 40, function() AT.openGroup(g[1]) end)
    b.flat, b.key = true, g[1]
    b:SetPoint("TOPLEFT", (i - 1) * 168, -90)
    b.icon = W.icon(b, 26, true)
    b.icon:SetPoint("LEFT", 6, 0)
    W.setIcon(b.icon, g[3])
    b.title = W.line(b, "GameFontNormal", 12, W.PARCHMENT)
    W.role(b.title, "bold", 12)
    b.title:SetPoint("TOPLEFT", 40, -6)
    b.title:SetWidth(118)
    b.title:SetText(g[2])
    b.title.wbxCopy = "label"
    b.count = W.text(b, "GameFontHighlightSmall", 11, W.MUTED)
    b.count:SetPoint("BOTTOMLEFT", 40, 6)
    b.count.wbxCopy = "status"
    b.mark = T().fill(b, "goldHi", "ARTWORK")
    b.mark:SetPoint("BOTTOMLEFT", 0, -2)
    b.mark:SetPoint("BOTTOMRIGHT", 0, -2)
    b.mark:SetHeight(2)
    W.tip(b, g[2], "Shows this group's automations.")
    p.tabs[i] = b

    local body = CreateFrame("Frame", nil, p)
    body:SetPoint("TOPLEFT", 0, -TOP)
    body:SetSize(2 * TILE_W + GAP, 4 * TILE_H + 3 * GAP)
    body:Hide()
    p.bodies[g[1]] = body
    local n = 0
    local function place(c)
      c.group = g[1]
      c.card:SetPoint("TOPLEFT", (n % 2) * (TILE_W + GAP), -math.floor(n / 2) * (TILE_H + GAP))
      n = n + 1
    end
    for _, k in ipairs(g[4]) do
      local o = AU().BY_KEY[k]
      place(o.modes and modeTile(p, body, o) or switchTile(p, body, o, subs[k]))
    end
    if g[1] == "group" then place(fromTile(p, body)) end
  end
  AT.group = AU().GROUPS[1][1]
  --- A switch in the group shown now (the help points at it).
  function p.shownTile() for _, c in ipairs(p.ticks) do if c.group == AT.group then return c.toggle end end end
  return p
end

--- The extras of a tile, left to right under its line; hidden ones take no room.
local function layExtras(c, adv)
  if c.own then c.own:SetShown(adv and true or false) end
  local x, any = TEXT_X, false
  for _, f in ipairs(c.extras) do
    if f:IsShown() then
      f:ClearAllPoints()
      f:SetPoint("LEFT", c.card, "BOTTOMLEFT", x, 16)
      x, any = x + (f:GetWidth() or 0) + 6, true
    end
  end
  c.label:ClearAllPoints(); c.line:ClearAllPoints()
  layText(c, any)
end

function AT.refresh(p)
  local A = AU()
  local adv = ns.Advanced and ns.Advanced.on()
  local now = A.presetNow()
  local n, all = A.count()
  p.summary:SetText(n .. " of " .. all .. " on")
  p.sub:SetText(now == "start" and "Only the basics – try Recommended" or "Hold Shift to skip once")
  for name, b in pairs(p.preset) do
    b.wbxSelected = name == now or nil
    -- Custom has nothing to bring back until you have made a mix of your own
    b.dim = name == "custom" and now ~= "custom" and type(settings().autoCustom) ~= "table" or nil
    b.paint()
  end
  for _, b in ipairs(p.tabs) do
    local open = b.key == AT.group
    local on, of = A.count(b.key)
    b.count:SetText(on .. " of " .. of .. " on")
    b.wbxSelected = open or nil
    b.mark:SetShown(open)
    b.paint()
    p.bodies[b.key]:SetShown(open)
  end
  p.from.Refresh(); p.reward.Refresh()
  for _, c in ipairs(p.modes) do
    c.dd.Refresh()
    local v = c.mode.get()
    for _, m in ipairs(c.mode.list) do if m[1] == v then c.line:SetText((MODE_LINE[c.key] or {})[v] or m[3]) end end
    paintTile(c, A.active(c.key))
  end
  for _, c in ipairs(p.ticks) do
    local on = A.on(c.key)
    c.toggle:SetChecked(on)
    local text, warn = c.text, nil
    if A.ACCEPTS[c.key] and A.acceptFrom(c.key) ~= "squad" then
      text = "From: " .. A.FROM_SHORT[A.acceptFrom(c.key)]
      warn = A.acceptFrom(c.key) == "everyone"
    end
    local gear = c.key == "autoEquip" and on and ns.GearJudge and ns.GearJudge.cardLine()
    if gear then text, warn = gear, true end
    c.line:SetText(text)
    c.line:SetTextColor(T().rgb(warn and "warn" or "muted"))
    if c.own then c.own.Refresh() end
    if c.sub and c.sub.isMode then c.sub.Refresh()
    elseif c.sub then W.setLabel(c.sub, A.on(c.sub.key) and c.sub.names[1] or c.sub.names[2]) end
    layExtras(c, adv)
    paintTile(c, on)
  end
end
return AT
