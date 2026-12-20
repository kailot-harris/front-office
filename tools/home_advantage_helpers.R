# ==============================================================================
# tools/home_advantage_helpers.R -- MLB-Analytics#307. Research only. Base R
# plus jsonlite. Reusable pieces of tools/home_advantage_study.R, each covered
# by tests/testthat/test-home-advantage-study.R.
#
#   ha_parse_api_schedule()  one season of the MLB Stats API schedule JSON -> games
#   ha_from_ingest()         the cached cache/ingest schedule (baseballr shape) -> games
#   ha_clean()               regular season, final, one row per game, ties out
#   ha_flag_venues()         main venue per home team-season, away-from-park and
#                            relocated flags
#   ha_series_contig()       series by contiguity (second derivation)
#   ha_block_sums()/ha_boot_ratio()/ha_boot_slope()/ha_boot_diff()
#                            block bootstraps on block sums
#   ha_ewma_path()           running home share, updated only after each date
#   ha_tune_halflife()       walk-forward choice of the half-life on fit seasons
#   ha_split_half()          team-season split-half of home minus road win share
#   ha_brier()/ha_logloss()
# ==============================================================================

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

HA_COLS <- c("game_pk", "season", "game_type", "status", "official_date", "game_start",
             "home_id", "away_id", "home_name", "away_name", "home_score", "away_score",
             "venue_id", "venue_name", "is_tie", "double_header", "game_number",
             "scheduled_innings", "home_series_number", "reverse_home_away",
             "innings_played", "home_runs8", "away_runs8", "bottom9_played", "source")

#' Parse one season's schedule response (list from jsonlite, simplifyVector = FALSE).
ha_parse_api_schedule <- function(js, season) {
  rows <- list()
  for (d in js$dates) for (g in d$games) {
    ls <- g$linescore
    inn <- ls$innings %||% list()
    n_inn <- length(inn)
    r8 <- function(side) {
      if (n_inn < 8) return(NA_real_)
      v <- vapply(inn[1:8], function(x) as.numeric(x[[side]]$runs %||% NA), numeric(1))
      if (anyNA(v)) NA_real_ else sum(v)
    }
    b9 <- if (n_inn >= 9) !is.null(inn[[9]]$home$runs) else NA
    rows[[length(rows) + 1L]] <- data.frame(
      game_pk = as.integer(g$gamePk), season = as.integer(season),
      game_type = g$gameType %||% NA_character_,
      status = g$status$detailedState %||% NA_character_,
      official_date = g$officialDate %||% NA_character_,
      game_start = g$gameDate %||% NA_character_,
      home_id = as.integer(g$teams$home$team$id %||% NA), away_id = as.integer(g$teams$away$team$id %||% NA),
      home_name = g$teams$home$team$name %||% NA_character_, away_name = g$teams$away$team$name %||% NA_character_,
      home_score = as.numeric(g$teams$home$score %||% NA), away_score = as.numeric(g$teams$away$score %||% NA),
      venue_id = as.integer(g$venue$id %||% NA), venue_name = g$venue$name %||% NA_character_,
      is_tie = isTRUE(g$isTie), double_header = g$doubleHeader %||% NA_character_,
      game_number = as.integer(g$gameNumber %||% NA),
      scheduled_innings = as.integer(g$scheduledInnings %||% NA),
      home_series_number = as.integer(g$teams$home$seriesNumber %||% NA),
      reverse_home_away = isTRUE(g$reverseHomeAwayStatus),
      innings_played = if (is.null(ls)) NA_integer_ else as.integer(n_inn),
      home_runs8 = r8("home"), away_runs8 = r8("away"), bottom9_played = b9,
      source = "api_fetch", stringsAsFactors = FALSE)
  }
  if (!length(rows)) stop("no games in schedule for season ", season)
  do.call(rbind, rows)
}

#' The cached ingest schedule (baseballr flattening of the same endpoint, no linescore).
ha_from_ingest <- function(x, season) {
  x <- as.data.frame(x, stringsAsFactors = FALSE)
  need <- c("game_pk", "game_type", "status_detailed_state", "official_date", "game_date",
            "teams_home_team_id", "teams_away_team_id", "teams_home_team_name", "teams_away_team_name",
            "teams_home_score", "teams_away_score", "venue_id", "venue_name", "is_tie",
            "double_header", "game_number", "scheduled_innings", "teams_home_series_number",
            "reverse_home_away_status")
  miss <- setdiff(need, names(x))
  if (length(miss)) stop("ingest schedule ", season, " lacks: ", paste(miss, collapse = ", "))
  data.frame(
    game_pk = as.integer(x$game_pk), season = as.integer(season), game_type = x$game_type,
    status = x$status_detailed_state, official_date = x$official_date, game_start = x$game_date,
    home_id = as.integer(x$teams_home_team_id), away_id = as.integer(x$teams_away_team_id),
    home_name = x$teams_home_team_name, away_name = x$teams_away_team_name,
    home_score = as.numeric(x$teams_home_score), away_score = as.numeric(x$teams_away_score),
    venue_id = as.integer(x$venue_id), venue_name = x$venue_name, is_tie = x$is_tie %in% TRUE,
    double_header = x$double_header, game_number = as.integer(x$game_number),
    scheduled_innings = as.integer(x$scheduled_innings),
    home_series_number = as.integer(x$teams_home_series_number),
    reverse_home_away = x$reverse_home_away_status %in% TRUE,
    innings_played = NA_integer_, home_runs8 = NA_real_, away_runs8 = NA_real_, bottom9_played = NA,
    source = "ingest_cache", stringsAsFactors = FALSE)
}

HA_FINAL <- c("Final", "Completed Early", "Game Over")

#' Keep regular-season final games, one row per game_pk; ties out. Returns the
#' kept games and a list of what was dropped and why.
ha_clean <- function(g) {
  if (!all(HA_COLS %in% names(g))) stop("missing columns: ", paste(setdiff(HA_COLS, names(g)), collapse = ", "))
  reg <- g[g$game_type == "R", ]
  fin <- reg[reg$status %in% HA_FINAL & !is.na(reg$home_score) & !is.na(reg$away_score), ]
  not_final <- reg[!(reg$game_pk %in% fin$game_pk), ]
  fin <- fin[order(fin$game_pk, fin$game_start, method = "radix"), ]
  dup <- duplicated(fin$game_pk, fromLast = TRUE)          # keep the latest listing of a game
  dups <- fin[dup, ]
  fin <- fin[!dup, ]
  ties <- fin[fin$is_tie | fin$home_score == fin$away_score, ]
  kept <- fin[!(fin$is_tie | fin$home_score == fin$away_score), ]
  kept <- kept[order(kept$game_start, kept$game_pk, method = "radix"), ]
  kept$home_won <- as.integer(kept$home_score > kept$away_score)
  rownames(kept) <- NULL
  list(games = kept, ties = ties, duplicates = dups,
       not_final_status = if (nrow(not_final)) table(not_final$status[!duplicated(not_final$game_pk)]) else table(character()),
       postseason = g[g$game_type %in% c("F", "D", "L", "W") & g$status %in% HA_FINAL, ])
}

#' Main venue = venue of most home games in the home team-season (ties: lower venue id).
#' Away-from-park = any other venue. Relocated = team-season main venue differs from
#' the team's most-used venue over all seasons supplied.
ha_flag_venues <- function(g) {
  key <- paste(g$season, g$home_id)
  tab <- aggregate(list(n = rep(1L, nrow(g))), list(key = key, venue_id = g$venue_id), sum)
  tab <- tab[order(tab$key, -tab$n, tab$venue_id), ]
  main <- tab[!duplicated(tab$key), ]
  g$main_venue_id <- main$venue_id[match(key, main$key)]
  g$away_from_park <- g$venue_id != g$main_venue_id
  ttab <- aggregate(list(n = rep(1L, nrow(g))), list(home_id = g$home_id, venue_id = g$venue_id), sum)
  ttab <- ttab[order(ttab$home_id, -ttab$n, ttab$venue_id), ]
  tmain <- ttab[!duplicated(ttab$home_id), ]
  g$relocated <- g$main_venue_id != tmain$venue_id[match(g$home_id, tmain$home_id)]
  g
}

#' Series by contiguity: within (season, home team), games in start order; a new
#' series when the opponent changes or the gap to the previous home game exceeds
#' max_gap days.
ha_series_contig <- function(g, max_gap = 3) {
  o <- order(g$season, g$home_id, g$game_start, g$game_pk, method = "radix")
  s <- g[o, ]
  d <- as.integer(as.Date(s$official_date))
  same_team <- c(FALSE, s$season[-1] == s$season[-nrow(s)] & s$home_id[-1] == s$home_id[-nrow(s)])
  same_opp <- c(FALSE, s$away_id[-1] == s$away_id[-nrow(s)])
  gap_ok <- c(FALSE, diff(d) <= max_gap)
  new <- !(same_team & same_opp & gap_ok)
  id <- cumsum(new)
  out <- integer(nrow(g)); out[o] <- id
  out
}

# ---- bootstraps on block sums -------------------------------------------------

#' Sum columns of `m` (matrix or data frame of numerics) by block.
ha_block_sums <- function(m, block) {
  m <- as.matrix(m)
  f <- factor(block)
  out <- rowsum(m, f, reorder = TRUE)
  out
}

.ha_weights <- function(nb, B) {
  W <- matrix(0L, B, nb)
  for (b in seq_len(B)) W[b, ] <- tabulate(sample.int(nb, nb, replace = TRUE), nb)
  W
}

#' Percentile interval for sum(num)/sum(den), resampling blocks.
ha_boot_ratio <- function(num, den, block, B, probs = c(0.025, 0.975)) {
  S <- ha_block_sums(cbind(num, den), block)
  W <- .ha_weights(nrow(S), B)
  est <- (W %*% S[, 1]) / (W %*% S[, 2])
  unname(stats::quantile(est, probs, na.rm = TRUE))
}

#' OLS slope of y on x and its percentile interval, resampling blocks.
ha_slope <- function(x, y) { x <- as.numeric(x); y <- as.numeric(y); n <- length(x); (sum(x * y) - sum(x) * sum(y) / n) / (sum(x^2) - sum(x)^2 / n) }
ha_boot_slope <- function(x, y, block, B, probs = c(0.025, 0.975)) {
  S <- ha_block_sums(cbind(1, x, y, x * y, x^2), block)
  W <- .ha_weights(nrow(S), B)
  T <- W %*% S
  est <- (T[, 4] - T[, 2] * T[, 3] / T[, 1]) / (T[, 5] - T[, 2]^2 / T[, 1])
  unname(stats::quantile(est, probs, na.rm = TRUE))
}

#' Difference of two shares (group TRUE minus group FALSE), resampling blocks.
#' Each block must lie in one group.
ha_boot_diff <- function(y, grp, block, B, probs = c(0.025, 0.975)) {
  if (any(tapply(grp, block, function(v) length(unique(v))) > 1)) stop("a block spans both groups")
  S <- ha_block_sums(cbind(y * grp, grp, y * !grp, !grp), block)
  W <- .ha_weights(nrow(S), B)
  T <- W %*% S
  est <- T[, 1] / T[, 2] - T[, 3] / T[, 4]
  unname(stats::quantile(est, probs, na.rm = TRUE))
}

# ---- scores --------------------------------------------------------------------
ha_brier <- function(p, y) (p - y)^2
ha_logloss <- function(p, y) { p <- pmin(pmax(p, 1e-12), 1 - 1e-12); -(y * log(p) + (1 - y) * log(1 - p)) }

#' Equal-strength home win probability of an Elo home term (points), with the
#' road travel penalty coefficient applied at 500 miles as production does.
ha_elo_p0 <- function(hfa, travel_coef) 1 / (1 + 10^(-(hfa - travel_coef * 500^(1 / 3)) / 400))

# ---- running figure --------------------------------------------------------------

#' Pre-game running home share. `date` sorted ascending; the figure for a game uses
#' only games on EARLIER dates. After each date with k games and mean result m,
#' p <- (1 - a)^k p + (1 - (1 - a)^k) m, with a = 1 - 0.5^(1/h). h = Inf: constant.
ha_ewma_path <- function(date, y, h, p_init) {
  if (is.unsorted(date)) stop("dates must be sorted")
  p <- numeric(length(y))
  cur <- p_init
  a <- if (is.finite(h)) 1 - 0.5^(1 / h) else 0
  r <- rle(as.vector(date))
  end <- cumsum(r$lengths); start <- end - r$lengths + 1L
  for (j in seq_along(start)) {
    idx <- start[j]:end[j]
    p[idx] <- cur
    k <- length(idx)
    keep <- (1 - a)^k
    cur <- keep * cur + (1 - keep) * mean(y[idx])
  }
  p
}

#' Walk-forward half-life choice. `g` must hold only fit seasons (season, date
#' as integer, home_won). For each tuning season s, the path starts at the pooled
#' share of fit seasons before s and runs through s. Ties go to the larger h.
ha_tune_halflife <- function(g, tune_seasons, grid) {
  res <- vapply(grid, function(h) {
    tot <- 0
    for (s in tune_seasons) {
      prior <- g[g$season < s, ]
      if (!nrow(prior)) stop("no earlier fit season before ", s)
      cur <- g[g$season == s, ]
      p <- ha_ewma_path(cur$date, cur$home_won, h, mean(prior$home_won))
      tot <- tot + sum(ha_brier(p, cur$home_won))
    }
    tot / sum(g$season %in% tune_seasons)
  }, numeric(1))
  best <- min(res)
  cand <- grid[abs(res - best) <= 1e-12]
  list(h = max(cand), brier = stats::setNames(res, as.character(grid)))
}

# ---- reliability -------------------------------------------------------------------

#' Split-half of H = home share - road share per team-season. `tg` has one row per
#' team-game: unit (team-season key), date order (`ord`), at_home (logical), won (0/1).
#' Returns per-unit H in halves A and B using the first n home and n road games of each half,
#' or NA when a half has fewer than n of either.
ha_half_values <- function(tg, n) {
  tg <- tg[order(tg$unit, !tg$at_home, tg$ord, method = "radix"), ]
  tg$k <- stats::ave(seq_len(nrow(tg)), tg$unit, tg$at_home, FUN = seq_along)
  tg$half <- ifelse(tg$k %% 2L == 1L, "A", "B")
  tg$j <- stats::ave(seq_len(nrow(tg)), tg$unit, tg$at_home, tg$half, FUN = seq_along)
  sub <- tg[tg$j <= n, ]
  cnt <- tapply(rep(1L, nrow(sub)), list(sub$unit, paste(sub$half, sub$at_home)), sum)
  shr <- tapply(sub$won, list(sub$unit, paste(sub$half, sub$at_home)), mean)
  units <- rownames(cnt)
  ok <- !is.na(cnt[, "A TRUE"]) & !is.na(cnt[, "A FALSE"]) & !is.na(cnt[, "B TRUE"]) & !is.na(cnt[, "B FALSE"]) &
    cnt[, "A TRUE"] >= n & cnt[, "A FALSE"] >= n & cnt[, "B TRUE"] >= n & cnt[, "B FALSE"] >= n
  data.frame(unit = units[ok],
             A = shr[ok, "A TRUE"] - shr[ok, "A FALSE"],
             B = shr[ok, "B TRUE"] - shr[ok, "B FALSE"], stringsAsFactors = FALSE)
}

ha_sb <- function(r) 2 * r / (1 + r)

# ------------------------------------------------------------------------------
# Season sets and tuning grids, as frozen in docs/research/home_advantage_study_rules.md
# (rules commit 527bcc2). Named here so the study script holds no typed-in
# vectors; tests/testthat/test-home-advantage-study.R checks each value.
# ------------------------------------------------------------------------------
HA_FIT_SEASONS <- c(2012:2019, 2021:2023)
HA_HOLDOUT_SEASONS <- 2024:2026
HA_TUNE_SEASONS <- c(2014:2019, 2021:2023)
HA_HALFLIFE_GRID <- c(250, 500, 1000, 2500, 5000, 10000, Inf)
HA_SPLIT_HALF_N_GRID <- c(10, 15, 20, 25, 30, 35, 40)
HA_INGEST_SEASONS <- c(2024L, 2026L)

# Games handed to the half-life tuning: fit seasons only, sorted by date. Stops
# if any holdout season is asked for or present, so a holdout game can never
# reach the tuning step from the call site.
ha_tune_input <- function(g, tune_seasons, holdout_seasons = HA_HOLDOUT_SEASONS) {
  if (any(tune_seasons %in% holdout_seasons)) stop("tuning seasons include a holdout season")
  if (any(g$season %in% holdout_seasons)) stop("tuning input holds games from a holdout season")
  out <- g[, c("season", "date", "home_won")]
  out[order(out$season, out$date), ]
}

# Detectable sizes printed as "+/-X points" must be plausible for a home win share
# (a share interval is at most a few points wide). Returns the offending phrases.
# Guards against unit double-scaling in the renderer (a points interval scaled again
# by 100 gave "+/-108.0 points" at a23e91f).
ha_implausible_sizes <- function(text, max_points = 10) {
  m <- unlist(regmatches(text, gregexpr("\\+/-[0-9.]+ points", text)))
  v <- as.numeric(sub("^\\+/-([0-9.]+) points$", "\\1", m))
  m[!is.na(v) & v > max_points]
}

# Where the fit stage writes its results. The committed results file is left alone
# once it holds the holdout stage (scored once): a later fit run, for example to
# check that code changes leave the fit section unchanged, writes to the ignored cache.
ha_fit_output_path <- function(committed_json, cache_json = "cache/home_advantage/fit_stage_results.json") {
  if (!file.exists(committed_json)) return(committed_json)
  j <- jsonlite::fromJSON(committed_json, simplifyVector = FALSE)
  if (identical(j$settings$stage, "holdout") || !is.null(j$part4)) cache_json else committed_json
}
