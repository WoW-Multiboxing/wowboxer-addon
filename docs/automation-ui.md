# Automation page: the new layout, beta (the owner, 23 Dec 2026)

The owner likes every automation, but the page shows too many switches at once. His decision, 23 Dec 10:47: **the page
stays exactly as it is, as the default**; a button at the top swaps to a new view and back. The new view must look
different at a glance: large tiles, switches, big preset buttons, room between things. **Every automation stays**
(`docs/automation-policy.md`).

## Two views, one set of settings

- `UI/Automation.lua`: the classic page (the default). New on it: only the button *New layout – beta* at the top.
- `UI/AutomationTiles.lua`: the new layout. *Classic layout* at the top right goes back.
- Both read and write the same settings (`WoWBoxerDB.settings.auto`, `acceptFrom`, `autoReward`), so switching never
  changes what is on. Only the choice of view is stored: `settings.automationTiles`, per account, at once (not part of
  Save and Cancel, not sent by Copy settings).

```
 AUTOMATION   17 of 22 on   Hold Shift to skip once            [Classic layout]
 +--------------+ +--------------+ +--------------+ +--------------+
 |     Off      | | Recommended  | |  Everything  | |    Custom    |   big preset buttons
 | Nothing by.. | | Good for any | | Every autom. | | Your own mix |
 +--------------+ +--------------+ +--------------+ +--------------+
  # Questing       # Group and      # Loot and       # Alerts          one group at a time
    6 of 7 on        travel           vendor           4 of 4 on
  ==============
 +---------------------------------+ +---------------------------------+
 | [icon]  Shared quests     (ON)  | | [icon]  Share quests      (ON)  |   the whole tile is
 |         Takes quests the  ON    | |         Leader: shares    ON    |   the click area
 +---------------------------------+ +---------------------------------+
```

## How the new layout works

**Groups** (`AU.GROUPS`, Auto.lua): at most 7 automations show at once and nothing scrolls.

| Group | Tiles |
|---|---|
| Questing | Quest givers, Turn in quests (+ reward), Shared quests, Share quests, Accept any quest, Follow dialogs, Abandon together |
| Group and travel | Accept invites, Invite the squad (+ Loot method), Accept resurrection (+ Revive), Accept summons, Accept role checks, Fly where leader flew, Accept from |
| Loot and vendor | Sell junk (+ sell list), Repair, Restock reagents, Auto-equip (+ Ask, Gear), Auto greed |
| Alerts | Follow warning (+ Sound), Quest check, Forward whispers, Chat line |

An option in no group (added later) lands in *Alerts*, so it can never be missing. The count covers the 22 automations,
not the small extras on their tiles; *Abandon together* counts unless it is on *Never*.

**On and off at a glance:** on = lifted tile, green edge, icon in colour, the word ON. Off = flat, grey icon, OFF.

**Presets**, all waiting for Save:

- *Off* = the classic *All off*. *Everything* = *All on*. *Recommended* = *Default* (the owner's list, 30 Oct 2026). None
  of them touches *Accept from*, the quest reward or *Ask about bind-on-equip*.
- *Custom* lights up when the switches match no preset. Picking another preset remembers your mix
  (`settings.autoCustom`); *Custom* brings it back. It is dimmed while there is nothing to bring back.
- *Default squad values* (without *Invite the squad*) shows as *Custom*. The guide, checklist and login question still use
  it, as in 1.3.2.
- The lit preset is worked out from the switches, never stored. Upgrading writes nothing (`tests/test_savedvars.lua`).

**Icons:** all exist in the file lists of Forever 1.60.1, Era 1.15.9 and TBC 2.5.6 (wago.tools ManifestInterfaceData).

**History:** the first version (c179b7d, TEST BUILD 1.3.3-test.3) replaced the page with four cards that open in place. It is
gone; its groups, counts and presets live on here.

**For the release text:** "The Automation page has a new layout to try: big tiles with icons, four groups, and one click for Off,
Recommended or Everything. Press New layout – beta at the top; Classic layout goes back. Your choices stay as they are."
