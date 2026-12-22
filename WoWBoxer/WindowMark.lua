--[[ WoWBoxer – window mark: tells the window app which character runs in this window (owner, 22 Dec 2026).
  Every WoW window looks the same from outside (same exe, same command line, no open account files), and SavedVariables
  reach the disk only at logout and /reload. So the addon draws a tiny strip in the top left corner of its own window:
  38 cells of 2x2 pixels (76x2), near black. The app reads it from a picture of the window (docs/window-mark.md; the
  app's side: wowboxer-layouts docs/window-identity.md). It holds no name: a random number for this WoW account, a
  hash of the character's name, class, level, squad slot and a checksum.
  One plain frame without a parent: no protected call, nothing secure, no mouse, so it is safe in combat and stays
  when the interface is hidden (Alt-Z). Off: Setup → Window mark, or /wbx window off. ]]
local _, ns = ...
local WM = {}
ns.WindowMark = WM

local floor = math.floor
local function Core() return ns.Core end
local function C() return ns.Compat end

WM.VERSION = 1
WM.CELL = 2 -- physical pixels per cell
WM.ON = 40 / 255 -- a channel that is "on"; off = 0
WM.HEADER = { 0, 7, 0, 4, 2, 1 } -- black, all, black, red, green, blue: the reader measures its levels here
WM.TAIL = 7
WM.CHARS = 60
WM.CLASS = { WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, DEATHKNIGHT = 6, SHAMAN = 7, MAGE = 8,
  WARLOCK = 9, MONK = 10, DRUID = 11, DEMONHUNTER = 12, EVOKER = 13 }

-- ------------------------------------------------------------------ numbers (plain Lua 5.1, no bit library needed)
local function xor(a, b)
  local r, p = 0, 1
  while a > 0 or b > 0 do
    local x, y = a % 2, b % 2
    if x ~= y then r = r + p end
    a, b, p = (a - x) / 2, (b - y) / 2, p * 2
  end
  return r
end

--- FNV-1a, 32 bits, over the bytes of s.
function WM.hash(s)
  local h = 2166136261
  for i = 1, #s do
    local low = h % 256
    h = h - low + xor(low, s:byte(i))
    -- h * 16777619 mod 2^32, in two parts so a double holds it exactly (16777619 = 2^24 + 403)
    h = (h * 403 + (h % 256) * 16777216) % 4294967296
  end
  return h
end

local function put(bits, v, n)
  for i = n - 1, 0, -1 do bits[#bits + 1] = floor(v / 2 ^ i) % 2 end
end

--- CRC-16/CCITT-FALSE over a list of bits.
function WM.crc(bits)
  local crc = 65535
  for i = 1, #bits do
    local top = floor(crc / 32768)
    crc = (crc * 2) % 65536
    if top ~= bits[i] then crc = xor(crc, 4129) end
  end
  return crc
end

--- The cells (0-7: red 4, green 2, blue 1) for {account, char, class, level, slot}.
function WM.cells(m)
  local bits = {}
  put(bits, WM.VERSION, 4)
  put(bits, m.account % 4294967296, 32)
  put(bits, m.char % 16777216, 24)
  put(bits, m.class or 0, 4)
  put(bits, math.max(0, math.min(127, floor(m.level or 0))), 7)
  put(bits, (m.slot and m.slot >= 1 and m.slot <= 15) and m.slot or 0, 4)
  put(bits, WM.crc(bits), 16)
  put(bits, 0, 2)
  local cells = {}
  for _, v in ipairs(WM.HEADER) do cells[#cells + 1] = v end
  for i = 1, #bits, 3 do cells[#cells + 1] = bits[i] * 4 + bits[i + 1] * 2 + bits[i + 2] end
  cells[#cells + 1] = WM.TAIL
  return cells
end

-- ------------------------------------------------------------------ who is this
--- The character's name exactly as its WTF folder is called: "Rip-And" on Forever (UnitName's second value is the
--- surname there), "Rip" elsewhere. nil when the game does not tell it (secret or not there yet).
function WM.fullName()
  local ok, name, second = pcall(UnitName, "player")
  if not ok then return nil end
  name, second = C().safe(name), C().safe(second)
  if type(name) ~= "string" or name == "" then return nil end
  if C().isForever() and type(second) == "string" and second ~= "" then return name .. "-" .. second end
  return name
end

--- This account's random number (made once, kept in WoWBoxerDB.bridge.window; SavedVariables are per WoW account).
function WM.accountId(b)
  local w = type(b.window) == "table" and b.window or {}
  b.window = w
  local id = type(w.id) == "string" and w.id:match("^%x%x%x%x%x%x%x%x$") and tonumber(w.id, 16)
  if not id or id == 0 then
    -- the character's GUID keeps three clients that log in during the same second apart
    local guid = UnitGUID and C().safe(UnitGUID("player")) or ""
    id = WM.hash(table.concat({ tostring(guid), tostring(time and time() or 0), tostring(GetTime and GetTime() or 0),
      tostring(math.random()), tostring({}) }, "|"))
    if id == 0 then id = 1 end
    w.id = string.format("%04x%04x", floor(id / 65536), id % 65536)
  end
  return id
end

--- What the mark says now, or nil. Also keeps hash -> name in the bridge, so the app can turn the hash into a name.
function WM.current()
  local core = Core()
  local db = core and core.db
  local full = db and WM.fullName()
  if not full then return nil end
  if type(db.bridge) ~= "table" then db.bridge = {} end
  local id = WM.accountId(db.bridge)
  local char = WM.hash(full) % 16777216
  local _, cls = UnitClass("player")
  cls = C().safe(cls)
  cls = type(cls) == "string" and cls:upper() or nil
  local level = tonumber(WM.level) or C().playerLevel()
  local slot, size = core.bridgeSlot()
  if size == 1 then slot = nil end -- alone in its own solo squad: no place in a team
  local w = db.bridge.window
  local chars = type(w.chars) == "table" and w.chars or {}
  w.chars = chars
  local key = string.format("%06x", char)
  chars[key] = { name = full, class = cls, lastSeen = time and time() or 0 }
  while true do
    local n, oldest, oldT = 0, nil, nil
    for k, e in pairs(chars) do
      n = n + 1
      local seen = type(e) == "table" and tonumber(e.lastSeen) or 0
      if k ~= key and (not oldT or seen < oldT) then oldest, oldT = k, seen end
    end
    if n <= WM.CHARS or not oldest then break end
    chars[oldest] = nil
  end
  return { account = id, char = char, class = WM.CLASS[cls or ""] or 0, level = level, slot = slot }
end

-- ------------------------------------------------------------------ the strip
function WM.on()
  local db = Core() and Core().db
  return not (db and db.settings and db.settings.windowMark == false)
end

local function build()
  local f = CreateFrame("Frame", nil, nil) -- no parent: Alt-Z and the UI scale do not touch it
  f:SetFrameStrata("TOOLTIP")
  f:SetFrameLevel(9000)
  f:EnableMouse(false)
  f.cells = {}
  WM.frame = f
  return f
end

--- Draw (or hide) the mark for what is true now. Safe any time, in combat too.
function WM.update()
  local f = WM.frame
  local m = WM.on() and WM.current() or nil
  if not m then
    if f then f:Hide() end
    WM.shown = nil
    return nil
  end
  f = f or build()
  local ph
  if _G.GetPhysicalScreenSize then local ok, _, h = pcall(_G.GetPhysicalScreenSize); ph = ok and tonumber(h) or nil end
  if ph and ph > 0 then f:SetScale(768 / ph) end -- one unit = one physical pixel
  local cells = WM.cells(m)
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", 0, 0)
  f:SetSize(#cells * WM.CELL, WM.CELL)
  for i, v in ipairs(cells) do
    local t = f.cells[i]
    if not t then
      t = f:CreateTexture(nil, "OVERLAY")
      if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
      if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
      t:SetSize(WM.CELL, WM.CELL)
      t:SetPoint("TOPLEFT", f, "TOPLEFT", (i - 1) * WM.CELL, 0)
      f.cells[i] = t
    end
    t:SetColorTexture(floor(v / 4) * WM.ON, floor(v / 2) % 2 * WM.ON, v % 2 * WM.ON, 1)
  end
  f:Show()
  WM.shown = m
  return m
end

--- Something changed (squad, level, window size): draw it again, never an error in the caller's way.
function WM.refresh(level)
  if level then WM.level = level end
  local ok, err = pcall(WM.update)
  if not ok and WM.lastError ~= tostring(err) then
    WM.lastError = tostring(err)
    Core().log("error", "window mark: " .. WM.lastError)
  end
end

--- The window got another size: at once, and again when it has settled.
function WM.resized()
  WM.refresh()
  if C_Timer and C_Timer.After then C_Timer.After(1, function() WM.refresh() end) end
end

function WM.set(on)
  if on then Core().db.settings.windowMark = nil else Core().db.settings.windowMark = false end
  Core().log("info", "window mark " .. (on and "on" or "off"))
  WM.refresh()
end

WM.SHORT = "Window mark"
WM.TIP = "A strip of tiny, almost black dots in the top left corner of the game window. The WoWBoxer window app reads it to know which character runs in which window. It holds no names and sends nothing. Off: the app cannot tell your windows apart by itself."

--- One line for /wbx window.
function WM.summary()
  if not WM.on() then return "Window mark: off (/wbx window on)" end
  local m = WM.shown
  if not m then return "Window mark: on, but not drawn yet" .. (WM.lastError and (" (" .. WM.lastError .. ")") or "") end
  return string.format("Window mark: on – account %s, character %06x, level %d, squad slot %s (/wbx window off)",
    Core().db.bridge.window.id, m.char, m.level or 0, tostring(m.slot or "none"))
end

return WM
