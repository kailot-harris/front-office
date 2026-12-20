# ==============================================================================
# tests/test_untracked_espn_pbp_cache.R  (WNBA_analytics#403)
#
# cache/wnba_espn_pbp_cache.rds (raw play-by-play, fetched through wehoop) is no
# longer committed. Offline: temp folders and an injected fetch function only;
# no network call, nothing written under cache/. Every row below is SYNTHETIC.
#   1. the file is untracked and ignored by its own exact line; the caches the
#      offline tests need stay tracked
#   2. a missing file is rebuilt with exactly one fetch per requested season,
#      written atomically, and read back with no fetch on the next call
#   3. a rebuild where every season fails, or any finished season fails, writes
#      nothing and returns NULL: an incomplete table is never saved as the cache
#   4. an existing file that lacks a finished season is not accepted; one that
#      only lacks the current season (off-season, new season) is
# Base R + dplyr, [PASS]/[FAIL] lines, non-zero exit on failure (repo convention).
# Usage (repo root): Rscript tests/test_untracked_espn_pbp_cache.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE) else base
})
setwd(REPO_ROOT)
suppressPackageStartupMessages(library(dplyr))
source("config.R")
source("logging_utils.R")
source("wnba_cache_utils.R")

failures <- 0L; checks <- 0L
check <- function(ok, label, detail = NULL) {
  checks <<- checks + 1L
  if (isTRUE(ok)) cat("[PASS]", label, "\n")
  else { failures <<- failures + 1L; cat("[FAIL]", label, if (is.null(detail)) "" else paste("--", detail), "\n") }
}

TARGET <- "cache/wnba_espn_pbp_cache.rds"

# ---- 1. untracked and ignored ------------------------------------------------
check(identical(basename(CACHE_PBP_RAW), basename(TARGET)) && identical(basename(dirname(CACHE_PBP_RAW)), "cache"),
      "EP-01 config.R still points CACHE_PBP_RAW at the cache file")
ignore_lines <- trimws(readLines(".gitignore", warn = FALSE))
check(TARGET %in% ignore_lines, "EP-02 .gitignore names the file exactly")

git <- function(args) suppressWarnings(system2("git", args, stdout = TRUE, stderr = FALSE))
in_git <- identical(tryCatch(git(c("rev-parse", "--is-inside-work-tree"))[1], error = function(e) NA_character_), "true")
if (in_git) {
  tracked <- git(c("ls-files", "--", TARGET))
  check(length(tracked) == 0L, "EP-03 git does not track the file")
  verbose <- git(c("check-ignore", "-v", "--no-index", "--", TARGET))
  check(any(endsWith(verbose, paste0(":", TARGET, "\t", TARGET))), "EP-04 git ignores it by its own exact line",
        paste(verbose, collapse = " | "))
  keep <- c("cache/active_rosters_cache.rds", "cache/rapm_ratings.rds", "cache/player_id_crosswalk.rds",
            "cache/player_pbp_features.rds")
  still <- git(c("ls-files", "--", keep))
  check(setequal(still, keep), "EP-05 the caches the offline tests read are still tracked",
        paste(setdiff(keep, still), collapse = ", "))
} else {
  cat("[SKIP] EP-03..EP-05 -- not inside a git work tree\n")
}

# ---- load the engine without running its footer --------------------------------
engine_lines <- readLines("pbp_engine.R", warn = FALSE)
footer <- grep("^if \\(!interactive\\(\\)\\)", engine_lines)
if (length(footer) == 0L) stop("pbp_engine.R: auto-run footer not found")
engine_file <- tempfile(fileext = ".R")
cat(engine_lines[seq_len(tail(footer, 1L) - 1L)], file = engine_file, sep = "\n")
pbp_env <- new.env(parent = globalenv())
suppressMessages(source(engine_file, local = pbp_env))
unlink(engine_file)
build <- pbp_env$load_or_build_wnba_espn_pbp_cache

code <- engine_lines[!grepl("^\\s*#", engine_lines)]
check(sum(grepl("write_rds_atomic\\(\\s*all_pbp\\s*,\\s*cache_path\\s*\\)", code)) == 2L &&
        !any(grepl("saveRDS\\(\\s*all_pbp", code)),
      "EP-06 pbp_engine.R writes the cache through write_rds_atomic() at both write sites")

# ---- 2. a missing file --------------------------------------------------------
sandbox <- tempfile("ep_"); dir.create(sandbox)
cache_path <- file.path(sandbox, "wnba_espn_pbp_cache.rds")
sched_path <- file.path(sandbox, "schedule.rds")
box_path   <- file.path(sandbox, "team_box.rds")
NOW <- as.POSIXct("2026-12-20 12:00:00", tz = "UTC")
SEASONS <- 2024:2026
synthetic_season <- function(s) data.frame(season = as.integer(s), game_id = sprintf("SYN-%d", s),
                                           game_date = as.Date(sprintf("%d-06-01", s)),
                                           text = "synthetic row", stringsAsFactors = FALSE)
run_build <- function(fetch_fn, path = cache_path) {
  build(seasons = SEASONS, force_refresh = FALSE, cache_path = path, schedule_path = sched_path,
        team_box_path = box_path, current_season = max(SEASONS), now = NOW, fetch_fn = fetch_fn,
        max_retries = 1L, sleep_sec = 0)
}

calls <- integer(0)
said <- character(0)
res <- withCallingHandlers(
  run_build(function(s) { calls <<- c(calls, s); synthetic_season(s) }),
  message = function(m) { said <<- c(said, conditionMessage(m)); invokeRestart("muffleMessage") })
check(identical(as.integer(calls), as.integer(SEASONS)), "EP-10 a missing file is rebuilt with exactly one fetch per season",
      paste(calls, collapse = ","))
check(any(grepl("not committed", said, fixed = TRUE)) && any(grepl(sprintf("%d season", length(SEASONS)), said, fixed = TRUE)),
      "EP-11 the rebuild says the file is not committed and how many season files it fetches",
      paste(trimws(said), collapse = " | "))
on_disk <- tryCatch(readRDS(cache_path), error = function(e) NULL)
check(is.data.frame(res) && nrow(res) == length(SEASONS) && is.data.frame(on_disk) && nrow(on_disk) == nrow(res),
      "EP-12 the rebuilt table is returned and written")
check(identical(list.files(sandbox, all.files = TRUE, pattern = "\\.tmp$"), character(0)),
      "EP-13 no temp file is left beside the cache")
calls <- integer(0)
again <- suppressMessages(run_build(function(s) { calls <<- c(calls, s); synthetic_season(s) }))
check(length(calls) == 0L && identical(nrow(again), nrow(res)), "EP-14 the next call reads the file and fetches nothing")

# ---- 3. failed rebuilds ---------------------------------------------------------
none_path <- file.path(sandbox, "none.rds")
calls <- integer(0)
none <- suppressWarnings(suppressMessages(run_build(function(s) { calls <<- c(calls, s); stop("offline") }, none_path)))
check(is.null(none) && !file.exists(none_path), "EP-20 when every season fails nothing is written and NULL is returned")
check(length(calls) == length(SEASONS), "EP-21 a failed rebuild still makes one attempt per season, not more",
      paste(calls, collapse = ","))

part_path <- file.path(sandbox, "part.rds")
said <- character(0)
part <- suppressWarnings(withCallingHandlers(
  run_build(function(s) if (s == min(SEASONS)) stop("offline") else synthetic_season(s), part_path),
  message = function(m) { said <<- c(said, conditionMessage(m)); invokeRestart("muffleMessage") }))
check(!file.exists(part_path), "EP-22 a rebuild that misses a finished season writes no cache file")
check(is.null(part), "EP-23 and returns NULL, so the caller takes its no-data path and the next run tries again")
check(any(grepl("INCOMPLETE", said, fixed = TRUE) & grepl(as.character(min(SEASONS)), said, fixed = TRUE) &
            grepl("not saved", said, fixed = TRUE)),
      "EP-24 it names the missing season and says nothing was saved", paste(trimws(said), collapse = " | "))

# ---- 4. an existing file is checked for every finished season --------------------
# "Expected" = each requested season before the current one. The current season is left to
# the schedule-driven refresh, so an off-season or a brand-new season is not an alarm.
bind_seasons <- function(ss) do.call(rbind, lapply(ss, synthetic_season))
old_path <- file.path(sandbox, "old_partial.rds")
saveRDS(bind_seasons(SEASONS[-1]), old_path)          # lacks the first, finished, season
calls <- integer(0)
healed <- suppressWarnings(suppressMessages(run_build(function(s) { calls <<- c(calls, s); synthetic_season(s) }, old_path)))
check(identical(as.integer(calls), as.integer(SEASONS)),
      "EP-30 a cache missing a finished season is not accepted: it is rebuilt", paste(calls, collapse = ","))
check(is.data.frame(healed) && setequal(healed$season, SEASONS) && setequal(readRDS(old_path)$season, SEASONS),
      "EP-31 and a complete rebuild replaces it")

saveRDS(bind_seasons(SEASONS[-1]), old_path)
before <- unname(tools::md5sum(old_path))
refused <- suppressWarnings(suppressMessages(run_build(function(s) stop("offline"), old_path)))
check(is.null(refused), "EP-32 a cache missing a finished season is not returned when the rebuild fails")
check(identical(unname(tools::md5sum(old_path)), before), "EP-33 and the old file is left in place, untouched")

new_season_path <- file.path(sandbox, "new_season.rds")
saveRDS(bind_seasons(SEASONS[-length(SEASONS)]), new_season_path)   # no rows yet for the current season
calls <- integer(0)
fresh <- suppressMessages(run_build(function(s) { calls <<- c(calls, s); synthetic_season(s) }, new_season_path))
check(length(calls) == 0L && is.data.frame(fresh) && nrow(fresh) == length(SEASONS) - 1L,
      "EP-34 a cache with every finished season and no rows yet for the current one is accepted, no fetch")

cur_fail_path <- file.path(sandbox, "cur_fail.rds")
cur_fail <- suppressWarnings(suppressMessages(
  run_build(function(s) if (s == max(SEASONS)) stop("no file yet") else synthetic_season(s), cur_fail_path)))
check(is.data.frame(cur_fail) && setequal(cur_fail$season, SEASONS[-length(SEASONS)]) && file.exists(cur_fail_path),
      "EP-35 a rebuild missing only the current season is saved (a new season has no file yet)")

forced_path <- file.path(sandbox, "forced.rds")
saveRDS(bind_seasons(SEASONS), forced_path)
before <- unname(tools::md5sum(forced_path))
forced <- suppressWarnings(suppressMessages(
  build(seasons = SEASONS, force_refresh = TRUE, cache_path = forced_path, schedule_path = sched_path,
        team_box_path = box_path, current_season = max(SEASONS), now = NOW,
        fetch_fn = function(s) if (s == min(SEASONS)) stop("offline") else synthetic_season(s),
        max_retries = 1L, sleep_sec = 0)))
check(is.data.frame(forced) && setequal(forced$season, SEASONS) && identical(unname(tools::md5sum(forced_path)), before),
      "EP-36 a forced refresh that comes back incomplete keeps and returns the complete file already there")

unlink(sandbox, recursive = TRUE)
cat(sprintf("\n%d checks, %d failure(s)\n", checks, failures))
if (failures > 0L) quit(status = 1L)
