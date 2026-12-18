# ==============================================================================
# R/momentum_standard_scores.R - ZS-1 percentile and z on momentum_board.json
# (front-office#479, spec front-office#344 docs/zscore-convention.md 3.1-3.6)
#
# Adds `percentile_league` and `z_league` as siblings of `value` on
# `ratings.ortg`, `ratings.drtg`, and `ratings.net` for each board row, plus one
# top-level `standard_scores` block. Pure functions; needs R/standard_scores.R
# sourced first.
#
# Reliability minimums from docs/research/team_reliability_study_results.json:
#   ratings.ortg: min_rank = 18 (r = 0.7104) -> ranked on 18-game window
#   ratings.drtg: min_rank = 30 (r = 0.6282 at 18) -> early_read (null)
#   ratings.net:  min_rank = 25 (r = 0.6567 at 18) -> early_read (null)
# ==============================================================================

MB_SS_SPECS <- list(
  "ratings.ortg" = list(
    field = "ortg", lower_is_better = FALSE, declared = "plain",
    sample_unit = "games", ranked_min = 18L, early_min = 8L,
    r_at_ranked = 0.7104, r_at_18 = 0.7104
  ),
  "ratings.drtg" = list(
    field = "drtg", lower_is_better = TRUE, declared = "plain",
    sample_unit = "games", ranked_min = 30L, early_min = 15L,
    r_at_ranked = 0.7258, r_at_18 = 0.6282
  ),
  "ratings.net" = list(
    field = "net", lower_is_better = FALSE, declared = "plain",
    sample_unit = "games", ranked_min = 25L, early_min = 10L,
    r_at_ranked = 0.7092, r_at_18 = 0.6567
  )
)

# Attach standard_scores to a parsed momentum_board.json payload (list).
attach_momentum_standard_scores <- function(payload, min_group = SS_MIN_GROUP) {
  if (is.null(payload$boards) || !length(payload$boards)) {
    stop("attach_momentum_standard_scores(): payload$boards is empty")
  }
  season <- payload$season
  if (!is.character(season) || length(season) != 1L ||
      !grepl("^[0-9]{4}-[0-9]{2}$", season)) {
    stop("attach_momentum_standard_scores(): invalid season ", as.character(season))
  }

  # Track max games_in_window across the file and qualified count on the
  # largest board that meets each stat's ranked minimum.
  max_win <- max(vapply(payload$boards, function(b) {
    if (!length(b$rows)) return(0)
    max(vapply(b$rows, function(r) as.numeric(r$games_in_window %||% 0), numeric(1)), na.rm = TRUE)
  }, numeric(1)), na.rm = TRUE)

  stats_meta <- list()
  for (stat_key in names(MB_SS_SPECS)) {
    sp <- MB_SS_SPECS[[stat_key]]
    is_ranked_file <- max_win >= sp$ranked_min
    file_status <- if (is_ranked_file) "ranked" else if (max_win >= sp$early_min) "early_read" else "hidden"
    best_z_type <- sp$declared
    best_peer_n <- 0L

    for (w_key in names(payload$boards)) {
      rows <- payload$boards[[w_key]]$rows
      if (!length(rows)) next
      vals <- vapply(rows, function(r) {
        v <- r$ratings[[sp$field]]$value
        if (is.null(v)) NA_real_ else as.numeric(v)
      }, numeric(1))
      samp <- vapply(rows, function(r) as.numeric(r$games_in_window %||% 0), numeric(1))

      if (is_ranked_file) {
        res <- standard_scores(vals, position = NULL, sample = samp,
                               sample_minimum = sp$ranked_min,
                               declared = sp$declared,
                               skew_transform = "normal_score",
                               min_group = min_group)
        pct_vec <- res$scores$percentile_league
        z_vec <- res$scores$z_league
        if (res$peer_groups$league > best_peer_n) {
          best_peer_n <- res$peer_groups$league
          best_z_type <- res$z_type$z_type
        }
      } else {
        pct_vec <- rep(NA_real_, length(rows))
        z_vec <- rep(NA_real_, length(rows))
      }

      for (i in seq_along(rows)) {
        obj <- rows[[i]]$ratings[[sp$field]]
        obj$percentile_league <- if (is.na(pct_vec[i])) NULL else pct_vec[i]
        obj$z_league <- if (is.na(z_vec[i])) NULL else z_vec[i]
        rows[[i]]$ratings[[sp$field]] <- obj
      }
      payload$boards[[w_key]]$rows <- rows
    }

    stats_meta[[stat_key]] <- list(
      z_type = best_z_type,
      lower_is_better = sp$lower_is_better,
      peer_groups = list(league = as.integer(best_peer_n)),
      sample_unit = sp$sample_unit,
      sample_minimum = sp$ranked_min,
      split_half_agreement = if (is_ranked_file) sp$r_at_ranked else sp$r_at_18,
      status = file_status,
      basis = "observed"
    )
  }

  payload$standard_scores <- build_standard_scores_block(season, stats_meta)$standard_scores
  payload
}
