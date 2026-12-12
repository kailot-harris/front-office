# Tests for mlb_live_wp_model.R (front-office#433): the site's own MLB live
# win-probability model. Inputs are a real game's play-by-play (fixture) and
# the committed export, web/public/data/live/live_wp_model.json.

if (!file.exists("config.R")) {
  if (!file.exists("../../config.R")) stop("Run tests from the repo root or tests/testthat/.", call. = FALSE)
  setwd(normalizePath("../..", winslash = "/"))
}
suppressPackageStartupMessages(library(testthat))
source("config.R")
source("mlb_live_wp_model.R")

model_path <- LWP_MODEL_PATH
model <- jsonlite::fromJSON(model_path, simplifyVector = FALSE)
tab_from_json <- function(t) {
  E <- model$encoding$lead_max
  a <- array(NA_real_, c(10L, 2L, 3L, 8L, 2L * E + 1L))
  for (i in 1:10) for (h in 1:2) for (o in 1:3) for (b in 1:8) a[i, h, o, b, ] <- unlist(t[[i]][[h]][[o]][[b]])
  a
}
tabs <- lapply(model$tables, tab_from_json)
rd <- list(
  top = do.call(rbind, lapply(model$run_distributions$top, unlist)),
  bottom = do.call(rbind, lapply(model$run_distributions$bottom, unlist))
)

test_that("the play-by-play request never asks for a win-probability field", {
  expect_false(grepl("prob|winexp|expectancy", LWP_PBP_FIELDS, ignore.case = TRUE))
  src <- paste(readLines("mlb_live_wp_model.R"), collapse = "\n")
  expect_false(grepl("winProbability|homeWinProbability|delta_home_win_exp", src))
})

test_that("a real game parses into a consistent chain of plate-appearance states", {
  js <- jsonlite::fromJSON("tests/fixtures/live_wp/playbyplay_778468.json", simplifyVector = FALSE)
  g <- lwp_parse_game(js, 778468L)
  expect_equal(nrow(g), length(js$allPlays))
  expect_equal(unlist(g[1, c("inning", "outs_pre", "bases_pre", "away_pre", "home_pre")], use.names = FALSE),
               c(1L, 0L, 0L, 0L, 0L))
  expect_true(g$top[1])
  # Within a half-inning the state before a plate appearance is the state after the last one.
  same_half <- c(FALSE, g$inning[-1] == g$inning[-nrow(g)] & g$top[-1] == g$top[-nrow(g)])
  expect_equal(g$outs_pre[same_half], g$outs_post[which(same_half) - 1L])
  expect_equal(g$bases_pre[same_half], g$bases_post[which(same_half) - 1L])
  expect_true(all(g$outs_pre[!same_half] == 0L))
  expect_true(all(g$away_pre[-1] == g$away_post[-nrow(g)]))
  expect_true(all(g$outs_pre %in% 0:2))
  o <- lwp_game_outcomes(g)
  expect_true(o$usable)
  expect_equal(o$home_won, as.integer(g$home_post[nrow(g)] > g$away_post[nrow(g)]))
})

test_that("2026 is held out: the fit seasons end before it", {
  fit_seasons <- unlist(model$fit$seasons)
  expect_true(all(fit_seasons < 2026L))
  expect_equal(unlist(model$held_out_seasons), 2026L)
  expect_false(any(LWP_FIT_SEASONS %in% LWP_HOLDOUT_SEASONS))
})

test_that("the exported tables are what the exported run distributions give", {
  expect_equal(dim(rd$top), c(24L, LWP_RUNS_CAP + 1L))
  expect_equal(rowSums(rd$top), rep(1, 24), tolerance = 1e-5)
  expect_equal(rowSums(rd$bottom), rep(1, 24), tolerance = 1e-5)
  rebuilt <- lwp_export_grid(lwp_we_table(rd, 2L))
  expect_equal(rebuilt, tabs$regular_season, tolerance = 2e-5)
  rebuilt_post <- lwp_export_grid(lwp_we_table(rd, 0L))
  expect_equal(rebuilt_post, tabs$postseason, tolerance = 2e-5)
})

test_that("the table follows the game's rules and moves the right way", {
  t <- tabs$regular_season
  E <- model$encoding$lead_max
  for (i in 1:10) for (h in 1:2) for (o in 1:3) for (b in 1:8) {
    expect_true(all(diff(t[i, h, o, b, ]) >= -1e-9))   # more lead, more win expectancy
  }
  # Bottom of the 9th or later with the home team ahead: game over.
  expect_true(all(t[9:10, 2, , , (E + 2):(2 * E + 1)] == 1))
  # A runner on third is worth more to the team batting: lower for home in the top half.
  expect_lt(t[5, 1, 1, 5, E + 1], t[5, 1, 1, 1, E + 1])
  expect_gt(t[5, 2, 1, 5, E + 1], t[5, 2, 1, 1, E + 1])
  # Tied at the first pitch: the home edge alone, a little above a coin flip.
  we0 <- t[1, 1, 1, 1, E + 1]
  expect_gt(we0, 0.5)
  expect_lt(we0, 0.6)
})

test_that("the pre-game shift reproduces the pre-game probability at the first pitch and fades", {
  we0 <- lwp_lookup(tabs$regular_season, 1L, TRUE, 0L, 0L, 0L)
  for (p in c(0.3, 0.5, 0.62)) expect_equal(lwp_shifted(we0, we0, p, 1), p, tolerance = 1e-12)
  expect_equal(lwp_remaining_fraction(1L, TRUE, 0L), 1)
  expect_equal(lwp_remaining_fraction(9L, FALSE, 2L), 1 / 54)
  expect_equal(lwp_remaining_fraction(11L, TRUE, 0L), 6 / 54)
  # The same state, a stronger home team: higher, but by less later in the game.
  early <- lwp_shifted(0.55, we0, 0.65, lwp_remaining_fraction(2L, TRUE, 0L)) - 0.55
  late <- lwp_shifted(0.55, we0, 0.65, lwp_remaining_fraction(8L, TRUE, 0L)) - 0.55
  expect_gt(early, late)
  expect_gt(late, 0)
})

test_that("the parity sample in the export matches the R functions", {
  for (cs in model$parity_sample[seq(1, length(model$parity_sample), by = 37)]) {
    t <- tabs[[cs$variant]]
    top <- cs$half == "top"
    we <- lwp_lookup(t, cs$inning, top, cs$outs, cs$bases, cs$lead)
    expect_equal(we, cs$table_wp)
    sh <- lwp_shifted(we, lwp_lookup(t, 1L, TRUE, 0L, 0L, 0L), cs$pregame_home_prob,
                      lwp_remaining_fraction(cs$inning, top, cs$outs))
    expect_equal(sh, cs$wp, tolerance = 1e-12)
  }
})
