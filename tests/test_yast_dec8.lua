-- #help 8 Dec 2026 (Yast, "signal problem", on 1.3.0-beta): five characters all called Yast on Forever, surnames
-- Doomslayer, Ashbringer, Graveprayer, Soulreaper, Spellbinder. The game reports the party units as "Yast" with the
-- surname as realm (party3: "Yast" realm "Ashbringer") and the addon-message sender as "Yast Ashbringer". Every squad
-- member showed "no signal" although 160 messages went out, and two followers lost the team box ("/wbx team" only
-- printed on/off). This proves 1.3.1: each client finds itself, everyone has a signal, the followers' team box is
-- back, and "/wbx team on" prints the reason (whyHidden). Also the upgrade path: a squad saved by 1.3.0 (five "Yast"
-- with no surname, the followers pointing at the leader's member) is repaired by the leader's Use my party + Send.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function errors(ns)
  local n = {}
  for _, e in ipairs(ns.Core.db.log) do if e.l == "error" then n[#n + 1] = e.m end end
  return table.concat(n, " | ")
end
local function logHas(ns, pat) for _, e in ipairs(ns.Core.db.log) do if e.m:find(pat, 1, true) then return true end end return false end

local YAST = {
  { name = "Yast", realm = "Doomslayer", class = "PALADIN", lead = true },
  { name = "Yast", realm = "Ashbringer", class = "PRIEST" },
  { name = "Yast", realm = "Graveprayer", class = "WARLOCK" },
  { name = "Yast", realm = "Soulreaper", class = "MAGE" },
  { name = "Yast", realm = "Spellbinder", class = "HUNTER" },
}

--- Five Forever clients in one party. Each sees the other four as party1..4: UnitName = "Yast", realm = the surname;
--- addon messages arrive from "Yast <Surname>". GetNormalizedRealmName does not give the surname [AFKLAR].
local function cluster(chars)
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
    local W = Mock.new(H, { name = c.name, class = c.class, race = "Human", faction = "Alliance", level = 20, party = party, partyInfo = info })
    W.player.leader = c.lead == true
    local ns = H.loadAddon({ env = W.env })
    W.fire("ADDON_LOADED", "WoWBoxer")
    W.fire("PLAYER_LOGIN")
    ns.Core.cdb.guide = "done"
    for _, sp in ipairs(ns.Data.spells[c.class:lower()]) do if sp.level <= 20 and sp.gate ~= "talent" then W.known[sp.name] = true end end
    clients[i] = { W = W, ns = ns, c = c, sender = c.name .. " " .. c.realm }
  end
  local function deliver()
    for _ = 1, 80 do
      local any = false
      for _, from in ipairs(clients) do
        local list = from.W.sent
        from.W.sent = {}
        for _, m in ipairs(list) do
          any = true
          for _, to in ipairs(clients) do
            if to ~= from then to.W.fire("CHAT_MSG_ADDON", m.prefix, m.msg, m.chan, from.sender) end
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
  local function beat()
    for _, c in ipairs(clients) do
      c.ns.Team.lastId, c.ns.Team.lastIdAt = nil, nil
      c.ns.Team.sendId(true); c.ns.Team.send(true); c.ns.Team.sendReady(true)
    end
    deliver()
  end
  return clients, deliver, beat
end
--- The leader makes the squad from its party and sends it; the four followers Review and Import.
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
    -- the squad's Review card (a session or mismatch card may be queued in front of it)
    local q = c.ns.Sync.queue
    for j = #q, 1, -1 do if q[j].kind == "squad" then table.insert(q, 1, table.remove(q, j)); break end end
    H.ok(q[1] and q[1].kind == "squad", "Review card for the squad on " .. c.sender)
    c.ns.Sync.accept()
    c.ns.UI.panels.share.importBtn:Click()
  end
  return s
end

--- Every follower: finds itself (its class, not the leader), all four others have a signal, the team box is active
--- and shown, and "/wbx team on" prints the whyHidden reason.
local function prove(clients, beat, tag)
  beat()
  for i, c in ipairs(clients) do
    local who = tag .. c.sender .. ": "
    local s, me = c.ns.Core.me()
    H.ok(me and me.cls == c.c.class:lower(), who .. "finds itself (" .. tostring(me and me.cls) .. ")")
    H.ok(me and (me.leader == true) == (i == 1), who .. (i == 1 and "is the leader" or "is a follower"))
    H.ok(s and #s.members == 5, who .. "squad of five")
    local sig, rows = 0, c.ns.Team.rows()
    for _, r in ipairs(rows) do if not r.me and r.st ~= nil then sig = sig + 1 end end
    H.eq(sig, 4, who .. "all four others have a signal in the team box")
    local ready = 0
    for _, r in ipairs(c.ns.Squad.readiness()) do if not r.me and r.signal then ready = ready + 1 end end
    H.eq(ready, 4, who .. "Squad page: four with a signal")
    H.ok(c.ns.Team.active(), who .. "team box active")
    H.eq(c.ns.Team.whyHidden(), "Shown while your squad is grouped.", who .. "whyHidden")
    c.W.chat = {}
    c.W.env.SlashCmdList.WOWBOXER("team on")
    H.ok(c.W.chatHas("Team status on%. Shown while your squad is grouped%."), who .. "/wbx team on prints the reason")
    if c.ns.TeamFrame and c.ns.TeamFrame.frame then
      if c.ns.TeamFrame.refresh then c.ns.TeamFrame.refresh() end
      H.ok(c.ns.TeamFrame.frame:IsShown(), who .. "the team box is on screen")
    end
    H.ok(not logHas(c.ns, "dropped WBX"), who .. "no message thrown away as our own")
    H.eq(errors(c.ns), "", who .. "no errors")
  end
end

-- ======================================================================== 1. Matching: "Yast" + surname, sender "Yast Surname"
do
  local W = Mock.new(H, { name = "Yast", class = "PRIEST" })
  local ns = H.loadAddon({ env = W.env })
  local C = ns.Compat
  H.eq(C.fullKey("Yast", "Ashbringer"), "yast ashbringer", "unit name + surname realm")
  H.eq(C.fullKey("Yast Ashbringer"), "yast ashbringer", "sender Yast Ashbringer: the same key")
  local list = { { name = "Yast" } }
  for i = 2, 5 do list[i] = { name = "Yast", realm = YAST[i].realm } end
  for i = 2, 5 do H.eq(C.findByName(list, "Yast " .. YAST[i].realm), list[i], "sender Yast " .. YAST[i].realm .. " finds its member") end
  H.eq(C.findByName(list, "Yast Doomslayer"), list[1], "Yast Doomslayer = the member without a surname (the leader)")
end

-- ======================================================================== 2. Fresh on 1.3.1: Use my party + Send + Import
do
  local tag = "[Yast x5, 1.3.1] "
  local clients, deliver, beat = cluster(YAST)
  local s = shareSquad(clients, deliver)
  local got = {}
  for _, m in ipairs(s.members) do got[#got + 1] = m.name .. "/" .. tostring(m.realm) end
  H.eq(table.concat(got, ","), "Yast/nil,Yast/Ashbringer,Yast/Graveprayer,Yast/Soulreaper,Yast/Spellbinder",
    tag .. "Use my party saves each surname")
  -- party slots on a follower: the leader is where Yast Doomslayer really is
  local B = clients[2]
  local _, meB = B.ns.Core.me()
  H.ok(meB.realm == "Ashbringer", tag .. "Ashbringer's own member carries its surname")
  B.ns.Core.sync({})
  local assists = 0
  for _, m in ipairs(B.W.char) do if m.name:match("^WBX [KS]%d") and m.body:find("[@party1target,harm", 1, true) then assists = assists + 1 end end
  H.ok(assists > 0, tag .. "Ashbringer's damage macros take the leader's target (party1): " .. assists)
  prove(clients, beat, tag)
end

-- ======================================================================== 3. Upgrade from 1.3.0: realm-less squad, followers point at the leader
do
  local tag = "[Yast x5, from 1.3.0] "
  local clients, deliver, beat = cluster(YAST)
  -- what 1.3.0 left behind: one squad of five "Yast" without surnames (made on the leader, imported everywhere),
  -- and every client cached the first Yast (the leader) as itself
  local A = clients[1]
  local old = A.ns.State.newSquad({ name = "Yast", members = {
    { name = "Yast", cls = "paladin", race = "human", role = "tank", leader = true },
    { name = "Yast", cls = "priest", race = "human", unit = "party1" },
    { name = "Yast", cls = "warlock", race = "human", unit = "party1" },
    { name = "Yast", cls = "mage", race = "human", unit = "party1" },
    { name = "Yast", cls = "hunter", race = "human", unit = "party1" } } })
  for _, c in ipairs(clients) do
    local copy = c.ns.State.newSquad({ name = old.name, members = old.members })
    copy.id = old.id
    for i, m in ipairs(copy.members) do m.id = old.members[i].id end
    c.ns.Core.db.squads = { copy }; c.ns.Core.db.active = copy.id
    c.ns.Core.cdb.squadId, c.ns.Core.cdb.memberId = copy.id, copy.members[1].id
  end
  -- the symptom as reported: on a follower the cached member is the leader (paladin), so its class is reset
  -- or the follower thinks it leads; WoWBoxer 1.3.1 must not stay there once the leader sends a fresh squad
  A.ns.Core.cdb.squadId, A.ns.Core.cdb.memberId = nil, nil
  A.ns.Core.db.squads = {}
  shareSquad(clients, deliver)
  prove(clients, beat, tag)
end

-- ======================================================================== 4. A stale cached member with surnames saved
do
  local tag = "[Yast x5, stale cache] "
  local clients, deliver, beat = cluster(YAST)
  shareSquad(clients, deliver)
  local B = clients[2]
  local s = B.ns.Core.me()
  -- the cache points at the leader's member (what 1.3.0 left on every follower)
  B.ns.Core.cdb.squadId, B.ns.Core.cdb.memberId = s.id, s.members[1].id
  local _, me = B.ns.Core.me()
  H.ok(me and me.realm == "Ashbringer" and not me.leader, tag .. "Ashbringer finds itself again, not the cached leader")
  H.eq(B.ns.Core.cdb.memberId, me and me.id, tag .. "the cache now holds its own member")
  H.eq(s.members[1].cls, "paladin", tag .. "the leader's member keeps its class")
  H.ok(logHas(B.ns, "same name: this character is the priest Yast (Ashbringer)"), tag .. "one log line says why")
  -- out of the party nothing can be told apart: the cache stays as it is
  local Cc = clients[3]
  local s3 = Cc.ns.Core.me()
  Cc.W.party, Cc.W.partyInfo = {}, {}
  Cc.ns.Core.cdb.memberId = s3.members[4].id
  local _, me3 = Cc.ns.Core.me()
  -- 18 Dec (Mille mor/far): the class tells them apart even solo – the warlock is the only warlock Yast
  H.eq(me3, s3.members[3], tag .. "solo: the only member of this class, not the cached mage")
  H.eq(s3.members[4].cls, "mage", tag .. "solo: the cached mage keeps its class")
  -- two of the same name and class, solo: nothing tells them apart, the cache stays (no guess)
  s3.members[4].cls = "warlock"
  Cc.ns.Core.cdb.memberId = s3.members[4].id
  local _, me4 = Cc.ns.Core.me()
  H.eq(me4, s3.members[4], tag .. "solo, same class: the cached member stays (no guess)")
end

os.exit(H.report("yast_dec8") and 0 or 1)
