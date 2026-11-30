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
    W.combat = true
    p.all:Click()
    H.eq(W.cvars.SoftTargetInteract, "1", "in combat: the game settings wait")
    W.combat = false
    W.fire("PLAYER_REGEN_ENABLED")
    H.eq(W.cvars.SoftTargetInteract, "3", "after the fight: nearby detection's CVars set")
    H.eq(W.cvars.SoftTargetInteractRange, "15", "range at least 15")
    for _, k in ipairs({ "share", "show", "worldmap", "spots" }) do H.ok(GA.on(k), "Gather sharing turns on " .. k) end
    H.ok(GA.allOn(), "the tick reads on")
    ns.UI.Refresh()
    H.ok(p.all:GetChecked(), "and shows ticked")
    p.all:Click()
    H.eq(W.cvars.SoftTargetInteract, "1", "untick: the old game settings are back")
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

os.exit(H.report("owner-nov30") and 0 or 1)
