-- Chain quests, escorts and events (owner, 14 Dec 2026, 09:05 with the corrections of 10:53 and 10:54):
-- 1. normal quests, chain quests included, are accepted at once on every character (no wait);
-- 2. every character sends QT on its own turn-in and records every squad member's turn-in;
-- 3. an escort or event (probe, QuestieDB seed, or remembered) waits on every character until every squad member in
--    the party has turned in the quest before it (or has its window open, first quest of a chain); "Waiting for ...";
--    then the leader sends GO and everyone with the window open accepts at once, the leader too; no timeout accept,
--    after CHAIN_WAIT one line names who is missing;
-- 4. a quest that raised QUEST_ACCEPT_CONFIRM is remembered (account data) with one line;
-- 5. a follower that still has the quest before it when the leader starts the event by hand gets "Turn in X first ...".
-- Squads of three and five, every turn-in order, a late one, a closed window, Shift, a stranger, non-member messages.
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
    AU.escort, AU.opened, AU.lastGo, AU.chainOffer, AU.leaderStart = nil, {}, nil, nil, nil
    AU.confirmSeen, AU.detailOpen, AU.pending = nil, nil, {}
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
local function gos(W, id) local n = 0; for _, m in ipairs(W.sent) do if m.msg == "GO|" .. id then n = n + 1 end end return n end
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

-- ------------------------------------------------------------------ a normal chain quest: accepted at once
for _, names in ipairs({ { "Dorin", "Anna", "Bo" }, { "Rip", "Rup", "Rap", "Rep", "Rop" } }) do
  local S = squad(names)
  for _, order in ipairs({ names, { names[2], names[1], names[3] }, { names[3], names[2], names[1] } }) do
    reset(S)
    local quested = false
    for _, n in ipairs(order) do
      local W = S.by[n]
      turnInAndOffer(S, W, 1000, 1001)
      if W == S.L then
        H.ok(accepted(S.L, 1001), #names .. ": the leader accepts the next chain quest at once")
        leaderList(S, 1001); quested = true
        for _, X in ipairs(S.chars) do
          if X ~= S.L and X.AU.detailOpen == 1001 then H.ok(accepted(X, 1001), X.me .. ": window open, the leader took it: accepted") end
        end
      elseif quested then
        H.ok(accepted(W, 1001), #names .. ": " .. W.me .. " accepts at once (the leader has it), no wait")
      end
      H.ok(not onScreen(W, "Waiting for"), W.me .. ": no wait line for a normal chain quest")
      tick(S, 1)
    end
    for i = 4, #names do turnInAndOffer(S, S.chars[i], 1000, 1001) end
    for _, X in ipairs(S.chars) do H.ok(accepted(X, 1001), #names .. ", order " .. table.concat(order, ">") .. ": " .. X.me .. " has it") end
    H.eq(gos(S.L, 1001), 0, "no GO for a normal quest")
  end
end

-- ------------------------------------------------------------------ an event in every turn-in order, three and five
local function everyOrder(names)
  local S = squad(names)
  S.escortTag = {}
  local nOk = 0
  for pi, order in ipairs(perms(names)) do
    reset(S)
    local prev, next = 20000 + pi * 2, 20000 + pi * 2 + 1
    S.escortTag[next] = true
    for _, W in ipairs(S.chars) do W.inLog[prev] = "Quest " .. prev end
    local bad = nil
    for k, name in ipairs(order) do
      local W = S.by[name]
      turnInAndOffer(S, W, prev, next)
      if k < #names then
        for _, X in ipairs(S.chars) do if accepted(X, next) then bad = bad or (X.me .. " accepted after " .. k .. " turn-ins") end end
        local left = {}
        for _, n in ipairs(names) do
          local done = false
          for j = 1, k do if order[j] == n then done = true end end
          if not done then left[#left + 1] = n end
        end
        if not onScreen(W, "Waiting for " .. table.concat(left, ", ") .. " to turn in.") then
          bad = bad or (name .. " showed no wait line for " .. table.concat(left, ", ") .. " (" .. tostring(W.onScreen[#W.onScreen]) .. ")")
        end
      end
      tick(S, 1)
    end
    for _, X in ipairs(S.chars) do if not accepted(X, next) then bad = bad or (X.me .. " did not accept on GO") end end
    if gos(S.L, next) ~= 1 then bad = bad or ("the leader sent GO " .. gos(S.L, next) .. " times") end
    for i = 2, #names do if gos(S.chars[i], next) > 0 then bad = bad or (S.chars[i].me .. " (a follower) sent GO") end end
    if not bad then nOk = nOk + 1 else H.ok(false, #names .. " members, order " .. table.concat(order, ">") .. ": " .. bad) end
  end
  H.eq(nOk, #perms(names), #names .. " members, every turn-in order: no one accepts the event before all turned in, then all on one GO")
end
everyOrder({ "Dorin", "Anna", "Bo" })
everyOrder({ "Rip", "Rup", "Rap", "Rep", "Rop" })

-- ------------------------------------------------------------------ a late member: a line after 20 s, no timeout accept
do
  local S = squad({ "Dorin", "Anna", "Bo" })
  S.escortTag = { [3001] = true }
  reset(S)
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  B.inLog[3000] = "Quest 3000"
  turnInAndOffer(S, L, 3000, 3001); tick(S, 1)
  turnInAndOffer(S, A, 3000, 3001)
  H.ok(onScreen(A, "Waiting for Bo to turn in.") and onScreen(L, "Waiting for Bo to turn in."), "leader and follower: Waiting for Bo to turn in.")
  tick(S, 10); L.flush(); A.flush()
  H.ok(not accepted(L, 3001) and not accepted(A, 3001), "after 10 s: still waiting")
  tick(S, 11); L.flush(); A.flush()
  local slow = "Bo hasn't turned in Quest 3000 yet – Quest 3001 starts when everyone has."
  H.eq(L.AU.lastNotice, slow, "after 20 s the leader names who is missing")
  H.ok(onScreen(A, slow), "… and the follower too")
  H.ok(not accepted(L, 3001) and not accepted(A, 3001), "no timeout accept: still waiting")
  tick(S, 60); L.flush(); A.flush()
  H.ok(not accepted(L, 3001) and not accepted(A, 3001), "a minute later: still waiting while the windows are open")
  turnInAndOffer(S, B, 3000, 3001)
  H.ok(accepted(L, 3001) and accepted(A, 3001) and accepted(B, 3001), "Bo turned in: everyone accepts at once")
end

-- ------------------------------------------------------------------ the first quest of a chain: every window open
do
  local S = squad({ "Dorin", "Anna", "Bo" })
  S.escortTag = { [8001] = true }
  reset(S)
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  local function open(W) W.qid = 8001; W.fire("QUEST_DETAIL"); deliver(S) end
  open(A)
  H.ok(onScreen(A, "Waiting for Dorin, Bo to open Quest 8001."), "no turn-in before it: waiting for the others to open it")
  open(L)
  H.ok(onScreen(L, "Waiting for Bo to open Quest 8001."), "leader: waiting for Bo")
  H.ok(not accepted(L, 8001) and not accepted(A, 8001), "not yet")
  open(B)
  H.ok(accepted(L, 8001) and accepted(A, 8001) and accepted(B, 8001), "all three opened it: accepted together on GO")
end

-- ------------------------------------------------------------------ one window closed: that one joins by the confirm
do
  local S = squad({ "Dorin", "Anna", "Bo" })
  S.escortTag = { [6001] = true }
  reset(S)
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  turnInAndOffer(S, A, 6000, 6001); tick(S, 1)
  A.fire("QUEST_FINISHED") -- Anna closes the window
  turnInAndOffer(S, L, 6000, 6001); tick(S, 1)
  turnInAndOffer(S, B, 6000, 6001)
  H.ok(accepted(L, 6001) and accepted(B, 6001), "Anna turned in (closed window): the others start on GO")
  H.ok(not accepted(A, 6001), "Anna's window is closed: nothing accepted there")
  A.did = {}; A.fire("QUEST_ACCEPT_CONFIRM", "Dorin", "Quest 6001")
  H.ok(confirmed(A), "Anna joins through QUEST_ACCEPT_CONFIRM (Shared quests)")
  -- Shift held on a follower when GO arrives: skipped there
  S.escortTag[6101] = true
  reset(S)
  turnInAndOffer(S, L, 6100, 6101); tick(S, 1)
  turnInAndOffer(S, A, 6100, 6101); tick(S, 1)
  A.mods.shift = true
  turnInAndOffer(S, B, 6100, 6101)
  A.mods.shift = false
  H.ok(accepted(L, 6101) and accepted(B, 6101), "GO: Dorin and Bo accept")
  H.ok(not accepted(A, 6101), "Shift held on Anna: skipped")
end

-- ------------------------------------------------------------------ the leader starts the event by hand before Bo
do
  local S = squad({ "Dorin", "Anna", "Bo" })
  S.escortTag = { [4101] = true }
  reset(S)
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  B.inLog[4100] = "The Missing Notes"
  turnInAndOffer(S, A, 4100, 4101); tick(S, 1)
  turnInAndOffer(S, L, 4100, 4101)
  H.ok(not accepted(L, 4101), "the leader waits for Bo")
  L.fire("QUEST_ACCEPTED", 4101); deliver(S) -- the leader clicks Accept by hand
  H.ok(chatHas(B, "Turn in The Missing Notes first, then ask the leader to restart or share"), "Bo: Turn in X first, then ask the leader to restart or share")
  H.ok(not chatHas(A, "Turn in"), "Anna turned in: no line")
end

-- ------------------------------------------------------------------ remembered events (QUEST_ACCEPT_CONFIRM), the seed
do
  local S = squad({ "Dorin", "Anna", "Bo" })
  reset(S)
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  B.inLog[5100] = "Quest 5100"
  -- 5101 is not known: a normal quest, accepted at once by those who turned in
  turnInAndOffer(S, L, 5100, 5101)
  H.ok(accepted(L, 5101), "an unknown quest: the leader accepts it at once")
  L.fire("QUEST_ACCEPTED", 5101); leaderList(S, 5101); deliver(S)
  -- the game starts it as an event: Anna gets QUEST_ACCEPT_CONFIRM, joins, and learns its id
  A.did = {}
  A.fire("QUEST_ACCEPT_CONFIRM", "Dorin", "Quest 5101")
  H.ok(confirmed(A), "Anna joins")
  A.inLog[5101] = "Quest 5101"
  A.fire("QUEST_ACCEPTED", 5101); deliver(S)
  H.ok(A.AU.knownEscort(5101), "Anna remembers 5101 as an event")
  H.ok(chatHas(A, "Quest 5101 starts an event, WoWBoxer will wait for the squad next time."), "one line says so")
  H.ok(L.AU.knownEscort(5101) and B.AU.knownEscort(5101), "the others learn it from QX")
  H.ok(L.ns.Core.db.escortQuests and L.ns.Core.db.escortQuests[5101], "saved in account data (SavedVariables)")
  H.ok(chatHas(B, "Turn in Quest 5100 first, then ask the leader to restart or share"), "Bo still has 5100: told once it is known as an event")
  -- next time 5101 waits for the squad and starts on GO
  reset(S)
  for _, W in ipairs({ L, A, B }) do W.inLog[5101] = nil end
  turnInAndOffer(S, B, 5100, 5101); tick(S, 1)
  turnInAndOffer(S, L, 5100, 5101); tick(S, 1)
  H.ok(not accepted(L, 5101) and not accepted(B, 5101), "a remembered event: nobody accepts before all turned in")
  turnInAndOffer(S, A, 5100, 5101)
  H.ok(accepted(L, 5101) and accepted(A, 5101) and accepted(B, 5101), "… then all on GO")
  -- QuestieDB's party-accept flag (read in game when it is installed) and The Missing Diplomat count without a tag
  H.eq(L.ns.Compat.escortSource(219), nil, "no QuestieDB: Missing In Action (219) is not known")
  local flags = { [219] = 2, [28] = 10, [8353] = 2, [5555] = 8 }
  L.env.LibQuestieDB = { Quest = {
    questFlags = function(q) return flags[q] end,
    requiredClasses = function(q) return q == 28 and 1024 or nil end,
    specialFlags = function(q) return q == 8353 and 1 or 2 end } }
  H.eq(L.ns.Compat.escortSource(219), "questie", "QuestieDB installed: Missing In Action (party-accept flag) is an escort")
  H.eq(L.ns.Compat.escortSource(28), nil, "a class quest with the flag (Trial of the Lake): not waited for")
  H.eq(L.ns.Compat.escortSource(8353), nil, "a repeatable quest with the flag: not waited for")
  H.eq(L.ns.Compat.escortSource(5555), nil, "other flags only: not an escort")
  L.env.LibQuestieDB = { Quest = { questFlags = function() error("broken") end } }
  H.eq(L.ns.Compat.escortSource(219), nil, "a QuestieDB error: ignored")
  L.env.LibQuestieDB = nil
  H.eq(L.ns.Compat.escortSource(1447), "list", "The Missing Diplomat: on the event list")
  H.eq(L.ns.Compat.escortSource(94927), "list", "Dunston Checks Out (Forever, from the guides): on the event list")
  -- the diagnose carries the probe and the remembered ids [AFKLAR]
  local d = L.ns.Core.selftest(true)
  H.ok(type(d.auto.escort) == "table" and d.auto.escort.afklar and d.auto.escort.api, "diagnose: escort probe [AFKLAR]")
  H.eq(d.auto.escort.api.QuestieDB, false, "diagnose: whether QuestieDB answers")
  H.eq(d.auto.escort.known and d.auto.escort.known[1], 5101, "diagnose: remembered events")
end

-- ------------------------------------------------------------------ a stranger in the party; messages from non-members
do
  local S = squad({ "Dorin", "Anna", "Bo" }, "Zed")
  S.escortTag = { [7001] = true }
  reset(S)
  local L, A, B = S.by.Dorin, S.by.Anna, S.by.Bo
  turnInAndOffer(S, A, 7000, 7001)
  H.ok(onScreen(A, "Waiting for Dorin, Bo to turn in."), "a stranger in the party is not waited for")
  for _, from in ipairs({ "Zed", "Stranger" }) do
    A.fire("CHAT_MSG_ADDON", "WBXA", "QT|7000", "PARTY", from)
    A.fire("CHAT_MSG_ADDON", "WBXA", "GO|7001", "PARTY", from)
    A.fire("CHAT_MSG_ADDON", "WBXA", "QX|7200", "PARTY", from)
  end
  H.ok(not (A.AU.turnIns[7000] and (A.AU.turnIns[7000].Zed or A.AU.turnIns[7000].Stranger)), "QT from non-members: not recorded")
  H.ok(not accepted(A, 7001), "GO from non-members: ignored")
  H.ok(not A.AU.knownEscort(7200), "QX from non-members: ignored")
  A.fire("CHAT_MSG_ADDON", "WBXA", "GO|7001", "PARTY", "Bo")
  H.ok(not accepted(A, 7001), "GO from a follower (not the leader): ignored")
  turnInAndOffer(S, B, 7000, 7001)
  turnInAndOffer(S, L, 7000, 7001)
  H.ok(accepted(L, 7001) and accepted(A, 7001) and accepted(B, 7001), "the squad (not Zed) turned in: everyone accepts")
  H.ok(A.AU.turnIns[7000] and A.AU.turnIns[7000].Dorin and A.AU.turnIns[7000].Bo, "a follower records the leader's and the other follower's turn-ins")
  local n = 0
  for _, m in ipairs(L.sent) do if m.msg:find("^QT|7000|") then n = n + 1 end end
  H.eq(n, 1, "the leader sends QT once")
end

os.exit(H.report("chain quests (14 Dec)") and 0 or 1)
