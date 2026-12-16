# ==============================================================================
# tools/rotation_box_check.R
# NBA_analytics#299 (R2) report, on the real cache: exports the per-team stint
# files for the pilot teams to a directory OUTSIDE the repo and compares each
# player's play-by-play event totals with his box score in every one of the
# team's games (mismatch counts by stat). Also counts events whose named player
# is not in his side's inferred five, and events that map to fewer than ten
# players.
#
# Usage (repo root): Rscript tools/rotation_box_check.R <out_dir> [TEAM,TEAM] [SEASON,SEASON]
#   defaults: teams NYK,LAL; seasons 2027,2026
# Exit status 0; this is a report. Validate the written files with
#   cd web && ROTATION_FILES_DIR=<out_dir> npx vitest run tests/contracts/rotation-files.test.ts
# ==============================================================================

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: Rscript tools/rotation_box_check.R <out_dir> [teams] [seasons]")
out_dir <- args[[1]]
repo <- normalizePath(".", winslash = "/")
if (startsWith(normalizePath(out_dir, winslash = "/", mustWork = FALSE), repo))
  stop("out_dir must be outside the repository (published files are R6, #305).")
teams <- if (length(args) >= 2) strsplit(args[[2]], ",")[[1]] else c("NYK", "LAL")
seasons <- if (length(args) >= 3) as.integer(strsplit(args[[3]], ",")[[1]]) else c(2027L, 2026L)

source("pbp_cache_utils.R")
source("stint_clock_utils.R")
source("build_rotation_events.R")

all_cmp <- list(); summary_rows <- list()
for (sn in seasons) {
  inp <- load_rotation_inputs(sn)
  for (tm in teams) {
    res <- export_rotation_stints(tm, sn, out_dir, inputs = inp)
    cat(sprintf("\n%s %s: %d games, %d stints -> %s (%s bytes)\n", tm, rotation_season_label(sn),
                res$games, res$stints, res$path, format(file.size(res$path), big.mark = ",")))
    if (nrow(res$excluded)) { cat("  excluded games:\n"); print(res$excluded, row.names = FALSE) }

    box <- inp$box
    box$team_code <- fix_abbr(box$team_abbreviation)
    box <- box[as.integer(box$season_type) == 2L, ]
    gids <- sort(unique(as.character(box$game_id[box$team_code == tm])))
    st <- inp$stints; st$game_id <- as.character(st$game_id)
    off <- 0L; short <- 0L; nev <- 0L
    for (gid in gids) {
      g <- inp$pbp[as.character(inp$pbp$game_id) == gid, ]
      bg <- box[as.character(box$game_id) == gid, ]
      sg <- st[st$game_id == gid, ]
      if (!nrow(g) || !nrow(sg)) next
      ev <- game_rotation_events(g, bg, sg)
      mine <- ev$is_home %in% sg$is_home[sg$team == tm][1]
      nev <- nev + sum(mine)
      off <- off + sum(mine & ev$actor_on_floor %in% FALSE)
      short <- short + sum(mine & !is.na(ev$stint_key) & ev$n_on_floor != 10)
      cmp <- compare_events_to_box(ev, bg[bg$team_code == tm, ])
      cmp <- cmp[cmp$player_id %in% as.character(bg$athlete_id[bg$team_code == tm]), ]
      cmp$team <- tm; cmp$season <- sn
      all_cmp[[length(all_cmp) + 1]] <- cmp
    }
    cat(sprintf("  %s events: %d; named player not in his five: %d; in a stint with != 10 players: %d\n",
                tm, nev, off, short))
  }
}

cmp <- do.call(rbind, all_cmp)
cat("\nBox-score comparison (player-games where the play-by-play total differs from the box score):\n")
tab <- do.call(rbind, lapply(names(BOX_STATS), function(k) {
  d <- cmp[[k]] - cmp[[paste0("box_", k)]]
  data.frame(stat = k, player_games = nrow(cmp), mismatched = sum(d != 0),
             pbp_total = sum(cmp[[k]]), box_total = sum(cmp[[paste0("box_", k)]]))
}))
print(tab, row.names = FALSE)
for (k in names(BOX_STATS)) {
  d <- cmp[[k]] - cmp[[paste0("box_", k)]]
  if (any(d != 0)) {
    cat(sprintf("\n  %s mismatches (first 5):\n", k))
    print(head(cmp[d != 0, c("season", "team", "game_id", "player_id", k, paste0("box_", k))], 5), row.names = FALSE)
  }
}
