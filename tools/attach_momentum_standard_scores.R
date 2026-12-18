# ==============================================================================
# tools/attach_momentum_standard_scores.R - add ZS-1 percentile and z fields
# to web/public/data/momentum_board.json without rebuilding from caches
# (front-office#479)
#
# Usage: Rscript tools/attach_momentum_standard_scores.R [data_dir]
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
source(file.path(REPO_ROOT, "R", "momentum_standard_scores.R"))

`%||%` <- function(x, y) if (is.null(x)) y else x

cli <- commandArgs(trailingOnly = TRUE)
data_dir <- if (length(cli)) cli[1] else file.path(REPO_ROOT, "web", "public", "data")
mb_json <- file.path(data_dir, "momentum_board.json")
if (!file.exists(mb_json)) stop("missing ", mb_json, call. = FALSE)

payload <- jsonlite::fromJSON(mb_json, simplifyVector = FALSE)
out <- attach_momentum_standard_scores(payload)
jsonlite::write_json(out, mb_json, auto_unbox = TRUE, pretty = FALSE, null = "null", na = "null", digits = NA)
cat(sprintf("Wrote %s (season %s, %d stats in standard_scores)\n",
            mb_json, out$standard_scores$season, length(out$standard_scores$stats)))
