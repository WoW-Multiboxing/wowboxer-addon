#!/usr/bin/env python3
"""Print what WoWBoxer saved in the game: the login diagnose, the debug log and the WBX macros the game stored.

Reads WTF\\Account\\*\\SavedVariables\\WoWBoxer.lua (decoded with real Lua via lupa) and every
WTF\\Account\\*\\<Realm>\\<Char>\\macros-cache.txt. Read-only. Usage:
  python tools/read_log.py [--client _classic_era_|_forever_] [--log N] [--json]
"""
import argparse
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fetch_client import GRID_X, GRID_Y, STEP, SNAP  # noqa: E402  (the same grid as the data)

WOW = r"C:\Program Files (x86)\World of Warcraft"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def forever_data():
    """WoWBoxer's Forever talent data source (datasrc/forever/blizzard-<build>.json, the newest build)."""
    files = sorted(glob.glob(os.path.join(ROOT, "datasrc", "forever", "blizzard-*.json")))
    return json.load(open(files[-1], encoding="utf-8")) if files else None


def cell(x, y):
    """(tree 0-2, row, column) of a C_Traits node position, or None when it is off the grid (parked)."""
    if not isinstance(x, (int, float)) or not isinstance(y, (int, float)):
        return None
    t = max([i for i, gx in enumerate(GRID_X) if x >= gx - STEP // 2] or [0])
    c = int(round((x - GRID_X[t]) / float(STEP))) + 1
    r = int(round((y - GRID_Y) / float(STEP))) + 1
    on = abs(x - (GRID_X[t] + (c - 1) * STEP)) <= SNAP and abs(y - (GRID_Y + (r - 1) * STEP)) <= SNAP
    return (t, r, c) if on and 1 <= c <= 4 and 1 <= r <= 7 else None


def compare_talent_tree(tree, data):
    """Differences between diag.talentTree (the live tree, C_Traits) and WoWBoxer's data. Returns (cls, lines, spent)."""
    nodes = [n for n in (tree.get("nodes") or []) if isinstance(n, dict)]
    live = {n.get("id"): n for n in nodes}
    cls = tree.get("cls")
    if cls not in (data.get("talents") or {}):  # older diag: the class whose node IDs match best
        cls = max(data["talents"], key=lambda c: sum(1 for x in data["talents"][c] if x["node"] in live))
    ours = {x["node"]: x for x in data["talents"][cls]}
    parked = {x["node"] for x in (data.get("parked") or {}).get(cls, [])}
    out, spent = [], [0, 0, 0]
    for nid, n in sorted(live.items(), key=lambda kv: (kv[1].get("y") or 0, kv[1].get("x") or 0)):
        where = cell(n.get("x"), n.get("y"))
        name = n.get("name") or "?"
        x = ours.get(nid)
        if not x:
            if nid in parked:
                if n.get("visible") is True or (n.get("spent") or 0) > 0:
                    out.append("%s (node %s): shown in game but parked off the grid in the data" % (name, nid))
                continue
            if where is None and n.get("visible") is not True:
                continue  # parked in game too
            out.append("%s (node %s): in the game at %s, not in WoWBoxer's data" % (name, nid, where and "tree %d row %d col %d" % (where[0] + 1, where[1], where[2])))
            continue
        if where:
            spent[where[0]] += n.get("spent") or 0
        if name != x["n"]:
            out.append("%s (node %s): the game calls it %r" % (x["n"], nid, name))
        if n.get("max") is not None and n.get("max") != x["m"]:
            out.append("%s: max rank %s in the game, %s in the data" % (x["n"], n.get("max"), x["m"]))
        if where and where != (x["t"], x["r"], x["c"]):
            out.append("%s: tree %d row %d col %d in the game, tree %d row %d col %d in the data" % (x["n"], where[0] + 1, where[1], where[2], x["t"] + 1, x["r"], x["c"]))
        if (n.get("spent") or 0) > x["m"]:
            out.append("%s: %s points spent, max %s" % (x["n"], n.get("spent"), x["m"]))
    for nid, x in ours.items():
        if nid not in live:
            out.append("%s (node %s): in the data, not in the game's tree" % (x["n"], nid))
    return cls, out, spent


def lua_to_py(v):
    if hasattr(v, "items"):
        d = {k: lua_to_py(x) for k, x in v.items()}
        if d and all(isinstance(k, int) for k in d) and sorted(d) == list(range(1, len(d) + 1)):
            return [d[i] for i in range(1, len(d) + 1)]
        return d
    return v


def load_sv(path):
    from lupa import lua51
    L = lua51.LuaRuntime(unpack_returned_tuples=True)
    env = L.eval("function(src) local f = assert(loadstring(src)); local e = {}; setfenv(f, e); f(); return e end")
    with open(path, encoding="utf-8", errors="replace") as fh:
        return lua_to_py(env(fh.read()))


def macros_cache(path):
    out, cur = [], None
    with open(path, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            line = line.rstrip("\r\n")
            if line.startswith("VER ") or line.startswith("MACRO "):
                parts = line.split('"')
                cur = {"name": parts[1] if len(parts) > 1 else "?", "body": [], "icon": parts[3] if len(parts) > 3 else None}
            elif line == "END" and cur:
                out.append(cur)
                cur = None
            elif cur is not None:
                cur["body"].append(line)
    return out


PROBE_RE = re.compile(r"^probe: t=([\d.]+) foci=(\S+) tip=(\S+) fit=(\d+) team=(\d+)(?: why=(.*))?$")


def probe_summary(log):
    """The last /wbx probe hover run, per second: tooltip owner changes, foci seen, bar fit and team panel calls."""
    start = None
    for i, e in enumerate(log):
        if str(e.get("m", "")).startswith("probe: hover start"):
            start = i
    if start is None:
        return []
    secs = {}
    for e in log[start + 1:]:
        m = PROBE_RE.match(str(e.get("m", "")))
        if not m:
            continue
        sec = int((float(m.group(1)) - 0.05) // 1)
        b = secs.setdefault(sec, {"n": 0, "tips": [], "foci": {}, "fit": 0, "team": 0, "why": {}})
        b["n"] += 1
        b["tips"].append(m.group(3))
        b["foci"][m.group(2)] = b["foci"].get(m.group(2), 0) + 1
        b["fit"] += int(m.group(4))
        b["team"] += int(m.group(5))
        for w in (m.group(6) or "").split(";"):
            if w:
                b["why"][w] = b["why"].get(w, 0) + 1
    out = ["=== hover probe (per second)"]
    for sec in sorted(secs):
        b = secs[sec]
        changes = sum(1 for x, y in zip(b["tips"], b["tips"][1:]) if x != y)
        foci = ", ".join(f"{k} x{v}" for k, v in sorted(b["foci"].items(), key=lambda kv: -kv[1]))
        why = ", ".join(f"{k} x{v}" for k, v in b["why"].items()) or "-"
        out.append(f"   s{sec}: {b['n']} samples, tooltip changed {changes}x ({' '.join(dict.fromkeys(b['tips']))}), "
                   f"bar fit {b['fit']}/s, team panel {b['team']}/s; why: {why}")
        out.append(f"        foci: {foci}")
    return out


WAY_RE = re.compile(r"^auto: (?:quest|share) (.+) \((\d+ push(?:es)?|later)\) \u2013 (.+)$")


def quest_ways(log, last=40):
    """Leader takes, squad hands in first: per quest and follower which way it came (share, npc, join), from the leader's
    log lines. "later" = it came after the quest's own line. Old builds wrote "got it" / "took it from the quest giver"."""
    out = []
    for e in log:
        m = WAY_RE.match(str(e.get("m", "")))
        if m:
            ways = m.group(3).replace("got it", "share").replace("took it from the quest giver", "npc")
            ways = ways.replace("didn't get it", "NOT RECEIVED")
            out.append(f"   {e.get('t')} {e.get('c')} {m.group(1)} ({m.group(2)}): {ways}")
    return ["=== quests, which way each follower got them"] + out[-last:] if out else []


def print_persist(d):
    """diag.persistDiff (Persist.lua): this character's choices at the last logout compared at this login. Any line is a
    choice (extra lines, own macros, targeting, kept-off-bars, a WBX macro's button or key) that changed without a click."""
    pd = d.get("persistDiff")
    snap = (d.get("persist") or {}).get("snap") if isinstance(d.get("persist"), dict) else None
    if not isinstance(pd, dict):
        if isinstance(snap, dict):
            print(f"   persist: {len(snap)} choice(s) kept at logout; compared at the next login")
        return
    if pd.get("error"):
        print(f"   persist: error {pd.get('error')}")
        return
    ch = pd.get("changed") or []
    if isinstance(ch, dict):
        ch = [ch[k] for k in sorted(ch)]
    lv = f"level {pd.get('levelThen')} -> {pd.get('levelNow')}"
    if not ch:
        print(f"   persist: every choice as at logout ({len(snap or {})} checked, {lv})")
        return
    print(f"   PERSIST: {len(ch)} choice(s) changed since logout without a click ({lv}):")
    for x in ch[:40]:
        if isinstance(x, dict):
            x = [x[k] for k in sorted(x)]
        if isinstance(x, (list, tuple)) and len(x) >= 3:
            print(f"     {x[0]}: {x[1]} -> {x[2]}")


def print_party_map(d):
    """diag.partyMap (ns.PartySlots, Squad.lua): who party1-4 are and where each WBX squad macro points; every mismatch."""
    pm = d.get("partyMap")
    if not isinstance(pm, dict):
        return
    if pm.get("error"):
        print(f"   partyMap: error {pm.get('error')}")
        return
    party = pm.get("party") or {}
    order = ", ".join(f"{u}={party.get(u, '-')}" for u in ("party1", "party2", "party3", "party4"))
    print(f"   partyMap ({pm.get('reason') or 'login'}, keep party slots {'on' if pm.get('on') else 'off'}): {order}")
    ld, ah = pm.get("leader") or {}, pm.get("ahead") or {}
    print(f"     me {pm.get('me')} unit {pm.get('unit')} line {pm.get('lineUnit')}; leader {ld.get('name')} is {ld.get('unit')}; "
          f"ahead {ah.get('name')} is {ah.get('unit')} ({ah.get('how')}, {ah.get('state')})")
    macros = pm.get("macros") or []
    if isinstance(macros, dict):
        macros = [macros[k] for k in sorted(macros)]
    bad = 0
    for e in macros:
        if not isinstance(e, dict):
            continue
        if e.get("ok") is False:
            bad += 1
            print(f"     MISMATCH {e.get('name')}: uses {e.get('units')} = {e.get('who')}, should use {e.get('want')} = {e.get('wantWho')}")
    print(f"     {len(macros)} WBX macro(s) with a party unit, {bad} mismatch(es)")
    hist = d.get("partyHist") or []
    if isinstance(hist, dict):
        hist = [hist[k] for k in sorted(hist)]
    for h in hist[-6:]:
        print(f"     history: {h}")


def print_wowhead_seen(data):
    """WoWBoxerDB.wowheadSeen (Wowhead.lua WH.note): talent links with a hash version WoWBoxer did not know."""
    seen = data.get("wowheadSeen") or []
    if isinstance(seen, dict):
        seen = [seen[k] for k in sorted(seen)]
    if not seen:
        return
    print(f"-- Wowhead links with an unknown hash version ({len(seen)}; update vendor/wowhead with tools/wowhead_forever.js)")
    for e in seen:
        if isinstance(e, dict):
            print(f"   {e.get('at')} {e.get('char')}: {e.get('version')} (WoWBoxer knows {e.get('known')}): {e.get('result')}")
            print(f"     {e.get('link')}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--client", default="_classic_era_")
    ap.add_argument("--log", type=int, default=30)
    ap.add_argument("--json", action="store_true", help="dump the full diagnose as JSON")
    a = ap.parse_args()
    wtf = os.path.join(WOW, a.client, "WTF", "Account")
    found = False
    for sv in sorted(glob.glob(os.path.join(wtf, "*", "SavedVariables", "WoWBoxer.lua"))):
        found = True
        acc = sv.split(os.sep)[-3]
        print(f"=== {acc}  ({sv}, {os.path.getmtime(sv):.0f})")
        data = load_sv(sv).get("WoWBoxerDB") or {}
        for char, d in (data.get("diag") or {}).items():
            if a.json:
                print(json.dumps(d, indent=1, sort_keys=True, default=str))
                continue
            p, m = d.get("probe", {}), d.get("member") or {}
            missing_api = sorted(k for k, v in (p.get("api") or {}).items() if v == "missing")
            print(f"-- {char}: {p.get('game')} toc {p.get('interface')} build {p.get('build')} spellbook={p.get('spellbook')}"
                  f" macros max {p.get('maxAccount')}/{p.get('maxCharacter')}")
            print(f"   WoWBoxer {d.get('build') or '-'}")
            print(f"   missing API: {', '.join(missing_api) or '-'}")
            print(f"   player {d.get('player')}")
            if d.get("error"):
                print(f"   compute: {d['error']}")
            else:
                print(f"   member {m}")
                mc = d.get("macros") or {}
                print(f"   macros {mc.get('counts')} free={mc.get('free')} unused={mc.get('unused')}")
                for it in mc.get("items") or []:
                    print(f"     {it}")
                print(f"   bars {(d.get('bars') or {}).get('counts')}")
                for it in (d.get("bars") or {}).get("items") or []:
                    print(f"     {it}")
                print(f"   not in spellbook: {d.get('missing')}")
            print(f"   cvars { {k: (v.get('cur'), v.get('want'), v.get('status')) for k, v in (d.get('cvars') or {}).items()} }")
            print(f"   addons {d.get('addons')}  party {d.get('party')} focus {d.get('focus')}")
            print_party_map(d)
            print_persist(d)
            if d.get("strip"):
                print(f"   strip {d.get('strip')}")
            if d.get("team"):
                print(f"   team {d.get('team')}")
            if d.get("ui"):
                print(f"   ui {d.get('ui')}")
            if d.get("fly"):
                print(f"   fly {d.get('fly')}")
            if d.get("talents"):
                print(f"   talents {d.get('talents')}")
            tt = d.get("talentTree")
            if isinstance(tt, dict) and tt.get("nodes"):
                fd = forever_data()
                if fd:
                    cls, diff, spent = compare_talent_tree(tt, fd)
                    print(f"   talent tree (C_Traits, {len(tt['nodes'])} nodes) vs data build {fd.get('build')}: {cls}, "
                          f"spent {spent[0]}/{spent[1]}/{spent[2]}, {len(diff)} difference(s)")
                    for line in diff:
                        print(f"     {line}")
            elif isinstance(tt, dict) and tt.get("error"):
                print(f"   talent tree: error {tt.get('error')}")
            if "extraSpells" in d:
                ex = d.get("extraSpells") or []
                print(f"   spellbook spells not in the data: {len(ex) if isinstance(ex, list) else ex}")
                for it in (ex if isinstance(ex, list) else []):
                    print(f"     {it.get('name')} id {it.get('id')} {it.get('rank') or ''} {('level ' + str(it.get('level'))) if it.get('level') else ''}"
                          f"{' (future)' if it.get('future') else ''}")
            sl = d.get("spellbookLines")
            if isinstance(sl, list):
                print(f"   spellbook skill lines: {len(sl)}")
                for ln in sl:
                    if isinstance(ln, dict):
                        print(f"     {ln.get('i')} {ln.get('name')!r} offSpecID {ln.get('offSpecID')} shouldHide {ln.get('shouldHide')} "
                              f"items {ln.get('items')} passive {ln.get('passive')} future {ln.get('future')}"
                              f"{(' SKIPPED ' + str(ln.get('skipped'))) if ln.get('skipped') else ''}")
                        if ln.get("spells"):
                            print(f"        {ln.get('spells')}")
            ts = d.get("talentSpells")
            if isinstance(ts, dict) and isinstance(ts.get("spells"), list):
                print(f"   talent spells ({ts.get('source')}): {len(ts['spells'])}")
                for it in ts["spells"]:
                    print(f"     {it.get('talent')} -> {it.get('name')} id {it.get('id')}"
                          f"{(' (override of ' + str(it.get('base')) + ')') if it.get('base') else ''} rank {it.get('rank')}: {it.get('shown')}")
            elif isinstance(ts, dict) and ts.get("error"):
                print(f"   talent spells: error {ts.get('error')}")
            ga = d.get("gather")
            if isinstance(ga, dict) and not ga.get("error"):
                pr, st, nr = ga.get("probe") or {}, ga.get("stats") or {}, ga.get("near") or {}
                prof = ga.get("professions") or {}
                print(f"   gather: on {ga.get('on')} soft target {'on' if ga.get('softOn') else 'off'}; probe {pr}")
                print(f"     professions herb={prof.get('herb')} mine={prof.get('mine')}; soft interact saw herbs {nr.get('H')}, veins {nr.get('O')}, "
                      f"other {nr.get('other')}; found near {st.get('near')}, gathered {st.get('gathered')}, hover {st.get('hover')}; "
                      f"sent {st.get('sent')}, received {st.get('received')}, dropped {st.get('dropped')}; live {ga.get('live')}, known {ga.get('spots')}"
                      f"{('; no data from ' + ', '.join(ga.get('silent'))) if ga.get('silent') else ''}")
                if not prof.get('herb') and nr.get('H'):
                    print("     -> AFKLAR answered: soft interact sees herbs WITHOUT Herbalism on this character")
            elif isinstance(ga, dict):
                print(f"   gather: error {ga.get('error')}")
            lo = d.get("loot")
            if isinstance(lo, dict):
                print(f"   loot panel: {'on' if lo.get('on') else 'off'}{' (leader)' if lo.get('leader') else ''}; waiting {lo.get('waiting')}, "
                      f"quest {lo.get('quest')}; api {lo.get('api')}{' error ' + str(lo.get('error')) if lo.get('error') else ''}")
                wh = lo.get("why") if isinstance(lo.get("why"), dict) else {}
                if wh:
                    print("     " + ", ".join(f"{k} {wh[k]}" for k in sorted(wh)))
                if wh.get("inst.lootYes"):
                    print("     -> AFKLAR answered: UNIT_LOOT's GUID is readable inside an instance")
                elif wh.get("inst.lootSecret"):
                    print("     -> AFKLAR answered: UNIT_LOOT's GUID is SECRET inside an instance")
            fl = (d.get("equip") or {}).get("flb") if isinstance(d.get("equip"), dict) else None
            if isinstance(fl, dict) and fl.get("error"):
                print(f"   equip.flb: error {fl.get('error')}")
            elif isinstance(fl, dict):
                lines = fl.get("lines") or []
                if isinstance(lines, dict):
                    lines = [lines[k] for k in sorted(lines)]
                ls = ", ".join(f"{i + 1}={(l or {}).get('spec')}" for i, l in enumerate(lines)) or "-"
                print(f"   equip.flb: present {fl.get('present')} api {fl.get('api')} ({fl.get('state')}), judge {fl.get('judge')}, "
                      f"FLB main {fl.get('main')}/{fl.get('setup')}, lines {ls}; spec for gear {fl.get('chosen')}"
                      f"{' (picked)' if fl.get('picked') else ' (suggested)'}, suggested {fl.get('suggested')}, role {fl.get('role')}, line {fl.get('line')}")
                if fl.get("mismatch"):
                    print(f"     MISMATCH ({fl.get('kind')}): {fl.get('mismatch')}")
                if fl.get("note"):
                    print(f"     note: {fl.get('note')}")
                dec = fl.get("decisions") or []
                if isinstance(dec, dict):
                    dec = [dec[k] for k in sorted(dec)]
                for x in dec[:20]:
                    print(f"     {x.get('item')}: gain {x.get('gain')} line {x.get('line')} -> {x.get('result')}")
            au = d.get("auto") if isinstance(d.get("auto"), dict) else {}
            if "abandonHooks" in au:
                hk = au.get("abandonHooks") or {}
                found = [k for k, v in (hk.items() if isinstance(hk, dict) else []) if v]
                print(f"   abandon together: {au.get('abandonMode')}, hooks {', '.join(sorted(found)) or 'none'}")
            for k in ("binds", "seqCheck", "cvarProbe"):
                if d.get(k):
                    print(f"   {k} {d.get(k)}")
            lay = d.get("layout")
            if lay:
                print(f"   layout audit: {lay.get('count')} finding(s), scale {lay.get('scale')}, {lay.get('game')}")
                for it in lay.get("items") or []:
                    print(f"     [{it.get('tab')}] {it.get('kind')}: {it.get('text')!r} needs {it.get('need')} has {it.get('have')}")
        print_wowhead_seen(data)
        log = data.get("log") or []
        print(f"-- log (last {a.log} of {len(log)})")
        for e in log[-a.log:]:
            print(f"   {e.get('t')} {e.get('c')} {e.get('l')}: {e.get('m')}")
        for line in quest_ways(log):
            print(line)
        for line in probe_summary(log):
            print(line)
    if not found:
        print(f"No WoWBoxer.lua under {wtf} yet (log in with the addon enabled, then /reload).")
    # taint: lines that name WoWBoxer in Logs\taint.log (after /console taintLog 1)
    taint = os.path.join(WOW, a.client, "Logs", "taint.log")
    if os.path.exists(taint):
        with open(taint, encoding="utf-8", errors="replace") as fh:
            hits = [l.rstrip() for l in fh if "WoWBoxer" in l]
        print(f"=== taint.log: {len(hits)} line(s) naming WoWBoxer")
        for l in hits[-15:]:
            print(f"   {l}")
    for mc in sorted(glob.glob(os.path.join(wtf, "*", "*", "*", "macros-cache.txt"))):
        wbx = [x for x in macros_cache(mc) if x["name"].startswith("WBX")]
        if wbx:
            print(f"=== WBX macros in {os.path.relpath(mc, wtf)}")
            for x in wbx:
                icon = f" [{x['icon']}]" if x.get("icon") else ""
                print(f"   {x['name']}{icon}: " + " | ".join(x["body"]))
    # keys that press a WBX macro directly (the game's own binding file per character)
    for bc in sorted(glob.glob(os.path.join(wtf, "*", "*", "*", "bindings-cache.wtf"))):
        with open(bc, encoding="utf-8", errors="replace") as fh:
            hits = [l.strip() for l in fh if "MACRO WBX" in l]
        if hits:
            print(f"=== direct WBX keybinds in {os.path.relpath(bc, wtf)}: " + "; ".join(hits))
    return 0


if __name__ == "__main__":
    sys.exit(main())
