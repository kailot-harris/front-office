# NBA Team Ratings Split-Half Reliability Study

Skill: stat-study v1.2
Issue: kailot-harris/front-office#479 (seed: `479`)
Script: `tools/team_reliability_study.R`
Source commit: `c31360d0718ab615f72ddfdc58b57241ca0f5a86`
Results: `docs/research/team_reliability_study_results.json`

## 1. Frame

- **Question:** At how many games played does an NBA team's offensive rating (`ortg`), defensive rating (`drtg`), net rating (`net`), and pace (`pace`) stabilize enough to rank against other teams (`r >= 0.7`) or show as an early read (`0.5 <= r < 0.7`)?
- **Unit of analysis:** team-season.
- **Population:** NBA regular seasons (`season_type == 2`) from 2018-19 through 2025-26 (`hoopR::load_nba_team_box`), dropping 2019-20 (hiatus and Orlando bubble) in the main run and including it in a sensitivity run. Current 2026-27 season is held out.
- **Answer criteria:** First grid point `n` per half where plain split-half Pearson `r >= 0.7` (`rank`) or `>= 0.5` (`early_read`), requiring at least 30 team-seasons per grid point. Minimum shown on the site is `n` games played (owner decision 2026-12-09).

## 2. Data

- **Source & loader:** `hoopR::load_nba_team_box(2019:2026)`, normalized with `normalise_team_box()` and `build_team_game_panel()` from `build_momentum_dataset.R`.
- **Main run:** 7 seasons (2018-19, 2020-21 through 2025-26), 16,934 team-game rows, 222 team-seasons, 0 duplicate `(game_id, team)` rows dropped.
- **Sensitivity run (with 2019-20):** 8 seasons, 254 team-seasons.

## 3. Summary & Reliability Curves

Games within each team-season are ordered by `(game_date, game_id)` and split odd (half A) vs even (half B). Uncertainty is a 1,000-resample block bootstrap over team-seasons (`set.seed(479)`). Spearman-Brown (`2r / (1 + r)`) is reported alongside plain `r`, and a rest-of-season correlation (first `n` games vs remaining games) serves as a second derivation.

| Stat | Verdict | Min Games (Rank, `r >= 0.7`) | Min Games (Early Read, `r >= 0.5`) | `r` at 18 games [95% CI] | Spearman-Brown at 18 | Max `r` (40/half) |
| --- | --- | --- | --- | --- | --- | --- |
| `ortg` | rank | 18 | 8 | 0.7104 [0.6301, 0.7720] | 0.8307 | 0.8211 |
| `drtg` | rank | 30 | 15 | 0.6282 [0.5403, 0.7039] | 0.7717 | 0.7828 |
| `net` | rank | 25 | 10 | 0.6567 [0.5657, 0.7316] | 0.7928 | 0.8411 |
| `pace` | rank | 15 | 6 | 0.7656 [0.7071, 0.8108] | 0.8672 | 0.8723 |

Sensitivity with 2019-20 included: `ortg` min_rank = 18 (`r@18 = 0.7117`), `drtg` min_rank = 25 (`r@18 = 0.6537`), `net` min_rank = 25 (`r@18 = 0.6537`), `pace` min_rank = 12 (`r@18 = 0.7668`).

## 4. Application to `momentum_board.json`

`momentum_board.json` publishes team `ratings.ortg.value`, `ratings.drtg.value`, and `ratings.net.value` at windows 5, 10, and 18 (`games_in_window` <= 18).
- `ratings.ortg`: crosses 0.7 at 18 games -> **ranked** on the 18-game board (`sample_minimum = 18`, `split_half_agreement = 0.7104`); `null` on the 5- and 10-game boards.
- `ratings.drtg`: crosses 0.7 at 30 games (0.6282 at 18 games) -> **early_read** on the momentum board (`sample_minimum = 30`, `split_half_agreement = 0.6282`); `percentile_league` and `z_league` are `null`.
- `ratings.net`: crosses 0.7 at 25 games (0.6567 at 18 games) -> **early_read** on the momentum board (`sample_minimum = 25`, `split_half_agreement = 0.6567`); `percentile_league` and `z_league` are `null`.
- `pace` is not published on `momentum_board.json`, so no new metric is added (per #479).

## 5. Verification (Hand-check & Second Derivation)

- **Second derivation (rest-of-season correlation):** `tools/team_reliability_study.R` correlates the first `n` games of each team-season against all remaining games (`rest_of_season_r`). At `n = 18`, `ortg` rest-of-season `r = 0.6411`, `drtg` `r = 0.6207`, `net` `r = 0.6970`, and `pace` `r = 0.6971`.
- **Published-file hand-check (`momentum_board.json`, 18-game board):** For `BOS` (`ratings.ortg.value = 112.63`), 20 of 30 teams sit below `112.63` and 1 equals it, giving mid-rank percentile `100 * (20 + 0.5 * 1) / 30 = 68.3`, matching the published `ratings.ortg.percentile_league = 68.3` (`z_league = 0.34`).

## 6. Limits

- Only regular-season games are studied; postseason is not included.
- Team-level possessions are estimated from box-score totals (`FGA - OREB + TOV + 0.44 * FTA`, averaged across both teams) rather than play-by-play possession counts.
- `ratings.*.season` (full season-to-date) shares the nested object with `.value` and is not separately scored here.

## 7. Not Checked

- Opponent-adjusted form (`opponent_adjusted_form.value`), model residual (`model_residual.value`), and team clutch net rating were not separately run through the split-half study.
- Production `next build` and Playwright E2E were not run (`npm run prepush` covers TypeScript, ESLint, vitest, R parse/tests, and contract gates).
