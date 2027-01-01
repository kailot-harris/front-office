# Tests for the 2003-2025 quarterback-backup backtest (synthetic data only; never loads the real files).
suppressPackageStartupMessages(library(dplyr))
source("config.R"); source("logging_utils.R"); source("team_ratings_engine.R")
for (f in c("backtest_common", "ridge_massey_model", "elo_model", "forecast_engine", "qb_injury_features")) source(file.path("tools", paste0(f, ".R")))
source("R/qb_backup_rule.R"); source("R/qb_backup_history.R")
# a made-up league: 12 clubs, 12 weeks, 2002 to 2007
make <- function() {
  set.seed(5); tm <- sprintf("T%02d", 1:12)
  s <- bind_rows(lapply(2002:2007, function(y) bind_rows(lapply(1:12, function(w) { o <- sample(tm); data.frame(season = y, week = w, home_team = o[1:6], away_team = o[7:12]) }))))
  s$game_id <- paste(s$season, s$week, s$away_team, s$home_team, sep = "_"); s$gameday <- as.Date(paste0(s$season, "-09-01")) + 7 * s$week; s$game_type <- "REG"
  s$home_score <- rpois(nrow(s), 24) ; s$away_score <- rpois(nrow(s), 21); s$home_moneyline <- s$away_moneyline <- NA_real_
  s$home_qb_id <- paste0(s$home_team, sample(c("a", "a", "b"), nrow(s), TRUE)); s$away_qb_id <- paste0(s$away_team, sample(c("a", "a", "b"), nrow(s), TRUE))
  e <- bind_rows(transmute(s, season, week, team = home_team, game_date = gameday), transmute(s, season, week, team = away_team, game_date = gameday))
  e$off_epa_per_play_roll <- rnorm(nrow(e), 0, 0.1); e$def_epa_per_play_allowed_roll <- rnorm(nrow(e), 0, 0.1); e$n_off_plays <- 60
  for (k in SITUATIONAL_EPA_ROLL_COLS) e[[k]] <- 0
  list(sch = s, epa = e)
}
# the calls the study script makes, in its order
run <- function(d) {
  g <- suppressWarnings(qbh_base(d$epa, qbh_map(d$sch), 2003:2007, 60)); f <- qbh_flags(qbr_starter_table(d$sch))
  for (k in c("live", "backtest")) g[[paste0("u_", k)]] <- qbh_unit(qbh_side(f, g, "home", k), qbh_side(f, g, "away", k))
  g$y <- g$home_win; g <- g[g$home_margin != 0, ]
  k <- qbh_own_points(g, "u_live", 2005:2007); g$own <- k[match(g$season, 2005:2007)]
  list(g = g, k = k)
}
d <- make(); one <- run(d)
last <- d; j <- last$sch$season == 2007; last$sch$home_score[j] <- last$sch$home_score[j] + 30
last$sch$home_qb_id[j] <- "new"; je <- last$epa$season == 2007; last$epa$off_epa_per_play_roll[je] <- 1
two <- run(last); cols <- c("game_id", "base", "u_live", "u_backtest", "own")
old <- function(r) { x <- r$g[r$g$season < 2007, cols]; rownames(x) <- NULL; x }
stopifnot(identical(old(one), old(two)), identical(one$k, two$k), !identical(one$g$u_live[one$g$season == 2007], two$g$u_live[two$g$season == 2007]))
# a change in 2006 reaches the 2007 tuning, so the test can fail
mid <- d; j <- mid$sch$season == 2006; mid$sch$home_score[j] <- mid$sch$home_score[j] + 30; stopifnot(run(mid)$k[3] != one$k[3], run(mid)$k[2] == one$k[2])
stopifnot(inherits(try(qbh_fit_points(one$g, "u_live", 2007), silent = TRUE), "try-error"))
# flags: the live rule looks at last season only, the backtested rule at this season's earlier weeks
st <- data.frame(season = rep(2003:2004, each = 4), week = rep(1:4, 2), team = "A", gsis_id = c("p", "p", "p", "q", "q", "q", "q", "p"))
f <- qbh_flags(st); stopifnot(identical(f$live[5:8], c(TRUE, TRUE, TRUE, FALSE)), identical(f$backtest[5:8], c(TRUE, FALSE, FALSE, TRUE)), all(is.na(f$live[1:4])))
tie <- st; tie$gsis_id[1:4] <- c("p", "p", "q", "q"); stopifnot(qbh_flags(tie)$live[5], !qbh_flags(tie, TRUE)$live[5])
stopifnot(qbh_unit(TRUE, NA) == -1, qbh_unit(NA, TRUE) == 1, qbh_unit(TRUE, TRUE) == 0, identical(qbh_today(c("OAK", "SD", "STL", "NE")), c("LV", "LAC", "LA", "NE")))
stopifnot(inherits(try(qbh_flags(rbind(st, st[1, ])), silent = TRUE), "try-error"))
# a planted shortfall is found, and the planted better rule wins
set.seed(9); n <- 6000; g <- data.frame(season = rep(2003:2022, each = n / 20), week = rep(1:15, n / 15), home_team = sample(LETTERS[1:16], n, TRUE), away_team = sample(letters[1:16], n, TRUE), base = rnorm(n, 0, 5))
for (k in qbh_types) g[[paste0("x_", k)]] <- sample(-1:1, n, TRUE, c(.15, .7, .15))
g$home_margin <- g$base + 6 * g$x_both + 0 * g$x_live_only + 3 * g$x_backtest_only + rnorm(n, 0, 12.6)
stopifnot(all(abs(qbh_shortfall(g) - c(6, 0, 3)) < 1)); g$y <- as.integer(g$home_margin > 0); g$u <- g$x_both
stopifnot(abs(qbh_fit_points(g, "u", 2023) - 6) < 1.5)
w <- qbh_weights(g, "team_season", 200); x <- rnorm(n); stopifnot(isTRUE(all.equal(qbh_ci(x, w), qbr_ci(x, w))), isTRUE(all.equal(qbh_ci(x, w, g$season != 2005), qbr_ci(x[g$season != 2005], w[g$season != 2005, ]))))
cat("qb_backup_history tests passed\n")
