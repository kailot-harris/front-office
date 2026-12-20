# ==============================================================================
# tools/absence_forecast_handcheck_prep.R - reading packs for the blind hand-check
# of the missing-players study (NBA_analytics#569). Research only.
#
# For the 60 seeded games in docs/research/absence_forecast_handcheck_list.csv
# (30 from 2023-24, 30 from 2026-27) it writes, per game, what a reader needs and
# NOT the study's answer:
#   plays.csv   the play text (period, clock, team, text)
#   box.csv     the player box score (minutes, did-not-play flag, reason)
#   roster.csv  per team, every player with box minutes in the team's earlier games
#               that season, his share of those minutes, and the number of earlier games
# to $ABS_PACK_DIR/<season>/<game_id>/ (default cache/absence/handcheck_packs, untracked).
# The packs hold ESPN play text and are not published (owner, 2026-12-20); the copy used
# for the hand-check is held locally and checked against
# docs/research/absence_handcheck/packs_manifest.csv. A rebuild can differ from it if the
# provider re-issues data. The share comes
# from the box score, a different source from the study's play-by-play seconds.
# Usage: Rscript tools/absence_forecast_handcheck_prep.R
# ==============================================================================
SHARED <- Sys.getenv("ABS_SHARED_CACHE", file.path("..", "..", "cache"))
PBP_DIR <- Sys.getenv("ABS_PBP_DIR", file.path("..", "fourth-quarter-556", "cache", "q4"))
OUT <- Sys.getenv("ABS_PACK_DIR", file.path("cache", "absence", "handcheck_packs"))
hl <- read.csv(file.path("docs", "research", "absence_forecast_handcheck_list.csv"), stringsAsFactors = FALSE)
games <- unique(hl[, c("season", "game_id", "game_date")])
games$game_id <- as.character(games$game_id)
box_all <- list(`2024` = { b <- readRDS(file.path(SHARED, "player_box_scores_cache.rds")); b[as.integer(b$season) == 2024L, ] },
                `2027` = readRDS(file.path(SHARED, "nba_player_box_2027.rds")))
pbp_all <- list(`2024` = readRDS(file.path(PBP_DIR, "pbp_2024.rds")), `2027` = readRDS(file.path(SHARED, "nba_pbp_2027.rds")))
for (s in names(box_all)) {
  b <- box_all[[s]]
  b$game_id <- as.character(b$game_id)
  b$min <- suppressWarnings(as.numeric(b$minutes)); b$min[is.na(b$min)] <- 0
  b$date <- as.Date(b$game_date)
  b$team <- b$team_abbreviation
  box_all[[s]] <- b
}
for (i in seq_len(nrow(games))) {
  s <- as.character(games$season[i]); gid <- games$game_id[i]
  dir <- file.path(OUT, s, gid); dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  p <- pbp_all[[s]]; p <- p[as.character(p$game_id) == gid, ]
  p <- p[order(p$game_play_number), ]
  team_of <- ifelse(as.character(p$team_id) == as.character(p$home_team_id), p$home_team_abbrev,
                    ifelse(as.character(p$team_id) == as.character(p$away_team_id), p$away_team_abbrev, ""))
  write.csv(data.frame(period = p$period_number, clock = p$clock_display_value, team = team_of, text = p$text),
            file.path(dir, "plays.csv"), row.names = FALSE)
  b <- box_all[[s]]; g <- b[b$game_id == gid, ]
  write.csv(data.frame(team = g$team, player = g$athlete_display_name, player_id = g$athlete_id, minutes = g$minutes,
                       did_not_play = g$did_not_play, reason = g$reason), file.path(dir, "box.csv"), row.names = FALSE)
  d <- as.Date(games$game_date[i])
  ro <- do.call(rbind, lapply(unique(g$team), function(tm) {
    e <- b[b$team == tm & b$date < d & b$min > 0, ]
    n <- length(unique(e$game_id))
    if (!nrow(e)) return(data.frame(team = tm, earlier_games = 0, player = NA, player_id = NA, minutes_share = NA, last_team_before_this_date = NA))
    sh <- tapply(e$min, as.character(e$athlete_id), sum) / sum(e$min)
    nm <- e$athlete_display_name[match(names(sh), as.character(e$athlete_id))]
    lt <- vapply(names(sh), function(pid) { z <- b[as.character(b$athlete_id) == pid & b$date < d & b$min > 0, ]
      z$team[which.max(z$date)] }, "")
    r <- data.frame(team = tm, earlier_games = n, player = nm, player_id = names(sh), minutes_share = round(as.numeric(sh), 4),
                    last_team_before_this_date = lt)
    r[order(-r$minutes_share), ]
  }))
  write.csv(ro, file.path(dir, "roster.csv"), row.names = FALSE)
}
cat("packs written:", nrow(games), "\n")
