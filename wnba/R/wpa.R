# ==============================================================================
# R/wpa.R - WNBA season Win Probability Added per player (front-office#402, WP-4)
#
# Contract: front-office docs/win-probability-added.md (WP-0, front-office#342).
# Ported from NBA_analytics R/wpa.R (front-office#343, WP-1); the method is the
# same, with WNBA clock settings and possessions as the reliability sample unit.
#
# Input: the game-flow archives web/public/data/flow/<game_id>.json written by
# build_live_wp_curves.R (front-office#401: every play with the in-game home win
# probability, homeWp) and the season's ESPN player box scores (names,
# positions, starters; wehoop::load_wnba_player_box(), the same feed as the
# play-by-play). No new win-probability model is fitted: every change credited
# here is a difference of two published homeWp values.
#
# Per play, change d = homeWp(after) - homeWp(before) (the first play starts
# from the pregame value Phi(margin / sigma)). Home gets +d, away -d, so each
# team's season sum is its wins above the pregame expectation.
#
# For each team on each play (all splits are PROPOSED, see WPA_PROPOSED):
#   - the team with the ball (offense): the named players of that team on the
#     play share the change equally (shooter and assister alike); if nobody of
#     that team is named, the five on the floor share it (counted in offense);
#   - the defending team: named defenders (steal, block, defensive rebound,
#     foul, ...) share WNBA_WPA_EVENT_WEIGHT of the change as defense events and
#     the five on the floor share the rest as "on-floor, shared"; with no named
#     defender the five share all of it;
#   - whatever cannot be placed (lineup not known, possession not known, admin
#     plays such as timeouts and reviews) goes to the team's `unattributed`.
#
# Moment importance (per contract): expected |change in home WP on the next
# play| / league reference. The expectation reuses the in-game model's own form:
# z = qnorm(homeWp) and f = fraction of regulation left; over the next play the
# lead moves by a normal amount with variance sigma^2 * dt, so
# z' = (z * sqrt(f) + e * sqrt(dt)) / sqrt(f - dt), e ~ N(0, 1), with dt the
# league's average game time per play (measured from the archives). The
# expectation is taken on a fixed normal grid. Neutral change = d / max(importance,
# floor).
#
# Reliability sample unit (front-office#402): possessions on the floor. A
# possession ends when the ball changes team; it is counted for the ten players
# on the floor at that play.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

# NULL-only fallback, named so it does not replace logging_utils.R's hardened %||%
# when the pipeline sources this file into the global environment.
`%or%` <- function(a, b) if (is.null(a)) b else a

WPA_SCHEMA_VERSION <- 1L
# Clock settings come from R/live_wp.R (the in-game model) so the two cannot drift.
if (!exists("LIVE_REGULATION_SEC")) stop("R/wpa.R: source R/live_wp.R first (clock settings).")
WPA_REGULATION_SEC <- LIVE_REGULATION_SEC                    # 2400: four 10-minute quarters
WPA_PERIOD_SEC <- LIVE_REGULATION_PERIOD_SEC                 # 600
WPA_OT_SEC <- LIVE_OT_PERIOD_SEC                             # 300
WPA_REGULATION_PERIODS <- LIVE_REGULATION_PERIODS            # 4
WPA_NEUTRAL_FLOOR <- 0.1          # contract proposal (WP-0)
WPA_TOP_GAMES <- 5L               # contract proposal (WP-0)
WPA_DIGITS <- 4L                  # contract rounding
WPA_WP_DIGITS <- 6L               # curve values in the game files
WPA_RELIABILITY_BARS <- c(ranked = 0.7, early_read = 0.5)   # owner rule, 2026-12-09
WPA_MIN_PLAYERS <- 30L            # same floor as tools/leader_reliability_study.R
WPA_SAMPLE_UNIT <- "possessions"       # front-office#402

# The proposed method choices, published in wpa_methodology.json so the owner
# can confirm or change each one.
WPA_PROPOSED <- list(
  list(key = "assist_split", text = "A made shot with an assist: shooter and assister share the offense credit equally."),
  list(key = "event_weight", text = "A play that names a defender: the named defenders get half of the defending team's change (defense, named events) and the five on the floor share the other half (defense, on-floor shared). Half is NBA's clutch hybrid split (config.R WNBA_WPA_EVENT_WEIGHT)."),
  list(key = "no_named_offence", text = "A play that names nobody on the team with the ball (team rebound, shot-clock or 8-second violation): the five on the floor share it, counted in offense."),
  list(key = "admin_plays", text = "Timeouts, substitutions, reviews, challenges, period ends and delay-of-game plays name nobody who acted: their change goes to the five on the floor of each team by side of the ball (offense or on-floor shared)."),
  list(key = "unattributed", text = "When the five on the floor or the side with the ball cannot be rebuilt from the play-by-play, the change goes to the team's unattributed value."),
  list(key = "importance_dt", text = "Moment importance uses the league's average game time per play as the length of the next play."),
  list(key = "sample_unit", text = "Reliability sample unit: possessions on the floor (a possession ends when the ball changes team and counts for the ten players on the floor)."),
  list(key = "box_source", text = "Names, positions and starters come from the ESPN player box scores of the same games (wehoop::load_wnba_player_box()); the WNBA site publishes no per-game box files.")
)

# ---- Play classification ------------------------------------------------------

# ESPN's WNBA feed also has "Reset Timeout", "No Timeout", "Ref-Initiated Review (...)",
# "Coach's Challenge (...)" and a lower-case "ejection"; matched case-insensitively.
WPA_ADMIN_RE <- "(?i)Substitution|Timeout|End Period|End Game|Challenge|Review|Delay of Game|Delay Technical|No Violation|No Turnover|Ejection"
# The acting (named) player is on the defending team: offence is the other side.
WPA_DEFENCE_ACT_RE <- "^(Defensive Rebound|Shooting Foul|Personal Foul|Personal Take Foul|Transition Take Foul|Kicked Ball|Defensive Goaltending|Defensive 3-Seconds Technical)$"
# Fouls and violations that either side can commit: side of the ball from possession.
WPA_POSS_BASED_RE <- "Loose Ball Foul|Away from Play Foul|Technical|Flagrant|Double Personal Foul|^Lane$|^Jump Ball$|Flopping"
# Named appearances that do not show a player is on the floor (bench technicals).
WPA_LINEUP_IGNORE_RE <- "(?i)Technical|Ejection"

wpa_play_class <- function(type) {
  t <- as.character(type %or% "")
  if (grepl(WPA_ADMIN_RE, t, perl = TRUE)) return("admin")
  if (grepl(WPA_DEFENCE_ACT_RE, t)) return("defence_act")
  if (grepl(WPA_POSS_BASED_RE, t)) return("poss_based")
  "offence"
}

wpa_other <- function(side) if (is.na(side)) NA_character_ else if (side == "home") "away" else "home"

#' Team with the ball after the play (approximate, from the play type).
wpa_next_possession <- function(play, poss) {
  t <- play$type
  side <- play$side
  if (identical(t, "Jumpball") && length(play$sides) >= 3L && !is.na(play$sides[3])) return(play$sides[3])
  if (is.na(side)) return(poss)
  if (t %in% c("Defensive Rebound", "Offensive Rebound")) return(side)
  if (grepl("Turnover|Traveling|Offensive Foul|Offensive Charge", t)) return(wpa_other(side))
  if (grepl("^Free Throw", t)) {
    if (grepl("Technical", t)) return(poss)
    last <- grepl("1 of 1|2 of 2|3 of 3", t)
    return(if (isTRUE(play$scoring) && last) wpa_other(side) else side)
  }
  if (isTRUE(play$shooting)) return(if (isTRUE(play$scoring)) wpa_other(side) else side)
  poss
}

# ---- Time and importance ---------------------------------------------------------

#' Fraction of regulation left (OT: OT clock / 2400), as R/live_wp.R.
wpa_remaining_fraction <- function(period, clock_sec) {
  p <- as.integer(period)
  c_sec <- pmax(0, as.numeric(clock_sec))
  sec <- ifelse(p <= WPA_REGULATION_PERIODS, (WPA_REGULATION_PERIODS - p) * WPA_PERIOD_SEC + pmin(c_sec, WPA_PERIOD_SEC),
                pmin(c_sec, WPA_OT_SEC))
  sec / WPA_REGULATION_SEC
}

.wpa_grid <- local({
  e <- seq(-6, 6, by = 0.05)
  w <- stats::dnorm(e)
  list(e = e, w = w / sum(w))
})

#' Expected |change in home WP| over the next play from state (wp, f), where the
#' play lasts dtf (fraction of regulation). Vectorised over wp and f.
wpa_expected_abs_change <- function(wp, f, dtf) {
  out <- numeric(length(wp))
  e <- .wpa_grid$e
  w <- .wpa_grid$w
  for (k in seq_along(wp)) {
    fk <- f[k]
    if (!is.finite(fk) || fk <= 0 || !is.finite(wp[k]) || wp[k] <= 0 || wp[k] >= 1) { out[k] <- 0; next }
    z <- stats::qnorm(wp[k])
    d <- min(dtf, fk)
    s <- z * sqrt(fk) + e * sqrt(d)
    after <- if (fk - d <= 1e-12) as.numeric(s > 0) + 0.5 * (s == 0) else stats::pnorm(s / sqrt(fk - d))
    out[k] <- sum(w * abs(after - wp[k]))
  }
  out
}

# ---- Reading the published inputs ---------------------------------------------

#' The game's players from the ESPN player box scores (one data frame for the
#' season, wehoop::load_wnba_player_box() columns): a named list by athlete id of
#' side, name, position and starter. Players listed as did-not-play are kept
#' (they cannot appear in the play-by-play anyway).
wpa_game_roster <- function(box, game_id) {
  if (is.null(box) || !nrow(box)) return(list())
  b <- box[as.character(box$game_id) == as.character(game_id), , drop = FALSE]
  roster <- list()
  for (i in seq_len(nrow(b))) {
    side <- as.character(b$home_away[i])
    if (!side %in% c("home", "away")) next
    pos <- as.character(b$athlete_position_abbreviation[i])
    roster[[as.character(b$athlete_id[i])]] <- list(
      side = side, name = as.character(b$athlete_display_name[i] %or% ""),
      position = if (is.na(pos)) "" else pos, starter = isTRUE(as.logical(b$starter[i])))
  }
  roster
}

#' One flow archive as plain vectors, joined to its box-score roster. NULL when
#' the archive has no curve.
wpa_read_game <- function(flow_path, box) {
  fl <- jsonlite::fromJSON(flow_path, simplifyVector = FALSE)
  if (!identical(fl$status, "final")) return(NULL)
  m <- fl$wpInputs$margin
  s <- fl$wpInputs$sigma
  if (is.null(m) || is.null(s)) return(NULL)
  plays <- fl$plays
  wp <- vapply(plays, function(p) if (is.null(p$homeWp)) NA_real_ else as.numeric(p$homeWp), numeric(1))
  if (length(plays) == 0L || anyNA(wp)) return(NULL)

  roster <- wpa_game_roster(box, fl$gameId)
  pl <- lapply(plays, function(p) {
    ids <- vapply(p$athleteIds %or% list(), as.character, character(1))
    sides <- vapply(p$wnba$athleteSides %or% list(), function(x) if (is.null(x)) NA_character_ else as.character(x), character(1))
    if (length(sides) < length(ids)) sides <- c(sides, rep(NA_character_, length(ids) - length(sides)))
    for (j in seq_along(ids)) if (is.na(sides[j]) && !is.null(roster[[ids[j]]])) sides[j] <- roster[[ids[j]]]$side
    nm <- vapply(p$wnba$athleteNames %or% list(), function(x) as.character(x %or% ""), character(1))
    list(order = as.integer(p$order), period = as.integer(p$period), clock = as.numeric(p$clockSec),
         side = if (is.null(p$side)) NA_character_ else as.character(p$side), type = as.character(p$type %or% ""),
         text = as.character(p$text %or% ""), scoring = isTRUE(p$scoring), shooting = isTRUE(p$wnba$shooting),
         ids = ids, sides = sides, names = nm)
  })
  hs <- as.numeric(fl$home$score); as_ <- as.numeric(fl$away$score)
  list(
    game_id = as.character(fl$gameId), game_date = as.character(fl$date), season = as.integer(fl$season),
    home = as.character(fl$home$abbr), away = as.character(fl$away$abbr),
    home_score = hs, away_score = as_,
    start = live_norm_cdf(as.numeric(m) / as.numeric(s)), wp = wp, plays = pl, roster = roster,
    home_end = if (hs > as_) 1 else if (hs < as_) 0 else 0.5
  )
}

# ---- Lineups -------------------------------------------------------------------

#' Five on the floor for each team before each play, rebuilt from substitutions.
#' Returns list(home = list per play (character(5) or NULL), away = ...).
wpa_lineups <- function(g) {
  n <- length(g$plays)
  out <- list(home = vector("list", n), away = vector("list", n))
  periods <- vapply(g$plays, `[[`, integer(1), "period")
  starters_p1 <- list(home = character(0), away = character(0))
  for (id in names(g$roster)) if (isTRUE(g$roster[[id]]$starter)) {
    sd <- g$roster[[id]]$side
    starters_p1[[sd]] <- c(starters_p1[[sd]], id)
  }
  prev_end <- list(home = NULL, away = NULL)
  for (per in sort(unique(periods))) {
    idx <- which(periods == per)
    for (team in c("home", "away")) {
      starters <- character(0)
      entered <- character(0)
      first_enter <- character(0)
      for (i in idx) {
        p <- g$plays[[i]]
        if (p$type == "Substitution" && length(p$ids) >= 2L) {
          if (!identical(p$sides[1], team)) next
          into <- p$ids[1]; outof <- p$ids[2]
          if (!(outof %in% entered) && !(outof %in% starters)) starters <- c(starters, outof)
          if (!(into %in% entered) && !(into %in% starters)) first_enter <- c(first_enter, into)
          entered <- c(entered, into)
        } else if (!grepl(WPA_ADMIN_RE, p$type, perl = TRUE) && !grepl(WPA_LINEUP_IGNORE_RE, p$type, perl = TRUE)) {
          for (j in seq_along(p$ids)) {
            if (!identical(p$sides[j], team)) next
            id <- p$ids[j]
            if (!(id %in% entered) && !(id %in% starters)) starters <- c(starters, id)
          }
        }
      }
      starters <- unique(starters)
      if (length(starters) < 5L) {
        pool <- if (per == 1L) starters_p1[[team]] else prev_end[[team]]
        cand <- setdiff(pool %or% character(0), c(starters, first_enter))
        if (length(starters) + length(cand) == 5L) starters <- c(starters, cand)
      }
      lineup <- if (length(starters) == 5L) starters else NULL
      for (i in idx) {
        out[[team]][i] <- list(lineup)
        p <- g$plays[[i]]
        if (!is.null(lineup) && p$type == "Substitution" && length(p$ids) >= 2L && identical(p$sides[1], team)) {
          into <- p$ids[1]; outof <- p$ids[2]
          lineup <- if (outof %in% lineup && !(into %in% lineup)) c(setdiff(lineup, outof), into) else NULL
        }
      }
      prev_end[[team]] <- lineup
    }
  }
  out
}

# ---- Attribution ----------------------------------------------------------------

#' Credit every play of one game. `importance` is per moment (state before each
#' play). Returns list(credits = data.frame(player_id, side, part, value, neutral),
#' unattributed = c(home, away), on_floor = data.frame(player_id, side, possessions)):
#' possessions on the floor, counted when the ball changes team, for the ten on
#' the floor at that play (the reliability sample unit, front-office#402).
wpa_attribute_game <- function(g, importance, event_weight, floor = WPA_NEUTRAL_FLOOR) {
  n <- length(g$plays)
  lineups <- wpa_lineups(g)
  cr_id <- character(0); cr_side <- character(0); cr_part <- character(0)
  cr_val <- numeric(0); cr_neu <- numeric(0)
  add <- function(ids, side, part, v, nv) {
    k <- length(ids)
    if (k == 0L) return(invisible())
    cr_id <<- c(cr_id, ids); cr_side <<- c(cr_side, rep(side, k)); cr_part <<- c(cr_part, rep(part, k))
    cr_val <<- c(cr_val, rep(v / k, k)); cr_neu <<- c(cr_neu, rep(nv / k, k))
  }
  unattr <- c(home = 0, away = 0)
  floor_counts <- list(home = list(), away = list())
  floor_ids <- character(0); floor_side <- character(0)

  poss <- NA_character_
  prev <- g$start
  for (i in seq_len(n)) {
    p <- g$plays[[i]]
    d <- g$wp[i] - prev
    prev <- g$wp[i]
    nd <- d / max(importance[i], floor)
    cls <- wpa_play_class(p$type)
    off <- switch(cls,
      admin = poss,
      defence_act = if (is.na(p$side)) poss else wpa_other(p$side),
      poss_based = if (!is.na(poss)) poss else p$side,
      offence = if (is.na(p$side)) poss else p$side)
    for (team in c("home", "away")) {
      sgn <- if (team == "home") 1 else -1
      c_v <- sgn * d; c_n <- sgn * nd
      lu <- lineups[[team]][[i]]
      if (c_v == 0 && c_n == 0) next
      if (is.na(off)) { unattr[team] <- unattr[team] + c_v; next }
      named <- if (cls == "admin") character(0) else unique(p$ids[!is.na(p$sides) & p$sides == team])
      if (team == off) {
        if (length(named)) add(named, team, "offense", c_v, c_n)
        else if (!is.null(lu)) add(lu, team, "offense", c_v, c_n)
        else unattr[team] <- unattr[team] + c_v
      } else {
        if (length(named)) {
          add(named, team, "defense_events", event_weight * c_v, event_weight * c_n)
          if (!is.null(lu)) add(lu, team, "defense_shared", (1 - event_weight) * c_v, (1 - event_weight) * c_n)
          else unattr[team] <- unattr[team] + (1 - event_weight) * c_v
        } else if (!is.null(lu)) {
          add(lu, team, "defense_shared", c_v, c_n)
        } else {
          unattr[team] <- unattr[team] + c_v
        }
      }
    }
    new_poss <- wpa_next_possession(p, poss)
    if (!is.na(poss) && !is.na(new_poss) && new_poss != poss) {
      for (team in c("home", "away")) {
        lu <- lineups[[team]][[i]]
        if (!is.null(lu)) { floor_ids <- c(floor_ids, lu); floor_side <- c(floor_side, rep(team, 5L)) }
      }
    }
    poss <- new_poss
  }
  # The curve's last play and the official result can disagree when the feed
  # misses a late correction (seen once: a play-by-play final of 124-125 against
  # an official 127-125). That jump names nobody, so it is team-level.
  residual <- (g$home_end %or% g$wp[n]) - g$wp[n]
  unattr <- unattr + c(home = residual, away = -residual)
  credits <- data.frame(player_id = cr_id, side = cr_side, part = cr_part, value = cr_val, neutral = cr_neu,
                        stringsAsFactors = FALSE)
  on_floor <- if (length(floor_ids)) {
    agg <- stats::aggregate(list(possessions = rep(1L, length(floor_ids))),
                            by = list(player_id = floor_ids, side = floor_side), FUN = sum)
    agg
  } else data.frame(player_id = character(0), side = character(0), possessions = integer(0))
  list(credits = credits, unattributed = unattr, on_floor = on_floor)
}

# ---- Per-game file ----------------------------------------------------------------

.r <- function(x, d = WPA_DIGITS) round(as.numeric(x), d)

#' Per-player totals for one game (one row per player).
wpa_game_players <- function(g, att) {
  cr <- att$credits
  ids <- unique(c(cr$player_id, att$on_floor$player_id))
  if (!length(ids)) return(data.frame())
  side_of <- function(id) {
    s <- cr$side[cr$player_id == id]
    if (!length(s)) s <- att$on_floor$side[att$on_floor$player_id == id]
    s[1]
  }
  rows <- lapply(ids, function(id) {
    sub <- cr[cr$player_id == id, , drop = FALSE]
    part_sum <- function(part, col) sum(sub[[col]][sub$part == part])
    side <- side_of(id)
    info <- g$roster[[id]]
    name <- info$name %or% ""
    if (!nzchar(name)) {
      for (p in g$plays) { j <- match(id, p$ids); if (!is.na(j) && nzchar(p$names[j] %or% "")) { name <- p$names[j]; break } }
    }
    data.frame(
      player_id = id, player_name = if (nzchar(name)) name else id,
      team = if (side == "home") g$home else g$away, side = side,
      position = if (!is.null(info) && nzchar(info$position)) info$position else "-",
      off = part_sum("offense", "value"), dev = part_sum("defense_events", "value"), dsh = part_sum("defense_shared", "value"),
      n_off = part_sum("offense", "neutral"), n_dev = part_sum("defense_events", "neutral"), n_dsh = part_sum("defense_shared", "neutral"),
      possessions = sum(att$on_floor$possessions[att$on_floor$player_id == id]),
      stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

#' The contract's per-game object.
wpa_game_payload <- function(g, players, att, importance, reference, generated_at, season_label,
                             floor = WPA_NEUTRAL_FLOOR) {
  home_end <- g$home_end
  start <- .r(g$start, WPA_WP_DIGITS)
  wp <- .r(g$wp, WPA_WP_DIGITS)
  wp[length(wp)] <- home_end
  imp <- .r(importance)
  moments <- lapply(seq_along(g$plays), function(i) list(
    order = g$plays[[i]]$order, period = g$plays[[i]]$period, clock_sec = g$plays[[i]]$clock,
    home_wp = wp[i], importance = imp[i]))
  # Excitement, peak and biggest swing from the published (rounded) values.
  before <- c(start, wp[-length(wp)])
  delta <- wp - before
  side_of <- function(x) ifelse(x > 0.5, 1L, ifelse(x < 0.5, -1L, 0L))
  lead_changes <- 0L
  prev_side <- side_of(start)
  for (x in wp) {
    s <- side_of(x)
    if (s != 0L && prev_side != 0L && s != prev_side) lead_changes <- lead_changes + 1L
    if (s != 0L) prev_side <- s
  }
  peak <- max(imp)
  k <- which.max(abs(delta))
  swing <- if (abs(delta[k]) > 0) {
    p <- g$plays[[k]]
    list(order = p$order, period = p$period, clock_sec = p$clock,
         home_wp_before = before[k], home_wp_after = wp[k], home_wp_change = .r(delta[k], WPA_WP_DIGITS),
         team = if (delta[k] > 0) g$home else g$away, player_ids = as.list(p$ids), description = p$text)
  } else NULL
  hc <- home_end - start
  rows <- lapply(seq_len(nrow(players)), function(i) {
    r <- players[i, ]
    list(player_id = r$player_id, player_name = r$player_name, team = r$team, position = r$position,
         wpa_offense = .r(r$off), wpa_defense_events = .r(r$dev), wpa_defense_shared = .r(r$dsh),
         wpa_total = .r(r$off + r$dev + r$dsh),
         wpa_neutral_offense = .r(r$n_off), wpa_neutral_defense_events = .r(r$n_dev),
         wpa_neutral_defense_shared = .r(r$n_dsh), wpa_neutral_total = .r(r$n_off + r$n_dev + r$n_dsh))
  })
  list(
    schema_version = WPA_SCHEMA_VERSION, sport = "wnba", season = season_label,
    game_id = g$game_id, game_date = g$game_date, generated_at = generated_at,
    home_team = g$home, away_team = g$away,
    parts_available = list(offense = TRUE, defense_events = TRUE, defense_shared = TRUE),
    home_wp_start = start, home_wp_end = home_end, neutral_importance_floor = floor,
    teams = list(
      list(team = g$home, side = "home", wp_change = .r(hc), unattributed = .r(att$unattributed[["home"]])),
      list(team = g$away, side = "away", wp_change = .r(-hc), unattributed = .r(att$unattributed[["away"]]))),
    players = rows,
    moment_importance = list(reference = signif(reference, 6), peak = peak,
                             peak_order = g$plays[[which(imp == peak)[1]]]$order, moments = moments),
    excitement = list(total_movement = .r(sum(abs(delta)), WPA_WP_DIGITS), lead_changes = lead_changes),
    biggest_swing = swing
  )
}

# ---- Reliability (split-half, NBA_analytics#253 method) ------------------------------

#' Split-half reliability curve. `pg` has key, game_date, game_id, units, value.
#' Each key's games are numbered in date order; odd games form half A, even
#' games half B. At sample size n the per-unit rate is computed on each half
#' from the shortest run of whole games reaching n units, and the halves are
#' correlated across keys (Pearson). r_sb = 2r / (1 + r) is the projected
#' reliability of 2n units.
wpa_split_half_curve <- function(pg, grid, min_players = WPA_MIN_PLAYERS) {
  pg <- pg[order(pg$key, pg$game_date, pg$game_id), , drop = FALSE]
  pg$idx <- stats::ave(seq_len(nrow(pg)), pg$key, FUN = seq_along)
  pg$half <- ifelse(pg$idx %% 2L == 1L, "A", "B")
  halves <- split(pg, list(pg$key, pg$half), drop = TRUE)
  cum <- lapply(halves, function(h) list(key = h$key[1], half = h$half[1], cu = cumsum(h$units), cv = cumsum(h$value)))
  res <- lapply(grid, function(n) {
    vals <- list(A = list(), B = list())
    for (h in cum) {
      j <- which(h$cu >= n)[1]
      if (!is.na(j)) vals[[h$half]][[h$key]] <- h$cv[j] / h$cu[j]
    }
    keys <- intersect(names(vals$A), names(vals$B))
    if (length(keys) < min_players) return(data.frame(n = n, r = NA_real_, r_sb = NA_real_, n_players = length(keys)))
    a <- unlist(vals$A[keys]); b <- unlist(vals$B[keys])
    r <- if (stats::sd(a) > 0 && stats::sd(b) > 0) stats::cor(a, b) else NA_real_
    data.frame(n = n, r = r, r_sb = if (is.na(r)) NA_real_ else 2 * r / (1 + r), n_players = length(keys))
  })
  do.call(rbind, res)
}

#' First grid size whose split-half r reaches `bar` (NULL when none does).
wpa_minimum <- function(curve, bar) {
  ok <- which(!is.na(curve$r) & curve$r >= bar)
  if (length(ok)) curve$n[ok[1]] else NULL
}

#' Display tier for a player (owner rule, 2026-12-09): "ranked" at or above the
#' ranked minimum, "early_read" at or above the early-read minimum, else "hidden".
wpa_tier <- function(sample_count, minimums) {
  if (!is.null(minimums$ranked) && sample_count >= minimums$ranked) return("ranked")
  if (!is.null(minimums$early_read) && sample_count >= minimums$early_read) return("early_read")
  "hidden"
}
