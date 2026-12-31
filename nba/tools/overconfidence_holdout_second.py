"""Second derivation of the one-time holdout test. Shares no function with the R code.
python tools/overconfidence_holdout_second.py <folder written by tools/overconfidence_holdout_export.R>
Shared inputs: raw box scores, schedule, rosters of five dates per season, the four stored ratings and the travel/rest figure."""
import json, sys
import numpy as np, pandas as pd
from scipy.stats import norm
F = sys.argv[1]; R = json.load(open("docs/research/overconfidence_holdout/results.json")); W = np.array([.35, .25, .2, .2]); bad = 0
def check(name, a, b, tol):
    global bad; d = float(np.max(np.abs(np.asarray(a, float) - np.asarray(b, float)))); bad += d > tol
    print(f"{'ok ' if d <= tol else 'BAD'} {name}: largest difference {d:.2g} (allowed {tol:g})")
r2 = lambda v: np.round(np.asarray(v, float) + 0.0, 2)
fx = pd.concat([pd.read_csv(f"{F}/fix_{s}.csv") for s in range(2025, 2027)]); sc = pd.concat([pd.read_csv(f"{F}/sched_{s}.csv").assign(season=s) for s in range(2025, 2027)])
STAT = {"points": .55, "rebounds": .6, "assists": 1.1, "steals": 1.4, "blocks": 1.2, "turnovers": -1.25}

# 1. new player and team ratings from raw box scores; "played before" is decided by the schedule date of the game id
for w in (12,):
    worst = []; worst_dl = []
    for s in range(2025, 2027):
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
    check(f"win chance from this season's box scores, weight {w}, {len(worst)} games on 10 dates", worst, 0, .002)
    check(f"change from line-ups that appeared, weight {w}, {len(worst_dl)} games", worst_dl, 0, .03)

# 2. forecasts and scores; Cup finals are found here from the schedule date and a neutral court, not taken from the R output
G = pd.read_csv("docs/research/overconfidence_holdout/games.csv").set_index("game_id"); g0 = sc[["game_id", "home_score", "away_score", "home_name", "away_name"]]
ll = lambda p, y: -np.where(y == 1, np.log(p), np.log(1 - p)); P = lambda z, w="": np.round(norm.cdf((z["gap" + w] + 2.4 * z.home_on + z.sched) / z["sigma" + w]), 4)
def table(x):
    d = x.merge(g0, on="game_id").set_index("game_id"); assert d.index.is_unique; d["y"] = (d.home_score > d.away_score).astype(int); d["now"] = P(d); d["update"] = P(d, "_12"); t = pd.to_datetime(d.game_date); d["days"] = (t - t.groupby(d.season).transform("min")).dt.days; return d
day_, week_ = table(fx[fx.game_date == fx.as_of]), table(fx[fx.weekly_run.astype(str).str.upper() == "TRUE"]); assert set(day_.index) == set(week_.index) == set(G.index)
cup = set(G.index[G.cup_final]); check("one Cup final a season, in December", [sum(G.season[list(cup)] == s) for s in (2025, 2026)] + [len({x for x in cup if "-12-" not in day_.game_date[x]})], [1, 1, 0], 0)
for n, d, a, b in (("daily", day_, "p_now", "p_update"), ("weekly", week_, "weekly_now", "weekly_update")): check(f"{n}: every forecast now", d.now, G[a][d.index], .00011); check(f"{n}: every forecast with the fix", d["update"], G[b][d.index], .00011)
check("every result", day_.y, G.y[day_.index], 0)
def slope(p, y, w=None):
    x = np.log(p / (1 - p)); X = np.c_[np.ones(len(x)), x]; w = np.ones(len(x)) if w is None else w; b = np.zeros(2)
    for _ in range(12): m = 1 / (1 + np.exp(-X @ b)); b += np.linalg.solve((X * (w * m * (1 - m))[:, None]).T @ X, X.T @ (w * (y - m)))
    return b[1]
part = {(z["part"], z["forecast"]): z for z in R["parts"]}; D, K = (d[~d.index.isin(cup)] for d in (day_, week_))
for name, z in (("both seasons, daily", D), ("both seasons, weekly", K), ("2024-25", D[D.season == 2025]), ("2025-26", D[D.season == 2026])):
    for k in ("now", "update"): v = part[name, k]; check(f"{name}, {k}: games, log-loss, Brier, slope", [len(z), ll(z[k], z.y).mean(), ((z[k] - z.y) ** 2).mean(), slope(z[k].to_numpy(), z.y.to_numpy())], [v["games"], v["log_loss"], v["brier"], v["slope"]], .0002)
def passes(z):
    g = ll(z.now, z.y) - ll(z["update"], z.y); s0, s1 = (slope(z[k].to_numpy(), z.y.to_numpy()) for k in ("now", "update")); return bool(g.mean() >= .001 and all(g[z.season == s].mean() >= -.002 for s in (2025, 2026)) and abs(s1 - 1) < abs(s0 - 1))
check(f"pass or fail, daily ({passes(D)}) and weekly ({passes(K)})", [passes(D), passes(K)], [R["passes"], R["passes_weekly"]], 0)
# intervals: own resampling, so equal only up to resampling noise
rng = np.random.default_rng(1); q = D; g = ll(q.now, q.y) - ll(q["update"], q.y); wk = pd.factorize(q.season.astype(str) + "-" + (q.days // 7).astype(str))[0]; hh = pd.factorize(pd.concat([q.season.astype(str) + q.home_name, q.season.astype(str) + q.away_name]))[0]; h, a = hh[:len(q)], hh[len(q):]
def draws(block):
    for _ in range(2000):
        if block == "week": yield np.bincount(rng.integers(0, wk.max() + 1, wk.max() + 1), minlength=wk.max() + 1)[wk].astype(float)
        else: m = np.bincount(rng.integers(0, hh.max() + 1, hh.max() + 1), minlength=hh.max() + 1); yield (m[h] * m[a]).astype(float)
I = pd.DataFrame(R["intervals"]); I = I[I.check == "main"]
for block in ("week", "team_season"):
    ws = list(draws(block)); z = I[I.block == block].set_index("stat").loc
    lo, hi = np.quantile([np.average(g, weights=w) for w in ws], [.025, .975]); check(f"gain interval by {block} ({lo:.4f} to {hi:.4f})", [lo, hi], [z["gain"].lo, z["gain"].hi], .003)
    for k, st in (("now", "slope now"), ("update", "slope fixed")): lo, hi = np.quantile([slope(q[k].to_numpy(), q.y.to_numpy(), w) for w in ws], [.025, .975]); check(f"{st}: interval by {block} ({lo:.2f} to {hi:.2f})", [lo, hi], [z[st].lo, z[st].hi], .06)
print("everything agrees" if not bad else f"{bad} differ"); sys.exit(bool(bad))
