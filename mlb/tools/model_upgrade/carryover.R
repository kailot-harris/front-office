# ==============================================================================
# tools/model_upgrade/carryover.R -- SB-8b (MLB-Analytics#219) helpers
#
# Opt-in research code. Loads the production Elo engine's function definitions
# (mlb_elo_engine.R, unmodified on disk) and builds a variant whose only change
# is the season-start team rating:
#
#   start_rating(team) = 1500 + kept * (last season's final rating - league mean)
#
# kept = 0 is today's production behaviour (every team restarts at 1500) and is
# checked to reproduce the engine exactly. Nothing here is called by the
# production pipeline.
#
# Requires config.R to be sourced first (the engine reads MLB_ELO_* constants).
# ==============================================================================
suppressPackageStartupMessages({ library(dplyr); library(tibble) })

`%||%` <- function(a, b) if (is.null(a)) b else a
if (!exists("log_info")) log_info <- function(...) invisible(NULL)
if (!exists("log_warn")) log_warn <- function(...) invisible(NULL)

#' Load the engine's function definitions (no top-level code, no logging/IO).
co_load_engine <- function(engine_file = "mlb_elo_engine.R", env = globalenv()) {
  keep <- c("get_elo_params", "calc_pitcher_game_score", "prior_season_pitcher_lines",
            "seed_pitcher_rgs", "completed_regular_season_games", "simulate_elo_walkforward")
  for (e in parse(engine_file)) {
    if (is.call(e) && identical(e[[1]], as.name("<-")) && as.character(e[[2]]) %in% keep) eval(e, env)
  }
  # No prior-season FanGraphs file is cached for the research seasons, so every
  # season starts pitchers at the default rGS (the engine's own fallback).
  assign("seed_pitcher_rgs", function(season = 2024, default_rgs = 50) numeric(), envir = env)
  invisible(TRUE)
}

#' The production walk-forward with one inserted statement: if
#' params$initial_team_elo (named by team id) is given, those teams start there.
#' With params$initial_team_elo NULL it is the production function verbatim.
co_make_carry_engine <- function(base = simulate_elo_walkforward) {
  b <- as.list(body(base))
  at <- which(vapply(b, function(e) startsWith(paste(deparse(e), collapse = ""), "team_elo <- setNames"), logical(1)))
  if (length(at) != 1L) stop("could not find the team_elo initialisation in simulate_elo_walkforward()")
  ins <- quote(if (!is.null(params$initial_team_elo)) {
    .co_m <- params$initial_team_elo[names(team_elo)]
    team_elo[!is.na(.co_m)] <- .co_m[!is.na(.co_m)]
  })
  f <- base
  body(f) <- as.call(append(b, list(ins), after = at))
  f
}

#' Season-start ratings from last season's final ratings.
#' @param final named numeric vector (team id -> final Elo), or NULL.
co_start_ratings <- function(final, kept, mean_elo = 1500) {
  if (is.null(final) || kept == 0) return(NULL)
  mean_elo + kept * (final - mean(final))
}

#' Run the (carry-over) engine on one season's cached inputs.
#' Returns list(games = per-game pre-game probability, final = final ratings).
co_run_season <- function(d, init = NULL, engine = co_make_carry_engine()) {
  s <- d$schedule
  s <- s[s$game_type == "R", , drop = FALSE]
  fin <- s$status %in% c("Final", "Completed Early", "Game Over")
  sched <- data.frame(game_pk = s$game_pk, game_type = s$game_type, game_date = s$game_start,
                      season = as.character(d$season), home_team_id = s$home_team_id,
                      away_team_id = s$away_team_id, home_team_name = s$home_team_name,
                      away_team_name = s$away_team_name,
                      home_score = ifelse(fin, s$home_score, NA), away_score = ifelse(fin, s$away_score, NA),
                      stringsAsFactors = FALSE)
  st <- d$pitching[d$pitching$appearance == 1L, , drop = FALSE]
  starters <- data.frame(game_pk = st$game_pk, side = st$side, pitcher_id = as.character(st$pitcher_id),
                         k = st$k, outs = st$outs, bb = st$bb, h = st$h, r = st$r, hr = st$hr,
                         ip = st$outs / 3)
  params <- get_elo_params()
  params$initial_team_elo <- init
  res <- engine(sched, starters, NULL, params)
  h <- res$history
  h <- h[!duplicated(h$game_pk), , drop = FALSE]   # suspended/resumed: keep the pre-game row
  list(games = data.frame(game_pk = h$game_pk, p = h$home_win_prob),
       final = setNames(res$ratings$elo_rating, as.character(res$ratings$team_id)))
}

#' Chain seasons: each season starts from the previous season's final ratings.
#' The first season in `seasons` starts every team at 1500 (burn-in only).
co_run_chain <- function(data_by_season, seasons, kept, engine = co_make_carry_engine()) {
  out <- list(); prev <- NULL
  for (s in seasons) {
    r <- co_run_season(data_by_season[[as.character(s)]], co_start_ratings(prev, kept), engine)
    out[[as.character(s)]] <- r
    prev <- r$final
  }
  out
}

#' Postseason forecast exactly as the ledger makes it (projection_source
#' "current_elo"): end-of-regular-season ratings, home edge, no update.
co_postseason_prob <- function(home_elo, away_elo, hfa = MLB_ELO_HOME_FIELD_ADVANTAGE %||% 14.9) {
  p <- 1 / (1 + 10^(-((home_elo + hfa) - away_elo) / 400))
  pmax(0.01, pmin(0.99, p))
}
