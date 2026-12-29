# ==============================================================================
# tests/test_live_accountability.R - live_accountability.json, the public model
# accountability export (NFL_analytics#306). Offline, base R plus jsonlite; writes only
# to tempdir(). cache/prediction_accuracy_log.rds is untracked, so every filter case runs
# against synthetic log rows and only the committed JSON is read from the repo.
#   1. the filter: LOGGED_PREGAME only, in the window, with both a pick and a result
#   2. the payload: envelope, ordering, one flat row per graded game
#   3. the start date is the single config.R value, surfaced through live_params.json
#   4. the committed JSON agrees with the start date; pipeline / manifest wiring
# Run: Rscript tests/test_live_accountability.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source("export_live_accountability.R")

SINCE <- LIVE_ACCOUNTABILITY_START_DATE
NOW <- as.POSIXct("2026-12-07 02:00:00", tz = "UTC")

# One synthetic log row per case the filter has to decide.
log_row <- function(game_id, gameday = "2026-11-23", log_source = "LOGGED_PREGAME",
                    predicted_winner = "BUF", actual_winner = "BUF", home_win_prob = 0.6,
                    prediction_correct = TRUE) {
  data.frame(game_id = game_id, gameday = gameday, home_team = "BUF", away_team = "KC",
             log_source = log_source, predicted_winner = predicted_winner,
             home_win_prob = home_win_prob, actual_winner = actual_winner,
             prediction_correct = prediction_correct, stringsAsFactors = FALSE)
}

# ---- 1. the filter ------------------------------------------------------------------------
fake_log <- do.call(rbind, list(
  log_row("2026_11_KC_BUF"),
  log_row("2026_12_KC_BUF", gameday = "2026-11-30", predicted_winner = "KC", actual_winner = "BUF", prediction_correct = FALSE),
  log_row("2026_11_LV_DEN", log_source = "BACKTEST_PREWEEK"),                      # not a forecast
  log_row("2026_02_LV_DEN", gameday = "2026-09-14"),                               # before the window
  log_row("2026_14_NYJ_MIA", gameday = "2026-12-13", actual_winner = NA),          # not played yet
  log_row("2026_15_KC_BUF", gameday = "2026-12-20", actual_winner = NA, prediction_correct = NA),     # tie (#460)
  log_row("2026_16_KC_BUF", gameday = "2026-12-20", actual_winner = "TIE", prediction_correct = FALSE), # tie, old grade
  log_row("2026_14_SEA_SF", gameday = "2026-12-13", predicted_winner = NA),        # no logged pick
  log_row("2026_14_DAL_PHI", gameday = "2026-12-13", home_win_prob = NA)           # no logged probability
))
rows <- lac_gradable_rows(fake_log, SINCE)
ok("LA-01 keeps only the two graded LOGGED_PREGAME games in the window",
   nrow(rows) == 2L && setequal(rows$game_id, c("2026_11_KC_BUF", "2026_12_KC_BUF")),
   paste(rows$game_id, collapse = ", "))
ok("LA-02 a BACKTEST_PREWEEK row is never exported",
   !("2026_11_LV_DEN" %in% rows$game_id) &&
     nrow(lac_gradable_rows(log_row("x", log_source = "BACKTEST_PREWEEK"), SINCE)) == 0L)
ok("LA-03 the window is inclusive of the start date and excludes the day before",
   nrow(lac_gradable_rows(log_row("x", gameday = SINCE), SINCE)) == 1L &&
     nrow(lac_gradable_rows(log_row("x", gameday = as.character(as.Date(SINCE) - 1)), SINCE)) == 0L)
ok("LA-04 rows come out oldest first",
   identical(rows$gameday, sort(rows$gameday)))
ok("LA-05 a log missing a needed column stop()s rather than exporting a partial row",
   inherits(tryCatch(lac_gradable_rows(fake_log[, setdiff(names(fake_log), "home_win_prob")], SINCE),
                     error = identity), "error"))

# ---- 2. the payload ----------------------------------------------------------------------
p <- build_live_accountability(fake_log, SINCE, now = NOW, commit = NA_character_)
ok("LA-10 envelope: schema version, UTC stamp, start date and a count that matches",
   identical(p$schema_version, LIVE_ACCOUNTABILITY_SCHEMA_VERSION) &&
     identical(p$generated_at, "2026-12-07T02:00:00Z") &&
     identical(p$since_date, SINCE) && identical(p$game_count, length(p$games)) && p$game_count == 2L)
g <- p$games[[1]]
ok("LA-11 each game carries exactly the fields the browser reads",
   setequal(names(g), c("game_id", "game_date", "home_team", "away_team", "is_completed",
                        "projection_basis", "predicted_winner", "home_win_prob",
                        "actual_winner", "correct")),
   paste(names(g), collapse = ", "))
ok("LA-12 every exported row is marked completed on the logged pre-game basis",
   all(vapply(p$games, function(x) isTRUE(x$is_completed) && identical(x$projection_basis, "logged_pregame"), logical(1))))
ok("LA-13 the verdict agrees with the teams published next to it",
   all(vapply(p$games, function(x) identical(x$correct, x$predicted_winner == x$actual_winner), logical(1))))
ok("LA-14 an empty log yields a valid, empty payload rather than an error",
   { e <- build_live_accountability(fake_log[0, ], SINCE, now = NOW, commit = NA_character_)
     e$game_count == 0L && length(e$games) == 0L && identical(e$since_date, SINCE) })
tmp <- file.path(tempdir(), "live_accountability_test.json")
ok("LA-15 run_export_live_accountability() writes readable JSON from a log file",
   { f <- file.path(tempdir(), "lac_log.rds"); saveRDS(fake_log, f)
     s <- file.path(tempdir(), "lac_sched.rds")
     saveRDS(data.frame(game_id = fake_log$game_id, season = as.integer(substr(fake_log$game_id, 1, 4)),
                        game_type = "REG"), s)
     run_export_live_accountability(out_file = tmp, log_file = f, since = SINCE, schedule_file = s)
     j <- jsonlite::fromJSON(tmp, simplifyVector = FALSE)
     j$game_count == 2L && length(j$games) == 2L })
ok("LA-16 a missing log file stop()s instead of writing an empty file",
   inherits(tryCatch(run_export_live_accountability(out_file = tmp, log_file = file.path(tempdir(), "nope.rds")),
                     error = identity), "error"))

# ---- 3. no re-typed start date -----------------------------------------------------------
assigns <- grep("^LIVE_ACCOUNTABILITY_START_DATE\\s*<-", readLines("config.R", warn = FALSE), value = TRUE)
ok("LA-20 the start date is assigned exactly once, in config.R, with the value in use",
   length(assigns) == 1L && grepl(sprintf('"%s"', SINCE), assigns[1], fixed = TRUE),
   paste(assigns, collapse = " | "))
exp_src <- paste(readLines("export_live_accountability.R", warn = FALSE), collapse = "\n")
ok("LA-21 the exporter reads the date from config.R, never a literal",
   !grepl(SINCE, exp_src, fixed = TRUE) && grepl("LIVE_ACCOUNTABILITY_START_DATE", exp_src, fixed = TRUE))
source("export_live_params.R")
lp <- build_live_params(now = NOW, commit = NA_character_)
ok("LA-22 live_params.json surfaces the same start date, with its provenance",
   identical(lp$accountability_start_date, SINCE) &&
     identical(lp$sources$accountability_start_date, "config.R LIVE_ACCOUNTABILITY_START_DATE"))

# A whole number read back from JSON is an integer while a constant or computed value is a double,
# so identical() calls 1L and 1 different. Compare by value; NULL on one side only still fails
# (NFL_analytics#445).
same_number <- function(a, b) {
  if (is.null(a) || is.null(b)) return(is.null(a) && is.null(b))
  # Both sides must be numbers: as.numeric() alone would accept the string "1" or TRUE, which
  # identical() rejected. integer against double is the one difference we mean to forgive.
  is.numeric(a) && is.numeric(b) && length(a) == 1L && length(b) == 1L && isTRUE(a == b)
}
# The published envelope as it is read back: written with the exporter's JSON options, parsed
# without simplification.
via_json <- function(...) fromJSON(toJSON(list(...), auto_unbox = TRUE, null = "null", digits = NA), simplifyVector = FALSE)
version_agrees <- function(j, expected) same_number(j$schema_version, expected)
ok("LA-30a: a version read back from JSON agrees with LIVE_ACCOUNTABILITY_SCHEMA_VERSION", version_agrees(via_json(schema_version = LIVE_ACCOUNTABILITY_SCHEMA_VERSION), LIVE_ACCOUNTABILITY_SCHEMA_VERSION))
ok("LA-30b: a whole-number version agrees with the same value held as a double", version_agrees(via_json(schema_version = 1L), 1))
ok("LA-30c: a different version is caught, either way round", !version_agrees(via_json(schema_version = 2L), 1) && !version_agrees(via_json(schema_version = 1L), 2))
ok("LA-30d: a missing version, or a missing expected value, is caught", !version_agrees(via_json(other = 1L), 1) && !version_agrees(via_json(schema_version = 1L), NULL))
ok("LA-30e: a version published as text or as TRUE is caught, not coerced", !version_agrees(via_json(schema_version = "1"), 1) && !version_agrees(via_json(schema_version = TRUE), 1) && !version_agrees(via_json(schema_version = 1L), "1"))
# NULL against NULL passes, as identical(NULL, NULL) did: nothing is published and nothing is expected, so
# the two agree. That cannot hide a real miss at the call site, whose expected side is a config.R
# constant (never NULL); a missing published version is caught by LA-30d above.
ok("LA-30f: NULL against NULL agrees (pinned), NULL against a value does not", same_number(NULL, NULL) && !same_number(NULL, 1L) && !same_number(1L, NULL))

# ---- 4. committed file and wiring --------------------------------------------------------
committed <- WEB_JSON_LIVE_ACCOUNTABILITY
ok("LA-30 committed live_accountability.json exists and agrees with config.R",
   { if (!file.exists(committed)) FALSE else {
       j <- jsonlite::fromJSON(committed, simplifyVector = FALSE)
       identical(j$since_date, SINCE) && version_agrees(j, LIVE_ACCOUNTABILITY_SCHEMA_VERSION) &&
         j$game_count == length(j$games) &&
         all(vapply(j$games, function(x) identical(x$projection_basis, "logged_pregame") &&
                      as.character(x$game_date) >= SINCE, logical(1)))
     } }, committed)
pipe <- paste(readLines("run_full_pipeline.R", warn = FALSE), collapse = "\n")
ok("LA-31 the pipeline runs the export after the stage that logs forecasts",
   grepl('run_stage("export_live_accountability.R"', pipe, fixed = TRUE) &&
     grepl('call_fn = "run_export_live_accountability"', pipe, fixed = TRUE) &&
     grepl("output = WEB_JSON_LIVE_ACCOUNTABILITY, strict_output = TRUE", pipe, fixed = TRUE) &&
     regexpr('run_stage("prediction_accuracy_logger.R"', pipe, fixed = TRUE) <
       regexpr('run_stage("export_live_accountability.R"', pipe, fixed = TRUE))
source(file.path("tools", "write_data_manifest.R"))
man <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, DATA_MANIFEST_FILENAME), simplifyVector = FALSE)
ok("LA-32 manifest spec, description and data_manifest.json list live_accountability.json",
   "live_accountability.json" %in% names(DATA_MANIFEST_SPECS) &&
     nzchar(DM_DESCRIPTIONS[["live_accountability.json"]] %||% "") &&
     identical(man$datasets[["live_accountability.json"]]$builder, "export_live_accountability.R"))

cat(sprintf("\n%s: %d failure(s)\n", if (failures == 0L) "PASS" else "FAIL", failures))
if (failures > 0L) quit(status = 1L)
