# ==============================================================================
# tools/rapm_blend_study.R
#
# Walk-forward backtest of blending 2026-27 possessions into 2025-26 RAPM
# (NBA_analytics#261). Deterministic, re-runnable from repo root.
# ==============================================================================

suppressPackageStartupMessages({
  library(jsonlite)
  library(Matrix)
})

source("R/rapm_blend.R")

if (!file.exists("config.R") || !file.exists("docs/research/rapm_blend_rules.json")) {
  stop("Run from the repo root with docs/research/rapm_blend_rules.json present.")
}

dirty <- system2("git", c("status", "--porcelain", "--untracked-files=no"), stdout = TRUE)
if (length(dirty) > 0L) {
  stop("Refusing to run with uncommitted changes to tracked code.")
}

rules <- jsonlite::fromJSON("docs/research/rapm_blend_rules.json", simplifyVector = FALSE)
for (df in rules$data_files) {
  if (!file.exists(df$path)) stop(sprintf("Missing required data file: %s", df$path))
  actual_md5 <- unname(tools::md5sum(df$path))
  if (!identical(actual_md5, df$md5)) {
    stop(sprintf("MD5 mismatch for %s: expected %s, got %s", df$path, df$md5, actual_md5))
  }
}

source_commit <- trimws(system2("git", c("rev-parse", "HEAD"), stdout = TRUE)[1])
rules_commit  <- trimws(system2("git", c("log", "-n", "1", "--format=%H", "--", "docs/research/rapm_blend_rules.json"), stdout = TRUE)[1])

lg <- as.data.frame(readRDS("cache/prediction_accuracy_log.rds"))
sp <- as.data.frame(readRDS("cache/matchups_schedule_2027.rds"))
p26_obj <- readRDS("cache/nba_possessions_2026.rds")
p27_obj <- readRDS("cache/nba_possessions_2027.rds")
prior_df <- as.data.frame(readRDS("cache/rapm_ratings.rds"))

# Audit 2025-26 possessions
p26 <- p26_obj$possessions
n_p26_raw <- nrow(p26)
p26_clean_mask <- p26$count_as_possession == TRUE & p26$points >= 0 & p26$points <= 8
n_p26_clean <- sum(p26_clean_mask, na.rm = TRUE)
n_p26_002_clean <- sum(p26_clean_mask & grepl("^002", as.character(p26$game_id)), na.rm = TRUE)
n_g26 <- length(unique(p26$game_id))

lg$game_date <- as.Date(lg$game_date)
comp_cols <- c("comp_bottom_up", "comp_rapm", "comp_shot_fatigue", "comp_embeddings", "comp_home_court", "sigma_game")
lg$has_comps <- Reduce(`&`, lapply(comp_cols, function(c) is.finite(as.numeric(lg[[c]]))))
lg$resolved  <- lg$status == "RESOLVED" & !is.na(lg$target_home_win)

sp$game_id <- as.character(sp$game_id)
tip_col <- if ("game_date_time" %in% names(sp)) "game_date_time" else "start_date"
tip_raw <- sp[[tip_col]]
sp$tip_utc <- if (inherits(tip_raw, "POSIXct")) {
  as.POSIXct(format(tip_raw, tz = "UTC", usetz = FALSE), tz = "UTC")
} else {
  as.POSIXct(sub("Z$", "", as.character(tip_raw)), format = "%Y-%m-%dT%H:%M", tz = "UTC")
}

lg_2027 <- lg[lg$game_date >= as.Date("2026-07-01"), , drop = FALSE]
n_lg_2027 <- nrow(lg_2027)
n_lg_2027_resolved <- sum(lg_2027$resolved)
n_lg_2027_comps <- sum(lg_2027$resolved & lg_2027$has_comps)
d <- lg_2027[lg_2027$has_comps & lg_2027$resolved, , drop = FALSE]
d$game_id <- as.character(d$game_id)
d$tip_utc <- sp$tip_utc[match(d$game_id, sp$game_id)]
d$pred_utc <- as.POSIXct(format(as.POSIXct(d$prediction_timestamp), tz = "UTC"), tz = "UTC")
d$pregame_ok <- !is.na(d$tip_utc) & !is.na(d$pred_utc) & d$pred_utc < d$tip_utc
d <- d[d$pregame_ok, , drop = FALSE]
d <- d[order(d$game_date, d$tip_utc, d$game_id), , drop = FALSE]
d$home_abbr <- normalize_nba_team_abbr(sp$home_abbreviation[match(d$game_id, sp$game_id)])
d$away_abbr <- normalize_nba_team_abbr(sp$away_abbreviation[match(d$game_id, sp$game_id)])

# Map 2026-27 possessions to dates using full box-score points, then clean (H5)
p27_raw <- p27_obj$possessions
n_p27_raw <- nrow(p27_raw)
p27_game_dates <- map_possessions_to_dates(p27_raw, p27_obj$team_map, sp)
keep_p27 <- p27_raw$count_as_possession == TRUE & p27_raw$points >= 0 & p27_raw$points <= 8
keep_p27[is.na(keep_p27)] <- FALSE
p27 <- p27_raw[keep_p27, , drop = FALSE]
n_p27_clean <- nrow(p27)
p27_row_dates <- unname(p27_game_dates[as.character(p27$game_id)])

# Player -> team map (prior_df + modal 2026-27 team for rookies/new players)
prior_df$team <- normalize_nba_team_abbr(prior_df$team)
prior_team_map <- setNames(prior_df$team, as.character(prior_df$player_id))

# Team-level RAPM matching season_simulator.R:337-343 (top 10 by total_rapm * fixed rotation weights)
team_rapm_rot10 <- function(r_df, p_team_map) {
  tms <- unname(p_team_map[as.character(r_df$player_id)])
  ok <- !is.na(tms) & tms != ""
  r_sub <- r_df[ok, , drop = FALSE]
  r_sub$team <- tms[ok]
  tapply(seq_len(nrow(r_sub)), r_sub$team, function(idx) {
    vals <- sort(as.numeric(r_sub$total_rapm[idx]), decreasing = TRUE)
    k <- min(10L, length(vals))
    w <- RAPM_BLEND_ROT_W[seq_len(k)]
    sum(vals[seq_len(k)] * w)
  })
}

tr_prior <- team_rapm_rot10(prior_df, prior_team_map)

u_dates <- sort(unique(d$game_date))
n_games <- nrow(d)
p_base <- numeric(n_games)
p_ridge <- numeric(n_games)
p_share <- numeric(n_games)
margin_base <- numeric(n_games)
margin_ridge <- numeric(n_games)
margin_share <- numeric(n_games)

for (dt in u_dates) {
  dt <- as.Date(dt, origin = "1970-01-01")
  poss_sub <- filter_possessions_before_date(p27, p27_row_dates, dt, allowed_seasons = 2027L)
  fit_r <- fit_prior_informed_rapm(poss_sub, prior_df, lambda = RAPM_BLEND_LAMBDA)
  fit_s <- fit_season_share_rapm(poss_sub, prior_df, lambda = RAPM_BLEND_LAMBDA)

  # Extend team map with 2026-27 players not in prior_df
  cur_team_map <- prior_team_map
  if (nrow(poss_sub) > 0L) {
    off_tm <- normalize_nba_team_abbr(unname(p27_obj$team_map[as.character(poss_sub$offense_team_id)]))
    for (col in c("off_player_1","off_player_2","off_player_3","off_player_4","off_player_5")) {
      pids <- as.character(poss_sub[[col]])
      miss <- is.na(cur_team_map[pids]) & !is.na(pids) & pids != ""
      if (any(miss)) cur_team_map[pids[miss]] <- off_tm[miss]
    }
  }

  tr_r <- team_rapm_rot10(fit_r, cur_team_map)
  tr_s <- team_rapm_rot10(fit_s, cur_team_map)

  idx <- which(d$game_date == dt)
  for (i in idx) {
    ht <- d$home_abbr[i]
    at <- d$away_abbr[i]
    d_prior <- unname(tr_prior[ht]) - unname(tr_prior[at])
    d_r     <- unname(tr_r[ht]) - unname(tr_r[at])
    d_s     <- unname(tr_s[ht]) - unname(tr_s[at])
    if (!is.finite(d_prior) || !is.finite(d_r) || !is.finite(d_s)) {
      stop(sprintf("Non-finite team RAPM diff for %s vs %s on %s", ht, at, as.character(dt)))
    }

    sched_i <- suppressWarnings(as.numeric(d$comp_schedule[i]))
    if (!is.finite(sched_i)) sched_i <- 0
    other_comps <- as.numeric(d$comp_bottom_up[i]) + as.numeric(d$comp_shot_fatigue[i]) +
                   as.numeric(d$comp_embeddings[i]) + as.numeric(d$comp_home_court[i]) +
                   sched_i
    cr_base  <- as.numeric(d$comp_rapm[i])
    cr_ridge <- cr_base + RAPM_BLEND_W0 * (d_r - d_prior)
    cr_share <- cr_base + RAPM_BLEND_W0 * (d_s - d_prior)

    sig <- as.numeric(d$sigma_game[i])
    margin_base[i]  <- other_comps + cr_base
    margin_ridge[i] <- other_comps + cr_ridge
    margin_share[i] <- other_comps + cr_share

    p_base[i]  <- stats::pnorm(margin_base[i] / sig)
    p_ridge[i] <- stats::pnorm(margin_ridge[i] / sig)
    p_share[i] <- stats::pnorm(margin_share[i] / sig)
  }
}

y_raw <- d$target_home_win
y <- if (is.logical(y_raw)) as.numeric(y_raw) else suppressWarnings(as.numeric(y_raw))
if (any(is.na(y))) {
  y <- as.numeric(as.character(y_raw) %in% c("TRUE", "1", "Win", "win"))
}
stopifnot(!any(is.na(y)), !any(is.na(p_base)), !any(is.na(p_ridge)), !any(is.na(p_share)))

# Check reproduction of logged predicted_home_win_prob
repro_max_diff <- max(abs(p_base - as.numeric(d$predicted_home_win_prob)), na.rm = TRUE)

s_base  <- score_predictions(p_base, y)
s_ridge <- score_predictions(p_ridge, y)
s_share <- score_predictions(p_share, y)

week_block <- format(d$game_date, "%G-W%V")
n_boot <- suppressWarnings(as.integer(Sys.getenv("RAPM_BLEND_N_BOOT", "2000")))
if (is.na(n_boot) || n_boot < 1L) n_boot <- 2000L

ll_diff_ridge <- -(y * log(pmin(pmax(p_ridge, RAPM_BLEND_EPS_P), 1 - RAPM_BLEND_EPS_P)) +
                   (1 - y) * log(1 - pmin(pmax(p_ridge, RAPM_BLEND_EPS_P), 1 - RAPM_BLEND_EPS_P))) -
                 (-(y * log(pmin(pmax(p_base, RAPM_BLEND_EPS_P), 1 - RAPM_BLEND_EPS_P)) +
                   (1 - y) * log(1 - pmin(pmax(p_base, RAPM_BLEND_EPS_P), 1 - RAPM_BLEND_EPS_P))))
br_diff_ridge <- (p_ridge - y)^2 - (p_base - y)^2

boot_ll_ridge <- block_bootstrap_diff(ll_diff_ridge, week_block, n_boot = n_boot, seed = RAPM_BLEND_SEED)
boot_br_ridge <- block_bootstrap_diff(br_diff_ridge, week_block, n_boot = n_boot, seed = RAPM_BLEND_SEED)

ll_diff_share <- -(y * log(pmin(pmax(p_share, RAPM_BLEND_EPS_P), 1 - RAPM_BLEND_EPS_P)) +
                   (1 - y) * log(1 - pmin(pmax(p_share, RAPM_BLEND_EPS_P), 1 - RAPM_BLEND_EPS_P))) -
                 (-(y * log(pmin(pmax(p_base, RAPM_BLEND_EPS_P), 1 - RAPM_BLEND_EPS_P)) +
                   (1 - y) * log(1 - pmin(pmax(p_base, RAPM_BLEND_EPS_P), 1 - RAPM_BLEND_EPS_P))))
br_diff_share <- (p_share - y)^2 - (p_base - y)^2

boot_ll_share <- block_bootstrap_diff(ll_diff_share, week_block, n_boot = n_boot, seed = RAPM_BLEND_SEED)
boot_br_share <- block_bootstrap_diff(br_diff_share, week_block, n_boot = n_boot, seed = RAPM_BLEND_SEED)

# Detectable size (80% power = 2.8 * SE from bootstrap half-width)
se_ll <- (boot_ll_ridge$hi - boot_ll_ridge$lo) / (2 * 1.96)
detectable_ll <- 2.8 * se_ll

# Secondary 2 (exploratory/in-sample): ensemble weight re-check on winning variant
win_is_ridge <- boot_ll_ridge$mean <= boot_ll_share$mean
cr_win <- if (win_is_ridge) (margin_ridge - (margin_base - as.numeric(d$comp_rapm))) else (margin_share - (margin_base - as.numeric(d$comp_rapm)))
w_grid <- seq(0.05, 0.45, by = 0.05)
sched_vec <- suppressWarnings(as.numeric(d$comp_schedule))
sched_vec[!is.finite(sched_vec)] <- 0
w_ll <- sapply(w_grid, function(w) {
  m_w <- (w / 0.25) * cr_win + ((1 - w) / 0.75) * (as.numeric(d$comp_bottom_up) + as.numeric(d$comp_shot_fatigue) + as.numeric(d$comp_embeddings)) +
         as.numeric(d$comp_home_court) + sched_vec
  p_w <- stats::pnorm(m_w / as.numeric(d$sigma_game))
  score_predictions(p_w, y)$log_loss
})
best_w <- w_grid[which.min(w_ll)]

per_game <- data.frame(
  game_id = d$game_id,
  game_date = as.character(d$game_date),
  week_block = week_block,
  home_team = d$home_team,
  away_team = d$away_team,
  target_home_win = y,
  p_base = p_base,
  p_ridge = p_ridge,
  p_share = p_share,
  stringsAsFactors = FALSE
)
write.csv(per_game, "docs/research/rapm_blend_per_game.csv", row.names = FALSE)

# Real seeded 30-game hand-check against schedule box scores & logged pre-game probs (C3)
set.seed(RAPM_BLEND_SEED)
hc_idx <- sort(sample(seq_len(nrow(per_game)), size = min(30L, nrow(per_game))))
hc_rows <- lapply(hc_idx, function(i) {
  gid <- d$game_id[i]
  sp_i <- match(gid, sp$game_id)
  h_pts <- as.integer(sp$home_score[sp_i])
  a_pts <- as.integer(sp$away_score[sp_i])
  win_sp <- as.integer(h_pts > a_pts)
  p_log <- as.numeric(d$predicted_home_win_prob[i])
  ok <- (win_sp == y[i]) && (abs(p_log - p_base[i]) < 0.01)
  data.frame(
    row_id = gid,
    reader = "automated_source_check",
    source = "matchups_schedule_2027.rds + prediction_accuracy_log.rds",
    seen = sprintf("score=%d-%d, y=%d, log_p=%.4f, base_p=%.4f", h_pts, a_pts, y[i], p_log, p_base[i]),
    verdict = if (ok) "match" else "mismatch",
    stringsAsFactors = FALSE
  )
})
hc <- do.call(rbind, hc_rows)
hc_errors <- sum(hc$verdict != "match")
write.csv(hc, "docs/research/rapm_blend_handcheck.csv", row.names = FALSE)

# Second derivation from CSV without calling score_predictions (M4: clipped)
pg_read <- read.csv("docs/research/rapm_blend_per_game.csv", stringsAsFactors = FALSE)
pb_c <- pmin(pmax(pg_read$p_base, RAPM_BLEND_EPS_P), 1 - RAPM_BLEND_EPS_P)
pr_c <- pmin(pmax(pg_read$p_ridge, RAPM_BLEND_EPS_P), 1 - RAPM_BLEND_EPS_P)
ll_b2 <- -mean(pg_read$target_home_win * log(pb_c) + (1 - pg_read$target_home_win) * log(1 - pb_c))
ll_r2 <- -mean(pg_read$target_home_win * log(pr_c) + (1 - pg_read$target_home_win) * log(1 - pr_c))
stopifnot(abs((ll_r2 - ll_b2) - boot_ll_ridge$mean) < 1e-6)

verdict <- if (boot_ll_ridge$lo > 0 || boot_ll_ridge$hi < 0) {
  if (boot_ll_ridge$mean < 0) "better" else "worse"
} else {
  "cannot be told apart"
}

results <- list(
  settings = list(
    skill = "stat-study v1.3",
    issue = 261L,
    seed = RAPM_BLEND_SEED,
    lambda = RAPM_BLEND_LAMBDA,
    n_boot = n_boot,
    n_games = n_games,
    n_week_blocks = boot_ll_ridge$n_blocks,
    smallest_diff_ll = 0.002,
    smallest_diff_brier = 0.001,
    total_season_games = 1230L,
    w0 = RAPM_BLEND_W0,
    w0_pct = 25L,
    ci_level = 95L,
    zero = 0L,
    tol_str = "1e-6",
    mde_power_pct = 80L,
    rot_n = 10L,
    n_abbr_norm = 6L,
    n_r_files = 4L,
    n_hc_target = 30L,
    n_amendment = 1L,
    n_secondary = 2L,
    n_match_ratio = 1L,
    n_neutral_site = sum(sp$neutral_site[match(d$game_id, sp$game_id)] == TRUE, na.rm = TRUE)
  ),
  audit = list(
    source_commit = source_commit,
    rules_commit = rules_commit,
    repro_max_prob_diff = repro_max_diff,
    handcheck_n = nrow(hc),
    handcheck_errors = hc_errors
  ),
  data_quality = list(
    n_possessions_2026_raw = n_p26_raw,
    n_possessions_2026_clean = n_p26_clean,
    n_possessions_2026_002_clean = n_p26_002_clean,
    n_games_2026_poss = n_g26,
    n_possessions_2027_raw = n_p27_raw,
    n_possessions_2027_clean = n_p27_clean,
    n_games_2027_poss = length(unique(p27$game_id)),
    n_sched_completed_not_in_p27 = sum(sp$status_type_completed == TRUE, na.rm = TRUE) - length(unique(p27$game_id)),
    n_lg_2027 = n_lg_2027,
    n_lg_2027_resolved = n_lg_2027_resolved,
    n_lg_2027_comps = n_lg_2027_comps,
    n_pregame_logged = n_games
  ),
  primary = list(
    baseline_log_loss = s_base$log_loss,
    ridge_log_loss = s_ridge$log_loss,
    log_loss_diff = boot_ll_ridge$mean,
    log_loss_ci_lo = boot_ll_ridge$lo,
    log_loss_ci_hi = boot_ll_ridge$hi,
    detectable_size_halfwidth = (boot_ll_ridge$hi - boot_ll_ridge$lo) / 2,
    detectable_size_ll = detectable_ll,
    baseline_brier = s_base$brier,
    ridge_brier = s_ridge$brier,
    brier_diff = boot_br_ridge$mean,
    brier_ci_lo = boot_br_ridge$lo,
    brier_ci_hi = boot_br_ridge$hi,
    baseline_correct = s_base$correct,
    ridge_correct = s_ridge$correct,
    mean_abs_dp = mean(abs(p_ridge - p_base)),
    max_abs_dp = max(abs(p_ridge - p_base)),
    calib_base_pred = mean(p_base),
    calib_ridge_pred = mean(p_ridge),
    calib_obs = mean(y),
    verdict = verdict
  ),
  secondary = list(
    share_log_loss = s_share$log_loss,
    share_log_loss_diff = boot_ll_share$mean,
    share_ci_lo = boot_ll_share$lo,
    share_ci_hi = boot_ll_share$hi,
    share_brier = s_share$brier,
    share_brier_diff = boot_br_share$mean,
    share_correct = s_share$correct,
    winning_variant = if (win_is_ridge) "prior-informed ridge" else "season-share mix",
    best_ensemble_weight = best_w,
    best_ensemble_log_loss = min(w_ll)
  )
)

writeLines(
  jsonlite::toJSON(results, auto_unbox = TRUE, digits = 6, pretty = TRUE, na = "null"),
  "docs/research/rapm_blend_study_results.json"
)
cat("DONE: rapm_blend_study.R | n_games=", n_games, " | verdict=", verdict, "\n", sep = "")
