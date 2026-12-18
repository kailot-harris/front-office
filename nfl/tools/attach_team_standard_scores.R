# ==============================================================================
# tools/attach_team_standard_scores.R - add ZS-1 standard_scores to
# standings_projections.json and team_epa_profiles.json (+ sidecar)
# (front-office#479)
#
# Usage: Rscript tools/attach_team_standard_scores.R [data_dir]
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
standings_json <- file.path(data_dir, "standings_projections.json")
epa_json       <- file.path(data_dir, "team_epa_profiles.json")
epa_sidecar    <- file.path(data_dir, "team_epa_profiles.standard_scores.json")
for (f in c(standings_json, epa_json)) if (!file.exists(f)) stop("missing ", f, call. = FALSE)

sp <- jsonlite::fromJSON(standings_json, simplifyVector = FALSE)
sp_out <- attach_standings_standard_scores(sp)
jsonlite::write_json(sp_out, standings_json, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
cat(sprintf("Wrote %s (season %s, %d stats)\n", standings_json, sp_out$standard_scores$season, length(sp_out$standard_scores$stats)))

ep <- jsonlite::fromJSON(epa_json, simplifyVector = FALSE)
ep_out <- attach_team_epa_standard_scores(ep, sp_out$season)
jsonlite::write_json(ep_out$rows, epa_json, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
jsonlite::write_json(ep_out$block, epa_sidecar, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
cat(sprintf("Wrote %s and %s (season %s, %d stats)\n", epa_json, epa_sidecar, ep_out$block$standard_scores$season, length(ep_out$block$standard_scores$stats)))
