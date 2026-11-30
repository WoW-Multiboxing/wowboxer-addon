-- Auto-equip with Forever Leveling BiS as the gear judge (docs/auto-equip-flb.md §4). A FAKE ForeverLevelingBiS_API
-- with made-up numbers: nothing of the real addon (data, weights, code) is in WoWBoxer or its tests.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function link(id, name) return "|cff1eff00|Hitem:" .. id .. "::::::::20:::::|h[" .. name .. "]|h|r" end

--- cls (upper case), role in the squad (nil = no squad), fake = the fake API table (nil = Forever Leveling BiS missing)
local function boot(cls, role, fake)
  local W = Mock.new(H, { name = "Dorin", class = cls or "PALADIN", race = "Human", level = 20 })
  W.env.ForeverLevelingBiS_API = fake
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  if role then
    local sq = ns.State.newSquad({ name = "Duo", members = {
      { name = "Dorin", cls = (cls or "PALADIN"):lower(), race = "human", role = role, leader = true },
      { name = "Anna", cls = "priest", race = "human", role = "healer" } } })
    ns.Core.db.squads = { sq }; ns.Core.db.active = sq.id
  end
  W.bags, W.inv, W.items, W.equipped = { [0] = {} }, {}, {}, {}
  local env = W.env
  env.C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and 16 or 0 end,
    GetContainerItemLink = function(b, s) return W.bags[b] and W.bags[b][s] end,
  }
  env.GetItemInfo = function(l)
    local it = W.items[l]
    if not it then return nil end
    return it.name, l, it.quality or 2, it.ilvl or 20, 15, "Armor", "Mail", 1, it.loc
  end
  env.GetItemStats = function(l) local it = W.items[l]; return it and it.stats end
  local function lines(l)
    local it = W.items[l]
    if not it then return nil end
    local out = { { leftText = it.name } }
    if it.boe then out[#out + 1] = { leftText = "Binds when equipped" } end
    return { lines = out }
  end
  env.C_TooltipInfo = {
    GetBagItem = function(b, s) return lines(W.bags[b] and W.bags[b][s]) end,
    GetInventoryItem = function(_, slot) return lines(W.inv[slot]) end,
  }
  env.GetInventoryItemLink = function(_, slot) return W.inv[slot] end
  env.EquipItemByName = function(l, slot)
    if W.combat then error("in combat") end
    W.equipped[#W.equipped + 1] = { l, slot }
    for _, bag in pairs(W.bags) do for s, x in pairs(bag) do if x == l then bag[s] = W.inv[slot] end end end
    W.inv[slot] = l
  end
  ns.Auto.set("autoEquip", true)
  ns.Auto.set("chat", true)
  W.fire("PLAYER_ENTERING_WORLD")
  return W, ns
end
--- A fake API: gains[link] = number | "loading" | nil; scores[link] = number; lines = spec lines; main = GetSpec().
local function fakeAPI(version)
  local F = { version = version or 4, UPGRADE_GAIN = 0.05, gains = {}, scores = {}, calls = {}, main = "holy",
    lines = { { spec = "holy", setup = "held", compare = "worn" } } }
  function F.GetGain(l, line, opts)
    F.calls[#F.calls + 1] = { l = l, line = line, carried = opts and opts.carried }
    local g = F.gains[l]
    if g == "loading" then return nil, true end
    return g
  end
  function F.ScoreItem(l) return F.scores[l] end
  function F.GetSpec() return F.main, "held", "PALADIN" end
  function F.GetSpecLines() local t = {}; for i, x in ipairs(F.lines) do t[i] = { spec = x.spec, setup = x.setup, compare = x.compare } end return t end
  function F.OnChanged(fn) F.changed = fn end
  return F
end
local function item(W, id, name, loc, extra)
  local l = link(id, name)
  W.items[l] = { name = name, loc = loc, stats = { ITEM_MOD_STAMINA_SHORT = 3 } }
  for k, v in pairs(extra or {}) do W.items[l][k] = v end
  return l
end
local function arrive(W, slot, l) W.bags[0][slot] = l; W.fire("BAG_UPDATE_DELAYED") end
local function asked(ns) return ns.UI.popup and ns.UI.popup:IsShown() and ns.UI.popup.text:GetText() or nil end
local function closePopup(ns) if ns.UI.popup then ns.UI.popup:Hide() end end
local function chat(W, pat) for _, m in ipairs(W.chat) do if m:find(pat, 1, true) then return m end end return nil end

-- ------------------------------------------------------------------ the judge: missing / old / there
do
  local _, ns = boot("PALADIN", "healer", nil)
  H.eq(ns.GearJudge.judge(), "own", "Forever Leveling BiS missing: own rules")
  local _, ns3 = boot("PALADIN", "healer", fakeAPI(3))
  H.eq(ns3.GearJudge.judge(), "own", "API 3 (too old): own rules")
  H.eq(select(2, ns3.GearJudge.flb()), "old", "… and it says so")
  local _, ns4 = boot("PALADIN", "healer", fakeAPI(4))
  H.eq(ns4.GearJudge.judge(), "flb", "API 4: Forever Leveling BiS by default")
  ns4.GearJudge.setJudge("own")
  H.eq(ns4.GearJudge.judge(), "own", "the player can pick own rules")
end

-- ------------------------------------------------------------------ gains
do
  local F = fakeAPI()
  local W, ns = boot("PALADIN", "healer", F)
  W.inv[5] = item(W, 100, "Old Chest", "INVTYPE_CHEST")
  local up = item(W, 101, "Big Chest", "INVTYPE_CHEST"); F.gains[up] = 0.12
  arrive(W, 1, up)
  H.eq(W.equipped[1] and W.equipped[1][1], up, "gain 0.12 ≥ 0.05: equipped")
  H.ok(chat(W, "+12 % for Holy, Forever Leveling BiS"), "chat line with the gain and the spec")
  H.eq(F.calls[1].line, 1, "asked for line 1 (main spec Holy)")
  H.eq(F.calls[1].carried, true, "with carried = true")
  local small = item(W, 102, "Small Gloves", "INVTYPE_HAND"); W.inv[10] = item(W, 103, "Old Gloves", "INVTYPE_HAND"); F.gains[small] = 0.04
  W.equipped = {}; arrive(W, 2, small)
  H.eq(#W.equipped, 0, "gain 0.04 < 0.05: nothing")
  local exact = item(W, 104, "Exact Boots", "INVTYPE_FEET"); W.inv[8] = item(W, 105, "Old Boots", "INVTYPE_FEET"); F.gains[exact] = 0.05
  arrive(W, 3, exact)
  H.eq(W.equipped[1] and W.equipped[1][1], exact, "gain exactly 0.05: equipped")
  local no = item(W, 106, "Plate Legs", "INVTYPE_LEGS"); W.inv[7] = item(W, 107, "Old Legs", "INVTYPE_LEGS"); F.gains[no] = nil
  W.equipped = {}; arrive(W, 4, no)
  H.eq(#W.equipped, 0, "nil (can't wear): nothing")
  H.eq(asked(ns), nil, "… and no question")
  -- loading → retry
  local slow = item(W, 108, "Slow Belt", "INVTYPE_WAIST"); W.inv[6] = item(W, 109, "Old Belt", "INVTYPE_WAIST"); F.gains[slow] = "loading"
  W.equipped = {}; arrive(W, 5, slow)
  H.eq(#W.equipped, 0, "still loading: waits")
  H.ok(not ns.Equip.seen[slow], "… and looks again later")
  F.gains[slow] = 0.2
  if F.changed then F.changed() end
  H.eq(W.equipped[1] and W.equipped[1][1], slow, "loaded (OnChanged): equipped")
  local never = item(W, 110, "Never Cloak", "INVTYPE_CLOAK"); W.inv[15] = item(W, 111, "Old Cloak", "INVTYPE_CLOAK"); F.gains[never] = "loading"
  W.equipped = {}; arrive(W, 6, never)
  W.now = W.env.GetTime() + 11
  W.fire("BAG_UPDATE_DELAYED")
  H.ok(ns.Equip.seen[never], "still loading after 10 s: given up")
  H.eq(#W.equipped, 0, "… nothing equipped")
end

-- ------------------------------------------------------------------ always asked: bind on equip, trinket, weapon layout
do
  local F = fakeAPI()
  local W, ns = boot("PALADIN", "healer", F)
  W.inv[1] = item(W, 200, "Old Helm", "INVTYPE_HEAD")
  local boe = item(W, 201, "BoE Helm", "INVTYPE_HEAD", { boe = true }); F.gains[boe] = 0.3
  arrive(W, 1, boe)
  H.eq(#W.equipped, 0, "bind on equip: not equipped by itself")
  H.ok(asked(ns) and asked(ns):find("binds to you", 1, true), "… asked: " .. tostring(asked(ns)))
  H.ok(asked(ns):find("+30 % for Holy", 1, true), "… the question shows the gain")
  closePopup(ns)
  W.inv[13] = item(W, 202, "Old Trinket A", "INVTYPE_TRINKET"); W.inv[14] = item(W, 203, "Old Trinket B", "INVTYPE_TRINKET")
  local tr = item(W, 204, "New Trinket", "INVTYPE_TRINKET"); F.gains[tr] = 0.2
  arrive(W, 2, tr)
  H.ok(asked(ns) and asked(ns):find("Trinkets", 1, true), "a trinket: asked")
  closePopup(ns)
  W.inv[16] = item(W, 205, "Old Mace", "INVTYPE_WEAPON"); W.inv[17] = item(W, 206, "Old Shield", "INVTYPE_SHIELD")
  local two = item(W, 207, "Big Hammer", "INVTYPE_2HWEAPON"); F.gains[two] = 0.4
  arrive(W, 3, two)
  H.ok(asked(ns) and asked(ns):find("changes your weapons", 1, true), "a two-hander over one-hand + shield: asked")
  closePopup(ns)
  H.eq(#W.equipped, 0, "none of them equipped by itself")
end

-- ------------------------------------------------------------------ rings: the lower ScoreItem is replaced
do
  local F = fakeAPI()
  local W = boot("PALADIN", "healer", F)
  W.inv[11] = item(W, 300, "Good Ring", "INVTYPE_FINGER"); F.scores[W.inv[11]] = 40
  W.inv[12] = item(W, 301, "Weak Ring", "INVTYPE_FINGER"); F.scores[W.inv[12]] = 10
  local r = item(W, 302, "New Ring", "INVTYPE_FINGER"); F.gains[r] = 0.1
  arrive(W, 1, r)
  H.eq(W.equipped[1] and W.equipped[1][2], 12, "the ring goes where the worn ring scores lower (slot 12)")
end

-- ------------------------------------------------------------------ spec lines
do
  local F = fakeAPI()
  F.main = "holy"
  F.lines = { { spec = "holy", setup = "held", compare = "worn" }, { spec = "protection", setup = "shield", compare = "bags" } }
  local W, ns = boot("PALADIN", "tank", F)
  H.eq(ns.GearJudge.chosen(), "protection", "a tank paladin: Spec for gear suggests Protection")
  H.eq(ns.GearJudge.line(), 2, "Protection is Forever Leveling BiS's line 2")
  H.eq(ns.GearJudge.mismatch(), nil, "an off line for the spec: no warning")
  W.inv[5] = item(W, 400, "Old Chest", "INVTYPE_CHEST")
  local c = item(W, 401, "Tank Chest", "INVTYPE_CHEST"); F.gains[c] = 0.1
  arrive(W, 1, c)
  H.eq(F.calls[#F.calls].line, 2, "the gain is asked for line 2")
  H.eq(W.equipped[1] and W.equipped[1][1], c, "and it is equipped")
  H.ok(chat(W, "+10 % for Protection"), "the chat line names Protection")
end
do
  -- the owner's case: a Protection paladin, Forever Leveling BiS only scores Holy
  local F = fakeAPI()
  local W, ns = boot("PALADIN", "tank", F)
  H.eq(ns.GearJudge.line(), nil, "no line for Protection")
  local w = ns.GearJudge.mismatch()
  H.ok(w and w:find("Dorin is your tank, but Forever Leveling BiS scores gear for Holy", 1, true), "the warning: " .. tostring(w))
  W.inv[5] = item(W, 500, "Old Chest", "INVTYPE_CHEST")
  local c = item(W, 501, "Holy Robe", "INVTYPE_CHEST"); F.gains[c] = 0.3
  arrive(W, 1, c)
  H.eq(#W.equipped, 0, "no line: never equipped by itself")
  H.ok(asked(ns) and asked(ns):find("Spec for gear", 1, true), "… only asked")
  closePopup(ns)
  W.chat = {}
  H.ok(ns.GearJudge.loginWarning(), "one chat line at login")
  H.ok(chat(W, "Auto-equip only asks: Dorin is your tank"), "… it says why")
  H.eq(ns.GearJudge.loginWarning(), false, "… only once per login")
  ns.UI.Open("automation")
  local card
  for _, t in ipairs(ns.UI.panels.automation.ticks) do if t.key == "autoEquip" then card = t end end
  H.ok(card and card.line:GetText():find("Check Gear", 1, true), "the Auto-equip card warns")
  H.ok(card and card.gear, "the card has a Gear… button")
  card.gear:Click()
  H.ok(ns.UI.panels.gear and ns.UI.panels.gear:IsShown(), "Gear… opens the gear page")
  H.ok(ns.UI.panels.gear.warn:GetText():find("scores gear for Holy", 1, true), "the page shows the warning")
end
do
  -- role and the chosen spec disagree (picked by hand): tank + Holy
  local F = fakeAPI()
  F.lines = { { spec = "holy" }, { spec = "protection" } }
  local _, ns = boot("PALADIN", "tank", F)
  ns.GearJudge.setChosen("holy")
  local w, kind = ns.GearJudge.mismatch()
  H.eq(kind, "role", "tank role with Spec for gear Holy: mismatch")
  H.ok(w and w:find("is your tank, but Spec for gear is Holy", 1, true), "… in words: " .. tostring(w))
  ns.GearJudge.setChosen("auto")
  H.eq(ns.GearJudge.mismatch(), nil, "Suggested again: fine")
end
do
  local F = fakeAPI(); F.main = "feral"; F.lines = { { spec = "feral" }, { spec = "bear" } }
  local _, ns = boot("DRUID", "tank", F)
  H.eq(ns.GearJudge.chosen(), "bear", "a druid tank: Bear, not Feral (cat)")
  H.eq(ns.GearJudge.line(), 2, "… Forever Leveling BiS's Bear line")
  ns.GearJudge.setChosen("feral")
  H.eq(select(2, ns.GearJudge.mismatch()), "role", "a druid tank set to Feral (cat): warning")
end
do
  local F = fakeAPI(); F.main = "survivalmelee"; F.lines = { { spec = "survivalmelee" } }
  local _, ns = boot("HUNTER", "ranged", F)
  ns.GearJudge.setChosen("survivalmelee")
  H.eq(ns.GearJudge.chosen(), "survivalmelee", "a hunter picks Survival (melee)")
  H.eq(ns.GearJudge.mismatch(), nil, "… fits a hunter's (ranged) squad role, on line 1: fine")
  local _, ns2 = boot("HUNTER", "ranged", F)
  H.eq(ns2.GearJudge.chosen() ~= "survivalmelee", true, "a ranged hunter is never suggested Survival (melee)")
  H.eq(select(2, ns2.GearJudge.mismatch()), "noline", "… and FLB only has a melee line: only asks")
end

-- ------------------------------------------------------------------ own rules: a Protection paladin gets tank stats
do
  local W, ns = boot("PALADIN", "tank", nil)
  local rel = ns.Equip.myRel()
  H.ok(rel.ITEM_MOD_DODGE_RATING_SHORT, "own rules, Protection: tank stats count")
  H.ok(not rel.ITEM_MOD_SPELL_HEALING_DONE_SHORT, "… healing does not")
  ns.GearJudge.setChosen("holy")
  W.inv[5] = item(W, 600, "Old Chest", "INVTYPE_CHEST")
  local c = item(W, 601, "Better Chest", "INVTYPE_CHEST", { stats = { ITEM_MOD_STAMINA_SHORT = 9 } })
  arrive(W, 1, c)
  H.eq(#W.equipped, 0, "own rules with a mismatch: not equipped by itself")
  H.ok(asked(ns) and asked(ns):find("Spec for gear", 1, true), "… asked")
end
do
  local _, ns = boot("PALADIN", nil, nil)
  H.eq(ns.GearJudge.suggested(), nil, "no squad role and no talents: nothing suggested")
  H.ok(ns.Equip.myRel().ITEM_MOD_STRENGTH_SHORT, "… own rules keep today's stats")
end

-- ------------------------------------------------------------------ Copy settings
do
  local _, ns = boot("PALADIN", "tank", fakeAPI())
  ns.GearJudge.setJudge("own"); ns.GearJudge.setChosen("retribution")
  local text = ns.Settings.encode()
  H.ok(text:find("gj=own", 1, true) and text:find("gsp=retribution", 1, true), "the settings text carries the judge and the spec: " .. text)
  local _, ns2 = boot("PALADIN", "tank", fakeAPI())
  ns2.Settings.apply(ns2.Settings.decode(text), "Rip")
  H.eq(ns2.GearJudge.judge(), "own", "another paladin: the judge applies")
  H.eq(ns2.GearJudge.chosen(), "retribution", "… and the spec")
  local _, ns3 = boot("PRIEST", "healer", fakeAPI())
  ns3.Settings.apply(ns3.Settings.decode(text), "Rip")
  H.eq(ns3.Core.cdb.gearSpec, nil, "a priest ignores a paladin spec (keeps its own)")
  H.eq(ns3.GearJudge.judge(), "own", "… but takes the judge")
end

-- ------------------------------------------------------------------ combat, Shift
do
  local F = fakeAPI()
  local W = boot("PALADIN", "healer", F)
  W.inv[5] = item(W, 700, "Old Chest", "INVTYPE_CHEST")
  local c = item(W, 701, "Combat Chest", "INVTYPE_CHEST"); F.gains[c] = 0.2
  W.combat = true
  arrive(W, 1, c)
  H.eq(#W.equipped, 0, "in combat: waits")
  W.combat = false; W.fire("PLAYER_REGEN_ENABLED")
  H.eq(W.equipped[1] and W.equipped[1][1], c, "after the fight: equipped")
  local s = item(W, 702, "Shift Gloves", "INVTYPE_HAND"); W.inv[10] = item(W, 703, "Old Gloves", "INVTYPE_HAND"); F.gains[s] = 0.2
  W.env.IsShiftKeyDown = function() return true end
  W.equipped = {}; arrive(W, 2, s)
  H.eq(#W.equipped, 0, "Shift held: skipped")
  W.env.IsShiftKeyDown = function() return false end
end

-- ------------------------------------------------------------------ diag
do
  local F = fakeAPI()
  local W, ns = boot("PALADIN", "tank", F)
  W.inv[5] = item(W, 800, "Old Chest", "INVTYPE_CHEST")
  local c = item(W, 801, "Diag Chest", "INVTYPE_CHEST"); F.gains[c] = 0.3
  arrive(W, 1, c)
  local d = ns.GearJudge.diag()
  H.eq(d.api, 4, "diag: API version")
  H.eq(d.main, "holy", "diag: FLB's main spec")
  H.eq(d.chosen, "protection", "diag: chosen spec")
  H.eq(d.kind, "noline", "diag: the mismatch")
  H.ok(d.decisions[1] and d.decisions[1].item == "Diag Chest" and d.decisions[1].gain == 0.3 and d.decisions[1].result == "ask", "diag: the last decision")
end

os.exit(H.report("gear-flb") and 0 or 1)
