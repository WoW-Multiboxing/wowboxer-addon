-- Chain quests wait on every character (owner, 14 Dec 2026). The leader already waited until everybody had turned in
-- the first quest; a follower that turned in accepted the next quest at once, so when it started an escort or event
-- the followers who had not turned in yet missed it. Now:
-- 1. every character sends QT on its own turn-in and records every squad member's turn-in;
-- 2. a quest offered right after this character's turn-in waits on leader and followers alike until every squad
--    member in the party has turned in (at most CHAIN_WAIT), with the same "Waiting for ... to turn in." line;
-- 3. escorts and events (probe or remembered from QUEST_ACCEPT_CONFIRM) are accepted by no one; the leader gets
--    "Everyone has turned in, accept X now." with a sound, the followers join through QUEST_ACCEPT_CONFIRM;
-- 4. a follower that still has the previous quest when the leader starts the escort gets "Turn in X first, ...".
-- Squads of three and five, every turn-in order, a late one and the timeout, a closed window, Shift, a stranger.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

--- A squad: names[1] leads. Every character is its own client with its own addon; messages go over a bus.
local function squad(names, extraParty)
  local S = { names = names, chars = {}, by = {}, t = 1000 }
  for i, me in ipairs(names) do
    local party, info, k = {}, {}, 0
    for j, n in ipairs(names) do
      if j ~= i then k = k + 1; party["party" .. k] = n; info["party" .. k] = { class = j == 1 and "PALADIN" or "PRIEST", race = "Scourge", level = 20 } end
    end
    if extraParty then k = k + 1; party["party" .. k] = extraParty; info["party" .. k] = { class = "WARRIOR", race = "Orc", level = 20 } end
    local W = Mock.new(H, { name = me, class = i == 1 and "PALADIN" or "PRIEST", race = "Scourge", level = 20, party = party, partyInfo = info })
    local ns = H.loadAddon({ env = W.env })
    W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
    local members = {}
    for j, n in ipairs(names) do members[j] = { name = n, cls = j == 1 and "paladin" or "priest", race = "undead", role = j == 1 and "tank" or "healer", leader = j == 1 } end
    local sq = ns.State.newSquad({ name = "Squad", members = members })
    ns.Core.db.squads = { sq }; ns.Core.db.active = sq.id
    W.did, W.onScreen, W.sounds, W.read = {}, {}, 0, 0
    for _, fn in ipairs({ "AcceptQuest", "ConfirmAcceptQuest", "GetQuestReward", "StaticPopup_Hide", "QuestLogPushQuest" }) do
      W.env[fn] = function(a) W.did[#W.did + 1] = fn .. "(" .. tostring(a) .. ")" .. "@" .. tostring(W.qid); return true end
    end
    W.env.PlaySound = function() W.sounds = W.sounds + 1 end
    W.env.C_QuestLog, W.env.C_GossipInfo = nil, nil
    W.inLog = {}  -- quest id -> title: this character's quest log
    W.env.C_QuestLog = {
      IsOnQuest = function(q) return W.inLog[q] ~= nil end,
      GetTitleForQuestID = function(q) return W.inLog[q] end,
      GetQuestTagInfo = function(q) if S.escortTag and S.escortTag[q] then return { tagID = 84, tagName = "Escort" } end return nil end,
    }
    W.env.GetNumQuestChoices = function() return 0 end
    W.env.UIErrorsFrame = W.env.CreateFrame("Frame")
    W.env.UIErrorsFrame.AddMessage = function(_, t) W.onScreen[#W.onScreen + 1] = t end
    local oldUN = W.env.UnitName
    W.env.UnitIsPlayer = function(u) if u == "questnpc" then return false end return true end
    W.env.UnitName = function(u) if u == "questnpc" then return "Quest giver" end return oldUN(u) end
    W.env.GetTitleText = function() return W.qid and ("Quest " .. tostring(W.qid)) or "" end
    W.env.GetQuestID = function() return W.qid end
    local AU = ns.Auto
    AU.setQuestGivers("all"); AU.set("questShared", true); AU.set("turnin", true)
    W.ns, W.AU, W.me = ns, AU, me
    S.chars[i] = W; S.by[me] = W
  end
  S.L = S.chars[1]
  return S
end
--- Deliver every addon message sent so far to every other character (until quiet).
local function deliver(S)
  local again = true
  while again do
    again = false
    for _, W in ipairs(S.chars) do
      while W.read < #W.sent do
        W.read = W.read + 1
        local m = W.sent[W.read]
        again = true
        for _, X in ipairs(S.chars) do if X ~= W then X.fire("CHAT_MSG_ADDON", m.prefix, m.msg, "PARTY", W.me) end end
      end
    end
  end
end
local function setNow(S, t) S.t = t; for _, W in ipairs(S.chars) do W.now = t end end
local function tick(S, sec) setNow(S, S.t + sec) end
local function accepted(W, id) for _, c in ipairs(W.did) do if c:find("^AcceptQuest%(") and c:find("@" .. id .. "$") then return true end end return false end
local function confirmed(W) for _, c in ipairs(W.did) do if c:find("^ConfirmAcceptQuest%(") then return true end end return false end
--- The leader's accept makes the game send QL (the leader's quest list); the mock has no quest log, so say it here.
local function leaderList(S, id)
  for i = 2, #S.chars do S.chars[i].fire("CHAT_MSG_ADDON", "WBXA", "QL|" .. id, "PARTY", S.L.me) end
end
local function reset(S)
  for _, W in ipairs(S.chars) do
    local AU = W.AU
    AU.leaderQuests, AU.turnIns, AU.lastTurnIn, AU.waiting, AU.asked, AU.lastNotice = {}, {}, nil, nil, {}, nil
    AU.escortOffer, AU.confirmSeen, AU.detailOpen, AU.pending = nil, nil, nil, {}
    W.did, W.onScreen, W.sounds, W.chat = {}, {}, 0, {}
    W.qid = nil; W.timers = {}
    W.mods.shift = false
    W.read = #W.sent
  end
  tick(S, 1000) -- earlier turn-ins expire
end
--- Character W turns in quest prev (the reward click) and the NPC offers next right away.
local function turnInAndOffer(S, W, prev, next)
  W.qid = prev; W.inLog[prev] = nil
  W.fire("QUEST_COMPLETE")
  H.ok(W.did[#W.did] and W.did[#W.did]:find("^GetQuestReward"), W.me .. " turns in " .. prev)
  W.fire("QUEST_FINISHED")
  deliver(S)
  tick(S, 0.5)
  W.qid = next
  W.fire("QUEST_DETAIL")
  deliver(S)
end
local function onScreen(W, text) for _, t in ipairs(W.onScreen) do if t == text then return true end end return false end
local function chatHas(W, text) for _, t in ipairs(W.chat) do if tostring(t):find(text, 1, true) then return true end end return false end
local function perms(a)
  local out = {}
  local function go(rest, acc)
    if #rest == 0 then out[#out + 1] = acc; return end
    for i = 1, #rest do
      local r, c = {}, {}
      for j = 1, #rest do if j ~= i then r[#r + 1] = rest[j] end end
      for j = 1, #acc do c[j] = acc[j] end
      c[#c + 1] = rest[i]
      go(r, c)
    end
  end
  go(a, {})
  return out
end

-- ------------------------------------------------------------------ every turn-in order, three and five members
local function everyOrder(names)
  local S = squad(names)
  local base = 20000
  local nOk = 0
  for pi, order in ipairs(perms(names)) do
    reset(S)
    local prev, next = base + pi * 2, base + pi * 2 + 1
    for _, W in ipairs(S.chars) do W.inLog[prev] = "Quest " .. prev end
    local turned = 0
    local early = nil
    for k, name in ipairs(order) do
      local W = S.by[name]
      turnInAndOffer(S, W, prev, next)
      turned = turned + 1
      if accepted(S.L, next) and not S.L.quested then S.L.quested = true; leaderList(S, next) end
      for _, X in ipairs(S.chars) do
        if turned < #names and accepted(X, next) then early = early or (X.me .. " after " .. k .. " turn-ins") end
      end
      if k < #names then
        -- the one who just turned in waits and names who is left
        local left = {}
        for _, n in ipairs(names) do
          local done = false
          for j = 1, k do if order[j] == n then done = true end end
          if not done then left[#left + 1] = n end
        end
        if not onScreen(W, "Waiting for " .. table.concat(left, ", ") .. " to turn in.") then
          early = early or (name .. " showed no wait line for " .. table.concat(left, ", ") .. " (" .. tostring(W.onScreen[#W.onScreen]) .. ")")
        end
      end
      tick(S, 1)
    end
    S.L.quested = nil
    local all = true
    for _, X in ipairs(S.chars) do if not accepted(X, next) then all = false; early = early or (X.me .. " never accepted " .. next) end end
    if not early and all then nOk = nOk + 1 else H.ok(false, #names .. " members, order " .. table.concat(order, ">") .. ": " .. tostring(early)) end
  end
  H.eq(nOk, #perms(names), #names .. " members: every turn-in order – no one accepts before all turned in, then everyone does")
  return S
end
everyOrder({ "Dorin", "Anna", "Bo" })
local S5 = everyOrder({ "Rip", "Rup", "Rap", "Rep", "Rop" })

-- ------------------------------------------------------------------ the last one is late: the timeout
do
  local S = squad({ "Dorin", "Anna", "Bo" })
  reset(S)
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  B.inLog[3000] = "Quest 3000"
  turnInAndOffer(S, L, 3000, 3001); tick(S, 1)
  turnInAndOffer(S, A, 3000, 3001)
  H.ok(onScreen(A, "Waiting for Bo to turn in."), "follower: Waiting for Bo to turn in.")
  H.ok(not accepted(L, 3001) and not accepted(A, 3001), "Bo is late: nobody accepts yet")
  tick(S, 10); L.flush(); A.flush()
  H.ok(not accepted(L, 3001) and not accepted(A, 3001), "after 10 s: still waiting")
  tick(S, 11); L.flush()
  H.ok(accepted(L, 3001), "leader: after CHAIN_WAIT it accepts")
  leaderList(S, 3001)
  A.flush()
  H.ok(accepted(A, 3001), "follower: its own wait timed out too and the leader has it: accepted")
  H.ok(not accepted(B, 3001), "Bo never turned in: nothing on Bo")
end

-- ------------------------------------------------------------------ an escort: no one accepts; the leader clicks
for _, names in ipairs({ { "Dorin", "Anna", "Bo" }, { "Rip", "Rup", "Rap", "Rep", "Rop" } }) do
  local S = squad(names)
  S.escortTag = { [4001] = true }
  for _, order in ipairs({ { 1, 2, 3 }, { 3, 2, 1 }, { 2, 1, 3 } }) do
    reset(S)
    for _, i in ipairs(order) do turnInAndOffer(S, S.chars[i], 4000, 4001); tick(S, 1) end
    for i = 4, #names do turnInAndOffer(S, S.chars[i], 4000, 4001); tick(S, 1) end
    for _, X in ipairs(S.chars) do H.ok(not accepted(X, 4001), #names .. ": " .. X.me .. " never accepts the escort by itself") end
    local line = "Everyone has turned in, accept Quest 4001 now."
    H.eq(S.L.AU.lastNotice, line, #names .. ", order " .. table.concat(order, ",") .. ": the leader's ready line")
    H.ok(chatHas(S.L, line), "… in the leader's chat")
    H.eq(S.L.sounds, 1, "… with one sound")
    for i = 2, #names do H.ok(not chatHas(S.chars[i], "Everyone has turned in"), "no ready line on a follower") end
    -- the window fires again (the leader's list arrives): no second line or sound
    S.L.fire("QUEST_DETAIL"); deliver(S)
    H.eq(S.L.sounds, 1, "a second QUEST_DETAIL: no second sound")
    -- the leader clicks Accept; the followers join through QUEST_ACCEPT_CONFIRM
    S.L.fire("QUEST_ACCEPTED", 4001); deliver(S)
    for i = 2, #names do
      local F = S.chars[i]
      F.fire("QUEST_ACCEPT_CONFIRM", S.L.me, "Quest 4001")
      H.ok(confirmed(F), F.me .. " joins through QUEST_ACCEPT_CONFIRM")
      H.ok(not chatHas(F, "Turn in"), F.me .. " turned in: no 'Turn in first' line")
    end
  end
end

-- ------------------------------------------------------------------ the leader starts the escort before Bo turned in
do
  local S = squad({ "Dorin", "Anna", "Bo" })
  S.escortTag = { [4101] = true }
  reset(S)
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  B.inLog[4100] = "The Missing Notes"
  turnInAndOffer(S, A, 4100, 4101); tick(S, 1)
  turnInAndOffer(S, L, 4100, 4101)
  H.ok(onScreen(L, "Waiting for Bo to turn in."), "leader: waiting for Bo (escort)")
  tick(S, 21); L.flush(); deliver(S)
  H.ok(L.AU.lastNotice:find("^Stopped waiting for Bo"), "timeout: the leader is told: " .. tostring(L.AU.lastNotice))
  H.ok(not accepted(L, 4101), "… and still does not accept it")
  L.fire("QUEST_ACCEPTED", 4101); deliver(S) -- the leader clicks Accept anyway
  H.ok(chatHas(B, "Turn in The Missing Notes first, then ask the leader to restart or share"), "Bo: Turn in X first, then ask the leader to restart or share")
  H.ok(not chatHas(A, "Turn in"), "Anna turned in: no line")
  H.ok(B.AU.knownEscort(4101), "Bo remembers 4101 as an escort")
end

-- ------------------------------------------------------------------ remembered escorts: QUEST_ACCEPT_CONFIRM after an accept
do
  local S = squad({ "Dorin", "Anna", "Bo" })
  reset(S)
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  -- 5101 has no tag: a normal chain quest, everyone accepts it once all turned in
  for _, W in ipairs({ L, A, B }) do turnInAndOffer(S, W, 5100, 5101); tick(S, 1) end
  H.ok(accepted(L, 5101), "an untagged chain quest: the leader accepts it once all turned in")
  -- the game starts it as an event: the followers get QUEST_ACCEPT_CONFIRM, join, and learn its id
  for _, F in ipairs({ A, B }) do
    F.did = {}
    F.fire("QUEST_ACCEPT_CONFIRM", "Dorin", "Quest 5101")
    H.ok(confirmed(F), F.me .. " joins")
    F.inLog[5101] = "Quest 5101"
    F.fire("QUEST_ACCEPTED", 5101); deliver(S)
    H.ok(F.AU.knownEscort(5101), F.me .. " remembers 5101 as an escort/event")
  end
  H.ok(L.AU.knownEscort(5101), "the leader learns it from QX")
  H.ok(L.ns.Core.db.escortQuests and L.ns.Core.db.escortQuests[5101], "saved account-wide (SavedVariables)")
  -- next time 5101 is offered after its chain: nobody accepts it, the leader gets the ready line
  reset(S)
  for _, W in ipairs({ L, A, B }) do W.inLog[5101] = nil end
  for _, W in ipairs({ B, A, L }) do turnInAndOffer(S, W, 5100, 5101); tick(S, 1) end
  for _, W in ipairs({ L, A, B }) do H.ok(not accepted(W, 5101), W.me .. ": a remembered escort is not accepted by itself") end
  H.eq(L.AU.lastNotice, "Everyone has turned in, accept Quest 5101 now.", "the leader's ready line for a remembered escort")
  -- a stranger's QX is not data we take
  A.fire("CHAT_MSG_ADDON", "WBXA", "QX|5200", "PARTY", "Stranger")
  H.ok(not A.AU.knownEscort(5200), "QX from a non-member: ignored")
  -- the diagnose carries the probe and the remembered ids [AFKLAR]
  local d = L.ns.Core.selftest(true)
  H.ok(type(d.auto.escort) == "table" and d.auto.escort.afklar and d.auto.escort.api, "diagnose: escort probe [AFKLAR]")
  H.eq(d.auto.escort.known and d.auto.escort.known[1], 5101, "diagnose: remembered escorts")
end

-- ------------------------------------------------------------------ closed window, Shift held, a quest opened later
do
  local S = squad({ "Dorin", "Anna", "Bo" })
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  -- Anna closes the window while waiting: the last QT accepts nothing later
  reset(S)
  turnInAndOffer(S, L, 6000, 6001); tick(S, 1)
  leaderList(S, 6001)
  turnInAndOffer(S, A, 6000, 6001)
  A.fire("QUEST_FINISHED")
  turnInAndOffer(S, B, 6000, 6001)
  H.ok(not accepted(A, 6001), "follower closed the window: nothing accepted later")
  H.ok(accepted(B, 6001), "Bo (last, the leader has it): accepted")
  -- Shift held on the follower when the last turn-in arrives
  reset(S)
  turnInAndOffer(S, L, 6100, 6101); leaderList(S, 6101); tick(S, 1)
  turnInAndOffer(S, A, 6100, 6101)
  A.mods.shift = true
  turnInAndOffer(S, B, 6100, 6101)
  A.mods.shift = false
  H.ok(not accepted(A, 6101), "Shift held on the follower: skipped")
  -- a quest opened later than CHAIN_WINDOW after the turn-in is not a chain offer
  reset(S)
  A.qid = 6200; A.fire("QUEST_COMPLETE"); A.fire("QUEST_FINISHED"); deliver(S)
  tick(S, 30)
  leaderList(S, 6201)
  A.qid = 6201; A.fire("QUEST_DETAIL")
  H.ok(accepted(A, 6201), "a quest opened 30 s after the turn-in: accepted at once (the leader has it)")
end

-- ------------------------------------------------------------------ a stranger in the party; QT from non-members
do
  local S = squad({ "Dorin", "Anna", "Bo" }, "Zed")
  reset(S)
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  turnInAndOffer(S, A, 7000, 7001)
  H.ok(onScreen(A, "Waiting for Dorin, Bo to turn in."), "a stranger in the party is not waited for")
  A.fire("CHAT_MSG_ADDON", "WBXA", "QT|7000", "PARTY", "Zed")
  A.fire("CHAT_MSG_ADDON", "WBXA", "QT|7000", "PARTY", "Stranger")
  H.ok(not (A.AU.turnIns[7000] and (A.AU.turnIns[7000].Zed or A.AU.turnIns[7000].Stranger)), "QT from non-members: not recorded")
  H.ok(not accepted(A, 7001), "… and does not end the wait")
  turnInAndOffer(S, B, 7000, 7001)
  turnInAndOffer(S, L, 7000, 7001)
  H.ok(accepted(L, 7001), "the squad turned in: the leader accepts")
  leaderList(S, 7001)
  H.ok(accepted(A, 7001) and accepted(B, 7001), "… and the followers with it")
  -- every character sends QT, the leader too, and every character records it
  H.ok(A.AU.turnIns[7000] and A.AU.turnIns[7000].Dorin and A.AU.turnIns[7000].Bo, "a follower records the leader's and the other follower's turn-ins")
  local n = 0
  for _, m in ipairs(L.sent) do if m.msg == "QT|7000" then n = n + 1 end end
  H.eq(n, 1, "the leader sends QT once")
end
local _ = S5

os.exit(H.report("chain quests (14 Dec)") and 0 or 1)
