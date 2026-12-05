# ==============================================================================
# tools/live_wp_model/run_bakeoff.R  (NFL_analytics#281) - single entry point
#
#   NFL_LIVE_WP_DATA_DIR=<folder with pbp_<season>.rds> Rscript tools/live_wp_model/run_bakeoff.R
#
# 1. Rebuild leak-free pre-game margins for every game (margins.R).
# 2. Build the play table (plays.R): 2002-2025 with rebuilt margins; 2026 with the published
#    margins from cache/prediction_accuracy_log.rds.
# 3. Rolling-origin CV: 8 folds x 4 families x 2 variants (models.R), EP table refit per fold.
# 4. Select the family by mean `full` log loss; refit it on 2002-2025; score 2026 once against
#    the score-and-clock model; gate (gate.R).
# 5. Write web/public/data/live_wp_model.json and docs/live_wp_model_bakeoff.md (export.R).
# Intermediates go to cache/live_wp/ (gitignored).
# ==============================================================================

local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  here <- if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else file.path(getwd(), "tools", "live_wp_model")
  source(file.path(here, "setup.R"))
})
lw_setup()

t_start <- Sys.time()
say <- function(...) cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n")
dir.create(LIVE_WP_CACHE_DIR, recursive = TRUE, showWarnings = FALSE)
cache_path <- function(name) file.path(LIVE_WP_CACHE_DIR, name)

# ---- 1. margins ------------------------------------------------------------------------------
seasons_all <- LIVE_WP_TRAIN_FIRST_SEASON:LIVE_WP_TEST_SEASON
pbp <- lw_read_pbp(seasons_all)
say("pbp rows: %d (%d-%d)", nrow(pbp), min(seasons_all), max(seasons_all))
starters <- lw_qb_starters_from_pbp(pbp)
mg <- lw_rebuild_margins(readRDS(CACHE_EPA_METRICS), readRDS(CACHE_SCHEDULES), starters, seasons_all)
saveRDS(mg$games, cache_path("margins.rds")); saveRDS(mg$ridge_audit, cache_path("ridge_audit.rds"))
stopifnot(all(mg$ridge_audit$method != "ridge" | mg$ridge_audit$max_train_season < mg$ridge_audit$target_season))
say("margins rebuilt: %d games (%d Elo-only)", nrow(mg$games), sum(mg$games$margin_source == "elo_only"))

pub <- readRDS(CACHE_PREDICTION_ACCURACY_LOG)
pub <- pub[startsWith(pub$game_id, paste0(LIVE_WP_TEST_SEASON, "_")) & !is.na(pub$projected_margin), ]
pub <- pub[order(pub$log_source != "LOGGED_PREGAME"), ]          # a logged pre-game row wins a duplicate
pub <- pub[!duplicated(pub$game_id), c("game_id", "projected_margin")]
mc <- merge(mg$games[mg$games$season == LIVE_WP_TEST_SEASON, c("game_id", "projected_margin")], pub,
            by = "game_id", suffixes = c("_rebuilt", "_published"))
margin_check <- list(n = nrow(mc), cor = cor(mc$projected_margin_rebuilt, mc$projected_margin_published),
                     mad = mean(abs(mc$projected_margin_rebuilt - mc$projected_margin_published)))
say("margin check %d: n=%d cor=%.4f mad=%.3f", LIVE_WP_TEST_SEASON, margin_check$n, margin_check$cor, margin_check$mad)

# ---- 2. plays --------------------------------------------------------------------------------
hist_seasons <- LIVE_WP_TRAIN_FIRST_SEASON:max(LIVE_WP_CV_SEASONS)
stopifnot(!LIVE_WP_TEST_SEASON %in% hist_seasons)
plays <- lw_build_plays(pbp[pbp$season %in% hist_seasons, ], mg$games)
test_all <- lw_build_plays(pbp[pbp$season == LIVE_WP_TEST_SEASON, ], mg$games)
test <- lw_build_plays(pbp[pbp$season == LIVE_WP_TEST_SEASON, ], pub)
rm(pbp); invisible(gc())
saveRDS(plays, cache_path("plays.rds")); saveRDS(test, cache_path("plays_test.rds"))
plays_by_season <- as.data.frame(table(season = c(plays$season, test$season)), stringsAsFactors = FALSE)
names(plays_by_season) <- c("season", "n"); plays_by_season$season <- as.integer(plays_by_season$season)
say("plays: %d training-era, %d test (%d test games)", nrow(plays), nrow(test), length(unique(test$game_id)))

# ---- 3. rolling-origin CV --------------------------------------------------------------------
cv_rows <- list(); tun_rows <- list(); fid_rows <- list(); audit_rows <- list()
fid_row <- function(scope, fam, variant, tn) {
  data.frame(scope = scope, family = fam, variant = variant,
             gam_grid_err_mean = if (is.null(tn$grid_err_mean)) NA else tn$grid_err_mean,
             gam_grid_err_p99 = if (is.null(tn$grid_err_p99)) NA else tn$grid_err_p99,
             native_err_max = if (is.null(tn$native_err_max)) NA else tn$native_err_max)
}
pick_text <- function(fam, tn) {
  if (fam == "xgboost") sprintf("depth %d, mcw %g, %d rounds", tn$pick$max_depth, tn$pick$min_child_weight, tn$pick$nrounds)
  else if (fam == "nnet") sprintf("size %d, decay %g", tn$pick$size, tn$pick$decay) else "-"
}
for (s in LIVE_WP_CV_SEASONS) {
  tr <- plays[plays$season >= LIVE_WP_TRAIN_FIRST_SEASON & plays$season < s, ]
  sc <- plays[plays$season == s, ]
  audit_rows[[length(audit_rows) + 1]] <- data.frame(
    score_season = s, train_first = min(tr$season), train_last = max(tr$season), n_train = nrow(tr),
    n_score = nrow(sc), test_season_rows = sum(tr$season == LIVE_WP_TEST_SEASON) + sum(sc$season == LIVE_WP_TEST_SEASON))
  stopifnot(max(tr$season) < s, all(sc$season == s), !any(c(tr$season, sc$season) == LIVE_WP_TEST_SEASON))
  ep <- lw_fit_ep_table(tr)
  Xtr <- lw_features(tr, ep); Xsc <- lw_features(sc, ep)
  for (fam in LIVE_WP_FAMILIES) for (v in c("full", "no_timeouts")) {
    t0 <- Sys.time()
    r <- lw_fit_family(fam, v, Xtr, tr$y, tr$season)
    p <- lw_sigmoid(lw_eval_spec(r$spec, Xsc))
    cv_rows[[length(cv_rows) + 1]] <- data.frame(season = s, family = fam, variant = v,
                                                 log_loss = mean(lw_logloss_vec(p, sc$y)), brier = lw_brier(p, sc$y))
    tun_rows[[length(tun_rows) + 1]] <- data.frame(fold = s, family = fam, variant = v, pick = pick_text(fam, r$tuning))
    fid_rows[[length(fid_rows) + 1]] <- fid_row(paste("fold", s), fam, v, r$tuning)
    say("fold %d %-8s %-11s log loss %.5f (%.0f s)", s, fam, v, tail(cv_rows, 1)[[1]]$log_loss,
        as.numeric(difftime(Sys.time(), t0, units = "secs")))
  }
}
cv_all <- do.call(rbind, cv_rows); fold_audit <- do.call(rbind, audit_rows)
saveRDS(cv_all, cache_path("cv.rds")); saveRDS(fold_audit, cache_path("fold_audit.rds"))

means <- aggregate(log_loss ~ family + variant, cv_all, mean)
mf <- means[means$variant == "full", ]
selected <- mf$family[which.min(mf$log_loss)]
say("selected family: %s", selected)

# ---- 4. final test (once) --------------------------------------------------------------------
ep <- lw_fit_ep_table(plays)
Xall <- lw_features(plays, ep)
fit_full <- lw_fit_family(selected, "full", Xall, plays$y, plays$season)
fit_nt <- lw_fit_family(selected, "no_timeouts", Xall, plays$y, plays$season)
tun_rows[[length(tun_rows) + 1]] <- data.frame(fold = "final", family = selected, variant = "full", pick = pick_text(selected, fit_full$tuning))
tun_rows[[length(tun_rows) + 1]] <- data.frame(fold = "final", family = selected, variant = "no_timeouts", pick = pick_text(selected, fit_nt$tuning))
fid_rows[[length(fid_rows) + 1]] <- fid_row("final", selected, "full", fit_full$tuning)
fid_rows[[length(fid_rows) + 1]] <- fid_row("final", selected, "no_timeouts", fit_nt$tuning)

ep_json <- lw_spec_roundtrip(lw_ep_table_json(ep))
ep_rt <- lw_ep_table_from_json(ep_json)                         # score with the table as exported
Xte <- lw_features(test, ep_rt)
p_new <- lw_sigmoid(lw_eval_spec(fit_full$spec, Xte))
p_old <- lw_old_wp(test$lead, test$period, test$clockSec, test$pregameMargin, NFL_MARGIN_SIGMA)
gate <- lw_gate(p_new, p_old, test$y, test$game_id)
saveRDS(list(gate = gate, p_new = p_new, p_old = p_old, game_id = test$game_id, y = test$y), cache_path("final_test.rds"))
say("gate: new %.5f old %.5f ci [%.5f, %.5f] ece new %.5f old %.5f passed=%s", gate$new_log_loss, gate$old_log_loss,
    gate$diff_ci95[1], gate$diff_ci95[2], gate$new_calibration_error, gate$old_calibration_error, gate$passed)
by_period <- do.call(rbind, lapply(sort(unique(test$period)), function(q) {
  i <- test$period == q
  data.frame(period = if (q > LIVE_WP_REG_PERIODS) "OT" else paste0("Q", q), plays = sum(i),
             new_log_loss = .f(mean(lw_logloss_vec(p_new[i], test$y[i])), 5),
             old_log_loss = .f(mean(lw_logloss_vec(p_old[i], test$y[i])), 5))
}))

# ---- 5. export + report ----------------------------------------------------------------------
states <- lw_parity_states()
parity <- lw_parity_sample(states, fit_full$spec, fit_nt$spec, ep_json)
cv_export <- cv_all[cv_all$variant == "full", c("season", "family", "log_loss", "brier")]
lw_write_export(WEB_JSON_LIVE_WP_MODEL, selected, ep_json, fit_full$spec, fit_nt$spec, gate, cv_export, parity)
say("wrote %s (%.0f KB)", WEB_JSON_LIVE_WP_MODEL, file.size(WEB_JSON_LIVE_WP_MODEL) / 1024)

runtime <- as.numeric(difftime(Sys.time(), t_start, units = "mins"))
test_games_all <- unique(test_all$game_id)
R <- list(
  generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), code_commit = lw_git_head(),
  selected = selected, gate = gate, cv_all = cv_all, fold_audit = fold_audit,
  tuning = do.call(rbind, tun_rows), fidelity = {
    fd <- do.call(rbind, fid_rows)
    for (k in c("gam_grid_err_mean", "gam_grid_err_p99", "native_err_max")) fd[[k]] <- ifelse(is.na(fd[[k]]), "-", formatC(fd[[k]], format = "e", digits = 2))
    fd
  },
  by_period = by_period, ridge_audit = mg$ridge_audit, margin_check = margin_check,
  elo_only_games = sum(mg$games$margin_source == "elo_only"),
  test_published_games = nrow(pub),
  test_dropped_games = length(setdiff(test_games_all, unique(test$game_id))),
  test_dropped_plays = sum(!test_all$game_id %in% test$game_id),
  plays_by_season = plays_by_season, runtime_minutes = runtime,
  cuts = c(
    sprintf("Grids kept small for the deadline: xgboost %d points, nnet %d points, one inner validation season (the last training season) instead of several.",
            nrow(LIVE_WP_XGB_GRID), nrow(LIVE_WP_NNET_GRID)),
    sprintf("nnet: grid points tuned on %d sampled inner-training plays for at most %d iterations; the picked point refitted on %d sampled training plays for at most %d iterations; one random start (seed %d).",
            LIVE_WP_NNET_TUNE_ROWS, LIVE_WP_NNET_TUNE_MAXIT, LIVE_WP_NNET_TRAIN_ROWS, LIVE_WP_NNET_MAXIT, LIVE_WP_SEED),
    sprintf("xgboost capped at %d rounds (eta %s) to keep the exported tree dump small.", LIVE_WP_XGB_MAX_ROUNDS, LIVE_WP_XGB_ETA),
    sprintf("EP table fitted on at most %d sampled plays per down.", LIVE_WP_EP_FIT_ROWS)
  )
)
saveRDS(R, cache_path("report_inputs.rds"))
lw_write_report(file.path("docs", "live_wp_model_bakeoff.md"), R)
say("wrote docs/live_wp_model_bakeoff.md")
say("selected=%s gate_passed=%s runtime=%.1f min", selected, gate$passed, runtime)
say("DONE")
