# ==============================================================================
# tests/test_game_fade.R - the study of how fast older games fade (NFL_analytics#536).
# Made-up seasons only: fades by hand, look-ahead on the study's own path, planted leaks.
# Run: Rscript tests/test_game_fade.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond) { cat(if (isTRUE(cond)) "[PASS] " else "[FAIL] ", label, "\n", sep = ""); if (!isTRUE(cond)) failures <<- failures + 1L }
stops <- function(expr) inherits(try(expr, silent = TRUE), "try-error")
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(dplyr))
source("R/neutral_home_term.R"); source("R/garbage_time.R"); source("R/game_fade.R")
m <- nht_model_env(root_dir)
half <- function(h) list(type = "half_life", games = h)
season <- list(type = "season")

# Fades by hand.
x <- c(8, 4, 2, 6, 10); s <- c(1, 1, 1, 2, 2)
ok("GFS-01 half-life 1 halves each older game", isTRUE(all.equal(gf_roll(x[1:3], s[1:3], half(1), 4), c(8, (4 + 4) / 1.5, (2 + 2 + 2) / 1.75))))
ok("GFS-02 a game one half-life back weighs half", isTRUE(all.equal(gf_roll(c(1, 0, 0), c(1, 1, 1), half(2), 4)[3], .5 / (1 + sqrt(.5) + .5))))
ok("GFS-03 no fade is this season's plain average, and a new season starts over", isTRUE(all.equal(gf_roll(x, s, season, 4), c(8, 6, 14 / 3, 6, 8))))
ok("GFS-04 the window is production's own trailing mean", identical(gf_roll(x, s, list(type = "window"), 4), gt_roll(x, 4)))
ok("GFS-05 a very long half-life is the plain average of all games", max(abs(gf_roll(x, s, half(1e9), 4) - cumsum(x) / 1:5)) < 1e-6)
ok("GFS-06 a missing figure and an unknown fade stop", stops(gf_roll(c(1, NA), c(1, 1), season, 4)) && stops(gf_roll(x, s, list(type = "z"), 4)))

# 12 teams, seasons 2002-2007, 12 weeks, the last one a playoff week.
set.seed(536)
teams <- c("KC", "OAK", "DEN", "LAC", "BUF", "MIA", "NE", "NYJ", "DAL", "PHI", "NYG", "WAS")
strength <- setNames(rnorm(12, 0, 4), teams); seasons <- 2003:2007
sch <- do.call(rbind, lapply(2002:2007, function(s) do.call(rbind, lapply(1:12, function(w) {
  x <- sample(teams); h <- x[1:6]; a <- x[7:12]
  data.frame(game_id = sprintf("%d_%02d_%s_%s", s, w, a, h), season = s, week = w, game_type = if (w == 12) "WC" else "REG",
             gameday = as.Date(sprintf("%d-09-07", s)) + 7 * (w - 1), home_team = h, away_team = a,
             home_score = 60, away_score = round(60 - 2 - (strength[h] - strength[a]) - rnorm(6, 0, 10)),
             home_moneyline = NA_real_, away_moneyline = NA_real_, location = "Home", row.names = NULL)
}))))
sch$away_score[100] <- 60   # one tie
now <- function(x) m$current_team_code(x)
s0 <- setNames(strength, now(teams))
size <- m$ROLLING_WINDOW_SIZE
make_epa <- function(s) {
  one <- function(us, them) data.frame(team = now(s[[us]]), season = s$season, week = s$week, game_id = s$game_id, game_date = s$gameday, n_off_plays = 63,
    off_epa_per_play = (s0[now(s[[us]])] - s0[now(s[[them]])]) / 100 + rnorm(nrow(s), 0, .1), def_epa_per_play_allowed = rnorm(nrow(s), 0, .1),
    off_epa_per_play_roll = 0, def_epa_per_play_allowed_roll = 0, row.names = NULL)
  e <- rbind(one("home_team", "away_team"), one("away_team", "home_team"))
  for (cn in m$SITUATIONAL_EPA_ROLL_COLS) e[[cn]] <- 0
  gf_table(e, list(type = "window"), size)
}
epa <- make_epa(sch)
fatigue <- data.frame(game_id = character(0), team = character(0), fatigue_drag_pts = numeric(0))
starters <- data.frame(season = 2003L, week = 1:3, team = "KC", gsis_id = c("a", "a", "b"))
versions <- list(production = list(type = "window"), h1 = half(1), h8 = half(8), season = season); vn <- names(versions)
score <- 2006:2007
run <- function(s = sch, e = epa) {   # the calls of tools/game_fade_study.R, in its order
  g <- suppressMessages(gt_games(m, s, gf_forecasts(m, gf_table(e, versions$production, size), s, fatigue, starters, seasons, versions), starters))
  picks <- gf_picks(g[!is.na(g$y), ], 2004, score, vn)
  list(g = g, picks = picks, d = gf_add_picked(g[!is.na(g$y), ], picks))
}
base <- run(); g <- base$g; cols <- c(paste0("p_", vn), paste0("ridge_", vn), paste0("half_", vn))
ok("GFS-07 the production column is production's own forecast", identical(g$p_production, suppressMessages(nht_forecasts(m, epa, sch, fatigue, starters, seasons))$p))
ok("GFS-08 the other fades move the forecasts and differ from each other", !anyDuplicated(lapply(cols[1:4], function(x) round(g[[x]], 9))) && all(vapply(cols[2:4], function(x) mean(g[[x]] != g$p_production) > .9, TRUE)))
ok("GFS-09 the picked column is each season's pick", all(vapply(score, function(y) { k <- base$d$season == y; v <- base$picks[[as.character(y)]]
  identical(base$d$p_picked[k], base$d[[paste0("p_", v)]][k]) && identical(base$d$half_picked[k], base$d[[paste0("half_", v)]][k]) }, TRUE)))

# Look-ahead: every result and every per-game figure of the last season changed.
s2 <- sch; last <- s2$season == 2007; s2$home_score[last] <- s2$away_score[last]; s2$away_score[last] <- 67
e2 <- epa; j <- e2$season == 2007; e2$off_epa_per_play[j] <- rnorm(sum(j)); e2$def_epa_per_play_allowed[j] <- rnorm(sum(j))
la <- run(s2, e2); fixed <- g$season < 2007 | g$week == 1
same <- function(a, b, k) all(vapply(cols, function(x) identical(a$g[[x]][k], b$g[[x]][k]), TRUE))
ok("GFS-10 nothing before the last season, nor its first week, moves", same(la, base, fixed) && sum(!fixed) == 66)
ok("GFS-11 no pick moves, the last season's own included", identical(la$picks, base$picks))
ok("GFS-12 later weeks do move, so GFS-10 can fail", all(vapply(cols, function(x) mean(la$g[[x]][!fixed] != g[[x]][!fixed]) > .9, TRUE)))
e3 <- epa; k <- e3$season == 2007 & e3$week == 8; e3$off_epa_per_play[k] <- e3$off_epa_per_play[k] + 1
w8 <- run(e = e3); upto <- g$season < 2007 | g$week <= 8
ok("GFS-13 a game's own figures do not reach its forecast, but reach later ones", same(w8, base, upto) && !same(w8, base, !upto))

# Planted leaks: a rating that already holds the next game, and a pick that sees its own season.
real <- gf_roll
gf_roll <- function(x, season, version, size) { r <- real(x, season, version, size); if (version$type == "window") r else c(r[-1], r[length(r)]) }
leak <- run(); leak8 <- run(e = e3)
gf_roll <- real
ok("GFS-14 the look-ahead test catches ratings that hold the next game", !same(leak8, leak, upto))
rows <- g[!is.na(g$y) & !g$postseason & g$season >= 2004, ]
ok("GFS-15 the gate stops a pick that sees its own season, a playoff game or a tie", stops(gf_pick(rows, 2007, vn)) && stops(gf_pick(rows, 2006, vn)) && !stops(gf_pick(rows, 2008, vn)) &&
     stops(gf_pick(g[!is.na(g$y) & g$season >= 2004, ], 2008, vn)) && stops(gf_pick(g[g$season >= 2004 & !g$postseason, ], 2008, vn)))
late <- rows; for (v in vn) late[[paste0("p_", v)]] <- if (v == "h8") late$y else 1 - late$y   # h8 is perfect
ok("GFS-16 the pick is the lowest Brier score, and a tie goes to the first listed", gf_pick(late, 2008, vn) == "h8" && { late$p_h8 <- late$p_production; gf_pick(late, 2008, vn) == "production" })
sh <- gf_pick_shares(rows, vn, "home_team_season", 50, 536)
ok("GFS-17 shares add to one and a perfect version takes them all", isTRUE(all.equal(sum(sh), 1)) && { late$p_h8 <- late$y; gf_pick_shares(late, vn, "season", 50, 536)[["h8"]] == 1 })
cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
