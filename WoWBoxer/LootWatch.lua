--[[ WoWBoxer – Loot waiting (owner, 23 Dec 2026): a tiny panel on the leader that says which follower still has loot on
  a corpse ("Rup: loot on Defias Pirate"), so quest items are not left behind in Group Loot dungeons. docs/loot-panel.md.

  DISPLAY ONLY. Nothing here loots, targets, interacts or presses a key: each follower loots with its own key press.

  Each client watches its OWN corpses:
    UNIT_LOOT (unitGUID, hasLoot)   the game says a corpse has loot, or has none any more (all three clients document it)
    UNIT_DIED (unitGUID)            a second way in: the corpse is asked for with CanLootUnit a moment later
    CanLootUnit (guid)              -> hasLoot, canLoot: asked every TICK seconds, only while there is a corpse to ask about
    the loot window                 what was left in it, and whether that was a quest item
  The combat log is not used: Forever restricts it for addons. Inside instances Forever also hides ("secret") the GUID of
  UNIT_DIED; its API docs do not mark UNIT_LOOT that way.
  [AFKLAR: UNIT_LOOT's GUID is readable inside a Forever dungeon – counted in diag.loot.why, inst.*]
  [AFKLAR: hasLoot is per character (Group Loot, quest items) and true out of loot range – Forever and Era]

  The game does not tell what a corpse holds before the loot window opens. So the mark of a corpse is one of four:
    2 = a quest item was seen in the loot window and left there      1 = the mob drops an item this character's quest
    needs (Questie's public API, when Questie is installed): the corpse MAY hold it      0 = no quest item (seen in the
    window, or Questie knows of none)      3 = can't tell: not opened, and no Questie on this character.
  The quality of the best item is only known for what was left in an opened window; "" = not known.

  Messages (prefix WBXL, data only, squad members in the party only): the whole state each time, so a lost one heals.
    L|corpses|quest corpses|name,count,mark,quality;…     nothing waiting = L|0|0|
    Q                                             the leader asks for the state (login, /reload) ]]
local _, ns = ...
local LW = {}
ns.LootWatch = LW

local G = _G
LW.PREFIX = "WBXL"
LW.SHORT = "Loot panel"
LW.TIP = "Shows on the leader which of your characters still has loot on a corpse, quest items marked. Display only: you loot with that character's own keybind."
--- What the leader's panel shows (owner, 23 Dec 2026): {value, label, one line, {lowest quality}}. The leader filters;
--- the followers always send everything, so a change here works at once.
LW.SHOWS = {
  { "auto", "Automatic", "Quest items only in a dungeon with players outside your squad; all loot everywhere else." },
  { "quest", "Quest items only", "Only corpses that hold, or can drop, a quest item for that character. Needs Questie there; without it, unopened corpses all show." },
  { "all", "All loot", "Every corpse that still has loot for that character." },
  { "white", "All but grey", "All loot, but not a corpse you opened and left only grey items on.", 1 },
  { "green", "Green and better", "All loot, but not a corpse you opened and left only grey or white items on. Quest items always show.", 2 },
}
LW.SHOW_BY = {}
for _, x in ipairs(LW.SHOWS) do LW.SHOW_BY[x[1]] = x end
LW.SHOW_TIP = "An unopened corpse always counts as possible loot for the quality choices: the game does not tell what is on it."
LW.TICK = 2          -- seconds between two looks at the corpses (only while there are any)
LW.WAIT = 4          -- a corpse is reported when it still has loot after this long (looted at once = no message)
LW.GONE = 30         -- the client no longer knows the corpse for this long: it is gone
LW.TTL = 600         -- never kept longer than this
LW.TRIES = 3         -- looks at a fresh corpse from UNIT_DIED before it is forgotten
LW.JUST_LOOTED = 5   -- CanLootUnit can say yes for a moment after the loot window closed
LW.REPEAT = 60       -- the state is sent again this often while something waits
LW.STALE = 200       -- the leader forgets a state not repeated for this long
LW.MAX_CORPSES = 40
LW.MAX_NAMES = 5     -- different mob names per message
LW.NAME_BYTES = 36

LW.corpses = {}      -- [guid] = {at, name, mark = 0..3, q = best quality left, opened, gone}
LW.fresh = {}        -- [guid] = looks left (died, not known to have loot yet)
LW.looted = {}       -- [guid] = GetTime() when this character emptied it
LW.from = {}         -- [member id] = {at, total, quest, list = {{name, n, mark, q}}}
LW.why = {}          -- counters for the diagnose ("inst.lootPlain" = inside an instance)

local function Core() return ns.Core end
local function C() return ns.Compat end
local function now() return (G.GetTime and G.GetTime()) or 0 end
local function secret(v) return C().isSecret(v) end
local function after(sec, fn) if G.C_Timer and G.C_Timer.After then G.C_Timer.After(sec, fn) end end
local function count(key)
  local ok, inside = pcall(G.IsInInstance or function() end)
  key = ((ok and C().safe(inside)) and "inst." or "world.") .. key
  LW.why[key] = (LW.why[key] or 0) + 1
end
local function guarded(what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok and not LW.failed then LW.failed = true; Core().log("error", "loot panel " .. what .. ": " .. tostring(err)) end
end

-- ------------------------------------------------------------------ the option (Setup → Loot panel; on by default)
function LW.on()
  local db = Core().db
  return not (db and db.settings and db.settings.lootPanel == false)
end
local function refresh() if ns.LootPanel then ns.LootPanel.Refresh() end end
function LW.show()
  local db = Core().db
  local v = db and db.settings and db.settings.lootShow
  return LW.SHOW_BY[v] and v or "auto"
end
function LW.setShow(v)
  if not LW.SHOW_BY[v] then return false end
  Core().db.settings.lootShow = v ~= "auto" and v or nil
  Core().log("info", "loot panel shows: " .. v)
  refresh()
  return true
end
--- In a dungeon or raid with somebody from outside the squad in the group?
function LW.withRandoms()
  local ok, inside, kind = pcall(G.IsInInstance or function() end)
  if not ok or secret(inside) or secret(kind) or not inside or (kind ~= "party" and kind ~= "raid") then return false end
  return C().inParty() and not ns.Auto.squadOnlyGroup()
end
--- What counts right now: "auto" worked out.
function LW.showNow()
  local v = LW.show()
  if v == "auto" then return LW.withRandoms() and "quest" or "all" end
  return v
end

-- ------------------------------------------------------------------ the message (pure)
--- A mob name that can travel: no separators or control characters, cut between two characters.
function LW.cleanName(n)
  if type(n) ~= "string" or secret(n) then return "" end
  n = n:gsub("[|,;%c]", "")
  if #n > LW.NAME_BYTES then
    local cut = LW.NAME_BYTES
    while cut > 0 do local b = n:byte(cut + 1); if b < 128 or b >= 192 then break end cut = cut - 1 end
    n = n:sub(1, cut)
  end
  return n
end
-- Order in a message: quest item seen, quest item possible, can't tell, then the rest: not opened first, best quality
-- first. LW.filter counts on it: once an entry is hidden, everything after it is too.
local function rank(e) return e.mark == 2 and 30 or e.mark == 1 and 20 or e.mark == 3 and 10 or (e.q or 9) end
--- The corpses that count now, grouped by name: total, quest corpses, {{name, n, mark, q}}.
function LW.summary(t)
  t = t or now()
  local total, quest, by, list = 0, 0, {}, {}
  for _, c in pairs(LW.corpses) do
    if t - c.at >= LW.WAIT then
      total = total + 1
      if c.mark == 1 or c.mark == 2 then quest = quest + 1 end
      local q = c.mark == 0 and c.q or nil -- the quality only matters without a quest mark
      local key = c.mark .. (q or "-") .. (c.name or "")
      if not by[key] then by[key] = { name = c.name or "", n = 0, mark = c.mark, q = q }; list[#list + 1] = by[key] end
      by[key].n = by[key].n + 1
    end
  end
  table.sort(list, function(a, b) local x, y = rank(a), rank(b); if x ~= y then return x > y end return a.name < b.name end)
  return total, quest, list
end
function LW.encode(total, quest, list)
  local parts = {}
  for i = 1, math.min(#list, LW.MAX_NAMES) do parts[i] = list[i].name .. "," .. list[i].n .. "," .. list[i].mark .. "," .. (list[i].q or "") end
  return "L|" .. total .. "|" .. quest .. "|" .. table.concat(parts, ";")
end
local function num(s, lo, hi) local n = tonumber(s); if not n or n < lo or n > hi or n ~= math.floor(n) then return nil end return n end
--- A message as data, or nil, why. Every field is checked.
function LW.decode(text)
  if type(text) ~= "string" or secret(text) or #text > 255 then return nil, "bad text" end
  if text == "Q" then return { t = "Q" } end
  local a, b, rest = text:match("^L|(%d+)|(%d+)|([^|%c]*)$")
  local total, quest = num(a, 0, LW.MAX_CORPSES), num(b, 0, LW.MAX_CORPSES)
  if not (total and quest) or quest > total then return nil, "bad state" end
  local list = {}
  for e in rest:gmatch("[^;]+") do
    local name, n, mark, q = e:match("^([^,]*),(%d+),([0-3]),([0-8]?)$")
    n = num(n, 1, LW.MAX_CORPSES)
    if not n or #name > LW.NAME_BYTES or #list >= LW.MAX_NAMES then return nil, "bad entry" end
    list[#list + 1] = { name = name, n = n, mark = tonumber(mark), q = tonumber(q) }
  end
  if (total > 0) ~= (#list > 0) then return nil, "bad count" end
  return { t = "L", total = total, quest = quest, list = list }
end
--- What of a member's state the leader sees with a choice (LW.showNow): total, quest corpses, list; total 0 = no line.
function LW.filter(x, show)
  local min = LW.SHOW_BY[show] and LW.SHOW_BY[show][4]
  if show ~= "quest" and not min then return x.total, x.quest, x.list end
  local list, n, listed, last = {}, 0, 0, true
  for _, e in ipairs(x.list) do
    listed = listed + e.n
    last = e.mark > 0 or (min ~= nil and (e.q == nil or e.q >= min))
    if last then list[#list + 1] = e; n = n + e.n end
  end
  -- corpses beyond the names in the message: they come after the last name, so they are hidden when that one is
  if last then n = n + math.max(0, x.total - listed) end
  return n, x.quest, list
end

-- ------------------------------------------------------------------ sending (this character's own state)
local EMPTY = "L|0|0|"
LW.sent = nil        -- the last state sent
LW.sentAt = -1e9
local function send(msg, latest)
  if not C().inParty() then return false end
  local ok = C().sendAddon(LW.PREFIX, msg, (G.IsInRaid and G.IsInRaid()) and "RAID" or "PARTY", "loot panel", false, latest and { latest = latest } or nil)
  if ok then count("sent") end
  return ok
end
--- A squad member is in the party (nobody to tell otherwise: strangers' groups get no messages).
local function squadHere()
  local s, me = Core().me()
  for _, m in ipairs(s and s.members or {}) do if m ~= me and ns.Squad.unitOf(m) then return true end end
  return false
end
--- Send the state when it changed (force = also when not). The leader watches its own screen: it sends nothing.
--- In combat nothing goes out: nobody loots then, and the state after the fight says it all.
function LW.report(force)
  if not C().inParty() then LW.sent = nil; return false end
  if C().inCombat() then return false end
  local msg = EMPTY
  if LW.on() and not ns.Auto.isLeader() then msg = LW.encode(LW.summary()) end
  if msg == (LW.sent or EMPTY) and not force then return false end
  if not squadHere() then return false end
  if not send(msg, "loot") then return false end
  LW.sent, LW.sentAt = msg, now()
  return true
end

-- ------------------------------------------------------------------ this character's corpses
--- Has the corpse loot for this character? true / false, or nil and why: "nothing" (the client does not know the
--- corpse), "secret", "error" or "missing" (no such API).
function LW.hasLoot(guid)
  if type(G.CanLootUnit) ~= "function" then return nil, "missing" end
  local ok, has = pcall(G.CanLootUnit, guid)
  if not ok then return nil, "error" end
  if secret(has) then return nil, "secret" end
  if has == nil then return nil, "nothing" end
  return has == true or has == 1
end
local function readName(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, n = pcall(fn, ...)
  if not ok or secret(n) or type(n) ~= "string" or n == "" then return nil end
  return n
end
--- The mob's name: from the game, else QuestieDB by NPC id (read in game, nothing copied). "" = not known.
function LW.nameOf(guid)
  local n = readName(G.UnitNameFromGUID, guid)
  if not n and type(G.UnitTokenFromGUID) == "function" then
    local ok, unit = pcall(G.UnitTokenFromGUID, guid)
    if ok and not secret(unit) and type(unit) == "string" then n = readName(G.UnitName, unit) end
  end
  if not n then
    local L, id = G.LibQuestieDB, tonumber((guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)")))
    if id and type(L) == "table" and type(L.Npc) == "table" then n = readName(L.Npc.name, id) end
  end
  count(n and "named" or "unnamed")
  return LW.cleanName(n)
end
--- 1 when the mob drops an item an unfinished quest of this character needs (Questie's bag icon), 0 when Questie knows
--- of none, 3 when nobody can tell (no Questie, or it is not ready yet).
function LW.questMob(guid)
  local Q = G.Questie
  local api = type(Q) == "table" and Q.API
  if type(api) ~= "table" or not api.isReady or type(api.GetQuestObjectiveIconForUnit) ~= "function" then return 3 end
  local icon = readName(api.GetQuestObjectiveIconForUnit, guid)
  return icon and icon:lower():find("loot", 1, true) and 1 or 0
end
local function isMob(guid) return type(guid) == "string" and (guid:find("^Creature%-") or guid:find("^Vehicle%-")) ~= nil end

local function size(t) local n = 0; for _ in pairs(t) do n = n + 1 end return n end
local function schedule()
  if LW.ticking or not (next(LW.corpses) or next(LW.fresh)) then return end
  LW.ticking = true
  after(LW.TICK, function() LW.ticking = nil; guarded("tick", LW.tick) end)
end
function LW.add(guid)
  if LW.corpses[guid] or size(LW.corpses) >= LW.MAX_CORPSES then return end
  local at = LW.looted[guid]
  if at and now() - at < LW.JUST_LOOTED then return end
  LW.corpses[guid] = { at = now(), name = LW.nameOf(guid), mark = LW.questMob(guid) }
  LW.fresh[guid] = nil
  schedule()
end
function LW.remove(guid)
  LW.fresh[guid] = nil
  if not LW.corpses[guid] then return end
  LW.corpses[guid] = nil
  LW.report()
end
--- UNIT_LOOT: the game says this corpse has loot, or not any more.
function LW.onUnitLoot(guid, has)
  if secret(guid) then return count("lootSecret") end
  if not isMob(guid) then return end
  if secret(has) then count("lootHalfSecret"); LW.fresh[guid] = LW.TRIES; return schedule() end
  count(has and "lootYes" or "lootNo")
  if not has then return LW.remove(guid) end
  local mine, why = LW.hasLoot(guid)
  if mine == false then count("lootNotMine"); LW.fresh[guid] = LW.TRIES; return schedule() end
  if why then count("ask." .. why) end
  LW.add(guid)
end
--- UNIT_DIED: asked for a moment later (the loot is not there yet).
function LW.onDied(guid)
  if secret(guid) then return count("diedSecret") end
  if not isMob(guid) or LW.corpses[guid] or size(LW.fresh) >= LW.MAX_CORPSES then return end
  count("died")
  LW.fresh[guid] = LW.TRIES
  schedule()
end
--- Look at every corpse once: loot found, gone or looted.
function LW.tick()
  local t = now()
  for guid, left in pairs(LW.fresh) do
    -- an assignment to an existing key (nil included) is safe while pairs() runs; new corpses go to the other table
    local has, why = LW.hasLoot(guid)
    if has then count("diedYes"); LW.fresh[guid] = nil; LW.add(guid)
    elseif left <= 1 or why == "missing" then if why then count("ask." .. why) end LW.fresh[guid] = nil
    else LW.fresh[guid] = left - 1 end
  end
  for guid, c in pairs(LW.corpses) do
    local has, why = LW.hasLoot(guid)
    if has ~= nil then c.gone = nil elseif why == "nothing" then c.gone = c.gone or t end
    if has == false then count("cleared"); LW.corpses[guid] = nil
    elseif (c.gone and t - c.gone >= LW.GONE) or t - c.at >= LW.TTL then count("gone"); LW.corpses[guid] = nil
    elseif c.mark < 2 and not c.opened then c.mark = LW.questMob(guid) end
  end
  for guid, at in pairs(LW.looted) do if t - at > LW.JUST_LOOTED then LW.looted[guid] = nil end end
  LW.report(LW.sent ~= nil and LW.sent ~= EMPTY and t - LW.sentAt >= LW.REPEAT)
  schedule()
end

-- ------------------------------------------------------------------ the loot window (read only)
--- Is loot slot i a quest item? The game's own flag, else the item class (12 = Quest).
local function questSlot(i)
  if type(G.GetLootSlotInfo) == "function" then
    local r = { pcall(G.GetLootSlotInfo, i) }
    local flag, questID = r[8], r[9] -- r[1] = ok; [AFKLAR: Era fills these two]
    if r[1] and ((not secret(flag) and flag == true) or (not secret(questID) and type(questID) == "number" and questID > 0)) then return true end
  end
  local link = readName(G.GetLootSlotLink, i)
  local info = (G.C_Item and G.C_Item.GetItemInfoInstant) or G.GetItemInfoInstant
  if link and type(info) == "function" then
    local ok, _, _, _, _, _, class = pcall(info, link)
    return ok and not secret(class) and class == 12
  end
  return false
end
--- The quality of loot slot i (0 grey, 1 white, 2 green …), or nil when the game does not say.
local function slotQuality(i)
  if type(G.GetLootSlotInfo) ~= "function" then return nil end
  local r = { pcall(G.GetLootSlotInfo, i) } -- ok, icon, name, quantity, currencyID, quality
  local q = r[6]
  if not r[1] or secret(q) or type(q) ~= "number" or q < 0 or q > 8 or q ~= math.floor(q) then return nil end
  return q
end
local window          -- {slots = {[i] = {guids = {}, quest, q}}, seen = {[guid] = true}} while the loot window is open
function LW.onLootOpened()
  if type(G.GetLootSourceInfo) ~= "function" or type(G.GetNumLootItems) ~= "function" then return count("noSources") end
  local ok, n = pcall(G.GetNumLootItems)
  n = ok and not secret(n) and tonumber(n) or 0
  window = window or { slots = {}, seen = {} }
  for i = 1, n do
    if not window.slots[i] then
      local src = { pcall(G.GetLootSourceInfo, i) } -- ok, guid, quantity, guid, quantity, …
      local slot = { guids = {} }
      for j = 2, src[1] and #src or 0, 2 do
        local guid = src[j]
        if secret(guid) then count("sourceSecret") elseif isMob(guid) then slot.guids[#slot.guids + 1] = guid; window.seen[guid] = true end
      end
      if #slot.guids > 0 then slot.quest = questSlot(i); slot.q = slotQuality(i); window.slots[i] = slot end
    end
  end
end
function LW.onSlotCleared(i) if window and not secret(i) and window.slots[i] then window.slots[i].taken = true end end
--- The window closed: what this character left in it is still waiting; an emptied corpse is done.
function LW.onLootClosed()
  local w = window
  window = nil
  if not w then return end
  local left, best = {}, {} -- best quality left per corpse; false = one item's quality is not known
  for _, slot in pairs(w.slots) do
    if not slot.taken then
      for _, guid in ipairs(slot.guids) do
        left[guid] = math.max(left[guid] or 0, slot.quest and 2 or 0)
        if best[guid] ~= false then best[guid] = slot.q and math.max(best[guid] or 0, slot.q) or false end
      end
    end
  end
  for guid in pairs(w.seen) do
    if left[guid] then
      LW.add(guid)
      local c = LW.corpses[guid]
      if c then c.mark, c.q, c.opened = left[guid], best[guid] or nil, true; if left[guid] == 2 then count("questLeft") end end
    else
      LW.looted[guid] = now()
      LW.remove(guid)
    end
  end
  LW.report()
end

-- ------------------------------------------------------------------ receiving (data only, squad members in the party)
function LW.receive(prefix, text, _, sender)
  if prefix ~= LW.PREFIX then return end
  C().arrived(prefix, sender)
  if C().isMe(sender) then return end
  local m = ns.Auto.member(sender, true)
  if not m then
    count("dropped")
    if text == "Q" then return end -- a leader asks before this character has the squad: nothing lost, no log line
    return C().drop(prefix, sender, "not a squad member in your party (name not matched)")
  end
  local msg, why = LW.decode(text)
  if not msg then count("dropped"); return C().drop(prefix, sender, why) end
  count("received")
  if msg.t == "Q" then
    after(0.5, function() guarded("answer", LW.report, next(LW.corpses) ~= nil) end)
    return
  end
  LW.from[m.id] = msg.total > 0 and { at = now(), total = msg.total, quest = msg.quest, list = msg.list } or nil
  refresh()
  if msg.total > 0 then after(LW.STALE + 1, function() guarded("stale", refresh) end) end
end
--- What the leader's panel shows: {{m, total, quest, list}} in squad order, after the choice in Setup; empty on a
--- follower or with the option off.
function LW.rows()
  local out = {}
  if not LW.on() or not ns.Auto.isLeader() then return out end
  local s, me = Core().me()
  local show = LW.showNow()
  for _, m in ipairs(s and s.members or {}) do
    local x = LW.from[m.id]
    if x and now() - x.at > LW.STALE then LW.from[m.id] = nil; x = nil end
    if x and m ~= me and ns.Squad.unitOf(m) then
      local total, quest, list = LW.filter(x, show)
      if total > 0 then out[#out + 1] = { m = m, total = total, quest = quest, list = list } end
    end
  end
  return out
end

-- ------------------------------------------------------------------ switch, status, diagnose
--- The option changed (a click on Save, Use them or /wbx loot): start or stop watching, tell the leader.
function LW.apply()
  local f = LW.frame
  local on = LW.on()
  if f and on ~= LW.watching then
    LW.watching = on
    for _, ev in ipairs(LW.EVENTS) do pcall(on and f.RegisterEvent or f.UnregisterEvent, f, ev) end
  end
  if not on then
    LW.corpses, LW.fresh, LW.looted, window = {}, {}, {}, nil
    LW.report()
  end
  refresh()
end
function LW.set(v)
  if v then Core().db.settings.lootPanel = nil else Core().db.settings.lootPanel = false end
  Core().log("info", "loot panel " .. (v and "on" or "off"))
  LW.apply()
end
function LW.diag()
  local total, quest = LW.summary()
  return { on = LW.on(), show = LW.show(), showNow = LW.showNow(), leader = ns.Auto.isLeader(), waiting = total, quest = quest, shown = #LW.rows(), why = LW.why,
    api = { canLoot = type(G.CanLootUnit) == "function", nameFromGUID = type(G.UnitNameFromGUID) == "function",
      sources = type(G.GetLootSourceInfo) == "function", questie = type(G.Questie) == "table" and type(G.Questie.API) == "table" and G.Questie.API.isReady == true } }
end
--- "All loot", or with Automatic what it means here: "Automatic (now: all loot)".
function LW.showWords()
  local x = LW.SHOW_BY[LW.show()]
  return x[1] ~= "auto" and x[2] or (x[2] .. " (now: " .. LW.SHOW_BY[LW.showNow()][2]:lower() .. ")")
end
function LW.slash(rest)
  rest = (rest or ""):lower()
  local P = ns.LootPanel
  if rest == "on" or rest == "off" then LW.set(rest == "on")
  elseif LW.SHOW_BY[rest] then LW.setShow(rest)
  elseif rest == "reset" then if P then P.Reset() end
  elseif rest == "test" then
    if P then P.Sample() end
    Core().print("Loot panel: an example for " .. (P and P.SAMPLE_SECS or 0) .. " seconds. Drag it where you want it.")
    return
  end
  local total, quest = LW.summary()
  Core().print("Loot panel is " .. (LW.on() and "on" or "off") .. ", shows: " .. LW.showWords() .. ". This character: " .. total .. " corpse(s) with loot" ..
    (quest > 0 and (", " .. quest .. " for a quest") or "") .. ". /wbx loot on|off, /wbx loot auto|quest|all|white|green, /wbx loot test (drag it), /wbx loot reset.")
end

LW.EVENTS = { "UNIT_LOOT", "UNIT_DIED", "LOOT_OPENED", "LOOT_SLOT_CLEARED", "LOOT_CLOSED" }
local f = G.CreateFrame and G.CreateFrame("Frame") or nil
LW.frame = f
function LW.Init()
  if not f then return end
  local CI = G.C_ChatInfo
  local regp = (CI and CI.RegisterAddonMessagePrefix) or G.RegisterAddonMessagePrefix
  if regp then pcall(regp, LW.PREFIX) end
  for _, ev in ipairs({ "CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD" }) do pcall(f.RegisterEvent, f, ev) end
  LW.apply()
  -- after a /reload: the leader asks, a follower says what it has (nothing: the leader's old line goes away)
  after(6, function() guarded("login", function()
    if ns.Auto.isLeader() then if LW.on() and squadHere() then send("Q", "lootask") end else LW.report(true) end end) end)
end
if f then
  f:SetScript("OnEvent", function(_, event, a, b, c, d)
    if not Core().db then return end
    guarded(event, function()
      if event == "UNIT_LOOT" then LW.onUnitLoot(a, b)
      elseif event == "UNIT_DIED" then LW.onDied(a)
      elseif event == "LOOT_OPENED" then LW.onLootOpened()
      elseif event == "LOOT_SLOT_CLEARED" then LW.onSlotCleared(a)
      elseif event == "LOOT_CLOSED" then LW.onLootClosed()
      elseif event == "CHAT_MSG_ADDON" then LW.receive(a, b, c, d)
      elseif event == "PLAYER_REGEN_ENABLED" then LW.report()
      elseif event == "PLAYER_ENTERING_WORLD" then refresh() -- in or out of a dungeon: Automatic may show something else
      elseif event == "GROUP_ROSTER_UPDATE" then
        refresh()
        if next(LW.corpses) and not LW.rosterSoon then
          LW.rosterSoon = true
          after(3, function() LW.rosterSoon = nil; guarded("roster", LW.report, true) end)
        end
      end
    end)
  end)
end

return LW
