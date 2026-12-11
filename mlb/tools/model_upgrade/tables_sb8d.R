# tools/model_upgrade/tables_sb8d.R -- SB-8d (MLB-Analytics#228)
# Renders the markdown tables in docs/research/model_upgrade_sb8d.md from
# docs/research/model_upgrade_sb8d_results.json. Research only.
# Usage: Rscript --vanilla tools/model_upgrade/tables_sb8d.R > cache/model_upgrade/sb8d_tables.md
j <- jsonlite::fromJSON("docs/research/model_upgrade_sb8d_results.json", simplifyVector = FALSE)
S <- j$scopes
MOD <- c(production = "Production", test_A = "Test A (baseline)", t1a_hfa20 = "1a home adv. 20",
         t1b_hfa_prior = "1b home adv. from earlier seasons", t1bu_hfa_prior_inseason = "1b + in-season update",
         t2a_seed_shrunk = "2a shrunk seed", t2b_seed_decay = "2b decaying seed", t2ab_seed_shrunk_decay = "2a+2b",
         t3_cal_best = "3 calibration on 2b", sb8c_step2_settings = "SB-8c step 2", t3_cal_step2 = "3 calibration on step 2",
         sb8c_stack = "SB-8c stack", t3_cal_stack = "3 calibration on stack")
SEAS <- as.character(j$test_seasons)
f4 <- function(x) sprintf("%+.1f", 1e4 * x)
ci <- function(d) if (is.null(d)) "" else sprintf("%s [%s, %s]", f4(d$diff), f4(d$lo95), f4(d$hi95))
ci_raw <- function(d) d
neg <- function(d) ci(list(diff = -d$diff, lo95 = -d$hi95, hi95 = -d$lo95))
row <- function(...) cat("|", paste(c(...), collapse = " | "), "|\n")
hdr <- function(h) { row(h); row(rep("---", length(h))) }

brier_table <- function(split) {
  x <- S[[paste0("pooled/", split)]]
  cat(sprintf("\n**Pooled %s** (n = %d games; differences x1e-4 Brier, 95%% paired bootstrap interval)\n\n", split, x$metrics$test_A$n))
  hdr(c("Model", "Brier", "Log loss", "vs Test A", "vs production"))
  for (m in names(MOD)) {
    me <- x$metrics[[m]]
    row(MOD[[m]], sprintf("%.5f", me$brier), sprintf("%.5f", me$log_loss),
        if (m == "test_A") "-" else if (m == "production") neg(ci_raw(x$deltas[["test_A|vs_production"]])) else ci(x$deltas[[paste0(m, "|vs_test_A")]]),
        if (m == "production") "-" else ci(x$deltas[[paste0(m, "|vs_production")]]))
  }
  cal <- c("t3_cal_best|vs_uncalibrated", "t3_cal_step2|vs_sb8c_step2_settings", "t3_cal_stack|vs_sb8c_stack")
  cat("\nCalibration step vs the same model without it:", paste(sprintf("%s %s", c("2b", "step 2", "stack"),
      sapply(cal, function(k) ci(x$deltas[[k]]))), collapse = "; "), "\n")
}

season_table <- function(models, split = "regular") {
  cat(sprintf("\n**Per season, %s, difference vs Test A** (x1e-4 Brier, 95%% interval)\n\n", split))
  hdr(c("Season", unname(sapply(models, function(m) MOD[[m]]))))
  for (s in c(SEAS, "pooled")) {
    x <- S[[paste0(s, "/", split)]]
    row(s, sapply(models, function(m) ci(x$deltas[[paste0(m, "|vs_test_A")]])))
  }
}

cal_table <- function(split) {
  x <- S[[paste0("pooled/", split)]]; a <- x$metrics$test_A
  cat(sprintf("\n**Calibration, pooled %s** (intercept and slope from logit(y) ~ logit(p); 95%% bootstrap intervals; REL and RES x1e-4)\n\n", split))
  hdr(c("Model", "Intercept", "Slope", "REL", "RES", "ECE", "REL vs A", "RES vs A"))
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
  P <- j$per_season_calibration; ms <- names(P)
  hdr(c("Season", unname(sapply(ms, function(m) MOD[[m]]))))
  for (i in seq_along(SEAS))
    row(SEAS[i], sapply(ms, function(m) { e <- P[[m]][[i]]; sprintf("%+.3f / %.2f", e$intercept, e$slope) }))
}

ship_table <- function(R, title) {
  cat(sprintf("\n**%s**\n\n", title))
  hdr(c("Candidate", "Pooled vs Test A (x1e-4)", "Worst season vs Test A", "Seasons worse by > 1e-4", "Passes", "Pooled vs production", "Passes vs production"))
  for (m in names(R)) {
    a <- R[[m]]$vs_test_A; p <- R[[m]]$vs_production
    lab <- if (m %in% names(MOD)) MOD[[m]] else m
    wa <- function(z) if (is.null(z)) "-" else sprintf("%s %s", z$worst_season, f4(z$worst_season_diff))
    bad <- function(z) if (is.null(z) || !length(z$seasons_worse_than_tolerance)) "none" else paste(unlist(z$seasons_worse_than_tolerance), collapse = ", ")
    row(lab, if (is.null(a)) "-" else ci(a$pooled), wa(a), bad(a), if (is.null(a)) "-" else if (isTRUE(a$passes)) "yes" else "no",
        if (is.null(p)) "-" else ci(p$pooled), if (is.null(p)) "-" else if (isTRUE(p$passes)) "yes" else "no")
  }
}

home_table <- function() {
  f <- j$fitted
  cat("\n**Home advantage, fitted values** (Elo points; production uses 14.9)\n\n")
  hdr(c("Season", "Realised home edge (Test A chain)", "1b walk-forward value used", "1b lambda", "1b + update: n0"))
  for (s in names(f$hfa_season_estimates)) {
    b <- f$t1b[[s]]; u <- f$t1bu[[s]]
    row(s, sprintf("%.1f", f$hfa_season_estimates[[s]]), if (is.null(b)) "" else sprintf("%.1f", b$hfa),
        if (is.null(b)) "" else b$lambda, if (is.null(u)) "" else if (is.null(u$n0)) "off (Inf)" else u$n0)
  }
}

seed_table <- function() {
  f <- j$fitted
  cat("\n**Seed regression coefficients** (opening deviation ~ carry-over deviation + offence runs + pitching runs, fitted on earlier seasons)\n\n")
  hdr(c("Season", "Intercept", "carry_dev", "off_runs", "pit_runs"))
  for (s in names(f$seed_coefficients)) { k <- f$seed_coefficients[[s]]
    row(s, sprintf("%.2f", k[["(Intercept)"]]), sprintf("%.3f", k$carry_dev), sprintf("%.3f", k$off_runs), sprintf("%.3f", k$pit_runs)) }
  cat("\n**Seed fits per test season**\n\n")
  hdr(c("Season", "2a shrink lambda", "2b w0", "2b tau (games)", "2a+2b lambda", "2a+2b w0", "2a+2b tau"))
  for (s in SEAS) { a <- f$t2a[[s]]; b <- f$t2b[[s]]; c2 <- f$t2ab[[s]]
    row(s, a$lambda, b$w0, b$tau, c2$lambda, c2$w0, c2$tau) }
}

cal_fit_table <- function() {
  f <- j$fitted$t3
  cat("\n**Calibration step, fitted values** (logit p' = a + b logit p; separate March-May and June-on; lambda = penalty, Inf = no change)\n\n")
  hdr(c("Season", "Applied to", "lambda", "a (Mar-May)", "b (Mar-May)", "a (Jun on)", "b (Jun on)"))
  for (k in c("best", "step2", "stack")) for (s in SEAS) { e <- f[[k]][[s]]; ft <- e$fit
    row(s, c(best = "2b", step2 = "SB-8c step 2", stack = "SB-8c stack")[[k]], if (is.null(e$lambda)) "Inf" else e$lambda,
        sprintf("%+.4f", ft$a_early), sprintf("%.4f", ft$b_early), sprintf("%+.4f", ft$a_late), sprintf("%.4f", ft$b_late)) }
}

cat("<!-- generated by tools/model_upgrade/tables_sb8d.R -->\n")
cat("\n### Brier and log loss\n"); for (sp in c("regular", "mar_may", "jun_on")) brier_table(sp)
season_table(c("t1a_hfa20", "t1b_hfa_prior", "t1bu_hfa_prior_inseason", "t2a_seed_shrunk", "t2b_seed_decay", "t2ab_seed_shrunk_decay"))
season_table(c("t3_cal_best", "sb8c_step2_settings", "t3_cal_step2", "sb8c_stack", "t3_cal_stack"))
season_table(c("t1a_hfa20", "t2b_seed_decay", "sb8c_step2_settings", "sb8c_stack"), "mar_may")
season_table(c("t1a_hfa20", "t2b_seed_decay", "sb8c_step2_settings", "sb8c_stack"), "jun_on")
cat("\n### Calibration\n"); for (sp in c("regular", "mar_may", "jun_on")) cal_table(sp); season_cal_table()
cat("\n### Postseason (reported separately; too few games to judge)\n"); brier_table("postseason"); cal_table("postseason")
cat("\n### Fitted values\n"); home_table(); seed_table(); cal_fit_table()
cat("\n### Ship rule\n"); ship_table(j$ship_rule, "SB-8d candidates under the revised rule")
ship_table(j$ship_rule_sb8c_rescored, "SB-8c candidates re-scored under the revised rule")
