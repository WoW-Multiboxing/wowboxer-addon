--[[ WoWBoxer – hover probe (/wbx probe hover), read-only.
  For PROBE_SECONDS it samples 10 times a second: the frames under the mouse (GetMouseFoci, or GetMouseFocus on older
  clients), the game tooltip's owner, and how often our own code ran meanwhile (bar fit requests with their reasons,
  team panel refreshes). Each sample is one "probe:" line in WoWBoxerDB.log; tools/read_log.py counts them per second.
  It never moves, shows, hides or re-anchors anything (bug 12 Nov 2026: the tooltip flickered at the bar ends).
]]
local _, ns = ...
local PR = {}
ns.Probe = PR

PR.SECONDS = 5
PR.STEP = 0.1

local function G() return _G end

--- A readable name for a frame: its global name, else its parent's name + "/?" (anonymous children), else its type.
function PR.frameName(f)
  if type(f) ~= "table" then return "-" end
  local ok, n = pcall(function() return f.GetDebugName and f:GetDebugName() or f.GetName and f:GetName() end)
  if ok and type(n) == "string" and n ~= "" then return n end
  local p = f.GetParent and f:GetParent()
  local pn = p and p.GetName and p:GetName()
  if type(pn) == "string" and pn ~= "" then return pn .. "/?" end
  local okT, t = pcall(function() return f.GetObjectType and f:GetObjectType() end)
  return okT and t and ("<" .. t .. ">") or "?"
end

--- The frames under the mouse, top first, with strata:level.
function PR.foci()
  local g = G()
  local list = {}
  if type(g.GetMouseFoci) == "function" then
    local ok, r = pcall(g.GetMouseFoci)
    if ok and type(r) == "table" then list = r end
  elseif type(g.GetMouseFocus) == "function" then
    local ok, f = pcall(g.GetMouseFocus)
    if ok and f then list = { f } end
  end
  local out = {}
  for i, f in ipairs(list) do
    if i > 4 then break end
    local s = PR.frameName(f)
    local okS, st = pcall(function() return f:GetFrameStrata() end)
    local okL, lv = pcall(function() return f:GetFrameLevel() end)
    if okS and st then s = s .. "@" .. tostring(st) .. ":" .. tostring(okL and lv or "?") end
    out[#out + 1] = s
  end
  return #out > 0 and table.concat(out, ">") or "-"
end

--- The game tooltip's owner while it is shown, else "-".
function PR.tipOwner()
  local T = G().GameTooltip
  if not (T and T.IsShown and T:IsShown()) then return "-" end
  local ok, o = pcall(function() return T:GetOwner() end)
  return ok and o and PR.frameName(o) or "?"
end

--- Our code reports here while a probe runs (cheap no-op otherwise).
function PR.note(kind, reason)
  local r = PR.run
  if not r then return end
  r.counts[kind] = (r.counts[kind] or 0) + 1
  if reason then r.reasons[#r.reasons + 1] = kind .. ":" .. tostring(reason) end
end

local function sample()
  local r = PR.run
  if not r then return end
  r.n = r.n + 1
  local t = r.n * PR.STEP
  local reasons = #r.reasons > 0 and (" why=" .. table.concat(r.reasons, ";")) or ""
  local line = string.format("probe: t=%.1f foci=%s tip=%s fit=%d team=%d%s", t, PR.foci(), PR.tipOwner(),
    r.counts.fit or 0, r.counts.team or 0, reasons)
  r.counts, r.reasons = {}, {}
  ns.Core.log("info", line)
  if t >= PR.SECONDS - 0.001 then
    PR.run = nil
    ns.Core.log("info", "probe: done")
    ns.Core.print("Hover probe done – /reload so the log is saved.")
    return
  end
  G().C_Timer.After(PR.STEP, sample)
end

--- /wbx probe hover: start sampling (again from 0 if one is running).
function PR.hover()
  local g = G()
  if not (g.C_Timer and g.C_Timer.After) then ns.Core.print("Hover probe: no timer on this client."); return false end
  local fresh = PR.run == nil
  PR.run = { n = 0, counts = {}, reasons = {} }
  ns.Core.log("info", string.format("probe: hover start (%d s, %d per second)", PR.SECONDS, math.floor(1 / PR.STEP + 0.5)))
  ns.Core.print(string.format("Hover probe: keep the mouse on the flickering button for %d seconds.", PR.SECONDS))
  if fresh then g.C_Timer.After(PR.STEP, sample) end
  return true
end

-- ------------------------------------------------------------------ /wbx castcheck (docs/one-button.md, fact 1)
-- For CAST_SECONDS it reads this character's own UNIT_SPELLCAST_SUCCEEDED while the player presses one One button macro.
-- Its first line is a cooldown spell (Mind Blast). Another spell of the macro cast after it = the game goes on to the
-- next line. The first spell three times with nothing in between = the macro stops there. The answer is kept in
-- WoWBoxerDB.castFall; "stops" makes One button build one timed /castsequence (Engine buildTimed) after Update macros.
-- It never casts, targets or presses anything.
PR.CAST_SECONDS = 60
PR.CAST_REPEATS = 3

local function castName(id)
  local g = G()
  id = ns.Compat.safe(id)
  if not id then return nil end
  local f = g.C_Spell and g.C_Spell.GetSpellName or g.GetSpellInfo
  local ok, n = pcall(f, id)
  return ok and ns.Compat.safe(n) or nil
end
--- This character's One button macros that start with a cooldown spell: {{name, first, others = {[spell] = true}}}.
function PR.castKeys()
  local out = {}
  local ctx = ns.Core.compute()
  for _, d in ipairs(ctx and ctx.desired or {}) do
    local x = d.seq
    if x and x.base == "onebutton" and not x.timed and (x.ready or 0) > 0 and #x.spells > 1 then
      local k = { name = d.label or d.name, first = x.spells[1], others = {}, n = 0 }
      for i = 2, #x.spells do if x.spells[i] ~= k.first then k.others[x.spells[i]] = true end end
      out[#out + 1] = k
    end
  end
  return out
end
local function castDone(ok, detail)
  local r = PR.castRun
  PR.castRun = nil
  if PR.castFrame then PR.castFrame:UnregisterAllEvents() end
  local Core = ns.Core
  Core.log("info", "castcheck: " .. (ok == nil and "no answer" or ok and "goes on" or "stops") .. " – " .. detail .. " casts=" .. table.concat(r.seen, ","))
  if ok == nil then Core.print("Cast check: no answer (" .. detail .. "). Try again: /wbx castcheck"); return end
  Core.db.castFall = { ok = ok, spell = r.spell, seen = table.concat(r.seen, ","), at = G().time and G().time() or 0,
    build = G().GetBuildInfo and select(2, G().GetBuildInfo()) or nil }
  if ok then Core.print("Cast check done: the game goes on to the next spell. One button works as it is.")
  else
    Core.print("Cast check done: the game stops at " .. tostring(r.spell) .. " while it is on cooldown. One button now uses one timed sequence. After the fight press |cffffd100Update macros|r.")
    Core.whenSafe("One button as a timed sequence", Core.changed)
  end
end
--- One finished cast of this character.
function PR.onCast(id)
  local r = PR.castRun
  if not r then return end
  local n = castName(id)
  if not n then r.hidden = r.hidden + 1; return end
  if #r.seen < 30 then r.seen[#r.seen + 1] = n end
  for _, k in ipairs(r.keys) do
    if n == k.first then
      k.n = k.n + 1
      if k.n >= PR.CAST_REPEATS then r.spell = k.first; return castDone(false, k.name .. ": only " .. n) end
    elseif k.others[n] and k.n > 0 then r.spell = k.first; return castDone(true, k.name .. ": " .. n .. " after " .. k.first) end
  end
end
function PR.cast(arg)
  local g, Core = G(), ns.Core
  if arg == "reset" then
    Core.db.castFall = nil
    Core.log("info", "castcheck: reset")
    Core.print("Cast check forgotten: One button uses its normal form again. Press Update macros.")
    Core.whenSafe("One button in its normal form", Core.changed)
    return true
  end
  if ns.Kit.noFall() then Core.print("Cast check: already done, One button uses one timed sequence. Check again: /wbx castcheck reset, Update macros, /wbx castcheck"); return false end
  local keys = PR.castKeys()
  if #keys == 0 then Core.print("Cast check: make a One button macro with a cooldown spell (Mind Blast) and one more spell first."); return false end
  if not (g.C_Timer and g.C_Timer.After) then Core.print("Cast check: no timer on this client."); return false end
  local run = { keys = keys, seen = {}, hidden = 0 }
  PR.castRun = run
  if not PR.castFrame then
    PR.castFrame = g.CreateFrame("Frame")
    PR.castFrame:SetScript("OnEvent", function(_, _, unit, _, id) if unit == "player" then PR.onCast(id) end end)
  end
  pcall(PR.castFrame.RegisterEvent, PR.castFrame, "UNIT_SPELLCAST_SUCCEEDED")
  g.C_Timer.After(PR.CAST_SECONDS, function()
    if PR.castRun ~= run then return end
    castDone(nil, run.hidden > 0 and "the game hides your casts" or #run.seen == 0 and "no cast seen" or "too few casts")
  end)
  Core.log("info", "castcheck: start (" .. #keys .. " One button macros)")
  Core.print("Cast check: attack one mob and keep pressing ONLY your One button macro (" .. keys[1].name .. "), about 30 seconds. The answer comes here.")
  return true
end

return PR
