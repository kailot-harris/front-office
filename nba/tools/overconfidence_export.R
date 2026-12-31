# Raw forecast rows to CSV for the Python second derivation. No scoring code is used here.
# Rscript tools/overconfidence_export.R <backtest folder> <out.csv>
a <- commandArgs(TRUE)
f <- list.files(file.path(a[1], "seasons"), "^\\d{4}-\\d{2}-\\d{2}\\.rds$", recursive = TRUE, full.names = TRUE)
f <- f[grepl("season_(2019|202[0-4])/", f)]
write.csv(do.call(rbind, lapply(f, function(z) readRDS(z)$forecasts[, c("game_id", "game_date", "season", "home_team", "away_team", "predicted_home_win_prob", "as_of", "weekly_run")])), a[2], row.names = FALSE)
