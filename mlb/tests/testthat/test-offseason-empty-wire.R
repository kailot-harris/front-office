# A day with no MLB transactions comes back from statsapi as
# {"transactions": []}. jsonlite turns that into an empty list, not a data
# frame, and ingest_all() used to crash on it ("incorrect number of
# dimensions"), which stopped the weekly off-season run on 2026-12-08.

.load_ingest_sources <- function(envir) {
  old_wd <- getwd()
  on.exit(setwd(old_wd), add = TRUE)
  candidates <- c(
    file.path(old_wd, "tools", "offseason", "ingest_sources.R"),
    file.path(old_wd, "..", "..", "tools", "offseason", "ingest_sources.R")
  )
  target <- candidates[file.exists(candidates)][1L]
  stopifnot(!is.na(target))
  source(normalizePath(target, winslash = "/", mustWork = TRUE), local = envir)
}

test_that("ingest_all treats an empty transactions wire as zero items", {
  env <- new.env()
  .load_ingest_sources(env)

  tmp <- tempfile("empty_wire_")
  dir.create(file.path(tmp, "cache"), recursive = TRUE)
  snapshot <- file.path(tmp, "wire.json")
  writeLines('{"copyright": "x", "transactions": []}', snapshot)
  env$PROJECT_DIR <- tmp

  old_wd <- getwd()
  on.exit(setwd(old_wd), add = TRUE)
  res <- suppressWarnings(suppressMessages(env$ingest_all(
    start_date = as.Date("2026-12-09"), end_date = as.Date("2026-12-09"),
    replay_snapshot = snapshot, mock_teams_fail = TRUE, mock_beat_fail = TRUE
  )))

  manifest <- jsonlite::fromJSON(file.path(tmp, "cache", "ingestion_manifest.json"))
  expect_identical(as.integer(manifest$adapters$league_wire$items_found), 0L)
  expect_false(file.exists(file.path(tmp, "cache", "offseason_wire_items.json")))
})
