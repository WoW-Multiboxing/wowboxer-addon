-- The Automation page's new layout, beta (docs/automation-ui.md): the classic page is the default, the switch between the
-- two is remembered and never changes what is on, every automation is a tile, presets, Save and Cancel.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")
local SV = dofile(dir .. "/savedvars.lua")

local function boot(db)
  local W = Mock.new(H, { name = "Dorin", class = "PALADIN", race = "Scourge", level = 20 })
  if db then W.env.WoWBoxerDB = db end
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  ns.Core.cdb.guide = "done"
  ns.UI.Open("automation")
  local p = ns.UI.panels.automation
  return W, ns, p, p.tiles, ns.Auto
end
--- Every choice as one text.
local function state(AU)
  local t = {}
  for _, o in ipairs(AU.OPTIONS) do t[#t + 1] = o[1] .. "=" .. tostring(o.modes and AU.MODES[o.modes].get() or AU.on(o[1])) end
  return table.concat(t, ",") .. "," .. AU.acceptFrom() .. "," .. AU.rewardRule()
end
local function find(p, key) for _, c in ipairs(p.ticks) do if c.key == key then return c end end end
local function lit(t) local out = {}; for k, b in pairs(t.preset) do if b.wbxSelected then out[#out + 1] = k end end return table.concat(out, ",") end

-- ------------------------------------------------------------------ the switch between the two layouts
do
  local W, ns, p, t, AU = boot()
  H.ok(p.classic:IsVisible() and not t:IsVisible(), "the classic page is the default")
  H.eq(ns.Core.db.settings.automationTiles, nil, "nothing stored until you choose")
  -- a mix with every kind of value; both views must show and keep it
  AU.set("invite", true); AU.setQuestGivers("followers"); AU.setGreedMode("3"); AU.setLootMode("master"); AU.setAbandonMode("never")
  AU.set("equipAsk", false); AU.set("res", false); AU.set("reviveTogether", true)
  ns.Core.db.settings.acceptFrom, ns.Core.db.settings.autoReward = "friends", "ask"
  ns.UI.Refresh()
  local settings = ns.Core.db.settings
  local before, raw = state(AU), SV.serialize(settings, {})
  p.tryNew:Click()
  H.ok(t:IsVisible() and not p.classic:IsVisible(), "New layout: the tiles, not the classic page")
  H.eq(settings.automationTiles, true, "remembered on the account")
  H.ok(not ns.Draft.dirty(), "the switch is no unsaved change")
  H.eq(state(AU), before, "switching changes nothing")
  for _, x in ipairs(AU.OPTIONS) do
    if not x[6] and not x.modes then H.eq(find(t, x[1]).toggle:GetChecked() and true or false, AU.on(x[1]), "the tile shows " .. x[1]) end
  end
  t.back:Click()
  H.ok(p.classic:IsVisible() and not t:IsVisible(), "Classic layout: back again")
  H.eq(SV.serialize(settings, {}), raw, "there and back: the saved settings are exactly the same")
  -- a change in one view shows in the other, both ways
  p.tryNew:Click(); find(t, "sell").toggle:Click()
  H.ok(AU.on("sell") and ns.Draft.dirty(), "a tile turns one automation on and waits for Save")
  t.back:Click()
  H.ok(find(p, "sell"):GetChecked() and ns.Draft.dirty(), "the classic page shows it, still unsaved")
  find(p, "sell"):Click(); p.tryNew:Click()
  H.ok(not find(t, "sell").toggle:GetChecked(), "and the other way round")
  ns.UI.footer.save:Click()
  -- Cancel does not touch the layout
  find(t, "repair").toggle:Click(); ns.UI.footer.cancel:Click()
  H.ok(t:IsVisible() and not AU.on("repair"), "Cancel: the change is gone, the layout stays")
  -- the next login
  W.fire("PLAYER_LOGOUT")
  local _, ns2, p2, t2, AU2 = boot(W.env.WoWBoxerDB)
  H.ok(t2:IsVisible() and not p2.classic:IsVisible(), "the next login opens the layout you chose")
  H.eq(state(AU2), before, "with the same choices")
  H.ok(#ns2.Help.callouts("automation") >= 3, "the page help points at the tiles")
end

-- ------------------------------------------------------------------ nothing is missing
do
  local _, ns, p, t, AU = boot()
  p.tryNew:Click()
  local seen, own = {}, 0
  for _, g in ipairs(AU.GROUPS) do for _, k in ipairs(g[4]) do seen[k] = (seen[k] or 0) + 1 end end
  for _, o in ipairs(AU.OPTIONS) do
    if o[6] then
      local c = find(t, o[6])
      H.ok(seen[o[1]] == nil and c and c.sub and c.sub.key == o[1], o[1] .. " is on the tile of " .. o[6])
    else
      own = own + 1
      H.eq(seen[o[1]], 1, o[1] .. " is in exactly one group")
      local c = o.modes and t[o.modes] or find(t, o[1])
      ns.AutomationTiles.openGroup(c.group)
      H.ok(c.card:IsVisible() and c.label:GetText() == o[2] and (c.line:GetText() or "") ~= "" and c.icon:IsVisible(), o[1] .. ": icon, name and a line")
      H.ok(o.modes and c.dd:IsVisible() or c.toggle:IsVisible(), o[1] .. ": its control")
    end
  end
  H.eq(#t.ticks + #t.modes, own, "one tile per automation")
  H.eq(#t.ticks, #p.ticks, "as many switches as on the classic page")
  local n, all = AU.count()
  H.ok(all == own and t.summary:GetText() == n .. " of " .. own .. " on", "the count covers all of them")
  -- one group at a time
  for i, g in ipairs(AU.GROUPS) do
    t.tabs[i]:Click()
    for _, x in ipairs(AU.GROUPS) do H.eq(t.bodies[x[1]]:IsVisible(), x == g, g[1] .. " open: " .. x[1]) end
  end
  -- the extras work
  local fw = find(t, "followWarn"); fw.sub:Click()
  H.ok(not AU.on("warnSound") and fw.sub:GetText() == "Sound off", "Sound off")
  find(t, "autoInvite").sub.select("master"); H.eq(AU.lootMode(), "master", "Loot method")
  t.greed.dd.select("2"); H.eq(AU.greedMode(), "2", "Auto greed")
  t.reward.select("value"); H.eq(AU.rewardRule(), "value", "Quest reward")
  t.gearBtn:Click()
  if ns.UI.popup and ns.UI.popup:IsShown() then ns.UI.popup.btns[1]:Click() end
  H.eq(ns.UI.current, "gear", "Gear… opens its page")
end

-- ------------------------------------------------------------------ Accept from
do
  local _, ns, p, t, AU = boot()
  p.tryNew:Click(); ns.AutomationTiles.openGroup("group")
  t.from.select("everyone")
  H.eq(AU.acceptFrom(), "squad", "Everyone asks first")
  ns.UI.popup.btns[1]:Click()
  H.eq(AU.acceptFrom(), "everyone", "confirmed")
  H.eq(find(t, "invite").line:GetText(), "From: Everyone", "the tile says so")
  H.ok(not find(t, "invite").own:IsShown(), "Standard: no own Accept from")
  ns.Core.db.settings.advanced = true; ns.UI.Refresh()
  find(t, "invite").own.select("squad")
  H.ok(find(t, "invite").own:IsShown() and AU.acceptFrom("invite") == "squad" and AU.acceptFrom("res") == "everyone", "Advanced: one tile has its own")
end

-- ------------------------------------------------------------------ presets
do
  local _, ns, p, t, AU = boot()
  p.tryNew:Click()
  H.eq(lit(t), "", "a new player: no preset lit")
  H.ok(t.sub:GetText():find("try Recommended", 1, true) and t.preset.custom.dim, "Recommended is suggested; Custom has nothing to bring back")
  AU.set("equipAsk", false)
  for _, name in ipairs({ "recommended", "everything", "off" }) do
    t.preset[name]:Click()
    H.ok(AU.presetNow() == name and lit(t) == name, name .. " lights up")
    H.eq(AU.on("equipAsk"), false, name .. " leaves Ask about bind-on-equip")
  end
  H.eq((AU.count()), 0, "Off: none on")
  H.eq(ns.Core.db.settings.autoCustom, nil, "no mix remembered so far")
  t.preset.recommended:Click()
  for _, o in ipairs(AU.OPTIONS) do
    if o[1] ~= "equipAsk" and o[1] ~= "abandon" then H.eq(AU.on(o[1]), not AU.RECOMMENDED_OFF[o[1]], "Recommended: " .. o[1]) end
  end
  find(t, "sell").toggle:Click(); t.questGivers.dd.select("followers"); t.greed.dd.select("3"); t.abandon.dd.select("never")
  H.eq(lit(t), "custom", "a changed tile: Custom")
  local mine = state(AU)
  t.preset.off:Click(); t.preset.everything:Click()
  H.ok(state(AU) ~= mine, "another preset")
  t.preset.custom:Click(); H.eq(state(AU), mine, "Custom brings the same mix back, dropdowns too")
  t.preset.custom:Click(); H.eq(state(AU), mine, "again: no change")
end

-- ------------------------------------------------------------------ Save and Cancel
do
  local _, ns, p, t, AU = boot()
  AU.set("invite", true); AU.set("greed", true); p.tryNew:Click()
  local before = SV.serialize(ns.Core.db.settings, {})
  t.preset.off:Click()
  H.ok(ns.Draft.dirty(), "a preset waits for Save")
  t.preset.recommended:Click()
  ns.UI.footer.cancel:Click()
  H.eq(SV.serialize(ns.Core.db.settings, {}), before, "Cancel: everything as it was, also the remembered mix")
  t.preset.off:Click(); ns.UI.footer.save:Click()
  H.ok((AU.count()) == 0 and not ns.Draft.dirty(), "Save keeps it")
end
os.exit(H.report("automation_tiles") and 0 or 1)
