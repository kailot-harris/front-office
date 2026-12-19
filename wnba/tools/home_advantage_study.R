# ==============================================================================
# tools/home_advantage_study.R  (WNBA_analytics#398)
#
# Is the fixed home term in the WNBA game forecast still the right size, and has
# the home side's advantage changed over the seasons? Rules were committed
# before any score: docs/research/home_advantage_study_rules.md.
#
# Research only. Nothing in the pipeline sources or calls this file, and it
# writes only under docs/research/.
#
# Two stages, run in order (env HA_STAGE):
#   fit      - fit seasons only (2019, 2021-2024; 2020 as a sensitivity run).
#              Writes docs/research/home_advantage_study_results.json without a
#              "holdout" block, and the per-game CSV for those seasons.
#   holdout  - 2025-2026, scored ONCE. Refuses to run if the results file
#              already holds a holdout block. Re-derives the fit stage, stops
#              if it does not match what was committed, then adds the holdout.
#
# Inputs (read only): data/box_scores_cache.rds, cache/wnba_schedule_cache.rds,
# cache/prediction_accuracy_log.rds under WNBA_HA_DATA_ROOT (default: repo
# root); web/public/data/forecast_ledger.json from the repo itself.
# Env: HA_N_BOOT_DESC (default 1000), HA_N_BOOT_PRED (default 2000) for a
# smoke run; HA_OUT_DIR (default docs/research) to write a smoke run elsewhere.
# Usage (repo root): HA_STAGE=fit Rscript tools/home_advantage_study.R
# ==============================================================================

local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f)) setwd(normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE))
})
suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
source("config.R")
source("rolling_margin_model.R")
source("R/home_advantage.R")

ISSUE <- 398L
STAGE <- Sys.getenv("HA_STAGE", "")
if (!STAGE %in% c("fit", "holdout")) stop("set HA_STAGE to 'fit' or 'holdout'")
DATA_ROOT <- Sys.getenv("WNBA_HA_DATA_ROOT", ".")
OUT_DIR <- Sys.getenv("HA_OUT_DIR", "docs/research")
N_DESC <- as.integer(Sys.getenv("HA_N_BOOT_DESC", "1000"))
N_PRED <- as.integer(Sys.getenv("HA_N_BOOT_PRED", "2000"))
FIT_SEASONS <- c(2019L, 2021L, 2022L, 2023L, 2024L)
HOLD_SEASONS <- c(2025L, 2026L)
# HA_DRY=1: a code-path rehearsal that never reads 2025-2026. Fit 2019/2021/2022,
# "holdout" 2023-2024, games after 2024 dropped on load, production log skipped.
# Must write outside docs/research.
DRY <- identical(Sys.getenv("HA_DRY"), "1")
if (DRY) { FIT_SEASONS <- c(2019L, 2021L, 2022L); HOLD_SEASONS <- c(2023L, 2024L) }
BUBBLE <- 2020L
H_GRID <- seq(0, 6, by = 0.05)
K_GRID <- c(0.002, 0.005, 0.01, 0.02, 0.05)
SIGMA <- WNBA_MARGIN_SIGMA
H_NOW <- WNBA_HCA
JSON_PATH <- file.path(OUT_DIR, "home_advantage_study_results.json")
CSV_PATH <- file.path(OUT_DIR, "home_advantage_study_games.csv")
set.seed(ISSUE)

if (STAGE == "holdout") {
  if (!file.exists(JSON_PATH)) stop("no fit-stage results: run HA_STAGE=fit first")
  prior <- fromJSON(JSON_PATH, simplifyVector = FALSE)
  if (!is.null(prior$holdout) || isTRUE(prior$stage_log$holdout_started))
    stop("the holdout has already been started or scored once; refusing to score it again")
  # The fit results on disk must be the committed ones (review of PR 400, S1).
  if (!DRY && system2("git", c("ls-files", "--error-unmatch", JSON_PATH), stdout = FALSE, stderr = FALSE) != 0L)
    stop("the results file is not tracked; commit the fit stage first")
  if (!DRY && system2("git", c("diff", "--quiet", "HEAD", "--", JSON_PATH)) != 0L)
    stop("the results file differs from the committed one; commit the fit stage first")
}

# ---------------------------------------------------------------- data -------
box_path <- file.path(DATA_ROOT, "data/box_scores_cache.rds")
if (!file.exists(box_path)) stop("missing ", box_path)
box <- readRDS(box_path)
if (DRY) {
  if (normalizePath(OUT_DIR, mustWork = FALSE) == normalizePath("docs/research", mustWork = FALSE)) stop("HA_DRY must write outside docs/research")
  box <- box[as.integer(box$season) <= 2024L, ]
}
need <- c("game_id", "season", "season_type", "game_date", "team_abbreviation",
          "opponent_team_abbreviation", "team_short_display_name",
          "opponent_team_short_display_name", "team_home_away", "team_score",
          "opponent_team_score", "team_winner", "team_id")
miss <- setdiff(need, names(box)); if (length(miss)) stop("box cache lacks: ", paste(miss, collapse = ", "))

audit <- list()
audit$rows_in <- nrow(box)
audit$per_season <- lapply(split(box, box$season), function(b) list(
  season = b$season[1], rows = nrow(b),
  regular_rows = sum(b$season_type == 2), postseason_rows = sum(b$season_type == 3),
  other_type_rows = sum(!b$season_type %in% c(2, 3)),
  missing = lapply(b[, c("team_score", "opponent_team_score", "team_home_away", "game_date", "team_winner")],
                   function(x) sum(is.na(x))),
  duplicate_game_team_rows = sum(duplicated(b[, c("game_id", "team_id")])),
  teams = length(unique(b$team_abbreviation[b$season_type == 2]))))
names(audit$per_season) <- NULL
if (any(vapply(audit$per_season, function(p) p$duplicate_game_team_rows, 0) > 0)) stop("duplicate (game_id, team_id) rows")
if (any(vapply(audit$per_season, function(p) p$other_type_rows, 0) > 0)) stop("rows with an unknown season_type")

reg_box <- box[box$season_type == 2, ]
post_box <- box[box$season_type == 3, ]
games <- ha_game_rows(reg_box)
audit$winner_flag_disagreements <- sum(games$home_win != games$home_win_flag)
audit$tied_games <- sum(games$home_margin == 0)
if (audit$tied_games > 0) stop("tied final scores in the box cache")

# Rating difference: production's model, called per season as the ledger does.
rd <- do.call(rbind, lapply(sort(unique(reg_box$season)), function(s)
  ha_rating_diff(reg_box[reg_box$season == s, ], ROLLING_WINDOW_SIZE)))
games <- merge(games, rd, by = "game_id", all.x = TRUE)
games <- games[order(games$game_date, games$game_id), ]
games$resid <- games$home_margin - games$rating_diff
games$week <- ha_week_key(games$season, games$game_date)
games$home_ts <- paste(games$season, games$home_team, sep = "_")

# Commissioner's Cup finals (rules doc), checked against the 2026 schedule notes.
cup <- ha_find_cup_finals(games)
games$cup_final <- games$game_id %in% cup
audit$cup_rule_unresolved_seasons <- attr(cup, "unresolved_seasons")
sched_path <- file.path(DATA_ROOT, "cache/wnba_schedule_cache.rds")
cup_check <- list(schedule_file_found = file.exists(sched_path))
if (!DRY && file.exists(sched_path)) {
  sc <- readRDS(sched_path)
  named <- unique(as.character(sc$game_id[grepl("Commissioner's Cup Championship", sc$notes_headline)]))
  cup_check$schedule_seasons <- sort(unique(as.integer(sc$season)))
  cup_check$schedule_named <- named
  cup_check$rule_found_2026 <- unname(cup[names(cup) == "2026"])
  cup_check$agrees <- identical(sort(named), sort(cup_check$rule_found_2026))
  if (!isTRUE(cup_check$agrees)) stop("Cup final rule disagrees with the 2026 schedule notes")
}
cup_tbl <- games[games$cup_final, c("game_id", "season", "game_date", "home_team", "away_team")]
cup_check$games <- lapply(seq_len(nrow(cup_tbl)), function(i) list(
  season = cup_tbl$season[i], game_id = cup_tbl$game_id[i], date = format(cup_tbl$game_date[i]),
  listed_home = cup_tbl$home_team[i], listed_away = cup_tbl$away_team[i]))
audit$cup_finals <- cup_check

games$period <- ifelse(games$season %in% FIT_SEASONS, "fit",
                ifelse(games$season %in% HOLD_SEASONS, "holdout",
                ifelse(games$season == BUBBLE, "bubble", "other")))
if (any(games$period == "other")) stop("unexpected season in the cache")
audit$games_per_season <- lapply(split(games, games$season), function(g) list(
  season = g$season[1], games = nrow(g), cup_finals = sum(g$cup_final),
  no_pregame_rating = sum(is.na(g$rating_diff) & !g$cup_final),
  used_rated = sum(!is.na(g$rating_diff) & !g$cup_final)))
names(audit$games_per_season) <- NULL

use <- games[!games$cup_final, ]
rated <- use[!is.na(use$rating_diff), ]

# ------------------------------------------------------- summaries ----------
boot3 <- function(df, stat, B, seed_off = 0L) {
  list(by_game = ha_block_boot(df, df$game_id, stat, B, ISSUE + seed_off),
       by_week = ha_block_boot(df, df$week, stat, B, ISSUE + seed_off),
       by_home_team_season = ha_block_boot(df, df$home_ts, stat, B, ISSUE + seed_off))
}
season_summary <- function(s) {
  g <- use[use$season == s, ]; r <- rated[rated$season == s, ]
  list(season = s, games = nrow(g), home_wins = sum(g$home_win), home_share = mean(g$home_win),
       home_share_ci = boot3(g, function(z) mean(z$home_win), N_DESC),
       home_wins_from_winner_flag = sum(g$home_win_flag),
       mean_home_margin = mean(g$home_margin),
       mean_home_margin_ci = boot3(g, function(z) mean(z$home_margin), N_DESC),
       rated_games = nrow(r), adjusted_home_term = mean(r$resid),
       adjusted_home_term_lm = unname(coef(lm(resid ~ 1, data = r))[1]),
       adjusted_home_term_ci = boot3(r, function(z) mean(z$resid), N_DESC))
}

# Part 3 helpers
team_games <- function(r) rbind(
  data.frame(unit = paste(r$season, r$home_team), season = r$season, team = r$home_team,
             game_date = r$game_date, game_id = r$game_id, is_home = TRUE, resid = r$resid),
  data.frame(unit = paste(r$season, r$away_team), season = r$season, team = r$away_team,
             game_date = r$game_date, game_id = r$game_id, is_home = FALSE, resid = -r$resid))
reliability <- function(r) {
  tg <- team_games(r)
  curve <- lapply(3:9, function(n) { x <- ha_split_half(tg, n)
    list(n_per_half = n, games_home_and_away_per_half = n, team_seasons = x$units,
         r = if (x$units >= 30) x$r else NA_real_,
         spearman_brown = if (x$units >= 30) ha_spearman_brown(x$r) else NA_real_,
         reported = x$units >= 30) })
  fig <- tg %>% group_by(unit, season, team) %>%
    summarise(n_home = sum(is_home), n_away = sum(!is_home),
              fig = mean(resid[is_home]) - mean(resid[!is_home]),
              se2 = var(resid[is_home]) / sum(is_home) + var(resid[!is_home]) / sum(!is_home),
              .groups = "drop")
  obs_var <- var(fig$fig); chance_var <- mean(fig$se2)
  pairs <- list(); seasons <- sort(unique(fig$season))
  for (s in seasons) if ((s + 1L) %in% seasons) {
    a <- fig[fig$season == s, ]; b <- fig[fig$season == s + 1L, ]
    m <- merge(a, b, by = "team"); pairs[[length(pairs) + 1]] <- data.frame(x = m$fig.x, y = m$fig.y)
  }
  pp <- if (length(pairs)) do.call(rbind, pairs) else data.frame(x = numeric(0), y = numeric(0))
  list(curve = curve, team_seasons = nrow(fig),
       team_figure_median = median(fig$fig), team_figure_range = range(fig$fig),
       variance_observed = obs_var, variance_chance = chance_var,
       share_not_chance = max(0, 1 - chance_var / obs_var),
       next_season_pairs = nrow(pp), next_season_r = if (nrow(pp) >= 3) cor(pp$x, pp$y) else NA_real_,
       next_season_pairs_seasons = "consecutive calendar seasons only")
}

# Part 4
score_block <- function(df, p, p_ref) {
  d_ll <- ha_logloss(p, df$home_win) - ha_logloss(p_ref, df$home_win)
  d_br <- ha_brier(p, df$home_win) - ha_brier(p_ref, df$home_win)
  dd <- cbind(df[, c("game_id", "week", "home_ts")], d_ll = d_ll, d_br = d_br)
  list(games = nrow(df), log_loss = mean(ha_logloss(p, df$home_win)), brier = mean(ha_brier(p, df$home_win)),
       log_loss_diff_vs_current = mean(d_ll),
       log_loss_diff_ci = boot3(dd, function(z) mean(z$d_ll), N_PRED, 1L),
       brier_diff_vs_current = mean(d_br),
       brier_diff_ci = boot3(dd, function(z) mean(z$d_br), N_PRED, 2L))
}
verdict <- function(ci) {
  his <- vapply(ci, function(x) x$hi, 0); los <- vapply(ci, function(x) x$lo, 0)
  if (all(his < 0)) "forecasts better than the current figure"
  else if (all(los > 0)) "forecasts worse than the current figure"
  else "cannot be told apart"
}
calibration <- function(p, y) {
  q <- cut(rank(p, ties.method = "first"), 5, labels = FALSE)
  lapply(1:5, function(i) list(fifth = i, games = sum(q == i), home_wins = sum(y[q == i]),
    observed = mean(y[q == i]), mean_forecast = mean(p[q == i])))
}
cand_scores <- function(df, probs) {
  out <- list(current = list(games = nrow(df), log_loss = mean(ha_logloss(probs$A, df$home_win)),
                             brier = mean(ha_brier(probs$A, df$home_win)),
                             calibration = calibration(probs$A, df$home_win)))
  for (nm in setdiff(names(probs), "A")) {
    ok <- !is.na(probs[[nm]])
    sb <- score_block(df[ok, ], probs[[nm]][ok], probs$A[ok])
    sb$verdict <- verdict(sb$log_loss_diff_ci); sb$calibration <- calibration(probs[[nm]][ok], df$home_win[ok])
    sb$current_log_loss_same_games <- mean(ha_logloss(probs$A[ok], df$home_win[ok]))
    out[[c(B = "fixed_refit", C = "season_updated", D = "running")[[nm]]]] <- sb
  }
  out
}

fit_r <- rated[rated$period == "fit", ]
fit_r <- fit_r[order(fit_r$game_date, fit_r$game_id), ]

# LOSO over fit seasons.
loso <- lapply(FIT_SEASONS, function(s) {
  te <- fit_r[fit_r$season == s, ]; tr <- fit_r[fit_r$season != s, ]
  hB <- ha_fit_fixed(tr$rating_diff, tr$home_win, SIGMA, H_GRID)
  prev <- suppressWarnings(max(c(NA, FIT_SEASONS[FIT_SEASONS < s]), na.rm = TRUE))
  hC <- if (is.finite(prev)) { p <- fit_r[fit_r$season == prev, ]; ha_fit_fixed(p$rating_diff, p$home_win, SIGMA, H_GRID) } else NA_real_
  rD <- ha_running_loso(fit_r, s, FIT_SEASONS, K_GRID, H_NOW, SIGMA)
  hD <- rD$h_pre[match(te$game_id, rD$game_id)]
  list(season = s, hB = hB, hC = hC, kD = rD$k, hD_enter = rD$h_enter,
       games = data.frame(game_id = te$game_id, pA = ha_prob(te$rating_diff, H_NOW, SIGMA),
                          pB = ha_prob(te$rating_diff, hB, SIGMA),
                          pC = if (is.na(hC)) NA_real_ else ha_prob(te$rating_diff, hC, SIGMA),
                          pD = ha_prob(te$rating_diff, hD, SIGMA), hD = hD))
})
lg <- do.call(rbind, lapply(loso, `[[`, "games"))
fit_r <- merge(fit_r, lg, by = "game_id"); fit_r <- fit_r[order(fit_r$game_date, fit_r$game_id), ]

hB_all <- ha_fit_fixed(fit_r$rating_diff, fit_r$home_win, SIGMA, H_GRID)
kD_all <- ha_pick_k(fit_r, FIT_SEASONS, K_GRID, H_NOW, SIGMA)
bub_r <- rated[rated$period %in% c("fit", "bubble"), ]
hB_with_2020 <- ha_fit_fixed(bub_r$rating_diff, bub_r$home_win, SIGMA, H_GRID)
ll_curve <- vapply(H_GRID, function(h) mean(ha_logloss(ha_prob(fit_r$rating_diff, h, SIGMA), fit_r$home_win)), 0)

fit_block <- list(
  seasons = FIT_SEASONS,
  part2_by_season = lapply(FIT_SEASONS, season_summary),
  part2_bubble_2020_context = season_summary(BUBBLE),
  part2_fit_pooled = { g <- use[use$period == "fit", ]; r <- rated[rated$period == "fit", ]
    list(games = nrow(g), home_wins = sum(g$home_win), home_share = mean(g$home_win),
         home_share_ci = boot3(g, function(z) mean(z$home_win), N_DESC),
         rated_games = nrow(r), adjusted_home_term = mean(r$resid),
         adjusted_home_term_ci = boot3(r, function(z) mean(z$resid), N_DESC)) },
  part2_fit_pooled_with_2020 = { r <- bub_r
    list(rated_games = nrow(r), adjusted_home_term = mean(r$resid),
         adjusted_home_term_ci = boot3(r, function(z) mean(z$resid), N_DESC)) },
  part3_reliability = reliability(rated[rated$period == "fit", ]),
  part4_loso = list(
    per_season = lapply(loso, function(x) list(season = x$season, fixed_refit_h = x$hB,
      season_updated_h = x$hC, running_k = x$kD, running_h_entering = x$hD_enter,
      games = nrow(x$games))),
    scores = cand_scores(fit_r, list(A = fit_r$pA, B = fit_r$pB, C = fit_r$pC, D = fit_r$pD)),
    note_season_updated = "no forecast for 2019 (no earlier non-bubble season); compared on 2021-2024 only"),
  part4_chosen_for_holdout = list(fixed_refit_h = hB_all, running_k = kD_all,
    fixed_refit_h_with_2020_sensitivity = hB_with_2020,
    fit_log_loss_at_current = mean(ha_logloss(ha_prob(fit_r$rating_diff, H_NOW, SIGMA), fit_r$home_win)),
    fit_log_loss_at_refit = min(ll_curve),
    h_within_0_001_log_loss_of_best = range(H_GRID[ll_curve <= min(ll_curve) + 0.001])))

settings <- list(issue = ISSUE, dry_rehearsal = DRY, seed = ISSUE, skill = "stat-study v1.2",
  production_home_term_points = H_NOW, margin_sigma = SIGMA, rolling_window = ROLLING_WINDOW_SIZE,
  fit_seasons = FIT_SEASONS, holdout_seasons = HOLD_SEASONS, bubble_season_left_out = BUBBLE,
  h_grid = c(min(H_GRID), max(H_GRID), 0.05), k_grid = K_GRID,
  n_boot_descriptive = N_DESC, n_boot_predictive = N_PRED,
  interval = "95% percentile block bootstrap; blocks: game, season-week (Monday start), home team-season",
  data = "data/box_scores_cache.rds (CACHE_TEAM_BOX), season_type 2 regular season, 3 postseason")

csv_cols <- c("game_id", "season", "game_date", "home_team", "away_team", "home_score", "away_score",
              "home_margin", "home_win", "cup_final", "period", "rating_diff", "resid")
fit_csv <- games[games$period %in% c("fit", "bubble"), csv_cols]
fit_csv <- merge(fit_csv, fit_r[, c("game_id", "pA", "pB", "pC", "pD", "hD")], by = "game_id", all.x = TRUE)
fit_csv <- fit_csv[order(fit_csv$game_date, fit_csv$game_id), ]

write_out <- function(res, csv) {
  dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)
  write_lines_atomic(as.character(toJSON(res, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE)),
                     JSON_PATH, check = "json")
  csv$game_date <- format(csv$game_date)
  num <- vapply(csv, is.numeric, TRUE); csv[num] <- lapply(csv[num], function(x) round(x, 4))
  write_csv_atomic(csv, CSV_PATH, na = "")
}

if (STAGE == "fit") {
  res <- list(settings = settings, audit = audit, fit = fit_block,
              stage_log = list(fit_completed = TRUE, holdout_scored = FALSE))
  write_out(res, fit_csv)
  message("fit stage written: ", JSON_PATH)
  quit(status = 0)
}

# ------------------------------------------------------------ holdout -------
# The fit stage must re-derive exactly as committed.
fresh_fit <- fromJSON(as.character(toJSON(fit_block, auto_unbox = TRUE, digits = 4, na = "null")), simplifyVector = FALSE)
if (!identical(fresh_fit, prior$fit)) stop("fit stage does not re-derive as committed; refusing to score the holdout")

# Mark the attempt before scoring so a crash after scoring is visible.
marker <- prior; marker$stage_log$holdout_started <- TRUE
write_lines_atomic(as.character(toJSON(marker, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE)), JSON_PATH, check = "json")

hr <- rated[rated$period == "holdout", ]; hr <- hr[order(hr$game_date, hr$game_id), ]
hC_by <- vapply(HOLD_SEASONS, function(s) {
  prev <- max(setdiff(sort(unique(rated$season)), BUBBLE)[setdiff(sort(unique(rated$season)), BUBBLE) < s])
  p <- rated[rated$season == prev, ]; ha_fit_fixed(p$rating_diff, p$home_win, SIGMA, H_GRID) }, 0)
names(hC_by) <- HOLD_SEASONS
pathD <- ha_running_path(rbind(fit_r[, c("game_id", "season", "game_date", "resid")],
                               hr[, c("game_id", "season", "game_date", "resid")]), kD_all, H_NOW)
hD_h <- pathD$h_pre[(nrow(fit_r) + 1):(nrow(fit_r) + nrow(hr))]
hr$pA <- ha_prob(hr$rating_diff, H_NOW, SIGMA)
hr$pB <- ha_prob(hr$rating_diff, hB_all, SIGMA)
hr$pC <- ha_prob(hr$rating_diff, hC_by[as.character(hr$season)], SIGMA)
hr$pD <- ha_prob(hr$rating_diff, hD_h, SIGMA); hr$hD <- hD_h
probs_of <- function(d) list(A = d$pA, B = d$pB, C = d$pC, D = d$pD)

ar <- rated[rated$period %in% c("fit", "holdout"), ]
trend <- function(d) unname(coef(lm(resid ~ season, data = d))[2])
brk <- function(d) mean(d$resid[d$period == "holdout"]) - mean(d$resid[d$period == "fit"])
brk_share <- function(d) mean(d$home_win[d$period == "holdout"]) - mean(d$home_win[d$period == "fit"])
au <- use[use$period %in% c("fit", "holdout"), ]

post <- ha_game_rows(post_box)
post$week <- ha_week_key(post$season, post$game_date); post$home_ts <- paste(post$season, post$home_team)
post_tab <- lapply(split(post, post$season), function(p) list(season = p$season[1], games = nrow(p), home_wins = sum(p$home_win)))
names(post_tab) <- NULL

# Part 5: production's own logged forecasts (in-sample).
p5 <- list(prediction_log_found = FALSE)
log_path <- file.path(DATA_ROOT, "cache/prediction_accuracy_log.rds")
if (!DRY && file.exists(log_path)) {
  lg5 <- readRDS(log_path)
  p5$prediction_log_found <- TRUE; p5$rows <- nrow(lg5)
  real <- lg5[lg5$status == "RESOLVED" & !(lg5$is_synthetic %in% TRUE) &
              !is.na(lg5$predicted_home_win_prob) & !is.na(lg5$actual_winner), ]
  p5$resolved_real_rows <- nrow(real)
  p5$seasons <- sort(unique(as.integer(real$season)))
  if (nrow(real)) {
    y <- as.integer(real$actual_winner == real$home_team); pp <- pmin(pmax(real$predicted_home_win_prob, 1e-4), 1 - 1e-4)
    p5$home_wins <- sum(y); p5$log_loss_as_logged <- mean(ha_logloss(pp, y)); p5$brier_as_logged <- mean(ha_brier(pp, y))
    has <- !is.na(real$predicted_margin) & !is.na(real$contrib_hca)
    p5$rows_with_margin_and_home_term <- sum(has)
    if (sum(has)) {
      sg <- ifelse(is.na(real$model_margin_sigma[has]), SIGMA, real$model_margin_sigma[has])
      p_now <- ha_prob(real$predicted_margin[has], 0, sg)
      p_swp <- ha_prob(real$predicted_margin[has] - real$contrib_hca[has] + hB_all, 0, sg)
      p5$logged_home_term_values <- sort(unique(round(real$contrib_hca[has], 3)))
      p5$log_loss_logged_margin <- mean(ha_logloss(p_now, y[has]))
      p5$log_loss_home_term_swapped_to_refit <- mean(ha_logloss(p_swp, y[has]))
    }
  }
}
ledger_path <- "web/public/data/forecast_ledger.json"
if (!DRY && file.exists(ledger_path)) {
  led <- fromJSON(ledger_path)
  p5$ledger_rows <- nrow(led$rows); p5$ledger_kinds <- as.list(table(led$rows$kind))
  p5$ledger_genuine_rows <- sum(led$rows$kind == "genuine")
}
p5$label <- "in-sample: overlaps the holdout season 2026; not an independent test"

hold_block <- list(
  seasons = HOLD_SEASONS,
  part2_by_season = lapply(HOLD_SEASONS, season_summary),
  part2_trend = list(seasons = sort(unique(ar$season)), rated_games = nrow(ar),
    slope_points_per_season = trend(ar),
    slope_ci = list(by_week = ha_block_boot(ar, ar$week, trend, N_DESC, ISSUE + 3L),
                    by_home_team_season = ha_block_boot(ar, ar$home_ts, trend, N_DESC, ISSUE + 3L)),
    per_season_share_slope = unname(coef(lm(home_win ~ season, data = au))[2])),
  part2_break = list(
    adjusted_term_holdout_minus_fit = brk(ar), adjusted_term_ci = boot3(ar, brk, N_DESC, 4L),
    home_share_holdout_minus_fit = brk_share(au), home_share_ci = boot3(au, brk_share, N_DESC, 5L),
    holdout_games = sum(au$period == "holdout"), holdout_home_wins = sum(au$home_win[au$period == "holdout"]),
    fit_games = sum(au$period == "fit"), fit_home_wins = sum(au$home_win[au$period == "fit"])),
  part3_reliability = reliability(hr),
  part4 = list(
    season_updated_h = as.list(hC_by), running_h_entering_holdout = hD_h[1], running_h_end = pathD$h_end,
    pooled = cand_scores(hr, probs_of(hr)),
    by_season = lapply(HOLD_SEASONS, function(s) { d <- hr[hr$season == s, ]
      list(season = s, games = nrow(d), home_wins = sum(d$home_win),
           log_loss = lapply(probs_of(d), function(p) mean(ha_logloss(p, d$home_win)))) })),
  part5_production_log = p5,
  postseason = list(by_season = post_tab, games = nrow(post), home_wins = sum(post$home_win),
    home_share = mean(post$home_win), home_share_ci_by_game = ha_block_boot(post, post$game_id, function(z) mean(z$home_win), N_DESC, ISSUE)))

res <- prior; res$holdout <- hold_block
res$stage_log <- list(fit_completed = TRUE, holdout_started = TRUE, holdout_scored = TRUE)
hold_csv <- games[games$period == "holdout", csv_cols]
hold_csv <- merge(hold_csv, hr[, c("game_id", "pA", "pB", "pC", "pD", "hD")], by = "game_id", all.x = TRUE)
all_csv <- rbind(fit_csv, hold_csv[, names(fit_csv)]); all_csv <- all_csv[order(all_csv$game_date, all_csv$game_id), ]
write_out(res, all_csv)
message("holdout stage written: ", JSON_PATH)
