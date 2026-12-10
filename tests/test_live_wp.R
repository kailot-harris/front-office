# ==============================================================================
# tests/test_live_wp.R - WNBA in-game win probability (front-office#401)
#
# Offline: base R + jsonlite, no cache/ reads, no network.
#   1. R/live_wp.R reproduces every WNBA case of the shared parity fixture
#      (tests/fixtures/live/wp_parity_cases.json, a copy of front-office
#      shared-ui/live/wp/_fixtures/parity.json's `wnba` block) to 1e-12, and a
#      missing input gives NA (no figure).
#   2. R/live_possession.R reads the shared possession cases as NBA does.
#   3. build_live_wp_curves.R: a small synthetic game gives the archive shape,
#      starts at the published pre-game probability, ends settled, and a game
#      without a pre-game projection stores null homeWp on every play.
#
# Usage: Rscript tests/test_live_wp.R
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE) else base
})
setwd(REPO_ROOT)
Sys.setenv(WNBA_SKIP_STAGE_AUTORUN = "1")
source("build_live_wp_curves.R")   # sources config.R, R/live_wp.R, R/live_possession.R

failures <- 0L
checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  [PASS] %s\n", label)) else {
    failures <<- failures + 1L
    cat(sprintf("  [FAIL] %s\n", label))
  }
}
close_to <- function(a, b, tol = 1e-12) is.numeric(a) && is.numeric(b) && length(a) == 1L && abs(a - b) <= tol

# ---- 1. Parity with the shared module ------------------------------------------

fx <- jsonlite::fromJSON("tests/fixtures/live/wp_parity_cases.json", simplifyVector = FALSE)
ok("fixture sigma is config.R WNBA_MARGIN_SIGMA", identical(as.numeric(fx$sigma), WNBA_MARGIN_SIGMA))
ok("clock: 40-minute regulation, 10-minute quarters, 5-minute OT",
   LIVE_REGULATION_SEC == 2400 && LIVE_REGULATION_PERIOD_SEC == 600 && LIVE_OT_PERIOD_SEC == 300)

n_states <- 0L
for (c in fx$cases) {
  a <- c$args
  exp <- c$expected
  if (c$fn == "liveHomeWp") {
    s <- a[[1]]
    got <- live_home_wp(s$state, s$lead, s$period, s$clockSec, s$margin, s$sigma,
                        possession_points = if ("possessionPoints" %in% names(s)) s$possessionPoints else 0)
    if (is.null(exp)) ok(sprintf("%s: missing %s gives no figure", c$id, c$missing), is.na(got))
    else { ok(sprintf("%s: R %.15f vs shared %.15f", c$id, got, exp), close_to(got, exp)); n_states <- n_states + 1L }
  } else if (c$fn == "pregameMargin") {
    g <- a[[1]]
    got <- live_pregame_margin(g$predicted_margin, g$predicted_home_win_prob, a[[2]])
    if (is.null(exp)) ok(sprintf("%s: missing %s gives no margin", c$id, c$missing), is.null(got))
    else ok(sprintf("%s: %s", c$id, exp$source), !is.null(got) && close_to(got$margin, exp$margin) && identical(got$source, exp$source))
  } else if (c$fn == "normCdf" && !is.null(exp)) {
    ok(sprintf("%s", c$id), close_to(live_norm_cdf(a[[1]]), exp))
  } else if (c$fn == "secondsRemaining") {
    ok(sprintf("%s", c$id), close_to(live_seconds_remaining(a[[1]], a[[2]]), exp))
  } else if (c$fn == "remainingFraction") {
    ok(sprintf("%s", c$id), close_to(live_remaining_fraction(a[[1]], a[[2]]), exp))
  }
}
ok(sprintf("at least 30 in-game states checked (%d)", n_states), n_states >= 30L)
ok("vectorised form equals the scalar form",
   close_to(live_home_wp_in(3, 2, 125, 2.5, 14, 0.5055),
            live_home_wp("in", 3, 2, 125, 2.5, 14, possession_points = 0.5055)))

# ---- 2. Possession reading (shared cases) ----------------------------------------

pc <- jsonlite::fromJSON("tests/fixtures/live/possession_cases.json", simplifyVector = FALSE)
for (c in pc$cases) {
  pl <- c$plays
  got <- possession_states(vapply(pl, function(p) p$type, ""),
                           vapply(pl, function(p) if (is.null(p$side)) NA_character_ else p$side, ""),
                           vapply(pl, function(p) isTRUE(p$shooting), TRUE),
                           vapply(pl, function(p) isTRUE(p$scoring), TRUE))
  ok(sprintf("possession: %s", c$name), identical(got, unlist(c$expect)))
}

# ---- 3. Curve builder on a synthetic game ----------------------------------------

game <- data.frame(
  game_id = "900000401", season = 2026L, game_date = "2026-06-01",
  home_team_id = "16", away_team_id = "18",
  home_team_abbrev = "WSH", away_team_abbrev = "DAL",
  home_team_name = "Washington", home_team_mascot = "Mystics",
  away_team_name = "Dallas", away_team_mascot = "Wings",
  type_text = c("Jumpball", "Layup Shot", "Defensive Rebound", "Jump Shot", "End Period",
                "Jump Shot", "Free Throw - 1 of 1", "End Period", "End Game"),
  text = c("A vs. B", "X makes layup", "Y defensive rebound", "Y makes jumper", "End of 4th",
           "Z makes jumper", "Z makes free throw", "End of OT", "End of Game"),
  period_number = c(1L, 1L, 1L, 2L, 4L, 5L, 5L, 5L, 5L),
  clock_display_value = c("10:00", "9:40", "9:30", "0:7.9", "0:0.0", "2:10", "2:10", "0:0.0", "0:0.0"),
  home_score = c(0, 0, 0, 2, 70, 72, 73, 73, 73),
  away_score = c(0, 2, 2, 2, 70, 70, 70, 70, 70),
  team_id = c("16", "18", "16", "16", NA, "16", "16", NA, NA),
  shooting_play = c(FALSE, TRUE, FALSE, TRUE, FALSE, TRUE, TRUE, FALSE, FALSE),
  scoring_play = c(FALSE, TRUE, FALSE, TRUE, FALSE, TRUE, TRUE, FALSE, FALSE),
  score_value = c(0L, 2L, 0L, 2L, 0L, 2L, 1L, 0L, 0L),
  points_attempted = c(NA, 2L, NA, 2L, NA, 2L, 1L, NA, NA),
  athlete_id_1 = c("1", "2", "3", "3", NA, "4", "4", NA, NA),
  athlete_id_2 = c("2", NA, NA, NA, NA, NA, NA, NA, NA),
  athlete_id_3 = NA_character_,
  athlete_name_1 = c("A", "X", "Y", "Y", NA, "Z", "Z", NA, NA),
  athlete_name_2 = c("B", NA, NA, NA, NA, NA, NA, NA, NA),
  athlete_name_3 = NA_character_,
  wallclock = c("2026-06-01T23:10:00Z", rep(NA, 8)),
  stringsAsFactors = FALSE
)
pre <- list(predicted_margin = 3.1, predicted_home_win_prob = 0.5878, home_team = "WSH", away_team = "DAL")
arch <- build_game_curve(game, pre, generated_at = "2026-12-10T00:00:00.000Z")
js <- jsonlite::fromJSON(as.character(curve_json(arch)), simplifyVector = FALSE)
ok("archive header fields (NBA flow shape, sport wnba)",
   identical(names(js), c("schemaVersion", "sport", "gameId", "season", "date", "generatedAt", "status",
                          "home", "away", "periods", "wpInputs", "plays")) && js$sport == "wnba" && js$periods == 5L)
ok("play fields (NBA flow shape, wnba block)",
   identical(names(js$plays[[2]]), c("order", "period", "clockSec", "wallclock", "homeScore", "awayScore", "side",
                                     "type", "text", "scoring", "athleteIds", "homeWp", "wnba")) &&
     identical(names(js$plays[[2]]$wnba), c("points", "shooting", "pointsAttempted", "athleteNames", "athleteSides")))
ok("orders run 0..n-1", identical(vapply(js$plays, function(p) p$order, 1L), 0:8))
ok("wpInputs record the margin and sigma", close_to(js$wpInputs$margin, 3.1) && js$wpInputs$sigma == WNBA_MARGIN_SIGMA)
tip <- live_home_wp("pre", 0, 0, 600, 3.1, WNBA_MARGIN_SIGMA)
ok(sprintf("first play (tip, home ball) starts near the published pre-game %.4f", pre$predicted_home_win_prob),
   abs(tip - pre$predicted_home_win_prob) <= LIVE_TIPOFF_GATE && js$plays[[1]]$homeWp > tip)
ok("homeWp after a play equals the shared formula",
   close_to(js$plays[[2]]$homeWp, live_home_wp("in", -2, 1, 580, 3.1, WNBA_MARGIN_SIGMA,
                                                possession_points = WNBA_LIVE_POINTS_PER_POSSESSION / 2), 1e-9))
ok("end of regulation tied is a coin flip", js$plays[[5]]$homeWp == 0.5)
ok("End Game is settled", js$plays[[9]]$homeWp == 1 && js$home$score == 73L && js$away$score == 70L)
ok("athlete sides from the plays they lead", identical(js$plays[[1]]$wnba$athleteSides, list("home", "away")))
ok("wallclock as ISO-8601 UTC, null when absent",
   identical(js$plays[[1]]$wallclock, "2026-06-01T23:10:00.000Z") && is.null(js$plays[[2]]$wallclock))

none <- build_game_curve(game, NULL, generated_at = "2026-12-10T00:00:00.000Z")
ok("no pre-game projection: null wpInputs and null homeWp on every play",
   is.null(none$wpInputs$margin) && is.null(none$wpInputs$sigma) && all(vapply(none$plays, function(p) is.null(p$homeWp), TRUE)))
ok("a feed that does not end in End Game is not archived", is.null(build_game_curve(game[1:8, ], pre)))
allstar <- game; allstar$home_team_abbrev <- "COOP"; allstar$away_team_abbrev <- "SPO"
ok("an exhibition between non-league teams is not archived", is.null(build_game_curve(allstar, pre)))

lp <- live_params_payload(2026)
ok("live_params: sigma, home edge and possession inputs from config.R",
   lp$win_probability$margin_sigma == WNBA_MARGIN_SIGMA && lp$win_probability$home_court_points == WNBA_HCA &&
     lp$win_probability$points_per_possession == WNBA_LIVE_POINTS_PER_POSSESSION &&
     lp$win_probability$regulation_minutes == 40)

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0L) quit(status = 1L)
