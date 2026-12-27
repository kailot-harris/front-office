# ==============================================================================
# tools/arena_shot_location_rederive.R - second path for the headline figures (#627)
# Shares only readRDS() and the data files with the study: no function from
# R/arena_shot_location.R is called. Shot table, zones, fit (lm) and pooling are
# written again here, in raw feed units. Run under the compute lock.
# ==============================================================================
library(jsonlite); source("R/atomic_write.R")
OUT <- "docs/research/arena_shot_location"; res <- fromJSON(paste0(OUT, "_study_results.json"))
seasons <- res$settings$main_seasons; long <- read.csv(paste0(OUT, "_arena_seasons.csv"))
one <- function(s) {
  d <- as.data.frame(readRDS(if (s >= 2026) sprintf("cache/arena627/nba_pbp_%d.rds", s) else sprintf("cache/arena627/q4/pbp_%d.rds", s)))
  d <- d[which(d$season_type == 2 & d$home_team_id <= 30 & d$away_team_id <= 30 & d$home_team_id >= 1 & d$away_team_id >= 1), ]
  d <- d[which(d$shooting_play & !startsWith(d$type_text, "Free Throw") & !grepl("Free Throw", d$type_text) & !is.na(d$coordinate_x_raw) & !is.na(d$coordinate_y_raw)), ]
  d <- d[!(d$coordinate_y_raw == -8 & d$coordinate_x_raw == 25) & !is.na(d$team_id), ]   # stand-in location; no team recorded
  X <- d$coordinate_x_raw - 25; Y <- d$coordinate_y_raw - 1.25; r2 <- X^2 + Y^2
  d$rim <- r2 <= 16; d$short <- r2 > 16 & r2 <= 81 & X > -8 & X < 8 & Y < 14.25; d$n <- 1
  g <- aggregate(cbind(rim, short, n) ~ game_id + team_id + home_team_id + away_team_id, d, sum)
  g$opp <- ifelse(g$team_id == g$home_team_id, g$away_team_id, g$home_team_id); g$side <- as.integer(g$team_id == g$home_team_id)
  out <- lapply(c("rim", "short"), function(m) {
    g$y <- 100 * g[[m]] / g$n
    H <- model.matrix(~ factor(home_team_id) - 1, g); g$HU <- H * g$side; g$HV <- H * (1 - g$side)     # full dummies; lm() drops one of each
    b <- coef(lm(y ~ side + factor(team_id) + factor(opp) + HU + HV, g, weights = n)); b[is.na(b)] <- 0
    u <- b[startsWith(names(b), "HU")]; v <- b[startsWith(names(b), "HV")]
    # raw view, no model: opponents' and own share at home minus away
    sh <- function(k) 100 * tapply(g[[m]][k], g$who[k], sum) / tapply(g$n[k], g$who[k], sum)
    g$who <- g$team_id; own <- sh(g$side == 1) - sh(g$side == 0); g$who <- g$opp; opp <- sh(g$side == 0) - sh(g$side == 1)
    data.frame(season = s, team = 1:30, u = u - mean(u), v = v - mean(v), own = own - mean(own), opp = opp - mean(opp)) })
  list(rim = out[[1]], short = out[[2]], games = length(unique(g$game_id)), shots = nrow(d))
}
r <- lapply(seasons, one); rim <- do.call(rbind, lapply(r, `[[`, "rim")); short <- do.call(rbind, lapply(r, `[[`, "short"))
sdx <- function(a, b, n = length(seasons)) { cv <- mean(vapply(split(data.frame(a, b), rim$season), function(z) cov(z$a, z$b), 0)); sign(cv) * sqrt(abs(cv)) }
wide <- function(d) matrix((d$u + d$v) / 2, 30)
lagr <- function(M, L) { a <- b <- NULL; for (i in seq_along(seasons)) { j <- match(seasons[i] + L, seasons); if (!is.na(j)) { a <- c(a, M[, i]); b <- c(b, M[, j]) } }; cor(a, b) }
R <- res$results; new <- c(shared_sd_rim = sdx(rim$u, rim$v), shared_sd_short_lane = sdx(short$u, short$v), home_visitor_r_rim = cor(rim$u, rim$v), lag1_r_rim = lagr(wide(rim), 1), lag5_r_rim = lagr(wide(rim), 5),
  trade_short_per_rim = (cov(rim$u, short$v) + cov(rim$v, short$u)) / (2 * cov(rim$u, rim$v)), games = sum(sapply(r, `[[`, "games")), shots = sum(sapply(r, `[[`, "shots")))
old <- c(R$measures$rim$shared_sd$est, R$measures$short_lane$shared_sd$est, R$measures$rim$home_visitor_r$est, R$lags$lag1$est, R$lags$lag5$est, R$trade$rim$short_lane$est, res$quality$totals$games, res$quality$totals$shots)
tab <- data.frame(figure = names(new), study = old, second_path = unname(new), difference = unname(new) - old)
a <- long[long$measure == "rim" & long$season %in% seasons, ]; mx <- max(abs(a$home_shots - rim$u), abs(a$visitor_shots - rim$v))
print(tab); cat("largest arena-season difference:", mx, "\n")
planted <- abs(sdx(rim$u + 1 * (rim$team == 1), rim$v + 1 * (rim$team == 1)) - old[1]) > 5e-4          # a planted one-point error must be seen
ok <- all(abs(tab$difference) < 5e-4) && mx < 5e-3 && planted
write_json_atomic(list(table = tab, max_arena_difference = mx, planted_error_seen = planted, agree = ok, checked = nrow(tab),
  raw_home_minus_road = list(shared_sd_rim = sdx(rim$own, rim$opp), r = cor(rim$own, rim$opp))), paste0(OUT, "_rederive.json"), auto_unbox = TRUE, digits = 5, pretty = TRUE)
if (!ok) stop("second path disagrees"); cat("PASS\n")
