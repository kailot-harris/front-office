# ==============================================================================
# tests/test_missing_depth_chart.R - a depth chart that is empty or cannot be read must never look
# like "no team is on a backup" (NFL_analytics#491). Offline, made-up rows, temporary files.
#   1. get_live_qb_backup_flags(): the warning and the state it hands to the forecast
#   2. QB_DEPTH_CHART_UNAVAILABLE_ACTION: hold the adjustment back, or reuse the last good chart
#   3. run_team_ratings(): the whole live stage
#   4. export_live_qb_rosters.R names the real cause
# Run: Rscript tests/test_missing_depth_chart.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  cond <- tryCatch(cond, error = function(e) { detail <<- conditionMessage(e); FALSE })
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(source("team_ratings_engine.R"))
source("export_live_qb_rosters.R")
# Log lines are kept here, not written to the shared log files.
warned <- informed <- character(0)
log_warn <- function(msg, ...) { warned <<- c(warned, paste(msg, list(...)$error_message)); invisible(NULL) }
log_info <- function(msg, ...) { informed <<- c(informed, msg); invisible(NULL) }
tmp <- tempfile("missing_chart_"); dir.create(tmp)
S <- CURRENT_SEASON
clubs <- names(NFL_TEAMS)

# Week 1 is played by all 32 teams; KC changes its starter afterwards. Forecast made in week 2.
day1 <- as.Date(sprintf("%d-09-13", S))
at <- as.POSIXct(paste(day1 + 7, "09:00"), tz = "UTC")
chart <- function(day, team, id) data.frame(dt = paste0(day, "T07:00:00Z"), team = team, gsis_id = id,
                                            pos_abb = "QB", pos_rank = 1L, stringsAsFactors = FALSE)
usual <- paste0("q_", clubs)
good <- rbind(chart(day1 - 1, clubs, usual), chart(day1 + 6, clubs, ifelse(clubs == "KC", "new_kc", usual)))
homes <- clubs[seq(1, 31, 2)]; aways <- clubs[seq(2, 32, 2)]
sch <- data.frame(season = S, week = 1L, game_type = "REG", gameday = as.character(day1), gametime = "13:00",
                  home_team = homes, away_team = aways, home_score = 20, away_score = 17, stringsAsFactors = FALSE)
empty <- function(season) data.frame()                  # what nflreadr returns for a file it cannot download
no_rows <- function(season) good[0, ]
unreadable <- function(season) stop("made-up failure")
flags <- function(load, ..., last_good_file = file.path(tmp, "none.rds")) {   # never the checkout's own saved chart
  warned <<- character(0)
  tryCatch(get_live_qb_backup_flags(sch = sch, load_charts = load, at = at, last_good_file = last_good_file, ...), error = function(e) conditionMessage(e))
}
state <- function(f) attr(f, "depth_chart")$state

cat("--- 1. the state and the warning ---\n")
f_good <- flags(function(season) good)
ok("MDC-01 a usable chart: KC is flagged, no problem state and no warning",
   isTRUE(f_good[["KC"]]) && sum(f_good) == 1L && is.null(attr(f_good, "depth_chart")) && length(warned) == 0L)
for (case in list(list("MDC-02", "an empty table", empty, "0 rows"), list("MDC-03", "a table with columns but no rows", no_rows, "0 rows"),
                  list("MDC-04", "a chart that cannot be read", unreadable, "could not be read"))) {
  f <- flags(case[[3]])
  ok(paste(case[[1]], case[[2]], "is its own state, not \"no team is on a backup\""),
     all(is.na(f)) && identical(names(f), clubs) && identical(state(f), "held_back"))
  ok(paste0(case[[1]], "b and one warning names the cause and the effect"),
     length(warned) == 1L && grepl("depth chart", warned) && grepl(case[[4]], warned) &&
       grepl("no quarterback adjustment for any team", warned), paste(warned, collapse = " // "))
}

cat("--- 2. the setting ---\n")
ok("MDC-05 the default reuses the last good chart (owner, 2026-12-30)", identical(QB_DEPTH_CHART_UNAVAILABLE_ACTION, "reuse_last_good"))
saved <- file.path(tmp, "last_good.rds")
f <- flags(function(season) good, last_good_file = saved)
ok("MDC-06 a flag lookup does not save a chart unless asked to", !file.exists(saved))
f <- flags(function(season) good, last_good_file = saved, save_chart = TRUE)
ok("MDC-07 the forecast saves the usable chart", file.exists(saved) && identical(f, f_good))
kept <- if (file.exists(saved)) readRDS(saved)
f <- flags(empty, last_good_file = saved, save_chart = TRUE, when_unavailable = "hold_back")
ok("MDC-08 an empty chart never replaces the saved one, and hold_back does not use it",
   identical(readRDS(saved), kept) && identical(state(f), "held_back") && all(is.na(f)))
f <- flags(empty, last_good_file = saved)
ok("MDC-09 the default gives the flags of the saved chart",
   identical(as.vector(f), as.vector(f_good)) && identical(state(f), "reused"))
ok("MDC-10 and the warning states its age", length(warned) == 1L && grepl("1.1 days old", warned), paste(warned, collapse = " // "))
old_at <- at; at <- at + 8 * 86400
f <- flags(empty, last_good_file = saved, when_unavailable = "reuse_last_good")
ok("MDC-11 a saved chart past the age limit is not used", all(is.na(f)) && identical(state(f), "held_back") &&
     any(grepl("too old", warned)), paste(warned, collapse = " // "))
at <- old_at
f <- flags(unreadable, last_good_file = file.path(tmp, "none.rds"), when_unavailable = "reuse_last_good")
ok("MDC-12 reuse without a saved chart holds back and says so", all(is.na(f)) && identical(state(f), "held_back") &&
     any(grepl("no saved chart", warned)), paste(warned, collapse = " // "))
f <- flags(function(season) good, last_good_file = file.path(saved, "x.rds"), save_chart = TRUE)
ok("MDC-13 failing to save the chart costs a warning, not the adjustment", identical(f, f_good) && any(grepl("could not be saved", warned)))
ok("MDC-14 the saved chart is a fetched table, so it is ignored by git",
   identical(suppressWarnings(system2("git", c("check-ignore", "-q", "cache/qb_depth_chart_last_good.rds"))), 0L) &&
     basename(CACHE_QB_DEPTH_LAST_GOOD) == "qb_depth_chart_last_good.rds")

cat("--- 3. the whole live stage ---\n")
for (nm in c("CACHE_EPA_METRICS", "CACHE_SCHEDULES", "CACHE_TEAM_RATINGS", "CACHE_PROJECTED_MATCHUPS", "CACHE_FATIGUE_METRICS", "CACHE_QB_DEPTH_LAST_GOOD"))
  assign(nm, file.path(tmp, paste0(nm, ".rds")))
epa <- expand.grid(team = clubs, season = S - 1:0, stringsAsFactors = FALSE)
saveRDS(transform(epa, week = 1L, game_date = as.Date(paste0(season, "-09-10")), n_off_plays = 62, games_in_window = 1L,
                  off_epa_per_play_roll = 0, def_epa_per_play_allowed_roll = 0), CACHE_EPA_METRICS)
opp <- setdiff(clubs, "KC")[1]
live <- rbind(transform(sch, game_id = paste0("wk1_", home_team), location = "Home"),
              transform(sch[1, ], week = 2L, gameday = as.character(day1 + 7), home_team = "KC", away_team = opp,
                        home_score = NA, away_score = NA, game_id = "next", location = "Neutral"))
saveRDS(live, CACHE_SCHEDULES)
real_flags <- get_live_qb_backup_flags
margin <- function(load) {
  get_live_qb_backup_flags <<- function(sch, ...) real_flags(sch, load_charts = load, at = at, ...)
  on.exit(get_live_qb_backup_flags <<- real_flags)
  warned <<- informed <<- character(0)
  invisible(capture.output(done <- tryCatch(suppressWarnings(run_team_ratings()), error = function(e) FALSE)))
  if (isTRUE(done)) readRDS(CACHE_PROJECTED_MATCHUPS)$projected_margin else NA
}
applied <- function() grep("^Adjustments applied", informed, value = TRUE)
m <- margin(function(season) good)
ok("MDC-15 live stage, usable chart: KC loses the penalty and one game is counted",
   isTRUE(all.equal(m, -QB_INJURY_RATING_PENALTY_PTS)) && grepl("1 games with a QB-backup adjustment", applied()), paste(m, applied()))
ok("MDC-16 and the chart is saved for a later run", file.exists(CACHE_QB_DEPTH_LAST_GOOD))
m <- margin(empty)
ok("MDC-17 live stage, empty chart: the saved chart keeps the adjustment", isTRUE(all.equal(m, -QB_INJURY_RATING_PENALTY_PTS)), paste(m))
ok("MDC-18 its summary line says which chart was used", length(applied()) == 1L &&
     grepl("1 games with a QB-backup adjustment (from the last good chart", applied(), fixed = TRUE), applied())
ok("MDC-19 and the warning is raised", any(grepl("0 rows", warned)))
reuse <- QB_DEPTH_CHART_UNAVAILABLE_ACTION; QB_DEPTH_CHART_UNAVAILABLE_ACTION <- "hold_back"
m <- margin(empty)
ok("MDC-23 set to hold_back: the forecast is still made, without the adjustment", isTRUE(all.equal(m, 0)), paste(m))
ok("MDC-24 and its summary line says so, not that 0 games needed one",
   length(applied()) == 1L && grepl("held back", applied()) && !grepl("0 games with a QB-backup", applied()), applied())
QB_DEPTH_CHART_UNAVAILABLE_ACTION <- reuse

cat("--- 4. the roster exporter ---\n")
why <- function(depth) tryCatch({ lqr_current_starters(depth); "" }, error = conditionMessage)
ok("MDC-20 an empty table is named as such, not as missing columns",
   grepl("0 rows", why(data.frame())) && !grepl("columns", why(data.frame())), why(data.frame()))
ok("MDC-21 missing columns are still named", grepl("columns.*gsis_id", why(data.frame(club_code = "KC"))), why(data.frame(club_code = "KC")))
CACHE_ROSTERS <- CACHE_SCHEDULES
out <- file.path(tmp, "out.json")
err <- tryCatch({ run_export_live_qb_rosters(out_file = out, load_charts = empty); "" }, error = conditionMessage)
ok("MDC-22 the exporter stops with that cause and writes nothing", grepl("0 rows", err) && !file.exists(out), err)

unlink(tmp, recursive = TRUE)
cat(sprintf("\n%s\n", if (failures == 0L) "All missing-depth-chart tests passed." else sprintf("%d FAILED", failures)))
if (failures > 0L) quit(status = 1)
