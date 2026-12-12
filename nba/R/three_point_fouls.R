# ==============================================================================
# R/three_point_fouls.R - fouls on 3-point attempts in ESPN play-by-play
# (front-office#459). Research helper; nothing in the pipeline calls it.
#
# ESPN's foul rows name only the fouler, and a foul on a missed shot leaves no
# shot row, so a foul on a 3-point attempt is read from its free-throw trip.
#
# Detection rule (v2, after the hand-check of 2026-27; v1 in brackets):
#   trip of 3 free throws ("Free Throw - 1 of 3", "Free Throw - Flagrant 1 of 3")
#       -> fouled on a MISSED 3-point attempt (only a missed three earns three)
#   trip of 1 free throw whose shooter made a 3-point field goal (score_value 3)
#   in the same game and period, earlier in play order, 0 to 2 seconds of game
#   clock before the free throw [v1: same clock only]
#   and a non-technical foul by the other team at the free throw's moment
#   [v1: no foul needed]
#       -> fouled on a MADE 3-point attempt (the "and-one")
#   flagrant foul whose free throws ESPN typed "Free Throw - Technical" (no
#   "k of n"): exactly 3 such rows by one player of the other team at the same
#   moment and no technical foul called at that moment [v1: not detected]
#       -> fouled on a MISSED 3-point attempt
#
# Clear-path and real technical free throws are never shooting-foul trips. The
# fouler is the foul row in the same game, period and clock, on the other team,
# before the first free throw (flagrant trips look for "Flagrant Foul Type 1/2",
# other trips prefer "Shooting Foul").
#
# Points on the trip use R/live_possession.R: a flagrant free throw keeps the
# ball, so the trip runs from the shot (made) or the foul (missed) until the
# first play, at or after the last free throw, that leaves the ball with the
# other side, loose after the other side's miss, or with nobody (end of
# period); a trip never runs past its period. Points are the shooting team's
# score_value on scoring plays in that span; technical free throws that are not the trip's own are excluded and
# reported. A trip whose rows are out of clock order (another team's shot,
# rebound or turnover from a different clock logged between its free throws)
# is flagged, because its span then holds plays from other moments.
# ==============================================================================

TPF_COLS <- c("game_id", "sequence_number", "type_text", "text", "period_number",
              "clock_display_value", "team_id", "athlete_id_1", "athlete_name_1",
              "home_team_id", "away_team_id", "scoring_play", "score_value",
              "shooting_play", "game_date", "season_type")
TPF_CLOCK_TOL <- 2   # seconds between a made three and its and-one free throw

# "m:ss" or "ss.s" -> seconds left in the period.
tpf_clock_seconds <- function(x) {
  x <- as.character(x)
  out <- suppressWarnings(ifelse(grepl(":", x),
                                 as.numeric(sub(":.*", "", x)) * 60 + as.numeric(sub(".*:", "", x)),
                                 as.numeric(x)))
  as.numeric(out)
}

# Parse "Free Throw - [Flagrant |Clear Path |]k of n". kind: flagrant,
# clear_path, technical, regular; NA k/n when the row is not a numbered FT.
tpf_parse_ft <- function(type) {
  is_ft <- startsWith(type, "Free Throw")
  kind <- ifelse(!is_ft, NA_character_,
          ifelse(grepl("Flagrant", type, fixed = TRUE), "flagrant",
          ifelse(grepl("Clear Path", type, fixed = TRUE), "clear_path",
          ifelse(grepl("Technical", type, fixed = TRUE), "technical", "regular"))))
  m <- regmatches(type, regexec("([0-9]+) of ([0-9]+)$", type))
  k <- vapply(m, function(x) if (length(x) == 3) as.integer(x[2]) else NA_integer_, 1L)
  n <- vapply(m, function(x) if (length(x) == 3) as.integer(x[3]) else NA_integer_, 1L)
  k[!is_ft] <- NA_integer_; n[!is_ft] <- NA_integer_
  data.frame(is_ft = is_ft, ft_kind = kind, ft_k = k, ft_n = n, stringsAsFactors = FALSE)
}

.tpf_chr <- function(x) {
  if (is.double(x)) { o <- sprintf("%.0f", x); o[is.na(x)] <- NA_character_; return(o) }
  as.character(x)
}

# Regular season rows, typed and in play order, with side and possession state.
# Repeated (game_id, sequence_number) rows are dropped (first kept) and counted
# in attr(, "duplicates_dropped"). Stops when a needed column is missing.
tpf_prepare <- function(d) {
  miss <- setdiff(TPF_COLS, names(d))
  if (length(miss)) stop("play-by-play is missing columns: ", paste(miss, collapse = ", "))
  d <- as.data.frame(d)[, TPF_COLS]
  d <- d[d$season_type %in% 2, ]
  for (cl in c("game_id", "team_id", "athlete_id_1", "home_team_id", "away_team_id"))
    d[[cl]] <- .tpf_chr(d[[cl]])
  d$sequence_number <- as.numeric(d$sequence_number)
  d$period_number <- as.integer(d$period_number)
  d$score_value <- suppressWarnings(as.numeric(d$score_value))
  d$scoring_play <- d$scoring_play %in% TRUE | d$scoring_play %in% "TRUE"
  d$shooting_play <- d$shooting_play %in% TRUE | d$shooting_play %in% "TRUE"
  d$game_date <- as.Date(substr(as.character(d$game_date), 1, 10))
  d <- d[order(d$game_id, d$sequence_number), ]
  dup <- duplicated(d[, c("game_id", "sequence_number")])
  d <- d[!dup, ]
  rownames(d) <- NULL
  d <- cbind(d, tpf_parse_ft(d$type_text))
  d$clock_s <- tpf_clock_seconds(d$clock_display_value)
  d$side <- ifelse(!is.na(d$team_id) & d$team_id == d$home_team_id, "home",
            ifelse(!is.na(d$team_id) & d$team_id == d$away_team_id, "away", NA_character_))
  d$state <- NA_character_
  for (g in split(seq_len(nrow(d)), d$game_id)) {
    d$state[g] <- possession_states(d$type_text[g], d$side[g], d$shooting_play[g], d$scoring_play[g])
  }
  attr(d, "duplicates_dropped") <- sum(dup)
  d
}

# One row per numbered free-throw trip (flagrant or regular): the rows of the
# trip are the same game, period, clock, shooter, kind and n.
tpf_trips <- function(d) {
  i <- which(d$is_ft & d$ft_kind %in% c("flagrant", "regular") & !is.na(d$ft_n))
  if (!length(i)) return(data.frame())
  key <- paste(d$game_id[i], d$period_number[i], d$clock_display_value[i],
               d$athlete_id_1[i], d$ft_kind[i], d$ft_n[i], sep = "|")
  kf <- factor(key, levels = unique(key))
  first <- as.integer(tapply(i, kf, min)); last <- as.integer(tapply(i, kf, max))
  nr <- as.integer(tapply(i, kf, length))
  made <- as.integer(tapply(d$scoring_play[i], kf, sum))
  ksum <- as.integer(tapply(d$ft_k[i], kf, sum))
  n <- d$ft_n[first]
  out <- data.frame(first_row = first, last_row = last, n_rows = nr,
                    ft_n = n, ft_kind = d$ft_kind[first],
                    ft_made = made, ft_att = nr,
                    complete = nr == n & ksum == n * (n + 1L) / 2L,
                    typed_technical = FALSE, stringsAsFactors = FALSE)
  out <- out[order(out$first_row), ]
  rownames(out) <- NULL
  out
}

# Same game/period/clock rows as row i (indices into d).
.tpf_same_moment <- function(d, i) {
  lo <- max(1L, i - 60L); hi <- min(nrow(d), i + 60L)
  w <- lo:hi
  w[d$game_id[w] == d$game_id[i] & d$period_number[w] == d$period_number[i] &
      d$clock_display_value[w] == d$clock_display_value[i]]
}

.tpf_is_flagrant_foul <- function(type) grepl("^Flagrant Foul Type [12]$", type)

# Flagrant fouls whose free throws ESPN typed as technical: returns trips in
# the tpf_trips() shape with typed_technical = TRUE.
tpf_technical_typed_trips <- function(d) {
  fr <- which(.tpf_is_flagrant_foul(d$type_text))
  rows <- lapply(fr, function(i) {
    w <- .tpf_same_moment(d, i)
    other <- !is.na(d$team_id[w]) & d$team_id[w] != d$team_id[i]
    if (any(d$ft_kind[w] %in% "flagrant" & other)) return(NULL)
    tech_ft <- w[d$ft_kind[w] %in% "technical" & other]
    tech_foul <- w[grepl("Technical", d$type_text[w]) & !d$is_ft[w]]
    if (length(tech_ft) != 3L || length(tech_foul) > 0L ||
        length(unique(d$athlete_id_1[tech_ft])) != 1L) return(NULL)
    data.frame(first_row = min(tech_ft), last_row = max(tech_ft), n_rows = 3L, ft_n = 3L,
               ft_kind = "flagrant", ft_made = sum(d$scoring_play[tech_ft]), ft_att = 3L,
               complete = TRUE, typed_technical = TRUE, stringsAsFactors = FALSE)
  })
  rows <- Filter(Negate(is.null), rows)
  if (!length(rows)) return(NULL)
  do.call(rbind, rows)
}

# Classify trips as fouls on 3-point attempts and link shot and foul rows.
# Adds: shot ("made3", "missed3", "made2", "other"), shot_row, shot_clock_gap
# (seconds between the made shot and the free throw), foul_row, foul_type,
# foul_candidates, on_three (rule v2), on_three_v1, made3_same_shooter (the
# free-throw shooter made a three 0-2 s before, whatever n is), other_player_made3
# (a teammate, not the free-throw shooter, made a three 0-2 s before a 1-FT
# trip: the case the hand-check could not settle).
tpf_classify_trips <- function(d, trips, clock_tol = TPF_CLOCK_TOL) {
  if (!nrow(trips)) return(trips)
  res <- lapply(seq_len(nrow(trips)), function(t) {
    f <- trips$first_row[t]
    shooter <- d$athlete_id_1[f]; team <- d$team_id[f]
    lo <- max(1L, f - 60L); w <- lo:f
    w <- w[d$game_id[w] == d$game_id[f] & d$period_number[w] == d$period_number[f]]
    gap <- d$clock_s[w] - d$clock_s[f]
    near <- w[!is.na(gap) & gap >= 0 & gap <= clock_tol & w < f]
    fg <- near[d$shooting_play[near] & !d$is_ft[near] & d$team_id[near] %in% team]
    mine <- fg[d$athlete_id_1[fg] %in% shooter]
    shot_row <- NA_integer_; shot <- "other"; other3 <- FALSE
    made3_mine <- any(d$scoring_play[mine] & d$score_value[mine] %in% 3)
    if (trips$ft_n[t] == 3L) {
      shot <- "missed3"
      ms <- mine[!d$scoring_play[mine] & d$clock_s[mine] == d$clock_s[f]]
      if (length(ms)) shot_row <- max(ms)
    } else if (trips$ft_n[t] == 1L) {
      made <- mine[d$scoring_play[mine]]
      if (length(made)) {
        shot_row <- max(made)
        shot <- if (isTRUE(d$score_value[shot_row] == 3)) "made3" else if (isTRUE(d$score_value[shot_row] == 2)) "made2" else "other"
      } else {
        o3 <- fg[d$scoring_play[fg] & d$score_value[fg] %in% 3]
        other3 <- length(o3) > 0
      }
    }
    m <- .tpf_same_moment(d, f)
    fouls <- m[m < f & grepl("Foul", d$type_text[m]) & !grepl("Technical", d$type_text[m]) &
                 !is.na(d$team_id[m]) & d$team_id[m] != team]
    want <- if (trips$ft_kind[t] == "flagrant") .tpf_is_flagrant_foul(d$type_text[fouls])
            else d$type_text[fouls] == "Shooting Foul"
    pref <- fouls[want]
    pick <- if (length(pref)) max(pref) else if (length(fouls)) max(fouls) else NA_integer_
    data.frame(shot = shot, shot_row = shot_row,
               shot_clock_gap = if (is.na(shot_row)) NA_real_ else d$clock_s[shot_row] - d$clock_s[f],
               foul_row = pick,
               foul_type = if (is.na(pick)) NA_character_ else d$type_text[pick],
               foul_candidates = length(pref), other_player_made3 = other3,
               made3_same_shooter = made3_mine,
               stringsAsFactors = FALSE)
  })
  out <- cbind(trips, do.call(rbind, res))
  out$on_three_v1 <- out$shot %in% c("made3", "missed3") & !out$typed_technical &
    (out$shot == "missed3" | out$shot_clock_gap %in% 0)
  # v2: an and-one free throw needs a non-technical foul by the other team at
  # its moment (a lone FT after a made three can follow a flopping technical).
  out$on_three <- out$shot %in% c("made3", "missed3") & (out$shot == "missed3" | !is.na(out$foul_row))
  out
}

# Points on the trip for a fouled shot. start_row: shot row (made) or foul /
# first FT row (missed); trip_rows: the trip's own free-throw rows.
tpf_trip_points <- function(d, start_row, trip_rows) {
  last_ft_row <- max(trip_rows)
  g <- d$game_id[last_ft_row]
  side <- d$side[last_ft_row]; team <- d$team_id[last_ft_row]
  opp <- if (identical(side, "home")) "away" else "home"
  last_game_row <- last_ft_row
  while (last_game_row < nrow(d) && d$game_id[last_game_row + 1L] == g) last_game_row <- last_game_row + 1L
  end <- NA_integer_
  per <- d$period_number[last_ft_row]
  for (k in last_ft_row:last_game_row) {
    if (d$period_number[k] != per) { end <- k - 1L; break }   # a trip never crosses a period
    if (d$state[k] %in% c(opp, paste0("loose_", opp), "none")) { end <- k; break }
  }
  ended <- !is.na(end)
  if (!ended) end <- last_game_row
  span <- start_row:end
  mine <- span[d$scoring_play[span] & d$team_id[span] %in% team]
  tech <- setdiff(mine[d$ft_kind[mine] %in% "technical"], trip_rows)
  mine <- setdiff(mine, tech)
  after <- mine[mine > last_ft_row]
  between <- setdiff(seq.int(min(start_row, min(trip_rows)), last_ft_row), c(start_row, trip_rows))
  live <- between[(d$shooting_play[between] & !d$is_ft[between]) |
                    grepl("Rebound|Turnover", d$type_text[between])]
  out_of_order <- any(!is.na(d$clock_s[live]) & d$clock_s[live] != d$clock_s[last_ft_row] &
                        !(d$type_text[live] %in% "Offensive Rebound" & d$team_id[live] %in% team &
                            grepl("team rebound", d$text[live])))
  list(end_row = end, ended = ended, out_of_order = out_of_order,
       points = sum(d$score_value[mine], na.rm = TRUE),
       points_after_fts = sum(d$score_value[after], na.rm = TRUE),
       technical_points = sum(d$score_value[tech], na.rm = TRUE))
}

# Flagrant fouls, each linked to the flagrant free-throw trip awarded on it
# (same game, period, clock, other team; the nearest trip after the foul, else
# before). trips_cls from tpf_classify_trips(); trip_index indexes trips_cls.
tpf_flagrant_fouls <- function(d, trips_cls) {
  fr <- which(.tpf_is_flagrant_foul(d$type_text))
  fidx <- which(trips_cls$ft_kind == "flagrant")
  ft <- trips_cls[fidx, ]
  res <- lapply(fr, function(i) {
    w <- .tpf_same_moment(d, i)
    cand <- which(ft$first_row %in% w & d$team_id[ft$first_row] != d$team_id[i])
    after <- cand[ft$first_row[cand] > i]
    pick <- if (length(after)) after[which.min(ft$first_row[after])] else if (length(cand)) cand[which.max(ft$first_row[cand])] else NA_integer_
    nf <- sum(.tpf_is_flagrant_foul(d$type_text[w]))
    data.frame(foul_row = i, trip_index = if (is.na(pick)) NA_integer_ else fidx[pick],
               n_trips_at_moment = length(cand), n_flagrants_at_moment = nf,
               stringsAsFactors = FALSE)
  })
  do.call(rbind, res)
}
