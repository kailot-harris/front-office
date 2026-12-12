# ==============================================================================
# tools/attach_clutch_defense_standard_scores.R - add the ZS-1 percentile and
# z fields to the already-published Clutch and Defense files without rebuilding
# them from the caches (front-office#383, fourth slice)
#
# Reads web/public/data/clutch_leverage_metrics.json and defensive_metrics.json,
# runs the same step build_clutch_dataset.R and build_defense_dataset.R run
# (R/clutch_defense_standard_scores.R), and writes each file back with the
# builders' own write_json() settings. No existing value changes; only the four
# fields per stat on every profile and one top-level standard_scores block are
# added. Minimums come from leader_methodology.json (and
# docs/research/defensive_reliability_study_results.json when present); season
# minutes for the Defense rim stats come from player_leaders.json
# season_totals.players.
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
method_json  <- file.path(data_dir, "leader_methodology.json")
leaders_json <- file.path(data_dir, "player_leaders.json")
dres_json    <- file.path(REPO_ROOT, "docs", "research", "defensive_reliability_study_results.json")
for (f in c(clutch_json, defense_json, method_json)) if (!file.exists(f)) stop("missing ", f, call. = FALSE)

report <- function(label, out) {
  src <- attr(out, "cd_sources")
  cat(sprintf("%s: %d profiles, %d stats\n", label, length(out$profiles), length(src)))
  for (k in names(src)) cat(sprintf("  %-22s %s\n", k, src[[k]]))
}

for (job in list(list(path = clutch_json, specs = CD_SS_CLUTCH_STATS, label = "clutch"),
                 list(path = defense_json, specs = CD_SS_DEFENSE_STATS, label = "defense"))) {
  payload <- cd_ss_read_json(job$path)
  out <- cd_ss_attach_from_files(payload, job$specs, method_json, dres_json, leaders_json)
  report(job$label, out)
  attr(out, "cd_sources") <- NULL
  # Same settings as build_clutch_dataset.R / build_defense_dataset.R.
  jsonlite::write_json(out, job$path, pretty = TRUE, auto_unbox = TRUE, na = "null")
  cat(sprintf("Wrote %s\n", job$path))
}
