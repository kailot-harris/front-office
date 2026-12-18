# WNBA Team Ratings Split-Half Reliability Study

Skill: stat-study v1.2
Issue: kailot-harris/front-office#479 (seed: `479`)
Script: `tools/team_reliability_study.R`
Source commit: `b08a7e9096255f88833ddfdc12f17bb7fa90c520`
Results: `docs/research/team_reliability_study_results.json`

## 1. Frame

- **Question:** At how many games played does a WNBA team's offensive rating (`ortg`), defensive rating (`drtg`), net rating (`net`), and pace (`pace`) stabilize enough to rank against other teams (`r >= 0.7`) or show as an early read (`0.5 <= r < 0.7`)?
- **Unit of analysis:** team-season.
- **Population:** WNBA regular seasons (`season_type == 2`) from 2019 through 2025 (`wehoop::load_wnba_team_box`), dropping 2020 ("wubble" season) in the main run and including it in a sensitivity run. All-Star/exhibition teams (< 15 games in a season) are excluded.
- **Answer criteria:** First grid point `n` per half where plain split-half Pearson `r >= 0.7` (`rank`) or `>= 0.5` (`early_read`), requiring at least 30 team-seasons per grid point. Minimum shown on the site is `n` games played (owner decision 2026-12-09).

## 2. Data

- **Source & loader:** `wehoop::load_wnba_team_box(c(2019, 2021:2025))`.
- **Main run:** 6 seasons (2019, 2021–2025), 2,766 team-game rows, 73 team-seasons, 0 duplicate `(game_id, team)` rows dropped.
- **Sensitivity run (with 2020):** 7 seasons, 85 team-seasons.

## 3. Summary & Reliability Curves

Games within each team-season are ordered by `(game_date, game_id)` and split odd (half A) vs even (half B). Uncertainty is a 1,000-resample block bootstrap over team-seasons (`set.seed(479)`).

| Stat | Verdict | Min Games (Rank, `r >= 0.7`) | Min Games (Early Read, `r >= 0.5`) | `r` at 15/half [95% CI] | Spearman-Brown at 15 | Max `r` |
| --- | --- | --- | --- | --- | --- | --- |
| `ortg` | rank | 20 | 12 | 0.6002 [0.4101, 0.7447] | 0.7501 | 0.7096 |
| `drtg` | early_read | NA | 6 | 0.5971 [0.4672, 0.7230] | 0.7478 | 0.6524 |
| `net` | rank | 15 | 4 | 0.7215 [0.5985, 0.8146] | 0.8383 | 0.7990 |
| `pace` | early_read | NA | 6 | 0.5654 [0.3713, 0.6971] | 0.7224 | 0.5726 |

Sensitivity with 2020 included: `ortg` min_rank = 20 (`r@15 = 0.6002`), `drtg` early_read (`r@15 = 0.5971`), `net` min_rank = 15 (`r@15 = 0.7215`), `pace` early_read (`r@15 = 0.5654`).

## 4. Application to `playoff_series_matchups.json`

`playoff_series_matchups.json` publishes `regularNetRtg` across 15 WNBA teams. Because `regularNetRtg` in `playoff_series_matchups.json` is a linear rescale of projected wins rather than observed box-score net rating per 100 possessions, it is left unranked (`status: "hidden"`, `peer_groups.league: 0`, `regularNetRtgPercentileLeague: null`, `regularNetRtgZLeague: null`) per the owner's "leave them unranked" decision on #479, rather than attaching the observed `net` reliability curve (`r@15 = 0.7215`). `playoffNetRtg` (`regularNetRtg + top3TalentBump`) is also left unranked.

## 5. Verification (Hand-check & Second Derivation)

- **Second derivation (rest-of-season correlation):** `tools/team_reliability_study.R` correlates the first `n` games of each team-season against all remaining games (`rest_of_season_r`). At `n = 15`, `ortg` `rest_of_season_r = 0.6754`, `drtg = 0.6404`, `net = 0.7307`, and `pace = 0.4850`.
- **Published-file hand-check (`playoff_series_matchups.json`):** Across all 15 teams, `regularNetRtg` has `status: "hidden"`, `peer_groups.league = 0`, `regularNetRtgPercentileLeague: null`, and `regularNetRtgZLeague: null`; `playoffNetRtg` carries no `standard_scores` fields.

## 6. Limits

- Only regular-season games are studied; postseason is excluded.
- Team possessions are estimated from box-score totals (`FGA - OREB + TOV + 0.44 * FTA`, averaged across both teams).

## 7. Not Checked

- Observed team box-score `ortg`/`drtg`/`net` are not currently published in a standalone WNBA team file, so no observed team ratings file was added (per #479: no new metrics).
- Production `next build` and Playwright E2E were not run (`npm run prepush` covers TypeScript, ESLint, vitest, R parse/tests, and contract gates).
