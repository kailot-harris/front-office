suppressPackageStartupMessages(library(dplyr)); source("tools/matching_check_lib.R"); source("tools/season_rebuild_lib.R")
# Plain copies of the inputs for tools/overconfidence_holdout_second.py. Writes game results, so it refuses to run before the holdout was scored. BT637 = data folder, OUT = output folder.
B <- Sys.getenv("BT637"); O <- Sys.getenv("OUT"); stopifnot(nzchar(B), nzchar(O)); dir.create(O, showWarnings = FALSE)
if (!file.exists("docs/research/overconfidence_holdout_scoring") || !file.exists("docs/research/overconfidence_holdout/results.json")) stop("the holdout has not been scored yet")
bx <- list(); for (y in 2022:2026) { b <- as.data.frame(readRDS(file.path(B, "data/box", sprintf("player_box_%d.rds", y)))); bx[[as.character(y)]] <- b
 write.csv(b[, c("game_id","game_date","season","season_type","team_id","team_name","athlete_id","athlete_display_name","minutes","points","rebounds","assists","steals","blocks","turnovers","plus_minus")], sprintf("%s/box_%d.csv", O, y), row.names = FALSE) }
for (SE in 2025:2026) { s <- sr_season_games(sr_regular(as.data.frame(arrow::read_parquet(file.path(B, "data/schedule", sprintf("nba_schedule_%d.parquet", SE))))), SE)
 write.csv(s[, intersect(c("game_id","game_date","home_team","away_team","home_name","away_name","home_score","away_score","neutral_site"), names(s))], sprintf("%s/sched_%d.csv", O, SE), row.names = FALSE)
 b <- bx[[as.character(SE)]]; b <- b[b$season_type %in% 2 & as.character(b$game_id) %in% as.character(s$game_id), ]; i <- match(as.character(b$game_id), as.character(s$game_id)); d <- as.numeric(as.Date(b$game_date) - as.Date(s$game_date[i])); cat(SE, "box date minus schedule date:"); print(table(d))
 f <- do.call(rbind, lapply(list.files(file.path(B, "seasons", sprintf("season_%d", SE)), "^[0-9]{4}-.*rds$", full.names = TRUE), function(p) { z <- readRDS(p); M <- as.matrix(as.data.frame(z$ratings)[, paste0("rating_", c("bottom_up", "rapm", "shot_fatigue", "embeddings"))])
  h <- M[match(z$forecasts$home_team, z$ratings$team_name), , drop = FALSE]; a <- M[match(z$forecasts$away_team, z$ratings$team_name), , drop = FALSE]; colnames(h) <- paste0("h", 1:4); colnames(a) <- paste0("a", 1:4); data.frame(key = paste(z$forecasts$game_id, z$date), h, a, row.names = NULL) }))
 x <- readRDS(file.path(B, "holdout_ratings", sprintf("season_%d.rds", SE))); m <- match(paste(x$game_id, x$as_of), f$key); stopifnot(!anyNA(m), !anyDuplicated(f$key), nrow(f) == nrow(x), !anyNA(f))
 write.csv(cbind(x, f[m, -1]), sprintf("%s/fix_%d.csv", O, SE), row.names = FALSE)
 prev <- bind_rows(bx[as.character((SE-3):(SE-1))]); op <- min(as.Date(s$game_date)); D <- sort(unique(as.Date(s$game_date))); D <- D[round(length(D) * c(.1, .3, .5, .7, .9))]
 write.csv(do.call(rbind, lapply(seq_along(D), function(k) cbind(date = format(D[k]), as.data.frame(mc_games_only_roster(b, prev, D[k], op + 13, SE - 1, 1200))[, c("team_name","player_id","player_name")]))), sprintf("%s/roster_%d.csv", O, SE), row.names = FALSE) }
