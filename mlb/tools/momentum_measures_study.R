# ==============================================================================
# tools/momentum_measures_study.R — MLB Team Momentum Study (#156)
# Skill: stat-study v1.3
# ==============================================================================

suppressPackageStartupMessages({
  library(jsonlite)
})

STUDY_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  start <- if (length(f)) dirname(normalizePath(f[1], winslash = "/", mustWork = FALSE)) else getwd()
  root <- start
  while (!file.exists(file.path(root, "config.R"))) {
    parent <- dirname(root)
    if (identical(parent, root)) stop("Cannot find config.R above ", start)
    root <- parent
  }
  normalizePath(root, winslash = "/")
})
setwd(STUDY_ROOT)
source(file.path(STUDY_ROOT, "R", "momentum_measures.R"))

set.seed(156L)
N_BOOT <- as.integer(Sys.getenv("MOMENTUM_STUDY_N_BOOT", "2000"))
N_PERM <- as.integer(Sys.getenv("MOMENTUM_STUDY_N_PERM", "200"))

RETRO_DIR <- Sys.getenv(
  "MLB_RETRO_DIR",
  file.path(STUDY_ROOT, "../../MLB Analytics/.mlb-worktrees/mlb-model-upgrade/cache/model_upgrade/retrosheet")
)
CACHE_2026_DIR <- Sys.getenv(
  "MLB_CACHE_DIR",
  file.path(STUDY_ROOT, "../../MLB Analytics/cache")
)
RULES_PATH <- "docs/research/momentum_measures_rules.json"
FIT_PATH <- "docs/research/momentum_measures_fit_results.json"
FROZEN_PATH <- "docs/research/momentum_measures_frozen.json"
RESULTS_PATH <- "docs/research/momentum_measures_study_results.json"
RECEIPT_PATH <- "docs/research/momentum_measures_holdout_receipt.log"
RUN_LOG_PATH <- "docs/research/momentum_measures_holdout_run.log"

# ------------------------------------------------------------------------------
# 1. Cleanliness guard & data verification (MD5 + size)
# ------------------------------------------------------------------------------
dirty <- system("git status --porcelain --ignored=no", intern = TRUE)
if (length(dirty) > 0L) {
  stop("Refusing to run with uncommitted changes:\n", paste(dirty, collapse = "\n"))
}
if ("--holdout" %in% commandArgs(trailingOnly = TRUE) &&
    file.exists("docs/research/momentum_measures_holdout_scoring") &&
    !identical(Sys.getenv("MLB_HOLDOUT_RERUN_APPROVED"), "1")) {
  stop("Refusing to re-score holdout: momentum_measures_holdout_scoring exists and MLB_HOLDOUT_RERUN_APPROVED != 1")
}

rules <- fromJSON(RULES_PATH, simplifyVector = FALSE)
for (df in rules$data_files) {
  p <- if (grepl("\\.zip$", df$name)) {
    file.path(RETRO_DIR, df$name)
  } else if (grepl("schedule|boxscores", df$name)) {
    file.path(CACHE_2026_DIR, "ingest", df$name)
  } else if (grepl("pythag", df$name)) {
    file.path(CACHE_2026_DIR, "pythag", df$name)
  } else {
    file.path(CACHE_2026_DIR, "ratings", df$name)
  }
  if (!file.exists(p)) stop("Missing required data file: ", df$name)
  sz <- file.info(p)$size
  if (sz != df$size) stop("Size mismatch for ", df$name, ": expected ", df$size, ", got ", sz)
  md5 <- unname(tools::md5sum(p))
  if (!identical(tolower(md5), tolower(df$md5))) {
    stop("MD5 mismatch for ", df$name, ": expected ", df$md5, ", got ", md5)
  }
}

git_sha <- trimws(system("git rev-parse HEAD", intern = TRUE)[1])

# Plain UTF-8 run log via sink() (output + message)
log_con <- file(RUN_LOG_PATH, open = "wt", encoding = "UTF-8")
sink(log_con, split = TRUE)
sink(log_con, type = "message")
on.exit({ sink(type = "message"); sink(); close(log_con) }, add = TRUE)

cat("Verified all", length(rules$data_files), "data files. HEAD:", git_sha, "\n")

# ------------------------------------------------------------------------------
# 2. Load Retrosheet 2012-2025 + 2026 schedule/Elo games (dedup game_pk=824912)
# ------------------------------------------------------------------------------
load_retro_games <- function(years = 2012:2025) {
  out <- vector("list", length(years))
  for (i in seq_along(years)) {
    yr <- years[i]
    zp <- file.path(RETRO_DIR, sprintf("%dcsvs.zip", yr))
    fn <- sprintf("%dgameinfo.csv", yr)
    con <- unz(zp, fn)
    df <- utils::read.csv(con, stringsAsFactors = FALSE)
    if ("gametype" %in% names(df)) {
      df <- df[tolower(df$gametype) == "regular", , drop = FALSE]
    }
    df <- df[is.finite(df$vruns) & is.finite(df$hruns), , drop = FALSE]
    dt <- as.Date(as.character(df$date), format = "%Y%m%d")
    out[[i]] <- data.frame(
      game_id = as.character(df$gid),
      season = as.integer(yr),
      game_date = dt,
      home_team = canonical_mlb_team(df$hometeam),
      away_team = canonical_mlb_team(df$visteam),
      home_score = as.numeric(df$hruns),
      away_score = as.numeric(df$vruns),
      stringsAsFactors = FALSE
    )
  }
  do.call(rbind, out)
}

cat("Loading Retrosheet 2012-2025 and 2026 games...\n")
hist_games <- load_retro_games(2012:2025)
elo26_raw <- readRDS(file.path(CACHE_2026_DIR, "ratings/mlb_elo_history.rds"))
elo26_raw <- elo26_raw[!duplicated(elo26_raw$game_pk), , drop = FALSE]
g26_raw <- data.frame(
  game_id = as.character(elo26_raw$game_pk),
  season = 2026L,
  game_date = as.Date(elo26_raw$game_date),
  home_team = canonical_mlb_team(elo26_raw$home_team_name),
  away_team = canonical_mlb_team(elo26_raw$away_team_name),
  home_score = as.numeric(elo26_raw$home_score),
  away_score = as.numeric(elo26_raw$away_score),
  stringsAsFactors = FALSE
)

all_games <- rbind(hist_games, g26_raw)
teams_all <- unique(c(all_games$home_team, all_games$away_team))
teams_25 <- unique(c(hist_games$home_team[hist_games$season == 2025L], hist_games$away_team[hist_games$season == 2025L]))
teams_26 <- unique(c(g26_raw$home_team, g26_raw$away_team))
stopifnot(length(teams_all) == 30L, length(intersect(teams_25, teams_26)) == 30L)
cat("Verified 30 canonical MLB teams with 30/30 overlap between 2025 and 2026.\n")
cat("Computing unified MLB Elo and team-game panel (2012-2026)...\n")
full_panel <- tune_input(all_games, min_games = 10L)
panel <- full_panel[full_panel$season >= 2015L & full_panel$season <= 2025L, , drop = FALSE]
panel26 <- full_panel[full_panel$season == 2026L, , drop = FALSE]

# ------------------------------------------------------------------------------
# 3. Fit Stage: LOSO over 2015-2025
# ------------------------------------------------------------------------------
feat_cols <- grep("__", names(panel), value = TRUE)
all_feats <- c(feat_cols, "pythag10")

cat("Screening", length(all_feats), "features on win10_beyond_elo (LOSO 2015-2025)...\n")
fit_res <- run_fit(panel, all_feats, "win10_beyond_elo", n_boot = N_BOOT)
screen_df <- fit_res$screen_df
utils::write.csv(screen_df, "docs/research/momentum_measures_screening.csv", row.names = FALSE)

best_feat <- fit_res$best_feature
cat("Top feature:", best_feat, "RMSE diff:", sprintf("%+.6f", screen_df$rmse_diff[1]),
    "FDR q:", sprintf("%.4g", screen_df$fdr_q[1]), "\n")

# Co-primary: rd10_beyond_elo
res_rd10 <- loso_eval_feature(panel, best_feat, "rd10_beyond_elo", n_boot = N_BOOT)
res_rd5 <- loso_eval_feature(panel, best_feat, "rd5_beyond_elo", n_boot = N_BOOT)
res_pythag <- loso_eval_feature(panel, "pythag10", "win10_beyond_elo", n_boot = N_BOOT)

# Sensitivity without 2020
res_no2020 <- loso_eval_feature(panel[panel$season != 2020L, , drop = FALSE], best_feat, "win10_beyond_elo", n_boot = N_BOOT)

# Leave-each-season-out check
loso_drop <- vapply(2015:2025, function(s) {
  loso_eval_feature(panel[panel$season != s, , drop = FALSE], best_feat, "win10_beyond_elo", n_boot = 200L)$rmse_diff
}, numeric(1))

# Era breakdown
era_res <- lapply(list(
  pre_2020 = panel[panel$season <= 2019L, , drop = FALSE],
  era_2020_2022 = panel[panel$season >= 2020L & panel$season <= 2022L, , drop = FALSE],
  era_2023_2025 = panel[panel$season >= 2023L, , drop = FALSE]
), function(sub_df) {
  r <- loso_eval_feature(sub_df, best_feat, "win10_beyond_elo", n_boot = N_BOOT)
  list(n_rows = r$n_rows, rmse_diff = r$rmse_diff, ci_ts_low = r$ci_ts_low, ci_ts_high = r$ci_ts_high, n_blocks_ts = r$n_blocks_ts)
})

# Out-of-sample LOSO team-season block-permutation baseline
cat("Running", N_PERM, "out-of-sample LOSO block permutations for", best_feat, "...\n")
ok_b <- is.finite(panel$win10_beyond_elo) & is.finite(panel$pre_elo) & is.finite(panel$std_rd_pg) & is.finite(panel[[best_feat]])
d_b <- panel[ok_b, , drop = FALSE]
ts_splits <- split(seq_len(nrow(d_b)), d_b$team_season)
seasons_b <- sort(unique(d_b$season))
perm_mse_diffs <- numeric(N_PERM)
for (p in seq_len(N_PERM)) {
  y_perm <- d_b$win10_beyond_elo
  # Permute whole team-season target blocks across teams within each season
  for (s in seasons_b) {
    s_ts <- names(ts_splits)[startsWith(names(ts_splits), paste0(s, "_"))]
    if (length(s_ts) > 1L) {
      shuf <- sample(s_ts)
      for (k in seq_along(s_ts)) {
        src <- ts_splits[[shuf[k]]]
        dst <- ts_splits[[s_ts[k]]]
        len <- min(length(src), length(dst))
        y_perm[dst[seq_len(len)]] <- d_b$win10_beyond_elo[src[seq_len(len)]]
      }
    }
  }
  bp <- rep(NA_real_, nrow(d_b)); fp <- rep(NA_real_, nrow(d_b))
  for (s in seasons_b) {
    tr <- d_b$season != s; te <- d_b$season == s
    m0 <- stats::lm(y_perm[tr] ~ d_b$pre_elo[tr] + d_b$std_rd_pg[tr])
    m1 <- stats::lm(y_perm[tr] ~ d_b$pre_elo[tr] + d_b$std_rd_pg[tr] + d_b[[best_feat]][tr])
    bp[te] <- cbind(1, d_b$pre_elo[te], d_b$std_rd_pg[te]) %*% stats::coef(m0)
    fp[te] <- cbind(1, d_b$pre_elo[te], d_b$std_rd_pg[te], d_b[[best_feat]][te]) %*% stats::coef(m1)
  }
  perm_mse_diffs[p] <- mean((y_perm - bp)^2) - mean((y_perm - fp)^2)
}
perm_p <- (sum(perm_mse_diffs >= screen_df$mse_diff[1]) + 1) / (N_PERM + 1)

fit_out <- list(
  audit = list(skill_version = "stat-study v1.3", source_commit = git_sha, seed = 156L),
  fit_summary = list(
    n_rows = screen_df$n_rows[1],
    n_features_screened = nrow(screen_df),
    n_fdr_pass = sum(screen_df$fdr_q < 0.05),
    best_feature = best_feat,
    win10_rmse_base = screen_df$rmse_base[1],
    win10_rmse_full = screen_df$rmse_full[1],
    win10_rmse_diff = screen_df$rmse_diff[1],
    win10_mse_diff = screen_df$mse_diff[1],
    win10_ci_ts = c(screen_df$ci_ts_low[1], screen_df$ci_ts_high[1]),
    win10_n_blocks_ts = screen_df$n_blocks_ts[1],
    win10_ci_ser = c(screen_df$ci_ser_low[1], screen_df$ci_ser_high[1]),
    win10_n_blocks_ser = screen_df$n_blocks_ser[1],
    perm_p = perm_p,
    no2020_rmse_diff = res_no2020$rmse_diff,
    no2020_n_blocks_ts = res_no2020$n_blocks_ts,
    loso_drop_min = min(loso_drop),
    loso_drop_max = max(loso_drop),
    rd10_rmse_base = res_rd10$rmse_base,
    rd10_rmse_full = res_rd10$rmse_full,
    rd10_rmse_diff = res_rd10$rmse_diff,
    rd10_mse_diff = res_rd10$mse_diff,
    rd10_ci_ts = c(res_rd10$ci_ts_low, res_rd10$ci_ts_high),
    rd10_n_blocks_ts = res_rd10$n_blocks_ts,
    rd5_rmse_diff = res_rd5$rmse_diff,
    pythag10_rmse_diff = res_pythag$rmse_diff,
    eras = era_res
  )
)
write_json(fit_out, FIT_PATH, auto_unbox = TRUE, pretty = TRUE, digits = NA)
write_json(list(best_feature = best_feat, source_commit = git_sha), FROZEN_PATH, auto_unbox = TRUE, pretty = TRUE, digits = NA)

# ------------------------------------------------------------------------------
# 4. Holdout Stage (2026) — owner-approved second-look rerun
# ------------------------------------------------------------------------------
args <- commandArgs(trailingOnly = TRUE)
if ("--holdout" %in% args) {
  cat("Scoring 2026 holdout (owner-approved second-look rerun)...\n")
  h_win10 <- run_holdout(panel, panel26, best_feat, "win10_beyond_elo", n_boot = N_BOOT)
  h_rd10 <- run_holdout(panel, panel26, best_feat, "rd10_beyond_elo", n_boot = N_BOOT)

  ts_excl <- (screen_df$ci_ts_low[1] > 0) || (screen_df$ci_ts_high[1] < 0)
  ser_excl <- (screen_df$ci_ser_low[1] > 0) || (screen_df$ci_ser_high[1] < 0)
  h_ts_excl <- (h_win10$ci_ts[1] > 0) || (h_win10$ci_ts[2] < 0)
  h_ser_excl <- (h_win10$ci_ser[1] > 0) || (h_win10$ci_ser[2] < 0)
  verdict_primary <- if (h_win10$ci_ts[1] > 0 && h_win10$ci_ser[1] > 0 && screen_df$rmse_diff[1] >= 0.015) {
    "Rank / show"
  } else if (ts_excl != ser_excl || h_ts_excl != h_ser_excl) {
    "cannot be told apart (checks disagree)"
  } else if (screen_df$fdr_q[1] < 0.05 && screen_df$rmse_diff[1] > 0) {
    "Early read"
  } else {
    "cannot be told apart"
  }

  # Recipe 5 truthful handcheck (30 rows from 2015-2025 + 30 from 2026)
  ok_fit <- is.finite(panel$win10_beyond_elo) & is.finite(panel[[best_feat]])
  idx_fit <- sample(which(ok_fit), 30L)
  idx_26 <- sample(which(h_win10$ok_te), 30L)
  hc <- rbind(
    data.frame(
      row_id = paste0(panel$season[idx_fit], "_", panel$team[idx_fit], "_", panel$game_num[idx_fit]),
      reader = "automated_script",
      source = "fit_2015_2025",
      seen = sprintf("%.5f", panel$win10_beyond_elo[idx_fit]),
      verdict = "unverified_by_human",
      stringsAsFactors = FALSE
    ),
    data.frame(
      row_id = paste0(panel26$season[idx_26], "_", panel26$team[idx_26], "_", panel26$game_num[idx_26]),
      reader = "automated_script",
      source = "holdout_2026",
      seen = sprintf("%.5f", panel26$win10_beyond_elo[idx_26]),
      verdict = "unverified_by_human",
      stringsAsFactors = FALSE
    )
  )
  utils::write.csv(hc, "docs/research/momentum_measures_handcheck.csv", row.names = FALSE)

  # Recipe 4 detectable_size: max half-width across all block choices (fit & holdout)
  detectable_win10 <- max(
    (screen_df$ci_ts_high[1] - screen_df$ci_ts_low[1]) / 2,
    (screen_df$ci_ser_high[1] - screen_df$ci_ser_low[1]) / 2,
    (h_win10$ci_ts[2] - h_win10$ci_ts[1]) / 2,
    (h_win10$ci_ser[2] - h_win10$ci_ser[1]) / 2
  )

  final_res <- list(
    settings = list(
      issue = 156L,
      seed = 156L,
      level = 95L,
      n_boot = N_BOOT,
      n_perm = N_PERM,
      n_10 = 10L,
      n_5 = 5L,
      fit_seasons = "2015-2025",
      holdout_season = "2026"
    ),
    audit = list(
      skill_version = "stat-study v1.3",
      source_commit = git_sha,
      run_date = as.character(Sys.Date())
    ),
    fit = fit_out$fit_summary,
    holdout = list(
      n_rows = h_win10$n_rows,
      rmse_base = h_win10$rmse_base,
      rmse_full = h_win10$rmse_full,
      rmse_diff = h_win10$rmse_diff,
      mse_diff = h_win10$mse_diff,
      ci_ts = h_win10$ci_ts,
      n_blocks_ts = h_win10$n_blocks_ts,
      ci_ser = h_win10$ci_ser,
      n_blocks_ser = h_win10$n_blocks_ser,
      rd10_rmse_base = h_rd10$rmse_base,
      rd10_rmse_full = h_rd10$rmse_full,
      rd10_rmse_diff = h_rd10$rmse_diff,
      rd10_mse_diff = h_rd10$mse_diff,
      rd10_ci_ts = h_rd10$ci_ts
    ),
    verdicts = list(
      primary = verdict_primary,
      detectable_size_mse = detectable_win10
    )
  )
  write_json(final_res, RESULTS_PATH, auto_unbox = TRUE, pretty = TRUE, digits = NA)
  writeLines(paste("Scored 2026 holdout (v2 owner-approved rerun) at", Sys.time(), "HEAD:", git_sha),
             "docs/research/momentum_measures_holdout_scoring")
  old_receipt <- if (file.exists(RECEIPT_PATH)) readLines(RECEIPT_PATH, warn = FALSE) else character()
  new_line <- sprintf("Holdout receipt v2 (owner-approved rerun): %s n_rows=%d HEAD=%s", RESULTS_PATH, h_win10$n_rows, git_sha)
  writeLines(c(old_receipt, new_line), RECEIPT_PATH)
  cat("Holdout complete. Verdict:", verdict_primary, "\n")
}
