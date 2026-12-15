-- Leader takes, squad hands in first (owner, 14 Dec 2026 15:38) – the main mode and the new default of Quest givers:
-- 1. every character hands in every quest that is complete at the NPC it talks to, one after the other;
-- 2. followers never accept from the NPC before the leader has the quest;
-- 3. the leader, having handed in at an NPC, accepts nothing there until every squad member in the party has handed in
--    the quests it handed in (those they had); "Waiting for Rup, Rap to hand in at <NPC>." + Take quests now; no timeout;
-- 4. then the leader takes every quest the NPC offers and shares each one, one chat line per quest; an escort is
--    accepted the same way and the followers join through QUEST_ACCEPT_CONFIRM;
-- 5. a follower with the NPC's window open takes the leader's quests there, right after the leader (owner, 15 Dec: 17:22, and "way faster" 20:40);
--    without it, it accepts the shares; an escort is only joined;
-- 6. the other modes are unchanged; Shift skips; the old default migrates once with one line;
-- 7. Forever's quest id 0: one quest key (id, else title), never "0" / "#0" on screen;
-- 8. QUEST_PROGRESS five times = one CompleteQuest and one "Handed in" line;
-- 9. refused invites name the sender; the squad's own invites are accepted in every name format.
-- Every character is its own client (its own addon); addon messages go over a bus; game reactions are queued.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local NPC = "Dunston Willis"
--- A squad: names[1] leads. opts.stranger = one more party member outside the squad; opts.idZero = quest windows say 0.
local function squad(names, opts)
  opts = opts or {}
  local S = { names = names, chars = {}, by = {}, t = 1000, titles = {}, unshareable = {}, escorts = {}, noShare = {}, idZero = opts.idZero, timers = {}, chain = {}, late = {}, full = {} }
  local all = {}
  for _, n in ipairs(names) do all[#all + 1] = n end
  if opts.stranger then all[#all + 1] = opts.stranger end
  for i, me in ipairs(names) do
    local party, info, k = {}, {}, 0
    for _, n in ipairs(all) do
      if n ~= me then k = k + 1; party["party" .. k] = n; info["party" .. k] = { class = "PRIEST", race = "Scourge", level = 20 } end
    end
    local W = Mock.new(H, { name = me, class = i == 1 and "PALADIN" or "PRIEST", race = "Scourge", level = 20, party = party, partyInfo = info })
    local ns = H.loadAddon({ env = W.env })
    W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
    local members = {}
    for j, n in ipairs(names) do members[j] = { name = n, cls = j == 1 and "paladin" or "priest", race = "undead", role = j == 1 and "tank" or "healer", leader = j == 1 } end
    local sq = ns.State.newSquad({ name = "Squad", members = members })
    ns.Core.db.squads = { sq }; ns.Core.db.active = sq.id
    W.did, W.onScreen, W.read, W.queue = {}, {}, 0, {}
    W.inLog, W.done, W.fromNpc, W.fromShare, W.gotQ = {}, {}, {}, {}, {}
    W.atNpc = false
    -- timers run on the clock (run() below)
    W.env.C_Timer.After = function(sec, fn) S.seq = (S.seq or 0) + 1; S.timers[#S.timers + 1] = { at = S.t + sec, n = S.seq, fn = fn, W = W } end
    W.env.ERR_QUEST_PUSH_SUCCESS_S = "Sharing quest with %s..."
    W.env.ERR_QUEST_PUSH_BUSY_S = "%s is busy"
    W.env.ERR_QUEST_PUSH_ONQUEST_S = "%s is already on that quest"
    W.env.ERR_QUEST_PUSH_LOG_FULL_S = "%s's quest log is full"
    W.env.ERR_QUEST_PUSH_ACCEPTED_S = "%s has accepted your quest"
    W.env.ERR_QUEST_PUSH_INVALID_S = "%s is not eligible for that quest"
    local function rec(fn, a) W.did[#W.did + 1] = fn .. "(" .. tostring(a) .. ")@" .. tostring(W.cur) end
    local function q(fn) W.queue[#W.queue + 1] = fn end
    local function winId(id) if S.idZero then return 0 end return id end
    W.env.GetQuestID = function() return W.cur and winId(W.cur) or 0 end
    W.env.GetTitleText = function() return W.cur and S.titles[W.cur] or "" end
    W.env.IsQuestCompletable = function() return W.cur ~= nil and W.done[W.cur] == true end
    W.env.GetNumQuestChoices = function() return 0 end
    local oldUN = W.env.UnitName
    W.env.UnitIsPlayer = function(u) if u == "questnpc" then return W.sharer ~= nil end if u == "npc" then return false end return true end
    W.env.UnitName = function(u)
      if u == "questnpc" then return W.sharer or NPC end
      if u == "npc" then return W.atNpc and NPC or nil end
      return oldUN(u)
    end
    local function openList() if W.atNpc then W.cur = nil; W.list = true; W.fire("GOSSIP_SHOW") end end
    -- the game's own windows: closing one, declining an offer (the NPC's list comes back)
    W.env.CloseQuest = function()
      if W.cur and not W.sharer then rec("CloseQuest", nil); q(function() W.cur = nil; if not W.list then W.atNpc = false end; W.fire("QUEST_FINISHED") end) end
    end
    W.env.DeclineQuest = function() rec("DeclineQuest", W.cur); q(function() W.cur = nil; W.fire("QUEST_FINISHED"); if not S.noList then openList() else W.atNpc = false end end) end
    W.openList = openList
    W.env.C_QuestLog = {
      IsOnQuest = function(id) return W.inLog[id] ~= nil end,
      GetTitleForQuestID = function(id) return W.inLog[id] end,
      GetNumQuestLogEntries = function() local n = 0; for _ in pairs(W.inLog) do n = n + 1 end return n end,
      GetInfo = function(idx)
        local ids = {}
        for id in pairs(W.inLog) do ids[#ids + 1] = id end
        table.sort(ids)
        local id = ids[idx]
        return id and { questID = id, title = W.inLog[id], isHeader = false } or nil
      end,
      SetSelectedQuest = function(id) W.selected = id end,
      GetSelectedQuest = function() return W.selected or 0 end,
      IsPushableQuest = function(id) return not S.unshareable[id] and not (S.late[id] and S.t - (W.gotQ[id] or S.t) < 0.4) end,
    }
    W.env.C_GossipInfo = {
      GetOptions = function() return {} end,
      GetActiveQuests = function()
        local out = {}
        if not W.atNpc then return out end
        local ids = {}
        for id in pairs(W.inLog) do if S.handIn and S.handIn[id] then ids[#ids + 1] = id end end
        table.sort(ids)
        for _, id in ipairs(ids) do out[#out + 1] = { questID = id, title = W.inLog[id], isComplete = W.done[id] == true } end
        return out
      end,
      GetAvailableQuests = function()
        local out = {}
        if not W.atNpc then return out end
        for _, id in ipairs(S.offers or {}) do if not W.inLog[id] then out[#out + 1] = { questID = id, title = S.titles[id] } end end
        return out
      end,
      CloseGossip = function() if W.list then rec("CloseGossip", nil); q(function() W.list, W.atNpc = false, false; W.fire("GOSSIP_CLOSED") end) end end,
      SelectActiveQuest = function(id) rec("SelectActiveQuest", id); W.list = false; q(function() W.cur = id; W.fire("GOSSIP_CLOSED"); W.fire("QUEST_PROGRESS") end); return true end,
      SelectAvailableQuest = function(id) rec("SelectAvailableQuest", id); W.list = false; q(function() W.cur = id; W.sharer = nil; W.fire("GOSSIP_CLOSED"); W.fire("QUEST_DETAIL") end); return true end,
      GetNumAvailableQuests = function() return 0 end, GetNumActiveQuests = function() return 0 end,
    }
    W.env.CompleteQuest = function() rec("CompleteQuest", W.cur); local id = W.cur; q(function() W.cur = id; W.fire("QUEST_COMPLETE") end); return true end
    W.env.GetQuestReward = function(choice)
      rec("GetQuestReward", choice)
      local id = W.cur
      q(function()
        W.inLog[id], W.done[id] = nil, nil
        W.fire("QUEST_TURNED_IN", id, 0, 0)
        W.fire("QUEST_FINISHED")
        local nxt = S.chain[id]
        if nxt and not W.inLog[nxt] then W.cur = nxt; W.fire("QUEST_DETAIL") -- the next quest of the chain opens by itself
        elseif not S.noList then openList() else W.cur, W.atNpc = nil, false end
      end)
      return true
    end
    W.env.AcceptQuest = function()
      rec("AcceptQuest", W.cur)
      local id, sharer = W.cur, W.sharer
      if sharer then W.fromShare[id] = sharer else W.fromNpc[id] = true end
      q(function()
        W.inLog[id] = S.titles[id]
        W.gotQ[id] = S.t
        W.fire("QUEST_ACCEPTED", id)
        if sharer then S.by[sharer].fire("CHAT_MSG_SYSTEM", W.me .. " has accepted your quest") end
        W.sharer = nil; W.cur = nil
        W.fire("QUEST_FINISHED")
        -- an escort / event: the others get the game's join offer
        if S.escorts[id] then for _, X in ipairs(S.chars) do if X ~= W and not X.inLog[id] then X.queue[#X.queue + 1] = function() X.fire("QUEST_ACCEPT_CONFIRM", W.me, S.titles[id]) end end end end
        if not sharer then openList() end
      end)
      return true
    end
    W.env.ConfirmAcceptQuest = function()
      rec("ConfirmAcceptQuest", nil)
      local p = ns.Auto.pending.quest
      local id
      for qid, t in pairs(S.titles) do if p and t == p.title then id = qid end end
      q(function() if id then W.inLog[id] = S.titles[id]; W.fromShare[id] = "confirm"; W.fire("QUEST_ACCEPTED", id) end end)
      return true
    end
    W.env.QuestLogPushQuest = function()
      rec("QuestLogPushQuest", nil)
      local id = W.selected
      S.pushes[#S.pushes + 1] = { id = id, at = S.t }
      for _, X in ipairs(S.chars) do
        if X ~= W and id and not S.noShare[X.me] then
          local why
          if X.inLog[id] then why = " is already on that quest"
          elseif S.full[X.me] then why = "'s quest log is full"
          elseif X.atNpc or X.cur then why = " is busy"; S.busy = (S.busy or 0) + 1 end
          if not why then X.queue[#X.queue + 1] = function() X.cur = id; X.sharer = W.me; X.fire("QUEST_DETAIL") end
          elseif not S.mute then -- the same line in both events, as a worst case
            q(function() W.fire("CHAT_MSG_SYSTEM", X.me .. why); W.fire("UI_INFO_MESSAGE", 1, X.me .. why) end)
          end
        end
      end
      return true
    end
    W.env.StaticPopup_Hide = function() end
    W.env.UIErrorsFrame = W.env.CreateFrame("Frame")
    W.env.UIErrorsFrame.AddMessage = function(_, t) W.onScreen[#W.onScreen + 1] = t end
    local AU = ns.Auto
    AU.setQuestGivers("squad"); AU.set("questShared", true); AU.set("turnin", true); AU.set("share", true); AU.set("chat", true)
    W.ns, W.AU, W.me = ns, AU, me
    S.chars[i] = W; S.by[me] = W
  end
  S.L = S.chars[1]
  return S
end
--- Deliver addon messages and run queued game reactions until nothing is left.
local function pump(S)
  local again = true
  local guard = 0
  while again do
    again = false
    guard = guard + 1
    assert(guard < 5000, "pump does not settle")
    for _, W in ipairs(S.chars) do
      while W.read < #W.sent do
        W.read = W.read + 1
        local m = W.sent[W.read]
        again = true
        for _, X in ipairs(S.chars) do if X ~= W then X.fire("CHAT_MSG_ADDON", m.prefix, m.msg, "PARTY", W.me) end end
      end
      if #W.queue > 0 then again = true; local fn = table.remove(W.queue, 1); fn() end
    end
  end
end
local function setNow(S, t) S.t = t; for _, W in ipairs(S.chars) do W.now = t end end
local function tick(S, sec) setNow(S, S.t + sec) end
--- Let `sec` seconds pass: every timer fires at its time, the game settles in between.
local function run(S, sec)
  local stop = S.t + sec
  for _ = 1, 3000 do
    pump(S)
    local best
    for i, t in ipairs(S.timers) do if t.at <= stop and (not best or t.at < S.timers[best].at or (t.at == S.timers[best].at and t.n < S.timers[best].n)) then best = i end end
    if not best then break end
    local t = table.remove(S.timers, best)
    if t.at > S.t then setNow(S, t.at) end
    t.fn()
  end
  setNow(S, stop)
end
local function flushAll(S) run(S, 12) end
--- A new round: quest `had` (handed in at the NPC) in the logs of `holders`, the NPC offers `offers`.
local function round(S, spec)
  tick(S, 1000)
  S.titles, S.handIn, S.offers, S.unshareable, S.escorts, S.noShare = {}, {}, spec.offers or {}, spec.unshareable or {}, spec.escorts or {}, spec.noShare or {}
  S.timers, S.chain, S.late, S.full, S.pushes, S.busy, S.noList, S.mute = {}, spec.chain or {}, spec.late or {}, spec.full or {}, {}, 0, spec.noList, spec.mute
  for id, t in pairs(spec.titles or {}) do S.titles[id] = t end
  for _, W in ipairs(S.chars) do
    local AU = W.AU
    AU.leaderQuests, AU.turnIns, AU.lastTurnIn, AU.npcHand, AU.notHadBy, AU.leaderShares, AU.leaderTitles = {}, {}, nil, nil, {}, {}, {}
    AU.escort, AU.opened, AU.lastGo, AU.chainOffer, AU.leaderStart, AU.pending, AU.asked = nil, {}, nil, nil, nil, {}, {}
    AU.detailOpen, AU.detailShown, AU.saidHanded, AU.progressDone, AU.lastNotice, AU.waitText = nil, nil, nil, nil, nil, nil
    AU.window = {}
    AU.picked = { npc = nil, at = 0, tried = {} }
    AU.takeQueue, AU.confirmed, AU.gotHow, AU.acceptHow, AU.takeMoved, AU.closeAfter, AU.takeSerial, AU.confirmSeen = {}, {}, {}, nil, nil, nil, (AU.takeSerial or 0) + 1, nil
    W.ns.Core.db.escortQuests = nil
    AU.npcDone, AU.npcTurn, AU.notComplete, AU.gotAt, AU.shares, AU.shareList, AU.lastPushed, AU.lastPushAt = {}, {}, {}, {}, {}, {}, nil, nil
    AU.pushQueue, AU.pushTimer, AU.questAct, AU.pickedQuest, AU.completeOpen, AU.progressOpen = {}, nil, nil, nil, false, nil
    W.ns.Relay.qcSendAt = nil
    W.ns.Compat.outbox, W.ns.Compat.flushPending, W.ns.Compat.lock = {}, false, { on = false }
    W.gotQ, W.selected, W.list = {}, nil, false
    AU.hideWait()
    W.did, W.onScreen, W.chat, W.timers, W.queue = {}, {}, {}, {}, {}
    W.inLog, W.done, W.fromNpc, W.fromShare = {}, {}, {}, {}
    W.atNpc, W.cur, W.sharer = false, nil, nil
    W.mods.shift = false
    W.read = #W.sent
    W.ns.Relay.logs = {}
  end
  for id, who in pairs(spec.had or {}) do
    S.handIn[id] = true
    for _, n in ipairs(who) do local W = S.by[n]; if W then W.inLog[id] = S.titles[id]; W.done[id] = true end end
  end
end
--- Character W talks to the NPC (its own key press).
local function talk(S, W) W.atNpc = true; W.openList(); pump(S) end
local function leave(S, W) W.atNpc = false; W.list = false; W.cur = nil; W.fire("GOSSIP_CLOSED"); W.fire("QUEST_FINISHED"); pump(S) end
local function count(W, pat) local n = 0; for _, c in ipairs(W.did) do if c:find(pat) then n = n + 1 end end return n end
local function chatCount(W, text) local n = 0; for _, t in ipairs(W.chat) do if tostring(t):find(text, 1, true) then n = n + 1 end end return n end
local function waitShown(W) local f = W.AU.waitFrame; return f and f:IsShown() and f.text:GetText() or nil end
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
local TITLES = { [100] = "An Ogre's Captive", [101] = "Dunston Checks Out", [102] = "Gronok's Lair", [103] = "Ogre Teeth", [104] = "Bolder'ok Supplies" }

-- ------------------------------------------------------------------ the default and the four choices
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local AU = S.L.AU
  AU.setAll(false); AU.defaults()
  H.eq(AU.questGiverMode(), "squad", "the default of Quest givers: Leader takes, squad hands in first")
  H.eq(AU.QG_MODES[1][2], "Leader takes, squad hands in first", "the main mode is the first choice")
  H.eq(#AU.QG_MODES, 4, "four choices: the main mode, Leader and followers, Followers only, Off")
  S.L.ns.UI.Open("automation")
  local card = S.L.ns.UI.panels.automation.questGivers
  if H.ok(card and card.dd, "the Automation page has the dropdown") then
    card.dd.select("squad")
    H.eq(card.line:GetText(), "Everyone hands in; then the leader takes every quest and shares it.", "its line on the Automation page")
  end
end

-- ------------------------------------------------------------------ 3 and 5 members, every hand-in order
for _, names in ipairs({ { "Rip", "Rup", "Rap" }, { "Rip", "Rup", "Rap", "Rep", "Rop" } }) do
  local S = squad(names)
  local L = S.L
  local orders = perms(names)
  local okAll, okWait, okNone, okLine, okShare, okFromNpc, okOnce = true, true, true, true, true, true, true
  for _, order in ipairs(orders) do
    round(S, { titles = TITLES, had = { [100] = names }, offers = { 101, 102 } })
    local leaderDone = false
    for k, n in ipairs(order) do
      local W = S.by[n]
      run(S, 2)
      talk(S, W)
      if count(W, "^GetQuestReward") ~= 1 then okAll = false end
      if n == L.me then leaderDone = true end
      local rest = {}
      for j = k + 1, #order do rest[#rest + 1] = order[j] end
      -- before the last hand-in: the leader (once it handed in) takes nothing and shows who is missing
      if k < #order then
        if count(L, "^AcceptQuest") > 0 then okWait = false end
        if leaderDone then
          local want = "Waiting for " .. table.concat((function() local t = {}; for _, x in ipairs(names) do for _, y in ipairs(rest) do if x == y then t[#t + 1] = x end end end return t end)(), ", ") .. " to hand in at " .. NPC .. "."
          if waitShown(L) ~= want then okLine = false; print("  want: " .. want .. " got: " .. tostring(waitShown(L))) end
        end
      end
    end
    flushAll(S)
    -- everyone handed in: the leader took both quests and shared them; every follower has them, by share
    if count(L, "^AcceptQuest") ~= 2 or count(L, "^QuestLogPushQuest") ~= 2 then okAll = false end
    if waitShown(L) then okNone = false end
    if chatCount(L, "Took An Ogre's Captive") ~= 0 or chatCount(L, "Took Dunston Checks Out and shared it with the party.") ~= 1 or chatCount(L, "Took Gronok's Lair and shared it with the party.") ~= 1 then okOnce = false end
    for i = 2, #S.chars do
      local W = S.chars[i]
      if not (W.inLog[101] and W.inLog[102]) then okShare = false end
      if not (W.fromNpc[101] and W.fromNpc[102]) or (W.gotQ[101] or 1e9) > (L.gotQ[101] or 0) + 0.8 or (W.gotQ[102] or 1e9) > (L.gotQ[101] or 0) + 0.8 then okFromNpc = false end
      if chatCount(W, "Handed in An Ogre's Captive.") ~= 1 then okOnce = false end
    end
  end
  local tag = #names .. " members, " .. #orders .. " orders: "
  H.ok(okAll, tag .. "everyone hands in; then the leader takes and shares both quests")
  H.ok(okWait, tag .. "the leader takes nothing until the last one has handed in")
  H.ok(okLine, tag .. "the leader's line names who is still missing")
  H.ok(okNone, tag .. "the line goes when everyone is done")
  H.ok(okShare, tag .. "every follower gets both quests")
  H.ok(okFromNpc, tag .. "from its own open NPC window, both within 0.8 s of the leader")
  H.ok(okOnce, tag .. "one 'Handed in' line per character, one 'Took … and shared' line per quest")
end

-- ------------------------------------------------------------------ several quests handed in, a follower without one
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local L, Rup, Rap = S.L, S.by.Rup, S.by.Rap
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup", "Rap" }, [103] = { "Rip", "Rup" } }, offers = { 101, 102, 104 } })
  talk(S, L)
  H.eq(count(L, "^GetQuestReward"), 2, "the leader hands in both quests, one after the other")
  H.eq(chatCount(L, "Handed in An Ogre's Captive."), 1, "… one line for the first")
  H.eq(chatCount(L, "Handed in Ogre Teeth."), 1, "… one line for the second")
  H.eq(waitShown(L), "Waiting for Rup, Rap to hand in at " .. NPC .. ".", "waits for both followers")
  talk(S, Rup)
  H.eq(count(Rup, "^GetQuestReward"), 2, "Rup hands in both")
  H.eq(waitShown(L), "Waiting for Rap to hand in at " .. NPC .. ".", "Rup done: waits for Rap")
  talk(S, Rap)
  H.eq(count(Rap, "^GetQuestReward"), 1, "Rap hands in the one it had (it never had Ogre Teeth: no wait for that)")
  H.eq(waitShown(L), nil, "Rap done: no more waiting")
  H.eq(count(L, "^AcceptQuest"), 3, "… and the leader takes all three quests the NPC offers at once, no pause")
  flushAll(S)
  for _, W in ipairs({ Rup, Rap }) do H.ok(W.inLog[101] and W.inLog[102] and W.inLog[104], W.me .. " has all three") end
  -- a follower that never had the quest: "QN" right away, the leader does not wait for it
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup" } }, offers = { 101 } })
  talk(S, Rup); run(S, 2)
  talk(S, L)
  H.eq(waitShown(L), nil, "Rap never had it (QN): the leader does not wait for Rap")
  H.eq(count(L, "^AcceptQuest"), 1, "… and takes the quest at once")
  -- the quest check's fresh log says Rap does not have it (no QN needed)
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup" } }, offers = { 101 } })
  Rap.AU.leaderTurnedIn = function() end -- Rap sends no QN this time
  L.ns.Relay.logs.Rap = { ids = { [555] = true }, at = S.t }
  talk(S, Rup); run(S, 2)
  talk(S, L)
  H.eq(count(L, "^AcceptQuest"), 1, "the quest check knows Rap's log without it: no wait")
  Rap.AU.leaderTurnedIn = nil
end

-- ------------------------------------------------------------------ a member not at the NPC; Take quests now
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local L, Rup, Rap = S.L, S.by.Rup, S.by.Rap
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup", "Rap" } }, offers = { 101 } })
  talk(S, L); talk(S, Rup)
  H.eq(waitShown(L), "Waiting for Rap to hand in at " .. NPC .. ".", "Rap is not at the NPC: the leader waits")
  tick(S, 120); flushAll(S)
  H.eq(count(L, "^AcceptQuest"), 0, "no timeout accept: still waiting after two minutes")
  H.ok(waitShown(L), "the line stays while the leader's window is open")
  leave(S, L); flushAll(S)
  H.eq(waitShown(L), nil, "the leader closes the NPC window: the line goes")
  talk(S, L)
  H.eq(waitShown(L), "Waiting for Rap to hand in at " .. NPC .. ".", "talks to the NPC again: still waiting for Rap")
  local btn = L.AU.waitFrame.button
  H.eq(btn:GetText(), "Take quests now", "the button on the line")
  btn:Click(); pump(S)
  H.eq(count(L, "^AcceptQuest"), 1, "Take quests now: the leader takes the quest")
  H.eq(waitShown(L), nil, "… and the line goes")
  H.ok(Rup.fromNpc[101] == nil, "Rup's window is open: not before its short delay")
  run(S, 0.3)
  H.ok(Rup.fromNpc[101], "… then Rup takes it there")
  -- Rap turns in later at the NPC: no accept from the NPC while the share is on its way, it got the share already
  talk(S, Rap)
  H.eq(count(Rap, "^GetQuestReward"), 1, "Rap hands in when it gets there")
  H.ok(not Rap.fromNpc[101], "Rap does not take it from the NPC (it has the share)")
end

-- ------------------------------------------------------------------ a shareable and an unshareable quest; a lost share
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local L, Rup, Rap = S.L, S.by.Rup, S.by.Rap
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup", "Rap" } }, offers = { 102, 104 }, unshareable = { [104] = true } })
  talk(S, Rup); talk(S, Rap); leave(S, Rup); leave(S, Rap); talk(S, L)
  flushAll(S)
  H.eq(chatCount(L, "Took Gronok's Lair and shared it with the party."), 1, "the shareable one: one line")
  H.eq(chatCount(L, "Took Bolder'ok Supplies – it can't be shared; the squad takes it from the quest giver."), 1, "the unshareable one: one line")
  for _, W in ipairs({ Rup, Rap }) do
    H.ok(W.fromShare[102] == "Rip", W.me .. ": Gronok's Lair by share")
    H.eq(chatCount(W, "Talk to " .. NPC .. " for Bolder'ok Supplies."), 1, W.me .. ": one line where to get the unshareable one")
    talk(S, W)
    H.ok(W.fromNpc[104], W.me .. ": Bolder'ok Supplies from its own NPC window (it can't be shared)")
  end
  H.eq(chatCount(L, "Rup didn't get Bolder'ok Supplies and takes it from the quest giver."), 1, "the leader's line for Rup")
  H.eq(chatCount(L, "Rap didn't get Bolder'ok Supplies and takes it from the quest giver."), 1, "the leader's line for Rap")
  -- a share that never reaches Rap: after SHARE_WAIT Rap takes it from the NPC
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup", "Rap" } }, offers = { 102 }, noShare = { Rap = true } })
  talk(S, Rup); talk(S, Rap); leave(S, Rup); leave(S, Rap); talk(S, L)
  H.ok(not Rap.inLog[102], "Rap: the share did not arrive, nothing taken yet (it waits SHARE_WAIT)")
  run(S, 20)
  H.eq(#S.pushes, 3, "nothing arrived: pushed again, 3 tries in all")
  H.eq(chatCount(Rap, "Talk to " .. NPC .. " for Gronok's Lair."), 1, "then Rap gets one line where to take it")
  H.eq(chatCount(Rup, "Talk to"), 0, "… Rup does not")
  talk(S, Rap)
  H.ok(Rap.inLog[102] and Rap.fromNpc[102], "Rap takes it from the NPC")
  H.ok(Rup.fromShare[102] == "Rip" and not Rup.fromNpc[102], "Rup got the share: nothing from the NPC")
  H.eq(chatCount(L, "Rap didn't get Gronok's Lair and takes it from the quest giver."), 1, "the leader gets one line")
end

-- ------------------------------------------------------------------ an escort: the leader accepts, the followers join
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local L, Rup, Rap = S.L, S.by.Rup, S.by.Rap
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup", "Rap" } }, offers = { 101 }, escorts = { [101] = true }, unshareable = { [101] = true } })
  L.ns.Compat.EVENT_QUESTS[101] = true
  talk(S, L); talk(S, Rap)
  H.eq(count(L, "^AcceptQuest"), 0, "escort: the leader waits for the squad like for any quest")
  talk(S, Rup)
  flushAll(S)
  H.eq(count(L, "^AcceptQuest"), 1, "everyone handed in: the leader accepts the escort")
  for _, W in ipairs({ Rup, Rap }) do
    H.ok(W.inLog[101] and W.fromShare[101] == "confirm", W.me .. " joins through QUEST_ACCEPT_CONFIRM (Shared quests)")
    H.eq(count(W, "^AcceptQuest"), 0, W.me .. " does not accept the escort from the NPC")
  end
  H.eq(count(L, "^SendAddon.*GO"), 0, "no GO: the main mode has no escort wait of its own")
end

-- ------------------------------------------------------------------ Forever: quest id 0 in every window
do
  local S = squad({ "Rip", "Rup", "Rap" }, { idZero = true })
  local L, Rup, Rap = S.L, S.by.Rup, S.by.Rap
  -- the game's quest cache knows no titles here: everything is matched by the window's title
  for _, W in ipairs(S.chars) do W.env.C_QuestLog.GetTitleForQuestID = function() return nil end end
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup", "Rap" } }, offers = { 101 } })
  talk(S, L)
  H.eq(waitShown(L), "Waiting for Rup, Rap to hand in at " .. NPC .. ".", "id 0: the leader still waits for the squad")
  talk(S, Rup); talk(S, Rap)
  flushAll(S)
  H.eq(count(L, "^AcceptQuest"), 1, "id 0: matched by title, the leader takes the quest")
  H.ok(Rup.inLog[101] and Rap.inLog[101], "id 0: the followers get it")
  local bad = {}
  for _, W in ipairs(S.chars) do
    for _, t in ipairs(W.chat) do if tostring(t):find("#0") or tostring(t):find(" 0%.") or tostring(t):find("quest 0") then bad[#bad + 1] = W.me .. ": " .. tostring(t) end end
    for _, t in ipairs(W.onScreen) do if tostring(t):find("#0") then bad[#bad + 1] = W.me .. ": " .. tostring(t) end end
    for _, e in ipairs(W.ns.Core.db.log or {}) do if tostring(e.m):find("#0") or tostring(e.m):find("Handed in 0") or tostring(e.m):find("quest 0") then bad[#bad + 1] = W.me .. " log: " .. tostring(e.m) end end
  end
  H.eq(table.concat(bad, " | "), "", "id 0: never '0' or '#0' in chat, on screen or in the log")
  H.eq(chatCount(Rup, "Handed in An Ogre's Captive."), 1, "id 0: 'Handed in' names the quest")
  H.eq(chatCount(L, "Took Dunston Checks Out and shared it with the party."), 1, "id 0: the leader's line names the quest")
  -- the leader's list and a follower's fallback by title (QS carries the title)
  local AU = Rap.AU
  H.ok(AU.leaderTitles["dunston checks out"], "the follower knows the leader's quest by title")
  H.eq(AU.questKey(0, "Dunston Checks Out"), "t:dunston checks out", "questKey: id 0 -> the title")
  H.eq(AU.questKey(94927, "Dunston Checks Out"), 94927, "questKey: the id when known")
  H.eq(AU.questKey(0, nil), nil, "questKey: nothing known -> nil")
end

-- ------------------------------------------------------------------ QUEST_PROGRESS five times: one CompleteQuest, one line
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local Rap = S.by.Rap
  round(S, { titles = TITLES, had = { [100] = { "Rap" } }, offers = {} })
  Rap.atNpc = true
  Rap.cur = 100
  Rap.env.CompleteQuest = function() Rap.did[#Rap.did + 1] = "CompleteQuest()" return true end
  for _ = 1, 5 do Rap.fire("QUEST_PROGRESS") end
  H.eq(count(Rap, "^CompleteQuest"), 1, "QUEST_PROGRESS five times: CompleteQuest once in this window")
  H.eq(chatCount(Rap, "Handed in"), 0, "no 'Handed in' before the quest is really handed in")
  Rap.fire("QUEST_COMPLETE"); pump(S)
  Rap.fire("QUEST_TURNED_IN", 100, 0, 0)
  H.eq(chatCount(Rap, "Handed in An Ogre's Captive."), 1, "one 'Handed in' line, from QUEST_TURNED_IN")
  H.eq(chatCount(Rap, "Took reward"), 0, "no reward line in chat (log only)")
end

-- ------------------------------------------------------------------ the other modes are unchanged
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local L, Rup, Rap = S.L, S.by.Rup, S.by.Rap
  for _, W in ipairs(S.chars) do W.AU.setQuestGivers("all") end
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup", "Rap" } }, offers = { 101 } })
  talk(S, L)
  H.eq(count(L, "^AcceptQuest"), 1, "Leader and followers: the leader hands in and takes at once (no wait)")
  H.eq(waitShown(L), nil, "… no wait line")
  flushAll(S)
  H.ok(Rup.fromShare[101] == "Rip", "… the share is accepted (Shared quests)")
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup", "Rap" } }, offers = { 101 }, noShare = { Rap = true } })
  talk(S, L); flushAll(S)
  Rap.fire("CHAT_MSG_ADDON", "WBXA", "QL|101", "PARTY", "Rip")
  talk(S, Rap)
  Rap.cur = 101; Rap.fire("QUEST_DETAIL"); pump(S)
  H.ok(Rap.fromNpc[101], "Leader and followers: a follower accepts the leader's quest from the NPC at once")
  H.eq(chatCount(L, "didn't get"), 0, "… and the leader gets no fallback line")
  for _, W in ipairs(S.chars) do W.AU.setQuestGivers("followers") end
  round(S, { titles = TITLES, had = {}, offers = { 101 } })
  talk(S, L)
  H.eq(count(L, "^AcceptQuest"), 0, "Followers only: the leader takes nothing")
  for _, W in ipairs(S.chars) do W.AU.setQuestGivers("off") end
  round(S, { titles = TITLES, had = { [100] = { "Rip" } }, offers = { 101 } })
  talk(S, L)
  H.eq(count(L, "^AcceptQuest"), 0, "Off: nothing accepted from quest givers")
  H.eq(count(L, "^GetQuestReward"), 1, "… Turn in quests still hands in")
end

-- ------------------------------------------------------------------ Shift
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local L, Rup = S.L, S.by.Rup
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup", "Rap" } }, offers = { 101 } })
  L.mods.shift = true
  talk(S, L)
  H.eq(count(L, "^SelectActiveQuest") + count(L, "^AcceptQuest"), 0, "Shift held on the leader: nothing handed in or taken")
  L.mods.shift = false
  talk(S, L); talk(S, S.by.Rap)
  Rup.mods.shift = true
  talk(S, Rup)
  H.eq(count(Rup, "^SelectActiveQuest"), 0, "Shift held on a follower: it does not hand in")
  Rup.mods.shift = false
  talk(S, Rup); flushAll(S)
  H.eq(count(L, "^AcceptQuest"), 1, "Shift released: Rup hands in, the leader takes")
  round(S, { titles = TITLES, had = {}, offers = { 101 } })
  Rup.mods.shift = true
  talk(S, L); pump(S)
  H.ok(not Rup.inLog[101], "Shift held on a follower: the share is not accepted")
end

-- ------------------------------------------------------------------ a stranger in the party; messages from non-members
do
  local S = squad({ "Rip", "Rup", "Rap" }, { stranger = "Zed" })
  local L, Rup = S.L, S.by.Rup
  round(S, { titles = TITLES, had = { [100] = { "Rip", "Rup", "Rap" } }, offers = { 101 } })
  talk(S, L)
  H.eq(waitShown(L), "Waiting for Rup, Rap to hand in at " .. NPC .. ".", "the stranger is never waited for")
  for _, kind in ipairs({ "QT|100|An Ogre's Captive", "QN|100|An Ogre's Captive" }) do L.fire("CHAT_MSG_ADDON", "WBXA", kind, "PARTY", "Zed") end
  H.eq(waitShown(L), "Waiting for Rup, Rap to hand in at " .. NPC .. ".", "QT / QN from a stranger: ignored")
  L.fire("CHAT_MSG_ADDON", "WBXA", "QN|100|An Ogre's Captive", "PARTY", "Nobody")
  L.fire("CHAT_MSG_ADDON", "WBXA", "QM|101|Dunston Checks Out", "PARTY", "Zed")
  H.eq(chatCount(L, "didn't get"), 0, "QM from a stranger: no line")
  Rup.fire("CHAT_MSG_ADDON", "WBXA", "QS|101|Dunston Checks Out|0", "PARTY", "Zed")
  H.ok(not Rup.AU.leaderTitles["dunston checks out"], "QS from a stranger: ignored")
  Rup.fire("CHAT_MSG_ADDON", "WBXA", "QS|101|Dunston Checks Out|0", "PARTY", "Rap")
  H.ok(not Rup.AU.leaderTitles["dunston checks out"], "QS from a follower (not the leader): ignored")
  -- a stranger's share is never accepted
  Rup.cur, Rup.sharer = 101, "Zed"
  Rup.fire("QUEST_DETAIL"); pump(S)
  H.ok(not Rup.inLog[101], "a quest a stranger shares: not accepted")
end

-- ------------------------------------------------------------------ owner, 15 Dec 2026: every follower gets every quest
local function logHas(W, text) for _, e in ipairs(W.ns.Core.db.log or {}) do if tostring(e.m):find(text, 1, true) then return true end end return false end
local function sentAt(W, pat) local n = 0; for _, m in ipairs(W.sent) do if m.msg:find(pat) then n = n + 1 end end return n end
local BRANT = { [200] = "Dying Wish", [201] = "Delivering Closure", [202] = "Drop the Hammer", [203] = "Frazzlespark's Crate", [204] = "Eye of Mugg", [205] = "The Twilight Threat" }
--- Demar Brant: three hand-ins, the first one opens the next quest of its chain by itself; three quests to take.
for _, names in ipairs({ { "Rip", "Rup", "Rap" }, { "Rip", "Rup", "Rap", "Rep", "Rop" } }) do
  for _, idZero in ipairs({ false, true }) do
    local S = squad(names, { idZero = idZero })
    local L = S.L
    local bad = {}
    local function check(ok, what) if not ok then bad[what] = (bad[what] or 0) + 1 end end
    local n = 0
    -- gap 0 = everyone talks at the same time, 0.4 = while the one before is still busy, 3 = one after the other
    for _, gap in ipairs(#names > 3 and { 0.4 } or { 0, 0.4, 3 }) do
      for _, order in ipairs(perms(names)) do
        n = n + 1
        round(S, { titles = BRANT, had = { [200] = names, [202] = names, [203] = names }, offers = { 201, 204, 205 }, chain = { [200] = 201 }, late = { [204] = true } })
        local early, lastDone = false, nil
        local accept = L.env.AcceptQuest
        L.env.AcceptQuest = function()
          for _, X in ipairs(S.chars) do if next(X.done) then early = true end end
          if not lastDone then lastDone = -1e9; for _, X in ipairs(S.chars) do if X ~= L then lastDone = math.max(lastDone, X.doneT or -1e9) end end; lastDone = S.t - lastDone end
          return accept()
        end
        for i = 2, #S.chars do
          local X = S.chars[i]
          X.doneT = nil
          X.AU.did = function(t) if t:find("^Handed in") then X.doneT = S.t end; X.ns.Core.print(t) end
        end
        for _, who in ipairs(order) do
          local W = S.by[who]
          W.atNpc = true; W.openList()
          if gap > 0 then run(S, gap) end
        end
        run(S, 20)
        L.env.AcceptQuest = accept
        check(not early, "the leader took a quest while someone still had one to hand in")
        check(order[#order] == L.me or (lastDone and lastDone <= 0.2), "the leader pauses after the last hand-in")
        for i = 2, #S.pushes do check(S.pushes[i].at - S.pushes[i - 1].at >= 0.19, "two shares closer than 0.2 s") end
        for _, W in ipairs(S.chars) do
          check(W.inLog[201] and W.inLog[204] and W.inLog[205], "a member without all three quests")
          if W ~= L then for _, q in ipairs({ 201, 204, 205 }) do check(W.fromNpc[q] and not W.fromShare[q], "a follower with its window open did not take it there"); check(W.gotQ[q] >= L.gotQ[q] + 0.19, "before a join offer could arrive"); check(W.gotQ[q] <= L.gotQ[201] + 1, "not all three within 1 s of the leader") end end
        end
        check(#S.pushes == 3, "not one push per quest")
      end
    end
    local t = {}
    for k, v in pairs(bad) do t[#t + 1] = k .. " (" .. v .. "x)" end
    table.sort(t)
    H.eq(table.concat(t, "; "), "", #names .. " members" .. (idZero and ", id 0" or "") .. ", " .. n .. " runs at one NPC with three hand-ins and three quests")
    H.ok(logHas(L, "quest Eye of Mugg (1 push) – Rup: npc, Rap: npc"), "the leader logs who got it")
  end
end
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local L, Rup, Rap = S.L, S.by.Rup, S.by.Rap
  -- busy: Rup has another NPC's window open when the share comes (closed, pushed again); with and without the game's lines
  for _, mute in ipairs({ false, true }) do
    round(S, { titles = BRANT, offers = { 204 }, mute = mute })
    talk(S, Rup)
    run(S, 1)
    H.ok(Rup.atNpc, "a window opened without a hand-in stays open")
    Rup.env.C_GossipInfo.GetAvailableQuests, Rup.keep = function() return {} end, Rup.env.C_GossipInfo.GetAvailableQuests
    Rup.AU.window.npc = "Some Vendor"
    run(S, 2)
    talk(S, L); run(S, 8)
    Rup.env.C_GossipInfo.GetAvailableQuests = Rup.keep
    H.eq(S.busy, 1, "Rup was busy for the first push")
    H.eq(#S.pushes, 2, "… and got a second one")
    H.ok(Rup.inLog[204] and Rup.fromShare[204] == "Rip" and Rap.fromShare[204] == "Rip", "both have it by share" .. (mute and " (the game says nothing)" or ""))
    H.eq(chatCount(L, "Took Eye of Mugg and shared it with the party."), 1, "still one chat line on the leader")
  end
  -- a follower that stays busy (a reward to choose): 3 tries, then told where to get it, and only that one
  round(S, { titles = BRANT, offers = { 204 } })
  Rup.atNpc, Rup.cur = true, 204
  Rup.AU.completeOpen = true
  talk(S, L); run(S, 12)
  H.eq(#S.pushes, 3, "stays busy: 3 pushes in all")
  H.ok(logHas(L, "quest Eye of Mugg (3 pushes) – Rup: didn't get it, Rap: share"), "the log says Rup didn't get it")
  H.eq(sentAt(L, "^QS|204|Eye of Mugg|0|" .. NPC .. "|Rup$"), 1, "Rup alone is told to take it from the NPC")
  Rup.AU.completeOpen = false; Rup.cur, Rup.atNpc = nil, false
  talk(S, Rup)
  H.ok(Rup.fromNpc[204], "… and takes it when it talks to the NPC")
  -- already on that quest; a full quest log
  round(S, { titles = BRANT, offers = { 204 }, full = { Rap = true } })
  Rup.inLog[204] = BRANT[204]
  talk(S, L); run(S, 12)
  H.eq(#S.pushes, 1, "already on that quest / quest log full: not pushed again")
  H.ok(logHas(L, "quest Eye of Mugg (1 push) – Rup: already had it, Rap: quest log full"), "the log says so")
  H.eq(chatCount(L, "Rap's quest log is full: it didn't get Eye of Mugg."), 1, "one line for the full quest log")
  -- can't be shared: told within a second; who has the window open takes it at once, the other gets one line
  round(S, { titles = BRANT, offers = { 205 }, unshareable = { [205] = true } })
  talk(S, Rup); run(S, 3)
  talk(S, L); run(S, 0.1)
  H.ok(not Rup.inLog[205], "unshareable: a join offer could still come")
  run(S, 0.2)
  H.ok(Rup.fromNpc[205], "… then Rup (window open) takes it")
  H.ok(not Rap.inLog[205], "Rap has no window open")
  run(S, 2)
  H.eq(chatCount(Rap, "Talk to " .. NPC .. " for The Twilight Threat."), 1, "Rap: one line where to get it")
  H.eq(chatCount(Rup, "Talk to"), 0, "Rup: no line")
  H.eq(#S.pushes, 0, "it was never pushed")
  -- judged unshareable only in QUEST_ACCEPTED: shared half a second later
  round(S, { titles = BRANT, offers = { 205 }, late = { [205] = true } })
  talk(S, L); run(S, 3)
  H.ok(Rup.fromShare[205] and Rap.fromShare[205] and sentAt(L, "^QS|205|.*|0|") <= 1, "not shareable yet in QUEST_ACCEPTED: shared a moment later")
  H.eq(chatCount(L, "can't be shared"), 0, "… without a 'can't be shared' line")
  -- no QD from Rap (an older version, a lost message): wait, then Take quests now
  round(S, { titles = BRANT, had = { [202] = { "Rip", "Rup", "Rap" } }, offers = { 204 } })
  local over = Rap.AU.handInsOver
  Rap.AU.handInsOver = function() end
  talk(S, L); talk(S, Rup); talk(S, Rap); run(S, 60)
  H.eq(waitShown(L), "Waiting for Rap to hand in at " .. NPC .. ".", "no QD from Rap: the leader waits for it")
  H.eq(count(L, "^AcceptQuest"), 0, "… and takes nothing")
  L.AU.waitFrame.button:Click(); run(S, 3)
  H.eq(count(L, "^AcceptQuest"), 1, "Take quests now: taken at once")
  H.ok(Rup.fromNpc[204], "… and Rup takes it from its open window")
  Rap.AU.handInsOver = over
  -- the NPC closes by itself after the last hand-in (no list): still QD
  round(S, { titles = BRANT, had = { [202] = { "Rup" } }, noList = true })
  talk(S, Rup); run(S, 2)
  H.eq(sentAt(Rup, "^QD|" .. NPC .. "$") > 0 and L.AU.npcDone.Rup[NPC:lower()] ~= nil, true, "the NPC's window closed after the hand-in: done there too")
  -- the list does not come back after Decline: one line, nothing taken, nobody told "done"
  round(S, { titles = BRANT, had = { [200] = { "Rup" }, [202] = { "Rup" } }, chain = { [200] = 201 }, noList = true })
  talk(S, Rup); run(S, 4)
  H.eq(L.AU.npcDone.Rup, nil, "one quest left to hand in: not done")
  H.eq(Rup.AU.lastNotice, "Talk to " .. NPC .. " again: 1 more to hand in.", "the line says so")
  -- a quest not finished on Rup: the leader does not wait for it once Rup was at the NPC
  round(S, { titles = BRANT, had = { [202] = { "Rip", "Rup", "Rap" } }, offers = { 204 } })
  Rup.done[202] = nil
  talk(S, Rup); run(S, 3); talk(S, Rap); run(S, 3); talk(S, L); run(S, 3)
  H.eq(count(L, "^AcceptQuest"), 1, "Rup's quest is not complete (the NPC showed it): nothing to wait for")
  -- titles: a window that never names the quest, and one that is replaced before the second look
  for _, W in ipairs(S.chars) do W.ns.Core.db.log = {} end
  round(S, { titles = BRANT, offers = {} })
  local id, title, text = Rap.env.GetQuestID, Rap.env.GetTitleText, Rap.env.GetQuestText
  Rap.atNpc = true
  Rap.env.GetQuestID, Rap.env.GetTitleText = function() return 0 end, function() return "" end
  Rap.env.GetQuestText = function() return "The cult is stirring again, and I have nobody left to send." end
  Rap.fire("QUEST_DETAIL"); run(S, 2)
  H.ok(logHas(Rap, 'quest "The cult is stirring again, and I have..." not accepted'), "no title: the start of the NPC's text")
  Rap.env.GetQuestText = function() return "" end
  Rap.fire("QUEST_DETAIL"); run(S, 2)
  H.ok(logHas(Rap, "quest the quest from " .. NPC .. " not accepted"), "no text either: the NPC")
  Rap.ns.Core.db.log = {}
  Rap.fire("QUEST_DETAIL"); Rap.fire("GOSSIP_SHOW"); run(S, 2)
  H.ok(not logHas(Rap, "not accepted"), "the next window is open: the late second look is dropped")
  H.ok(not logHas(Rap, "this quest"), "never the placeholder")
  Rap.env.GetQuestID, Rap.env.GetTitleText, Rap.env.GetQuestText = id, title, text
end
-- the game's throttle in the middle of it: the quest messages go out first, everyone still gets everything
do
  local names = { "Rip", "Rup", "Rap" }
  local S = squad(names)
  local L = S.L
  round(S, { titles = BRANT, had = { [200] = names, [202] = names, [203] = names }, offers = { 201, 204, 205 }, chain = { [200] = 201 } })
  -- 10 messages at once, then one a second, per client and prefix (the game's rule)
  for _, W in ipairs(S.chars) do
    local real, left, at = W.env.C_ChatInfo.SendAddonMessage, {}, {}
    W.env.C_ChatInfo.SendAddonMessage = function(prefix, ...)
      left[prefix] = math.min(10, (left[prefix] or 10) + (S.t - (at[prefix] or S.t))); at[prefix] = S.t
      if left[prefix] < 1 then return 3 end
      left[prefix] = left[prefix] - 1
      return real(prefix, ...)
    end
  end
  for i = 1, 9 do L.AU.send("QE", i, 1, "x", "y") end -- the leader's allowance is nearly used up
  for _, n in ipairs(names) do local W = S.by[n]; W.atNpc = true; W.openList() end
  run(S, 40)
  for i = 2, 3 do local W = S.chars[i]; H.ok(W.inLog[201] and W.inLog[204] and W.inLog[205], W.me .. " has all three quests in spite of the throttle") end
  H.eq(#L.ns.Compat.outbox, 0, "nothing is left waiting")
  H.eq(sentAt(L, "^QL|"), 1, "one quest list for the whole session")
end

-- ------------------------------------------------------------------ owner, 15 Dec 2026 evening: "way faster"
-- WoWBoxer's own waits for four quests, from the leader's hand-in until everyone has all four (was 4.6 s / 3.6 s)
for _, away in ipairs({ false, true }) do
  local names = { "Rip", "Rup", "Rap" }
  local S = squad(names)
  round(S, { titles = BRANT, had = { [200] = names }, offers = { 201, 203, 204, 205 }, late = { [203] = true } })
  talk(S, S.by.Rup); talk(S, S.by.Rap)
  if away then leave(S, S.by.Rup); leave(S, S.by.Rap) end
  run(S, 2)
  local t0, last = S.t, 0
  talk(S, S.L); run(S, 20)
  for _, W in ipairs(S.chars) do for _, q in ipairs({ 201, 203, 204, 205 }) do last = math.max(last, W.gotQ[q] and W.gotQ[q] - t0 or 99) end end
  H.ok(last <= (away and 1 or 0.4), "four quests on all three, windows " .. (away and "closed" or "open") .. ": " .. string.format("%.2f", last) .. " s")
  if away then H.eq(S.busy or 0, 0, "… nobody without a window was busy") end
end

-- ------------------------------------------------------------------ owner, 15 Dec 2026 17:22: from the follower's own window
do
  local names = { "Rip", "Rup", "Rap" }
  for _, idZero in ipairs({ false, true }) do
    local tag = idZero and " (id 0)" or ""
    local S = squad(names, { idZero = idZero })
    local L, Rup, Rap = S.L, S.by.Rup, S.by.Rap
    local function fresh() for _, W in ipairs(S.chars) do W.ns.Core.db.log = {} end end
    local function acks(W, id, r) return sentAt(W, "^QG|" .. id .. "|[^|]*|" .. r .. "$") end
    -- Sergeant Riftan: the hand-in opens the next quest by itself; it can't be shared
    fresh()
    round(S, { titles = BRANT, had = { [200] = names }, offers = { 201 }, chain = { [200] = 201 }, unshareable = { [201] = true } })
    for _, W in ipairs({ L, Rup, Rap }) do talk(S, W); run(S, 2) end
    run(S, 12)
    for _, W in ipairs({ Rup, Rap }) do
      H.ok(W.fromNpc[201] and W.gotQ[201] <= L.gotQ[201] + 0.3, W.me .. ": the unshareable quest from its open window, at once after the leader" .. tag)
      H.eq(chatCount(W, "Talk to"), 0, "… no Talk to line")
      H.eq(count(W, "^CloseQuest") + count(W, "^CloseGossip"), 0, "… its window was never closed")
      H.ok(acks(W, 201, "npc") >= 1, "… QG npc")
    end
    H.eq(#S.pushes, 0, "nothing pushed")
    H.ok(logHas(L, "quest Delivering Closure (0 pushes) – Rup: npc, Rap: npc"), "the log says npc for both" .. tag)
    H.eq(chatCount(L, "didn't get"), 0, "no 'didn't get' line on the leader")
    -- shareable, Rup's window open, Rap's not: npc and share; the share Rup did not need is not pushed again
    fresh()
    round(S, { titles = BRANT, offers = { 204 } })
    talk(S, Rup); run(S, 3); talk(S, L); run(S, 15)
    H.ok(Rup.fromNpc[204] and not Rup.fromShare[204] and Rap.fromShare[204] == "Rip" and not Rap.fromNpc[204], "window open: npc; window closed: share" .. tag)
    H.eq(#S.pushes, 1, "one push, no busy retry")
    H.ok(logHas(L, "quest Eye of Mugg (1 push) – Rup: npc, Rap: share"), "the log says which way")
    -- the share answered "already on that quest" / the quest arrives by share during the delay: not taken twice
    round(S, { titles = BRANT, offers = { 204 }, unshareable = { [204] = true } })
    talk(S, Rup); run(S, 3); talk(S, L); run(S, 0.1)
    H.eq(#Rup.AU.takeQueue, 1, "Rup waits a moment")
    Rup.inLog[204] = BRANT[204]; Rup.gotQ[204] = S.t; Rup.fire("QUEST_ACCEPTED", 204)
    run(S, 10)
    H.eq(count(Rup, "^AcceptQuest") + count(Rup, "^SelectAvailableQuest"), 0, "in the log meanwhile: skipped" .. tag)
    -- several in a row, shareable and not
    fresh()
    round(S, { titles = BRANT, had = { [202] = names }, offers = { 201, 203, 204, 205 }, unshareable = { [203] = true, [205] = true } })
    talk(S, L); talk(S, Rup); talk(S, Rap); run(S, 30)
    for _, W in ipairs({ Rup, Rap }) do
      local ok = true
      for _, q in ipairs({ 201, 203, 204, 205 }) do ok = ok and W.fromNpc[q] and W.gotQ[q] <= L.gotQ[201] + 1.2 end
      H.ok(ok, W.me .. ": four quests in a row, all within about a second" .. tag)
      H.eq(count(W, "^AcceptQuest"), 4, "… accepted once each")
      H.eq(#W.AU.takeQueue, 0, "… the queue is empty")
    end
    H.eq(#S.pushes, 2, "the two shareable ones pushed once each")
    -- another quest's window of the same NPC is open here: back to the list first
    round(S, { titles = BRANT, offers = { 204, 205 }, unshareable = { [204] = true } })
    Rup.atNpc = true; Rup.env.C_GossipInfo.SelectAvailableQuest(205); pump(S); run(S, 3)
    L.inLog[205] = BRANT[205] -- the leader has that one already: only 204 comes
    L.atNpc, L.cur = true, 204; L.fire("QUEST_DETAIL"); run(S, 10)
    H.ok(Rup.fromNpc[204], "another offer was open: declined, then the leader's quest from the list" .. tag)
    H.eq(count(Rup, "^DeclineQuest"), 1, "… declined once")
    -- the window is closed during the delay: one line for an unshareable quest, the share for the other
    round(S, { titles = BRANT, offers = { 205 }, unshareable = { [205] = true } })
    talk(S, Rup); run(S, 3); talk(S, L); run(S, 0.1); leave(S, Rup); run(S, 10)
    H.ok(not Rup.inLog[205] and chatCount(Rup, "Talk to " .. NPC .. " for The Twilight Threat.") == 1, "window closed during the delay: one Talk to line" .. tag)
    round(S, { titles = BRANT, offers = { 204 } })
    talk(S, Rup); run(S, 3); talk(S, L); run(S, 0.1); leave(S, Rup); run(S, 15)
    H.ok(Rup.fromShare[204] == "Rip", "… a shareable one is pushed again" .. tag)

    -- an escort nobody knew, window open: joined, never taken from the NPC
    fresh()
    round(S, { titles = BRANT, had = { [200] = names }, offers = { 201 }, chain = { [200] = 201 }, escorts = { [201] = true }, unshareable = { [201] = true } })
    for _, W in ipairs({ L, Rup, Rap }) do talk(S, W); run(S, 2) end
    run(S, 15)
    for _, W in ipairs({ Rup, Rap }) do
      H.ok(W.fromShare[201] == "confirm" and count(W, "^AcceptQuest") == 0, W.me .. ": an escort with the window open is joined, never taken from the NPC" .. tag)
      H.eq(chatCount(W, "is an escort"), 0, "… no line")
    end
    H.ok(logHas(L, "quest Delivering Closure (0 pushes) – Rup: join, Rap: join"), "the log says join" .. tag)
    -- the join offer comes late, in the middle of the delay
    round(S, { titles = BRANT, offers = { 205 }, unshareable = { [205] = true } })
    talk(S, Rup); run(S, 3); talk(S, L); run(S, 0.1)
    Rup.fire("QUEST_ACCEPT_CONFIRM", "Rip", BRANT[205]); run(S, 15)
    H.ok(Rup.fromShare[205] == "confirm" and count(Rup, "^AcceptQuest") == 0, "the join offer during the delay wins" .. tag)
    -- a stranger's join offer changes nothing
    round(S, { titles = BRANT, offers = { 205 }, unshareable = { [205] = true } })
    talk(S, Rup); run(S, 3); talk(S, L); run(S, 0.1)
    Rup.fire("QUEST_ACCEPT_CONFIRM", "Zed", BRANT[205]); run(S, 10)
    H.ok(Rup.fromNpc[205] and count(Rup, "^ConfirmAcceptQuest") == 0, "a stranger's join offer: not joined, the quest still comes from the NPC" .. tag)
    -- a known escort without a join offer: one line, also when it talks to the NPC again
    for _, share in ipairs({ true, false }) do
      round(S, { titles = BRANT, offers = { 205 }, unshareable = not share and { [205] = true } or {} })
      Rup.ns.Core.db.escortQuests = { [205] = true }
      talk(S, Rup); run(S, 3); talk(S, L); run(S, 4)
      H.eq(chatCount(Rup, "is an escort"), 0, "no line before 5 s")
      run(S, 12)
      H.eq(chatCount(Rup, "The Twilight Threat is an escort, join it from the leader or ask him to share it."), 1, "no join within 5 s: one line" .. tag)
      talk(S, Rup); run(S, 10)
      H.ok(not Rup.fromNpc[205] and count(Rup, "^AcceptQuest") == 0, "… and never from the NPC")
      H.eq(chatCount(Rup, "is an escort"), 1, "… still one line")
      H.eq(#S.pushes, share and 1 or 0, "… no busy retries")
    end
    -- Shift on the follower when its moment is over
    round(S, { titles = BRANT, offers = { 204 } })
    talk(S, Rup); run(S, 3); Rup.mods.shift = true; talk(S, L); run(S, 12)
    H.ok(not Rup.inLog[204] and count(Rup, "^AcceptQuest") == 0, "Shift held: not taken" .. tag)
    H.eq(#S.pushes, 1, "… and not pushed again")
    H.ok(acks(Rup, 204, "shift") >= 1, "… the leader is told")
    Rup.mods.shift = false
    -- a stranger's and another follower's QS
    round(S, { titles = BRANT, offers = { 204 } })
    talk(S, Rup); run(S, 3)
    for _, who in ipairs({ "Zed", "Rap" }) do Rup.fire("CHAT_MSG_ADDON", "WBXA", "QS|204|Eye of Mugg|0|" .. NPC, "PARTY", who) end
    run(S, 10)
    H.ok(not Rup.inLog[204] and #Rup.AU.takeQueue == 0, "QS from a stranger or a follower: nothing taken" .. tag)
    for _, W in ipairs(S.chars) do
      local bad = {}
      for _, e in ipairs(W.ns.Core.db.log or {}) do if e.l == "error" then bad[#bad + 1] = e.m end end
      H.eq(table.concat(bad, "; "), "", W.me .. ": no errors" .. tag)
    end
  end
end

-- ------------------------------------------------------------------ migration of the old default
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local W, AU = S.L, S.L.AU
  local s = W.ns.Core.db.settings
  local function relog() W.chat = {}; AU.migrateQuestGivers() end
  s.auto = { questGivers = "all", questShared = true }
  relog()
  H.eq(AU.questGiverMode(), "squad", "the old default (Leader and followers) gets the main mode")
  H.eq(chatCount(W, "Quest givers is now \"Leader takes, squad hands in first\""), 1, "… with one chat line")
  relog()
  H.eq(#W.chat, 0, "… once: the next login says nothing")
  AU.setQuestGivers("all"); relog()
  H.eq(AU.questGiverMode(), "all", "picking Leader and followers afterwards stays")
  s.auto = { quests = true }
  relog()
  H.ok(AU.questGiverMode() == "squad" and AU.on("questShared"), "the old Accept quests tick (on) gets the main mode too")
  for _, v in ipairs({ "followers", "off" }) do
    s.auto = { questGivers = v, questShared = true }
    relog()
    H.ok(AU.questGiverMode() == v and #W.chat == 0 and s.auto.qgSquad == nil, "an explicit " .. v .. " stays, nothing written, no line")
  end
  s.auto = {}
  relog()
  H.ok(AU.questGiverMode() == "off" and s.auto.questGivers == nil and #W.chat == 0, "nothing stored: unchanged (Off), nothing written")
end

-- ------------------------------------------------------------------ invites: the sender is logged; the squad's own are accepted
do
  local S = squad({ "Rip", "Rup", "Rap" })
  local W, ns, AU = S.L, S.L.ns, S.L.AU
  for _, m in ipairs(ns.Core.db.squads[1].members) do m.realm = "And" end
  AU.set("invite", true)
  local n = 0
  W.env.AcceptGroup = function() n = n + 1; return true end
  for _, name in ipairs({ "Rap", "Rap-And", "Rap And", "rap", "RAP-And", "Rup" }) do
    local before = n
    AU.pending = {}
    W.fire("PARTY_INVITE_REQUEST", name)
    H.eq(n, before + 1, "the leader accepts its squad's invite: " .. name)
  end
  AU.pending = {}
  W.fire("PARTY_INVITE_REQUEST", "Zed-Silvermoon")
  local last = ns.Core.db.log[#ns.Core.db.log].m
  H.eq(last, "auto: the invite from Zed-Silvermoon was not accepted (not in your squad; Accept from: Squad)", "a refused invite names the sender")
  local before = n
  AU.pending = {}
  W.fire("PARTY_INVITE_REQUEST", "Rap-OtherRealm")
  H.eq(n, before + 1, "an invite is matched by the name (the realm part is not needed to accept the squad's own invites)")
  H.eq(AU.handDiag().inviteRefused.from, "Zed-Silvermoon", "the diagnose has the last refused invite")
end

os.exit(H.report("squad hands in first (14 Dec)") and 0 or 1)
