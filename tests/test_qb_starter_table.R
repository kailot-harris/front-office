# ==============================================================================
# tests/test_qb_starter_table.R - the backtest's quarterback starter table (NFL_analytics#489).
# Offline, base R plus dplyr; every depth chart and schedule here is a small made-up table.
#   1. weekly layout (seasons through 2024): same rows as before the fix
#   2. dated-snapshot layout (2025 on): one starter per team-week, from the last snapshot
#      strictly before that team's own kickoff (no look-ahead)
#   3. missing data stops the run instead of returning a short table
#   4. the two daily grading callers keep their earlier reader until the owner decides otherwise
# Run: Rscript tests/test_qb_starter_table.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(dplyr))
source("config.R")
source(file.path("tools", "qb_injury_features.R"))

attempt <- function(expr) tryCatch(expr, error = function(e) paste("ERROR:", conditionMessage(e)))
same <- function(got, want) isTRUE(all.equal(got, want, check.attributes = FALSE))
stops_with <- function(got, pattern) is.character(got) && length(got) == 1L && grepl("^ERROR:", got) && grepl(pattern, got)
show <- function(x) if (is.character(x)) x[1] else paste(capture.output(print(x)), collapse = " | ")
loader <- function(files) function(season) {
  f <- files[[as.character(season)]]
  if (is.null(f)) stop("the test asked for a season it has no file for: ", season)
  f
}

game <- function(season, week, gameday, gametime, home, away, game_type = "REG") {
  data.frame(season = as.integer(season), week = as.integer(week), game_type = game_type,
             gameday = as.Date(gameday), gametime = gametime, home_team = home, away_team = away)
}

# ---- 1. weekly layout ----------------------------------------------------------------------
weekly_row <- function(season, week, club, id, position = "QB", depth_team = "1", game_type = "REG") {
  data.frame(season = as.integer(season), club_code = club, week = as.numeric(week), game_type = game_type,
             depth_team = depth_team, position = position, gsis_id = id)
}
weekly_2023 <- rbind(
  weekly_row(2023, 1, "AAA", "a5", depth_team = "2"),      # a backup, listed before the starter
  weekly_row(2023, 1, "BBB", "b1"), weekly_row(2023, 1, "AAA", "a1"),
  weekly_row(2023, 2, "AAA", "a2"), weekly_row(2023, 2, "BBB", "b1"),
  weekly_row(2023, 2, "AAA", "a9"),                        # second listing: the first one counts
  weekly_row(2023, 1, "AAA", "w1", position = "WR"),
  weekly_row(2023, 19, "AAA", "a1", game_type = "WC"))     # a playoff week
weekly_2024 <- rbind(weekly_row(2024, 1, "AAA", "a2"), weekly_row(2024, 1, "BBB", "b1"))
sched_old <- rbind(
  game(2023, 1, "2023-09-10", "13:00", "AAA", "BBB"), game(2023, 2, "2023-09-17", "13:00", "BBB", "AAA"),
  game(2023, 19, "2024-01-13", "16:30", "AAA", "BBB", "WC"), game(2024, 1, "2024-09-08", "13:00", "AAA", "BBB"))
want_old <- data.frame(season = c(2023L, 2023L, 2024L, 2023L, 2023L, 2024L), week = c(1, 2, 1, 1, 2, 1),
                       team = c("AAA", "AAA", "AAA", "BBB", "BBB", "BBB"),
                       gsis_id = c("a1", "a2", "a2", "b1", "b1", "b1"))
got <- attempt(get_qb_starter_table(2023:2024, sched_old, load_fn = loader(list(`2023` = weekly_2023, `2024` = weekly_2024))))
ok("QS-01 weekly layout: first-listed regular-season starter per team-week, both seasons", same(got, want_old), show(got))

# ---- 2. dated snapshots --------------------------------------------------------------------
snap <- function(dt, team, id, pos_abb = "QB", pos_rank = 1L) {
  data.frame(dt = dt, team = team, gsis_id = id, pos_abb = pos_abb, pos_rank = as.integer(pos_rank))
}
# 2025-09-07 13:00 Eastern is 17:00 UTC; 2025-11-09 13:00 Eastern is 18:00 UTC (after the clock change).
sched_new <- rbind(game(2025, 1, "2025-09-07", "13:00", "AAA", "BBB"), game(2025, 10, "2025-11-09", "13:00", "BBB", "AAA"),
                   game(2025, 19, "2026-01-10", "16:30", "AAA", "BBB", "WC"))
dated <- rbind(
  snap("2025-09-06T10:00:00Z", "AAA", "a1"), snap("2025-09-06T10:00:00Z", "BBB", "b1"),
  snap("2025-09-07T16:59:59Z", "AAA", "a2"), snap("2025-09-07T16:59:59Z", "BBB", "b1"),
  snap("2025-09-07T16:59:59Z", "AAA", "a1", pos_rank = 2L), snap("2025-09-07T16:59:59Z", "AAA", "w1", pos_abb = "WR"),
  snap("2025-09-07T17:00:00Z", "AAA", "LATE"), snap("2025-09-07T17:00:00Z", "BBB", "LATE"),
  snap("2025-11-09T17:30:00Z", "AAA", "a3"), snap("2025-11-09T17:30:00Z", "BBB", "b2"),
  snap("2025-11-09T18:00:01Z", "AAA", "LATE"), snap("2025-11-09T18:00:01Z", "BBB", "LATE"))
want_new <- data.frame(season = 2025L, week = c(1L, 10L, 1L, 10L), team = c("AAA", "AAA", "BBB", "BBB"),
                       gsis_id = c("a2", "a3", "b1", "b2"))
read_new <- function(dc, sched = sched_new) attempt(get_qb_starter_table(2025L, sched, load_fn = loader(list(`2025` = dc))))
got <- read_new(dated)
ok("QS-02 dated layout: one starter per regular-season team-week", same(got, want_new), show(got))
ok("QS-03 no look-ahead: a snapshot at or after kickoff is never used", is.data.frame(got) && !"LATE" %in% got$gsis_id, show(got))
got_shuffled <- read_new(dated[rev(seq_len(nrow(dated))), ])
ok("QS-04 the order of rows in the file does not matter", same(got_shuffled, want_new), show(got_shuffled))
past_only <- dated[dated$gsis_id != "LATE", ]
got_past <- read_new(past_only)
ok("QS-05 no look-ahead: deleting every later snapshot changes nothing", is.data.frame(got) && identical(got, got_past), show(got_past))

# A team's own kickoff counts, not the week's first one.
sched_two <- rbind(game(2025, 1, "2025-09-04", "20:20", "AAA", "BBB"), game(2025, 1, "2025-09-07", "13:00", "CCC", "DDD"))
d2 <- rbind(do.call(rbind, lapply(c("AAA", "BBB", "CCC", "DDD"), function(t) snap("2025-09-04T10:00:00Z", t, "thu"))),
            do.call(rbind, lapply(c("AAA", "BBB", "CCC", "DDD"), function(t) snap("2025-09-07T10:00:00Z", t, "sun"))))
got <- read_new(d2, sched_two)
ok("QS-06 each team is read before its own kickoff", is.data.frame(got) && identical(got$gsis_id, c("thu", "thu", "sun", "sun")), show(got))

both <- attempt(get_qb_starter_table(2024:2025, rbind(sched_old, sched_new),
                                    load_fn = loader(list(`2024` = weekly_2024, `2025` = dated))))
flags <- if (is.data.frame(both)) compute_qb_backup_flags(both) else data.frame()
wk1 <- flags[flags$season == 2025 & flags$week == 1, ]
ok("QS-07 week 1 of the first dated season is compared with the last weekly season",
   nrow(wk1) == 2L && identical(wk1$qb_backup_started[order(wk1$team)], c(FALSE, FALSE)), show(both))

# ---- 3. missing data stops the run ---------------------------------------------------------
got <- read_new(dated[dated$pos_abb != "QB", ])
ok("QS-08 a dated season with no quarterback rows stops", stops_with(got, "no starting-quarterback rows"), show(got))
got <- read_new(dated[0, ])
ok("QS-09 an empty file stops", stops_with(got, "no starting-quarterback rows"), show(got))
got <- read_new(dated[!(dated$team == "BBB"), ])
ok("QS-10 a dated season missing many team-weeks stops", stops_with(got, "2 of 4"), show(got))
got <- read_new(dated[dated$dt < "2025-10-01", ])
ok("QS-11 a snapshot two months old does not stand in for this week's", stops_with(got, "2 of 4"), show(got))
got <- attempt(get_qb_starter_table(2023L, sched_old, load_fn = loader(list(`2023` = weekly_2023[weekly_2023$week != 2, ]))))
ok("QS-12 a weekly season missing many team-weeks stops", stops_with(got, "2 of 4"), show(got))
got <- read_new(setNames(dated, c("dt", "team", "gsis_id", "position_new", "pos_rank")))
ok("QS-13 an unknown layout stops", stops_with(got, "layout"), show(got))
bad <- dated; bad$dt[1] <- "last Tuesday"
got <- read_new(bad)
ok("QS-14 an unreadable snapshot time stops", stops_with(got, "snapshot time"), show(got))
bad <- sched_new; bad$gametime[1] <- NA
got <- read_new(dated, bad)
ok("QS-15 a game without a kickoff time stops", stops_with(got, "kickoff"), show(got))
got <- attempt(get_qb_starter_table(2025:2026, sched_new, load_fn = loader(list(`2025` = dated, `2026` = dated))))
ok("QS-16 a season with no games in the schedule stops", stops_with(got, "no regular-season games for 2026"), show(got))
got <- read_new(rbind(dated, snap("2025-11-09T17:30:00Z", "AAA", "a8")))
ok("QS-17 two different starters in one snapshot stops", stops_with(got, "two"), show(got))
bad <- dated; bad$gsis_id[bad$team == "BBB"] <- NA
got <- read_new(bad)
ok("QS-18 starters without a player id count as missing", stops_with(got, "2 of 4"), show(got))
bad <- weekly_2023; bad$gsis_id[bad$club_code == "BBB"] <- NA
got <- attempt(get_qb_starter_table(2023L, sched_old, load_fn = loader(list(`2023` = bad))))
ok("QS-23 the same holds in the weekly layout", stops_with(got, "2 of 4"), show(got))

# A full made-up season (20 teams, 10 weeks, 200 team-weeks) for the coverage limits.
teams <- sprintf("T%02d", 1:20)
sched_full <- do.call(rbind, lapply(1:10, function(w) game(2023, w, as.Date("2023-09-10") + 7 * (w - 1), "13:00", teams[1:10], teams[11:20])))
full <- do.call(rbind, lapply(1:10, function(w) weekly_row(2023, w, teams, paste0("q", teams))))
read_full <- function(dc, sched = sched_full) {
  notes <- character(0)
  out <- withCallingHandlers(attempt(get_qb_starter_table(2023L, sched, load_fn = loader(list(`2023` = dc)))),
                             message = function(m) { notes <<- c(notes, conditionMessage(m)); invokeRestart("muffleMessage") })
  list(out = out, notes = notes)
}
gone <- function(n) full[-(seq_len(n) * 18L), ]             # n team-weeks, from many teams and weeks
got <- read_full(gone(10))
ok("QS-24 a few missing team-weeks are reported, not fatal",
   is.data.frame(got$out) && nrow(got$out) == 190L && length(got$notes) == 1L && grepl("10 of 200", got$notes), show(got$out))
got <- read_full(gone(11))
ok("QS-25 more than 5 percent missing stops", stops_with(got$out, "189 of 200"), show(got$out))
got <- read_full(transform(full, club_code = paste0("X", club_code)))
ok("QS-26 team codes that match no scheduled team stop", stops_with(got$out, "0 of 200"), show(got$out))
extra <- do.call(rbind, lapply(1:10, function(w) weekly_row(2023, w, c("BYE1", "BYE2"), "z")))
got <- read_full(rbind(gone(11), extra))
ok("QS-27 rows for teams that did not play do not hide missing ones", stops_with(got$out, "189 of 200"), show(got$out))
got <- read_full(full[full$club_code != "T03", ])
ok("QS-28 a team missing all season stops", stops_with(got$out, "T03"), show(got$out))
sched_long <- do.call(rbind, lapply(1:25, function(w) game(2023, w, as.Date("2023-09-10") + 7 * (w - 1), "13:00", teams[1:10], teams[11:20])))
long <- do.call(rbind, lapply(1:24, function(w) weekly_row(2023, w, teams, "q")))
got <- read_full(long, sched_long)
ok("QS-29 a whole week missing stops", stops_with(got$out, "week 25"), show(got$out))
got <- read_full(rbind(transform(full, season = 2022L, gsis_id = "old"), full))
ok("QS-30 rows of another season in the file are left out", is.data.frame(got$out) && nrow(got$out) == 200L && !"old" %in% got$out$gsis_id, show(got$out))
got <- read_new(rbind(dated, dated))
ok("QS-31 exact repeats of a snapshot are harmless", same(got, want_new), show(got))
aged <- function(dt) read_new(rbind(snap(dt, "AAA", "a1"), snap(dt, "BBB", "b1")), sched_new[1, ])
got <- aged("2025-08-31T18:00:00Z")
ok("QS-32 a snapshot just under seven days old still counts", is.data.frame(got) && nrow(got) == 2L, show(got))
got <- aged("2025-08-31T16:00:00Z")
ok("QS-33 a snapshot just over seven days old does not", stops_with(got, "no starting-quarterback rows"), show(got))

# ---- 4. daily grading keeps the earlier reader ---------------------------------------------
legacy <- if (exists("get_qb_starter_table_weekly_only", mode = "function")) get_qb_starter_table_weekly_only else function(...) stop("not defined")
got <- attempt(legacy(2024:2025, load_fn = function(seasons) bind_rows(weekly_2024, dated)))
ok("QS-19 the daily callers' reader keeps weekly rows and still ignores dated ones, without stopping",
   same(got, want_old[want_old$season == 2024L, ]), show(got))
got_all <- attempt(legacy(2023:2024, load_fn = function(seasons) bind_rows(weekly_2023, weekly_2024)))
ok("QS-20 both readers return the identical table for weekly seasons",
   is.data.frame(got_all) && identical(got_all, attempt(get_qb_starter_table(2023:2024, sched_old,
     load_fn = loader(list(`2023` = weekly_2023, `2024` = weekly_2024))))), show(got_all))

called <- function(path) {
  f <- all.names(parse(path, keep.source = FALSE))
  unique(f[grepl("^get_qb_starter_table", f)])
}
for (f in c("tools/backtest_common.R", "tools/backfill_prediction_log.R"))
  ok(sprintf("QS-21 %s (daily grading) uses the earlier reader", f), identical(called(f), "get_qb_starter_table_weekly_only"), called(f))
for (f in c("tools/model_backtest_harness.R", "tools/derive_margin_sigma.R", "tools/derive_qb_injury_penalty.R", "tools/compare_forecast_variants.R"))
  ok(sprintf("QS-22 %s (backtest) uses the reader for both layouts", f), identical(called(f), "get_qb_starter_table"), called(f))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
