# Loot panel – who still has loot on a corpse

Owner, 23 Dec 2026: with random players the group uses Group Loot, and on a follower's screen you do not see that a corpse
still has a quest item for it. The leader gets a tiny panel: `Rup: loot on [quest?] Defias Pirate +2`.

**Display only.** Each follower loots with its own key press (for example Interact with Target). Nothing in
`LootWatch.lua` or `UI/LootPanel.lua` loots, targets, interacts or changes a CVar.

- Setup → *Loot panel*, on by default. `/wbx loot on|off|test|reset` (`test` shows an example for 20 s to drag into place).
- Shown on the leader only, hidden when nobody has loot waiting. The leader's own corpses are not listed.

## How a client knows (Blizzard's API docs: 1.60.1.71619, 1.15.9.71313, 2.5.6.71321)
| Source | Forever | Classic Era / TBC | Used for |
|---|---|---|---|
| `UNIT_LOOT` (unitGUID, hasLoot) | documented, not marked secret | documented | main signal: has loot / has none any more |
| `UNIT_DIED` (unitGUID) | documented, **secret** when unit identity is restricted (inside instances) | documented | second way in |
| `CanLootUnit(guid)` → hasLoot, canLoot | documented; may return nothing | same | asked every 2 s, only while there is a corpse |
| `GetLootSourceInfo`, `GetLootSlotInfo` | used by installed addons, not in the API docs | same | what was left in the loot window |
| Combat log | restricted for addons | open | **not used** |

## Quest marks
The game does not say what a corpse holds before its loot window opens. So there are two marks, never a guess dressed up:
- `[quest item]`: a quest item was seen in the loot window and left there.
- `[quest?]`: the mob drops an item an unfinished quest of that character needs (`Questie.API.GetQuestObjectiveIconForUnit`,
  Questie's public API). The corpse may hold it. Without Questie this mark never shows; the loot line still does.

## Messages (prefix `WBXL`, data only)
- `L|corpses|quest corpses|name,count,mark;…` (at most 5 names, ≤ 255 bytes): the whole state each time. Empty = `L|0|0|`.
- `Q`: the leader asks once after login or /reload.
- Only from squad members in the party (`Auto.member`), every field checked; anything else is dropped.
- Quiet: a corpse is reported after 4 s, never in combat, only on a change, and once a minute while something waits.

A line goes away when the corpse is looted, when the client has not known it for 30 s, after 10 minutes, when the member
leaves the party, or when nothing was heard for 200 s.

## Open (read with `python tools/read_log.py` after a dungeon, `diag.loot.why`)
- [AFKLAR: is the GUID of `UNIT_LOOT` readable inside a Forever dungeon? `inst.lootYes` = yes, `inst.lootSecret` = no.
  If no, the panel can't work inside Forever dungeons this way.]
- [AFKLAR: is `hasLoot` per character in Group Loot, and does it stay true out of loot range? Forever and Era.]
- [AFKLAR: the mob's name inside a Forever dungeon (`inst.named` / `inst.unnamed`; unnamed shows "a corpse").]
- [AFKLAR: `GetLootSlotInfo`'s quest flag on Era; the item class (12 = Quest) is the fallback.]
