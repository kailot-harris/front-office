# tests/test_season_cache.R  (NFL_analytics#555)
# A season cache that lacks a finished game is fetched again however new the file is, and a
# failed or shorter download never replaces the copy on disk. Offline, fixtures, temp dirs only.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(tryCatch(cond, error = function(e) { cat("  error:", conditionMessage(e), "\n"); FALSE })))
    cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
source("config.R")
for (f in c("build_player_leaders.R", "build_player_dna_dataset.R", "build_passing_dataset.R",
            "build_clutch_dataset.R", "build_coaching_dataset.R")) source(f)

S <- as.integer(CURRENT_SEASON)
d <- tempfile("season_cache_"); dir.create(d)
# Every cache and published-file path points into the temp dir, so no builder can write a real file.
for (n in grep("^(CACHE|WEB)_", ls(), value = TRUE)) {
  if (is.character(get(n)) && length(get(n)) == 1L) assign(n, file.path(d, basename(get(n))))
}
CACHE_DIR <- d
CACHE_SCHEDULES <- file.path(d, "schedules.rds")
CACHE_DNA_PBP <- file.path(d, "pbp.rds")
CACHE_DNA_PLAYER_STATS <- file.path(d, "pstats.rds")
rows <- function(ids, tag = "x", season = S) data.frame(season = rep(season, length(ids)), game_id = ids,
                                                        tag = rep(tag, length(ids)), stringsAsFactors = FALSE)
# G1 and G2 are final, G3 has not been played; an earlier season's game is never asked for.
sched <- data.frame(season = c(S, S, S, S - 1L), game_id = c("G1", "G2", "G3", "OLD"))
sched$home_score <- sched$away_score <- ifelse(sched$game_id == "G3", NA, nchar(sched$game_id))
saveRDS(sched, CACHE_SCHEDULES)
# Puts `cached` on disk `hours` old, calls the loader, and reports what came back and what is on disk.
run <- function(cached, fetched, hours = 1, ...) {
  p <- file.path(d, "c.rds"); unlink(p)
  if (!is.null(cached)) { saveRDS(cached, p); Sys.setFileTime(p, Sys.time() - hours * 3600) }
  calls <- 0L; warned <- character()
  out <- capture.output(got <- withCallingHandlers(
    tryCatch(load_season_games(p, function() { calls <<- calls + 1L; if (is.function(fetched)) fetched() else fetched },
                               "test data", season = S, max_age_hours = 12, ...),
             error = function(e) e),
    warning = function(w) { warned <<- c(warned, conditionMessage(w)); invokeRestart("muffleWarning") }))
  list(got = got, out = out, calls = calls, disk = if (file.exists(p)) readRDS(p), warned = warned)
}
both <- rows(c("G1", "G2")); fresh <- rows(c("G1", "G2"), "new")

r <- run(rows("G1"), fresh)
ok("a new file that lacks a finished game is fetched again", r$calls == 1L && identical(r$got, fresh))
ok("the fetched copy is saved", identical(r$disk, fresh))
r <- run(both, fresh)
ok("a new file with every finished game is not fetched", r$calls == 0L && identical(r$got, both))
r <- run(both, fresh, hours = 13)
ok("a file past the age limit is fetched even when complete", r$calls == 1L && identical(r$got, fresh))
r <- run(both, fresh, force_refresh = TRUE)
ok("force_refresh fetches a complete new file", r$calls == 1L && identical(r$got, fresh))
r <- run(NULL, fresh)
ok("a missing file is fetched and saved", r$calls == 1L && identical(r$disk, fresh))

r <- run(rows("G1"), function() stop("offline"))
ok("a download error keeps the copy on disk, with a warning",
   identical(r$got, rows("G1")) && identical(r$disk, rows("G1")) && length(r$warned) == 1L)
r <- run(rows("G1"), rows(character()))   # what nflreadr returns when a download fails
ok("an empty download never replaces the copy on disk",
   identical(r$got, rows("G1")) && identical(r$disk, rows("G1")) && length(r$warned) == 1L)
r <- run(both, rows("G1", "new"), hours = 13)
ok("a download with fewer games never replaces the copy on disk",
   identical(r$got, both) && identical(r$disk, both) && length(r$warned) == 1L)
r <- run(both, rows(c("G1", "G2-renamed")), hours = 13)
ok("a download with as many games replaces the copy even when a game id changed",
   identical(r$disk, rows(c("G1", "G2-renamed"))) && !length(r$warned))
r <- run(rows(c("G0", "G1")), rows(c("G1", "G2", "G3"), "new"))
ok("a download with more games replaces a copy that has a game it lacks", identical(r$got, rows(c("G1", "G2", "G3"), "new")))
r <- run(both, rows("G1", "new"), force_refresh = TRUE)
ok("force_refresh takes a download with fewer games", identical(r$got, rows("G1", "new")) && identical(r$disk, r$got))
r <- run(both, rows(character()), force_refresh = TRUE)
ok("force_refresh still never takes an empty download",
   identical(r$got, both) && identical(r$disk, both) && length(r$warned) == 1L)
r <- run(NULL, rows(character()))
ok("no copy and no download is an error, and nothing is saved",
   inherits(r$got, "error") && grepl("Could not load test data", conditionMessage(r$got)) && is.null(r$disk))
r <- run(rows("G1"), rows("G1", "new"))
ok("a source that lacks the finished game too is used, and said in the log without a warning",
   identical(r$got, rows("G1", "new")) && identical(r$disk, rows("G1", "new")) && !length(r$warned) &&
     any(grepl("does not have 1 finished game", r$out)))
logged <- character()
log_warn <- function(msg, script = NULL, ...) logged <<- c(logged, msg)
r <- run(rows("G1"), function() stop("offline"))
rm(log_warn)
ok("in the pipeline the warning goes to log_warn, which the ops alert reads",
   length(logged) == 1L && grepl("lacks 1 finished game", logged) && !length(r$warned))

r <- run(rows("OLD", season = S - 1L), fresh)
ok("a copy holding another season is replaced", r$calls == 1L && identical(r$disk, fresh))
r <- run(rows("OLD", season = S - 1L), function() stop("offline"))
ok("a copy holding another season is never used", inherits(r$got, "error"))

r <- local({ keep <- write_rds_atomic; write_rds_atomic <<- function(...) stop("file is locked")
  on.exit(write_rds_atomic <<- keep); run(rows("G1"), fresh) })
ok("a copy that cannot be saved still gives the caller the new data, with a warning",
   identical(r$got, fresh) && identical(r$disk, rows("G1")) && length(r$warned) == 1L)

r <- local({ keep <- readRDS(CACHE_SCHEDULES); unlink(CACHE_SCHEDULES); on.exit(saveRDS(keep, CACHE_SCHEDULES))
  run(rows("G1"), fresh) })
ok("without a schedule only the age limit applies", r$calls == 0L)

# Each builder that reads these caches uses the rule. The nflreadr loaders are replaced for this
# process only; every builder is stopped, or fails on the tiny fixture, after it has loaded.
fetches <- character()
fake <- function(name, value) {
  ns <- asNamespace("nflreadr"); unlockBinding(name, ns)
  assign(name, function(...) { fetches <<- c(fetches, name); value }, envir = ns)
}
fake("load_pbp", fresh); fake("load_player_stats", fresh)
for (n in c("load_schedules", "load_nextgen_stats", "load_snap_counts", "load_players", "load_pfr_advstats"))
  fake(n, rows("G1"))
stale <- function(code) {
  fetches <<- character()
  saveRDS(rows("G1"), CACHE_DNA_PBP); saveRDS(rows("G1"), CACHE_DNA_PLAYER_STATS)
  invisible(capture.output(suppressWarnings(try(code, silent = TRUE))))
  c(pbp = identical(readRDS(CACHE_DNA_PBP), fresh), pstats = identical(readRDS(CACHE_DNA_PLAYER_STATS), fresh))
}
CACHE_SNAP_COUNTS <- file.path(d, "snaps.rds"); CACHE_LEADERS_PLAYERS <- file.path(d, "players.rds")
CACHE_DNA_SCHEDULES <- file.path(d, "s.rds")
CACHE_DNA_NGS_PASSING <- file.path(d, "np.rds"); CACHE_DNA_NGS_RUSHING <- file.path(d, "nr.rds")
WEB_DATA_DIR <- d
ok("league leaders refetch play-by-play and player stats", all(stale(ldr_load_inputs_pipeline(S))))
ok("player DNA refetches play-by-play and player stats", all(stale(run_build_player_dna_dataset())))
ok("passing refetches play-by-play", stale(run_build_passing_dataset())[["pbp"]])
ok("clutch refetches play-by-play", stale(run_build_clutch_dataset())[["pbp"]])
ok("coaching refetches play-by-play", stale(coaching_load_pbp(S))[["pbp"]])

unlink(d, recursive = TRUE)
if (failures) { cat(sprintf("%d failure(s)\n", failures)); quit(status = 1L) }
cat("All season cache tests passed\n")
