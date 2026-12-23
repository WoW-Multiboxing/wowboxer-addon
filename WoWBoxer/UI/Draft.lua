--[[ WoWBoxer – Save and Cancel (owner, 2 Dec 2026: "a normal Save and Cancel in the bottom right").
  A change made with a tick box, switch or dropdown in the window (and the quick toggles on macro cards) is a draft
  until Save. The data changes at once, so every page shows the draft; Draft only remembers what each click changed:
  it compares a flat view of the settings before and after the click and journals the original value of every path
  that click changed. Cancel puts exactly those paths back. Buttons that act at once (Place all, Apply, presets, Use
  my party, the Macro editor's own Save, …) are never journaled, so Cancel never undoes them.
  Effects outside WoWBoxer's data (Fit action bars, Keep party slots, nearby detection's game settings) wait for Save
  (Draft.defer) and then run out of combat (Core.whenSafe, rule 4). Save also updates the WBX macros the draft changed
  (same macros, same names, buttons and keys: EditMacro only). Then "Saved" and the offer to copy to the squad.
  Leaving the page, closing the window or switching character with unsaved changes asks: Save, Discard, Keep editing.
  At logout an unsaved draft is put back (nothing half-saved is written) and the next login says so in one line. ]]
local _, ns = ...
local D = {}
ns.Draft = D

local function Core() return ns.Core end
local NIL, TBL = "\0nil", "\0table"
local SEP, RS = "\31", "\30"
D.j = {}        -- path -> original value (NIL = absent, TBL = a table)
D.fx = {}       -- key -> {prev, cur, fn, label}
D.fxOrder = {}
D.depth = 0

-- the settings a draft can hold: WoWBoxerDB.settings (minus window spots and bookkeeping), these per-character keys,
-- each member's own choices and the squad's "Leader's level"
local SKIP_SETTINGS = { window = true, minimapAngle = true, debug = true, squadGuideOffered = true, addons = true }
D.CDB_KEYS = { "primaryBar", "secondaryBar", "askReplace", "reminders", "barFit", "barFitMin", "keepUnits", "keyLines",
  "gearSpec", "planTo", "squadKeys", "offBars", "extras", "skip" }
D.MEMBER_KEYS = { "role", "seq", "seqTier", "seqTarget", "assist", "lines", "guide", "build", "buildName", "talented", "pins", "tags" }

local function enc(k) return (type(k) == "number" and "n" or "s") .. tostring(k) end
local function dec(s) local t, v = s:sub(1, 1), s:sub(2); if t == "n" then return tonumber(v) end return v end
local function walk(prefix, v, out)
  if type(v) == "table" then
    out[prefix] = TBL
    for k, x in pairs(v) do if type(k) == "string" or type(k) == "number" then walk(prefix .. SEP .. enc(k), x, out) end end
  elseif type(v) ~= "function" and type(v) ~= "userdata" then out[prefix] = v end
end

--- The draftable settings as {path = value}.
function D.flatten()
  local core = Core()
  local out = {}
  local db, cdb = core and core.db, core and core.cdb
  if not (db and cdb) then return out end
  for k, v in pairs(db.settings or {}) do if not SKIP_SETTINGS[k] and type(k) == "string" then walk("S" .. SEP .. enc(k), v, out) end end
  for _, k in ipairs(D.CDB_KEYS) do walk("C" .. SEP .. enc(k), cdb[k], out) end
  for _, s in ipairs(db.squads or {}) do
    if type(s.id) == "string" then
      walk("Q" .. RS .. s.id .. SEP .. enc("linkLevels"), s.linkLevels, out)
      for _, m in ipairs(s.members or {}) do
        if type(m.id) == "string" then
          local root = "M" .. RS .. s.id .. RS .. m.id
          for _, k in ipairs(D.MEMBER_KEYS) do walk(root .. SEP .. enc(k), m[k], out) end
        end
      end
    end
  end
  return out
end

-- settings that are ON when not set: ticked and unticked again (true where it was unset) is no change
local DEFAULT_ON = {}
for _, k in ipairs({ "animations", "seqStrip", "nextSpell", "team", "windowMark", "lootPanel" }) do DEFAULT_ON["S" .. SEP .. "s" .. k] = true end
for _, k in ipairs({ "askReplace", "reminders", "barFit", "keepUnits" }) do DEFAULT_ON["C" .. SEP .. "s" .. k] = true end
local function norm(p, v)
  if DEFAULT_ON[p] and (v == nil or v == NIL) then return true end
  if v == NIL then return nil end
  return v
end

local function split(path)
  local parts = {}
  for x in (path .. SEP):gmatch("(.-)" .. SEP) do parts[#parts + 1] = x end
  local root = table.remove(parts, 1)
  for i, x in ipairs(parts) do parts[i] = dec(x) end
  return root, parts
end
--- The table a path starts in, or nil when it is gone (a deleted member or squad).
local function rootTable(root)
  local core = Core()
  if root == "S" then return core.db.settings end
  if root == "C" then return core.cdb end
  local kind, sid, mid = root:match("^(%a)" .. RS .. "([^" .. RS .. "]+)" .. RS .. "?(.*)$")
  local s = sid and ns.State.squad(core.db, sid)
  if not s then return nil end
  if kind == "Q" then return s end
  if kind == "M" then return ns.State.member(s, mid) end
  return nil
end
local function alive(path) return rootTable((split(path))) ~= nil end

local function onChange()
  if ns.UI and ns.UI.RefreshFooter then pcall(ns.UI.RefreshFooter) end
end

--- Run fn (one click on a setting) and journal what it changed. Nested calls count as one click.
function D.wrap(fn, ...)
  if D.depth > 0 or not (Core() and Core().db and Core().cdb) then return fn(...) end
  local before = D.flatten()
  if next(D.j) == nil then
    -- the macros that already wait for an update before this draft (Save updates only the ones the draft changes)
    D.stale = {}
    local okC, ctx = pcall(Core().compute)
    for _, it in ipairs(okC and ctx and ctx.macros and ctx.macros.items or {}) do if it.status == "update" then D.stale[it.name] = true end end
  end
  D.depth = 1
  local ok, a, b = pcall(fn, ...)
  D.depth = 0
  local after = D.flatten()
  for p, v in pairs(before) do
    if after[p] ~= v and D.j[p] == nil and (after[p] ~= nil or alive(p)) then D.j[p] = v end
  end
  for p in pairs(after) do if before[p] == nil and D.j[p] == nil then D.j[p] = NIL end end
  onChange()
  if not ok then error(a, 0) end
  return a, b
end

--- Inside a click on a setting: keep the effect outside WoWBoxer's data for Save and return true (the caller skips it
--- now). prev/cur = the state before/after (the first prev is kept); Save runs fn only when the final state differs.
function D.defer(key, prev, cur, fn, label)
  if D.depth == 0 then return false end
  local e = D.fx[key]
  if not e then e = { prev = prev }; D.fx[key] = e; D.fxOrder[#D.fxOrder + 1] = key end
  e.cur, e.fn, e.label = cur, fn, label or key
  return true
end

-- what the Automation page remembers for its Custom preset and card switches: put back by Cancel, but not a change the
-- player made, so not counted
local QUIET = { "S" .. SEP .. "sautoCustom", "S" .. SEP .. "sautoGroup" }
local function isMemory(p)
  for _, q in ipairs(QUIET) do if p == q or p:sub(1, #q + 1) == q .. SEP then return true end end
  return false
end
--- The paths of the draft that differ from what is saved: {path = original}.
function D.changes()
  local cur, out, n = D.flatten(), {}, 0
  for p, orig in pairs(D.j) do
    local now = cur[p]
    local differs = norm(p, now) ~= norm(p, orig)
    if differs and (now ~= nil or alive(p)) then out[p] = orig; if now ~= TBL and orig ~= TBL and not isMemory(p) then n = n + 1 end end
  end
  for _, e in pairs(D.fx) do if e.cur ~= e.prev and n == 0 then n = 1 end end
  return out, n
end
function D.dirty() local _, n = D.changes(); return n > 0 end
function D.count() local _, n = D.changes(); return n end
--- True when the draft changed extra line `key` of macro `name` (the card marks it).
function D.keyChanged(name, key)
  local p = "C" .. SEP .. enc("keyLines") .. SEP .. enc(name) .. SEP .. enc(key)
  if D.j[p] == nil then return false end
  local ch = D.changes()
  return ch[p] ~= nil
end
--- Forget the journal for every path under a prefix (the Macro editor saved that macro: it is saved now).
function D.forgetKey(name)
  local p = "C" .. SEP .. enc("keyLines") .. SEP .. enc(name)
  for k in pairs(D.j) do if k == p or k:sub(1, #p + 1) == p .. SEP then D.j[k] = nil end end
  onChange()
end

local function clear() D.j, D.fx, D.fxOrder, D.stale = {}, {}, {}, nil end

--- Put the saved values back (Cancel / Discard / logout).
function D.restore()
  local paths = {}
  for p in pairs(D.j) do paths[#paths + 1] = p end
  table.sort(paths, function(a, b)
    local _, na = a:gsub(SEP, ""); local _, nb = b:gsub(SEP, "")
    if na ~= nb then return na < nb end
    return a < b
  end)
  local n = 0
  for _, p in ipairs(paths) do
    local orig = D.j[p]
    local root, keys = split(p)
    local t = rootTable(root)
    for i = 1, #keys - 1 do
      if not t then break end
      local nx = t[keys[i]]
      if type(nx) ~= "table" then
        if orig == NIL then t = nil; break end
        nx = {}; t[keys[i]] = nx
      end
      t = nx
    end
    if t then
      local k = keys[#keys]
      if orig == NIL then t[k] = nil
      elseif orig == TBL then if type(t[k]) ~= "table" then t[k] = {} end
      else t[k] = orig end
      n = n + 1
    end
  end
  return n
end

local function afterRestore()
  if ns.UI and ns.UI.ApplyWindowSettings then pcall(ns.UI.ApplyWindowSettings) end
  if ns.LootWatch then ns.LootWatch.apply() end
  if ns.SeqStrip then ns.SeqStrip.markDirty(); if ns.SeqStrip.request then ns.SeqStrip.request() end end
  if ns.TeamFrame and ns.TeamFrame.Refresh then pcall(ns.TeamFrame.Refresh) end
  if ns.Gather then ns.Gather.version = (ns.Gather.version or 0) + 1 end
  if ns.GatherPins and ns.GatherPins.invalidate then pcall(ns.GatherPins.invalidate) end
end

--- Cancel: everything back as it was saved.
function D.cancel()
  local n = D.count()
  D.restore()
  clear()
  afterRestore()
  if n > 0 then Core().log("info", "draft: " .. n .. " change(s) cancelled") end
  Core().changed()
  return n
end

--- The WBX macros the draft changed (not the ones that already waited for an update): EditMacro only, so every
--- macro keeps its name, icon slot, button and keybind. Out of combat (Core.whenSafe).
local function updateMacros(stale)
  Core().whenSafe("Save", function()
    local ctx = Core().compute()
    if not ctx then return end
    local items = {}
    for _, it in ipairs(ctx.macros and ctx.macros.items or {}) do
      if it.status == "update" and not (stale and stale[it.name]) then items[#items + 1] = it end
    end
    if #items == 0 then return end
    local res = ns.Macros.apply({ items = items })
    Core().log("info", "save: " .. res.updated .. " WBX macro(s) updated" .. (#res.failed > 0 and (", " .. #res.failed .. " failed") or ""))
    Core().changed()
  end)
end

--- Save: keep the draft, run the waiting effects out of combat, update the macros it changed, show "Saved" and offer
--- to copy the settings to the squad. quiet = no "Saved" and no offer (an Import or "Use them" took over).
function D.save(quiet)
  local n = D.count()
  local fx, order, stale = D.fx, D.fxOrder, D.stale
  clear()
  for _, key in ipairs(order) do
    local e = fx[key]
    if e and e.cur ~= e.prev and e.fn then Core().whenSafe(e.label, e.fn) end
  end
  if n > 0 then
    Core().log("info", "draft: " .. n .. " change(s) saved")
    updateMacros(stale)
  end
  if not quiet and ns.UI and ns.UI.FlashSaved then ns.UI.FlashSaved() end
  Core().changed() -- Settings.check: offers "Send these settings to your other characters?" when something travels
  return n
end

--- Before something replaces the data (Import, "Use them", Reset): a waiting draft is saved quietly.
function D.settle(why)
  if next(D.j) == nil and next(D.fx) == nil then return end
  if D.dirty() then Core().log("info", "draft saved before " .. tostring(why)); D.save(true) else clear(); onChange() end
end

--- Run go() now when nothing is unsaved, else ask first: Save, Discard, Keep editing.
function D.guard(go, what)
  if not D.dirty() then return go() end
  local n = D.count()
  ns.UI.Popup("You have " .. n .. " unsaved change" .. (n == 1 and "" or "s") .. (what and (" – " .. what .. "?") or "."), {
    { "Save", function() D.save(); go() end, "Keeps your changes, then goes on." },
    { "Discard", function() D.cancel(); go() end, "Puts back what was saved, then goes on." },
    { "Keep editing", function() if D.onKeep then D.onKeep() end end, "Stays here with your changes." } })
  return false
end

--- Logout or /reload with unsaved changes: put back what was saved (SavedVariables get only saved choices).
function D.atLogout()
  local n = D.count()
  if n == 0 then clear(); return end
  D.restore()
  clear()
  local cdb = Core().cdb
  if cdb then cdb.draftLost = n end
  Core().log("info", "draft: " .. n .. " unsaved change(s) not kept at logout")
end
--- Next login: one line when the last session ended with unsaved changes.
function D.atLogin()
  local cdb = Core().cdb
  local n = cdb and tonumber(cdb.draftLost)
  if not n then return end
  cdb.draftLost = nil
  Core().print(n .. " unsaved change" .. (n == 1 and " was" or "s were") .. " not kept when you logged out. Use Save at the bottom right of the WoWBoxer window.")
end

return D
