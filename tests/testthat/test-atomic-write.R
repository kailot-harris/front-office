# ==============================================================================
# tests/testthat/test-atomic-write.R  (MLB-Analytics#292; ported from
# NBA_analytics#514 tests/test_atomic_write.R)
#
# Replays a full-disk failure against R/atomic_write.R: for each of
# write_rds_atomic(), write_json_atomic(), write_lines_atomic() and
# write_csv_atomic(), a writer that dies part way with "No space left on
# device", one that finishes but warns "Problem closing connection", one that
# leaves an empty temp file and one whose temp file does not read back. Each
# must leave the target byte-identical and no temp file behind. Also: append-
# only shrinks, min_rows, a failed rename, a warning raised while computing a
# wrapper's data argument, and the writers this issue moved onto the helper:
# the forecast ledger and its season archive, data/history/ratings_history.csv,
# the off-season monitor and its edition archive (which must stop, not start
# over, when the previous file is 0 bytes or cut off), and the two former local
# copies in export_visual_media_index.R and mlb_rotation_bullpen.R.
#
# Temp folders only; nothing under web/public/data, data/ or cache/ is touched.
# ==============================================================================

if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages({ library(testthat); library(jsonlite) })
source(file.path("R", "atomic_write.R"))

aw_hash <- function(p) unname(tools::md5sum(p))
aw_temp_files <- function(dir) list.files(dir, pattern = "\\.tmp$", all.files = TRUE, no.. = TRUE, recursive = TRUE)
aw_new_dir <- function() {
  d <- tempfile("atomic-write-test-")
  dir.create(d)
  d
}
# Runs expr, returns the error message or NA if it did not fail.
aw_err <- function(expr) tryCatch({ force(expr); NA_character_ }, error = function(e) conditionMessage(e))

# A writer that writes a few bytes and then dies like a full disk. It leaves
# its connection open, as a real failed write would.
aw_partial_writer <- function(tmp) {
  con <- file(tmp, open = "wb")
  writeBin(charToRaw("X1"), con)
  stop("No space left on device")
}
aw_close_warning <- "Problem closing connection: No space left on device"

aw_good_df  <- data.frame(id = seq_len(5), team = c("NYY", "BOS", "TOR", "TB", "BAL"), stringsAsFactors = FALSE)
aw_small_df <- aw_good_df[seq_len(3), ]
aw_new_df   <- data.frame(id = seq_len(6), team = c("NYY", "BOS", "TOR", "TB", "BAL", "SEA"), stringsAsFactors = FALSE)

aw_helpers <- list(
  rds = list(
    file = "store.rds",
    seed = function(p) saveRDS(aw_good_df, p),
    call = function(x, p, ...) write_rds_atomic(x, p, ...),
    full = function(x2, tmp) saveRDS(x2, tmp),
    good = aw_new_df, small = aw_small_df,
    bad_bytes = charToRaw("this is not an rds file"),
    read = function(p) readRDS(p)
  ),
  json = list(
    file = "data.json",
    seed = function(p) jsonlite::write_json(aw_good_df, p),
    call = function(x, p, ...) write_json_atomic(x, p, ...),
    full = function(x2, tmp) jsonlite::write_json(x2, tmp),
    good = aw_new_df, small = aw_small_df,
    bad_bytes = charToRaw("[{\"id\":1,\"team\":\"NY"),
    read = function(p) jsonlite::fromJSON(p)
  ),
  lines = list(
    file = "notes.txt",
    seed = function(p) writeLines(aw_good_df$team, p),
    call = function(x, p, ...) write_lines_atomic(x, p, ...),
    full = function(x2, tmp) writeLines(x2, tmp),
    good = aw_new_df$team, small = aw_small_df$team,
    bad_bytes = as.raw(rep(0L, 4L)),
    read = function(p) readLines(p)
  ),
  csv = list(
    file = "table.csv",
    seed = function(p) utils::write.csv(aw_good_df, p, row.names = FALSE),
    call = function(x, p, ...) write_csv_atomic(x, p, ...),
    full = function(x2, tmp) utils::write.csv(x2, tmp, row.names = FALSE),
    good = aw_new_df, small = aw_small_df,
    bad_bytes = charToRaw("id,team\n1,\"NYY\n2,BOS"),
    read = function(p) utils::read.csv(p, stringsAsFactors = FALSE)
  )
)

for (kind in names(aw_helpers)) {
  h <- aw_helpers[[kind]]
  failing <- list(
    "writer stops part way with 'No space left on device'" =
      function(x, tmp, ...) aw_partial_writer(tmp),
    "writer finishes but warns 'Problem closing connection'" =
      function(x, tmp, ...) {
        h$full(x, tmp)
        warning(aw_close_warning)
      },
    "writer leaves an empty temp file" =
      function(x, tmp, ...) file.create(tmp),
    "temp file does not read back" =
      function(x, tmp, ...) writeBin(h$bad_bytes, tmp)
  )

  for (case in names(failing)) {
    local({
      h <- h; case <- case; failing <- failing; kind <- kind
      test_that(sprintf("%s: %s -> error naming the target, target unchanged, no temp file", kind, case), {
        d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
        p <- file.path(d, h$file)
        h$seed(p)
        before <- aw_hash(p)
        msg <- aw_err(h$call(h$good, p, writer = failing[[case]]))
        expect_false(is.na(msg))
        expect_true(grepl(p, msg, fixed = TRUE))
        expect_identical(aw_hash(p), before)
        expect_length(aw_temp_files(d), 0L)
      })
    })
  }

  local({
    h <- h; kind <- kind
    test_that(sprintf("%s: append-only write with fewer rows is refused; min_rows allows an intended shrink", kind), {
      d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
      p <- file.path(d, h$file)
      h$seed(p)
      before <- aw_hash(p)
      msg <- aw_err(h$call(h$small, p, append_only = TRUE))
      expect_true(!is.na(msg) && grepl("shrink", msg, fixed = TRUE))
      expect_identical(aw_hash(p), before)
      expect_length(aw_temp_files(d), 0L)

      msg <- aw_err(h$call(h$small, p, append_only = TRUE, min_rows = 4L))
      expect_false(is.na(msg))
      expect_identical(aw_hash(p), before)
      msg <- aw_err(h$call(h$small, p, append_only = TRUE, min_rows = 3L))
      expect_true(is.na(msg))
      expect_false(identical(aw_hash(p), before))
      expect_length(aw_temp_files(d), 0L)
    })

    test_that(sprintf("%s: a good write replaces the target and can create a new folder", kind), {
      d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
      p <- file.path(d, h$file)
      h$seed(p)
      before <- aw_hash(p)
      expect_true(is.na(aw_err(h$call(h$good, p, append_only = TRUE))))
      got <- h$read(p)
      expect_false(identical(aw_hash(p), before))
      expect_equal(if (is.data.frame(got)) nrow(got) else length(got), 6L)
      expect_length(aw_temp_files(d), 0L)
      p2 <- file.path(d, "sub", h$file)
      expect_true(is.na(aw_err(h$call(h$good, p2))))
      expect_true(file.exists(p2))
    })
  })
}

test_that("a failed rename is an error and nothing is copied over the target", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "blocked.rds")
  dir.create(p)
  writeLines("keep", file.path(p, "inside.txt"))
  msg <- aw_err(write_rds_atomic(aw_good_df, p))
  expect_true(!is.na(msg) && grepl("rename", msg) && grepl(p, msg, fixed = TRUE))
  expect_length(aw_temp_files(d), 0L)
  expect_true(file.exists(file.path(p, "inside.txt")))
})

test_that("an append-only write over an unreadable (0-byte) target refuses and keeps it", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "corrupt.rds")
  invisible(file.create(p))
  msg <- aw_err(write_rds_atomic(aw_good_df, p, append_only = TRUE))
  expect_true(!is.na(msg) && grepl("restore it from a backup", msg, fixed = TRUE))
  expect_true(file.exists(p) && file.info(p)$size == 0)
  expect_length(aw_temp_files(d), 0L)
})

test_that("write_lines_atomic checks a .json path is JSON; write_atomic takes a byte writer", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "payload.json")
  writeLines("{\"ok\":true}", p)
  before <- aw_hash(p)
  expect_false(is.na(aw_err(write_lines_atomic("{\"ok\":tr", p))))
  expect_identical(aw_hash(p), before)
  expect_true(is.na(aw_err(write_atomic(p, function(tmp) writeBin(charToRaw("{\"ok\":false}"), tmp), check = "json"))))
  expect_identical(readLines(p, warn = FALSE), "{\"ok\":false}")
  expect_true(grepl("^\\.payload\\.json\\..*\\.tmp$",
                    basename(tempfile(pattern = ".payload.json.", fileext = ".tmp"))))
})

test_that("count_old_rows lets a file drop old rows by design but not recent ones", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "history.csv")
  old <- data.frame(day = seq_len(6), v = seq_len(6))
  utils::write.csv(old, p, row.names = FALSE)
  keep_recent <- function(o, n) sum(as.integer(o$day) >= min(as.integer(n$day)))
  before <- aw_hash(p)
  # Drops days 1-2 and adds day 7: allowed.
  expect_true(is.na(aw_err(write_csv_atomic(data.frame(day = 3:7, v = 3:7), p, append_only = TRUE,
                                            count_old_rows = keep_recent))))
  expect_false(identical(aw_hash(p), before))
  # Loses day 5 inside its own range: refused.
  before <- aw_hash(p)
  msg <- aw_err(write_csv_atomic(data.frame(day = setdiff(3:7, 5L), v = setdiff(3:7, 5L)), p,
                                 append_only = TRUE, count_old_rows = keep_recent))
  expect_true(!is.na(msg) && grepl("shrink", msg, fixed = TRUE))
  expect_identical(aw_hash(p), before)
})

# R arguments are lazy. Each wrapper force()s its data argument before
# write_atomic(), so a warning raised while the payload is computed (not while
# it is written) is printed as before and the write goes ahead.
aw_run_warned <- function(expr) {
  warned <- character()
  msg <- tryCatch(withCallingHandlers({ force(expr); NA_character_ },
                                      warning = function(w) {
                                        warned <<- c(warned, conditionMessage(w))
                                        invokeRestart("muffleWarning")
                                      }),
                  error = function(e) conditionMessage(e))
  list(msg = msg, warned = warned)
}

test_that("a warning while computing the data argument does not fail the write", {
  cases <- list(
    rds = list(file = "store.rds", read = function(p) nrow(readRDS(p)),
               run = function(p) write_rds_atomic({ warning("benign"); aw_new_df }, p)),
    json = list(file = "data.json", read = function(p) nrow(jsonlite::fromJSON(p)),
                run = function(p) write_json_atomic({ warning("benign"); aw_new_df }, p)),
    lines = list(file = "notes.txt", read = function(p) length(readLines(p)),
                 run = function(p) write_lines_atomic({ warning("benign"); aw_new_df$team }, p)),
    csv = list(file = "table.csv", read = function(p) nrow(utils::read.csv(p)),
               run = function(p) write_csv_atomic({ warning("benign"); aw_new_df }, p))
  )
  for (kind in names(cases)) {
    w <- cases[[kind]]
    d <- aw_new_dir()
    p <- file.path(d, w$file)
    aw_helpers[[kind]]$seed(p)
    r <- aw_run_warned(w$run(p))
    expect_true(is.na(r$msg), info = kind)
    expect_equal(w$read(p), 6L, info = kind)
    expect_identical(r$warned, "benign", info = kind)
    expect_length(aw_temp_files(d), 0L)
    unlink(d, recursive = TRUE)
  }
  # A warning from the writer itself still fails the write.
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "payload.json")
  writeLines("{\"a\":1}", p)
  before <- aw_hash(p)
  r <- aw_run_warned(write_lines_atomic({ warning("benign"); '{"a":3}' }, p,
                                        writer = function(text, tmp) {
                                          writeLines(text, tmp)
                                          warning(aw_close_warning)
                                        }))
  expect_true(!is.na(r$msg) && grepl("Problem closing connection", r$msg, fixed = TRUE))
  expect_identical(aw_hash(p), before)
})

# ------------------------------------------------------------------------------
# Forecast ledger (tools/build_forecast_ledger.R)
# ------------------------------------------------------------------------------
dir.create("logs", showWarnings = FALSE)
Sys.setenv(MLB_SKIP_MANIFEST_AUTORUN = "1")
if (!exists("log_info", mode = "function")) source("logging_utils.R")
source("config.R")
source("tools/build_forecast_ledger.R")

# A contract-valid ledger of n invented future (2027) rows; never published.
aw_ledger <- function(n, season = "2027") {
  rows <- lapply(seq_len(n), function(i) list(
    game_id = as.character(900000L + i),
    game_date = sprintf("%s-04-%02d", season, i),
    game_start = sprintf("%s-04-%02dT23:00:00Z", season, i),
    home_team = "NYY", away_team = "BOS", kind = "genuine",
    forecast_generated_at = sprintf("%s-04-%02dT12:00:00Z", season, i),
    home_win_probability = 0.5 + i / 100, baseline_coin_flip = 0.5,
    baseline_home_record = 0.5, home_won = NA))
  list(schema_version = LEDGER_SCHEMA_VERSION, sport = "mlb", season = season,
       generated_at = sprintf("%s-05-01T00:00:00Z", season), rows = rows)
}

test_that("forecast ledger: written through the helper, same bytes as before, no temp file", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "forecast_ledger.json")
  fl_write_ledger(aw_ledger(4), p)
  expect_identical(readChar(p, file.info(p)$size, useBytes = TRUE), fl_ledger_json(aw_ledger(4)))
  expect_length(aw_temp_files(d), 0L)
  fl_write_ledger(aw_ledger(5), p)
  expect_length(fl_read_ledger(p)$rows, 5L)
})

test_that("forecast ledger: fewer rows than the file it replaces is refused", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "forecast_ledger.json")
  fl_write_ledger(aw_ledger(5), p)
  before <- aw_hash(p)
  msg <- aw_err(fl_write_ledger(aw_ledger(3), p))
  expect_true(!is.na(msg) && grepl("shrink from 5 to 3 rows", msg, fixed = TRUE))
  expect_identical(aw_hash(p), before)
  expect_length(aw_temp_files(d), 0L)
})

test_that("forecast ledger: a failed or warning write leaves the file; no copy fallback", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "forecast_ledger.json")
  fl_write_ledger(aw_ledger(4), p)
  before <- aw_hash(p)
  expect_false(is.na(aw_err(fl_write_ledger(aw_ledger(5), p, con_writer = function(txt, tmp) aw_partial_writer(tmp)))))
  expect_identical(aw_hash(p), before)
  expect_false(is.na(aw_err(fl_write_ledger(aw_ledger(5), p, con_writer = function(txt, tmp) {
    .fl_write_text(txt, tmp)
    warning(aw_close_warning)
  }))))
  expect_identical(aw_hash(p), before)
  expect_length(aw_temp_files(d), 0L)
  # A directory where the ledger should be cannot be read as the old ledger,
  # so the append-only check refuses before any rename is tried.
  blocked <- file.path(d, "blocked.json")
  dir.create(blocked)
  writeLines("keep", file.path(blocked, "inside.txt"))
  msg <- aw_err(fl_write_ledger(aw_ledger(2), blocked))
  expect_true(!is.na(msg) && grepl(blocked, msg, fixed = TRUE) && grepl("cannot be read", msg, fixed = TRUE))
  expect_true(file.exists(file.path(blocked, "inside.txt")))
  expect_length(aw_temp_files(d), 0L)
  expect_false(any(grepl("file.copy", deparse(fl_write_ledger), fixed = TRUE)))
})

test_that("forecast ledger: a failed rename over a readable ledger is an error, never a copy", {
  # Windows only: a file another handle holds open cannot be replaced there.
  # (On Linux the rename succeeds, so there is no clean way to make it fail.)
  skip_if_not(.Platform$OS.type == "windows", "needs Windows file sharing rules")
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "forecast_ledger.json")
  fl_write_ledger(aw_ledger(4), p)
  before <- aw_hash(p)
  con <- file(p, open = "rb")
  msg <- tryCatch(aw_err(fl_write_ledger(aw_ledger(5), p)), finally = close(con))
  expect_true(!is.na(msg) && grepl("could not rename the temp file", msg, fixed = TRUE) && grepl(p, msg, fixed = TRUE))
  expect_identical(aw_hash(p), before)
  expect_length(aw_temp_files(d), 0L)
})

test_that("forecast ledger: an unreadable existing file is never overwritten", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "forecast_ledger.json")
  invisible(file.create(p))
  msg <- aw_err(fl_write_ledger(aw_ledger(3), p))
  expect_true(!is.na(msg) && grepl("restore it from a backup", msg, fixed = TRUE))
  expect_equal(file.info(p)$size, 0)
})

test_that("forecast ledger: a new season may start over with fewer rows; the archive is atomic", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "forecast_ledger.json")
  arch <- file.path(d, "archive")
  old <- aw_ledger(5, "2027")
  fl_write_ledger(old, p)
  # A failing archive write stops before anything is written.
  msg <- aw_err(fl_archive_season(old, arch, con_writer = function(txt, tmp) aw_partial_writer(tmp)))
  expect_false(is.na(msg))
  expect_false(file.exists(file.path(arch, "forecast_ledger_2027.json")))
  expect_length(aw_temp_files(d), 0L)
  a <- fl_archive_season(old, arch)
  expect_identical(readChar(a, file.info(a)$size, useBytes = TRUE), fl_ledger_json(old))
  # The archive may not shrink either. fl_archive_season()'s own row check
  # refuses this before the helper's append-only check is reached; that check
  # is a second line behind it.
  before <- aw_hash(a)
  msg <- aw_err(fl_archive_season(aw_ledger(2, "2027"), arch))
  expect_true(!is.na(msg) && grepl("has more rows than the ledger being archived", msg, fixed = TRUE))
  expect_identical(aw_hash(a), before)
  # The new season's file replaces the old one with fewer rows, because the
  # old season is archived with all of its rows.
  expect_true(is.na(aw_err(fl_write_ledger(aw_ledger(2, "2028"), p, archive_dir = arch))))
  expect_identical(fl_read_ledger(p)$season, "2028")
  expect_length(fl_read_ledger(p)$rows, 2L)
})

test_that("forecast ledger: a new season may not replace an old one that was not archived", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "forecast_ledger.json")
  arch <- file.path(d, "archive")
  fl_write_ledger(aw_ledger(5, "2027"), p)
  before <- aw_hash(p)
  # As in a CLI run with --ledger none.json: nothing was read, so nothing was
  # archived, and --out is the published file.
  msg <- aw_err(fl_write_ledger(aw_ledger(2, "2028"), p, archive_dir = arch))
  expect_true(!is.na(msg) && grepl("is season 2027 (5 rows)", msg, fixed = TRUE) &&
                grepl("does not exist", msg, fixed = TRUE))
  expect_identical(aw_hash(p), before)
  # An archive with fewer rows than the file being replaced is not enough.
  fl_archive_season(aw_ledger(3, "2027"), arch)
  msg <- aw_err(fl_write_ledger(aw_ledger(2, "2028"), p, archive_dir = arch))
  expect_true(!is.na(msg) && grepl("holds only 3 rows", msg, fixed = TRUE))
  expect_identical(aw_hash(p), before)
  # Nor is an archive that does not read back.
  writeBin(charToRaw("{\"rows\": ["), file.path(arch, "forecast_ledger_2027.json"))
  msg <- aw_err(fl_write_ledger(aw_ledger(2, "2028"), p, archive_dir = arch))
  expect_true(!is.na(msg) && grepl("cannot be read", msg, fixed = TRUE))
  expect_identical(aw_hash(p), before)
  expect_length(aw_temp_files(d), 0L)
})

# ------------------------------------------------------------------------------
# data/history/ratings_history.csv (tools/export_landing_digest.R)
# ------------------------------------------------------------------------------
source("tools/export_landing_digest.R")

aw_history <- function(first_day, n_days, teams = c("NYY", "BOS")) {
  days <- format(as.Date(first_day) + seq_len(n_days) - 1L)
  df <- expand.grid(team = teams, date = days, stringsAsFactors = FALSE)
  data.frame(date = df$date, team = df$team, metric = "elo_rating",
             value = 1500 + seq_len(nrow(df)) / 10, stringsAsFactors = FALSE)
}

test_that("ratings history: same bytes as before; pruning old days is allowed", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "ratings_history.csv")
  h <- aw_history("2026-01-01", 10)
  ld_write_history(h, p)
  ref <- file.path(d, "ref.csv")
  utils::write.csv(h, ref, row.names = FALSE, quote = FALSE)
  expect_identical(aw_hash(p), aw_hash(ref))
  # ld_update_history() drops days older than keep_days: the new file starts later.
  h2 <- ld_update_history(ld_read_history(p), "2026-01-11", c("NYY", "BOS"), c(1510, 1490), keep_days = 5L)
  expect_true(is.na(aw_err(ld_write_history(h2, p, keep_days = 5L))))
  expect_equal(min(ld_read_history(p)$date), "2026-01-06")
  expect_length(aw_temp_files(d), 0L)
})

test_that("ratings history: a file cut down to its newest day is refused", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "ratings_history.csv")
  h <- aw_history("2026-01-01", 10)
  ld_write_history(h, p)
  before <- aw_hash(p)
  msg <- aw_err(ld_write_history(h[h$date == max(h$date), , drop = FALSE], p))
  expect_true(!is.na(msg) && grepl("shrink from 20 to 2 rows", msg, fixed = TRUE))
  expect_identical(aw_hash(p), before)
  expect_length(aw_temp_files(d), 0L)
})

test_that("ratings history: real file shape: a prune day and a same-day re-run pass, a cut is refused", {
  real <- file.path("data", "history", "ratings_history.csv")
  skip_if_not(file.exists(real), "data/history/ratings_history.csv not in this checkout")
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "ratings_history.csv")
  stopifnot(file.copy(real, p))
  h <- ld_read_history(p)
  last <- max(h$date)
  today <- h[h$date == last, , drop = FALSE]
  # Same-day re-run with the same teams (new values).
  same <- ld_update_history(h, last, today$team, today$value + 1)
  expect_true(is.na(aw_err(ld_write_history(same, p))))
  expect_equal(nrow(ld_read_history(p)), nrow(h))
  # Next day with the same teams (nothing old enough to prune yet).
  nxt <- format(as.Date(last) + 1L)
  expect_true(is.na(aw_err(ld_write_history(ld_update_history(ld_read_history(p), nxt, today$team, today$value), p))))
  expect_equal(nrow(ld_read_history(p)), nrow(h) + nrow(today))
  # A prune day: a day 401 days after the first date, so the writer drops the
  # first day's rows (LD_HISTORY_KEEP_DAYS = 400).
  first <- min(h$date)
  nxt <- format(as.Date(first) + LD_HISTORY_KEEP_DAYS + 1L)
  pruned <- ld_update_history(ld_read_history(p), nxt, today$team, today$value)
  expect_false(first %in% pruned$date)
  expect_true(is.na(aw_err(ld_write_history(pruned, p))))
  expect_equal(max(ld_read_history(p)$date), nxt)
  # Cut down to the newest day: refused, file unchanged.
  before <- aw_hash(p)
  cut <- pruned[pruned$date == nxt, , drop = FALSE]
  msg <- aw_err(ld_write_history(cut, p))
  expect_true(!is.na(msg) && grepl("shrink", msg, fixed = TRUE))
  expect_identical(aw_hash(p), before)
  expect_length(aw_temp_files(d), 0L)
})

test_that("ratings history: fewer rows inside the new file's date range is refused", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "ratings_history.csv")
  h <- aw_history("2026-01-01", 10)
  ld_write_history(h, p)
  before <- aw_hash(p)
  lost <- h[!(h$date == "2026-01-05" & h$team == "BOS"), , drop = FALSE]
  msg <- aw_err(ld_write_history(lost, p))
  expect_true(!is.na(msg) && grepl("shrink", msg, fixed = TRUE))
  expect_identical(aw_hash(p), before)
  # An empty new file is refused too.
  expect_false(is.na(aw_err(ld_write_history(h[0, ], p))))
  expect_identical(aw_hash(p), before)
  expect_length(aw_temp_files(d), 0L)
})

test_that("ratings history: a failed write or an unreadable existing file leaves the file", {
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  p <- file.path(d, "ratings_history.csv")
  ld_write_history(aw_history("2026-01-01", 3), p)
  before <- aw_hash(p)
  expect_false(is.na(aw_err(ld_write_history(aw_history("2026-01-01", 4), p,
                                             writer = function(df, tmp) aw_partial_writer(tmp)))))
  expect_false(is.na(aw_err(ld_write_history(aw_history("2026-01-01", 4), p, writer = function(df, tmp) {
    utils::write.csv(df, tmp, row.names = FALSE, quote = FALSE)
    warning(aw_close_warning)
  }))))
  expect_identical(aw_hash(p), before)
  expect_length(aw_temp_files(d), 0L)
  empty <- file.path(d, "empty.csv")
  invisible(file.create(empty))
  msg <- aw_err(ld_write_history(aw_history("2026-01-01", 4), empty))
  expect_true(!is.na(msg) && grepl("restore it from a backup", msg, fixed = TRUE))
  expect_equal(file.info(empty)$size, 0)
})

# ------------------------------------------------------------------------------
# Off-season monitor (build_offseason_monitor.R)
# ------------------------------------------------------------------------------
aw_load_monitor <- function() {
  env <- new.env()
  source("build_offseason_monitor.R", local = env)
  env
}

aw_edition <- function(week) {
  b <- list(weekStartDate = format(as.Date("2026-10-31") + (week - 1L) * 7L),
            weekEndDate = format(as.Date("2026-10-31") + (week - 1L) * 7L + 6L))
  list(weekNumber = week, weekStartDate = b$weekStartDate, weekEndDate = b$weekEndDate,
       publishDate = b$weekEndDate, isQuietWeek = TRUE, isFrozenWeek = FALSE,
       stateOfPlay = "Quiet week.", totalConfirmedCount = 0L, confirmedChanges = list(),
       reportedClaims = list(), expiredClaims = list(), laborEvents = list(),
       upcomingMilestones = list(), winterLeagueNotes = list(), sourcesVisited = list())
}

# A temp project: the baseline, a previous monitor with weeks 4 and 5 and an
# archive with weeks 1-3. Ingest, reconcile and logging are stubbed, so only
# the read of the previous files and the writes run for real.
aw_monitor_fixture <- function(env) {
  root <- aw_new_dir()
  cache <- file.path(root, "cache"); web <- file.path(root, "web")
  dir.create(cache); dir.create(file.path(web, "archive"), recursive = TRUE)
  jsonlite::write_json(list(asOf = "2026-10-29T03:13:00Z", league = list(), players = list()),
                       file.path(cache, "league_state_baseline.json"), auto_unbox = TRUE)
  prior <- list(version = "2026-2027.1.0", currentWeekNumber = 5L,
                availableEditions = lapply(5:4, function(w) list(weekNumber = w, isArchived = FALSE)),
                editions = lapply(5:4, aw_edition))
  writeLines(jsonlite::toJSON(prior, auto_unbox = TRUE, null = "null", pretty = TRUE),
             file.path(web, "offseason_monitor.json"))
  writeLines(jsonlite::toJSON(lapply(3:1, aw_edition), auto_unbox = TRUE, null = "null", pretty = TRUE),
             file.path(web, "archive", "offseason_2026_editions.json"))
  env$MLB_CACHE_ROOT <- cache
  env$WEB_DATA_DIR <- web
  env$WEB_JSON_CBT_PAYROLL_SHEET <- file.path(root, "no_cbt_sheet.json")
  env$log_info <- function(...) invisible(NULL)
  env$reconcile_state <- function(baseline_state, confirmed_deltas, as_of_timestamp = NULL) {
    list(staged_state = baseline_state, confirmed_events = list())
  }
  env$save_staged_state <- function(...) invisible(NULL)
  list(root = root,
       monitor = file.path(web, "offseason_monitor.json"),
       archive = file.path(web, "archive", "offseason_2026_editions.json"))
}

aw_run_monitor <- function(env) {
  env$build_offseason_monitor(force_quiet = TRUE, fixture_mode = TRUE, mock_date = "2026-12-12",
                              operating_status_override = "NORMAL")
}

test_that("offseason monitor: a normal run keeps the earlier editions (fixture check)", {
  env <- aw_load_monitor()
  fx <- aw_monitor_fixture(env); on.exit(unlink(fx$root, recursive = TRUE), add = TRUE)
  aw_run_monitor(env)
  m <- jsonlite::fromJSON(fx$monitor, simplifyVector = FALSE)
  expect_identical(vapply(m$editions, function(e) as.integer(e$weekNumber), integer(1)), c(7L, 5:4))
  expect_length(aw_temp_files(fx$root), 0L)
})

test_that("offseason monitor: a 0-byte previous monitor stops the build instead of starting over", {
  env <- aw_load_monitor()
  fx <- aw_monitor_fixture(env); on.exit(unlink(fx$root, recursive = TRUE), add = TRUE)
  writeBin(raw(0), fx$monitor)
  arch_before <- aw_hash(fx$archive)
  msg <- aw_err(aw_run_monitor(env))
  expect_true(!is.na(msg) && grepl("offseason_monitor.json exists but it is empty", msg, fixed = TRUE))
  expect_true(grepl("do not delete it", msg, fixed = TRUE))
  expect_equal(file.info(fx$monitor)$size, 0)
  expect_identical(aw_hash(fx$archive), arch_before)
})

test_that("offseason monitor: a cut-off edition archive stops the build", {
  env <- aw_load_monitor()
  fx <- aw_monitor_fixture(env); on.exit(unlink(fx$root, recursive = TRUE), add = TRUE)
  txt <- readChar(fx$archive, file.info(fx$archive)$size, useBytes = TRUE)
  writeChar(substr(txt, 1L, nchar(txt) %/% 2L), fx$archive, eos = NULL, useBytes = TRUE)
  mon_before <- aw_hash(fx$monitor)
  arch_before <- aw_hash(fx$archive)
  msg <- aw_err(aw_run_monitor(env))
  expect_true(!is.na(msg) && grepl("does not parse as JSON", msg, fixed = TRUE))
  expect_identical(aw_hash(fx$monitor), mon_before)
  expect_identical(aw_hash(fx$archive), arch_before)
})

test_that("offseason monitor: consolidate stops on a cut-off archive and writes atomically", {
  env <- aw_load_monitor()
  fx <- aw_monitor_fixture(env); on.exit(unlink(fx$root, recursive = TRUE), add = TRUE)
  writeBin(charToRaw("[{\"weekNumber\": 1,"), fx$archive)
  mon_before <- aw_hash(fx$monitor)
  msg <- aw_err(env$consolidate_offseason_files(fx$monitor, fx$archive))
  expect_true(!is.na(msg) && grepl("does not parse as JSON", msg, fixed = TRUE))
  expect_identical(aw_hash(fx$monitor), mon_before)
  expect_identical(env$read_prior_offseason_json(file.path(fx$root, "missing.json"), list()), list())
})

# ------------------------------------------------------------------------------
# The two former local copies now use the shared helper (no copy fallback).
# ------------------------------------------------------------------------------
test_that("write_text_atomic and rb_write_payload refuse a failed rename instead of copying", {
  env <- new.env()
  source("export_visual_media_index.R", local = env)
  source("mlb_rotation_bullpen.R", local = env)
  d <- aw_new_dir(); on.exit(unlink(d, recursive = TRUE), add = TRUE)
  for (fn in list(function(p) env$write_text_atomic("{\"a\":1}", p),
                  function(p) env$rb_write_payload(list(a = 1L), p))) {
    blocked <- tempfile("blocked-", tmpdir = d)
    dir.create(blocked)
    msg <- aw_err(fn(blocked))
    expect_true(!is.na(msg) && grepl("rename", msg))
    expect_true(dir.exists(blocked))
    good <- file.path(d, "ok", "out.json")
    expect_true(is.na(aw_err(fn(good))))
    expect_true(is.list(jsonlite::fromJSON(good, simplifyVector = FALSE)))
  }
  expect_length(aw_temp_files(d), 0L)
  expect_false(any(file.exists(file.path(d, "ok", "out.json.tmp"))))
})
