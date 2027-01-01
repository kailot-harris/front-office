"""Second derivation of the live win chance study on playoff games (NFL_analytics#516).

Shares no function with the R study. From the raw play states the study exported to its work folder it
works out the play list, the features, each season's fit (own Newton solver), the score-and-clock
baseline, scores, differences, block ranges, verdict words and the answer. Taken from the study: the R
file reader, the committed pre-game margins and each fold's expected-points table.

    python tools/live_wp_playoffs_check.py <work folder>            exit 1 if anything is off
    python tools/live_wp_playoffs_check.py <work folder> --plant    plants errors first; must exit 1
"""
import json
import sys
from pathlib import Path

import numpy as np
import pandas as pd
from scipy.special import expit

BASE = "docs/research/live_wp_playoffs_"
plant = "--plant" in sys.argv
work = Path([a for a in sys.argv[1:] if a != "--plant"][0])
res = json.loads(Path(BASE + "study_results.json").read_text(encoding="utf-8"))
rules = json.loads(Path(BASE + "rules.json").read_text(encoding="utf-8"))
SCORE_TOL, RANGE_TOL = 1e-5, 0.12   # both set in the rules before the run
bad, done = [], 0


def check(label, got, want, tol=0.0):
    global done
    done += 1
    if not abs(float(got) - float(want)) <= tol:
        bad.append(f"{label}: {got} here, {want} in the study")


def same(label, got, want):
    global done
    done += 1
    if got != want:
        bad.append(f"{label}: {got!r} here, {want!r} in the study")


# ---- plays from the raw rows ---------------------------------------------------------------------
lo_s, hi_s = rules["seasons"]["scored"]
first = rules["seasons"]["train_first"]
games = pd.read_csv(rules["pregame_input"]["file"], keep_default_na=False, na_values=["NA"]).set_index("game_id")
raw = pd.concat([pd.read_csv(work / f"raw_{s}.csv", keep_default_na=False, na_values=["NA"]) for s in range(first, hi_s + 1)], ignore_index=True)
if plant:
    playoff = raw[(raw.season_type == "POST") & (raw.season == lo_s + 5)]
    one = playoff.game_id.iloc[0]
    raw.loc[raw.game_id == one, "result"] *= -1
    turned = (raw.season_type == "POST") & (raw.season == lo_s + 8)
    raw.loc[turned, "score_differential"] *= -1
need = ["posteam", "down", "ydstogo", "yardline_100", "score_differential", "quarter_seconds_remaining", "result", "home_timeouts_remaining", "away_timeouts_remaining"]
d = raw[raw[need].notna().all(axis=1) & (raw.ydstogo >= 1) & (raw.result != 0)].copy()
for c in ["margin_forecast", "game_type", "neutral", "home_team_season", "home_score", "away_score"]:
    d[c] = d.game_id.map(games[c])
d = d[d.margin_forecast.notna()]
home = (d.posteam == d.home_team).to_numpy()
sign = np.where(home, 1.0, -1.0)
lead = sign * d.score_differential.to_numpy(float)
qtr, clock = d.qtr.to_numpy(int), d.quarter_seconds_remaining.to_numpy(float)
y = (d.result > 0).to_numpy(float)
post = (d.season_type == "POST").to_numpy()
season = d.season.to_numpy(int)
# seconds left: whole game in regulation, this period only in overtime
left = np.where(qtr <= 4, 900.0 * (4 - np.minimum(qtr, 4)) + clock, clock)
frac = left / 3600.0
ot = (qtr > 4).astype(float)
margin = d.margin_forecast.to_numpy(float)
timeouts = np.clip(d.home_timeouts_remaining, 0, 3).to_numpy(float) - np.clip(d.away_timeouts_remaining, 0, 3).to_numpy(float)
tables = {t["season"]: t["ep"] for t in json.loads((work / "ep_tables.json").read_text())}


def grid_points(rows, table):
    """Expected points for the home club: straight-line reading between the table's grid points."""
    yd, yl = np.array(table["ydstogo_breaks"], float), np.array(table["yardline_breaks"], float)
    v = np.array(table["values"], float)
    a = np.interp(d.ydstogo.to_numpy(float)[rows], yd, np.arange(len(yd)))
    b = np.interp(d.yardline_100.to_numpy(float)[rows], yl, np.arange(len(yl)))
    i, j = np.minimum(a.astype(int), len(yd) - 2), np.minimum(b.astype(int), len(yl) - 2)
    a, b, k = a - i, b - j, d.down.to_numpy(int)[rows] - 1
    ep = (1 - a) * ((1 - b) * v[k, i, j] + b * v[k, i, j + 1]) + a * ((1 - b) * v[k, i + 1, j] + b * v[k, i + 1, j + 1])
    return ep * sign[rows]


def design(rows, table):
    ep, l, f, o, t = grid_points(rows, table), lead[rows], frac[rows], ot[rows], timeouts[rows]
    scaled = l / np.sqrt(f + 0.005)
    return np.column_stack([np.ones(len(rows)), scaled, l, scaled * f, margin[rows], margin[rows] * f, ep, ep * f, home[rows], o, l * o, ep * o, t, t * f, t * scaled])


def solve(x, target):
    """Logistic regression by damped Newton steps on columns scaled to unit standard deviation."""
    used = x.any(0)   # a column of zeros (the overtime lead before 2012) has no weight to find
    if not used.all():
        w = np.zeros(x.shape[1])
        w[used] = solve(x[:, used], target)
        return w
    size = np.where(x.std(0) > 0, x.std(0), 1.0)
    x = x / size
    w = np.zeros(x.shape[1])
    loss = lambda c: np.logaddexp(0, x @ c).sum() - target @ (x @ c)
    now = loss(w)
    for _ in range(60):
        p = expit(x @ w)
        step = np.linalg.solve((x * (p * (1 - p))[:, None]).T @ x, x.T @ (target - p))
        while loss(w + step) > now + 1e-9:
            step /= 2
        w, new = w + step, loss(w + step)
        # Judged by the loss alone: in some early seasons the leader won every scored overtime with a lead,
        # so the overtime lead weight has no finite answer and its steps never shrink.
        if abs(now - new) < 1e-7:
            break
        now = new
    return w / size


p = np.full(len(d), np.nan)
published = {int(k): v for k, v in rules["must_match_first"]["published"].items()}
clip = lambda q: np.clip(q, 1e-6, 1 - 1e-6)
logloss = lambda q, t: -(t * np.log(clip(q)) + (1 - t) * np.log(clip(1 - q)))
train_plays = {r["season"]: r["plays"] for r in res["audit"]["train_plays"]}
for s in range(lo_s, hi_s + 1):
    tr = np.flatnonzero(~post & (season < s))
    same(f"{s} training plays", len(tr), train_plays[s])
    w = solve(design(tr, tables[s]), y[tr])
    te = np.flatnonzero(season == s)
    p[te] = expit(design(te, tables[s]) @ w)
for r in res["audit"]["bakeoff_match"]:
    k = (season == r["season"]) & ~post
    check(f"{r['season']} regular season, all periods", logloss(p[k], y[k]).mean(), r["here"], SCORE_TOL)
    same(f"{r['season']} published figure", r["published"], published[r["season"]])



def normal_curve(z):
    """Abramowitz and Stegun 7.1.26, which the baseline is defined with; it is off by up to 1.5e-7, and
    that shows in the log loss of the most lopsided plays, so the exact curve would not do here."""
    x = np.abs(z) / np.sqrt(2)
    u = 1 / (1 + 0.3275911 * x)
    tail = np.polyval([1.061405429, -1.453152027, 1.421413741, -0.284496736, 0.254829592, 0], u) * np.exp(-x * x) / 2
    return np.where(z >= 0, 1 - tail, tail)


keep = (season >= lo_s) & (qtr <= 4)
with np.errstate(divide="ignore", invalid="ignore"):
    b = normal_curve((lead + margin * frac) / (12.6 * np.sqrt(frac)))
b = np.where(left <= 0, np.where(lead > 0, 1.0, np.where(lead < 0, 0.0, 0.5)), b)
t = d[keep].reset_index(drop=True)
P, B, Y, Q = p[keep], b[keep], y[keep], post[keep]
t = t.assign(post=Q, plays=1.0, ll_m=logloss(P, Y), ll_b=logloss(B, Y), br_m=(P - Y) ** 2, br_b=(B - Y) ** 2, own=(P - Y) ** 2 - P * (1 - P), y=Y)

# ---- counts ----------------------------------------------------------------------------------------
want = rules["expected_counts"]
one = t.drop_duplicates("game_id")
for label, got in {"games_regular": (~one.post).sum(), "games_postseason": one.post.sum(), "plays_regular": (~Q).sum(), "plays_postseason": Q.sum(),
                   "blocks_home_team_season": one.home_team_season.nunique(), "blocks_season": one.season.nunique(), "blocks_game": len(one),
                   "postseason_neutral": (one.post & one.neutral).sum(), "regular_neutral": (~one.post & one.neutral).sum(),
                   "plays_at_zero_clock_both_groups": ((t.qtr == 4) & (t.quarter_seconds_remaining == 0)).sum(),
                   "duplicate_plays": d.duplicated(["game_id", "play_id"]).sum()}.items():
    check("count, " + label, got, want[label])
for name, n in want["postseason_by_round"].items():
    check("count, " + name, (one.game_type == name).sum(), n)
won = one[one.post]
check("playoff winners against the schedule's scores", int((won.y != (won.home_score > won.away_score)).sum()), 0)

# ---- per-game file -----------------------------------------------------------------------------------
cols = ["plays", "ll_m", "ll_b", "br_m", "br_b", "own"]
g = t.groupby("game_id", sort=True).agg({**{c: "sum" for c in cols}, "season": "first", "neutral": "first", "home_team_season": "first", "post": "first", "y": "first"}).reset_index()
theirs = pd.read_csv(BASE + "study_games.csv", keep_default_na=False).sort_values("game_id").reset_index(drop=True)
same("game list", list(g.game_id) == list(theirs.game_id), True)
for c, k in {"y": "home_won", "season": "season", "plays": "plays"}.items():
    check(f"per game, {k}", int((g[c].astype(float) != theirs[k].astype(float)).sum()), 0)
for c, k in {"ll_m": "logloss_model", "ll_b": "logloss_baseline", "br_m": "brier_model", "br_b": "brier_baseline", "own": "own_model"}.items():
    check(f"per game, {k}, largest gap per play", ((g[c] - theirs[k]) / g.plays).abs().max(), 0, SCORE_TOL)

# ---- comparisons -------------------------------------------------------------------------------------
NAMES = ["playoff_advantage", "advantage_change", "own_gap", "playoff_advantage_brier"]


def figures(po, re):
    po, re = po / po[..., :1], re / re[..., :1]
    adv = po[..., 1] - po[..., 2]
    return np.stack([adv, adv - (re[..., 1] - re[..., 2]), po[..., 5] - re[..., 5], po[..., 3] - po[..., 4]], -1)


S, isp = g[cols].to_numpy(float), g.post.to_numpy(bool)
checks = {"all games": np.ones(len(g), bool), "without 2020": (g.season != 2020).to_numpy(), "without neutral-site games": ~g.neutral.to_numpy(bool)}
checks.update({f"without season {s}": (g.season != s).to_numpy() for s in range(lo_s, hi_s + 1)})
rng = np.random.default_rng(20261230)
mine = {}
for block in rules["blocks"]:
    code = pd.factorize(g.game_id if block == "game" else g[block])[0]
    k = code.max() + 1
    draws = rng.multinomial(k, np.full(k, 1 / k), size=rules["n_boot"]).astype(float)
    for ck, use in checks.items():
        tot = lambda who: np.stack([np.bincount(code, S[:, c] * (use & who), k) for c in range(6)], 1)
        a, r = tot(isp), tot(~isp)
        est, sim = figures(a.sum(0), r.sum(0)), figures(draws @ a, draws @ r)
        for i, n in enumerate(NAMES):
            who = use if n in ("advantage_change", "own_gap") else use & isp
            mine[n, ck, block] = (est[i], *np.quantile(sim[:, i], [0.025, 0.975]), len(np.unique(code[who])))


def words(lo, hi, smallest):
    lo, hi = np.round(lo, 5), np.round(hi, 5)
    if (hi < 0).all():
        return "better" if (-hi > smallest).all() else "better, by less than the difference that matters"
    if (lo > 0).all():
        return "worse" if (lo > smallest).all() else "worse, by less than the difference that matters"
    if ((lo <= 0) & (hi >= 0)).all():
        return "cannot be told apart"
    return "cannot be told apart (checks disagree)"


same("comparisons", list(res["comparisons"]), NAMES)
said, widest = {}, 0.0
for n in NAMES:
    c = res["comparisons"][n]
    small = rules["smallest_difference"]["logloss" if n in NAMES[:2] else "brier"]
    same(f"{n}, rows", {(r["check"], r["block"]) for r in c["intervals"]}, {(a, b) for m, a, b in mine if m == n})
    for r in c["intervals"]:
        est, lo, hi, blocks = mine[n, r["check"], r["block"]]
        label, width = f"{n}, {r['check']}, {r['block']}", r["hi"] - r["lo"]
        check(label, est, r["estimate"], SCORE_TOL)
        check(label + ", low end", lo, r["lo"], RANGE_TOL * width)
        check(label + ", high end", hi, r["hi"], RANGE_TOL * width)
        check(label + ", blocks", blocks, r["n_blocks"])
        widest = max(widest, abs(lo - r["lo"]) / width, abs(hi - r["hi"]) / width)
    rows = np.array([mine[n, r["check"], r["block"]][1:3] for r in c["intervals"]])
    said[n] = words(rows[:, 0], rows[:, 1], small)
    same(f"{n}, verdict", said[n], c["verdict"])
    half = max((mine[n, "all games", b][2] - mine[n, "all games", b][1]) / 2 for b in rules["blocks"])
    check(f"{n}, detectable", half, c["detectable"], RANGE_TOL * 2 * c["detectable"])
    same(f"{n}, too few", said[n].startswith("cannot be told apart") and half > small, c["too_few_to_judge"])


# ---- pass mark ---------------------------------------------------------------------------------------
def calibration_error(q, out):
    order = np.argsort(q, kind="stable")
    n = len(q)
    group = np.ceil(np.arange(1, n + 1) * 10 / n)
    return sum((group == i).sum() / n * abs(q[order][group == i].mean() - out[order][group == i].mean()) for i in range(1, 11))


a = res["answer"]
ece_m, ece_b = calibration_error(P[Q], Y[Q]), calibration_error(B[Q], Y[Q])
check("calibration error, model", ece_m, a["calibration_error"]["model"], SCORE_TOL)
check("calibration error, baseline", ece_b, a["calibration_error"]["baseline"], SCORE_TOL)
late = (g.season >= 2018).to_numpy()
recent = figures(S[late & isp].sum(0), S[late & ~isp].sum(0))
check("2018-2025, playoff_advantage", recent[0], a["recent"]["playoff_advantage"], SCORE_TOL)
check("2018-2025, advantage_change", recent[1], a["recent"]["advantage_change"], SCORE_TOL)
top = max(mine["advantage_change", "all games", b][2] for b in rules["blocks"])
yes = {"advantage_better": said["playoff_advantage"].startswith("better"), "kept_half": bool(top < 0.025), "calibration": bool(ece_m <= ece_b),
       "recent_seasons": bool(recent[0] < 0 and recent[1] < 0.025)}
answer = "no" if any(said[n].startswith("worse") for n in NAMES[:3]) else "yes" if all(yes.values()) else "cannot tell"
same("yes conditions", yes, a["yes"])
same("answer", answer, a["answer"])

# ---- shown without a verdict ---------------------------------------------------------------------------
desc = res["descriptive"]


def level(label, k, row):
    row = row[0] if isinstance(row, list) else row
    for name, got in {"games": t.game_id[k].nunique(), "plays": k.sum(), "logloss_model": t.ll_m[k].mean(), "logloss_baseline": t.ll_b[k].mean(), "brier_model": t.br_m[k].mean(),
                      "brier_baseline": t.br_b[k].mean(), "calibration_error_model": calibration_error(P[k], Y[k]), "calibration_error_baseline": calibration_error(B[k], Y[k]),
                      "expected_brier_model": (P[k] * (1 - P[k])).mean()}.items():
        check(f"{label}, {name}", got, row[name], 0 if name in ("games", "plays") else SCORE_TOL)


level("playoffs", Q, desc["levels"]["postseason"])
level("regular season", ~Q, desc["levels"]["regular"])
for who, k in {"postseason": Q, "regular": ~Q}.items():
    for r in desc["by_quarter"][who]:
        level(f"{who}, quarter {r['period']}", k & (t.qtr == r["period"]).to_numpy(), r)
for r in desc["by_round"]:
    level(r["game_type"], Q & (t.game_type == r["game_type"]).to_numpy(), r)
for r in desc["by_season"]:
    level(f"playoffs of {r['season']}", Q & (t.season == r["season"]).to_numpy(), r)
went = set(d.game_id[post & (season >= lo_s) & (qtr > 4)])
check("playoff games that reached overtime", len(went), want["postseason_games_that_reached_overtime"])
level("reached overtime", Q & t.game_id.isin(went).to_numpy(), desc["overtime"]["reached"])
level("no overtime", Q & ~t.game_id.isin(went).to_numpy(), desc["overtime"]["rest"])

print(f"{done} checks, {len(bad)} off; answer here: {answer}; largest range-end gap {100 * widest:.1f}% of the range's width")
print("\n".join(bad[:25]))
sys.exit(1 if bad else 0)
