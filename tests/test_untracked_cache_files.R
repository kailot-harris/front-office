# ==============================================================================
# tests/test_untracked_cache_files.R - nine cache/ files that are no longer committed
# (NFL_analytics#450): eight outputs of research scripts that were removed from the repo long
# ago (nothing reads or can rebuild them) and cache/participation_features.rds, which
# tools/participation_features.R builds by hand for tools/model_backtest_harness.R.
# Offline, base R; writes only to tempdir(). The table in part 3 is SYNTHETIC (built here).
#   1. none of the nine is tracked, and .gitignore names each exactly
#   2. no tracked file reads any of the eight; config.R's two comments say they are gone
#   3. the backtest harness stops with a clear message when the features file is missing
# Run: Rscript tests/test_untracked_cache_files.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
skip <- function(label, why) cat(sprintf("[SKIP] %s -- %s\n", label, why))
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
source("config.R")

# File names only: nothing in this repo reads these files any more.
REMOVED <- c("market_blend_weight_derivation.rds", "market_blend_weight_sharpe_derivation.rds",
             "longshot_odds_cap_derivation.rds", "min_sample_games_for_stake_derivation.rds",
             "market_disagreement_features.rds", "qb_backup_market_bias_verification.rds",
             "qb_backup_market_bias_gated_verification.rds", "participation_sharpe_investigation.rds")
FEATURES <- "participation_features.rds"
UNTRACKED <- file.path("cache", c(REMOVED, FEATURES))

# ---- 1. not tracked, and ignored ---------------------------------------------------------
ignore_lines <- trimws(readLines(".gitignore", warn = FALSE))
ok("UC-01 .gitignore names all nine files exactly (no wider pattern)",
   all(UNTRACKED %in% ignore_lines), paste(setdiff(UNTRACKED, ignore_lines), collapse = ", "))

git <- function(args) suppressWarnings(system2("git", args, stdout = TRUE, stderr = FALSE))
in_git <- identical(tryCatch(git(c("rev-parse", "--is-inside-work-tree"))[1], error = function(e) NA_character_), "true")
if (in_git) {
  tracked <- git(c("ls-files", "--", UNTRACKED))
  ok("UC-03 git tracks none of the nine", length(tracked) == 0L, paste(tracked, collapse = ", "))
  # "-v" prints "<file>:<line>:<pattern>\t<path>": each must be ignored by its own exact line.
  verbose <- git(c("check-ignore", "-v", "--no-index", "--", UNTRACKED))
  by_exact <- vapply(UNTRACKED, function(p) any(endsWith(verbose, paste0(":", p, "\t", p))), logical(1))
  ok("UC-04 git ignores each of the nine, each by its own exact line", all(by_exact),
     paste(UNTRACKED[!by_exact], collapse = ", "))
  others <- git(c("ls-files", "--", "cache"))
  ok("UC-05 the other committed cache/ files are still tracked",
     all(c("cache/model_comparison_backtest.rds", "cache/model_comparison_pergame.rds", "cache/elo_k_derivation.rds") %in% others))
} else {
  skip("UC-03..UC-05", "not inside a git work tree")
}

# ---- 2. nothing reads the eight removed files --------------------------------------------
this_file <- "tests/test_untracked_cache_files.R"
stems <- sub("\\.rds$", "", REMOVED)
if (in_git) {
  hits <- unlist(lapply(stems, function(s) git(c("grep", "-n", "-I", "-F", "-e", s, "--", ".", ":!web/public/data"))))
  hits <- hits[!grepl(sprintf("^(\\.gitignore|%s):", this_file), hits)]
  code_hits <- hits[!grepl("^config\\.R:[0-9]+:\\s*#", hits)]
  ok("UC-06 no tracked file names any of the eight, apart from comments in config.R",
     length(code_hits) == 0L, paste(utils::head(code_hits, 3), collapse = " | "))
} else {
  skip("UC-06", "not inside a git work tree")
}
cfg <- readLines("config.R", warn = FALSE)
for (s in stems) {
  at <- grep(s, cfg, fixed = TRUE)
  if (length(at) == 0L) next
  near <- unlist(lapply(at, function(i) cfg[i:min(length(cfg), i + 3L)]))
  ok(sprintf("UC-07 config.R says %s.rds is no longer committed", s),
     all(grepl("^\\s*#", cfg[at])) && any(grepl("no longer committed", near, fixed = TRUE)))
}
ok("UC-08 config.R still defines CACHE_PARTICIPATION_FEATURES under cache/",
   identical(basename(CACHE_PARTICIPATION_FEATURES), FEATURES) &&
     identical(basename(dirname(CACHE_PARTICIPATION_FEATURES)), "cache"))

# ---- 3. the backtest harness and the features file ---------------------------------------
source(file.path("tools", "ridge_participation_model.R"))
ok("UC-10 read_participation_features() exists", exists("read_participation_features", mode = "function"))
if (exists("read_participation_features", mode = "function")) {
  tmp_dir <- tempfile("uc_"); dir.create(tmp_dir)
  missing_path <- file.path(tmp_dir, "absent.rds")
  err <- tryCatch(read_participation_features(missing_path), error = function(e) e)
  msg <- if (inherits(err, "error")) conditionMessage(err) else ""
  ok("UC-11 a missing features file is an error, not a silent run without the features", inherits(err, "error"))
  ok("UC-12 the error says the file is not committed and how to build it",
     grepl("not committed", msg, fixed = TRUE) && grepl("tools/participation_features.R", msg, fixed = TRUE), msg)
  synthetic <- data.frame(team = c("AAA", "BBB"), game_date = c("2020-09-13", "2020-09-20"),
                          season = 2020L, stringsAsFactors = FALSE)  # SYNTHETIC rows
  good <- file.path(tmp_dir, "features.rds"); saveRDS(synthetic, good)
  got <- tryCatch(read_participation_features(good), error = function(e) e)
  ok("UC-13 a present file is read and game_date comes back as a Date",
     is.data.frame(got) && nrow(got) == 2L && inherits(got$game_date, "Date"))
  writeBin(charToRaw("not an rds file"), good)
  bad <- tryCatch(read_participation_features(good), error = function(e) e)
  ok("UC-14 an unreadable file is an error that names the rebuild script",
     inherits(bad, "error") && grepl("tools/participation_features.R", conditionMessage(bad), fixed = TRUE))
  saveRDS(list(a = 1), good)
  notdf <- tryCatch(read_participation_features(good), error = function(e) e)
  ok("UC-15 a file that is not a table with team and game_date is an error", inherits(notdf, "error"))
  unlink(tmp_dir, recursive = TRUE)
} else {
  for (i in 11:15) ok(sprintf("UC-%d read_participation_features() behaviour", i), FALSE, "function missing")
}
harness <- readLines(file.path("tools", "model_backtest_harness.R"), warn = FALSE)
h_code <- harness[!grepl("^\\s*#", harness)]
ok("UC-16 the harness loads the features through read_participation_features()",
   any(grepl("read_participation_features\\(\\s*CACHE_PARTICIPATION_FEATURES\\s*\\)", h_code)))
ok("UC-17 the harness has no branch that runs on without the features file",
   !any(grepl("file\\.exists\\(\\s*CACHE_PARTICIPATION_FEATURES", h_code)) &&
     !any(grepl("impute to 0 for every game", h_code, fixed = TRUE)))
tool <- readLines(file.path("tools", "participation_features.R"), warn = FALSE)
t_code <- tool[!grepl("^\\s*#", tool)]
ok("UC-18 tools/participation_features.R writes the features file through write_rds_atomic()",
   any(grepl("write_rds_atomic\\(\\s*features\\s*,\\s*CACHE_PARTICIPATION_FEATURES\\s*\\)", t_code)) &&
     !any(grepl("saveRDS\\([^)]*CACHE_PARTICIPATION_FEATURES\\s*\\)", t_code)))

cat(sprintf("\n%s: %d failure(s)\n", if (failures == 0L) "PASS" else "FAIL", failures))
if (failures > 0L) quit(status = 1L)
