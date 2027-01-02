# ==============================================================================
# tools/derive_standard_score_minimums.R - print the ranked (0.7) and early-read
# (0.5) sample minimums per stat, derived from the split-half study curves
# (front-office#383; rule from front-office#344 section 1, curves from
# NBA_analytics#253, front-office#335 and the clutch study of front-office#383).
#
# Read only: prints a table for the owner to review; writes no file.
#
# Usage: Rscript tools/derive_standard_score_minimums.R [--json]
#   --json  print the table as JSON instead of a text table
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
source(file.path(REPO_ROOT, "R", "clutch_defense_standard_scores.R"))

meth_path <- file.path(REPO_ROOT, "web", "public", "data", "leader_methodology.json")
def_path  <- file.path(REPO_ROOT, "docs", "research", "defensive_reliability_study_results.json")
meth <- fromJSON(meth_path, simplifyVector = FALSE)
dfn  <- if (file.exists(def_path)) fromJSON(def_path, simplifyVector = FALSE) else NULL

cls_path <- file.path(REPO_ROOT, "docs", "research", "clutch_reliability_study_results.json")
cls  <- if (file.exists(cls_path)) fromJSON(cls_path, simplifyVector = FALSE) else NULL

# The owner's stricter choices sit on top of the clutch study's own minimums.
dec_path <- file.path(REPO_ROOT, "docs", "research", CD_SS_CLUTCH_DECISIONS_FILE)
if (!is.null(cls) && !file.exists(dec_path)) stop("owner decisions file not found: ", dec_path)
dec <- if (!is.null(cls)) fromJSON(dec_path, simplifyVector = FALSE) else NULL

mins <- cd_ss_reliability(meth, dfn, cls, dec)$minimums

# The defensive block inside leader_methodology.json should carry the same
# curves as the results file; say so if it does not.
if (!is.null(dfn) && !is.null(meth$defensive)) {
  a <- derive_reliability_minimums(list(settings = meth$settings, stats = list(),
                                        defensive = meth$defensive))
  b <- mins[mins$source == "defensive_study", ]
  same <- identical(a[, c("key", "ranked_minimum", "early_read_minimum")],
                    `rownames<-`(b[, c("key", "ranked_minimum", "early_read_minimum")], NULL))
  message(sprintf("defensive curves: results file and leader_methodology.json %s",
                  if (same) "agree" else "DIFFER"))
}

if ("--json" %in% commandArgs(trailingOnly = TRUE)) {
  cat(toJSON(mins, dataframe = "rows", na = "null", digits = NA, pretty = TRUE), "\n")
} else {
  show <- mins[, c("key", "source", "unit", "ranked_minimum", "early_read_minimum",
                   "max_split_half_r", "grid_max", "matches_published")]
  print(show, row.names = FALSE)
  cat(sprintf("\n%d stat(s); minimums are grid n in units per half (study basis).\n", nrow(mins)))
  cat("NA: the curve never reaches that bar within the grid.\n")
}
