-- One button (owner, 21 Dec 2026): /cast lines for the spells with a cooldown, then ONE /castsequence for the rest, then
-- the wand. And the picture on the button: which spell a press casts now (SeqStrip.nextStep), drawn with textures only.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")
local W = Mock.new(H, { name = "Anna", class = "PRIEST", race = "Scourge", level = 20, party = { party1 = "Dorin" },
  partyInfo = { party1 = { class = "PALADIN", race = "Scourge", level = 20 } } })
for i = 1, 12 do
  local b = W.env.CreateFrame("CheckButton", "ActionButton" .. i, W.env.UIParent)
  b:SetSize(36, 36); b:SetPoint("BOTTOMLEFT", 100 + i * 40, 40); b.action = i
  b.icon = b:CreateTexture("ActionButton" .. i .. "Icon", "BACKGROUND")
  b.icon:SetAllPoints()
end
local ns = H.loadAddon({ env = W.env })
W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
for _, s in ipairs(ns.Data.spells.priest) do if s.level <= 20 and s.gate ~= "talent" then W.known[s.name] = true end end
local Core, E, K, SS, C = ns.Core, ns.Engine, ns.Kit, ns.SeqStrip, ns.Compat

-- ------------------------------------------------------------------ the text
local by = {}
for _, s in ipairs(K.customSpellsOf(ns.State.newMember({ cls = "priest", race = "undead", level = 60 }))) do by[s.name] = s end
local function has(n) return by[n] end
local function build(steps, filler, ctx, fills)
  return E.buildCustom("priest", { id = "q", name = "x", kind = "onebutton", aim = "harm", steps = steps, filler = filler or "", fills = fills or 0, reset = "target/combat" }, ctx, has, {})
end
local ON, OFF, LEAD = { unit = "party1", wand = true, assist = true }, { unit = "party1", wand = true }, { leader = true, wand = true }
local T = "#showtooltip\n/target [@mouseover,harm,nodead][@party1target,harm,nodead]\n"
local r = build({ "Shadow Word: Pain", "Mind Blast" }, "Smite", ON, 3)
H.eq(r.macro, T .. "/cast [harm,nodead] Mind Blast\n/castsequence [harm,nodead] reset=target/combat Shadow Word: Pain, Smite, Smite, Smite\n/cast [harm,nodead] !Shoot", "cooldowns and rotation, wand, leader's target")
H.eq(table.concat(r.spells, ","), "Mind Blast,Shadow Word: Pain,Smite", "the steps in cast order"); H.eq(r.ready, 1, "one of them when ready")
r = build({ "Shadow Word: Pain" }, "Smite", LEAD, 2)
H.eq(r.macro, "#showtooltip\n/castsequence [@mouseover,harm,nodead][harm,nodead] reset=target/combat Shadow Word: Pain, Smite, Smite\n/cast [@mouseover,harm,nodead][harm,nodead] !Shoot", "rotation only, leader")
r = build({ "Mind Blast" }, "", { unit = "party1", assist = true })
H.eq(r.macro, T .. "/cast [@mouseover,harm,nodead][@party1target,harm,nodead][harm,nodead] Mind Blast", "cooldowns only, no wand"); H.eq(r.kind, "single", "one spell = a single")
r = build({ "Mind Blast" }, "Smite", { unit = "party1", assist = true })
H.ok(r.macro:find("\n/cast [^\n]* Smite$") and not r.macro:find("castsequence", 1, true), "a one-step rotation is a plain /cast line")
r = build({ "Shoot", "Mind Blast", "Shadow Word: Pain" }, "Shoot", ON)
H.ok(not r.macro:match("/castsequence[^\n]*Shoot") and select(2, r.macro:gsub("Shoot", "")) == 1, "Shoot only as the wand line")
r = build({ "Mind Blast", "Shadow Word: Pain" }, "Smite", OFF, 2)
H.ok(r.macro:find("[@mouseover,harm,nodead][@party1target,harm,nodead]", 1, true) and not r.macro:find("/target", 1, true), "without the leader's target setting: no /target")
r = build({ "Mind Blast", "Shadow Word: Pain" }, "Smite", ON)
H.eq(r.fills, 6, "fillers by themselves: SW:P (18 s) comes back with 6 Smites at most")
-- long: what goes, and in which order
r = build({ "Mind Blast", "Devouring Plague", "Shadow Word: Pain", "Holy Fire", "Mana Burn", "Mind Flay" }, "Smite", OFF)
H.ok(#r.macro <= 255 and not r.tooLong, "long: fits (" .. #r.macro .. ")")
H.ok(select(2, r.macro:gsub("@mouseover", "")) >= 1 and #r.left > 0, "long: the mouseover stays, the rest is named: " .. table.concat(r.left, ", "))
H.eq(r.left[1], "Shoot (wand)", "long: the wand line goes first")
-- a heal
r = E.buildCustom("priest", { id = "q", name = "x", kind = "onebutton", aim = "harm", steps = { "Renew" }, filler = "Lesser Heal", fills = 2 }, ON, has, {})
H.ok(r.macro:find("@mouseover,help", 1, true) and not r.macro:find("/target", 1, true) and not r.macro:find("Shoot", 1, true), "friendly spells: the friendly targets, no wand, no /target")
-- old kinds build as before (only the targets are the new rule)
r = E.buildCustom("priest", { id = "q", name = "x", kind = "sequence", aim = "harm", steps = { "Shadow Word: Pain", "Mind Blast" }, filler = "Smite", fills = 2, reset = "combat" }, LEAD, has, {})
H.eq(r.macro, "#showtooltip\n/castsequence [@mouseover,harm,nodead][harm,nodead] reset=combat Shadow Word: Pain, Mind Blast, Smite, Smite\n/cast [@mouseover,harm,nodead][harm,nodead] !Shoot", "Sequence unchanged")
r = E.buildCustom("priest", { id = "q", name = "x", kind = "priority", aim = "harm", steps = { "Shadow Word: Pain", "Mind Blast" } }, LEAD, has, {})
H.ok(r.macro:find("Shadow Word: Pain\n/cast [^\n]* Mind Blast\n/cast [^\n]* !Shoot$"), "Priority unchanged: the player's own order")

-- ------------------------------------------------------------------ which spell comes next
local cd, usable, range, gcd, mode = {}, {}, {}, {}, "times"
local G = W.env
local now = 1000
G.GetTime = function() return now end
G.UnitExists = function(u) return u == "party1target" or u == "player" or u == "party1" end
G.UnitCanAttack = function(_, u) return u == "party1target" end
G.UnitIsDeadOrGhost = function() return false end
local nameOf = {}
for n, s in pairs(by) do for _, k in ipairs(s.ranks or {}) do if k.id then nameOf[k.id] = n end end end
local SECRET = {}
G.issecretvalue = function(v) return v == SECRET end
G.C_Spell = G.C_Spell or {}
G.C_Spell.IsSpellUsable = function(id) return usable[nameOf[id]] ~= false, false end
G.C_Spell.IsSpellInRange = function(id) return range[nameOf[id]] end
G.C_Spell.GetSpellCooldown = function(id)
  local n = nameOf[id]
  local left = cd[n] or 0
  if mode == "secret" then return { startTime = SECRET, duration = SECRET, isActive = left > 0 or gcd.on == true, isOnGCD = left <= 0 and gcd.on == true } end
  if left > 0 then return { startTime = now - 2, duration = left + 2, isEnabled = true } end
  if gcd.on then return { startTime = now - 0.5, duration = 1.5, isEnabled = true } end
  return { startTime = 0, duration = 0, isEnabled = true }
end
local function obj(kind, body, names, ready) local st = {}; for i, n in ipairs(names) do st[i] = by[n] end return { name = "x", body = body, steps = st, seq = { base = kind, ready = ready } } end
local prio = obj("priority", T .. "/cast [harm,nodead] Mind Blast", { "Mind Blast", "Shadow Word: Pain", "Smite" })
for _, m in ipairs({ "times", "secret" }) do
  mode = m
  cd, usable, range, gcd = {}, {}, {}, {}
  H.eq(SS.nextStep(prio), 1, m .. ": all ready = the first")
  gcd.on = true; H.eq(SS.nextStep(prio), 1, m .. ": the global cooldown does not count"); gcd.on = nil
  cd["Mind Blast"] = 6; H.eq(SS.nextStep(prio), 2, m .. ": on cooldown = the next one")
  usable["Shadow Word: Pain"] = false; H.eq(SS.nextStep(prio), 3, m .. ": not usable (no mana) = the one after")
  usable = {}; cd = {}; range["Mind Blast"] = false; H.eq(SS.nextStep(prio), 2, m .. ": out of range = the next one")
  range = { ["Mind Blast"] = false, ["Shadow Word: Pain"] = false, Smite = false }; H.eq(SS.nextStep(prio), nil, m .. ": nothing can be cast = no picture")
end
mode, range = "times", {}
cd["Mind Blast"] = 0.2; H.eq(SS.nextStep(prio), 1, "the last 0.2 s fit in the spell queue window"); cd = {}
G.C_Spell.GetSpellCooldown = (function(old) return function(id) if nameOf[id] == "Mind Blast" and mode == "blind" then return { startTime = SECRET, duration = SECRET, isActive = true } end return old(id) end end)(G.C_Spell.GetSpellCooldown)
mode = "blind"; H.eq(SS.nextStep(prio), nil, "the client does not say: no guess"); mode = "times"
local one = obj("onebutton", T .. "/cast [harm,nodead] Mind Blast\n/castsequence [harm,nodead] reset=target/combat Shadow Word: Pain, Smite, Smite", { "Mind Blast", "Shadow Word: Pain", "Smite", "Smite" }, 1)
H.eq(SS.nextStep(one), 1, "One button: the ready cooldown")
cd["Mind Blast"] = 5
W.castSeq["reset=target/combat Shadow Word: Pain, Smite, Smite"] = 2
H.eq(SS.nextStep(one), 3, "One button: else the rotation step the client reports")
cd = {}
W.castSeq["reset=target/combat Shadow Word: Pain, Smite, Smite"] = 1

-- ------------------------------------------------------------------ the picture on the button
Core.ensureMe()
local _, me = Core.me()
me.customSeq = ns.State.cleanCustom({ { name = "One", kind = "onebutton", aim = "harm", steps = { "Mind Blast", "Shadow Word: Pain" }, filler = "Smite", fills = 2, reset = "target/combat" } })
Core.sync({}); W.flush()
Core.pickup("WBX C1"); G.PlaceAction(3); G.ClearCursor(); W.fire("ACTIONBAR_SLOT_CHANGED", 3); W.flush()
local o = SS.strips[G.ActionButton3]
if H.ok(o and o:IsShown() and o.over, "a strip and a picture on the button") then
  H.eq(o.badge:GetText(), "ONE", "its badge")
  H.ok(o.over:IsShown() and o.overStep == 1 and tostring(o.over:GetTexture()):find(tostring(by["Mind Blast"].icon), 1, true), "it shows Mind Blast")
  H.ok(o.over._parent == G.ActionButton3 and o.over._layer == "BACKGROUND" and o.over._sub == 1, "right above the icon, under the cooldown, keybind and charges")
  W.combat = true
  local before, scans = {}, SS.scans
  for k, v in pairs(W.calls) do before[k] = v end
  cd["Mind Blast"] = 6
  local u = SS.updates
  W.fire("SPELL_UPDATE_COOLDOWN"); W.fire("SPELL_UPDATE_USABLE"); W.fire("UNIT_POWER_FREQUENT", "player"); W.fire("UNIT_TARGET", "party1"); W.flush()
  H.eq(SS.updates - u, 1, "a burst of events = one update"); H.eq(SS.scans, scans, "in combat the bars are not scanned")
  H.ok(o.overStep and o.overStep > 1 and tostring(o.over:GetTexture()):find(tostring(by["Shadow Word: Pain"].icon), 1, true), "in combat, Mind Blast on cooldown: Shadow Word: Pain")
  local same = true
  for k, v in pairs(W.calls) do if before[k] ~= v then same = false end end
  H.ok(same, "nothing protected is called")
  W.combat = false
  H.ok(SS.THROTTLE >= 0.1, "at most one update per 0.1 s")
  ns.UI.Open("setup")
  ns.UI.panels.setup.nextSpell:Click(); W.flush()
  H.ok(not o.over:IsShown() and o:IsShown(), "Setup: Next spell off = no picture, the strip stays")
  ns.UI.panels.setup.nextSpell:Click(); ns.UI.panels.setup.strip:Click(); W.flush()
  H.ok(o.over:IsShown() and o:GetAlpha() == 0, "the strip off, Next spell on: only the picture")
end
for _, e in ipairs(Core.db.log) do if e.l == "error" then H.ok(false, "error in the log: " .. e.m) end end
os.exit(H.report("onebutton") and 0 or 1)
