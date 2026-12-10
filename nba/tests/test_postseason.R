# ==============================================================================
# tests/test_postseason.R - postseason.json (front-office#288, PA-2 NBA Postseason page).
# Offline, base R plus jsonlite; writes only to tempdir(). cache/ is untracked, so every rule
# runs against a synthetic schedule, ledger and predictor; only the committed JSON and the
# repo's own scripts are read.
#   1. no play-in or playoff games yet -> not_set, four empty rounds
#   2. play-in: states, records, conference, forecasts from genuine ledger rows only
#   3. series: grouping, rounds (ESPN label and inferred), wins, winner, unplayed game dropped
#   4. FREEZE: a prediction is recorded only before Game 1, once, and never recomputed
#   5. GRADING: only a complete series with a prediction recorded before Game 1 is graded
#   6. complete once the Finals are decided; the real simulate_matchup() predictor
#   7. the committed JSON, the pipeline and manifest wiring, banned vocabulary
# Run: Rscript tests/test_postseason.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/") else normalizePath(base, winslash = "/")
})
setwd(root_dir)
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source("export_postseason.R")
log_warn <- function(msg, ...) invisible(NULL)

utc <- function(x) as.POSIXct(x, tz = "UTC")
# One schedule row in hoopR's shape (ESPN abbreviations: NY, GS, SA, ...).
g <- function(id, type, tip, away, home, away_score = 0L, home_score = 0L, done = FALSE,
              state = if (done) "post" else "pre", round = if (type == 2L) "STD" else NA_character_) {
  data.frame(game_id = id, season_type = type, type_abbreviation = round, notes_headline = "",
             date = format(utc(tip), "%Y-%m-%dT%H:%MZ", tz = "UTC"), game_date = substr(tip, 1, 10),
             home_abbreviation = home, away_abbreviation = away,
             home_display_name = paste(home, "City"), away_display_name = paste(away, "City"),
             home_score = as.integer(home_score), away_score = as.integer(away_score),
             status_type_completed = done, status_type_state = state, stringsAsFactors = FALSE)
}
conf <- list(BOS = "East", NYK = "East", MIA = "East", ORL = "East", CHA = "East", PHI = "East",
             OKC = "West", DEN = "West", GSW = "West", LAC = "West", SAS = "West", PHX = "West")
reg <- rbind(
  g("r1", 2L, "2027-04-11 23:00:00", "NY", "BOS", 100, 110, TRUE),
  g("r2", 2L, "2027-04-11 23:00:00", "GS", "OKC", 101, 99, TRUE),
  g("r3", 2L, "2026-12-16 01:00:00", "NY", "SA", 90, 95, TRUE, round = "CC"),  # NBA Cup final: not in records
  g("r4", 2L, "2027-02-15 01:00:00", "EAST", "WEST", 150, 160, TRUE)          # All-Star: not an NBA side
)
NOW <- utc("2027-04-20 12:00:00")

# 1. not_set --------------------------------------------------------------------------------
r0 <- build_postseason(reg, conferences = conf, season = 2027L, now = NOW)
ok("1a no postseason games -> not_set", identical(r0$status, "not_set"))
ok("1b four rounds in order, all empty",
   identical(vapply(r0$rounds, `[[`, "", "code"), c("R1", "R2", "CF", "FIN")) &&
     all(vapply(r0$rounds, function(r) length(r$series), 0L) == 0L))
ok("1c no play-in games, empty prediction log", length(r0$play_in$games) == 0L && length(r0$prediction_log) == 0L)
ok("1d regular season complete; season label", isTRUE(r0$regular_season_complete) && identical(r0$season_label, "2026-27"))
r0b <- build_postseason(rbind(reg, g("r5", 2L, "2027-04-12 23:00:00", "MIA", "ORL")), season = 2027L, now = NOW)
ok("1e an unplayed regular-season game -> not complete", identical(r0b$regular_season_complete, FALSE))
js0 <- fromJSON(as.character(ps_to_json(r0)), simplifyVector = FALSE)
ok("1f JSON: empty rounds are arrays", is.list(js0$rounds[[1]]$series) && length(js0$rounds[[1]]$series) == 0L)

# 2. play-in --------------------------------------------------------------------------------
pi <- rbind(
  g("p1", 5L, "2027-04-14 23:00:00", "CHA", "MIA", 100, 105, TRUE, round = "STD"),  # genuine row, MIA favoured -> right
  g("p2", 5L, "2027-04-15 02:00:00", "LAC", "GS", 110, 104, TRUE, round = "STD"),   # genuine row, GSW favoured -> wrong
  g("p3", 5L, "2027-04-16 23:00:00", "PHI", "MIA", 99, 98, TRUE, round = "STD"),    # backtest row only -> ungraded
  g("p4", 5L, "2027-04-20 13:00:00", "PHX", "LAC", round = "STD")                   # still to play
)
ledger <- list(rows = list(
  list(game_id = "p1", kind = "genuine", home_team = "MIA", home_win_probability = 0.62, forecast_generated_at = "2027-04-14T10:00:00Z"),
  list(game_id = "p2", kind = "genuine", home_team = "GSW", home_win_probability = 0.55, forecast_generated_at = "2027-04-14T10:00:00Z"),
  list(game_id = "p3", kind = "backtest", home_team = "MIA", home_win_probability = 0.70, forecast_generated_at = "2027-04-18T10:00:00Z")
))
r1 <- build_postseason(rbind(reg, pi), ledger = ledger, conferences = conf, season = 2027L, now = NOW)
pg <- setNames(r1$play_in$games, vapply(r1$play_in$games, `[[`, "", "game_id"))
ok("2a status in_progress once the play-in is on the schedule", identical(r1$status, "in_progress"))
ok("2b ESPN abbreviations mapped to pipeline codes", identical(pg$p2$home$team, "GSW"))
ok("2c states", identical(pg$p1$state, "final") && identical(pg$p4$state, "scheduled"))
ok("2d conference and records (Cup final and All-Star left out)",
   identical(pg$p1$conference, "East") && identical(r1$rounds[[1]]$series, list()) &&
     identical(ps_records(ps_games(reg))[["NYK"]], "0-1"))
ok("2e genuine forecast graded right", isTRUE(pg$p1$forecast_correct) && isTRUE(all.equal(pg$p1$forecast$home_win_probability, 0.62)))
ok("2f genuine forecast graded wrong", identical(pg$p2$forecast_correct, FALSE) && identical(pg$p2$winner, "LAC"))
ok("2g backtest row ignored: no forecast, not graded", identical(pg$p3$forecast, NA) && is.na(pg$p3$forecast_correct))
ok("2h play-in summary", r1$summary$play_in_games == 4L && r1$summary$play_in_final == 3L &&
     r1$summary$play_in_graded == 2L && r1$summary$play_in_correct == 1L)

# 3. series ---------------------------------------------------------------------------------
series_games <- function(home, away, first_tip, results, round = "RD16") {
  # results: character vector of "H" (team hosting Game 1 wins) / "A" / "" (not played); 2-2-1-1-1
  host <- c(TRUE, TRUE, FALSE, FALSE, TRUE, FALSE, TRUE)
  rows <- lapply(seq_along(results), function(i) {
    h <- if (host[i]) home else away; a <- if (host[i]) away else home
    tip <- format(utc(first_tip) + (i - 1) * 2 * 86400, "%Y-%m-%d %H:%M:%S")
    if (!nzchar(results[i])) return(g(sprintf("%s%s%d", home, away, i), 3L, tip, a, h, round = round))
    first_wins <- results[i] == "H"
    hs <- if ((h == home) == first_wins) 110 else 100
    g(sprintf("%s%s%d", home, away, i), 3L, tip, a, h, 210 - hs, hs, TRUE, round = round)
  })
  do.call(rbind, rows)
}
s_bos <- series_games("BOS", "NY", "2027-04-18 17:00:00", c("H", "H", "A", "H", "H", "", ""))     # BOS 4-1, games 6-7 left on schedule
s_okc <- series_games("OKC", "DEN", "2027-04-19 00:00:00", c("A", "H", ""), round = NA_character_)  # unlabelled, 1-1, game 3 to play
sched <- rbind(reg, pi, s_bos, s_okc)
r2 <- build_postseason(sched, conferences = conf, season = 2027L, now = NOW)
sb <- r2$rounds[[1]]$series[[1]]; so <- r2$rounds[[1]]$series[[2]]
ok("3a two first-round series, ordered by Game 1", length(r2$rounds[[1]]$series) == 2L && identical(sb$team_a$team, "BOS"))
ok("3b home court to the Game 1 host; series id stable", identical(sb$team_a$team, "BOS") && identical(sb$series_id, "2027_BOS_NYK"))
ok("3c wins, winner and complete", sb$wins_a == 4L && sb$wins_b == 1L && identical(sb$winner, "BOS") && identical(sb$state, "complete"))
ok("3d unplayed games after the series ended are dropped", length(sb$games) == 5L)
ok("3e round inferred without an ESPN label; in progress", identical(so$state, "in_progress") && so$wins_a == 1L && so$wins_b == 1L)
ok("3f conference on a conference series", identical(sb$conference, "East") && identical(so$conference, "West"))
ok("3g game rows: number, host, scores", sb$games[[3]]$game_number == 3L && identical(sb$games[[3]]$home_team, "NYK") &&
     identical(sb$games[[3]]$winner, "NYK"))
s_r2 <- series_games("BOS", "MIA", "2027-05-05 23:00:00", c(""), round = NA_character_)
r2b <- build_postseason(rbind(sched, s_r2), conferences = conf, season = 2027L, now = NOW)
ok("3h a second series for a team is inferred as the next round",
   length(r2b$rounds[[2]]$series) == 1L && identical(r2b$rounds[[2]]$series[[1]]$series_id, "2027_BOS_MIA"))

# 4. FREEZE ---------------------------------------------------------------------------------
calls <- character(0)
pred_a <- function(a, b) { calls <<- c(calls, paste(a, b)); list(team_a_win_probability = 0.7, expected_games = 5.6) }
pred_b <- function(a, b) { calls <<- c(calls, paste(a, b)); list(team_a_win_probability = 0.2, expected_games = 6.1) }
pre <- rbind(reg, series_games("BOS", "NY", "2027-04-18 17:00:00", rep("", 7)))
before <- utc("2027-04-17 12:00:00")
f1 <- build_postseason(pre, predict_fn = pred_a, conferences = conf, season = 2027L, now = before)
ok("4a FREEZE: prediction recorded before Game 1", length(f1$prediction_log) == 1L &&
     identical(f1$prediction_log[[1]]$generated_at, "2027-04-17T12:00:00Z") &&
     isTRUE(all.equal(f1$rounds[[1]]$series[[1]]$prediction$team_a_win_probability, 0.7)))
prev1 <- fromJSON(as.character(ps_to_json(f1)), simplifyVector = FALSE)
calls <- character(0)
f2 <- build_postseason(pre, previous = prev1, predict_fn = pred_b, conferences = conf, season = 2027L, now = utc("2027-04-18 09:00:00"))
ok("4b FREEZE: a rerun before Game 1 keeps the first prediction and does not recompute",
   length(calls) == 0L && length(f2$prediction_log) == 1L &&
     isTRUE(all.equal(f2$rounds[[1]]$series[[1]]$prediction$team_a_win_probability, 0.7)))
calls <- character(0)
late <- build_postseason(rbind(reg, s_bos), predict_fn = pred_a, conferences = conf, season = 2027L, now = NOW)
ok("4c FREEZE: no prediction is made once Game 1 has tipped off",
   length(calls) == 0L && length(late$prediction_log) == 0L && identical(late$rounds[[1]]$series[[1]]$prediction, NA))
started <- rbind(reg, series_games("BOS", "NY", "2027-04-18 17:00:00", rep("", 7)))
calls <- character(0)
late2 <- build_postseason(started, predict_fn = pred_a, conferences = conf, season = 2027L, now = utc("2027-04-18 17:30:00"))
ok("4d FREEZE: a series whose Game 1 is under way (no score yet) is not predicted", length(calls) == 0L &&
     identical(late2$rounds[[1]]$series[[1]]$state, "in_progress"))
ok("4e FREEZE: the log is carried forward even when its series leaves the schedule",
   length(build_postseason(reg, previous = prev1, season = 2027L, now = NOW)$prediction_log) == 1L)
ok("4f FREEZE: a new season starts a new log",
   length(build_postseason(reg, previous = prev1, season = 2028L, now = NOW)$prediction_log) == 0L)

# 5. GRADING --------------------------------------------------------------------------------
done <- rbind(reg, s_bos)
gr <- build_postseason(done, previous = prev1, predict_fn = pred_b, conferences = conf, season = 2027L, now = NOW)
gs <- gr$rounds[[1]]$series[[1]]
ok("5a GRADING: complete series graded on the frozen pre-series prediction (BOS 70%, BOS won)",
   isTRUE(gs$prediction_correct) && isTRUE(all.equal(gs$prediction$team_a_win_probability, 0.7)) &&
     gr$summary$series_graded == 1L && gr$summary$series_correct == 1L)
wrong <- prev1; wrong$prediction_log[[1]]$team_a_win_probability <- 0.3
gw <- build_postseason(done, previous = wrong, conferences = conf, season = 2027L, now = NOW)
ok("5b GRADING: a missed call is graded false", identical(gw$rounds[[1]]$series[[1]]$prediction_correct, FALSE) &&
     gw$summary$series_correct == 0L)
ug <- build_postseason(done, predict_fn = pred_a, conferences = conf, season = 2027L, now = NOW)
ok("5c GRADING: a complete series with no prediction before Game 1 is shown but not graded",
   identical(ug$rounds[[1]]$series[[1]]$state, "complete") && is.na(ug$rounds[[1]]$series[[1]]$prediction_correct) &&
     ug$summary$series_graded == 0L)
backdated <- prev1; backdated$prediction_log[[1]]$generated_at <- "2027-04-18T18:00:00Z"
gb <- build_postseason(done, previous = backdated, conferences = conf, season = 2027L, now = NOW)
ok("5d GRADING: a logged prediction made after Game 1 tipped off is neither shown nor graded",
   identical(gb$rounds[[1]]$series[[1]]$prediction, NA) && gb$summary$series_graded == 0L)
ip <- build_postseason(rbind(reg, s_okc), conferences = conf, season = 2027L, now = NOW,
                       previous = list(season = 2027L, prediction_log = list(list(series_id = "2027_DEN_OKC", team_a = "OKC", team_b = "DEN",
                         team_a_win_probability = 0.6, expected_games = 5.5, generated_at = "2027-04-18T12:00:00Z"))))
ok("5e GRADING: a series still in progress shows its prediction but is not graded",
   isTRUE(all.equal(ip$rounds[[1]]$series[[1]]$prediction$team_a_win_probability, 0.6)) &&
     is.na(ip$rounds[[1]]$series[[1]]$prediction_correct))
flip <- build_postseason(rbind(reg, s_okc), conferences = conf, season = 2027L, now = NOW,
                         previous = list(season = 2027L, prediction_log = list(list(series_id = "2027_DEN_OKC", team_a = "DEN", team_b = "OKC",
                           team_a_win_probability = 0.25, generated_at = "2027-04-18T12:00:00Z"))))
ok("5f GRADING: a log row keyed the other way round is flipped to the Game 1 host",
   isTRUE(all.equal(flip$rounds[[1]]$series[[1]]$prediction$team_a_win_probability, 0.75)))

# 6. complete + the real simulator -------------------------------------------------------
fin <- series_games("BOS", "OKC", "2027-06-03 00:30:00", c("H", "H", "H", "H"), round = "FINAL")
rc <- build_postseason(rbind(done, fin), conferences = conf, season = 2027L, now = utc("2027-06-20 12:00:00"))
ok("6a complete once the Finals are decided", identical(rc$status, "complete"))
ok("6b Finals series has no conference", is.na(rc$rounds[[4]]$series[[1]]$conference))
sim <- ps_load_simulate_matchup("playoff_simulator.R")
prof <- function(net, conf) list(playoffNetRtg = net, conference = conf, tacticalRatings = list(perimeterCreation = 50,
  dropVulnerability = 50, interiorDominance = 50, switchability = 50, clutchExecution = 50))
profiles <- list(BOS = prof(6, "East"), NYK = prof(-2, "East"))
set.seed(1); before_seed <- .Random.seed
pf <- ps_simulator_predict_fn(profiles, sim)
p1 <- pf("BOS", "NYK"); p2 <- pf("BOS", "NYK")
ok("6c simulate_matchup() read from playoff_simulator.R without running it", is.function(sim) && !exists("team_profiles"))
ok("6d the stronger team with home court is favoured; deterministic", p1$team_a_win_probability > 0.5 &&
     identical(p1, p2) && p1$expected_games >= 4 && p1$expected_games <= 7)
ok("6e the caller's RNG state is restored", identical(.Random.seed, before_seed))
ok("6f no profile -> no prediction", is.null(pf("BOS", "MIA")))

# 7. committed JSON and wiring -------------------------------------------------------------
committed <- file.path("web", "public", "data", "postseason.json")
ok("7a committed postseason.json exists", file.exists(committed))
if (file.exists(committed)) {
  cj <- fromJSON(committed, simplifyVector = FALSE)
  ok("7b schema_version and sport", identical(cj$schema_version, 1L) && identical(cj$sport, "nba"))
  ok("7c status is a known value", cj$status %in% c("not_set", "in_progress", "complete"))
  ok("7d four rounds", length(cj$rounds) == 4L)
}
pipe <- paste(readLines("run_full_pipeline.R", warn = FALSE), collapse = "\n")
pos <- function(s) regexpr(s, pipe, fixed = TRUE)
ok("7e pipeline stage registered after the simulator and the forecast ledger",
   pos('run_stage("export_postseason.R"') > pos('run_stage("tools/build_forecast_ledger.R"') &&
     pos('run_stage("export_postseason.R"') > pos('run_stage("playoff_simulator.R"') &&
     grepl('output = WEB_JSON_POSTSEASON, strict_output = TRUE', pipe, fixed = TRUE))
ok("7f config declares WEB_JSON_POSTSEASON", exists("WEB_JSON_POSTSEASON") && basename(WEB_JSON_POSTSEASON) == "postseason.json")
mf <- paste(readLines(file.path("tools", "write_data_manifest.R"), warn = FALSE), collapse = "\n")
ok("7g manifest description and spec", lengths(regmatches(mf, gregexpr('"postseason.json"', mf))) >= 2L)
# The policy's banned terms (CLAUDE.md), split with "." so this guard passes a plain-text scan.
banned <- gsub(".", "", "\\b(b.et|b.ets|b.etting|w.ager|moneyl.ine|p.arlay|sportsb.ook|bookm.aker|v.ig|spr.ead|spr.eads|g.ambling)\\b|over/.under|implied_.probability", fixed = TRUE)
ok("7i the guard catches a banned word and not a word containing it",
   grepl(banned, paste("a", paste0("b", "et"), "here")) && !grepl(banned, "alphabet"))
src <- paste(readLines("export_postseason.R", warn = FALSE), collapse = "\n")
ok("7h no banned vocabulary in the stage or its output",
   !grepl(banned, src, ignore.case = TRUE) && (!file.exists(committed) ||
     !grepl(banned, paste(readLines(committed, warn = FALSE), collapse = "\n"), ignore.case = TRUE)))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
