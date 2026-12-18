-- WS-H Discord check, 18 Dec 2026 (items for E):
-- 2. Contorted: a Starter Edition account shows "ok" for everyone, the leader never hears it (Forever 1.60.1: trial
--    accounts cannot send addon messages). 3. Contorted: the team box was off screen after a resize. 4. Mhortar: "No
--    free macro slot" at "10 of 18" – Forever has no MAX_*_MACROS globals; the real numbers come from the game.
-- 5. Zazi: Abandon together "never worked" – checked once with 1.3.1 on Forever two-part names (different first
--    names, and the Mille pair), through the real C_QuestLog hooks.
-- 1. fp5249: "Mille mor" + "Mille far" (Forever two-part names, lower-case surnames, both level 19). The leader showed
--    "no signal" for Mille far while the follower showed ok. Every way that squad can be made: Use my party + Send,
--    typed by hand with the full names, with and without the game giving the player's own surname.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function errors(ns)
  local n = {}
  for _, e in ipairs(ns.Core.db.log) do if e.l == "error" then n[#n + 1] = e.m end end
  return table.concat(n, " | ")
end
local function logHas(ns, pat) for _, e in ipairs(ns.Core.db.log) do if e.m:find(pat, 1, true) then return true end end return false end

--- Forever clients in one party. Each sees the others as party1..: UnitName = first name, realm = the surname;
--- addon messages arrive from "First Surname". ownRealm: UnitName("player") gives the surname too.
local function cluster(chars, ownRealm, level, setup)
  local clients = {}
  for i, c in ipairs(chars) do
    local party, info, k = {}, {}, 0
    for j, o in ipairs(chars) do
      if j ~= i then
        k = k + 1
        party["party" .. k] = o.name
        info["party" .. k] = { class = o.class, race = "Human", level = level, leader = o.lead, realm = o.realm }
      end
    end
    local W = Mock.new(H, { name = c.name, class = c.class, race = "Human", faction = "Alliance", level = level, party = party, partyInfo = info })
    W.player.leader = c.lead == true
    if ownRealm then W.player.realm = c.realm end
    if setup then setup(W, i) end
    local ns = H.loadAddon({ env = W.env })
    W.fire("ADDON_LOADED", "WoWBoxer")
    W.fire("PLAYER_LOGIN")
    ns.Core.cdb.guide = "done"
    for _, sp in ipairs(ns.Data.spells[c.class:lower()]) do if sp.level <= level and sp.gate ~= "talent" then W.known[sp.name] = true end end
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
    local q = c.ns.Sync.queue
    for j = #q, 1, -1 do if q[j].kind == "squad" then table.insert(q, 1, table.remove(q, j)); break end end
    H.ok(q[1] and q[1].kind == "squad", "Review card for the squad on " .. c.sender)
    c.ns.Sync.accept()
    c.ns.UI.panels.share.importBtn:Click()
  end
  return s
end

--- The same squad typed by hand on every client (full names, no realm field), this client's own member found by name.
local function typedSquad(clients, members)
  for _, c in ipairs(clients) do
    local list = {}
    for i, m in ipairs(members) do list[i] = { name = m.name, cls = m.cls, race = "human", role = m.role, leader = m.leader } end
    local s = c.ns.State.newSquad({ name = "Mille", members = list })
    c.ns.Core.db.squads = { s }; c.ns.Core.db.active = s.id
    c.ns.Core.cdb.squadId, c.ns.Core.cdb.memberId = nil, nil
  end
end

local function prove(clients, beat, tag)
  beat()
  local n = #clients - 1
  for i, c in ipairs(clients) do
    local who = tag .. c.sender .. ": "
    local s, me = c.ns.Core.me()
    H.ok(me and me.cls == c.c.class:lower(), who .. "finds itself (" .. tostring(me and me.cls) .. ")")
    H.ok(me and (me.leader == true) == (i == 1), who .. (i == 1 and "is the leader" or "is a follower"))
    H.ok(s and #s.members == #clients, who .. "squad of " .. #clients)
    local sig = 0
    for _, r in ipairs(c.ns.Team.rows()) do if not r.me and r.st ~= nil then sig = sig + 1 end end
    H.eq(sig, n, who .. "every other member has a signal in the team box")
    local ready = 0
    for _, r in ipairs(c.ns.Squad.readiness()) do if not r.me and r.signal then ready = ready + 1 end end
    H.eq(ready, n, who .. "Squad page: every other member has a signal")
    H.ok(not logHas(c.ns, "dropped WBX"), who .. "no message thrown away as our own")
    H.eq(errors(c.ns), "", who .. "no errors")
  end
end

local MILLE = {
  { name = "Mille", realm = "mor", class = "WARRIOR", lead = true },
  { name = "Mille", realm = "far", class = "PRIEST" },
}
local TYPED = {
  { name = "Mille mor", cls = "warrior", role = "tank", leader = true },
  { name = "Mille far", cls = "priest", role = "healer" },
}

-- ======================================================================== 1. Mille mor + Mille far
do
  local C = H.loadAddon({ env = Mock.new(H, { name = "Mille", class = "PRIEST" }).env }).Compat
  H.eq(C.fullKey("Mille", "far"), "mille far", "unit name + lower-case surname")
  H.eq(C.fullKey("Mille far"), "mille far", "sender Mille far: the same key")
  local list = { { name = "Mille mor" }, { name = "Mille far" } }
  H.eq(C.findByName(list, "Mille far"), list[2], "sender Mille far finds Mille far")
  H.eq(C.findByName(list, "Mille mor"), list[1], "sender Mille mor finds Mille mor")
  local list2 = { { name = "Mille" }, { name = "Mille", realm = "far" } }
  H.eq(C.findByName(list2, "Mille far"), list2[2], "Use my party squad: Mille far finds its member")
  H.eq(C.findByName(list2, "Mille mor"), list2[1], "Use my party squad: Mille mor = the member without a surname")
end
for _, own in ipairs({ false, true }) do
  local o = own and ", own surname known" or ""
  do
    local tag = "[Mille, Use my party" .. o .. "] "
    local clients, deliver, beat = cluster(MILLE, own, 19)
    shareSquad(clients, deliver)
    prove(clients, beat, tag)
  end
  do
    local tag = "[Mille, typed full names" .. o .. "] "
    local clients, _, beat = cluster(MILLE, own, 19)
    typedSquad(clients, TYPED)
    prove(clients, beat, tag)
  end
  do
    -- the follower leads the party list order differently: Mille far is the leader
    local tag = "[Mille far leads" .. o .. "] "
    local rev = { { name = "Mille", realm = "far", class = "PRIEST", lead = true }, { name = "Mille", realm = "mor", class = "WARRIOR" } }
    local clients, deliver, beat = cluster(rev, own, 19)
    shareSquad(clients, deliver)
    prove(clients, beat, tag)
  end
  do
    -- a squad left by 1.3.0: both saved as plain "Mille"; the party tells them apart (surname = realm)
    local tag = "[Mille, first names only" .. o .. "] "
    local clients, _, beat = cluster(MILLE, own, 19)
    typedSquad(clients, { { name = "Mille", cls = "warrior", role = "tank", leader = true }, { name = "Mille", cls = "priest", role = "healer" } })
    prove(clients, beat, tag)
  end
end

-- ======================================================================== 2. Starter Edition: says so plainly
do
  local tag = "[Starter Edition] "
  local clients, deliver, beat = cluster(MILLE, true, 19)
  shareSquad(clients, deliver)
  local B = clients[2]
  B.W.env.IsTrialAccount = function() return true end
  -- the game drops everything the trial account sends: the leader hears nothing from Mille far
  -- a fresh party: the leader has never heard Mille far (the game dropped everything it sent)
  local A0 = clients[1]
  A0.ns.Team.peers, A0.ns.Team.extras, A0.ns.Team.ids, A0.ns.Compat.heard = {}, {}, {}, {}
  for _, c in ipairs(clients) do c.ns.Team.lastId, c.ns.Team.lastIdAt = nil, nil; c.ns.Team.sendId(true); c.ns.Team.send(true) end
  B.W.sent = {}
  -- from now on the server drops whatever the trial account sends (Forever 1.60.1)
  local realSend = B.W.env.C_ChatInfo.SendAddonMessage
  B.W.env.C_ChatInfo.SendAddonMessage = function() return 0 end
  deliver()
  H.eq(B.ns.Compat.trialAccount(), "Starter Edition", tag .. "detected")
  H.eq(clients[1].ns.Compat.trialAccount(), nil, tag .. "the leader's account is not a trial")
  -- on the trial client itself: team box row, /wbx team, the Squad page
  local me
  for _, r in ipairs(B.ns.Team.rows()) do if r.me then me = r end end
  H.ok(me and me.flags[1] and me.flags[1][1] == "Starter Edition: sends nothing", tag .. "team box: its own row says so")
  H.ok(me and me.why and me.why[1][2]:find("does not let trial accounts send addon messages", 1, true), tag .. "team box: the reason on hover")
  H.ok(B.ns.Team.whyHidden():find(B.ns.Compat.TRIAL_LINE, 1, true), tag .. "/wbx team says so")
  B.W.chat = {}
  B.W.env.SlashCmdList.WOWBOXER("team")
  H.ok(B.W.chatHas("Starter Edition account: the game does not let it send squad messages"), tag .. "/wbx team prints the line")
  B.ns.UI.Open("squad"); B.ns.SquadPages.select(B.ns.UI.panels.squad, "ready"); B.ns.UI.Refresh()
  local f = B.ns.UI.panels.squad.frames.ready
  H.ok(f.note:GetText():find("Starter Edition account", 1, true), tag .. "Squad page Readiness says so")
  -- on the leader: Mille far is silent, the reason names the trial case
  local A = clients[1]
  local far
  for _, r in ipairs(A.ns.Team.rows()) do if not r.me then far = r end end
  H.ok(far and far.st == nil, tag .. "leader: no signal from Mille far")
  H.ok(far and far.why and far.why[1] and far.why[1][2]:find("Starter Edition (free trial) account", 1, true),
    tag .. "leader: the reason mentions Starter Edition: " .. tostring(far and far.why and far.why[1] and far.why[1][2]))
  -- the trial client still hears the leader (it only cannot send)
  local lead
  for _, r in ipairs(B.ns.Team.rows()) do if not r.me then lead = r end end
  H.ok(lead and lead.st ~= nil, tag .. "the trial client still hears the leader")
  H.eq(errors(B.ns), "", tag .. "no errors")
  B.W.env.C_ChatInfo.SendAddonMessage = realSend
  -- the Veteran trial and GameLimitedMode count too; a paid account says nothing
  B.W.env.IsTrialAccount = nil
  B.W.env.IsVeteranTrialAccount = function() return true end
  H.eq(B.ns.Compat.trialAccount(), "veteran trial", tag .. "veteran trial")
  B.W.env.IsVeteranTrialAccount = nil
  B.W.env.GameLimitedMode_IsActive = function() return true end
  H.eq(B.ns.Compat.trialAccount(), "Starter Edition", tag .. "GameLimitedMode")
  B.W.env.GameLimitedMode_IsActive = function() error("no") end
  H.eq(B.ns.Compat.trialAccount(), nil, tag .. "an API that errors: not a trial")
end

-- ======================================================================== 3. team box on screen + /wbx team reset
do
  local tag = "[team box] "
  local clients, deliver, beat = cluster(MILLE, true, 19)
  shareSquad(clients, deliver)
  beat()
  local A = clients[1]
  local TF = A.ns.TeamFrame
  -- saved far right/bottom on a big window (what a drag on 2560x1440 leaves)
  A.ns.Core.db.settings.teamPos = { "TOPLEFT", "BOTTOMLEFT", 2300, 300 }
  if TF.frame then TF.place(TF.frame); TF.frame:Hide() end
  TF.Refresh()
  local f = TF.frame
  H.ok(f and f:IsShown(), tag .. "shown")
  local sw, sh = A.W.env.UIParent:GetWidth(), A.W.env.UIParent:GetHeight()
  local function onScreen() return f:GetLeft() >= 0 and f:GetRight() <= sw + 0.5 and f:GetBottom() >= -0.5 and f:GetTop() <= sh + 0.5 end
  H.ok(onScreen(), tag .. "clamped on show: " .. f:GetLeft() .. "," .. f:GetTop())
  H.eq(A.ns.Core.db.settings.teamPos[1], "TOPLEFT", tag .. "the clamped place is saved")
  -- the window gets smaller while the box shows: DISPLAY_SIZE_CHANGED pulls it back
  A.W.screen.w, A.W.screen.h = 1024, 600
  A.W.env.UIParent._w, A.W.env.UIParent._h = 1024, 600
  sw, sh = 1024, 600
  H.ok(not onScreen(), tag .. "off screen after the resize (precondition)")
  A.W.fire("DISPLAY_SIZE_CHANGED"); A.W.flush()
  H.ok(onScreen(), tag .. "back on screen after DISPLAY_SIZE_CHANGED")
  -- above the top edge (a saved TOPRIGHT with a positive y)
  A.ns.Core.db.settings.teamPos = { "TOPRIGHT", "TOPRIGHT", -10, 400 }
  TF.place(f); A.W.fire("UI_SCALE_CHANGED"); A.W.flush()
  H.ok(onScreen(), tag .. "back on screen after UI_SCALE_CHANGED")
  -- /wbx team reset: the default place, saved place gone
  A.W.chat = {}
  A.W.env.SlashCmdList.WOWBOXER("team reset")
  H.eq(A.ns.Core.db.settings.teamPos, nil, tag .. "reset forgets the saved place")
  local p, _, rp, x, y = f:GetPoint(1)
  H.eq(table.concat({ p, rp, x, y }, " "), "TOPRIGHT TOPRIGHT -200 -220", tag .. "reset: default place")
  H.ok(onScreen(), tag .. "reset: on screen")
  H.ok(A.W.chatHas("Team box back at its default place"), tag .. "reset prints a line")
  H.ok(f:IsShown(), tag .. "still shown")
  -- a box that is on screen is never moved
  A.ns.Core.db.settings.teamPos = { "TOPLEFT", "BOTTOMLEFT", 100, 400 }
  TF.place(f)
  H.eq(TF.clamp(), false, tag .. "on screen: not moved")
  H.eq(A.ns.Core.db.settings.teamPos[3], 100, tag .. "on screen: the saved place stays")
  H.eq(errors(A.ns), "", tag .. "no errors")
end

-- ======================================================================== 4. macro limits from the game
do
  local tag = "[macro limits] "
  local W = Mock.new(H, { name = "Mhortar", class = "PRIEST", level = 19 })
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  ns.Core.cdb.guide = "done"
  local sq = ns.State.newSquad({ name = "Solo", members = { { name = "Mhortar", cls = "priest", race = "human", role = "healer", leader = true } } })
  ns.Core.db.squads = { sq }; ns.Core.db.active = sq.id
  for _, sp in ipairs(ns.Data.spells.priest) do if sp.level <= 19 and sp.gate ~= "talent" then W.known[sp.name] = true end end
  local C = ns.Compat
  -- Forever: no globals (what every diagnose showed)
  W.env.MAX_ACCOUNT_MACROS, W.env.MAX_CHARACTER_MACROS = nil, nil
  local a, c, src = C.macroLimits()
  H.eq(table.concat({ a, c, src }, " "), "120 18 fallback/fallback", tag .. "nothing known, no character macro: the fallback")
  -- one character macro: its index tells where the general slots end (mock: 120)
  W.addMacro("Mine", "/say hi", true)
  a, c, src = C.macroLimits()
  H.eq(a .. " " .. src, "120 index/fallback", tag .. "general slots read from the macro indexes")
  -- the game's constants win
  W.env.Constants = { MacroConsts = { MAX_ACCOUNT_MACROS = 120, MAX_CHARACTER_MACROS = 30 } }
  a, c, src = C.macroLimits()
  H.eq(table.concat({ a, c, src }, " "), "120 30 consts/consts", tag .. "Constants.MacroConsts")
  H.eq(C.learnMacroLimit(true), nil, tag .. "with the game's constants nothing is learned")
  -- the game refuses a character macro at 10 (Mhortar: 6 general + 10 WBX, "10 of 18")
  W.env.Constants = nil
  W.maxChar = 10
  for i = 2, 10 do W.addMacro("Own" .. i, "/say " .. i, true) end
  for i = 1, 6 do W.addMacro("Gen" .. i, "/say g" .. i, false) end
  ns.Core.sync({}); W.flush()
  local _, c2, src2 = C.macroLimits()
  H.eq(c2 .. " " .. src2, "10 index/fallback+learned", tag .. "the refusal teaches the real character limit")
  H.eq(ns.Core.db.macroLimit and ns.Core.db.macroLimit.char, 10, tag .. "kept in WoWBoxerDB")
  H.ok(logHas(ns, "is the real limit here"), tag .. "one log line")
  -- the next plan uses general slots (named for this character) instead of 'no free macro slot'
  local ctx = ns.Core.compute()
  H.eq(ctx.macros.free, 0, tag .. "no character slot left in the plan")
  local gen = 0
  for _, it in ipairs(ctx.macros.items) do if it.account and it.status == "create" then gen = gen + 1 end end
  H.ok(gen > 0, tag .. "the next Apply makes them in general slots: " .. gen)
  H.eq(C.probe().macroSrc, "index/fallback+learned", tag .. "the diagnose says where the numbers come from")
end

-- ======================================================================== 5. Abandon together, Forever names, 1.3.1
--- A Forever quest log (C_QuestLog) with the abandon calls; hooksecurefunc that really hooks.
local function foreverQuests(W)
  local env = W.env
  local L = { quests = { { 101, "Wolves", false }, { 102, "Done Deal", true } }, calls = {} }
  local function byId(id) for i, q in ipairs(L.quests) do if q[1] == id then return i, q end end end
  env.C_QuestLog = {
    GetLogIndexForQuestID = function(id) return (byId(id)) end,
    IsComplete = function(id) local _, q = byId(id); return q and q[3] or false end,
    GetTitleForQuestID = function(id) local _, q = byId(id); return q and q[2] end,
    GetNumQuestLogEntries = function() return #L.quests end,
    GetInfo = function(i) local q = L.quests[i]; if q then return { questID = q[1], title = q[2], isHeader = false } end end,
    IsQuestFlaggedCompleted = function(id) return L.turnedIn and L.turnedIn[id] or false end,
    -- q[4] = false: a quest without objectives (talk-to); else one objective
    GetQuestObjectives = function(id) local _, q = byId(id); if not q then return {} end
      if q[4] == false then return {} end
      return { { text = "x", finished = q[3] } } end,
    SetSelectedQuest = function(id) L.sel = id end,
    GetSelectedQuest = function() return L.sel end,
    SetAbandonQuest = function() L.abandoning = L.sel end,
    GetAbandonQuest = function() return L.abandoning or 0 end,
    AbandonQuest = function()
      L.calls[#L.calls + 1] = "AbandonQuest(" .. tostring(L.abandoning) .. ")"
      local i = byId(L.abandoning)
      if i then table.remove(L.quests, i) end
      L.abandoning = nil
    end,
  }
  env.AbandonQuest = function() return env.C_QuestLog.AbandonQuest() end
  env.SetAbandonQuest, env.GetAbandonQuestName, env.SelectQuestLogEntry, env.GetQuestLogSelection = nil, nil, nil, nil
  env.GetNumQuestLogEntries, env.GetQuestLogTitle = nil, nil
  env.hooksecurefunc = function(a, b, c)
    local t, name, fn = env, a, b
    if type(a) == "table" then t, name, fn = a, b, c end
    local orig = t[name]
    t[name] = function(...) orig(...); fn(...) end
  end
  function L.has(id) return byId(id) ~= nil end
  W.questLog = L
  return L
end
local TRIO = {
  { name = "Zephyr", realm = "Nightwind", class = "WARRIOR", lead = true },
  { name = "Serasi", realm = "Dawnstar", class = "PRIEST" },
  { name = "The", realm = "Blesser", class = "PALADIN" },
}
for _, case in ipairs({ { "three first names", TRIO }, { "Mille mor + Mille far", MILLE } }) do
  for _, mode in ipairs({ "auto", "ask" }) do
    local tag = "[Abandon together, " .. case[1] .. ", " .. mode .. "] "
    local clients, deliver, beat = cluster(case[2], true, 19, function(W) foreverQuests(W) end)
    shareSquad(clients, deliver)
    beat()
    for i = 2, #clients do clients[i].ns.Auto.setAbandonMode(mode) end
    local A = clients[1]
    -- the leader abandons Wolves from its quest log (Blizzard's dialog: select, SetAbandonQuest, AbandonQuest)
    local QL = A.W.env.C_QuestLog
    QL.SetSelectedQuest(101); QL.SetAbandonQuest(); QL.AbandonQuest()
    H.ok(not A.W.questLog.has(101), tag .. "the leader abandoned Wolves")
    local sentQA = 0
    for _, m in ipairs(A.W.sent) do if m.msg:find("^QA|101") then sentQA = sentQA + 1 end end
    H.eq(sentQA, 1, tag .. "the leader sends one QA")
    deliver()
    for i = 2, #clients do
      local c = clients[i]
      local who = tag .. c.sender .. ": "
      if mode == "auto" then
        H.ok(not c.W.questLog.has(101), who .. "abandoned it too")
      else
        H.ok(c.ns.UI.popup and c.ns.UI.popup:IsShown(), who .. "asks")
        H.ok(c.W.questLog.has(101), who .. "nothing before the click")
        c.ns.UI.popup.btns[1]:Click(); c.W.flush()
        H.ok(not c.W.questLog.has(101), who .. "Abandon abandons it")
      end
      H.ok(c.W.questLog.has(102), who .. "the completed quest stays")
      H.eq(errors(c.ns), "", who .. "no errors")
    end
  end
end

-- ======================================================================== 5b. The Karnitol Shipwreck (owner, 18 Dec, test.12)
-- The leader abandoned it, both followers kept it and nobody logged why. Every way that can happen on Forever:
local function karnitol(tag, leaderAct, followerSetup)
  local clients, deliver, beat = cluster(TRIO, true, 19, function(W)
    local L = foreverQuests(W)
    L.quests[#L.quests + 1] = { 1003, "The Karnitol Shipwreck", false }
  end)
  shareSquad(clients, deliver)
  beat()
  for i = 2, #clients do
    clients[i].ns.Auto.setAbandonMode("auto")
    if followerSetup then followerSetup(clients[i]) end
  end
  local A = clients[1]
  leaderAct(A)
  deliver()
  return clients
end
local function dropped(clients, tag, want)
  for i = 2, #clients do
    local c = clients[i]
    local has = false
    for _, q in ipairs(c.W.questLog.quests) do if q[2] == "The Karnitol Shipwreck" then has = true end end
    H.eq(has, not want, tag .. c.sender .. (want and ": abandoned it too" or ": kept it"))
    H.eq(errors(c.ns), "", tag .. c.sender .. ": no errors")
  end
end
-- 1) the dialog's SetAbandonQuest never fired and GetAbandonQuest says 0: the selected quest names it
do
  local tag = "[Karnitol, GetAbandonQuest 0] "
  local clients = karnitol(tag, function(A)
    local QL = A.W.env.C_QuestLog
    local realGet = QL.GetAbandonQuest
    QL.GetAbandonQuest = function() return 0 end
    QL.SetSelectedQuest(1003); QL.SetAbandonQuest(); QL.AbandonQuest()
    QL.GetAbandonQuest = realGet
  end)
  dropped(clients, tag, true)
  local ll = {}
  for _, e in ipairs(clients[1].ns.Core.db.log) do if e.m:find("abandon", 1, true) then ll[#ll + 1] = e.m end end
  H.ok(logHas(clients[1].ns, "you abandoned The Karnitol Shipwreck (1003) – told the squad"), tag .. "the leader logs what it told: " .. table.concat(ll, " | "))
end
-- 2) an Abandon cancelled earlier left another quest captured: the quest really abandoned wins
do
  local tag = "[Karnitol, cancelled abandon before] "
  local clients = karnitol(tag, function(A)
    local QL = A.W.env.C_QuestLog
    QL.SetSelectedQuest(101); QL.SetAbandonQuest()        -- Wolves: Abandon clicked, then Cancel
    A.W.questLog.abandoning = nil
    QL.SetSelectedQuest(1003); A.W.questLog.abandoning = 1003  -- the client sets it without our hook
    QL.AbandonQuest()
    A.W.fire("QUEST_REMOVED", 1003); A.W.flush()
  end)
  dropped(clients, tag, true)
  for i = 2, #clients do H.ok(clients[i].W.questLog.has(101), tag .. clients[i].sender .. ": Wolves stays") end
end
-- 3) no hook fired at all (another way to abandon): QUEST_REMOVED without a hand-in tells the squad
do
  local tag = "[Karnitol, no hook] "
  local clients = karnitol(tag, function(A)
    local L = A.W.questLog
    for i, q in ipairs(L.quests) do if q[1] == 1003 then table.remove(L.quests, i) end end
    A.W.fire("QUEST_REMOVED", 1003)
    A.W.flush()
  end)
  dropped(clients, tag, true)
  H.ok(logHas(clients[1].ns, "left your quest log without a hand-in"), tag .. "the leader logs the safety net")
end
-- 4) a hand-in is not an abandon: QUEST_TURNED_IN, then QUEST_REMOVED – the followers keep theirs
do
  local tag = "[Karnitol, handed in] "
  local clients = karnitol(tag, function(A)
    local L = A.W.questLog
    for i, q in ipairs(L.quests) do if q[1] == 1003 then table.remove(L.quests, i) end end
    L.turnedIn = { [1003] = true }
    A.W.fire("QUEST_TURNED_IN", 1003, 0, 0)
    A.W.fire("QUEST_REMOVED", 1003)
    A.W.flush()
  end)
  dropped(clients, tag, false)
  local qa = 0
  for _, m in ipairs(clients[1].W.sent) do if m.msg:find("^QA|") then qa = qa + 1 end end
  H.eq(qa, 0, tag .. "no QA")
  -- flagged completed without the event (the event can be missed): still no abandon
  local clients2 = karnitol(tag, function(A)
    local L = A.W.questLog
    for i, q in ipairs(L.quests) do if q[1] == 1003 then table.remove(L.quests, i) end end
    L.turnedIn = { [1003] = true }
    A.W.fire("QUEST_REMOVED", 1003); A.W.flush()
  end)
  dropped(clients2, tag .. "flagged ", false)
end
-- 5) hooks and QUEST_REMOVED both fire: one QA
do
  local tag = "[Karnitol, hook + removed] "
  local sent = 0
  local clients = karnitol(tag, function(A)
    local QL = A.W.env.C_QuestLog
    QL.SetSelectedQuest(1003); QL.SetAbandonQuest(); QL.AbandonQuest()
    A.W.fire("QUEST_REMOVED", 1003); A.W.flush()
    for _, m in ipairs(A.W.sent) do if m.msg:find("^QA|1003") then sent = sent + 1 end end
  end)
  H.eq(sent, 1, tag .. "one QA")
  dropped(clients, tag, true)
end
-- 6) the follower's copy has another id (Forever ids): found by its title
do
  local tag = "[Karnitol, other id on a follower] "
  local clients = karnitol(tag, function(A)
    local QL = A.W.env.C_QuestLog
    QL.SetSelectedQuest(1003); QL.SetAbandonQuest(); QL.AbandonQuest()
  end, function(c) for _, q in ipairs(c.W.questLog.quests) do if q[1] == 1003 then q[1] = 77003 end end end)
  dropped(clients, tag, true)
end
-- 7) a follower without the quest says so in its log
do
  local tag = "[Karnitol, follower lacks it] "
  local clients = karnitol(tag, function(A)
    local QL = A.W.env.C_QuestLog
    QL.SetSelectedQuest(1003); QL.SetAbandonQuest(); QL.AbandonQuest()
  end, function(c)
    local L = c.W.questLog
    for i, q in ipairs(L.quests) do if q[1] == 1003 then table.remove(L.quests, i) end end
  end)
  for i = 2, #clients do H.ok(logHas(clients[i].ns, "The Karnitol Shipwreck – not in your quest log"), tag .. clients[i].sender .. ": one log line") end
end

-- ======================================================================== 5c. "Greatfather Winter is Here!" (owner, test.13)
-- A talk-to quest with no objectives counts as complete from the moment it is taken: followers kept it. It has no
-- progress to protect, so it goes with the leader; a complete quest WITH objectives is still kept.
for _, mode in ipairs({ "auto", "ask" }) do
  local tag = "[Greatfather Winter, " .. mode .. "] "
  local clients, deliver, beat = cluster(TRIO, true, 19, function(W)
    local L = foreverQuests(W)
    L.quests[#L.quests + 1] = { 7022, "Greatfather Winter is Here!", true, false }
  end)
  shareSquad(clients, deliver)
  beat()
  for i = 2, #clients do clients[i].ns.Auto.setAbandonMode(mode) end
  local A = clients[1]
  local QL = A.W.env.C_QuestLog
  QL.SetSelectedQuest(7022); QL.SetAbandonQuest(); QL.AbandonQuest()
  QL.SetSelectedQuest(102); QL.SetAbandonQuest(); QL.AbandonQuest() -- Done Deal: complete, with an objective
  deliver()
  for i = 2, #clients do
    local c = clients[i]
    if mode == "ask" then
      for _ = 1, 3 do if c.ns.UI.popup and c.ns.UI.popup:IsShown() then c.ns.UI.popup.btns[1]:Click(); c.W.flush() end end
    end
    H.ok(not c.W.questLog.has(7022), tag .. c.sender .. ": abandoned it too (no objectives)")
    H.ok(c.W.questLog.has(102), tag .. c.sender .. ": a complete quest with objectives stays")
    H.ok(logHas(c.ns, "Done Deal – kept here, it is complete"), tag .. c.sender .. ": the kept one is logged")
    H.eq(errors(c.ns), "", tag .. c.sender .. ": no errors")
  end
end

os.exit(H.report("discord_dec18") and 0 or 1)
