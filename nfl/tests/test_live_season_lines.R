# ==============================================================================
# tests/test_live_season_lines.R - live_season_lines.json, the season norm the live
# companion's Hot & cold tab compares tonight's box score with (NFL_analytics#307 phase 1).
# Offline, base R plus jsonlite; writes only to tempdir(). The nflverse caches this export
# reads are untracked and CI has none, so every filter/join case runs against synthetic rows
# and only the committed JSON is read from the repo.
#   1. the totals: season/season-type filter, the touches floor, per-player aggregation
#   2. the join: ESPN athlete id from load_players(), ff crosswalk fallback, ambiguity dropped
#   3. the match-rate floor: a mostly-unjoinable table stop()s instead of publishing
#   4. the payload: envelope, columnar rectangle, ordering
#   5. the committed JSON, the pipeline stage and the manifest registration
# Run: Rscript tests/test_live_season_lines.R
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
source("logging_utils.R")
source("export_live_season_lines.R")

NOW <- as.POSIXct("2026-12-07 02:00:00", tz = "UTC")

# One synthetic weekly stat row. Every LSL_STAT_COLUMNS column is present and zero unless named.
stat_row <- function(player_id, week = 1L, season = CURRENT_SEASON, season_type = "REG",
                     name = "Josh Allen", position = "QB", team = "BUF", game_id = NA_character_, ...) {
  row <- data.frame(player_id = player_id, player_display_name = name, position = position,
                    team = team, season = season, week = as.integer(week), season_type = season_type,
                    game_id = if (is.na(game_id)) sprintf("%d_%02d_KC_BUF", season, week) else game_id,
                    stringsAsFactors = FALSE)
  for (col in names(LSL_STAT_COLUMNS)) row[[col]] <- 0
  over <- list(...)
  for (nm in names(over)) row[[nm]] <- over[[nm]]
  row
}

# ---- 1. the totals -----------------------------------------------------------------------
fake <- do.call(rbind, list(
  stat_row("00-0000001", 1, attempts = 30, completions = 20, passing_yards = 250, passing_tds = 2),
  stat_row("00-0000001", 2, attempts = 40, completions = 28, passing_yards = 310, passing_interceptions = 1),
  stat_row("00-0000002", 1, name = "James Cook", position = "RB", carries = 15, rushing_yards = 70, rushing_tds = 1),
  stat_row("00-0000002", 2, name = "James Cook", position = "RB", team = "MIA", carries = 1, rushing_yards = -3),
  stat_row("00-0000003", 1, name = "Special Teamer", position = "LB"),                 # no touches
  stat_row("00-0000004", 1, name = "Last Season", season = CURRENT_SEASON - 1L, carries = 99),
  stat_row("00-0000005", 1, name = "Playoff Only", season_type = "POST", carries = 99)
))
tot <- lsl_season_totals(fake)
ok("LSL-01 keeps only current-season REG players with at least one touch",
   nrow(tot) == 2L && setequal(tot$player_id, c("00-0000001", "00-0000002")),
   paste(tot$player_id, collapse = ", "))
a <- tot[tot$player_id == "00-0000001", ]
ok("LSL-02 sums a player's weeks and counts their games",
   a$games == 2L && a$pass_attempts == 70 && a$completions == 48 && a$passing_yards == 560 &&
     a$passing_tds == 2 && a$interceptions == 1)
b <- tot[tot$player_id == "00-0000002", ]
ok("LSL-03 a losing carry stays negative rather than being floored at zero",
   b$carries == 16 && b$rushing_yards == 67 && b$rushing_tds == 1)
ok("LSL-04 position and team come from the player's most recent week",
   b$team == "MIA" && b$position == "RB", paste(b$team, b$position))
ok("LSL-05 a stats table missing a needed column stop()s rather than exporting zeros",
   inherits(tryCatch(lsl_season_totals(fake[, setdiff(names(fake), "targets")]), error = identity), "error"))
ok("LSL-06 no current-season row at all stop()s rather than writing an empty file",
   inherits(tryCatch(lsl_season_totals(fake[fake$season != CURRENT_SEASON, ]), error = identity), "error"))

# ---- 2. the join -------------------------------------------------------------------------
players <- data.frame(gsis_id = c("00-0000001", "00-0000002"), espn_id = c("3918298", "4241478"),
                      stringsAsFactors = FALSE)
crosswalk <- data.frame(gsis_id = c("00-0000002", "00-0000009"), espn_id = c("9999999", "123"),
                        stringsAsFactors = FALSE)
ok("LSL-10 load_players() supplies the id and wins any disagreement with the ff crosswalk",
   identical(lsl_espn_ids(c("00-0000001", "00-0000002"), players, crosswalk), c("3918298", "4241478")))
ok("LSL-11 the ff crosswalk fills a player load_players() has no ESPN id for",
   identical(lsl_espn_ids("00-0000002", players[1, , drop = FALSE], crosswalk), "9999999"))
ok("LSL-12 a player neither source knows comes back NA, not a guess",
   is.na(lsl_espn_ids("00-0000777", players, crosswalk)))
ok("LSL-13 a table without gsis_id/espn_id stop()s",
   inherits(tryCatch(lsl_espn_ids("00-0000001", data.frame(x = 1)), error = identity), "error"))

# ---- 3. the match-rate floor -------------------------------------------------------------
ok("LSL-20 a mostly-unjoinable table stop()s instead of publishing",
   inherits(tryCatch(build_live_season_lines(tot, players[1, , drop = FALSE], NULL, now = NOW,
                                             commit = NA_character_),
                     error = identity), "error"))
# Two players sharing one ESPN id: both lines are dropped rather than one being attached to
# the other's night. A third, unambiguous player keeps the payload non-empty so the drop is
# visible as an absence rather than as an empty file.
tot3 <- rbind(tot, lsl_season_totals(stat_row("00-0000003", 1, name = "Clean Join",
                                              position = "WR", team = "NYJ", targets = 5,
                                              receptions = 4, receiving_yards = 50)))
dupe_players <- data.frame(gsis_id = c("00-0000001", "00-0000002", "00-0000003"),
                           espn_id = c("55", "55", "77"), stringsAsFactors = FALSE)
p21 <- build_live_season_lines(tot3, dupe_players, NULL, now = NOW, commit = NA_character_)
ok("LSL-21 one ESPN id standing for two players is dropped, not attached to the wrong night",
   p21$player_count == 1L && identical(as.character(p21$players$espn_athlete_id), "77") &&
     identical(as.character(p21$players$gsis_id), "00-0000003"),
   paste(p21$players$espn_athlete_id, collapse = ", "))

# ---- 4. the payload ----------------------------------------------------------------------
p <- build_live_season_lines(tot, players, crosswalk, through_date = "2026-12-06", through_week = 13L,
                             now = NOW, commit = NA_character_)
ok("LSL-30 envelope: schema version, UTC stamp, season, season type, through date and week",
   identical(p$schema_version, LIVE_SEASON_LINES_SCHEMA_VERSION) &&
     identical(p$generated_at, "2026-12-07T02:00:00Z") &&
     identical(p$season, as.integer(CURRENT_SEASON)) &&
     identical(p$season_type, LIVE_SEASON_LINES_SEASON_TYPE) &&
     identical(p$through_date, "2026-12-06") && identical(p$through_week, 13L))
ok("LSL-31 the columnar block is rectangular, identity columns then the declared stat columns",
   identical(names(p$players), c("espn_athlete_id", "gsis_id", "name", "position", "team", "games",
                                 unname(LSL_STAT_COLUMNS))) &&
     all(vapply(p$players, length, 0L) == p$player_count),
   paste(names(p$players), collapse = ", "))
ok("LSL-32 the key is the ESPN athlete id, and player_count matches",
   p$player_count == 2L && setequal(p$players$espn_athlete_id, c("3918298", "4241478")) &&
     identical(p$match_rate, 1))
ok("LSL-33 stat_columns names the three categories the tab compares",
   all(c("pass_attempts", "passing_yards", "carries", "rushing_yards", "receptions",
         "receiving_yards") %in% p$stat_columns))
ok("LSL-34 rows come out in ESPN-id order, so a re-run with the same data is byte-identical",
   identical(p$players$espn_athlete_id, as.character(sort(as.integer(p$players$espn_athlete_id)))))
tmp <- file.path(tempdir(), "live_season_lines_test.json")
ok("LSL-35 run_export_live_season_lines() writes readable JSON from its three cache files",
   { sf <- file.path(tempdir(), "lsl_stats.rds"); saveRDS(fake, sf)
     pf <- file.path(tempdir(), "lsl_players.rds"); saveRDS(players, pf)
     cf <- file.path(tempdir(), "lsl_sched.rds")
     saveRDS(data.frame(game_id = sprintf("%d_%02d_KC_BUF", CURRENT_SEASON, 1:2),
                        gameday = c("2026-09-13", "2026-09-20"), stringsAsFactors = FALSE), cf)
     run_export_live_season_lines(out_file = tmp, stats_file = sf, players_file = pf,
                                  schedules_file = cf, crosswalk_fn = function() NULL)
     j <- jsonlite::fromJSON(tmp, simplifyVector = FALSE)
     j$player_count == 2L && identical(j$through_date, "2026-09-20") && identical(j$through_week, 2L) })
ok("LSL-36 a missing cache file stop()s instead of writing an empty file",
   inherits(tryCatch(run_export_live_season_lines(out_file = tmp,
                                                  stats_file = file.path(tempdir(), "nope.rds"),
                                                  crosswalk_fn = function() NULL),
                     error = identity), "error"))

# ---- 5. no re-typed constants, committed file and wiring ---------------------------------
cfg <- readLines("config.R", warn = FALSE)
for (nm in c("LIVE_SEASON_LINES_SEASON_TYPE", "LIVE_SEASON_LINES_MIN_TOUCHES",
             "LIVE_SEASON_LINES_MIN_MATCH_RATE", "LIVE_SEASON_LINES_SCHEMA_VERSION")) {
  ok(sprintf("LSL-40 %s is assigned exactly once, in config.R", nm),
     length(grep(sprintf("^%s\\s*<-", nm), cfg)) == 1L)
}
exp_src <- paste(readLines("export_live_season_lines.R", warn = FALSE), collapse = "\n")
ok("LSL-41 the exporter reads every threshold from config.R, never a literal",
   !grepl("min_touches = 1L", exp_src, fixed = TRUE) &&
     !grepl("min_match_rate = 0.95", exp_src, fixed = TRUE) &&
     grepl("LIVE_SEASON_LINES_MIN_MATCH_RATE", exp_src, fixed = TRUE) &&
     grepl("LIVE_SEASON_LINES_MIN_TOUCHES", exp_src, fixed = TRUE))
# Every match() in the exporter joins on an id column. A name-based join is what #307
# explicitly rules out, and it would look exactly like this line passing with "name" in it.
match_lines <- grep("match(", readLines("export_live_season_lines.R", warn = FALSE), fixed = TRUE, value = TRUE)
match_lines <- grep("^[[:space:]]*#", match_lines, invert = TRUE, value = TRUE)
ok("LSL-42 the join is by id: every match() in the exporter joins on an id column",
   length(match_lines) > 0L && any(grepl("gsis_id", match_lines, fixed = TRUE)) &&
     all(grepl("_id", match_lines, fixed = TRUE)) &&
     !any(grepl("name", match_lines, fixed = TRUE)) && !grepl("merge_name", exp_src, fixed = TRUE),
   paste(trimws(match_lines), collapse = " | "))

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
ok("LSL-50a: a version read back from JSON agrees with LIVE_SEASON_LINES_SCHEMA_VERSION", version_agrees(via_json(schema_version = LIVE_SEASON_LINES_SCHEMA_VERSION), LIVE_SEASON_LINES_SCHEMA_VERSION))
ok("LSL-50b: a whole-number version agrees with the same value held as a double", version_agrees(via_json(schema_version = 1L), 1))
ok("LSL-50c: a different version is caught, either way round", !version_agrees(via_json(schema_version = 2L), 1) && !version_agrees(via_json(schema_version = 1L), 2))
ok("LSL-50d: a missing version, or a missing expected value, is caught", !version_agrees(via_json(other = 1L), 1) && !version_agrees(via_json(schema_version = 1L), NULL))
ok("LSL-50e: a version published as text or as TRUE is caught, not coerced", !version_agrees(via_json(schema_version = "1"), 1) && !version_agrees(via_json(schema_version = TRUE), 1) && !version_agrees(via_json(schema_version = 1L), "1"))
# NULL against NULL passes, as identical(NULL, NULL) did: nothing is published and nothing is expected, so
# the two agree. That cannot hide a real miss at the call site, whose expected side is a config.R
# constant (never NULL); a missing published version is caught by LSL-50d above.
ok("LSL-50f: NULL against NULL agrees (pinned), NULL against a value does not", same_number(NULL, NULL) && !same_number(NULL, 1L) && !same_number(1L, NULL))

committed <- WEB_JSON_LIVE_SEASON_LINES
ok("LSL-50 committed live_season_lines.json exists and agrees with config.R",
   { if (!file.exists(committed)) FALSE else {
       j <- jsonlite::fromJSON(committed, simplifyVector = FALSE)
       version_agrees(j, LIVE_SEASON_LINES_SCHEMA_VERSION) &&
         identical(j$season_type, LIVE_SEASON_LINES_SEASON_TYPE) &&
         identical(j$season, as.integer(CURRENT_SEASON)) &&
         j$match_rate >= LIVE_SEASON_LINES_MIN_MATCH_RATE &&
         j$player_count == length(j$players$espn_athlete_id) &&
         all(vapply(j$players, length, 0L) == j$player_count)
     } }, committed)
pipe <- paste(readLines("run_full_pipeline.R", warn = FALSE), collapse = "\n")
ok("LSL-51 the pipeline runs the export after the stage that refreshes its inputs",
   grepl('run_stage("export_live_season_lines.R"', pipe, fixed = TRUE) &&
     grepl('call_fn = "run_export_live_season_lines"', pipe, fixed = TRUE) &&
     grepl("output = WEB_JSON_LIVE_SEASON_LINES, strict_output = TRUE", pipe, fixed = TRUE) &&
     regexpr('run_stage("build_player_leaders.R"', pipe, fixed = TRUE) <
       regexpr('run_stage("export_live_season_lines.R"', pipe, fixed = TRUE))
source(file.path("tools", "write_data_manifest.R"))
man <- jsonlite::fromJSON(file.path(WEB_DATA_DIR, DATA_MANIFEST_FILENAME), simplifyVector = FALSE)
ok("LSL-52 manifest spec, description and data_manifest.json list live_season_lines.json",
   "live_season_lines.json" %in% names(DATA_MANIFEST_SPECS) &&
     nzchar(DM_DESCRIPTIONS[["live_season_lines.json"]] %||% "") &&
     identical(man$datasets[["live_season_lines.json"]]$builder, "export_live_season_lines.R"))

cat(sprintf("\n%s: %d failure(s)\n", if (failures == 0L) "PASS" else "FAIL", failures))
if (failures > 0L) quit(status = 1L)
