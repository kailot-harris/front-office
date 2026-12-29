"""Second derivation of the study of playoff games in the ratings (NFL_analytics#517).

Shares no function with the R study; only the R file reader is common (it wrote the CSV inputs).
  Part 1, needs the folder the study wrote to PSR_EXPORT_DIR: rebuilds B, the regular-season-only
          ratings, from per-game efficiency and scores (trailing four games, prior season, games
          played, Elo), refits the ridge half by its closed form at the study's penalty, and blends
          the win chances. The penalty itself (cross-validation) and the quarterback shift are taken
          from the study.
  Part 2, committed files only: scores, differences, block ranges, verdicts and decision from
          docs/research/postseason_ratings_study_games.csv.

    python tools/postseason_ratings_check.py [export folder]            exit 1 if anything is off
    python tools/postseason_ratings_check.py [export folder] --plant    plants errors first; must exit 1
"""
import json
import math
import re
import sys
from pathlib import Path

import numpy as np
import pandas as pd

BASE = "docs/research/postseason_ratings_"
args = [a for a in sys.argv[1:] if a != "--plant"]
plant = "--plant" in sys.argv
res = json.loads(Path(BASE + "study_results.json").read_text(encoding="utf-8"))
rules = json.loads(Path(BASE + "rules.json").read_text(encoding="utf-8"))
games = pd.read_csv(BASE + "study_games.csv", keep_default_na=False, na_values=["NA"])
bad = []


def constant(name, path="config.R"):
    """A number assigned to `name` in the production source (fractions allowed)."""
    text = Path(path).read_text(encoding="utf-8")
    m = re.search(rf"^{name}\s*<-\s*([0-9.]+)L?(?:\s*/\s*([0-9.]+))?", text, re.M)
    return float(m[1]) / float(m[2] or 1)


def check(label, got, want, tol=0.0):
    if not abs(got - want) <= tol:
        bad.append(f"{label}: {got} here, {want} in the study")


def normal(z):
    return 0.5 * (1 + math.erf(z / math.sqrt(2)))


SIGMA = constant("NFL_MARGIN_SIGMA")

if args:
    folder = Path(args[0])
    epa = pd.read_csv(folder / "epa.csv", parse_dates=["game_date"])
    sch = pd.read_csv(folder / "schedule.csv", parse_dates=["gameday"])
    theirs = pd.read_csv(folder / "b_inputs.csv").set_index("game_id")
    fits = pd.read_csv(folder / "b_fits.csv").set_index("season")
    if plant:
        r = sch.index[(sch.season == 2010) & (sch.game_type == "REG")][0]
        sch.loc[r, ["home_score", "away_score"]] = sch.loc[r, ["away_score", "home_score"]].to_numpy()
    today = {"OAK": "LV", "SD": "LAC", "STL": "LA"}
    listed = re.search(r"NEUTRAL_SITE_GAME_IDS <- c\((.*?)\n\)", Path("config.R").read_text(encoding="utf-8"), re.S)[1]
    listed = set(re.findall(r'"(\d{4}_\d\d_\w+?_\w+?)"', listed))
    sch["neutral"] = (sch.location == "Neutral") | sch.game_id.isin(listed) | (sch.game_type == "SB")
    kind = sch.set_index("game_id").game_type
    plays = epa.n_off_plays.mean()
    regular = epa[epa.game_id.map(kind) == "REG"].copy()  # also drops 2026, absent from this schedule
    history = {t: x.sort_values(["game_date", "week"]) for t, x in regular.groupby("team")}
    days = {t: x.game_date.to_numpy() for t, x in history.items()}
    net_cols = {t: x[["off_epa_per_play", "def_epa_per_play_allowed"]].to_numpy() for t, x in history.items()}
    year = {t: x.season.to_numpy() for t, x in history.items()}

    def ratings(upto):
        """Points per game above the league for every team; upto(t) = how many of its games count."""
        four = {t: net_cols[t][max(0, k - 4):k].mean(axis=0) for t in history if (k := upto(t)) > 0}
        league = np.mean(list(four.values()), axis=0)
        return {t: ((v - league)[0] - (v - league)[1]) * plays for t, v in four.items()}

    rows = []
    for (s, w), wk in sch[sch.season >= 2003].groupby(["season", "week"]):
        cut = np.datetime64(wk.gameday.min())
        now = ratings(lambda t: int((days[t] < cut).sum()))
        # last season's final figure: teams that played in it, league mean over those teams
        last = ratings(lambda t: int((year[t] <= s - 1).sum()) if (year[t] == s - 1).any() else 0)
        for g in wk.itertuples():
            h, a = today.get(g.home_team, g.home_team), today.get(g.away_team, g.away_team)
            rows.append((g.game_id, s, g.game_type, g.neutral, g.home_score - g.away_score, now[h], now[a], last.get(h, 0.0), last.get(a, 0.0),
                         int(((days[h] < cut) & (year[h] == s)).sum()), int(((days[a] < cut) & (year[a] == s)).sum())))
    mine = pd.DataFrame(rows, columns=["game_id", "season", "game_type", "neutral", "margin", "home_raw", "away_raw", "home_prior", "away_prior", "home_gp", "away_gp"]).set_index("game_id")

    K, HOME, SCALE = constant("ELO_K_FACTOR"), constant("ELO_HCA_POINTS", "tools/elo_model.R"), constant("ELO_POINTS_PER_MARGIN_PT", "tools/elo_model.R")
    MOV, START, CARRY = (constant(x, "tools/elo_model.R") for x in ("ELO_MOV_C", "ELO_INITIAL_RATING", "ELO_SEASON_CARRYOVER"))
    elo, elo_margin, season_now = {}, {}, None
    for g in sch.sort_values(["gameday", "game_id"]).itertuples():
        if g.season != season_now:  # every club goes back towards the start at a new season
            elo = {t: CARRY * r + (1 - CARRY) * START for t, r in elo.items()}
            season_now = g.season
        gap = elo.get(g.home_team, START) - elo.get(g.away_team, START) + (0 if g.neutral else HOME)
        elo_margin[g.game_id] = gap / SCALE
        if g.game_type != "REG":
            continue
        won = np.sign(g.home_score - g.away_score)
        toward = gap if won > 0 else -gap
        step = K * math.log(max(abs(g.home_score - g.away_score), 1) + 1) * MOV / (0.001 * toward + MOV) * ((won + 1) / 2 - 1 / (1 + 10 ** (-gap / 400)))
        elo[g.home_team] = elo.get(g.home_team, START) + step
        elo[g.away_team] = elo.get(g.away_team, START) - step
    mine["elo_margin"] = pd.Series(elo_margin)

    diff, prior, gp = mine.home_raw - mine.away_raw, mine.home_prior - mine.away_prior, (mine.home_gp + mine.away_gp) / 2
    X = np.column_stack([diff, prior, diff * gp, prior * gp])
    ridge = pd.Series(np.nan, index=mine.index)
    k = constant("RATING_SHRINKAGE_GAMES_K")
    for s in sorted(mine.season.unique()):
        test = (mine.season == s).to_numpy()
        train = ((mine.season < s) & (mine.game_type == "REG")).to_numpy()
        if train.sum() < 100:
            wh, wa = mine.home_gp / (mine.home_gp + k), mine.away_gp / (mine.away_gp + k)
            simple = wh * mine.home_raw + (1 - wh) * mine.home_prior - wa * mine.away_raw - (1 - wa) * mine.away_prior + constant("NFL_HCA") * ~mine.neutral
            ridge[test] = simple[test]
            continue
        mu, sd = X[train].mean(axis=0), X[train].std(axis=0)
        Z, y = (X[train] - mu) / sd, mine.margin[train].to_numpy(float)
        # glmnet scales the outcome to unit variance, so its penalty divides by the outcome's SD
        beta = np.linalg.solve(Z.T @ Z / len(y) + fits["lambda"][s] / y.std() * np.eye(4), Z.T @ (y - y.mean()) / len(y)) / sd
        start = y.mean() - mu @ beta
        ridge[test] = X[test] @ beta + start * ~mine.neutral[test].to_numpy()
    mine["ridge_margin"] = ridge
    t = theirs.loc[mine.index]
    mine["p"] = [normal(v / SIGMA) for v in 0.5 * (mine.ridge_margin + mine.elo_margin) + t.qb_shift]
    check("games rebuilt", len(mine), len(theirs))
    print("B rebuilt from scores and per-game efficiency, largest gap to the study:")
    for col, tol in [("home_raw", 1e-8), ("away_raw", 1e-8), ("home_prior", 1e-8), ("away_prior", 1e-8), ("home_gp", 0), ("away_gp", 0),
                     ("elo_margin", 1e-8), ("ridge_margin", 0.05), ("p", 0.001)]:
        gap = (mine[col] - t[col]).abs().max()
        print(f"  {col}: {gap:.2g}")
        check("B " + col, gap, 0, tol)
    dec = mine.margin != 0
    y = (mine.margin > 0)[dec]
    pa = games.set_index("game_id").p_A.loc[mine.index][dec]
    d = float((((mine.p[dec] - y) ** 2) - ((pa - y) ** 2)).mean())
    print(f"  all_brier difference from the rebuilt B: {d:.6f} (study {res['comparisons']['all_brier']['estimate']:.6f})")
    check("all_brier difference from the rebuilt B", d, res["comparisons"]["all_brier"]["estimate"], 0.00001)

if plant:
    i = games.index[(games.season == 2015) & (games.p_A - games.p_B).abs().gt(0.02)][0]
    games.loc[i, "home_margin"] *= -1
for v in "AB":
    check(f"chance from margin, {v}", max(abs(normal(m / SIGMA) - p) for m, p in zip(games["margin_forecast_" + v], games["p_" + v])), 0, 2e-6)
    blend = 0.5 * (games["elo_margin_" + v] + games["ridge_margin_" + v]) + games.qb_shift
    check(f"blend, {v}", (blend - games["margin_forecast_" + v]).abs().max(), 0, 2e-6)
d = games[games.home_margin != 0].copy()
won = (d.home_margin > 0).to_numpy()
reg = d.game_type == "REG"
sets = {"all": reg | True, "regular": reg, "postseason": ~reg, "weeks_1_4": reg & (d.week <= 4)}
want = rules["expected_counts"]
for label, got in [("rated", len(games)), ("ties", len(games) - len(d)), ("scored", len(d))] + [(k, int(sets[k].sum())) for k in list(sets)[1:]]:
    check("count " + label, got, want[label])
d["block_home_team_season"] = d.season.astype(str) + d.home_team.replace({"OAK": "LV", "SD": "LAC", "STL": "LA"})
d["block_season"] = d.season
d["block_carry_year"] = d.season - (reg & (d.week <= 4))
rng = np.random.default_rng(517)


def score(kind, p):
    p = p.to_numpy()
    return (p - won) ** 2 if kind == "brier" else -np.log(np.where(won, p, 1 - p))


said = {}
for name, cmp_ in res["comparisons"].items():
    group, kind = name.rsplit("_", 1)
    diff = pd.Series(score(kind, d.p_B) - score(kind, d.p_A), index=d.index)
    check(name + " A", score(kind, d.p_A)[sets[group]].mean(), cmp_["from"], 2e-6)
    check(name + " B", score(kind, d.p_B)[sets[group]].mean(), cmp_["to"], 2e-6)
    worst, sides = 0, []
    for t in cmp_["intervals"]:
        keep = sets[group].copy()
        if t["check"] != "all games in the set":
            keep &= d.season != int(t["check"].split()[-1])
        b = diff[keep].groupby(d["block_" + t["block"]][keep]).agg(["sum", "size"]).to_numpy()
        label = f"{name} / {t['check']} / {t['block']}"
        check(label + " games", b[:, 1].sum(), t["n_games"])
        check(label + " blocks", len(b), t["n_blocks"])
        check(label + " difference", b[:, 0].sum() / b[:, 1].sum(), t["estimate"], 2e-6)
        pick = b[rng.integers(len(b), size=(2000, len(b)))].sum(axis=1)
        lo, hi = np.quantile(pick[:, 0] / pick[:, 1], [0.025, 0.975])
        off = max(abs(lo - t["lo"]), abs(hi - t["hi"])) / (t["hi"] - t["lo"])
        worst = max(worst, off)
        if off > 0.10:
            bad.append(f"{label}: an end of the range is off by {off:.0%} of its width")
        lo, hi = round(t["lo"], 5), round(t["hi"], 5)
        mine_side = -1 if round(np.quantile(pick[:, 0] / pick[:, 1], 0.975), 5) < 0 else 1 if round(np.quantile(pick[:, 0] / pick[:, 1], 0.025), 5) > 0 else 0
        side = -1 if hi < 0 else 1 if lo > 0 else 0
        if side != mine_side:
            print(f"  note: {label}: zero is inside one of the two ranges and outside the other")
        sides.append((side, -hi if side < 0 else lo if side > 0 else 0))
    s = {x[0] for x in sides}
    small = cmp_["smallest_difference"]
    word = ("cannot be told apart" if s == {0} else "cannot be told apart (checks disagree)" if len(s) > 1 else
            ("better" if s == {-1} else "worse") + ("" if min(x[1] for x in sides) > small else ", by less than the difference that matters"))
    said[name] = word
    if word != cmp_["verdict"]:
        bad.append(f"{name}: verdict '{cmp_['verdict']}', ranges say '{word}'")
    print(f"{name}: {word}; largest gap at a range end {worst:.1%} of its width")
first = said[rules["primary"]["name"]]
others = [w for k, w in said.items() if k != rules["primary"]["name"]]
decision = "cannot tell" if first.startswith("cannot") else "adopt" if first == "better" and not any(w.startswith("worse") for w in others) else "keep"
if decision != res["decision"]:
    bad.append(f"decision '{res['decision']}', rules say '{decision}'")
for v, cs in res["exploratory"].items():
    for name, c in cs.items():
        group, kind = name.rsplit("_", 1)
        check(f"{v} {name}", (score(kind, d["p_" + v]) - score(kind, d.p_A))[sets[group]].mean(), c["estimate"], 2e-6)
for group, vs in res["levels"].items():
    for v, x in vs.items():
        check(f"correct {group} {v}", int((((d["p_" + v] > 0.5) == won) & sets[group]).sum()), x["correct"])
print("\n".join(bad[:20]) if bad else "all figures agree")
sys.exit(1 if bad else 0)
