# ==============================================================================
# tests/testthat/test-teams-index.R -- My Teams team list (front-office#316, MT-5)
#
# tools/build_teams_index.R builds web/public/data/teams_index.json from the
# pipeline's team reference table (get_canonical_mlb_teams() in
# tools/export_web_data.R). Checks the builder's rules on fixtures, then the
# published file against the published data it must agree with.
# ==============================================================================

if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages({ library(testthat); library(jsonlite) })
dir.create("logs", showWarnings = FALSE)
Sys.setenv(MLB_SKIP_MANIFEST_AUTORUN = "1")
source("logging_utils.R")
source("config.R")
source("tools/build_teams_index.R")

ti_published <- function() jsonlite::fromJSON(WEB_JSON_TEAMS_INDEX, simplifyVector = FALSE)
ti_published_codes <- function() vapply(ti_published()$teams, function(r) r$team, "")

test_that("the reference table is read from tools/export_web_data.R without running it", {
  # The full suite runs in one R session, so another test file may already have
  # sourced the exporter. Compare the global environment before and after instead.
  before <- ls(globalenv(), all.names = TRUE)
  ref <- ti_reference_table()
  expect_s3_class(ref, "data.frame")
  expect_identical(nrow(ref), 30L)
  expect_true(all(c("team", "team_name", "full_name") %in% names(ref)))
  # Parsing must not have defined the exporter's other functions here.
  expect_identical(setdiff(ls(globalenv(), all.names = TRUE), before), character(0))
})

test_that("build_teams_index maps team / full_name / team_name and sorts by team", {
  ref <- ti_reference_table()
  idx <- build_teams_index(ref, now = as.POSIXct("2027-01-02 03:04:05", tz = "UTC"))
  expect_identical(idx$generated_at, "2027-01-02T03:04:05Z")
  codes <- vapply(idx$teams, function(r) r$team, "")
  expect_identical(codes, sort(ref$team))
  nyy <- idx$teams[[which(codes == "NYY")]]
  expect_identical(nyy, list(team = "NYY", name = "New York Yankees", short_name = "Yankees"))
  for (r in idx$teams) expect_identical(names(r), c("team", "name", "short_name"))
})

test_that("build_teams_index refuses a bad table, so nothing bad is published", {
  ref <- ti_reference_table()
  expect_error(build_teams_index(ref[1:29, ]), "29 teams")
  dup <- ref; dup$team[2] <- dup$team[1]
  expect_error(build_teams_index(dup), "duplicated")
  blank <- ref; blank$full_name[3] <- " "
  expect_error(build_teams_index(blank), "empty field")
  expect_error(build_teams_index(ref[, c("team", "full_name")]), "columns")
  expect_error(build_teams_index(ref, route_teams = c(ref$team[-1], "XXX")), "differ")
  expect_silent(build_teams_index(ref, route_teams = rev(ref$team)))
})

test_that("run_build_teams_index writes the file and checks it against projections_season_teams.json", {
  d <- tempfile("ti_"); dir.create(d)
  ref <- ti_reference_table()
  jsonlite::write_json(data.frame(team = ref$team), file.path(d, "projections_season_teams.json"))
  out <- run_build_teams_index(data_dir = d, now = as.POSIXct("2027-01-02", tz = "UTC"))
  j <- jsonlite::fromJSON(out, simplifyVector = FALSE)
  expect_identical(names(j), c("generated_at", "teams"))
  expect_length(j$teams, 30L)
  # A route list that disagrees stops the stage and leaves no new file behind.
  unlink(out)
  jsonlite::write_json(data.frame(team = c(ref$team[-1], "OAK")), file.path(d, "projections_season_teams.json"))
  expect_error(run_build_teams_index(data_dir = d), "differ")
  expect_false(file.exists(file.path(d, TEAMS_INDEX_FILENAME)))
})

test_that("published teams_index.json lists the 30 current teams, as the producer builds them", {
  j <- ti_published()
  expect_true(grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", j$generated_at))
  expect_identical(names(j)[1], "generated_at")  # publish_web.R reads the stamp from the first 4096 bytes
  expect_length(j$teams, 30L)
  rebuilt <- build_teams_index(ti_reference_table())
  expect_identical(j$teams, rebuilt$teams)
})

test_that("published team codes match the team pages and landing_digest.json's codes", {
  codes <- ti_published_codes()
  # Team-page routes: one per projections_season_teams.json row.
  routes <- jsonlite::fromJSON(WEB_JSON_PROJECTIONS_SEASON_TEAMS, simplifyVector = TRUE)$team
  expect_setequal(codes, routes)
  # landing_digest.json takes its team codes from matchups/week-NN.json
  # (tools/export_landing_digest.R, ld_read_prediction_log), so those codes must all be here ...
  wk <- list.files(WEB_MATCHUPS_DIR, pattern = "^week-[0-9]+[.]json$", full.names = TRUE)
  expect_gt(length(wk), 0L)
  logged <- unique(unlist(lapply(wk, function(f) {
    d <- jsonlite::fromJSON(f, simplifyVector = TRUE)
    if (is.data.frame(d) && nrow(d)) c(d$home_team, d$away_team) else character(0)
  })))
  expect_setequal(codes, logged)
  # ... and so must every team code in the published digest itself.
  dig <- jsonlite::fromJSON(WEB_JSON_LANDING_DIGEST, simplifyVector = FALSE)
  in_digest <- character(0)
  for (g in c(dig$today, dig$yesterday)) in_digest <- c(in_digest, g$home, g$away)  # site codes (strings)
  for (w in dig$movers$windows) for (it in w$items) in_digest <- c(in_digest, it$team)
  expect_true(all(unique(unlist(in_digest)) %in% codes),
              info = paste(setdiff(unique(unlist(in_digest)), codes), collapse = ","))
})

test_that("config: teams_index.json is published, live off-season and never frozen", {
  expect_true(WEB_JSON_TEAMS_INDEX %in% WEB_DATA_FILES)
  expect_true(WEB_JSON_TEAMS_INDEX %in% WEB_DATA_FILES_OFFSEASON)
  expect_false("teams_index.json" %in% WEB_DATA_SEASON_FILES)
  expect_identical(mlb_data_lifecycle("teams_index.json")[["teams_index.json"]]$lifecycle, "live")
})

test_that("data_manifest.json lists teams_index.json as a live, not-game-dated file", {
  m <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, "data_manifest.json"), simplifyVector = FALSE)
  e <- Filter(function(x) identical(x$file, "teams_index.json"), m$datasets)
  expect_length(e, 1L)
  e <- e[[1]]
  expect_identical(e$lifecycle, "live")
  expect_identical(e$stamp_source, "payload:generated_at")
  expect_identical(e$generated_at, ti_published()$generated_at)
  expect_identical(e$through_date_source, "not_game_dated")
  expect_identical(e$content_sha256, unname(as.character(tools::sha256sum(WEB_JSON_TEAMS_INDEX))))
  expect_true(nzchar(e$description))
})

test_that("the publish gate's banned-term scan and lifecycle check pass on the published file", {
  pw <- new.env()
  sys.source("tools/publish_web.R", envir = pw)
  z <- pw$.assert_zero_betting(WEB_JSON_TEAMS_INDEX)
  expect_true(z$pass, info = paste(z$violations, collapse = "; "))
  lc <- pw$.assert_lifecycle()
  expect_true(lc$pass, info = paste(lc$problems, collapse = "; "))
})
