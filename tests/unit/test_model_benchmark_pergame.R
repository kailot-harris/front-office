# ==============================================================================
# test_model_benchmark_pergame.R - Base-R tests for WNBA#293 per-game holdout
# (runs cleanly via Rscript without testthat, matching WNBA CI's run-tests.R)
# ==============================================================================

.repo_root <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  cur <- if (length(f) == 1L && nzchar(f)) dirname(normalizePath(f, winslash = "/", mustWork = FALSE)) else getwd()
  while (!file.exists(file.path(cur, "config.R")) && dirname(cur) != cur) {
    cur <- dirname(cur)
  }
  if (!file.exists(file.path(cur, "config.R"))) {
    stop("Cannot locate project root", call. = FALSE)
  }
  cur
})

source(file.path(.repo_root, "classification_metrics.R"))
source(file.path(.repo_root, "variant_comparison.R"))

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

builder_src <- paste(readLines(file.path(.repo_root, "tools", "build_model_benchmark_cache.R"), warn = FALSE), collapse = "\n")
ok("build_model_benchmark_cache.R is no longer marked ORPHANED PRODUCER",
   !grepl("ORPHANED PRODUCER", builder_src, fixed = TRUE))
ok("build_model_benchmark_cache.R references cache/model_benchmark_pergame.rds",
   grepl("model_benchmark_pergame\\.rds", builder_src))

pg_path <- file.path(.repo_root, "cache", "model_benchmark_pergame.rds")
ok("cache/model_benchmark_pergame.rds exists on disk", file.exists(pg_path))

pg <- readRDS(pg_path)
req_cols <- c("model", "game_id", "season", "game_date", "home_team", "away_team",
              "target_home_win", "home_win_prob")
ok("per-game cache contains all 8 required columns", all(req_cols %in% names(pg)))

expected_models <- c("Logistic Regression", "Random Forest", "XGBoost")
models_found <- unique(as.character(pg$model))
ok("per-game cache covers all 3 benchmark models", setequal(models_found, expected_models) && length(models_found) == 3L)

ref <- pg[pg$model == expected_models[[1]], , drop = FALSE]
ref_ids <- as.character(ref$game_id)
ok("per-model holdout game_id list has no duplicates and > 300 games",
   length(ref_ids) > 300L && anyDuplicated(ref_ids) == 0L)

all_same_ids <- TRUE
all_finite_probs <- TRUE
all_valid_y <- TRUE
for (m in expected_models) {
  sub <- pg[pg$model == m, , drop = FALSE]
  ids <- as.character(sub$game_id)
  if (!setequal(ids, ref_ids) || length(ids) != length(ref_ids) || anyDuplicated(ids) > 0L) {
    all_same_ids <- FALSE
  }
  p <- as.numeric(sub$home_win_prob)
  if (any(!is.finite(p)) || any(p < 0 | p > 1)) {
    all_finite_probs <- FALSE
  }
  y <- as.integer(sub$target_home_win)
  if (any(is.na(y)) || !all(y %in% c(0L, 1L))) {
    all_valid_y <- FALSE
  }
}
ok("all 3 models cover the identical game_id set", all_same_ids)
ok("all home_win_prob values are finite probabilities in [0, 1]", all_finite_probs)
ok("all target_home_win values are binary 0L/1L", all_valid_y)

# Verify compute_variant_comparison() grades all 3 benchmark models cleanly
ord <- order(as.Date(ref$game_date), as.character(ref$game_id))
ref_ord <- ref[ord, , drop = FALSE]
prod_rows <- data.frame(
  game_id   = as.character(ref_ord$game_id),
  p_home    = as.numeric(ref_ord$home_win_prob),
  home_won  = as.integer(ref_ord$target_home_win),
  home_team = as.character(ref_ord$home_team),
  away_team = as.character(ref_ord$away_team),
  period    = format(as.Date(ref_ord$game_date), "%b %Y"),
  stringsAsFactors = FALSE
)
variants <- lapply(expected_models[-1], function(m) {
  sub <- pg[pg$model == m, , drop = FALSE]
  list(id = tolower(gsub("[^a-zA-Z0-9]+", "_", m)), name = m, family = NULL,
       provenance = "research_backtest", game_id = sub$game_id, p_home = sub$home_win_prob)
})
vc <- compute_variant_comparison(
  variants, prod_rows,
  list(id = "bench", label = "Benchmark holdout", note = NA_character_),
  list(id = "logistic_regression", name = "Logistic Regression", family = NULL)
)
ok("compute_variant_comparison grades all 3 holdout models cleanly on identical games",
   identical(vc$games, nrow(ref_ord)) && length(vc$variants) == 3L &&
     all(vapply(vc$variants, function(v) identical(v$classification$games, nrow(ref_ord)), logical(1))))

cat(sprintf("\n%d checks, %d failure(s).\n", n_checks, n_fail))
if (n_fail > 0L) quit(status = 1L)
