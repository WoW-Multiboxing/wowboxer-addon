# Automation policy change (the owner, 29 Oct 2026, 23:41) – reaffirmed 4 Nov 2026

> **4 Nov 2026, the owner: "The automation stands."** This rule is permanent across all workstreams. Older texts that say
> "display only", "skip auto-accept" or "don't build team automation" (early research, early plans) are superseded.
> Do not remove or weaken any automation without the owner's explicit new decision; if a prompt contradicts this, ask him.

> "We very much like automation. What we don't like is sending keystrokes from one program to another. That's what
> they mean with no automation. So automatically accepting a quest and automatically doing a lot of stuff that is just
> helpful for an add-on, that we can do."

## 1. What changes

- **Forbidden:**
  - **Input broadcasting:** another program sending key presses or mouse clicks to WoW windows. This is what Blizzard
    banned in 2020.
  - Anything the game itself only allows from a key press:
    - casting;
    - targeting;
    - moving;
    - `/follow`;
    - interacting with an NPC.
  - The addon never tries to get around that.
- **Allowed (new):** automation an addon can do with WoW's normal API, as a player option:
  - accepting invites, quests, resurrections and summons;
  - sharing and turning in quests;
  - repeating the leader's dialog, quest or flight choice on followers that have the same window open;
  - selling junk, repairing, restocking reagents;
  - auto-equip (owner, 5 Nov 2026; off by default): this character's own new items that are strictly better; bind on
    equip and "in doubt" items are asked first (`WoWBoxer/Equip.lua`). Since 30 Nov 2026 (owner) the gear judge can be
    Forever Leveling BiS (its public API only, `WoWBoxer/GearJudge.lua`, docs/auto-equip-flb.md) with a per-character
    Spec for gear; when the squad role, Spec for gear and its spec lines disagree it only asks, never equips by itself;
  - loot rules – built: Auto greed (owner, 10 Nov 2026; off by default): in 5-player dungeons only, Greed on grey and
    white items and on better items this character can't use or that are no upgrade; never Need; bind on pickup and
    "not sure" stay the player's roll (`WoWBoxer/Loot.lua`). Since 30 Nov 2026 (owner) a dropdown like the game's loot
    threshold: Off · Common and below (the rule above) · Uncommon / Rare / Epic and below (Greed on every item of that
    quality and lower, better ones by the rule above); still never Need, bind on pickup still the player's;
  - trade fill.
- **Not an automation:** the loot panel (owner, 23 Dec 2026; `docs/loot-panel.md`) only shows which squad member still
  has loot on a corpse. The follower loots with its own key press; nothing is looted for it.

  MAMA, Multibox Follower Helper, EMA and Jamba have done this for years.

### New wording for CLAUDE.md, hard rules 1 and 5

1. **No input broadcasting**: nothing outside WoW sends keys or clicks to the game. Every cast, target, move,
   follow and NPC interaction comes from the player's own key press on that character (one press = one action),
   and the addon never tries to get around protected actions or hardware-event checks.
   - **Addon automation through WoW's normal API is allowed:** accept, share, sync, sell, repair, loot, trade.
   - Each automation is a named option in Setup → Automation, with a short line about what it does.
   - It only reacts to **squad members** (the WoWBoxer squad, matched by name, in the party).
5. Cross-client addon messages may trigger the automations in rule 1, but only from squad members in the party, and
   each one only when its option is on. Messages are data only (rule 2).

Rule 4 stays as it is: writes to macros, bars, keybinds and CVars happen after a click and out of combat. Players
don't want their bars rewritten behind their back.

**Texts to update** (they say "never accepts anything"):

- the CurseForge description and summary;
- `README.md` "What it never does";
- the in-game help;
- the website (`wowboxer-site/content`, workstream F/D);
- `02_Spec/Decisions.md` (workstream G).

**New line for players:** "No input broadcasting: one key press is one action on one character. WoWBoxer automates
the boring parts (invites, quests, dialogs, vendor, loot) with WoW's own addon API."

## 2. What we build now (revised list; replaces the "not taken" list in `research/2026-10-29-competitors.md`)

### P1 – the biggest help while levelling a squad

1. **Invites:**
   - **Auto-accept** a group invite from a squad member (matched by name). A refused invite is logged with the
     sender's name and why (owner's log 14 Dec 2026: ten refusals on Rip without a name).
   - **Auto-invite:** the leader invites squad members who come online or are not in the group. This is an option;
     today it is a key press.
   - [AFKLAR: `C_PartyInfo.InviteUnit` without a key press on Forever.]
   - **Loot method** (owner, 14 Dec 2026; a dropdown inside the *Invite the squad* card, off by default, *Free for all*
     when turned on; every method can be picked): the leader, when it leads the group, sets that loot method
     (`SetLootMethod` / `C_PartyInfo.SetLootMethod`, master looter = the leader) when the group forms or changes, when
     the leader changes and when the choice changes. Only in a group of squad members, never in combat (right after
     it), never on a follower; a method set by hand is not fought back until the group changes. One chat line.
     [AFKLAR: the loot method API on Forever – `diag.auto.api.loot`.]
2. **Quests:**
   - Two options (owner, 25 Nov 2026; before that one tick *Accept quests* did both):
     - **Quest givers** (NPCs), a dropdown: *Leader takes, squad hands in first* (the main mode and the default
       since 1.3.1, below), *Leader and followers* (the leader takes every quest a quest giver offers; followers
       accept the quests the leader has, at once), *Followers only* (the leader picks quests himself; followers accept
       the quests the leader has) or *Off* (nothing from NPCs). *Accept any quest* (followers take every quest, not
       only the leader's) works under the last three.
     - **Shared quests**, a tick: accepts quests a squad member in the party shares (`QUEST_DETAIL` from a player)
       and the escorts/events a squad member starts (`QUEST_ACCEPT_CONFIRM` → `ConfirmAcceptQuest`). Squad members in
       the party only – *Accept from* does not widen it.
     - Defaults keep the old behaviour: nothing stored = Off + Shared off; the old tick on reads as Leader and
       followers + Shared on, off as Off + Shared off (read until either option is first set). Share strings and the
       settings list carry the choice (`qg`) and still read the old `quests` key.
     - **Migration (1.3.1):** whoever has the old default (*Leader and followers*, or the old tick on) gets *Leader
       takes, squad hands in first* once at login, with one chat line saying so and how to go back. An explicit
       *Followers only* or *Off* stays, and nothing is written for it. A choice made after that is kept.
   - **Leader takes, squad hands in first** (owner, 14 Dec 2026 15:38; the main mode):
     1. *Hand in everything, every character* (Turn in quests): at a quest giver WoWBoxer opens every completable
        active quest (`GOSSIP_SHOW` / `QUEST_GREETING`), one after the other; `QUEST_PROGRESS` → `CompleteQuest` once
        per open window; `QUEST_COMPLETE` → the reward by the reward rule. The same on the leader and the followers.
        One chat line per quest, "Handed in X.", from `QUEST_TURNED_IN` (it used to come from every `QUEST_PROGRESS`).
     2. Followers never accept from the NPC before the leader has the quest (owner, 15 Dec 2026 17:22: hand-ins first, the
        leader accepts first, then the followers).
     3. The leader first hands in everything it can at the NPC. An offer that opens in between (the next quest of a
        chain) is declined once (`DeclineQuest`), so the NPC's list comes back; the offer stays on it. [AFKLAR: that the
        list comes back on Forever – else one line "Talk to <NPC> again: 1 more to hand in."]
        Then it waits for the squad (owner, 15 Dec 2026): it accepts nothing there until every squad member in the party
        is done. Done = the member's `QD|npc` (nothing completable left there) after its last turn-in there
        (`QT|id|title|npc`), or nothing to hand in: `QN|id|title` (it has no such quest, or the NPC just showed it as not
        complete) or the quest check's fresh quest log. Then it takes the quests at once (owner, 15 Dec 2026 evening: no pauses). While waiting one line with
        a *Take quests now* button: "Waiting for Rup, Rap to hand in at <NPC>." It stays while the leader's NPC window is
        open; no timeout accept. Squad members who never handed in anything there, at an NPC where the leader had
        nothing to hand in either, are not waited for (nothing tells the leader they would have something).
        A follower that sends `QD` keeps its NPC window open: it takes the leader's quests there (5).
     4. Then the leader takes every quest the NPC offers, one after the other, and shares them (*Share quests*) **one at a
        time**: the next one 0.2 s later when every follower has answered, else after 1.2 s; one chat line per quest ("Took X and shared it with the party."). Right before each push it
        sends `QS|id|title|shared|npc`. A push that has to wait sends `QS` with shared = 2 at once, so followers with the window
        open start right away. Not pushable right in `QUEST_ACCEPTED`: looked at again every 0.1 s, 5 times.
        Escorts and events are accepted the same way; the followers have handed in, so they get the game's join offer
        (`QUEST_ACCEPT_CONFIRM`) and *Shared quests* accepts it.
     5. **A follower with that NPC's window open** takes the same quests from its own window: `FOLLOW_DELAY` = 0.2 s (time for an unknown escort's join offer) after the
        leader's `QS` (shared or not), from the list, then `QUEST_DETAIL`, then accept; one after the other. It answers
        `QG|id|title|taking` at once (no share needed, no busy retry) and `npc` when the quest is in its log. A quest that
        arrives meanwhile by share or join is skipped. Another offer open in that window is declined once: the list comes
        back (seen on Forever, 15 Dec 2026). The window closed in between: `busy` (shared again) or one "Talk to" line.
        **Escorts and events** are only joined, never taken from the NPC by a follower: a quest the probe says, a remembered
        one, or one a squad member just started (`QUEST_ACCEPT_CONFIRM`, accepted by *Shared quests*). `QG` joining, then
        join. No join within 5 s: one line, "X is an escort, join it from the leader or ask him to share it."
        **A follower without that window** accepts the share (*Shared quests*, squad members in the party only) and answers
        `QG` (got, has, busy, none, failed, off, shift); one with another NPC's window open closes it. The leader also reads
        the game's own `ERR_QUEST_PUSH_*` lines (`CHAT_MSG_SYSTEM`, `UI_INFO_MESSAGE`). [AFKLAR: which ones Forever shows –
        `diag.auto.escort.hand.pushTexts`.] Busy or nothing arrived: pushed again, 3 tries in all; then `QS` with shared 0
        for that name. A quest that can't be shared gives one line, "Talk to <NPC> for X."; the next time it talks to the NPC
        it takes it and sends `QM|id|title` ("Rap didn't get X and takes it from the quest giver.").
        The leader's log says per quest and follower which way it came: share, npc or join (`tools/read_log.py` prints it).
     - **Messages:** `QT QN QD QS QG QM` go before everything else when the game holds messages back. The leader's quest
       list goes out once, 2 s after the last change, and the quest check waits while quests are handed in and taken.
     6. Shift skips, as always. All messages are data only, from squad members in the party only.
   - **Quest ids on Forever:** `GetQuestID()` often returns 0 in quest windows. One quest key is used everywhere (the
     leader's list, `QT`, `QS`, events, logs): the id when it is known, else the title. A window with id 0 or no title
     is read again a moment later; the real id comes from `QUEST_ACCEPTED` and `QUEST_TURNED_IN`. The player never sees
     "0" or "#0", only the title.
   - In *Leader and followers*, *Followers only* and *Off* the rest of this list applies as before 1.3.1.
   - **Chain quests are accepted at once** like every other quest (owner, 14 Dec 2026, corrections 10:53/10:54):
     turn in automatically, always; accept automatically and at once, always – except escorts and events.
   - **Escorts and events start together.** Every character sends the data-only message `QT|questID` on its own
     turn-in and records the turn-ins of every squad member in the party. An escort or event – detected by a
     `Compat` probe (quest tag 84, `C_QuestLog` tag/type, known event IDs such as 1447 The Missing Diplomat and the Forever escorts the RXP guides name, e.g. 94927
     Dunston Checks Out), by
     QuestieDB's quest flags when it is installed (the cmangos flag `QUEST_FLAGS_PARTY_ACCEPT`, read in game through
     `LibQuestieDB.Quest.questFlags`; nothing copied), or because the quest ID once raised a `QUEST_ACCEPT_CONFIRM` (remembered in account
     data `escortQuests`, shared with the squad as `QX|questID`, with one line: "X starts an event, WoWBoxer will
     wait for the squad next time.") – is accepted by no character until every squad member in the party has turned
     in the quest before it, or has the new quest's window open when it is the first quest of a chain (`QO|questID`).
     Each character shows "Waiting for Rap to turn in." Then the leader sends `GO|questID` and every character with
     that window open accepts it at once, the leader included; one without the window open joins through
     `QUEST_ACCEPT_CONFIRM` (Shared quests). No timeout accept: after about 20 s the line says "Rap hasn't turned in X
     yet – Y starts when everyone has." and the wait goes on while the windows are open. GO only from the leader,
     every message only from squad members in the party. Quest givers, Shared quests and Shift still apply.
     (Rup's log 23 Nov 2026: the leader started The Missing Diplomat before the followers had turned in.)
   - A follower that still has the quest before it when the leader starts an event by hand (`QE`) gets "Turn in X
     first, then ask the leader to restart or share." [AFKLAR: which probe answers on Forever and Era while the quest
     is still in the quest giver's window, and which QuestieDB-flagged IDs raise `QUEST_ACCEPT_CONFIRM` – `diag.auto.escort`,
     `diag.auto.questTag`.]
   - Never a quest that is already in the quest log.
   - Auto-share quests the leader accepts (`QuestLogPushQuest`).
   - Auto-turn-in and complete (`CompleteQuest`, `GetQuestReward`). If there is a choice of reward, pick by rule:
     the leader's choice, best vendor value, or ask.
   - Abandon on all characters: Automatically, Ask on every quest (default; the follower clicks Abandon / Keep it) or
     Never (owner, 10 Nov 2026). Never for completed quests.
   - Hold **Shift** to skip the automation this time (as MAMA does).
3. **Dialog sync:**
   - When the leader picks a gossip option, a quest from a list or a flight path, followers with the **same NPC window
     open** pick the same.
   - The follower still opens the NPC with their own interact key, because interaction is protected.
   - Skip single-option dialogs (vendors, trainers).
   - Never sync: delete item, logout, quit, or anything that costs gold above a limit.
   - **Fly where the leader flew** (option, off by default, not in the Levelling preset; owner, 25 Nov 2026, like
     RestedXP): the leader's flight (`TakeTaxiNode` hook) sends `FL|destination|start|time` (data only). A follower
     remembers the last one; when it opens a flight master with its own interact key it flies there once – less than
     10 minutes old, in its own list and reachable (`TaxiNodeGetType`), within the gold limit, never in combat, Shift
     skips. A path it lacks: "You don't know the flight path to X." Confirmed on Forever 30 Nov 2026 ("Took the flight
     to Darkshire"). Since 30 Nov (owner): talking to the flight master is enough – with a fresh leader flight the
     follower picks the flight master's taxi option itself (`C_GossipInfo.SelectOption`, Classic `SelectGossipOption`),
     then flies. Since 22 Dec (owner): the same when the follower's flight master or flight map is open already as the
     leader's message arrives – no second talk, no click on the map option. The game needs no click for either call:
     Forever log 22 Dec 14:58 and 16:37 (1.60.1.71542), "opened the flight map" and "took the flight" right after the
     talk. Field report the same evening: they only flew after the map was opened. Since 1.3.3-test.1 the option is
     picked by its place in the list when its ID is missing, fails or does nothing after a second (once; never after the
     game blocked the call), a window on the screen counts even when its event was lost, a fight that ends with the
     window open goes on, and every step is in the log. [AFKLAR: which of these the owner's case was – the next log says.]
4. **Accept resurrection and summons** from squad members (`AcceptResurrect`, `ConfirmSummon`). Option, on by default.
   Also accept LFG role checks.
   - **Checked accepts** (owner, 25 Nov 2026): a resurrection WoWBoxer "accepted" did not take and its box was hidden.
     Now WoWBoxer never hides Blizzard's box. A ghost waits for the corpse recovery delay (`GetCorpseRecoveryDelay`),
     a summon waits until the fight ends, both within the offer's time left. About 1 s after the call it checks that
     it worked (alive again, the summon gone or you moved, in a group, the quest in the log, the role chosen); only
     then "Accepted …". Otherwise one chat line "Click Accept yourself …", Blizzard's box again if it is gone, and
     the reason in the log and `diag.auto.accepts`: delay, combat, blocked (`ADDON_ACTION_BLOCKED`), expired or
     unknown. Party invites, started quests and role checks are checked the same way.
     [AFKLAR: Forever – whether `AcceptResurrect` / `ConfirmSummon` work from an addon at all.]
   - **Closing the box after a checked accept** (owner, 2 Dec 2026): an accept through the API left Blizzard's box on
     screen (the party invite showed Accept and Decline, and clicking did nothing). Once the check says it worked
     (in a group with the inviter, alive again, the summon gone, the quest in the log, the role chosen), WoWBoxer
     closes that box itself: `StaticPopup_Hide` for the matching dialog (PARTY_INVITE and PARTY_INVITE_XREALM,
     RESURRECT and its variants, CONFIRM_SUMMON, QUEST_ACCEPT) and the modern frames probed in `Compat.ACCEPT_FRAMES`
     (invite: LFGInvitePopup, PartyInviteFrame, PartyInvitePopup; role check: LFDRoleCheckPopup, RolePollPopup). The
     invite box is marked accepted first, so its OnHide never declines. A failed accept keeps the box, as before.
     `diag.auto.api.accept.frames` / `.dialogs` say which exist on this client; `diag.auto.accepts[].hid` what was closed.
   - **Revive together** (option, off by default, not in a preset; owner, 2 Dec 2026): a Revive button inside the
     Accept resurrection card. When the squad leader, a ghost at its corpse, clicks Resurrect (`RetrieveCorpse` hook,
     and the RECOVER_CORPSE box's Accept), a data-only `RV` message goes to the party. A follower with the option on
     that is a ghost and can retrieve its corpse now (near it: `CORPSE_IN_RANGE` or its Resurrect box is up; corpse
     recovery delay over; out of combat) calls `RetrieveCorpse` and writes one line ("Revived with X."). One that
     can't yet retries every second for about 30 s, then says "X can't revive yet, walk to your corpse." It never
     releases the spirit, never takes the spirit healer, and only reacts to the squad leader in the party (rules 1, 2
     and 5); Shift skips. If the call does not take (blocked or ignored), the follower's own Resurrect box is shown so
     one click there still works. [AFKLAR: Forever – `RetrieveCorpse` without a key press; `diag.auto.revive`.]
5. **Merchant:**
   - Sell grey items plus a shared sell list.
   - Auto-repair (option, with a gold floor).
   - **Restock** reagents per class (Soul Shards are not buyable; Symbol of Divinity, Ankh, arrows/bullets, Holy
     Candle) up to a set amount.
6. **Follow and team alerts** (from the competitor list, display only):
   - follow broken;
   - low health/mana/aggro;
   - error sharing;
   - status border;
   - team panel extras.

### P2

7. **Loot:**
   - set master loot / free-for-all for the squad;
   - give quest items, cloth and other mats to the member who can use them;
   - greed/pass rules below a quality – built 30 Nov 2026 (Auto greed's threshold dropdown).
8. **Trade fill:** opening a trade with a squad member fills in the mats their professions use (six stacks a trade).
9. **New-character setup:**
   - On a level-1 character's first login, **offer** one click: show bars 2–5, recommended settings, Place all,
     autoloot. It only changes settings still at their defaults.
   - Automatic with an option, off by default.
10. Whisper forwarding to the leader (display), with "secret" whispers handled.

**Setup → Automation:** one page with every option above.

- **Since 23 Dec 2026** (owner: too many switches at once; every automation stays): a preset row (*Off, Recommended,
  Everything, Custom*) and four cards with one switch each; the single options below sit behind *Customize*
  (`docs/automation-ui.md`). *Recommended* replaces the preset "Levelling squad" / "Default squad values".
- Each option is a tick with one line explaining it, plus **All on / All off**.
- A preset "Levelling squad" turns on invites, quests (Quest givers: Leader takes, squad hands in first; Shared quests), dialogs,
  resurrections and merchant.
- The automation never runs when the other character is not in the squad.

## 4. Party slots in WBX macros (the owner, 1 Dec 2026 – an exception to hard rule 4)

The owner, 1 Dec 2026: the follow macros don't always work when the party was formed in another order. Every squad
macro carries a party unit (Follow, Follow leader, Assist, Target, Focus and the `@partyNtarget` target lines (`/assist` before 21 Dec 2026) in
damage macros); each window numbers the party differently, and the macro body changed only after an Update click.

Decision: a new option **Keep squad macros on the right member** (Setup → *Keep party slots*, per character, **on by
default**). When the party order changes (or at login), WoWBoxer edits the bodies of its own WBX macros so the leader
unit, the follow-line unit and the target units point at the right member again:
- only WBX macros that already exist, and only when the party unit is the ONLY difference; names, icons, bar buttons
  and keybinds stay; nothing is created or deleted;
- only out of combat (`Core.whenSafe` queues it until combat ends);
- only units that hold a squad member in the party;
- one chat line, e.g. "Party order changed: Follow and Assist now use party2 (Rip)."; Shift does not apply here;
- option off: a popup "The party order changed: Follow and Assist point at Rup. Fix now?" (*Fix now* / *Not now*).

The macro still does nothing by itself: it is pressed by the player (rule 1 stands). The checklist also says when the
follow line breaks (the member ahead is dead, offline, out of follow range or not following). Diagnose:
`WoWBoxerDB.diag[char].partyMap` + `partyHist`, printed by `tools/read_log.py` with every mismatch.

## 3. Safety and trust (still important)

- **Only squad members.** Messages come over the party channel or whispers. The sender must be a squad member who is
  in the party. Everything else is ignored. A team secret like MAMA's token is optional later.
- **Off for strangers:** a random player's invite or quest share is never auto-accepted.
- **Logged:** every automatic action is one debug log line, plus an optional chat line ("Accepted quest X from
  Anna's share").
- **Forever API:** handle secret values (chat lockdown, combat). Probe each API with `Compat` and write the results
  into the diagnose. Mark unknowns [AFKLAR] until the launch test.
