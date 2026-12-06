# ==============================================================================
# R/live_wp.R - NBA live win probability & player-value injury model (#352)
#
# Pure base-R implementation matching web/lib/live/liveWp.ts identically so
# R calibration/backtesting and the browser companion share one formula:
#
#   P(home win) = pnorm((lead + a + (m + injury_adj) * f) / (sigma * sqrt(f)))
#
# where:
#   lead       = home_score - away_score
#   a          = possession term in home points (0 on end-of-quarter heaves)
#   m          = pre-game expected home margin (home court already included)
#   injury_adj = net home margin shift (points per 48 min) from late scratches
#                at tip-off and official in-game ruled-out statuses
#   f          = fraction of 48-min regulation left (OT: OT clock / 2880)
#   sigma      = MARGIN_SIGMA from config.R (exported in live_params.json)
#
# Tested for TypeScript-R parity within 0.005 (actual < 1e-6) by
# tests/test_live_wp_parity.R + web/tests/unit/live/liveWpParity.test.ts.
# ==============================================================================

LIVE_REGULATION_PERIODS <- 4L
LIVE_REGULATION_PERIOD_SEC <- 720
LIVE_OT_PERIOD_SEC <- 300
LIVE_REGULATION_SEC <- LIVE_REGULATION_PERIODS * LIVE_REGULATION_PERIOD_SEC
LIVE_TIPOFF_GATE <- 0.01

#' Seconds remaining in regulation (or current OT period).
live_seconds_remaining <- function(period, clock_sec) {
  p <- as.integer(period)
  c_sec <- pmax(0, as.numeric(clock_sec))
  if (p <= LIVE_REGULATION_PERIODS) {
    (LIVE_REGULATION_PERIODS - p) * LIVE_REGULATION_PERIOD_SEC +
      pmin(c_sec, LIVE_REGULATION_PERIOD_SEC)
  } else {
    pmin(c_sec, LIVE_OT_PERIOD_SEC)
  }
}

#' Fraction of regulation remaining (f in the live WP formula).
live_remaining_fraction <- function(period, clock_sec) {
  live_seconds_remaining(period, clock_sec) / LIVE_REGULATION_SEC
}

#' Pre-game expected home margin m honoring the tip-off gate (within 1 pt of
#' logged probability).
live_pregame_margin <- function(predicted_margin, predicted_home_win_prob, sigma) {
  p <- predicted_home_win_prob
  m <- predicted_margin
  if (is.null(p) || is.na(p) || !is.finite(p) || p <= 0 || p >= 1) {
    if (!is.null(m) && !is.na(m) && is.finite(m)) {
      return(list(margin = as.numeric(m), source = "logged_margin"))
    }
    return(NULL)
  }
  if (!is.null(m) && !is.na(m) && is.finite(m) &&
      abs(stats::pnorm(as.numeric(m) / sigma) - p) <= LIVE_TIPOFF_GATE) {
    return(list(margin = as.numeric(m), source = "logged_margin"))
  }
  list(margin = sigma * stats::qnorm(as.numeric(p)), source = "implied_by_logged_prob")
}

#' Live home win probability (matches web/lib/live/liveWp.ts liveHomeWp).
#'
#' @param state "pre", "in", or "post".
#' @param lead home_score - away_score.
#' @param period 1..4 for regulation, >= 5 for overtime.
#' @param clock_sec Seconds remaining in the current period.
#' @param margin Pre-game expected home margin m.
#' @param sigma Margin standard deviation (config.R MARGIN_SIGMA).
#' @param possession_points Possession adjustment a in home points (default 0).
#' @param injury_adj Net home margin shift in full-game points from late
#'   scratches / official ruled-out injuries (default 0). Positive helps home
#'   (e.g., away star out); negative hurts home (e.g., home star out).
#' @return Numeric probability in [0, 1].
live_home_wp <- function(state, lead, period, clock_sec, margin, sigma,
                         possession_points = 0, injury_adj = 0) {
  adj_margin <- as.numeric(margin) + as.numeric(injury_adj)
  if (identical(state, "pre")) {
    return(stats::pnorm(adj_margin / sigma))
  }
  if (identical(state, "post")) {
    return(if (lead > 0) 1 else if (lead < 0) 0 else 0.5)
  }
  f <- live_remaining_fraction(period, clock_sec)
  if (f <= 0) {
    return(if (lead > 0) 1 else if (lead < 0) 0 else 0.5)
  }
  stats::pnorm((as.numeric(lead) + as.numeric(possession_points) + adj_margin * f) /
                 (sigma * sqrt(f)))
}

#' End-of-quarter heave detector: Q1-Q3, <= 3 seconds left, shot text indicates
#' a long heave or >= 35-foot attempt. Mirrors web/lib/live/possession.ts.
live_is_eoq_heave <- function(period, clock_sec, play_text = "") {
  p <- as.integer(period)
  c_sec <- as.numeric(clock_sec)
  if (is.na(p) || is.na(c_sec) || p < 1L || p >= LIVE_REGULATION_PERIODS || c_sec > 3) {
    return(FALSE)
  }
  txt <- tolower(as.character(play_text %||% ""))
  grepl("heave|half[- ]?court|[3-9][0-9]-foot", txt)
}

#' Intentional fouling detector: Q4 or OT, <= 60 seconds left, trailing team
#' within 1..8 points commits a personal/take foul. Mirrors possession.ts.
live_is_intentional_foul <- function(period, clock_sec, lead, play_text = "",
                                     play_type = "") {
  p <- as.integer(period)
  c_sec <- as.numeric(clock_sec)
  ld <- abs(as.numeric(lead))
  if (is.na(p) || is.na(c_sec) || p < LIVE_REGULATION_PERIODS || c_sec > 60 ||
      ld < 1 || ld > 8) {
    return(FALSE)
  }
  combined <- tolower(paste(play_type %||% "", play_text %||% ""))
  grepl("personal take foul|intentional foul|personal foul", combined)
}

#' Build NBA player-value lookup for live injury adjustments from RAPM + box
#' scores (no hand-set constants).
#'
#' Each player's full-game impact above replacement is:
#'   impact_pts = max(0, (total_rapm - replacement_rapm) * (mpg / 48) * attenuation)
#' where `replacement_rapm` is the empirical 25th percentile of total_rapm among
#' players with >= min_poss possessions, and `attenuation` accounts for minutes
#' redistribution to teammates (derived in tools/derive_live_wp_calibration.R).
#'
#' @param rapm_df Data frame from cache/rapm_ratings.rds.
#' @param player_box_df Data frame from cache/nba_player_box_2027.rds.
#' @param attenuation Numeric attenuation factor in (0, 1].
#' @param min_poss Minimum possessions to include in replacement-level quantile.
#' @return List(replacement_rapm, attenuation, n_players, by_athlete_id).
build_live_player_values <- function(rapm_df, player_box_df,
                                     attenuation = 0.75,
                                     min_poss = 100) {
  if (is.null(rapm_df) || !is.data.frame(rapm_df) || nrow(rapm_df) == 0L ||
      is.null(player_box_df) || !is.data.frame(player_box_df) || nrow(player_box_df) == 0L) {
    return(list(
      replacement_rapm = 0,
      attenuation = as.numeric(attenuation),
      n_players = 0L,
      by_athlete_id = stats::setNames(list(), character(0))
    ))
  }

  norm_name <- function(x) {
    s <- tolower(trimws(as.character(x)))
    s <- gsub("[^a-z0-9 ]+", "", s)
    gsub("\\s+", " ", s)
  }

  # Empirical replacement-level RAPM (25th percentile of qualifying pool).
  qual <- rapm_df[!is.na(rapm_df$total_rapm) &
                    !is.na(rapm_df$possessions) &
                    as.numeric(rapm_df$possessions) >= min_poss, , drop = FALSE]
  repl <- if (nrow(qual) >= 10L) {
    unname(as.numeric(stats::quantile(as.numeric(qual$total_rapm), probs = 0.25, na.rm = TRUE)))
  } else {
    0
  }
  repl <- round(repl, 3)

  # Compute mean minutes per active game by ESPN athlete_id from player_box.
  pb <- player_box_df
  pb$aid <- as.character(pb$athlete_id)
  pb$mins <- suppressWarnings(as.numeric(pb$minutes))
  dnp <- if ("did_not_play" %in% names(pb)) !is.na(pb$did_not_play) & as.logical(pb$did_not_play) else rep(FALSE, nrow(pb))
  active <- pb[!dnp & !is.na(pb$mins) & pb$mins > 0 & !is.na(pb$aid) & nzchar(pb$aid), , drop = FALSE]
  if (nrow(active) == 0L) {
    return(list(
      replacement_rapm = repl,
      attenuation = as.numeric(attenuation),
      n_players = 0L,
      by_athlete_id = stats::setNames(list(), character(0))
    ))
  }

  mpg_by_id <- stats::aggregate(mins ~ aid, data = active, FUN = mean)
  # Latest team & display name per athlete_id.
  ord_idx <- seq_len(nrow(active))
  if ("game_date" %in% names(active)) {
    ord_idx <- order(as.character(active$game_date), decreasing = TRUE)
  }
  active_ord <- active[ord_idx, , drop = FALSE]
  latest <- active_ord[!duplicated(active_ord$aid), c("aid", "athlete_display_name", "team_abbreviation"), drop = FALSE]
  players <- merge(mpg_by_id, latest, by = "aid", all.x = TRUE, sort = FALSE)
  players$name_key <- norm_name(players$athlete_display_name)

  # Match to RAPM by normalized name (preferring higher possessions on collision).
  rapm_clean <- rapm_df[!is.na(rapm_df$total_rapm) & !is.na(rapm_df$player_name), , drop = FALSE]
  rapm_clean$name_key <- norm_name(rapm_clean$player_name)
  rapm_clean <- rapm_clean[order(-as.numeric(rapm_clean$possessions)), , drop = FALSE]
  rapm_clean <- rapm_clean[!duplicated(rapm_clean$name_key), c("name_key", "total_rapm"), drop = FALSE]

  joined <- merge(players, rapm_clean, by = "name_key", all.x = FALSE, sort = FALSE)
  if (nrow(joined) == 0L) {
    return(list(
      replacement_rapm = repl,
      attenuation = as.numeric(attenuation),
      n_players = 0L,
      by_athlete_id = stats::setNames(list(), character(0))
    ))
  }

  joined$impact_pts <- round(pmax(0, (as.numeric(joined$total_rapm) - repl) * (as.numeric(joined$mins) / 48) * as.numeric(attenuation)), 2)
  # Keep players with meaningful positive impact above replacement (>= 0.1 pts/game).
  joined <- joined[joined$impact_pts >= 0.1, , drop = FALSE]
  joined <- joined[order(-joined$impact_pts, joined$aid), , drop = FALSE]

  by_id <- stats::setNames(
    lapply(seq_len(nrow(joined)), function(i) {
      list(
        name       = as.character(joined$athlete_display_name[i]),
        team       = as.character(joined$team_abbreviation[i]),
        mpg        = round(as.numeric(joined$mins[i]), 1),
        impact_pts = as.numeric(joined$impact_pts[i])
      )
    }),
    as.character(joined$aid)
  )

  list(
    replacement_rapm = repl,
    attenuation      = round(as.numeric(attenuation), 3),
    n_players        = nrow(joined),
    by_athlete_id    = by_id
  )
}

#' Compute net home margin shift (points per 48 min) from official ruled-out /
#' scratched players on each side.
#'
#' @param home_out_ids Character vector of ESPN athlete_ids ruled out for home.
#' @param away_out_ids Character vector of ESPN athlete_ids ruled out for away.
#' @param by_athlete_id Named list from build_live_player_values()$by_athlete_id.
#' @return Numeric net home margin shift (away_impact - home_impact).
live_injury_adjustment <- function(home_out_ids, away_out_ids, by_athlete_id) {
  sum_pts <- function(ids) {
    if (length(ids) == 0L || length(by_athlete_id) == 0L) return(0)
    total <- 0
    for (id in unique(as.character(ids))) {
      entry <- by_athlete_id[[id]]
      if (!is.null(entry) && !is.null(entry$impact_pts) && is.finite(entry$impact_pts)) {
        total <- total + as.numeric(entry$impact_pts)
      }
    }
    total
  }
  round(sum_pts(away_out_ids) - sum_pts(home_out_ids), 2)
}

`%||%` <- function(a, b) if (is.null(a)) b else a
