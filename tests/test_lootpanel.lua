-- Loot waiting (WoWBoxer/LootWatch.lua, UI/LootPanel.lua; docs/loot-panel.md): each follower watches its own corpses,
-- the leader shows who still has loot. Display only: nothing here may loot, target or interact. Messages are data
-- only, from squad members in the party only.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local PAL, LOCK, PRI = { class = "PALADIN", race = "Human", level = 20 }, { class = "WARLOCK", race = "Human", level = 20 }, { class = "PRIEST", race = "Human", level = 20 }
local INFO = { Rip = PAL, Rap = LOCK, Rup = PRI }
local function guid(n, npc) return "Creature-0-1-36-1-" .. (npc or 657) .. "-" .. string.format("%010d", n) end
local BANNED = { "LootSlot", "InteractUnit", "TargetUnit", "UseAction", "CastSpellByName", "ConfirmLootSlot", "SetCVar", "RollOnLoot", "CloseLoot" }

local function boot(me, opts)
  opts = opts or {}
  local others = {}
  for _, n in ipairs({ "Rip", "Rup", "Rap" }) do if n ~= me then others[#others + 1] = n end end
  local W = Mock.new(H, { name = me, class = INFO[me].class, race = "Human", level = 20, toc = opts.toc, secrets = true,
    party = { party1 = others[1], party2 = others[2], party3 = "Randomguy" },
    partyInfo = { party1 = INFO[others[1]], party2 = INFO[others[2]], party3 = PAL } })
  local G = W.env
  W.now = 1000
  W.corpse, W.names, W.lootWin = {}, { [657] = "Defias Pirate", [636] = "Defias Blackguard" }, {}
  G.CanLootUnit = function(g) W.asked = (W.asked or 0) + 1; local c = W.corpse[g]; if c == nil then return end return c, true end
  G.UnitNameFromGUID = function(g) return W.names[tonumber(g:match("%-(%d+)%-%d+$"))] end
  G.GetNumLootItems = function() return #W.lootWin end
  G.GetLootSourceInfo = function(i) return W.lootWin[i].guid, 1 end
  G.GetLootSlotInfo = function(i) return 1, "item", 1, nil, W.lootWin[i].q or 1, false, W.lootWin[i].quest or false, nil, false end
  W.acted = {}
  for _, fn in ipairs(BANNED) do local old = G[fn]; G[fn] = function(...) W.acted[#W.acted + 1] = fn; if fn == "SetCVar" and old then return old(...) end end end
  if opts.env then opts.env(G, W) end
  local ns = H.loadAddon({ env = G })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  local sq = ns.State.newSquad({ name = "Trio", members = {
    { name = "Rip", cls = "paladin", race = "human", role = "tank", leader = true },
    { name = "Rap", cls = "warlock", race = "human", role = "ranged" },
    { name = "Rup", cls = "priest", race = "human", role = "healer" } } })
  ns.Core.db.squads = { sq }; ns.Core.db.active = sq.id
  W.timers = {}; W.acted = {}
  return W, ns
end
local function sent(W) local o = {}; for _, m in ipairs(W.sent) do if m.prefix == "WBXL" then o[#o + 1] = m.msg end end return o end
local function last(W) local s = sent(W); return s[#s] end
local function step(W, secs) W.now = W.now + secs; W.flush() end
local function kill(W, g) W.corpse[g] = true; W.fire("UNIT_LOOT", g, true) end
local function deliver(W, from, text) W.fire("CHAT_MSG_ADDON", "WBXL", text, "PARTY", from) end
local function rowText(ns) local f = ns.LootPanel.frame; if not (f and f:IsShown()) then return nil end return (f.rows[1]:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- ------------------------------------------------------------------ 1. the message
do
  local _, ns = boot("Rup")
  local LW = ns.LootWatch
  local msg = LW.encode(3, 1, { { name = "Defias Pirate", n = 1, mark = 2 }, { name = "", n = 2, mark = 0 } })
  H.eq(msg, "L|3|1|Defias Pirate,1,2,;,2,0,", "encode")
  local d = LW.decode(msg)
  H.eq(d.total .. d.quest .. d.list[1].name .. d.list[1].mark .. d.list[2].n, "31Defias Pirate22", "decode")
  H.ok(LW.decode("L|0|0|") ~= nil and LW.decode("Q").t == "Q", "empty and ask")
  for _, bad in ipairs({ "", "X", "L", "L|1|0|", "L|0|0|A,1,0,", "L|1|2|A,1,0,", "L|1|0|A,x,0,", "L|1|0|A|r,1,0,", "L|999|0|A,1,0,",
    "L|1|0|A,99,0,", "L|1.5|0|A,1,0,", "L|1|0|A\n,1,0,", "L|6|0|a,1,0,;b,1,0,;c,1,0,;d,1,0,;e,1,0,;f,1,0,", "L|1|0|A,1,4,", "L|1|0|A,1,0,9", "L|1|0|A,1,0", "L|1|0|A,1,0,1,1", "L|1|0|" .. ("x"):rep(37) .. ",1,0,", "L|1|0|" .. ("x"):rep(300) }) do
    H.eq(LW.decode(bad), nil, "refused: " .. bad:sub(1, 30))
  end
  H.eq(LW.decode(42), nil, "not text")
  H.eq(LW.cleanName("De|cffff0000fias;P,i\n"), "Decffff0000fiasPi", "separators never travel")
  local cut = LW.cleanName(("ø"):rep(30))
  H.eq(#cut, 36, "cut at 36 bytes"); H.eq(cut, ("ø"):rep(18), "never half a character")
  H.eq(#LW.cleanName("x" .. ("ø"):rep(30)), 35, "… also at an odd place")
  local list = {}
  for i = 1, 9 do list[i] = { name = ("n"):rep(36), n = 40, mark = 0, q = 4 } end
  local long = LW.encode(40, 40, list)
  H.ok(#long <= 255, "the longest message fits (" .. #long .. ")"); H.ok(LW.decode(long) ~= nil, "… and is read")
end

-- ------------------------------------------------------------------ 2. a follower: reported after a moment, cleared when looted
do
  local W, ns = boot("Rup")
  local g = guid(1)
  kill(W, g)
  H.eq(#sent(W), 0, "nothing at once")
  step(W, 2); H.eq(#sent(W), 0, "still quiet")
  step(W, 2); H.eq(last(W), "L|1|0|Defias Pirate,1,3,", "still there after 4 s: reported")
  step(W, 2); step(W, 2); H.eq(#sent(W), 1, "no repeat while nothing changes")
  step(W, 60); H.eq(#sent(W), 2, "said again after a minute")
  W.corpse[g] = false; W.fire("UNIT_LOOT", g, false)
  H.eq(last(W), "L|0|0|", "looted: cleared at once")
  W.flush(); W.flush()
  local asked = W.asked; W.flush(); step(W, 10)
  H.eq(W.asked, asked, "no corpse: nothing is asked any more (cheap)")
  H.eq(#sent(W), 3, "three messages in all")
  H.eq(#W.acted, 0, "never acts: " .. table.concat(W.acted, ","))
  -- looted right away: no message at all
  local g2 = guid(2); kill(W, g2); step(W, 2); W.corpse[g2] = false; step(W, 2); step(W, 2)
  H.eq(#sent(W), 3, "looted within 4 s: quiet")
end
-- the corpse is gone without a loot event
do
  local W = boot("Rup")
  local g = guid(1); kill(W, g); step(W, 4); H.eq(#sent(W), 1, "reported")
  W.corpse[g] = nil
  step(W, 2); H.eq(last(W), "L|1|0|Defias Pirate,1,3,", "out of sight for a moment: kept")
  step(W, 31); H.eq(last(W), "L|0|0|", "unknown to the client for 30 s: gone")
end
-- UNIT_DIED + CanLootUnit alone; others' kills never count
do
  local W, ns = boot("Rup")
  local g, h = guid(1), guid(2)
  W.fire("UNIT_DIED", g); W.fire("UNIT_DIED", h); W.fire("UNIT_DIED", "Player-1-0000001"); W.fire("UNIT_DIED", "SECRET")
  W.corpse[g], W.corpse[h] = true, false
  step(W, 2); step(W, 4); step(W, 2)
  H.eq(last(W), "L|1|0|Defias Pirate,1,3,", "only the corpse with loot for this character")
  H.eq(next(ns.LootWatch.fresh), nil, "the other one is forgotten")
  -- UNIT_LOOT for a corpse that is not this character's
  local k = guid(3); W.corpse[k] = false; W.fire("UNIT_LOOT", k, true); step(W, 5); step(W, 5)
  H.eq(#sent(W), 1, "loot for somebody else is not reported")
end
-- secret values: counted, never used
do
  local W, ns = boot("Rup", { env = function(G) G.IsInInstance = function() return true, "party" end end })
  W.fire("UNIT_LOOT", "SECRET", true); W.fire("UNIT_DIED", "SECRET"); W.fire("UNIT_LOOT", guid(5), "SECRET")
  step(W, 5); step(W, 5)
  H.eq(#sent(W), 0, "nothing sent"); H.eq(ns.LootWatch.why["inst.lootSecret"], 1, "counted for the diagnose")
  local g = guid(6)
  W.env.CanLootUnit = function() return "SECRET", "SECRET" end
  W.fire("UNIT_LOOT", g, true); step(W, 5)
  H.eq(last(W), "L|1|0|Defias Pirate,1,3,", "CanLootUnit unreadable: UNIT_LOOT alone is enough")
  step(W, 40); H.ok(last(W):find("^L|1"), "… and is not taken for gone")
  W.fire("UNIT_LOOT", g, false); H.eq(last(W), "L|0|0|", "… until UNIT_LOOT says so")
  H.eq(ns.LootWatch.failed, nil, "no error")
end
-- in combat nothing goes out; after it the whole state does
do
  local W = boot("Rup")
  W.combat = true
  kill(W, guid(1)); kill(W, guid(2)); kill(W, guid(3, 636)); step(W, 5); step(W, 5)
  H.eq(#sent(W), 0, "quiet in combat")
  W.combat = false; W.fire("PLAYER_REGEN_ENABLED")
  H.eq(last(W), "L|3|0|Defias Blackguard,1,3,;Defias Pirate,2,3,", "one message after the fight, same names together")
end

-- ------------------------------------------------------------------ 3. quest marks
do
  local need = { ["657"] = true }
  local W, ns = boot("Rup", { env = function(G)
    G.Questie = { API = { isReady = true, GetQuestObjectiveIconForUnit = function(g)
      if need[g:match("%-(%d+)%-%d+$")] then return "Interface\\Addons\\Questie\\Icons\\loot.blp" end return "Interface\\Addons\\Questie\\Icons\\slay.blp" end } } end })
  local g, h = guid(1), guid(2, 636)
  kill(W, g); kill(W, h); step(W, 4)
  H.eq(last(W), "L|2|1|Defias Pirate,1,1,;Defias Blackguard,1,0,", "a mob that drops a quest item: maybe (1), first; a kill quest is not loot")
  -- the loot window: a quest item left behind is certain, the taken slot is not
  W.lootWin = { { guid = g }, { guid = g, quest = true } }
  W.fire("LOOT_OPENED", false, false); W.fire("LOOT_SLOT_CLEARED", 1); W.fire("LOOT_CLOSED")
  H.eq(last(W), "L|2|1|Defias Pirate,1,2,;Defias Blackguard,1,0,", "a quest item left in the window (2)")
  step(W, 2); H.eq(ns.LootWatch.corpses[g].mark, 2, "stays certain")
  W.fire("LOOT_OPENED", false, false); W.fire("LOOT_SLOT_CLEARED", 1); W.fire("LOOT_SLOT_CLEARED", 2); W.fire("LOOT_CLOSED")
  H.eq(last(W), "L|1|0|Defias Blackguard,1,0,", "all taken: cleared")
  W.fire("UNIT_LOOT", g, true); H.eq(ns.LootWatch.corpses[g], nil, "a late yes right after looting is not believed")
  -- opened and only grey loot left: known to be no quest item
  need["636"] = true; W.lootWin = { { guid = h } }
  W.fire("LOOT_OPENED", false, false); W.fire("LOOT_CLOSED"); step(W, 2)
  H.eq(last(W), "L|1|0|Defias Blackguard,1,0,1", "seen in the window: no quest item")
  H.eq(#W.acted, 0, "never acts")
end

-- ------------------------------------------------------------------ 4. the leader's panel
do
  local W, ns = boot("Rip")
  H.eq(rowText(ns), nil, "hidden when there is nothing")
  deliver(W, "Randomguy", "L|1|0|Defias Pirate,1,0,"); H.eq(rowText(ns), nil, "a random player in the party is ignored")
  deliver(W, "Stranger", "L|1|0|Defias Pirate,1,0,"); H.eq(rowText(ns), nil, "a stranger too")
  deliver(W, "Rip", "L|1|0|Defias Pirate,1,0,"); H.eq(rowText(ns), nil, "own echo ignored")
  deliver(W, "Rup", "L|1|0|run,1"); H.eq(rowText(ns), nil, "a bad message is dropped")
  deliver(W, "Rup", "L|1|0|Defias Pirate,1,0,"); H.eq(rowText(ns), "Rup: loot on Defias Pirate", "one line")
  deliver(W, "Rup", "L|3|1|Defias Pirate,1,2,;Defias Miner,2,0,"); H.eq(rowText(ns), "Rup: loot on [quest item] Defias Pirate +2", "quest item first, more counted")
  deliver(W, "Rup", "L|2|2|,2,1,"); H.eq(rowText(ns), "Rup: loot on [quest?] a corpse x2", "no name known")
  deliver(W, "Rap", "L|1|0|Defias Miner,1,0,")
  local f = ns.LootPanel.frame
  H.ok(f.rows[2] and f.rows[2]:IsShown(), "one line per member"); H.ok(f:GetWidth() <= 274 and f:GetHeight() <= 40, "tiny")
  H.ok(f._scripts.OnClick == nil and f._scripts.OnMouseUp == nil, "a click does nothing")
  deliver(W, "Rap", "L|0|0|"); H.ok(not f.rows[2]:IsShown(), "looted: the line goes")
  -- a member leaves the party
  W.party.party1, W.party.party2 = nil, nil; W.fire("GROUP_ROSTER_UPDATE"); H.eq(rowText(ns), nil, "left the party: hidden")
  W.party.party1 = "Rup"; W.fire("GROUP_ROSTER_UPDATE"); H.ok(rowText(ns) ~= nil, "back")
  W.now = W.now + 201; ns.LootPanel.Refresh(); H.eq(rowText(ns), nil, "not heard for 200 s: hidden")
  -- moved: saved; reset: default place
  deliver(W, "Rup", "L|1|0|Defias Pirate,1,0,")
  f:ClearAllPoints(); f:SetPoint("CENTER", W.env.UIParent, "CENTER", 40, 50); f._scripts.OnDragStop(f)
  H.eq(ns.Core.db.settings.lootPos and ns.Core.db.settings.lootPos[3], 40, "place saved")
  W.env.SlashCmdList.WOWBOXER("loot reset"); H.eq(ns.Core.db.settings.lootPos, nil, "/wbx loot reset")
  W.env.SlashCmdList.WOWBOXER("loot off"); H.eq(rowText(ns), nil, "/wbx loot off hides it"); H.eq(ns.Core.db.settings.lootPanel, false, "saved")
  W.env.SlashCmdList.WOWBOXER("loot on"); H.ok(rowText(ns) ~= nil, "on again"); H.eq(ns.Core.db.settings.lootPanel, nil, "on is the default")
  deliver(W, "Rup", "L|0|0|"); W.timers = {}
  W.env.SlashCmdList.WOWBOXER("loot test"); H.ok(rowText(ns) ~= nil, "the example shows"); W.flush(); H.eq(rowText(ns), nil, "… and goes away")
  -- the leader's own corpses: watched, not sent
  local n = #sent(W); kill(W, guid(1)); step(W, 5); H.eq(#sent(W), n, "the leader sends no state")
  H.eq(#W.acted, 0, "never acts")
end
-- a follower shows nothing; option off = no watching, the leader is told
do
  local W, ns = boot("Rup")
  deliver(W, "Rap", "L|1|0|Defias Pirate,1,3,"); H.eq(rowText(ns), nil, "no panel on a follower")
  kill(W, guid(1)); step(W, 4)
  ns.LootWatch.set(false); H.eq(last(W), "L|0|0|", "off: cleared on the leader")
  kill(W, guid(2)); step(W, 5); H.eq(last(W), "L|0|0|", "off: not watching"); H.eq(next(ns.LootWatch.corpses), nil, "… at all")
  ns.LootWatch.set(true); kill(W, guid(3)); step(W, 5); H.eq(last(W), "L|1|0|Defias Pirate,1,3,", "on again")
  W.sent = {}; deliver(W, "Rip", "Q"); W.flush(); H.eq(last(W), "L|1|0|Defias Pirate,1,3,", "the leader asks after a /reload: answered")
end
-- only strangers in the party: no messages
do
  local W = boot("Rup"); W.party.party1, W.party.party2 = nil, nil
  kill(W, guid(1)); step(W, 5); H.eq(#sent(W), 0, "no squad member here: nothing sent")
end

-- ------------------------------------------------------------------ 5. Setup, Copy settings, Classic Era, missing APIs
do
  local W, ns = boot("Rup")
  ns.UI.Open("setup")
  local c = ns.UI.panels.setup.lootPanel
  H.ok(c and c:GetChecked(), "Setup: Loot panel, ticked by default")
  c:Click(); H.eq(ns.LootWatch.on(), false, "unticked"); ns.Draft.cancel()
  H.eq(ns.LootWatch.on(), true, "Cancel puts it back"); H.eq(ns.LootWatch.watching, true, "… and watches again")
  H.ok(ns.Settings.encode():find("lp=1", 1, true), "Copy settings carries it")
end
do
  local W = boot("Rup", { toc = 11509, env = function(G) G.UnitNameFromGUID = nil
    G.LibQuestieDB = { Npc = { name = function(id) return id == 657 and "Defias Pirate" or nil end } } end })
  kill(W, guid(1)); step(W, 5); H.eq(last(W), "L|1|0|Defias Pirate,1,3,", "Era: the name from QuestieDB")
end
do
  local W, ns = boot("Rup", { env = function(G) G.CanLootUnit, G.UnitNameFromGUID, G.GetLootSourceInfo = nil, nil, nil end })
  W.fire("UNIT_DIED", guid(9)); W.fire("UNIT_LOOT", guid(1), true); W.fire("LOOT_OPENED"); W.fire("LOOT_CLOSED"); step(W, 5)
  H.eq(last(W), "L|1|0|,1,3,", "missing APIs: still works on UNIT_LOOT alone"); H.eq(ns.LootWatch.failed, nil, "no error")
end

-- ------------------------------------------------------------------ 6. what the panel shows (owner, 23 Dec 2026)
-- the quality of what was left in an opened window travels; without it nothing is claimed
do
  local W, ns = boot("Rup")
  local g, h, k = guid(1), guid(2, 636), guid(3, 636)
  kill(W, g); kill(W, h); kill(W, k); step(W, 4)
  H.eq(last(W), "L|3|0|Defias Blackguard,2,3,;Defias Pirate,1,3,", "no Questie, not opened: can't tell (3), not 'no quest item'")
  W.lootWin = { { guid = g, q = 0 }, { guid = g, q = 2 }, { guid = h, q = 0 } }
  W.fire("LOOT_OPENED", false, false); W.fire("LOOT_CLOSED")
  H.eq(last(W), "L|3|0|Defias Blackguard,1,3,;Defias Pirate,1,0,2;Defias Blackguard,1,0,0", "opened: no quest item, the best quality left, best first")
  W.lootWin = { { guid = g, q = 0 }, { guid = g, q = "SECRET" } }
  W.fire("LOOT_OPENED", false, false); W.fire("LOOT_CLOSED")
  H.eq(ns.LootWatch.corpses[g].q, nil, "one quality unreadable: not known"); H.ok(last(W):find("Defias Pirate,1,0,;", 1, true), "… and sent as not known")
  H.eq(ns.LootWatch.failed, nil, "no error"); H.eq(#W.acted, 0, "never acts")
end
-- the choices on the leader
do
  local where = { false, "none" }
  local W, ns = boot("Rip", { env = function(G) G.IsInInstance = function() return where[1], where[2] end end })
  local LW = ns.LootWatch
  local MIX = "L|6|2|Quest Seen,1,2,;Quest Maybe,1,1,;Unknown,1,3,;Green,1,0,2;White,1,0,1"
  local function names() local r = LW.rows()[1]; if not r then return "" end local o = {}; for _, e in ipairs(r.list) do o[#o + 1] = e.name end return r.total .. ":" .. table.concat(o, ",") end
  deliver(W, "Rup", MIX)
  H.eq(LW.show(), "auto", "Automatic by default"); H.eq(names(), "6:Quest Seen,Quest Maybe,Unknown,Green,White", "outside a dungeon: all loot")
  where = { true, "party" }
  H.eq(names(), "3:Quest Seen,Quest Maybe,Unknown", "dungeon with a random player: quest items, and what nobody can tell")
  where = { true, "raid" }; H.eq(LW.showNow(), "quest", "a raid with randoms too")
  where = { true, "pvp" }; H.eq(LW.showNow(), "all", "a battleground is no dungeon")
  where = { "SECRET", "SECRET" }; H.eq(LW.showNow(), "all", "unreadable: all loot")
  where = { true, "party" }; W.party.party3 = nil; W.fire("GROUP_ROSTER_UPDATE")
  H.eq(LW.showNow(), "all", "dungeon with the squad alone: all loot")
  LW.setShow("quest"); H.eq(names(), "3:Quest Seen,Quest Maybe,Unknown", "Quest items only, everywhere")
  LW.setShow("white"); H.eq(names(), "6:Quest Seen,Quest Maybe,Unknown,Green,White", "All but grey: white stays, and the one beyond the names")
  LW.setShow("green"); H.eq(names(), "4:Quest Seen,Quest Maybe,Unknown,Green", "Green and better: quest items and unopened corpses stay")
  deliver(W, "Rup", "L|2|0|Junk,2,0,0"); H.eq(rowText(ns), nil, "only grey left: no line, panel hidden")
  LW.setShow("white"); H.eq(rowText(ns), nil, "… also with All but grey")
  LW.setShow("quest"); H.eq(rowText(ns), nil, "… and with Quest items only")
  LW.setShow("all"); H.eq(rowText(ns), "Rup: loot on Junk x2", "All loot shows it at once, no new message needed")
  LW.setShow("quest"); deliver(W, "Rup", "L|9|1|A,1,1,;B,2,0,;C,2,0,;D,2,0,;E,1,0,"); H.eq(rowText(ns), "Rup: loot on [quest?] A", "the hidden ones are not counted either")
  H.eq(LW.setShow("everything"), false, "an unknown choice is refused"); H.eq(LW.show(), "quest", "… and changes nothing")
  ns.Core.db.settings.lootShow = 7; H.eq(LW.show(), "auto", "damaged saved value: Automatic")
  LW.setShow("auto"); H.eq(ns.Core.db.settings.lootShow, nil, "the default is not saved")
  -- walking in changes the panel without a new message
  W.party.party3 = "Randomguy"; where = { false, "none" }; deliver(W, "Rup", "L|1|0|Junk,1,0,0"); H.ok(rowText(ns) ~= nil, "outside: shown")
  where = { true, "party" }; W.fire("PLAYER_ENTERING_WORLD"); H.eq(rowText(ns), nil, "inside with a random player: hidden")
  W.env.SlashCmdList.WOWBOXER("loot all"); H.eq(LW.show(), "all", "/wbx loot all"); H.ok(rowText(ns) ~= nil, "… at once")
  for _, x in ipairs(LW.SHOWS) do H.ok(type(x[3]) == "string" and #x[3] > 20 and not x[3]:find("\n"), "one line of explanation: " .. x[2]) end
  H.eq(#W.acted, 0, "never acts")
end
-- Setup and Copy settings
do
  local _, ns = boot("Rip")
  ns.UI.Open("setup")
  local p = ns.UI.panels.setup
  H.ok(p.lootShow and p.lootShow:IsEnabled(), "Setup: the choice")
  p.lootShow.select("quest"); H.eq(ns.LootWatch.show(), "quest", "chosen"); ns.Draft.cancel(); H.eq(ns.LootWatch.show(), "auto", "Cancel puts it back")
  p.lootShow.select("green"); ns.Draft.save(); H.eq(ns.LootWatch.show(), "green", "Save keeps it")
  H.ok(ns.Settings.encode():find("ls=green", 1, true), "Copy settings carries it")
  p.lootPanel:Click(); ns.UI.Refresh(); H.ok(not p.lootShow:IsEnabled(), "panel off: the choice is grey")
end

if not H.report("lootpanel") then os.exit(1) end
