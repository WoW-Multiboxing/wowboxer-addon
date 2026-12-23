--[[ WoWBoxer – squad automation through WoW's normal addon API (CLAUDE.md hard rule 1 and 5, docs/automation-policy.md).
  Allowed: accepting invites, quests, resurrections and summons; sharing and turning in quests; repeating the leader's
  dialog, quest or flight choice on a follower that has the SAME window open; selling junk, repairing, restocking.
  Never: casting, targeting, moving, following or opening an NPC – those stay one key press on that character, and
  nothing here works around protected actions. Every automation:
  - is a named option (Setup → Automation), off unless the player ticks it (resurrect/summon: on by default);
  - only reacts to squad members (the WoWBoxer squad, matched by name) who are in the party;
  - is skipped while Shift is held;
  - writes one log line (and, with the option, one chat line).
  Messages between clients (prefix WBXA) are data only: a few fields, never code (hard rule 2). ]]
local _, ns = ...
local AU = {}
ns.Auto = AU

local G = _G
AU.PREFIX = "WBXA"
local function Core() return ns.Core end
local function C() return ns.Compat end
local function now() return (G.GetTime and G.GetTime()) or 0 end

-- ------------------------------------------------------------------ options
--- {key, label, tip, default, display}. Labels ≤ 3 words; the tip is the one line about what it does. display = only
--- shows something (Relay.lua), so it does not count as "automation on" for the nudge and the OFF badge.
AU.OPTIONS = {
  { "invite", "Accept invites", "Accepts a group invite from a squad member." },
  { "autoInvite", "Invite the squad", "Leader: invites squad members who are not in the group (now and then, while you lead)." },
  -- owner, 14 Dec 2026: a dropdown inside the Invite the squad card; off by default, Free for all when turned on
  { "lootMethod", "Loot method", "Leader: sets the group's loot method to your choice when the group forms or changes (squad-only groups).",
    nil, nil, "autoInvite", modes = "loot" },
  -- Quest givers + Shared quests replace the single "Accept quests" tick (owner, 25 Nov 2026; settings.auto.quests is
  -- read until either one is first set: on = Leader and followers + Shared quests on, off = Off + Shared quests off)
  { "questGivers", "Quest givers", "Quest givers (NPCs): everyone hands in, then the leader takes and shares; or everyone accepts, followers only, or off.", modes = "questGivers" },
  { "questShared", "Shared quests", "Accepts quests a squad member in your party shares with you, and the escorts and events they start." },
  { "questAny", "Accept any quest", "Followers accept every quest a quest giver offers, not only the leader's (needs Quest givers)." },
  { "share", "Share quests", "Leader: shares every quest you accept with the party." },
  { "turnin", "Turn in quests", "Hands in every finished quest at the quest giver you opened, one after the other." },
  -- modes = a dropdown card instead of an on/off tick (owner, 10 Nov 2026): Automatically · Ask on every quest · Never
  { "abandon", "Abandon together", "When the leader abandons a quest: followers abandon it too, ask first, or keep it. Never a completed quest.", modes = "abandon" },
  { "dialog", "Follow dialogs", "Picks the leader's dialog, quest or flight choice when you have the same NPC window open." },
  -- owner, 25 Nov 2026 (like RestedXP's automatic flight): off by default, not in the Levelling preset
  { "flyLeader", "Fly where leader flew", "Followers: talk to a flight master and you fly where the leader just flew – no extra click." },
  { "res", "Accept resurrection", "Accepts a resurrection from a squad member.", true },
  -- owner, 2 Dec 2026: off by default, a Revive button inside the Accept resurrection card (the page has 11 rows)
  { "reviveTogether", "Revive together", "When your leader resurrects at the corpse, followers who are ghosts at their own corpse come back too.",
    nil, nil, "res", { "Revive on", "Revive off" } },
  { "summon", "Accept summons", "Accepts a summon from a squad member.", true },
  { "rolecheck", "Accept role checks", "Accepts the group's role check when the group leader is in your squad." },
  { "sell", "Sell junk", "Sells grey items and your sell list (/wbx sell) at a merchant you open." },
  { "repair", "Repair", "Repairs everything at a merchant that can repair, keeping at least the gold floor." },
  { "restock", "Restock reagents", "Buys your class reagents (candles, symbols, ankhs, powders, ammo you use) up to a set amount." },
  -- a Share on/off button inside the Sell junk card (25 Nov 2026: room for Fly where leader flew)
  { "shareSell", "Share sell list", "Keeps the sell list the same on every squad window (/wbx sell add [item]); each sells at its own merchant.", nil, nil, "sell", { "Shared", "Own list" } },
  { "whispers", "Forward whispers", "Followers' whispers show in the leader's chat; GM whispers are tagged, with a sound.", true, true },
  { "followWarn", "Follow warning", "Warning on the leader when a follower stops following (not in combat, zoning, death, flights).", true, true },
  { "questCheck", "Quest check", "Warning on the leader when a follower did not get a quest you accepted, or still has one you turned in.", true, true },
  -- [6] = shown as a small Sound button inside that option's card, not as a card of its own
  { "warnSound", "Warning sound", "Plays the raid-warning sound with the follow warning and GM whispers (/wbx sound toggles it).", true, true, "followWarn" },
  { "autoEquip", "Auto-equip", "Equips new items that are clearly better; asks for bind-on-equip items and when unsure. Off by default." },
  -- [7] = the sub-button's labels {on, off} (default "Sound on"/"Sound off"); owner, 10 Nov 2026: turn the questions off
  { "equipAsk", "Ask about bind-on-equip and unclear items", "On: asks Equip / Keep in bag. Off: keeps those items in your bag without asking.", true, true, "autoEquip", { "Ask on", "Ask off" } },
  -- modes (owner 30 Nov 2026): a quality threshold like the game's loot threshold – Greed on that quality and below
  { "greed", "Auto greed", "In 5-player dungeons: Greed on items up to the quality you pick, and on better items you can't use or that are no upgrade. Never Need; bind on pickup stays yours. Off by default.", modes = "greed" },
  { "chat", "Chat line", "Writes one chat line for each automatic action." },
}
AU.BY_KEY = {}
for _, o in ipairs(AU.OPTIONS) do AU.BY_KEY[o[1]] = o end
--- The cards on the Automation page (docs/automation-ui.md): {key, label, line, option keys in page order}.
AU.GROUPS = {
  { "quest", "Questing", "Takes, shares and hands in quests with the leader.",
    { "questGivers", "questShared", "questAny", "share", "turnin", "dialog", "abandon" } },
  { "group", "Group and travel", "Accepts invites, resurrections, summons and role checks.",
    { "invite", "autoInvite", "res", "summon", "rolecheck", "flyLeader" } },
  { "loot", "Loot and vendor", "Sells junk and repairs. Can also restock, equip and greed.",
    { "sell", "repair", "restock", "autoEquip", "greed" } },
  { "alerts", "Alerts", "Warns when a follower falls behind, forwards whispers.",
    { "followWarn", "questCheck", "whispers", "chat" } },
}
AU.GROUP_BY = {}
do
  local seen = {}
  for _, g in ipairs(AU.GROUPS) do AU.GROUP_BY[g[1]] = g; for _, k in ipairs(g[4]) do seen[k] = true end end
  -- an option nobody put in a group still shows (last card), so no automation can go missing from the page
  for _, o in ipairs(AU.OPTIONS) do if not o[6] and not seen[o[1]] then table.insert(AU.GROUPS[#AU.GROUPS][4], o[1]) end end
end
AU.REWARD_RULES = { "leader", "value", "ask" }
--- Abandon together: {value, label, the one sentence under it}. Stored as settings.auto.abandonMode.
AU.ABANDON_MODES = {
  { "auto", "Automatically", "Followers abandon it too, without asking." },
  { "ask", "Ask on every quest", "Each follower asks: Abandon or Keep it." },
  { "never", "Never", "Followers keep the quest." },
}
AU.ABANDON_DEFAULT = "ask"
--- Quest givers: {value, label, the one sentence under it}. Stored as settings.auto.questGivers.
AU.QG_MODES = {
  -- the main mode and the default since 1.3.1 (owner, 14 Dec 2026)
  { "squad", "Leader takes, squad hands in first", "Everyone hands in; then the leader takes every quest and shares it." },
  { "all", "Leader and followers", "The leader takes every quest; followers accept the leader's quests." },
  { "followers", "Followers only", "You pick quests on the leader; followers accept the leader's quests." },
  { "off", "Off", "Nothing is accepted from quest givers." },
}
--- Loot method: {value, label, line}. Stored as settings.auto.lootMethod ("off" or nil = off).
AU.LOOT_MODES = {
  { "off", "Loot: off", "You set the loot method yourself." },
  { "freeforall", "Free for all", "Anyone loots anything." },
  { "roundrobin", "Round robin", "Everyone loots in turn." },
  { "group", "Group loot", "Everyone rolls on items of the loot threshold and better." },
  { "needbeforegreed", "Need before greed", "Need first, then greed, on items of the threshold and better." },
  { "master", "Master looter", "The leader loots items of the threshold and better and hands them out." },
}
AU.LOOT_DEFAULT = "freeforall"
--- Auto greed: {value, label, line}. Stored as settings.auto.greed (on/off) + settings.auto.greedUpTo.
AU.GREED_MODES = {
  { "off", "Off", "You roll yourself." },
  { "smart", "Common and below", "Every white and grey item; better ones only when you can't use them or they are no upgrade." },
  { "2", "Uncommon and below", "Every green, white and grey item; better ones only when you can't use them." },
  { "3", "Rare and below", "Every blue, green, white and grey item; epics only when you can't use them." },
  { "4", "Epic and below", "Every item up to epic." },
}
--- The dropdown cards on the Automation page: which list, how to read and set it.
AU.MODES = {
  abandon = { list = AU.ABANDON_MODES, get = function() return AU.abandonMode() end, set = function(v) return AU.setAbandonMode(v) end },
  questGivers = { list = AU.QG_MODES, get = function() return AU.questGiverMode() end, set = function(v) return AU.setQuestGivers(v) end },
  greed = { list = AU.GREED_MODES, get = function() return AU.greedMode() end, set = function(v) return AU.setGreedMode(v) end },
  loot = { list = AU.LOOT_MODES, get = function() return AU.lootMode() end, set = function(v) return AU.setLootMode(v) end },
}
AU.GOLD_FLOOR = 10000     -- copper kept when repairing (1 gold)
AU.TAXI_LIMIT = 20000     -- a synced flight costs at most 2 gold
AU.INVITE_EVERY = 120     -- seconds between invites of the same name

local function db() return Core().db and Core().db.settings or {} end
local function opts()
  local s = db()
  s.auto = type(s.auto) == "table" and s.auto or {}
  return s.auto
end
--- Is option `key` on? (resurrect/summon default on)
function AU.on(key)
  if key == "abandon" then return AU.abandonMode() == "auto" end
  if key == "questGivers" then return AU.questGiverMode() ~= "off" end
  if key == "lootMethod" then return AU.lootMode() ~= "off" end
  local v = opts()[key]
  if v == nil and key == "questShared" then return opts().quests == true end -- the old Accept quests tick
  if v == nil then return AU.BY_KEY[key] and AU.BY_KEY[key][4] == true or false end
  return v == true
end
--- Abandon together. Before 1.3.0 it was an on/off tick (settings.auto.abandon): true reads as "auto", anything else as
--- "ask". The old key is only read until the mode is first set, then dropped (a login never rewrites saved data).
local ABANDON_OK = { auto = true, ask = true, never = true }
function AU.abandonMode()
  local o = opts()
  if ABANDON_OK[o.abandonMode] then return o.abandonMode end
  return o.abandon == true and "auto" or AU.ABANDON_DEFAULT
end
function AU.setAbandonMode(v)
  if not ABANDON_OK[v] then return false end
  local o = opts()
  o.abandonMode, o.abandon = v, nil
  return true
end
--- Quest givers. Before 1.3.0 one tick (settings.auto.quests) did NPC quests and shared quests: on reads as "all",
--- anything else as "off". The old key is read until Quest givers or Shared quests is first set; then both are stored
--- and it is dropped (a login never rewrites saved data).
local QG_OK = { squad = true, all = true, followers = true, off = true }
AU.QG_DEFAULT = "squad"
function AU.questGiverMode()
  local o = opts()
  if QG_OK[o.questGivers] then return o.questGivers end
  return o.quests == true and "all" or "off"
end
local function dropOldQuests(o)
  if o.quests == nil then return end
  if not QG_OK[o.questGivers] then o.questGivers = o.quests == true and "all" or "off" end
  if o.questShared == nil then o.questShared = o.quests == true end
  o.quests = nil
end
function AU.setQuestGivers(v)
  if not QG_OK[v] then return false end
  local o = opts()
  dropOldQuests(o)
  o.questGivers = v
  o.qgSquad = true -- chosen after the main mode came (1.3.1): the migration leaves it alone
  return true
end
--- 1.3.1: whoever has the old default (Leader and followers, or the old Accept quests tick on) gets the main mode once,
--- with one chat line. An explicit Followers only or Off stays; nothing is written for them (a login writes nothing else).
AU.QG_MIGRATED = "Quest givers is now \"Leader takes, squad hands in first\": everyone hands in, then the leader takes " ..
  "the quests and shares them. Automation page: pick Leader and followers to go back."
function AU.migrateQuestGivers()
  local s = Core().db and Core().db.settings
  local o = s and type(s.auto) == "table" and s.auto
  if not o or o.qgSquad or AU.questGiverMode() ~= "all" then return false end
  dropOldQuests(o)
  o.questGivers, o.qgSquad = "squad", true
  Core().log("info", "automation: Quest givers Leader and followers -> Leader takes, squad hands in first (1.3.1)")
  Core().print(AU.QG_MIGRATED)
  return true
end
local GREED_OK = { smart = true, ["2"] = true, ["3"] = true, ["4"] = true }
function AU.greedMode()
  local o = opts()
  if o.greed ~= true then return "off" end
  return GREED_OK[o.greedUpTo] and o.greedUpTo or "smart"
end
function AU.setGreedMode(v)
  local o = opts()
  if v == "off" then o.greed = false; return true end
  if not GREED_OK[v] then return false end
  o.greed, o.greedUpTo = true, v
  return true
end
local LOOT_OK = { freeforall = true, roundrobin = true, group = true, needbeforegreed = true, master = true }
function AU.lootMode()
  local v = opts().lootMethod
  return LOOT_OK[v] and v or "off"
end
function AU.setLootMode(v)
  if v ~= "off" and not LOOT_OK[v] then return false end
  opts().lootMethod = v
  if v ~= "off" and AU.lootSoon then AU.lootSoon("setting") end
  return true
end
--- The highest quality greeded without a look at the item (smart = white, 1).
function AU.greedUpTo()
  local m = AU.greedMode()
  if m == "off" then return nil end
  return tonumber(m) or 1
end
--- set("abandon", on/off) from share strings and the settings list: on = Automatically; off leaves Ask / Never as they are.
--- set("questGivers", on/off): on keeps Followers only, else Leader and followers; off = Off. set("quests") is the old
--- tick: both quest options.
function AU.set(key, v)
  if key == "lootMethod" then
    if not v then return AU.setLootMode("off") end
    if AU.lootMode() == "off" then return AU.setLootMode(AU.LOOT_DEFAULT) end
    return true
  end
  if key == "abandon" then
    if v then return AU.setAbandonMode("auto") end
    if AU.abandonMode() == "auto" then AU.setAbandonMode(AU.ABANDON_DEFAULT) end
    return
  end
  if key == "questGivers" then
    if not v then return AU.setQuestGivers("off") end
    if AU.questGiverMode() == "off" then return AU.setQuestGivers(AU.QG_DEFAULT) end
    return AU.setQuestGivers(AU.questGiverMode())
  end
  if key == "quests" then AU.setQuestGivers(v and AU.QG_DEFAULT or "off"); opts().questShared = v and true or false; return end
  if key == "questShared" then dropOldQuests(opts()) end
  opts()[key] = v and true or false
end
--- Turn options on and the rest off from a list of keys (share strings, the settings list). The old "quests" key turns
--- on both quest options; qg = the Quest givers choice ("all" for old strings).
function AU.applyOn(want, qg)
  if want.quests then want.questGivers, want.questShared = true, true; qg = qg or AU.QG_DEFAULT end
  for _, o in ipairs(AU.OPTIONS) do AU.set(o[1], want[o[1]] == true) end
  if want.questGivers then AU.setQuestGivers((QG_OK[qg] and qg ~= "off") and qg or AU.QG_DEFAULT) end
end
--- An option key share strings and the settings list may carry (today's keys and the old "quests").
function AU.knownKey(k) return AU.BY_KEY[k] ~= nil or k == "quests" end
--- equipAsk is a setting of Auto-equip, not an automation: "all off" leaves it as it is. Abandon: All on = Automatically,
--- All off = Never.
function AU.setAll(v)
  for _, o in ipairs(AU.OPTIONS) do if o[1] ~= "equipAsk" then AU.set(o[1], v) end end
  AU.setAbandonMode(v and "auto" or "never")
  AU.setQuestGivers(v and AU.QG_DEFAULT or "off")
end
--- WoWBoxer's recommendation (the owner, 30 Oct 2026): everything on except these three.
AU.RECOMMENDED_OFF = { abandon = true, questAny = true, restock = true, autoEquip = true, greed = true, flyLeader = true, reviveTogether = true, lootMethod = true }
--- (equipAsk, a setting of Auto-equip, stays as it is.)
function AU.defaults()
  for _, o in ipairs(AU.OPTIONS) do if o[1] ~= "equipAsk" then AU.set(o[1], not AU.RECOMMENDED_OFF[o[1]]) end end
  AU.setAbandonMode(AU.ABANDON_DEFAULT)
  AU.setQuestGivers(AU.QG_DEFAULT)
end
--- The guide, the checklist and the login question turn on the same set as Recommended on the page (23 Dec 2026).
AU.preset = AU.defaults

-- ------------------------------------------------------------------ presets and groups (docs/automation-ui.md)
--- Does option `key` do something? Like AU.on, but Abandon together also counts when it asks.
function AU.active(key)
  if key == "abandon" then return AU.abandonMode() ~= "never" end
  return AU.on(key)
end
--- How many automations are on, of how many: one group, or all of them. The small extras inside a card don't count.
function AU.count(groupKey)
  local n, all = 0, 0
  for _, g in ipairs(AU.GROUPS) do
    if not groupKey or g[1] == groupKey then
      for _, k in ipairs(g[4]) do all = all + 1; if AU.active(k) then n = n + 1 end end
    end
  end
  return n, all
end
--- Nothing chosen yet (a new player): only the built-in defaults apply.
local function untouched()
  local o = opts()
  if o.quests ~= nil or o.abandonMode ~= nil then return false end
  for _, x in ipairs(AU.OPTIONS) do if x[1] ~= "equipAsk" and o[x[1]] ~= nil then return false end end
  return true
end
--- The preset the switches match now: off, recommended, everything, custom, or "start" (nothing chosen yet). Only
--- reads: the preset itself is never stored.
function AU.presetNow()
  if untouched() then return "start" end
  local off, rec, all = true, true, true
  for _, o in ipairs(AU.OPTIONS) do
    local k = o[1]
    if k ~= "equipAsk" and k ~= "abandon" then
      local on = AU.on(k)
      if on then off = false else all = false end
      if on ~= not AU.RECOMMENDED_OFF[k] then rec = false end
    end
  end
  local ab, qg = AU.abandonMode(), AU.questGiverMode()
  if off and ab == "never" then return "off" end
  if rec and ab == AU.ABANDON_DEFAULT and qg == AU.QG_DEFAULT then return "recommended" end
  if all and ab == "auto" and qg == AU.QG_DEFAULT then return "everything" end
  return "custom"
end
--- The options of a group with their extras (Loot method, Revive, …), or of every group. Not equipAsk.
local function keysOf(groupKey)
  local out, inGroup = {}, {}
  for _, g in ipairs(AU.GROUPS) do if not groupKey or g[1] == groupKey then for _, k in ipairs(g[4]) do inGroup[k] = true end end end
  for _, o in ipairs(AU.OPTIONS) do if o[1] ~= "equipAsk" and inGroup[o[6] or o[1]] then out[#out + 1] = o[1] end end
  return out
end
--- The choices as data {key = true/false or the dropdown's value}, and back (every value goes through its setter).
local function snapshot(groupKey)
  local t = {}
  for _, k in ipairs(keysOf(groupKey)) do
    local mode = AU.BY_KEY[k].modes
    if mode then t[k] = AU.MODES[mode].get() else t[k] = AU.on(k) end
  end
  return t
end
local function restore(t, groupKey)
  for _, k in ipairs(keysOf(groupKey)) do
    local v, mode = t[k], AU.BY_KEY[k].modes
    if mode and type(v) == "string" then AU.MODES[mode].set(v) elseif not mode and type(v) == "boolean" then AU.set(k, v) end
  end
end
--- Pick a preset on the page. Your own mix is remembered when you leave it; "custom" brings it back (false: nothing
--- remembered, or it is what you have now).
function AU.pickPreset(name)
  local s, cur = db(), AU.presetNow()
  if name == "custom" then
    if cur == "custom" or type(s.autoCustom) ~= "table" then return false end
    restore(s.autoCustom)
    return true
  end
  if cur == "custom" then s.autoCustom = snapshot() end
  if name == "off" then AU.setAll(false) elseif name == "everything" then AU.setAll(true)
  elseif name == "recommended" then AU.defaults() else return false end
  return true
end
--- A card's switch. Off remembers the group's choices; on brings them back, else the group's recommended ones.
function AU.setGroup(groupKey, v)
  local s = db()
  if not AU.GROUP_BY[groupKey] then return false end
  local saved = type(s.autoGroup) == "table" and s.autoGroup or nil
  if not v then
    if AU.count(groupKey) > 0 then
      saved = saved or {}
      s.autoGroup = saved
      saved[groupKey] = snapshot(groupKey)
    end
    for _, k in ipairs(keysOf(groupKey)) do AU.set(k, false) end
    if groupKey == "quest" then AU.setAbandonMode("never") end
    return true
  end
  if saved and type(saved[groupKey]) == "table" then restore(saved[groupKey], groupKey) end
  if AU.count(groupKey) == 0 then
    for _, k in ipairs(keysOf(groupKey)) do AU.set(k, not AU.RECOMMENDED_OFF[k]) end
    if groupKey == "quest" then AU.setAbandonMode(AU.ABANDON_DEFAULT); AU.setQuestGivers(AU.QG_DEFAULT) end
  end
  return true
end
function AU.rewardRule() local r = db().autoReward; for _, x in ipairs(AU.REWARD_RULES) do if x == r then return r end end return "leader" end

-- ------------------------------------------------------------------ who may trigger it
local function short(n) return C().baseName(n) end -- realm-free, trimmed, full name kept ("Rip And")
--- The squad member named `name` (not this character), or nil. inParty = also in the party here. Matching is
--- Compat.sameName (full name, or the first name for old squads); an exact match wins.
function AU.member(name, inParty)
  local n = short(name)
  if not n then return nil end
  local s, me = Core().me()
  local others = {}
  for _, m in ipairs(s and s.members or {}) do if m ~= me then others[#others + 1] = m end end
  -- the raw sender ("Yast-RealmB") so the realm can tell two squad members of the same name apart
  local m = C().findByName(others, C().safe(name) or n)
  if not m then return nil end
  if inParty and not ns.Squad.unitOf(m) then return nil end
  return m
end
function AU.isLeader() local _, me = Core().me(); return me ~= nil and me.leader == true end

-- ------------------------------------------------------------------ "Accept from" (docs/feedback-2026-10-30-night.md §5)
-- squad (default): WoWBoxer squad members in your party · friends: also friends, Battle.net friends on this game and
-- your guild · everyone: anyone (the page warns first). Used by every accept: invites, escorts/shares, resurrections,
-- summons and role checks. In Advanced mode a row can have its own choice.
AU.FROM = { { "squad", "Squad only" }, { "friends", "Squad, friends and guild" }, { "everyone", "Everyone" } }
AU.FROM_SHORT = { squad = "Squad", friends = "Squad, friends, guild", everyone = "Everyone" }
-- (Shared quests is not one of them: squad members in the party only, owner 25 Nov 2026)
AU.ACCEPTS = { invite = true, res = true, summon = true, rolecheck = true }
function AU.acceptFrom(key)
  local s = db()
  local o = key and ns.Advanced and ns.Advanced.on() and type(s.acceptOverride) == "table" and s.acceptOverride[key]
  local v = o or s.acceptFrom
  if v ~= "friends" and v ~= "everyone" then v = "squad" end
  return v
end
--- Is `name` on this character's friends list (or a Battle.net friend playing this game)?
function AU.isFriend(name)
  local n = short(name)
  if not n then return false end
  n = n:lower()
  local CF = G.C_FriendList
  if CF and CF.GetNumFriends and CF.GetFriendInfoByIndex then
    for i = 1, (CF.GetNumFriends() or 0) do local f = CF.GetFriendInfoByIndex(i); if f and f.name and C().sameName(f.name, n) then return true end end
  elseif G.GetNumFriends and G.GetFriendInfo then
    for i = 1, (G.GetNumFriends() or 0) do local fn = G.GetFriendInfo(i); if fn and C().sameName(fn, n) then return true end end
  end
  local BN = G.C_BattleNet
  if BN and BN.GetFriendAccountInfo and G.BNGetNumFriends then
    for i = 1, (G.BNGetNumFriends() or 0) do
      local ok, a = pcall(BN.GetFriendAccountInfo, i)
      local gi = ok and a and a.gameAccountInfo
      if gi and gi.characterName and C().sameName(gi.characterName, n) then return true end
    end
  end
  return false
end
--- Is `name` in this character's guild?
function AU.isGuild(name)
  local n = short(name)
  if not (n and G.IsInGuild and G.IsInGuild() and G.GetNumGuildMembers and G.GetGuildRosterInfo) then return false end
  n = n:lower()
  for i = 1, (G.GetNumGuildMembers() or 0) do
    local gn = G.GetGuildRosterInfo(i)
    if gn and C().sameName(gn, n) then return true end
  end
  return false
end
--- May option `key` accept from `name`? inParty: a squad member must also be in the party (invites: not yet).
--- Returns the display name or nil.
function AU.allowed(key, name, inParty)
  local n = short(name)
  if not n then return nil end -- unknown / secret name: never
  local m = AU.member(n, inParty)
  if m then return m.name end
  local from = AU.acceptFrom(key)
  if from == "everyone" then return n end
  if from == "friends" and (AU.isFriend(n) or AU.isGuild(n)) then return n end
  return nil
end
local function shift() return G.IsShiftKeyDown and G.IsShiftKeyDown() and true or false end
--- One log line per automatic action (and a chat line with the Chat line option).
function AU.did(text)
  Core().log("info", "auto: " .. text)
  if AU.on("chat") then Core().print(text) end
  AU.last = text
end
local function skipShift(what) if shift() then Core().log("info", "auto: " .. what .. " skipped (Shift held)"); return true end return false end
local function call(f, ...) if not f then return false end return pcall(f, ...) end

-- ------------------------------------------------------------------ messages (data only)
--- The quest flow's messages go first when the game holds messages back (throttle): the squad waits for them.
AU.PRIO = { QT = true, QN = true, QD = true, QS = true, QG = true, QM = true }
local function clean(t) return (tostring(t or ""):gsub("[|\n\r]", "")):sub(1, 60) end
function AU.send(...)
  if not C().inParty() then return false end
  local parts = {}
  for i = 1, select("#", ...) do parts[i] = clean(select(i, ...)) end
  return (C().sendAddon(AU.PREFIX, table.concat(parts, "|"), (G.IsInRaid and G.IsInRaid()) and "RAID" or "PARTY", "auto " .. tostring(parts[1]),
    false, AU.PRIO[parts[1]] and { prio = true } or nil))
end
AU.leaderQuests = {}   -- quest IDs the squad leader has (from "QL" messages)
AU.leaderReward = {}   -- questID -> reward index the leader picked
function AU.receive(prefix, text, _, sender)
  if prefix ~= AU.PREFIX or type(text) ~= "string" then return end
  C().arrived(prefix, sender)
  if C().isMe(sender) then return end -- our own message, echoed back by the party channel
  local m = AU.member(sender, true)
  if not m then return C().drop(prefix, sender, "not a squad member in your party (name not matched)") end -- only squad members in the party
  local f = {}
  for x in (text .. "|"):gmatch("([^|]*)|") do f[#f + 1] = x end
  local kind = f[1]
  if kind == "QL" and m.leader then
    AU.leaderQuests = {}
    for id in (f[2] or ""):gmatch("(%d+)") do AU.leaderQuests[tonumber(id)] = true end
    -- the quest window is already open here and the leader just took that quest: accept it now
    if AU.detailOpen and AU.leaderQuests[AU.detailOpen] then AU.onQuestDetail() end
  elseif kind == "QQ" and AU.isLeader() then AU.sendQuestList(1) -- a follower has a quest window open and asks again
  elseif kind == "QR" and m.leader then
    local q, i = tonumber(f[2]), tonumber(f[3])
    if i then
      for _, k in ipairs(AU.questKeys(q, f[4] ~= "" and f[4] or nil)) do AU.leaderReward[k] = i end
      AU.chooseReward()
    end
  elseif kind == "QT" then -- every character records every squad member's turn-in
    AU.turnedIn(tonumber(f[2]), m.name, f[3], f[4])
    if m.leader then AU.leaderTurnedIn(tonumber(f[2]), f[3]) end
  elseif kind == "QN" and AU.isLeader() then AU.notHad(tonumber(f[2]), f[3], m.name) -- had no such quest: nothing to hand in
  elseif kind == "QD" then AU.memberDone(f[2], m.name) -- that member has nothing left to hand in at this NPC
  elseif kind == "QS" and m.leader then
    -- f[6] = only for this member (its share failed for good)
    if not f[6] or f[6] == "" or C().sameName(f[6], (select(2, Core().me()) or {}).name or C().playerName()) then AU.onLeaderShare(tonumber(f[2]), f[3], f[4] ~= "0", f[5], f[4] == "2") end
  elseif kind == "QG" and AU.isLeader() then AU.shareAck(tonumber(f[2]), f[3], m.name, f[4])
  elseif kind == "QM" and AU.isLeader() then AU.missedShare(tonumber(f[2]), f[3], m.name)
  elseif kind == "QX" then AU.learnEscort(tonumber(f[2]), "from " .. m.name)
  elseif kind == "QO" then AU.squadOpened(tonumber(f[2]), tonumber(f[3]), m.name) -- an escort / event window is open
  elseif kind == "GO" and m.leader then AU.onGo(tonumber(f[2])) -- the squad is ready: start the escort / event now
  elseif kind == "QE" and m.leader then AU.onLeaderEscort(tonumber(f[2]), tonumber(f[3]), f[4], f[5], m.name)
  elseif kind == "QA" and m.leader then AU.abandonHere(tonumber(f[2]), f[3], m.name)
  elseif kind == "D" and m.leader then AU.applyDialog(f[2], f[3], tonumber(f[4]), f[5], m)
  elseif kind == "FL" and m.leader then AU.leaderFlewTo(f[2], f[3], tonumber(f[4]), m)
  elseif kind == "RV" and m.leader then AU.onLeaderRevived(m.name)
  end
end

-- ------------------------------------------------------------------ 0. accepts that are checked (owner, 25 Nov 2026)
-- A pcall'd AcceptResurrect returned true although the game ignored it (a ghost before the corpse recovery delay),
-- WoWBoxer said "Accepted" and hid Blizzard's box, so the resurrection was lost. Now every accept that has a Blizzard
-- box (resurrection, summon, party invite, a started quest, role check):
-- - never hides that box before the check (owner, 2 Dec 2026: an accept through the API leaves Blizzard's box on
--   screen, and its buttons then do nothing – so once the check says it worked, WoWBoxer closes that box itself:
--   StaticPopup_Hide for the matching dialog, plus the modern frames Compat.ACCEPT_FRAMES probes);
-- - waits for the corpse recovery delay (resurrection) or the end of the fight (summon), within the offer's time left;
-- - checks about 1 s after the call that it worked (alive again, summon gone or moved, in a group, quest in the log,
--   role chosen). Only then "Accepted ..."; else one chat line "click Accept yourself", the box shown again when it
--   is gone, and the reason in the log: delay, combat, blocked, expired or unknown.
AU.VERIFY = 1.2       -- seconds between the call and the check
AU.pending = {}       -- kind -> {who, at, expires, tried, ...}
AU.accepts = {}       -- the last outcomes {kind, who, ok, why, at} (diagnose)
local function dead() return G.UnitIsDeadOrGhost and C().safe(G.UnitIsDeadOrGhost("player")) == true or false end
local function inFight()
  if G.InCombatLockdown and G.InCombatLockdown() then return true end
  return G.UnitAffectingCombat and C().safe(G.UnitAffectingCombat("player")) == true or false
end
local function summonTimeLeft()
  local SI = G.C_SummonInfo
  local f = (SI and SI.GetSummonConfirmTimeLeft) or G.GetSummonConfirmTimeLeft
  if not f then return nil end
  local ok, t = pcall(f)
  return ok and tonumber(C().safe(t)) or nil
end
local function where()
  local x, y, _, map = nil, nil, nil, nil
  if G.UnitPosition then local ok, a, b, _, d = pcall(G.UnitPosition, "player"); if ok then x, y, map = C().safe(a), C().safe(b), C().safe(d) end end
  return tostring(map) .. ":" .. tostring(x and math.floor(x) or "?") .. ":" .. tostring(y and math.floor(y) or "?")
end
AU.ACC = {
  res = { what = "the resurrection", popups = { "RESURRECT", "RESURRECT_NO_SICKNESS", "RESURRECT_NO_TIMER" },
    life = function() return 60 + (C().corpseDelay() or 0) end,
    wait = function() local d = dead() and C().corpseDelay() or 0; if d and d > 0 then return "delay", d end end,
    call = function() return call(G.AcceptResurrect) end,
    ok = function() return not dead() end },
  summon = { what = "the summon", popups = { "CONFIRM_SUMMON" },
    life = function() return summonTimeLeft() or 120 end,
    wait = function() if inFight() then return "combat" end end,
    start = function(p) p.from = where() end,
    call = function()
      local SI = G.C_SummonInfo
      if SI and SI.ConfirmSummon then return (pcall(SI.ConfirmSummon)) end
      return call(G.ConfirmSummon)
    end,
    ok = function(p) local t = summonTimeLeft(); return (t ~= nil and t <= 0) or (p.from ~= nil and where() ~= p.from) end },
  invite = { what = "the group invite", popups = { "PARTY_INVITE", "PARTY_INVITE_XREALM" }, frames = "invite", life = function() return 60 end,
    call = function() return call(G.AcceptGroup) end,
    ok = function(p)
      if not (G.IsInGroup and G.IsInGroup()) then return false end
      p.inviter = AU.inviterHere(p.who)
      return p.inviter ~= false -- in a group, and the inviter is in it (or no party name can be read yet)
    end },
  quest = { what = "the quest", popups = { "QUEST_ACCEPT", "QUEST_ACCEPT_LOG_FULL" }, life = function() return 60 end,
    call = function(p) AU.acceptHow = { how = "join", title = p.title, at = now() }; return call(G.ConfirmAcceptQuest) end,
    ok = function(p) return p.done or C().questInLog(nil, p.title) end },
  role = { what = "the role check", popups = {}, frames = "role", life = function() return 60 end,
    call = function() return call(G.CompleteLFGRoleCheck, true) end,
    ok = function(p) return p.done == true end },
}
local function remember(kind, who, ok, why, hid)
  local a = AU.accepts
  a[#a + 1] = { kind = kind, who = who, ok = ok, why = why, at = math.floor(now()), hid = hid }
  while #a > 10 do table.remove(a, 1) end
end
--- Is one of Blizzard's boxes for this accept still shown?
local function popupShown(A)
  if not G.StaticPopup_Visible then return nil end
  for _, n in ipairs(A.popups) do if G.StaticPopup_Visible(n) then return true end end
  return false
end
--- Is the player in a party with `who`? true / false, or nil when no party member's name can be read yet (or a raid).
function AU.inviterHere(who)
  if G.IsInRaid and G.IsInRaid() then return nil end
  local known = false
  for _, u in ipairs(ns.Squad.PARTY) do
    local n = C().unitName(u)
    if n and n ~= "Unknown" and n ~= (G.UNKNOWNOBJECT or "Unknown") then
      known = true
      if C().sameName(n, who) then return true end
    end
  end
  if known then return false end
  return nil
end
--- The accept worked: close Blizzard's box for it (its buttons do nothing any more). Returns the names closed, or nil.
--- PARTY_INVITE declines in its OnHide unless the box was accepted, so the box is marked accepted first.
function AU.hideBox(kind)
  local A = AU.ACC[kind]
  local hid = {}
  for _, n in ipairs(A.popups) do
    local okV, vis, fr = false, nil, nil
    if G.StaticPopup_Visible then okV, vis, fr = pcall(G.StaticPopup_Visible, n) end
    if okV and vis then
      if type(fr) ~= "table" and type(vis) == "string" then fr = G[vis] end
      if type(fr) == "table" then fr.inviteAccepted = 1 end
      if G.StaticPopup_Hide and pcall(G.StaticPopup_Hide, n) then hid[#hid + 1] = n end
    end
  end
  for _, name in ipairs(A.frames and C().ACCEPT_FRAMES[A.frames] or {}) do
    local fr = G[name]
    if type(fr) == "table" and fr.IsShown and fr.Hide then
      local okS, shown = pcall(fr.IsShown, fr)
      if okS and shown and pcall(fr.Hide, fr) then hid[#hid + 1] = name end
    end
  end
  if #hid == 0 then return nil end
  local s = table.concat(hid, ", ")
  Core().log("info", "auto: closed Blizzard's box for " .. A.what .. " (" .. s .. ")")
  return s
end
--- The accept did not take: say so once, show Blizzard's box again if it is gone, log why.
function AU.acceptFailed(kind, why)
  local p, A = AU.pending[kind], AU.ACC[kind]
  if not p then return end
  AU.pending[kind] = nil
  if popupShown(A) == false and A.popups[1] and G.StaticPopup_Show and now() < p.expires then
    pcall(G.StaticPopup_Show, A.popups[kind == "res" and 3 or 1], p.who, p.title)
  end
  Core().print("Click Accept yourself: WoWBoxer could not accept " .. A.what .. " from " .. p.who .. " (" .. why .. ").")
  Core().log("info", "auto: " .. A.what .. " from " .. p.who .. " not accepted (" .. why .. ")")
  remember(kind, p.who, false, why)
end
--- Offer kind from who (already allowed): accept now or when it can be accepted.
function AU.offer(kind, who, extra)
  local A = AU.ACC[kind]
  local p = extra or {}
  p.who, p.at, p.expires = who, now(), now() + (A.life() or 60)
  AU.pending[kind] = p
  if A.start then A.start(p) end
  return AU.attempt(kind)
end
function AU.attempt(kind)
  local p, A = AU.pending[kind], AU.ACC[kind]
  if not p or p.tried then return false end
  if now() >= p.expires then AU.acceptFailed(kind, p.waitWhy or "expired"); return false end
  local why, sec = nil, nil
  if A.wait then why, sec = A.wait(p) end
  if why then
    if p.waitWhy ~= why then Core().log("info", "auto: " .. A.what .. " from " .. p.who .. " waits (" .. why .. (sec and (" " .. math.ceil(sec) .. " s") or "") .. ")") end
    p.waitWhy = why
    if sec and now() + sec >= p.expires then AU.acceptFailed(kind, why); return false end
    local after = G.C_Timer and G.C_Timer.After
    if after then after(sec and (sec + 0.3) or 1, function() AU.attempt(kind) end) end -- combat: also PLAYER_REGEN_ENABLED
    return false
  end
  if shift() then AU.pending[kind] = nil; Core().log("info", "auto: " .. A.what .. " skipped (Shift held)"); return false end
  p.tried = now()
  if not A.call(p) then AU.acceptFailed(kind, "error"); return false end
  local after = G.C_Timer and G.C_Timer.After
  if after then after(AU.VERIFY, function() AU.verify(kind) end) else AU.verify(kind) end
  return true
end
--- About 1 s after the call (or early, early = true, from an event that says it worked): did it take?
function AU.verify(kind, early)
  local p, A = AU.pending[kind], AU.ACC[kind]
  if not (p and p.tried) then return false end
  if A.ok(p) then
    AU.pending[kind] = nil
    AU.did("Accepted " .. A.what .. " from " .. p.who .. ".")
    remember(kind, p.who, true, p.waitWhy, AU.hideBox(kind))
    return true
  end
  if early then return false end
  AU.acceptFailed(kind, p.blocked and ("blocked: " .. tostring(p.blocked)) or "unknown")
  return false
end
--- ADDON_ACTION_BLOCKED / ADDON_ACTION_FORBIDDEN for WoWBoxer: the accept tried just now was blocked.
function AU.onBlocked(addon, fn)
  if addon ~= "WoWBoxer" then return end
  for _, p in pairs(AU.pending) do if p.tried and now() - p.tried <= 2 then p.blocked = fn or "?" end end
  local r = AU.revive
  if r and r.tried and now() - r.tried <= 2 then r.blocked = fn or "?" end
  AU.flyStop = tostring(fn or "?") -- a flight step the game blocked is never tried again
  -- the game names no function (UNKNOWN()) for some blocks: say what WoWBoxer did just before (diag for the next build)
  Core().log("info", "auto: blocked " .. tostring(fn) .. (AU.last and (" (just after: " .. tostring(AU.last) .. ")") or ""))
end

-- ------------------------------------------------------------------ 1. invites
function AU.onInvite(name)
  if not AU.on("invite") then return end
  local who = AU.allowed("invite", name, false) -- not in the party yet: matched by name only
  if not who then
    -- who sent it (owner's log 14 Dec: ten refusals on Rip without a name), and why a near miss did not count
    local raw = C().safe(name)
    local why = "not in your squad"
    local s, me = Core().me()
    for _, m in ipairs(s and s.members or {}) do
      if m ~= me and C().nameKey(m.name) and C().firstNameKey(m.name) == C().firstNameKey(raw) then
        why = "the name does not match squad member " .. m.name .. (m.realm and (" of " .. tostring(m.realm)) or "") .. " exactly"
      end
    end
    Core().log("info", "auto: the invite from " .. tostring(raw or "an unknown name") .. " was not accepted (" .. why ..
      "; Accept from: " .. AU.FROM_SHORT[AU.acceptFrom("invite")] .. ")")
    AU.inviteRefused = { from = tostring(raw), why = why, at = now() }
    return
  end
  if skipShift("invite") then return end
  AU.offer("invite", who)
end
AU.invited = {}
--- Leader: invite squad members who are not in the group (at most every INVITE_EVERY seconds per name).
function AU.inviteMissing()
  if not (AU.on("autoInvite") and AU.isLeader()) then return 0 end
  local s, me = Core().me()
  local n = 0
  for _, m in ipairs(s and s.members or {}) do
    if m ~= me and not ns.Squad.unitOf(m) and now() - (AU.invited[m.name] or -1e9) >= AU.INVITE_EVERY then
      AU.invited[m.name] = now()
      local who = ns.Macros.inviteName(m)
      local inv = (G.C_PartyInfo and G.C_PartyInfo.InviteUnit) or G.InviteUnit -- [AFKLAR: without a key press on Forever]
      if call(inv, who) then n = n + 1; AU.did("Invited " .. m.name .. ".") end
    end
  end
  return n
end

-- ------------------------------------------------------------------ 1b. loot method (option lootMethod, owner 14 Dec 2026)
-- The leader, when it leads the group, sets the loot method chosen on the Automation page (Free for all when the option
-- is turned on) – when the group forms or changes, when the leader changes and when the choice changes. Only in a
-- group of squad members (a stranger in the group: nothing changes), never in combat (after it). It does not fight a
-- method the leader sets by hand: it only looks again on those events. Master looter: the leader is the looter.
-- [AFKLAR: Forever – whether GetLootMethod / SetLootMethod (or C_PartyInfo's) exist and work; diag.auto.loot.]
AU.LOOT_ENUM = { freeforall = 0, roundrobin = 1, master = 2, group = 3, needbeforegreed = 4 }
AU.LOOT_RETRY = 30 -- seconds before the same method is tried again when the game did not take it
AU.lootInfo = {}   -- diagnose: {want, had, ok, why, at}
local function lootApi()
  local P = G.C_PartyInfo
  return (P and P.GetLootMethod) or G.GetLootMethod, (P and P.SetLootMethod) or G.SetLootMethod, (P and P.SetLootMethod) ~= nil
end
--- The group's loot method now as one of AU.LOOT_ENUM's names (the modern API returns a number), or nil.
function AU.lootNow()
  local get = lootApi()
  if not get then return nil end
  local ok, v = pcall(get)
  v = ok and C().safe(v) or nil
  if type(v) == "number" then for k, n in pairs(AU.LOOT_ENUM) do if n == v then return k end end return "other" end
  return type(v) == "string" and v or nil
end
--- Squad members only in this group (this character, and others that are squad members in the party)?
local function squadOnlyGroup()
  local s, me = Core().me()
  local inGroup = 1
  for _, m in ipairs(s and s.members or {}) do if m ~= me and ns.Squad.unitOf(m) then inGroup = inGroup + 1 end end
  local n = G.GetNumGroupMembers and tonumber(G.GetNumGroupMembers()) or 0
  return n > 1 and n <= inGroup
end
function AU.applyLoot(why)
  AU.lootPending = nil
  local want = AU.lootMode()
  if want == "off" or not AU.isLeader() or not C().inParty() then return false end
  if not (G.UnitIsGroupLeader and C().safe(G.UnitIsGroupLeader("player"))) then return false end
  local info = AU.lootInfo
  local function note(ok, whyNot) info.want, info.ok, info.why, info.at, info.trigger = want, ok, whyNot, now(), why end
  if not squadOnlyGroup() then note(false, "someone outside the squad is in the group"); return false end
  local had = AU.lootNow()
  info.had = had
  if had == want then note(true, "already set"); return false end
  local _, set, modern = lootApi()
  if not set then note(false, "no loot method API"); return false end
  if G.InCombatLockdown and G.InCombatLockdown() then AU.lootPending = true; note(false, "combat: after it"); return false end
  if info.tried == want and info.triedAt and now() - info.triedAt < AU.LOOT_RETRY then return false end
  info.tried, info.triedAt = want, now()
  local me = want == "master" and C().playerName() or nil
  local ok = modern and pcall(set, AU.LOOT_ENUM[want], me) or pcall(set, want, me)
  note(ok, ok and nil or "error")
  local after = G.C_Timer and G.C_Timer.After
  local function took() if AU.lootNow() == want then info.tried, info.triedAt = nil, nil end end -- it took: no retry pause
  if after then after(1, took) else took() end
  if ok then
    for _, m in ipairs(AU.LOOT_MODES) do if m[1] == want then AU.did("Loot method set to " .. m[2] .. ".") end end
  end
  return ok
end
--- Look again in a moment (several roster events become one look).
function AU.lootSoon(why)
  if AU.lootMode() == "off" or AU.lootQueued then return end
  local after = G.C_Timer and G.C_Timer.After
  if not after then return AU.applyLoot(why) end
  AU.lootQueued = true
  after(1, function() AU.lootQueued = nil; pcall(AU.applyLoot, why) end)
end

-- ------------------------------------------------------------------ 2. quests
function AU.questIds()
  local out = {}
  local QL = G.C_QuestLog
  if QL and QL.GetNumQuestLogEntries and QL.GetInfo then
    local ok, n = pcall(QL.GetNumQuestLogEntries)
    for i = 1, (ok and n or 0) do local okI, info = pcall(QL.GetInfo, i); if okI and info and info.questID and not info.isHeader then out[#out + 1] = info.questID end end
  elseif G.GetNumQuestLogEntries and G.GetQuestLogTitle then
    local ok, n = pcall(G.GetNumQuestLogEntries)
    for i = 1, (ok and n or 0) do
      local r = { pcall(G.GetQuestLogTitle, i) }
      if r[1] and not r[5] and r[9] then out[#out + 1] = r[9] end -- title, level, tag, isHeader(5) … questID(9)
    end
  end
  return out
end
--- The leader's quest list as one message: "QL|id,id,…" – every quest that fits in an addon message (255).
--- (Before 1.1.1 each field was cut at 60 characters: ~10 quests, so newer quests never reached the followers.)
AU.QL_MAX = 250
function AU.questListText()
  local out = "QL|"
  local first = true
  for _, id in ipairs(AU.questIds()) do
    local add = (first and "" or ",") .. tostring(math.floor(tonumber(id) or 0))
    if #out + #add > AU.QL_MAX then break end
    out = out .. add
    first = false
  end
  return out
end
--- Leader: tell the followers which quests it has (for "Accept quests"). Several triggers in a row (taking every
--- quest from an NPC, roster updates) become one message, QL_DELAY after the last one (owner's log 14 Dec 2026: a list
--- per accept helped run into the game's throttle); a throttled send is tried again. tries = send now.
AU.QL_DELAY, AU.QL_RETRY, AU.QL_TRIES = 2, 2, 3
AU.qlSerial = 0
function AU.sendQuestList(tries)
  if not AU.isLeader() then return end
  local after = G.C_Timer and G.C_Timer.After
  AU.qlSerial = AU.qlSerial + 1
  local serial = AU.qlSerial
  if tries == nil and after then
    after(AU.QL_DELAY, function() if AU.qlSerial == serial then AU.sendQuestList(1) end end)
    return
  end
  if not C().inParty() then return end
  local ok = C().sendAddon(AU.PREFIX, AU.questListText(), (G.IsInRaid and G.IsInRaid()) and "RAID" or "PARTY", "auto QL", false, { latest = "auto QL" })
  if not ok and after and (tries or 1) < AU.QL_TRIES then
    after(AU.QL_RETRY, function() if AU.qlSerial == serial then AU.sendQuestList((tries or 1) + 1) end end)
  end
end
--- A hand-in or take session is running: something in the quest flow happened in the last BUSY_FOR seconds, or shares
--- still wait. The relay's quest check holds its messages back meanwhile (Relay.lua).
AU.BUSY_FOR = 4
AU.questAct = nil
AU.pushQueue = {}
local function act() AU.questAct = now() end
function AU.questBusy() return (AU.questAct ~= nil and now() - AU.questAct < AU.BUSY_FOR) or #AU.pushQueue > 0 end
--- A quest window opened by a player (a quest share): "questnpc" is then that player. Returns the name or nil.
--- [AFKLAR: Forever + Era – if it is not, the share looks like a quest giver's window and Quest givers decides; a
--- follower then asks the leader for its list (QQ) and accepts when it arrives.]
function AU.questFromPlayer()
  local isP = G.UnitIsPlayer and C().safe(G.UnitIsPlayer("questnpc"))
  if not isP then return nil end
  local n = G.UnitName and C().safe(G.UnitName("questnpc"))
  if type(n) ~= "string" or n == "" then return nil end
  return n
end
--- The squad member in the party who shares the open quest, or nil.
function AU.questSharer()
  local n = AU.questFromPlayer()
  local m = n and AU.member(n, true)
  return m and m.name or nil
end
AU.asked = {}
AU.ASK_EVERY = 5
--- The open quest window's id, or nil. Forever often returns 0 in quest windows (owner's logs 14 Dec 2026: "Handed in
--- 0", "Accepted quest #0"): 0 counts as unknown; the window's title stands in, and QUEST_ACCEPTED / QUEST_TURNED_IN
--- carry the real id.
local function questId()
  local id = G.GetQuestID and tonumber(C().safe(G.GetQuestID())) or nil
  return (id and id > 0) and id or nil
end
--- The quest's title when the game tells it (the open window, then the quest cache / log), or nil.
local function rawTitle(id)
  local t = G.GetTitleText and C().safe(G.GetTitleText())
  if type(t) == "string" and t ~= "" then return t end
  id = tonumber(id)
  if id and id > 0 then return C().questTitleFor(id) end
  return nil
end
--- What to call a quest: its title; else the title just picked from this NPC's list, the start of the NPC's quest
--- text, the number, or the NPC. Never "0", "#0" or a placeholder like "this quest" (Rap's log 14 Dec 2026).
local function questTitle(id)
  local t = rawTitle(id)
  if t then return t end
  id = tonumber(id)
  local P = AU.pickedQuest
  if P and P.title and now() - P.at <= 5 and (not (id and id > 0) or P.id == id) then return P.title end
  if id and id > 0 then return AU.turnInTitle[id] or ("quest #" .. id) end
  local x = G.GetQuestText and C().safe(G.GetQuestText())
  x = type(x) == "string" and x:gsub("%s+", " "):gsub("^ ", "") or ""
  if #x > 40 then x = x:sub(1, 40):gsub("%s+%S*$", "") .. "..." end
  if x ~= "" then return '"' .. x .. '"' end
  return "the quest from " .. (AU.window.npc or "the quest giver")
end
AU.rawTitle, AU.questTitle = rawTitle, questTitle
--- One key for a quest, used everywhere (the leader's list, QT, shares, events, logs): the id when it is known (> 0),
--- else "t:" + the lower-case title; nil when neither is known.
function AU.questKey(id, title)
  id = tonumber(id)
  if id and id > 0 then return math.floor(id) end
  if type(title) == "string" and title ~= "" and not title:find("^#") then return "t:" .. title:lower() end
  return nil
end
--- Both keys of a quest (id and title) – a message may carry one or both.
local function questKeys(id, title)
  local out = {}
  local a, b = AU.questKey(id), AU.questKey(nil, title)
  if a then out[#out + 1] = a end
  if b then out[#out + 1] = b end
  return out
end
AU.questKeys = questKeys
--- A short line on screen (the yellow line of the error frame) and in the log.
function AU.notice(text)
  local f = G.UIErrorsFrame
  if f and f.AddMessage then pcall(f.AddMessage, f, text, 1, 0.82, 0) end
  Core().log("info", "auto: " .. text)
  AU.lastNotice = text
end
--- quiet: log only (Leader takes, squad hands in first: the line comes with the share).
local function accept(id, how, quiet)
  if skipShift("quest") then return false end
  -- read the title first: after AcceptQuest the window can be empty, and some Forever quests have GetQuestID() 0
  local title = questTitle(id)
  AU.acceptTitle = { title = rawTitle(id), at = now() }
  AU.acceptHow = { how = AU.questFromPlayer() and "got" or "npc", title = AU.acceptTitle.title, at = now() }
  if call(G.AcceptQuest) then
    AU.detailOpen = nil
    act()
    if quiet then Core().log("info", "auto: accepted quest " .. title .. (how or "")) else AU.did("Accepted quest " .. title .. (how or "") .. ".") end
    return true
  end
  return false
end
--- In the log already? Without a quest id (0 on some Forever quests) the window's title is used.
local function inLog(id)
  local n = tonumber(id)
  if n and n > 0 then return C().questInLog(n) end
  local t = G.GetTitleText and C().safe(G.GetTitleText())
  return C().questInLog(nil, type(t) == "string" and t or nil)
end

-- ------------------------------------------------------------------ 2a. escorts and events start together
-- Owner 14 Dec 2026 (09:05, corrections 10:53/10:54): turn in automatically, always; accept automatically and at
-- once, always – chain quests too – except a quest known to start an escort or event. For those every character
-- waits until the whole squad in the party has turned in the quest before it (or has the new quest's window open
-- when it is the first quest of a chain); then the leader sends "GO|id" and every character with that window open
-- accepts at the same moment, the leader included. A character without the window open joins through
-- QUEST_ACCEPT_CONFIRM (Shared quests). No timeout accept: after CHAIN_WAIT one line says who is missing, and the
-- wait goes on while the windows are open. (The Missing Diplomat, Rup's log 23 Nov 2026: the leader started the event
-- before the followers had turned in, so they could not join it.)
-- Messages (data only, squad members in the party): QT|id (turned in), QO|id|prev (escort window open), GO|id (the
-- leader: start now), QX|id (id raised a QUEST_ACCEPT_CONFIRM: an event), QE|id|prev|prevTitle|title (the leader
-- accepted the next quest of a chain).
AU.CHAIN_WINDOW = 5   -- a quest window this soon after a turn-in is the next quest of that chain
AU.CHAIN_WAIT = 20    -- after this long, one line names who is missing (the wait goes on)
AU.TURNIN_KEEP = 300  -- a turn-in or an open escort window counts this long
AU.CONFIRM_KEEP = 60  -- a QUEST_ACCEPT_CONFIRM is matched to a QUEST_ACCEPTED this long
AU.GO_KEEP = 10       -- a GO that arrived just before this character's window opened still starts it
AU.lastGo = nil       -- {id, at}: the last GO
AU.turnIns = {}       -- questID -> {name -> time}: the squad's turn-ins ("QT", and this character's own)
AU.opened = {}        -- questID -> {name -> time}: who has that escort window open ("QO", and this character)
AU.turnInTitle = {}   -- questID -> title of a quest this character turned in (for the lines)
AU.lastTurnIn = nil   -- {id, at}: this character's last turn-in
AU.chainOffer = nil   -- {id, prev, at}: the quest window opened right after this character's turn-in
AU.escort = nil       -- {id, prev, title, since, at, slow, go}: the escort / event the squad gathers for
AU.leaderStart = nil  -- follower: {id, prev, prevTitle, title, at, told} from the leader's "QE"
AU.confirmSeen = nil  -- {title, from, at}: the last QUEST_ACCEPT_CONFIRM (to learn its quest id)
AU.escortLearned = {} -- diag: {id, why} remembered this session
local function myName() local _, me = Core().me(); return me and me.name or short(C().playerName()) end
local function fresh(t) return t and now() - t <= AU.TURNIN_KEEP end
--- Record that `name` turned in the quest (every key it is known by).
local function recordTurnIn(id, title, name)
  for _, k in ipairs(questKeys(id, title)) do AU.turnIns[k] = AU.turnIns[k] or {}; AU.turnIns[k][name] = now() end
end
--- Did `name` turn in the quest lately (by id or title)?
function AU.turnedInBy(id, title, name)
  for _, k in ipairs(questKeys(id, title)) do if AU.turnIns[k] and fresh(AU.turnIns[k][name]) then return true end end
  return false
end
--- This character turned in a quest (the reward click with the window's id or title, then QUEST_TURNED_IN with the
--- real id): remember it and tell the squad "QT|id|title". Returns true the first time (the "Handed in" line).
function AU.noteTurnIn(id, title)
  id = tonumber(id)
  if id and id <= 0 then id = nil end
  if type(title) ~= "string" or title == "" or title:find("^#") then title = nil end
  if not (id or title) then return false end
  local L = AU.lastTurnIn
  if L and now() - L.at <= AU.CHAIN_WINDOW and ((id and L.id == id) or (title and L.title and L.title:lower() == title:lower())) then
    if id and not L.id then -- the real id came after the title (QUEST_TURNED_IN): tell the squad once more, with it
      L.id = id
      L.title = L.title or title
      recordTurnIn(id, L.title, myName() or "?")
      if AU.npcHand and AU.isLeader() then AU.handNote(id, L.title) end
      AU.send("QT", id, L.title or "")
    end
    return false
  end
  AU.lastTurnIn = { id = id, title = title, at = now() }
  act()
  if AU.window.npc then AU.picked.handed, AU.picked.handedAt = (AU.picked.handed or 0) + 1, now() end
  if id and title then AU.turnInTitle[id] = title end
  local me = myName()
  if me then recordTurnIn(id, title, me) end
  if AU.isLeader() and AU.questGiverMode() == "squad" then AU.handNote(id, title) end
  AU.send("QT", id or 0, title or "", AU.window.npc or "")
  return true
end
--- The quest before quest id when its window opened within CHAIN_WINDOW of this character's turn-in, else nil.
function AU.chainPrev(id)
  local T = AU.lastTurnIn
  if T and T.id ~= id and now() - T.at <= AU.CHAIN_WINDOW then return T.id end
  return nil
end
--- The squad members in the party who are not ready for escort e (not turned in e.prev, and no e.id window open).
--- withMe: this character counts too (the leader's start check).
function AU.notReady(e, withMe)
  local s, me = Core().me()
  local got, open, out = e.prev and AU.turnIns[e.prev] or {}, AU.opened[e.id] or {}, {}
  for _, m in ipairs(s and s.members or {}) do
    if (withMe or m ~= me) and (m == me or ns.Squad.unitOf(m)) and not (fresh(got[m.name]) or fresh(open[m.name])) then
      out[#out + 1] = m.name
    end
  end
  return out
end
--- The escort record for quest id (a new one when the squad gathers for another quest).
local function escortFor(id, prev)
  local e = AU.escort
  if not (e and e.id == id and not e.go and fresh(e.at)) then
    e = { id = id, since = now() }
    AU.escort = e
    local after = G.C_Timer and G.C_Timer.After
    if after then after(AU.CHAIN_WAIT, function() AU.escortSlow(e) end) end
  end
  if prev and not e.prev then e.prev = prev end
  e.at = now()
  return e
end
local function waitLine(e, names)
  AU.notice("Waiting for " .. table.concat(names, ", ") .. (e.prev and " to turn in." or (" to open " .. (e.title or ("#" .. e.id)) .. ".")))
end
--- This character opened escort / event id: tell the squad, then start (leader) or wait.
function AU.escortOpen(id)
  local g = AU.lastGo
  if g and g.id == id and now() - g.at <= AU.GO_KEEP then return AU.onGo(id) end -- GO came just before the window
  local prev = AU.chainPrev(id)
  local had = AU.escort and AU.escort.id == id and not AU.escort.go and AU.opened[id] and AU.opened[id][myName() or ""]
  local e = escortFor(id, prev)
  e.title = questTitle(id)
  local me = myName()
  if me then AU.opened[id] = AU.opened[id] or {}; AU.opened[id][me] = now() end
  if not had then AU.send("QO", id, e.prev or 0) end
  return AU.escortCheck()
end
--- A squad member in the party has escort id open ("QO").
function AU.squadOpened(id, prev, name)
  if not id or id <= 0 or not name then return end
  AU.opened[id] = AU.opened[id] or {}
  AU.opened[id][name] = now()
  local e = escortFor(id, (prev and prev > 0) and prev or nil)
  if AU.isLeader() or AU.detailOpen == e.id then return AU.escortCheck() end
end
--- Everyone ready? The leader sends GO and starts; others show who is missing (window open only).
function AU.escortCheck()
  local e = AU.escort
  if not e or e.go then return false end
  if #AU.notReady(e, true) == 0 then
    if AU.isLeader() then
      e.go = true
      AU.send("GO", e.id)
      Core().log("info", "auto: the squad is ready for " .. tostring(e.title or e.id) .. " – GO")
      return AU.onGo(e.id)
    end
    if AU.detailOpen == e.id then AU.notice("Everyone is ready – starting " .. (e.title or ("#" .. e.id)) .. " with the leader.") end
    return false
  end
  if AU.detailOpen == e.id then
    local names = AU.notReady(e)
    if #names > 0 then waitLine(e, names) end
  end
  return false
end
--- CHAIN_WAIT after the squad began to gather: one line with who is missing; the wait goes on.
function AU.escortSlow(e)
  if AU.escort ~= e or e.go or e.slow or AU.detailOpen ~= e.id then return end
  local names = AU.notReady(e)
  if #names == 0 then return end
  e.slow = true
  local x = e.prev and (AU.turnInTitle[e.prev] or ("#" .. e.prev)) or (e.title or ("#" .. e.id))
  AU.notice(table.concat(names, ", ") .. (#names == 1 and " hasn't " or " haven't ") .. (e.prev and "turned in " or "opened ") ..
    x .. " yet – " .. (e.title or "it") .. " starts when everyone has.")
end
--- GO for escort id (the leader's message, or the leader itself): accept it now when its window is open here.
function AU.onGo(id)
  local e = AU.escort
  if e and e.id == id then e.go = true end
  if id then AU.lastGo = { id = id, at = now() } end
  if not id or AU.detailOpen ~= id then return false end
  local mode = AU.questGiverMode()
  if mode == "off" or inLog(id) then return false end
  if AU.isLeader() and mode ~= "all" then -- Followers only: the leader picks quests himself
    AU.alert("Everyone is ready, accept " .. questTitle(id) .. " now.", true)
    return false
  end
  return accept(id, " with the squad")
end
--- A squad member in the party turned in a quest ("QT|id|title|npc").
function AU.turnedIn(id, name, title, npc)
  if not name then return end
  id = tonumber(id)
  if id and id <= 0 then id = nil end
  if title == "" then title = nil end
  if not (id or title) then return end
  recordTurnIn(id, title, name)
  local nk = AU.npcKey(npc)
  if nk then AU.npcTurn[name] = AU.npcTurn[name] or {}; AU.npcTurn[name][nk] = now() end
  local l = ns.Relay and ns.Relay.logs and ns.Relay.logs[name]
  if id and l and l.ids then l.ids[id] = nil end -- the quest check's copy of its log, without waiting for the next one
  if id and title and not AU.turnInTitle[id] then AU.turnInTitle[id] = title end
  local e = AU.escort
  if e and id and e.prev == id then AU.escortCheck() end
  AU.squadHandCheck()
end

-- ------------------------------------------------------------------ 2a'. which quests are escorts and events
--- Remembered escort / event quests (account-wide, this game's SavedVariables): quest id -> true.
local function knownEscorts() return Core().db and Core().db.escortQuests end
function AU.knownEscort(id)
  local k = knownEscorts()
  return (id and k and k[tonumber(id)]) and true or false
end
--- Quest id raised a QUEST_ACCEPT_CONFIRM for the squad (or a squad member says so, "QX"): an event from now on.
function AU.learnEscort(id, why, tell)
  id = tonumber(id)
  if not id or id <= 0 or not Core().db then return false end
  if tell then AU.send("QX", id) end
  if AU.knownEscort(id) or C().questIsEscort(id) then AU.checkMissed(id); return false end
  Core().db.escortQuests = Core().db.escortQuests or {}
  Core().db.escortQuests[id] = true
  AU.escortLearned[#AU.escortLearned + 1] = { id = id, why = why }
  Core().log("info", "auto: quest " .. id .. " remembered as an escort or event (" .. tostring(why) .. ")")
  local t = C().questTitleFor(id) or ("Quest #" .. id)
  Core().print(t .. " starts an event, WoWBoxer will wait for the squad next time.")
  AU.checkMissed(id)
  return true
end
--- Escort or event: the Compat probe (list, QuestieDB seed, quest tag) or a remembered quest id.
function AU.isEscort(id) return C().questIsEscort(id) or AU.knownEscort(id) end
--- One clear line (raid warning + chat) with the warning sound.
function AU.alert(text, sound)
  local RL = ns.Relay
  if RL and RL.warn then RL.warn(text) else AU.notice(text) end
  if sound and RL and RL.sound then RL.sound() end
  Core().log("info", "auto: " .. text)
  AU.lastNotice = text
end
--- Leader accepted quest id (QUEST_ACCEPTED): the next quest of a chain → "QE", so a follower that has not turned in
--- the quest before it is told when it is an escort or event (known now, or learned in a moment from a confirm).
function AU.leaderStarted(id)
  local o = AU.chainOffer
  if not (id and o and o.id == id and o.prev and now() - o.at <= AU.TURNIN_KEEP) then return end
  AU.chainOffer = nil
  AU.send("QE", id, o.prev, AU.turnInTitle[o.prev] or "", questTitle(id))
end
--- Follower: the leader accepted quest id after quest prev ("QE").
function AU.onLeaderEscort(id, prev, prevTitle, title, from)
  if not id then return end
  AU.leaderStart = { id = id, prev = prev, prevTitle = prevTitle, title = title, from = from, at = now() }
  AU.checkMissed(id)
end
--- The leader started escort / event id while this character still has the quest before it: one line.
function AU.checkMissed(id)
  local L = AU.leaderStart
  if not (L and L.id == id and not L.told and now() - L.at <= AU.CONFIRM_KEEP and AU.isEscort(id)) then return end
  if not L.prev or not C().questInLog(L.prev) then return end
  L.told = true
  local x = C().questTitleFor(L.prev) or ((L.prevTitle and L.prevTitle ~= "") and L.prevTitle) or ("#" .. L.prev) -- own log first
  AU.alert("Turn in " .. x .. " first, then ask the leader to restart or share" ..
    ((L.title and L.title ~= "") and (" " .. L.title) or "") .. ".")
end
--- QUEST_ACCEPTED on any character: a quest accepted right after a QUEST_ACCEPT_CONFIRM for it is an escort / event.
--- confirmed = this accept is WoWBoxer's ConfirmAcceptQuest (pending.quest); else the titles must match.
function AU.learnFromAccept(id, confirmed, logIndex)
  local c = AU.confirmSeen
  id = tonumber(id)
  if not (c and id and now() - c.at <= AU.CONFIRM_KEEP) then return false end
  local t = C().questTitleFor(id, logIndex)
  if not confirmed and not (t and c.title and t:lower() == tostring(c.title):lower()) then return false end
  AU.confirmSeen = nil
  return AU.learnEscort(id, "QUEST_ACCEPT_CONFIRM from " .. tostring(c.from), true)
end
--- Diagnose: the escort probe and the remembered quests [AFKLAR: Forever + Era, until the owner's test].
function AU.escortDiag()
  local known = {}
  for id in pairs(knownEscorts() or {}) do known[#known + 1] = id end
  table.sort(known)
  return { afklar = "escort/event detection: QuestieDB seed, quest tag, C_QuestLog tag/type, QUEST_ACCEPT_CONFIRM after an accept – check after the owner's escort test",
    api = C().escortProbe(), last = AU.lastTag, known = known, learned = AU.escortLearned, confirm = AU.confirmSeen,
    escort = AU.escort, leaderStart = AU.leaderStart, hand = AU.handDiag() }
end

-- ------------------------------------------------------------------ 2c. Leader takes, squad hands in first
-- The main mode and the default of Quest givers (owner, 14 Dec 2026 15:38):
-- 1. every character hands in every quest that is complete at the NPC it talks to, one after the other (Turn in
--    quests, 3b: AU.handInNext, then QUEST_PROGRESS → CompleteQuest once per window → QUEST_COMPLETE → the reward);
-- 2. followers never accept from the NPC before the leader has the quest;
-- 3. the leader first hands in everything it can there (an offer in between is declined: the NPC's list comes back and
--    the offer stays on it). Then it accepts nothing there until every squad member in the party has said it is done
--    at that NPC ("QD|npc": nothing completable left) or is known to have nothing to hand in there ("QN", or the
--    quest check's fresh log); then at once (owner, 15 Dec 2026 evening: no pauses). A follower that is done keeps its NPC window
--    open (owner, 15 Dec 2026 17:22): it takes the leader's quests there (5). One line "Waiting for Rup, Rap to hand in at <NPC>." with a Take quests now button while
--    the leader's NPC window is open; no timeout;
-- 4. then the leader takes every quest there (AU.leaderTakeQuests) and shares them one at a time (2d):
--    "QS|id|title|shared|npc" and one chat line per quest. Escorts and events too: the followers have handed in, so they get the game's join offer
--    (QUEST_ACCEPT_CONFIRM, Shared quests);
-- 5. a follower with that NPC's window open takes the same quests there, FOLLOW_DELAY after the leader's "QS", one after
--    the other ("QG taking", then "QG npc": AU.takeStep). An escort or event is only joined (QUEST_ACCEPT_CONFIRM),
--    never taken from the NPC; no join within JOIN_WAIT = one line. A follower without that window accepts the share
--    (Shared quests) and answers it ("QG|id|title|result"). A share that did not arrive within SHARE_WAIT is taken the
--    next time the NPC's window is open ("QM" gives the leader one line); a quest that can't be shared gives
--    "Talk to <NPC> for X."
-- Messages are data only and come from squad members in the party only (receive).
AU.CLOSE_DELAY = 0.1  -- a window is closed this long after its event (the game's own frame must have opened first)
AU.npcDone = {}       -- member name -> {npc key -> time}: "QD", nothing left to hand in at that NPC
AU.npcTurn = {}       -- member name -> {npc key -> time}: its last turn-in at that NPC ("QT")
AU.notComplete = {}   -- quest key -> time: an NPC showed that quest as not complete on this character
AU.SHARE_WAIT = 2.5   -- seconds a follower waits for the leader's share before it takes the quest from the NPC
AU.FOLLOW_DELAY = 0.2 -- seconds after the leader took a quest before a follower takes it from its own NPC window: only so
                      -- long that the join offer of an escort nobody knew yet is here first (it is never started twice)
AU.JOIN_WAIT = 5      -- seconds a follower waits for the join offer of an escort or event before the line
AU.TAKE_WAIT = 3      -- seconds for each step of a take (the quest's window, the quest log)
AU.LIST_WAIT = 1.5    -- seconds the NPC's list may be gone between two quests
AU.STEP = 0.1         -- seconds between two looks at the window while a take waits for the game
AU.DONE_DELAY = 0.15  -- the window closed after the last hand-in and no list came back: "QD" after this long
AU.takeQueue = {}     -- follower: the leader's quests it takes from its NPC window, in order (records of leaderShares)
AU.confirmed = {}     -- lower-case title -> time: a squad member started it (QUEST_ACCEPT_CONFIRM): only joined
AU.npcHand = nil      -- leader: {npc, at, handed = {{id, title, at}}, waiting, released}
AU.notHadBy = {}      -- quest key -> {name -> time}: "QN", that member had no such quest
AU.leaderShares = {}  -- follower: quest key -> {id, title, at, shared, got}
AU.leaderTitles = {}  -- follower: lower-case title -> true (the leader's quests by title, for Forever's id 0)
--- The same NPC in every window: the name as it travels in a message, lower case.
function AU.npcKey(npc)
  local k = clean(npc):lower()
  return k ~= "" and k or nil
end
local function npcNow() return (G.UnitName and C().safe(G.UnitName("npc"))) or nil end
--- A quest window of an NPC is open: remember which NPC.
function AU.noteNpc()
  local n = npcNow()
  if n and not (G.UnitIsPlayer and C().safe(G.UnitIsPlayer("npc"))) then AU.window.npc = n; AU.pickSession() end
  AU.window.open = true
end
--- The leader's hand-in session at the NPC whose window is open (a new one at another NPC or after TURNIN_KEEP).
local function handSession(create)
  local npc, S = AU.window.npc, AU.npcHand
  if S and ((npc and S.npc and S.npc ~= npc) or now() - S.at > AU.TURNIN_KEEP) then S = nil; AU.npcHand = nil; AU.hideWait() end
  if not S and create then S = { npc = npc, at = now(), start = now(), handed = {} }; AU.npcHand = S end
  return S
end
--- Leader: it handed in a quest here.
function AU.handNote(id, title)
  if not AU.window.npc then return end -- not at an NPC (a turn-in without a quest giver): nothing to wait for
  if AU.npcHand and AU.npcHand.took then AU.npcHand = nil end -- the round before ended with taking: a new one
  local S = handSession(true)
  S.at = now()
  for _, q in ipairs(S.handed) do
    if (id and q.id == id) or (title and q.title and q.title:lower() == title:lower()) then q.id = q.id or id; q.title = q.title or title; return end
  end
  S.handed[#S.handed + 1] = { id = id, title = title, at = now() }
  S.released = nil
end
--- Is squad member m done with quest q (handed it in, or never had it)?
local function doneWith(m, q)
  if AU.turnedInBy(q.id, q.title, m.name) then return true end
  for _, k in ipairs(questKeys(q.id, q.title)) do local t = AU.notHadBy[k] and AU.notHadBy[k][m.name]; if fresh(t) then return true end end
  local RL = ns.Relay
  local l = RL and RL.logs and RL.logs[m.name]
  if q.id and l and l.ids and now() - (l.at or -1e9) <= (RL.QC_FRESH or 45) and not l.ids[q.id] then return true end -- quest check: not in its log
  return false
end
--- The squad members in the party, without this character.
local function partyMembers()
  local s, me = Core().me()
  local out = {}
  for _, m in ipairs(s and s.members or {}) do if m ~= me and ns.Squad.unitOf(m) then out[#out + 1] = m end end
  return out
end
--- When squad member m said it is done at NPC key nk ("QD"), when that still counts.
local function doneAt(m, nk)
  local D = nk and AU.npcDone[m.name] and AU.npcDone[m.name][nk]
  return fresh(D) and D or nil
end
--- Leader: the squad members in the party who are not done here. Done = its QD came after its last turn-in at this NPC,
--- and each quest the leader handed in it has handed in too, never had, or could not (a QD since the leader began).
function AU.squadHandWaiting()
  local S = handSession(false)
  if S and S.released then return {} end
  local nk = AU.npcKey(AU.window.npc or (S and S.npc))
  local out = {}
  for _, m in ipairs(partyMembers()) do
    local D = doneAt(m, nk)
    local T = nk and AU.npcTurn[m.name] and AU.npcTurn[m.name][nk]
    local waits = fresh(T) and not (D and D >= T)
    for _, q in ipairs(S and S.handed or {}) do if not doneWith(m, q) and not (D and D >= S.start) then waits = true end end
    if waits then out[#out + 1] = m.name end
  end
  return out
end
--- Leader: may it take quests here now? True = not yet: someone still hands in (the wait line).
function AU.takeBlocked()
  local names = AU.squadHandWaiting()
  if #names > 0 then AU.showWait(names); return true end
  return false
end
--- A squad member has nothing left to hand in at this NPC ("QD|npc").
function AU.memberDone(npc, name)
  local nk = AU.npcKey(npc)
  if not nk then return end
  AU.npcDone[name] = AU.npcDone[name] or {}
  AU.npcDone[name][nk] = now()
  if AU.isLeader() then Core().log("info", "auto: " .. name .. " is done at " .. npc) end
  return AU.squadHandCheck()
end
--- Is an NPC's quest or gossip window open on this character?
function AU.windowOpen()
  return (AU.window.gossip or AU.window.greeting or AU.completeOpen or AU.progressOpen or (AU.detailShown and not AU.questFromPlayer())) and true or false
end
--- Close this character's quest and gossip window, a moment later (the game's frame must have opened first). Never a
--- quest another player shares, and not while a hand-in is open.
function AU.closeNpc()
  local serial = AU.detailSerial
  local function go()
    if AU.detailSerial ~= serial or AU.completeOpen or AU.progressOpen or shift() then return end
    if AU.detailShown and AU.questFromPlayer() then return end
    if AU.detailShown or AU.window.greeting then call(G.CloseQuest) end
    if AU.window.gossip then
      local GI = G.C_GossipInfo
      if GI and GI.CloseGossip then call(GI.CloseGossip) else call(G.CloseGossip) end
    end
  end
  local after = G.C_Timer and G.C_Timer.After
  if after then after(AU.CLOSE_DELAY, go) else go() end
end
--- An offer opened while this NPC still has finished quests of this character: decline it once, so the NPC's list
--- comes back for the next hand-in (the offer stays on it). True = on its way back.
--- [AFKLAR: that DeclineQuest brings the list back on Forever; else the line asks to talk to the NPC again.]
function AU.backToList(id)
  local P = AU.picked
  local key = AU.questKey(id, rawTitle(id)) or "?"
  if (P.left or 0) == 0 or not AU.on("turnin") or shift() then return false end
  P.declined = P.declined or {}
  if P.declined[key] then return false end
  P.declined[key] = true
  local after, npc, n, serial = G.C_Timer and G.C_Timer.After, AU.window.npc or "the quest giver", P.left, AU.detailSerial
  Core().log("info", "auto: " .. questTitle(id) .. " waits: " .. n .. " more to hand in at " .. npc .. " first")
  local function go() if AU.detailSerial == serial and AU.detailShown then call(G.DeclineQuest or G.CloseQuest) end end
  if not after then go(); return true end
  after(AU.CLOSE_DELAY, go)
  after(2, function()
    if AU.picked == P and P.left == n and not AU.windowOpen() then AU.notice("Talk to " .. npc .. " again: " .. n .. " more to hand in.") end
  end)
  return true
end
--- Follower: its hand-in run at this NPC is over (nothing completable left): tell the squad ("QD|npc"). Its window stays
--- open: it takes the leader's quests there (AU.takeStep).
function AU.handInsOver()
  local P, npc = AU.picked, AU.window.npc
  if AU.isLeader() or not npc or (P.left or 0) > 0 or not C().inParty() then return false end
  local handed = (P.handed or 0) > 0
  if handed or (P.quests and now() - (P.doneAt or -1e9) > 10) then
    P.doneAt, P.handed = now(), 0
    AU.send("QD", npc)
    if handed then Core().log("info", "auto: done handing in at " .. npc) end
  end
  return true
end
--- The line with the Take quests now button (made the first time it is needed).
local function waitFrame()
  if AU.waitFrame then return AU.waitFrame end
  local f = CreateFrame("Frame", "WoWBoxerQuestWait", G.UIParent)
  f:SetSize(440, 52)
  f:SetPoint("TOP", G.UIParent, "TOP", 0, -140)
  if f.SetFrameStrata then f:SetFrameStrata("DIALOG") end
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  if bg.SetColorTexture then bg:SetColorTexture(0, 0, 0, 0.65) end
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.text:SetPoint("TOP", f, "TOP", 0, -7)
  f.text:SetWidth(424)
  f.button = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.button:SetSize(130, 20)
  f.button:SetPoint("BOTTOM", f, "BOTTOM", 0, 5)
  f.button:SetText("Take quests now")
  f.button:SetScript("OnClick", function() AU.takeNow() end)
  f:Hide()
  AU.waitFrame = f
  return f
end
--- Leader: "Waiting for Rup, Rap to hand in at <NPC>." (one log line per change).
function AU.showWait(names)
  local S = handSession(true)
  S.waiting = true
  local text = "Waiting for " .. table.concat(names, ", ") .. " to hand in at " .. (S.npc or "the quest giver") .. "."
  local f = waitFrame()
  f.text:SetText(text)
  f:Show()
  if AU.waitText ~= text then AU.waitText = text; AU.lastNotice = text; Core().log("info", "auto: " .. text) end
  return text
end
function AU.hideWait()
  if AU.waitFrame and AU.waitFrame:IsShown() then AU.waitFrame:Hide() end
  AU.waitText = nil
end
--- Leader: the squad is done here (or Take quests now): take the quests while the NPC window is open.
function AU.squadReady(why)
  local S = AU.npcHand
  if S then S.waiting = nil end
  AU.hideWait()
  if not AU.windowOpen() then return false end -- it takes them when it talks to the NPC again
  Core().log("info", "auto: " .. why .. " at " .. tostring(S and S.npc or "the quest giver") .. " – the leader takes the quests")
  if AU.detailShown then return AU.onQuestDetail() end
  if AU.window.gossip or AU.window.greeting then return AU.leaderTakeQuests(AU.window.greeting and true or false) end
  return false
end
--- Leader: a squad member handed in or had no such quest – everyone done?
function AU.squadHandCheck()
  if not AU.isLeader() or AU.questGiverMode() ~= "squad" then return false end
  local S = AU.npcHand
  if not (S and S.waiting) then return false end
  if AU.takeBlocked() then return false end
  return AU.squadReady("the squad has handed in")
end
--- The button: go on without the ones still missing.
function AU.takeNow()
  local S = AU.npcHand
  if S then S.released = true end
  return AU.squadReady("Take quests now")
end
--- Follower: the leader handed in a quest ("QT"). Not in this log and not handed in here, or an NPC just showed it as
--- not complete: "QN", nothing to wait for.
function AU.leaderTurnedIn(id, title)
  if AU.isLeader() then return end
  if id and id <= 0 then id = nil end
  if title == "" then title = nil end
  if not (id or title) then return end
  local me = myName()
  if me and AU.turnedInBy(id, title, me) then return end
  local open = false
  for _, k in ipairs(questKeys(id, title)) do local t = AU.notComplete[k]; if t and now() - t <= 60 then open = true end end
  if not open and C().questInLog(id, title) then return end
  AU.send("QN", id or 0, title or "")
end
--- Leader: a squad member had no such quest ("QN").
function AU.notHad(id, title, name)
  if id and id <= 0 then id = nil end
  if title == "" then title = nil end
  for _, k in ipairs(questKeys(id, title)) do AU.notHadBy[k] = AU.notHadBy[k] or {}; AU.notHadBy[k][name] = now() end
  return AU.squadHandCheck()
end
--- Leader in this mode: a quest window from the NPC. Accept once the squad has handed in here (the line comes with
--- the share); followers: only the fallback (AU.followerDetail).
function AU.squadDetail(id)
  if inLog(id) then Core().log("info", "auto: quest " .. questTitle(id) .. " is already in your quest log"); return false end
  if AU.isLeader() then
    if AU.backToList(id) or AU.takeBlocked() then return false end
    if AU.npcHand then AU.npcHand.took = true end
    return accept(id, nil, true)
  end
  return AU.followerDetail(id, rawTitle(id))
end
local function shareFor(id, title)
  for _, k in ipairs(questKeys(id, title)) do if AU.leaderShares[k] then return AU.leaderShares[k] end end
  return nil
end
--- Is the open NPC window the one where the leader took this quest?
local function sameNpc(rec)
  local a = AU.npcKey(rec.npc)
  return a ~= nil and a == AU.npcKey(AU.window.npc)
end
--- Is this share record the quest with this id / title? Two known ids decide; else the titles.
local function isQuest(rec, id, title)
  if rec.id and id then return rec.id == id end
  return rec.title ~= nil and title ~= nil and rec.title:lower() == title:lower()
end
--- An escort or event (the probe, remembered, or a squad member just started it): a follower joins it, it never takes it
--- from the NPC.
function AU.joinOnly(id, title)
  if AU.isEscort(id) then return true end
  local t = title and AU.confirmed[title:lower()]
  return t ~= nil and now() - t <= AU.CONFIRM_KEEP
end
--- Follower, quest window from an NPC: only a quest the leader has. Its turn in the take queue, or (the window was opened
--- later) a quest whose share did not come or that can't be shared: taken here and the leader is told ("QM").
function AU.followerDetail(id, title)
  local sh = shareFor(id, title)
  local has = sh or (id and AU.leaderQuests[id]) or (title and AU.leaderTitles[title:lower()])
  if AU.backToList(id) then return false end -- more to hand in here first
  if AU.joinOnly(id or (sh and sh.id), title) then
    Core().log("info", "auto: quest " .. questTitle(id) .. " is an escort or event: joined with the leader, not taken from the quest giver")
    AU.handInsOver()
    return false
  end
  if sh and sh.taking then return AU.takeStep() end
  if not has then
    Core().log("info", "auto: quest " .. questTitle(id) .. " not accepted – Leader takes, squad hands in first: the leader takes it first")
    AU.handInsOver()
    return false
  end
  if sh and not sh.got and sameNpc(sh) and now() - sh.at < AU.SHARE_WAIT then return AU.takeSoon(sh) end -- a share would find this window open (busy)
  if sh and sh.shared and now() - sh.at < AU.SHARE_WAIT then
    Core().log("info", "auto: quest " .. questTitle(id) .. " – waiting for the leader's share")
    AU.handInsOver()
    return false
  end
  if sh and not sh.shared and now() - sh.at < AU.FOLLOW_DELAY then return AU.takeSoon(sh) end
  if accept(id, " from the quest giver – the leader's share didn't reach you") then
    if sh then sh.got = true end
    AU.send("QM", id or 0, title or "")
    return true
  end
  return false
end
--- Follower: answer a "QS" ("QG|id|title|result"): taking (from its own NPC window in a moment) · npc (taken there) ·
--- joining / join / nojoin (an escort or event) · got (the share) · has (had it already) · busy (its own window was open)
--- · none (nothing came within SHARE_WAIT) · failed · off (Shared quests is off) · shift.
function AU.ack(id, title, result) AU.send("QG", id or 0, title or "", result) end
AU.gotAt = {}  -- follower: quest key -> time it arrived in the log
AU.gotHow = {} -- follower: quest key -> got (share) / npc / join

-- The take queue: quests the leader took, taken from this follower's own NPC window, one after the other.
--- Can the quest be taken from the NPC window open here? On the list, or its own window; with another quest's window of
--- the same NPC open, or between two quests there, the list decides later.
function AU.offeredHere(rec)
  if AU.completeOpen or AU.progressOpen then return false end
  if AU.detailShown then
    if AU.questFromPlayer() then return false end
    local id = questId()
    return isQuest(rec, id, rawTitle(id)) or sameNpc(rec)
  end
  if AU.window.gossip or AU.window.greeting then
    for _, q in ipairs(AU.availableQuests(AU.window.greeting and true or false)) do if isQuest(rec, q.id, q.title) then return true end end
    return false
  end
  return sameNpc(rec) and (#AU.takeQueue > 0 or now() - (AU.takeMoved or -1e9) <= AU.LIST_WAIT)
end
--- One timer for the queue: the newest wins.
local function stepIn(sec)
  local after = G.C_Timer and G.C_Timer.After
  AU.takeSerial = (AU.takeSerial or 0) + 1
  local serial = AU.takeSerial
  if not after then return end
  after(math.max(sec, 0.05), function()
    if AU.takeSerial ~= serial then return end
    local ok, err = pcall(AU.takeStep)
    if not ok then Core().log("error", "auto: take: " .. tostring(err)) end
  end)
end
--- The leader took rec and it is offered here: take it FOLLOW_DELAY after the leader.
function AU.takeSoon(rec)
  if not rec.taking then
    AU.ack(rec.id, rec.title, "taking") -- no share needed; said once (the game lets only a few messages through in a row)
    rec.taking, rec.due = true, math.max(now(), rec.at + AU.FOLLOW_DELAY)
    rec.picks, rec.picked, rec.took, rec.declined = 0, nil, nil, nil
    AU.takeQueue[#AU.takeQueue + 1] = rec
    Core().log("info", "auto: the leader took " .. tostring(rec.title or rec.id) .. " – taking it here in a moment")
  end
  return AU.takeStep()
end
local function unqueue(rec)
  rec.taking = nil
  for i = #AU.takeQueue, 1, -1 do if AU.takeQueue[i] == rec then table.remove(AU.takeQueue, i) end end
end
--- It can't be taken here after all: the share (pushed again), or one line where to get it. why = failed: the accept
--- did not bring it.
local function notHere(rec, why)
  unqueue(rec)
  Core().log("info", "auto: " .. tostring(rec.title or rec.id) .. " could not be taken from the window here")
  if why then rec.shared = false; AU.ack(rec.id, rec.title, why)
  elseif rec.shared then AU.ack(rec.id, rec.title, "busy"); return end
  AU.talkLine(rec, 9)
end
--- The next step of the queue. Called by its timer and by the NPC's windows. True = the queue goes on.
function AU.takeStep()
  local Q = AU.takeQueue
  for i = #Q, 1, -1 do
    local r = Q[i]
    if r.got or C().questInLog(r.id, r.title) then unqueue(r) -- the share or a join was faster
    elseif AU.joinOnly(r.id, r.title) then unqueue(r); AU.awaitJoin(r) end
  end
  if #Q == 0 then
    if AU.closeAfter then AU.closeAfter = nil; AU.closeNpc() end
    return false
  end
  if AU.isLeader() or AU.questGiverMode() ~= "squad" then
    for i = #Q, 1, -1 do unqueue(Q[i]) end
    return false
  end
  local t = now()
  local rec, nextDue
  for _, r in ipairs(Q) do
    if r.took then -- accepted: the quest log comes first, then the next one
      if t - r.took < AU.TAKE_WAIT then stepIn(AU.TAKE_WAIT - (t - r.took)); return true end
      notHere(r, "failed")
      return AU.takeStep()
    end
    if r.due <= t then rec = rec or r elseif not nextDue or r.due < nextDue then nextDue = r.due end
  end
  if not rec then stepIn(nextDue - t); return true end
  if shift() then
    Core().log("info", "auto: quest skipped (Shift held)")
    for i = #Q, 1, -1 do local r = Q[i]; unqueue(r); AU.ack(r.id, r.title, "shift") end
    return false
  end
  local idle = t - math.max(rec.due, AU.takeMoved or 0, rec.picked or 0, rec.declined or 0) -- how long nothing happened
  if AU.completeOpen or AU.progressOpen or (AU.detailShown and AU.questFromPlayer()) then
    if idle < AU.TAKE_WAIT then stepIn(AU.STEP); return true end
    notHere(rec)
    return AU.takeStep()
  end
  if AU.detailShown then
    local id = questId()
    local title = rawTitle(id)
    for _, r in ipairs(Q) do
      if isQuest(r, id, title) then
        if r.due > t then stepIn(r.due - t); return true end
        if not accept(id, " from the quest giver, after the leader") then notHere(r, "failed"); return AU.takeStep() end
        r.took = t
        stepIn(AU.TAKE_WAIT)
        return true
      end
    end
    -- no title yet, or the window of the quest just taken is still closing
    if (not (id or title) or C().questInLog(id, title)) and idle < AU.LIST_WAIT then stepIn(AU.STEP); return true end
    if rec.declined then notHere(rec); return AU.takeStep() end
    rec.declined = t -- another quest's window: back to the NPC's list (the offer stays on it)
    call(G.DeclineQuest or G.CloseQuest)
    stepIn(AU.LIST_WAIT)
    return true
  end
  if AU.window.gossip or AU.window.greeting then
    if rec.picked and t - rec.picked < AU.TAKE_WAIT then stepIn(AU.TAKE_WAIT - (t - rec.picked)); return true end
    for _, q in ipairs(rec.picks < 2 and AU.availableQuests(AU.window.greeting and true or false) or {}) do
      if isQuest(rec, q.id, q.title) then
        rec.picks, rec.picked = rec.picks + 1, t
        AU.pickedQuest = { id = q.id, title = q.title, at = t }
        Core().log("info", "auto: opens " .. tostring(q.title) .. " – the leader has it")
        stepIn(AU.TAKE_WAIT)
        if q.pick() then return true end
        break
      end
    end
    notHere(rec)
    return AU.takeStep()
  end
  if idle < AU.LIST_WAIT then stepIn(AU.STEP); return true end -- between two windows
  notHere(rec)
  return AU.takeStep()
end
--- Follower: the leader has escort / event rec. The join offer is accepted by Shared quests (AU.onQuestConfirm); when
--- none came within JOIN_WAIT, one line.
function AU.awaitJoin(rec)
  if rec.joinWait or rec.told then return end
  rec.joinWait = true
  AU.ack(rec.id, rec.title, "joining")
  local function check()
    rec.joinWait = nil
    if rec.got or rec.told or C().questInLog(rec.id, rec.title) then return end
    rec.told = true
    AU.ack(rec.id, rec.title, "nojoin")
    local line = (rec.title or questTitle(rec.id)) .. " is an escort, join it from the leader or ask him to share it."
    AU.notice(line)
    Core().print(line)
  end
  local after = G.C_Timer and G.C_Timer.After
  if after then after(AU.JOIN_WAIT, check) else check() end
end
--- Follower: the leader took a quest ("QS|id|title|shared|npc"). The NPC's window is open here and offers it: taken there
--- a moment later (AU.takeSoon). An escort or event is joined. Else the share comes now – another window open here is
--- closed (the game says busy otherwise) – or, when it can't be shared, one line where to get it. early (shared = 2): the
--- leader has it and can't share it yet (others first, or the game is not ready): taken here now, else the next QS tells.
function AU.onLeaderShare(id, title, shared, npc, early)
  if id and id <= 0 then id = nil end
  if title == "" then title = nil end
  if not (id or title) then return end
  if npc == "" then npc = nil end
  act()
  if title then AU.leaderTitles[title:lower()] = true end
  if id then AU.leaderQuests[id] = true end
  local rec = shareFor(id, title)
  local told = rec and rec.got and not shared and now() - rec.at <= 10 -- it answered this one already (early, then 0)
  if not rec or rec.got or now() - rec.at > 60 then rec = { id = id, title = title } end
  rec.at, rec.shared, rec.npc, rec.asks = now(), shared, npc or rec.npc, (rec.asks or 0) + (early and 0 or 1)
  for _, k in ipairs(questKeys(id, title)) do AU.leaderShares[k] = rec end
  local squad = AU.questGiverMode() == "squad"
  if C().questInLog(id, title) then
    rec.got = true
    local how
    for _, k in ipairs(questKeys(id, title)) do if AU.gotAt[k] and now() - AU.gotAt[k] <= 10 then how = how or AU.gotHow[k] end end
    if (shared or squad) and not told then AU.ack(id, title, how or "has") end
    return
  end
  if not squad then
    if shared and not AU.on("questShared") then AU.ack(id, title, "off") end
    if id and id == AU.detailOpen then return AU.onQuestDetail() end -- its window is open here: take it now
    return
  end
  local open = AU.windowOpen()
  if AU.joinOnly(id, title) and (open or not shared) then return AU.awaitJoin(rec) end
  if rec.taking or AU.offeredHere(rec) then return AU.takeSoon(rec) end
  if early then return end
  local after = G.C_Timer and G.C_Timer.After
  if not shared then
    if after then after(1.5, function() pcall(AU.talkLine, rec, 1) end) else AU.talkLine(rec, 9) end
    return
  end
  if not AU.on("questShared") then AU.ack(id, title, "off")
  elseif open and (rec.asks > 1 or not sameNpc(rec)) then
    -- at the leader's NPC but not offered here: the game's own answer first (it can't take it); closed when shared again
    AU.ack(id, title, "busy")
    if #AU.takeQueue > 0 then AU.closeAfter = true else AU.closeNpc() end
  end
  local at = rec.at
  if after then after(AU.SHARE_WAIT + 0.2, function()
    if rec.got or rec.taking or rec.at ~= at then return end -- it came, or it is being shared again
    local ok, opened = pcall(AU.fallbackScan)
    if not (ok and opened) and AU.on("questShared") then AU.ack(id, title, "none") end
  end) end
end
--- Follower: a quest it has to fetch itself – one line with the NPC, unless it is being taken from the window here.
function AU.talkLine(sh, try)
  if sh.got or sh.told or sh.shared or sh.taking or C().questInLog(sh.id, sh.title) then return end
  if AU.joinOnly(sh.id, sh.title) then return AU.awaitJoin(sh) end
  local after = G.C_Timer and G.C_Timer.After
  if AU.windowOpen() and try < 4 and after then after(2, function() pcall(AU.talkLine, sh, try + 1) end); return end
  sh.told = true
  local line = "Talk to " .. (sh.npc or "the quest giver") .. " for " .. (sh.title or questTitle(sh.id)) .. "."
  AU.notice(line)
  Core().print(line)
end
--- Follower: a quest arrived in the log (QUEST_ACCEPTED): which way (share, npc, join), and the leader is told.
function AU.gotQuest(id, title)
  act()
  local sh, H = shareFor(id, title), AU.acceptHow
  local how
  if H and now() - H.at <= 5 and (not H.title or not title or H.title:lower() == title:lower()) then how = H.how; AU.acceptHow = nil
  elseif title and AU.confirmed[title:lower()] and now() - AU.confirmed[title:lower()] <= AU.CONFIRM_KEEP then how = "join"
  elseif sh and not sh.shared then how = "npc" end
  for _, k in ipairs(questKeys(id, title)) do AU.gotAt[k], AU.gotHow[k] = now(), how end
  if how then Core().log("info", "auto: got " .. tostring(title or id) .. " by " .. (AU.RESULT[how] or how)) end
  if sh and not sh.got then
    sh.got = true
    if sh.shared or AU.questGiverMode() == "squad" then AU.ack(id, title, how or "got") end
  end
  if #AU.takeQueue > 0 then AU.takeMoved = now(); stepIn(AU.STEP) end -- the next one (sooner when the list comes back)
end
--- Follower: take the leader's quests that did not arrive by share from the NPC window open here.
function AU.fallbackScan()
  if AU.isLeader() or AU.questGiverMode() ~= "squad" then return false end
  if AU.detailShown then return AU.onQuestDetail() end
  if not (AU.window.gossip or AU.window.greeting) or shift() then return false end
  if #AU.takeQueue > 0 then return AU.takeStep() end
  for _, q in ipairs(AU.availableQuests(AU.window.greeting and true or false)) do
    local sh = shareFor(q.id, q.title)
    if sh and not sh.got and not C().questInLog(q.id, q.title) and not AU.joinOnly(q.id or sh.id, q.title) and
      (not sh.shared or sameNpc(sh) or now() - sh.at >= AU.SHARE_WAIT) then
      if now() - sh.at < (sameNpc(sh) and AU.SHARE_WAIT or AU.FOLLOW_DELAY) then return AU.takeSoon(sh) end
      AU.selfPick = true
      AU.pickedQuest = { id = q.id, title = q.title, at = now() }
      local ok = q.pick()
      AU.selfPick = false
      if ok then Core().log("info", "auto: opens " .. tostring(q.title) .. " – the leader's share didn't reach you"); return true end
    end
  end
  return false
end
--- Leader: a follower took a quest from the NPC because the share did not reach it ("QM").
function AU.missedShare(id, title, name)
  if id and id <= 0 then id = nil end
  AU.shareAck(id, title, name, "npc")
  local t = (title and title ~= "" and title) or questTitle(id)
  local line = name .. " didn't get " .. t .. " and takes it from the quest giver."
  Core().print(line)
  Core().log("info", "auto: " .. line)
  AU.lastNotice = line
end
--- Diagnose of this mode.
function AU.handDiag()
  return { mode = AU.questGiverMode(), npcHand = AU.npcHand, wait = AU.waitText, inviteRefused = AU.inviteRefused,
    progressDone = AU.progressDone, saidHanded = AU.saidHanded, done = AU.npcDone, shares = AU.shareDiag(),
    take = #AU.takeQueue, pushTexts = AU.pushSeen, pushStrings = AU.pushPats and #AU.pushPats or 0 }
end

-- ------------------------------------------------------------------ 2b. accept
--- QUEST_DETAIL. A quest shared by a player: Shared quests, squad members in the party only. A quest giver's quest:
--- Quest givers (Leader and followers · Followers only · Off), at once – chain quests too. Never a quest already in
--- the log. An escort or event waits for the squad and starts on the leader's GO (2a).
function AU.onQuestDetail()
  local id = questId()
  AU.detailOpen = id
  AU.detailShown = true
  local player = AU.questFromPlayer()
  if player then
    if not AU.on("questShared") then return false end
    local m = AU.member(player, true)
    if not m then
      Core().log("info", "auto: quest " .. questTitle(id) .. " shared by " .. tostring(short(player)) .. " not accepted (not a squad member in your party)")
      return false
    end
    if inLog(id) then Core().log("info", "auto: quest " .. questTitle(id) .. " is already in your quest log"); return false end
    local title = rawTitle(id)
    if accept(id, " shared by " .. m.name) then return true end
    if m.leader then AU.ack(id, title, "shift") end
    return false
  end
  local prev = AU.chainPrev(id)
  if id and prev and not (AU.chainOffer and AU.chainOffer.id == id) then AU.chainOffer = { id = id, prev = prev, at = now() } end
  local source = C().escortSource(id)
  local remembered = AU.knownEscort(id)
  local escort = (source or remembered) and true or false
  local tag, tagName = C().questTag(id)
  AU.lastTag = { id = id, tag = tag, name = tagName, escort = escort, source = source, remembered = remembered } -- diag [AFKLAR]
  -- Leader takes, squad hands in first: the leader accepts once the squad has handed in, followers get the share (2c)
  if AU.questGiverMode() == "squad" then return AU.squadDetail(id) end
  -- an escort / event: tell the squad this window is open (even with Quest givers off or the quest in the log: that
  -- still counts as ready); the leader's GO accepts it (2a)
  if escort and id and id > 0 then return AU.escortOpen(id) end
  local mode = AU.questGiverMode()
  AU.handInsOver() -- a follower in another mode: the leader may still wait for its QD
  if mode == "off" then return false end
  if inLog(id) then Core().log("info", "auto: quest " .. questTitle(id) .. " is already in your quest log"); return false end
  if AU.isLeader() then
    if mode ~= "all" then return false end -- Followers only: the leader picks quests himself
    return accept(id)
  end
  if not (AU.on("questAny") or (id and AU.leaderQuests[id])) then
    -- maybe the leader's list was lost on the way: ask once (the answer accepts it while this window is open)
    local t = now()
    if id and t - (AU.asked[id] or -1e9) >= AU.ASK_EVERY then AU.asked[id] = t; AU.send("QQ", id) end
    Core().log("info", "auto: quest " .. questTitle(id) .. " not accepted yet – the leader does not have it (accepted when " ..
      "the leader takes it while this window is open)")
    return false
  end
  return accept(id)
end
--- QUEST_ACCEPT_CONFIRM: a squad member in the party started an escort / event, or a shared start (Shared quests).
function AU.onQuestConfirm(name, title)
  AU.confirmSeen = { title = title, from = short(name), at = now() } -- its quest id is learned on QUEST_ACCEPTED (2a')
  local m = AU.member(name, true)
  if m and type(title) == "string" and title ~= "" then -- an event: joined, never taken from the NPC
    AU.confirmed[title:lower()] = now()
    if #AU.takeQueue > 0 then AU.takeStep() end
  end
  if not AU.on("questShared") then return false end
  if not m then Core().log("info", "auto: the quest " .. tostring(short(name)) .. " started was not joined (not a squad member in your party)"); return false end
  if C().questInLog(nil, title) then Core().log("info", "auto: " .. tostring(title) .. " is already in your quest log"); return false end
  if skipShift("quest") then return false end
  return AU.offer("quest", m.name, { title = title })
end
--- Can the leader share quest id? (modern: C_QuestLog.IsPushableQuest; Classic: GetQuestLogPushable after the log row
--- is selected). Unknown = try.
local function pushable(id)
  local QL = G.C_QuestLog
  if id and QL and QL.IsPushableQuest then local ok, v = pcall(QL.IsPushableQuest, id); if ok and C().safe(v) ~= nil then return C().safe(v) == true end end
  if G.GetQuestLogPushable then local ok, v = pcall(G.GetQuestLogPushable); if ok and v ~= nil then return v == true or v == 1 end end
  return true
end

-- ------------------------------------------------------------------ 2d. the leader's shares, one at a time
-- (owner's log 14 Dec 2026, Tome of Twilight: pushed while Rup's own quest window was open, the game refused it as busy
-- and nobody tried again.) A queue: the next push as soon as everyone answered the last
-- one (PUSH_MIN, else PUSH_GAP), "QS" right before each; "QS" 2 at once when a push has to wait. What happened to it comes from
-- the game's ERR_QUEST_PUSH_* lines (CHAT_MSG_SYSTEM, UI_INFO_MESSAGE) and from the follower's "QG". A follower that was
-- busy, or got nothing, gets it pushed again, PUSH_TRIES in all; after that it is told to take it from the quest giver
-- ("QS" with shared 0 and its name). One log line per quest says who got it.
AU.PUSH_GAP = 1.2       -- seconds to the next push while a follower has not answered the last one
AU.PUSH_MIN = 0.2       -- ... and when all of them have (got it, or take it from their own window)
AU.PUSH_TRIES = 3
AU.PUSHABLE_RETRY, AU.PUSHABLE_TRIES = 0.1, 5 -- IsPushableQuest can say no right in QUEST_ACCEPTED: look again this often
AU.shares = {}        -- quest key -> {id, title, npc, tries, pushedAt, res = {name -> result}}
AU.shareList = {}     -- the same records, oldest first (the game's lines, diagnose)
AU.pushSeen = {}      -- diagnose: the last push lines of the game {text, kind}
-- what the log says per follower: share, npc or join = the way it came
AU.RESULT = { got = "share", npc = "npc", join = "join", has = "already had it", done = "has done it already",
  declined = "declined it", invalid = "can't take it", full = "quest log full", off = "Shared quests is off", shift = "Shift held",
  party = "not in the party", failed = "didn't get it", noanswer = "no answer", busy = "busy", none = "nothing arrived",
  taking = "taking it from the quest giver", joining = "waiting for the join", nojoin = "an escort, no join" }
local SOFT = { busy = true, none = true }                        -- may still change: shared again
local WAITS = { taking = true, joining = true }                  -- it gets it itself: no share needed
local HAVE = { got = true, has = true, npc = true, join = true, done = true } -- it needs no share any more
--- The game's push lines: {pattern, kind} from every ERR_QUEST_PUSH_* string of this client (read once).
--- [AFKLAR: which of them Forever shows, and in which event – diag.auto.escort.hand.pushTexts.]
local PUSH_KIND = { SUCCESS = "sent", ACCEPTED = "got", DECLINED = "declined", BUSY = "busy", LOG_FULL = "full", ONQUEST = "has",
  ALREADY_DONE = "done", NOT_IN_PARTY = "party" }
function AU.pushPatterns()
  if AU.pushPats then return AU.pushPats end
  local out = {}
  for k, v in pairs(G) do
    local what = type(k) == "string" and type(v) == "string" and k:match("^ERR_QUEST_PUSH_(.+)$")
    if what and not what:find("TO_RECIPIENT", 1, true) and v:find("%%%d*%$?s") then
      local p = v:gsub("%%%d*%$?s", "\1"):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("\1", "(.+)", 1):gsub("\1", ".+")
      out[#out + 1] = { "^" .. p .. "$", PUSH_KIND[(what:gsub("_S$", ""))] or "invalid" }
    end
  end
  table.sort(out, function(x, y) if #x[1] ~= #y[1] then return #x[1] > #y[1] end return x[1] < y[1] end) -- the most specific first
  AU.pushPats = out
  return out
end
local function shareRec(id, title)
  for _, k in ipairs(questKeys(id, title)) do if AU.shares[k] then return AU.shares[k] end end
  return nil
end
--- One log line when every squad member in the party has its result (or force: the rest did not answer).
local function shareLog(rec, force)
  if rec.logged or (rec.tries == 0 and not rec.noPush and not force) then return end -- its push still comes: one line after that
  local parts = {}
  for _, m in ipairs(partyMembers()) do
    local r = rec.res[m.name]
    if not force and (r == nil or SOFT[r] or WAITS[r]) then return end
    parts[#parts + 1] = m.name .. ": " .. (AU.RESULT[r or "noanswer"] or tostring(r))
  end
  rec.logged = true
  Core().log("info", "auto: quest " .. tostring(rec.title or rec.id) .. " (" .. rec.tries .. (rec.tries == 1 and " push" or " pushes") .. ") – " .. table.concat(parts, ", "))
end
--- Leader: what happened to a share on one follower. game = the game's own line, not the follower's answer.
function AU.shareResult(rec, name, r, game)
  local had = rec.res[name]
  if had and not SOFT[had] and not WAITS[had] and not (HAVE[r] and not HAVE[had]) and not (had == "has" and (r == "npc" or r == "join")) then
    return -- decided already
  end
  if game and WAITS[had] and not HAVE[r] and r ~= "full" then return end -- its own window is open: it takes it there
  rec.res[name] = r
  if WAITS[r] then return end
  if HAVE[r] then
    local l = ns.Relay and ns.Relay.logs and ns.Relay.logs[name]
    if rec.id and l and l.ids and r ~= "done" then l.ids[rec.id] = true end -- the quest check needs no new log for this
  elseif SOFT[r] and not rec.noPush then
    if rec.queued then return end
    if rec.tries < AU.PUSH_TRIES then
      Core().log("info", "auto: " .. tostring(rec.title or rec.id) .. " – " .. name .. ": " .. AU.RESULT[r] .. ", shared again in a moment")
      return AU.queuePush(rec)
    end
    rec.res[name] = "failed"
    if AU.questGiverMode() == "squad" then AU.send("QS", rec.id or 0, rec.title or "", 0, rec.npc or "", name) end
  elseif r == "full" then
    Core().print(name .. "'s quest log is full: it didn't get " .. (rec.title or questTitle(rec.id)) .. ".")
  end
  if rec.logged then -- it came after the quest's log line
    Core().log("info", "auto: quest " .. tostring(rec.title or rec.id) .. " (later) – " .. name .. ": " .. AU.RESULT[rec.res[name]])
  end
  shareLog(rec)
end
--- Pushed before, and nobody waits for another push (busy at first, but it takes it from its own window).
local function needless(rec)
  if rec.tries == 0 then return false end
  for _, r in pairs(rec.res) do if SOFT[r] then return false end end
  return true
end
--- "QG" from a follower (and "QM": it took the quest from the NPC).
function AU.shareAck(id, title, name, r)
  if id and id <= 0 then id = nil end
  if title == "" then title = nil end
  local rec = shareRec(id, title)
  if not rec or not AU.RESULT[r] then return end
  AU.shareResult(rec, name, r)
  if #AU.pushQueue > 0 then AU.pushNext() end -- the last answer: the next quest goes now
end
--- A system or info line of the game: the result of a push on a follower?
function AU.onPushText(text)
  local rec = AU.lastPushed
  text = C().safe(text)
  if type(text) ~= "string" or not rec or now() - rec.pushedAt > 30 then return false end
  for _, p in ipairs(AU.pushPatterns()) do
    local who = text:match(p[1])
    local m = who and AU.member(who, true)
    if m then
      local kind = p[2]
      table.insert(AU.pushSeen, { text = text, kind = kind })
      while #AU.pushSeen > 12 do table.remove(AU.pushSeen, 1) end
      if kind == "got" or kind == "declined" then -- may come late: the newest push still open for this follower
        rec = nil
        for _, x in ipairs(AU.shareList) do
          local had = x.res[m.name]
          if x.pushedAt and (had == nil or SOFT[had]) and (not rec or x.pushedAt >= rec.pushedAt) then rec = x end
        end
      end
      if rec and kind ~= "sent" then AU.shareResult(rec, m.name, kind, true) end
      return true
    end
  end
  return false
end
--- Select quest rec in the quest log (the game pushes the selected one). Returns ok and a function that selects the
--- quest the player had selected again.
local function selectQuest(rec)
  local QL = G.C_QuestLog
  local set, get, want
  if QL and QL.SetSelectedQuest and not rec.index then set, get, want = QL.SetSelectedQuest, QL.GetSelectedQuest, rec.id
  elseif G.SelectQuestLogEntry then set, get, want = G.SelectQuestLogEntry, G.GetQuestLogSelection, rec.index or rec.id end
  if not (set and want) then return false, function() end end
  local okG, old = pcall(get or function() return nil end)
  old = okG and tonumber(C().safe(old)) or nil
  return (pcall(set, want)), function() if old and old > 0 and old ~= want then pcall(set, old) end end
end
local function canPush(rec)
  local ok, undo = selectQuest(rec)
  local yes = ok and pushable(rec.id) or false
  undo()
  return yes
end
--- A later look: the quest must still be in the log (Classic's log rows move).
local function stillHere(rec)
  if not rec.index then return C().questInLog(rec.id, rec.title) end
  local q = AU.questHere(rec.id, rec.title)
  if q then rec.index = q.idx end
  return q ~= nil
end
local function tellShare(rec, shared) AU.send("QS", rec.id or 0, rec.title or "", shared and 1 or 0, rec.npc or "") end
--- The push has to wait: the followers with this NPC's window open start now.
local function tellEarly(rec)
  if rec.early or rec.tries > 0 or AU.questGiverMode() ~= "squad" then return end
  rec.early = true
  AU.send("QS", rec.id or 0, rec.title or "", 2, rec.npc or "")
end
--- Every squad member in the party has it, gets it itself, or can't have it: nobody's answer is missing.
local function answered(rec)
  for _, m in ipairs(partyMembers()) do local x = rec.res[m.name]; if x == nil or SOFT[x] then return false end end
  return true
end
local function unshared(rec, why)
  rec.noPush = true
  tellShare(rec, false)
  local after = G.C_Timer and G.C_Timer.After
  if after then after(AU.JOIN_WAIT + AU.SHARE_WAIT, function() shareLog(rec, true) end) end
  if AU.questGiverMode() == "squad" then
    AU.did("Took " .. (rec.title or questTitle(rec.id)) .. " – " .. why .. "; the squad takes it from the quest giver.")
  end
end
local function doPush(rec)
  rec.queued = nil
  if rec.waited and not stillHere(rec) then
    Core().log("info", "auto: " .. tostring(rec.title or rec.id) .. " is no longer in the quest log, not shared")
    return false
  end
  local squad = AU.questGiverMode() == "squad"
  if (squad or rec.tries == 0) and not (rec.early and answered(rec)) then tellShare(rec, true) end
  local ok, undo = selectQuest(rec)
  ok = ok and call(G.QuestLogPushQuest) or false
  undo()
  rec.tries, rec.pushedAt, rec.waited = rec.tries + 1, now(), true
  AU.lastPushed, AU.lastPushAt = rec, now()
  act()
  if rec.tries == 1 then
    if not ok then unshared(rec, "not shared"); return false end
    local shown = rec.title or questTitle(rec.id)
    AU.did(squad and ("Took " .. shown .. " and shared it with the party.") or ("Shared quest " .. shown .. " with the party."))
  end
  if answered(rec) then shareLog(rec) end -- everyone took it from its own window before the push
  local after, tries = G.C_Timer and G.C_Timer.After, rec.tries
  if after then after(AU.SHARE_WAIT + 3, function() if rec.tries == tries and not rec.queued then shareLog(rec, true) end end) end
  return ok
end
--- Seconds until the next push may go.
local function pushWait()
  local last = AU.lastPushed
  return ((last and answered(last)) and AU.PUSH_MIN or AU.PUSH_GAP) - (now() - (AU.lastPushAt or -1e9))
end
--- Push the next quest in the queue when its time has come; else a timer (the newest wins).
function AU.pushNext()
  local after = G.C_Timer and G.C_Timer.After
  while true do
    while AU.pushQueue[1] and needless(AU.pushQueue[1]) do
      local rec = table.remove(AU.pushQueue, 1)
      rec.queued = nil
      shareLog(rec)
    end
    if #AU.pushQueue == 0 then return end
    if after and pushWait() > 0.001 then break end
    doPush(table.remove(AU.pushQueue, 1))
  end
  AU.pushSerial = (AU.pushSerial or 0) + 1
  local serial = AU.pushSerial
  after(math.max(pushWait(), 0.05), function()
    if AU.pushSerial ~= serial then return end
    local ok, err = pcall(AU.pushNext)
    if not ok then Core().log("error", "auto: share: " .. tostring(err)) end
  end)
end
function AU.queuePush(rec)
  if rec.queued then return end
  rec.queued = true
  AU.pushQueue[#AU.pushQueue + 1] = rec
  if #AU.pushQueue > 1 then rec.waited = true end
  AU.pushNext()
  if rec.queued then rec.waited = true; tellEarly(rec) end
end
function AU.shareDiag()
  local out = {}
  for _, r in ipairs(AU.shareList) do out[#out + 1] = { id = r.id, title = r.title, tries = r.tries, res = r.res } end
  return out
end
--- QUEST_ACCEPTED (retail = questID, Classic = questLogIndex, questID). Leader: share it (Share quests, the queue above);
--- when it really can't be shared the followers are told at once. Follower: a share it waited for arrived.
function AU.onQuestAccepted(a, b)
  local id = tonumber(b or a)
  local title = C().questTitleFor(id, b and a or nil) or (AU.acceptTitle and now() - AU.acceptTitle.at <= 5 and AU.acceptTitle.title) or nil
  if not AU.isLeader() then AU.gotQuest(id, title); return end
  act()
  AU.sendQuestList(); AU.leaderStarted(id)
  local rec = { id = (id and id > 0) and id or nil, title = title, index = b and tonumber(a) or nil, npc = AU.window.npc, tries = 0, res = {} }
  for _, k in ipairs(questKeys(rec.id, title)) do AU.shares[k] = rec end
  AU.shareList[#AU.shareList + 1] = rec
  while #AU.shareList > 12 do table.remove(AU.shareList, 1) end
  if not AU.on("share") or not C().inParty() or skipShift("share") then return unshared(rec, "not shared") end
  if canPush(rec) then return AU.queuePush(rec) end
  local after = G.C_Timer and G.C_Timer.After
  local function again(try)
    rec.waited = true
    if not stillHere(rec) then return end
    if canPush(rec) then return AU.queuePush(rec) end
    if after and try < AU.PUSHABLE_TRIES then
      after(AU.PUSHABLE_RETRY, function()
        local ok, err = pcall(again, try + 1)
        if not ok then Core().log("error", "auto: share: " .. tostring(err)) end
      end)
      return
    end
    return unshared(rec, "it can't be shared")
  end
  tellEarly(rec)
  return again(0)
end
--- QUEST_PROGRESS: CompleteQuest once per open window (it fired 5 times on Rap at Dunston Willis, 14 Dec 2026, and
--- each one said "Handed in 0"). The "Handed in" line comes from QUEST_TURNED_IN, one per quest.
AU.progressDone = nil -- {key, at}
function AU.onQuestProgress()
  AU.noteNpc()
  AU.detailSerial, AU.detailShown, AU.detailOpen, AU.progressOpen = AU.detailSerial + 1, nil, nil, true
  local id = questId()
  local title = rawTitle(id)
  if title then AU.handing = { id = id, title = title, at = now() } end
  if not AU.on("turnin") or skipShift("turn in") then return end
  local key = AU.questKey(id, title) or "?"
  local P = AU.progressDone
  if P and P.key == key then return end
  if not (G.IsQuestCompletable and G.IsQuestCompletable()) then
    for _, k in ipairs(questKeys(id, title)) do AU.notComplete[k] = now() end
    AU.progressOpen, AU.picked.quests = nil, true -- nothing to hand in
    AU.handInsOver()
    return
  end
  AU.progressDone = { key = key, at = now() }
  if call(G.CompleteQuest) then Core().log("info", "auto: completing " .. questTitle(id)) end
end
--- QUEST_TURNED_IN (the real id): one "Handed in X." line per quest, and the squad is told (QT).
function AU.onTurnedIn(id)
  id = tonumber(id)
  if id and id <= 0 then id = nil end
  if id then AU.turnedInAt[id] = now() end
  local h = AU.handing
  local title = (h and now() - h.at <= 10 and (not h.id or not id or h.id == id) and h.title) or (id and C().questTitleFor(id)) or nil
  AU.noteTurnIn(id, title)
  local key = AU.questKey(id, title) or "?"
  local S = AU.saidHanded
  if S and now() - S.at <= AU.CHAIN_WINDOW and (S.key == key or (title and S.title == title) or (id and S.id == id)) then return end
  AU.saidHanded = { key = key, id = id, title = title, at = now() }
  AU.did("Handed in " .. (title or questTitle(id)) .. ".")
end
--- The reward to take: 1 when there is no choice; else by rule (leader's choice / best vendor value / ask = nil).
function AU.rewardIndex()
  local n = (G.GetNumQuestChoices and G.GetNumQuestChoices()) or 0
  if n <= 1 then return 1 end
  local rule = AU.rewardRule()
  if rule == "leader" then
    local id = questId()
    for _, k in ipairs(questKeys(id, rawTitle(id))) do if AU.leaderReward[k] then return AU.leaderReward[k] end end
    return nil
  end
  if rule == "value" then
    local best, bi = -1, nil
    for i = 1, n do
      local link = G.GetQuestItemLink and G.GetQuestItemLink("choice", i)
      local price = link and G.GetItemInfo and select(11, G.GetItemInfo(link)) or 0
      if (price or 0) > best then best, bi = price or 0, i end
    end
    return bi
  end
  return nil
end
AU.completeOpen = false
function AU.chooseReward()
  if not (AU.completeOpen and AU.on("turnin")) then return end
  if skipShift("reward") then return end
  local i = AU.rewardIndex()
  if i and call(G.GetQuestReward, i) then
    AU.completeOpen = false
    AU.noteTurnIn(AU.completeId, AU.completeTitle) -- also from the GetQuestReward hook and QUEST_TURNED_IN (sent once)
    -- log only: the one chat line is "Handed in X." (QUEST_TURNED_IN)
    Core().log("info", "auto: took reward " .. i .. " for " .. tostring(AU.completeTitle or questTitle(AU.completeId)))
  end
end
function AU.onQuestComplete()
  AU.noteNpc()
  AU.detailSerial, AU.detailShown, AU.detailOpen, AU.progressOpen = AU.detailSerial + 1, nil, nil, nil
  AU.completeId = questId()
  AU.completeTitle = rawTitle(AU.completeId) or (AU.handing and now() - AU.handing.at <= 10 and AU.handing.title) or nil
  if AU.completeTitle then AU.handing = { id = AU.completeId, title = AU.completeTitle, at = now() } end
  AU.completeOpen = true; AU.chooseReward()
end
--- The reward was clicked (hooked on GetQuestReward): the leader tells the followers which one ("QR|id|i|title"); every
--- character notes the turn-in (before the NPC offers the next quest of a chain).
function AU.leaderPicked(i)
  local id = AU.completeId or questId()
  local title = AU.completeTitle or rawTitle(id)
  if AU.isLeader() and i then AU.send("QR", id or 0, i, title or "") end
  AU.noteTurnIn(id, title)
end
--- The quest the quest log is about to abandon: id (0 when unknown), name ("" when unknown) and where the id came
--- from: "abandon" (the client's abandon quest – reliable) or "selection" (the selected row; after an abandon it may
--- already be another quest).
local function abandonInfo()
  local QL = G.C_QuestLog
  local id = QL and QL.GetAbandonQuest and C().safe(QL.GetAbandonQuest()) or nil
  local name = G.GetAbandonQuestName and C().safe(G.GetAbandonQuestName()) or nil
  id = tonumber(id) or 0
  local src = id > 0 and "abandon" or "selection"
  -- Forever: GetAbandonQuest can be 0; the selected quest, while it is still in the log (before the abandon)
  if id == 0 and QL and QL.GetSelectedQuest and QL.GetLogIndexForQuestID then
    local ok, sel = pcall(QL.GetSelectedQuest)
    sel = (ok and tonumber(C().safe(sel))) or 0
    if sel > 0 and QL.GetLogIndexForQuestID(sel) then id = sel end
  end
  if id == 0 and G.GetQuestLogSelection and G.GetQuestLogTitle then -- Era: the selected quest log row
    local idx = G.GetQuestLogSelection()
    if idx and idx > 0 then
      local title, _, _, header, _, _, _, qid = G.GetQuestLogTitle(idx)
      if not header then
        id = tonumber(C().safe(qid)) or 0
        if not name or name == "" then name = C().safe(title) end
      end
    end
  end
  if id > 0 and (not name or name == "") and QL and QL.GetTitleForQuestID then name = C().safe(QL.GetTitleForQuestID(id)) end
  return id, tostring(name or ""), src
end
AU.abandonHooks = {}    -- which abandon functions were hooked (diagnose)
AU.pendingAbandon = nil -- {id, name} captured on SetAbandonQuest: after AbandonQuest the client may have forgotten it
--- Leader: the quest log asks to abandon a quest (hooked on SetAbandonQuest).
function AU.leaderSetAbandon()
  if not AU.isLeader() then return end
  AU.rememberTitles()
  local id, name = abandonInfo()
  if id > 0 or name ~= "" then AU.pendingAbandon = { id = id, name = name, at = now() } end
end
AU.PENDING_ABANDON_TTL = 120 -- a captured quest older than this belongs to an abandon that was cancelled
--- Leader abandoned a quest (hooked on C_QuestLog.AbandonQuest and AbandonQuest): tell the followers, once.
--- (owner, 18 Dec: The Karnitol Shipwreck stayed on both followers and nobody logged why.) The quest the client still
--- names wins over the captured one; a captured one is used only while fresh (a cancelled Abandon left an old one).
function AU.leaderAbandoned()
  if not AU.isLeader() then return end
  local p = AU.pendingAbandon
  AU.pendingAbandon = nil
  if p and now() - (p.at or 0) > AU.PENDING_ABANDON_TTL then p = nil end
  -- still in the leader's log = not what was abandoned now (an Abandon cancelled earlier): never send it
  if p and AU.questHere(p.id, p.name) then p = nil end
  local id, name, src = abandonInfo()
  -- the captured quest, unless the client's own abandon quest says another one (that capture was cancelled)
  if p and not (src == "abandon" and id > 0 and id ~= p.id) then
    if id ~= p.id then name = "" end
    id = p.id
    if name == "" then name = p.name end
  end
  if id > 0 and name == "" then name = AU.titleSeen[id] or "" end -- gone from the log already: the remembered title
  if id == 0 and name == "" then
    Core().log("info", "auto: you abandoned a quest, but the game did not say which – the quest log check tells the squad")
    return
  end
  local key = id > 0 and tostring(id) or name
  local last = AU.lastAbandonSent
  if last and last.key == key and now() - last.at < 2 then return end -- both hooks fired for one abandon
  AU.lastAbandonSent = { key = key, id = id, at = now() }
  AU.send("QA", id, name)
  Core().log("info", "auto: you abandoned " .. (name ~= "" and name or ("quest " .. id)) .. (id > 0 and (" (" .. id .. ")") or "") .. " – told the squad")
end
--- Safety net (owner, 18 Dec: The Karnitol Shipwreck): a quest leaves the leader's log (QUEST_REMOVED) and neither
--- abandon hook told the squad. A second later: not handed in (no QUEST_TURNED_IN for it, not flagged completed) and no
--- QA for it just now = an abandon the hooks missed – send it then, with the title remembered from the quest log.
AU.turnedInAt = {}  -- quest id -> when QUEST_TURNED_IN fired here
AU.titleSeen = {}   -- quest id -> title, from the quest log while the quest was in it
AU.REMOVED_WAIT = 1
function AU.rememberTitles()
  local QL = G.C_QuestLog
  if not (QL and QL.GetNumQuestLogEntries and QL.GetInfo) then return end
  local ok, n = pcall(QL.GetNumQuestLogEntries)
  for i = 1, (ok and tonumber(n) or 0) do
    local okI, info = pcall(QL.GetInfo, i)
    if okI and type(info) == "table" and not info.isHeader and tonumber(info.questID) and C().safe(info.title) then
      AU.titleSeen[tonumber(info.questID)] = C().safe(info.title)
    end
  end
end
function AU.onQuestRemoved(id)
  id = tonumber(C().safe(id))
  if not id or id <= 0 or not AU.isLeader() then return end
  local function check()
    if not AU.isLeader() then return end
    local tin = AU.turnedInAt[id]
    if tin and now() - tin < 10 then return end
    local QL = G.C_QuestLog
    if QL and QL.IsQuestFlaggedCompleted then
      local ok, done = pcall(QL.IsQuestFlaggedCompleted, id)
      if ok and C().safe(done) then return end
    end
    if QL and QL.GetLogIndexForQuestID and QL.GetLogIndexForQuestID(id) then return end -- back in the log
    local last = AU.lastAbandonSent
    if last and last.id == id and now() - last.at < 10 then return end
    local name = AU.titleSeen[id] or (QL and QL.GetTitleForQuestID and C().safe(QL.GetTitleForQuestID(id))) or ""
    AU.lastAbandonSent = { key = tostring(id), id = id, at = now() }
    AU.send("QA", id, name)
    Core().log("info", "auto: " .. (name ~= "" and name or ("quest " .. id)) .. " (" .. id .. ") left your quest log without a hand-in – told the squad it was abandoned")
  end
  if G.C_Timer and G.C_Timer.After then G.C_Timer.After(AU.REMOVED_WAIT, function() pcall(check) end) else check() end
end
--- Does the quest have objectives? false only when the game says it has none (a talk-to quest like "Greatfather Winter
--- is Here!" counts as complete from the moment it is taken: nothing to lose, so Abandon together may drop it); nil = unknown.
local function hasObjectives(qid, idx)
  local QL = G.C_QuestLog
  if qid and QL and QL.GetQuestObjectives then
    local ok, list = pcall(QL.GetQuestObjectives, qid)
    if ok and type(list) == "table" then return #list > 0 end
  end
  if idx and G.GetNumQuestLeaderBoards then
    local ok, n = pcall(G.GetNumQuestLeaderBoards, idx)
    if ok and tonumber(n) then return n > 0 end
  end
  return nil
end
--- This character's copy of a quest: {id, idx, title, complete, modern}, or nil when it is not in the quest log.
--- complete = finished objectives (progress to keep); a quest without objectives never counts as complete here.
function AU.questHere(id, name)
  local QL = G.C_QuestLog
  local function modern(qid, idx, title)
    if not title or title == "" then title = QL.GetTitleForQuestID and C().safe(QL.GetTitleForQuestID(qid)) or nil end
    if not title or title == "" then title = (name and name ~= "") and name or ("quest " .. qid) end
    local done = (QL.IsComplete and QL.IsComplete(qid)) and true or false
    if done and hasObjectives(qid, nil) == false then done = false end
    return { id = qid, idx = idx, title = tostring(title), complete = done, modern = true }
  end
  if QL and QL.GetLogIndexForQuestID then
    if id and id > 0 then
      local idx = QL.GetLogIndexForQuestID(id)
      if idx then return modern(id, idx) end
    end
    -- by title (the leader's id was 0, or this copy has another id): C_QuestLog.GetInfo rows
    if name and name ~= "" and QL.GetNumQuestLogEntries and QL.GetInfo then
      local ok, n = pcall(QL.GetNumQuestLogEntries)
      for i = 1, (ok and tonumber(n) or 0) do
        local okI, info = pcall(QL.GetInfo, i)
        if okI and type(info) == "table" and not info.isHeader and C().safe(info.title) == name and tonumber(info.questID) then
          return modern(info.questID, i, name)
        end
      end
    end
    return nil
  elseif G.GetNumQuestLogEntries and G.GetQuestLogTitle then
    for i = 1, (G.GetNumQuestLogEntries() or 0) do
      local title, _, _, header, _, complete, _, qid = G.GetQuestLogTitle(i)
      if not header and ((id and id > 0 and qid == id) or (name and name ~= "" and title == name)) then
        return { id = qid, idx = i, title = tostring(title), complete = complete == 1 and hasObjectives(qid, i) ~= false }
      end
    end
  end
  return nil
end
--- Abandon quest q (from questHere) on this character; why goes into the log line.
local function dropQuest(q, why)
  local QL = G.C_QuestLog
  if q.modern then
    if pcall(QL.SetSelectedQuest, q.id) and call(QL.SetAbandonQuest) and call(QL.AbandonQuest) then
      AU.did("Abandoned " .. q.title .. " " .. why .. ".")
      return true
    end
    Core().log("warn", "auto: could not abandon " .. q.title .. " " .. why)
  elseif pcall(G.SelectQuestLogEntry, q.idx) and call(G.SetAbandonQuest) and call(G.AbandonQuest) then
    AU.did("Abandoned " .. q.title .. " " .. why .. ".")
    return true
  end
  return false
end
AU.abandonAsks = {} -- queued questions: {id, name, leader}
--- Follower: the leader abandoned a quest ("QA" from the squad leader in the party). Never a completed quest.
function AU.abandonHere(id, name, leader)
  name = name or ""
  local mode = AU.abandonMode()
  if mode == "never" then
    Core().log("info", "auto: the leader abandoned " .. (name ~= "" and name or tostring(id)) .. ", kept here (Abandon together: Never)")
    return
  end
  if skipShift("abandon") then return end
  local q = AU.questHere(id, name)
  local what = (name ~= "" and name or ("quest " .. tostring(id)))
  if not q then Core().log("info", "auto: the leader abandoned " .. what .. " – not in your quest log"); return end
  if q.complete then Core().log("info", "auto: the leader abandoned " .. what .. " – kept here, it is complete"); return end
  if mode == "auto" then dropQuest(q, "with the leader") return end
  for _, x in ipairs(AU.abandonAsks) do if x.id == id and x.name == name then return end end
  AU.abandonAsks[#AU.abandonAsks + 1] = { id = id, name = name, leader = C().baseName(leader) or "The leader" }
  AU.nextAbandonAsk()
end
local function fighting() return G.InCombatLockdown and G.InCombatLockdown() and true or false end
--- Show the next queued abandon question: out of combat, one at a time (waits while another WoWBoxer question is open).
function AU.nextAbandonAsk()
  local a = AU.abandonAsks[1]
  local UI = ns.UI
  if not (a and UI and UI.Popup) then return end
  if fighting() or (UI.popup and UI.popup:IsShown()) then
    if not AU.abandonWait and G.C_Timer and G.C_Timer.After then
      AU.abandonWait = true
      G.C_Timer.After(3, function() AU.abandonWait = nil; AU.nextAbandonAsk() end)
    end
    return
  end
  table.remove(AU.abandonAsks, 1)
  local q = AU.questHere(a.id, a.name)
  if not q or q.complete then return AU.nextAbandonAsk() end -- gone or finished meanwhile
  UI.Popup(a.leader .. " abandoned " .. q.title .. ". Abandon it here too?", {
    { "Abandon", function()
        local x = AU.questHere(a.id, a.name)
        if x and not x.complete then dropQuest(x, "(you clicked Abandon)") end
        AU.nextAbandonAsk()
      end, "Abandons the quest on this character." },
    { "Keep it", function() Core().log("info", "auto: kept " .. q.title .. " (Abandon together: you clicked Keep it)"); AU.nextAbandonAsk() end,
      "Keeps the quest on this character." } })
end

-- ------------------------------------------------------------------ 3. dialog sync (gossip, quest lists, flights)
AU.NEVER = { "logout", "log out", "quit", "delete", "destroy", "unlearn", "reset my talents", "reset talents", "abandon" }
local function dangerous(text)
  local t = tostring(text or ""):lower()
  for _, w in ipairs(AU.NEVER) do if t:find(w, 1, true) then return true end end
  return false
end
AU.window = {} -- what NPC window is open here: {gossip = npc name, taxi = true, quest = npc name}
local function npcName() return (G.UnitName and C().safe(G.UnitName("npc"))) or nil end
--- Gossip option texts here (Classic: GetGossipOptions pairs; modern: C_GossipInfo.GetOptions).
function AU.gossipOptions()
  local out = {}
  local GI = G.C_GossipInfo
  if GI and GI.GetOptions then
    local ok, list = pcall(GI.GetOptions)
    for _, o in ipairs(ok and list or {}) do out[#out + 1] = { text = o.name, id = o.gossipOptionID, icon = o.icon, icon2 = o.overrideIconID, index = o.orderIndex } end
  elseif G.GetGossipOptions then
    local r = { G.GetGossipOptions() }
    for i = 1, #r, 2 do out[#out + 1] = { text = r[i], id = (i + 1) / 2, type = r[i + 1] } end
  end
  return out
end
local function choiceCount()
  local GI = G.C_GossipInfo
  local n = #AU.gossipOptions()
  if GI and GI.GetNumAvailableQuests then n = n + (GI.GetNumAvailableQuests() or 0) + (GI.GetNumActiveQuests() or 0)
  elseif G.GetNumGossipAvailableQuests then n = n + (G.GetNumGossipAvailableQuests() or 0) + (G.GetNumGossipActiveQuests() or 0) end
  return n
end
--- Leader picked something in a dialog: send it (kind g = gossip option, a / c = available / active quest, t = flight).
function AU.leaderChose(kind, index, text)
  if AU.selfPick or not (AU.isLeader() and C().inParty()) then return end
  if kind ~= "t" and choiceCount() <= 1 then return end -- single-option dialogs (vendors, trainers): nothing to sync
  if dangerous(text) then Core().log("info", "auto: dialog choice not synced (never: " .. tostring(text) .. ")"); return end
  AU.send("D", kind == "t" and "taxi" or (npcName() or ""), kind, index or 0, text or "")
end
--- A follower with the same window open picks the same; anything else is ignored.
function AU.applyDialog(npc, kind, index, text, from)
  if not AU.on("dialog") or AU.isLeader() or dangerous(text) or skipShift("dialog") then return false end
  local GI = G.C_GossipInfo
  if kind == "t" then
    if not AU.window.taxi or not G.NumTaxiNodes then return false end
    if AU.flown and AU.flown.dest == text and now() - AU.flown.at < 5 then return false end -- the FL message just before took it
    for i = 1, G.NumTaxiNodes() do
      if G.TaxiNodeName(i) == text then
        local cost = G.TaxiNodeCost and G.TaxiNodeCost(i) or 0
        if cost > AU.TAXI_LIMIT then Core().log("info", "auto: flight not synced (costs " .. cost .. ")"); return false end
        AU.applying = true
        local okT = call(G.TakeTaxiNode, i)
        AU.applying = false
        if okT then
          if AU.lastFlight and AU.lastFlight.dest == text then AU.lastFlight = nil end -- flown now: used up
          AU.did("Took the flight to " .. text .. " like " .. from.name .. "."); return true
        end
      end
    end
    return false
  end
  if not (AU.window.gossip and AU.window.gossip == npc) then return false end -- not the same NPC window here
  if kind == "g" then
    for _, o in ipairs(AU.gossipOptions()) do
      if o.text == text then
        local ok = GI and GI.SelectOption and pcall(GI.SelectOption, o.id) or call(G.SelectGossipOption, o.id)
        if ok then AU.did("Picked \"" .. text .. "\" like " .. from.name .. "."); return true end
      end
    end
  elseif kind == "a" or kind == "c" then
    local ok
    if GI and GI.SelectAvailableQuest then ok = pcall(kind == "a" and GI.SelectAvailableQuest or GI.SelectActiveQuest, index)
    else ok = call(kind == "a" and G.SelectGossipAvailableQuest or G.SelectGossipActiveQuest, index) end
    if ok then AU.did("Picked the quest " .. tostring(text) .. " like " .. from.name .. "."); return true end
  end
  return false
end

-- ------------------------------------------------------------------ 3a. fly where the leader flew (option flyLeader)
-- The leader takes a flight: "FL|destination|start|time" (data only). A follower remembers the last one; when it opens
-- a flight master with its own interact key (TAXIMAP_OPENED), it takes that destination once: less than FLY_FRESH
-- seconds old, in its own list and reachable, at most TAXI_LIMIT, never in combat, Shift skips. Then it is used up.
-- When its flight master (gossip or map) is open already as the message arrives, it does the same at once (owner,
-- 22 Dec 2026). The same-window sync above (D|taxi) then finds AU.flown and does nothing. [AFKLAR: TakeTaxiNode without a key press on Forever – until
-- the owner's test shows "Took the flight" in the log; the probe is diag.auto.api.TakeTaxiNode.]
AU.FLY_FRESH = 600
AU.lastFlight = nil -- {dest, start, sent, at, from}
AU.flown = nil      -- the last flight taken here {dest, at}
--- Leader (TakeTaxiNode hook): tell the followers where it flies.
function AU.leaderFlew(i)
  if not (AU.isLeader() and C().inParty()) then return false end
  local dest = G.TaxiNodeName and C().safe(G.TaxiNodeName(i))
  if type(dest) ~= "string" or dest == "" then return false end
  local start = ""
  if G.NumTaxiNodes and G.TaxiNodeGetType then
    for j = 1, (G.NumTaxiNodes() or 0) do if G.TaxiNodeGetType(j) == "CURRENT" then start = C().safe(G.TaxiNodeName(j)) or "" end end
  end
  local t = (G.GetServerTime and G.GetServerTime()) or (G.time and G.time()) or 0
  Core().log("info", "auto: leader flies to " .. dest .. " (sent to the followers)")
  return AU.send("FL", dest, start, math.floor(t))
end
--- Follower: the leader took a flight.
function AU.leaderFlewTo(dest, start, sent, from)
  if AU.isLeader() or type(dest) ~= "string" or dest == "" then return end
  AU.lastFlight = { dest = dest, start = start, sent = sent, at = now(), from = from.name }
  Core().log("info", "auto: " .. from.name .. " flew to " .. dest .. " (from " .. tostring(start) .. "); here: " .. AU.flyWindow())
  -- the flight master is open here already: no GOSSIP_SHOW / TAXIMAP_OPENED comes any more, so go on from here
  AU.flyNow()
end
-- Every step says in the log what it did or why not (owner, 22 Dec 2026: "they only fly after the map is opened").
local function flyLog(text) AU.flyLast = text; Core().log("info", "auto: fly where the leader flew – " .. text) end
local function onScreen(name) local w = G[name]; return type(w) == "table" and w.IsShown and w:IsShown() and true or false end
--- Which flight master window is open here: "map", "gossip" or "no window". The window itself counts too: the game may
--- send GOSSIP_CLOSED for the old dialog after GOSSIP_SHOW of the new one, and a map without nodes is no map.
function AU.flyWindow()
  if (AU.window.taxi or onScreen("TaxiFrame") or onScreen("FlightMapFrame")) and ((G.NumTaxiNodes and G.NumTaxiNodes()) or 0) > 0 then return "map" end
  if AU.window.gossipOpen or onScreen("GossipFrame") then return "gossip" end
  return "no window"
end
--- Follower: go on from the window that is open now (the leader's message came, or combat ended).
function AU.flyNow()
  local w = AU.flyWindow()
  if w == "map" then return AU.flyLikeLeader() elseif w == "gossip" then return AU.flyGossip() end
  return false
end
AU.TAXI_ICON = 132057 -- Interface\GossipFrame\TaxiGossipIcon (modern gossip options carry the icon file id)
--- The flight master's "Show me where I can fly" option here, or nil (Classic: type "taxi"; modern: the taxi icon).
function AU.taxiOption()
  for _, o in ipairs(AU.gossipOptions()) do
    local t = type(o.text) == "string" and o.text:lower() or ""
    if o.type == "taxi" or o.icon == AU.TAXI_ICON or o.icon2 == AU.TAXI_ICON or t:find("where i can fly", 1, true) then return o end
  end
  return nil
end
--- Why no flight may be taken now, or nil. A flight that can never be used again is forgotten.
local function flyBlocked(F)
  if now() - F.at > AU.FLY_FRESH then AU.lastFlight = nil; return F.dest .. " is older than 10 minutes" end
  if not AU.member(F.from, true) then AU.lastFlight = nil; return F.from .. " is not in your party" end
  if inFight() then return "not in combat" end
  if shift() then return "skipped (Shift held)" end
  return nil
end
--- Pick a gossip option: by its ID, or by its place in the list (Blizzard's own button does that; the ID may be nil).
local function pickOption(o, byIndex)
  local GI = G.C_GossipInfo
  if not (GI and GI.GetOptions) then return call(G.SelectGossipOption, o.id), "option " .. tostring(o.id) end
  if o.id and not byIndex and GI.SelectOption then
    local ok, err = pcall(GI.SelectOption, o.id)
    if ok then return true, "ID " .. tostring(o.id) end
    flyLog("SelectOption failed: " .. tostring(err))
  end
  if o.index and GI.SelectOptionByIndex then
    local ok, err = pcall(GI.SelectOptionByIndex, o.index)
    return ok, ok and ("place " .. tostring(o.index)) or tostring(err)
  end
  return false, "no option ID or place"
end
AU.FLY_CHECK = 1 -- seconds until WoWBoxer looks whether the map opened / the flight started
--- Follower, GOSSIP_SHOW at a flight master with a fresh leader flight: open the flight map at once (owner 30 Nov
--- 2026: no extra click), so TAXIMAP_OPENED below takes the flight. Nothing happens without a fresh flight to follow.
--- The map did not open: one more try by the option's place in the list, never after the game blocked the call.
function AU.flyGossip(again)
  if AU.isLeader() then return false end
  local F, o = AU.lastFlight, AU.taxiOption()
  if not AU.on("flyLeader") then if F and o then flyLog("the option is off here") end return false end
  if not F then if o then flyLog("flight master open, the leader has not flown yet") end return false end
  local why = flyBlocked(F)
  if why then if o then flyLog("flight option not picked: " .. why) end return false end
  if not o then
    if not F.noOption then -- once per flight: any other NPC on the way lands here too
      F.noOption = true
      local seen = {}
      for _, x in ipairs(AU.gossipOptions()) do seen[#seen + 1] = tostring(x.text) .. " [" .. tostring(x.icon or x.type) .. "]" end
      flyLog("no flight option at " .. tostring(npcName()) .. ": " .. (#seen > 0 and table.concat(seen, ", ") or "no options"))
    end
    return false
  end
  AU.last, AU.flyStop = "picked the flight option", nil
  flyLog("picking the flight option for " .. F.dest .. (again and " (second try)" or ""))
  local ok, how = pickOption(o, again)
  if not ok then flyLog("flight option not picked: " .. tostring(how)); return false end
  flyLog("picked the flight option by " .. how)
  local after = G.C_Timer and G.C_Timer.After
  if after then
    after(AU.FLY_CHECK, function()
      if AU.lastFlight ~= F then return end -- flown, or a newer flight
      local w = AU.flyWindow()
      if w == "map" then AU.flyLikeLeader(); return end
      flyLog("the map did not open (" .. (AU.flyStop and ("the game blocked " .. AU.flyStop) or w) .. ")")
      if w == "gossip" and not again and not AU.flyStop then AU.flyGossip(true) end
    end)
  end
  return true
end
--- Follower, TAXIMAP_OPENED: fly to the leader's last destination. True = took the flight.
function AU.flyLikeLeader()
  if AU.isLeader() then return false end
  local F = AU.lastFlight
  if not F then return false end
  if not AU.on("flyLeader") then flyLog("the option is off here"); return false end
  local why = flyBlocked(F)
  if why then flyLog(why); return false end
  local count = (G.NumTaxiNodes and G.NumTaxiNodes()) or 0
  if count == 0 then flyLog("map open without flight points yet"); return false end
  AU.lastFlight = nil -- used up from here on
  local idx
  for i = 1, count do if G.TaxiNodeName(i) == F.dest then idx = i end end
  local kind = idx and G.TaxiNodeGetType and G.TaxiNodeGetType(idx) or (idx and "REACHABLE") or "NONE"
  if kind == "CURRENT" then flyLog("you are at " .. F.dest .. " already"); return false end
  if kind ~= "REACHABLE" then
    Core().print("You don't know the flight path to " .. F.dest .. ".")
    flyLog(F.dest .. " not known or not reachable here (" .. tostring(kind) .. ", " .. count .. " points)")
    return false
  end
  local cost = G.TaxiNodeCost and G.TaxiNodeCost(idx) or 0
  if cost > AU.TAXI_LIMIT then flyLog(F.dest .. " costs " .. cost .. " copper (more than the limit)"); return false end
  AU.last, AU.flyStop = "TakeTaxiNode", nil
  flyLog("map open, " .. F.dest .. " known (point " .. idx .. " of " .. count .. "), calling TakeTaxiNode")
  AU.applying = true
  local ok, err = call(G.TakeTaxiNode, idx)
  AU.applying = false
  if not ok then flyLog("TakeTaxiNode failed: " .. tostring(err)); return false end
  AU.flown = { dest = F.dest, at = now() }
  flyLog("took the flight to " .. F.dest); AU.did("Took the flight to " .. F.dest .. " like " .. F.from .. ".")
  if G.C_Timer and G.C_Timer.After and G.UnitOnTaxi then
    G.C_Timer.After(AU.FLY_CHECK * 3, function()
      if C().safe(G.UnitOnTaxi("player")) then flyLog("in the air"); return end
      flyLog("not in the air 3 seconds later" .. (AU.flyStop and (" (the game blocked " .. AU.flyStop .. ")") or ""))
    end)
  end
  return true
end

-- ------------------------------------------------------------------ 3b. leader: take every quest a quest giver offers
-- The leader opened the NPC (own key press). WoWBoxer opens the first quest not tried yet in this NPC window;
-- QUEST_DETAIL then accepts it. When the NPC shows its list again, the next one follows. [AFKLAR: whether Forever
-- returns to the list after an accept, or the leader talks to the NPC again for the next quest.]
AU.picked = { npc = nil, at = 0, tried = {} }
AU.PICK_MAX = 12
--- .left = finished quests still to hand in here (from the NPC's last list); .handed = handed in since the last QD.
local function pickSession()
  local npc, t = npcName(), now()
  local P = AU.picked
  if P.npc ~= npc or t - P.at > 120 then P = { npc = npc, tried = {}, n = 0 }; AU.picked = P end
  P.handTried = P.handTried or {}
  P.at = t
  return P
end
AU.pickSession = pickSession
--- Available quests here: {{key, title, pick = function}} – modern gossip, Classic gossip or a quest greeting.
function AU.availableQuests(greeting)
  local out, GI = {}, G.C_GossipInfo
  if greeting then
    local n = G.GetNumAvailableQuests and C().safe(G.GetNumAvailableQuests()) or 0
    for i = 1, (tonumber(n) or 0) do
      local title = G.GetAvailableTitle and C().safe(G.GetAvailableTitle(i)) or ("#" .. i)
      out[#out + 1] = { key = "g:" .. tostring(title), title = title, pick = function() return call(G.SelectAvailableQuest, i) end }
    end
  elseif GI and GI.GetAvailableQuests and GI.SelectAvailableQuest then
    local ok, list = pcall(GI.GetAvailableQuests)
    for _, q in ipairs(ok and type(list) == "table" and list or {}) do
      local id = C().safe(q.questID)
      if id then out[#out + 1] = { key = "q:" .. tostring(id), id = tonumber(id), title = C().safe(q.title) or ("quest #" .. id), pick = function() return pcall(GI.SelectAvailableQuest, id) end } end
    end
  elseif G.GetNumGossipAvailableQuests and G.SelectGossipAvailableQuest then
    local n = tonumber(C().safe(G.GetNumGossipAvailableQuests())) or 0
    local raw = G.GetGossipAvailableQuests and { G.GetGossipAvailableQuests() } or {}
    local per = n > 0 and math.floor(#raw / n) or 0
    for i = 1, n do
      local title = type(raw[1]) == "table" and raw[i] and raw[i].title or (per > 0 and raw[(i - 1) * per + 1]) or ("#" .. i)
      out[#out + 1] = { key = "g:" .. tostring(title), title = tostring(title), pick = function() return call(G.SelectGossipAvailableQuest, i) end }
    end
  end
  return out
end
--- GOSSIP_SHOW / QUEST_GREETING on the leader: open the next quest not tried in this NPC window (Leader and
--- followers; Leader takes, squad hands in first once the squad has handed in).
function AU.leaderTakeQuests(greeting)
  local mode = AU.questGiverMode()
  if not ((mode == "all" or mode == "squad") and AU.isLeader()) or shift() then return false end
  local P = pickSession()
  if (P.n or 0) >= AU.PICK_MAX then return false end
  for _, q in ipairs(AU.availableQuests(greeting)) do
    if not P.tried[q.key] then
      P.tried[q.key], P.n = true, (P.n or 0) + 1
      AU.selfPick = mode == "squad" -- the followers get the share, not the dialog pick
      AU.pickedQuest = { id = q.id, title = q.title, at = now() }
      if mode == "squad" and AU.npcHand then AU.npcHand.took = true end
      local ok = q.pick()
      AU.selfPick = false
      if ok then Core().log("info", "auto: leader opens quest " .. tostring(q.title)); return true end
    end
  end
  return false
end
--- Active quests here: {{id, title, complete, pick = function}} – a quest greeting, modern gossip or Classic gossip
--- (title, level, isTrivial, isComplete, … per quest).
function AU.activeQuests(greeting)
  local out, GI = {}, G.C_GossipInfo
  local function yes(v) v = C().safe(v); return v == true or v == 1 end
  if greeting then
    local n = G.GetNumActiveQuests and tonumber(C().safe(G.GetNumActiveQuests())) or 0
    for i = 1, n do
      local title, done
      if G.GetActiveTitle then title, done = G.GetActiveTitle(i) end
      out[#out + 1] = { title = C().safe(title), complete = yes(done), pick = function() return call(G.SelectActiveQuest, i) end }
    end
  elseif GI and GI.GetActiveQuests and GI.SelectActiveQuest then
    local ok, list = pcall(GI.GetActiveQuests)
    for _, q in ipairs(ok and type(list) == "table" and list or {}) do
      local id = tonumber(C().safe(q.questID))
      out[#out + 1] = { id = (id and id > 0) and id or nil, title = C().safe(q.title), complete = yes(q.isComplete),
        pick = function() return pcall(GI.SelectActiveQuest, id) end }
    end
  elseif G.GetNumGossipActiveQuests and G.SelectGossipActiveQuest then
    local n = tonumber(C().safe(G.GetNumGossipActiveQuests())) or 0
    local raw = G.GetGossipActiveQuests and { G.GetGossipActiveQuests() } or {}
    local per = n > 0 and math.floor(#raw / n) or 0
    for i = 1, n do
      local title, done
      if type(raw[1]) == "table" then title, done = raw[i] and raw[i].title, raw[i] and raw[i].isComplete
      elseif per >= 4 then title, done = raw[(i - 1) * per + 1], raw[(i - 1) * per + 4] end
      out[#out + 1] = { title = C().safe(title), complete = yes(done), pick = function() return call(G.SelectGossipActiveQuest, i) end }
    end
  end
  return out
end
--- Turn in quests: open the next completable quest at this NPC (once per quest per NPC window); QUEST_PROGRESS and
--- QUEST_COMPLETE then hand it in, and the NPC shows its list again for the next one.
function AU.handInNext(greeting)
  local P = pickSession()
  local list, todo = AU.activeQuests(greeting), {}
  for _, q in ipairs(list) do
    if not q.complete then for _, k in ipairs(questKeys(q.id, q.title)) do AU.notComplete[k] = now() end
    elseif not P.handTried[AU.questKey(q.id, q.title) or "?"] then todo[#todo + 1] = q end
  end
  P.left, P.quests = #todo, #list > 0 or P.quests
  if #todo == 0 or not AU.on("turnin") or skipShift("turn in") then return false end
  for _, q in ipairs(todo) do
    P.handTried[AU.questKey(q.id, q.title) or "?"] = true
    P.left = P.left - 1
    AU.selfPick = true -- every character hands in itself: not a dialog pick to copy
    AU.pickedQuest = { id = q.id, title = q.title, at = now() }
    local ok = q.pick()
    AU.selfPick = false
    if ok then act(); Core().log("info", "auto: hands in " .. tostring(q.title or questTitle(q.id))); return true end
  end
  return false
end
--- GOSSIP_SHOW / QUEST_GREETING: hand in first; then the leader takes (Leader and followers at once; Leader takes,
--- squad hands in first once the squad is done here) and a follower in that mode takes what the share missed.
function AU.atNpc(greeting)
  AU.noteNpc()
  AU.detailSerial, AU.detailShown, AU.detailOpen, AU.progressOpen = AU.detailSerial + 1, nil, nil, nil -- the list is open, no quest
  if greeting then AU.window.greeting = AU.window.npc or true end
  if AU.handInNext(greeting) then return true end
  local mode = AU.questGiverMode()
  if AU.isLeader() then
    if mode == "squad" and not shift() and AU.takeBlocked() then return false end
    return AU.leaderTakeQuests(greeting)
  end
  if mode == "squad" and AU.fallbackScan() then return true end
  if not AU.picked.quests and #AU.availableQuests(greeting) > 0 then AU.picked.quests = true end
  AU.handInsOver()
  return false
end
--- A quest window or the gossip closed: the wait line goes when no NPC window is left open a moment later.
function AU.windowClosed()
  local after = G.C_Timer and G.C_Timer.After
  local function check()
    if AU.window.gossip or AU.window.greeting or AU.detailShown or AU.completeOpen or AU.progressOpen then return end
    if (AU.picked.handed or 0) > 0 then AU.handInsOver() end -- the NPC had nothing more to show after the last hand-in
    AU.window.open, AU.window.npc = false, nil
    AU.hideWait()
  end
  if after then
    after(AU.DONE_DELAY, function() -- the squad waits for this one: do not wait for the rest
      if not (AU.windowOpen() or AU.window.open == false) and (AU.picked.handed or 0) > 0 then AU.handInsOver() end
    end)
    after(0.5, check)
  else check() end
end
--- QUEST_DETAIL: with the id 0 (Forever), read the id and title again a moment later; without a title up to
--- DETAIL_TRIES times. Any newer window (list, progress, reward) ends that: Rap's log 14 Dec 2026 had a late look that
--- read an empty window while the next NPC was open already.
AU.detailSerial = 0
AU.DETAIL_TRIES = 5
function AU.detailEvent(try)
  try = try or 0
  AU.detailSerial = AU.detailSerial + 1
  AU.detailShown, AU.progressOpen = true, nil
  local player = AU.questFromPlayer()
  if not player then AU.noteNpc() end
  local after = G.C_Timer and G.C_Timer.After
  local t = G.GetTitleText and C().safe(G.GetTitleText())
  local titled = type(t) == "string" and t ~= ""
  if after and not questId() and ((try == 0 and not (titled and player)) or (not titled and try < AU.DETAIL_TRIES)) then
    local serial = AU.detailSerial
    after(0.1, function() if AU.detailSerial == serial and AU.detailShown then pcall(AU.detailEvent, try + 1) end end)
    return false
  end
  return AU.onQuestDetail()
end

-- ------------------------------------------------------------------ 4. resurrection, summons, role checks
function AU.onResurrect(name)
  if not AU.on("res") then return end
  local who = AU.allowed("res", name, true)
  if not who or skipShift("resurrection") then return end
  AU.offer("res", who)
end
function AU.onSummon()
  if not AU.on("summon") then return end
  local SI = G.C_SummonInfo
  local who = (SI and SI.GetSummonConfirmSummoner and SI.GetSummonConfirmSummoner()) or (G.GetSummonConfirmSummoner and G.GetSummonConfirmSummoner())
  local from = AU.allowed("summon", who, true)
  if not from or skipShift("summon") then return end
  AU.offer("summon", from)
end
function AU.onRoleCheck()
  if not AU.on("rolecheck") then return end
  -- the group leader must be a squad member
  local leaderOk = false
  for _, u in ipairs(ns.Squad.PARTY) do
    if G.UnitIsGroupLeader and C().safe(G.UnitIsGroupLeader(u)) == true and AU.allowed("rolecheck", C().unitName(u), true) then leaderOk = true end
  end
  if AU.isLeader() and G.UnitIsGroupLeader and C().safe(G.UnitIsGroupLeader("player")) == true then leaderOk = true end
  if not leaderOk or skipShift("role check") then return end
  AU.offer("role", "the group leader")
end

-- ------------------------------------------------------------------ 4b. revive together (owner, 2 Dec 2026)
-- The leader, a ghost at its corpse, clicks Resurrect (RetrieveCorpse, also through Blizzard's RECOVER_CORPSE box):
-- a data-only "RV" message goes to the party. A follower with the option on that is a ghost and can retrieve its
-- corpse now (near it, recovery delay over, out of combat) calls RetrieveCorpse; one that can't yet retries every
-- second for up to REVIVE_WAIT seconds, then says to walk to the corpse. Never releases the spirit, never takes the
-- spirit healer; squad leader in the party only (receive). If the call does not take (blocked on Forever?), the
-- follower's own Resurrect box is shown so one click there still works.
-- [AFKLAR: Forever - RetrieveCorpse from an addon message without a key press; diag.auto.revive]
AU.REVIVE_WAIT = 30
AU.REVIVE_EVERY = 1
AU.REVIVE_POPUPS = { "RECOVER_CORPSE", "RECOVER_CORPSE_INSTANCE" }
AU.reviveInfo = { tries = 0 } -- diagnose: tries, worked, hooks, last = {ok, why, leader, at}
local function ghost()
  if G.UnitIsGhost then return C().safe(G.UnitIsGhost("player")) == true end
  return dead()
end
--- Leader: Resurrect was clicked at the corpse. Tells the party (at most once per 3 s; the box and the call both hook).
function AU.leaderRevived()
  -- (a post-hook: no "is the leader dead" check here; each follower checks that it is a ghost itself)
  if AU.reviving or not AU.isLeader() then return false end
  if now() - (AU.revivedSent or -1e9) < 3 then return false end
  AU.revivedSent = now()
  local sent = AU.send("RV")
  Core().log("info", "auto: revive together - the leader resurrects" .. (sent and ", told the party" or " (not in a party)"))
  return sent and true or false
end
--- Is this ghost near its corpse? (CORPSE_IN_RANGE, or Blizzard's Resurrect box is up)
function AU.nearCorpse()
  if AU.corpseInRange then return true end
  if G.StaticPopup_Visible then for _, n in ipairs(AU.REVIVE_POPUPS) do if G.StaticPopup_Visible(n) then return true end end end
  return false
end
--- Why this ghost can't retrieve its corpse right now (nil = it can), and the seconds left for the delay.
function AU.reviveBlock()
  if inFight() then return "combat" end
  local d = C().corpseDelay()
  if d and d > 0 then return "delay", d end
  if not AU.nearCorpse() then return "far" end
  return nil
end
local function reviveDone(ok, why, leader)
  local i = AU.reviveInfo
  i.tries = (i.tries or 0) + 1
  if ok then i.worked = (i.worked or 0) + 1 end
  i.last = { ok = ok, why = why, leader = leader, at = math.floor(now()) }
end
--- Follower: the leader resurrected at its corpse.
function AU.onLeaderRevived(leader)
  if not AU.on("reviveTogether") then return false end
  if not ghost() then Core().log("info", "auto: revive together - " .. leader .. " resurrected, this character is not a ghost"); return false end
  if skipShift("revive together") then return false end
  AU.revive = { leader = leader, at = now(), untilT = now() + AU.REVIVE_WAIT }
  return AU.reviveTry()
end
function AU.reviveTry()
  local r = AU.revive
  if not r or r.tried then return false end
  if not ghost() then AU.revive = nil; return false end -- alive again some other way
  local why = AU.reviveBlock()
  if why then
    if r.why ~= why then Core().log("info", "auto: revive together waits (" .. why .. ")") end
    r.why = why
    if now() >= r.untilT then
      AU.revive = nil
      Core().print((C().baseName(C().playerName()) or "This character") .. " can't revive yet, walk to your corpse.")
      Core().log("info", "auto: revive together - gave up after " .. AU.REVIVE_WAIT .. " s (" .. why .. ")")
      reviveDone(false, why, r.leader)
      return false
    end
    local after = G.C_Timer and G.C_Timer.After
    if after and not r.waiting then
      r.waiting = true
      after(AU.REVIVE_EVERY, function() if AU.revive == r then r.waiting = false; AU.reviveTry() end end)
    end
    return false
  end
  r.tried = now()
  AU.reviving = true
  local ok = call(G.RetrieveCorpse)
  AU.reviving = false
  if not ok then AU.reviveFailed("error"); return false end
  local after = G.C_Timer and G.C_Timer.After
  if after then after(AU.VERIFY, function() AU.reviveCheck() end) else AU.reviveCheck() end
  return true
end
--- About 1 s after RetrieveCorpse (or early, from PLAYER_ALIVE / PLAYER_UNGHOST): alive again?
function AU.reviveCheck(early)
  local r = AU.revive
  if not (r and r.tried) then return false end
  if not dead() then
    AU.revive = nil
    local text = "Revived with " .. r.leader .. "."
    Core().print(text)
    Core().log("info", "auto: " .. text)
    AU.last = text
    reviveDone(true, r.why, r.leader)
    return true
  end
  if early then return false end
  AU.reviveFailed(r.blocked and ("blocked: " .. tostring(r.blocked)) or "unknown")
  return false
end
--- RetrieveCorpse did not take: show this character's own Resurrect box (one click there still works), one line.
function AU.reviveFailed(why)
  local r = AU.revive
  if not r then return end
  AU.revive = nil
  local shown = false
  if G.StaticPopup_Visible then for _, n in ipairs(AU.REVIVE_POPUPS) do if G.StaticPopup_Visible(n) then shown = true end end end
  if not shown and G.StaticPopup_Show then pcall(G.StaticPopup_Show, "RECOVER_CORPSE") end
  Core().print("Click Resurrect: WoWBoxer could not revive you with " .. r.leader .. " (" .. why .. ").")
  Core().log("info", "auto: revive together - RetrieveCorpse did not take (" .. why .. ")")
  reviveDone(false, why, r.leader)
end

-- ------------------------------------------------------------------ 5. merchant
AU.RESTOCK = {
  priest = { { "Holy Candle", 20 }, { "Sacred Candle", 20 } }, paladin = { { "Symbol of Divinity", 5 }, { "Symbol of Kings", 40 } },
  shaman = { { "Ankh", 5 } }, mage = { { "Arcane Powder", 20 }, { "Rune of Teleportation", 5 }, { "Rune of Portals", 5 } },
  druid = { { "Wild Berries", 10 }, { "Wild Thornroot", 10 } }, rogue = { { "Flash Powder", 20 } },
  hunter = { { "Rough Arrow", 800 }, { "Sharp Arrow", 800 }, { "Razor Arrow", 800 }, { "Jagged Arrow", 800 },
    { "Light Shot", 800 }, { "Heavy Shot", 800 }, { "Solid Shot", 800 }, { "Accurate Slugs", 800 } },
}
AU.AMMO = { ["Rough Arrow"] = true, ["Sharp Arrow"] = true, ["Razor Arrow"] = true, ["Jagged Arrow"] = true, ["Light Shot"] = true,
  ["Heavy Shot"] = true, ["Solid Shot"] = true, ["Accurate Slugs"] = true }
local function bagApi()
  local CC = G.C_Container
  return {
    slots = (CC and CC.GetContainerNumSlots) or G.GetContainerNumSlots,
    info = function(b, s)
      if CC and CC.GetContainerItemInfo then
        local t = CC.GetContainerItemInfo(b, s)
        return t and { link = t.hyperlink, quality = t.quality, count = t.stackCount, noValue = t.hasNoValue, locked = t.isLocked }
      end
      if G.GetContainerItemInfo then
        local _, count, locked, quality, _, _, link, _, noValue = G.GetContainerItemInfo(b, s)
        return link and { link = link, quality = quality, count = count, noValue = noValue, locked = locked }
      end
    end,
    use = (CC and CC.UseContainerItem) or G.UseContainerItem,
  }
end
--- Sell grey items and the shared sell list (db.settings.sellList: item names). Returns the count sold.
function AU.sellJunk()
  local api = bagApi()
  if not (api.slots and api.use) then return 0 end
  local list = {}
  for _, n in ipairs(db().sellList or {}) do if type(n) == "string" then list[n:lower()] = true end end
  local n = 0
  for bag = 0, 4 do
    for slot = 1, (api.slots(bag) or 0) do
      local it = api.info(bag, slot)
      if it and not it.locked and not it.noValue and it.link then
        local name = it.link:match("%[(.-)%]")
        if (it.quality == 0) or (name and list[name:lower()]) then
          if pcall(api.use, bag, slot) then n = n + 1 end
        end
      end
    end
  end
  return n
end
function AU.repair()
  if not (G.CanMerchantRepair and G.CanMerchantRepair()) then return 0 end
  local cost = G.GetRepairAllCost and G.GetRepairAllCost() or 0
  if cost <= 0 then return 0 end
  local money = G.GetMoney and G.GetMoney() or 0
  local floor = tonumber(db().repairFloor) or AU.GOLD_FLOOR
  if money - cost < floor then Core().log("info", "auto: repair skipped (would go below the gold floor)"); return 0 end
  if call(G.RepairAllItems) then return cost end
  return 0
end
--- Buy class reagents up to their amount (ammo only of a kind you already carry). Returns the number of buys.
function AU.restock()
  local cls = C().playerClass and C().playerClass() or nil
  local list = cls and AU.RESTOCK[cls] or nil
  if not (list and G.GetMerchantNumItems and G.BuyMerchantItem) then return 0 end
  local want = {}
  for _, x in ipairs(list) do want[x[1]] = x[2] end
  local n = 0
  for i = 1, G.GetMerchantNumItems() do
    local name, _, _, quantity = G.GetMerchantItemInfo(i)
    local target = name and want[name]
    local have = name and G.GetItemCount and G.GetItemCount(name) or 0
    if target and (not AU.AMMO[name] or have > 0) and have < target then
      local need = target - have
      local stack = (G.GetMerchantItemMaxStack and G.GetMerchantItemMaxStack(i)) or need
      local buy = math.min(need, stack)
      if (quantity or 1) > 1 then buy = math.max(1, math.floor(buy / quantity)) end
      if pcall(G.BuyMerchantItem, i, buy) then n = n + 1; AU.did("Bought " .. name .. " (" .. need .. " to " .. target .. ").") end
    end
  end
  return n
end
function AU.onMerchant()
  if shift() then Core().log("info", "auto: merchant skipped (Shift held)"); return end
  if AU.on("sell") then local n = AU.sellJunk(); if n > 0 then AU.did("Sold " .. n .. " junk item" .. (n == 1 and "" or "s") .. ".") end end
  if AU.on("repair") then
    local c = AU.repair()
    if c > 0 then AU.did("Repaired for " .. (G.GetCoinText and G.GetCoinText(c) or (c .. " copper")) .. ".") end
  end
  if AU.on("restock") then AU.restock() end
end

-- ------------------------------------------------------------------ the nudge (once per character, §6)
--- Is any automation on (beyond resurrections and summons, which are on by default)?
function AU.anyOn()
  for _, o in ipairs(AU.OPTIONS) do if o[1] ~= "res" and o[1] ~= "summon" and o[1] ~= "chat" and not o[5] and AU.on(o[1]) then return true end end
  return false
end
--- At login, in a squad of two or more with automation off: ask once on this character.
function AU.nudge()
  local cdb = Core().cdb
  local s = Core().me()
  if not cdb or cdb.autoNudged or AU.anyOn() or not (s and #s.members >= 2) or not (ns.UI and ns.UI.Popup) then return false end
  cdb.autoNudged = true
  ns.UI.Popup("Most automation is off. Turn on the recommended set? Invites, quests, dialogs, resurrections, summons and the vendor, for your squad only.", {
    { "Yes", function() AU.preset(); Core().log("info", "automation: recommended (nudge)"); Core().changed() end, "Turns on Recommended, as on the Automation page." },
    { "Choose…", function() ns.UI.Open("automation") end, "Opens the Automation page: pick a preset or your own mix." },
    { "Not now", function() end, "Does not ask again on this character. Automation is in the book." } })
  Core().log("info", "automation nudge shown")
  return true
end
--- The automation choice for the share string (data only): {on = {keys}, from}.
function AU.export()
  local on = {}
  for _, o in ipairs(AU.OPTIONS) do if AU.on(o[1]) then on[#on + 1] = o[1] end end
  return { on = on, from = AU.acceptFrom(), qg = AU.questGiverMode() }
end
--- Apply an imported automation choice (the Import click is the confirmation). Unknown keys are dropped.
function AU.import(t)
  if type(t) ~= "table" or type(t.on) ~= "table" then return false end
  local want = {}
  for _, k in ipairs(t.on) do if AU.knownKey(k) then want[k] = true end end
  AU.applyOn(want, t.qg)
  if t.from == "squad" or t.from == "friends" then db().acceptFrom = t.from end -- "everyone" never travels
  return true
end

-- ------------------------------------------------------------------ probes (diagnose) and events
--- Which automation APIs this client has (read-only). [AFKLAR: which ones work without a key press on Forever.]
function AU.probe()
  local r = {}
  local function has(path)
    local t = G
    for part in path:gmatch("[^%.]+") do t = type(t) == "table" and t[part] or nil end
    return type(t) == "function"
  end
  for _, p in ipairs({ "AcceptGroup", "C_PartyInfo.InviteUnit", "InviteUnit", "AcceptQuest", "ConfirmAcceptQuest", "CompleteQuest", "GetQuestReward",
    "QuestLogPushQuest", "C_QuestLog.SetSelectedQuest", "SelectQuestLogEntry", "C_QuestLog.AbandonQuest", "AbandonQuest",
    "C_GossipInfo.SelectOption", "SelectGossipOption", "C_GossipInfo.SelectAvailableQuest", "SelectGossipAvailableQuest", "TakeTaxiNode",
    "AcceptResurrect", "C_SummonInfo.ConfirmSummon", "ConfirmSummon", "CompleteLFGRoleCheck", "RepairAllItems", "C_Container.UseContainerItem",
    "UseContainerItem", "BuyMerchantItem" }) do r[p] = has(p) end
  r.afklar = "InviteUnit / TakeTaxiNode / AcceptQuest without a key press on Forever – check in the launch test"
  r.accept = C().acceptProbe() -- corpse delay, summon time left, popups [AFKLAR: Forever]
  local get, set, modern = lootApi()
  r.loot = { get = get ~= nil, set = set ~= nil, modern = modern, now = AU.lootNow(), mode = AU.lootMode(), last = AU.lootInfo } -- [AFKLAR: Forever]
  return r
end

local f = CreateFrame("Frame")
AU.frame = f
local EVENTS = { "CHAT_MSG_ADDON", "PARTY_INVITE_REQUEST", "QUEST_DETAIL", "QUEST_ACCEPT_CONFIRM", "QUEST_ACCEPTED", "QUEST_PROGRESS",
  "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_GREETING", "GOSSIP_SHOW", "GOSSIP_CLOSED", "TAXIMAP_OPENED", "TAXIMAP_CLOSED", "RESURRECT_REQUEST",
  "CONFIRM_SUMMON", "LFG_ROLE_CHECK_SHOW", "MERCHANT_SHOW", "GROUP_ROSTER_UPDATE", "QUEST_REMOVED", "QUEST_TURNED_IN",
  "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_REGEN_ENABLED", "CANCEL_SUMMON", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN",
  "LFG_ROLE_CHECK_ROLE_CHOSEN", "LFG_ROLE_CHECK_HIDE", "CORPSE_IN_RANGE", "CORPSE_OUT_OF_RANGE", "PARTY_LEADER_CHANGED",
  "CHAT_MSG_SYSTEM", "UI_INFO_MESSAGE" }
function AU.Init()
  local okM, errM = pcall(AU.migrateQuestGivers)
  if not okM then Core().log("error", "auto: Quest givers migration: " .. tostring(errM)) end
  local CI = G.C_ChatInfo
  local regp = (CI and CI.RegisterAddonMessagePrefix) or G.RegisterAddonMessagePrefix
  if regp then pcall(regp, AU.PREFIX) end
  for _, ev in ipairs(EVENTS) do pcall(f.RegisterEvent, f, ev) end
  -- the leader's own choices (hooks only listen; they never change what the leader does)
  local hook = G.hooksecurefunc
  if hook then
    local GI = G.C_GossipInfo
    local function optText(id) for _, o in ipairs(AU.gossipOptions()) do if o.id == id then return o.text end end end
    if GI and GI.SelectOption then pcall(hook, GI, "SelectOption", function(id) AU.leaderChose("g", id, optText(id)) end)
    elseif G.SelectGossipOption then pcall(hook, "SelectGossipOption", function(i) AU.leaderChose("g", i, optText(i)) end) end
    if GI and GI.SelectAvailableQuest then pcall(hook, GI, "SelectAvailableQuest", function(id) AU.leaderChose("a", id, tostring(id)) end)
    elseif G.SelectGossipAvailableQuest then pcall(hook, "SelectGossipAvailableQuest", function(i) AU.leaderChose("a", i, tostring(i)) end) end
    if GI and GI.SelectActiveQuest then pcall(hook, GI, "SelectActiveQuest", function(id) AU.leaderChose("c", id, tostring(id)) end)
    elseif G.SelectGossipActiveQuest then pcall(hook, "SelectGossipActiveQuest", function(i) AU.leaderChose("c", i, tostring(i)) end) end
    if G.TakeTaxiNode then pcall(hook, "TakeTaxiNode", function(i) if not AU.applying then AU.leaderFlew(i); AU.leaderChose("t", i, G.TaxiNodeName and G.TaxiNodeName(i)) end end) end
    if G.GetQuestReward then pcall(hook, "GetQuestReward", function(i) AU.leaderPicked(i) end) end
    -- revive together: the leader's Resurrect at the corpse (the call, and the box's Accept in case it calls another way)
    local rh = {}
    if G.RetrieveCorpse then rh.RetrieveCorpse = (pcall(hook, "RetrieveCorpse", function() pcall(AU.leaderRevived) end)) end
    local SD = type(G.StaticPopupDialogs) == "table" and G.StaticPopupDialogs.RECOVER_CORPSE
    if type(SD) == "table" and type(SD.OnAccept) == "function" then rh.RECOVER_CORPSE = (pcall(hook, SD, "OnAccept", function() pcall(AU.leaderRevived) end)) end
    AU.reviveInfo.hooks = rh
    -- abandon: Forever's quest log uses C_QuestLog, Era the globals; the quest is captured on SetAbandonQuest
    local QL, hk = G.C_QuestLog, AU.abandonHooks
    local function setA() pcall(AU.leaderSetAbandon) end
    local function didA() pcall(AU.leaderAbandoned) end
    if QL and QL.SetAbandonQuest then hk["C_QuestLog.SetAbandonQuest"] = (pcall(hook, QL, "SetAbandonQuest", setA)) end
    if G.SetAbandonQuest then hk.SetAbandonQuest = (pcall(hook, "SetAbandonQuest", setA)) end
    if QL and QL.AbandonQuest then hk["C_QuestLog.AbandonQuest"] = (pcall(hook, QL, "AbandonQuest", didA)) end
    if G.AbandonQuest then hk.AbandonQuest = (pcall(hook, "AbandonQuest", didA)) end
    local found = {}
    for _, k in ipairs({ "C_QuestLog.SetAbandonQuest", "SetAbandonQuest", "C_QuestLog.AbandonQuest", "AbandonQuest" }) do if hk[k] then found[#found + 1] = k end end
    Core().log("info", "auto: abandon hooks " .. (#found > 0 and table.concat(found, ", ") or "none"))
    pcall(AU.rememberTitles)
  end
  if G.C_Timer and G.C_Timer.NewTicker then G.C_Timer.NewTicker(30, function() pcall(AU.inviteMissing) end) end
end
f:SetScript("OnEvent", function(_, event, a, b, c, d)
  if not Core().db then return end
  local ok, err = pcall(function()
    if event == "CHAT_MSG_ADDON" then AU.receive(a, b, c, d)
    elseif event == "PARTY_INVITE_REQUEST" then AU.onInvite(a)
    elseif event == "QUEST_DETAIL" then AU.detailEvent()
    elseif event == "CHAT_MSG_SYSTEM" then AU.onPushText(a)
    elseif event == "UI_INFO_MESSAGE" then AU.onPushText(b) -- errorType, message
    elseif event == "QUEST_ACCEPT_CONFIRM" then AU.onQuestConfirm(a, b)
    elseif event == "QUEST_TURNED_IN" then AU.onTurnedIn(a)
    elseif event == "QUEST_ACCEPTED" then
      local q = AU.pending.quest
      local mine = q and q.tried and now() - q.tried <= 3
      if mine then q.done = true; AU.verify("quest", true) end
      AU.learnFromAccept(b or a, mine, b and a or nil)
      AU.onQuestAccepted(a, b)
      AU.rememberTitles()
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
      AU.verify("res", true); AU.reviveCheck(true)
      if event == "PLAYER_UNGHOST" then AU.corpseInRange = false end
    elseif event == "CORPSE_IN_RANGE" then AU.corpseInRange = true; AU.reviveTry()
    elseif event == "CORPSE_OUT_OF_RANGE" then AU.corpseInRange = false
    elseif event == "PLAYER_REGEN_ENABLED" then AU.attempt("summon"); AU.reviveTry(); if AU.lastFlight then AU.flyNow() end; if AU.lootPending then AU.applyLoot("after combat") end
    elseif event == "PARTY_LEADER_CHANGED" then AU.lootSoon("leader changed")
    elseif event == "CANCEL_SUMMON" then if AU.pending.summon and not AU.pending.summon.tried then AU.pending.summon = nil; Core().log("info", "auto: the summon was cancelled") end
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then AU.onBlocked(a, b)
    elseif event == "LFG_ROLE_CHECK_ROLE_CHOSEN" or event == "LFG_ROLE_CHECK_HIDE" then
      local r = AU.pending.role
      if r and r.tried and (event == "LFG_ROLE_CHECK_HIDE" or C().sameName(a, C().playerName())) then r.done = true; AU.verify("role", true) end
    elseif event == "QUEST_REMOVED" then if AU.isLeader() then AU.sendQuestList(); AU.onQuestRemoved(a) end
    elseif event == "QUEST_PROGRESS" then AU.onQuestProgress()
    elseif event == "QUEST_COMPLETE" then AU.onQuestComplete()
    elseif event == "QUEST_FINISHED" then
      AU.completeOpen = false; AU.detailOpen = nil; AU.completeId = nil; AU.completeTitle = nil
      AU.detailShown, AU.window.greeting, AU.progressDone, AU.progressOpen = nil, nil, nil, nil
      AU.detailSerial = AU.detailSerial + 1
      AU.windowClosed()
    elseif event == "GOSSIP_SHOW" then AU.window.gossip = npcName(); AU.window.gossipOpen = true; if not AU.flyGossip() then AU.atNpc(false) end
    elseif event == "QUEST_GREETING" then AU.atNpc(true)
    elseif event == "GOSSIP_CLOSED" then AU.window.gossip, AU.window.gossipOpen = nil, nil; AU.windowClosed()
    elseif event == "TAXIMAP_OPENED" then AU.window.taxi, AU.flown = true, nil; AU.flyLikeLeader()
    elseif event == "TAXIMAP_CLOSED" then AU.window.taxi = nil
    elseif event == "RESURRECT_REQUEST" then AU.onResurrect(a)
    elseif event == "CONFIRM_SUMMON" then AU.onSummon()
    elseif event == "LFG_ROLE_CHECK_SHOW" then AU.onRoleCheck()
    elseif event == "MERCHANT_SHOW" then AU.onMerchant()
    elseif event == "GROUP_ROSTER_UPDATE" then AU.verify("invite", true); AU.inviteMissing(); if AU.isLeader() then AU.sendQuestList(); AU.lootSoon("group changed") end
    end
  end)
  if not ok then Core().log("error", "auto " .. event .. ": " .. tostring(err)) end
end)

return AU
