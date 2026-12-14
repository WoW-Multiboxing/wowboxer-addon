-- Loot method (owner, 14 Dec 2026): an automation option, off by default, Free for all when turned on, every method can
-- be picked. The leader, when it leads the group, sets it when the group forms or changes, when the leader changes and
-- when the choice changes – only in a group of squad members, never in combat (after it), never on a follower.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function boot(me, party, modern)
  local W = Mock.new(H, { name = me, class = "PALADIN", race = "Human", level = 30, party = party,
    partyInfo = { party1 = { class = "PRIEST", race = "Human", level = 30 }, party2 = { class = "MAGE", race = "Human", level = 30 }, party3 = { class = "WARRIOR", race = "Orc", level = 30 } } })
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  local sq = ns.State.newSquad({ name = "Trio", members = {
    { name = "Rip", cls = "paladin", race = "human", role = "tank", leader = true },
    { name = "Rup", cls = "priest", race = "human", role = "healer" },
    { name = "Rap", cls = "mage", race = "human", role = "ranged" } } })
  ns.Core.db.squads = { sq }; ns.Core.db.active = sq.id
  W.method, W.sets, W.groupLeader = "group", {}, true
  W.env.UnitIsGroupLeader = function(u) return u == "player" and W.groupLeader end
  local enum = { freeforall = 0, roundrobin = 1, master = 2, group = 3, needbeforegreed = 4 }
  if modern then
    W.env.C_PartyInfo = W.env.C_PartyInfo or {}
    W.env.C_PartyInfo.GetLootMethod = function() return enum[W.method] end
    W.env.C_PartyInfo.SetLootMethod = function(n, who) for k, v in pairs(enum) do if v == n then W.method = k end end; W.sets[#W.sets + 1] = tostring(n) .. "," .. tostring(who) end
  else
    W.env.GetLootMethod = function() return W.method end
    W.env.SetLootMethod = function(m, who) W.method = m; W.sets[#W.sets + 1] = m .. "," .. tostring(who) end
  end
  W.env.InCombatLockdown = function() return W.combat == true end
  ns.Auto.set("chat", true)
  return W, ns
end
local function roster(W) W.fire("GROUP_ROSTER_UPDATE"); W.flush() end

-- the option: off by default, Free for all when turned on, every method
do
  local W, ns = boot("Rip", { party1 = "Rup", party2 = "Rap" })
  local AU = ns.Auto
  H.eq(AU.lootMode(), "off", "off by default")
  AU.defaults(); H.eq(AU.lootMode(), "off", "Default keeps it off")
  AU.set("lootMethod", true); H.eq(AU.lootMode(), "freeforall", "turned on: Free for all (the standard choice)")
  for _, m in ipairs({ "roundrobin", "group", "needbeforegreed", "master", "freeforall" }) do
    H.ok(AU.setLootMode(m) and AU.lootMode() == m, "can pick " .. m)
  end
  H.eq(AU.setLootMode("loadstring"), false, "an unknown value is refused")
  AU.set("lootMethod", false); H.eq(AU.lootMode(), "off", "turned off")
  AU.setAll(true); H.eq(AU.lootMode(), "freeforall", "All on: Free for all")
  -- the Automation page: a dropdown inside the Invite the squad card
  ns.UI.Open("automation")
  local card
  for _, c in ipairs(ns.UI.panels.automation.ticks) do if c.key == "autoInvite" then card = c end end
  if H.ok(card and card.sub and card.sub.isMode, "Invite the squad card has the Loot method dropdown") then
    local vals = card.sub.opts.values()
    local labels = {}
    for _, v in ipairs(vals) do labels[#labels + 1] = v[2] end
    H.eq(table.concat(labels, "|"), "Loot: off|Free for all|Round robin|Group loot|Need before greed|Master looter", "every method can be chosen")
  end
  -- the settings list carries the choice
  AU.setLootMode("needbeforegreed")
  H.ok(ns.Settings.encode():find("lm=needbeforegreed", 1, true), "settings text carries it")
end

-- the leader sets it when the group forms or changes (Classic API and modern API)
for _, modern in ipairs({ false, true }) do
  local tag = modern and "[C_PartyInfo] " or "[Classic] "
  local W, ns = boot("Rip", { party1 = "Rup", party2 = "Rap" }, modern)
  local AU = ns.Auto
  roster(W)
  H.eq(#W.sets, 0, tag .. "option off: nothing changes")
  AU.set("lootMethod", true); W.flush()
  H.eq(W.method, "freeforall", tag .. "turned on: the leader sets Free for all at once")
  H.ok(W.chatHas("Loot method set to Free for all%."), tag .. "one chat line")
  local n = #W.sets
  roster(W)
  H.eq(#W.sets, n, tag .. "already set: nothing more")
  W.method = "group"; W.fire("PARTY_LOOT_METHOD_CHANGED"); W.flush()
  H.eq(W.method, "group", tag .. "the leader changes it by hand: not fought back")
  roster(W)
  H.eq(W.method, "freeforall", tag .. "the group changes: the chosen method again")
  AU.setLootMode("master"); W.flush()
  H.eq(W.method, "master", tag .. "Master looter")
  H.ok(W.sets[#W.sets]:find("Rip", 1, true), tag .. "… with the leader as the looter")
  -- combat: after it
  AU.setLootMode("roundrobin"); W.combat = true; W.flush()
  H.eq(W.method, "master", tag .. "in combat: not yet")
  W.combat = false; W.fire("PLAYER_REGEN_ENABLED")
  H.eq(W.method, "roundrobin", tag .. "after combat: set")
  -- not the group leader (someone else leads the group): nothing
  W.groupLeader = false; AU.setLootMode("group"); W.flush()
  H.eq(W.method, "roundrobin", tag .. "not the group's leader: nothing")
end

-- a follower never sets it; a stranger in the group: nothing changes
do
  local W, ns = boot("Rup", { party1 = "Rip", party2 = "Rap" })
  ns.Auto.set("lootMethod", true); roster(W)
  H.eq(#W.sets, 0, "a follower never sets the loot method")
  local L, nsL = boot("Rip", { party1 = "Rup", party2 = "Rap", party3 = "Zed" })
  nsL.Auto.set("lootMethod", true); roster(L)
  H.eq(#L.sets, 0, "a stranger in the group: the loot method stays")
  H.eq(nsL.Auto.lootInfo.why, "someone outside the squad is in the group", "… and the diagnose says why")
  H.ok(nsL.Auto.probe().loot.set, "the probe reports the loot API [AFKLAR Forever]")
end

os.exit(H.report("loot method (14 Dec)") and 0 or 1)
