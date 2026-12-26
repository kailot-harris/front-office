# tests/test_gate_h_clock.R  (NFL_analytics#467, owner choice D2 of 2026-12-21)
# Publish gate assertion H also ages every non-static file against the clock,
# by when its writer last RAN (payload stamp, or the local rebuild record for
# files with no run stamp of their own): a warning over 48 h, a failure over
# 8 days, even when the schedule date is unknown or equals the file's date.
# Missing, unreadable or future times and an unknown clock fail closed.
# Offline, temp dirs and a temp rebuild record only.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
suppressPackageStartupMessages(library(jsonlite))
root <- normalizePath(getwd(), winslash = "/")
source("tools/publish_web.R")
setwd(root)

ok("clock limits are 48 h (warn) and 8 days (block)",
   identical(.PW_CLOCK_WARN_HOURS, 48) && identical(.PW_CLOCK_BLOCK_DAYS, 8) &&
     all(c("visual_media_index.json", "player_wpa.json") %in% .PW_CLOCK_BY_RECORD))

iso <- function(t) format(t, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
NOW <- as.POSIXct("2026-12-21 13:00:00", tz = "UTC")
SIDE <- "passing_index.standard_scores.json"
VMI <- "visual_media_index.json"
WPA <- "player_wpa.json"
REC <- c(SIDE, VMI, WPA)   # files judged by the rebuild record
rr <- tempfile("rebuild_record_", fileext = ".json")

# One game-dated file, one payload-stamped undated file, one content-hash file
# and the media catalog (stamped by its newest item, a content time).
# `run` = when the writers last ran; `last_game` = latest completed game.
mk <- function(run, last_game = as.Date(run), item = as.POSIXct("2026-12-16 13:01:53", tz = "UTC"), wpa_item = item) {
  d <- tempfile("clk_"); dir.create(d)
  w <- function(f, x) writeLines(toJSON(x, auto_unbox = TRUE, null = "null"), file.path(d, f))
  lg <- as.Date(last_game)
  w("matchups_current_week.json", list(generated_at = iso(run), matchups = list(
    list(week = 1, gameday = format(lg - 7), is_completed = TRUE),
    list(week = 2, gameday = format(lg), is_completed = TRUE))))
  w("standings_projections.json", list(generated_at = iso(run), teams = list()))
  writeLines('{"standard_scores": {"season": 2026}}', file.path(d, SIDE))
  w(VMI, list(list(filename = "a.gif", generated_at = iso(item))))
  # player_wpa.json keeps its old generated_at when only the stamp would change.
  w(WPA, list(generated_at = iso(wpa_item), through_date = format(lg), players = list()))
  write_data_manifest(d, schedule_through_date = format(lg), now = run)
  d
}
note <- function(d, files, at) { unlink(rr); rebuild_record_note(file.path(d, files), path = rr, now = at, data_dir = d) }
H <- function(d, sched, now = NOW, rec = rr) .assert_manifest_and_coverage(d, schedule_through_date = sched, rebuild_record = rec, now = now)
has <- function(h, tag, f) any(grepl(tag, h$detail, fixed = TRUE) & grepl(f, h$detail, fixed = TRUE))

# 1. Normal publish morning: writers ran 3.5 h ago -> pass, no warning.
run <- NOW - 3.5 * 3600
d <- mk(run); note(d, REC, run)
h <- H(d, format(as.Date(run)))
ok("writers ran 3.5 h ago: passes with no clock warning", isTRUE(h$pass) && !length(h$clock_warn) && !length(h$clock_stale))
ok("summary counts clock failures and warnings", grepl("0 not run for over 8 days, 0 clock warning(s) over 48 h", h$summary, fixed = TRUE))
ok("catalog with a 5-day-old newest item passes by its rebuild-record time", !VMI %in% c(h$missing, h$clock_stale, h$clock_warn))
ok("player_wpa.json with a 5-day-old unchanged stamp passes by its rebuild-record time",
   !WPA %in% c(h$missing, h$clock_stale, h$clock_warn))

# 2. Stalled writers, schedule date equal to the files' own date (a gap with no
#    games, or the off-season): the schedule lag is 0, so only the clock check
#    catches it. Fails without the clock check.
run <- NOW - 9 * 86400
d <- mk(run); note(d, REC, run)
h <- H(d, format(as.Date(run)))
ok("writers stalled 9 days, no newer game: FAILS on the clock", !isTRUE(h$pass) &&
     all(c("matchups_current_week.json", "standings_projections.json", SIDE, VMI) %in% h$clock_stale))
ok("the schedule lag alone would not have caught it", !length(h$lagging) && !length(h$missing))
ok("the line says [CLOCK-STALE] with the days", has(h, "[CLOCK-STALE]", "standings_projections.json") &&
     any(grepl("9.0 days ago (limit 8 days)", h$detail, fixed = TRUE)))

# 3. Same, schedule date unknown (lag not enforced today) -> still fails. The
#    manifest's own schedule date is the fallback, so clear it too.
mf <- file.path(d, "data_manifest.json"); mj <- fromJSON(mf, simplifyVector = FALSE)
mj["schedule_through_date"] <- list(NULL); writeLines(toJSON(mj, auto_unbox = TRUE, null = "null", pretty = TRUE), mf)
h <- H(d, NA_character_)
ok("unknown schedule date: a 9-day stall still FAILS", !isTRUE(h$pass) && "standings_projections.json" %in% h$clock_stale &&
     any(grepl("lag not enforced", h$detail)))

# 4. Off-season shape: last game months ago, writers ran today -> passes.
run <- NOW - 2 * 3600
d <- mk(run, last_game = as.Date("2026-02-08")); note(d, REC, run)
h <- H(d, "2026-02-08")
ok("off-season: old games, writers ran today -> passes (game dates never age a file)", isTRUE(h$pass) && !length(h$clock_warn))

# 5. Warning tier and boundaries.
at <- function(hours) { r <- NOW - hours * 3600; dd <- mk(r); note(dd, REC, r); H(dd, format(as.Date(r))) }
h <- at(72)
ok("3 days: passes with [CLOCK-WARN] on every file", isTRUE(h$pass) &&
     all(c("standings_projections.json", SIDE, VMI) %in% h$clock_warn) && has(h, "[CLOCK-WARN]", "standings_projections.json") &&
     grepl("[1-9] clock warning\\(s\\) over 48 h", h$summary))
h <- at(48)
ok("exactly 48 h: no warning (the warning is over 48 h)", isTRUE(h$pass) && !length(h$clock_warn))
h <- at(47.9)
ok("47.9 h: no warning", isTRUE(h$pass) && !length(h$clock_warn))
h <- at(48.1)
ok("48.1 h: warning, still passes", isTRUE(h$pass) && length(h$clock_warn) > 0)
h <- at(8 * 24)
ok("exactly 8 days: passes (warning)", isTRUE(h$pass) && !length(h$clock_stale))
h <- at(8 * 24 + 1)
ok("8 days + 1 h: FAILS", !isTRUE(h$pass) && "standings_projections.json" %in% h$clock_stale)
ok("a file failing the clock check gets one line, not a second [UNDATED]/[OK] line",
   sum(grepl("standings_projections.json", h$detail, fixed = TRUE)) == 1L &&
     sum(grepl("matchups_current_week.json", h$detail, fixed = TRUE)) == 1L)

# 6. Record files are judged by the record, not by their content time.
run <- NOW - 3600
d <- mk(run); note(d, REC, run)
note(d, VMI, run); rebuild_record_note(file.path(d, SIDE), path = rr, now = NOW - 9 * 86400, data_dir = d)
h <- H(d, NA_character_)
ok("content-hash file not rebuilt for 9 days FAILS on the clock even with the schedule unknown",
   !isTRUE(h$pass) && identical(h$clock_stale, SIDE))

# 7. Fail closed.
d <- mk(run)
note(d, c(SIDE, WPA), run)                           # no entry for the catalog
h <- H(d, format(as.Date(run)))
ok("catalog with no record entry FAILS as [MISSING]", !isTRUE(h$pass) && identical(h$missing, VMI) &&
     any(grepl("no entry for this file", h$detail, fixed = TRUE)))
unlink(rr)
h <- H(d, format(as.Date(run)))
ok("no rebuild record at all FAILS the record-judged files", !isTRUE(h$pass) && all(c(SIDE, VMI) %in% h$missing))
writeLines("{ not json", rr)
h <- H(d, format(as.Date(run)))
ok("unreadable rebuild record FAILS", !isTRUE(h$pass) && all(c(SIDE, VMI) %in% h$missing))
note(d, REC, NOW + 2 * 86400)
h <- H(d, format(as.Date(run)))
ok("record time 2 days in the future FAILS", !isTRUE(h$pass) && VMI %in% h$missing)
note(d, REC, run)
h <- H(d, format(as.Date(run)), now = as.POSIXct(NA))
for (bad in list(NULL, "2026-12-21", 1766300000)) {
  hb <- tryCatch(H(d, format(as.Date(run)), now = bad), error = function(e) NULL)
  ok(sprintf("now = %s fails H cleanly (no R error)", if (is.null(bad)) "NULL" else class(bad)[1]),
     !is.null(hb) && !isTRUE(hb$pass) && "standings_projections.json" %in% hb$missing)
}
ok("unknown current time FAILS every file", !isTRUE(h$pass) && all(c("standings_projections.json", SIDE, VMI) %in% h$missing) &&
     any(grepl("current time unknown", h$detail, fixed = TRUE)))
fut <- NOW + 2 * 86400
d2 <- mk(fut, last_game = as.Date(run)); note(d2, REC, run)
h <- H(d2, format(as.Date(run)))
ok("payload stamp 2 days in the future FAILS", !isTRUE(h$pass) && "standings_projections.json" %in% h$missing &&
     any(grepl("more than a day in the future", h$detail, fixed = TRUE)))

# 7b. player_wpa.json is judged by the record, not its (content) stamp.
run <- NOW - 3600
d <- mk(run, wpa_item = NOW - 10 * 86400); note(d, REC, run)
h <- H(d, format(as.Date(run)))
ok("player_wpa.json with a 10-day-old unchanged stamp but a fresh record passes", isTRUE(h$pass) &&
     !WPA %in% c(h$clock_stale, h$clock_warn, h$missing))
note(d, c(SIDE, VMI), run)
h <- H(d, format(as.Date(run)))
ok("player_wpa.json with no record entry FAILS as [MISSING]", !isTRUE(h$pass) && identical(h$missing, WPA))

# 7c. The default `now` is the real clock.
# Everything dated in these fixtures, the catalog's newest item included, must
# move with the run time. Assertion H also ages the catalog against the schedule
# date (8 days), so a fixed item date makes a "fresh" folder lag once the
# calendar moves on (NFL_analytics#481: red from 2026-12-25 UTC).
fresh <- function(run) { d <- mk(run, item = run); note(d, REC, run); d }
r0 <- Sys.time() - 3600
d <- fresh(r0)
ok("default now: writers ran an hour ago -> passes",
   isTRUE(.assert_manifest_and_coverage(d, schedule_through_date = format(as.Date(r0)), rebuild_record = rr)$pass))
r9 <- Sys.time() - 9 * 86400
d <- fresh(r9)
ok("default now: writers ran 9 days ago -> FAILS on the clock",
   "standings_projections.json" %in% .assert_manifest_and_coverage(d, schedule_through_date = format(as.Date(r9)), rebuild_record = rr)$clock_stale)
# The same fresh folder at set dates, so the result never depends on today.
for (day in c("2026-12-25", "2027-07-01")) {
  t_now <- as.POSIXct(paste(day, "12:00:00"), tz = "UTC"); r <- t_now - 3600
  d <- fresh(r)
  h <- H(d, format(as.Date(r)), now = t_now)
  ok(sprintf("fresh folder on %s: passes, catalog not lagging", day), isTRUE(h$pass) && !length(h$lagging))
}
# The schedule-lag limit on the catalog itself: newest item 8 days behind the
# schedule date passes, 9 days lags, however recently the writers ran.
lag_at <- function(days) {
  r <- NOW - 3600
  d <- mk(r, item = r - days * 86400); note(d, REC, r)
  H(d, format(as.Date(r)))
}
h <- lag_at(8)
ok("catalog item 8 days behind the schedule date: passes", isTRUE(h$pass) && !length(h$lagging))
h <- lag_at(9)
ok("catalog item 9 days behind the schedule date: FAILS as lagging", !isTRUE(h$pass) && identical(h$lagging, VMI))

# 8. Wiring.
ex <- readLines("export_web_datasets.R", warn = FALSE)
wl <- grep('write_json_clean(media_index, "visual_media_index.json"', ex, fixed = TRUE)
nl <- grep('rebuild_record_note(file.path(WEB_DATA_DIR, "visual_media_index.json"))', ex, fixed = TRUE)
ok("exporter notes the catalog right after each write of it",
   length(wl) == 2 && length(nl) == 2 && all(nl > wl) && all(nl - wl <= 4))
wp <- readLines("build_wpa_dataset.R", warn = FALSE)
ww <- grep('wpa_write_json(res$season, file.path(data_dir, "player_wpa.json"))', wp, fixed = TRUE)
wn <- grep('rebuild_record_note(file.path(data_dir, "player_wpa.json"))', wp, fixed = TRUE)
ok("WPA builder notes player_wpa.json after the write, unconditionally (also when the file was left as is)",
   length(ww) == 1 && length(wn) == 1 && wn > ww && wn - ww <= 6 &&
     !any(grepl("if \\(wpa_write_json", wp)))
pw <- readLines("tools/publish_web.R", warn = FALSE)
ok("publish_web() reports the clock lists", any(grepl("manifest_clock_stale = .pw_check(checks, \"H\")$clock_stale", pw, fixed = TRUE)) &&
     any(grepl("manifest_clock_warn = .pw_check(checks, \"H\")$clock_warn", pw, fixed = TRUE)))

unlink(rr)
cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0) quit(status = 1)
