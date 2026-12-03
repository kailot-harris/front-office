# Design: model strengths and weaknesses diagnostics (MLB, NBA, NFL, WNBA)

Date: 2026-12-03. Status: approved by owner; implementation plans in `docs/superpowers/plans/`.

## Intent
Accuracy alone does not show how a model fails. The owner and site visitors should be able to see strengths, weaknesses and failure modes.

## Goals
- Add a confusion matrix, precision, recall, specificity and F1 wherever graded results are summarized.
- Show where misses cluster: forecast confidence, forecast side, team, time period.
- Explain each term in plain language, with game counts beside every figure.

## Non-goals
- Per-variant metrics (that is C, below).
- Changing any model, probability or forecast.
- Deploying. Publishing stays a separate, owner-approved step.

## Anti-goals
- Any typed-in, estimated or fallback value for a new metric. Missing means "not available".
- Pooling genuine pre-game forecasts with backtests.
- A small sample that reads like a pattern.
- Betting language, in the UI, JSON field names, code or docs. Use "predicted winner", "forecast" and "forecast confidence".

## Approaches
| | What | Trade-off |
|---|---|---|
| A | Metrics and confusion matrix on live results | Quick; shows how, not when |
| **B (chosen)** | A plus breakdowns of where misses cluster | Uses games already graded; more UI |
| C (planned next) | B plus rerun and graded variants | Most informative; some variants may not be reproducible |

## Definitions
- Predicted winner: home if home win probability >= 0.5, otherwise away (matches current grading).
- Positive class: home win. TP = home forecast to win, home won. FP = home forecast to win, away won. FN = away forecast to win, home won. TN = away forecast to win, away won.
- Precision = TP/(TP+FP). Recall (sensitivity) = TP/(TP+FN). Specificity (selectivity) = TN/(TN+FP). F1 = 2TP/(2TP+FP+FN).
- Also show precision when the away team is forecast to win, TN/(TN+FN), so both sides are readable. Label metrics "home wins" so the choice of positive class is visible.
- Zero denominator: null, shown as "not available".
- Tied or unresolved games: excluded, and the excluded count is exported.
- (TP+TN)/n must equal the accuracy shown for the same population.

## Breakdowns (builder's thresholds, owner may change)
Each row: games, correct, accuracy.
- Forecast confidence, max(p, 1-p): 50-60, 60-70, 70-80, 80%+, lower bound inclusive.
- Home vs. away forecasts.
- Team: accuracy in games involving each team, worst first. Each game counts for both teams, and the page says so.
- Time: calendar month (NBA, WNBA, MLB) or week (NFL) for current-season results; season or existing early/mid/late splits for backtests.
- Under 20 games: shown muted with "small sample", and never named as a weak spot.

## Populations today (checked 2026-12-03)
| Sport | Published diagnostics come from | Blocks to show |
|---|---|---|
| NBA | `cache/prediction_accuracy_log.rds`, split by `log_source` | Genuine pre-game; backtest. `BACKTEST_PREWEEK` stays isolated |
| NFL | Headline from `accuracy_history.rds`; genuine and backtest blocks from the prediction log | Genuine; backtest |
| WNBA | `model_calibration_input.rds` (1,902 games); the live log (51 rows, 44 resolved) is a different set | Calibration set labelled as such; live log as its own block |
| MLB | `mlb_elo_history.rds` (2,430 games); no prediction log found | One block, labelled walk-forward backtest |

Metrics for a population use that population's own rows. The builder must confirm the NFL headline source and its block counts agree, and report any mismatch.

## How it gets built (builder's calls)
- One pure function per repo in `accuracy_governance.R` takes rows (probability, home won, teams, date or week) and returns the matrix, metrics and breakdowns.
- Exporters call it: NBA `accuracy_governance.R`; WNBA `export_web_json.R`; MLB `tools/export_web_data.R`; NFL `export_web_datasets.R`. The last three compute diagnostics themselves today.
- New JSON field `classification` inside each population block of the existing diagnostics file. Existing fields do not change. Rates are 0-1 fractions in all four sports, including NFL, whose existing accuracy is 0-100.
- `DiagnosticsClient.tsx` shows the matrix, four metrics and breakdown tables. A payload without the field shows "not yet available".
- Glossary entries and contract schemas are updated with it.
- Matchup week or slate summaries show the matrix counts and four metrics for that slate, flagged small sample under 20 games. Those computed in the browser use one shared helper per repo, tested against the same fixture as the R function.
- Notifications that quote accuracy add the four metrics on one line.
- Any other place that summarizes grading is found by search during planning and listed in the plan.
- B starts after the prerequisite fix below.
- Order: NBA first as the reference, then WNBA, NFL, MLB. Each in its own repo branch and PR. Aggregator copies are never edited directly.

## Constraints
- Zero synthetic data and zero betting terms.
- Publish gates, pipeline timing windows and primary checkouts with uncommitted work are respected; work happens in worktrees.

## Testing
- R unit tests with a hand-counted fixture, including zero denominators, p = 0.5, ties and empty input.
- A check that matrix accuracy equals the published accuracy.
- Contract schema tests and a visual check of each diagnostics page, including mobile.

## Prerequisite: remove typed-in figures (separate fix, lands before B)
Zero synthetic data applies to published output, so a label is not enough. Where a real figure is not computed, show "not available".
- MLB `tools/export_web_data.R`: remove the hardcoded `weightedCalibError = 0.0182`, the `"OPTIMAL"` status and the whole fallback diagnostics block (including `overallAccuracy = 0.5584`). Use the computed value where one exists.
- MLB `DiagnosticsClient.tsx`: remove the `?? 0.0182` and `?? 'OPTIMAL'` fallbacks.
- WNBA `RetrospectiveClient.tsx`: remove the `72.7` fallback.
- Typed-in comparison figures: `BrierScoreComparison.tsx` (MLB, NBA, WNBA) and the retrospective model lists (MLB, WNBA). Remove the figures unless a script that produces them is found.
- NFL `VariantsClient.tsx`: trace the typed-in production Brier and log-loss row; compute it or remove it.
- Search all four sites for further typed-in figures while planning.
- After publishing (owner-approved), check each affected live page.

## C, planned next (separate design)
- Outline only until each component is confirmed to be gradable.
- Start with an inventory of which variants can be rerun or already have per-game outputs.
- NBA lead: the log holds `comp_bottom_up`, `comp_rapm`, `comp_shot_fatigue` and `comp_embeddings` for 97 resolved genuine pre-game rows, none for backtests. Whether each is a standalone margin that can be graded is unconfirmed.
- WNBA has `model_benchmark_results.csv` with summary scores for three models; per-game outputs not checked.
- MLB and NFL variant data not checked.
- Comparison figures return only when computed.
- A `/spec-interview` fits here.
