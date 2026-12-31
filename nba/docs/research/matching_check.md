# Matching check: result

Issue kailot-harris/NBA_analytics#637, step 2. Skill: stat-study v1.3. Replay and scoring commit `29fab825`. Rules and three amendments: `matching_check_rules.md`.

**Primary result: pass, after repairs, with a thin margin.** The first version failed (3.00 points average difference, favored teams -1.24). The pass is partly fitted to these games, because the repairs were made after that result was seen.

**The two views disagree.** The 401 games priced by the weekly projector miss the favored-team limit: -1.005 points against a limit of 1.

| Rosters, games | Games | Average difference, points | Home, signed | Favored, signed | Gap ratio | Bar |
|---|---|---|---|---|---|---|
| games-only, all | 472 | 2.81 (1.98 to 4.14) | -0.02 (-0.62 to 0.52) | -0.92 (-1.40 to -0.50) | 0.98 (0.94 to 1.02) | pass |
| games-only, weekly projector, from 27 Oct | 401 | 2.11 (1.84 to 2.40) | 0.15 (-0.09 to 0.38) | -1.00 (-1.33 to -0.73) | 0.95 (0.94 to 0.97) | miss |
| games-only, 17 to 25 Oct | 71 | 6.76 (1.77 to 8.17) | -0.96 (-2.48 to 3.63) | -0.46 (-4.46 to 0.65) | 1.11 (0.93 to 1.20) | miss |
| real rosters, all | 472 | 1.71 (1.01 to 2.68) | -0.11 (-0.57 to 0.32) | -0.25 (-0.53 to 0.08) | 1.00 (0.98 to 1.03) | pass |
| real rosters, weekly projector, from 27 Oct | 401 | 1.17 (0.77 to 1.54) | 0.00 (-0.23 to 0.24) | -0.40 (-0.61 to -0.18) | 0.98 (0.97 to 0.99) | pass |
| real rosters, 17 to 25 Oct | 71 | 4.77 (1.70 to 5.60) | -0.76 (-1.94 to 2.75) | 0.60 (-0.69 to 0.95) | 1.11 (0.97 to 1.17) | miss |

Brackets: 95% bootstrap over batches (13, 9 or 4 blocks; optimistic intervals). They do not decide the bar.

| Batch | Games | Games-only: average | favored | Real rosters: average | favored |
|---|---|---|---|---|---|
| 2026-10-17 | 46 | 8.45 | 0.75 | 5.43 | 0.98 |
| 2026-10-22 | 10 | 6.52 | -5.56 | 6.31 | 0.81 |
| 2026-10-24 | 8 | 0.96 | -0.34 | 0.96 | -0.34 |
| 2026-10-25 | 7 | 2.69 | -1.23 | 2.54 | -1.09 |
| 2026-10-27 | 45 | 2.56 | -0.83 | 1.80 | -0.82 |
| 2026-11-03 | 45 | 1.94 | -0.95 | 1.27 | -0.93 |
| 2026-11-10 | 49 | 1.72 | -0.37 | 1.53 | -0.33 |
| 2026-11-17 | 51 | 1.74 | -1.09 | 1.13 | -0.61 |
| 2026-11-24 | 38 | 2.48 | -0.52 | 1.80 | 0.04 |
| 2026-12-01 | 37 | 1.56 | -1.11 | 1.00 | -0.40 |
| 2026-12-08 | 40 | 2.94 | -1.32 | 1.66 | -0.48 |
| 2026-12-15 | 54 | 1.92 | -0.92 | 0.29 | 0.05 |
| 2026-12-22 | 42 | 2.25 | -2.06 | 0.25 | -0.13 |

## What it means
- The code and inputs replay well: with recorded rosters, the 15 and 22 Dec batches differ by about 0.3 points.
- Most of the remaining difference is rosters. Games alone cannot place players who have not played yet (long injuries, summer moves).
- Games-only rebuilds are slightly less confident than live: gaps are 5% smaller from 27 Oct. So past seasons would tend to understate overconfidence, not invent it.
- The first week and a half matches poorly, mainly because summer moves are unknown until a player's first game.

## Not checked
- Whether past seasons lose more or fewer players to long injuries than this one.
- The 1,200-minute rule on any other season's rosters.
- What remains of the 17 and 22 Oct differences with real rosters. The stored player and shot files may differ from the copies used then.
- No independent review yet. Headline figures were recomputed from the pairs files by a separate Python path and agree.
