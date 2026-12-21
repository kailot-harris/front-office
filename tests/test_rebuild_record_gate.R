# ==============================================================================
# tests/test_rebuild_record_gate.R (NBA_analytics#583)
#
# Publish gate assertion H judges an undated, content-hash-stamped file by when
# it was last REBUILT (the local record, R/rebuild_record.R), not by when its
# content last changed (the manifest's generated_at). Offline, temp dirs only.
# The writers' own notes are tested in tests/test_simulator_stand_ins.R and
# tests/test_shot_chart_stage.R; section (e) here checks that the manual tool
# tools/attach_projection_standard_scores.R leaves none.
#
# Usage: Rscript tests/test_rebuild_record_gate.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)
# Never touch this checkout's own record: these files have real published names.
rr <- tempfile("rebuild_record_", fileext = ".json")
Sys.setenv(NBA_REBUILD_RECORD = rr)
source(file.path(REPO_ROOT, "tools", "publish_web.R"))
source(file.path(REPO_ROOT, "tools", "write_data_manifest.R"))

n_pass <- 0L; n_fail <- 0L
check <- function(cond, label) {
  if (isTRUE(cond)) { n_pass <<- n_pass + 1L; cat("  PASS:", label, "\n") }
  else { n_fail <<- n_fail + 1L; cat("  FAIL:", label, "\n") }
}

SIDE  <- "projections_season_players.standard_scores.json"   # max_lag_days 10
SCHED <- "2026-12-29"
old   <- as.POSIXct("2026-12-18 08:14:19", tz = "UTC")   # last content change
today <- as.POSIXct("2026-12-30 07:25:00", tz = "UTC")

d <- tempfile("rr_data_"); dir.create(d)
w <- function(f, x) writeLines(jsonlite::toJSON(x, auto_unbox = TRUE), file.path(d, f))
w("defensive_metrics.json", list(throughDate = SCHED, generatedAt = "2026-12-30T07:20:00Z"))   # dated
w("live_params.json", list(generated_at = "2026-12-30T07:24:00Z", a = 1))                      # undated, own stamp
w(SIDE, list(standard_scores = list(season = "2026-27")))                                      # undated, no stamp

write_data_manifest(data_dir = d, now = old)
write_data_manifest(data_dir = d, now = today)
e <- jsonlite::fromJSON(file.path(d, "data_manifest.json"), simplifyVector = FALSE)$datasets[[SIDE]]
check(identical(e$generated_at, "2026-12-18T08:14:19Z") && identical(e$stamp_source, "manifest:content_hash") &&
        identical(e$through_date_source, "not_game_dated") && identical(e$max_lag_days, 10L),
      "setup: rebuilt with the same content, the manifest keeps the 11-day-old generated_at")

H <- function(sched = SCHED, now = today) .assert_manifest_and_coverage(
  d, schedule_through_date = sched, schedule_path = file.path(d, "no_cache.rds"), now = now)
note <- function(files, at) suppressMessages(
  rebuild_record_note(file.path(d, files), path = rr, now = at, data_dir = d))
raw <- function(v, ver = "1", dir = d) writeLines(
  sprintf('{"schema_version": %s, "data_dir": "%s", "files": {"%s": %s}}', ver,
          normalizePath(dir, winslash = "/"), SIDE, v), rr)
fails_with <- function(h, why) !isTRUE(h$pass) && identical(h$failing, SIDE) &&
  any(grepl("[NOREBUILD]", h$detail, fixed = TRUE) & grepl(SIDE, h$detail, fixed = TRUE) & grepl(why, h$detail, fixed = TRUE))

cat("\n(a) judged by the rebuilt time\n")
note(SIDE, today)
h <- H()
check(isTRUE(h$pass), "unchanged content rebuilt today passes H")
check(any(grepl(SIDE, h$detail, fixed = TRUE) & grepl("rebuilt=2026-12-30 lag=0d max=10d", h$detail, fixed = TRUE)),
      "its line shows the rebuilt date")
raw('"2026-12-19T05:00:00Z"')
check(isTRUE(H()$pass), "rebuilt exactly max_lag_days (10) before the schedule date passes")
raw('"2026-12-19T04:59:59Z"')   # 23:59:59 on 2026-12-18 US Eastern, already the 19th in UTC
h <- H()
check(!isTRUE(h$pass) && identical(h$failing, SIDE) && any(grepl("\\[LAGGING\\].*lag=11d max=10d", h$detail)),
      "rebuilt 11 days before, by the US Eastern date, fails H as [LAGGING]")
local({
  # Fresh generated_at (content just changed), old rebuilt time: the record decides.
  mp <- file.path(d, "data_manifest.json"); keep <- readLines(mp); on.exit(writeLines(keep, mp))
  writeLines(gsub("2026-12-18T08:14:19Z", "2026-12-30T07:25:00Z", keep, fixed = TRUE), mp)
  check(identical(H()$failing, SIDE), "a fresh generated_at does not rescue an old rebuilt time")
})

cat("\n(b) no usable rebuilt time fails closed\n")
unlink(rr)
check(fails_with(H(), "record missing or unreadable"), "no record fails H")
writeLines("{ not json", rr)
check(fails_with(H(), "record missing or unreadable"), "unreadable record fails H")
raw('"2026-12-30T07:25:00Z"', ver = "2")
check(fails_with(H(), "of another schema version"), "a record of another schema version fails H")
d2 <- tempfile("rr_other_"); dir.create(d2)
raw('"2026-12-30T07:25:00Z"', dir = d2)
check(fails_with(H(), "record is for another data folder"), "another checkout's record fails H")
writeLines(sprintf('{"schema_version": 1, "files": {"%s": "2026-12-30T07:25:00Z"}}', SIDE), rr)
check(fails_with(H(), "record is for another data folder: none named"), "a record that names no folder fails H")
writeLines('{"schema_version": 1}', rr)
check(fails_with(H(), "record missing or unreadable"), "a JSON file that is not a record fails H")
writeLines('["2026-12-30T07:25:00Z"]', rr)
check(fails_with(H(), "record missing or unreadable"), "a bare JSON array fails H")
unlink(rr); note("some_other.json", today)
check(fails_with(H(), "no entry for this file") && fails_with(H(), "does not call rebuild_record_note()"),
      "no entry for the file fails H and says what to fix")
raw("null")
check(fails_with(H(), "entry is null"), "a null entry fails H")
raw("12345")
check(fails_with(H(), "entry is not a time stamp"), "an entry of the wrong type fails H")
raw('["2026-12-30T07:25:00Z", "2026-12-30T07:25:00Z"]')
check(fails_with(H(), "entry is not a time stamp"), "a list entry fails H")
raw('"yesterday"')
check(fails_with(H(), "entry is not ISO-8601 UTC: yesterday"), "a non-ISO time fails H")
raw('"2026-12-31T07:25:01Z"')
check(fails_with(H(), "more than a day in the future"), "a time more than a day in the future fails H")
raw('"2026-12-31T07:24:59Z"')
check(isTRUE(H()$pass), "a time less than a day ahead (clock skew) passes")

cat("\n(c) other files are judged as before\n")
unlink(rr); note(SIDE, today)
h <- H()
check(any(grepl("\\[OK\\] +defensive_metrics\\.json +through=2026-12-29 lag=0d", h$detail)),
      "dated file judged by through_date, needs no record entry")
check(any(grepl("\\[UNDATED\\] +live_params\\.json +generated=2026-12-30", h$detail)),
      "undated file with its own stamp judged by generated_at, needs no record entry")
note(c("defensive_metrics.json", "live_params.json", SIDE), as.POSIXct("2027-01-05 07:00:00", tz = "UTC"))
h <- H("2027-01-05", now = as.POSIXct("2027-01-05 08:00:00", tz = "UTC"))
check(setequal(h$failing, c("defensive_metrics.json", "live_params.json")),
      "a fresh record entry does not rescue a lagging dated or self-stamped file")
unlink(rr)
check(isTRUE(H(sched = NULL)$pass), "no schedule cache (CI, sandbox): completeness only, as before")

cat("\n(d) the record itself\n")
note(c("a.json", "b.json"), old); note("b.json", today)
r <- rebuild_record_read(rr)
check(identical(r$files$a.json, "2026-12-18T08:14:19Z") && identical(r$files$b.json, "2026-12-30T07:25:00Z"),
      "a note updates the named file and keeps the others, keyed by basename")
suppressMessages(rebuild_record_note(file.path(d2, "c.json"), path = rr, now = today, data_dir = d2))
check(identical(names(rebuild_record_read(rr)$files), "c.json"),
      "a note from another data folder does not inherit this folder's entries")
unlink(rr); note(c("a.json", "b.json"), today)
other <- tempfile("elsewhere_"); dir.create(other)
suppressMessages(rebuild_record_note(file.path(other, "e.json"), path = rr, now = today, data_dir = d))
check(is.null(rebuild_record_read(rr)$files$e.json), "a file outside the published folder is not noted")
writeLines("{ not json", rr); note("d.json", today)
check(identical(names(rebuild_record_read(rr)$files), "d.json"),
      "an unreadable record is replaced by what this run noted, nothing more")
blocker <- tempfile("blocker_"); writeLines("x", blocker)
said <- capture.output(type = "message", res <- tryCatch(suppressWarnings(
  rebuild_record_note(file.path(d, "x.json"), path = file.path(blocker, "r.json"), now = today, data_dir = d)),
  error = function(e) "raised"))
check(identical(res, FALSE), "a failed note returns FALSE and never raises")
check(length(.scan_stage_warnings(said)) == 1L, "and its log line is one gate assertion D reports")
local({
  Sys.unsetenv("NBA_REBUILD_RECORD"); on.exit(Sys.setenv(NBA_REBUILD_RECORD = rr))
  check(identical(rebuild_record_path(), file.path(CACHE_DIR, "rebuild_record.json")), "default path is cache/rebuild_record.json")
})
check(identical(suppressWarnings(system2("git", c("check-ignore", "-q", "cache/rebuild_record.json"))), 0L),
      "cache/rebuild_record.json is gitignored")

cat("\n(e) the manual standard-scores tool never marks files as rebuilt\n")
# A copy of the repo's layout, so the tool runs on ITS published folder with
# config.R and the record helper available: the state in which a stray note
# would be recorded.
rt <- tempfile("proj_ss_root_"); rdata <- file.path(rt, "web", "public", "data")
for (p in c("tools", "R")) dir.create(file.path(rt, p), recursive = TRUE)
dir.create(rdata, recursive = TRUE)
invisible(file.copy("config.R", rt))
invisible(file.copy(list.files("R", pattern = "[.]R$", full.names = TRUE), file.path(rt, "R")))
invisible(file.copy("tools/attach_projection_standard_scores.R", file.path(rt, "tools")))
i <- seq_len(24L)
players <- data.frame(
  player_id = as.character(1000L + i), player_name = paste("Player", i), team = "AAA",
  position = rep(c("G", "F"), length.out = 24L), proj_games = 50 + i, proj_pts = 5 + i, proj_reb = 2 + i / 4,
  proj_ast = 1 + i / 5, proj_pts_total = 300 + 10 * i, pts_zscore = (i - 12.5) / 7, pra_zscore = (i - 12.5) / 7,
  is_outlier = FALSE, stringsAsFactors = FALSE)
jsonlite::write_json(players, file.path(rdata, "projections_season_players.json"), pretty = TRUE, auto_unbox = TRUE, na = "null")
jsonlite::write_json(list(season_label = "2026-2027"), file.path(rdata, "projections_models_metadata.json"), auto_unbox = TRUE)
unlink(rr)
rc <- system2(file.path(R.home("bin"), "Rscript"),
              shQuote(file.path(rt, "tools", "attach_projection_standard_scores.R")), stdout = FALSE, stderr = FALSE)
check(rc == 0L && file.exists(file.path(rdata, SIDE)), "the tool rewrites its published folder")
check(!file.exists(rr) && !file.exists(file.path(rt, "cache", "rebuild_record.json")), "and leaves no rebuild record")

cat("\n(f) every file judged by the record has a writer that notes it\n")
# From the code itself: the .json names reachable from each rebuild_record_note()
# call in `path`, directly or through `name <- ...` assignments in that file.
noted_files <- function(path) {
  calls <- list(); defs <- list()
  walk <- function(x) {
    if (is.call(x)) {
      fn <- if (is.name(x[[1]])) as.character(x[[1]]) else ""
      if (fn == "rebuild_record_note") calls[[length(calls) + 1L]] <<- x
      if (fn %in% c("<-", "=") && is.name(x[[2]])) defs[[length(defs) + 1L]] <<- list(as.character(x[[2]]), x[[3]])
    }
    if (is.call(x) || is.expression(x)) for (i in seq_along(x)) if (!identical(x[[i]], quote(expr = ))) walk(x[[i]])
  }
  walk(parse(path, keep.source = FALSE))
  json_in <- function(x) {
    if (is.character(x)) return(basename(x[grepl("[.]json$", x)]))
    if (is.call(x)) return(unlist(lapply(as.list(x)[-1], json_in)))
    if (is.name(x)) return(unlist(lapply(defs, function(a) if (identical(a[[1]], as.character(x)) && is.call(a[[2]]) &&
                                                               identical(a[[2]][[1]], quote(file.path))) json_in(a[[2]]))))
    character(0)
  }
  unique(as.character(unlist(lapply(calls, function(k) json_in(k[[2]])))))
}
ds <- jsonlite::fromJSON(file.path("web", "public", "data", "data_manifest.json"), simplifyVector = FALSE)$datasets
judged <- names(Filter(function(e) identical(e$stamp_source, "manifest:content_hash") &&
                         identical(e$through_date_source, "not_game_dated") && !isTRUE(e$static), ds))
check(SIDE %in% judged && "shots_index.json" %in% judged,
      sprintf("the committed manifest has files judged by the record (%d)", length(judged)))
for (f in judged) {
  b <- DM_SPEC[[f]]$builder
  check(length(b) == 1L && file.exists(b) && f %in% noted_files(b),
        sprintf("%s: its writer %s calls rebuild_record_note() for it", f, paste(b, collapse = " ")))
}

unlink(c(d, d2, rr, other, blocker, rt), recursive = TRUE)
cat(sprintf("\n%d passed, %d failed\n", n_pass, n_fail))
quit(status = if (n_fail == 0L) 0L else 1L)
