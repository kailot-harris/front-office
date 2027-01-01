"""Issue 676, second derivation. Shares only the box-score loader (hp_clean_box(), through --box, a CSV of season,
game_id, date, id, min) with the study; own join, nights, eligibility, rates, shuffle and Benjamini-Hochberg.
(a) the 40th tested night of 2025-26, all ten views; (b) headline counts recounted from the committed CSVs.
Usage: python tools/wpa_change_board_rederive.py --box=<csv> --wpa=<folder> --skip=<cup final id> --dir=docs/research
       --tests=<CSV of the study's real tests: night, stat, n, id, change, p>
Writes wpa_change_board_rederive.json. Run under the shared compute lock."""
import csv, glob, json, os, sys
from collections import defaultdict
from datetime import date, timedelta
from math import isclose
import numpy as np

arg = {a[2:].split('=', 1)[0]: a.split('=', 1)[1] for a in sys.argv[1:]}
OUT = arg['dir'] + '/wpa_change_board_'
wpa = {}
for f in glob.glob(arg['wpa'] + '/*.json'):
    g = json.load(open(f, encoding='utf-8'))
    for p in g['players']:
        wpa[(str(g['game_id']), str(p['player_id']))] = (p['wpa_total'], p['wpa_neutral_total'])
games, by_date = defaultdict(list), defaultdict(set)
for r in csv.DictReader(open(arg['box'], encoding='utf-8')):
    if r['game_id'] == arg['skip']:
        continue
    d = date.fromisoformat(r['date']); by_date[d].add(r['game_id'])
    w = wpa.get((r['game_id'], r['id']))
    if w:
        games[r['id']].append((d, r['game_id'], float(r['min']), w[0], w[1]))
for v in games.values():
    v.sort(key=lambda x: (x[0], x[1]))
nights, n = [], 0
for d in sorted(by_date):
    n += len(by_date[d])
    if n >= 150:
        nights.append(d)

def tested(night, w):
    out = []
    for pid, v in games.items():
        v = [x for x in v if x[0] <= night]
        if len(v) < w + 10 or (night - v[-1][0]).days > 14:
            continue
        m = np.array([x[2] for x in v])
        if m[-w:].mean() >= 15 and m[:-w].mean() >= 15:
            out.append((pid, v))
    return out

rng = np.random.default_rng(676)
def pvalue(x, m, w):
    def stat(X, M):
        a, b = X[..., :w].sum(-1), M[..., :w].sum(-1)
        return np.abs(a / b - (X.sum(-1) - a) / (M.sum(-1) - b))
    obs = stat(x[::-1], m[::-1])
    def run(B):
        hits = 0
        for s in range(0, B, 5000):
            k = min(5000, B - s); ix = np.argsort(rng.random((k, len(x))), axis=1)
            hits += int((stat(x[ix], m[ix]) >= obs * (1 - 1e-9)).sum())
        return (1 + hits) / (1 + B)
    p = run(2000)
    return run(200000) if p < 0.01 else p

def bh(p):
    m, o, keep = len(p), sorted(range(len(p)), key=lambda i: p[i]), 0
    for r, i in enumerate(o, 1):
        if p[i] <= 0.10 * r / m:
            keep = r
    return set(o[:keep])

own = [t for t in nights if tested(t, 5)]
night = own[39]
listed = list(csv.DictReader(open(OUT + 'listed.csv', encoding='utf-8')))
nightly = list(csv.DictReader(open(OUT + 'nightly.csv', encoding='utf-8')))
study_p = {(r['stat'], int(r['n']), r['id']): r for r in csv.DictReader(open(arg['tests'], encoding='utf-8')) if r['night'] == str(night)}
views, worst_change, worst_p = [], 0, 0
for col, stat in ((3, 'wpa_raw'), (4, 'wpa_neutral')):
    for w in (5, 9, 18, 25, 30):
        T = tested(night, w); ps, ch = [], []
        for pid, v in T:
            x, m = np.array([g[col] for g in v]), np.array([g[2] for g in v])
            ps.append(pvalue(x, m, w)); ch.append(36 * (x[-w:].sum() / m[-w:].sum() - x[:-w].sum() / m[:-w].sum()))
        mine = {T[i][0] for i in bh(ps)}
        theirs = {r['id'] for r in listed if r['season'] == '2025-26' and r['run'] == 'real' and r['stat'] == stat and int(r['n']) == w and r['night'] == str(night)}
        st = {k[2]: r for k, r in study_p.items() if k[0] == stat and k[1] == w}
        same = set(st) == {t[0] for t in T}
        if same:
            for (pid, _), p, c in zip(T, ps, ch):
                q = float(st[pid]['p']); se = (max(p * (1 - p), 1e-6) * sum(1 / (200000 if z < 0.01 else 2000) for z in (p, q))) ** .5
                worst_change = max(worst_change, abs(c - float(st[pid]['change']))); worst_p = max(worst_p, abs(p - q) / se)
        views.append(dict(stat=stat, window=w, tested=len(T), tested_study=len(st), same_players=same, listed=len(mine), listed_study=len(theirs), same_listed=mine == theirs, smallest_p=min(ps) if ps else None))

res = json.load(open(OUT + 'results.json', encoding='utf-8'))
bad = 0; checked = 0
for season, S in res['seasons'].items():
    for v in S['views']:
        key = (v['stat'], str(v['window']))
        L = [r for r in listed if r['season'] == season and (r['stat'], r['n']) == key]
        N = [r for r in nightly if r['season'] == season and (r['stat'], r['n']) == key]
        nt = len({r['night'] for r in N if r['run'] == 'real' and int(r['tested']) > 0})
        for run, q in v['runs'].items():
            z = [r for r in L if r['run'] == run]
            first = {(r['id'], float(r['change']) > 0) for r in z}
            mine = (len(z), len({r['id'] for r in z}), len(first), sum(int(r['listed']) for r in N if r['run'] == run))
            checked += 4; bad += sum(a != b for a, b in zip(mine, (q['listings'], q['players'], q['first_listings'], q['listings'])))
        R, C = v['runs']['real']['listings'], v['runs']['fixden']['listings']
        ok = (C == 0 or R / C >= 4) and R * 53 >= 10 * nt
        checked += 4; bad += (nt != v['nights_tested']) + (R != v['real']) + (C != v['chance']) + ((ok if nt else None) != {'fail': False, 'not tested': None}.get(v['result'], True))
        bad += not isclose(v['floor_scaled'], 10 * nt / 53, abs_tol=1e-5)
        checked += 1
out = dict(night=str(night), night_number=40, nights=len(nights), nights_study=res['seasons']['2025-26']['nights'], views=views, views_same_players=sum(v['same_players'] for v in views),
           views_same_listed=sum(v['same_listed'] for v in views), largest_change_gap=worst_change, largest_p_gap_in_standard_errors=worst_p, recounted=checked, recount_differs=bad)
json.dump(out, open(OUT + 'rederive.json', 'w', newline='\n'), indent=1)
print(json.dumps(out, indent=1))
