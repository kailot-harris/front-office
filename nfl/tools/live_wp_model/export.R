# ==============================================================================
# tools/live_wp_model/export.R  (NFL_analytics#281)
#
# Parity states, the contract export (web/public/data/live_wp_model.json, contract section 4)
# and the bake-off report (docs/live_wp_model_bakeoff.md). Every number in both files comes from
# the run's computed results.
# ==============================================================================

# ~LIVE_WP_PARITY_N deterministic live states: a systematic block that guarantees every period
# 1-5, both possessions, every down, every home and away timeout count 0-3, red-zone and goal-to-go
# spots, plus a few unknown-timeout states (p_full null), then seeded random states.
lw_parity_states <- function(n = LIVE_WP_PARITY_N, seed = LIVE_WP_SEED) {
  set.seed(seed)
  rows <- list()
  add <- function(lead, period, clock, margin, poss, down, ytg, yl, hto, ato) {
    rows[[length(rows) + 1]] <<- data.frame(lead = lead, period = period, clockSec = clock, pregameMargin = margin,
                                            poss = poss, down = down, ydsToGo = ytg, yardline100 = yl,
                                            homeTimeouts = hto, awayTimeouts = ato, stringsAsFactors = FALSE)
  }
  periods <- seq_len(LIVE_WP_REG_PERIODS + 1L)
  k <- 0L
  for (per in periods) for (poss in c("home", "away")) for (to in 0:3) {
    k <- k + 1L
    clock <- if (per > LIVE_WP_REG_PERIODS) sample(0:LIVE_WP_OT_PERIOD_SEC, 1) else sample(0:LIVE_WP_PERIOD_SEC, 1)
    add(sample(-17:17, 1), per, clock, round(runif(1, -10, 10), 1), poss, (k %% 4) + 1L,
        sample(1:15, 1), sample(1:99, 1), to, (to + k) %% 4)
  }
  # Red zone and goal to go, 4th down, late close games.
  for (i in 1:30) {
    per <- sample(periods, 1)
    yl <- sample(1:20, 1)
    add(sample(-10:10, 1), per, sample(0:LIVE_WP_OT_PERIOD_SEC, 1), round(runif(1, -10, 10), 1),
        sample(c("home", "away"), 1), sample(1:4, 1), min(yl, sample(1:10, 1)), yl, sample(0:3, 1), sample(0:3, 1))
  }
  for (i in 1:30) {
    add(sample(-8:8, 1), sample(periods, 1), sample(0:LIVE_WP_PERIOD_SEC, 1), round(runif(1, -10, 10), 1),
        sample(c("home", "away"), 1), 4L, sample(1:12, 1), sample(1:99, 1), sample(0:3, 1), sample(0:3, 1))
  }
  for (i in 1:10) {
    add(sample(-14:14, 1), sample(periods, 1), sample(0:LIVE_WP_PERIOD_SEC, 1), round(runif(1, -10, 10), 1),
        sample(c("home", "away"), 1), sample(1:4, 1), sample(1:20, 1), sample(1:99, 1), NA, NA)
  }
  while (length(rows) < n) {
    per <- sample(periods, 1)
    add(sample(-28:28, 1), per, sample(0:LIVE_WP_PERIOD_SEC, 1), round(runif(1, -14, 14), 1),
        sample(c("home", "away"), 1), sample(1:4, 1), sample(1:25, 1), sample(1:99, 1), sample(0:3, 1), sample(0:3, 1))
  }
  st <- do.call(rbind, rows)[seq_len(n), ]
  # OT clock cannot exceed the OT period.
  ot <- st$period > LIVE_WP_REG_PERIODS
  st$clockSec[ot] <- pmin(st$clockSec[ot], LIVE_WP_OT_PERIOD_SEC)
  # Yards to go cannot exceed the distance to the goal line.
  st$ydsToGo <- pmin(st$ydsToGo, st$yardline100)
  rownames(st) <- NULL
  st
}

# Parity p values from the specs as they appear in the file (round-tripped). p_full is null when
# either timeout count is unknown (the client then evaluates no_timeouts only).
lw_parity_sample <- function(states, spec_full, spec_nt, ep_tab_json) {
  ep_tab <- lw_ep_table_from_json(ep_tab_json)
  st_known <- states
  st_known$homeTimeouts[is.na(st_known$homeTimeouts)] <- 0
  st_known$awayTimeouts[is.na(st_known$awayTimeouts)] <- 0
  X <- lw_features(st_known, ep_tab, frac_eps = LIVE_WP_FRAC_EPS)
  p_full <- lw_sigmoid(lw_eval_spec(spec_full, X))
  p_nt <- lw_sigmoid(lw_eval_spec(spec_nt, X))
  unknown <- is.na(states$homeTimeouts) | is.na(states$awayTimeouts)
  lapply(seq_len(nrow(states)), function(i) {
    s <- as.list(states[i, ])
    s$homeTimeouts <- if (is.na(s$homeTimeouts)) NA else as.integer(s$homeTimeouts)
    s$awayTimeouts <- if (is.na(s$awayTimeouts)) NA else as.integer(s$awayTimeouts)
    s$period <- as.integer(s$period); s$down <- as.integer(s$down)
    list(state = s, p_full = if (unknown[i]) NA else p_full[i], p_no_timeouts = p_nt[i])
  })
}

lw_ep_table_from_json <- function(j) {
  yd <- unlist(j$ydstogo_breaks); yl <- unlist(j$yardline_breaks)
  vals <- array(NA_real_, dim = c(4L, length(yd), length(yl)))
  for (d in 1:4) for (i in seq_along(yd)) vals[d, i, ] <- unlist(j$values[[d]][[i]])
  list(ydstogo_breaks = yd, yardline_breaks = yl, values = vals)
}

lw_git_head <- function() {
  sha <- tryCatch(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE), error = function(e) "")
  if (length(sha) != 1 || !grepl("^[0-9a-f]{40}$", sha)) stop("cannot read the 40-char git HEAD sha")
  sha
}

lw_write_export <- function(path, selected, ep_json, spec_full, spec_nt, gate, cv, parity) {
  out <- list(
    schema_version = LIVE_WP_SCHEMA_VERSION,
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    code_commit = lw_git_head(),
    status = if (isTRUE(gate$passed)) "shipped" else "not_shipped",
    selected_family = selected,
    feature_constants = list(frac_eps = LIVE_WP_FRAC_EPS),
    ep_table = ep_json,
    variants = list(full = spec_full, no_timeouts = spec_nt),
    gate = list(test_season = LIVE_WP_TEST_SEASON, n_games = gate$n_games, n_plays = gate$n_plays,
                metric = "log_loss", new_log_loss = gate$new_log_loss, old_log_loss = gate$old_log_loss,
                diff_ci95 = gate$diff_ci95, new_calibration_error = gate$new_calibration_error,
                old_calibration_error = gate$old_calibration_error, passed = isTRUE(gate$passed)),
    cv = lapply(seq_len(nrow(cv)), function(i) list(season = cv$season[i], family = cv$family[i],
                                                    log_loss = cv$log_loss[i], brier = cv$brier[i])),
    parity_sample = parity
  )
  writeLines(lw_spec_json(out), path, useBytes = TRUE)
  invisible(out)
}

# ---- report ----------------------------------------------------------------------------------
.f <- function(x, d = 4) formatC(x, format = "f", digits = d)
.md_table <- function(df) {
  h <- paste0("| ", paste(names(df), collapse = " | "), " |")
  s <- paste0("|", paste(rep("---", ncol(df)), collapse = "|"), "|")
  b <- apply(df, 1, function(r) paste0("| ", paste(r, collapse = " | "), " |"))
  c(h, s, b)
}

lw_write_report <- function(path, R) {
  cvf <- R$cv_all
  wide <- function(variant) {
    d <- cvf[cvf$variant == variant, ]
    t <- data.frame(season = sort(unique(d$season)))
    for (fam in LIVE_WP_FAMILIES) {
      t[[paste(fam, "log loss")]] <- .f(d$log_loss[d$family == fam][match(t$season, d$season[d$family == fam])])
      t[[paste(fam, "Brier")]] <- .f(d$brier[d$family == fam][match(t$season, d$season[d$family == fam])])
    }
    m <- aggregate(cbind(log_loss, brier) ~ family, d, mean)
    mean_row <- c("**mean**", unlist(lapply(LIVE_WP_FAMILIES, function(f) c(.f(m$log_loss[m$family == f]), .f(m$brier[m$family == f])))))
    rbind(t, setNames(as.list(mean_row), names(t)))
  }
  g <- R$gate
  tun <- R$tuning
  L <- c(
    "# Live win-probability model: bake-off and ship gate (#281)",
    "",
    sprintf("_Written by `tools/live_wp_model/run_bakeoff.R` at %s (code commit `%s`). Every number below comes from that run; do not edit by hand._",
            R$generated_at, R$code_commit),
    "",
    "## Verdict",
    "",
    sprintf("- Selected family: **%s** (lowest mean `full`-variant log loss over the %d rolling-origin folds).", R$selected, length(LIVE_WP_CV_SEASONS)),
    sprintf("- Final test (%d regular season, %d games, %d plays): new log loss **%s**, score-and-clock log loss **%s**.",
            LIVE_WP_TEST_SEASON, g$n_games, g$n_plays, .f(g$new_log_loss, 5), .f(g$old_log_loss, 5)),
    sprintf("- Per-play log-loss difference (new - old): %s, game-clustered bootstrap 95%% interval [%s, %s] (%d resamples, seed %d).",
            .f(g$diff, 5), .f(g$diff_ci95[1], 5), .f(g$diff_ci95[2], 5), LIVE_WP_BOOTSTRAP_N, LIVE_WP_SEED),
    sprintf("- Calibration error (ECE, %d equal-count bins): new %s, score-and-clock %s.", LIVE_WP_ECE_BINS,
            .f(g$new_calibration_error, 5), .f(g$old_calibration_error, 5)),
    sprintf("- Brier: new %s, score-and-clock %s.", .f(g$new_brier, 5), .f(g$old_brier, 5)),
    sprintf("- Gate checks: log loss new <= old: %s; CI lower bound <= 0: %s; calibration new <= old: %s.",
            g$check_log_loss, g$check_ci, g$check_calibration),
    sprintf("- **Gate %s.** `status` in the export: `%s`.", if (g$passed) "PASSED" else "FAILED", if (g$passed) "shipped" else "not_shipped"),
    "",
    "## Rolling-origin cross-validation",
    "",
    sprintf("Fold s trains on %d..s-1 and scores the regular season of s, s = %d..%d. %d is never in any fold (asserted in code; audit table in `cache/live_wp/fold_audit.rds`, checked by `tests/test_live_wp_model.R`). Each fold refits the EP table from its training seasons only. Log loss is per play, probabilities clipped to [%g, 1 - %g].",
            LIVE_WP_TRAIN_FIRST_SEASON, min(LIVE_WP_CV_SEASONS), max(LIVE_WP_CV_SEASONS), LIVE_WP_TEST_SEASON, LIVE_WP_PROB_CLIP, LIVE_WP_PROB_CLIP),
    "",
    "### `full` variant (with timeouts) - used for selection",
    "", .md_table(wide("full")), "",
    "### `no_timeouts` variant",
    "", .md_table(wide("no_timeouts")), "",
    "### Fold audit",
    "", .md_table(R$fold_audit), "",
    "## Families, features and grids",
    "",
    "All features are contract canonical features or their products.",
    "",
    sprintf("- **logistic** (`glm.fit`, binomial): %s; `full` adds %s.",
            paste0("`", LW_FEATURES$logistic$base, "`", collapse = ", "), paste0("`", LW_FEATURES$logistic$timeouts, "`", collapse = ", ")),
    sprintf("- **gam** (`mgcv::bam`, binomial, discrete): `%s`. Exported as a smooth1d grid of %d quantile points for `lead_scaled` and smooth2d grids on frac_left (%d points) x lead (%d) / ep_home (%d) / timeouts_diff (%d).",
            paste(deparse(lw_gam_formula("full"), width.cutoff = 500L), collapse = " "), LIVE_WP_GAM_1D_POINTS,
            length(LIVE_WP_GAM_FRAC_GRID), length(LIVE_WP_GAM_LEAD_GRID), length(LIVE_WP_GAM_EP_GRID), length(LIVE_WP_GAM_TO_GRID)),
    sprintf("- **xgboost** (hist, logloss, eta %s, subsample %s, up to %d rounds, early stop %d): features %s; `full` adds %s. Grid: %s.",
            LIVE_WP_XGB_ETA, LIVE_WP_XGB_SUBSAMPLE, LIVE_WP_XGB_MAX_ROUNDS, LIVE_WP_XGB_EARLY_STOP,
            paste0("`", LW_FEATURES$tree$base, "`", collapse = ", "), paste0("`", LW_FEATURES$tree$timeouts, "`", collapse = ", "),
            paste(sprintf("max_depth %d / min_child_weight %g", LIVE_WP_XGB_GRID$max_depth, LIVE_WP_XGB_GRID$min_child_weight), collapse = "; ")),
    sprintf("- **nnet** (one hidden layer, entropy fit, inputs standardized; tuning fits: %d sampled plays, up to %d iterations; final refit: %d sampled plays, up to %d iterations): same features as xgboost. Grid: %s.",
            LIVE_WP_NNET_TUNE_ROWS, LIVE_WP_NNET_TUNE_MAXIT, LIVE_WP_NNET_TRAIN_ROWS, LIVE_WP_NNET_MAXIT,
            paste(sprintf("size %d / decay %g", LIVE_WP_NNET_GRID$size, LIVE_WP_NNET_GRID$decay), collapse = "; ")),
    "",
    "Tuning (xgboost, nnet) uses only the fold's training seasons: fit on all but the last training season, validate on the last, pick the grid point with the lowest validation log loss (xgboost: also the early-stopped round count), refit on all training seasons. The EP table used during tuning is the fold's (fitted on all of its training seasons, never the scored season).",
    "",
    "### Tuning picks per fold",
    "", .md_table(tun), "",
    "### Export fidelity",
    "",
    .md_table(R$fidelity), "",
    "GAM: mean / 99th-percentile absolute logit difference between the exported grids and mgcv's own prediction on sampled training plays. xgboost / nnet: maximum absolute difference between the exported spec and the native model (xgboost on the logit, nnet on the probability).",
    "",
    "## Final test",
    "",
    sprintf("The selected family is refit on %d-%d (tuned the same way, validating on %d; EP table from %d-%d) and scored once on every %d regular-season play with a situation. `pregameMargin` = the published %d `projected_margin` in `cache/prediction_accuracy_log.rds` (%d games with a published margin; %d plays of %d games without one were not scored).",
            LIVE_WP_TRAIN_FIRST_SEASON, max(LIVE_WP_CV_SEASONS), max(LIVE_WP_CV_SEASONS), LIVE_WP_TRAIN_FIRST_SEASON, max(LIVE_WP_CV_SEASONS),
            LIVE_WP_TEST_SEASON, LIVE_WP_TEST_SEASON, R$test_published_games, R$test_dropped_plays, R$test_dropped_games),
    "",
    sprintf("Score-and-clock model: p = Phi((lead + m f) / (sigma sqrt(f))) with sigma = `NFL_MARGIN_SIGMA` = %s, mirroring `web/lib/live/liveWp.ts::liveHomeWp` (Abramowitz-Stegun Phi, clock clamped at 0 and capped at the period length, overtime f = OT clock / 3600, f <= 0 settles at 1 / 0.5 / 0 by lead). The client additionally replaces m by sigma * Phi^-1(logged probability) when the logged margin misses its kickoff check (`pregameMargin()`); the brief fixes m = published margin, so that substitution is not applied here.",
            NFL_MARGIN_SIGMA),
    "",
    sprintf("| metric | new (%s) | score-and-clock |", R$selected),
    "|---|---|---|",
    sprintf("| log loss | %s | %s |", .f(g$new_log_loss, 5), .f(g$old_log_loss, 5)),
    sprintf("| Brier | %s | %s |", .f(g$new_brier, 5), .f(g$old_brier, 5)),
    sprintf("| calibration error (ECE) | %s | %s |", .f(g$new_calibration_error, 5), .f(g$old_calibration_error, 5)),
    "",
    "### Final-test log loss by quarter",
    "", .md_table(R$by_period), "",
    "## Historical pre-game margins (leak-free rebuild)",
    "",
    "Each game's projected home margin is rebuilt by replaying the production pre-game model walk-forward: ratings snapshots from `tools/backtest_common.R::build_walkforward_games()` (EPA rows strictly before each week), a Ridge-Massey refit per target season s on seasons < s only (`fit_ridge_massey()`), Elo from `run_elo_walkforward()` (pre-update ratings), the 50/50 combination of `tools/forecast_engine.R::compute_game_forecast()`, and the backup-QB shift (`QB_INJURY_RATING_PENALTY_PTS`; a team's starter = its first passer in the game, compared with its usual starter in earlier weeks by `compute_qb_backup_flags()`). Relocated franchises are mapped to their current codes (`LIVE_WP_FRANCHISE_MAP`) so the ratings lookup finds them. A neutral-site game gets no home term in either half.",
    "",
    sprintf("- First season (%d): fewer than 100 earlier games, so the ridge part uses `fallback_margin()` (the production K-blend), and its week 1 (no earlier ratings rows, %d games) uses the Elo margin alone.",
            LIVE_WP_TRAIN_FIRST_SEASON, R$elo_only_games),
    "",
    .md_table(R$ridge_audit), "",
    sprintf("**Sanity check, %d:** rebuilt vs published `projected_margin` on %d games: correlation **%s**, mean absolute difference **%s** points.",
            LIVE_WP_TEST_SEASON, R$margin_check$n, .f(R$margin_check$cor, 4), .f(R$margin_check$mad, 3)),
    "",
    "## Data and labeling choices",
    "",
    "- Plays: regular season only, one row per pbp play with posteam, down, ydstogo >= 1 and yardline_100 (kneels, spikes and penalty plays kept: each is a live state a viewer sees). Score at the snap = `score_differential` (pre-play) in home perspective; clock = `quarter_seconds_remaining`; timeouts clamped to 0-3.",
    "- Label = home team won. Tied games are excluded from training and scoring (a tie settles at 0.5 in the client, outside the model).",
    sprintf("- Play counts by season: %s.", paste(sprintf("%d: %d", R$plays_by_season$season, R$plays_by_season$n), collapse = ", ")),
    "- Data: `pbp_<season>.rds` from `NFL_LIVE_WP_DATA_DIR` (read only); no market-derived fields are read.",
    "",
    "## Runtime and cuts",
    "",
    sprintf("- Runtime of this run: %s minutes.", .f(R$runtime_minutes, 1)),
    paste0("- ", R$cuts),
    ""
  )
  writeLines(L, path, useBytes = TRUE)
}
