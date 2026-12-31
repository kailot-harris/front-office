# ==============================================================================
# tests/test_january_forecast.R - the study of playoff forecasts (NFL_analytics#535).
# Made-up seasons only: look-ahead on the study's own path, baselines, ranges, planted errors.
# Run: Rscript tests/test_january_forecast.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond) { cat(if (isTRUE(cond)) "[PASS] " else "[FAIL] ", label, "\n", sep = ""); if (!isTRUE(cond)) failures <<- failures + 1L }
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(dplyr))
source("R/neutral_home_term.R"); source("R/postseason_ratings.R"); source("R/january_forecast.R")
m <- nht_model_env(root_dir)

# 12 teams, seasons 2002-2006, 10 regular weeks and 3 playoff weeks (4, 2 and 1 games).
set.seed(535)
teams <- c("KC", "OAK", "DEN", "LAC", "BUF", "MIA", "NE", "NYJ", "DAL", "PHI", "NYG", "WAS")
strength <- setNames(rnorm(12, 0, 4), teams); seasons <- 2003:2006
sch <- do.call(rbind, lapply(2002:2006, function(s) do.call(rbind, lapply(1:13, function(w) {
  k <- c(rep(6, 10), 4, 2, 1)[w]; x <- if (w <= 10) sample(teams) else sample(teams[order(-strength)][1:(2 * k)])
  h <- x[1:k]; a <- x[k + 1:k]
  data.frame(game_id = sprintf("%d_%02d_%s_%s", s, w, a, h), season = s, week = w, game_type = c(rep("REG", 10), "WC", "CON", "SB")[w],
             gameday = as.Date(sprintf("%d-09-07", s)) + 7 * (w - 1), home_team = h, away_team = a,
             home_score = 60, away_score = round(60 - 2 - (strength[h] - strength[a]) - rnorm(k, 0, 10)),
             home_moneyline = NA_real_, away_moneyline = NA_real_, location = if (w == 13) "Neutral" else "Home", row.names = NULL)
}))))
sch$away_score[sch$game_id == sch$game_id[70]] <- 60   # one tie
sch$location[80] <- "Neutral"
make_epa <- function(raw) {
  raw <- arrange(raw, team, game_date, week)
  for (x in c("off_epa_per_play", "def_epa_per_play_allowed"))
    raw[[paste0(x, "_roll")]] <- unsplit(lapply(split(raw[[x]], raw$team), function(v) vapply(seq_along(v), function(i) mean(v[max(1, i - 3):i]), 0)), raw$team)
  raw
}
half <- function(team) data.frame(sch[c("season", "week", "game_id")], game_date = sch$gameday, team = m$current_team_code(team))
raw <- rbind(half(sch$home_team), half(sch$away_team))
s0 <- setNames(strength, m$current_team_code(names(strength)))
raw$off_epa_per_play <- s0[raw$team] / 120 + rnorm(nrow(raw), 0, 0.1)
raw$def_epa_per_play_allowed <- -s0[raw$team] / 120 + rnorm(nrow(raw), 0, 0.1)
raw$n_off_plays <- 60
for (cn in m$SITUATIONAL_EPA_ROLL_COLS) raw[[cn]] <- 0
fatigue <- data.frame(game_id = character(0), team = character(0), fatigue_drag_pts = numeric(0))
starters <- data.frame(season = 2003L, week = 1:3, team = "KC", gsis_id = c("a", "a", "b"))
run <- function(s = sch, r = raw) suppressMessages(jfs_games(m, make_epa(r), s, fatigue, starters, seasons))
base <- run()
prod <- suppressMessages(nht_forecasts(m, make_epa(raw), sch, fatigue, starters, seasons))
ok("JFS-01 the table carries production's own forecasts", identical(base$p, prod$p) && nrow(base) == sum(sch$season >= 2003))

# Look-ahead: every result and rating of the last season changed.
s2 <- sch; last <- s2$season == 2006; s2$home_score[last] <- s2$away_score[last]; s2$away_score[last] <- 60 + 7
r2 <- raw; j <- r2$season == 2006; r2$off_epa_per_play[j] <- r2$off_epa_per_play[j] + 1
la <- run(s2, r2); early <- base$season < 2006; wk1 <- !early & base$week == 1
cols <- c("p", "p_no_qb", "p_home", "p_seed", "p_coin")
ok("JFS-02 no earlier forecast or baseline sees the last season", sum(early) > 150 && all(vapply(cols, function(x) identical(la[[x]][early], base[[x]][early]), TRUE)))
ok("JFS-03 nor does the last season's first week, nor its baselines", identical(la$p[wk1], base$p[wk1]) && identical(la$p_home, base$p_home) && identical(la$p_seed, base$p_seed))
ok("JFS-04 later weeks do move, so JFS-02 can fail", !identical(la$p[!early], base$p[!early]))
s3 <- sch; x <- s3$season == 2004; s3[x, c("home_score", "away_score")] <- s3[x, c("away_score", "home_score")]
b3 <- run(s3)
ok("JFS-05 a changed season moves the baselines of later seasons only", identical(b3$p_home[b3$season <= 2004], base$p_home[base$season <= 2004]) &&
     all(b3$p_home[b3$season > 2004 & !b3$neutral] != base$p_home[base$season > 2004 & !base$neutral]))

# Baselines by hand.
r0 <- sch[sch$season < 2004 & sch$game_type == "REG" & sch$location == "Home" & sch$home_score != sch$away_score, ]
p0 <- sch[sch$season < 2004 & sch$game_type %in% c("WC", "CON") & sch$home_score != sch$away_score, ]
b4 <- base[base$season == 2004, ]
ok("JFS-06 home and better-seed shares equal a hand count", all(b4$p_home[!b4$neutral] == mean(r0$home_score > r0$away_score)) && all(b4$p_home[b4$neutral] == 0.5) &&
     all(b4$p_seed[b4$game_type %in% c("WC", "CON")] == mean(p0$home_score > p0$away_score)) && all(b4$p_seed[b4$game_type == "SB"] == 0.5) && all(is.na(b4$p_seed[!b4$postseason])))
ok("JFS-07 no earlier season stops the baseline", inherits(try(jfs_prior_home_share(m, sch, 2002, rep(TRUE, nrow(sch))), silent = TRUE), "try-error"))
tie <- base$home_score == base$away_score
ok("JFS-08 ties have no outcome, the winner is the higher score", any(tie) && all(is.na(base$y[tie])) && all(base$y[!tie] == (base$home_score > base$away_score)[!tie]))
kc <- base$game_id %in% base$game_id[base$season == 2003 & base$week == 3 & (base$home_team == "KC" | base$away_team == "KC")]
ok("JFS-09 the quarterback adjustment is found and taken out", identical(which(base$qb_shift != 0), which(kc)) && base$p_no_qb[kc] != base$p[kc] && isTRUE(all.equal(base$p_no_qb[!kc], base$p[!kc])))

# Ranges.
n <- 4000; post <- rep(c(TRUE, FALSE), c(1000, 3000)); x <- rnorm(n, ifelse(post, 0.5, 0)); id <- seq_len(n)
i <- jfs_gap(x, post, id, 2000, 1, .95); se <- sqrt(var(x[post]) / 1000 + var(x[!post]) / 3000)
ok("JFS-10 the two-group range matches the textbook one", isTRUE(all.equal(i$estimate, mean(x[post]) - mean(x[!post]))) && abs(i$lo - (i$estimate - 1.96 * se)) < .01 && abs(i$hi - (i$estimate + 1.96 * se)) < .01)
bl <- rep(1:200, each = 20)[sample(n)]; z <- x + rnorm(200)[bl]
w1 <- jfs_gap(z, post, id, 1000, 1, .95)
bl2 <- ifelse(post, bl, bl + 200); w2 <- jfs_gap(z, post, bl2, 1000, 1, .95)
ok("JFS-11 blocks that move together widen it", (w2$hi - w2$lo) > 1.2 * (w1$hi - w1$lo) && w2$n_blocks == length(unique(bl2)))
ok("JFS-12 a group missing from a resample stops", inherits(try(jfs_gap(1:4 / 4, c(TRUE, FALSE, FALSE, FALSE), 1:4, 200, 1, .95), silent = TRUE), "try-error"))

# Calibration.
p <- runif(6000, .1, .9); y <- rbinom(6000, 1, p); half2 <- rep(c(TRUE, FALSE), 3000)
q <- ifelse(half2, plogis(2 * qlogis(p)), p)   # planted: the first group's forecasts are twice as bold
k <- jfs_calibration(q, y, half2, seq_along(p), 200, 1, .95); at <- function(g, f) k[k$group == g & k$figure == f, ]
ok("JFS-13 right chances give slope 1, chances twice as bold give one half", abs(at("regular", "slope")$estimate - 1) < .12 && abs(at("postseason", "slope")$estimate - .5) < .08 && at("difference", "slope")$hi < 0)
g1 <- unname(coef(glm(y[half2] ~ qlogis(q[half2]), family = binomial())))
ok("JFS-14 the line equals glm()", isTRUE(all.equal(c(at("postseason", "intercept")$estimate, at("postseason", "slope")$estimate), g1, tolerance = 1e-6)))
ok("JFS-15 the own-expectation score is near zero for right chances, above it for bold ones", abs(mean(jfs_own(p, y))) < .01 && mean(jfs_own(q, y)[half2]) > .01)
bb <- jfs_bins(p, y, 5)
ok("JFS-16 groups hold every game", sum(bb$games) == 6000 && sum(bb$home_won) == sum(y) && all(diff(bb$forecast) > 0))

# Seeds: the last-placed club listed at home against the first must be caught.
real <- names(m$NFL_DIVISIONS); set.seed(1)
full <- do.call(rbind, lapply(1:16, function(w) { v <- sample(real); data.frame(game_id = paste(w, v[1:16]), season = 2010, game_type = "REG", home_team = v[1:16], away_team = v[17:32],
  home_score = match(v[17:32], real), away_score = match(v[1:16], real)) }))   # earlier in the list = always wins
conf <- sub(" .*", "", m$NFL_DIVISIONS); afc <- real[conf == "AFC"]
po <- data.frame(game_id = c("good", "bad"), season = 2010, game_type = "WC", postseason = TRUE, home_team = afc[c(1, 16)], away_team = afc[c(16, 1)])
top <- jfs_seed_check(root_dir, m, full, rbind(po, transform(po[1, ], game_id = "sb", game_type = "SB")))
seen <- jfs_seed_check(root_dir, m, full, transform(po, away_team = c(NA, afc[1])))
ok("JFS-17 the seed check leaves out the Super Bowl and catches a listing the wrong way round", nrow(top) == 2 && !top$agrees[top$game_id == "bad"] && !any(seen$agrees))
ok("JFS-18 and the first club is a high seed", top$home_seed[top$game_id == "good"] <= 4)
cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
