# ==============================================================================
# tests/test_forecast_ledger.R
#
#   1. kind assignment: genuine only for LOGGED_PREGAME rows written before tip.
#   2. baseline_home_record: hand-computed shrinkage + log5 + home shift, and no
#      result from at/after the cutoff (or from the game itself) leaks in.
#   3. Append-only merge: existing rows never change except home_won null ->
#      result, the first forecast is kept on a rerun, reschedules move or flag,
#      no duplicate (game_id, kind), a second identical run changes nothing.
#   4. Candidates from a synthetic log + schedule; validation rejects bad rows.
#   5. Wiring: WEB_DATA_FILES member, manifest spec/description, pipeline stage,
#      and the committed ledger validates.
#
# Usage: Rscript tests/test_forecast_ledger.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L
checks   <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
fails <- function(expr) inherits(tryCatch({ force(expr); NULL }, error = function(e) e), "error")

Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
fl <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "tools", "build_forecast_ledger.R"), envir = fl)
utc <- function(x) as.POSIXct(x, tz = "UTC")

# ---- 1. kind -----------------------------------------------------------------
cat("kind assignment\n")
tip <- utc("2026-11-01 23:00:00")
k <- fl$forecast_ledger_kind(
  c("LOGGED_PREGAME", "LOGGED_PREGAME", "LOGGED_PREGAME", "BACKTEST_PREWEEK", "BACKTEST_SEEDED", NA),
  c(utc("2026-11-01 12:00:00"), tip, utc("2026-11-02 01:00:00"),
    utc("2026-10-20 00:00:00"), utc("2026-10-20 00:00:00"), utc("2026-11-01 12:00:00")),
  rep(tip, 6))
ok("pregame log row written before tip is genuine", k[1] == "genuine")
ok("written exactly at tip is backtest", k[2] == "backtest")
ok("written after tip is backtest", k[3] == "backtest")
ok("BACKTEST_PREWEEK is backtest even with an early timestamp", k[4] == "backtest")
ok("BACKTEST_SEEDED is backtest", k[5] == "backtest")
ok("missing source is backtest", k[6] == "backtest")
ok("missing tip time is backtest",
   fl$forecast_ledger_kind("LOGGED_PREGAME", utc("2026-11-01 12:00:00"), as.POSIXct(NA)) == "backtest")
ok("season label", fl$forecast_ledger_season_label(2027) == "2026-27")

# ---- 2. baseline -------------------------------------------------------------
cat("baseline_home_record\n")
logit <- function(p) log(p / (1 - p)); expit <- function(x) 1 / (1 + exp(-x))
res <- data.frame(
  home_team = c("AAA", "BBB", "AAA", "CCC", "AAA"),
  away_team = c("CCC", "AAA", "BBB", "BBB", "BBB"),
  home_won  = c(TRUE,  FALSE, TRUE,  TRUE,  FALSE),
  game_start = utc(c("2026-10-21 23:00:00", "2026-10-23 23:00:00", "2026-10-25 23:00:00",
                     "2026-10-26 23:00:00", "2026-10-30 23:00:00")),
  stringsAsFactors = FALSE)
# Before 2026-10-30: AAA 3-0, BBB 0-3 (games 1-4: AAA beat CCC, AAA won at BBB,
# AAA beat BBB; CCC beat BBB).
as_of <- utc("2026-10-30 12:00:00")
pa <- (3 + 5) / (3 + 0 + 10); pb <- (0 + 5) / (0 + 3 + 10)
neutral <- (pa - pa * pb) / (pa + pb - 2 * pa * pb)
want <- expit(logit(neutral) + logit(0.55))
got <- fl$baseline_home_record("AAA", "BBB", as_of, res, 0.55)
ok("hand-computed shrink + log5 + home shift", abs(got - want) < 1e-12)
ok("the game being forecast (game 5) is not counted",
   abs(fl$baseline_home_record("AAA", "BBB", utc("2026-10-30 23:00:00"), res, 0.55) - want) < 1e-12)
ok("a game finishing within 3h of the cutoff is not yet known",
   abs(fl$baseline_home_record("AAA", "BBB", utc("2026-10-27 01:00:00"), res, 0.55) -
       fl$baseline_home_record("AAA", "BBB", utc("2026-10-26 23:00:00"), res, 0.55)) < 1e-12)
ok("later results do not leak backwards",
   abs(fl$baseline_home_record("AAA", "BBB", as_of, res[1:4, ], 0.55) - got) < 1e-12)
ok("no games played: equals the previous-season home rate",
   abs(fl$baseline_home_record("AAA", "BBB", utc("2026-10-01"), res, 0.5547) - 0.5547) < 1e-12)
ok("neutral home rate (0.5) gives pure log5",
   abs(fl$baseline_home_record("AAA", "BBB", as_of, res, 0.5) - neutral) < 1e-12)
ok("symmetric teams at 0.5 home rate give 0.5",
   abs(fl$baseline_home_record("DDD", "EEE", as_of, res, 0.5) - 0.5) < 1e-12)
ok("vectorised with per-game cutoffs",
   length(fl$baseline_home_record(c("AAA", "DDD"), c("BBB", "EEE"), c(as_of, as_of), res, 0.55)) == 2L)
ok("rejects an impossible home rate", fails(fl$baseline_home_record("AAA", "BBB", as_of, res, 1)))
# Previous regular season only: 120 regular-season games (home won 2 of 3),
# plus playoff, play-in, All-Star and a duplicate row that must all be ignored.
mk_box <- function(n, season, stype, home, away, won, id_prefix) data.frame(
  game_id = paste0(id_prefix, seq_len(n)), season = season, season_type = stype, team_home_away = "home",
  team_abbreviation = home, opponent_team_abbreviation = away, team_winner = won, stringsAsFactors = FALSE)
reg <- mk_box(120, 2026L, 2L, "BOS", "NY", rep(c(TRUE, TRUE, FALSE), 40), "r")
box <- rbind(reg,
             mk_box(30, 2026L, 3L, "BOS", "NY", FALSE, "p"),     # playoffs
             mk_box(4, 2026L, 5L, "BOS", "NY", FALSE, "i"),      # play-in
             mk_box(3, 2026L, 2L, "STARS", "STRIPES", FALSE, "a"),  # All-Star
             mk_box(30, 2027L, 2L, "BOS", "NY", FALSE, "c"),     # current season
             reg[1:3, ])                                          # duplicate game rows
nba <- c("BOS", "NY")
ok("previous regular-season home share: playoffs, play-in, All-Star, other seasons and duplicates excluded",
   abs(fl$previous_season_home_win_rate(box, 2027, nba) - 2/3) < 1e-12)
box_tie <- rbind(box, mk_box(10, 2026L, 2L, "BOS", "NY", NA, "t"))
ok("ties (no winner) are excluded",
   abs(fl$previous_season_home_win_rate(box_tie, 2027, nba) - 2/3) < 1e-12)
ok("previous-season home rate needs >= 100 regular-season games",
   fails(fl$previous_season_home_win_rate(reg[1:50, ], 2027, nba)))

# ---- 3. merge ----------------------------------------------------------------
cat("append-only merge\n")
row <- function(id, kind = "genuine", start = "2026-11-01T23:00:00Z", gen = "2026-11-01T12:00:00Z",
                p = 0.6, hw = NA, date = "2026-11-01") list(
  game_id = id, game_date = date, game_start = start, home_team = "BOS", away_team = "NYK",
  kind = kind, forecast_generated_at = gen, home_win_probability = p,
  baseline_coin_flip = 0.5, baseline_home_record = 0.55, home_won = hw)
prev <- list(row("1"), row("2", hw = TRUE))
m <- fl$merge_forecast_ledger(prev, list(row("1", gen = "2026-11-01T18:00:00Z", p = 0.7), row("3")))
r1 <- m$rows[[which(vapply(m$rows, `[[`, "", "game_id") == "1")]]
ok("rerun before tip keeps the first forecast probability", r1$home_win_probability == 0.6)
ok("rerun before tip keeps the first forecast time", r1$forecast_generated_at == "2026-11-01T12:00:00Z")
ok("new game appended", m$added == 1L && length(m$rows) == 3L)
m2 <- fl$merge_forecast_ledger(prev, list(row("1", hw = FALSE)))
ok("home_won fills from null", identical(m2$rows[[1]]$home_won, FALSE) && m2$filled == 1L)
m3 <- fl$merge_forecast_ledger(prev, list(row("2", hw = FALSE)))
ok("a set home_won is never overwritten",
   identical(m3$rows[[2]]$home_won, TRUE) && length(m3$flags) == 1L)
m4 <- fl$merge_forecast_ledger(prev, list(row("1", hw = NA)))
ok("a null candidate result does not clear anything", identical(m4$rows, prev))
m5 <- fl$merge_forecast_ledger(prev, list(row("1", start = "2026-11-03T00:00:00Z", date = "2026-11-02")))
r5 <- m5$rows[[which(vapply(m5$rows, `[[`, "", "game_id") == "1")]]
ok("postponed after the forecast: game_start moves",
   m5$moved == 1L && r5$game_start == "2026-11-03T00:00:00Z" && r5$game_date == "2026-11-02" &&
   r5$forecast_generated_at == "2026-11-01T12:00:00Z" && r5$home_win_probability == 0.6)
ok("rows stay sorted by game_start", m5$rows[[2]]$game_id == "1")
m6 <- fl$merge_forecast_ledger(prev, list(row("1", start = "2026-11-01T10:00:00Z")))
ok("moved before the forecast: row left and flagged",
   m6$moved == 0L && m6$rows[[1]]$game_start == "2026-11-01T23:00:00Z" && length(m6$flags) == 1L)
m7 <- fl$merge_forecast_ledger(prev, list(row("1", kind = "backtest")))
ok("one row per game per kind", length(m7$rows) == 3L &&
   anyDuplicated(vapply(m7$rows, function(r) paste(r$game_id, r$kind), "")) == 0L)
cands <- list(row("1", hw = TRUE), row("2", hw = TRUE), row("3"))
once  <- fl$merge_forecast_ledger(list(), cands)$rows
twice <- fl$merge_forecast_ledger(once, cands)
ok("second identical run changes no row", identical(twice$rows, once) &&
   twice$added == 0L && twice$filled == 0L && twice$moved == 0L)

# ---- 4. candidates + validation ----------------------------------------------
cat("candidates and validation\n")
sched <- data.frame(
  game_id = c("401", "402", "403"), game_date = c("2026-11-01", "2026-11-01", "2026-11-02"),
  game_start = utc(c("2026-11-01 23:00:00", "2026-11-02 00:30:00", "2026-11-02 23:00:00")),
  home_short = c("Celtics", "Lakers", "Knicks"), away_short = c("Knicks", "Suns", "Celtics"),
  home_team = c("BOS", "LAL", "NYK"), away_team = c("NYK", "PHX", "BOS"),
  home_won = c(TRUE, NA, NA), stringsAsFactors = FALSE)
log_df <- data.frame(
  game_id = c("hash1", "402", "403", "999"), season = 2027L,
  game_date = as.Date(c("2026-11-01", "2026-11-01", "2026-11-02", "2026-11-05")),
  home_team = c("Celtics", "Lakers", "Knicks", "Heat"), away_team = c("Knicks", "Suns", "Celtics", "Magic"),
  predicted_home_win_prob = rep(0.5, 4),
  prediction_timestamp = utc(c("2026-10-30 12:00:00", "2026-10-30 12:00:00", "2026-10-20 00:00:00", "2026-10-30 12:00:00")),
  log_source = c("LOGGED_PREGAME", "LOGGED_PREGAME", "BACKTEST_PREWEEK", "LOGGED_PREGAME"),
  status = c("RESOLVED", "PENDING", "PENDING", "PENDING"),
  actual_winner = c("Celtics", NA, NA, NA), stringsAsFactors = FALSE)
log_df$predicted_home_win_prob[1] <- 0.61  # synthetic fixture rows
log_df$predicted_home_win_prob[2] <- 0.4
now <- utc("2026-11-03 12:00:00")
cd <- fl$build_forecast_ledger_candidates(log_df, sched, 2027, 0.55, now)
ok("unmatched log rows are reported, not written", identical(cd$unmatched, "999") && length(cd$rows) == 3L)
ok("hash ids resolve to the schedule's ESPN id", cd$rows[[1]]$game_id == "401")
ok("team codes come from the crosswalk columns", cd$rows[[1]]$home_team == "BOS")
ok("genuine keeps the log timestamp", cd$rows[[1]]$kind == "genuine" &&
   cd$rows[[1]]$forecast_generated_at == "2026-10-30T12:00:00Z")
ok("backtest is stamped with the run time", cd$rows[[3]]$kind == "backtest" &&
   cd$rows[[3]]$forecast_generated_at == "2026-11-03T12:00:00Z")
ok("result from the log", identical(cd$rows[[1]]$home_won, TRUE))
ok("pending result is NA", is.na(cd$rows[[2]]$home_won))
ok("backtest baseline uses no result from its own game or later",
   cd$rows[[3]]$baseline_home_record ==
     round(fl$baseline_home_record("NYK", "BOS", utc("2026-11-02 23:00:00"),
                                   sched[!is.na(sched$home_won), ], 0.55), 4))
pl <- fl$forecast_ledger_payload(fl$merge_forecast_ledger(list(), cd$rows)$rows, "2026-27", now)
ok("valid payload passes validation", !fails(fl$validate_forecast_ledger(pl)))
ok("top-level field order", identical(names(pl), c("schema_version", "sport", "season", "generated_at", "rows")))
bad <- pl; bad$rows[[1]]$forecast_generated_at <- "2026-11-02T00:00:00Z"
ok("genuine forecast after tip is rejected", fails(fl$validate_forecast_ledger(bad)))
bad <- pl; bad$rows[[2]]$home_win_probability <- 1.2
ok("probability outside [0,1] is rejected", fails(fl$validate_forecast_ledger(bad)))
bad <- pl; bad$rows[[3]] <- bad$rows[[1]]
ok("duplicate (game_id, kind) is rejected", fails(fl$validate_forecast_ledger(bad)))
bad <- pl; bad$rows[[1]]$game_start <- "2026-11-01 23:00:00"
ok("non-UTC-ISO time is rejected", fails(fl$validate_forecast_ledger(bad)))
txt <- fl$forecast_ledger_json_text(pl)
ok("null results serialise as null", grepl('"home_won": null', txt, fixed = TRUE))
ok("generated_at sits in the first 4096 bytes (publish gate F)",
   regexpr('"generated_at"', substr(txt, 1, 4096), fixed = TRUE) > 0)

# ---- 4b. SB-1 schema rules ---------------------------------------------------
cat("SB-1 schema rules\n")
lo <- fl$FORECAST_LEDGER_PROB_BOUNDS[1]; hi <- fl$FORECAST_LEDGER_PROB_BOUNDS[2]
ok("probability 0 clamps to the lower bound", identical(fl$forecast_ledger_clamp(0), lo))
ok("probability 1 clamps to the upper bound", identical(fl$forecast_ledger_clamp(1), hi))
ok("tiny probability clamps to the lower bound", identical(fl$forecast_ledger_clamp(lo / 2), lo))
ok("in-range probability is only rounded to 4 dp",
   identical(fl$forecast_ledger_clamp(61234L / 100000), round(61234L / 100000, 4)))
ok("bounds are 0.001 and 0.999", isTRUE(all.equal(c(lo, hi), c(1L, 999L) / 1000)))
m8 <- fl$merge_forecast_ledger(list(row("1", hw = TRUE)), list(row("1", hw = TRUE, start = "2026-11-03T00:00:00Z")))
ok("no reschedule once the result is recorded",
   m8$moved == 0L && m8$rows[[1]]$game_start == "2026-11-01T23:00:00Z" && length(m8$flags) == 1L)
bad <- pl; bad$rows[[1]]$home_team <- "nyk"
ok("lower-case team code is rejected", fails(fl$validate_forecast_ledger(bad)))
bad <- pl; bad$rows[[1]]$away_team <- bad$rows[[1]]$home_team
ok("home == away is rejected", fails(fl$validate_forecast_ledger(bad)))
bad <- pl; bad$rows[[1]]$home_win_probability <- 0
ok("probability of exactly 0 is rejected", fails(fl$validate_forecast_ledger(bad)))
bad <- pl; bad$rows[[1]]$game_id <- 401
ok("numeric game_id is rejected", fails(fl$validate_forecast_ledger(bad)))
bad <- pl; bad$generated_at <- "2026-10-01T00:00:00Z"
ok("forecast_generated_at after the file's generated_at is rejected", fails(fl$validate_forecast_ledger(bad)))
bad <- pl; bad$season <- "2027"
ok("NBA season must be YYYY-YY", fails(fl$validate_forecast_ledger(bad)))

cfg_archive_dir <- local({ e <- new.env(); old <- setwd(REPO_ROOT); on.exit(setwd(old))
  sys.source("config.R", envir = e); normalizePath(e$FORECAST_LEDGER_ARCHIVE_DIR, winslash = "/", mustWork = FALSE) })
pw <- readLines(file.path(REPO_ROOT, "tools", "publish_web.R"), warn = FALSE)
ok("publish_web.R stages the archive folder", any(grepl('"data/forecast_ledger_archive"', pw, fixed = TRUE)))

# ---- 4c. season rollover (end to end through run_build_forecast_ledger) ------
cat("season rollover\n")
td <- tempfile("fl_"); dir.create(td)
prev_rows <- data.frame(season = 2026L, status = "RESOLVED", home_team = "Celtics", away_team = "Knicks",
                        actual_winner = rep(c("Celtics", "Knicks"), 60), game_id = paste0("p", 1:120),
                        game_date = as.Date("2026-03-01"), predicted_home_win_prob = 0.5,
                        prediction_timestamp = utc("2026-02-28 12:00:00"), log_source = "BACKTEST_SEEDED",
                        stringsAsFactors = FALSE)
saveRDS(rbind(prev_rows, log_df), file.path(td, "log.rds"))
saveRDS(box, file.path(td, "box.rds"))
saveRDS(data.frame(id = sched$game_id, start_date = format(sched$game_start, "%Y-%m-%dT%H:%MZ", tz = "UTC"),
                   game_date = as.Date(sched$game_date), home_short_display_name = sched$home_short,
                   away_short_display_name = sched$away_short,
                   home_abbreviation = c("BOS", "LAL", "NY"), away_abbreviation = c("NY", "PHX", "BOS"),
                   home_winner = c(TRUE, NA, NA), status_type_completed = c(TRUE, FALSE, FALSE),
                   stringsAsFactors = FALSE), file.path(td, "sched.rds"))
old_file <- fl$forecast_ledger_payload(list(row("old1", start = "2026-04-01T23:00:00Z", gen = "2026-04-01T12:00:00Z",
                                                date = "2026-04-01", hw = TRUE)),
                                       "2025-26", utc("2026-04-02 00:00:00"))
old_file$rows[[1]]$home_team <- "BOS"; old_file$rows[[1]]$away_team <- "NYK"
outp <- file.path(td, "forecast_ledger.json")
writeLines(fl$forecast_ledger_json_text(old_file), outp)
rr <- suppressMessages(fl$run_build_forecast_ledger(REPO_ROOT, log_path = file.path(td, "log.rds"),
                                                    schedule_path = file.path(td, "sched.rds"), box_path = file.path(td, "box.rds"),
                                                    out_path = outp, archive_dir = td, now = now))
nj <- jsonlite::fromJSON(outp, simplifyVector = FALSE)
ok("new season starts the file over", nj$season == "2026-27" &&
   !("old1" %in% vapply(nj$rows, `[[`, "", "game_id")) && length(nj$rows) == 3L)
arch <- file.path(td, "forecast_ledger_2025-26.json")
ok("old season archived", file.exists(arch))
ok("archive is the finished season's file, byte for byte",
   identical(readLines(arch, warn = FALSE), strsplit(fl$forecast_ledger_json_text(old_file), "
")[[1]]))
ok("archive keeps every row", length(fl$read_forecast_ledger_rows(arch)) == 1L &&
   identical(jsonlite::fromJSON(arch, simplifyVector = FALSE)$season, "2025-26"))
bigger <- old_file; bigger$rows[[2]] <- bigger$rows[[1]]; bigger$rows[[2]]$game_id <- "old2"
writeLines(fl$forecast_ledger_json_text(bigger), arch)
writeLines(fl$forecast_ledger_json_text(old_file), outp)
ok("never overwrites a fuller archive", fails(fl$forecast_ledger_archive_season(outp, td)))
ok("default archive dir is data/forecast_ledger_archive (committed, not web/public)",
   grepl("data/forecast_ledger_archive$", cfg_archive_dir) && !grepl("web/public", cfg_archive_dir))
older <- old_file; older$season <- "2027-28"
writeLines(fl$forecast_ledger_json_text(older), outp)
ok("season never goes backwards",
   fails(suppressMessages(fl$run_build_forecast_ledger(REPO_ROOT, log_path = file.path(td, "log.rds"),
                                                       schedule_path = file.path(td, "sched.rds"), box_path = file.path(td, "box.rds"),
                                                       out_path = outp, archive_dir = td, now = now))))
unlink(td, recursive = TRUE)

# ---- 5. wiring ---------------------------------------------------------------
cat("wiring\n")
cfg <- new.env(parent = globalenv())
old <- setwd(REPO_ROOT); sys.source("config.R", envir = cfg); setwd(old)
ok("WEB_DATA_FILES lists forecast_ledger.json",
   any(basename(cfg$WEB_DATA_FILES) == "forecast_ledger.json"))
dm <- readLines(file.path(REPO_ROOT, "tools", "write_data_manifest.R"), warn = FALSE)
ok("manifest description + spec", sum(grepl('"forecast_ledger.json"', dm, fixed = TRUE)) >= 3L)
pipe <- readLines(file.path(REPO_ROOT, "run_full_pipeline.R"), warn = FALSE)
ok("pipeline stage registered", any(grepl("tools/build_forecast_ledger.R", pipe, fixed = TRUE)) &&
   any(grepl("run_build_forecast_ledger", pipe, fixed = TRUE)))
pub <- file.path(REPO_ROOT, "web", "public", "data", "forecast_ledger.json")
ok("committed ledger exists", file.exists(pub))
if (file.exists(pub)) {
  j <- jsonlite::fromJSON(pub, simplifyVector = FALSE)
  j$rows <- lapply(j$rows, function(r) { if (is.null(r$home_won)) r$home_won <- NA; r })
  ok("committed ledger validates", !fails(fl$validate_forecast_ledger(j)))
  ok("no betting terms in the committed ledger",
     !grepl("\\b(bet|bets|betting|wager|stake|moneyline|parlay|sportsbook|bookmaker|vig|spread|gambling|implied_probability|market_odds|american_odds)\\b",
            paste(readLines(pub, warn = FALSE), collapse = "\n"), ignore.case = TRUE, perl = TRUE))
}

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0L) quit(status = 1L)
