# Window mark: which character runs in this window

The WoWBoxer window app cannot tell one WoW window from another: same exe, same command line, and SavedVariables reach
the disk only at logout and `/reload`. `WoWBoxer/WindowMark.lua` therefore draws a tiny strip in its own window's top
left corner, and the app reads it from a picture of that window. Design, failure modes and measurements:
`wowboxer-layouts/docs/window-identity.md`. **Change the format only together with the app** (`WindowMark.cs`); both
repos test the same vector (`tests/test_windowmark.lua`).

## The strip
- One row of 38 cells of 2×2 physical pixels (76×2), at the top left of the game's picture. A channel is off (0) or a
  little on (40 of 255), so it looks like a dark speck.
- One plain frame without a parent, strata TOOLTIP, no mouse, no template: nothing protected, no taint, fine in combat,
  still there with the interface hidden (Alt-Z).
- Cells: `0 7 0 4 2 1` (the reader measures its levels), 31 data cells of three bits (red, green, blue), `7`.
- Data, highest bit first: version 4 (=1) · account 32 · character 24 · class 4 · level 7 · squad slot 4 (0 = none, also
  for a solo squad) · CRC-16/CCITT-FALSE over all that · 2 zero bits.
- Character = the lowest 24 bits of FNV-1a (32 bit) over the name as its WTF folder is called: `Ann-Fox` on Forever (name
  and surname), `Ann` elsewhere. Class = the game's class id (1 warrior … 11 druid).

Drawn at login and `/reload`, and again on level up, a squad or settings change, and a new window size.

## `WoWBoxerDB.bridge.window`
```lua
window = {
  id = "89abcdef",   -- this WoW account's random number, made once (8 hex digits)
  chars = { ["a543dc"] = { name = "Ann-Fox", class = "PALADIN", lastSeen = 1766403600 } }, -- hash -> name, at most 60
}
```
In the file from the first logout or `/reload` on. Until then the app finds the account through `bridge.character`/`chars`
and the character folders.

## Off
Setup → **Mark**, or `/wbx window off` (`WoWBoxerDB.settings.windowMark = false`, per WoW account; Copy settings carries it).
`/wbx window` says what the mark holds. Nothing is sent anywhere; the strip holds no name.
