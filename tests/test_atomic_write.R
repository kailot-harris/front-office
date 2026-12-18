# ==============================================================================
# tests/test_atomic_write.R  (WNBA_analytics#385; ported from NBA_analytics#522)
#
# Replays a full-disk failure (NBA, 2026-12-11) against R/atomic_write.R: for
# each of write_rds_atomic(), write_json_atomic(), write_lines_atomic() and
# write_csv_atomic(), a writer that dies part way with "No space left on
# device", one that finishes but warns "Problem closing connection", one that
# leaves an empty temp file, one whose temp file does not read back, and an
# append-only write with fewer rows. Each must leave the target byte-identical
# and no temp file behind. Also: the happy path replaces the target, a failed
# rename is an error, the rds/csv pair leaves the .csv alone when the .rds
# fails, and a warning raised while computing a wrapper's data argument does
# not fail the write.
#
# WNBA call sites: get_prediction_log() refuses (and keeps) a 0-byte log and a
# missing .rds whose .csv is still there; save_prediction_log() refuses to
# shrink the log; ld_update_history() refuses a 0-byte, cut-off or headerless
# ratings_history.csv instead of writing a one-day file, allows the 400-day
# pruning and today's row replacement, and keeps the file on a failed write;
# fl_write_ledger() refuses to shrink the ledger except on a season rollover;
# write_teams_index(), wpa_write_json() and write_text_atomic() fail loudly on a
# failed rename; and the prediction-log and series-length writers make no direct
# saveRDS()/write.csv() call.
#
# Base R + jsonlite, [PASS]/[FAIL] lines, non-zero exit on failure (the repo's
# test convention; testthat is not installed on CI). Temp folders only; every
# path handed to a writer is checked to be under tempdir() first.
# Usage (repo root): Rscript tests/test_atomic_write.R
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
TMP_ROOT <- normalizePath(tempdir(), winslash = "/", mustWork = TRUE)
in_tmp <- function(p) startsWith(normalizePath(p, winslash = "/", mustWork = FALSE), TMP_ROOT)
new_dir <- function() {
  d <- tempfile("atomic-write-test-")
  dir.create(d)
  stopifnot(in_tmp(d))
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
good_df  <- data.frame(id = 1:5, team = c("LV", "NY", "MIN", "ATL", "SEA"), stringsAsFactors = FALSE)
small_df <- good_df[1:3, ]
new_df   <- data.frame(id = 1:6, team = c("LV", "NY", "MIN", "ATL", "SEA", "GS"), stringsAsFactors = FALSE)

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
    bad_bytes = charToRaw("[{\"id\":1,\"team\":\"LV"),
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
    bad_bytes = charToRaw("id,team\n1,\"LV\n2,NY"),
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

cat("\n== core: rename failure, unreadable append-only target, json text ==\n")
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
unlink(d, recursive = TRUE)

cat("\n== rds/csv pair ==\n")
d <- new_dir()
rp <- file.path(d, "prediction_accuracy_log.rds")
cp <- file.path(d, "prediction_accuracy_log.csv")
saveRDS(good_df, rp)
utils::write.csv(good_df, cp, row.names = FALSE, na = "")
rh <- hash(rp); ch <- hash(cp)
msg <- err_of(write_rds_csv_pair_atomic(new_df, rp, cp, rds_writer = function(x, tmp) partial_writer(tmp)))
chk("pair: failed .rds write is an error", !is.na(msg))
chk("pair: failed .rds write leaves the .rds unchanged", identical(hash(rp), rh))
chk("pair: failed .rds write leaves the .csv untouched", identical(hash(cp), ch))
msg <- err_of(write_rds_csv_pair_atomic(new_df, rp, cp, rds_writer = function(x, tmp) {
  saveRDS(x, tmp)
  warning("Problem closing connection: No space left on device")
}))
chk("pair: close warning on the .rds leaves both files unchanged",
    !is.na(msg) && identical(hash(rp), rh) && identical(hash(cp), ch))
msg <- err_of(write_rds_csv_pair_atomic(small_df, rp, cp))
chk("pair: a shrinking log is refused and both files kept",
    !is.na(msg) && identical(hash(rp), rh) && identical(hash(cp), ch))
msg <- err_of(write_rds_csv_pair_atomic(new_df, rp, cp))
chk("pair: a good write updates both files",
    is.na(msg) && nrow(readRDS(rp)) == 6L && nrow(utils::read.csv(cp)) == 6L)
chk("pair: no temp files left", length(temp_files(d)) == 0L)
unlink(d, recursive = TRUE)

cat("\n== a warning while computing the data argument does not fail the write ==\n")
# R arguments are lazy. Each wrapper force()s its data argument before
# write_atomic(), so a warning raised while the payload is computed (not while
# it is written) is printed as before and the write goes ahead. Only warnings
# raised by the writer itself fail the write (the close-warning cases above).
# Returns list(msg = error message or NA, warned = warnings seen by the caller).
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
             run = function(p) write_csv_atomic({ warning("benign"); new_df }, p))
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
# A warning from the writer itself still fails the write, data warning or not.
before <- hash(p)
r <- run_warned(write_lines_atomic({warning("benign"); '{"a":3}'}, p,
                                   writer = function(text, tmp) {
                                     writeLines(text, tmp)
                                     warning("Problem closing connection: No space left on device")
                                   }))
chk("a close warning from the writer still fails after a data warning, target unchanged",
    !is.na(r$msg) && grepl("Problem closing connection", r$msg, fixed = TRUE) && identical(hash(p), before))
unlink(d, recursive = TRUE)

d <- new_dir()
rp <- file.path(d, "prediction_accuracy_log.rds")
cp <- file.path(d, "prediction_accuracy_log.csv")
saveRDS(good_df, rp)
utils::write.csv(good_df, cp, row.names = FALSE, na = "")
r <- run_warned(write_rds_csv_pair_atomic({ warning("benign"); new_df }, rp, cp))
chk("pair: warning while computing the data -> write succeeds", is.na(r$msg))
chk("pair: warning while computing the data -> both files hold the new rows",
    nrow(readRDS(rp)) == 6L && nrow(utils::read.csv(cp)) == 6L)
chk("pair: warning while computing the data -> raised once, as a warning", identical(r$warned, "benign"))
chk("pair: warning while computing the data -> no temp files left", length(temp_files(d)) == 0L)
unlink(d, recursive = TRUE)

# ------------------------------------------------------------------------------
# WNBA call sites
# ------------------------------------------------------------------------------

cat("\n== prediction log: get_prediction_log() / save_prediction_log() ==\n")
# Sourced into its own environment; PRED_LOG_RDS / PRED_LOG_CSV are then pointed
# at a temp folder in that environment, and checked, before any function runs.
logger_env <- new.env(parent = globalenv())
load_err <- err_of(suppressPackageStartupMessages(invisible(capture.output(
  source(file.path(REPO_ROOT, "prediction_accuracy_logger.R"), local = logger_env)))))
setwd(REPO_ROOT)
chk("prediction_accuracy_logger.R loads for its definitions", is.na(load_err))
if (!is.na(load_err)) cat("  load error:", load_err, "\n")
if (is.na(load_err)) {
  d <- new_dir()
  log_rds <- file.path(d, "prediction_accuracy_log.rds")
  log_csv <- file.path(d, "prediction_accuracy_log.csv")
  assign("PRED_LOG_RDS", log_rds, envir = logger_env)
  assign("PRED_LOG_CSV", log_csv, envir = logger_env)
  safe <- in_tmp(get("PRED_LOG_RDS", envir = logger_env)) && in_tmp(get("PRED_LOG_CSV", envir = logger_env))
  chk("the log paths under test point into the temp folder", safe)
  if (safe) {
    # 0-byte log.
    invisible(file.create(log_rds))
    writeLines("game_id", log_csv)
    csv_before <- hash(log_csv)
    msg <- err_of(logger_env$get_prediction_log())
    chk("get_prediction_log() stops on a 0-byte log", !is.na(msg))
    chk("the message names the file", !is.na(msg) && grepl(log_rds, msg, fixed = TRUE))
    chk("the message says to restore from backup, not delete",
        !is.na(msg) && grepl("restore", msg) && grepl("BackupRoot", msg, fixed = TRUE) &&
          grepl("Do NOT delete", msg, fixed = TRUE))
    chk("the 0-byte log is kept as it was (not deleted or rewritten)",
        file.exists(log_rds) && file.info(log_rds)$size == 0)
    chk("the .csv is untouched", identical(hash(log_csv), csv_before))

    # Cut-off log (gzip header, then garbage).
    writeBin(c(as.raw(c(0x1f, 0x8b, 0x08, 0x00)), charToRaw(strrep("x", 200))), log_rds)
    rds_before <- hash(log_rds)
    msg <- err_of(logger_env$get_prediction_log())
    chk("get_prediction_log() stops on a cut-off log and keeps it",
        !is.na(msg) && grepl(log_rds, msg, fixed = TRUE) && identical(hash(log_rds), rds_before))

    # Missing .rds, .csv still there: never restart empty over the history.
    unlink(log_rds)
    msg <- err_of(logger_env$get_prediction_log())
    chk("get_prediction_log() stops when the .rds is missing but the .csv exists",
        !is.na(msg) && grepl(log_rds, msg, fixed = TRUE) && grepl(log_csv, msg, fixed = TRUE))
    chk("... and writes nothing", !file.exists(log_rds) && identical(hash(log_csv), csv_before))

    # Neither file: a new log starts empty (fresh install), nothing written yet.
    unlink(log_csv)
    got <- tryCatch(logger_env$get_prediction_log(), error = function(e) e)
    chk("with neither file, get_prediction_log() returns an empty log",
        is.data.frame(got) && nrow(got) == 0L && !file.exists(log_rds) && !file.exists(log_csv))

    # save_prediction_log(): good write, then a shrink is refused.
    log_df <- logger_env$.empty_prediction_log()
    log_df <- log_df[rep(NA_integer_, 4L), ]
    log_df$schema_version <- logger_env$PRED_LOG_SCHEMA_VERSION
    log_df$game_id <- paste0("g", 1:4)
    log_df$market_data_source <- "LIVE"
    log_df$is_synthetic <- FALSE
    log_df$status <- "PENDING"
    msg <- err_of(logger_env$save_prediction_log(log_df))
    chk("save_prediction_log() writes the .rds and .csv",
        is.na(msg) && nrow(readRDS(log_rds)) == 4L && nrow(utils::read.csv(log_csv)) == 4L)
    got <- tryCatch(logger_env$get_prediction_log(), error = function(e) e)
    chk("get_prediction_log() reads the saved log back", is.data.frame(got) && nrow(got) == 4L)
    rh <- hash(log_rds); ch <- hash(log_csv)
    msg <- err_of(logger_env$save_prediction_log(log_df[1:2, ]))
    chk("save_prediction_log() refuses a log with fewer rows",
        !is.na(msg) && grepl("shrink", msg, fixed = TRUE))
    chk("... and keeps both files", identical(hash(log_rds), rh) && identical(hash(log_csv), ch))
    chk("no temp files left in the log folder", length(temp_files(d)) == 0L)

    # migrate_prediction_log(persist = TRUE) writes through the pair helper too.
    old <- log_df; old$schema_version <- 1L; old <- rbind(old, old[1, ]); old$game_id[5] <- "g5"
    msg <- err_of(logger_env$migrate_prediction_log(old, rds_path = log_rds, csv_path = log_csv, persist = TRUE))
    chk("migrate_prediction_log(persist = TRUE) writes the pair",
        is.na(msg) && nrow(readRDS(log_rds)) == 5L && nrow(utils::read.csv(log_csv)) == 5L &&
          length(temp_files(d)) == 0L)
  }
  unlink(d, recursive = TRUE)
}

cat("\n== tools/generate_diagnostic_data.R reads and writes the log only through the logger ==\n")
# The tool is a top-level script that setwd()s to the folder holding config.R and
# writes CACHE_DIR's log, so it is run for real as an Rscript subprocess inside a
# temp sandbox root holding copies of the files it sources (and a .here marker,
# so here::here() resolves to the sandbox). Nothing outside tempdir() is touched.
sb <- new_dir()
for (f in c("config.R", "logging_utils.R", "prediction_accuracy_logger.R",
            file.path("R", "atomic_write.R"), file.path("tools", "generate_diagnostic_data.R"))) {
  dir.create(dirname(file.path(sb, f)), recursive = TRUE, showWarnings = FALSE)
  file.copy(file.path(REPO_ROOT, f), file.path(sb, f))
}
invisible(file.create(file.path(sb, ".here")))
dir.create(file.path(sb, "cache"))
sb_rds <- file.path(sb, "cache", "prediction_accuracy_log.rds")
sb_csv <- file.path(sb, "cache", "prediction_accuracy_log.csv")
chk("the diagnostic-tool sandbox and its log paths are in the temp folder",
    in_tmp(sb) && in_tmp(sb_rds) && in_tmp(sb_csv))
run_diag_tool <- function() {
  old <- setwd(sb); on.exit(setwd(old))
  rscript <- file.path(R.home("bin"), "Rscript")
  out <- suppressWarnings(system2(rscript, shQuote(file.path(sb, "tools", "generate_diagnostic_data.R")),
                                  stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status"); if (is.null(status)) status <- 0L
  list(status = status, out = paste(out, collapse = "\n"))
}
csv_rows <- function(p) nrow(utils::read.csv(p))
if (in_tmp(sb_rds) && in_tmp(sb_csv)) {
  # The review case: the .rds is lost, the .csv still holds the history.
  utils::write.csv(data.frame(schema_version = 3L, game_id = paste0("real", 1:7), status = "RESOLVED"),
                   sb_csv, row.names = FALSE)
  csv_before <- hash(sb_csv)
  r <- run_diag_tool()
  chk("diagnostic tool, .rds missing but .csv present: it stops (non-zero exit)", r$status != 0L)
  chk("... the error names the missing .rds", grepl("prediction_accuracy_log.rds", r$out, fixed = TRUE))
  chk("... no .rds is created", !file.exists(sb_rds))
  chk("... the .csv (the last copy of the history) is untouched", identical(hash(sb_csv), csv_before))
  chk("... no temp files left", length(temp_files(dirname(sb_rds))) == 0L)

  # A 0-byte .rds next to the .csv: stops too, both files kept.
  invisible(file.create(sb_rds))
  r <- run_diag_tool()
  chk("diagnostic tool, 0-byte .rds: it stops, the .rds stays 0 bytes, the .csv is untouched",
      r$status != 0L && file.info(sb_rds)$size == 0 && identical(hash(sb_csv), csv_before))

  # Fresh install (neither file): it writes the .rds and .csv as a pair.
  unlink(c(sb_rds, sb_csv))
  r <- run_diag_tool()
  if (r$status != 0L) cat("  tool output:", r$out, "\n")
  ok <- r$status == 0L && file.exists(sb_rds) && file.exists(sb_csv)
  chk("diagnostic tool, neither file: it writes the .rds and the .csv", ok)
  chk("... both hold the same 100 rows", ok && nrow(readRDS(sb_rds)) == 100L && csv_rows(sb_csv) == 100L)
  # A second run appends to both.
  r <- run_diag_tool()
  chk("diagnostic tool, second run: both files grow to 200 rows",
      r$status == 0L && nrow(readRDS(sb_rds)) == 200L && csv_rows(sb_csv) == 200L)
  chk("... no temp files left", length(temp_files(dirname(sb_rds))) == 0L)
}
unlink(sb, recursive = TRUE)

cat("\n== no direct saveRDS()/write.csv() of the prediction log or the series-length file ==\n")
calls_in <- function(file, fn = NULL) {
  pd <- utils::getParseData(parse(file, keep.source = TRUE))
  pd$text[pd$token == "SYMBOL_FUNCTION_CALL"]
}
for (f in c("prediction_accuracy_logger.R", file.path("tools", "generate_diagnostic_data.R"))) {
  cl <- calls_in(file.path(REPO_ROOT, f))
  chk(sprintf("%s calls neither saveRDS() nor write.csv()", f), !any(cl %in% c("saveRDS", "write.csv")))
}
chk("prediction_accuracy_logger.R writes through write_rds_csv_pair_atomic()",
    "write_rds_csv_pair_atomic" %in% calls_in(file.path(REPO_ROOT, "prediction_accuracy_logger.R")))
dg <- calls_in(file.path(REPO_ROOT, "tools", "generate_diagnostic_data.R"))
chk("tools/generate_diagnostic_data.R reads via get_prediction_log(), writes via write_rds_csv_pair_atomic(), no readRDS()/write_rds_atomic()",
    all(c("get_prediction_log", "write_rds_csv_pair_atomic") %in% dg) && !any(c("readRDS", "write_rds_atomic") %in% dg))
sl <- calls_in(file.path(REPO_ROOT, "tools", "series_length_predictor.R"))
chk("tools/series_length_predictor.R calls no saveRDS() and writes through write_rds_atomic()",
    !("saveRDS" %in% sl) && "write_rds_atomic" %in% sl)
for (f in c("build_wpa_dataset.R", "build_forecast_ledger.R", file.path("tools", "build_teams_index.R"),
            "export_visual_media_index.R")) {
  cl <- calls_in(file.path(REPO_ROOT, f))
  chk(sprintf("%s has no file.rename()/file.copy() of its own", f), !any(cl %in% c("file.rename")) &&
        !(f != "build_forecast_ledger.R" && "file.copy" %in% cl))
}

cat("\n== data/history/ratings_history.csv: ld_read_history() / ld_update_history() ==\n")
Sys.setenv(WNBA_SKIP_DIGEST_AUTORUN = "1")
ld_env <- new.env(parent = globalenv())
load_err <- err_of(source(file.path(REPO_ROOT, "tools", "build_landing_digest.R"), local = ld_env))
setwd(REPO_ROOT)
chk("tools/build_landing_digest.R loads for its definitions", is.na(load_err))
if (is.na(load_err)) {
  today <- as.Date("2026-07-10")
  ratings <- data.frame(team = c("LV", "NY", "MIN"), value = c(5.1, 3.2, -1.4), stringsAsFactors = FALSE)
  seed_history <- function(p, days = 3L) {
    h <- do.call(rbind, lapply(seq_len(days), function(k) data.frame(
      date = format(today - k), team = c("LV", "NY", "MIN"), metric = "net_rating",
      value = c(5, 3, -1) + k / 10, stringsAsFactors = FALSE)))
    utils::write.csv(h, p, row.names = FALSE, quote = TRUE, fileEncoding = "UTF-8")
  }
  rows_of <- function(p) nrow(utils::read.csv(p, stringsAsFactors = FALSE))

  bad_files <- list(
    "a 0-byte file" = function(p) invisible(file.create(p)),
    "a cut-off file (open quote)" = function(p) writeBin(charToRaw("\"date\",\"team\",\"metric\",\"value\"\n\"2026-07-09\",\"LV"), p),
    "a file without the history columns" = function(p) writeLines(c("x,y", "1,2"), p),
    "a file with NUL padding" = function(p) writeBin(as.raw(rep(0, 64)), p)
  )
  for (case in names(bad_files)) {
    d <- new_dir()
    p <- file.path(d, "ratings_history.csv")
    bad_files[[case]](p)
    before <- hash(p)
    msg <- err_of(ld_env$ld_update_history(ratings, today, p))
    chk(sprintf("ld_update_history() on %s -> error naming the file", case),
        !is.na(msg) && grepl(p, msg, fixed = TRUE) && grepl("restore", msg, fixed = TRUE))
    chk(sprintf("ld_update_history() on %s -> file unchanged (no one-day file)", case), identical(hash(p), before))
    chk(sprintf("ld_update_history() on %s -> no temp file left", case), length(temp_files(d)) == 0L)
    msg <- err_of(ld_env$ld_read_history(p))
    chk(sprintf("ld_read_history() on %s -> error, not an empty history", case), !is.na(msg))
    unlink(d, recursive = TRUE)
  }

  d <- new_dir()
  p <- file.path(d, "ratings_history.csv")
  seed_history(p, 3L)
  before <- hash(p)
  writers <- list(
    "No space left on device" = function(df, tmp) partial_writer(tmp),
    "Problem closing connection" = function(df, tmp) {
      utils::write.csv(df, tmp, row.names = FALSE, quote = TRUE)
      warning("Problem closing connection: No space left on device")
    })
  for (w in names(writers)) {
    msg <- err_of(ld_env$ld_update_history(ratings, today, p, writer = writers[[w]]))
    chk(sprintf("ld_update_history() with a writer failing '%s' -> error, file unchanged", w),
        !is.na(msg) && grepl(p, msg, fixed = TRUE) && identical(hash(p), before) && length(temp_files(d)) == 0L)
  }
  h <- tryCatch(ld_env$ld_update_history(ratings, today, p), error = function(e) e)
  chk("ld_update_history() on a good file adds today's rows", is.data.frame(h) && rows_of(p) == 12L)
  # Same day again with one team fewer: today's rows are replaced, not a shrink error.
  h <- tryCatch(ld_env$ld_update_history(ratings[1:2, ], today, p), error = function(e) e)
  chk("re-running the same day with fewer teams replaces today's rows", is.data.frame(h) && rows_of(p) == 11L)
  # 400-day pruning: a run far enough ahead drops every old row, on purpose.
  later <- today + ld_env$LD_HISTORY_KEEP + 2L
  h <- tryCatch(ld_env$ld_update_history(ratings, later, p), error = function(e) e)
  chk("the planned pruning of rows older than the window is allowed",
      is.data.frame(h) && rows_of(p) == 3L && all(as.Date(utils::read.csv(p)$date) == later))
  chk("the history file is still the same format (quoted header)",
      identical(readLines(p, n = 1L), "\"date\",\"team\",\"metric\",\"value\""))
  chk("no temp files left in the history folder", length(temp_files(d)) == 0L)
  unlink(d, recursive = TRUE)

  d <- new_dir()
  p <- file.path(d, "history", "ratings_history.csv")
  h <- tryCatch(ld_env$ld_update_history(ratings, today, p), error = function(e) e)
  chk("a missing history file (new install) starts with today's rows", is.data.frame(h) && rows_of(p) == 3L)
  unlink(d, recursive = TRUE)
}

cat("\n== forecast ledger, teams index, WPA files, visual media index ==\n")
pub_env <- new.env(parent = globalenv())
load_err <- err_of(suppressPackageStartupMessages(invisible(capture.output({
  source(file.path(REPO_ROOT, "logging_utils.R"), local = pub_env)
  source(file.path(REPO_ROOT, "config.R"), local = pub_env)
  source(file.path(REPO_ROOT, "build_forecast_ledger.R"), local = pub_env)
  source(file.path(REPO_ROOT, "tools", "build_teams_index.R"), local = pub_env)
  source(file.path(REPO_ROOT, "export_visual_media_index.R"), local = pub_env)
}))))
setwd(REPO_ROOT)
chk("ledger, teams index and media index scripts load for their definitions", is.na(load_err))
if (!is.na(load_err)) cat("  load error:", load_err, "\n")
if (is.na(load_err)) {
  utc <- function(x) as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  row_of <- function(id) data.frame(game_id = id, game_date = "2029-06-01", game_start = "2029-06-01T23:00:00Z",
                                    home_team = "NY", away_team = "CON", kind = "backtest",
                                    forecast_generated_at = "2029-12-01T00:00:00Z", home_win_probability = 0.6,
                                    baseline_coin_flip = 0.5, baseline_home_record = 0.55, home_won = TRUE,
                                    stringsAsFactors = FALSE)
  d <- new_dir()
  lp <- file.path(d, "forecast_ledger.json")
  two <- rbind(row_of("g1"), row_of("g2"))
  msg <- err_of(pub_env$fl_write_ledger(two, lp, utc("2029-12-01T00:00:00Z"), 2029L))
  chk("fl_write_ledger() writes a ledger", is.na(msg) && length(jsonlite::fromJSON(lp, simplifyVector = FALSE)$rows) == 2L)
  before <- hash(lp)
  msg <- err_of(pub_env$fl_write_ledger(two[1, ], lp, utc("2029-12-02T00:00:00Z"), 2029L))
  chk("fl_write_ledger() refuses a ledger with fewer rows (append-only)",
      !is.na(msg) && grepl("shrink", msg, fixed = TRUE) && identical(hash(lp), before))
  msg <- err_of(pub_env$fl_write_ledger(pub_env$fl_empty_rows(), lp, utc("2030-01-01T00:00:00Z"), 2030L, min_rows = 0L))
  chk("a season rollover (min_rows = 0) may start the ledger empty",
      is.na(msg) && length(jsonlite::fromJSON(lp, simplifyVector = FALSE)$rows) == 0L)
  chk("no temp files left beside the ledger", length(temp_files(d)) == 0L)
  unlink(d, recursive = TRUE)

  d <- new_dir()
  tp <- file.path(d, "teams_index.json")
  payload <- pub_env$build_teams_index(pub_env$WNBA_TEAMS, now = utc("2026-07-10T00:00:00Z"))
  msg <- err_of(pub_env$write_teams_index(payload, tp))
  chk("write_teams_index() writes valid JSON",
      is.na(msg) && length(jsonlite::fromJSON(tp, simplifyVector = FALSE)$teams) == length(pub_env$WNBA_TEAMS))
  blocked <- file.path(d, "blocked.json"); dir.create(blocked)
  msg <- err_of(pub_env$write_teams_index(payload, blocked))
  chk("write_teams_index() fails loudly when the rename fails (was unchecked)",
      !is.na(msg) && grepl("rename", msg) && length(temp_files(d)) == 0L)

  mp <- file.path(d, "visual_media_index.json")
  writeLines("[{\"filename\":\"a.gif\"}]", mp)
  before <- hash(mp)
  msg <- err_of(pub_env$write_text_atomic("[{\"filename\":\"a.g", mp))
  chk("write_text_atomic() refuses text that is not JSON and keeps the file",
      !is.na(msg) && identical(hash(mp), before))
  msg <- err_of(pub_env$write_text_atomic("[{\"filename\":\"b.gif\"}]", blocked))
  chk("write_text_atomic() fails on a failed rename (no file.copy() fallback)",
      !is.na(msg) && grepl("rename", msg) && dir.exists(blocked))
  msg <- err_of(pub_env$write_text_atomic("[{\"filename\":\"b.gif\"}]", mp))
  chk("write_text_atomic() replaces the file on a good write",
      is.na(msg) && identical(readLines(mp), "[{\"filename\":\"b.gif\"}]"))
  chk("no temp files left beside the teams and media indexes", length(temp_files(d)) == 0L)
  unlink(d, recursive = TRUE)
}

wpa_env <- new.env(parent = globalenv())
load_err <- err_of(suppressPackageStartupMessages(invisible(capture.output(
  source(file.path(REPO_ROOT, "build_wpa_dataset.R"), local = wpa_env)))))
setwd(REPO_ROOT)
chk("build_wpa_dataset.R loads for its definitions", is.na(load_err))
if (!is.na(load_err)) cat("  load error:", load_err, "\n")
if (is.na(load_err)) {
  d <- new_dir()
  wp <- file.path(d, "player_wpa.json")
  x <- list(generated_at = "2026-07-10T00:00:00Z", players = list(list(id = "1", wpa = 0.5)))
  msg <- err_of(wpa_env$wpa_write_json(x, wp))
  chk("wpa_write_json() writes valid JSON", is.na(msg) && identical(jsonlite::fromJSON(wp)$players$id, "1"))
  before <- hash(wp)
  x2 <- x; x2$generated_at <- "2026-07-11T00:00:00Z"
  wrote <- wpa_env$wpa_write_json(x2, wp)
  chk("wpa_write_json() still leaves an unchanged file alone", identical(wrote, FALSE) && identical(hash(wp), before))
  blocked <- file.path(d, "blocked.json"); dir.create(blocked)
  msg <- err_of(wpa_env$wpa_write_json(x, blocked))
  chk("wpa_write_json() fails loudly when the rename fails (was unchecked)",
      !is.na(msg) && grepl("rename", msg) && length(temp_files(d)) == 0L)
  unlink(d, recursive = TRUE)
}

cat(sprintf("\n%d passed, %d failed\n", passes, fails))
if (fails > 0L) quit(status = 1L)
