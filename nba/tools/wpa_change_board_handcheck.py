"""Issue 676: prints the games behind each hand-check row for a reader (field values only, no play text).
Every 2025-26 real first listing if 100 or fewer, otherwise 30 drawn with seed 676. Reads the raw box CSV and the
per-game files itself. The verdicts go into docs/research/wpa_change_board_handcheck.csv by hand.
Usage: python tools/wpa_change_board_handcheck.py --box=<raw box csv> --wpa=<folder> --skip=<cup final id>"""
import csv, json, os, random, sys
arg = {a[2:].split('=', 1)[0]: a.split('=', 1)[1] for a in sys.argv[1:]}
F = [r for r in csv.DictReader(open('docs/research/wpa_change_board_first.csv', encoding='utf-8')) if r['season'] == '2025-26' and r['run'] == 'real']
total = len(F)
if total > 100:
    random.seed(676); F = [F[i] for i in sorted(random.sample(range(total), 30))]
rows = {}
for r in csv.DictReader(open(arg['box'], encoding='utf-8')):
    rows.setdefault(r['athlete_id'], []).append(r)
print(total, 'first listings,', len(F), 'to read')
for r in F:
    key = 'wpa_total' if r['stat'] == 'wpa_raw' else 'wpa_neutral_total'; n = int(r['n']); G = []; out = []
    for b in sorted(rows[r['id']], key=lambda b: (b['game_date'], b['game_id'])):
        if b['game_date'] > r['night']:
            continue
        f = f"{arg['wpa']}/{b['game_id']}.json"
        p = [p for p in json.load(open(f, encoding='utf-8'))['players'] if str(p['player_id']) == r['id']] if os.path.exists(f) else []
        m = b['minutes']
        if b['season_type'] != '2' or b['game_id'] == arg['skip'] or not p or m in ('', 'NA', '0'):
            out.append((b['game_date'], b['season_type'], m, 'figure' if p else 'no figure')); continue
        G.append((b['game_date'], float(m), p[0][key]))
    a, e = G[-n:], G[:-n]; rate = lambda g: 36 * sum(x[2] for x in g) / sum(x[1] for x in g)
    print(f"\n{r['name']} {r['id']} | {r['stat']} last {n} | night {r['night']} | listed {r['direction']} recent {float(r['recent']):.4f} earlier {float(r['earlier']):.4f} games {r['games']} p {float(r['p']):.6f}")
    print(f"  from raw rows: recent {rate(a):.4f} earlier {rate(e):.4f} games {len(G)}; minutes {sum(x[1] for x in a)/n:.1f} and {sum(x[1] for x in e)/len(e):.1f}; left out: {out}")
    print('  recent :', ' '.join(f"{x[0][5:]}:{x[1]:.0f}m:{x[2]:+.3f}" for x in a)); print('  earlier:', ' '.join(f"{x[2]:+.3f}" for x in e))
    if r['next_level'] not in ('', 'NA'):
        print('  next 5 level', round(float(r['next_level']), 4), 'held', r['held'])
