"""Second derivation of the overconfidence figures (issue 637). Shares no function with the R scorer.
python tools/overconfidence_second.py <raw forecasts csv> <schedule folder> <results.json>"""
import json, sys
import numpy as np, pandas as pd

raw, sched, res = sys.argv[1:4]
f = pd.read_csv(raw, dtype={"game_id": str})
f = f[f.game_date.astype(str) == f.as_of.astype(str)]
parts = []
for s in range(2019, 2025):
    g = pd.read_parquet(f"{sched}/nba_schedule_{s}.parquet")
    g["game_id"] = g.game_id.astype(str)
    parts.append(g[["game_id", "home_id", "away_id", "home_name", "away_name", "home_score", "away_score", "type_abbreviation"]])
g = pd.concat(parts).drop_duplicates("game_id")
d = f.merge(g, on="game_id", how="left", validate="one_to_one")
assert d.home_score.notna().all()
print("rows", len(d), "| side mismatches", int(((d.home_team != d.home_name) | (d.away_team != d.away_name)).sum()))
d = d[d.type_abbreviation != "CC"].reset_index(drop=True)
p = d.predicted_home_win_prob.to_numpy(float); y = (d.home_score.astype(int) > d.away_score.astype(int)).to_numpy(float)
x = np.log(p / (1 - p))

def slope(x, y, w):
    X = np.column_stack([np.ones_like(x), x]); b = np.zeros(2)
    for _ in range(50):
        m = 1 / (1 + np.exp(-X @ b)); H = (X * (w * m * (1 - m))[:, None]).T @ X
        s = np.linalg.solve(H, X.T @ (w * (y - m))); b += s
        if abs(s).max() < 1e-10: break
    return b[1]

one = np.ones(len(d)); R = json.load(open(res))
main = {(r["stat"], r["block"]): r for r in R["intervals"] if r["check"] == "main"}
est = slope(x, y, one); print(f"slope {est:.6f}  R {main[('slope','week')]['est']:.6f}")
ll = -(y * np.log(p) + (1 - y) * np.log(1 - p)); print(f"log-loss {ll.mean():.6f}  R {R['parts'][0]['log_loss']:.6f}")
rng = np.random.default_rng(1); dt = pd.to_datetime(d.game_date); iso = dt.dt.isocalendar()
wk = pd.factorize(d.season.astype(str) + "-" + iso.year.astype(str) + "-" + iso.week.astype(str))[0]
ts = pd.factorize(np.concatenate([d.season.astype(str) + "-" + d.home_id.astype(str), d.season.astype(str) + "-" + d.away_id.astype(str)]))[0]
h, a = ts[:len(d)], ts[len(d):]
for name, k in (("week", wk.max() + 1), ("team_season", ts.max() + 1)):
    v = []
    for _ in range(2000):
        n = np.bincount(rng.integers(0, k, k), minlength=k).astype(float)
        v.append(slope(x, y, n[wk] if name == "week" else n[h] * n[a]))
    lo, hi = np.quantile(v, [.025, .975]); r = main[("slope", name)]
    print(f"{name} ({k} blocks) {lo:.3f} to {hi:.3f}  R {r['lo']:.3f} to {r['hi']:.3f}")
for s, q in d.groupby("season"):
    i = q.index.to_numpy(); r = next(z for z in R["by_season"] if z["part"].startswith(str(s - 1)))
    print(s, f"slope {slope(x[i], y[i], one[i]):.4f}  R {r['slope']:.4f}")
print("plain counts: forecast home chance, games, average forecast, home wins")
for lo in np.arange(0, 1, .1):
    i = (p >= lo) & (p < lo + .1)
    if i.any(): print(f"{lo:.1f}-{lo+.1:.1f}  {i.sum():5d}  {p[i].mean():.3f}  {int(y[i].sum())} ({y[i].mean():.3f})")
fav = np.where(p >= .5, y, 1 - y); print(f"favorites: expected {np.maximum(p,1-p).mean():.3f}, won {int(fav.sum())} of {len(d)} ({fav.mean():.3f})")
