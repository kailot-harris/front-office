"""Second derivation for the rest and schedule study (NFL_analytics#484).

Works from the schedule alone plus three columns it cannot rebuild (ridge margin, quarterback
adjustment, old term), and shares no code with R/nfl_rest_schedule.R: own rest and travel inputs, own
Elo, own least squares, own ridge (stacked least squares), own bootstrap (another random generator).

  Rscript -e "write.csv(readRDS('cache/schedules_cache.rds'), 'schedule.csv', row.names = FALSE)"
  python tools/nfl_rest_schedule_recheck.py schedule.csv [--holdout] [--planted]
"""
import json
import math
import re
import sys
from pathlib import Path

import numpy as np
import pandas as pd

HERE = Path("docs/research")
RULES = json.loads((HERE / "nfl_rest_schedule_rules.json").read_text(encoding="utf-8"))
MOVED = {"OAK": "LV", "SD": "LAC", "STL": "LA"}
RNG = np.random.default_rng(20260484)
problems = []


def agree(what, mine, theirs, tol):
    gap = float(np.max(np.abs(np.asarray(mine, float) - np.asarray(theirs, float))))
    ok = gap <= tol
    print(f"{'ok  ' if ok else 'FAIL'} {what}: largest gap {gap:.3g} (allowed {tol:g})")
    if not ok:
        problems.append(what)


def norm_cdf(x):
    return np.array([0.5 * math.erfc(-v / math.sqrt(2)) for v in np.asarray(x, float)])


def stadium_table():
    """Coordinates and time zones, read as text from fatigue_engine.R."""
    text = "\n".join(t.split("#")[0] for t in Path("fatigue_engine.R").read_text(encoding="utf-8").splitlines())
    found = {}
    for start in ("NFL_STADIUM_DB <-", ".HISTORICAL_STADIUM_DB <-"):
        table = text[text.index(start):]
        column = {}
        for name in ("team", "lat", "lon", "timezone_offset"):
            body = re.search(r"\b" + name + r"\s*=\s*c\(([^)]*)\)", table)[1]
            column[name] = [v.strip().strip('"') for v in body.split(",")]
        for t, la, lo, z in zip(*column.values(), strict=True):
            found[t] = (float(la), float(lo), float(z))
    assert len(found) == 35, f"{len(found)} stadiums"
    return found


def miles(a, b):
    """Great-circle distance by unit vectors, not the haversine formula."""
    v = [np.array([math.cos(math.radians(p[0])) * math.cos(math.radians(p[1])),
                   math.cos(math.radians(p[0])) * math.sin(math.radians(p[1])), math.sin(math.radians(p[0]))]) for p in (a, b)]
    return math.atan2(np.linalg.norm(np.cross(*v)), float(v[0] @ v[1])) * EARTH_MILES


EARTH_MILES = 3958.8
SLOPE_TOLERANCE = 1e-6   # R's glm() stops once the deviance settles to 1e-8, which leaves the slope less exact than a mean


def inputs(schedule):
    """Walk through the schedule by date, keeping each club's last game."""
    place, last, rows = stadium_table(), {}, []
    s = schedule.sort_values(["gameday", "game_id"], kind="stable")
    for g in s.itertuples():
        neutral, r = g.location == "Neutral", {"game_id": g.game_id}
        day = pd.Timestamp(g.gameday)
        sides = {}
        for side, code in (("home", g.home_team), ("away", g.away_team)):
            club = MOVED.get(code, code)
            seen = last.get(club)
            first = seen is None or seen["season"] != g.season
            gap = None if first else (day - seen["day"]).days
            origin = code if first or seen["neutral"] else seen["site"]
            x = {"gap": gap, "rest": None if first else min(gap, 14), "short": bool(gap is not None and gap <= 5),
                 "bye": bool(gap is not None and gap >= 12)}
            for name, start in (("home", code), ("prev", origin)):
                zones = place[g.home_team][2] - place[start][2]
                x[f"miles_{name}"] = 0 if neutral else miles(place[start], place[g.home_team]) / 1000
                x[f"east_{name}"] = 0 if neutral else max(zones, 0)
                x[f"west_{name}"] = 0 if neutral else max(-zones, 0)
            sides[side] = x
            last[club] = {"season": g.season, "day": day, "neutral": neutral, "site": g.home_team}
        h, a = sides["home"], sides["away"]
        opener = h["gap"] is None or a["gap"] is None
        for k in ("rest", "short", "bye"):
            r[f"{k}_diff"] = 0 if opener else int(h[k]) - int(a[k])
        for k in ("miles_home", "east_home", "west_home", "miles_prev", "east_prev", "west_prev"):
            r[f"{k}_diff"] = h[k] - a[k]
        r.update(thursday=int(day.dayofweek == 3), monday=int(day.dayofweek == 0), both_short=int(h["short"] and a["short"]),
                 opener=int(opener), neutral=int(neutral), home_gap=h["gap"], away_gap=a["gap"])
        rows.append(r)
    return pd.DataFrame(rows).set_index("game_id")


def elo(schedule, k):
    rating, seen, out = {}, {}, {}
    s = schedule[schedule.home_score.notna()].sort_values(["gameday", "game_id"], kind="stable")
    for g in s.itertuples():
        for t in (g.home_team, g.away_team):
            if t not in rating:
                rating[t] = 1500.0
            elif seen[t] < g.season:
                rating[t] = 1500 + (rating[t] - 1500) * 2 / 3
            seen[t] = g.season
        diff = rating[g.home_team] - rating[g.away_team] + 48
        out[g.game_id] = diff / 25
        margin = g.home_score - g.away_score
        result = 0.5 + 0.5 * np.sign(margin)
        winner = diff if margin > 0 else -diff
        step = k * math.log(max(abs(margin), 1) + 1) * 2.2 / (0.001 * winner + 2.2) * (result - 1 / (1 + 10 ** (-diff / 400)))
        rating[g.home_team] += step
        rating[g.away_team] -= step
    return pd.Series(out)


def least_squares(x, y):
    keep = x.std(0) > 0
    b = np.zeros(x.shape[1])
    design = np.column_stack([np.ones(len(x)), x[:, keep]])
    b[keep] = np.linalg.lstsq(design, y, rcond=None)[0][1:]
    return b


def ridge(x, y, lam):
    b = np.zeros(x.shape[1])
    sd = x.std(0)
    keep = sd > 0
    if math.isinf(lam):
        return b
    z = (x[:, keep] - x[:, keep].mean(0)) / sd[keep]
    k = keep.sum()
    stacked = np.vstack([z, np.eye(k) * math.sqrt(lam * len(y))])
    b[keep] = np.linalg.lstsq(stacked, np.concatenate([y - y.mean(), np.zeros(k)]), rcond=None)[0] / sd[keep]
    return b


def choose_ridge(x, y, season):
    grid = [10 ** (e / 4) for e in range(-16, 13)] + [math.inf]
    best = None
    for lam in grid:
        sse = 0.0
        for s in np.unique(season):
            o = season == s
            b = ridge(x[~o], y[~o], lam)
            sse += float(np.sum((y[o] - y[~o].mean() - (x[o] - x[~o].mean(0)) @ b) ** 2))
        if best is None or sse <= best[0]:
            best = (sse, lam)
    return best[1], ridge(x, y, best[1])


PARTS = RULES["parts"]
MIXES = {"rest_schedule_travel": ["rest", "schedule", "travel_home"], "rest_schedule_travel_prev": ["rest", "schedule", "travel_prev"],
         "rest_schedule_travel_neutral": ["rest", "schedule", "travel_home", "neutral"]}


def names_of(c):
    return [v for p in MIXES.get(c, [c]) for v in PARTS[p]]


def adjustments(d, train, test):
    y = (train.home_margin - train["prod"]).to_numpy()
    out, chosen = {}, {}
    for c in list(PARTS) + list(MIXES):
        x, xt = train[names_of(c)].to_numpy(float), test[names_of(c)].to_numpy(float)
        if c in MIXES:
            chosen[c], b = choose_ridge(x, y, train.season.to_numpy())
        else:
            b = least_squares(x, y)
        out[c] = (xt - x.mean(0)) @ b
    out["old_term_full"], out["old_term_half"] = test.old_term.to_numpy(), test.old_term.to_numpy() / 2
    out["constant_only"] = np.full(len(test), y.mean())
    return out, chosen


def interval(diff, block, reps=4000):
    code, _ = pd.factorize(pd.Series(block))
    total, size = np.bincount(code, diff), np.bincount(code)
    pick = RNG.integers(0, len(size), (reps, len(size)))
    return np.quantile(total[pick].sum(1) / size[pick].sum(1), [0.025, 0.975])


def blocks(d):
    club = d.home_team.replace(MOVED)
    season = d.season.astype(str)
    return {"season_week": season + "_" + d.week.astype(str), "home_team_season": season + "_" + club, "season": season}


def score(p, y):
    q = np.clip(p, 1e-6, 1 - 1e-6)
    return (p - y) ** 2, -(y * np.log(q) + (1 - y) * np.log(1 - q))


def slope(p, y):
    """Logistic regression of result on log-odds, by Newton steps."""
    x = np.column_stack([np.ones(len(p)), np.log(p / (1 - p))])
    b = np.zeros(2)
    for _ in range(50):
        m = 1 / (1 + np.exp(-x @ b))
        b += np.linalg.solve((x * (m * (1 - m))[:, None]).T @ x, x.T @ (y - m))
    return b[1]


def compare(d, saved, label, checks):
    y = (d.home_margin > 0).to_numpy(float)
    base = score(norm_cdf(d["prod"] / 12.6), y)
    agree(f"{label} production Brier, log loss", [base[0].mean(), base[1].mean()], [saved["production"][k] for k in ("brier", "logloss")], 1e-8)
    agree(f"{label} production slope", slope(norm_cdf(d["prod"] / 12.6), y), saved["production"]["slope"], SLOPE_TOLERANCE)
    for c in saved["compare"]:
        p = norm_cdf((d["prod"] + d[f"adj_{c}"]) / 12.6)
        mine, ref = score(p, y), saved["compare"][c]
        agree(f"{label} {c} Brier, log loss", [mine[0].mean(), mine[1].mean()], [ref["scores"][k] for k in ("brier", "logloss")], 1e-8)
        agree(f"{label} {c} slope", slope(p, y), ref["scores"]["slope"], SLOPE_TOLERANCE)
        for i, name in enumerate(("brier", "logloss")):
            diff = mine[i] - base[i]
            for check, keep in checks.items():
                keep = np.asarray(keep)
                for b, ids in blocks(d[keep]).items():
                    r = ref[name][check][b]
                    lo, hi = interval(diff[keep], ids.to_numpy())
                    width = r["high"] - r["low"]
                    # two random generators: ends may differ by a tenth of the interval's width
                    if abs(diff[keep].mean() - r["estimate"]) > 1e-9 or max(abs(lo - r["low"]), abs(hi - r["high"])) > 0.10 * width + 1e-12:
                        problems.append(f"{label} {c} {name} {check} {b}")
                        print("FAIL", problems[-1], diff[keep].mean(), lo, hi, r)
    print(f"done {label}: estimates and intervals for {len(saved['compare'])} candidates, {len(checks)} game sets, 3 block choices")


def main():
    schedule = pd.read_csv(sys.argv[1])
    if "--planted" in sys.argv:   # one game moved by a day: the run must then fail
        row = schedule.index[schedule.game_id == ("2026_08_PHI_WAS" if "--holdout" in sys.argv else "2015_08_MIA_NE")][0]
        schedule.loc[row, "gameday"] = str((pd.Timestamp(schedule.gameday[row]) + pd.Timedelta(days=1)).date())
    x = inputs(schedule)
    k28 = elo(schedule, 28)
    hold = "--holdout" in sys.argv
    saved_rows = pd.read_csv(HERE / ("nfl_rest_schedule_holdout_games.csv" if hold else "nfl_rest_schedule_games_all.csv")).set_index("game_id")
    d = x.loc[saved_rows.index].join(schedule.set_index("game_id")[["season", "week", "game_type", "home_team", "away_team", "home_score", "away_score"]])
    d = d.join(saved_rows[["ridge_margin", "qb_shift", "old_term"]])
    d["home_margin"] = d.home_score - d.away_score
    d["prod"] = 0.5 * d.ridge_margin + 0.5 * k28.loc[d.index] + d.qb_shift
    listed = [v for p in PARTS.values() for v in p]
    # Distances use a different formula and constant precision; everything else must be the same number.
    for v in listed:
        agree(f"input {v}", d[v], saved_rows[v], 1e-5 if v.startswith("miles") else 0)
    agree("Elo margin", k28.loc[d.index], saved_rows.elo_margin, 1e-8)
    agree("production margin", d["prod"], saved_rows.prod_margin, 1e-8)

    if hold:
        frozen = json.loads((HERE / "nfl_rest_schedule_frozen.json").read_text())
        for c, f in frozen.items():
            d[f"adj_{c}"] = f["constant"] if c == "constant_only" else sum((d[v] - f["center"][v]) * f["weights"][v] for v in names_of(c))
        d["adj_old_term_full"], d["adj_old_term_half"] = d.old_term, d.old_term / 2
        compare(d, json.loads((HERE / "nfl_rest_schedule_holdout_results.json").read_text()), "2026", {"all": np.ones(len(d), bool)})
    else:
        fit = json.loads((HERE / "nfl_rest_schedule_fit_results.json").read_text())
        weights = pd.read_csv(HERE / "nfl_rest_schedule_weights.csv")
        parts = []
        for s in RULES["test_seasons"]:
            train = d[(d.season >= RULES["train_start"]) & (d.season < s) & (d.game_type == "REG")]
            test = d[d.season == s].copy()
            adj, chosen = adjustments(d, train, test)
            for c, lam in chosen.items():
                theirs = weights[(weights.test_season == s) & (weights.candidate == c)].penalty.iloc[0]
                if not (math.isinf(lam) and math.isinf(theirs)) and not math.isclose(lam, theirs, rel_tol=1e-9):
                    problems.append(f"penalty {c} {s}: {lam} v {theirs}")
            for c, v in adj.items():
                test[f"adj_{c}"] = v
            parts.append(test)
        w = pd.concat(parts)
        reg = w[(w.game_type == "REG") & (w.home_margin != 0)]
        checks = {"all": np.ones(len(reg), bool), "without_2020": reg.season != 2020, "without_2022": reg.season != 2022, "without_neutral": reg.neutral == 0}
        checks.update({f"leave_out_{s}": reg.season != s for s in RULES["test_seasons"]})
        compare(reg, fit, "2009-2025", checks)
        post = w[(w.game_type != "REG") & (w.home_margin != 0)]
        compare(post, fit["postseason"], "postseason", {"all": np.ones(len(post), bool)})
        for label, k in [("all_seasons", {s: fit["elo_k"]["all_seasons"]["k"] for s in RULES["test_seasons"]}),
                         ("earlier_seasons", {int(s): v for s, v in fit["elo_k"]["earlier_seasons"]["k"].items()})]:
            runs, cache = [], {}
            for s in RULES["test_seasons"]:
                if k[s] not in cache:
                    cache[k[s]] = elo(schedule, k[s])
                e = d.assign(prod=0.5 * d.ridge_margin + 0.5 * cache[k[s]].loc[d.index] + d.qb_shift)
                train = e[(e.season >= RULES["train_start"]) & (e.season < s) & (e.game_type == "REG")]
                t = e[(e.season == s) & (e.game_type == "REG") & (e.home_margin != 0)]
                adj, _ = adjustments(e, train, t)
                runs.append(t.assign(p0=norm_cdf(t["prod"] / 12.6), p1=norm_cdf((t["prod"] + adj["rest_schedule_travel"]) / 12.6)))
            r = pd.concat(runs)
            y = (r.home_margin > 0).to_numpy(float)
            ref = fit["elo_k"][label]
            agree(f"K refit ({label}) Brier, production then primary", [((r.p0 - y) ** 2).mean(), ((r.p1 - y) ** 2).mean()],
                  [ref["production"]["brier"], ref["primary"]["scores"]["brier"]], 1e-8)
    print("ALL AGREE" if not problems else f"{len(problems)} PROBLEMS: {problems[:20]}")
    sys.exit(bool(problems))


main()
