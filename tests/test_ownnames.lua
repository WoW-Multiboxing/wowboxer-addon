-- The owner, 22 Dec 2026: an own macro shows the player's name on its action button ("WBX Dots"), not "WBX C2". Inside
-- WoWBoxer the key stays WBX C<slot>; here: old macros get their name with Update macros (same button, same keybind),
-- renames, swaps, double names, names of spells, long and non-English names, general slots, relog, Remove unused.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function seq(name, slot, steps) return { name = name, kind = "sequence", aim = "harm", steps = steps or { "Smite", "Mind Blast" }, slot = slot } end
local function start(custom, before, db, cdb)
  local W = Mock.new(H, { name = "Rup", class = "PRIEST", race = "Scourge", level = 20, party = {}, partyInfo = {} })
  W.bindingSet = 2
  if before then before(W) end
  if db then W.env.WoWBoxerDB, W.env.WoWBoxerCharDB = db, cdb end
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer")
  if not db then
    local s = ns.State.newSquad({ name = "Solo", members = { { name = "Rup", cls = "priest", race = "undead", role = "ranged", leader = true, customSeq = custom } } })
    ns.Core.db.squads = { s }; ns.Core.db.active = s.id
    ns.Core.cdb.guide = "done"
  end
  for _, s in ipairs(ns.Data.spells.priest) do if s.level <= 20 and s.gate ~= "talent" then W.known[s.name] = true end end
  W.fire("PLAYER_LOGIN"); W.flush()
  return W, ns
end
local function item(ns, key) for _, it in ipairs(ns.Core.compute().macros.items) do if it.name == key then return it end end end
--- Update every macro, like the Update macros click (no bars).
local function update(W, ns) local r = ns.Macros.apply(ns.Core.compute().macros); W.flush(); return r end
local function count(W, name)
  local n = 0
  for _, l in ipairs({ W.char, W.acc }) do for _, x in ipairs(l) do if x.name == name then n = n + 1 end end end
  return n
end
local function put(W, name, slot)
  for i, x in ipairs(W.char) do if x.name == name then W.env.PickupMacro(120 + i); W.env.PlaceAction(slot); W.env.ClearCursor() end end
end
local function rename(ns, slot, name) local _, m = ns.Core.me(); ns.State.customAt(m.customSeq, slot).name = name end
local OLD = "#showtooltip\n/cast Smite"

-- 1. a macro made before this version: same button, same keybind, the player's name; other macros are never touched
do
  local W, ns = start({ seq("My key", 1), seq("Dots", 2) }, function(W)
    W.addMacro("WBX C2", OLD, true); W.addMacro("Dots", "/dance", true); W.addMacro("WBX C1", OLD, true)
    put(W, "WBX C2", 62)
  end)
  W.bindings.F = "MACRO WBX C2"
  H.eq(item(ns, "WBX C2").status, "update", "old name: an update is offered")
  H.eq(W.slotMacroName(62), "WBX C2", "nothing is renamed without a click")
  local r = update(W, ns)
  H.eq(#r.failed, 0, "no failures")
  H.eq(W.slotMacroName(62), "WBX Dots", "the button shows the player's name")
  H.eq(W.bindings.F, "MACRO WBX Dots", "its keybind follows")
  local logged = 0
  for _, e in ipairs(ns.Core.db.log) do if e.m:find("WBX C2 -> WBX Dots", 1, true) then logged = logged + 1 end end
  H.eq(logged, 1, "logged once")
  for _, x in ipairs(W.char) do if x.name == "WBX Dots" then H.ok(x.body:find("^#showtooltip"), "the spell tooltip stays (#showtooltip)") end end
  H.eq(count(W, "WBX C2") + count(W, "WBX C1"), 0, "no copy under the old name")
  H.eq(count(W, "Dots"), 1, "the player's own macro Dots is untouched")
  H.eq(item(ns, "WBX C2").status, "same", "and nothing is left to update")
  H.eq(#ns.Core.unusedMacros(), 0, "nothing unused")
  ns.Core.scanBars()
  H.eq(ns.Core.cdb.slots["WBX C2"], 62, "WoWBoxer still knows its button")
  -- the strip and the next-spell picture (test_onebutton) find the button through this
  H.ok(ns.Macros.keyName("WBX Dots") == "WBX C2", "the game name leads back to the key")
  -- renamed in WoWBoxer
  rename(ns, 2, "Pain first")
  H.eq(item(ns, "WBX C2").rename, "WBX Pain first", "a rename is an update")
  update(W, ns)
  H.eq(W.slotMacroName(62), "WBX Pain first", "renamed on the button")
  H.eq(W.bindings.F, "MACRO WBX Pain first", "and in the keybind")
  -- relog: found again before the first plan; also when WoWBoxer's data about the names is gone
  for _, lost in ipairs({ false, true }) do
    local chars, actions, cdb = W.char, W.actions, W.env.WoWBoxerCharDB
    if lost then cdb.macroNames = nil end
    local W2, ns2 = start(nil, function(w)
      for i, x in ipairs(chars) do w.addMacro(x.name, x.body, true); for slot, a in pairs(actions) do if a.ref == x then put(w, x.name, slot) end end; w.char[i].icon = w.char[i].icon end
      for _, x in ipairs(w.char) do for _, o in ipairs(chars) do if o.name == x.name then x.icon = o.icon end end end
    end, W.env.WoWBoxerDB, cdb)
    H.eq(ns2.Core.cdb.slots["WBX C2"], 62, "relog: the button is remembered (names lost: " .. tostring(lost) .. ")")
    H.eq(item(ns2, "WBX C2").status, "same", "relog: nothing to update (names lost: " .. tostring(lost) .. ")")
    H.eq(count(W2, "WBX Pain first"), 1, "relog: one macro")
  end
end

-- 2. two macros swap names; a third takes a name that becomes free in the same update
do
  local W, ns = start({ seq("Aaa", 1), seq("Bbb", 2, { "Mind Blast", "Smite" }), seq("Ccc", 3) })
  update(W, ns); put(W, "WBX Aaa", 61); put(W, "WBX Bbb", 62)
  local b1 = W.actions[61].ref.body
  rename(ns, 1, "Bbb"); rename(ns, 2, "Aaa")
  update(W, ns)
  H.eq(W.slotMacroName(61) .. "," .. W.slotMacroName(62), "WBX Bbb,WBX Aaa", "names swapped, buttons kept")
  H.eq(W.actions[61].ref.body, b1, "each keeps its own text")
  H.eq(count(W, "WBX Aaa") + count(W, "WBX Bbb"), 2, "no doubles")
  rename(ns, 1, "Ddd"); rename(ns, 3, "Bbb")
  update(W, ns)
  H.eq(W.slotMacroName(61), "WBX Ddd", "chain: first")
  H.eq(count(W, "WBX Bbb") + count(W, "WBX Ccc"), 1, "chain: third took the free name")
  H.eq(ns.Core.compute().macros.counts.update, 0, "chain: done in one update")
  -- dragging only the new holder while the old one still has the name never writes into the other macro
  rename(ns, 1, "Eee"); rename(ns, 2, "Ddd")
  local body = W.actions[61].ref.body
  H.ok(ns.Core.pickup("WBX C2"), "drag C2"); W.env.ClearCursor()
  H.eq(W.actions[61].ref.body, body, "C1's text is untouched")
  update(W, ns); update(W, ns)
  H.eq(W.slotMacroName(61) .. "," .. W.slotMacroName(62), "WBX Eee,WBX Ddd", "both end with their names")
end

-- 3. double names, spell names, reserved names, long and non-English names, no name characters
do
  local W, ns = start({ seq("My key", 1), seq("My key", 2), seq("Smite", 3), seq("K1", 4), seq("Shadow Word: Pain x", 5),
    seq("\195\134\195\184\195\165\195\134\195\184\195\165\195\134\195\184", 6), seq("WBX Boss|cff", 7), seq("||", 8) })
  local _, m = ns.Core.me()
  local n = ns.Macros.ownNames(m)
  H.eq(n["WBX C1"], "WBX My key", "first"); H.eq(n["WBX C2"], "WBX My key 2", "second of the same name")
  H.eq(n["WBX C3"], "WBX Smite 2", "the name of a spell key"); H.eq(n["WBX C4"], "WBX K1 2", "the name of a WoWBoxer key")
  H.eq(n["WBX C5"], "WBX Shadow Word", "no colon, no space at the end")
  H.eq(n["WBX C6"], "WBX \195\134\195\184\195\165\195\134\195\184\195\165", "never half a letter")
  H.eq(n["WBX C7"], "WBX Boss cff", "letters, digits, spaces only: no markup, no double WBX"); H.eq(n["WBX C8"], nil, "no usable name: stays WBX C8")
  local seen = {}
  for k, v in pairs(n) do
    H.ok(#v <= 16 and v:sub(1, 4) == "WBX " and not seen[v:lower()], k .. " = " .. v .. ": at most 16, WBX + space, unique"); seen[v:lower()] = true
  end
  local nm, cut = ns.Macros.buildName("Rup's big-nuke sequence")
  H.eq(nm .. "/" .. tostring(cut), "WBX Rups big nuk/true", "cut to 16"); H.eq(select(2, ns.Macros.buildName("Dots")), false, "not cut")
  update(W, ns)
  H.eq(count(W, "WBX Smite 2"), 1, "made as WBX Smite 2"); H.eq(count(W, "WBX C8"), 1, "made as WBX C8")
  H.eq(count(W, "WBX K1"), 1, "the recommended key 1 is its own macro")
end

-- 4. general slots: this character's tag and the player's name
do
  local W, ns = start({ seq("Dots", 1) }, function(W) for i = 1, W.maxChar do W.addMacro("mine" .. i, "/dance", true) end end)
  update(W, ns)
  local want = ns.Macros.accountName("WBX Dots")
  H.eq(count(W, want), 1, "general macro " .. want)
  H.eq(item(ns, "WBX C1").status, "same", "found again")
  rename(ns, 1, "Nuke"); update(W, ns)
  H.eq(count(W, want), 0, "general: no old name left"); H.eq(count(W, ns.Macros.accountName("WBX Nuke")), 1, "general: renamed")
end

-- 5. Remove unused deletes exactly the macro it names; a deleted own macro is offered
do
  local W, ns = start({ seq("Dots", 1) })
  update(W, ns); W.addMacro("WBX C1", OLD, true)
  H.eq(table.concat(ns.Core.unusedMacros(), ","), "WBX C1", "a leftover WBX C1 is unused")
  ns.Core.removeUnused(); W.flush()
  H.eq(count(W, "WBX C1") .. "," .. count(W, "WBX Dots"), "0,1", "only the leftover is gone")
  local _, m = ns.Core.me()
  ns.KeyEditor.delete(m, 1)
  H.eq(table.concat(ns.Core.unusedMacros(), ","), "WBX Dots", "deleted in WoWBoxer: its game macro is unused")
  -- a new name that a leftover macro holds waits, without a button that never finishes
  m.customSeq = ns.State.cleanCustom({ seq("Other", 2) }); update(W, ns)
  ns.Core.cdb.macroNames["WBX C1"] = nil
  rename(ns, 2, "Dots")
  H.eq(item(ns, "WBX C2").status, "same", "the name is taken by a leftover: no endless update")
  ns.Core.removeUnused(); W.flush(); update(W, ns)
  H.eq(count(W, "WBX Dots") .. "," .. count(W, "WBX Other"), "1,0", "after Remove unused it gets the name")
end

-- 6. account-wide keybinds: "MACRO WBX C1" also presses C1 on the other characters, so that name is kept
do
  local W, ns = start({ seq("Dots", 1) }, function(W) W.addMacro("WBX C1", OLD, true); W.bindingSet = 1 end)
  W.bindings.F = "MACRO WBX C1"
  update(W, ns)
  H.eq(count(W, "WBX C1") .. W.bindings.F, "1MACRO WBX C1", "name and key kept")
  H.eq(item(ns, "WBX C1").status, "same", "and not offered again")
end
os.exit(H.report("ownnames") and 0 or 1)
