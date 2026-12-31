"""Second derivation of the playoff forecast study (NFL_analytics#535).

Shares no function with the R study. Works from the committed per-game file, and from the schedule the
study exported to JFS_EXPORT_DIR (only the R file reader is common). It takes the forecast margin and
the quarterback shift from the study; everything after them is worked out again here: the game list,
results, win chance, all three baselines, every score, difference, block range, verdict, calibration line
and group table.

    python tools/january_forecast_check.py <export folder>            exit 1 if anything is off
    python tools/january_forecast_check.py <export folder> --plant    plants errors first; must exit 1
"""
import json
import re
import sys
from pathlib import Path
from statistics import NormalDist

import numpy as np
import pandas as pd

BASE = "docs/research/january_forecast_"
plant = "--plant" in sys.argv
folder = Path([a for a in sys.argv[1:] if a != "--plant"][0])
res = json.loads(Path(BASE + "study_results.json").read_text(encoding="utf-8"))
rules = json.loads(Path(BASE + "rules.json").read_text(encoding="utf-8"))
g = pd.read_csv(BASE + "study_games.csv", keep_default_na=False, na_values=["NA"])
s = pd.read_csv(folder / "schedule.csv", keep_default_na=False, na_values=["NA"])
bad, done = [], 0
RANGE_TOLERANCE = 0.12  # of the range's width; set before the run, for two different random streams


def check(label, got, want, tol=0.0):
    global done
    done += 1
    if not abs(got - want) <= tol:
        bad.append(f"{label}: {got} here, {want} in the study")


if plant:
    i = g.index[(g.game_type == "DIV") & (g.season == 2010)][0]
    g.loc[i, ["home_score", "away_score"]] = g.loc[i, ["away_score", "home_score"]].to_numpy()
    g.loc[g.index[5], "p"] = 1 - g.loc[g.index[5], "p"]

# ---- game list against the schedule --------------------------------------------------------------
rated = s[s.season.between(2003, 2025)]
check("schedule games not rated", len(rated) - len(g), res["audit"]["unrated_games"])
check("repeated games", g.game_id.duplicated().sum(), 0)
j = g.merge(s, on="game_id", how="left", suffixes=("", "_s"))
for c in ["season", "week", "game_type", "gameday", "home_team", "away_team", "home_score", "away_score"]:
    check(f"game list, {c}", int((j[c].astype(str) != j[c + "_s"].astype(str)).sum()), 0)
# Neutral: the schedule says so, a Super Bowl, or a game on the owner's list in config.R (the schedule
# file calls those home games).
listed = set(re.findall(r'"(\d{4}_\d\d_[A-Z]+_[A-Z]+)"', re.search(r"^NEUTRAL_SITE_GAME_IDS\s*<-\s*c\((.*?)^\)", Path("config.R").read_text(encoding="utf-8"), re.M | re.S)[1]))
s["neutral"] = (s.location == "Neutral") | (s.game_type == "SB") | s.game_id.isin(listed)
check("neutral flag", int((s.set_index("game_id").neutral.reindex(g.game_id).to_numpy() != g.neutral.to_numpy(bool)).sum()), 0)
post_s = rated[rated.game_type != "REG"].groupby("season").size()
check("postseason games a year", int(sum(post_s[y] != (11 if y < 2020 else 13) for y in range(2003, 2026))), 0)

# ---- win chance and baselines ----------------------------------------------------------------------
sigma = float(re.search(r"^NFL_MARGIN_SIGMA\s*<-\s*([0-9.]+)", Path("config.R").read_text(encoding="utf-8"), re.M)[1])
cdf = np.vectorize(NormalDist().cdf)
check("win chance from the margin", np.abs(cdf(g.margin_forecast / sigma) - g.p).max(), 0, 2e-6)
check("win chance without the quarterback shift", np.abs(cdf((g.margin_forecast - g.qb_shift) / sigma) - g.p_no_qb).max(), 0, 2e-6)
won = s[s.home_score != s.away_score].assign(home=lambda x: (x.home_score > x.away_score).astype(float))
reg = won[(won.game_type == "REG") & ~won.neutral].groupby("season").home.agg(["sum", "size"]).cumsum()
pos = won[won.game_type.isin(["WC", "DIV", "CON"])].groupby("season").home.agg(["sum", "size"]).cumsum()
g["coin"] = 0.5
g["home"] = np.where(g.neutral.astype(bool), 0.5, [reg.loc[y - 1, "sum"] / reg.loc[y - 1, "size"] for y in g.season])
g["seed"] = np.where(g.game_type == "SB", 0.5, [pos.loc[y - 1, "sum"] / pos.loc[y - 1, "size"] for y in g.season])
check("home baseline", np.abs(g.home - g.p_home).max(), 0, 1e-6)
check("seed baseline", np.abs((g.seed - g.p_seed)[g.game_type != "REG"]).max(), 0, 1e-6)

# ---- scores, ranges, verdicts ------------------------------------------------------------------------
d = g[g.home_score != g.away_score].reset_index(drop=True)
y = (d.home_score > d.away_score).to_numpy(float)
po = (d.game_type != "REG").to_numpy()
for name, got in {"rated": len(g), "scored": len(d), "ties": len(g) - len(d), "postseason": po.sum(), "regular": (~po).sum()}.items():
    check(f"count {name}", int(got), rules["expected_counts"][name])


def brier(p):
    return np.square(y - p)


def logloss(p):
    return -np.log(np.where(y == 1, p, 1 - p))


p = d.p.to_numpy()
own = (y - p) * (1 - 2 * p)  # the same quantity as (p - y)^2 - p(1 - p), written another way
blocks = {"home_team_season": d.home_team_season, "season": d.season, "game": d.game_id}
rng = np.random.default_rng(20261229)


def ranges(x, keep, block, two_groups):
    """Range by multinomial block weights; a paired mean uses the playoff games only."""
    use = keep if two_groups else keep & po
    codes, names = pd.factorize(block[use])
    k = len(names)
    cols = [x[use] * po[use], po[use] * 1.0] + ([x[use] * ~po[use], ~po[use] * 1.0] if two_groups else [])
    tot = np.stack([np.bincount(codes, c, k) for c in cols])
    out = []
    for _ in range(4):
        w = rng.multinomial(k, np.full(k, 1 / k), size=500) @ tot.T
        out.append(w[:, 0] / w[:, 1] - (w[:, 2] / w[:, 3] if two_groups else 0))
    return np.quantile(np.concatenate(out), [0.025, 0.975]), k


def words(lo, hi, small):
    lo, hi = np.round(lo, 5), np.round(hi, 5)
    if (hi < 0).all():
        return "better" if (hi < -small).all() else "better, by less than the difference that matters"
    if (lo > 0).all():
        return "worse" if (lo > small).all() else "worse, by less than the difference that matters"
    return "cannot be told apart" if ((lo <= 0) & (hi >= 0)).all() else "cannot be told apart (checks disagree)"


series = {"gap_brier": brier(p), "gap_logloss": logloss(p), "gap_own": own}
for b in ["coin", "home", "seed"]:
    series[f"{b}_brier"] = brier(p) - brier(d[b].to_numpy())
    series[f"{b}_logloss"] = logloss(p) - logloss(d[b].to_numpy())
check("comparisons", int(set(series) != set(res["comparisons"])), 0)
worst = 0.0
for name, x in series.items():
    r = res["comparisons"][name]
    two = name.startswith("gap")
    small = rules["smallest_difference"]["logloss" if "logloss" in name else "brier"]
    lo, hi, half = [], [], []
    for t in r["intervals"]:
        c = t["check"]
        keep = np.ones(len(d), bool)
        if c == "without 2020" or c.startswith("without season"):
            keep = (d.season != int(c.split()[-1])).to_numpy()
        elif c == "without neutral-site games":
            keep = ~d.neutral.to_numpy(bool)
        elif c != "all games in the set":
            bad.append(f"unknown check {c}")
        est = x[keep & po].mean() - (x[keep & ~po].mean() if two else 0)
        q, k = ranges(x, keep, blocks[t["block"]], two)
        where = f"{name}, {c}, {t['block']}"
        check(where, est, t["estimate"], 5e-6)
        check(where + ", blocks", k, t["n_blocks"])
        off = max(abs(q[0] - t["lo"]), abs(q[1] - t["hi"])) / (t["hi"] - t["lo"])
        worst = max(worst, off)
        check(where + ", range", off, 0, RANGE_TOLERANCE)
        lo.append(q[0]); hi.append(q[1])
        if c == "all games in the set":
            half.append((t["hi"] - t["lo"]) / 2)
    v = words(np.array(lo), np.array(hi), small)
    done += 1
    if v != r["verdict"]:
        bad.append(f"{name}: '{v}' here, '{r['verdict']}' in the study")
    check(name + ", detectable", max(half), r["detectable"], 1e-7)
    check(name + ", too few", v.startswith("cannot") and max(half) > small, r["too_few_to_judge"])

# ---- groups and calibration ------------------------------------------------------------------------------
for name, k in {"postseason": po, "regular": ~po}.items():
    r = res["levels"][name]
    for label, got in {"brier": brier(p)[k].mean(), "logloss": logloss(p)[k].mean(), "correct": ((p > 0.5) == (y == 1))[k].sum(),
                       "home_won": y[k].sum(), "forecast_home": p[k].mean(), "expected_brier": (p * (1 - p))[k].mean(),
                       "favourite": np.maximum(p, 1 - p)[k].mean(), "games": k.sum()}.items():
        check(f"{name} {label}", got, r[label], 5e-6)
    X = np.column_stack([np.ones(k.sum()), np.log(p[k] / (1 - p[k]))])
    b = np.zeros(2)
    for _ in range(30):  # Newton steps
        mu = 1 / (1 + np.exp(-X @ b))
        b += np.linalg.solve((X * (mu * (1 - mu))[:, None]).T @ X, X.T @ (y[k] - mu))
    lines = {t["figure"]: t["estimate"] for t in res["calibration"]["lines"] if t["group"] == name}
    check(f"{name} intercept", b[0], lines["intercept"], 1e-4)
    check(f"{name} slope", b[1], lines["slope"], 1e-4)
    check(f"{name} home wins beyond forecast", (y - p)[k].mean(), lines["home_beyond"], 5e-6)
    groups = res["calibration"][name]
    order = np.argsort(p[k], kind="stable")
    start = 0
    for t in groups:
        part = order[start:start + t["games"]]
        start += t["games"]
        check(f"{name} group {t['group']} wins", y[k][part].sum(), t["home_won"], 1)  # equal rounded forecasts may swap sides
        check(f"{name} group {t['group']} forecast", p[k][part].mean(), t["forecast"], 5e-6)
    check(f"{name} group games", start, int(k.sum()))
for t in res["by_season"]:
    k = po & (d.season == t["season"]).to_numpy()
    check(f"postseason {t['season']}", brier(p)[k].mean(), t["brier"], 5e-6)
    check(f"postseason {t['season']} correct", ((p > 0.5) == (y == 1))[k].sum(), t["correct"])

print(f"{done} figures compared; largest gap in a range end: {worst:.1%} of the range's width")
if bad:
    print("\n".join(bad[:40]))
    print(f"{len(bad)} disagree")
    sys.exit(1)
print("every figure agrees")
