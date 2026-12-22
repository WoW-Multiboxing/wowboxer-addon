--[[ WoWBoxer – the sequence strip on the action bars (docs/squad-overhaul.md §1.2). A macro has one icon, so on every
  visible Blizzard action button that holds a WBX sequence or priority key WoWBoxer draws a thin strip of its steps as
  mini icons along the bottom edge, frames the step that comes next, and puts a small "SEQ"/"PRI" badge in the corner.
  Purely visual: our own frames with textures, anchored to the button. It never changes the button's scripts or
  attributes, never clicks, casts or targets. Anchors change only out of combat; in combat it only updates which step
  is framed (QueryCastSequence / GetMacroSpell, when the client has them) and hides a strip whose button changed page.
  Updates come from events (cast succeeded, target, combat, bar changes), coalesced to one update per THROTTLE seconds.
  Priority and One button keys also get the icon of the spell a press would cast NOW drawn over the button's own icon
  ("Next spell", owner 21 Dec 2026): a bare #showtooltip shows the first line's spell, ready or not. One texture of ours
  right above the icon texture, under the cooldown swipe, the keybind and the charges.
  No Blizzard button visible for the slot (bar addons, hidden bar) = no strip. Setting: Setup > "Sequence strip". ]]
local _, ns = ...
local SS = {}
ns.SeqStrip = SS

SS.THROTTLE = 0.1
SS.MAX = 4
SS.strips = {}   -- button -> strip frame
local G = _G
local SLOTS = {}
for s = 1, 120 do SLOTS[#SLOTS + 1] = s end
for s = 145, 180 do SLOTS[#SLOTS + 1] = s end

function SS.enabled()
  local st = ns.Core.db and ns.Core.db.settings
  return not (st and st.seqStrip == false)
end

--- Setup > "Next spell": the next spell's icon on priority and One button keys (on by default).
function SS.nextOn()
  local st = ns.Core.db and ns.Core.db.settings
  return not (st and st.nextSpell == false)
end

-- ------------------------------------------------------------------ what the bars hold
local function macroNameAt(slot)
  if G.GetActionText then
    local ok, t = pcall(G.GetActionText, slot)
    t = ok and ns.Compat.safe(t) or nil
    if type(t) == "string" and t ~= "" then return t end
  end
  if not G.GetActionInfo then return nil end
  local ok, kind, id = pcall(G.GetActionInfo, slot)
  if not ok or kind ~= "macro" or not id then return nil end
  return (ns.Compat.macroInfo(id))
end

--- The castsequence list of a macro body ("A, B, B"), without conditions; nil for other macros.
function SS.sequenceText(body)
  local rest = (body or ""):match("/castsequence ([^\n]+)")
  if not rest then return nil end
  rest = rest:gsub("^%b[]", ""):gsub("^%s*%b[]", ""):gsub("^%s*%b[]", ""):gsub("^%s*%b[]", ""):gsub("^%s+", "")
  return rest
end

--- The unit this key would act on now: its target line, else its first line's conditions; nil when there is none.
function SS.unitOf(body)
  body = "\n" .. (body or "")
  local own = body:match("\n/target (%[[^\n]*)")
  local first = body:match("\n/cast (%[@[^\n]*)") or body:match("\n/castsequence (%[[^\n]*)") or body:match("\n/cast (%[harm[^\n]*)") or ""
  return ns.Compat.macroUnit((own or "") .. first)
end
--- The first of steps[1..last] that a press would cast now. nil, true = the client does not say for one before it.
local function firstReady(d, last)
  local unit = SS.unitOf(d.body)
  for i = 1, last do
    local s = d.steps[i]
    local untargeted = s.action == "self" or s.action == "aoe-melee" or s.action == "ground" or s.action == "petself"
    local ok, left = ns.Compat.spellReady(s, not untargeted and unit or nil)
    if ok == nil then return nil, true end
    if ok then return i end
    if left and (SS.soonest == nil or left < SS.soonest) then SS.soonest = left end
  end
  return nil
end
--- Which step (index into d.steps) comes next, or nil when the client cannot tell.
function SS.nextStep(d)
  if not (d and d.steps) then return nil end
  if d.seq and d.seq.base == "sequence" then
    local text = SS.sequenceText(d.body)
    if text and G.QueryCastSequence then
      local ok, index = pcall(G.QueryCastSequence, text)
      index = ok and tonumber(ns.Compat.safe(index)) or nil
      if index and index >= 1 and index <= #d.steps then return index end
    end
    return nil
  end
  -- priority: the first line that casts now (GetMacroSpell only knows the first line whose conditions match)
  if d.seq and d.seq.base == "onebutton" then
    local n = d.seq.ready or 0
    local i, unknown = firstReady(d, n)
    if i or unknown then return i end
    if #d.steps == n then return nil end
    local text = SS.sequenceText(d.body)
    if not text then return n + 1 end -- a rotation of one spell is a plain /cast line
    if not G.QueryCastSequence then return nil end
    local ok, index = pcall(G.QueryCastSequence, text)
    index = ok and tonumber(ns.Compat.safe(index)) or nil
    return index and index >= 1 and n + index <= #d.steps and n + index or nil
  end
  return (firstReady(d, #d.steps))
end

-- ------------------------------------------------------------------ the next spell over the button's icon
local function iconOf(btn)
  local n = btn.GetName and btn:GetName()
  for _, t in ipairs({ btn.icon or false, btn.Icon or false, n and G[n .. "Icon"] or false }) do if type(t) == "table" then return t end end
  return nil
end
--- Our texture on the button, right above its icon (made out of combat; only textures change after that).
local function overlayFor(btn)
  local icon = iconOf(btn)
  if not (icon and btn.CreateTexture) then return nil end
  local layer, sub = "BACKGROUND", 0
  if icon.GetDrawLayer then local l, s = icon:GetDrawLayer(); layer, sub = l or layer, tonumber(s) or 0 end
  local t = btn:CreateTexture(nil, layer, nil, math.min(7, sub + 1))
  t:SetAllPoints(icon)
  if t.SetTexCoord then t:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  if type(btn.IconMask) == "table" and t.AddMaskTexture then pcall(t.AddMaskTexture, t, btn.IconMask) end
  t:Hide()
  return t
end
local function paintNext(o)
  local t = o.over
  if not t then return end
  local d = o.d
  local s = SS.nextOn() and o.next and d.seq and d.seq.base ~= "sequence" and d.steps[o.next] or nil
  if s then ns.Widgets.setIcon(t, s.icon) end
  t:SetShown(s ~= nil)
  o.overStep = s and o.next or nil
end

-- ------------------------------------------------------------------ one strip
local function newStrip()
  local o = CreateFrame("Frame", nil, UIParent)
  o.bg = o:CreateTexture(nil, "BACKGROUND")
  o.bg:SetColorTexture(0, 0, 0, 0.6)
  o.icons = {}
  for i = 1, SS.MAX do
    local t = o:CreateTexture(nil, "ARTWORK")
    if t.SetTexCoord then t:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    o.icons[i] = t
  end
  o.mark = {}
  for i = 1, 4 do
    local t = o:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(1, 0.82, 0, 1)
    o.mark[i] = t
  end
  o.badgeBg = o:CreateTexture(nil, "OVERLAY")
  o.badgeBg:SetColorTexture(0.32, 0.2, 0.52, 0.9)
  o.badge = o:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  if o.badge.SetFont then local file, _, flags = o.badge:GetFont(); if file then o.badge:SetFont(file, 8, flags) end end
  o.badge:SetTextColor(0.9, 0.8, 1)
  o.badge:SetPoint("TOPLEFT", 2, -2)
  o.badgeBg:SetPoint("TOPLEFT", o.badge, "TOPLEFT", -1, 1)
  o.badgeBg:SetPoint("BOTTOMRIGHT", o.badge, "BOTTOMRIGHT", 1, -1)
  return o
end

--- Lay the strip out on its button (out of combat only: anchors).
local function place(o, btn)
  o:ClearAllPoints()
  o:SetAllPoints(btn)
  if o.SetFrameStrata and btn.GetFrameStrata then o:SetFrameStrata(btn:GetFrameStrata() or "MEDIUM") end
  if o.SetFrameLevel and btn.GetFrameLevel then o:SetFrameLevel((btn:GetFrameLevel() or 1) + 6) end
  local w = btn:GetWidth() or 36
  local size = math.max(6, math.floor((w - 4) / SS.MAX) - 1)
  o.size = size
  o.bg:ClearAllPoints()
  o.bg:SetPoint("BOTTOMLEFT", 1, 1)
  o.bg:SetPoint("BOTTOMRIGHT", -1, 1)
  o.bg:SetHeight(size + 2)
  for i, t in ipairs(o.icons) do
    t:ClearAllPoints()
    t:SetSize(size, size)
    t:SetPoint("BOTTOMLEFT", 2 + (i - 1) * (size + 1), 2)
  end
end

--- Pictures + the frame around the next step (safe in combat: textures only).
local function paint(o)
  local d = o.d
  local steps = d.steps or {}
  local nxt = SS.nextStep(d)
  local first = (nxt and nxt > SS.MAX) and (nxt - SS.MAX + 1) or 1
  for i, t in ipairs(o.icons) do
    local s = steps[first + i - 1]
    if s then ns.Widgets.setIcon(t, s.icon); t:Show() else t:Hide() end
  end
  local at = nxt and (nxt - first + 1) or nil
  o.next = nxt
  paintNext(o)
  o:SetAlpha(SS.enabled() and 1 or 0) -- the strip off, the next spell on: only the picture on the icon
  for _, m in ipairs(o.mark) do m:SetShown(at ~= nil) end
  if at then
    local icon = o.icons[at]
    local M = o.mark
    M[1]:ClearAllPoints(); M[1]:SetPoint("BOTTOMLEFT", icon, "TOPLEFT", -1, 0); M[1]:SetPoint("BOTTOMRIGHT", icon, "TOPRIGHT", 1, 0); M[1]:SetHeight(1)
    M[2]:ClearAllPoints(); M[2]:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", -1, 0); M[2]:SetPoint("TOPRIGHT", icon, "BOTTOMRIGHT", 1, 0); M[2]:SetHeight(1)
    M[3]:ClearAllPoints(); M[3]:SetPoint("TOPRIGHT", icon, "TOPLEFT", 0, 1); M[3]:SetPoint("BOTTOMRIGHT", icon, "BOTTOMLEFT", 0, -1); M[3]:SetWidth(1)
    M[4]:ClearAllPoints(); M[4]:SetPoint("TOPLEFT", icon, "TOPRIGHT", 0, 1); M[4]:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 0, -1); M[4]:SetWidth(1)
  end
  o.badge:SetText(d.seq and d.seq.base == "priority" and "PRI" or d.seq and d.seq.base == "onebutton" and "ONE" or "SEQ")
end

-- ------------------------------------------------------------------ update
--- The WBX sequence/priority keys of this character (re-computed only when SS.dirty: macros, spells, level, settings).
SS.dirty, SS.dirtyAt = true, -1
local cache = {}
function SS.markDirty() SS.dirty, SS.dirtyAt = true, ns.Core.ctxGen or 0 end
local function seqKeys()
  if not SS.dirty then return cache end
  SS.dirty = false
  local Core = ns.Core
  -- a plan computed after the change (the window refresh) is reused instead of computing again
  local ctx = ((Core.ctxGen or 0) > SS.dirtyAt and Core.lastCtx) or Core.compute()
  local out = {}
  cache = out
  if not ctx then return out end
  for _, d in ipairs(ctx.desired) do
    if d.seq and d.steps and #d.steps > 1 and d.seq.kind ~= "single" then out[d.name] = d end
  end
  return out
end

local function hide(o) o:Hide(); if o.over then o.over:Hide() end end
function SS.hideAll() for _, o in pairs(SS.strips) do hide(o) end end

--- Full scan: which buttons hold a sequence key now (out of combat: may anchor new strips).
function SS.scan()
  SS.scans = (SS.scans or 0) + 1
  if not (SS.enabled() or SS.nextOn()) then SS.hideAll(); return 0 end
  local keys = seqKeys()
  local used, n = {}, 0
  if next(keys) then
    for _, slot in ipairs(SLOTS) do
      local name = macroNameAt(slot)
      local d = name and keys[ns.Macros.keyName(name)] -- an own macro has the player's name in the game
      if d and d.seq.base == "sequence" and not SS.enabled() then d = nil end -- a sequence has only the strip
      local btn = d and ns.Fly.buttonForSlot(slot)
      if btn and not used[btn] then
        local o = SS.strips[btn]
        if not o and not ns.Compat.inCombat() then o = newStrip(); SS.strips[btn] = o end
        if o then
          if not ns.Compat.inCombat() then
            place(o, btn)
            if not o.over then o.over = overlayFor(btn) end
          end
          o.d, o.slot, o.btn = d, slot, btn
          paint(o)
          o:Show()
          used[btn] = true
          n = n + 1
        end
      end
    end
  end
  for btn, o in pairs(SS.strips) do if not used[btn] then hide(o) end end
  SS.shown = n
  return n
end

--- In combat: keep strips whose button still shows their slot, refresh the next step.
function SS.paintAll()
  for btn, o in pairs(SS.strips) do
    if o:IsShown() then
      if ns.Fly.buttonForSlot(o.slot) ~= btn then hide(o) else paint(o) end
    end
  end
end

function SS.update()
  SS.pending = false
  SS.updates = (SS.updates or 0) + 1
  SS.soonest = nil
  if ns.Compat.inCombat() or not SS.rescan then SS.paintAll() else SS.rescan = false; SS.scan() end
  -- a cooldown that runs out sends no event everywhere: look again then
  local left = SS.soonest
  if left and left < 60 and not SS.wake and G.C_Timer and G.C_Timer.After then
    SS.wake = true
    G.C_Timer.After(math.max(SS.THROTTLE, left - 0.3), function() SS.wake = false; SS.request(true) end)
  end
end

--- Coalesce bursts of events into one update after THROTTLE seconds. light = only which spell is next changed, not
--- what the bars hold.
function SS.request(light)
  if not light then SS.rescan = true end
  if SS.pending then return end
  SS.pending = true
  if G.C_Timer and G.C_Timer.After then G.C_Timer.After(SS.THROTTLE, SS.update) else SS.update() end
end

local LIGHT = { SPELL_UPDATE_COOLDOWN = true, SPELL_UPDATE_USABLE = true, ACTIONBAR_UPDATE_USABLE = true, UPDATE_MOUSEOVER_UNIT = true,
  UNIT_TARGET = true, UNIT_POWER_FREQUENT = true, UNIT_SPELLCAST_SUCCEEDED = true, PLAYER_TARGET_CHANGED = true }
local f = CreateFrame("Frame")
SS.frame = f
function SS.Init()
  for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
    "UPDATE_MACROS", "SPELLS_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "UNIT_SPELLCAST_SUCCEEDED",
    "SPELL_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE", "ACTIONBAR_UPDATE_USABLE", "UPDATE_MOUSEOVER_UNIT", "UNIT_TARGET" }) do
    pcall(f.RegisterEvent, f, ev)
  end
  if f.RegisterUnitEvent then pcall(f.RegisterUnitEvent, f, "UNIT_POWER_FREQUENT", "player") else pcall(f.RegisterEvent, f, "UNIT_POWER_FREQUENT") end
  SS.request()
end
f:SetScript("OnEvent", function(_, event, unit)
  if (event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_POWER_FREQUENT") and unit ~= "player" then return end
  if event == "UNIT_TARGET" then -- the target of the leader this character's keys follow
    local _, me = ns.Core.me()
    if not me or me.leader or unit ~= me.unit then return end
  end
  if event == "UPDATE_MACROS" or event == "SPELLS_CHANGED" or event == "PLAYER_LEVEL_UP" then SS.markDirty() end
  SS.request(LIGHT[event])
end)

return SS
