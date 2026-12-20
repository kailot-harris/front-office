# Added checks for NBA_analytics#569: rules fixed before running (2026-12-19)

Written and committed before `tools/absence_forecast_added_checks.R` was run. It is run once. These checks are added
after review of PR #573; they re-score nothing (the frozen model, the fit and holdout results and the rules file stay
byte-identical) and they do not change any verdict. They use the saved per-game forecasts in
`cache/absence/fit_objects.rds` (leave-one-season-out fit forecasts) and `cache/absence/holdout_objects.rds` (holdout
forecasts from the frozen model), regular season only, as the study's verdicts do.

## 1. Team-season block bootstrap

- **Why:** a long absence runs across many weeks, so a calendar week is not clearly the independent unit. A team-season
  holds a team's absences together.
- **Both teams of a game.** A game belongs to two team-seasons (home and away). Resampling the home team-season only
  would group each team's home games and leave its away games scattered, and a team's strength would then sit inside
  one block on one side only (the caution from #576). So the block is a **two-way team-season bootstrap** (the
  "pigeonhole" bootstrap of Owen, 2007): each resample draws the team-seasons of that set with replacement; team-season
  t gets a count c_t; a game's weight is c_home x c_away; the statistic is the weighted mean of the per-game Brier
  difference. A game whose two teams were both drawn twice counts four times; a game with either team undrawn counts 0.
- **Resamples:** 2,000, `set.seed(569)` before each comparison; 95% percentile interval.
- **Comparisons:** `miss` minus `ref`, `value` minus `ref`, `value` minus `miss`; holdout (60 team-seasons) and fit
  leave-one-season-out (13 seasons x about 30 teams).
- **How it enters the verdict:** it does not change the frozen verdicts. It is reported beside them as "agrees" when its
  interval is on the same side of 0 as the verdict says (both ends below 0 for "better"; containing 0 for "no
  different"), and "does not agree" otherwise. A disagreement is reported, not resolved.

## 2. Per-season results

- For each of the 13 fit seasons (leave-one-season-out forecasts) and each of the 2 holdout seasons: games,
  `miss` minus `ref` Brier difference, with a week-block interval (2,000 resamples, seed 569 per season; about 25
  weeks a season, stated beside each) and the share of team-games with an absent regular.
- Shown as description only, no per-season verdict. The question it answers: does the gain hold in seasons before
  2020-21, when absences were rarer, as well as after?

## 3. Other added items

- md5 of the injury history and box-score cache files the study read, recorded in the output JSON.
- The stricter-version count (53 of 84 listed `Out` before tip-off) recounted from the study's own injury file
  (`data/history/injury_history.csv` in this worktree, the file the holdout read), because the 2026-12-18 review check
  read the primary checkout's copy, a different file by now.
- `GARBAGE_MAIN` now reads #560's `QF_GARBAGE_RULE`: the script checks `identical(QF_GARBAGE_RULE, c(25, 20, 15))`.

Output: `docs/research/absence_forecast_added_checks.json`.
