"""Second derivation of the neutral-site study (NFL_analytics#498).

Reads only docs/research/neutral_home_term_study_games.csv and recomputes every comparison with
Python's standard library, sharing no function with the R study script:
  1. each win chance from its forecast margin (normal curve, 12.6 points)
  2. scores, differences, counts and block-resampled 95% ranges
  3. the 684 games the old code could not rate
It does not rebuild the ratings behind the margins.

    python tools/neutral_home_term_check.py            compare with the results JSON; exit 1 if off
    python tools/neutral_home_term_check.py --plant    change one game's result first; must exit 1
"""
import csv
import json
import math
import random
import sys
from collections import defaultdict

BASE = "docs/research/neutral_home_term_study_"
SIGMA = 12.6
POINT_TOL = 0.000002  # the CSV holds six decimals

with open(BASE + "games.csv", encoding="utf-8") as f:
    games = list(csv.DictReader(f))
with open(BASE + "results.json", encoding="utf-8") as f:
    res = json.load(f)
if "--plant" in sys.argv:
    g = next(g for g in games if g["neutral"] == "TRUE" and g["home_margin"] != "0")
    g["home_margin"] = str(-int(g["home_margin"]))

bad = []


def check(label, got, want, tol=0.0):
    if abs(got - want) > tol:
        bad.append(f"{label}: {got} here, {want} in the results")


def num(x):
    return None if x in ("NA", "") else float(x)


for g in games:
    for arm in ("old", "map", "new"):
        m, p = num(g["margin_" + arm]), num(g["p_" + arm])
        if (m is None) != (p is None):
            bad.append(f"{g['game_id']}: {arm} has only one of margin and chance")
        elif m is not None:
            check(f"{g['game_id']} {arm} chance", 0.5 * (1 + math.erf(m / SIGMA / math.sqrt(2))), p, 2e-6)

decided = [g for g in games if g["home_margin"] != "0"]


def score(kind, p, y):
    if kind == "brier":
        return (p - y) ** 2
    return -math.log(p if y else 1 - p)


SETS = {
    "neutral_brier": ("brier", "map", "new", True), "neutral_logloss": ("logloss", "map", "new", True),
    "all_brier": ("brier", "map", "new", False), "all_logloss": ("logloss", "map", "new", False),
    "map_brier": ("brier", "old", "map", False),
}
KEEP = {
    "all games in the set": lambda g: True,
    "without the 20 listed games": lambda g: g["listed"] == "FALSE",
    "regular season only": lambda g: g["game_type"] == "REG",
    "without 2020": lambda g: g["season"] != "2020",
}
rng = random.Random(498)
worst_end = {}
for name, (kind, a, b, neutral_only) in SETS.items():
    cmp_ = res["comparisons"][name]
    rows = [g for g in decided if (g["neutral"] == "TRUE" or not neutral_only)
            and all(num(g["p_" + arm]) is not None for arm in (a, b))]
    before, after = [], []
    diffs = []
    for g in rows:
        y = 1 if float(g["home_margin"]) > 0 else 0
        s = [score(kind, num(g["p_" + arm]), y) for arm in (a, b)]
        before.append(s[0])
        after.append(s[1])
        diffs.append((g, s[1] - s[0]))
    check(name + " games", len(rows), cmp_["n_games"])
    check(name + " before", sum(before) / len(rows), cmp_["before"], POINT_TOL)
    check(name + " after", sum(after) / len(rows), cmp_["after"], POINT_TOL)
    signs = set()
    for t in cmp_["intervals"]:
        keep = KEEP.get(t["check"]) or (lambda g, s=t["check"].split()[-1]: g["season"] != s)
        blocks = defaultdict(lambda: [0, 0.0])
        for g, d in diffs:
            if keep(g):
                key = g["season"] if t["block"] == "season" else (g["season"], g["home_team"])
                blocks[key][0] += 1
                blocks[key][1] += d
        v = list(blocks.values())
        label = f"{name} / {t['check']} / {t['block']}"
        check(label + " games", sum(x[0] for x in v), t["n_games"])
        check(label + " blocks", len(v), t["n_blocks"])
        check(label + " difference", sum(x[1] for x in v) / sum(x[0] for x in v), t["estimate"], POINT_TOL)
        draws = []
        for _ in range(2000):
            pick = rng.choices(v, k=len(v))
            draws.append(sum(x[1] for x in pick) / sum(x[0] for x in pick))
        draws.sort()
        off = max(abs(draws[49] - t["lo"]), abs(draws[1949] - t["hi"])) / (t["hi"] - t["lo"])
        worst_end[name] = max(worst_end.get(name, 0), off)
        if off > 0.10:
            bad.append(f"{label}: an end of the range is off by {off:.0%} of its width")
        signs.add(-1 if draws[1949] < 0 else 1 if draws[49] > 0 else 0)
    said = cmp_["verdict"]
    want = ("cannot be told apart" if signs == {0} else
            "cannot be told apart (checks disagree)" if len(signs) > 1 else "better or worse")
    if said != want:
        bad.append(f"{name}: verdict '{said}', ranges say '{want}'")

skipped = [g for g in games if num(g["p_old"]) is None]
neutral = [g for g in games if g["neutral"] == "TRUE"]
check("ties", len(games) - len(decided), res["audit"]["ties"])
check("neutral games", len(neutral), res["audit"]["neutral_games"])
won = [g for g in neutral if float(g["home_margin"]) > 0]
check("listed home side won", len(won), res["audit"]["neutral_home_won"])
check("completed games", len(games), res["audit"]["completed_games"])
check("rated by the old code", len(games) - len(skipped), res["audit"]["rated_old"])
check("rated by the new code", sum(num(g["p_new"]) is not None for g in games), res["audit"]["rated_new"])
for t in res["audit"]["unrated_old_by_team"]:
    check("skipped with " + t["team"], sum(t["team"] in (g["home_team"], g["away_team"]) for g in skipped), t["Freq"])
if any(not {"OAK", "SD", "STL"} & {g["home_team"], g["away_team"]} for g in skipped):
    bad.append("a skipped game has none of OAK, SD, STL")

for name, off in worst_end.items():
    print(f"{name}: largest gap at an end of a range, {off:.1%} of its width")
print("\n".join(bad[:20]) if bad else "all figures agree")
sys.exit(1 if bad else 0)
