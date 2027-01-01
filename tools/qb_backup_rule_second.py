"""Second derivation for NFL_analytics#490. Calls none of the study's functions.

Reads the raw CSV exports of tools/qb_backup_rule_export.R (first argument: their folder), recomputes the headline
figures with its own code, compares them with the study's results JSON, shows the comparison failing on planted
errors, and writes docs/research/qb_backup_rule_verification.json. Exit code 1 on any difference.
"""
import collections
import copy
import csv
import datetime as dt
import json
import math
import random
import sys
from statistics import NormalDist

DIR = "docs/research/qb_backup_rule_"
POINTS = 1.6          # docs/research/qb_backup_rule_rules.md, "Use"
N_BOOT = 20000        # ten times the study's resamples, own random numbers
CI_TOLERANCE = 0.0006  # resampling noise allowed between the two bootstraps
CLOCKS_BACK = dt.datetime(2025, 11, 2, 2)  # end of US daylight saving time in 2025; schedule times are US Eastern
PHI = NormalDist().cdf
DATA = sys.argv[1]


def read(path):
    with open(path, encoding="utf8", newline="") as f:
        return list(csv.DictReader(f))


def played(r):
    return r["home_score"] not in ("NA", "")


log = [r for r in read(DATA + "/x_log.csv") if r["log_source"] == "LOGGED_PREGAME"]
sched = read(DATA + "/x_sch.csv")
final = [r for r in log if played(r)]
SIDES = ("home", "away")


def listed_starters(season):
    out = collections.defaultdict(dict)
    for r in sched:
        if r["season"] == season and played(r):
            for s in SIDES:
                out[r[s + "_team"]][int(r["week"])] = r[s + "_qb_id"]
    return out


def flag(st, team, week, tie=min):
    """This week's starter is not the most common earlier starter (ties: lowest id, as the R code does)."""
    counts = collections.Counter(q for w, q in st[team].items() if w < week)
    top = max(counts.values())
    return st[team].get(week) != tie(q for q in counts if counts[q] == top)


def logged(r, side):
    return r[side + "_qb_backup"] == "TRUE"


now = listed_starters("2026")
games = []
for r in final:
    w = int(r["week"])
    h, a = flag(now, r["home_team"], w), flag(now, r["away_team"], w)
    margin, sigma = float(r["projected_margin"]), float(r["margin_sigma"])
    base = margin - POINTS * (logged(r, "away") - logged(r, "home"))
    games.append(dict(week=w, home=r["home_team"], away=r["away_team"], live=(logged(r, "home"), logged(r, "away")), bt=(h, a),
                      tie=r["home_score"] == r["away_score"], y=int(int(r["home_score"]) > int(r["away_score"])),
                      p=[float(r["home_win_prob"]), PHI(base / sigma), PHI((base + POINTS * (a - h)) / sigma),
                         PHI((base + POINTS * (flag(now, r["away_team"], w, max) - flag(now, r["home_team"], w, max))) / sigma)]))
scored = [g for g in games if not g["tie"]]


def brier(p, y):
    return (p - y) ** 2


def logloss(p, y):
    return -math.log(p if y else 1 - p)


def mean(x):
    x = list(x)
    return sum(x) / len(x)


def bootstrap(diff, block):
    rng = random.Random(7)
    units = sorted({g["week"] for g in scored}) if block == "week" else sorted({g["home"] for g in scored} | {g["away"] for g in scored})
    out = []
    while len(out) < N_BOOT:
        c = collections.Counter(rng.choices(units, k=len(units)))
        w = [c[g["week"]] if block == "week" else c[g["home"]] * c[g["away"]] for g in scored]
        if sum(w):
            out.append(sum(x * y for x, y in zip(w, diff)) / sum(w))
    out.sort()
    return [out[int(0.025 * N_BOOT)], out[int(0.975 * N_BOOT)]]


def established():
    c = collections.defaultdict(collections.Counter)
    for r in read(DATA + "/x_dc25.csv"):
        c[r["team"]][r["gsis_id"]] += 1
    return {t: x.most_common(1)[0][0] for t, x in c.items()}


def chart_2025():
    """Backtest rule on 2025 with the last chart before each kickoff."""
    rows = collections.defaultdict(list)
    for r in read(DATA + "/x_dc25.csv"):
        rows[r["team"]].append((dt.datetime.fromisoformat(r["dt"].replace("Z", "+00:00")), r["gsis_id"]))
    st, season = collections.defaultdict(dict), [r for r in sched if r["season"] == "2025"]
    for r in season:
        ko = dt.datetime.fromisoformat(r["gameday"] + "T" + r["gametime"])
        ko = ko.replace(tzinfo=dt.timezone(dt.timedelta(hours=-4 if ko < CLOCKS_BACK else -5)))
        for s in SIDES:
            before = [x for x in rows[r[s + "_team"]] if x[0] < ko]
            if before:
                st[r[s + "_team"]][int(r["week"])] = max(before)[1]
    hit = 0
    first = sum(r["week"] == "1" for r in season)
    for r in season:
        w = int(r["week"])
        hit += any(w > min(st[r[s + "_team"]]) and flag(st, r[s + "_team"], w) for s in SIDES)
    return len(season), hit, first


est = established()


def chart_2026():
    """Backtest rule with starters from the 2026 charts: own game from the last chart before the forecast, earlier weeks before kickoff."""
    rows = collections.defaultdict(list)
    for r in read(DATA + "/x_dc26.csv"):
        rows[r["team"]].append((dt.datetime.fromisoformat(r["dt"].replace("Z", "+00:00")).timestamp(), r["gsis_id"]))

    def newest(team, before):
        return max(x for x in rows[team] if x[0] < before)[1]

    st, kick = collections.defaultdict(dict), {}
    for r in sched:
        if r["season"] == "2026" and played(r):
            ko = dt.datetime.fromisoformat(r["gameday"] + "T" + r["gametime"])
            kick[r["game_id"]] = ko.replace(tzinfo=dt.timezone(dt.timedelta(hours=-4 if ko < dt.datetime(2026, 11, 1, 2) else -5))).timestamp()
            for s in SIDES:
                st[r[s + "_team"]][int(r["week"])] = newest(r[s + "_team"], kick[r["game_id"]])
    late = live = back = 0
    out = []
    for r in final:
        f = []
        for s in SIDES:
            t, w = r[s + "_team"], int(r["week"])
            now_q = newest(t, float(r["refreshed_at"]))
            mine = {**st, t: {**st[t], w: now_q}}
            f.append(flag(mine, t, w))
            late += now_q != st[t][w]
            live += (now_q != est[t]) == logged(r, s)
            back += f[-1]
        out.append(f)
    return out, late, live, back


charts, late_changes, live_agrees, chart_sides = chart_2026()
by_team = collections.defaultdict(list)
for r in final:
    for s in SIDES:
        by_team[r[s + "_team"]].append(logged(r, s))
group = sorted(t for t in by_team if all(by_team[t]) and est[t] != now[t][min(now[t])])
with_group = [g for g in scored if g["home"] in group or g["away"] in group]
rest = [g for g in scored if g not in with_group]
n25, any25, week_one = chart_2025()
msgs = read(DATA + "/x_msg_logs.csv")


def adjusted_in(stamp):
    m = [r["message"] for r in msgs if r["timestamp"].startswith(stamp) and "Adjustments applied" in r["message"]]
    return [int(m[0].split(": ")[1].split()[0]), int(m[0].split("adjustment, ")[1].split()[0])]


run0201, run0415 = adjusted_in("2026-12-25 07:01"), adjusted_in("2026-12-25 09:17")
open_games = [r for r in log if not played(r)]
two = {
    "scored": len(scored), "live_any": sum(any(g["live"]) for g in games), "live_net": sum(g["live"][0] != g["live"][1] for g in games),
    "backtest_any": sum(any(g["bt"]) for g in games), "backtest_net": sum(g["bt"][0] != g["bt"][1] for g in games),
    "open": len(open_games), "open_any": sum(logged(r, "home") or logged(r, "away") for r in open_games),
    "run_0415_adjusted": run0415[0], "run_0415_games": run0415[1], "run_0201_adjusted": run0201[0], "run_0201_games": run0201[1],
    "chart_2025_games": n25, "chart_2025_any": any25, "group": ", ".join(group), "group_games": len(with_group),
    "agree_actual_starter": sum((est[r[s + "_team"]] != now[r[s + "_team"]][int(r["week"])]) == logged(r, s) for r in final for s in SIDES),
}
for i, k in enumerate(("as_made", "removed", "backtest_rule")):
    two[k + "_brier"] = round(mean(brier(g["p"][i], g["y"]) for g in scored), 6)
    two[k + "_logloss"] = round(mean(logloss(g["p"][i], g["y"]) for g in scored), 6)
chart_p = [PHI((float(r["projected_margin"]) - POINTS * (logged(r, "away") - logged(r, "home")) + POINTS * (f[1] - f[0])) / float(r["margin_sigma"]))
           for r, f in zip(final, charts)]
two["chart_2026_brier"] = round(mean(brier(p, g["y"]) for p, g in zip(chart_p, games) if not g["tie"]), 6)
two["chart_2026_sides"], two["chart_2026_live_agrees"] = chart_sides, live_agrees
two["group_brier"] = round(mean(brier(g["p"][0], g["y"]) for g in with_group), 6)
two["rest_brier"] = round(mean(brier(g["p"][0], g["y"]) for g in rest), 6)

res = json.load(open(DIR + "study_results.json"))
C, V, G = res["counts"], res["versions"], res["groups"]
one = {
    "scored": res["population"]["scored"], "live_any": C["live"]["any"], "live_net": C["live"]["net"], "backtest_any": C["backtest"]["any"],
    "backtest_net": C["backtest"]["net"], "open": C["open_live"]["games"], "open_any": C["open_live"]["any"],
    "run_0415_adjusted": res["run_check"]["any"], "run_0415_games": res["run_check"]["games"], "run_0201_games": res["run_check"]["games"],
    "chart_2025_games": res["standin"]["chart"]["games"], "chart_2025_any": res["standin"]["chart"]["any"], "group": G["names"], "group_games": G["games_with"],
    "agree_actual_starter": res["rederive"]["agree_actual_final"],
    "group_brier": G["as_made"]["brier"]["with"]["mean"], "rest_brier": G["as_made"]["brier"]["rest"]["mean"],
}
for k in ("as_made", "removed", "backtest_rule"):
    one[k + "_brier"], one[k + "_logloss"] = V[k]["brier"]["mean"], V[k]["logloss"]["mean"]


def differences(a, b):
    return [k for k in a if (abs(a[k] - b[k]) > 2e-6 if isinstance(b[k], float) else a[k] != b[k])]


one["changed_games"] = res["pairs"]["made_vs_backtest"]["brier"]["changed_games"]
two["changed_games"] = sum((g["live"][1] - g["live"][0]) != (g["bt"][1] - g["bt"][0]) for g in scored)
X = res["chart_2026"]
one["chart_2026_brier"], one["chart_2026_sides"], one["chart_2026_live_agrees"] = X["at_forecast"]["brier"]["score"], X["backtest_sides"], X["live_agrees"]
bad = differences(one, two)
diff = [brier(g["p"][0], g["y"]) - brier(g["p"][2], g["y"]) for g in scored]
ci = {b: bootstrap(diff, b) for b in ("week", "team")}
first = res["pairs"]["made_vs_backtest"]["brier"]["ci"]
gap = max(abs(x - y) for b in ci for x, y in zip(ci[b], first[b]))
if gap > CI_TOLERANCE:
    bad.append("primary interval")

# planted errors: the comparison must catch each one
caught = 0
for k, v in (("as_made_brier", two["as_made_brier"] + 0.0001), ("backtest_any", two["backtest_any"] + 1), ("group", "LV, MIA, NYJ")):
    wrong = copy.copy(two)
    wrong[k] = v
    caught += k in differences(one, wrong) and k not in bad
swapped = [-x for x in diff]
caught += max(abs(x - y) for b in ci for x, y in zip(bootstrap(swapped, b), first[b])) > CI_TOLERANCE

hand = read(DIR + "handcheck.csv")
kinds = {k: sum(int(r[k]) for r in hand) for k in hand[0] if k.startswith("n_")}
past = read(DATA + "/x_past.csv")[0]
sd = math.sqrt(sum((x - mean(diff)) ** 2 for x in diff) / (len(diff) - 1))
bt_side = collections.Counter(t for g in games for t, f in ((g["home"], g["bt"][0]), (g["away"], g["bt"][1])) if f)
teams = {t: {"games": len(by_team[t]), "live": sum(by_team[t]), "backtest": bt_side[t]} for t in sorted(by_team)}
for r in read(DIR + "teams.csv"):
    if [int(r["games"]), int(r["live_flagged"]), int(r["backtest_flagged"])] != list(teams[r["team"]].values()):
        bad.append("team " + r["team"])
out = {"games_needed_rounded": int(round((1.96 * sd / 0.0002) ** 2, -3)), "teams": teams, "past": {"seasons": int(past["seasons"]), "games": int(past["games"]), "half_width": round(1.96 * sd / math.sqrt(int(past["games"])), 6)}, "tie_other_way": {"diff": round(mean(brier(g["p"][0], g["y"]) - brier(g["p"][3], g["y"]) for g in scored), 6),
                          "games": sum(abs(g["p"][3] - g["p"][2]) > 1e-9 for g in scored)},
       "chart_2026_late_changes": late_changes, "chart_2025_after_week_one": n25 - week_one, "figures_compared": len(one), "differences": len(bad), "planted": 4, "planted_caught": caught, "ci": {b: [round(x, 6) for x in v] for b, v in ci.items()},
       "ci_gap": round(gap, 6), "n_boot": N_BOOT, "second": two, "handcheck": {"drawn": 30, "read": len(hand), "read_later": len(hand) - 30, **kinds},
       "zero_runs_nov": sum(r["message"].startswith("Adjustments applied: 0 games") and r["timestamp"].startswith("2026-11") for r in msgs)}
json.dump(out, open(DIR + "verification.json", "w", newline="\n"), indent=2)
print(json.dumps(out, indent=1))
print("differences:", bad)
sys.exit(1 if bad or caught != 4 else 0)
