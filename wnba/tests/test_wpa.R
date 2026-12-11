# ==============================================================================
# tests/test_wpa.R
#
# Unit tests for R/wpa.R (WNBA season Win Probability Added, front-office#402;
# ported from NBA_analytics tests/test_wpa.R, front-office#343):
#   - play classification and possession tracking
#   - lineup rebuild from substitutions (box starters fill period 1)
#   - possessions on the floor (the reliability sample unit)
#   - the roster from ESPN player box-score rows
#   - attribution: every play's change is credited in full to both teams, so
#     players + unattributed sum to the team's change in a synthetic game, and
#     the parts follow the named / on-floor rules
#   - moment importance: larger in a close late game than in a blowout
#   - split-half curve and minimums, display tiers
#   - the committed wpa_games/*.json files: players + unattributed = wp_change
#     in every game, to the contract tolerance
# Usage: Rscript tests/test_wpa.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

source(file.path(REPO_ROOT, "R", "live_wp.R"), local = TRUE)
source(file.path(REPO_ROOT, "R", "wpa.R"), local = TRUE)

failures <- 0L
checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

play <- function(order, type, side, ids = character(0), sides = character(0), period = 1L, clock = 700,
                 scoring = FALSE, shooting = FALSE, text = type) {
  list(order = as.integer(order), period = as.integer(period), clock = clock, side = side, type = type, text = text,
       scoring = scoring, shooting = shooting, ids = ids, sides = sides, names = rep("", length(ids)))
}

H <- paste0("h", 1:6); A <- paste0("a", 1:6)
roster <- list()
for (i in 1:6) {
  roster[[H[i]]] <- list(side = "home", name = H[i], position = "G", starter = i <= 5)
  roster[[A[i]]] <- list(side = "away", name = A[i], position = "F", starter = i <= 5)
}
plays <- list(
  play(0, "Jump Shot", "home", c("h1", "h2"), c("home", "home"), scoring = TRUE, shooting = TRUE),   # made, assisted
  play(1, "Jump Shot", "away", c("a1", "h3"), c("away", "home"), shooting = TRUE),                     # blocked
  play(2, "Defensive Rebound", "home", "h4", "home"),
  play(3, "Full Timeout", "away"),
  play(4, "Substitution", "home", c("h6", "h5"), c("home", "home")),
  play(5, "Bad Pass\nTurnover", "home", c("h6", "a2"), c("home", "away")),                              # steal
  play(6, "Shot Clock Turnover", "away"),                                                               # no names
  play(7, "Shooting Foul", "home", "h1", "home"),
  play(8, "End Game", NA_character_, period = 4L, clock = 0)
)
g <- list(game_id = "1", game_date = "2026-07-20", season = 2026L, home = "HOM", away = "AWY",
          home_score = 2, away_score = 0, start = 0.55,
          wp = c(0.60, 0.62, 0.65, 0.65, 0.65, 0.58, 0.66, 0.65, 1), plays = plays, roster = roster, home_end = 1)

# ---- classification -------------------------------------------------------------
ok("defensive rebound and shooting foul are defensive acts",
   wpa_play_class("Defensive Rebound") == "defence_act" && wpa_play_class("Shooting Foul") == "defence_act")
ok("timeouts and substitutions are admin plays",
   wpa_play_class("Full Timeout") == "admin" && wpa_play_class("Substitution") == "admin")
ok("the WNBA feed's other admin spellings are admin plays",
   all(vapply(c("Reset Timeout", "No Timeout", "Ref-Initiated Review (Stands)", "Coach's Challenge (Overturned)", "ejection"),
              wpa_play_class, character(1)) == "admin"))
ok("a jump-ball violation is a turnover, not a jump ball",
   wpa_next_possession(play(0, "Jumpball Violation Turnover", "home", c("h1", "a1", "h2"), c("home", "away", "home")), "home") == "away")
ok("a made shot hands the ball over", wpa_next_possession(plays[[1]], "home") == "away")
ok("a defensive rebound gives the ball to the rebounder's team", wpa_next_possession(plays[[3]], "away") == "home")

# ---- lineups ---------------------------------------------------------------------
lu <- wpa_lineups(g)
ok("home lineup before the substitution is the five box starters", setequal(lu$home[[1]], H[1:5]))
ok("home lineup after the substitution has h6 for h5", setequal(lu$home[[6]], c(H[1:4], "h6")))
ok("away lineup is known on every play", all(vapply(lu$away, length, integer(1)) == 5L))

# ---- attribution -------------------------------------------------------------------
imp <- rep(1, length(plays))
att <- wpa_attribute_game(g, imp, event_weight = 0.5)
cr <- att$credits
team_sum <- function(side) sum(cr$value[cr$side == side]) + att$unattributed[[side]]
ok("home players + unattributed = home change (result - pregame)", abs(team_sum("home") - (1 - 0.55)) < 1e-12)
ok("away players + unattributed = away change", abs(team_sum("away") + (1 - 0.55)) < 1e-12)
g1 <- g; g1$plays <- g$plays[1]; g1$wp <- g$wp[1]; g1$home_end <- g$wp[1]
cr1 <- wpa_attribute_game(g1, 1, event_weight = 0.5)$credits
ok("shooter and assister share the made shot equally",
   abs(sum(cr1$value[cr1$player_id == "h1" & cr1$part == "offense"]) - 0.025) < 1e-12 &&
     abs(sum(cr1$value[cr1$player_id == "h2" & cr1$part == "offense"]) - 0.025) < 1e-12)
ok("the blocker gets half of home's change as a named defence event",
   abs(sum(cr$value[cr$player_id == "h3" & cr$part == "defense_events"]) - 0.5 * 0.02) < 1e-12)
ok("the other half of the block play is shared by the five home defenders",
   sum(cr$part == "defense_shared" & abs(cr$value - 0.5 * 0.02 / 5) < 1e-12) == 5L)
ok("a shot-clock turnover with no names is shared by the five on offence",
   sum(cr$side == "away" & cr$part == "offense" & abs(cr$value - (-0.08 / 5)) < 1e-12) == 5L)
ok("neutral values divide by importance (1 here) and so equal the regular values",
   abs(sum(cr$neutral) - sum(cr$value)) < 1e-12)
pl <- wpa_game_players(g, att)
ok("every credited player gets a row", all(c(H, A[1:5]) %in% pl$player_id))
gp <- wpa_game_payload(g, pl, att, imp, 0.01, "2026-12-09T00:00:00Z", "2026")
ok("game payload is labelled wnba", gp$sport == "wnba" && gp$season == "2026")
ok("game payload: wp_change and unattributed per side",
   gp$teams[[1]]$wp_change == round(1 - 0.55, 4) && gp$teams[[2]]$wp_change == -round(1 - 0.55, 4))
ok("biggest swing is the last play (0.65 -> 1)", gp$biggest_swing$order == 8L && gp$biggest_swing$team == "HOM")

# Possessions: the opening play sets who has the ball (no end counted); the ball
# then changes team at play 2 (defensive rebound), play 5 (steal) and play 6
# (shot clock): three possession ends, each counted for the ten on the floor.
fl <- att$on_floor
ok("possessions on the floor: a starter on the floor throughout has three",
   fl$possessions[fl$player_id == "h1"] == 3L && fl$possessions[fl$player_id == "a1"] == 3L)
ok("possessions on the floor: h5 left at the substitution (one), h6 came in (two)",
   fl$possessions[fl$player_id == "h5"] == 1L && fl$possessions[fl$player_id == "h6"] == 2L)

# Roster from box-score rows (wehoop columns).
box <- data.frame(game_id = c(7L, 7L, 8L), athlete_id = c(11L, 12L, 13L),
                  athlete_display_name = c("A One", "B Two", "C Three"), home_away = c("home", "away", "home"),
                  athlete_position_abbreviation = c("G", NA, "C"), starter = c(TRUE, FALSE, TRUE))
ro <- wpa_game_roster(box, "7")
ok("roster: one entry per box row of the game, keyed by athlete id",
   setequal(names(ro), c("11", "12")) && ro[["11"]]$side == "home" && isTRUE(ro[["11"]]$starter) &&
     ro[["12"]]$position == "" && !isTRUE(ro[["12"]]$starter))

# Residual: a curve that ends against the official result goes to unattributed.
g2 <- g; g2$wp[length(g2$wp)] <- 0
att2 <- wpa_attribute_game(g2, imp, event_weight = 0.5)
ok("a curve that ends against the official result still sums to the result",
   abs(sum(att2$credits$value[att2$credits$side == "home"]) + att2$unattributed[["home"]] - (1 - 0.55)) < 1e-12)

# ---- importance --------------------------------------------------------------------
dt <- 6 / 2400
close_late <- wpa_expected_abs_change(0.5, 30 / 2400, dt)
blowout <- wpa_expected_abs_change(0.999, 30 / 2400, dt)
early <- wpa_expected_abs_change(0.5, 1, dt)
ok("a tie with 30 seconds left matters more than the opening tip", close_late > 5 * early)
ok("a blowout late matters far less than a tie late", blowout < close_late / 10)
ok("expected change is 0 at a settled state", wpa_expected_abs_change(1, 0.5, dt) == 0)
ok("remaining fraction uses the 40-minute clock",
   wpa_remaining_fraction(1L, 600) == 1 && wpa_remaining_fraction(4L, 0) == 0 &&
     abs(wpa_remaining_fraction(5L, 300) - 300 / 2400) < 1e-12)

# ---- reliability ---------------------------------------------------------------------
# Deterministic synthetic players: a wide talent spread plus small game-to-game wobble.
keys <- paste0("p", 1:60)
talent <- seq(-2, 2, length.out = 60)
pg <- do.call(rbind, lapply(seq_along(keys), function(i) data.frame(
  key = keys[i], game_date = sprintf("2026-07-%02d", 1:20), game_id = as.character(1:20),
  units = 50, value = 50 * (talent[i] + 0.3 * sin(i * 7 + (1:20) * 3)) )))
cv <- wpa_split_half_curve(pg, c(50, 100, 200, 400), min_players = 30L)
ok("split-half r is high for a stat with a real talent spread", all(cv$r[!is.na(cv$r)] > 0.7))
ok("the minimum is the first grid size reaching the bar", identical(wpa_minimum(cv, 0.7), 50))
ok("no minimum when the bar is never reached", is.null(wpa_minimum(cv, 1.01)))
ok("tiers follow the minimums",
   wpa_tier(2500, list(ranked = NULL, early_read = 2000)) == "early_read" &&
     wpa_tier(10, list(ranked = NULL, early_read = 2000)) == "hidden" &&
     wpa_tier(10, list(ranked = 5, early_read = 2)) == "ranked")

# ---- committed files: sum to team in every game ------------------------------------------
gdir <- file.path(REPO_ROOT, "web", "public", "data", "wpa_games")
files <- list.files(gdir, pattern = "\\.json$", full.names = TRUE)
bad <- character(0)
for (f in files) {
  x <- jsonlite::fromJSON(f, simplifyVector = FALSE)
  for (t in x$teams) {
    rows <- Filter(function(p) p$team == t$team, x$players)
    s <- sum(vapply(rows, function(p) as.numeric(p$wpa_total), numeric(1))) + t$unattributed
    if (abs(s - t$wp_change) > (length(rows) + 2) * 0.00005 + 1e-9) bad <- c(bad, paste(basename(f), t$team))
  }
}
ok(sprintf("players + unattributed = wp_change in every published game (%d files)", length(files)),
   length(files) > 0L && length(bad) == 0L)
if (length(bad)) cat("    off:", head(bad, 10), "\n")

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0L) quit(status = 1L)
