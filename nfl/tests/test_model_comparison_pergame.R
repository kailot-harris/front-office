library(testthat)

if (!file.exists("config.R")) {
  proj_dir <- if (file.exists("../../config.R")) {
    normalizePath("../..", winslash = "/")
  } else if (file.exists("../config.R")) {
    normalizePath("..", winslash = "/")
  } else {
    stop("Cannot locate project root", call. = FALSE)
  }
  setwd(proj_dir)
}

source("classification_metrics.R")
source("variant_comparison.R")
source("backtest_summary.R")

test_that("harness removes market_blend_only and references model_comparison_pergame.rds", {
  src <- paste(readLines("tools/model_backtest_harness.R", warn = FALSE), collapse = "\n")
  expect_false(grepl('name\\s*=\\s*"market_blend_only"', src))
  expect_true(grepl("model_comparison_pergame\\.rds", src))
})

test_that("p > 0.5 and p >= 0.5 accuracy differ by exact p == 0.5 outcomes", {
  p <- unlist(list(0.5, 0.5, 0.7, 0.2))
  y <- unlist(list(1L, 0L, 1L, 0L))
  acc_gt <- mean(as.integer(p > 0.5) == y)
  acc_ge <- mean(as.integer(p >= 0.5) == y)
  # One p == 0.5 game had y == 1 (turns from FN to TP) and one had y == 0 (TN to FP): net 0 change here.
  expect_equal(acc_ge - acc_gt, mean(as.integer(p == 0.5 & y == 1L)) - mean(as.integer(p == 0.5 & y == 0L)))

  pr <- data.frame(
    game_id   = c("g1", "g2", "g3", "g4"),
    p_home    = unlist(list(0.7, 0.2, 0.7, 0.2)),
    home_won  = y,
    home_team = c("A", "B", "C", "D"),
    away_team = c("B", "A", "D", "C"),
    period    = c("2025", "2025", "2025", "2025"),
    stringsAsFactors = FALSE
  )
  vr <- list(list(id = "cand", name = "Cand", family = "Research", provenance = "research_backtest",
                  game_id = pr$game_id, p_home = p))
  res <- compute_variant_comparison(vr, pr, list(id = "p", label = "Fixture", note = NA_character_),
                                    list(id = "prod", name = "Prod", family = "Production"))
  expect_equal(res$variants[[2]]$classification$metrics$accuracy, round(acc_ge, 4))
})

pergame_path <- file.path("cache", "model_comparison_pergame.rds")
summary_path <- file.path("cache", "model_comparison_backtest.rds")

if (file.exists(pergame_path) && file.exists(summary_path)) {
  pg <- readRDS(pergame_path)
  bt <- readRDS(summary_path)
  comp <- bt$comparison

  test_that("per-game cache schema covers 18 candidates x 5548 games without market_blend_only", {
    req_cols <- c("candidate", "game_id", "season", "week",
                  "home_team", "away_team", "home_win", "home_win_prob")
    expect_true(all(req_cols %in% names(pg)))
    cands <- unique(pg$candidate)
    expect_length(cands, 18L)
    expect_false("market_blend_only" %in% cands)
    expect_equal(nrow(comp), 18L)
    expect_setequal(cands, comp$candidate)

    prod_ids <- pg$game_id[pg$candidate == "prod_ridge_elo_2model"]
    expect_length(prod_ids, 5548L)
    expect_equal(anyDuplicated(prod_ids), 0L)
    for (cn in cands) {
      sub <- pg[pg$candidate == cn, , drop = FALSE]
      expect_equal(nrow(sub), 5548L)
      expect_true(all(is.finite(sub$home_win_prob)))
      expect_true(setequal(sub$game_id, prod_ids))
    }
  })

  test_that("per-game cache reproduces summary accuracy, Brier, and log-loss", {
    for (i in seq_len(nrow(comp))) {
      cn <- comp$candidate[[i]]
      sub <- pg[pg$candidate == cn, , drop = FALSE]
      p_clip <- pmin(pmax(sub$home_win_prob, 1e-6), 1 - 1e-6)
      y <- sub$home_win
      acc_gt <- mean(as.integer(p_clip > 0.5) == y)
      brier <- mean((p_clip - y)^2)
      logloss <- -mean(y * log(p_clip) + (1 - y) * log(1 - p_clip))
      expect_equal(acc_gt, comp$accuracy[[i]], tolerance = 1e-10)
      expect_equal(brier, comp$brier[[i]], tolerance = 1e-10)
      expect_equal(logloss, comp$logloss[[i]], tolerance = 1e-10)
    }

    r_prod <- read_production_backtest(summary_path)
    expect_identical(r_prod$n_games, 5548L)
    expect_true(!is.na(r_prod$brier) && !is.na(r_prod$logloss))
  })

  test_that("compute_variant_comparison grades all 18 candidates on the 5548 games cleanly", {
    prod_sub <- pg[pg$candidate == "prod_ridge_elo_2model", , drop = FALSE]
    prod_rows <- data.frame(
      game_id   = prod_sub$game_id,
      p_home    = prod_sub$home_win_prob,
      home_won  = prod_sub$home_win,
      home_team = prod_sub$home_team,
      away_team = prod_sub$away_team,
      period    = as.character(prod_sub$season),
      stringsAsFactors = FALSE
    )
    other_cands <- setdiff(unique(pg$candidate), "prod_ridge_elo_2model")
    others <- lapply(other_cands, function(cn) {
      sub <- pg[pg$candidate == cn, , drop = FALSE]
      list(id = cn, name = cn, family = "Research", provenance = "research_backtest",
           game_id = sub$game_id, p_home = sub$home_win_prob)
    })
    vc <- compute_variant_comparison(
      others, prod_rows,
      list(id = "nfl_wf", label = "2003-2025 walk-forward", note = NA_character_),
      list(id = "prod_ridge_elo_2model", name = "Production", family = "Production")
    )
    expect_identical(vc$games, 5548L)
    expect_length(vc$variants, 18L)
    for (v in vc$variants) {
      sub <- pg[pg$candidate == v$id, , drop = FALSE]
      n_exact_half <- sum(sub$home_win_prob == 0.5)
      sum_acc <- comp$accuracy[comp$candidate == v$id][[1]]
      vc_acc <- v$classification$metrics$accuracy
      if (n_exact_half == 0L) {
        expect_equal(vc_acc, round(sum_acc, 4))
      } else {
        acc_ge <- mean(as.integer(sub$home_win_prob >= 0.5) == sub$home_win)
        expect_equal(vc_acc, round(acc_ge, 4))
      }
    }
  })
} else {
  cat("[SKIP] cache/model_comparison_pergame.rds or model_comparison_backtest.rds absent: skipping cache parity assertions.\n")
}
