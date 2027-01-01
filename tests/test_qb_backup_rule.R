# Tests for R/qb_backup_rule.R (synthetic data only).
source("R/qb_backup_rule.R"); suppressPackageStartupMessages(library(dplyr)); source("tools/qb_injury_features.R")
stopifnot(QBR_PENALTY_PTS == 1.6, QBR_SMALLEST_BRIER == 0.0002)
stopifnot(qbr_step(TRUE, FALSE) == -1.6, qbr_step(FALSE, TRUE) == 1.6, qbr_step(TRUE, TRUE) == 0, qbr_step(NA, TRUE) == 1.6)
stopifnot(all.equal(qbr_prob(3, 1.6, 1.6, 12.6), pnorm(3 / 12.6)), all.equal(qbr_prob(1.6, 1.6, 0, 12.6), 0.5))
stopifnot(all.equal(qbr_brier(0.7, 1), 0.09), all.equal(qbr_logloss(0.5, 0), log(2)))
dc <- data.frame(team = "A", pos_abb = c("QB", "QB", "QB", "QB", "RB"), pos_rank = c(1, 1, 1, 2, 1), gsis_id = c("x", "y", "y", "x", "x"))
stopifnot(qbr_established(dc)[["A"]] == "y")
# look-ahead: changing later weeks' starters leaves earlier flags alone, and does move later ones
st <- data.frame(season = 2026L, week = 1:8, team = "A", gsis_id = c("p", "p", "q", "p", "q", "q", "q", "q"))
a <- compute_qb_backup_flags(st); st2 <- st; st2$gsis_id[6:8] <- "z"; b <- compute_qb_backup_flags(st2)
stopifnot(identical(a$qb_backup_started[1:5], b$qb_backup_started[1:5]), !identical(a$primary_qb_asof[8], NA_character_), identical(a$qb_backup_started[2:5], c(FALSE, TRUE, FALSE, TRUE)))
# weights: a constant has a zero-width interval; the planted shift is found; team weights are the product of draws
g <- expand.grid(week = 1:12, k = 1:16); g$home_team <- paste0("T", g$k); g$away_team <- paste0("T", 16 + (g$k + g$week) %% 16 + 1)
set.seed(1); for (bl in QBR_BLOCKS) { w <- qbr_weights(g, bl, 300); stopifnot(nrow(w) == nrow(g), all(abs(qbr_ci(rep(2, nrow(g)), w) - 2) < 1e-12)) }
x <- rnorm(nrow(g), -0.01, 0.01)
stopifnot(qbr_verdict(lapply(QBR_BLOCKS, function(b) qbr_ci(x, qbr_weights(g, b, 300))), 0.0002) == "better")
stopifnot(qbr_verdict(list(c(-1, 1), c(-2, 1)), 0.1) == "cannot be told apart", qbr_verdict(list(c(-1, 1), c(1, 2)), 0.1) == "cannot be told apart (checks disagree)",
  qbr_verdict(list(c(0.05, 1), c(1, 2)), 0.1) == "worse, by less than the difference that matters")
cat("qb_backup_rule tests passed\n")
