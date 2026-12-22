-- The window mark for the window app (docs/window-mark.md): the code, who it says, when it is redrawn, off.
-- The vector below is also in wowboxer-layouts tests/.../WindowMarkTests.cs: both sides must agree on it.
-- Run: lua tests/test_windowmark.lua
local dir = (arg[0]:match("^(.*)/[^/]+$") or ".")
local H = dofile(dir .. "/harness.lua")
local Mock = dofile(dir .. "/wowmock.lua")

local function boot(opts, saved)
  local W = Mock.new(H, opts)
  if saved then W.env.WoWBoxerDB = saved end
  local ns = H.loadAddon({ env = W.env })
  W.fire("ADDON_LOADED", "WoWBoxer"); W.fire("PLAYER_LOGIN")
  return W, ns
end
local function drawn(ns)
  local out = {}
  for i, t in ipairs(ns.WindowMark.frame.cells) do
    local c = t._color
    out[i] = (c[1] > 0 and 4 or 0) + (c[2] > 0 and 2 or 0) + (c[3] > 0 and 1 or 0)
  end
  return table.concat(out)
end

-- 1. hash, checksum and the shared vector
do
  local _, ns = boot({ name = "Rip", class = "PALADIN", level = 47 })
  local WM = ns.WindowMark
  H.eq(WM.hash(""), 2166136261, "FNV-1a of nothing")
  H.eq(WM.hash("a"), 3826002220, "FNV-1a of a")
  H.eq(WM.hash("foobar"), 3214735720, "FNV-1a of foobar")
  local bits = {}
  for c in ("123456789"):gmatch(".") do for i = 7, 0, -1 do bits[#bits + 1] = math.floor(c:byte() / 2 ^ i) % 2 end end
  H.eq(WM.crc(bits), 0x29B1, "CRC-16/CCITT-FALSE check value")
  local cells = WM.cells({ account = 0x89ABCDEF, char = WM.hash("Ann-Fox") % 16777216, class = 2, level = 47, slot = 1 })
  H.eq(#cells, 38, "38 cells")
  H.eq(table.concat(cells), "07042106115274675751241734113617374407", "the vector shared with the window app")
end

-- 2. Forever: the full two-part name, the class, level and squad slot; the hash has its name in the bridge
do
  local W, ns = boot({ name = "Rip", class = "PALADIN", level = 47, toc = 16001, realm = "And" })
  W.player.realm = "And"
  ns.Core.db.squads = { ns.State.newSquad({ name = "R", members = {
    { name = "Rip", cls = "paladin", role = "tank", leader = true }, { name = "Rup", cls = "priest", role = "healer", unit = "party1" } } }) }
  ns.Core.db.active = ns.Core.db.squads[1].id
  ns.Core.changed()
  local WM, m = ns.WindowMark, ns.WindowMark.shown
  H.ok(m, "a mark is shown")
  H.eq(WM.fullName(), "Rip-And", "name as the WTF folder is called")
  H.eq(m.class, 2, "paladin"); H.eq(m.level, 47, "level"); H.eq(m.slot, 1, "leader = slot 1")
  local w = ns.Core.db.bridge.window
  local e = w.chars[string.format("%06x", m.char)]
  H.ok(e and e.name == "Rip-And" and e.class == "PALADIN", "hash -> name is saved")
  H.ok(w.id:match("^%x%x%x%x%x%x%x%x$"), "account number saved as 8 hex digits")
  H.eq(tonumber(w.id, 16), m.account, "the same number is in the mark")
  H.eq(drawn(ns), table.concat(WM.cells(m)), "the strip shows the code")
  -- 3. level up and squad changes redraw it
  W.fire("PLAYER_LEVEL_UP", 48)
  H.eq(WM.shown.level, 48, "level up")
  H.eq(drawn(ns), table.concat(WM.cells(WM.shown)), "redrawn")
  for _, x in ipairs(ns.Core.db.squads[1].members) do x.leader = (x.name == "Rup") end
  ns.Core.changed()
  H.eq(WM.shown.slot, 2, "no longer the leader: slot 2")
  -- 4. the account number survives a /reload and another character of the account
  local db = ns.Core.db
  local W2, ns2 = boot({ name = "Mere", class = "ROGUE", level = 20 }, db)
  H.eq(ns2.WindowMark.shown.account, m.account, "another character, the same account number")
  H.ok(ns2.WindowMark.shown.char ~= m.char, "another character hash")
end

-- 5. frame: no parent, above everything, no mouse, one unit = one pixel; safe in combat
do
  local W, ns = boot({ name = "Rap", class = "WARLOCK", level = 47 })
  W.env.GetPhysicalScreenSize = function() return 928, 696 end
  W.combat = true
  W.fire("DISPLAY_SIZE_CHANGED")
  local f = ns.WindowMark.frame
  H.eq(f._parent, nil, "no parent (Alt-Z does not hide it)")
  H.eq(f:GetFrameStrata(), "TOOLTIP", "strata"); H.eq(f._template, nil, "no secure template")
  H.ok(math.abs(f:GetScale() - 768 / 696) < 1e-9, "scale for this window height")
  H.ok(f:IsShown(), "drawn in combat")
end

-- 6. off, and on again
do
  local _, ns = boot({ name = "Rap", class = "WARLOCK", level = 47 })
  ns.Core.slash("window off")
  H.eq(ns.Core.db.settings.windowMark, false, "off is saved"); H.ok(not ns.WindowMark.frame:IsShown(), "hidden")
  ns.Core.changed()
  H.ok(not ns.WindowMark.frame:IsShown(), "stays hidden")
  ns.Core.slash("window on")
  H.eq(ns.Core.db.settings.windowMark, nil, "on is the default (nothing stored)"); H.ok(ns.WindowMark.frame:IsShown(), "back")
end

-- 7. a secret name: no mark, no error
do
  local W, ns = boot({ name = "Rap", class = "WARLOCK", level = 47, secrets = true })
  W.player.name = "SECRET"
  ns.WindowMark.refresh()
  H.eq(ns.WindowMark.shown, nil, "nothing shown"); H.eq(ns.WindowMark.lastError, nil, "no error")
end
H.report("windowmark")
