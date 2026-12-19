# ==============================================================================
# tools/injury_forecast_signal_holdout_2027.R
# Phase 2: One-Shot 2026-27 Holdout Test for NBA_analytics#547
# Skill: stat-study v1.2
#
# Refuses to run without HOLDOUT_2027_OPEN=1.
# Zero fitting or tuning on 2026-27: all coefficients and status absence rates
# are frozen on completed seasons (2024-25 & 2025-26) before scoring 2026-27.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})

if (Sys.getenv("HOLDOUT_2027_OPEN") != "1") {
  stop("2026-27 holdout is opened once only with HOLDOUT_2027_OPEN=1")
}

set.seed(547)
N_BOOT <- as.integer(Sys.getenv("INJ_FC_N_BOOT", "2000"))

PRIMARY_DIR <- Sys.getenv("NBA_PRIMARY_DIR", getwd())  # run from the primary checkout root, or set NBA_PRIMARY_DIR
PRIMARY_CACHE <- Sys.getenv("NBA_PRIMARY_CACHE", file.path(PRIMARY_DIR, "cache"))
INJURY_DIR <- Sys.getenv("INJURY_STUDY_DIR", "")
if (!nzchar(INJURY_DIR) || !dir.exists(INJURY_DIR)) {
  stop("Set the INJURY_STUDY_DIR environment variable to an existing folder (currently: '", INJURY_DIR, "')", call. = FALSE)
}
BT515_DIR <- Sys.getenv("BT515_DIR", "")
if (!nzchar(BT515_DIR) || !dir.exists(BT515_DIR)) {
  stop("Set the BT515_DIR environment variable to an existing folder (currently: '", BT515_DIR, "')", call. = FALSE)
}

# ---- 1. Refit frozen models strictly on completed 2024-25 & 2025-26 (Phase 1 CSV + training status rates)
p1_csv <- "docs/research/injury_forecast_signal_games.csv"
if (!file.exists(p1_csv)) stop("Run Phase 1 script first: missing ", p1_csv)
p1 <- read.csv(p1_csv, stringsAsFactors = FALSE) %>%
  mutate(game_date = as.Date(game_date))

# Estimate frozen status absence rates strictly from completed 2024-25 & 2025-26
abs_tab <- read.csv(file.path(INJURY_DIR, "data", "absence_table_players.csv"), stringsAsFactors = FALSE) %>%
  mutate(game_id = as.character(game_id), game_date = as.Date(game_date),
         season = as.integer(season), athlete_id = as.integer(athlete_id)) %>%
  filter(season %in% 2025:2026)

norm_name <- function(s) gsub(" +", " ", trimws(tolower(gsub("[^A-Za-z, ]", "", iconv(s, to = "ASCII//TRANSLIT")))))
rep_hist <- bind_rows(
  read.csv(file.path(INJURY_DIR, "data", "phase3b_forecast_reports_players.csv"), colClasses = "character"),
  read.csv(file.path(INJURY_DIR, "data", "final_forecast_reports_2026_players.csv"), colClasses = "character")
) %>%
  mutate(forecast_date = as.Date(forecast_date)) %>%
  filter(status %in% c("Out", "Doubtful", "Questionable")) %>%
  transmute(game_date = forecast_date, key = norm_name(player),
            sev = match(status, c("Questionable", "Doubtful", "Out"))) %>%
  group_by(game_date, key) %>% summarise(sev = max(sev), .groups = "drop")

nm_map <- abs_tab %>%
  distinct(athlete_id, athlete_display_name) %>% group_by(athlete_id) %>% slice(1) %>% ungroup() %>%
  mutate(key = norm_name(vapply(athlete_display_name, function(z) {
    w <- strsplit(z, " ")[[1]]; paste0(paste(w[-1], collapse = " "), ", ", w[1])
  }, "")))

sr_frozen <- abs_tab %>%
  left_join(nm_map %>% select(athlete_id, key), by = "athlete_id") %>%
  left_join(rep_hist, by = c("game_date", "key")) %>%
  mutate(
    rep_status = c("none", "Questionable", "Doubtful", "Out")[coalesce(sev, 0L) + 1L],
    actual_absent = as.integer(!(label %in% c("played", "coach")))
  ) %>%
  group_by(rep_status) %>%
  summarise(emp_rate = mean(actual_absent, na.rm = TRUE), n = n(), .groups = "drop")

cat("Frozen 2024-26 report status absence rates:\n")
print(sr_frozen)
status_rate_vec <- setNames(sr_frozen$emp_rate, sr_frozen$rep_status)

# Fit frozen logistic models strictly on Phase 1 (2024-25 & 2025-26)
m1_frozen <- glm(home_win ~ net_diff + home_b2b + away_b2b + rest_diff, data = p1, family = binomial())
m2_pts_frozen <- glm(home_win ~ net_diff + home_b2b + away_b2b + rest_diff + delta_rep_pts, data = p1, family = binomial())
beta_rep_pts <- unname(coef(m2_pts_frozen)[["delta_rep_pts"]])
cat(sprintf("Frozen beta_rep_pts (2024-26): %.5f\n", beta_rep_pts))

# ---- 2. Load 2026-27 game spine & genuine LOGGED_PREGAME forecasts
bs <- as.data.frame(readRDS(file.path(PRIMARY_DIR, "box_scores_cache.rds"))) %>%
  mutate(game_date = as.Date(game_date), game_id = as.character(game_id)) %>%
  filter(season %in% 2026:2027, !is.na(team_score), !is.na(opponent_team_score))

exh_names <- c("EAST", "WEST", "Team Chuck", "Team Shaq", "Team Stars", "Team Stripes", "Team Kenny", "Team Candace")
bs <- bs %>% filter(!(team_short_display_name %in% exh_names | opponent_team_short_display_name %in% exh_names))

# Prior-season (2025-26) regular-season net rating (up to 2026-04-15)
prior_net_27 <- bs %>%
  filter(season == 2026, game_date <= as.Date("2026-04-15")) %>%
  distinct(game_id, team_id, .keep_all = TRUE) %>%
  group_by(team_id) %>%
  summarise(prior_season_net = mean(as.numeric(team_score) - as.numeric(opponent_team_score), na.rm = TRUE), .groups = "drop")

tlogs_27 <- bs %>%
  filter(season == 2027) %>%
  transmute(
    season = 2027L, game_id = game_id, game_date = game_date,
    team_id = as.integer(team_id), team_name = as.character(team_short_display_name),
    margin = as.numeric(team_score - opponent_team_score)
  ) %>%
  distinct(game_id, team_id, .keep_all = TRUE)

build_team_pit_27 <- function(tl, pnet, K_PRIOR = 12, SHRINK = 0.65) {
  tl %>%
    arrange(team_id, game_date, game_id) %>%
    left_join(pnet, by = "team_id") %>%
    mutate(prior_season_net = coalesce(prior_season_net, 0.0)) %>%
    group_by(team_id) %>%
    mutate(
      cum_m = cumsum(margin), n_g = row_number(),
      idx_prev = findInterval(as.numeric(game_date) - 1, as.numeric(game_date)),
      past_sum = ifelse(idx_prev > 0, cum_m[pmax(idx_prev, 1)], 0.0),
      past_n   = ifelse(idx_prev > 0, n_g[pmax(idx_prev, 1)], 0L),
      pit_net  = (past_sum + K_PRIOR * SHRINK * prior_season_net) / (past_n + K_PRIOR),
      prev_date = as.Date(ifelse(idx_prev > 0, as.numeric(game_date[pmax(idx_prev, 1)]), NA), origin = "1970-01-01"),
      rest_days = ifelse(is.na(prev_date), 4.0, as.numeric(game_date - prev_date)),
      b2b = as.integer(rest_days == 1)
    ) %>%
    ungroup()
}

tpit_27 <- build_team_pit_27(tlogs_27, prior_net_27)
stopifnot(all(is.na(tpit_27$prev_date) | tpit_27$prev_date < tpit_27$game_date))

# Build 2026-27 games joined to LOGGED_PREGAME production forecasts
plog <- read.csv(file.path(PRIMARY_CACHE, "prediction_accuracy_log.csv"), stringsAsFactors = FALSE) %>%
  filter(season == 2027, status == "RESOLVED", log_source == "LOGGED_PREGAME") %>%
  transmute(
    game_id = as.character(game_id),
    pred_ts = as.character(prediction_timestamp),
    p_prod  = as.numeric(predicted_home_win_prob),
    prod_margin = as.numeric(predicted_margin)
  ) %>%
  distinct(game_id, .keep_all = TRUE)

games_27 <- bs %>%
  filter(season == 2027, team_home_away == "home") %>%
  distinct(game_id, .keep_all = TRUE) %>%
  transmute(
    season = 2027L, game_id = game_id, game_date = game_date,
    home_team_id = as.integer(team_id), away_team_id = as.integer(opponent_team_id),
    home_team = as.character(team_short_display_name),
    away_team = as.character(opponent_team_short_display_name),
    margin = as.numeric(team_score - opponent_team_score),
    home_win = as.integer(team_score > opponent_team_score)
  ) %>%
  inner_join(plog, by = "game_id") %>%
  left_join(tpit_27 %>% transmute(game_id, home_team_id = team_id, home_net = pit_net, home_rest = rest_days, home_b2b = b2b),
            by = c("game_id", "home_team_id")) %>%
  left_join(tpit_27 %>% transmute(game_id, away_team_id = team_id, away_net = pit_net, away_rest = rest_days, away_b2b = b2b),
            by = c("game_id", "away_team_id")) %>%
  mutate(
    net_diff = home_net - away_net,
    rest_diff = pmin(pmax(home_rest - away_rest, -3), 3)
  ) %>%
  arrange(game_date, game_id)

cat(sprintf("2026-27 resolved LOGGED_PREGAME games aligned: %d (%s to %s)\n",
            nrow(games_27), min(games_27$game_date), max(games_27$game_date)))

# ---- 3. Load 2026-27 pre-tip injury snapshots (backfill/injuries/*.rds + data/history/injury_history.csv)
bf_files <- list.files(file.path(BT515_DIR, "backfill", "injuries"), pattern = "\\.rds$", full.names = TRUE)
inj_bf <- bind_rows(lapply(bf_files, function(f) {
  d <- as.Date(sub("\\.rds$", "", basename(f)))
  x <- as.data.frame(readRDS(f))
  if (!nrow(x)) return(NULL)
  x %>% transmute(
    game_date = d,
    team_name = as.character(team_name),
    athlete_id = suppressWarnings(as.integer(player_id)),
    status = as.character(status),
    source = "official_8am_backfill"
  )
}))

inj_hist_csv <- file.path(PRIMARY_DIR, "data", "history", "injury_history.csv")
inj_hist <- read.csv(inj_hist_csv, stringsAsFactors = FALSE) %>%
  transmute(
    game_date = as.Date(date),
    team_name = as.character(team_name),
    athlete_id = suppressWarnings(as.integer(player_id)),
    status = as.character(status),
    source = "daily_history_snapshot"
  ) %>%
  filter(game_date > max(inj_bf$game_date, na.rm = TRUE))

inj_27 <- bind_rows(inj_bf, inj_hist) %>%
  filter(!is.na(athlete_id), status %in% c("Out", "Doubtful", "Questionable")) %>%
  mutate(sev = match(status, c("Questionable", "Doubtful", "Out"))) %>%
  group_by(game_date, team_name, athlete_id) %>%
  summarise(sev = max(sev), source = first(source), .groups = "drop") %>%
  mutate(rep_status = c("Questionable", "Doubtful", "Out")[sev])

# Check date coverage of 2026-27 injury snapshots
g27_dates <- unique(games_27$game_date)
cov_dates <- sum(g27_dates %in% unique(inj_27$game_date))
cat(sprintf("2026-27 injury snapshot date coverage: %d of %d game dates\n", cov_dates, length(g27_dates)))

# ---- 4. Strictly point-in-time player impact for 2026-27 (games dated < D only)
pbox_all <- bind_rows(
  as.data.frame(readRDS(file.path(PRIMARY_CACHE, "player_box_scores_cache.rds"))),
  as.data.frame(readRDS(file.path(PRIMARY_CACHE, "nba_player_box_2026.rds"))),
  as.data.frame(readRDS(file.path(PRIMARY_CACHE, "nba_player_box_2027.rds")))
) %>%
  filter(season_type == 2, season %in% 2024:2027, !is.na(minutes), minutes > 0) %>%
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
    box_num = 0.55 * points + 0.60 * rebounds + 1.10 * assists + 1.40 * steals + 1.20 * blocks - 1.25 * turnovers
  ) %>%
  arrange(athlete_id, game_date, game_id)

lg_2024 <- pbox_all %>% filter(season == 2024)
LG_BOX36 <- sum(lg_2024$box_num) / sum(lg_2024$minutes) * 36

compute_pit_impact_27 <- function(inj_df, pb_df, PRIOR_MIN = 300, WIN_G = 20) {
  pb_ord <- pb_df %>%
    arrange(athlete_id, game_date, game_id) %>%
    group_by(athlete_id) %>%
    mutate(c_min = cumsum(minutes), c_box = cumsum(box_num), c_pm = cumsum(plus_minus)) %>%
    ungroup()
  g_pb <- split(pb_ord, pb_ord$athlete_id)
  n_out <- nrow(inj_df)
  exp_min <- numeric(n_out); bpm36 <- numeric(n_out); max_in <- rep(NA_real_, n_out)
  idx_by_pid <- split(seq_len(n_out), inj_df$athlete_id)
  for (pid_chr in names(idx_by_pid)) {
    ri <- idx_by_pid[[pid_chr]]; m <- g_pb[[pid_chr]]
    if (is.null(m)) next
    S <- as.numeric(m$game_date); D <- as.numeric(inj_df$game_date[ri])
    L <- findInterval(D - 1, S); has <- L > 0
    if (!any(has)) next
    Lh <- L[has]; rh <- ri[has]; max_in[rh] <- S[Lh]
    exp_min[rh] <- vapply(Lh, function(k) mean(m$minutes[max(1L, k - WIN_G + 1L):k]), numeric(1))
    tot_m <- m$c_min[Lh]
    raw_imp <- 0.65 * ((m$c_box[Lh] / tot_m * 36) - LG_BOX36) + 0.35 * (m$c_pm[Lh] / tot_m * 36)
    bpm36[rh] <- raw_imp * (tot_m / (tot_m + PRIOR_MIN))
  }
  out <- data.frame(exp_min = exp_min, bpm36 = bpm36, imp_pts = pmax(0.0, (bpm36 + 2.0) * (exp_min / 36.0)))
  attr(out, "max_input") <- max_in
  out
}

imp_27 <- compute_pit_impact_27(inj_27, pbox_all)
stopifnot(all(is.na(attr(imp_27, "max_input")) | attr(imp_27, "max_input") < as.numeric(inj_27$game_date)))

# Poison test on 2026-27 (10 seeded dates)
p27_dates <- sample(unique(games_27$game_date), min(10, length(g27_dates)))
ok_p27 <- TRUE
for (d in as.list(p27_dates)) {
  sub_i <- inj_27 %>% filter(game_date == d); if (!nrow(sub_i)) next
  pb2 <- pbox_all; j <- pb2$game_date >= d
  pb2$minutes[j] <- sample(1:48, sum(j), TRUE); pb2$box_num[j] <- pb2$box_num[j] + rnorm(sum(j), 0, 5)
  if (!isTRUE(all.equal(compute_pit_impact_27(sub_i, pbox_all), compute_pit_impact_27(sub_i, pb2), check.attributes = FALSE))) ok_p27 <- FALSE
}
cat("2026-27 PIT impact poison test passed:", ok_p27, "\n")
if (!ok_p27) stop("2026-27 poison test FAILED")

inj_27 <- bind_cols(inj_27, imp_27) %>%
  mutate(
    # Excess absence probability above the baseline "none" rate so summing over listed players matches Phase 1 delta
    p_excess = pmax(0, status_rate_vec[rep_status] - status_rate_vec["none"]),
    miss_pts = p_excess * imp_pts
  )

team_miss_27 <- inj_27 %>%
  group_by(game_date, team_name) %>%
  summarise(team_miss_pts = sum(miss_pts, na.rm = TRUE), n_listed = n(), .groups = "drop")

# Join onto games_27 and score ONCE with frozen coefficients
g27 <- games_27 %>%
  left_join(team_miss_27 %>% transmute(game_date, home_team = team_name, h_miss = team_miss_pts, h_listed = n_listed),
            by = c("game_date", "home_team")) %>%
  left_join(team_miss_27 %>% transmute(game_date, away_team = team_name, a_miss = team_miss_pts, a_listed = n_listed),
            by = c("game_date", "away_team")) %>%
  mutate(
    delta_rep_pts = coalesce(a_miss, 0.0) - coalesce(h_miss, 0.0),
    p_prod_clamped = pmin(pmax(p_prod, 1e-5), 1 - 1e-5)
  ) %>%
  mutate(
    p_pit_base = as.numeric(predict(m1_frozen, newdata = ., type = "response")),
    p_pit_rep  = as.numeric(predict(m2_pts_frozen, newdata = ., type = "response")),
    # Add frozen beta_rep_pts * delta_rep_pts on log-odds scale to genuine LOGGED_PREGAME production forecast
    p_prod_plus_rep = plogis(qlogis(p_prod_clamped) + beta_rep_pts * delta_rep_pts)
  )

# Also join backtest_515 Arm A vs Arm B on overlapping games for reconciliation
bt515 <- read.csv(file.path(BT515_DIR, "bt", "scored_games.csv"), stringsAsFactors = FALSE) %>%
  transmute(game_id = as.character(game_id), p_bt515_A = as.numeric(pA), p_bt515_B = as.numeric(pB))
g27 <- g27 %>% left_join(bt515, by = "game_id")

# ---- 5. Metrics + 2,000-resample date-block bootstrap
calc_m <- function(y, p) {
  pc <- pmin(pmax(p, 1e-6), 1 - 1e-6)
  brier <- mean((pc - y)^2)
  ll <- -mean(y * log(pc) + (1 - y) * log(1 - pc))
  acc <- mean((pc >= 0.5) == (y == 1))
  n1 <- sum(y == 1); n0 <- sum(y == 0); r <- rank(pc)
  auc <- (sum(r[y == 1]) - n1 * (n1 + 1) / 2) / (n1 * n0)
  cf <- suppressWarnings(glm(y ~ qlogis(pc), family = binomial()))
  c(brier = brier, log_loss = ll, acc = acc, auc = auc,
    cal_intercept = unname(coef(cf)[1]), cal_slope = unname(coef(cf)[2]))
}

arms27 <- c(
  pit_baseline = "p_pit_base",
  pit_plus_8am_report = "p_pit_rep",
  prod_logged_pregame = "p_prod_clamped",
  prod_plus_8am_report = "p_prod_plus_rep"
)

pt27 <- do.call(rbind, lapply(names(arms27), function(nm) {
  data.frame(arm = nm, t(calc_m(g27$home_win, g27[[arms27[[nm]]]])), stringsAsFactors = FALSE)
}))

# Block bootstrap over game_date
dates_u <- unique(g27$game_date); idx_d <- split(seq_len(nrow(g27)), g27$game_date); n_d <- length(dates_u)
set.seed(547)
bb <- matrix(NA_real_, N_BOOT, length(arms27), dimnames = list(NULL, names(arms27)))
bl <- matrix(NA_real_, N_BOOT, length(arms27), dimnames = list(NULL, names(arms27)))
ba <- matrix(NA_real_, N_BOOT, length(arms27), dimnames = list(NULL, names(arms27)))
for (b in seq_len(N_BOOT)) {
  ii <- unlist(idx_d[sample.int(n_d, n_d, replace = TRUE)], use.names = FALSE)
  yb <- g27$home_win[ii]
  for (nm in names(arms27)) {
    pb <- pmin(pmax(g27[[arms27[[nm]]]][ii], 1e-6), 1 - 1e-6)
    bb[b, nm] <- mean((pb - yb)^2)
    bl[b, nm] <- -mean(yb * log(pb) + (1 - yb) * log(1 - pb))
    ba[b, nm] <- mean((pb >= 0.5) == (yb == 1))
  }
}

comp27 <- do.call(rbind, lapply(list(
  c("pit_plus_8am_report", "pit_baseline"),
  c("prod_plus_8am_report", "prod_logged_pregame")
), function(pr) {
  a <- pr[1]; b <- pr[2]
  db <- bb[, a] - bb[, b]; dl <- bl[, a] - bl[, b]; da <- ba[, a] - ba[, b]
  data.frame(
    comparison = paste(a, "minus", b),
    brier_diff = pt27$brier[pt27$arm == a] - pt27$brier[pt27$arm == b],
    brier_lo = unname(quantile(db, 0.025)), brier_hi = unname(quantile(db, 0.975)),
    ll_diff = pt27$log_loss[pt27$arm == a] - pt27$log_loss[pt27$arm == b],
    ll_lo = unname(quantile(dl, 0.025)), ll_hi = unname(quantile(dl, 0.975)),
    acc_diff = pt27$acc[pt27$arm == a] - pt27$acc[pt27$arm == b],
    acc_lo = unname(quantile(da, 0.025)), acc_hi = unname(quantile(da, 0.975)),
    stringsAsFactors = FALSE
  )
}))

# Reconciliation on backtest_515 overlap
ov <- g27 %>% filter(!is.na(p_bt515_A), !is.na(p_bt515_B))
bt515_summary <- data.frame(
  n_overlap = nrow(ov),
  brier_prod_weekly = mean((ov$p_prod_clamped - ov$home_win)^2),
  brier_prod_plus_rep = mean((ov$p_prod_plus_rep - ov$home_win)^2),
  brier_bt515_A = mean((ov$p_bt515_A - ov$home_win)^2),
  brier_bt515_B = mean((ov$p_bt515_B - ov$home_win)^2),
  ll_prod_weekly = -mean(ov$home_win * log(ov$p_prod_clamped) + (1 - ov$home_win) * log(1 - ov$p_prod_clamped)),
  ll_prod_plus_rep = -mean(ov$home_win * log(ov$p_prod_plus_rep) + (1 - ov$home_win) * log(1 - ov$p_prod_plus_rep)),
  ll_bt515_A = -mean(ov$home_win * log(pmin(pmax(ov$p_bt515_A, 1e-6), 1-1e-6)) + (1 - ov$home_win) * log(1 - pmin(pmax(ov$p_bt515_A, 1e-6), 1-1e-6))),
  ll_bt515_B = -mean(ov$home_win * log(pmin(pmax(ov$p_bt515_B, 1e-6), 1-1e-6)) + (1 - ov$home_win) * log(1 - pmin(pmax(ov$p_bt515_B, 1e-6), 1-1e-6)))
)

# Save CSV + JSON + independent second derivation
csv_27 <- "docs/research/injury_forecast_signal_holdout_2027.csv"
write.csv(g27, csv_27, row.names = FALSE)
chk <- read.csv(csv_27, stringsAsFactors = FALSE)
stopifnot(abs(mean((chk$p_pit_base - chk$home_win)^2) - pt27$brier[pt27$arm == "pit_baseline"]) < 1e-9)
stopifnot(abs(mean((chk$p_prod_plus_rep - chk$home_win)^2) - pt27$brier[pt27$arm == "prod_plus_8am_report"]) < 1e-9)
cat("Second derivation from 2026-27 CSV matched within 1e-9: TRUE\n")

out27 <- list(
  skill = "stat-study v1.2",
  issue = 547L,
  seed = 547L,
  holdout_season = "2026-27",
  scored_once = TRUE,
  n_games = nrow(g27),
  n_dates = n_d,
  date_range = c(as.character(min(g27$game_date)), as.character(max(g27$game_date))),
  injury_snapshot_date_coverage = paste0(cov_dates, "/", length(g27_dates)),
  frozen_beta_rep_pts = beta_rep_pts,
  poison_test_2027_passed = ok_p27,
  point_estimates = pt27,
  pairwise_comparisons = comp27,
  bt515_overlap_reconciliation = bt515_summary
)
writeLines(toJSON(out27, auto_unbox = TRUE, pretty = TRUE, digits = 6, na = "null"),
           "docs/research/injury_forecast_signal_holdout_2027_results.json")

cat("\n=== ONE-SHOT 2026-27 HOLDOUT RESULTS (n =", nrow(g27), "games,", n_d, "dates) ===\n")
print(pt27, digits = 5, row.names = FALSE)
cat("\n=== PAIRWISE COMPARISONS (2,000-resample date-block bootstrap 95% CI) ===\n")
print(comp27, digits = 5, row.names = FALSE)
cat("\n=== RECONCILIATION WITH #515 BACKTEST OVERLAP ===\n")
print(bt515_summary, digits = 5, row.names = FALSE)
