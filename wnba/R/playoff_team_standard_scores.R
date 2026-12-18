# ==============================================================================
# R/playoff_team_standard_scores.R - ZS-1 standard_scores for WNBA team ratings
# in playoff_series_matchups.json (front-office#479, spec front-office#344
# docs/zscore-convention.md 3.1-3.6)
#
# `regularNetRtg` in playoff_series_matchups.json is a linear rescale of
# projected wins (leave unranked per owner rule on #479). Emits `null` for
# `regularNetRtgPercentileLeague` and `regularNetRtgZLeague` on each team under
# `teams.<abbr>`, plus a top-level `standard_scores` block with status "hidden".
# Pure functions; needs R/standard_scores.R sourced first.
# ==============================================================================

attach_playoff_team_standard_scores <- function(catalog, season,
                                                min_group = SS_MIN_GROUP) {
  if (is.null(catalog$teams) || !length(catalog$teams)) {
    stop("attach_playoff_team_standard_scores(): catalog$teams is empty")
  }
  season <- as.character(season)
  abbrs <- names(catalog$teams)

  for (a in abbrs) {
    tm <- catalog$teams[[a]]
    tm$regularNetRtgPercentileLeague <- NA_real_
    tm$regularNetRtgZLeague <- NA_real_
    tm$playoffNetRtgPercentileLeague <- NULL
    tm$playoffNetRtgZLeague <- NULL
    catalog$teams[[a]] <- tm
  }

  stats_meta <- list(
    regularNetRtg = list(
      z_type = "plain",
      lower_is_better = FALSE,
      peer_groups = list(league = 0L),
      sample_unit = "projected games",
      sample_minimum = NA_real_,
      split_half_agreement = NA_real_,
      status = "hidden",
      basis = "projection"
    )
  )
  catalog$standard_scores <- build_standard_scores_block(season, stats_meta)$standard_scores
  catalog
}
