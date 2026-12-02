# ==============================================================================
# tests/fixtures/rotation_models_synthetic.R
# TEST-ONLY synthetic stints files in the C0 contract shape
# (docs/rotations_contract.md section 1) for tests/test_rotation_models.R.
# Made-up players ("Synthetic Player NN", ids 9200001..) and games (ids
# 92000001..). Nothing here is real data; never copy its output into
# web/public/data/.
#
# The offensive rebound probability is built to be exactly additive:
#   P(OREB | chance) = base + sum of the five players' OREB effects
#                      + pair_effect if the chosen pair is on together
# so oreb_rate's true pair effect is 100 * pair_effect percentage points, the
# quantity the ridge pair term estimates.
# ==============================================================================

rot_make_stint <- function(stint_id, game_id, game_date, period, start_clock, end_clock,
                           possessions, team_points, opponent_points, opponent,
                           lineup, counts, oreb_chances, dreb_chances, opp) {
  fields <- c("fga_rim", "fgm_rim", "fga_mid", "fgm_mid", "fga_three", "fgm_three",
              "fta", "ftm", "ast", "tov", "oreb", "dreb")
  pcs <- lapply(seq_along(lineup), function(j) {
    p <- list(player_id = lineup[[j]])
    for (f in fields) p[[f]] <- if (is.null(counts[[f]])) 0 else counts[[f]][[j]]
    p
  })
  list(stint_id = stint_id, game_id = game_id, game_date = game_date, period = period,
       start_clock = start_clock, end_clock = end_clock,
       minutes = (end_clock - start_clock) / 60, possessions = possessions,
       team_points = team_points, opponent_points = opponent_points,
       team_margin = team_points - opponent_points, opponent = opponent,
       lineup = as.list(lineup), player_counts = pcs,
       oreb_chances = oreb_chances, dreb_chances = dreb_chances,
       opponent_shooting = opp)
}

# n_games x ~22 stints. pair_effect: NULL for no pair effects at all, or
# list(a = <player index>, b = <player index>, size = <probability shift>).
make_synthetic_rotation_file <- function(seed = 1, n_games = 82, n_players = 15,
                                         pair_effect = NULL, player_sd = 0.01) {
  set.seed(seed)
  ids <- sprintf("92%05d", seq_len(n_players))
  # Rotation weights: five starters, five regulars, the rest end of bench.
  pw <- c(rep(6, 5), rep(3, 5), rep(0.6, max(0, n_players - 10)))[seq_len(n_players)]
  usage_w <- stats::runif(n_players, 0.7, 1.4)
  oreb_eff <- stats::rnorm(n_players, 0, player_sd)
  dreb_eff <- stats::rnorm(n_players, 0, player_sd)
  pair_ids <- if (is.null(pair_effect)) NULL else ids[c(pair_effect$a, pair_effect$b)]

  stints <- list(); games <- list(); n <- 0L
  for (g in seq_len(n_games)) {
    gid <- sprintf("92%06d", g)
    gdate <- format(as.Date("2026-10-21") + 2 * g)
    opp_code <- c("BOS", "MIA", "DEN", "PHX")[(g %% 4) + 1]
    tp_game <- 0; op_game <- 0
    for (per in 1:4) {
      k <- sample(5:6, 1)
      cuts <- sort(sample(30:690, k - 1))
      edges <- (per - 1) * 720 + c(0, cuts, 720)
      for (s in seq_len(k)) {
        lu_idx <- sample(n_players, 5, prob = pw)
        lu <- ids[lu_idx]
        mins <- (edges[s + 1] - edges[s]) / 60
        P <- stats::rpois(1, 2.05 * mins)
        # Offense: turnovers, shots, free throws, shared out among the five by usage.
        tov <- stats::rbinom(1, P, 0.13)
        fga <- P - tov
        zone <- as.vector(stats::rmultinom(1, fga, c(0.33, 0.27, 0.40)))
        mk <- c(stats::rbinom(1, zone[1], 0.63), stats::rbinom(1, zone[2], 0.42),
                stats::rbinom(1, zone[3], 0.36))
        fta <- stats::rpois(1, 0.28 * P); ftm <- stats::rbinom(1, fta, 0.78)
        ast <- stats::rbinom(1, sum(mk), 0.6)
        chances <- fga - sum(mk)
        p_or <- 0.27 + sum(oreb_eff[lu_idx]) +
          if (!is.null(pair_ids) && all(pair_ids %in% lu)) pair_effect$size else 0
        oreb <- stats::rbinom(1, chances, min(max(p_or, 0.01), 0.99))
        # Opponent.
        o_fga <- stats::rbinom(1, P, 0.87)
        o_fg3a <- stats::rbinom(1, o_fga, 0.40)
        o_fg3m <- stats::rbinom(1, o_fg3a, 0.36)
        o_fg2m <- stats::rbinom(1, o_fga - o_fg3a, 0.53)
        o_fta <- stats::rpois(1, 0.28 * P); o_ftm <- stats::rbinom(1, o_fta, 0.78)
        d_ch <- o_fga - o_fg2m - o_fg3m
        p_dr <- 0.73 + sum(dreb_eff[lu_idx])
        dreb <- stats::rbinom(1, d_ch, min(max(p_dr, 0.01), 0.99))

        uw <- usage_w[lu_idx] / sum(usage_w[lu_idx])
        split <- function(total, w = uw) as.vector(stats::rmultinom(1, total, w))
        # Makes go to the shooters who attempted them, zone by zone.
        assign_zone <- function(att, made) {
          a <- split(att)
          m <- if (made > 0) as.vector(stats::rmultinom(1, made, a / max(1, sum(a)))) else rep(0, 5)
          if (att > 0 && made > 0) m <- pmin(m, a)
          # rmultinom can over-assign a slot; push any excess to slots with room.
          short <- made - sum(m)
          while (short > 0) { j <- which(m < a)[1]; m[j] <- m[j] + 1; short <- short - 1 }
          list(a = a, m = m)
        }
        rim <- assign_zone(zone[1], mk[1]); mid <- assign_zone(zone[2], mk[2])
        thr <- assign_zone(zone[3], mk[3])
        ft_a <- split(fta)
        ft_m <- rep(0, 5); left <- ftm
        while (left > 0) { j <- sample(which(ft_m < ft_a), 1); ft_m[j] <- ft_m[j] + 1; left <- left - 1 }
        counts <- list(fga_rim = rim$a, fgm_rim = rim$m, fga_mid = mid$a, fgm_mid = mid$m,
                       fga_three = thr$a, fgm_three = thr$m, fta = ft_a, ftm = ft_m,
                       ast = split(ast, rep(0.2, 5)), tov = split(tov),
                       oreb = split(oreb, rep(0.2, 5)), dreb = split(dreb, rep(0.2, 5)))
        tp <- 2 * (mk[1] + mk[2]) + 3 * mk[3] + ftm
        op <- 2 * o_fg2m + 3 * o_fg3m + o_ftm
        tp_game <- tp_game + tp; op_game <- op_game + op
        n <- n + 1L
        stints[[n]] <- rot_make_stint(
          sprintf("%s-%d-%d", gid, per, s), gid, gdate, per, edges[s], edges[s + 1],
          P, tp, op, opp_code, lu, counts, chances, d_ch,
          list(fga = o_fga, fgm = o_fg2m + o_fg3m, fg3a = o_fg3a, fg3m = o_fg3m,
               fta = o_fta, ftm = o_ftm))
      }
    }
    games[[g]] <- list(game_id = gid, game_date = gdate, opponent = opp_code,
                       is_home = (g %% 2) == 1, periods = 4L,
                       team_points = tp_game, opponent_points = op_game)
  }
  list(team = "NYK", season = "2026-27", generated_at = "2026-12-01T00:00:00Z",
       players = lapply(seq_len(n_players), function(i)
         list(player_id = ids[i], player_name = sprintf("Synthetic Player %02d", i),
              position = NULL)),
       games = games, stints = stints)
}
