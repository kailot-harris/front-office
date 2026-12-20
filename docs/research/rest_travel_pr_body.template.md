research: rest and travel in NBA results, and the size of production's travel-and-rest term (kailot-harris/NBA_analytics#570)

Implements kailot-harris/NBA_analytics#570. Builds on kailot-harris/NBA_analytics#559 (PR kailot-harris/NBA_analytics#560, merged to `main` as `57c49838`). This PR targets `main`; no file of kailot-harris/NBA_analytics#560 is edited. Sibling study kailot-harris/NBA_analytics#561 covers home advantage.

**Since head `99c2212f`:** `tools/rest_travel_study.R` passes `QF_GARBAGE_RULE` (the same values, 25/20/15, now named in `R/q13_forecast.R`) instead of a typed copy; the answer line on long eastward trips gives its game count from the JSON; this body's base and merge lines say #560 is merged; `origin/main` merged in. No result file changed. **Earlier (heads `89de29c2`, `99c2212f`):** #560's final head and `origin/main` merged in, no conflicts. **Round before (head `0400e1d7`):** text only, no number or conclusion changed: the write-up says which holdout guard was in force and what `holdout_gate()` does not require, puts the refactor re-run caveat in the write-up, describes the number-word check as it is, and fully qualifies references; a control for the quoted-constant rule was added to the render test. **Round before (head `8c57e58d`):** the holdout sentence now renders the count and names of constants outside their interval from the JSON; number words and production constants are rendered too; detectable sizes are stated; a cache-free render test runs in the suite; the holdout gate also requires the frozen and fit files tracked and unchanged and cannot be bypassed with `RT_OUT`; the look-ahead test goes through the frozen JSON; cache writes are atomic. No holdout re-run; holdout files byte-identical.

## What
- **Production's term written down** in `docs/research/rest_travel_rules.md`: `fatigue_travel_engine.R::calculate_travel_fatigue()` per side, `S = visitor drag - home drag`, added beside the home term in `tools/project_week_predictions.R` (0 at a neutral site).
- **Helpers** `R/rest_travel.R` and tests `tests/test_rest_travel.R`.
- **Study** `tools/rest_travel_study.R` (phases rules / fit / holdout; seed 570). Commits in order: rules `c20d60f1`, frozen model and fit results `27130777`, holdout and first write-up `1052b5c9`, review rounds `8c57e58d` and this head.
- **Changed after the holdout, in review rounds:** `tools/rest_travel_study.R` was refactored (`build_tables()`, `fit_core()`, `write_frozen()` / `read_frozen()` / `holdout_forecasts()`, `holdout_gate()`, an `RT_PHASE=lib` mode for tests, atomic cache writes); `docs/research/rest_travel_study.md` was rewritten and is now rendered from `docs/research/rest_travel_study.template.md` by `tools/rest_travel_render.R`.
- **Added after review, deciding nothing:** `tools/rest_travel_added_checks.R` (writes `docs/research/rest_travel_added_checks.json`), tests `tests/test_rest_travel_lookahead.R` and `tests/test_rest_travel_render.R`, and this body's template `docs/research/rest_travel_pr_body.template.md`.

## Answer, short (every figure below is rendered from a JSON key)
- Production's term **cannot be told from the right size**: the home margin moved {{S:term_size.lambda|d2}} points per point of the term (95% {{S:term_size.lambda_game.1|d2}} to {{S:term_size.lambda_game.2|d2}} by game, {{S:term_size.lambda_date.1|d2}} to {{S:term_size.lambda_date.2|d2}} by date block; {{S:games.regular|i}} games, fit seasons); holdout {{H:term_size_holdout.lambda|d2}} ({{H:term_size_holdout.lambda_game.1|d2}} to {{H:term_size_holdout.lambda_game.2|d2}}; {{H:games.holdout_regular|i}} games). Any size in those intervals fits the data.
- The **back-to-back** part is the clearest: refitted {{S:term_size.components[component=d_b2b].fitted_points|d2}} points ({{S:term_size.components[component=d_b2b].game_lo|d2}} to {{S:term_size.components[component=d_b2b].game_hi|d2}}) against production's {{R:prod_constants.b2b|d2}}. Distance and time zones cannot be told from zero on the fit seasons (per 1,000 miles {{S:term_size.components[component=d_k_miles].game_lo|s2}} to {{S:term_size.components[component=d_k_miles].game_hi|s2}}, per zone east {{S:term_size.components[component=d_tz_east].game_lo|s2}} to {{S:term_size.components[component=d_tz_east].game_hi|s2}}, per zone west {{S:term_size.components[component=d_tz_west].game_lo|s2}} to {{S:term_size.components[component=d_tz_west].game_hi|s2}} points). On the holdout {{A:derived.holdout_components_outside.count|i}} constants fall outside their interval ({{A:derived.holdout_components_outside.names|w}}).
- As a forecast term it adds little: Brier {{S:loso.diffs[set=fit_loso_regular_all&model=prod_own].brier_diff|d4}} on fit seasons (interval below 0), {{H:holdout.diffs[set=holdout_regular_all&model=prod_own].brier_diff|d4}} on the holdout (interval includes 0). Verdict for rest, both and all four production versions: **no different (checks disagree)**; travel alone: **no different**.
- Back-to-backs were {{S:schedule_load[season=2007].b2b_team_games/S:schedule_load[season=2007].team_games|p0}}% of team-games in 2006-07 ({{S:schedule_load[season=2007].b2b_team_games|i}} of {{S:schedule_load[season=2007].team_games|i}}) and {{H:schedule_load[season=2027].b2b_team_games/H:schedule_load[season=2027].team_games|p0}}% so far in 2026-27 ({{H:schedule_load[season=2027].b2b_team_games|i}} of {{H:schedule_load[season=2027].team_games|i}}); the visitor back-to-back gap cannot be told apart across eras, whose date-block intervals are {{A:derived.era_gap_width_min|d1}} to {{A:derived.era_gap_width_max|d1}} points wide.

## Recommendations for the owner
1. Keep production's travel-and-rest term for now; its size cannot be told from right, though the intervals are wide.
2. Do not retune its parts on this evidence.
3. Do not expect measurable accuracy from it.
4. If kept, place NBA Cup and international games at their real venue, handle daylight saving (Phoenix) and arenas that moved.
5. Trace the {{S:production_log_2027.differ|i}} of {{S:production_log_2027.matched|i}} 2026-27 games where the logged term differs from this reproduction.

## Checks
CHECKS_PLACEHOLDER

## Merge danger
**Door:** two-way. Research files only. Within this PR the review rounds rewrote `docs/research/rest_travel_study.md` and refactored `tools/rest_travel_study.R`; no file outside this study is edited or deleted, and a revert removes it all.
**Blast radius:** none for the pipeline or site: no scheduled script, published JSON or web page sources these files (`docs/` is gitignored; files added with `git add -f`). The new render and look-ahead tests run in CI's R test job. Depends on kailot-harris/NBA_analytics#560 (reuses `R/q13_forecast.R`), merged to `main` as `57c49838`; this PR targets `main`.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
