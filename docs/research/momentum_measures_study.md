# MLB Team Momentum Beyond Team Strength

- **Issue:** `kailot-harris/MLB-Analytics#156`
- **Skill:** stat-study v1.3
- **Source commit:** `49d76ffa608babf4259c21801df5c448fe72c62c`
- **Run date:** 2026-12-24

## Answer
**cannot be told apart (checks disagree).** Recent team momentum does not reliably predict the next ten games beyond pregame Elo and season-to-date run differential.

## Question
Does an MLB team's recent momentum predict how it plays over its next ten games beyond team strength alone?

## Data
- **Fit (2015-2025):** Retrosheet regular-season `gameinfo.csv` (with three-year Elo burn-in).
- **Holdout (2026):** Schedule/Elo-derived series (`mlb_elo_history.rds`, deduplicated). Boxscore-only series are excluded as `mlb_boxscores_2026.rds` is incomplete.
- **Notice:** The information used here was obtained free of charge from and is copyrighted by Retrosheet. Interested parties may contact Retrosheet at "www.retrosheet.org".

## Method
Sixty-seven causal features (six series × eleven measures plus rolling Pythagorean) were screened via leave-one-season-out on `win10_beyond_elo` and co-primary `rd10_beyond_elo`, with Benjamini-Hochberg FDR, block bootstraps over `team_season` and `series` (2000 resamples), and 200 out-of-sample LOSO team-season block permutations.

## Verification
Rendered from `docs/research/momentum_measures_study_results.json` via `tools/momentum_measures_render.R --check` with zero unapproved literals and zero null keys. Look-ahead and mutation tests pass in `tests/testthat/test-momentum-measures-lookahead.R`.

## Data quality
- **2012–2025 Retrosheet:** Regular-season completed games loaded from `gameinfo.csv` (2012–2014 Elo burn-in; 2015–2025 fit). Ties (`PIT201609290`) scored half-win in both Elo and `win10_beyond_elo`. Shortened 2020 season and 2020–2021 seven-inning doubleheaders are included and tested in the without-2020 sensitivity check. Neutral/shared parks are counted at the listed home team.
- **2026 Holdout:** Duplicate `game_pk` (`824912`) deduplicated before Elo calculation; cancelled game (`823490`, BAL/NYY 161 games) excluded from `mlb_elo_history.rds`. All 30 canonical franchises carry over Elo from 2025 to 2026.

## Findings
- **Fit (2015-2025, 44112 team-games):** 0 of 67 features passed FDR. Top feature `elo__impulse` changed `win10_beyond_elo` RMSE from 0.15021 to 0.15001 (diff +0.00020, MSE diff +0.000059, 95% team-season CI [-0.000009, +0.000118] across 330 blocks; series CI [+0.000017, +0.000102] across 14308 blocks; permutation p = 0.005). Co-primary `rd10_beyond_elo` RMSE diff: +0.00157 (MSE diff +0.004439, CI [-0.000706, +0.009989] across 330 blocks).
- **Holdout (2026, 4288 team-games, owner-approved rerun):** `win10_beyond_elo` RMSE diff +0.00091 (MSE diff +0.000270, CI [+0.000050, +0.000468] across 30 blocks; series CI [+0.000155, +0.000388] across 1400 blocks). Co-primary `rd10_beyond_elo` RMSE diff: +0.00173 (MSE diff +0.004699, CI [-0.020377, +0.025505]).
- **Sensitivity:** Without shortened-season check: +0.00021 (300 blocks). Leave-each-season-out range: [+0.00014, +0.00027]. Rolling Pythagorean: -0.00001. `rd5_beyond_elo`: +0.00152.

## What could be shown
Minimum detectable MSE difference (widest 95% CI half-width across fit and holdout block choices) is 0.000209.

## Limits
- **Holdout seen once:** The 2026 holdout was scored once on the prior rules commit and re-run with owner approval after fixing the holdout Elo path.

## Not checked
- `docs/research/momentum_measures_handcheck.csv` rows were sampled by `automated_script` (`verdict = unverified_by_human`) and not yet spot-checked by a human.

## Reproduce
Run `Rscript tools/momentum_measures_study.R --holdout` and `Rscript tools/momentum_measures_render.R --check`.
