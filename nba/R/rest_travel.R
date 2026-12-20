# ==============================================================================
# R/rest_travel.R - schedule features for the rest-and-travel study
# (NBA_analytics#570; skill stat-study v1.2). Research helpers only: nothing in
# the pipeline or the site sources this file.
#
# Every feature uses the game's own date and venue and the team's EARLIER games
# only (dates and venues, never results), so each is known before the game.
#
#   rt_team_schedule()  per team-game: previous game, rest days, back-to-back,
#                       third game in four nights, road-trip / home-stand index.
#   rt_add_travel()     per team-game: miles and time zones since the previous
#                       venue, and production's travel-and-rest drag, all from
#                       an arena table (production's ARENA_DB).
#   rt_prod_drag()      production's calculate_travel_fatigue() formula,
#                       vectorised (fatigue_travel_engine.R; constants below).
#   rt_game_features()  the two sides joined into one row per game.
#   rt_haversine()      great-circle miles, production's formula and radius.
#   rt_boot_means()     cluster (game or date) bootstrap of column means.
#   rt_boot_coef()      cluster bootstrap of least-squares coefficients.
# ==============================================================================

# Production's constants, copied from fatigue_travel_engine.R::calculate_travel_fatigue()
# (read 2026-12-18 at edb38ab3). Units: points of margin.
RT_PROD <- list(per_1000_miles = 0.40, east_per_hour = 0.35, west_per_hour = 0.15,
                altitude_b2b = 2.1, altitude_rested = 1.2, b2b = 1.85,
                altitude_dest_min_ft = 4000, altitude_orig_max_ft = 2000, earth_radius_miles = 3958.8)

rt_haversine <- function(lat1, lon1, lat2, lon2, r = RT_PROD$earth_radius_miles) {
  p1 <- lat1 * pi / 180; p2 <- lat2 * pi / 180
  dp <- (lat2 - lat1) * pi / 180; dl <- (lon2 - lon1) * pi / 180
  a <- sin(dp / 2)^2 + cos(p1) * cos(p2) * sin(dl / 2)^2
  r * 2 * atan2(sqrt(a), sqrt(1 - a))
}

# games: data.frame(season, game_id, game_date (Date), home, away[, season_type]).
# Returns one row per team-game, ordered by season, team, date. `venue` is the home
# team's code (no neutral-site information is available for past seasons).
rt_team_schedule <- function(games) {
  need <- c("season", "game_id", "game_date", "home", "away")
  miss <- setdiff(need, names(games))
  if (length(miss)) stop("rt_team_schedule: missing ", paste(miss, collapse = ", "))
  if (!inherits(games$game_date, "Date")) stop("rt_team_schedule: game_date must be a Date")
  if (anyNA(games[, need])) stop("rt_team_schedule: missing values in ", paste(need, collapse = ", "))
  if (anyDuplicated(games$game_id)) stop("rt_team_schedule: duplicated game_id")
  ts <- rbind(data.frame(season = games$season, game_id = games$game_id, game_date = games$game_date,
                         team = games$home, opp = games$away, is_home = TRUE, venue = games$home,
                         stringsAsFactors = FALSE),
              data.frame(season = games$season, game_id = games$game_id, game_date = games$game_date,
                         team = games$away, opp = games$home, is_home = FALSE, venue = games$home,
                         stringsAsFactors = FALSE))
  ts <- ts[order(ts$season, ts$team, ts$game_date, ts$game_id), , drop = FALSE]
  rownames(ts) <- NULL
  key <- paste(ts$season, ts$team)
  if (anyDuplicated(paste(key, ts$game_date))) stop("rt_team_schedule: a team has two games on one date")
  n <- nrow(ts)
  first <- c(TRUE, key[-1] != key[-n])
  ts$prev_date <- c(as.Date(NA), ts$game_date[-n]); ts$prev_date[first] <- NA
  ts$prev_venue <- c(NA_character_, ts$venue[-n]); ts$prev_venue[first] <- NA
  ts$prev_home <- c(NA, ts$is_home[-n]); ts$prev_home[first] <- NA
  ts$gap <- as.numeric(ts$game_date - ts$prev_date)
  ts$rest <- ts$gap - 1                                  # days without a game between the two
  ts$b2b <- !is.na(ts$rest) & ts$rest == 0
  # third game in four nights: this game and at least two earlier games in the window [d - 3, d]
  d2 <- c(as.Date(NA), as.Date(NA), ts$game_date[-c(n - 1, n)])
  same2 <- c(FALSE, FALSE, key[-c(n - 1, n)] == key[-c(1, 2)])
  ts$three_in_four <- same2 & !is.na(d2) & as.numeric(ts$game_date - d2) <= 3
  # game number in the current road trip (away) or home stand (home), this game included
  run <- integer(n)
  for (i in seq_len(n)) run[i] <- if (first[i] || ts$is_home[i] != ts$is_home[i - 1]) 1L else run[i - 1] + 1L
  ts$run_index <- run
  ts$first_game <- first
  ts
}

# Production's drag (points) for one side, vectorised. `rest` = production's days_rest
# (max(0, round(gap) - 1)); `has_prev` FALSE gives 0, as production does for a team's
# first game in its spine.
rt_prod_drag <- function(miles, tz_shift, dest_alt, orig_alt, rest, has_prev = TRUE, k = RT_PROD) {
  circ <- ifelse(tz_shift > 0, tz_shift * k$east_per_hour, abs(tz_shift) * k$west_per_hour)
  alt <- ifelse(dest_alt >= k$altitude_dest_min_ft & orig_alt < k$altitude_orig_max_ft,
                ifelse(rest == 0, k$altitude_b2b, k$altitude_rested), 0)
  dist <- (miles / 1000) * k$per_1000_miles
  b2b <- ifelse(rest == 0, k$b2b, 0)
  out <- round(dist + circ + alt + b2b, 2)
  out[!has_prev] <- 0
  out
}

# arena: data.frame(team, lat, lon, timezone_offset, altitude_ft); `code_map` turns
# schedule codes into arena codes (production's arena_code()). Adds per side: miles,
# tz_shift (destination minus origin offset; positive = travelled east), altitude
# components and production's drag. Codes absent from the arena table give NA.
rt_add_travel <- function(ts, arena, code_map = identity) {
  v <- match(code_map(ts$venue), arena$team)
  o <- match(code_map(ts$prev_venue), arena$team)
  has_prev <- !ts$first_game
  ts$arena_known <- !is.na(v) & (!has_prev | !is.na(o))
  ts$miles <- ifelse(has_prev, rt_haversine(arena$lat[o], arena$lon[o], arena$lat[v], arena$lon[v]), 0)
  ts$tz_shift <- ifelse(has_prev, arena$timezone_offset[v] - arena$timezone_offset[o], 0)
  ts$tz_east <- pmax(ts$tz_shift, 0); ts$tz_west <- pmax(-ts$tz_shift, 0)
  prest <- ifelse(has_prev, pmax(0, round(ts$gap) - 1), 1)
  hi <- has_prev & arena$altitude_ft[v] >= RT_PROD$altitude_dest_min_ft & arena$altitude_ft[o] < RT_PROD$altitude_orig_max_ft
  hi[is.na(hi)] <- FALSE
  ts$alt_b2b <- hi & prest == 0
  ts$alt_rested <- hi & prest > 0
  ts$prod_rest <- prest
  ts$prod_drag <- rt_prod_drag(ts$miles, ts$tz_shift, arena$altitude_ft[v],
                               ifelse(has_prev, arena$altitude_ft[o], 0), prest, has_prev)
  ts$prod_drag[!ts$arena_known] <- NA
  for (cl in c("miles", "tz_shift", "tz_east", "tz_west")) ts[[cl]][!ts$arena_known] <- NA
  ts
}

# One row per game: every per-side column `x` becomes `h_x` and `a_x`.
rt_game_features <- function(ts, cols) {
  h <- ts[ts$is_home, c("game_id", cols), drop = FALSE]
  a <- ts[!ts$is_home, c("game_id", cols), drop = FALSE]
  names(h)[-1] <- paste0("h_", cols); names(a)[-1] <- paste0("a_", cols)
  out <- merge(h, a, by = "game_id", sort = FALSE)
  if (nrow(out) != nrow(h) || nrow(out) != nrow(a)) stop("rt_game_features: home and away rows do not pair")
  out
}

# Cluster bootstrap of column means. M: rows x stats matrix (rows = games), cluster:
# the resampled unit (game id, or date). Clusters are drawn with replacement; a mean
# is the weighted total over the drawn clusters divided by their row count.
rt_boot_means <- function(M, cluster, n_boot, seed = NULL) {
  if (!is.null(seed)) set.seed(seed)
  M <- as.matrix(M)
  cl <- as.integer(factor(cluster))
  S <- rowsum(M, cl, reorder = TRUE); cnt <- as.vector(rowsum(rep(1, nrow(M)), cl, reorder = TRUE))
  nc <- nrow(S)
  out <- matrix(NA_real_, n_boot, ncol(M), dimnames = list(NULL, colnames(M)))
  for (b in seq_len(n_boot)) {
    w <- tabulate(sample.int(nc, nc, TRUE), nc)
    out[b, ] <- as.vector(crossprod(w, S)) / sum(w * cnt)
  }
  out
}

# Cluster bootstrap of least-squares coefficients: y ~ X (X already holds the intercept).
rt_boot_coef <- function(X, y, cluster, n_boot, seed = NULL) {
  if (!is.null(seed)) set.seed(seed)
  X <- as.matrix(X)
  cl <- as.integer(factor(cluster)); nc <- max(cl)
  out <- matrix(NA_real_, n_boot, ncol(X), dimnames = list(NULL, colnames(X)))
  for (b in seq_len(n_boot)) {
    w <- tabulate(sample.int(nc, nc, TRUE), nc)[cl]
    out[b, ] <- stats::lm.wfit(X, y, w)$coefficients
  }
  out
}

rt_q95 <- function(x) { x <- x[is.finite(x)]; if (length(x) < 10) c(NA_real_, NA_real_) else unname(quantile(x, c(.025, .975))) }
