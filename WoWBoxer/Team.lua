--[[ WoWBoxer – team status between your own clients (display only).
  Each client tells the party its own state: level, mana (10 % steps), following or not, its target's GUID and whether
  it is in combat, plus (message X) its gold and free bag slots. Every client shows the squad in a small panel and
  points out problems: "not following", "other target" (a follower hits something else than the leader), "low mana",
  "bags full", "away" (AFK/DND, read from the party unit), "no signal".
  Hard rule: these messages are only DISPLAYED. Nothing a message says ever makes this client act (no targeting,
  following, casting or key presses) – the player still presses every key himself.
  Who-am-I (message I, 1.3.1): squad id, member id, leads or not, version – so "no signal" can say why per member
  (TM.why: other squad, only itself, other version, not in the party, same name …) and two clients that disagree
  about the squad get one warning with a Fix that only opens Send or Import (TM.guard).
  Traffic: one short addon message on change, at most one per MIN_GAP seconds, plus a heartbeat. Silent when solo,
  when the squad has one character, or when switched off (/wbx team off). ]]
local _, ns = ...
local TM = {}
ns.Team = TM

TM.PREFIX = "WBX1"
TM.MIN_GAP = 1.5     -- seconds between two messages from this client
TM.HEARTBEAT = 15    -- resend the same state this often so others know we are still there
TM.STALE = 40        -- no message for this long = "no signal"
TM.LOW_MANA = 20
TM.peers = {}
TM.extras = {}       -- name:lower() -> {gold, free, slots, at} from X messages
TM.BAGS_FULL = 2     -- free slots at or below this = "bags full"

local G = _G
local function Core() return ns.Core end
local function C() return ns.Compat end
local function now() return (G.GetTime and G.GetTime()) or 0 end

-- ------------------------------------------------------------------ settings + when to talk
function TM.enabled() local db = Core().db; return db ~= nil and db.settings.team ~= false end
--- True when this client should send and show: switched on, in a group, and its squad has more than one character.
function TM.active()
  if not TM.enabled() then return false end
  local s, m = Core().me()
  if not m or #s.members < 2 then return false end
  return C().inParty() and true or false
end
--- Why the team box is not shown right now (one sentence), or "" when it is.
function TM.whyHidden()
  if not TM.enabled() then return "It is off: /wbx team on turns it on." end
  local s, m = Core().me()
  if not m then return "This character is not in a squad yet: set it up on the Squad page." end
  if #s.members < 2 then return "It shows when your squad has two or more characters (Squad page)." end
  if not C().inParty() then return "It shows once your squad is in a party together." end
  if C().trialAccount() then return "Shown while your squad is grouped. " .. C().TRIAL_LINE end
  return "Shown while your squad is grouped."
end
local function channel() return (G.IsInRaid and G.IsInRaid()) and "RAID" or "PARTY" end

-- ------------------------------------------------------------------ my state
TM.following = false
local function safeCall(f, ...)
  if not f then return nil end
  local ok, v = pcall(f, ...)
  if not ok then return nil end
  return C().safe(v)
end
local NO_MANA = { warrior = true, rogue = true }
function TM.collect()
  local st = { level = tonumber(safeCall(G.UnitLevel, "player")) or 0, follow = TM.following and 1 or 0 }
  st.combat = safeCall(G.UnitAffectingCombat, "player") and 1 or 0
  local cls = C().playerClass()
  local cur, mx = safeCall(G.UnitPower, "player", 0), safeCall(G.UnitPowerMax, "player", 0)
  if NO_MANA[cls or ""] or type(cur) ~= "number" or type(mx) ~= "number" or mx <= 0 then st.mana = -1
  else st.mana = math.floor(cur / mx * 10 + 0.5) * 10 end
  local guid = safeCall(G.UnitGUID, "target")
  if type(guid) == "string" and guid:match("^[%w%-:]+$") and #guid <= 64 then st.target = guid
  elseif safeCall(G.UnitExists, "target") then st.target = "?"   -- a target we may not identify (secret)
  else st.target = "-" end
  return st
end

-- ------------------------------------------------------------------ my readiness + version (Squad pages)
--- The WoWBoxer version of this client ("0.13.0-test.1" from the installed TOC without the " (sha)", else Core.VERSION).
function TM.version()
  local v = (ns.Core.addonVersion() or ""):match("^[%w%.%-]+")
  if not v then v = ns.Core.VERSION end
  return v:sub(1, 20)
end
--- R|version|keys to update|unit ok (1/0/2 unknown)|follow+assist on bars (1/0)|settings to change
function TM.encodeReady(r)
  return table.concat({ "R", TM.version(), math.min(99, r.keys or 0), r.unit or 2, r.helpers or 1, math.min(99, r.cvars or 0) }, "|")
end
function TM.decodeReady(text)
  if type(text) ~= "string" or #text > 80 then return nil end
  local ver, keys, unit, helpers, cvars = text:match("^R|([%w%.%-]+)|(%d+)|([012])|([01])|(%d+)$")
  if not ver or #ver > 20 then return nil end
  return { version = ver, keys = tonumber(keys), unit = tonumber(unit), helpers = tonumber(helpers), cvars = tonumber(cvars) }
end

-- ------------------------------------------------------------------ wire format: S|level|mana|follow|combat|target
function TM.encode(st) return table.concat({ "S", st.level, st.mana, st.follow, st.combat, st.target }, "|") end
--- Data only: a fixed pattern, numbers and a GUID-shaped string. Anything else is ignored.
function TM.decode(text)
  if type(text) ~= "string" or #text > 120 then return nil end
  local lvl, mana, follow, combat, target = text:match("^S|(%d+)|(%-?%d+)|([01])|([01])|([%w%-:%?]+)$")
  if not lvl then return nil end
  return { level = tonumber(lvl), mana = tonumber(mana), follow = tonumber(follow), combat = tonumber(combat), target = target }
end

-- ------------------------------------------------------------------ gold and bags: X|gold|free|slots
local function freeSlots()
  local CC = G.C_Container
  local nslots = (CC and CC.GetContainerNumSlots) or G.GetContainerNumSlots
  local nfree = (CC and CC.GetContainerNumFreeSlots) or G.GetContainerNumFreeSlots
  if not (nslots and nfree) then return nil, nil end
  local free, total = 0, 0
  for bag = 0, 4 do
    local okS, n = pcall(nslots, bag)
    local okF, fr, kind = pcall(nfree, bag)
    if okS and okF and type(n) == "number" and type(fr) == "number" and (kind == nil or kind == 0) then
      total, free = total + n, free + fr     -- normal bags only (not quivers, soul bags, herb bags)
    end
  end
  return free, total
end
function TM.collectExtra()
  local money = tonumber(safeCall(G.GetMoney)) or 0
  local free, total = freeSlots()
  return { gold = math.floor(money / 10000), free = free or -1, slots = total or -1 }
end
function TM.encodeExtra(x) return table.concat({ "X", math.min(x.gold, 9999999), x.free, x.slots }, "|") end
function TM.decodeExtra(text)
  if type(text) ~= "string" or #text > 40 then return nil end
  local gold, free, slots = text:match("^X|(%d+)|(%-?%d+)|(%-?%d+)$")
  if not gold then return nil end
  return { gold = tonumber(gold), free = tonumber(free), slots = tonumber(slots) }
end
function TM.sendExtra(force)
  if not TM.active() then return false end
  local msg = TM.encodeExtra(TM.collectExtra())
  local t = now()
  if not force and msg == TM.lastExtra and t - (TM.lastExtraAt or -1e9) < TM.HEARTBEAT then return false end
  if not force and t - (TM.lastExtraAt or -1e9) < TM.MIN_GAP then return false end
  local ok = C().sendAddon(TM.PREFIX, msg, channel(), "team", false, { latest = "team X" })
  if ok then TM.lastExtra, TM.lastExtraAt = msg, t end
  return ok
end

-- ------------------------------------------------------------------ sending (throttled)
function TM.send(force)
  if not TM.active() then return false end
  local msg = TM.encode(TM.collect())
  local t = now()
  if not force and msg == TM.lastMsg and t - (TM.lastAt or -1e9) < TM.HEARTBEAT then return false end
  if t - (TM.lastAt or -1e9) < TM.MIN_GAP then TM.schedule(); return false end
  local ok = C().sendAddon(TM.PREFIX, msg, channel(), "team", false, { latest = "team S" })
  if ok then TM.lastMsg, TM.lastAt = msg, t; TM.sent = (TM.sent or 0) + 1 end
  return ok
end
--- My readiness (keys, unit, Follow/Assist, settings) – on the heartbeat and after a change, never more often than MIN_GAP.
function TM.sendReady(force)
  if not TM.active() or (ns.Compat.inCombat() and not force) then return false end
  local ok, r = pcall(ns.Squad.myReady)
  if not ok or not r then return false end
  local msg = TM.encodeReady(r)
  local t = now()
  if not force and msg == TM.lastReady and t - (TM.lastReadyAt or -1e9) < TM.HEARTBEAT then return false end
  local sent = C().sendAddon(TM.PREFIX, msg, channel(), "team", false, { latest = "team R" })
  if sent then TM.lastReady, TM.lastReadyAt = msg, t end
  return sent
end

--- Bag and money changes come in bursts (looting, selling): one X message after MIN_GAP.
function TM.scheduleExtra()
  if TM.pendingExtra then return end
  TM.pendingExtra = true
  local function run() TM.pendingExtra = false; TM.sendExtra(); if ns.TeamFrame then ns.TeamFrame.Refresh() end end
  if G.C_Timer and G.C_Timer.After then G.C_Timer.After(TM.MIN_GAP, run) else run() end
end
--- Coalesce bursts (power updates, target changes) into one message after MIN_GAP.
function TM.schedule()
  if TM.pending then return end
  TM.pending = true
  local function run() TM.pending = false; TM.send() end
  if G.C_Timer and G.C_Timer.After then G.C_Timer.After(TM.MIN_GAP, run) else run() end
end

-- ------------------------------------------------------------------ who am I: I|version|squad id|member id|lead|count|team|squad name
-- (#help 30 Nov / 1 Dec: "no signal" with no reason.) Every client in a party tells the others which squad it uses and
-- whether it leads it, even with no squad or a squad of one, so the others can say WHY there is no signal ("its squad
-- there has only itself") and warn about two leaders or two different squads. Data only, display only.
TM.ID_EVERY = 30   -- resend the same identity this often
TM.ids = {}        -- full key of the sender -> {ver, sid, mid, lead, count, team, sname, raw, at}
local function idClean(v, max) v = tostring(v or "-"):gsub("[^%w%-]", ""); if v == "" then v = "-" end return v:sub(1, max or 24) end
function TM.encodeId()
  local s, m = Core().me()
  local sname = s and tostring(s.name or ""):gsub("[|%c]", ""):sub(1, 24) or ""
  return table.concat({ "I", TM.version(), idClean(s and s.id), idClean(m and m.id), m and (m.leader and "1" or "0") or "-",
    s and math.min(99, #s.members) or 0, TM.enabled() and 1 or 0, sname }, "|")
end
function TM.decodeId(text)
  if type(text) ~= "string" or #text > 160 then return nil end
  local ver, sid, mid, lead, count, team, sname = text:match("^I|([%w%.%-]+)|([%w%-]+)|([%w%-]+)|([01%-])|(%d+)|([01])|([^|]*)$")
  if not ver or #ver > 20 then return nil end
  return { ver = ver, sid = sid, mid = mid, lead = lead, count = tonumber(count), team = tonumber(team), sname = sname }
end
function TM.sendId(force)
  if not (TM.enabled() and C().inParty()) then return false end
  local msg = TM.encodeId()
  local t = now()
  if not force and msg == TM.lastId and t - (TM.lastIdAt or -1e9) < TM.ID_EVERY then return false end
  if not force and t - (TM.lastIdAt or -1e9) < TM.MIN_GAP then return false end
  local ok = C().sendAddon(TM.PREFIX, msg, channel(), "team", false, { latest = "team I" })
  if ok then TM.lastId, TM.lastIdAt = msg, t end
  return ok
end

--- A roster change: tell the (new) party who we are once things settle (several roster events fire at once).
function TM.scheduleId()
  if TM.idPending then return end
  TM.idPending = true
  local function run() TM.idPending = false; TM.sendId(true) end
  if G.C_Timer and G.C_Timer.After then G.C_Timer.After(TM.MIN_GAP, run) else run() end
end

-- ------------------------------------------------------------------ receiving (display only)
--- The member of this character's squad a sender is (not this character), realm-aware, or nil.
function TM.memberOf(sender, s, me)
  if not s then s, me = Core().me() end
  if not s then return nil end
  local others = {}
  for _, m in ipairs(s.members) do if m ~= me then others[#others + 1] = m end end
  return (C().findByName(others, sender))
end
function TM.receive(prefix, text, _, sender)
  if prefix ~= TM.PREFIX then return end
  local name = C().baseName(sender)
  if not name then return C().drop(prefix, sender, "unknown or secret sender") end
  C().arrived(prefix, sender)
  if C().isMe(sender) then return end -- our own message (realm-aware: Yast-RealmA is not Yast-RealmB)
  if type(text) ~= "string" then return C().drop(prefix, name, "no text") end
  local raw = C().safe(sender) or name
  local key = C().fullKey(raw)
  local kind = text:sub(1, 2)
  if kind == "I|" then
    local id = TM.decodeId(text)
    if not id then return C().drop(prefix, name, "unreadable identity message") end
    id.raw, id.name, id.at = raw, name, now()
    TM.ids[key] = id
    TM.changed()
    TM.scheduleGuard()
    return
  end
  if kind == "R|" then
    local r = TM.decodeReady(text)
    if not r then return end
    local p = TM.peers[key] or { name = name, level = 0, mana = -1, follow = 0, combat = 0, target = "-" }
    p.ready, p.version, p.at, p.name, p.raw = r, r.version, now(), name, raw
    TM.peers[key] = p
    TM.changed()
    return
  end
  if kind == "X|" then
    local x = TM.decodeExtra(text)
    if not x then return end
    x.at, x.raw = now(), raw
    TM.extras[key] = x
    TM.changed()
    return
  end
  if kind == "Q|" or kind == "P|" or kind == "G|" then
    if ns.Sync then ns.Sync.receive(text, name) end
    return
  end
  local st = TM.decode(text)
  if not st then return C().drop(prefix, name, "unreadable status message") end
  local old = TM.peers[key]
  st.at, st.name, st.raw = now(), name, raw
  if old then st.ready, st.version = old.ready, old.version end
  TM.peers[key] = st
  TM.changed()
end
--- The entry of tbl (peers, extras, ids – keyed by the sender's full key) for `x`: a member (its realm, else the
--- sender that resolves to it) or a name (as before: exact key, else the same character by Compat.sameName).
local function byName(tbl, x)
  if type(x) == "table" then
    local fk = C().fullKey(x.name, x.realm)
    if fk and tbl[fk] then return tbl[fk] end
    local s, me = Core().me()
    local keys = {}
    for k in pairs(tbl) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
      local v = tbl[k]
      if C().sameName(k, x.name) and TM.memberOf(v.raw or k, s, me) == x then return v end
    end
    return nil
  end
  local k = C().fullKey(x)
  if not k then return nil end
  if tbl[k] then return tbl[k] end
  local nk = C().nameKey(x)
  for key, v in pairs(tbl) do if C().sameName(key, nk) then return v end end
  return nil
end
TM.byName = byName
--- The last state another client reported (nil when none or older than STALE).
function TM.peer(x)
  local p = byName(TM.peers, x)
  if p and (now() - (p.at or 0) > TM.STALE) then return nil end
  return p
end
--- The last identity message of a member or name (nil when none or older than 2 × ID_EVERY + STALE).
function TM.idOf(x)
  local id = byName(TM.ids, x)
  if id and now() - (id.at or 0) > TM.ID_EVERY * 2 + TM.STALE then return nil end
  return id
end

-- ------------------------------------------------------------------ why: plain words per member
local function versionLine(who, ver, mine)
  return who .. " runs WoWBoxer " .. ver .. ", this one runs " .. mine .. ": install the same version on every client."
end
TM.SEND_IMPORT = "press Send to my other characters (Squad page) on the character whose squad is right, then Import on the others."
--- Two squad members with the same name and nothing (no realm) to tell them apart: "Yast, Yast" or nil.
function TM.twins(s, m)
  local fk = C().fullKey(m.name, m.realm)
  local n = 0
  for _, o in ipairs(s and s.members or {}) do if o ~= m and C().fullKey(o.name, o.realm) == fk then n = n + 1 end end
  return n > 0
end
--- Why there is no signal from member m (or what else is off), in plain words: {{short, long}} (most important first).
function TM.why(m)
  local s, me = Core().me()
  local out = {}
  local function add(short, long) out[#out + 1] = { short, long } end
  if not (s and me) or m == me then return out end
  local myVer = TM.version()
  if C().messagesPaused() then add("paused", "The game holds addon messages back right now (combat lockdown or a loading screen); they go out when it ends.") end
  if TM.twins(s, m) then
    add("same name", "Two squad members are called " .. m.name .. " and WoWBoxer cannot tell them apart. Give each its realm: Use my party " ..
      "(Squad page) on a character grouped with both adds it; then Send to my other characters and Import there.")
  end
  if not C().inParty() then add("not in party", "You are not in a party: invite your other characters."); return out end
  local u, amb = ns.Squad.unitOf(m)
  if amb and not TM.twins(s, m) then
    add("same name", "Two party members are called " .. m.name .. ": give " .. m.name .. " its realm in the squad (Use my party on the Squad page adds it).")
  end
  if not u then
    add("not in party", m.name .. " is not in the party here. Invite it, or check the name: /wbx names shows how the game names your party.")
    return out
  end
  local id = TM.idOf(m)
  local p = byName(TM.peers, m)
  local ver = (id and id.ver) or (p and p.version)
  if ver and ver ~= myVer then add(ver, versionLine(m.name, ver, myVer)) end
  if id then
    if id.team == 0 then add("team off", "Team status is off on " .. m.name .. ": type /wbx team on there.")
    elseif id.sid == "-" or id.mid == "-" then
      add("no squad there", m.name .. " runs WoWBoxer but is not in a squad there: press Send to my other characters here, then Import on " .. m.name .. ".")
    elseif id.count < 2 then
      add("own squad", m.name .. " runs WoWBoxer, but its squad there (\"" .. id.sname .. "\") has only itself: press Send to my other characters here, then Import on " .. m.name .. ".")
    elseif id.sid ~= s.id then
      add("other squad", m.name .. " uses another squad there (\"" .. id.sname .. "\", " .. id.count .. " characters): " .. TM.SEND_IMPORT)
    elseif not TM.peer(m) then
      add("no status", m.name .. " runs the same squad but sends no status yet. Wait a few seconds, or /reload there.")
    end
  elseif C().heardFrom(ns.Squad.unitFull(u)) then
    if not (ver and ver ~= myVer) then
      add("no status", m.name .. " sends WoWBoxer messages but no team status: it runs an older WoWBoxer, or its squad there does not hold this character. Update WoWBoxer there, or " .. TM.SEND_IMPORT)
    end
  else
    add("no WoWBoxer", "Nothing from " .. m.name .. " yet: is WoWBoxer installed and enabled there, with team status on (/wbx team on)? " ..
      "Is " .. m.name .. " on a Starter Edition (free trial) account? The game does not let those send squad messages.")
  end
  return out
end
--- Party members that send WoWBoxer messages but are in no member of this character's squad: {{name, unit, raw, ver}}.
function TM.strangers()
  local s, me = Core().me()
  local out = {}
  if not (s and C().inParty()) then return out end
  local taken = {}
  for _, m in ipairs(s.members) do
    if m ~= me then local u = ns.Squad.unitOf(m); if u then taken[u] = true end end
  end
  for _, u in ipairs(ns.Squad.PARTY) do
    local full = ns.Squad.unitFull(u)
    if full and not taken[u] then
      local at, raw = C().heardFrom(full)
      if at then
        local id = TM.ids[C().fullKey(full)]
        out[#out + 1] = { name = C().baseName(full) or full, unit = u, raw = raw, ver = id and id.ver,
          text = (C().baseName(full) or full) .. " sends, but is not in this character's squad: " .. TM.SEND_IMPORT }
      end
    end
  end
  return out
end
--- The status as text lines (/wbx team, the Squad page): one per member with its reasons, strangers, the guard.
function TM.report()
  local lines = {}
  local s, me = Core().me()
  if not TM.active() then lines[#lines + 1] = "Team status: " .. TM.whyHidden() end
  for _, r in ipairs(TM.rows()) do
    local words = {}
    for _, fl in ipairs(r.flags) do words[#words + 1] = fl[1] end
    lines[#lines + 1] = r.name .. (r.me and " (you)" or "") .. ": " .. (#words > 0 and table.concat(words, ", ") or "ok")
    for _, w in ipairs(r.why or {}) do lines[#lines + 1] = "  - " .. w[2] end
  end
  for _, x in ipairs(TM.strangers()) do lines[#lines + 1] = "|cfff0b43c" .. x.text .. "|r" end
  local g = TM.mismatch()
  if g then lines[#lines + 1] = "|cffff8a80" .. g.text .. "|r" end
  if not (s and me) then lines[#lines + 1] = "This character is not in a squad: set it up on the Squad page, or Import your squad." end
  return lines
end

-- ------------------------------------------------------------------ squad mismatch guard (warn once, Fix opens Send or Import)
TM.GUARD_WAIT = 2
--- Two clients in the party that disagree about the squad: {text, send = true (this one should send) | false, sig} or nil.
--- 1) this character leads its squad and another squad member in the party says it leads too; 2) a squad member in
--- the party (or anyone, when this character's squad has only itself) uses a squad with another id.
function TM.mismatch()
  local s, me = Core().me()
  if not (s and me and C().inParty()) then return nil end
  local issues, sig, iSend = {}, {}, nil
  local keys = {}
  for k in pairs(TM.ids) do keys[#keys + 1] = k end
  table.sort(keys)
  local okL, gl = pcall(G.UnitIsGroupLeader or function() return false end, "player")
  local amLead = okL and C().safe(gl) == true
  for _, k in ipairs(keys) do
    local id = TM.ids[k]
    if now() - (id.at or 0) <= TM.ID_EVERY * 2 + TM.STALE and C().partyUnitOf(id.raw) then
      local m = TM.memberOf(id.raw, s, me)
      local who = m and m.name or id.name
      if me.leader and m and id.lead == "1" and id.sid ~= "-" then
        issues[#issues + 1] = who .. " leads too"
        sig[#sig + 1] = k .. ":lead"
        if iSend == nil then iSend = amLead end
      end
      if id.sid ~= s.id and (m or (#s.members < 2 and id.count >= 2)) then
        if id.sid == "-" then issues[#issues + 1] = who .. " has no squad"
        else issues[#issues + 1] = who .. " uses another squad (\"" .. id.sname .. "\", " .. id.count .. ")" end
        sig[#sig + 1] = k .. ":" .. id.sid
        local mine = #s.members
        if iSend == nil then
          if mine ~= id.count then iSend = mine > id.count else iSend = amLead end
        end
      end
    end
  end
  if #issues == 0 then return nil end
  local text = "Squad mismatch: " .. table.concat(issues, "; ") .. ". This character uses \"" .. s.name .. "\" (" .. #s.members .. ")" ..
    (me.leader and " and leads it" or "") .. ". "
  if iSend then text = text .. "Fix: send this squad to the party, then press Review and Import on the others."
  else text = text .. "Fix: press Send to my other characters on the character whose squad is right, then Review and Import here." end
  return { text = text, send = iSend and true or false, sig = table.concat(sig, ",") }
end
function TM.scheduleGuard()
  if TM.guardPending then return end
  TM.guardPending = true
  local function run() TM.guardPending = false; local ok, err = pcall(TM.guard); if not ok then Core().log("error", "team guard: " .. tostring(err)) end end
  if G.C_Timer and G.C_Timer.After then G.C_Timer.After(TM.GUARD_WAIT, run) else run() end
end
--- Warn once per state (a popup with Fix: Send squad here, or open Import).
function TM.guard()
  local g = TM.mismatch()
  if not g then return nil end
  if TM.warned == g.sig then return g end
  TM.warned = g.sig
  Core().log("warn", "team: " .. g.text)
  local fix
  if g.send then
    fix = { "Send squad", function() local s = Core().me(); if ns.Sync then ns.Sync.sendSquad(s) end end,
      "Sends this character's squad to your party. Each other character shows Review – nothing changes there without Import." }
  else
    fix = { "Open Import", function() if ns.UI and ns.UI.Open then ns.UI.Open("share") end end,
      "Opens the Share page. When the right squad arrives (Send to my other characters on that character), press Review, then Import." }
  end
  if ns.UI and ns.UI.Popup then
    ns.UI.Popup(g.text, { fix, { "Not now", function() end, "Nothing changes. /wbx team status shows it again." } })
  else
    Core().print(g.text)
  end
  return g
end

--- Something from another client arrived: refresh what shows it.
function TM.changed()
  if ns.TeamFrame then ns.TeamFrame.Refresh() end
  if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() and ns.UI.current == "squad" then ns.UI.Refresh() end
end

--- Rows for the panel: one per squad character, with problems. {{name, cls, me, leader, st, flags = {{text, level}}}}
function TM.rows()
  local s, me = Core().me()
  if not me then return {} end
  local t = now()
  local function stateOf(m)
    if m == me then local st = TM.collect(); st.at = t; return st end
    local st = byName(TM.peers, m)
    if st and t - st.at > TM.STALE then return nil end
    return st
  end
  local leader = ns.State.leaderOf(s)
  local lst = leader and stateOf(leader)
  local rows = {}
  for _, m in ipairs(s.members) do
    local st = stateOf(m)
    local flags, why = {}, nil
    if not st then
      -- the reason in a few words on the panel, the whole sentence in its tooltip, /wbx team and the Squad page
      why = TM.why(m)
      local w = why[1]
      flags[#flags + 1] = w and { w[1] == "paused" and "paused" or ("no signal: " .. w[1]), "muted" } or { "no signal", "muted" }
    else
      if not m.leader and st.follow == 0 and st.combat == 0 then flags[#flags + 1] = { "not following", "warn" } end
      if not m.leader and lst and (st.combat == 1 or lst.combat == 1) and lst.target ~= "-" and lst.target ~= "?" and
        st.target ~= "?" and st.target ~= lst.target then flags[#flags + 1] = { st.target == "-" and "no target" or "other target", "warn" } end
      if st.mana >= 0 and st.mana <= TM.LOW_MANA then flags[#flags + 1] = { "low mana", "bad" } end
    end
    -- gold / bags (mine live, others from their X message) and away (AFK/DND straight from the unit)
    local x = m == me and TM.collectExtra() or byName(TM.extras, m)
    if x and m ~= me and t - (x.at or 0) > TM.STALE then x = nil end
    if x and x.free >= 0 and x.slots > 0 and x.free <= TM.BAGS_FULL then flags[#flags + 1] = { "bags full", "warn" } end
    local unit = m == me and "player" or ns.Squad.unitOf(m)
    if unit and ((G.UnitIsAFK and C().safe(G.UnitIsAFK(unit))) or (G.UnitIsDND and C().safe(G.UnitIsDND(unit)))) then
      table.insert(flags, 1, { "away", "muted" })
    end
    if m == me then
      -- this follower's damage macros do not take the leader's target (#help 1 Dec, MetaMikeVR)
      local okH, h = pcall(ns.Squad.assistHint)
      if okH and h then flags[#flags + 1] = { h.short, "warn" }; why = { { h.short, h.text } } end
      -- a Starter Edition account sends nothing: say so on its own row (Contorted, 15 Dec)
      if C().trialAccount() then
        table.insert(flags, 1, { "Starter Edition: sends nothing", "bad" })
        why = why or {}
        table.insert(why, 1, { "Starter Edition", C().TRIAL_LONG })
      end
    elseif st then
      local p = byName(TM.peers, m)
      if p and p.version and p.version ~= TM.version() then
        flags[#flags + 1] = { "WoWBoxer " .. p.version, "warn" }
        why = { { p.version, versionLine(m.name, p.version, TM.version()) } }
      end
    end
    rows[#rows + 1] = { name = m.name, cls = m.cls, me = m == me, leader = m.leader, st = st, flags = flags, extra = x, why = why }
  end
  -- party members that send WoWBoxer messages but are not in this character's squad
  for _, x in ipairs(TM.strangers()) do
    rows[#rows + 1] = { name = x.name, stranger = true, flags = { { "not in squad", "warn" } }, why = { { "not in squad", x.text } } }
  end
  return rows
end

-- ------------------------------------------------------------------ events
local f = CreateFrame("Frame")
TM.frame = f
local function reg(ev) pcall(f.RegisterEvent, f, ev) end
function TM.Init()
  local CI = G.C_ChatInfo
  local regp = (CI and CI.RegisterAddonMessagePrefix) or G.RegisterAddonMessagePrefix
  if regp then pcall(regp, TM.PREFIX) end
  for _, ev in ipairs({ "CHAT_MSG_ADDON", "AUTOFOLLOW_BEGIN", "AUTOFOLLOW_END", "PLAYER_TARGET_CHANGED", "UNIT_POWER_UPDATE",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE", "PLAYER_LEVEL_UP", "PLAYER_MONEY", "BAG_UPDATE",
    "PLAYER_FLAGS_CHANGED" }) do reg(ev) end
  TM.heartbeat()
end
function TM.heartbeat()
  TM.sendId()
  TM.send()
  TM.sendReady()
  TM.sendExtra()
  if ns.TeamFrame then ns.TeamFrame.Refresh() end
  if G.C_Timer and G.C_Timer.After then G.C_Timer.After(TM.HEARTBEAT, TM.heartbeat) end
end
f:SetScript("OnEvent", function(_, event, a, b, c, d)
  if event == "CHAT_MSG_ADDON" then TM.receive(a, b, c, d); return end
  if event == "AUTOFOLLOW_BEGIN" then TM.following = true
  elseif event == "AUTOFOLLOW_END" then TM.following = false
  elseif event == "UNIT_POWER_UPDATE" and a ~= "player" then return end
  if event == "GROUP_ROSTER_UPDATE" then
    local ok, n = pcall(ns.Squad.learnNames)
    if ok and n and n > 0 then TM.changed() end
    TM.scheduleId()
    TM.scheduleGuard()
    if ns.TeamFrame then ns.TeamFrame.Refresh() end
  end
  if event == "PLAYER_FLAGS_CHANGED" then TM.changed(); return end
  if event == "PLAYER_MONEY" or event == "BAG_UPDATE" then TM.scheduleExtra(); return end
  TM.schedule()
end)

return TM
