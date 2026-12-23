# ==============================================================================
# tests/test_rapm_blend_lookahead.R
#
# Look-ahead, date-mapping, and defense-sign tests for R/rapm_blend.R (#261).
# Runs on synthetic data only; never loads or scores the real holdout.
# ==============================================================================

source("R/rapm_blend.R")

stopifnot(RAPM_BLEND_SEED == 261L)
stopifnot(RAPM_BLEND_LAMBDA == 3000)
stopifnot(RAPM_BLEND_GAUGE_TOL == 1e-3)

# 1. Defense sign test: d_good allows 0 pts, d_bad allows 4 pts
def_poss <- data.frame(
  game_id = c("g_d1", "g_d2"),
  season = c(2027L, 2027L),
  points = c(0, 4),
  off_player_1 = c("o1", "o1"), off_player_2 = c("o2", "o2"), off_player_3 = c("o3", "o3"),
  off_player_4 = c("o4", "o4"), off_player_5 = c("o5", "o5"),
  def_player_1 = c("d_good", "d_bad"), def_player_2 = c("d2", "d2"), def_player_3 = c("d3", "d3"),
  def_player_4 = c("d4", "d4"), def_player_5 = c("d5", "d5"),
  stringsAsFactors = FALSE
)
def_prior <- data.frame(
  player_id = c("o1","o2","o3","o4","o5","d_good","d_bad","d2","d3","d4","d5"),
  orapm = rep(0, 11),
  drapm = rep(0, 11),
  stringsAsFactors = FALSE
)
fit_def_r <- fit_prior_informed_rapm(def_poss, def_prior, lambda = 10)
fit_def_s <- fit_season_share_rapm(def_poss, def_prior, lambda = 10)
stopifnot(fit_def_r$drapm[fit_def_r$player_id == "d_good"] > fit_def_r$drapm[fit_def_r$player_id == "d_bad"])
stopifnot(fit_def_s$drapm[fit_def_s$player_id == "d_good"] > fit_def_s$drapm[fit_def_s$player_id == "d_bad"])

# 2. map_possessions_to_dates() test with scrambled game_id order
poss_map <- data.frame(
  game_id = c("0022600099", "0022600099", "0022600001", "0022600001"),
  offense_team_id = c(1L, 2L, 1L, 2L),
  points = c(100, 95, 110, 112),
  stringsAsFactors = FALSE
)
tmap <- c("1" = "BOS", "2" = "NYK")
sched_map <- data.frame(
  game_id = c("e1", "e2"),
  status_type_completed = c(TRUE, TRUE),
  game_date = as.Date(c("2026-11-01", "2026-12-01")),
  home_abbreviation = c("BOS", "NY"),
  away_abbreviation = c("NY", "BOS"),
  home_score = c(100, 95),
  away_score = c(95, 110),
  stringsAsFactors = FALSE
)
# Wait: e2 has NY 95, BOS 110 (not 112). Let's match 110-112 on e2:
sched_map$home_score <- c(100, 112)
sched_map$away_score <- c(95, 110)
mapped <- map_possessions_to_dates(poss_map, tmap, sched_map)
stopifnot(mapped[["0022600099"]] == as.Date("2026-11-01"))
stopifnot(mapped[["0022600001"]] == as.Date("2026-12-01"))

# 3. Walk-forward asymmetric mutation test + negative controls
synth_poss <- data.frame(
  game_id = c("g1", "g1", "g2", "g2", "g_future"),
  season = c(2027L, 2027L, 2027L, 2027L, 2028L),
  points = c(2, 0, 3, 1, 100),
  off_player_1 = c("p1", "p2", "p1", "p2", "p1"),
  off_player_2 = c("p3", "p4", "p3", "p4", "p3"),
  off_player_3 = c("p5", "p6", "p5", "p6", "p5"),
  off_player_4 = c("p7", "p8", "p7", "p8", "p7"),
  off_player_5 = c("p9", "p10", "p9", "p10", "p9"),
  def_player_1 = c("p2", "p1", "p2", "p1", "p2"),
  def_player_2 = c("p4", "p3", "p4", "p3", "p4"),
  def_player_3 = c("p6", "p5", "p6", "p5", "p6"),
  def_player_4 = c("p8", "p7", "p8", "p7", "p8"),
  def_player_5 = c("p10", "p9", "p10", "p9", "p10"),
  stringsAsFactors = FALSE
)
synth_dates <- as.Date(c("2026-11-01", "2026-11-01", "2026-11-10", "2026-11-10", "2027-11-01"))
prior_df <- data.frame(
  player_id = paste0("p", 1:10),
  orapm = seq(-2, 2, length.out = 10),
  drapm = seq(2, -2, length.out = 10),
  stringsAsFactors = FALSE
)

# Negative control A: planted future season must stop()
err_future <- tryCatch({
  filter_possessions_before_date(synth_poss, synth_dates, as.Date("2026-11-05"), allowed_seasons = 2027L)
  FALSE
}, error = function(e) TRUE)
stopifnot(err_future)

# Asymmetric mutation on g2 (2026-11-10): p1 scores 50 instead of 3
synth_poss_mut <- synth_poss[1:4, ]
synth_poss_mut$points[3] <- 50

poss_a <- filter_possessions_before_date(synth_poss[1:4, ], synth_dates[1:4], as.Date("2026-11-05"), allowed_seasons = 2027L)
poss_b <- filter_possessions_before_date(synth_poss_mut, synth_dates[1:4], as.Date("2026-11-05"), allowed_seasons = 2027L)

fit_r_a <- fit_prior_informed_rapm(poss_a, prior_df, lambda = 3000)
fit_r_b <- fit_prior_informed_rapm(poss_b, prior_df, lambda = 3000)
stopifnot(max(abs(fit_r_a$total_rapm - fit_r_b$total_rapm)) < 1e-12)

fit_s_a <- fit_season_share_rapm(poss_a, prior_df, lambda = 3000)
fit_s_b <- fit_season_share_rapm(poss_b, prior_df, lambda = 3000)
stopifnot(max(abs(fit_s_a$total_rapm - fit_s_b$total_rapm)) < 1e-12)

# Negative control B: leaky fit (no date filter) DOES change under asymmetric mutation
fit_leaky_a <- fit_prior_informed_rapm(synth_poss[1:4, ], prior_df, lambda = 3000)
fit_leaky_b <- fit_prior_informed_rapm(synth_poss_mut, prior_df, lambda = 3000)
stopifnot(max(abs(fit_leaky_a$total_rapm - fit_leaky_b$total_rapm)) > 1e-3)

# 4. M1: 0-row filter returns prior unchanged (gauge-centered)
poss_empty <- filter_possessions_before_date(synth_poss[1:4, ], synth_dates[1:4], as.Date("2026-10-01"), allowed_seasons = 2027L)
stopifnot(nrow(poss_empty) == 0L)
fit_empty <- fit_prior_informed_rapm(poss_empty, prior_df, lambda = 3000)
stopifnot(max(abs(fit_empty$total_rapm - (prior_df$orapm + prior_df$drapm))) < 1e-12)

# 5. M3: strict < cutoff_date (not <=) excludes games on cutoff_date
poss_on <- filter_possessions_before_date(synth_poss[1:4, ], synth_dates[1:4], as.Date("2026-11-10"), allowed_seasons = 2027L)
stopifnot(nrow(poss_on) == 2L, all(poss_on$game_id == "g1"))

# 6. M5: check_rapm_blend_gauge() stops on uncentered ratings
err_gauge <- tryCatch({
  check_rapm_blend_gauge(c(1, 1), c(0, 0))
  FALSE
}, error = function(e) TRUE)
stopifnot(err_gauge)

# 7. M7: beta0_def sign with non-zero prior (high prior drapm -> higher posterior drapm)
nz_prior <- def_prior
nz_prior$drapm[nz_prior$player_id == "d_good"] <- 3.0
nz_prior$drapm[nz_prior$player_id == "d_bad"]  <- -3.0
fit_nz <- fit_prior_informed_rapm(def_poss, nz_prior, lambda = 3000)
stopifnot(fit_nz$drapm[fit_nz$player_id == "d_good"] > fit_nz$drapm[fit_nz$player_id == "d_bad"])

cat("PASS: test_rapm_blend_lookahead.R\n")
