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
# added. On the Defense file only poaNavigation and versatilityScore are
# scored here; its other entries are kept as published. Minimums come from
# leader_methodology.json and, when present, docs/research/
# clutch_reliability_study_results.json and
# defensive_reliability_study_results.json.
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
cres_json    <- file.path(REPO_ROOT, "docs", "research", "clutch_reliability_study_results.json")
for (f in c(clutch_json, defense_json, method_json)) if (!file.exists(f)) stop("missing ", f, call. = FALSE)

report <- function(label, out) {
  src <- attr(out, "cd_sources")
  cat(sprintf("%s: %d profiles, %d stats\n", label, length(out$profiles), length(src)))
  for (k in names(src)) cat(sprintf("  %-22s %s\n", k, src[[k]]))
}

for (job in list(list(path = clutch_json, specs = CD_SS_CLUTCH_STATS, label = "clutch"),
                 list(path = defense_json, label = "defense",
                      specs = CD_SS_DEFENSE_STATS[c("poaNavigation", "versatilityScore")]))) {
  payload <- cd_ss_read_json(job$path)
  prev <- payload$standard_scores$stats
  out <- cd_ss_attach_from_files(payload, job$specs, method_json, dres_json, leaders_json, cres_json)
  # Stats this tool does not score keep their published entry. The rim and
  # D-RAPM specs are set inside build_defense_dataset.R, from inputs not
  # published, so only the pipeline can score them.
  out$standard_scores$stats <- utils::modifyList(as.list(prev), out$standard_scores$stats, keep.null = TRUE)
  report(job$label, out)
  attr(out, "cd_sources") <- NULL
  # Same settings as build_clutch_dataset.R / build_defense_dataset.R.
  jsonlite::write_json(out, job$path, pretty = TRUE, auto_unbox = TRUE, na = "null")
  cat(sprintf("Wrote %s\n", job$path))
}
