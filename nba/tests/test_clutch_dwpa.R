# ==============================================================================
# tests/test_clutch_dwpa.R
#
# Unit tests for R/clutch_dwpa.R:
#   - Season-scaled defensive floor max(5, round(0.15 * median_team_games))
#   - Zero-sum symmetry of wp_home_parametric()
#   - Normal-Normal Empirical Bayes shrinkage and clustered 95% CI bounds
#   - Three-lens compute_clutch_defensive_wpa() on synthetic PBP + stints
#   - Win probability swings use the signed pre-play margin
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
})

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") {
    normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  } else {
    normalizePath(base, winslash = "/", mustWork = FALSE)
  }
})

old_skip <- Sys.getenv("NBA_SKIP_STAGE_AUTORUN", unset = NA_character_)
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
on.exit({
  if (is.na(old_skip)) Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN")
  else Sys.setenv(NBA_SKIP_STAGE_AUTORUN = old_skip)
}, add = TRUE)

source(file.path(REPO_ROOT, "build_clutch_dataset.R"), local = TRUE)

failures <- 0L
checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) {
    cat(sprintf("  PASS  %s\n", label))
  } else {
    failures <<- failures + 1L
    cat(sprintf("  FAIL  %s\n", label))
  }
}

# 1. Season-scaled floor
box_20 <- tibble(
  team_id = rep(c("1", "2"), each = 20),
  game_id = c(paste0("G", 1:20), paste0("G", 1:20))
)
t20 <- compute_min_clutch_def_games(box_20)
ok("20 median team games keeps floor at 5", t20$min_def_games == 5L && t20$median_team_games == 20L)

box_80 <- tibble(
  team_id = rep(c("1", "2"), each = 80),
  game_id = c(paste0("G", 1:80), paste0("G", 1:80))
)
t80 <- compute_min_clutch_def_games(box_80)
ok("80 median team games scales floor to 12", t80$min_def_games == 12L && t80$median_team_games == 80L)

# 2. WP symmetry and home-court term
wp_tie_neutral <- wp_home_parametric(0, 120, NA)
wp_tie_home_0 <- wp_home_parametric(0, 120, TRUE, hca_pts = 0)
wp_tie_away_0 <- wp_home_parametric(0, 120, FALSE, hca_pts = 0)
ok("Neutral tied WP includes positive HCA edge (> 0.5)", wp_tie_neutral > 0.5)
ok("WP model is symmetric around 0.5 when hca_pts = 0", abs((wp_tie_home_0 + wp_tie_away_0) - 1.0) < 1e-9)
ok("Possession increases WP when tied", wp_tie_home_0 > 0.5 && wp_tie_away_0 < 0.5)

# 3. EB CI bounds
ci_low_n <- summarize_eb_ci(c(1, 2, 3, 4), min_games = 5L)
ok("Below min_games returns NA_real_ fields", is.na(ci_low_n$est) && is.na(ci_low_n$se))

ci_ok <- summarize_eb_ci(c(2, 4, 6, 4, 4), min_games = 5L)
ok("EB mean shrinks toward 0 with k=8 prior: 20/(5+8)", abs(ci_ok$est - round(20 / 13, 2)) < 1e-9)
ok("95% CI brackets EB estimate", ci_ok$ciLow <= ci_ok$est && ci_ok$est <= ci_ok$ciHigh)

# 4. Synthetic 5-game clutch defensive WPA
pbp_syn <- dplyr::bind_rows(lapply(1:5, function(g) {
  gid <- paste0("G", g)
  tibble(
    game_id = gid,
    period_number = 4L,
    clock_minutes = c("1", "1"),
    clock_seconds = c("00", "55"),
    end_game_seconds_remaining = c(60, 55),
    end_quarter_seconds_remaining = c(60, 55),
    game_play_number = c(1L, 2L),
    sequence_number = c(1L, 2L),
    home_score = c(100, 100),
    away_score = c(100, 100),
    team_id = c("2", "1"),
    home_team_id = "1",
    away_team_id = "2",
    shooting_play = c(TRUE, FALSE),
    scoring_play = c(FALSE, FALSE),
    type_text = c("Jump Shot", "Defensive Rebound"),
    text = c("Away misses jumper", "Home defensive rebound"),
    athlete_id_1 = c("201", "101"),
    athlete_id_2 = c(NA_character_, NA_character_)
  )
}))
stints_syn <- dplyr::bind_rows(lapply(1:5, function(g) {
  tibble(
    game_id = paste0("G", g),
    player_id = c("101", "102", "103", "104", "105"),
    is_home = TRUE,
    first_play = 1L,
    last_play = 2L
  )
}))
box_syn <- tibble(team_id = "1", game_id = paste0("G", 1:5))

res <- compute_clutch_defensive_wpa(pbp_syn, box_syn, stints_df = stints_syn)
p101 <- res$by_player[["101"]]
ok("Player 101 qualifies defensively at 5 clutch games", isTRUE(p101$qualifiedDef) && p101$clutchGames == 5L)
ok("All three lenses populate positive dWP for DREB defender", p101$cDwpaEvent$est > 0 && p101$cDwpaOnCourt$est > 0 && p101$cDwpaHybrid$est > 0)
ok("Event defender 101 has higher Hybrid than teammate 102", p101$cDwpaHybrid$est > res$by_player[["102"]]$cDwpaHybrid$est)

# 5. The pre-play margin keeps its sign: the same play is worth about the same whether
# the home team trails or leads. `margin` on the play table is absolute (it is the
# within-5-points filter), so feeding it to the model turned a trailing home team's
# pre-play score into a lead and made ordinary plays worth 60 to 90 points.
def_rebound <- function(home_margin, offence = "2") {
  tibble(
    game_id = "G", period_number = 4L,
    clock_minutes = c("2", "1"), clock_seconds = c("00", "55"),
    end_game_seconds_remaining = c(120, 115), end_quarter_seconds_remaining = c(120, 115),
    game_play_number = 1:2, sequence_number = 1:2,
    home_score = 100 + home_margin, away_score = 100,
    team_id = c(offence, setdiff(c("1", "2"), offence)), home_team_id = "1", away_team_id = "2",
    shooting_play = c(TRUE, FALSE), scoring_play = FALSE,
    type_text = c("Jump Shot", "Defensive Rebound"), text = c("Misses jumper", "Defensive rebound"),
    athlete_id_1 = c("201", "101"), athlete_id_2 = NA_character_
  )
}
swing <- function(home_margin, offence = "2") compute_clutch_pbp_dwp(def_rebound(home_margin, offence))$dwp_def_pp[2]
for (m in c(-5, -3, -1, 0, 1, 3, 5)) {
  state <- if (m < 0) "trailing" else if (m > 0) "leading" else "tied"
  for (offence in c("2", "1")) {
    v <- swing(m, offence)
    ok(sprintf("Defensive rebound, home %s (%+d), %s defending: small gain (%.1f)", state, m,
               if (offence == "2") "home" else "away", v), v > 0 && v < 20)
  }
}
ok("Home down 3 and home up 3 give a home rebound similar value", abs(swing(-3) - swing(3)) < 1)

# A play where nothing changes: same score, same possession, one second off the clock.
no_change <- function(home_margin) {
  p <- def_rebound(home_margin)
  p$team_id <- "2"
  p$type_text[2] <- "Offensive Rebound"
  p$text[2] <- "Offensive rebound"
  p$clock_minutes <- "1"
  p$clock_seconds <- c("59", "58")
  p$end_game_seconds_remaining <- p$end_quarter_seconds_remaining <- c(119, 118)
  compute_clutch_pbp_dwp(p)$dwp_def_pp[2]
}
for (m in c(-3, 0, 3)) ok(sprintf("Nothing changes at home %+d: win chance barely moves", m), abs(no_change(m)) < 1)

# The within-5-points filter still reads the absolute margin.
ok("margin stays absolute for the clutch filter", all(compute_clutch_pbp_dwp(def_rebound(-3))$margin == 3))

cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) stop("test_clutch_dwpa.R failed")
cat("ALL CHECKS PASSED\n")
