# ==============================================================================
# tools/home_advantage_rederive.R - second derivation of the headline numbers of
# the home-advantage study (NBA_analytics#561). Research only.
#
# 1. The holdout Brier of variants a and c_win, from the saved game table and the
#    frozen settings, with the league term walked by a plain game-by-game loop
#    written here (not ha_elo_league()), and a_shrunk recomputed from the walk-
#    forward ratings with the frozen k.
# 2. Home win share and mean home margin per season from the team box-score cache
#    (a different source), against the play-by-play table.
# Usage: Rscript tools/home_advantage_rederive.R   (after the holdout phase)
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
source("R/home_advantage.R")
OUT <- file.path("docs", "research")
FZ <- fromJSON(file.path(OUT, "home_advantage_frozen.json"), simplifyVector = TRUE)
HR <- fromJSON(file.path(OUT, "home_advantage_holdout_results.json"), simplifyVector = TRUE)
obj <- readRDS(file.path("cache", "ha", "holdout_objects.rds"))
g <- obj$g
g <- g[order(g$game_date, g$game_id), ]
w <- function(n) n / (n + FZ$k_a)
D <- w(g$n_home) * g$rh_a - w(g$n_away) * g$ra_a
h <- FZ$intercept; hc <- numeric(nrow(g)); last_date <- g$game_date[1]; pending <- 0
for (i in seq_len(nrow(g))) {
  if (g$game_date[i] != last_date) { h <- h + pending; pending <- 0; last_date <- g$game_date[i] }
  hc[i] <- h
  if (g$season_type[i] == 2L) pending <- pending + FZ$K_c_win * (g$home_win[i] - 1 / (1 + exp(-(h + FZ$slope * D[i]))))
}
pa <- 1 / (1 + exp(-(FZ$intercept + FZ$slope * D))); pc <- 1 / (1 + exp(-(hc + FZ$slope * D)))
hold <- g$season %in% c(2025L, 2026L) & g$season_type == 2L
mine <- c(a = mean((pa[hold] - g$home_win[hold])^2), c_win = mean((pc[hold] - g$home_win[hold])^2))
sc <- HR$pooled$scores
study <- sapply(names(mine), function(m) sc$brier[sc$set == "holdout_regular_all" & sc$model == m & sc$bootstrap == "game"])
box <- HR$question1$box_cache_second_source; pbp <- HR$question1$by_season
m <- merge(pbp[, c("season", "games", "home_wins", "home_margin")], box[, c("season", "games", "home_wins", "home_margin")],
           by = "season", suffixes = c("_pbp", "_box"))
wilson <- function(x, n, z = 1.96) { p <- x / n; c0 <- p + z^2 / (2 * n); h <- z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2)); (c(c0 - h, c0 + h)) / (1 + z^2 / n) }
bub <- HR$question1$season_2019_20
bub$wilson_lo <- mapply(function(x, n) wilson(x, n)[1], bub$home_wins, bub$games)
bub$wilson_hi <- mapply(function(x, n) wilson(x, n)[2], bub$home_wins, bub$games)
# 3. Question 2: within-season r at 20 home and 20 road games per half, by a plain loop over team-seasons
FR <- fromJSON(file.path(OUT, "home_advantage_study_results.json"), simplifyVector = TRUE)
fo <- readRDS(file.path("cache", "ha", "fit_objects.rds"))$g
fo <- fo[fo$season_type == 2L, ]
A <- c(); B <- c()
for (s in unique(fo$season)) for (t in unique(c(fo$home[fo$season == s], fo$away[fo$season == s]))) {
  h <- fo[fo$season == s & fo$home == t, ]; h <- h[order(h$game_date), ]
  r <- fo[fo$season == s & fo$away == t, ]; r <- r[order(r$game_date), ]
  hm <- h$margin; rm_ <- -r$margin
  ho <- hm[seq(1, length(hm), 2)]; he <- hm[seq(2, length(hm), 2)]
  ro <- rm_[seq(1, length(rm_), 2)]; re <- rm_[seq(2, length(rm_), 2)]
  if (min(length(ho), length(he), length(ro), length(re)) >= 20) {
    A <- c(A, mean(ho[1:20]) - mean(ro[1:20])); B <- c(B, mean(he[1:20]) - mean(re[1:20]))
  }
}
cv <- FR$question2$within_season_curve
q2 <- data.frame(n = 20, units_rederived = length(A), r_rederived = cor(A, B),
                 units_study = cv$units[cv$n == 20], r_study = cv$r[cv$n == 20])
# 4. Question 4: the curve from the ledger, constants read from config.R, plain arithmetic
LEDGER <- Sys.getenv("HA_LEDGER", "")
q4 <- NULL
if (nzchar(LEDGER)) {
  led <- fromJSON(LEDGER, simplifyVector = TRUE)$rows
  q4i <- HR$question4
  led <- led[led$kind == "genuine" & !is.na(led$home_won) & led$game_date <= q4i$last_date, ]
  hca <- ha_read_constant("config.R", "HCA_POINTS"); sig <- ha_read_constant("config.R", "MARGIN_SIGMA")
  hs <- c(0, 1, 2, 2.4, 3)
  br <- sapply(hs, function(H) { p <- pnorm(qnorm(led$home_win_probability) + (H - hca) / sig); mean((p - as.numeric(led$home_won))^2) })
  cs <- q4i$curve[q4i$curve$bootstrap == "game", ]
  q4 <- data.frame(home_points = hs, rows = nrow(led), brier_rederived = br, brier_study = cs$brier[match(hs, round(cs$home_points, 1))],
                   hca_points_config = hca, margin_sigma_config = sig)
}
out <- list(issue = 561L, season_2019_20_wilson = bub, question2_r_at_20 = q2, question4_curve = q4, generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
            holdout_brier = data.frame(model = names(mine), rederived = unname(mine), study = unname(study),
                                       abs_difference = abs(unname(mine) - unname(study))),
            box_vs_play_by_play = m)
write(toJSON(out, auto_unbox = TRUE, digits = 6, pretty = TRUE), file.path(OUT, "home_advantage_rederive.json"))
print(out$holdout_brier); print(m); print(bub); print(q2); print(q4)
