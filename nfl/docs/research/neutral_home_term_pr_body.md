Implements kailot-harris/NFL_analytics#498 and fixes the skipped games of kailot-harris/NFL_analytics#488. The harness re-run is still open on kailot-harris/NFL_analytics#488, so this PR should not close it.

## What
- **No home term at a neutral site**, in both halves of the forecast, live and backtest: `team_ratings_engine.R`, `tools/ridge_massey_model.R`, `tools/elo_model.R`, `tools/forecast_engine.R`. Elo also leaves it out when it updates ratings after a past neutral game. A normal home game keeps the same rule.
- **Which games are neutral:** for the forecast, one function, `neutral_site_flags()` in `config.R`. The schedule says so, or the game is a Super Bowl, or it is on a sourced list of 20 older games labelled as home games but played elsewhere.
- **Skipped games** (own commit `5736d0c9`): `tools/backtest_common.R` maps OAK, SD and STL to today's codes. The backtest table silently left out 684 of 6,460 games; now it rates all of them, and an unknown code stops it.
- **Same rule elsewhere:** the Momentum Board, the playoff-odds fallback and history, the prediction-log backfill, the live win-probability rebuild (its shipped model is not refitted here) and the ridge candidates of the model comparison.
- **Kept on their registered rule:** `tools/momentum_measures_study.R`, `tools/log_qb_change_forward.R`, `tools/score_forward_log.R` and `tools/live_qb_change/backtest_qb_change.R` now drop the location column, so those studies and the running forward log do not change. `tools/rolling_window_study.R` is untouched, since the site publishes its exact file hash: re-run it only from its own study commit, or it would mix the two rules. The same goes for `tools/nfl_rest_schedule_study.R`, which came in from main; its test now compares with production's Elo without the location column.
- **Scripts that re-derive constants:** `tools/derive_qb_injury_penalty.R`, `tools/backtest_shrinkage_optimizer.R` and `tools/kalman_state_space_model.R` leave the home term out at neutral sites too. No constant was re-derived.
- **Ops alert:** `notify_pipeline_ops.R` now reports a schedule with no location column, or with blank locations for upcoming games. The pipeline keeps running, and such games get the home term as before.
- **Not changed:** `ELO_K_FACTOR`, `NFL_MARGIN_SIGMA`, `NFL_HCA`, `ELO_HCA_POINTS`.

## Why
The forecast gave the listed home team a home term even in the Super Bowl and in international games. This is a correction to what the forecast means. It is not a proven gain in accuracy.

## Old against new
Lower Brier is better. Ranges are 95%. Every season had been seen before.

| Comparison | Games | Before | After | Difference | Detectable | Verdict |
|---|---|---|---|---|---|---|
| Neutral games, home term removed (primary) | 110 | 0.2215 | 0.2095 | −0.0120 (−0.0233 to 0.0011; 98 home-club season blocks) | 0.0123 | cannot be told apart (checks disagree) |
| All games, home term removed | 6,444 | 0.2209 | 0.2207 | −0.00019 (−0.00043 to 0.00002; 768 home-club season blocks) | 0.0002 | cannot be told apart (checks disagree) |
| Skipped-games fix alone, games both can rate | 5,761 | 0.2219 | 0.2220 | 0.00003 (−0.00010 to 0.00016; 724 home-club season blocks) | 0.0001 | cannot be told apart |

No comparison reads worse, so by the rule written beforehand the change is recommended. For the 9 neutral games of 2026 so far, the home win chance would have been 6.4 percentage points lower on average; no other 2026 game moves by more than 0.7 points. Full write-up: `docs/research/neutral_home_term_study.md`.

## Checks
- `cd web && npm run prepush`: passed, 115s. The first run failed on two of this branch's own edits (a published script hash and a pinned line number); both are fixed.
- Full R suite: 74 file(s), 1908 assertion(s) passed, 0 failed, 6 skip notice(s).
- `tests/test_neutral_home_term.R` and the walk-forward table's new checks were run on the old code first: 18 of 22 failed. The later live-forecast, ridge, ops-alert and re-derivation checks also failed first. The test of the whole `run_team_ratings()` stage (a neutral game and a Super Bowl) passes on this code, and failed when the line that hands over the neutral flag was broken on purpose.
- `tools/neutral_home_term_study.R` repeated after the review fixes and after the last change to the forecast scripts (commit `5eaa63d8`): the same forecasts and the same results as the reported run.
- `python tools/neutral_home_term_check.py`: all figures agree; `--plant` fails as it should.
- `Rscript tools/neutral_home_term_render.R --check`: passes; it failed on a planted wrong figure.
- Fabrication guard (front-office `tools/check_fabrication_idioms.mjs`): 0 violations, 70 files scanned, including the changed pipeline scripts. The study's own scripts are **not scanned**; they are outside its scope.
- Independent review: `docs/research/neutral_home_term_review.md`, findings fixed or listed. The fixes were not reviewed again.

Not checked: the full live pipeline was not run, no real ops alert was sent, the site was not viewed, and the scripts that re-derive constants were not run end to end.

## Merge danger
**Door:** two-way for the code. Forecasts logged before kickoff under the new rule stay in the prediction log after a revert.
**Blast radius:** the scheduled pipeline picks this up on its first run after the merge. Upcoming neutral games change most; every other forecast moves a little, because the ridge model now trains on the 684 extra games and Elo ratings no longer count a home term in past neutral games. The Momentum Board's Elo figures move for the same reason. Logged forecasts of games already played are not rewritten. A team code that has no ratings anywhere now stops the ridge training table; the live run then falls back to the rating-difference formula and logs a warning. No sibling PR is needed.

## Follow-ups
- kailot-harris/NFL_analytics#488: re-run `tools/model_backtest_harness.R` by hand, then update the published game count and the tests that hold it, together. It rewrites published files, so it was not run here.
- `build_momentum_board.R` (home share), `export_forecast_ledger.R`, `export_postseason.R` and `schedule_provider.R` still read the schedule's own neutral label for display. Today that gives the same answer.
- Elo starts a club that moved at the starting rating under its new code. Seen on the way, not changed.
- Re-fitting K and sigma waits for the injury feature, as planned.

Merge only with `tools/merge_when_green.sh <pr> <reviewed-head-sha>`, after the owner approves.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
