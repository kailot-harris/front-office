# ==============================================================================
# In-season player ratings (NBA_analytics#637): this season's games in the
# player ratings, switched off by default.
#   Rscript tests/test_in_season_ratings.R
# Synthetic box scores only; reads no cache and writes only to a temp folder.
# ==============================================================================
suppressPackageStartupMessages(library(dplyr))
ROOT <- local({
  a <- commandArgs(trailingOnly = FALSE); f <- sub("^--file=", "", a[grepl("^--file=", a)])
  normalizePath(file.path(if (length(f) == 1L) dirname(normalizePath(f)) else getwd(), ".."), winslash = "/")
})
fails <- 0L; n <- 0L
ok <- function(what, cond) {
  n <<- n + 1L; good <- isTRUE(tryCatch(cond, error = function(e) { cat("   error:", conditionMessage(e), "\n"); FALSE }))
  if (!good) fails <<- fails + 1L
  cat(if (good) "[ok]  " else "[FAIL]", what, "\n")
}
err <- function(expr) tryCatch({ force(expr); "" }, error = function(e) conditionMessage(e))

Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
bu <- new.env(parent = globalenv()); source(file.path(ROOT, "roster_bottom_up_engine.R"), local = bu)
SE <- bu$CURRENT_SEASON
TMP <- tempfile("isr"); dir.create(TMP); bu$CACHE_DIR <- TMP; bu$CACHE_PLAYER_BOX <- file.path(TMP, "player_box_scores_cache.rds")
SEASON_FILE <- file.path(TMP, sprintf("nba_player_box_%d.rds", SE))

# --- synthetic box scores ---
set.seed(637)
TEAMS <- c("ATL", "BOS", "NY", "LAL")
box <- function(season, days, first, form = rep(0, 40)) {
  bind_rows(lapply(seq_len(days), function(g) {
    m <- pmax(0, round(rnorm(40, 24, 8))); m[sample(40, 3)] <- NA
    r <- function(per36) { x <- rpois(40, pmax(0.1, per36) * ifelse(is.na(m), 0, m) / 36); x[is.na(m)] <- NA; as.integer(x) }
    team <- rep(1:4, each = 10)
    data.frame(game_id = as.integer(season * 1000 + g * 2 + (team > 2)), season = as.integer(season), season_type = 2L,
      game_date = as.Date(first) + g, athlete_id = 1:40, athlete_display_name = paste("Player", 1:40),
      team_abbreviation = TEAMS[team], opponent_team_abbreviation = TEAMS[c(2, 1, 4, 3)][team], minutes = m,
      points = r(12 + (1:40) / 4 + form), rebounds = r(6), assists = r(4), steals = r(1), blocks = r(1), turnovers = r(2),
      plus_minus = ifelse(is.na(m), NA, sprintf("%+d", round(rnorm(40, form, 6)))), stringsAsFactors = FALSE)
  }))
}
past <- bind_rows(lapply(3:1, function(k) box(SE - k, 25, sprintf("%d-11-01", SE - k - 1))))
D <- as.Date(sprintf("%d-12-01", SE - 1))
cur <- box(SE, 40, D - 31, form = rep(c(6, -6), 20))           # some rows fall on or after D
saveRDS(past, bu$CACHE_PLAYER_BOX); saveRDS(cur, SEASON_FILE)
frozen <- new.env(parent = bu); source(file.path(ROOT, "tests/fixtures/get_player_bpm_ratings_pre637.R"), local = frozen)
on <- function(...) bu$get_player_bpm_ratings(in_season = TRUE, as_of = D, ...)
with_season <- function(b, expr) { saveRDS(b, SEASON_FILE); on.exit(saveRDS(cur, SEASON_FILE)); force(expr) }

# --- the switch ---
S <- as.Date("2027-01-15")
ok("the switch is off in config.R", identical(bu$NBA_IN_SEASON_RATINGS_ENABLED, FALSE))
ok("the first possible date is 15 January 2027", identical(bu$NBA_IN_SEASON_RATINGS_START, S))
ok("the weight is the tested one, 12", identical(bu$NBA_IN_SEASON_RATINGS_WEIGHT, 12))
ok("off stays off on any date", !bu$nba_in_season_ratings_active(S + 30))
ok("on does nothing before the first date", !bu$nba_in_season_ratings_active(S - 1, enabled = TRUE))
ok("on works from the first date", bu$nba_in_season_ratings_active(S, enabled = TRUE))
ok("a missing date or setting counts as off", !bu$nba_in_season_ratings_active(as.Date(NA), enabled = TRUE) && !bu$nba_in_season_ratings_active(S, enabled = NA))

# --- off: nothing changes ---
base <- frozen$get_player_bpm_ratings()
ok("off gives exactly the ratings from before the change", identical(bu$get_player_bpm_ratings(), base) && nrow(base) == 40)
ok("off never opens this season's file", { unlink(SEASON_FILE); r <- identical(bu$get_player_bpm_ratings(), base); saveRDS(cur, SEASON_FILE); r })

# --- on: the tested calculation ---
new <- on()
ok("on changes the ratings", !identical(new$bpm, base$bpm))
ok("on equals the old calculation with this season's rows added at weight 12", {
  txt <- paste(deparse(frozen$get_player_bpm_ratings, width.cutoff = 500), collapse = "\n"); old <- "if_else(season >= 2025, 1.5, 1)"
  stopifnot(lengths(regmatches(txt, gregexpr(old, txt, fixed = TRUE))) == 1)
  e <- new.env(parent = bu); e$CACHE_PLAYER_BOX <- tempfile(fileext = ".rds"); saveRDS(bind_rows(past, cur[cur$game_date < D, ]), e$CACHE_PLAYER_BOX)
  ref <- eval(parse(text = sub(old, sprintf("if_else(season >= %d, 12, if_else(season >= 2025, 1.5, 1))", SE), txt, fixed = TRUE))[[1]], e)()
  isTRUE(all.equal(as.data.frame(new), as.data.frame(ref), tolerance = 1e-12)) })
ok("points per 36 minutes and rating for every player match a calculation written separately", {
  x <- rbind(past[names(cur)], cur[cur$game_date < D, ]); x <- x[which(x$minutes > 8), ]
  w <- ifelse(x$season == SE, 12, ifelse(x$season >= 2025, 1.5, 1)); by <- function(v) c(tapply(v, x$athlete_id, sum))
  z <- function(v) { v <- as.numeric(v); by(v * w) / by(x$minutes * w) * 36 }; tm <- by(x$minutes)
  b <- .55 * z(x$points) + .6 * z(x$rebounds) + 1.1 * z(x$assists) + 1.4 * z(x$steals) + 1.2 * z(x$blocks) - 1.25 * z(x$turnovers); p <- z(x$plus_minus)
  r <- setNames(round(pmax(-5, pmin(12, .5 * (b - weighted.mean(b, tm)) + .5 * (p - weighted.mean(p, tm)) * tm / (tm + 500))), 2), names(tm))
  gap <- max(abs(r[as.character(new$athlete_id)] - new$bpm)); if (!isTRUE(gap < 1e-9)) cat("   largest gap:", gap, "\n"); gap < 1e-9 })
ok("a different weight gives different ratings", !identical(on(in_season_weight = 3)$bpm, new$bpm))

# --- only games known before the forecast ---
ok("games on or after the forecast date change nothing", { b <- cur; k <- b$game_date >= D; stopifnot(any(k)); b$points[k] <- 60L; identical(with_season(b, on()), new) })
ok("a game the day before does count", { b <- cur; b$points[b$game_date == D - 1] <- 60L; !identical(with_season(b, on())$bpm, new$bpm) })
ok("preseason and playoff games are left out", { x <- cur[cur$game_date < D, ][1:200, ]; x$points <- 60L; a <- x; a$season_type <- 1L; x$season_type <- 3L; identical(with_season(bind_rows(cur, a, x), on()), new) })
ok("All-Star sides filed as regular season are left out", { x <- cur[cur$game_date < D, ][1:200, ]; x$points <- 60L; x$team_abbreviation <- "STARS"; y <- x; y$team_abbreviation <- "BOS"; y$opponent_team_abbreviation <- "STRIPES"; identical(with_season(bind_rows(cur, x, y), on()), new) })

# --- bad inputs stop the step; the last good ratings stay in place ---
ok("a missing file stops the step", { unlink(SEASON_FILE); m <- err(on()); saveRDS(cur, SEASON_FILE); grepl("missing", m, ignore.case = TRUE) })
ok("an unreadable file stops the step", { writeLines("x", SEASON_FILE); m <- suppressWarnings(err(on())); saveRDS(cur, SEASON_FILE); grepl("cannot be read", m) })
ok("a missing column stops the step", grepl("plus_minus", with_season(cur[setdiff(names(cur), "plus_minus")], err(on()))))
ok("another season's rows stop the step", grepl("season", with_season(box(SE - 1, 2, "2025-11-01"), err(on()))))
ok("a player listed twice in a game stops the step", grepl("twice", with_season(bind_rows(cur, cur[!is.na(cur$minutes) & cur$game_date < D, ][1, ]), err(on()))))
ok("this season already in the past file stops the step (it would count twice)", { saveRDS(bind_rows(past, cur[1:40, ]), bu$CACHE_PLAYER_BOX); m <- err(on()); saveRDS(past, bu$CACHE_PLAYER_BOX); grepl("count twice", m) })
ok("a file more than 10 days behind the forecast date stops the step", grepl("days", err(bu$get_player_bpm_ratings(in_season = TRUE, as_of = max(cur$game_date) + 12))))
ok("before the first game of the season the ratings are the old ones", identical(suppressMessages(bu$get_player_bpm_ratings(in_season = TRUE, as_of = min(cur$game_date))), base))

# --- the freshness check follows the calendar ---
at <- function(d) bu$get_player_bpm_ratings(in_season = TRUE, as_of = as.Date(d))
ok("in the playoffs and summer a file that stopped growing is fine", { a <- at(sprintf("%d-05-20", SE)); b <- at(sprintf("%d-08-01", SE)); identical(a, b) && !identical(a$bpm, base$bpm) })
ok("before the season a missing file means the old ratings, with a message", { unlink(SEASON_FILE); said <- ""; r <- withCallingHandlers(at(sprintf("%d-10-01", SE - 1)), message = function(m) { said <<- conditionMessage(m); invokeRestart("muffleMessage") }); saveRDS(cur, SEASON_FILE); identical(r, base) && nzchar(said) })
ok("no games at all by mid-November stops the step", grepl("days", with_season(cur[0, ], err(at(sprintf("%d-11-15", SE - 1))))))

unlink(TMP, recursive = TRUE)
cat(sprintf("\n%d checks, %d failed\n", n, fails)); if (fails) quit(status = 1)
