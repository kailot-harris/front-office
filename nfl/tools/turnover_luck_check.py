"""Second derivation of the turnover luck study (NFL_analytics#527).

Shares no function with the R study. From the plays and schedules the study exported to TLS_EXPORT_DIR
(only the R file reader is common) it works out again: every team-game count, the split-half,
year-to-year and rest-of-season figures, the variance split, the league rates and points per event of
each season, the four adjusted averages, the walk-forward inputs of every game, scores, differences,
ranges, verdicts and this season's list. Taken from the study: the Elo half, the quarterback shift and
the weights the ridge fit puts on its inputs. For the last it only tests that, within a season, the
ratings half is one straight-line function of the inputs worked out here.

    python -I tools/turnover_luck_check.py <export folder>            exit 1 if anything is off
    python -I tools/turnover_luck_check.py <export folder> --plant    plants errors first; must exit 1
"""
import json
import re
import site
import sys
from pathlib import Path
from statistics import NormalDist

sys.path.append(site.getusersitepackages())  # -I leaves it out; numpy and pandas may be there
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

BASE = "docs/research/turnover_luck_"
plant = "--plant" in sys.argv
folder = Path([a for a in sys.argv[1:] if a != "--plant"][0])
res = json.loads(Path(BASE + "study_results.json").read_text(encoding="utf-8"))
rules = json.loads(Path(BASE + "rules.json").read_text(encoding="utf-8"))
config = Path("config.R").read_text(encoding="utf-8")
read = dict(keep_default_na=False, na_values=["NA", ""], low_memory=False)  # some plays have an empty team name
g = pd.read_csv(BASE + "study_games.csv", **read)
tg = pd.read_csv(BASE + "study_team_games.csv", **read)
allp = pd.read_csv(folder / "plays.csv", **read)
now_p = pd.read_csv(folder / "plays_2026.csv", **read)
cached = pd.read_csv(folder / "cached.csv", **read)
sall = pd.read_csv(folder / "schedule_all.csv", **read)
s = pd.read_csv(folder / "schedule.csv", **read)
rt = pd.read_csv(folder / "ratings.csv", **read)
scale = float((folder / "scale.txt").read_text())
bad, done, worst = [], 0, 0.0
RANGE_TOLERANCE = 0.12  # of the range's width; set before the run, for two different random streams
moved = {"OAK": "LV", "SD": "LAC", "STL": "LA"}
rng = np.random.default_rng(20261231)


def check(label, got, want, tol=0.0):
    global done
    done += 1
    got, want = (np.nan if x is None else float(x) for x in (got, want))
    if not (abs(got - want) <= tol or (np.isnan(got) and np.isnan(want))):
        bad.append(f"{label}: {got} here, {want} in the study")


def check_range(label, lo, hi, want_lo, want_hi):
    global worst
    off = max(abs(lo - want_lo), abs(hi - want_hi)) / (want_hi - want_lo)
    worst = max(worst, off)
    check(label + ", range", off, 0, RANGE_TOLERANCE)


def constant(name):
    return float(re.search(rf"^{name}\s*<-\s*([0-9.]+)", config, re.M)[1])


if sorted(moved) != sorted(re.findall(r"\b(OAK|SD|STL)\b\s*=", re.search(r"^RELOCATED_TEAM_CODES\s*<-\s*c\((.*?)\)", config, re.M | re.S)[1])):
    bad.append("the list of moved clubs in config.R has changed")
if plant:
    hit = allp.index[(allp.season == 2010) & (allp.fumble_lost == 1)][:60]
    allp.loc[hit, "fumble_lost"] = 0
    g.loc[g.index[5], "p_recovery"] = 1 - g.loc[g.index[5], "p_recovery"]

# ---- events: one row per interception or fumble ------------------------------------------------------------


def prepare(p):
    p = p.copy()
    for c in ("posteam", "defteam", "fumbled_1_team"):
        p[c] = p[c].replace(moved)
    p["pick"] = p.interception.eq(1)
    p["throw"] = p.pass_attempt.eq(1) & ~p.sack.eq(1)
    p["fum"] = p.fumble.eq(1)
    p["gone"] = p.fumble_lost.eq(1)
    p["loose"] = p.fum & ~p.fumble_out_of_bounds.eq(1)
    kind = p.play_type.where(p.play_type.isin(["pass", "run"]), "other")
    p["kind"] = kind.mask(p.fumbled_1_team.eq(p.defteam), "defence").where(p.fum)
    p["rival"] = p.posteam.where(p.fumbled_1_team.eq(p.defteam), p.defteam).where(p.fum)
    return p


def team_games(p, sched):
    p = p[p.season_type == "REG"]
    j = sched[sched.game_id.isin(p.game_id)]
    diff = j.home_score - j.away_score
    t = pd.concat([pd.DataFrame({"game_id": j.game_id, "season": j.season, "day": j.gameday, "team": j[a].replace(moved), "points": sign * diff})
                   for a, sign in (("home_team", 1), ("away_team", -1))]).set_index(["game_id", "team"])
    rate = p[p.loose].groupby(["season", "kind"]).gone.mean().rename("rate")
    b = p[p.loose].join(rate, on=["season", "kind"])
    n = lambda f, side: f.groupby(["game_id", side]).size().rename_axis(["game_id", "team"])
    amount = lambda side, x: x.groupby([b.game_id, b[side]]).sum().rename_axis(["game_id", "team"])
    picks, fum, gone = p[p.pick], p[p.fum], p[p.gone]
    cols = {"int_thrown": n(picks, "posteam"), "int_caught": n(picks, "defteam"), "passes": n(p[p.throw], "posteam"), "passes_faced": n(p[p.throw], "defteam"),
            "own_fumbles": n(fum, "fumbled_1_team"), "forced": n(fum[fum.fumble_forced == 1], "rival"), "fumbles_lost": n(gone, "fumbled_1_team"), "fumbles_taken": n(gone, "rival"),
            "loose_own": n(b, "fumbled_1_team"), "loose_opp": n(b, "rival"), "kept": n(b[~b.gone], "fumbled_1_team"), "won": n(b[b.gone], "rival"),
            "kept_expected": amount("fumbled_1_team", 1 - b.rate), "won_expected": amount("rival", b.rate),
            "own_noise": amount("fumbled_1_team", b.rate * (1 - b.rate)), "opp_noise": amount("rival", b.rate * (1 - b.rate))}
    for c, x in cols.items():
        t[c] = x.reindex(t.index).fillna(0)
    t = t.reset_index().sort_values(["season", "team", "day", "game_id"], kind="stable")
    t["unit"] = t.season.astype(str) + " " + t.team
    t["k"] = t.groupby("unit").cumcount() + 1
    return t.reset_index(drop=True)


allp, now_p = prepare(allp), prepare(now_p)
t = team_games(allp, sall)
both = t.merge(tg, on=["game_id", "team"], suffixes=("", "_r"))
check("team-games", len(both), len(tg))
check("team-games", len(t), len(tg))
for c in [c for c in both if c + "_r" in both and c not in ("season", "unit")]:
    check(f"team-game {c}", np.abs(both[c] - both[c + "_r"]).max(), 0, 1e-5)
for q in res["quality"]:
    x = allp[(allp.season == q["season"]) & (allp.season_type == "REG")]
    here = {"games": x.game_id.nunique(), "plays": len(x), "no_flag": (x.interception.isna() | x.fumble.isna()).sum(), "interceptions": x.pick.sum(), "fumbles": x.fum.sum(), "lost": x.gone.sum(),
            "out_of_bounds": x.fumble_out_of_bounds.eq(1).sum(), "lost_out_of_bounds": (x.gone & ~x.loose).sum(), "loose": x.loose.sum(), "loose_lost": (x.gone & x.loose).sum()}
    for k, v in here.items():
        check(f"{q['season']} {k}", v, q[k])

# ---- reliability -------------------------------------------------------------------------------------------------
PER_GAME = {"margin": lambda x: x.int_caught + x.fumbles_taken - x.int_thrown - x.fumbles_lost, "takeaways": lambda x: x.int_caught + x.fumbles_taken, "giveaways": lambda x: x.int_thrown + x.fumbles_lost,
            "point_diff": lambda x: x.points, **{c: (lambda x, c=c: x[c]) for c in ("int_thrown", "int_caught", "own_fumbles", "forced", "fumbles_lost", "fumbles_taken")}}
RATE = {"int_thrown_rate": ("int_thrown", "passes"), "int_caught_rate": ("int_caught", "passes_faced")}
SHARE = {"recovery_share": (["kept", "won"], ["loose_own", "loose_opp"], ["kept_expected", "won_expected"]),
         "recovery_own": (["kept"], ["loose_own"], ["kept_expected"]), "recovery_opp": (["won"], ["loose_opp"], ["won_expected"])}
names = list(rules["measures"])
season_of = t.groupby("unit").season.first()
UN = season_of.index


def figure(name, rows, adjusted=True):
    """One value per team-season from the given rows."""
    by = rows.groupby("unit")
    if name in PER_GAME:
        x = PER_GAME[name]
        v = x(rows).groupby(rows.unit).mean()
        level = x(t).groupby(t.season).mean()
    elif name in RATE:
        a, b = RATE[name]
        v = 100 * by[a].sum() / by[b].sum()
        level = 100 * t.groupby("season")[a].sum() / t.groupby("season")[b].sum()
    else:
        a, b, e = SHARE[name]
        den = by[b].sum().sum(axis=1)
        v = by[a].sum().sum(axis=1) / den.where(den > 0)
        if adjusted:
            v = v - by[e].sum().sum(axis=1) / den.where(den > 0)
        return v.reindex(UN)
    v = v.reindex(UN)
    return v - level.reindex(season_of).to_numpy() if adjusted else v


def pearson(a, b):
    k = a.notna().to_numpy() & b.notna().to_numpy()
    return np.corrcoef(a.to_numpy()[k], b.to_numpy()[k])[0, 1], k.sum()


def draws(block, times=2000):
    codes, u = pd.factorize(np.asarray(block))
    return codes, rng.multinomial(len(u), np.full(len(u), 1 / len(u)), size=times), len(u)


def r_draws(a, b, d):
    codes, w, _ = d
    k = a.notna().to_numpy() & b.notna().to_numpy()
    x, y, c = a.to_numpy()[k], b.to_numpy()[k], codes[k]
    x, y = x - x.mean(), y - y.mean()
    m = np.stack([np.bincount(c, z, w.shape[1]) for z in (np.ones(len(x)), x, y, x * x, y * y, x * y)])
    n, sx, sy, xx, yy, xy = m @ w.T
    return (xy / n - sx * sy / n**2) / np.sqrt((xx / n - (sx / n) ** 2) * (yy / n - (sy / n) ** 2))


ends = lambda x: np.quantile(x, [0.025, 0.975])
unit_draws, season_draws = draws(UN), draws(season_of)
curve = pd.DataFrame(res["curve"]).set_index(["measure", "check", "n"])
size = t.groupby("unit").k.max()
sets = {"all seasons": season_of > 0, "without 2020": season_of != 2020, "2002 on": season_of >= 2002}
grid = rules["reliability"]["grid"]
half = {}
for v in names:
    for n in grid:
        part = t[(t.k <= 2 * n) & (t.unit.map(size) >= 2 * n)]
        half[v, n] = [[figure(v, part[part.k % 2 == o], adj) for o in (1, 0)] for adj in (True, False)]
        for ck, keep in sets.items():
            row, where = curve.loc[(v, ck, n)], f"{v}, {ck}, n = {n}"
            a, b = (x.where(keep) for x in half[v, n][0])
            r, k = pearson(a, b)
            check(where, r, row.r, 1e-6)
            check(where + ", team-seasons", k, row.units)
            check(where + ", plain", pearson(*(x.where(keep) for x in half[v, n][1]))[0], row.plain_r, 1e-6)
            check(where + ", Spearman-Brown", 2 * r / (1 + r), row.spearman_brown, 1e-6)
            check_range(where, *ends(r_draws(a, b, unit_draws)), row.lo, row.hi)
            check_range(where + ", seasons", *ends(r_draws(a, b, season_draws)), row.season_lo, row.season_hi)
chance_rows = {(x["measure"], x["seasons"]): x for x in res["chance"]}
verdicts = {x["measure"]: x for x in res["verdicts"]}


def chance(name, keep):
    """Chance share of the differences between team-seasons, and its parts for resampling."""
    rows = t[t.unit.isin(UN[keep])]
    v = figure(name, rows)[keep]
    if name in PER_GAME:
        x = PER_GAME[name](rows)
        x = x - x.groupby(rows.season).transform("mean")
        e = (x.groupby(rows.unit).var(ddof=1) / x.groupby(rows.unit).size()).reindex(v.index)
    elif name in RATE:
        a, b = RATE[name]
        q = rows.groupby("season")[a].sum() / rows.groupby("season")[b].sum()
        p = q.reindex(season_of[keep]).to_numpy()
        e = 1e4 * p * (1 - p) / rows.groupby("unit")[b].sum().reindex(v.index)
    else:
        b = SHARE[name][1]
        noise = [c.replace("loose_", "") + "_noise" for c in b]
        by = rows.groupby("unit")
        e = (by[noise].sum().sum(axis=1) / by[b].sum().sum(axis=1) ** 2).reindex(v.index)
    fix = len(v) / (len(v) - season_of[keep].nunique())
    return e.to_numpy(), v.to_numpy(), fix


for (v, which), row in chance_rows.items():
    keep = ({"1999-2025": season_of > 0, "2002-2013": season_of.between(2002, 2013)} | sets)[which].to_numpy()
    e, x, fix = chance(v, keep)
    check(f"chance {v} {which}", e.mean() / (x.var() * fix), row["chance"], 1e-6)
    check(f"chance {v} {which}, team-seasons", keep.sum(), row["units"])
    for d, (lo, hi) in ((unit_draws, ("lo", "hi")), (season_draws, ("season_lo", "season_hi"))):
        c, w, b = d[0][keep], d[1], d[2]
        n, se, sx, xx = np.stack([np.bincount(c, z, b) for z in (np.ones(len(x)), e, x, x * x)]) @ w.T
        q = ends((se / n) / ((xx / n - (sx / n) ** 2) * fix))
        check_range(f"chance {v} {which} {lo}", *q, row[lo], row[hi])
        if lo == "lo":
            word = "mostly chance" if q[0] > 0.5 else "mostly lasting" if q[1] < 0.5 else "cannot tell"
            done += 1
            if word != row["word"]:
                bad.append(f"chance {v} {which}: {word} here, {row['word']} in the study")
for v in names:
    top = max(pearson(*half[v, n][0])[0] for n in grid)
    word = "rank" if top >= 0.7 else "early read" if top >= 0.5 else "do not rank"
    done += 1
    if word != verdicts[v]["verdict"]:
        bad.append(f"{v}: {word} here, {verdicts[v]['verdict']} in the study")
    check(f"{v}, highest", top, verdicts[v]["highest_r"], 1e-6)
    check(f"{v}, low repeat", top < 0.5 and chance_rows[v, "1999-2025"]["word"] == "mostly chance", verdicts[v]["low_repeat"])
    rr = np.array([r_draws(*half[v, n][0], unit_draws) for n in grid])
    rp = np.array([pearson(*half[v, n][0])[0] for n in grid])
    for x in [x for x in res["crossing"] if x["measure"] == v]:
        first = next((n for n, r in zip(grid, rp) if r >= x["r"]), None)
        check(f"{v}, first n at {x['r']}", first, x["first_n"])
        check(f"{v}, never reaches {x['r']}", (~(rr >= x["r"]).any(axis=0)).mean(), x["share_not_reached"], 0.06)
    a, b = figure(v, t[t.k <= 8]), figure(v, t[t.k > 8])
    row = next(x for x in res["rest_of_season"] if x["measure"] == v)
    check(f"{v}, rest of season", pearson(a, b)[0], row["r"], 1e-6)
    check_range(f"{v}, rest of season", *ends(r_draws(a, b, unit_draws)), row["lo"], row["hi"])
    check_range(f"{v}, rest of season, seasons", *ends(r_draws(a, b, season_draws)), row["season_lo"], row["season_hi"])
    row = next(x for x in res["year_to_year"] if x["measure"] == v)
    w = figure(v, t)
    f = pd.DataFrame({"season": season_of, "team": UN.str[5:], "now": w, "plain": figure(v, t, False)}).reset_index(drop=True)
    m = f.merge(f.assign(season=f.season - 1), on=["season", "team"], suffixes=("", "_next"))
    check(f"{v}, pairs", len(m), row["pairs"])
    check(f"{v}, year to year", pearson(m.now, m.now_next)[0], row["r"], 1e-6)
    check(f"{v}, year to year, plain", pearson(m.plain, m.plain_next)[0], row["plain_r"], 1e-6)
    check(f"{v}, year to year, slope", np.polyfit(m.now, m.now_next, 1)[0], row["slope"], 1e-6)
    check_range(f"{v}, year to year", *ends(r_draws(m.now, m.now_next, draws(m.team, 4000))), row["lo"], row["hi"])
    check_range(f"{v}, year to year, seasons", *ends(r_draws(m.now, m.now_next, draws(m.season, 4000))), row["season_lo"], row["season_hi"])
for x in res["leave_season_out"]:
    a, b = (z.where(season_of != x["without"]) for z in half["margin", 8][0])
    check(f"margin without {x['without']}", pearson(a, b)[0], x["r"], 1e-6)
for x in res["recoveries"]:
    b = allp[allp.loose & (allp.season_type == "REG") & ((allp.kind == x["kind"]) | (x["kind"] == "all"))]
    check(f"loose balls {x['kind']}", len(b), x["loose"])
    check(f"loose balls lost {x['kind']}", b.gone.sum(), x["lost"])

# ---- forecasts: constants, adjusted averages, trailing ratings, inputs ---------------------------------------------
cached["posteam"], cached["defteam"] = cached.posteam.replace(moved), cached.defteam.replace(moved)
f = allp[["game_id", "play_id", "pick", "throw", "fum", "gone", "loose", "kind", "fumbled_1_team"]]
pl = cached.dropna(subset=["posteam", "defteam", "epa"]).merge(f, on=["game_id", "play_id"], how="left", indicator=True)
check("rated plays", len(pl), res["audit"]["rated_plays"])
check("rated plays not in the fetched files", (pl._merge == "left_only").sum(), res["audit"]["rated_plays_not_in_fetched"])
old = allp[(allp.season < 2002)].dropna(subset=["posteam", "defteam", "epa"])
pl = pd.concat([old.assign(own=False), pl.assign(own=True)], ignore_index=True)
for c in ("pick", "throw", "fum", "gone", "loose"):
    pl[c] = pl[c].eq(True)
pl["mine"] = pl.gone & pl.fumbled_1_team.eq(pl.posteam)


def season_constants(x):
    e = x[x.own] if x.own.any() else x
    out = {"loss_rate": x[x.loose].groupby("kind").gone.mean(), "fumble_rate": x.mine.mean(), "int_rate": x[x.throw].pick.mean()}
    m = e[e.loose].groupby(["kind", "gone"]).epa.mean().unstack()
    out["recovery_points"] = m[True] - m[False]
    out["fumble_points"] = e[e.mine].epa.mean() - e[~e.pick & ~e.gone].epa.mean()
    out["int_points"] = e[e.pick].epa.mean() - e[e.throw & ~e.pick].epa.mean()
    return out


extra = {v: np.zeros(len(pl)) for v in ("recovery", "fumbles", "interceptions")}
for y in range(2002, 2026):
    c, want = season_constants(pl[pl.season.between(y - 3, y - 1)]), res["constants"][str(y)]
    for k in ("fumble_rate", "fumble_points", "int_rate", "int_points"):
        check(f"{y} {k}", c[k], want[k], 1e-6)
    for k in ("loss_rate", "recovery_points"):
        for cl in ("pass", "run", "other", "defence"):
            check(f"{y} {k} {cl}", c[k][cl], want[k][cl], 1e-6)
    x = (pl.season == y).to_numpy()
    z = pl[x]
    extra["recovery"][x] = np.where(z.loose, z.kind.map(c["recovery_points"]).astype(float) * (z.gone - z.kind.map(c["loss_rate"]).astype(float)), 0)
    extra["fumbles"][x] = c["fumble_points"] * (z.mine - c["fumble_rate"])
    extra["interceptions"][x] = np.where(z.throw, c["int_points"] * (z.pick - c["int_rate"]), 0)
extra["turnovers"] = extra["fumbles"] + extra["interceptions"]
info = s.set_index("game_id")
order = pd.Series(np.arange(len(info)), index=info.sort_values(["gameday", "week"], kind="stable").index)
window = int(constant("ROLLING_WINDOW_SIZE"))
rated_rows = pl.own.to_numpy()


def trailing(epa):
    x = pl[rated_rows].assign(e=epa[rated_rows])
    side = [x.groupby(["game_id", c]).e.mean().rename(k).rename_axis(["game_id", "team"]) for k, c in (("off", "posteam"), ("def", "defteam"))]
    z = pd.concat(side, axis=1).reset_index()
    z = z.assign(o=z.game_id.map(order), season=z.game_id.map(info.season), day=z.game_id.map(info.gameday)).sort_values(["team", "o"])
    for k in ("off", "def"):
        z[k + "_r"] = z.groupby("team")[k].transform(lambda q: q.rolling(window, min_periods=1).mean())
    return z


rated = s[s.season.between(2003, 2025)]
cut = rated.groupby(["season", "week"]).gameday.min()


def latest(z):
    """Net rating of every team from its last game in z, times the plays-per-game scale."""
    x = z.groupby("team").tail(1).set_index("team")
    return ((x.off_r - x.off_r.mean()) - (x.def_r - x.def_r.mean())) * scale


def inputs(z):
    rows, prior = [], {y: latest(z[z.season == y - 1]) for y in range(2003, 2026)}
    for (y, w), day in cut.items():
        before = z[z.day < day]
        now, gp = latest(before), before[before.season == y].groupby("team").size()
        x = rated[(rated.season == y) & (rated.week == w)]
        q = {"game_id": x.game_id.to_numpy()}
        for side in ("home", "away"):
            code = x[side + "_team"].replace(moved)
            q[side + "_raw"], q[side + "_prior"], q[side + "_gp"] = code.map(now).to_numpy(), code.map(prior[y]).fillna(0).to_numpy(), code.map(gp).fillna(0).to_numpy()
        rows.append(pd.DataFrame(q))
    return pd.concat(rows).set_index("game_id")


check("repeated games", g.game_id.duplicated().sum(), 0)
check("games in the schedule but not rated", len(rated) - len(g), 0)
g = g.set_index("game_id")
sigma, cdf = constant("NFL_MARGIN_SIGMA"), np.vectorize(NormalDist().cdf)
versions = ["production", "recovery", "fumbles", "interceptions", "turnovers"]
for name in versions:
    q = inputs(trailing(pl.epa.to_numpy() - extra.get(name, 0))).loc[g.index]
    r = rt[rt.version == name].set_index("game_id").loc[g.index]
    for c in q:
        check(f"{name}, {c}", np.abs(q[c] - r[c]).max(), 0, 1e-8)
    check(f"{name}, ratings half in the per-game file", np.abs(r.ridge_margin - g["ridge_" + name]).max(), 0, 1e-6)
    gp, raw, pri = (q.home_gp + q.away_gp) / 2, q.home_raw - q.away_raw, q.home_prior - q.away_prior
    X = np.column_stack([~g.neutral.to_numpy(bool), raw, pri, raw * gp, pri * gp]).astype(float)
    for y in range(2004, 2026):  # 2003 uses the simpler formula, tested next
        k = (g.season == y).to_numpy()
        fit = np.linalg.lstsq(X[k], r.ridge_margin.to_numpy()[k], rcond=None)[0]
        check(f"{name}, {y}, ratings half is a straight-line function of the inputs", np.abs(X[k] @ fit - r.ridge_margin.to_numpy()[k]).max(), 0, 1e-6)
    k, n0 = (g.season == 2003).to_numpy(), constant("RATING_SHRINKAGE_GAMES_K")
    rate = {a: (q[a + "_gp"] * q[a + "_raw"] + n0 * q[a + "_prior"]) / (q[a + "_gp"] + n0) for a in ("home", "away")}
    first = rate["home"] - rate["away"] + constant("NFL_HCA") * ~g.neutral.to_numpy(bool)
    check(f"{name}, 2003", np.abs(first - r.ridge_margin)[k].max(), 0, 1e-8)
    check(f"{name}, win chance", np.abs(cdf((0.5 * g["ridge_" + name] + 0.5 * g.elo_margin + g.qb_shift) / sigma) - g["p_" + name]).max(), 0, 2e-6)
    g["half_" + name] = cdf((g["ridge_" + name] + g.qb_shift) / sigma)

# ---- results, scores, ranges, verdicts ---------------------------------------------------------------------------------
j = info.loc[g.index]
for c in ["season", "week", "game_type", "home_team", "away_team", "home_score", "away_score"]:
    check(f"game list, {c}", int((j[c].astype(str) != g[c].astype(str)).sum()), 0)
d = g[g.home_score != g.away_score]
y, po = (d.home_score > d.away_score).to_numpy(float), (d.game_type != "REG").to_numpy()
for k, v in {"rated": len(g), "scored": len(d), "ties": len(g) - len(d), "postseason": po.sum(), "regular": (~po).sum()}.items():
    check(f"count {k}", int(v), rules["forecast_counts"][k])
score = {"brier": lambda p: np.square(y - p), "logloss": lambda p: -np.log(np.where(y == 1, p, 1 - p))}
blocks = {"home_team_season": (d.season.astype(str) + " " + d.home_team.replace(moved)).to_numpy(), "season": d.season.to_numpy()}


def mean_range(x, block):
    c, w, b = draws(block)
    return ends((w @ np.bincount(c, x, b)) / (w @ np.bincount(c, minlength=b))), b


def words(lo, hi, small):
    lo, hi = np.round(lo, 5), np.round(hi, 5)
    if (hi < 0).all():
        return "better" if (hi < -small).all() else "better, by less than the difference that matters"
    if (lo > 0).all():
        return "worse" if (lo > small).all() else "worse, by less than the difference that matters"
    return "cannot be told apart" if ((lo <= 0) & (hi >= 0)).all() else "cannot be told apart (checks disagree)"


check("comparisons", int(list(rules["secondary"]) != list(res["comparisons"])), 0)
for name, c in rules["secondary"].items():
    r, base = res["comparisons"][name], po if c["games"] == "postseason" else ~po
    new, was = (score[c["score"]](d[c[q]].to_numpy()) for q in ("new", "old"))
    check(f"{name}, new", new[base].mean(), r["new"], 1e-6)
    check(f"{name}, old", was[base].mean(), r["old"], 1e-6)
    lo, hi, wide = [], [], []
    for i in r["intervals"]:
        ck, keep = i["check"], base.copy()
        if ck == "without 2020" or ck.startswith("without season"):
            keep &= (d.season != int(ck.split()[-1])).to_numpy()
        elif ck == "without neutral-site games":
            keep &= ~d.neutral.to_numpy(bool)
        elif ck != "all games in the set":
            bad.append(f"unknown check {ck}")
        q, k = mean_range((new - was)[keep], blocks[i["block"]][keep])
        where = f"{name}, {ck}, {i['block']}"
        check(where, (new - was)[keep].mean(), i["estimate"], 1e-6)
        check(where + ", blocks", k, i["n_blocks"])
        check_range(where, *q, i["lo"], i["hi"])
        lo.append(q[0]); hi.append(q[1])
        if ck == "all games in the set":
            wide.append((q[1] - q[0]) / 2)
    v = words(np.array(lo), np.array(hi), rules["smallest_difference"][c["games"]][c["score"]])
    done += 1
    if v != r["verdict"]:
        bad.append(f"{name}: '{v}' here, '{r['verdict']}' in the study")
    check(name + ", detectable", max(wide) / r["detectable"], 1, RANGE_TOLERANCE)
for group, k in {"regular": ~po, "postseason": po}.items():
    for x in res["levels"][group]:
        p, h, base = (d[a].to_numpy()[k] for a in ("p_" + x["version"], "half_" + x["version"], "p_production"))
        got = {"games": k.sum(), "brier": np.square(y[k] - p).mean(), "logloss": score["logloss"](d["p_" + x["version"]].to_numpy())[k].mean(), "correct": ((p > 0.5) == (y[k] == 1)).sum(),
               "ratings_brier": np.square(y[k] - h).mean(), "mean_move": np.abs(p - base).mean(), "largest_move": np.abs(p - base).max(), "other_side": ((p > 0.5) != (base > 0.5)).sum()}
        X, b = np.column_stack([np.ones(k.sum()), np.log(p / (1 - p))]), np.zeros(2)
        for _ in range(30):  # Newton steps
            mu = 1 / (1 + np.exp(-X @ b))
            b += np.linalg.solve((X * (mu * (1 - mu))[:, None]).T @ X, X.T @ (y[k] - mu))
        got |= {"intercept": b[0], "slope": b[1]}
        for label, v in got.items():
            check(f"{group} {x['version']} {label}", v, x[label], 1e-4 if label in ("slope", "intercept") else 2e-6)

# ---- this season's teams -------------------------------------------------------------------------------------------------
cur, y26 = res["current"], rules["current_list"]["season"]
u = team_games(now_p, sall[sall.season == y26])
z = allp[(allp.season_type == "REG") & (allp.season >= y26 - 3)].dropna(subset=["posteam", "defteam", "epa"])
c = season_constants(z.assign(own=True, mine=z.gone & z.fumbled_1_team.eq(z.posteam)))
total = t.assign(half=np.sign(t.points) / 2).groupby("unit")[["points", "half"]].sum()
per_point = (total.points * total.half).sum() / (total.points**2).sum()
check("points per win", 1 / per_point, cur["conversion"]["points_per_win"], 1e-5)
check("points per interception", c["int_points"], cur["conversion"]["int_points"], 1e-6)
check("points per fumble lost", c["fumble_points"], cur["conversion"]["fumble_points"], 1e-6)
b = now_p[now_p.loose & (now_p.season_type == "REG")]
league = b.groupby("kind").gone.mean()
b = b.assign(swing=b.kind.map(c["recovery_points"]).astype(float) * (b.gone - b.kind.map(league).astype(float)))
gain = b.groupby("posteam").swing.sum().sub(b.groupby("defteam").swing.sum(), fill_value=0)
a = u.groupby("team").sum(numeric_only=True)
a["games"], a["wins"] = u.groupby("team").size(), u[u.points > 0].groupby("team").size()
over = lambda q: a[q] - a.games * a[q].sum() / a.games.sum()
parts = {"int_thrown": over("int_thrown") * c["int_points"], "int_caught": -over("int_caught") * c["int_points"],
         "fumbles_lost": over("fumbles_lost") * c["fumble_points"], "fumbles_taken": -over("fumbles_taken") * c["fumble_points"]}
low = sum(x * bool(verdicts[k]["low_repeat"]) for k, x in parts.items())
for x in cur["teams"]:
    n = x["team"]
    for k in ("games", "wins", "int_thrown", "int_caught", "own_fumbles", "fumbles_lost", "fumbles_taken", "loose_own", "loose_opp", "kept", "won", "kept_expected", "won_expected"):
        check(f"{n} {k}", np.nan_to_num(a.loc[n, k]), x[k], 1e-5)
    check(f"{n} margin", a.loc[n, "int_caught"] + a.loc[n, "fumbles_taken"] - a.loc[n, "int_thrown"] - a.loc[n, "fumbles_lost"], x["margin"])
    check(f"{n} wins tied to recoveries", gain[n] * per_point, x["recovery_wins"], 1e-5)
    check(f"{n} wins tied to low-repeat parts", low[n] * per_point, x["low_repeat_wins"], 1e-5)
check("teams in order", int([x["team"] for x in cur["teams"]] != sorted(a.index)), 0)

print(f"{done} figures compared; largest gap in a range end: {worst:.1%} of the range's width")
if bad:
    print("\n".join(bad[:40]))
    print(f"{len(bad)} disagree")
    sys.exit(1)
print("every figure agrees")
