# ==============================================================================
# The side-by-side run's in-season ratings arm (NBA_analytics#637): off unless
# asked for, priced like the normal forecast, blank whenever it cannot be trusted.
#   Rscript tests/test_shadow_in_season_ratings.R
# ==============================================================================
suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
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
utc <- function(x) as.POSIXct(x, tz = "UTC")
Sys.unsetenv("NBA_SHADOW_IN_SEASON_RATINGS")
lib <- new.env(parent = globalenv()); sys.source(file.path(ROOT, "tools/shadow_forecast_lib.R"), envir = lib)
sh <- new.env(parent = globalenv()); sys.source(file.path(ROOT, "tools/shadow_daily_forecast.R"), envir = sh)
rp <- new.env(parent = globalenv()); sys.source(file.path(ROOT, "tools/shadow_daily_report.R"), envir = rp)

# --- a four-team league ---
teams <- c("Celtics", "Knicks", "Heat", "Lakers"); code <- c("BOS", "NYK", "MIA", "LAL")
W <- c(bottom_up = .35, rapm = .25, shot_fatigue = .20, embeddings = .20)
M <- cbind(bottom_up = c(4, 1, -2, -3), rapm = c(3, 2, -1, -4), shot_fatigue = c(5, 0, -2, -3), embeddings = c(4, 2, -3, -3)); rownames(M) <- teams
as_ratings <- function(M) {
  e <- c(M %*% W); two <- function(v) c(setNames(v, teams), setNames(v, code))
  c(list(rating = two(round(e, 2)), sd = two(round(sqrt(c((M - e)^2 %*% W)), 2))), lapply(as.data.frame(M), two), list(abbr = c(setNames(code, teams), setNames(code, code)), n = 4L))
}
R0 <- as_ratings(M)
old <- setNames(M[, "bottom_up"], teams); new <- setNames(c(1, 4, -1, -4), teams)

# --- the blend ---
ok("the arm's column is in games.csv", "shadow_ratings_prob" %in% lib$SHADOW_GAME_COLS)
ok("no change in player ratings gives back the published ratings", { z <- lib$shadow_reblend_ratings(R0, old, old, W); isTRUE(z$ok) && isTRUE(all.equal(z$ratings, R0)) })
ok("the change moves the box-score rating and the two built on it, not the possession rating", {
  z <- lib$shadow_reblend_ratings(R0, old, new, W); N <- M; for (k in c(1, 3, 4)) { v <- M[, k] + new - old; N[, k] <- round(v - mean(v), 2) }
  isTRUE(z$ok) && isTRUE(all.equal(z$ratings, as_ratings(N))) && identical(z$ratings$rapm, R0$rapm) })
ok("ratings that do not match the published ones are refused", { z <- lib$shadow_reblend_ratings(R0, old + c(.5, -.5, 0, 0), new, W); !z$ok && grepl("do not match", z$reason) })
ok("a missing team is refused", !lib$shadow_reblend_ratings(R0, old[-1], new[-1], W)$ok)

# --- a whole run on a small cache ---
cache <- tempfile("isr-cache"); dir.create(cache); set.seed(637)
bu <- sh$.sh_load_bu(ROOT, cache); SE <- bu$CURRENT_SEASON
box <- function(season, days, first, form) bind_rows(lapply(seq_len(days), function(g) { m <- round(runif(40, 15, 36)); t <- rep(1:4, each = 10); r <- function(x) as.integer(rpois(40, x * m / 36))
  data.frame(game_id = as.integer(season * 1000 + g * 2 + (t > 2)), season = as.integer(season), season_type = 2L, game_date = as.Date(first) + g, athlete_id = 1:40, athlete_display_name = paste("Player", 1:40),
    team_abbreviation = c("BOS", "NY", "MIA", "LAL")[t], opponent_team_abbreviation = c("NY", "BOS", "LAL", "MIA")[t], minutes = m, points = r(16 + form[t]), rebounds = r(6), assists = r(4), steals = r(1), blocks = r(1), turnovers = r(2),
    plus_minus = sprintf("%+d", round(rnorm(40, form[t], 5)))) }))
saveRDS(bind_rows(box(SE - 2, 30, "2024-11-01", c(6, 0, 0, -6)), box(SE - 1, 30, "2025-11-01", c(6, 0, 0, -6))), file.path(cache, "player_box_scores_cache.rds"))
saveRDS(box(SE, 40, "2026-11-20", c(-6, 6, 0, 0)), file.path(cache, sprintf("nba_player_box_%d.rds", SE)))
rosters <- tibble(team_name = rep(teams, each = 10), player_id = 1:40, player_name = paste("Player", 1:40), position = "G"); saveRDS(rosters, file.path(cache, "active_rosters_cache.rds"))
P <- bu$get_player_bpm_ratings(); raw <- vapply(teams, function(t) bu$compute_team_live_rating(t, rosters, P)$net_rating, 0); M2 <- M; M2[, 1] <- round(raw - mean(raw), 2); ratings <- as_ratings(M2)
spine <- data.frame(game_id = c("1", "2"), game_date = as.Date("2027-01-04"), start_date = c("2027-01-05T00:30Z", "2027-01-05T01:30Z"), home_short_display_name = c("Knicks", "Heat"), away_short_display_name = c("Celtics", "Lakers"),
  home_abbreviation = c("NY", "MIA"), away_abbreviation = c("BOS", "LAL"), status_type_completed = FALSE, home_winner = NA, stringsAsFactors = FALSE)
now <- utc("2027-01-04 15:00:00")
run <- function(...) { d <- tempfile("isr-shadow"); x <- sh$shadow_run(ROOT, now = now, dir = d, cache = cache, spine = spine, ratings = ratings, ratings_mtime = now - 3600, ...); list(dir = d, rec = x$record, games = lib$read_shadow_games(d)) }
off <- run()
ok("off unless asked for: the column is blank and the record says so", all(is.na(off$games$shadow_ratings_prob)) && all(!is.na(off$games$shadow_prob)) && !off$rec$ratings_arm_ok && grepl("not switched on", off$rec$ratings_arm_reason))
Sys.setenv(NBA_SHADOW_IN_SEASON_RATINGS = "1"); on <- run()
ok("asked for: every game gets both forecasts", isTRUE(on$rec$ratings_arm_ok) && all(!is.na(on$games$shadow_ratings_prob)))
ok("the normal forecast is untouched by the arm", identical(on$games$shadow_prob, off$games$shadow_prob))
ok("Knicks at home to Boston look better once this season counts", as.numeric(on$games$shadow_ratings_prob[1]) > as.numeric(on$games$shadow_prob[1]))
bad <- ratings; bad$bottom_up <- bad$bottom_up + rep(c(1, -1, 0, 0), 2)
r_bad <- local({ d <- tempfile("isr-shadow"); x <- sh$shadow_run(ROOT, now = now, dir = d, cache = cache, spine = spine, ratings = bad, ratings_mtime = now - 3600); list(rec = x$record, g = lib$read_shadow_games(d)) })
ok("a mismatch leaves the arm blank and still records the day", !r_bad$rec$ratings_arm_ok && all(is.na(r_bad$g$shadow_ratings_prob)) && all(!is.na(r_bad$g$shadow_prob)))
file.rename(file.path(cache, sprintf("nba_player_box_%d.rds", SE)), file.path(cache, "away.rds")); gone <- run()
ok("a missing box-score file leaves the arm blank, with the reason", !gone$rec$ratings_arm_ok && grepl("missing", gone$rec$ratings_arm_reason, ignore.case = TRUE) && all(!is.na(gone$games$shadow_prob)))
Sys.unsetenv("NBA_SHADOW_IN_SEASON_RATINGS")
file.rename(file.path(cache, "away.rds"), file.path(cache, sprintf("nba_player_box_%d.rds", SE)))
ok("once the fix is live the arm stays blank, so the change is never added twice", {
  live <- sh$.sh_load_bu(ROOT, cache); live$NBA_IN_SEASON_RATINGS_ENABLED <- TRUE; d <- as.Date("2027-01-20")
  z <- sh$.sh_ratings_arm(live, lib, ratings, d, W, asked = TRUE); !z$ok && grepl("already live", z$reason) })

# --- the comparison ---
G <- data.frame(shadow_logged_at = rep("2027-01-04T15:00:00Z", 24), shadow_prob = as.character(rep(c(.6, .4), 12)), shadow_ratings_prob = as.character(rep(c(.7, .35), 12)), home_won = rep(c("TRUE", "FALSE", "TRUE"), 8), stringsAsFactors = FALSE)
ok("the comparison matches a hand calculation", { z <- lib$shadow_compare_ratings(G, n_boot = 200L); y <- G$home_won == "TRUE"; l <- function(p) { p <- as.numeric(p); -mean(ifelse(y, log(p), log(1 - p))) }
  z$ready && z$n == 24L && abs(z$logloss_diff - (l(G$shadow_ratings_prob) - l(G$shadow_prob))) < 1e-12 && length(z$logloss_diff_ci) == 2 })
ok("under 20 finished games it reports a count only", { z <- lib$shadow_compare_ratings(G[1:19, ]); !z$ready && z$n == 19L && is.null(z$logloss_diff) })
ok("games without the arm are not counted", { g <- G; g$shadow_ratings_prob[1:3] <- NA; lib$shadow_compare_ratings(g, n_boot = 50L)$n == 21L })
rep_text <- function(d) paste(capture.output(rp$shadow_report(ROOT, dir = d, now = now)), collapse = "\n")
ok("the report mentions the arm only when it has run", grepl("this season's games in the player ratings", rep_text(on$dir), ignore.case = TRUE) && !grepl("this season's games in the player ratings", rep_text(off$dir), ignore.case = TRUE))

cat(sprintf("\n%d checks, %d failed\n", n, fails)); if (fails) quit(status = 1)
