# ==============================================================================
# tests/test_trade_catalog.R (NBA_analytics#690)
#
#   1. The hand-written fixture (tests/fixtures/trade_catalog/valid.json) passes.
#   2. Each case in invalid.json fails with its expected rule and no other.
#   3. Player ids and team codes come from the repo's own files.
#   4. The committed catalog passes, and the runner reads it without changing it.
#   5. Wiring: data manifest, pipeline stage, not a per-run web data file.
#
# Usage: Rscript tests/test_trade_catalog.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L
checks   <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
err <- function(expr) tryCatch({ force(expr); "" }, error = function(e) conditionMessage(e))

setwd(REPO_ROOT)
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
suppressPackageStartupMessages(library(jsonlite))
cfg <- new.env()
sys.source("config.R", envir = cfg)
source("R/trade_catalog.R")
source("tools/validate_trade_catalog.R")

read_fixture <- function(name) {
  fromJSON(file.path("tests", "fixtures", "trade_catalog", name), simplifyVector = FALSE)
}
teams <- cfg$NBA_TEAM_CROSSWALK$team
ids <- sprintf("9000%02d", 1:6)
codes <- function(problems) unique(sub(":.*$", "", problems))

cat("\n-- fixtures --\n")
valid <- read_fixture("valid.json")
problems <- validate_trade_catalog(valid, teams, ids)
ok("valid fixture has no problems", length(problems) == 0L)
if (length(problems)) cat(paste0("        ", problems), sep = "\n")

for (case in read_fixture("invalid.json")$cases) {
  got <- codes(validate_trade_catalog(list(schema_version = 1L, deals = case$deals), teams, ids))
  ok(sprintf("%s -> %s (got: %s)", case$name, case$expect, paste(got, collapse = ", ")),
     identical(got, case$expect))
}

cat("\n-- catalog envelope --\n")
ok("no deals key", identical(codes(validate_trade_catalog(list(schema_version = 1L), teams, ids)), "shape"))
ok("wrong schema_version", identical(codes(validate_trade_catalog(list(schema_version = 2L, deals = list()), teams, ids)), "shape"))
for (v in list("1", 1.5)) ok(paste("schema_version", deparse(v), "is rejected"), identical(codes(validate_trade_catalog(list(schema_version = v, deals = list()), teams, ids)), "shape"))

cat("\n-- what the site knows --\n")
ok("30 team codes", length(unique(teams)) == 30L)
tmp <- tempfile("tc_root"); dir.create(file.path(tmp, "data", "history"), recursive = TRUE)
writeLines(c("date,player_id", "2026-12-14,11", "2026-12-15,12"), file.path(tmp, "data", "history", "roster_history.csv"))
ok("missing id source stops", grepl("nba_prior_player_ids", err(tc_known_player_ids(tmp))))
writeLines(c("player_id,last_season", "13,2025", "11,2024"), file.path(tmp, "data", "nba_prior_player_ids.csv"))
ok("union of roster history and prior ids", setequal(tc_known_player_ids(tmp), c("11", "12", "13")))
ok("real sources load", length(tc_known_player_ids(REPO_ROOT)) > 1000L)

cat("\n-- committed catalog and runner --\n")
path <- file.path("web", "public", "data", "trade_catalog.json")
ok("committed catalog exists", file.exists(path))
before <- if (file.exists(path)) unname(tools::md5sum(path)) else NA
ok("runner passes on the committed catalog", identical(err(run_validate_trade_catalog()), ""))
ok("runner left the file unchanged", identical(before, unname(tools::md5sum(path))))
bad <- tempfile(fileext = ".json")
invisible(file.copy(file.path("tests", "fixtures", "trade_catalog", "valid.json"), bad))
ok("runner stops loudly on unknown ids", grepl("unknown_player", err(run_validate_trade_catalog(bad))))
writeLines("{not json", bad)
ok("runner stops on unreadable JSON", grepl("trade catalog", err(run_validate_trade_catalog(bad))))
ok("runner stops on a missing file", grepl("trade catalog", err(run_validate_trade_catalog(tempfile()))))

cat("\n-- wiring --\n")
ok("config path points at the catalog", identical(basename(cfg$WEB_JSON_TRADE_CATALOG %||% ""), "trade_catalog.json"))
ok("not a per-run web data file", !is.null(cfg$WEB_JSON_TRADE_CATALOG) &&
     !(cfg$WEB_JSON_TRADE_CATALOG %in% cfg$WEB_DATA_FILES))
dm <- new.env(); sys.source(file.path("tools", "write_data_manifest.R"), envir = dm)
ok("manifest spec is static", nzchar(dm$DM_SPEC[["trade_catalog.json"]]$static_reason %||% ""))
ok("manifest has a description", "trade_catalog.json" %in% names(dm$DM_DESCRIPTIONS))
pipe <- readLines("run_full_pipeline.R", warn = FALSE)
ok("pipeline runs the validator as a reported stage",
   any(grepl("strict_failures <- c\\(strict_failures, \"tools/validate_trade_catalog.R\"\\)", pipe)))

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
quit(status = if (failures) 1L else 0L)
