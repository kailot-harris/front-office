# ==============================================================================
# tests/testthat/test-home-advantage-study.R -- MLB-Analytics#307
#
# Fixture-only tests for tools/home_advantage_helpers.R. Never reads the cache.
# The look-ahead tests change information not known before a game (its result,
# later dates, holdout seasons) and check the pre-game figure does not move.
# ==============================================================================

if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages(library(testthat))
source("tools/home_advantage_helpers.R")

mk <- function(pk, date, h, a, hs, as, venue = 1L, type = "R", status = "Final", tie = FALSE, ser = 1L, season = 2019L) {
  data.frame(game_pk = pk, season = season, game_type = type, status = status, official_date = date,
             game_start = paste0(date, "T23:00:00Z"), home_id = h, away_id = a, home_name = paste0("T", h),
             away_name = paste0("T", a), home_score = hs, away_score = as, venue_id = venue,
             venue_name = paste0("V", venue), is_tie = tie, double_header = "N", game_number = 1L,
             scheduled_innings = 9L, home_series_number = ser, reverse_home_away = FALSE,
             innings_played = NA_integer_, home_runs8 = NA_real_, away_runs8 = NA_real_,
             bottom9_played = NA, source = "test", stringsAsFactors = FALSE)
}

test_that("API schedule parsing reads scores, venue, series and linescore", {
  inn <- lapply(1:9, function(i) list(num = i, home = if (i < 9) list(runs = 1) else list(), away = list(runs = 0)))
  js <- list(dates = list(list(games = list(list(
    gamePk = 5L, gameType = "R", status = list(detailedState = "Final"), officialDate = "2019-04-01",
    gameDate = "2019-04-01T23:00:00Z", venue = list(id = 3L, name = "Park"), isTie = FALSE,
    doubleHeader = "N", gameNumber = 1L, scheduledInnings = 9L, reverseHomeAwayStatus = FALSE,
    teams = list(home = list(team = list(id = 1L, name = "H"), score = 8L, seriesNumber = 4L),
                 away = list(team = list(id = 2L, name = "A"), score = 0L)),
    linescore = list(innings = inn))))))
  g <- ha_parse_api_schedule(js, 2019)
  expect_equal(nrow(g), 1)
  expect_equal(g$home_score, 8); expect_equal(g$venue_id, 3L); expect_equal(g$home_series_number, 4L)
  expect_equal(g$innings_played, 9L); expect_equal(g$home_runs8, 8); expect_equal(g$away_runs8, 0)
  expect_false(g$bottom9_played)
  expect_true(all(HA_COLS %in% names(g)))
})

test_that("cleaning keeps final regular games once and drops ties and other types", {
  g <- rbind(mk(1, "2019-04-01", 1, 2, NA, NA, status = "Postponed"),
             mk(1, "2019-04-02", 1, 2, 3, 2),
             mk(2, "2019-04-02", 1, 2, 4, 4, tie = TRUE),
             mk(3, "2019-04-03", 1, 2, 1, 5),
             mk(4, "2019-10-03", 1, 2, 1, 5, type = "D"),
             mk(5, "2019-03-03", 1, 2, 1, 5, type = "S"))
  cl <- ha_clean(g)
  expect_equal(cl$games$game_pk, c(1, 3))
  expect_equal(cl$games$home_won, c(1L, 0L))
  expect_equal(nrow(cl$ties), 1)
  expect_equal(nrow(cl$postseason), 1)
})

test_that("away-from-park and relocated flags follow the venue rule", {
  g <- do.call(rbind, c(lapply(1:5, function(i) mk(i, sprintf("2019-04-%02d", i), 1, 2, 1, 0, venue = 10L)),
                        list(mk(6, "2019-04-10", 1, 2, 1, 0, venue = 99L)),
                        lapply(7:9, function(i) mk(i, sprintf("2018-04-%02d", i), 1, 2, 1, 0, venue = 11L, season = 2018L))))
  f <- ha_flag_venues(g)
  expect_equal(f$away_from_park, c(rep(FALSE, 5), TRUE, rep(FALSE, 3)))
  expect_equal(f$relocated, c(rep(FALSE, 6), rep(TRUE, 3)))   # team's most-used venue is 10
})

test_that("contiguity series split on opponent change and long gaps", {
  g <- rbind(mk(1, "2019-04-01", 1, 2, 1, 0), mk(2, "2019-04-02", 1, 2, 1, 0),
             mk(3, "2019-04-03", 1, 3, 1, 0), mk(4, "2019-04-10", 1, 3, 1, 0),
             mk(5, "2019-04-02", 4, 5, 1, 0))
  s <- ha_series_contig(g)
  expect_equal(length(unique(s)), 4)
  expect_equal(s[1], s[2]); expect_false(s[2] == s[3]); expect_false(s[3] == s[4])
})

test_that("block bootstraps give sane intervals and refuse blocks spanning groups", {
  set.seed(307)
  y <- rbinom(400, 1, 0.55)
  ci <- ha_boot_ratio(y, rep(1, 400), seq_len(400), 500)
  expect_true(ci[1] < mean(y) && mean(y) < ci[2])
  # one block = one value: the interval collapses to the estimate
  ci1 <- ha_boot_ratio(y, rep(1, 400), rep("x", 400), 50)
  expect_equal(ci1, rep(mean(y), 2))
  x <- rep(2012:2019, each = 50)
  ci_s <- ha_boot_slope(x, y, seq_len(400), 300)
  expect_true(ci_s[1] < ha_slope(x, y) && ha_slope(x, y) < ci_s[2])
  expect_error(ha_boot_diff(y, rep(c(TRUE, FALSE), 200), rep(1:2, each = 200), 10), "spans")
})

test_that("running figure uses only earlier dates", {
  date <- c(1, 1, 2, 2, 3, 4)
  y <- c(1, 0, 1, 1, 0, 1)
  p <- ha_ewma_path(date, y, 500, 0.53)
  expect_equal(p[1:2], c(0.53, 0.53))               # same date, same figure
  expect_equal(p[3], p[4])
  y2 <- y; y2[3:6] <- 1 - y2[3:6]                   # change results from date 2 on
  p2 <- ha_ewma_path(date, y2, 500, 0.53)
  expect_identical(p2[1:4], p[1:4])                 # figures up to and on date 2 unchanged
  expect_false(identical(p2[5], p[5]))
  expect_equal(ha_ewma_path(date, y, Inf, 0.53), rep(0.53, 6))
  expect_error(ha_ewma_path(c(2, 1), c(1, 0), 10, 0.5), "sorted")
})

test_that("half-life tuning never reads holdout seasons", {
  set.seed(307)
  fit <- data.frame(season = rep(c(2012:2019, 2021:2023), each = 300), date = NA, home_won = rbinom(3300, 1, 0.54))
  fit$date <- fit$season * 1000 + rep(1:150, each = 2)
  tune <- c(2014:2019, 2021:2023)
  grid <- c(250, 1000, Inf)
  a <- ha_tune_halflife(fit, tune, grid)
  hold <- data.frame(season = rep(2024:2026, each = 300), date = NA, home_won = rbinom(900, 1, 0.5))
  hold$date <- hold$season * 1000 + rep(1:150, each = 2)
  b <- ha_tune_halflife(rbind(fit, hold), tune, grid)
  hold$home_won <- 1 - hold$home_won
  c2 <- ha_tune_halflife(rbind(fit, hold), tune, grid)
  expect_identical(a, b); expect_identical(a, c2)
  # and the tuning season's own later results do not move its earlier figures
  expect_error(ha_tune_halflife(fit, 2012L, grid), "no earlier")
})

test_that("split-half takes alternate home and road games per team-season", {
  tg <- data.frame(unit = "u1", ord = sprintf("%03d", 1:8), at_home = rep(c(TRUE, FALSE), 4),
                   won = c(1, 0, 0, 0, 1, 1, 0, 1), stringsAsFactors = FALSE)
  # home games (ord 1,3,5,7): won 1,0,1,0 -> A = {1,5}: 1,1 ; B = {3,7}: 0,0
  # road games (ord 2,4,6,8): won 0,0,1,1 -> A = {2,6}: 0,1 ; B = {4,8}: 0,1
  hv <- ha_half_values(tg, 2)
  expect_equal(hv$A, 1 - 0.5); expect_equal(hv$B, 0 - 0.5)
  expect_equal(nrow(ha_half_values(tg, 3)), 0)
})

test_that("equal-strength probability matches the Elo formula", {
  expect_equal(ha_elo_p0(0, 0), 0.5)
  expect_equal(ha_elo_p0(20, 0), 1 / (1 + 10^(-20 / 400)))
  expect_gt(ha_elo_p0(20, -0.31), ha_elo_p0(20, 0))
  expect_equal(ha_sb(0.5), 2 / 3)
})

test_that("the write-up check fails when a figure is edited by hand", {
  files <- c("tools/home_advantage_render.R", "tools/home_advantage_helpers.R", "tools/home_advantage_writeup.template.md",
             "docs/research/home_advantage_study_results.json", "docs/research/home_advantage_study_checks.json",
             "docs/research/home_advantage_study.md")
  skip_if_not(all(file.exists(files)), "study outputs not present")
  rscript <- file.path(R.home("bin"), "Rscript")
  td <- file.path(tempdir(), "ha307"); unlink(td, recursive = TRUE)
  for (f in files) { dir.create(dirname(file.path(td, f)), recursive = TRUE, showWarnings = FALSE); file.copy(f, file.path(td, f)) }
  run <- function() system2(rscript, c("--vanilla", "tools/home_advantage_render.R", "--check"), stdout = FALSE, stderr = FALSE)
  old <- setwd(td); on.exit(setwd(old), add = TRUE)
  expect_equal(run(), 0L)
  md <- readLines("docs/research/home_advantage_study.md", warn = FALSE)
  i <- grep("[0-9]\\.[0-9]%", md)[1]
  md[i] <- sub("([0-9])\\.([0-9])%", "\\1.\\2\\2%", md[i])
  writeLines(md, "docs/research/home_advantage_study.md")
  expect_false(run() == 0L)
})

test_that("season sets and grids match the frozen rules", {
  expect_identical(HA_FIT_SEASONS, c(2012:2019, 2021:2023))
  expect_identical(HA_HOLDOUT_SEASONS, 2024:2026)
  expect_identical(HA_TUNE_SEASONS, c(2014:2019, 2021:2023))
  expect_identical(HA_HALFLIFE_GRID, c(250, 500, 1000, 2500, 5000, 10000, Inf))
  expect_identical(HA_SPLIT_HALF_N_GRID, c(10, 15, 20, 25, 30, 35, 40))
  expect_identical(HA_INGEST_SEASONS, c(2024L, 2026L))
  expect_length(intersect(HA_FIT_SEASONS, HA_HOLDOUT_SEASONS), 0)
  expect_true(all(HA_TUNE_SEASONS %in% HA_FIT_SEASONS))
})

test_that("holdout seasons cannot reach the half-life tuning", {
  g <- data.frame(season = c(2022L, 2023L, 2024L), date = as.Date(c("2022-05-01", "2023-05-01", "2024-05-01")),
                  home_won = c(1L, 0L, 1L), extra = 1)
  expect_error(ha_tune_input(g, HA_TUNE_SEASONS), "holdout season")
  expect_error(ha_tune_input(g[1:2, ], c(HA_TUNE_SEASONS, 2025L)), "holdout season")
  ok <- ha_tune_input(g[2:1, ], HA_TUNE_SEASONS)
  expect_identical(names(ok), c("season", "date", "home_won"))
  expect_identical(ok$season, c(2022L, 2023L))
  # the study's fit stage routes its tuning games through this guard
  src <- readLines("tools/home_advantage_study.R")
  expect_true(any(grepl("tune_g <- ha_tune_input(M, TUNE, HOLD)", src, fixed = TRUE)))
  expect_false(any(grepl("ha_tune_halflife(HG", src, fixed = TRUE)))
})

test_that("an implausible detectable size stops the render (unit double-scaling)", {
  bad <- "That interval is about +/-108.0 points wide; a smaller gap would not show."
  expect_identical(ha_implausible_sizes(bad), "+/-108.0 points")
  expect_length(ha_implausible_sizes("reach +/-1.7 points (by home team-season, the widest block)"), 0)
  expect_length(ha_implausible_sizes(c("+/-1.1 points", "+/-184.9 points")), 1)
  # the committed write-up passes
  expect_length(ha_implausible_sizes(readLines("docs/research/home_advantage_study.md", warn = FALSE)), 0)
})

test_that("the per-game table is neither tracked nor committable (owner: keep it out of the repo)", {
  git <- Sys.which("git")
  skip_if(!nzchar(git), "git not available")
  skip_if(system2(git, c("rev-parse", "--is-inside-work-tree"), stdout = FALSE, stderr = FALSE) != 0, "not a git checkout")
  for (f in c("docs/research/home_advantage_study_games.csv", "cache/home_advantage/home_advantage_study_games.csv")) {
    tracked <- system2(git, c("ls-files", "--error-unmatch", f), stdout = FALSE, stderr = FALSE) == 0
    ignored <- system2(git, c("check-ignore", "-q", "--no-index", f), stdout = FALSE, stderr = FALSE) == 0
    expect_false(tracked, info = f)
    expect_true(ignored, info = f)
  }
  # the study writes it only under the git-ignored cache
  src <- readLines("tools/home_advantage_study.R", warn = FALSE)
  expect_true(any(grepl('^OUT_CSV <- "cache/home_advantage/home_advantage_study_games.csv"', src)))
})

test_that("tracked study files hold counts, not per-game rows (owner: counts only)", {
  git <- Sys.which("git")
  skip_if(!nzchar(git), "git not available")
  skip_if(system2(git, c("rev-parse", "--is-inside-work-tree"), stdout = FALSE, stderr = FALSE) != 0, "not a git checkout")
  tracked <- system2(git, c("ls-files", "docs/research/home_advantage_study*", "tools/home_advantage_*"), stdout = TRUE)
  expect_true(length(tracked) > 0)
  for (f in tracked) {
    x <- readLines(f, warn = FALSE)
    # a game id field or value (MLB game ids are 6-digit numbers keyed game_pk / game_id)
    expect_false(any(grepl('"game_(pk|id)"\\s*:', x)), info = f)
    # a dated per-game row: a date followed by "<team> at <team>" or a list item that starts with a date
    expect_false(any(grepl("[0-9]{4}-[0-9]{2}-[0-9]{2}[^T0-9].{0,40}\\b at \\b", x) & !grepl("{{", x, fixed = TRUE)), info = f)
    expect_false(any(grepl("^\\s*- [0-9]{4}-[0-9]{2}-[0-9]{2}:", x)), info = f)
    if (grepl("\\.json$", f)) {
      j <- jsonlite::fromJSON(f, simplifyVector = FALSE)
      flat <- names(unlist(j))
      # per-game fields (relocated team-seasons carry home_name and stay: they are team-season rows)
      expect_false(any(grepl("(^|\\.)(official_date|away_name|away_score|home_score)$", flat)), info = f)
    }
  }
})

test_that("a fit-stage run never overwrites committed holdout results", {
  td <- tempfile("ha307fit"); dir.create(td)
  committed <- file.path(td, "results.json"); cache <- file.path(td, "cache", "fit.json")
  expect_identical(ha_fit_output_path(committed, cache), committed)          # no file yet: write it
  writeLines('{"settings": {"stage": "fit"}}', committed)
  expect_identical(ha_fit_output_path(committed, cache), committed)          # fit file: overwrite is fine
  writeLines('{"settings": {"stage": "holdout"}, "part4": {}}', committed)
  expect_identical(ha_fit_output_path(committed, cache), cache)              # holdout file: leave it alone
  # the study's fit stage writes through that path
  src <- readLines("tools/home_advantage_study.R", warn = FALSE)
  expect_true(any(grepl("fit_json <- ha_fit_output_path(OUT_JSON)", src, fixed = TRUE)))
})
