-- Revive together (owner, 2 Dec 2026): the leader, a ghost at its corpse, clicks Resurrect; followers with the option on
-- that are ghosts at their own corpse come back too. Off by default; squad leader in the party only; data-only message;
-- never releases the spirit or takes the spirit healer. A follower that can't yet (far, delay, combat) retries for up
-- to 30 s, then says to walk to the corpse. A call that does not take shows the follower's own Resurrect box.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local PAL = { class = "PALADIN", race = "Scourge", level = 20 }
local PRI = { class = "PRIEST", race = "Scourge", level = 20 }
local HUN = { class = "HUNTER", race = "Orc", level = 20 }
local function boot(me)
  local party = me == "Dorin" and { party1 = "Anna", party2 = "Bo" } or { party1 = "Dorin", party2 = "Bo" }
  local info = me == "Dorin" and { party1 = PRI, party2 = HUN } or { party1 = PAL, party2 = HUN }
  local cls = me == "Dorin" and "PALADIN" or "PRIEST"
  local W = Mock.new(H, { name = me, class = cls, race = "Scourge", level = 20, party = party, partyInfo = info })
  W.did, W.shown = {}, {}
  W.ghost, W.dead, W.delay = true, true, 0
  W.works = true -- does the game take RetrieveCorpse?
  W.env.UnitIsGhost = function(u) return u == "player" and W.ghost end
  W.env.UnitIsDeadOrGhost = function(u) return u == "player" and (W.dead or W.ghost) end
  W.env.GetCorpseRecoveryDelay = function() return W.delay end
  W.env.StaticPopup_Visible = function(n) if W.visible == n then return "StaticPopup1", {} end return nil end
  W.env.StaticPopup_Show = function(n) W.shown[#W.shown + 1] = n; W.visible = n end
  W.env.StaticPopup_Hide = function(n) if W.visible == n then W.visible = nil end end
  for _, n in ipairs({ "RepopMe", "AcceptXPLoss", "AcceptResurrect" }) do W.env[n] = function() W.did[#W.did + 1] = n end end
  W.env.RetrieveCorpse = function()
    W.did[#W.did + 1] = "RetrieveCorpse"
    if W.blockNext then W.fire("ADDON_ACTION_BLOCKED", "WoWBoxer", "RetrieveCorpse()"); return end
    if W.works then W.ghost, W.dead = false, false end
  end
  -- Blizzard's Resurrect box at the corpse calls RetrieveCorpse (looked up when clicked)
  W.env.StaticPopupDialogs.RECOVER_CORPSE = { OnAccept = function() W.env.RetrieveCorpse(); return 1 end }
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  local sq = ns.State.newSquad({ name = "Trio", members = {
    { name = "Dorin", cls = "paladin", race = "undead", role = "tank", leader = true },
    { name = "Anna", cls = "priest", race = "undead", role = "healer" },
    { name = "Bo", cls = "hunter", race = "orc", role = "ranged" } } })
  ns.Core.db.squads = { sq }; ns.Core.db.active = sq.id
  ns.Core.cdb.guide = "done"
  W.now = 1000
  return W, ns
end
local function called(W, n) local k = 0; for _, x in ipairs(W.did) do if x == n then k = k + 1 end end return k end
local function chat(W, pat) for _, m in ipairs(W.chat) do if m:find(pat, 1, true) then return m end end return nil end
local function clear(W) W.did, W.chat, W.shown, W.sent = {}, {}, {}, {} end
local function msg(W, from, text) W.fire("CHAT_MSG_ADDON", "WBXA", text, "PARTY", from) end
local function rv(W) local n = 0; for _, s in ipairs(W.sent) do if s.prefix == "WBXA" and s.msg == "RV" then n = n + 1 end end return n end
--- run the timers while the clock moves on, one second at a time
local function wait(W, sec) for _ = 1, sec do W.now = W.now + 1; W.flush() end end

-- ------------------------------------------------------------------ the option: off by default, beside Accept resurrection
do
  local W, ns = boot("Anna")
  local AU = ns.Auto
  local o = AU.BY_KEY.reviveTogether
  H.ok(o and o[4] == nil and o[6] == "res", "Revive together: an option inside the Accept resurrection card")
  H.eq(o[3], "When your leader resurrects at the corpse, followers who are ghosts at their own corpse come back too.", "the help text")
  H.eq(AU.on("reviveTogether"), false, "off by default")
  AU.defaults(); H.eq(AU.on("reviveTogether"), false, "Default keeps it off")
  AU.preset(); H.eq(AU.on("reviveTogether"), false, "Default squad values keeps it off")
  -- off: the leader's message does nothing
  clear(W); W.visible = "RECOVER_CORPSE"
  msg(W, "Dorin", "RV"); W.flush()
  H.eq(called(W, "RetrieveCorpse"), 0, "off: nothing")
  -- Copy settings carries it
  AU.set("reviveTogether", true)
  local text = ns.Settings.encode()
  H.ok(text:find("reviveTogether", 1, true), "Copy settings carries Revive together")
  local W2, ns2 = boot("Bo")
  H.eq(ns2.Auto.on("reviveTogether"), false, "another character: off")
  ns2.Settings.apply(ns2.Settings.decode(text), "Anna")
  H.eq(ns2.Auto.on("reviveTogether"), true, "after Copy settings: on")
  H.ok(W2 ~= nil, "")
  local found = false
  for _, k in ipairs(AU.export().on) do if k == "reviveTogether" then found = true end end
  H.ok(found, "the squad share string carries it too")
end

-- ------------------------------------------------------------------ the leader tells the party
do
  local W, ns = boot("Dorin")
  local AU = ns.Auto
  H.eq(AU.reviveInfo.hooks.RetrieveCorpse, true, "RetrieveCorpse hooked")
  H.eq(AU.reviveInfo.hooks.RECOVER_CORPSE, true, "the Resurrect box's Accept hooked")
  W.flush(); clear(W)
  W.env.StaticPopupDialogs.RECOVER_CORPSE.OnAccept() -- the leader clicks Resurrect at the corpse
  W.flush()
  H.eq(called(W, "RetrieveCorpse"), 1, "the leader's own resurrect is untouched (one call)")
  H.eq(rv(W), 1, "one data-only RV message to the party (box and call: not twice)")
  H.eq(W.sent[1] and W.sent[1].chan, "PARTY", "to the party")
  -- a second click 10 s later sends again
  clear(W); W.now = W.now + 10
  W.env.RetrieveCorpse(); W.flush()
  H.eq(rv(W), 1, "a later Resurrect: sent again")
  -- not the squad leader: no message
  local W3, ns3 = boot("Anna")
  clear(W3); W3.visible = "RECOVER_CORPSE"; W3.works = false
  W3.env.RetrieveCorpse()
  H.eq(rv(W3), 0, "a follower's own Resurrect: no message")
  H.ok(ns3 ~= nil and ns ~= nil, "")
end

-- ------------------------------------------------------------------ a follower that can revive now
do
  local W, ns = boot("Anna")
  local AU = ns.Auto
  AU.set("reviveTogether", true)
  clear(W); W.fire("CORPSE_IN_RANGE")
  msg(W, "Dorin", "RV")
  H.eq(called(W, "RetrieveCorpse"), 1, "ghost at the corpse, no delay, no fight: RetrieveCorpse")
  H.eq(chat(W, "Revived"), nil, "not 'Revived' before the check")
  W.fire("PLAYER_UNGHOST")
  H.ok(chat(W, "Revived with Dorin."), "alive again: one chat line")
  H.ok(AU.reviveInfo.worked == 1 and AU.reviveInfo.last.ok == true, "diagnose: worked")
  H.eq(called(W, "RepopMe") + called(W, "AcceptXPLoss"), 0, "never releases, never the spirit healer")
  -- Blizzard's Resurrect box being up counts as near the corpse
  clear(W); W.ghost, W.dead = true, true; W.visible = "RECOVER_CORPSE"
  msg(W, "Dorin", "RV"); W.flush()
  H.eq(called(W, "RetrieveCorpse"), 1, "the Resurrect box is up: near the corpse")
  H.ok(chat(W, "Revived with Dorin."), "the check ~1 s later: Revived")
  -- alive: nothing; dead but not released: nothing (never releases the spirit)
  clear(W); W.ghost, W.dead = false, false
  msg(W, "Dorin", "RV"); W.flush()
  H.eq(called(W, "RetrieveCorpse"), 0, "alive: nothing")
  clear(W); W.ghost, W.dead = false, true
  msg(W, "Dorin", "RV"); wait(W, 35)
  H.eq(#W.did, 0, "dead, spirit not released: nothing at all (no release, no corpse)")
  H.eq(#W.chat, 0, "and no chat line")
  -- not the leader, a stranger, the leader not in the party: nothing
  clear(W); W.ghost, W.dead = true, true; W.visible = "RECOVER_CORPSE"
  msg(W, "Bo", "RV"); msg(W, "Stranger", "RV"); W.flush()
  H.eq(called(W, "RetrieveCorpse"), 0, "from a follower or a stranger: nothing")
  local party = W.party; W.party = { party2 = "Bo" }
  msg(W, "Dorin", "RV"); W.flush(); W.party = party
  H.eq(called(W, "RetrieveCorpse"), 0, "the leader not in the party: nothing")
  -- Shift skips once
  W.mods.shift = true; msg(W, "Dorin", "RV"); W.mods.shift = false; W.flush()
  H.eq(called(W, "RetrieveCorpse"), 0, "Shift: skipped")
end

-- ------------------------------------------------------------------ a follower that can't yet: waits and retries
do
  local W, ns = boot("Anna")
  local AU = ns.Auto
  AU.set("reviveTogether", true)
  -- far from the corpse, then walks there
  clear(W); W.visible = nil
  msg(W, "Dorin", "RV")
  H.eq(called(W, "RetrieveCorpse"), 0, "far from the corpse: not yet")
  wait(W, 5)
  H.eq(called(W, "RetrieveCorpse"), 0, "still far")
  W.fire("CORPSE_IN_RANGE")
  H.eq(called(W, "RetrieveCorpse"), 1, "reached the corpse within 30 s: revives")
  W.flush()
  H.ok(chat(W, "Revived with Dorin."), "Revived")
  W.fire("PLAYER_UNGHOST")
  -- the corpse recovery delay
  clear(W); W.ghost, W.dead = true, true; W.delay = 8; W.fire("CORPSE_IN_RANGE")
  msg(W, "Dorin", "RV")
  wait(W, 3)
  H.eq(called(W, "RetrieveCorpse"), 0, "in the delay: not yet")
  W.delay = 0; wait(W, 1)
  H.eq(called(W, "RetrieveCorpse"), 1, "the delay is over: revives")
  wait(W, 2)
  H.ok(chat(W, "Revived with Dorin."), "Revived after the delay")
  W.fire("PLAYER_UNGHOST")
  -- in combat
  clear(W); W.ghost, W.dead = true, true; W.combat = true; W.fire("CORPSE_IN_RANGE")
  msg(W, "Dorin", "RV"); wait(W, 2)
  H.eq(called(W, "RetrieveCorpse"), 0, "in combat: not yet")
  W.combat = false; W.fire("PLAYER_REGEN_ENABLED")
  H.eq(called(W, "RetrieveCorpse"), 1, "the fight ended: revives")
  W.fire("PLAYER_UNGHOST")
  -- never gets there: gives up after about 30 s with one line
  clear(W); W.ghost, W.dead = true, true; W.visible = nil
  msg(W, "Dorin", "RV")
  wait(W, 29)
  H.eq(chat(W, "can't revive"), nil, "29 s: still waiting")
  wait(W, 3)
  H.eq(called(W, "RetrieveCorpse"), 0, "never near: never called")
  H.ok(chat(W, "Anna can't revive yet, walk to your corpse."), "after ~30 s: Anna can't revive yet, walk to your corpse.")
  local n = 0; for _, m in ipairs(W.chat) do if m:find("can't revive", 1, true) then n = n + 1 end end
  H.eq(n, 1, "said once")
  H.ok(AU.reviveInfo.last.ok == false and AU.reviveInfo.last.why == "far", "diagnose: gave up (far)")
  wait(W, 10)
  n = 0; for _, m in ipairs(W.chat) do if m:find("can't revive", 1, true) then n = n + 1 end end
  H.ok(n == 1 and called(W, "RetrieveCorpse") == 0, "the retries stopped")
end

-- ------------------------------------------------------------------ the call does not take: the follower's own box
do
  local W, ns = boot("Anna")
  local AU = ns.Auto
  AU.set("reviveTogether", true)
  -- blocked (Forever without a key press?)
  clear(W); W.fire("CORPSE_IN_RANGE"); W.blockNext = true
  msg(W, "Dorin", "RV"); W.flush()
  W.blockNext = false
  H.eq(called(W, "RetrieveCorpse"), 1, "tried once")
  H.ok(chat(W, "Click Resurrect: WoWBoxer could not revive you with Dorin (blocked: RetrieveCorpse())."), "blocked: one line, click Resurrect")
  H.eq(W.shown[1], "RECOVER_CORPSE", "its own Resurrect box shown, so one click there still works")
  H.ok(AU.reviveInfo.last.ok == false and AU.reviveInfo.last.why:find("blocked", 1, true), "diagnose: blocked")
  -- ignored, the box is already up: not shown twice
  clear(W); W.works = false; W.visible = "RECOVER_CORPSE"
  msg(W, "Dorin", "RV"); W.flush()
  H.ok(chat(W, "(unknown)"), "ignored: click Resurrect (unknown)")
  H.eq(#W.shown, 0, "the box is already up: not shown again")
  -- the diagnose: the probe, the hooks and the outcomes, also written at logout
  local d = ns.Core.selftest(true)
  H.ok(d.auto.api.accept.RetrieveCorpse == true and d.auto.api.accept.UnitIsGhost == true, "diagnose: RetrieveCorpse and UnitIsGhost probed")
  H.ok(d.auto.revive and d.auto.revive.tries == 2 and (d.auto.revive.worked or 0) == 0, "diagnose: Revive together tries and outcomes")
  H.ok(d.auto.api.accept.reviveAfklar ~= nil, "diagnose: marked AFKLAR for Forever")
  W.works = true; W.visible = nil; W.fire("CORPSE_IN_RANGE")
  msg(W, "Dorin", "RV"); W.flush()
  W.fire("PLAYER_LOGOUT")
  local dg = ns.Core.db.diag[ns.Core.charKey]
  H.ok(dg.auto.revive.worked == 1 and dg.auto.revive.tries == 3, "logout: the session's outcomes are in the diagnose")
end

-- ------------------------------------------------------------------ the Automation page: a Revive button, waits for Save
do
  local W, ns = boot("Anna")
  local UI = ns.UI
  UI.Open("automation")
  local p = UI.panels.automation
  local res
  for _, c in ipairs(p.ticks) do if c.key == "res" then res = c end end
  H.ok(res and res.sub and res.sub.key == "reviveTogether", "the Accept resurrection card has the Revive button")
  H.eq(res.sub:GetText(), "Revive off", "shows Revive off")
  res.sub:Click()
  H.eq(res.sub:GetText(), "Revive on", "clicked: Revive on")
  H.eq(UI.footer.state:GetText(), "1 unsaved change", "a draft until Save")
  UI.footer.cancel:Click()
  H.eq(ns.Auto.on("reviveTogether"), false, "Cancel: off again")
  res.sub:Click(); UI.footer.save:Click()
  H.eq(ns.Auto.on("reviveTogether"), true, "Save: on")
  -- Advanced: the row's own Accept from and the Revive button side by side
  ns.Core.db.settings.advanced = true; UI.Refresh()
  local _, rel = res.sub:GetPoint(1)
  H.ok(rel == res.own and res.own:IsShown(), "Advanced: the Revive button sits left of the row's Accept from")
  ns.Core.db.settings.advanced = nil; UI.Refresh()
  _, rel = res.sub:GetPoint(1)
  H.eq(rel, res.card, "simple: at the card's right")
  H.ok(W ~= nil, "")
end

os.exit(H.report("revive") and 0 or 1)
