# Raw CSV export of the schedule and the harness's saved probabilities, for tools/qb_backup_history_second.py
# (NFL_analytics#490). Usage: Rscript tools/qb_backup_history_export.R <data folder>; writes x_hist_*.csv there.
d <- commandArgs(TRUE)[1]
s <- as.data.frame(readRDS(file.path(d, "history/schedules_cache.rds")))
s <- s[s$season %in% 2002:2025, c("game_id", "season", "game_type", "week", "home_team", "away_team", "home_score", "away_score", "home_qb_id", "away_qb_id")]
write.csv(s, file.path(d, "x_hist_sch.csv"), row.names = FALSE)
h <- as.data.frame(readRDS(file.path(d, "history/model_comparison_pergame.rds")))
h <- h[h$candidate %in% c("baseline_k3.6", "qb_injury_only", "prod_ridge_elo_2model"), c("candidate", "game_id", "home_win_prob")]
h$home_win_prob <- sprintf("%.12f", h$home_win_prob)
write.csv(h, file.path(d, "x_hist_harness.csv"), row.names = FALSE)
