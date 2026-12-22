--[[ WoWBoxer – custom key editor (the companion's "own keys", in game).
  A custom key is plain data {name, kind, aim, steps, filler, fills, reset}; the companion engine builds the macro
  (E.buildCustom) with the same targeting, pet, 255-character and warning rules as the rest of WoWBoxer. Spells are added
  from a list of learned spells or by dropping a spell from the spellbook onto the steps strip (GetCursorInfo: data
  only, nothing is cast). Saving only changes SavedVariables; the macro WBX C<n> is written by Place all
  or by dragging the key, like every other key. ]]
local _, ns = ...
local UI, W = ns.UI, ns.Widgets
local KE = {}
ns.KeyEditor = KE

local MAX_STEPS = 12
-- short labels (the dropdown never cuts them); what each kind does is in the tooltip
local KINDS = { { "single", "Single spell", "One spell, cast on the target you choose." },
  { "sequence", "Sequence", "/castsequence: each press casts the next step." },
  { "onebutton", "One button", "Each press casts a ready cooldown, otherwise the next spell of the rotation." } }
-- a Priority made before 21 Dec 2026 stays one until the player picks another kind (One button took its place)
local KIND_OLD = { "priority", "Priority", "Each press casts the first ready spell: cooldowns first, one spell without a cooldown last." }
local function kinds(d)
  if not (d and (d.kind == "priority" or d.wasPriority)) then return KINDS end
  local v = {}
  for i, k in ipairs(KINDS) do v[i] = k end
  v[#v + 1] = KIND_OLD
  return v
end
local AIMS = { { "harm", "Enemy" }, { "help", "Friendly" } }
local RESETS = { { "combat", "Reset after combat" }, { "target/combat", "Reset on new target" }, { "combat/12", "Reset after 12 s" } }

local function Core() return ns.Core end
local function E() return ns.Engine end

--- Spells that can go into a key: learned (by the companion's rules), active, with ranks, no racials or Auto Shot;
--- plus the wand's Shoot for mage, priest and warlock.
function KE.spellChoices(m, L)
  local out = {}
  for _, s in ipairs(ns.Kit.customSpellsOf(m)) do
    if (ns.Kit.learned(m, s, L) or ns.Kit.gameTalent(m, s)) and s.action ~= "passive" and s.action ~= "autoshot" and s.gate ~= "racial" and #(s.ranks or {}) > 0 then
      out[#out + 1] = s
    end
  end
  table.sort(out, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.name < b.name end)
  return out
end

--- The wand's Shoot (mage, priest, warlock): in a sequence it is never a step or the filler – a second press while the
--- wand shoots stops it (/castsequence can't use !Shoot) – so it becomes the wand line after the sequence.
--- The wand line is one setting: cdb.keyLines[name].wand (Core.wandOn), the same one the wand icon on My macros and All
--- spells turns. The draft holds it while the editor is open (draft.wand); Save writes it back (KE.commit).
local WAND = "Shoot"
function KE.isWand(name) return name == WAND end
--- One set of the spells an own macro can take (the picker, Add, a drop from the spellbook and Paste use the same).
function KE.choiceSet(m, L)
  local set = {}
  if not m then return set end
  for _, s in ipairs(KE.spellChoices(m, L or ns.Compat.playerLevel())) do set[s.name] = s end
  return set
end

--- The engine's view of a draft (what is saved): "single" is the custom priority kind with one step (single = true);
--- a one-step Priority stays a Priority (single = false); Priority and Single keep no hidden filler; a sequence's Shoot
--- (step or filler) becomes the wand line. The draft itself is never changed (switching kind back restores it).
function KE.engineDraft(c)
  local x = {}
  for k, v in pairs(c) do x[k] = v end
  x.preset = nil
  x.steps = {}
  for i, n in ipairs(c.steps or {}) do x.steps[i] = n end
  if c.kind == "single" then
    x.kind, x.steps, x.filler, x.single = "priority", { x.steps[1] }, "", true
  elseif c.kind == "priority" then
    x.filler = ""
    if #x.steps == 1 then x.single = false else x.single = nil end
  else
    x.single = nil
    local steps = {}
    for _, n in ipairs(x.steps) do if KE.isWand(n) then x.wand = true else steps[#steps + 1] = n end end
    x.steps = steps
    if KE.isWand(x.filler) then x.filler, x.wand = "", true end
  end
  x.wandSet = nil
  return x
end
--- Does this draft have a wand line to turn on or off (a wand class, an enemy macro, Shoot not one of its spells)?
--- A single spell needs its spell first.
function KE.wandApplies(m, d)
  if not d or (d.kind == "single" and #(d.steps or {}) == 0) then return false end
  return ns.Kit.wandApplies(m, KE.engineDraft(d))
end
--- The wand line on or off in the open draft (the tick, the wand chip's x, Add on Shoot, the Macro editor's tick).
function KE.setWand(on)
  local d = KE.frame and KE.frame.draft
  if not d then return end
  d.wand, d.wandSet = on and true or false, true
  KE.Refresh()
end
--- Sequence / Priority / Single spell. Shoot as a step of a Priority macro becomes the wand line in a sequence.
function KE.setKind(kind)
  local d = KE.frame.draft
  if d.kind == "priority" then d.wasPriority = true end
  if kind == "onebutton" and d.kind ~= "onebutton" then d.fills, d.reset = 0, "target/combat"
  elseif kind ~= "onebutton" and (d.fills or 0) < 1 then d.fills = 2 end
  d.kind = kind
  if kind == "sequence" or kind == "onebutton" then
    for i = #d.steps, 1, -1 do if KE.isWand(d.steps[i]) then table.remove(d.steps, i); d.wand, d.wandSet = true, true end end
  end
  KE.Refresh()
end
--- One button: the spells with a cooldown first (When ready), then the rest (Rotation); each keeps its order. A filler with
--- a cooldown is no filler: it goes to When ready. Returns how many are in When ready.
function KE.group(d)
  if not (d and d.kind == "onebutton") then return 0 end
  local by = {}
  local _, m = Core().me()
  for _, s in ipairs(m and ns.Kit.customSpellsOf(m) or {}) do by[s.name] = by[s.name] or s end
  local function ready(n) return by[n] ~= nil and E().whenReady(by[n]) end
  if d.filler ~= "" and ready(d.filler) then d.steps[#d.steps + 1] = d.filler; d.filler = "" end
  local a, b, seen = {}, {}, {}
  for _, n in ipairs(d.steps) do
    if not ready(n) then b[#b + 1] = n elseif not seen[n] then seen[n] = true; a[#a + 1] = n end
  end
  local n = #a
  for _, x in ipairs(b) do a[#a + 1] = x end
  d.steps = a
  return n
end
--- Priority: the steps that are always ready although other spells stand under them (those never cast), {[i] = true}.
function KE.blockers(m, d)
  local out = {}
  if d.kind ~= "priority" then return out end
  local by = {}
  for _, s in ipairs(ns.Kit.customSpellsOf(m)) do by[s.name] = by[s.name] or s end
  local last = #d.steps
  while last > 1 and KE.isWand(d.steps[last]) do last = last - 1 end
  for i = 1, last - 1 do
    local s = by[d.steps[i]]
    if s and not KE.isWand(s.name) and not E().whenReady(s) then out[i] = true end
  end
  return out
end
--- "Move it last": the first always-ready step goes under the others (above Shoot).
function KE.moveLast()
  local d = KE.frame and KE.frame.draft
  local _, m = Core().me()
  if not (d and m) then return end
  local i = next(KE.blockers(m, d)) and 1
  while i and not KE.blockers(m, d)[i] do i = i + 1 end
  if not i then return end
  local at = #d.steps + 1
  while at > 2 and KE.isWand(d.steps[at - 1]) do at = at - 1 end
  KE.moveStep(i, at)
end
--- An own macro as it is shared (Copy…): with its wand line on or off, when it has one. on = the draft's own state.
function KE.shareKey(m, c, name, on)
  local x = KE.engineDraft(c)
  if on == nil then on = Core().wandOn(name) end
  if ns.Kit.wandApplies(m, x) then x.wand = on and true or false else x.wand = nil end
  return ns.Share.encodeKey(x, m.cls)
end
--- Macro + warnings for the draft key (what the book will show after saving).
--- per (optional): the Macro editor's extra-line ticks {key = on}; else this macro's saved choice (and the switches).
function KE.preview(m, c, L, per)
  c = KE.engineDraft(c)
  local cdb = Core().cdb or {}
  if per == nil then
    local f = KE.frame
    local name = f and f.index and ("WBX C" .. f.index)
    per = name and cdb.keyLines and cdb.keyLines[name] or nil
  end
  if c.wand ~= nil then -- the draft's own tick
    local p = {}
    for k, v in pairs(per or {}) do p[k] = v end
    p.wand = c.wand
    per = p
  end
  local ctx = ns.Kit.keyCtx(m, m.lines, per)
  local has = ns.Kit.seqHas(m, L, nil)
  local r = E().buildCustom(m.cls, c, ctx, has, { melee = ns.Kit.isMelee(m) })
  local sp = {}
  for _, n in ipairs(c.steps or {}) do local s = has(n); if s then sp[#sp + 1] = s end end
  local filler = (c.kind ~= "priority" and c.filler and c.filler ~= "") and has(c.filler) or nil
  local warn = E().customWarnings(c.kind, sp, filler, c.aim, m.cls)
  for _, w in ipairs(KE.extraWarnings(c, sp, filler)) do warn[#warn + 1] = w end
  return r, warn
end

--- Nukes that leave a small burn: recasting them is what they are for, so they are no DoTs here.
local BURN_NUKES = { Fireball = true, Pyroblast = true, ["Holy Fire"] = true, ["Frostfire Bolt"] = true }
--- Warnings the addon adds on top of the companion's (docs: the owner's warlock key with Demon Skin + Summon Imp).
function KE.extraWarnings(c, sp, filler)
  local out = {}
  if c.kind == "priority" and c.aim == "harm" and #sp > 1 then
    for _, s in ipairs(sp) do
      if (s.durSec or 0) > 0 and (s.cdSec or 0) == 0 and not BURN_NUKES[s.name] then
        out[#out + 1] = s.name .. " is recast on every press: a macro cannot see if the DoT is still on the target. Use One button or a Sequence for DoTs."
      end
    end
  end
  if c.aim ~= "harm" then return out end
  local buffs, slow = {}, {}
  for _, s in ipairs(sp) do
    if s.action == "self" or s.action == "petself" then buffs[#buffs + 1] = s.name end
    if (tonumber(s.castLast) or 0) >= 5 then slow[#slow + 1] = s.name .. " (" .. s.castLast .. " s)" end
  end
  if #buffs > 0 then
    out[#out + 1] = table.concat(buffs, ", ") .. (#buffs == 1 and " is a buff or summon" or " are buffs or summons") ..
      ": in an Enemy macro every fight starts with " .. (#buffs == 1 and "it" or "them") .. ", and if one fails the sequence waits there. Put " ..
      (#buffs == 1 and "it" or "them") .. " on " .. (#buffs == 1 and "its" or "their") .. " own macro."
  end
  if #slow > 0 then out[#out + 1] = "Long casts: " .. table.concat(slow, ", ") .. " – the macro does nothing else meanwhile." end
  local _ = filler
  return out
end

--- One short line for a warning (the full text goes into the tooltip).
function KE.shortWarning(w)
  local one = w:match("^(.-) is a buff or summon:")
  local many = w:match("^(.-) are buffs or summons:")
  if one then return one .. ": a buff – put it on its own macro" end
  if many then return many .. ": buffs – put them on their own macro" end
  local slow = w:match("^Long casts: (.-) – ")
  if slow then return "Long cast: " .. slow end
  local dot = w:match("^(.-) is recast on every press:")
  if dot then return dot .. ": recast on every press – use One button" end
  local head = w:match("^(.-)[:;]") or w:match("^(.-)%.%s") or w
  local words, out = 0, {}
  for word in head:gmatch("%S+") do
    words = words + 1
    if words > 12 then out[#out + 1] = "…"; break end
    out[#out + 1] = word
  end
  return table.concat(out, " ")
end

--- Save a draft into the member's own macros. slot = the macro's stable slot (WBX C<slot>), nil adds a new one in the
--- lowest free slot (a hole a deleted macro left is filled first). Returns the slot or nil, reason.
function KE.save(m, c, slot)
  local S = ns.State
  local list = m.customSeq or {}
  local x = KE.engineDraft(c)
  if #x.steps == 0 and (x.filler or "") == "" then
    return nil, (x.wand and "A sequence needs a spell besides Shoot (Shoot runs after it). Or make it a Priority macro." or "Add at least one spell.")
  end
  x.wand = nil -- one setting: cdb.keyLines[name].wand
  local copy = {}
  for i, v in ipairs(list) do copy[i] = v end
  if slot then
    local cur, i = S.customAt(list, slot)
    if not cur then return nil, "That own macro is gone." end
    x.slot = cur.slot
    copy[i] = x
  else
    if #list >= S.CUSTOM_MAX then return nil, "At most " .. S.CUSTOM_MAX .. " own macros." end
    slot = S.freeSlot(list)
    if slot ~= #list + 1 then S.pinSlots(copy); x.slot = slot else x.slot = nil end
    copy[#copy + 1] = x
  end
  m.customSeq = S.cleanCustom(copy)
  return slot
end

--- Delete the own macro in `slot`. The others keep their slots (and names, targeting, extra lines, bar buttons and
--- keybinds); this slot's own targeting and extra-line choices go with it, so a new macro there starts clean.
function KE.delete(m, slot)
  local S = ns.State
  local list = m.customSeq or {}
  local _, i = S.customAt(list, slot)
  if not i then return false end
  S.pinSlots(list)
  table.remove(list, i)
  m.customSeq = S.cleanCustom(list)
  local cdb, name = Core().cdb, "WBX C" .. slot
  if cdb then
    if cdb.overrides then cdb.overrides[name] = nil end
    if cdb.keyLines then cdb.keyLines[name] = nil end
  end
  return true
end

-- ------------------------------------------------------------------ the editor frame (overlays the book)
local function spellFromCursor()
  if not _G.GetCursorInfo then return nil end
  local kind, a, b, c = _G.GetCursorInfo()
  if kind ~= "spell" then return nil end
  local id = tonumber(c) or tonumber(b) or tonumber(a)
  local name
  if _G.C_Spell and _G.C_Spell.GetSpellName and id then name = _G.C_Spell.GetSpellName(id)
  elseif _G.GetSpellInfo and id then name = _G.GetSpellInfo(id) end
  return ns.Compat.safe(name)
end

--- The Spells section of the Macro editor (UI/Advanced.lua): there is no separate window any more.
function KE.Build(parent)
  if KE.frame then return KE.frame end
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints()
  f:Hide()
  KE.frame = f

  f.title = W.text(f, "GameFontNormal", nil, W.GOLD)
  f.title:SetPoint("TOPLEFT", 10, -10)
  local nl = W.text(f, "GameFontHighlightSmall", nil, W.MUTED)
  nl:SetPoint("TOPLEFT", 10, -34)
  nl:SetText("Name")
  f.name = W.frame("EditBox", f, "InputBoxTemplate")
  f.name:SetSize(150, 20)
  f.name:SetAutoFocus(false)
  f.name:SetMaxLetters(24)
  f.name:SetPoint("LEFT", nl, "RIGHT", 10, 0)
  f.name:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  f.name:SetScript("OnTextChanged", function(self, user) if user and f.draft then f.draft.name = self:GetText(); KE.Refresh() end end)
  -- what the button will say, while you type (Macros.nameHint); orange and up to two lines when WoW cuts the name
  f.nameHint = W.text(f, "GameFontHighlightSmall", 10, W.MUTED)
  f.nameHint:SetPoint("TOPLEFT", 10, -51)
  f.nameHint:SetWidth(312)
  if f.nameHint.SetMaxLines then f.nameHint:SetMaxLines(2) end
  f.nameHint.wbxCopy = "data"

  local function cyc(width, values, key)
    return W.dropdown(f, { width = width, values = function() return values end, get = function() return f.draft and f.draft[key] end,
      set = function(v) f.draft[key] = v; KE.Refresh() end })
  end
  f.kind = W.dropdown(f, { width = 190, values = function() return kinds(f.draft) end, get = function() return f.draft and f.draft.kind end,
    set = function(v) KE.setKind(v) end })
  f.kind:SetPoint("TOPLEFT", 10, -76)
  f.aim = cyc(110, AIMS, "aim")
  f.aim:SetPoint("LEFT", f.kind, "RIGHT", 6, 0)
  f.reset = cyc(170, RESETS, "reset")
  f.reset:SetPoint("TOPLEFT", 10, -102)
  f.fills = W.dropdown(f, { width = 110, values = function() local v = {}; if f.draft and f.draft.kind == "onebutton" then v[1] = { 0, "Filler: auto" } end; for i = 1, 6 do v[#v + 1] = { i, "Filler × " .. i } end return v end,
    get = function() return f.draft and f.draft.fills end, set = function(v) f.draft.fills = v; KE.Refresh() end })
  f.fills:SetPoint("LEFT", f.reset, "RIGHT", 6, 0)
  W.ddTip(f.kind, "Kind", "Single spell: one spell. Sequence (/castsequence): each press casts the next step. One button: each press casts the first cooldown spell that is ready, otherwise the next spell of the rotation. Priority (older macros): each press casts the first spell in the list that is ready, so put spells with a cooldown first and one spell without a cooldown last.")
  W.ddTip(f.aim, "Aim", "Who the macro casts on: an enemy (your or the leader's target) or a friend.")
  f.aim:Hide()
  f.preset = W.dropdown(f, { width = 130, values = function() return KE.presetValues() end,
    get = function() return f.draft and f.draft.preset end,
    set = function(v) f.draft.preset = v; f.draft.aim = v == "enemy" and "harm" or "help"; KE.Refresh() end })
  f.preset:SetPoint("LEFT", f.kind, "RIGHT", 6, 0)
  W.ddTip(f.preset, "Targets", "Enemy: mouseover > the leader's target > your target. Friendly: mouseover > the leader > you. Myself. Or a squad pet. In Advanced mode the Macro editor has the full target list.")
  -- Advanced mode: full targeting and options, and the macro text itself (saved keys only)
  f.targeting = W.button(f, "Edit macro…", 100, 24, function()
    if f.index then local n, l, par = "WBX C" .. f.index, f.draft and f.draft.name, f:GetParent(); KE.Close(); ns.Advanced.openEditor(par, n, l) end
  end, "Advanced: the Macro editor – drag and drop targets, options and the macro text. Save this macro first.")
  f.targeting:SetPoint("BOTTOMLEFT", 258, 8)
  f.textBtn = f.targeting -- one entry point now (the Macro editor has Edit text)
  -- New macro: first the choice, Single spell or Sequence (Priority under More)
  local ch = W.box(f, 0.11, 0.085, 0.05, 1)
  ch:SetAllPoints()
  ch:SetFrameLevel((f:GetFrameLevel() or 1) + 5)
  ch:EnableMouse(true)
  ch.wbxModal = true
  ch.q = W.text(ch, "GameFontNormalLarge", 15, W.GOLD, "CENTER")
  ch.q:SetPoint("TOP", 0, -80)
  ch.q:SetText("What should the new macro do?")
  ch.q.wbxCopy = "hint"
  local function choose(kind) ch:Hide(); KE.setKind(kind) end
  ch.single = W.button(ch, "Single spell", 150, 34, function() choose("single") end, "One spell, cast on the target you choose (enemy, friend, yourself or a squad pet).")
  ch.single:SetPoint("TOPRIGHT", ch, "TOP", -8, -120)
  ch.seq = W.button(ch, "Sequence", 150, 34, function() choose("sequence") end, "Several spells: each press casts the next one (DoTs first, then a filler).")
  ch.seq:SetPoint("TOPLEFT", ch, "TOP", 8, -120)
  ch.more = W.button(ch, "One button", 150, 34, function() choose("onebutton") end, "Cooldowns when they are ready, otherwise your rotation (DoTs, then the filler). WoWBoxer sorts the spells for you.")
  ch.more:SetPoint("TOP", 0, -164)
  ch.cancel = W.button(ch, "Cancel", 80, 24, function() KE.Close() end, "Closes this. Nothing is made.")
  ch.cancel:SetPoint("BOTTOMRIGHT", -10, 8)
  ch:Hide()
  f.choice = ch
  W.ddTip(f.reset, "Starts over", "When the sequence starts again from the first step.")
  W.ddTip(f.fills, "Filler", "How many times the filler spell is cast between the other steps. Auto (One button): so many that your DoTs come back about when they run out.")

  -- steps strip: the spells as chips in order, each with a small x; drag a chip to a new place, or out to remove it;
  -- then the filler and the wand line as chips of their own (KE.layoutStrip)
  local sl = W.text(f, "GameFontNormalSmall", nil, W.GOLD)
  sl:SetPoint("TOPLEFT", 10, -130)
  sl:SetText("Steps")
  sl.wbxCopy = "label"
  local slHit = CreateFrame("Frame", nil, f)
  slHit:SetAllPoints(sl)
  W.tooltip(slHit, function(GT)
    if f.draft and f.draft.kind == "onebutton" then
      GT:AddLine("When ready", 1, 0.82, 0)
      GT:AddLine("Spells with a cooldown: each is cast as soon as it is ready again. WoWBoxer sorts the spells: one without a cooldown goes to the Rotation.", 1, 1, 1, true)
    else
      GT:AddLine("Steps", 1, 0.82, 0)
      GT:AddLine("The spells of this macro in order. Drag a step to a new place, or out of the strip to remove it (or click its x). Drop a spell from your spellbook here to add it. The filler and the wand come last.", 1, 1, 1, true)
    end
  end)
  -- the wand line, one tick for every kind of enemy macro (mage, priest, warlock)
  f.wand = W.check(f, "Wand: shoot your wand after", function(_, v) KE.setWand(v) end)
  f.wand.wbxNoDraft = true -- part of the editor's own Save, not of the page's
  f.wand:SetPoint("TOPLEFT", 124, -125)
  f.wand:Hide()
  W.tip(f.wand, "Wand", "Ends the macro with /cast !Shoot: when the spells can't be cast (no mana, cooldown, moving), the press shoots your wand. The same choice as the wand icon on My macros.")
  -- One button: a header over each group of chips
  f.stepsLabel = sl
  f.rotLabel = W.text(f, "GameFontNormalSmall", nil, W.GOLD)
  f.rotLabel:SetText("Rotation")
  f.rotLabel.wbxCopy = "label"
  f.rotLabel:Hide()
  local rlHit = CreateFrame("Frame", nil, f)
  rlHit:SetAllPoints(f.rotLabel)
  W.tip(rlHit, "Rotation", "Spells without a cooldown: one step per press, in this order, then from the start (/castsequence). The filler is cast in between; without a filler the rotation is just these spells.")
  f.strip = W.box(f, 0.05, 0.04, 0.025, 0.95)
  f.split = f.strip:CreateTexture(nil, "ARTWORK")
  f.split:SetColorTexture(1, 0.82, 0, 0.5)
  f.split:SetSize(1, 26)
  f.split:Hide()
  f.rotEmpty = W.line(f.strip, "GameFontHighlightSmall", nil, W.MUTED)
  f.rotEmpty:SetText("add a spell without a cooldown")
  f.rotEmpty.wbxCopy = "hint"
  f.rotEmpty:Hide()
  f.strip:SetPoint("TOPLEFT", 10, -146)
  f.strip:SetSize(312, 34)
  f.strip:EnableMouse(true)
  local function drop()
    local name = spellFromCursor()
    if not name then return end
    ns.Bars.clearCursor("macro editor: spell dropped")
    KE.addStep(name, KE.dropIndex())
  end
  f.strip:SetScript("OnReceiveDrag", drop)
  f.strip:SetScript("OnMouseUp", drop)
  --- One chip: an icon with a small x in its corner. onX = what the x does.
  local function chip(onX, xTitle, xTip)
    local b = CreateFrame("Button", nil, f.strip)
    b.icon = W.icon(b, 22, true)
    b.icon:SetPoint("CENTER")
    b:SetScript("OnClick", function() if spellFromCursor() then drop() end end) -- a spell on the cursor is added
    b:SetScript("OnReceiveDrag", drop)
    b.count = W.text(b, "GameFontNormalSmall", 9, { 1, 1, 1 })
    b.count:SetPoint("BOTTOMRIGHT", 0, 0)
    b.count.wbxCopy = "data"
    local x = CreateFrame("Button", nil, b)
    x:SetSize(11, 11)
    x:SetPoint("TOPRIGHT", 2, 3)
    x.bg = x:CreateTexture(nil, "BACKGROUND")
    x.bg:SetAllPoints()
    x.bg:SetColorTexture(0.45, 0.07, 0.05, 0.95)
    x.t = W.text(x, "GameFontNormalSmall", 9, { 1, 1, 1 }, "CENTER")
    x.t:SetPoint("CENTER", 0, 0)
    x.t:SetText("x")
    x.t.wbxCopy = "data"
    x:SetScript("OnClick", onX)
    W.tip(x, xTitle, xTip)
    b.x = x
    b:Hide()
    return b
  end
  f.stepBtns = {}
  for i = 1, MAX_STEPS do
    local b
    b = chip(function() KE.removeStep(b.i) end, "Remove", "Takes this step out of the macro.")
    b.i = i
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(self) KE.drag = self.i; self:SetAlpha(0.4); f.mark:Show() end)
    b:SetScript("OnDragStop", function(self) self:SetAlpha(1); f.mark:Hide(); KE.dropStep() end)
    W.tooltip(b, function(GT)
      GT:AddLine(f.draft and f.draft.steps[b.i] or "", 1, 0.82, 0)
      local d = f.draft
      if d and d.kind == "onebutton" then
        local cd = f.cds and f.cds[d.steps[b.i]] or 0
        if b.i <= (f.readyN or 0) then
          GT:AddLine("When ready" .. (cd > 0 and (" (" .. string.format("%g", cd) .. " s cooldown)") or "") .. ": cast as soon as it can be cast again.", 1, 1, 1, true)
        else GT:AddLine("Rotation (no cooldown): one step per press, in this order, again and again.", 1, 1, 1, true) end
      end
      if b.bad then GT:AddLine("Always ready: the steps under it never cast. Move it last.", 1, 0.4, 0.35, true) end
      GT:AddLine("Drag to move it, drag it out to remove it", 0.66, 0.6, 0.49)
    end)
    b.red = b:CreateTexture(nil, "BACKGROUND")
    b.red:SetAllPoints()
    b.red:SetColorTexture(0.9, 0.12, 0.08, 1)
    b.red:Hide()
    f.stepBtns[i] = b
  end
  f.fillChip = chip(function() f.draft.filler = ""; KE.Refresh() end, "No filler", "Takes the filler out of the sequence.")
  W.tooltip(f.fillChip, function(GT)
    GT:AddLine("Filler: " .. (f.draft and f.draft.filler or ""), 1, 0.82, 0)
    GT:AddLine("Cast between the other steps. How often: Filler × N.", 0.66, 0.6, 0.49, true)
  end)
  f.wandChip = chip(function() KE.setWand(false) end, "Wand off", "Takes the wand line out of this macro (the same as the Wand tick).")
  W.setIcon(f.wandChip.icon, "INV_Wand_01")
  W.tip(f.wandChip, "then Shoot (wand)", "The last line of the macro: when the spells can't be cast, the press shoots your wand.")
  -- where a dragged step lands: a gold line between two chips
  f.mark = CreateFrame("Frame", nil, f.strip)
  f.mark:SetSize(2, 28)
  f.mark.t = f.mark:CreateTexture(nil, "OVERLAY")
  f.mark.t:SetAllPoints()
  f.mark.t:SetColorTexture(1, 0.82, 0, 1)
  f.mark:SetScript("OnUpdate", function(self)
    local at = KE.dropIndex()
    self.t:SetShown(at ~= nil)
    if at then self:ClearAllPoints(); self:SetPoint("LEFT", KE.gapX(at) - 1, 0) end
  end)
  f.mark:Hide()
  f.fillerText = W.line(f, "GameFontHighlightSmall", nil, W.TEXT)
  f.fillerText:SetPoint("TOPLEFT", f.strip, "BOTTOMLEFT", 0, -6)
  f.fillerText:SetWidth(312)
  f.fillerText.wbxCopy = "hint"
  local fHit = CreateFrame("Frame", nil, f)
  fHit:SetAllPoints(f.fillerText)
  W.tip(fHit, "Filler", "A sequence macro can repeat one spell between the other steps. Pick it with Filler in the spell list; set how often with Filler × N. " ..
    "Shoot (wand) is never a step or the filler of a sequence: tick Wand and it runs after it. The x on a chip takes it out.")

  -- Priority: one click puts an always-ready step under the others
  f.moveLast = W.button(f, "Move it last", 90, 18, function() KE.moveLast() end, "The step marked red is always ready, so the steps under it never cast. This puts it last.")
  f.moveLast:SetPoint("TOPRIGHT", f.strip, "BOTTOMRIGHT", 0, -3)
  f.moveLast:Hide()

  -- spell picker (right)
  local pl = W.text(f, "GameFontNormal", nil, W.GOLD)
  pl:SetPoint("TOPLEFT", 340, -10)
  pl:SetText("Your spells")
  pl.wbxCopy = "label"
  local sf, content = W.scroll(f, 290, 250)
  sf:SetPoint("TOPLEFT", 340, -30)
  f.pick, f.pickSf = content, sf
  f.pickPool = W.pool(content, function(par)
    local r = CreateFrame("Frame", nil, par)
    r:SetSize(286, 22)
    r.icon = W.icon(r, 18)
    r.icon:SetPoint("LEFT", 2, 0)
    r.fill = W.button(r, "Filler", 48, 18, function()
      if KE.isWand(r.spell.name) then KE.setWand(true); return end
      f.draft.filler = r.spell.name
      KE.Refresh()
    end,
      "Makes this spell the filler: it is cast between the steps (sequence macros only).")
    r.fill:SetPoint("RIGHT", 0, 0)
    r.add = W.button(r, "Add", 44, 18, function() KE.addStep(r.spell.name) end, "Adds this spell as the next step of the macro.")
    r.add:SetPoint("RIGHT", r.fill, "LEFT", -4, 0)
    r.check = r:CreateTexture(nil, "OVERLAY")
    r.check:SetSize(14, 14)
    r.check:SetPoint("RIGHT", r.add, "LEFT", -2, 0)
    r.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    r.name = W.line(r, "GameFontHighlightSmall", nil, W.TEXT)
    r.name:SetPoint("LEFT", 24, 0)
    r.name:SetPoint("RIGHT", r.check, "LEFT", -2, 0)
    r.name.wbxCopy = "data"
    W.tooltip(r, function(GT)
      GT:AddLine(r.spell and r.spell.name or "", 1, 0.82, 0)
      if r.inKey then GT:AddLine("Already in this macro", 0.56, 0.75, 0.42) end
    end)
    return r
  end)

  -- the macro as WoW will run it: one command per line, wraps inside the box, grows downwards with a scroll bar
  local pv = W.box(f, 0.05, 0.04, 0.025, 0.95)
  pv:SetPoint("TOPLEFT", 10, -204)
  pv:SetSize(312, 142) -- Paste… / Copy… sit under the box, next to the character count
  local MW = 312 - 12 - W.SCROLLBAR
  local msf, mc = W.scroll(pv, MW, 142 - 12)
  msf:SetPoint("TOPLEFT", 6, -6)
  f.macroSf, f.macroContent = msf, mc
  f.body = W.text(mc, "GameFontHighlightSmall", 10, { 0.72, 0.8, 0.62 })
  f.body:SetPoint("TOPLEFT", 0, 0)
  f.body:SetWidth(MW)
  f.body:SetJustifyV("TOP")
  if f.body.SetNonSpaceWrap then f.body:SetNonSpaceWrap(false) end -- lines are broken at , ] ; or spaces (W.wrapMacro)
  f.body.wbxCopy = "data"
  f.bodyW = MW
  f.info = W.text(f, "GameFontHighlightSmall", nil, W.MUTED)
  f.info:SetPoint("TOPLEFT", pv, "BOTTOMLEFT", 2, -4)
  f.info.wbxCopy = "status"
  local iHit = CreateFrame("Frame", nil, f)
  iHit:SetAllPoints(f.info)
  W.tooltip(iHit, function(GT) GT:AddLine("Characters", 1, 0.82, 0); GT:AddLine(f.infoTip or "A macro holds at most 255 characters.", 1, 1, 1, true) end)
  -- warnings: an orange ! and at most two short lines; the full text in the tooltip
  f.warnIcon = f:CreateTexture(nil, "ARTWORK")
  f.warnIcon:SetSize(16, 16)
  f.warnIcon:SetPoint("TOPLEFT", 340, -292)
  f.warnIcon:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
  f.warn = W.text(f, "GameFontHighlightSmall", nil, W.ORANGE)
  f.warn:SetPoint("TOPLEFT", 362, -294)
  f.warn:SetWidth(290)
  f.warn:SetJustifyV("TOP")
  if f.warn.SetMaxLines then f.warn:SetMaxLines(2) end
  f.warn.wbxCopy = "warn"
  local wHit = CreateFrame("Frame", nil, f)
  wHit:SetAllPoints(f.warn)
  W.tooltip(wHit, function(GT)
    GT:AddLine("Warnings", 1, 0.54, 0.24)
    for _, w in ipairs(f.warnList or {}) do GT:AddLine(w, 1, 1, 1, true) end
  end)

  f.save = W.button(f, "Save macro", 100, 24, function()
    local _, m = Core().me()
    if not m then return end
    local idx, err = KE.save(m, f.draft, f.index)
    if not idx then Core().print("|cffff8a80" .. err .. "|r"); return end
    KE.applyPreset(idx, f.draft.preset)
    Core().log("info", "own macro: C" .. idx .. " saved as " .. tostring((ns.State.customAt(m.customSeq, idx) or {}).name) .. " (" .. tostring((ns.State.customAt(m.customSeq, idx) or {}).kind) .. ")")
    KE.Close()
    if UI.panels and UI.panels.custom then UI.panels.custom.selected = "WBX C" .. idx end
    Core().changed()
  end, "Saves this own macro. It is created in the game when you place it or press Place all.")
  f.save:SetPoint("BOTTOMRIGHT", -10, 8)
  f.cancel = W.button(f, "Cancel", 80, 24, function() KE.Close() end, "Closes the editor without saving.")
  f.cancel:SetPoint("RIGHT", f.save, "LEFT", -6, 0)
  f.delete = W.button(f, "Delete macro", 90, 24, function(self)
    if not self.armed then self.armed = true; W.setLabel(self, "Sure?"); return end
    local _, m = Core().me()
    if m and f.index then KE.delete(m, f.index); Core().log("info", "own macro: deleted C" .. f.index) end
    KE.Close(); Core().changed()
  end, "Deletes this own macro from WoWBoxer (click twice). The game macro is removed the next time you update your macros.")
  f.paste = W.button(f, "Paste…", 70, 24, function()
    ns.CopyBox.ShowPaste(function(d) KE.usePasted(d) end)
  end, "Paste a macro someone gave you (a WoWBoxer macro or plain macro text). Only the spell names are used.")
  f.copy = W.button(f, "Copy…", 70, 24, function()
    local _, m = Core().me()
    if not (m and f.draft) then return end
    -- the text the editor shows (with its targeting and extra lines); a frozen macro: the player's own text
    local A = ns.Advanced
    local ov = f.index and Core().cdb.overrides["WBX C" .. f.index]
    local text = ov and ov.text and not KE.dirty() and ov.text or nil
    if not text and A.ef and A.ef:IsShown() and A.ef.own then A.refreshEditor(); text = A.ef.body end
    if not text or text == "" then text = KE.preview(m, f.draft, ns.Compat.playerLevel()).macro end
    ns.CopyBox.ShowCopy("Copy \"" .. (f.draft.name or "My macro") .. "\"", text, KE.shareKey(m, f.draft, nil, f.draft.wand))
  end, "Shows the macro text and a WoWBoxer macro, ready to copy and give to others.")
  f.copy:SetPoint("TOPRIGHT", pv, "BOTTOMRIGHT", 0, -4)
  f.paste:ClearAllPoints(); f.paste:SetPoint("RIGHT", f.copy, "LEFT", -6, 0)
  f.delete:SetPoint("LEFT", f.copy, "RIGHT", 6, 0)
  -- the Macro editor's Save / Cancel / Edit macro… do this now (one window for every macro)
  f.save:SetScript("OnClick", function() ns.Advanced.saveEditor() end); f.save:Hide()
  f.cancel:SetScript("OnClick", function() KE.Close() end); f.cancel:Hide()
  f.targeting:Hide()
  return f
end

--- Put a pasted key into the draft: spells this class does not have are left out (and named).
function KE.usePasted(d)
  local f = KE.frame
  local _, m = Core().me()
  if not m then return end
  if not (f and f.draft) then -- the editor was closed while the paste box was open: the spells go into a new macro
    UI.Open("custom")
    ns.Advanced.openNew(UI.panels.custom)
    f = KE.frame
    if not (f and f.draft) then return end
  end
  f.choice:Hide()
  local known = KE.choiceSet(m)
  local steps, dropped = {}, {}
  for _, n in ipairs(d.steps or {}) do if known[n] and #steps < MAX_STEPS then steps[#steps + 1] = n else dropped[#dropped + 1] = n end end
  local filler = d.filler or ""
  if filler ~= "" and not known[filler] then dropped[#dropped + 1] = filler; filler = "" end
  local x = f.draft
  local kind = d.kind
  if kind == "priority" and #steps == 1 and d.single ~= false then kind = "single" end
  x.kind, x.aim, x.steps, x.filler, x.fills, x.reset = kind, d.aim, steps, filler, d.fills or 1, d.reset or "combat"
  if type(d.wand) == "boolean" then x.wand, x.wandSet = d.wand, true end -- else the tick stays as it is
  if kind ~= "priority" and kind ~= "single" then -- Shoot in a pasted sequence: the wand line, never a step or the filler
    local keep = {}
    for _, n in ipairs(x.steps) do if KE.isWand(n) then x.wand, x.wandSet = true, true else keep[#keep + 1] = n end end
    x.steps = keep
    if KE.isWand(x.filler) then x.filler, x.wand, x.wandSet = "", true, true end
  end
  if d.name and d.name ~= "" and d.name ~= "Pasted macro" then x.name = d.name; f.name:SetText(d.name) end
  if #dropped > 0 then Core().print("|cfff0b43cLeft out (not a " .. (ns.Data.classes[m.cls] and ns.Data.classes[m.cls].n or m.cls) .. " spell):|r " .. table.concat(dropped, ", ")) end
  local note = ns.CopyBox and ns.CopyBox.droppedNote and ns.CopyBox.droppedNote(d)
  if note then Core().print("|cfff0b43c" .. note .. "|r") end
  ns.Advanced.flow("pasted into " .. (f.index and ("C" .. f.index) or "a new macro") .. ": " .. #x.steps .. " step(s), " .. #dropped .. " left out")
  KE.Refresh()
end

--- Where the cursor is over the strip: the place 1..#steps+1 a step dropped now would get, nil outside the strip.
function KE.dropIndex()
  local f = KE.frame
  if not (f and f.draft and _G.GetCursorPosition) then return nil end
  local x, y = _G.GetCursorPosition()
  local k = f.strip:GetEffectiveScale() or 1
  x, y = x / k, y / k
  local l, r, top, bottom = f.strip:GetLeft(), f.strip:GetRight(), f.strip:GetTop(), f.strip:GetBottom()
  local slack = 6 -- a little beside the strip still counts: only a clear drag out removes
  if not (l and r and top and bottom) or x < l - slack or x > r + slack or y > top + slack or y < bottom - slack then return nil end
  local best, dist = 1, nil
  for at = 1, (f.shownSteps or 0) + 1 do
    local away = math.abs(x - l - KE.gapX(at))
    if dist == nil or away < dist then best, dist = at, away end
  end
  return best
end
--- The x of the gap before chip `at` in the strip (One button has a space between its two groups).
function KE.gapX(at)
  local f = KE.frame
  return 5 + (at - 1) * (f.pitch or 25) + (((f.readyN or 0) > 0 or f.grouped) and at > (f.readyN or 0) and (f.groupGap or 0) or 0)
end
--- Take step i out. Shoot as a step (Priority): the wand is off then, no wand line comes in its place.
function KE.removeStep(i)
  local d = KE.frame and KE.frame.draft
  if not (d and d.steps[i]) then return end
  if KE.isWand(table.remove(d.steps, i)) then d.wand, d.wandSet = false, true end
  KE.Refresh()
end
--- Move step i to the gap `at` (1 = before the first, #steps+1 = after the last).
function KE.moveStep(i, at)
  local d = KE.frame and KE.frame.draft
  if not (d and d.steps[i]) then return end
  if at > i then at = at - 1 end
  if at ~= i then table.insert(d.steps, math.max(1, math.min(#d.steps, at)), table.remove(d.steps, i)) end
  KE.Refresh()
end
--- A dragged step is let go: between two steps = there, outside the strip = removed.
function KE.dropStep()
  local i = KE.drag
  KE.drag = nil
  if not i then return end
  local at = KE.dropIndex()
  if at then KE.moveStep(i, at) else KE.removeStep(i) end
end

--- Add a spell as a step: last, or at place `at`.
function KE.addStep(name, at)
  local f = KE.frame
  if not f or not f.draft then return end
  local _, m = Core().me()
  -- the same list the picker shows: class spells, Shoot, book and talent spells you have at this level
  if not KE.choiceSet(m)[name] then
    Core().print("|cffff8a80" .. tostring(name) .. " can't go into a macro: not one of your spells at this level.|r"); return false
  end
  local d = f.draft
  if (d.kind == "sequence" or d.kind == "onebutton") and KE.isWand(name) then KE.setWand(true); return true end -- the wand line
  if d.kind == "single" then d.steps[1] = name; KE.Refresh(); return true end -- the other steps stay for Sequence
  if #d.steps >= MAX_STEPS then Core().print("A macro holds at most " .. MAX_STEPS .. " steps."); return false end
  table.insert(d.steps, math.min(#d.steps + 1, at or (#d.steps + 1)), name)
  KE.Refresh()
  return true
end

--- Targeting presets: Enemy, Friendly, Myself and each squad pet (Hunters and Warlocks in the squad).
function KE.presetValues()
  local v = { { "enemy", "Enemy" }, { "friendly", "Friendly" }, { "self", "Myself" } }
  for _, m in ipairs(ns.Override.squadPets(ns.Override.ctx())) do v[#v + 1] = { "pet:" .. m.name, "Friendly: " .. m.name .. "'s pet" } end
  return v
end
--- The preset of a saved macro (from its aim and its override).
function KE.presetOf(index, aim)
  local ov = Core().cdb.overrides["WBX C" .. index]
  local t = ov and ov.targets
  if t and #t == 1 and t[1].who == "player" then return "self" end
  if t and #t == 2 and t[2].who == "member" and t[2].pet then return "pet:" .. t[2].name end
  return aim == "help" and "friendly" or "enemy"
end
--- After saving: the preset as WoWBoxer data (Myself / a pet = an override; Enemy / Friendly = the engine's own).
function KE.applyPreset(index, preset)
  local name = "WBX C" .. index
  local pet = preset and preset:match("^pet:(.+)$")
  if preset == "self" then Core().cdb.overrides[name] = ns.Override.clean({ targets = { { who = "player", help = true } } })
  elseif pet then Core().cdb.overrides[name] = ns.Override.clean({ targets = { { who = "mouseover", help = true, nodead = true }, { who = "member", name = pet, pet = true, help = true, nodead = true } } })
  else
    local ov = Core().cdb.overrides[name]
    if ov and not ov.text and not (ns.Advanced and ns.Advanced.on()) then Core().cdb.overrides[name] = nil end
  end
end

--- The editor's kind of a saved own macro: a one-step Priority made as Single spell (or saved before 1.3.0) is Single.
function KE.kindOf(src)
  if src.kind == "priority" and #(src.steps or {}) == 1 and src.single ~= false then return "single" end
  return src.kind
end
--- Open the editor for the own macro in `slot` (WBX C<slot>) of this character (nil = new macro).
function KE.Open(parent, slot)
  local _, m = Core().me()
  if not m then return end
  local f = KE.Build(parent)
  if f:GetParent() ~= parent then f:SetParent(parent); f:ClearAllPoints(); f:SetAllPoints(parent); f:SetFrameLevel((parent:GetFrameLevel() or 1) + 20) end
  local src = slot and ns.State.customAt(m.customSeq, slot)
  f.index = src and slot or nil
  local index = f.index
  f.draft = { id = src and src.id or nil, name = src and src.name or "My macro", kind = src and KE.kindOf(src) or "sequence",
    aim = src and src.aim or "harm", steps = {}, filler = src and src.filler or "", fills = src and src.fills or 2,
    reset = src and src.reset or "combat", wand = Core().wandOn(index and ("WBX C" .. index) or nil) and true or false }
  for i, s in ipairs(src and src.steps or {}) do f.draft.steps[i] = s end
  f.draft.preset = index and src and KE.presetOf(index, src.aim) or "enemy"
  f.choice:SetShown(f.index == nil) -- a new macro starts with the choice
  f.orig = KE.sig(f.draft) -- unsaved changes = the draft differs from this
  f.name:SetText(f.draft.name)
  f.title:SetText(f.index and ("Edit own macro " .. f.index) or "New macro")
  f.delete:SetShown(f.index ~= nil)
  f.targeting:SetShown(false); f.save:Hide(); f.cancel:Hide()
  f.targeting:SetEnabled(f.index ~= nil); f.textBtn:SetEnabled(f.index ~= nil)
  f.delete.armed = false; W.setLabel(f.delete, "Delete macro")
  f:Show()
  KE.Refresh()
end
function KE.Close()
  if KE.frame then KE.frame:Hide(); KE.frame.draft = nil end
  if ns.Advanced and ns.Advanced.ef then ns.Advanced.ef:Hide() end
end
--- Save the draft (the Macro editor's Save). Returns the own macro's index or nil, reason.
function KE.commit()
  local f = KE.frame
  local _, m = Core().me()
  if not (f and f.draft and m) then return nil, "Nothing to save." end
  local idx, err = KE.save(m, f.draft, f.index)
  if not idx then return nil, err end
  KE.applyPreset(idx, f.draft.preset)
  f.index = idx
  -- the wand tick becomes this macro's own choice when it was clicked, or when it is not what the macro has now
  local name, x = "WBX C" .. idx, KE.engineDraft(f.draft)
  if ns.Kit.wandApplies(m, x) and (f.draft.wandSet or x.wand ~= Core().wandOn(name)) then
    Core().setKeyLine(name, "wand", x.wand)
    if ns.Draft then ns.Draft.forgetKey(name) end -- saved here: not part of the page's draft
  end
  Core().log("info", "own macro: C" .. idx .. " saved as " .. tostring((ns.State.customAt(m.customSeq, idx) or {}).name) .. " (" .. tostring((ns.State.customAt(m.customSeq, idx) or {}).kind) .. ")")
  return idx
end
function KE.IsOpen() return KE.frame ~= nil and KE.frame:IsShown() end
--- A draft as one string (to tell whether it changed).
function KE.sig(d)
  if not d then return "" end
  return table.concat({ tostring(d.name), tostring(d.kind), tostring(d.aim), tostring(d.filler), tostring(d.fills), tostring(d.reset),
    tostring(d.preset), tostring(d.wand and true or false), table.concat(d.steps or {}, ";") }, "|")
end
--- Can this draft be saved (at least one spell besides the wand line)?
function KE.canSave(d)
  if not d then return false end
  local x = KE.engineDraft(d)
  return #x.steps > 0 or (x.kind ~= "priority" and (x.filler or "") ~= "")
end
--- Does the open draft have unsaved changes?
function KE.dirty() local f = KE.frame; return f ~= nil and f.draft ~= nil and KE.sig(f.draft) ~= f.orig end

function KE.Refresh()
  local f = KE.frame
  if not f or not f:IsShown() or not f.draft then return end
  local _, m = Core().me()
  if not m then return end
  local L = ns.Compat.playerLevel()
  local d = f.draft
  local hint, cut = ns.Macros.nameHint(m, f.index, d.name)
  local hc = cut and W.ORANGE or W.MUTED
  f.nameHint:SetText((hint:gsub(" %- the button", " -\nthe button"))) -- too long for one line: the name stays whole on the second
  f.nameHint:SetTextColor(hc[1], hc[2], hc[3])
  f.kind.Refresh(); f.aim.Refresh(); f.reset.Refresh(); f.fills.Refresh(); f.preset.Refresh()
  local one = d.kind == "onebutton"
  local seq = d.kind == "sequence" or one
  f.readyN, f.grouped = KE.group(d), one
  f.reset:SetShown(seq); f.fills:SetShown(seq)
  local byName = {}
  for _, s in ipairs(ns.Kit.customSpellsOf(m)) do byName[s.name] = byName[s.name] or s end
  -- Single spell shows (and saves) the first step only; the other steps stay in the draft for Sequence / Priority
  local shownSteps = d.kind == "single" and math.min(1, #d.steps) or #d.steps
  local wandCan = KE.wandApplies(m, d)
  local wandOn = wandCan and d.wand or false
  f.wand:SetShown(wandCan)
  f.wand:SetChecked(d.wand and true or false)
  -- the chips: steps, filler, wand; closer together when there are many
  local fillOn = seq and d.filler ~= ""
  local n = shownSteps + (fillOn and 1 or 0) + (wandOn and 1 or 0)
  -- One button: the rotation starts under its own header, so an almost empty first group keeps room for its header
  local pitch = math.min(26, math.floor((one and 296 or 304) / math.max(1, n)))
  if one and f.readyN < 3 then pitch = math.min(26, math.floor((304 - 76) / math.max(1, n - f.readyN))) end
  f.groupGap = one and math.max(8, 76 - f.readyN * pitch) or 0
  f.pitch, f.shownSteps = pitch, shownSteps
  local bad = KE.blockers(m, d)
  local at = 0
  local function put(b, icon)
    b:SetSize(pitch - 2, pitch - 2)
    b.icon:SetSize(pitch - 4, pitch - 4)
    b:ClearAllPoints()
    b:SetPoint("LEFT", KE.gapX(at + 1), 0)
    if icon then W.setIcon(b.icon, icon) end
    at = at + 1
    b:Show()
  end
  for i, b in ipairs(f.stepBtns) do
    local s = i <= shownSteps and d.steps[i] or nil
    if s then put(b, byName[s] and byName[s].icon or "INV_Misc_QuestionMark") else b:Hide() end
    b.bad = s ~= nil and bad[i] or false
    b.red:SetShown(b.bad)
  end
  f.moveLast:SetShown(next(bad) ~= nil)
  f.fillerText:SetWidth(next(bad) and 216 or 312)
  f.stepsLabel:SetText(one and "When ready" or "Steps")
  f.rotLabel:SetShown(one); f.split:SetShown(one)
  local noRot = one and #d.steps > 0 and #d.steps == f.readyN and d.filler == ""
  f.rotEmpty:SetShown(noRot)
  f.cds = {}
  for name, s in pairs(byName) do f.cds[name] = s.cdSec end
  if one then
    f.rotEmpty:ClearAllPoints(); f.rotEmpty:SetPoint("LEFT", KE.gapX(f.readyN + 1) + 2 + (wandOn and pitch or 0), 0) -- after the wand chip; f.rotEmpty:SetPoint("RIGHT", -4, 0)
    local x = KE.gapX(f.readyN + 1)
    f.rotLabel:ClearAllPoints(); f.rotLabel:SetPoint("TOPLEFT", 10 + x, -130)
    f.split:ClearAllPoints(); f.split:SetPoint("LEFT", x - 5, 0)
  end
  -- the wand tick: on the header line, or under the strip when that line has two headers
  f.wand:ClearAllPoints()
  if one then f.wand:SetPoint("TOPLEFT", 6, -181) else f.wand:SetPoint("TOPLEFT", 124, -125) end
  if fillOn then put(f.fillChip, byName[d.filler] and byName[d.filler].icon or "INV_Misc_QuestionMark"); f.fillChip.count:SetText("×" .. ((one and d.fills == 0) and (E().buildCustom(m.cls, KE.engineDraft(d), ns.Kit.keyCtx(m, m.lines, { wand = d.wand }), ns.Kit.seqHas(m, L, nil), {}).fills or 1) or d.fills)) else f.fillChip:Hide() end
  if wandOn then put(f.wandChip) else f.wandChip:Hide() end
  -- the macro as it is now: the wand line is the first thing left out when it gets too long
  local r, warn = KE.preview(m, d, L)
  local wandIn = wandOn and (r.kind == "empty" or r.macro:find("!Shoot", 1, true) ~= nil)
  local ft
  if seq then
    ft = (d.filler ~= "" and ("Filler: |cffffd100" .. d.filler .. "|r ×" .. d.fills)) or "|cff9d9d9dNo filler|r"
  elseif d.kind == "single" then
    ft = #d.steps > 1 and "|cfff0b43cSingle uses the first spell|r (Sequence keeps the others)" or "One spell"
  else ft = "Top spell first" end
  if wandOn then ft = ft .. (wandIn and " · then |cffffd100Shoot|r (wand)" or " · |cfff0b43cno room for Shoot (wand)|r") end
  if one then -- the chips say it all; here what did not fit
    ft = (r.left and #r.left > 0 and not r.timed) and ("|cfff0b43cNo room for: " .. table.concat(r.left, ", ") .. "|r") or ""
    if wandCan and ft ~= "" then warn[#warn + 1] = "Left out to fit 255 characters: " .. table.concat(r.left, ", ") .. "."; ft = "" end
    if r.timed and #r.left > 0 then
      table.insert(warn, 1, "Left out: " .. table.concat(r.left, ", ") .. ". This game stops a macro at a spell on cooldown, so One button is one timed sequence, and these would make it stand still. Give them their own macro.")
    end
    if noRot then table.insert(warn, 1, "The rotation is empty: while these spells are on cooldown a press casts nothing. Add a spell without a cooldown.") end
  end
  f.fillerText:SetText(ft)
  -- picker
  f.pickPool:reset()
  local inKey = {}
  for i, s in ipairs(d.steps) do if i <= shownSteps then inKey[s] = true end end
  if seq and d.filler ~= "" then inKey[d.filler] = true end -- Priority / Single have no filler: no gold tick for it
  if wandOn then inKey[WAND] = true end
  local y = 0
  for _, s in ipairs(KE.spellChoices(m, L)) do
    local row = f.pickPool:get()
    row.spell, row.inKey = s, inKey[s.name] or false
    row:SetPoint("TOPLEFT", 0, -y)
    y = y + 23
    W.setIcon(row.icon, s.icon)
    row.name:SetText(s.name)
    local c = row.inKey and W.GOLD or W.TEXT
    row.name:SetTextColor(c[1], c[2], c[3])
    row.check:SetShown(row.inKey)
    row.fill:SetShown(seq and not KE.isWand(s.name)) -- Shoot is never the filler (it would stop the wand)
  end
  f.pick:SetHeight(math.max(y, 10))
  W.tidyScroll(f.pickSf, y)
  -- preview
  f.leftOut = r.left
  if r.kind == "empty" then f.body:SetText("|cff9d9d9dAdd spells|r"); f.info:SetText(""); f.infoTip = nil
  else
    f.body:SetText(W.wrapMacro(r.macro, f.bodyW, 10))
    f.info:SetText((r.tooLong and "|cffff8a80" or "") .. #r.macro .. "/255" .. (r.tooLong and "|r" or ""))
    f.infoTip = #r.macro .. " of 255 characters." .. ((r.left and #r.left > 0) and (" Left out to fit: " .. table.concat(r.left, ", ") .. ".") or r.compact and " Shortened to fit." or "") .. (r.tooLong and " Too long: remove a step." or "")
  end
  local th = f.body:GetStringHeight() or 10
  f.macroContent:SetHeight(math.max(10, math.ceil(th)))
  W.tidyScroll(f.macroSf, th)
  f.warnList = warn
  local short = {}
  for i, w in ipairs(warn) do if i <= 2 then short[#short + 1] = KE.shortWarning(w) end end
  if #warn > 2 then short[2] = short[2] .. " (+" .. (#warn - 2) .. ")" end
  f.warn:SetText(table.concat(short, "\n"))
  f.warnFull = table.concat(warn, "\n")
  f.warnIcon:SetShown(#warn > 0)
  f.save:SetEnabled(KE.canSave(d))
  -- the Macro editor's Save, preview and targeting follow the spells at once (Save greyed until there is a spell)
  local A = ns.Advanced
  if A and A.ef and A.ef:IsShown() and A.ef.own and A.refreshEditor and not KE.inRefresh then
    KE.inRefresh = true
    local ok, err = pcall(A.refreshEditor)
    KE.inRefresh = nil
    if not ok then error(err, 0) end
  end
end

return KE
