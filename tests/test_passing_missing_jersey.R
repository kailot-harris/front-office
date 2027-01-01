# tests/test_passing_missing_jersey.R  (NFL_analytics#541)
# A roster value that is missing is published as null with its key present, in
# passing_index.json and in passing/<id>.json. Offline, fixtures, temp dirs only.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})
source("config.R")
source("build_passing_dataset.R")

pass_rows <- function(id, name, n = 20L) data.frame(
  season = CURRENT_SEASON, pass = 1, passer_player_id = id, passer_player_name = name,
  air_yards = 5, pass_location = "left", complete_pass = 1L, epa = 0.1, cpoe = 1,
  week = 1L, down = 1L, ydstogo = 10L, defteam = "BBB", posteam = "AAA", game_id = "g_0001"
)[rep(1L, n), ]

# Builds from fixtures; `jersey` and `headshot` are named by player id.
build <- function(jersey, headshot) {
  d <- tempfile("pass_"); dir.create(file.path(d, "cache"), recursive = TRUE)
  ids <- names(jersey)
  WEB_DATA_DIR <<- d
  CACHE_DIR <<- file.path(d, "cache")
  CACHE_ROSTERS <<- file.path(CACHE_DIR, "rosters_cache.rds")
  CACHE_DNA_PBP <<- file.path(CACHE_DIR, "pbp.rds")
  CACHE_SCHEDULES <<- file.path(CACHE_DIR, "schedules.rds")  # absent: no finished game to look for, no download
  WEB_JSON_PASSING_INDEX <<- file.path(d, "passing_index.json")
  WEB_JSON_PASSING_METADATA <<- file.path(d, "passing_metadata.json")
  WEB_JSON_PLAYER_QB_PROFILES <<- file.path(d, "player_qb_profiles.json")
  saveRDS(bind_rows(lapply(ids, function(i) pass_rows(i, paste("QB", i)))), CACHE_DNA_PBP)
  saveRDS(data.frame(position = "QB", gsis_id = ids, full_name = paste("Player", ids), team = "AAA",
                     jersey_number = unname(jersey), headshot_url = unname(headshot[ids])), CACHE_ROSTERS)
  invisible(capture.output(run_build_passing_dataset()))
  index <- fromJSON(WEB_JSON_PASSING_INDEX, simplifyVector = FALSE)
  list(
    index = setNames(index, vapply(index, function(r) r$player_id, "")),
    player = setNames(lapply(ids, function(i)
      fromJSON(file.path(d, "passing", paste0(i, ".json")), simplifyVector = FALSE)), ids)
  )
}
is_null_key <- function(row, key) key %in% names(row) && is.null(row[[key]])

ids <- c("00-000001", "00-000002", "00-000003")
url <- "https://example.invalid/a.png"
out <- build(setNames(c(7L, NA, 0L), ids), setNames(c(url, url, NA), ids))

ok("index: a missing jersey number keeps its key, as null", is_null_key(out$index[[ids[2]]], "jersey_number"))
ok("index: a missing headshot keeps its key, as null", is_null_key(out$index[[ids[3]]], "headshot_url"))
ok("index: recorded numbers are unchanged, 0 included",
   identical(out$index[[ids[1]]]$jersey_number, 7L) && identical(out$index[[ids[3]]]$jersey_number, 0L))
ok("player file: a missing jersey number is null", is_null_key(out$player[[ids[2]]], "jersey_number"))
ok("player file: a missing headshot is null", is_null_key(out$player[[ids[3]]], "headshot_url"))

# No row has either value: the columns must still exist.
none <- build(setNames(c(NA_integer_, NA_integer_), ids[1:2]), setNames(c(NA_character_, NA_character_), ids[1:2]))
ok("index: keys survive when no row has a value",
   all(vapply(none$index, function(r) is_null_key(r, "jersey_number") && is_null_key(r, "headshot_url"), TRUE)))

cat(sprintf("\nFailures: %d\n", failures))
if (failures > 0L) quit(status = 1L)
