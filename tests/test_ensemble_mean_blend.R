# ==============================================================================
# tests/test_ensemble_mean_blend.R
#
# Regression coverage for issue #322: ensemble_mean_wins is the exact weighted
# blend of the variant mean wins, not the row mean of the seeded mixture matrix.
#
#   1. weighted_variant_mean_wins() matches a hand-computed blend.
#   2. A variant with weight 0 for a team is left out of that team's mean, even
#      when its wins_matrix row holds a very different value.
#   3. A variant whose simulation is NULL contributes nothing and does not error.
#   4. The result is rounded to 1 decimal.
#   5. season_simulator.R publishes ensemble_mean_wins through the helper.
#
# The helper is evaluated straight from season_simulator.R (parse + eval of the
# named definition only), so the script itself is not run.
#
# Usage: Rscript tests/test_ensemble_mean_blend.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (file.exists(file.path(base, "season_simulator.R"))) {
    normalizePath(base, winslash = "/", mustWork = FALSE)
  } else if (file.exists(file.path(base, "..", "season_simulator.R"))) {
    normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  } else {
    getwd()
  }
})

cat("=== Ensemble mean blend tests (#322) ===\n")

n_fail <- 0L
check <- function(name, expr) {
  ok <- tryCatch(isTRUE(expr), error = function(e) {
    cat(sprintf("    error: %s\n", conditionMessage(e)))
    FALSE
  })
  cat(sprintf("  %s: %s\n", if (ok) "PASS" else "FAIL", name))
  if (!ok) n_fail <<- n_fail + 1L
  invisible(ok)
}

# Evaluate only the named top-level assignments of a script into an environment.
load_defs <- function(path, names) {
  env <- new.env(parent = globalenv())
  for (e in parse(path)) {
    if (is.call(e) && identical(e[[1]], as.name("<-")) && is.name(e[[2]]) &&
        as.character(e[[2]]) %in% names) {
      eval(e, envir = env)
    }
  }
  missing <- setdiff(names, ls(env))
  if (length(missing)) stop("definitions not found in ", path, ": ", paste(missing, collapse = ", "))
  env
}

season_path <- file.path(REPO_ROOT, "season_simulator.R")
env <- load_defs(season_path, "weighted_variant_mean_wins")
blend <- env$weighted_variant_mean_wins

# ------------------------------------------------------------------------------
# Constructed input: 3 teams x 4 simulated seasons, variants a, b and c.
#   team 1: a 0.6, b 0.4          -> 0.6 * 43   + 0.4 * 31   = 38.2
#   team 2: a 1.0, b 0 (b row 70) -> 50.5 (b must not leak in)
#   team 3: a 0.5, b 0.5          -> 0.5 * 40.25 + 0.5 * 40.5 = 40.375 -> 40.4
#   variant c: weight 0 for every team and its simulation is NULL.
# ------------------------------------------------------------------------------
keys <- c("a", "b", "c")
w <- matrix(0, nrow = 3, ncol = 3, dimnames = list(NULL, keys))
w[1, "a"] <- 0.6; w[1, "b"] <- 0.4
w[2, "a"] <- 1.0
w[3, "a"] <- 0.5; w[3, "b"] <- 0.5

wins_a <- rbind(seq(40, 46, by = 2),          # mean 43
                rep(50:51, each = 2),         # mean 50.5
                c(rep(40, 3), 41))            # mean 40.25
wins_b <- rbind(rep(30:32, each = 2)[2:5],    # 30 31 31 32, mean 31
                rep(70, 4),                   # mean 70 (weight 0 for team 2)
                rep(40:41, 2))                # mean 40.5

sims <- list(a = list(wins_matrix = wins_a), b = list(wins_matrix = wins_b), c = NULL)

expected <- numeric(3)
expected[1] <- 0.6 * mean(wins_a[1, ]) + 0.4 * mean(wins_b[1, ])
expected[2] <- 1.0 * mean(wins_a[2, ])
expected[3] <- 0.5 * mean(wins_a[3, ]) + 0.5 * mean(wins_b[3, ])

got <- blend(w, sims, keys)

check("hand-computed means are as documented",
      isTRUE(all.equal(expected, c(38.2, 50.5, 40.375))))
check("team 1 equals the 0.6 / 0.4 blend (38.2)", isTRUE(all.equal(got[1], 38.2)))
check("zero-weight variant is excluded (team 2 = 50.5, not pulled toward 70)",
      isTRUE(all.equal(got[2], 50.5)))
check("result is rounded to 1 decimal (team 3 = 40.4)", isTRUE(all.equal(got[3], 40.4)))
check("whole vector equals round(hand blend, 1)", isTRUE(all.equal(got, round(expected, 1))))
check("NULL variant listed in keys contributes nothing and does not error",
      isTRUE(all.equal(blend(w, sims, keys), blend(w, sims[c("a", "b")], c("a", "b")))))
check("keys default to the weight matrix's column names",
      isTRUE(all.equal(blend(w, sims), got)))

# A run where only one variant is present for everyone reduces to its row mean.
w_one <- matrix(0, nrow = 3, ncol = 3, dimnames = list(NULL, keys))
w_one[, "a"] <- 1
check("single-variant weights reduce to that variant's row means",
      isTRUE(all.equal(blend(w_one, sims, keys), round(rowMeans(wins_a), 1))))

# ------------------------------------------------------------------------------
# Static: season_simulator.R publishes the blend, not the mixture row mean.
# ------------------------------------------------------------------------------
season_src <- readLines(season_path, warn = FALSE)
check("ensemble_mean_wins is assigned from weighted_variant_mean_wins()",
      any(grepl("^ensemble_mean_wins\\s*<-\\s*weighted_variant_mean_wins\\(", season_src)))
check("ensemble_mean_wins is no longer the mixture's row mean",
      !any(grepl("ensemble_mean_wins\\s*<-\\s*round\\(rowMeans\\(ensemble_wins_matrix", season_src)))
check("the median and SD fields still come from the mixture matrix",
      any(grepl("^ensemble_sd_wins\\s*<-.*ensemble_wins_matrix", season_src)) &&
        any(grepl("^ensemble_median_wins\\s*<-.*ensemble_wins_matrix", season_src)))

if (n_fail > 0L) {
  cat(sprintf("\n%d check(s) FAILED\n", n_fail))
  quit(status = 1L)
}
cat("\nAll ensemble mean blend checks passed.\n")
