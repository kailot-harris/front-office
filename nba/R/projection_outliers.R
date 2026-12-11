# ==============================================================================
# R/projection_outliers.R - the legacy projection outlier flag (front-office#422)
#
# is_outlier on projections_season_players.json is TRUE when any of the four
# league-wide z-scores on the projected per-game values reaches the threshold:
# points, rebounds, assists or their sum (pra_zscore). Until 2026-12-11 the
# sum was left out, while web/tests/contracts/invariants.test.ts included it;
# the owner chose to include it (#422 option 1), so the flag also matches the
# tinted PRA z-score cell on the Players table.
#
# The z-scores are already rounded to 2 dp, so the test is |z| >= 2.00 on the
# published value, as everywhere else (docs/zscore-convention.md). NA never
# sets the flag. Used by season_simulator.R; tested by
# tests/test_projection_outliers.R.
# ==============================================================================

PROJ_OUTLIER_ABS_Z <- 2.0

projection_is_outlier <- function(pts_z, reb_z, ast_z, pra_z, abs_z = PROJ_OUTLIER_ABS_Z) {
  hit <- function(z) !is.na(z) & abs(z) >= abs_z
  hit(pts_z) | hit(reb_z) | hit(ast_z) | hit(pra_z)
}
