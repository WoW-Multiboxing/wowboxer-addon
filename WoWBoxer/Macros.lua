--[[ WoWBoxer – macros.
  desired(m)  -> the WBX macros this character should have at its level (names are stable: WBX K1.., S1/S2, C1.., helpers;
                 in the game an own macro C1.. is called WBX <the player's name>, M.ownNames)
  plan(list)  -> diff against the character's existing WBX macros: create / update / same / noslot / invalid
  apply(plan) -> CreateMacro / EditMacro, out of combat only (the caller queues it otherwise)
  Never touches a macro whose name does not start with WBX. ]]
local _, ns = ...
local M = {}
ns.Macros = M

local E, K, R, C = ns.Engine, ns.Kit, ns.Rules, ns.Compat
local function Core() return ns.Core end

M.ICON = 134400 -- the "?" icon: #showtooltip then shows the spell
M.ORDER = { "K1", "K2", "K3", "K4", "K5", "K6", "K7", "K8", "S1", "S2", "C1", "C2", "C3", "C4", "C5", "C6", "C7", "C8",
  "Invite", "Invite2", "Follow", "FollowLead", "Assist", "Target", "Focus", "PetBack", "Wand" }
local SEQ_KEY = { dps = "S1", heal = "S2" }
--- Helper keys run no spell, so #showtooltip cannot pick an icon: each gets a picture that says what it does.
M.HELPER_ICON = { Follow = "Ability_Tracking", Assist = "Ability_Hunter_SniperShot", Focus = "Spell_Holy_MindVision",
  PetBack = "Ability_Seal", Invite = "INV_Letter_01", Invite2 = "INV_Letter_01", Target = "Ability_TownWatch",
  FollowLead = "Ability_Rogue_Sprint", Wand = "INV_Wand_01" }

-- ------------------------------------------------------------------ squad keys (docs/squad-v2-simple.md §3)
-- The player ticks which ones this character gets (cdb.squadKeys, per character); unticked ones are not created.
-- Only Invite uses names; Follow, Assist, Target and Focus use the leader's party unit, exactly like the spell keys.
local function follower(m) return not m.leader end
local function petClass(m) return m.cls == "warlock" or m.cls == "hunter" end
local function wandClass(m) return E.WAND_CLASSES[m.cls] == true end
M.SQUAD_KEYS = {
  { key = "Invite", label = "Invite squad", applies = function(m, s) return s ~= nil and #s.members > 1 end, default = function(m) return m.leader end },
  { key = "Follow", label = "Follow (line)", applies = follower, default = function() return true end },
  { key = "FollowLead", label = "Follow leader", applies = follower, default = function() return true end },
  { key = "Assist", label = "Assist", applies = follower, default = function() return true end },
  { key = "Target", label = "Target leader", applies = follower, default = function() return false end },
  { key = "Focus", label = "Focus leader", applies = function(m) return follower(m) and m.unit == "focus" end, default = function() return true end },
  -- Pet passive + follow: opt-in, off by default (owner, 9 Nov 2026). "Pet attack" is gone: damage macros send the pet.
  { key = "PetBack", label = "Pet back", applies = petClass, default = function() return false end },
  { key = "Wand", label = "Wand", applies = wandClass, default = function() return true end },
}
--- Is squad key `key` ticked for member m? choices = cdb.squadKeys ({[key] = true/false}); nil = the default.
function M.squadKeyOn(m, key, choices)
  local v = choices and choices[key]
  if v ~= nil then return v and true or false end
  for _, d in ipairs(M.SQUAD_KEYS) do if d.key == key then return d.default(m) end end
  return true
end
--- The squad keys this member can have: {{key, label, on}} (in the order of M.SQUAD_KEYS).
function M.squadKeyList(m, choices, s)
  local out = {}
  for _, d in ipairs(M.SQUAD_KEYS) do
    if d.applies(m, s) then out[#out + 1] = { key = d.key, label = d.label, on = M.squadKeyOn(m, d.key, choices) } end
  end
  return out
end
--- "Name" or "Name-Realm" for /invite. On Forever the surname is the realm: "Serasi Dawnstar" and "Serasi" + realm
--- "Dawnstar" are one character and both give "Serasi-Dawnstar" (the form seen working live, Rap-And), so the macro
--- text never changes between sessions. A realm next to a two-part name is the surname again and is never added
--- (#help: "Serasi Dawnstar-Dawnstar", "The Blesser-Blesser"). Era/TBC names have no space.
function M.inviteName(m)
  local n = (ns.Compat.baseName and ns.Compat.baseName(m.name)) or m.name
  local first, rest = n:match("^(%S+) (.+)$")
  if first then return first .. "-" .. rest:gsub(" ", "") end
  return m.realm and (n .. "-" .. m.realm) or n
end
--- /invite lines for every other member, split into bodies of at most 255 characters.
function M.inviteBodies(s, me)
  local bodies, cur = {}, ""
  for _, x in ipairs(s and s.members or {}) do
    if x ~= me then
      local line = "/invite " .. M.inviteName(x)
      if cur ~= "" and #cur + 1 + #line > R.MACRO_LIMIT then bodies[#bodies + 1] = cur; cur = "" end
      cur = cur == "" and line or (cur .. "\n" .. line)
    end
  end
  if cur ~= "" then bodies[#bodies + 1] = cur end
  return bodies
end
--- The squad keys member m gets: {{key, label, body}} – K.helpers filtered by the ticks, plus Target and Invite.
--- Follow (line) follows the member ahead (opts.lineUnit on this client, else m.lineUnit, else the leader's unit);
--- Follow leader is the old Follow. Both use party units, never names (docs/follow-line.md).
function M.squadKeys(m, opts)
  local choices, s = opts.squadKeys, opts.squad
  local out = {}
  if s and M.squadKeyOn(m, "Invite", choices) then
    for i, body in ipairs(M.inviteBodies(s, m)) do
      if i <= 2 then out[#out + 1] = { key = i == 1 and "Invite" or "Invite2", label = i == 1 and "Invite squad" or "Invite squad 2", body = body } end
    end
  end
  local u = E.units(m.unit)
  for _, h in ipairs(K.helpers(m)) do
    if h.key == "Follow" then
      if M.squadKeyOn(m, "Follow", choices) then
        out[#out + 1] = { key = "Follow", label = "Follow the one ahead in the line", body = "/follow " .. (opts.lineUnit or m.lineUnit or u.main) }
      end
      if M.squadKeyOn(m, "FollowLead", choices) then out[#out + 1] = { key = "FollowLead", label = "Follow the leader", body = h.body } end
    elseif M.squadKeyOn(m, h.key, choices) then out[#out + 1] = h end
    if h.key == "Assist" and M.squadKeyOn(m, "Target", choices) then
      out[#out + 1] = { key = "Target", label = "Target the leader", body = "/target " .. u.main }
    end
  end
  return out
end
-- ------------------------------------------------------------------ extra lines (Talex, #help 10 Nov; owner 10 Nov)
-- Lines WoWBoxer adds that the player did not pick. One switch each for ALL macros of this character (cdb.lines,
-- nil = on = today's macros; "Take the leader's target" is the member's own m.assist), and a per-macro choice
-- (cdb.keyLines[name]) that beats the switch, survives updates and level-ups and is cleared by "WoWBoxer's version".
-- The Wand squad macro and Shoot in All spells are separate choices and never change here.
M.LINES = {
  { key = "wand", label = "Wand in damage macros", short = "Wand", icon = "INV_Wand_01",
    about = "Ends caster damage macros with /cast !Shoot: when the spell can't be cast, the press shoots your wand.",
    applies = function(m) return E.WAND_CLASSES[m.cls] == true end },
  { key = "autoshot", label = "Auto Shot", short = "Auto Shot", icon = "Ability_Whirlwind",
    about = "Ends hunter priority macros with /cast !Auto Shot, so the hunter keeps shooting.",
    applies = function(m) return m.cls == "hunter" end },
  { key = "startattack", label = "Start attack", short = "Start attack", icon = "Ability_MeleeDamage",
    about = "Adds /startattack to melee macros, so auto attack starts with the ability.",
    applies = function(m) return not E.WAND_CLASSES[m.cls] end },
  { key = "petattack", label = "Pet attack", short = "Pet attack", icon = "Ability_Hunter_BeastTaming",
    -- masterfastsystem, #help 8 Dec: a new player did not expect the pet to run in on every press
    about = "Adds /petattack to damage macros: every time you press such a macro, your pet attacks its target. On a follower that is the leader's target. Off: these macros leave your pet alone.",
    applies = function(m) return m.cls == "hunter" or m.cls == "warlock" end },
  { key = "assist", label = "Take the leader's target", short = "Leader's target", icon = "Ability_Hunter_SniperShot",
    about = "Starts a follower's damage macros with /target: the mob under your mouse, otherwise the leader's target. So the wand and auto attack go there too.",
    applies = function(m) return not m.leader end },
}
M.LINE_BY = {}
for _, x in ipairs(M.LINES) do M.LINE_BY[x.key] = x end
--- This character's switch for extra line `key` (true = on). lines = cdb.lines; m = the member (for assist).
function M.lineOn(key, lines, m)
  if key == "assist" then return m ~= nil and m.assist ~= false end
  return not (lines and lines[key] == false)
end
--- The extra lines key d really has, with their state for this key: {{key, label, on, own}} (own = its own choice).
--- Found by building the key with everything on and with one line off: only lines that change the macro count.
local linesCache = setmetatable({}, { __mode = "k" })
function M.linesOf(d, keyLines)
  if not (d and d.rebuild and d.lineCtx) then return {} end
  local cached = linesCache[d]
  if cached then return cached end
  local base = d.lineCtx
  local function with(no, assist)
    return { leader = base.leader, unit = base.unit, wand = base.wand, assist = assist, noFall = base.noFall, no = no }
  end
  local isFollower = not base.leader
  local full = d.rebuild(with({}, isFollower))
  local per = keyLines and keyLines[d.name] or {}
  local out = {}
  for _, x in ipairs(M.LINES) do
    local no, assist = {}, isFollower
    if x.key == "assist" then assist = false else no[x.key] = true end
    if d.rebuild(with(no, assist)) ~= full then
      local on
      if x.key == "assist" then on = base.assist and true or false else on = not base.no[x.key] end
      out[#out + 1] = { key = x.key, label = x.label, short = x.short, on = on, own = per[x.key] ~= nil }
    end
  end
  linesCache[d] = out
  return out
end

--- The macro name of every spell of member m: {[spell id] = name}. A spell that has a macro (desired) gives its name;
--- for the others the name its macro would get ("WBX Frostbolt", with a digit when two spells share the first 16
--- characters). All spells keeps a spell's extra-line choices under that name before the macro exists.
function M.spellNames(m, desired)
  local out, taken = {}, {}
  for _, d in ipairs(desired or {}) do
    taken[d.name] = true
    if d.spell then out[d.spell.id] = d.name end
  end
  for _, s in ipairs(K.customSpellsOf(m)) do
    if not out[s.id] and s.action ~= "passive" then
      local name = M.freeName(M.shortName(s.name), taken)
      if name then taken[name] = true; out[s.id] = name end
    end
  end
  return out
end
--- A spell without a macro as M.linesOf reads it: the macro it would get under `name`, or nil (a plain spell, passive).
function M.spellLine(m, s, name, lines, keyLines)
  if not name or s.action == "passive" then return nil end
  local ctx = K.keyCtx(m, lines, keyLines and keyLines[name])
  if E.isPlain(s, ctx) then return nil end
  return { name = name, spell = s, lineCtx = ctx, rebuild = function(c) return E.makeMacro(s, c) end }
end

--- The icon argument for CreateMacro/EditMacro: the file ID when the client can look it up, else the icon name.
function M.namedIcon(slug)
  local f = _G.GetFileIDFromPath
  if f then
    local ok, id = pcall(f, "Interface\\Icons\\" .. slug)
    if ok and type(id) == "number" and id > 0 then return id end
  end
  return slug
end

--- live(name, spell) from the spellbook: true if the character really knows the spell. nil when no spellbook API.
function M.liveCheck()
  local names = C.knownSpellNames()
  if not names then return nil end
  -- + the spells of the talents really spent (C_Traits / GetTalentInfo): the book scan may not list them (Forever)
  local talents = {}
  for _, t in ipairs(C.talentSpells and C.talentSpells() or {}) do if not t.passive and t.name then talents[t.name] = true end end
  return function(name, spell) return names[name] == true or talents[name] == true or C.knowsAnyRank(spell) end
end

local function shortName(name) local s = R.PREFIX .. " " .. name; if #s > R.NAME_LIMIT then s = s:sub(1, R.NAME_LIMIT) end return s end
M.shortName = shortName
--- `name`, or with a digit instead of its last character when taken[name] is set; nil when 2-9 are taken too.
function M.freeName(name, taken)
  if not taken[name] then return name end
  for i = 2, 9 do
    local n = name:sub(1, R.NAME_LIMIT - 1) .. i
    if not taken[n] then return n end
  end
  return nil
end

-- ------------------------------------------------------------------ non-English clients
-- The data (and so every macro) uses English spell names. On other locales /cast needs the client's own names: they come
-- from the spell IDs in the data (C_Spell.GetSpellName / GetSpellInfo). Only whole tokens are replaced – the name after
-- #showtooltip, after the conditions of /cast (optionally "!"), and each entry of a /castsequence – never substrings,
-- so "Heal" inside "Greater Heal" stays intact. English clients skip all of this.
local nameMaps = {}
function M.nameMap(m)
  if not C.needsLocalNames() then return nil end
  local key = m.cls .. ":" .. tostring(m.race)
  if nameMaps[key] ~= nil then return nameMaps[key] or nil end
  local map, n = {}, 0
  for _, s in ipairs(K.customSpellsOf(m)) do -- incl. Shoot (5019): wand lines in the client's language
    local id = s.ranks and s.ranks[1] and s.ranks[1].id
    local loc = id and C.spellName(id)
    if loc and loc ~= s.name then map[s.name] = loc; n = n + 1 end
  end
  nameMaps[key] = n > 0 and map or false
  return n > 0 and map or nil
end
local function locName(map, name)
  local bang, base = name:match("^(!?)(.*)$")
  return bang .. (map[base] or base)
end
--- Translate the spell names in a macro body with `map` (English -> client name). Pure function.
function M.localize(body, map)
  if not map then return body end
  local out = {}
  for line in (body .. "\n"):gmatch("([^\n]*)\n") do
    local tip = line:match("^#showtooltip (.+)$")
    if tip then line = "#showtooltip " .. locName(map, tip)
    else
      local cmd, rest = line:match("^(/castsequence )(.*)$")
      if not cmd then cmd, rest = line:match("^(/cast )(.*)$") end
      if cmd then
        local conds, i = "", 1
        while rest:sub(i, i) == "[" do
          local j = rest:find("]", i, true)
          if not j then break end
          conds = conds .. rest:sub(i, j); i = j + 1
        end
        local tail = rest:sub(i):gsub("^%s+", "")
        local reset, list = tail:match("^(reset=%S+ )(.*)$")
        if not reset then reset, list = "", tail end
        local parts = {}
        for item in (list .. ", "):gmatch("(.-), ") do parts[#parts + 1] = locName(map, item) end
        line = cmd .. conds .. ((conds ~= "" and #parts > 0) and " " or "") .. reset .. table.concat(parts, ", ")
      end
    end
    out[#out + 1] = line
  end
  return table.concat(out, "\n")
end

--- The highest level any spell in the data unlocks at (the game's max level: 60, TBC 70).
function M.cap() return E.maxLevel() end

--- Whether spell s is usable by member m at level L: nil = known now, "trainer" = learnable now but not in the
--- spellbook, a number = the level it unlocks at, false = never (a talent outside the plan, or past the cap).
function M.pendingOf(m, s, L, live)
  local known = live and live(s.name, s)
  if known then return nil end
  if K.learned(m, s, L) then return live and "trainer" or nil end
  if s.gate ~= "talent" then return s.level <= M.cap() and s.level or false end
  for lv = math.max(L + 1, s.level), M.cap() do if K.learned(m, s, lv) then return lv end end -- when the plan takes the talent
  return false
end

--- The macros member m should have at level L. opts: {live=fn|nil, extras={spellIds}, squad=s, squadKeys=ticks}
--- Each item: {name, key, group, label, body, spell?, icon}
function M.desired(m, L, opts)
  opts = opts or {}
  L = L or m.level
  local live = opts.live
  -- extra lines (Talex, #help 10 Nov): this character's switches (opts.lines) and each key's own choice (opts.keyLines)
  local lines, keyLines = opts.lines or m.lines or {}, opts.keyLines or {}
  local function ctxFor(name) return K.keyCtx(m, lines, name and keyLines[name]) end
  local out = {}
  for _, x in ipairs(K.kitSlots(m, L, live)) do
    local name = R.PREFIX .. " K" .. x.slot
    local kctx = ctxFor(name)
    local body = E.makeMacro(x.spell, kctx)
    if body ~= "" then
      local sp = x.spell
      out[#out + 1] = { key = "K" .. x.slot, name = name, group = "kit", label = sp.name, item = x.item, body = body, spell = sp,
        plain = E.isPlain(sp, kctx) or nil, lineCtx = kctx, rebuild = function(c) return E.makeMacro(sp, c) end }
    end
  end
  local customIndex = {}
  for i, c in ipairs(m.customSeq or {}) do customIndex["c" .. c.id] = c.slot or i end -- the stable slot: WBX C<slot>
  local function seqKey(id) return customIndex[id] and ("C" .. customIndex[id]) or SEQ_KEY[id] end
  local function seqCtx(id) local k = seqKey(id); return ctxFor(k and (R.PREFIX .. " " .. k) or nil) end
  for _, x in ipairs(K.seqOf(m, L, live, seqCtx)) do
    local key = x.custom and customIndex[x.id] and ("C" .. customIndex[x.id]) or SEQ_KEY[x.id]
    if key and x.macro ~= "" then
      local id = x.id
      local function rebuild(c)
        local r = K.seqOf(m, L, live, function(i) return i == id and c or seqCtx(i) end, id)[1]
        return r and r.macro or ""
      end
      out[#out + 1] = { key = key, name = R.PREFIX .. " " .. key, group = x.custom and "custom" or "sequence", label = x.label, body = x.macro, seq = x,
        lineCtx = seqCtx(id), rebuild = rebuild }
    end
  end
  -- an own macro with the player's own text (Edit text) is that text, also when none of its spells is learned yet
  if opts.overrides then
    local made = {}
    for _, d in ipairs(out) do made[d.name] = true end
    for i, c in ipairs(m.customSeq or {}) do
      local key = "C" .. (c.slot or i)
      local name = R.PREFIX .. " " .. key
      if not made[name] and opts.overrides[name] and opts.overrides[name].text then
        out[#out + 1] = { key = key, name = name, group = "custom", label = c.name, body = "" }
      end
    end
  end
  for _, h in ipairs(M.squadKeys(m, opts)) do
    out[#out + 1] = { key = h.key, name = R.PREFIX .. " " .. h.key, group = "helper", label = h.label, body = h.body }
  end
  -- extra single-spell keys the player added from the spell list
  local all = K.customSpellsOf(m) -- + the wand's Shoot (All spells → drag)
  -- names are cut to 16 characters, so two spells can share one ("Shadow Word: Pain"/"Death"): the later one gets a
  -- digit instead of its last character. Taken in the order of the extras list, so a name never changes by level.
  local taken = {}
  for _, d in ipairs(out) do taken[d.name] = true end
  -- A spell not learned yet (trainer, or a later level) still gets its macro: /cast does nothing until the spell is
  -- learned, then the same macro just works. pending = "trainer" or the unlock level.
  for _, id in ipairs(opts.extras or {}) do
    for _, s in ipairs(all) do
      if s.id == id and s.action ~= "passive" then
        local name = M.freeName(shortName(s.name), taken) -- reserved even when not learned yet, so it never moves
        if name then
          taken[name] = true
          local pending = M.pendingOf(m, s, L, live)
          if pending ~= false then
            local xctx, sp = ctxFor(name), s
            out[#out + 1] = { key = "X:" .. s.id, name = name, group = "extra", label = s.name, body = E.makeMacro(s, xctx), spell = s,
              pending = pending, plain = E.isPlain(s, xctx) or nil, lineCtx = xctx, rebuild = function(c) return E.makeMacro(sp, c) end }
          end
        end
      end
    end
  end
  local own = M.ownNames(m, all)
  for _, d in ipairs(out) do if d.group == "custom" then d.gameWant = own[d.name] end end
  local map = M.nameMap(m)
  local byName = {}
  for _, s in ipairs(all) do byName[s.name] = s end
  for _, d in ipairs(out) do
    -- the player's own targeting (Advanced mode) on a plain spell's key makes it a macro again
    if d.plain and opts.overrides and opts.overrides[d.name] then d.plain = nil end
    if d.plain then d.body = "" end
    if map then d.body = M.localize(d.body, map) end
    d.icon = M.ICON
    -- a "?" macro of an unknown spell stays a "?" on the bar: give it the spell's own picture
    if d.pending and d.spell.icon then d.icon = M.namedIcon(d.spell.icon) end
    if d.seq then M.seqIcon(d, byName) end
    if d.group == "helper" and M.HELPER_ICON[d.key] then d.iconName = M.HELPER_ICON[d.key]; d.icon = M.namedIcon(d.iconName) end
    if d.plain then
      -- the spell itself on the bar: its own icon, nothing to validate (no macro is written)
      d.icon = (d.spell.icon and M.namedIcon(d.spell.icon)) or M.ICON
      d.ok, d.why = true, nil
    else
      d.ok, d.why = R.validateMacro(d.name, d.body)
      if not d.ok and map and #d.body > R.MACRO_LIMIT then d.why = "too long with your client's spell names (" .. #d.body .. "/255)" end
    end
  end
  -- Advanced mode: the player's own targeting / text (Override.lua), checked by the same rules as every key
  if opts.overrides and ns.Override then
    ns.Override.applyAll(out, opts.overrides, opts.ovCtx or {})
    for _, d in ipairs(out) do
      if d.override then
        d.ok, d.why = R.validateMacro(d.name, d.body)
        if not d.ok and #d.body > R.MACRO_LIMIT then d.why = "Too long with your targeting (" .. #d.body .. "/255): remove a target or untick Skip if dead" end
      end
    end
  end
  return out
end

--- Sequence and priority keys: their steps as spell objects and a real icon. A bare #showtooltip shows "?" whenever no
--- line's conditions match (no hostile target, docs/squad-overhaul.md §1), so these macros get the main spell's icon:
--- the filler of a castsequence, the first line of a priority key. d.steps = spells in cast order, d.main = that spell.
function M.seqIcon(d, byName)
  local x = d.seq
  local steps = {}
  for _, n in ipairs(x.spells or {}) do if byName[n] then steps[#steps + 1] = byName[n] end end
  if (x.base == "sequence" or x.base == "onebutton") and x.filler and byName[x.filler] then
    -- cast order: the steps, then the filler (fills) times
    steps = {}
    for _, n in ipairs(x.spells) do if n ~= x.filler and byName[n] then steps[#steps + 1] = byName[n] end end
    for _ = 1, math.max(1, x.fills or 1) do steps[#steps + 1] = byName[x.filler] end
  end
  if x.order then -- One button as one timed sequence: every step as it stands in the macro
    steps = {}
    for _, n in ipairs(x.order) do steps[#steps + 1] = byName[n] end
  end
  d.steps = steps
  d.main = ((x.base == "sequence" or x.base == "onebutton") and x.filler and byName[x.filler]) or steps[1]
  d.icon = C.spellTexture(d.main) or M.ICON
end

--- Spells the character should know at level L (data) but the spellbook does not have: visit the trainer.
function M.missingFromBook(m, L, live)
  if not live then return {} end
  local out = {}
  for _, s in ipairs(K.spellsOf(m)) do
    if K.learned(m, s, L) and s.gate ~= "racial" and s.action ~= "passive" and not live(s.name, s) then out[#out + 1] = s end
  end
  return out
end

--- True when an existing macro needs a new icon: it still has the "?" while we want a real one, or another real one.
function M.iconChanged(have, want)
  if want == nil or want == M.ICON then return false end
  if type(have) == "string" and not tonumber(have) then return have:lower():find("questionmark", 1, true) ~= nil end
  -- an icon given by name: the client stores some file ID for it, so only the "?" counts as a change
  if type(want) == "string" then return have == nil or tonumber(have) == M.ICON end
  have = tonumber(have)
  return have == nil or have == M.ICON or have ~= want
end

-- ------------------------------------------------------------------ general (account) macro slots
-- When the character's 18 slots are full, a macro goes into the account's general macros (120, shared by every
-- character on this WoW account). There it gets a name of its own per character: "WBX" + this character's tag +
-- " " + the key ("WBXRi K1", "WBXRi Shadow W3k"), so two characters never use or change each other's macros.
-- The tag is handed out by Core.macroTag (unique per character in the account-wide SavedVariables).
-- Inside WoWBoxer a key keeps its usual name ("WBX K1": skip, bars, overrides); M.gameName gives the macro's name in
-- the game. Nil tag = character slots only.
M.tag = nil
function M.setTag(tag) M.tag = tag end
--- Two characters 0-9a-z from a text (stable): keeps a shortened name unique.
local function hash2(s)
  local h = 0
  for i = 1, #s do h = (h * 31 + s:byte(i)) % 1296 end
  local A = "0123456789abcdefghijklmnopqrstuvwxyz"
  local a, b = math.floor(h / 36) + 1, h % 36 + 1
  return A:sub(a, a) .. A:sub(b, b)
end
--- The first n bytes of s, never half a letter (UTF-8).
local function cutText(s, n)
  if #s <= n then return s end
  while n > 0 do
    local b = s:byte(n + 1)
    if b < 128 or b > 191 then break end
    n = n - 1
  end
  return s:sub(1, n)
end
--- The general-slot name of key `name` for character tag `tag` (≤ 16 characters, WBX prefix).
function M.accountName(name, tag)
  tag = tag or M.tag
  if not tag then return nil end
  local suffix = name:sub(1, #R.PREFIX + 1) == R.PREFIX .. " " and name:sub(#R.PREFIX + 2) or name:sub(#R.PREFIX + 1)
  local head = R.PREFIX .. tag .. " "
  local room = R.NAME_LIMIT - #head
  if #suffix > room then suffix = cutText(suffix, room - 2) .. hash2(suffix) end
  return head .. suffix
end
--- Is general macro `name` this character's (its tag)?
function M.isMineAccount(name, tag)
  tag = tag or M.tag
  if not (tag and type(name) == "string") then return false end
  local head = R.PREFIX .. tag .. " "
  return name:sub(1, #head) == head
end
--- Key name -> the macro's name in the game as the last plan saw it (general slots, own macros), and back.
--- M.names (cdb.macroNames, saved): the same for own macros only, so they are found again after a login or a rename.
M.gameNames, M.keyNames, M.names = {}, {}, {}
function M.setNames(t) M.names = t or {} end
function M.gameName(name) return M.gameNames[name] or M.names[name] or name end
function M.keyName(gameName)
  if M.keyNames[gameName] then return M.keyNames[gameName] end
  for key, g in pairs(M.names) do if g == gameName then return key end end
  return gameName
end
--- Remember own macro `key`'s game name; a macro still called like its key needs no note.
local function remember(key, name)
  if name == key then name = nil end
  M.names[key] = name
  if Core() and Core().cdb then Core().cdb.macroNames = next(M.names) and M.names or nil end
end
local function isOwnKey(name) return type(name) == "string" and name:find("^WBX C%d$") ~= nil end
--- True when the game macro called `gameName` is WoWBoxer key `name` (its own name, or its general-slot name).
function M.isMacro(gameName, name)
  if gameName == nil or name == nil then return false end
  local g = M.gameNames[name] or M.names[name]
  if g and isOwnKey(name) then return gameName == g end
  return gameName == name or (M.tag ~= nil and gameName == M.accountName(name)) or false
end

-- ------------------------------------------------------------------ own macros: the player's name in the game
-- An own macro is key "WBX C<slot>" inside WoWBoxer (targeting, extra lines, bars) and "WBX <the player's name>" in
-- the game, so hovering its button says which macro it is (owner, 22 Dec 2026).
--- The game name for a name the player typed: "WBX " + its letters, digits and spaces, cut to 16 characters (tail, e.g.
--- " 2", is kept whole). Returns nil when nothing is left; second value: true when it was cut.
function M.buildName(text, tail)
  tail = tail or ""
  -- ASCII by number, not %p: that depends on the system's locale and can break non-English letters
  text = (text or ""):gsub("'", ""):gsub("[\1-\47\58-\64\91-\96\123-\127]", " "):gsub(" +", " "):gsub("^ ", ""):gsub(" $", ""):gsub("^WBX ", "")
  if text == "" then return nil end
  local full = R.PREFIX .. " " .. text
  local cut = cutText(full, R.NAME_LIMIT - #tail)
  return (cut:gsub(" $", "")) .. tail, #cut < #full
end
--- {[key name] = game name} for member m's own macros, by slot. A name that is taken – by another own macro, a
--- WoWBoxer key or the key of one of the class's spells (made or not, so a name never moves) – gets a digit.
--- Second value: {[key name] = true} for the names that were cut to fit.
function M.ownNames(m, spells)
  local keys, taken, out, list, cuts = {}, {}, {}, {}, {}
  for _, k in ipairs(M.ORDER) do keys[(R.PREFIX .. " " .. k):lower()] = true end
  for _, s in ipairs(spells or K.customSpellsOf(m)) do keys[M.shortName(s.name):lower()] = true end
  for i, c in ipairs(m.customSeq or {}) do list[#list + 1] = { slot = c.slot or i, name = c.name } end
  table.sort(list, function(a, b) return a.slot < b.slot end)
  for _, x in ipairs(list) do
    local n, name, cut = 1, M.buildName(x.name)
    if name then
      while taken[name:lower()] or keys[name:lower()] do n = n + 1; name, cut = M.buildName(x.name, " " .. n) end
      taken[name:lower()] = true
      out[R.PREFIX .. " C" .. x.slot], cuts[R.PREFIX .. " C" .. x.slot] = name, cut or nil
    end
  end
  return out, cuts
end
--- The line under a macro's name box: what the button will say when the own macro in `slot` (nil = a new one) of member m
--- is saved with the name `text`. The same steps as saving and updating: State.cleanCustom, M.ownNames, M.accountName.
--- Plain words without colour codes or symbols, so it also reads well aloud. Returns the line, true when the name is cut.
function M.nameHint(m, slot, text)
  local S = ns.State
  local list = S.pinSlots(S.cleanCustom(m.customSeq)) -- copies: the saved macros are not touched
  local isNew = slot == nil
  slot = slot or S.freeSlot(list) or S.CUSTOM_MAX + 1
  local cur = S.customAt(list, slot)
  if not cur then cur = { slot = slot }; list[#list + 1] = cur end
  cur.name = S.cleanCustom({ { name = text } })[1].name
  local key = R.PREFIX .. " C" .. slot
  local now = not isNew and M.gameName(key) or nil
  if now and ns.Binds and ns.Binds.held(now) then return "Button name: " .. now .. " (kept, an account-wide keybind uses it)", false end
  local names, cuts = M.ownNames({ customSeq = list }, K.customSpellsOf(m))
  local name, cut = names[key], cuts[key] or false
  local general -- a general slot adds this character's tag
  if not name then name = now or key -- no letter or digit typed: the macro keeps the name it has
  elseif now then general = M.isMineAccount(now) else general = M.tag ~= nil and #C.characterMacros() >= select(2, C.macroLimits()) end
  if general then name, cut = M.accountName(name), cut or #M.tag + #name > R.NAME_LIMIT end
  if cut then return "WoW allows only " .. R.NAME_LIMIT .. " characters - the button will show: " .. name, true end
  local left = R.NAME_LIMIT - #name
  return "Button name: " .. name .. " (" .. left .. (left == 1 and " character" or " characters") .. " left)", false
end
--- Key `key`'s macro is now called `to` in the game (it was `from`): remember it and take its keybinds along.
local function named(key, from, to)
  if from then M.keyNames[from] = nil end
  M.gameNames[key], M.keyNames[to] = to, key
  if isOwnKey(key) then remember(key, to) end
  if from and from ~= to then
    if Core() then Core().log("info", "own macro: " .. key .. " renamed in the game: " .. from .. " -> " .. to) end
    if ns.Binds then ns.Binds.renamed(from, to) end
  end
end

--- Diff desired against existing macros. skip = {[name]=true} to leave out. tag (optional, default M.tag): this
--- character's general-slot tag; without one only character slots are used.
--- Item status: create | update | same | noslot | invalid | skipped | spell (a plain spell: no macro at all).
--- it.account = the macro is (or will be) in a general slot, it.gameName = its name in the game now (create: the name
--- it gets), it.rename = the name it gets with this update (an own macro the player named, d.gameWant).
function M.plan(desired, skip, tag)
  skip = skip or {}
  tag = tag or M.tag
  local existing, accList = C.characterMacros(), C.accountMacros()
  local byName, accBy = {}, {}
  for _, x in ipairs(existing) do if R.isOurs(x.name) and not byName[x.name] then byName[x.name] = x end end
  for _, x in ipairs(accList) do if M.isMineAccount(x.name, tag) and not accBy[x.name] then accBy[x.name] = x end end
  local accMax, charMax = C.macroLimits()
  local free, accFree = charMax - #existing, accMax - #accList
  local items, wanted = {}, {}
  local counts = { create = 0, update = 0, same = 0, noslot = 0, invalid = 0, skipped = 0, spell = 0, account = 0 }
  M.gameNames, M.keyNames = {}, {}
  local function general(n) return tag and M.accountName(n, tag) or nil end
  -- which macro belongs to which key: own macros by the name they got last, then every key by its own name, then an own
  -- macro by the player's name (made on another computer, or WoWBoxer's data was reset)
  local curOf, owner = {}, {}
  local function claim(d, n)
    if not n or curOf[d.name] then return end
    local x = byName[n] or accBy[n] or accBy[general(n) or ""]
    if x and not owner[x] then owner[x], curOf[d.name] = d.name, x end
  end
  for _, d in ipairs(desired) do if d.group == "custom" then claim(d, M.names[d.name]) end end
  for _, d in ipairs(desired) do claim(d, d.name) end
  for _, d in ipairs(desired) do claim(d, d.gameWant) end
  local itemOf = {}
  for _, d in ipairs(desired) do
    local it = { name = d.name, key = d.key, label = d.label, body = d.body, icon = d.icon, group = d.group, seq = d.seq ~= nil, gameName = d.name }
    local cur = curOf[d.name]
    local inAcc = cur ~= nil and byName[cur.name] ~= cur
    if d.plain then
      it.status, it.plain = "spell", true -- no macro: an old WBX macro of this name is offered for removal (unused)
    else
      if cur then wanted[cur.name] = true end
      if d.group ~= "custom" then
        wanted[d.name] = true
        if tag then wanted[general(d.name)] = true end
      end
      local goal = d.gameWant
      if cur then
        it.gameName = cur.name
        if goal and inAcc then goal = general(goal) end
        if goal and goal ~= cur.name and not (ns.Binds and ns.Binds.held(cur.name)) then it.rename = goal end
      elseif goal then
        if byName[goal] then it.rename = goal else it.gameName = goal end -- taken by a macro that is about to be renamed
      end
      if skip[d.name] then it.status = "skipped"
      elseif not d.ok then it.status = "invalid"; it.why = d.why
      elseif cur and cur.body == d.body and not M.iconChanged(cur.icon, d.icon) then
        it.status = it.rename and "update" or "same"; it.index = cur.index; it.old = it.rename and cur.body or nil
        it.oldIcon, it.nameOnly = it.rename and cur.icon or nil, it.rename and true or nil
      elseif cur then it.status = "update"; it.index = cur.index; it.old = cur.body; it.oldIcon = cur.icon
      elseif free > 0 then it.status = "create"; free = free - 1
      elseif tag and accFree > 0 then
        it.status = "create"; inAcc = true; accFree = accFree - 1
        it.gameName, it.rename = general(d.gameWant or d.name), nil
        if accBy[it.gameName] then it.gameName, it.rename = general(d.name), it.gameName end
      else it.status = "noslot" end
      if it.status ~= "update" and it.status ~= "create" then it.rename = nil end
      if inAcc then
        it.account = true
        counts.account = counts.account + 1
      end
      if inAcc or d.group == "custom" then
        M.gameNames[d.name], M.keyNames[it.gameName] = it.gameName, d.name
        if cur and d.group == "custom" then remember(d.name, cur.name) end
      end
    end
    itemOf[d.name] = it
    items[#items + 1] = it
  end
  -- a new name that a macro keeps (unused, or left out) waits until that macro is gone
  local again = true
  while again do
    again = false
    for _, it in ipairs(items) do
      local x = it.rename and (byName[it.rename] or accBy[it.rename])
      local holder = x and itemOf[owner[x] or ""]
      if x and not (holder and holder.rename) then
        it.rename, again = nil, true
        if it.nameOnly then it.status, it.nameOnly, it.old, it.oldIcon = "same", nil, nil, nil end
      end
    end
  end
  for _, it in ipairs(items) do counts[it.status] = counts[it.status] + 1 end
  local unused = {}
  for _, x in ipairs(existing) do if R.isOurs(x.name) and not wanted[x.name] then unused[#unused + 1] = x.name end end
  for _, x in ipairs(accList) do if M.isMineAccount(x.name, tag) and not wanted[x.name] then unused[#unused + 1] = x.name end end
  local accountOurs = {}
  for _, x in ipairs(accList) do if R.isOurs(x.name) then accountOurs[#accountOurs + 1] = x.name end end
  local noslot = {}
  for _, it in ipairs(items) do if it.status == "noslot" then noslot[#noslot + 1] = it.label or it.name end end
  return { items = items, counts = counts, unused = unused, accountOurs = accountOurs, free = free, charMax = charMax, accMax = accMax,
    accFree = accFree, charUsed = #existing, accUsed = #accList, noslotNames = noslot, tag = tag,
    changes = counts.create + counts.update }
end

--- Index of the macro called exactly `gameName`: a character macro, else this character's general macro.
local function indexOf(gameName)
  for _, x in ipairs(C.characterMacros()) do if x.name == gameName then return x.index end end
  if M.isMineAccount(gameName) then for _, x in ipairs(C.accountMacros()) do if x.name == gameName then return x.index end end end
  return nil
end
--- Index of the macro of key `name` (re-read every time: indices move when macros are sorted): under the name it has in
--- the game, else a character macro of that name, else this character's general macro of that name or of that key.
function M.findIndex(name)
  local g = R.isOurs(name) and (M.gameNames[name] or M.names[name])
  local i = g and indexOf(g) or indexOf(name)
  if i or not R.isOurs(name) then return i end
  local an = M.accountName(name)
  return an and indexOf(an) or nil
end

--- Give own macros their new names (it.rename) when the name was still taken a moment ago: the macro that had it is
--- renamed first; two macros that swap names go through the key's own name ("WBX C2").
local function renameLater(list, res)
  local function rename(it, to)
    local idx = M.findIndex(it.name)
    local from = idx and C.macroInfo(idx)
    local ok, err = false, "macro disappeared"
    if from then ok, err = pcall(EditMacro, idx, to, it.icon, it.body) end
    if ok then named(it.name, from, to) else res.failed[#res.failed + 1] = { name = it.name, err = tostring(err) } end
    return ok
  end
  local parked = {}
  while #list > 0 do
    local moved = false
    for i = #list, 1, -1 do
      if not indexOf(list[i].rename) then rename(list[i], list[i].rename); table.remove(list, i); moved = true end
    end
    if not moved then
      local has = {}
      for _, it in ipairs(list) do has[M.gameName(it.name)] = true end
      for _, it in ipairs(list) do
        local own = it.account and M.accountName(it.name) or it.name
        if not moved and has[it.rename] and not parked[it] and not indexOf(own) then parked[it] = true; moved = rename(it, own) end
      end
      if not moved then return end
    end
  end
end

--- Apply create/update items. Must be called out of combat. Returns {done, failed={{name, err}}}
function M.apply(plan)
  local res = { created = 0, updated = 0, failed = {}, changed = {} }
  if C.inCombat() then res.failed[1] = { name = "*", err = "in combat" }; return res end
  local later = {}
  --- Write the body (and the new name when it is free) of the existing macro #idx.
  local function edit(idx, it)
    local from = M.nameAt(idx, it.gameName or it.name)
    local to = (it.rename and not indexOf(it.rename)) and it.rename or from
    local okc, err = pcall(EditMacro, idx, to, it.icon, it.body)
    if not okc then res.failed[#res.failed + 1] = { name = it.name, err = tostring(err) }; return end
    if to ~= from then named(it.name, from, to)
    elseif it.rename then later[#later + 1] = it end
    res.updated = res.updated + 1; res.changed[#res.changed + 1] = it.name
  end
  for _, it in ipairs(plan.items) do
    if it.status == "create" or it.status == "update" then
      local ok, why = R.validateMacro(it.name, it.body)
      if not ok then
        res.failed[#res.failed + 1] = { name = it.name, err = why }
      elseif it.status == "create" then
        local gname = it.gameName or it.name
        if M.findIndex(it.name) then -- created meanwhile: edit instead
          edit(M.findIndex(it.name), it)
        else
          -- perCharacter: true = a character slot; nil = a general slot (named for this character, M.accountName)
          local okc, err = pcall(CreateMacro, gname, it.icon, it.body, (not it.account) or nil)
          if okc and err and it.account then
            if Core() and Core().macroTag then Core().macroTag(true) end -- from now on this tag is this character's
            Core().log("info", "macro " .. it.name .. " created in a general slot as " .. gname)
          end
          if okc and err then
            res.created = res.created + 1; res.changed[#res.changed + 1] = it.name
            if it.group == "custom" then named(it.name, nil, gname) end
            if it.rename then later[#later + 1] = it end
          else
            res.failed[#res.failed + 1] = { name = it.name, err = tostring(err or "no free macro slot") }
            -- the game says full below the limit we counted with: that count is the real limit here (Mhortar, 18 Dec)
            local n = C.learnMacroLimit(not it.account)
            if n then Core().log("warn", "the game refused a " .. (it.account and "general" or "character") .. " macro at " .. n ..
              ": " .. n .. " is the real limit here (" .. tostring(err) .. ")") end
          end
        end
      else
        local idx = M.findIndex(it.name)
        if not idx then res.failed[#res.failed + 1] = { name = it.name, err = "macro disappeared" }
        else edit(idx, it) end
      end
    end
  end
  renameLater(later, res)
  return res
end
--- The name to keep when editing macro #idx: the name it has now (a general macro keeps its per-character name).
function M.nameAt(idx, fallback)
  local n = C.macroInfo(idx)
  return (type(n) == "string" and R.isOurs(n)) and n or fallback
end

--- Delete unused WBX macros (only on an explicit click): this character's macros and its own general macros (its
--- tag), never another character's general macro and never a macro without the WBX prefix.
function M.deleteUnused(names)
  local n = 0
  if C.inCombat() then return 0 end
  for _, name in ipairs(names) do
    if R.isOurs(name) then
      local idx = indexOf(name) -- exactly this macro, never the one key `name` has now
      local real = idx and C.macroInfo(idx)
      local mine = real ~= nil and R.isOurs(real) and (idx > select(1, C.macroLimits()) or M.isMineAccount(real))
      if mine and pcall(DeleteMacro, idx) then n = n + 1 end
    end
  end
  return n
end
