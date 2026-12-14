# ==============================================================================
# tests/test_forecast_ledger.R - forecast_ledger.json (NFL_analytics#338, Brief SB-3 of
# front-office#297, schema SB-1 front-office#298). Offline, base R plus jsonlite; writes only
# to tempdir(). cache/ is untracked, so every rule runs against a synthetic log and schedule
# and only the committed JSON is read from the repo.
#   1. kind, the pre-game window, results, ties, clamping, field order
#   2. baseline_home_record: shrinkage, log5, previous-season home shift, neutral sites
#   3. append-only: reruns change no row, results fill once, postponed games, season rollover
#   4. the committed JSON: contract, agreement with model_diagnostics.json, betting vocabulary
#   5. config / pipeline / manifest wiring
# Run: Rscript tests/test_forecast_ledger.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source("export_forecast_ledger.R")
log_warn <- function(msg, ...) invisible(NULL)  # keep the expected warnings out of the output

utc <- function(x) as.POSIXct(x, tz = "UTC")
NOW <- utc("2026-12-07 02:00:00")

game <- function(season, game_id, gameday, gametime, away, home, away_score = NA, home_score = NA,
                 location = "Home", game_type = "REG") {
  data.frame(season = season, game_id = game_id, gameday = gameday, gametime = gametime,
             away_team = away, home_team = home, away_score = away_score, home_score = home_score,
             location = location, game_type = game_type, stringsAsFactors = FALSE)
}
sched <- rbind(
  # 2025: three home wins, one away win, one tie (left out), one neutral game (left out)
  game(2025, "2025_01_A_B", "2025-09-07", "13:00", "KC", "BUF", 10, 20),
  game(2025, "2025_01_C_D", "2025-09-07", "13:00", "MIA", "DEN", 10, 20),
  game(2025, "2025_01_E_F", "2025-09-07", "13:00", "LV", "NE", 10, 20),
  game(2025, "2025_01_G_H", "2025-09-07", "13:00", "NYJ", "DAL", 30, 20),
  game(2025, "2025_01_I_J", "2025-09-07", "13:00", "SEA", "SF", 20, 20),
  game(2025, "2025_02_K_L", "2025-09-14", "09:30", "CHI", "GB", 30, 20, location = "Neutral"),
  game(2025, "2025_19_A_B", "2026-01-10", "16:30", "KC", "BUF", 30, 20, game_type = "WC"),
  # 2026
  game(2026, "2026_01_KC_BUF", "2026-09-13", "13:00", "KC", "BUF", 10, 20),   # G1 backtest
  game(2026, "2026_02_BUF_MIA", "2026-09-20", "13:00", "BUF", "MIA", 17, 17),  # G2 tie
  game(2026, "2026_13_MIA_KC", "2026-11-30", "13:00", "MIA", "KC", 21, 24),    # G3 genuine, graded
  game(2026, "2026_13_DEN_LV", "2026-11-30", "16:05", "DEN", "LV", 20, 10),    # G4 logged after kickoff
  game(2026, "2026_14_DEN_KC", "2026-12-07", "20:15", "DEN", "KC"),            # G5 in window
  game(2026, "2026_14_MIA_LV", "2026-12-07", "09:30", "MIA", "LV", location = "Neutral"),  # G7 neutral, in window
  game(2026, "2026_15_KC_BUF", "2026-12-14", "13:00", "KC", "BUF"),            # G6 outside window
  game(2026, "2026_15_NE_NYJ", "2026-12-14", NA, "NE", "NYJ")                  # G8 no kickoff time
)
log_row <- function(game_id, src, p, refreshed_at, logged_at = refreshed_at) {
  data.frame(season = 2026L, game_id = game_id, log_source = src, home_win_prob = p,
             refreshed_at = utc(refreshed_at), logged_at = utc(logged_at), stringsAsFactors = FALSE)
}
fake_log <- rbind(
  log_row("2026_01_KC_BUF", "BACKTEST_PREWEEK", 0.62, "2026-11-16 08:00:00"),
  log_row("2026_02_BUF_MIA", "BACKTEST_PREWEEK", 0.45, "2026-11-16 08:00:00"),
  log_row("2026_13_MIA_KC", "LOGGED_PREGAME", 0.58, "2026-11-30 12:00:00", "2026-11-25 12:00:00"),
  log_row("2026_13_DEN_LV", "LOGGED_PREGAME", 1.00, "2026-11-30 23:00:00"),
  log_row("2026_14_DEN_KC", "LOGGED_PREGAME", 0.66, "2026-12-06 20:00:00"),
  log_row("2026_14_MIA_LV", "LOGGED_PREGAME", 0.40, "2026-12-06 20:00:00"),
  log_row("2026_15_KC_BUF", "LOGGED_PREGAME", 0.55, "2026-12-06 20:00:00"),
  log_row("2026_15_NE_NYJ", "LOGGED_PREGAME", 0.50, "2026-12-06 20:00:00")
)
rows_by_key <- function(ledger) {
  r <- ledger$rows
  setNames(r, vapply(r, function(x) paste(x$game_id, x$kind, sep = "|"), ""))
}
row_json <- function(r) as.character(jsonlite::toJSON(r, auto_unbox = TRUE, null = "null", na = "null", digits = NA))
roundtrip <- function(ledger) jsonlite::fromJSON(as.character(fl_to_json(ledger)), simplifyVector = FALSE)

# ---- 1. kind, window, results ----------------------------------------------------------------
res1 <- build_forecast_ledger(fake_log, sched, previous = NULL, season = 2026L, now = NOW)
L1 <- res1$ledger
R1 <- rows_by_key(L1)
ok("FL-1 envelope: schema_version 1, sport nfl, season YYYY, UTC Z generated_at",
   identical(L1$schema_version, 1L) && identical(L1$sport, "nfl") && identical(L1$season, "2026") &&
     grepl("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$", L1$generated_at))
ok("FL-2 BACKTEST_PREWEEK rows are backtest",
   identical(R1[["2026_01_KC_BUF|backtest"]]$kind, "backtest") && !is.null(R1[["2026_02_BUF_MIA|backtest"]]))
ok("FL-3 a logged pre-game forecast written before kickoff is genuine (kept after kickoff)",
   !is.null(R1[["2026_13_MIA_KC|genuine"]]) &&
     identical(R1[["2026_13_MIA_KC|genuine"]]$forecast_generated_at, "2026-11-30T12:00:00Z"))
ok("FL-4 a logged forecast stamped after kickoff is backtest, not genuine",
   !is.null(R1[["2026_13_DEN_LV|backtest"]]) && is.null(R1[["2026_13_DEN_LV|genuine"]]))
ok("FL-5 unplayed games enter only within the pre-game window",
   !is.null(R1[["2026_14_DEN_KC|genuine"]]) && !is.null(R1[["2026_14_MIA_LV|genuine"]]) &&
     !any(grepl("^2026_15_KC_BUF", names(R1))))
ok("FL-6 a game with no kickoff time gets no row", !any(grepl("^2026_15_NE_NYJ", names(R1))))
ok("FL-7 game_start is the Eastern kickoff in UTC with a literal Z",
   identical(R1[["2026_14_DEN_KC|genuine"]]$game_start, "2026-12-08T01:15:00Z") &&
     identical(R1[["2026_14_DEN_KC|genuine"]]$game_date, "2026-12-07"))
ok("FL-8 every genuine row was generated strictly before game_start",
   all(vapply(Filter(function(r) r$kind == "genuine", L1$rows),
              function(r) .fl_parse_iso(r$forecast_generated_at) < .fl_parse_iso(r$game_start), TRUE)))
ok("FL-9 home_won: TRUE/FALSE when final, NA before the game",
   isTRUE(R1[["2026_01_KC_BUF|backtest"]]$home_won) && isTRUE(R1[["2026_13_MIA_KC|genuine"]]$home_won) &&
     identical(R1[["2026_13_DEN_LV|backtest"]]$home_won, FALSE) && is.na(R1[["2026_14_DEN_KC|genuine"]]$home_won))
ok("FL-10 a tie leaves home_won null and is reported (SB-1 rule 4)",
   is.na(R1[["2026_02_BUF_MIA|backtest"]]$home_won) && identical(res1$notes$ties, "2026_02_BUF_MIA") &&
     grepl('"home_won": null', paste(fl_to_json(list(rows = list(R1[["2026_02_BUF_MIA|backtest"]]))), collapse = "")))
ok("FL-11 probabilities are clamped strictly inside (0, 1)",
   identical(R1[["2026_13_DEN_LV|backtest"]]$home_win_probability, 0.999) &&
     all(vapply(L1$rows, function(r) r$home_win_probability > 0 && r$home_win_probability < 1 &&
                  r$baseline_home_record > 0 && r$baseline_home_record < 1, TRUE)))
ok("FL-12 every row has exactly the contract fields in order, coin flip 0.5",
   all(vapply(L1$rows, function(r) identical(names(r), FORECAST_LEDGER_FIELDS) && identical(r$baseline_coin_flip, 0.5), TRUE)))
ok("FL-13 one row per game per kind, sorted by game_start",
   !anyDuplicated(names(R1)) && !is.unsorted(vapply(L1$rows, `[[`, "", "game_start")))

# ---- 2. baseline_home_record ------------------------------------------------------------------
hfa <- fl_home_advantage_logit(sched, 2026L)
ok("FL-14 home advantage: previous regular season, winners only (ties, neutral, playoffs out)",
   isTRUE(all.equal(hfa, qlogis(3 / 4))))
ok("FL-15 no games yet: .500 v .500 shifted by the home advantage",
   isTRUE(all.equal(R1[["2026_01_KC_BUF|backtest"]]$baseline_home_record, round(0.75, 6))))
ph <- (0 + 5) / (0 + 10); pa <- (1 + 5) / (1 + 10)   # MIA 0-0, BUF 1-0 before week 2
want2 <- plogis(qlogis(ph * (1 - pa) / (ph * (1 - pa) + pa * (1 - ph))) + qlogis(3 / 4))
ok("FL-16 records shrunk with +5W/+5L, log5, then shifted",
   isTRUE(all.equal(R1[["2026_02_BUF_MIA|backtest"]]$baseline_home_record, round(want2, 6))))
# MIA before Dec 7: tie (0.5) + loss = 0.5 of 2; LV before Dec 7: loss = 0 of 1. Neutral: no shift.
ph <- (0 + 5) / (1 + 10); pa <- (0.5 + 5) / (2 + 10)
want7 <- ph * (1 - pa) / (ph * (1 - pa) + pa * (1 - ph))
ok("FL-17 a neutral-site game gets no home shift; a tie counts half a win",
   isTRUE(all.equal(R1[["2026_14_MIA_LV|genuine"]]$baseline_home_record, round(want7, 6))))
# At the 13:00 ET kickoff KC is 0-1 and MIA has one tie; the game itself does not count. At a
# later kickoff the same day it does (KC 1-1, MIA 0.5 of 2).
done26 <- sched[sched$season == 2026 & .fl_done(sched), ]
l5 <- function(p1, p2) p1 * (1 - p2) / (p1 * (1 - p2) + p2 * (1 - p1))
ok("FL-18 only games that kicked off before this game's game_start count toward the record",
   isTRUE(all.equal(fl_baseline_home_record(done26, "KC", "MIA", fl_kickoff("2026-11-30", "13:00"), FALSE, 0),
                    l5(5 / 11, 5.5 / 11))) &&
     isTRUE(all.equal(fl_baseline_home_record(done26, "KC", "MIA", fl_kickoff("2026-11-30", "20:20"), FALSE, 0),
                      l5(6 / 12, 5.5 / 12))))

# ---- 3. append-only --------------------------------------------------------------------------
prev <- roundtrip(L1)
res2 <- build_forecast_ledger(fake_log, sched, previous = prev, season = 2026L, now = NOW)
ok("FL-19 running twice on the same inputs changes no row",
   identical(vapply(res2$ledger$rows, row_json, ""), vapply(L1$rows, row_json, "")))

log_b <- fake_log
log_b$home_win_prob[log_b$game_id == "2026_14_DEN_KC"] <- 0.9          # model reran before kickoff
log_b$refreshed_at[log_b$game_id == "2026_14_DEN_KC"] <- utc("2026-12-07 22:00:00")
log_b$home_win_prob[log_b$game_id == "2026_13_MIA_KC"] <- 0.1          # log rewritten afterwards
sched_b <- sched
sched_b[sched_b$game_id == "2026_14_DEN_KC", c("away_score", "home_score")] <- c(14, 27)
later <- utc("2026-12-08 12:00:00")
res3 <- build_forecast_ledger(log_b, sched_b, previous = prev, season = 2026L, now = later)
R3 <- rows_by_key(res3$ledger)
ok("FL-20 every existing row is kept and keeps its forecast; only home_won fills",
   all(names(R1) %in% names(R3)) &&
     identical(R3[["2026_14_DEN_KC|genuine"]]$home_win_probability, 0.66) &&
     identical(R3[["2026_13_MIA_KC|genuine"]]$home_win_probability, 0.58) &&
     isTRUE(R3[["2026_14_DEN_KC|genuine"]]$home_won) &&
     all(vapply(setdiff(names(R1), "2026_14_DEN_KC|genuine"), function(k) identical(row_json(R1[[k]]), row_json(R3[[k]])), TRUE)))
res4 <- build_forecast_ledger(fake_log, sched, previous = roundtrip(res3$ledger), season = 2026L,
                              now = utc("2026-12-14 06:00:00"))
ok("FL-21 the next week's game is appended once in the window, old rows untouched",
   !is.null(rows_by_key(res4$ledger)[["2026_15_KC_BUF|genuine"]]) &&
     all(vapply(names(R3), function(k) identical(row_json(R3[[k]]), row_json(rows_by_key(res4$ledger)[[k]])), TRUE)))

prev_conf <- prev
for (i in seq_along(prev_conf$rows)) if (prev_conf$rows[[i]]$game_id == "2026_01_KC_BUF") prev_conf$rows[[i]]$home_won <- FALSE
res5 <- build_forecast_ledger(fake_log, sched, previous = prev_conf, season = 2026L, now = NOW)
ok("FL-22 a recorded result is never overwritten; the conflict is reported",
   identical(rows_by_key(res5$ledger)[["2026_01_KC_BUF|backtest"]]$home_won, FALSE) &&
     identical(res5$notes$result_conflicts, "2026_01_KC_BUF"))

sched_p <- sched
sched_p$gameday[sched_p$game_id == "2026_14_DEN_KC"] <- "2026-12-09"   # postponed two days
res6 <- build_forecast_ledger(fake_log, sched_p, previous = prev, season = 2026L, now = NOW)
r6 <- rows_by_key(res6$ledger)[["2026_14_DEN_KC|genuine"]]
ok("FL-23 a postponed game moves its start while the forecast still precedes it",
   identical(r6$game_start, "2026-12-10T01:15:00Z") && identical(r6$game_date, "2026-12-09") &&
     "2026_14_DEN_KC" %in% res6$notes$postponed_moved)
sched_e <- sched
sched_e$gameday[sched_e$game_id == "2026_14_DEN_KC"] <- "2026-12-06"
sched_e$gametime[sched_e$game_id == "2026_14_DEN_KC"] <- "13:00"     # now before the forecast
res7 <- build_forecast_ledger(fake_log, sched_e, previous = prev, season = 2026L, now = NOW)
ok("FL-24 a start moved before the forecast is left as it was and reported",
   identical(rows_by_key(res7$ledger)[["2026_14_DEN_KC|genuine"]]$game_start, "2026-12-08T01:15:00Z") &&
     "2026_14_DEN_KC" %in% res7$notes$postponed_kept)

prev_future <- prev; prev_future$season <- "2027"
ok("FL-25 a previous ledger from a later season stops the stage",
   inherits(try(build_forecast_ledger(fake_log, sched, previous = prev_future, season = 2026L, now = NOW),
                silent = TRUE), "try-error"))
prev_old <- prev; prev_old$season <- "2025"
prev_old$rows <- list(modifyList(prev$rows[[1]], list(game_id = "2025_01_A_B")))
arch_dir <- file.path(tempdir(), "fl_archive_test")
unlink(arch_dir, recursive = TRUE)
res8 <- build_forecast_ledger(fake_log, sched, previous = prev_old, season = 2026L, now = NOW,
                              archive_dir = arch_dir)
ok("FL-26 a new season starts the file over (SB-1 rule 5)",
   !any(grepl("^2025_", vapply(res8$ledger$rows, `[[`, "", "game_id"))) &&
     length(res8$ledger$rows) == length(L1$rows))
arch_path <- file.path(arch_dir, "forecast_ledger_2025.json")
arch <- if (file.exists(arch_path)) jsonlite::fromJSON(arch_path, simplifyVector = FALSE) else NULL
ok("FL-26a rollover archives the previous ledger first, rows identical, path returned",
   identical(res8$archived, arch_path) && !is.null(arch) && identical(arch$season, "2025") &&
     identical(arch, roundtrip(prev_old)) &&
     identical(vapply(arch$rows, row_json, ""), vapply(roundtrip(prev_old)$rows, row_json, "")))
res8b <- build_forecast_ledger(fake_log, sched, previous = prev_old, season = 2026L, now = NOW,
                               archive_dir = arch_dir)
ok("FL-26b re-archiving an identical ledger is allowed and leaves the file unchanged",
   identical(res8b$archived, arch_path) &&
     identical(jsonlite::fromJSON(arch_path, simplifyVector = FALSE), arch))
prev_diff <- prev_old
prev_diff$rows[[1]]$home_win_probability <- 0.123
before_txt <- readLines(arch_path, warn = FALSE)
ok("FL-26c an existing archive with different content stops the stage and is not overwritten",
   inherits(try(build_forecast_ledger(fake_log, sched, previous = prev_diff, season = 2026L, now = NOW,
                                      archive_dir = arch_dir), silent = TRUE), "try-error") &&
     identical(readLines(arch_path, warn = FALSE), before_txt))
same_dir <- file.path(tempdir(), "fl_archive_same_season")
unlink(same_dir, recursive = TRUE)
res8d <- build_forecast_ledger(fake_log, sched, previous = prev, season = 2026L, now = NOW,
                               archive_dir = same_dir)
ok("FL-26d the same season writes no archive",
   is.null(res8d$archived) && !dir.exists(same_dir))
prev_v <- prev; prev_v$schema_version <- 2L
ok("FL-27 a previous ledger with another schema_version stops the stage",
   inherits(try(build_forecast_ledger(fake_log, sched, previous = prev_v, season = 2026L, now = NOW),
                silent = TRUE), "try-error"))

tmp <- tempfile(fileext = ".json"); writeLines("{not json", tmp)
ok("FL-28 an unreadable existing ledger stops the stage instead of being overwritten",
   inherits(try(fl_read_previous(tmp), silent = TRUE), "try-error"))

# ---- 4. the committed JSON -------------------------------------------------------------------
lp <- WEB_JSON_FORECAST_LEDGER
if (!file.exists(lp)) {
  cat("[SKIP] committed forecast_ledger.json not present\n")
} else {
  led <- jsonlite::fromJSON(lp, simplifyVector = FALSE)
  rows <- led$rows
  ok("FL-29 committed ledger: envelope and exact row fields",
     identical(as.integer(led$schema_version), 1L) && identical(led$sport, "nfl") &&
       identical(led$season, as.character(CURRENT_SEASON)) &&
       all(vapply(rows, function(r) identical(names(r), FORECAST_LEDGER_FIELDS), TRUE)))
  ok("FL-30 committed ledger: genuine rows strictly before game_start, one row per game per kind",
     all(vapply(Filter(function(r) r$kind == "genuine", rows),
                function(r) .fl_parse_iso(r$forecast_generated_at) < .fl_parse_iso(r$game_start), TRUE)) &&
       !anyDuplicated(vapply(rows, function(r) paste(r$game_id, r$kind), "")))
  diag <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "model_diagnostics.json"), simplifyVector = FALSE)
  # Refresh state only (CI and prepush set FO_REFRESH_STATE_OK=1): the same rule as
  # web/tests/helpers/refreshState.ts and forecast_ledger.contract.test.ts, keep them in step.
  # model_diagnostics.json already grades a freshly refreshed game and the ledger does not yet.
  # It publishes totals only, so that game cannot be left out: grade its ledger row instead.
  excused <- function(id) {
    f <- file.path(WEB_DATA_DIR, "games", paste0(id, ".json"))
    if (Sys.getenv("FO_REFRESH_STATE_OK") != "1" || !file.exists(f)) return(FALSE)
    d <- jsonlite::fromJSON(f, simplifyVector = FALSE)
    identical(d[["source"]], "espn_preliminary") && "explainability" %in% names(d[["data"]]) &&
      is.null(d[["data"]][["explainability"]])
  }
  finals <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "matchups_current_week.json"),
                               simplifyVector = FALSE)$matchups
  grade <- function(r) {
    if (!is.null(r$home_won) || !excused(r$game_id)) return(r)
    m <- Filter(function(x) identical(x$game_id, r$game_id), finals)
    if (length(m) == 0) return(r)
    hs <- m[[1]]$home_score
    as <- m[[1]]$away_score
    if (!is.null(hs) && !is.null(as) && hs != as) r$home_won <- hs > as
    r
  }
  g <- Filter(function(r) !is.null(r$home_won), lapply(Filter(function(r) r$kind == "genuine", rows), grade))
  y <- vapply(g, function(r) as.numeric(isTRUE(r$home_won)), 0)
  p <- vapply(g, `[[`, 0, "home_win_probability")
  ok("FL-31 genuine count and Brier agree with model_diagnostics.json genuine_pregame",
     length(g) == diag$genuine_pregame$n_games &&
       (length(g) == 0 || abs(mean((p - y)^2) - diag$genuine_pregame$brier) < 5e-4),
     sprintf("ledger n=%d brier=%.4f; diagnostics n=%s brier=%s", length(g),
             if (length(g)) mean((p - y)^2) else NA, diag$genuine_pregame$n_games, diag$genuine_pregame$brier))
  banned <- c("bet", "bets", "betting", "wager", "stake", "stakes", "moneyline", "parlay", "sportsbook",
              "bookmaker", "vig", "vigorish", "spread", "gambling", "odds", "juice")
  txt <- tolower(paste(readLines(lp, warn = FALSE), collapse = "\n"))
  toks <- unique(strsplit(txt, "[^a-z]+")[[1]])
  ok("FL-32 committed ledger uses no betting vocabulary",
     !any(toks %in% banned) && !any(vapply(c("over_under", "implied_probability", "market_odds", "american_odds"),
                                           function(b) grepl(b, txt, fixed = TRUE), TRUE)),
     paste(intersect(toks, banned), collapse = ", "))
}

# ---- 5. wiring --------------------------------------------------------------------------------
ok("FL-33 config.R defines the ledger path, schema version, window and prior",
   identical(basename(WEB_JSON_FORECAST_LEDGER), "forecast_ledger.json") &&
     identical(FORECAST_LEDGER_SCHEMA_VERSION, 1L) && FORECAST_LEDGER_PREGAME_WINDOW_HOURS > 0 &&
     identical(FORECAST_LEDGER_PRIOR_GAMES, 5) &&
     identical(LEDGER_ARCHIVE_DIR, file.path("data", "forecast_ledger_archive")))
pipe <- paste(readLines("run_full_pipeline.R", warn = FALSE), collapse = "\n")
ok("FL-34 the pipeline runs the export after the stage that logs forecasts",
   grepl('run_stage("export_forecast_ledger.R"', pipe, fixed = TRUE) &&
     grepl('call_fn = "run_export_forecast_ledger"', pipe, fixed = TRUE) &&
     grepl("output = WEB_JSON_FORECAST_LEDGER, strict_output = TRUE", pipe, fixed = TRUE) &&
     regexpr('run_stage("prediction_accuracy_logger.R"', pipe, fixed = TRUE) <
       regexpr('run_stage("export_forecast_ledger.R"', pipe, fixed = TRUE))
Sys.setenv(NFL_SKIP_MANIFEST_AUTORUN = "1")
source(file.path("tools", "write_data_manifest.R"))
man <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, DATA_MANIFEST_FILENAME), simplifyVector = FALSE)
ok("FL-35 manifest spec, description and data_manifest.json list forecast_ledger.json",
   "forecast_ledger.json" %in% names(DATA_MANIFEST_SPECS) &&
     nzchar(DM_DESCRIPTIONS[["forecast_ledger.json"]] %||% "") &&
     identical(man$datasets[["forecast_ledger.json"]]$builder, "export_forecast_ledger.R"))

cat(sprintf("\n%s: %d failure(s)\n", if (failures == 0L) "PASS" else "FAIL", failures))
if (failures > 0L) quit(status = 1L)
