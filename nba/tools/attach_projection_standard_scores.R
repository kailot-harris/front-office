# ==============================================================================
# tools/attach_projection_standard_scores.R - add the ZS-1 projection fields to
# an already-published projection table without rerunning the simulation
# (front-office#383, third slice)
#
# Reads web/public/data/projections_season_players.json, adds proj_pra and the
# percentile / z fields (R/projection_standard_scores.R, the same step
# season_simulator.R runs), writes the file back with the simulator's own
# write_json() settings, and writes the standard_scores block to the sidecar
# web/public/data/projections_season_players.standard_scores.json. No existing
# value changes. The season comes from projections_models_metadata.json.
# This is not a rebuild, so it must never call rebuild_record_note(): that would
# tell publish gate H the simulator had run (NBA_analytics#583).
#
# Usage: Rscript tools/attach_projection_standard_scores.R [data_dir]
#        (data_dir defaults to web/public/data under the repo root)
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
source(file.path(REPO_ROOT, "R", "projection_standard_scores.R"))

cli <- commandArgs(trailingOnly = TRUE)
data_dir <- if (length(cli)) cli[1] else file.path(REPO_ROOT, "web", "public", "data")
players_json <- file.path(data_dir, "projections_season_players.json")
sidecar_json <- file.path(data_dir, "projections_season_players.standard_scores.json")
meta_json    <- file.path(data_dir, "projections_models_metadata.json")
for (f in c(players_json, meta_json)) if (!file.exists(f)) stop("missing ", f, call. = FALSE)

# "2026-2027" -> end year 2027 -> "2026-27"
meta <- fromJSON(meta_json)
end_year <- suppressWarnings(as.integer(sub("^[0-9]{4}-([0-9]{4})$", "\\1", meta$season_label)))
if (length(end_year) != 1L || is.na(end_year)) {
  stop("cannot read the season from ", meta_json, " (season_label ", meta$season_label, ")", call. = FALSE)
}

players <- fromJSON(players_json)
if (!is.data.frame(players)) stop(players_json, " is not an array of rows", call. = FALSE)
res <- attach_projection_standard_scores(players, projection_season_label(end_year))

write_json(res$players, players_json, pretty = TRUE, auto_unbox = TRUE, na = "null")
write_json(res$block, sidecar_json, pretty = TRUE, auto_unbox = TRUE, na = "null")
cat(sprintf("Wrote %s (%d rows) and %s (season %s)\n", players_json, nrow(res$players),
            sidecar_json, res$block$standard_scores$season))
