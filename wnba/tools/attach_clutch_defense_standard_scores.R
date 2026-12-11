# ==============================================================================
# tools/attach_clutch_defense_standard_scores.R - add the ZS-1 percentile and
# z fields to the already-published Clutch and Defense files without rebuilding
# them from the caches (front-office#384; ported from NBA_analytics#459)
#
# Reads web/public/data/clutch_leverage_metrics.json and defensive_metrics.json,
# runs the same step build_clutch_dataset.R and build_defense_dataset.R run
# (R/clutch_defense_standard_scores.R), and writes each file back with
# write_json(pretty = TRUE, auto_unbox = TRUE, na = "null"), plus its sidecar
# <name>.standard_scores.json. No existing value changes; only the four fields
# per stat on every profile are added. Positions come from
# projections_season_players.json.
#
# Usage: Rscript tools/attach_clutch_defense_standard_scores.R [data_dir]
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
source(file.path(REPO_ROOT, "R", "clutch_defense_standard_scores.R"))

cli <- commandArgs(trailingOnly = TRUE)
data_dir <- if (length(cli)) cli[1] else file.path(REPO_ROOT, "web", "public", "data")
clutch_json  <- file.path(data_dir, "clutch_leverage_metrics.json")
defense_json <- file.path(data_dir, "defensive_metrics.json")
proj_json    <- file.path(data_dir, "projections_season_players.json")
study_json   <- file.path(REPO_ROOT, "docs", "research", "leader_reliability_study_results.json")
for (f in c(clutch_json, defense_json, proj_json)) if (!file.exists(f)) stop("missing ", f, call. = FALSE)

for (job in list(list(path = clutch_json, specs = CD_SS_CLUTCH_STATS, label = "clutch"),
                 list(path = defense_json, specs = CD_SS_DEFENSE_STATS, label = "defense"))) {
  profiles <- cd_ss_read_json(job$path)
  res <- cd_ss_attach_and_write(profiles, job$specs, job$path, study_json, proj_json)
  cat(sprintf("%s: %d profiles, %d stats; wrote %s and %s\n", job$label, length(res$profiles),
              length(res$sources), job$path, cd_ss_sidecar_path(job$path)))
  for (k in names(res$sources)) cat(sprintf("  %-20s %s\n", k, res$sources[[k]]))
}
