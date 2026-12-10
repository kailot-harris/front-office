# ==============================================================================
# tests/testthat/test-elo-ship-231.R -- MLB-Analytics#231
#
# The production game model ships Test A (rating carry-over) plus the SB-8c
# step 2 settings. These tests check (1) config.R and get_elo_params() carry
# the shipped values and (2) on a small fixed fixture the production chain
# (run_elo_chain()) gives the research engine's probabilities
# (tools/model_upgrade/fast_engine.R fe_chain() with sb8c_models.R
# pm_pitcher_prior()) to within 1e-9. Fixture only; never reads the cache.
# ==============================================================================

if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages({
  library(testthat)
  library(dplyr)
})
source("config.R")
source("mlb_elo_engine.R")
source("tools/model_upgrade/fast_engine.R")
source("tools/model_upgrade/sb8c_models.R")

# ---- fixture -----------------------------------------------------------------
# Three seasons, six teams, ~90 games each. Fixed seed. Includes an opener-like
# pitcher (very short starts), games without a starter line, idle days of
# varying length (rest 0..3+), and pitchers who start in one season only.
mk_fixture_season <- function(season, n_games = 90L) {
  set.seed(231L + season)
  teams <- 101:106
  day <- 0L
  rows <- vector("list", n_games)
  for (g in seq_len(n_games)) {
    day <- day + sample(c(0L, 1L, 1L, 1L, 2L, 4L), 1)
    pair <- sample(teams, 2)
    hs <- sample(0:10, 1); as <- sample(0:10, 1)
    if (hs == as) hs <- hs + 1L
    rows[[g]] <- data.frame(
      game_pk = season * 1000L + g, season = season, game_type = "R",
      official_date = format(as.Date(sprintf("%d-04-01", season)) + day),
      game_start = sprintf("%sT%02d:%02d:00Z", format(as.Date(sprintf("%d-04-01", season)) + day),
                           12L + g %/% 60L, g %% 60L),
      status = "Final", home_team_id = pair[1], away_team_id = pair[2],
      home_team_name = paste("Team", pair[1]), away_team_name = paste("Team", pair[2]),
      home_score = hs, away_score = as, stringsAsFactors = FALSE)
  }
  sched <- do.call(rbind, rows)
  # Pitcher pools: three regulars per team that persist across seasons, plus
  # one per team that is new each season. Pitcher 9001 is an opener.
  pool <- function(team) c(team * 10L + 1:3, season * 10L + (team - 100L))
  pit <- list()
  for (g in seq_len(n_games)) {
    for (side in c("home", "away")) {
      team <- if (side == "home") sched$home_team_id[g] else sched$away_team_id[g]
      if (runif(1) < 0.05) next                     # no starter line for this side
      opener <- team == 101L && runif(1) < 0.35
      pid <- if (opener) 9001L else sample(pool(team), 1)
      outs <- if (opener) sample(2:5, 1) else sample(9:24, 1)
      pit[[length(pit) + 1L]] <- data.frame(
        game_pk = sched$game_pk[g], side = side, pitcher_id = pid, appearance = 1L,
        k = sample(0:10, 1), outs = outs, bb = sample(0:4, 1), h = sample(0:9, 1),
        r = sample(0:6, 1), hr = sample(0:2, 1), stringsAsFactors = FALSE)
    }
  }
  list(season = season, schedule = sched, pitching = do.call(rbind, pit))
}

# Same inputs in the production shapes (as tools/model_upgrade/carryover.R
# co_run_season() builds them).
to_production_inputs <- function(d) {
  s <- d$schedule
  sched <- data.frame(game_pk = s$game_pk, game_type = s$game_type, game_date = s$game_start,
                      season = as.character(d$season), home_team_id = s$home_team_id,
                      away_team_id = s$away_team_id, home_team_name = s$home_team_name,
                      away_team_name = s$away_team_name, home_score = s$home_score,
                      away_score = s$away_score, stringsAsFactors = FALSE)
  st <- d$pitching
  starters <- data.frame(game_pk = st$game_pk, side = st$side, pitcher_id = as.character(st$pitcher_id),
                         k = st$k, outs = st$outs, bb = st$bb, h = st$h, r = st$r, hr = st$hr,
                         ip = st$outs / 3, stringsAsFactors = FALSE)
  list(sched = sched, starters = starters)
}

fixture_seasons <- 2031:2034
fixture <- setNames(lapply(fixture_seasons, mk_fixture_season), as.character(fixture_seasons))

shipped_par <- list(k = 4, hfa = 20, travel = -0.31, rest = 2.3, blend = 3.5,
                    w_pitcher = 0.10, w_team = 0.025, init_rgs = 50)

# ---- settings ------------------------------------------------------------------
test_that("#231 settings load from config.R", {
  expect_equal(MLB_ELO_HOME_FIELD_ADVANTAGE, 20)
  expect_equal(MLB_ELO_TEAM_RGS_WEIGHT, 0.025)
  expect_equal(MLB_ELO_STARTING_PITCHER_BLEND_COEF, 3.5)
  expect_equal(MLB_ELO_CARRYOVER_KEPT, 0.5)
  expect_equal(MLB_ELO_PITCHER_PRIOR_R, 10)
  # unchanged by step 2
  expect_equal(MLB_ELO_K_FACTOR, 4)
  expect_equal(MLB_ELO_PITCHER_RGS_WEIGHT, 0.10)
  expect_equal(MLB_ELO_REST_POINT_VALUE, 2.3)
  expect_equal(MLB_ELO_TRAVEL_PENALTY_COEFFICIENT, -0.31)
  expect_equal(MLB_ELO_PITCHER_PRIOR_WEIGHTS, c(5, 4, 3))

  p <- get_elo_params()
  expect_equal(p$hfa, 20)
  expect_equal(p$team_rgs_weight, 0.025)
  expect_equal(p$pitcher_blend_coef, 3.5)
  expect_equal(p$carryover_kept, 0.5)
  expect_equal(p$pitcher_prior_r, 10)
  expect_equal(p$k_factor, 4)
  expect_equal(p$pitcher_rgs_weight, 0.10)
  expect_gte(p$history_seasons, 3L)   # the prior reads S-1..S-3
})

test_that("the research engine defaults read the same settings, apart from its fixed team weight", {
  fp <- fe_default_par()
  expect_equal(fp$hfa, shipped_par$hfa)
  expect_equal(fp$blend, shipped_par$blend)
  expect_equal(fp$rest, shipped_par$rest)
  expect_equal(fp$travel, shipped_par$travel)
})

# ---- parity --------------------------------------------------------------------
test_that("production chain matches the research engine within 1e-9 (Test A + step 2)", {
  params <- get_elo_params()
  prod <- list()
  inputs <- lapply(fixture, to_production_inputs)
  # Chain every prefix so each season's probabilities are checked, not only the last.
  for (s in fixture_seasons) {
    keep <- as.character(fixture_seasons[fixture_seasons <= s])
    prod[[as.character(s)]] <- run_elo_chain(inputs[keep], params, NULL)$exact
  }

  prep <- lapply(fixture, fe_prepare)
  research <- fe_chain(prep, fixture_seasons, kept = 0.5, par_fn = function(s) shipped_par,
                       prior_fn = function(s) pm_pitcher_prior(prep, s, R = 10))

  diffs <- vapply(as.character(fixture_seasons), function(s) {
    a <- prod[[s]]; b <- research[[s]]$games
    expect_identical(as.numeric(a$game_pk), as.numeric(b$game_pk))
    max(abs(a$home_win_prob - b$p))
  }, numeric(1))
  message(sprintf("#231 fixture parity: %d games, max |p_prod - p_research| by season: %s",
                  sum(vapply(prod, nrow, integer(1))),
                  paste(sprintf("%s=%.3g", names(diffs), diffs), collapse = ", ")))
  expect_true(all(diffs < 1e-9))

  # The fixture exercises what the new code adds: carry-over moves season-start
  # ratings and the prior covers returning starters.
  no_carry <- params; no_carry$carryover_kept <- 0
  expect_gt(max(abs(run_elo_chain(inputs, no_carry, NULL)$exact$home_win_prob -
                      prod[["2034"]]$home_win_prob)), 1e-3)
  expect_gt(length(pm_pitcher_prior(prep, 2034, R = 10)), 10L)
})

test_that("carry-over and prior pieces match the research functions", {
  fin <- c("101" = 1530, "102" = 1490, "103" = 1480, "104" = 1500)
  expect_equal(elo_carryover_start(fin, 0.5), fe_carry(fin, 0.5), tolerance = 0)
  expect_null(elo_carryover_start(fin, 0))
  expect_null(elo_carryover_start(NULL, 0.5))

  prep <- lapply(fixture, fe_prepare)
  params <- get_elo_params()
  starts <- lapply(fixture, function(d) {
    x <- to_production_inputs(d)
    elo_completed_starts(x$sched, x$starters, params$gs_weights)
  })
  ours <- elo_pitcher_prior(list(starts[["2033"]], starts[["2032"]], starts[["2031"]]), R = 10)
  theirs <- pm_pitcher_prior(prep, 2034, R = 10)
  expect_setequal(names(ours), names(theirs))
  expect_lt(max(abs(ours[names(theirs)] - theirs)), 1e-12)
  expect_identical(elo_pitcher_prior(list(NULL, NULL, NULL), R = 10), numeric())
})

test_that("a season's probabilities ignore its own and later results (pre-game only)", {
  params <- get_elo_params()
  inputs <- lapply(fixture, to_production_inputs)
  base <- run_elo_chain(inputs, params, NULL)$exact
  alt <- inputs
  n <- nrow(alt[["2034"]]$sched)
  alt[["2034"]]$sched$home_score[41:n] <- 0L
  alt[["2034"]]$sched$away_score[41:n] <- 12L
  moved <- run_elo_chain(alt, params, NULL)$exact
  expect_identical(base$home_win_prob[1:41], moved$home_win_prob[1:41])
  expect_false(identical(base$home_win_prob[42:n], moved$home_win_prob[42:n]))
})

test_that("the playoff series simulators use the game model's home field and starter blend", {
  sim <- paste(readLines("mlb_series_simulator.R", warn = FALSE), collapse = "\n")
  expect_match(sim, "hfa_elo <- MLB_ELO_HOME_FIELD_ADVANTAGE", fixed = TRUE)
  expect_match(sim, "sp_blend * (sp_a$rGS - sp_b$rGS)", fixed = TRUE)

  # The in-browser copy cannot read config.R, so its constants must match it.
  tsx <- paste(readLines("web/components/PlayoffSeriesClient.tsx", warn = FALSE), collapse = "\n")
  num_before <- function(pattern) {
    m <- regmatches(tsx, regexpr(pattern, tsx))
    expect_length(m, 1L)
    as.numeric(regmatches(m, regexpr("[0-9]+[.]?[0-9]*", m)))
  }
  hfa_ts <- num_before("const hfaElo = [0-9.]+;")
  blend_ts <- num_before("[0-9.]+ [*] [(]spA[.]rGS - spB[.]rGS[)]")
  expect_equal(hfa_ts, MLB_ELO_HOME_FIELD_ADVANTAGE)
  expect_equal(blend_ts, MLB_ELO_STARTING_PITCHER_BLEND_COEF)
})
