# ==============================================================================
# tests/test_playoff_sim_determinism.R
# Verifies deterministic RNG seeding, .Random.seed restoration, and non-degenerate
# Monte Carlo variation for playoff_simulator.R and playoff_odds_engine.R.
# ==============================================================================

failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) {
    cat(sprintf("[PASS] %s%s\n", label, if (!is.null(detail)) paste0("  -- ", detail) else ""))
  } else {
    cat(sprintf("[FAIL] %s%s\n", label, if (!is.null(detail)) paste0("  -- ", detail) else ""))
    failures <<- failures + 1L
  }
}

Sys.setenv(NFL_DISCORD_WEBHOOK = "")
source("playoff_odds_engine.R")

cat("=== Playoff Simulator & Odds Engine Determinism Tests ===\n")

# ---- 1. .simulate_bracket() determinism & RNG state preservation ----
afc_teams <- names(NFL_DIVISIONS)[grepl("^AFC", NFL_DIVISIONS)][1:7]
nfc_teams <- names(NFL_DIVISIONS)[grepl("^NFC", NFL_DIVISIONS)][1:7]
seed_tables <- list(
  AFC = data.frame(seed = 1:7, team = afc_teams, power_rating = rep(0, 7), stringsAsFactors = FALSE),
  NFC = data.frame(seed = 1:7, team = nfc_teams, power_rating = rep(0, 7), stringsAsFactors = FALSE)
)

set.seed(999L)
expected_next <- runif(1)
set.seed(999L)

b1 <- .simulate_bracket(seed_tables, n_sims = 40L)
actual_next <- runif(1)
b2 <- .simulate_bracket(seed_tables, n_sims = 40L)
b3 <- .simulate_bracket(seed_tables, n_sims = 40L, seed = 101L)

ok("PS-1 .simulate_bracket() is identical across consecutive default-seed runs",
   identical(b1, b2))
ok("PS-2 .simulate_bracket() varies with a different seed",
   !identical(b1, b3))
ok("PS-3 .simulate_bracket() restores caller .Random.seed on exit",
   identical(actual_next, expected_next))
ok("PS-4 .simulate_bracket() advances RNG across sims (non-degenerate SB winners)",
   sum(b1$sb_wins > 0L) >= 2L,
   sprintf("%d distinct SB winners in 40 sims", sum(b1$sb_wins > 0L)))

# ---- 2. .simulate_one_season() & run_playoff_odds_engine() determinism ----
tmp_dir <- tempfile("nfl_sim_det_")
dir.create(tmp_dir, recursive = TRUE)
on.exit(unlink(tmp_dir, recursive = TRUE), add = TRUE)

CACHE_TEAM_RATINGS <- file.path(tmp_dir, "team_ratings.rds")
CACHE_SCHEDULES <- file.path(tmp_dir, "schedules.rds")
CACHE_PLAYOFF_ODDS <- file.path(tmp_dir, "playoff_odds.rds")
CACHE_PLAYOFF_SIMULATION <- file.path(tmp_dir, "playoff_sim.rds")
N_SEASON_SIMULATIONS <- 12L
N_SIMULATIONS <- 20L

all_teams <- names(NFL_TEAMS)
saveRDS(data.frame(team = all_teams, power_rating = rep(0, length(all_teams)), stringsAsFactors = FALSE),
        CACHE_TEAM_RATINGS)

# Build a minimal schedule: 16 completed games + 16 remaining games so tiebreakers & RNG both run
sch <- data.frame(
  season = CURRENT_SEASON,
  game_type = "REG",
  home_team = c(all_teams[1:16], all_teams[17:32]),
  away_team = c(all_teams[17:32], all_teams[1:16]),
  home_score = c(rep(21, 16), rep(NA_real_, 16)),
  away_score = c(rep(14, 16), rep(NA_real_, 16)),
  stringsAsFactors = FALSE
)
saveRDS(sch, CACHE_SCHEDULES)

set.seed(777L)
expected_after <- runif(1)
set.seed(777L)

s1 <- .simulate_one_season(seed = 42L)
actual_after <- runif(1)
s2 <- .simulate_one_season(seed = 42L)
s3 <- .simulate_one_season(seed = 99L)

ok("PO-1 .simulate_one_season(seed=42L) returns 14 teams and is reproducible",
   length(s1) == 14L && identical(s1, s2))
ok("PO-2 .simulate_one_season() varies with a different seed",
   !identical(s1, s3))
ok("PO-3 .simulate_one_season(seed=42L) restores caller .Random.seed on exit",
   identical(actual_after, expected_after))

ok1 <- run_playoff_odds_engine()
res1 <- readRDS(CACHE_PLAYOFF_ODDS)$field
ok2 <- run_playoff_odds_engine()
res2 <- readRDS(CACHE_PLAYOFF_ODDS)$field

ok("PO-4 run_playoff_odds_engine() produces identical playoff_prob across runs",
   isTRUE(ok1) && isTRUE(ok2) && identical(res1, res2))
ok("PO-5 run_playoff_odds_engine() Monte Carlo trials vary across the loop (fractional probs exist)",
   any(res1$playoff_prob > 0 & res1$playoff_prob < 1),
   sprintf("%d teams with 0 < p < 1", sum(res1$playoff_prob > 0 & res1$playoff_prob < 1)))

# ---- 3. Per-trial tallies returned with the field (issue #251) ----
div_sums  <- tapply(res1$division_win_prob, res1$division, sum)
conf_po   <- tapply(res1$playoff_prob, res1$conference, sum)
conf_bye  <- tapply(res1$bye_prob, res1$conference, sum)
ok("PO-6 run_playoff_odds_engine() returns division_win_prob summing to 1 in every division",
   all(c("division_win_prob", "bye_prob", "wins_p10", "wins_p25", "wins_p75", "wins_p90") %in% names(res1)) &&
     length(div_sums) == 8L && all(abs(div_sums - 1) < 1e-9),
   paste(sprintf("%s=%.3f", names(div_sums), div_sums), collapse = ", "))
ok("PO-7 run_playoff_odds_engine() returns bye_prob summing to 1 and playoff_prob summing to 7 per conference",
   all(abs(conf_bye - 1) < 1e-9) && all(abs(conf_po - NFL_PLAYOFF_FIELD / 2) < 1e-9),
   sprintf("bye %s; playoff %s", paste(round(conf_bye, 3), collapse = "/"), paste(round(conf_po, 3), collapse = "/")))
ok("PO-8 division_win_prob and bye_prob never exceed playoff_prob",
   all(res1$division_win_prob <= res1$playoff_prob + 1e-12) && all(res1$bye_prob <= res1$playoff_prob + 1e-12))
# Every team plays 2 games in the fixture: 1 completed, 1 simulated, so final wins are 0, 1 or 2.
ok("PO-9 wins_p10 <= wins_p25 <= wins_p75 <= wins_p90 are percentiles of the per-trial win totals",
   all(is.finite(res1$wins_p10)) && all(is.finite(res1$wins_p25)) &&
     all(is.finite(res1$wins_p75)) && all(is.finite(res1$wins_p90)) &&
     all(res1$wins_p10 <= res1$wins_p25) && all(res1$wins_p25 <= res1$wins_p75) &&
     all(res1$wins_p75 <= res1$wins_p90) &&
     all(res1$wins_p10 >= 0) && all(res1$wins_p90 <= 2),
   sprintf("p10 range %.1f-%.1f, p90 range %.1f-%.1f",
           min(res1$wins_p10), max(res1$wins_p10), min(res1$wins_p90), max(res1$wins_p90)))
d1 <- .simulate_one_season(seed = 42L, detail = TRUE)
ok("PO-10 .simulate_one_season(detail = TRUE) draws the same trial as the flat return",
   identical(d1$seeds$team, s1) && length(d1$wins) == 32L &&
     all(d1$wins[d1$seeds$team[d1$seeds$seed == 1]] >= 0))

ok_sim1 <- run_playoff_simulator()
sim1 <- readRDS(CACHE_PLAYOFF_SIMULATION)$field
ok_sim2 <- run_playoff_simulator()
sim2 <- readRDS(CACHE_PLAYOFF_SIMULATION)$field

ok("PS-5 run_playoff_simulator() produces identical field probabilities across runs",
   isTRUE(ok_sim1) && isTRUE(ok_sim2) && identical(sim1, sim2))

# ---- 4. Ratings-only fallback counting & warning ----
CACHE_PROJECTED_MATCHUPS <- file.path(tmp_dir, "projected_matchups.rds")
sch_gid <- sch
sch_gid$game_id <- sprintf("2026_01_%02d", seq_len(nrow(sch_gid)))
saveRDS(sch_gid, CACHE_SCHEDULES)
rem_gid <- sch_gid[is.na(sch_gid$home_score), ]

pm_full <- data.frame(
  game_id = rem_gid$game_id,
  home_win_prob = rep(0.6, nrow(rem_gid)),
  stringsAsFactors = FALSE
)
saveRDS(pm_full, CACHE_PROJECTED_MATCHUPS)
log_full <- capture.output(ok_full <- run_playoff_odds_engine(), type = "output")
ok("PO-11 run_playoff_odds_engine() logs 0 fallbacks and no fallback warning when all remaining games match",
   isTRUE(ok_full) &&
     any(grepl("Remaining games simulated: 16 total, 0 ratings-only fallback", log_full, fixed = TRUE)) &&
     !any(grepl("Ratings-only fallback used for", log_full, fixed = TRUE)))

pm_one_missing <- pm_full[-1, , drop = FALSE]
saveRDS(pm_one_missing, CACHE_PROJECTED_MATCHUPS)
log_miss <- capture.output(ok_miss <- run_playoff_odds_engine(), type = "output")
ok("PO-12 run_playoff_odds_engine() logs count and warns when 1 remaining game is missing from CACHE_PROJECTED_MATCHUPS",
   isTRUE(ok_miss) &&
     any(grepl("Remaining games simulated: 16 total, 1 ratings-only fallback (15 matched CACHE_PROJECTED_MATCHUPS)", log_miss, fixed = TRUE)) &&
     any(grepl("\\[WARN\\].*Ratings-only fallback used for 1 of 16 remaining game\\(s\\)", log_miss)))

cat(sprintf("\n=== Playoff Sim Determinism Summary: %d failure(s) ===\n", failures))
if (failures > 0L) quit(status = 1L)
