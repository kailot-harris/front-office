# MLB-Analytics#326: an evening baseline promote (asOf after 00:00 UTC, still
# the previous evening in Eastern time) used to make the default start date the
# next UTC day, so the next morning's run asked for a one-day window and failed
# on a quiet day. The start is now the local date of asOf, capped at yesterday,
# with a seven-day fallback when asOf does not parse.
#
# Baselines are written to temp files only; the real cache/ is never touched.

.load_ingest_sources_326 <- function(envir, path = Sys.getenv("INGEST_SOURCES_326_PATH")) {
  if (!nzchar(path)) {
    candidates <- c(
      file.path(getwd(), "tools", "offseason", "ingest_sources.R"),
      file.path(getwd(), "..", "..", "tools", "offseason", "ingest_sources.R")
    )
    path <- candidates[file.exists(candidates)][1L]
  }
  stopifnot(!is.na(path))
  source(normalizePath(path, winslash = "/", mustWork = TRUE), local = envir)
}

.start_date_326 <- function(as_of, today, .env = parent.frame()) {
  withr::local_envvar(TZ = "America/New_York", .local_envir = .env)
  env <- new.env()
  .load_ingest_sources_326(env)
  baseline <- withr::local_tempfile(fileext = ".json", .local_envir = .env)
  writeLines(jsonlite::toJSON(list(asOf = as_of), auto_unbox = TRUE), baseline)
  # Stub Sys.Date() as well, so the code under test sees `today` whether or
  # not it accepts a `today` argument.
  env$Sys.Date <- function() as.Date(today)
  args <- list(baseline_path = baseline)
  if ("today" %in% names(formals(env$derive_default_start_date))) args$today <- as.Date(today)
  do.call(env$derive_default_start_date, args)
}

test_that("case 1: normal morning run keeps the asOf date", {
  expect_identical(.start_date_326("2026-12-25T12:00:34Z", "2026-12-26"), "2026-12-25")
})

test_that("case 2: evening promote uses the local date (the Dec 23 failure)", {
  expect_identical(.start_date_326("2026-12-23T00:23:02Z", "2026-12-23"), "2026-12-22")
})

test_that("case 3: rerun the same evening starts at least one day back", {
  expect_identical(.start_date_326("2026-12-23T00:23:02Z", "2026-12-22"), "2026-12-21")
})

test_that("case 4: rerun after the 07:00 run starts at least one day back", {
  expect_identical(.start_date_326("2026-12-26T12:00:33Z", "2026-12-26"), "2026-12-25")
})

test_that("case 5: evening promote, then a day off", {
  expect_identical(.start_date_326("2026-12-23T00:23:02Z", "2026-12-24"), "2026-12-22")
})

test_that("case 6: an asOf that does not parse falls back to seven days back", {
  unparsed <- "2026-12-23T00:23:02.123Z"
  expect_true(is.na(as.POSIXct(unparsed, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")))
  expect_identical(.start_date_326(unparsed, "2026-12-23"), "2026-12-16")
})
