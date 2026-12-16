# ==============================================================================
# pbp_cache_utils.R
# Shared helpers for the play-by-play stages (build_stint_dataset.R,
# build_tactical_events_dataset.R). Issue #143.
#
# 1. pbp_bind_seasons(): hoopR play-by-play does not keep one column type across
#    seasons (`id` is numeric in 2025-26 and character in 2026-27), so a plain
#    bind_rows() of two seasons fails. Columns whose class differs are coerced to
#    a common type first: character when any season has it as character (or when
#    the classes are otherwise incompatible), numeric when all are numeric/logical.
#    Values are not changed beyond the type.
#
# 2. pbp_cache_decision() / load_pbp_season_cached(): a non-empty per-season
#    cache used to be returned without checking whether it was current, so
#    cache/nba_pbp_<current>.rds never refreshed once written. The current season
#    is now refetched when its latest game_date is behind; completed seasons keep
#    coming from cache. A failed or empty refetch keeps the existing cache and
#    logs a ">>> [WARN]" line; it never empties the cache or stops the stage.
# ==============================================================================

suppressPackageStartupMessages(library(dplyr))

# Integer-valued doubles (ESPN ids) become plain digit strings, never "4e+09".
.pbp_as_character <- function(x) {
  if (is.double(x) && all(is.na(x) | x == round(x))) {
    out <- sprintf("%.0f", x)
    out[is.na(x)] <- NA_character_
    return(out)
  }
  as.character(x)
}

.pbp_class <- function(x) paste(class(x), collapse = "/")

# Returns a data.frame (name + one class column per frame) of every column whose
# class differs between the frames. Columns present in only one frame are not
# type conflicts (bind_rows fills them with NA) and are not listed.
pbp_type_mismatches <- function(frames, labels = NULL) {
  if (is.null(labels)) labels <- paste0("frame_", seq_along(frames))
  cols <- unique(unlist(lapply(frames, names)))
  rows <- lapply(cols, function(cl) {
    cls <- vapply(frames, function(f) if (cl %in% names(f)) .pbp_class(f[[cl]]) else NA_character_, "")
    if (length(unique(na.omit(cls))) > 1) {
      as.data.frame(as.list(setNames(c(cl, cls), c("name", labels))), stringsAsFactors = FALSE)
    } else NULL
  })
  rows <- Filter(Negate(is.null), rows)
  if (length(rows) == 0) {
    return(as.data.frame(setNames(replicate(length(labels) + 1, character(0), simplify = FALSE),
                                  c("name", labels)), stringsAsFactors = FALSE))
  }
  do.call(rbind, rows)
}

# Coerce mismatched columns to a common type, then bind.
pbp_bind_seasons <- function(frames, labels = NULL, tag = "PBP") {
  frames <- Filter(function(f) !is.null(f) && nrow(f) > 0, frames)
  if (length(frames) == 0) return(NULL)
  frames <- lapply(frames, as.data.frame)
  if (length(frames) == 1) return(frames[[1]])
  if (is.null(labels) || length(labels) != length(frames)) labels <- paste0("frame_", seq_along(frames))
  mm <- pbp_type_mismatches(frames, labels)
  for (cl in mm$name) {
    vals <- lapply(frames, function(f) if (cl %in% names(f)) f[[cl]] else NULL)
    vals <- Filter(Negate(is.null), vals)
    all_numeric <- all(vapply(vals, function(v) (is.numeric(v) || is.logical(v)) && !is.factor(v), TRUE))
    to <- if (all_numeric) "numeric" else "character"
    frames <- lapply(frames, function(f) {
      if (cl %in% names(f)) f[[cl]] <- if (to == "numeric") as.numeric(f[[cl]]) else .pbp_as_character(f[[cl]])
      f
    })
    message(sprintf(">>> [%s] Column `%s` differs across seasons (%s); coerced to %s before binding.",
                    tag, cl, paste(sprintf("%s=%s", labels, unlist(mm[mm$name == cl, labels])), collapse = ", "), to))
  }
  bind_rows(frames)
}

# Pure decision, no I/O, so it can be tested without the network.
#   "fetch"   - no usable cache; fetch it.
#   "refetch" - current season whose cache is behind; try to refresh it.
#   "cache"   - use the cache as is.
# The current season is behind when its latest game_date is before yesterday
# (games from yesterday may not be published yet) and the file has not already
# been refreshed within min_refresh_age_hours (so back-to-back stages, or an
# off-day with no new games, do not refetch on every call).
#
# reference_date (optional): when given, the cache is behind when its latest game_date is
# before that date, instead of before yesterday. The player box cache passes the later of
# the play-by-play max date and the latest completed game, so it can never lag the
# play-by-play it is joined to (front-office#191).
pbp_cache_decision <- function(season, current_season, cache_rows, cache_max_date,
                               cache_age_hours, today = Sys.Date(),
                               min_refresh_age_hours = 6, reference_date = NULL) {
  if (is.null(cache_rows) || is.na(cache_rows) || cache_rows == 0) return("fetch")
  if (season < current_season) return("cache")
  if (is.null(cache_max_date) || is.na(cache_max_date)) return("refetch")
  behind_by <- if (!is.null(reference_date) && !is.na(reference_date)) as.Date(reference_date) else (as.Date(today) - 1)
  behind <- as.Date(cache_max_date) < behind_by
  recently_refreshed <- !is.na(cache_age_hours) && cache_age_hours < min_refresh_age_hours
  if (behind && !recently_refreshed) "refetch" else "cache"
}

.pbp_max_date <- function(d) {
  if (is.null(d) || !"game_date" %in% names(d)) return(as.Date(NA))
  suppressWarnings(max(as.Date(d$game_date), na.rm = TRUE))
}

# NBA_analytics#525: the reshaped release scores plays in `order_index` order while
# game_play_number still follows the old order. A game is reordered only when
# order_index is complete for it: present, non-missing and unique on every row.
# Its game_play_number values are then reassigned in that order. Any other game
# (older seasons, ESPN fallback rows, partial order_index) is left untouched.
# Also warns, never stops, about games whose running score decreases in the order used.
# One game's order_index is usable as play order only when it is complete and
# unique. The free-throw crediting rule (stint_clock_utils.R) uses the same test.
pbp_has_play_order <- function(order_index) {
  length(order_index) > 0L && !anyNA(order_index) && !anyDuplicated(order_index)
}

pbp_apply_play_order <- function(pbp, tag = "PBP") {
  if (is.null(pbp) || !nrow(pbp) || !all(c("game_id", "game_play_number") %in% names(pbp))) return(pbp)
  games <- split(seq_len(nrow(pbp)), as.character(pbp$game_id))
  perm <- seq_len(nrow(pbp))
  play_no <- pbp$game_play_number
  if ("order_index" %in% names(pbp)) {
    for (rows in games) {
      idx <- pbp$order_index[rows]
      if (!pbp_has_play_order(idx)) next
      perm[rows] <- rows[order(idx)]
      old <- pbp$game_play_number[rows]
      play_no[rows] <- if (anyNA(old) || anyDuplicated(old)) seq_along(rows) else sort(old)
    }
  }
  out <- pbp
  if (!identical(perm, seq_len(nrow(pbp)))) {
    out <- pbp[perm, , drop = FALSE]
    # Row subsetting drops custom attributes (the ESPN fallback ids); put them back.
    for (a in names(attributes(pbp))) attr(out, a) <- attr(pbp, a)
  }
  storage.mode(play_no) <- storage.mode(pbp$game_play_number)
  if (!identical(play_no, out$game_play_number)) out$game_play_number <- play_no
  .pbp_warn_score_decreases(out, games, tag)
  out
}

.pbp_warn_score_decreases <- function(pbp, games, tag) {
  if (!all(c("home_score", "away_score") %in% names(pbp))) return(invisible(NULL))
  drops <- function(x) { d <- diff(as.numeric(x)); !is.na(d) & d < 0 }
  n <- vapply(games, function(rows) {
    rows <- rows[order(pbp$game_play_number[rows])]
    sum(drops(pbp$home_score[rows]) | drops(pbp$away_score[rows]))
  }, numeric(1))
  n <- n[n > 0]
  if (length(n)) {
    message(sprintf(">>> [WARN] [%s] running score decreases in play order in %d game(s): %s. Check the release's play ordering.",
                    tag, length(n),
                    paste(sprintf("%s (%d %s)", names(n), n, ifelse(n == 1, "row", "rows")), collapse = ", ")))
  }
  invisible(n)
}

# Load one season of play-by-play from cache_dir/<prefix>_<season>.rds,
# applying pbp_cache_decision(). fetch_fn is called as fetch_fn(seasons = season).
#
# fallback (optional, current season only): espn_fallback_config() from
# pbp_espn_fallback.R. After the release refresh, completed games on ESPN's
# scoreboard after the cache's last date are fetched per game and appended, and
# fallback games the release now has are replaced by the release rows.
load_pbp_season_cached <- function(season, cache_dir, current_season, fetch_fn,
                                   tag = "PBP", label = "play-by-play",
                                   prefix = "nba_pbp", today = Sys.Date(),
                                   reference_date = NULL, fallback = NULL) {
  path <- file.path(cache_dir, sprintf("%s_%d.rds", prefix, season))
  use_fallback <- !is.null(fallback) && season == current_season
  cached <- NULL
  age_h <- NA_real_
  if (file.exists(path)) {
    cached <- tryCatch(readRDS(path), error = function(e) NULL)
    if (!is.null(cached) && nrow(cached) == 0) cached <- NULL
    age_h <- as.numeric(difftime(Sys.time(), file.mtime(path), units = "hours"))
  }
  cache_max <- .pbp_max_date(cached)
  decision <- pbp_cache_decision(season, current_season,
                                 if (is.null(cached)) 0L else nrow(cached),
                                 cache_max, age_h, today = today,
                                 reference_date = reference_date)
  # A cache holding fallback games is re-checked against the release on the
  # normal refresh cadence so the release replaces them once it has them.
  fb_cached <- if (use_fallback && !is.null(cached)) espn_fallback_ids(cached) else character(0)
  if (decision == "cache" && length(fb_cached) > 0 &&
      !(!is.na(age_h) && age_h < 6)) decision <- "refetch"

  if (decision == "cache") {
    message(sprintf(">>> [%s] Loaded season %d %s from cache (%s rows, through %s).",
                    tag, season, label, format(nrow(cached), big.mark = ","), format(cache_max)))
    out <- as.data.frame(cached)
    ordered <- pbp_apply_play_order(out, tag)
    if (!identical(ordered, out)) {
      # Other stages read this file directly. Keep its time: the refresh cadence uses it.
      mtime <- file.mtime(path)
      saveRDS(ordered, path)
      Sys.setFileTime(path, mtime)
      message(sprintf(">>> [%s] Re-saved season %d %s in play order.", tag, season, label))
    }
    return(ordered)
  }

  if (decision == "refetch") {
    message(sprintf(">>> [%s] Season %d %s cache ends %s; refreshing via hoopR...",
                    tag, season, label, format(cache_max)))
  } else {
    message(sprintf(">>> [%s] Fetching season %d %s via hoopR...", tag, season, label))
  }
  fresh <- tryCatch(fetch_fn(seasons = season), error = function(e) {
    message(sprintf(">>> [WARN] hoopR %s fetch failed for season %d: %s", label, season, conditionMessage(e)))
    NULL
  })

  # Compare the release against the cache's release rows only: fallback games
  # are not something the release is expected to have yet.
  cached_release_rows <- if (is.null(cached)) 0L else
    sum(!as.character(cached$game_id) %in% fb_cached)
  ok <- !is.null(fresh) && nrow(fresh) > 0 &&
        (is.null(cached) || nrow(fresh) >= cached_release_rows)
  out <- NULL
  if (ok) {
    out <- if (use_fallback) merge_release_over_fallback(fresh, cached) else as.data.frame(fresh)
    message(sprintf(">>> [%s] Release season %d %s: %s rows, through %s.",
                    tag, season, label, format(nrow(fresh), big.mark = ","), format(.pbp_max_date(fresh))))
  } else if (!is.null(cached)) {
    if (!is.null(fresh) && nrow(fresh) > 0) {
      message(sprintf(">>> [WARN] hoopR returned fewer %s rows for season %d (%s) than the cache (%s); keeping the cache.",
                      label, season, format(nrow(fresh), big.mark = ","), format(cached_release_rows, big.mark = ",")))
    } else {
      message(sprintf(">>> [WARN] Season %d %s refresh returned nothing; keeping the cache (through %s).",
                      season, label, format(cache_max)))
    }
    out <- as.data.frame(cached)
    if (use_fallback) attr(out, ESPN_FALLBACK_ATTR) <- fb_cached
  }
  if (is.null(out)) return(NULL)

  if (use_fallback) {
    # From the cache's last date itself: a partially published day is completed too.
    from <- .pbp_max_date(out)
    ids <- espn_completed_game_ids(from, as.Date(today) - 1,
                                   scoreboard_fn = fallback$scoreboard_fn, tag = tag)
    out <- espn_topup(out, ids, kind = fallback$kind, pbp_fn = fallback$pbp_fn,
                      box_fn = fallback$box_fn, tag = tag)
  }
  out <- pbp_apply_play_order(out, tag)
  # The kept-cache path (failed refresh) must also leave an ordered file behind.
  if (ok || use_fallback || !identical(out, as.data.frame(cached))) {
    mtime <- file.mtime(path)
    saveRDS(out, path)
    # A failed refresh that only reorders the cache must not look like a refresh.
    if (!ok && !use_fallback) Sys.setFileTime(path, mtime)
    message(sprintf(">>> [%s] Saved season %d %s (%s rows, through %s).",
                    tag, season, label, format(nrow(out), big.mark = ","), format(.pbp_max_date(out))))
  }
  out
}

# Latest completed game date in the team box cache (box_scores_cache.rds), or NA when the
# file is absent/unreadable. Used as one reference for player box freshness.
latest_completed_game_date <- function(team_box_path) {
  if (is.null(team_box_path) || !file.exists(team_box_path)) return(as.Date(NA))
  d <- tryCatch(readRDS(team_box_path), error = function(e) NULL)
  .pbp_max_date(d)
}

# The date the current-season player box cache must reach: the later of the play-by-play
# max date and the latest completed game (NA parts ignored).
box_reference_date <- function(pbp, team_box_path = NULL) {
  ds <- c(.pbp_max_date(pbp), latest_completed_game_date(team_box_path))
  ds <- ds[!is.na(ds)]
  if (length(ds) == 0) as.Date(NA) else max(ds)
}

# One player-box season through the same staleness refetch as play-by-play.
load_player_box_season_cached <- function(season, cache_dir, current_season, fetch_fn,
                                          reference_date = NULL, tag = "BOX", today = Sys.Date(),
                                          fallback = NULL) {
  load_pbp_season_cached(season, cache_dir, current_season, fetch_fn, tag = tag,
                         label = "player box", prefix = "nba_player_box", today = today,
                         reference_date = reference_date, fallback = fallback)
}
