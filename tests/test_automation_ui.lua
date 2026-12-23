-- The simpler Automation page (docs/automation-ui.md): every automation is on it once, presets, card switches with their
-- memory, the count, one card open at a time, Save and Cancel, and the rail word.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function boot()
  local W = Mock.new(H, { name = "Dorin", class = "PALADIN", race = "Scourge", level = 20 })
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  ns.Core.cdb.guide = "done"
  ns.UI.Open("automation")
  return W, ns, ns.UI.panels.automation, ns.Auto
end
--- Every choice as one text.
local function state(AU)
  local t = {}
  for _, o in ipairs(AU.OPTIONS) do t[#t + 1] = o[1] .. "=" .. tostring(o.modes and AU.MODES[o.modes].get() or AU.on(o[1])) end
  return table.concat(t, ",")
end
local function tick(p, key) for _, c in ipairs(p.ticks) do if c.key == key then return c end end end
local function lit(p) for _, b in ipairs(p.presets.buttons) do if b.wbxSelected then return b.value end end end

-- ------------------------------------------------------------------ nothing is missing
do
  local _, ns, p, AU = boot()
  local seen, extras = {}, {}
  for _, g in ipairs(AU.GROUPS) do for _, k in ipairs(g[4]) do seen[k] = (seen[k] or 0) + 1 end end
  local own = 0
  for _, o in ipairs(AU.OPTIONS) do
    if o[6] then extras[o[1]] = o[6]; H.eq(seen[o[1]], nil, o[1] .. " is an extra inside " .. o[6])
    else own = own + 1; H.eq(seen[o[1]], 1, o[1] .. " is in exactly one card") end
  end
  H.eq(#p.ticks + #p.modes, own, "every automation has its switch or dropdown")
  for k, parent in pairs(extras) do
    local c = tick(p, parent)
    H.ok(c and c.sub and c.sub.key == k, k .. " is on " .. parent .. "'s row")
  end
  local n, all = AU.count()
  H.eq(all, own, "the count covers all of them")
  H.eq(p.summary:GetText(), n .. " of " .. own .. " on", "the summary")
  -- a new player: only the built-in defaults, no preset lit
  H.eq(AU.presetNow(), "start", "nothing chosen yet"); H.eq(lit(p), nil, "no preset lit")
  H.ok(p.presetLine:GetText():find("try Recommended", 1, true), "the line suggests Recommended")
  local bar = ns.UI.tabButtons.automation.badge
  H.eq(bar:GetText(), "BASIC", "the rail says BASIC, not OFF")
  AU.setAll(false); ns.UI.Refresh()
  H.eq(bar:GetText(), "OFF", "OFF when nothing is on")
  AU.defaults(); ns.UI.Refresh()
  H.eq(bar:GetText(), "", "no word once it is set up")
  -- one card open at a time
  for _, c in ipairs(p.groups) do H.ok(not c.body:IsShown(), "closed at first: " .. c.key) end
  p.groups.quest.more:Click(); H.ok(p.groups.quest.body:IsShown() and p.groups.quest.more:GetText() == "Close", "Customize opens the card")
  p.groups.loot.more:Click(); H.ok(p.groups.loot.body:IsShown() and not p.groups.quest.body:IsShown(), "opening another closes it")
  p.groups.loot.more:Click(); H.ok(not p.groups.loot.body:IsShown(), "Close closes it")
end

-- ------------------------------------------------------------------ presets
do
  local _, ns, p, AU = boot()
  AU.set("equipAsk", false)
  for _, name in ipairs({ "recommended", "everything", "off" }) do
    p.preset[name]:Click()
    H.ok(AU.presetNow() == name and lit(p) == name, name .. " lights up")
  end
  H.eq((AU.count()), 0, "Off: none on")
  p.preset.everything:Click()
  local n, all = AU.count(); H.eq(n, all, "Everything: all on")
  H.eq(AU.on("equipAsk"), false, "no preset touches Ask about bind-on-equip")
  H.eq(ns.Core.db.settings.autoCustom, nil, "no mix remembered so far")
  -- one switch makes it Custom; another preset remembers the mix; Custom brings it back
  p.preset.recommended:Click()
  tick(p, "sell"):Click()
  p.questGivers.dd.select("followers"); p.greed.dd.select("3"); p.abandon.dd.select("never")
  tick(p, "autoInvite").sub.select("master")
  H.ok(AU.presetNow() == "custom" and lit(p) == "custom", "a changed switch: Custom lights up")
  local mine = state(AU)
  p.preset.off:Click(); p.preset.recommended:Click()
  H.ok(state(AU) ~= mine, "another preset")
  p.preset.custom:Click()
  H.eq(state(AU), mine, "Custom: exactly the same mix again, dropdowns too")
  p.preset.custom:Click()
  H.eq(state(AU), mine, "Custom again changes nothing")
  -- no preset touches who is accepted from or the reward rule
  ns.Core.db.settings.acceptFrom, ns.Core.db.settings.autoReward = "friends", "ask"
  p.preset.everything:Click()
  H.ok(AU.acceptFrom() == "friends" and AU.rewardRule() == "ask", "Accept from and Quest reward stay")
  -- the guide, checklist and login question use the same set
  AU.setAll(false); AU.preset(); H.eq(AU.presetNow(), "recommended", "the guide's button = Recommended")
end
do
  -- Custom without a remembered mix shows where the switches are
  local _, _, p, AU = boot()
  p.preset.recommended:Click()
  local before = state(AU)
  p.preset.custom:Click()
  H.ok(state(AU) == before and p.groups.quest.body:IsShown(), "Custom with nothing remembered: opens Questing, changes nothing")
end

-- ------------------------------------------------------------------ a card's switch
do
  local _, _, p, AU = boot()
  p.preset.recommended:Click()
  tick(p, "repair"):Click(); p.greed.dd.select("2"); tick(p, "sell").sub:Click()
  local mine = state(AU)
  local others = AU.count("quest")
  p.groups.loot.toggle:Click()
  H.eq((AU.count("loot")), 0, "off: the whole card is off")
  H.eq((AU.count("quest")), others, "the other cards are not touched")
  H.eq(p.groups.loot.count:GetText(), "0 of 5", "its count")
  p.groups.loot.toggle:Click()
  H.eq(state(AU), mine, "on: the same choices as before, not more")
  p.questGivers.dd.select("followers"); mine = state(AU)
  p.groups.quest.toggle:Click()
  H.ok(AU.questGiverMode() == "off" and AU.abandonMode() == "never", "Questing off: Quest givers Off, Abandon together Never")
  p.groups.quest.toggle:Click()
  H.eq(state(AU), mine, "Questing on: Followers only is back")
  -- a card that never had anything on gets the recommended ones, never Auto-equip or greed
  AU.setAll(false); AU.setGroup("loot", false)
end
do
  local _, ns, p, AU = boot()
  AU.setAll(false); ns.UI.Refresh()
  p.groups.loot.toggle:Click()
  H.ok(AU.on("sell") and AU.on("repair") and not AU.on("autoEquip") and not AU.on("greed") and not AU.on("restock"), "no memory: only the recommended ones")
  p.groups.quest.toggle:Click(); p.groups.group.toggle:Click(); p.groups.alerts.toggle:Click()
  H.eq(AU.presetNow(), "recommended", "every card switched on = Recommended")
end

-- ------------------------------------------------------------------ Save and Cancel
do
  local _, ns, p, AU = boot()
  AU.set("invite", true); AU.set("greed", true); ns.UI.Refresh()
  local SV = dofile(dir .. "/savedvars.lua")
  local function saved() return SV.serialize(ns.Core.db.settings, {}) end
  local before = saved()
  p.preset.off:Click(); p.preset.recommended:Click(); p.groups.quest.toggle:Click()
  H.ok(ns.Draft.dirty(), "presets and card switches wait for Save")
  ns.UI.footer.cancel:Click()
  H.eq(saved(), before, "Cancel: everything as it was, also what the page remembers")
  tick(p, "invite"):Click(); ns.UI.footer.save:Click()
  p.groups.alerts.toggle:Click()
  local n = ns.Draft.count()
  H.ok(n > 0 and n <= 5, "the remembered choices are not counted as changes: " .. n)
  ns.UI.footer.save:Click()
  H.eq((AU.count("alerts")), 0, "Save keeps it")
end

-- ------------------------------------------------------------------ what a closed card still tells
do
  local _, ns, p = boot()
  ns.Core.db.settings.acceptFrom = "everyone"; ns.UI.Refresh()
  H.eq(p.groups.group.line:GetText(), "Accepts from: Everyone", "Accept from everyone shows on the closed card")
  ns.Core.db.settings.acceptFrom = "squad"; ns.UI.Refresh()
  H.eq(p.groups.group.line:GetText(), p.groups.group.group[3], "squad only: the usual line")
end
os.exit(H.report("automation_ui") and 0 or 1)
