# Run from the repo root: Rscript tests/test_overconfidence_fix.R   (made-up seasons only; no real result is read)
source("tools/overconfidence_lib.R"); source("tools/overconfidence_fix_lib.R")
ok <- function(x, msg) { if (!isTRUE(x)) stop("FAIL: ", msg); cat("ok  ", msg, "\n") }
stops <- function(e) inherits(try(e, silent = TRUE), "try-error")
set.seed(637)

# ---- player ratings ----
bx <- function(season, id, n, from, min = 30, pts = 20, pm = 0) data.frame(athlete_id = id, athlete_display_name = paste("P", id), game_id = paste(season, id, seq_len(n)), game_date = as.Date(from) + seq_len(n) - 1,
  season = season, minutes = min, points = pts, rebounds = 5, assists = 4, steals = 1, blocks = 1, turnovers = 2, plus_minus = as.character(pm))
prev <- do.call(rbind, lapply(2017:2019, function(s) do.call(rbind, lapply(1:20, function(i) bx(s, i, 10, sprintf("%d-11-01", s - 1), pts = 10 + i, pm = i - 10)))))
cur <- do.call(rbind, lapply(c(1:20, 99), function(i) bx(2020, i, 20, "2019-10-22", pts = if (i == 1) 40 else 10, pm = if (i == 1) 20 else 0)))
past <- fx_past(prev, 2020); D <- as.Date("2019-11-01")
hand <- function(b, w) { k <- b$athlete_id == 1; v <- function(z) sum(z[k] * w[k]) / sum(b$minutes[k] * w[k]) * 36; v(b$points) }
none <- fx_bpm(past, NULL, D, NA); a <- fx_bpm(past, fx_box(cur), D, 1.5); b <- fx_bpm(past, fx_box(cur), D, 12)
ok(!99 %in% none$id && 99 %in% a$id, "a newcomer gets a rating only from this season's games")
ok(none$bpm[none$id == 1] < a$bpm[a$id == 1] && a$bpm[a$id == 1] < b$bpm[b$id == 1], "a hot start raises the rating, more so with a higher weight")
ok(identical(a$am, b$am), "the weight does not touch minutes")
later <- cur; later$points[later$game_date >= D] <- 99; later$minutes[later$game_date >= D] <- 48
ok(identical(fx_bpm(past, fx_box(later), D, 6), fx_bpm(past, fx_box(cur), D, 6)), "games on or after the forecast date change nothing")
ok(stops(fx_past(rbind(prev, bx(2020, 1, 1, "2019-10-22")), 2020)), "this season's games cannot slip into the earlier seasons")

# against the live formula, written out from the live file
e <- new.env(); suppressPackageStartupMessages(library(dplyr)); fx_live_functions(e)
f <- tempfile(fileext = ".rds"); all <- rbind(prev, cur[cur$game_date < D, ]); saveRDS(all, f)
lv <- fx_live_bpm(e, f, 2020, 6); z <- fx_bpm(past, fx_box(cur), D, 6); i <- match(lv$athlete_id, z$id)
ok(nrow(lv) == nrow(z) && max(abs(lv$bpm - z$bpm[i])) <= .011 && max(abs(lv$avg_min - z$am[i])) < 1e-9, "fast player ratings equal the live function's")
ro <- data.frame(team_name = rep(c("A", "B"), each = 11), player_id = c(1:11, 12:20, 99, 500), player_name = c(paste("P", c(1:20, 99)), "P 3"), position = "G")
r1 <- fx_rate(ro$team_name, ro$player_id, ro$player_name, z)
r2 <- vapply(c("A", "B"), function(t) e$compute_team_live_rating(t, tibble::as_tibble(ro), lv)$net_rating, 0)
ok(max(abs(r1[c("A", "B")] - r2)) <= .02, "fast team ratings equal the live function's, name match included")

# ---- blending ----
W <- FX_WEIGHTS; M <- matrix(round(rnorm(120, 0, 4), 2), 30); M <- round(sweep(M, 2, colMeans(M)), 2)
same <- fx_reblend(M, rep(0, 30)); en <- round(c(M %*% W), 2)
ok(max(abs(same$net - en)) <= .011 && max(abs(same$sd - round(sqrt(c((M - c(M %*% W))^2 %*% W)), 2))) <= .011, "no change in the box-score rating leaves the blend alone")
up <- fx_reblend(M, c(3, rep(0, 29))); ok(abs((up$net[1] - same$net[1]) - .75 * 3 * 29 / 30) < .02, "a 3-point change moves the blend by three quarters of it, less the league mean")

# ---- learning and scoring ----
fake <- function(k = 1, H = 2.4, seasons = 2019:2024) do.call(rbind, lapply(seasons, function(s) {
  n <- 1230; h <- sample(30, n, TRUE); a <- (h + sample(29, n, TRUE) - 1) %% 30 + 1; day <- sort(sample(0:169, n, TRUE))
  A <- matrix(rnorm(120, 0, 5), 30); S <- A[h, ]; T <- A[a, ]; colnames(S) <- paste0("h", 1:4); colnames(T) <- paste0("a", 1:4)
  g <- round(c(S %*% W) - c(T %*% W), 2); q <- round(rnorm(n, 0, .8), 2); sg <- 12.5
  kk <- if (is.function(k)) k(day) else k; y <- rbinom(n, 1, pnorm((kk * g + H + q) / sg))
  d <- data.frame(season = s, game_id = paste(s, seq_len(n)), game_date = as.Date(sprintf("%d-10-20", s - 1)) + day, home = paste0("T", h), away = paste0("T", a), y = y, cup_final = FALSE,
                  home_on = 1, sched = q, gap = g, sigma = sg, dl = 0, p = round(pnorm((g + 2.4 + q) / sg), 4), S, T)
  for (w in FX_UPDATE) { d[[paste0("gap_", w)]] <- if (w == 6) kk * g else g; d[[paste0("sigma_", w)]] <- sg; d[[paste0("dl_", w)]] <- 0 }
  d }))
prep <- function(d) { x <- oc_prepare(d); x$days <- x$t30 * 30; x }
hot <- prep(fake(.5)); hc <- prep(fake(1, H = -1)); fade <- prep(fake(function(t) 1.1 - .006 * t))
s <- fx_learn(hot, 2024, "shrink"); ok(abs(s[["a"]] - .5) < .1 && abs(s[["b"]]) < .0015, "a planted shrink is recovered")
s <- fx_learn(fade, 2024, "shrink"); ok(abs(s[["a"]] - 1.1) < .12 && abs(s[["b"]] + .006) < .0015, "a planted fade through the season is recovered")
ok(abs(fx_learn(hc, 2024, "home")[["home"]] + 1) < .5, "a planted home advantage is recovered")
ok(fx_learn(hot, 2024, "update")[["weight"]] == 6, "the planted best weight is picked")
ok(nrow(FX_GRID) == 1771 && all(abs(rowSums(FX_GRID) - 1) < 1e-9), "1,771 source weightings, each summing to 1")
ok(all(fx_apply(hot[1:5, ], list(a = -1, b = 0), "shrink") == round(pnorm((hot$home_on[1:5] * 2.4 + hot$sched[1:5]) / hot$sigma[1:5]), 4)), "the multiplier never goes below 0")
ok(max(abs(fx_apply(hot, list(home = 2.4), "home") - hot$p)) <= 1e-9, "the current home advantage gives the current forecast")
ok(max(abs(fx_apply(hot, as.list(setNames(W, paste0("w", 1:4))), "reweight", sigma = FALSE) - hot$p)) <= .001, "the current source weights give the current forecast")

# look-ahead, on the function the study script calls
wf <- function(d) lapply(setNames(nm = c(FX_FIXES, "reweight")), function(k) fx_walk(d, d, k))
base <- wf(hot); flip <- function(S) { d <- hot; d$y[d$season == S] <- 1 - d$y[d$season == S]; d$ll <- NULL; wf(prep(d[, setdiff(names(d), c("x", "t30", "week", "min_played", "ll", "excess", "days"))])) }
f24 <- flip(2024); f22 <- flip(2022); early <- hot$season[hot$season >= 2020] <= 2022
ok(all(vapply(names(base), function(k) identical(f24[[k]]$settings, base[[k]]$settings) && identical(f24[[k]]$p, base[[k]]$p), NA)), "changed 2023-24 results alter no setting and no forecast")
ok(all(vapply(names(base), function(k) identical(f22[[k]]$settings[1:3, ], base[[k]]$settings[1:3, ]) && identical(f22[[k]]$p[early], base[[k]]$p[early]), NA)), "changed 2021-22 results alter nothing up to 2021-22")
ok(!identical(f22$shrink$settings[4, ], base$shrink$settings[4, ]), "they do alter what 2022-23 learns, so the test can fail")
ok(identical(base$home$settings$season, 2020:2024) && all(base$home$settings$learned_from == c("2018-19", rep("2018-19 on", 4))), "scoring starts in 2019-20")
bad <- hot; bad$season[1] <- 2025L; ok(stops(fx_learn(bad, 2024, "home")) && stops(fx_walk(bad, bad, "home")), "a holdout season stops learning")
cup <- hot; cup$cup_final[cup$season == 2019][1:200] <- TRUE; ok(!identical(fx_learn(cup, 2020, "home"), fx_learn(hot, 2020, "home")), "Cup finals are left out of learning")

# ---- the bar ----
bar <- function(gain, lo, s1) fx_pass(data.frame(block = c("week", "team_season"), est = gain, lo = lo), slope_fixed = s1, slope_now = .6)
ok(bar(.003, c(.001, .0005), .9) && !bar(.0019, c(.001, .001), .9) && !bar(.003, c(.001, -.0001), .9) && !bar(.003, c(.001, .001), 1.5) && !bar(.003, c(.001, .00004), .9), "gain, both intervals and slope are all needed")
ok(is.na(fx_winner(c(home = FALSE, shrink = FALSE, update = FALSE), c(home = .1, shrink = .1, update = .1))) && fx_winner(c(home = TRUE, shrink = TRUE, update = FALSE), c(home = .003, shrink = .004, update = .009)) == "shrink", "the winner is the largest gain among those that pass")
v <- function(lo, hi) fx_verdict(data.frame(lo = lo, hi = hi))
ok(v(c(.0025, .003), c(.01, .01)) == "better" && v(c(.001, .003), c(.01, .01)) == "better, by less than the difference that matters" && v(c(-.001, .003), c(.01, .01)) == "cannot be told apart (checks disagree)" &&
   v(c(-.001, -.003), c(.01, .01)) == "cannot be told apart" && v(c(-.01, -.01), c(-.003, -.004)) == "worse", "verdict words")
ok(fx_shrink_ok(gain = .01, slope_fixed = 1.1, slope_now = .7, lo = c(.98, .9)) && !fx_shrink_ok(.01, 1.1, .7, c(1.02, .9)) && !fx_shrink_ok(-.01, 1.1, .7, c(.9, .9)) && !fx_shrink_ok(.01, 1.4, .7, c(.9, .9)), "the over-shrinking check needs all three")

# ---- the whole scorer ----
s <- fx_score(hot, hot, n_boot = 60)
ok(s$winner %in% c("shrink", "update") && s$passes[["shrink"]] && !s$passes[["home"]] && is.null(s$backup), "planted overconfidence: the shrink passes, home advantage does not")
ok(setequal(unique(s$intervals$check), FX_CHECKS) && all(table(s$intervals$check, s$intervals$fix, s$intervals$stat) == 2), "every pre-set check, fix and block is run")
ok(identical(s$over_shrinking$result, "passes"), "the over-shrinking check runs on the winner")
honest <- prep(fake(1)); h <- fx_score(honest, honest, n_boot = 60)
ok(h$winner == "none" && !is.null(h$backup) && h$answer == "no fix found", "an honest forecast: no fix found, after the backup was tried once")
cat("all passed\n")
