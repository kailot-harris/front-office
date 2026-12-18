# ==============================================================================
# tools/attach_playoff_team_standard_scores.R - add ZS-1 standard_scores to
# web/public/data/playoff_series_matchups.json (front-office#479)
#
# Usage: Rscript --vanilla tools/attach_playoff_team_standard_scores.R [data_dir]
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
source(file.path(REPO_ROOT, "R", "playoff_team_standard_scores.R"))

cli <- commandArgs(trailingOnly = TRUE)
data_dir <- if (length(cli)) cli[1] else file.path(REPO_ROOT, "web", "public", "data")
po_json   <- file.path(data_dir, "playoff_series_matchups.json")
meta_json <- file.path(data_dir, "projections_models_metadata.json")
if (!file.exists(po_json)) stop("missing ", po_json, call. = FALSE)

season <- "2026"
if (file.exists(meta_json)) {
  meta <- jsonlite::fromJSON(meta_json)
  if (!is.null(meta$season)) season <- as.character(meta$season)
}

cat_in <- jsonlite::fromJSON(po_json, simplifyVector = FALSE)
cat_out <- attach_playoff_team_standard_scores(cat_in, season = season)
jsonlite::write_json(cat_out, po_json, pretty = TRUE, auto_unbox = TRUE, null = "null", na = "null")
cat(sprintf("Wrote %s (season %s, %d teams)\n", po_json, cat_out$standard_scores$season, length(cat_out$teams)))
