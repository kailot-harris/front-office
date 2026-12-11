# ==============================================================================
# tools/model_upgrade/evaluate_model_upgrade.R -- SB-8 (MLB-Analytics#218)
#
# Out-of-sample evaluation of candidate MLB game models against the production
# walk-forward Elo and the two ledger baselines (coin flip, home + record).
# Research only: reads cache/model_upgrade/ (tools/model_upgrade/fetch_game_inputs.R)
# and the published forecast_ledger.json; writes only
#   docs/research/model_upgrade_sb8_results.json   (every figure in the doc)
#   cache/model_upgrade/team_game_inputs_<S>.rds    (shape for front-office#290)
# It never touches production code paths, the ledger, or web/public/data.
#
# Steps (each adds to the one before, fitted as a logistic regression on the
# production Elo log-odds plus the new inputs):
#   S0  production Elo, recalibrated (intercept + slope on its log-odds)
#   S1  + probable starting pitcher quality
#   S2  + bullpen rest / recent workload
#   S3  + confirmed lineup quality and platoon advantage
# Folds: train on every earlier season, test on the next (2023 -> 2024,
# 2023-24 -> 2025, 2023-25 -> 2026). Regular season; 2026 postseason reported
# separately (40 games).
#
# Usage: Rscript --vanilla tools/model_upgrade/evaluate_model_upgrade.R
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite); library(dplyr); library(tibble) })
source("config.R")
source("tools/model_upgrade/pregame_features.R")

SEASONS <- 2023:2026
TEST_SEASONS <- 2024:2026

# ---- production engine, verbatim (function definitions only, no logging/IO) --
log_info <- function(...) invisible(NULL); log_warn <- log_info
`%||%` <- function(a, b) if (is.null(a)) b else a
local({
  ex <- parse("mlb_elo_engine.R")
  keep <- c("get_elo_params", "calc_pitcher_game_score", "prior_season_pitcher_lines",
            "seed_pitcher_rgs", "completed_regular_season_games", "simulate_elo_walkforward")
  for (e in ex) {
    if (is.call(e) && identical(e[[1]], as.name("<-")) && as.character(e[[2]]) %in% keep) eval(e, globalenv())
  }
})
# No prior-season FanGraphs file is cached for any season in this worktree, so
# every season starts pitchers at the default rGS (the engine's fallback).
seed_pitcher_rgs <- function(season = 2024, default_rgs = 50) numeric()

run_engine <- function(d) {
  s <- d$schedule
  s <- s[s$game_type == "R", , drop = FALSE]
  sched <- data.frame(game_pk = s$game_pk, game_type = s$game_type, game_date = s$game_start,
                      season = as.character(d$season), home_team_id = s$home_team_id,
                      away_team_id = s$away_team_id, home_team_name = s$home_team_name,
                      away_team_name = s$away_team_name,
                      home_score = ifelse(s$status %in% c("Final", "Completed Early", "Game Over"), s$home_score, NA),
                      away_score = ifelse(s$status %in% c("Final", "Completed Early", "Game Over"), s$away_score, NA),
                      stringsAsFactors = FALSE)
  st <- d$pitching[d$pitching$appearance == 1L, , drop = FALSE]
  starters <- data.frame(game_pk = st$game_pk, side = st$side, pitcher_id = as.character(st$pitcher_id),
                         k = st$k, outs = st$outs, bb = st$bb, h = st$h, r = st$r, hr = st$hr,
                         ip = st$outs / 3)
  res <- simulate_elo_walkforward(sched, starters, NULL, get_elo_params())
  h <- res$history
  data.frame(game_pk = h$game_pk, p_engine = h$home_win_prob, base_elo_diff = h$base_home_elo - h$base_away_elo)
}

# ---- ledger baseline (same function the ledger uses) -------------------------
source("tools/build_forecast_ledger.R")
home_rate <- function(season) {
  e <- MLB_LEAGUE_HOME_WIN_RATE[[as.character(season)]]
  if (!is.null(e)) return(e$home_wins / e$games)
  s <- readRDS(file.path(MU_DIR, sprintf("schedule_%d.rds", season)))
  g <- mu_games(s); g <- g[g$game_type == "R" & g$home_score != g$away_score, ]
  mean(g$home_won)
}

# ---- data --------------------------------------------------------------------
dat <- lapply(SEASONS, mu_load_season); names(dat) <- SEASONS
ledger <- jsonlite::fromJSON("web/public/data/forecast_ledger.json")$rows

all_games <- list()
for (s in SEASONS) {
  cur <- dat[[as.character(s)]]
  prior <- if (as.character(s - 1) %in% names(dat)) dat[[as.character(s - 1)]] else NULL
  tgi <- mu_team_game_inputs(cur, prior)
  saveRDS(tgi, file.path(MU_DIR, sprintf("team_game_inputs_%d.rds", s)))
  g <- mu_games(cur$schedule)
  eng <- run_engine(cur)
  g <- merge(g, eng, by = "game_pk", all.x = TRUE)
  h <- tgi[tgi$side == "home", ]; a <- tgi[tgi$side == "away", ]
  h <- h[match(g$game_pk, h$game_pk), ]; a <- a[match(g$game_pk, a$game_pk), ]
  z <- function(x) ifelse(is.na(x), 0, x)
  g$d_starter  <- z(h$starter_runs_above_avg) - z(a$starter_runs_above_avg)
  g$d_bp3      <- (z(h$bp_pitches_3d) - z(a$bp_pitches_3d)) / 100
  g$d_bp1      <- (z(h$bp_pitches_1d) - z(a$bp_pitches_1d)) / 100
  g$d_b2b      <- z(h$bp_arms_back_to_back) - z(a$bp_arms_back_to_back)
  g$d_bpfip    <- z(a$bp_fip) - z(h$bp_fip)
  g$d_lineup   <- (z(h$lineup_woba) - z(a$lineup_woba)) * 10
  g$d_platoon  <- z(h$lineup_platoon_adv) - z(a$lineup_platoon_adv)
  g$starter_known <- !is.na(h$starter_id) & !is.na(a$starter_id)
  g$lineup_known  <- h$lineup_known & a$lineup_known
  # baseline_home_record, computed exactly as the ledger does
  res <- data.frame(home_team = as.character(g$home_team_id), away_team = as.character(g$away_team_id),
                    season = s, game_start = .fl_parse_utc(g$game_start), home_won = g$home_won == 1L)
  tg <- data.frame(game_pk = g$game_pk, home_team = res$home_team, away_team = res$away_team,
                   season = s, cutoff = res$game_start)
  # Only test seasons need the baseline (2023 would need 2022's home rate).
  g$p_record <- if (s %in% TEST_SEASONS) baseline_home_record(tg, res, home_rate_fn = home_rate) else NA_real_
  g$p_ledger <- ledger$home_win_probability[match(as.character(g$game_pk), ledger$game_id)]
  g$p_record_ledger <- ledger$baseline_home_record[match(as.character(g$game_pk), ledger$game_id)]
  all_games[[as.character(s)]] <- g
}
G <- do.call(rbind, lapply(all_games, function(g) g[, c("game_pk", "season", "game_type", "game_start", "home_won",
  "p_engine", "p_ledger", "p_record", "p_record_ledger", "d_starter", "d_bp3", "d_bp1", "d_b2b", "d_bpfip",
  "d_lineup", "d_platoon", "starter_known", "lineup_known")]))
rownames(G) <- NULL

# Production forecast: the published ledger where it exists (2026), else the
# production engine rerun on the same inputs (no prior-season pitcher seed).
G$p_prod <- ifelse(!is.na(G$p_ledger), G$p_ledger, G$p_engine)
G$p_record_calc <- G$p_record
G$p_record <- ifelse(!is.na(G$p_record_ledger), G$p_record_ledger, G$p_record)
# Candidate input: the engine rerun's log-odds (same construction every season).
# Postseason has no walk-forward Elo; use the published current-Elo forecast.
G$x_elo <- qlogis(pmin(pmax(ifelse(is.na(G$p_engine), G$p_prod, G$p_engine), 0.001), 0.999))
REG <- G$game_type == "R"

# ---- metrics -------------------------------------------------------------------
brier <- function(p, y) mean((p - y)^2)
lloss <- function(p, y) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); -mean(y * log(p) + (1 - y) * log(1 - p)) }
calib <- function(p, y) {
  x <- qlogis(pmin(pmax(p, 1e-4), 1 - 1e-4))
  if (sd(x) < 1e-9) return(c(intercept = NA, slope = NA))
  cf <- coef(glm(y ~ x, family = binomial)); c(intercept = unname(cf[1]), slope = unname(cf[2]))
}
ece <- function(p, y, bins = 10) {
  if (length(unique(p)) < bins) return(abs(mean(p) - mean(y)))
  b <- cut(p, unique(quantile(p, seq(0, 1, length.out = bins + 1))), include.lowest = TRUE)
  sum(tapply(seq_along(p), b, function(i) length(i) * abs(mean(p[i]) - mean(y[i]))), na.rm = TRUE) / length(p)
}
paired <- function(p1, p0, y) {           # Brier(p1) - Brier(p0), with its SE
  d <- (p1 - y)^2 - (p0 - y)^2; c(diff = mean(d), se = sd(d) / sqrt(length(d)))
}
summ <- function(p, y, rec) {
  cb <- calib(p, y)
  list(n = length(y), brier = brier(p, y), log_loss = lloss(p, y), accuracy = mean((p > 0.5) == (y == 1)),
       bss_coin = 1 - brier(p, y) / brier(rep(0.5, length(y)), y),
       bss_record = 1 - brier(p, y) / brier(rec, y),
       calib_intercept = cb[["intercept"]], calib_slope = cb[["slope"]], ece = ece(p, y), mean_p = mean(p))
}

STEPS <- list(
  S0 = c("x_elo"),
  S1 = c("x_elo", "d_starter"),
  S2 = c("x_elo", "d_starter", "d_bp3", "d_b2b"),
  S2b = c("x_elo", "d_starter", "d_bp3", "d_b2b", "d_bpfip"),
  S3 = c("x_elo", "d_starter", "d_bp3", "d_b2b", "d_lineup", "d_platoon"),
  S4 = c("x_elo", "d_starter", "d_bp3", "d_b2b", "d_bpfip", "d_lineup", "d_platoon")
)
STEP_LABEL <- c(S0 = "Production Elo, recalibrated", S1 = "+ starting pitcher quality",
                S2 = "+ bullpen rest / workload", S2b = "+ bullpen quality (extra, not in brief)",
                S3 = "+ lineup quality and platoon",
                S4 = "All inputs (S3 + bullpen quality)")

preds <- list(); fits <- list()
for (ts in TEST_SEASONS) {
  tr <- REG & G$season < ts; te <- REG & G$season == ts
  for (st in names(STEPS)) {
    f <- glm(reformulate(STEPS[[st]], "home_won"), family = binomial, data = G[tr, ])
    preds[[st]][[as.character(ts)]] <- predict(f, G[te, ], type = "response")
    fits[[st]][[as.character(ts)]] <- list(coef = as.list(coef(f)), se = as.list(sqrt(diag(vcov(f)))), n_train = sum(tr))
  }
}
# Postseason 2026: models trained on all regular seasons 2023-2025.
post <- G$season == 2026 & G$game_type != "R"
post_preds <- lapply(STEPS, function(v) predict(glm(reformulate(v, "home_won"), family = binomial,
                                                    data = G[REG & G$season < 2026, ]), G[post, ], type = "response"))

results <- list(); deltas <- list()
for (ts in c(as.character(TEST_SEASONS), "pooled")) {
  te <- if (ts == "pooled") REG & G$season %in% TEST_SEASONS else REG & G$season == as.integer(ts)
  y <- G$home_won[te]; rec <- G$p_record[te]
  r <- list(coin_flip = summ(rep(0.5, sum(te)), y, rec), home_record = summ(rec, y, rec),
            production = summ(G$p_prod[te], y, rec))
  d <- list()
  prev <- G$p_prod[te]
  for (st in names(STEPS)) {
    p <- if (ts == "pooled") unlist(lapply(as.character(TEST_SEASONS), function(s) preds[[st]][[s]]), use.names = FALSE) else preds[[st]][[ts]]
    r[[st]] <- summ(p, y, rec)
    d[[st]] <- list(vs_production = as.list(paired(p, G$p_prod[te], y)),
                    vs_home_record = as.list(paired(p, rec, y)))
  }
  d$S1$vs_previous <- as.list(paired(if (ts == "pooled") unlist(preds$S1[as.character(TEST_SEASONS)]) else preds$S1[[ts]],
                                     if (ts == "pooled") unlist(preds$S0[as.character(TEST_SEASONS)]) else preds$S0[[ts]], y))
  for (pair in list(c("S2", "S1"), c("S2b", "S2"), c("S3", "S2"), c("S4", "S3"))) {
    a <- if (ts == "pooled") unlist(preds[[pair[1]]][as.character(TEST_SEASONS)]) else preds[[pair[1]]][[ts]]
    b <- if (ts == "pooled") unlist(preds[[pair[2]]][as.character(TEST_SEASONS)]) else preds[[pair[2]]][[ts]]
    d[[pair[1]]]$vs_previous <- as.list(paired(a, b, y))
  }
  d$production_vs_home_record <- as.list(paired(G$p_prod[te], rec, y))
  results[[ts]] <- r; deltas[[ts]] <- d
}
yp <- G$home_won[post]; recp <- G$p_record[post]
post_res <- c(list(coin_flip = summ(rep(0.5, sum(post)), yp, recp), home_record = summ(recp, yp, recp),
                   production = summ(G$p_prod[post], yp, recp)),
              lapply(post_preds, function(p) summ(p, yp, recp)))

# Calibration table, 2026 regular season: production vs S3 (deciles of each).
cal_tab <- function(p, y) {
  b <- cut(p, quantile(p, seq(0, 1, 0.1)), include.lowest = TRUE)
  data.frame(bin = levels(b), n = as.vector(table(b)), mean_forecast = round(tapply(p, b, mean), 3),
             home_win_rate = round(tapply(y, b, mean), 3), row.names = NULL)
}
te26 <- REG & G$season == 2026
calibration_2026 <- list(production = cal_tab(G$p_prod[te26], G$home_won[te26]),
                         S3 = cal_tab(preds$S3[["2026"]], G$home_won[te26]),
                         S4 = cal_tab(preds$S4[["2026"]], G$home_won[te26]))

# Data coverage
cov <- lapply(split(G, G$season), function(g) {
  r <- g$game_type == "R"
  list(regular_season_games = sum(r), postseason_games = sum(!r),
       starter_known = mean(g$starter_known[r]), lineup_known = mean(g$lineup_known[r]),
       engine_rerun_vs_ledger_mean_abs = if (any(!is.na(g$p_ledger[r]))) mean(abs(g$p_engine[r] - g$p_ledger[r]), na.rm = TRUE) else NULL,
       engine_rerun_brier = brier(g$p_engine[r], g$home_won[r]),
       baseline_record_max_abs_diff_vs_ledger = if (any(!is.na(g$p_record_ledger))) {
         max(abs(g$p_record_calc - g$p_record_ledger), na.rm = TRUE)
       } else NULL)
})

out <- list(generated_by = "tools/model_upgrade/evaluate_model_upgrade.R", seasons = SEASONS,
            test_seasons = TEST_SEASONS, step_labels = as.list(STEP_LABEL), steps = STEPS,
            results = results, paired_brier_differences = deltas, postseason_2026 = post_res,
            calibration_2026 = calibration_2026, coverage = cov, fits = fits,
            constants = list(starter_reg_ip = MU_STARTER_REG_IP, prior_weight = MU_PRIOR_WEIGHT,
                             relief_reg_ip = MU_RELIEF_REG_IP, batter_reg_pa = MU_BATTER_REG_PA))
dir.create("docs/research", showWarnings = FALSE, recursive = TRUE)
writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 6, pretty = TRUE, null = "null", na = "null"),
           "docs/research/model_upgrade_sb8_results.json")

# ---- console summary -------------------------------------------------------------
for (ts in names(results)) {
  cat(sprintf("\n== test %s ==\n", ts))
  for (m in names(results[[ts]])) {
    r <- results[[ts]][[m]]
    cat(sprintf("%-12s n=%4d brier=%.4f ll=%.4f acc=%.4f bss_coin=%+.4f bss_rec=%+.4f cal_int=%+.3f cal_slope=%.3f ece=%.4f\n",
                m, r$n, r$brier, r$log_loss, r$accuracy, r$bss_coin, r$bss_record,
                r$calib_intercept %||% NA, r$calib_slope %||% NA, r$ece))
  }
  for (st in names(deltas[[ts]])) {
    dd <- deltas[[ts]][[st]]
    if (!is.null(dd$vs_production)) cat(sprintf("  %-4s vs prod %+.5f (SE %.5f)  vs record %+.5f (SE %.5f)  vs prev %s\n", st,
      dd$vs_production$diff, dd$vs_production$se, dd$vs_home_record$diff, dd$vs_home_record$se,
      if (is.null(dd$vs_previous)) "-" else sprintf("%+.5f (SE %.5f)", dd$vs_previous$diff, dd$vs_previous$se)))
  }
}
cat("\n== 2026 postseason ==\n")
for (m in names(post_res)) cat(sprintf("%-12s n=%d brier=%.4f acc=%.3f\n", m, post_res[[m]]$n, post_res[[m]]$brier, post_res[[m]]$accuracy))
str(cov)
cat("
== coefficients, 2026 fold (trained 2023-2025) ==
")
for (st in names(STEPS)) { f <- fits[[st]][["2026"]]; cat(st, ": ", paste(sprintf("%s=%.4f (%.4f)", names(f$coef), unlist(f$coef), unlist(f$se)), collapse = "  "), "
", sep = "") }
