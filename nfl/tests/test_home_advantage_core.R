# ==============================================================================
# tests/test_home_advantage_core.R
# Look-ahead tests for the home advantage study's own tuning and scoring path
# (NFL_analytics#439): tools/home_advantage_core.R, and tools/home_advantage_study.R's fit
# stage run end to end on a synthetic schedule. A planted later season, or later results,
# are changed; nothing earlier and no tuned setting may move.
# Run: Rscript -e "testthat::test_file('tests/test_home_advantage_core.R')"
# ==============================================================================
suppressPackageStartupMessages({ library(testthat); library(dplyr); library(jsonlite) })
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
old_wd <- setwd(root_dir); source("config.R"); setwd(old_wd)
source(file.path(root_dir, "tools", "elo_model.R"))
source(file.path(root_dir, "tools", "home_advantage_helpers.R"))
source(file.path(root_dir, "tools", "home_advantage_core.R"))

synthetic_schedule <- function(seasons, seed) {
  set.seed(seed)
  teams <- paste0("T", 1:8)
  rows <- list()
  for (s in seasons) for (w in 1:14) {
    rot <- c(teams[1], teams[-1][((seq_len(7) + w - 2) %% 7) + 1])
    for (k in 1:4) {
      a <- rot[k]; b <- rot[9 - k]
      home <- if ((w + k) %% 2 == 0) a else b; away <- if (home == a) b else a
      rows[[length(rows) + 1]] <- data.frame(
        game_id = sprintf("%d_%02d_%s_%s", s, w, away, home), season = s, game_type = "REG",
        week = w, gameday = as.character(as.Date(sprintf("%d-09-10", s)) + 7 * (w - 1)),
        home_team = home, away_team = away, home_score = rpois(1, 24), away_score = rpois(1, 21),
        location = "Home", stadium_id = paste0("S", home), stadium = paste("Stadium", home),
        stringsAsFactors = FALSE)
    }
  }
  do.call(rbind, rows)
}
prep <- function(sch, last) {
  g <- ha_prepare_games(sch, 2002, last)
  g$main <- g$regular & !g$neutral
  g
}
cfg <- ha_core_cfg(elo_k = 28, pts_per_margin = 25, sigma = 12.6, h_ref = 1.93,
                   first_season = 2002L, fit_last = 2006L, scored_fit = 2004:2006, tune_first = 2003L)
base <- synthetic_schedule(2002:2008, 439)

test_that("planted later seasons with changed results do not move any fit figure or setting", {
  alt <- base
  later <- alt$season > 2006
  alt$home_score[later] <- alt$away_score[later] + 30         # every later game a large home win
  a <- ha_fit_core(prep(base, 2008), cfg)
  b <- ha_fit_core(prep(alt, 2008), cfg)
  expect_identical(a$frozen, b$frozen)
  expect_identical(a$choose_w, b$choose_w)
  expect_identical(a$choose_l, b$choose_l)
  expect_equal(a$scored, b$scored, tolerance = 0)
  expect_true(all(a$scored$season <= 2006))
})

test_that("changed results from a cut date move nothing before it, nor the choice for that season", {
  cut <- min(as.Date(base$gameday[base$season == 2005 & base$week == 8]))
  alt <- base
  after <- as.Date(alt$gameday) >= cut
  alt$home_score[after] <- 0; alt$away_score[after] <- 35
  a <- ha_fit_core(prep(base, 2008), cfg)
  b <- ha_fit_core(prep(alt, 2008), cfg)
  before <- a$fa$g$gameday < cut
  expect_identical(a$fa$g$d[before], b$fa$g$d[before])
  expect_identical(cbind(a$fa$sp, a$fa$dy, a$fa$expanding)[before, ],
                   cbind(b$fa$sp, b$fa$dy, b$fa$expanding)[before, ])
  sb <- a$scored$gameday < cut
  expect_identical(a$scored[sb, grep("^(h|p|b)_", names(a$scored))],
                   b$scored[sb, grep("^(h|p|b)_", names(b$scored))])
  # choices for 2004 and 2005 are made from earlier seasons only
  expect_identical(a$choose_w[1:2], b$choose_w[1:2])
  expect_identical(a$choose_l[1:2], b$choose_l[1:2])
  # and the test can fail: the later scores did change
  expect_false(identical(a$scored$b_ref[!sb], b$scored$b_ref[!sb]))
})

test_that("the study script's fit stage, run end to end, ignores a planted holdout season", {
  rscript <- file.path(R.home("bin"), "Rscript")
  run_fit <- function(sch, tag) {
    d <- file.path(tempdir(), paste0("ha439_", tag)); dir.create(d, showWarnings = FALSE)
    saveRDS(sch, file.path(d, "schedules_cache.rds"))
    vars <- c(HA_PHASE = "fit", HA_CACHE_DIR = d, HA_OUT_DIR = d, HA_N_BOOT = "20",
              NFL_PROJECT_DIR = root_dir)
    prev <- Sys.getenv(names(vars), unset = NA)
    do.call(Sys.setenv, as.list(vars))
    on.exit({ for (k in names(prev)) if (is.na(prev[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, setNames(list(prev[[k]]), k)) })
    out <- suppressWarnings(system2(rscript, shQuote(file.path(root_dir, "tools", "home_advantage_study.R")),
                                    stdout = TRUE, stderr = TRUE))
    st <- attr(out, "status"); if (is.null(st)) st <- 0L
    if (st != 0) message(paste(tail(out, 15), collapse = "\n"))
    expect_equal(st, 0L)
    list(frozen = fromJSON(file.path(d, "home_advantage_frozen.json")),
         fit = within(fromJSON(file.path(d, "home_advantage_fit.json")), rm(source_commit)))
  }
  sch <- synthetic_schedule(2002:2016, 4390)
  alt <- sch
  planted <- alt$season == 2016
  alt$home_score[planted] <- alt$away_score[planted] + 30
  a <- run_fit(sch, "a"); b <- run_fit(alt, "b")
  expect_identical(a, b)
  expect_true(a$fit$lookahead_check$choices_unchanged)
  expect_equal(a$fit$lookahead_check$max_change_terms, 0)
  # control: changing a fit season does change the fit output
  alt2 <- sch; alt2$home_score[alt2$season == 2014] <- 0
  c2 <- run_fit(alt2, "c")
  expect_false(identical(a$fit$main, c2$fit$main))
})
