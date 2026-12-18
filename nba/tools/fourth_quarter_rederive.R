# Second derivation of the fourth-quarter study's headline numbers (NBA_analytics#556).
# Independent code path: reads the per-season team-game tables written by
# tools/fourth_quarter_study.R (cache/q4/tg_<season>.rds) and recomputes, with
# tapply only (no helper from the study script), the league fourth-quarter points
# per possession and the all-games net split-half correlations on fit seasons.
# Usage: Rscript tools/fourth_quarter_rederive.R
suppressWarnings(suppressMessages(library(jsonlite)))
rules <- fromJSON("docs/research/fourth_quarter_rules.json")
fit <- as.integer(rules$seasons$usable_fit)
tg <- do.call(rbind, lapply(fit, function(s) readRDS(sprintf("cache/q4/tg_%d.rds", s))$tg))
tg <- tg[tg$season_type == 2L, ]
cat(sprintf("league Q4 ppp (main rule): %.4f from %d points / %d possessions\n",
            sum(tg$off_pts_q4_main) / sum(tg$off_poss_q4_main), sum(tg$off_pts_q4_main), sum(tg$off_poss_q4_main)))
cat(sprintf("league Q1-3 ppp: %.4f\n", sum(tg$off_pts_q13) / sum(tg$off_poss_q13)))
tg <- tg[order(tg$season, tg$team, as.numeric(tg$game_date), tg$game_id), ]
u <- paste(tg$season, tg$team)
k <- unlist(tapply(seq_along(u), factor(u, unique(u)), function(i) seq_along(i)))
n <- as.vector(table(factor(u, unique(u)))[u])
for (sp in c("date", "oddeven")) {
  h <- if (sp == "date") ifelse(k <= n / 2, "A", "B") else ifelse(k %% 2 == 1, "A", "B")
  f <- function(p, q) tapply(p, list(u, h), sum) / tapply(q, list(u, h), sum)
  net <- f(tg$off_pts_q4_main, tg$off_poss_q4_main) - f(tg$def_pts_q4_main, tg$def_poss_q4_main)
  n13 <- f(tg$off_pts_q13, tg$off_poss_q13) - f(tg$def_pts_q13, tg$def_poss_q13)
  cat(sprintf("%-8s Q4 net r = %.4f (%d team-seasons); Q1-3 net r = %.4f\n", sp,
              cor(net[, "A"], net[, "B"]), nrow(net), cor(n13[, "A"], n13[, "B"])))
}
