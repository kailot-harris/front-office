# ==============================================================================
# tests/test_live_wp_parity.R - R-side live WP parity & injury model tests (#352)
#
# Offline (base R + jsonlite only, zero cache/ reads):
#   1. Evaluates tests/fixtures/live/wp_parity_cases.json in R (R/live_wp.R)
#      and verifies every case matches expected_wp within 0.005 (actual < 1e-6),
#      plus end-of-quarter heave and intentional foul detectors.
#   2. Verifies tip-off gate (within 0.01 of logged pre-game probability).
#   3. Verifies build_live_player_values() and live_injury_adjustment() on
#      a small synthetic fixture (no cache reads).
#
# Usage: Rscript tests/test_live_wp_parity.R
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE) else base
})

source(file.path(REPO_ROOT, "R", "live_wp.R"))

failures <- 0L
checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) {
    cat(sprintf("  PASS  %s\n", label))
  } else {
    failures <<- failures + 1L
    cat(sprintf("  FAIL  %s\n", label))
  }
}

fx <- jsonlite::fromJSON(file.path(REPO_ROOT, "tests", "fixtures", "live", "wp_parity_cases.json"),
                         simplifyVector = FALSE)
sigma <- as.numeric(fx$sigma)

for (c in fx$cases) {
  wp <- live_home_wp(
    state             = c$state,
    lead              = as.numeric(c$lead),
    period            = as.integer(c$period),
    clock_sec         = as.numeric(c$clock_sec),
    margin            = as.numeric(c$margin),
    sigma             = sigma,
    possession_points = as.numeric(c$possession_points),
    injury_adj        = as.numeric(c$injury_adj)
  )
  diff <- abs(wp - as.numeric(c$expected_wp))
  ok(sprintf("parity[%s]: R=%.6f vs fixture=%.6f (diff=%.2e < 0.005)", c$id, wp, c$expected_wp, diff),
     diff < 1e-5)

  heave <- live_is_eoq_heave(c$period, c$clock_sec, c$play_text %||% "")
  ok(sprintf("eoq_heave[%s] == %s", c$id, c$expected_eoq_heave),
     identical(heave, isTRUE(c$expected_eoq_heave)))

  intfoul <- live_is_intentional_foul(c$period, c$clock_sec, c$lead, c$play_text %||% "", c$play_type %||% "")
  ok(sprintf("intentional_foul[%s] == %s", c$id, c$expected_intentional_foul),
     identical(intfoul, isTRUE(c$expected_intentional_foul)))
}

# Tip-off gate: within 0.01 of logged pre-game probability
pm1 <- live_pregame_margin(predicted_margin = 4.0, predicted_home_win_prob = pnorm(4.0 / sigma), sigma = sigma)
ok("tip-off gate passes with logged_margin when consistent",
   identical(pm1$source, "logged_margin") &&
     abs(live_home_wp("pre", 0, 1, 720, pm1$margin, sigma) - pnorm(4.0 / sigma)) < 1e-6)

pm2 <- live_pregame_margin(predicted_margin = 4.0, predicted_home_win_prob = 0.72, sigma = sigma)
ok("tip-off gate backs out implied margin when logged prob differs by > 1 pt",
   identical(pm2$source, "implied_by_logged_prob") &&
     abs(live_home_wp("pre", 0, 1, 720, pm2$margin, sigma) - 0.72) < 1e-6)

# Player value model + injury adjustment
rapm_fx <- data.frame(
  player_name = c("Star Home", "Star Away", "Bench Guy", paste0("Pool ", 1:10)),
  possessions = c(4000, 4000, 1200, rep(1000, 10)),
  total_rapm  = c(5.0, 4.0, -1.5, seq(-2.0, 2.5, length.out = 10)),
  stringsAsFactors = FALSE
)
pb_fx <- data.frame(
  athlete_id = c("1001", "2002", "3003"),
  athlete_display_name = c("Star Home", "Star Away", "Bench Guy"),
  team_abbreviation = c("OKC", "BOS", "OKC"),
  minutes = c(36, 36, 12),
  did_not_play = c(FALSE, FALSE, FALSE),
  game_date = c("2026-12-01", "2026-12-01", "2026-12-01"),
  stringsAsFactors = FALSE
)
pv <- build_live_player_values(rapm_fx, pb_fx, attenuation = 0.75)
ok("build_live_player_values produces positive impact_pts for above-replacement stars",
   pv$n_players == 2L &&
     pv$by_athlete_id[["1001"]]$impact_pts > pv$by_athlete_id[["2002"]]$impact_pts &&
     is.null(pv$by_athlete_id[["3003"]]))

adj_home_out <- live_injury_adjustment(home_out_ids = "1001", away_out_ids = character(0), by_athlete_id = pv$by_athlete_id)
adj_away_out <- live_injury_adjustment(home_out_ids = character(0), away_out_ids = "2002", by_athlete_id = pv$by_athlete_id)
ok("live_injury_adjustment shifts home margin negative when home star out and positive when away star out",
   adj_home_out < 0 && adj_away_out > 0 && abs(adj_home_out) > abs(adj_away_out))

cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
