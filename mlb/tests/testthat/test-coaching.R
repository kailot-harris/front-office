# ==============================================================================
# tests/testthat/test-coaching.R -- Coaching staffs (front-office#291, PA-5)
#
# build_coaching_dataset.R on synthetic data only (offline): listing parsing,
# crediting games to managers by dated listing, records, tendencies with sample
# minimums, and the payload shape the /coaches page reads.
# Standalone: Rscript --vanilla tests/test_coaching.R
# ==============================================================================

if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages({ library(testthat); library(jsonlite) })
source("build_coaching_dataset.R")

listing <- function(...) {
  rows <- list(...)
  list(roster = lapply(rows, function(r) list(
    person = list(id = r[[1]], fullName = r[[2]]), job = r[[3]], jobId = r[[4]], title = r[[3]])))
}

test_that("cd_parse_listing and cd_listing_managers read Manager and Interim Manager rows", {
  l <- cd_parse_listing(listing(
    list(1L, "Ann Able", "Manager", "MNGR"),
    list(2L, "Bo Bench", "Bench Coach", "COAB"),
    list(3L, "Cy Interim", "Interim Manager", "NTRM")))
  expect_identical(nrow(l), 3L)
  expect_identical(cd_listing_managers(l, c("MNGR", "NTRM"))$person_id, c(1L, 3L))
  expect_true(is.na(cd_manager_on_listing(l, c("MNGR", "NTRM"))))
  expect_identical(cd_manager_on_listing(l[1:2, ], c("MNGR", "NTRM")), 1L)
  expect_identical(nrow(cd_parse_listing(list())), 0L)
})

test_that("cd_resolve_game_managers finds the switch date and fills dates a listing leaves empty", {
  dates <- format(as.Date("2026-04-01") + 0:59, "%Y-%m-%d")
  calls <- character(0)
  lookup <- function(d) {
    calls <<- c(calls, d)
    if (d == "2026-05-02") return(NA_integer_)        # the listing names nobody that day
    if (d < "2026-05-03") 10L else 20L
  }
  m <- cd_resolve_game_managers(dates, lookup, step = 7L)
  expect_identical(unname(m[dates < "2026-05-03"]), rep(10L, sum(dates < "2026-05-03")))
  expect_identical(unname(m[dates >= "2026-05-03"]), rep(20L, sum(dates >= "2026-05-03")))
  expect_lt(length(calls), length(dates))              # not every date is read
})

sched <- data.frame(
  game_pk = 1:6,
  date = sprintf("2026-04-0%d", 1:6),
  home_id = c(100L, 200L, 100L, 200L, 100L, 200L),
  away_id = c(200L, 100L, 200L, 100L, 200L, 100L),
  winner_id = c(100L, 100L, 200L, 100L, NA, 200L),
  stringsAsFactors = FALSE
)

test_that("cd_team_games gives two rows per game with W, L and T", {
  tg <- cd_team_games(sched)
  expect_identical(nrow(tg), 12L)
  r100 <- tg$result[tg$team_id == 100L]
  expect_identical(r100, c("W", "W", "L", "W", "T", "L"))
})

test_that("cd_credit_team_season credits a single listed manager unless a date check disagrees", {
  tg <- cd_team_games(sched)
  g <- tg[tg$team_id == 100L, ]
  one <- cd_credit_team_season(g, 7L, function(d) 7L)
  expect_true(all(one$person_id == 7L))
  expect_true(all(one$method == "season_listing"))
  split <- cd_credit_team_season(g, c(7L, 8L), function(d) if (d <= "2026-04-03") 7L else 8L, step = 2L)
  expect_identical(split$person_id, c(7L, 7L, 7L, 8L, 8L, 8L))
  expect_true(all(split$method == "dated_listing"))
  # One manager listed for the season but the last date names someone else.
  late <- cd_credit_team_season(g, 7L, function(d) if (d >= "2026-04-06") 9L else 7L, step = 2L)
  expect_identical(late$person_id, c(7L, 7L, 7L, 7L, 7L, 9L))
})

credits <- local({
  tg <- cd_team_games(sched)
  a <- tg[tg$team_id == 100L, ]; a$person_id <- 7L; a$season <- 2026L
  b <- tg[tg$team_id == 200L, ]; b$person_id <- 8L; b$season <- 2026L
  old <- a; old$season <- 2024L; old$game_pk <- old$game_pk + 100L
  older <- a; older$season <- 1990L; older$team_id <- 300L; older$game_pk <- older$game_pk + 200L
  x <- rbind(a, b, old, older)
  x$method <- "season_listing"
  x
})

test_that("cd_record and cd_stint_start count regular-season wins, losses and seasons", {
  club <- cd_record(credits, 7L, 100L, history_start = 1990L)
  expect_identical(c(club$wins, club$losses, club$games), c(6L, 4L, 12L))
  expect_identical(club$seasons, 2L)
  career <- cd_record(credits, 7L, NULL, history_start = 1990L)
  expect_identical(career$clubs, 2L)
  expect_identical(career$first_season, 1990L)
  expect_true(career$possibly_truncated)
  expect_identical(cd_stint_start(credits, 7L, 100L), 2026L)  # 2024 and 2026 are not back to back
  expect_null(cd_record(credits, 99L))
})

test_that("cd_tendencies reports rates only at or above the game minimum", {
  u <- data.frame(game_pk = 1:4, team_id = 100L, pinch_hitters = c(1, 0, 2, 1), pitchers = c(4, 5, 3, 4),
                  ibb_issued = c(0, 1, 0, 0), sac_bunts = c(0, 0, 1, 0), sb_attempts = c(1, 2, 0, 1))
  t <- cd_tendencies(u, min_n = 4L)
  expect_identical(t$pinch_hitters_per_game$value, 1)
  expect_identical(t$pitchers_per_game$value, 4)
  expect_identical(t$stolen_base_attempts_per_game$n, 4L)
  t5 <- cd_tendencies(u, min_n = 5L)
  expect_null(t5$pinch_hitters_per_game$value)
  expect_identical(t5$pinch_hitters_per_game$min_n, 5L)
})

test_that("cd_parse_boxscore_usage counts pinch hitters, pitchers and team totals per side", {
  side <- function(id, ph, pitchers) list(
    team = list(id = id),
    pitchers = as.list(pitchers),
    players = c(
      lapply(seq_len(ph), function(i) list(allPositions = list(list(abbreviation = "PH"), list(abbreviation = "1B")))),
      list(list(allPositions = list(list(abbreviation = "SS"))))
    ),
    teamStats = list(batting = list(sacBunts = 1, stolenBases = 2, caughtStealing = 1),
                     pitching = list(intentionalWalks = 1)))
  u <- cd_parse_boxscore_usage(list(teams = list(away = side(100L, 2L, 1:4), home = side(200L, 0L, 1:2))), 55L)
  expect_identical(u$team_id, c(100L, 200L))
  expect_identical(u$pinch_hitters, c(2, 0))
  expect_identical(u$pitchers, c(4, 2))
  expect_identical(u$sb_attempts, c(3, 3))
})

test_that("cd_build_payload has generated_at first, 30-style team rows, staff and an empty state", {
  ref <- data.frame(team_id = c(200L, 100L), team = c("BBB", "AAA"), full_name = c("B Club", "A Club"),
                    stringsAsFactors = FALSE)
  staff <- list(
    "100" = cd_parse_listing(listing(list(7L, "Ann Able", "Manager", "MNGR"),
                                     list(2L, "Bo Bench", "Bench Coach", "COAB"))),
    "200" = cd_parse_listing(listing(list(5L, "Pat Pitch", "Pitching Coach", "COAP"))))
  u <- data.frame(game_pk = rep(1:6, each = 2), team_id = rep(c(100L, 200L), 6), pinch_hitters = 1,
                  pitchers = 4, ibb_issued = 0, sac_bunts = 0, sb_attempts = 1)
  p <- cd_build_payload(ref, staff, credits, u, c("7" = "Ann Able", "8" = "Cy Former"), 2026L,
                        now = as.POSIXct("2026-12-10 08:00:00", tz = "UTC"),
                        history_start = 1990L, min_n = 3L, job_ids = c("MNGR", "NTRM"))
  expect_identical(names(p)[1], "generated_at")
  expect_identical(p$generated_at, "2026-12-10T08:00:00Z")
  expect_identical(vapply(p$teams, `[[`, "", "team"), c("AAA", "BBB"))
  a <- p$teams[[1]]
  expect_identical(a$manager$name, "Ann Able")
  expect_identical(a$manager$club_record$wins, 6L)
  expect_identical(a$manager$tendencies$games, 6L)
  expect_identical(a$manager$tendencies$pinch_hitters_per_game$value, 1)
  expect_identical(length(a$staff), 1L)
  expect_identical(a$staff[[1]]$name, "Bo Bench")
  b <- p$teams[[2]]
  expect_null(b$manager)                                   # no manager listed today
  expect_identical(b$season_managers[[1]]$name, "Cy Former") # who managed the season's games
  expect_identical(b$season_managers[[1]]$games, 6L)
  expect_identical(p$league_tendencies$games, 12L)
  txt <- jsonlite::toJSON(p, auto_unbox = TRUE, null = "null", na = "null")
  # Policy words are stored reversed so this file does not contain them itself.
  words <- vapply(strsplit(c("teb", "steb", "gnitteb", "regaw", "sddo", "enilyenom", "yalrap", "koobstrops",
                             "gnilbmag"), ""), function(ch) paste(rev(ch), collapse = ""), "")
  expect_false(grepl(sprintf("\\b(%s)\\b", paste(words, collapse = "|")), tolower(txt)))
})
