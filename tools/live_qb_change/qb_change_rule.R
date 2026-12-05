# ==============================================================================
# tools/live_qb_change/qb_change_rule.R - in-game QB-change rule (NFL_analytics#282)
#
# The ONE detection rule, used on history here and in the browser by
# web/lib/live/qbChange.ts (same rule, same cases; tests/test_live_qb_change.R and
# web/tests/unit/live/qbChange.test.ts run the same synthetic sequences on both):
#
#   Walk a team's counted pass attempts in play order. A pass by a passer who is not
#   a quarterback on the team's roster (trick play) is ignored entirely: it neither
#   extends nor breaks a streak. A pass by the pre-game starter clears the change and
#   resets the streak. A pass by another rostered quarterback extends his streak (a
#   different backup starts a new streak of 1); once one backup has thrown
#   min_passes in a row, the change is ACTIVE and stays active until the starter
#   throws again.
#
# Counted pass attempt (nflverse columns): play_type == "pass", pass_attempt == 1,
# sack != 1, a passer_player_id, and not a two-point try (desc has no "TWO-POINT
# CONVERSION ATTEMPT"). That leaves out sacks, scrambles (play_type "run", no passer),
# spikes (play_type "qb_spike"), kneels, two-point tries and plays wiped out by a
# penalty (play_type "no_play"). The browser parser drops the same plays from ESPN text.
#
# Starter in history: the team's first passer of the game (counted pass attempt) who is
# a rostered quarterback that season. Live: the `starter` the export writes (the starter
# the team-ratings engine assumed). Rostered quarterback in history: any player listed
# at position (or depth-chart position) QB on a roster of that season. A passer throwing
# for the team is on its roster by definition, so this is the team's roster without a
# team-abbreviation join (nflverse roster and play-by-play team codes differ for some
# relocated franchises in early seasons).
#
# Pure functions only; no side effects on source().
# ==============================================================================

# Logical vector: which play-by-play rows are counted pass attempts.
qbc_is_counted_pass <- function(pbp) {
  desc <- if ("desc" %in% names(pbp)) pbp$desc else rep("", nrow(pbp))
  pbp$play_type %in% "pass" & pbp$pass_attempt %in% 1 & !(pbp$sack %in% 1) &
    !is.na(pbp$passer_player_id) & !grepl("TWO-POINT CONVERSION ATTEMPT", desc, fixed = TRUE)
}

# The rule over one team's pass sequence.
#   passer: passer ids (or names) in order; is_qb: same length, TRUE = rostered QB;
#   starter: the pre-game starter's id (NA = none known: no change can be told apart).
# Returns a logical vector: is the change active AFTER each pass.
qbc_rule_states <- function(passer, is_qb, starter, min_passes) {
  n <- length(passer)
  out <- logical(n)
  if (!n) return(out)
  if (length(is_qb) != n) stop("qbc_rule_states(): passer and is_qb differ in length")
  if (length(starter) != 1L || is.na(starter)) return(out)
  active <- FALSE
  streak_id <- NA_character_
  streak_n <- 0L
  for (i in seq_len(n)) {
    p <- passer[i]
    if (isTRUE(is_qb[i]) && !is.na(p)) {
      if (identical(p, starter)) {
        active <- FALSE
        streak_id <- NA_character_
        streak_n <- 0L
      } else {
        if (identical(p, streak_id)) streak_n <- streak_n + 1L else { streak_id <- p; streak_n <- 1L }
        if (streak_n >= min_passes) active <- TRUE
      }
    }
    out[i] <- active
  }
  out
}

# History starter: first counted passer who is a rostered QB (NA if none).
qbc_history_starter <- function(passer, is_qb) {
  i <- which(is_qb & !is.na(passer))
  if (length(i)) passer[i[1]] else NA_character_
}

# Per-row change flags for one game. g: one game's play-by-play in play order (play_id),
# with posteam, home_team, away_team, play_type, pass_attempt, sack, passer_player_id, desc.
# qb_ids: rostered QB gsis ids for the season.
# Returns list(home_active, away_active) - the state AT THE SNAP of each row (set by passes on
# earlier rows only) - and `events`: one row per team whose change switched on at least once,
# with the first trigger row and whether the starter came back later.
qbc_game_flags <- function(g, qb_ids, min_passes) {
  n <- nrow(g)
  counted <- qbc_is_counted_pass(g)
  flags <- list(home_active = logical(n), away_active = logical(n))
  events <- list()
  for (side in c("home", "away")) {
    team <- g[[paste0(side, "_team")]][1]
    rows <- which(counted & g$posteam %in% team)
    if (!length(rows)) next
    passer <- as.character(g$passer_player_id[rows])
    is_qb <- passer %in% qb_ids
    starter <- qbc_history_starter(passer, is_qb)
    st <- qbc_rule_states(passer, is_qb, starter, min_passes)
    # state at the snap of row r = state after the last counted pass on a row before r
    after <- rep(NA, n)
    after[rows] <- st
    at_snap <- logical(n)
    cur <- FALSE
    for (r in seq_len(n)) {
      at_snap[r] <- cur
      if (!is.na(after[r])) cur <- after[r]
    }
    flags[[paste0(side, "_active")]] <- at_snap
    if (any(st)) {
      k <- which(st)[1]
      cleared <- any(!st[k:length(st)])
      events[[side]] <- data.frame(
        side = side, team = team, starter = starter,
        backup = passer[k], trigger_row = rows[k], starter_returned = cleared,
        stringsAsFactors = FALSE)
    }
  }
  flags$events <- if (length(events)) do.call(rbind, events) else NULL
  flags
}

# Remaining-time fraction f of the live formula, mirroring web/lib/live/liveWp.ts
# remainingFraction(): regulation seconds left over regulation length, or in overtime the
# current OT period's clock (capped at the OT period length) over regulation length.
qbc_remaining_fraction <- function(qtr, quarter_seconds_remaining,
                                   game_minutes = NFL_GAME_MINUTES,
                                   ot_period_sec = LIVE_QB_CHANGE_OT_PERIOD_SEC) {
  reg_sec <- game_minutes * 60
  q_sec <- reg_sec / 4
  clock <- pmax(0, quarter_seconds_remaining)
  secs <- ifelse(qtr <= 4, (4 - qtr) * q_sec + pmin(clock, q_sec), pmin(clock, ot_period_sec))
  secs / reg_sec
}

# Today's live formula (web/lib/live/liveWp.ts liveHomeWp, state 'in'): P(home win) =
# Phi((lead + m f) / (sigma sqrt(f))); f <= 0 settles on the lead.
qbc_live_wp <- function(lead, margin, f, sigma = NFL_MARGIN_SIGMA) {
  n <- max(length(lead), length(margin), length(f))
  lead <- rep_len(lead, n); margin <- rep_len(margin, n); f <- rep_len(f, n)
  p <-stats::pnorm((lead + margin * f) / (sigma * sqrt(pmax(f, .Machine$double.eps))))
  ifelse(f <= 0, ifelse(lead > 0, 1, ifelse(lead < 0, 0, 0.5)), p)
}

# Contract section 5: an active change lowers that team's pre-game margin by shift_pts
# (home: margin - shift; away: margin + shift).
qbc_adjust_margin <- function(margin, home_active, away_active, shift_pts) {
  margin - shift_pts * as.numeric(home_active) + shift_pts * as.numeric(away_active)
}

# Play-text short name ("P.Mahomes"), the form nflverse passer_player_name and ESPN play text
# use: first letter of the name the player goes by (football_name, else first_name), a dot,
# and the last name without a generational suffix. Returns list(short, variants): variants
# adds the suffixed form ("M.Penix Jr.") in case a feed keeps it.
QBC_NAME_SUFFIX_RE <- "\\s+(Jr\\.?|Sr\\.?|II|III|IV|V)$"
qbc_short_name <- function(football_name, first_name, last_name) {
  nm <- ifelse(!is.na(football_name) & nzchar(trimws(football_name)), football_name, first_name)
  initial <- substr(gsub("[^A-Za-z]", "", nm), 1, 1)
  last_full <- trimws(last_name)
  last <- trimws(sub(QBC_NAME_SUFFIX_RE, "", last_full))
  short <- paste0(initial, ".", last)
  variants <- lapply(seq_along(short), function(i) unique(c(short[i], paste0(initial[i], ".", last_full[i]))))
  list(short = short, variants = variants)
}
