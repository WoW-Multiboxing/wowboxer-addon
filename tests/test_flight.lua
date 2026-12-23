-- Fly where the leader flew (owner, 25 Nov 2026; option flyLeader, off by default): the leader's TakeTaxiNode sends
-- "FL|destination|start|time"; a follower who later opens a flight master flies there once. On / off, fresh / stale,
-- destination missing or unreachable, too expensive, combat, Shift, a stranger, used once, the same-window sync unchanged.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local PAL = { class = "PALADIN", race = "Scourge", level = 20 }
local PRI = { class = "PRIEST", race = "Scourge", level = 20 }
local HUN = { class = "HUNTER", race = "Orc", level = 20 }
local function boot(me)
  local lead = me == "Dorin"
  local W = Mock.new(H, { name = me, class = lead and "PALADIN" or "PRIEST", race = "Scourge", level = 20,
    party = lead and { party1 = "Anna", party2 = "Bo" } or { party1 = "Dorin", party2 = "Bo" },
    partyInfo = lead and { party1 = PRI, party2 = HUN } or { party1 = PAL, party2 = HUN } })
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  local sq = ns.State.newSquad({ name = "Trio", members = {
    { name = "Dorin", cls = "paladin", race = "undead", role = "tank", leader = true },
    { name = "Anna", cls = "priest", race = "undead", role = "healer" },
    { name = "Bo", cls = "hunter", race = "orc", role = "ranged" } } })
  ns.Core.db.squads = { sq }; ns.Core.db.active = sq.id
  -- the flight master: Stormwind (here), Lakeshire (reachable), Darkshire (known, not reachable), Ironforge (expensive)
  W.nodes = { { "Stormwind", "CURRENT", 0 }, { "Lakeshire", "REACHABLE", 600 }, { "Darkshire", "DISTANT", 800 }, { "Ironforge", "REACHABLE", 50000 } }
  W.env.NumTaxiNodes = function() return #W.nodes end
  W.env.TaxiNodeName = function(i) return W.nodes[i] and W.nodes[i][1] end
  W.env.TaxiNodeGetType = function(i) return W.nodes[i] and W.nodes[i][2] end
  W.env.TaxiNodeCost = function(i) return W.nodes[i] and W.nodes[i][3] or 0 end
  W.took = {}
  W.env.TakeTaxiNode = function(i) W.took[#W.took + 1] = i; return true end
  W.env.GetServerTime = function() return 1795440000 end
  W.now = 1000
  return W, ns
end
local function msg(W, from, text) W.fire("CHAT_MSG_ADDON", "WBXA", text, "PARTY", from) end
local function chat(W, pat) for _, m in ipairs(W.chat) do if m:find(pat, 1, true) then return m end end return nil end
local function open(W) W.took = {}; W.fire("TAXIMAP_OPENED"); local t = W.took[1]; W.fire("TAXIMAP_CLOSED"); return t end

-- ------------------------------------------------------------------ the option
do
  local W, ns = boot("Anna")
  local AU = ns.Auto
  H.eq(AU.on("flyLeader"), false, "off by default")
  H.ok(AU.BY_KEY.flyLeader and AU.BY_KEY.flyLeader[3] == "Followers: talk to a flight master and you fly where the leader just flew – no extra click.", "its one line")
  AU.preset(); H.eq(AU.on("flyLeader"), false, "not in the Levelling squad preset")
  AU.defaults(); H.eq(AU.on("flyLeader"), false, "not in Default")
  AU.setAll(true); H.eq(AU.on("flyLeader"), true, "All on: on")
  AU.setAll(false)
  -- the Automation page: a tick
  ns.UI.Open("automation")
  local tick
  for _, c in ipairs(ns.UI.panels.automation.ticks) do if c.key == "flyLeader" then tick = c end end
  if H.ok(tick, "a tick on the Automation page") then tick:Click(); H.ok(AU.on("flyLeader"), "the tick turns it on") end
  -- share strings and the settings list
  local res = ns.Share.import(ns.Core.exportString())
  local has = false
  for _, k in ipairs(res.auto.on) do if k == "flyLeader" then has = true end end
  H.ok(has, "the share string carries it")
  AU.set("flyLeader", false); ns.Core.applyImport(res)
  H.ok(AU.on("flyLeader"), "importing it turns it on")
  local text = ns.Settings.encode()
  H.ok(text:find("flyLeader", 1, true), "the settings text carries it")
  AU.set("flyLeader", false)
  ns.Settings.BY_KEY.auto[4](text:match("auto=([^;]*)"))
  H.ok(AU.on("flyLeader"), "the settings text applies it")
end

-- ------------------------------------------------------------------ leader: the hook sends the destination
do
  local W, ns = boot("Dorin")
  W.sent = {}
  W.nodes[1][2], W.nodes[2][2] = "CURRENT", "REACHABLE"
  ns.Auto.leaderFlew(2)
  local m
  for _, x in ipairs(W.sent) do if x.msg:find("^FL|") then m = x.msg end end
  H.eq(m, "FL|Lakeshire|Stormwind|1795440000", "leader: destination, start and time (data only)")
  local W2, ns2 = boot("Anna")
  W2.sent = {}
  ns2.Auto.leaderFlew(2)
  H.eq(#W2.sent, 0, "a follower sends nothing")
end

-- ------------------------------------------------------------------ follower
do
  local W, ns = boot("Anna")
  local AU = ns.Auto
  -- off: remembered, not flown
  msg(W, "Dorin", "FL|Lakeshire|Stormwind|1795440000")
  H.eq(open(W), nil, "option off: no flight")
  AU.set("flyLeader", true)
  -- on, fresh: flies once
  msg(W, "Dorin", "FL|Lakeshire|Stormwind|1795440000")
  H.eq(open(W), 2, "on, fresh: flies to Lakeshire")
  H.ok(ns.Core.db.log[#ns.Core.db.log].m:find("Took the flight to Lakeshire like Dorin", 1, true), "one log line: Took the flight")
  H.eq(open(W), nil, "used up: not again at the next flight master")
  -- stale
  msg(W, "Dorin", "FL|Lakeshire|Stormwind|1795440000")
  W.now = W.now + 601
  H.eq(open(W), nil, "older than 10 minutes: no flight")
  H.eq(AU.lastFlight, nil, "and forgotten")
  -- missing / unreachable
  W.chat = {}
  msg(W, "Dorin", "FL|Booty Bay|Stormwind|1795440000")
  H.eq(open(W), nil, "a flight path you lack: no flight")
  H.ok(chat(W, "You don't know the flight path to Booty Bay."), "one line: You don't know the flight path to X")
  W.chat = {}
  msg(W, "Dorin", "FL|Darkshire|Stormwind|1795440000")
  H.eq(open(W), nil, "not reachable from here: no flight")
  H.ok(chat(W, "You don't know the flight path to Darkshire."), "the same line")
  -- too expensive
  msg(W, "Dorin", "FL|Ironforge|Stormwind|1795440000")
  H.eq(open(W), nil, "above the gold limit: no flight")
  H.ok(AU.flyLast:find("more than the limit", 1, true), "logged why")
  -- already there
  msg(W, "Dorin", "FL|Stormwind|Lakeshire|1795440000")
  H.eq(open(W), nil, "you are there already: no flight")
  -- combat and Shift: not flown, kept for the next flight master
  msg(W, "Dorin", "FL|Lakeshire|Stormwind|1795440000")
  W.combat = true
  H.eq(open(W), nil, "in combat: never")
  W.combat = false
  W.mods.shift = true
  H.eq(open(W), nil, "Shift held: skipped")
  W.mods.shift = false
  H.eq(open(W), 2, "afterwards: flies")
  -- a stranger, a squad member who is not the leader, a leader who left the party
  msg(W, "Stranger", "FL|Lakeshire|Stormwind|1795440000")
  H.eq(open(W), nil, "a stranger's flight: ignored")
  msg(W, "Bo", "FL|Lakeshire|Stormwind|1795440000")
  H.eq(open(W), nil, "not the leader: ignored")
  msg(W, "Dorin", "FL|Lakeshire|Stormwind|1795440000")
  W.party.party1 = nil
  H.eq(open(W), nil, "the leader left the party: no flight")
  W.party.party1 = "Dorin"
  -- the old same-window sync is unchanged (Follow dialogs)
  AU.set("dialog", true)
  W.took = {}
  W.fire("TAXIMAP_OPENED")
  msg(W, "Dorin", "D|taxi|t|2|Lakeshire")
  H.eq(W.took[1], 2, "same window open: the leader's flight is repeated at once")
  W.fire("TAXIMAP_CLOSED")
  W.took = {}
  msg(W, "Dorin", "D|taxi|t|2|Lakeshire")
  H.eq(W.took[1], nil, "no flight map open: nothing")
  -- a flight repeated through the window is not repeated again at the next flight master
  W.fire("TAXIMAP_OPENED")
  W.took = {}
  msg(W, "Dorin", "FL|Lakeshire|Stormwind|1795440000")
  msg(W, "Dorin", "D|taxi|t|2|Lakeshire")
  H.eq(W.took[1], 2, "the map was open when the leader flew: the same-window sync flies")
  W.fire("TAXIMAP_CLOSED")
  H.eq(open(W), nil, "flown through the same-window sync: used up")
  -- diagnose
  local d = ns.Core.selftest(true)
  H.ok(d.auto.flight and d.auto.flight.takeTaxi == true and d.auto.flight.last, "diagnose: TakeTaxiNode probe and the last decision")
end
-- ------------------------------------------------------------------ the flight master is open here before the leader flies
-- (owner, 22 Dec 2026: the followers flew only after a click on the map option – the leader's message came while their
-- flight master's window was open already, and nothing looked at that window again)
do
  local W, ns = boot("Anna")
  local AU = ns.Auto
  AU.set("flyLeader", true)
  local picked, npc = {}, "Dungar Longdrink"
  local opts = { { name = "Show me where I can fly.", gossipOptionID = 12, icon = 132057 } }
  local unitName = W.env.UnitName
  W.env.UnitName = function(u) if u == "npc" then return npc end return unitName(u) end
  W.env.C_GossipInfo = { GetOptions = function() return opts end,
    SelectOption = function(id) picked[#picked + 1] = id; W.fire("GOSSIP_CLOSED"); W.fire("TAXIMAP_OPENED") end }
  local function fly() msg(W, "Dorin", "FL|Lakeshire|Stormwind|1795440000"); msg(W, "Dorin", "D|taxi|t|2|Lakeshire") end
  local function reset() picked = {}; W.took = {}; W.fire("TAXIMAP_CLOSED"); W.fire("GOSSIP_CLOSED"); AU.lastFlight = nil; W.now = W.now + 60 end
  for _, dialog in ipairs({ false, true }) do
    local tag = dialog and "Follow dialogs on: " or "Follow dialogs off: "
    AU.set("dialog", dialog)
    reset(); W.fire("GOSSIP_SHOW")
    H.eq(#picked, 0, tag .. "window open, the leader has not flown: nothing")
    fly()
    H.eq(picked[1], 12, tag .. "the leader flies: the open window goes to the map by itself")
    H.eq(#W.took, 1, tag .. "and the flight is taken, once"); H.eq(W.took[1], 2, tag .. "to Lakeshire")
    H.eq(AU.lastFlight, nil, tag .. "used up")
    reset(); W.fire("TAXIMAP_OPENED"); fly()
    H.eq(#W.took, 1, tag .. "flight map open: the flight is taken, once"); H.eq(W.took[1], 2, tag .. "to Lakeshire from the map")
  end
  npc = nil; reset(); W.fire("GOSSIP_SHOW"); fly()
  H.eq(#W.took, 1, "the game gives no NPC name: still flies"); npc = "Dungar Longdrink"
  reset(); W.fire("GOSSIP_SHOW"); W.fire("GOSSIP_CLOSED"); fly()
  H.eq(#picked + #W.took, 0, "window closed again: nothing until the next talk")
  W.fire("GOSSIP_SHOW"); H.eq(W.took[1], 2, "the next talk flies")
  reset(); AU.set("flyLeader", false); AU.set("dialog", false); W.fire("GOSSIP_SHOW"); fly()
  H.eq(#picked + #W.took, 0, "option off: the open window stays as it is")
  AU.set("flyLeader", true); reset(); W.fire("GOSSIP_SHOW"); msg(W, "Stranger", "FL|Lakeshire|Stormwind|1795440000")
  H.eq(#picked + #W.took, 0, "a stranger's flight: the open window stays as it is")
  -- no flight option found: one log line says what the window had
  opts = { { name = "Browse goods", gossipOptionID = 11, icon = 132060 } }
  reset(); msg(W, "Dorin", "FL|Lakeshire|Stormwind|1795440000"); W.fire("GOSSIP_SHOW")
  H.ok(AU.flyLast:find("no flight option", 1, true) and AU.flyLast:find("Browse goods [132060]", 1, true), "the log names the options and icons")
end
-- ------------------------------------------------------------------ the map option is picked but nothing happens (field report
-- 22 Dec 2026: "they only fly after the map is opened"): no option ID, an error, a silent no, a block, a lost window flag
do
  local W, ns = boot("Anna")
  local AU = ns.Auto
  AU.set("flyLeader", true)
  local calls, mode = {}, "ok"
  local opt = { name = "Show me where I can fly.", gossipOptionID = 12, icon = 132057, orderIndex = 0 }
  local function map() W.fire("GOSSIP_CLOSED"); W.fire("TAXIMAP_OPENED") end
  W.env.C_GossipInfo = { GetOptions = function() return { opt } end,
    SelectOption = function(id) calls[#calls + 1] = "id" .. id; if mode == "error" then error("bad ID") elseif mode == "ok" then map() elseif mode == "block" then W.fire("ADDON_ACTION_BLOCKED", "WoWBoxer", "SelectOption()") end end,
    SelectOptionByIndex = function(i) calls[#calls + 1] = "place" .. i; if mode ~= "dead" then map() end end }
  local function timers() local t = W.timers; W.timers = {}; for _, f in ipairs(t) do f() end end
  local function fly() msg(W, "Dorin", "FL|Lakeshire|Stormwind|1795440000") end
  local function reset(m) W.fire("TAXIMAP_CLOSED"); W.fire("GOSSIP_CLOSED"); timers(); calls, mode = {}, m; W.took = {}; AU.lastFlight = nil; W.now = W.now + 60 end
  local function logged(pat) for i = #ns.Core.db.log, 1, -1 do if ns.Core.db.log[i].m:find(pat, 1, true) then return true end end return false end
  opt.gossipOptionID = nil; reset("ok"); W.fire("GOSSIP_SHOW"); fly()
  H.eq(calls[1], "place0", "no option ID: picked by its place"); H.eq(W.took[1], 2, "and flies"); opt.gossipOptionID = 12
  reset("error"); W.fire("GOSSIP_SHOW"); fly()
  H.eq(table.concat(calls, ","), "id12,place0", "the ID fails: by its place"); H.eq(W.took[1], 2, "and flies"); H.ok(logged("SelectOption failed"), "the error is logged")
  reset("silent"); fly(); W.fire("GOSSIP_SHOW")
  H.eq(#W.took, 0, "the game ignores the pick: not flown yet"); timers()
  H.eq(table.concat(calls, ","), "id12,place0", "one second try by its place"); H.eq(#W.took, 1, "and flies once"); H.ok(logged("the map did not open (gossip)"), "logged")
  reset("dead"); fly(); W.fire("GOSSIP_SHOW"); timers(); timers(); timers()
  H.eq(#calls, 2, "never more than two tries"); W.fire("TAXIMAP_OPENED"); H.eq(W.took[1], 2, "opening the map yourself still flies")
  reset("block"); fly(); W.fire("GOSSIP_SHOW"); timers(); timers()
  H.eq(#calls, 1, "blocked by the game: never tried again"); H.ok(logged("the game blocked SelectOption()"), "and logged")
  -- GOSSIP_CLOSED of the old dialog after GOSSIP_SHOW: the window on the screen counts
  reset("ok"); W.fire("GOSSIP_SHOW"); W.fire("GOSSIP_CLOSED"); W.env.GossipFrame = { IsShown = function() return true end }; fly()
  H.eq(W.took[1], 2, "the gossip window is on the screen: flies"); W.env.GossipFrame = nil
  -- a map flag left over without flight points does not use the flight up
  reset("ok"); local nodes = W.nodes; W.nodes = {}; W.fire("TAXIMAP_OPENED"); fly()
  H.ok(AU.lastFlight, "no flight points: the flight is kept"); W.nodes = nodes; W.fire("TAXIMAP_CLOSED"); W.fire("GOSSIP_SHOW"); H.eq(W.took[1], 2, "the next talk flies")
  -- combat ends with the window open
  reset("ok"); W.combat = true; fly(); W.fire("GOSSIP_SHOW"); H.eq(#calls, 0, "in combat: nothing"); H.ok(logged("flight option not picked: not in combat"), "logged why")
  W.combat = false; W.fire("PLAYER_REGEN_ENABLED"); H.eq(W.took[1], 2, "combat over, window still open: flies")
  -- the log of one flight
  for _, p in ipairs({ "here: gossip", "picked the flight option by ID 12", "calling TakeTaxiNode", "leader has not flown yet" }) do H.ok(logged(p), "log: " .. p) end
  W.env.UnitOnTaxi = function() return false end
  reset("ok"); fly(); W.fire("GOSSIP_SHOW"); timers(); H.ok(logged("not in the air 3 seconds later"), "log: the game did not start the flight")
end
-- the leader opening a flight master flies nowhere by itself
do
  local W, ns = boot("Dorin")
  ns.Auto.set("flyLeader", true)
  ns.Auto.lastFlight = { dest = "Lakeshire", at = W.now, from = "Bo" }
  H.eq(open(W), nil, "the leader: never")
end

os.exit(H.report("flight") and 0 or 1)
