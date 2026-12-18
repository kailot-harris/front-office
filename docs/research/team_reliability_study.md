# NFL Team Measures Split-Half Reliability Study

Skill: stat-study v1.2
Issue: kailot-harris/front-office#479 (seed: `479`)
Script: `tools/team_reliability_study.R`
Source commit: `d117933e4944500979aac2dca9ec496d682c97ed`
Results: `docs/research/team_reliability_study_results.json`

## 1. Frame

- **Question:** Within an NFL regular season (16–17 games, at most 8 games per half), which published team measures stabilize enough to rank (`r >= 0.7`), which are early reads (`0.5 <= r < 0.7`), and which stay below `0.5` (`do not rank`)?
- **Unit of analysis:** team-season.
- **Population:** NFL regular seasons (`season_type == "REG"`) from 2016 through 2025 (`nflreadr::load_pbp`). Current 2026 season is held out.
- **Answer criteria:** First grid point `n` in `2..8` games per half where plain split-half Pearson `r >= 0.7` (`rank`) or `>= 0.5` (`early_read`), requiring at least 30 team-seasons per grid point.

## 2. Data

- **Source & loader:** `nflreadr::load_pbp(2016:2025)` filtered to `season_type == "REG"` and `play_type %in% c("pass", "run")` with non-missing `epa`.
- **Sample:** 5,278 team-game rows across 10 seasons (320 team-seasons).

## 3. Summary & Reliability Results

Games within each team-season are ordered by `(week, game_id)` and split odd (half A) vs even (half B). Uncertainty is a 1,000-resample block bootstrap over team-seasons (`set.seed(479)`).

| Stat | Verdict | Min Games (Rank, `r >= 0.7`) | Min Games (Early Read, `r >= 0.5`) | `r` at 4/half [95% CI] | `r` at 8/half [95% CI] | Spearman-Brown at 8 |
| --- | --- | --- | --- | --- | --- | --- |
| `off_epa_per_play` | early_read | NA | 5 | 0.4576 [0.3674, 0.5436] | 0.6076 [0.5413, 0.6683] | 0.7559 |
| `def_epa_per_play` | do_not_rank | NA | NA | 0.2365 [0.1143, 0.3522] | 0.3675 [0.2715, 0.4626] | 0.5375 |
| `net_epa_per_play` | early_read | NA | 7 | 0.3550 [0.2550, 0.4517] | 0.5387 [0.4678, 0.6064] | 0.7002 |
| `off_success_rate` | early_read | NA | 5 | 0.4666 [0.3797, 0.5500] | 0.6293 [0.5601, 0.6954] | 0.7725 |
| `def_success_rate` | do_not_rank | NA | NA | 0.3456 [0.2462, 0.4338] | 0.4101 [0.3222, 0.4936] | 0.5817 |
| `points_for` | early_read | NA | 6 | 0.4139 [0.3196, 0.4909] | 0.5739 [0.5077, 0.6362] | 0.7293 |
| `points_against` | do_not_rank | NA | NA | 0.2289 [0.1157, 0.3337] | 0.3522 [0.2432, 0.4435] | 0.5209 |
| `point_diff` | early_read | NA | 7 | 0.3435 [0.2442, 0.4361] | 0.5494 [0.4794, 0.6165] | 0.7092 |

## 4. Application to Published NFL Team Files

No single-season NFL team measure crosses the `r >= 0.7` plain split-half bar within an 8-game half (16–17 game season). Per `docs/zscore-convention.md` and gate 7 (`standard_scores_check.mjs`), every `<key>_percentile_league` and `<key>_z_league` field is published as `null`:
- `standings_projections.json`: `off_epa_roll`, `def_epa_roll`, and `net_epa_roll` are the 4-game rolling values (`games_in_sample = 4`, matching `team_epa_profiles.json`), so all three are `hidden` (`r@4 = 0.4576`, `0.2365`, `0.3550`). Season-to-date scoring (`games_played = 13`): `points_for` (`0.5739`) and `point_diff` (`0.5494`) are `early_read`, and `points_against` (`0.3522`) is `hidden`.
- `team_epa_profiles.json` (`games_in_sample = 4`): `off_epa_per_play`, `def_epa_per_play`, `net_epa_per_play`, `off_success_rate`, and `def_success_rate` are `hidden` at 4 games (none reaches `r >= 0.5` at 4 games per half).

## 5. Verification (Hand-check & Second Derivation)

- **Second derivation (rest-of-season correlation):** `tools/team_reliability_study.R` correlates the first `n` games of each team-season against all remaining games (`rest_of_season_r`). At `n = 8`, `off_epa_per_play` `rest_of_season_r = 0.5780`, `def_epa_per_play = 0.3567`, `net_epa_per_play = 0.5165`, `off_success_rate = 0.5867`, `def_success_rate = 0.4115`, `points_for = 0.4974`, `points_against = 0.2729`, and `point_diff = 0.5002`.
- **Published-file hand-check:** Verified in `standings_projections.json` and `team_epa_profiles.json` that every team row carries `<key>_percentile_league: null` and `<key>_z_league: null` and that `off_epa_roll` (`standings_projections.json`) and `off_epa_per_play` (`team_epa_profiles.json`) both report `status: "hidden"` and `split_half_agreement: 0.4576`.

## 6. Limits

- Only regular-season games are studied; postseason is excluded.
- An NFL regular season has 16–17 games (at most 8 games per half), which caps the split-half grid at `n = 8`.

## 7. Not Checked

- `off_cpoe`, situational (early-down / money-down / red-zone) EPA, and explosive rates were not separately tested; only the headline offensive, defensive, net, and scoring measures were tested.
- Production `next build` and Playwright E2E were not run (`npm run prepush` covers TypeScript, ESLint, vitest, R parse/tests, and contract gates).
