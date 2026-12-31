# Coverage and power of three team-season resampling weights and week blocks.
# Uses real schedules (dates, teams) only; forecasts and outcomes are simulated. No real result is read.
suppressPackageStartupMessages(library(arrow)); source("tools/season_rebuild_lib.R"); set.seed(637)
D <- Sys.getenv("BT637_DATA"); stopifnot(nzchar(D)) # folder holding schedule/
g <- do.call(rbind, lapply(2019:2024, function(s) {
  x <- as.data.frame(read_parquet(file.path(D, "schedule", sprintf("nba_schedule_%d.parquet", s))))
  x <- sr_season_games(sr_regular(x), s)
  data.frame(s = s, d = as.Date(x$game_date), h = paste(s, x$home_abbreviation), a = paste(s, x$away_abbreviation)) }))
n <- nrow(g); lv <- sort(unique(c(g$h, g$a))); K <- length(lv); ih <- match(g$h, lv); ia <- match(g$a, lv)
wk <- as.integer(factor(paste(g$s, format(g$d, "%G-%V")))); W <- max(wk); B <- 1000
cat("games", n, "team-seasons", K, "weeks", W, "\n")
ct <- function(k) replicate(B, tabulate(sample.int(k, k, TRUE), k))
C <- ct(K); w <- list(week = ct(W)[wk, ], product = C[ih, ] * C[ia, ], sum = (C[ih, ] + C[ia, ]) / 2, between = pmax(C[ih, ] + C[ia, ] - 1, 0))
sw <- lapply(w, colSums)
run <- function(slope, u_sd, R = 300) {
  out <- replicate(R, { t <- rnorm(K, 0, .70); x <- .26 + t[ih] - t[ia]; u <- rnorm(K, 0, u_sd)
    y <- rbinom(n, 1, plogis(slope * x + u[ih] - u[ia])); f <- glm.fit(cbind(1, x), y, family = binomial())
    p <- f$fitted.values; X <- cbind(1, x); I <- crossprod(X * (p * (1 - p)), X) / n
    inf <- as.vector((X * (y - p)) %*% solve(I)[, 2]); b <- f$coefficients[2]
    c(b, unlist(lapply(names(w), function(k) quantile(b + as.vector(crossprod(w[[k]], inf)) / sw[[k]], c(.025, .975), names = FALSE)))) })
  tgt <- mean(out[1, ]); cat(sprintf("slope %.2f u_sd %.2f  mean est %.3f  true sd %.4f\n", slope, u_sd, tgt, sd(out[1, ])))
  for (k in seq_along(w)) { lo <- out[2 * k, ]; hi <- out[2 * k + 1, ]
    cat(sprintf("   %-8s cover %.3f  half-width %.3f  below-1 share %.3f\n", names(w)[k], mean(lo <= tgt & hi >= tgt), mean(hi - lo) / 2, mean(hi < 1))) } }
for (u in c(0, .3)) for (b in c(1, .9, .85)) run(b, u)
