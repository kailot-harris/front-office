# ==============================================================================
# R/schedule_difficulty.R - look-ahead schedule difficulty on two axes for the
# Momentum Board (front-office#328, MB-4). Wired into build_momentum_dataset.R and
# tested by tests/test_schedule_difficulty.R.
#
# THE MODEL IS NOT RE-IMPLEMENTED HERE. Every scheduled game is priced by
# tools/project_week_predictions.R's .pwp_build_week_projections(), the function
# that writes the weekly predictions:
#   margin (home side) = ensemble rating(home) - ensemble rating(away)
#                        + HCA_POINTS (2.40)
#                        + schedule adjustment (away fatigue drag - home fatigue
#                          drag, fatigue_travel_engine.R: rest, back-to-backs,
#                          haversine miles, time-zone shift, altitude; left out
#                          when travel context is unavailable)
#   win probability    = pnorm(margin / sigma_game),
#                        sigma_game = sqrt(MARGIN_SIGMA^2 + sd_home^2 + sd_away^2)
# with the ensemble ratings season_simulator.R writes (cache/ensemble_team_ratings.rds).
#
# DECOMPOSITION. Per team and window, averaged per game, in points of margin for
# the team (positive helps the team):
#   opponent_quality_pts = - mean(opponents' ensemble rating)
#   home_court_pts       = HCA x (home games - road games) / games
#   travel_rest_pts      = mean(team-side schedule adjustment): the opponent's
#                          fatigue drag minus the team's own
#   own_rating_pts       = the team's ensemble rating
#   expected_margin_pts  = the sum of the four, which equals the mean of the
#                          model's predicted margin over the same games (team side)
# expected_wins is a separate figure: the sum of the model's per-game win
# probabilities. Win probability is not linear in margin, so the point terms do
# not add up to it and nothing here claims they do.
#
# WINDOWS (unplayed, counted games only):
#   next_slate      the remaining games of the next Tuesday-to-Monday slate (the
#                   earliest slate with an unplayed counted game; slates as in
#                   project_week_predictions.R: floor((date - first game) / 7) + 1)
#   month           the team's remaining games in the calendar month of the
#                   next counted game; with fewer than SD_MONTH_MIN_GAMES (4) left,
#                   the next calendar month instead, labelled as such
#   rest_of_season  every remaining counted game
#
# COUNTED GAMES. Unplayed regular-season (season_type 2) standings games whose two
# teams are both known. Excluded and counted out separately:
#   provisional  - a side is TBD or not one of the 30 rated teams, or the game is
#                  postponed / has no date; it would otherwise make a team's
#                  schedule look lighter, so scheduled_games_counted is always shown;
#   not_standings - games that do not count in the standings (the NBA Cup
#                  championship, ESPN type "CC").
# ==============================================================================

SD_MONTH_MIN_GAMES <- 4L
SD_WINDOWS <- c("next_slate", "month", "rest_of_season")
SD_SCHEMA <- "fo.schedule_difficulty.v1"
SD_TERMS <- c("opponent_quality_pts", "home_court_pts", "travel_rest_pts", "own_rating_pts")
SD_PROVISIONAL_STATUS <- c("STATUS_POSTPONED", "STATUS_TBD", "STATUS_SUSPENDED", "STATUS_CANCELED")

# Load tools/project_week_predictions.R (the model's per-game pricing) into its own
# environment. Sourcing it moves the working directory to the repo root; that is
# undone here so the caller's working directory never changes.
sd_load_model <- function(repo_dir) {
  old <- getwd()
  on.exit(setwd(old), add = TRUE)
  env <- new.env(parent = globalenv())
  invisible(utils::capture.output(suppressMessages(
    sys.source(file.path(repo_dir, "tools", "project_week_predictions.R"), envir = env))))
  env
}

# The model's ratings list (.pwp_ratings) read from `cache_dir`.
sd_ratings <- function(model, cache_dir) {
  old <- if (exists("CACHE_DIR", envir = model, inherits = FALSE)) get("CACHE_DIR", envir = model) else NULL
  assign("CACHE_DIR", cache_dir, envir = model)
  on.exit(if (!is.null(old)) assign("CACHE_DIR", old, envir = model), add = TRUE)
  model$.pwp_ratings()
}

# Classify every schedule row. Returns the schedule with game_date (Date), home /
# away codes, completed, counted, and exclusion ("provisional" / "not_standings" / NA).
sd_classify_schedule <- function(sched, rated_codes, model) {
  s <- as.data.frame(sched, stringsAsFactors = FALSE)
  if ("season_type" %in% names(s)) s <- s[s$season_type %in% 2L, , drop = FALSE]
  s <- s[!duplicated(s$game_id), , drop = FALSE]
  s$game_date <- as.Date(s$game_date)
  s$completed <- s$status_type_completed %in% TRUE
  hraw <- if ("home_abbreviation" %in% names(s)) s$home_abbreviation else NULL
  araw <- if ("away_abbreviation" %in% names(s)) s$away_abbreviation else NULL
  s$home_code <- model$.pwp_canonical_abbr(s$home_short_display_name, hraw)
  s$away_code <- model$.pwp_canonical_abbr(s$away_short_display_name, araw)
  tbd <- (s$home_short_display_name %in% "TBD") | (s$away_short_display_name %in% "TBD")
  status <- if ("status_type_name" %in% names(s)) as.character(s$status_type_name) else rep(NA_character_, nrow(s))
  provisional <- tbd | is.na(s$game_date) | !(s$home_code %in% rated_codes) | !(s$away_code %in% rated_codes) |
    status %in% SD_PROVISIONAL_STATUS
  type <- if ("type_abbreviation" %in% names(s)) as.character(s$type_abbreviation) else rep("STD", nrow(s))
  not_standings <- !provisional & !is.na(type) & type != "STD"
  s$exclusion <- ifelse(provisional, "provisional", ifelse(not_standings, "not_standings", NA_character_))
  s$counted <- !s$completed & is.na(s$exclusion)
  s
}

# The spine the model prices from: project_week_predictions.R's .pwp_spine() filter
# (TBD pairings and undated rows out, date order), applied to this schedule.
sd_spine <- function(sched) {
  s <- as.data.frame(sched, stringsAsFactors = FALSE)
  s$game_date <- as.Date(s$game_date)
  tbd <- s$home_short_display_name == "TBD" | s$away_short_display_name == "TBD"
  tbd[is.na(tbd)] <- FALSE
  s <- s[!tbd & !is.na(s$game_date), , drop = FALSE]
  s[order(s$game_date, s$game_id), , drop = FALSE]
}

# One row per team per counted game, with the model's numbers and the four terms.
# `games` are classified schedule rows (counted only); `spine` the full spine.
sd_team_games <- function(games, spine, ratings, model) {
  if (!nrow(games)) return(NULL)
  proj <- as.data.frame(model$.pwp_build_week_projections(games, spine, ratings,
                                                         prediction_timestamp = as.POSIXct("1970-01-01", tz = "UTC")))
  idx <- match(as.character(games$game_id), proj$game_id)
  proj <- proj[idx, , drop = FALSE]
  hca <- as.numeric(proj$comp_home_court)
  sched_adj <- ifelse(is.finite(proj$comp_schedule), as.numeric(proj$comp_schedule), 0)
  rating <- ratings$rating
  neutral <- if ("neutral_site" %in% names(games)) games$neutral_site %in% TRUE else rep(FALSE, nrow(games))
  side <- function(home) {
    s <- if (home) 1 else -1
    team <- if (home) games$home_code else games$away_code
    opp <- if (home) games$away_code else games$home_code
    p_home <- as.numeric(proj$predicted_home_win_prob)
    data.frame(
      team = team, opp = opp, game_id = as.character(games$game_id), game_date = games$game_date,
      home = home, neutral_site = neutral,
      own_rating_pts = unname(rating[team]),
      opponent_quality_pts = -unname(rating[opp]),
      home_court_pts = s * hca,
      travel_rest_pts = s * sched_adj,
      travel_context = is.finite(as.numeric(proj$comp_schedule)),
      model_margin = s * as.numeric(proj$predicted_margin),
      win_prob = if (home) p_home else 1 - p_home,
      stringsAsFactors = FALSE)
  }
  tg <- rbind(side(TRUE), side(FALSE))
  tg[order(tg$team, tg$game_date, tg$game_id), , drop = FALSE]
}

# Window membership per team-game. `as_of` is the date of the earliest counted game.
sd_window_games <- function(tg, window, slate_of, as_of, month_min = SD_MONTH_MIN_GAMES) {
  if (is.null(tg) || !nrow(tg)) return(list(games = tg, meta = list()))
  if (window == "rest_of_season") {
    return(list(games = tg, meta = setNames(lapply(unique(tg$team), function(t) list(
      start = min(tg$game_date[tg$team == t]), end = max(tg$game_date[tg$team == t]),
      label = "Rest of season", fallback = FALSE)), unique(tg$team))))
  }
  if (window == "next_slate") {
    sl <- slate_of(tg$game_date)
    nxt <- slate_of(as_of)
    keep <- sl == nxt
    return(list(games = tg[keep, , drop = FALSE], slate = nxt, meta = list()))
  }
  # month: per team, the calendar month of as_of, or the next one with fewer than
  # month_min games left in it.
  m0 <- as.Date(format(as_of, "%Y-%m-01"))
  m1 <- seq(m0, by = "1 month", length.out = 2L)[2]
  m2 <- seq(m0, by = "1 month", length.out = 3L)[3]
  keep <- logical(nrow(tg)); meta <- list()
  for (t in unique(tg$team)) {
    it <- tg$team == t
    in0 <- it & tg$game_date >= m0 & tg$game_date < m1
    use_next <- sum(in0) < month_min
    sel <- if (use_next) it & tg$game_date >= m1 & tg$game_date < m2 else in0
    keep <- keep | sel
    meta[[t]] <- list(month = if (use_next) m1 else m0, fallback = use_next, games_left_in_current_month = sum(in0))
  }
  list(games = tg[keep, , drop = FALSE], meta = meta, month_current = m0, month_next = m1)
}

# Per-team aggregation. Unrounded values; rounding happens at publication.
sd_aggregate <- function(g, teams) {
  do.call(rbind, lapply(teams, function(t) {
    x <- if (is.null(g)) NULL else g[g$team == t, , drop = FALSE]
    n <- if (is.null(x)) 0L else nrow(x)
    if (n == 0L) {
      return(data.frame(team = t, games = 0L, home_games = 0L, road_games = 0L, neutral_site_games = 0L,
                        travel_context_missing = 0L, opponent_quality_pts = NA_real_, home_court_pts = NA_real_,
                        travel_rest_pts = NA_real_, own_rating_pts = NA_real_, expected_margin_pts = NA_real_,
                        model_margin_mean = NA_real_, expected_wins = NA_real_,
                        first_game = NA_character_, last_game = NA_character_, stringsAsFactors = FALSE))
    }
    terms <- c(mean(x$opponent_quality_pts), mean(x$home_court_pts), mean(x$travel_rest_pts), mean(x$own_rating_pts))
    data.frame(team = t, games = n, home_games = sum(x$home), road_games = sum(!x$home),
               neutral_site_games = sum(x$neutral_site), travel_context_missing = sum(!x$travel_context),
               opponent_quality_pts = terms[1], home_court_pts = terms[2], travel_rest_pts = terms[3],
               own_rating_pts = terms[4], expected_margin_pts = sum(terms),
               model_margin_mean = mean(x$model_margin), expected_wins = sum(x$win_prob),
               first_game = format(min(x$game_date)), last_game = format(max(x$game_date)),
               stringsAsFactors = FALSE)
  }))
}

sd_month_label <- function(d) format(d, "%B %Y")

# The block and its methods text. `sched_c` is sd_classify_schedule() output, `tg`
# sd_team_games() output for every counted game, `season_proj` the ensemble
# ratings frame (team, proj_wins) or NULL.
sd_payload <- function(sched_c, tg, teams, team_names, slate_of, season_proj = NULL,
                       month_min = SD_MONTH_MIN_GAMES, hca = 2.40, sport = "nba") {
  r2 <- function(x, d = 2) if (is.null(x) || length(x) == 0 || is.na(x)) NULL else round(as.numeric(x), d)
  counted <- sched_c[sched_c$counted, , drop = FALSE]
  as_of <- if (nrow(counted)) min(counted$game_date) else NA
  unplayed <- sched_c[!sched_c$completed, , drop = FALSE]
  excl_count <- function(kind, from = NULL, to = NULL, team = NULL) {
    u <- unplayed[unplayed$exclusion %in% kind, , drop = FALSE]
    if (!is.null(from)) u <- u[!is.na(u$game_date) & u$game_date >= from & u$game_date <= to, , drop = FALSE]
    if (!is.null(team)) u <- u[u$home_code %in% team | u$away_code %in% team, , drop = FALSE]
    nrow(u)
  }
  proj_wins <- if (!is.null(season_proj)) setNames(as.numeric(season_proj$proj_wins), season_proj$team) else NULL

  by_window <- list()
  for (w in SD_WINDOWS) {
    wg <- if (is.na(as_of)) list(games = NULL, meta = list()) else sd_window_games(tg, w, slate_of, as_of, month_min)
    agg <- sd_aggregate(wg$games, teams)
    if (w == "next_slate" && !is.null(wg$slate)) {
      all_in_slate <- sched_c[!is.na(sched_c$game_date) & slate_of(sched_c$game_date) == wg$slate, , drop = FALSE]
      s_start <- min(all_in_slate$game_date); s_end <- s_start + 6L
      label <- sprintf("Next week (%s to %s)", format(s_start, "%a %b %d"), format(s_end, "%a %b %d"))
      win_info <- list(slate = wg$slate, start = format(s_start), end = format(s_end),
                       games_already_played = sum(all_in_slate$completed),
                       rule = "Tuesday-to-Monday week; only games not yet played are counted.")
      ex_from <- s_start; ex_to <- s_end
    } else if (w == "month") {
      n_fb <- sum(vapply(wg$meta, function(m) isTRUE(m$fallback), logical(1)))
      label <- if (n_fb == 0L) sprintf("Rest of %s", format(wg$month_current, "%B"))
               else if (n_fb == length(wg$meta)) sprintf("%s (fewer than %d games left in %s)",
                                                        format(wg$month_next, "%B"), month_min, format(wg$month_current, "%B"))
               else sprintf("Rest of %s, or %s where fewer than %d %s games are left", format(wg$month_current, "%B"),
                            format(wg$month_next, "%B"), month_min, format(wg$month_current, "%B"))
      win_info <- list(current_month = format(wg$month_current, "%Y-%m"), next_month = format(wg$month_next, "%Y-%m"),
                       min_games = month_min, teams_on_next_month = n_fb,
                       rule = sprintf("Calendar month; with fewer than %d scheduled games left in it, the next calendar month instead (labelled).", month_min))
      ex_from <- NULL; ex_to <- NULL
    } else {
      label <- "Rest of season"
      win_info <- list(rule = "Every remaining counted game.")
      ex_from <- NULL; ex_to <- NULL
    }
    rows <- lapply(seq_len(nrow(agg)), function(i) {
      a <- agg[i, ]
      m <- wg$meta[[a$team]]
      row_label <- if (w == "month" && !is.null(m)) {
        if (isTRUE(m$fallback)) sprintf("%s (fewer than %d games left in %s)", sd_month_label(m$month), month_min,
                                        format(wg$month_current, "%B"))
        else sprintf("Rest of %s", sd_month_label(m$month))
      } else label
      mfrom <- if (w == "month" && !is.null(m)) m$month else ex_from
      mto <- if (w == "month" && !is.null(m)) seq(m$month, by = "1 month", length.out = 2L)[2] - 1L else ex_to
      n_prov <- excl_count("provisional", mfrom, mto, a$team)
      n_ns <- excl_count("not_standings", mfrom, mto, a$team)
      terms <- list(opponent_quality_pts = r2(a$opponent_quality_pts), home_court_pts = r2(a$home_court_pts),
                    travel_rest_pts = r2(a$travel_rest_pts), own_rating_pts = r2(a$own_rating_pts))
      c(list(team = a$team, team_name = unname(team_names[a$team]), window_label = row_label,
             month = if (w == "month" && !is.null(m)) format(m$month, "%Y-%m") else NULL,
             month_fallback = if (w == "month") isTRUE(m$fallback) else NULL,
             first_game = if (is.na(a$first_game)) NULL else a$first_game,
             last_game = if (is.na(a$last_game)) NULL else a$last_game,
             scheduled_games_counted = as.integer(a$games), home_games = as.integer(a$home_games),
             road_games = as.integer(a$road_games), neutral_site_games = as.integer(a$neutral_site_games),
             provisional_games_excluded = as.integer(n_prov), not_standings_games_excluded = as.integer(n_ns),
             travel_context_missing_games = as.integer(a$travel_context_missing)),
        terms,
        list(schedule_drag_pts = r2(a$home_court_pts + a$travel_rest_pts),
             expected_margin_pts = r2(a$expected_margin_pts),
             model_margin_pts = r2(a$model_margin_mean),
             expected_wins = r2(a$expected_wins),
             season_projected_wins = if (w == "rest_of_season" && !is.null(proj_wins)) r2(proj_wins[[a$team]], 1) else NULL,
             null_reason = if (a$games == 0L) "no scheduled games counted in this window" else NULL))
    })
    with_games <- agg[agg$games > 0L, , drop = FALSE]
    by_window[[w]] <- c(list(window = w, label = label), win_info, list(
      team_count = length(teams), teams_with_games = nrow(with_games),
      league_mean = list(opponent_quality_pts = r2(mean(with_games$opponent_quality_pts)),
                         schedule_drag_pts = r2(mean(with_games$home_court_pts + with_games$travel_rest_pts))),
      provisional_games_excluded = as.integer(excl_count("provisional", ex_from, ex_to)),
      not_standings_games_excluded = as.integer(excl_count("not_standings", ex_from, ex_to)),
      rows = rows))
  }
  block <- list(schema = SD_SCHEMA, sport = sport, units = "points of margin per game, team side (positive helps the team)",
                as_of = if (is.na(as_of)) NULL else format(as_of),
                windows = as.list(SD_WINDOWS), default_window = "next_slate",
                terms = as.list(SD_TERMS),
                counts = list(counted_games = sum(sched_c$counted), completed_games = sum(sched_c$completed),
                              provisional_games_excluded = sum(!sched_c$completed & sched_c$exclusion %in% "provisional"),
                              not_standings_games_excluded = sum(!sched_c$completed & sched_c$exclusion %in% "not_standings")),
                by_window = by_window)
  list(block = block, methods = sd_methods(hca, month_min))
}

sd_methods <- function(hca = 2.40, month_min = SD_MONTH_MIN_GAMES) {
  list(
    definition = paste0(
      "Look-ahead schedule difficulty in points of margin per game, from the model's own per-game pricing ",
      "(the same pricing that writes the weekly predictions): ensemble rating difference, plus home court, ",
      "plus the travel and rest adjustment from the fatigue and travel engine. ",
      "Expected margin is split into four terms that add up to it; positive helps the team."),
    sources = paste0(
      "tools/project_week_predictions.R (.pwp_build_week_projections, per-game pricing), fatigue_travel_engine.R ",
      "(travel and rest), cache/ensemble_team_ratings.rds from season_simulator.R (ratings, projected season wins)."),
    terms = list(
      opponent_quality_pts = "Minus the mean ensemble rating of the opponents (model ratings, not win-loss records). Negative = stronger opponents.",
      home_court_pts = sprintf("The model's home advantage (%.2f points) times (home games minus road games) divided by games. Neutral-site games count for the listed host, as the model prices them.", hca),
      travel_rest_pts = "Mean of the opponent's fatigue drag minus the team's own (rest, back-to-backs, miles, time-zone shift, altitude; the fatigue and travel engine). Left out of a game, as in the model, when travel context is unavailable.",
      own_rating_pts = "The team's own ensemble rating.",
      expected_margin_pts = "The sum of the four terms. It equals the mean of the model's predicted margin over the same games, to rounding."),
    schedule_drag = "Schedule drag = home court plus travel and rest: the part of the schedule that is not who the opponents are.",
    expected_wins = paste0(
      "A separate figure: the sum of the model's per-game win probabilities, pnorm(margin / per-game sigma), ",
      "over the same games, i.e. the mean a simulation of those games converges to. Win probability is not ",
      "linear in margin, so the point terms do not add up to expected wins. The rest-of-season window also shows ",
      "the season simulation's projected season wins (all 82 games, played ones included) for reference."),
    windows = list(
      next_slate = "The remaining games of the next Tuesday-to-Monday week (week boundaries unchanged).",
      month = sprintf("The team's remaining games in the current calendar month; with fewer than %d left, the next calendar month instead, labelled as such.", month_min),
      rest_of_season = "Every remaining counted game."),
    counted_games = paste0(
      "Only unplayed regular-season standings games with both teams known are counted. Provisional games ",
      "(a team still TBD or unrated, or postponed / undated) are excluded, and so are games that do not count ",
      "in the standings (the NBA Cup championship). The number of games counted is always shown, so a team with ",
      "fewer scheduled games does not look as if it has a lighter schedule; every figure is per game."),
    nulls = "A team with no counted games in a window shows no figures for that window, and the reason is given.",
    shape = "Schema fo.schedule_difficulty.v1: the same block shape is meant for NFL, WNBA and MLB later (sport, units, windows, per-team rows of four terms).")
}

# Sum test over a published block: for every row with games, the four terms sum to
# expected_margin_pts and expected_margin_pts matches model_margin_pts, to rounding.
sd_sum_check <- function(block, tol = 0.021) {
  bad <- character(0); n <- 0L
  for (w in names(block$by_window)) for (r in block$by_window[[w]]$rows) {
    if (is.null(r$expected_margin_pts)) next
    n <- n + 1L
    s <- r$opponent_quality_pts + r$home_court_pts + r$travel_rest_pts + r$own_rating_pts
    if (abs(s - r$expected_margin_pts) > tol || abs(r$expected_margin_pts - r$model_margin_pts) > tol)
      bad <- c(bad, sprintf("%s/%s", w, r$team))
  }
  list(rows_checked = n, failures = bad)
}

# Producer entry point for build_momentum_dataset.R. Returns list(block, methods),
# or NULL (block left out, reason printed) when the ensemble ratings are missing.
build_schedule_difficulty <- function(sched, cache_dir, teams, team_names,
                                      repo_dir = if (exists(".MOMENTUM_DIR")) .MOMENTUM_DIR else getwd()) {
  ens_path <- file.path(cache_dir, "ensemble_team_ratings.rds")
  if (!file.exists(ens_path)) {
    message(sprintf(">>> [MOMENTUM] Schedule difficulty left out: %s missing (season_simulator.R writes it).", ens_path))
    return(NULL)
  }
  model <- sd_load_model(repo_dir)
  ratings <- sd_ratings(model, cache_dir)
  sc <- sd_classify_schedule(sched, unique(unname(ratings$abbr)), model)
  spine <- sd_spine(sched)
  season_start <- min(spine$game_date)
  slate_of <- function(d) model$.pwp_slate_of(d, season_start)
  tg <- sd_team_games(sc[sc$counted, , drop = FALSE], spine, ratings, model)
  ens <- as.data.frame(readRDS(ens_path))
  out <- sd_payload(sc, tg, teams, team_names, slate_of, season_proj = ens[, c("team", "proj_wins")],
                    hca = if (exists("PWP_HCA", envir = model)) model$PWP_HCA else 2.40)
  chk <- sd_sum_check(out$block)
  if (length(chk$failures)) {
    stop(sprintf("schedule difficulty sum test failed for %s", paste(chk$failures, collapse = ", ")))
  }
  cat(sprintf(">>> [MOMENTUM] Schedule difficulty: %d counted games (%d provisional, %d non-standings excluded); sum test passed on %d team-windows\n",
              out$block$counts$counted_games, out$block$counts$provisional_games_excluded,
              out$block$counts$not_standings_games_excluded, chk$rows_checked))
  out
}
