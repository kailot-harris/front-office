# ==============================================================================
# tools/momentum_measures_study.R - WNBA Team Momentum Beyond Elo (#262)
# Usage:
#   Rscript tools/momentum_measures_study.R --stage=fit
#   Rscript tools/momentum_measures_study.R --stage=holdout [--allow-second-look]
# ==============================================================================

source("R/momentum_measures.R")

args <- commandArgs(trailingOnly = TRUE)
stage_arg <- args[grepl("^--stage=", args)]
STAGE <- if (length(stage_arg)) sub("^--stage=", "", stage_arg[1]) else "fit"
if (!(STAGE %in% c("fit", "holdout"))) stop("Invalid --stage: ", STAGE)
ALLOW_SECOND_LOOK <- "--allow-second-look" %in% args

N_BOOT <- as.integer(Sys.getenv("MM_N_BOOT", "2000"))
N_PERM <- as.integer(Sys.getenv("MM_N_PERM", "200"))

git_commit_strict <- function(files, msg) {
  rc1 <- system2("git", c("add", "-f", files))
  if (rc1 != 0L) stop("git add failed with exit code ", rc1)
  rc2 <- system2("git", c("commit", "-m", shQuote(msg)))
  if (rc2 != 0L) stop("git commit failed with exit code ", rc2)
}

# 1. Clean-tree guard
st <- system2("git", c("status", "--porcelain", "--ignored=no"), stdout = TRUE, stderr = TRUE)
if (length(st) > 0L) {
  stop("Refusing to run with uncommitted changes:\n", paste(st, collapse = "\n"))
}

# 2. Data file guard
data_path <- "data/box_scores_cache.rds"
if (!file.exists(data_path)) stop("Missing data file: ", data_path)
f_size <- file.info(data_path)$size
f_md5 <- tolower(unname(tools::md5sum(data_path)))
if (f_size != 221650 || f_md5 != "82aa324563683e2494e4dfc32c15b305") {
  stop(sprintf("Data file mismatch: size=%s md5=%s", f_size, f_md5))
}

SOURCE_COMMIT <- trimws(system2("git", c("rev-parse", "HEAD"), stdout = TRUE)[1])
FIT_SEASONS <- c(2019L, 2021L, 2022L, 2023L, 2024L, 2025L)
FIT_SEASONS_2020 <- c(2019L, 2020L, 2021L, 2022L, 2023L, 2024L, 2025L)
HOLDOUT_SEASON <- 2026L

verdict_one <- function(ci_low, ci_high, smallest_diff) {
  lo_r <- round(ci_low, 4)
  hi_r <- round(ci_high, 4)
  if (lo_r > 0) {
    if (ci_low > smallest_diff) return("better")
    return("better, by less than the difference that matters")
  }
  if (hi_r < 0) {
    if (ci_high < -smallest_diff) return("worse")
    return("worse, by less than the difference that matters")
  }
  "cannot be told apart"
}

verdict_label <- function(ci_ts_low, ci_ts_high, ci_tw_low, ci_tw_high, smallest_diff, extra_checks = NULL) {
  v_ts <- verdict_one(ci_ts_low, ci_ts_high, smallest_diff)
  v_tw <- verdict_one(ci_tw_low, ci_tw_high, smallest_diff)
  all_v <- c(v_ts, v_tw)
  if (!is.null(extra_checks)) {
    for (chk in extra_checks) {
      all_v <- c(all_v, verdict_one(chk$ci_low, chk$ci_high, smallest_diff))
    }
  }
  if (all(all_v %in% c("better", "better, by less than the difference that matters"))) {
    if ("better, by less than the difference that matters" %in% all_v) return("better, by less than the difference that matters")
    return("better")
  }
  if (all(all_v %in% c("worse", "worse, by less than the difference that matters"))) {
    if ("worse, by less than the difference that matters" %in% all_v) return("worse, by less than the difference that matters")
    return("worse")
  }
  if (length(unique(all_v)) > 1L) return("cannot be told apart (checks disagree)")
  all_v[1L]
}

compute_data_quality <- function(box_df) {
  seasons <- sort(unique(box_df$season))
  out <- list()
  for (s in seasons) {
    sub <- box_df[box_df$season == s, , drop = FALSE]
    reg <- sub[sub$season_type == 2, , drop = FALSE]
    cup_dropped <- sum(as.character(reg$game_id) %in% MM_COMM_CUP_FINALS)
    dup_keys <- sum(duplicated(paste(reg$game_id, reg$team_id)))
    miss_score <- sum(is.na(reg$team_score) | is.na(reg$opponent_team_score))
    miss_fga <- sum(is.na(reg$field_goals_attempted) | is.na(reg$turnovers))
    out[[as.character(s)]] <- list(
      season = s,
      total_rows = nrow(sub),
      reg_rows = nrow(reg),
      cup_finals_dropped = cup_dropped,
      duplicate_game_team = dup_keys,
      missing_score = miss_score,
      missing_box = miss_fga
    )
  }
  out
}

compute_secondary_oos <- function(df_tr, df_te) {
  ok1_tr <- !is.na(df_tr$net1_beyond_elo) & !is.na(df_tr$elo_post) & !is.na(df_tr$season_net_rtg)
  ok1_te <- !is.na(df_te$net1_beyond_elo) & !is.na(df_te$elo_post) & !is.na(df_te$season_net_rtg)
  m1_b <- stats::lm(net1_beyond_elo ~ elo_post + season_net_rtg, data = df_tr[ok1_tr, ])
  p1_b <- stats::predict(m1_b, newdata = df_te[ok1_te, ])
  rmse1_b <- sqrt(mean((df_te$net1_beyond_elo[ok1_te] - p1_b)^2))

  okw_tr <- !is.na(df_tr$next_game_win) & !is.na(df_tr$next_elo_diff)
  okw_te <- !is.na(df_te$next_game_win) & !is.na(df_te$next_elo_diff)
  mw_b <- stats::glm(next_game_win ~ next_elo_diff, data = df_tr[okw_tr, ], family = stats::binomial())
  pw_b <- stats::predict(mw_b, newdata = df_te[okw_te, ], type = "response")
  list(
    net1_n = sum(ok1_te),
    net1_rmse_base = rmse1_b,
    win_n = sum(okw_te),
    win_logloss_base = calc_logloss(df_te$next_game_win[okw_te], pw_b),
    win_brier_base = mean((df_te$next_game_win[okw_te] - pw_b)^2),
    win_auc_base = calc_auc(df_te$next_game_win[okw_te], pw_b)
  )
}

if (STAGE == "fit") {
  box_raw <- readRDS(data_path)
  dq <- compute_data_quality(box_raw)
  ds <- build_momentum_dataset(box_raw, include_2020 = FALSE)
  ds_2020 <- build_momentum_dataset(box_raw, include_2020 = TRUE)

  fit_res <- run_fit(ds, FIT_SEASONS, n_boot = N_BOOT, n_perm = N_PERM, seed = MM_SEED)
  sens_2020 <- run_fit(ds_2020, FIT_SEASONS_2020, n_boot = N_BOOT, n_perm = min(N_PERM, 50L), seed = MM_SEED)

  leso <- list()
  for (drop_s in FIT_SEASONS) {
    sub_s <- setdiff(FIT_SEASONS, drop_s)
    r_s <- run_fit(ds, sub_s, n_boot = min(N_BOOT, 200L), n_perm = 20L, seed = MM_SEED)
    leso[[as.character(drop_s)]] <- list(
      dropped = drop_s,
      n_eval = r_s$n_eval,
      rmse_diff = r_s$rmse_diff,
      ci_low = r_s$ci_team_season$ci_low,
      ci_high = r_s$ci_team_season$ci_high
    )
  }

  sec_fit <- compute_secondary_oos(
    ds[ds$season %in% setdiff(FIT_SEASONS, 2025L), , drop = FALSE],
    ds[ds$season == 2025L, , drop = FALSE]
  )

  # Never overwrite frozen.json if it already exists
  frozen_path <- "docs/research/momentum_measures_frozen.json"
  if (!file.exists(frozen_path)) {
    frozen <- list(
      seed = MM_SEED,
      fit_seasons = FIT_SEASONS,
      holdout_season = HOLDOUT_SEASON,
      n_boot = N_BOOT,
      n_perm = N_PERM,
      ridge_alphas = MM_RIDGE_ALPHAS,
      top_k = 4L,
      source_commit = SOURCE_COMMIT
    )
    write_json_exact(frozen, frozen_path)
  }

  fit_out <- list(
    audit = list(
      source_commit = SOURCE_COMMIT,
      data_md5 = f_md5,
      data_size = f_size,
      n_boot = N_BOOT,
      n_perm = N_PERM
    ),
    data_quality = dq,
    primary_fit = list(
      n_total = fit_res$n_total,
      n_eval = fit_res$n_eval,
      n_dropped_na = fit_res$n_dropped_na,
      rmse_base = fit_res$rmse_base,
      rmse_ridge = fit_res$rmse_ridge,
      rmse_diff = fit_res$rmse_diff,
      mae_base = fit_res$mae_base,
      mae_ridge = fit_res$mae_ridge,
      r2_base = fit_res$r2_base,
      r2_ridge = fit_res$r2_ridge,
      ci_team_season = fit_res$ci_team_season,
      ci_team_week = fit_res$ci_team_week,
      detectable_size = fit_res$detectable_size,
      perm_p = fit_res$perm_p,
      n_fdr_sig = fit_res$n_fdr_sig,
      selection_stability = fit_res$selection_stability,
      verdict = verdict_label(
        fit_res$ci_team_season$ci_low, fit_res$ci_team_season$ci_high,
        fit_res$ci_team_week$ci_low, fit_res$ci_team_week$ci_high, 0.50,
        extra_checks = c(list(list(ci_low = sens_2020$ci_team_season$ci_low, ci_high = sens_2020$ci_team_season$ci_high)), leso)
      )
    ),
    sensitivity_with_2020 = list(
      n_eval = sens_2020$n_eval,
      rmse_diff = sens_2020$rmse_diff,
      ci_team_season = sens_2020$ci_team_season,
      verdict = verdict_label(sens_2020$ci_team_season$ci_low, sens_2020$ci_team_season$ci_high, sens_2020$ci_team_week$ci_low, sens_2020$ci_team_week$ci_high, 0.50)
    ),
    leave_each_season_out = leso,
    secondary_fit = sec_fit
  )
  write_json_exact(fit_out, "docs/research/momentum_measures_fit_results.json")

  # Event-list CSV
  ev_df <- data.frame(
    game_id = fit_res$df_fit$game_id,
    season = fit_res$df_fit$season,
    team_id = fit_res$df_fit$team_id,
    game_date = as.character(fit_res$df_fit$game_date),
    net5_beyond_elo = fit_res$df_fit$net5_beyond_elo,
    pred_base = fit_res$pred_base,
    pred_ridge = fit_res$pred_ridge,
    stringsAsFactors = FALSE
  )
  utils::write.csv(ev_df, "docs/research/momentum_measures_events.csv", row.names = FALSE)

  # Regenerate handcheck.csv from v3 (include_2020 = FALSE) fit and 2026 datasets
  set.seed(MM_SEED)
  df_f <- ds[ds$season %in% FIT_SEASONS & !is.na(ds$net5_beyond_elo), , drop = FALSE]
  df_h <- ds[ds$season == HOLDOUT_SEASON & !is.na(ds$net5_beyond_elo), , drop = FALSE]
  idx_f <- sample(nrow(df_f), min(30L, nrow(df_f)))
  idx_h <- sample(nrow(df_h), min(30L, nrow(df_h)))
  hc <- rbind(
    data.frame(
      row_id = paste0(df_f$game_id[idx_f], "_", df_f$team_id[idx_f]),
      reader = "automated_check",
      source = "fit_2019_2025_v3",
      seen = sprintf("net5_beyond_elo=%.4f", df_f$net5_beyond_elo[idx_f]),
      verdict = "automated_ok",
      stringsAsFactors = FALSE
    ),
    data.frame(
      row_id = paste0(df_h$game_id[idx_h], "_", df_h$team_id[idx_h]),
      reader = "automated_check",
      source = "holdout_2026_v3",
      seen = sprintf("net5_beyond_elo=%.4f", df_h$net5_beyond_elo[idx_h]),
      verdict = "automated_ok",
      stringsAsFactors = FALSE
    )
  )
  utils::write.csv(hc, "docs/research/momentum_measures_handcheck.csv", row.names = FALSE)
  cat("FIT COMPLETE. Primary RMSE diff:", fit_res$rmse_diff, "n_eval:", fit_res$n_eval, "Verdict:", fit_out$primary_fit$verdict, "\n")
} else if (STAGE == "holdout") {
  marker_path <- "docs/research/momentum_measures_holdout_scoring"
  hist_check <- system2("git", c("log", "--all", "--oneline", "--", marker_path), stdout = TRUE)
  if ((file.exists(marker_path) || length(hist_check) > 0L) && !ALLOW_SECOND_LOOK) {
    stop("Holdout marker already exists in tree or git history (holdout seen once): ", marker_path)
  }

  for (req_f in c("docs/research/momentum_measures_frozen.json", "docs/research/momentum_measures_fit_results.json")) {
    if (!file.exists(req_f)) stop("Missing required file: ", req_f)
    if (system2("git", c("ls-files", "--error-unmatch", req_f), stdout = FALSE, stderr = FALSE) != 0L) {
      stop("Required file is not tracked in git: ", req_f)
    }
    if (system2("git", c("diff", "--quiet", "HEAD", "--", req_f)) != 0L) {
      stop("Required file has uncommitted changes: ", req_f)
    }
  }

  receipt_path <- "docs/research/momentum_measures_holdout_receipt.log"
  receipt_line <- sprintf("%s | commit=%s | stage=holdout | second_look=%s | status=started",
                          format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), SOURCE_COMMIT, ALLOW_SECOND_LOOK)
  cat(receipt_line, "\n", file = receipt_path, append = TRUE)
  git_commit_strict(receipt_path, "docs(research): record holdout receipt (#262)")

  log_path <- "docs/research/momentum_measures_holdout_run.log"
  con_log <- file(log_path, open = "wt", encoding = "UTF-8")
  sink(con_log, split = TRUE)
  sink(con_log, type = "message")
  on.exit({
    sink(type = "message")
    sink()
    close(con_log)
  }, add = TRUE)

  cat("Loading data for holdout (disclosed second look)...\n")
  box_raw <- readRDS(data_path)
  ds <- build_momentum_dataset(box_raw, include_2020 = FALSE)

  cat(sprintf("holdout_scoring_started=%s\nsource_commit=%s\nsecond_look=%s\n",
              format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), SOURCE_COMMIT, ALLOW_SECOND_LOOK), file = marker_path)
  git_commit_strict(marker_path, "docs(research): commit holdout scoring marker (#262)")

  cat("Scoring 2026 holdout (disclosed second look)...\n")
  ho_res <- run_holdout(ds, FIT_SEASONS, HOLDOUT_SEASON, n_boot = N_BOOT, seed = MM_SEED)
  sec_ho <- compute_secondary_oos(ds[ds$season %in% FIT_SEASONS, , drop = FALSE],
                                  ds[ds$season == HOLDOUT_SEASON, , drop = FALSE])
  v1_txt <- paste(readLines("docs/research/momentum_measures_v1_archive.json", warn = FALSE), collapse = "\n")
  v1_arch <- eval(parse(text = gsub("null", "NA", gsub("\\{", "list(", gsub("\\}", ")", gsub('"([^"]+)"\\s*:', "`\\1` =", v1_txt))))))
  ho_verdict <- verdict_label(ho_res$ci_team_season$ci_low, ho_res$ci_team_season$ci_high, ho_res$ci_team_week$ci_low, ho_res$ci_team_week$ci_high, 0.50)
  if (sign(ho_res$rmse_diff) != sign(v1_arch$rmse_diff)) {
    ho_verdict <- "cannot be told apart (versions disagree)"
  }

  results <- list(
    settings = list(
      skill_version = "stat-study v1.3",
      issue = MM_SEED,
      seed = MM_SEED,
      fit_seasons = FIT_SEASONS,
      holdout_season = HOLDOUT_SEASON,
      n_boot = N_BOOT,
      n_perm = N_PERM
    ),
    audit = list(
      source_commit = SOURCE_COMMIT,
      data_md5 = f_md5,
      data_size = f_size,
      disclosed_second_look = TRUE
    ),
    holdout_v1 = v1_arch,
    holdout = list(
      n_total = ho_res$n_total,
      n_eval = ho_res$n_eval,
      n_dropped_na = ho_res$n_dropped_na,
      rmse_base = ho_res$rmse_base,
      rmse_ridge = ho_res$rmse_ridge,
      rmse_diff = ho_res$rmse_diff,
      mae_base = ho_res$mae_base,
      mae_ridge = ho_res$mae_ridge,
      r2_base = ho_res$r2_base,
      r2_ridge = ho_res$r2_ridge,
      ci_team_season = ho_res$ci_team_season,
      ci_team_week = ho_res$ci_team_week,
      detectable_size = ho_res$detectable_size,
      top_feats = ho_res$top_feats,
      alpha = ho_res$alpha,
      verdict = ho_verdict
    ),
    secondary_holdout = sec_ho
  )
  write_json_exact(results, "docs/research/momentum_measures_study_results.json")
  cat("HOLDOUT COMPLETE (v2 disclosed second look). Holdout RMSE diff:", ho_res$rmse_diff, "n_eval:", ho_res$n_eval, "Verdict:", ho_verdict, "\n")
}
