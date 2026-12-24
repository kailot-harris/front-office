# ==============================================================================
# R/wpa.R - NFL season Win Probability Added per player (front-office#400, WP-2)
#
# Contract: front-office docs/win-probability-added.md (WP-0, front-office#342).
# Reference build: NBA_analytics R/wpa.R (front-office#343); this file keeps its
# shape (read, attribute, per-game payload, split-half) with the NFL rules.
# Base R + jsonlite only. Constants come from config.R (WPA_* and LIVE_WP_*).
#
# Input: the game-flow archives web/public/data/flow/<espn event id>.json. Every
# play carries homeWp, the site's own situation-model home win probability
# (web/lib/live/situationWp.ts via web/scripts/archive-flow.mjs), and the named
# players with their roles (nfl.participants). No new win-probability model is
# fitted and no outside provider's win-probability column is read: every change
# credited here is a difference of two published homeWp values.
#
# Per play, d = homeWp(after) - homeWp(before); the first play starts from the
# curve's pregame value pnorm(margin / sigma) (the flow tab's kickoff point).
# Home gets +d and away -d, so each team's sum is its result minus the pregame
# expectation. A team's change on a play goes to named players by the rules of
# issue #400, or to the team's `unattributed` value:
#
#   Scrimmage plays (side with the ball = the play's `side`):
#     offence  - completions and incompletions: passer 1/2, targeted receiver
#                1/2; interceptions and sacks: passer; rushes: rusher. A pass
#                with no named target goes to the passer. Interception or sack
#                is read from the type and participant roles (wpa_pass_outcome,
#                NFL_analytics#474), the sentence only as a provider-text fall-back.
#     defence  - the named defenders (tackler, assisted tackler, sacker, pass
#                defender, forced fumble, recoverer, interceptor/returner,
#                blocker, scorer) share it equally (ASSUMPTION 1). No named
#                defender: unattributed.
#   Kickoffs and punts (kicking side = the play's `side`):
#     receiving side - returner (wpa_offense, ASSUMPTION 3); else a blocker or
#                recoverer (wpa_defense_events); else unattributed.
#     kicking side   - coverage tacklers / recoverers (wpa_defense_events,
#                ASSUMPTION 3); else unattributed. Kickers and punters get none.
#   Field goals: kicker (wpa_offense); the other side's blocker or returner
#     (wpa_defense_events), else unattributed.
#   Penalties (ASSUMPTION 2): a Penalty play, a play wiped out (noPlay) and a
#     play with a penalty enforced during it (an entry enforced at a spot) go
#     wholly to unattributed, read from the structured fields of
#     NFL_analytics#463 (see wpa_play_class; the sentence only when an old
#     archive has no fields). Declined penalties and fouls enforced between
#     downs leave the play to its players.
#   Timeouts, two-minute warnings and period ends: unattributed.
#   No shared on-field part: the feed names only players involved in a play.
#
# Extra points and two-point tries are inside the touchdown's row in the feed
# (one homeWp for touchdown plus try), so they cannot be split from the
# touchdown and go with it to the touchdown's players.
#
# Moment importance (contract): expected |change in home WP on the next play| /
# league reference, with the NBA build's form: z = qnorm(homeWp), f = fraction of
# regulation left; over the next play the scaled lead moves by a normal amount
# with variance dt, so z' = (z * sqrt(f) + e * sqrt(dt)) / sqrt(f - dt),
# e ~ N(0, 1), with dt the league's average game time per play. Neutral change =
# d / max(importance, floor).
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

`%||%` <- function(a, b) if (is.null(a)) b else a

# ---- Play classification ------------------------------------------------------

WPA_ADMIN_RE <- "Timeout|Two-minute warning|^End "
WPA_PENALTY_WIPED_RE <- "No Play|NULLIFIED"
WPA_DEFENDER_ROLES <- c("tackler", "assistedBy", "sackedBy", "passDefender", "forcedBy",
                        "recoverer", "blocker", "returner", "scorer")
WPA_COVERAGE_ROLES <- c("tackler", "assistedBy", "forcedBy", "recoverer")
WPA_RETURN_FALLBACK_ROLES <- c("blocker", "recoverer", "scorer")
WPA_FG_DEFENCE_ROLES <- c("blocker", "returner", "tackler", "assistedBy", "recoverer", "scorer")

#' "admin", "penalty", "field_goal", "kick" or "scrimmage".
#'
#' Penalty credit (NFL_analytics#464, front-office#505) reads the structured
#' play fields of NFL_analytics#463 when the archive carries them: a flagged play
#' is a penalty play when it is a no-play, when an entry was enforced at a spot,
#' when an entry's ruling is unknown (no enforcement stored), or when a penalty
#' fact was left out (penaltyOmitted, NFL_analytics#470). Declined, offsetting
#' without enforcement, superseded, placed and between-downs entries leave the
#' play to its players. `fields` is NULL when the archive has none of penalties,
#' noPlay and penaltyOmitted on this play (archives written before #463, or a
#' flagged play whose sentence held no clause); only then is the old rule on the
#' sentence used, as a fall-back (to be removed in NBA_analytics#593). The
#' fall-back runs on the provider's own sentence only: when the archive holds
#' site-written text (`site_text`, a top-level textVersion), a flagged play with
#' no fields fails closed as a penalty play (credited to no one; counted by
#' wpa_read_game), because site text carries no provider words to match.
wpa_play_class <- function(type, text = "", penalty = FALSE, fields = NULL, site_text = FALSE) {
  t <- as.character(type %||% "")
  if (grepl(WPA_ADMIN_RE, t)) return("admin")
  if (t == "Penalty") return("penalty")
  if (isTRUE(penalty)) {
    if (!is.null(fields)) {
      if (wpa_penalty_from_fields(fields)) return("penalty")
    } else if (!isFALSE(site_text) || wpa_penalty_from_text(text)) return("penalty")
  }
  if (grepl("Field Goal", t)) return("field_goal")
  if (grepl("Kickoff|Punt", t)) return("kick")
  "scrimmage"
}

#' The structured rule: TRUE when the play's change goes to unattributed.
wpa_penalty_from_fields <- function(fields) {
  if (isTRUE(fields$noPlay) || isTRUE(fields$penaltyOmitted)) return(TRUE)
  for (e in fields$penalties %||% list()) {
    enf <- e$enforcement
    if (is.null(enf) || identical(as.character(enf), "spot")) return(TRUE)
  }
  FALSE
}

#' The old rule on the sentence (fall-back only, when the play has no fields).
wpa_penalty_from_text <- function(text) {
  x <- as.character(text %||% "")
  if (grepl(WPA_PENALTY_WIPED_RE, x)) return(TRUE)
  enforced <- gregexpr("enforced[^.]*", x)[[1]]
  if (enforced[1] > 0L) {
    parts <- regmatches(x, list(enforced))[[1]]
    if (any(!grepl("between downs", parts))) return(TRUE)
  }
  FALSE
}

#' The structured penalty fields of one archived play block (`p$nfl`), or NULL
#' when it carries none of them.
wpa_play_fields <- function(nfl) {
  if (is.null(nfl) || !any(c("penalties", "noPlay", "penaltyOmitted") %in% names(nfl))) return(NULL)
  list(penalties = nfl$penalties %||% list(), noPlay = isTRUE(nfl$noPlay), penaltyOmitted = isTRUE(nfl$penaltyOmitted))
}

wpa_other <- function(side) if (is.na(side)) NA_character_ else if (side == "home") "away" else "home"

# ---- Time and importance ---------------------------------------------------------

#' Fraction of regulation left (overtime: OT clock / regulation), as the live model.
wpa_remaining_fraction <- function(period, clock_sec, reg_periods = LIVE_WP_REG_PERIODS,
                                   period_sec = LIVE_WP_PERIOD_SEC, ot_sec = LIVE_WP_OT_PERIOD_SEC) {
  p <- as.integer(period)
  c_sec <- pmax(0, as.numeric(clock_sec))
  sec <- ifelse(p <= reg_periods, (reg_periods - p) * period_sec + pmin(c_sec, period_sec), pmin(c_sec, ot_sec))
  sec / (reg_periods * period_sec)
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

.chr <- function(x) if (is.null(x)) NA_character_ else as.character(x)

#' One flow archive as plain vectors. `team_map` maps ESPN abbreviations to the
#' site's (nflverse) team codes. NULL when the game is not final or has no curve.
wpa_read_game <- function(flow_path, team_map) {
  fl <- jsonlite::fromJSON(flow_path, simplifyVector = FALSE)
  if (!identical(fl$status, "final")) return(NULL)
  m <- fl$wpInputs$margin
  s <- fl$wpInputs$sigma
  if (is.null(m) || is.null(s)) return(NULL)
  plays <- fl$plays
  wp <- vapply(plays, function(p) if (is.null(p$homeWp)) NA_real_ else as.numeric(p$homeWp), numeric(1))
  if (length(plays) == 0L || anyNA(wp)) return(NULL)
  code <- function(abbr) {
    v <- team_map[[as.character(abbr)]]
    if (is.null(v)) stop("wpa_read_game: no site team code for ESPN abbreviation ", abbr, " in ", basename(flow_path))
    v
  }
  pl <- lapply(plays, function(p) {
    parts <- p$nfl$participants %||% list()
    list(order = as.integer(p$order), period = as.integer(p$period), clock = as.numeric(p$clockSec),
         side = .chr(p$side), type = as.character(p$type %||% ""), text = as.character(p$text %||% ""),
         penalty = isTRUE(p$nfl$penalty), fields = wpa_play_fields(p$nfl),
         ids = vapply(parts, function(r) .chr(r$athleteId), character(1)),
         roles = vapply(parts, function(r) .chr(r$role), character(1)),
         sides = vapply(parts, function(r) .chr(r$side), character(1)),
         names = vapply(parts, function(r) as.character(r$name %||% ""), character(1)),
         athlete_ids = vapply(p$athleteIds %||% list(), as.character, character(1)))
  })
  # Site-written text (NBA_analytics#590 producer) is marked by a top-level textVersion. Any
  # textVersion key counts, null included (fail closed, as web/lib/flow/gate.ts refuses it);
  # the name is matched exactly, so a look-alike key such as textVersionX does not.
  site_text <- "textVersion" %in% names(fl)
  for (i in seq_along(pl)) pl[[i]]$site_text <- site_text
  if (site_text) {
    blind <- sum(vapply(pl, function(p) isTRUE(p$penalty) && is.null(p$fields) && p$type != "Penalty", logical(1)))
    if (blind > 0L) message(sprintf("wpa_read_game: %s: %d flagged play(s) without penalty fields in a site-text archive credited to no one",
                                    basename(flow_path), blind))
  }
  hs <- as.numeric(fl$home$score); as_ <- as.numeric(fl$away$score)
  g <- list(
    site_text = site_text, game_id = as.character(fl$gameId), game_date = as.character(fl$date), season = as.integer(fl$season),
    home = code(fl$home$abbr), away = code(fl$away$abbr),
    start = stats::pnorm(as.numeric(m) / as.numeric(s)), wp = wp, plays = pl,
    home_end = if (hs > as_) 1 else if (hs < as_) 0 else 0.5
  )
  g$player_side <- wpa_player_sides(g)
  g$player_name <- wpa_player_names(g)
  g
}

#' Each named player's side in one game: the side the feed gives them most often
#' (a few participant rows carry no side).
wpa_player_sides <- function(g) {
  ids <- unlist(lapply(g$plays, `[[`, "ids"))
  sides <- unlist(lapply(g$plays, `[[`, "sides"))
  keep <- !is.na(ids) & !is.na(sides) & sides %in% c("home", "away")
  if (!any(keep)) return(character(0))
  tab <- table(ids[keep], sides[keep])
  out <- colnames(tab)[apply(tab, 1L, which.max)]
  names(out) <- rownames(tab)
  out
}

wpa_player_names <- function(g) {
  ids <- unlist(lapply(g$plays, `[[`, "ids"))
  nm <- unlist(lapply(g$plays, `[[`, "names"))
  keep <- !is.na(ids) & nzchar(nm)
  out <- nm[keep][!duplicated(ids[keep])]
  names(out) <- ids[keep][!duplicated(ids[keep])]
  out
}

# ---- Attribution ----------------------------------------------------------------

#' Named players of `team` with any of `roles` on play `p` (unique, in feed order).
wpa_named <- function(p, team, roles, player_side) {
  if (!length(p$ids)) return(character(0))
  ok <- !is.na(p$ids) & p$roles %in% roles
  ids <- unique(p$ids[ok])
  ids[!is.na(player_side[ids]) & player_side[ids] == team]
}

#' Who gets the offence's change on a pass play with a named passer
#' (NFL_analytics#474, front-office#505): "passer" (interception or sack: the
#' whole change), "split" (passer and receiver) or "unknown" (credited to no one).
#'
#' Structured fields first: the play type, a `sackedBy` participant, or a
#' `returner` on the other side from the passer (an interception return). The
#' roles decide unless a returner's side is not known; only then is the sentence
#' read, and only when the archive holds the provider's own text. On a site-text
#' archive (`site_text`) such a play fails closed as "unknown": the offence's
#' change goes to `unattributed`, because giving it to the passer alone or
#' sharing it with the receiver would each be a guess (counted by
#' wpa_attribute_game). Only a site_text of exactly FALSE counts as provider
#' text (NA, NULL or a string fail closed). A fall-back result carries
#' attr(, "fallback") = TRUE so the harness can count it.
#'
#' Known gap: a real sack whose feed row names no `sackedBy` and whose type is
#' not a sack type (2 of 15,492 pass plays on the 224 archives, both Fumble
#' Recovery (Own)) is labelled "split". Credit is unchanged there only because
#' no receiver is named; no structured field found so far tells these apart from
#' a fumbled exchange, so the sentence is not read for them.
wpa_pass_outcome <- function(p, ball, player_side) {
  if (grepl("Interception|Sack", p$type)) return("passer")
  roles <- p$roles %||% character(0)
  if (any(roles == "sackedBy", na.rm = TRUE)) return("passer")
  ret <- p$ids[!is.na(p$ids) & !is.na(roles) & roles == "returner"]
  if (!length(ret)) return("split")
  rs <- unname(player_side[ret])
  if (any(!is.na(rs) & rs != ball)) return("passer")
  if (!anyNA(rs)) return("split")
  if (!isFALSE(p$site_text)) return("unknown")
  structure(if (wpa_pass_outcome_from_text(p$text)) "passer" else "split", fallback = TRUE)
}

#' The old rule on the sentence (fall-back only, provider text only).
wpa_pass_outcome_from_text <- function(text) grepl("INTERCEPTED|sacked", as.character(text %||% ""))

#' Credit split for one team on one play: list of list(ids, part, share), shares
#' summing to 1, or an empty list (the change goes to `unattributed`).
wpa_play_split <- function(p, team, cls, player_side) {
  ball <- p$side
  if (cls %in% c("admin", "penalty") || is.na(ball)) return(list())
  named <- function(roles) wpa_named(p, team, roles, player_side)
  one <- function(ids, part) if (length(ids)) list(list(ids = ids, part = part, share = 1)) else list()
  if (cls == "scrimmage") {
    if (team != ball) return(one(named(WPA_DEFENDER_ROLES), "defense_events"))
    passer <- named("passer")
    if (length(passer)) {
      outcome <- wpa_pass_outcome(p, ball, player_side)
      if (outcome == "passer") return(one(passer, "offense"))
      if (outcome == "unknown") return(list())
      recv <- named("receiver")
      if (!length(recv)) return(one(passer, "offense"))
      return(list(list(ids = passer, part = "offense", share = 0.5), list(ids = recv, part = "offense", share = 0.5)))
    }
    return(one(named("rusher"), "offense"))
  }
  if (cls == "kick") {
    if (team == ball) return(one(named(WPA_COVERAGE_ROLES), "defense_events"))
    ret <- named("returner")
    if (length(ret)) return(one(ret, "offense"))
    return(one(named(WPA_RETURN_FALLBACK_ROLES), "defense_events"))
  }
  if (cls == "field_goal") {
    if (team == ball) return(one(named("kicker"), "offense"))
    return(one(named(WPA_FG_DEFENCE_ROLES), "defense_events"))
  }
  list()
}

#' Credit every play of one game. Returns list(credits = data.frame(player_id,
#' side, part, value, neutral, play), unattributed = c(home, away), classes).
wpa_attribute_game <- function(g, importance, floor = WPA_NEUTRAL_FLOOR) {
  n <- length(g$plays)
  rows <- vector("list", 2L * n)
  k <- 0L
  unattr <- c(home = 0, away = 0)
  classes <- character(n)
  prev <- g$start
  for (i in seq_len(n)) {
    p <- g$plays[[i]]
    d <- g$wp[i] - prev
    prev <- g$wp[i]
    nd <- d / max(importance[i], floor)
    cls <- wpa_play_class(p$type, p$text, p$penalty, p$fields, p$site_text)
    classes[i] <- cls
    for (team in c("home", "away")) {
      sgn <- if (team == "home") 1 else -1
      split <- wpa_play_split(p, team, cls, g$player_side)
      if (!length(split)) { unattr[team] <- unattr[team] + sgn * d; next }
      for (s in split) {
        m <- length(s$ids)
        k <- k + 1L
        rows[[k]] <- list(player_id = s$ids, side = rep(team, m), part = rep(s$part, m),
                          value = rep(sgn * d * s$share / m, m), neutral = rep(sgn * nd * s$share / m, m),
                          play = rep(i, m))
      }
    }
  }
  if (!isFALSE(g$site_text)) {
    blind <- sum(vapply(seq_len(n), function(i) {
      p <- g$plays[[i]]
      classes[i] == "scrimmage" && !is.na(p$side) && length(wpa_named(p, p$side, "passer", g$player_side)) > 0L &&
        wpa_pass_outcome(p, p$side, g$player_side) == "unknown"
    }, logical(1)))
    if (blind > 0L) message(sprintf("wpa_attribute_game: %s: %d pass play(s) with a returner of unknown side in a site-text archive; offence credited to no one",
                                    g$game_id %||% "?", blind))
  }
  # The curve's last play and the official result can disagree (a late
  # correction the feed missed); that jump names nobody, so it is team-level.
  residual <- g$home_end - g$wp[n]
  unattr <- unattr + c(home = residual, away = -residual)
  rows <- rows[seq_len(k)]
  col <- function(name, empty) if (k) unlist(lapply(rows, `[[`, name), use.names = FALSE) else empty
  credits <- data.frame(player_id = col("player_id", character(0)), side = col("side", character(0)),
                        part = col("part", character(0)), value = col("value", numeric(0)),
                        neutral = col("neutral", numeric(0)), play = col("play", integer(0)),
                        stringsAsFactors = FALSE)
  list(credits = credits, unattributed = unattr, classes = classes)
}

# ---- Per-game file ----------------------------------------------------------------

.r <- function(x, d = WPA_DIGITS) round(as.numeric(x), d)

#' Per-player totals for one game (one row per player). `people` maps the feed's
#' ESPN id to list(player_id, player_name, position) (the site's ids); players it
#' does not know keep the ESPN id and the feed's name.
wpa_game_players <- function(g, att, people = list()) {
  cr <- att$credits
  if (!nrow(cr)) return(data.frame())
  ids <- unique(cr$player_id)
  by_id <- split(cr, factor(cr$player_id, levels = ids))
  rows <- lapply(ids, function(id) {
    sub <- by_id[[id]]
    part_sum <- function(part, col) sum(sub[[col]][sub$part == part])
    side <- sub$side[1]
    who <- people[[id]]
    feed_name <- unname(g$player_name[id])
    data.frame(
      espn_id = id, player_id = who$player_id %||% id,
      player_name = who$player_name %||% (if (length(feed_name) && !is.na(feed_name)) feed_name else id),
      team = if (side == "home") g$home else g$away, side = side,
      position = who$position %||% "-",
      off = part_sum("offense", "value"), dev = part_sum("defense_events", "value"),
      n_off = part_sum("offense", "neutral"), n_dev = part_sum("defense_events", "neutral"),
      plays = length(unique(sub$play)), stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

#' The contract's per-game object. NFL fills offence and defence events; the
#' shared on-field part is not available (null in every row).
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
    feed_ids <- unique(p$ids[!is.na(p$ids)])
    site_ids <- if (nrow(players)) players$player_id[match(feed_ids, players$espn_id)] else rep(NA_character_, length(feed_ids))
    site_ids <- ifelse(is.na(site_ids), feed_ids, site_ids)
    list(order = p$order, period = p$period, clock_sec = p$clock,
         home_wp_before = before[k], home_wp_after = wp[k], home_wp_change = .r(delta[k], WPA_WP_DIGITS),
         team = if (delta[k] > 0) g$home else g$away, player_ids = as.list(site_ids), description = p$text)
  } else NULL
  hc <- home_end - start
  rows <- lapply(seq_len(nrow(players)), function(i) {
    r <- players[i, ]
    list(player_id = r$player_id, player_name = r$player_name, team = r$team, position = r$position,
         wpa_offense = .r(r$off), wpa_defense_events = .r(r$dev), wpa_defense_shared = NULL,
         wpa_total = .r(r$off + r$dev),
         wpa_neutral_offense = .r(r$n_off), wpa_neutral_defense_events = .r(r$n_dev),
         wpa_neutral_defense_shared = NULL, wpa_neutral_total = .r(r$n_off + r$n_dev))
  })
  list(
    schema_version = WPA_SCHEMA_VERSION, sport = "nfl", season = season_label,
    game_id = g$game_id, game_date = g$game_date, generated_at = generated_at,
    home_team = g$home, away_team = g$away,
    parts_available = list(offense = TRUE, defense_events = TRUE, defense_shared = FALSE),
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

# ---- Reliability (split-half, tools/leader_reliability_study.R method) ---------------

#' Split-half reliability curve. `pg` has key, game_date, game_id, units, value.
#' Each key's games are numbered in date order; odd games form half A, even
#' games half B. At sample size n the per-unit rate is computed on each half
#' from the shortest run of whole games reaching n units, and the halves are
#' correlated across keys (Pearson). r_sb = 2r / (1 + r).
wpa_split_half_curve <- function(pg, grid, min_players = WPA_MIN_PLAYERS_PER_POINT) {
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
