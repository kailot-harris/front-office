# tests/test_rebuild_record_gate.R  (NFL_analytics#456)
# Assertion H judges an undated, content-hash-stamped file by when it was last
# REBUILT (the local rebuild record, R/rebuild_record.R), not by when its
# content last changed (the manifest's generated_at). Offline, temp dirs only.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
suppressPackageStartupMessages(library(jsonlite))
root <- normalizePath(getwd(), winslash = "/")
source("tools/publish_web.R")
setwd(root)

ok("rebuild record helpers are defined", exists("rebuild_record_note", mode = "function") &&
     exists("rebuild_record_read", mode = "function"))

SIDE <- "passing_index.standard_scores.json"
# Payloads: one dated file, one payload-stamped undated file, and one undated
# file with no stamp of its own (stamped by manifest:content_hash).
mk <- function() {
  d <- tempfile("rr_"); dir.create(d)
  w <- function(f, x) writeLines(toJSON(x, auto_unbox = TRUE, null = "null"), file.path(d, f))
  w("matchups_current_week.json", list(generated_at = "2026-12-20T05:00:00Z", matchups = list(
    list(week = 1, gameday = "2026-12-12", is_completed = TRUE),
    list(week = 2, gameday = "2026-12-19", is_completed = TRUE))))
  w("standings_projections.json", list(generated_at = "2026-12-20T05:00:00Z", teams = list()))
  writeLines('{"standard_scores": {"season": 2026}}', file.path(d, SIDE))
  d
}
SCHED <- "2026-12-19"
old <- as.POSIXct("2026-12-10 23:03:24", tz = "UTC")   # last content change
today <- as.POSIXct("2026-12-20 07:05:00", tz = "UTC")

# Content written 2026-12-10, then rebuilt byte-identical on 2026-12-20: the
# manifest keeps generated_at = 2026-12-10 (lag 9 > 8).
d <- mk()
write_data_manifest(d, schedule_through_date = SCHED, now = old)
write_data_manifest(d, schedule_through_date = SCHED, now = today)
m <- fromJSON(file.path(d, "data_manifest.json"), simplifyVector = FALSE)
ok("setup: sidecar keeps the old generated_at (content unchanged)",
   identical(m$datasets[[SIDE]]$generated_at, "2026-12-10T23:03:24Z") &&
     identical(m$datasets[[SIDE]]$stamp_source, "manifest:content_hash"))

rr <- tempfile("rebuild_record_", fileext = ".json")
H <- function(rec = rr) .assert_manifest_and_coverage(d, schedule_through_date = SCHED, rebuild_record = rec, now = today)
note <- function(files, at) rebuild_record_note(file.path(d, files), path = rr, now = at, data_dir = d)

# 1. unchanged content, rebuilt today -> pass
note(SIDE, today)
h <- H()
ok("unchanged content rebuilt today passes H", isTRUE(h$pass))
ok("the line names the rebuilt time", any(grepl(SIDE, h$detail, fixed = TRUE) &
                                          grepl("rebuilt_at=2026-12-20T07:05:00Z", h$detail, fixed = TRUE)))

# 2. not rebuilt for 9 days -> fail
unlink(rr); note(SIDE, old)
h <- H()
ok("not rebuilt for 9 days fails H as [LAGGING]", !isTRUE(h$pass) && identical(h$lagging, SIDE))

# 3. rebuilt time missing -> fail (no record, no entry, unreadable, bad stamp)
unlink(rr)
h <- H()
ok("no rebuild record fails H as [MISSING]", !isTRUE(h$pass) && SIDE %in% h$missing)
note("some_other.json", today)
h <- H()
ok("record without an entry for the file fails H", !isTRUE(h$pass) && SIDE %in% h$missing)
writeLines("{ not json", rr)
h <- H()
ok("unreadable record fails H", !isTRUE(h$pass) && SIDE %in% h$missing)
writeLines(toJSON(list(schema_version = 1, files = setNames(list("yesterday"), SIDE)), auto_unbox = TRUE), rr)
h <- H()
ok("non-ISO rebuilt time fails H", !isTRUE(h$pass) && SIDE %in% h$missing)

# 3b. bad entries name the reason; a time in the future fails; 8-day boundary
wr <- function(v) writeLines(toJSON(list(schema_version = 1, files = setNames(list(v), SIDE)), auto_unbox = TRUE), rr)
wr(12345)
h <- H()
ok("entry of the wrong type fails H and says so", !isTRUE(h$pass) && SIDE %in% h$missing &&
     any(grepl("entry is not a time stamp", h$detail, fixed = TRUE)))
writeLines(sprintf('{"schema_version": 1, "files": {"%s": null}}', SIDE), rr)
h <- H()
ok("a JSON null entry fails H and is reported as null, not missing",
   SIDE %in% h$missing && any(grepl("entry is null", h$detail, fixed = TRUE)))
wr("yesterday")
h <- H()
ok("non-ISO entry message says it is not ISO", any(grepl("entry is not ISO-8601 UTC: yesterday", h$detail, fixed = TRUE)))
wr("2027-01-05T00:00:00Z")
h <- H()
ok("rebuilt time more than a day in the future fails H", !isTRUE(h$pass) && SIDE %in% h$missing &&
     any(grepl("in the future", h$detail, fixed = TRUE)))
wr("2026-12-21T05:00:00Z")
ok("rebuilt time less than a day ahead (clock skew) passes", isTRUE(H()$pass))
wr("2026-12-11T05:00:00Z")   # schedule 2026-12-19 - 8 days
# Judged exactly 8 days after the rebuild (the clock limit too): at `today` the clock
# check of NFL_analytics#467 would fail it, which test_gate_h_clock.R covers.
ok("exactly max_lag_days (8) passes", isTRUE(.assert_manifest_and_coverage(d, schedule_through_date = SCHED, rebuild_record = rr,
                                                                       now = as.POSIXct("2026-12-19 05:00:00", tz = "UTC"))$pass))
wr("2026-12-10T23:59:59Z")   # 9 days
ok("max_lag_days + 1 (9) fails as [LAGGING]", identical(H()$lagging, SIDE))

# 4. dated and payload-stamped files are unaffected: with only the sidecar in
# the record, they are judged exactly as before.
unlink(rr); note(SIDE, today)
h <- H()
ok("dated file still judged by through_date", any(grepl("[OK]", h$detail, fixed = TRUE) &
     grepl("matchups_current_week.json", h$detail, fixed = TRUE) &
     grepl("through_date=2026-12-19", h$detail, fixed = TRUE)))
ok("payload-stamped undated file still judged by generated_at, needs no record entry",
   any(grepl("standings_projections.json", h$detail, fixed = TRUE) &
         grepl("generated_at=2026-12-20T05:00:00Z", h$detail, fixed = TRUE)))
h2 <- .assert_manifest_and_coverage(d, schedule_through_date = "2026-12-31", rebuild_record = rr, now = today)
ok("dated file still lags on the schedule", "matchups_current_week.json" %in% h2$lagging)

# --- the writer ---------------------------------------------------------------
unlink(rr)
note(c("a.json", "b.json"), old)
note("b.json", today)
r <- rebuild_record_read(rr)
ok("note keeps other entries and updates the named one",
   identical(r$files$a.json, "2026-12-10T23:03:24Z") && identical(r$files$b.json, "2026-12-20T07:05:00Z"))
ok("note stores basenames only", {
  note("c.json", today)
  identical(rebuild_record_read(rr)$files$c.json, "2026-12-20T07:05:00Z")
})
ok("a file outside the published folder is not noted", {
  other <- tempfile("elsewhere_"); dir.create(other)
  rebuild_record_note(file.path(other, "e.json"), path = rr, now = today, data_dir = d)
  is.null(rebuild_record_read(rr)$files$e.json)
})
writeLines("{ not json", rr)
note("d.json", today)
r <- rebuild_record_read(rr)
ok("an unreadable record is replaced, keeping only what this run noted",
   identical(names(r$files), "d.json"))
ok("note never raises on an unwritable path",
   is.null(tryCatch({ rebuild_record_note(file.path(d, "x.json"), path = file.path(d, "no", "such", "dir", "r.json"), now = today, data_dir = d); NULL },
                    error = function(e) "raised")))
ok("no temp file left beside the record", !length(list.files(dirname(rr), pattern = "^[.].*rebuild_record.*[.]tmp$", all.files = TRUE)))
ok("default record path is under logs/ and is gitignored",
   identical(basename(dirname(rebuild_record_path())), "logs") &&
     identical(suppressWarnings(system2("git", c("check-ignore", "-q", "logs/rebuild_record.json"))), 0L))

# --- every writer of a gated file notes it -------------------------------------
# A real export run needs the pipeline caches, so this checks the code path: the
# note sits right after the write, in a step that is not skipped (the
# NFL_analytics#458 fault: the team-EPA step sat behind an exists() guard).
ex <- readLines("export_web_datasets.R", warn = FALSE)
w <- grep('write_json_clean(ep_ss$block, "team_epa_profiles.standard_scores.json")', ex, fixed = TRUE)
n <- grep('rebuild_record_note(file.path(WEB_DATA_DIR, "team_epa_profiles.standard_scores.json"))', ex, fixed = TRUE)
ok("exporter notes the team-EPA sidecar right after writing it", length(w) == 1 && length(n) == 1 && n > w && n - w <= 3)
ok("the team-EPA step is not behind an exists() guard",
   !any(grepl('exists\\("attach_team_epa_standard_scores"', ex)))
ok("team standard-score functions are loaded when the exporter is sourced", {
  e <- new.env(); f <- tempfile(fileext = ".R")
  writeLines(c('suppressPackageStartupMessages(source("config.R")); suppressPackageStartupMessages(source("export_web_datasets.R"))',
               'cat(exists("attach_team_epa_standard_scores", mode = "function"))'), f)
  identical(tail(suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), shQuote(f), stdout = TRUE, stderr = FALSE)), 1), "TRUE")
})
pb <- readLines("build_passing_dataset.R", warn = FALSE)
ok("passing builder notes passing_index.json after writing it",
   any(grepl("rebuild_record_note(index_path)", pb, fixed = TRUE)))

unlink(c(d, rr), recursive = TRUE)
cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0) quit(status = 1)
