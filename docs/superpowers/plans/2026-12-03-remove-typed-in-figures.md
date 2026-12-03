# Remove Typed-In Figures Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every model-performance figure published by the four sport sites is either computed from data or shown as "not available".

**Architecture:** Fix each sport repo on its own branch: exporters stop writing constants and placeholders, pages stop supplying fallbacks, and typed comparison blocks are deleted. A static test in each repo stops them coming back.

**Tech Stack:** R (testthat, jsonlite), Next.js 14, TypeScript, Vitest, Zod.

**Spec:** `docs/superpowers/specs/2026-12-03-model-diagnostic-metrics-design.md` (section "Prerequisite fix"). This plan lands before `2026-12-03-model-classification-diagnostics.md`.

## Global Constraints

- Zero synthetic data in published outputs. Labelling a typed figure is not enough; remove it. Missing values read exactly `not available`.
- Zero betting terms in UI, JSON field names, code, tests, commits and docs ("picks" included).
- One branch per sport repo, `fix/remove-typed-figures`, in a worktree cut from `origin/main`. Never touch a primary checkout's uncommitted work. Never edit `front-office-aggregator/<sport>/`.
- No push, PR, publish or deploy without the owner's approval. Respect publish gates and pipeline timing windows.
- Unavailable numbers serialize as JSON `null`, never `"NA"`, `{}` or a stand-in value. Every `write_json` of a touched payload passes `na = "null"`.
- `generated_at` stays the first key of every payload.
- Rates stay on each payload's existing scale (NFL accuracy 0–100, others 0–1).
- Commit messages end with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- R is `C:/Program Files/R/R-4.5.2/bin/Rscript.exe` (written `Rscript` below). Tests never write into a primary checkout's `cache/` or `web/public/data/`.

## Review Focus

1. Source cache missing or empty: payload has `totalResolvedGames: 0` and `null` metrics, and the page renders "not available" without crashing (Tasks 1, 3).
2. A calibration bin with zero games: `meanPredictedProb` and `empiricalWinRate` are `null` and the chart draws no point there (Tasks 1–4).
3. `null` serialized as the string `"NA"` or as `{}`: the contract test on the written file fails (Tasks 1, 3, 4).
4. A page fallback survives for a field that is now absent (`?? 0.0182`, `|| '72.7'`): the static guard fails (Tasks 1–4).
5. Fewer than 1,201 MLB games: no duplicated "Mid" or "Late" row, and labels match the games actually in each split (Task 1).

## Shared guard test

Each repo gets `web/tests/contracts/no-typed-model-figures.test.ts`. It reads every `.tsx`/`.ts` file under `web/app` and `web/components`, strips comments, and expects zero matches for:

- `/\b0\.2[0-4]\d{2}\b/` — typed Brier scores (the 0.2500 coin-flip benchmark does not match)
- `/\b(brier(Score|_score)?|log(Loss|_loss)|accuracy)\s*:\s*['"]?\d/i` — typed metric properties
- `/(\?\?|\|\|)\s*['"]?\d+\.\d+/` applied to lines naming `diagnostics.`, `Payroll`, `proj_wins` or `pct_` — numeric fallbacks
- `/['"]OPTIMAL['"]/` — typed status

A legitimate non-model literal that matches is excluded by a named allowlist entry in the test (file + exact string + one-line reason), never by loosening a pattern.

---

### Task 1: MLB diagnostics are computed or unavailable

**Repo:** `MLB Analytics`

**Files:**
- Create: `diagnostics_builder.R`
- Create: `tests/testthat/test-diagnostics-builder.R`
- Create: `web/tests/contracts/no-typed-model-figures.test.ts`
- Modify: `tools/export_web_data.R` (the block from "Build Diagnostics from cache/ratings/mlb_elo_history.rds", about lines 745–845, and the `write_json` of `f_diag`)
- Modify: `accuracy_governance.R:85-120`
- Modify: `web/lib/types.ts` (`ModelDiagnostics`, `CalibrationBin`), `web/tests/contracts/schemas.ts` (`ModelDiagnosticsSchema`)
- Modify: `web/components/DiagnosticsClient.tsx:84,98`, `web/app/diagnostics/page.tsx:25`

**Interfaces:**
- Produces: `build_mlb_diagnostics(elo_hist: data.frame) -> list` with the existing payload keys except `calibrationStatus`. With 50 or fewer usable rows: `totalResolvedGames = 0L`, every metric `NA_real_`, the three arrays empty.
- Produces: TypeScript `overallAccuracy`, `brierScore`, `logLoss`, `homeWinRate`, `weightedCalibError`, `brierSkillScore` and bin `meanPredictedProb`, `empiricalWinRate` typed `number | null`; `calibrationStatus` removed.

- [ ] **Step 1: Write the failing R tests**

```r
source("diagnostics_builder.R")
h <- data.frame(home_win_prob = c(rep(0.42, 40), rep(0.57, 60)),
                home_won      = c(rep(c(1, 0), 20), rep(c(1, 1, 0), 20)))

test_that("calibration error comes from the published bins", {
  d <- build_mlb_diagnostics(h)
  expect_equal(d$weightedCalibError, round((40 * abs(0.42 - 0.5) + 60 * abs(0.57 - 2/3)) / 100, 4))
  expect_null(d$calibrationStatus)
})

test_that("no data means no figures", {
  for (x in list(data.frame(), h[1:50, ])) {
    d <- build_mlb_diagnostics(x)
    expect_identical(d$totalResolvedGames, 0L)
    expect_true(all(is.na(unlist(d[c("overallAccuracy","brierScore","brierSkillScore","logLoss","homeWinRate","weightedCalibError")]))))
    expect_length(d$calibration, 0)
  }
})

test_that("empty bins carry no values", {
  b <- Filter(function(x) x$count == 0, build_mlb_diagnostics(h)$calibration)
  expect_gt(length(b), 0)
  expect_true(all(vapply(b, function(x) is.na(x$meanPredictedProb) && is.na(x$empiricalWinRate), logical(1))))
})

test_that("short samples do not duplicate splits", {
  d <- build_mlb_diagnostics(h)
  expect_equal(vapply(d$accuracyDrift, `[[`, "", "season"), "Early (Games 1-100)")
})

test_that("NA serializes as null", {
  j <- jsonlite::toJSON(build_mlb_diagnostics(data.frame()), auto_unbox = TRUE, na = "null")
  expect_match(j, '"overallAccuracy":null', fixed = TRUE)
})
```

- [ ] **Step 2: Run and confirm failure**

Run: `Rscript -e "testthat::test_file('tests/testthat/test-diagnostics-builder.R', stop_on_failure = TRUE)"`
Expected: FAIL, cannot open `diagnostics_builder.R`.

- [ ] **Step 3: Implement `build_mlb_diagnostics` in `diagnostics_builder.R`**

Move the computation out of `tools/export_web_data.R`. `weightedCalibError` = count-weighted mean of `|mean predicted - observed|` over the seven published bins, from unrounded means. Splits keep the 300 / 1200 boundaries, include only non-empty ones, and label each with its actual first and last game number. Delete the fallback list and both constants. The exporter sources the new file, calls the function, and writes with `na = "null"`.

- [ ] **Step 4: Remove the unconditional status and placeholder bins in `accuracy_governance.R`**

Return `status = "COMPUTED"` instead of `"OPTIMAL"`; empty bins return `NA_real_` for `meanPredictedProb`, `empiricalWinRate` and `calibrationError`. Add to the test file. `accuracy_governance.R` runs its stage when sourced non-interactively, so the test must not source it: `parse()` the file and `eval()` only the expression that assigns `compute_forecast_governance`.

```r
test_that("governance never asserts a health verdict", {
  g <- compute_forecast_governance(c(0.6, 0.4), c(1, 0))
  expect_equal(g$status, "COMPUTED")
  expect_true(is.na(g$calibration_bins[[1]]$empiricalWinRate))
})
```

Run `git grep -n 'OPTIMAL\|gov\$status'` and update any consumer of the old value.

- [ ] **Step 5: Run R tests**

Run: the command from Step 2, then `Rscript -e "testthat::test_file('tests/testthat/test-calibration.R', stop_on_failure = TRUE)"`
Expected: PASS.

- [ ] **Step 6: Write the guard test and run it**

Write the shared guard test above. Run: `npm --prefix web run test:contracts`
Expected: FAIL listing `DiagnosticsClient.tsx`, `diagnostics/page.tsx`, `RetrospectiveClient.tsx`, `BrierScoreComparison.tsx`, `VariantsClient.tsx`, `Sidebar.tsx`.

- [ ] **Step 7: Update types, schema and the two diagnostics views**

Delete the status badge in `diagnostics/page.tsx` and the "Status:" text in `DiagnosticsClient.tsx`. Every nullable metric renders `not available` (no `%` suffix) when `null`. The calibration chart and CSV skip bins with `count === 0`. Run `npm --prefix web run typecheck`; expected: no errors.

- [ ] **Step 8: Commit** (the guard still fails on the files owned by Task 2)

```bash
git add diagnostics_builder.R accuracy_governance.R tools/export_web_data.R tests/testthat/test-diagnostics-builder.R web
git commit -m "fix(diagnostics): compute calibration error or report it unavailable"
```

### Task 2: MLB typed comparisons and narrative figures are gone

**Repo:** `MLB Analytics`

**Files:**
- Delete: `web/components/BrierScoreComparison.tsx`
- Modify: `web/components/VariantsClient.tsx:7,48` and the `<BrierScoreComparison />` use
- Modify: `web/components/Sidebar.tsx:147`
- Modify: `web/components/RetrospectiveClient.tsx`

**Interfaces:**
- Consumes: nullable diagnostics fields and the guard test from Task 1.

- [ ] **Step 1: Confirm no producing script exists**

Run: `git grep -nE "0\.2438|0\.2456|0\.2464|0\.2472|0\.5712|56\.12|54\.95" -- '*.R' '*.csv' '*.json'`
Expected: no script that computes the per-variant rows. If one does, stop and report it to the owner instead of deleting.

- [ ] **Step 2: Delete the comparison component and the typed variant claims**

Remove the component and its import; remove the "Lowest walk-forward Brier score (0.2438)..." bullet; change the sidebar badge to `Calibration`.

- [ ] **Step 3: Clean the retrospective page**

In `modelVariants`, delete `topTeam`, `accuracy`, `calibration` and any number inside `description`, with the markup that renders them; rename the tab to `Model Variants`. Everywhere else on the page, a rendered number must come from `teams`, `diagnostics`, `postseasonOps` or `cbtSheet`; replace `?? <number>` fallbacks with `not available`, and delete sentences whose figures have no payload source (title probability, win total, playoff odds, run differential, bullpen fatigue indexes). Blend weights and model constants that match `config.R` stay.

- [ ] **Step 4: Verify**

Run: `npm --prefix web run test` and `npm --prefix web run build`
Expected: PASS, including the guard. Open `/variants`, `/retrospective` and `/diagnostics` in the preview at desktop and mobile width; no empty cards, no `NaN`, no `undefined`.

- [ ] **Step 5: Commit**

```bash
git add -A web
git commit -m "fix(web): remove typed model comparison and retrospective figures"
```

### Task 3: WNBA figures are computed or unavailable

**Repo:** `WNBA Analytics`

**Files:**
- Create: `tests/unit/test_diagnostics_no_placeholders.R`
- Create: `web/tests/contracts/no-typed-model-figures.test.ts`
- Modify: `export_web_json.R` section 4 (about lines 567–660) and the diagnostics `write_json` calls (about 1428, 1475)
- Modify: `accuracy_governance.R:90-135`
- Delete: `web/components/BrierScoreComparison.tsx`
- Modify: `web/components/VariantsClient.tsx:7,46,265`, `web/components/RetrospectiveClient.tsx`, `web/components/DiagnosticsClient.tsx`, `web/lib/types.ts`, `web/tests/contracts/schemas.ts`

**Interfaces:**
- Produces: `build_wnba_diagnostics(calib_df: data.frame | NULL) -> list` in new file `diagnostics_builder.R`, same unavailable shape as Task 1.

- [ ] **Step 1: Write the failing tests**

```r
test_that("no calibration set means no figures", {
  for (x in list(NULL, data.frame())) {
    d <- build_wnba_diagnostics(x)
    expect_identical(d$totalResolvedGames, 0L)
    expect_true(all(is.na(unlist(d[c("overallAccuracy","brierScore","logLoss","homeWinRate")]))))
  }
})

test_that("empty bins carry no values", {
  d <- build_wnba_diagnostics(data.frame(.pred_Win = c(.61, .39), target_home_win = c("Win", "Loss"), season = 2025))
  b <- d$calibration[[1]]
  expect_equal(b$count, 0L)
  expect_true(is.na(b$meanPredictedProb) && is.na(b$empiricalWinRate))
})
```

Add the governance test from Task 1 Step 4 and the shared guard test.

- [ ] **Step 2: Run and confirm failure**

Run: `Rscript -e "testthat::test_file('tests/unit/test_diagnostics_no_placeholders.R', stop_on_failure = TRUE)"` and `npm --prefix web run test:contracts`
Expected: both FAIL.

- [ ] **Step 3: Implement the builder and governance changes**

Move section 4's computation into `build_wnba_diagnostics`, delete the `0.645 / 0.225 / 0.582 / 0.550` block, null the empty bins, write with `na = "null"`; apply the Task 1 status and bin changes to `accuracy_governance.R`.

- [ ] **Step 4: Clean the web pages**

Delete the comparison component (first run Task 2 Step 1's search with `0\.2210|0\.6509|68\.2|69\.4`; `data/model_benchmark_results.csv` covers three different models and is not a source). Delete the "(0.2210 vs ...)" bullet. In `RetrospectiveClient.tsx`: delete `topTeam`, `accuracy`, `calibration` from `modelVariants` and their columns, including the `72.7` fallback; delete the "353 completed games" banner; delete the `outliers` list, its tab and its button; in the finals cards and header, show seeds, series score and projected wins only where `bracketData` or `teams` supplies them, and delete sentences that depend on typed figures. Update the page's "How to read" text and metadata to match what remains. Apply the nullable-field rendering from Task 1 Step 7.

- [ ] **Step 5: Verify**

Run: the R command from Step 2, `npm --prefix web run test`, `npm --prefix web run build`; check `/variants`, `/retrospective`, `/diagnostics` in the preview at both widths.
Expected: PASS, nothing blank or `NaN`.

- [ ] **Step 6: Commit** — `git commit -m "fix: remove placeholder diagnostics and typed model figures"`

### Task 4: NBA typed comparisons are gone

**Repo:** `NBA Analytics`

**Files:**
- Create: `tests/test_governance_no_placeholders.R`
- Create: `web/tests/contracts/no-typed-model-figures.test.ts`
- Modify: `accuracy_governance.R:95-135,237-340`
- Delete: `web/components/BrierScoreComparison.tsx`
- Modify: `web/components/VariantsClient.tsx` (import, use, line 97 bullet), `web/components/DiagnosticsClient.tsx`, `web/lib/types.ts`, `web/tests/contracts/schemas.ts`

- [ ] **Step 1: Write the governance test (Task 1 Step 4) and the guard test; run both**

Run: `$env:NBA_SKIP_STAGE_AUTORUN='1'; Rscript -e "testthat::test_file('tests/test_governance_no_placeholders.R', stop_on_failure = TRUE)"` and `npm --prefix web run test:contracts`
Expected: FAIL.

- [ ] **Step 2: Implement**

Status and null bins in `accuracy_governance.R`, `na = "null"` on its web write, no `calibrationStatus` in the payload. Search for producers (`git grep -nE "0\.2284|0\.2375|0\.2392|0\.2418|0\.2441" -- '*.R' '*.csv'`); with none, delete the component and the "(0.2284 vs ...)" bullet. Nullable bins in types, schema and chart.

- [ ] **Step 3: Verify** — both Step 1 commands plus `npm --prefix web run test`, `typecheck`, `build`; expected PASS. Preview `/variants` and `/diagnostics`.

- [ ] **Step 4: Commit** — `git commit -m "fix: remove typed model comparison and placeholder calibration values"`

### Task 5: NFL production backtest figures are read from the harness output

**Repo:** `NFL Analytics`

**Files:**
- Create: `backtest_summary.R`, `tests/test_backtest_summary.R`, `web/tests/contracts/no-typed-model-figures.test.ts`
- Modify: `export_web_datasets.R` section 7 (about lines 952–1087), `accuracy_governance.R:90-130`
- Modify: `web/components/VariantsClient.tsx:80-110,300-364` and its page loader, `web/components/DiagnosticsClient.tsx`, `web/lib/types.ts`, `web/tests/contracts/schemas.ts`

**Interfaces:**
- Produces: `read_production_backtest(path: character, candidate = "prod_ridge_elo_2model") -> list(candidate, brier, logloss, n_games, run_at)`; all but `candidate` are `NA` when the file or row is absent.
- Produces: payload key `production_backtest` in `model_diagnostics.json`.

- [ ] **Step 1: Write the failing test**

```r
test_that("missing file or candidate yields no figures", {
  f <- tempfile(fileext = ".rds")
  saveRDS(list(comparison = data.frame(candidate = "ridge_only", brier = .23, logloss = .65, n_games = 10L), run_at = Sys.time()), f)
  for (p in c(f, tempfile())) {
    r <- read_production_backtest(p)
    expect_true(is.na(r$brier) && is.na(r$logloss) && is.na(r$n_games))
  }
})

test_that("the candidate row is passed through", {
  f <- tempfile(fileext = ".rds")
  saveRDS(list(comparison = data.frame(candidate = "prod_ridge_elo_2model", brier = .222812, logloss = .636309, n_games = 5548L), run_at = as.POSIXct("2026-12-03", tz = "UTC")), f)
  r <- read_production_backtest(f)
  expect_equal(c(r$brier, r$logloss), c(0.2228, 0.6363))
  expect_identical(r$n_games, 5548L)
})
```

- [ ] **Step 2: Run and confirm failure** — `Rscript -e "testthat::test_file('tests/test_backtest_summary.R', stop_on_failure = TRUE)"`; expected: FAIL, no `backtest_summary.R`.

- [ ] **Step 3: Implement the reader and add `production_backtest` to the payload** (path `file.path(CACHE_DIR, "model_comparison_backtest.rds")`); apply the Task 1 status and bin changes to `accuracy_governance.R`.

- [ ] **Step 4: Regenerate the harness output in the worktree**

The saved cache (run 2026-09-17) has no `prod_ridge_elo_2model` row. Copy the inputs the harness reads into the worktree cache and run `Rscript tools/model_backtest_harness.R` there. Record the row. If it cannot run, leave the figures unavailable and tell the owner. Copying the new `.rds` into the primary cache needs the owner's approval; list it in the handoff.

- [ ] **Step 5: Rewire the variants page**

Table row, CSV export and prose read `production_backtest` (`not available` when null) and state its `n_games` and run date. Delete the "~9.6% Brier score improvement" sentence and the 0.2464 baseline: no payload supplies them. Rows already shown as unverified lose that wording and read `not available`. Add the guard test.

- [ ] **Step 6: Verify** — Step 2 command, `npm --prefix web run test`, `typecheck`, `build`; preview `/variants` and `/diagnostics`. Expected: PASS.

- [ ] **Step 7: Commit** — `git commit -m "fix: read production backtest figures from harness output"`

### Task 6: Final sweep and live check

**Files:** none changed unless the sweep finds something.

- [ ] **Step 1: Sweep each worktree**

Run in each repo: `git grep -nE "[0-9]+\.[0-9]+%|Brier [0-9]|[0-9],[0-9]{3} [A-Za-z -]*games" -- web/app web/components`
Expected: every hit is a model constant, a benchmark definition or payload-formatted text. Remove anything else, with a commit in that repo, and list borderline hits for the owner.

- [ ] **Step 2: Report to the owner** — branches, removed content, changed published values (MLB calibration error moves from 1.82% to the computed figure), anything left unavailable. Ask for approval before any push.

- [ ] **Step 3: After the owner approves publishing, check each live page**

Use the `front-office-deploy` skill. On the live site check MLB, NBA, NFL, WNBA `/diagnostics` and `/variants`, and MLB and WNBA `/retrospective`.
Expected: no removed figure visible, payload `generated_at` newer than the deploy start.
