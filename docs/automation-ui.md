# Automation page: simpler to take in (the owner, 23 Dec 2026)

The owner likes every automation, but the page shows too many switches at once. **Every automation stays**
(`docs/automation-policy.md`): this changes how the page is shown, not what WoWBoxer does.

## What is hard today (1.3.2)

- 22 cards at once, most with a cut-off line, some with one or two extra buttons inside.
- No answer to "what is on?" without reading all of them.
- Four buttons that sound alike: *Default squad values*, *Default*, *All on*, *All off*. The first two differ only in
  *Invite the squad*.
- *Accept from* and *Quest reward* sit at the edges, away from the automations they belong to.

## Option A – one list, a card opens in place

```
 AUTOMATION   17 of 22 on                              Hold Shift to skip once
 [ Off | Recommended | Everything | Custom ]   A good set for any squad.
 +--------------------------------------------------------------------------+
 | (ON)  Questing                                 6 of 7  ON   [Customize]  |
 |       Takes, shares and hands in quests with the leader.                 |
 +--------------------------------------------------------------------------+
 | (ON)  Group and travel                         5 of 6  ON   [Close]      |
 |       Accepts invites, resurrections, summons and role checks.           |
 |    (ON) Accept invites        ON     (ON) Invite the squad  [Loot] ON    |
 |    (ON) Accept resurrection   ON     (ON) Accept summons           ON    |
 |    ...                                                                   |
 +--------------------------------------------------------------------------+
 | (ON)  Loot and vendor                          2 of 5  ON   [Customize]  |
 | (ON)  Alerts                                   4 of 4  ON   [Customize]  |
 +--------------------------------------------------------------------------+
```

## Option B – four tiles, a page of its own per group

```
 AUTOMATION   17 of 22 on                              Hold Shift to skip once
 [ Off | Recommended | Everything | Custom ]
 +-----------------------------------+  +-----------------------------------+
 | Questing                 6 of 7   |  | Group and travel         5 of 6   |
 | Takes, shares and hands in ...    |  | Accepts invites, summons ...      |
 | (ON)                [Customize]   |  | (ON)                [Customize]   |
 +-----------------------------------+  +-----------------------------------+
 | Loot and vendor          2 of 5   |  | Alerts                   4 of 4   |
 +-----------------------------------+  +-----------------------------------+
   Customize ->   < Automation   QUESTING   (the group's switches, alone)
```

## Choice: A

- The overview never goes away: the counts and the preset change in front of you while you flip a switch.
- No second level to go back from. One card is open at a time, so at most 7 automations show, and nothing scrolls.
- B has more air, but hides the preset row exactly when it is useful, and adds five pages to understand.

## How it works

**Groups** (`AU.GROUPS`, Auto.lua). No *Trade* card: there is no trade automation yet. *Travel* alone would be one switch.

| Card | Automations |
|---|---|
| Questing | Quest givers, Shared quests, Accept any quest, Share quests, Turn in quests, Follow dialogs, Abandon together (+ Quest reward) |
| Group and travel | Accept invites, Invite the squad (+ Loot method), Accept resurrection (+ Revive), Accept summons, Accept role checks, Fly where leader flew (+ Accept from) |
| Loot and vendor | Sell junk (+ Share sell list), Repair, Restock reagents, Auto-equip (+ Ask, Gear), Auto greed |
| Alerts | Follow warning (+ Sound), Quest check, Forward whispers, Chat line |

An option that is in no group (added later) lands in *Alerts*, so it can never be missing from the page.

**The count** covers the 22 automations with a line of their own, not the small extras inside them. *Abandon together*
counts unless it is on *Never*.

**Presets**

- *Off* = the old *All off*. *Everything* = the old *All on*.
- *Recommended* = the old *Default* (the owner's list, 30 Oct 2026): all on except Accept any quest, Restock reagents,
  Auto-equip, Auto greed, Fly where leader flew, Revive together and Loot method; Abandon together asks. The guide, the
  checklist and the login question use the same set, so *Default squad values* is gone as a second name. The only
  difference for them: *Invite the squad* is now on as well.
- *Custom* lights up by itself when the switches match no preset. Picking another preset remembers your own mix
  (`settings.autoCustom`); *Custom* brings it back. Nothing remembered yet: it opens the first card.
- A new player has only the basics on: no preset is lit, and the line suggests *Recommended*.
- No preset touches *Accept from*, *Quest reward* or *Ask about bind-on-equip*.

**The switch on a card** turns the whole group off and remembers its choices (`settings.autoGroup`). On again: the same
choices come back, else the group's recommended ones. It never turns on more than you had or than is recommended.

**Save and Cancel:** presets and group switches wait for Save like the single switches (they used to act at once, so
Cancel undid only half). The guide, checklist and login question still act at once.

**Upgrading writes nothing.** Presets are worked out from the saved switches, never stored. The two memories above are
written only by a click. Tested in `tests/test_savedvars.lua` with old and new forms of the saved choices.

**The rail** says *OFF* when nothing is on and *BASIC* while a new player has only the built-in defaults.

**For the release text:** "The Automation page is easier to take in: pick Off, Recommended or Everything, or open one of
four cards and choose yourself. Your own choices stay as they are."
