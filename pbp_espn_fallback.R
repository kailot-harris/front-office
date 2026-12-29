# ==============================================================================
# pbp_espn_fallback.R
# Per-game ESPN top-up for the current-season play-by-play and player box caches.
#
# WHY: hoopR::load_nba_pbp() / load_nba_player_box() read sportsdataverse's
# release files, which are rebuilt from their hoopR-nba-raw scraper. When that
# scraper stops (from about 2026-12-02 ESPN answered it with HTTP 403, so the
# releases stayed at the 2026-12-01 games; sportsdataverse/hoopR-nba-data#39),
# every play-by-play board here stops too and the manifest lag gate fails.
# ESPN's per-game feeds still answer from this workstation, so games the release
# is missing are fetched one at a time with hoopR::espn_nba_pbp() and
# hoopR::espn_nba_player_box() and appended to the cache.
#
# WHAT IS DERIVED: the per-game feeds lack columns the release build adds. The
# ones this repo reads are rebuilt here from the feed itself (game_play_number,
# qtr/period/half, clock_minutes/clock_seconds, the start_/end_ seconds-remaining
# columns, timeout flags, lag/lead period columns, athlete_name_1..3 from the
# same game's player box). Possession and second-chance columns (and the player
# box sc_* columns) are left NA: nothing in this repo reads them, and rebuilding
# them would mean re-implementing the release's possession logic. Columns that
# exist only in the release are filled with NA by bind_rows; columns that exist
# only in the per-game feed are dropped so the cache keeps the release schema.
# tests/test_pbp_espn_fallback.R checks every derived column against release
# rows for games present in both.
#
# THE RELEASE WINS: the cache records which games came from this fallback
# (attribute "espn_fallback_game_ids"). When the release later contains those
# games, the release rows replace the fallback rows (see
# load_pbp_season_cached() in pbp_cache_utils.R).
#
# A GAME WITH NO THREE-PLAYER PLAY (NBA_analytics#663): hoopR 3.1.0's per-game
# parser names four columns (play id and three athlete ids) whatever the feed
# holds. When no play in a game lists three players (game 401910210, 2026-12-28,
# was the first seen) it stops, hoopR reports that and returns NULL, and the game
# never reached the cache, so every play-by-play board for both teams went blank.
# espn_nba_pbp_resilient() asks hoopR first; when hoopR returns nothing and the
# feed is of that shape, it gives one play a third, empty player slot and hands
# the feed to hoopR's own parser. No play, player or value is added: the slot has
# no athlete id, so athlete_id_3 is NA on every row, as the feed says.
# ==============================================================================

suppressPackageStartupMessages(library(dplyr))

ESPN_FALLBACK_ATTR <- "espn_fallback_game_ids"

espn_fallback_ids <- function(df) {
  ids <- attr(df, ESPN_FALLBACK_ATTR, exact = TRUE)
  if (is.null(ids)) character(0) else as.character(ids)
}

# Regulation quarters are 12 minutes and overtimes 5 (NBA rules), which is what
# the release's seconds-remaining columns count down from.
.nba_period_seconds <- function(period) ifelse(period <= 4L, 12L * 60L, 5L * 60L)

.clock_to_seconds <- function(display) {
  # ESPN shows "M:SS" above one minute and "S.s" (tenths) inside the last minute.
  out <- rep(NA_real_, length(display))
  mmss <- grepl("^[0-9]+:[0-9]{1,2}([.][0-9]+)?$", display)
  parts <- strsplit(display[mmss], ":", fixed = TRUE)
  out[mmss] <- vapply(parts, function(p) as.numeric(p[1]) * 60 + as.numeric(p[2]), 0)
  secs <- !mmss & grepl("^[0-9]+(\\.[0-9]+)?$", display)
  out[secs] <- as.numeric(display[secs])
  out
}

# Rebuild the release-only columns this repo reads from one game's per-game feed.
# `box` is the same game's player box (for athlete names); may be NULL.
derive_release_columns <- function(pbp, box = NULL) {
  if (is.null(pbp) || nrow(pbp) == 0) return(pbp)
  pbp <- as.data.frame(pbp)
  period <- as.integer(pbp$period_number)
  clock_sec <- if ("clock_value" %in% names(pbp)) as.numeric(pbp$clock_value) else .clock_to_seconds(pbp$clock_display_value)
  q_len <- .nba_period_seconds(period)

  # Seconds remaining at the start of each play: in the quarter, in the half
  # (overtime counts as its own span) and in the game (overtime: the period alone).
  start_q <- clock_sec
  start_h <- ifelse(period %in% c(1L, 3L), clock_sec + 12L * 60L, clock_sec)
  start_g <- ifelse(period <= 4L, clock_sec + (4L - period) * 12L * 60L, clock_sec)
  nxt <- function(x) c(x[-1], NA)

  half <- ifelse(period <= 2L, 1L, 2L)
  is_timeout <- grepl("timeout", pbp$type_text, ignore.case = TRUE)
  team <- as.character(pbp$team_id)

  pbp$game_play_number <- seq_len(nrow(pbp))
  pbp$qtr <- period
  pbp$period <- period
  pbp$half <- half
  pbp$game_half <- half
  # The release writes clocks inside the last minute as "0:SS.s"; the feed as "SS.s".
  disp <- as.character(pbp$clock_display_value)
  disp <- ifelse(!is.na(disp) & !grepl(":", disp, fixed = TRUE), paste0("0:", disp), disp)
  pbp$clock_display_value <- disp
  pbp$time <- disp
  pbp$clock_minutes <- as.integer(clock_sec %/% 60)
  pbp$clock_seconds <- clock_sec - 60 * (clock_sec %/% 60)
  pbp$home_timeout_called <- is_timeout & team == as.character(pbp$home_team_id)
  pbp$away_timeout_called <- is_timeout & team == as.character(pbp$away_team_id)
  pbp$lag_qtr <- c(NA, period[-length(period)])
  pbp$lead_qtr <- nxt(period)
  pbp$lag_half <- c(NA, half[-length(half)])
  pbp$lead_half <- nxt(half)
  pbp$start_quarter_seconds_remaining <- start_q
  pbp$start_half_seconds_remaining <- start_h
  pbp$start_game_seconds_remaining <- start_g
  # End of a play = start of the next play in the same period; the last play of
  # a period ends with that period's clock at zero; the game's final row has no
  # end (NA), as in the release.
  same_period <- (nxt(period) == period) %in% TRUE
  zero_h <- ifelse(period %in% c(1L, 3L), 12L * 60L, 0L)
  zero_g <- ifelse(period <= 4L, (4L - period) * 12L * 60L, 0L)
  pbp$end_quarter_seconds_remaining <- ifelse(same_period, nxt(start_q), 0)
  pbp$end_half_seconds_remaining <- ifelse(same_period, nxt(start_h), zero_h)
  pbp$end_game_seconds_remaining <- ifelse(same_period, nxt(start_g), zero_g)
  last <- nrow(pbp)
  pbp$end_quarter_seconds_remaining[last] <- NA
  pbp$end_half_seconds_remaining[last] <- NA
  pbp$end_game_seconds_remaining[last] <- NA
  pbp$score_source <- "espn_per_game"

  if (!is.null(box) && nrow(box) > 0) {
    nm <- setNames(as.character(box$athlete_display_name), as.character(box$athlete_id))
    for (k in 1:3) {
      id_col <- paste0("athlete_id_", k)
      if (id_col %in% names(pbp)) pbp[[paste0("athlete_name_", k)]] <- unname(nm[as.character(pbp[[id_col]])])
    }
  }
  pbp
}

# The summary feed hoopR::espn_nba_pbp() reads, as text.
ESPN_SUMMARY_URL <- "http://site.api.espn.com/apis/site/v2/sports/basketball/nba/summary?event=%s"
.espn_summary_text <- function(game_id) {
  res <- httr::RETRY("GET", sprintf(ESPN_SUMMARY_URL, game_id), times = 3, quiet = TRUE)
  httr::stop_for_status(res)
  httr::content(res, as = "text", encoding = "UTF-8")
}

# hoopR's own parser for that feed (internal to hoopR, so looked up at call time).
.hoopr_pbp_parser <- function() utils::getFromNamespace("helper_espn_nba_pbp", "hoopR")

# When the feed has plays with players but none with three, give the play with the
# most players empty slots up to three. Returns list(text, padded); a feed that
# needs nothing comes back exactly as served.
espn_pad_participants <- function(txt) {
  j <- jsonlite::fromJSON(txt, simplifyVector = FALSE)
  n <- vapply(j$plays, function(p) length(p$participants), 0L)
  if (length(n) == 0 || max(n) == 0L || max(n) >= 3L) return(list(text = txt, padded = FALSE))
  i <- which.max(n)
  while (length(j$plays[[i]]$participants) < 3L) {
    j$plays[[i]]$participants <- c(j$plays[[i]]$participants, list(list(athlete = list(id = NULL))))
  }
  list(text = as.character(jsonlite::toJSON(j, auto_unbox = TRUE, null = "null", na = "null", digits = NA)),
       padded = TRUE)
}

# One game's play-by-play from the per-game feed. hoopR first; if it returns
# nothing, the three-player repair above. Any other failure leaves the game
# missing (NULL), which espn_topup() logs.
espn_nba_pbp_resilient <- function(game_id, pbp_fn = hoopR::espn_nba_pbp, text_fn = .espn_summary_text,
                                   parse_fn = .hoopr_pbp_parser()) {
  got <- pbp_fn(game_id)
  if (is.data.frame(got) && nrow(got) > 0) return(got)
  pad <- espn_pad_participants(text_fn(game_id))
  if (!isTRUE(pad$padded)) return(NULL)
  out <- parse_fn(pad$text)
  if (!is.data.frame(out) || nrow(out) == 0) return(NULL)
  message(sprintf(">>> [FALLBACK] Game %s: no play lists three players, which hoopR's parser cannot read; parsed %d plays with an empty third player slot.",
                  game_id, nrow(out)))
  out
}

# Align `new` to `base`'s columns and types: drop columns `base` lacks, coerce
# shared columns to `base`'s class. Missing columns become NA in bind_rows.
.align_to <- function(new, base) {
  new <- as.data.frame(new)[, intersect(names(new), names(base)), drop = FALSE]
  for (cl in names(new)) {
    target <- class(base[[cl]])[1]
    if (identical(class(new[[cl]])[1], target)) next
    new[[cl]] <- switch(target,
      character = if (is.double(new[[cl]])) .pbp_as_character(new[[cl]]) else as.character(new[[cl]]),
      integer   = as.integer(new[[cl]]),
      numeric   = as.numeric(new[[cl]]),
      logical   = as.logical(new[[cl]]),
      Date      = as.Date(new[[cl]]),
      new[[cl]])
  }
  new
}

# Settings for load_pbp_season_cached(fallback = ...) and espn_fallback_apply().
# kind is "pbp", "player_box" or "team_box". Returns NULL (fallback off) when
# NBA_ESPN_FALLBACK is "0".
espn_fallback_config <- function(kind = c("pbp", "player_box", "team_box"),
                                 scoreboard_fn = hoopR::espn_nba_scoreboard,
                                 pbp_fn = espn_nba_pbp_resilient,
                                 box_fn = hoopR::espn_nba_player_box,
                                 team_box_fn = hoopR::espn_nba_team_box) {
  if (identical(Sys.getenv("NBA_ESPN_FALLBACK"), "0")) return(NULL)
  list(kind = match.arg(kind), scoreboard_fn = scoreboard_fn, pbp_fn = pbp_fn, box_fn = box_fn,
       team_box_fn = team_box_fn)
}

# Completed regular/postseason games on ESPN's scoreboard for each date in
# [from, to]. Returns character game ids (empty on any failure, logged).
espn_completed_game_ids <- function(from, to, scoreboard_fn = hoopR::espn_nba_scoreboard, tag = "PBP") {
  if (is.na(from) || is.na(to) || from > to) return(character(0))
  ids <- character(0)
  for (d in as.list(seq(as.Date(from), as.Date(to), by = "day"))) {
    sb <- tryCatch(scoreboard_fn(season = format(d, "%Y%m%d")), error = function(e) {
      message(sprintf(">>> [WARN] [%s] ESPN scoreboard %s failed: %s", tag, format(d), conditionMessage(e)))
      NULL
    })
    if (is.null(sb) || nrow(sb) == 0) next
    done <- sb$status_name %in% "STATUS_FINAL"
    ids <- c(ids, as.character(sb$game_id[done]))
  }
  unique(ids)
}

# Append games in `game_ids` that `base` lacks, fetched per game. `kind` is
# "pbp", "player_box" or "team_box". Never stops: a failed game is logged and skipped.
# The per-game team box has every release team-box column except the sc_*
# (second-chance) ones, which are left NA.
espn_topup <- function(base, game_ids, kind = c("pbp", "player_box", "team_box"),
                       pbp_fn = espn_nba_pbp_resilient, box_fn = hoopR::espn_nba_player_box,
                       tag = "PBP", team_box_fn = hoopR::espn_nba_team_box) {
  kind <- match.arg(kind)
  prior <- espn_fallback_ids(base)
  base <- as.data.frame(base)
  have <- unique(as.character(base$game_id))
  missing <- setdiff(as.character(game_ids), have)
  if (length(missing) == 0) {
    attr(base, ESPN_FALLBACK_ATTR) <- prior
    return(base)
  }
  frames <- list()
  failed <- list()
  for (g in missing) {
    got <- tryCatch({
      if (kind == "pbp") {
        # The box only supplies athlete names; a play-by-play game still lands without it.
        box <- tryCatch(box_fn(g), error = function(e) NULL)
        derive_release_columns(pbp_fn(g), box)
      } else if (kind == "team_box") {
        team_box_fn(g)
      } else {
        box_fn(g)
      }
    }, error = function(e) {
      message(sprintf(">>> [WARN] [%s] ESPN per-game %s fetch failed for game %s: %s", tag, kind, g, conditionMessage(e)))
      failed[[g]] <<- TRUE
      NULL
    })
    if (!is.null(got) && nrow(got) > 0) {
      frames[[g]] <- .align_to(got, base)
    } else if (is.null(failed[[g]])) {
      # hoopR reports its own errors and returns NULL, so nothing was raised here.
      message(sprintf(">>> [WARN] [%s] ESPN per-game %s fetch returned no rows for game %s; the game stays missing.", tag, kind, g))
    }
  }
  if (length(frames) == 0) {
    attr(base, ESPN_FALLBACK_ATTR) <- prior
    return(base)
  }
  out <- as.data.frame(bind_rows(c(list(base), unname(frames))))
  added <- names(frames)
  attr(out, ESPN_FALLBACK_ATTR) <- unique(c(prior, added))
  message(sprintf(">>> [FALLBACK] [%s] Added %d game(s) of %s from ESPN's per-game feed (release lacks them): %s",
                  tag, length(added), kind, paste(added, collapse = ", ")))
  out
}

# Replace fallback rows with release rows once the release has those games.
# `release` is a fresh release pull; `cached` the cache (possibly with fallback
# games). Returns the release plus any fallback games the release still lacks.
merge_release_over_fallback <- function(release, cached) {
  release_fb <- espn_fallback_ids(release)
  release <- as.data.frame(release)
  attr(release, ESPN_FALLBACK_ATTR) <- release_fb
  fb <- espn_fallback_ids(cached)
  if (is.null(cached) || length(fb) == 0) {
    attr(release, ESPN_FALLBACK_ATTR) <- character(0)
    return(release)
  }
  # Games `release` has only because it is itself a fallback-topped cache (a
  # failed pull handed back the cache) do not count as the release having them.
  release_ids <- setdiff(unique(as.character(release$game_id)), espn_fallback_ids(release))
  still <- setdiff(fb, release_ids)
  keep <- as.data.frame(cached)[as.character(cached$game_id) %in% still, , drop = FALSE]
  keep <- keep[!as.character(keep$game_id) %in% unique(as.character(release$game_id)), , drop = FALSE]
  out <- if (nrow(keep) > 0) bind_rows(release, .align_to(keep, release)) else release
  out <- as.data.frame(out)
  attr(out, ESPN_FALLBACK_ATTR) <- still
  out
}

# One step for a table refreshed outside load_pbp_season_cached() (the matchups
# team and player box caches): release rows win over fallback rows in `prior`
# (the cache as it was before the pull), then completed games after the result's
# last date are fetched per game. `release` may be `prior` itself when the pull
# failed. Needs .pbp_max_date() from pbp_cache_utils.R.
espn_fallback_apply <- function(release, prior, fallback, today = Sys.Date(), tag = "PBP") {
  out <- merge_release_over_fallback(release, prior)
  ids <- espn_completed_game_ids(.pbp_max_date(out), as.Date(today) - 1,
                                 scoreboard_fn = fallback$scoreboard_fn, tag = tag)
  espn_topup(out, ids, kind = fallback$kind, pbp_fn = fallback$pbp_fn, box_fn = fallback$box_fn,
             team_box_fn = fallback$team_box_fn, tag = tag)
}
