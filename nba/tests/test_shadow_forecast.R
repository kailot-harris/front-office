# ==============================================================================
# tests/test_shadow_forecast.R  (NBA_analytics#515)
#
# The game-day shadow test: refuses an unset or in-checkout NBA_SHADOW_DIR,
# writes only there, records one day once, grades later, computes the paired
# comparison correctly, and the report fails on a missed day.
#
# Usage: Rscript tests/test_shadow_forecast.R
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
err_msg <- function(expr) tryCatch({ force(expr); "" }, error = function(e) conditionMessage(e))
utc <- function(x) as.POSIXct(x, tz = "UTC")

sh <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", "shadow_daily_forecast.R"), envir = sh)
rp <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", "shadow_daily_report.R"), envir = rp)
lib <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", "shadow_forecast_lib.R"), envir = lib)

git_status <- function() system2("git", c("-C", shQuote(REPO_ROOT), "status", "--porcelain", "--ignored"), stdout = TRUE)
status_before <- git_status()

# ---- location guard -------------------------------------------------------------
cat("where the record may live\n")
ok("unset NBA_SHADOW_DIR is refused", grepl("not set", err_msg(lib$shadow_dir(""))))
inside <- file.path(REPO_ROOT, "tmp-shadow-should-not-exist")
ok("a folder inside this checkout is refused", grepl("inside a git work tree", err_msg(lib$shadow_dir(inside))))
ok("the refused folder was not created", !dir.exists(inside))
outside <- normalizePath(tempfile("shadow-"), winslash = "/", mustWork = FALSE)
ok("temp dir is accepted", identical(lib$shadow_dir(outside), outside))
ok("refused when git cannot run", grepl("could not confirm",
   err_msg(lib$shadow_dir(tempfile("shadow-nogit-"), git = "git-command-that-does-not-exist"))))
fake <- normalizePath(tempfile("shadow-fakerepo-"), winslash = "/", mustWork = FALSE)
dir.create(file.path(fake, ".git", "objects"), recursive = TRUE)
ok("refused under a folder holding a .git entry", lib$.shadow_in_git(file.path(fake, "sub")))
ok("refused inside a .git folder", lib$.shadow_in_git(file.path(fake, ".git", "objects")))
# A link into a (throwaway) repository: never into a real checkout.
target <- normalizePath(tempfile("shadow-linkrepo-"), winslash = "/", mustWork = FALSE)
dir.create(target); system2("git", c("init", "-q", shQuote(target)))
link <- normalizePath(tempfile("shadow-link-"), winslash = "/", mustWork = FALSE)
made <- if (.Platform$OS.type == "windows") {
  system2("cmd", c("/c", "mklink", "/J", shQuote(gsub("/", "\\\\", link)), shQuote(gsub("/", "\\\\", target))),
          stdout = FALSE, stderr = FALSE) == 0L
} else file.symlink(target, link)
ok("a link to a test repository was created", isTRUE(made))
if (isTRUE(made)) {
  ok("refused when reached through a junction or symlink", lib$.shadow_in_git(file.path(link, "rec")))
  if (.Platform$OS.type == "windows") system2("cmd", c("/c", "rmdir", shQuote(gsub("/", "\\\\", link)))) else unlink(link)
}

# ---- fixtures -------------------------------------------------------------------
teams <- c("Celtics", "Knicks", "Heat", "Lakers")
spine <- data.frame(
  game_id = c("1", "2", "3"),
  game_date = as.Date(c("2026-12-13", "2026-12-13", "2026-12-14")),
  start_date = c("2026-12-13T20:30Z", "2026-12-14T00:30Z", "2026-12-15T00:30Z"),
  home_short_display_name = c("Knicks", "Heat", "Celtics"),
  away_short_display_name = c("Celtics", "Lakers", "Heat"),
  home_abbreviation = c("NY", "MIA", "BOS"), away_abbreviation = c("BOS", "LAL", "MIA"),
  status_type_completed = c(FALSE, FALSE, FALSE), home_winner = NA,
  stringsAsFactors = FALSE)
ratings <- local({
  v <- c(Celtics = 4, Knicks = 2, Heat = -1, Lakers = 1)
  ab <- c(Celtics = "BOS", Knicks = "NYK", Heat = "MIA", Lakers = "LAL")
  by <- function(x) c(x, setNames(unname(x), ab))
  list(rating = by(v), sd = by(v * 0 + 1), bottom_up = by(v), rapm = by(v), shot_fatigue = by(v),
       embeddings = by(v), abbr = c(ab, setNames(ab, ab)), n = 4L)
})
log_df <- data.frame(game_id = c("1", "2"), game_date = as.Date("2026-12-13"),
                     home_team = c("Knicks", "Heat"), away_team = c("Celtics", "Lakers"),
                     prediction_timestamp = utc(c("2026-12-08 05:39:44", "2026-12-08 05:39:44")),
                     predicted_home_win_prob = c(0.40, 0.55),
                     log_source = c("LOGGED_PREGAME", "LOGGED_PREGAME"), stringsAsFactors = FALSE)
now <- utc("2026-12-13 15:00:00")   # 10:00 ET

# ---- a day's run ------------------------------------------------------------------
cat("daily run\n")
r1 <- sh$shadow_run(REPO_ROOT, now = now, dir = outside, spine = spine, ratings = ratings,
                    ratings_mtime = utc("2026-12-13 14:30:00"), log_df = log_df)
rec_path <- file.path(outside, "records", "2026-12-13.json")
ok("record for 2026-12-13 written", file.exists(rec_path))
rec <- fromJSON(rec_path)
ok("two games today, both priced", rec$n_games == 2L && rec$n_priced == 2L)
ok("tomorrow's game is not in today's record", !"3" %in% rec$games$game_id)
g <- lib$read_shadow_games(outside)
ok("weekly forecast attached", identical(as.numeric(g$weekly_prob), c(0.40, 0.55)))
ok("diff = shadow - weekly", isTRUE(all.equal(as.numeric(g$diff),
                                              round(as.numeric(g$shadow_prob) - c(0.40, 0.55), 4))))
rec_bytes <- readBin(rec_path, "raw", file.info(rec_path)$size)
r2 <- sh$shadow_run(REPO_ROOT, now = now + 3600, dir = outside, spine = spine, ratings = ratings,
                    ratings_mtime = utc("2026-12-13 14:30:00"), log_df = log_df)
ok("a second run the same day does not rewrite the record",
   !r2$new && identical(rec_bytes, readBin(rec_path, "raw", file.info(rec_path)$size)))

# late run: 15:20 ET is 10 min before game 1's 15:30 ET tip
late_dir <- normalizePath(tempfile("shadow-late-"), winslash = "/", mustWork = FALSE)
sh$shadow_run(REPO_ROOT, now = utc("2026-12-13 20:20:00"), dir = late_dir, spine = spine, ratings = ratings,
              ratings_mtime = utc("2026-12-13 14:30:00"), log_df = log_df)
lg <- lib$read_shadow_games(late_dir)
ok("a game inside the cut-off is recorded as too_late, unpriced",
   lg$decision[lg$game_id == "1"] == "too_late" && is.na(lg$shadow_prob[lg$game_id == "1"]))
stale_dir <- normalizePath(tempfile("shadow-stale-"), winslash = "/", mustWork = FALSE)
stale_err <- err_msg(sh$shadow_run(REPO_ROOT, now = now, dir = stale_dir, spine = spine, ratings = ratings,
                                   ratings_mtime = utc("2026-12-12 14:30:00"), log_df = log_df))
ok("stale ratings: run fails and writes no record", grepl("stale", stale_err) &&
     !file.exists(file.path(stale_dir, "records", "2026-12-13.json")))
sh$shadow_run(REPO_ROOT, now = now + 3 * 3600, dir = stale_dir, spine = spine, ratings = ratings,
              ratings_mtime = utc("2026-12-13 16:00:00"), log_df = log_df)
ok("stale then fresh: the fresh run records the day with both games priced",
   fromJSON(file.path(stale_dir, "records", "2026-12-13.json"))$n_priced == 2L)
fresh_first <- normalizePath(tempfile("shadow-ff-"), winslash = "/", mustWork = FALSE)
sh$shadow_run(REPO_ROOT, now = now, dir = fresh_first, spine = spine, ratings = ratings,
              ratings_mtime = utc("2026-12-13 14:30:00"), log_df = log_df)
ff_bytes <- readBin(file.path(fresh_first, "records", "2026-12-13.json"), "raw", 1e6)
err_msg(sh$shadow_run(REPO_ROOT, now = now + 3600, dir = fresh_first, spine = spine, ratings = ratings,
                      ratings_mtime = utc("2026-12-12 14:30:00"), log_df = log_df))
ok("fresh then stale: the recorded day is kept as it was",
   identical(ff_bytes, readBin(file.path(fresh_first, "records", "2026-12-13.json"), "raw", 1e6)))

# no-game day: 2026-12-24 has no games
xmas <- normalizePath(tempfile("shadow-xmas-"), winslash = "/", mustWork = FALSE)
for (d in c("2026-12-23", "2026-12-24", "2026-12-25")) {
  sh$shadow_run(REPO_ROOT, now = utc(paste(d, "15:00:00")), dir = xmas, spine = spine, ratings = ratings,
                ratings_mtime = utc(paste(d, "14:30:00")), log_df = log_df)
}
x <- fromJSON(file.path(xmas, "records", "2026-12-24.json"))
ok("a no-game day writes a valid zero-game record", x$n_games == 0L && x$n_priced == 0L)
ok("the report has no missed day across a no-game day",
   rp$shadow_report(REPO_ROOT, now = utc("2026-12-26 15:00:00"), dir = xmas, n_boot = 50L)$status == 0L)

# ---- grading and comparison ---------------------------------------------------------
cat("grading\n")
spine2 <- spine; spine2$status_type_completed[1:2] <- TRUE; spine2$home_winner[1:2] <- c(FALSE, TRUE)
sh$shadow_run(REPO_ROOT, now = utc("2026-12-14 15:00:00"), dir = outside, spine = spine2, ratings = ratings,
              ratings_mtime = utc("2026-12-14 14:30:00"), log_df = log_df)
g <- lib$read_shadow_games(outside)
ok("finished games graded", identical(g$home_won[g$game_id %in% c("1", "2")], c("FALSE", "TRUE")))
cmp <- lib$shadow_compare(g, n_boot = 200L)
y <- c(0, 1); ps <- as.numeric(g$shadow_prob[1:2]); pw <- c(0.40, 0.55)
ok("n = 2 finished paired games", cmp$n == 2L)
ok("Brier by hand (shadow)", isTRUE(all.equal(cmp$brier_shadow, mean((ps - y)^2))))
ok("Brier by hand (weekly)", isTRUE(all.equal(cmp$brier_weekly, mean((pw - y)^2))))
ok("weekly picked both winners", cmp$weekly_correct == 2L)
late_g <- g; late_g$shadow_logged_at <- "2026-12-14T01:25:00Z"   # 20:25 ET
lc <- lib$shadow_compare(late_g, n_boot = 50L)
ok("games priced outside the morning window are excluded and counted",
   lc$n == 0L && lc$n_outside_window == 3L && identical(lc$outside_days, c("2026-12-13", "2026-12-14")))
ok("weekly row logged at/after tip is not used",
   is.na(lib$weekly_forecast_for(transform(log_df, prediction_timestamp = utc("2026-12-13 21:00:00")),
                                 "1", "2026-12-13 Knicks Celtics", utc("2026-12-13 20:30:00"))$weekly_prob))

# ---- report and missed days ------------------------------------------------------------
cat("report\n")
rep_ok <- rp$shadow_report(REPO_ROOT, now = utc("2026-12-15 15:00:00"), dir = outside, n_boot = 200L)
ok("no missed day through yesterday", rep_ok$status == 0L)
rep_today <- rp$shadow_report(REPO_ROOT, now = utc("2026-12-15 15:00:00"), require_today = TRUE,
                              dir = outside, n_boot = 200L)
ok("--require-today fails before today's run", rep_today$status == 1L)
rep_gap <- rp$shadow_report(REPO_ROOT, now = utc("2026-12-18 15:00:00"), dir = outside, n_boot = 200L)
ok("a three-day gap fails and names the days", rep_gap$status == 1L &&
     identical(format(rep_gap$missed), c("2026-12-15", "2026-12-16", "2026-12-17")))

# ---- nothing written in the checkout ----------------------------------------------------
ok("the checkout is unchanged (git status, ignored files included)", identical(git_status(), status_before))

cat(sprintf("\n%d checks, %d failure(s)\n", checks, failures))
if (failures > 0L) quit(status = 1L)
