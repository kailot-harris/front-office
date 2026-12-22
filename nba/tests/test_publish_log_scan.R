# ==============================================================================
# tests/test_publish_log_scan.R
#
# Publish gate assertion D (.scan_stage_warnings / .assert_log_scan) in
# tools/publish_web.R: the stage scan of the pipeline log must count the
# runner's [WARN], [FAIL] and [FAILED] lines from the latest run only, and stay
# non-fatal unless fail_on_warnings is set. The log lines are written inline;
# they describe the runner's own messages, not any sports data.
#
# Usage: Rscript tests/test_publish_log_scan.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})

old_wd <- getwd()
setwd(REPO_ROOT)
source(file.path(REPO_ROOT, "tools", "publish_web.R"))
setwd(old_wd)

n_pass <- 0L
n_fail <- 0L
check <- function(cond, label) {
  if (isTRUE(cond)) {
    n_pass <<- n_pass + 1L
    cat("  PASS:", label, "\n")
  } else {
    n_fail <<- n_fail + 1L
    cat("  FAIL:", label, "\n")
  }
}

log_lines <- c(
  ">>> NBA QUANTITATIVE ENGINE v5.0 STARTED: earlier run",
  "  >>> [FAILED] build_old_stage.R: from the earlier run",
  ">>> NBA QUANTITATIVE ENGINE v5.0 STARTED: latest run",
  ">>> [OK] build_ok_stage.R",
  "  >>> [FAILED] build_momentum_dataset.R: non-numeric argument to mathematical function",
  ">>> [WARN] build_x.R: declared output 'x.json' was NOT rewritten",
  ">>> [FAIL] build_y.R: output check failed",
  "Warning message: unrelated text mentioning FAILED without the marker")

cat("\n[1] stage scan counts [FAILED] lines\n")
hits <- .scan_stage_warnings(log_lines)
check(any(grepl("[FAILED] build_momentum_dataset.R", hits, fixed = TRUE)),
      "assertion D matches a '>>> [FAILED] <stage>: <message>' line")
check(length(hits) == 3L, "assertion D counts [FAILED], [WARN] and [FAIL] lines of the latest run only")
check(!any(grepl("build_old_stage.R", hits, fixed = TRUE)), "lines before the last run-start banner are ignored")

cat("\n[2] assertion D stays non-fatal by default\n")
d <- .assert_log_scan(log_lines, fail_on_warnings = FALSE)
check(identical(d$id, "D") && isTRUE(d$pass) && isFALSE(d$fatal),
      "a [FAILED] line is reported but does not fail the gate when non-fatal")
check(grepl("^3 stage warning", d$summary), "summary reports the [FAILED] line in its count")
d_fatal <- .assert_log_scan(log_lines[c(3, 5)], fail_on_warnings = TRUE)
check(isFALSE(d_fatal$pass), "a lone [FAILED] line fails the gate when fail_on_warnings is set")

cat("\n[3] an isolated cap-sheet failure keeps the last good file without blocking\n")
cap_log <- c(log_lines[3], ">>> [CAP-SHEET-FAILED] keeping the last good cba_cap_sheet.json: x")
check(identical(.pw_kept_files(cap_log), "cba_cap_sheet.json"), "the marker exempts only the cap sheet")
check(length(.pw_kept_files(log_lines)) == 0L, "nothing is exempt without the marker")
check(length(.pw_kept_files(c(cap_log[2], log_lines))) == 0L, "a marker from an earlier run exempts nothing")
d_cap <- .assert_log_scan(cap_log, fail_on_warnings = TRUE)
check(isTRUE(d_cap$pass) && grepl("cap sheet FAILED", d_cap$summary), "D reports it and never fails on it")
hot_log <- c(log_lines[3], ">>> [HOT-PLAYERS-FAILED] keeping the last good hot_players.json")
hp_dir <- tempfile("hp"); dir.create(hp_dir)
writeLines('{"season":"2026-27","generated_at":"2026-12-13T08:00:00Z","windows":[],"boards":[]}', file.path(hp_dir, "hot_players.json"))
t0 <- as.POSIXct("2026-12-21 08:00", tz = "UTC")
check(identical(.pw_kept_files(hot_log, hp_dir, 2027L), "hot_players.json"), "the Hot Players marker exempts only hot_players.json")
check(identical(.pw_kept_files(c(cap_log, hot_log[2]), hp_dir, 2027L), c("cba_cap_sheet.json", "hot_players.json")), "both markers exempt both files")
check(identical(.pw_kept_files(hot_log, hp_dir, 2028L), "hot_players.json"), "last season's kept board is kept too (owner: only alert)")
check(!length(.pw_kept_files(hot_log, tempfile(), 2027L)), "a missing Hot Players file is not exempt")
real <- c(log_lines[3], "\n>>> [STAGE] Hot Players board (build_hot_players.R)...", ">>> [HOT-PLAYERS-FAILED] keeping the last good hot_players.json: x")
d8 <- .assert_log_scan(real, TRUE, hp_dir, 2027L, t0)
check(isTRUE(d8$pass) && grepl("built 8 day(s) ago (WARN: stale; not counted as a failure)", d8$summary, fixed = TRUE) && any(grepl("[WARN]     the kept hot_players.json was built 8 days ago", d8$detail, fixed = TRUE)), "an 8-day-old kept board in season passes D even in strict mode and is flagged stale")
d2 <- .assert_log_scan(real, FALSE, hp_dir, 2027L, as.POSIXct("2026-12-15 09:00", tz = "UTC"))
check(isTRUE(d2$pass) && !grepl("stale", d2$summary) && !any(grepl("kept hot_players.json was built", d2$detail, fixed = TRUE)), "a 2-day-old kept board is not flagged")
dn <- .assert_log_scan(real, FALSE, hp_dir, 2028L, t0)
check(isTRUE(dn$pass) && !isTRUE(dn$fatal) && grepl("WARN: wrong season", dn$summary, fixed = TRUE) && any(grepl("WRONG SEASON", dn$detail, fixed = TRUE)), "a kept board from last season warns and passes D in default mode")
ds <- .assert_log_scan(real, TRUE, hp_dir, 2028L, t0)
check(isTRUE(ds$pass) && grepl("wrong season", ds$summary) && !grepl("stale", ds$summary), "it passes D in strict mode too, and reads differently from the stale warning")
bad_dir <- tempfile("hpb"); dir.create(bad_dir); writeLines("{", file.path(bad_dir, "hot_players.json"))
check(!length(.pw_kept_files(hot_log, bad_dir, 2027L)), "an unreadable kept board is not exempt")
db <- .assert_log_scan(real, FALSE, bad_dir, 2027L, t0)
check(!isTRUE(db$pass) && isTRUE(db$fatal) && any(grepl("no readable", db$detail)), "a failed stage with no readable board fails D")
check(!any(grepl("ISOLATED.*HOT-PLAYERS", db$detail)) && grepl("no readable board to keep (fatal)", db$summary, fixed = TRUE) && !grepl("not counted", db$summary), "a fatal missing board is not described as isolated")
writeLines('{"season":"x"}', file.path(bad_dir, "hot_players.json"))
check(!.pw_hot_players_kept(bad_dir, 2027L)$readable, "a season that is not YYYY-YY is not a readable board")
check(grepl("Hot Players FAILED", .assert_log_scan(hot_log, TRUE, hp_dir, 2027L)$summary) && isTRUE(.assert_log_scan(hot_log, TRUE, hp_dir, 2027L)$pass), "D reports a Hot Players failure and never fails on it")
writeLines('{"season":"2026-27","generated_at":"2026-12-13T08:00:00Z"}', file.path(bad_dir, "hot_players.json"))
check(!.pw_hot_players_kept(bad_dir, 2027L)$readable && !length(.pw_kept_files(hot_log, bad_dir, 2027L)), "a file that is only a season (no windows or boards) is not a board to keep")
check(!isTRUE(.assert_log_scan(real, FALSE, bad_dir, 2027L, t0)$pass), "a failed stage with only a season on disk fails D")

cat("\n[4] an isolated Change board failure, the same rules\n")
cb_log <- c(log_lines[3], ">>> [CHANGE-BOARD-FAILED] keeping the last good change_board.json: x")
cb_real <- c(log_lines[3], "\n>>> [STAGE] Change board (build_change_board.R)...", ">>> [CHANGE-BOARD-FAILED] keeping the last good change_board.json: x")
cb_dir <- tempfile("cb"); dir.create(cb_dir)
writeLines('{"season":"2026-27","generated_at":"2026-12-13T08:00:00Z","through_date":"2026-12-12","date_display":"date","rules":{"q":0.1},"windows":[]}', file.path(cb_dir, "change_board.json"))
check(identical(.pw_kept_files(cb_log, cb_dir, 2027L), "change_board.json"), "the Change board marker exempts only change_board.json")
check(!length(.pw_kept_files(hot_log, cb_dir, 2027L)) && !length(.pw_kept_files(cb_log, hp_dir, 2027L)), "one board's marker never exempts the other board's file")
both_dir <- tempfile("both"); dir.create(both_dir)
invisible(file.copy(file.path(hp_dir, "hot_players.json"), both_dir)); invisible(file.copy(file.path(cb_dir, "change_board.json"), both_dir))
check(identical(.pw_kept_files(c(cap_log, hot_log[2], cb_log[2]), both_dir, 2027L), c("cba_cap_sheet.json", "hot_players.json", "change_board.json")), "all three markers exempt all three files")
check(identical(.pw_kept_files(cb_log, cb_dir, 2028L), "change_board.json"), "last season's kept Change board is kept too")
check(!length(.pw_kept_files(cb_log, tempfile(), 2027L)), "a missing change_board.json is not exempt")
c8 <- .assert_log_scan(cb_real, TRUE, cb_dir, 2027L, t0)
check(isTRUE(c8$pass) && grepl("Change board FAILED, last good file kept, built 8 day(s) ago (WARN: stale; not counted as a failure)", c8$summary, fixed = TRUE) &&
      any(grepl("[WARN]     the kept change_board.json was built 8 days ago; the Change board stage has failed since", c8$detail, fixed = TRUE)), "an 8-day-old kept Change board passes D even in strict mode and is flagged stale")
c2 <- .assert_log_scan(cb_real, FALSE, cb_dir, 2027L, as.POSIXct("2026-12-15 09:00", tz = "UTC"))
check(isTRUE(c2$pass) && !grepl("stale", c2$summary) && grepl("Change board FAILED, last good file kept, built 2 day(s) ago", c2$summary, fixed = TRUE), "a 2-day-old kept Change board is not flagged (3 days is the limit)")
c3 <- .assert_log_scan(cb_real, FALSE, cb_dir, 2027L, as.POSIXct("2026-12-16 09:00", tz = "UTC"))
c4 <- .assert_log_scan(cb_real, FALSE, cb_dir, 2027L, as.POSIXct("2026-12-17 09:00", tz = "UTC"))
check(!grepl("stale", c3$summary) && grepl("WARN: stale", c4$summary), "3 days old is not stale, 4 days is")
cn <- .assert_log_scan(cb_real, TRUE, cb_dir, 2028L, t0)
check(isTRUE(cn$pass) && !isTRUE(.assert_log_scan(cb_real, FALSE, cb_dir, 2028L, t0)$fatal) && grepl("Change board FAILED, kept board is season 2026-27, not 2027-28 (WARN: wrong season", cn$summary, fixed = TRUE) &&
      any(grepl("WRONG SEASON: the kept change_board.json", cn$detail, fixed = TRUE)), "a kept Change board from last season warns WRONG SEASON and never fails D")
cb_bad <- tempfile("cbb"); dir.create(cb_bad)
for (bad in c("{", '{"season":"2026-27"}', '{"season":"2026-27","windows":[]}', '{"season":"x","date_display":"date","rules":{},"windows":[]}',
              '{"season":"2026-27","rules":{},"windows":[]}', '{"season":"2026-27","date_display":"date","rules":{},"windows":[],"boards":[]}')) {
  writeLines(bad, file.path(cb_bad, "change_board.json"))
  cbd <- .assert_log_scan(cb_real, FALSE, cb_bad, 2027L, t0)
  check(!length(.pw_kept_files(cb_log, cb_bad, 2027L)) && !isTRUE(cbd$pass) && isTRUE(cbd$fatal) &&
        any(grepl("[BLOCK]", cbd$detail, fixed = TRUE) & grepl("no readable change_board.json to keep", cbd$detail, fixed = TRUE)) &&
        grepl("Change board FAILED and there is no readable board to keep (fatal)", cbd$summary, fixed = TRUE), sprintf("no readable Change board (%s) fails D", bad)) }
hb <- .assert_log_scan(c(real, cb_real[3]), FALSE, both_dir, 2027L, t0)
check(isTRUE(hb$pass) && grepl("Hot Players FAILED", hb$summary) && grepl("Change board FAILED", hb$summary) && sum(grepl("ISOLATED", hb$detail)) == 2L, "both boards failing at once: both reported, both isolated, D passes")
hx <- .assert_log_scan(c(real, cb_real[3]), FALSE, hp_dir, 2027L, t0)
check(!isTRUE(hx$pass) && grepl("Hot Players FAILED, last good file kept", hx$summary) && grepl("Change board FAILED and there is no readable", hx$summary), "a missing Change board fails D even when Hot Players is kept")
later <- Sys.time() + 3600
setwd(REPO_ROOT)
for (a in list(.assert_mtime_freshness, .assert_payload_provenance)) {
  blocked <- basename(a(later)$stale)
  kept <- basename(a(later, "cba_cap_sheet.json")$stale)
  check("cba_cap_sheet.json" %in% blocked && identical(setdiff(blocked, kept), "cba_cap_sheet.json"),
        "a kept cap sheet is not counted stale; every other file still is")
}
setwd(old_wd)

cat(sprintf("\n%d passed, %d failed\n", n_pass, n_fail))
if (n_fail > 0L) quit(status = 1L)
