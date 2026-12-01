--[[ WoWBoxer – the gear judge for Auto-equip (docs/auto-equip-flb.md; the owner, 30 Nov 2026).
  Two judges:
  - Forever Leveling BiS (by Thunder, CurseForge 1719370) when it is loaded with ForeverLevelingBiS_API version 4 or
    newer. WoWBoxer only CALLS that public API at runtime (GetGain, UPGRADE_GAIN, ScoreItem, GetSpec, GetSpecLines,
    OnChanged). The addon is All Rights Reserved: nothing of it – data, weights or code – is copied into WoWBoxer.
  - WoWBoxer's own rules (Equip.decide), with the stats of the chosen spec's role.
  "Spec for gear" per character: the class's specs; the default is the spec suggested by the squad role and the
  talents spent (the tree with the most points). With Forever Leveling BiS the chosen spec is looked up in its spec
  lines (line 1 = its main spec).
  The wrong-spec guard: when the squad role and the chosen spec disagree, or Forever Leveling BiS has no line for the
  chosen spec, the card warns, one chat line per login says so, and Auto-equip only asks – it never equips by itself.
  Auto-equip itself stays an automation that is off by default (hard rule 1). Data only (hard rule 2). ]]
local _, ns = ...
local GJ = {}
ns.GearJudge = GJ

local G = _G
local function Core() return ns.Core end
local function C() return ns.Compat end

GJ.MIN_API = 4
GJ.LOG_MAX = 20

-- ------------------------------------------------------------------ the specs (WoWBoxer's words; tab = talent tree)
-- Keys are the spec names players use; they match the keys ForeverLevelingBiS_API.GetSpecs returns (no data of it).
GJ.SPECS = {
  warrior = { { "arms", "Arms", "melee", 0 }, { "fury", "Fury", "melee", 1 }, { "protection", "Protection", "tank", 2 } },
  paladin = { { "holy", "Holy", "healer", 0 }, { "protection", "Protection", "tank", 1 }, { "retribution", "Retribution", "melee", 2 } },
  hunter = { { "beastmastery", "Beast Mastery", "ranged", 0 }, { "marksmanship", "Marksmanship", "ranged", 1 },
    { "survival", "Survival (ranged)", "ranged", 2 }, { "survivalmelee", "Survival (melee)", "melee", 2 } },
  rogue = { { "assassination", "Assassination", "melee", 0 }, { "combat", "Combat", "melee", 1 }, { "subtlety", "Subtlety", "melee", 2 } },
  priest = { { "discipline", "Discipline", "healer", 0 }, { "holy", "Holy", "healer", 1 }, { "shadow", "Shadow", "ranged", 2 } },
  shaman = { { "elemental", "Elemental", "ranged", 0 }, { "enhancement", "Enhancement", "melee", 1 }, { "restoration", "Restoration", "healer", 2 } },
  mage = { { "arcane", "Arcane", "ranged", 0 }, { "fire", "Fire", "ranged", 1 }, { "frost", "Frost", "ranged", 2 } },
  warlock = { { "affliction", "Affliction", "ranged", 0 }, { "demonology", "Demonology", "ranged", 1 }, { "destruction", "Destruction", "ranged", 2 } },
  druid = { { "balance", "Balance", "ranged", 0 }, { "feral", "Feral (cat)", "melee", 1 }, { "bear", "Bear", "tank", 1 },
    { "restoration", "Restoration", "healer", 2 } },
}
GJ.ROLE_WORD = { tank = "tank", healer = "healer", melee = "melee damage", ranged = "ranged damage" }
function GJ.spec(cls, key) for _, s in ipairs(GJ.SPECS[cls or ""] or {}) do if s[1] == key then return s end end return nil end
--- Does spec s fit the squad role? Hunters are always "ranged" in a squad, so Survival (melee) fits them too.
function GJ.fits(cls, s, role) return s[3] == role or (cls == "hunter" and role == "ranged") end
function GJ.label(cls, key) local s = GJ.spec(cls, key); return s and s[2] or tostring(key) end

-- ------------------------------------------------------------------ who am I
local function cdb() return Core().cdb or {} end
local function st() return Core().db and Core().db.settings or {} end
function GJ.me()
  local _, m = Core().me()
  local cls = m and m.cls
  if not cls and G.UnitClass then local _, f = G.UnitClass("player"); cls = type(f) == "string" and f:lower() or nil end
  return cls or "warrior", m and m.role or nil, m
end

--- Talent points per tree (0-based tab) from the talents really spent.
function GJ.tabPoints(cls)
  local out = {}
  local okR, ranks = pcall(C().talentRanks)
  local T = ns.Kit and ns.Kit.tree and ns.Kit.tree(cls)
  if not (okR and type(ranks) == "table" and T) then return out end
  local byName = {}
  for _, n in ipairs(T.nodes or {}) do byName[n.n:lower()] = n end
  for name, r in pairs(ranks) do
    local n = type(name) == "string" and byName[name:lower()]
    if n and n.t then out[n.t] = (out[n.t] or 0) + (tonumber(r) or 0) end
  end
  return out
end
--- The spec the squad role and the talents suggest: key, note (a sentence when role and talents disagree).
function GJ.suggested()
  local cls, role = GJ.me()
  local specs = GJ.SPECS[cls] or {}
  local pts = GJ.tabPoints(cls)
  local topTab, top = nil, 0
  for t, n in pairs(pts) do if n > top or (n == top and topTab and t < topTab) then topTab, top = t, n end end
  local best, bestPts
  for _, s in ipairs(specs) do
    if not role or s[3] == role then
      local n = pts[s[4]] or 0
      if not best or n > bestPts then best, bestPts = s, n end
    end
  end
  -- no squad role and no talents spent: nothing to suggest (own rules keep today's stats)
  if not role and top == 0 then return nil end
  if not best then return nil end
  local note
  if role and topTab and top > 0 and topTab ~= best[4] then
    local t = ns.Kit and ns.Kit.tree(cls)
    local treeName = t and t.trees and t.trees[topTab + 1]
    treeName = type(treeName) == "table" and (treeName.n or treeName.name) or treeName
    note = "Your talents are mostly " .. tostring(treeName or "another tree") .. ", but your squad role is " ..
      (GJ.ROLE_WORD[role] or role) .. ": the role wins."
  end
  return best[1], note
end
--- The spec for gear: the player's choice (cdb.gearSpec) or the suggested one. Returns key, chosen (true = picked).
function GJ.chosen()
  local cls = GJ.me()
  local v = cdb().gearSpec
  if v and GJ.spec(cls, v) then return v, true end
  return (GJ.suggested()), false
end
function GJ.setChosen(v)
  local cls = GJ.me()
  if v == "auto" or v == nil then cdb().gearSpec = nil; return true end
  if not GJ.spec(cls, v) then return false end
  cdb().gearSpec = v
  return true
end
--- The role the chosen spec plays (own rules use its stats: a Protection paladin = tank stats).
function GJ.specRole()
  local cls, role = GJ.me()
  local s = GJ.spec(cls, (GJ.chosen()))
  return s and s[3] or role or "melee"
end

-- ------------------------------------------------------------------ Forever Leveling BiS (its public API only)
--- The API when it is there and new enough; else nil, "missing" | "old".
function GJ.flb()
  local A = G.ForeverLevelingBiS_API
  if type(A) ~= "table" then return nil, "missing" end
  if (tonumber(A.version) or 1) < GJ.MIN_API then return nil, "old" end
  return A, "ok"
end
--- Gear judge: "flb" or "own". The default is Forever Leveling BiS when it is usable.
function GJ.judge()
  local v = st().gearJudge
  local A = GJ.flb()
  if v == "own" then return "own" end
  return A and "flb" or "own"
end
function GJ.setJudge(v)
  if v ~= "flb" and v ~= "own" then return false end
  st().gearJudge = v
  return true
end
local function api(name, ...)
  local A = GJ.flb()
  local f = A and A[name]
  if type(f) ~= "function" then return nil end
  -- select("#") keeps every return value: "nil, true" (still loading) has a hole, and # may stop at it (LuaJIT)
  local r = { n = 0 }
  local function pack(...) r.n = select("#", ...); for i = 1, r.n do r[i] = (select(i, ...)) end end
  pack(pcall(f, ...))
  if not r[1] then return nil end
  return unpack(r, 2, r.n)
end
--- Forever Leveling BiS's spec lines (a copy of what it returns: spec, setup, compare).
function GJ.lines()
  local t = api("GetSpecLines")
  local out = {}
  for i, l in ipairs(type(t) == "table" and t or {}) do
    if type(l) == "table" then out[i] = { spec = l.spec, setup = l.setup, compare = l.compare } end
  end
  return out
end
--- The line number for the chosen spec (the first line with it), or nil.
function GJ.line()
  local want = GJ.chosen()
  for i, l in ipairs(GJ.lines()) do if l.spec == want then return i end end
  return nil
end
function GJ.flbMain() local s = api("GetSpec"); return s end

-- ------------------------------------------------------------------ the guard
--- The warning when something disagrees, or nil. Also which kind: "role" | "noline".
function GJ.mismatch()
  local cls, role, m = GJ.me()
  local key = GJ.chosen()
  local s = GJ.spec(cls, key)
  local name = m and m.name or (G.UnitName and G.UnitName("player")) or "This character"
  if role and s and not GJ.fits(cls, s, role) then
    return name .. " is your " .. (GJ.ROLE_WORD[role] or role) .. ", but Spec for gear is " .. s[2] .. ".", "role"
  end
  if GJ.judge() == "flb" and not GJ.line() then
    local main = GJ.flbMain()
    return name .. (role and (" is your " .. (GJ.ROLE_WORD[role] or role)) or "") .. ", but Forever Leveling BiS scores gear for " ..
      GJ.label(cls, main) .. ". Pick " .. GJ.label(cls, key) .. " as your main spec in Forever Leveling BiS, or add it as a spec line there.", "noline"
  end
  return nil
end
--- One chat line per login when Auto-equip is on and something disagrees.
function GJ.loginWarning()
  if GJ.warned or not (ns.Auto and ns.Auto.on("autoEquip")) then return false end
  local w = GJ.mismatch()
  if not w then return false end
  GJ.warned = true
  Core().print("Auto-equip only asks: " .. w)
  Core().log("warn", "equip: " .. w)
  return true
end
--- The card's short line, or nil.
function GJ.cardLine()
  if GJ.mismatch() then return "Check Gear… – only asks" end
  return nil
end

-- ------------------------------------------------------------------ deciding with Forever Leveling BiS
GJ.decisions = {}
local function remember(link, gain, line, result)
  table.insert(GJ.decisions, 1, { item = link and link:match("%[(.-)%]") or tostring(link), gain = gain, line = line, result = result })
  while #GJ.decisions > GJ.LOG_MAX do table.remove(GJ.decisions) end
end
--- it = {link, info, tip}; worn = Equip.wornNow(). Returns a decision like Equip.decide ({act, slot, why, old, gain})
--- or {loading = true}.
function GJ.decide(it, worn)
  local A = GJ.flb()
  local E = ns.Equip
  local loc = it.info and it.info.equipLoc
  local slots = loc and E.SLOTS[loc]
  if not slots then return { why = "not gear" } end
  if not it.tip.usable then return { why = "not usable", wait = true } end
  local line = GJ.line()
  local gain, loading = api("GetGain", it.link, line, { carried = true })
  if loading then return { loading = true } end
  if gain == nil then remember(it.link, nil, line, "not for you"); return { why = "not for you (Forever Leveling BiS)" } end
  gain = tonumber(gain) or 0
  local up = tonumber(A and A.UPGRADE_GAIN) or 0.05
  if gain < up then remember(it.link, gain, line, "no upgrade"); return { why = gain == 0 and "already worn" or "no upgrade (Forever Leveling BiS)" } end
  -- the slot: an empty one first; rings and trinkets replace the worn one with the lower score
  local slot = slots[1]
  local empty
  for _, s in ipairs(slots) do if not worn[s] then empty = empty or s end end
  if empty then slot = empty
  elseif #slots == 2 then
    local a = tonumber((api("ScoreItem", worn[slots[1]].link, false, line))) or 0
    local b = tonumber((api("ScoreItem", worn[slots[2]].link, false, line))) or 0
    slot = (b < a) and slots[2] or slots[1]
  end
  local d = { act = "equip", slot = slot, old = worn[slot], gain = gain, why = "flb" }
  local function ask(why) d.act, d.why = "ask", why end
  if loc == "INVTYPE_2HWEAPON" and worn[17] then ask("layout")
  elseif slots[1] == 17 and worn[16] and worn[16].info and worn[16].info.equipLoc == "INVTYPE_2HWEAPON" then ask("layout")
  elseif loc == "INVTYPE_TRINKET" then ask("trinket")
  elseif it.tip.boe then ask("boe")
  elseif GJ.mismatch() then ask("spec") end
  remember(it.link, gain, line, d.act)
  return d
end
--- "+12 % for Protection, Forever Leveling BiS"
function GJ.gainWords(gain)
  local cls = GJ.me()
  return string.format("+%d %% for %s, Forever Leveling BiS", math.floor((tonumber(gain) or 0) * 100 + 0.5), GJ.label(cls, (GJ.chosen())))
end

-- ------------------------------------------------------------------ diagnose (diag.equip.flb)
function GJ.diag()
  local A, state = GJ.flb()
  local raw = G.ForeverLevelingBiS_API
  local key, picked = GJ.chosen()
  local sugg, note = GJ.suggested()
  local main, setup = api("GetSpec")
  local w, kind = GJ.mismatch()
  return { present = type(raw) == "table", api = type(raw) == "table" and tonumber(raw.version) or nil, state = state,
    judge = GJ.judge(), usable = A ~= nil, main = main, setup = setup, lines = GJ.lines(), line = GJ.line(),
    chosen = key, picked = picked, suggested = sugg, note = note, role = select(2, GJ.me()), mismatch = w, kind = kind,
    upgradeGain = A and A.UPGRADE_GAIN or nil, decisions = GJ.decisions }
end

-- ------------------------------------------------------------------ refresh when Forever Leveling BiS changes
function GJ.Init()
  local A = GJ.flb()
  if A and type(A.OnChanged) == "function" and not GJ.hooked then
    GJ.hooked = true
    pcall(A.OnChanged, function()
      if ns.Equip and ns.Equip.flbChanged then pcall(ns.Equip.flbChanged) end
      if ns.UI and ns.UI.Refresh and ns.UI.frame and ns.UI.frame:IsShown() then pcall(ns.UI.Refresh) end
    end)
  end
end

return GJ
