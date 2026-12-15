--[[ WoWBoxer – squad helpers for the Squad pages (docs/squad-overhaul.md §3): the live party, which unit holds the
  leader here, readiness per member, the key map ("same key, same job"), the levelling plan and the cheat sheet.
  Everything here only reads: the game (party units) and WoWBoxer's own data. Other clients' state comes from the
  display-only team messages (Team.lua). Nothing here acts for another client. ]]
local _, ns = ...
local SQ = {}
ns.Squad = SQ

local G = _G
local function Core() return ns.Core end
local function S() return ns.State end
local function C() return ns.Compat end

SQ.PARTY = { "party1", "party2", "party3", "party4" }
--- The key map columns: kit keys 1–8, the sequence keys, Follow and Assist.
SQ.KEYS = { { "K1", "1" }, { "K2", "2" }, { "K3", "3" }, { "K4", "4" }, { "K5", "5" }, { "K6", "6" }, { "K7", "7" }, { "K8", "8" },
  { "S1", "Seq" }, { "S2", "Heal" }, { "Follow", "Follow" }, { "Assist", "Assist" } }

local function unitName(u) local n = C().unitName(u); return type(n) == "string" and n or nil end

-- ------------------------------------------------------------------ the live party
--- {{name, cls, race, level, leader, unit, realm}} – realm only when another realm; this character first, then party1–4. Secret/unknown values are left out.
function SQ.partyInfo()
  local out = {}
  local function add(u)
    local name = unitName(u)
    if not name then return end
    local okc, _, file = pcall(G.UnitClass, u)
    local cls = okc and C().safe(file)
    cls = type(cls) == "string" and cls:lower() or nil
    if not (cls and S().validClass(cls)) then return end
    local okr, _, rfile = pcall(G.UnitRace, u)
    local race = okr and C().raceKey and C().raceKey(C().safe(rfile)) or nil
    local okl, lvl = pcall(G.UnitLevel, u)
    local okg, lead = pcall(G.UnitIsGroupLeader or function() return false end, u)
    local okn, _, realm = pcall(G.UnitName, u)
    realm = okn and C().safe(realm) or nil
    realm = type(realm) == "string" and realm:gsub("%s", "") or nil
    out[#out + 1] = { name = C().baseName(name) or name, cls = cls, race = race, level = okl and tonumber(C().safe(lvl)) or nil,
      leader = okg and C().safe(lead) == true or false, unit = u, realm = (realm and realm ~= "") and realm or nil }
  end
  add("player")
  for _, u in ipairs(SQ.PARTY) do add(u) end
  -- no group leader known (solo or old API): this character leads
  local any = false
  for _, x in ipairs(out) do if x.leader then any = true end end
  if not any and out[1] then out[1].leader = true end
  return out
end

--- The name of a party unit with its realm part ("Yast And" on Forever, "Yast RealmB" on Era), or nil.
local function unitFull(u)
  local ok, n, realm = pcall(G.UnitName, u)
  if not ok then return nil end
  n, realm = C().safe(n), C().safe(realm)
  if type(n) ~= "string" or n == "" then return nil end
  if type(realm) == "string" and realm ~= "" and not n:find(" ", 1, true) then return n .. " " .. realm end
  return n
end
SQ.unitFull = unitFull
--- Which party unit holds `x` on this client (a name, or a member: its realm then tells two of the same name apart),
--- or nil. Returns unit, ambiguous. Two party members of that name and no realm saved: the one that no other member
--- of the squad (`members`, default this character's squad) names exactly.
function SQ.unitOf(x, members)
  if type(x) ~= "table" then return C().partyUnitOf(x) end
  local u, amb = C().partyUnitOf(x)
  if not amb then return u, false end
  if not members then local s = Core().me(); members = s and s.members or {} end
  local free = {}
  for _, pu in ipairs(SQ.PARTY) do
    local k = C().fullKey(unitFull(pu))
    if k and C().nameScore(k, x.name) > 0 then
      local claimed = false
      for _, o in ipairs(members) do if o ~= x and C().fullKey(o.name, o.realm) == k then claimed = true end end
      if not claimed then free[#free + 1] = pu end
    end
  end
  if #free == 1 then return free[1], false end
  return u, true
end

--- Old squads hold only the first name ("Rip"); Forever names are two-part ("Rip And"). A member whose first name
--- matches exactly one character here (this one or a party unit) with a full name gets that full name, so /invite
--- and every later match use it. WoWBoxer data only (no macro, bar or game setting changes). Returns how many.
function SQ.learnNames(s)
  s = s or Core().me()
  if not s then return 0 end
  local live = {}
  local pn = C().playerName()
  if pn then live[#live + 1] = C().baseName(pn) end
  for _, u in ipairs(SQ.PARTY) do local n = C().baseName(unitName(u)); if n then live[#live + 1] = n end end
  local n = 0
  for _, m in ipairs(s.members or {}) do
    if not C().isFullName(m.name) then
      local hit, hits = nil, 0
      for _, x in ipairs(live) do if C().isFullName(x) and C().sameName(m.name, x) then hit, hits = x, hits + 1 end end
      local taken = false
      for _, o in ipairs(s.members) do if o ~= m and hit and C().nameKey(o.name) == C().nameKey(hit) then taken = true end end
      if hits == 1 and not taken and #hit <= 24 then
        Core().log("info", "name: " .. m.name .. " is " .. hit .. " in the game – saved the full name")
        m.name, m.realm = hit, nil -- the surname is in the name now
        n = n + 1
      end
    end
  end
  return n
end

--- This character follows and the leader is in another party slot here: the unit to use instead, or nil.
function SQ.unitHint()
  local s, m = Core().me()
  if not m or m.leader or m.unit == "focus" or not C().inParty() then return nil end
  local L = S().leaderOf(s)
  local u = L and SQ.unitOf(L)
  if u and u ~= m.unit then return u, L end
  return nil
end

--- Follow (line) for this character: unit, ahead, how (docs/follow-line.md). how = "leader" (first follower: the
--- leader's unit), "party" (the member ahead found in the party here), "saved" (not found: the last saved slot) or
--- "fallback" (nothing saved: follows the leader). Only reads the game; nothing is saved here.
function SQ.lineFor(s, m)
  if not (s and m) or m.leader then return nil end
  local ahead = S().aheadOf(s, m)
  if not ahead then return nil end
  if ahead.leader then return m.unit, ahead, "leader" end
  local u = C().inParty() and SQ.unitOf(ahead) or nil
  if u then return u, ahead, "party" end
  if m.lineUnit then return m.lineUnit, ahead, "saved" end
  return m.unit, ahead, "fallback"
end
--- The member ahead is in another party slot than the saved one: the slot to use, the member ahead (or nil).
function SQ.lineHint()
  local s, m = Core().me()
  local u, ahead, how = SQ.lineFor(s, m)
  if how == "party" and m.lineUnit and u ~= m.lineUnit then return u, ahead end -- a reshuffle after a saved slot
  return nil
end

-- ------------------------------------------------------------------ readiness of this character (sent to the others)
--- {keys = keys to create/update/place, unit = 1 ok / 0 wrong / 2 unknown, helpers = 1 when Follow/Assist are on a bar
--- (or not needed), cvars = game settings still to change}
function SQ.myReady(ctx)
  ctx = ctx or Core().compute()
  local s, m = Core().me()
  if not (ctx and m) then return nil end
  local r = { keys = ctx.macros.changes + ctx.bars.changes, unit = 2, helpers = 1, cvars = 0 }
  if m.leader then r.unit = 1
  elseif m.unit ~= "focus" and C().inParty() then
    local L = S().leaderOf(s)
    r.unit = (L and SQ.unitOf(L) == m.unit) and 1 or 0
  end
  for _, b in ipairs(ctx.bars.items) do
    if (b.name == "WBX Follow" or b.name == "WBX Assist") and b.status ~= "placed" then r.helpers = 0 end
  end
  local plan = Core().cvarPlan(Core().cdb.importCVars)
  for _, c in ipairs(plan) do if c.status == "change" then r.cvars = r.cvars + 1 end end
  return r
end

--- A follower whose damage macros do not take the leader's target (#help 1 Dec, MetaMikeVR: "followers do not
--- auto select my leader's target"): {short, text, fix = {label, fn}} or nil. Two causes: "Take the leader's target"
--- is off for this character, or the macros in the game are older than WoWBoxer's (the orange dot: Update macros).
--- A follower that takes itself for the leader is the squad mismatch guard (Team.mismatch).
function SQ.assistHint(ctx)
  local s, m = Core().me()
  if not (s and m) or m.leader or #s.members < 2 then return nil end
  if m.assist == false then
    return { short = "leader's target off", text = "Take the leader's target is off for " .. m.name .. ", so its damage macros keep its own target " ..
      "(no /assist line). Turn it on (book: extra lines, or Squad: Edit squad) and press Update macros." }
  end
  ctx = ctx or Core().compute()
  if not (ctx and ctx.macros) then return nil end
  local n = 0
  for _, it in ipairs(ctx.macros.items) do
    if it.status == "update" and type(it.body) == "string" and it.body:find("/assist ", 1, true) and not tostring(it.old or ""):find("/assist ", 1, true) then
      n = n + 1
    end
  end
  if n == 0 then return nil end
  return { short = "no /assist yet", text = n .. (n == 1 and " damage macro here does" or " damage macros here do") .. " not take the leader's target yet " ..
    "(orange dot in the book): press Update macros.", fix = { label = "Update macros", fn = function() Core().sync({}) end } }
end

--- One row per member: {m, me, inParty, signal, level, ready={…}|nil, version}. Other members from team messages.
function SQ.readiness()
  local s, me = Core().me()
  local out = {}
  if not me then return out end
  local TM = ns.Team
  for _, m in ipairs(s.members) do
    local row = { m = m, me = m == me }
    if m == me then
      row.inParty, row.signal, row.level, row.ready, row.version = C().inParty() or #s.members == 1, true, C().playerLevel(), SQ.myReady(), TM.version()
    else
      row.inParty = SQ.unitOf(m) ~= nil
      local p = TM.peer(m)
      row.signal = p ~= nil
      if not p and TM.why then row.why = TM.why(m) end
      row.level = p and p.level or m.level
      row.ready = p and p.ready or nil
      row.version = p and p.version or nil
      row.st = p
    end
    out[#out + 1] = row
  end
  return out
end

-- ------------------------------------------------------------------ key map: same key, same job
--- {cols = SQ.KEYS, rows = {{m, cells = {[key] = {label, icon}|false}}}, gaps = n}
function SQ.keyMap(s)
  local rows, gaps = {}, 0
  for _, m in ipairs(s and s.members or {}) do
    local cells = {}
    for _, d in ipairs(ns.Macros.desired(m, m.level, {})) do
      cells[d.key] = { label = d.label, icon = ns.Book and ns.Book.iconFor(d, d) or nil }
    end
    for _, k in ipairs(SQ.KEYS) do if not cells[k[1]] then cells[k[1]] = false end end
    rows[#rows + 1] = { m = m, cells = cells }
  end
  -- a gap: a kit key some members have and others not
  for _, k in ipairs(SQ.KEYS) do
    local any, missing = false, 0
    for _, r in ipairs(rows) do if r.cells[k[1]] then any = true else missing = missing + 1 end end
    if any and k[1]:match("^K") then gaps = gaps + missing end
  end
  return { cols = SQ.KEYS, rows = rows, gaps = gaps }
end

--- The key map as plain text for a cheat sheet (copy with Ctrl+C).
function SQ.cheatSheet(s)
  local map = SQ.keyMap(s)
  local lines = { "WoWBoxer squad \"" .. (s and s.name or "?") .. "\" – same key, same job" }
  for _, k in ipairs(map.cols) do
    local parts = {}
    for _, r in ipairs(map.rows) do
      local c = r.cells[k[1]]
      if c then parts[#parts + 1] = r.m.name .. ": " .. c.label end
    end
    if #parts > 0 then lines[#lines + 1] = (k[2]:match("^%d$") and ("Key " .. k[2]) or k[2]) .. " – " .. table.concat(parts, " · ") end
  end
  return table.concat(lines, "\n")
end

-- ------------------------------------------------------------------ levelling plan
--- The next level at which the member learns something new at the trainer: level, {names} (or nil).
function SQ.nextTrainer(m)
  local K = ns.Kit
  for L = (m.level or 1) + 1, ns.Engine.maxLevel() do
    local names = {}
    for _, s in ipairs(K.spellsOf(m)) do
      if s.gate ~= "talent" and s.gate ~= "racial" and s.action ~= "passive" then
        local new = s.level == L
        if not new then for _, r in ipairs(s.ranks or {}) do if r.l == L and s.level < L then new = true end end end
        if new and #names < 3 then names[#names + 1] = s.name end
      end
    end
    if #names > 0 then return L, names end
  end
  return nil
end

--- The member's next talent point from the guide: {level, name} or nil.
function SQ.nextTalent(m)
  local K, E = ns.Kit, ns.Engine
  local order = K.plan(m)
  local T = K.tree(m.cls)
  local have = E.pointsAt(m.level or 1, m.talented)
  local k = order[have + 1]
  if not (k and T and T.byKey[k]) then return nil end
  return { level = E.levelForPoint(have, m.talented), name = T.byKey[k].n }
end

-- ======================================================================== party slots
--[[ (was PartySlots.lua; in Squad.lua so a /reload loads it – a new TOC file needs a game restart)
  WoWBoxer – keep squad macros pointing at the right member (the owner, 1 Dec 2026: a deliberate exception to
  CLAUDE.md hard rule 4, docs/automation-policy.md "Party slots").
  Party units (party1–4) differ per window and change when the party is formed in another order. Every squad macro
  carries one (Follow, Follow leader, Assist, Target, Focus, and /assist / @partyNtarget lines in damage macros), and a
  macro body used to change only after an Update click – until then a window followed or assisted the wrong member.
  "Keep squad macros on the right member" (on by default, per character): when the party order changes, WoWBoxer edits
  the bodies of its OWN existing WBX macros whose only difference from what they should be now is a party unit:
  - only macros that already exist (never creates, never deletes), same name, icon, bar button and keybind;
  - only out of combat (Core.whenSafe queues it until combat ends);
  - only units that hold a squad member in the party;
  - one chat line ("Party order changed: Follow and Assist now use party2 (Rip).").
  Off: a popup names who the macros point at now and offers Fix now. Holding Shift does not apply here.
  Also writes WoWBoxerDB.diag[char].partyMap (read-only) on login and on every roster change; read_log.py prints it. ]]
do
local PS = {}
ns.PartySlots = PS


PS.LABEL = "Keep squad macros on the right member"
PS.SHORT = "Keep party slots"
PS.TIP = "On: when the party is formed in another order, WoWBoxer changes the party slot (party1–4) in its own squad macros " ..
  "(Follow, Assist, Target and the leader's target in damage macros) so they point at the right member again. Same macros, " ..
  "buttons and keybinds; only out of combat; one chat line. Off: a popup asks first."
PS.QUEUE_LABEL = "Party order changed"
PS.WAIT = 1     -- seconds after a roster change (several fire at once)
PS.HIST_MAX = 12

-- ------------------------------------------------------------------ the option
function PS.on() local cdb = Core().cdb; return not (cdb and cdb.keepUnits == false) end
function PS.set(v)
  local was = Core().cdb.keepUnits ~= false
  if v then Core().cdb.keepUnits = nil else Core().cdb.keepUnits = false end
  Core().log("info", "keep party slots " .. (v and "on" or "off"))
  -- a tick in Setup is a draft: the check runs after Save (Draft.lua)
  if ns.Draft and ns.Draft.defer("keepUnits", was, v and true or false, function() if PS.on() then PS.check("option on") end end, "Keep party slots") then return end
  if v then PS.check("option on") end
end

-- ------------------------------------------------------------------ party units in a macro body
--- The party units in a body, in order ("party2", "party3" …; "@party2target" counts as party2).
function PS.units(body)
  local out = {}
  for u in tostring(body or ""):gmatch("party%d") do out[#out + 1] = u end
  return out
end
local function norm(body) return (tostring(body or ""):gsub("party%d", "party#")) end
PS.norm = norm

--- The name of a party unit as the game gives it, with the realm part ("Rip And" on Forever, where the second part
--- comes as the realm), or nil.
function PS.who(u)
  local ok, n, realm = pcall(G.UnitName, u)
  if not ok then return nil end
  n, realm = C().safe(n), C().safe(realm)
  if type(n) ~= "string" or n == "" then return nil end
  if type(realm) == "string" and realm ~= "" then return n .. " " .. realm end
  return n
end
--- The squad member a party unit holds here, or nil.
function PS.memberAt(s, u)
  local n = PS.who(u)
  if not (s and n) then return nil end
  local best = C().findByName(s.members or {}, n)
  if best then return best end
  return C().findByName(s.members or {}, C().unitName(u))
end

-- ------------------------------------------------------------------ what is out of place
--- The WBX macros whose body differs from what it should be ONLY in party units:
--- {{item = plan item, moves = {{from, to}}}}. Only units that hold a squad member in the party count.
function PS.changes(ctx, s)
  local out = {}
  if not (ctx and ctx.macros) then return out end
  s = s or ctx.squad
  for _, it in ipairs(ctx.macros.items) do
    if it.status == "update" and it.old and it.old ~= it.body and norm(it.old) == norm(it.body) then
      local a, b = PS.units(it.old), PS.units(it.body)
      local moves, ok = {}, true
      for i = 1, #b do
        if a[i] ~= b[i] then
          if not PS.memberAt(s, b[i]) then ok = false end
          moves[#moves + 1] = { from = a[i], to = b[i] }
        end
      end
      if ok and #moves > 0 then out[#out + 1] = { item = it, moves = moves } end
    end
  end
  return out
end

local HELPER = { Follow = "Follow", FollowLead = "Follow leader", Assist = "Assist", Target = "Target leader", Focus = "Focus", Wand = "Wand",
  PetBack = "Pet back" }
local function join(list)
  if #list <= 1 then return list[1] or "" end
  return table.concat(list, ", ", 1, #list - 1) .. " and " .. list[#list]
end
--- Groups the changes by a unit ("to" = the new unit, "from" = the old one): {{unit, labels = {…}, plural}} in a
--- stable order (helpers first, in the macro order, then the count of other macros).
function PS.groups(changes, side)
  local by, order = {}, {}
  for _, c in ipairs(changes) do
    local seen = {}
    for _, mv in ipairs(c.moves) do
      local u = mv[side]
      if u and not seen[u] then
        seen[u] = true
        local g = by[u]
        if not g then g = { unit = u, helpers = {}, other = 0 }; by[u] = g; order[#order + 1] = g end
        local h = HELPER[c.item.key]
        if h then g.helpers[#g.helpers + 1] = h else g.other = g.other + 1 end
      end
    end
  end
  table.sort(order, function(x, y) return x.unit < y.unit end)
  for _, g in ipairs(order) do
    g.labels = {}
    for _, h in ipairs(g.helpers) do g.labels[#g.labels + 1] = h end
    if g.other > 0 then g.labels[#g.labels + 1] = g.other .. (g.other == 1 and " damage macro" or " damage macros") end
    g.plural = #g.labels > 1 or g.other > 1
  end
  return order
end
--- "Party order changed: Follow now uses party3 (Rap); Assist and 4 damage macros now use party2 (Rip)."
function PS.fixedLine(changes, s)
  local parts = {}
  for _, g in ipairs(PS.groups(changes, "to")) do
    local m = PS.memberAt(s, g.unit)
    parts[#parts + 1] = join(g.labels) .. (g.plural and " now use " or " now uses ") .. g.unit .. " (" .. (m and m.name or "?") .. ")"
  end
  return "Party order changed: " .. table.concat(parts, "; ") .. "."
end
--- "The party order changed: Follow and Assist point at Rup."
function PS.askLine(changes)
  local parts = {}
  for _, g in ipairs(PS.groups(changes, "from")) do
    local n = C().unitName(g.unit)
    parts[#parts + 1] = join(g.labels) .. (g.plural and " point at " or " points at ") .. (n and C().baseName(n) or ("an empty slot (" .. g.unit .. ")"))
  end
  return "The party order changed: " .. table.concat(parts, "; ") .. "."
end
local function sigOf(changes)
  local p = {}
  for _, c in ipairs(changes) do p[#p + 1] = c.item.name .. "=" .. c.item.body end
  return table.concat(p, "|")
end

-- ------------------------------------------------------------------ check and fix
--- Edit the out-of-place macros now (out of combat). Returns how many were changed.
function PS.fix(reason)
  if C().inCombat() then return 0 end
  Core().saveLineUnit()
  local ctx = Core().compute()
  local s = Core().me()
  local ch = PS.changes(ctx, s)
  if #ch == 0 then return 0 end
  local items = {}
  for _, c in ipairs(ch) do
    local it = c.item
    -- the macro keeps its own icon; only the body changes
    items[#items + 1] = { name = it.name, status = "update", body = it.body, icon = it.oldIcon or it.icon, gameName = it.gameName }
  end
  local res = ns.Macros.apply({ items = items })
  local done = {}
  for _, n in ipairs(res.changed) do done[n] = true end
  local okList = {}
  for _, c in ipairs(ch) do if done[c.item.name] then okList[#okList + 1] = c end end
  for _, f in ipairs(res.failed) do Core().log("error", "party slots: macro " .. tostring(f.name) .. ": " .. tostring(f.err)) end
  if #okList > 0 then
    local line = PS.fixedLine(okList, s)
    Core().print(line)
    Core().log("info", "party slots (" .. tostring(reason) .. "): " .. line)
  end
  PS.asked = nil
  Core().changed()
  PS.write("fixed")
  return #okList
end

--- After a roster change or at login: are WBX macros pointing at the wrong member? Fix them (option on, out of
--- combat or queued until combat ends) or ask once (option off). Returns how many macros are out of place.
function PS.check(reason)
  local s, m = Core().me()
  if not (s and m) or not C().inParty() then return 0 end
  local ctx = Core().compute()
  local ch = PS.changes(ctx, s)
  if #ch == 0 then PS.asked = nil; return 0 end
  if PS.on() then
    Core().whenSafe(PS.QUEUE_LABEL, function() PS.fix(reason) end)
    return #ch
  end
  local sig = sigOf(ch)
  if PS.asked == sig then return #ch end
  PS.asked = sig
  Core().log("info", "party slots (" .. tostring(reason) .. "): asked – " .. PS.askLine(ch))
  if ns.UI and ns.UI.Popup then
    ns.UI.Popup(PS.askLine(ch) .. " Fix now?", {
      { "Fix now", function() Core().whenSafe(PS.QUEUE_LABEL, function() PS.fix("popup") end) end,
        "Changes the party slot in those WoWBoxer macros. Same macros, buttons and keybinds." },
      { "Not now", function() end, "Leaves the macros as they are. Update macros in the book fixes them too." } })
  else
    Core().print(PS.askLine(ch) .. " Open |cffffd100/wbx|r and press Update macros.")
  end
  return #ch
end

-- ------------------------------------------------------------------ the follow line
--- Is the member ahead able to lead the line? "ok", "dead", "offline", "far" (out of follow range), "notFollowing"
--- (its team status says so), "missing" (not in the party) or nil (unknown). Only reads the game.
function PS.aheadState(u, ahead, how)
  if not (u and ahead) then return nil end
  if how ~= "party" and how ~= "leader" then return "missing" end
  local okc, con = pcall(G.UnitIsConnected or function() return true end, u)
  if okc and C().safe(con) == false then return "offline" end
  local okd, dead = pcall(G.UnitIsDeadOrGhost or function() return false end, u)
  if okd and C().safe(dead) == true then return "dead" end
  if G.CheckInteractDistance and not C().inCombat() then
    local okr, near = pcall(G.CheckInteractDistance, u, 4)
    near = okr and C().safe(near)
    if okr and not near then return "far" end
  end
  if not ahead.leader and ns.Team and ns.Team.peer then
    local p = ns.Team.peer(ahead)
    if p and p.follow == 0 and p.combat == 0 then return "notFollowing" end
  end
  return "ok"
end
PS.AHEAD_WHY = { dead = "is dead", offline = "is offline", far = "is out of follow range", notFollowing = "is not following",
  missing = "is not in your party" }
PS.CHAIN_HINT = "Follow (line) follows the member ahead; when that member is dead, not following or out of range, the line breaks here – press Follow leader."

-- ------------------------------------------------------------------ diagnose (read-only)
--- {party = {party1 = "Rip And" …}, me, unit, lineUnit, leader, ahead, macros = {{name, units, who, want, wantWho, ok}},
--- mismatch = n}: each WBX macro with a party unit, the units in its body in the game, who they are now, and the
--- units it should have.
function PS.diag()
  local s, m = Core().me()
  local r = { at = G.time and G.time() or 0, inParty = C().inParty() and true or false, on = PS.on(), party = {}, macros = {}, mismatch = 0 }
  for i = 1, 4 do local u = "party" .. i; r.party[u] = PS.who(u) or "-" end
  if not (s and m) then return r end
  r.me, r.unit, r.lineUnit, r.leaderMe = m.name, m.unit, m.lineUnit, m.leader and true or false
  local L = S().leaderOf(s)
  if L and not m.leader then r.leader = { name = L.name, unit = SQ.unitOf(L) or "-" } end
  local lu, ahead, how = ns.Squad.lineFor(s, m)
  if ahead then r.ahead = { name = ahead.name, unit = lu, how = how, state = PS.aheadState(lu, ahead, how) } end
  local want, gameOf = {}, {}
  local okC, ctx = pcall(Core().compute)
  if okC and ctx then
    for _, d in ipairs(ctx.desired) do want[d.name] = d.body end
    for _, it in ipairs(ctx.macros.items) do gameOf[it.gameName or it.name] = it.name end
  end
  local function whoList(units)
    local n = {}
    for _, u in ipairs(units) do n[#n + 1] = PS.who(u) or "-" end
    return table.concat(n, ",")
  end
  local list = {}
  for _, x in ipairs(C().characterMacros()) do list[#list + 1] = x end
  for _, x in ipairs(C().accountMacros()) do if gameOf[x.name] then list[#list + 1] = x end end
  for _, x in ipairs(list) do
    local key = gameOf[x.name] or x.name
    if ns.Rules.isOurs(key) then
      local have, wb = PS.units(x.body), want[key]
      local wu = wb and PS.units(wb) or nil
      if #have > 0 or (wu and #wu > 0) then
        local e = { name = key, units = table.concat(have, ","), who = whoList(have) }
        if wu then
          e.want, e.wantWho = table.concat(wu, ","), whoList(wu)
          e.ok = e.units == e.want
          if not e.ok then r.mismatch = r.mismatch + 1 end
        end
        r.macros[#r.macros + 1] = e
      end
    end
  end
  table.sort(r.macros, function(a, b) return a.name < b.name end)
  return r
end
--- Store the diagnose in WoWBoxerDB.diag[char].partyMap (+ a short history of party orders).
function PS.write(reason)
  local db = Core().db
  if not (db and Core().charKey) then return end
  local ok, d = pcall(PS.diag)
  if not ok then Core().log("error", "partyMap: " .. tostring(d)); return end
  d.reason = reason
  db.diag = type(db.diag) == "table" and db.diag or {}
  local dg = db.diag[Core().charKey] or {}
  db.diag[Core().charKey] = dg
  dg.partyMap = d
  local hist = type(dg.partyHist) == "table" and dg.partyHist or {}
  local p = {}
  for i = 1, 4 do p[#p + 1] = d.party["party" .. i] end
  hist[#hist + 1] = string.format("%d %s: %s | unit %s line %s | mismatch %d", d.at, tostring(reason), table.concat(p, ", "),
    tostring(d.unit), tostring(d.lineUnit), d.mismatch)
  while #hist > PS.HIST_MAX do table.remove(hist, 1) end
  dg.partyHist = hist
end

-- ------------------------------------------------------------------ events
local frame
local pending = false
function PS.onRoster()
  if pending then return end
  pending = true
  local function run()
    pending = false
    PS.write("roster")
    local ok, err = pcall(PS.check, "roster")
    if not ok then Core().log("error", "party slots: " .. tostring(err)) end
  end
  if G.C_Timer and G.C_Timer.After then G.C_Timer.After(PS.WAIT, run) else run() end
end
function PS.Init()
  if frame then return end
  frame = G.CreateFrame("Frame")
  pcall(frame.RegisterEvent, frame, "GROUP_ROSTER_UPDATE")
  frame:SetScript("OnEvent", function() PS.onRoster() end)
  local function login()
    PS.write("login")
    local ok, err = pcall(PS.check, "login")
    if not ok then Core().log("error", "party slots: " .. tostring(err)) end
  end
  if G.C_Timer and G.C_Timer.After then G.C_Timer.After(4, login) else login() end
end
end

return SQ
