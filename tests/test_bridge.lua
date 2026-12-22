-- The bridge for the window app (docs/bridge.md): character, class, level, faction, squad slot and the per-character
-- list. Run: lua tests/test_bridge.lua
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function boot(opts)
  local W = Mock.new(H, opts)
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  return W, ns
end
local function squad(ns)
  local s = ns.State.newSquad({ name = "R", members = {
    { name = "Rip", cls = "paladin", role = "tank", leader = false, unit = "party1" },
    { name = "Rup", cls = "priest", role = "healer", leader = true },
    { name = "Rap", cls = "mage", role = "ranged", unit = "party1" } } })
  ns.Core.db.squads = { s }; ns.Core.db.active = s.id
  return s
end

-- 1. no squad: name, realm, class, level, faction; slot nil
do
  local W, ns = boot({ name = "Rap", class = "MAGE", level = 20, faction = "Alliance" })
  ns.Core.db.squads = {}
  W.fire("PLAYER_LOGOUT")
  local b = ns.Core.db.bridge
  H.eq(b.version, 1, "version 1")
  H.eq(b.character, "Rap", "character"); H.eq(b.realm, "Realm", "realm")
  H.eq(b.class, "MAGE", "class upper case"); H.eq(b.level, 20, "level"); H.eq(b.faction, "alliance", "faction")
  H.eq(b.slot, nil, "no squad: no slot")
  H.eq(b.last, "Rap-Realm", "last = Name-Realm")
  local e = b.chars["Rap-Realm"]
  H.ok(e and e.name == "Rap" and e.class == "MAGE" and e.level == 20 and e.slot == nil and e.lastSeen, "chars entry")
  H.ok(type(b.updated) == "number", "updated")
end

-- 2. in a squad: slot = place in the follow line (leader first), also when the leader is not the first member
do
  local W, ns = boot({ name = "Rap", class = "MAGE", level = 20 })
  local s = squad(ns)
  ns.Core.changed()
  local b = ns.Core.db.bridge
  H.eq(b.slot, 3, "the second follower is slot 3"); H.eq(b.squadSize, 3, "squad size")
  H.eq(b.chars["Rap-Realm"].slot, 3, "chars entry has the slot")
  -- the squad order changes: the bridge follows without a logout
  ns.State.moveMember(s, 3, 1); ns.Core.changed()
  H.eq(b.slot, 2, "moved before Rip: first follower = slot 2")
  -- this character becomes the leader
  for _, m in ipairs(s.members) do m.leader = (m.name == "Rap") end
  ns.Core.changed()
  H.eq(ns.Core.db.bridge.slot, 1, "leader = slot 1")
end

-- 3. level up reaches the bridge with the event's level (UnitLevel can lag)
do
  local W, ns = boot({ name = "Rap", class = "MAGE", level = 20 })
  W.fire("PLAYER_LEVEL_UP", 21)
  H.eq(ns.Core.db.bridge.level, 21, "level from PLAYER_LEVEL_UP")
  H.eq(ns.Core.db.bridge.chars["Rap-Realm"].level, 21, "chars entry level")
end

-- 4. one file per account: other characters stay in chars, the oldest go past the cap; bar fields untouched by updates
do
  local W, ns = boot({ name = "Rap", class = "MAGE", level = 20 })
  local b = ns.Core.db.bridge
  b.chars["Old-Realm"] = { name = "Old", realm = "Realm", class = "WARRIOR", level = 5, lastSeen = 1 }
  b.barFit, b.barScale = "addon", 0.8
  ns.Core.writeBridge("update")
  H.ok(b.chars["Old-Realm"] ~= nil, "another character kept")
  H.eq(b.barFit, "addon", "barFit unchanged by an update"); H.eq(b.barScale, 0.8, "barScale unchanged")
  for i = 1, ns.Core.BRIDGE_CHARS do b.chars["C" .. i .. "-Realm"] = { name = "C" .. i, lastSeen = 100 + i } end
  ns.Core.writeBridge("update")
  local n = 0
  for _ in pairs(b.chars) do n = n + 1 end
  H.eq(n, ns.Core.BRIDGE_CHARS, "capped")
  H.eq(b.chars["Old-Realm"], nil, "the oldest went"); H.ok(b.chars["Rap-Realm"] ~= nil, "this character stays")
end

H.report("bridge")
