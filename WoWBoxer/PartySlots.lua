--[[ WoWBoxer – keep squad macros pointing at the right member (the owner, 1 Dec 2026: a deliberate exception to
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
local _, ns = ...
local PS = {}
ns.PartySlots = PS

local G = _G
local function Core() return ns.Core end
local function C() return ns.Compat end
local function S() return ns.State end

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
  if v then Core().cdb.keepUnits = nil else Core().cdb.keepUnits = false end
  Core().log("info", "keep party slots " .. (v and "on" or "off"))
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
    local p = ns.Team.peer(ahead.name)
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
  if L and not m.leader then r.leader = { name = L.name, unit = C().partyUnitOf(L.name) or "-" } end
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
