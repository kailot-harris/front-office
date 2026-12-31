"""Second derivation of the game fade study (NFL_analytics#536).

Shares no function with the R study. From the per-game figures and schedule the study exported to
GFS_EXPORT_DIR (only the R file reader is common) it works out again: every fade's ratings, the
walk-forward inputs of every game, the win chance, scores, each season's pick, differences, block
ranges, verdicts and pick shares. Two things are taken from the study: the Elo half with the
quarterback shift, and the weights the ridge fit puts on its inputs. For the second it only tests that,
within a season, the ratings half is one straight-line function of the inputs worked out here.

    python tools/game_fade_check.py <export folder>            exit 1 if anything is off
    python tools/game_fade_check.py <export folder> --plant    plants errors first; must exit 1
    python tools/game_fade_check.py <export folder> --seeds    also repeats every verdict under 40 random seeds
                                                               (added after the results; writes game_fade_seeds.json)
"""
import json
import re
import sys
from pathlib import Path
from statistics import NormalDist

import numpy as np
import pandas as pd

BASE = "docs/research/game_fade_"
plant = "--plant" in sys.argv
folder = Path([a for a in sys.argv[1:] if not a.startswith("--")][0])
res = json.loads(Path(BASE + "study_results.json").read_text(encoding="utf-8"))
rules = json.loads(Path(BASE + "rules.json").read_text(encoding="utf-8"))
config = Path("config.R").read_text(encoding="utf-8")
read = dict(keep_default_na=False, na_values=["NA"])
g = pd.read_csv(BASE + "study_games.csv", **read)
s = pd.read_csv(folder / "schedule.csv", **read)
tg = pd.read_csv(folder / "team_games.csv", **read)
rt = pd.read_csv(folder / "ratings.csv", **read)
scale = float((folder / "scale.txt").read_text())
bad, done = [], 0
RANGE_TOLERANCE = 0.12  # of the range's width; set before the run, for two different random streams
SHARE_TOLERANCE = 0.06  # of all resamples; two streams of 2,000 differ by up to about 0.05


def check(label, got, want, tol=0.0):
    global done
    done += 1
    if not abs(got - want) <= tol:
        bad.append(f"{label}: {got} here, {want} in the study")


def constant(name):
    return float(re.search(rf"^{name}\s*<-\s*([0-9.]+)", config, re.M)[1])


if plant:
    tg.loc[tg.index[4000], "off_epa_per_play"] += 0.2
    k = g.index[g.season == 2012][5]
    g.loc[k, "p_half_4"] = 1 - g.loc[k, "p_half_4"]

# ---- every fade's ratings, as matrix products or grouped means ------------------------------------------
info = s.set_index("game_id")
moved = {"OAK": "LV", "SD": "LAC", "STL": "LA"}
if sorted(moved) != sorted(re.findall(r"\b(OAK|SD|STL)\b\s*=", re.search(r"^RELOCATED_TEAM_CODES\s*<-\s*c\((.*?)\)", config, re.M | re.S)[1])):
    bad.append("the list of moved clubs in config.R has changed")
tg["day"] = tg.game_id.map(info.gameday)
check("team-game dates", int((tg.day != tg.game_date).sum()), 0)
tg = tg.sort_values(["team", "day", "week"], kind="stable").reset_index(drop=True)
version = {}
for name, v in rules["versions"].items():
    t = tg[["game_id", "season", "day", "team"]].copy()
    for side, col in (("off_r", "off_epa_per_play"), ("def_r", "def_epa_per_play_allowed")):
        if v["type"] == "window":
            t[side] = tg.groupby("team")[col].transform(lambda x: x.rolling(int(constant("ROLLING_WINDOW_SIZE")), min_periods=1).mean())
        elif v["type"] == "season":
            t[side] = tg.groupby(["team", "season"])[col].transform(lambda x: x.expanding().mean())
        else:
            t[side] = tg.groupby("team")[col].transform(lambda x: x.ewm(halflife=v["games"], adjust=True).mean())
    version[name] = t

# ---- walk-forward inputs ------------------------------------------------------------------------------------
rated = s[s.season.between(2003, 2025)]
cut = rated.groupby(["season", "week"]).gameday.min()


def latest(t):
    """Net rating of every team from its last game in t, times the plays-per-game scale."""
    x = t.groupby("team").tail(1).set_index("team")
    return ((x.off_r - x.off_r.mean()) - (x.def_r - x.def_r.mean())) * scale


def inputs(t):
    rows = []
    prior = {y: latest(t[t.season == y - 1]) for y in range(2003, 2026)}
    for (y, w), day in cut.items():
        before = t[t.day < day]
        now, gp = latest(before), before[before.season == y].groupby("team").size()
        x = rated[(rated.season == y) & (rated.week == w)]
        f = {"game_id": x.game_id.to_numpy()}
        for side in ("home", "away"):
            code = x[side + "_team"].replace(moved)
            f[side + "_raw"], f[side + "_prior"] = code.map(now).to_numpy(), code.map(prior[y]).fillna(0).to_numpy()
            f[side + "_gp"] = code.map(gp).fillna(0).to_numpy()
        rows.append(pd.DataFrame(f))
    return pd.concat(rows).set_index("game_id")


check("repeated games", g.game_id.duplicated().sum(), 0)
check("games in the schedule but not rated", len(rated) - len(g), 0)
g = g.set_index("game_id")
fields = ["home_raw", "away_raw", "home_prior", "away_prior", "home_gp", "away_gp"]
sigma = constant("NFL_MARGIN_SIGMA")
cdf = np.vectorize(NormalDist().cdf)
half = {}
for name, t in version.items():
    f = inputs(t).loc[g.index]
    r = rt[rt.version == name].set_index("game_id").loc[g.index]
    for c in fields:
        check(f"{name}, {c}", np.abs(f[c] - r[c]).max(), 0, 1e-8)
    check(f"{name}, ratings half in the per-game file", np.abs(r.ridge_margin - g["ridge_" + name]).max(), 0, 1e-6)
    gp = (f.home_gp + f.away_gp) / 2
    raw, pri = f.home_raw - f.away_raw, f.home_prior - f.away_prior
    X = np.column_stack([~g.neutral.to_numpy(bool), raw, pri, raw * gp, pri * gp]).astype(float)
    worst = 0.0
    for y in range(2004, 2026):  # 2003 uses the simpler formula, tested next
        k = (g.season == y).to_numpy()
        fit = np.linalg.lstsq(X[k], r.ridge_margin.to_numpy()[k], rcond=None)[0]
        worst = max(worst, np.abs(X[k] @ fit - r.ridge_margin.to_numpy()[k]).max())
    check(f"{name}, ratings half is a straight-line function of the inputs", worst, 0, 1e-6)
    k = (g.season == 2003).to_numpy()
    n0 = constant("RATING_SHRINKAGE_GAMES_K")
    rate = {q: (f[q + "_gp"] * f[q + "_raw"] + n0 * f[q + "_prior"]) / (f[q + "_gp"] + n0) for q in ("home", "away")}
    first = rate["home"] - rate["away"] + constant("NFL_HCA") * ~g.neutral.to_numpy(bool)
    check(f"{name}, 2003", np.abs(first - r.ridge_margin)[k].max(), 0, 1e-8)
    margin = 0.5 * g["ridge_" + name] + 0.5 * g.elo_margin + g.qb_shift
    check(f"{name}, win chance", np.abs(cdf(margin / sigma) - g["p_" + name]).max(), 0, 2e-6)
    half[name] = cdf((g["ridge_" + name] + g.qb_shift) / sigma)
    g["half_" + name] = half[name]

# ---- results, picks, scores, ranges, verdicts --------------------------------------------------------------
j = info.loc[g.index]
for c in ["season", "week", "game_type", "home_team", "away_team", "home_score", "away_score"]:
    check(f"game list, {c}", int((j[c].astype(str) != g[c].astype(str)).sum()), 0)
everything = g[g.home_score != g.away_score].copy()
everything["won"] = (everything.home_score > everything.away_score).astype(float)
names = list(rules["versions"])
miss = pd.DataFrame({v: np.square(everything["p_" + v] - everything.won) for v in names})
fitting = (everything.season >= rules["fit_seasons"]["first"]) & (everything.game_type == "REG")
first, final = rules["score_seasons"]
pick = {q: miss[fitting & (everything.season < q)].mean().idxmin() for q in range(first, final + 1)}
for t in res["stability"]["picks"]:
    done += 1
    if pick[t["season"]] != t["pick"]:
        bad.append(f"pick {t['season']}: {pick[t['season']]} here, {t['pick']} in the study")
d = everything[everything.season >= first].copy()
for x in ("p", "half"):
    d[x + "_picked"] = [row[f"{x}_{pick[row['season']]}"] for _, row in d.iterrows()]
y = d.won.to_numpy()
po = (d.game_type != "REG").to_numpy()
wk = d.week.to_numpy()
sets = {"regular": ~po, "early": ~po & (wk <= 6), "middle": ~po & (wk >= 7) & (wk <= 12), "late": ~po & (wk >= 13), "postseason": po}
count = {"rated": len(g), "scored": len(d), "ties": len(g) - len(everything), **{k: v.sum() for k, v in sets.items()}}
for name, got in count.items():
    check(f"count {name}", int(got), rules["expected_counts"][name])
score = {"brier": lambda p: np.square(y - p), "logloss": lambda p: -np.log(np.where(y == 1, p, 1 - p))}
club = everything.home_team.replace(moved)
blocks = {"home_team_season": d.season.astype(str) + " " + d.home_team.replace(moved), "season": d.season}
rng = np.random.default_rng(20261231)

def ranges(x, block):
    codes, names = pd.factorize(block)
    k = len(names)
    tot = np.stack([np.bincount(codes, x, k), np.bincount(codes, minlength=k).astype(float)])
    b = [(lambda w: w[:, 0] / w[:, 1])(rng.multinomial(k, np.full(k, 1 / k), size=500) @ tot.T) for _ in range(4)]
    return np.quantile(np.concatenate(b), [0.025, 0.975]), k


def words(lo, hi, small):
    lo, hi = np.round(lo, 5), np.round(hi, 5)
    if (hi < 0).all():
        return "better" if (hi < -small).all() else "better, by less than the difference that matters"
    if (lo > 0).all():
        return "worse" if (lo > small).all() else "worse, by less than the difference that matters"
    return "cannot be told apart" if ((lo <= 0) & (hi >= 0)).all() else "cannot be told apart (checks disagree)"


named = {rules["primary"]["name"]: rules["primary"], **rules["secondary"]}
check("comparisons", int(list(named) != list(res["comparisons"])), 0)
worst = 0.0
for name, c in named.items():
    r = res["comparisons"][name]
    keep0 = sets[c["games"]]
    new, old = (score[c["score"]](d[c[q]].to_numpy()) for q in ("new", "old"))
    check(f"{name}, new", new[keep0].mean(), r["new"], 1e-6)
    check(f"{name}, old", old[keep0].mean(), r["old"], 1e-6)
    lo, hi, wide = [], [], []
    for t in r["intervals"]:
        ck, keep = t["check"], keep0.copy()
        if ck.startswith("without season"):
            keep &= (d.season != int(ck.split()[-1])).to_numpy()
        elif ck == "without neutral-site games":
            keep &= ~d.neutral.to_numpy(bool)
        elif ck != "all games in the set":
            bad.append(f"unknown check {ck}")
        q, k = ranges((new - old)[keep], blocks[t["block"]][keep])
        where = f"{name}, {ck}, {t['block']}"
        check(where, (new - old)[keep].mean(), t["estimate"], 1e-6)
        check(where + ", blocks", k, t["n_blocks"])
        off = max(abs(q[0] - t["lo"]), abs(q[1] - t["hi"])) / (t["hi"] - t["lo"])
        worst = max(worst, off)
        check(where + ", range", off, 0, RANGE_TOLERANCE)
        lo.append(q[0]); hi.append(q[1])
        if ck == "all games in the set":
            wide.append((q[1] - q[0]) / 2)
    v = words(np.array(lo), np.array(hi), rules["smallest_difference"][c["games"]][c["score"]])
    done += 1
    if v != r["verdict"]:
        bad.append(f"{name}: '{v}' here, '{r['verdict']}' in the study")
    check(name + ", detectable", max(wide) / r["detectable"], 1, RANGE_TOLERANCE)

# ---- pick shares, season table, levels ------------------------------------------------------------------------
worst_share = 0.0
for t in res["stability"]["shares"]:
    k = fitting & (everything.season <= t["through"])
    codes, u = pd.factorize((everything.season.astype(str) + " " + club if t["block"] == "home_team_season" else everything.season)[k])
    check(f"share blocks {t['through']} {t['block']}", len(u), t["n_blocks"])
    check(f"share games {t['through']}", int(k.sum()), t["games"])
    tot = np.stack([np.bincount(codes, miss[v][k], len(u)) for v in names])
    win = (rng.multinomial(len(u), np.full(len(u), 1 / len(u)), size=2000) @ tot.T).argmin(1)  # the count is common to all versions
    for i, v in enumerate(names):
        gap = abs((win == i).mean() - t[v])
        worst_share = max(worst_share, gap)
        check(f"share {t['through']} {t['block']} {v}", gap, 0, SHARE_TOLERANCE)
last = [t for t in res["stability"]["shares"] if t["through"] == final]
check("settled", int(len(set(pick.values())) == 1 and all(t[pick[final]] >= 0.95 for t in last)), int(res["stability"]["settled"]))
check("pick on all seasons", int(miss[fitting].mean().idxmin() != res["stability"]["all_seasons_pick"]), 0)
for t in res["stability"]["by_season"]:
    x = miss[fitting & (everything.season == t["season"])]
    check(f"season {t['season']} games", len(x), t["games"])
    check(f"season {t['season']} lowest", int(x.mean().idxmin() != t["lowest"]), 0)
    for v in names:
        check(f"season {t['season']} {v}", x[v].mean(), t[v], 2e-6)

for group, k in sets.items():
    for t in res["levels"][group]:
        p, h, base = (d[c].to_numpy()[k] for c in ("p_" + t["version"], "half_" + t["version"], "p_production"))
        got = {"games": k.sum(), "brier": np.square(y[k] - p).mean(), "logloss": -np.log(np.where(y[k] == 1, p, 1 - p)).mean(),
               "correct": ((p > 0.5) == (y[k] == 1)).sum(), "ratings_brier": np.square(y[k] - h).mean(), "mean_move": np.abs(p - base).mean(),
               "largest_move": np.abs(p - base).max(), "other_side": ((p > 0.5) != (base > 0.5)).sum()}
        X = np.column_stack([np.ones(k.sum()), np.log(p / (1 - p))])
        b = np.zeros(2)
        for _ in range(30):  # Newton steps
            mu = 1 / (1 + np.exp(-X @ b))
            b += np.linalg.solve((X * (mu * (1 - mu))[:, None]).T @ X, X.T @ (y[k] - mu))
        got |= {"intercept": b[0], "slope": b[1]}
        for label, x in got.items():
            check(f"{group} {t['version']} {label}", x, t[label], 1e-4 if label in ("slope", "intercept") else 2e-6)

if "--seeds" in sys.argv:  # one set of resamples per game set, check and block choice, shared by the comparisons
    n_seeds = 40
    diff = {n: score[c["score"]](d[c["new"]].to_numpy()) - score[c["score"]](d[c["old"]].to_numpy()) for n, c in named.items()}
    ends = {n: [[] for _ in range(n_seeds)] for n in named}
    for group in {c["games"] for c in named.values()}:
        inside = [n for n, c in named.items() if c["games"] == group]
        for t in next(res["comparisons"][n]["intervals"] for n in inside):
            keep = sets[group].copy()
            if t["check"].startswith("without season"):
                keep &= (d.season != int(t["check"].split()[-1])).to_numpy()
            elif t["check"] == "without neutral-site games":
                keep &= ~d.neutral.to_numpy(bool)
            codes, u = pd.factorize(blocks[t["block"]][keep])
            tot = np.stack([np.bincount(codes, minlength=len(u))] + [np.bincount(codes, diff[n][keep], len(u)) for n in inside]).astype(float)
            for q in range(n_seeds):
                w = np.random.default_rng(q + 1).multinomial(len(u), np.full(len(u), 1 / len(u)), size=2000) @ tot.T
                lohi = np.quantile(w[:, 1:] / w[:, :1], [0.025, 0.975], axis=0)
                for i, n in enumerate(inside):
                    ends[n][q].append(lohi[:, i])
    table = {}
    for n, c in named.items():
        e = np.array(ends[n])
        said = [words(x[:, 0], x[:, 1], rules["smallest_difference"][c["games"]][c["score"]]) for x in e]
        table[n] = {"study": res["comparisons"][n]["verdict"], "seeds": n_seeds, "same": said.count(res["comparisons"][n]["verdict"]),
                    "verdicts": {v: said.count(v) for v in sorted(set(said))}}
    Path(BASE + "seeds.json").write_text(json.dumps(table, indent=1) + "\n", encoding="utf-8", newline="\n")

print(f"{done} figures compared; largest gap in a range end: {worst:.1%} of the range's width; in a pick share: {worst_share:.1%}")
if bad:
    print("\n".join(bad[:40]))
    print(f"{len(bad)} disagree")
    sys.exit(1)
print("every figure agrees")
