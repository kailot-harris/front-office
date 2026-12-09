# ==============================================================================
# mlb_series_simulator.R
# Phase 1 / Sprint 1: Interactive Playoff Series Matchup Simulator Engine
# Path: mlb_series_simulator.R
#
# Incorporates starting pitcher rotation scheduling (Game 1 Ace vs Ace, SP2, SP3, SP4),
# bullpen leverage fatigue modeling, tactical mismatch adjustments, and
# 10,000 Monte Carlo series iterations per pairing across Best-of-3, Best-of-5,
# and Best-of-7 formats.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(jsonlite)
  library(tibble)
})

if (!exists("PROJECT_DIR", inherits = FALSE)) {
  PROJECT_DIR <- if (exists("MLB_ROOT_DIR", inherits = FALSE)) MLB_ROOT_DIR else getwd()
}
if (dir.exists(PROJECT_DIR)) setwd(PROJECT_DIR)

source("logging_utils.R")
source("config.R")
.LOG_SCRIPT <- "mlb_series_simulator.R"

round_or_na <- function(x, digits = 2) {
  if (is.null(x) || length(x) == 0 || is.na(x)) NA_real_ else round(as.numeric(x), digits)
}

message(">>> [SERIES SIM] Initializing MLB Playoff Series Simulator Engine...")

#' Build 30-Team Playoff Profiles (Rotations, Lineups, Bullpen, Tactical Ratings)
build_mlb_playoff_profiles <- function(teams_df, players_df, post_ops) {
  profiles <- list()
  
  bullpen_lookup <- list()
  if (!is.null(post_ops$bullpen_status)) {
    for (b in seq_len(nrow(post_ops$bullpen_status))) {
      row <- post_ops$bullpen_status[b, ]
      bullpen_lookup[[row$team]] <- row
    }
  }
  
  # Aggregate empirical team defense and catcher framing from FanGraphs fielding data
  defense_lookup <- list()
  fg_file <- cache_path("stats_sync", "fg_batters.rds", create = FALSE)
  if (!file.exists(fg_file)) {
    alt_file <- file.path(PROJECT_DIR, "..", "MLB Analytics", "cache", "stats_sync", "fg_batters.rds")
    if (file.exists(alt_file)) {
      fg_file <- alt_file
    } else if (file.exists("cache/stats_sync/fg_batters.rds")) {
      fg_file <- "cache/stats_sync/fg_batters.rds"
    }
  }
  
  if (file.exists(fg_file)) {
    fg_df <- readRDS(fg_file)
    field_col <- if ("Defense" %in% names(fg_df)) "Defense" else "Fielding"
    framing_col <- if ("CFraming" %in% names(fg_df)) "CFraming" else NULL
    
    recode_tms <- c(
      "KCR" = "KC", "SDP" = "SD", "SFG" = "SF", "TBR" = "TB", "WSN" = "WSH",
      "OAK" = "ATH", "CWS" = "CHW"
    )
    raw_tm <- as.character(fg_df$team_name)
    clean_tm <- ifelse(raw_tm %in% names(recode_tms), recode_tms[raw_tm], raw_tm)
    
    team_def_df <- fg_df %>%
      mutate(team_code = clean_tm) %>%
      filter(!is.na(team_code), team_code %in% teams_df$team) %>%
      group_by(team_code) %>%
      summarize(
        team_defense = sum(.data[[field_col]], na.rm = TRUE),
        catcher_framing = if (!is.null(framing_col)) sum(.data[[framing_col]], na.rm = TRUE) else 0,
        .groups = "drop"
      ) %>%
      mutate(
        team_defense_percentile = percent_rank(team_defense) * 100,
        catcher_framing_percentile = percent_rank(catcher_framing) * 100,
        def_composite = round(0.65 * team_defense_percentile + 0.35 * catcher_framing_percentile)
      )
    
    for (d in seq_len(nrow(team_def_df))) {
      defense_lookup[[team_def_df$team_code[d]]] <- team_def_df$def_composite[d]
    }
  }
  
  for (i in seq_len(nrow(teams_df))) {
    tm_row <- teams_df[i, ]
    tm_code <- tm_row$team
    
    # Extract players for this team
    tm_players <- players_df %>% filter(team == tm_code)
    
    # Split Pitchers and Batters
    pitchers <- tm_players %>% filter(player_type == "Pitcher")
    batters <- tm_players %>% filter(player_type == "Batter")
    
    # Sort Pitchers by rGS (stat3_val) descending, then proj_workload (NAs last)
    pitchers_sorted <- pitchers %>% 
      arrange(is.na(stat3_val), desc(stat3_val), is.na(proj_workload), desc(proj_workload))
    
    # Designate Top 4 Starters
    sp_count <- min(4, nrow(pitchers_sorted))
    starters <- head(pitchers_sorted, sp_count)
    starters_list <- list()
    sp_roles <- c("SP1 (Ace)", "SP2 (Mid-Rotation)", "SP3", "SP4")
    
    for (s in seq_len(sp_count)) {
      p <- starters[s, ]
      starters_list[[s]] <- list(
        playerId   = p$player_id,
        mlbamId    = p$mlbam_id,
        playerName = p$player_name,
        rGS        = round_or_na(p$stat3_val, 1),
        projEra    = round_or_na(p$stat2_pooled, 2),
        xFip       = round_or_na(p$stat1_pooled, 2),
        kPct       = round_or_na(p$k_pct_pooled, 1),
        bbPct      = round_or_na(p$bb_pct_pooled, 1),
        role       = sp_roles[s]
      )
    }
    
    # Fill remaining SP slots if fewer than 4 exist
    if (sp_count < 4) {
      for (s in (sp_count + 1):4) {
        starters_list[[s]] <- list(
          playerId   = paste0("SP_", tm_code, "_", s),
          mlbamId    = "000000",
          playerName = paste0(tm_code, " Depth Starter ", s),
          rGS        = 48.0,
          projEra    = 4.25,
          xFip       = 4.30,
          kPct       = 19.5,
          bbPct      = 8.2,
          role       = sp_roles[s]
        )
      }
    }
    
    # Designate Relievers (next 4 pitchers or lowest xFIP)
    relievers_pool <- if (nrow(pitchers_sorted) > 4) tail(pitchers_sorted, -4) else pitchers_sorted
    relievers_sorted <- relievers_pool %>% arrange(is.na(stat1_pooled), stat1_pooled)
    rel_count <- min(4, nrow(relievers_sorted))
    relievers_list <- list()
    rel_roles <- c("Closer (High-LI)", "Setup Arm", "Bridge Reliever", "Middle Reliever")
    
    for (r in seq_len(rel_count)) {
      p <- relievers_sorted[r, ]
      relievers_list[[r]] <- list(
        playerId   = p$player_id,
        playerName = p$player_name,
        projEra    = round_or_na(p$stat2_pooled, 2),
        xFip       = round_or_na(p$stat1_pooled, 2),
        kPct       = round_or_na(p$k_pct_pooled, 1),
        role       = rel_roles[r]
      )
    }
    
    # Fill remaining relievers if fewer than 4
    if (rel_count < 4) {
      for (r in (rel_count + 1):4) {
        relievers_list[[r]] <- list(
          playerId   = paste0("RP_", tm_code, "_", r),
          playerName = paste0(tm_code, " Relief Arm ", r),
          projEra    = 3.90,
          xFip       = 3.95,
          kPct       = 22.0,
          role       = rel_roles[r]
        )
      }
    }
    
    # Designate Lineup Core (Top 9 Batters by wOBA)
    batters_sorted <- batters %>% arrange(is.na(stat1_raw), desc(stat1_raw))
    lineup_count <- min(9, nrow(batters_sorted))
    lineup_list <- list()
    
    for (b in seq_len(lineup_count)) {
      p <- batters_sorted[b, ]
      lineup_list[[b]] <- list(
        playerId   = p$player_id,
        playerName = p$player_name,
        wOBA       = round_or_na(p$stat1_raw, 3),
        iso        = round_or_na(p$stat2_raw, 3),
        obp        = round_or_na(p$stat3_val, 3),
        hr         = round_or_na(p$count1_val, 0),
        kPct       = round_or_na(p$k_pct_pooled, 1),
        bbPct      = round_or_na(p$bb_pct_pooled, 1),
        slot       = paste0("Lineup #", b)
      )
    }
    
    # Fill remaining lineup slots if fewer than 9
    if (lineup_count < 9) {
      for (b in (lineup_count + 1):9) {
        lineup_list[[b]] <- list(
          playerId   = paste0("B_", tm_code, "_", b),
          playerName = paste0(tm_code, " Regular #", b),
          wOBA       = 0.305,
          iso        = 0.140,
          obp        = 0.310,
          hr         = 12,
          kPct       = 22.5,
          bbPct      = 7.0,
          slot       = paste0("Lineup #", b)
        )
      }
    }
    
    # Base Elo & Projected Wins
    base_elo <- round_or_na(tm_row$variant_bottom_up_mean_wins * 2.8 + 1250, 1)
    if (!is.null(bullpen_lookup[[tm_code]]) && !is.na(bullpen_lookup[[tm_code]]$elo_rating)) {
      base_elo <- round(bullpen_lookup[[tm_code]]$elo_rating, 1)
    }
    
    # Extract raw team metrics for empirical cross-team percent_rank() tactical ratings
    rgs_vals <- sapply(starters_list, function(x) as.numeric(x$rGS))
    mean_rgs <- if (all(is.na(rgs_vals))) NA_real_ else mean(rgs_vals, na.rm = TRUE)
    
    bp_data <- bullpen_lookup[[tm_code]]
    bp_raw <- if (!is.null(bp_data) && !is.na(bp_data$bullpen_vulnerability) && !is.na(bp_data$avg_bullpen_fatigue)) {
      -(bp_data$bullpen_vulnerability * 0.55 + bp_data$avg_bullpen_fatigue * 0.25)
    } else {
      NA_real_
    }
    
    iso_vals <- sapply(lineup_list, function(x) as.numeric(x$iso))
    mean_iso <- if (all(is.na(iso_vals))) NA_real_ else mean(iso_vals, na.rm = TRUE)
    
    k_vals <- sapply(lineup_list, function(x) as.numeric(x$kPct))
    mean_k <- if (all(is.na(k_vals))) NA_real_ else mean(k_vals, na.rm = TRUE)
    
    # Defensive Efficiency & Catcher Framing (Empirical composite from fg_batters.rds)
    def_rating <- if (!is.null(defense_lookup[[tm_code]])) defense_lookup[[tm_code]] else NA_real_
    
    profiles[[tm_code]] <- list(
      teamAbbr        = tm_code,
      teamName        = tm_row$team_name,
      fullName        = tm_row$full_name,
      league          = tm_row$league,
      division        = tm_row$division,
      regularWins     = round(tm_row$ensemble_mean_wins, 1),
      baseElo         = base_elo,
      tacticalRatings = list(
        rotationDepth     = mean_rgs,
        bullpenLeverage   = bp_raw,
        powerIso          = mean_iso,
        contactDiscipline = if (is.na(mean_k)) NA_real_ else -mean_k,
        defenseFielding   = def_rating
      ),
      starters        = starters_list,
      relievers       = relievers_list,
      lineupCore      = lineup_list
    )
  }
  
  # Convert raw tactical metrics into empirical 0-100 percentiles via percent_rank()
  if (length(profiles) > 0) {
    tm_keys <- names(profiles)
    rot_pct <- round(dplyr::percent_rank(vapply(tm_keys, function(k) as.numeric(profiles[[k]]$tacticalRatings$rotationDepth), numeric(1))) * 100)
    bp_pct  <- round(dplyr::percent_rank(vapply(tm_keys, function(k) as.numeric(profiles[[k]]$tacticalRatings$bullpenLeverage), numeric(1))) * 100)
    pwr_pct <- round(dplyr::percent_rank(vapply(tm_keys, function(k) as.numeric(profiles[[k]]$tacticalRatings$powerIso), numeric(1))) * 100)
    cnt_pct <- round(dplyr::percent_rank(vapply(tm_keys, function(k) as.numeric(profiles[[k]]$tacticalRatings$contactDiscipline), numeric(1))) * 100)
    for (idx in seq_along(tm_keys)) {
      k <- tm_keys[idx]
      profiles[[k]]$tacticalRatings$rotationDepth     <- rot_pct[idx]
      profiles[[k]]$tacticalRatings$bullpenLeverage   <- bp_pct[idx]
      profiles[[k]]$tacticalRatings$powerIso          <- pwr_pct[idx]
      profiles[[k]]$tacticalRatings$contactDiscipline <- cnt_pct[idx]
    }
  }
  
  profiles
}

#' Simulate Head-to-Head Series Under Arbitrary Series Length (Best-of-3, 5, or 7)
simulate_mlb_series <- function(team_a_code, team_b_code, hca_team_code, profiles, series_length = 7, n_sims = 10000) {
  p_a <- profiles[[team_a_code]]
  p_b <- profiles[[team_b_code]]
  
  if (is.null(p_a) || is.null(p_b)) return(NULL)
  
  # Wins needed to clinch
  wins_to_clinch <- ceiling(series_length / 2)
  
  # Home schedule matrix
  # Best-of-3: All games at HCA site (modern MLB format)
  # Best-of-5: 2-2-1 format (HCA at Games 1, 2, 5)
  # Best-of-7: 2-3-2 format (HCA at Games 1, 2, 6, 7)
  home_schedule_hca <- if (series_length == 3) {
    c(TRUE, TRUE, TRUE)
  } else if (series_length == 5) {
    c(TRUE, TRUE, FALSE, FALSE, TRUE)
  } else {
    c(TRUE, TRUE, FALSE, FALSE, FALSE, TRUE, TRUE)
  }
  
  hca_is_a <- (hca_team_code == team_a_code)
  a_is_home <- if (hca_is_a) home_schedule_hca else !home_schedule_hca
  
  # Starting Pitcher Rotation Slotting per Game:
  # Best-of-3: SP1, SP2, SP3
  # Best-of-5: SP1, SP2, SP3, SP4 (or SP1 on 3d rest), SP1
  # Best-of-7: SP1, SP2, SP3, SP4, SP1, SP2, SP3
  sp_slot_a <- if (series_length == 3) {
    c(1, 2, 3)
  } else if (series_length == 5) {
    c(1, 2, 3, 4, 1)
  } else {
    c(1, 2, 3, 4, 1, 2, 3)
  }
  sp_slot_b <- sp_slot_a
  
  # Tactical mismatch evaluation
  edges <- list()
  mismatch_elo <- 0
  
  # 1. High-Whiff Pitching vs High-K Lineup
  if (!is.na(p_a$tacticalRatings$rotationDepth) && p_a$tacticalRatings$rotationDepth >= 85 &&
      !is.na(p_b$tacticalRatings$contactDiscipline) && p_b$tacticalRatings$contactDiscipline <= 48) {
    edge_elo <- 14.0
    mismatch_elo <- mismatch_elo + edge_elo
    edges[[length(edges) + 1]] <- list(
      title = "Swing-and-Miss Pitching Arsenal vs High-Whiff Lineup",
      advantageTeam = team_a_code,
      description = sprintf("%s's high-strikeout rotation exploits %s's swing-and-miss tendencies.", team_a_code, team_b_code),
      deltaElo = edge_elo
    )
  } else if (!is.na(p_b$tacticalRatings$rotationDepth) && p_b$tacticalRatings$rotationDepth >= 85 &&
             !is.na(p_a$tacticalRatings$contactDiscipline) && p_a$tacticalRatings$contactDiscipline <= 48) {
    edge_elo <- 14.0
    mismatch_elo <- mismatch_elo - edge_elo
    edges[[length(edges) + 1]] <- list(
      title = "Swing-and-Miss Pitching Arsenal vs High-Whiff Lineup",
      advantageTeam = team_b_code,
      description = sprintf("%s's high-strikeout rotation exploits %s's swing-and-miss tendencies.", team_b_code, team_a_code),
      deltaElo = edge_elo
    )
  }
  
  # 2. Bullpen Firepower & Rest Advantage
  bp_diff <- if (!is.na(p_a$tacticalRatings$bullpenLeverage) && !is.na(p_b$tacticalRatings$bullpenLeverage)) {
    (p_a$tacticalRatings$bullpenLeverage - p_b$tacticalRatings$bullpenLeverage) * 0.35
  } else 0
  if (abs(bp_diff) >= 4.0) {
    adv_team <- if (bp_diff > 0) team_a_code else team_b_code
    mismatch_elo <- mismatch_elo + bp_diff
    edges[[length(edges) + 1]] <- list(
      title = "Late-Inning Relief Leverage & Bullpen Depth",
      advantageTeam = adv_team,
      description = sprintf("%s holds a significant high-leverage bullpen shutdown advantage in close games.", adv_team),
      deltaElo = round(abs(bp_diff), 1)
    )
  }
  
  # 3. Defensive Efficiency & Catcher Framing
  def_diff <- if (!is.na(p_a$tacticalRatings$defenseFielding) && !is.na(p_b$tacticalRatings$defenseFielding)) {
    (p_a$tacticalRatings$defenseFielding - p_b$tacticalRatings$defenseFielding) * 0.25
  } else 0
  if (abs(def_diff) >= 3.5) {
    adv_team <- if (def_diff > 0) team_a_code else team_b_code
    mismatch_elo <- mismatch_elo + def_diff
    edges[[length(edges) + 1]] <- list(
      title = "Defensive Run Prevention & Strike-Zone Framing",
      advantageTeam = adv_team,
      description = sprintf("%s prevents extra outs through elite infield/outfield conversion.", adv_team),
      deltaElo = round(abs(def_diff), 1)
    )
  }
  
  # Base Elo differential
  base_elo_diff <- if (!is.na(p_a$baseElo) && !is.na(p_b$baseElo)) p_a$baseElo - p_b$baseElo else 0
  # Playoff home field and starter blend come from the game model (config.R,
  # MLB-Analytics#231), so a series is simulated with the same settings as a game.
  hfa_elo <- MLB_ELO_HOME_FIELD_ADVANTAGE
  sp_blend <- MLB_ELO_STARTING_PITCHER_BLEND_COEF
  
  # Precompute Game-by-Game Win Probabilities for Team A
  game_prob_a <- numeric(series_length)
  game_details <- list()
  
  for (g in seq_len(series_length)) {
    is_home <- a_is_home[g]
    hfa_adj <- if (is_home) hfa_elo else -hfa_elo
    
    # Starter rGS differential
    sp_a <- p_a$starters[[sp_slot_a[g]]]
    sp_b <- p_b$starters[[sp_slot_b[g]]]
    rgs_diff <- if (!is.na(sp_a$rGS) && !is.na(sp_b$rGS)) sp_blend * (sp_a$rGS - sp_b$rGS) else 0
    
    # Short rest penalty for Game 4 or 5 if ace brought back on short rest
    if (series_length >= 5 && sp_slot_a[g] == 1 && g %in% c(4, 5)) {
      rgs_diff <- rgs_diff - 12.0
    }
    
    total_elo_diff <- base_elo_diff + hfa_adj + rgs_diff + mismatch_elo
    p_win <- 1 / (1 + 10^(-total_elo_diff / 400))
    game_prob_a[g] <- p_win
    
    game_details[[g]] <- list(
      gameNumber   = g,
      homeTeam     = if (is_home) team_a_code else team_b_code,
      awayTeam     = if (is_home) team_b_code else team_a_code,
      starterA     = sp_a$playerName,
      starterB     = sp_b$playerName,
      starterArGS  = sp_a$rGS,
      starterBrGS  = sp_b$rGS,
      winProbA     = round(p_win, 3),
      winProbB     = round(1 - p_win, 3)
    )
  }
  
  # Monte Carlo Simulation (N = 10,000)
  set.seed(1234 + which(names(profiles) == team_a_code) * 17)
  
  sim_a_wins <- 0
  dist_counts <- list()
  
  # Initialize distribution keys
  for (g in wins_to_clinch:series_length) {
    dist_counts[[paste0("A_", g)]] <- 0
    dist_counts[[paste0("B_", g)]] <- 0
  }
  
  total_games_played <- 0
  
  for (sim in seq_len(n_sims)) {
    w_a <- 0
    w_b <- 0
    g_idx <- 1
    
    while (w_a < wins_to_clinch && w_b < wins_to_clinch) {
      if (runif(1) < game_prob_a[g_idx]) {
        w_a <- w_a + 1
      } else {
        w_b <- w_b + 1
      }
      g_idx <- g_idx + 1
    }
    
    games_in_series <- (g_idx - 1)
    total_games_played <- total_games_played + games_in_series
    
    if (w_a == wins_to_clinch) {
      sim_a_wins <- sim_a_wins + 1
      key <- paste0("A_", games_in_series)
      dist_counts[[key]] <- dist_counts[[key]] + 1
    } else {
      key <- paste0("B_", games_in_series)
      dist_counts[[key]] <- dist_counts[[key]] + 1
    }
  }
  
  prob_a <- round(sim_a_wins / n_sims, 3)
  prob_b <- round(1 - prob_a, 3)
  
  game_dist_list <- list()
  for (k in names(dist_counts)) {
    parts <- strsplit(k, "_")[[1]]
    winner_team <- if (parts[1] == "A") team_a_code else team_b_code
    game_dist_list[[length(game_dist_list) + 1]] <- list(
      games   = as.numeric(parts[2]),
      winner  = winner_team,
      probPct = round((dist_counts[[k]] / n_sims) * 100, 1)
    )
  }
  
  # Sweep probability
  sweep_key_a <- paste0("A_", wins_to_clinch)
  sweep_key_b <- paste0("B_", wins_to_clinch)
  sweep_prob <- round(((dist_counts[[sweep_key_a]] + dist_counts[[sweep_key_b]]) / n_sims) * 100, 1)
  
  list(
    teamA                     = team_a_code,
    teamB                     = team_b_code,
    hcaTeam                   = hca_team_code,
    seriesLength              = series_length,
    winsToClinch              = wins_to_clinch,
    baseEloDiff               = round(base_elo_diff, 1),
    tacticalMismatchAdjustment = round(mismatch_elo, 1),
    winProbA                  = prob_a,
    winProbB                  = prob_b,
    avgGames                  = round(total_games_played / n_sims, 2),
    sweepProb                 = sweep_prob,
    gameDistributions         = game_dist_list,
    tacticalEdges             = edges,
    gameSchedule              = game_details
  )
}

#' Master Execution Function
run_mlb_series_simulator <- function(
  root_dir = PROJECT_DIR,
  expected_season = if (exists("MLB_CURRENT_SEASON")) MLB_CURRENT_SEASON else 2026L
) {
  teams_file <- file.path(root_dir, "web", "public", "data", "projections_season_teams.json")
  players_file <- file.path(root_dir, "web", "public", "data", "projections_season_players.json")
  post_file <- file.path(root_dir, "web", "public", "data", "projections_postseason_ops.json")
  
  if (!file.exists(teams_file)) {
    stop("Missing required base JSON files for Series Simulator")
  }

  snap <- read_projections_season_players(
    players_file = players_file,
    expected_season = expected_season,
    caller = "SERIES SIMULATOR"
  )
  if (!isTRUE(snap$ok)) {
    return(invisible(NULL))
  }
  
  teams_df <- fromJSON(teams_file)
  players_df <- snap$players
  post_ops <- if (file.exists(post_file)) fromJSON(post_file) else list()
  
  message(sprintf(">>> Loaded %d teams and %d players.", nrow(teams_df), nrow(players_df)))
  
  # 1. Build Playoff Profiles
  profiles <- build_mlb_playoff_profiles(teams_df, players_df, post_ops)
  message(sprintf(">>> Built playoff profiles for %d MLB clubs.", length(profiles)))
  
  # 2. Select Playoff Contenders & Matchup Pairs
  team_codes <- names(profiles)
  # Sort teams by projected wins descending
  sorted_tms <- names(sort(sapply(profiles, function(x) x$regularWins), decreasing = TRUE))
  top16 <- head(sorted_tms, 16) # Top 16 playoff contenders for full precomputed matrix
  
  message(sprintf(">>> Precomputing 3/5/7-game series simulations for top contenders (%d clubs)...", length(top16)))
  
  matchups_catalog <- list()
  pair_count <- 0
  
  for (i in 1:(length(top16) - 1)) {
    for (j in (i + 1):length(top16)) {
      tm_a <- top16[i]
      tm_b <- top16[j]
      
      # Higher projected wins gets HCA
      hca_tm <- if (profiles[[tm_a]]$regularWins >= profiles[[tm_b]]$regularWins) tm_a else tm_b
      
      # Precompute 7-game series (Primary), 5-game series, and 3-game series
      res7 <- simulate_mlb_series(tm_a, tm_b, hca_tm, profiles, series_length = 7, n_sims = 10000)
      res5 <- simulate_mlb_series(tm_a, tm_b, hca_tm, profiles, series_length = 5, n_sims = 10000)
      res3 <- simulate_mlb_series(tm_a, tm_b, hca_tm, profiles, series_length = 3, n_sims = 10000)
      
      key <- paste(tm_a, tm_b, sep = "_vs_")
      matchups_catalog[[key]] <- list(
        matchupKey = key,
        teamA      = tm_a,
        teamB      = tm_b,
        hcaTeam    = hca_tm,
        series7    = res7,
        series5    = res5,
        series3    = res3
      )
      pair_count <- pair_count + 1
    }
  }
  
  message(sprintf(">>> Successfully simulated %d head-to-head franchise pairings across 3/5/7 game formats.", pair_count))
  
  output_catalog <- list(
    # generated_at is what tools/publish_web.R's assertion F reads: UTC, ISO-8601,
    # and FIRST in the object because F only scans the first 4096 bytes of the
    # file (this payload is ~1.2 MB). `updatedAt` is kept for the web app, which
    # already renders it; it is local-time and not a format F can parse.
    generated_at        = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    updatedAt           = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
    projectionsSnapshot = list(season = snap$season, as_of_date = snap$as_of_date),
    nSims               = 10000,
    teams               = profiles,
    matchups            = matchups_catalog
  )
  
  output_json <- file.path(root_dir, "web", "public", "data", "playoff_series_matchups.json")
  write(toJSON(output_catalog, auto_unbox = TRUE, pretty = TRUE, na = "null"), output_json)
  message(sprintf(">>> Wrote series simulator catalog to %s (%.2f MB)", output_json, file.info(output_json)$size / 1e6))
  
  invisible(output_catalog)
}

if (sys.nframe() == 0) {
  run_mlb_series_simulator()
}
