# ==============================================================================
# tools/validate_trade_catalog.R (NBA_analytics#690): validates
# web/public/data/trade_catalog.json and stops loudly. Writes nothing.
#
#   Rscript tools/validate_trade_catalog.R      # exit 1 on any problem
# run_full_pipeline.R runs it as a reported stage (call_fn =
# "run_validate_trade_catalog"). Rules: R/trade_catalog.R.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))
source(file.path("R", "trade_catalog.R"))

run_validate_trade_catalog <- function(path = NULL) {
  if (!exists("NBA_TEAM_CROSSWALK")) source("config.R", local = TRUE)
  if (is.null(path)) path <- WEB_JSON_TRADE_CATALOG
  if (!file.exists(path)) stop("trade catalog file not found: ", path, call. = FALSE)
  catalog <- tryCatch(
    jsonlite::fromJSON(path, simplifyVector = FALSE),
    error = function(e) stop("trade catalog is not readable JSON: ", path, ": ", conditionMessage(e), call. = FALSE)
  )
  problems <- validate_trade_catalog(catalog, NBA_TEAM_CROSSWALK$team, tc_known_player_ids("."))
  if (length(problems)) {
    # Printed first: R truncates long error messages, and the log should hold them all.
    for (p in problems) message("  ", p)
    stop(sprintf("trade catalog %s has %d problem(s); first: %s", path, length(problems), problems[1]),
         call. = FALSE)
  }
  message(sprintf("[OK] trade catalog: %d deal(s) valid.", length(catalog$deals)))
  invisible(TRUE)
}

local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (!any(grepl("validate_trade_catalog\\.R$", f))) return(invisible(NULL))
  if (nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN", ""))) return(invisible(NULL))
  setwd(normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE))
  run_validate_trade_catalog()
})
