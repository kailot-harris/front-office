# Model Classification Diagnostics Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Wherever graded results are summarized, show the confusion matrix, precision, recall, specificity and F1, plus breakdowns of where misses cluster.

**Architecture:** One pure R function per repo turns graded rows into a `classification` report that exporters attach to each existing population block. A shared web panel renders it; browser-computed slate summaries use one TypeScript helper checked against the same fixture.

**Tech Stack:** R (testthat, jsonlite), Next.js 14, TypeScript, Vitest, Zod.

**Spec:** `docs/superpowers/specs/2026-12-03-model-diagnostic-metrics-design.md`. Starts only after `2026-12-03-remove-typed-in-figures.md` is merged in the repo concerned.

## Global Constraints

- Positive class = home team wins; predicted winner = home if home win probability >= 0.5. Label metrics "home wins".
- Precision TP/(TP+FP); Recall (sensitivity) TP/(TP+FN); Specificity (selectivity) TN/(TN+FP); F1 2TP/(2TP+FP+FN); precision when the away team is forecast to win TN/(TN+FN). Zero denominator → `null`, shown `not available`.
- Ties and unresolved games are excluded, and the excluded count is exported and shown.
- `(TP+TN)/n` equals the accuracy shown for the same population.
- Forecast confidence `max(p, 1-p)` bands, lower bound inclusive: `50-60%`, `60-70%`, `70-80%`, `80%+`.
- Under 20 games: muted `small sample`, never named a weak spot. Every figure sits beside its game count.
- Genuine pre-game forecasts and backtests are never pooled. NBA `BACKTEST_PREWEEK` stays isolated.
- Rates are 0–1 inside `classification` in all four sports, rounded to 4 decimals. Existing fields are unchanged.
- No typed, estimated or fallback value for any new metric. No betting language anywhere: "predicted winner", "forecast", "forecast confidence".
- Each repo: branch `feat/classification-diagnostics` in a worktree from `origin/main`; order NBA → WNBA → NFL → MLB; one PR each. No push, publish or deploy without the owner's approval. Never edit `front-office-aggregator/<sport>/`.
- Commit messages end with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`; PR descriptions end with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- R is `C:/Program Files/R/R-4.5.2/bin/Rscript.exe` (`Rscript` below).

**Change from the spec:** the function lives in a new `classification_metrics.R`, not in `accuracy_governance.R`, because that file runs its pipeline stage whenever it is sourced non-interactively.

## Other grading summaries found during planning

| Place | Decision |
|---|---|
| NFL `web/components/GameDetailModal.tsx` (secondary model out-of-sample accuracy) | A single variant's record: belongs to C, unchanged here |
| Aggregator `assets/guide/examples.js` (sentences quoting games graded and Brier score; NFL's uses the pooled headline) | Not a classification summary: unchanged. The pooled NFL figure goes to the owner |
| Aggregator `how-it-works/index.html` "How accuracy is measured" | Definitions of the new terms are a follow-up in the aggregator repo, after the sports publish |

Each sport task also runs the search in Task 4 Step 5.

## Review Focus

1. A forecast of exactly 0.50, or a confidence landing on 0.70 through `1 - 0.30`: predicts home, and falls in the higher band (Task 1).
2. A population with no graded games (opening night, new season): zero counts, `null` metrics, panel says "not available" (Tasks 1, 3).
3. All forecasts on one side (every forecast "home"): away precision is `null`, not 0 or `NaN` (Task 1).
4. Missing values serialized as `"NA"` or `{}`: the schema test on written JSON fails (Task 2).
5. A published payload that predates this change: the page shows "not yet available" and the rest still renders (Task 3).

## Shared fixture

`tests/fixtures/classification_fixture.json`, identical in all repos, read by both R and TypeScript tests.

| # | p_home | home_won | home | away | period |
|---|---|---|---|---|---|
| 1 | 0.70 | 1 | A | B | P1 |
| 2 | 0.55 | 0 | C | D | P1 |
| 3 | 0.30 | 1 | A | C | P1 |
| 4 | 0.15 | 0 | B | D | P2 |
| 5 | 0.50 | 1 | A | D | P2 |
| 6 | 0.65 | null | B | C | P2 |
| 7 | 0.80 | 1 | D | A | P2 |

---

### Task 1: NBA classification function

**Repo:** `NBA Analytics`

**Files:**
- Create: `classification_metrics.R`, `tests/test_classification_metrics.R`, `tests/fixtures/classification_fixture.json`

**Interfaces:**
- Produces: `compute_classification_report(p_home: numeric, home_won: integer (NA = tie or unresolved), home_team: character, away_team: character, period: character, small_n = 20L) -> list`:
  - `games`, `excluded` (integers)
  - `matrix`: `tp`, `fp`, `fn`, `tn`
  - `metrics`: `accuracy`, `precision`, `recall`, `specificity`, `f1`, `precisionAwayForecast` (numeric or `NA_real_`)
  - `breakdowns`: `confidence`, `side`, `team`, `period`, each a list of `list(label, games, correct, accuracy, smallSample)`
- Row labels: the four band labels; `Home team forecast to win` / `Away team forecast to win`; team code; period string. Confidence, side and period rows keep that order (periods in first-appearance order); empty bands and sides appear with `games = 0`. Team rows: groups of 20+ games first, then small ones; within each, accuracy ascending, then games descending, then label. Each game counts for both teams.

- [ ] **Step 1: Write the failing tests**

```r
source("classification_metrics.R")
fx <- jsonlite::fromJSON("tests/fixtures/classification_fixture.json")
r <- compute_classification_report(fx$p_home, fx$home_won, fx$home_team, fx$away_team, fx$period)
col <- function(rows, k) unlist(lapply(rows, `[[`, k))

test_that("matrix and metrics match the hand count", {
  expect_equal(c(r$games, r$excluded), c(6, 1))
  expect_equal(unlist(r$matrix), c(tp = 3, fp = 1, fn = 1, tn = 1))
  expect_equal(unlist(r$metrics), c(accuracy = .6667, precision = .75, recall = .75,
               specificity = .5, f1 = .75, precisionAwayForecast = .5))
})

test_that("breakdowns match the hand count", {
  expect_equal(col(r$breakdowns$confidence, "games"), c(2, 0, 2, 2))
  expect_equal(col(r$breakdowns$confidence, "accuracy"), c(.5, NA, .5, 1))
  expect_equal(col(r$breakdowns$side, "games"), c(4, 2))
  expect_equal(col(r$breakdowns$side, "accuracy"), c(.75, .5))
  expect_equal(col(r$breakdowns$team, "label"), c("C", "A", "D", "B"))
  expect_equal(col(r$breakdowns$period, "label"), c("P1", "P2"))
  expect_true(all(col(r$breakdowns$team, "smallSample")))
})

test_that("one-sided and empty inputs give unavailable, not zero", {
  h <- compute_classification_report(c(.6, .7), c(1, 0), c("A","A"), c("B","B"), c("P1","P1"))
  expect_true(is.na(h$metrics$precisionAwayForecast))
  e <- compute_classification_report(numeric(), integer(), character(), character(), character())
  expect_equal(e$games, 0)
  expect_true(all(is.na(unlist(e$metrics))))
})

test_that("20 games is not a small sample", {
  s <- compute_classification_report(rep(.6, 20), rep(1, 20), rep("A", 20), rep("B", 20), rep("P1", 20))
  expect_false(s$breakdowns$period[[1]]$smallSample)
})
```

- [ ] **Step 2: Run and confirm failure** — `Rscript -e "testthat::test_file('tests/test_classification_metrics.R', stop_on_failure = TRUE)"`; expected: FAIL, no such file.

- [ ] **Step 3: Implement the function.** Base R plus nothing at source time (no side effects). Round confidence to 6 decimals before banding. Rows with `NA` probability or outcome count in `excluded`. `f1` is `NA` only when `2TP+FP+FN` is 0.

- [ ] **Step 4: Run to verify pass** — same command; expected: PASS.

- [ ] **Step 5: Commit** — `git commit -m "feat(metrics): classification report for graded forecasts"`

### Task 2: NBA payload carries `classification`

**Files:**
- Modify: `accuracy_governance.R:237-340` (web export, `.diag_block`)
- Modify: `web/lib/types.ts`, `web/tests/contracts/schemas.ts`
- Test: `tests/test_classification_metrics.R`

**Interfaces:**
- Consumes: `compute_classification_report` (Task 1).
- Produces: `classification` on the top-level payload (same rows as the headline), `genuineForecast` and `historicalBacktest`; TypeScript `ClassificationReport`, `ClassificationRow` and `classification?: ClassificationReport`; Zod `ClassificationSchema`.

- [ ] **Step 1: Write the failing test.** Run `run_nba_accuracy_governance(log_df = <small log with LOGGED_PREGAME, BACKTEST_SEEDED, BACKTEST_PREWEEK rows>, web_data_dir = tempdir(), out_rds = tempfile(), persist = TRUE)` with `NBA_SKIP_STAGE_AUTORUN=1`, read the JSON, and assert: `genuineForecast$classification$games` equals the genuine row count; `historicalBacktest$classification$games` equals the seeded count; prewarm rows appear in neither; each block's `metrics$accuracy` equals its `overallAccuracy`; the raw text contains no `"NA"`.
- [ ] **Step 2: Run, expect FAIL** (`classification` is `NULL`).
- [ ] **Step 3: Implement.** Inside `.diag_block`, pass `actual_winner == home_team` and period = calendar month (`"%b %Y"`, chronological) for the genuine block, season for the backtest block. Source `classification_metrics.R`. Write with `na = "null"`. Add the types and a strict Zod schema, optional on each block.
- [ ] **Step 4: Run R test and `npm --prefix web run test:contracts`**, expect PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat(export): publish classification diagnostics"`

### Task 3: NBA diagnostics panel

**Files:**
- Create: `web/components/ClassificationPanel.tsx`, `web/tests/components/ClassificationPanel.test.tsx`
- Modify: `web/components/DiagnosticsClient.tsx`, `web/components/GlossaryTerm.tsx` (terms)

**Interfaces:**
- Consumes: `ClassificationReport` (Task 2).
- Produces: `ClassificationPanel({ report, title }: { report?: ClassificationReport; title: string })`.

- [ ] **Step 1: Write the failing component tests:** with the fixture report, the four matrix cells read 3, 1, 1, 1 under headings "Home team forecast to win" / "Away team forecast to win" against "Home team won" / "Away team won"; precision shows `75.0%` with "home wins" and "6 games"; "1 excluded" appears; a `null` metric reads `not available`; every small row shows `small sample`; with `report={undefined}` the text is `not yet available`.
- [ ] **Step 2: Run `npm --prefix web run test:components`**, expect FAIL.
- [ ] **Step 3: Implement.** Matrix as a real `<table>`, metrics with a one-line plain meaning each, one table per breakdown with Games / Correct / Accuracy; the team table notes "Each game counts for both teams". No row is highlighted as a weak spot. Render one panel per population block, titled as the page already names that block. Add glossary entries: precision, recall (sensitivity), specificity (selectivity), F1, confusion matrix.
- [ ] **Step 4: Run component tests, `typecheck`, `build`**; preview `/diagnostics` at desktop and mobile width with locally exported data. Expect PASS and no sideways scroll of the page.
- [ ] **Step 5: Commit** — `git commit -m "feat(web): classification diagnostics panel"`

### Task 4: NBA slate summaries and notification

**Files:**
- Create: `web/lib/classifySlate.ts`, `web/tests/contracts/classify-slate.test.ts`
- Modify: `web/components/MatchupsClient.tsx:180-330`, `notify_pipeline_ops.R:85-110`
- Test: `tests/test_classification_metrics.R`

**Interfaces:**
- Produces: `classifySlate(rows: { is_completed?: boolean; home_score?: number | null; away_score?: number | null; prediction_correct?: boolean | null }[]): { games: number; excluded: number; matrix: {tp,fp,fn,tn}; metrics: {precision,recall,specificity,f1: number | null} }`
- Produces: R `format_classification_line(report) -> character`.

- [ ] **Step 1: Write the failing tests.** TypeScript: the fixture mapped to rows (`prediction_correct = (p >= 0.5) === won`, scores from `won`, row 6 tied) gives the same matrix and four metrics as Task 1; a tie counts in `excluded`; empty input gives `null` metrics. R: `format_classification_line(r)` equals `"Forecast metrics (home wins): precision 75.0% | recall 75.0% | specificity 50.0% | F1 75.0%"`, and an `NA` metric prints `not available`.
- [ ] **Step 2: Run both, expect FAIL.**
- [ ] **Step 3: Implement.** The helper derives the predicted side from `prediction_correct` and the scores, so its correct count always equals the page's. The slate summary adds the matrix counts and four metrics, with `small sample` under 20. The formatter goes in `classification_metrics.R`; the notification adds its line beside the existing accuracy line, for the same population.
- [ ] **Step 4: Run both suites, `npm --prefix web run test`, `build`**; expect PASS.
- [ ] **Step 5: Search for other grading summaries** (`git grep -nE "overallAccuracy|prediction_correct|su_accuracy" -- web/app web/components '*.R'`). Any summary of two or more games without the metrics gets them through the helper or panel; per-game badges do not. List what was found in the PR description.
- [ ] **Step 6: Commit** — `git commit -m "feat: classification metrics on slate summaries and notifications"`

### Task 5: WNBA

**Repo:** `WNBA Analytics`

**Files:**
- Create: `classification_metrics.R`, fixture and `tests/unit/test_classification_metrics.R` (copied from NBA), `web/components/ClassificationPanel.tsx`, `web/tests/components/ClassificationPanel.test.tsx`
- Modify: `diagnostics_builder.R`, `export_web_json.R` section 4, `build_matchups_dataset.R:600-660`, `web/components/DiagnosticsClient.tsx`, `web/components/MatchupsClient.tsx:165-235`, `web/components/GlossaryTerm.tsx`, `web/lib/types.ts`, `web/tests/contracts/schemas.ts`, `notify_pipeline_ops.R:60-90`

**Interfaces:**
- Consumes: the files and signatures of Tasks 1–4, ported unchanged.
- Calibration set rows: `p_home = .pred_Win`, `home_won = target_home_win == "Win"`, teams `home_team`/`away_team`. Live log rows: `p_home = predicted_home_win_prob`, `home_won = actual_winner == home_team`.
- Produces: `classification` at the payload top level (the 1,902-game calibration set, period = season), `liveForecast = list(totalResolvedGames, overallAccuracy, classification)` from `prediction_accuracy_log.rds` rows with `status == "RESOLVED"` and not `is_synthetic` (period = month), and `classification` on each matchup week and on `summary`.

- [ ] **Step 1: Port the Task 1 test and fixture, run (FAIL), copy `classification_metrics.R`, run (PASS), commit.**
- [ ] **Step 2: Write failing export tests:** calibration and live blocks are separate and their games sum is never shown as one; synthetic and `UNRESOLVABLE` rows are absent from `liveForecast`; each week's `classification$games` equals its `graded_games` and tp+tn equals `correct_games`; an ungraded week has zero games and `null` metrics.
- [ ] **Step 3: Implement, run R tests and contracts (PASS), commit.**
- [ ] **Step 4: Port the panel and its tests; title the blocks "Calibration set" and "Live forecast log"; weeks and season summary show matrix counts and four metrics from the payload (no browser computation, so no `classifySlate`). Add glossary entries and the notification line with its R test.**
- [ ] **Step 5: Run `npm --prefix web run test`, `typecheck`, `build`, the Task 4 Step 5 search, preview `/diagnostics` and `/matchups` at both widths; commit.**

### Task 6: NFL

**Repo:** `NFL Analytics`

**Files:**
- Create: `classification_metrics.R`, fixture, `tests/test_classification_metrics.R`, `web/lib/classifySlate.ts` and test, `web/components/ClassificationPanel.tsx` and test
- Modify: `export_web_datasets.R:1010-1087`, `web/components/DiagnosticsClient.tsx`, `web/components/MatchupsClient.tsx:160-275`, `web/components/Glossary.tsx`, `web/lib/types.ts`, `web/tests/contracts/schemas.ts`, `notify_pipeline_ops.R:60-90`

**Interfaces:**
- Consumes: Tasks 1–4.
- Produces: `classification` inside `genuine_pregame` and `historical_backtest` only. Rows come from the prediction log: `p_home = home_win_prob`, `home_won = NA` when scores tie, period = `"Week N"` in week order.

The existing top-level `overall_accuracy` comes from `accuracy_history.rds`, which holds both populations together (179 games = 30 genuine + 149 backtest on 2026-12-03). It therefore gets no matrix. Changing that headline is the owner's decision; report it, do not change it here.

- [ ] **Step 1: Port function, fixture and tests (FAIL, then PASS); commit.**
- [ ] **Step 2: Failing export tests:** no top-level `classification`; each block's `games + excluded` equals its `n_games`; `metrics$accuracy * 100` rounds to the block's `accuracy` when `excluded` is 0; an empty block has zero games; no `"NA"` strings. If a block with ties disagrees because the existing accuracy counts them, show both counts and tell the owner.
- [ ] **Step 3: Implement, run, commit.**
- [ ] **Step 4: Port panel, helper, slate summary, glossary and notification line, each with its tests. The notification line uses the genuine block.**
- [ ] **Step 5: Full web test, typecheck, build, Task 4 Step 5 search, preview; commit.**

### Task 7: MLB

**Repo:** `MLB Analytics`

**Files:**
- Create: `classification_metrics.R`, fixture, `tests/testthat/test-classification-metrics.R`, `web/lib/classifySlate.ts`, `web/tests/unit/classify-slate.test.ts`, `web/components/ClassificationPanel.tsx`, `web/tests/unit/ClassificationPanel.test.ts`
- Modify: `diagnostics_builder.R`, `tools/export_web_data.R`, `web/components/DiagnosticsClient.tsx`, `web/components/MatchupsClient.tsx:105-230`, `web/components/RetrospectiveClient.tsx`, `web/components/Glossary.tsx`, `web/lib/types.ts`, `web/tests/contracts/schemas.ts`, `notify_pipeline_ops.R:60-85`

**Interfaces:**
- Consumes: Tasks 1–4.
- Produces: `build_mlb_diagnostics` adds `classification` (all 2,430-row walk-forward set, period = calendar month, teams from `home_team_name`/`away_team_name`).

- [ ] **Step 1: Port function, fixture and tests (FAIL, then PASS); commit.**
- [ ] **Step 2: Failing builder tests:** `classification$metrics$accuracy` equals `overallAccuracy`; unavailable input gives zero games; no `"NA"` strings. Implement, run, commit.
- [ ] **Step 3: Port the panel (labelled "Walk-forward backtest") to diagnostics and the retrospective calibration tab. MLB has no component-test project: render with `react-dom/server` in the unit test and assert the Task 3 strings.**
- [ ] **Step 4: Port the helper. The slate summary computes from the loaded rows and shows nothing until they load; a test asserts its `games` and `tp + tn` equal the slate index's `graded_count` and `correct_count` for every published slate. Add glossary entries and the notification line.**
- [ ] **Step 5: Full web test, typecheck, build, Task 4 Step 5 search, preview; commit.**

After Task 7: report each branch to the owner and ask before pushing or opening pull requests. Publishing is a separate approval.
