# MLB Team Measures Split-Half Reliability Study

Skill: stat-study v1.2
Issue: kailot-harris/front-office#479 (seed: `479`)
Script: `tools/team_reliability_study.R`
Source commit: `84657fc58aa249a6f0e15b8c92062f63d36b3b9c`
Results: `docs/research/team_reliability_study_results.json`

## 1. Frame

- **Question:** At how many games played does an MLB team's run differential (`run_differential`), Pythagorean win % (`pythag_win_pct`), win % (`win_pct`), and Pythagorean luck wins (`luck_wins`) stabilize enough to rank against other teams (`r >= 0.7`) or show as an early read (`0.5 <= r < 0.7`)?
- **Unit of analysis:** team-season.
- **Population:** MLB regular seasons (`game_type == "R"`) from 2017 through 2026 (`baseballr::mlb_schedule`), dropping 2020 (60-game season) in the main run and including it in a sensitivity run.
- **Answer criteria:** First grid point `n` per half (`10..80`) where plain split-half Pearson `r >= 0.7` (`rank`) or `>= 0.5` (`early_read`), requiring at least 30 team-seasons per grid point.

## 2. Data

- **Source & loader:** `baseballr::mlb_schedule(season = s, level_ids = 1)`.
- **Main run:** 9 seasons (2017–2019, 2021–2026), 43,734 team-game rows, 270 team-seasons.
- **Sensitivity run (with 2020):** 10 seasons, 300 team-seasons.

## 3. Summary & Reliability Results

Games within each team-season are ordered by `(game_date, game_id)` and split odd (half A) vs even (half B). Uncertainty is a 1,000-resample block bootstrap over team-seasons (`set.seed(479)`).

| Stat | Verdict | Min Games (Rank, `r >= 0.7`) | Min Games (Early Read, `r >= 0.5`) | `r` at 80/half [95% CI] | Spearman-Brown at 80 | Rest-of-Season `r` at 80 |
| --- | --- | --- | --- | --- | --- | --- |
| `run_differential` | early_read | NA | 30 | 0.6827 [0.6202, 0.7308] | 0.8114 | 0.5942 |
| `pythag_win_pct` | early_read | NA | 30 | 0.6799 [0.6218, 0.7335] | 0.8095 | 0.5896 |
| `win_pct` | early_read | NA | 60 | 0.5998 [0.5264, 0.6643] | 0.7499 | 0.5705 |
| `luck_wins` | do_not_rank | NA | NA | 0.0350 [-0.0867, 0.1524] | 0.0677 | 0.0879 |

Sensitivity with 2020 included: `run_differential` min_early = 30 (`r@80 = 0.6827`), `pythag_win_pct` min_early = 40 (`r@80 = 0.6799`), `win_pct` min_early = 60 (`r@80 = 0.5998`), `luck_wins` do_not_rank (`r@80 = 0.0350`).

## 4. Application to `projections_season_teams.json`

- **Projected / model team measures** (`team_rgs`, `team_woba_pooled`, `team_xfip_pooled`): all three are left unranked (`status: "hidden"`, `peer_groups.league: 0`, `null` percentiles/z-scores) per the owner's "leave them unranked" decision on #479.
- **Observed team measures** (`run_differential`, `luck_wins`): neither reaches plain split-half `r >= 0.7` within 80 games per half (`run_differential` reaches `0.6827`, `early_read`; `luck_wins` is `0.0350`, `hidden`), so their `*_percentile_league` and `*_z_league` fields are `null`.

## 5. Verification (Hand-check & Second Derivation)

- **Second derivation (rest-of-season correlation):** `tools/team_reliability_study.R` correlates the first `n` games of each team-season against all remaining games (`rest_of_season_r`). At `n = 80`, `run_differential` `rest_of_season_r = 0.5942`, `pythag_win_pct = 0.5896`, `win_pct = 0.5705`, and `luck_wins = 0.0879`.
- **Published-file hand-check (`projections_season_teams.json`):** Verified `team_rgs`, `team_woba_pooled`, and `team_xfip_pooled` have `status: "hidden"` and `null` scores, `run_differential` has `status: "early_read"` (`null`), and `luck_wins` has `status: "hidden"` (`null`).

## 6. Limits

- Only regular-season games are studied; postseason is excluded.
- `run_differential` at 80 games per half (`0.6827`, Spearman-Brown `0.8114`) sits just below the `0.7` plain split-half bar.

## 7. Not Checked

- Team-level bullpen fatigue (`bullpen_fatigue`) and `net_talent_score` were not separately run through the split-half study.
- Production `next build` and Playwright E2E were not run (`npm run prepush` covers TypeScript, ESLint, vitest, R parse/tests, and contract gates).
