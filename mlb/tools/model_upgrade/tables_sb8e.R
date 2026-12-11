# tools/model_upgrade/tables_sb8e.R -- SB-8e (MLB-Analytics#229)
# Renders the markdown tables in docs/research/model_upgrade_sb8e.md from
# docs/research/model_upgrade_sb8e_results.json. Research only.
# Usage: Rscript --vanilla tools/model_upgrade/tables_sb8e.R > cache/model_upgrade/sb8e_tables.md
j <- jsonlite::fromJSON("docs/research/model_upgrade_sb8e_results.json", simplifyVector = FALSE)
S <- j$scopes
MOD <- c(production = "Production", test_A = "Test A", baseline_step2 = "Baseline (Test A + step 2)",
         t1_decay_k = "1 decaying K", t1v_decay_k_regressed = "1v decaying K, scaled by regression",
         t2a_park_pooled = "2a park, pooled", t2b_park_halflife = "2b park, half-life",
         t2c_park_breaks = "2c park, half-life + breaks", t2d_park_inseason = "2d 2c + in-season",
         combo_t1_t2 = "Combination 1 + 2", t1_forced_on = "(1 forced on)", t2c_forced_on = "(2c forced on)")
CANDS <- names(MOD)[-(1:3)]
SEAS <- as.character(j$test_seasons)
f4 <- function(x) sprintf("%+.1f", 1e4 * x)
ci <- function(d) if (is.null(d)) "" else sprintf("%s [%s, %s]", f4(d$diff), f4(d$lo95), f4(d$hi95))
neg <- function(d) ci(list(diff = -d$diff, lo95 = -d$hi95, hi95 = -d$lo95))
row <- function(...) cat("|", paste(c(...), collapse = " | "), "|\n")
hdr <- function(h) { row(h); row(rep("---", length(h))) }
num <- function(x) if (is.null(x)) "-" else if (is.character(x)) x else format(x)

brier_table <- function(split) {
  x <- S[[paste0("pooled/", split)]]
  cat(sprintf("\n**Pooled %s** (n = %d games; differences x1e-4 Brier, 95%% paired bootstrap interval)\n\n", split, x$metrics$test_A$n))
  hdr(c("Model", "Brier", "Log loss", "vs baseline", "vs Test A", "vs production"))
  for (m in names(MOD)) {
    me <- x$metrics[[m]]; d <- x$deltas
    vb <- if (m %in% CANDS) ci(d[[paste0(m, "|vs_baseline")]]) else if (m == "baseline_step2") "-"
          else if (m == "test_A") neg(d[["baseline_step2|vs_test_A"]]) else neg(d[["baseline_step2|vs_production"]])
    va <- if (m == "test_A") "-" else if (m == "production") neg(d[["test_A|vs_production"]]) else ci(d[[paste0(m, "|vs_test_A")]])
    vp <- if (m == "production") "-" else ci(d[[paste0(m, "|vs_production")]])
    row(MOD[[m]], sprintf("%.5f", me$brier), sprintf("%.5f", me$log_loss), vb, va, vp)
  }
}

season_table <- function(models, split = "regular") {
  cat(sprintf("\n**Per season, %s, difference vs baseline** (x1e-4 Brier, 95%% interval)\n\n", split))
  hdr(c("Season", unname(sapply(models, function(m) MOD[[m]]))))
  for (s in c(SEAS, "pooled")) {
    x <- S[[paste0(s, "/", split)]]
    row(s, sapply(models, function(m) ci(x$deltas[[paste0(m, "|vs_baseline")]])))
  }
}

cal_table <- function(split) {
  x <- S[[paste0("pooled/", split)]]; a <- x$metrics$baseline_step2
  cat(sprintf("\n**Calibration, pooled %s** (intercept and slope from logit(y) ~ logit(p); 95%% bootstrap intervals; REL and RES x1e-4)\n\n", split))
  hdr(c("Model", "Intercept", "Slope", "REL", "RES", "ECE", "REL vs baseline", "RES vs baseline"))
  for (m in names(MOD)) {
    me <- x$metrics[[m]]
    icI <- if (is.null(me$calib_intercept_ci)) "" else sprintf(" [%+.3f, %+.3f]", me$calib_intercept_ci[[1]], me$calib_intercept_ci[[2]])
    slI <- if (is.null(me$calib_slope_ci)) "" else sprintf(" [%.2f, %.2f]", me$calib_slope_ci[[1]], me$calib_slope_ci[[2]])
    row(MOD[[m]], sprintf("%+.3f%s", me$calib_intercept, icI), sprintf("%.2f%s", me$calib_slope, slI),
        sprintf("%.1f", 1e4 * me$reliability), sprintf("%.1f", 1e4 * me$resolution), sprintf("%.4f", me$ece),
        sprintf("%+.1f", 1e4 * (me$reliability - a$reliability)), sprintf("%+.1f", 1e4 * (me$resolution - a$resolution)))
  }
}

season_cal_table <- function() {
  cat("\n**Calibration per season, regular season** (intercept / slope)\n\n")
  P <- j$per_season_calibration; ms <- setdiff(names(P), "production")
  hdr(c("Season", unname(sapply(ms, function(m) MOD[[m]]))))
  for (i in seq_along(SEAS))
    row(SEAS[i], sapply(ms, function(m) { e <- P[[m]][[i]]; sprintf("%+.3f / %.2f", e$intercept, e$slope) }))
}

ship_table <- function() {
  cat("\n**Ship rule** (pooled regular-season 95% interval entirely below 0 AND no test season worse by more than 1e-4)\n\n")
  hdr(c("Candidate", "Pooled vs baseline", "Worst season", "Seasons worse by > 1e-4", "Passes vs baseline",
        "Pooled vs Test A", "Passes vs Test A", "Pooled vs production", "Passes vs production"))
  R <- j$ship_rule
  for (m in c("baseline_step2", CANDS)) {
    b <- R[[m]]$vs_baseline; a <- R[[m]]$vs_test_A; p <- R[[m]]$vs_production
    yn <- function(z) if (is.null(z)) "-" else if (isTRUE(z$passes)) "yes" else "no"
    bad <- function(z) if (is.null(z) || !length(z$seasons_worse_than_tolerance)) "none" else paste(unlist(z$seasons_worse_than_tolerance), collapse = ", ")
    row(MOD[[m]], if (is.null(b)) "-" else ci(b$pooled), if (is.null(b)) "-" else sprintf("%s %s", b$worst_season, f4(b$worst_season_diff)),
        if (is.null(b)) "-" else bad(b), yn(b), ci(a$pooled), yn(a), ci(p$pooled), yn(p))
  }
}

fit_table <- function() {
  f <- j$fitted
  cat("\n**Test 1 fitted per fold** (K_base, a, tau; training Brier gain vs the fold baseline x1e-4)\n\n")
  hdr(c("Fold", "1: K_base", "1: a", "1: tau", "1: gain", "1v: K_base", "1v: a", "1v: tau", "1v: gain"))
  for (s in SEAS) { x <- f$t1[[s]]; v <- f$t1v[[s]]
    row(s, num(x$kbase), num(x$a), if (x$a == 0) "-" else num(x$tau), sprintf("%+.2f", x$train_gain_1e4),
        num(v$kbase), num(v$a), if (v$a == 0) "-" else num(v$tau), sprintf("%+.2f", v$train_gain_1e4)) }
  pk <- function(x) if (is.null(x$park$hl)) "off" else sprintf("n0 %s, half-life %s, discount %s", num(x$park$n0),
                                                               if (identical(x$park$hl, "Inf") || x$park$hl > 1e6) "none" else num(x$park$hl), num(x$park$disc))
  cat("\n**Test 2 fitted per fold** (training Brier gain vs the fold baseline x1e-4)\n\n")
  hdr(c("Fold", "2a", "gain", "2b", "gain", "2c", "gain", "2d in-season n0", "gain"))
  for (s in SEAS) { a <- f$t2a[[s]]; b <- f$t2b[[s]]; cc <- f$t2c[[s]]; d <- f$t2d[[s]]
    row(s, pk(a), sprintf("%+.2f", a$train_gain_1e4), pk(b), sprintf("%+.2f", b$train_gain_1e4), pk(cc), sprintf("%+.2f", cc$train_gain_1e4),
        if (is.null(d$park_inseason_n0) || is.character(d$park_inseason_n0) || d$park_inseason_n0 > 1e6) "off" else num(d$park_inseason_n0), sprintf("%+.2f", d$train_gain_1e4)) }
  cat("\n**Best setting with the change switched on, per fold** (supplementary rows; training gain x1e-4, negative = worse than off)\n\n")
  hdr(c("Fold", "1: K_base", "1: a", "1: tau", "1: gain", "2c park", "2c: gain"))
  for (s in SEAS) { x <- f$t1_forced_on[[s]]; y <- f$t2c_forced_on[[s]]
    row(s, num(x$kbase), num(x$a), num(x$tau), sprintf("%+.2f", x$train_gain_1e4), pk(y), sprintf("%+.2f", y$train_gain_1e4)) }
  cat("\n**2a training gain by shrinkage n0** (x1e-4 Brier vs off; no decay, no breaks)\n\n")
  nn <- names(f$t2a_n0_curve_train_gain_1e4[[1]])
  hdr(c("Fold", paste("n0", nn)))
  for (s in SEAS) row(s, sprintf("%+.2f", unlist(f$t2a_n0_curve_train_gain_1e4[[s]])))
  cat("\n**Combination per fold**\n\n")
  hdr(c("Fold", "Test 1 from", "K_base", "a", "tau", "Park", "In-season n0", "gain"))
  for (s in SEAS) { x <- f$combo[[s]]
    row(s, x$test1_from, num(x$kbase), num(x$a), if (x$a == 0) "-" else num(x$tau), pk(x),
        if (is.null(x$park_inseason_n0) || is.character(x$park_inseason_n0) || x$park_inseason_n0 > 1e6) "off" else num(x$park_inseason_n0), sprintf("%+.2f", x$train_gain_1e4)) }
}

park_tables <- function() {
  P <- j$parks
  st <- P$report_settings
  cat(sprintf("\n**Park deviations used for %s** (settings: n0 %s, half-life %s, discount %s; Elo points, 95%% interval; raw = unshrunk; Holm-adjusted p for raw != 0)\n\n",
              P$report_fold, num(st$n0), num(st$hl), num(st$disc)))
  hdr(c("Key", "Park", "Games", "Shrunk dev", "95% interval", "Raw", "Raw 95% interval", "p (raw)", "Holm p"))
  L <- P$latest
  if (!is.null(L$key)) L <- lapply(seq_along(L$key), function(i) lapply(L, `[[`, i))
  for (r in L) row(r$key, r$name, sprintf("%.0f", r$games), sprintf("%+.1f", r$dev),
                   sprintf("[%+.1f, %+.1f]", r$lo95, r$hi95), sprintf("%+.1f", r$raw),
                   sprintf("[%+.1f, %+.1f]", r$raw_lo95, r$raw_hi95), sprintf("%.4f", r$p_raw), sprintf("%.3f", r$p_holm))
  cat("\n**Do parks differ beyond noise?** (DerSimonian-Laird across parks with >= 243 games before each fold)\n\n")
  hdr(c("Fold", "Parks", "Q", "df", "p", "Between-park SD (Elo)", "Median park SE (Elo)"))
  for (s in names(P$heterogeneity)) { h <- P$heterogeneity[[s]]
    row(s, h$parks, sprintf("%.1f", h$Q), h$df, sprintf("%.3f", h$p_value), sprintf("%.1f", h$tau_elo), sprintf("%.1f", h$median_raw_se)) }
  sh <- P$split_half
  cat(sprintf("\nSplit half (odd vs even seasons, %d parks): r = %.2f [%.2f, %.2f], p = %.3f; share of the variation that is signal: odd %.2f, even %.2f; SD of raw %.1f vs RMS SE %.1f Elo.\n",
              sh$parks, sh$cor, sh$cor_ci[[1]], sh$cor_ci[[2]], sh$p_value, sh$reliability_odd, sh$reliability_even, sh$sd_raw_odd, sh$rms_se_odd))
  if (length(P$fold_stability)) {
    cat("\n**Fold-to-fold stability of the 2c deviations**\n\n")
    hdr(c("Folds", "Parks", "Correlation", "Mean abs change (Elo)"))
    for (k in names(P$fold_stability)) { x <- P$fold_stability[[k]]
      row(k, x$parks, sprintf("%.2f", x$cor), sprintf("%.1f", x$mean_abs_change)) }
  }
}

key_tables <- function() {
  K <- j$park_keys
  cat("\n**Park keys** (Retrosheet site; API venues mapped by joining 2022-2025 games on date, home and away team)\n\n")
  hdr(c("Key", "Park", "Seasons", "Regular-season games", "API venue id(s)"))
  for (x in K$keys) row(x$key, x$name, sprintf("%d-%d", x$first, x$last), x$regular_games, if (nzchar(x$api_venue_ids)) x$api_venue_ids else "-")
  cat("\n**Park-change list** (breaks; each with a public source)\n\n")
  hdr(c("Key", "From season", "Change", "Source"))
  for (x in K$changes) row(x$site, x$season, x$change, x$source)
}

test3_table <- function() {
  t3 <- j$test3
  if (is.null(t3)) { cat("\nTest 3 was not run: the park differences did not pass the noise checks.\n"); return(invisible()) }
  cat(sprintf("\n**Test 3 diagnostic** (%d parks; weighted least squares of the raw park home edge)\n\n", t3$parks))
  hdr(c("Model", "Coefficients (p)", "R^2"))
  for (m in t3$models) row(m$formula, paste(sprintf("%s %.2f (p %.3f)", names(m$coef), unlist(m$coef), unlist(m$p)), collapse = "; "), sprintf("%.2f", m$r2))
}

key_tables()
for (sp in c("regular", "mar_may", "jun_on", "postseason")) brier_table(sp)
season_table(CANDS[1:3]); season_table(CANDS[4:7]); season_table(CANDS[8:9])
for (sp in c("regular", "mar_may", "jun_on", "postseason")) cal_table(sp)
season_cal_table()
ship_table()
fit_table()
park_tables()
test3_table()
