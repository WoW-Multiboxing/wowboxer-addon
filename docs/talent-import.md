# Talents: import a Wowhead link, save as a build (the owner, 29 Oct 2026, 22:02)

Goal: on the Talents tab you click **Import**, paste a Wowhead WoW Forever talent-calculator link, see what it contains,
and click **Save as** with a name. The build then shows in the Guide list like a guide, with every point and its
level, so the existing "next point" and "plan ahead" views work with it.

Example: `https://www.wowhead.com/forever/talent-calc/druid/v2410222-4_t0/0abaaaDEF1aaaa` gives this:

- Druid, **11/4/0**, 15 points, exact click order.
- Level 10 Improved Wrath, 11 Genesis, 12–14 Improved Wrath, 15–16 Improved Moonfire, 17–18 Nature's Majesty,
  19–20 Nature's Reach, 21–24 Ferocity.

## 1. The link format (worked out from Wowhead's own calculator script, 29 Oct)

`…/forever/talent-calc/<class>/<points>[/<order>]`

- **`<points>`**:
  - Starts with the hash version `v2` (stripped exactly; another `v…` = "newer format, update WoWBoxer").
  - Then one digit per talent, in Wowhead's order: row, then column. Trees are separated by `-`; trailing zeros are left
    out. `410222-4` = Balance 4,1,0,2,2,2 and Feral 4.
  - Then `_` options: `t0`–`t5` = the Forever "Talented" rank, `l<level>` = player level, `r<race>` = race. Use
    `t`; ignore the rest.
- **`<order>`** (optional; only there when the author turned on talent order):
  - `0`/`1`/`2` switches tree.
  - A lowercase token from `abcdefghjkmnpqrstvwzxyilou468-~!` = +1 rank of the talent at that position.
  - The same position as an uppercase token from `ABCDEFGHJKMNPQRSTVWZXYILOU579_^.` = all remaining ranks at once.
- **No order in the link:** build the order from the points with rows first, as the companion does for
  "final-derived" guides. The preview says "order by WoWBoxer".
- **Matching is by talent name**, using Wowhead's order of names per tree. Wowhead and WoWBoxer's data place a few
  talents differently, so position alone would pick the wrong talent.

## 2. Ready-made, checked

- `docs/patches/wowhead_import.js`: the reference decoder (about 80 lines; port it to Lua as-is).
  `node docs/patches/wowhead_import.js <link>` prints the build level by level.
- `docs/patches/wowhead-forever-trees.json`: Wowhead's talent name order per class and tree (names and max ranks
  only, 17 KB), made from Wowhead's Forever calculator data (hash version v2).
  - Generate `WoWBoxer/Data/WowheadOrder.lua` from it in `tools/build_data.js`, with `--check` as for the other data.
  - Move the JSON to `vendor/wowhead/forever-trees.json`, read-only like `vendor/companion/`.
- `docs/patches/wowhead_import.test.js`:
  - **121 pass, 0 fail.** Every companion guide is written as a Wowhead link (with and without max-rank tokens) and
    reads back to exactly the same order; bad links give the right error; the example decodes as above.
  - 10 skipped: Mage guides with a talent that exists only in WoWBoxer's data (see §5).

## 3. UI (Talents tab)

- **Import** button next to the Guide dropdown. It opens a small window:
  - **Paste box:** "Paste a Wowhead talent link (WoW Forever)". Ctrl+V; the preview updates as you type.
  - **Preview:** class icon + "Druid · 11/4/0 · 15 points · exact click order (levels 10–24)" + any warnings in orange.
    Examples: "Incineration: 5 points on Wowhead, max 3 here", "order by WoWBoxer".
  - **Name** box, pre-filled with "Wowhead 11/4/0".
  - **Save as:** saves the build. **Save and use:** saves it and picks it for this character.
- **Class rules:**
  - A link for another class still saves under that class, and the window says "Saved for Druid – pick it on a Druid".
  - Use is only offered for the right class.
- **Talented rank:** if the link's `t` differs from this character's Talented rank, show one info line only. Never
  change the character's Talented rank automatically.
- **Guide dropdown:** a "My builds" group at the top, marked "(yours)", then the guides as today. The Source tooltip
  shows "Imported from Wowhead" + the link + the date.
- **Rename / Delete** on your own builds (right-click the entry or small buttons under the dropdown). Delete asks Yes/No.
- **Nice to have:** **Copy Wowhead link** on any guide or build (the encoder in the test file), shown in the existing
  CopyBox, so you can open it on Wowhead.

## 4. Data and rules

- Store builds account-wide in `WoWBoxerDB.builds[cls]`: a list of `{id = "u<n>", name, kind = "exact-order" |
  "final-derived", order = {talent keys}, talented, link, saved = date}`.
  - They behave like guides: `Kit.guidesOf(cls)` returns your builds first, then the data guides.
  - `m.guide = "u<n>"` works everywhere a guide id works today.
  - A deleted build falls back to `K.defaultGuideFor`.
- **Hard rule 2:** the link is data only. Parse it with string functions; never `loadstring`/`RunScript`.
- **Limits:**
  - Link ≤ 300 characters, ≤ 51 points, max ranks clamped to WoWBoxer's tree.
  - The order is checked with `E.validateOrder`; it is repaired with `E.repairOrder` and a warning, and refused if it
    can't be repaired.
- **Writes:** saving only writes WoWBoxer's SavedVariables, never the game's talents. No `LearnTalent`: the player still
  spends points in the game's talent window, as the Talents tab already says.
- **Squad share string:** include the member's own build (order + name) when the member uses one, so it travels with the
  squad. Keep the data only (no link text needed), and keep it under the share-string size limit.

## 5. Data finding for workstream A

Wowhead's Forever trees and WoWBoxer's data (Zephras + The Forever Era) agree on **25 of 27 trees**. They disagree on:

- **Mage Arcane:** WoWBoxer has an extra **Arcane Focus** that Wowhead does not have, and the rows are in a different
  order.
- **Mage Fire:** Improved Fire Blast is placed differently; **Incineration** is 5 ranks on Wowhead vs 3 here;
  **Critical Mass** is 3 on Wowhead vs 5 here.

Re-check both trees on the launch client ([AFKLAR]) and correct the data. Add a note in row A.

**Settled 11 Nov 2026:** the live client (build 1.60.1.70888) and Wowhead agree on every tree; the data now comes from
the client (`docs/forever-talent-diff.md`).

## 6. Tests

- Port the round-trip test to `tests/` in Lua: all guides, the example link, bad links, a class mismatch, a link
  without order, a rank clamp, more than 51 points, and the newer-version error.
- UI test: Import → preview → Save as → the build shows under "My builds" → Use → the Talents tab shows its next point.

## 7. After WoW Forever's live trees (11 Nov 2026)

- Wowhead's Forever calculator now writes links with the hash version **`vkndmh`** (the live trees, row then column).
  `vendor/wowhead/forever-trees.json` has that layout, checked against the client by node ID.
- **Older links** (`v2`, made before the change) still read: Wowhead keeps two older layouts for `v2`, and WoWBoxer
  does what Wowhead does. It takes the first layout the digits fit that is also legal, else the first they fit, then
  matches the talents by name. A talent that is gone is left out ("Arcane Focus is not in WoW Forever's live talents –
  left out"), and points that no longer fit a row or prerequisite are dropped with one warning. The preview says
  "Older Wowhead link (v2 …)".
- **The example link** in §0 still decodes: Druid 11/4/0, 15 points, the same click order (Improved Wrath, Genesis,
  Improved Wrath ×3 … Ferocity at 24), with the "older link" line. As a current link it is
  `…/talent-calc/druid/vkndmh410222-4_t0/0abaaaDEF1aaaa`; **Copy Wowhead link** writes that format.
- Era and TBC keep the `v2` format of the classic calculators.
- Tests: `tests/test_wowhead.lua` (round trip over every guide in the new format, the example in both formats, a gone
  talent, points that no longer fit).

## 8. Wowhead `vgakgd` (1 Dec 2026) and newer hash versions

- Wowhead's Forever calculator writes **`vgakgd`** since about 1 Dec 2026 (it changed the Druid Balance tree on its
  side; `docs/forever-talent-diff.md` §8). WoWBoxer writes and reads `vgakgd`; `vkndmh` and `v2` links read with
  Wowhead's older layouts (`Data.wowhead.layouts`), matched by name.
- **A hash version WoWBoxer does not know** (`v` + 4 or more letters) no longer fails at once: the link is read with
  the current trees and kept only when every point is a known talent at no more than its max rank, the click order
  matches the points and the build is legal. The preview then says "Newer Wowhead link (vxxxx): read with
  WoWBoxer's current trees – every talent matched by name and rank". Otherwise: "This link uses a newer Wowhead
  format (vxxxx) that does not fit WoWBoxer's talent trees (reason) – WoWBoxer needs an update". Either way one note
  in `WoWBoxerDB.wowheadSeen` (the last 8: version, link, result) and the log; `tools/read_log.py` prints them.
- **Daily check:** `.github/workflows/wowhead-hash.yml` fetches Wowhead's data, and when `hashVersion` is not the one
  in `vendor/wowhead/forever-trees.json` it runs `tools/wowhead_forever.js --write` + `tools/build_data.js` and opens a
  pull request with the regenerated data and the differences (the client wins); if that fails, an issue.
