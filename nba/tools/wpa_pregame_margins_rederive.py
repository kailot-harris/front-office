"""Issue 676: second derivation of the 2025-26 pregame margins, as a plain per-game loop in Python.
Shared with tools/wpa_pregame_margins.R: the team-game rows (regulation points and possessions, made by qf_team_games())
and the frozen constants. Everything after that (who has played by a date, ratings, carry-over, margin) is separate code.
Two planted errors must be caught: a rating that lets same-day games in, and one margin moved by 0.01 points.
Usage: python tools/wpa_pregame_margins_rederive.py <folder with margins_2025_26.csv and team_game_rows.csv>"""
import csv, json, math, sys
from statistics import NormalDist

M = list(csv.DictReader(open(sys.argv[1] + "/margins_2025_26.csv", encoding="utf-8")))
T = list(csv.DictReader(open(sys.argv[1] + "/team_game_rows.csv", encoding="utf-8")))
RULES = json.load(open("docs/research/wpa_change_board_rules.json", encoding="utf-8"))["margins"]
C = json.load(open(RULES["constants_file"], encoding="utf-8"))["constants"]["b"]
SEASON, SAME = str(RULES["season"]), 1e-9


def rate(rows):
    pf, nf, pa, na = (sum(float(r[k]) for r in rows) for k in ("pf", "nf", "pa", "na"))
    return 100 * (pf / nf - pa / na)


last, now = {}, {}
for r in T:
    if r["season"] == SEASON: now.setdefault(r["team"], []).append(r)
    elif r["season"] == str(int(SEASON) - 1) and r["season_type"] == "2": last.setdefault(r["team"], []).append(r)
prior = {t: rate(v) for t, v in last.items()}


def estimate(team, date, same_day):
    e = [r for r in now[team] if r["date"] < date or (same_day and r["date"] == date)]
    return ((len(e) * rate(e) if e else 0) + C["m"] * C["rho"] * prior[team]) / (len(e) + C["m"]), len(e)


def margins(same_day=False):
    out = []
    for g in M:
        (h, nh), (a, na) = estimate(g["home"], g["date"], same_day), estimate(g["away"], g["date"], same_day)
        p = 1 / (1 + math.exp(-(C["intercept"] + C["slope"] * (h - a))))
        out.append((RULES["sigma"] * NormalDist().inv_cdf(p), nh, na))
    return out


def compare(mine, study):
    gap = [abs(x[0] - s) for x, s in zip(mine, study)]
    return sum(d > SAME for d in gap), max(gap)


study = [float(g["margin"]) for g in M]
mine = margins()
differ, largest = compare(mine, study)
counts = sum((x[1], x[2]) != (int(g["n_home"]), int(g["n_away"])) for x, g in zip(mine, M))
leak = compare(margins(same_day=True), study)[0]
moved = compare(mine, [study[0] + 0.01] + study[1:])[0]
out = {"games": len(M), "margins_differ": differ, "largest_gap_points": largest, "game_counts_differ": counts,
       "same_as_within_points": SAME, "planted_same_day_margins_differ": leak, "planted_one_margin_caught": moved}
print(json.dumps(out, indent=1))
if differ or counts or not leak or moved != 1: sys.exit("the second derivation does not agree, or a planted error was missed")
open("docs/research/wpa_change_board_margins_rederive.json", "w", encoding="utf-8", newline="\n").write(json.dumps(out, indent=1) + "\n")
