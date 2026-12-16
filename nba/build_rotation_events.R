# ==============================================================================
# build_rotation_events.R
# NBA_analytics#299 (R2), part of the rotation analysis epic #294.
#
# Joins play-by-play events to the stints of cache/stint_lineups.rds (R1, #296),
# so every event knows the ten players on the floor, and exports the per-team
# stint files of the C0 contract (docs/rotations_contract.md, section 1):
#
#   export_rotation_stints(team, season, out_dir)
#     -> <out_dir>/<team>_stints_<season>.json   e.g. nyk_stints_2026-27.json
#
# Nothing here writes under web/public/data/; wiring the export into the daily
# pipeline and publishing it is R6 (#305).
#
# ------------------------------------------------------------------------------
# Event-to-stint rule (the boundary rule)
# ------------------------------------------------------------------------------
# A stint owns the events whose elapsed game clock t satisfies
# start_clock < t <= end_clock (an event at the opening tip, t = period start,
# belongs to the period's first stint). Events stamped exactly at a substitution's
# clock sit on two stints' shared boundary, and there the feed's play order
# decides: events logged before the substitution belong to the outgoing lineup,
# events logged after it to the incoming one. Free throws are the exception
# (NBA_analytics#525): a substitution logged between a foul and the last free
# throw of its trip takes effect after that free throw, so the points go to the
# lineup on the floor at the foul and the rebound of a missed last one to the new
# lineup (apply_ft_credit_order(), stint_clock_utils.R). In practice the join uses each stint's first_play / last_play span of
# game_play_number written by build_stint_dataset.R, which encodes exactly this
# rule. One repair on top: when the feed logs an event on the wrong side of a
# substitution at the same clock (an offensive-foul turnover logged after the
# fouler was substituted out), so that its named player is not in the five of
# the stint play order gives it, it moves to the neighbouring stint at that same
# clock whose five does contain him. Substitutions made between periods are logged at the new period's opening
# clock and apply before its first event (stint_clock_utils.R).
#
# Pair rule, applied after that repair: a missed field goal and the rebound of that
# miss always land in the same stint. The ball stays live between them, so no
# substitution can come in between; when the feed logs one (or the repair moves
# only one of the two), the pair goes to the earlier of its two stints whose
# fives contain both named players and whose clock span holds both events, else
# to the later one. Example: after an overturned coach's challenge, the feed can
# insert the miss and its rebound after the substitutions made during the
# stoppage, so the rebounder has already "left" by play order; the repair
# moves his rebound back to his stint and the pair rule brings the miss with
# it. A pair that fits neither stint stays split, and its game is left out.
#
# A stint whose clock span is zero (two substitution runs at the same clock with
# free throws between them) cannot be a contract stint (minutes must be
# positive). Its events are merged into the neighbouring stint of the same period
# whose two lineups contain every player named in those events (the previous
# stint first, then the next); the merged stint keeps its own lineup and clock.
# On the reshaped feed (ft_rule) fouls are ignored in that test.
#
# ------------------------------------------------------------------------------
# Event definitions
# ------------------------------------------------------------------------------
#   field goal   shooting_play and not a free throw; made when scoring_play. A
#                missed "Heave Jump Shot" (end-of-period heave) is left out, as
#                in the official box score
#   zone         three: points_attempted == 3 (or "three point" in the text);
#                rim (restricted area): a two within 4.2 ft of the basket, using
#                the raw ESPN coordinates (rim at x = 25, y = 1.25, as in
#                build_shot_chart_dataset.R); when the coordinates are missing or
#                out of range, the "N-foot" distance in the play text (<= 4 ft);
#                failing both, a layup, dunk, tip or alley-oop type; mid: every
#                other two. The three zones add up to all field goals.
#   free throw   "Free Throw" in type_text; made when scoring_play
#   assist       athlete_id_2 on a made field goal
#   rebound      "Offensive Rebound" / "Defensive Rebound" credited to a player
#                (team rebounds have no athlete)
#   turnover     type_text containing "Turnover", plus "Traveling"; a team
#                turnover (shot clock, 8 seconds, ...) has no athlete
#   foul         type_text containing "Foul" (not a turnover row)
# A player's side comes from the box score (game_side_map()), never from the
# event's team_id, which can name the opponent on fouls and violations.
#
# ------------------------------------------------------------------------------
# Stint file fields (beyond the contract's own definitions)
# ------------------------------------------------------------------------------
#   possessions     this team's FGA + 0.44 * FTA + TOV - OREB in the stint
#                   (team turnovers and team rebounds included), floored at 0
#   oreb, dreb      rebounds of missed FIELD GOALS only, matching the
#                   denominators oreb_chances / dreb_chances (this team's /
#                   the opponent's missed field goals; contract invariant 7).
#                   Rebounds of missed free throws are in the event table and
#                   the box-score comparison, not in the file.
#   team_margin     the cache's net_points (home margin) flipped to this team's
#                   side, plus the points of any scoring event the boundary
#                   repair moved in or out; it always equals team_points -
#                   opponent_points, and a game where it would not is excluded.
#   games           regular-season games only (season_type 2).
# A game is left out of the file, and listed with its reason, when its stints
# cannot be reconciled with its events: stint minutes short of the game length,
# a counted event by a player not in the five, a counted rebound whose miss is
# in another stint, or stint points that do not add up to the final score.
# ==============================================================================

if (!exists("game_side_map")) {
  .here <- if (file.exists("stint_clock_utils.R")) "." else {
    a <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
    if (length(a) == 1L) dirname(normalizePath(a)) else "."
  }
  source(file.path(.here, "stint_clock_utils.R"))
}

if (!exists("pbp_has_play_order")) {
  .here <- if (file.exists("pbp_cache_utils.R")) "." else {
    a <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
    if (length(a) == 1L) dirname(normalizePath(a)) else "."
  }
  source(file.path(.here, "pbp_cache_utils.R"))
}

RIM_X <- 25
RIM_Y <- 1.25
RIM_RADIUS_FT <- 4.2
RIM_TYPES <- "Layup|Dunk|Tip|Alley Oop|Finger Roll|Putback"

rotation_season_label <- function(season) sprintf("%d-%02d", season - 1L, season %% 100L)

# Zone of each field-goal attempt: "rim", "mid" or "three".
shot_zone <- function(type_text, text, x_raw, y_raw, points_attempted) {
  three <- (!is.na(points_attempted) & points_attempted == 3) |
    grepl("three point", text, ignore.case = TRUE)
  x <- suppressWarnings(as.numeric(x_raw)); y <- suppressWarnings(as.numeric(y_raw))
  valid <- !is.na(x) & !is.na(y) & x >= 0 & x <= 50 & y >= -5 & y <= 94
  dist <- sqrt((x - RIM_X)^2 + (y - RIM_Y)^2)
  ft <- suppressWarnings(as.numeric(sub(".*?(\\d+)-foot.*", "\\1",
                                        ifelse(grepl("\\d+-foot", text), text, NA))))
  rim <- ifelse(valid, dist <= RIM_RADIUS_FT,
                ifelse(!is.na(ft), ft <= 4, grepl(RIM_TYPES, type_text)))
  ifelse(three, "three", ifelse(rim, "rim", "mid"))
}

# ------------------------------------------------------------------------------
# Per-game event table
# ------------------------------------------------------------------------------
# One row per play-by-play row that is a field goal, free throw, rebound,
# turnover or foul, with the actor's side and the elapsed clock.
classify_game_events <- function(g, side_of) {
  g <- g[order(g$game_play_number), ]
  tt <- as.character(g$type_text)
  txt <- if ("text" %in% names(g)) as.character(g$text) else rep("", nrow(g))
  a1 <- as.character(g$athlete_id_1); a2 <- as.character(g$athlete_id_2)
  shoot <- as.logical(g$shooting_play) %in% TRUE
  made <- as.logical(g$scoring_play) %in% TRUE
  is_ft <- grepl("Free Throw", tt, fixed = TRUE)
  # A missed end-of-period heave is not a field goal attempt in the official
  # stats (the box score leaves it out); a made heave counts as usual.
  is_fga <- shoot & !is_ft & !(tt == "Heave Jump Shot" & !made)
  is_oreb <- tt == "Offensive Rebound"
  is_dreb <- tt == "Defensive Rebound"
  is_tov <- grepl("Turnover", tt, fixed = TRUE) | tt == "Traveling"
  is_foul <- grepl("foul", tolower(tt), fixed = TRUE) & !is_tov
  keep <- is_fga | is_ft | is_oreb | is_dreb | is_tov | is_foul
  pa <- if ("points_attempted" %in% names(g)) suppressWarnings(as.numeric(g$points_attempted)) else rep(NA_real_, nrow(g))
  zone <- rep(NA_character_, nrow(g))
  zone[is_fga] <- shot_zone(tt[is_fga], txt[is_fga],
                            if ("coordinate_x_raw" %in% names(g)) g$coordinate_x_raw[is_fga] else NA,
                            if ("coordinate_y_raw" %in% names(g)) g$coordinate_y_raw[is_fga] else NA,
                            pa[is_fga])
  # Team side of the actor; team-only rows (team rebounds, team turnovers) fall
  # back to the event's team_id, which is reliable when no player is named.
  side <- unname(side_of[a1])
  if (all(c("team_id", "home_team_id") %in% names(g))) {
    tside <- as.character(g$team_id) == as.character(g$home_team_id)
    side[is.na(a1) | is.na(side)] <- tside[is.na(a1) | is.na(side)]
  }
  # Which miss does each rebound follow? The last field goal or free throw before it.
  # rebound_of is that miss's game_play_number, so the join can keep the two in
  # one stint (the pair rule in join_events_to_stints()).
  last_shot <- NA_integer_
  follows <- rep(NA_character_, nrow(g))
  follows_side <- rep(NA, nrow(g))
  follows_play <- rep(NA_real_, nrow(g))
  for (i in seq_len(nrow(g))) {
    if (is_fga[i] || is_ft[i]) last_shot <- i
    else if ((is_oreb[i] || is_dreb[i]) && !is.na(last_shot) && !made[last_shot]) {
      follows[i] <- if (is_fga[last_shot]) "fg" else "ft"
      follows_side[i] <- side[last_shot]
      follows_play[i] <- g$game_play_number[last_shot]
    }
  }
  elapsed <- event_elapsed_seconds(g)
  pts <- ifelse(made & (is_fga | is_ft), suppressWarnings(as.numeric(g$score_value)), 0)
  pts[is.na(pts)] <- 0
  ev <- data.frame(
    game_id = as.character(g$game_id),
    play = g$game_play_number,
    period = as.integer(g$period_number),
    t = elapsed,
    type_text = tt,
    player_id = a1,
    is_home = side,
    kind = ifelse(is_fga, "fga", ifelse(is_ft, "fta", ifelse(is_oreb, "oreb",
            ifelse(is_dreb, "dreb", ifelse(is_tov, "tov", "foul"))))),
    made = made & (is_fga | is_ft),
    zone = zone,
    points = pts,
    assist_id = ifelse(is_fga & made, a2, NA_character_),
    rebound_follows = follows,
    rebound_follows_home = follows_side,
    rebound_of = follows_play,
    ft_rule = rep(ft_credit_applies(g), nrow(g)),
    stringsAsFactors = FALSE
  )[keep, ]
  rownames(ev) <- NULL
  ev
}

# ------------------------------------------------------------------------------
# Join events to stints
# ------------------------------------------------------------------------------
# stints_game: one game's rows of stint_lineups.rds (10 rows per stint).
# Returns `events` with stint_key, the stint's home and away fives, and whether
# each named player (actor, assister) is in his side's five.
join_events_to_stints <- function(events, stints_game) {
  sk <- unique(stints_game[, c("stint_key", "period", "start_clock", "end_clock",
                               "first_play", "last_play")])
  sk <- sk[order(sk$start_clock, sk$end_clock, sk$first_play), ]
  fives <- lapply(split(stints_game, stints_game$stint_key), function(d)
    list(home = d$player_id[d$is_home], away = d$player_id[!d$is_home]))
  events$stint_key <- NA_character_
  has_rows <- !is.na(sk$first_play)
  for (k in which(has_rows)) {
    in_k <- events$play >= sk$first_play[k] & events$play <= sk$last_play[k] &
      events$period == sk$period[k]
    events$stint_key[in_k] <- sk$stint_key[k]
  }
  # Boundary repair: an event stamped at a substitution's clock but logged on
  # the wrong side of it (an offensive-foul turnover logged after the fouler was
  # substituted out; a technical free throw logged before the shooter's
  # substitution in) goes to the neighbouring stint at that same clock whose
  # five contains the named players.
  fits <- function(k, i) {
    if (is.na(events$is_home[i])) return(TRUE)
    f <- fives[[sk$stint_key[k]]]; side <- if (events$is_home[i]) f$home else f$away
    ids <- c(events$player_id[i], events$assist_id[i]); ids <- ids[!is.na(ids)]
    all(ids %in% side)
  }
  events$stint_key_play <- events$stint_key
  pos <- match(events$stint_key, sk$stint_key)
  for (i in which(!is.na(pos))) {
    k <- pos[i]
    if (fits(k, i)) next
    nb <- c(if (k > 1 && events$t[i] <= sk$start_clock[k]) k - 1,
            if (k < nrow(sk) && events$t[i] >= sk$end_clock[k]) k + 1)
    nb <- nb[sk$period[nb] == sk$period[k] & has_rows[nb] &
               (sk$end_clock[nb] >= events$t[i] & sk$start_clock[nb] <= events$t[i])]
    for (k2 in nb) if (fits(k2, i)) { events$stint_key[i] <- sk$stint_key[k2]; break }
  }
  # Pair rule: a missed field goal and the rebound of that miss share one stint.
  # Free throws are left out: a substitution made during a trip takes effect
  # after its last throw, so that rebound is the new lineup's. No
  # substitution can be made between a miss and its rebound (the ball stays
  # live), so a substitution logged between them, or a repair above that moved
  # only one of them, would split one possession across two lineups. The pair
  # goes to the earlier of its two stints whose fives contain both named
  # players and whose clock span holds both events, else to the later one; if
  # neither fits, the pair stays split and team_game_stints() reports the game.
  shot_i <- match(events$rebound_of, events$play)
  for (r in which(!is.na(shot_i) & (events$rebound_follows %in% "fg" | !events$ft_rule %in% TRUE))) {
    s <- shot_i[r]
    if (is.na(events$stint_key[r]) || is.na(events$stint_key[s]) ||
        events$stint_key[r] == events$stint_key[s]) next
    ks <- sort(match(c(events$stint_key[s], events$stint_key[r]), sk$stint_key))
    tt <- range(events$t[c(s, r)])
    for (k in ks) {
      if (sk$start_clock[k] <= tt[1] && tt[2] <= sk$end_clock[k] && fits(k, s) && fits(k, r)) {
        events$stint_key[c(s, r)] <- sk$stint_key[k]
        break
      }
    }
  }
  events$boundary_moved <- !is.na(pos) & events$stint_key != sk$stint_key[pos]

  on_floor <- function(pid, home, key) {
    vapply(seq_along(pid), function(i) {
      if (is.na(pid[i]) || is.na(key[i]) || is.na(home[i])) return(NA)
      f <- fives[[key[i]]]
      pid[i] %in% (if (home[i]) f$home else f$away)
    }, logical(1))
  }
  events$n_on_floor <- vapply(events$stint_key, function(k)
    if (is.na(k)) 0L else length(unique(c(fives[[k]]$home, fives[[k]]$away))), integer(1))
  events$actor_on_floor <- on_floor(events$player_id, events$is_home, events$stint_key)
  events$assist_on_floor <- on_floor(events$assist_id, events$is_home, events$stint_key)
  events
}

# ------------------------------------------------------------------------------
# Per-team stint rows for one game
# ------------------------------------------------------------------------------
.count_fields <- c("fga_rim", "fgm_rim", "fga_mid", "fgm_mid", "fga_three", "fgm_three",
                   "fta", "ftm", "ast", "tov", "oreb", "dreb")

# Merge zero-length stints into a neighbour (see the header). Returns the stint
# table (one row per stint) with a `members` list column of original stint keys.
merge_zero_length_stints <- function(sk, events, fives) {
  sk$members <- as.list(sk$stint_key)
  sk$net_points_sum <- sk$net_points
  zero <- which(sk$end_clock - sk$start_clock <= 0)
  if (!length(zero)) return(sk)
  fits <- function(target, evs) {
    f <- fives[[target]]
    ids <- c(evs$player_id[!is.na(evs$player_id) & evs$is_home %in% TRUE],
             evs$assist_id[!is.na(evs$assist_id) & evs$is_home %in% TRUE])
    ids_a <- c(evs$player_id[!is.na(evs$player_id) & evs$is_home %in% FALSE],
               evs$assist_id[!is.na(evs$assist_id) & evs$is_home %in% FALSE])
    all(ids %in% f$home) && all(ids_a %in% f$away)
  }
  drop <- integer(0)
  for (z in zero) {
    evs <- events[events$stint_key %in% sk$stint_key[z], ]
    # reshaped feed: fouls are not counted per player, so a bench technical must
    # not decide where the free throws beside it go
    evs <- evs[!(evs$ft_rule %in% TRUE & evs$kind %in% "foul"), ]
    same_p <- which(sk$period == sk$period[z] & !(seq_len(nrow(sk)) %in% c(zero, drop)))
    prev <- rev(same_p[same_p < z]); nxt <- same_p[same_p > z]
    cands <- c(if (length(prev)) prev[1], if (length(nxt)) nxt[1])
    if (!length(cands)) next
    tgt <- cands[1]
    for (cc in cands) if (fits(sk$stint_key[cc], evs)) { tgt <- cc; break }
    sk$members[[tgt]] <- c(sk$members[[tgt]], sk$members[[z]])
    sk$net_points_sum[tgt] <- sk$net_points_sum[tgt] + sk$net_points[z]
    drop <- c(drop, z)
  }
  if (length(drop)) sk <- sk[-drop, ]
  sk
}

# Builds the contract stints for `team` in one game.
#   stints_game: that game's rows of stint_lineups.rds
#   events:      join_events_to_stints() output for the game
# Returns list(stints = list of contract stint objects, problems = character()).
team_game_stints <- function(team, stints_game, events) {
  is_home <- stints_game$is_home[stints_game$team == team][1]
  opp <- setdiff(unique(stints_game$team), team)[1]
  sign <- if (is_home) 1 else -1
  fives <- lapply(split(stints_game, stints_game$stint_key), function(d)
    list(home = d$player_id[d$is_home], away = d$player_id[!d$is_home]))
  sk <- unique(stints_game[, c("stint_key", "period", "start_clock", "end_clock",
                               "net_points", "first_play", "last_play")])
  local_n <- as.integer(sub(".*-", "", sk$stint_key))
  sk <- sk[order(sk$period, local_n), ]
  sk <- merge_zero_length_stints(sk, events, fives)
  sk$n <- ave(seq_len(nrow(sk)), sk$period, FUN = seq_along)

  problems <- character(0)
  out <- vector("list", nrow(sk))
  for (k in seq_len(nrow(sk))) {
    key <- sk$stint_key[k]
    f <- fives[[key]]
    mine <- if (is_home) f$home else f$away
    ev <- events[events$stint_key %in% sk$members[[k]], ]
    us <- ev$is_home %in% is_home
    them <- ev$is_home %in% (!is_home)

    pc <- lapply(mine, function(pid) {
      e <- ev[us & ev$player_id %in% pid, ]
      fg <- e[e$kind == "fga", ]
      c(fga_rim = sum(fg$zone == "rim"), fgm_rim = sum(fg$zone == "rim" & fg$made),
        fga_mid = sum(fg$zone == "mid"), fgm_mid = sum(fg$zone == "mid" & fg$made),
        fga_three = sum(fg$zone == "three"), fgm_three = sum(fg$zone == "three" & fg$made),
        fta = sum(e$kind == "fta"), ftm = sum(e$kind == "fta" & e$made),
        ast = sum(ev$kind == "fga" & ev$made & us & ev$assist_id %in% pid),
        tov = sum(e$kind == "tov"),
        # rebounds of missed field goals only: the rate denominators are missed
        # field goals (contract invariant 7), so free-throw rebounds stay out
        oreb = sum(e$kind == "oreb" & e$rebound_follows %in% "fg" & e$rebound_follows_home %in% is_home),
        dreb = sum(e$kind == "dreb" & e$rebound_follows %in% "fg" & e$rebound_follows_home %in% (!is_home)))
    })
    team_pts <- sum(vapply(pc, function(x) 2 * (x[["fgm_rim"]] + x[["fgm_mid"]]) + 3 * x[["fgm_three"]] + x[["ftm"]], numeric(1)))
    # events by this team's players who are not in the five lose their counts
    lost <- ev[us & !is.na(ev$player_id) & !(ev$player_id %in% mine) &
                 ev$kind %in% c("fga", "fta", "oreb", "dreb", "tov"), ]
    if (nrow(lost)) problems <- c(problems, sprintf("%s: %d %s event(s) by players not in the five", key, nrow(lost), team))
    # a counted rebound whose miss is in another stint (the pair rule could not
    # place both in one five) would break rebounds <= chances: the game goes
    split <- ev[ev$kind %in% c("oreb", "dreb") & !is.na(ev$player_id) & ev$rebound_follows %in% "fg" &
                  !(events$stint_key[match(ev$rebound_of, events$play)] %in% sk$members[[k]]), ]
    if (nrow(split)) problems <- c(problems, sprintf("%s: %d rebound(s) not in the stint of the miss they follow", key, nrow(split)))
    opp_fg <- ev[them & ev$kind == "fga", ]
    opp_ft <- ev[them & ev$kind == "fta", ]
    os <- list(fga = nrow(opp_fg), fgm = sum(opp_fg$made),
               fg3a = sum(opp_fg$zone == "three"), fg3m = sum(opp_fg$zone == "three" & opp_fg$made),
               fta = nrow(opp_ft), ftm = sum(opp_ft$made))
    opp_pts <- 2 * (os$fgm - os$fg3m) + 3 * os$fg3m + os$ftm
    # net_points is the home margin over the stint's play-order rows; a scoring
    # event moved across the boundary by the repair in join_events_to_stints()
    # carries its points with it.
    mv_in <- events[events$stint_key %in% sk$members[[k]] & !(events$stint_key_play %in% sk$members[[k]]), ]
    mv_out <- events[events$stint_key_play %in% sk$members[[k]] & !(events$stint_key %in% sk$members[[k]]), ]
    home_signed <- function(e) sum(ifelse(e$is_home %in% TRUE, e$points, -e$points))
    margin <- sign * (sk$net_points_sum[k] + home_signed(mv_in) - home_signed(mv_out))
    if (margin != team_pts - opp_pts)
      problems <- c(problems, sprintf("%s: flipped net_points %s != counted margin %s",
                                      key, margin, team_pts - opp_pts))
    my_fg <- ev[us & ev$kind == "fga", ]
    fga <- nrow(my_fg)
    fta <- sum(us & ev$kind == "fta")
    tov <- sum(us & ev$kind == "tov")
    oreb_all <- sum(us & ev$kind == "oreb")
    poss <- max(0, fga + 0.44 * fta + tov - oreb_all)
    out[[k]] <- list(
      stint_id = paste(stints_game$game_id[1], sk$period[k], sk$n[k], sep = "-"),
      game_id = as.character(stints_game$game_id[1]),
      game_date = format(as.Date(stints_game$game_date[1])),
      period = as.integer(sk$period[k]),
      start_clock = sk$start_clock[k],
      end_clock = sk$end_clock[k],
      minutes = (sk$end_clock[k] - sk$start_clock[k]) / 60,
      possessions = round(poss, 2),
      team_points = as.integer(team_pts),
      opponent_points = as.integer(opp_pts),
      team_margin = as.integer(margin),
      opponent = opp,
      lineup = as.character(mine),
      player_counts = lapply(seq_along(mine), function(j)
        c(list(player_id = as.character(mine[j])), as.list(as.integer(pc[[j]][.count_fields])) |>
            setNames(.count_fields))),
      oreb_chances = as.integer(sum(!my_fg$made)),
      dreb_chances = as.integer(os$fga - os$fgm),
      opponent_shooting = lapply(os, as.integer)
    )
  }
  list(stints = out, problems = problems)
}

# ------------------------------------------------------------------------------
# Inputs
# ------------------------------------------------------------------------------
.rot_cache_dir <- function() if (exists("CACHE_DIR")) CACHE_DIR else "cache"

load_rotation_inputs <- function(season, cache_dir = .rot_cache_dir()) {
  pbp <- readRDS(file.path(cache_dir, sprintf("nba_pbp_%d.rds", season)))
  box <- readRDS(file.path(cache_dir, sprintf("nba_player_box_%d.rds", season)))
  stints <- readRDS(file.path(cache_dir, "stint_lineups.rds"))
  list(pbp = as.data.frame(pbp), box = as.data.frame(box),
       stints = stints[as.integer(stints$season) == season, ],
       unresolved = attr(stints, "unresolved"))
}

box_roster <- function(box_game) {
  data.frame(game_id = as.character(box_game$game_id),
             player_id = as.character(box_game$athlete_id),
             is_home = tolower(as.character(box_game$home_away)) == "home",
             starter = as.logical(box_game$starter),
             stringsAsFactors = FALSE)
}

# Event table (joined to stints) for one game. g: pbp rows; box_game: player box
# rows; stints_game: stint_lineups rows for that game.
game_rotation_events <- function(g, box_game, stints_game) {
  g <- apply_ft_credit_order(g)  # same play numbers as the stints (NBA_analytics#525)
  side_of <- game_side_map(g, box_roster(box_game))
  ev <- classify_game_events(g, side_of)
  join_events_to_stints(ev, stints_game)
}

# ------------------------------------------------------------------------------
# Export
# ------------------------------------------------------------------------------
# Writes <out_dir>/<team>_stints_<season label>.json and returns, invisibly,
# list(path, file, excluded) where `excluded` lists (game_id, team, reason) for
# games left out because their stints could not be reconciled with the events:
# minutes short of the game length (a period that could not be pinned), points
# by a player not in the inferred five, or a regular-season game with no stints.
# Only regular-season games (season_type 2) are exported.
#   team:   team code, e.g. "NYK"
#   season: hoopR season (2027 = 2026-27)
#   inputs: optional load_rotation_inputs(season) result (reused across teams)
export_rotation_stints <- function(team, season, out_dir, inputs = NULL,
                                   generated_at = Sys.time()) {
  if (is.null(inputs)) inputs <- load_rotation_inputs(season)
  team <- toupper(team)
  pbp <- inputs$pbp; box <- inputs$box; st <- inputs$stints
  box$team_code <- fix_abbr(box$team_abbreviation)
  if ("season_type" %in% names(box)) box <- box[as.integer(box$season_type) == 2L, ]
  game_ids <- sort(unique(as.character(box$game_id[box$team_code == team])))
  if (!length(game_ids)) stop(sprintf("export_rotation_stints: no %s games in season %d.", team, season))

  pbp$game_id <- as.character(pbp$game_id)
  st$game_id <- as.character(st$game_id)
  games <- list(); stints <- list(); excluded <- list(); used <- character(0)
  for (gid in game_ids) {
    g <- pbp[pbp$game_id == gid, ]
    sg <- st[st$game_id == gid, ]
    bg <- box[as.character(box$game_id) == gid, ]
    why <- NULL
    if (!nrow(g)) why <- "no play-by-play"
    else if (!nrow(sg) || !(team %in% sg$team)) why <- "no stints"
    if (is.null(why)) {
      periods <- max(sg$game_periods)
      mins <- sum(unique(sg[sg$team == team, c("stint_key", "minutes")])$minutes)
      if (abs(mins - game_length_minutes(periods)) > 0.01) {
        un <- inputs$unresolved
        un <- if (!is.null(un)) un[un$game_id == gid, ] else NULL
        why <- sprintf("stint minutes %.2f != %d%s", mins, game_length_minutes(periods),
                       if (!is.null(un) && nrow(un)) paste0(" (", paste(sprintf("period %d: %s", un$period, un$reason), collapse = "; "), ")") else "")
      }
    }
    if (is.null(why)) {
      ev <- game_rotation_events(g, bg, sg)
      res <- team_game_stints(team, sg, ev)
      is_home <- sg$is_home[sg$team == team][1]
      g <- g[order(g$game_play_number), ]
      fin_home <- max(g$home_score, na.rm = TRUE); fin_away <- max(g$away_score, na.rm = TRUE)
      tp <- if (is_home) fin_home else fin_away
      op <- if (is_home) fin_away else fin_home
      sp <- sum(vapply(res$stints, function(s) s$team_points, numeric(1)))
      so <- sum(vapply(res$stints, function(s) s$opponent_points, numeric(1)))
      if (sp != tp || so != op)
        res$problems <- c(res$problems, sprintf("stint points %d-%d != final %d-%d", sp, so, tp, op))
      bad <- grep("not in the five|!= final|net_points|stint of the miss", res$problems, value = TRUE)
      if (length(bad)) why <- paste(unique(sub("^[0-9-]+: ", "", bad)), collapse = "; ")
    }
    if (!is.null(why)) {
      excluded[[length(excluded) + 1]] <- data.frame(game_id = gid, team = team, reason = why,
                                                     stringsAsFactors = FALSE)
      next
    }
    opp <- setdiff(unique(sg$team), team)[1]
    games[[length(games) + 1]] <- list(
      game_id = gid, game_date = format(as.Date(sg$game_date[1])), opponent = opp,
      is_home = isTRUE(is_home), periods = as.integer(periods),
      team_points = as.integer(tp), opponent_points = as.integer(op))
    stints <- c(stints, res$stints)
    used <- union(used, unlist(lapply(res$stints, `[[`, "lineup")))
  }

  # players[]: everyone who appears in a lineup. Name and position from the box
  # score (position is the box's G / F / C, or null when it is missing).
  bt <- box[box$team_code == team, ]
  bt <- bt[order(bt$game_date, decreasing = TRUE), ]
  bt <- bt[!duplicated(as.character(bt$athlete_id)), ]
  pname <- setNames(as.character(bt$athlete_display_name), as.character(bt$athlete_id))
  ppos <- setNames(as.character(bt$athlete_position_abbreviation), as.character(bt$athlete_id))
  if (any(!(used %in% names(pname)))) {
    allb <- box[!duplicated(as.character(box$athlete_id)), ]
    extra <- setdiff(used, names(pname))
    pname[extra] <- as.character(allb$athlete_display_name[match(extra, as.character(allb$athlete_id))])
    ppos[extra] <- as.character(allb$athlete_position_abbreviation[match(extra, as.character(allb$athlete_id))])
    nm_pbp <- unique(st[st$player_id %in% extra & !is.na(st$player_name), c("player_id", "player_name")])
    still <- extra[is.na(pname[extra])]
    pname[still] <- nm_pbp$player_name[match(still, nm_pbp$player_id)]
  }
  pos_ok <- function(p) !is.na(p) && grepl("^(PG|SG|SF|PF|C|G|F)(/(PG|SG|SF|PF|C|G|F))?$", p)
  players <- lapply(sort(used), function(pid) list(
    player_id = pid,
    player_name = if (is.na(pname[pid])) pid else unname(pname[pid]),
    position = if (pos_ok(ppos[pid])) unname(ppos[pid]) else NA))

  label <- rotation_season_label(season)
  out <- list(team = team, season = label,
              generated_at = format(as.POSIXct(generated_at), tz = "UTC", "%Y-%m-%dT%H:%M:%SZ"),
              players = players, games = games, stints = stints)
  if (!dir.exists(out_dir)) dir.create(out_dir, recursive = TRUE)
  path <- file.path(out_dir, sprintf("%s_stints_%s.json", tolower(team), label))
  jsonlite::write_json(out, path, auto_unbox = TRUE, digits = NA, na = "null", null = "null")
  excluded <- if (length(excluded)) do.call(rbind, excluded) else
    data.frame(game_id = character(0), team = character(0), reason = character(0))
  invisible(list(path = path, games = length(games), stints = length(stints), excluded = excluded))
}

# ------------------------------------------------------------------------------
# Box-score comparison (real data report)
# ------------------------------------------------------------------------------
# Per player and game: event totals from the play-by-play (all of the player's
# events, whether or not he is in the inferred five) against the player box.
BOX_STATS <- c(fgm = "field_goals_made", fga = "field_goals_attempted",
               fg3m = "three_point_field_goals_made", fg3a = "three_point_field_goals_attempted",
               ftm = "free_throws_made", fta = "free_throws_attempted",
               oreb = "offensive_rebounds", dreb = "defensive_rebounds",
               ast = "assists", tov = "turnovers")

player_event_totals <- function(ev) {
  ids <- unique(c(ev$player_id[!is.na(ev$player_id)], ev$assist_id[!is.na(ev$assist_id)]))
  do.call(rbind, lapply(ids, function(pid) {
    e <- ev[ev$player_id %in% pid, ]
    data.frame(player_id = pid,
               fgm = sum(e$kind == "fga" & e$made), fga = sum(e$kind == "fga"),
               fg3m = sum(e$kind == "fga" & e$made & e$zone == "three"), fg3a = sum(e$kind == "fga" & e$zone == "three"),
               ftm = sum(e$kind == "fta" & e$made), fta = sum(e$kind == "fta"),
               oreb = sum(e$kind == "oreb"), dreb = sum(e$kind == "dreb"),
               ast = sum(ev$assist_id %in% pid), tov = sum(e$kind == "tov"),
               stringsAsFactors = FALSE)
  }))
}

compare_events_to_box <- function(ev, box_game) {
  tot <- player_event_totals(ev)
  b <- data.frame(player_id = as.character(box_game$athlete_id), stringsAsFactors = FALSE)
  for (k in names(BOX_STATS)) b[[paste0("box_", k)]] <- suppressWarnings(as.numeric(box_game[[BOX_STATS[[k]]]]))
  b <- b[!(rowSums(is.na(b[, -1, drop = FALSE])) == length(BOX_STATS)), , drop = FALSE]
  m <- merge(tot, b, by = "player_id", all = TRUE)
  for (k in names(BOX_STATS)) {
    m[[k]][is.na(m[[k]])] <- 0
    m[[paste0("box_", k)]][is.na(m[[paste0("box_", k)]])] <- 0
  }
  m$game_id <- as.character(box_game$game_id[1])
  m
}
