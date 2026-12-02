# ==============================================================================
# stint_clock_utils.R
# Per-game stint extraction for build_stint_dataset.R, kept free of hoopR and of
# file I/O so tests/test_stint_minutes.R can run it on a small fixture (#296).
#
# Game clock convention (docs/rotations_contract.md): `start_clock` and
# `end_clock` are elapsed game seconds since the opening tip. Periods 1-4 last
# 720 s, overtime periods 300 s, so 2880 is the end of regulation and a game
# lasts 48 + 5 * (periods - 4) minutes.
#
# Every period is split into back-to-back stints: the first starts at the
# period's start, each substitution run ends one stint and opens the next at the
# same clock, and the last stint ends at the period's end. A team's stint minutes
# therefore add up to the game length unless a period or stint had to be dropped
# (lineups that could not be pinned to two clean fives); check_stint_minutes()
# reports those games instead of hiding them.
# ==============================================================================

ESPN_ABBR_FIXUPS <- c(GS = "GSW", SA = "SAS", NY = "NYK", UTAH = "UTA",
                      NO = "NOP", WSH = "WAS")
NON_TEAM_ABBRS <- c("EAST", "WEST", "USA", "WORLD", "STARS", "STRIPES")

fix_abbr <- function(x) {
  x <- as.character(x)
  ifelse(x %in% names(ESPN_ABBR_FIXUPS), ESPN_ABBR_FIXUPS[x], x)
}

# ------------------------------------------------------------------------------
# Game clock
# ------------------------------------------------------------------------------
REG_PERIOD_SECONDS <- 720
OT_PERIOD_SECONDS <- 300
REG_PERIODS <- 4L

period_length_seconds <- function(period) {
  ifelse(period <= REG_PERIODS, REG_PERIOD_SECONDS, OT_PERIOD_SECONDS)
}

# Elapsed game seconds at the start of `period`.
period_start_seconds <- function(period) {
  ifelse(period <= REG_PERIODS,
         (period - 1) * REG_PERIOD_SECONDS,
         REG_PERIODS * REG_PERIOD_SECONDS + (period - REG_PERIODS - 1) * OT_PERIOD_SECONDS)
}

period_end_seconds <- function(period) period_start_seconds(period) + period_length_seconds(period)

game_length_minutes <- function(periods) 48 + 5 * pmax(0, periods - REG_PERIODS)

# Seconds left on the period clock for each event. hoopR carries the clock as
# clock_minutes + clock_seconds (seconds may be fractional under a minute); the
# "M:SS" display string is the fallback when those are missing.
clock_remaining_seconds <- function(g) {
  rem <- rep(NA_real_, nrow(g))
  if (all(c("clock_minutes", "clock_seconds") %in% names(g))) {
    rem <- as.numeric(g$clock_minutes) * 60 + as.numeric(g$clock_seconds)
  }
  if ("clock_display_value" %in% names(g)) {
    miss <- is.na(rem)
    if (any(miss)) {
      parts <- strsplit(as.character(g$clock_display_value[miss]), ":", fixed = TRUE)
      rem[miss] <- vapply(parts, function(p) {
        if (length(p) == 2) suppressWarnings(as.numeric(p[1]) * 60 + as.numeric(p[2]))
        else if (length(p) == 1) suppressWarnings(as.numeric(p[1]))
        else NA_real_
      }, numeric(1))
    }
  }
  rem
}

# Elapsed game seconds for each event, clamped into its period and made
# non-decreasing within the period so a feed glitch cannot produce a negative
# stint. Missing clocks inherit the previous event's clock (period start first).
event_elapsed_seconds <- function(g) {
  p <- as.integer(g$period_number)
  rem <- clock_remaining_seconds(g)
  len <- period_length_seconds(p)
  el <- period_start_seconds(p) + (len - pmin(pmax(rem, 0), len))
  out <- el
  for (pp in unique(p)) {
    idx <- which(p == pp)
    v <- el[idx]
    v[is.na(v)] <- -Inf
    v <- cummax(c(period_start_seconds(pp), v))[-1]
    out[idx] <- pmin(v, period_end_seconds(pp))
  }
  out
}

# ------------------------------------------------------------------------------
# Possession estimation
# ------------------------------------------------------------------------------
# Standard estimator over a span of play, summed across both teams and halved:
#   poss = FGA + 0.44*FTA + TOV - OREB
# Free throws are weighted 0.44 because only some FT trips end a possession.
IS_FT <- function(tt) grepl("Free Throw", tt, fixed = FALSE)

span_possessions <- function(type_text, shooting_play) {
  if (length(type_text) == 0) return(0)
  ft <- IS_FT(type_text)
  fga <- sum(shooting_play & !ft, na.rm = TRUE)
  fta <- sum(ft, na.rm = TRUE)
  tov <- sum(grepl("Turnover", type_text), na.rm = TRUE)
  oreb <- sum(type_text == "Offensive Rebound", na.rm = TRUE)
  max(0, (fga + 0.44 * fta + tov - oreb) / 2)
}

# ------------------------------------------------------------------------------
# Per-period starting lineups (#299)
# ------------------------------------------------------------------------------
# A player who records an event, or is substituted OUT, before having been
# substituted IN during the period must have started the period on court. That
# evidence alone pins most periods to five a side. When it does not:
#
#   * four or fewer: a starter played without recording anything before his
#     first substitution (typically a whole 5-minute overtime with no event).
#     The missing players are carried over from `carry`, the side's lineup at the
#     end of the previous period (for period 1, the box-score starters), when
#     exactly as many carry-over candidates remain as are missing. A candidate is
#     dropped if his first appearance in this period is being substituted IN
#     (he cannot have started).
#   * six or more: a substitution is missing or names the wrong player, so
#     someone who was not on the floor at the start looks like a starter. The
#     extras are the evidence players not in `carry`, used when they number
#     exactly the excess; failing that, the players whose only evidence before
#     their first substitution in is being named as substituted OUT (the
#     misattributed-sub signature), again only when they number the excess.
#
# Anything still not five is left unresolved (NULL) with a reason; the caller
# drops that period rather than guess, and the minutes check lists the game.
#
# Rows that are not evidence of being on the floor: technical fouls, ejections
# and delay technicals can name a bench player or a coach.
NOT_ON_FLOOR_EVIDENCE <- c("Technical Foul", "Double Technical Foul", "Hanging Technical Foul",
                           "Ejection", "Delay Technical", "Delay of Game")

period_start_evidence <- function(idx, type_text, is_sub, a1, a2, side_of) {
  entered <- character(0)
  ev <- character(0)       # starters in order of first evidence
  kind <- character(0)     # "event" or "sub_out" (first evidence kind, by player)
  first_in <- character(0) # players whose first appearance is being subbed in
  seen <- character(0)
  on_side <- function(p) !is.na(p) && !is.na(side_of[p])
  note <- function(p, k) {
    if (!(p %in% ev)) { ev <<- c(ev, p); kind[[p]] <<- k }
    else if (k == "event") kind[[p]] <<- "event"
  }
  for (i in idx) {
    if (is_sub[i]) {
      out_p <- a2[i]; in_p <- a1[i]
      if (on_side(out_p) && !(out_p %in% entered)) note(out_p, "sub_out")
      if (on_side(out_p)) seen <- union(seen, out_p)
      if (on_side(in_p)) {
        if (!(in_p %in% seen)) first_in <- union(first_in, in_p)
        seen <- union(seen, in_p)
        entered <- union(entered, in_p)
      }
    } else if (!(type_text[i] %in% NOT_ON_FLOOR_EVIDENCE)) {
      act <- a1[i]
      if (on_side(act)) {
        seen <- union(seen, act)
        if (!(act %in% entered)) note(act, "event")
      }
    }
  }
  list(ev = ev, kind = kind, first_in = first_in)
}

resolve_side_starters <- function(start, kind, first_in, carry) {
  n <- length(start)
  if (n == 5) return(list(five = start, how = "evidence"))
  if (n < 5) {
    if (is.null(carry) || length(carry) == 0)
      return(list(five = NULL, how = sprintf("%d starters from evidence, no lineup to carry over", n)))
    cand <- setdiff(carry, c(start, first_in))
    if (length(cand) == 5 - n) return(list(five = c(start, cand), how = "carried"))
    return(list(five = NULL, how = sprintf("%d starters from evidence, %d carry-over candidates for %d slot(s)",
                                           n, length(cand), 5 - n)))
  }
  extra <- if (!is.null(carry) && length(carry)) setdiff(start, carry) else character(0)
  if (length(extra) == n - 5) return(list(five = setdiff(start, extra), how = "dropped"))
  so <- start[unname(kind[start]) == "sub_out"]
  so_new <- if (length(extra)) intersect(so, extra) else so
  if (length(so_new) == n - 5) return(list(five = setdiff(start, so_new), how = "dropped"))
  if (length(so) == n - 5) return(list(five = setdiff(start, so), how = "dropped"))
  list(five = NULL, how = sprintf("%d starters from evidence, %d not in the carried lineup", n, length(extra)))
}

# player_id -> TRUE if on the home side. The box score states each athlete's
# team per game; a player missing from that game's box score (it happens: a
# rookie absent from one box but present in the feed) takes the side of the
# players he is substituted for or by, which are always teammates.
game_side_map <- function(g, roster) {
  side_of <- setNames(as.logical(roster$is_home), as.character(roster$player_id))
  sub <- g$type_text == "Substitution"
  a1 <- as.character(g$athlete_id_1[sub]); a2 <- as.character(g$athlete_id_2[sub])
  ok <- !is.na(a1) & !is.na(a2)
  a1 <- a1[ok]; a2 <- a2[ok]
  repeat {
    added <- FALSE
    for (k in seq_along(a1)) {
      s1 <- side_of[a1[k]]; s2 <- side_of[a2[k]]
      if (is.na(s1) && !is.na(s2)) { side_of[[a1[k]]] <- s2; added <- TRUE }
      else if (!is.na(s1) && is.na(s2)) { side_of[[a2[k]]] <- s1; added <- TRUE }
    }
    if (!added) break
  }
  side_of
}

# ------------------------------------------------------------------------------
# Per-game stint extraction
# ------------------------------------------------------------------------------
# g:      one game's play-by-play rows (hoopR columns).
# roster: data.frame with player_id and is_home for that game (box score), and
#         optionally `starter` (box-score starter flag, used for period 1).
# Returns one row per (stint x player on the floor), or NULL. Columns
# first_play / last_play give the stint's span of game_play_number (the rows
# whose events belong to it: see build_rotation_events.R). The attribute
# "unresolved" lists periods dropped because their lineups could not be pinned;
# "resolution" says how each side's starting five was found per period
# ("evidence", "carried" or "dropped", see resolve_side_starters()).
extract_game_stints <- function(g, roster) {
  g <- g[order(g$game_play_number), ]
  n <- nrow(g)
  if (n < 10) return(NULL)

  home_ab <- fix_abbr(g$home_team_abbrev[1])
  away_ab <- fix_abbr(g$away_team_abbrev[1])
  if (home_ab %in% NON_TEAM_ABBRS || away_ab %in% NON_TEAM_ABBRS) return(NULL)
  if (is.null(roster) || nrow(roster) == 0) return(NULL)

  side_of <- game_side_map(g, roster)
  box_starters <- if ("starter" %in% names(roster)) {
    st <- as.character(roster$player_id[as.logical(roster$starter) %in% TRUE])
    list(home = st[side_of[st]], away = st[!side_of[st]])
  } else NULL

  elapsed <- event_elapsed_seconds(g)
  # ESPN sometimes logs the substitutions made between periods right AFTER the
  # new period's opening jump ball (typically before an overtime). They took
  # effect before the tip, so that run of substitutions is moved ahead of the
  # jump ball. Nothing else is reordered.
  ord <- seq_len(n)
  for (jb in which(g$type_text %in% c("Jumpball", "Jump Ball"))) {
    pstart <- period_start_seconds(as.integer(g$period_number[jb]))
    if (elapsed[jb] > pstart) next
    k <- jb + 1L
    while (k <= n && g$type_text[k] == "Substitution" && elapsed[k] <= pstart &&
           g$period_number[k] == g$period_number[jb]) k <- k + 1L
    if (k > jb + 1L) {
      pos <- match(jb, ord)
      ord[pos:(pos + (k - jb) - 1L)] <- c((jb + 1L):(k - 1L), jb)
    }
  }
  g <- g[ord, ]
  elapsed <- elapsed[ord]

  is_sub <- g$type_text == "Substitution"
  a1 <- as.character(g$athlete_id_1)
  a2 <- as.character(g$athlete_id_2)
  play_no <- g$game_play_number
  game_periods <- max(as.integer(g$period_number), na.rm = TRUE)

  # Running score is post-event, so the score entering row i is the score at i-1.
  pre_home <- c(0, g$home_score[-n])
  pre_away <- c(0, g$away_score[-n])

  nm1 <- if ("athlete_name_1" %in% names(g)) as.character(g$athlete_name_1) else rep(NA_character_, n)
  nm2 <- if ("athlete_name_2" %in% names(g)) as.character(g$athlete_name_2) else rep(NA_character_, n)
  name_map <- c(setNames(nm1, a1), setNames(nm2, a2))
  name_map <- name_map[!is.na(names(name_map))]

  stints <- list()
  unresolved <- list()
  resolution <- list()
  carry <- list(home = if (!is.null(box_starters)) box_starters$home else NULL,
                away = if (!is.null(box_starters)) box_starters$away else NULL)

  for (p in sort(unique(g$period_number))) {
    idx <- which(g$period_number == p)
    if (length(idx) < 3) next

    # --- Who was on the floor when the period began ---------------------------
    evid <- period_start_evidence(idx, g$type_text, is_sub, a1, a2, side_of)
    st_home <- evid$ev[side_of[evid$ev]]
    st_away <- evid$ev[!side_of[evid$ev]]
    rh <- resolve_side_starters(st_home, evid$kind, evid$first_in, carry$home)
    ra <- resolve_side_starters(st_away, evid$kind, evid$first_in, carry$away)

    if (is.null(rh$five) || is.null(ra$five)) {
      why <- c(if (is.null(rh$five)) paste0(home_ab, ": ", rh$how),
               if (is.null(ra$five)) paste0(away_ab, ": ", ra$how))
      unresolved[[length(unresolved) + 1]] <- data.frame(
        game_id = as.character(g$game_id[1]), period = as.integer(p),
        reason = paste(why, collapse = "; "), stringsAsFactors = FALSE)
      carry <- list(home = NULL, away = NULL)
      next
    }

    home5 <- rh$five
    away5 <- ra$five
    resolution[[length(resolution) + 1]] <- data.frame(
      game_id = as.character(g$game_id[1]), period = as.integer(p),
      team = c(home_ab, away_ab), how = c(rh$how, ra$how), stringsAsFactors = FALSE)

    # A stint covers rows from..to and the clock span [t0, t1]. The clock span is
    # what gives it minutes; the rows give possessions and points. A stint with
    # neither possessions nor clock time carries nothing and is skipped. A stint
    # with clock time but no possessions is kept so the floor time is not lost.
    emit <- function(from, to, t0, t1) {
      rows <- if (to >= from) from:to else integer(0)
      poss <- span_possessions(g$type_text[rows], g$shooting_play[rows])
      # A zero-length stint is kept when its rows hold a shot, free throw,
      # rebound or turnover (build_rotation_events.R merges it into a neighbour);
      # with neither clock time nor events it carries nothing.
      has_events <- length(rows) > 0 && any(
        (as.logical(g$shooting_play[rows]) %in% TRUE) |
          grepl("Free Throw|Rebound|Turnover|Traveling", g$type_text[rows]))
      if (poss <= 0 && t1 <= t0 && !has_events) return(NULL)
      net <- if (length(rows)) (g$home_score[to] - pre_home[from]) - (g$away_score[to] - pre_away[from]) else 0
      list(poss = poss, net = net, home5 = home5, away5 = away5, period = p,
           start_clock = t0, end_clock = t1,
           first_play = if (length(rows)) play_no[from] else NA_real_,
           last_play = if (length(rows)) play_no[to] else NA_real_)
    }

    i <- idx[1]
    last <- idx[length(idx)]
    stint_start <- i
    t_start <- period_start_seconds(p)
    while (i <= last) {
      if (is_sub[i]) {
        t_cut <- max(t_start, elapsed[i])
        st <- emit(stint_start, i - 1, t_start, t_cut)
        if (!is.null(st)) stints[[length(stints) + 1]] <- st
        # Apply every substitution in this dead-ball run before reopening.
        j <- i
        while (j <= last && is_sub[j]) j <- j + 1
        run <- i:(j - 1)
        # First as a set: each player's last move in the run decides whether he
        # ends it on or off the floor. This absorbs a feed that names the wrong
        # player going out in one row of a multi-substitution run, as long as
        # the run as a whole leaves five a side.
        status <- character(0)
        for (r in run) {
          if (!is.na(a2[r])) status[[a2[r]]] <- "out"
          if (!is.na(a1[r])) status[[a1[r]]] <- "in"
        }
        set_apply <- function(five, home) {
          mine <- names(status)[!is.na(side_of[names(status)]) & side_of[names(status)] == home]
          new5 <- union(setdiff(five, mine[status[mine] == "out"]), mine[status[mine] == "in"])
          if (length(new5) == 5) new5 else NULL
        }
        h_set <- set_apply(home5, TRUE)
        a_set <- set_apply(away5, FALSE)
        # Otherwise one by one, skipping a row that would bring in a player
        # already on the floor or take out one who is not (which would place the
        # same column twice in one stint's design row).
        for (r in run) {
          p_in <- a1[r]; p_out <- a2[r]
          if (!is.na(p_in) && !is.na(p_out) && !is.na(side_of[p_in])) {
            if (side_of[[p_in]]) {
              if (is.null(h_set) && p_out %in% home5 && !(p_in %in% home5)) home5 <- c(setdiff(home5, p_out), p_in)
            } else {
              if (is.null(a_set) && p_out %in% away5 && !(p_in %in% away5)) away5 <- c(setdiff(away5, p_out), p_in)
            }
          }
        }
        if (!is.null(h_set)) home5 <- c(intersect(home5, h_set), setdiff(h_set, home5))
        if (!is.null(a_set)) away5 <- c(intersect(away5, a_set), setdiff(a_set, away5))
        stint_start <- j
        t_start <- t_cut
        i <- j
      } else {
        i <- i + 1
      }
    }
    st <- emit(stint_start, last, t_start, period_end_seconds(p))
    if (!is.null(st)) stints[[length(stints) + 1]] <- st
    # the lineups on the floor at the period's end carry into the next period
    carry <- list(home = home5, away = away5)
  }

  unresolved <- if (length(unresolved)) do.call(rbind, unresolved) else NULL
  if (length(stints) == 0) return(NULL)

  # Only stints with two complete, non-overlapping five-man lineups are usable by
  # the ridge design: a repeated player would mean one column counted twice.
  stints <- Filter(function(s) {
    length(s$home5) == 5 && length(s$away5) == 5 &&
      !anyDuplicated(c(s$home5, s$away5))
  }, stints)
  if (length(stints) == 0) return(NULL)

  # local_stint counts stints within the period from 1 (contract stint id).
  periods <- vapply(stints, function(s) as.integer(s$period), integer(1))
  local_n <- ave(seq_along(periods), periods, FUN = seq_along)

  out <- do.call(rbind, lapply(seq_along(stints), function(k) {
    s <- stints[[k]]
    players <- c(s$home5, s$away5)
    data.frame(
      game_id = as.character(g$game_id[1]),
      game_date = g$game_date[1],
      season = g$season[1],
      period = s$period,
      local_stint = local_n[k],
      player_id = players,
      player_name = unname(name_map[players]),
      team = c(rep(home_ab, 5), rep(away_ab, 5)),
      is_home = c(rep(TRUE, 5), rep(FALSE, 5)),
      possessions = s$poss,
      net_points = s$net,
      start_clock = s$start_clock,
      end_clock = s$end_clock,
      minutes = (s$end_clock - s$start_clock) / 60,
      game_periods = game_periods,
      first_play = s$first_play,
      last_play = s$last_play,
      stringsAsFactors = FALSE
    )
  }))
  attr(out, "unresolved") <- unresolved
  attr(out, "resolution") <- do.call(rbind, resolution)
  out
}

# ------------------------------------------------------------------------------
# Minutes check (#296)
# ------------------------------------------------------------------------------
# For every game and both teams: each team's stint minutes (counted once per
# stint, not per player row) against 48 + 5 per overtime. Returns one row per
# game x team with `ok`; nothing is dropped. A team missing entirely from a game
# that has stints for the other team is reported with 0 minutes.
#
# stints: rows of stint_lineups.rds (needs game_id, team, start_clock, end_clock,
#         game_periods, and stint_key or stint_id).
check_stint_minutes <- function(stints, tol_minutes = 0.01) {
  key <- if ("stint_key" %in% names(stints)) stints$stint_key else as.character(stints$stint_id)
  d <- unique(data.frame(game_id = as.character(stints$game_id), team = stints$team,
                         season = if ("season" %in% names(stints)) stints$season else NA,
                         key = key, start_clock = stints$start_clock,
                         end_clock = stints$end_clock, game_periods = stints$game_periods,
                         stringsAsFactors = FALSE))
  d$minutes <- (d$end_clock - d$start_clock) / 60
  # the same team must not be on the floor twice at once
  overlap <- tapply(seq_len(nrow(d)), paste(d$game_id, d$team), function(ix) {
    o <- order(d$start_clock[ix], d$end_clock[ix])
    s <- d$start_clock[ix][o]; e <- d$end_clock[ix][o]
    length(s) > 1 && any(s[-1] < e[-length(e)] - 1e-9)
  })
  agg <- aggregate(minutes ~ game_id + team, data = d, FUN = sum)
  meta <- unique(d[, c("game_id", "season", "game_periods")])
  meta <- meta[!duplicated(meta$game_id), ]
  teams <- unique(d[, c("game_id", "team")])
  # expect two teams per game; add a 0-minute row for a missing side
  per_game <- split(teams$team, teams$game_id)
  missing <- do.call(rbind, lapply(names(per_game), function(gid) {
    k <- length(unique(per_game[[gid]]))
    if (k >= 2) return(NULL)
    data.frame(game_id = gid, team = "(missing side)", minutes = 0, stringsAsFactors = FALSE)
  }))
  if (!is.null(missing)) agg <- rbind(agg, missing)
  out <- merge(agg, meta, by = "game_id", all.x = TRUE)
  out$expected <- game_length_minutes(out$game_periods)
  out$overlap <- unname(as.logical(overlap[paste(out$game_id, out$team)]))
  out$overlap[is.na(out$overlap)] <- FALSE
  out$ok <- abs(out$minutes - out$expected) <= tol_minutes & !out$overlap
  out[order(out$game_id, out$team), c("game_id", "season", "team", "minutes", "expected",
                                      "game_periods", "overlap", "ok")]
}
