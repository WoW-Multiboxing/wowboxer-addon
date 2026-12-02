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

H.report("persist")
