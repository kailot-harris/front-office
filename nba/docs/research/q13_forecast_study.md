# Do first-three-quarters team ratings forecast games better? (NBA_analytics#559)

Skill: stat-study v1.2. Source commit: `8771ec4a` (the commit that scored the holdout; rules
`0358cb36`, fit `9a7ded8b`). Later commits add checks and text only and change no result file. Script: `tools/q13_forecast_study.R`.
Research only: nothing here changes the pipeline or the site. Everything below is a
**backtest**; nothing here is a ledger forecast.

Branch note: built on the head of PR NBA_analytics#557 (`0e3659c7`), which was open and not on
`main` when this started; this study reuses `R/fourth_quarter.R` from that PR. That PR has since
merged and this branch has `main` merged in.

## Answer

No. A rating built only from the first three quarters does not forecast game winners better than
the same rating built from the whole game, and on the two holdout seasons it was slightly worse:
Brier score 0.2151 against 0.2125 over 2,458 games, a paired difference of +0.0027 (95% interval
+0.0007 to +0.0046; lower is better). What does help is pulling a rating toward the league
average early in the season, by how reliable it is after that many games. The full-game rating
treated that way beat the home-team-record baseline in both the fit seasons and the holdout
(holdout difference -0.0039, interval -0.0065 to -0.0011), which is a gain of under 2% of the
score. Its fit-season reading is at the edge, though (interval -0.0021 to -0.0001, and it touches
zero when games are resampled by home team-season); the shrunk rating with garbage time dropped
is the one whose "better" holds under every resampling tried. Quarter 1 alone is clearly worse than everything except a coin flip. Against the production
forecast itself the comparison is only possible on 389 games of 2026-27, and there no candidate
can be told apart from it.

Site verdict in the skill's terms: **do not show**. Nothing here earns a place on the site.

| Candidate | Against the home-record baseline | Against the full-game rating |
|---|---|---|
| a full game | no different (checks disagree) | (reference) |
| a_shrunk full game, shrunk | **better** | **better** |
| b quarters 1-3 | no different (checks disagree) | no different (checks disagree) |
| b_shrunk quarters 1-3, shrunk | no different | no different (checks disagree) |
| c garbage time dropped | no different (checks disagree) | no different (checks disagree) |
| c_shrunk garbage time dropped, shrunk | **better** | **better** |
| d quarter 1 | **worse** | **worse** |
| d_shrunk quarter 1, shrunk | **worse** | **worse** |

"Checks disagree" means the holdout and the fit seasons gave different answers; the intervals
for both are in Findings. Where they disagree for a, b and c against the baseline, the fit
seasons say worse and the holdout cannot tell.

**The "b quarters 1-3 against the full-game rating" cell is set by rounding.** The holdout says
worse (+0.0027, +0.0007 to +0.0046). The fit seasons give +0.0009 with a lower bound that the
fit results file stores as 0.0000: that file is written to four decimals and the holdout
phase read the fit intervals back from it. The rule needs the interval to exclude zero, so a
stored 0.0000 reads "no different". The unrounded bound was not kept. A second draw of the same
game bootstrap, in the added checks, gave a lower bound that also rounds to 0.0000 but lies just
above zero (`excludes_zero` is true for that row in `q13_forecast_added_checks.json`), so at full
precision this cell could read **worse**, not "no different (checks disagree)". The study was not re-run to settle it. Either
reading leaves the answer at "no": quarters 1-3 are not better than the full game.

## Question

Does a team-strength figure built only from the first three quarters (and the variants below)
forecast NBA game results better, out of sample, than the figures the production forecast uses
now? A fan's version: "if the fourth quarter is mostly noise, do you pick winners better by
ignoring it?"

- Unit: the game. Population: NBA regular-season games, 13 fit seasons and 2 holdout seasons;
  postseason reported apart; 2026-27 shown only.
- What would count as an answer: for each candidate, better than the baseline, no different, or
  worse, with the interval.
- Issue number and seed: 559.

### What the production forecast uses

Read from the code before any study code was written; the full chain with file names is in
`q13_forecast_rules.md`. In short: the ledger publishes `predicted_home_win_prob` from the
prediction log; the log is filled weekly by `tools/project_week_predictions.R`; that forecast is
`pnorm(margin / sqrt(11.8^2 + sd_home^2 + sd_away^2))`, with
`margin = ensemble_net_rating(home) - ensemble_net_rating(away) + 2.40 + travel-and-rest term`;
and `ensemble_net_rating` (`season_simulator.R`) blends four ratings: 0.35 bottom-up player
ratings over the projected rotation, 0.25 RAPM over a 10-man rotation, 0.20 bottom-up plus a
shot-quality and travel term, 0.20 bottom-up plus a style-similarity term.

So production's team-strength input is a **player-based blend**. It uses no team
points-per-possession figure from any quarter and no win-loss record. It cannot be rebuilt for
past seasons without look-ahead (rosters, injuries and constants have no history), so it enters
this study only as logged: the ledger's `genuine` rows for 2026-27.

## Data

- **Source and loader.** ESPN play-by-play as released by hoopR. Seasons through 2024-25 are the
  files PR #557 downloaded into its worktree's `cache/q4/`, read here with `readRDS` only; the md5
  of all 13 fit-season files equals the one #556 recorded. 2025-26 and 2026-27 come from the
  project cache, read-only. This study downloaded nothing. `qf_team_games()` in
  `R/q13_forecast.R` turns a season into one row per team per game.
- **Seasons.** Fit: the 13 usable fit seasons of #556 (2006-07 to 2011-12, 2013-14, 2017-18,
  2018-19, 2020-21 to 2023-24). 2019-20 dropped by rule, no with/without run. The other seasons
  between 2001-02 and 2016-17 fail #556's usability rule. Holdout: 2024-25 and 2025-26, scored
  once. 2026-27, through 2026-12-17, shown and never fitted.
- **Rows in and out, fit seasons.** 15,567 regular-season games in the files; 80 fail a game
  check (running score goes down, final score does not match the scoring plays, sides missing, or
  fewer than four quarters) and 15 are All-Star or other non-league games; **15,472** kept.
  Postseason 1,084, 6 fail, **1,078** kept. Per-season counts are in the rules JSON.
- **Rows in and out, holdout.** 2024-25: 1,234 in the file, 5 dropped: Golden State at Portland
  (2024-10-23), Atlanta at Portland (2024-11-17) and three All-Star mini-games. 2025-26: 1,234, 5
  dropped: Denver at Minnesota (2025-11-15) and four All-Star mini-games. **2,458** regular-season
  games kept, 169 postseason. 2026-27: 399 games, none dropped.
- **Play-in games** (season type 5) are in neither the ratings nor the scores.
- **Comparability across seasons.** Not re-done here: the files are byte-identical to those #556
  checked for event types per season.
- **Missing values.** None in date, period, running score or clock in any season used. Action
  plays with no team id: 60 to 2,338 a season in the fit seasons (1,315 and 1,573 in the holdout
  seasons); these plays are given to neither side, as in #556. No imputation anywhere.
- **Result of a game** is the final running score, overtime included. No kept game is tied.

## Method

**Ratings.** Net points per 100 possessions (points scored per possession minus points allowed
per possession), regulation only, over the team's games of the same season on a strictly earlier
date. A team with no earlier game gets 0. Possessions are counted event by event with #556's
rule.

- **a** full game. **b** quarters 1-3. **c** full game with garbage time dropped (the committed
  25/20/15 rule in `R/fourth_quarter.R`). **d** quarter 1.
- **Shrunk versions.** Each rating times `n / (n + k)`, n the team's games so far. k comes from
  that rating's reliability curve, measured #556's way: split each team-season's games odd/even
  in date order, take the first n of each half, correlate the halves across team-seasons, n = 1
  to 41. A one-number curve `r(n) = n / (n + k)` is fitted to it by least squares. k is the number
  of games at which the rating is half signal and half chance.
- **Sensitivity runs** (no verdict): a and b with possessions from the box-score estimate
  (FGA + 0.44 FTA + TOV - OREB); a and b as points margin per game with no possession count.

**From rating to forecast.** `P(home win) = plogis(intercept + slope x (home - away))`, fitted
by logistic regression on regular-season games. Fit seasons: leave one season out (its games are
forecast with intercept, slope and k from the other 12). Holdout and 2026-27: intercept, slope
and k from all 13 fit seasons, committed in `q13_forecast_frozen.json` before the holdout was
loaded.

**Baselines.** A coin flip (0.5). The home-team record: the ledger's own
`baseline_home_record()` from `tools/build_forecast_ledger.R`, given results from earlier dates
only (record shrunk by 5 wins and 5 losses, log5, previous season's home win share). The
production forecast: 2026-27 ledger rows only.

**Scores.** Brier score (mean squared error of the probability; a coin flip scores 0.25, lower
is better) and log-loss; calibration by fifth of the forecast; accuracy secondary.
**Intervals.** 95% percentile intervals from a game bootstrap (whole games resampled, 2,000
resamples, seed 559). Paired differences are candidate minus reference on the same resampled
games; negative means the candidate scored better.

**Verdict rule** (fixed in the rules commit). On regular-season Brier: better if the interval of
the paired difference is wholly below 0, worse if wholly above, otherwise no different; read on
the holdout and on the fit seasons, and "checks disagree" when the two differ.

Reused repo functions: `pbp_apply_play_order()`, `fq_states()`, `fq_possessions()`,
`fq_garbage()`, `possession_states()`, `baseline_home_record()`,
`previous_season_home_win_rate()`.

## Verification

- **Second derivation of the headline.** `tools/q13_forecast_rederive.R` recomputes the holdout
  regular-season Brier for b and b_shrunk by a different path: possessions from the per-play
  `possession_states()` loop in `R/live_possession.R` and a plain loop over plays; points through
  three quarters from the running score at the end of quarter 3; ratings by filtering each team's
  earlier dates and summing, game by game; winners from the team box-score cache. Result: b
  0.215128 against the study's 0.2151, b_shrunk 0.211270 against 0.2113, on the same 2,458 games.
  The largest gap between any game's forecast and the study's CSV is 0.000005, which is the CSV's
  rounding.
- **One game by hand.** Detroit hosted Cleveland on 2026-02-27. Before it, Detroit had played 57
  games: 5,077 points on 4,389 possessions and 4,705 allowed on 4,392 in quarters 1-3, so
  100 x (5077/4389 - 4705/4392) = +8.55. Cleveland, 60 games: 5,366 on 4,634 and 5,211 on 4,659,
  +3.95. Difference 4.60; `plogis(0.3736 + 0.0727 x 4.60)` = 0.670. Detroit won 122-119; the
  game's Brier contribution is (0.670 - 1)^2 = 0.109.
- **Winners against a second source.** Home win and home points against the team box-score
  cache, which starts in 2018-19. Winner: 6,402 of 6,402 fit-season games from 2018-19 on, 2,627
  of 2,627 holdout games and 399 of 399 in 2026-27 agree. Home points differ in 2 games of
  2018-19, 1 of 2023-24 and 1 of 2026-27 without changing a winner. The eight earlier fit seasons
  have no second source here (see Not checked).
- **Team-game table against #556.** All 33,100 fit-season team-game rows match #556's cached
  table exactly on ten shared columns (quarters 1-3 and fourth-quarter points and possessions,
  with and without garbage time).
- **Look-ahead tests.**
  1. 600 seeded team-games had all four ratings recomputed the slow way: 600 of 600 identical.
  2. Every sum on or after each season's median date was replaced by a random number: 15,558 of
     15,558 team-game ratings on or before that date did not move; 17,382 of 17,542 after it did
     (the other 160 are a team's first game after the date, whose history is all earlier).
  3. A control that leaks on purpose (b_leak: quarters 1-3 over the whole season, the game
     itself included) scores 0.2047 on the fit seasons against 0.2199 for the honest b. A leak of
     that kind would show as a gap about four times the largest real gap between candidates.
- **Tests.** `tests/test_q13_forecast.R`, 43 checks on synthetic inputs: walk-forward sums
  against filter-and-sum, the look-ahead property, the team-game table on a hand-made season,
  the curve fit, the scores, the bootstrap, and that the baseline is the ledger's function on
  earlier dates only.
- **Hand-check of the detection rules.** None was done in this study. The possession and
  garbage-time rules are #556's, which had 30 fit-season and 30 holdout fourth quarters read
  against the play text: garbage-time start 30 of 30 both times; possessions off by 1 to 3 in 10
  of 30 fit-season quarters (33%) and 47% of holdout quarters, nearly always on both sides
  together. Quarters 1-3 were never read. This is why the sensitivity runs exist.
- **Rehearsal, disclosed.** Before the holdout run, the holdout code was rehearsed on two fit
  seasons (`Q13_DRY=1`). That rehearsal also derived the 2024-25 and 2025-26 team-game tables to
  get their home win shares (668 of 1,229 and 682 of 1,229), which I saw. No forecast for those
  seasons had been computed or scored at that point, and no rule or code affecting a score was
  changed between the rehearsal and the single holdout run.
- **What fixes the rules and the frozen model, and what does not.** Git blob hashes at the head
  of this branch: `q13_forecast_rules.json` `e9bb362fbffef50ee6096014f08edc2aac294425` and
  `q13_forecast_rules.md` `8d7d3225720b2fc59d8e1922d704fdf891a161a6`, both identical to the
  blobs in the rules commit `0358cb36`; `q13_forecast_frozen.json`
  `e851dc7fd99c336435e8a7367430c5ee8c16a4ff` and `q13_forecast_study_results.json`
  `fb6b787d538016a9f954ef28a6693ea472bc8413`, identical to the fit commit `9a7ded8b`;
  `q13_forecast_holdout_results.json` `95225bec2c2d88170c79956be7d460abd489a0bc`, identical to
  the holdout commit `8771ec4a` (`git rev-parse <commit>:docs/research/<file>` shows each). So
  none of these files changed after the commit that made it. The holdout results do not record a
  hash of the rules or frozen file they were scored with; they record the frozen file's
  `generated_at`. The script's guard against a second scoring is only a check that the holdout
  results file exists. The commit order and that guard are consistent with one scoring, but
  nothing beyond them and my statement here rules out an earlier, discarded scoring. There was
  none.
- **A cached file was overwritten by a later rehearsal, disclosed.** On 2026-12-18 at 15:14,
  after everything above was committed, a `Q13_DRY=1` rehearsal (run to show that naming the
  garbage-time rule as a constant changed nothing) wrote its two fit seasons over
  `cache/q13/holdout_objects.rds`, the uncommitted per-game holdout object that
  `tools/q13_forecast_added_checks.R` reads. The rehearsal wrote that one file outside its own
  folder; that is a fault in the script, now fixed. No committed file was touched: the blob
  hashes above are unchanged, and the added-checks results in the repo were computed at 13:19,
  before the overwrite, on the true 2,458 holdout games. A later re-run of the added-checks
  script read the wrong object (2,449 games); its output was discarded and nothing from it is in
  this write-up. The script now stops if the cached object does not match the committed holdout
  results. The true object can only be rebuilt by running the holdout phase again, which has not
  been done.

## Data quality

| Season | Regular games kept | Postseason kept | Overtime games | Action plays with no team |
|---|---|---|---|---|
| 2006-07 | 1,207 | 78 | 89 | 2,338 |
| 2007-08 | 1,213 | 83 | 65 | 2,286 |
| 2008-09 | 1,228 | 84 | 77 | 2,277 |
| 2009-10 | 1,224 | 82 | 72 | 2,292 |
| 2010-11 | 1,218 | 80 | 87 | 2,244 |
| 2011-12 | 986 | 84 | 69 | 1,838 |
| 2013-14 | 1,202 | 86 | 86 | 2,227 |
| 2017-18 | 1,211 | 82 | 64 | 108 |
| 2018-19 | 1,227 | 81 | 71 | 129 |
| 2020-21 | 1,080 | 85 | 59 | 112 |
| 2021-22 | 1,227 | 87 | 59 | 60 |
| 2022-23 | 1,224 | 84 | 82 | 81 |
| 2023-24 | 1,225 | 82 | 62 | 1,221 |
| 2024-25 (holdout) | 1,229 | 84 | 65 | 1,315 |
| 2025-26 (holdout) | 1,229 | 85 | 59 | 1,573 |
| 2026-27 (shown) | 399 | 0 | 16 | 687 |

No exact duplicate rows and no duplicate (game, play number) keys in any season used. No team
plays twice on one date in the fit seasons. Dropped games are named in Data (holdout) and listed
by id in the rules JSON (fit). The previous-season home win shares the baseline needs come from
that season's checked games; for 2020-21 the previous season has no play-by-play file and the
share (584 of 1,059) is from the team box-score cache; five 2005-06 games with a tied final in
the release were left out of that season's share.

## Findings

### How reliable each rating is

| Rating | r at 10 games per half | r at 20 | r at 41 (178 team-seasons) | k (95% interval) |
|---|---|---|---|---|
| a full game | 0.50 | 0.66 | 0.85 | 9.8 (8.0 to 12.1) |
| b quarters 1-3 | 0.51 | 0.63 | 0.82 | 11.1 (9.0 to 13.9) |
| c garbage time dropped | 0.53 | 0.67 | 0.84 | 9.6 (7.9 to 11.8) |
| d quarter 1 | 0.32 | 0.41 | 0.61 | 25.0 (19.5 to 32.5) |

390 team-seasons at 10 and 20 games per half. The intervals on k are from 1,000 team-season
resamples. Quarters 1-3 are **not** more reliable than the whole game: the three k intervals
overlap and b's is the highest of the three. #556 found the fourth quarter alone unstable; that
does not carry over to a full-game figure, which has a third more possessions than quarters 1-3.

### Regular season: scores

Brier with its 95% interval; coin flip is 0.2500 in every set.

| Model | Fit seasons, leave one out (15,472 games; home won 8,989) | Holdout (2,458 games; home won 1,350) |
|---|---|---|
| home_record | 0.2165 (0.2140-0.2187) | 0.2133 (0.2077-0.2191) |
| a | 0.2190 (0.2167-0.2214) | 0.2125 (0.2060-0.2192) |
| a_shrunk | 0.2154 (0.2129-0.2179) | 0.2094 (0.2027-0.2166) |
| b | 0.2199 (0.2175-0.2222) | 0.2151 (0.2088-0.2215) |
| b_shrunk | 0.2159 (0.2134-0.2184) | 0.2113 (0.2046-0.2180) |
| c | 0.2189 (0.2165-0.2213) | 0.2140 (0.2075-0.2207) |
| c_shrunk | 0.2151 (0.2126-0.2176) | 0.2100 (0.2033-0.2170) |
| d | 0.2286 (0.2266-0.2306) | 0.2271 (0.2217-0.2323) |
| d_shrunk | 0.2229 (0.2206-0.2251) | 0.2200 (0.2142-0.2257) |

Accuracy runs from 0.627 (d) to 0.653 on the fit seasons and 0.629 (d) to 0.672 on the holdout;
no candidate's accuracy differs from the baseline's 0.649 and 0.663 except quarter 1, which is
lower in both. Log-loss tells the same story as Brier in every row (JSON).

### Regular season: paired Brier differences (candidate minus reference)

| Candidate | vs home_record, fit | vs home_record, holdout | vs full game (a), fit | vs full game (a), holdout |
|---|---|---|---|---|
| a | +0.0026 (+0.0013, +0.0038) | -0.0008 (-0.0040, +0.0023) | | |
| a_shrunk | -0.0011 (-0.0021, -0.0001) | -0.0039 (-0.0065, -0.0011) | -0.0037 (-0.0044, -0.0029) | -0.0030 (-0.0051, -0.0009) |
| b | +0.0034 (+0.0021, +0.0049) | +0.0018 (-0.0020, +0.0053) | +0.0009 (+0.0000, +0.0017) | +0.0027 (+0.0007, +0.0046) |
| b_shrunk | -0.0006 (-0.0017, +0.0006) | -0.0020 (-0.0054, +0.0011) | -0.0031 (-0.0042, -0.0021) | -0.0012 (-0.0038, +0.0013) |
| c | +0.0024 (+0.0013, +0.0037) | +0.0007 (-0.0025, +0.0039) | -0.0001 (-0.0006, +0.0003) | +0.0015 (+0.0005, +0.0027) |
| c_shrunk | -0.0013 (-0.0023, -0.0004) | -0.0034 (-0.0059, -0.0006) | -0.0039 (-0.0048, -0.0031) | -0.0025 (-0.0046, -0.0004) |
| d | +0.0121 (+0.0102, +0.0140) | +0.0138 (+0.0092, +0.0184) | +0.0095 (+0.0079, +0.0112) | +0.0146 (+0.0105, +0.0187) |
| d_shrunk | +0.0064 (+0.0047, +0.0081) | +0.0067 (+0.0026, +0.0108) | +0.0038 (+0.0021, +0.0055) | +0.0075 (+0.0036, +0.0114) |

- The unshrunk ratings lose to the home-record baseline on the fit seasons. The baseline is
  itself shrunk (5 wins and 5 losses added), so this is shrinkage against no shrinkage, not
  records against points.
- b against a on the fit seasons: the interval's lower end is at zero to four decimals, so the
  rule reads it as no different; the holdout reads worse.
- Per season, on the fit seasons: b beat a in 5 of 13; a_shrunk beat home_record in 9 of 13;
  b_shrunk beat home_record in 8 of 13 and beat a_shrunk in 6 of 13. Holdout seasons one at a
  time: a_shrunk against home_record is -0.0020 (-0.0061, +0.0020) in 2024-25 and -0.0057
  (-0.0095, -0.0017) in 2025-26.

**Added after the holdout was scored, so it decides nothing** (`q13_forecast_added_checks.json`):
shrunk against shrunk, quarters 1-3 against the full game. Fit seasons +0.0005 (-0.0002,
+0.0012); holdout +0.0018 (+0.0001, +0.0036). Garbage time dropped against the full game: fit
-0.0003 (-0.0006, +0.0001); holdout +0.0005 (-0.0005, +0.0015). Dropping the fourth quarter does
not help with shrinkage either; dropping only garbage time makes no measurable difference.

### Clustered resampling (added after the holdout was scored; decides nothing)

Asked for in review of the pull request. The game bootstrap treats games as independent, but a
team's rating error repeats across that team's games, and games in the same week share the same
state of the ratings. The paired Brier differences were resampled again in blocks: every game on
a date together, every game in a season-week together (7-day blocks from each season's first
game), every home game of a team-season together, and whole seasons together. Whole seasons
give only 13 blocks on the fit seasons, which is coarse, and were not run on the 2 holdout
seasons. 2,000 resamples, seed 559, in `tools/q13_forecast_added_checks.R`; all 17 pairs and
both sets are in `q13_forecast_added_checks.json`. That file holds four decimals; several bounds
sit closer to zero than that, and for those the tables give the stored 0.0000 with the side of
zero taken from the file's `excludes_zero` flag, which was computed before rounding. The "game" row repeats the study's method
with a different random draw. The verdict rule and every verdict stay as fixed in the rules.

Fit seasons, 15,472 games, 95% interval of the paired Brier difference:

| Blocks (count) | a_shrunk vs home_record (-0.0011) | c_shrunk vs home_record (-0.0013) | a_shrunk vs a (-0.0037) | b vs a (+0.0009) |
|---|---|---|---|---|
| game (15,472), as in the study | -0.0021, -0.0001 | -0.0023, -0.0004 | -0.0044, -0.0029 | 0.0000 (just above zero), +0.0017 |
| date (2,062) | -0.0020, -0.0001 | -0.0022, -0.0004 | -0.0046, -0.0028 | 0.0000 (not above zero), +0.0017 |
| season-week (316) | -0.0021, -0.0002 | -0.0022, -0.0005 | -0.0049, -0.0025 | +0.0001, +0.0017 |
| home team-season (390) | -0.0022, 0.0000 (not below zero) | -0.0024, -0.0003 | -0.0045, -0.0028 | 0.0000 (not above zero), +0.0018 |
| season (13, coarse) | -0.0019, -0.0002 | -0.0021, -0.0004 | -0.0043, -0.0030 | -0.0006, +0.0023 |

Holdout, 2,458 games:

| Blocks (count) | a_shrunk vs home_record (-0.0039) | c_shrunk vs home_record (-0.0034) | a_shrunk vs a (-0.0030) | b vs a (+0.0027) |
|---|---|---|---|---|
| game (2,458), as in the study | -0.0065, -0.0011 | -0.0059, -0.0006 | -0.0051, -0.0009 | +0.0007, +0.0046 |
| date (329) | -0.0066, -0.0012 | -0.0060, -0.0007 | -0.0055, -0.0009 | +0.0007, +0.0047 |
| season-week (50) | -0.0073, -0.0006 | -0.0062, -0.0004 | -0.0060, -0.0005 | +0.0004, +0.0048 |
| home team-season (60) | -0.0066, -0.0012 | -0.0060, -0.0007 | -0.0050, -0.0010 | +0.0009, +0.0044 |

What this shows:

- **c_shrunk against the home-record baseline** excludes zero under every blocking in both sets.
- **a_shrunk against the home-record baseline** excludes zero under every blocking on the
  holdout, and on the fit seasons under four of the five; resampled by home team-season its
  upper end is 0.0000 at four decimals and not below zero, so it touches zero. The fit-season reading was already at the edge
  (-0.0001) and this confirms it is an edge reading, not a comfortable one.
- **The shrunk ratings against the unshrunk full-game rating** hold everywhere on the fit
  seasons. On the holdout a_shrunk holds everywhere; c_shrunk against a holds under three of
  four and touches zero by season-week (-0.0055, 0.0000, not below zero).
- **b against a on the fit seasons** sits on zero whichever way it is resampled: two blockings
  put the lower end just above zero, three just below. The study's own draw read it as no
  different. The holdout reading (worse) holds under every blocking.
- **b_shrunk against a_shrunk on the holdout** (+0.0018) excludes zero by game and by home
  team-season and does not by date (lower end 0.0000, not above zero) or by season-week (-0.0004), so "quarters 1-3
  shrunk is worse than the full game shrunk" is not established.
- Of the 17 pairs in two sets, no other pair changes its reading under any blocking.

### Early games (either team has played fewer than 20), reported apart

| Model | Fit, 4,024 games | Holdout, 622 games |
|---|---|---|
| home_record | 0.2283 (0.2241-0.2327) | 0.2197 (0.2097-0.2299) |
| a | 0.2356 (0.2300-0.2414) | 0.2108 (0.1960-0.2258) |
| a_shrunk | 0.2266 (0.2221-0.2311) | 0.2061 (0.1939-0.2185) |
| b | 0.2359 (0.2303-0.2415) | 0.2158 (0.2008-0.2319) |
| b_shrunk | 0.2264 (0.2221-0.2308) | 0.2102 (0.1987-0.2221) |
| c_shrunk | 0.2257 (0.2213-0.2303) | 0.2087 (0.1966-0.2210) |
| d_shrunk | 0.2353 (0.2316-0.2392) | 0.2287 (0.2189-0.2390) |

Shrinkage matters most here, as expected. On the fit seasons a_shrunk against a is -0.0090
(-0.0117, -0.0066) in early games and -0.0018 (-0.0023, -0.0011) in later games. Against
home_record in early holdout games: a_shrunk -0.0135 (-0.0190, -0.0081), b_shrunk -0.0095
(-0.0160, -0.0030), c_shrunk -0.0109 (-0.0165, -0.0053). On the fit seasons the same comparisons
are much smaller: a_shrunk -0.0017 (-0.0039, +0.0004), b_shrunk -0.0019 (-0.0044, +0.0006),
c_shrunk -0.0026 (-0.0046, -0.0005). So the size of the early-season gain in the holdout should
not be relied on. Quarters 1-3 are not better than the full game early either: b against a is
+0.0003 (-0.0025, +0.0030) on the fit seasons and +0.0050 (-0.0009, +0.0107) on the holdout.

### Later games (both teams have played 20 or more)

Fit, 11,448 games: home_record 0.2123, a 0.2132, a_shrunk 0.2114, b 0.2143, b_shrunk 0.2122,
c_shrunk 0.2114. Holdout, 1,836 games: home_record 0.2112, a 0.2130, a_shrunk 0.2106, b 0.2149,
b_shrunk 0.2116, c_shrunk 0.2104. Against home_record, the intervals of a_shrunk, b_shrunk and
c_shrunk span zero in both checks (a_shrunk: fit -0.0008, -0.0019 to +0.0002; holdout -0.0006,
-0.0038 to +0.0027). The shrunk quarter-1 rating does not: it is worse in later games too (fit
+0.0062, +0.0042 to +0.0081; holdout +0.0059, +0.0011 to +0.0103). Once teams have played 20
games, a shrunk full-game, quarters 1-3 or garbage-time-dropped rating and a shrunk record
forecast about equally well.

### Postseason, reported apart

Fit, 1,078 games: home_record 0.2187 (0.2113-0.2265), a 0.2193, a_shrunk 0.2180, b 0.2206,
b_shrunk 0.2194 (0.2111-0.2279); no candidate except quarter 1 differs from the baseline. Holdout, 169 games: home_record 0.2300
(0.2111-0.2504), a 0.2311, b 0.2397, b_shrunk 0.2463; b against a is +0.0085 (+0.0036, +0.0135).
169 games is too few to judge a candidate, and playoff pairings repeat within a series, which a
game bootstrap treats as independent.

### Calibration by fifth of the forecast, regular season

Mean forecast, then home wins of games (share).

| Fifth | home_record, fit | a_shrunk, fit | b_shrunk, fit | home_record, holdout | a_shrunk, holdout | b_shrunk, holdout |
|---|---|---|---|---|---|---|
| 1 | 0.341; 1,070 of 3,094 (0.346) | 0.332; 1,026 of 3,094 (0.332) | 0.335; 1,056 of 3,094 (0.341) | 0.292; 141 of 491 (0.287) | 0.291; 124 of 491 (0.253) | 0.306; 127 of 491 (0.259) |
| 2 | 0.490; 1,510 of 3,094 (0.488) | 0.495; 1,533 of 3,094 (0.495) | 0.495; 1,503 of 3,094 (0.486) | 0.446; 210 of 492 (0.427) | 0.475; 213 of 492 (0.433) | 0.483; 223 of 492 (0.453) |
| 3 | 0.581; 1,814 of 3,095 (0.586) | 0.590; 1,840 of 3,095 (0.595) | 0.591; 1,844 of 3,095 (0.596) | 0.544; 283 of 491 (0.576) | 0.593; 282 of 491 (0.574) | 0.596; 278 of 491 (0.566) |
| 4 | 0.667; 2,089 of 3,094 (0.675) | 0.680; 2,084 of 3,094 (0.674) | 0.680; 2,087 of 3,094 (0.674) | 0.637; 326 of 492 (0.663) | 0.703; 328 of 492 (0.667) | 0.696; 332 of 492 (0.675) |
| 5 | 0.790; 2,506 of 3,095 (0.810) | 0.807; 2,506 of 3,095 (0.810) | 0.804; 2,499 of 3,095 (0.807) | 0.772; 390 of 492 (0.793) | 0.836; 403 of 492 (0.819) | 0.827; 390 of 492 (0.793) |

On the fit seasons all three are within a point or two in every fifth. On the holdout the
candidates forecast home wins about 3 points too often in every fifth. This goes together with
a lower home win share, though the study did not test what produces the gap: the frozen
intercepts (0.357 to 0.382 for the eight candidates) imply a home win share of about 0.59
between equal teams, the fit seasons' share was 8,989 of 15,472 (0.581), and home teams won 1,350
of 2,458 (0.549) in the holdout and 203 of 399 (0.509) so far in 2026-27. The home-record
baseline takes its home advantage from the previous season and so moves with the decline. The
candidates beat or match it on Brier anyway, but a fixed home advantage is a known weakness of
them as built here.

### Sensitivity to the possession count

Regular season, Brier. Fit seasons: a 0.2190, with estimated possessions 0.2197, as points
margin per game 0.2191; b 0.2199, 0.2204, 0.2203. Holdout: a 0.2125, 0.2127, 0.2125; b 0.2151,
0.2150, 0.2152. The margin-per-game version uses no possession count at all and differs from a
by +0.0001 (-0.0001, +0.0002) on the fit seasons and 0.0000 (-0.0004, +0.0004) on the holdout.
The known possession-count error does not move any conclusion.

### 2026-27, shown only, beside the production forecast

399 regular-season games through 2026-12-17; the ledger holds 389 `genuine` production forecasts
with a final result, all 389 matched by game id, results agreeing in 389 of 389.

| Model | Brier, 389 games | Difference from production |
|---|---|---|
| production (ledger) | 0.2293 (0.2106-0.2498) | |
| ledger's own home-record column | 0.2286 (0.2149-0.2438) | -0.0007 (-0.0155, +0.0143) |
| home_record, this study | 0.2254 (0.2114-0.2409) | -0.0039 (-0.0183, +0.0107) |
| a_shrunk | 0.2298 (0.2133-0.2477) | +0.0005 (-0.0140, +0.0152) |
| b_shrunk | 0.2330 (0.2165-0.2514) | +0.0037 (-0.0118, +0.0188) |
| c_shrunk | 0.2291 (0.2128-0.2476) | -0.0001 (-0.0142, +0.0142) |
| b | 0.2348 (0.2144-0.2560) | +0.0055 (-0.0121, +0.0229) |
| d_shrunk | 0.2536 (0.2406-0.2665) | +0.0243 (+0.0079, +0.0411) |

Every candidate but quarter 1 is no different from production, with intervals about 0.015 wide
each way; the gaps this study found between candidates are 0.001 to 0.004, so 389 games cannot
rank them against production. Two things make this comparison uneven. The production forecast
was logged at the start of each week, up to six days before the game, while these backtest
ratings use every game through the day before; that favours the backtest. And home teams have
won 50.9% so far this season, which goes against every model with a fixed home advantage,
production (2.40 points) and these candidates alike. With the game sd of 11.8 alone, 2.40 points
is `pnorm(2.40 / 11.8)` = 58% between equal teams; production's denominator also adds the two
team sds, so its real figure is lower than 58%. That lower figure was not computed here. The two
home-record rows differ: the ledger's column knew only what was known when the forecast was
logged.

Per-game forecasts: `q13_forecast_holdout_games.csv` (2,627 rows) and
`q13_forecast_2026_27_in_progress_games.csv` (399 rows).

## What could be shown

Nothing. No candidate is a proven improvement on what the site already carries, and a backtest
figure cannot go on the Four-Model Scoreboard as a forecast: only rows logged before the game
count as genuine.

Recommendations for the owner:

1. **Do not build a quarters 1-3 rating into the forecast.** It is no better than the full-game
   figure on the fit seasons and slightly worse on the holdout. #556's result is about the
   fourth quarter alone; the full game is as stable as quarters 1-3.
2. **Do not use quarter 1 alone for anything predictive.** It is worse than the home-record
   baseline everywhere.
3. **Garbage time is not worth removing for this purpose.** Unshrunk, dropping it made no
   difference on the fit seasons (0.2189 against 0.2190; -0.0001, -0.0006 to +0.0003) and was
   slightly worse on the holdout (0.2140 against 0.2125; +0.0015, +0.0005 to +0.0027). Shrunk,
   the two cannot be told apart in either check (fit -0.0003, -0.0006 to +0.0001; holdout
   +0.0005, -0.0005 to +0.0015).
4. **If a results-based comparison figure is ever wanted**, use a shrunk full-game net rating,
   with or without garbage time. By the fixed rule both beat the home-record baseline in both
   checks, by a small amount (under 2% of the Brier score). They are not equally secure. The
   plain full-game rating times `n / (n + 10)` is the simpler one, but its fit-season "better"
   is at the edge (-0.0021 to -0.0001) and touches zero when games are resampled by home
   team-season (upper end 0.0000, not below zero). The garbage-time-dropped rating, shrunk, is the one whose "better"
   holds under every resampling tried, and it cannot be told apart from the plain shrunk rating
   (recommendation 3). Where the gain sits depends on the period: on the holdout about 88% of it
   is in games where a team has played fewer than 20 (82% for the garbage-time-dropped rating);
   on the fit seasons it is about 43% (50%), so there most of it comes from later games.
5. **Production against a results-based rating cannot be judged on this season's 389 games.** To
   judge it fairly, a results-based figure would have to be logged before each game beside the
   production one (a shadow column, not shown), and it would take more than one season to
   separate differences of this size. That is a decision about the ledger, not something this
   study does.
6. **Worth its own look: the home advantage.** Home teams won 58% in the fit seasons, 54.9% in
   the two holdout seasons and 50.9% so far in 2026-27. Production's fixed 2.40 points
   corresponds to at most 58% between equal teams (58% with the game sd alone; lower once the
   team sds are added, not computed here). This study did not test whether a lower figure would improve the
   production forecast; it only saw the mismatch.

## Limits

- **Possession counting.** The event count is off by 1 to 3 possessions in a third or more of
  the fourth quarters hand-checked in #556 (33% of fit, 47% of holdout), nearly always on both
  sides together, and quarters 1-3 were never hand-checked. Net figures are less exposed than
  offence or defence levels, and the estimated-possession and margin-per-game runs give the same
  answers, but the count itself is not verified here.
- **One simple model per rating.** A single slope and a fixed home advantage; no opponent
  adjustment, no rest or travel, no injuries, nothing carried over from the previous season. A
  team starts every season at the league average. The comparison between ratings is fair; the
  level of any one of them is below what a fuller model of that rating could reach.
- **Production is not in the historical comparison.** It can only be compared on 389 games.
- **Intervals.** The bootstrap resamples games and does not refit the intercept, slope or k, so
  the intervals leave out that uncertainty; with 15,472 training games it is small.
- **Games are not independent, and the verdict intervals treat them as if they were.** The same
  team's rating error repeats across all of that team's games (team clustering), games in the
  same week share the same state of the ratings, and games within a playoff series share both
  teams. The clustered resampling in Findings, added after the holdout, checks this for the
  regular season. The "better" verdict for c_shrunk survives every blocking in both sets. The
  "better" verdict for a_shrunk survives every blocking on the holdout and four of five on the
  fit seasons; resampled by home team-season, its fit-season interval against the home-record
  baseline just reaches zero (upper end 0.0000 at four decimals, flagged as not excluding zero). So c_shrunk's verdict is robust to clustering, and
  a_shrunk's rests on a fit-season reading at the edge either way. The blocks used cover the
  home team's games only, not both teams' at once, and the postseason was not resampled this
  way.
- **Thirteen fit seasons, with gaps.** 2012-13 and 2014-15 to 2016-17 are unusable by #556's
  rule, and 2019-20 is dropped.
- **The verdict rule is a strict interval test.** "Better" here means the interval excludes
  zero in both checks, not that the gain is large. The largest real gain found is about 0.004.
- **Skill conflicts touched.** #4 (bubble season): dropped, no sensitivity run. No other listed
  conflict applies; reliability here is the plain split-half r at n per half.

## Not checked

- No play text was read in this study. The possession and garbage-time rules rest on #556's
  hand-checks, which covered fourth quarters only. Quarter 1 and quarters 1-3 possession counts
  have never been read against the play text.
- Winners for the eight fit seasons before 2018-19 (2006-07 to 2011-12, 2013-14, 2017-18) have
  no second source here; they pass the internal check that the final score equals the scoring
  plays.
- Event-type comparability across seasons was not re-run; it rests on #556 and identical file
  checksums. The 2025-26 and 2026-27 project-cache files were not compared with the copies #556
  read, and the 2026-27 file changes every day.
- The second derivation covers b and b_shrunk on the holdout regular season only. The other
  candidates, the fit seasons and the postseason share the study's code path and the unit tests.
- Whether an opponent-adjusted rating, a blend with production, or a previous-season starting
  point would change the answer.
- Whether a different home advantage would improve production (recommendation 6).
- Clustered resampling was run for the regular season only, and with one team per block: no
  resampling clusters on both teams of a game at once.
- The unrounded fit-season intervals. The fit results file holds four decimals and the holdout
  phase read the intervals back from it, so one verdict cell turns on a bound stored as 0.0000
  (see the note under the verdict table). The fit phase was not re-run at higher precision.
- No file records a hash of the rules or frozen model inside the holdout results (see
  Verification).
- `tools/q13_forecast_added_checks.R` cannot be re-run in this worktree at present: the cached
  holdout object it reads was overwritten (see Verification) and rebuilding it means running the
  holdout phase again. Its committed results predate the overwrite. Bounds closer to zero than
  four decimals are therefore given by sign only; their unrounded values are in no committed
  file.
- Production's home win share between equal teams with the team sds included.
- CI: "Quick checks" fails on this branch at the fabrication guard, which scans the study script
  and flags its three seeded random draws; "R pipeline tests" passes. The guard is being changed
  in front-office (owner decision, 2026-12-18); nothing in this branch was changed to avoid it.

## Reproduce

From the repo root, with the #556 play-by-play in `../fourth-quarter-556/cache/q4` (or
`Q13_PBP_DIR`) and the project cache in `../../cache`:

```
Q13_PHASE=rules   Rscript tools/q13_forecast_study.R
Q13_PHASE=fit     Rscript tools/q13_forecast_study.R
Q13_PHASE=holdout Rscript tools/q13_forecast_study.R   # refuses if the holdout JSON exists
Rscript tools/q13_forecast_rederive.R
Rscript tools/q13_forecast_added_checks.R
Rscript tests/test_q13_forecast.R
```

`tools/q13_forecast_added_checks.R` needs the per-game objects the fit and holdout phases cache
under `cache/q13/` and stops if the holdout object does not match the committed holdout results.

`Q13_N_BOOT=50` gives a smoke run; `Q13_DRY=1` with the holdout phase rehearses it on two fit
seasons and writes only under `cache/q13/dry`. The 2026-27 figures move with the day's cache.
