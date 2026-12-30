"""Second derivation of the lopsided late plays study (NFL_analytics#528).

Shares no function with the R study. From the plays and schedule the study exported to GTS_EXPORT_DIR
(only the R file reader is common) it works out again: the flags, each team-game's average, the trailing
ratings, the walk-forward inputs of every game, the win chance, scores, differences, block ranges and
verdicts. Two things are taken from the study: the Elo half with the quarterback shift, and the weights
the ridge fit puts on its inputs. For the second it only tests that, within a season, the ratings half is
one straight-line function of the inputs worked out here.

    python tools/garbage_time_check.py <export folder>            exit 1 if anything is off
    python tools/garbage_time_check.py <export folder> --plant    plants errors first; must exit 1
"""
import json
import re
import sys
from pathlib import Path
from statistics import NormalDist

import numpy as np
import pandas as pd

BASE = "docs/research/garbage_time_"
plant = "--plant" in sys.argv
folder = Path([a for a in sys.argv[1:] if a != "--plant"][0])
res = json.loads(Path(BASE + "study_results.json").read_text(encoding="utf-8"))
rules = json.loads(Path(BASE + "rules.json").read_text(encoding="utf-8"))
config = Path("config.R").read_text(encoding="utf-8")
read = dict(keep_default_na=False, na_values=["NA"])
g = pd.read_csv(BASE + "study_games.csv", **read)
ts = pd.read_csv(BASE + "study_team_seasons.csv", **read)
s = pd.read_csv(folder / "schedule.csv", **read)
pl = pd.read_csv(folder / "plays.csv", **read)
rt = pd.read_csv(folder / "ratings.csv", **read)
scale = float((folder / "scale.txt").read_text())
bad, done = [], 0
RANGE_TOLERANCE = 0.12  # of the range's width; set before the run, for two different random streams


def check(label, got, want, tol=0.0):
    global done
    done += 1
    if not abs(got - want) <= tol:
        bad.append(f"{label}: {got} here, {want} in the study")


def constant(name):
    return float(re.search(rf"^{name}\s*<-\s*([0-9.]+)", config, re.M)[1])


if plant:
    pl.loc[pl.index[pl.qtr == 4][:3000], "score_differential"] = 40
    g.loc[g.index[5], "p_drop_A"] = 1 - g.loc[g.index[5], "p_drop_A"]

# ---- plays, flags, averages, trailing ratings ------------------------------------------------------------
pl = pl.dropna(subset=["posteam", "defteam", "epa"])
check("rated plays", len(pl), res["audit"]["rated_plays"])
info = s.set_index("game_id")
order = pd.Series(np.arange(len(info)), index=info.sort_values(["gameday", "week"], kind="stable").index)
moved = {"OAK": "LV", "SD": "LAC", "STL": "LA"}
flags = {k: ((pl.qtr >= v["qtr_min"]) & (pl.score_differential.abs() > v["margin_over"])).to_numpy() for k, v in rules["definitions"].items()}
if sorted(moved) != sorted(re.findall(r"\b(OAK|SD|STL)\b\s*=", re.search(r"^RELOCATED_TEAM_CODES\s*<-\s*c\((.*?)\)", config, re.M | re.S)[1])):
    bad.append("the list of moved clubs in config.R has changed")


def averages(flag, weight):
    """Weighted average per team-game: one frame per side, indexed by team and game order."""
    w = np.where(flag, weight, 1.0)
    out = {}
    for side, col in (("off", "posteam"), ("def", "defteam")):
        f = pd.DataFrame({"game_id": pl.game_id, "team": pl[col], "x": pl.epa * w, "w": w}).groupby(["game_id", "team"])[["x", "w"]].sum()
        out[side] = (f.x / f.w.where(f.w > 0)).rename(side)
    return pd.concat(out.values(), axis=1).reset_index()


window = int(constant("ROLLING_WINDOW_SIZE"))


def trailing(t):
    t = t.assign(o=t.game_id.map(order), season=t.game_id.map(info.season), day=t.game_id.map(info.gameday)).sort_values(["team", "o"])
    for side in ("off", "def"):
        t[side + "_r"] = t.groupby("team")[side].transform(lambda x: x.rolling(window, min_periods=1).mean())
    return t


plain = trailing(averages(np.zeros(len(pl), bool), 1.0))
version = {"production": plain}
for name, v in rules["variants"].items():
    t = trailing(averages(flags[v["definition"]], v["weight"]))
    for side in ("off", "def"):
        if side not in v["sides"]:
            t[side + "_r"] = plain[side + "_r"].to_numpy()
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

# ---- results, scores, ranges, verdicts -------------------------------------------------------------------------
j = info.loc[g.index]
for c in ["season", "week", "game_type", "home_team", "away_team", "home_score", "away_score"]:
    check(f"game list, {c}", int((j[c].astype(str) != g[c].astype(str)).sum()), 0)
d = g[g.home_score != g.away_score]
y = (d.home_score > d.away_score).to_numpy(float)
po = (d.game_type != "REG").to_numpy()
for name, got in {"rated": len(g), "scored": len(d), "ties": len(g) - len(d), "postseason": po.sum(), "regular": (~po).sum()}.items():
    check(f"count {name}", int(got), rules["expected_counts"][name])
score = {"brier": lambda p: np.square(y - p), "logloss": lambda p: -np.log(np.where(y == 1, p, 1 - p))}
blocks = {"home_team_season": d.season.astype(str) + " " + d.home_team.replace(moved), "season": d.season}
rng = np.random.default_rng(20261230)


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
    keep0 = po if c["games"] == "postseason" else ~po
    new, old = (score[c["score"]](d[c[q]].to_numpy()) for q in ("new", "old"))
    check(f"{name}, new", new[keep0].mean(), r["new"], 1e-6)
    check(f"{name}, old", old[keep0].mean(), r["old"], 1e-6)
    lo, hi, wide = [], [], []
    for t in r["intervals"]:
        ck, keep = t["check"], keep0.copy()
        if ck == "without 2020" or ck.startswith("without season"):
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

# ---- tables without a verdict -------------------------------------------------------------------------------------
for group, k in {"regular": ~po, "postseason": po}.items():
    for t in res["levels"][group]:
        p, h = d["p_" + t["version"]].to_numpy()[k], d["half_" + t["version"]].to_numpy()[k]
        base = d.p_production.to_numpy()[k]
        got = {"games": k.sum(), "brier": np.square(y[k] - p).mean(), "correct": ((p > 0.5) == (y[k] == 1)).sum(),
               "ratings_brier": np.square(y[k] - h).mean(), "mean_move": np.abs(p - base).mean(), "largest_move": np.abs(p - base).max(),
               "other_side": ((p > 0.5) != (base > 0.5)).sum()}
        X = np.column_stack([np.ones(k.sum()), np.log(p / (1 - p))])
        b = np.zeros(2)
        for _ in range(30):  # Newton steps
            mu = 1 / (1 + np.exp(-X @ b))
            b += np.linalg.solve((X * (mu * (1 - mu))[:, None]).T @ X, X.T @ (y[k] - mu))
        got |= {"intercept": b[0], "slope": b[1]}
        for label, x in got.items():
            check(f"{group} {t['version']} {label}", x, t[label], 1e-4 if label in ("slope", "intercept") else 2e-6)
for t in res["by_season"]:
    k = ~po & (d.season == t["season"]).to_numpy()
    check(f"season {t['season']}", (score["brier"](d.p_drop_A.to_numpy()) - score["brier"](d.p_production.to_numpy()))[k].mean(), t["difference"], 2e-6)

season = pl.game_id.map(info.season)
for t in res["removed"]:
    f = flags[t["definition"]]
    check(f"late plays {t['definition']}", f.sum(), t["late"])
    check(f"games with late plays {t['definition']}", pl.game_id[f].nunique(), t["games_with_late"])
    for side, col in (("off", "posteam"), ("def", "defteam")):
        n = pd.Series(f, index=pl.index).groupby([season, pl[col]]).agg(["sum", "size"])
        x = ts.set_index(["season", "team"]).loc[n.index]
        check(f"late plays by team-season {t['definition']} {side}", np.abs(x[f"{side}_late_{t['definition']}"] - n["sum"]).max(), 0)
        share = 100 * n["sum"] / n["size"]
        for stat in ("min", "median", "max"):
            check(f"share {t['definition']} {side} {stat}", getattr(share, stat)(), t[f"{side}_{stat}"], 1e-6)

print(f"{done} figures compared; largest gap in a range end: {worst:.1%} of the range's width")
if bad:
    print("\n".join(bad[:40]))
    print(f"{len(bad)} disagree")
    sys.exit(1)
print("every figure agrees")
