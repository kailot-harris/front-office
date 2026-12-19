# ==============================================================================
# tools/injury_forecast_signal_study.R
# Phase 1 Walk-Forward Backtest (2024-25 & 2025-26) for NBA_analytics#547
# Skill: stat-study v1.2
#
# Research only: evaluates whether adding an internal team-level expected-absence
# impact signal from Run 3 (#518) improves game-outcome Brier score, log-loss,
# and calibration over (a) a strictly point-in-time baseline and (b) adding the
# 8 AM official NBA injury report alone.
#
# Holdout discipline: 2026-27 is NEVER loaded, fitted, or scored here.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})

set.seed(547)

N_BOOT <- as.integer(Sys.getenv("INJ_FC_N_BOOT", "2000"))
PRIMARY_DIR <- Sys.getenv("NBA_PRIMARY_DIR", getwd())  # run from the primary checkout root, or set NBA_PRIMARY_DIR
PRIMARY_CACHE <- Sys.getenv("NBA_PRIMARY_CACHE", file.path(PRIMARY_DIR, "cache"))
INJURY_DIR <- Sys.getenv("INJURY_STUDY_DIR", "")
if (!nzchar(INJURY_DIR) || !dir.exists(INJURY_DIR)) {
  stop("Set the INJURY_STUDY_DIR environment variable to an existing folder (currently: '", INJURY_DIR, "')", call. = FALSE)
}

req <- c(
  box_scores = file.path(PRIMARY_DIR, "box_scores_cache.rds"),
  pbox_hist  = file.path(PRIMARY_CACHE, "player_box_scores_cache.rds"),
  pbox_2026  = file.path(PRIMARY_CACHE, "nba_player_box_2026.rds"),
  run3_2025  = file.path(INJURY_DIR, "data", "phase4d_run3_narrow_players.csv"),
  run3_2026  = file.path(INJURY_DIR, "data", "final_run3_narrow_players.csv"),
  abs_table  = file.path(INJURY_DIR, "data", "absence_table_players.csv"),
  rep_2025   = file.path(INJURY_DIR, "data", "phase3b_forecast_reports_players.csv"),
  rep_2026   = file.path(INJURY_DIR, "data", "final_forecast_reports_2026_players.csv")
)
miss <- req[!file.exists(req)]
if (length(miss) > 0) stop("Missing required inputs: ", paste(names(miss), collapse = ", "))

# ---- 1. Load regular-season team game spine (2023-24 for priors; 2024-25 & 2025-26 for study)
bs_raw <- as.data.frame(readRDS(req[["box_scores"]])) %>%
  mutate(game_date = as.Date(game_date), game_id = as.character(game_id)) %>%
  filter(season %in% 2024:2026)

# Named All-Star / exhibition teams dropped explicitly
exh_names <- c("EAST", "WEST", "Team Chuck", "Team Shaq", "Team Stars", "Team Stripes", "Team Kenny", "Team Candace")
exh_rows <- bs_raw %>% filter(team_short_display_name %in% exh_names | opponent_team_short_display_name %in% exh_names)
bs_clean <- bs_raw %>%
  filter(!(team_short_display_name %in% exh_names | opponent_team_short_display_name %in% exh_names)) %>%
  filter(!is.na(team_score), !is.na(opponent_team_score))

# Load Run 3 out-of-fold predictions (defines the exact regular-season game spine for 2024-25 & 2025-26)
r3_25 <- read.csv(req[["run3_2025"]], stringsAsFactors = FALSE) %>%
  transmute(season = 2025L, fold = as.character(fold), athlete_id = as.integer(athlete_id),
            game_id = as.character(game_id), y_abs = as.numeric(y), p_run3 = as.numeric(p))
r3_26 <- read.csv(req[["run3_2026"]], stringsAsFactors = FALSE) %>%
  transmute(season = 2026L, fold = as.character(fold), athlete_id = as.integer(athlete_id),
            game_id = as.character(game_id), y_abs = as.numeric(y), p_run3 = as.numeric(p))
r3_all <- bind_rows(r3_25, r3_26)
if (any(is.na(r3_all$p_run3))) stop("NA probabilities found in Run 3 table")

reg_game_ids <- unique(r3_all$game_id)

# Game-level spine (one row per regular-season game in 2024-25 & 2025-26)
games <- bs_clean %>%
  filter(season %in% 2025:2026, team_home_away == "home", game_id %in% reg_game_ids) %>%
  distinct(game_id, .keep_all = TRUE) %>%
  transmute(
    season = as.integer(season),
    game_id = game_id,
    game_date = game_date,
    month = format(game_date, "%Y-%m"),
    home_team_id = as.integer(team_id),
    away_team_id = as.integer(opponent_team_id),
    home_team = as.character(team_short_display_name),
    away_team = as.character(opponent_team_short_display_name),
    home_score = as.numeric(team_score),
    away_score = as.numeric(opponent_team_score),
    margin = as.numeric(team_score - opponent_team_score),
    home_win = as.integer(team_score > opponent_team_score)
  ) %>%
  arrange(game_date, game_id)

cat(sprintf("Regular-season games aligned: %d (2024-25: %d, 2025-26: %d)\n",
            nrow(games), sum(games$season == 2025), sum(games$season == 2026)))
if (nrow(games) != length(reg_game_ids)) {
  stop("Game spine mismatch: ", nrow(games), " vs ", length(reg_game_ids))
}

# ---- 2. Strictly point-in-time team strength & schedule features (games dated < D only)
# Prior-season regular-season team net rating (completed season - 1, using only reg-season games)
# For 2023-24 regular season: exclude playoff dates (after 2024-04-15); for 2024-25: use reg_game_ids
team_logs_all <- bs_clean %>%
  filter(
    (season == 2024 & game_date <= as.Date("2024-04-15")) |
    (season %in% 2025:2026 & game_id %in% reg_game_ids)
  ) %>%
  transmute(
    season = as.integer(season),
    game_id = game_id,
    game_date = game_date,
    team_id = as.integer(team_id),
    margin = as.numeric(team_score - opponent_team_score)
  ) %>%
  distinct(season, game_id, team_id, .keep_all = TRUE)

prior_net <- team_logs_all %>%
  filter(season %in% 2024:2025) %>%
  group_by(season, team_id) %>%
  summarise(prior_season_net = mean(margin, na.rm = TRUE), .groups = "drop") %>%
  mutate(target_season = season + 1L) %>%
  select(season = target_season, team_id, prior_season_net)

build_team_pit <- function(tlogs, pnet, K_PRIOR = 12, SHRINK = 0.65) {
  # For each (season, team_id, game_id, game_date), compute strength & rest strictly from games < game_date
  tlogs %>%
    filter(season %in% 2025:2026) %>%
    arrange(season, team_id, game_date, game_id) %>%
    left_join(pnet, by = c("season", "team_id")) %>%
    mutate(prior_season_net = coalesce(prior_season_net, 0.0)) %>%
    group_by(season, team_id) %>%
    mutate(
      # Strict date-based lag: handle same-day safety via findInterval(date - 1)
      cum_m = cumsum(margin),
      n_g = row_number(),
      idx_prev = findInterval(as.numeric(game_date) - 1, as.numeric(game_date)),
      past_sum = ifelse(idx_prev > 0, cum_m[pmax(idx_prev, 1)], 0.0),
      past_n   = ifelse(idx_prev > 0, n_g[pmax(idx_prev, 1)], 0L),
      pit_net  = (past_sum + K_PRIOR * SHRINK * prior_season_net) / (past_n + K_PRIOR),
      prev_date = as.Date(ifelse(idx_prev > 0, as.numeric(game_date[pmax(idx_prev, 1)]), NA), origin = "1970-01-01"),
      rest_days = ifelse(is.na(prev_date), 4.0, as.numeric(game_date - prev_date)),
      b2b = as.integer(rest_days == 1)
    ) %>%
    ungroup() %>%
    select(season, game_id, team_id, game_date, pit_net, rest_days, b2b, prev_date)
}

team_pit <- build_team_pit(team_logs_all, prior_net)
stopifnot(all(is.na(team_pit$prev_date) | team_pit$prev_date < team_pit$game_date))

# Poison test 1: team strength & schedule features on 20 seeded dates
p_dates <- sample(unique(games$game_date), 20)
ok_team_poison <- TRUE
for (d in as.list(p_dates)) {
  tl2 <- team_logs_all
  idx <- tl2$game_date >= d
  tl2$margin[idx] <- sample(-40:40, sum(idx), TRUE)
  a <- team_pit %>% filter(game_date == d) %>% arrange(game_id, team_id) %>% select(game_id, team_id, pit_net, rest_days, b2b)
  b <- build_team_pit(tl2, prior_net) %>% filter(game_date == d) %>% arrange(game_id, team_id) %>% select(game_id, team_id, pit_net, rest_days, b2b)
  if (!isTRUE(all.equal(a, b))) ok_team_poison <- FALSE
}
cat("Team PIT poison test passed:", ok_team_poison, "\n")
if (!ok_team_poison) stop("Team PIT poison test FAILED")

games <- games %>%
  left_join(team_pit %>% transmute(season, game_id, home_team_id = team_id, home_net = pit_net, home_rest = rest_days, home_b2b = b2b),
            by = c("season", "game_id", "home_team_id")) %>%
  left_join(team_pit %>% transmute(season, game_id, away_team_id = team_id, away_net = pit_net, away_rest = rest_days, away_b2b = b2b),
            by = c("season", "game_id", "away_team_id")) %>%
  mutate(
    net_diff = home_net - away_net,
    rest_diff = pmin(pmax(home_rest - away_rest, -3), 3)
  )

# ---- 3. Strictly point-in-time player impact (pre-game BPM + expected minutes, games < D only)
pbox <- bind_rows(
  as.data.frame(readRDS(req[["pbox_hist"]])),
  as.data.frame(readRDS(req[["pbox_2026"]]))
) %>%
  filter(season_type == 2, season %in% 2024:2026, !is.na(minutes), minutes > 0) %>%
  distinct(game_id, athlete_id, .keep_all = TRUE) %>%
  transmute(
    season = as.integer(season),
    game_id = as.character(game_id),
    game_date = as.Date(game_date),
    athlete_id = as.integer(athlete_id),
    minutes = as.numeric(minutes),
    points = coalesce(as.numeric(points), 0),
    rebounds = coalesce(as.numeric(rebounds), 0),
    assists = coalesce(as.numeric(assists), 0),
    steals = coalesce(as.numeric(steals), 0),
    blocks = coalesce(as.numeric(blocks), 0),
    turnovers = coalesce(as.numeric(turnovers), 0),
    plus_minus = coalesce(suppressWarnings(as.numeric(plus_minus)), 0),
    # Box creation per-minute numerator matching roster_bottom_up_engine.R
    box_num = 0.55 * points + 0.60 * rebounds + 1.10 * assists + 1.40 * steals + 1.20 * blocks - 1.25 * turnovers
  ) %>%
  arrange(athlete_id, game_date, game_id)

# Compute league-average box_num per 36 on 2023-24 (completed prior season, zero leakage)
lg_2024 <- pbox %>% filter(season == 2024)
LG_BOX36 <- sum(lg_2024$box_num) / sum(lg_2024$minutes) * 36

# Build full player-game roster table (2024-25 & 2025-26 regular season) from absence_table_players
abs_tab <- read.csv(req[["abs_table"]], stringsAsFactors = FALSE) %>%
  mutate(game_id = as.character(game_id), game_date = as.Date(game_date),
         season = as.integer(season), athlete_id = as.integer(athlete_id),
         team_id = as.integer(team_id)) %>%
  filter(season %in% 2025:2026, game_id %in% reg_game_ids) %>%
  distinct(season, game_id, team_id, athlete_id, .keep_all = TRUE)

# Join 8 AM official NBA injury reports using the exact norm() matcher from #518 final_test.R
norm_name <- function(s) gsub(" +", " ", trimws(tolower(gsub("[^A-Za-z, ]", "", iconv(s, to = "ASCII//TRANSLIT")))))
rep_raw <- bind_rows(
  read.csv(req[["rep_2025"]], colClasses = "character"),
  read.csv(req[["rep_2026"]], colClasses = "character")
) %>%
  mutate(forecast_date = as.Date(forecast_date)) %>%
  filter(status %in% c("Out", "Doubtful", "Questionable")) %>%
  transmute(
    game_date = forecast_date,
    key = norm_name(player),
    sev = match(status, c("Questionable", "Doubtful", "Out"))
  ) %>%
  group_by(game_date, key) %>%
  summarise(sev = max(sev), .groups = "drop")

nm_map <- abs_tab %>%
  distinct(athlete_id, athlete_display_name) %>%
  group_by(athlete_id) %>%
  slice(1) %>%
  ungroup() %>%
  mutate(key = norm_name(vapply(athlete_display_name, function(z) {
    w <- strsplit(z, " ")[[1]]
    paste0(paste(w[-1], collapse = " "), ", ", w[1])
  }, "")))

pg <- abs_tab %>%
  left_join(nm_map %>% select(athlete_id, key), by = "athlete_id") %>%
  left_join(rep_raw, by = c("game_date", "key")) %>%
  mutate(
    rep_status = c("none", "Questionable", "Doubtful", "Out")[coalesce(sev, 0L) + 1L],
    actual_absent = as.integer(!(label %in% c("played", "coach")))
  ) %>%
  left_join(r3_all %>% select(season, game_id, athlete_id, p_run3), by = c("season", "game_id", "athlete_id")) %>%
  mutate(in_risk_set = !is.na(p_run3))

# Compute strictly pre-game player impact & expected minutes for each row in pg (games dated < game_date)
compute_player_pit_impact <- function(pg_df, pb_df, PRIOR_MIN = 300, WIN_G = 20) {
  pb_ord <- pb_df %>%
    arrange(athlete_id, game_date, game_id) %>%
    group_by(athlete_id) %>%
    mutate(
      c_min = cumsum(minutes),
      c_box = cumsum(box_num),
      c_pm  = cumsum(plus_minus)
    ) %>%
    ungroup()
  g_pb <- split(pb_ord, pb_ord$athlete_id)
  n_out <- nrow(pg_df)
  exp_min <- numeric(n_out)
  bpm36   <- numeric(n_out)
  max_in  <- rep(NA_real_, n_out)

  idx_by_pid <- split(seq_len(n_out), pg_df$athlete_id)
  for (pid_chr in names(idx_by_pid)) {
    rows_i <- idx_by_pid[[pid_chr]]
    m <- g_pb[[pid_chr]]
    if (is.null(m)) next
    S <- as.numeric(m$game_date)
    D <- as.numeric(pg_df$game_date[rows_i])
    L <- findInterval(D - 1, S)
    has <- L > 0
    if (!any(has)) next
    Lh <- L[has]
    rh <- rows_i[has]
    max_in[rh] <- S[Lh]
    # Expected minutes: mean of last WIN_G games played strictly before D
    exp_min[rh] <- vapply(Lh, function(k) mean(m$minutes[max(1L, k - WIN_G + 1L):k]), numeric(1))
    # Shrunk per-36 impact: 65% centered Box Creation + 35% empirical PM36, shrunk toward 0 with PRIOR_MIN
    tot_m <- m$c_min[Lh]
    raw_box36 <- (m$c_box[Lh] / tot_m * 36) - LG_BOX36
    raw_pm36  <- (m$c_pm[Lh] / tot_m * 36)
    raw_imp   <- 0.65 * raw_box36 + 0.35 * raw_pm36
    bpm36[rh] <- raw_imp * (tot_m / (tot_m + PRIOR_MIN))
  }
  # Replacement-relative positive game impact (pts/game above -2.0 replacement level)
  imp_pts <- pmax(0.0, (bpm36 + 2.0) * (exp_min / 36.0))
  out <- data.frame(exp_min = exp_min, bpm36 = bpm36, imp_pts = imp_pts)
  attr(out, "max_input") <- max_in
  out
}

imp_df <- compute_player_pit_impact(pg, pbox)
stopifnot(all(is.na(attr(imp_df, "max_input")) | attr(imp_df, "max_input") < as.numeric(pg$game_date)))

# Poison test 2: player PIT impact on 20 seeded dates
ok_imp_poison <- TRUE
for (d in as.list(p_dates)) {
  pg_d <- pg %>% filter(game_date == d)
  if (!nrow(pg_d)) next
  pb2 <- pbox
  j <- pb2$game_date >= d
  pb2$minutes[j] <- sample(1:48, sum(j), TRUE)
  pb2$points[j]  <- sample(0:50, sum(j), TRUE)
  pb2$plus_minus[j] <- sample(-30:30, sum(j), TRUE)
  pb2$box_num[j] <- pb2$box_num[j] + rnorm(sum(j), 0, 5)
  a <- compute_player_pit_impact(pg_d, pbox)
  b <- compute_player_pit_impact(pg_d, pb2)
  if (!isTRUE(all.equal(a, b, check.attributes = FALSE))) ok_imp_poison <- FALSE
}
cat("Player PIT impact poison test passed:", ok_imp_poison, "\n")
if (!ok_imp_poison) stop("Player PIT impact poison test FAILED")

pg <- bind_cols(pg, imp_df)

# ---- 4. Expanding-window monthly walk-forward evaluation (Dec 2024 through Apr 2026)
all_months <- sort(unique(games$month))
# Warm-up: first 2 months (2024-10, 2024-11); test months: 2024-12 onward (12 expanding folds)
test_months <- all_months[all_months >= "2024-12"]
cat("Walk-forward test months (", length(test_months), "): ", paste(test_months, collapse = ", "), "\n", sep = "")

# Helper: aggregate team expected missing impact for a given fold's training-estimated status rates
agg_game_signals <- function(pg_sub, status_rates_tbl) {
  pg_s <- pg_sub %>%
    left_join(status_rates_tbl, by = c("in_risk_set", "rep_status")) %>%
    mutate(
      p_rep = coalesce(emp_rate, 0.03),
      # Arm 3 uses Run 3 exact out-of-fold p_run3 on the risk set, and identical p_rep on continuing already-Out rows
      p_r3  = ifelse(in_risk_set, p_run3, p_rep),
      miss_rep_pts = p_rep * imp_pts,
      miss_r3_pts  = p_r3  * imp_pts,
      miss_rep_min = p_rep * exp_min,
      miss_r3_min  = p_r3  * exp_min
    )
  pg_s %>%
    group_by(season, game_id, team_id) %>%
    summarise(
      team_miss_rep_pts = sum(miss_rep_pts, na.rm = TRUE),
      team_miss_r3_pts  = sum(miss_r3_pts,  na.rm = TRUE),
      team_miss_rep_min = sum(miss_rep_min, na.rm = TRUE),
      team_miss_r3_min  = sum(miss_r3_min,  na.rm = TRUE),
      .groups = "drop"
    )
}

fold_preds <- list()
coef_rows <- list()

for (fm in test_months) {
  tr_games_idx <- games$month < fm
  te_games_idx <- games$month == fm
  tr_gids <- games$game_id[tr_games_idx]
  te_gids <- games$game_id[te_games_idx]

  # Estimate 8 AM report status absence rates strictly inside the training fold
  sr <- pg %>%
    filter(game_id %in% tr_gids) %>%
    group_by(in_risk_set, rep_status) %>%
    summarise(emp_rate = mean(actual_absent, na.rm = TRUE), n = n(), .groups = "drop")

  # Compute team-level expected missing impact for training & test games using training-fold rates
  sig <- agg_game_signals(pg %>% filter(game_id %in% c(tr_gids, te_gids)), sr)

  g_fold <- games %>%
    filter(game_id %in% c(tr_gids, te_gids)) %>%
    left_join(sig %>% transmute(season, game_id, home_team_id = team_id,
                                h_rep_pts = team_miss_rep_pts, h_r3_pts = team_miss_r3_pts,
                                h_rep_min = team_miss_rep_min, h_r3_min = team_miss_r3_min),
              by = c("season", "game_id", "home_team_id")) %>%
    left_join(sig %>% transmute(season, game_id, away_team_id = team_id,
                                a_rep_pts = team_miss_rep_pts, a_r3_pts = team_miss_r3_pts,
                                a_rep_min = team_miss_rep_min, a_r3_min = team_miss_r3_min),
              by = c("season", "game_id", "away_team_id")) %>%
    mutate(
      # Positive delta = away loses MORE expected impact than home -> favors Home
      delta_rep_pts = coalesce(a_rep_pts, 0) - coalesce(h_rep_pts, 0),
      delta_r3_pts  = coalesce(a_r3_pts,  0) - coalesce(h_r3_pts,  0),
      delta_r3_excess_pts = delta_r3_pts - delta_rep_pts,
      delta_rep_min = coalesce(a_rep_min, 0) - coalesce(h_rep_min, 0),
      delta_r3_min  = coalesce(a_r3_min,  0) - coalesce(h_r3_min,  0)
    )

  tr_df <- g_fold %>% filter(month < fm)
  te_df <- g_fold %>% filter(month == fm)

  m1 <- glm(home_win ~ net_diff + home_b2b + away_b2b + rest_diff, data = tr_df, family = binomial())
  m2 <- glm(home_win ~ net_diff + home_b2b + away_b2b + rest_diff + delta_rep_pts, data = tr_df, family = binomial())
  m3 <- glm(home_win ~ net_diff + home_b2b + away_b2b + rest_diff + delta_r3_pts, data = tr_df, family = binomial())
  m4 <- glm(home_win ~ net_diff + home_b2b + away_b2b + rest_diff + delta_rep_pts + delta_r3_excess_pts, data = tr_df, family = binomial())
  # Minutes-only sensitivity check
  m2_min <- glm(home_win ~ net_diff + home_b2b + away_b2b + rest_diff + delta_rep_min, data = tr_df, family = binomial())
  m3_min <- glm(home_win ~ net_diff + home_b2b + away_b2b + rest_diff + delta_r3_min, data = tr_df, family = binomial())

  te_df$p_arm1 <- as.numeric(predict(m1, newdata = te_df, type = "response"))
  te_df$p_arm2 <- as.numeric(predict(m2, newdata = te_df, type = "response"))
  te_df$p_arm3 <- as.numeric(predict(m3, newdata = te_df, type = "response"))
  te_df$p_arm4 <- as.numeric(predict(m4, newdata = te_df, type = "response"))
  te_df$p_arm2_min <- as.numeric(predict(m2_min, newdata = te_df, type = "response"))
  te_df$p_arm3_min <- as.numeric(predict(m3_min, newdata = te_df, type = "response"))

  fold_preds[[fm]] <- te_df
  coef_rows[[fm]] <- data.frame(
    fold = fm, n_train = nrow(tr_df), n_test = nrow(te_df),
    beta_rep_pts = coef(m2)[["delta_rep_pts"]],
    beta_r3_pts  = coef(m3)[["delta_r3_pts"]],
    beta_excess_pts = coef(m4)[["delta_r3_excess_pts"]],
    p_excess = summary(m4)$coefficients["delta_r3_excess_pts", "Pr(>|z|)"]
  )
}

oos <- bind_rows(fold_preds) %>% arrange(game_date, game_id)
coefs_df <- bind_rows(coef_rows)

# ---- 5. Metrics + 2,000-resample game-date block bootstrap (set.seed(547))
calc_metrics <- function(y, p) {
  pc <- pmin(pmax(p, 1e-6), 1 - 1e-6)
  brier <- mean((pc - y)^2)
  ll    <- -mean(y * log(pc) + (1 - y) * log(1 - pc))
  acc   <- mean((pc >= 0.5) == (y == 1))
  # AUC via rank statistic
  n1 <- sum(y == 1); n0 <- sum(y == 0)
  r <- rank(pc)
  auc <- (sum(r[y == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
  # Calibration intercept & slope via logistic recalibration
  logit_p <- qlogis(pc)
  cal_fit <- suppressWarnings(glm(y ~ logit_p, family = binomial()))
  c(brier = brier, log_loss = ll, acc = acc, auc = auc,
    cal_intercept = unname(coef(cal_fit)[1]), cal_slope = unname(coef(cal_fit)[2]))
}

# Quintile calibration table
calc_quintiles <- function(y, p, arm_name) {
  q <- cut(p, breaks = quantile(p, probs = seq(0, 1, 0.2)), include.lowest = TRUE, labels = paste0("Q", 1:5))
  data.frame(arm = arm_name, quintile = q, y = y, p = p) %>%
    group_by(arm, quintile) %>%
    summarise(n = n(), mean_pred = mean(p), obs_rate = mean(y), diff = mean(y) - mean(p), .groups = "drop")
}

arms <- c(arm1_baseline = "p_arm1", arm2_report = "p_arm2", arm3_run3 = "p_arm3",
          arm4_rep_plus_excess = "p_arm4", arm2_min_sens = "p_arm2_min", arm3_min_sens = "p_arm3_min")

point_est <- do.call(rbind, lapply(names(arms), function(nm) {
  m <- calc_metrics(oos$home_win, oos[[arms[[nm]]]])
  data.frame(arm = nm, t(m), stringsAsFactors = FALSE)
}))

# Block bootstrap over game_date clusters
dates_u <- unique(oos$game_date)
idx_by_date <- split(seq_len(nrow(oos)), oos$game_date)
n_d <- length(dates_u)

set.seed(547)
boot_brier <- matrix(NA_real_, N_BOOT, length(arms), dimnames = list(NULL, names(arms)))
boot_ll    <- matrix(NA_real_, N_BOOT, length(arms), dimnames = list(NULL, names(arms)))
boot_acc   <- matrix(NA_real_, N_BOOT, length(arms), dimnames = list(NULL, names(arms)))

for (b in seq_len(N_BOOT)) {
  samp_d <- sample.int(n_d, n_d, replace = TRUE)
  ii <- unlist(idx_by_date[samp_d], use.names = FALSE)
  yb <- oos$home_win[ii]
  for (nm in names(arms)) {
    pb <- pmin(pmax(oos[[arms[[nm]]]][ii], 1e-6), 1 - 1e-6)
    boot_brier[b, nm] <- mean((pb - yb)^2)
    boot_ll[b, nm]    <- -mean(yb * log(pb) + (1 - yb) * log(1 - pb))
    boot_acc[b, nm]   <- mean((pb >= 0.5) == (yb == 1))
  }
}

ci_pair <- function(mat, a, b) {
  d <- mat[, a] - mat[, b]
  c(diff = mean(d), lo = unname(quantile(d, 0.025)), hi = unname(quantile(d, 0.975)))
}

pairs <- list(
  c("arm2_report", "arm1_baseline"),
  c("arm3_run3",   "arm1_baseline"),
  c("arm3_run3",   "arm2_report"),
  c("arm4_rep_plus_excess", "arm2_report"),
  c("arm3_min_sens", "arm2_min_sens")
)

comp_tbl <- do.call(rbind, lapply(pairs, function(pr) {
  a <- pr[1]; b <- pr[2]
  pt_brier <- point_est$brier[point_est$arm == a] - point_est$brier[point_est$arm == b]
  pt_ll    <- point_est$log_loss[point_est$arm == a] - point_est$log_loss[point_est$arm == b]
  pt_acc   <- point_est$acc[point_est$arm == a] - point_est$acc[point_est$arm == b]
  cb <- ci_pair(boot_brier, a, b)
  cl <- ci_pair(boot_ll, a, b)
  ca <- ci_pair(boot_acc, a, b)
  data.frame(
    comparison = paste(a, "minus", b),
    brier_diff = pt_brier, brier_lo = cb["lo"], brier_hi = cb["hi"],
    ll_diff    = pt_ll,    ll_lo    = cl["lo"], ll_hi    = cl["hi"],
    acc_diff   = pt_acc,   acc_lo   = ca["lo"], acc_hi   = ca["hi"],
    stringsAsFactors = FALSE
  )
}))

# Per-season breakdown
by_season <- oos %>%
  group_by(season) %>%
  summarise(
    n_games = n(),
    brier_arm1 = mean((p_arm1 - home_win)^2),
    brier_arm2 = mean((p_arm2 - home_win)^2),
    brier_arm3 = mean((p_arm3 - home_win)^2),
    ll_arm1 = -mean(home_win * log(pmin(pmax(p_arm1, 1e-6), 1-1e-6)) + (1 - home_win) * log(1 - pmin(pmax(p_arm1, 1e-6), 1-1e-6))),
    ll_arm2 = -mean(home_win * log(pmin(pmax(p_arm2, 1e-6), 1-1e-6)) + (1 - home_win) * log(1 - pmin(pmax(p_arm2, 1e-6), 1-1e-6))),
    ll_arm3 = -mean(home_win * log(pmin(pmax(p_arm3, 1e-6), 1-1e-6)) + (1 - home_win) * log(1 - pmin(pmax(p_arm3, 1e-6), 1-1e-6))),
    acc_arm1 = mean((p_arm1 >= 0.5) == (home_win == 1)),
    acc_arm2 = mean((p_arm2 >= 0.5) == (home_win == 1)),
    acc_arm3 = mean((p_arm3 >= 0.5) == (home_win == 1)),
    .groups = "drop"
  )

# Save game-level CSV & results JSON
dir.create("docs/research", recursive = TRUE, showWarnings = FALSE)
csv_path <- "docs/research/injury_forecast_signal_games.csv"
write.csv(
  oos %>% select(season, month, game_id, game_date, home_team, away_team, home_win, margin,
                 net_diff, home_b2b, away_b2b, rest_diff,
                 delta_rep_pts, delta_r3_pts, delta_r3_excess_pts,
                 p_arm1, p_arm2, p_arm3, p_arm4, p_arm2_min, p_arm3_min),
  csv_path, row.names = FALSE
)

# ---- 6. Independent second derivation from saved CSV (stat-study Section 7)
chk <- read.csv(csv_path, stringsAsFactors = FALSE)
b1_chk <- mean((chk$p_arm1 - chk$home_win)^2)
b2_chk <- mean((chk$p_arm2 - chk$home_win)^2)
b3_chk <- mean((chk$p_arm3 - chk$home_win)^2)
stopifnot(abs(b1_chk - point_est$brier[point_est$arm == "arm1_baseline"]) < 1e-9)
stopifnot(abs(b2_chk - point_est$brier[point_est$arm == "arm2_report"])   < 1e-9)
stopifnot(abs(b3_chk - point_est$brier[point_est$arm == "arm3_run3"])     < 1e-9)
cat("Second derivation from CSV matched within 1e-9: TRUE\n")

quintiles <- bind_rows(
  calc_quintiles(oos$home_win, oos$p_arm1, "arm1_baseline"),
  calc_quintiles(oos$home_win, oos$p_arm2, "arm2_report"),
  calc_quintiles(oos$home_win, oos$p_arm3, "arm3_run3")
)

res <- list(
  skill = "stat-study v1.2",
  issue = 547L,
  seed = 547L,
  n_boot = N_BOOT,
  n_oos_games = nrow(oos),
  n_oos_dates = n_d,
  test_months = test_months,
  poison_tests = list(team_pit = ok_team_poison, player_impact_pit = ok_imp_poison),
  second_derivation_ok = TRUE,
  point_estimates = point_est,
  pairwise_comparisons = comp_tbl,
  by_season = by_season,
  quintile_calibration = quintiles,
  fold_coefficients = coefs_df
)

writeLines(
  toJSON(res, auto_unbox = TRUE, pretty = TRUE, digits = 6, na = "null"),
  "docs/research/injury_forecast_signal_study_results.json"
)

cat("\n=== PHASE 1 WALK-FORWARD RESULTS (n =", nrow(oos), "games,", n_d, "dates) ===\n")
print(point_est, digits = 5, row.names = FALSE)
cat("\n=== PAIRWISE COMPARISONS (2,000-resample date-block bootstrap 95% CI) ===\n")
print(comp_tbl, digits = 5, row.names = FALSE)
cat("\n=== BY SEASON ===\n")
print(by_season, digits = 5)
cat("\n=== LAST FOLD COEFFICIENTS ===\n")
print(tail(coefs_df, 3), digits = 4, row.names = FALSE)
