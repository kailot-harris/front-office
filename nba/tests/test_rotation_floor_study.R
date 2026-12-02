# ==============================================================================
# tests/test_rotation_floor_study.R
#
# NBA_analytics#302 (R4): checks the helpers of tools/rotation_floor_study.R,
# the split-half reliability study behind the ROTATION_FLOOR_MINUTES_<STAT>
# constants: the odd/even game split, Spearman-Brown, band merging, the floor
# rule, and that a pair's half values are rotation_raw() on that half's games.
# Uses the test-only stints fixture web/tests/fixtures/rotations/
# nyk_stints_2026-27.json (two games), so CI needs no cache or network.
#
# Usage: Rscript tests/test_rotation_floor_study.R
#
# CI does not install testthat, so this file defines its own small test_that /
# expect_* helpers below and exits non-zero on any failure.
# ==============================================================================

.n_checks <- 0L
.n_fails <- 0L
.check <- function(cond, label, info = NULL) {
  .n_checks <<- .n_checks + 1L
  if (isTRUE(cond)) {
    cat("  PASS", label, "\n")
  } else {
    .n_fails <<- .n_fails + 1L
    cat("  FAIL", label, "\n")
    if (!is.null(info)) cat(info, "\n")
  }
}
test_that <- function(desc, code) {
  cat("--", desc, "\n")
  tryCatch(code, error = function(e) {
    .n_fails <<- .n_fails + 1L
    cat("  FAIL (error)", conditionMessage(e), "\n")
  })
  invisible(NULL)
}
expect_true <- function(x, info = NULL)
  .check(isTRUE(all(x)), deparse(substitute(x))[1], info)
expect_false <- function(x, info = NULL)
  .check(isTRUE(!any(x)), paste("not", deparse(substitute(x))[1]), info)
expect_equal <- function(object, expected, tolerance = 1.5e-8, info = NULL)
  .check(isTRUE(all.equal(object, expected, tolerance = tolerance,
                          check.attributes = FALSE)),
         deparse(substitute(object))[1], info)

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f))
          else if (file.exists("rotation_models.R")) file.path(getwd(), "tests")
          else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
old_wd <- setwd(REPO_ROOT)
source("config.R")
source("rotation_models.R")
source(file.path("tools", "rotation_floor_study.R"))
setwd(old_wd)

test_that("games alternate into halves in date order", {
  h <- rfs_alternate(c("g3", "g1", "g2", "g4", "g5"),
                     c("2026-01-03", "2026-01-01", "2026-01-02", "2026-01-04", "2026-01-05"))
  expect_equal(unname(h[c("g1", "g2", "g3", "g4", "g5")]), c("A", "B", "A", "B", "A"))
  all_g <- paste0("g", 1:6)
  dates <- sprintf("2026-01-%02d", 1:6)
  s <- rfs_split_halves(all_g, dates, c("g2", "g3", "g6"))
  expect_equal(unname(s[c("g2", "g3", "g6")]), c("A", "B", "A"))
  expect_equal(unname(s[c("g1", "g4", "g5")]), c("A", "B", "A"))
  expect_equal(names(s), all_g)
})

test_that("Spearman-Brown step-up", {
  expect_equal(rfs_spearman_brown(0.5), 2 / 3)
  expect_equal(rfs_spearman_brown(0), 0)
  expect_equal(rfs_spearman_brown(1), 1)
  expect_true(is.na(rfs_spearman_brown(NA_real_)))
  expect_true(rfs_spearman_brown(-0.2) < 0)
})

test_that("sparse bands merge into the band below, top first", {
  edges <- c(0, 100, 200, 300)
  expect_equal(rfs_merge_bands(edges, c(50, 40, 35, 31), 30), edges)
  expect_equal(rfs_merge_bands(edges, c(50, 40, 20, 5), 30), c(0, 100))
  expect_equal(rfs_merge_bands(edges, c(10, 40, 35, 31), 30), c(0, 200, 300))
})

test_that("floor rule: lowest edge from which every band clears the threshold", {
  e <- c(0, 100, 300, 600)
  expect_equal(rfs_choose_floor(e, c(0.1, 0.6, 0.4, 0.7), 0.5, 100), 600)
  expect_equal(rfs_choose_floor(e, c(0.1, 0.6, 0.55, 0.7), 0.5, 100), 100)
  expect_equal(rfs_choose_floor(e, c(0.6, 0.6, 0.55, 0.7), 0.5, 100), 100)
  expect_true(is.na(rfs_choose_floor(e, c(0.6, 0.6, 0.55, 0.4), 0.5, 100)))
  e2 <- c(0, 100, 200, 300, 450, 600, 800)
  a <- rfs_floor_rule(e2, c(0.1, 0.5, 0.6, 0.7, 0.7, 0.8, 0.8), 0.5, 0.25, 300, 100)
  expect_equal(a$floor, 100); expect_true(a$tier == "a")
  b <- rfs_floor_rule(e2, c(0.1, 0.3, 0.3, 0.3, 0.35, 0.4, 0.3), 0.5, 0.25, 300, 100)
  expect_equal(b$floor, 300); expect_true(b$tier == "b")
  c3 <- rfs_floor_rule(e2, c(0.1, 0.1, 0.1, 0.1, 0.1, 0.3, 0.2), 0.5, 0.25, 300, 100)
  expect_equal(c3$floor, 800); expect_true(c3$tier == "c")
})

test_that("band r and its interval", {
  x <- c(1, 2, 3, 4, 5, 6)
  br <- rfs_band_r(x, 2 * x + c(0.1, -0.1, 0.2, 0, -0.2, 0.1))
  expect_true(br[["r"]] > 0.99 && br[["lo"]] <= br[["r"]] && br[["hi"]] >= br[["r"]])
  expect_equal(br[["n"]], 6)
  expect_true(is.na(rfs_band_r(1:3, 1:3)[["r"]]))
})

test_that("half values are rotation_raw() on that half's games", {
  fx <- file.path(REPO_ROOT, "web", "tests", "fixtures", "rotations", "nyk_stints_2026-27.json")
  p <- rfs_team_pairs(fx, stats = c("net_rating", "usage"))
  expect_true(nrow(p) > 0)
  expect_equal(attr(p, "n_games"), 2)
  j <- jsonlite::fromJSON(fx, simplifyVector = FALSE)
  d <- load_rotation_stints(j)
  first <- vapply(j$games, function(g) g$game_id, character(1))[
    order(vapply(j$games, function(g) g$game_date, character(1)))][1]
  r1 <- p[p$stat == "net_rating", ][1, ]
  idx <- which(d$stints$game_id == first)
  dA <- list(stints = d$stints[idx, ], lineup = d$lineup[idx, , drop = FALSE],
             plays = d$plays[idx, , drop = FALSE])
  expect_equal(r1$half_a, rotation_raw(dA, "net_rating", r1$a, r1$b))
  expect_true(all(p$games >= 2))
})

cat(sprintf("%d checks, %d failure(s)\n", .n_checks, .n_fails))
if (.n_fails > 0L) quit(status = 1L)
