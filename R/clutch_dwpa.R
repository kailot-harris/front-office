# ==============================================================================
# R/clutch_dwpa.R - Three-lens Clutch Defensive Win Probability Added (c-dWPA)
#
# Replaces the legacy hand-weighted box proxy with a parametric Stern-style
# in-game Win Probability model (margin, time remaining, possession) and
# three complementary attribution lenses with clustered game-level Empirical
# Bayes 95% confidence intervals:
#   1. Event   (cDwpaEvent):   direct player-credited events (DREB, STL, BLK, FOUL)
#   2. OnCourt (cDwpaOnCourt): 1/5th share of team defensive dWP from stint lineups
#   3. Hybrid  (cDwpaHybrid):  50% direct event credit + 50% on-court share on
#                              credited plays; 100% on-court share otherwise
#
# Qualification threshold scales with season length via:
#   min_def_games = max(CLUTCH_DEF_MIN_GAMES_FLOOR, round(CLUTCH_DEF_SEASON_SHARE * median_team_games))
# ==============================================================================

# Hyperparameters (MARGIN_SIGMA, HCA_POINTS, CLUTCH_*) live in config.R.

compute_min_clutch_def_games <- function(box_df) {
  if (is.null(box_df) || nrow(box_df) == 0L || !"team_id" %in% names(box_df) || !"game_id" %in% names(box_df)) {
    return(list(min_def_games = CLUTCH_DEF_MIN_GAMES_FLOOR, median_team_games = 0L))
  }
  tg <- box_df %>%
    dplyr::distinct(team_id = as.character(.data$team_id), game_id = as.character(.data$game_id)) %>%
    dplyr::count(.data$team_id, name = "games")
  med_tg <- if (nrow(tg) > 0L) as.integer(round(stats::median(tg$games))) else 0L
  min_g <- max(CLUTCH_DEF_MIN_GAMES_FLOOR, as.integer(round(CLUTCH_DEF_SEASON_SHARE * med_tg)))
  list(min_def_games = min_g, median_team_games = med_tg)
}

wp_home_parametric <- function(margin, t_rem, poss_home,
                               sigma = MARGIN_SIGMA,
                               poss_pts = CLUTCH_WP_POSS_PTS,
                               hca_pts = HCA_POINTS) {
  poss_adj <- ifelse(is.na(poss_home), 0, ifelse(poss_home, poss_pts, -poss_pts))
  hca_adj <- hca_pts * pmin(1, pmax(t_rem, 0) / 2880)
  sd_t <- sigma * sqrt(pmax(t_rem, 1) / 2880)
  stats::pnorm((margin + poss_adj + hca_adj) / sd_t)
}

compute_clutch_pbp_dwp <- function(pbp) {
  if (is.null(pbp) || nrow(pbp) == 0L) {
    return(pbp)
  }

  df <- compute_pre_play_margin(pbp)
  has_end_game <- "end_game_seconds_remaining" %in% names(df)
  has_end_qtr <- "end_quarter_seconds_remaining" %in% names(df)
  has_gpn <- "game_play_number" %in% names(df)
  has_seq <- "sequence_number" %in% names(df)
  has_home_id <- "home_team_id" %in% names(df)
  has_away_id <- "away_team_id" %in% names(df)

  df$game_id <- as.character(df$game_id)
  df$team_id <- if ("team_id" %in% names(df)) as.character(df$team_id) else NA_character_
  df$home_team_id <- if (has_home_id) as.character(df$home_team_id) else NA_character_
  df$away_team_id <- if (has_away_id) as.character(df$away_team_id) else NA_character_
  df$athlete_id_1 <- if ("athlete_id_1" %in% names(df)) as.character(df$athlete_id_1) else NA_character_
  df$athlete_id_2 <- if ("athlete_id_2" %in% names(df)) as.character(df$athlete_id_2) else NA_character_
  df$game_play_number <- if (has_gpn) suppressWarnings(as.numeric(df$game_play_number)) else seq_len(nrow(df))
  df$sequence_number <- if (has_seq) suppressWarnings(as.numeric(df$sequence_number)) else seq_len(nrow(df))

  df$t_rem <- if (has_end_game && has_end_qtr) {
    ifelse(
      df$period_number <= 4,
      pmax(1, suppressWarnings(as.numeric(df$end_game_seconds_remaining))),
      pmax(1, suppressWarnings(as.numeric(df$end_quarter_seconds_remaining)))
    )
  } else {
    pmax(1, df$sec_remaining)
  }

  type_txt <- ifelse(is.na(df$type_text), "", as.character(df$type_text))
  play_txt <- ifelse(is.na(df$text), "", as.character(df$text))

  df$is_dreb <- grepl("defensive rebound", type_txt, ignore.case = TRUE)
  df$is_oreb <- grepl("offensive rebound", type_txt, ignore.case = TRUE)
  df$is_shot <- !is.na(df$shooting_play) & df$shooting_play == TRUE
  df$is_ft <- grepl("free throw", type_txt, ignore.case = TRUE)
  df$is_tov <- grepl("turnover|steal|bad pass|lost ball|travel|shot clock|3 second|5 second|out of bounds", type_txt, ignore.case = TRUE) & !df$is_shot
  df$is_foul <- grepl("foul", type_txt, ignore.case = TRUE)
  df$is_off_foul <- grepl("offensive|charge", type_txt, ignore.case = TRUE) & df$is_foul
  df$is_blk <- grepl("block", play_txt, ignore.case = TRUE) & !is.na(df$athlete_id_2)
  df$is_stl <- grepl("steal", play_txt, ignore.case = TRUE) & !is.na(df$athlete_id_2)

  df$.type_txt <- type_txt
  df <- df %>%
    dplyr::arrange(.data$game_id, .data$period_number, -.data$sec_remaining, .data$game_play_number, .data$sequence_number) %>%
    dplyr::mutate(
      post_margin = suppressWarnings(as.numeric(.data$home_score)) - suppressWarnings(as.numeric(.data$away_score)),
      off_is_home = dplyr::case_when(
        (.data$is_shot | .data$is_oreb | .data$is_tov | .data$is_off_foul) & !is.na(.data$team_id) & !is.na(.data$home_team_id) ~ (.data$team_id == .data$home_team_id),
        .data$is_dreb & !is.na(.data$team_id) & !is.na(.data$home_team_id) ~ (.data$team_id != .data$home_team_id),
        .data$is_foul & !.data$is_off_foul & !is.na(.data$team_id) & !is.na(.data$home_team_id) ~ (.data$team_id != .data$home_team_id),
        TRUE ~ NA
      ),
      post_poss_home = dplyr::case_when(
        .data$is_dreb & !is.na(.data$team_id) & !is.na(.data$home_team_id) ~ (.data$team_id == .data$home_team_id),
        .data$is_tov & !is.na(.data$team_id) & !is.na(.data$home_team_id) ~ (.data$team_id != .data$home_team_id),
        .data$is_shot & !.data$is_ft & .data$scoring_play == TRUE & !is.na(.data$team_id) & !is.na(.data$home_team_id) ~ (.data$team_id != .data$home_team_id),
        .data$is_ft & .data$scoring_play == TRUE & grepl("of 1|2 of 2|3 of 3", .data$.type_txt, ignore.case = TRUE) & !is.na(.data$team_id) & !is.na(.data$home_team_id) ~ (.data$team_id != .data$home_team_id),
        .data$is_oreb & !is.na(.data$team_id) & !is.na(.data$home_team_id) ~ (.data$team_id == .data$home_team_id),
        TRUE ~ .data$off_is_home
      )
    ) %>%
    dplyr::group_by(.data$game_id) %>%
    dplyr::mutate(
      pre_t_rem = dplyr::lag(.data$t_rem, default = 2880),
      pre_poss_home = dplyr::lag(.data$post_poss_home),
      pre_poss_home = dplyr::if_else(!is.na(.data$off_is_home), .data$off_is_home, .data$pre_poss_home),
      post_poss_home = dplyr::if_else(!is.na(.data$post_poss_home), .data$post_poss_home, .data$pre_poss_home)
    ) %>%
    dplyr::ungroup()

  # `margin` is absolute (the within-5-points filter below); the model needs the home lead, sign kept.
  df$pre_margin <- df$pre_home_score - df$pre_away_score
  df$wp_before <- wp_home_parametric(df$pre_margin, df$pre_t_rem, df$pre_poss_home)
  df$wp_after <- wp_home_parametric(df$post_margin, df$t_rem, df$post_poss_home)
  df$dwp_home <- df$wp_after - df$wp_before
  df$def_is_home <- !df$off_is_home
  df$dwp_def_pp <- dplyr::case_when(
    is.na(df$def_is_home) ~ 0,
    df$def_is_home ~ df$dwp_home * 100,
    TRUE ~ -df$dwp_home * 100
  )

  # Play-linking for Event lens:
  # 1) Block -> split 50% of the immediate subsequent DREB's dwp_def_pp to the blocker
  # 2) Non-offensive Foul -> attach ensuing free-throw dwp_def_pp back to the foul
  df$event_dwp_pp <- df$dwp_def_pp
  n_rows <- nrow(df)
  if (n_rows >= 2L) {
    for (idx in seq_len(n_rows - 1L)) {
      if (isTRUE(df$is_blk[idx])) {
        j <- idx + 1L
        while (j <= n_rows && df$game_id[j] == df$game_id[idx] &&
               !df$is_shot[j] && !df$is_tov[j] && !df$is_dreb[j] && !df$is_oreb[j]) {
          j <- j + 1L
        }
        if (j <= n_rows && df$game_id[j] == df$game_id[idx] && isTRUE(df$is_dreb[j])) {
          share <- CLUTCH_BLOCK_STOP_SHARE * df$dwp_def_pp[j]
          df$event_dwp_pp[idx] <- df$event_dwp_pp[idx] + share
          df$event_dwp_pp[j] <- df$event_dwp_pp[j] - share
        }
      } else if (isTRUE(df$is_foul[idx]) && !isTRUE(df$is_off_foul[idx])) {
        ft_sum <- 0
        j <- idx + 1L
        while (j <= n_rows && df$game_id[j] == df$game_id[idx] &&
               (df$is_ft[j] || (!df$is_shot[j] && !df$is_tov[j] && !df$is_dreb[j] && !df$is_oreb[j] && !df$is_foul[j]))) {
          if (isTRUE(df$is_ft[j])) {
            ft_sum <- ft_sum + df$dwp_def_pp[j]
          }
          j <- j + 1L
        }
        if (ft_sum != 0) {
          df$event_dwp_pp[idx] <- df$event_dwp_pp[idx] + ft_sum
        }
      }
    }
  }

  df
}

summarize_eb_ci <- function(game_vals, min_games, prior_k = CLUTCH_DWPA_EB_PRIOR_GAMES, z_95 = CLUTCH_CI_Z_95) {
  g <- length(game_vals)
  if (g < min_games || g == 0L) {
    return(list(est = NA_real_, se = NA_real_, ciLow = NA_real_, ciHigh = NA_real_))
  }
  total <- sum(game_vals, na.rm = TRUE)
  est <- total / (g + prior_k)
  raw_sd <- if (g > 1L) stats::sd(game_vals, na.rm = TRUE) else 0
  if (is.na(raw_sd)) raw_sd <- 0
  se_raw <- raw_sd / sqrt(g)
  # Normal-Normal conjugate posterior SE: sqrt(G / (G + k)) * SE_raw
  se_post <- sqrt(g / (g + prior_k)) * se_raw
  list(
    est = round(est, 2),
    se = round(se_post, 3),
    ciLow = round(est - z_95 * se_post, 2),
    ciHigh = round(est + z_95 * se_post, 2)
  )
}

compute_clutch_defensive_wpa <- function(pbp, box_df, stints_df = NULL,
                                         max_margin = 5, max_sec = 300, min_period = 4L) {
  thresh <- compute_min_clutch_def_games(box_df)
  min_def_games <- thresh$min_def_games
  median_team_games <- thresh$median_team_games

  # Stint play spans are numbered in free-throw crediting order (NBA_analytics#525).
  # Carried as a column so no join is needed; only the lineup lookup reads it, the
  # win probability swings keep play order. NA only where game_play_number is NA.
  pbp$credit_play <- ft_credit_play_number(pbp)
  pbp_dwp <- compute_clutch_pbp_dwp(pbp)
  clutch <- pbp_dwp %>%
    dplyr::filter(
      !is.na(.data$period_number), .data$period_number >= min_period,
      !is.na(.data$sec_remaining), .data$sec_remaining <= max_sec,
      !is.na(.data$margin), abs(.data$margin) <= max_margin,
      !is.na(.data$def_is_home)
    )

  if (nrow(clutch) == 0L) {
    return(list(
      min_def_games = min_def_games,
      median_team_games = median_team_games,
      has_stints = FALSE,
      by_player = list()
    ))
  }

  # Event-credited per-player-per-game table
  ev_rows <- dplyr::bind_rows(
    clutch %>% dplyr::filter(.data$is_dreb, !is.na(.data$athlete_id_1)) %>%
      dplyr::transmute(game_id = .data$game_id, player_id = .data$athlete_id_1, dwp = .data$event_dwp_pp),
    clutch %>% dplyr::filter(.data$is_stl, !is.na(.data$athlete_id_2)) %>%
      dplyr::transmute(game_id = .data$game_id, player_id = .data$athlete_id_2, dwp = .data$event_dwp_pp),
    clutch %>% dplyr::filter(.data$is_blk, !is.na(.data$athlete_id_2)) %>%
      dplyr::transmute(game_id = .data$game_id, player_id = .data$athlete_id_2, dwp = .data$event_dwp_pp),
    clutch %>% dplyr::filter(.data$is_foul, !.data$is_off_foul, !is.na(.data$athlete_id_1)) %>%
      dplyr::transmute(game_id = .data$game_id, player_id = .data$athlete_id_1, dwp = .data$event_dwp_pp)
  )

  ev_by_game <- ev_rows %>%
    dplyr::group_by(.data$player_id, .data$game_id) %>%
    dplyr::summarise(ev_dwp = sum(.data$dwp, na.rm = TRUE), .groups = "drop")

  # Fallback clutch games from PBP when stints are absent
  pbp_games <- dplyr::bind_rows(
    clutch %>% dplyr::filter(!is.na(.data$athlete_id_1)) %>% dplyr::transmute(player_id = .data$athlete_id_1, game_id = .data$game_id),
    clutch %>% dplyr::filter(!is.na(.data$athlete_id_2)) %>% dplyr::transmute(player_id = .data$athlete_id_2, game_id = .data$game_id)
  ) %>% dplyr::distinct()

  has_stints <- !is.null(stints_df) && nrow(stints_df) > 0L
  on_court_by_game <- NULL
  hybrid_by_game <- NULL
  stint_games <- NULL

  if (has_stints) {
    st <- stints_df %>%
      dplyr::filter(.data$game_id %in% unique(clutch$game_id)) %>%
      dplyr::transmute(
        game_id = as.character(.data$game_id),
        player_id = as.character(.data$player_id),
        is_home = as.logical(.data$is_home),
        first_play = as.numeric(.data$first_play),
        last_play = as.numeric(.data$last_play)
      )
    joined <- clutch %>%
      dplyr::select("game_id", "game_play_number", "credit_play", "def_is_home", "dwp_def_pp", "event_dwp_pp",
                    "is_dreb", "is_stl", "is_blk", "is_foul", "is_off_foul",
                    "athlete_id_1", "athlete_id_2") %>%
      dplyr::mutate(game_id = as.character(.data$game_id)) %>%
      dplyr::inner_join(st, by = c("game_id" = "game_id", "def_is_home" = "is_home"),
                        relationship = "many-to-many") %>%
      dplyr::filter(.data$credit_play >= .data$first_play,
                    .data$credit_play <= .data$last_play)

    play_n <- joined %>% dplyr::count(.data$game_id, .data$game_play_number) %>% dplyr::filter(.data$n == 5L)
    joined_5 <- joined %>%
      dplyr::inner_join(play_n %>% dplyr::select("game_id", "game_play_number"),
                        by = c("game_id", "game_play_number")) %>%
      dplyr::mutate(
        credited_id = dplyr::case_when(
          .data$is_dreb & !is.na(.data$athlete_id_1) ~ .data$athlete_id_1,
          .data$is_stl  & !is.na(.data$athlete_id_2) ~ .data$athlete_id_2,
          .data$is_blk  & !is.na(.data$athlete_id_2) ~ .data$athlete_id_2,
          .data$is_foul & !.data$is_off_foul & !is.na(.data$athlete_id_1) ~ .data$athlete_id_1,
          TRUE ~ NA_character_
        ),
        has_credit = !is.na(.data$credited_id),
        oncourt_share = .data$dwp_def_pp / 5,
        hybrid_share = dplyr::if_else(
          .data$has_credit,
          ((1 - CLUTCH_HYBRID_EVENT_WEIGHT) * .data$dwp_def_pp / 5) +
            dplyr::if_else(.data$player_id == .data$credited_id, CLUTCH_HYBRID_EVENT_WEIGHT * .data$event_dwp_pp, 0),
          .data$dwp_def_pp / 5
        )
      )

    stint_games <- joined_5 %>% dplyr::distinct(.data$player_id, .data$game_id)
    on_court_by_game <- joined_5 %>%
      dplyr::group_by(.data$player_id, .data$game_id) %>%
      dplyr::summarise(oc_dwp = sum(.data$oncourt_share, na.rm = TRUE), .groups = "drop")
    hybrid_by_game <- joined_5 %>%
      dplyr::group_by(.data$player_id, .data$game_id) %>%
      dplyr::summarise(hy_dwp = sum(.data$hybrid_share, na.rm = TRUE), .groups = "drop")
  }

  all_pg <- if (has_stints && nrow(stint_games) > 0L) {
    dplyr::bind_rows(stint_games, pbp_games) %>% dplyr::distinct()
  } else {
    pbp_games
  }

  all_pg <- all_pg %>%
    dplyr::left_join(ev_by_game, by = c("player_id", "game_id")) %>%
    dplyr::mutate(ev_dwp = dplyr::coalesce(.data$ev_dwp, 0))

  if (has_stints && !is.null(on_court_by_game)) {
    all_pg <- all_pg %>%
      dplyr::left_join(on_court_by_game, by = c("player_id", "game_id")) %>%
      dplyr::left_join(hybrid_by_game, by = c("player_id", "game_id"))
  } else {
    all_pg$oc_dwp <- NA_real_
    all_pg$hy_dwp <- NA_real_
  }

  by_player <- list()
  split_pg <- split(all_pg, all_pg$player_id)
  for (pid in names(split_pg)) {
    sub <- split_pg[[pid]]
    cg <- nrow(sub)
    qual_def <- cg >= min_def_games
    ev_res <- summarize_eb_ci(sub$ev_dwp, min_def_games)
    oc_vals <- sub$oc_dwp[!is.na(sub$oc_dwp)]
    hy_vals <- sub$hy_dwp[!is.na(sub$hy_dwp)]
    oc_res <- if (has_stints && length(oc_vals) >= min_def_games) summarize_eb_ci(oc_vals, min_def_games) else list(est = NA_real_, se = NA_real_, ciLow = NA_real_, ciHigh = NA_real_)
    hy_res <- if (has_stints && length(hy_vals) >= min_def_games) summarize_eb_ci(hy_vals, min_def_games) else list(est = NA_real_, se = NA_real_, ciLow = NA_real_, ciHigh = NA_real_)

    by_player[[pid]] <- list(
      clutchGames = as.integer(cg),
      qualifiedDef = qual_def,
      cDwpaEvent = ev_res,
      cDwpaOnCourt = oc_res,
      cDwpaHybrid = hy_res
    )
  }

  list(
    min_def_games = min_def_games,
    median_team_games = median_team_games,
    has_stints = has_stints,
    by_player = by_player
  )
}
