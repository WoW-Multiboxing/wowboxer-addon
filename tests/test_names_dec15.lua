-- WS-H, 15 Dec 2026: the nine players waiting for v1.3.1. On Forever UnitName gives "Serasi" + realm "Dawnstar" (the
-- surname), also for the player itself. Squads that hold the full name got the surname again as a realm every time the
-- Squad page opened in a party: "/invite Serasi Dawnstar-Dawnstar" (Zephyr Nightwind, LDNRob), "/invite The
-- Blesser-Blesser" (Cristian). Here: every way a name gets into a squad, three sessions, always the same macro text.
-- Also an alt with the leader's first name (Twiks, "already in the squad") and a bare /wbx team (Contorted).
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function errors(ns)
  local n = {}
  for _, e in ipairs(ns.Core.db.log) do if e.l == "error" then n[#n + 1] = e.m end end
  return table.concat(n, " | ")
end
--- One session of chars[i] in a party with the others; db/cdb = the SavedVariables of the session before.
local function session(chars, i, db, cdb, solo)
  local party, info, k = {}, {}, 0
  for j, o in ipairs(chars) do
    if j ~= i and not solo then
      k = k + 1
      party["party" .. k] = o.name
      info["party" .. k] = { class = o.class, race = "Human", level = 20, leader = j == 1, realm = o.realm }
    end
  end
  local c = chars[i]
  local W = Mock.new(H, { name = c.name, class = c.class, race = "Human", faction = "Alliance", level = 20, party = party, partyInfo = info })
  W.player.realm, W.player.leader = c.realm, i == 1
  if db then W.env.WoWBoxerDB, W.env.WoWBoxerCharDB = db, cdb end
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  ns.Core.cdb.guide = "done"
  for _, sp in ipairs(ns.Data.spells[c.class:lower()]) do if sp.level <= 20 and sp.gate ~= "talent" then W.known[sp.name] = true end end
  return W, ns
end
--- What the player does in a session: opens the Squad page (it reads the party), the party changes, macros update.
local function play(W, ns)
  W.fire("GROUP_ROSTER_UPDATE"); W.flush()
  ns.UI.Open("squad"); ns.UI.Refresh()
  ns.Core.sync({}); W.flush()
end
--- The bodies of every WBX macro on the client, by name (character and general macros).
local function bodies(W)
  local t = {}
  for _, list in ipairs({ W.char, W.account or {} }) do for _, m in ipairs(list) do if m.name:match("^WBX") then t[m.name] = m.body end end end
  return t
end

local SERASI = { name = "Serasi", realm = "Dawnstar", class = "PRIEST" }
local BLESSER = { name = "The", realm = "Blesser", class = "PALADIN" }
local ZEPHYR = { name = "Zephyr", realm = "Nightwind", class = "WARRIOR" }
local CHARS = { ZEPHYR, SERASI, BLESSER }
local WANT = "/invite Serasi-Dawnstar\n/invite The-Blesser"

-- ======================================================================== 1. the invite text itself, every stored form
do
  local _, ns = session(CHARS, 1)
  local I = ns.Macros.inviteName
  for _, c in ipairs({ { "Serasi", "Dawnstar", "Serasi-Dawnstar" }, { "The", "Blesser", "The-Blesser" } }) do
    local full = c[1] .. " " .. c[2]
    H.eq(I({ name = c[1], realm = c[2] }), c[3], full .. ": first name + surname as realm")
    H.eq(I({ name = full }), c[3], full .. ": full name")
    H.eq(I({ name = full, realm = c[2] }), c[3], full .. ": full name and the surname again (1.3.0 squads)")
    H.eq(ns.State.newMember({ name = full, cls = "priest", realm = c[2] }).realm, nil, full .. ": the second surname is dropped on load")
  end
  H.eq(I({ name = "Metamike Lock", realm = "Mage" }), "Metamike-Lock", "MetaMikeVR: another member's surname as realm is dropped")
  H.eq(I({ name = "Dorin", realm = "Auberdine" }), "Dorin-Auberdine", "Era Name-Realm unchanged")
  H.eq(I({ name = "Dorin" }), "Dorin", "Era same realm unchanged")
  H.eq(ns.State.cleanRealm("Lynk\195\184de"), "Lynk\195\184de", "a surname with other letters than a-z is kept on load")
  H.eq(ns.State.cleanRealm("Bad|Realm"), nil, "markup is still refused")
end

-- ======================================================================== 2. three sessions, every way into the squad
local function fullSquad(ns, bad)
  local s = ns.State.newSquad({ name = "Dawn", faction = "alliance", members = {
    { name = "Zephyr Nightwind", cls = "warrior", race = "human", role = "tank", leader = true },
    { name = "Serasi Dawnstar", cls = "priest", race = "human", role = "healer", unit = "party1" },
    { name = "The Blesser", cls = "paladin", race = "human", unit = "party2" } } })
  if bad then for i, r in ipairs({ "Nightwind", "Dawnstar", "Blesser" }) do s.members[i].realm = r end end -- as 1.3.0 saved it
  ns.Core.db.squads = { s }; ns.Core.db.active = s.id
end
local WAYS = {
  { "Use my party", function(ns) ns.UI.Open("squad"); ns.SquadPages.addParty() end },
  { "full names typed", function(ns) fullSquad(ns) end },
  { "a squad saved by 1.3.0 with the surname twice", function(ns) fullSquad(ns, true) end },
  { "Add by name", function(ns)
    ns.Core.ensureMe()
    H.ok(ns.SquadPages.addByName("Serasi Dawnstar", "priest"), "Serasi Dawnstar is added by name")
    H.ok(ns.SquadPages.addByName("The Blesser", "paladin"), "The Blesser is added by name")
    H.ok(not ns.SquadPages.addByName("The Blesser", "paladin"), "and not twice")
  end },
}
for _, way in ipairs(WAYS) do
  local db, cdb, first
  for n = 1, 3 do
    local tag = "[" .. way[1] .. ", session " .. n .. "] "
    local W, ns = session(CHARS, 1, db, cdb)
    if n == 1 then way[2](ns) end
    play(W, ns)
    local s, me = ns.Core.me()
    H.eq(s and #s.members, 3, tag .. "three members")
    H.ok(me and me.leader and me.cls == "warrior", tag .. "Zephyr finds itself")
    H.eq(ns.Macros.inviteBodies(s, me)[1], WANT, tag .. "the invite text")
    local b = bodies(W)
    H.eq(b["WBX Invite"], WANT, tag .. "the Invite macro in the game")
    for name, body in pairs(b) do
      H.ok(not body:find("Dawnstar.*[%- ]Dawnstar") and not body:find("Blesser.*[%- ]Blesser"), tag .. name .. ": no surname twice")
    end
    H.eq(ns.Squad.unitOf(s.members[2]), "party1", tag .. "Serasi is party1")
    H.eq(ns.Squad.unitOf(s.members[3]), "party2", tag .. "The Blesser is party2 (not skipped)")
    -- a target picked by name in the macro editor ("skipped (not in your party)", Cristian)
    H.eq(ns.Override.unitFor({ who = "member", name = "The Blesser" }, { squad = s, me = me }), "party2", tag .. "macro target The Blesser")
    -- Invite squad (automation) uses the same name
    H.eq(ns.Macros.inviteName(s.members[3]), "The-Blesser", tag .. "the automatic invite")
    -- the share string carries no second surname
    local res = ns.Core.importString(ns.Core.exportString())
    H.ok(res ~= nil, tag .. "the squad exports and reads back")
    if n == 1 then first = b
    else
      local diff = {}
      for name, body in pairs(first) do if b[name] ~= body then diff[#diff + 1] = name end end
      H.eq(table.concat(diff, ","), "", tag .. "every macro as in session 1")
      local ctx = ns.Core.compute()
      H.eq(ctx and ctx.macros.counts.update, 0, tag .. "nothing to update")
    end
    H.eq(errors(ns), "", tag .. "no errors")
    W.fire("PLAYER_LOGOUT")
    db, cdb = W.env.WoWBoxerDB, W.env.WoWBoxerCharDB
    if n < 3 then -- the macros live on the server: carry them over
      local keep = { W.char, W.account }
      local old = session
      session = function(...) -- luacheck: ignore
        session = old
        local W2, ns2 = old(...)
        for _, m in ipairs(keep[1]) do W2.addMacro(m.name, m.body, true) end
        for _, m in ipairs(keep[2] or {}) do W2.addMacro(m.name, m.body, false) end
        return W2, ns2
      end
    end
  end
end

-- ======================================================================== 3. a follower: Serasi and The find themselves, relog alone
for i = 2, 3 do
  local W, ns = session(CHARS, i)
  fullSquad(ns, true)
  play(W, ns)
  local _, me = ns.Core.me()
  local who = CHARS[i].name .. " " .. CHARS[i].realm
  H.eq(me and me.name, who, who .. " finds itself")
  W.fire("PLAYER_LOGOUT")
  local W2, ns2 = session(CHARS, i, W.env.WoWBoxerDB, W.env.WoWBoxerCharDB, true)
  play(W2, ns2)
  local _, me2 = ns2.Core.me()
  H.eq(me2 and (me2.name .. "/" .. tostring(me2.realm)), who .. "/nil", who .. " after a relog alone")
  H.ok(ns2.Compat.isMe(who), who .. ": its own message is its own")
end

-- ======================================================================== 4. Twiks: alts with the leader's first name
do
  local T = { { name = "Twiks", realm = "Alpha", class = "WARRIOR" }, { name = "Twiks", realm = "Beta", class = "PRIEST" }, { name = "Twiks", realm = "Gamma", class = "MAGE" } }
  local W, ns = session(T, 1)
  ns.Core.ensureMe()
  H.eq(#ns.SquadPages.partyMissing(ns.Core.me()), 2, "both alts are offered (Use my party), not taken for the leader")
  ns.UI.Open("squad"); ns.SquadPages.addParty()
  local s, me = ns.Core.me()
  H.eq(#s.members, 3, "Use my party adds both")
  H.eq(ns.Macros.inviteBodies(s, me)[1], "/invite Twiks-Beta\n/invite Twiks-Gamma", "and the invite macro names both")
  H.ok(not ns.Compat.isMe("Twiks Beta") and ns.Compat.isMe("Twiks Alpha"), "messages of the alts are not our own")
  -- not grouped: typed by name
  local _, ns2 = session(T, 1, nil, nil, true)
  ns2.Core.ensureMe()
  local m, why = ns2.SquadPages.addByName("Twiks Beta", "priest")
  H.ok(m, "Twiks Beta can be added by name (" .. tostring(why) .. ")")
  H.ok(not ns2.Compat.isMe("Twiks Beta"), "alone too: not our own message")
  local m2 = ns2.SquadPages.addByName("Twiks Alpha", "warrior")
  H.eq(m2, nil, "the character itself is still already in the squad")
  H.eq(errors(ns) .. errors(ns2), "", "Twiks: no errors")
  H.ok(W ~= nil, "ran")
end

-- ======================================================================== 5. a bare /wbx team prints, never switches
do
  local W, ns = session(CHARS, 1)
  fullSquad(ns); play(W, ns)
  local function say(cmd) W.chat = {}; W.env.SlashCmdList.WOWBOXER(cmd); return table.concat(W.chat, "\n") end
  local out = say("team")
  H.ok(ns.Team.enabled() and ns.TeamFrame.frame:IsShown(), "/wbx team: still on, the box still shows")
  H.ok(out:find("Team status is on. Shown while your squad is grouped. Switch: /wbx team off.", 1, true), "on: " .. out)
  H.ok(out:find("Serasi Dawnstar", 1, true), "one line per character")
  say("team off")
  out = say("team")
  H.ok(not ns.Team.enabled(), "/wbx team while off: still off")
  H.ok(out:find("Team status is off: nothing is sent or shown. Switch: /wbx team on.", 1, true), "off: " .. out)
  say("team on")
  W.party, W.partyInfo = {}, {}
  out = say("team")
  H.ok(ns.Team.enabled() and out:find("It shows once your squad is in a party together.", 1, true), "not grouped: the reason")
  local _, n = out:gsub("once your squad is in a party together", "")
  H.eq(n, 1, "the reason is printed once")
  H.ok(say("team status"):find("Team status is on", 1, true), "/wbx team status is the same")
end

os.exit(H.report("names_dec15") and 0 or 1)
