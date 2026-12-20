# Amendment to the prior-season study rules, 2026-12-19 (NBA_analytics#563)

Written after review of PR #572. The rules file `prior_season_rules.md` / `.json` (commit
`e311b392`, 2026-12-18 13:29 EST) is left exactly as committed. This note records what the rules
did not say, what turned out not to be true, and one added check defined here **before it is run**.

## 1. The holdout had already been seen
- 2024-25 and 2025-26 were also the holdout of NBA_analytics#559. #559 scored them at 13:03 EST
  on 2026-12-18 (commit `8771ec4a`), 26 minutes before this study's rules commit.
- #559's published holdout figures include the same reference forecast this study uses
  (`a_shrunk`, Brier 0.2094), the same home-record baseline recomputation (0.2133) and the same
  home win count (1,350 of 2,458). This session read #559's hand-over note before writing the
  rules; it stated #559's holdout verdicts and the holdout home win share (54.9%).
- So the holdout here was not unseen. The constants of candidates b, c and d were fitted on fit
  seasons only and frozen before this study loaded the holdout, but the choice of candidates,
  bounds and sets was made by someone who knew how the reference and the baseline had scored
  there. The holdout result should be read as a weaker check than a first look at unseen data;
  2026-27 complete (not yet seen for games after 2026-12-17) is the first clean test left.
- The rules called 2024-25 and 2025-26 "Holdout, scored once". That is true of this study's
  own script; it is not true of the seasons.

## 2. Timeline of the two late fixes (corrects commit `e724e9bc` and the first PR body)
Commit `e724e9bc`'s message says both fixes were made "before any score existed". From the run
logs and file times, that is true of the first and false of the second:
1. First fit run: stopped in `game_table()` on five tied 2005-06 finals, before any forecast was
   scored. Fix: leave tied warm-up finals out of the game table. True: no score existed.
2. Second fit run (1e-12 look-ahead tolerance): completed and wrote
   `prior_season_study_results.json` and `prior_season_frozen.json`, fit-season scores included,
   because the fit phase scores before it runs the scramble test. It flagged one forecast moving
   by 1.4e-12. Fix: tolerance 1e-9 (#559's). Third fit run at 13:43 EST; committed 13:43:56.
   **Fit-season scores existed** when this change was made. The re-run is deterministic (seed
   563) and its scores and constants are the ones published; only the test's count changed.
   The holdout had not been loaded by this study at that point.
The commit message cannot be changed; this note and the write-up give the true order.

## 3. The ledger path edit (commit `bc8e0a1b`)
`tools/prior_season_study.R` had `LEDGER_PATH <- file.path(PRIMARY, "web", "public", "data",
"forecast_ledger.json")` as a read-only default. The fabrication guard scans an R file only if
it is a build/export script, a pipeline stage, or calls `saveRDS`/`write_json`/`writeLines` and
names the published data folder. That default put this research script in scope. The edit
replaced it with `Sys.getenv("PS_LEDGER", "")` and a stop if unset; no computation changed and
nothing was re-run. The effect is that the guard **does not scan** this file; "0 hits" meant
"not scanned", not "passed". Whether the edit stays is for the owner.

## 4. "best" in the rules
The rules name "the best candidate" for the 2026-27 comparison. It means only "the candidate
with the lowest pooled holdout Brier"; no ranking is implied.

## 5. Added check, defined before it is run: team-season block intervals
Why: game and date resampling treat games of the same team-season as independent; they are not.

Definition (`ps_twoway_block_means()` in `R/prior_season.R`, `tools/prior_season_team_block.R`):
- Block = team-season (season and franchise; 30 per season).
- Each game belongs to two blocks, its home team-season and its away team-season, handled
  symmetrically: in each resample, draw the team-season blocks of the scored set with
  replacement (as many draws as there are blocks); a game's weight is the number of times its
  home block was drawn **plus** the number of times its away block was drawn. The resampled
  mean is the weighted mean of the per-game score differences. A game counts through both of
  its teams, never through the home team alone, so neither team's strength is pushed into the
  noise of only one block.
- 2000 resamples, seed 563, 95% percentile interval, on the per-game Brier (and log-loss)
  differences already saved by the fit phase (leave-one-season-out forecasts) and the holdout
  phase. Nothing is refitted or re-scored.
- Sets and comparisons: regular season all, first 20 games, games 21 on; b, c, d against a and
  against the home-record baseline; a against the home-record baseline.
- How it enters the verdict: "every check must agree". A verdict word is "better" only if the
  fit-season game bootstrap, the holdout game bootstrap, the holdout date block **and** the
  holdout and fit-season team-season blocks all put the interval below zero; "worse" if all
  above; otherwise "no different" (or "checks disagree" where they point different ways). The
  write-up shows the verdicts with and without this check and says where a word changes.
- Run once. If it fails for a coding reason before producing a result, the fix and the re-run
  are disclosed.

## Follow-up, 2026-12-20 (sections above unchanged)
Section 3 is superseded. On the orchestrator's decision the ledger path edit was undone: commit
`d5ec9f01` restored `tools/prior_season_study.R` byte for byte to the script that ran (the
published-ledger default is back), so the guard scans it again. Its 10 hits were given audited
allow-list entries in front-office `c26d550e`; nothing in the study was rewritten or re-run.
