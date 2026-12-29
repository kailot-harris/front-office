# ==============================================================================
# tests/test_pbp_espn_fallback.R
#
# pbp_espn_fallback.R: when the sportsdataverse release stalls, completed games
# are fetched per game from ESPN and appended to the current-season caches.
#   (a) derive_release_columns() reproduces every release-only column this repo
#       reads, checked row by row against release rows for the same games
#       (one regulation game and one overtime game, captured from both sources).
#   (b) espn_completed_game_ids() keeps only games ESPN marks final.
#   (c) espn_topup() adds only missing games, tags them, skips failed fetches.
#   (d) merge_release_over_fallback(): the release replaces fallback games once
#       it has them, with no duplicate games.
#   (e) load_pbp_season_cached(fallback = ...) end to end, without the network.
#   (f) a game whose feed has no play with three players still lands
#       (NBA_analytics#663), and a fetch that returns nothing is logged.
#
# Usage: Rscript tests/test_pbp_espn_fallback.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "pbp_cache_utils.R"))
source(file.path(REPO_ROOT, "pbp_espn_fallback.R"))

n_pass <- 0L
n_fail <- 0L
check <- function(cond, label) {
  if (isTRUE(cond)) {
    n_pass <<- n_pass + 1L
    cat("  PASS:", label, "\n")
  } else {
    n_fail <<- n_fail + 1L
    cat("  FAIL:", label, "\n")
  }
}
quiet <- function(expr) suppressMessages(expr)
same <- function(a, b) {
  if (is.numeric(a) && is.numeric(b)) return((abs(a - b) < 1e-9) %in% TRUE | (is.na(a) & is.na(b)))
  (as.character(a) == as.character(b)) %in% TRUE | (is.na(a) & is.na(b))
}

# Fixture: tests/fixtures/espn_fallback_{feed,box,release}.csv, captured 2026-12-05
# from hoopR::espn_nba_pbp / espn_nba_player_box (per game) and the same games'
# rows of hoopR::load_nba_pbp(2027), trimmed to the columns read and written here.
fxp <- function(f) file.path(REPO_ROOT, "tests", "fixtures", f)
id_cols <- c(game_id = "character", id = "character", team_id = "character", home_team_id = "character",
             away_team_id = "character", athlete_id = "character", athlete_id_1 = "character",
             athlete_id_2 = "character", athlete_id_3 = "character", clock_display_value = "character",
             time = "character")
read_fx <- function(f) {
  hdr <- names(read.csv(fxp(f), nrows = 1, check.names = FALSE))
  read.csv(fxp(f), colClasses = id_cols[intersect(names(id_cols), hdr)], stringsAsFactors = FALSE)
}
feed_all <- read_fx("espn_fallback_feed.csv")
box_all <- read_fx("espn_fallback_box.csv")
rel_all <- read_fx("espn_fallback_release.csv")
fx <- lapply(setNames(nm = c("401910070", "401910042")), function(g) list(
  feed = feed_all[feed_all$game_id == g, ],
  box = box_all[box_all$game_id == g, c("athlete_id", "athlete_display_name")],
  release = rel_all[rel_all$game_id == g, setdiff(names(rel_all), "game_id")]))

cat("== (a) derived columns equal the release ==\n")
for (g in c("401910070", "401910042")) {
  d <- derive_release_columns(fx[[g]]$feed, fx[[g]]$box)
  rel <- fx[[g]]$release
  m <- merge(rel, d, by = "id", suffixes = c(".release", ".derived"))
  check(nrow(m) == nrow(rel) && nrow(rel) > 400, sprintf("game %s: every release row joins on id (%d rows)", g, nrow(m)))
  for (cl in setdiff(names(rel), "id")) {
    bad <- sum(!same(m[[paste0(cl, ".release")]], m[[paste0(cl, ".derived")]]))
    check(bad == 0, sprintf("game %s: %s matches (%d mismatches)", g, cl, bad))
  }
}
check(max(fx[["401910042"]]$feed$period_number) >= 5, "fixture includes an overtime period")
d0 <- derive_release_columns(fx[["401910070"]]$feed, NULL)
check(!"athlete_name_1" %in% names(d0),
      "without a box, no athlete names are invented")
check(isTRUE(all.equal(.clock_to_seconds(c("11:04", "0:57.4", "57.4")), c(664, 57.4, 57.4))) &&
        is.na(.clock_to_seconds("x")), "clock parser handles M:SS, 0:SS.s and SS.s")

cat("== (b) scoreboard keeps final games only ==\n")
sb_calls <- character(0)
fake_sb <- function(season) {
  sb_calls <<- c(sb_calls, season)
  if (season == "20261203") stop("timeout")
  data.frame(game_id = paste0(season, c("1", "2")),
             status_name = c("STATUS_FINAL", "STATUS_IN_PROGRESS"), stringsAsFactors = FALSE)
}
ids <- quiet(espn_completed_game_ids(as.Date("2026-12-02"), as.Date("2026-12-04"), scoreboard_fn = fake_sb))
check(identical(sb_calls, c("20261202", "20261203", "20261204")), "one scoreboard call per date, inclusive")
check(identical(ids, c("202612021", "202612041")), "in-progress games and a failed date are skipped")
check(length(espn_completed_game_ids(as.Date("2026-12-05"), as.Date("2026-12-04"), scoreboard_fn = fake_sb)) == 0,
      "an empty date range asks for nothing")

cat("== (c) top-up adds only missing games ==\n")
base <- data.frame(id = c("11", "12"), game_id = c(1L, 1L), game_date = as.Date("2026-12-01"),
                   period_number = 1L, clock_display_value = c("12:00", "11:40"), type_text = "Jumpshot",
                   team_id = "5", home_team_id = "5", away_team_id = "6",
                   athlete_id_1 = NA_character_, athlete_id_2 = NA_character_, athlete_id_3 = NA_character_,
                   game_play_number = 1:2, qtr = 1L, start_game_seconds_remaining = c(2880, 2860),
                   stringsAsFactors = FALSE)
feed_for <- function(g) data.frame(id = paste0(g, c("1", "2")), game_id = as.integer(g),
                                   game_date = as.Date("2026-12-03"), period_number = 1L,
                                   clock_display_value = c("12:00", "11:30"), type_text = c("Jumpshot", "Full Timeout"),
                                   team_id = "6", home_team_id = "5", away_team_id = "6",
                                   athlete_id_1 = NA_character_, athlete_id_2 = NA_character_, athlete_id_3 = NA_character_,
                                   wallclock = "2026-12-03T01:00:00Z", stringsAsFactors = FALSE)
pbp_calls <- character(0)
fake_pbp <- function(g) { pbp_calls <<- c(pbp_calls, g); if (g == "3") stop("HTTP 404"); feed_for(g) }
fake_box <- function(g) stop("no box")
msgs <- character(0)
out <- withCallingHandlers(
  espn_topup(base, c("1", "2", "3"), kind = "pbp", pbp_fn = fake_pbp, box_fn = fake_box, tag = "T"),
  message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") })
check(identical(pbp_calls, c("2", "3")), "games already in the cache are not fetched")
check(identical(sort(unique(as.character(out$game_id))), c("1", "2")), "the failed game is skipped, the good one added")
check(identical(espn_fallback_ids(out), "2"), "added game is recorded as a fallback game")
check(any(grepl("^>>> \\[FALLBACK\\] \\[T\\] Added 1 game", msgs)), "a [FALLBACK] line is logged")
check(any(grepl("\\[WARN\\].*game 3", msgs)), "the failed game is logged as a warning")
check(identical(names(out), names(base)), "feed-only columns are dropped; the cache keeps its schema")
check(is.character(out$id) && is.integer(out$game_id), "column types follow the cache")
g2 <- out[as.character(out$game_id) == "2", ]
check(identical(g2$start_game_seconds_remaining, c(2880, 2850)) && identical(g2$qtr, c(1L, 1L)),
      "derived columns are filled on added rows")
same_again <- quiet(espn_topup(out, c("1", "2"), kind = "pbp", pbp_fn = fake_pbp, box_fn = fake_box))
check(nrow(same_again) == nrow(out) && identical(espn_fallback_ids(same_again), "2"),
      "a second top-up with nothing missing changes nothing")

cat("== (d) the release wins ==\n")
release_caught_up <- rbind(base, transform(base, id = c("21", "22"), game_id = 2L, game_date = as.Date("2026-12-03")))
merged <- merge_release_over_fallback(release_caught_up, out)
check(nrow(merged) == 4 && identical(espn_fallback_ids(merged), character(0)),
      "fallback game 2 is replaced by the release's rows")
check(identical(sort(merged$id[merged$game_id == 2]), c("21", "22")), "the rows kept are the release's")
release_stalled <- base
kept <- merge_release_over_fallback(release_stalled, out)
check(identical(sort(unique(as.character(kept$game_id))), c("1", "2")) && identical(espn_fallback_ids(kept), "2"),
      "fallback games the release still lacks are kept and stay tagged")
self <- merge_release_over_fallback(out, out)
check(nrow(self) == nrow(out) && identical(espn_fallback_ids(self), "2"),
      "a failed pull that hands back the cache keeps the fallback tag")
check(!anyDuplicated(paste(merged$game_id, merged$id)) && !anyDuplicated(paste(kept$game_id, kept$id)),
      "no duplicate rows after merging")

cat("== (e) load_pbp_season_cached with the fallback ==\n")
dir <- tempfile("pbpfb"); dir.create(dir)
saveRDS(base, file.path(dir, "nba_pbp_2027.rds"))
Sys.setFileTime(file.path(dir, "nba_pbp_2027.rds"), Sys.time() - 24 * 3600)
fb <- list(kind = "pbp", pbp_fn = fake_pbp, box_fn = fake_box,
           scoreboard_fn = function(season) data.frame(
             game_id = if (season == "20261203") "2" else character(0),
             status_name = if (season == "20261203") "STATUS_FINAL" else character(0), stringsAsFactors = FALSE))
pbp_calls <- character(0)
got <- quiet(load_pbp_season_cached(2027, dir, 2027, function(seasons) base, today = as.Date("2026-12-05"),
                                    fallback = fb))
check(identical(sort(unique(as.character(got$game_id))), c("1", "2")), "stalled release + fallback reaches the latest final game")
saved <- readRDS(file.path(dir, "nba_pbp_2027.rds"))
check(nrow(saved) == 4 && identical(espn_fallback_ids(saved), "2"), "the cache is saved with its fallback tag")
Sys.setFileTime(file.path(dir, "nba_pbp_2027.rds"), Sys.time() - 24 * 3600)
got2 <- quiet(load_pbp_season_cached(2027, dir, 2027, function(seasons) release_caught_up,
                                     today = as.Date("2026-12-05"), fallback = fb))
check(identical(sort(got2$id[got2$game_id == 2]), c("21", "22")) && length(espn_fallback_ids(got2)) == 0,
      "once the release has the game, its rows replace the fallback rows")
past <- quiet(load_pbp_season_cached(2026, dir, 2027, function(seasons) base, today = as.Date("2026-12-05"),
                                     fallback = fb))
check(length(espn_fallback_ids(past)) == 0, "completed seasons never use the fallback")
Sys.setenv(NBA_ESPN_FALLBACK = "0")
check(is.null(espn_fallback_config("pbp")), "NBA_ESPN_FALLBACK=0 turns the fallback off")
Sys.unsetenv("NBA_ESPN_FALLBACK")
unlink(dir, recursive = TRUE)

cat("== (f) a game whose feed has no three-player play (NBA_analytics#663) ==\n")
# Fixture: tests/fixtures/espn_summary_pbp_two_participants.json, the first 40 plays
# of game 401910210's summary feed captured 2026-12-29 (header trimmed to the fields
# the parser reads, play sentences blanked). No play in that game lists three players.
two_txt <- paste(readLines(fxp("espn_summary_pbp_two_participants.json"), warn = FALSE, encoding = "UTF-8"),
                 collapse = "\n")
n_part <- function(txt) vapply(jsonlite::fromJSON(txt, simplifyVector = FALSE)$plays,
                               function(p) length(p$participants), 0L)
check(max(n_part(two_txt)) == 2L, "fixture: no play lists three players")
# hoopR 3.1.0's parser names four columns (play id + three athlete ids) whatever the
# feed holds, so it stops on such a game. This stand-in stops the same way.
strict_parse <- function(resp) {
  j <- jsonlite::fromJSON(resp, simplifyVector = FALSE)
  widest <- max(vapply(j$plays, function(p) length(p$participants), 0L))
  if (widest != 3L) stop(sprintf("'names' attribute [4] must be the same length as the vector [%d]", widest + 1L))
  ath <- function(p, k) if (length(p$participants) >= k && !is.null(p$participants[[k]]$athlete$id))
    as.character(p$participants[[k]]$athlete$id) else NA_character_
  data.frame(id = vapply(j$plays, function(p) as.character(p$id), ""), game_id = as.integer(j$header$id),
             athlete_id_1 = vapply(j$plays, ath, "", k = 1L), athlete_id_2 = vapply(j$plays, ath, "", k = 2L),
             athlete_id_3 = vapply(j$plays, ath, "", k = 3L), stringsAsFactors = FALSE)
}
check(inherits(tryCatch(strict_parse(two_txt), error = function(e) e), "error"),
      "the feed as served stops a parser that expects three athlete columns")
pad <- espn_pad_participants(two_txt)
check(isTRUE(pad$padded) && max(n_part(pad$text)) == 3L && sum(n_part(pad$text) == 3L) == 1L,
      "padding gives exactly one play a third, empty player slot")
before <- jsonlite::fromJSON(two_txt, simplifyVector = FALSE)
after <- jsonlite::fromJSON(pad$text, simplifyVector = FALSE)
hit <- which(n_part(pad$text) == 3L)
check(is.null(after$plays[[hit]]$participants[[3]]$athlete$id), "the added slot holds no athlete id")
after$plays[[hit]]$participants <- after$plays[[hit]]$participants[1:2]
check(identical(before, after), "nothing else in the feed changes")
three_txt <- pad$text
again <- espn_pad_participants(three_txt)
check(!isTRUE(again$padded) && identical(again$text, three_txt), "a feed that already has a three-player play is left as served")

text_calls <- character(0)
fake_text <- function(g) { text_calls <<- c(text_calls, g); two_txt }
msgs <- character(0)
got <- withCallingHandlers(
  espn_nba_pbp_resilient("401910210", pbp_fn = function(g) NULL, text_fn = fake_text, parse_fn = strict_parse),
  message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") })
check(is.data.frame(got) && nrow(got) == 40L, "the game the parser returned nothing for is parsed: all 40 plays")
check(all(is.na(got$athlete_id_3)) && sum(!is.na(got$athlete_id_2)) == 9L,
      "athlete_id_3 is empty on every play; the two-player plays keep both ids")
check(any(grepl("^>>> \\[FALLBACK\\].*401910210", msgs)), "the repair is logged with the game id")
text_calls <- character(0)
ok_frame <- data.frame(id = "1", game_id = 9L, stringsAsFactors = FALSE)
direct <- quiet(espn_nba_pbp_resilient("9", pbp_fn = function(g) ok_frame, text_fn = fake_text, parse_fn = strict_parse))
check(identical(direct, ok_frame) && length(text_calls) == 0L, "a game the parser handles is returned as is, with no second request")
none <- quiet(espn_nba_pbp_resilient("9", pbp_fn = function(g) NULL, text_fn = function(g) three_txt,
                                     parse_fn = function(resp) stop("parser must not be called")))
check(is.null(none), "a failure with another cause is not repaired: the game stays missing")

msgs <- character(0)
silent <- withCallingHandlers(
  espn_topup(base, c("1", "4"), kind = "pbp", pbp_fn = function(g) NULL, box_fn = fake_box, tag = "T"),
  message = function(m) { msgs <<- c(msgs, conditionMessage(m)); invokeRestart("muffleMessage") })
check(identical(sort(unique(as.character(silent$game_id))), "1") && any(grepl("\\[WARN\\] \\[T\\].*game 4", msgs)),
      "a fetch that returns nothing is logged as a warning, not skipped in silence")

# espn_fallback_config() names hoopR's fetchers, so these two need hoopR installed
# (the pipeline machine has it; CI does not).
if (requireNamespace("hoopR", quietly = TRUE)) {
  check(identical(espn_fallback_config("pbp")$pbp_fn, espn_nba_pbp_resilient),
        "the scheduled run's play-by-play top-up uses the resilient fetch")
  real <- quiet(espn_nba_pbp_resilient("401910210", pbp_fn = function(g) NULL, text_fn = fake_text))
  check(is.data.frame(real) && nrow(real) == 40L && all(is.na(real$athlete_id_3)) &&
          all(c("shooting_play", "coordinate_x_raw", "team_id", "home_team_id", "away_team_id") %in% names(real)),
        sprintf("hoopR %s's own parser reads the padded feed: 40 plays with the columns the boards read",
                as.character(utils::packageVersion("hoopR"))))
} else {
  cat("  SKIP: hoopR is not installed, so the config and hoopR's own parser are not exercised here\n")
}

cat(sprintf("\n%d passed, %d failed\n", n_pass, n_fail))
if (n_fail > 0) quit(status = 1)
