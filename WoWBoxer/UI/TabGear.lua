--[[ WoWBoxer – Automation → Auto-equip → Gear… (docs/auto-equip-flb.md): the gear judge (Forever Leveling BiS or
  WoWBoxer's own rules), Spec for gear (this character; Suggested = squad role + talents spent), which Forever
  Leveling BiS line is used, and the wrong-spec warning. A page of Automation (no rail row of its own). ]]
local _, ns = ...
local UI, W = ns.UI, ns.Widgets
local tab = { key = "gear", label = "Gear", icon = "INV_Chest_Chain", hidden = true,
  tip = "How Auto-equip judges gear, and for which spec." }

local function GJ() return ns.GearJudge end

function tab.build(p)
  p.title = W.text(p, "GameFontNormalLarge", 15, W.GOLD)
  p.title:SetPoint("TOPLEFT", 2, -2)
  p.title:SetText("Gear for Auto-equip")
  p.title.wbxCopy = "label"
  p.back = W.button(p, "‹ Automation", 100, 22, function() UI.Select("automation") end, "Back to Automation.")
  p.back:SetPoint("TOPRIGHT", p, "TOPRIGHT", -2, -2)
  p.sub = W.text(p, "GameFontHighlightSmall", nil, W.MUTED)
  p.sub:SetPoint("TOPLEFT", 2, -24)
  p.sub:SetWidth(640)
  p.sub:SetText("Forever Leveling BiS decides when it is installed")
  p.sub.wbxCopy = "hint"

  p.judge = W.dropdown(p, { width = 220,
    values = function()
      local v = {}
      if GJ().flb() then v[#v + 1] = { "flb", "Forever Leveling BiS", "Its gear scores for your spec (recommended)." } end
      v[#v + 1] = { "own", "WoWBoxer's own rules", "Better stats for your spec's role; in doubt it asks." }
      return v
    end,
    get = function() return GJ().judge() end,
    set = function(v) if GJ().setJudge(v) then ns.Core.log("info", "equip: gear judge " .. v) end UI.Refresh() end })
  local jl = W.labelled(p, "Gear judge", p.judge)
  jl:SetPoint("TOPLEFT", 2, -56)
  W.ddTip(p.judge, "Gear judge", "Uses Forever Leveling BiS's gear scores when it is installed (its own spec setting decides what counts), through its public API. Forever Leveling BiS: its upgrade scores decide. WoWBoxer's own rules: clearly better stats for your spec's role.")
  p.judgeLine = W.line(p, "GameFontHighlightSmall", 10, W.MUTED)
  p.judgeLine:SetPoint("TOPLEFT", 2, -96)
  p.judgeLine:SetWidth(640)
  p.judgeLine.wbxCopy = "data"

  p.spec = W.dropdown(p, { width = 220,
    values = function()
      local cls = GJ().me()
      local sugg = GJ().suggested()
      local v = { { "auto", sugg and ("Suggested: " .. GJ().label(cls, sugg)) or "Suggested (set a squad role)", "From your squad role and the talents you spent." } }
      for _, s in ipairs(GJ().SPECS[cls] or {}) do v[#v + 1] = { s[1], s[2], "Gear for " .. s[2] .. " (" .. (GJ().ROLE_WORD[s[3]] or s[3]) .. ")." } end
      return v
    end,
    get = function() return ns.Core.cdb.gearSpec or "auto" end,
    set = function(v) if GJ().setChosen(v) then ns.Core.log("info", "equip: spec for gear " .. v) end UI.Refresh() end })
  local sl = W.labelled(p, "Spec for gear", p.spec)
  sl:SetPoint("TOPLEFT", 2, -124)
  W.ddTip(p.spec, "Spec for gear", "This character's spec for gear. Suggested follows your squad role and the talents you spent; a Protection paladin never gets healer gear.")
  p.specLine = W.line(p, "GameFontHighlightSmall", 10, W.MUTED)
  p.specLine:SetPoint("TOPLEFT", 2, -164)
  p.specLine:SetWidth(640)
  p.specLine.wbxCopy = "data"

  p.warn = W.line(p, "GameFontNormal", 12, { 1, 0.45, 0.2 })
  p.warn:SetPoint("TOPLEFT", 2, -196)
  p.warn:SetWidth(640)
  p.warn.wbxCopy = "data"

  p.credit = W.text(p, "GameFontHighlightSmall", 10, W.MUTED)
  p.credit:SetPoint("BOTTOMLEFT", 2, 6)
  p.credit:SetWidth(660)
  p.credit:SetText("Gear scores: Forever Leveling BiS by Thunder")
  p.credit.wbxCopy = "hint"
end

function tab.refresh(p)
  local gj = GJ()
  p.judge.Refresh(); p.spec.Refresh()
  local A, state = gj.flb()
  if not A then
    p.judgeLine:SetText(state == "old" and "Forever Leveling BiS is too old (API 4 needed) – update it for better picks."
      or "Install Forever Leveling BiS for better picks.")
  elseif gj.judge() == "flb" then
    local line = gj.line()
    local cls = gj.me()
    p.judgeLine:SetText(line and ("Uses your Forever Leveling BiS line " .. line .. " (" .. gj.label(cls, (gj.chosen())) .. ")" ..
      (line == 1 and ", your main spec there." or ".")) or "Forever Leveling BiS has no line for this spec – WoWBoxer only asks.")
  else
    p.judgeLine:SetText("Forever Leveling BiS is installed; WoWBoxer's own rules are used because you picked them.")
  end
  local _, note = gj.suggested()
  local _, picked = gj.chosen()
  p.specLine:SetText(picked and "You picked it. Suggested goes back to your squad role and talents." or (note or "From your squad role and the talents you spent."))
  local w = gj.mismatch()
  p.warn:SetText(w and (w .. " Auto-equip only asks until this matches.") or "")
end

UI.RegisterTab(tab)
