# One button, the next spell and the mouseover rule (the owner, 21 Dec 2026)

`[AFKLAR: …]` = not seen on the Forever client yet; it is on the test checklist. Nothing here is proven by the tests:
they check the macro text and WoWBoxer's own reading of it, not the game.

## The macro
```
#showtooltip
/target [@mouseover,harm,nodead][@party1target,harm,nodead]     followers with "Take the leader's target"
/cast [harm,nodead] Mind Blast                                  When ready: every spell with a cooldown, one line each
/castsequence [harm,nodead] reset=target/combat Shadow Word: Pain, Smite, Smite, Smite     Rotation: the rest, in order
/cast [harm,nodead] !Shoot                                      the wand line, always last
```
- One press = one key press by the player = at most one cast.
- A spell counts as "when ready" when it has a cooldown, or needs a moment to be usable (Execute, Overpower, Revenge,
  Hammer of Wrath, Exorcism, Victory Rush): `E.whenReady`. Real cooldowns, from the client's own tables
  (`SpellCooldowns`, build 1.60.1.71139): Mind Blast 8 s, Devouring Plague 24 s, **Vampiric Embrace 30 s**, Mind Flay none.
- The rotation is always a `/castsequence`, also with one spell and also without a filler (22 Dec 2026). Only a macro that
  is one spell in all is a plain `/cast`.
- *Filler: auto* repeats the filler until the shortest DoT is about to run out. A macro cannot see the DoT itself.
- Too long for 255: the wand line goes first, then filler repeats, then the last cooldown line. The mouseover never goes.
  The editor says what was left out.
- Existing own Priority and Sequence macros keep their kind and their steps. Their targeting follows the rule below.

## What the macro needs from the client
| # | Fact | State |
|---|---|---|
| 1 | A `/cast` that fails (cooldown, range, mana) lets the next line run | **In doubt on Forever** (field report below); `/wbx castcheck` decides |
| 2 | When a `/cast` line casts, the `/castsequence` under it fails on the global cooldown and does not advance | [AFKLAR: Forever] |
| 3 | A cast-time spell is not cut short by the lines under it, `!Shoot` included | [AFKLAR: Forever] |
| 4 | `reset=target` starts the rotation again on a new target, also when the `/target` line changes it | [AFKLAR: Forever] |
| 5 | The spell queue window does not skip or double a rotation step | [AFKLAR: Forever] |

### Fact 1: the field report and the check
22 Dec 2026, 1.3.2-test.6, Rup (priest, Forever): *When ready* Mind Blast, Devouring Plague, Vampiric Embrace, then Mind
Flay. Only Mind Blast was ever cast. With fact 1 true, Devouring Plague had to follow the first Mind Blast.

**`/wbx castcheck`** (`Probe.lua`; about 30 seconds, one mob, press only the One button macro). It only reads this
character's own `UNIT_SPELLCAST_SUCCEEDED`; it casts and presses nothing:
- another spell of the macro after the first cooldown spell = the game goes on: nothing changes;
- the first cooldown spell three times with nothing in between = the game stops there: One button takes the timed form;
- 60 s without either, or casts the client hides = no answer, nothing changes.

The answer is `WoWBoxerDB.castFall` (per account and client; `tools/read_log.py` prints it). `/wbx castcheck reset` forgets it.

### The timed form (when the game stops at a spell on cooldown)
```
#showtooltip
/target [@mouseover,harm,nodead][@party1target,harm,nodead]
/castsequence [harm,nodead] reset=target/combat Mind Blast, Devouring Plague, Mind Flay, Mind Flay, Mind Flay, Mind Blast, Mind Flay, Mind Flay, Mind Flay, Mind Flay
```
- One `/castsequence`, no line depends on another one failing. `Engine.lua` (`buildTimed`) puts each cooldown spell where it
  is ready again by the clock, DoTs where they run out, and the rest in between, then takes the list that loses least time.
- A step on cooldown holds the sequence. So left out, and named by the editor: a cooldown too long for the loop that fits
  255 characters (longest first), spells that wait for a proc or a low-health mob, Conflagrate, and the wand line.
- Weak spot: pressing fast during a channel (Mind Flay) cuts it short, so Mind Blast's step can come a little early and
  wait a moment. *Filler × N* only counts here when the rotation has other spells besides the filler.
- If fact 1 is false, **Priority macros and the wand line under a cooldown spell have the same problem** (backlog).

If 2 or 5 is false the rotation skips a DoT now and then; if 3 is false the wand line must go from macros with cast-time
spells. Then the recommended keys go back to sequences.

## The mouseover rule (every enemy macro)
The mob under the mouse, otherwise the leader's target, otherwise the own target.
- With *Take the leader's target*: `/target [@mouseover,harm,nodead][@party1target,harm,nodead]` in place of
  `/assist party1`. `/assist` cannot do it: an `@unit` in its conditions is the unit it assists.
  [AFKLAR: `/target [@mouseover…]` and `[@party1target…]` on Forever]
- A mob under the mouse becomes the follower's own target. That is new: before, only the spell went there.
- Too long: the lines after the target line use `[harm,nodead]`, or nothing. Without the target line the own-target
  fallback goes first. `@mouseover` stays (`tests/test_mouseover.lua` plays every enemy macro of every class).
- The leader too, melee included (new): a melee leader's `/cast X` is now `/cast [@mouseover,harm,nodead][] X`, where
  `[]` is the own target as before. With the mouse over a mob out of reach the melee ability fails on that mob.

## Next spell (Setup, on by default)
Priority and One button macros show the icon of the spell a press casts now, over the button's own icon: the first one
that is known, usable, off cooldown (or within the global cooldown or the queue window) and in range. When the client
does not say, there is no picture. One texture of our own above the icon; nothing protected is touched, at most one
update per 0.1 s.
- In combat the client may hide cooldown times from addons. WoWBoxer then reads `isActive` and `isOnGCD`.
  [AFKLAR: both readable in combat on Forever]

## Recommended keys
One button now: priest, mage and shaman (ranged/healer) damage. These sequences held a spell with a cooldown, and a
sequence stands still on a spell that is on cooldown. Flame Shock stays in the shaman's rotation, as it is a DoT.
Kept: warlock (no cooldown spell in the recommended rotation) and the melee, hunter and paladin priority macros.
Era druid tank: Demoralizing Roar removed; TBC druid tank: Swipe removed (always ready, so the steps under them never cast).
