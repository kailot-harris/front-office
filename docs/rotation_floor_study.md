# Rotation analysis: per-stat minimum-minutes reliability study

Issue: NBA_analytics#302 (R4 of the rotation analysis epic, #294).
Study run: 2026-12-02.
Script: `tools/rotation_floor_study.R`. Constants: `ROTATION_FLOOR_MINUTES_<STAT>` in `config.R`.

## Purpose

A rotation card reports how a stat changes when two teammates share the floor.
With few shared minutes, that figure is mostly noise. This study measures, for
each of the 11 rotation stats, how stable a pair's raw on/off figure is at
different amounts of shared minutes, and sets each stat's minimum shared
minutes (its floor) from that evidence. No floor is set below
`ROTATION_FLOOR_MINUTES_MIN` (100).

## Data

- Season: 2025-26, regular season (games from 2025-10-21 to 2026-04-12).
- Teams: all 30.
- Games: 1,229 distinct games, 2,453 team-games. The stint exporter left out
  9 team-games whose stints could not be reconciled with the play-by-play
  (see `export_rotation_stints()` in `build_rotation_events.R`).
- Stints: 78,788 team stints, from the per-team stints files of
  `docs/rotations_contract.md` (section 1), written by
  `export_rotation_stints(team, season, out_dir)` from a freshly built
  `cache/stint_lineups.rds` (`build_stint_dataset.R`).
- Pairs: 5,055 pairs of teammates with at least two shared games (a pair who
  played together for two teams counts once per team). A pair with a missing
  value in either half for a stat is left out of that stat's table, so pair
  counts differ slightly between stats.

All figures are measured on real stints; nothing is simulated.

## Method

For each team, each pair of teammates and each stat:

1. **Split.** The pair's shared games (games in which the two were on the
   floor together) are put in date order and alternated: the 1st, 3rd, 5th ...
   shared game go to half A, the 2nd, 4th, 6th ... to half B. The team's other
   games (the pair never together) are alternated the same way on their own
   date order, so each half also holds about half of the season's minutes with
   the pair apart.
2. **Raw on/off in each half.** The stat with both players on the floor minus
   the stat with the pair not together, computed from summed counts over the
   half's stints. This uses `load_rotation_stints()`, `rotation_stat_parts()`
   and `rotation_raw()` from `rotation_models.R`, so the study measures exactly
   the raw figure the cards report. For usage the figure is the pair's
   combined share when together minus the sum of each player's own share when
   on without the other (R3's pair reading of usage).
3. **Bands.** Pairs are grouped by full-season shared minutes: under 100,
   100-200, 200-300, 300-450, 450-600, 600-800, and 800 or more. A band with
   fewer than 30 pairs would be merged into the band below; no band needed
   merging (the smallest, 600-800, has 230 pairs).
4. **Reliability.** Within each band, the split-half r is the Pearson
   correlation, across all pairs of all 30 teams, between the half-A and half-B
   values. Full-season reliability is the Spearman-Brown step-up `2r / (1 + r)`:
   the expected correlation between two independent full seasons of the same
   pair. A 90% interval for r uses the Fisher z transform. A negative r is
   reported as it is and read as zero reliability.

Reproduce with:

```
Rscript tools/rotation_floor_study.R --export <stints_dir> --season=2026   # export, then study
Rscript tools/rotation_floor_study.R <stints_dir>                          # study only
```

`<stints_dir>` should be outside the repository. The export step needs the
2025-26 play-by-play and player box caches and `cache/stint_lineups.rds`.

## The rule

One rule, applied the same way to every stat:

- **Tier a.** The floor is the lowest band lower edge from which full-season reliability is at least **0.50** in that band and in every band above it.
- **Tier b.** If no edge passes tier a, the same search with a threshold of **0.25**, but never below `ROTATION_FLOOR_MINUTES_DEFAULT` (300).
- **Tier c.** If neither passes, the lower edge of the top band (800).
- In every case the floor is at least `ROTATION_FLOOR_MINUTES_MIN` (100).

Why 0.50: at a reliability of 0.50, half of the variation between pairs over a
full season is stable, repeatable signal and half is noise. Below it, a pair's
figure says more about chance than about the pair. It is also a common minimum
for a measure to be called moderately reliable.

Why a fallback: seven of the 11 stats never reach 0.50 in any band, even at
800 or more shared minutes, so a single 0.50 rule would leave them without a
usable floor. For those, the fallback asks for at least a quarter of the
variation to be stable, and never sets a floor below the 300 minutes the epic
started with, so the study does not loosen the earlier bar on weak evidence.
Requiring every band above the edge to pass keeps one good band from setting
the floor when larger samples do worse.

The floor is a sample-size gate only. False positives are controlled
separately by the card bar: a bootstrap interval that excludes zero and a
Benjamini-Hochberg correction at 10% across a team's pair x Impact-stat
tests (`ROTATION_FDR_METHOD`, `ROTATION_FDR_Q`; Impact family since #317).

## Floors

| Stat | Floor (shared minutes) | Tier | Reliability in the floor's band | Best band |
|---|---:|---|---:|---|
| `net_rating` | 450 | b | 0.34 (450-600) | 0.35 (600-800) |
| `off_rating` | 450 | b | 0.36 (450-600) | 0.39 (600-800) |
| `def_rating` | 450 | b | 0.25 (450-600) | 0.45 (600-800) |
| `ast_rate` | 450 | a | 0.57 (450-600) | 0.61 (800+) |
| `ts_pct` | 800 | c | 0.247 (800+) | 0.247 (800+) |
| `shot_mix` | 100 | a | 0.55 (100-200) | 0.81 (600-800) |
| `tov_rate` | 300 | b | 0.33 (300-450) | 0.49 (450-600) |
| `oreb_rate` | 450 | a | 0.53 (450-600) | 0.63 (600-800) |
| `dreb_rate` | 450 | b | 0.29 (450-600) | 0.39 (600-800) |
| `usage` | 200 | a | 0.60 (200-300) | 0.83 (800+) |
| `opp_efg_pct` | 450 | b | 0.27 (450-600) | 0.31 (800+) |

Stored as `ROTATION_FLOOR_MINUTES_NET_RATING`, `_OFF_RATING`, `_DEF_RATING`,
`_AST_RATE`, `_TS_PCT`, `_SHOT_MIX`, `_TOV_RATE`, `_OREB_RATE`, `_DREB_RATE`,
`_USAGE` and `_OPP_EFG_PCT` in `config.R`. `ROTATION_FLOOR_MINUTES_DEFAULT`
(300) is unchanged.

Notes on individual stats:

- **Shot mix and usage** are the most stable. They describe what the pair does
  (where shots come from, who takes them) more than how well it goes, and they
  settle quickly.
- **Assist rate and OREB rate** reach 0.50 from 450 minutes; at 300-450 they
  are just below it (0.43 and 0.46).
- **Net, offensive and defensive rating, DREB rate and opponent eFG%** stay
  between about 0.25 and 0.45 even with the most minutes, because scoring
  outcomes carry a lot of game-to-game noise. Their floor is 450, where the
  fallback threshold first holds in every band above.
- **Turnover rate** passes the fallback from 300 minutes (0.33, then 0.49,
  0.40, 0.35).
- **True shooting %** never reaches 0.25 in any band (best 0.247 at 800+), so
  it takes the top band's edge, 800 minutes. A pair's shooting on/off figure
  is close to noise at every sample size one season offers, and few pairs
  reach this floor (318 league-wide have 800 or more shared minutes).

Compared with the earlier quick check (net rating only, minutes estimated from
possessions): net rating is still near noise under 300 shared minutes
(0.12-0.21), a little higher at 450-800 (0.34-0.35), and lower at 800 or more
(0.27, against 0.35-0.47).

## Tables

Each table gives the pairs in the band, the split-half r with its 90%
interval, and full-season (Spearman-Brown) reliability. Bands are by
full-season shared minutes.

### `net_rating`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2336 | 0.081 | 0.047 to 0.115 | 0.150 |
| 100-200 | 889 | 0.119 | 0.064 to 0.173 | 0.212 |
| 200-300 | 541 | 0.065 | -0.006 to 0.135 | 0.122 |
| 300-450 | 450 | 0.100 | 0.022 to 0.176 | 0.181 |
| 450-600 | 268 | 0.208 | 0.109 to 0.302 | 0.344 |
| 600-800 | 230 | 0.215 | 0.109 to 0.317 | 0.354 |
| 800+ | 318 | 0.153 | 0.061 to 0.242 | 0.265 |

Floor by the rule: **450** shared minutes (tier b).

### `off_rating`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2336 | 0.112 | 0.078 to 0.146 | 0.202 |
| 100-200 | 889 | 0.160 | 0.106 to 0.213 | 0.276 |
| 200-300 | 541 | 0.067 | -0.004 to 0.137 | 0.126 |
| 300-450 | 450 | 0.116 | 0.038 to 0.192 | 0.208 |
| 450-600 | 268 | 0.221 | 0.123 to 0.315 | 0.363 |
| 600-800 | 230 | 0.241 | 0.136 to 0.341 | 0.389 |
| 800+ | 318 | 0.210 | 0.120 to 0.296 | 0.347 |

Floor by the rule: **450** shared minutes (tier b).

### `def_rating`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2336 | 0.033 | -0.001 to 0.067 | 0.064 |
| 100-200 | 889 | 0.073 | 0.018 to 0.128 | 0.136 |
| 200-300 | 541 | 0.117 | 0.046 to 0.186 | 0.209 |
| 300-450 | 450 | 0.111 | 0.033 to 0.187 | 0.199 |
| 450-600 | 268 | 0.145 | 0.044 to 0.242 | 0.253 |
| 600-800 | 230 | 0.288 | 0.185 to 0.385 | 0.447 |
| 800+ | 318 | 0.235 | 0.145 to 0.320 | 0.380 |

Floor by the rule: **450** shared minutes (tier b).

### `ast_rate`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2210 | 0.068 | 0.033 to 0.103 | 0.128 |
| 100-200 | 889 | 0.175 | 0.121 to 0.228 | 0.298 |
| 200-300 | 541 | 0.268 | 0.201 to 0.332 | 0.422 |
| 300-450 | 450 | 0.270 | 0.197 to 0.341 | 0.426 |
| 450-600 | 268 | 0.401 | 0.313 to 0.482 | 0.572 |
| 600-800 | 230 | 0.385 | 0.289 to 0.474 | 0.556 |
| 800+ | 318 | 0.443 | 0.366 to 0.515 | 0.614 |

Floor by the rule: **450** shared minutes (tier a).

### `ts_pct`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2330 | 0.106 | 0.073 to 0.140 | 0.192 |
| 100-200 | 889 | 0.087 | 0.032 to 0.142 | 0.160 |
| 200-300 | 541 | 0.040 | -0.031 to 0.110 | 0.077 |
| 300-450 | 450 | 0.061 | -0.016 to 0.138 | 0.116 |
| 450-600 | 268 | 0.095 | -0.006 to 0.194 | 0.174 |
| 600-800 | 230 | 0.077 | -0.032 to 0.185 | 0.144 |
| 800+ | 318 | 0.141 | 0.049 to 0.231 | 0.247 |

Floor by the rule: **800** shared minutes (tier c).

### `shot_mix`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2303 | 0.090 | 0.056 to 0.124 | 0.165 |
| 100-200 | 889 | 0.378 | 0.329 to 0.424 | 0.548 |
| 200-300 | 541 | 0.493 | 0.438 to 0.545 | 0.661 |
| 300-450 | 450 | 0.494 | 0.433 to 0.551 | 0.661 |
| 450-600 | 268 | 0.624 | 0.558 to 0.682 | 0.768 |
| 600-800 | 230 | 0.685 | 0.622 to 0.738 | 0.813 |
| 800+ | 318 | 0.628 | 0.569 to 0.681 | 0.771 |

Floor by the rule: **100** shared minutes (tier a).

### `tov_rate`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2335 | 0.030 | -0.004 to 0.064 | 0.059 |
| 100-200 | 889 | 0.085 | 0.030 to 0.139 | 0.157 |
| 200-300 | 541 | 0.128 | 0.058 to 0.197 | 0.227 |
| 300-450 | 450 | 0.196 | 0.120 to 0.270 | 0.328 |
| 450-600 | 268 | 0.326 | 0.233 to 0.413 | 0.492 |
| 600-800 | 230 | 0.250 | 0.146 to 0.350 | 0.400 |
| 800+ | 318 | 0.214 | 0.125 to 0.301 | 0.353 |

Floor by the rule: **300** shared minutes (tier b).

### `oreb_rate`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2253 | -0.000 | -0.035 to 0.034 | -0.001 |
| 100-200 | 889 | 0.190 | 0.136 to 0.242 | 0.319 |
| 200-300 | 541 | 0.252 | 0.184 to 0.317 | 0.402 |
| 300-450 | 450 | 0.295 | 0.223 to 0.364 | 0.456 |
| 450-600 | 268 | 0.363 | 0.273 to 0.448 | 0.533 |
| 600-800 | 230 | 0.462 | 0.372 to 0.543 | 0.632 |
| 800+ | 318 | 0.403 | 0.323 to 0.478 | 0.575 |

Floor by the rule: **450** shared minutes (tier a).

### `dreb_rate`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2228 | 0.030 | -0.005 to 0.064 | 0.058 |
| 100-200 | 889 | 0.105 | 0.050 to 0.160 | 0.191 |
| 200-300 | 541 | 0.195 | 0.126 to 0.262 | 0.326 |
| 300-450 | 450 | 0.115 | 0.038 to 0.191 | 0.207 |
| 450-600 | 268 | 0.172 | 0.073 to 0.268 | 0.293 |
| 600-800 | 230 | 0.240 | 0.135 to 0.340 | 0.387 |
| 800+ | 318 | 0.162 | 0.071 to 0.251 | 0.279 |

Floor by the rule: **450** shared minutes (tier b).

### `usage`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2206 | 0.111 | 0.076 to 0.145 | 0.200 |
| 100-200 | 889 | 0.306 | 0.255 to 0.355 | 0.468 |
| 200-300 | 541 | 0.425 | 0.365 to 0.481 | 0.596 |
| 300-450 | 450 | 0.512 | 0.452 to 0.567 | 0.677 |
| 450-600 | 268 | 0.596 | 0.527 to 0.657 | 0.747 |
| 600-800 | 230 | 0.650 | 0.583 to 0.709 | 0.788 |
| 800+ | 318 | 0.716 | 0.668 to 0.758 | 0.834 |

Floor by the rule: **200** shared minutes (tier a).

### `opp_efg_pct`

| Shared minutes | Pairs | Split-half r | 90% interval of r | Full-season reliability |
|---|---:|---:|---:|---:|
| <100 | 2295 | -0.036 | -0.071 to -0.002 | -0.076 |
| 100-200 | 889 | 0.082 | 0.026 to 0.136 | 0.151 |
| 200-300 | 541 | 0.071 | -0.000 to 0.141 | 0.132 |
| 300-450 | 450 | 0.083 | 0.005 to 0.159 | 0.153 |
| 450-600 | 268 | 0.154 | 0.054 to 0.251 | 0.267 |
| 600-800 | 230 | 0.180 | 0.072 to 0.283 | 0.305 |
| 800+ | 318 | 0.185 | 0.094 to 0.273 | 0.312 |

Floor by the rule: **450** shared minutes (tier b).

## Limits

- **One season.** The 90% intervals of r are about 0.1 wide either side in the
  top bands (230-320 pairs), so with another season a floor could move by one
  band. The study should be rerun once 2026-27 is complete.
- **The top band dips.** For most stats reliability at 800 or more is a little
  lower than at 600-800. Pairs with that many minutes are mostly starters in
  settled roles, so the true differences between them are smaller, and a
  narrower range lowers a correlation. The "every band above" condition takes
  this into account.
- **Raw, not adjusted.** The study measures the raw on/off figure. The card's
  adjusted figure is a ridge estimate that shrinks small samples toward zero
  and removes teammate effects; it is likely to be at least as stable, so these
  floors are on the cautious side for the adjusted figure.
- **Pooled across teams.** Correlations pool pairs from all 30 teams, so part
  of the stable variation is team context (a pair's minutes apart depend on its
  team's depth). Each pair's figure is still within its own team and season,
  which is what a card compares.
- **Halves are not fully independent.** Alternate games share opponents,
  stretches of the schedule and roster spells, which could raise r slightly.
  Splitting by alternate game rather than first and second half of the season
  keeps true change over the season (injuries, trades, role changes) out of
  the noise estimate.
- **Pearson r** is sensitive to a few extreme values. The under-100 band, where
  single games dominate, is the most affected, and it is below every floor.
