-- Keep squad macros on the right member (owner, 1 Dec 2026; ns.PartySlots in Squad.lua): when the party order changes, WoWBoxer
-- edits the party units in its OWN existing WBX macros (out of combat, same names/buttons), or asks when the option is
-- off. Also: diag.partyMap, the follow chain hint and two-part names ("Rip And": Forever gives "Rip", realm "And").
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local INFO = {
  ["Rip"] = { class = "PALADIN", race = "Scourge", level = 20, realm = "And" },
  ["Rup"] = { class = "PRIEST", race = "Scourge", level = 20, realm = "And" },
  ["Rop"] = { class = "WARRIOR", race = "Scourge", level = 20, realm = "Bee" },
}
--- party order as a list of first names: {"Rup", "Rip"} → party1 = Rup, party2 = Rip
local function setParty(W, order)
  W.party, W.partyInfo = {}, {}
  for i, n in ipairs(order) do W.party["party" .. i] = n; W.partyInfo["party" .. i] = INFO[n] end
end
--- Rap (mage) in the squad Rip And (leader) → Rup And → Rap And
local function boot(order)
  local W = Mock.new(H, { name = "Rap", class = "MAGE", race = "Scourge", level = 20 })
  setParty(W, order)
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  for _, s in ipairs(ns.Data.spells.mage) do if s.level <= 20 and s.gate ~= "talent" then W.known[s.name] = true end end
  local s = ns.State.newSquad({ name = "R", members = {
    { name = "Rip And", cls = "paladin", race = "undead", role = "tank", leader = true },
    { name = "Rup And", cls = "priest", race = "undead", role = "healer", unit = "party1" },
    { name = "Rap And", cls = "mage", race = "undead", role = "ranged", unit = "party1" } } })
  ns.Core.db.squads = { s }; ns.Core.db.active = s.id
  ns.Core.cdb.guide = "done"
  W.flush()
  return W, ns, s
end
local function macro(W, name) for _, m in ipairs(W.char) do if m.name == name then return m end end end
local function body(W, name) local m = macro(W, name); return m and m.body end
--- every WBX macro body that uses a party unit, joined (to see that all of them moved)
local function partyBodies(W)
  local out = {}
  for _, m in ipairs(W.char) do if m.name:sub(1, 3) == "WBX" and m.body:find("party%d") then out[#out + 1] = m.name .. "=" .. m.body end end
  return out
end
local function roster(W) W.fire("GROUP_ROSTER_UPDATE"); W.flush() end
local function errors(ns)
  local n = {}
  for _, e in ipairs(ns.Core.db.log) do if e.l == "error" then n[#n + 1] = e.m end end
  return table.concat(n, " | ")
end
local function assistsDamage(W, unit)
  local n = 0
  for _, m in ipairs(W.char) do
    if m.name:match("^WBX [KSC]%d") and m.body:find("\n/target [@mouseover,harm,nodead][@" .. unit .. "target,harm", 1, true) then n = n + 1 end
  end
  return n
end

-- ------------------------------------------------------------------ party reordered on one window
local W, ns, s = boot({ "Rup", "Rip" })
local Core, PS = ns.Core, ns.PartySlots
H.ok(PS.on(), "the option is on by default")
Core.sync({})
H.eq(body(W, "WBX Follow"), "/follow party1", "start: Follow (line) follows Rup (party1)")
H.eq(body(W, "WBX FollowLead"), "/follow party2", "start: Follow leader follows Rip (party2)")
H.eq(body(W, "WBX Assist"), "/assist party2", "start: Assist assists Rip (party2)")
local dmg = assistsDamage(W, "party2")
H.ok(dmg > 0, "start: damage macros take the leader's target through party2 (" .. dmg .. ")")
W.addMacro("MyFollow", "/follow party1", true) -- not ours: never touched
local follow = macro(W, "WBX Follow")
local slot
for i = 1, 120 do if W.slotMacroName(i) == "WBX Follow" then slot = i end end
local created = W.calls.CreateMacro or 0
local icon = follow.icon

-- a fixed party: nothing is written
local edits = W.calls.EditMacro or 0
roster(W)
H.eq(W.calls.EditMacro or 0, edits, "fixed party: a roster event writes nothing")

-- the party is formed in another order
W.chat = {}
setParty(W, { "Rip", "Rup" })
roster(W)
H.eq(body(W, "WBX Follow"), "/follow party2", "reordered: Follow (line) now follows Rup as party2")
H.eq(body(W, "WBX FollowLead"), "/follow party1", "reordered: Follow leader now party1")
H.eq(body(W, "WBX Assist"), "/assist party1", "reordered: Assist now party1")
H.eq(assistsDamage(W, "party1"), dmg, "reordered: every damage macro's target line moved to party1")
H.eq(assistsDamage(W, "party2"), 0, "reordered: no damage macro assists party2 any more")
H.ok(macro(W, "WBX Follow") == follow and follow.icon == icon, "same macro, same icon")
H.eq(W.slotMacroName(slot), "WBX Follow", "same action button")
H.eq(W.calls.CreateMacro or 0, created, "nothing created")
H.eq(body(W, "MyFollow"), "/follow party1", "a macro without the WBX prefix is never touched")
local line
for _, c in ipairs(W.chat) do if c:find("Party order changed", 1, true) then line = (line and (line .. " || ") or "") .. c end end
H.ok(line ~= nil and not line:find(" || ", 1, true), "one chat line: " .. tostring(line))
H.ok(line and line:find("Follow now uses party2 (Rup And)", 1, true), "the line names Follow's new unit and member")
H.ok(line and line:find("Follow leader, Assist, Wand and " .. dmg .. " damage macros now use party1 (Rip And)", 1, true), "the line names Assist's new unit and member: " .. tostring(line))
H.eq(Core.compute().macros.changes, 0, "after the fix nothing is left to update")
local _, me = Core.me()
H.eq(me.lineUnit, "party2", "the line slot is saved")
H.eq(ns.Squad.lineHint(), nil, "no checklist hint left")

-- ------------------------------------------------------------------ combat: queued until it ends
W.chat = {}
W.combat = true
setParty(W, { "Rup", "Rip" })
roster(W)
H.eq(body(W, "WBX Follow"), "/follow party2", "in combat: nothing written")
H.ok(W.chatHas("waiting until combat ends"), "in combat: queued with the usual line")
W.combat = false
W.fire("PLAYER_REGEN_ENABLED")
H.eq(body(W, "WBX Follow"), "/follow party1", "after combat: Follow fixed")
H.eq(body(W, "WBX Assist"), "/assist party2", "after combat: Assist fixed")

-- ------------------------------------------------------------------ a member leaving and rejoining
setParty(W, { "Rup" }) -- the leader leaves
roster(W)
H.eq(body(W, "WBX Follow"), "/follow party1", "leader gone: Follow (line) still follows Rup")
H.eq(body(W, "WBX Assist"), "/assist party2", "leader gone: Assist is not pointed at someone else (party2 is empty)")
setParty(W, { "Rup", "Rop", "Rip" }) -- back as party3, a stranger in party2
roster(W)
H.eq(body(W, "WBX Assist"), "/assist party3", "leader rejoined as party3: Assist follows")
H.eq(body(W, "WBX Follow"), "/follow party1", "Follow (line) unchanged")
setParty(W, { "Rip", "Rop" }) -- Rup leaves: Follow (line) keeps the saved slot, the leader moved
roster(W)
H.eq(body(W, "WBX Assist"), "/assist party1", "Rup gone, leader now party1: Assist follows")
H.eq(body(W, "WBX Follow"), "/follow party1", "Rup gone: Follow (line) keeps its saved slot (never a stranger's unit)")
setParty(W, { "Rip", "Rop", "Rup" })
roster(W)
H.eq(body(W, "WBX Follow"), "/follow party3", "Rup back as party3: Follow (line) follows")

-- ------------------------------------------------------------------ a leader swap (squad leader becomes Rup)
s.members[1].leader, s.members[1].unit = false, "party1"
s.members[2].leader = true
roster(W)
H.eq(body(W, "WBX Assist"), "/assist party3", "leader swap: Assist now assists Rup (party3)")
H.eq(body(W, "WBX Follow"), "/follow party1", "leader swap: Follow (line) follows Rip, now ahead in the line")
H.eq(errors(ns), "", "no errors so far")
s.members[2].leader = false
s.members[1].leader = true

-- ------------------------------------------------------------------ option off: a popup instead
PS.set(false)
H.ok(not PS.on() and Core.cdb.keepUnits == false, "option off is saved per character")
roster(W) -- back to the old leader: the macros are out of place now
local before = body(W, "WBX Assist")
H.eq(before, "/assist party3", "option off: nothing written")
local pop = ns.UI.popup
H.ok(pop and pop:IsShown(), "option off: a popup")
local txt = pop and pop.text:GetText() or ""
H.ok(txt:find("The party order changed", 1, true) and txt:find("Assist", 1, true) and txt:find("point at Rup", 1, true), "popup names who they point at: " .. txt)
H.eq(Core.db.diag[Core.charKey].partyMap.mismatch > 0, true, "diag.partyMap counts the mismatches")
pop:Hide()
roster(W)
H.ok(not pop:IsShown(), "the same state asks only once")
PS.asked = nil
roster(W)
pop.btns[1]:Click()
H.eq(body(W, "WBX Assist"), "/assist party1", "Fix now fixes it")
H.eq(Core.db.diag[Core.charKey].partyMap.mismatch, 0, "diag.partyMap: no mismatch after the fix")
PS.set(true)

-- ------------------------------------------------------------------ diag.partyMap
local pm = Core.db.diag[Core.charKey].partyMap
H.eq(pm.party.party1, "Rip And", "partyMap: party1 with its two-part name")
H.eq(pm.party.party2, "Rop Bee", "partyMap: party2")
local fe
for _, e in ipairs(pm.macros) do if e.name == "WBX Follow" then fe = e end end
H.ok(fe and fe.units == "party3" and fe.who == "Rup And" and fe.ok == true, "partyMap: WBX Follow → party3 = Rup And")
H.ok(#Core.db.diag[Core.charKey].partyHist > 0, "partyHist keeps the party orders")
Core.selftest(true)
H.ok(Core.db.diag[Core.charKey].partyMap and #Core.db.diag[Core.charKey].partyHist > 0, "the login selftest keeps partyMap and the history")
H.eq(errors(ns), "", "no errors")

-- ------------------------------------------------------------------ two-part names: same first name, other last name
do
  local W2 = Mock.new(H, { name = "Rap", class = "MAGE" })
  W2.party = { party1 = "Rip", party2 = "Rip" }
  W2.partyInfo = { party1 = INFO.Rop and { class = "WARRIOR", realm = "Bee" }, party2 = INFO.Rip }
  local ns2 = H.loadAddon({ env = W2.env })
  H.eq(ns2.Compat.partyUnitOf("Rip And"), "party2", "Rip And is party2 even with Rip Bee in party1")
  H.eq(ns2.Compat.partyUnitOf("Rip Bee"), "party1", "Rip Bee is party1")
end

-- ------------------------------------------------------------------ the follow chain
do
  W.env.UnitIsDeadOrGhost = function(u) return u == "party3" end
  local hit
  for _, it in ipairs(ns.Checklist.items()) do if it.text:find("Follow line breaks", 1, true) then hit = it end end
  H.ok(hit and hit.text:find("Rup And is dead", 1, true) and hit.hint:find("press Follow leader", 1, true), "checklist: the line breaks when the member ahead is dead")
  W.env.UnitIsDeadOrGhost = nil
  local ok
  for _, it in ipairs(ns.Checklist.items()) do if it.text:find("you follow Rup And", 1, true) then ok = it end end
  H.ok(ok and ok.hint:find("dead, not following or out of range", 1, true), "checklist: the hint explains the chain")
end

-- ------------------------------------------------------------------ the Setup tick
ns.UI.Open("setup")
local p = ns.UI.panels.setup
H.ok(p.keepUnits and p.keepUnits:GetChecked() == true, "Setup: Keep party slots ticked")
p.keepUnits:Click()
H.ok(not PS.on(), "Setup: untick turns it off")
p.keepUnits:Click()
H.ok(PS.on(), "Setup: tick turns it on again")
H.eq(errors(ns), "", "no errors at the end")

os.exit(H.report("partyslots") and 0 or 1)
