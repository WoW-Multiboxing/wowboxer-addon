--[[ WoWBoxer – the loot panel (display only; LootWatch.lua): on the leader, one short line per squad member that still has
  loot on a corpse. Hidden when nobody has. Movable (place saved, kept on screen). Text only: it has no buttons, and a
  click on it does nothing for any character. ]]
local _, ns = ...
local W = ns.Widgets
local LP = {}
ns.LootPanel = LP

LP.MAX_W = 260
LP.ROW_H = 15
LP.SAMPLE_SECS = 20
LP.DEFAULT = { "TOP", "TOP", 0, -130 }
LP.MARK = { [2] = "|cffffd100[quest item]|r ", [1] = "|cffffd100[quest?]|r ", [0] = "", [3] = "" }

local function settings() return ns.Core.db and ns.Core.db.settings or {} end
local function place(f)
  local p = settings().lootPos
  f:ClearAllPoints()
  if type(p) == "table" and type(p[1]) == "string" then f:SetPoint(p[1], UIParent, p[2], tonumber(p[3]) or 0, tonumber(p[4]) or 0)
  else f:SetPoint(LP.DEFAULT[1], UIParent, LP.DEFAULT[2], LP.DEFAULT[3], LP.DEFAULT[4]) end
end

function LP.Build()
  if LP.frame then return LP.frame end
  local f = W.box(UIParent, 0.07, 0.055, 0.035, 0.85)
  f:SetSize(120, LP.ROW_H + 8)
  f:SetFrameStrata("LOW") -- below the action bars, like the team panel
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    if point then settings().lootPos = { point, rel or point, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) } end
  end)
  W.tooltip(f, function(GT)
    GT:AddLine("Loot waiting", 1, 0.82, 0)
    for _, r in ipairs(LP.shown or {}) do
      for _, e in ipairs(r.list) do GT:AddLine(r.m.name .. ": " .. LP.entry(e), 1, 1, 1) end
    end
    GT:AddLine("[quest item]: seen in the loot window and left there. [quest?]: this mob can drop an item for that character's quest.", 0.7, 0.7, 0.7, true)
    GT:AddLine("Shows: " .. ns.LootWatch.showWords() .. ". Change it in Setup.", 0.7, 0.7, 0.7, true)
    GT:AddLine("Display only: loot with that character's own keybind. Drag to move; /wbx loot off hides it.", 0.7, 0.7, 0.7, true)
  end)
  f.rows = {}
  place(f)
  f:Hide()
  LP.frame = f
  return f
end

function LP.entry(e) return LP.MARK[e.mark] .. (e.name ~= "" and e.name or "a corpse") .. (e.n > 1 and (" x" .. e.n) or "") end
--- "Rup: loot on [quest item] Defias Pirate +2" (+2 = more corpses than the one named).
function LP.text(r)
  local e = r.list[1]
  local more = r.total - e.n
  return W.hex(W.classColor(r.m.cls)) .. r.m.name .. "|r: loot on " .. LP.entry(e) .. (more > 0 and (" +" .. more) or "")
end

function LP.Refresh()
  if not ns.Core.db then return end
  local rows = LP.sample or ns.LootWatch.rows()
  LP.shown = rows
  if #rows == 0 then if LP.frame then LP.frame:Hide() end return end
  local f = LP.Build()
  local w = 60
  for i, r in ipairs(rows) do
    local fs = f.rows[i]
    if not fs then
      fs = W.line(f, "GameFontHighlightSmall")
      fs:SetPoint("TOPLEFT", 7, -4 - (i - 1) * LP.ROW_H)
      f.rows[i] = fs
    end
    local text = LP.text(r)
    fs:SetText(text)
    fs:Show()
    w = math.max(w, W.measure(text, "GameFontHighlightSmall") + 2)
  end
  for i = #rows + 1, #f.rows do f.rows[i]:Hide() end
  w = math.min(LP.MAX_W, math.ceil(w))
  for i = 1, #rows do f.rows[i]:SetWidth(w) end
  f:SetSize(w + 14, #rows * LP.ROW_H + 8)
  f:Show()
end
--- /wbx loot test: an example to drag into place.
function LP.Sample()
  local s, me = ns.Core.me()
  local other = { name = "Rup", cls = "priest" }
  for _, m in ipairs(s and s.members or {}) do if m ~= me then other = m; break end end
  LP.sample = { { m = other, total = 3, quest = 1, list = { { name = "Defias Pirate", n = 1, mark = 2 }, { name = "Defias Miner", n = 2, mark = 0 } } } }
  LP.Refresh()
  local mine = LP.sample
  local T = _G.C_Timer
  if T and T.After then T.After(LP.SAMPLE_SECS, function() if LP.sample == mine then LP.sample = nil; LP.Refresh() end end) end
end
function LP.Reset()
  settings().lootPos = nil
  if LP.frame then place(LP.frame) end
end

return LP
