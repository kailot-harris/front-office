# ==============================================================================
# tools/home_advantage_supplement.R
# Post-hoc description for the home advantage study (NFL_analytics#439), added after the
# holdout was scored, at review. It forecasts nothing new: it reads the committed per-game
# file (docs/research/home_advantage_study_games.csv) and asks which fixed home terms fit
# about as well as 1.93, on the fit seasons and on the holdout. No rule uses it.
# Writes docs/research/home_advantage_supplement.json. Run from the repo root.
# ==============================================================================
setwd(if (file.exists("config.R")) getwd() else stop("run from the repo root"))
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source(file.path("tools", "home_advantage_helpers.R"))
SEED <- 439L
N_BOOT_PRED <- 2L * as.integer(Sys.getenv("HA_N_BOOT", "1000"))
g <- read.csv(file.path("docs", "research", "home_advantage_study_games.csv"), stringsAsFactors = FALSE)
g$week_block <- paste(g$season, g$game_type == "REG", g$week, sep = "_")
g$home_team_season <- paste(g$home_team, g$season, sep = "_")
grid <- round(seq(0, 4, by = 0.1), 1)

range_for <- function(rows, label) {
  b_ref <- ha_brier(ha_prob(g$d[rows], NFL_HCA, NFL_MARGIN_SIGMA), g$y[rows])
  tab <- do.call(rbind, lapply(grid, function(h) {
    x <- ha_brier(ha_prob(g$d[rows], h, NFL_MARGIN_SIGMA), g$y[rows]) - b_ref
    wi <- ha_block_boot(x, g$week_block[rows], N_BOOT_PRED, SEED)
    ti <- ha_block_boot(x, g$home_team_season[rows], N_BOOT_PRED, SEED)
    data.frame(h = h, diff = mean(x), week_lo = wi[["lo"]], week_hi = wi[["hi"]],
               team_season_lo = ti[["lo"]], team_season_hi = ti[["hi"]])
  }))
  ok <- tab$week_lo <= 0 & tab$team_season_lo <= 0      # not shown worse than 1.93 on either block
  list(label = label, games = length(rows),
       week_blocks = length(unique(g$week_block[rows])),
       team_season_blocks = length(unique(g$home_team_season[rows])),
       best_h = tab$h[which.min(tab$diff)],
       equal_low = min(tab$h[ok]), equal_high = max(tab$h[ok]),
       contiguous = all(diff(which(ok)) == 1), by_h = tab)
}
out <- list(
  issue = 439L, label = "post hoc, added at review after the holdout was scored; no rule uses it",
  source_file = "docs/research/home_advantage_study_games.csv", resamples = N_BOOT_PRED, seed = SEED,
  rule = paste("a term fits about as well as 1.93 when neither the week-block nor the",
               "home team-season interval of its Brier minus 1.93's lies wholly above 0"),
  fit_seasons = range_for(which(g$main & g$season %in% 2005:2015), "fit seasons 2005-2015"),
  holdout = range_for(which(g$main & g$season %in% 2016:2025), "holdout 2016-2025"),
  holdout_without_2020 = range_for(which(g$main & g$season %in% setdiff(2016:2025, 2020)),
                                   "holdout without 2020"))
write_lines_atomic(toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE),
                   file.path("docs", "research", "home_advantage_supplement.json"))
message("supplement written")
