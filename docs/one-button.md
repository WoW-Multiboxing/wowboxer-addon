# One button, the next spell and the mouseover rule (the owner, 21 Dec 2026)

> **Hidden in 1.3.2** (the owner, 22 Dec 2026): `E.ONE_BUTTON = false` in `Engine.lua`. Nobody can make a new one: New
> macro offers Priority again, a pasted one becomes a Sequence, and the recommended damage macro for priest, mage and
> shaman is the sequence it was in 1.3.1. A One button macro that is already saved keeps its kind, text, badge and
> editor, unchanged. The switch goes back to `true` with the fix in 1.3.3 (then regenerate `tests/golden/`).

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
  Hammer of Wrath, Exorcism, Victory Rush): `E.whenReady`. A rotation of one spell is a plain `/cast` line.
- *Filler: auto* repeats the filler until the shortest DoT is about to run out. A macro cannot see the DoT itself.
- Too long for 255: the wand line goes first, then filler repeats, then the last cooldown line. The mouseover never goes.
  The editor says what was left out.
- Existing own Priority and Sequence macros keep their kind and their steps. Their targeting follows the rule below.

## What the macro needs from the client
| # | Fact | State |
|---|---|---|
| 1 | A `/cast` that fails (cooldown, range, mana) lets the next line run | [AFKLAR: Forever] |
| 2 | When a `/cast` line casts, the `/castsequence` under it fails on the global cooldown and does not advance | [AFKLAR: Forever] |
| 3 | A cast-time spell is not cut short by the lines under it, `!Shoot` included | [AFKLAR: Forever] |
| 4 | `reset=target` starts the rotation again on a new target, also when the `/target` line changes it | [AFKLAR: Forever] |
| 5 | The spell queue window does not skip or double a rotation step | [AFKLAR: Forever] |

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
