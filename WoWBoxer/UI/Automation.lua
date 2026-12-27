--[[ WoWBoxer – the Automation bookmark (docs/automation-policy.md §2, docs/feedback-2026-10-30-night.md §5–§6): "Accept
  from" at the top (used by every accept), one tick per automation with one line about what it does, All on / All off,
  the "Default squad values" preset and the reward rule. Options live in WoWBoxerDB.settings.auto (account-wide). ]]
local _, ns = ...
local UI, W = ns.UI, ns.Widgets
local AP = {}
ns.AutomationPage = AP
local tab = { key = "automation", label = "Automation", icon = "Trade_Engineering",
  tip = "Squad automation: invites, quests, dialogs, resurrections, summons, the vendor – one tick each." }
--- Rail state word: OFF while no automation beyond resurrections and summons is on.
function tab.badge() if ns.Auto and not ns.Auto.anyOn() then return "OFF", "warn" end end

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

--- The full help of a dropdown option (Abandon together, Quest givers): what each choice does, for the tooltip.
local function modesTip(o)
  local t = { o[3] }
  for _, m in ipairs(AU().MODES[o.modes].list) do t[#t + 1] = m[2] .. ": " .. m[3] end
  return table.concat(t, "\n")
end
AP.modesTip = modesTip
--- A card with a dropdown instead of a switch (Abandon together, owner 10 Nov 2026; Quest givers, 25 Nov 2026): the
--- option's name, the dropdown at the right and one muted line saying what the chosen value does.
local function modeCard(p, o, col, row, pitch, cardH, themed)
  local c = { key = o[1], opt = o, mode = AU().MODES[o.modes] }
  c.dd = W.dropdown(p, { width = 140,
    values = function() local v = {}; for _, m in ipairs(c.mode.list) do v[#v + 1] = { m[1], m[2], m[3] } end return v end,
    get = function() return c.mode.get() end,
    set = function(v) if c.mode.set(v) then ns.Core.log("info", "automation " .. o[1] .. " " .. v) end UI.Refresh() end })
  W.ddTip(c.dd, o[2], function() return modesTip(o) end)
  if themed then
    c.card = W.card(p)
    c.card:SetPoint("TOPLEFT", col * 336, -32 - row * pitch)
    c.card:SetSize(328, cardH)
    c.label = W.line(c.card, "GameFontNormal", 12, W.GOLD) -- on the card, so the card never covers it
    ns.Theme.font(c.label, "bold", 12)
    c.label:SetPoint("TOPLEFT", c.card, "TOPLEFT", 10, cardH < 33 and -2 or (cardH < 35 and -3 or -4))
    c.line = W.line(c.card, "GameFontHighlightSmall", 10, W.MUTED)
    c.line:SetPoint("BOTTOMLEFT", c.card, "BOTTOMLEFT", 10, cardH < 33 and 2 or (cardH < 35 and 3 or 5))
    c.dd:SetPoint("RIGHT", c.card, "RIGHT", -8, 0)
  else
    c.label = W.line(p, "GameFontNormal", nil, W.GOLD)
    c.label:SetPoint("TOPLEFT", 2 + col * 336, -36 - row * pitch)
    c.line = W.line(p, "GameFontHighlightSmall", 10, W.MUTED)
    c.line:SetPoint("TOPLEFT", 2 + col * 336, -34 - row * pitch - 19)
    c.dd:SetPoint("TOPLEFT", 186 + col * 336, -32 - row * pitch)
  end
  c.label:SetWidth(170); c.line:SetWidth(170)
  c.label:SetText(o[2])
  c.label.wbxCopy = "label"
  c.line.wbxCopy = "data"
  return c
end

--- The page as it always was: every control on its own layer (p.classic), so the tile view can take its place.
local function buildClassic(p)
  local layer = CreateFrame("Frame", nil, p)
  layer:SetAllPoints(p)
  p.classic = layer
  p.title = W.text(layer, "GameFontNormalLarge", 15, W.GOLD)
  p.title:SetPoint("TOPLEFT", 2, -2)
  p.title:SetText("Automation")
  p.title.wbxCopy = "label"
  p.sub = W.text(layer, "GameFontHighlightSmall", nil, W.MUTED)
  p.sub:SetPoint("LEFT", p.title, "RIGHT", 12, 0)
  p.sub:SetText("Hold Shift to skip once")
  p.sub.wbxCopy = "hint"
  p.from = W.dropdown(layer, { width = 190,
    values = function() local v = {}; for _, f in ipairs(AU().FROM) do v[#v + 1] = { f[1], f[2] } end return v end,
    get = function() return AU().acceptFrom() end, set = function(v) AP.setFrom(v) end })
  local fl = W.labelled(layer, "Accept from", p.from)
  p.fromLabel = fl
  fl:SetPoint("TOPRIGHT", p, "TOPRIGHT", -200, -6)
  W.ddTip(p.from, "Accept from", "Who the accepting automations react to: your WoWBoxer squad in your party (safest), also your friends and guild, or everyone.")
  p.ticks, p.modes = {}, {}
  local shown, subs = {}, {}
  for _, o in ipairs(AU().OPTIONS) do if o[6] then subs[o[6]] = o else shown[#shown + 1] = o end end
  local per = math.ceil(#shown / 2)
  local themed = W.themed()
  -- rows get a little tighter when a column holds more than 9 (the buttons at the bottom keep their room)
  local _, ph = UI.PanelSize()
  local pitch = math.max(33, math.min(38, math.floor(((ph or 420) - 32 - 36) / per)))
  local cardH = pitch - 3
  -- 11 cards per column (pitch 33, card 30): the name and its line sit at 2 px from the card's edges, else at 3-5
  local top, bottom = cardH < 33 and -2 or (cardH < 35 and -3 or -4), cardH < 33 and 2 or (cardH < 35 and 3 or 5)
  for i, o in ipairs(shown) do
    local col, row = math.floor((i - 1) / per), (i - 1) % per
    if o.modes then p.modes[#p.modes + 1] = modeCard(layer, o, col, row, pitch, cardH, themed); p[o.modes] = p.modes[#p.modes] else
    local function onClick(_, v) AU().set(o[1], v); ns.Core.log("info", "automation " .. o[1] .. (v and " on" or " off")); UI.Refresh() end
    local c
    if themed then
      -- a toggle card (docs/ui-redesign.md §3): switch, the option's name, one muted line about what it does
      local card = W.card(layer)
      card:SetPoint("TOPLEFT", col * 336, -32 - row * pitch)
      card:SetSize(328, cardH)
      c = W.toggle(layer, o[2], onClick)
      c:SetPoint("LEFT", card, "LEFT", 10, 0)
      c.card = card
      c.label:ClearAllPoints()
      c.label:SetPoint("TOPLEFT", card, "TOPLEFT", 66, top)
      ns.Theme.font(c.label, "bold", 12)
      c.label:SetWordWrap(false); if c.label.SetMaxLines then c.label:SetMaxLines(1) end
      c.label.wbxTrunc = true
      c.label:SetWidth(222)
      c.line = W.line(card, "GameFontHighlightSmall", 10, W.MUTED)
      c.line:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 66, bottom)
      c.line:SetWidth(222)
      -- ON / OFF at the right of the card; the card lifts while ON (§2 "On and off")
      c.word:ClearAllPoints()
      c.word:SetPoint("RIGHT", card, "RIGHT", -10, 0)
      c.wbxRow = card
      c.wbxPaint(c)
    else
      c = W.check(layer, o[2], onClick)
      c:SetPoint("TOPLEFT", -2 + col * 336, -34 - row * pitch)
      c.line = W.line(layer, "GameFontHighlightSmall", 10, W.MUTED)
      c.line:SetPoint("TOPLEFT", 24 + col * 336, -34 - row * pitch - 19)
      c.line:SetWidth(306)
    end
    c.key, c.opt = o[1], o
    c.line.wbxCopy = "data"
    local sub = subs[o[1]]
    if sub and sub.modes then
      -- a small dropdown for a sub-option with choices (Loot method inside Invite the squad, owner 14 Dec 2026)
      local mode = AU().MODES[sub.modes]
      c.sub = W.dropdown(layer, { width = 104,
        values = function() local v = {}; for _, m in ipairs(mode.list) do v[#v + 1] = { m[1], m[2], m[3] } end return v end,
        get = function() return mode.get() end,
        set = function(v) ns.Draft.wrap(function() if mode.set(v) then ns.Core.log("info", "automation " .. sub[1] .. " " .. v) end end); UI.Refresh() end })
      W.ddTip(c.sub, sub[2], function() return modesTip(sub) end)
      c.sub.key, c.sub.isMode = sub[1], true
      if themed then c.sub:SetPoint("RIGHT", c.card, "RIGHT", -44, 0)
      else c.sub:SetPoint("TOPLEFT", 200 + col * 336, -34 - row * pitch) end
    elseif sub then
      -- a small on/off button for the sub-option (Warning sound inside Follow warning)
      local names = sub[7] or { "Sound on", "Sound off" }
      c.sub = W.button(layer, names[1], 72, 18, function()
        -- a setting like the ticks: waits for Save (Draft.lua)
        ns.Draft.wrap(function()
          local v = not AU().on(sub[1]); AU().set(sub[1], v)
          ns.Core.log("info", "automation " .. sub[1] .. (v and " on" or " off"))
        end)
        UI.Refresh()
      end, { sub[2], sub[3] })
      c.sub.key, c.sub.names = sub[1], names
      if themed then c.sub:SetPoint("RIGHT", c.card, "RIGHT", -44, 0)
      else c.sub:SetPoint("TOPLEFT", 230 + col * 336, -34 - row * pitch) end
    end
    if o[1] == "autoEquip" then
      -- the gear judge and Spec for gear (docs/auto-equip-flb.md) on a page of their own
      c.gear = W.button(layer, "Gear…", 50, 18, function() UI.Select("gear") end,
        { "Gear", "The gear judge (Forever Leveling BiS or WoWBoxer's own rules) and this character's Spec for gear." })
      if c.sub then c.gear:SetPoint("RIGHT", c.sub, "LEFT", -4, 0)
      elseif themed then c.gear:SetPoint("RIGHT", c.card, "RIGHT", -44, 0)
      else c.gear:SetPoint("TOPLEFT", 176 + col * 336, -34 - row * pitch) end
      p.gearBtn = c.gear
    end
    W.tip(c, o[2], o[3])
    if AU().ACCEPTS[o[1]] then
      -- Advanced: this row's own "Accept from"
      c.own = W.dropdown(layer, { width = themed and 84 or 110,
        values = function() local v = { { "default", "Like the top" } }; for _, f in ipairs(AU().FROM) do if f[1] ~= "everyone" then v[#v + 1] = { f[1], f[2] } end end return v end,
        get = function() local t = settings().acceptOverride; return (type(t) == "table" and t[o[1]]) or "default" end,
        set = function(v) settings().acceptOverride = type(settings().acceptOverride) == "table" and settings().acceptOverride or {}
          settings().acceptOverride[o[1]] = v ~= "default" and v or nil; UI.Refresh() end })
      if themed then c.own:SetPoint("RIGHT", c.card, "RIGHT", -38, 0)
      else c.own:SetPoint("TOPLEFT", 200 + col * 336, -34 - row * pitch - 14) end
      W.ddTip(c.own, "Accept from (this one)", "Advanced: this automation uses its own choice instead of the one at the top.")
    end
    p.ticks[#p.ticks + 1] = c
    end
  end
  p.reward = W.dropdown(layer, { width = 170,
    values = function() return { { "leader", "Reward: the leader's pick", "Followers take the reward the leader took." },
      { "value", "Reward: best vendor value", "Takes the reward that sells for most." }, { "ask", "Reward: ask me", "You pick the reward yourself." } } end,
    get = function() return AU().rewardRule() end, set = function(v) settings().autoReward = v; UI.Refresh() end })
  p.reward:SetPoint("BOTTOMRIGHT", -2, 4)
  W.ddTip(p.reward, "Quest rewards", "When a quest offers a choice: the leader's pick, the best vendor value, or ask.")
  p.preset = W.button(layer, "Default squad values", 150, 24, function() AU().preset(); ns.Core.log("info", "automation preset: default squad values"); UI.Refresh() end,
    "Turns on invites, quests from quest givers (leader and followers), shared quests, quest sharing and turn-in, dialogs, resurrections, summons, role checks, selling junk and repairing.")
  p.preset.wbxBig = true
  W.primary(p.preset)
  p.preset:SetPoint("BOTTOMLEFT", 0, 2)
  p.defaults = W.button(layer, "Default", 70, 24, function() AU().defaults(); ns.Core.log("info", "automation: default"); UI.Refresh() end,
    "WoWBoxer's recommendation: everything on except Accept any quest, Restock reagents and Auto-equip. Quest givers: Leader takes, squad hands in first. Abandon together asks.")
  p.defaults:SetPoint("LEFT", p.preset, "RIGHT", 8, 0)
  p.allOn = W.button(layer, "All on", 70, 24, function() AU().setAll(true); UI.Refresh() end, "Turns every automation on.")
  p.allOn:SetPoint("LEFT", p.defaults, "RIGHT", 6, 0)
  p.allOff = W.button(layer, "All off", 70, 24, function() AU().setAll(false); UI.Refresh() end, "Turns every automation off.")
  p.allOff:SetPoint("LEFT", p.allOn, "RIGHT", 6, 0)
end
--- Two layouts of the same settings (owner, 23 Dec 2026): this page is the default; "New layout – beta" swaps to
--- the tiles (UI/AutomationTiles.lua) and back. Only the choice of layout is stored, per account.
function AP.tilesOn() return AP.panel ~= nil and AP.panel.tiles ~= nil and settings().automationTiles == true end
function AP.setTiles(on)
  settings().automationTiles = on and true or nil
  ns.Core.log("info", "automation page: " .. (on and "new layout" or "classic layout"))
  W.closeMenus()
  UI.Refresh()
end
function tab.build(p)
  buildClassic(p)
  AP.panel = p
  AP.frame = p
  if ns.AutomationTiles and W.themed() then
    p.tiles = ns.AutomationTiles.build(p)
    p.tryNew = W.button(p.classic, "New layout – beta", 100, 20, function() AP.setTiles(true) end,
      { "Try the new layout – beta", "The same automations as big tiles, with presets at the top. Your choices stay as they are, and you can switch back at any time." })
    p.tryNew.wbxBig = true
    -- it fits between the hint and Accept from, which stay where they are: a wide font gets the short label
    local function fit() p.tryNew:SetWidth(math.ceil(p.tryNew:GetTextWidth() or 100) + 12); return p.tryNew:GetWidth() end
    local room = UI.PanelSize() - 200 - (p.fromLabel:GetStringWidth() or 0) - 8 - (2 + (p.title:GetStringWidth() or 0) + 12 + (p.sub:GetStringWidth() or 0) + 6)
    if fit() > room then p.tryNew:SetText("Try beta"); fit() end
    p.tryNew:SetPoint("RIGHT", p.fromLabel, "LEFT", -8, 0)
  end
end

function tab.refresh(p)
  local tiles = AP.tilesOn()
  p.classic:SetShown(not tiles)
  if p.tiles then p.tiles:SetShown(tiles) end
  if tiles then return ns.AutomationTiles.refresh(p.tiles) end
  local adv = ns.Advanced and ns.Advanced.on()
  p.from.Refresh(); p.reward.Refresh()
  for _, c in ipairs(p.modes) do
    c.dd.Refresh()
    local v = c.mode.get()
    for _, m in ipairs(c.mode.list) do if m[1] == v then c.line:SetText(m[3]) end end
  end
  for _, c in ipairs(p.ticks) do
    local o = c.opt
    c:SetChecked(AU().on(c.key))
    local text = o[3]
    if AU().ACCEPTS[c.key] then text = "Accepts from: " .. AU().FROM_SHORT[AU().acceptFrom(c.key)] .. " · " .. text end
    local warnLine = c.key == "autoEquip" and ns.GearJudge and AU().on("autoEquip") and ns.GearJudge.cardLine()
    if warnLine then text = warnLine end
    c.line:SetText(text)
    if c.line.SetTextColor then if warnLine then c.line:SetTextColor(1, 0.45, 0.2) else c.line:SetTextColor(W.MUTED[1], W.MUTED[2], W.MUTED[3]) end end
    if c.own then c.own:SetShown(adv and true or false); c.own.Refresh() end
    if c.sub and c.sub.isMode then c.sub.Refresh()
    elseif c.sub then W.setLabel(c.sub, AU().on(c.sub.key) and c.sub.names[1] or c.sub.names[2]) end
    local both = c.sub and c.own and adv
    if c.sub and c.card then
      -- Advanced: the row's own Accept from sits at the right, the sub-button left of it
      c.sub:ClearAllPoints()
      if both then c.sub:SetPoint("RIGHT", c.own, "LEFT", -4, 0) else c.sub:SetPoint("RIGHT", c.card, "RIGHT", -44, 0) end
    end
    local narrow = (c.own and adv) or c.sub
    if c.card then
      local wdt = c.gear and 80 or (narrow and 132 or 222)
      -- a sub-button wider than the usual 72 (Revive off), or beside the row's own Accept from: the text ends before it
      if c.sub and not c.gear then
        local right = 44 + (c.sub:GetWidth() or 72) + (both and ((c.own:GetWidth() or 84) + 4 - 6) or 0)
        wdt = math.min(wdt, 328 - right - 66 - 6)
      end
      c.line:SetWidth(wdt); c.label:SetWidth(wdt)
    else c.line:SetWidth(narrow and 170 or 306) end
  end
end

--- Open the Automation bookmark.
function AP.Open() UI.Open("automation") end
function AP.Refresh() if AP.panel and AP.panel:IsShown() then tab.refresh(AP.panel) end end

UI.RegisterTab(tab)
return AP
