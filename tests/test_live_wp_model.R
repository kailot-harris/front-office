# ==============================================================================
# tests/test_live_wp_model.R - live win-probability model (NFL_analytics#281).
# Offline: base R + jsonlite. Checks that need the run's caches print [SKIP] when absent (CI).
#   1. canonical features (contract section 2) on hand-checked states
#   2. EP table bilinear interpolation and clamping (section 3)
#   3. folds: no 2026 play in any fold; every ridge refit uses seasons < s only
#   4. web/public/data/live_wp_model.json matches contract section 4
#   5. an independent evaluator (written here, sharing no code with tools/live_wp_model/)
#      reproduces parity_sample within 1e-9 for both variants
#   6. score-and-clock baseline mirrors liveWp.ts on hand-checked states
#   7. no banned terms in the new files
# Run: Rscript tests/test_live_wp_model.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
skip <- function(label, why) cat(sprintf("[SKIP] %s -- %s\n", label, why))
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source(file.path("tools", "live_wp_model", "features.R"))
source(file.path("tools", "live_wp_model", "gate.R"))
lw_logloss_vec <- function(p, y, clip = LIVE_WP_PROB_CLIP) { p <- pmin(pmax(p, clip), 1 - clip); -(y * log(p) + (1 - y) * log(1 - p)) }

# ---- 1. features ---------------------------------------------------------------------------
# A table whose EP is bilinear in (ydstogo, yardline): value = down + 0.1 * ydstogo - 0.05 * yardline.
mk_tab <- function(yd, yl) {
  v <- array(0, dim = c(4L, length(yd), length(yl)))
  for (d in 1:4) for (i in seq_along(yd)) v[d, i, ] <- d + 0.1 * yd[i] - 0.05 * yl
  list(ydstogo_breaks = yd, yardline_breaks = yl, values = v)
}
tab <- mk_tab(c(1, 5, 10, 20), c(1, 10, 50, 99))
st <- data.frame(lead = c(0, 3, -7, 4), period = c(1L, 4L, 5L, 2L), clockSec = c(900, 30, 300, 450),
                 pregameMargin = c(2.5, -3, 1, 0), poss = c("home", "away", "home", "away"),
                 down = c(1, 4, 3, 2), ydsToGo = c(10, 2, 7, 5), yardline100 = c(75, 1, 33, 50),
                 homeTimeouts = c(3, 0, 2, 1), awayTimeouts = c(3, 2, 1, 3), stringsAsFactors = FALSE)
X <- lw_features(st, tab, frac_eps = 0.005)
ok("WP-01 sec_left: Q1 15:00 = 3600, Q4 0:30 = 30, OT 5:00 = 300, Q2 7:30 = 2250",
   isTRUE(all.equal(X$sec_left, c(3600, 30, 300, 2250))))
ok("WP-02 frac_left = sec_left / 3600 and is_ot only for period >= 5",
   isTRUE(all.equal(X$frac_left, c(1, 30 / 3600, 300 / 3600, 2250 / 3600))) && identical(X$is_ot, c(0, 0, 1, 0)))
ok("WP-03 lead_scaled = lead / sqrt(frac_left + frac_eps)",
   isTRUE(all.equal(X$lead_scaled, c(0, 3 / sqrt(30 / 3600 + 0.005), -7 / sqrt(300 / 3600 + 0.005), 4 / sqrt(2250 / 3600 + 0.005)))))
ok("WP-04 pregame_margin and pregame_x_frac",
   isTRUE(all.equal(X$pregame_margin, st$pregameMargin)) && isTRUE(all.equal(X$pregame_x_frac, st$pregameMargin * X$frac_left)))
ok("WP-05 poss_home = +1 / -1 and ep_home = poss_home * ep_off",
   identical(X$poss_home, c(1, -1, 1, -1)) && isTRUE(all.equal(X$ep_home, X$poss_home * X$ep_off)))
ok("WP-06 ep_off from the table (bilinear-exact values)",
   isTRUE(all.equal(X$ep_off, c(1 + 1 - 3.75, 4 + 0.2 - 0.05, 3 + 0.7 - 1.65, 2 + 0.5 - 2.5))))
ok("WP-07 timeouts and timeouts_diff = home - away",
   identical(X$home_timeouts, st$homeTimeouts) && identical(X$timeouts_diff, c(0, -2, 1, -2)))
ok("WP-08 product features a*b and a*b*c",
   isTRUE(all.equal(lw_feature_value(X, "lead*is_ot"), c(0, 0, -7, 0))) &&
     isTRUE(all.equal(lw_feature_value(X, "ep_home*frac_left*poss_home"), X$ep_off * X$frac_left)))

# ---- 2. EP interpolation -------------------------------------------------------------------
ep <- function(d, y, l) lw_ep_lookup(d, y, l, tab)
ok("WP-09 EP interpolates within a down between breaks", isTRUE(all.equal(ep(2, 7.5, 30), 2 + 0.75 - 1.5)))
ok("WP-10 EP inputs clamp to the break range (ydstogo 40 -> 20, yardline 0 -> 1, 120 -> 99)",
   isTRUE(all.equal(ep(c(1, 3, 3), c(40, 3, 3), c(50, 0, 120)), c(1 + 2 - 2.5, 3 + 0.3 - 0.05, 3 + 0.3 - 4.95))))
ok("WP-11 EP at the grid corners equals the table values",
   isTRUE(all.equal(ep(c(1, 4), c(1, 20), c(1, 99)), c(tab$values[1, 1, 1], tab$values[4, 4, 4]))))

# ---- 3. folds and ridge refits -------------------------------------------------------------
ok("WP-12 config: CV seasons 2018-2025, test season after them, not in them",
   identical(as.integer(LIVE_WP_CV_SEASONS), 2018:2025) && !LIVE_WP_TEST_SEASON %in% LIVE_WP_CV_SEASONS &&
     LIVE_WP_TEST_SEASON > max(LIVE_WP_CV_SEASONS))
# Ridge walk-forward with a recording stand-in for the ridge fit: every fit for target s may
# see only seasons < s.
source(file.path("tools", "ridge_massey_model.R"))   # predict_ridge_margin(); the fit is replaced below
source(file.path("tools", "live_wp_model", "margins.R"))
seen <- list()
fit_ridge_massey <- function(g) { seen[[length(seen) + 1]] <<- sort(unique(g$season)); structure(list(n = nrow(g)), class = "mockridge") }
predict.mockridge <- function(object, newx, s, ...) matrix(rep(0, nrow(newx)), ncol = 1)
build_ridge_features <- function(g) matrix(0, nrow(g), 1)
fallback_margin <- function(g) rep(1, nrow(g))
syn <- data.frame(season = rep(2002:2006, each = 120), game_id = sprintf("g%04d", 1:600))
rw <- lw_ridge_walkforward(syn)
ok("WP-13 ridge walk-forward: first season falls back, each later refit uses seasons < s only",
   identical(rw$audit$method, c("fallback_k_blend", rep("ridge", 4))) &&
     all(vapply(seq_along(seen), function(k) max(seen[[k]]) < rw$audit$target_season[k + 1], logical(1))) &&
     all(rw$audit$max_train_season[-1] < rw$audit$target_season[-1]))
rm(fit_ridge_massey, predict.mockridge, build_ridge_features, fallback_margin)
fa <- file.path(LIVE_WP_CACHE_DIR, "fold_audit.rds")
if (file.exists(fa)) {
  a <- readRDS(fa)
  ok("WP-14 run fold audit: 8 folds, train ends at s-1, no test-season rows anywhere",
     nrow(a) == length(LIVE_WP_CV_SEASONS) && identical(as.integer(a$score_season), as.integer(LIVE_WP_CV_SEASONS)) &&
       all(a$train_last == a$score_season - 1) && all(a$train_first == LIVE_WP_TRAIN_FIRST_SEASON) && all(a$test_season_rows == 0))
} else skip("WP-14 run fold audit", "cache/live_wp/fold_audit.rds absent (no local run)")
ra <- file.path(LIVE_WP_CACHE_DIR, "ridge_audit.rds")
if (file.exists(ra)) {
  a <- readRDS(ra); r <- a[a$method == "ridge", ]
  ok("WP-15 run ridge audit: every ridge refit trains only on seasons before its target",
     nrow(r) > 0 && all(r$max_train_season < r$target_season) && all(LIVE_WP_CV_SEASONS %in% r$target_season))
} else skip("WP-15 run ridge audit", "cache/live_wp/ridge_audit.rds absent (no local run)")

# ---- 4. export shape -----------------------------------------------------------------------
J <- fromJSON(WEB_JSON_LIVE_WP_MODEL, simplifyVector = FALSE)
canon <- c("lead", "sec_left", "frac_left", "is_ot", "lead_scaled", "pregame_margin", "pregame_x_frac", "poss_home",
           "down", "ydstogo", "yardline_100", "ep_off", "ep_home", "home_timeouts", "away_timeouts", "timeouts_diff")
is_canon <- function(f) all(strsplit(f, "*", fixed = TRUE)[[1]] %in% canon)
spec_features <- function(s) {
  switch(s$family,
         logistic = names(s$coef),
         gam = unlist(lapply(s$terms, function(t) if (t$type == "smooth2d") unlist(t$features) else t$feature)),
         unlist(s$features))
}
ok("WP-16 top-level keys exactly as contract section 4",
   setequal(names(J), c("schema_version", "generated_at", "code_commit", "status", "selected_family", "feature_constants",
                        "ep_table", "variants", "gate", "cv", "parity_sample")))
ok("WP-17 schema_version 1, ISO-8601 UTC generated_at, 40-char code_commit",
   identical(J$schema_version, 1L) && grepl("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$", J$generated_at) &&
     grepl("^[0-9a-f]{40}$", J$code_commit))
ok("WP-18 status consistent with gate.passed; selected_family is one of the four",
   J$status %in% c("shipped", "not_shipped") && identical(J$status == "shipped", isTRUE(J$gate$passed)) &&
     J$selected_family %in% c("logistic", "gam", "xgboost", "nnet"))
ok("WP-19 feature_constants.frac_eps equals config", identical(J$feature_constants$frac_eps, LIVE_WP_FRAC_EPS))
et <- J$ep_table
ok("WP-20 ep_table values[4][len(ydstogo_breaks)][len(yardline_breaks)]",
   length(et$values) == 4 && all(vapply(et$values, length, 1L) == length(et$ydstogo_breaks)) &&
     all(unlist(lapply(et$values, function(d) vapply(d, length, 1L))) == length(et$yardline_breaks)) &&
     !is.unsorted(unlist(et$ydstogo_breaks)) && !is.unsorted(unlist(et$yardline_breaks)))
v <- J$variants
ok("WP-21 both variants present, family = selected_family, only canonical features; no_timeouts has no timeout feature",
   setequal(names(v), c("full", "no_timeouts")) && identical(v$full$family, J$selected_family) &&
     identical(v$no_timeouts$family, J$selected_family) &&
     all(vapply(c(spec_features(v$full), spec_features(v$no_timeouts)), is_canon, TRUE)) &&
     !any(grepl("timeouts", spec_features(v$no_timeouts))))
spec_shape_ok <- function(s) switch(s$family,
  logistic = is.numeric(s$intercept) && is.list(s$coef) && length(s$coef) > 0,
  gam = is.numeric(s$intercept) && all(vapply(s$terms, function(t) switch(t$type,
    linear = is.numeric(t$coef),
    smooth1d = length(t$x) == length(t$y) && !is.unsorted(unlist(t$x)),
    smooth2d = length(t$features) == 2 && length(t$z) == length(t$x) && all(vapply(t$z, length, 1L) == length(t$y)),
    FALSE), TRUE)),
  xgboost = is.numeric(s$base_margin) && length(s$trees) > 0 && all(vapply(s$trees, function(t) !is.null(t$nodeid), TRUE)),
  nnet = { h <- length(s$W1); p <- length(s$features)
    h > 0 && all(vapply(s$W1, length, 1L) == p) && length(s$center) == p && length(s$scale) == p &&
      length(s$b1) == h && length(s$W2) == h && is.numeric(s$b2) },
  FALSE)
ok("WP-22 ModelSpec shapes valid for both variants", spec_shape_ok(v$full) && spec_shape_ok(v$no_timeouts))
g <- J$gate
ok("WP-23 gate keys and values (test season, metric, CI ordered, passed = all three checks)",
   setequal(names(g), c("test_season", "n_games", "n_plays", "metric", "new_log_loss", "old_log_loss", "diff_ci95",
                        "new_calibration_error", "old_calibration_error", "passed")) &&
     identical(g$test_season, as.integer(LIVE_WP_TEST_SEASON)) && identical(g$metric, "log_loss") && g$n_plays > g$n_games &&
     length(g$diff_ci95) == 2 && g$diff_ci95[[1]] <= g$diff_ci95[[2]] &&
     identical(isTRUE(g$passed), g$new_log_loss <= g$old_log_loss && g$diff_ci95[[1]] <= 0 &&
                 g$new_calibration_error <= g$old_calibration_error))
cvs <- do.call(rbind, lapply(J$cv, function(r) data.frame(season = r$season, family = r$family, ll = r$log_loss, br = r$brier)))
ok("WP-24 cv: 8 folds x 4 families, no test season, finite metrics",
   nrow(cvs) == 32 && setequal(cvs$season, LIVE_WP_CV_SEASONS) && setequal(cvs$family, c("logistic", "gam", "xgboost", "nnet")) &&
     !any(cvs$season == LIVE_WP_TEST_SEASON) && all(is.finite(cvs$ll) & is.finite(cvs$br)))
m <- aggregate(ll ~ family, cvs, mean)
ok("WP-25 selected_family has the lowest mean cv log loss", identical(m$family[which.min(m$ll)], J$selected_family))
ps <- J$parity_sample
S <- do.call(rbind, lapply(ps, function(r) { s <- r$state; s[vapply(s, is.null, TRUE)] <- NA; as.data.frame(s, stringsAsFactors = FALSE) }))
ok("WP-26 parity_sample: ~200 states with every state field",
   length(ps) >= 150 && setequal(names(S), c("lead", "period", "clockSec", "pregameMargin", "poss", "down", "ydsToGo",
                                             "yardline100", "homeTimeouts", "awayTimeouts")))
ok("WP-27 parity covers Q1-Q4 and OT, both possessions, downs 1-4, red zone, timeouts 0-3 each side",
   all(1:5 %in% S$period) && setequal(S$poss, c("home", "away")) && all(1:4 %in% S$down) && any(S$yardline100 <= 20) &&
     sum(S$down == 4) >= 10 && all(0:3 %in% S$homeTimeouts) && all(0:3 %in% S$awayTimeouts))
unk <- is.na(S$homeTimeouts) | is.na(S$awayTimeouts)
pf <- vapply(ps, function(r) if (is.null(r$p_full)) NA_real_ else r$p_full, 0)
pn <- vapply(ps, function(r) r$p_no_timeouts, 0)
ok("WP-28 p_full null exactly when a timeout count is unknown; all p in (0, 1)",
   identical(is.na(pf), unk) && any(unk) && all(pf[!unk] > 0 & pf[!unk] < 1) && all(pn > 0 & pn < 1))

# ---- 5. independent evaluator --------------------------------------------------------------
# Written from the contract text only; uses none of tools/live_wp_model/.
ind_f32 <- function(x) if (is.na(x)) NA_real_ else readBin(writeBin(x, raw(), size = 4), "numeric", size = 4)
ind_interp1 <- function(x, xs, ys) {
  n <- length(xs); if (x <= xs[1]) return(ys[1]); if (x >= xs[n]) return(ys[n])
  i <- max(which(xs <= x)); if (i == n) i <- n - 1
  t <- (x - xs[i]) / (xs[i + 1] - xs[i]); ys[i] * (1 - t) + ys[i + 1] * t
}
ind_interp2 <- function(x, y, xs, ys, z) {   # z[[i]][[j]] at (xs[i], ys[j])
  cl <- function(v, b) min(max(v, b[1]), b[length(b)])
  x <- cl(x, xs); y <- cl(y, ys)
  i <- min(max(which(xs <= x)), length(xs) - 1); j <- min(max(which(ys <= y)), length(ys) - 1)
  tx <- (x - xs[i]) / (xs[i + 1] - xs[i]); ty <- (y - ys[j]) / (ys[j + 1] - ys[j])
  z[[i]][[j]] * (1 - tx) * (1 - ty) + z[[i + 1]][[j]] * tx * (1 - ty) + z[[i]][[j + 1]] * (1 - tx) * ty + z[[i + 1]][[j + 1]] * tx * ty
}
ind_features <- function(s, J) {
  sl <- if (s$period <= 4) (4 - s$period) * 900 + s$clockSec else s$clockSec
  fl <- sl / 3600
  ph <- if (s$poss == "home") 1 else -1
  e <- J$ep_table
  eo <- ind_interp2(s$ydsToGo, s$yardline100, unlist(e$ydstogo_breaks), unlist(e$yardline_breaks), e$values[[s$down]])
  f <- list(lead = s$lead, sec_left = sl, frac_left = fl, is_ot = if (s$period >= 5) 1 else 0,
            lead_scaled = s$lead / sqrt(fl + J$feature_constants$frac_eps), pregame_margin = s$pregameMargin,
            pregame_x_frac = s$pregameMargin * fl, poss_home = ph, down = s$down, ydstogo = s$ydsToGo,
            yardline_100 = s$yardline100, ep_off = eo, ep_home = ph * eo)
  if (!is.na(s$homeTimeouts) && !is.na(s$awayTimeouts)) {
    f$home_timeouts <- s$homeTimeouts; f$away_timeouts <- s$awayTimeouts; f$timeouts_diff <- s$homeTimeouts - s$awayTimeouts
  }
  f
}
ind_val <- function(f, name) { v <- 1; for (p in strsplit(name, "*", fixed = TRUE)[[1]]) v <- v * f[[p]]; v }
ind_tree <- function(node, f) {
  while (is.null(node$leaf)) {
    x <- ind_f32(ind_val(f, node$split))
    nxt <- if (is.na(x)) node$missing else if (x < ind_f32(node$split_condition)) node$yes else node$no
    node <- node$children[[which(vapply(node$children, function(c) c$nodeid, 0) == nxt)]]
  }
  node$leaf
}
ind_logit <- function(spec, f) {
  if (spec$family == "logistic") return(spec$intercept + sum(vapply(names(spec$coef), function(k) spec$coef[[k]] * ind_val(f, k), 0)))
  if (spec$family == "gam") {
    z <- spec$intercept
    for (t in spec$terms) z <- z + switch(t$type,
      linear = t$coef * ind_val(f, t$feature),
      smooth1d = ind_interp1(ind_val(f, t$feature), unlist(t$x), unlist(t$y)),
      smooth2d = ind_interp2(ind_val(f, t$features[[1]]), ind_val(f, t$features[[2]]), unlist(t$x), unlist(t$y), t$z))
    return(z)
  }
  if (spec$family == "xgboost") return(spec$base_margin + sum(vapply(spec$trees, ind_tree, 0, f = f)))
  if (spec$family == "nnet") {
    x <- (vapply(unlist(spec$features), function(k) ind_val(f, k), 0) - unlist(spec$center)) / unlist(spec$scale)
    h <- vapply(seq_along(spec$W1), function(k) 1 / (1 + exp(-(sum(unlist(spec$W1[[k]]) * x) + spec$b1[[k]]))), 0)
    return(sum(unlist(spec$W2) * h) + spec$b2)
  }
  stop("family")
}
ind_p <- function(spec, f) 1 / (1 + exp(-ind_logit(spec, f)))
dn <- dfull <- numeric(length(ps))
for (k in seq_along(ps)) {
  s <- S[k, ]; f <- ind_features(s, J)
  dn[k] <- abs(ind_p(v$no_timeouts, f) - pn[k])
  dfull[k] <- if (unk[k]) 0 else abs(ind_p(v$full, f) - pf[k])
}
ok("WP-29 independent evaluator reproduces parity p_no_timeouts within 1e-9", max(dn) <= 1e-9, sprintf("max diff %.3g", max(dn)))
ok("WP-30 independent evaluator reproduces parity p_full within 1e-9", max(dfull) <= 1e-9, sprintf("max diff %.3g", max(dfull)))

# ---- 6. score-and-clock baseline -----------------------------------------------------------
ok("WP-31 baseline: kickoff = Phi(m / sigma); 0:00 settles 1 / 0.5 / 0; OT uses the OT clock",
   abs(lw_old_wp(0, 1, 900, 3, 12) - lw_norm_cdf_as(3 / 12)) < 1e-15 &&
     identical(lw_old_wp(c(3, 0, -1), 4, 0, 2, 12), c(1, 0.5, 0)) &&
     abs(lw_old_wp(0, 5, 600, 6, 12) - lw_norm_cdf_as(6 * (600 / 3600) / (12 * sqrt(600 / 3600)))) < 1e-15 &&
     abs(lw_old_wp(0, 5, 900, 6, 12) - lw_old_wp(0, 5, 600, 6, 12)) < 1e-15 &&
     abs(lw_old_wp(7, 2, -5, 0, 12) - lw_old_wp(7, 2, 0, 0, 12)) < 1e-15)
ok("WP-32 baseline Phi is the A-S approximation (within 1.5e-7 of pnorm)",
   max(abs(lw_norm_cdf_as(seq(-4, 4, by = 0.01)) - pnorm(seq(-4, 4, by = 0.01)))) < 1.5e-7)
ok("WP-33 ECE: perfectly calibrated bins give 0; constant 0.5 on all-ones gives 0.5",
   abs(lw_ece(rep(c(0.2, 0.8), each = 10), c(rep(c(1, 0, 0, 0, 0), 2), rep(c(1, 1, 1, 1, 0), 2)), bins = 2)) < 1e-12 &&
     abs(lw_ece(rep(0.5, 20), rep(1, 20)) - 0.5) < 1e-12)

# ---- 7. banned terms -----------------------------------------------------------------------
# docs/live_wp_model_contract.md is excluded: it is the #281 contract copied verbatim, whose EP
# note names the excluded field class once in a disclaimer ("... not a ... field").
files <- c(list.files(file.path("tools", "live_wp_model"), full.names = TRUE), WEB_JSON_LIVE_WP_MODEL,
           file.path("docs", "live_wp_model_bakeoff.md"))
files <- files[file.exists(files)]
pat <- "\\b(wager\\w*|stakes?|moneyline|parlay|sportsbook|bookmaker|vig|vigorish|spreads?|over/under|bets?|betting|gambling|vegas_wp|spread_line|total_line|american_odds|decimal_odds|implied_probability)\\b"
hits <- unlist(lapply(files, function(p) { x <- readLines(p, warn = FALSE); i <- grep(pat, x, ignore.case = TRUE, perl = TRUE); if (length(i)) paste0(p, ":", i) }))
ok("WP-34 no banned terms or market fields in the live WP files", length(hits) == 0, paste(head(hits, 5), collapse = "; "))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
