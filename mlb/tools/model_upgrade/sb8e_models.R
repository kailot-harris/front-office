# ==============================================================================
# tools/model_upgrade/sb8e_models.R -- SB-8e (MLB-Analytics#229). Research only.
#
# Helpers for the decaying-K and per-ballpark home-advantage tests:
#   * park keys per game (Retrosheet site; API venue mapped to the same key)
#   * the hand-written park-change list (each entry with a public source)
#   * per-park, per-season home-edge residual sums from a base chain
#   * shrunk, time-weighted park deviations for season T from seasons < T only
#
# Retrosheet: The information used here was obtained free of charge from and is
# copyrighted by Retrosheet. Interested parties may contact Retrosheet at
# "www.retrosheet.org".
# ==============================================================================

ELO_PER_LOGIT <- 400 / log(10)

#' Retrosheet site for every game of one season, keyed by the game_pk that
#' hs_convert_retro() gives the same game (same ordering rule).
pk_retro_sites <- function(season, dir = HS_RETRO_DIR) {
  gi <- utils::read.csv(file.path(dir, season, sprintf("%dgameinfo.csv", season)),
                        colClasses = "character", na.strings = "")
  gi <- gi[gi$gametype %in% names(HS_GAME_TYPE), , drop = FALSE]
  date <- as.Date(gi$date, "%Y%m%d")
  start <- paste0(format(date), "T", .hs_time24(gi$starttime), ":00")
  ord <- order(date, start, as.integer(gi$number), gi$gid)
  gi <- gi[ord, ]
  data.frame(game_pk = season * 100000L + seq_len(nrow(gi)), site = gi$site, date = format(date[ord]),
             home = unname(HS_TEAM_ID[gi$hometeam]), away = unname(HS_TEAM_ID[gi$visteam]),
             game_type = unname(HS_GAME_TYPE[gi$gametype]), stringsAsFactors = FALSE)
}

#' API venue_id -> Retrosheet site, learned from the seasons both sources
#' cover (same date, home team and away team). Returns one row per venue with
#' the number of games joined and the share agreeing with the chosen site.
pk_venue_map <- function(seasons, sched_fn, sites_fn = pk_retro_sites) {
  rows <- do.call(rbind, lapply(seasons, function(y) {
    s <- sched_fn(y); r <- sites_fn(y)
    k1 <- paste(s$official_date, s$home_team_id, s$away_team_id); k2 <- paste(r$date, r$home, r$away)
    data.frame(venue_id = s$venue_id, site = r$site[match(k1, k2)], stringsAsFactors = FALSE)
  }))
  rows <- rows[!is.na(rows$site) & !is.na(rows$venue_id), ]
  tab <- table(rows$venue_id, rows$site)
  data.frame(venue_id = as.integer(rownames(tab)), site = colnames(tab)[apply(tab, 1, which.max)],
             games = as.integer(rowSums(tab)), agree = apply(tab, 1, max) / rowSums(tab),
             stringsAsFactors = FALSE, row.names = NULL)
}

#' Park key for API games: the mapped Retrosheet site, else "API_<venue_id>".
pk_api_key <- function(venue_id, vmap) {
  k <- vmap$site[match(venue_id, vmap$venue_id)]
  ifelse(is.na(k), paste0("API_", venue_id), k)
}

#' Hand-written park-change list. A break means seasons before `season` at
#' that park are discounted from `season` on. Each entry cites a public source.
#' A new park ID (e.g. ATL03 2017, ARL03 2020) needs no entry: it is a new key.
pk_changes <- function() {
  data.frame(
    site = c("SAN02", "SEA03", "NYC20", "MIA02", "HOU03", "MIA02", "SFO03", "BAL12", "TOR02", "DET05", "BAL12", "KAN06"),
    season = c(2013L, 2013L, 2015L, 2016L, 2017L, 2020L, 2020L, 2022L, 2023L, 2023L, 2025L, 2026L),
    change = c(
      "Right and right-center wall in about 11 ft and lowered; left-center 402 to 390 ft",
      "Fences in 4 to 17 ft, left-center alley 390 to 378 ft, center 405 to 401 ft",
      "Right and right-center fences moved in (second change since 2009)",
      "Center 418 to 407 ft, walls lowered",
      "Tal's Hill removed, center field 436 to 409 ft",
      "Center 407 to 400 ft, right-center 399 to 387 ft, synthetic turf",
      "Bullpens moved beyond the wall; Triples Alley 421 to 415 ft, center 399 to 391 ft",
      "Left-field wall back about 26.5 ft and raised to 13 ft",
      "Outfield walls moved in and raised, asymmetric alleys",
      "Center 422 to 412 ft, walls lowered",
      "Left-field wall brought partly back in and lowered",
      "Fences in about 9 to 10 ft in the corners and gaps, walls lowered"),
    source = c(
      "https://mlb.com/news/padres-announce-changes-to-petco-park-dimensions-for-2013/c-39981076",
      "https://www.mlb.com/news/new-dimensions-make-safeco-more-hitter-friendly/c-39364000",
      "https://www.mlb.com/news/mets-move-in-portions-of-fence-in-right-and-right-centerfield-areas/c-101806554",
      "https://ballparkdigest.com/2015/12/11/marlins-to-move-in-fences-for-2016/",
      "https://www.mlb.com/news/astros-removing-tals-hill-at-minute-maid-park/c-205642648",
      "https://www.mlb.com/news/marlins-unveil-major-changes-for-ballpark",
      "https://ballparkdigest.com/2019/12/13/giants-unveil-2020-oracle-park-dimensions/",
      "https://www.mlb.com/news/orioles-push-back-camden-yards-left-field-fence",
      "https://www.mlb.com/news/rogers-centre-s-new-outfield-dimensions-announced",
      "https://www.mlb.com/tigers/news/tigers-changing-outfield-dimensions-at-comerica-park",
      "https://mlb.com/news/orioles-camden-yards-left-field-wall-modifications",
      "https://www.mlb.com/press-release/royals-announce-new-dimensions-for-kauffman-stadium"),
    stringsAsFactors = FALSE)
}

#' Per-park, per-season home-edge residual sums from a chain's regular-season
#' games: R = sum(y - p), W = sum(p (1 - p)), n = games.
pk_season_stats <- function(p, y, key, season) {
  d <- data.frame(key = key, season = season, r = y - p, w = p * (1 - p), n = 1)
  a <- stats::aggregate(cbind(r, w, n) ~ key + season, d, sum)
  names(a) <- c("key", "season", "R", "W", "n"); a
}

#' Weights for each earlier season's stats when forecasting season T.
#' half_life = Inf means no down-weighting; seasons before a break at that park
#' (break season <= T) are multiplied by `discount` (0 = full reset).
pk_weights <- function(st, T, half_life = Inf, discount = 1, changes = NULL, skip = 2020L) {
  w <- ifelse(st$season < T & st$season != skip, 1, 0)
  if (is.finite(half_life)) w <- w * 0.5^((T - 1 - st$season) / half_life)
  if (!is.null(changes) && discount < 1) {
    ch <- changes[changes$season <= T, , drop = FALSE]
    for (j in seq_len(nrow(ch))) {
      hit <- st$key == ch$site[j] & st$season < ch$season[j]
      w[hit] <- w[hit] * discount
    }
  }
  w
}

#' Park deviations (Elo points) for season T from seasons < T only.
#' dev = ELO_PER_LOGIT * sum(w R) / (sum(w W) + 0.25 n0); parks with fewer than
#' `min_games` weighted-history games (neutral and temporary sites) get 0.
pk_deviation <- function(st, T, n0, half_life = Inf, discount = 1, changes = NULL, min_games = 81) {
  w <- pk_weights(st, T, half_life, discount, changes)
  keep <- w > 0
  if (!any(keep)) return(list(dev = numeric(0), se = numeric(0), raw = numeric(0), raw_se = numeric(0), games = numeric(0)))
  s <- st[keep, ]; w <- w[keep]
  R <- tapply(w * s$R, s$key, sum); W <- tapply(w * s$W, s$key, sum); n <- tapply(s$n, s$key, sum)
  prior <- if (is.finite(n0)) 0.25 * n0 else Inf
  dev <- if (is.finite(n0)) ELO_PER_LOGIT * R / (W + prior) else R * 0
  dev[n < min_games] <- 0
  list(dev = dev, se = ELO_PER_LOGIT / sqrt(W + (if (is.finite(n0)) prior else 0)),
       raw = ELO_PER_LOGIT * R / W, raw_se = ELO_PER_LOGIT / sqrt(W), games = n)
}

#' Per-team K multiplier for the test-1 variant: how far last season's final
#' rating was pulled toward the mean at the carry-over, normalised to mean 1.
pk_regress_scale <- function(prev_final, kept) {
  if (is.null(prev_final)) return(NULL)
  r <- (1 - kept) * abs(prev_final - mean(prev_final))
  if (mean(r) <= 0) return(NULL)
  r / mean(r)
}
