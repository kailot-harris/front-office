"""Draws and prints the hand-check sheet for the rest and schedule study (NFL_analytics#484).

30 regular-season games per group, seed 484, from the committed game files. Each block shows the raw
schedule rows (this game and each club's last one) above the study's inputs, for a reader to compare.
The reading is recorded in docs/research/nfl_rest_schedule_handcheck.csv; this script judges nothing.

  python tools/nfl_rest_schedule_sample.py schedule.csv
"""
import sys

import numpy as np
import pandas as pd

MOVED = {"OAK": "LV", "SD": "LAC", "STL": "LA"}
GROUPS = [(2004, 2008), (2009, 2025), (2026, 2026)]

s = pd.read_csv(sys.argv[1])
f = pd.concat([pd.read_csv(f"docs/research/nfl_rest_schedule_{n}.csv") for n in ("games_all", "holdout_games")])
f = f[f.game_type == "REG"].drop_duplicates("game_id").set_index("game_id")
rng = np.random.default_rng(484)
clubs = [s.home_team.replace(MOVED), s.away_team.replace(MOVED)]
for lo, hi in GROUPS:
    for g in sorted(rng.choice(sorted(f.index[f.season.between(lo, hi)]), 30, replace=False)):
        r, x = s[s.game_id == g].iloc[0], f.loc[g]
        print(g, r.weekday, r.gameday, r.location)
        for t in (r.home_team, r.away_team):
            c = MOVED.get(t, t)
            q = s[(s.season == r.season) & (s.gameday < r.gameday) & ((clubs[0] == c) | (clubs[1] == c))].sort_values("gameday")
            p = q.iloc[-1] if len(q) else None
            print(f"    {t}: " + ("no earlier game" if p is None else f"last {p.weekday} {p.gameday} at {p.home_team} {p.location}"))
        print("    study:", ", ".join(f"{k} {x[k]:.4g}" for k in f.columns if k in (
            "home_gap", "away_gap", "rest_diff", "short_diff", "bye_diff", "thursday", "monday", "both_short", "opener", "neutral",
            "miles_home_diff", "east_home_diff", "west_home_diff", "miles_prev_diff", "east_prev_diff", "west_prev_diff")))
