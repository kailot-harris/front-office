# Fourth-quarter team performance: is it a stable team trait? (NBA_analytics#556)

Skill: stat-study v1.2. Rules commit: `308585685654df72b91d8737752e8a8fff1665a5` (rules fixed on fit
seasons, before any holdout season was loaded). Script: `tools/fourth_quarter_study.R`
(helpers `R/fourth_quarter.R`). Research only: nothing here changes the pipeline or the site.

## Answer

A team's fourth-quarter points per possession can't be ranked as a team trait. Within a season,
how a team scores and defends in fourth quarters in one half of its games agrees only loosely
with the other half. Over all games, net points per possession correlates at r = 0.38 (r is the correlation between the two halves' team
figures: 1 means the same order both times, 0 means no relation; 95% interval
0.30 to 0.46) between the first and second halves of the season, and at r = 0.38 (0.30 to 0.46)
between odd and even games, across 390 team-seasons. Both are well under the 0.5 early-read bar.
The same teams' first three quarters, in the same games, correlate at 0.73 and 0.80, which meets
the 0.7 bar for ranking. That gap is mostly sample size, not a noisier quarter: after garbage time
is dropped a team-season has about 1,370 fourth-quarter possessions against 5,790 in the first three
quarters, and any slice that small is hard to rank. A single earlier quarter, with 1,900 to 1,950
possessions, gives 0.46 to 0.61 (an added check, below), and the first three quarters thinned to
the fourth quarter's size are predicted at 0.39 and 0.48 against the 0.38 and 0.38 seen. "Lift", a team's fourth quarter minus its own first three quarters, correlates at
0.04 and -0.01: nothing late-game-specific repeats beyond general team quality.
**Verdict: do not rank, for every cut and margin bucket** (13 cells, both checks). The two holdout
seasons (2024-25, 2025-26), scored once, give "do not rank (checks disagree)": all-games net r = 0.42
(first/second half) and 0.56 (odd/even, in the early-read band) over 60 team-seasons, and 0.66 odd/even
in 2025-26 alone; lift r = 0.08 and 0.22.

## Question

"Which teams are at their strongest in the fourth quarter?" It can be answered only if
fourth-quarter performance is a stable team trait. This study tests whether it is.

- Unit: team-season, built from fourth-quarter possessions in regular-season games.
- Population: NBA regular season, regulation time only (no overtime). The postseason is reported
  at league level only.
- Fit seasons: every completed season with usable play-by-play through 2023-24, less 2019-20
  (13 seasons, below). Holdout: 2024-25 and 2025-26, scored once. 2026-27 is in progress, shown
  but never fitted.
- An answer: a verdict per cut (leading, trailing, all games) and margin bucket. "This cannot be
  ranked" counts as an answer.
- Seed 556 (the issue number).

## Data

- **Source and loader.** ESPN play-by-play from the sportsdataverse release through
  `hoopR::load_nba_pbp()` (hoopR 3.1.0), downloaded on 2026-12-18 by
  `tools/fourth_quarter_download.R` into this checkout's gitignored `cache/q4/` only. Each season
  file is read with `load_pbp_season_cached()` (`pbp_cache_utils.R`), which is reused here; its
  fetch function refuses to download. 2025-26 and 2026-27 are read, without writing, from the
  project cache (`nba_pbp_2026.rds`, `nba_pbp_2027.rds`). The audit block of
  `fourth_quarter_study_results.json` holds the download manifest: source, package version,
  download time, rows and md5 per season.
- **How far back usable play-by-play goes:** 2006-07. The rule was fixed before any rate was
  read: a season is usable with at least 900 regular-season games and at most 2% of games
  dropped by the game checks. 2001-02 to 2005-06 fail: 6.7% to 17% of their games fail the checks,
  almost all because the running score goes down in play order. 2012-13 (435 of 1,227 games),
  2014-15 (47, 3.8%), 2015-16 (658) and 2016-17 (31, 2.5%) fail for the same reason. The
  download stopped at 2001-02 because that is the release's first season.
- **Fit seasons used:** 2006-07 to 2011-12, 2013-14, 2017-18, 2018-19, 2020-21 to 2023-24, which
  is 13 seasons, 390 team-seasons and 15,487 games. 2019-20 is dropped by rule. The without-it
  sensitivity run was not done, because it is not in the fit set at all.
- **Comparability.** Plays per game run from 443 to 476 across fit seasons. Shooting plays rise
  from 159 to 178, a real change in how the game is played. Free throws, rebounds, turnovers and
  jump balls per game are of similar size in every season (per-season counts are in
  `fourth_quarter_rules.json`, `data_checks.<season>.per_game`).
- **Dropped, fit seasons:**
  - 80 of 15,567 regular-season games fail a check (72 running-score decreases, 53 finals
    mismatches, overlapping; 1 lacking team ids; 1 without four quarters).
  - One All-Star or Rising Stars game a season is dropped (named in the JSON).
  - Overtime takes out 21,943 possessions in 896 games. Those games' regulation quarters stay.
  - Garbage time (main rule) takes out 198,287 of 733,491 fourth-quarter team possessions
    (27%).
  - Nothing is imputed.

## Method

- **Possessions.** The possession rules from `R/live_possession.R` are reused, vectorised in
  `R/fourth_quarter.R`. The tests show they give the same answer as `possession_states()` on the
  shared fixture and on 3,000 random plays.
  - A possession starts when the side with the ball changes, and an offensive rebound continues
    it.
  - A period that opens with a made shot or a turnover also counts the acting side's possession.
- **Points.** Points are taken from the running score, so they do not depend on the release's
  `score_value` field.
- **Measure.** Fourth-quarter points per possession, with garbage time dropped:
  - offence (points scored per possession),
  - defence (points allowed per possession),
  - net (offence minus defence).
- **Opponent adjustment.** Subtract the opponent's regular-season first-three-quarters points
  per possession allowed (for offence) or scored (for defence), minus the league's,
  possession-weighted over the team's games. It is built from quarters 1-3 only, so it holds none
  of the fourth-quarter outcome. Raw and adjusted are shown side by side.
- **Garbage time.** The repo had no rule, so this one was proposed. In the fourth quarter, from
  the first play where the margin before the play is at least 25 (more than 9:00 left), 20 (9:00 to
  more than 6:00) or 15 (6:00 or less), the rest of the quarter is dropped. Two other rules were
  run as checks: a wider one (20/15/10) and a narrower one (30/25/20).
- **Margin buckets.** The margin at the start of the fourth quarter, from the team's side:
  0-5, 6-10, 11-15, 16+.
  - The merge rule (fixed in advance) merges a bucket when fewer than 30 team-seasons have 3 or
    more games in each half. No bucket needed merging; the smallest is trailing 11-15 with 189.
  - Tied games appear only in "all games".
- **Stability.**
  - Owner's check: first vs second half of the team-season by date.
  - Skill's check: odd vs even games of the cell in date order.
  - Both use the plain Pearson r at full halves. A team-season needs at least 3 games per half,
    and a cell at least 30 team-seasons.
  - The 95% interval comes from 1,000 team-season bootstrap resamples.
  - The Spearman-Brown value (the expected reliability of a sample twice as large) is shown
    labelled.
  - A reliability curve is drawn at 1 to 41 games per half.
- **Verdict rule** (fixed before results). Net, raw. Rank at r ≥ 0.7, early read at 0.5 to 0.7, do
  not rank below 0.5. If the two checks disagree, the lower tier is stated with "checks disagree".
- **Variance split.** The season-centred variance between team-seasons, minus the average chance
  variance. The chance variance comes from a game bootstrap within each team-season (200
  resamples).
- **League intervals.** A game bootstrap with 1,000 resamples.

## Verification

- **Second derivation.** `tools/fourth_quarter_rederive.R` recomputes from the per-season
  team-game tables with `tapply` only. Its results match the study exactly:
  - league fourth-quarter points per possession 1.0748 (575,215 points over 535,204 possessions);
  - all-games net r 0.3805 (first/second half) and 0.3756 (odd/even);
  - first-three-quarters net r 0.7266 and 0.7986.

  As a different measure, possessions from the box-score estimate (FGA + 0.44 FTA + TOV − OREB,
  with no garbage-time drop) give a first/second-half net r of 0.23 (0.15 to 0.31). That reaches
  the same verdict.
- **Possession count against the estimate**, fit seasons: 733,491 event-counted against 701,995
  estimated fourth-quarter team possessions, which is about one more per team-quarter. The mean
  absolute difference is 1.50 per team-game. Home and away counts are equal in 7,600 games, differ
  by 1 in 7,871 and by 2 in 1.
- **Hand-check, fit seasons.** 30 fourth quarters (seed 556) were read against the play text by
  three readers who did not see the script's answers. The readers were three Claude subagents
  (not people), each reading the ESPN play text row by row. Results are in
  `fourth_quarter_handcheck_results.csv`.
  - Margin at the start of the fourth quarter: 30 of 30 correct.
  - Margin bucket: 30 of 30 correct.
  - Garbage-time start: 30 of 30 correct. One reader disagreed and was wrong: the margin was 23
    at 9:08, below the 25 needed with more than 9:00 left.
  - Possessions: 17 of 30 quarters match exactly on both sides. In 3 the script falls inside the
    reader's range (unclear). **10 of 30 (33%) are off**: 7 by one possession, 2 by two and 1 by
    three. In every one of the 10, home and away are off by the same amount in the same direction.
  - The main cause is team rebounds that ESPN labels "defensive" for the shooting team after its
    own miss, when the other side got the ball. The rule trusts the label. Missing rebound rows
    after blocks, and challenges, add a few more.
  - The rule was **not** changed after the hand-check, so this error rate stands as found.
  - Because both sides move together, net points per possession changes little. Offence and
    defence levels each carry a few-percent count error.
- **Hand-check, holdout seasons.** 30 fourth quarters from 2024-25 and 2025-26 (seed 557) were
  read the same way, after the holdout was scored. Results are in
  `fourth_quarter_handcheck_holdout_results.csv`.
  - Margin: 30 of 30 correct. Garbage-time start: 30 of 30 correct. One reader disagreed and was
    wrong: the margin was 15 before the 5:11 play, so garbage time starts there.
  - Possessions: 14 of 30 quarters match exactly. In 2 the script falls inside the reader's range
    (unclear). **14 of 30 (47%) are off**: 13 by one possession and 1 by two.
  - In these newer seasons the script is almost always one higher than the reader, on both sides
    in 11 quarters and on one side in 3. The rule was not changed.
- **Tests.** `tests/test_fourth_quarter.R` makes 15 checks (states against `possession_states()`,
  possession starts, clock, garbage flag, buckets). All pass.

## Data quality

Per season, in `fourth_quarter_rules.json` (`data_checks`) and, for 2024-25 to 2026-27, in
`fourth_quarter_holdout_results.json`:
- No missing game ids, dates, periods, scores or clocks in fit seasons.
- No duplicate `(game_id, game_play_number)` rows.
- Action plays without a team: 2,244 to 2,338 a season in 2006-07 to 2013-14, 60 to 129 in
  2017-18 to 2022-23, and 1,221 in 2023-24. These are mostly team rebounds and team fouls, and a
  game with fewer than 90% of its action plays on a side is dropped (1 game).
- **Release defect:** made free throws carry `score_value` 0 in 2012-13 to 2018-19 (about 44,000
  to 47,000 a season). The study takes points from the running score instead, and the finals
  check counts made free throws as 1.
- Holdout: 5 games dropped in each of 2024-25 and 2025-26 (the All-Star weekend games and one or
  two score-order failures, named in the JSON). 2026-27 (through 2026-12-17, 399 games): none
  dropped.

## Findings

**League level, fit seasons** (points per possession, game bootstrap 95% interval; same games'
first three quarters beside):

| Cut | Bucket | Team-games | Q4 possessions | Q4 ppp | Q1-3 same games |
|---|---|---|---|---|---|
| All | 0-5 | 10,358 | 233,562 | 1.083 (1.078-1.087) | 1.078 |
| All | 6-10 | 7,724 | 160,089 | 1.081 (1.075-1.087) | 1.077 |
| All | 11-15 | 5,586 | 93,310 | 1.068 (1.061-1.076) | 1.080 |
| All | 16+ | 7,276 | 48,243 | 1.029 (1.019-1.039) | 1.086 |
| Leading | 0-5 | 4,678 | 105,367 | 1.079 (1.072-1.086) | 1.098 |
| Leading | 6-10 | 3,862 | 79,965 | 1.066 (1.059-1.075) | 1.132 |
| Leading | 11-15 | 2,793 | 46,498 | 1.060 (1.051-1.071) | 1.169 |
| Leading | 16+ | 3,638 | 23,829 | 1.051 (1.038-1.066) | 1.239 |
| Trailing | 0-5 | 4,678 | 105,380 | 1.087 (1.080-1.093) | 1.057 |
| Trailing | 6-10 | 3,862 | 80,124 | 1.095 (1.087-1.104) | 1.022 |
| Trailing | 11-15 | 2,793 | 46,812 | 1.076 (1.065-1.088) | 0.992 |
| Trailing | 16+ | 3,638 | 24,414 | 1.007 (0.990-1.023) | 0.934 |

Leading teams score less per possession in the fourth quarter than in the first three, and
trailing teams score more. That is the margin closing, as expected from how the buckets are
chosen. The same pattern shows in the holdout seasons, at a higher league level (1.118 overall).

**Stability, net points per possession (raw), fit seasons**, r with team-season count:

| Cut | Bucket | First vs second half | Odd vs even | Verdict |
|---|---|---|---|---|
| All | all games | 0.38 (390) | 0.38 (390) | do not rank |
| All | 0-5 | 0.23 (390) | 0.22 (390) | do not rank |
| All | 6-10 | 0.18 (388) | 0.25 (390) | do not rank |
| All | 11-15 | 0.10 (379) | 0.18 (390) | do not rank |
| All | 16+ | 0.01 (385) | 0.05 (390) | do not rank |
| Leading | 0-5 | 0.08 (338) | 0.16 (374) | do not rank |
| Leading | 6-10 | 0.22 (287) | 0.26 (344) | do not rank |
| Leading | 11-15 | 0.00 (202) | 0.03 (255) | do not rank |
| Leading | 16+ | 0.02 (228) | -0.07 (277) | do not rank |
| Trailing | 0-5 | 0.08 (356) | 0.05 (382) | do not rank |
| Trailing | 6-10 | 0.14 (291) | 0.20 (344) | do not rank |
| Trailing | 11-15 | 0.12 (189) | 0.14 (250) | do not rank |
| Trailing | 16+ | -0.15 (229) | -0.08 (280) | do not rank |

- **Offence and defence.** All games: offence 0.45 and 0.47, defence 0.39 and 0.43 (raw, pooled
  across seasons, which inflates them; season-centred figures are in the added checks below). Every
  bucket's offence and defence r is at most 0.28, so no tier changes.
- **Opponent-adjusted.** All-games net 0.39 and 0.40. Adjusting barely moves anything, which
  means schedule is not what hides a trait.
- **First three quarters, same games.** All-games net 0.73 (0.68 to 0.76) and 0.80 (0.76 to 0.83),
  with Spearman-Brown 0.84 and 0.89. Within buckets: 0.03 to 0.73.
- **Lift (Q4 net minus Q1-3 net).** 0.04 (-0.06 to 0.15) and -0.01 (-0.11 to 0.09).
- **The two checks agree** in every fit cell. The first/second-half check also picks up trades
  and injuries, but here it is not lower than odd/even overall (0.38 against 0.38), and it is
  lower in 9 of 12 buckets, by 0.01 to 0.08.
- **Reliability curve**, all games net. At 30 games per half (390 team-seasons) r = 0.31
  (first/second half) and 0.32 (odd/even). At 41 games per half (178 team-seasons) it is 0.46 and
  0.39. No curve reaches 0.5 inside a season.
- **Garbage-time sensitivity.** All-games net r is 0.35 and 0.33 under the wider rule, and 0.31
  and 0.33 under the narrower rule. No cell reaches 0.5 under any rule, and no conclusion changes.
- **Variance split.** Would more data help? For all-games net, 60% of the season-centred differences
  between team-seasons is real and 40% is chance (79 games a team-season on average).
  - At that share, a full season's figure has a reliability of about 0.6.
  - Reaching 0.7 would take roughly 1.6 seasons of games, and rosters change in that time.
  - Within buckets the real share is 0 to 43%. For 16+ leads and deficits it is zero, so more data
    would not help there.
**Added after the results (orchestrator review; changes no rule or verdict).** Script
`tools/fourth_quarter_added_checks.R`, output `fourth_quarter_added_checks.json`, fit seasons
only, same rules, 1000 team-season resamples, seed 556. The holdout was not re-scored.

| Slice (390 team-seasons) | Possessions per team-season | Net r, first vs second half | Net r, odd vs even |
|---|---|---|---|
| Q1 alone | 1,952 | 0.58 (0.51-0.65) | 0.61 (0.55-0.67) |
| Q2 alone | 1,933 | 0.48 (0.41-0.55) | 0.51 (0.44-0.57) |
| Q3 alone | 1,908 | 0.46 (0.39-0.53) | 0.45 (0.38-0.52) |
| Q4, garbage time dropped (the study's figure) | 1,372 | 0.38 (0.29-0.46) | 0.38 (0.29-0.45) |
| Q4, every possession | 1,881 | 0.16 (0.06-0.25) | 0.14 (0.03-0.23) |
| Q1-3 | 5,792 | 0.73 (0.68-0.77) | 0.80 (0.76-0.84) |

- **Like for like.** The fourth quarter keeps 0.237 of the first three quarters' possessions.
  Spearman-Brown (the standard formula for how reliability changes with sample size), applied
  downward to the Q1-3 r, predicts 0.39 and 0.48 at that size; observed is 0.38 and 0.38. Q2 and
  Q3 alone, with about 40% more possessions, land at 0.45 to 0.51. So a fourth quarter is roughly
  as repeatable as an earlier slice of similar size, a little below on the odd/even check. Q1 is
  the most repeatable quarter, plausibly because starters play most of it (not tested).
- **Garbage time matters.** Keeping every fourth-quarter possession drops r to 0.16 and 0.14:
  lopsided endings mostly add chance, which is why the rule drops them.
- **Season-centred offence and defence (Q4, garbage dropped).** Raw r pools 13 seasons, so
  offence and defence share each season's league scoring level. Subtracting each season's team
  mean: offence 0.37 (0.28-0.46) and 0.37 (0.28-0.45), defence 0.27 (0.18-0.36) and 0.33
  (0.25-0.41), against raw 0.45/0.47 and 0.39/0.43. Net is unaffected by design (0.38 and 0.39
  centred). The verdict rests on net, so nothing changes; the raw offence and defence figures above
  overstate their stability somewhat.
- **Postseason.** 1,078 games, 35,601 fourth-quarter possessions, league 1.088 points per
  possession. A team plays too few postseason games for a split-half check, so it is too few to
  judge.

**Holdout seasons, scored once** (`fourth_quarter_holdout_results.json`; no rule changed):

| | 2024-25 + 2025-26 pooled (60) | 2024-25 (30) | 2025-26 (30) |
|---|---|---|---|
| All-games net, first vs second half | 0.42 (0.22-0.59) | 0.44 | 0.41 |
| All-games net, odd vs even | 0.56 (0.35-0.71) | 0.47 | 0.66 |
| Q1-3 net, first vs second / odd vs even | 0.71 / 0.83 | 0.75 / 0.85 | 0.70 / 0.84 |
| Lift, first vs second / odd vs even | 0.08 / 0.22 | 0.26 / 0.14 | -0.08 / 0.35 |

- **All games.** In the pooled holdout and in 2025-26, the odd/even check reaches the early-read
  band while the first/second-half check does not. Under the fixed rule that is "do not rank
  (checks disagree)". The fit seasons' 390 team-seasons put this r at 0.38 (0.30 to 0.46). The
  holdout's wide intervals, with 60 or 30 units, overlap it.
- **The 6-10 bucket**, pooled, also splits (0.30 and 0.51).
- **Leading 11-15**, pooled, is "too few to judge (checks disagree)": only 29 team-seasons
  have 3 or more such games in each date half (30 needed); odd/even has 40 units at r = -0.03.
- **Every other pooled cell** is below 0.4.
- **Single holdout seasons** have 30 or fewer team-seasons per leading or trailing cell, so those
  cells are too few to judge.
- **2026-27 in progress** (through 2026-12-17, 798 team-games) is listed in
  `fourth_quarter_2026_27_in_progress.csv`, for display only and never fitted.

Tables: `fourth_quarter_team_seasons.csv` (fit team-seasons by cut and bucket, with game-bootstrap
intervals on net), `fourth_quarter_holdout_team_seasons.csv`,
`fourth_quarter_garbage_by_team.csv`.

## What could be shown

Nothing as a ranking or leader board: the verdict is do not rank in every cut and bucket. If the
owner wants anything on the site, recommendations for the owner:
1. A league-level note, current season only: points per possession in fourth quarters by margin
   at the start of the quarter, with counts. This describes the league, not a team trait.
2. A team's current-season fourth-quarter figures could appear only as plain counts beside its
   first-three-quarters figures, labelled as not a stable measure of the team. A greyed early
   read is not supported, because the fit check is below 0.5.

## Limits

- **Possession counting.** It misreads some team rebounds. 33% of fit and 47% of holdout
  hand-checked quarters are off by 1 to 3 possessions, almost always on both sides together. A better rule would decide possession from
  the next play when a "defensive" team rebound follows the same team's miss. That change would
  need a fresh seeded hand-check (see Not checked).
- **Gaps in the fit seasons.** Seven seasons between 2001-02 and 2016-17 are unusable in this
  release because of play order. The fit set therefore jumps from 2013-14 to 2017-18.
- **Garbage time.** The rule uses margin and clock only; the data does not give lineups, so
  "starters resting" cannot be used. It removes 27% of fourth-quarter possessions. The wider and
  narrower rules do not change the verdicts.
- **Stability checks.** The first/second-half check mixes trait stability with roster change; the
  odd/even check does not. Here they agree in the fit seasons.
- **Opponent adjustment.** It uses the opponent's full-season first-three-quarters figures, which
  include games played after the game in question.
- **Holdout size.** Holdout single seasons give 30 units, the minimum, so their intervals are wide.
- **Conflicts with skill v1.2** (`references/conflicts.md`) are not resolved here:
  - bars on the plain r rather than the Spearman-Brown value (#1);
  - pooled completed seasons (#2);
  - 2019-20 dropped (#4).

  Under a Spearman-Brown reading the all-games fit net (0.55) would be an early read; the plain-r
  rule used here gives do not rank.

## Not checked

- **Holdout possession errors.** Why the script counts one more possession than the readers in
  the holdout seasons was not traced. Unrecorded end-of-quarter possessions, or how readers
  treated free-throw trips, are likely places to look.
- **A corrected possession rule** was not built or checked. The reported error rate belongs to the
  rule as committed.
- **Team rebound labels** were never compared with an outside source, such as NBA.com
  play-by-play.
- **2019-20** with and without: not run, because it is not in the fit set.
- **No independent box-score check.** Points come from ESPN running scores, checked only against
  ESPN's own scoring plays.
- **Team-season all-games net** (the headline unit) is not written as its own CSV row. The
  per-cut-and-bucket rows and the JSON correlations are.
- **The 2026-27 figures** were not checked against the schedule beyond the game checks.

## Reproduce

From the repo root of a worktree:
1. `Rscript tools/fourth_quarter_download.R` (writes `cache/q4/` only).
2. Then, in order:
   - `Q4_PHASE=rules Rscript tools/fourth_quarter_study.R`
   - `Q4_PHASE=fit Rscript tools/fourth_quarter_study.R`
   - `Q4_PHASE=holdout Rscript tools/fourth_quarter_study.R`

   The holdout phase refuses to run twice.
3. `Rscript tools/fourth_quarter_rederive.R` checks the headline numbers; `Rscript tools/fourth_quarter_added_checks.R` runs the checks added after review.
4. `Q4_N_BOOT=50` makes a smoke run, and `Q4_SHARED_CACHE` points at the project cache.
