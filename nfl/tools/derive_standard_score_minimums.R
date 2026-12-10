# ==============================================================================
# tools/derive_standard_score_minimums.R - print the ranked (0.7) and early-read
# (0.5) sample minimums for every Players-hub stat the z-score inventory ranks,
# derived from the split-half curves of the leader reliability study
# (front-office#386; rule from front-office#344 section 1 and the 2026-12-09
# owner decision; curves from NFL_analytics#229,
# docs/research/leader_reliability_study_results.json). Port of
# NBA_analytics#455's tool of the same name.
#
# Read only: prints tables for the owner to review; writes no file.
# A Players-hub stat with no study curve prints pending_335; no number is
# picked by hand. Minimums are the study's grid n in units per half, used as
# the season minimum (owner: n, not 2n).
#
# Usage: Rscript tools/derive_standard_score_minimums.R [--json]
#   --json  print the Players-hub table as JSON instead of text tables
# Root: NFL_PROJECT_DIR, else this script's own location, else the working
# directory.
# ==============================================================================

REPO_ROOT <- local({
  env <- Sys.getenv("NFL_PROJECT_DIR", "")
  if (nzchar(env)) return(normalizePath(env, winslash = "/", mustWork = TRUE))
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tools") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

suppressPackageStartupMessages(library(jsonlite))
options(width = 200)
source(file.path(REPO_ROOT, "R", "standard_scores.R"))

study_path <- file.path(REPO_ROOT, "docs", "research", "leader_reliability_study_results.json")
if (!file.exists(study_path)) stop("study results not found: ", study_path)
study <- fromJSON(study_path, simplifyVector = FALSE)

mins <- derive_reliability_minimums(study)
hub <- ss_nfl_players_hub_stats()

missing_curve <- setdiff(hub$study_key[!is.na(hub$study_key)], mins$key)
if (length(missing_curve)) stop("inventory names a study curve the study lacks: ", missing_curve[1])

fmt <- function(v, pending) ifelse(pending, "pending_335", ifelse(is.na(v), "never", format(v, trim = TRUE)))
m <- match(hub$study_key, mins$key)
pending <- is.na(m)
out <- data.frame(
  id = hub$id, stat = hub$key, file = hub$file, z_type = hub$z_type,
  unit = ifelse(pending, hub$sample_unit, mins$unit[m]),
  ranked = fmt(mins$ranked_minimum[m], pending),
  early_read = fmt(mins$early_read_minimum[m], pending),
  max_split_half_r = ifelse(pending, NA_real_, mins$max_split_half_r[m]),
  grid_max = ifelse(pending, NA_real_, mins$grid_max[m]),
  matches_published = ifelse(pending, NA, mins$matches_published[m]),
  stringsAsFactors = FALSE)

if ("--json" %in% commandArgs(trailingOnly = TRUE)) {
  cat(toJSON(out, dataframe = "rows", na = "null", digits = NA, pretty = TRUE), "\n")
} else {
  cat("Players-hub stats (docs/zscore-inventory/nfl.md, plain and transformed rows)\n\n")
  print(out[, c("id", "stat", "unit", "ranked", "early_read", "max_split_half_r",
                "grid_max", "matches_published")], row.names = FALSE)
  cat(sprintf("\n%d Players-hub stat(s): %d from a study curve, %d pending_335.\n",
              nrow(out), sum(!pending), sum(pending)))
  cat("never: the curve does not reach that bar within the study grid.\n")
  cat("pending_335: the study has no curve for this exact stat; no minimum is picked here.\n")

  other <- mins[!(mins$key %in% hub$study_key), ]
  if (nrow(other)) {
    cat("\nStudy curves not used by a Players-hub stat (reference only; not minimums):\n\n")
    print(other[, c("key", "unit", "ranked_minimum", "early_read_minimum",
                    "max_split_half_r", "grid_max", "matches_published")], row.names = FALSE)
  }
  cat(sprintf("\nmatches_published TRUE for %d of %d study curves.\n",
              sum(mins$matches_published), nrow(mins)))
}
