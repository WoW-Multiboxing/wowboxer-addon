--[[ WoWBoxer – Setup → Gathering… (02_Spec/Gather-sharing-plan.md): share, show, world map, spawn points, known spots
  (+ Clear), nearby detection with Apply / Restore, and one status line. A page of Setup (no rail row of its own).
  Settings live in WoWBoxerDB.settings.gather (account-wide); the CVars only change after the Apply click, out of
  combat, with the old values kept for Restore. ]]
local _, ns = ...
local UI, W = ns.UI, ns.Widgets
local tab = { key = "gather", label = "Gathering", icon = "INV_Misc_Flower_02", hidden = true,
  tip = "Herbs and veins your squad finds, on the leader's minimap." }

local function GA() return ns.Gather end

function tab.build(p)
  p.title = W.text(p, "GameFontNormalLarge", 15, W.GOLD)
  p.title:SetPoint("TOPLEFT", 2, -2)
  p.title:SetText("Gathering")
  p.title.wbxCopy = "label"
  p.back = W.button(p, "‹ Setup", 80, 22, function() UI.Select("setup") end, "Back to Setup.")
  p.back:SetPoint("TOPRIGHT", p, "TOPRIGHT", -2, -2)
  p.sub = W.text(p, "GameFontHighlightSmall", nil, W.MUTED)
  p.sub:SetPoint("TOPLEFT", 2, -24)
  p.sub:SetWidth(640)
  p.sub:SetText("Your squad's herbs and veins on your minimap")
  p.sub.wbxCopy = "hint"
  -- one switch for everything recommended; the single options under Custom (owner 30 Nov 2026)
  p.all = W.check(p, "Gather sharing", function(_, v) GA().setAll(v); UI.Refresh() end)
  p.all:SetPoint("TOPLEFT", -2, -50)
  p.allLine = W.line(p, "GameFontHighlightSmall", 10, W.MUTED)
  p.allLine:SetPoint("TOPLEFT", 24, -69)
  p.allLine:SetWidth(520)
  p.allLine:SetText("Everything recommended on this character: share, minimap and world map pins, known spots, spawn points (Questie) and nearby detection.")
  p.allLine.wbxCopy = "data"
  W.tip(p.all, "Gather sharing", "Turns on everything recommended for this character, including nearby detection (game settings change out of combat; unticking puts them back). Tick it on every character in the squad. Custom shows the single options.")
  p.customBtn = W.button(p, "Custom…", 90, 22, function() p.showCustom = not p.showCustom; UI.Refresh() end,
    "Shows or hides the single options.")
  p.customBtn:SetPoint("TOPLEFT", 560, -52)
  p.custom = {}
  local TOP = -100
  p.ticks = {}
  for i, o in ipairs(GA().OPTIONS) do
    local key = o[1]
    local c = W.check(p, o[2], function(_, v) GA().set(key, v); UI.Refresh() end)
    c:SetPoint("TOPLEFT", -2, TOP - (i - 1) * 34)
    c.line = W.line(p, "GameFontHighlightSmall", 10, W.MUTED)
    c.line:SetPoint("TOPLEFT", 24, TOP - (i - 1) * 34 - 19)
    c.line:SetWidth(330)
    c.line:SetText(o[3])
    c.line.wbxCopy = "data"
    W.tip(c, o[2], o[3])
    c.key = key
    p.ticks[#p.ticks + 1] = c
    p.custom[#p.custom + 1] = c; p.custom[#p.custom + 1] = c.line
  end
  local y = TOP - #GA().OPTIONS * 34
  p.clear = W.button(p, "Clear spots", 100, 22, function()
    UI.Popup("Forget every known spot on this account?", {
      { "Clear", function() GA().clearSpots(); UI.Refresh() end, "Removes every saved herb and vein spot." },
      { "Cancel", function() end, "Keeps them." } })
  end, "Forgets every saved herb and vein spot on this WoW account.")
  p.clear:SetPoint("TOPLEFT", 24, y - 4)
  p.custom[#p.custom + 1] = p.clear

  -- nearby detection (the soft-target CVars)
  local X = 380
  p.nearTitle = W.text(p, "GameFontNormal", nil, W.GOLD)
  p.nearTitle:SetPoint("TOPLEFT", X, TOP)
  p.nearTitle:SetText("Nearby detection")
  p.nearLine = W.text(p, "GameFontHighlightSmall", nil, W.MUTED)
  p.nearLine:SetPoint("TOPLEFT", X, TOP - 18)
  p.nearLine:SetWidth(280)
  p.nearLine:SetText("Finds nodes within about 30 yards")
  p.nearLine.wbxCopy = "hint"
  p.apply = W.button(p, "Apply", 80, 22, function() GA().applyCVars() end,
    "Sees herbs and veins within about 30 yards by itself, on every character. It turns on the game's soft interact target, so your Interact keybind also targets nearby objects. Sets SoftTargetInteract 3, SoftTargetInteractArc 2, SoftTargetInteractOnlyInRange 0 and SoftTargetInteractRange at least 30. Out of combat only; Restore puts the old values back.")
  p.apply:SetPoint("TOPLEFT", X, TOP - 80)
  p.restore = W.button(p, "Restore", 80, 22, function() GA().restoreCVars() end, "Puts the game settings back as they were before Apply and turns nearby detection off.")
  p.restore:SetPoint("LEFT", p.apply, "RIGHT", 6, 0)
  p.nearState = W.text(p, "GameFontHighlightSmall", nil, W.TEXT)
  p.nearState:SetPoint("TOPLEFT", X, TOP - 108)
  p.nearState:SetWidth(280)
  p.nearState.wbxCopy = "data"
  for _, f in ipairs({ p.nearTitle, p.nearLine, p.apply, p.restore, p.nearState }) do p.custom[#p.custom + 1] = f end

  p.status = W.text(p, "GameFontHighlightSmall", nil, W.TEXT)
  p.status:SetPoint("BOTTOMLEFT", 2, 6)
  p.status:SetWidth(660)
  p.status.wbxCopy = "data"
  p.credit = W.text(p, "GameFontHighlightSmall", 10, W.MUTED)
  p.credit:SetPoint("BOTTOMLEFT", p.status, "TOPLEFT", 0, 6)
  p.credit:SetWidth(660)
  p.credit:SetText("Parts from PartyGatherRadar (MIT, C. Vandermeulen)")
  p.credit.wbxCopy = "hint"
end

function tab.refresh(p)
  local probe = GA().probe()
  p.all:SetChecked(GA().allOn())
  for _, f in ipairs(p.custom) do f:SetShown(p.showCustom and true or false) end
  W.setLabel(p.customBtn, p.showCustom and "Hide custom" or "Custom…")
  for _, c in ipairs(p.ticks) do
    c:SetChecked(GA().on(c.key))
    if c.key == "spawns" and probe.questie ~= "ready" and probe.questie ~= "building" then
      c.line:SetText("Faint pins where a herb or vein can grow, from QuestieDB – " .. (probe.questie == "absent" and "install Questie to use it." or ("QuestieDB not usable (" .. tostring(probe.questie) .. ").")))
    end
  end
  local db = ns.Core.db
  local nearOn = db and db.settings.gather and db.settings.gather.near
  if not probe.softTarget then
    p.nearState:SetText("Not in this game (no soft interact target).")
    p.apply:SetEnabled(false); p.restore:SetEnabled(false)
  else
    local changes = 0
    for _, c in ipairs(GA().cvarPlan()) do if c.change then changes = changes + 1 end end
    p.nearState:SetText(nearOn and (changes == 0 and "On: the game settings are set." or ("On, but " .. changes .. " game setting(s) changed since – Apply again.")) or "Off.")
    p.apply:SetEnabled(true); p.restore:SetEnabled(nearOn and true or false)
  end
  p.status:SetText(GA().statusLine())
end

UI.RegisterTab(tab)
