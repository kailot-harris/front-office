# Does a rest, schedule and travel term improve the NFL forecast? Rules fixed before any fit (NFL_analytics#484)

Skill: stat-study v1.3. Seed: 484. Base: `origin/main` at `0c09918f`.
Research only: nothing here changes the forecast, the pipeline or the site.
The commit that adds this note is the point after which every change is a dated amendment.
At this commit nothing has been fitted and no rest or travel term has been scored in this study.

## Question
If the forecast knew how much rest each team had, when the game is played and how far each team
travelled, would its win probabilities have been closer to what happened, in seasons it had not seen?

- **Unit:** one completed NFL game. **Outcome:** home win (1) or loss (0). Ties are left out of every
  score (owner decision, #460) and counted.
- **Main population:** regular-season games of 2009 to 2025 that production's own walk-forward harness
  scores. 2004 to 2008 only train weights. 2003 is left out of training because its ridge half is a fallback.
- **Postseason:** scored apart, never pooled. **2026 to date:** held out, scored once, at the end.
- **Known gap in that population:** the harness drops every game of the clubs coded STL, SD and OAK
  (before their moves), because the team-metrics cache uses LA, LAC and LV. That is 854 games in
  2003-2019. The main result keeps production's population; a check adds those games back with codes
  mapped. Their quarterback adjustment is not in any local file, so it is set to 0 there.

## Baselines
1. **Production today (the reference).** `0.5 x ridge + 0.5 x Elo`, each with the backup-quarterback
   adjustment of 1.6 points, then `pnorm(margin / 12.60)`; Elo K 28. Harness name `prod_ridge_elo_2model`.
2. **Production plus the old hand-set term** (`fatigue_drag_pts` in `fatigue_engine.R`), at full strength
   and at the half strength tested in #110.

Production is not blind to the test seasons: sigma (2003-2025), Elo K (2003-2025) and the quarterback
adjustment (2003-2025) were chosen on them. Both arms share those constants.

## Candidates (fixed list)
Every candidate is `production margin + adjustment`, then the same `pnorm(margin / 12.60)`. For test
season s the weights are fitted to the leftover margin (actual minus production) of regular-season games
in 2004 to s-1 only. A free constant is fitted with them but **not applied**, and each input is centred
on its training mean, so no candidate can win by re-setting the home term.
Differences are home minus away.

| Part | Inputs |
|---|---|
| rest | rest days (gap to the previous game, capped at 14; difference 0 if either team has no previous game), short week (5 days or fewer), off a bye (12 or more) |
| schedule | Thursday, Monday, both teams on a short week, season opener (either team) |
| travel, home base | thousands of miles from the team's own stadium to the site; time zones east; time zones west |
| travel, previous site | the same three, measured from the site of the team's previous game |
| neutral | listed as a neutral site |

- **Primary candidate, `rest_schedule_travel`:** rest + schedule + travel from home base, fitted by ridge
  regression. The penalty is the one with the lowest error when each training season is left out in turn.
- **Secondary:** `rest`, `schedule`, `travel_home`, `travel_prev`, `neutral` (each alone, least squares);
  `rest_schedule_travel_prev`; `rest_schedule_travel` plus neutral; `old_term_full`; `old_term_half`;
  `constant_only` (applies the free constant alone, to show what re-setting the home term would do).
- At a neutral site travel is set to 0 for both teams, since the stadium file has no coordinates for those
  sites. After a neutral-site game, the previous site falls back to home base. Both are counted.
- Travel follows the franchise through a move. Altitude is only in the old term and is not a new input.

## Scores
Mean paired difference, candidate minus production, in **Brier (primary)** and log loss (probabilities
clamped at 1e-6). Below zero favours the candidate. Calibration by tenth of forecast and calibration
slope beside them. Accuracy is secondary.

**Primary comparison:** `rest_schedule_travel` against production, Brier, main population.

## Smallest difference that matters: 0.0002 Brier
When a forecast moves toward the truth, Brier falls by about the square of the move. A fall of 0.0002 is a
typical move of about 1.4 percentage points per game; less than that a reader could not see. It is about half
of the 0.00044 gained by the November change of sigma.
A rough sum made before any fit: over some 4,200 games the 95% interval may be about 0.0003 to 0.0006
either side, so a gain near the threshold could go undetected. The detectable size will be reported.

## Intervals, blocks and checks
95% percentile block bootstrap, 2,000 resamples, seed 484, paired.
- **Blocks:** season-week; home-team-season; season (17 blocks, "optimistic").
- **Checks:** all test seasons; without 2020; without 2022; each test season left out in turn; with the relocated
  clubs' games added; without neutral-site games.

## Verdict
- **Adopt:** the primary comparison is "better" under the skill's section 11 (every block and check excludes zero,
  and the near end is beyond 0.0002 in each), log loss excludes zero on the same side in every block, and
  the calibration slope is no further from 1 than production's by more than 0.02.
- **Early read:** the primary Brier interval excludes zero in every block and check, but any other
  "adopt" condition fails.
- **Do not adopt:** anything else.
- A secondary candidate cannot be adopted from this study. If one looks better while the primary does not, it is
  an early read at most, and the number of candidates tried is stated beside it.
- 2026 cannot turn "do not adopt" into "adopt". If its point difference is on the worse side, an "adopt"
  drops to "early read".

## Elo K
K was tuned with the old term present. It is refitted without the term, by the same optimiser, two ways: on 2003-2025
as production did, and on seasons before each test season. The primary comparison is repeated with each.
K is not a candidate for adoption here.

## Holdout: 2026
Weights are fitted on 2004-2025 and frozen in a committed file. Then completed regular-season games in the listed
schedules file (226 at this commit, through 2026-12-24) are scored once behind the skill's receipt and marker.
The quarterback adjustment is the one in the prediction log: 0 in weeks 1 to 9 and all but one game of week
10, where the log has no flag. Results of 2026 games were visible to this session: see known scores.

## Reproducing production first
The quarterback starter table comes from a download, which this study may not make. The harness's own per-game file holds
two older candidates that differ only by the quarterback adjustment, so each game's adjustment is recovered as
`12.60 x (qnorm(p with) - qnorm(p without))`. It came out as exactly -1.6, 0 or +1.6 in all 5,548 games.
Ridge and Elo are recomputed with the repo's functions.
**Pass:** the same 5,548 games, and Brier and log loss each within 0.0001 of the harness file's figures.
Anything else stops the study.

## Rehearsal
Synthetic games only. No dry run on real games prints or writes a candidate's score.

## Scores already known before this commit
See `known_scores` in the JSON. In short: production's harness and sigma scores, #110's scores with and without
the old term (with: worse by about 0.0002 Brier at half strength and sigma 14.60), and 2026 scores for both.
The session also saw a bye-week figure from the momentum study (about +0.64 points per game, -0.01 to +1.31) and
the logged forecast and result of two week-10 games of 2026.

## Amendment 1 (2026-12-25, 21:02 local)
Clarifications written with the code, for points the rules left open. Seen by then: production's own reproduced scores
(`nfl_rest_schedule_baseline.json`) and counts from the schedule. No rest or travel term had been fitted or scored. Threshold, candidates,
blocks, checks and verdict rules are unchanged.

- The main population is 4,023 games, not "some 4,200".
- Ties stay in the training rows (a margin of 0 is a real margin); they are left out of every score.
- `without_2020`, `without_2022`, `without_neutral` and each left-out season change which games are **scored**; the
  weights are the same walk-forward weights.
- `with_relocated_clubs` rebuilds both forecasts from start to finish with STL, SD and OAK mapped to LA, LAC and LV, so ridge, Elo and
  the weights also train on the added games.
- Ridge regression is solved directly on inputs in standard-deviation units. Penalties tried: 10^-4 to 10^3 in quarter powers, and
  "infinite" (no adjustment at all). A tie goes to the larger penalty.
- For a club's season opener the "previous site" is its own stadium.
- The site of a game is the home club's present stadium in `fatigue_engine.R` (Oakland, San Diego and St. Louis before the moves). Old stadiums in the
  same city, and games moved without being listed as neutral, are not corrected; they are counted.
- An interval end touches zero when it rounds to 0 at five decimals.
- Hand-check groups: 2004-2008, 2009-2025 and 2026, 30 games each.

## Amendment 2 (2026-12-25, 21:03 local)
A correction of fact, found by the per-season data checks. Seen by then: production's own scores and schedule counts; no rest or
travel term had been fitted or scored. The harness drops **684** games of STL, SD and OAK in 2003-2019 (670 regular season; 396
of them in 2009-2019), not 854. The count by club and season is in `nfl_rest_schedule_dropped_games.csv`. 684 is also 6,232
completed games less the 5,548 the harness scores. No rule changes.

## Amendment 3 (2026-12-27)
Record keeping, after every result had been seen. `nfl_rest_schedule_rules.json` gains one key, `rules_commit`, naming the commit that first
held these rules. The render script used to look it up in git history, which a squash merge replaces. No rule changes, and nothing was
fitted or scored again.
