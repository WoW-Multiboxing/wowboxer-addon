-- The owner, 22 Dec 2026: the line under the macro name box shows what the action button will say while you type
-- (Macros.nameHint). It must always be the name Update macros really gives the macro.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")
local Layout = dofile(dir .. "/layout.lua")

local function seq(name, slot) return { name = name, kind = "sequence", aim = "harm", steps = { "Smite", "Mind Blast" }, slot = slot } end
local function start(custom, before)
  local W = Mock.new(H, { name = "Rup", class = "PRIEST", race = "Scourge", level = 20, party = {}, partyInfo = {}, screen = { w = 1024, h = 768 } })
  W.bindingSet = 2
  if before then before(W) end
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer")
  local s = ns.State.newSquad({ name = "Solo", members = { { name = "Rup", cls = "priest", race = "undead", role = "ranged", leader = true, customSeq = custom } } })
  ns.Core.db.squads = { s }; ns.Core.db.active = s.id
  ns.Core.cdb.guide = "done"
  for _, x in ipairs(ns.Data.spells.priest) do if x.level <= 20 and x.gate ~= "talent" then W.known[x.name] = true end end
  W.fire("PLAYER_LOGIN"); W.flush()
  local _, m = ns.Core.me()
  return W, ns, m
end
local function update(W, ns) ns.Macros.apply(ns.Core.compute().macros); W.flush() end
local function type_(ns, text) local b = ns.KeyEditor.frame.name; b:SetText(text); b._scripts.OnTextChanged(b, true) end
local function shown(ns) return (ns.KeyEditor.frame.nameHint:GetText():gsub("\n", " ")) end
local function isColor(ns, c) local t = ns.KeyEditor.frame.nameHint._textColor; return t[1] == c[1] and t[2] == c[2] and t[3] == c[3] end
--- The button name a line promises.
local function promised(line) return line:match("^Button name: (.-) %(") or line:match("will show: (.+)$") end
local function hasMacro(W, name) for _, l in ipairs({ W.char, W.acc }) do for _, x in ipairs(l) do if x.name == name then return true end end end return false end

-- 1. the words, in the editor, letter by letter; no pop-up; nothing saved by typing
do
  local W, ns, m = start({ seq("Dots", 1), seq("Nuke", 2) })
  local OR, MU = ns.Widgets.ORANGE, ns.Widgets.MUTED
  update(W, ns)
  ns.UI.Open("custom")
  local p = ns.UI.panels.custom
  ns.Advanced.openEditor(p, "WBX C1")
  H.eq(shown(ns), "Button name: WBX Dots (8 characters left)", "open: the name it has")
  H.ok(isColor(ns, MU), "in the quiet colour")
  type_(ns, "Dot"); H.eq(shown(ns), "Button name: WBX Dot (9 characters left)", "updated while typing")
  type_(ns, "Elevenchars"); H.eq(shown(ns), "Button name: WBX Elevenchars (1 character left)", "one character")
  type_(ns, "Twelve chars"); H.eq(shown(ns), "Button name: WBX Twelve chars (0 characters left)", "exactly 16 is not too long")
  H.ok(isColor(ns, MU), "and not orange")
  type_(ns, "Rup's big-nuke sequence")
  H.eq(shown(ns), "WoW allows only 16 characters - the button will show: WBX Rups big nuk", "too long: the cut name")
  H.ok(isColor(ns, OR), "in orange")
  H.eq(ns.Macros.buildName("Rup's big-nuke sequence"), "WBX Rups big nuk", "from the same function")
  local bad = {}
  for _, x in ipairs(Layout.check(W, { ns.UI.frame })) do bad[#bad + 1] = x end
  H.eq(#bad, 0, "the longest line fits: " .. table.concat(bad, "; "))
  H.ok(not shown(ns):find("[|\128-\255]"), "plain words: no colour codes or symbols")
  type_(ns, "Nuke"); H.eq(shown(ns), "Button name: WBX Nuke (8 characters left)", "the lower slot gets the name itself")
  H.eq(m.customSeq[1].name .. m.customSeq[2].name, "DotsNuke", "typing saves nothing")
  type_(ns, "Dots"); H.ok(isColor(ns, MU), "short again: quiet again")
  type_(ns, "Pain first"); ns.Advanced.ef.save:Click(); update(W, ns)
  H.ok(hasMacro(W, "WBX Pain first"), "renamed to what the line said")
  -- New macro: a taken name gets its digit in the line too
  ns.Advanced.openNew(p); ns.KeyEditor.frame.choice.seq:Click()
  H.eq(shown(ns), "Button name: WBX My macro (4 characters left)", "new macro: the suggested name")
  type_(ns, "Nuke"); H.eq(shown(ns), "Button name: WBX Nuke 2 (6 characters left)", "a taken name")
  type_(ns, "Pain firsts too"); H.eq(promised(shown(ns)), "WBX Pain firsts", "cut, no space at the end")
  type_(ns, ""); H.eq(promised(shown(ns)), "WBX My key", "an empty name is saved as My key")
end

-- 2. for every kind of name the line promises exactly the name Update macros gives (new and renamed)
for _, name in ipairs({ "Dots", "My key", "Smite", "K1", "Shadow Word: Pain x", "||", "", "  WBX Boss ", "Twelve chars", "Taken twelve",
  "\195\134\195\184\195\165\195\134\195\184\195\165\195\134\195\184\195\165\195\134\195\184" }) do
  for _, new in ipairs({ true, false }) do
    local W, ns, m = start({ seq("My key", 1), seq("Taken twelve", 2), not new and seq("Old", 3) or nil })
    update(W, ns)
    local line = ns.Macros.nameHint(m, not new and 3 or nil, name)
    if new then m.customSeq[3] = seq(name, 3) else m.customSeq[3].name = name end
    m.customSeq = ns.State.cleanCustom(m.customSeq)
    update(W, ns)
    H.eq(ns.Macros.gameName("WBX C3"), promised(line), (new and "new" or "renamed") .. " \"" .. name .. "\": " .. line)
    H.ok(hasMacro(W, promised(line)), "and the game has it")
  end
end

-- 3. general slots: with this character's tag
do
  local W, ns, m = start({ seq("Dots", 1) }, function(W) for i = 1, W.maxChar do W.addMacro("mine" .. i, "/dance", true) end end)
  update(W, ns)
  for _, name in ipairs({ "Nuke", "Twelve chars" }) do
    local line, cut = ns.Macros.nameHint(m, 1, name)
    H.eq(cut, name ~= "Nuke", name .. ": the tag takes room too")
    m.customSeq[1].name = name; update(W, ns)
    H.ok(hasMacro(W, promised(line)), "general: " .. line)
  end
  H.eq(promised((ns.Macros.nameHint(m, nil, "Nova"))), ns.Macros.accountName("WBX Nova"), "a new macro goes to a general slot")
end

-- 4. a macro an account-wide keybind presses keeps its name, and the line says so; eight macros: no error
do
  local W, ns, m = start({ seq("Dots", 1) }, function(W) W.addMacro("WBX C1", "/cast Smite", true); W.bindingSet = 1 end)
  W.bindings.F = "MACRO WBX C1"
  update(W, ns)
  H.eq((ns.Macros.nameHint(m, 1, "Nuke")), "Button name: WBX C1 (kept, an account-wide keybind uses it)", "kept name")
  local all = {}
  for i = 1, 8 do all[i] = seq("Key " .. i, i) end
  m.customSeq = all
  H.eq(promised((ns.Macros.nameHint(m, nil, "Ninth"))), "WBX Ninth", "no free slot: still a line")
end
os.exit(H.report("namehint") and 0 or 1)
