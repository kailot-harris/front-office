# ==============================================================================
# test_variant_comparison.R - Base-R unit tests for variant_comparison.R
# (runs cleanly via Rscript without testthat, matching WNBA CI's run-tests.R)
# ==============================================================================

.repo_root <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  cur <- if (length(f) == 1L && nzchar(f)) dirname(normalizePath(f, winslash = "/", mustWork = FALSE)) else getwd()
  while (!file.exists(file.path(cur, "variant_comparison.R")) && dirname(cur) != cur) {
    cur <- dirname(cur)
  }
  if (!file.exists(file.path(cur, "variant_comparison.R"))) {
    stop("Cannot locate project root", call. = FALSE)
  }
  cur
})

source(file.path(.repo_root, "classification_metrics.R"))
source(file.path(.repo_root, "variant_comparison.R"))

near_eq <- function(a, b, tol = 1e-6) !is.na(a) && !is.na(b) && abs(a - b) <= tol

n_checks <- 0L
n_fail <- 0L
ok <- function(desc, expr) {
  n_checks <<- n_checks + 1L
  if (isTRUE(expr)) {
    cat(sprintf("[PASS] %s\n", desc))
  } else {
    n_fail <<- n_fail + 1L
    cat(sprintf("[FAIL] %s\n", desc))
  }
}

assert_error <- function(expr, pattern) {
  res <- tryCatch(
    {
      force(expr)
      list(errored = FALSE, msg = "")
    },
    error = function(e) list(errored = TRUE, msg = conditionMessage(e))
  )
  res$errored && grepl(pattern, res$msg, fixed = FALSE)
}

fx <- jsonlite::fromJSON(file.path(.repo_root, "tests", "fixtures", "variant_comparison_fixture.json"))
prod_meta <- list(id = "prod", name = "Production", family = NULL)
pop_meta <- list(id = "pop", label = "Fixture", note = NA_character_)
variant_of <- function(rows, provenance = "component_signal") {
  list(id = "v1", name = "Variant one", family = NULL, provenance = provenance,
       game_id = rows$game_id, p_home = rows$p_home)
}
run_fx <- function(v_rows = fx$variant, provenance = "component_signal") {
  compute_variant_comparison(list(variant_of(v_rows, provenance)), fx$production, pop_meta, prod_meta)
}

w46 <- wilson_interval(4, 6)
w36 <- wilson_interval(3, 6)
w55 <- wilson_interval(5, 5)
ok("wilson_interval(4, 6) matches hand calculation",
   near_eq(w46$low, 0.3) && near_eq(w46$high, 0.9032))
ok("wilson_interval(3, 6) matches hand calculation",
   near_eq(w36$low, 0.1876) && near_eq(w36$high, 0.8124))
ok("wilson_interval(5, 5) matches hand calculation",
   near_eq(w55$low, 0.5655) && near_eq(w55$high, 1))
ok("wilson_interval(0, 0) returns NA", identical(wilson_interval(0, 0), NA))
ok("wilson_interval(7, 6) stops loudly",
   assert_error(wilson_interval(7, 6), "correct must be between 0 and n"))

pop <- run_fx()
p <- pop$variants[[1]]
ok("population covers 6 games and 2 variants", identical(pop$games, 6L) && length(pop$variants) == 2L)
ok("production row comes first and matches hand count",
   identical(p$provenance, "production") &&
     identical(p$classification$matrix$tp, 3L) &&
     identical(p$classification$matrix$fp, 1L) &&
     identical(p$classification$matrix$fn, 1L) &&
     identical(p$classification$matrix$tn, 1L) &&
     near_eq(p$classification$metrics$accuracy, 0.6667) &&
     identical(p$accuracyInterval, wilson_interval(4, 6)))

v <- pop$variants[[2]]
ok("variant is aligned by game_id and 0.5 grades as home forecast",
   identical(v$id, "v1") &&
     identical(v$provenance, "component_signal") &&
     is.na(v$family) &&
     identical(v$classification$matrix$tp, 2L) &&
     identical(v$classification$matrix$fp, 1L) &&
     identical(v$classification$matrix$fn, 2L) &&
     identical(v$classification$matrix$tn, 1L) &&
     near_eq(v$classification$metrics$accuracy, 0.5) &&
     identical(v$accuracyInterval, wilson_interval(3, 6)) &&
     identical(v$classification$games, 6L))

shifted <- fx$variant
shifted$game_id[1] <- "g7"
dup <- fx$variant
dup$game_id[1] <- "g5"
ok("shifted game_id stops the build",
   assert_error(run_fx(shifted), "not graded on the production games"))
ok("missing game_id row stops the build",
   assert_error(run_fx(fx$variant[1:5, ]), "not graded on the production games"))
ok("duplicate game_id stops the build",
   assert_error(run_fx(dup), "not graded on the production games"))
ok("unknown provenance stops the build",
   assert_error(run_fx(provenance = "made_up"), "unknown provenance"))

# --- WNBA Plan C two-population builder tests (#294) ---
syn_gids <- paste0("wg", seq_len(4L))
syn_cal <- data.frame(
  game_id         = syn_gids,
  season          = rep(c(2025L, 2026L), each = 2L),
  game_date       = as.Date(c("2025-07-01", "2025-07-10")) + rep(c(0L, 320L), each = 2L),
  home_team       = rep(c("Aces", "Lynx"), 2L),
  away_team       = rep(c("Lynx", "Aces"), 2L),
  .pred_Win       = 0.25 + 0.15 * seq_len(4L),
  target_home_win = rep(c("Loss", "Win"), 2L),
  stringsAsFactors = FALSE
)
syn_cal$game_date <- c(
  as.Date("2025-07-01"), as.Date("2025-07-10"),
  as.Date("2026-05-15"), as.Date("2026-09-20")
)

syn_mlcv <- list(
  baseline_oof_table = data.frame(
    game_id   = rev(syn_gids),
    .pred_Win = 0.65 - 0.1 * seq_len(4L),
    stringsAsFactors = FALSE
  ),
  improved_oof_table = data.frame(
    game_id   = syn_gids,
    .pred_Win = rep(0.6, 4L),
    stringsAsFactors = FALSE
  )
)

syn_hyp <- list(
  track_a = list(
    oof_table = data.frame(
      game_id       = syn_gids,
      actual_margin = seq_len(4L) - 2L,
      oof_residual  = rep(c(-2, 0), 2L),
      stringsAsFactors = FALSE
    )
  )
)

syn_hold_dates <- c(as.Date("2026-05-10"), as.Date("2026-05-15"), as.Date("2026-09-20"))
syn_box_ids <- paste0("hb", seq_len(3L))
syn_box <- data.frame(
  game_id                  = rep(syn_box_ids, each = 2L),
  season                   = rep(2026L, 6L),
  game_date                = rep(syn_hold_dates, each = 2L),
  team_short_display_name  = rep(c("Aces", "Lynx"), 3L),
  team_home_away           = rep(c("home", "away"), 3L),
  team_score               = rep(c(84L, 78L), 3L),
  opponent_team_score      = rep(c(78L, 84L), 3L),
  stringsAsFactors         = FALSE
)

syn_hold <- rbind(
  data.frame(
    model = "Logistic Regression", game_id = syn_box_ids[-1L], season = 2026L,
    game_date = syn_hold_dates[-1L], home_team = "Aces", away_team = "Lynx",
    target_home_win = c(1L, 0L), home_win_prob = c(0.62, 0.44), stringsAsFactors = FALSE
  ),
  data.frame(
    model = "Random Forest", game_id = syn_box_ids[-1L], season = 2026L,
    game_date = syn_hold_dates[-1L], home_team = "Aces", away_team = "Lynx",
    target_home_win = c(1L, 0L), home_win_prob = c(0.58, 0.51), stringsAsFactors = FALSE
  ),
  data.frame(
    model = "XGBoost", game_id = syn_box_ids[-1L], season = 2026L,
    game_date = syn_hold_dates[-1L], home_team = "Aces", away_team = "Lynx",
    target_home_win = c(1L, 0L), home_win_prob = c(0.55, 0.48), stringsAsFactors = FALSE
  )
)

syn_vc <- build_wnba_variant_comparison(
  calib_df           = syn_cal,
  ml_cv_obj          = syn_mlcv,
  hyperparam_obj     = syn_hyp,
  holdout_pergame_df = syn_hold,
  box_df             = syn_box,
  window_size        = 12L,
  hca                = 2.40,
  sigma              = 14.0,
  generated_at       = "2026-12-05T00:00:00Z"
)

ok("build_wnba_variant_comparison emits two distinct populations",
   length(syn_vc$populations) == 2L &&
     identical(syn_vc$populations[[1]]$id, "loso_2019_2026") &&
     identical(syn_vc$populations[[2]]$id, "holdout_2026"))

sp1 <- syn_vc$populations[[1]]
ta_row <- sp1$variants[[4]]
ok("LOSO population grades 4 games across seasons and treats Track A 0-margin as home forecast",
   identical(sp1$games, 4L) &&
     length(sp1$variants) == 4L &&
     identical(sp1$variants[[1]]$provenance, "production") &&
     identical(ta_row$id, "track_a_margin_loso") &&
     identical(ta_row$classification$matrix$tp + ta_row$classification$matrix$fp, 4L) &&
     identical(vapply(sp1$variants[[1]]$classification$breakdowns$period, `[[`, "", "label"), c("2025", "2026")))

sp2 <- syn_vc$populations[[2]]
ok("2026 holdout population grades production + 3 benchmark models with month periods",
   identical(sp2$games, 2L) &&
     length(sp2$variants) == 4L &&
     identical(sp2$variants[[1]]$provenance, "production") &&
     identical(vapply(sp2$variants[[1]]$classification$breakdowns$period, `[[`, "", "label"), c("May 2026", "Sep 2026")))

all_syn_ids <- unlist(lapply(syn_vc$populations, function(pp) vapply(pp$variants, `[[`, "", "id")))
ok("all variant ids across both WNBA populations are unique", anyDuplicated(all_syn_ids) == 0L)

bad_mlcv <- syn_mlcv
bad_mlcv$baseline_oof_table <- bad_mlcv$baseline_oof_table[seq_len(3L), , drop = FALSE]
ok("missing LOSO variant game_id stops build_wnba_variant_comparison",
   assert_error(
     build_wnba_variant_comparison(syn_cal, bad_mlcv, syn_hyp, syn_hold, syn_box),
     "not graded on the production games"
   ))

cache_paths <- c(
  file.path(.repo_root, "cache", "model_calibration_input.rds"),
  file.path(.repo_root, "cache", "ml_benchmark_cv_results.rds"),
  file.path(.repo_root, "cache", "hyperparam_backtest_phase2_results.rds"),
  file.path(.repo_root, "cache", "model_benchmark_pergame.rds"),
  file.path(.repo_root, "data", "box_scores_cache.rds")
)
if (all(file.exists(cache_paths))) {
  cal_real <- readRDS(cache_paths[1])
  bg_real <- readRDS(cache_paths[4])
  real_vc <- build_wnba_variant_comparison(
    calib_df           = cal_real,
    ml_cv_obj          = readRDS(cache_paths[2]),
    hyperparam_obj     = readRDS(cache_paths[3]),
    holdout_pergame_df = bg_real,
    box_df             = readRDS(cache_paths[5]),
    window_size        = 12L,
    hca                = 2.40,
    sigma              = 14.0,
    generated_at       = "2026-12-05T00:00:00Z"
  )
  rp1 <- real_vc$populations[[1]]
  rp2 <- real_vc$populations[[2]]
  cal_acc <- round(mean((cal_real$.pred_Win >= 0.5) == (cal_real$target_home_win == "Win")), 4)
  ok("real cache LOSO population has 1,902 games matching calibration accuracy",
     identical(rp1$games, 1902L) && near_eq(rp1$variants[[1]]$classification$metrics$accuracy, cal_acc, tol = 1e-4))
  lr_real <- bg_real[bg_real$model == "Logistic Regression", ]
  rf_real <- bg_real[bg_real$model == "Random Forest", ]
  xg_real <- bg_real[bg_real$model == "XGBoost", ]
  acc_of <- function(df) round(mean((df$home_win_prob >= 0.5) == (df$target_home_win == 1L)), 4)
  ok("real cache holdout population has 345 games matching 3-model accuracies",
     identical(rp2$games, 345L) &&
       near_eq(rp2$variants[[2]]$classification$metrics$accuracy, acc_of(lr_real), tol = 1e-4) &&
       near_eq(rp2$variants[[3]]$classification$metrics$accuracy, acc_of(rf_real), tol = 1e-4) &&
       near_eq(rp2$variants[[4]]$classification$metrics$accuracy, acc_of(xg_real), tol = 1e-4))
}

cat(sprintf("\n%d checks, %d failure(s).\n", n_checks, n_fail))
if (n_fail > 0L) quit(status = 1L)
