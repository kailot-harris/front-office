# ==============================================================================
# tests/test_rotation_models.R
# Tests for rotation_models.R (NBA_analytics#297, R3): ridge models with player
# and pair terms and a game-level bootstrap for the 11 rotation stats.
#
# Runs without cache/ on CI. All inputs are test-only: the contract fixture
# web/tests/fixtures/rotations/nyk_stints_2026-27.json, an inline hand-checked
# stints file, and synthetic season-sized files from
# tests/fixtures/rotation_models_synthetic.R. Nothing is written anywhere.
#
# Plain script like the other tests/test_*.R files (PASS/FAIL lines, non-zero
# exit on failure); when run under testthat::test_file() each check is also a
# testthat expectation.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

REPO_ROOT <- normalizePath(".", winslash = "/", mustWork = TRUE)
if (!file.exists(file.path(REPO_ROOT, "rotation_models.R"))) {
  # testthat::test_file() runs with the test's directory as working directory.
  REPO_ROOT <- normalizePath(file.path(REPO_ROOT, ".."), winslash = "/", mustWork = TRUE)
}

checks <- 0L
failures <- 0L
.in_testthat <- requireNamespace("testthat", quietly = TRUE) && testthat::is_testing()
ok <- function(desc, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) {
    cat(sprintf("  PASS  %s\n", desc))
  } else {
    failures <<- failures + 1L
    cat(sprintf("  FAIL  %s\n", desc))
  }
  if (.in_testthat) {
    res <- isTRUE(cond)
    testthat::test_that(desc, testthat::expect_true(res))
  }
}

source(file.path(REPO_ROOT, "config.R"))
source(file.path(REPO_ROOT, "rotation_models.R"))
source(file.path(REPO_ROOT, "tests", "fixtures", "rotation_models_synthetic.R"))

N_BOOT <- 200L

# ------------------------------------------------------------------------------
cat("1. Output shape on the contract fixture\n")
fx_path <- file.path(REPO_ROOT, "web", "tests", "fixtures", "rotations", "nyk_stints_2026-27.json")
fx_list <- fromJSON(fx_path, simplifyVector = FALSE)
fx_df   <- fromJSON(fx_path)
r_list <- fit_rotation_models(fx_list, floors = 0, n_boot = 30, seed = 7)
r_df   <- fit_rotation_models(fx_df,   floors = 0, n_boot = 30, seed = 7)
need <- c("player_a_id", "player_b_id", "stat", "adjusted", "interval_low", "interval_high",
          "p_value", "raw", "minutes", "possessions")
ok("all required columns present", all(need %in% names(r_list)))
ok("all 11 stats present", setequal(unique(r_list$stat), ROTATION_STATS) && length(ROTATION_STATS) == 11L)
ok("one row per pair x stat", !anyDuplicated(r_list[, c("player_a_id", "player_b_id", "stat")]) &&
     nrow(r_list) == 11L * nrow(unique(r_list[, c("player_a_id", "player_b_id")])))
ok("both jsonlite parse modes give the same result", isTRUE(all.equal(r_list, r_df)))
ok("same seed gives identical bootstrap output",
   isTRUE(all.equal(r_list, fit_rotation_models(fx_list, floors = 0, n_boot = 30, seed = 7))))
r_def <- fit_rotation_models(fx_list, n_boot = 10, seed = 1)
ok("default floor (300 min): no fixture pair qualifies, model columns NA, raw still filled",
   !any(r_def$qualified) && all(is.na(r_def$adjusted)) && any(is.finite(r_def$raw)))
r_fl <- fit_rotation_models(fx_list, floors = c(net_rating = 0), n_boot = 10, seed = 1)
ok("per-stat floor override applies only to that stat",
   all(r_fl$qualified[r_fl$stat == "net_rating"]) && !any(r_fl$qualified[r_fl$stat != "net_rating"]))
ok("unknown stat in floors is an error",
   inherits(tryCatch(fit_rotation_models(fx_list, floors = c(bogus = 1), n_boot = 0),
                     error = function(e) e), "error"))

# ------------------------------------------------------------------------------
cat("2. Raw figures against a hand computation\n")
# Four stints, players 1..7. Pair (P1, P2) is on together in stints 1 and 2 and
# apart in 3 (P1 without P2) and 4 (P2 without P1).
#   stint  lineup      poss  pts  opp  oreb/chances  plays P1 / P2 / team
#   1      1 2 3 4 5    10    12    8   2 / 4          4 / 2 / 10
#   2      1 2 3 4 6    10    10   10   1 / 6          4 / 1 / 10
#   3      1 3 4 5 7    20    18   24   2 / 10         2 / - / 10
#   4      2 3 4 5 6    10    10   10   0 / 0          - / 5 / 10
# net_rating raw  = 100*(4+0)/20 - 100*(-6+0)/30           = 20 - (-20) = 40
# oreb_rate  raw  = 100*3/10 - 100*2/10                    = 10
# usage      raw  = 100*(8+3)/20 - (100*2/10 + 100*5/10)   = 55 - 70    = -15
hp <- sprintf("910%04d", 1:7)
mk <- function(i, lu, poss, pts, opp, oreb, ch, fga) {
  # fga: named by lineup slot; player 1 in stint 2 also has a turnover.
  cnt <- list(fga_mid = fga, tov = rep(0, 5), oreb = c(oreb, 0, 0, 0, 0))
  if (i == 2) cnt$tov[1] <- 1
  rot_make_stint(sprintf("910000001-1-%d", i), "910000001", "2026-11-01", 1,
                 (i - 1) * 180, i * 180, poss, pts, opp, "BOS", hp[lu], cnt, ch, 0,
                 list(fga = 0, fgm = 0, fg3a = 0, fg3m = 0, fta = 0, ftm = 0))
}
hand <- list(team = "NYK", season = "2026-27", players = lapply(seq_along(hp), function(i)
  list(player_id = hp[i], player_name = sprintf("Hand Player %d", i))),
  stints = list(mk(1, c(1, 2, 3, 4, 5), 10, 12,  8, 2,  4, c(4, 2, 4, 0, 0)),
                mk(2, c(1, 2, 3, 4, 6), 10, 10, 10, 1,  6, c(3, 1, 5, 0, 0)),
                mk(3, c(1, 3, 4, 5, 7), 20, 18, 24, 2, 10, c(2, 8, 0, 0, 0)),
                mk(4, c(2, 3, 4, 5, 6), 10, 10, 10, 0,  0, c(5, 5, 0, 0, 0))))
rh <- fit_rotation_models(hand, n_boot = 0)
get_raw <- function(st) rh$raw[rh$player_a_id == hp[1] & rh$player_b_id == hp[2] & rh$stat == st]
ok(sprintf("net_rating raw = 40 (got %s)", format(get_raw("net_rating"))), isTRUE(all.equal(get_raw("net_rating"), 40)))
ok(sprintf("oreb_rate raw = 10 (got %s)", format(get_raw("oreb_rate"))), isTRUE(all.equal(get_raw("oreb_rate"), 10)))
ok(sprintf("usage raw = -15 (got %s)", format(get_raw("usage"))), isTRUE(all.equal(get_raw("usage"), -15)))
ok("pair (P1, P2) shared minutes = 6 and possessions = 20",
   isTRUE(all.equal(rh$minutes[rh$player_a_id == hp[1] & rh$player_b_id == hp[2]][1], 6)) &&
     isTRUE(all.equal(rh$possessions[rh$player_a_id == hp[1] & rh$player_b_id == hp[2]][1], 20)))

# ------------------------------------------------------------------------------
cat("3. Known pair effect is recovered and passes the FDR rule (BH)\n")
# Pair (player 1, player 2) adds 0.10 to the offensive rebound probability:
# a true oreb_rate pair effect of +10 percentage points.
known <- make_synthetic_rotation_file(seed = 11, pair_effect = list(a = 1, b = 2, size = 0.10))
rk <- fit_rotation_models(known, n_boot = N_BOOT, seed = 11)
qk <- rk[rk$qualified & is.finite(rk$p_value), ]
qk$p_fdr <- rotation_fdr_adjust(qk$p_value)
qk$passed_fdr <- rotation_fdr_pass(qk$p_value, qk$interval_low, qk$interval_high)
row <- qk[qk$stat == "oreb_rate" & qk$player_a_id == "9200001" & qk$player_b_id == "9200002", ]
cat(sprintf(paste0("     %d stints; %d tests; pair minutes %.0f; adjusted %.2f, se %.2f, ",
                   "interval [%.2f, %.2f], p %.2g, %s-adjusted %.2g, bootstrap p %.4f, raw %.2f\n"),
            length(known$stints), nrow(qk), row$minutes, row$adjusted, row$se, row$interval_low,
            row$interval_high, row$p_value, ROTATION_FDR_METHOD, row$p_fdr, row$p_value_bootstrap, row$raw))
ok("built-in pair qualifies at the 300-minute floor", nrow(row) == 1L && isTRUE(row$qualified))
ok("se, p_value and p_value_bootstrap columns present; p_value_uncorrected dropped",
   all(c("se", "p_value", "p_value_bootstrap") %in% names(rk)) && !("p_value_uncorrected" %in% names(rk)))
n_games_k <- length(unique(vapply(known$stints, function(s) s$game_id, character(1))))
ok("p_value is the t approximation (games - 1 df) from the jackknife SE",
   isTRUE(all.equal(qk$p_value, 2 * pt(-abs(qk$adjusted / qk$se), n_games_k - 1L))))
ok("se and p_value do not depend on the bootstrap draws",
   isTRUE(all.equal(fit_rotation_models(known, n_boot = 0, stats = "oreb_rate")$p_value,
                    rk$p_value[rk$stat == "oreb_rate"])))
ok("interval covers the true +10 effect", isTRUE(row$interval_low <= 10 && 10 <= row$interval_high))
ok("interval excludes zero for the built-in effect", isTRUE(row$interval_low > 0))
ok(sprintf("FDR method is BH (got %s)", ROTATION_FDR_METHOD), identical(ROTATION_FDR_METHOD, "BH"))
ok(sprintf("built-in effect passes %s at q = %.2f (%s-adjusted p %.2g)", ROTATION_FDR_METHOD,
           ROTATION_FDR_Q, ROTATION_FDR_METHOD, row$p_fdr),
   isTRUE(row$p_fdr <= ROTATION_FDR_Q) && isTRUE(row$passed_fdr))
ok("interval contains the point estimate",
   all(with(rk[rk$qualified, ], interval_low <= adjusted + 1e-9 & adjusted <= interval_high + 1e-9)))

# ------------------------------------------------------------------------------
cat("4. No pair effects: p-value calibration and false-card share (BH, Impact family)\n")
# For each no-effect seed, a "false card" is any pair x Impact-stat test that
# passes rotation_fdr_pass() when the correction family is the seed's qualified
# pair x Impact-stat tests only, as card selection does (#317): adjusted p
# (ROTATION_FDR_METHOD, BH) <= ROTATION_FDR_Q and an interval excluding zero.
# Style tests are not in the family and never become cards. Under a complete
# null the FDR equals the chance of any discovery, so q = 0.10 allows one in up
# to about 10% of runs; the check allows 0.15 to leave room for noise over
# NULL_SEEDS seeds and for the correlation between a pair's stats.
# Before #318 (bootstrap-SE normal p, every ridge term at 100 minutes) this was
# 4 of 20 seeds, share 0.20; with the jackknife-SE t p and weak player priors
# it is 0 of 20.
# Measured at N_BOOT = 200 (#318): 0 of 20 seeds, share 0.00, for BH on Impact.
# The calibration guard also pools every stat's tests: the share
# with p < 0.01 must stay near 0.01, and the standard deviation of usage's z = adjusted / se
# near 1 (about 1.24 before #318). The full study, with intervals, is
# tools/study_rotation_pvalue_calibration.R. Do not loosen these limits.
NULL_SEEDS <- 20L
NULL_MAX_SHARE <- 0.15
NULL_MAX_P01 <- 0.016
NULL_MAX_USAGE_SD_Z <- 1.12
all_p <- numeric(0); usage_z <- numeric(0)
IMPACT_STATS <- ROTATION_STATS[vapply(ROTATION_STATS, function(s)
  identical(get0(paste0("ROTATION_STAT_CATEGORY_", toupper(s)), ifnotfound = NA_character_), "impact"),
  logical(1))]
ok(sprintf("the Impact family has 8 stats (got %d)", length(IMPACT_STATS)), length(IMPACT_STATS) == 8L)
seed_any <- logical(NULL_SEEDS)
by_stat <- setNames(integer(length(ROTATION_STATS)), ROTATION_STATS)
for (i in seq_len(NULL_SEEDS)) {
  s <- 100L + i
  nul <- make_synthetic_rotation_file(seed = s, pair_effect = NULL)
  rn <- fit_rotation_models(nul, n_boot = N_BOOT, seed = s)
  qa <- rn[rn$qualified & is.finite(rn$p_value), ]
  all_p <- c(all_p, qa$p_value)
  usage_z <- c(usage_z, (qa$adjusted / qa$se)[qa$stat == "usage"])
  q <- rn[rn$qualified & is.finite(rn$p_value) & rn$stat %in% IMPACT_STATS, ]
  q$p_fdr <- rotation_fdr_adjust(q$p_value)
  passed <- rotation_fdr_pass(q$p_value, q$interval_low, q$interval_high)
  seed_any[i] <- nrow(q) > 0 && any(passed)
  if (any(passed)) {
    tab <- table(q$stat[passed])
    by_stat[names(tab)] <- by_stat[names(tab)] + as.integer(tab)
  }
  cat(sprintf("     seed %d: %d tests, min p %.2g, min %s-adjusted p %.3f, passes %d%s\n",
              s, nrow(q), min(q$p_value), ROTATION_FDR_METHOD, min(q$p_fdr), sum(passed),
              if (any(passed)) paste0(" (", paste(sprintf("%s %s-%s", q$stat[passed],
                                                            q$player_a_id[passed], q$player_b_id[passed]),
                                                    collapse = ", "), ")") else ""))
}
share <- mean(seed_any)
cat(sprintf("     seeds with any pass: %d of %d (share %.2f)\n", sum(seed_any), NULL_SEEDS, share))
cat(sprintf("     passes by stat: %s\n",
            if (any(by_stat > 0)) paste(sprintf("%s %d", names(by_stat)[by_stat > 0], by_stat[by_stat > 0]),
                                        collapse = ", ") else "none"))
p01 <- mean(all_p < 0.01); sdz <- stats::sd(usage_z)
cat(sprintf("     all stats: %d tests, share with p < 0.01 %.4f; usage: %d tests, sd of z %.3f\n",
            length(all_p), p01, length(usage_z), sdz))
ok(sprintf("share of null tests with p < 0.01 %.4f <= %.3f", p01, NULL_MAX_P01), p01 <= NULL_MAX_P01)
ok(sprintf("sd of usage z under no effect %.3f <= %.2f", sdz, NULL_MAX_USAGE_SD_Z), sdz <= NULL_MAX_USAGE_SD_Z)
ok(sprintf("share of null seeds with any pass %.2f <= %.2f over %d seeds", share, NULL_MAX_SHARE, NULL_SEEDS),
   share <= NULL_MAX_SHARE)

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0L && !.in_testthat) quit(status = 1L)
