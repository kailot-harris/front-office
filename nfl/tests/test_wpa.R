# ==============================================================================
# tests/test_wpa.R
#
# Offline tests for R/wpa.R and build_wpa_dataset.R (season Win Probability
# Added, front-office#400):
#   1. play classification: admin plays, penalties (wiped out, enforced during
#      the play, declined, between downs), kicks, field goals, scrimmage
#   2. attribution rules of issue #400 on a synthetic game: passer/receiver
#      50/50, interceptions and sacks to the passer, rushes to the rusher, named
#      defenders split equally, returner / coverage tackler / kicker, penalties
#      and unnamed plays to unattributed
#   3. sum to team: players + unattributed = result - pregame, per team, also
#      when the curve ends against the official result
#   4. moment importance: a tie late matters more than a blowout or the opener
#   5. the full build (wpa_build) on the synthetic game: contract shape, parts
#      available, GSIS id mapping and its fallback
#   6. the committed wpa_games/*.json and player_wpa.json (when present):
#      players + unattributed = wp_change in every game and season row, to the
#      contract tolerance; no shared part; no betting terms
# Runs via:  Rscript tests/test_wpa.R
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))
root_dir <- if (file.exists("config.R")) getwd() else if (file.exists("../config.R")) normalizePath("..", winslash = "/") else getwd()
setwd(root_dir)
source("config.R")
source("build_wpa_dataset.R")

failures <- 0L
ok <- function(label, cond, detail = NULL) {
  pass <- isTRUE(cond)
  cat(sprintf("[%s] %s%s\n", if (pass) "PASS" else "FAIL", label, if (!is.null(detail)) paste0("  -- ", detail) else ""))
  if (!pass) failures <<- failures + 1L
}
near <- function(a, b, tol = 1e-12) isTRUE(all(abs(a - b) < tol))

# ---- 1. Classification ----------------------------------------------------------
ok("timeouts, two-minute warnings and period ends are admin plays",
   wpa_play_class("Timeout") == "admin" && wpa_play_class("Official Timeout") == "admin" &&
     wpa_play_class("Two-minute warning") == "admin" && wpa_play_class("End Period") == "admin" &&
     wpa_play_class("End of Game") == "admin")
ok("a Penalty play is a penalty", wpa_play_class("Penalty", "PENALTY on X, False Start, 5 yards, enforced at NE 20 - No Play.", TRUE) == "penalty")
ok("a play wiped out by a penalty is a penalty",
   wpa_play_class("Sack", "Q sacked (D). PENALTY on X, Defensive Holding, 5 yards, enforced at JAX 30 - No Play.", TRUE) == "penalty" &&
     wpa_play_class("Kickoff Return Touchdown", "R for 90 yards, TOUCHDOWN NULLIFIED by Penalty.", TRUE) == "penalty")
ok("a penalty enforced during the play is a penalty",
   wpa_play_class("Rush", "R right end for 1 yard (T).PENALTY on X, Unnecessary Roughness, 15 yards, enforced at NE 27.", TRUE) == "penalty")
ok("a declined penalty leaves the play to its players",
   wpa_play_class("Rush", "R right end for 4 yards (T). PENALTY on X, Offside, declined.", TRUE) == "scrimmage")
ok("a foul enforced between downs leaves the play to its players",
   wpa_play_class("Passing Touchdown", "Q pass to W, TOUCHDOWN.PENALTY on X, Taunting, 15 yards, enforced between downs.", TRUE) == "scrimmage")
ok("kickoffs, punts and returns are kicks; field goals are field goals",
   wpa_play_class("Kickoff") == "kick" && wpa_play_class("Punt") == "kick" &&
     wpa_play_class("Punt Return Touchdown") == "kick" && wpa_play_class("Blocked Punt") == "kick" &&
     wpa_play_class("Field Goal Good") == "field_goal" && wpa_play_class("Blocked Field Goal") == "field_goal")
ok("rushes, passes, sacks and interceptions are scrimmage plays",
   all(vapply(c("Rush", "Pass Reception", "Pass Incompletion", "Sack", "Pass Interception Return", "Safety"),
              wpa_play_class, "") == "scrimmage"))

# ---- Synthetic game ----------------------------------------------------------------
# Home: QB h_qb, WR h_wr, RB h_rb, K h_k, returner h_kr, tacklers h_lb1, h_lb2.
# Away: QB a_qb, WR a_wr, tacklers a_cb, a_s, kicker a_k, coverage a_gun.
pt <- function(ids, roles, sides) list(ids = ids, roles = roles, sides = sides, names = ids)
play <- function(order, type, side, parts = pt(character(0), character(0), character(0)), text = type,
                 penalty = FALSE, period = 1L, clock = 800) {
  c(list(order = as.integer(order), period = as.integer(period), clock = clock, side = side, type = type,
         text = text, penalty = penalty, athlete_ids = parts$ids), parts)
}
plays <- list(
  play(0, "Kickoff", "away", pt(c("a_k", "h_kr", "a_gun"), c("kicker", "returner", "tackler"), c("away", "home", "away"))),
  play(1, "Pass Reception", "home", pt(c("h_qb", "h_wr", "a_cb"), c("passer", "receiver", "tackler"), c("home", "home", "away"))),
  play(2, "Rush", "home", pt(c("h_rb", "a_cb", "a_s"), c("rusher", "assistedBy", "assistedBy"), c("home", "away", "away"))),
  play(3, "Pass Incompletion", "home", pt("h_qb", "passer", "home")),                                    # no target, no defender
  play(4, "Penalty", "home", pt(c("h_wr", "h_lb2"), c("penalized", "penalized"), c("home", "home")), text = "PENALTY on H, False Start - No Play.", penalty = TRUE),
  play(5, "Field Goal Good", "home", pt(c("h_k", "h_k"), c("kicker", "scorer"), c("home", "home"))),
  play(6, "Sack", "away", pt(c("a_qb", "h_lb1", "h_lb2"), c("passer", "sackedBy", "sackedBy"), c("away", "home", NA))),
  play(7, "Timeout", "away"),
  play(8, "Pass Interception Return", "away",
       pt(c("a_qb", "h_lb1", "a_wr"), c("passer", "returner", "tackler"), c("away", "home", "away")),
       text = "Q pass INTERCEPTED by L1. L1 to 20 (W)."),
  play(9, "Punt", "home", pt(c("h_k", "a_wr"), c("punter", "returner"), c("home", "away")),
       text = "K punts 40 yards, fair catch by W."),
  play(10, "End of Game", "home", period = 4L, clock = 0)
)
wp <- c(0.62, 0.66, 0.67, 0.65, 0.63, 0.70, 0.74, 0.74, 0.85, 0.84, 1)
g <- list(game_id = "401000001", game_date = "2026-10-04", season = 2026L, home = "HOM", away = "AWY",
          start = 0.6, wp = wp, plays = plays, home_end = 1)
g$player_side <- wpa_player_sides(g)
g$player_name <- wpa_player_names(g)

ok("a player's side is the side the feed gives most often (a missing side is filled)",
   identical(unname(g$player_side["h_lb2"]), "home") && identical(unname(g$player_side["a_wr"]), "away"))

imp <- rep(1, length(plays))
att <- wpa_attribute_game(g, imp)
cr <- att$credits
val <- function(id, part = NULL) sum(cr$value[cr$player_id == id & (if (is.null(part)) TRUE else cr$part == part)])
d <- diff(c(g$start, wp))

# ---- 2. Attribution rules ------------------------------------------------------------
ok("kickoff: the returner gets the receiving side's change as offence", near(val("h_kr", "offense"), d[1]))
ok("kickoff: the coverage tackler gets the kicking side's change as a defence event", near(val("a_gun", "defense_events"), -d[1]))
ok("kickoff: the kicker gets nothing", val("a_k") == 0 || near(val("a_k"), 0))
ok("completion: passer and receiver split the offence's change 50/50",
   near(sum(cr$value[cr$player_id == "h_qb" & cr$play == 2]), d[2] / 2) &&
     near(val("h_wr", "offense"), d[2] / 2))
ok("the named tackler gets the whole defending change", near(sum(cr$value[cr$player_id == "a_cb" & cr$play == 2]), -d[2]))
ok("rush: the rusher gets all of it", near(val("h_rb", "offense"), d[3]))
ok("two named defenders split the defending change equally (assumption 1)",
   near(sum(cr$value[cr$player_id == "a_cb" & cr$play == 3]), -d[3] / 2) &&
     near(sum(cr$value[cr$player_id == "a_s" & cr$play == 3]), -d[3] / 2))
ok("an incompletion with no target goes to the passer",
   near(sum(cr$value[cr$player_id == "h_qb" & cr$play == 4]), d[4]))
ok("a play with no named defender: the defending change is unattributed",
   !any(cr$play == 4 & cr$side == "away"))
ok("a penalty play credits nobody (assumption 2)", !any(cr$play == 5))
ok("field goal: the kicker gets the kicking side's change as offence", near(val("h_k", "offense"), d[6]))
ok("sack: the passer gets all of the offence's change",
   near(sum(cr$value[cr$player_id == "a_qb" & cr$play == 7]), -d[7]))
ok("sack split by two: each sacker gets half, even one whose row has no side",
   near(sum(cr$value[cr$player_id == "h_lb1" & cr$play == 7]), d[7] / 2) &&
     near(sum(cr$value[cr$player_id == "h_lb2" & cr$play == 7]), d[7] / 2))
ok("interception: the passer gets all of the offence's change; the offence's tackler gets nothing",
   near(sum(cr$value[cr$player_id == "a_qb" & cr$play == 9]), -d[9]) && !any(cr$player_id == "a_wr" & cr$play == 9))
ok("interception: the interceptor (returner) gets the defending change",
   near(sum(cr$value[cr$player_id == "h_lb1" & cr$play == 9]), d[9]))
ok("punt with a fair catch: the returner gets the receiving side; no coverage tackle -> unattributed",
   near(sum(cr$value[cr$player_id == "a_wr" & cr$play == 10]), -d[10]) && !any(cr$play == 10 & cr$side == "home"))
ok("special-teams credit is offence for kicker and returner, defence events for coverage (assumption 3)",
   all(cr$part[cr$player_id %in% c("h_kr", "h_k")] == "offense") && all(cr$part[cr$player_id == "a_gun"] == "defense_events"))
ok("no shared on-field part is ever credited", !any(cr$part == "defense_shared"))
ok("the timeout and the end of game credit nobody", !any(cr$play %in% c(8L, 11L)))

# ---- 3. Sum to team -------------------------------------------------------------------
team_sum <- function(a, side) sum(a$credits$value[a$credits$side == side]) + a$unattributed[[side]]
ok("home players + unattributed = result - pregame", near(team_sum(att, "home"), 1 - 0.6))
ok("away players + unattributed = -(result - pregame)", near(team_sum(att, "away"), -(1 - 0.6)))
g2 <- g; g2$wp[length(g2$wp)] <- 0.97
att2 <- wpa_attribute_game(g2, imp)
ok("a curve that ends off the official result still sums to the result",
   near(team_sum(att2, "home"), 1 - 0.6) && near(team_sum(att2, "away"), -(1 - 0.6)))
ok("neutral values divide by importance (1 here) and so equal the regular values", near(sum(cr$neutral), sum(cr$value)))
att3 <- wpa_attribute_game(g, rep(2, length(plays)))
ok("neutral values halve at importance 2", near(sum(att3$credits$neutral), sum(att3$credits$value) / 2))

# ---- 4. Importance ------------------------------------------------------------------------
dt <- 20 / LIVE_WP_GAME_SEC
close_late <- wpa_expected_abs_change(0.5, 60 / LIVE_WP_GAME_SEC, dt)
blowout <- wpa_expected_abs_change(0.995, 60 / LIVE_WP_GAME_SEC, dt)
early <- wpa_expected_abs_change(0.5, 1, dt)
ok("a tie with a minute left matters more than the opening kickoff", close_late > 5 * early)
ok("a blowout late matters far less than a tie late", blowout < close_late / 10)
ok("expected change is 0 at a settled state", wpa_expected_abs_change(1, 0.5, dt) == 0)
ok("remaining fraction: kickoff 1, start of Q4 1/4, overtime by its own clock",
   near(wpa_remaining_fraction(1, LIVE_WP_PERIOD_SEC), 1) &&
     near(wpa_remaining_fraction(4, LIVE_WP_PERIOD_SEC), 1 / LIVE_WP_REG_PERIODS) &&
     near(wpa_remaining_fraction(5, LIVE_WP_OT_PERIOD_SEC), LIVE_WP_OT_PERIOD_SEC / LIVE_WP_GAME_SEC))

# ---- 5. Full build on the synthetic game ----------------------------------------------------
players_tbl <- data.frame(gsis_id = c("00-0000001", "00-0000002", "00-0000003"),
                          espn_id = c("h_qb", "h_wr", "dup"), display_name = c("Home QB", "Home WR", "X"),
                          position = c("QB", "WR", "TE"), stringsAsFactors = FALSE)
cw <- data.frame(gsis_id = c("00-0000004", "00-0000009"), espn_id = c("h_rb", "h_qb"), name = c("Home RB", "Other"),
                 position = c("RB", "QB"), stringsAsFactors = FALSE)
people <- wpa_people_map(names(g$player_side), players_tbl, cw)
ok("ids: the players table first, the crosswalk only for ids it lacks",
   identical(people[["h_qb"]]$player_id, "00-0000001") && identical(people[["h_rb"]]$player_id, "00-0000004"))
res <- wpa_build(list(g), people, "2026-12-10T12:00:00Z")
gp <- res$games[[g$game_id]]
ok("game payload: sport nfl, defense_shared not available",
   gp$sport == "nfl" && isFALSE(gp$parts_available$defense_shared) && isTRUE(gp$parts_available$defense_events))
ok("game payload: every row has a null shared part",
   all(vapply(gp$players, function(p) is.null(p$wpa_defense_shared) && is.null(p$wpa_neutral_defense_shared), logical(1))))
ok("game payload: mapped players carry the GSIS id, others keep the feed id with position '-'",
   any(vapply(gp$players, function(p) p$player_id == "00-0000001" && p$position == "QB", logical(1))) &&
     any(vapply(gp$players, function(p) p$player_id == "a_cb" && p$position == "-", logical(1))))
ok("game payload: wp_change per side", gp$teams[[1]]$wp_change == round(0.4, 4) && gp$teams[[2]]$wp_change == -round(0.4, 4))
ok("game payload: biggest swing is the last play", gp$biggest_swing$order == 10L && gp$biggest_swing$team == "HOM")
s <- res$season
ok("season payload: season label, sample unit plays, 17-game season",
   s$season == "2026" && s$reliability$sample_unit == "plays" && s$season_games == NFL_SEASON_GAMES)
ok("season payload: percentile and z-score stay null (pending #344)",
   all(vapply(s$players, function(p) is.null(p$wpa_total_percentile_league) && is.null(p$wpa_total_z_league), logical(1))))
row_sum <- function(team) sum(vapply(Filter(function(p) p$team == team, s$players), `[[`, numeric(1), "wpa_total"))
tm <- function(team) Filter(function(t) t$team == team, s$teams)[[1]]
ok("season payload: players + unattributed = wp_change per team",
   abs(row_sum("HOM") + tm("HOM")$unattributed - tm("HOM")$wp_change) < 1e-3 &&
     abs(row_sum("AWY") + tm("AWY")$unattributed - tm("AWY")$wp_change) < 1e-3)

# ---- 6. Committed files ---------------------------------------------------------------------
gdir <- file.path("web", "public", "data", "wpa_games")
files <- list.files(gdir, pattern = "\\.json$", full.names = TRUE)
if (!length(files)) {
  cat("[SKIP] no committed wpa_games/*.json\n")
} else {
  bad <- character(0); shared <- 0L
  for (f in files) {
    x <- jsonlite::fromJSON(f, simplifyVector = FALSE)
    for (t in x$teams) {
      rows <- Filter(function(p) p$team == t$team, x$players)
      sm <- sum(vapply(rows, function(p) as.numeric(p$wpa_total), numeric(1))) + t$unattributed
      if (abs(sm - t$wp_change) > (length(rows) + 2) * 0.00005 + 1e-9) bad <- c(bad, paste(basename(f), t$team))
    }
    shared <- shared + sum(vapply(x$players, function(p) !is.null(p$wpa_defense_shared), logical(1)))
  }
  ok(sprintf("players + unattributed = wp_change in every published game (%d files)", length(files)), length(bad) == 0L,
     if (length(bad)) paste(utils::head(bad, 5), collapse = "; "))
  ok("no published game row has a shared part", shared == 0L)
}
sp <- file.path("web", "public", "data", "player_wpa.json")
if (!file.exists(sp)) {
  cat("[SKIP] no committed player_wpa.json\n")
} else {
  x <- jsonlite::fromJSON(sp, simplifyVector = FALSE)
  bad <- character(0)
  for (t in x$teams) {
    rows <- Filter(function(p) p$team == t$team, x$players)
    sm <- sum(vapply(rows, function(p) as.numeric(p$wpa_total), numeric(1))) + t$unattributed
    if (abs(sm - t$wp_change) > (length(rows) + 2) * 0.00005 + 1e-9) bad <- c(bad, t$team)
  }
  ok("season file: players + unattributed = wp_change for every team", length(bad) == 0L, paste(bad, collapse = ", "))
  ok("season file: sport nfl, sample unit plays, no shared part",
     x$sport == "nfl" && x$reliability$sample_unit == "plays" && isFALSE(x$parts_available$defense_shared))
  txt <- tolower(paste(readLines(sp, warn = FALSE), collapse = " "))
  ok("season file carries no betting terms",
     !grepl("sportsbook|moneyline|parlay|wager|betting|gambling|bookmaker|vigorish|point_spread|over_under", txt))
}

cat(sprintf("\n%d failure(s)\n", failures))
quit(status = if (failures) 1L else 0L)
