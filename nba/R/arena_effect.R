# Functions for the arena-effect study (NBA_analytics#626). Research only: no
# pipeline or site code calls this file. Needs classify_shot_zone()
# (R/defensive_onoff.R) and espn_raw_to_legacy() (R/team_shot_defence.R).

AE_ZONES <- c("rim", "paint", "mid_range", "corner_3", "above_break_3")
# An ESPN "home team" with fewer home games than this is an exhibition side
# (All-Star teams), not an NBA team; the fewest real home games in the seasons
# read is 11 (2026-27, in progress).
AE_MIN_HOME_GAMES <- 8L

# Shot value: the recorded attempt value, else a make's points, else read from the
# text and the location (legacy x, y in tenths of a foot): three if the text says
# so or the location is beyond the arc (23.75 ft; 22 ft in the corners), else two.
# text_only drops the location part (used to measure what it adds).
ae_beyond_arc <- function(x, y) (sqrt(x^2 + y^2) >= 237.5 | (abs(x) >= 220 & y <= 92.5)) %in% TRUE
ae_shot_value <- function(points_attempted, score_value, made, text, x, y, text_only = FALSE) {
  v <- ifelse(points_attempted %in% c(2, 3), points_attempted, NA_real_)
  v <- ifelse(is.na(v) & made & score_value %in% c(2, 3), score_value, v)
  t3 <- grepl("three point|3-pt|3 point", text, ignore.case = TRUE)
  has <- !is.na(text) & nzchar(text)
  ifelse(is.na(v) & has, ifelse(t3 | (!text_only & ae_beyond_arc(x, y)), 3, 2), v)
}

# Field-goal attempts of regular-season games between NBA teams, one row each.
ae_shots_espn <- function(pbp, season) {
  p <- as.data.frame(pbp)
  need <- c("game_id", "game_date", "team_id", "home_team_id", "away_team_id", "shooting_play", "type_text", "text",
            "scoring_play", "score_value", "season_type", "coordinate_x_raw", "coordinate_y_raw")
  miss <- setdiff(need, names(p))
  if (length(miss)) stop("ae_shots_espn: play-by-play lacks ", paste(miss, collapse = ", "))
  if (is.null(p$points_attempted)) p$points_attempted <- NA_real_
  p <- p[p$shooting_play %in% TRUE & !grepl("Free Throw", p$type_text, ignore.case = TRUE) & p$season_type %in% 2, ]
  made <- p$scoring_play %in% TRUE
  xy <- espn_raw_to_legacy(p$coordinate_x_raw, p$coordinate_y_raw)
  v <- ae_shot_value(p$points_attempted, p$score_value, made, p$text, xy$x, xy$y)
  d <- data.frame(season = season, g = as.character(p$game_id), date = as.Date(p$game_date),
                  off = as.character(p$team_id), home = as.character(p$home_team_id), away = as.character(p$away_team_id),
                  default_xy = p$coordinate_x_raw %in% 25 & p$coordinate_y_raw %in% 0,
                  value = v, made = made, zone = classify_shot_zone(xy$x, xy$y, v), stringsAsFactors = FALSE)
  n <- tapply(d$g, d$home, function(x) length(unique(x)))
  ok <- names(n)[n >= AE_MIN_HOME_GAMES]
  keep <- d$home %in% ok & d$away %in% ok
  zone_ok <- !is.na(d$zone)
  out <- d[keep & zone_ok, ]
  out$def <- ifelse(out$off == out$home, out$away, out$home)
  attr(out, "dropped") <- c(exhibition = sum(!keep), no_zone = sum(keep & !zone_ok))
  out
}

# One row per game and shooting team: attempts and makes in each zone.
ae_team_games <- function(s) {
  key <- paste(s$season, s$g, s$off, sep = "|"); u <- !duplicated(key)
  k <- key[u]; z <- factor(s$zone, AE_ZONES); f <- factor(key, k)
  att <- unclass(table(f, z)); mk <- unclass(table(f[s$made], z[s$made]))
  out <- s[u, c("season", "g", "date", "off", "def", "home")]; rownames(out) <- NULL
  out$att <- matrix(as.numeric(att), nrow(out), dimnames = list(NULL, AE_ZONES))
  out$made <- matrix(as.numeric(mk), nrow(out), dimnames = list(NULL, AE_ZONES))
  out
}

# Every measure is a ratio of two per-game columns.
#   share_<zone>: attempts in the zone / all attempts
#   acc_<zone>:   makes / attempts in the zone
#   xefg:         attempts weighted by the league's effective field-goal
#                 percentage in each zone that season / all attempts
ae_measure <- function(tg, measure) {
  z <- sub("^(share|acc)_", "", measure)
  if (startsWith(measure, "share_")) return(list(num = tg$att[, z], den = rowSums(tg$att)))
  if (startsWith(measure, "acc_")) return(list(num = tg$made[, z], den = tg$att[, z]))
  if (measure != "xefg") stop("ae_measure: unknown measure ", measure)
  w <- ifelse(grepl("_3$", AE_ZONES), 1.5, 1); num <- numeric(nrow(tg))
  for (y in unique(tg$season)) { i <- tg$season == y
    num[i] <- tg$att[i, , drop = FALSE] %*% (w * colSums(tg$made[i, , drop = FALSE]) / colSums(tg$att[i, , drop = FALSE])) }
  list(num = num, den = rowSums(tg$att))
}
AE_MEASURES <- c(paste0("share_", AE_ZONES), paste0("acc_", AE_ZONES), "xefg")

ae_ratio <- function(num, den) if (sum(den) > 0) sum(num) / sum(den) else NA_real_
# Sampling variance of a ratio, games as the unit.
ae_ratio_var <- function(num, den) { r <- ae_ratio(num, den); n <- length(num)
  n / (n - 1) * sum((num - r * den)^2) / sum(den)^2 }

# One row per team-season. opp_*: what the team's opponents did; own_*: what the
# team did. home/road: games in its own building or not. a/b: odd and even games
# in date order, alternated separately within home and road games, so both hold
# the same mix of buildings.
ae_team_seasons <- function(tg, measure) {
  m <- ae_measure(tg, measure); rows <- list()
  for (y in sort(unique(tg$season))) for (t in sort(unique(tg$home[tg$season == y]))) {
    side <- function(col) { i <- which(tg$season == y & tg[[col]] == t); i <- i[order(tg$date[i], as.numeric(tg$g[i]))]
      h <- tg$home[i] == t; list(i = i, h = h, half = ave(seq_along(i), h, FUN = seq_along) %% 2 == 1) }
    r <- function(i) ae_ratio(m$num[i], m$den[i]); o <- side("def"); w <- side("off")
    rows[[length(rows) + 1]] <- data.frame(season = y, team = t, n_home = sum(o$h), n_road = sum(!o$h),
      opp_home = r(o$i[o$h]), opp_road = r(o$i[!o$h]), opp_a = r(o$i[o$half]), opp_b = r(o$i[!o$half]),
      own_home = r(w$i[w$h]), own_road = r(w$i[!w$h]),
      own_gap_var = ae_ratio_var(m$num[w$i[w$h]], m$den[w$i[w$h]]) + ae_ratio_var(m$num[w$i[!w$h]], m$den[w$i[!w$h]]))
  }
  d <- do.call(rbind, rows)
  d$own_gap <- d$own_home - d$own_road; d$opp_gap <- d$opp_home - d$opp_road
  d
}

ae_centre <- function(v, season) v - ave(v, season)

# The study's figures for one set of team-seasons (centred within season).
#   r_odd_even, r_home_road: agreement of the two halves; diff: home/road minus odd/even
#   r_gap: the team's own home-minus-road gap against its opponents'
#   shrink: signal share of the own gap's variance; r_home_road_adj: home/road
#   agreement after subtracting the shrunk own gap from the opponents' home figure
ae_stats <- function(d) {
  cc <- function(v) ae_centre(v, d$season)
  gap <- cc(d$own_gap); k <- max(0, 1 - mean(d$own_gap_var) / mean(gap^2))
  oe <- cor(cc(d$opp_a), cc(d$opp_b)); hr <- cor(cc(d$opp_home), cc(d$opp_road))
  adj <- cor(cc(d$opp_home) - k * gap, cc(d$opp_road))
  c(r_odd_even = oe, r_home_road = hr, diff = hr - oe, r_gap = cor(gap, cc(d$opp_gap)),
    shrink = k, r_home_road_adj = adj, adj_gain = adj - hr, adj_diff = adj - oe)
}

# Block bootstrap: whole blocks of team-seasons are drawn with replacement.
# Values are centred within season before resampling.
ae_boot <- function(d, block, n_boot, stat = ae_stats) {
  for (v in c("opp_a", "opp_b", "opp_home", "opp_road", "own_gap", "opp_gap")) d[[v]] <- ae_centre(d[[v]], d$season)
  idx <- split(seq_len(nrow(d)), block)
  replicate(n_boot, stat(transform(d[unlist(idx[sample.int(length(idx), replace = TRUE)]), ], season = 1L)))
}
ae_ci <- function(b) t(apply(b, 1, quantile, c(0.025, 0.975), names = FALSE))

# Exact section 11 phrase for a difference read across every pre-set interval
# (matrix, one row per check, columns lo and hi; higher is better).
ae_verdict <- function(ci, smallest, digits = 2) {
  r <- round(ci, digits); up <- r[, 1] > 0; dn <- r[, 2] < 0
  if (all(up)) return(if (all(ci[, 1] > smallest)) "better" else "better, by less than the difference that matters")
  if (all(dn)) return(if (all(ci[, 2] < -smallest)) "worse" else "worse, by less than the difference that matters")
  if (any(up) || any(dn)) "cannot be told apart (checks disagree)" else "cannot be told apart"
}

# ---- NBA Stats shots: same games, other source of coordinates ----
# drs_shots files carry no home team or date, so each game is matched to ESPN's.
# Games: same two teams and same makes by value; a game with no match, or two,
# is dropped.
ae_shots_nba <- function(shots, season, espn) {
  d <- as.data.frame(shots); d <- d[substr(as.character(d$game_id), 1, 3) == "002", ]
  d <- data.frame(season = season, g0 = as.character(d$game_id), off0 = as.character(d$team_id), value = as.numeric(d$shot_value),
                  made = tolower(as.character(d$shot_result)) %in% c("made", "true"),
                  zone = classify_shot_zone(d$x_legacy, d$y_legacy, d$shot_value), stringsAsFactors = FALSE)
  # Teams: each team's games as "own makes by value / opponent's makes by value";
  # the ESPN team sharing the most such games is the same team.
  lines <- function(g, off, s) { k <- paste(g, off, sep = "|"); m <- paste(tapply(s$made & s$value == 2, k, sum), tapply(s$made & s$value == 3, k, sum))
    p <- do.call(rbind, strsplit(sort(unique(k)), "|", fixed = TRUE)); o <- ave(m, p[, 1], FUN = rev)
    split(paste(m, o, sep = " v "), p[, 2]) }
  A <- lines(d$g0, d$off0, d); B <- lines(espn$g, espn$off, espn)
  D <- sapply(B, function(b) sapply(A, function(a) sum(a %in% b)))
  best <- apply(D, 1, which.max); second <- apply(D, 1, function(v) sort(v, decreasing = TRUE)[2])
  if (anyDuplicated(best) || length(A) != length(B) || any(apply(D, 1, max) < 2 * second)) stop("ae_shots_nba: teams do not match one to one in ", season)
  d$off <- names(B)[best[match(d$off0, names(A))]]
  sig <- function(g, off, s) { k <- paste(g, off, sep = "|"); m2 <- tapply(s$made & s$value == 2, k, sum); m3 <- tapply(s$made & s$value == 3, k, sum)
    p <- do.call(rbind, strsplit(names(m2), "|", fixed = TRUE)); o <- order(p[, 1], p[, 2])
    tapply(paste(p[o, 2], m2[o], m3[o]), p[o, 1], paste, collapse = " / ") }
  sa <- sig(d$g0, d$off, d); sb <- sig(espn$g, espn$off, espn)
  one <- function(v) v[!v %in% v[duplicated(v)]]
  sa <- one(sa); sb <- one(sb); hit <- sa[sa %in% sb]; to <- setNames(names(sb)[match(hit, sb)], names(hit))
  n0 <- length(unique(d$g0)); d$g <- unname(to[d$g0]); d <- d[!is.na(d$g) & !is.na(d$zone), ]
  e <- espn[!duplicated(espn$g), ]; i <- match(d$g, e$g)
  d$date <- e$date[i]; d$home <- e$home[i]; d$away <- e$away[i]; d$def <- ifelse(d$off == d$home, d$away, d$home)
  attr(d, "match") <- c(games = n0, matched = length(hit), fewest_shared_games = min(apply(D, 1, max)), most_shared_with_other = max(second))
  d
}

# How far a building effect moves each player's on-floor minus off-floor share.
# g: player_game_onoff() rows; e: named effect per game id (share units).
ae_player_shift_change <- function(g, e, on = "on_att_rim", off = "off_att_rim") {
  x <- unname(e[as.character(g$game_id)]); if (anyNA(x)) stop("ae_player_shift_change: game without an effect")
  s <- function(v) tapply(v, g$player_id, sum)
  data.frame(player_id = names(s(g$on_all)), on_all = as.numeric(s(g$on_all)), off_all = as.numeric(s(g$off_all)),
             shift = as.numeric(s(g[[on]]) / s(g$on_all) - s(g[[off]]) / s(g$off_all)),
             change = as.numeric(s(x * g$on_all) / s(g$on_all) - s(x * g$off_all) / s(g$off_all)))
}
