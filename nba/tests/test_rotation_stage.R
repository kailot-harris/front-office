# ==============================================================================
# tests/test_rotation_stage.R
# The isolated rotation stage, build_rotation_dataset.R (NBA_analytics#305, R6).
#
# Forced failure: with the cards export stubbed to error for one team, that
# team's published files stay byte-identical, the other team's files update,
# the stage logs ">>> [ROTATION-FAILED]" and returns normally, and
# run_stage() (taken from run_full_pipeline.R) reports it COMPLETED so the
# pipeline goes on. Also: only the current season's stints are built; a
# team's other-season stints are deleted only after its current-season
# publish succeeded (and kept when it failed), index.json lists only the
# seasons that still have stint files, a build that fails validation is never
# swapped in, and an index failure keeps the old index.
#
# Runs without cache/ on CI: every exporter is a stub writing the test-only
# fixtures of tests/fixtures/rotation_stage_fixture.R, into temporary copies
# of a published directory. Nothing under web/public/data/ is touched.
#
# Plain script like the other tests/test_*.R files (PASS/FAIL lines, non-zero
# exit on failure).
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- normalizePath(".", winslash = "/", mustWork = TRUE)
if (!file.exists(file.path(REPO_ROOT, "build_rotation_dataset.R"))) {
  REPO_ROOT <- normalizePath(file.path(REPO_ROOT, ".."), winslash = "/", mustWork = TRUE)
}
setwd(REPO_ROOT)

checks <- 0L
failures <- 0L
ok <- function(desc, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) {
    cat(sprintf("  PASS  %s\n", desc))
  } else {
    failures <<- failures + 1L
    cat(sprintf("  FAIL  %s\n", desc))
  }
}

source(file.path(REPO_ROOT, "config.R"))
CURRENT_SEASON <- 2027L   # the fixtures are 2026-27 files
source(file.path(REPO_ROOT, "build_rotation_dataset.R"))
source(file.path(REPO_ROOT, "rotation_file_checks.R"))
source(file.path(REPO_ROOT, "tests", "fixtures", "rotation_stage_fixture.R"))

real_publish_dir <- file.path(WEB_DATA_DIR, "rotations")
real_publish_before <- if (dir.exists(real_publish_dir)) tools::md5sum(list.files(real_publish_dir, full.names = TRUE)) else NULL

NEW_STAMP <- "2026-12-02T09:00:00Z"
guard_off <- function(d) validate_rotation_files(d, fixture_guard = FALSE)

# Stub exporters writing the fixtures with a new stamp. fail_cards: teams whose
# cards export errors. calls: records every stints export (team, season).
make_stubs <- function(fail_cards = character(0), fail_index = FALSE, cards_obj = NULL) {
  calls <- new.env(); calls$stints <- character(0)
  list(calls = calls, exporters = list(
    stints = function(team, season, out_dir) {
      calls$stints <- c(calls$stints, sprintf("%s %d", team, season))
      lbl <- .rds_label(season)
      write_rotation_fixture(rotation_fixture_obj(REPO_ROOT, "stints", team, lbl, NEW_STAMP),
                             file.path(out_dir, sprintf("%s_stints_%s.json", tolower(team), lbl)))
    },
    cards = function(team, season, out_dir, stints_path) {
      if (team %in% fail_cards) stop(sprintf("forced failure for %s", team))
      obj <- if (is.null(cards_obj)) rotation_fixture_obj(REPO_ROOT, "cards", team, generated_at = NEW_STAMP) else cards_obj(team)
      write_rotation_fixture(obj, file.path(out_dir, sprintf("%s_cards.json", tolower(team))))
    },
    map = function(team, season, out_dir, stints_path) {
      write_rotation_fixture(rotation_fixture_obj(REPO_ROOT, "map", team, generated_at = NEW_STAMP),
                             file.path(out_dir, sprintf("%s_map.json", tolower(team))))
    },
    index = function(out_dir, current_season) {
      if (fail_index) stop("forced index failure")
      export_rotation_index(out_dir, current_season = current_season, generated_at = as.POSIXct(NEW_STAMP, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
    }))
}

capture <- function(expr) {
  msgs <- character(0); err <- NULL
  val <- withCallingHandlers(tryCatch(expr, error = function(e) { err <<- e; NULL }),
                             message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") })
  list(value = val, messages = msgs, error = err)
}
md5_of <- function(dir, files) unname(tools::md5sum(file.path(dir, files)))
stamp_of <- function(path) jsonlite::fromJSON(path, simplifyVector = FALSE)$generated_at

nyk_cur <- c("nyk_stints_2026-27.json", "nyk_cards.json", "nyk_map.json")
lal_cur <- c("lal_stints_2026-27.json", "lal_cards.json", "lal_map.json")

# ------------------------------------------------------------------------------
cat("1. Forced failure in NYK's cards export\n")
pub <- rotation_fixture_dir(REPO_ROOT)
# Stale previous-season stints for both teams, as published before this change.
for (tm in c("NYK", "LAL")) {
  write_rotation_fixture(rotation_fixture_obj(REPO_ROOT, "stints", tm, "2025-26"),
                         file.path(pub, sprintf("%s_stints_2025-26.json", tolower(tm))))
}
ok("fixture publish dir is structurally valid before the run", length(guard_off(pub)) == 0L)
nyk_before <- md5_of(pub, c(nyk_cur, "nyk_stints_2025-26.json"))
lal_before <- md5_of(pub, lal_cur)
s <- make_stubs(fail_cards = "NYK")
r <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub,
                                  exporters = s$exporters, validator = guard_off))
ok("the stage does not throw", is.null(r$error))
ok("NYK is reported failed and LAL published", identical(r$value$failed, "NYK") && identical(r$value$ok, "LAL"))
ok("NYK's old files (current and stale previous season) are byte-identical",
   identical(md5_of(pub, c(nyk_cur, "nyk_stints_2025-26.json")), nyk_before))
ok("every LAL current-season file was replaced", all(md5_of(pub, lal_cur) != lal_before))
ok("LAL's files carry the new stamp", all(vapply(file.path(pub, lal_cur), stamp_of, character(1)) == NEW_STAMP))
ok("the failure is logged with the isolated tag",
   any(grepl("^>>> \\[ROTATION-FAILED\\] NYK 2026-27: forced failure for NYK", r$messages)))
ok("the tag says the old files are kept", any(grepl("previously published files are kept", r$messages, fixed = TRUE)))
ok("no [FAILED]/[FAIL]/[WARN] stage-warning shape is logged",
   !any(grepl(">>> \\[(WARN|FAIL|FAILED)\\]", r$messages)))
ok("only current-season stints were built", identical(sort(s$calls$stints), c("LAL 2027", "NYK 2027")))
ok("LAL's stale 2025-26 stints were deleted after its publish", !file.exists(file.path(pub, "lal_stints_2025-26.json")))
ok("the deletion is logged", any(grepl("^>>> \\[ROTATION\\] LAL: deleted lal_stints_2025-26[.]json", r$messages)))
ok("NYK (failed) keeps its stale stints and logs no deletion",
   file.exists(file.path(pub, "nyk_stints_2025-26.json")) && !any(grepl("NYK: deleted", r$messages, fixed = TRUE)))
ok("no stale-stints deletion failure is logged", !any(grepl("stale stints", r$messages, fixed = TRUE)))
idx <- jsonlite::fromJSON(file.path(pub, "index.json"), simplifyVector = FALSE)
ok("index.json was rewritten and still lists 2025-26 while NYK's stale file remains",
   identical(idx$generated_at, NEW_STAMP) && identical(unlist(idx$seasons), c("2026-27", "2025-26")))
ok("no hidden temporary files are left in the published dir",
   !length(list.files(pub, all.files = TRUE, no.. = TRUE, pattern = "^[.]")))
ok("the published dir is still structurally valid", length(guard_off(pub)) == 0L)

# ------------------------------------------------------------------------------
cat("1b. A clean run deletes every stale season and the index lists the current season only\n")
s1b <- make_stubs()
r1b <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub,
                                    exporters = s1b$exporters, validator = guard_off))
ok("both teams publish", setequal(r1b$value$ok, c("NYK", "LAL")) && !length(r1b$value$failed))
ok("NYK's stale 2025-26 stints are deleted on the next successful run",
   !file.exists(file.path(pub, "nyk_stints_2025-26.json")) &&
     any(grepl("^>>> \\[ROTATION\\] NYK: deleted nyk_stints_2025-26[.]json", r1b$messages)))
ok("the published dir holds exactly index, cards, map and current stints per team",
   setequal(list.files(pub), c("index.json", nyk_cur, lal_cur)))
idx1b <- jsonlite::fromJSON(file.path(pub, "index.json"), simplifyVector = FALSE)
ok("index.json seasons is the current season only", identical(unlist(idx1b$seasons), "2026-27"))
ok("the published dir is structurally valid after the deletions", length(guard_off(pub)) == 0L)

cat("1c. Stale-stints deletion touches only <team>_stints_<YYYY-YY>.json of that team\n")
d1c <- tempfile("rot_stale_"); dir.create(d1c)
keep1c <- c("nyk_stints_2026-27.json", "nyk_cards.json", "nyk_map.json", "index.json",
            "bos_stints_2025-26.json", "nyk_stints_2025-26.json.bak", "nyk_stints_2025.json",
            "xnyk_stints_2025-26.json", ".nyk_stints_2025-26.json.old")
gone1c <- c("nyk_stints_2025-26.json", "nyk_stints_2024-25.json")
invisible(file.create(file.path(d1c, c(keep1c, gone1c))))
r1c <- capture(rotation_remove_stale_stints("NYK", 2027L, d1c))
ok("both stale NYK seasons are deleted and returned",
   setequal(r1c$value, gone1c) && !any(file.exists(file.path(d1c, gone1c))))
ok("every other file is left alone", all(file.exists(file.path(d1c, keep1c))))
ok("each deletion is logged", sum(grepl("^>>> \\[ROTATION\\] NYK: deleted ", r1c$messages)) == 2L)
r1d <- capture(rotation_remove_stale_stints("NYK", 2027L, file.path(d1c, "absent")))
ok("an absent directory deletes nothing and does not throw", is.null(r1d$error) && !length(r1d$value))

# ------------------------------------------------------------------------------
cat("2. Through run_stage(): the pipeline goes on\n")
pexprs <- parse(file.path(REPO_ROOT, "run_full_pipeline.R"), keep.source = FALSE)
for (e in pexprs) {
  if (is.call(e) && identical(e[[1]], as.name("<-")) &&
      as.character(e[[2]]) %in% c(".check_stage_output", "run_stage")) eval(e, globalenv())
}
ok("run_stage() and .check_stage_output() were taken from run_full_pipeline.R",
   exists("run_stage", mode = "function") && exists(".check_stage_output", mode = "function"))
pub2 <- rotation_fixture_dir(REPO_ROOT)
nyk2_before <- md5_of(pub2, nyk_cur)
wrapper <- tempfile("rotation_stage_wrapper_", fileext = ".R")
writeLines(c(sprintf("source('%s')", file.path(REPO_ROOT, "build_rotation_dataset.R")),
             "rotation_stage_under_test <- function() run_rotation_dataset(teams = c('NYK', 'LAL'), season = 2027L,",
             "  publish_dir = .rot_test_pub, exporters = .rot_test_stubs, validator = .rot_test_validator)"), wrapper)
.rot_test_pub <- pub2
.rot_test_stubs <- make_stubs(fail_cards = "NYK")$exporters
.rot_test_validator <- guard_off
warns <- character(0)
r2 <- withCallingHandlers(
  capture(run_stage(wrapper, "rotation stage under test", call_fn = "rotation_stage_under_test")),
  warning = function(w) { warns <<- c(warns, conditionMessage(w)); invokeRestart("muffleWarning") })
after_stage <- "next stage ran"
ok("run_stage() returns TRUE for a stage with an isolated team failure", isTRUE(r2$value))
ok("run_stage() logged COMPLETED", any(grepl("[COMPLETED]", r2$messages, fixed = TRUE)))
ok("run_stage() raised no [FAILED] warning", !any(grepl("[FAILED]", warns, fixed = TRUE)))
ok("the isolated tag reached the log", any(grepl("[ROTATION-FAILED] NYK", r2$messages, fixed = TRUE)))
ok("code after the stage runs", identical(after_stage, "next stage ran"))
ok("NYK's files untouched through run_stage()", identical(md5_of(pub2, nyk_cur), nyk2_before))

# ------------------------------------------------------------------------------
cat("3. A build that fails validation is never swapped in\n")
pub3 <- rotation_fixture_dir(REPO_ROOT)
before3 <- md5_of(pub3, c(nyk_cur, lal_cur))
r3 <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub3,
                                   exporters = make_stubs()$exporters))   # default validator: guard on
ok("with the synthetic-data guard on, both fixture builds are rejected",
   setequal(r3$value$failed, c("NYK", "LAL")) && !length(r3$value$ok))
ok("the rejection names the fixture marker", any(grepl("test-fixture marker", r3$messages, fixed = TRUE)))
ok("every old team file is byte-identical", identical(md5_of(pub3, c(nyk_cur, lal_cur)), before3))
bad_cards <- function(team) {
  o <- rotation_fixture_obj(REPO_ROOT, "cards", team, generated_at = NEW_STAMP)
  if (identical(team, "NYK")) o$cards[[1]]$stat <- "usage"   # a Style stat
  o
}
pub3b <- rotation_fixture_dir(REPO_ROOT)
nyk3b <- md5_of(pub3b, nyk_cur)
r3b <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub3b,
                                    exporters = make_stubs(cards_obj = bad_cards)$exporters, validator = guard_off))
ok("a Style card fails NYK's validation and keeps its old files",
   identical(r3b$value$failed, "NYK") && identical(md5_of(pub3b, nyk_cur), nyk3b))
ok("LAL still updates", identical(r3b$value$ok, "LAL") && identical(stamp_of(file.path(pub3b, "lal_cards.json")), NEW_STAMP))

# ------------------------------------------------------------------------------
cat("4. Index failure and a first run into an absent directory\n")
pub4 <- rotation_fixture_dir(REPO_ROOT)
idx_before <- md5_of(pub4, "index.json")
r4 <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub4,
                                   exporters = make_stubs(fail_index = TRUE)$exporters, validator = guard_off))
ok("an index failure keeps the old index", identical(md5_of(pub4, "index.json"), idx_before) && isFALSE(r4$value$index))
ok("an index failure is tagged", any(grepl("[ROTATION-FAILED] index.json", r4$messages, fixed = TRUE)))
ok("the teams still update", setequal(r4$value$ok, c("NYK", "LAL")))
pub5 <- file.path(tempfile("rot_first_"), "rotations")
r5 <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub5,
                                   exporters = make_stubs()$exporters, validator = guard_off))
ok("a first run creates the directory with every current-season file and nothing else",
   setequal(list.files(pub5), c(nyk_cur, lal_cur, "index.json")))
r6 <- capture(run_rotation_dataset(teams = "NYK", season = 2027L, publish_dir = tempfile("rot_x_"),
                                   exporters = list(), validator = guard_off))
ok("broken exporters are caught and tagged, never thrown",
   is.null(r6$error) && identical(r6$value$failed, "NYK") &&
     any(grepl("[ROTATION-FAILED] NYK 2026-27", r6$messages, fixed = TRUE)))

# ------------------------------------------------------------------------------
cat("4b. Estimates files (ranked-estimates spec, #294)\n")
with_estimates <- function(fail_estimates = character(0)) {
  s <- make_stubs()
  s$exporters$estimates <- function(team, season, out_dir, stints_path) {
    if (team %in% fail_estimates) stop(sprintf("forced estimates failure for %s", team))
    write_rotation_fixture(rotation_fixture_obj(REPO_ROOT, "estimates", team, generated_at = NEW_STAMP),
                           file.path(out_dir, sprintf("%s_estimates.json", tolower(team))))
  }
  s
}
pub7 <- rotation_fixture_dir(REPO_ROOT)
r7 <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub7,
                                   exporters = with_estimates()$exporters, validator = guard_off))
ok("with an estimates exporter, each team publishes its estimates file next to its cards",
   setequal(r7$value$ok, c("NYK", "LAL")) &&
     all(file.exists(file.path(pub7, c("nyk_estimates.json", "lal_estimates.json")))) &&
     identical(stamp_of(file.path(pub7, "nyk_estimates.json")), NEW_STAMP))
ok("the published dir with estimates is structurally valid", length(guard_off(pub7)) == 0L)
nyk7 <- md5_of(pub7, c(nyk_cur, "nyk_estimates.json"))
r7b <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub7,
                                    exporters = with_estimates(fail_estimates = "NYK")$exporters, validator = guard_off))
ok("an estimates failure keeps all of that team's old files (cards included) and LAL still updates",
   identical(r7b$value$failed, "NYK") && identical(md5_of(pub7, c(nyk_cur, "nyk_estimates.json")), nyk7) &&
     identical(r7b$value$ok, "LAL"))
ok("rotation_default_exporters() includes the estimates exporter",
   is.function(rotation_default_exporters()$estimates))

# ------------------------------------------------------------------------------
cat("4c. League estimates stage (league_estimates.json, #294)\n")
with_league <- function(fail_league = FALSE, invalid_league = FALSE) {
  s <- with_estimates()
  s$exporters$league_estimates <- function(publish_dir, out_dir, current_season) {
    if (isTRUE(fail_league)) stop("forced league_estimates failure")
    if (isTRUE(invalid_league)) {
      writeLines('{"bad": true}', file.path(out_dir, "league_estimates.json"))
      return(invisible(NULL))
    }
    export_rotation_league_estimates(
      publish_dir, out_dir = out_dir, season = current_season,
      generated_at = as.POSIXct(NEW_STAMP, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    )
  }
  s
}
pub8 <- rotation_fixture_dir(REPO_ROOT, estimates = TRUE)
r8 <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub8,
                                   exporters = with_league()$exporters, validator = guard_off))
ok("run_rotation_dataset publishes league_estimates.json after the team loop",
   isTRUE(r8$value$league_estimates) && file.exists(file.path(pub8, "league_estimates.json")) &&
     identical(stamp_of(file.path(pub8, "league_estimates.json")), NEW_STAMP))
le8 <- jsonlite::fromJSON(file.path(pub8, "league_estimates.json"), simplifyVector = FALSE)
ok("published league_estimates.json includes NYK and LAL and lists the other 28 teams in missing_teams",
   length(le8$missing_teams) == 28L && !any(c("NYK", "LAL") %in% unlist(le8$missing_teams)))
ok("published dir with league_estimates.json is structurally valid", length(guard_off(pub8)) == 0L)

le_before <- md5_of(pub8, "league_estimates.json")
r8b <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub8,
                                    exporters = with_league(fail_league = TRUE)$exporters, validator = guard_off))
ok("a league_estimates error keeps the previous league_estimates.json and logs [ROTATION-FAILED]",
   is.null(r8b$error) && isFALSE(r8b$value$league_estimates) &&
     identical(md5_of(pub8, "league_estimates.json"), le_before) &&
     any(grepl(">>> \\[ROTATION-FAILED\\] league_estimates\\.json: forced league_estimates failure", r8b$messages)) &&
     setequal(r8b$value$ok, c("NYK", "LAL")))

r8c <- capture(run_rotation_dataset(teams = c("NYK", "LAL"), season = 2027L, publish_dir = pub8,
                                    exporters = with_league(invalid_league = TRUE)$exporters, validator = guard_off))
ok("an invalid league_estimates build fails validation, keeps the old file, and logs [ROTATION-FAILED]",
   is.null(r8c$error) && isFALSE(r8c$value$league_estimates) &&
     identical(md5_of(pub8, "league_estimates.json"), le_before) &&
     any(grepl(">>> \\[ROTATION-FAILED\\] league_estimates\\.json:", r8c$messages)))

ok("rotation_default_exporters() includes the league_estimates exporter",
   is.function(rotation_default_exporters()$league_estimates))

# ------------------------------------------------------------------------------
cat("4d. Shrink guard: a near-empty rebuild never replaces a team's published files\n")
# Stubs whose stints file holds `games[[team]]` games (ids "g1", "g2", ...) and
# whose export reports `excluded[[team]]` excluded games, as
# export_rotation_stints() does. Validation is stubbed out: the guard is under test.
guard_stubs <- function(games, excluded = list(), stamp = NEW_STAMP) {
  s <- make_stubs()
  s$exporters$stints <- function(team, season, out_dir) {
    jsonlite::write_json(list(team = team, generated_at = stamp,
                              games = lapply(seq_len(games[[team]]), function(i) list(game_id = paste0("g", i)))),
                         file.path(out_dir, sprintf("%s_stints_%s.json", tolower(team), .rds_label(season))),
                         auto_unbox = TRUE)
    n <- if (is.null(excluded[[team]])) 0L else excluded[[team]]
    invisible(list(excluded = data.frame(game_id = sprintf("x%d", seq_len(n)))))
  }
  s
}
no_problems <- function(d) character(0)
guard_run <- function(dir, games, excluded = list(), season = 2027L) {
  s <- guard_stubs(games, excluded)
  capture(run_rotation_dataset(teams = names(games), season = season, publish_dir = dir,
                               exporters = s$exporters, validator = no_problems))
}
set_of <- function(tm) sprintf("%s%s", tolower(tm), c("_stints_2026-27.json", "_cards.json", "_map.json"))
g_dir <- file.path(tempfile("rot_guard_"), "rotations")
g1 <- guard_run(g_dir, list(NYK = 10L, LAL = 10L))
ok("no existing file: both teams publish", setequal(g1$value$ok, c("NYK", "LAL")) && !length(g1$value$held))
nyk_g <- md5_of(g_dir, set_of("NYK"))
g2 <- guard_run(g_dir, list(NYK = 2L, LAL = 11L), excluded = list(NYK = 9L))
ok("a shrunken rebuild is held and all of that team's files are kept as a set",
   identical(g2$value$held, "NYK") && identical(g2$value$failed, "NYK") && identical(md5_of(g_dir, set_of("NYK")), nyk_g))
ok("growth is accepted", identical(g2$value$ok, "LAL"))
ok("the summary line lists the held team with its counts",
   any(grepl("^>>> \\[ROTATION\\] shrink guard held 1 team\\(s\\).*NYK \\(published 10, new 2, excluded 9\\)", g2$messages)))
ok("the hold is logged with the isolated tag and raises no stage warning shape",
   any(grepl("^>>> \\[ROTATION-FAILED\\] NYK 2026-27: held by the shrink guard", g2$messages)) &&
     !any(grepl(">>> \\[(WARN|FAIL|FAILED)\\]", g2$messages)))
ok("the excluded-game count is logged per team",
   any(grepl("NYK: stints export excluded 9 game(s)", g2$messages, fixed = TRUE)) &&
     any(grepl("LAL: stints export excluded 0 game(s)", g2$messages, fixed = TRUE)))
g3 <- guard_run(g_dir, list(NYK = 10L))
ok("equal game count with newer data is accepted", identical(g3$value$ok, "NYK") && !length(g3$value$held))
g4 <- guard_run(g_dir, list(NYK = 11L), excluded = list(NYK = 12L))
ok("more than half of played games excluded is held even when the count did not shrink",
   identical(g4$value$held, "NYK"))
g5 <- guard_run(g_dir, list(NYK = 11L), excluded = list(NYK = 11L))
ok("exactly half excluded is accepted", identical(g5$value$ok, "NYK"))
g6 <- guard_run(g_dir, list(NYK = 1L), season = 2028L)
ok("a new season's first game publishes", identical(g6$value$ok, "NYK") && !length(g6$value$held))

# ------------------------------------------------------------------------------
cat("5. The real published directory was not touched\n")
real_publish_after <- if (dir.exists(real_publish_dir)) tools::md5sum(list.files(real_publish_dir, full.names = TRUE)) else NULL
ok("web/public/data/rotations is unchanged by this test", identical(real_publish_before, real_publish_after))

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
quit(status = if (failures == 0L) 0L else 1L)
