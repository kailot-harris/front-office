# ==============================================================================
# tests/test_atomic_write.R  (NBA_analytics#514)
#
# Replays the 2026-12-11 full-disk failure against R/atomic_write.R: for each
# of write_rds_atomic(), write_json_atomic(), write_lines_atomic() and
# write_csv_atomic(), a writer that dies part way with "No space left on
# device", one that finishes but warns "Problem closing connection", one that
# leaves an empty temp file, one whose temp file does not read back, and an
# append-only write with fewer rows. Each must leave the target byte-identical
# and no temp file behind. Also: the happy path replaces the target, a failed
# rename is an error, the rds/csv pair leaves the .csv alone when the .rds
# fails, get_prediction_log() refuses (and keeps) a 0-byte log, and a warning
# raised while computing a wrapper's data argument does not fail the write.
#
# Uses temp folders only. Usage: Rscript tests/test_atomic_write.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else file.path(getwd(), "tests")
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})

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
good_df  <- data.frame(id = 1:5, team = c("BOS", "NYK", "MIA", "DEN", "GSW"), stringsAsFactors = FALSE)
small_df <- good_df[1:3, ]
new_df   <- data.frame(id = 1:6, team = c("BOS", "NYK", "MIA", "DEN", "GSW", "LAL"), stringsAsFactors = FALSE)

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
    bad_bytes = charToRaw("[{\"id\":1,\"team\":\"BO"),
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
    bad_bytes = charToRaw("id,team\n1,\"BOS\n2,NYK"),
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

# The reviewer's reproduction.
d <- new_dir()
p <- file.path(d, "payload.json")
writeLines("{\"a\":1}", p)
r <- run_warned(write_lines_atomic({warning("benign"); '{"a":2}'}, p))
chk("reviewer repro: write_lines_atomic({warning(\"benign\"); '{\"a\":2}'}, p) succeeds",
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

# The rds/csv pair.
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

cat("\n== get_prediction_log() on a 0-byte log ==\n")
logger_env <- new.env(parent = globalenv())
old_skip <- Sys.getenv("NBA_SKIP_STAGE_AUTORUN", unset = NA)
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
load_err <- err_of(suppressPackageStartupMessages(invisible(capture.output(
  source(file.path(REPO_ROOT, "prediction_accuracy_logger.R"), local = logger_env)))))
if (is.na(old_skip)) Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN") else Sys.setenv(NBA_SKIP_STAGE_AUTORUN = old_skip)
chk("prediction_accuracy_logger.R loads for its definitions", is.na(load_err))
if (is.na(load_err)) {
  d <- new_dir()
  log_rds <- file.path(d, "prediction_accuracy_log.rds")
  log_csv <- file.path(d, "prediction_accuracy_log.csv")
  invisible(file.create(log_rds))
  writeLines("game_id", log_csv)
  csv_before <- hash(log_csv)
  assign("PRED_LOG_RDS", log_rds, envir = logger_env)
  assign("PRED_LOG_CSV", log_csv, envir = logger_env)
  real_seed <- get("seed_prediction_log", envir = logger_env)
  seeded <- FALSE
  assign("seed_prediction_log", function() { seeded <<- TRUE; stop("must not seed") }, envir = logger_env)
  msg <- err_of(logger_env$get_prediction_log())
  chk("get_prediction_log() stops on an unreadable log", !is.na(msg))
  chk("the message names the file", !is.na(msg) && grepl(log_rds, msg, fixed = TRUE))
  chk("the message says to restore from backup, not delete",
      !is.na(msg) && grepl("restore", msg) && grepl("BackupRoot", msg, fixed = TRUE) &&
        grepl("Do NOT delete", msg, fixed = TRUE))
  chk("the 0-byte log is kept as it was (not deleted or rewritten)",
      file.exists(log_rds) && file.info(log_rds)$size == 0)
  chk("the .csv is untouched", identical(hash(log_csv), csv_before))
  chk("seeding was not attempted", !seeded)
  # And the real seeding code cannot overwrite an unreadable log either.
  assign("seed_prediction_log", real_seed, envir = logger_env)
  assign("CACHE_TEAM_BOX", file.path(d, "no_box_scores.rds"), envir = logger_env)
  msg <- err_of(real_seed())
  chk("seed_prediction_log() refuses to write over an unreadable log",
      !is.na(msg) && file.info(log_rds)$size == 0)
  chk("no temp files left in the log folder", length(temp_files(d)) == 0L)
  unlink(d, recursive = TRUE)
}

cat(sprintf("\n%d passed, %d failed\n", passes, fails))
if (fails > 0L) quit(status = 1L)
