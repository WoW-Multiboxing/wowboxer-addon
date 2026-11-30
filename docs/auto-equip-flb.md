# Auto-equip uses Forever Leveling BiS (the owner, 30 Nov 2026)

> "We have the auto equip option … but we do have an add-on called Forever Leveling BiS. We should just use that as
> our anchor … uses all the recommendations done by that … and a drop down on which specialization you have … so it
> doesn't give you wrong recommendations, if you're like a protection paladin and then it assumes you're holding."

## 1. What Forever Leveling BiS offers (read from v1.7.1 on the owner's PC, 30 Nov)

- `ForeverLevelingBiS_API`, documented in its `API.md`, current version **4**. Its terms: "You may call this API from
  any addon, free of charge. Credit is welcome. Copying the addon's data or code, the weights included, still needs
  written permission." The addon itself is **All Rights Reserved** (Thunder, CurseForge 1719370).
  → **We only call the API at runtime. We copy nothing** (no weights, no item data, no code) into our repo, our tests
  or our docs. Tests use a fake API with made-up numbers.
- The functions we need:
  - `GetGain(link, line, {carried = true})`: what the item gains over the gear compared with. `0` = already worn,
    `nil` = can't wear it / not gear; second result `true` = still loading.
  - `UPGRADE_GAIN`: the least gain it shows as an upgrade (0.05 today).
  - `ScoreItem(link, offHand, line)`: to pick the ring/trinket slot.
  - `GetSpec()`, `GetSpecs(classFile)`, `GetSpecLines()`, `OnChanged(func)`.
- Its spec is the one the player picked **in Forever Leveling BiS** ("Forever has no API for the talent spec"). Its
  main spec is line 1; up to three off-spec lines follow. We can read the lines, not set them.
- Its own "Equip best" is a button in its window, never automatic, so there's no clash with our Auto-equip.

## 2. What to build

1. **Gear judge, on the Auto-equip card:**
   - Option A: **Forever Leveling BiS** (recommended; the default when it is loaded with API ≥ 4).
   - Option B: **WoWBoxer's own rules** (today's `Equip.lua`; the only choice when FLB is missing, with the line
     "Install Forever Leveling BiS for better picks").
   - `## OptionalDeps: ForeverLevelingBiS` in the TOC. Probe it in `Compat` (present, API version) and write the
     result to the diagnose.
2. **"Spec for gear" dropdown** per character, on the Auto-equip card (and in the Squad member row if it fits):
   - The class's specs, in WoWBoxer's words (Protection, Holy, Retribution …; Druid: Balance, Feral (cat), Bear,
     Restoration; Hunter Survival ranged and melee).
   - The default is the **suggested spec**, from the squad role and the talents actually spent (C_Traits, as in
     `diag.talentTree`: the tree with the most points). Examples: Paladin tank → Protection, healer → Holy, melee →
     Retribution; Druid tank → Bear; Priest ranged → Shadow. Where role and talents disagree, the role wins and the
     card says so.
   - With FLB, map the chosen spec to FLB's spec keys (`GetSpecs`) and find its line in `GetSpecLines()` (line 1 =
     FLB's main spec).
     - If no line has that spec: **never auto-equip by itself.** The card says "Forever Leveling BiS scores for Holy –
       pick Protection as your main spec in Forever Leveling BiS, or add it as a spec line there", and items that look
       like upgrades are only asked about.
     - Refresh on `OnChanged`.
3. **The guard the owner asked for (wrong-spec protection):**
   - If FLB's main spec, the chosen spec and the squad role disagree, show a clear warning on the card and one chat
     line per login. Example: "Rip is your tank, but Forever Leveling BiS scores gear for Holy."
   - While they disagree, Auto-equip asks instead of equipping.
   - The same guard on WoWBoxer's own rules: the chosen spec sets the role used by `E.relevant` (Protection paladin =
     tank stats, never healer stats).
4. **Deciding with FLB** (new items only, as today; looked at again after a level-up):
   - `gain, loading = GetGain(link, line, {carried = true})`.
     - Still loading → try again on `GET_ITEM_INFO_RECEIVED` or `OnChanged`, at most 10 s.
     - `nil` → not for you → nothing.
     - `gain < UPGRADE_GAIN` → nothing.
     - `gain ≥ UPGRADE_GAIN` → an upgrade:
       - bind on equip → asked, as today;
       - trinkets → asked (FLB doesn't score use/proc effects);
       - a weapon that changes your weapon layout → asked;
       - everything else → equipped, with the chat line "Equipped [item] (+12 % for Protection, Forever Leveling BiS)".
   - Rings and trinkets go to the slot whose worn item has the lower `ScoreItem`.
   - Everything else stays as today:
     - never in combat (waits until it ends);
     - Shift held skips once;
     - "Don't ask me again – keep these in the bag";
     - items from before login and items you took off are never asked about.
5. **Copy settings** sends the gear judge and the spec choice along, like the other settings. Each character still
   uses its own FLB lines.
6. **Diagnose** (`diag.equip.flb`):
   - present, API version, `GetSpec()` and the lines;
   - the chosen and suggested spec, and any mismatch;
   - the last 20 decisions: item, gain, line, result.

   `read_log.py` prints them.

## 3. Words

- The Auto-equip help line: "Uses Forever Leveling BiS's gear scores when it is installed (its own spec setting
  decides what counts)."
- Credit in README, `docs/features.md` and the CurseForge text: "Auto-equip can use Forever Leveling BiS by Thunder
  (when installed) through its public API."
- `docs/automation-policy.md`: one line under auto-equip.

## 4. Tests

Use a fake `ForeverLevelingBiS_API` with made-up numbers:

- FLB missing, or an old API version → own rules.
- Gain above, below and exactly `UPGRADE_GAIN`; `nil`; loading → retry.
- Bind on equip, a trinket, a weapon layout change.
- Ring slot choice.
- Spec found on line 1, on an off line, and on no line (only asked).
- Mismatches:
  - role tank vs FLB holy → warning + asks;
  - Druid Bear vs Feral;
  - Hunter Survival melee.
- Own rules with a Protection paladin → tank stats.
- Copy settings carries the choice.
- Combat, Shift.

Keep golden unchanged and `test_savedvars` green.

## 5. In game ([AFKLAR] until seen)

- FLB's `GetGain` with `carried = true` on a just-looted item (does it count as "carried" at once?).
- `OnChanged` after a level-up.
- That our equip and FLB's bag arrows agree on the owner's three characters.
