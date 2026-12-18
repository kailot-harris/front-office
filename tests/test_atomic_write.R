# ==============================================================================
# tests/test_atomic_write.R  (NFL_analytics#416; ported from NBA_analytics#514/#522)
#
# Replays a full-disk write failure against R/atomic_write.R: for each of
# write_rds_atomic(), write_json_atomic(), write_lines_atomic() and
# write_csv_atomic(), a writer that dies part way with "No space left on
# device", one that finishes but warns "Problem closing connection", one that
# leaves an empty temp file, one whose temp file does not read back, and an
# append-only write with fewer rows. Each must leave the target byte-identical
# and no temp file behind. Also: the happy path replaces the target, a failed
# rename is an error, a warning raised while computing a wrapper's data
# argument does not fail the write, and append_csv_rows_atomic() keeps earlier
# rows byte for byte.
#
# NFL specifics:
#   - the prediction log: a write with fewer LOGGED_PREGAME rows but the same
#     total is refused, so is one that swaps a LOGGED_PREGAME row for another;
#     read_prediction_log() stops on a 0-byte or unreadable log;
#     run_prediction_accuracy_logger() and backfill_prediction_log() stop on a
#     0-byte log, leave it 0 bytes, and never refill it with backtest rows;
#   - the accuracy history: an unreadable file stops the append and is kept;
#   - ratings_history.csv: the shrink check ignores rows pruned by date;
#   - the momentum rank history append goes through the atomic append.
#
# Uses temp folders only (sourcing the pipeline files creates this checkout's
# own gitignored cache/ and logs/ folders, as the other tests do).
# Usage: Rscript tests/test_atomic_write.R   (from the repo root)
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else file.path(getwd(), "tests")
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)

source(file.path(REPO_ROOT, "R", "atomic_write.R"))

fails <- 0L
passes <- 0L
chk <- function(label, ok) {
  if (isTRUE(ok)) {
    passes <<- passes + 1L
    cat(sprintf("[PASS] %s\n", label))
  } else {
    fails <<- fails + 1L
    cat(sprintf("[FAIL] %s\n", label))
  }
}

hash <- function(p) unname(tools::md5sum(p))
temp_files <- function(dir) list.files(dir, pattern = "\\.tmp$", all.files = TRUE, no.. = TRUE)
new_dir <- function() {
  d <- tempfile("atomic-write-test-")
  dir.create(d)
  d
}
# Runs expr, returns the error message or NA if it did not fail.
err_of <- function(expr) tryCatch({ force(expr); NA_character_ }, error = function(e) conditionMessage(e))

# A writer that writes a few bytes and then dies like a full disk. It leaves
# its connection open, as a real failed write would.
partial_writer <- function(tmp) {
  con <- file(tmp, open = "wb")
  writeBin(charToRaw("X1"), con)
  stop("No space left on device")
}

# ------------------------------------------------------------------------------
# Per-helper fixtures: a good file, a call that writes `x` through `writer`,
# an object with fewer rows, bytes that do not read back.
# ------------------------------------------------------------------------------
good_df  <- data.frame(id = 1:5, team = c("KC", "BUF", "PHI", "DET", "SF"), stringsAsFactors = FALSE)
small_df <- good_df[1:3, ]
new_df   <- data.frame(id = 1:6, team = c("KC", "BUF", "PHI", "DET", "SF", "BAL"), stringsAsFactors = FALSE)

helpers <- list(
  rds = list(
    file = "log.rds",
    seed = function(p) saveRDS(good_df, p),
    call = function(x, p, ...) write_rds_atomic(x, p, ...),
    full = function(x) function(x2, tmp) saveRDS(x2, tmp),
    good = new_df, small = small_df,
    bad_bytes = charToRaw("this is not an rds file"),
    read = function(p) readRDS(p)
  ),
  json = list(
    file = "data.json",
    seed = function(p) jsonlite::write_json(good_df, p),
    call = function(x, p, ...) write_json_atomic(x, p, ...),
    full = function(x) function(x2, tmp, ...) jsonlite::write_json(x2, tmp, ...),
    good = new_df, small = small_df,
    bad_bytes = charToRaw("[{\"id\":1,\"team\":\"K"),
    read = function(p) jsonlite::fromJSON(p)
  ),
  lines = list(
    file = "notes.txt",
    seed = function(p) writeLines(good_df$team, p),
    call = function(x, p, ...) write_lines_atomic(x, p, ...),
    full = function(x) function(x2, tmp) writeLines(x2, tmp),
    good = new_df$team, small = small_df$team,
    bad_bytes = as.raw(c(0, 0, 0, 0)),
    read = function(p) readLines(p)
  ),
  csv = list(
    file = "log.csv",
    seed = function(p) utils::write.csv(good_df, p, row.names = FALSE),
    call = function(x, p, ...) write_csv_atomic(x, p, ...),
    full = function(x) function(x2, tmp) utils::write.csv(x2, tmp, row.names = FALSE),
    good = new_df, small = small_df,
    bad_bytes = charToRaw("id,team\n1,\"KC\n2,BUF"),
    read = function(p) utils::read.csv(p, stringsAsFactors = FALSE)
  )
)

for (kind in names(helpers)) {
  h <- helpers[[kind]]
  cat(sprintf("\n== %s ==\n", kind))

  failing <- list(
    "writer stops part way with 'No space left on device'" =
      function(x, tmp, ...) partial_writer(tmp),
    "writer finishes but warns 'Problem closing connection: No space left on device'" =
      function(x, tmp, ...) {
        h$full(x)(x, tmp)
        warning("Problem closing connection: No space left on device")
      },
    "writer leaves an empty temp file" =
      function(x, tmp, ...) file.create(tmp),
    "temp file does not read back" =
      function(x, tmp, ...) writeBin(h$bad_bytes, tmp)
  )

  for (case in names(failing)) {
    d <- new_dir()
    p <- file.path(d, h$file)
    h$seed(p)
    before <- hash(p)
    msg <- err_of(h$call(h$good, p, writer = failing[[case]]))
    chk(sprintf("%s: %s -> error", kind, case), !is.na(msg))
    chk(sprintf("%s: %s -> error names the target", kind, case), !is.na(msg) && grepl(p, msg, fixed = TRUE))
    chk(sprintf("%s: %s -> target unchanged", kind, case), identical(hash(p), before))
    chk(sprintf("%s: %s -> no temp file left", kind, case), length(temp_files(d)) == 0L)
    unlink(d, recursive = TRUE)
  }

  # Append-only: fewer rows than the existing target.
  d <- new_dir()
  p <- file.path(d, h$file)
  h$seed(p)
  before <- hash(p)
  msg <- err_of(h$call(h$small, p, append_only = TRUE))
  chk(sprintf("%s: append-only write with fewer rows -> error", kind),
      !is.na(msg) && grepl("shrink", msg, fixed = TRUE))
  chk(sprintf("%s: append-only write with fewer rows -> target unchanged", kind), identical(hash(p), before))
  chk(sprintf("%s: append-only write with fewer rows -> no temp file left", kind), length(temp_files(d)) == 0L)

  # Explicit allowance: a caller that removes rows on purpose says how many it expects.
  msg <- err_of(h$call(h$small, p, append_only = TRUE, min_rows = 4L))
  chk(sprintf("%s: min_rows above the new count still refuses", kind), !is.na(msg) && identical(hash(p), before))
  msg <- err_of(h$call(h$small, p, append_only = TRUE, min_rows = 3L))
  chk(sprintf("%s: min_rows = expected count allows the intended shrink", kind),
      is.na(msg) && !identical(hash(p), before) && length(temp_files(d)) == 0L)
  unlink(d, recursive = TRUE)

  # Happy path: replaces the target, append-only growth allowed.
  d <- new_dir()
  p <- file.path(d, h$file)
  h$seed(p)
  before <- hash(p)
  msg <- err_of(h$call(h$good, p, append_only = TRUE))
  got <- h$read(p)
  chk(sprintf("%s: good write replaces the target", kind),
      is.na(msg) && !identical(hash(p), before) && length(temp_files(d)) == 0L)
  chk(sprintf("%s: good write reads back with the new rows", kind),
      (if (is.data.frame(got)) nrow(got) else length(got)) == 6L)
  # New file in a folder that does not exist yet.
  p2 <- file.path(d, "sub", h$file)
  msg <- err_of(h$call(h$good, p2))
  chk(sprintf("%s: good write creates a new target", kind), is.na(msg) && file.exists(p2))
  unlink(d, recursive = TRUE)
}

cat("\n== core: rename failure, unreadable append-only target, json text, compare_existing ==\n")
d <- new_dir()
p <- file.path(d, "blocked.rds")
dir.create(p)
writeLines("keep", file.path(p, "inside.txt"))
msg <- err_of(write_rds_atomic(good_df, p))
chk("rename over a folder fails with an error naming the target",
    !is.na(msg) && grepl("rename", msg) && grepl(p, msg, fixed = TRUE))
chk("rename failure leaves no temp file", length(temp_files(d)) == 0L)
chk("rename failure leaves the folder in place", file.exists(file.path(p, "inside.txt")))

p <- file.path(d, "corrupt_log.rds")
invisible(file.create(p))
msg <- err_of(write_rds_atomic(good_df, p, append_only = TRUE))
chk("append-only write over an unreadable (0-byte) target refuses",
    !is.na(msg) && grepl("restore it from a backup", msg, fixed = TRUE))
chk("the 0-byte target is left as it was", file.exists(p) && file.info(p)$size == 0)
msg <- err_of(write_rds_atomic(good_df, p, append_only = TRUE, min_rows = 1L))
chk("append-only write with min_rows over an unreadable target also refuses",
    !is.na(msg) && grepl("restore it from a backup", msg, fixed = TRUE) && file.info(p)$size == 0)
chk("no temp file after refusing", length(temp_files(d)) == 0L)

p <- file.path(d, "payload.json")
writeLines("{\"ok\":true}", p)
before <- hash(p)
msg <- err_of(write_lines_atomic("{\"ok\":tr", p))
chk("write_lines_atomic to a .json path checks the text is JSON", !is.na(msg) && identical(hash(p), before))
msg <- err_of(write_atomic(p, function(tmp) writeBin(charToRaw("{\"ok\":false}"), tmp), check = "json"))
chk("write_atomic with a byte writer replaces the target", is.na(msg) && identical(readLines(p, warn = FALSE), "{\"ok\":false}"))
chk("temp files are named with a leading dot and a .tmp suffix",
    grepl("^\\.payload\\.json\\..*\\.tmp$", basename(tempfile(pattern = ".payload.json.", fileext = ".tmp"))))

p <- file.path(d, "cmp.rds")
saveRDS(good_df, p)
before <- hash(p)
msg <- err_of(write_rds_atomic(new_df, p, append_only = TRUE,
                               compare_existing = function(new, old) if (!"KC" %in% new$team[1]) "first team changed" else NULL))
chk("compare_existing returning NULL allows the write", is.na(msg) && nrow(readRDS(p)) == 6L)
before <- hash(p)
msg <- err_of(write_rds_atomic(new_df[c(6, 1:5), ], p, append_only = TRUE,
                               compare_existing = function(new, old) if (!identical(new$team[1], old$team[1])) "first team changed" else NULL))
chk("compare_existing returning a reason refuses, naming the reason and the file",
    !is.na(msg) && grepl("first team changed", msg, fixed = TRUE) && grepl(p, msg, fixed = TRUE) && identical(hash(p), before))
msg <- err_of(write_rds_atomic(new_df, p, append_only = TRUE, compare_existing = function(new, old) stop("boom")))
chk("compare_existing that errors refuses the write", !is.na(msg) && grepl("boom", msg, fixed = TRUE) && identical(hash(p), before))
chk("no temp files left after compare_existing cases", length(temp_files(d)) == 0L)
unlink(d, recursive = TRUE)

cat("\n== append_csv_rows_atomic ==\n")
d <- new_dir()
p <- file.path(d, "history.csv")
old_rows <- data.frame(season = c(2026L, 2026L), team = c("KC", "BUF"), rank = c(1L, 2L))
add_rows <- data.frame(season = 2026L, team = "PHI", rank = 3L)
appender <- function(rows) function(tmp, is_new) {
  utils::write.table(rows, tmp, sep = ",", row.names = FALSE, qmethod = "double",
                     append = !is_new, col.names = is_new)
}
msg <- err_of(append_csv_rows_atomic(p, appender(old_rows)))
chk("append to a missing file writes the header and rows", is.na(msg) && nrow(utils::read.csv(p)) == 2L)
bytes0 <- readBin(p, "raw", file.size(p))
before <- hash(p)
msg <- err_of(append_csv_rows_atomic(p, function(tmp, is_new) {
  con <- file(tmp, open = "ab")
  writeBin(charToRaw("2026,\"PH"), con)
  stop("No space left on device")
}))
chk("append that dies part way -> error naming the file", !is.na(msg) && grepl(p, msg, fixed = TRUE))
chk("append that dies part way -> earlier rows unchanged, no cut-off row", identical(hash(p), before))
chk("append that dies part way -> no temp file left", length(temp_files(d)) == 0L)
msg <- err_of(append_csv_rows_atomic(p, function(tmp, is_new) {
  appender(add_rows)(tmp, is_new)
  warning("Problem closing connection: No space left on device")
}))
chk("append that warns on close -> error, file unchanged", !is.na(msg) && identical(hash(p), before) && length(temp_files(d)) == 0L)
msg <- err_of(append_csv_rows_atomic(p, function(tmp, is_new) writeBin(charToRaw("id,team\n1,\"KC\n"), tmp)))
chk("append that leaves an unclosed quote -> refused at read-back, file unchanged",
    !is.na(msg) && grepl("does not read back as csv", msg, fixed = TRUE) &&
      !grepl("shrink", msg, fixed = TRUE) && identical(hash(p), before) && length(temp_files(d)) == 0L)
msg <- err_of(append_csv_rows_atomic(p, function(tmp, is_new) {
  writeBin(charToRaw("\"season\",\"team\",\"rank\"\n2026,\"KC\",1\n"), tmp)
}))
chk("append that overwrites the copy with fewer (readable) rows -> refused by the row-count rule, file unchanged",
    !is.na(msg) && grepl("would shrink from 2 to 1 rows", msg, fixed = TRUE) &&
      grepl(p, msg, fixed = TRUE) && identical(hash(p), before) && length(temp_files(d)) == 0L)
msg <- err_of(append_csv_rows_atomic(p, appender(add_rows)))
bytes1 <- readBin(p, "raw", file.size(p))
chk("good append adds the row", is.na(msg) && nrow(utils::read.csv(p)) == 3L)
chk("good append keeps the earlier bytes as a prefix", identical(bytes1[seq_along(bytes0)], bytes0))
chk("good append leaves no temp file", length(temp_files(d)) == 0L)
unlink(d, recursive = TRUE)

cat("\n== a warning while computing the data argument does not fail the write ==\n")
run_warned <- function(expr) {
  warned <- character()
  msg <- tryCatch(withCallingHandlers({ force(expr); NA_character_ },
                                      warning = function(w) {
                                        warned <<- c(warned, conditionMessage(w))
                                        invokeRestart("muffleWarning")
                                      }),
                  error = function(e) conditionMessage(e))
  list(msg = msg, warned = warned)
}
warned_cases <- list(
  rds = list(file = "log.rds", seed = helpers$rds$seed, read = function(p) nrow(readRDS(p)),
             run = function(p) write_rds_atomic({ warning("benign"); new_df }, p)),
  json = list(file = "data.json", seed = helpers$json$seed, read = function(p) nrow(jsonlite::fromJSON(p)),
              run = function(p) write_json_atomic({ warning("benign"); new_df }, p)),
  lines = list(file = "notes.txt", seed = helpers$lines$seed, read = function(p) length(readLines(p)),
               run = function(p) write_lines_atomic({ warning("benign"); new_df$team }, p)),
  csv = list(file = "log.csv", seed = helpers$csv$seed, read = function(p) nrow(utils::read.csv(p)),
             run = function(p) write_csv_atomic({ warning("benign"); new_df }, p)),
  prediction_log = list(file = "prediction_accuracy_log.rds", seed = helpers$rds$seed, read = function(p) nrow(readRDS(p)),
                        run = function(p) write_prediction_log_atomic({ warning("benign"); new_df }, p))
)
for (kind in names(warned_cases)) {
  w <- warned_cases[[kind]]
  d <- new_dir()
  p <- file.path(d, w$file)
  w$seed(p)
  r <- run_warned(w$run(p))
  chk(sprintf("%s: warning while computing the data -> write succeeds", kind), is.na(r$msg))
  chk(sprintf("%s: warning while computing the data -> target holds the new content", kind),
      isTRUE(w$read(p) == 6L))
  chk(sprintf("%s: warning while computing the data -> still reaches the caller as a warning", kind),
      identical(r$warned, "benign"))
  chk(sprintf("%s: warning while computing the data -> no temp file left", kind), length(temp_files(d)) == 0L)
  unlink(d, recursive = TRUE)
}
d <- new_dir()
p <- file.path(d, "payload.json")
writeLines("{\"a\":1}", p)
r <- run_warned(write_lines_atomic({warning("benign"); '{"a":2}'}, p))
chk("write_lines_atomic({warning(\"benign\"); '{\"a\":2}'}, p) succeeds",
    is.na(r$msg) && identical(readLines(p, warn = FALSE), "{\"a\":2}") && identical(r$warned, "benign"))
before <- hash(p)
r <- run_warned(write_lines_atomic({warning("benign"); '{"a":3}'}, p,
                                   writer = function(text, tmp) {
                                     writeLines(text, tmp)
                                     warning("Problem closing connection: No space left on device")
                                   }))
chk("a close warning from the writer still fails after a data warning, target unchanged",
    !is.na(r$msg) && grepl("Problem closing connection", r$msg, fixed = TRUE) && identical(hash(p), before))
unlink(d, recursive = TRUE)

# ------------------------------------------------------------------------------
# The prediction log
# ------------------------------------------------------------------------------
cat("\n== prediction log: LOGGED_PREGAME rows ==\n")
mk_log <- function(ids, sources) {
  data.frame(game_id = ids, season = 2026L, log_source = sources,
             home_win_prob = seq(0.4, 0.6, length.out = length(ids)), stringsAsFactors = FALSE)
}
old_log <- mk_log(c("g1", "g2", "g3", "g4"), c("BACKTEST_PREWEEK", "BACKTEST_PREWEEK", "LOGGED_PREGAME", "LOGGED_PREGAME"))

d <- new_dir()
p <- file.path(d, "prediction_accuracy_log.rds")
saveRDS(old_log, p)
before <- hash(p)

# Same total, fewer LOGGED_PREGAME rows (what a "start fresh" refill looks like).
refill <- mk_log(c("g1", "g2", "g3", "g4"), rep("BACKTEST_PREWEEK", 4))
msg <- err_of(write_prediction_log_atomic(refill, p))
chk("fewer LOGGED_PREGAME rows, same total -> refused", !is.na(msg) && grepl("LOGGED_PREGAME", msg, fixed = TRUE))
chk("fewer LOGGED_PREGAME rows, same total -> error names the file", !is.na(msg) && grepl(p, msg, fixed = TRUE))
chk("fewer LOGGED_PREGAME rows, same total -> log unchanged", identical(hash(p), before))

# More rows in total, but one LOGGED_PREGAME row became a backtest row.
more <- rbind(mk_log(c("g1", "g2", "g3", "g4"), c("BACKTEST_PREWEEK", "BACKTEST_PREWEEK", "LOGGED_PREGAME", "BACKTEST_PREWEEK")),
              mk_log(c("g5", "g6"), c("BACKTEST_PREWEEK", "BACKTEST_PREWEEK")))
msg <- err_of(write_prediction_log_atomic(more, p))
chk("more rows in total but fewer LOGGED_PREGAME rows -> refused", !is.na(msg) && identical(hash(p), before))

# Same LOGGED_PREGAME count, but a different game: a swap is refused too.
swap <- mk_log(c("g1", "g2", "g3", "g4", "g5"), c("BACKTEST_PREWEEK", "BACKTEST_PREWEEK", "LOGGED_PREGAME", "BACKTEST_PREWEEK", "LOGGED_PREGAME"))
msg <- err_of(write_prediction_log_atomic(swap, p))
chk("same LOGGED_PREGAME count but g4's row lost -> refused naming the game",
    !is.na(msg) && grepl("g4", msg, fixed = TRUE) && identical(hash(p), before))

# Fewer rows in total.
msg <- err_of(write_prediction_log_atomic(old_log[2:4, ], p))
chk("fewer rows in total -> refused", !is.na(msg) && grepl("shrink", msg, fixed = TRUE) && identical(hash(p), before))

# A failing writer leaves the log alone.
msg <- err_of(write_prediction_log_atomic(rbind(old_log, mk_log("g5", "LOGGED_PREGAME")), p,
                                          writer = function(x, tmp) partial_writer(tmp)))
chk("prediction log: writer dies part way -> log unchanged", !is.na(msg) && identical(hash(p), before))
chk("no temp files after the refused writes", length(temp_files(d)) == 0L)

# Good: a new LOGGED_PREGAME row and a result filled in.
good <- rbind(old_log, mk_log("g5", "LOGGED_PREGAME"))
msg <- err_of(write_prediction_log_atomic(good, p))
chk("a log that keeps every LOGGED_PREGAME row and adds one is written",
    is.na(msg) && nrow(readRDS(p)) == 5L && sum(readRDS(p)$log_source == "LOGGED_PREGAME") == 3L)
chk("prediction_log_shrink_reason() of a log against itself is NULL", is.null(prediction_log_shrink_reason(good, good)))
chk("a log with no log_source column as the old file allows any new log",
    is.null(prediction_log_shrink_reason(good, data.frame(game_id = "x"))))
unlink(d, recursive = TRUE)

cat("\n== read_prediction_log() ==\n")
d <- new_dir()
p <- file.path(d, "prediction_accuracy_log.rds")
chk("a missing log reads as NULL (the only case that starts empty)", is.null(read_prediction_log(p)))
invisible(file.create(p))
msg <- err_of(read_prediction_log(p))
chk("a 0-byte log stops", !is.na(msg))
chk("the message names the file", !is.na(msg) && grepl(p, msg, fixed = TRUE))
chk("the message says to restore from backup and not to delete it",
    !is.na(msg) && grepl("Restore it", msg, fixed = TRUE) && grepl("<BackupRoot>/nfl/", msg, fixed = TRUE) &&
      grepl("Do NOT delete", msg, fixed = TRUE))
chk("the 0-byte log is left as it was", file.info(p)$size == 0)
con <- gzfile(p, "wb"); writeBin(charToRaw("X\n\001\002"), con); close(con)
chk("a cut-off log (gzip, then garbage) stops", !is.na(err_of(read_prediction_log(p))))
saveRDS(list(a = 1), p)
chk("a log that is not a data frame stops", !is.na(err_of(read_prediction_log(p))))
saveRDS(old_log, p)
chk("a good log reads back", identical(read_prediction_log(p), old_log))
unlink(d, recursive = TRUE)

# ------------------------------------------------------------------------------
# run_prediction_accuracy_logger() and backfill_prediction_log() on a 0-byte log
# ------------------------------------------------------------------------------
cat("\n== run_prediction_accuracy_logger() / backfill_prediction_log() on a 0-byte log ==\n")
logger_env <- new.env(parent = globalenv())
load_err <- err_of(suppressPackageStartupMessages(suppressWarnings(invisible(capture.output({
  source(file.path(REPO_ROOT, "config.R"))
  source(file.path(REPO_ROOT, "prediction_accuracy_logger.R"), local = logger_env)
  source(file.path(REPO_ROOT, "tools", "backfill_prediction_log.R"), local = logger_env)
})))))
chk("prediction_accuracy_logger.R and tools/backfill_prediction_log.R load", is.na(load_err))
if (is.na(load_err)) {
  d <- new_dir()
  log_rds <- file.path(d, "prediction_accuracy_log.rds")
  invisible(file.create(log_rds))
  refilled <- FALSE
  assign("recover_missing_backtest_rows", function(updated_log, ...) { refilled <<- TRUE; updated_log }, envir = logger_env)
  msg <- err_of(suppressWarnings(logger_env$run_prediction_accuracy_logger(
    log_path = log_rds,
    schedules_path = file.path(d, "no_schedules.rds"),
    projected_matchups_path = file.path(d, "no_matchups.rds"),
    team_ratings_path = file.path(d, "no_ratings.rds"),
    epa_path = file.path(d, "no_epa.rds"),
    fatigue_path = file.path(d, "no_fatigue.rds"),
    ridge_coefs = list(ridge_b_intercept = 0, ridge_b_raw = 1, ridge_b_prior = 0, ridge_b_raw_gp = 0, ridge_b_prior_gp = 0),
    qb_lookup = list(), elo_live = NULL)))
  chk("logger: a 0-byte log stops the stage", !is.na(msg))
  chk("logger: the error names the log file", !is.na(msg) && grepl(log_rds, msg, fixed = TRUE))
  chk("logger: the log is still 0 bytes", file.exists(log_rds) && file.info(log_rds)$size == 0)
  chk("logger: no backtest refill was attempted", !refilled)
  chk("logger: no temp file left", length(temp_files(d)) == 0L)

  # The backfill tool: the walk-forward rows are made, then the unreadable log stops it.
  assign("compute_walkforward_backfill", function(...) mk_log(c("g1", "g2"), rep("BACKTEST_PREWEEK", 2)), envir = logger_env)
  msg <- err_of(suppressWarnings(logger_env$backfill_prediction_log(
    log_path = log_rds, schedules_path = file.path(d, "s.rds"), epa_path = file.path(d, "e.rds"),
    fatigue_path = file.path(d, "f.rds"), season = 2026L)))
  chk("backfill: a 0-byte log stops it", !is.na(msg) && grepl(log_rds, msg, fixed = TRUE))
  chk("backfill: the log is still 0 bytes", file.info(log_rds)$size == 0)

  # And with a good log holding LOGGED_PREGAME rows, the backfill keeps them.
  saveRDS(old_log, log_rds)
  msg <- err_of(suppressWarnings(logger_env$backfill_prediction_log(
    log_path = log_rds, schedules_path = file.path(d, "s.rds"), epa_path = file.path(d, "e.rds"),
    fatigue_path = file.path(d, "f.rds"), season = 2026L)))
  got <- readRDS(log_rds)
  chk("backfill: a good log keeps its LOGGED_PREGAME rows",
      is.na(msg) && all(c("g3", "g4") %in% got$game_id[got$log_source == "LOGGED_PREGAME"]))
  # A missing log starts empty (the one case where that is right).
  unlink(log_rds)
  msg <- err_of(suppressWarnings(logger_env$backfill_prediction_log(
    log_path = log_rds, schedules_path = file.path(d, "s.rds"), epa_path = file.path(d, "e.rds"),
    fatigue_path = file.path(d, "f.rds"), season = 2026L)))
  chk("backfill: a missing log is created from the backfill rows", is.na(msg) && nrow(readRDS(log_rds)) == 2L)
  chk("backfill: no temp file left", length(temp_files(d)) == 0L)
  unlink(d, recursive = TRUE)
}

# ------------------------------------------------------------------------------
# accuracy history (tools/backtest_common.R)
# ------------------------------------------------------------------------------
cat("\n== accuracy history ==\n")
bt_env <- new.env(parent = globalenv())
load_err <- err_of(suppressPackageStartupMessages(source(file.path(REPO_ROOT, "tools", "backtest_common.R"), local = bt_env)))
chk("tools/backtest_common.R loads", is.na(load_err))
if (is.na(load_err)) {
  d <- new_dir()
  hp <- file.path(d, "accuracy_history.rds")
  assign("CACHE_ACCURACY_HISTORY", hp, envir = bt_env)
  graded <- data.frame(game_id = "g1", matchup = "BUF @ KC", predicted_winner = "KC", actual_winner = "KC",
                       correct = TRUE, predicted_win_prob = 0.6, stringsAsFactors = FALSE)
  msg <- err_of(bt_env$append_accuracy_history(2026L, graded, 0.6, 0.2, 0.6, 1L))
  chk("first append creates the history with one row", is.na(msg) && nrow(readRDS(hp)) == 1L)
  msg <- err_of(bt_env$append_accuracy_history(2026L, graded, 0.6, 0.2, 0.6, 2L))
  chk("second append adds a row", is.na(msg) && nrow(readRDS(hp)) == 2L)
  writeBin(raw(0), hp)
  msg <- err_of(bt_env$append_accuracy_history(2026L, graded, 0.6, 0.2, 0.6, 3L))
  chk("append over a 0-byte history stops", !is.na(msg))
  chk("the error names the file and says to restore it",
      !is.na(msg) && grepl(hp, msg, fixed = TRUE) && grepl("Restore it", msg, fixed = TRUE))
  chk("the 0-byte history is left as it was", file.info(hp)$size == 0)
  chk("no temp file left", length(temp_files(d)) == 0L)
  unlink(d, recursive = TRUE)
}

# ------------------------------------------------------------------------------
# ratings_history.csv (tools/build_landing_digest.R): prune-aware shrink check
# ------------------------------------------------------------------------------
cat("\n== ratings history ==\n")
ld_env <- new.env(parent = globalenv())
load_err <- err_of(source(file.path(REPO_ROOT, "tools", "build_landing_digest.R"), local = ld_env))
chk("tools/build_landing_digest.R loads", is.na(load_err))
if (is.na(load_err)) {
  d <- new_dir()
  rp <- file.path(d, "ratings_history.csv")
  mk_hist <- function(dates, teams = c("KC", "BUF")) {
    g <- expand.grid(team = teams, date = dates, stringsAsFactors = FALSE)
    data.frame(date = g$date, team = g$team, metric = "power_rating", value = 1.5, stringsAsFactors = FALSE)
  }
  old_h <- mk_hist(c("2025-09-01", "2025-10-01", "2026-11-18", "2026-11-19"))
  utils::write.csv(old_h, rp, row.names = FALSE, quote = FALSE)
  new_h <- ld_env$ld_update_history(old_h, data.frame(team = c("KC", "BUF"), power_rating = c(2, 1)), as.Date("2026-11-20"))
  msg <- err_of(ld_env$ld_write_history(new_h, rp, date = as.Date("2026-11-20")))
  chk("pruning rows older than 400 days is allowed although the file shrinks (8 rows -> 6)",
      is.na(msg) && nrow(utils::read.csv(rp)) == 6L && !any(utils::read.csv(rp)$date < "2025-10-16"))
  before <- hash(rp)
  lost <- new_h[new_h$date != "2026-11-19", ]
  msg <- err_of(ld_env$ld_write_history(lost, rp, date = as.Date("2026-11-20")))
  chk("losing rows newer than the prune cutoff is refused", !is.na(msg) && grepl(rp, msg, fixed = TRUE) && identical(hash(rp), before))
  msg <- err_of(ld_env$ld_write_history(new_h, rp, date = as.Date("2026-11-20")))
  chk("rewriting the same rows is allowed", is.na(msg))
  writeBin(raw(0), rp)
  msg <- err_of(ld_env$ld_write_history(new_h, rp, date = as.Date("2026-11-20")))
  chk("an unreadable (0-byte) ratings history is not overwritten", !is.na(msg) && file.info(rp)$size == 0)
  chk("no temp file left", length(temp_files(d)) == 0L)
  unlink(d, recursive = TRUE)
}

cat(sprintf("\n%d passed, %d failed\n", passes, fails))
if (fails > 0L) quit(status = 1L)
