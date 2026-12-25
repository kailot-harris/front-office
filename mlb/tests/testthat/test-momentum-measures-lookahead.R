test_that("momentum measures study functions have zero look-ahead and catch all 12 planted mutations", {
  root <- normalizePath(file.path(testthat::test_path(), "..", ".."), winslash = "/")
  source(file.path(root, "R", "momentum_measures.R"))

  set.seed(156)
  teams <- c("T1", "T2", "T3", "T4", "T5", "T6")
  rows <- list()
  gid <- 1L
  for (yr in c(2024L, 2025L, 2026L)) {
    dates <- seq.Date(as.Date(sprintf("%d-04-01", yr)), by = "1 day", length.out = 30)
    for (d in seq_along(dates)) {
      perm <- sample(teams)
      for (p in c(1L, 3L, 5L)) {
        rows[[length(rows) + 1L]] <- data.frame(
          game_id = sprintf("G%04d", gid),
          season = yr,
          game_date = dates[d],
          home_team = perm[p],
          away_team = perm[p + 1L],
          home_score = rpois(1, 4.5),
          away_score = rpois(1, 4.2),
          stringsAsFactors = FALSE
        )
        gid <- gid + 1L
      }
    }
  }
  games <- do.call(rbind, rows)
  panel <- tune_input(games, min_games = 10L)

  # blocked_seasons refusal
  expect_error(tune_input(games, min_games = 10L, blocked_seasons = 2026L), "blocked season")

  # Mutation E: min_games mask (1..9 must be NA, 10+ finite)
  t1 <- panel[panel$team == "T1" & panel$season == 2025L, ]
  expect_true(all(is.na(t1$rd__impulse[1:9])))
  expect_true(is.finite(t1$rd__impulse[10]))

  # Mutation D & I: future window is strictly (k+1)..(k+10), not k:(k+9) or (k+1)..(k+11)
  d15 <- as.Date("2025-04-15")
  games_mut <- games
  after_d15 <- games_mut$season == 2025L & games_mut$game_date > d15
  games_mut$home_score[after_d15] <- games_mut$home_score[after_d15] + 5L
  panel_mut <- tune_input(games_mut, min_games = 10L)
  t1_mut <- panel_mut[panel_mut$team == "T1" & panel_mut$season == 2025L, ]
  feat_cols <- grep("__", names(t1), value = TRUE)
  expect_equal(t1[15, feat_cols], t1_mut[15, feat_cols], tolerance = 1e-12)
  expect_false(isTRUE(all.equal(t1$win10_beyond_elo[15], t1_mut$win10_beyond_elo[15])))

  # Mutation L: std_rd_pg at k=15 must not leak games > k=15
  expect_equal(t1$std_rd_pg[15], t1_mut$std_rd_pg[15], tolerance = 1e-12)

  # Negative control (Mutation I): mutating games > k+10 (d25) must NOT change k=15 target
  d25 <- as.Date("2025-04-25")
  games_far <- games
  after_d25 <- games_far$season == 2025L & games_far$game_date > d25
  games_far$home_score[after_d25] <- games_far$home_score[after_d25] + 5L
  panel_far <- tune_input(games_far, min_games = 10L)
  t1_far <- panel_far[panel_far$team == "T1" & panel_far$season == 2025L, ]
  expect_equal(t1$win10_beyond_elo[15], t1_far$win10_beyond_elo[15], tolerance = 1e-12)

  # Mutation F: calc_rolling_pythag default exp_val = 1.83
  expect_equal(calc_rolling_pythag(c(5, 3), c(2, 4)), calc_rolling_pythag(c(5, 3), c(2, 4), exp_val = 1.83))
  expect_false(isTRUE(all.equal(calc_rolling_pythag(c(5, 3), c(2, 4))[2],
                                calc_rolling_pythag(c(5, 3), c(2, 4), exp_val = 2.0)[2])))

  # Full-name & franchise canonicalization (2025->2026 Elo carryover)
  expect_equal(canonical_mlb_team(c("OAK", "FLO", "MON", "ARIZONA DIAMONDBACKS", "ATHLETICS")),
               c("ATH", "MIA", "WSN", "ARI", "ATH"))

  # Mutation J, K, M, N: Elo parameters (hfa=24, k_factor=6, regress=1/3, pre_elo != post_elo)
  g_elo <- compute_mlb_elo(games)
  expect_false(isTRUE(all.equal(g_elo$home_pre_elo, g_elo$home_post_elo)))
  g_hfa0 <- compute_mlb_elo(games, hfa = 0)
  expect_false(isTRUE(all.equal(g_elo$home_win_prob, g_hfa0$home_win_prob)))
  g_k4 <- compute_mlb_elo(games, k_factor = 4)
  expect_false(isTRUE(all.equal(g_elo$home_post_elo, g_k4$home_post_elo)))
  g_noreg <- compute_mlb_elo(games, regress = 0)
  expect_false(isTRUE(all.equal(g_elo$home_pre_elo[g_elo$season == 2025L], g_noreg$home_pre_elo[g_noreg$season == 2025L])))

  # Mutation O: win10_beyond_elo uses elo_wp (not raw win)
  expect_false(isTRUE(all.equal(t1$win10_beyond_elo[15], mean(t1$win[16:25]))))

  # Mutation P & Q: run_fit() and run_holdout()
  fit_p <- panel[panel$season %in% c(2024L, 2025L), ]
  hold_p <- panel[panel$season == 2026L, ]
  rf <- run_fit(fit_p, c("elo__impulse", "pythag10"), "win10_beyond_elo", n_boot = 50L)
  expect_true(rf$best_feature %in% c("elo__impulse", "pythag10"))
  rh <- run_holdout(fit_p, hold_p, rf$best_feature, "win10_beyond_elo", n_boot = 50L)
  expect_true(is.finite(rh$rmse_diff))
  expect_true(rh$n_rows > 0L)
})
