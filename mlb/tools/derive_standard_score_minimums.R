# ==============================================================================
# tools/derive_standard_score_minimums.R - print the ranked (0.7) and early-read
# (0.5) sample minimums for every MLB Players-hub stat, derived from the
# split-half study curves (kailot-harris/front-office#385; rule from
# front-office#344 section 8; curves from MLB-Analytics#162,
# docs/research/leader_reliability_study_results.json).
#
# Read only: prints tables for the owner to review; writes no file.
#
# Usage: Rscript tools/derive_standard_score_minimums.R [--json]
#   --json  print the Players-hub table as JSON instead of text tables
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tools") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

suppressPackageStartupMessages(library(jsonlite))
source(file.path(REPO_ROOT, "R", "standard_scores.R"))

study_path <- file.path(REPO_ROOT, "docs", "research", "leader_reliability_study_results.json")
if (!file.exists(study_path)) stop("study results not found: ", study_path)
study <- fromJSON(study_path, simplifyVector = FALSE)

mins <- derive_reliability_minimums(study)
hub  <- players_hub_minimums(mins)

if ("--json" %in% commandArgs(trailingOnly = TRUE)) {
  cat(toJSON(hub, dataframe = "rows", na = "null", digits = NA, pretty = TRUE), "\n")
} else {
  cat("Study curves (docs/research/leader_reliability_study_results.json)\n\n")
  print(mins[, c("key", "unit", "ranked_minimum", "early_read_minimum",
                 "max_split_half_r", "grid_max", "matches_published")],
        row.names = FALSE)
  cat(sprintf("\n%d study stat(s); %d match the study's own crossing points.\n",
              nrow(mins), sum(mins$matches_published)))
  cat("NA: the curve never reaches that bar within the grid.\n\n")

  cat("Players-hub stats (aggregator docs/zscore-inventory/mlb.md)\n\n")
  print(hub[, c("inventory_id", "stat", "unit", "basis", "study_key",
                "ranked", "early_read", "status")], row.names = FALSE)
  cat(sprintf("\n%d Players-hub stat(s): %s.\n", nrow(hub),
              paste(sprintf("%s %d", names(table(hub$status)), as.integer(table(hub$status))),
                    collapse = ", ")))
  cat("Minimums are grid n in units per half (study basis); the season minimum\n")
  cat("equals that n (owner decision, front-office#383, 2026-12-09).\n")
  cat("never: the curve never reaches the bar. pending_335: no study curve yet.\n")
}
