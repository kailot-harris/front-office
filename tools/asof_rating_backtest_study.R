# ==============================================================================
# tools/asof_rating_backtest_study.R
#
# Walk-forward (as-of) backtest of the 2026 "team_rating_differential" fill-in
# (front-office#321). Research only: reads caches, writes only
#   docs/research/asof_rating_backtest_results.json
#   docs/research/asof_rating_backtest_games.csv
# and files under tempdir(). Nothing in the pipeline, the ledger, web/ or any
# cache is written.
#
# build_matchups_dataset.R fills every played 2026 game that has no logged
# prediction with pnorm(((home_net - away_net) + WNBA_HCA) / WNBA_MARGIN_SIGMA),
# where home_net/away_net are Net_Rating from ONE end-of-season snapshot of
# cache/projected_wnba_standings.rds. This script rebuilds that rating as it
# stood the morning of each game day and scores it against the published
# (hindsight) numbers and the baselines on identical games.
#
# LOAD SAFETY. roster_bottom_up_engine.R ends in `if (!interactive())
# project_all_wnba_teams()`, which overwrites the standings cache under
# Rscript. It is NEVER source()d here: the file is parsed and only the
# function definitions named in ASOF_ENGINE_FNS are evaluated. The same is
# done for rolling_margin_model.R and build_forecast_ledger.R.
#
# Usage (repo root):
#   Rscript --no-init-file tools/asof_rating_backtest_study.R
# Env vars:
#   WNBA_ASOF_INPUT_ROOT  checkout whose cache/, data/ and web/public/data/ are
#                         read (read-only). Default: the repo root.
#   WNBA_ASOF_N_BOOT      bootstrap resamples (default 2000; smaller for smoke).
#   WNBA_ASOF_SCORE       "0" = run the reproduction check and the
#                         no-look-ahead proofs only, without scoring any arm;
#                         the audit goes to WNBA_ASOF_CHECKS_DIR (default tempdir()).
# Sourcing this file defines the functions only (tests use that).
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
  library(jsonlite)
})

asof_find_root <- function() {
  args_all <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args_all[grepl("^--file=", args_all)])
  if (length(f) == 1 && nzchar(f) && file.exists(f)) {
    cand <- normalizePath(dirname(dirname(f)), winslash = "/", mustWork = FALSE)
    if (file.exists(file.path(cand, "config.R"))) return(cand)
  }
  cur <- getwd()
  while (!file.exists(file.path(cur, "config.R")) && dirname(cur) != cur) cur <- dirname(cur)
  if (!file.exists(file.path(cur, "config.R"))) stop("Cannot find the repo root (config.R).")
  normalizePath(cur, winslash = "/")
}

if (!exists("WNBA_TEAMS")) {
  ASOF_REPO_ROOT <- asof_find_root()
  setwd(ASOF_REPO_ROOT)
  source("config.R")
}

ASOF_SEED          <- 321L               # front-office#321
ASOF_SEASON        <- 2026L
ASOF_TZ            <- "America/New_York"
ASOF_MAX_GAME_HOURS <- 4                 # tip-time check: longest game, generous
ASOF_REPRO_TOL     <- 0.01
ASOF_SIGMA_SEASONS <- c(2019L, 2021:2025)
ASOF_TRUNC_CUT     <- as.Date("2026-07-15")
ASOF_N_POISON      <- 10L
ASOF_PROB_EPS      <- 1e-4               # log-loss clamp
ASOF_BINS          <- c("1-5", "6-15", "16+")
ASOF_ENGINE_FNS    <- c("get_player_bpm_ratings", "compute_team_live_rating")
ASOF_LEDGER_FNS    <- c("baseline_home_record_probability", "league_home_advantage_log_odds",
                        "pregame_records", "fl_spine_from_matchups")
ASOF_SKILLS        <- c(stat_study = "stat-study v1.2",
                        walk_forward = "walk-forward-backtest v1.0")

# ------------------------------------------------------------------------------
# Load safety: evaluate named function definitions only, never the file.
# ------------------------------------------------------------------------------
asof_eval_defs <- function(file, fn_names, envir = new.env(parent = globalenv())) {
  exprs <- parse(file, keep.source = FALSE)
  found <- character()
  for (e in exprs) {
    if (is.call(e) && (identical(e[[1]], as.name("<-")) || identical(e[[1]], as.name("="))) &&
        is.name(e[[2]]) && as.character(e[[2]]) %in% fn_names) {
      rhs <- e[[3]]
      if (!(is.call(rhs) && identical(rhs[[1]], as.name("function")))) {
        stop(sprintf("%s in %s is not a plain function definition", as.character(e[[2]]), file))
      }
      eval(e, envir)
      found <- c(found, as.character(e[[2]]))
    }
  }
  missing <- setdiff(fn_names, found)
  if (length(missing)) stop(sprintf("Not found in %s: %s", file, paste(missing, collapse = ", ")))
  envir
}

asof_et_day <- function(x) as.Date(format(as.POSIXct(x), tz = ASOF_TZ))

# ------------------------------------------------------------------------------
# The cut-off assert. Every snapshot input row must be dated before D.
# ------------------------------------------------------------------------------
asof_assert_before <- function(D, days, label) {
  bad <- is.na(days) | days >= D
  if (any(bad)) {
    stop(sprintf("look-ahead: %d %s row(s) dated on or after %s (or undated)",
                 sum(bad), label, format(D)))
  }
  invisible(TRUE)
}

# Production get_player_bpm_ratings(), unchanged, fed `box` by shadowing readRDS
# in a child of its own environment (the GLOBAL_PLAYER_BOX hook cannot work:
# exists(..., inherits = FALSE) only looks in the function's own frame).
asof_bpm_ratings <- function(eng, box, cache_path = CACHE_PLAYER_BOX) {
  f <- eng$get_player_bpm_ratings
  sh <- new.env(parent = environment(f))
  sh$CACHE_PLAYER_BOX <- cache_path
  sh$file.exists <- function(...) TRUE
  sh$readRDS <- function(file, ...) {
    if (!identical(file, cache_path)) stop("unexpected readRDS in get_player_bpm_ratings: ", file)
    box
  }
  environment(f) <- sh
  f()
}

# Team ratings exactly as project_all_wnba_teams() builds True_NRtg: per-team
# compute_team_live_rating()$net_rating, centred round(raw - mean(raw), 2).
# Elo and team RAPM do not enter net_rating; empty stand-ins are passed.
asof_team_ratings <- function(eng, player_ratings, roster, injury_df = tibble()) {
  teams <- sort(unique(roster$team_name))
  if (length(teams) == 0) return(data.frame(team = character(), raw = numeric(), net = numeric()))
  no_rapm <- tibble(team_name = character(), team_rapm = numeric())
  raw <- vapply(teams, function(t) {
    eng$compute_team_live_rating(t, roster, player_ratings, c(), no_rapm, injury_df)$net_rating
  }, numeric(1))
  data.frame(team = teams, raw = unname(raw), net = round(unname(raw) - mean(raw), 2),
             stringsAsFactors = FALSE)
}

# As-of roster: players who appeared (minutes > 0, not flagged did-not-play) in
# the season before D, each on the team of their latest appearance.
asof_appearance_roster <- function(pbox_before, season = ASOF_SEASON) {
  x <- pbox_before[as.integer(pbox_before$season) == season & !is.na(pbox_before$minutes) &
                     pbox_before$minutes > 0 & !(pbox_before$did_not_play %in% TRUE), , drop = FALSE]
  if (nrow(x) == 0) {
    return(tibble(team_name = character(), player_id = integer(), player_name = character(),
                  position = character()))
  }
  x <- x[order(x$athlete_id, x$game_date_time, x$game_id), , drop = FALSE]
  last <- x[!duplicated(x$athlete_id, fromLast = TRUE), , drop = FALSE]
  tibble(team_name = as.character(last$team_display_name),
         player_id = as.integer(last$athlete_id),
         player_name = as.character(last$athlete_display_name),
         position = as.character(last$athlete_position_abbreviation))
}

#' Snapshot for game day D. `pbox` and `tbox26` must carry a `.day` column (ET
#' date of the start). The only function that builds model inputs for D.
asof_snapshot <- function(D, pbox, tbox26, eng, season = ASOF_SEASON) {
  D <- as.Date(D)
  pin <- pbox[pbox$.day < D, , drop = FALSE]
  tin <- tbox26[tbox26$.day < D, , drop = FALSE]
  asof_assert_before(D, pin$.day, "player box")
  asof_assert_before(D, tin$.day, "team box")
  roster <- asof_appearance_roster(pin, season)
  rt <- if (nrow(roster) > 0) {
    asof_team_ratings(eng, asof_bpm_ratings(eng, pin), roster, tibble())
  } else {
    data.frame(team = character(), raw = numeric(), net = numeric())
  }
  prior <- unique(tin[, c("game_id", "team_abbreviation")])
  prior_n <- table(prior$team_abbreviation)
  pin_season <- pin$.day[as.integer(pin$season) == season]
  list(
    D = D,
    ratings = setNames(rt$net, rt$team),
    raw = setNames(rt$raw, rt$team),
    prior_games = setNames(as.integer(prior_n), names(prior_n)),
    prior_game_ids = sort(unique(as.character(tin$game_id))),
    max_input_day = if (nrow(pin) + nrow(tin) > 0) max(c(pin$.day, tin$.day)) else as.Date(NA),
    max_player_day_season = if (length(pin_season)) max(pin_season) else as.Date(NA),
    n_player_rows = nrow(pin), n_team_rows = nrow(tin), n_roster = nrow(roster),
    latest_start_before = if (nrow(tin)) max(tin$game_date_time) else as.POSIXct(NA)
  )
}

#' Overwrite every row dated on or after D with nonsense (the `.day` and
#' `game_date_time` keys are kept, so the same rows stay on the same side of D).
asof_poison <- function(df, D, seed) {
  set.seed(seed)
  idx <- which(df$.day >= D)
  if (length(idx) == 0) return(df)
  keep <- c(".day", "game_date_time")
  for (col in setdiff(names(df), keep)) {
    v <- df[[col]]
    if (is.integer(v)) {
      v[idx] <- sample(c(-999L, 999L, 0L, 77L), length(idx), replace = TRUE)
      df[[col]] <- v
    } else if (is.numeric(v)) {
      v[idx] <- sample(c(-999, 999, 0, 77.7), length(idx), replace = TRUE)
      df[[col]] <- v
    } else if (is.character(v)) {
      df[[col]][idx] <- sample(c("POISON", unique(v)), length(idx), replace = TRUE)
    } else if (is.logical(v)) {
      df[[col]][idx] <- sample(c(TRUE, FALSE), length(idx), replace = TRUE)
    } else if (inherits(v, "Date")) {
      df[[col]][idx] <- as.Date("1900-01-01")
    }
  }
  df
}

asof_prob <- function(diff, hca, sigma) pnorm((diff + hca) / sigma)

# ------------------------------------------------------------------------------
# Scoring
# ------------------------------------------------------------------------------
asof_brier <- function(p, y) (p - y)^2
asof_logloss <- function(p, y) {
  p <- pmin(pmax(p, ASOF_PROB_EPS), 1 - ASOF_PROB_EPS)
  -(y * log(p) + (1 - y) * log(1 - p))
}

#' Block bootstrap by game day. Returns per-arm Brier/log-loss with intervals and
#' paired differences (arm minus reference) with intervals.
asof_score_subset <- function(df, arms, ref, n_boot, seed) {
  n <- nrow(df)
  out <- list(n_games = n, n_days = length(unique(df$day)))
  if (n == 0) return(out)
  days <- sort(unique(df$day))
  di <- match(df$day, days)
  nd <- length(days)
  nday <- tabulate(di, nd)
  set.seed(seed)
  W <- matrix(0L, n_boot, nd)
  for (b in seq_len(n_boot)) W[b, ] <- tabulate(sample.int(nd, nd, replace = TRUE), nd)
  den <- as.vector(W %*% nday)
  per_day <- function(v) as.vector(rowsum(v, di, reorder = TRUE))
  q <- function(x) unname(quantile(x, c(0.025, 0.975), names = FALSE))
  res <- list()
  boot <- list()
  for (a in arms) {
    p <- df[[paste0("p_", a)]]
    br <- asof_brier(p, df$y); ll <- asof_logloss(p, df$y)
    bb <- as.vector(W %*% per_day(br)) / den
    bl <- as.vector(W %*% per_day(ll)) / den
    boot[[a]] <- list(brier = bb, logloss = bl)
    pick <- ifelse(p > 0.5, 1, ifelse(p < 0.5, 0, NA))
    n_dec <- sum(!is.na(pick))
    res[[a]] <- list(
      n = n, brier = mean(br), brier_ci = q(bb), logloss = mean(ll), logloss_ci = q(bl),
      accuracy = if (n_dec > 0) mean(pick == df$y, na.rm = TRUE) else NA_real_,
      n_correct = if (n_dec > 0) sum(pick == df$y, na.rm = TRUE) else NA_integer_,
      n_decided = n_dec
    )
  }
  diffs <- list()
  for (a in setdiff(arms, ref)) {
    db <- mean(asof_brier(df[[paste0("p_", a)]], df$y)) - mean(asof_brier(df[[paste0("p_", ref)]], df$y))
    dl <- mean(asof_logloss(df[[paste0("p_", a)]], df$y)) - mean(asof_logloss(df[[paste0("p_", ref)]], df$y))
    diffs[[paste0(a, "_minus_", ref)]] <- list(
      brier_diff = db, brier_diff_ci = q(boot[[a]]$brier - boot[[ref]]$brier),
      logloss_diff = dl, logloss_diff_ci = q(boot[[a]]$logloss - boot[[ref]]$logloss))
  }
  out$arms <- res
  out$paired <- diffs
  out
}

asof_calibration_fifths <- function(df, arm) {
  p <- df[[paste0("p_", arm)]]
  if (length(unique(p)) < 5) return(NULL)
  f <- dplyr::ntile(p, 5)
  lapply(1:5, function(k) {
    s <- f == k
    list(fifth = k, n = sum(s), mean_predicted = mean(p[s]), home_wins = sum(df$y[s]),
         observed = mean(df$y[s]), p_min = min(p[s]), p_max = max(p[s]))
  })
}

asof_bin <- function(g) {
  ifelse(g >= 16, "16+", ifelse(g >= 6, "6-15", ifelse(g >= 1, "1-5", "0")))
}

# ------------------------------------------------------------------------------
# Main
# ------------------------------------------------------------------------------
asof_main <- function() {
  t0 <- Sys.time()
  root <- getwd()
  in_root <- Sys.getenv("WNBA_ASOF_INPUT_ROOT", root)
  n_boot <- as.integer(Sys.getenv("WNBA_ASOF_N_BOOT", "2000"))
  do_score <- !identical(Sys.getenv("WNBA_ASOF_SCORE", "1"), "0")
  inp <- function(...) file.path(in_root, ...)
  paths <- c(
    player_box = inp("cache", "player_box_scores_cache.rds"),
    team_box = inp("data", "box_scores_cache.rds"),
    rosters = inp("cache", "active_rosters_cache.rds"),
    injuries = inp("cache", "injury_data_cache.rds"),
    standings = inp("cache", "projected_wnba_standings.rds"),
    matchups_json = inp("web", "public", "data", "matchups_slates.json"),
    matchups_rds = inp("cache", "matchups_cache.rds"),
    ledger_json = inp("web", "public", "data", "forecast_ledger.json"),
    pred_log = inp("cache", "prediction_accuracy_log.rds")
  )
  for (p in paths) if (!file.exists(p)) stop("Input missing: ", p)
  md5_in <- tools::md5sum(paths); names(md5_in) <- names(paths)
  mtime_in <- format(file.mtime(paths), "%Y-%m-%d %H:%M:%S"); names(mtime_in) <- names(paths)
  source_commit <- tryCatch(system2("git", c("-C", shQuote(root), "rev-parse", "HEAD"), stdout = TRUE),
                            error = function(e) NA_character_)
  cat(sprintf(">>> as-of backtest (front-office#%d), inputs from %s, n_boot=%d, score=%s\n",
              ASOF_SEED, in_root, n_boot, do_score))

  # Hindsight arm: pin the published standings (copy + hash) before anything else.
  pinned <- file.path(tempdir(), "pinned_projected_wnba_standings.rds")
  stopifnot(file.copy(paths[["standings"]], pinned, overwrite = TRUE))
  stopifnot(identical(unname(tools::md5sum(pinned)), unname(md5_in[["standings"]])))
  standings <- as.data.frame(readRDS(pinned))
  published_net <- setNames(as.numeric(standings$Net_Rating), standings$Team)

  eng <- asof_eval_defs("roster_bottom_up_engine.R", ASOF_ENGINE_FNS)
  rmm <- asof_eval_defs("rolling_margin_model.R", "rolling_margin_game_predictions")
  led <- asof_eval_defs("build_forecast_ledger.R", ASOF_LEDGER_FNS)
  pmx <- asof_eval_defs("player_metrics.R", "normalize_team_abbreviation")

  pbox <- as.data.frame(readRDS(paths[["player_box"]]))
  tbox_all <- as.data.frame(readRDS(paths[["team_box"]]))
  pbox$.day <- asof_et_day(pbox$game_date_time)
  tbox_all$.day <- asof_et_day(tbox_all$game_date_time)
  tbox26 <- tbox_all[as.integer(tbox_all$season) == ASOF_SEASON, , drop = FALSE]

  # ---------------------------------------------------------------- data quality
  p26 <- pbox[as.integer(pbox$season) == ASOF_SEASON, ]
  t26_games <- unique(tbox26[, c("game_id", ".day", "season_type")])
  missing_pb <- t26_games[!t26_games$game_id %in% p26$game_id, ]
  dq <- list(
    player_box_rows = nrow(pbox), player_box_rows_2026 = nrow(p26),
    player_box_2026_range = format(range(p26$.day)),
    player_box_2026_season_types = as.list(table(p26$season_type)),
    player_box_seasons = as.list(table(pbox$season)),
    player_box_2026_duplicate_game_athlete = sum(duplicated(p26[, c("game_id", "athlete_id")])),
    player_box_2026_minutes_na = sum(is.na(p26$minutes)),
    player_box_2026_did_not_play = sum(p26$did_not_play %in% TRUE),
    player_box_et_day_vs_game_date_mismatch = sum(pbox$.day != as.Date(pbox$game_date), na.rm = TRUE),
    team_box_rows_2026 = nrow(tbox26), team_box_games_2026 = length(unique(tbox26$game_id)),
    team_box_2026_range = format(range(tbox26$.day)),
    team_box_2026_duplicate_game_team = sum(duplicated(tbox26[, c("game_id", "team_abbreviation")])),
    team_box_2026_non_franchise_rows = sum(!tbox26$team_abbreviation %in% names(WNBA_TEAMS)),
    team_box_2026_score_na = sum(is.na(tbox26$team_score) | is.na(tbox26$opponent_team_score)),
    team_box_et_day_vs_game_date_mismatch = {
      mm <- unique(tbox26[tbox26$.day != as.Date(tbox26$game_date), c("game_id", "game_date", ".day")])
      lapply(seq_len(nrow(mm)), function(i) list(game_id = as.character(mm$game_id[i]),
        game_date = format(as.Date(mm$game_date[i])), et_start_day = format(mm$.day[i])))
    },
    team_box_2026_games_missing_from_player_box = nrow(missing_pb),
    team_box_2026_games_missing_from_player_box_first_day = if (nrow(missing_pb)) format(min(missing_pb$.day)) else NA,
    team_box_2026_games_missing_from_player_box_before_2026_08_31 = sum(missing_pb$.day < as.Date("2026-08-31"))
  )

  # ---------------------------------------------- slot 5: reproduction check
  rosters <- readRDS(paths[["rosters"]])
  injuries <- readRDS(paths[["injuries"]])
  pr_full <- asof_bpm_ratings(eng, pbox[, setdiff(names(pbox), ".day")])
  rt_full <- asof_team_ratings(eng, pr_full, rosters, injuries)
  repro <- data.frame(team = rt_full$team, rebuilt = rt_full$net,
                      published = unname(published_net[rt_full$team]), stringsAsFactors = FALSE)
  repro$diff <- repro$rebuilt - repro$published
  repro_max <- max(abs(repro$diff))
  repro_pass <- nrow(repro) == length(published_net) && all(!is.na(repro$diff)) && repro_max <= ASOF_REPRO_TOL
  cat(sprintf(">>> Reproduction: %d teams, max |rebuilt - published| = %.4f (tolerance %.2f): %s\n",
              nrow(repro), repro_max, ASOF_REPRO_TOL, if (repro_pass) "PASS" else "FAIL"))
  rt_noinj <- asof_team_ratings(eng, pr_full, rosters, tibble())
  repro$rebuilt_no_injuries <- rt_noinj$net[match(repro$team, rt_noinj$team)]
  if (!repro_pass) {
    print(repro)
    stop("Reproduction check failed: the rebuilt rating does not match the published Net_Rating ",
         "within ", ASOF_REPRO_TOL, ". Stopping before any walk-forward number.")
  }

  # ------------------------------------------------- test games (the fill-in)
  mj <- jsonlite::fromJSON(paths[["matchups_json"]], simplifyVector = TRUE)$matchups
  mrds <- as.data.frame(readRDS(paths[["matchups_rds"]]))
  fill_json <- mj[mj$is_completed %in% TRUE & mj$projection_basis %in% "team_rating_differential", ]
  fill_rds <- mrds[mrds$is_completed %in% TRUE & mrds$projection_basis %in% "team_rating_differential", ]
  # Second derivation of the fill-in set: played games with no non-synthetic log row.
  plog <- as.data.frame(readRDS(paths[["pred_log"]]))
  if ("is_synthetic" %in% names(plog)) plog <- plog[!(plog$is_synthetic %in% TRUE), ]
  plog_keys <- paste(as.Date(plog$game_date), plog$home_team, plog$away_team)
  played <- mj[mj$is_completed %in% TRUE, ]
  no_log <- played[!paste(as.Date(played$game_date), played$home_team, played$away_team) %in% plog_keys, ]
  fill_check <- list(
    published_json = nrow(fill_json), cache_rds = nrow(fill_rds),
    played_without_log_row = nrow(no_log),
    json_equals_rds = setequal(as.character(fill_json$game_id), as.character(fill_rds$espn_game_id)),
    json_equals_no_log = setequal(as.character(fill_json$game_id), as.character(no_log$game_id)),
    unplayed_fill_in = sum(!(mj$is_completed %in% TRUE) & mj$projection_basis %in% "team_rating_differential")
  )

  home_rows <- tbox26[tbox26$team_home_away == "home", ]
  home_rows <- home_rows[!duplicated(home_rows$game_id), ]
  g <- data.frame(game_id = as.character(fill_json$game_id), stringsAsFactors = FALSE)
  hi <- match(g$game_id, as.character(home_rows$game_id))
  if (anyNA(hi)) stop(sprintf("%d fill-in games have no home row in the team box", sum(is.na(hi))))
  g$game_date <- as.Date(fill_json$game_date)
  g$day <- home_rows$.day[hi]
  g$start_et <- format(home_rows$game_date_time[hi], "%Y-%m-%d %H:%M", tz = ASOF_TZ)
  g$season_type <- fill_json$season_type
  g$home_team <- fill_json$home_team
  g$away_team <- fill_json$away_team
  stopifnot(all(g$home_team == home_rows$team_abbreviation[hi]),
            all(g$away_team == home_rows$opponent_team_abbreviation[hi]))
  g$home_score <- as.integer(home_rows$team_score[hi]); g$away_score <- as.integer(home_rows$opponent_team_score[hi])
  g$y <- as.integer(g$home_score > g$away_score)
  stopifnot(all(g$home_score == fill_json$home_score), all(g$away_score == fill_json$away_score),
            all(ifelse(g$y == 1, g$home_team, g$away_team) == fill_json$actual_winner))
  g$published_home_win_prob <- fill_json$home_win_prob
  g$home_name <- unname(WNBA_TEAMS[g$home_team]); g$away_name <- unname(WNBA_TEAMS[g$away_team])
  stopifnot(!anyNA(g$home_name), !anyNA(g$away_name))
  g <- g[order(g$day, g$game_id), ]

  # ---------------------------------------- slot 3: constants and their vintage
  hist <- pmx$normalize_team_abbreviation(tbox_all)
  hist <- hist[as.integer(hist$season) %in% ASOF_SIGMA_SEASONS & as.integer(hist$season_type) == 2L &
                 hist$team_home_away == "home" & hist$team_abbreviation %in% names(WNBA_TEAMS) &
                 hist$opponent_team_abbreviation %in% names(WNBA_TEAMS), ]
  hist <- hist[!duplicated(hist$game_id), ]
  hist_margin <- as.numeric(hist$team_score) - as.numeric(hist$opponent_team_score)
  sigma_refit <- sd(hist_margin, na.rm = TRUE)
  sigma_by_season <- tapply(hist_margin, hist$season, sd, na.rm = TRUE)
  cat(sprintf(">>> Sigma refit on %s regular seasons: %.3f from %d home games (published %.1f)\n",
              paste(ASOF_SIGMA_SEASONS, collapse = ","), sigma_refit, sum(!is.na(hist_margin)),
              WNBA_MARGIN_SIGMA))
  sig_full <- {
    a <- pmx$normalize_team_abbreviation(tbox_all)
    a <- a[as.integer(a$season) %in% 2019:2026 & a$team_home_away == "home" &
             a$team_abbreviation %in% names(WNBA_TEAMS) & a$opponent_team_abbreviation %in% names(WNBA_TEAMS), ]
    a <- a[!duplicated(a$game_id), ]
    list(n = nrow(a), sd = sd(as.numeric(a$team_score) - as.numeric(a$opponent_team_score), na.rm = TRUE))
  }

  # -------------------------------------------------------- snapshots per day
  set.seed(ASOF_SEED)
  test_days <- sort(unique(g$day))
  snap <- list()
  for (d in as.character(test_days)) snap[[d]] <- asof_snapshot(as.Date(d), pbox, tbox26, eng)
  snap_log <- do.call(rbind, lapply(snap, function(s) {
    first_start <- min(tbox26$game_date_time[tbox26$.day == s$D])
    data.frame(day = format(s$D), max_input_day = format(s$max_input_day),
               max_player_day_2026 = format(s$max_player_day_season),
               n_player_rows = s$n_player_rows, n_team_rows = s$n_team_rows,
               n_roster_players = s$n_roster, n_teams_rated = length(s$ratings),
               tip_gap_hours = as.numeric(difftime(first_start, s$latest_start_before, units = "hours")) -
                 ASOF_MAX_GAME_HOURS,
               stringsAsFactors = FALSE)
  }))
  rownames(snap_log) <- NULL
  assert_ok <- all(as.Date(snap_log$max_input_day) < as.Date(snap_log$day), na.rm = TRUE)
  tip_ok <- all(snap_log$tip_gap_hours > 0, na.rm = TRUE)
  # The assert really stops: hand it a row dated D.
  assert_trips <- tryCatch({ asof_assert_before(test_days[5], c(test_days[4], test_days[5]), "probe"); FALSE },
                           error = function(e) TRUE)

  # ------------------------------------------------ slot 8: poison test
  set.seed(ASOF_SEED)
  poison_days <- sort(sample(test_days[test_days > min(test_days)], ASOF_N_POISON))
  poison <- lapply(seq_along(poison_days), function(k) {
    D <- poison_days[k]
    pp <- asof_poison(pbox, D, ASOF_SEED + k)
    tp <- asof_poison(tbox26, D, ASOF_SEED + 100 + k)
    n_poisoned <- sum(pbox$.day >= D) + sum(tbox26$.day >= D)
    same <- identical(asof_snapshot(D, pp, tp, eng), snap[[as.character(D)]])
    list(day = format(D), rows_poisoned = n_poisoned, identical = same)
  })
  poison_pass <- all(vapply(poison, `[[`, logical(1), "identical"))
  cat(sprintf(">>> Poison test: %d of %d seeded days identical\n",
              sum(vapply(poison, `[[`, logical(1), "identical")), length(poison)))

  # --------------------------------------------- slot 8: truncation test
  pcut <- pbox[pbox$.day < ASOF_TRUNC_CUT, ]
  tcut <- tbox26[tbox26$.day < ASOF_TRUNC_CUT, ]
  trunc_days <- test_days[test_days <= ASOF_TRUNC_CUT]
  trunc_same <- vapply(trunc_days, function(D) identical(asof_snapshot(D, pcut, tcut, eng),
                                                          snap[[as.character(D)]]), logical(1))
  trunc_pass <- all(trunc_same)
  cat(sprintf(">>> Truncation test (cut %s): %d of %d days identical\n",
              format(ASOF_TRUNC_CUT), sum(trunc_same), length(trunc_same)))

  # ---------------------------------- slot 8: rolling window fixture (inline)
  fx <- asof_rolling_fixture(rmm$rolling_margin_game_predictions)
  cat(sprintf(">>> Rolling fixture: window_size=12 averages %d prior games (mean %.2f); window_size=11 averages %d\n",
              fx$as_coded_n_games, fx$as_coded_mean, fx$window11_n_games))

  # ----------------- second path for as-of: CACHE_PLAYER_BOX at a tempfile
  set.seed(ASOF_SEED + 1L)
  recheck_days <- sort(sample(test_days, min(30L, length(test_days))))
  recheck <- vapply(recheck_days, function(D) {
    s <- snap[[as.character(D)]]
    pin <- pbox[pbox$.day < D, setdiff(names(pbox), ".day")]
    tmp <- tempfile(fileext = ".rds"); saveRDS(pin, tmp)
    f <- eng$get_player_bpm_ratings
    e2 <- new.env(parent = globalenv()); e2$CACHE_PLAYER_BOX <- tmp
    environment(f) <- e2
    pr <- f()
    unlink(tmp)
    ro <- asof_appearance_roster(pin)
    teams <- sort(unique(ro$team_name)); raw <- numeric(length(teams))
    for (i in seq_along(teams)) raw[i] <- eng$compute_team_live_rating(teams[i], ro, pr, c(),
      tibble(team_name = character(), team_rapm = numeric()), tibble())$net_rating
    isTRUE(all.equal(setNames(round(raw - mean(raw), 2), teams), s$ratings, tolerance = 0))
  }, logical(1))

  # ------------------------------------------------ season-end, injury-less
  end_day <- max(tbox26$.day) + 1
  s_end <- asof_snapshot(end_day, pbox, tbox26, eng)
  repro$asof_season_end_appearance_no_injuries <- unname(s_end$ratings[repro$team])

  # ------------------------------------------------------ per-game features
  g$home_prior_games <- vapply(seq_len(nrow(g)), function(i) {
    v <- snap[[as.character(g$day[i])]]$prior_games[g$home_team[i]]; if (is.na(v)) 0L else as.integer(v) }, integer(1))
  g$away_prior_games <- vapply(seq_len(nrow(g)), function(i) {
    v <- snap[[as.character(g$day[i])]]$prior_games[g$away_team[i]]; if (is.na(v)) 0L else as.integer(v) }, integer(1))
  g$min_prior_games <- pmin(g$home_prior_games, g$away_prior_games)
  g$games_played_bin <- asof_bin(g$min_prior_games)
  g$dropped_cold_start <- g$min_prior_games == 0
  g$max_input_day <- as.Date(vapply(as.character(g$day), function(d) format(snap[[d]]$max_input_day), ""))
  pb_games <- unique(as.character(p26$game_id))
  g$prior_games_missing_player_box <- vapply(as.character(g$day), function(d) {
    sum(!snap[[d]]$prior_game_ids %in% pb_games) }, integer(1))
  g$stale <- g$prior_games_missing_player_box > 0
  g$asof_home_net <- vapply(seq_len(nrow(g)), function(i) unname(snap[[as.character(g$day[i])]]$ratings[g$home_name[i]]), numeric(1))
  g$asof_away_net <- vapply(seq_len(nrow(g)), function(i) unname(snap[[as.character(g$day[i])]]$ratings[g$away_name[i]]), numeric(1))
  g$hind_home_net <- unname(published_net[g$home_name]); g$hind_away_net <- unname(published_net[g$away_name])

  # Hindsight check against what was published (sigma 14, rounded as published).
  hind14 <- round(asof_prob(g$hind_home_net - g$hind_away_net, WNBA_HCA, WNBA_MARGIN_SIGMA), 4)
  hind_matches_published <- sum(abs(hind14 - g$published_home_win_prob) < 1e-9)

  # Rolling arms and the ledger baseline (whole 2026 team box, as the ledger does).
  box_roll <- tbox26[, setdiff(names(tbox26), ".day")]
  roll <- function(w, s) {
    r <- rmm$rolling_margin_game_predictions(box_roll, window_size = w, sigma = s, hca = WNBA_HCA)
    setNames(r$.pred_Win, as.character(r$game_id))
  }
  spine <- led$fl_spine_from_matchups(mj)
  rec <- led$pregame_records(spine)
  hfa <- led$league_home_advantage_log_odds(tbox_all, ASOF_SEASON - 1L)
  base <- led$baseline_home_record_probability(rec$home_wins, rec$home_losses, rec$away_wins,
                                               rec$away_losses, hfa)
  g$p_home_record <- unname(setNames(base, rec$game_id)[g$game_id])
  g$p_coin <- 0.5

  ledger <- jsonlite::fromJSON(paths[["ledger_json"]], simplifyVector = TRUE)$rows
  lb <- ledger[ledger$kind == "backtest", ]
  roll14 <- roll(ROLLING_WINDOW_SIZE, WNBA_MARGIN_SIGMA)
  in_l <- intersect(names(roll14), as.character(lb$game_id))
  roll_vs_ledger <- sum(abs(round(pmin(pmax(roll14[in_l], 0.001), 0.999), 4) -
                          lb$home_win_probability[match(in_l, lb$game_id)]) < 1e-9)
  base_vs_ledger <- {
    li <- match(g$game_id, as.character(ledger$game_id))
    ok <- !is.na(li)
    list(compared = sum(ok), equal = sum(abs(round(g$p_home_record[ok], 4) - ledger$baseline_home_record[li[ok]]) < 1e-9))
  }

  arm_probs <- function(sigma) {
    data.frame(
      p_asof = asof_prob(g$asof_home_net - g$asof_away_net, WNBA_HCA, sigma),
      p_hindsight = asof_prob(g$hind_home_net - g$hind_away_net, WNBA_HCA, sigma),
      p_rolling_as_coded = unname(roll(ROLLING_WINDOW_SIZE, sigma)[g$game_id]),
      p_rolling_true12 = unname(roll(ROLLING_WINDOW_SIZE - 1L, sigma)[g$game_id])
    )
  }
  ph <- arm_probs(sigma_refit); p14 <- arm_probs(WNBA_MARGIN_SIGMA)
  g <- cbind(g, ph)
  names(p14) <- paste0(names(p14), "_sigma14")
  g <- cbind(g, p14)

  # ------------------------------------------------------------ cold start
  kept <- g[!g$dropped_cold_start, ]
  na_after <- colSums(is.na(kept[, grepl("^p_", names(kept))]))
  if (any(na_after > 0)) {
    print(na_after)
    stop("An arm has no probability for a game that survived the cold-start rule; arms would not share games.")
  }
  dropped <- g[g$dropped_cold_start, ]
  cold <- list(
    fill_in_games = nrow(g), dropped = nrow(dropped), kept = nrow(kept),
    dropped_games = lapply(seq_len(nrow(dropped)), function(i) list(
      game_id = dropped$game_id[i], day = format(dropped$day[i]), home = dropped$home_team[i],
      away = dropped$away_team[i], home_prior = dropped$home_prior_games[i], away_prior = dropped$away_prior_games[i])),
    rolling_arm_drops_same_games = {
      r <- roll(ROLLING_WINDOW_SIZE, WNBA_MARGIN_SIGMA)
      setequal(g$game_id[!is.na(r[g$game_id])], kept$game_id)
    }
  )
  cat(sprintf(">>> Cold start: %d fill-in games, %d dropped, %d kept\n", nrow(g), nrow(dropped), nrow(kept)))

  audit <- list(
    reproduction = list(tolerance = ASOF_REPRO_TOL, max_abs_diff = repro_max, pass = repro_pass,
                        teams = repro,
                        note = paste("Rebuilt with the full production inputs (player box, active",
                                     "rosters, injury cache) through the unchanged engine functions.")),
    no_look_ahead = list(
      assert = list(all_days_max_input_before_D = assert_ok, assert_stops_on_row_dated_D = assert_trips,
                    tip_time_check_all_days = tip_ok, max_game_hours = ASOF_MAX_GAME_HOURS,
                    min_tip_gap_hours_after_allowance = min(snap_log$tip_gap_hours, na.rm = TRUE)),
      poison = list(days = poison, pass = poison_pass),
      truncation = list(cut = format(ASOF_TRUNC_CUT), days_compared = length(trunc_same),
                        days_identical = sum(trunc_same), pass = trunc_pass),
      rolling_fixture = fx,
      second_path_tempfile = list(days = length(recheck), identical = sum(recheck))
    ),
    snapshot_log = snap_log,
    fill_in_set = fill_check,
    hindsight_vs_published = list(games = nrow(g), equal_at_4dp_sigma14 = hind_matches_published),
    rolling_vs_ledger_backtest_rows = list(compared = length(in_l), equal_at_4dp = roll_vs_ledger),
    baseline_vs_ledger = base_vs_ledger,
    cold_start = cold,
    data_quality = dq,
    stale_rule = paste("A game is stale when any 2026 team-box game dated before its day is missing",
                       "from the player box (the player box ends", format(max(p26$.day)), ")."),
    input_md5_before = as.list(md5_in), input_mtime = as.list(mtime_in)
  )

  settings <- list(
    issue = "kailot-harris/front-office#321", seed = ASOF_SEED, n_boot = n_boot,
    skills = as.list(ASOF_SKILLS), source_commit = source_commit,
    input_root = "WNBA_ASOF_INPUT_ROOT (primary checkout; absolute path not recorded)",
    season = ASOF_SEASON, timezone = ASOF_TZ, hca = WNBA_HCA,
    sigma_headline = sigma_refit, sigma_headline_seasons = ASOF_SIGMA_SEASONS,
    sigma_headline_n_games = sum(!is.na(hist_margin)), sigma_by_season = as.list(sigma_by_season),
    sigma_published = WNBA_MARGIN_SIGMA, sigma_2019_2026_recomputed = sig_full,
    rolling_window_config = ROLLING_WINDOW_SIZE, logloss_clamp = ASOF_PROB_EPS,
    home_advantage_log_odds_2025 = hfa,
    pinned_hindsight = list(file = "cache/projected_wnba_standings.rds", md5 = unname(md5_in[["standings"]]),
                            net_rating = as.list(published_net)),
    scored = do_score
  )

  out_dir <- file.path(root, "docs", "research")
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  results <- list()

  if (do_score) {
    arms <- c("asof", "hindsight", "rolling_as_coded", "rolling_true12", "coin", "home_record")
    reg <- kept[kept$season_type == "regular", ]
    post <- kept[kept$season_type != "regular", ]
    subsets <- list(
      regular_overall = reg,
      regular_bin_1_5 = reg[reg$games_played_bin == "1-5", ],
      regular_bin_6_15 = reg[reg$games_played_bin == "6-15", ],
      regular_bin_16_plus = reg[reg$games_played_bin == "16+", ],
      regular_not_stale = reg[!reg$stale, ],
      regular_stale = reg[reg$stale, ],
      postseason = post,
      all_games = kept
    )
    results$headline_sigma <- lapply(subsets, asof_score_subset, arms = arms, ref = "asof",
                                     n_boot = n_boot, seed = ASOF_SEED)
    s14 <- function(df) {
      d <- df
      for (a in c("asof", "hindsight", "rolling_as_coded", "rolling_true12")) d[[paste0("p_", a)]] <- d[[paste0("p_", a, "_sigma14")]]
      d
    }
    results$sensitivity_sigma14 <- lapply(subsets[c("regular_overall", "regular_bin_1_5", "regular_bin_6_15",
                                                    "regular_bin_16_plus", "postseason")],
                                          function(df) asof_score_subset(s14(df), arms = arms, ref = "asof",
                                                                         n_boot = n_boot, seed = ASOF_SEED))
    results$calibration_fifths_regular <- setNames(lapply(setdiff(arms, "coin"), function(a)
      asof_calibration_fifths(reg, a)), setdiff(arms, "coin"))
    # Second derivation of the headline Brier and log-loss: straight from the CSV columns.
    results$second_derivation_regular <- lapply(setNames(arms, arms), function(a) {
      p <- reg[[paste0("p_", a)]]
      list(brier = sum((reg$y - p)^2) / nrow(reg),
           logloss = -sum(ifelse(reg$y == 1, log(pmax(p, ASOF_PROB_EPS)), log(pmax(1 - p, ASOF_PROB_EPS)))) / nrow(reg))
    })
    results$home_win_rate <- list(regular = list(n = nrow(reg), home_wins = sum(reg$y)),
                                  postseason = list(n = nrow(post), home_wins = sum(post$y)))
  }

  # ------------------------------------------------------------- write out
  csv <- g
  csv$day <- format(csv$day); csv$game_date <- format(csv$game_date); csv$max_input_day <- format(csv$max_input_day)
  csv$y <- NULL; csv$home_won <- g$y
  if (do_score) {
    write.csv(csv, file.path(out_dir, "asof_rating_backtest_games.csv"), row.names = FALSE, na = "")
  }
  md5_after <- tools::md5sum(paths); names(md5_after) <- names(paths)
  audit$inputs_unchanged_during_run <- identical(unname(md5_after), unname(md5_in))
  settings$runtime_minutes <- round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 2)
  out <- list(settings = settings, audit = audit, results = results)
  json_path <- file.path(out_dir, if (do_score) "asof_rating_backtest_results.json" else "asof_rating_backtest_checks_only.json")
  if (do_score) {
    writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), json_path)
  } else {
    json_path <- file.path(Sys.getenv("WNBA_ASOF_CHECKS_DIR", tempdir()), "asof_rating_backtest_checks_only.json")
    writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), json_path)
  }
  cat(sprintf(">>> Wrote %s (%.2f min)\n", json_path, settings$runtime_minutes))
  invisible(out)
}

#' Rolling-window fixture: one team (A, always home) with margins 1..16 against
#' B. For A's 15th game, strictly-prior games are 1..14. A true 12-game window is
#' games 3..14 (mean 8.5); 13 games is 2..14 (mean 8). B's margins are the
#' negatives, so predicted margin = 2 * roll_A + hca; with hca = 0 and sigma = 14,
#' roll_A = qnorm(p) * 14 / 2.
asof_rolling_fixture <- function(rolling_fn) {
  n <- 16L
  dates <- as.Date("2030-06-01") + 0:(n - 1)
  m <- 1:n
  box <- data.frame(
    game_id = rep(sprintf("G%02d", 1:n), each = 2), season = 2030L,
    game_date = rep(dates, each = 2),
    team_short_display_name = rep(c("A", "B"), n),
    opponent_team_short_display_name = rep(c("B", "A"), n),
    team_home_away = rep(c("home", "away"), n),
    team_score = as.vector(rbind(100 + m, 100)), opponent_team_score = as.vector(rbind(100, 100 + m)),
    team_winner = rep(c(TRUE, FALSE), n), stringsAsFactors = FALSE)
  roll_a <- function(w) {
    r <- rolling_fn(box, window_size = w, sigma = 14, hca = 0)
    p <- setNames(r$.pred_Win, r$game_id)
    qnorm(p) * 14 / 2
  }
  r12 <- roll_a(12); r11 <- roll_a(11)
  # Which k-game mean of the games immediately before game 15 equals the value?
  n_games_for <- function(v) { k <- which(vapply(1:14, function(k) isTRUE(all.equal(mean(m[(15 - k):14]), v)), logical(1))); if (length(k)) k[1] else NA_integer_ }
  list(
    games_scored = length(r12), first_game_dropped = !"G01" %in% names(r12),
    game2_uses_game1_only = isTRUE(all.equal(unname(r12["G02"]), 1)),
    as_coded_window_size = 12L, as_coded_mean = unname(r12["G15"]),
    as_coded_n_games = n_games_for(unname(r12["G15"])),
    true12_mean_expected = mean(m[3:14]),
    window11_mean = unname(r11["G15"]), window11_n_games = n_games_for(unname(r11["G15"]))
  )
}

if (sys.nframe() == 0L) {
  asof_main()
}
