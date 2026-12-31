"""Exploratory figures asked for by the independent review, after the result was seen. Not in the rules; they change no verdict.
python tools/overconfidence_holdout_explore.py <folder written by tools/overconfidence_holdout_export.R>"""
import json, sys
import numpy as np, pandas as pd
from scipy.optimize import minimize
from scipy.stats import norm
F = sys.argv[1]; D = "docs/research/overconfidence_holdout/"
ll = lambda p, y: -np.where(y == 1, np.log(p), np.log(1 - p))
def slope(p, y):
    x = np.log(p / (1 - p)).to_numpy(); s = 2 * y.to_numpy() - 1
    return float(minimize(lambda b: np.logaddexp(0, -s * (b[0] + b[1] * x)).sum(), [0, 1], method="BFGS").x[1])
g = pd.read_csv(D + "games.csv"); g = g[~g.cup_final.astype(bool)].reset_index(drop=True)
g["gain"] = ll(g.p_now, g.y) - ll(g.p_update, g.y)
f = pd.concat([pd.read_csv(f"{F}/fix_{s}.csv") for s in (2025, 2026)]); f = f[f.game_date == f.as_of]
g = g.merge(f.drop(columns=["season", "game_date"]), on="game_id", validate="one_to_one"); assert len(g) == 2460
H = 2.4 * g.home_on + g.sched; P = lambda m, s: np.round(norm.cdf((m + H) / s), 4).clip(.0001, .9999)
g["a_now"] = P(g.gap + g.dl, g.sigma); g["a_fix"] = P(g.gap_12 + g.dl_12, g.sigma_12)
out = dict(seasons=[], teams={}, months={})
for s, z in g.groupby("season"):
    r = z.y.mean()
    out["seasons"].append(dict(season=int(s), home_rate=r, home_rate_log_loss=float(ll(np.full(len(z), r), z.y).mean()), now_log_loss=float(ll(z.p_now, z.y).mean()),
        appeared_gain=float((ll(z.a_now, z.y) - ll(z.a_fix, z.y)).mean()), appeared_slope_now=slope(z.a_now, z.y), appeared_slope_fix=slope(z.a_fix, z.y)))
out["appeared_gain"] = float((ll(g.a_now, g.y) - ll(g.a_fix, g.y)).mean())
h, a = g.season.astype(str) + " " + g.home, g.season.astype(str) + " " + g.away
t = pd.concat([pd.Series(g.gain.values, h), pd.Series(g.gain.values, a)]).groupby(level=0).sum().sort_values(ascending=False)
out["teams"] = dict(total=len(t), gaining=int((t > 0).sum()), top=list(t.index[:5]), left={str(k): float(g.gain[~(h.isin(t.index[:k]) | a.isin(t.index[:k]))].mean()) for k in (3, 5, 10)})
m = g.groupby(g.game_date.str[:7]).gain.mean(); out["months"] = dict(total=len(m), gaining=int((m > 0).sum()), gain=m.to_dict())
json.dump(out, open(D + "exploratory.json", "w", newline="\n"), indent=1); print(json.dumps(out, indent=1))
