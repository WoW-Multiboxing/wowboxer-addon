-- The owner's test.17 feedback (30 Nov 2026): Gather sharing is one tick (everything recommended, CVars only after the
-- click and out of combat, untick restores them), the single options under Custom; a follower talking to a flight
-- master after the leader flew opens the flight map itself and flies (no "Show me where I can fly" click); Auto greed
-- is a quality threshold (Common / Uncommon / Rare / Epic and below), never Need, bind on pickup stays the player's.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local PAL = { class = "PALADIN", race = "Scourge", level = 20 }
local HUN = { class = "HUNTER", race = "Orc", level = 20 }
local function boot(me, cvars)
  local lead = me == "Dorin"
  local W = Mock.new(H, { name = me, class = lead and "PALADIN" or "PRIEST", race = "Scourge", level = 20,
    party = lead and { party1 = "Anna", party2 = "Bo" } or { party1 = "Dorin", party2 = "Bo" },
    partyInfo = { party1 = PAL, party2 = HUN }, cvars = cvars })
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  local sq = ns.State.newSquad({ name = "Trio", members = {
    { name = "Dorin", cls = "paladin", race = "undead", role = "tank", leader = true },
    { name = "Anna", cls = "priest", race = "undead", role = "healer" },
    { name = "Bo", cls = "hunter", race = "orc", role = "ranged" } } })
  ns.Core.db.squads = { sq }; ns.Core.db.active = sq.id
  return W, ns
end
local function gossip(W, options)
  W.picked = {}
  W.options = options
  W.env.C_GossipInfo = { GetOptions = function() return W.options end, SelectOption = function(id) W.picked[#W.picked + 1] = id end,
    GetNumAvailableQuests = function() return 0 end, GetNumActiveQuests = function() return 0 end,
    GetAvailableQuests = function() return {} end, GetActiveQuests = function() return {} end }
end

-- ------------------------------------------------------------------ Gather sharing: one tick
do
  local W, ns = boot("Anna", { SoftTargetInteract = "1", SoftTargetInteractArc = "0", SoftTargetInteractOnlyInRange = "1",
    SoftTargetInteractRange = "10" })
  local GA = ns.Gather
  H.eq(GA.allOn(), false, "a fresh character: Gather sharing off")
  H.eq(W.cvars.SoftTargetInteract, "1", "a login changes no game setting")
  ns.UI.Open("gather")
  local p = ns.UI.panels.gather
  if H.ok(p and p.all, "Setup → Gathering has the Gather sharing tick") then
    H.eq(p.ticks[1]:IsShown(), false, "the single options are hidden until Custom")
    p.customBtn:Click()
    H.eq(p.ticks[1]:IsShown(), true, "Custom shows them")
    H.eq(p.apply:IsShown(), true, "… and Nearby detection")
    p.customBtn:Click()
    H.eq(p.ticks[1]:IsShown(), false, "Hide custom hides them again")
    -- a tick is a draft (owner, 2 Dec 2026): Cancel puts it back, nothing changed in the game
    p.all:Click()
    H.ok(GA.on("share") and ns.Draft.dirty(), "the tick shows at once, as a draft")
    H.eq(W.cvars.SoftTargetInteract, "1", "no game setting before Save")
    ns.UI.footer.cancel:Click()
    H.eq(GA.allOn(), false, "Cancel: Gather sharing off again")
    H.eq(ns.Core.db.settings.gather, nil, "Cancel: the settings exactly as before (nothing saved)")
    H.eq(ns.Draft.dirty(), false, "Cancel: nothing unsaved")
    H.eq(W.cvars.SoftTargetInteract, "1", "Cancel: no game setting changed")
    W.combat = true
    p.all:Click()
    ns.UI.footer.save:Click()
    H.eq(W.cvars.SoftTargetInteract, "1", "Save in combat: the game settings wait")
    W.combat = false
    W.fire("PLAYER_REGEN_ENABLED")
    H.eq(W.cvars.SoftTargetInteract, "3", "after the fight: nearby detection's CVars set")
    H.eq(W.cvars.SoftTargetInteractRange, "30", "range at least 30")
    for _, k in ipairs({ "share", "show", "worldmap", "spots" }) do H.ok(GA.on(k), "Gather sharing turns on " .. k) end
    H.ok(GA.allOn(), "the tick reads on")
    ns.UI.Refresh()
    H.ok(p.all:GetChecked(), "and shows ticked")
    p.all:Click()
    H.eq(W.cvars.SoftTargetInteract, "3", "untick: a draft until Save")
    ns.UI.footer.save:Click()
    H.eq(W.cvars.SoftTargetInteract, "1", "untick + Save: the old game settings are back")
    H.eq(W.cvars.SoftTargetInteractRange, "10", "… the range too")
    H.eq(GA.on("share") or GA.on("show"), false, "untick: share and pins off")
    H.eq(GA.allOn(), false, "the tick reads off")
  end
  -- the session diag is saved at /reload and logout
  local key = ns.Core.charKey or "?"
  ns.Core.db.diag = ns.Core.db.diag or {}
  ns.Core.db.diag[key] = ns.Core.db.diag[key] or {}
  GA.why.softChecks = 7
  W.fire("PLAYER_LOGOUT")
  local dg = ns.Core.db.diag[key]
  H.ok(dg.gather and dg.gather.why and dg.gather.why.softChecks == 7, "logout: diag.gather has the session's why counters")
end

-- ------------------------------------------------------------------ the flight master: no extra click
do
  local W, ns = boot("Anna")
  local AU = ns.Auto
  local FLY = { { name = "I want to browse your goods.", gossipOptionID = 11, icon = 132060 },
    { name = "Show me where I can fly.", gossipOptionID = 12, icon = 132057 } }
  gossip(W, FLY)
  W.fire("GOSSIP_SHOW"); H.eq(#W.picked, 0, "option off: the flight master's window stays as it is")
  AU.set("flyLeader", true)
  W.fire("GOSSIP_SHOW"); H.eq(#W.picked, 0, "no leader flight: nothing picked")
  W.fire("CHAT_MSG_ADDON", "WBXA", "FL|Lakeshire|Stormwind|1795440000", "PARTY", "Dorin")
  W.fire("GOSSIP_SHOW"); H.eq(W.picked[1], 12, "the leader flew: the flight map opens by itself")
  W.picked = {}
  W.env.IsShiftKeyDown = function() return true end
  W.fire("GOSSIP_SHOW"); H.eq(#W.picked, 0, "Shift held: nothing picked")
  W.env.IsShiftKeyDown = function() return false end
  W.combat = true; W.picked = {}
  W.fire("GOSSIP_SHOW"); H.eq(#W.picked, 0, "in combat: nothing picked")
  W.combat = false
  W.options[2].icon = 999; W.picked = {}
  W.fire("GOSSIP_SHOW"); H.eq(W.picked[1], 12, "another icon: the English text still finds it")
  W.options[2].name = "Something else"; W.picked = {}
  W.fire("GOSSIP_SHOW"); H.eq(#W.picked, 0, "no flight option: nothing picked")
  -- Classic gossip: type "taxi"
  W.env.C_GossipInfo = nil
  W.env.GetGossipOptions = function() return "Vendor", "vendor", "Fly", "taxi" end
  W.env.SelectGossipOption = function(i) W.picked[#W.picked + 1] = "c" .. i end
  W.picked = {}
  W.fire("GOSSIP_SHOW"); H.eq(W.picked[1], "c2", "Classic: the taxi option")
  -- a stale flight
  W.now = W.env.GetTime() + 700; W.picked = {}
  W.fire("GOSSIP_SHOW"); H.eq(#W.picked, 0, "older than 10 minutes: nothing picked")
  -- the leader
  local L, nsL = boot("Dorin")
  nsL.Auto.set("flyLeader", true)
  gossip(L, { { name = "Show me where I can fly.", gossipOptionID = 12, icon = 132057 } })
  nsL.Auto.lastFlight = { dest = "Lakeshire", at = L.now or 0, from = "Dorin" }
  L.fire("GOSSIP_SHOW"); H.eq(#L.picked, 0, "the leader never picks it")
end

-- ------------------------------------------------------------------ Auto greed: a quality threshold
do
  local _, ns = boot("Anna")
  local AU, LG = ns.Auto, ns.Loot
  H.eq(AU.greedMode(), "off", "off by default")
  H.ok(AU.setGreedMode("3"), "Rare and below")
  H.eq(AU.on("greed"), true, "the mode turns Auto greed on")
  H.eq(AU.greedUpTo(), 3, "up to rare")
  local function d(q, extra)
    local r = { quality = q, canGreed = true, upTo = AU.greedUpTo() }
    for k, v in pairs(extra or {}) do r[k] = v end
    return LG.decide(r)
  end
  H.eq(d(2), "greed", "rare and below: a green is greeded")
  H.eq(d(3), "greed", "rare and below: a blue is greeded")
  H.eq(d(4), nil, "rare and below: an epic is not (not gear here: the player rolls)")
  H.eq(d(3, { bop = true }), nil, "bind on pickup stays the player's")
  H.eq(d(3, { canGreed = false }), nil, "no greed button: nothing")
  AU.setGreedMode("2"); H.eq(d(3), nil, "uncommon and below: a blue is the player's roll")
  H.eq(d(2), "greed", "uncommon and below: a green is greeded")
  AU.setGreedMode("4"); H.eq(d(4), "greed", "epic and below: an epic is greeded")
  AU.setGreedMode("smart"); H.eq(d(2), nil, "Common and below: a green that may be useful is the player's roll")
  H.eq(d(1), "greed", "Common and below: white")
  AU.setGreedMode("off"); H.eq(AU.on("greed"), false, "Off")
  H.eq(AU.greedUpTo(), nil, "Off: no threshold")
  AU.set("greed", true); H.eq(AU.greedMode(), "smart", "greed on from a share string: Common and below")
  AU.setGreedMode("3"); AU.set("greed", false); AU.set("greed", true)
  H.eq(AU.greedMode(), "3", "off and on again keeps the chosen threshold")
  ns.UI.Open("automation")
  local p = ns.UI.panels.automation
  H.ok(p.greed and p.greed.dd, "the Automation page shows Auto greed as a dropdown")
  local noNeed = true
  for _, m in ipairs(AU.GREED_MODES) do if m[2]:lower():find("need") then noNeed = false end end
  H.ok(noNeed, "no Need choice")
end

-- ------------------------------------------------------------------ Gathering in Copy settings (owner 30 Nov 14:46)
do
  local CV = { SoftTargetInteract = "1", SoftTargetInteractArc = "0", SoftTargetInteractOnlyInRange = "1", SoftTargetInteractRange = "10" }
  local function cv() local t = {}; for k, v in pairs(CV) do t[k] = v end return t end
  local S, nsS = boot("Dorin", cv())
  nsS.GatherSpawns.state = function() return "ready" end
  local GA = nsS.Gather
  GA.setAll(true)
  H.eq(S.cvars.SoftTargetInteract, "3", "sender: nearby detection on")
  local text = nsS.Settings.encode()
  local gth = text:match("gth=([^;]*)")
  H.eq(gth, "share,worldmap,spawns,spots,near", "the settings text carries every gathering option")
  H.ok(not (gth or ""):find("show", 1, true), "Show on my minimap is never sent")
  H.ok(#text <= nsS.Settings.MAX, "still inside ST.MAX (" .. #text .. ")")
  -- the receiver: an offer changes nothing, Use them does (out of combat)
  local R, nsR = boot("Anna", cv())
  nsR.GatherSpawns.state = function() return "ready" end
  local GR = nsR.Gather
  nsR.Gather.set("show", false)
  local t = nsR.Settings.decode(text)
  local d = nsR.Settings.diff(t)
  local words
  for _, x in ipairs(d) do if x.key == "gth" then words = x[3] end end
  H.eq(words, "share, world map, spawn points, known spots, nearby detection", "the Use them summary in plain words")
  H.eq(R.cvars.SoftTargetInteract, "1", "an offer alone changes no game setting")
  R.combat = true
  nsR.Settings.apply(t, "Dorin")
  H.eq(R.cvars.SoftTargetInteract, "1", "Use them in combat: the game settings wait")
  R.combat = false; R.fire("PLAYER_REGEN_ENABLED")
  H.eq(R.cvars.SoftTargetInteract, "3", "after the fight: nearby detection's game settings set")
  for _, k in ipairs({ "share", "worldmap", "spawns", "spots" }) do H.ok(GR.on(k), "receiver: " .. k .. " on") end
  H.eq(GR.on("show"), false, "receiver: Show on my minimap stays as it was")
  -- near off restores
  GA.setAll(false)
  local off = nsS.Settings.decode(nsS.Settings.encode())
  H.eq(off.gth, "none", "all off travels as \"none\"")
  nsR.Settings.apply(off, "Dorin")
  H.eq(R.cvars.SoftTargetInteract, "1", "near off: the old game settings are back")
  H.eq(R.cvars.SoftTargetInteractRange, "10", "… the range too")
  H.eq(GR.on("share") or GR.on("spots") or GR.on("worldmap"), false, "receiver: all off")
  -- spawns where Questie is not usable
  local Q, nsQ = boot("Bo", cv())
  nsQ.GatherSpawns.state = function() return "absent" end
  local tq = nsQ.Settings.decode(text)
  local wq
  for _, x in ipairs(nsQ.Settings.diff(tq)) do if x.key == "gth" then wq = x[3] end end
  H.ok(wq and wq:find("spawn points stay off: no Questie here", 1, true), "no Questie: the summary says why: " .. tostring(wq))
  nsQ.Settings.apply(tq, "Dorin")
  H.eq(nsQ.Gather.on("spawns"), false, "no Questie: spawn points stay off")
  H.ok(nsQ.Gather.on("share"), "… the rest is used")
  Q.fire("PLAYER_REGEN_ENABLED")
  -- an old sender without gth
  local O, nsO = boot("Anna", cv())
  nsO.Gather.set("worldmap", true)
  local old = nsO.Settings.decode((text:gsub(";?gth=[^;]*", "")))
  H.eq(old and old.gth, nil, "an old sender's text has no gth")
  nsO.Settings.apply(old, "Dorin")
  H.eq(nsO.Gather.on("worldmap"), true, "… and the gathering options stay as they were")
  H.eq(O.cvars.SoftTargetInteract, "1", "… no game setting changes")
  -- bad data
  H.eq(nsO.Gather.applyShareText("share;run"), false, "anything but a list of known words is refused (data only)")
  -- a change offers to send
  local n = 0
  local was = nsO.Settings.check
  nsO.Settings.check = function() n = n + 1 end
  nsO.Gather.set("spots", false)
  H.ok(n >= 1, "changing a gathering option offers it to the squad")
  nsO.Settings.check = was
end

os.exit(H.report("owner-nov30") and 0 or 1)
