# Synthetic tests for R/arena_effect.R (NBA_analytics#626). Reads no real data.
source("R/defensive_onoff.R"); source("R/team_shot_defence.R"); source("R/arena_effect.R")
ok <- function(x, what) { if (!isTRUE(x)) stop("FAILED: ", what); cat("ok  ", what, "\n") }

# A league of 30 teams: each defence has a true effect on opponents' rim share
# (sd_team), each building a recording effect on both teams' (sd_arena).
sim <- function(sd_team, sd_arena, seasons = 1:4, shots = 88) {
  out <- list()
  for (y in seasons) { T <- 101:130; def <- setNames(rnorm(30, 0, sd_team), T); bld <- setNames(rnorm(30, 0, sd_arena), T)
    g <- expand.grid(home = T, away = T); g <- g[g$home != g$away, ]; g <- rbind(g, g[sample(nrow(g), 360), ])
    g <- g[sample(nrow(g)), ]; g$g <- seq_len(nrow(g)); g$date <- as.Date("2000-10-20") + g$g %/% 8
    for (s in c("home", "away")) { off <- g[[s]]; de <- g[[setdiff(c("home", "away"), s)]]
      p <- pmin(pmax(0.25 + def[as.character(de)] + bld[as.character(g$home)], .02), .6); n <- rpois(nrow(g), shots)
      att <- matrix(0, nrow(g), 5, dimnames = list(NULL, AE_ZONES)); att[, 1] <- rbinom(nrow(g), n, p)
      rest <- t(mapply(function(k) rmultinom(1, k, c(.25, .2, .15, .4)), n - att[, 1])); att[, 2:5] <- rest
      d <- data.frame(season = y, g = as.character(g$g), date = g$date, off = as.character(off), def = as.character(de), home = as.character(g$home))
      d$att <- att; d$made <- matrix(rbinom(length(att), att, rep(c(.65, .43, .41, .38, .35), each = nrow(att))), nrow(att), dimnames = list(NULL, AE_ZONES))
      out[[length(out) + 1]] <- d } }
  do.call(rbind, out) }

set.seed(626)
a <- ae_team_seasons(sim(.02, .03), "share_rim"); sa <- ae_stats(a); print(round(sa, 2))
ok(nrow(a) == 120, "one row per team-season")
ok(sa["diff"] < -.2, "planted building effect: home/road agreement falls well below odd/even")
ok(sa["r_gap"] > .6, "planted building effect: own and opponents' gaps agree")
ok(sa["adj_gain"] > .15, "planted building effect: subtracting the own gap raises home/road agreement")
n <- ae_team_seasons(sim(.02, 0), "share_rim"); sn <- ae_stats(n); print(round(sn, 2))
ok(abs(sn["diff"]) < .15, "no building effect: the two agreements match (negative control)")
ok(abs(sn["r_gap"]) < .25, "no building effect: gaps do not agree (negative control)")
ok(sn["shrink"] < .5, "no building effect: the adjustment shrinks towards nothing")
b <- ae_boot(a, a$team, 200); ci <- ae_ci(b)
ok(ci["diff", 1] <= sa["diff"] && ci["diff", 2] >= sa["diff"], "bootstrap interval holds the point figure")
x <- sim(.02, .03, 1); m <- ae_measure(x, "xefg"); lg <- (sum(x$made[, 1:3]) + 1.5 * sum(x$made[, 4:5])) / sum(x$att)
ok(abs(sum(m$num) / sum(m$den) - lg) < 1e-12, "xefg averages to the league's effective field-goal percentage")
ok(identical(ae_shot_value(c(3, NA, NA, NA, NA, 0), c(0, 3, 2, 0, 0, 0), c(FALSE, TRUE, TRUE, FALSE, FALSE, FALSE),
   c("x", "x", "three point", "misses 26-foot three point jumper", NA, "misses layup"),
   rep(0, 6), rep(10, 6)), c(3, 3, 2, 3, NA, 2)), "shot value order: recorded, make's points, text")
ok(identical(ae_shot_value(rep(NA, 4), rep(0, 4), rep(FALSE, 4), rep("misses 24-foot", 4), c(0, 0, -220, -210), c(240, 230, 0, 0)), c(3, 2, 3, 2)), "shot value from location: arc and corner")
ok(ae_verdict(rbind(c(-.5, -.2), c(-.4, -.15)), .1) == "worse", "verdict: worse")
ok(ae_verdict(rbind(c(-.5, -.2), c(-.4, -.05)), .1) == "worse, by less than the difference that matters", "verdict: worse, small")
ok(ae_verdict(rbind(c(-.5, -.2), c(-.4, .05)), .1) == "cannot be told apart (checks disagree)", "verdict: checks disagree")
ok(ae_verdict(rbind(c(-.5, .004), c(-.4, .05)), .1) == "cannot be told apart", "verdict: nothing")
source("tests/arena_effect_synthetic.R")
y <- ae_synth_season(2026); e <- ae_shots_espn(y$espn, 2026); w <- ae_shots_nba(y$nba, 2026, e); mt <- attr(w, "match")
ok(nrow(e) == nrow(y$espn) && length(unique(e$home)) == 30, "ESPN format: every synthetic shot kept")
ok(mt[["matched"]] > .9 * mt[["games"]], "NBA Stats format: over nine in ten games matched")
key <- function(d) { t <- table(paste(d$g, d$off, d$home, d$zone)); t[order(names(t))] }
ok(identical(key(w), key(e[e$g %in% w$g, ])), "NBA Stats format: matched games give the same team, building and zone counts")
bad <- y$nba; bad$shot_result <- sample(bad$shot_result)
ok(inherits(try(ae_shots_nba(bad, 2026, e), silent = TRUE), "try-error"), "scrambled results: the match refuses (planted error)")
j <- join_shots_to_stints(rim_shift_opponent_shots(y$espn), y$stints); pg <- player_game_onoff(j); gi <- unique(pg$game_id)
c0 <- ae_player_shift_change(pg, setNames(rep(.05, length(gi)), gi))
ok(max(abs(c0$change)) < 1e-12, "player change: the same effect in every game moves nobody")
hand <- data.frame(game_id = c("1", "2"), player_id = "a", on_all = c(30, 10), off_all = c(10, 30), on_att_rim = c(9, 2), off_att_rim = c(2, 6))
h <- ae_player_shift_change(hand, c("1" = .04, "2" = 0))
ok(abs(h$change - (.03 - .01)) < 1e-12 && abs(h$shift - (11 / 40 - 8 / 40)) < 1e-12, "player change: hand-worked example")
cat("ALL ARENA EFFECT TESTS PASSED\n")
