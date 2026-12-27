# tools/shadow_daily_forecast.R - daily shadow run of game-day logging (#515)
#
# Prices today's not-yet-started games exactly as the game-day logger would
# (tools/daily_forecast_logger.R), beside the weekly-logged forecast for the same
# game, and records it under NBA_SHADOW_DIR. It never writes to cache/, the
# prediction log, the forecast ledger or web/public/data.
#
# Run it after the day's 09:00 model run. The first run on a game day writes
# that day's record; later runs that day only grade finished games.
#
# Environment:
#   NBA_SHADOW_DIR        required; a folder outside every git checkout
#   NBA_SHADOW_CACHE_DIR  optional; the cache/ to read (read-only), e.g. the
#                         primary checkout's. Default: this checkout's cache/.
#   NBA_SHADOW_IN_SEASON_RATINGS  optional; "1" adds a second forecast per game
#                         with this season's games in the player ratings (#637).
# Usage:
#   Rscript tools/shadow_daily_forecast.R
#   Rscript tools/shadow_daily_forecast.R --now 2026-12-13T14:00:00Z   # replay/test

suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })

.sh_root <- function() {
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f) == 1L && nzchar(f)) return(normalizePath(file.path(dirname(f), ".."), winslash = "/"))
  normalizePath(getwd(), winslash = "/")
}

.sh_load_bu <- function(root, cache) {
  wd <- getwd()
  old_skip <- Sys.getenv("NBA_SKIP_STAGE_AUTORUN", unset = NA_character_)
  on.exit({
    setwd(wd)
    if (is.na(old_skip)) Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN")
    else Sys.setenv(NBA_SKIP_STAGE_AUTORUN = old_skip)
  }, add = TRUE)
  Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
  setwd(root)
  bu <- new.env(parent = globalenv())
  source(file.path(root, "roster_bottom_up_engine.R"), local = bu)
  bu$CACHE_DIR <- cache
  bu$CACHE_PLAYER_BOX <- file.path(cache, "player_box_scores_cache.rds")
  bu$CACHE_INJURY_DATA <- file.path(cache, "injury_data_cache.rds")
  bu
}

# The published ratings with this season's games added to the player ratings (#637).
# Returns list(ok, reason, ratings); ok = FALSE leaves that arm blank for the day.
.sh_ratings_arm <- function(bu, lib, ratings, day, weights, asked) {
  no <- function(reason) list(ok = FALSE, reason = reason, ratings = NULL)
  if (!isTRUE(asked)) return(no("not switched on"))
  if (isTRUE(bu$nba_in_season_ratings_active(day))) return(no("the change is already live"))
  tryCatch({
    rosters <- readRDS(file.path(bu$CACHE_DIR, "active_rosters_cache.rds"))
    teams <- sort(unique(rosters$team_name))
    team_ratings <- function(in_season) {
      p <- bu$get_player_bpm_ratings(in_season = in_season, as_of = day)
      v <- vapply(teams, function(t) bu$compute_team_live_rating(t, rosters, p)$net_rating, numeric(1))
      setNames(round(v - mean(v), 2), teams)
    }
    lib$shadow_reblend_ratings(ratings, team_ratings(FALSE), team_ratings(TRUE), weights)
  }, error = function(e) no(conditionMessage(e)))
}

shadow_run <- function(root, now = Sys.time(), dir = Sys.getenv("NBA_SHADOW_DIR", unset = ""),
                       cache = Sys.getenv("NBA_SHADOW_CACHE_DIR", unset = ""),
                       spine = NULL, ratings = NULL, ratings_mtime = NULL, log_df = NULL,
                       injury_df = NULL, injury_mtime = NULL,
                       active_rosters = NULL, player_ratings = NULL) {
  lib <- new.env(parent = globalenv())
  sys.source(file.path(root, "tools", "shadow_forecast_lib.R"), envir = lib)
  dfl <- new.env(parent = globalenv())
  sys.source(file.path(root, "tools", "daily_forecast_logger.R"), envir = dfl)
  dir <- lib$shadow_dir(dir)
  tz <- "America/New_York"
  day <- dfl$dfl_today(now, tz)
  rec_path <- file.path(dir, "records", sprintf("%s.json", format(day)))

  if (!nzchar(cache)) cache <- file.path(root, "cache")
  proj <- dfl$dfl_load_projector(root)
  proj$CACHE_DIR <- cache
  proj$CACHE_MATCHUPS_SCHEDULE <- function(season) file.path(cache, sprintf("matchups_schedule_%d.rds", season))
  if (is.null(spine)) spine <- proj$.pwp_spine()
  if (is.null(ratings)) {
    ratings <- proj$.pwp_ratings()
    ratings_mtime <- file.info(file.path(cache, "ensemble_team_ratings.rds"))$mtime
  }
  if (is.null(log_df)) {
    lp <- file.path(cache, "prediction_accuracy_log.rds")
    log_df <- if (file.exists(lp)) as.data.frame(readRDS(lp)) else NULL
  }

  games <- lib$grade_shadow_games(lib$read_shadow_games(dir), spine)

  if (file.exists(rec_path)) {
    lib$write_shadow_games(games, dir)
    cat(sprintf("[SHADOW] %s already recorded; graded finished games only.\n", format(day)))
    return(invisible(list(new = FALSE, dir = dir, day = day)))
  }

  # existing_log = NULL: the shadow prices every game today, including the
  # ones the weekly cadence already logged, because those are the comparison.
  out <- dfl$dfl_build_game_day(now, spine, ratings, ratings_mtime, existing_log = NULL, proj,
                                tz = tz, cutoff_mins = 15)
  # Stale ratings mean the 09:00 model run has not (yet) finished. Write no
  # record, so a later run that day with fresh ratings records the day, and
  # the report counts the day as missed if none ever does.
  if (!isTRUE(out$ratings_ok) && nrow(out$report) > 0L) {
    lib$write_shadow_games(games, dir)
    stop(sprintf("ratings are stale (%s); no record written for %s. Re-run after the model run.",
                 out$ratings_reason, format(day)), call. = FALSE)
  }
  rep <- out$report
  start <- as.POSIXct(sub("Z$", "", sub("T", " ", rep$game_start)), tz = "UTC")
  keys <- if (nrow(rep)) paste(format(day), rep$home_team, rep$away_team) else character(0)
  wk <- lib$weekly_forecast_for(log_df, rep$game_id, keys, start)
  sp <- if (!is.null(out$rows)) out$rows$predicted_home_win_prob[match(rep$game_id, out$rows$game_id)] else
    rep(NA_real_, nrow(rep))
  pred_margin <- if (!is.null(out$rows) && "predicted_margin" %in% names(out$rows)) {
    out$rows$predicted_margin[match(rep$game_id, out$rows$game_id)]
  } else {
    rep(NA_real_, nrow(rep))
  }
  sig_game <- if (!is.null(out$rows) && "sigma_game" %in% names(out$rows)) {
    out$rows$sigma_game[match(rep$game_id, out$rows$game_id)]
  } else {
    rep(NA_real_, nrow(rep))
  }

  # Read-only morning injury cache check (fails open to NA for injury arms only).
  inj_path <- file.path(cache, "injury_data_cache.rds")
  if (is.null(injury_mtime) && is.null(injury_df) && file.exists(inj_path)) {
    injury_mtime <- file.info(inj_path)$mtime
  }
  inj_fresh <- lib$shadow_injury_fresh(injury_mtime, now, tz = tz)
  sp_inj_offset <- rep(NA_real_, nrow(rep))
  sp_inj_bu <- rep(NA_real_, nrow(rep))

  if (isTRUE(inj_fresh$ok) && nrow(rep) > 0L && any(rep$decision == "log")) {
    if (is.null(injury_df)) {
      injury_df <- tryCatch(readRDS(inj_path), error = function(e) NULL)
    }
    if (is.null(injury_df)) {
      inj_fresh <- list(ok = FALSE, reason = "injury cache unreadable")
    } else {
      bu <- tryCatch(.sh_load_bu(root, cache), error = function(e) NULL)
      if (is.null(player_ratings) && !is.null(bu)) {
        player_ratings <- tryCatch(bu$get_player_bpm_ratings(), error = function(e) NULL)
      }
      if (is.null(active_rosters)) {
        rp_path <- file.path(cache, "active_rosters_cache.rds")
        if (file.exists(rp_path)) {
          active_rosters <- tryCatch(readRDS(rp_path), error = function(e) NULL)
        }
      }
      sp_inj_offset <- lib$shadow_injury_offset_probs(
        rep$home_team, rep$away_team, sp, injury_df, player_ratings
      )
      if (!is.null(bu)) {
        sp_inj_bu <- lib$shadow_injury_bu_probs(
          rep$home_team, rep$away_team, sp, pred_margin, sig_game,
          injury_df, active_rosters, player_ratings, bu$compute_team_live_rating
        )
      }
    }
  }

  asked <- identical(Sys.getenv("NBA_SHADOW_IN_SEASON_RATINGS"), "1")
  arm <- list(ok = FALSE, reason = if (asked) "no game to price" else "not switched on")
  sp_ratings <- rep(NA_real_, nrow(rep))
  if (asked && any(rep$decision == "log")) {
    arm <- tryCatch({
      a <- .sh_ratings_arm(.sh_load_bu(root, cache), lib, ratings, day, proj$PWP_WEIGHTS, asked)
      if (isTRUE(a$ok)) {
        rows <- dfl$dfl_build_game_day(now, spine, a$ratings, ratings_mtime, existing_log = NULL, proj,
                                       tz = tz, cutoff_mins = 15)$rows
        sp_ratings <- rows$predicted_home_win_prob[match(rep$game_id, rows$game_id)]
      }
      a
    }, error = function(e) list(ok = FALSE, reason = conditionMessage(e)))
  }

  new <- data.frame(
    game_id = rep$game_id, game_day = rep(format(day), nrow(rep)), game_start = rep$game_start,
    home_team = rep$home_team, away_team = rep$away_team, decision = rep$decision,
    shadow_logged_at = ifelse(rep$decision == "log", lib$.iso(now), NA_character_),
    shadow_prob = sp,
    shadow_inj_offset_prob = sp_inj_offset,
    shadow_inj_bu_prob = sp_inj_bu,
    shadow_ratings_prob = sp_ratings,
    weekly_logged_at = wk$weekly_logged_at, weekly_prob = wk$weekly_prob,
    diff = round(sp - wk$weekly_prob, 4), home_won = rep(NA_character_, nrow(rep)), stringsAsFactors = FALSE)
  new <- lib$grade_shadow_games(new, spine)
  new <- new[!new$game_id %in% games$game_id, , drop = FALSE]
  games <- rbind(games, as.data.frame(lapply(new, as.character), stringsAsFactors = FALSE))
  lib$write_shadow_games(games, dir)

  inj_written <- if (is.null(injury_mtime) || length(injury_mtime) != 1L || is.na(injury_mtime)) {
    NA_character_
  } else {
    lib$.iso(as.POSIXct(injury_mtime))
  }
  record <- list(
    game_day = format(day), run_time = lib$.iso(now),
    ratings_ok = out$ratings_ok, ratings_reason = out$ratings_reason,
    ratings_written = lib$.iso(as.POSIXct(ratings_mtime)),
    injury_ok = isTRUE(inj_fresh$ok), injury_reason = inj_fresh$reason,
    injury_written = inj_written,
    ratings_arm_ok = isTRUE(arm$ok), ratings_arm_reason = arm$reason,
    n_games = nrow(rep), n_priced = sum(rep$decision == "log"),
    n_refused = sum(rep$decision != "log"),
    games = new[, c("game_id", "game_start", "away_team", "home_team", "decision",
                    "shadow_prob", "shadow_inj_offset_prob", "shadow_inj_bu_prob",
                    "shadow_ratings_prob", "weekly_prob", "weekly_logged_at", "diff")])
  writeLines(toJSON(record, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), rec_path)
  cat(sprintf("[SHADOW] %s: %d game(s), %d priced, %d refused (injuries: %s). Record: %s\n",
              format(day), record$n_games, record$n_priced, record$n_refused,
              if (record$injury_ok) "fresh" else record$injury_reason, rec_path))
  invisible(list(new = TRUE, dir = dir, day = day, record = record))
}

if (sys.nframe() == 0L) {
  a <- commandArgs(trailingOnly = TRUE)
  i <- which(a == "--now")
  now <- if (length(i)) as.POSIXct(sub("Z$", "", sub("T", " ", a[i + 1])), tz = "UTC") else Sys.time()
  res <- tryCatch(shadow_run(.sh_root(), now = now), error = function(e) {
    cat(sprintf("[SHADOW] ERROR: %s\n", conditionMessage(e)))
    NULL
  })
  if (is.null(res)) quit(status = 1L)
}
