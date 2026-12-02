-- Save and Cancel (owner, 2 Dec 2026): a change on a settings page, or a quick toggle on a macro card, is a draft until
-- Save. Save keeps it (macros it changes are edited out of combat, same macro / button / key), shows Saved and offers
-- to copy; Cancel puts back exactly what was saved; leaving the page, closing the window or switching character asks;
-- an unsaved draft is never written at logout. Buttons that act at once are never undone by Cancel.
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function boot(opts)
  local W = Mock.new(H, { name = opts.name or "Rup", class = "PRIEST", race = "Scourge", level = 20,
    party = { party1 = "Belli", party2 = "Rap" },
    partyInfo = { party1 = { class = "WARRIOR", race = "Orc", level = 20, leader = true }, party2 = { class = "MAGE", race = "Scourge", level = 20 } } })
  if opts.db then W.env.WoWBoxerDB, W.env.WoWBoxerCharDB = opts.db, opts.cdb end
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  for _, s in ipairs(ns.Data.spells.priest) do if s.level <= 20 and s.gate ~= "talent" then W.known[s.name] = true end end
  if not opts.db then
    local s = ns.State.newSquad({ id = "sB", name = "Belli", members = {
      { id = "mBelli", name = "Belli", cls = "warrior", race = "orc", role = "tank", leader = true },
      { id = "mRup", name = "Rup", cls = "priest", race = "undead", role = "healer", unit = "party1" },
      { id = "mRap", name = "Rap", cls = "mage", race = "undead", role = "ranged", unit = "party1" } } })
    ns.Core.db.squads = { s }; ns.Core.db.active = s.id
    ns.Core.cdb.guide = "done"
  end
  return W, ns
end
local function popup(ns) return ns.UI.popup and ns.UI.popup:IsShown() and ns.UI.popup or nil end
local function popupButton(ns, label)
  local o = popup(ns)
  for _, b in ipairs(o and o.btns or {}) do if b:IsShown() and b:GetText() == label then return b end end
end
local function errors(ns)
  local n = {}
  for _, e in ipairs(ns.Core.db.log) do if e.l == "error" then n[#n + 1] = e.m end end
  return table.concat(n, " | ")
end

-- ------------------------------------------------------------------ Setup: draft, Cancel, Save
do
  local W, ns = boot({})
  local UI, Core, D = ns.UI, ns.Core, ns.Draft
  UI.Open("setup")
  local p, ft = UI.panels.setup, UI.footer
  H.ok(ft.save:IsShown() and ft.cancel:IsShown(), "Setup: Cancel and Save at the bottom right")
  H.ok(not ft.save:IsEnabled() and not ft.cancel:IsEnabled(), "nothing changed: both greyed out")
  H.eq(ft.save:GetText(), "Save", "Save")
  H.eq(ft.cancel:GetText(), "Cancel", "Cancel")
  local was = Core.cdb.askReplace
  p.replace:Click()
  H.eq(Core.cdb.askReplace, false, "the tick shows at once")
  H.ok(ft.save:IsEnabled() and ft.cancel:IsEnabled(), "a change: Save and Cancel")
  H.eq(ft.state:GetText(), "1 unsaved change", "the footer says so")
  ft.cancel:Click()
  H.eq(Core.cdb.askReplace, was, "Cancel: back as it was saved")
  H.ok(not D.dirty() and not ft.save:IsEnabled(), "Cancel: nothing unsaved")
  -- the same tick twice is no change
  p.replace:Click(); p.replace:Click()
  H.eq(D.dirty(), false, "ticked and unticked again: nothing unsaved")
  -- Save: kept, Saved, then the offer to copy to the squad
  ns.Sync.queue = {}
  p.replace:Click()
  ft.save:Click()
  H.eq(Core.cdb.askReplace, false, "Save: kept")
  H.eq(UI.savedText:GetText(), "Saved", "Save: Saved")
  local offered = false
  for _, x in ipairs(ns.Sync.queue or {}) do if x.kind == "push" then offered = true end end
  H.ok(offered, "Save: offers Copy to the squad (Send these settings to your other characters?)")
  ft.cancel:Click()
  H.eq(Core.cdb.askReplace, false, "Cancel after Save changes nothing")

  -- Fit action bars waits for Save (the bars are a write: out of combat, after the click)
  local calls = {}
  local BF = ns.BarFit
  local oldRestore, oldRequest = BF.restore, BF.request
  BF.restore = function(...) calls[#calls + 1] = "restore"; return oldRestore(...) end
  BF.request = function(...) calls[#calls + 1] = "request"; return oldRequest(...) end
  p.barFit:Click()
  H.eq(Core.cdb.barFit, false, "Fit action bars off: shown at once")
  H.eq(#calls, 0, "… but the bars are not touched before Save")
  ft.cancel:Click()
  H.eq(Core.cdb.barFit, nil, "Cancel: on again, bars never touched")
  H.eq(#calls, 0, "Cancel: still nothing done to the bars")
  W.combat = true
  p.barFit:Click(); ft.save:Click()
  H.eq(#calls, 0, "Save in combat: the bars wait")
  W.combat = false; W.fire("PLAYER_REGEN_ENABLED")
  H.eq(calls[1], "restore", "after the fight: the bars are put back")
  BF.restore, BF.request = oldRestore, oldRequest

  -- leaving the page asks: Keep editing, Discard, Save
  p.anim:Click()
  UI.Select("keys")
  H.ok(popup(ns) and popup(ns).text:GetText():find("unsaved", 1, true), "leaving with a change asks")
  H.eq(UI.current, "setup", "… and stays until answered")
  popupButton(ns, "Keep editing"):Click()
  H.eq(UI.current, "setup", "Keep editing: still on Setup, still changed")
  H.ok(D.dirty(), "the change is still there")
  UI.Select("keys")
  popupButton(ns, "Discard"):Click()
  H.eq(UI.current, "keys", "Discard: goes on")
  H.eq(Core.db.settings.animations, nil, "Discard: the change is gone")
  UI.Select("setup")
  p.anim:Click()
  UI.Select("squad")
  popupButton(ns, "Save"):Click()
  H.eq(UI.current, "squad", "Save: goes on")
  H.eq(Core.db.settings.animations, false, "Save: the change is kept")

  -- closing the window asks too; Keep editing opens it again
  UI.Select("setup")
  p.anim:Click()
  UI.frame:Hide()
  H.ok(popup(ns) ~= nil, "closing with a change asks")
  popupButton(ns, "Keep editing"):Click()
  H.ok(UI.frame:IsShown(), "Keep editing: the window is open again")
  UI.frame:Hide()
  popupButton(ns, "Discard"):Click()
  H.ok(not UI.frame:IsShown() and Core.db.settings.animations == false, "Discard: closed, the saved value back")
  H.eq(errors(ns), "", "Setup: no errors")
end

-- ------------------------------------------------------------------ a macro card's wand icon, then Save / Cancel
do
  local W, ns = boot({})
  local UI, Core, D = ns.UI, ns.Core, ns.Draft
  Core.sync({})
  for _ = 1, 3 do W.flush() end
  UI.Open("keys")
  local p = UI.panels.keys
  local card, icon
  for _, b in ipairs(p.cells) do
    if b:IsShown() and b.cell and b.cell.name and b.lineBtns then
      for _, lb in ipairs(b.lineBtns) do if lb:IsShown() and lb.key == "wand" and lb.on and not icon then card, icon = b, lb end end
    end
  end
  if H.ok(icon ~= nil, "a My macros card with the wand icon") then
    local name = card.cell.name
    local before
    for _, m in ipairs(W.char) do if m.name == name then before = m end end
    H.ok(before and before.body:find("!Shoot", 1, true), "the macro has the wand line: " .. tostring(before and before.body))
    W.calls = {}
    icon:Click()
    H.eq(Core.cdb.keyLines and Core.cdb.keyLines[name] and Core.cdb.keyLines[name].wand, false, "the click turns the wand off (draft)")
    H.ok(icon.changed and icon.mark:IsShown(), "the icon is marked as changed")
    H.ok(UI.footer.save:IsShown() and UI.footer.save:IsEnabled(), "My macros shows Save while something is unsaved")
    H.eq(W.calls.EditMacro, nil, "no macro written before Save")
    UI.footer.cancel:Click()
    H.eq(Core.cdb.keyLines, nil, "Cancel: the wand is back (nothing kept)")
    H.ok(not icon.mark:IsShown(), "Cancel: no mark")
    H.ok(not UI.footer.save:IsShown(), "nothing unsaved: My macros has no footer buttons")
    icon:Click()
    UI.footer.save:Click()
    local after
    for _, m in ipairs(W.char) do if m.name == name then after = m end end
    H.ok(after == before, "Save: the same macro (same button, same keybind)")
    H.ok(not after.body:find("Shoot", 1, true), "Save: the macro is updated without the wand: " .. after.body)
    H.eq(W.calls.CreateMacro, nil, "Save: no macro created")
    H.eq(W.calls.DeleteMacro, nil, "Save: no macro deleted")
    H.eq(Core.cdb.keyLines[name].wand, false, "Save: the choice is kept")
    H.ok(not icon.mark:IsShown(), "Save: no mark")

    -- the Macro editor's own Save is kept by Cancel (it is not part of the draft)
    UI.Select("squad") -- nothing unsaved: no question
    H.ok(not (popup(ns) and popup(ns).text:GetText():find("unsaved", 1, true)), "nothing unsaved: no question when leaving")
    H.eq(UI.current, "squad", "… it just goes")
    UI.Select("keys")
    icon:Click() -- wand on again: a draft
    Core.setKeyLine(name, "wand", false); D.forgetKey(name) -- what the editor's Save does
    UI.footer.cancel:Click()
    H.eq(Core.cdb.keyLines[name].wand, false, "Cancel never undoes the Macro editor's Save")
  end
  H.eq(errors(ns), "", "cards: no errors")
end

-- ------------------------------------------------------------------ Squad member settings, Talents, Automation
do
  local W, ns = boot({})
  local UI, Core, D = ns.UI, ns.Core, ns.Draft
  UI.Open("squad")
  local f = UI.panels.squad.frames.main
  -- open Rap's settings (a mage: the wand switch)
  local rap
  for _, r in ipairs(f.pool.rows) do if r.m and r.m.name == "Rap" then rap = r end end
  rap:Click()
  local e = f.editor
  local wand
  for _, c in ipairs(e.lineChecks) do if c:IsShown() and c.def and c.def.key == "wand" then wand = c end end
  if H.ok(wand ~= nil, "Squad: Rap's Wand switch") then
    wand:Click()
    local m = ns.State.member(Core.me(), "mRap")
    H.eq(m.lines and m.lines.wand, false, "Rap's wand off (draft)")
    -- switching character asks
    local belli
    for _, r in ipairs(f.pool.rows) do if r.m and r.m.name == "Belli" then belli = r end end
    belli:Click()
    H.ok(popup(ns) and popup(ns).text:GetText():find("switch character", 1, true), "switching character with a change asks")
    popupButton(ns, "Discard"):Click()
    H.eq(m.lines, nil, "Discard: Rap's wand on again")
    H.eq(ns.SquadPages.editing, "mBelli", "… and Belli's settings are open")
  end
  -- Talents: the guide is a choice; Cancel puts guide and build back
  UI.Select("talents")
  local _, me = Core.me()
  local guide0 = me.guide
  local tp = UI.panels.talents
  local other
  for _, v in ipairs(tp.guide.opts.values()) do if v[1] ~= guide0 and ns.Kit.guide(me.cls, v[1]) then other = v[1] end end
  if H.ok(other ~= nil, "Talents: another guide to choose") then
    tp.guide.select(other)
    H.eq(me.guide, other, "the guide changes at once (draft)")
    UI.footer.cancel:Click()
    H.eq(me.guide, guide0, "Cancel: the saved guide is back")
  end
  -- Automation: an option and Accept from
  UI.Select("automation")
  local ap = UI.panels.automation
  local from0 = ns.Auto.acceptFrom()
  ap.from.select("friends")
  H.eq(ns.Auto.acceptFrom(), "friends", "Accept from changes at once (draft)")
  H.ok(UI.footer.save:IsShown() and UI.footer.save:IsEnabled(), "Automation: Save")
  UI.footer.cancel:Click()
  H.eq(ns.Auto.acceptFrom(), from0, "Cancel: Accept from as it was")
  H.eq(errors(ns), "", "pages: no errors")
end

-- ------------------------------------------------------------------ actions are not undone; Import and logout
do
  local W, ns = boot({})
  local UI, Core, D = ns.UI, ns.Core, ns.Draft
  UI.Open("setup")
  local p = UI.panels.setup
  p.anim:Click() -- a draft
  Core.sync({}) -- Place all (a button that acts at once)
  for _ = 1, 3 do W.flush() end
  local placed = 0
  for _ in pairs(W.actions) do placed = placed + 1 end
  UI.footer.cancel:Click()
  local still = 0
  for _ in pairs(W.actions) do still = still + 1 end
  H.ok(placed > 0 and still == placed, "Cancel never takes placed macros off the bars")
  H.eq(Core.db.settings.animations, nil, "… only the draft")

  -- Import with an unsaved change: the change is saved quietly first, then the import
  p.anim:Click()
  local WL, nsL = boot({ name = "Belli" })
  Core.applyImport(Core.importString(nsL.Core.exportString()))
  H.eq(D.dirty(), false, "Import: nothing left unsaved")
  H.eq(Core.db.settings.animations, false, "Import: the change was kept")

  -- logout with unsaved changes: SavedVariables get the saved values; the next login says so
  p.replace:Click()
  H.eq(Core.cdb.askReplace, false, "a draft before logout")
  W.fire("PLAYER_LOGOUT")
  H.ok(W.env.WoWBoxerCharDB.askReplace ~= false, "logout: the unsaved change is not written")
  H.eq(W.env.WoWBoxerCharDB.draftLost, 1, "logout: noted for the next login")
  local W2, ns2 = boot({ db = W.env.WoWBoxerDB, cdb = W.env.WoWBoxerCharDB })
  H.ok(W2.chatHas("unsaved change was not kept"), "next login: one line about it")
  H.eq(ns2.Core.cdb.draftLost, nil, "… only once")
  H.eq(errors(ns), "", "actions: no errors")
end

H.report("draft")
