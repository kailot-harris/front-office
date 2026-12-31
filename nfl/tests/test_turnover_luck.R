# ==============================================================================
# tests/test_turnover_luck.R - the turnover luck study (NFL_analytics#527).
# Made-up seasons only: look-ahead on the study's own path, counts, reliability, planted errors.
# Run: Rscript tests/test_turnover_luck.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond) { cat(if (isTRUE(cond)) "[PASS] " else "[FAIL] ", label, "\n", sep = ""); if (!isTRUE(cond)) failures <<- failures + 1L }
stops <- function(expr) inherits(try(expr, silent = TRUE), "try-error")
same <- function(a, b) isTRUE(all.equal(a, b, check.attributes = FALSE))
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(dplyr))
source("R/neutral_home_term.R"); source("R/turnover_luck.R")
m <- nht_model_env(root_dir); now <- m$current_team_code

# 12 teams, seasons 1999-2006, 12 weeks, 60 plays a side. Seasons before 2002 only feed the constants.
set.seed(527)
teams <- c("KC", "OAK", "DEN", "LAC", "BUF", "MIA", "NE", "NYJ", "DAL", "PHI", "NYG", "WAS")
strength <- setNames(rnorm(12, 0, 4), teams); seasons <- 2003:2006
sch <- do.call(rbind, lapply(1999:2006, function(s) do.call(rbind, lapply(1:12, function(w) { x <- sample(teams); h <- x[1:6]; a <- x[7:12]
  data.frame(game_id = sprintf("%d_%02d_%s_%s", s, w, a, h), season = s, week = w, game_type = if (w == 12) "WC" else "REG", gameday = as.Date(sprintf("%d-09-07", s)) + 7 * (w - 1), home_team = h, away_team = a,
             home_score = 60, away_score = round(60 - 2 - (strength[h] - strength[a]) - rnorm(6, 0, 10)), home_moneyline = NA_real_, away_moneyline = NA_real_, location = "Home", row.names = NULL) }))))
sch$away_score[230] <- 60
raw <- do.call(rbind, lapply(seq_len(nrow(sch)), function(i) { side <- function(o, d, first) { n <- 60; type <- sample(c("pass", "run", "punt"), n, TRUE, c(.6, .35, .05))
    f <- rbinom(n, 1, .06); by_def <- f == 1 & runif(n) < .15; pass <- type == "pass"; int <- as.integer(pass & f == 0 & runif(n) < .05); lost <- f * rbinom(n, 1, .5)
    # team strength shows in the plays, or the ratings fit rightly ignores them
    epa <- rnorm(n) + (strength[[o]] - strength[[d]]) / 25 - 4 * int - 4 * lost * ifelse(by_def, -1, 1)
    data.frame(game_id = sch$game_id[i], play_id = first + seq_len(n), season = sch$season[i], season_type = if (sch$game_type[i] == "REG") "REG" else "POST", play_type = type, posteam = o, defteam = d, interception = int, fumble = f,
               fumble_forced = f * rbinom(n, 1, .7), fumble_out_of_bounds = as.integer(f == 1 & lost == 0 & runif(n) < .1), fumble_lost = lost, fumbled_1_team = ifelse(f == 1, ifelse(by_def, d, o), NA), pass_attempt = as.integer(pass), sack = as.integer(pass & int == 0 & runif(n) < .07), epa = epa) }
  rbind(side(sch$home_team[i], sch$away_team[i], 0), side(sch$away_team[i], sch$home_team[i], 100)) }))
fatigue <- data.frame(game_id = character(0), team = character(0), fatigue_drag_pts = numeric(0))
starters <- data.frame(season = 2003L, week = 1:3, team = "KC", gsis_id = c("a", "a", "b"))
base_epa <- function(q) { r <- tl_ratings(q[q$season >= 2002, ], q$epa[q$season >= 2002]); id <- sub(" .*", "", r$key); x <- sch[match(id, sch$game_id), ]
  e <- data.frame(team = sub(".* ", "", r$key), season = x$season, week = x$week, game_id = id, game_date = x$gameday, n_off_plays = r$off_plays, off_epa_per_play_roll = 0, def_epa_per_play_allowed_roll = 0)
  for (cn in m$SITUATIONAL_EPA_ROLL_COLS) e[[cn]] <- 0
  tl_table(e, r, m$ROLLING_WINDOW_SIZE) }
run <- function(s = sch, p = raw) { q <- tl_plays(p, now); q$cached <- q$season >= 2002; b <- tl_tables(q, base_epa(q), 2002, m$ROLLING_WINDOW_SIZE); s <- s[s$season >= 2002, ]
  list(g = suppressMessages(tl_games(m, s, tl_forecasts(m, b$tables, s, fatigue, starters, seasons), starters)), constants = b$constants, q = q) }
one <- run(); base <- one$g; q <- one$q
prod <- suppressMessages(nht_forecasts(m, base_epa(q), sch[sch$season >= 2002, ], fatigue, starters, seasons))
ps <- paste0("p_", c("production", TL_VERSIONS)); cols <- c(ps, sub("^p_", "ridge_", ps), sub("^p_", "half_", ps))
ok("TLS-01 the production column is production's own forecast", identical(base$p_production, prod$p) && nrow(base) == sum(sch$season >= 2003))
ok("TLS-02 every version moves the forecasts, and they differ from each other", all(vapply(ps[-1], function(x) mean(base[[x]] != base$p_production) > .5, TRUE)) && !anyDuplicated(lapply(ps, function(x) round(base[[x]], 9))))

# Look-ahead: every result and every play of the last season changed.
s2 <- sch; last <- s2$season == 2006; s2$home_score[last] <- s2$away_score[last]; s2$away_score[last] <- 67
p2 <- raw; j <- p2$season == 2006; p2$epa[j] <- p2$epa[j] + rnorm(sum(j)); f <- j & p2$fumble == 1 & p2$fumble_out_of_bounds == 0; p2$fumble_lost[f] <- 1L
i2 <- j & p2$pass_attempt == 1 & p2$sack == 0 & p2$fumble == 0; p2$interception[i2] <- as.integer(runif(sum(i2)) < .5)
two <- run(s2, p2); la <- two$g; early <- base$season < 2006; wk1 <- !early & base$week == 1; later <- !early & !wk1
ok("TLS-03 no earlier forecast sees the last season, nor does its first week", sum(early) > 150 && sum(wk1) == 6 && all(vapply(cols, function(x) identical(la[[x]][early | wk1], base[[x]][early | wk1]), TRUE)))
ok("TLS-04 later weeks do move, so TLS-03 can fail", all(vapply(cols, function(x) mean(la[[x]][later] != base[[x]][later]) > .9, TRUE)))
ok("TLS-05 no season's league rates or points use that season or a later one", identical(one$constants, two$constants) && identical(one$constants[["2006"]]$seasons, 2003:2005))
ok("TLS-06 a later season in the constants stops the run", stops(tl_constants(q[q$season <= 2005, ], 2005)) && !stops(tl_constants(q[q$season < 2005, ], 2005)))
ok("TLS-07 points use the cached scale where there is one, else the fetched", identical(one$constants[["2002"]]$points_seasons, 1999:2001) && identical(one$constants[["2003"]]$points_seasons, 2002L) && identical(one$constants[["2003"]]$seasons, 2000:2002))
p3 <- raw; k <- p3$game_id %in% sch$game_id[sch$season == 2006 & sch$week == 8]; p3$epa[k] <- p3$epa[k] + 3; p3$fumble_lost[k & p3$fumble == 1] <- 1L; p3$fumble_out_of_bounds[k] <- 0L
w8 <- run(p = p3)$g; upto <- base$season < 2006 | base$week <= 8
ok("TLS-08 a game's own plays do not reach its forecast, but reach the next week's", all(vapply(cols, function(x) identical(w8[[x]][upto], base[[x]][upto]), TRUE)) && any(w8$p_recovery[!upto] != base$p_recovery[!upto]))

# Counts by hand: X has the ball on plays 1-6, Y on 7-8.
hand <- data.frame(game_id = "g", play_id = 1:8, season = 2003L, season_type = "REG", play_type = c("pass", "pass", "run", "run", "punt", "run", "pass", "kickoff"), posteam = c(rep("X", 6), "Y", "Y"), defteam = c(rep("Y", 6), "X", "X"),
  interception = c(1, 0, 0, 0, 0, 0, 1, 0), fumble = c(0, 1, 1, 1, 1, 0, 1, 1), fumble_forced = c(0, 1, 1, 0, 0, 0, 1, 0), fumble_out_of_bounds = c(0, 0, 0, 1, 0, 0, 0, 0), fumble_lost = c(0, 1, 0, 0, 1, 0, 1, 1), fumbled_1_team = c(NA, "X", "X", "X", "Y", NA, "X", "Y"),
  pass_attempt = c(1, 1, 0, 0, 0, 0, 1, 0), sack = c(0, 1, 0, 0, 0, 0, 0, 0), epa = c(-4, -4, 0, 0, 3, .1, 1, -4))
h <- tl_plays(hand); x <- h[h$loose, ]
ok("TLS-09 kinds: a sack is a pass, a return fumble belongs to the defence", identical(h$kind, c(NA, "pass", "run", "run", "defence", NA, "defence", "other")) && !h$loose[4] && !h$thrown[2])
gm <- data.frame(game_id = "g", season = 2003L, gameday = as.Date("2003-09-07"), home_team = "X", away_team = "Y", home_score = 20, away_score = 17)
tg <- tl_team_games(h, gm); a <- tg[tg$team == "X", ]; b <- tg[tg$team == "Y", ]
ok("TLS-10 counts for both teams", same(unlist(a[c("int_thrown", "int_caught", "passes", "own_fumbles", "forced", "fumbles_lost", "fumbles_taken", "loose_own", "loose_opp", "kept", "won", "points")]), c(1, 1, 1, 4, 0, 2, 2, 3, 2, 1, 2, 3)) &&
     same(unlist(b[c("int_thrown", "int_caught", "own_fumbles", "forced", "fumbles_lost", "loose_own", "kept", "won")]), c(1, 1, 2, 3, 2, 2, 0, 2)))
ok("TLS-11 what one team loses the other takes", a$fumbles_lost == b$fumbles_taken && a$loose_own == b$loose_opp && same(a$kept_expected + b$won_expected, a$loose_own))
t0 <- tl_team_games(q, transform(sch, home_team = now(home_team), away_team = now(away_team))); ms <- tl_measures(t0)
ok("TLS-12 adjusted sums are zero in every season", all(vapply(ms, function(z) max(abs(tapply(z$num - z$expect, t0$season, sum))) < 1e-6, TRUE)))

# Take-off by hand, and league rates give nothing back on average.
cn <- list(loss_rate = c(pass = .5, run = .4, other = .5, defence = .5), recovery_points = c(pass = -4, run = -5, other = -4, defence = 4), fumble_rate = .1, fumble_points = -4, int_rate = .03, int_points = -4)
ok("TLS-13 recovery take-off", same(tl_take_off(h, cn, "recovery"), c(0, -2, 2, 0, 2, 0, 2, -2)))
ok("TLS-14 fumble and interception take-off, and their sum", same(tl_take_off(h, cn, "fumbles"), -4 * (c(0, 1, 0, 0, 0, 0, 0, 1) - .1)) && same(tl_take_off(h, cn, "interceptions"), c(-3.88, 0, 0, 0, 0, 0, -3.88, 0)) &&
     same(tl_take_off(h, cn, "turnovers"), tl_take_off(h, cn, "fumbles") + tl_take_off(h, cn, "interceptions")))
own <- q[q$season == 2005, ]; c5 <- tl_constants(transform(own, season = 2004L), 2005)
ok("TLS-15 at a season's own rates each version takes off nothing overall", all(vapply(TL_VERSIONS, function(v) abs(mean(tl_take_off(own, c5, v))) < 1e-9, TRUE)))

# Reliability on planted teams: half the differences chance; and a pure chance measure.
set.seed(1); n_t <- 400; g_n <- 16; tt <- data.frame(unit = rep(paste(rep(2001:2010, each = 40), sprintf("T%02d", 1:40)), each = g_n), k = rep(1:g_n, n_t)); tt$season <- as.integer(sub(" .*", "", tt$unit))
skill <- rep(rnorm(n_t), each = g_n); y <- skill + rnorm(nrow(tt), 0, 4); mk <- function(y) list(num = y, den = rep(1, length(y)), expect = ave(y, tt$season), noise = NULL); un <- unique(tt$unit)
hv <- tl_halves(mk(y), tt, un, 8)
ok("TLS-16 split half finds the planted reliability", abs(tl_cor(hv$a, hv$b) - 1 / 3) < .1 && abs(tl_chance(mk(y), tt, un) - .5) < .1)
ok("TLS-17 a pure chance measure is all chance", abs(tl_chance(mk(rnorm(nrow(tt))), tt, un) - 1) < .15)
odd <- tapply(mk(y)$num[tt$unit == un[1]] - mk(y)$expect[tt$unit == un[1]], rep(c("odd", "even"), 8), mean)
ok("TLS-18 halves are odd and even games", same(hv$a[1], odd[["odd"]]) && same(hv$b[1], odd[["even"]]) && is.na(tl_halves(lapply(mk(y), function(z) z[-16]), tt[-16, ], un, 8)$a[1]))
w <- tl_weights(rep(1:20, 20), 50, 527); ok("TLS-19 whole blocks are drawn", all(colSums(w) == 400) && all(w[1:20, ] == w[21:40, ]) && identical(w, tl_weights(rep(1:20, 20), 50, 527)))
bw <- rep(c(2, 0, 1), length.out = 400); ok("TLS-20 weights equal repeated rows", same(tl_cor(hv$a, hv$b, matrix(bw)), cor(rep(hv$a, bw), rep(hv$b, bw))))
gap <- replace(hv$a, 1:5, NA); ok("TLS-28 team-seasons without a value are left out", same(tl_cor(gap, hv$b), cor(hv$a[-(1:5)], hv$b[-(1:5)])))
ok("TLS-21 first crossing, or never", identical(tl_cross(rbind(c(.1, .5, .7), c(.1, .2, .3)), 1:3, .5), c(2, Inf)))
ok("TLS-22 words of the split", identical(c(tl_split_word(.6, .9), tl_split_word(.1, .4), tl_split_word(.4, .6)), c("mostly chance", "mostly lasting", "cannot tell")))
pr <- tl_pairs(c(1, 2, 3, 4), c("2001 A", "2002 A", "2004 A", "2002 B")); ok("TLS-23 only back-to-back seasons pair", nrow(pr) == 1 && pr$now == 1 && pr$after == 2)
ok("TLS-24 wins per point", same(tl_win_slope(data.frame(unit = c("a", "a", "b", "b"), points = c(10, 10, -10, -10))), 1 / 20))

# Bad inputs stop.
bad <- function(col, row, v) { z <- hand; z[row, col] <- v; stops(tl_plays(z)) }
ok("TLS-25 planted errors stop", bad("play_id", 2, 1) && bad("fumble", 2, 0) && bad("fumbled_1_team", 2, NA) && bad("fumbled_1_team", 2, "Z") && bad("posteam", 1, NA) && bad("sack", 1, 1) && stops(tl_plays(hand[names(hand) != "sack"])))
ok("TLS-26 a game without a score, or missing from the schedule, stops", stops(tl_team_games(h, transform(gm, home_score = NA))) && stops(tl_team_games(h, transform(gm, game_id = "z"))))
ok("TLS-27 the study's constants are the rules'", { r <- jsonlite::fromJSON("docs/research/turnover_luck_rules.json"); identical(TL_VERSIONS, names(r$forecast$versions)) && TL_LOOKBACK == 3L && grepl("seasons S-3 to S-1", r$forecast$constants, fixed = TRUE) && identical(TL_CLASSES, c("pass", "run", "other", "defence")) })
cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
