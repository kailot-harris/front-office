# Run from the repo root: Rscript tests/test_overconfidence.R   (synthetic data only; no real result is read)
source("tools/overconfidence_lib.R")
ok <- function(x, msg) { if (!isTRUE(x)) stop("FAIL: ", msg); cat("ok  ", msg, "\n") }
stops <- function(e) inherits(try(e, silent = TRUE), "try-error")
set.seed(637)
# six made-up seasons: 30 teams, 1,230 games over 170 days, forecast logit x, true logit slope(t) * x
fake <- function(slope = function(t) 1, seasons = 2019:2024) do.call(rbind, lapply(seasons, function(s) {
  n <- 1230; h <- sample(30, n, TRUE); a <- (h + sample(29, n, TRUE) - 1) %% 30 + 1; r <- rnorm(30, 0, .7)
  day <- sort(sample(0:169, n, TRUE)); x <- .26 + r[h] - r[a]
  data.frame(season = s, game_id = paste(s, seq_len(n)), game_date = as.Date(sprintf("%d-10-20", s - 1)) + day, home = paste0("T", h), away = paste0("T", a),
             p = plogis(x), y = rbinom(n, 1, plogis(slope(day / 30) * x)), cup_final = FALSE) }))
honest <- oc_prepare(fake()); hot <- oc_prepare(fake(function(t) .7)); fade <- oc_prepare(fake(function(t) 1.2 - .15 * t))

ok(abs(oc_slope(honest) - 1) < .1, "an honest forecast has a slope near 1")
ok(abs(oc_slope(hot) - .7) < .1, "planted overconfidence is recovered")
W <- lapply(OC_BLOCKS, function(b) oc_weights(hot, b, 200))
ok(all(vapply(names(W), function(b) oc_interval(hot, oc_slope, W[[b]])[["hi"]] < 1, NA)), "planted overconfidence: both intervals are below 1")
wf <- lapply(OC_BLOCKS, function(b) oc_weights(fade, b, 200))
ok(oc_slope_change(fade) < -.08 && all(vapply(names(wf), function(b) oc_interval(fade, oc_slope_change, wf[[b]])[["hi"]] < 0, NA)), "a planted fade through the season is found")
ok(oc_excess_change(fade) > 0, "excess log-loss grows under a planted fade")
ok(abs(oc_excess_change(honest)) < .01, "excess log-loss is flat for an honest forecast")

# blocks
z <- hot[1:3, ]; z$home <- c("A", "B", "C"); z$away <- c("B", "C", "A"); z$season <- 2019
w <- oc_weights(z, "team_season", 400)
ok(attr(w, "k") == 3 && all(w[1, ] * w[2, ] * w[3, ] == (w[1, ] * w[2, ] * w[3, ])), "three teams make three team-season blocks")
ok(any(w[1, ] == 0 & w[2, ] == 0) && !any(w[1, ] > 0 & w[2, ] > 0 & w[3, ] == 0), "a game counts only when both its teams are drawn")
wk <- oc_weights(hot, "week", 5); i <- which(hot$week == hot$week[1])
ok(all(apply(wk[i, ], 2, function(v) length(unique(v)) == 1)), "a week is drawn whole")
ok(length(unique(hot$week)) == attr(wk, "k") && !any(tapply(hot$season, hot$week, function(s) length(unique(s))) > 1), "weeks never cross seasons")

# early games and dates
e <- oc_prepare(fake(seasons = 2019)); cnt <- vapply(seq_len(nrow(e)), function(i) { b <- e$game_date < e$game_date[i]
  min(sum(b & (e$home == e$home[i] | e$away == e$home[i])), sum(b & (e$home == e$away[i] | e$away == e$away[i]))) }, 0)
ok(identical(as.integer(e$min_played), as.integer(cnt)), "games played before the date are counted by hand the same way")

# guards
ok(stops(oc_prepare(fake(seasons = 2025))), "a holdout season stops the scorer")
b <- fake(seasons = 2019); b$p[1] <- NA; ok(stops(oc_prepare(b)), "a missing forecast stops the scorer")
b <- fake(seasons = 2019); b$game_id[2] <- b$game_id[1]; ok(stops(oc_prepare(b)), "a repeated game stops the scorer")

# joining forecasts to results
f <- data.frame(game_id = c("1", "2", "2"), game_date = as.Date(c("2019-01-01", "2019-01-03", "2019-01-03")), season = 2019, predicted_home_win_prob = c(.6, .55, .7),
                as_of = as.Date(c("2019-01-01", "2019-01-01", "2019-01-03")), weekly_run = c(TRUE, TRUE, FALSE))
s <- data.frame(game_id = 1:2, game_date = as.Date(c("2019-01-01", "2019-01-03")), home_abbreviation = "A", away_abbreviation = "B", home_score = c(100, 90), away_score = c(90, 100), type_abbreviation = "STD")
ok(identical(oc_join(f, s, "daily")$p, c(.6, .7)), "daily uses the forecast made on the day")
ok(identical(oc_join(f, s, "weekly")$p, c(.6, .55)), "weekly uses the forecast made at the start of the week")
ok(identical(oc_join(f, s, "daily")$y, c(1L, 0L)), "results come from the final score")
ok(stops(oc_join(f[1, ], s, "daily")), "a scheduled game with no forecast stops")
s2 <- s; s2$home_score[1] <- NA; ok(stops(oc_join(f, s2, "daily")), "a game with no score stops")

# decision
v <- function(a, b) oc_gate(data.frame(block = c("week", "team_season"), lo = .5, hi = c(a, b)))
ok(v(.95, .99) == "go on" && v(.95, 1.01) == "stop" && v(1, .9) == "stop", "the gate needs both intervals below 1")
# verdict words (null, smallest difference, all pre-set checks and blocks)
r <- function(lo, hi) data.frame(lo = lo, hi = hi)
ok(oc_verdict(r(c(.6, .7), c(.8, .84)), 1, .15) == "below", "all intervals beyond the smallest difference")
ok(oc_verdict(r(c(.6, .7), c(.8, .9)), 1, .15) == "below, by less than the difference that matters", "near end inside the smallest difference")
ok(oc_verdict(r(c(.6, .9), c(.8, 1.1)), 1, .15) == "cannot be told apart (checks disagree)", "checks disagree")
ok(oc_verdict(r(c(.9, .9), c(1.0004, 1.1)), 1, .15) == "cannot be told apart", "an end that rounds to the null touches it")
ok(oc_verdict(r(c(1.2, 1.3), c(1.4, 1.5)), 1, .15) == "above", "the other side")

# the whole scorer on made-up seasons
s <- oc_score(hot, hot, n_boot = 60)
ok(s$gate == "go on" && grepl("^below", s$verdict$slope), "planted overconfidence goes through the whole scorer")
ok(setequal(unique(s$intervals$check), OC_CHECKS), "every pre-set check is run")
ok(all(table(s$intervals$check, s$intervals$stat) == 2), "every check has both block choices")
h <- oc_score(honest, honest, n_boot = 60); ok(h$gate == "stop", "an honest forecast stops at the gate")
ok(nrow(s$by_season) == 6 && nrow(s$parts) == 7, "season and part tables are complete")
later <- hot; later$y[later$season == 2024] <- 1 - later$y[later$season == 2024]; l <- oc_score(later, later, n_boot = 60)
pick <- function(z) z$intervals$est[z$intervals$check == "without 2023-24"]
ok(identical(pick(l), pick(s)) && !identical(l$by_season$slope[6], s$by_season$slope[6]), "a left-out season does not touch the figure without it")
cat("all passed\n")
