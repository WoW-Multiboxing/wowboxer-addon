-- What the player chose stays chosen (owner, 2 Dec 2026: "is the wand still off after a relog / level-up / Import?").
-- A: Import from the leader keeps this character's own member choices (extra lines, assist, own macros, sequence).
-- B: every choice survives /reload, relog, a level-up update, the party-slot re-point, Copy settings and Import; a
--    level-up update never renames, deletes or recreates a WBX macro (its bar button and keybind stay); the
--    diag.persist snapshot written at logout is compared at the next login.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local INFO = {
  Belli = { class = "WARRIOR", race = "Orc", level = 20 },
  Rup = { class = "PRIEST", race = "Scourge", level = 20 },
  Rap = { class = "MAGE", race = "Scourge", level = 20 },
}
local function client(name, party, opts)
  opts = opts or {}
  local p, pi = {}, {}
  for i, n in ipairs(party) do p["party" .. i] = n; pi["party" .. i] = INFO[n] end
  local W = Mock.new(H, { name = name, class = INFO[name].class, race = INFO[name].race, level = opts.level or 20, party = p, partyInfo = pi })
  if opts.db then W.env.WoWBoxerDB, W.env.WoWBoxerCharDB = opts.db, opts.cdb end
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  local cls = INFO[name].class:lower()
  for _, s in ipairs(ns.Data.spells[cls]) do if s.level <= (opts.level or 20) and s.gate ~= "talent" then W.known[s.name] = true end end
  return W, ns
end
local function squad(ns, opts)
  opts = opts or {}
  local S = ns.State
  local s = S.newSquad({ id = "sBelli", name = "Belli", members = {
    { id = "mBelli", name = "Belli", cls = "warrior", race = "orc", role = "tank", leader = true },
    { id = "mRup", name = "Rup", cls = "priest", race = "undead", role = opts.rupRole or "healer", unit = "party1", seq = opts.rupSeq },
    { id = "mRap", name = "Rap", cls = "mage", race = "undead", role = "ranged", unit = "party1", seq = opts.rapSeq } } })
  ns.Core.db.squads = { s }; ns.Core.db.active = s.id
  ns.Core.cdb.guide = "done"
  return s
end
local function errors(ns)
  local n = {}
  for _, e in ipairs(ns.Core.db.log) do if e.l == "error" then n[#n + 1] = e.m end end
  return table.concat(n, " | ")
end
local OWN = {
  { id = "c1", name = "Heal up", kind = "priority", aim = "help", steps = { "Renew", "Lesser Heal" } },
  { id = "c2", name = "Dots", kind = "sequence", aim = "harm", steps = { "Shadow Word: Pain", "Smite" } },
  { id = "c3", name = "Shield", kind = "priority", aim = "help", steps = { "Power Word: Shield" } },
}

-- ------------------------------------------------------------------ A: Import keeps this character's own choices
do
  local WL, nsL = client("Belli", { "Rup", "Rap" })
  squad(nsL, { rapSeq = "simple" }) -- the leader chose Rap's sequence: that part of the import must arrive
  -- the leader's copy of Rup is stale: no own macros, wand on, Take the leader's target on, no sequence
  local str = nsL.Core.exportString()

  local WF, nsF = client("Rup", { "Belli", "Rap" })
  squad(nsF, { rupSeq = "advanced" })
  local Core = nsF.Core
  local _, me = Core.me()
  me.customSeq = nsF.State.cleanCustom(OWN)
  Core.setLine("wand", false)
  Core.setLine("assist", false)
  me.seqTarget = true
  Core.setKeyLine("WBX K2", "wand", true) -- one macro's own choice (per character, never in the string)
  local res = Core.importString(str)
  H.ok(res ~= nil, "A: the leader's string imports")
  local m = Core.applyImport(res)
  H.eq(m and m.name, "Rup", "A: still Rup after the import")
  H.eq(m and m.lines and m.lines.wand, false, "A: the wand stays off (all macros)")
  H.eq(m and m.assist, false, "A: Take the leader's target stays off")
  H.eq(#(m and m.customSeq or {}), 3, "A: the 3 own macros stay")
  H.eq(m and m.customSeq[2].name, "Dots", "A: own macro names stay")
  H.eq(m and m.seq, "advanced", "A: the sequence choice stays")
  H.eq(m and m.seqTarget, true, "A: the sequence target choice stays")
  H.eq(m and m.unit, "party1", "A: the leader unit is this character's own view")
  H.eq(Core.cdb.keyLines and Core.cdb.keyLines["WBX K2"] and Core.cdb.keyLines["WBX K2"].wand, true, "A: one macro's own choice stays")
  local rap
  for _, x in ipairs(Core.me().members) do if x.name == "Rap" then rap = x end end
  H.eq(rap and rap.seq, "simple", "A: the other members come from the import")
  local kept = false
  for _, e in ipairs(Core.db.log) do if e.m:find("import: kept this character's own", 1, true) then kept = true end end
  H.ok(kept, "A: the log says what was kept")
  H.eq(errors(nsF), "", "A: no errors")

  -- a character that is new to the squad takes what the leader sent (nothing of its own to keep)
  local WN, nsN = client("Rap", { "Belli", "Rup" })
  local mN = nsN.Core.applyImport(nsN.Core.importString(str))
  H.eq(mN and mN.name, "Rap", "A: a new character finds itself")
  H.eq(mN and mN.seq, "simple", "A: and takes the leader's choices for it")
end

-- ------------------------------------------------------------------ B: every choice survives
--- Log out and in again with the same SavedVariables, macros, action bars, key bindings and spells (a relog or /reload).
local function relog(W, name, party, level)
  for _ = 1, 3 do W.flush() end
  W.fire("PLAYER_LOGOUT")
  local W2, ns2 = client(name, party, { db = W.env.WoWBoxerDB, cdb = W.env.WoWBoxerCharDB, level = level })
  W2.char, W2.acc, W2.actions, W2.bindings = W.char, W.acc, W.actions, W.bindings
  for k, v in pairs(W.known) do W2.known[k] = v end
  W2.player.level = W.player.level
  ns2.Core.scanBars()
  for _ = 1, 3 do W2.flush() end -- the login timers: offer, selftest (persist compared), login checks
  return W2, ns2
end
local function macroIds(W)
  local t = {}
  for _, m in ipairs(W.char) do if m.name:sub(1, 3) == "WBX" then t[m.name] = m.seq end end
  for _, m in ipairs(W.acc) do if m.name:sub(1, 3) == "WBX" then t[m.name] = m.seq end end
  return t
end
--- every path of snapshot a is in b with the same value (b may have more: new macros after a level-up)
local function kept(a, b, label, allow)
  local bad = {}
  for k, v in pairs(a) do
    if b[k] ~= v and not (allow and allow(k)) then bad[#bad + 1] = k .. " " .. tostring(v) .. " -> " .. tostring(b[k]) end
  end
  table.sort(bad)
  H.eq(table.concat(bad, "; "), "", label)
end

do
  local W, ns = client("Rup", { "Belli", "Rap" })
  squad(ns, { rupSeq = "simple" })
  local Core, P = ns.Core, ns.Persist
  local _, me = Core.me()
  me.customSeq = ns.State.cleanCustom(OWN)
  for _, c in ipairs(me.customSeq) do Core.cdb.placedOnce["WBX C" .. (c.slot or 1)] = true end
  Core.sync({})
  for _ = 1, 3 do W.flush() end
  -- the choices: wand off in one macro, Take the leader's target off, own targeting, a squad macro ticked, a key kept
  -- off the bars, a key bound
  local wandKey
  for _, d in ipairs(Core.compute().desired) do
    for _, x in ipairs(ns.Macros.linesOf(d, Core.cdb.keyLines)) do if x.key == "wand" and not wandKey then wandKey = d.name end end
  end
  H.ok(wandKey ~= nil, "B: a macro with the wand line: " .. tostring(wandKey))
  Core.toggleKeyLine(wandKey, "wand")
  Core.setLine("assist", false)
  Core.setOverride("WBX K3", { targets = { { who = "member", name = "Belli" } } })
  Core.cdb.squadKeys = { Target = true }
  Core.setKeptOff("WBX K5", true)
  Core.sync({})
  for _ = 1, 3 do W.flush() end
  Core.bindKey(wandKey, "H")
  for _ = 1, 3 do W.flush() end
  local S0 = P.snapshot()
  H.eq(S0["keyLines." .. wandKey .. ".wand"], "false", "B: the wand is off in " .. wandKey)
  H.ok(S0["slot.1"] ~= nil, "B: WBX macros on the bars: slot 1 = " .. tostring(S0["slot.1"]))
  local bound
  for k, v in pairs(S0) do if k:match("^keys%.") and v:find("H") then bound = k end end
  H.ok(bound ~= nil, "B: the bound key is in the snapshot")
  H.ok(S0.own:find("Dots", 1, true) ~= nil, "B: own macros in the snapshot")
  local ids0 = macroIds(W)

  -- /reload or relog
  local W2, ns2 = relog(W, "Rup", { "Belli", "Rap" })
  kept(S0, ns2.Persist.snapshot(), "B relog: every choice, macro, button and key as before")
  local dg = ns2.Core.db.diag["Rup-Realm"]
  H.ok(dg and dg.persist and dg.persist.snap, "B relog: diag.persist kept from the logout")
  H.eq(dg and dg.persistDiff and #dg.persistDiff.changed, 0, "B relog: diag.persistDiff: nothing changed without a click")
  H.eq(errors(ns2), "", "B relog: no errors")

  -- a level-up and the update (the player clicks Update macros): same macros, same buttons, same keys
  W2.calls = {}
  W2.player.level = 40
  for _, sp in ipairs(ns2.Data.spells.priest) do if sp.level <= 40 and sp.gate ~= "talent" then W2.known[sp.name] = true end end
  W2.fire("PLAYER_LEVEL_UP", 40); W2.fire("SPELLS_CHANGED")
  for _ = 1, 3 do W2.flush() end
  ns2.Core.sync({})
  for _ = 1, 3 do W2.flush() end
  local S1 = ns2.Persist.snapshot()
  H.ok((W2.calls.EditMacro or 0) > 0, "B level-up update: the update really changed macro bodies")
  -- a sequence's icon may follow its new first spell; name, button and key stay
  kept(S0, S1, "B level-up update: every choice, macro, button and key as before", function(k) return k:match("^macro%.") end)
  for k in pairs(S0) do if k:match("^macro%.") then H.ok(S1[k] ~= nil, "B level-up update: " .. k:sub(7) .. " still there") end end
  H.eq(W2.calls.DeleteMacro, nil, "B level-up update: no macro deleted")
  local wbody, other
  for _, m in ipairs(W2.char) do
    if m.name == wandKey then wbody = m.body elseif m.body:find("!Shoot", 1, true) then other = m.name end
  end
  H.ok(wbody and not wbody:find("Shoot", 1, true), "B level-up update: no wand line in " .. wandKey .. ": " .. tostring(wbody))
  H.ok(other ~= nil, "B level-up update: other damage macros keep the wand line (" .. tostring(other) .. ")")
  local ids1, moved = macroIds(W2), {}
  for name, id in pairs(ids0) do if ids1[name] ~= id then moved[#moved + 1] = name end end
  H.eq(table.concat(moved, ", "), "", "B level-up update: no WBX macro renamed or recreated (same macro, same button, same key)")

  -- the party order changes: party slots are re-pointed in the same macros (1.3.0-beta)
  W2.calls = {}
  W2.party, W2.partyInfo = { party1 = "Rap", party2 = "Belli" }, { party1 = INFO.Rap, party2 = INFO.Belli }
  W2.fire("GROUP_ROSTER_UPDATE")
  for _ = 1, 3 do W2.flush() end
  H.ok((W2.calls.EditMacro or 0) > 0, "B re-point: the party units were edited")
  kept(S1, ns2.Persist.snapshot(), "B re-point: every choice, macro, button and key as before")
  H.eq(W2.calls.DeleteMacro, nil, "B re-point: no macro deleted")
  H.eq(W2.calls.CreateMacro, nil, "B re-point: no macro created")

  -- Copy settings from the leader (Use them): only the settings it names change; the same extra lines change nothing
  local ST = ns2.Settings
  local text = ST.encode()
  ST.apply(ST.decode(text), "Belli")
  kept(S1, ns2.Persist.snapshot(), "B Copy settings (same values): nothing changes")
  ST.apply(ST.decode(text:gsub("ln=[^;]*", "ln=")), "Belli") -- the leader's extra lines are all on
  local S2 = ns2.Persist.snapshot()
  kept(S1, S2, "B Copy settings: per-macro choices, own macros, buttons and keys stay", function(k) return k:match("^line%.") end)
  H.eq(S2["keyLines." .. wandKey .. ".wand"], "false", "B Copy settings: the wand stays off in " .. wandKey)
  ns2.Core.setLine("assist", false)
  S2 = ns2.Persist.snapshot()

  -- Import from the leader, whose copy of Rup is stale
  local WL, nsL = client("Belli", { "Rup", "Rap" })
  squad(nsL)
  ns2.Core.applyImport(ns2.Core.importString(nsL.Core.exportString()))
  kept(S2, ns2.Persist.snapshot(), "B Import: every choice, macro, button and key as before")

  -- and once more over a relog: the login compares with the logout
  local W3, ns3 = relog(W2, "Rup", { "Rap", "Belli" }, 40)
  kept(S2, ns3.Persist.snapshot(), "B second relog: as before")
  local dg3 = ns3.Core.db.diag["Rup-Realm"]
  H.eq(dg3 and dg3.persistDiff and #dg3.persistDiff.changed, 0, "B second relog: nothing changed without a click")
  -- a change between logout and login (not by WoWBoxer) is reported
  for _ = 1, 3 do W3.flush() end
  W3.fire("PLAYER_LOGOUT")
  W3.env.WoWBoxerCharDB.keyLines = nil
  local W4, ns4 = client("Rup", { "Rap", "Belli" }, { db = W3.env.WoWBoxerDB, cdb = W3.env.WoWBoxerCharDB, level = 40 })
  W4.char, W4.acc, W4.actions, W4.bindings = W3.char, W3.acc, W3.actions, W3.bindings
  for _ = 1, 3 do W4.flush() end
  local d4 = ns4.Core.db.diag["Rup-Realm"].persistDiff
  local hit = false
  for _, x in ipairs(d4 and d4.changed or {}) do if x[1] == "keyLines." .. wandKey .. ".wand" then hit = true end end
  H.ok(hit, "B: a choice lost between logout and login is reported in diag.persistDiff")
end

H.report("persist")
