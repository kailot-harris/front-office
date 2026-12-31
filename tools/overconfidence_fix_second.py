"""Second derivation of the overconfidence fix test. Shares no function with the R code.
python tools/overconfidence_fix_second.py <folder written by tools/overconfidence_fix_export.R>
Shared inputs: raw box scores, schedule, rosters of five dates per season, the four stored ratings and the travel/rest figure."""
import json, sys
import numpy as np, pandas as pd
from scipy.optimize import minimize
from scipy.stats import norm
F = sys.argv[1]; R = json.load(open("docs/research/overconfidence_fix/results.json")); W = np.array([.35, .25, .2, .2]); bad = 0
def check(name, a, b, tol):
    global bad; d = float(np.max(np.abs(np.asarray(a, float) - np.asarray(b, float)))); bad += d > tol
    print(f"{'ok ' if d <= tol else 'BAD'} {name}: largest difference {d:.2g} (allowed {tol:g})")
r2 = lambda v: np.round(np.asarray(v, float) + 0.0, 2)
fx = pd.concat([pd.read_csv(f"{F}/fix_{s}.csv") for s in range(2019, 2025)]); sc = pd.concat([pd.read_csv(f"{F}/sched_{s}.csv").assign(season=s) for s in range(2019, 2025)])
STAT = {"points": .55, "rebounds": .6, "assists": 1.1, "steals": 1.4, "blocks": 1.2, "turnovers": -1.25}

# 1. new player and team ratings from raw box scores; "played before" is decided by the schedule date of the game id
for w in (12, 3):
    worst = []; worst_dl = []
    for s in range(2019, 2025):
        B = {y: pd.read_csv(f"{F}/box_{y}.csv", low_memory=False) for y in range(s - 3, s + 1)}; S = sc[sc.season == s]; ros = pd.read_csv(f"{F}/roster_{s}.csv"); day = dict(zip(S.game_id, S.game_date))
        for D, ro in ros.groupby("date"):
            c = B[s]; c = c[(c.season_type == 2) & c.game_id.isin(S.game_id)]
            def ratings(new):
                b = pd.concat([B[s - 3], B[s - 2], B[s - 1]] + ([c[c.game_id.map(day) < D]] if new else [])); b = b[b.minutes > 8].copy()
                b["w"] = np.where(b.season == s, w, np.where(b.season >= s - 2, 1.5, 1.0)); b["pm"] = pd.to_numeric(b.plus_minus, errors="coerce").fillna(0)
                b["score"] = sum(k * b[c0].fillna(0) for c0, k in STAT.items())
                g = pd.DataFrame({"wm": (b.w * b.minutes).groupby(b.athlete_id).sum(), "s": (b.w * b.score).groupby(b.athlete_id).sum(), "p": (b.w * b.pm).groupby(b.athlete_id).sum(),
                                  "tm": b.groupby("athlete_id").minutes.sum(), "am": b.groupby("athlete_id").minutes.mean(), "nm": b.groupby("athlete_id").athlete_display_name.last()})
                g = g[g.tm >= 200]; a = 36 * g.s / g.wm; p = 36 * g.p / g.wm; a -= np.average(a, weights=g.tm); p -= np.average(p, weights=g.tm)
                g["bpm"] = r2((.5 * a + .5 * p * g.tm / (g.tm + 500)).clip(-5, 12)); return g
            def team(g, ids, names):
                by = {n: i for i, n in reversed(list(zip(g.index, g.nm)))}
                q = [(g.bpm[i], g.am[i]) if i in g.index else (g.bpm[by[n]], g.am[by[n]]) if n in by else (-2., 15.) for i, n in zip(ids, names)]
                q = np.array(sorted(q, key=lambda z: -z[1] * (z[0] + 5.5))[:9]); return float(r2(np.clip(5 * (q[:, 0] * q[:, 1]).sum() / q[:, 1].sum(), -10.5, 14)))
            G1, G0 = ratings(True), ratings(False)
            new, old = ({t: team(g, z.player_id, z.player_name) for t, z in ro.groupby("team_name")} for g in (G1, G0)); T = sorted(new)
            n1 = pd.Series([new[t] for t in T], T); n0 = pd.Series([old[t] for t in T], T); d = pd.Series(r2(n1 - n1.mean()) - r2(n0 - n0.mean()), T)
            x = fx[(fx.season == s) & (fx.as_of == D) & (fx.game_date == D)].merge(S[["game_id", "home_name", "away_name"]], on="game_id")
            def side(t, k):   # the league is re-centred over 30 teams; only the change in the box-score rating matters, up to rounding
                M = x[[f"{k}{i}" for i in range(1, 5)]].to_numpy() + np.outer(d[t].to_numpy(), [1, 0, 1, 1]); e = M @ W; return e, np.sqrt((M - e[:, None]) ** 2 @ W)
            eh, sh = side(x.home_name, "h"); ea, sa = side(x.away_name, "a")
            worst += list(np.abs(norm.cdf((eh - ea) / np.sqrt(11.8**2 + sh**2 + sa**2)) - norm.cdf(x[f"gap_{w}"] / x[f"sigma_{w}"])))
            for _, z in x.iterrows():
                q = c[(c.game_id == z.game_id) & (c.minutes > 0)]; v = [team(G1, *(q[q.team_name == t][k] for k in ("athlete_id", "athlete_display_name"))) - new[t] for t in (z.home_name, z.away_name)]
                worst_dl.append(abs(.75 * (v[0] - v[1]) - z[f"dl_{w}"]))
    check(f"win chance from this season's box scores, weight {w}, {len(worst)} games on 30 dates", worst, 0, .002)
    check(f"change from line-ups that appeared, weight {w}, {len(worst_dl)} games", worst_dl, 0, .03)

# 2. settings, forecasts, scores
G = pd.read_csv("docs/research/overconfidence_fix/games.csv").set_index("game_id"); cup = set(G.index[G.cup_final])   # its second "home" column is the home-advantage fix; pandas names it home.1
d = fx[fx.game_date == fx.as_of].merge(sc[["game_id", "home_score", "away_score", "home_name", "away_name"]], on="game_id").reset_index(drop=True); d["y"] = (d.home_score > d.away_score).astype(int)
dt = pd.to_datetime(d.game_date); d["days"] = (dt - dt.groupby(d.season).transform("min")).dt.days; d["cup"] = d.game_id.isin(cup)
ll = lambda p, y: -np.where(y == 1, np.log(p), np.log(1 - p)); H = 2.4 * d.home_on + d.sched; P = lambda m, s: np.round(norm.cdf(m / s), 4)
d["now"] = P(d.gap + H, d.sigma)
def fit(f, k, i): return minimize(lambda b: ll(np.clip(norm.cdf(f(b, d[i]) / d.sigma[i]), 1e-12, 1 - 1e-12), d.y[i]).mean(), np.array(k, float), method="Nelder-Mead", options={"xatol": 1e-7, "fatol": 1e-13, "maxiter": 9000}).x
fh = lambda b, z: z.gap + b[0] * z.home_on + z.sched; fs = lambda b, z: np.maximum(0, b[0] + b[1] * z.days / 100) * z.gap + 2.4 * z.home_on + z.sched
for k in ("home", "shrink", "update"): d[k] = np.nan
mine = {"home": [], "a": [], "b": [], "weight": []}
for s in range(2020, 2025):
    i = (d.season < s) & ~d.cup; j = d.season == s; b = fit(fh, [2], i); c = fit(fs, [.6, 0], i); w = min(("1.5", "3", "6", "12"), key=lambda w: ll(P(d[f"gap_{w}"] + H, d[f"sigma_{w}"])[i], d.y[i]).mean())
    d.loc[j, "home"] = P(fh(b, d[j]), d.sigma[j]); d.loc[j, "shrink"] = P(fs(c, d[j]), d.sigma[j]); d.loc[j, "update"] = P(d[f"gap_{w}"] + H, d[f"sigma_{w}"])[j]
    for k, v in zip(mine, (b[0], c[0], c[1] / 100, float(w))): mine[k].append(v)
for k, fix, t in (("home", "home", .001), ("a", "shrink", .001), ("b", "shrink", .00001), ("weight", "update", 0)): check(f"learned {fix} setting {k}", mine[k], [z[k] for z in R["settings"][fix]], t)
q = d[d.season >= 2020].set_index("game_id")
for k, col in (("now", "p_now"), ("home", "home.1"), ("shrink", "shrink"), ("update", "update")): check(f"{k}: every forecast", q[k], G[col][q.index], .00011)
q = q[~q.cup]; part = {(z["part"], z["fix"]): z for z in R["parts"]}
def slope(p, y, w=None):
    x = np.log(p / (1 - p)); X = np.c_[np.ones(len(x)), x]; w = np.ones(len(x)) if w is None else w; b = np.zeros(2)
    for _ in range(12): m = 1 / (1 + np.exp(-X @ b)); b += np.linalg.solve((X * (w * m * (1 - m))[:, None]).T @ X, X.T @ (w * (y - m)))
    return b[1]
for k in ("now", "home", "shrink", "update"):
    z = part["all, daily", k]; check(f"{k}: log-loss, Brier, slope", [ll(q[k], q.y).mean(), ((q[k] - q.y) ** 2).mean(), slope(q[k].to_numpy(), q.y.to_numpy())], [z["log_loss"], z["brier"], z["slope"]], .0002)
# intervals: own resampling, so equal only up to resampling noise
rng = np.random.default_rng(1); wk = pd.factorize(q.season.astype(str) + "-" + (q.days // 7).astype(str))[0]; hh = pd.factorize(pd.concat([q.season.astype(str) + q.home_name, q.season.astype(str) + q.away_name]))[0]; h, a = hh[:len(q)], hh[len(q):]
def draws(block):
    for _ in range(1000):
        if block == "week": yield np.bincount(rng.integers(0, wk.max() + 1, wk.max() + 1), minlength=wk.max() + 1)[wk].astype(float)
        else: m = np.bincount(rng.integers(0, hh.max() + 1, hh.max() + 1), minlength=hh.max() + 1); yield (m[h] * m[a]).astype(float)
I = pd.DataFrame(R["intervals"]); I = I[I.check == "main"]
for block in ("week", "team_season"):
    ws = list(draws(block))
    for k in ("home", "shrink", "update"):
        g = (ll(q.now, q.y) - ll(q[k], q.y)); z = I[(I.fix == k) & (I.block == block)].set_index("stat").loc
        lo, hi = np.quantile([np.average(g, weights=w) for w in ws], [.025, .975]); check(f"{k}: gain interval by {block} ({lo:.4f} to {hi:.4f})", [lo, hi], [z["gain"].lo, z["gain"].hi], .003)
        lo, hi = np.quantile([slope(q[k].to_numpy(), q.y.to_numpy(), w) for w in ws], [.025, .975]); check(f"{k}: slope interval by {block} ({lo:.2f} to {hi:.2f})", [lo, hi], [z["slope"].lo, z["slope"].hi], .05)
print("everything agrees" if not bad else f"{bad} differ"); sys.exit(bool(bad))
