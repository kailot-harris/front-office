"""Second derivation for the 2003-2025 backtest of NFL_analytics#490. Calls none of the study's functions.

Rebuilds both rules' flags from the raw schedule export (first argument: its folder), recomputes scores, intervals,
own points and shortfalls with its own code, and compares them with the results JSON. The forecast margin before any
quarterback adjustment is read from the study's games file, so it is shared; its own check is the harness step.
"""
import collections
import csv
import json
import math
import random
import sys
from statistics import NormalDist

DIR = "docs/research/qb_backup_history_"
DATA = sys.argv[1]
SIGMA, POINTS, N_BOOT, CI_TOLERANCE = 12.6, 1.6, 4000, 0.00008
TODAY = {"OAK": "LV", "SD": "LAC", "STL": "LA"}
QNORM = NormalDist().inv_cdf


def read(path):
    with open(path, encoding="utf8", newline="") as f:
        return list(csv.DictReader(f))


raw = [r for r in read(DATA + "/x_hist_sch.csv") if r["game_type"] == "REG" and r["home_score"] not in ("", "NA")]
starter = collections.defaultdict(dict)
for r in raw:
    for s in ("home", "away"):
        q = r[s + "_qb_id"]
        starter[int(r["season"]), TODAY.get(r[s + "_team"], r[s + "_team"])][int(r["week"])] = None if q in ("", "NA") else q


def usual(starts, tie):
    c = collections.Counter(q for q in starts if q)
    return tie(q for q in c if c[q] == max(c.values())) if c else None


def flags(season, team, week, tie=min):
    mine = starter[season, team]
    before = usual([q for w, q in mine.items() if w < week], tie)
    last = usual(list(starter.get((season - 1, team), {}).values()), tie)
    now = mine[week]
    ref = before if any(w < week for w in mine) else last
    return (bool(now and last and now != last), bool(now and ref and now != ref))


sched = {r["game_id"]: r for r in raw}
rows = read(DIR + "games.csv")
games = []
ties = 0
for g in rows:
    r = sched[g["game_id"]]
    s, w = int(r["season"]), int(r["week"])
    h, a = (TODAY.get(r[x], r[x]) for x in ("home_team", "away_team"))
    margin = int(r["home_score"]) - int(r["away_score"])
    if margin == 0:
        ties += 1
        continue
    fh, fa, rh, ra = flags(s, h, w), flags(s, a, w), flags(s, h, w, max), flags(s, a, w, max)
    games.append(dict(id=g["game_id"], s=s, w=w, h=h, a=a, m=margin, y=int(margin > 0), base=float(g["base"]), fh=fh, fa=fa,
                      u=[fa[0] - fh[0], fa[1] - fh[1]], ur=[ra[0] - rh[0], ra[1] - rh[1]]))


def phi(z):
    return 0.5 * math.erfc(-z / math.sqrt(2))


def mean(x):
    x = list(x)
    return sum(x) / len(x)


def probs(shift):
    return [phi((g["base"] + shift(g)) / SIGMA) for g in games]


def brier(p):
    return [(q - g["y"]) ** 2 for q, g in zip(p, games)]


def logloss(p):
    return [-math.log(q if g["y"] else 1 - q) for q, g in zip(p, games)]


def minus(x, y):
    return [i - j for i, j in zip(x, y)]


P = {"live": probs(lambda g: POINTS * g["u"][0]), "backtest": probs(lambda g: POINTS * g["u"][1]), "removed": probs(lambda g: 0)}
R = [probs(lambda g: POINTS * g["ur"][0]), probs(lambda g: POINTS * g["ur"][1])]
diff = minus(brier(P["live"]), brier(P["backtest"]))
rng = random.Random(7)


def bootstrap(x, block):
    keys = [((g["s"], g["w"]),) if block == "season_week" else ((g["s"], g["h"]), (g["s"], g["a"])) for g in games]
    units = sorted({k for ks in keys for k in ks})
    out = []
    for _ in range(N_BOOT):
        c = collections.Counter(rng.choices(units, k=len(units)))
        k = [c[z[0]] if len(z) == 1 else c[z[0]] * c[z[1]] for z in keys]
        out.append(sum(map(lambda i, j: i * j, k, x)) / sum(k))
    out.sort()
    return [out[int(0.025 * N_BOOT)], out[int(0.975 * N_BOOT)]]


def fit(unit, before):
    """Lowest Brier over points from -5 to 10 in steps of 0.05, seasons before `before` only. Unflagged games do not change."""
    j = [g for g in games if g["s"] < before and g["u"][unit]]
    grid = [x / 20 for x in range(-100, 201)]
    return min(grid, key=lambda k: sum((phi((g["base"] + k * g["u"][unit]) / SIGMA) - g["y"]) ** 2 for g in j))


def least_squares(rows_x, y):
    """Normal equations for three columns, solved by elimination."""
    n = len(rows_x[0])
    m = [[sum(r[i] * r[j] for r in rows_x) for j in range(n)] + [sum(r[i] * t for r, t in zip(rows_x, y))] for i in range(n)]
    for i in range(n):
        m[i] = [v / m[i][i] for v in m[i]]
        for j in range(n):
            if j != i:
                m[j] = [a - m[j][i] * b for a, b in zip(m[j], m[i])]
    return [r[-1] for r in m]


res = json.load(open(DIR + "study_results.json"))
kinds = {"both": (1, 1), "live_only": (1, 0), "backtest_only": (0, 1)}
short = least_squares([[(g["fa"] == k) - (g["fh"] == k) for k in kinds.values()] for g in games], [g["m"] - g["base"] for g in games])
prob = collections.defaultdict(dict)
for r in read(DATA + "/x_hist_harness.csv"):
    prob[r["candidate"]][r["game_id"]] = float(r["home_win_prob"])
unit = {g: round(SIGMA * (QNORM(p) - QNORM(prob["baseline_k3.6"][g])) / POINTS) for g, p in prob["qb_injury_only"].items()}
allg = {r["game_id"]: r for r in read(DATA + "/x_hist_sch.csv")}
h_brier = mean((p - (int(allg[g]["home_score"]) > int(allg[g]["away_score"]))) ** 2 for g, p in prob["prod_ridge_elo_2model"].items())
two = {
    "scored": len(games), "ties": ties, "changed": sum(g["u"][0] != g["u"][1] for g in games),
    "live_sides": sum(g["fh"][0] + g["fa"][0] for g in games), "backtest_sides": sum(g["fh"][1] + g["fa"][1] for g in games),
    "both_sides": sum(all(g["fh"]) + all(g["fa"]) for g in games),
    "harness_games": len(prob["prod_ridge_elo_2model"]), "harness_adjusted": sum(v != 0 for v in unit.values()), "harness_brier": h_brier,
    "diff": mean(diff), "diff_logloss": mean(minus(logloss(P["live"]), logloss(P["backtest"]))),
    "diff_tie_reversed": mean(minus(brier(R[0]), brier(R[1]))),
}
for k in P:
    two[k + "_brier"], two[k + "_logloss"] = mean(brier(P[k])), mean(logloss(P[k]))
for k, v in zip(kinds, short):
    two["points_" + k] = v
chart = [g for g in games if g["id"] in unit and g["s"] < 2025]
def chart_brier(shift):
    return mean((phi((g["base"] + POINTS * shift(g)) / SIGMA) - g["y"]) ** 2 for g in chart)


two["chart_games"] = len(chart)
two["chart_minus_removed"] = chart_brier(lambda g: unit[g["id"]]) - chart_brier(lambda g: 0)
two["listed_minus_removed"] = chart_brier(lambda g: g["u"][1]) - chart_brier(lambda g: 0)
two["live_listed_minus_chart"] = chart_brier(lambda g: g["u"][0]) - chart_brier(lambda g: unit[g["id"]])
V, L, HN = res["versions"], res["pairs"]["live_vs_backtest"], res["harness"]
one = {
    "scored": res["population"]["scored"], "ties": res["population"]["ties"], "changed": L["brier"]["changed_games"],
    "live_sides": res["parts"]["all"]["live_sides"], "backtest_sides": res["parts"]["all"]["backtest_sides"], "both_sides": res["parts"]["all"]["both_sides"],
    "harness_games": HN["games"], "harness_adjusted": HN["adjusted"], "harness_brier": HN["harness_brier"],
    "diff": L["brier"]["diff"], "diff_logloss": L["logloss"]["diff"], "diff_tie_reversed": L["brier"]["checks"]["tie_reversed"]["diff"],
}
one["chart_games"] = res["standin"]["games"]
for k in ("chart_minus_removed", "listed_minus_removed", "live_listed_minus_chart"):
    one[k] = res["standin"]["exploratory"][k]["diff"]
for k in P:
    one[k + "_brier"], one[k + "_logloss"] = V[k]["brier"]["mean"], V[k]["logloss"]["mean"]
for k in kinds:
    one["points_" + k] = res["shortfall"][k]["points"]


def differences(a, b):
    return [k for k in a if (abs(a[k] - b[k]) > 2e-6 if isinstance(b[k], float) else a[k] != b[k])]


def far(cis):
    return max(abs(x - y) for b in cis for x, y in zip(cis[b], L["brier"]["ci"][b]))


bad = differences(one, two)
ci = {b: bootstrap(diff, b) for b in ("season_week", "team_season")}
gap = far(ci)
if gap > CI_TOLERANCE:
    bad.append("primary interval")
own = {}
for r in res["own_size"]["by_season"]:
    for i, k in enumerate(("live", "backtest")):
        own[f"{r['season']} {k}"] = abs(fit(i, r["season"]) - r[k])
if max(own.values()) > 0.06:
    bad.append("own points")
caught = 0
for k, v in (("diff", two["diff"] + 0.00001), ("live_sides", two["live_sides"] + 1), ("points_both", two["points_both"] + 0.01)):
    caught += k in differences(one, {**two, k: v}) and k not in bad
caught += far({b: [-v[1], -v[0]] for b, v in ci.items()}) > CI_TOLERANCE

rnd = random.Random(490)
pick = sorted(rnd.sample([i for i, r in enumerate(rows) if int(r["season"]) < 2025], 30)) + sorted(rnd.sample([i for i, r in enumerate(rows) if int(r["season"]) == 2025], 30))
if "--sample" in sys.argv:
    with open(DATA + "/hist_hand_sample.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["game_id", "side", "team", "starter", "last_season_starts", "earlier_this_season", "live", "backtest"])
        for i in pick:
            g = rows[i]
            for s in ("home", "away"):
                t, y, k = TODAY.get(g[s + "_team"], g[s + "_team"]), int(g["season"]), int(g["week"])
                show = lambda d, m=99: " ".join(q or "?" for w_, q in sorted(d.items()) if w_ < m)
                w.writerow([g["game_id"], s, t, starter[y, t][k], show(starter[y - 1, t]), show(starter[y, t], k), g["live_" + s], g["backtest_" + s]])
out = {"figures_compared": len(one), "differences": len(bad), "planted": 4, "planted_caught": caught, "ci": ci, "ci_gap": gap, "n_boot": N_BOOT,
       "own_points_largest_gap": max(own.values()), "own_points_compared": len(own), "second": two}
json.dump(out, open(DIR + "verification.json", "w", newline="\n"), indent=2)
print(json.dumps(out, indent=1))
print("differences:", bad)
sys.exit(1 if bad or caught != 4 else 0)
