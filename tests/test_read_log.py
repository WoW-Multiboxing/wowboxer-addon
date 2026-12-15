#!/usr/bin/env python3
"""tools/read_log.py: diag.talentTree (the live C_Traits tree the addon dumps) compared with WoWBoxer's Forever data
(docs/talents-rerun-2026-11-11.md §2.1.5). A dump made from the data itself has 0 differences; a moved, renamed,
re-ranked, missing or extra talent is reported; parked nodes are ignored unless the game shows them."""
import copy
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'tools'))
import read_log  # noqa: E402
from fetch_client import GRID_X, GRID_Y, STEP  # noqa: E402

fails = 0


def ok(cond, what):
    global fails
    print(('ok   ' if cond else 'FAIL ') + what)
    if not cond:
        fails += 1


data = read_log.forever_data()
ok(data is not None and data.get('build'), 'Forever client data found')


def dump(cls, spent=None):
    """A diag.talentTree as the addon writes it, made from the data (positions back on the client grid)."""
    nodes = []
    for x in data['talents'][cls]:
        nodes.append({'id': x['node'], 'x': GRID_X[x['t']] + (x['c'] - 1) * STEP, 'y': GRID_Y + (x['r'] - 1) * STEP,
                      'max': x['m'], 'spent': (spent or {}).get(x['n'], 0), 'name': x['n'], 'spell': x['ranks'][0], 'visible': True})
    for p in (data.get('parked') or {}).get(cls, []):
        nodes.append({'id': p['node'], 'x': p['x'], 'y': p['y'], 'max': 1, 'spent': 0, 'name': p['n'], 'visible': False})
    return {'cls': cls, 'configID': 1, 'trees': [data['traitTrees'][cls]], 'nodes': nodes}


for cls in ('paladin', 'priest', 'warlock', 'hunter'):
    c, diff, spent = read_log.compare_talent_tree(dump(cls), data)
    ok(c == cls and diff == [], '%s: a dump of the data itself has 0 differences' % cls)

t = dump('paladin', {'Divine Strength': 5, 'Redoubt': 2})
_, diff, spent = read_log.compare_talent_tree(t, data)
ok(diff == [] and sum(spent) == 7, 'spent points are summed per tree: %s' % spent)

t = dump('paladin')
t2 = copy.deepcopy(t)
t2['nodes'][0]['y'] += STEP          # moved down one row
t2['nodes'][1]['max'] += 1           # rank change
t2['nodes'][2]['name'] = 'Renamed Talent'
gone = t2['nodes'].pop(3)            # missing in game
t2['nodes'].append({'id': 999999, 'x': GRID_X[0], 'y': GRID_Y + 6 * STEP, 'max': 1, 'spent': 0, 'name': 'Brand New', 'visible': True})
_, diff, _ = read_log.compare_talent_tree(t2, data)
text = '\n'.join(diff)
ok(len(diff) == 5, 'five differences reported (%d): %s' % (len(diff), diff))
ok('row 2' in text and 'max rank' in text and 'Renamed Talent' in text and gone['name'] in text and 'Brand New' in text,
   'each difference names the talent and what changed')

t3 = dump('hunter')
for n in t3['nodes']:
    if n['id'] in {p['node'] for p in data['parked'].get('hunter', [])}:
        n['visible'] = True
_, diff, _ = read_log.compare_talent_tree(t3, data)
ok(len(diff) == len(data['parked']['hunter']) and all('parked' in d for d in diff), 'a parked node the game shows is reported')

t4 = dump('warlock')
t4.pop('cls')
c, diff, _ = read_log.compare_talent_tree(t4, data)
ok(c == 'warlock' and diff == [], 'without cls the class is found by node IDs')

ok(read_log.cell(102800, 5740) is None and read_log.cell(9080, 2130) == (2, 1, 1) and read_log.cell(2220, 3320) == (0, 3, 3),
   'grid: parked positions are off the grid, a few units off still snap')

# /wbx probe hover: the last run, per second (tooltip changes, foci, bar fit and team panel calls)
plog = [{'m': 'probe: hover start (5 s, 10 per second)'}]
for i in range(1, 21):
    tip = 'BtnA' if i % 2 else '-'
    why = ' why=fit:bars changed' if i == 3 else ''
    plog.append({'m': f'probe: t={i / 10:.1f} foci=BtnA@MEDIUM:4>XP tip={tip} fit={1 if i == 3 else 0} team={1 if i == 12 else 0}{why}'})
plog.append({'m': 'probe: done'})
summ = read_log.probe_summary(plog)
ok(len(summ) == 5 and 's0: 10 samples, tooltip changed 9x' in summ[1] and 'bar fit 1/s' in summ[1]
   and 'fit:bars changed x1' in summ[1] and 'team panel 1/s' in summ[3] and 'BtnA@MEDIUM:4>XP x10' in summ[2],
   'probe summary per second: ' + ' | '.join(summ))
ok(read_log.probe_summary([{'m': 'login'}]) == [], 'no probe run: nothing printed')

# Leader takes, squad hands in first: which way each follower got each quest
ways = read_log.quest_ways([
    {'t': 1, 'c': 'Rip-', 'm': 'auto: quest The Feast of Winter Veil (0 pushes) \u2013 Rup: npc, Rap: join'},
    {'t': 2, 'c': 'Rip-', 'm': 'auto: share Eye of Mugg (1 push) \u2013 Rup: got it, Rap: took it from the quest giver'},
    {'t': 3, 'c': 'Rip-', 'm': 'auto: quest Eye of Mugg (later) \u2013 Rap: npc'},
    {'t': 4, 'c': 'Rip-', 'm': 'auto: quest Eye of Mugg is already in your quest log'}])
ok(len(ways) == 4 and 'The Feast of Winter Veil (0 pushes): Rup: npc, Rap: join' in ways[1] and 'Rup: share, Rap: npc' in ways[2]
   and '(later): Rap: npc' in ways[3], 'quest ways printed: ' + ' | '.join(ways))
ok(read_log.quest_ways([{'m': 'login'}]) == [], 'no quests taken: nothing printed')

# diag.partyMap (ns.PartySlots, Squad.lua): every mismatch is printed
import contextlib
import io
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    read_log.print_party_map({'partyMap': {'reason': 'roster', 'on': True, 'party': {'party1': 'Rip And', 'party2': 'Rup And'},
                                           'me': 'Rap And', 'unit': 'party1', 'lineUnit': 'party1',
                                           'leader': {'name': 'Rip And', 'unit': 'party1'},
                                           'ahead': {'name': 'Rup And', 'unit': 'party2', 'how': 'party', 'state': 'ok'},
                                           'macros': [{'name': 'WBX Follow', 'units': 'party1', 'who': 'Rip And', 'want': 'party2',
                                                       'wantWho': 'Rup And', 'ok': False},
                                                      {'name': 'WBX Assist', 'units': 'party1', 'who': 'Rip And', 'want': 'party1',
                                                       'wantWho': 'Rip And', 'ok': True}]},
                              'partyHist': ['1 login: Rip And, Rup And, -, - | unit party1 line party1 | mismatch 1']})
out = buf.getvalue()
ok('MISMATCH WBX Follow: uses party1 = Rip And, should use party2 = Rup And' in out and '2 WBX macro(s) with a party unit, 1 mismatch(es)' in out
   and 'party1=Rip And' in out and 'history: 1 login' in out and 'Assist' not in out.split('MISMATCH')[1], 'partyMap: mismatches printed: ' + out)

# WoWBoxerDB.wowheadSeen (Wowhead.lua WH.note): a link with a hash version WoWBoxer did not know
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    read_log.print_wowhead_seen({'wowheadSeen': [{'at': 1, 'char': 'Rip-And', 'version': 'vzzzzz', 'known': 'vgakgd',
                                                  'result': 'Mind Flay has 5 points, max 1', 'link': 'https://www.wowhead.com/x'}]})
    read_log.print_wowhead_seen({})
out = buf.getvalue()
ok('vzzzzz (WoWBoxer knows vgakgd): Mind Flay has 5 points, max 1' in out and out.count('-- Wowhead links') == 1, 'wowheadSeen printed: ' + out)

# diag.persistDiff (Persist.lua): choices that changed between logout and login without a click
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    read_log.print_persist({'persist': {'snap': {'a': '1', 'b': '2'}}, 'persistDiff': {'levelThen': 20, 'levelNow': 21, 'changed': [
        ['keyLines.WBX K2.wand', 'false', '-']]}})
    read_log.print_persist({'persist': {'snap': {'a': '1'}}, 'persistDiff': {'levelThen': 20, 'levelNow': 20, 'changed': []}})
out = buf.getvalue()
ok('PERSIST: 1 choice(s) changed since logout' in out and 'keyLines.WBX K2.wand: false -> -' in out
   and 'every choice as at logout (1 checked' in out, 'persistDiff printed: ' + out)

print('%d failed' % fails if fails else 'all passed')
sys.exit(1 if fails else 0)
