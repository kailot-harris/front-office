# ==============================================================================
# tools/study_rotation_pvalue_calibration.R
# Calibration study for the rotation model's p-values (NBA_analytics#318).
#
# Uses TEST-ONLY synthetic stints files with no pair effects
# (make_synthetic_rotation_file(pair_effect = NULL) in
# tests/fixtures/rotation_models_synthetic.R). Nothing here reads cache/ or
# writes any file; the output is printed only.
#
# For every no-effect seed it fits the rotation models twice:
#   old prior: every ridge term at ROTATION_RIDGE_PRIOR_MINUTES (the pre-#318
#              model), and
#   new prior: player and teammate terms at ROTATION_RIDGE_PLAYER_PRIOR_MINUTES
#              (the shipped model),
# and for each fit computes two p-values per qualified pair x stat test:
#   boot-normal: 2 * pnorm(-|adjusted / sd(bootstrap refits)|) (the pre-#318 p)
#   jk-t:        2 * pt(-|adjusted / jackknife SE|, games - 1) (the shipped p)
# It reports, per stat, the share of tests with p < 0.01 (expected 0.01 under
# no effect) with a 95% interval clustered by seed (tests in one seed share a
# season and are correlated), and the share of seeds where BH at
# ROTATION_FDR_Q across the Impact tests passes any card
# (rotation_fdr_pass(): adjusted p <= q and an interval excluding zero).
#
# Usage: Rscript tools/study_rotation_pvalue_calibration.R [n_seeds] [n_boot] [workers]
#   defaults 200 seeds, 200 refits, 4 workers (about 10 minutes).
#
# Measured with the shipped model (300 seeds, 200 refits): share with p < 0.01
# from 0.008 to 0.011 for every stat (usage was 0.038 before #318); share of
# seeds with any BH false card 0.077 [0.049, 0.113] (was 0.260 before #318).
# ==============================================================================

args <- commandArgs(trailingOnly = TRUE)
N_SEEDS <- if (length(args) >= 1) as.integer(args[1]) else 200L
N_BOOT  <- if (length(args) >= 2) as.integer(args[2]) else 200L
WORKERS <- if (length(args) >= 3) as.integer(args[3]) else 4L
SEED0   <- 1000L

one_seed <- function(s, n_boot) {
  source("config.R"); source("rotation_models.R")
  source(file.path("tests", "fixtures", "rotation_models_synthetic.R"))
  cap <- list()
  orig <- fit_rotation_ridge
  fit_rotation_ridge <<- function(...) {
    f <- orig(...)
    cap[[length(cap) + 1L]] <<- apply(f$boot, 1, stats::sd)
    f
  }
  impact <- ROTATION_STATS[vapply(ROTATION_STATS, function(st)
    identical(get0(paste0("ROTATION_STAT_CATEGORY_", toupper(st)), ifnotfound = NA_character_), "impact"),
    logical(1))]
  x <- make_synthetic_rotation_file(seed = s, pair_effect = NULL)
  out <- list()
  for (variant in c("old", "new")) {
    cap <- list()
    pm <- if (variant == "old") ROTATION_RIDGE_PRIOR_MINUTES else ROTATION_RIDGE_PLAYER_PRIOR_MINUTES
    r <- fit_rotation_models(x, n_boot = n_boot, seed = s, player_prior_minutes = pm)
    r$se_boot <- NA_real_
    r$se_boot[r$qualified] <- unlist(cap)
    r <- r[r$qualified & is.finite(r$p_value), ]
    r$p_boot_normal <- 2 * stats::pnorm(-abs(r$adjusted / r$se_boot))
    r$p_jk_t <- r$p_value
    imp <- r$stat %in% impact
    card <- function(p) any(rotation_fdr_pass(p[imp], r$interval_low[imp], r$interval_high[imp]))
    out[[variant]] <- list(
      tests = data.frame(seed = s, stat = r$stat, p_boot_normal = r$p_boot_normal, p_jk_t = r$p_jk_t,
                         stringsAsFactors = FALSE),
      card = c(boot_normal = card(r$p_boot_normal), jk_t = card(r$p_jk_t)))
  }
  out
}

seeds <- SEED0 + seq_len(N_SEEDS)
t0 <- Sys.time()
if (WORKERS > 1L) {
  cl <- parallel::makeCluster(WORKERS)
  parallel::clusterCall(cl, setwd, getwd())
  res <- parallel::parLapply(cl, seeds, one_seed, n_boot = N_BOOT)
  parallel::stopCluster(cl)
} else {
  res <- lapply(seeds, one_seed, n_boot = N_BOOT)
}
cat(sprintf("Rotation p-value calibration (#318): %d no-effect seeds (%d..%d), %d bootstrap refits, %.1f min\n\n",
            N_SEEDS, min(seeds), max(seeds), N_BOOT, as.numeric(difftime(Sys.time(), t0, units = "mins"))))

# Share below 0.01 with a seed-clustered 95% interval (ratio estimator).
share_ci <- function(hit, seed) {
  h <- tapply(hit, seed, sum); n <- tapply(hit, seed, length)
  sh <- sum(h) / sum(n); k <- length(h)
  se <- sqrt(k / (k - 1) * sum((h - sh * n)^2)) / sum(n)
  c(share = sh, n = sum(n), lo = max(0, sh - 1.96 * se), hi = sh + 1.96 * se)
}
fmt <- function(v) sprintf("%.4f [%.4f, %.4f]", v["share"], v["lo"], v["hi"])

for (variant in c("old", "new")) {
  tests <- do.call(rbind, lapply(res, function(z) z[[variant]]$tests))
  cat(sprintf("%s prior (player terms at %s minutes): share of tests with p < 0.01, 95%% interval clustered by seed\n",
              variant, if (variant == "old") "100" else "1"))
  cat(sprintf("  %-12s %6s  %-26s  %-26s\n", "stat", "n", "boot-normal (pre-#318 p)", "jk-t (shipped p)"))
  for (st in sort(unique(tests$stat))) {
    x <- tests[tests$stat == st, ]
    a <- share_ci(x$p_boot_normal < 0.01, x$seed); b <- share_ci(x$p_jk_t < 0.01, x$seed)
    cat(sprintf("  %-12s %6d  %-26s  %-26s\n", st, a[["n"]], fmt(a), fmt(b)))
  }
  a <- share_ci(tests$p_boot_normal < 0.01, tests$seed); b <- share_ci(tests$p_jk_t < 0.01, tests$seed)
  cat(sprintf("  %-12s %6d  %-26s  %-26s\n", "all", a[["n"]], fmt(a), fmt(b)))
  cards <- do.call(rbind, lapply(res, function(z) z[[variant]]$card))
  for (m in colnames(cards)) {
    k <- sum(cards[, m]); n <- nrow(cards); ci <- stats::binom.test(k, n)$conf.int
    cat(sprintf("  BH q = %.2f on Impact, %s p: seeds with any false card %d of %d, share %.3f [%.3f, %.3f]\n",
                0.10, m, k, n, k / n, ci[1], ci[2]))
  }
  cat("\n")
}
