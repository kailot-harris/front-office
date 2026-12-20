# ==============================================================================
# R/espn_pbp_seasons.R  (WNBA_analytics#403, #407)
#
# One rule, shared by the writer (pbp_engine.R) and by any stage that reads
# cache/wnba_espn_pbp_cache.rds directly (build_coaching_dataset.R): which
# seasons a usable play-by-play cache must hold.
#
# "Expected" means every requested season before `current_season`. Each of those
# is finished, so its season file exists and never changes. The current season is
# deliberately not required: in the off-season, or right after CURRENT_SEASON
# moves on, it has no rows yet.
#
# Returns the expected seasons the table lacks (integer(0) when it is complete).
# A value that is not a table with a `season` column lacks all of them.
# ==============================================================================
.wnba_espn_pbp_missing_seasons <- function(pbp, seasons, current_season) {
  expected <- suppressWarnings(as.integer(seasons))
  expected <- expected[!is.na(expected) & expected < as.integer(current_season)]
  if (!is.data.frame(pbp) || !"season" %in% names(pbp)) return(expected)
  setdiff(expected, unique(suppressWarnings(as.integer(pbp$season))))
}
