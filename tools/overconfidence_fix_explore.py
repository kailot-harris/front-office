"""Exploratory figures added after the independent review. Not in the rules; no setting is chosen here.
python tools/overconfidence_fix_explore.py <folder written by tools/overconfidence_fix_export.R>"""
import json, sys
import numpy as np, pandas as pd
from scipy.stats import norm
F = sys.argv[1]; SE = range(2020, 2025); ll = lambda p, y: -np.where(y == 1, np.log(p), np.log(1 - p))
g = pd.read_csv("docs/research/overconfidence_fix/games.csv"); g = g[~g.cup_final.astype(bool)].reset_index(drop=True)
g["gain"] = ll(g.p_now, g.y) - ll(g["update"], g.y); g["gain2"] = ll(g.p_now, g.y) - ll(g["shrink"], g.y)
fx = pd.concat([pd.read_csv(f"{F}/fix_{s}.csv") for s in SE]); fx = fx[fx.game_date == fx.as_of]
g = g.merge(fx.drop(columns=["season", "game_date"]), on="game_id", validate="one_to_one")
wk = pd.to_datetime(g.game_date); g["wk"] = (wk - wk.groupby(g.season).transform("min")).dt.days // 7
rng = np.random.default_rng(637); seasons = []
for s in SE:
    z = g[g.season == s]; w = pd.factorize(z.wk)[0]; t = pd.factorize(pd.concat([z.home, z["away"]]))[0]
    h, a = t[:len(z)], t[len(z):]; v = z.gain.to_numpy(); A, B = [], []
    for _ in range(2000):
        m = np.bincount(rng.integers(0, w.max() + 1, w.max() + 1), minlength=w.max() + 1)[w]; A.append(np.average(v, weights=m))
        m = np.bincount(rng.integers(0, t.max() + 1, t.max() + 1), minlength=t.max() + 1); B.append(np.average(v, weights=m[h] * m[a]))
    seasons.append(dict(season=s, games=len(z), gain=v.mean(), shrink_gain=z.gain2.mean(), week=list(np.quantile(A, [.025, .975])), team=list(np.quantile(B, [.025, .975])), weeks=int(w.max() + 1), teams=int(t.max() + 1)))
H = 2.4 * g.home_on + g.sched
weights = {w: float((ll(g.p_now, g.y) - ll(np.round(norm.cdf((g[f"gap_{w}"] + H) / g[f"sigma_{w}"]), 4), g.y)).mean()) for w in ("1.5", "3", "6", "12")}
json.dump(dict(seasons=seasons, weights=weights, gain=float(g.gain.mean())), open("docs/research/overconfidence_fix/exploratory.json", "w", newline="\n"), indent=1)
print(open("docs/research/overconfidence_fix/exploratory.json").read())
