--[[ WoWBoxer – small team panel (display only): one line per squad character with mana and problems from
  ns.Team ("not following", "other target", "low mana", "bags full", "away", "no signal") and each character's gold
  and free bag slots. Shown while in a group with a squad of 2+
  characters; movable (position saved, kept on screen); /wbx team on|off|reset. It has no buttons that act on other characters. ]]
local _, ns = ...
local W = ns.Widgets
local TF = {}
ns.TeamFrame = TF

local ROW_H = 16
TF.WIDTH = 300
local COLORS = { warn = W.ORANGE, bad = W.RED, muted = W.MUTED }

local function settings() return ns.Core.db and ns.Core.db.settings or {} end

function TF.Build()
  if TF.frame then return TF.frame end
  local f = W.box(UIParent, 0.07, 0.055, 0.035, 0.85)
  f:SetSize(TF.WIDTH, 30)
  -- below the action bars (MEDIUM): where the panel is dragged near a bar, the buttons keep the mouse (bug 12 Nov 2026)
  f:SetFrameStrata("LOW")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    if point then settings().teamPos = { point, rel or point, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) } end
  end)
  TF.place(f)
  -- the window or UI scale changed: pull the box back onto the screen (Contorted, 15 Dec: off screen after a resize)
  pcall(f.RegisterEvent, f, "DISPLAY_SIZE_CHANGED")
  pcall(f.RegisterEvent, f, "UI_SCALE_CHANGED")
  f:SetScript("OnEvent", function()
    if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(0.2, TF.clamp) else TF.clamp() end
  end)
  f.title = W.text(f, "GameFontNormalSmall", nil, W.GOLD)
  f.title:SetPoint("TOPLEFT", 8, -6)
  f.title:SetText("WoWBoxer team")
  W.tooltip(f, function(GT)
    GT:AddLine("WoWBoxer team", 1, 0.82, 0)
    GT:AddLine("What your other clients report: mana, gold and free bag slots, and problems. Display only: it never acts for you. Hover a line for the reason; /wbx team lists them all. Drag to move; /wbx team off hides it.", 1, 1, 1, true)
  end)
  f.rows = {}
  f:Hide()
  TF.frame = f
  return f
end

TF.DEFAULT = { "TOPRIGHT", "TOPRIGHT", -200, -220 }
--- Anchor the box at its saved place (or the default).
function TF.place(f)
  local p = settings().teamPos
  f:ClearAllPoints()
  if type(p) == "table" and type(p[1]) == "string" then f:SetPoint(p[1], UIParent, p[2], tonumber(p[3]) or 0, tonumber(p[4]) or 0)
  else f:SetPoint(TF.DEFAULT[1], UIParent, TF.DEFAULT[2], TF.DEFAULT[3], TF.DEFAULT[4]) end
end
--- Keep the whole box on the screen: when any edge is outside UIParent, move it in and save that place.
--- Returns true when it moved.
function TF.clamp()
  local f = TF.frame
  if not f then return false end
  local l, t = f:GetLeft(), f:GetTop()
  local w, h = f:GetWidth(), f:GetHeight()
  local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
  if not (l and t and w and h and sw and sh) or sw <= 0 or sh <= 0 then return false end
  local nl = math.max(0, math.min(l, sw - w))
  local nt = math.min(sh, math.max(t, h))
  if math.abs(nl - l) < 1 and math.abs(nt - t) < 1 then return false end
  nl, nt = math.floor(nl + 0.5), math.floor(nt + 0.5)
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", nl, nt)
  settings().teamPos = { "TOPLEFT", "BOTTOMLEFT", nl, nt }
  if ns.Core.log then ns.Core.log("info", "team box was off screen; moved back to " .. nl .. ", " .. nt) end
  return true
end
--- /wbx team reset: back to the default place (top right).
function TF.Reset()
  settings().teamPos = nil
  if TF.frame then TF.place(TF.frame) end
  TF.Refresh()
end

local function row(f, i)
  local r = f.rows[i]
  if r then return r end
  r = CreateFrame("Frame", nil, f)
  r:SetSize(TF.WIDTH - 16, ROW_H)
  r:SetPoint("TOPLEFT", 8, -22 - (i - 1) * ROW_H)
  r.name = W.text(r, "GameFontHighlightSmall")
  r.name:SetPoint("LEFT", 0, 0)
  r.name:SetWidth(80)
  if r.name.SetWordWrap then r.name:SetWordWrap(false) end
  r.mana = W.text(r, "GameFontHighlightSmall", nil, W.BLUE, "RIGHT")
  r.mana:SetPoint("LEFT", 80, 0)
  r.mana:SetWidth(34)
  r.bags = W.text(r, "GameFontHighlightSmall", nil, W.TEXT, "RIGHT")
  r.bags:SetPoint("LEFT", 116, 0)
  r.bags:SetWidth(66)
  r.flags = W.text(r, "GameFontHighlightSmall", nil, W.MUTED)
  r.flags:SetPoint("LEFT", 188, 0)
  r.flags:SetWidth(96)
  if r.flags.SetWordWrap then r.flags:SetWordWrap(false) end
  -- the reason behind a flag ("no signal: own squad") in plain words; dragging a row still moves the panel
  W.tooltip(r, function(GT)
    local x = r.data
    if not x then return false end
    GT:AddLine(x.name .. (x.me and " (you)" or ""), 1, 0.82, 0)
    if not x.why or #x.why == 0 then
      GT:AddLine(#x.flags > 0 and "Hover the team panel title for what it shows." or "All fine.", 1, 1, 1, true)
    end
    for _, w in ipairs(x.why or {}) do GT:AddLine(w[2], 1, 1, 1, true) end
  end)
  if r.RegisterForDrag then
    r:RegisterForDrag("LeftButton")
    r:SetScript("OnDragStart", function() f:StartMoving() end)
    r:SetScript("OnDragStop", function() local h = f:GetScript("OnDragStop"); if h then h(f) end end)
  end
  f.rows[i] = r
  return r
end

--- "123g · 8" = gold and free bag slots (empty when unknown).
function TF.bagsText(x)
  if not x then return "" end
  local g = "|cffffd100" .. (x.gold or 0) .. "g|r"
  if (x.free or -1) < 0 then return g end
  return g .. " · " .. x.free
end

function TF.Refresh()
  if ns.Probe then ns.Probe.note("team") end
  local TM = ns.Team
  if not TM or not ns.Core.db then return end
  local show = TM.active() -- one switch: settings.team (TM.enabled); shown only while the squad is grouped
  if not show then if TF.frame then TF.frame:Hide() end return end
  local f = TF.Build()
  local rows = TM.rows()
  for i, x in ipairs(rows) do
    local r = row(f, i)
    r:Show()
    r.data = x
    r.name:SetText((x.stranger and W.hex(W.MUTED) or W.hex(W.classColor(x.cls))) .. x.name .. "|r" .. (x.leader and " |cffffd100*|r" or ""))
    r.mana:SetText(x.st and x.st.mana >= 0 and (x.st.mana .. "%") or "")
    r.bags:SetText(TF.bagsText(x.extra))
    local parts = {}
    for _, fl in ipairs(x.flags) do parts[#parts + 1] = W.hex(COLORS[fl[2]] or W.TEXT) .. fl[1] .. "|r" end
    r.flags:SetText(#parts > 0 and table.concat(parts, ", ") or "|cff8fbf6aok|r")
  end
  for i = #rows + 1, #f.rows do f.rows[i]:Hide() end
  -- only touch the size when it changes, and Show only when hidden: a refresh never re-lays the panel out
  local h = 28 + #rows * ROW_H
  local grew = f.wbxHeight ~= h
  if grew then f.wbxHeight = h; f:SetHeight(h) end
  -- kept on screen when it appears and when it gets taller (a saved place may be off screen after a resize)
  if not f:IsShown() then f:Show(); TF.clamp() elseif grew then TF.clamp() end
end

--- The team status switch (one for sending and the window): on = nil (the default), off = false.
function TF.SetShown(on)
  settings().team = ns.State.offOrNil(on and true or false)
  settings().teamFrame = nil -- the old second switch (before 1.3.0), no longer used
  if not on and TF.frame then TF.frame:Hide() end
  TF.Refresh()
end

return TF
