--[[ WoWBoxer – proof that what the player chose stays chosen (owner, 2 Dec 2026).
  At logout (and /reload) a short snapshot of this character's choices goes into WoWBoxerDB.diag[char].persist:
  per-macro extra lines (cdb.keyLines), the all-macro switches and Take the leader's target, own macros, the sequence
  choice, Advanced targeting, ticked squad macros, kept-off-bars, the bar settings, which WBX macro sits on which
  action button, and the keys that press them. At the next login the selftest compares it with what is there now and
  writes diag.persistDiff; tools/read_log.py prints every line that changed although nobody clicked anything.
  Read-only: it reads the game and WoWBoxer's data, it never writes to the game. ]]
local _, ns = ...
local P = {}
ns.Persist = P

local function Core() return ns.Core end

local function put(out, path, v)
  if v == nil then return end
  if type(v) == "table" then
    for k, x in pairs(v) do put(out, path .. "." .. tostring(k), x) end
  else out[path] = tostring(v) end
end

--- This character's choices as a flat {path = text} table (only strings, small: about 100 entries).
function P.snapshot()
  local core = Core()
  local cdb, db = core.cdb, core.db
  local C, R, M = ns.Compat, ns.Rules, ns.Macros
  local out = {}
  if not (cdb and db) then return out end
  put(out, "keyLines", cdb.keyLines)
  local _, me = core.me()
  if me then
    for _, x in ipairs(M.LINES) do
      if x.applies(me) then out["line." .. x.key] = M.lineOn(x.key, me.lines, me) and "on" or "off" end
    end
    local names = {}
    for i, c in ipairs(me.customSeq or {}) do names[#names + 1] = (c.slot or i) .. ":" .. tostring(c.name) end
    out["own"] = table.concat(names, "|")
    put(out, "seq", me.seq); put(out, "seqTier", me.seqTier); put(out, "seqTarget", me.seqTarget and "on" or nil)
    put(out, "role", me.role)
  end
  local ov = {}
  for name in pairs(cdb.overrides or {}) do ov[#ov + 1] = name end
  table.sort(ov)
  out["overrides"] = table.concat(ov, "|")
  put(out, "squadKeys", cdb.squadKeys)
  put(out, "offBars", cdb.offBars)
  put(out, "bar.main", cdb.primaryBar); put(out, "bar.other", cdb.secondaryBar)
  put(out, "askReplace", cdb.askReplace); put(out, "barFit", cdb.barFit); put(out, "keepUnits", cdb.keepUnits)
  -- the game: every WBX macro by name (and icon), the button it sits on and the keys that press it
  local ok = pcall(function()
    local list = {}
    for _, x in ipairs(C.characterMacros()) do if R.isOurs(x.name) then list[#list + 1] = x end end
    for _, x in ipairs(C.accountMacros()) do if R.isOurs(x.name) then list[#list + 1] = x end end
    for _, x in ipairs(list) do out["macro." .. x.name] = tostring(x.icon or "") end
    for slot = 1, 120 do
      local a = C.actionInfo(slot)
      if a and a.kind == "macro" and R.isOurs(a.name) then
        out["slot." .. slot] = a.name
        local keys = {}
        for _, k in ipairs(ns.Binds.keysFor(a.name, slot)) do keys[#keys + 1] = k.key end
        if #keys > 0 then out["keys." .. slot] = table.concat(keys, ",") end
      end
    end
  end)
  if not ok then out["error"] = "could not read the game's macros" end
  return out
end

--- {{path, before, after}} sorted by path; nil values show as "-".
function P.diff(a, b)
  local keys, seen, out = {}, {}, {}
  for k in pairs(a or {}) do if not seen[k] then seen[k] = true; keys[#keys + 1] = k end end
  for k in pairs(b or {}) do if not seen[k] then seen[k] = true; keys[#keys + 1] = k end end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local x, y = (a or {})[k], (b or {})[k]
    if x ~= y then out[#out + 1] = { k, x or "-", y or "-" } end
  end
  return out
end

--- Logout / reload: keep the snapshot (diag is per character key; the selftest at the next login reads it).
function P.atLogout()
  local core = Core()
  if not (core.db and core.charKey) then return end
  core.db.diag = type(core.db.diag) == "table" and core.db.diag or {}
  local dg = core.db.diag[core.charKey] or {}
  core.db.diag[core.charKey] = dg
  dg.persist = { at = time and time() or 0, level = ns.Compat.playerLevel(), snap = P.snapshot() }
end

--- Selftest after login: compare with the snapshot of the last logout. Returns persist, persistDiff for the diag.
function P.atLogin(old)
  local prev = type(old) == "table" and type(old.persist) == "table" and old.persist or nil
  if not (prev and type(prev.snap) == "table") then return prev, nil end
  local d = P.diff(prev.snap, P.snapshot())
  local res = { since = prev.at, levelThen = prev.level, levelNow = ns.Compat.playerLevel(), changed = d }
  if #d > 0 then
    local first = {}
    for i, x in ipairs(d) do if i <= 4 then first[#first + 1] = x[1] .. " " .. x[2] .. " -> " .. x[3] end end
    Core().log("warn", "persist: " .. #d .. " choice(s) changed since logout without a click: " .. table.concat(first, "; "))
  else
    Core().log("info", "persist: every choice is as it was at logout")
  end
  return prev, res
end

return P
