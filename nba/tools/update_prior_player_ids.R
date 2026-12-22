# ==============================================================================
# tools/update_prior_player_ids.R - once a season, after it ends
#
# Adds the finished season's players to data/nba_prior_player_ids.csv, so the
# Hot Players board can tell next season's rookies apart. Reads the box scores
# already in cache/; fetches nothing. Commit the changed CSV through a PR.
#
# Usage: Rscript tools/update_prior_player_ids.R 2027   (the season's end year)
# ==============================================================================
merge_prior_ids <- function(prior, played, season) {
  a <- rbind(prior[c("player_id", "last_season")], data.frame(player_id = as.character(played), last_season = as.integer(season)))
  a <- stats::aggregate(last_season ~ player_id, a, max)
  a <- a[order(as.numeric(a$player_id)), ]; rownames(a) <- NULL
  a
}

if (any(grepl("update_prior_player_ids\\.R$", commandArgs(FALSE)))) local({
  season <- suppressWarnings(as.integer(commandArgs(TRUE)[1]))
  if (is.na(season)) stop("give the season's end year, e.g. 2027")
  source("config.R", local = TRUE)
  path <- file.path("data", "nba_prior_player_ids.csv")
  prior <- utils::read.csv(path, colClasses = c("character", "integer"))
  b <- as.data.frame(readRDS(file.path(CACHE_DIR, sprintf("nba_player_box_%d.rds", season))))
  b <- b[b$season %in% season & b$season_type %in% c(2L, 3L, 5L) & !(b$did_not_play %in% TRUE) & !is.na(b$minutes) & b$minutes > 0, ]
  if (!nrow(b)) stop("no played games for season ", season)
  out <- merge_prior_ids(prior, unique(b$athlete_id), season)
  write_csv_atomic(out, path)
  cat(sprintf("%s: %d players, %d of them new, through season %d\n", path, nrow(out), nrow(out) - nrow(prior), season))
})
