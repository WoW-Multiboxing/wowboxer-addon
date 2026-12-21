-- #help 30 Nov – 1 Dec 2026 (v1.3.1-beta): "no signal" with no reason given.
-- 1) Yast: every character is called Yast (Era/TBC: Yast-RealmA/B/C; Forever: "Yast" + realm "And"/"Bee"/"Cee"). The
--    "our own message" check matched by name only, so each squad message looked like our own and was thrown away, and
--    each client took itself for the first Yast (the leader). Matching is realm-aware now when names are equal.
-- 2) MetaMikeVR: the team box said 1/3 while all three were on, and the followers' macros had no /assist: the
--    followers ran their own one-character squads (they led them). The panel, /wbx team, /wbx names and the Squad page
--    now say why per member, and a squad mismatch guard warns once with Send / Import.
-- 3) A follower whose macros lack /assist (option off, or macros not updated) gets a hint; a party order change still
--    moves /assist in the warlock's and priest's damage macros (Keep squad macros on the right member).
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function errors(ns)
  local n = {}
  for _, e in ipairs(ns.Core.db.log) do if e.l == "error" then n[#n + 1] = e.m end end
  return table.concat(n, " | ")
end
local function logHas(ns, pat) for _, e in ipairs(ns.Core.db.log) do if e.m:find(pat, 1, true) then return true end end return false end
local function joined(lines) return table.concat(lines, "\n") end

--- A party of clients. chars = {{name, realm, class, lead}}; opts.toc, opts.sender(c) (the CHAT_MSG_ADDON sender),
--- opts.knowsRealm (GetNormalizedRealmName works, Era). Each client sees the others as party1.. in list order.
local function cluster(chars, opts)
  local clients = {}
  for i, c in ipairs(chars) do
    local party, info, k = {}, {}, 0
    for j, o in ipairs(chars) do
      if j ~= i then
        k = k + 1
        party["party" .. k] = o.name
        info["party" .. k] = { class = o.class, race = "Human", level = 20, leader = o.lead, realm = o.realm }
      end
    end
    local W = Mock.new(H, { toc = opts.toc, spellbookStyle = opts.toc and opts.toc < 20000 and "classic" or nil, name = c.name,
      class = c.class, race = "Human", faction = "Alliance", level = 20, party = party, partyInfo = info })
    W.player.leader = c.lead == true
    if opts.knowsRealm then W.env.GetNormalizedRealmName = function() return c.realm end end
    local ns = H.loadAddon({ env = W.env })
    W.fire("ADDON_LOADED", "WoWBoxer")
    W.fire("PLAYER_LOGIN")
    ns.Core.cdb.guide = "done"
    for _, sp in ipairs(ns.Data.spells[c.class:lower()]) do if sp.level <= 20 and sp.gate ~= "talent" then W.known[sp.name] = true end end
    clients[i] = { W = W, ns = ns, c = c, sender = opts.sender(c) }
  end
  local function deliver(skip)
    for _ = 1, 80 do
      local any = false
      for _, from in ipairs(clients) do
        local list = from.W.sent
        from.W.sent = {}
        for _, m in ipairs(list) do
          any = true
          for _, to in ipairs(clients) do
            if to ~= from and not (skip and skip(from, to, m)) then to.W.fire("CHAT_MSG_ADDON", m.prefix, m.msg, m.chan, from.sender) end
          end
        end
      end
      for _, c in ipairs(clients) do c.W.flush() end
      if not any then
        local timers = 0
        for _, c in ipairs(clients) do timers = timers + #c.W.timers end
        if timers == 0 then return end
      end
    end
  end
  --- every client says who it is and what it does (as the heartbeat does)
  local function beat()
    for _, c in ipairs(clients) do
      c.ns.Team.lastId, c.ns.Team.lastIdAt = nil, nil
      c.ns.Team.sendId(true); c.ns.Team.send(true); c.ns.Team.sendReady(true)
    end
    deliver()
  end
  return clients, deliver, beat
end
--- The leader makes the squad from its party, sends it; the others Review and Import it.
local function shareSquad(clients, deliver)
  local A = clients[1]
  A.ns.UI.Open("squad")
  A.ns.SquadPages.addParty()
  local s = A.ns.Core.me()
  for _, c in ipairs(clients) do c.ns.Sync.queue = {}; c.ns.Sync.show() end
  H.ok(A.ns.Sync.sendSquad(s), "the leader sends the squad")
  deliver()
  for i = 2, #clients do
    local c = clients[i]
    c.ns.Sync.accept()
    c.ns.UI.panels.share.importBtn:Click()
  end
  return s
end
local function rowOf(rows, name, me)
  for _, r in ipairs(rows) do if r.name == name and (me == nil or r.me == me) then return r end end
end

-- ======================================================================== 1. Matching itself (realm-aware only on a tie)
do
  local W = Mock.new(H, { toc = 11509, spellbookStyle = "classic", name = "Yast", class = "PALADIN" })
  local ns = H.loadAddon({ env = W.env })
  local C = ns.Compat
  H.eq(C.fullKey("Yast-RealmB"), "yast realmb", "fullKey: Era Name-Realm")
  H.eq(C.fullKey("Yast", "Living Flame"), "yast livingflame", "fullKey: name + realm with a space")
  H.eq(C.fullKey("Yast And"), "yast and", "fullKey: Forever two-part sender")
  H.eq(C.fullKey("Yast", "And"), "yast and", "fullKey: Forever unit name + realm = the sender's key")
  H.eq(C.fullKey("Rip And-Realm"), "rip and", "fullKey: a two-part name keeps its own key")
  local list = { { name = "Yast" }, { name = "Yast", realm = "RealmB" }, { name = "Yast", realm = "RealmC" } }
  H.eq(C.findByName(list, "Yast-RealmB"), list[2], "Yast-RealmB finds the member with realm RealmB")
  H.eq(C.findByName(list, "Yast-RealmC"), list[3], "Yast-RealmC finds RealmC")
  H.eq(C.findByName(list, "Yast-RealmA"), list[1], "Yast-RealmA: the member without a realm (the others are ruled out)")
  H.eq(C.findByName({ list[2], list[3] }, "Yast-RealmA"), nil, "Yast-RealmA is neither RealmB nor RealmC")
  local f = { { name = "Yast" }, { name = "Yast", realm = "Bee" } }
  H.eq(C.findByName(f, "Yast Bee"), f[2], "Forever: sender Yast Bee = Yast of realm Bee")
  H.eq(C.findByName(f, "Yast And"), f[1], "Forever: sender Yast And = the Yast without a realm")
  local twins = { { name = "Yast" }, { name = "Yast" } }
  local hit, _, amb = C.findByName(twins, "Yast")
  H.ok(hit == twins[1] and amb == true, "two members with the same name and no realm: the first, flagged ambiguous")
  -- one match: unchanged (old squads)
  local one = { { name = "Dorin" } }
  H.eq(C.findByName(one, "Dorin-OtherRealm"), one[1], "a single match never checks the realm (as before)")
  local rr = { { name = "Rip And" }, { name = "Rip Bee" } }
  H.eq(C.findByName(rr, "Rip Bee"), rr[2], "two-part names: exact as before")
end

-- ======================================================================== 2. Yast on Era/TBC: Yast-RealmA/B/C
for _, game in ipairs({ { "Era", 11509 }, { "TBC", 20505 } }) do
  local tag = "[" .. game[1] .. " Yast] "
  local chars = { { name = "Yast", realm = "RealmA", class = "PALADIN", lead = true }, { name = "Yast", realm = "RealmB", class = "PRIEST" },
    { name = "Yast", realm = "RealmC", class = "MAGE" } }
  local clients, deliver, beat = cluster(chars, { toc = game[2], knowsRealm = true, sender = function(c) return c.name .. "-" .. c.realm end })
  local A, B, Cc = clients[1], clients[2], clients[3]
  -- the old "own message" check: every Yast looked like this character
  H.ok(A.ns.Compat.isMe("Yast-RealmA"), tag .. "isMe: our own echo")
  H.ok(not A.ns.Compat.isMe("Yast-RealmB"), tag .. "isMe: Yast-RealmB is not us (a party member)")
  local s = shareSquad(clients, deliver)
  local realms = {}
  for _, m in ipairs(s.members) do realms[#realms + 1] = m.name .. "/" .. tostring(m.realm) end
  H.eq(table.concat(realms, ","), "Yast/nil,Yast/RealmB,Yast/RealmC", tag .. "Use my party keeps the realms of the other Yasts")
  -- each client finds ITSELF, not the first Yast
  local _, meA = A.ns.Core.me()
  local _, meB = B.ns.Core.me()
  local _, meC = Cc.ns.Core.me()
  H.ok(meA and meA.leader and meA.cls == "paladin", tag .. "Yast-RealmA is the leader")
  H.ok(meB and not meB.leader and meB.cls == "priest" and meB.realm == "RealmB", tag .. "Yast-RealmB finds itself (priest, follower)")
  H.ok(meC and not meC.leader and meC.cls == "mage", tag .. "Yast-RealmC finds itself (mage, follower)")
  -- party slots: the right Yast
  H.eq(B.ns.Squad.unitOf(meA), "party1", tag .. "on B the leader (no realm saved) is party1")
  H.eq(B.ns.Squad.unitOf(B.ns.Core.me().members[3]), "party2", tag .. "on B Yast-RealmC is party2")
  H.eq(A.ns.Auto.member("Yast-RealmC", true), A.ns.Core.me().members[3], tag .. "automation: Yast-RealmC is the mage")
  H.eq(B.ns.Auto.member("Yast-RealmA", true), B.ns.Core.me().members[1], tag .. "automation on B: Yast-RealmA is the leader")
  -- the follower's macros take the leader's target
  B.ns.Core.sync({})
  local assists = 0
  for _, m in ipairs(B.W.char) do if m.name:match("^WBX [KS]%d") and m.body:find("[@party1target,harm", 1, true) then assists = assists + 1 end end
  H.ok(assists > 0, tag .. "B's damage macros take the leader's target (" .. assists .. ")")
  -- team status: everyone has a signal
  beat()
  for _, r in ipairs(A.ns.Team.rows()) do
    if not r.me then H.ok(r.st ~= nil, tag .. "leader's panel: " .. r.name .. " has a signal") end
  end
  local signals = 0
  for _, r in ipairs(B.ns.Squad.readiness()) do if not r.me and r.signal then signals = signals + 1 end end
  H.eq(signals, 2, tag .. "B's Squad page: both others have a signal")
  local names = joined(A.ns.Core.namesReport())
  H.ok(names:find("squad \"Yast\" realm \"RealmB\" -> party1, signal", 1, true), tag .. "/wbx names shows the realm: " .. names)
  H.ok(not names:find("two squad members match", 1, true), tag .. "/wbx names: no twins")
  for _, c in ipairs(clients) do H.eq(errors(c.ns), "", tag .. c.sender .. ": no errors") end
end

-- ======================================================================== 3. Yast on Forever: "Yast" + realm And/Bee/Cee, sender "Yast And"
do
  local tag = "[Forever Yast] "
  local chars = { { name = "Yast", realm = "And", class = "PALADIN", lead = true }, { name = "Yast", realm = "Bee", class = "PRIEST" },
    { name = "Yast", realm = "Cee", class = "WARLOCK" } }
  -- Forever: GetNormalizedRealmName does not give "Bee" [AFKLAR]; "me" is the Yast that is not in the party
  local clients, deliver, beat = cluster(chars, { sender = function(c) return c.name .. " " .. c.realm end })
  local A, B, Cc = clients[1], clients[2], clients[3]
  H.ok(not A.ns.Compat.isMe("Yast Bee"), tag .. "isMe: Yast Bee is a party member, not us")
  H.ok(A.ns.Compat.isMe("Yast And"), tag .. "isMe: our own echo")
  shareSquad(clients, deliver)
  local _, meB = B.ns.Core.me()
  local _, meC = Cc.ns.Core.me()
  H.ok(meB and meB.cls == "priest" and not meB.leader, tag .. "Yast Bee finds itself (not the leader)")
  H.ok(meC and meC.cls == "warlock" and not meC.leader, tag .. "Yast Cee finds itself")
  beat()
  for _, r in ipairs(A.ns.Team.rows()) do if not r.me then H.ok(r.st ~= nil, tag .. "leader's panel: " .. r.name .. " has a signal") end end
  for _, r in ipairs(Cc.ns.Team.rows()) do if not r.me then H.ok(r.st ~= nil, tag .. "Cee's panel: " .. r.name .. " has a signal") end end
  H.ok(not logHas(A.ns, "dropped WBX"), tag .. "nothing dropped")
  for _, c in ipairs(clients) do H.eq(errors(c.ns), "", tag .. c.sender .. ": no errors") end
end

-- ======================================================================== 4. MetaMikeVR: followers run their own one-character squads
do
  local tag = "[own squads] "
  local chars = { { name = "Mike", class = "PALADIN", lead = true }, { name = "Lokk", class = "WARLOCK" }, { name = "Prie", class = "PRIEST" } }
  local clients, deliver, beat = cluster(chars, { sender = function(c) return c.name end })
  local A, B, Cc = clients[1], clients[2], clients[3]
  A.ns.UI.Open("squad"); A.ns.SquadPages.addParty()
  -- the followers made their own squads (quick start: just themselves, as leader) and their macros
  for _, c in ipairs({ B, Cc }) do
    local s = c.ns.Core.me()
    if not s then c.ns.UI.Open("squad"); c.ns.SquadPages.addParty("x") end
    local s2, m2 = c.ns.Core.me()
    if s2 and #s2.members > 1 then
      -- keep it a one-character squad led by this character (what the reporter had)
      for i = #s2.members, 1, -1 do if s2.members[i] ~= m2 then table.remove(s2.members, i) end end
      m2.leader = true
    end
    c.ns.Core.sync({})
    H.ok(c.ns.Core.me() and select(2, c.ns.Core.me()).leader, tag .. c.c.name .. " leads its own squad (like the report)")
  end
  local noAssist = true
  for _, m in ipairs(B.W.char) do if m.name:match("^WBX [KS]%d") and m.body:find("\n/target [", 1, true) then noAssist = false end end
  H.ok(noAssist, tag .. "Lokk's macros have no target line (the reported symptom)")
  beat()
  -- the leader: no signal, and why
  local rows = A.ns.Team.rows()
  local rB = rowOf(rows, "Lokk", false)
  H.ok(rB and rB.st == nil, tag .. "Lokk: no signal (its squad is not active)")
  H.ok(rB and rB.flags[1][1] == "no signal: own squad", tag .. "panel flag says why: " .. tostring(rB and rB.flags[1][1]))
  H.ok(rB and rB.why[1][2]:find("has only itself", 1, true) and rB.why[1][2]:find("Send to my other characters", 1, true),
    tag .. "tooltip: " .. tostring(rB and rB.why[1][2]))
  local rep = joined(A.ns.Team.report())
  H.ok(rep:find("Prie: no signal: own squad", 1, true), tag .. "/wbx team names the reason per member:\n" .. rep)
  A.W.chat = {}
  A.W.env.SlashCmdList.WOWBOXER("team status")
  H.ok(A.W.chatHas("has only itself"), tag .. "/wbx team status prints the reasons")
  H.ok(A.ns.Core.db.settings.team ~= false, tag .. "/wbx team status keeps it on")
  H.ok(joined(A.ns.Core.namesReport()):find("no signal: Lokk runs WoWBoxer, but its squad there", 1, true), tag .. "/wbx names shows the reason")
  local ready = A.ns.Squad.readiness()
  H.ok(ready[2].why and ready[2].why[1][2]:find("has only itself", 1, true), tag .. "Squad page readiness carries the reason")
  -- the session card counts the same way
  H.ok(A.ns.Sync.sessionText():find("1/3 online", 1, true), tag .. "session card: 1/3 online (as reported)")
  -- the guard: warn once, with the right Fix on each side
  A.W.flush(); B.W.flush()
  local gA, gB = A.ns.Team.mismatch(), B.ns.Team.mismatch()
  H.ok(gA and gA.send == true and gA.text:find("Lokk uses another squad", 1, true), tag .. "leader: mismatch, Fix = Send: " .. tostring(gA and gA.text))
  H.ok(gB and gB.send == false and gB.text:find("Mike uses another squad", 1, true), tag .. "Lokk: mismatch, Fix = Import: " .. tostring(gB and gB.text))
  A.ns.Team.warned = nil
  A.ns.Team.guard()
  local pop = A.ns.UI.popup
  H.ok(pop and pop:IsShown() and pop.text:GetText():find("Squad mismatch", 1, true), tag .. "leader: one popup")
  H.eq(pop.btns[1]:GetText(), "Send squad", tag .. "leader's Fix: Send squad")
  pop:Hide()
  A.ns.Team.guard()
  H.ok(not pop:IsShown(), tag .. "the same state warns only once")
  B.ns.Team.warned = nil
  B.ns.Team.guard()
  H.eq(B.ns.UI.popup.btns[1]:GetText(), "Open Import", tag .. "follower's Fix: Open Import")
  B.ns.UI.popup:Hide()
  -- Fix on the leader: the squad goes out; the followers Review and Import
  for _, c in ipairs(clients) do c.ns.Sync.queue = {}; c.ns.Sync.show() end
  A.ns.UI.popup.btns[1]:Click()
  deliver()
  for _, c in ipairs({ B, Cc }) do
    H.ok(c.ns.Sync.frame and c.ns.Sync.frame:IsShown(), tag .. c.c.name .. ": Review card after Send")
    c.ns.Sync.accept()
    c.ns.UI.panels.share.importBtn:Click()
    local _, m = c.ns.Core.me()
    H.ok(m and not m.leader, tag .. c.c.name .. " is a follower after Import")
  end
  -- the follower's macros are older than WoWBoxer's now: the hint says so, until Update
  local h = B.ns.Squad.assistHint()
  H.ok(h and h.short == "macros need an update" and h.text:find("Update macros", 1, true), tag .. "Lokk: hint before Update: " .. tostring(h and h.text))
  local item
  for _, it in ipairs(B.ns.Checklist.items()) do if it.text:find("Leader's target", 1, true) then item = it end end
  H.ok(item and item.ok == false and item.fix and item.fix.label == "Update macros", tag .. "checklist: the hint with Update macros")
  local myRow = rowOf(B.ns.Team.rows(), "Lokk", true)
  H.ok(myRow and myRow.flags[#myRow.flags][1] == "macros need an update", tag .. "team panel: own row flags it")
  item.fix.fn()
  H.eq(B.ns.Squad.assistHint(), nil, tag .. "after Update macros: no hint")
  local got = 0
  for _, m in ipairs(B.W.char) do if m.name:match("^WBX [KS]%d") and m.body:find("[@party1target,harm", 1, true) then got = got + 1 end end
  H.ok(got > 0, tag .. "Lokk's damage macros now take Mike's target (" .. got .. ")")
  Cc.ns.Core.sync({})
  -- option off: the other hint
  local _, mC = Cc.ns.Core.me()
  mC.assist = false
  local h2 = Cc.ns.Squad.assistHint()
  H.ok(h2 and h2.short == "leader's target off" and h2.text:find("Take the leader's target is off", 1, true), tag .. "option off: the hint says so")
  mC.assist = nil
  -- everyone in the same squad now: 3/3 and no mismatch
  beat()
  local all = 0
  for _, r in ipairs(A.ns.Team.rows()) do if r.st then all = all + 1 end end
  H.eq(all, 3, tag .. "after Import: 3/3 report")
  H.eq(A.ns.Team.mismatch(), nil, tag .. "after Import: no mismatch")
  for _, c in ipairs(clients) do H.eq(errors(c.ns), "", tag .. c.c.name .. ": no errors") end
end

-- ======================================================================== 5. Other reasons: stranger, version, not in party, same name, two leaders
do
  local tag = "[reasons] "
  local chars = { { name = "Dorin", class = "PALADIN", lead = true }, { name = "Wowtwo", class = "PRIEST" }, { name = "Kaz", class = "MAGE" } }
  local clients, deliver, beat = cluster(chars, { toc = 11509, sender = function(c) return c.name .. "-Realm" end })
  local A, B, Cc = clients[1], clients[2], clients[3]
  shareSquad(clients, deliver)
  -- Kaz leaves A's squad on A only: Kaz still sends
  local sA = A.ns.Core.me()
  table.remove(sA.members, 3)
  beat()
  local st = A.ns.Team.strangers()
  H.ok(#st == 1 and st[1].name == "Kaz" and st[1].text:find("Kaz sends, but is not in this character's squad", 1, true), tag .. "stranger: " .. tostring(st[1] and st[1].text))
  local rs = rowOf(A.ns.Team.rows(), "Kaz")
  H.ok(rs and rs.stranger and rs.flags[1][1] == "not in squad", tag .. "panel: a stranger row 'not in squad'")
  H.ok(joined(A.ns.Team.report()):find("Kaz sends, but is not in this character's squad", 1, true), tag .. "/wbx team names the stranger")
  -- Kaz again in A's squad (with the same id) for the rest
  table.insert(sA.members, A.ns.State.newMember({ name = "Kaz", cls = "mage", role = "ranged", unit = "party1" }))
  -- an old WoWBoxer on Wowtwo: only readiness with its version, no status, no identity
  A.ns.Team.peers, A.ns.Team.ids = {}, {}
  A.W.fire("CHAT_MSG_ADDON", "WBX1", "R|1.2.0|0|1|1|0", "PARTY", "Wowtwo-Realm")
  local why = A.ns.Team.why(sA.members[2])
  H.ok(why[1] and why[1][2]:find("Wowtwo runs WoWBoxer 1.2.0, this one runs " .. A.ns.Team.version(), 1, true), tag .. "version: " .. tostring(why[1] and why[1][2]))
  -- nothing at all from Kaz
  A.ns.Compat.heard = {}
  local wk = A.ns.Team.why(sA.members[3])
  H.ok(wk[1] and wk[1][1] == "no WoWBoxer" and wk[1][2]:find("is WoWBoxer installed and enabled there", 1, true), tag .. "silence: " .. tostring(wk[1] and wk[1][2]))
  -- Kaz leaves the party
  A.W.party.party2, A.W.partyInfo.party2 = nil, nil
  local wn = A.ns.Team.why(sA.members[3])
  H.ok(wn[#wn][1] == "not in party" and wn[#wn][2]:find("Kaz is not in the party here", 1, true), tag .. "not in party: " .. tostring(wn[#wn][2]))
  -- two squad members with the same name and no realm
  local twin = A.ns.State.newMember({ name = "Wowtwo", cls = "rogue", unit = "party1" })
  table.insert(sA.members, twin)
  local wt = A.ns.Team.why(twin)
  H.ok(wt[1] and wt[1][1] == "same name" and wt[1][2]:find("Two squad members are called Wowtwo", 1, true), tag .. "twins: " .. tostring(wt[1] and wt[1][2]))
  H.ok(joined(A.ns.Core.namesReport()):find("two squad members match this name", 1, true), tag .. "/wbx names flags the twins")
  table.remove(sA.members)
  -- two leaders in the same squad
  local sB, meB = B.ns.Core.me()
  for _, m in ipairs(sB.members) do m.leader = m == meB end
  beat()
  A.W.flush()
  local g = A.ns.Team.mismatch()
  H.ok(g and g.text:find("Wowtwo leads too", 1, true), tag .. "two leaders: " .. tostring(g and g.text))
  H.ok(g and g.send == true, tag .. "two leaders: the party leader sends")
  local gB = B.ns.Team.mismatch()
  H.ok(gB and gB.text:find("Dorin leads too", 1, true) and gB.send == false, tag .. "two leaders, on Wowtwo: Import")
  for _, c in ipairs(clients) do H.eq(errors(c.ns), "", tag .. c.c.name .. ": no errors") end
end

-- ======================================================================== 6. Party order change: warlock and priest followers keep /assist on the leader
for _, cls in ipairs({ "WARLOCK", "PRIEST" }) do
  local tag = "[party order, " .. cls:lower() .. "] "
  local W = Mock.new(H, { name = "Zed", class = cls, race = "Human", level = 20,
    party = { party1 = "Rup", party2 = "Rip" },
    partyInfo = { party1 = { class = "MAGE", race = "Human", level = 20 }, party2 = { class = "PALADIN", race = "Human", level = 20, leader = true } } })
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  for _, s in ipairs(ns.Data.spells[cls:lower()]) do if s.level <= 20 and s.gate ~= "talent" then W.known[s.name] = true end end
  local s = ns.State.newSquad({ name = "Z", members = {
    { name = "Rip", cls = "paladin", race = "human", role = "tank", leader = true },
    { name = "Rup", cls = "mage", race = "human", role = "ranged", unit = "party1" },
    { name = "Zed", cls = cls:lower(), race = "human", unit = "party1" } } })
  ns.Core.db.squads = { s }; ns.Core.db.active = s.id
  ns.Core.cdb.guide = "done"
  W.flush()
  ns.Core.sync({})
  local function count(u)
    local n = 0
    for _, m in ipairs(W.char) do if m.name:match("^WBX [KS]%d") and m.body:find("[@" .. u .. "target,harm", 1, true) then n = n + 1 end end
    return n
  end
  local before = count("party2")
  H.ok(before > 0, tag .. "damage macros take the leader's target (party2): " .. before)
  H.eq(ns.Squad.assistHint(), nil, tag .. "no hint while it is right")
  W.party, W.partyInfo = { party1 = "Rip", party2 = "Rup" }, { party1 = { class = "PALADIN", race = "Human", level = 20, leader = true },
    party2 = { class = "MAGE", race = "Human", level = 20 } }
  W.fire("GROUP_ROSTER_UPDATE"); W.flush()
  H.eq(count("party1"), before, tag .. "after the party order change every target line points at party1")
  H.eq(count("party2"), 0, tag .. "and none at party2")
  H.eq(ns.Squad.assistHint(), nil, tag .. "no hint after the automatic fix")
  H.eq(errors(ns), "", tag .. "no errors")
end

os.exit(H.report("signal_dec1") and 0 or 1)
