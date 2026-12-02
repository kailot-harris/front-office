# ==============================================================================
# tests/fixtures/rotation_cards_fixture.R
# Test-only inputs for tests/test_rotation_cards.R (NBA_analytics#303). Nothing
# here is real data: players are "Test Pair Player ..." with ids 9300001 onwards
# and 9400001 onwards, and the model figures are toy values chosen so the
# ranking order is known in advance.
# ==============================================================================

# Model output in the shape of fit_rotation_models(): one row per pair x stat,
# pair-major (all 11 stats of pair 1 first). Every row has adjusted = 10 and a
# bootstrap SE that grows with the row index, so |adjusted| / se falls row by
# row and pair 1 holds the best 11 findings.
#   n_pairs: number of pairs
#   p_value: optional p-values (one per row); default the SE-based p
#   minutes: shared minutes, one per pair (recycled); default 500
make_card_fit <- function(n_pairs, p_value = NULL, minutes = 500) {
  stats <- ROTATION_STATS
  pair <- rep(seq_len(n_pairs), each = length(stats))
  n <- length(pair)
  idx <- seq_len(n)
  adjusted <- rep(10, n)
  se <- 1 + idx / 100
  mins <- rep_len(minutes, n_pairs)[pair]
  data.frame(
    team = "NYK", season = "2026-27",
    player_a_id = sprintf("93%05d", pair), player_a_name = sprintf("Test Pair Player A%d", pair),
    player_b_id = sprintf("94%05d", pair), player_b_name = sprintf("Test Pair Player B%d", pair),
    stat = rep(stats, n_pairs), minutes = mins, possessions = 2 * mins,
    floor = NA_real_, qualified = NA,
    adjusted = adjusted, interval_low = adjusted - 1.96 * se, interval_high = adjusted + 1.96 * se,
    se = se,
    p_value = if (is.null(p_value)) 2 * stats::pnorm(-adjusted / se) else p_value,
    p_value_bootstrap = NA_real_, raw = adjusted + 2, n_boot = 200L,
    stringsAsFactors = FALSE
  )
}

# Per-game minute margins for a parsed stints file, from a scoring timeline with
# one event at the end of each stint carrying the running score (home side).
fixture_minute_margins <- function(stints) {
  out <- list()
  for (g in stints$games) {
    st <- Filter(function(s) s$game_id == g$game_id, stints$stints)
    st <- st[order(vapply(st, `[[`, numeric(1), "end_clock"))]
    team <- cumsum(vapply(st, function(s) as.numeric(s$team_points), numeric(1)))
    opp <- cumsum(vapply(st, function(s) as.numeric(s$opponent_points), numeric(1)))
    home <- if (isTRUE(g$is_home)) team else opp
    away <- if (isTRUE(g$is_home)) opp else team
    out[[g$game_id]] <- rotation_minute_margins(
      vapply(st, `[[`, numeric(1), "end_clock"), home, away, g$is_home, g$periods,
      g$team_points - g$opponent_points)
  }
  out
}
