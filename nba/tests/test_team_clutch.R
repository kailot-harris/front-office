# ==============================================================================
# tests/test_team_clutch.R
#
# Team clutch exposure for the Momentum Board (front-office#326, MB-2), on small
# hand-built panels (no cache needed):
#   1. year-over-year rebasing: a team at league average in both seasons shows 0;
#      league values are computed from the data, not hard-coded
#   2. exposure rate, record and possessions per window; season window = all games
#   3. net rating interval (method and level) and the "not distinguishable" reading
#   4. ranks only for exposure rate and record, never for clutch net rating
#   5. payload shape: four windows, yoy delta in the season window only
#   6. missing play-by-play leaves values null with a reason
#
# Usage: Rscript tests/test_team_clutch.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
near <- function(a, b, tol = 1e-9) isTRUE(all(abs(a - b) < tol))

env <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "R", "team_clutch.R"), envir = env)

# Panel helper: one row per team-game. `clutch` TRUE/FALSE/NA per game.
mk_panel <- function(team, clutch, win, pts = 0, opp = 0, poss = 0, start = as.Date("2026-10-20")) {
  n <- length(clutch)
  data.frame(team = team, game_id = paste0(team, seq_len(n)), game_date = start + seq_len(n) - 1L,
             clutch_game = clutch, win = win,
             clutch_pts = ifelse(clutch %in% TRUE, pts, ifelse(is.na(clutch), NA, 0)),
             clutch_opp_pts = ifelse(clutch %in% TRUE, opp, ifelse(is.na(clutch), NA, 0)),
             clutch_poss = ifelse(clutch %in% TRUE, poss, ifelse(is.na(clutch), NA, 0)),
             clutch_poss_for = ifelse(clutch %in% TRUE, poss + 0.5, ifelse(is.na(clutch), NA, 0)),
             clutch_poss_against = ifelse(clutch %in% TRUE, poss - 0.5, ifelse(is.na(clutch), NA, 0)),
             stringsAsFactors = FALSE)
}

# --- 1. Rebasing ---------------------------------------------------------------
cat("\n[year-over-year rebasing]\n")
ok("rule: (team - league, now) - (team - league, last)",
   near(env$rebased_yoy_delta(0.7, 0.5, 0.4, 0.45), (0.7 - 0.5) - (0.4 - 0.45)))
ok("a team at league average in both seasons shows zero (rule)",
   near(env$rebased_yoy_delta(0.55, 0.55, 0.48, 0.48), 0))
# Data-driven: league values come from the panels. This season AVG goes 2-2 in
# clutch games and the league pools to 4 of 8 = 0.5; last season AVG goes 3-3 of
# 6 and the league pools to 6 of 12 = 0.5 (no hard-coded 0.5 anywhere).
now <- rbind(mk_panel("AVG", c(TRUE, TRUE, TRUE, TRUE, FALSE), c(TRUE, TRUE, FALSE, FALSE, TRUE)),
             mk_panel("HOT", c(TRUE, TRUE, FALSE), c(TRUE, TRUE, TRUE)),
             mk_panel("CLD", c(TRUE, TRUE, FALSE), c(FALSE, FALSE, TRUE)))
prev <- rbind(mk_panel("AVG", c(TRUE, TRUE, TRUE, TRUE, TRUE, TRUE), c(TRUE, TRUE, TRUE, FALSE, FALSE, FALSE)),
              mk_panel("HOT", c(TRUE, TRUE, TRUE), c(FALSE, FALSE, FALSE)),
              mk_panel("CLD", c(TRUE, TRUE, TRUE), c(TRUE, TRUE, TRUE)))
y <- env$team_clutch_yoy(env$team_clutch_season_record(now), env$team_clutch_season_record(prev))
ok("league clutch win % computed from the data (this season 4/8, last season 6/12)",
   near(y$league_now, 4 / 8) && near(y$league_prev, 6 / 12))
ok("a team at league average in both seasons shows zero (from data)",
   near(y$rows$delta[y$rows$team == "AVG"], 0))
ok("HOT: (1 - 0.5) - (0 - 0.5) = 1", near(y$rows$delta[y$rows$team == "HOT"], 1))
# A league that is not centred at 0.5 (one team's games missing play-by-play are
# excluded from the pool): the rule still uses the computed league value.
prev2 <- rbind(prev[prev$team != "CLD", ], mk_panel("CLD", c(TRUE, NA, TRUE), c(TRUE, TRUE, TRUE)))
y2 <- env$team_clutch_yoy(env$team_clutch_season_record(now), env$team_clutch_season_record(prev2))
ok("league value follows the data (CLD excluded: 3 of 9 last season)", near(y2$league_prev, 3 / 9))
ok("team without last-season data gets a null delta with a reason",
   is.na(y2$rows$delta[y2$rows$team == "CLD"]) && nzchar(y2$rows$null_reason[y2$rows$team == "CLD"]))

# --- 2. Window frame -------------------------------------------------------------
cat("\n[exposure, record, possessions]\n")
p <- rbind(
  mk_panel("AAA", c(FALSE, TRUE, TRUE, FALSE, TRUE, TRUE), c(TRUE, TRUE, FALSE, TRUE, TRUE, FALSE), pts = 10, opp = 8, poss = 8),
  mk_panel("BBB", c(TRUE, FALSE, FALSE, FALSE, FALSE, FALSE), c(FALSE, TRUE, TRUE, TRUE, TRUE, TRUE), pts = 6, opp = 9, poss = 7),
  mk_panel("CCC", c(TRUE, TRUE, TRUE), c(TRUE, TRUE, TRUE), pts = 12, opp = 6, poss = 9))
f5 <- env$team_clutch_window_frame(p, 5L, sd_pp = 1.5)
a5 <- f5[f5$team == "AAA", ]
ok("window 5 uses the last 5 games (AAA: 4 clutch games of 5)", a5$games_played == 5 && a5$clutch_games == 4)
ok("exposure rate = clutch games / games played", near(a5$clutch_exposure_rate, 4 / 5))
ok("record = results of clutch games (AAA 2-2)", a5$clutch_wins == 2 && a5$clutch_losses == 2)
ok("possessions for / against summed over clutch games",
   near(a5$clutch_possessions_for, 4 * 8.5) && near(a5$clutch_possessions_against, 4 * 7.5))
ok("net rating = 100 * (points - allowed) / shared possessions", near(a5$clutch_net_rtg, 100 * (40 - 32) / 32))
fs <- env$team_clutch_window_frame(p, NA_integer_, sd_pp = 1.5)
ok("season window uses every game (AAA 6 games, 4 clutch)",
   fs$games_played[fs$team == "AAA"] == 6 && fs$clutch_games[fs$team == "AAA"] == 4)
ok("team short of the window is unranked (CCC has 3 of 5)", !f5$ranked[f5$team == "CCC"] && is.na(f5$clutch_exposure_rank[f5$team == "CCC"]))

# --- 3. Interval ---------------------------------------------------------------
cat("\n[net rating interval]\n")
ci <- env$clutch_net_interval(40, 32, 32, sd_pp = 1.5)
ok("SE = 100 * s / sqrt(N); interval = net +/- 1.96 SE",
   near(ci$se, 100 * 1.5 / sqrt(32)) && near(ci$low, ci$net - 1.96 * ci$se) && near(ci$high, ci$net + 1.96 * ci$se))
ok("interval level is 95% with z = 1.96", near(env$TEAM_CLUTCH_INTERVAL_LEVEL, 0.95) && near(env$TEAM_CLUTCH_INTERVAL_Z, 1.96))
ok("zero possessions: no net rating, no interval", is.na(env$clutch_net_interval(0, 0, 0, 1.5)$net))
sdpp <- env$clutch_margin_sd_per_possession(c(4, -4, 2, -2), c(4, 4, 1, 1))
ok("per-possession sd from league team-games: sqrt(sum((x - R n)^2) / sum n)", near(sdpp, sqrt((16 + 16 + 4 + 4) / 10)))
ok("interval including zero is read as not distinguishable from even",
   isTRUE(a5$interval_includes_zero) == (a5$clutch_net_rtg_low <= 0 && a5$clutch_net_rtg_high >= 0) &&
   identical(env$TEAM_CLUTCH_NOT_DISTINGUISHABLE, "not distinguishable from even"))

# --- 4/5. Payload: ranks and windows ---------------------------------------------
cat("\n[payload]\n")
p_prev <- rbind(mk_panel("AAA", c(TRUE, TRUE), c(TRUE, FALSE)), mk_panel("BBB", c(TRUE, FALSE), c(FALSE, TRUE)),
                mk_panel("CCC", c(TRUE, TRUE), c(TRUE, FALSE)))
pl <- env$team_clutch_payload(p, p_prev, c(5L, 10L, 18L), c(AAA = "A", BBB = "B", CCC = "C"), "2026-27", "2025-26")
ok("four windows: 5, 10, 18, season", identical(pl$block$windows, c("5", "10", "18", "season")))
all_rows <- unlist(lapply(pl$block$by_window, function(w) w$rows), recursive = FALSE)
ok("the only rank keys are exposure and record (never clutch net rating)",
   all(vapply(all_rows, function(r) all(grep("_rank$", names(r), value = TRUE) %in% c("clutch_exposure_rank", "clutch_record_rank")), logical(1))))
ok("yoy delta only in the season window",
   all(vapply(pl$block$by_window$season$rows, function(r) "clutch_win_pct_yoy_delta" %in% names(r), logical(1))) &&
   !any(vapply(unlist(lapply(pl$block$by_window[c("5", "10", "18")], function(w) w$rows), recursive = FALSE),
               function(r) "clutch_win_pct_yoy_delta" %in% names(r), logical(1))))
ok("league values published", !is.null(pl$block$league$clutch_win_pct_this_season) &&
   !is.null(pl$block$league$clutch_win_pct_last_season))
ok("methods state the interval method and level", grepl("1.96", pl$methods$interval$method) && pl$methods$interval$level == 0.95)

# --- 6. Missing play-by-play -----------------------------------------------------
cat("\n[missing play-by-play]\n")
pm <- rbind(p[p$team != "BBB", ], mk_panel("BBB", c(TRUE, NA, FALSE, FALSE, FALSE, FALSE), rep(TRUE, 6)))
fm <- env$team_clutch_window_frame(pm, 5L, sd_pp = 1.5)
ok("a window with missing play-by-play has null values",
   is.na(fm$clutch_games[fm$team == "BBB"]) && is.na(fm$clutch_net_rtg[fm$team == "BBB"]))
ok("and a reason", grepl("play-by-play", env$team_clutch_row_reasons(fm[fm$team == "BBB", ], 5L)$row))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
