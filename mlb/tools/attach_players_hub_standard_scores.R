# ==============================================================================
# tools/attach_players_hub_standard_scores.R - add the ZS-1 percentile and
# z-score fields to the published Players-hub files other than the leader cards
# (kailot-harris/front-office#385), without rerunning any model:
#
#   projections_season_players.json   ranked (basis projection), per-meaning keys,
#                                     block in projections_season_players.standard_scores.json
#   clutch_leverage_metrics.json      pending_335 (no split-half curve), null fields
#   spatial/B_<id>.json, P_<id>.json  pending_335 (no split-half curve), null fields
#
# Peer groups come from player_leaders.json season_totals (run
# tools/attach_leader_standard_scores.R first). New keys are inserted into the
# text, so every existing byte stays as it was; each write is checked by
# removing the new keys and comparing with the original document.
#
# Usage: Rscript --vanilla tools/attach_players_hub_standard_scores.R [data_dir]
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tools") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "R", "standard_scores.R"))
source(file.path(REPO_ROOT, "R", "players_hub_standard_scores.R"))

cli <- commandArgs(trailingOnly = TRUE)
data_dir <- if (length(cli)) cli[1] else file.path(REPO_ROOT, "web", "public", "data")
leaders_path <- file.path(data_dir, "player_leaders.json")
season <- as.character(fromJSON(leaders_path, simplifyVector = FALSE)$season)

blk <- attach_projection_standard_scores_file(file.path(data_dir, "projections_season_players.json"),
                                              leaders_path)
cat(sprintf("projections: %d stats, block in projections_season_players.standard_scores.json\n",
            length(blk$standard_scores$stats)))
attach_clutch_standard_scores_file(file.path(data_dir, "clutch_leverage_metrics.json"), season)
cat("clutch_leverage_metrics.json: pending_335 fields and block added\n")
files <- list.files(file.path(data_dir, "spatial"), pattern = "^[BP]_.*[.]json$", full.names = TRUE)
n <- sum(vapply(files, attach_spatial_standard_scores_file, logical(1), season = season))
cat(sprintf("spatial: %d of %d per-player files updated\n", n, length(files)))
