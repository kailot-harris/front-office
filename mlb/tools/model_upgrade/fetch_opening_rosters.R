# ==============================================================================
# tools/model_upgrade/fetch_opening_rosters.R -- SB-8c (MLB-Analytics#226)
#
# One-time research pull, not a daily feed: each team's active roster on the
# date of its first regular-season game (the opening-day roster, set before
# first pitch) from the MLB Stats API roster endpoint, one light call per team
# per season (~30 x 12), throttled. Used only to roll the in-house preseason
# projection up to teams. Written to the git-ignored cache/model_upgrade/rosters/.
#
# Usage: Rscript --vanilla tools/model_upgrade/fetch_opening_rosters.R 2015 2026
# ==============================================================================
`%||%` <- function(a, b) if (is.null(a)) b else a
source("tools/model_upgrade/pregame_features.R")
source("tools/model_upgrade/history.R")
args <- as.integer(commandArgs(trailingOnly = TRUE))
seasons <- (if (length(args) >= 1) args[1] else 2015L):(if (length(args) >= 2) args[2] else 2026L)
out_dir <- file.path("cache", "model_upgrade", "rosters")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

for (s in seasons) {
  f <- file.path(out_dir, sprintf("opening_%d.rds", s))
  if (file.exists(f)) next
  sc <- hs_load_season(s)$schedule
  sc <- sc[sc$game_type == "R" & !is.na(sc$home_score), ]
  first <- do.call(rbind, lapply(unique(c(sc$home_team_id, sc$away_team_id)), function(t) {
    data.frame(team_id = t, date = min(sc$official_date[sc$home_team_id == t | sc$away_team_id == t]))
  }))
  rows <- list()
  for (i in seq_len(nrow(first))) {
    url <- sprintf("https://statsapi.mlb.com/api/v1/teams/%d/roster?rosterType=active&date=%s",
                   first$team_id[i], first$date[i])
    js <- NULL
    for (k in 1:3) {
      js <- tryCatch(jsonlite::fromJSON(url, simplifyVector = FALSE), error = function(e) NULL)
      if (!is.null(js)) break
      Sys.sleep(5 * k)
    }
    if (is.null(js)) stop("roster fetch failed: ", url)
    r <- js$roster
    rows[[i]] <- data.frame(season = s, team_id = first$team_id[i], date = first$date[i],
                            player_id = vapply(r, function(x) as.integer(x$person$id), 1L),
                            position = vapply(r, function(x) x$position$abbreviation %||% NA_character_, ""))
    Sys.sleep(1)
  }
  ro <- do.call(rbind, rows)
  saveRDS(ro, f)
  cat(sprintf("[INFO] %d: %d teams, %d players (%.1f per team)\n", s, nrow(first), nrow(ro), nrow(ro) / nrow(first)))
}
