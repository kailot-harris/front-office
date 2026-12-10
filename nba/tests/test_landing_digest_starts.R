# tests/test_landing_digest_starts.R - slots B/C keep tip-off times: a refresh
# that rolls the digest to a new Eastern date (or a digest whose today rows have
# no start time) fills start_time_utc from the published forecast ledger's
# game_start, so the landing page does not show "Time TBD" until slot A runs.
# Offline. Usage: Rscript tests/test_landing_digest_starts.R
local({
  a <- commandArgs(trailingOnly = FALSE); f <- sub("^--file=", "", a[grepl("^--file=", a)])
  source(file.path(dirname(normalizePath(f)), "landing_digest_helpers.R"), chdir = FALSE)
}, envir = globalenv())

d <- tempfile("lds_"); dir.create(d)
m <- rbind(mrow("1", "2026-12-09", "BOS", "NYK", 0.62, 110, 100),
           mrow("2", "2026-12-10", "CHA", "NYK", 0.36),
           mrow("3", "2026-12-10", "BKN", "NOP", 0.58),
           mrow("4", "2026-12-10", "LAC", "HOU", 0.26))

ledger <- list(schema_version = 1L, sport = "nba", rows = data.frame(
  game_id = c("1", "2", "3"),
  game_date = c("2026-12-09", "2026-12-10", "2026-12-10"),
  game_start = c("2026-12-10T00:00:00Z", "2026-12-11T00:00:00Z", "2026-12-11T00:30:00Z"),
  stringsAsFactors = FALSE))
lp <- file.path(d, "forecast_ledger.json")
writeLines(jsonlite::toJSON(ledger, auto_unbox = TRUE, na = "null"), lp)

st <- ld_ledger_start_lookup(lp)
check(nrow(st) == 3 && st$start_time_utc[st$game_id == "3"] == "2026-12-11T00:30:00Z", "ledger lookup reads game_start")
check(is.null(ld_ledger_start_lookup(file.path(d, "absent.json"))), "absent ledger -> NULL")
writeLines("not json", file.path(d, "bad.json"))
check(is.null(ld_ledger_start_lookup(file.path(d, "bad.json"))), "unreadable ledger -> NULL")

# Digest for Dec 9 as slot A wrote it (yesterday's row had a schedule time).
old <- list(schema_version = 1L, sport = "nba", slate_date = "2026-12-09",
            today = list(list(game_id = "1", start_time_utc = "2026-12-10T00:05:00Z", status = "scheduled")),
            yesterday = list(), excluded_game_ids = list())

# Roll-over just after midnight ET (05:08 UTC Dec 10).
now <- as.POSIXct("2026-12-10 05:08:00", tz = "UTC")
x <- ld_patch_digest(old, m, now, starts = st)
t <- setNames(x$today, vapply(x$today, `[[`, "", "game_id"))
check(x$slate_date == "2026-12-10" && length(x$today) == 3, "rolled to the new date")
check(identical(t[["2"]]$start_time_utc, "2026-12-11T00:00:00Z"), "new today row gets its ledger start time")
check(identical(t[["3"]]$start_time_utc, "2026-12-11T00:30:00Z"), "second game keeps its own time")
check(is.na(.ld_chr(t[["4"]]$start_time_utc)), "game missing from the ledger stays null")
check(identical(x$yesterday[[1]]$start_time_utc, "2026-12-10T00:05:00Z"), "a time the digest already had is kept")

# Without the ledger the old behaviour holds: null start times.
x0 <- ld_patch_digest(old, m, now)
check(all(vapply(x0$today, function(r) is.na(.ld_chr(r$start_time_utc)), TRUE)), "no ledger -> null as before")

# Same-day refresh on a digest that already lost its times fills them back in.
x2 <- ld_patch_digest(x0, m, as.POSIXct("2026-12-10 18:00:00", tz = "UTC"), starts = st)
t2 <- setNames(x2$today, vapply(x2$today, `[[`, "", "game_id"))
check(identical(t2[["2"]]$start_time_utc, "2026-12-11T00:00:00Z"), "same-day refresh repairs null times")

# File entry point reads the ledger next to the digest.
dp <- file.path(d, "landing_digest.json")
writeLines(jsonlite::toJSON(old, auto_unbox = TRUE, null = "null", na = "null"), dp)
ld_patch_digest_file(dp, m, now)
y <- jsonlite::fromJSON(dp, simplifyVector = FALSE)
ty <- setNames(y$today, vapply(y$today, `[[`, "", "game_id"))
check(identical(ty[["2"]]$start_time_utc, "2026-12-11T00:00:00Z"), "ld_patch_digest_file uses forecast_ledger.json beside the digest")
finish()
