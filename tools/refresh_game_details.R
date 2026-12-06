# ==============================================================================
# tools/refresh_game_details.R - rebuild completed game detail JSONs in slots B/C
#
# Rebuilds web/public/data/games/<game_id>.json (box_score, efficiency_factors,
# context_splits, and game_flow) for newly finished games using ESPN's public
# game summary and build_game_details.R's own builders.
#
# Runtime constraint: base R + jsonlite ONLY (no dplyr, tidyr, lubridate, or
# cache/ reads), so it runs cleanly inside .github/workflows/refresh-results.yml.
#
# Never touches models, projections, ratings, rotation files, or existing
# data$explainability; preserves existing metadata and team display fields.
# When it creates a detail file for a game that only had
# explainability/<id>.json, it folds that attribution into data$explainability
# and removes the standalone file, as the morning build does (#147).
# ==============================================================================

suppressPackageStartupMessages({
  library(jsonlite)
})

`%||%` <- function(a, b) if (is.null(a)) b else a

.RGD_PROJECT_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  src_frame <- NULL
  for (fr in rev(sys.frames())) {
    for (var in c("ofile", "file")) {
      cand <- tryCatch(get(var, envir = fr, inherits = FALSE), error = function(e) NULL)
      if (is.character(cand) && length(cand) == 1L && nzchar(cand) &&
          grepl("refresh_game_details\\.R$", cand)) {
        src_frame <- cand
        break
      }
    }
    if (!is.null(src_frame)) break
  }
  src_file <- src_frame %||% if (length(f) == 1L && nzchar(f) && grepl("refresh_game_details\\.R$", f)) f else NULL
  if (!is.null(src_file)) {
    cand <- normalizePath(dirname(dirname(src_file)), winslash = "/", mustWork = FALSE)
    if (file.exists(file.path(cand, "build_game_details.R"))) return(cand)
  }
  d <- normalizePath(getwd(), winslash = "/", mustWork = FALSE)
  for (i in 1:6) {
    if (file.exists(file.path(d, "build_game_details.R"))) return(d)
    p <- dirname(d)
    if (identical(p, d)) break
    d <- p
  }
  stop("refresh_game_details.R: cannot locate project root (no build_game_details.R found).", call. = FALSE)
})

# Isolated environment holding build_game_details.R definitions (base R + jsonlite only).
.rgd_gbd_env <- local({
  env <- new.env(parent = globalenv())
  sys.source(file.path(.RGD_PROJECT_ROOT, "build_game_details.R"), envir = env)
  env
})

RGD_ESPN_SUMMARY_URL <- "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/summary?event=%s"
RGD_DEFAULT_MAX_GAMES <- 30L

#' Fetch and parse ESPN's public game summary JSON for one game_id.
#' Returns NULL (with a warning) on any network or JSON parse error.
rgd_espn_fetch_summary <- function(game_id) {
  tryCatch({
    con <- url(sprintf(RGD_ESPN_SUMMARY_URL, as.character(game_id)),
               open = "rb",
               headers = c("User-Agent" = "Mozilla/5.0"))
    on.exit(close(con), add = TRUE)
    txt <- paste(readLines(con, warn = FALSE), collapse = "")
    if (!nzchar(txt)) return(NULL)
    jsonlite::fromJSON(txt, simplifyVector = FALSE)
  }, error = function(e) {
    warning(sprintf("ESPN summary fetch failed for %s: %s",
                    as.character(game_id), conditionMessage(e)),
            call. = FALSE)
    NULL
  })
}

.rgd_split_made_att <- function(x) {
  if (is.null(x) || length(x) != 1L || is.na(x)) return(c(NA_integer_, NA_integer_))
  s <- trimws(as.character(x))
  if (!nzchar(s)) return(c(NA_integer_, NA_integer_))
  p <- strsplit(s, "-", fixed = TRUE)[[1L]]
  if (length(p) != 2L) return(c(NA_integer_, NA_integer_))
  v1 <- suppressWarnings(as.numeric(trimws(p[1L])))
  v2 <- suppressWarnings(as.numeric(trimws(p[2L])))
  c(
    if (is.finite(v1)) as.integer(round(v1)) else NA_integer_,
    if (is.finite(v2)) as.integer(round(v2)) else NA_integer_
  )
}

.rgd_parse_int <- function(x) {
  if (is.null(x) || length(x) != 1L || is.na(x)) return(NA_integer_)
  s <- trimws(as.character(x))
  if (!nzchar(s)) return(NA_integer_)
  v <- suppressWarnings(as.numeric(sub("^\\+", "", s)))
  if (!is.finite(v)) return(NA_integer_)
  as.integer(round(v))
}

.rgd_parse_minutes <- function(x) {
  if (is.null(x) || length(x) != 1L || is.na(x)) return(NA_real_)
  s <- trimws(as.character(x))
  if (!nzchar(s) || s %in% c("--", "DNP", "NA")) return(NA_real_)
  if (grepl(":", s, fixed = TRUE)) {
    p <- strsplit(s, ":", fixed = TRUE)[[1L]]
    if (length(p) == 2L) {
      mm <- suppressWarnings(as.numeric(p[1L]))
      ss <- suppressWarnings(as.numeric(p[2L]))
      if (is.finite(mm) && is.finite(ss)) return(round(mm + ss / 60, 2))
    }
    return(NA_real_)
  }
  v <- suppressWarnings(as.numeric(s))
  if (is.finite(v)) v else NA_real_
}

.rgd_parse_clock <- function(x) {
  if (is.null(x) || length(x) != 1L || is.na(x)) return(c(NA_real_, NA_real_))
  s <- trimws(as.character(x))
  if (!nzchar(s)) return(c(NA_real_, NA_real_))
  if (grepl(":", s, fixed = TRUE)) {
    p <- strsplit(s, ":", fixed = TRUE)[[1L]]
    if (length(p) == 2L) {
      mm <- suppressWarnings(as.numeric(p[1L]))
      ss <- suppressWarnings(as.numeric(p[2L]))
      if (is.finite(mm) && is.finite(ss)) return(c(mm, ss))
    }
    return(c(NA_real_, NA_real_))
  }
  ss <- suppressWarnings(as.numeric(s))
  if (is.finite(ss)) c(0, ss) else c(NA_real_, NA_real_)
}

.rgd_team_stats_map <- function(stats_list) {
  if (is.null(stats_list) || length(stats_list) == 0L) return(list())
  nms <- vapply(stats_list, function(it) as.character(it$name %||% ""), character(1))
  vals <- lapply(stats_list, function(it) it$displayValue %||% it$value %||% NA_character_)
  keep <- nzchar(nms)
  setNames(vals[keep], nms[keep])
}

.rgd_match_competitor <- function(competitors, team_id, team_abbr) {
  if (is.null(competitors) || length(competitors) == 0L) return(NULL)
  tid <- as.character(team_id %||% "")
  tab <- .rgd_gbd_env$canonical_nba_abbr(team_abbr %||% "")
  for (c in competitors) {
    cid <- as.character(c$id %||% c$team$id %||% "")
    if (nzchar(tid) && nzchar(cid) && identical(tid, cid)) return(c)
  }
  for (c in competitors) {
    cab <- .rgd_gbd_env$canonical_nba_abbr(c$team$abbreviation %||% "")
    if (nzchar(tab) && nzchar(cab) && identical(tab, cab)) return(c)
  }
  NULL
}

#' Transform an ESPN game summary JSON into build_game_detail_payload() inputs.
#'
#' @param summary Parsed ESPN summary list (simplifyVector = FALSE).
#' @param game_id ESPN game id.
#' @param game_date Optional YYYY-MM-DD override; falls back to header$competitions[[1]]$date.
#' @return list(team_box = <2-row data.frame>, player_box = <data.frame>, pbp = <data.frame or NULL>)
espn_summary_to_game_detail_inputs <- function(summary, game_id, game_date = NULL) {
  gid <- as.character(game_id)
  if (is.null(summary) || !is.list(summary)) {
    stop(sprintf("summary for %s is missing or not a list", gid), call. = FALSE)
  }

  box <- summary$boxscore
  if (is.null(box$teams) || length(box$teams) != 2L ||
      is.null(box$players) || length(box$players) != 2L) {
    stop(sprintf("summary for %s has no two-team box score", gid), call. = FALSE)
  }

  comps <- summary$header$competitions
  comp1 <- if (!is.null(comps) && length(comps) >= 1L) comps[[1L]] else NULL
  competitors <- if (!is.null(comp1)) comp1$competitors else NULL

  resolved_date <- if (!is.null(game_date) && !is.na(game_date) && nzchar(trimws(as.character(game_date)))) {
    substr(trimws(as.character(game_date)), 1, 10)
  } else if (!is.null(comp1$date) && nzchar(as.character(comp1$date))) {
    substr(as.character(comp1$date), 1, 10)
  } else {
    NA_character_
  }

  team_rows <- lapply(box$teams, function(bt) {
    tid <- as.character(bt$team$id %||% "")
    raw_abbr <- as.character(bt$team$abbreviation %||% "")
    cm <- .rgd_match_competitor(competitors, tid, raw_abbr)
    if (!nzchar(tid) && !is.null(cm)) tid <- as.character(cm$id %||% cm$team$id %||% "")
    if (!nzchar(raw_abbr) && !is.null(cm)) raw_abbr <- as.character(cm$team$abbreviation %||% "")

    ha <- tolower(trimws(as.character((cm$homeAway %||% bt$homeAway) %||% "")))
    if (!(ha %in% c("away", "home"))) {
      stop(sprintf("summary for %s missing home/away side for team %s", gid, raw_abbr), call. = FALSE)
    }

    score <- .rgd_parse_int(cm$score %||% bt$score %||% NA)
    if (is.na(score)) {
      stop(sprintf("summary for %s missing score for %s (%s)", gid, ha, raw_abbr), call. = FALSE)
    }

    winner_val <- if (!is.null(cm$winner)) as.logical(cm$winner)
      else if (!is.null(bt$winner)) as.logical(bt$winner)
      else NA

    short_disp <- as.character(
      bt$team$shortDisplayName %||% cm$team$shortDisplayName %||%
        bt$team$name %||% cm$team$name %||% raw_abbr
    )
    t_name <- as.character(
      bt$team$name %||% cm$team$name %||%
        bt$team$displayName %||% cm$team$displayName %||% short_disp
    )

    s <- .rgd_team_stats_map(bt$statistics)
    fg  <- .rgd_split_made_att(s[["fieldGoalsMade-fieldGoalsAttempted"]])
    fg3 <- .rgd_split_made_att(s[["threePointFieldGoalsMade-threePointFieldGoalsAttempted"]])
    ft  <- .rgd_split_made_att(s[["freeThrowsMade-freeThrowsAttempted"]])

    tov <- .rgd_parse_int(s[["turnovers"]])
    team_tov <- .rgd_parse_int(s[["teamTurnovers"]])
    total_tov <- .rgd_parse_int(s[["totalTurnovers"]])
    if (is.na(team_tov) && !is.na(total_tov) && !is.na(tov)) {
      team_tov <- as.integer(total_tov - tov)
    }
    if (is.na(total_tov) && !is.na(tov)) {
      total_tov <- as.integer(tov + if (is.na(team_tov)) 0L else team_tov)
    }

    oreb <- .rgd_parse_int(s[["offensiveRebounds"]])
    dreb <- .rgd_parse_int(s[["defensiveRebounds"]])
    treb <- .rgd_parse_int(s[["totalRebounds"]] %||% s[["rebounds"]])
    if (is.na(treb) && !is.na(oreb) && !is.na(dreb)) treb <- as.integer(oreb + dreb)

    data.frame(
      game_id                           = gid,
      game_date                         = resolved_date,
      team_id                           = tid,
      team_abbreviation                 = raw_abbr,
      team_name                         = t_name,
      team_short_display_name           = short_disp,
      team_home_away                    = ha,
      home_away                         = ha,
      team_score                        = score,
      team_winner                       = winner_val,
      field_goals_made                  = fg[1L],
      field_goals_attempted             = fg[2L],
      three_point_field_goals_made      = fg3[1L],
      three_point_field_goals_attempted = fg3[2L],
      free_throws_made                  = ft[1L],
      free_throws_attempted             = ft[2L],
      offensive_rebounds                = oreb,
      defensive_rebounds                = dreb,
      total_rebounds                    = treb,
      rebounds                          = treb,
      assists                           = .rgd_parse_int(s[["assists"]]),
      steals                            = .rgd_parse_int(s[["steals"]]),
      blocks                            = .rgd_parse_int(s[["blocks"]]),
      turnovers                         = tov,
      team_turnovers                    = team_tov,
      total_turnovers                   = total_tov,
      fouls                             = .rgd_parse_int(s[["fouls"]]),
      points_in_paint                   = .rgd_parse_int(s[["pointsInPaint"]]),
      fast_break_points                 = .rgd_parse_int(s[["fastBreakPoints"]]),
      turnover_points                   = .rgd_parse_int(s[["turnoverPoints"]]),
      largest_lead                      = .rgd_parse_int(s[["largestLead"]]),
      stringsAsFactors                  = FALSE
    )
  })

  team_box <- do.call(rbind, team_rows)
  if (!setequal(team_box$team_home_away, c("away", "home"))) {
    stop(sprintf("summary for %s does not have one away and one home team row", gid), call. = FALSE)
  }
  team_box <- team_box[match(c("away", "home"), team_box$team_home_away), , drop = FALSE]
  rownames(team_box) <- NULL
  if (anyNA(team_box$team_winner)) {
    team_box$team_winner[1L] <- team_box$team_score[1L] > team_box$team_score[2L]
    team_box$team_winner[2L] <- team_box$team_score[2L] > team_box$team_score[1L]
  }

  # Match player groups to team_box rows.
  canon <- .rgd_gbd_env$canonical_nba_abbr
  tb_canon <- canon(team_box$team_abbreviation)
  player_rows <- list()

  for (side in box$players) {
    stid <- as.character(side$team$id %||% "")
    sabbr <- as.character(side$team$abbreviation %||% "")
    idx <- match(stid, team_box$team_id)
    if (is.na(idx) && nzchar(sabbr)) idx <- match(canon(sabbr), tb_canon)
    if (is.na(idx)) {
      stop(sprintf("summary for %s player side (%s) does not match team_box", gid, sabbr), call. = FALSE)
    }

    ha <- team_box$team_home_away[idx]
    tid <- team_box$team_id[idx]
    tabbr <- team_box$team_abbreviation[idx]

    if (is.null(side$statistics) || length(side$statistics) == 0L) {
      stop(sprintf("summary for %s missing player statistics for %s", gid, tabbr), call. = FALSE)
    }
    st <- side$statistics[[1L]]
    keys <- as.character(unlist(st$keys))
    athletes <- st$athletes %||% list()

    for (a in athletes) {
      ath <- a$athlete %||% list()
      dnp <- isTRUE(a$didNotPlay)
      active_flag <- if (!is.null(a$active)) isTRUE(a$active) else !dnp
      ejected_flag <- isTRUE(a$ejected)
      starter_flag <- isTRUE(a$starter)
      reason_val <- if (!is.null(a$reason) && nzchar(as.character(a$reason))) as.character(a$reason) else NA_character_

      stats_raw <- a$stats %||% list()
      if (length(stats_raw) > 0L && length(stats_raw) == length(keys)) {
        v <- setNames(
          lapply(stats_raw, function(x) if (is.null(x)) NA_character_ else as.character(x)),
          keys
        )
        fg  <- .rgd_split_made_att(v[["fieldGoalsMade-fieldGoalsAttempted"]])
        fg3 <- .rgd_split_made_att(v[["threePointFieldGoalsMade-threePointFieldGoalsAttempted"]])
        ft  <- .rgd_split_made_att(v[["freeThrowsMade-freeThrowsAttempted"]])
        mins <- .rgd_parse_minutes(v[["minutes"]])
        pts  <- .rgd_parse_int(v[["points"]])
        oreb <- .rgd_parse_int(v[["offensiveRebounds"]])
        dreb <- .rgd_parse_int(v[["defensiveRebounds"]])
        reb  <- .rgd_parse_int(v[["rebounds"]])
        ast  <- .rgd_parse_int(v[["assists"]])
        stl  <- .rgd_parse_int(v[["steals"]])
        blk  <- .rgd_parse_int(v[["blocks"]])
        tov  <- .rgd_parse_int(v[["turnovers"]])
        pf   <- .rgd_parse_int(v[["fouls"]])
        pm   <- if (!is.null(v[["plusMinus"]]) && !is.na(v[["plusMinus"]])) as.character(v[["plusMinus"]]) else NA_character_
      } else {
        fg  <- c(NA_integer_, NA_integer_)
        fg3 <- c(NA_integer_, NA_integer_)
        ft  <- c(NA_integer_, NA_integer_)
        mins <- NA_real_
        pts  <- NA_integer_
        oreb <- NA_integer_
        dreb <- NA_integer_
        reb  <- NA_integer_
        ast  <- NA_integer_
        stl  <- NA_integer_
        blk  <- NA_integer_
        tov  <- NA_integer_
        pf   <- NA_integer_
        pm   <- NA_character_
      }

      player_rows[[length(player_rows) + 1L]] <- data.frame(
        game_id                           = gid,
        game_date                         = resolved_date,
        athlete_id                        = as.character(ath$id %||% ""),
        athlete_display_name              = as.character(ath$displayName %||% ""),
        athlete_short_name                = if (!is.null(ath$shortName) && nzchar(as.character(ath$shortName))) as.character(ath$shortName) else NA_character_,
        athlete_jersey                    = if (!is.null(ath$jersey) && nzchar(as.character(ath$jersey))) as.character(ath$jersey) else NA_character_,
        athlete_position_abbreviation     = if (!is.null(ath$position$abbreviation) && nzchar(as.character(ath$position$abbreviation))) as.character(ath$position$abbreviation) else NA_character_,
        team_id                           = tid,
        team_abbreviation                 = tabbr,
        home_away                         = ha,
        starter                           = starter_flag,
        did_not_play                      = dnp,
        active                            = active_flag,
        ejected                           = ejected_flag,
        reason                            = reason_val,
        minutes                           = mins,
        points                            = pts,
        field_goals_made                  = fg[1L],
        field_goals_attempted             = fg[2L],
        three_point_field_goals_made      = fg3[1L],
        three_point_field_goals_attempted = fg3[2L],
        free_throws_made                  = ft[1L],
        free_throws_attempted             = ft[2L],
        offensive_rebounds                = oreb,
        defensive_rebounds                = dreb,
        rebounds                          = reb,
        assists                           = ast,
        steals                            = stl,
        blocks                            = blk,
        turnovers                         = tov,
        fouls                             = pf,
        plus_minus                        = pm,
        stringsAsFactors                  = FALSE
      )
    }
  }

  if (length(player_rows) == 0L) {
    stop(sprintf("summary for %s contains no player box rows", gid), call. = FALSE)
  }
  player_box <- do.call(rbind, player_rows)
  rownames(player_box) <- NULL

  # Parse plays[] into build_game_flow() input data.frame, or NULL if absent.
  plays <- summary$plays
  pbp <- if (is.null(plays) || length(plays) == 0L) {
    NULL
  } else {
    n_plays <- length(plays)
    seq_vec  <- numeric(n_plays)
    per_vec  <- integer(n_plays)
    cmin_vec <- numeric(n_plays)
    csec_vec <- numeric(n_plays)
    hs_vec   <- integer(n_plays)
    as_vec   <- integer(n_plays)

    for (i in seq_len(n_plays)) {
      p <- plays[[i]]
      s_num <- suppressWarnings(as.numeric(p$sequenceNumber %||% p$id %||% i))
      seq_vec[i] <- if (is.finite(s_num)) s_num else as.numeric(i)
      per_vec[i] <- .rgd_parse_int(p$period$number %||% p$periodNumber %||% NA)
      clk <- .rgd_parse_clock(p$clock$displayValue %||% p$clock %||% NA)
      cmin_vec[i] <- clk[1L]
      csec_vec[i] <- clk[2L]
      hs_vec[i] <- .rgd_parse_int(p$homeScore %||% NA)
      as_vec[i] <- .rgd_parse_int(p$awayScore %||% NA)
    }

    data.frame(
      game_id         = rep(gid, n_plays),
      sequence_number = seq_vec,
      period_number   = per_vec,
      clock_minutes   = cmin_vec,
      clock_seconds   = csec_vec,
      home_score      = hs_vec,
      away_score      = as_vec,
      stringsAsFactors = FALSE
    )
  }

  list(
    team_box   = team_box,
    player_box = player_box,
    pbp        = pbp
  )
}

#' Refresh existing game detail JSON files that lack completed box scores.
#'
#' Inspects completed games in `matchups` whose `<games_dir>/<game_id>.json`
#' already exists and currently has `!isTRUE(existing$data$is_completed)`,
#' `!isTRUE(existing$data$has_box_score)`, or `is.null(existing$data$box_score)`.
#' Each game is handled inside its own tryCatch so failures leave existing files
#' byte-for-byte unchanged and never halt other games or callers.
#'
#' @param matchups Data frame of matchup rows (`game_id`, `is_completed`, ...).
#' @param games_dir Directory containing `<game_id>.json` files.
#' @param fetch_summary function(game_id) -> parsed ESPN summary or NULL.
#' @param max_games Safe batch cap per run (matches PL_REFRESH_MAX_GAMES = 30L).
#' @param now Timestamp used for `generated_at`.
#' @param log_fn Logging callback.
#' @param create_missing When TRUE, also create `games/<id>.json` for completed
#'   matchup rows that do not yet have a detail file (NBA_analytics#372).
#' @param source Optional provenance tag written to top-level `source` on
#'   nightly-built files (e.g. `"nightly_preliminary"`). Omitted when NULL.
#' @param game_ids Optional character vector restricting the refresh to those
#'   specific `game_id`s.
#' @param season Optional integer season override when creating missing files.
#' @param season_label Optional character season_label override when creating
#'   missing files.
#' @return list(status, n_targets, n_updated, n_failed, updated_ids, failed_ids, files,
#'   explainability_removed_ids)
refresh_game_details <- function(matchups,
                                 games_dir = if (exists("WEB_GAMES_DIR", inherits = TRUE)) get("WEB_GAMES_DIR", inherits = TRUE) else file.path(WEB_DATA_DIR, "games"),
                                 fetch_summary = rgd_espn_fetch_summary,
                                 max_games = RGD_DEFAULT_MAX_GAMES,
                                 now = Sys.time(),
                                 log_fn = message,
                                 create_missing = FALSE,
                                 source = NULL,
                                 game_ids = NULL,
                                 season = NULL,
                                 season_label = NULL) {
  empty_res <- function(status) {
    list(
      status      = status,
      n_targets   = 0L,
      n_updated   = 0L,
      n_failed    = 0L,
      updated_ids = character(0),
      failed_ids  = character(0),
      files       = character(0)
    )
  }

  if (is.null(games_dir) || !dir.exists(games_dir)) return(empty_res("no_dir"))
  if (is.null(matchups) || !is.data.frame(matchups) || nrow(matchups) == 0L) {
    return(empty_res("up_to_date"))
  }

  done <- !is.na(matchups$is_completed) & as.logical(matchups$is_completed)
  if (!any(done)) return(empty_res("up_to_date"))

  cand <- matchups[done, , drop = FALSE]
  cand$game_id <- as.character(cand$game_id)
  cand <- cand[!is.na(cand$game_id) & nzchar(cand$game_id), , drop = FALSE]
  if (!is.null(game_ids)) {
    wanted <- unique(as.character(game_ids))
    cand <- cand[cand$game_id %in% wanted, , drop = FALSE]
  }
  if (nrow(cand) == 0L) return(empty_res("up_to_date"))

  cand_dates <- if ("game_date" %in% names(cand)) substr(as.character(cand$game_date), 1, 10) else rep("", nrow(cand))
  ord <- order(cand_dates, cand$game_id)
  cand <- cand[ord, , drop = FALSE]
  cand <- cand[!duplicated(cand$game_id), , drop = FALSE]

  targets <- list()
  n_parse_err <- 0L
  failed_ids <- character(0)

  for (i in seq_len(nrow(cand))) {
    gid <- cand$game_id[i]
    path <- file.path(games_dir, sprintf("%s.json", gid))
    file_present <- file.exists(path)
    if (!file_present && !isTRUE(create_missing)) next

    existing <- NULL
    if (file_present) {
      existing <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) e)
      if (inherits(existing, "error")) {
        log_fn(sprintf("refresh_game_details %s: unreadable existing JSON (%s); leaving unchanged",
                       gid, conditionMessage(existing)))
        n_parse_err <- n_parse_err + 1L
        failed_ids <- c(failed_ids, gid)
        next
      }

      ed <- existing$data
      # Two-writer rule (#372): never overwrite a morning-finalized file (no `source`
      # field) for a completed game, and skip already-populated nightly files so
      # reruns and backfills are idempotent.
      has_full_box <- !is.null(ed) &&
        isTRUE(ed$is_completed) &&
        isTRUE(ed$has_box_score) &&
        !is.null(ed$box_score)
      if (has_full_box) next
    }

    row_date <- if ("game_date" %in% names(cand)) substr(as.character(cand$game_date[i]), 1, 10) else NA_character_
    row_slate <- if ("slate" %in% names(cand)) cand$slate[i] else NULL
    row_slabel <- if ("slate_label" %in% names(cand)) cand$slate_label[i] else NULL
    row_away_meta <- if ("away_team" %in% names(cand)) {
      list(
        teamAbbr = as.character(cand$away_team[i]),
        teamName = if ("away_team_name" %in% names(cand)) as.character(cand$away_team_name[i]) else NULL
      )
    } else NULL
    row_home_meta <- if ("home_team" %in% names(cand)) {
      list(
        teamAbbr = as.character(cand$home_team[i]),
        teamName = if ("home_team_name" %in% names(cand)) as.character(cand$home_team_name[i]) else NULL
      )
    } else NULL

    targets[[length(targets) + 1L]] <- list(
      gid           = gid,
      path          = path,
      existing      = existing,
      row_date      = row_date,
      row_slate     = row_slate,
      row_slabel    = row_slabel,
      row_away_meta = row_away_meta,
      row_home_meta = row_home_meta
    )
  }

  if (length(targets) == 0L) {
    if (n_parse_err > 0L) {
      return(list(
        status      = "failed",
        n_targets   = 0L,
        n_updated   = 0L,
        n_failed    = n_parse_err,
        updated_ids = character(0),
        failed_ids  = failed_ids,
        files       = character(0)
      ))
    }
    return(empty_res("up_to_date"))
  }

  if (!is.null(max_games) && is.finite(max_games) && length(targets) > as.integer(max_games)) {
    log_fn(sprintf("refresh_game_details: capping batch from %d to %d game(s)",
                   length(targets), as.integer(max_games)))
    targets <- utils::head(targets, as.integer(max_games))
  }

  n_updated <- 0L
  n_failed <- n_parse_err
  updated_ids <- character(0)
  explainability_removed_ids <- character(0)
  files <- character(0)
  gen_at <- format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

  for (t in targets) {
    gid <- t$gid
    path <- t$path
    ex <- t$existing
    ed <- ex$data %||% list()

    ok <- tryCatch({
      summary <- fetch_summary(gid)
      if (is.null(summary)) {
        stop("ESPN summary fetch returned NULL", call. = FALSE)
      }

      # Attribution lives in exactly one file (#147). A game that only had
      # explainability/<id>.json gets it folded into data.explainability here;
      # the standalone file is removed after a successful write below.
      expl_path <- file.path(dirname(games_dir), "explainability", sprintf("%s.json", gid))
      folded_expl <- NULL
      if (is.null(ed$explainability) && file.exists(expl_path)) {
        ef <- tryCatch(jsonlite::fromJSON(expl_path, simplifyVector = FALSE), error = function(e) NULL)
        if (is.list(ef) && !is.null(ef$data)) folded_expl <- ef$data
      }
      detail_expl <- ed$explainability %||% folded_expl

      ex_date <- ed$game_date %||% t$row_date
      inputs <- espn_summary_to_game_detail_inputs(summary, gid, game_date = ex_date)

      ex_season <- ex$season %||% season %||%
        if (exists("MATCHUPS_HOOPR_SEASON", inherits = TRUE)) as.integer(get("MATCHUPS_HOOPR_SEASON", inherits = TRUE)) else 2027L
      ex_season_label <- ex$season_label %||% season_label %||%
        sprintf("%d-%d", as.integer(ex_season) - 1L, as.integer(ex_season))
      ex_slate <- ed$slate %||% t$row_slate %||% 1L
      ex_slate_label <- ed$slate_label %||% t$row_slabel
      away_meta <- ed$away_team %||% t$row_away_meta
      home_meta <- ed$home_team %||% t$row_home_meta

      payload <- .rgd_gbd_env$build_game_detail_payload(
        game_id         = gid,
        team_box_game   = inputs$team_box,
        player_box_game = inputs$player_box,
        slate           = as.integer(ex_slate),
        slate_label     = ex_slate_label,
        game_date       = ex_date,
        is_completed    = TRUE,
        season          = as.integer(ex_season),
        season_label    = as.character(ex_season_label),
        away_team_meta  = away_meta,
        home_team_meta  = home_meta,
        generated_at    = gen_at,
        schema_ver      = ex$schema_version %||% .rgd_gbd_env$GAME_DETAIL_SCHEMA_VERSION,
        explainability  = detail_expl,
        log_fn          = log_fn,
        pbp_game        = inputs$pbp
      )

      # Strictly preserve existing identity, explainability, and schedule metadata.
      if (!is.null(away_meta$teamAbbr) && nzchar(as.character(away_meta$teamAbbr))) {
        payload$data$away_team$teamAbbr <- as.character(away_meta$teamAbbr)
      }
      if (!is.null(away_meta$teamName) && nzchar(as.character(away_meta$teamName))) {
        payload$data$away_team$teamName <- as.character(away_meta$teamName)
      }
      if (!is.null(home_meta$teamAbbr) && nzchar(as.character(home_meta$teamAbbr))) {
        payload$data$home_team$teamAbbr <- as.character(home_meta$teamAbbr)
      }
      if (!is.null(home_meta$teamName) && nzchar(as.character(home_meta$teamName))) {
        payload$data$home_team$teamName <- as.character(home_meta$teamName)
      }
      if (!is.null(ed$game_date)) payload$data$game_date <- as.character(ed$game_date)
      if (!is.null(ed$slate)) payload$data$slate <- as.integer(ed$slate)
      if (!is.null(ed$slate_label)) payload$data$slate_label <- as.character(ed$slate_label)
      if (!is.null(ex$season)) payload$season <- as.integer(ex$season)
      if (!is.null(ex$season_label)) payload$season_label <- as.character(ex$season_label)
      payload$data$explainability <- detail_expl

      if (!is.null(source) && is.character(source) && length(source) == 1L && nzchar(source) &&
          is.null(ed$explainability)) {
        payload$source <- source
      }

      if (!isTRUE(payload$data$has_box_score) ||
          is.null(payload$data$box_score) ||
          is.null(payload$data$efficiency_factors)) {
        stop("rebuilt payload missing box_score or efficiency_factors", call. = FALSE)
      }

      wrote <- .rgd_gbd_env$write_game_json_if_changed(payload, path)
      removed_expl <- FALSE
      if (!is.null(payload$data$explainability) && file.exists(expl_path)) {
        removed_expl <- isTRUE(file.remove(expl_path))
      }
      list(ok = TRUE, wrote = isTRUE(wrote), removed_expl = removed_expl)
    }, error = function(e) {
      log_fn(sprintf("refresh_game_details %s: failed (%s); existing file left unchanged",
                     gid, conditionMessage(e)))
      list(ok = FALSE, wrote = FALSE, removed_expl = FALSE)
    })

    if (isTRUE(ok$ok)) {
      if (isTRUE(ok$removed_expl)) {
        explainability_removed_ids <- c(explainability_removed_ids, gid)
        files <- c(files, file.path(dirname(games_dir), "explainability", sprintf("%s.json", gid)))
      }
      if (isTRUE(ok$wrote)) {
        n_updated <- n_updated + 1L
        updated_ids <- c(updated_ids, gid)
        files <- c(files, path)
      }
    } else {
      n_failed <- n_failed + 1L
      failed_ids <- c(failed_ids, gid)
    }
  }

  status <- if (n_updated > 0L && n_failed == 0L) {
    "updated"
  } else if (n_updated > 0L && n_failed > 0L) {
    "partial"
  } else if (n_failed > 0L) {
    "failed"
  } else {
    "up_to_date"
  }

  list(
    status      = status,
    n_targets   = length(targets),
    n_updated   = n_updated,
    n_failed    = n_failed,
    updated_ids = updated_ids,
    failed_ids  = failed_ids,
    files       = files,
    explainability_removed_ids = explainability_removed_ids
  )
}
