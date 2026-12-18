# ==============================================================================
# tools/attach_team_standard_scores.R - add ZS-1 standard_scores to
# web/public/data/projections_season_teams.json (+ sidecar) (front-office#479)
#
# Usage: Rscript --no-init-file tools/attach_team_standard_scores.R [data_dir]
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
source(file.path(REPO_ROOT, "R", "team_standard_scores.R"))

cli <- commandArgs(trailingOnly = TRUE)
data_dir <- if (length(cli)) cli[1] else file.path(REPO_ROOT, "web", "public", "data")
teams_json   <- file.path(data_dir, "projections_season_teams.json")
sidecar_json <- file.path(data_dir, "projections_season_teams.standard_scores.json")
meta_json    <- file.path(data_dir, "projections_models_metadata.json")
if (!file.exists(teams_json)) stop("missing ", teams_json, call. = FALSE)

season <- "2026"
if (file.exists(meta_json)) {
  meta <- jsonlite::fromJSON(meta_json)
  if (!is.null(meta$season)) season <- as.character(meta$season)
}

teams_df <- jsonlite::fromJSON(teams_json)
res <- attach_mlb_team_standard_scores(teams_df, season = season)
jsonlite::write_json(res$teams, teams_json, pretty = TRUE, auto_unbox = TRUE, null = "null", na = "null")
jsonlite::write_json(res$block, sidecar_json, pretty = TRUE, auto_unbox = TRUE, null = "null", na = "null")
cat(sprintf("Wrote %s (%d rows) and %s (season %s)\n",
            teams_json, nrow(res$teams), sidecar_json, res$block$standard_scores$season))
