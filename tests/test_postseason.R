# ==============================================================================
# tests/test_postseason.R - postseason.json (front-office#287, PA-1 NFL Postseason page).
# Offline, base R plus jsonlite; writes only to tempdir(). cache/ is untracked, so every rule
# runs against a synthetic schedule, ledger and playoff picture; only the committed JSON is
# read from the repo.
#   1. no postseason games yet -> not_set, empty rounds, no seeds
#   2. a bracket in progress: states, seeds from playoff_picture, forecast kinds
#   3. grading uses only genuine pre-game ledger rows; a final game without one stays ungraded
#   4. seeds are dropped when the Wild Card schedule disagrees with them
#   5. complete once the Super Bowl is final; neutral site flagged
#   6. the committed JSON, the pipeline and manifest wiring, betting vocabulary
# Run: Rscript tests/test_postseason.R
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
source("export_postseason.R")
log_warn <- function(msg, ...) invisible(NULL)

utc <- function(x) as.POSIXct(x, tz = "UTC")
game <- function(game_id, game_type, gameday, gametime, away, home, away_score = NA, home_score = NA,
                 location = "Home", season = 2026L) {
  data.frame(season = season, game_id = game_id, game_type = game_type, gameday = gameday,
             gametime = gametime, away_team = away, home_team = home, away_score = away_score,
             home_score = home_score, location = location, stringsAsFactors = FALSE)
}
# Regular season: one final game per pair is enough for records; all final.
reg <- rbind(
  game("2026_18_MIA_BUF", "REG", "2027-01-03", "13:00", "MIA", "BUF", 10, 24),
  game("2026_18_KC_DEN", "REG", "2027-01-03", "16:25", "KC", "DEN", 20, 17),
  game("2026_18_DAL_PHI", "REG", "2027-01-03", "13:00", "DAL", "PHI", 14, 14),
  game("2026_18_GB_DET", "REG", "2027-01-03", "16:25", "GB", "DET", 21, 28)
)
afc <- c("BUF", "DEN", "HOU", "BAL", "LAC", "PIT", "KC")
nfc <- c("SEA", "PHI", "DET", "TB", "LA", "GB", "SF")
seed_rows <- function(teams) lapply(seq_along(teams), function(i) list(seed = i, team = teams[i]))
picture <- list(afc_seeds = seed_rows(afc), nfc_seeds = seed_rows(nfc))
wc <- rbind(
  game("2026_19_KC_DEN", "WC", "2027-01-09", "16:30", "KC", "DEN", 13, 27),    # final, genuine row (DEN favoured)
  game("2026_19_PIT_HOU", "WC", "2027-01-09", "20:00", "PIT", "HOU", 24, 21),  # final, genuine row (HOU favoured) -> miss
  game("2026_19_LAC_BAL", "WC", "2027-01-10", "13:00", "LAC", "BAL", 20, 17),  # final, no genuine row -> ungraded
  game("2026_19_SF_PHI", "WC", "2027-01-10", "16:30", "SF", "PHI"),            # kicked off, no score yet
  game("2026_19_GB_DET", "WC", "2027-01-11", "20:00", "GB", "DET"),            # scheduled, current projection
  game("2026_19_LA_TB", "WC", "2027-01-11", "16:30", "LA", "TB")               # scheduled, nothing
)
ledger <- list(rows = list(
  list(game_id = "2026_19_KC_DEN", kind = "genuine", home_win_probability = 0.64, forecast_generated_at = "2027-01-09T12:00:00Z"),
  list(game_id = "2026_19_PIT_HOU", kind = "genuine", home_win_probability = 0.58, forecast_generated_at = "2027-01-09T12:00:00Z"),
  list(game_id = "2026_19_LAC_BAL", kind = "backtest", home_win_probability = 0.70, forecast_generated_at = "2027-01-12T12:00:00Z")
))
projected <- data.frame(season = 2026L, game_id = c("2026_19_GB_DET", "2026_19_LAC_BAL"),
                        home_win_prob = c(0.6123, 0.55), stringsAsFactors = FALSE)
names_map <- list(DEN = "Denver Broncos", KC = "Kansas City Chiefs")
NOW <- utc("2027-01-10 22:00:00")  # 17:00 Eastern: SF at PHI kicked off at 16:30

# 1. not_set ------------------------------------------------------------------------------
r0 <- build_postseason(reg, ledger = NULL, projected = NULL, picture = picture, season = 2026L, now = NOW)
ok("1a no postseason games -> not_set", identical(r0$status, "not_set"))
ok("1b four rounds, all empty", length(r0$rounds) == 4L && all(vapply(r0$rounds, function(r) length(r$games), 0L) == 0L))
ok("1c round order WC, DIV, CON, SB", identical(vapply(r0$rounds, `[[`, "", "code"), c("WC", "DIV", "CON", "SB")))
ok("1d no seeds before the bracket exists", identical(r0$seeds_verified, FALSE))
ok("1e regular season complete flag", isTRUE(r0$regular_season_complete))
r0b <- build_postseason(rbind(reg, game("2026_18_NE_NYJ", "REG", "2027-01-04", "13:00", "NE", "NYJ")),
                        picture = picture, season = 2026L, now = NOW)
ok("1f an unplayed regular-season game -> not complete", identical(r0b$regular_season_complete, FALSE))

# 2. in progress -------------------------------------------------------------------------
sched <- rbind(reg, wc)
r1 <- build_postseason(sched, ledger = ledger, projected = projected, picture = picture, names = names_map,
                       season = 2026L, now = NOW)
g1 <- r1$rounds[[1]]$games
by_id <- setNames(g1, vapply(g1, `[[`, "", "game_id"))
ok("2a status in_progress", identical(r1$status, "in_progress"))
ok("2b six Wild Card games, sorted by kickoff", length(g1) == 6L && identical(g1[[1]]$game_id, "2026_19_KC_DEN"))
ok("2c seeds verified", isTRUE(r1$seeds_verified))
ok("2d seeds attached (DEN 2, KC 7)", identical(by_id[["2026_19_KC_DEN"]]$home$seed, 2L) && identical(by_id[["2026_19_KC_DEN"]]$away$seed, 7L))
ok("2e team names from standings, abbreviation fallback",
   identical(by_id[["2026_19_KC_DEN"]]$home$name, "Denver Broncos") && identical(by_id[["2026_19_SF_PHI"]]$home$name, "PHI"))
ok("2f regular-season records with ties", identical(by_id[["2026_19_SF_PHI"]]$home$record, "0-0-1") && identical(by_id[["2026_19_KC_DEN"]]$home$record, "0-1"))
ok("2g states", identical(by_id[["2026_19_KC_DEN"]]$state, "final") &&
     identical(by_id[["2026_19_SF_PHI"]]$state, "in_progress") && identical(by_id[["2026_19_GB_DET"]]$state, "scheduled"))
ok("2h conference from the home team", identical(by_id[["2026_19_KC_DEN"]]$conference, "AFC") && identical(by_id[["2026_19_GB_DET"]]$conference, "NFC"))
ok("2i scheduled game shows the current projection",
   identical(by_id[["2026_19_GB_DET"]]$forecast$kind, "current") && isTRUE(all.equal(by_id[["2026_19_GB_DET"]]$forecast$home_win_probability, 0.612)))
ok("2j a game with nothing to show has no forecast", identical(by_id[["2026_19_LA_TB"]]$forecast, NA))
ok("2k kickoff is UTC ISO", identical(by_id[["2026_19_KC_DEN"]]$kickoff, "2027-01-09T21:30:00Z"))

# 3. grading ------------------------------------------------------------------------------
ok("3a correct pick graded", isTRUE(by_id[["2026_19_KC_DEN"]]$forecast_correct) && identical(by_id[["2026_19_KC_DEN"]]$forecast$kind, "pregame"))
ok("3b missed pick graded", identical(by_id[["2026_19_PIT_HOU"]]$forecast_correct, FALSE))
ok("3c final game without a genuine row: no forecast, ungraded (backtest and current rows ignored)",
   identical(by_id[["2026_19_LAC_BAL"]]$forecast, NA) && is.na(by_id[["2026_19_LAC_BAL"]]$forecast_correct))
ok("3d summary counts", identical(r1$summary$graded, 2L) && identical(r1$summary$correct, 1L) &&
     r1$summary$games_final == 3L && r1$summary$games_scheduled == 6L)
ok("3e winner recorded", identical(by_id[["2026_19_PIT_HOU"]]$winner, "PIT"))

# 4. seeds that disagree with the schedule are dropped -----------------------------------
bad <- picture; bad$afc_seeds <- seed_rows(c("BUF", "HOU", "DEN", "BAL", "LAC", "PIT", "KC"))
r2 <- build_postseason(sched, picture = bad, season = 2026L, now = NOW)
ok("4a mismatched seeds -> seeds_verified false", identical(r2$seeds_verified, FALSE))
ok("4b games still listed, seeds NA", length(r2$rounds[[1]]$games) == 6L && is.na(r2$rounds[[1]]$games[[1]]$home$seed))
r2b <- build_postseason(sched, picture = NULL, season = 2026L, now = NOW)
ok("4c no playoff picture -> no seeds", identical(r2b$seeds_verified, FALSE))

# 5. complete -----------------------------------------------------------------------------
sb <- game("2026_22_DEN_SEA", "SB", "2027-02-07", "18:30", "DEN", "SEA", 24, 20, location = "Neutral")
r3 <- build_postseason(rbind(sched, sb), picture = picture, season = 2026L, now = utc("2027-02-09 12:00:00"))
sbg <- r3$rounds[[4]]$games[[1]]
ok("5a complete once the Super Bowl is final", identical(r3$status, "complete"))
ok("5b Super Bowl: neutral site, no conference", isTRUE(sbg$neutral_site) && is.na(sbg$conference))
ok("5c Super Bowl winner is the away side", identical(sbg$winner, "DEN"))

# JSON round trip keeps nulls
js <- fromJSON(as.character(ps_to_json(r1)), simplifyVector = FALSE)
jg <- Filter(function(g) identical(g$game_id, "2026_19_LA_TB"), js$rounds[[1]]$games)[[1]]
ok("5d JSON: missing forecast is null", "forecast" %in% names(jg) && is.null(jg$forecast))

# 6. committed JSON and wiring -----------------------------------------------------------
committed <- file.path("web", "public", "data", "postseason.json")
ok("6a committed postseason.json exists", file.exists(committed))
if (file.exists(committed)) {
  cj <- fromJSON(committed, simplifyVector = FALSE)
  ok("6b schema_version and sport", identical(cj$schema_version, 1L) && identical(cj$sport, "nfl"))
  ok("6c status is a known value", cj$status %in% c("not_set", "in_progress", "complete"))
  ok("6d four rounds", length(cj$rounds) == 4L)
}
pipe <- paste(readLines("run_full_pipeline.R", warn = FALSE), collapse = "\n")
ok("6e pipeline stage registered after the forecast ledger",
   grepl('run_stage\\("export_postseason.R"', pipe) &&
     regexpr('run_stage\\("export_postseason.R"', pipe) > regexpr('run_stage\\("export_forecast_ledger.R"', pipe))
ok("6f config declares WEB_JSON_POSTSEASON", exists("WEB_JSON_POSTSEASON") && basename(WEB_JSON_POSTSEASON) == "postseason.json")
mf <- paste(readLines(file.path("tools", "write_data_manifest.R"), warn = FALSE), collapse = "\n")
ok("6g manifest description and spec", lengths(regmatches(mf, gregexpr('"postseason.json"', mf))) >= 2L)
banned <- "\\b(bet|bets|betting|wager|moneyline|parlay|sportsbook|bookmaker|vig|spread|spreads|gambling)\\b|over/under|implied_probability"
src <- paste(readLines("export_postseason.R", warn = FALSE), collapse = "\n")
ok("6h no betting vocabulary in the stage or its output",
   !grepl(banned, src, ignore.case = TRUE) && (!file.exists(committed) ||
     !grepl(banned, paste(readLines(committed, warn = FALSE), collapse = "\n"), ignore.case = TRUE)))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
