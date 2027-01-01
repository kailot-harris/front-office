# ==============================================================================
# tests/test_live_wp_playoffs_lookahead.R - study of the live win chance on playoff games
# (NFL_analytics#516). Runs the study's own functions on made-up seasons. No real play is read.
#   1. no season's own results, no later results and no playoff results reach a chance
#   2. the test catches a fold that lets the scored season in; the guard stops it too
#   3. sums, ranges, pass mark and constants
# Run: Rscript tests/test_live_wp_playoffs_lookahead.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond) { cat(sprintf("[%s] %s\n", if (isTRUE(cond)) "PASS" else "FAIL", label)); if (!isTRUE(cond)) failures <<- failures + 1L }
if (!file.exists("config.R")) setwd("..")
suppressPackageStartupMessages(library(jsonlite))
source("R/live_wp_playoffs.R"); lwp_source()
rules <- fromJSON("docs/research/live_wp_playoffs_rules.json")

# ---- made-up seasons: 30 regular and 6 playoff games a year, 60 plays each ----
first <- 2003L; seasons <- 2003:2010; scored <- 2008:2010
set.seed(1)
make_season <- function(s) {
  n <- 36; post <- seq_len(n) > 30; id <- sprintf("%d_%02d_AAA_BBB", s, seq_len(n))
  margin <- rnorm(n, 1, 5); k <- 60
  one <- function(i) {
    sec <- sort(sample(0:3600, k), decreasing = TRUE); path <- round(cumsum(rnorm(k, margin[i] / k, 1.6)))
    res <- path[k] + sample(c(-3, 3), 1); if (res == 0) res <- 3
    q <- pmin(4, 5 - ceiling(pmax(sec, 1) / 900)); home <- runif(k) < 0.5
    clock <- sec - (4 - q) * 900
    if (i %% 5 == 0) { q[55:k] <- 5; clock[55:k] <- sort(sample(0:600, 6), decreasing = TRUE) }   # overtime, as the real fits have
    down <- sample(1:4, k, TRUE); yl <- sample(1:99, k, TRUE); togo <- sample(1:20, k, TRUE)
    data.frame(game_id = id[i], play_id = seq_len(k), season = s, week = i, season_type = if (post[i]) "POST" else "REG", home_team = "BBB",
               posteam = ifelse(home, "BBB", "AAA"), down = down, ydstogo = togo, yardline_100 = yl, score_differential = ifelse(home, path, -path),
               quarter_seconds_remaining = clock, qtr = q, home_timeouts_remaining = sample(0:3, k, TRUE), away_timeouts_remaining = sample(0:3, k, TRUE),
               result = res, ep = 5 - yl / 18 - down / 2 - togo / 20 + rnorm(k, 0, 0.5))
  }
  list(pbp = do.call(rbind, lapply(seq_len(n), one)),
       games = data.frame(game_id = id, margin_forecast = margin, game_type = ifelse(post, "WC", "REG"), neutral = seq_len(n) %in% c(5, 36),
                          home_team_season = paste(s, seq_len(n) %% 12), qb_shift = 0))
}
made <- lapply(seasons, make_season)
games <- do.call(rbind, lapply(made, `[[`, "games"))
build <- function(change = function(p) p) do.call(rbind, lapply(made, function(x) lwp_plays(change(x$pbp), games)))
# The path the study script takes: fit each scored season, then score both groups in regulation.
run <- function(plays) {
  fits <- lapply(scored, function(s) lwp_fit(plays, s, first))
  lwp_score(fits, plays[plays$season %in% scored & plays$period <= 4, ])
}
turn <- function(rows) function(p) { k <- rows(p); p$result[k] <- -p$result[k]; p }
plays <- build(); base <- run(plays)

# ---- 1. look-ahead ----
last <- run(build(turn(function(p) p$season == 2010)))
ok("LWP-01 the last season's results were changed", all(last$y[last$season == 2010] != base$y[base$season == 2010]))
ok("LWP-02 no chance changes when the last scored season's results change", identical(last$p, base$p) && identical(last$b, base$b))
mid <- run(build(turn(function(p) p$season == 2009)))
ok("LWP-03 2009 results leave 2008 and 2009 chances alone", identical(mid$p[mid$season <= 2009], base$p[base$season <= 2009]))
ok("LWP-04 2009 regular-season results do reach 2010 chances", max(abs(mid$p - base$p)[base$season == 2010]) > 1e-4)
post <- run(build(turn(function(p) p$season_type == "POST")))
ok("LWP-05 no playoff result reaches any chance", identical(post$p, base$p))

# ---- 2. planted fault ----
fits_for <- function(s) tryCatch({ lwp_fit(plays, s, first); "ran" }, error = conditionMessage)
real_rows <- lwp_train_rows; real_guard <- lwp_guard
lwp_train_rows <- function(plays, season, first) which(!plays$post & plays$season >= first & plays$season <= season)
ok("LWP-06 the guard stops a fold that holds the scored season", grepl("2010 or later is in training", fits_for(2010)))
lwp_guard <- function(train, season) NULL
bad0 <- run(plays); bad1 <- run(build(turn(function(p) p$season == 2010)))
ok("LWP-07 with the guard off, LWP-02 fails on that fold", !identical(bad0$p, bad1$p))
lwp_guard <- real_guard
lwp_train_rows <- function(plays, season, first) which(plays$season >= first & plays$season < season)
ok("LWP-08 the guard stops a fold that holds playoff plays", grepl("playoff play is in training", fits_for(2010)))
lwp_train_rows <- real_rows

# ---- 3. sums, ranges, pass mark ----
g <- lwp_game_sums(base)
ok("LWP-09 per-game sums give the per-play means", isTRUE(all.equal(sum(g$logloss_model[g$post]) / sum(g$plays[g$post]), mean(lw_logloss_vec(base$p, base$y)[base$post]))))
# six copies make 18 seasons, as in the study: with three, a resample can miss every kept season
many <- do.call(rbind, lapply(0:5, function(k) { x <- g; x$season <- x$season + 3L * k; x$home_team_season <- paste(k, x$home_team_season); x$game <- paste(k, x$game); x }))
cmp <- lwp_comparisons(many, rules, n_boot = 200)
po <- base$post; d_ll <- lw_logloss_vec(base$p, base$y) - lw_logloss_vec(base$b, base$y)
ok("LWP-10 estimates match a direct calculation", isTRUE(all.equal(c(cmp$playoff_advantage$estimate, cmp$advantage_change$estimate, cmp$own_gap$estimate, cmp$playoff_advantage_brier$estimate),
  c(mean(d_ll[po]), mean(d_ll[po]) - mean(d_ll[!po]), mean(lwp_own(base$p, base$y)[po]) - mean(lwp_own(base$p, base$y)[!po]), lw_brier(base$p[po], base$y[po]) - lw_brier(base$b[po], base$y[po])))))
ok("LWP-11 every block choice meets every check", all(vapply(cmp, function(x) nrow(x$intervals), 0L) == 3 * (3 + 18)) && setequal(cmp$own_gap$intervals$check[1:3], rules$checks[1:3]))
ok("LWP-12 comparisons are the ones in the rules, primary first", identical(names(cmp), c("playoff_advantage", "advantage_change", "own_gap", "playoff_advantage_brier")))
# pass mark: made-up verdicts over the made-up sums
even <- many; even$logloss_model <- even$logloss_baseline - 0.05 * even$plays
dd <- data.frame(p = rep(c(0.2, 0.8), 500), b = 0.5, y = rep(c(rep(0:1, 4), 1, 0), 100)); dd$b <- ifelse(dd$p > 0.5, 0.95, 0.05)
say <- function(adv = "better", change = "cannot be told apart", own = "cannot be told apart", hi = 0.01, sums = even, d = dd)
  lwp_answer(list(playoff_advantage = list(verdict = adv), advantage_change = list(verdict = change, intervals = data.frame(check = "all games", hi = hi)), own_gap = list(verdict = own)), sums, d)$answer
ok("LWP-13 yes when all four hold", say() == "yes")
ok("LWP-14 no comes first", say(own = "worse, by less than the difference that matters") == "no" && say(change = "worse") == "no" && say(adv = "worse") == "no")
flip <- dd; flip[c("p", "b")] <- dd[c("b", "p")]; lost <- even; lost$logloss_model[lost$post] <- lost$logloss_baseline[lost$post] - 0.02 * lost$plays[lost$post]
ok("LWP-15 cannot tell when any one fails", all(c(say(adv = "cannot be told apart"), say(hi = 0.025), say(d = flip), say(sums = lost)) == "cannot tell"))
ok("LWP-16 the pass mark's constants are the rules'", grepl(paste0("below ", LWP_KEPT_HALF, " in every"), rules$pass_mark$yes_needs_all[2], fixed = TRUE) && grepl(paste0(LWP_RECENT_FIRST, "-2025"), rules$pass_mark$yes_needs_all[4], fixed = TRUE))
w <- lwp_plant_wrong_club(base, 4, 516); moved <- unique(w$game_id[w$p != base$p])
ok("LWP-17 the planted wrong-club fault touches four playoff games only", length(moved) == 4 && all(w$post[w$game_id %in% moved]))
bins <- lwp_bins(base$p[po], base[po, ])
ok("LWP-18 the calibration table gives lw_ece()", isTRUE(all.equal(sum(bins$plays / sum(bins$plays) * abs(bins$chance - bins$home_won)), lw_ece(base$p[po], base$y[po]))))
# overtime before 2012: every scored play is tied, so the overtime lead term cannot be fitted
tied <- plays; tied$lead[tied$period > 4] <- 0
old <- lwp_fit(tied, 2010, first); reg <- tied[tied$season == 2010 & tied$period <= 4, ]; other <- old; other$spec$coef[["lead*is_ot"]] <- 99
ok("LWP-19 with tied overtimes only the overtime lead term is set to zero", identical(old$set_to_zero, "lead*is_ot") && old$spec$coef[["lead*is_ot"]] == 0 && !length(lwp_fit(plays, 2010, first)$set_to_zero))
ok("LWP-20 that term moves no regulation chance", identical(lwp_model_chance(old, reg), lwp_model_chance(other, reg)) && !anyNA(lwp_model_chance(old, reg)))
same_margin <- plays; same_margin$pregameMargin <- 0
ok("LWP-21 any other missing coefficient stops the study", inherits(try(lwp_fit(same_margin, 2010, first), silent = TRUE), "try-error"))
if (failures) quit(status = 1)
