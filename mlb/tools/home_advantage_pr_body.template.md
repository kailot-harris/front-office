Implements kailot-harris/MLB-Analytics#307. Builds on kailot-harris/MLB-Analytics#228 (SB-8d). Companion to kailot-harris/NBA_analytics#561.

> **Fabrication guard:** CI "Quick checks" passes. The one finding, the seeded `sample.int(...)` in the split-half bootstrap of `tools/home_advantage_study.R`, is covered by the reviewed allow-list entries that came in with kailot-harris/front-office#503. No entry was added from this PR. The season sets and grids are named constants in `tools/home_advantage_helpers.R`, with a test of their values.

Research only: nothing here changes the pipeline, the forecast or the site. Every study figure below is rendered from `docs/research/home_advantage_study_results.json` and `_checks.json` by `tools/home_advantage_render.R --pr-body`, and `--check --pr-body <file>` fails on any mismatch. CI checks the write-up this way (in the testthat file) but not this body, which CI has no copy of. The body was checked locally against the live PR text.

## Answer

- **The current home term cannot be told from right.**
  - Production's term ({{ J$part1$hfa_elo_points }} Elo points, plus the {{ num(J$part1$travel_points) }}-point road travel term) implies {{ pct(J$part1$p0_with_travel) }} home wins between equal teams.
  - Home teams won {{ share_line(J$fit$pooled) }} in the fit seasons, by series {{ ci(J$fit$pooled$ci_series) }} ({{ blk('fit') }}).
  - In the holdout seasons 2024-2026 they won {{ share_line(J$holdout$pooled) }}, by series {{ ci(J$holdout$pooled$ci_series) }} ({{ blk('holdout') }}).
  - Smallest gap the holdout could show: {{ halfw(J$holdout$pooled, 'share') }}.
  - The 20 was chosen after SB-8c and SB-8d scored seasons through 2026, so the holdout is not blind for production's figure (C0).
- **Trend:** {{ sgn(J$holdout$trend_all$slope_pts_per_season) }} points per season, {{ cipts(J$holdout$trend_all$ci_series) }} by series; it {{ told(J$holdout$trend_all$ci_series) }}.
  - It still allows a fall of up to about {{ trend_fall(J$holdout$trend_all, 'ci_series') }} points over 2012-2026 by series ({{ trend_fall(J$holdout$trend_all, 'ci_team_season') }} by home team-season).
  - Runner-rule break: {{ told(J$holdout$break_runner_rule$ci_series) }}. Pitch-clock break: {{ told(J$holdout$break_pitch_clock$ci_series) }}.
  - Season-to-season variation is no more than chance (chi-square p = {{ num(J$holdout$dispersion_all$p_value) }}).
- **Not a team trait:** split-half r at most {{ num(J$holdout$reliability_all$max_r) }} (negative; cause not found, see the write-up). Verdict **{{ J$holdout$reliability_all$verdict }}**.
- **Out of sample** ({{ n(J$part4$games) }} holdout games):
  - A refitted share (C1) {{ J$part4$C1$verdict }}, last season's share (C2) {{ J$part4$C2$verdict }}, a running figure (C3) {{ J$part4$C3$verdict }} from production.
  - C1 differs from C0 by only {{ c1_c0_pts() }} points of share, so that test had almost no power.
  - C2's Brier vs C0 is {{ sgn(J$part4$C2$diff_brier_x1e4) }} x1e-4, {{ cipts(J$part4$C2$ci_series_x1e4) }} by series.
  - Quoted from SB-8d, not re-run: with the full forecast, a fixed 20 against a season prior or an in-season update could not be told apart.

## What

- **Rules first:** `docs/research/home_advantage_study_rules.md`, committed before any score and unchanged since. Commits in order: rules (527bcc2), fit stage (5652d63), holdout stage plus write-up ({{ K$results_commit }}).
- **Study:** `tools/home_advantage_study.R` (stages `fit` and `holdout`), with helpers in `tools/home_advantage_helpers.R`.
  - The holdout stage stops unless it reproduces the committed fit section exactly.
  - Scored once: there is one holdout commit and the log of one run, kept outside the repo. The repo alone cannot prove there was no earlier run.
  - After review, the season sets and grids moved to named constants, and the tuning games go through `ha_tune_input()`, which stops on any holdout season (tested on synthetic data). That the study script calls it is checked only by a text search of the script; the C3 start value and half-life are not covered by a test. The fit stage re-run on the new code wrote a results file and CSV byte-identical to 5652d63's (asserted from a run outside the repo; not committed evidence). The holdout stage was not re-run.
- **Data:** `tools/home_advantage_fetch_schedules.R` made one schedule request per season to {{ K$fetch$host }} for 2012-2023 and 2025 ({{ K$fetch$files }} files, {{ num(K$fetch$total_mb, 1) }} MB, git-ignored cache), as the owner approved on 2026-12-18.
  - The fetch ran {{ K$fetch$first_utc }} to {{ K$fetch$last_utc }}, before the rules commit, with the script as committed in {{ K$fetch_script_commit_run }}. It was changed later ({{ K$fetch_script_commit_now }}, atomic writes) and that version has not run. Up to 3 attempts per season were allowed.
  - 2024 and 2026 came from the cached ingest files. No boxscores, Retrosheet or register.
- **Checks:**
  - `tools/home_advantage_verify.R` re-derives the counts and blocks from the per-game table, rebuilt from the cache. It stops with the rebuild command if the table is missing, and stops if it differs from the holdout stage's table (MD5 {{ K$games_csv_md5 }}, line endings ignored).
  - It compares 2026 results with production's forecast ledger. That ledger is a backtest built from the same cached 2026 schedule, so the check is not independent and covers the home-won flag only: {{ n(K$ledger$results_agree) }} of {{ n(K$ledger$matched) }} agree.
  - Of those, {{ n(K$ledger$matched_away_from_park) }} are away-from-park games, which part 5 leaves out ({{ n(J$part5$rows) }} rows). The other {{ n(K$ledger$rows_not_study_games) }} ledger rows are postseason games, by type and status in the cached schedule: {{ ledger_extra() }}. The Scheduled ones have a result in the ledger but not in the cache; where it came from was not checked.
- **Outputs:**
  - `docs/research/home_advantage_study.md`
  - `docs/research/home_advantage_study_results.json`
  - `docs/research/home_advantage_study_checks.json`
  - The per-game table is not committed (owner, 2026-12-19). `HA307_STAGE=games Rscript --vanilla tools/home_advantage_study.R` rebuilds it into the git-ignored `cache/home_advantage/`; the exact old path `docs/research/home_advantage_study_games.csv` is in `.gitignore`, and a test fails if either path is tracked or not ignored.
- **Tests:** `tests/testthat/test-home-advantage-study.R`, including the holdout-blind tuning tests (helper behaviour; call site by text search only), the constants' values, and a hand-edited figure failing the check.

## Checks

- `npm run prepush` in `web/`, 2026-12-19 23:13-23:16 local, on 00d8fe6 (only this body template changed after it): all passed (test:fast; R parse; chart-script authenticity; R offline-import check; R tests 4,728 passed, 0 failed, 6 skipped).
- Counts only: the tracked-file test failed on the previous outputs (5 failures: game id and per-game fields in the results and checks files, 145 dated rows in the write-up) and passes now. `tools/home_advantage_counts_only.R` changed only the results file's ties block (the rest parses identical). A fit-stage run wrote to the ignored cache and left the committed results untouched; its fit section equalled the committed one.
- Per-game table: `HA307_STAGE=games` rebuilt it byte-identical to the holdout stage's table (`cmp`); with the table missing, `verify.R` stops and names the rebuild command; the tracked-or-not-ignored test failed before the change and passes after it.
- Scored-once stop: `HA307_STAGE=holdout Rscript --vanilla tools/home_advantage_study.R` on the committed results stopped with "refusing to score the holdout again" before any scoring; the results file was unchanged.
- `Rscript --vanilla tools/home_advantage_verify.R`: {{ K$season_rows_compared }} season rows, {{ K$season_mismatches }} mismatches; pooled fit and holdout counts match: {{ yes_no(K$pooled_match) }}.
- `Rscript --vanilla tools/home_advantage_render.R --check --pr-body <this body>`: passes locally.
- Detectable sizes now use the widest of the three blocks, with the unit stated at each call. The renderer stops on any "+/-X points" above 10 (`ha_implausible_sizes()`, tested); run on the a23e91f write-up it flags both wrong break widths (108.0 and 184.9).
- Pitch-clock break by game: the file's interval is reproduced exactly with seed 332 and 1,000 resamples; 20,000 resamples give {{ cipts(K$pitch_clock_by_game_precision$ci_game_20000_seed_332) }} (resampling error, same verdict).
- Data-quality table: {{ uncounted_total() }} regular-season rows the table did not count are now counted and named (earlier listings of games played later, plus a few extra listings of games never played).
- Fit stage re-run on the changed code: results JSON and CSV byte-identical to commit 5652d63 by `cmp` (asserted; the log is not committed).
- **Not checked:**
  - no hand-check against an outside record (all checks are automated);
  - the cached 2024 schedule was not compared with a fresh 2024 fetch;
  - SB-8d's figures are quoted, not re-run. Part 4 with the full forecast can be re-run once kailot-harris/MLB-Analytics#308 (historical data store) exists;
  - the fabrication guard was not run locally; see the note at the top;
  - the holdout stage was not re-run on the current code. The holdout figures come from {{ K$results_commit }}; the later code (named constants, tuning guard, scored-once stop) was checked by a fit-stage re-run only. The holdout stage now refuses to run over committed holdout results;
  - why the first-n-against-rest r is negative was not tested;
  - the MLB Stats API's terms are not quoted. The per-game table is kept out of the repo (owner, 2026-12-19).

## Worth knowing

- Line 14 of the frozen rules file uses a betting-style word for home advantage. The rules are frozen, so it is left as it is; the write-up and this body do not use it.
- The fit-stage relocated-team rule used 2012-2023; the holdout stage used 2012-2026.

## Merge danger

**Door:** two-way. New files (scripts, tests and `docs/research` outputs) plus one line added to `.gitignore`. Nothing else existing is changed.
**History:** the per-game CSV was committed in 5652d63 and 4dc4d48 and removed later on this branch. It stays in the branch's history (no rewrite, no force-push). `tools/merge_when_green.sh` squash-merges, so only the final tree reaches `main`, and the removed CSV stays out of `main`'s history.
**Blast radius:**
- Scheduled runs: none. No pipeline entrypoint sources these scripts.
- Published data and site: none. Nothing is written under `web/public/data`.
- CI: the new testthat file runs in the R test job. Its write-up check uses the committed outputs only, not the cache.

## Recommendations for the owner

1. Keep `MLB_ELO_HOME_FIELD_ADVANTAGE` at 20 (`config.R` line 257; travel term line 258) as the no-change default. The holdout share's widest interval fits home terms of {{ elo_range(J$holdout$pooled) }} Elo points; sizes outside that can be told apart.
2. Do not add a season-updated or running home figure.
3. Do not rank or z-score team home advantage.
4. Treat the distance-free road travel term ({{ num(J$part1$travel_points) }} points) as part of the home term in docs; do not remove it alone.
5. Log pre-game forecasts from 2027 so production can be scored out of sample.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
