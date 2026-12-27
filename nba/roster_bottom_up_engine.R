# ==============================================================================
# Bottom-Up Player-Composed NBA H2H Prediction & Standings Engine
# ==============================================================================

# This file's own directory, derived rather than hardcoded. A hardcoded
# PROJECT_DIR plus setwd() ran ahead of config.R's worktree-safe derivation, so
# from a git worktree this stage silently relocated into the main checkout and
# read that tree's config, caches and siblings. Siblings below are sourced by
# absolute path; `local = TRUE` is a no-op under run_stage() (which sources
# stages into the global environment) and lets a test load this file into a
# throwaway environment. The block is identical in every stage entrypoint and
# tests/test_stage_bootstrap.R asserts that.
.THIS_DIR <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  ofile <- NULL
  for (fr in sys.frames()) {
    cand <- tryCatch(get("ofile", envir = fr, inherits = FALSE), error = function(e) NULL)
    if (is.character(cand) && length(cand) == 1L && nzchar(cand)) ofile <- cand
  }
  base <- if (!is.null(ofile)) dirname(ofile)
          else if (length(f) == 1L && nzchar(f)) dirname(f)
          else getwd()
  normalizePath(base, winslash = "/", mustWork = FALSE)
})

suppressPackageStartupMessages({
  library(tidyverse)
})

source(file.path(.THIS_DIR, "config.R"), local = TRUE)

# Ensure cache paths exist
if (!exists("CACHE_DIR")) CACHE_DIR <- file.path(PROJECT_DIR, "cache")
if (!exists("CACHE_INJURY_DATA")) CACHE_INJURY_DATA <- file.path(CACHE_DIR, "injury_data_cache.rds")

# ------------------------------------------------------------------------------
# 1. Compute Historical Player Impact (Empirically Centered BPM)
# ------------------------------------------------------------------------------
# This season's regular-season games between two NBA teams, played before `as_of`.
# Anything wrong with the file stops the stage: the pipeline then keeps the last
# good ratings, instead of the forecasts flipping between two methods.
IN_SEASON_BOX_COLS <- c("game_id", "season", "season_type", "game_date", "athlete_id",
                        "athlete_display_name", "team_abbreviation", "opponent_team_abbreviation",
                        "minutes", "points", "rebounds", "assists", "steals", "blocks",
                        "turnovers", "plus_minus")
IN_SEASON_MAX_GAP_DAYS <- 10

.add_in_season_box <- function(past, as_of) {
  as_of <- as.Date(as_of)
  if (length(as_of) != 1L || is.na(as_of)) stop("In-season ratings need one forecast date.")
  if (any(past$season >= CURRENT_SEASON, na.rm = TRUE)) {
    stop("The past-seasons box file already holds this season; its games would count twice.")
  }
  # Games are due from about 1 November; after 10 April a file that stopped growing is normal.
  due_from <- as.Date(sprintf("%d-11-01", CURRENT_SEASON - 1L))
  due_to   <- as.Date(sprintf("%d-04-10", CURRENT_SEASON))
  no_games <- function() {
    message("[RATINGS] No games of this season before ", as_of, "; using past seasons only.")
    past
  }

  path <- CACHE_MATCHUPS_PLAYER_BOX(CURRENT_SEASON)
  if (!file.exists(path)) {
    if (as_of < due_from) return(no_games())
    stop("This season's player box file is missing: ", basename(path))
  }
  box <- tryCatch(as.data.frame(readRDS(path)), error = function(e) {
    stop("This season's player box file cannot be read: ", conditionMessage(e), call. = FALSE)
  })
  absent <- setdiff(IN_SEASON_BOX_COLS, names(box))
  if (length(absent)) stop("This season's player box file lacks: ", paste(absent, collapse = ", "))
  if (anyNA(box$season) || any(box$season != CURRENT_SEASON)) {
    stop("This season's player box file holds rows from another season.")
  }

  # All-Star and exhibition sides are filed as regular season, so check both teams.
  hp <- new.env(parent = globalenv())
  sys.source(file.path(.THIS_DIR, "R", "hot_players.R"), envir = hp)
  box$game_date <- as.Date(box$game_date)
  box <- box[which(box$season_type == 2L & box$game_date < as_of &
                     box$team_abbreviation %in% hp$HP_NBA_TEAMS &
                     box$opponent_team_abbreviation %in% hp$HP_NBA_TEAMS),
             IN_SEASON_BOX_COLS, drop = FALSE]
  if (anyDuplicated(box[, c("game_id", "athlete_id")])) {
    stop("This season's player box file lists a player twice in one game.")
  }
  last_day <- if (nrow(box)) max(box$game_date) else due_from
  behind <- as.integer(as_of - last_day)
  if (as_of <= due_to && behind > IN_SEASON_MAX_GAP_DAYS) {
    stop(sprintf("This season's player box file is %d days behind the forecast date.", behind))
  }
  if (!nrow(box)) return(no_games())
  bind_rows(past, box)
}

# 1. Compute Ground-Truth Player Impact (Box Creation + Empirical Plus-Minus Fusion)
# in_season: add this season's games before `as_of` (NBA_analytics#637, config.R).
get_player_bpm_ratings <- function(in_season = nba_in_season_ratings_active(),
                                   as_of = nba_forecast_today(),
                                   in_season_weight = NBA_IN_SEASON_RATINGS_WEIGHT) {
  if (!file.exists(CACHE_PLAYER_BOX)) stop("Player box cache missing.")
  
  player_box <- readRDS(CACHE_PLAYER_BOX)
  # Appended last, so a player's name comes from the newest row.
  if (isTRUE(in_season)) player_box <- .add_in_season_box(player_box, as_of)
  
  # Clean numeric plus_minus from raw game logs
  player_clean <- player_box |>
    filter(minutes > 8) |>
    mutate(
      pm_numeric = suppressWarnings(as.numeric(plus_minus)),
      pm_numeric = coalesce(pm_numeric, 0.0),
      weight     = if_else(season >= 2025, 1.5, 1.0)
    )
  if (isTRUE(in_season)) {
    player_clean$weight[player_clean$season == CURRENT_SEASON] <- in_season_weight
  }
  
  # Aggregate across all games
  raw_stats <- player_clean |>
    group_by(athlete_id) |>
    summarise(
      player_name  = last(athlete_display_name),
      games_played = n(),
      total_min    = sum(minutes, na.rm = TRUE),
      avg_min      = mean(minutes, na.rm = TRUE),
      
      # Per-36 Box Score Creation
      pts36 = sum(points * weight, na.rm = TRUE) / sum(minutes * weight, na.rm = TRUE) * 36,
      reb36 = sum(rebounds * weight, na.rm = TRUE) / sum(minutes * weight, na.rm = TRUE) * 36,
      ast36 = sum(assists * weight, na.rm = TRUE) / sum(minutes * weight, na.rm = TRUE) * 36,
      stl36 = sum(steals * weight, na.rm = TRUE) / sum(minutes * weight, na.rm = TRUE) * 36,
      blk36 = sum(blocks * weight, na.rm = TRUE) / sum(minutes * weight, na.rm = TRUE) * 36,
      tov36 = sum(turnovers * weight, na.rm = TRUE) / sum(minutes * weight, na.rm = TRUE) * 36,
      
      # Ground-Truth Empirical On-Court Net Differential per 36
      empirical_pm36 = sum(pm_numeric * weight, na.rm = TRUE) / sum(minutes * weight, na.rm = TRUE) * 36,
      .groups = "drop"
    ) |>
    filter(total_min >= 200) |>
    mutate(
      # Standard Box Creation component
      box_score = 0.55 * pts36 + 0.60 * reb36 + 1.10 * ast36 + 1.40 * stl36 + 1.20 * blk36 - 1.25 * tov36
    )
  
  # Center both metrics at league average (0.00)
  box_mu <- sum(raw_stats$box_score * raw_stats$total_min) / sum(raw_stats$total_min)
  pm_mu  <- sum(raw_stats$empirical_pm36 * raw_stats$total_min) / sum(raw_stats$total_min)
  
  ratings <- raw_stats |>
    mutate(
      centered_box = box_score - box_mu,
      raw_centered_pm = empirical_pm36 - pm_mu,
      
      # Empirical Bayes Sample-Size Shrinkage:
      # Players with fewer minutes regress toward 0.0, preventing small-sample blowout distortion
      shrinkage_weight = total_min / (total_min + 500),
      centered_pm = raw_centered_pm * shrinkage_weight,
      
      # 50/50 Objective Fusion
      bpm = round(pmax(-5.0, pmin(12.0, 0.50 * centered_box + 0.50 * centered_pm)), 2)
    ) |>
    select(athlete_id, player_name, games_played, total_min, avg_min, bpm)
  
  return(ratings)
}

# ------------------------------------------------------------------------------
# 2. Build Dynamic Team Net Rating from 240-Minute Rotation
# ------------------------------------------------------------------------------
.norm_player_name <- function(x) {
  s <- as.character(x)
  tr <- suppressWarnings(iconv(s, to = "ASCII//TRANSLIT"))
  s <- ifelse(is.na(tr), s, tr)
  gsub(" +", " ", trimws(tolower(gsub("[^A-Za-z0-9 ]", "", s))))
}

compute_team_live_rating <- function(team, active_rosters, player_ratings, injury_df = tibble()) {
  team_players <- active_rosters |>
    filter(team_name == team)
  
  if (nrow(team_players) == 0) return(list(net_rating = 0.0, rotation = tibble()))
  
  # Primary Join on athlete_id, Secondary Fallback on player_name
  roster_rated <- team_players |>
    left_join(player_ratings |> select(athlete_id, bpm, hist_avg_min = avg_min), 
              by = c("player_id" = "athlete_id"))
  
  # Fallback fill for any players matching by name
  unmatched_idx <- which(is.na(roster_rated$bpm))
  if (length(unmatched_idx) > 0) {
    name_lookup <- player_ratings |> select(player_name, bpm_name = bpm, min_name = avg_min)
    roster_rated[unmatched_idx, ] <- roster_rated[unmatched_idx, ] |>
      left_join(name_lookup, by = "player_name") |>
      mutate(
        bpm = coalesce(bpm, bpm_name),
        hist_avg_min = coalesce(hist_avg_min, min_name)
      ) |>
      select(-bpm_name, -min_name)
  }
  
  # Replacement level prior (-2.0 BPM) for rookies/incoming players
  roster_rated <- roster_rated |>
    mutate(
      bpm = coalesce(bpm, -2.0),
      hist_avg_min = coalesce(hist_avg_min, 15.0)
    )
  
  # Adjust minutes for real-time injury status (match player_id first,
  # falling back to normalized player_name only when player_id is NA or unmatched)
  if (nrow(injury_df) > 0) {
    inj_team <- injury_df |> filter(team_name == team)
    if (nrow(inj_team) > 0) {
      sev_rank <- match(inj_team$status, c("Questionable", "Doubtful", "Out"), nomatch = 0L)
      inj_team <- inj_team |>
        mutate(
          .inj_sev = sev_rank,
          .inj_pid = if ("player_id" %in% names(inj_team)) {
            pid <- trimws(as.character(player_id))
            ifelse(is.na(pid) | !nzchar(pid), NA_character_, pid)
          } else {
            rep(NA_character_, n())
          },
          .inj_norm = .norm_player_name(player_name)
        ) |>
        arrange(desc(.inj_sev))

      roster_pid <- if ("player_id" %in% names(roster_rated)) {
        pid <- trimws(as.character(roster_rated$player_id))
        ifelse(is.na(pid) | !nzchar(pid), NA_character_, pid)
      } else {
        rep(NA_character_, nrow(roster_rated))
      }
      roster_norm <- .norm_player_name(roster_rated$player_name)

      matched_status <- rep(NA_character_, nrow(roster_rated))
      matched_inj_pids <- character(0)

      # 1. Primary match on player_id
      inj_by_id <- inj_team |>
        filter(!is.na(.inj_pid)) |>
        distinct(.inj_pid, .keep_all = TRUE)
      if (nrow(inj_by_id) > 0) {
        id_hit <- match(roster_pid, inj_by_id$.inj_pid)
        has_id_hit <- !is.na(roster_pid) & !is.na(id_hit)
        matched_status[has_id_hit] <- inj_by_id$status[id_hit[has_id_hit]]
        matched_inj_pids <- unique(inj_by_id$.inj_pid[id_hit[has_id_hit]])
      }

      # 2. Fallback on normalized player_name only for rows still unmatched,
      #    using injury entries whose player_id is NA or unmatched on player_id
      unmatched_rows <- which(is.na(matched_status))
      if (length(unmatched_rows) > 0) {
        inj_fallback <- inj_team |>
          filter(is.na(.inj_pid) | !(.inj_pid %in% matched_inj_pids)) |>
          filter(nzchar(.inj_norm)) |>
          distinct(.inj_norm, .keep_all = TRUE)
        if (nrow(inj_fallback) > 0) {
          nm_hit <- match(roster_norm[unmatched_rows], inj_fallback$.inj_norm)
          has_nm_hit <- !is.na(nm_hit)
          matched_status[unmatched_rows[has_nm_hit]] <- inj_fallback$status[nm_hit[has_nm_hit]]
        }
      }

      roster_rated <- roster_rated |>
        mutate(
          status = matched_status,
          hist_avg_min = case_when(
            status == "Out"          ~ 0.0,
            status == "Doubtful"     ~ hist_avg_min * 0.25,
            status == "Questionable" ~ hist_avg_min * 0.50,
            TRUE                     ~ hist_avg_min
          )
        ) |>
        select(-status)
    }
  }
  
  # Select top 9 rotation players
  active_rotation <- roster_rated |>
    arrange(desc(hist_avg_min * (bpm + 5.5))) |>
    slice_head(n = 9)
  
  tot_proj_min <- sum(active_rotation$hist_avg_min)
  if (tot_proj_min <= 0) tot_proj_min <- 240
  
  # Proportionally allocate the 240 regulation minutes
  active_rotation <- active_rotation |>
    mutate(allocated_min = (hist_avg_min / tot_proj_min) * 240)
  
  # Team Net Rating (5 on floor * minutes-weighted BPM)
  # Bounded to historical NBA extremes (-10.5 to +11.5)
  raw_team_nrtg <- sum(active_rotation$bpm * (active_rotation$allocated_min / 240)) * 5.0
  team_nrtg <- round(pmax(-10.5, pmin(14.0, raw_team_nrtg)), 2)
  
  list(
    net_rating = round(team_nrtg, 2),
    rotation   = active_rotation |> select(player_name, position, bpm, allocated_min)
  )
}

# ------------------------------------------------------------------------------
# 3. Single Head-to-Head Matchup Evaluator
# ------------------------------------------------------------------------------
predict_live_matchup <- function(home_team, away_team, active_rosters, player_ratings, injury_df = tibble()) {
  h_res <- compute_team_live_rating(home_team, active_rosters, player_ratings, injury_df)
  a_res <- compute_team_live_rating(away_team, active_rosters, player_ratings, injury_df)
  
  hca <- 2.40 # Standard NBA Home Court Advantage
  expected_margin <- (h_res$net_rating - a_res$net_rating) + hca
  
  home_prob <- pnorm(expected_margin / (if (exists("MARGIN_SIGMA")) MARGIN_SIGMA else 11.8))
  fair_spread <- -round(expected_margin, 1)
  
  fair_home_ml <- if_else(home_prob >= 0.50,
                          round(-100 * home_prob / (1 - home_prob)),
                          round(100 * (1 - home_prob) / home_prob))
  
  tibble(
    Matchup         = paste(away_team, "@", home_team),
    Home_Team       = home_team,
    Away_Team       = away_team,
    Home_Rating     = h_res$net_rating,
    Away_Rating     = a_res$net_rating,
    Proj_Margin     = round(expected_margin, 1),
    Fair_Spread     = fair_spread,
    Home_Win_Prob   = round(home_prob, 3),
    Fair_Home_ML    = fair_home_ml
  )
}

# ------------------------------------------------------------------------------
# 4. Full 30-Team Calibrated Schedule Simulation Matrix (Zero-Sum)
# ------------------------------------------------------------------------------
project_all_30_teams <- function() {
  cat("\n==================================================================\n")
  cat("     ALL-30 NBA TEAMS: ZERO-SUM 82-GAME SCHEDULE SIMULATION       \n")
  cat("==================================================================\n\n")
  
  roster_file <- file.path(CACHE_DIR, "active_rosters_cache.rds")
  if (!file.exists(roster_file)) stop("Run sync_rosters.R first.")
  
  active_rosters <- readRDS(roster_file)
  player_ratings <- get_player_bpm_ratings()
  
  all_teams <- sort(unique(active_rosters$team_name))
  n_teams <- length(all_teams)
  
  raw_ratings <- numeric(n_teams)
  top_stars   <- character(n_teams)
  
  for (idx in seq_along(all_teams)) {
    t <- all_teams[idx]
    res <- compute_team_live_rating(t, active_rosters, player_ratings)
    raw_ratings[idx] <- res$net_rating
    
    stars <- res$rotation |>
      arrange(desc(bpm)) |>
      slice_head(n = 3) |>
      pull(player_name) |>
      paste(collapse = ", ")
    top_stars[idx] <- stars
  }
  
  # Center League Net Ratings at Exactly 0.00
  league_mu <- mean(raw_ratings)
  true_net_ratings <- round(raw_ratings - league_mu, 2)
  
  team_df <- tibble(
    Team        = all_teams,
    True_NRtg   = true_net_ratings,
    Top_Stars   = top_stars
  )
  
  # Round-Robin Schedule Simulation Matrix (41 Home, 41 Away)
  hca <- 2.40
  sigma <- if (exists("MARGIN_SIGMA")) MARGIN_SIGMA else 11.8
  games_per_opponent <- 82 / (n_teams - 1)
  
  expected_wins <- numeric(n_teams)
  
  for (i in seq_along(all_teams)) {
    team_i_wins <- 0
    for (j in seq_along(all_teams)) {
      if (i == j) next
      margin_home <- (true_net_ratings[i] - true_net_ratings[j]) + hca
      p_win_home  <- pnorm(margin_home / sigma)
      
      margin_away <- (true_net_ratings[i] - true_net_ratings[j]) - hca
      p_win_away  <- pnorm(margin_away / sigma)
      
      team_i_wins <- team_i_wins + (0.5 * p_win_home + 0.5 * p_win_away) * games_per_opponent
    }
    expected_wins[i] <- round(team_i_wins, 1)
  }
  
  team_df <- team_df |>
    mutate(
      Proj_Wins   = expected_wins,
      Proj_Losses = round(82 - Proj_Wins, 1),
      Win_Pct     = paste0(round((Proj_Wins / 82) * 100, 1), "%")
    ) |>
    arrange(desc(Proj_Wins)) |>
    mutate(Rank = row_number()) |>
    select(Rank, Team, Net_Rating = True_NRtg, Proj_Wins, Proj_Losses, Win_Pct, Top_Core_Players = Top_Stars)
  
  print(knitr::kable(team_df, format = "simple"))
  
  cat(sprintf("\n[AUDIT] Total League Wins: %.1f / 1230.0 (League Average: %.1f wins)\n",
              sum(team_df$Proj_Wins), mean(team_df$Proj_Wins)))
  
  saveRDS(team_df, file.path(CACHE_DIR, "projected_30_team_standings.rds"))
  cat(sprintf("[CACHE] Standings saved to: %s\n\n", file.path(CACHE_DIR, "projected_30_team_standings.rds")))
  
  return(team_df)
}

# ------------------------------------------------------------------------------
# 5. Universal Point Spread & Win Probability Query Tool
# ------------------------------------------------------------------------------
get_fair_spread <- function(home_team, away_team) {
  standings_file <- file.path(CACHE_DIR, "projected_30_team_standings.rds")
  if (!file.exists(standings_file)) project_all_30_teams()
  
  standings <- readRDS(standings_file)
  
  h_row <- standings |> filter(Team == home_team)
  a_row <- standings |> filter(Team == away_team)
  
  if (nrow(h_row) == 0 || nrow(a_row) == 0) {
    stop("Team not found. Please verify spelling against active rosters.")
  }
  
  hca <- 2.40
  margin <- (h_row$Net_Rating - a_row$Net_Rating) + hca
  spread <- -round(margin, 1)
  win_prob <- round(pnorm(margin / (if (exists("MARGIN_SIGMA")) MARGIN_SIGMA else 11.8)), 3)
  
  cat(sprintf("\n🏀 MATCHUP: %s (Away) @ %s (Home)\n", away_team, home_team))
  cat(sprintf("   ► %s Rating: %+0.2f | %s Rating: %+0.2f\n", home_team, h_row$Net_Rating, away_team, a_row$Net_Rating))
  cat(sprintf("   ► Projected Margin: %+0.1f points to %s\n", margin, home_team))
  cat(sprintf("   ► Fair Vegas Spread: %s %s%0.1f\n", home_team, ifelse(spread > 0, "+", ""), spread))
  cat(sprintf("   ► Fair Win Probability: %s %.1f%% | %s %.1f%%\n\n",
              home_team, win_prob * 100, away_team, (1 - win_prob) * 100))
}


# Set NBA_SKIP_STAGE_AUTORUN=1 to source this file for its definitions alone;
# run_full_pipeline.R relies on this call, so it stays on by default.
if (!nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN"))) {
  project_all_30_teams()
}
