# ==============================================================================
# R/arena_shot_location.R - how home arenas differ in recorded shot location
# Functions for tools/arena_shot_location_study.R (NBA_analytics#627).
# Constants come from docs/research/arena_shot_location_rules.md ("Measures").
# Needs espn_raw_to_legacy() from R/team_shot_defence.R.
# ==============================================================================

ASL_RIM_FT <- 4          # rules "Measures"; same cutoff as classify_shot_zone()
ASL_LANE_SPLIT_FT <- 9   # rules "Measures"
ASL_LANE_HALF_FT <- 8    # classify_shot_zone(): |x| < 80 tenths
ASL_LANE_TOP_FT <- 14.25 # classify_shot_zone(): y < 142.5 tenths
ASL_CORNER_X_FT <- 22; ASL_CORNER_Y_FT <- 9.25; ASL_ARC_FT <- 23.75
ASL_DEEP_FT <- 27; ASL_FAR_FT <- 40; ASL_TOP_DEG <- 25; ASL_DUNK_FT <- 2
ASL_ZONES <- c("rim", "short_lane", "long_lane", "mid", "corner3", "near3", "deep3", "far")

# x, y in feet from the hoop
asl_zone <- function(x, y) {
  d <- sqrt(x^2 + y^2); lane <- abs(x) < ASL_LANE_HALF_FT & y < ASL_LANE_TOP_FT
  z <- rep("mid", length(d))
  z[d > ASL_ARC_FT] <- "near3"; z[d >= ASL_DEEP_FT] <- "deep3"
  z[abs(x) >= ASL_CORNER_X_FT & y <= ASL_CORNER_Y_FT & d < ASL_DEEP_FT] <- "corner3"
  z[lane & d > ASL_LANE_SPLIT_FT & d <= ASL_ARC_FT] <- "long_lane"
  z[lane & d <= ASL_LANE_SPLIT_FT] <- "short_lane"
  z[d <= ASL_RIM_FT] <- "rim"; z[d > ASL_FAR_FT] <- "far"
  z[is.na(d)] <- NA; z
}

asl_clock <- function(s) {                      # "11:40", "35.2" or "PT11M40.00S" -> whole seconds left
  s <- as.character(s); iso <- grepl("^PT", s)
  s[iso] <- sub("S$", "", sub("M", ":", sub("^PT", "", s[iso])))
  p <- strsplit(s, ":", fixed = TRUE)
  floor(vapply(p, function(v) { v <- suppressWarnings(as.numeric(v)); if (length(v) == 2) v[1] * 60 + v[2] else v[1] }, 0))
}

# ESPN's stand-in location for a shot with none: raw (25, -8), a point 8 feet behind the baseline (amendment 4)
asl_placeholder <- function(x_raw, y_raw) x_raw %in% 25 & y_raw %in% -8

# One ESPN season -> shots table and quality counts
asl_espn_shots <- function(d, season) {
  d <- as.data.frame(d); reg <- d$season_type %in% 2
  g <- d[reg & !duplicated(d$game_id), ]
  real <- g$home_team_id %in% 1:30 & g$away_team_id %in% 1:30      # ESPN ids 1-30 are the NBA teams
  dropped <- if (all(real)) "none" else paste(g$away_team_abbrev[!real], "at", g$home_team_abbrev[!real])
  dup <- sum(duplicated(d[reg, c("game_id", "sequence_number")]))
  k <- reg & d$game_id %in% g$game_id[real] & d$shooting_play %in% TRUE & !grepl("Free Throw", d$type_text)
  s <- d[k, ]; xy <- espn_raw_to_legacy(s$coordinate_x_raw, s$coordinate_y_raw)
  out <- data.frame(season = season, game_id = as.character(s$game_id), date = as.Date(s$game_date),
    v3 = if ("v3_game_id" %in% names(s)) as.character(s$v3_game_id) else NA_character_,
    home = as.integer(s$home_team_id), away = as.integer(s$away_team_id), off = as.integer(s$team_id),
    period = as.integer(s$period_number), clock = asl_clock(s$clock_display_value), seq = seq_len(nrow(s)),
    x = xy$x / 10, y = xy$y / 10, made = s$scoring_play %in% TRUE, dunk = grepl("Dunk", s$type_text),
    text = as.character(s$text), stringsAsFactors = FALSE)
  ph <- asl_placeholder(s$coordinate_x_raw, s$coordinate_y_raw); no_team <- is.na(out$off) | !(out$off == out$home | out$off == out$away)
  bad <- is.na(out$x) | is.na(out$y) | ph | no_team
  dk <- out[out$dunk & !bad, ]; one <- if (nrow(dk)) max(table(paste(dk$x, dk$y))) / nrow(dk) else NA
  out <- out[!bad, ]; out$zone <- asl_zone(out$x, out$y)
  q <- list(season = season, games = sum(real), dropped_games = sum(!real), dropped_names = paste(dropped, collapse = "; "),
            shots = nrow(out), dropped_shots = sum(bad), dropped_placeholder = sum(ph), dropped_no_team = sum(no_team & !ph), duplicate_rows = dup, dunks = nrow(dk), dunk_one_point_share = one,
            games_without_v3 = length(unique(out$game_id[is.na(out$v3)])))
  list(shots = out, quality = q)
}

# NBA Stats season -> same table; home side and team ids come from the matched ESPN games
# A season whose ESPN file has no NBA game id: pair games on the two teams, then on shared shot times (never on location)
asl_pair_games <- function(st, espn, map) {
  st <- st[st$season_type_id == "2", ]; so <- unname(map[as.character(st$team_id)])
  ks <- split(paste(st$period, asl_clock(st$clock), so, st$shot_result == "Made"), st$game_id); ts <- vapply(split(so, st$game_id), function(v) paste(sort(unique(v)), collapse = "-"), "")
  ke <- split(paste(espn$period, espn$clock, espn$off, espn$made), espn$game_id); g <- espn[match(names(ke), espn$game_id), ]; te <- paste(pmin(g$home, g$away), pmax(g$home, g$away), sep = "-")
  ts <- vapply(strsplit(ts, "-"), function(v) paste(sort(as.integer(v)), collapse = "-"), "")
  id <- vapply(seq_along(ke), function(i) { k <- which(ts == te[i]); if (!length(k)) return(NA_character_)
    n <- vapply(ks[k], function(v) mean(ke[[i]] %in% v), 0); o <- order(-n); if (n[o[1]] < 0.5 || (length(n) > 1 && n[o[1]] < 2 * n[o[2]])) NA_character_ else names(ks)[k[o[1]]] }, "")
  id[id %in% id[duplicated(id)]] <- NA; unname(id[match(espn$game_id, names(ke))])
}
asl_stats_shots <- function(st, espn, map = NULL) {
  paired <- all(is.na(espn$v3)); if (paired) espn$v3 <- asl_pair_games(as.data.frame(st), espn, map)
  g <- espn[!duplicated(espn$game_id) & !is.na(espn$v3), c("game_id", "v3", "date", "home", "away")]
  st <- as.data.frame(st); n0 <- length(unique(st$game_id[st$season_type_id == "2"]))
  st <- st[st$game_id %in% g$v3, ]; m <- match(st$game_id, g$v3)
  u <- !duplicated(st[, c("game_id", "team_id")]); mu <- m[u]
  tab <- table(rep(st$team_id[u], 2), c(g$home[mu], g$away[mu]))
  map <- setNames(as.integer(colnames(tab))[max.col(tab, ties.method = "first")], rownames(tab))
  if (anyDuplicated(map) || length(map) != 30L) stop("NBA Stats team ids do not map one to one")
  out <- data.frame(season = espn$season[1], game_id = g$game_id[m], date = g$date[m], v3 = st$game_id, home = g$home[m], away = g$away[m],
    off = unname(map[as.character(st$team_id)]), period = st$period, clock = asl_clock(st$clock), seq = seq_len(nrow(st)),
    x = st$x_legacy / 10, y = st$y_legacy / 10, made = st$shot_result == "Made", dunk = FALSE, stringsAsFactors = FALSE)
  bad <- is.na(out$x) | is.na(out$y) | !(out$off == out$home | out$off == out$away)
  out <- out[!bad, ]; out$zone <- asl_zone(out$x, out$y)
  list(shots = out, map = map, quality = list(season = espn$season[1], paired_by_times = paired, stats_games = n0, matched_games = length(unique(out$game_id)), dropped_shots = sum(bad)))
}

# Measures: each is a mean over a set of shots (num / den). pct = shown as percentage points.
ASL_MEASURES <- c(ASL_ZONES, "rim_short", "beyond_arc", "dist_all", "dist_3", "top_share", "left_share", "mean_x",
                  "dunk_dist", "dunk_far", "fg_rim", "fg_short")
ASL_FEET <- c("dist_all", "dist_3", "mean_x", "dunk_dist")
asl_team_games <- function(s) {
  s$key <- paste(s$game_id, s$off); u <- !duplicated(s$key)
  tg <- s[u, c("season", "game_id", "date", "home", "away", "off", "key")]
  tg$is_home <- tg$off == tg$home; tg$def <- ifelse(tg$is_home, tg$away, tg$home)
  d <- sqrt(s$x^2 + s$y^2); three <- s$zone %in% c("near3", "deep3"); one <- rep(1, nrow(s))
  f <- factor(s$key, levels = tg$key)
  val <- c(setNames(lapply(ASL_ZONES, function(z) s$zone == z), ASL_ZONES), list(
    rim_short = s$zone %in% c("rim", "short_lane"), beyond_arc = s$zone %in% c("corner3", "near3", "deep3"),
    dist_all = d, dist_3 = d, top_share = abs(atan2(s$x, s$y)) * 180 / pi <= ASL_TOP_DEG, left_share = s$x < 0, mean_x = s$x,
    dunk_dist = d, dunk_far = d > ASL_DUNK_FT, fg_rim = s$made, fg_short = s$made))
  set <- list(dist_all = d <= ASL_FAR_FT, dist_3 = three, top_share = three, dunk_dist = s$dunk, dunk_far = s$dunk,
              fg_rim = s$zone == "rim", fg_short = s$zone == "short_lane")
  num <- den <- matrix(0, nrow(tg), length(ASL_MEASURES), dimnames = list(NULL, ASL_MEASURES))
  for (m in ASL_MEASURES) {
    k <- if (is.null(set[[m]])) one else as.numeric(set[[m]])
    num[, m] <- rowsum(k * as.numeric(val[[m]]), f)[tg$key, 1]; den[, m] <- rowsum(k, f)[tg$key, 1]
  }
  scale <- ifelse(ASL_MEASURES %in% ASL_FEET, 1, 100)
  list(tg = tg, num = sweep(num, 2, scale, `*`), den = den)
}

# Design for one season: mean, home-shooter, shooting team, defending team, U (home shots), V (visitor shots); each sums to zero
asl_design <- function(tg, teams = 1:30) {
  C <- contr.sum(length(teams)); i <- function(v) C[match(v, teams), , drop = FALSE]
  h <- as.numeric(tg$is_home); a <- i(tg$home)
  cbind(1, h - 0.5, i(tg$off), i(tg$def), a * h, a * (1 - h))
}
# mult: how often each team-game row counts (block bootstrap)
asl_fit <- function(x, meas = ASL_MEASURES, rows = NULL, mult = NULL, teams = 1:30, X = NULL) {
  if (is.null(rows)) rows <- rep(TRUE, nrow(x$tg))
  if (is.null(X)) X <- asl_design(x$tg, teams)
  if (is.null(mult)) mult <- rep(1, nrow(X))
  C <- contr.sum(length(teams)); p <- ncol(C); iu <- 2 + 2 * p + seq_len(p); iv <- iu + p
  U <- V <- matrix(NA_real_, length(teams), length(meas), dimnames = list(teams, meas))
  grp <- split(meas, vapply(meas, function(m) paste0(sum(x$den[, m]), "_", sum(x$den[, m]^2)), ""))   # same weights, one solve
  for (g in grp) {
    w <- x$den[, g[1]] * mult * rows; k <- w > 0
    XtW <- t(X[k, , drop = FALSE] * w[k]); Y <- x$num[k, g, drop = FALSE] / x$den[k, g[1]]
    b <- tryCatch(solve(XtW %*% X[k, , drop = FALSE], XtW %*% Y), error = function(e) NULL)
    if (is.null(b)) next
    U[, g] <- C %*% b[iu, , drop = FALSE]; V[, g] <- C %*% b[iv, , drop = FALSE]
  }
  list(U = U, V = V)
}

asl_signed_sqrt <- function(v) sign(v) * sqrt(abs(v))
# U, V are arena-season by measure; each season sums to zero, so the divisor loses one per season
asl_shared_sd <- function(u, v, season) asl_signed_sqrt(sum(u * v) / (length(u) - length(unique(season))))
asl_trade <- function(U, V, from, to) (sum(U[, from] * V[, to]) + sum(V[, from] * U[, to])) / (2 * sum(U[, from] * V[, from]))

# Resample whole blocks of rows; returns a list of row-index vectors
asl_blocks <- function(block, n_boot) {
  ix <- split(seq_along(block), block); lapply(seq_len(n_boot), function(b) unlist(ix[sample.int(length(ix), replace = TRUE)], use.names = FALSE))
}
asl_ci <- function(v) unname(quantile(v, c(0.025, 0.975), na.rm = TRUE))

# Best split of a series into constant pieces: squared error over se^2, plus pen per change
asl_segment <- function(y, se, pen) {
  n <- length(y); w <- 1 / se^2
  cost <- function(i, j) { k <- i:j; m <- sum(w[k] * y[k]) / sum(w[k]); sum(w[k] * (y[k] - m)^2) }
  F <- c(-pen, rep(Inf, n)); prev <- integer(n)
  for (j in seq_len(n)) for (i in seq_len(j)) { v <- F[i] + cost(i, j) + pen; if (v < F[j + 1] - 1e-12) { F[j + 1] <- v; prev[j] <- i } }
  st <- integer(); j <- n; while (j > 0) { st <- c(prev[j], st); j <- prev[j] - 1 }
  st[-1]                                         # first index of each later piece
}
asl_penalty <- function(se_mat, seed, n_sim = 2000, rate = 0.05) {   # rate of no-change series that show a change
  set.seed(seed); sims <- lapply(seq_len(n_sim), function(i) { se <- se_mat[sample.int(nrow(se_mat), 1), ]; list(y = rnorm(length(se), 0, se), se = se) })
  lo <- 0; hi <- 60
  for (it in 1:14) { mid <- (lo + hi) / 2; r <- mean(vapply(sims, function(s) length(asl_segment(s$y, s$se, mid)) > 0, NA)); if (r > rate) lo <- mid else hi <- mid }
  hi
}

# Pair ESPN and NBA Stats shots on game, period, clock second, shooting team, made, and order within those
asl_match <- function(e, s) {
  k <- function(d) { b <- paste(d$game_id, d$period, d$clock, d$off, d$made); paste(b, ave(seq_along(b), b, FUN = seq_along)) }
  i <- match(k(e), k(s)); ok <- !is.na(i)
  data.frame(home = e$home[ok], gap = sqrt((e$x[ok] - s$x[i[ok]])^2 + (e$y[ok] - s$y[i[ok]])^2), dx = e$x[ok] - s$x[i[ok]], dy = e$y[ok] - s$y[i[ok]],
             de = sqrt(e$x[ok]^2 + e$y[ok]^2), ds = sqrt(s$x[i[ok]]^2 + s$y[i[ok]]^2), ze = e$zone[ok], zs = s$zone[i[ok]])
}

# Verdict words (rules "Verdict words"); cis = list of intervals, one per block choice and check
asl_verdict <- function(cis, smallest, dp = 2) {
  r <- vapply(cis, function(v) round(as.numeric(v), dp), numeric(2)); lo <- r[1, ]; hi <- r[2, ]
  if (all(lo > 0)) return(if (all(lo > smallest)) "arenas differ" else "arenas differ, by less than the difference that matters")
  if (all(lo <= 0 & hi >= 0)) return("cannot be told apart")
  "cannot be told apart (checks disagree)"
}

# Synthetic season for the rehearsal: planted recording shift (rim to short lane) and planted home behaviour, in points
asl_synthetic <- function(season, rec = rep(0, 30), beh = rep(0, 30), games_per_pair = 1, shots = 85, seed = 1) {
  set.seed(seed); pr <- expand.grid(home = 1:30, away = 1:30); pr <- pr[pr$home != pr$away, ]; pr <- pr[rep(seq_len(nrow(pr)), games_per_pair), ]
  pr <- pr[sample.int(nrow(pr)), ]; o <- rnorm(30, 0, 2); de <- rnorm(30, 0, 2)
  one <- function(home, away, is_home, g) {
    off <- if (is_home) home else away; def <- if (is_home) away else home; n <- rpois(1, shots)
    p <- (30 + o[off] + de[def] + if (is_home) beh[home] else 0) / 100; rim <- runif(n) < p
    moved <- rim & runif(n) < max(0, -rec[home]) / 30; back <- !rim & runif(n) < max(0, rec[home]) / 70   # recording only
    r2 <- (rim & !moved) | back
    data.frame(season = season, game_id = as.character(season * 10000 + g), date = as.Date("2000-01-01") + g %/% 7, v3 = NA, home = home, away = away, off = off,
               period = 1L, clock = 0, seq = 1L, x = 0, y = ifelse(r2, 1, ifelse(runif(n) < 0.3, 6, 25)), made = runif(n) < 0.5, dunk = FALSE, text = "")
  }
  s <- do.call(rbind, lapply(seq_len(nrow(pr)), function(g) rbind(one(pr$home[g], pr$away[g], TRUE, g), one(pr$home[g], pr$away[g], FALSE, g))))
  s$zone <- asl_zone(s$x, s$y); s
}
