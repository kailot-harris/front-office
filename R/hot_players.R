# ==============================================================================
# R/hot_players.R - the Hot Players board's calculations
#
# How far a player's average over his last 5, 9 or 18 games sits from the
# league's, as a z-score, with his usual level (earlier games this season) on
# the same scale. Describes games already played; it says nothing about later
# ones. Design: docs/superpowers/specs/2026-12-21-hot-players-board-design.md.
# Pure functions, base R only. Needs R/standard_scores.R (percentile_midrank,
# z_transform, SS_MIN_GROUP).
# ==============================================================================

HP_WINDOWS       <- c(5L, 9L, 18L)
HP_DEFAULT_WINDOW <- 9L
HP_MIN_MPG       <- 15    # design: average minutes over the window
HP_ACTIVE_DAYS   <- 14L   # design: a game in the last 14 days
HP_USUAL_GAMES   <- 10L   # design: earlier games needed for a usual level
HP_DEFAULT_STAT  <- "pra"
# Owner, 2026-12-21: the board waits for 150 league games each season, so the
# thin early weeks are never published.
HP_MIN_LEAGUE_GAMES <- 150L
# Owner, 2026-12-21: the change from a player's usual level goes to its own board,
# shown only when significant; this board does not show it.
HP_SHOW_DIFF <- FALSE
HP_STATS <- list(
  pra  = "Pts + reb + ast",
  pts  = "Points",
  reb  = "Rebounds",
  ast  = "Assists",
  fg3m = "Threes made",
  stl  = "Steals",
  blk  = "Blocks")

# ESPN's codes for the 30 teams. All-Star and exhibition sides are filed as
# regular season, so both teams of a game are checked against this list.
HP_NBA_TEAMS <- c("ATL", "BKN", "BOS", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GS",
                  "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NO", "NY",
                  "OKC", "ORL", "PHI", "PHX", "POR", "SA", "SAC", "TOR", "UTAH", "WSH")

# Regular-season games a player appeared in, one row each, oldest first.
hp_clean_box <- function(raw) {
  need <- c("game_id", "season", "season_type", "game_date", "athlete_id", "athlete_display_name",
            "team_abbreviation", "opponent_team_abbreviation", "athlete_position_abbreviation",
            "minutes", "did_not_play", "points", "rebounds", "assists", "steals", "blocks",
            "three_point_field_goals_made")
  miss <- setdiff(need, names(raw))
  if (length(miss)) stop("box scores lack columns: ", paste(miss, collapse = ", "))
  raw <- as.data.frame(raw)
  p <- raw[raw$season_type %in% 2L & raw$team_abbreviation %in% HP_NBA_TEAMS &
             raw$opponent_team_abbreviation %in% HP_NBA_TEAMS & !(raw$did_not_play %in% TRUE) &
             !is.na(raw$minutes) & raw$minutes > 0, , drop = FALSE]
  d <- data.frame(
    season = as.integer(p$season), game_id = as.character(p$game_id), date = as.Date(p$game_date),
    id = as.character(p$athlete_id), name = as.character(p$athlete_display_name),
    team = as.character(p$team_abbreviation), position = as.character(p$athlete_position_abbreviation),
    min = as.numeric(p$minutes), pts = as.numeric(p$points), reb = as.numeric(p$rebounds),
    ast = as.numeric(p$assists), fg3m = as.numeric(p$three_point_field_goals_made),
    stl = as.numeric(p$steals), blk = as.numeric(p$blocks), stringsAsFactors = FALSE)
  d$pra <- d$pts + d$reb + d$ast
  num <- c("min", names(HP_STATS))
  # The source has listed a player twice under two ids in the same games. An
  # exact copy is dropped (the older id stays); a differing pair stops the run.
  # Rows without a name cannot be matched this way and are left alone.
  d <- d[order(d$game_id, d$team, d$name, suppressWarnings(as.numeric(d$id))), , drop = FALSE]
  named <- !is.na(d$name) & nzchar(d$name)
  person <- ifelse(named, paste(d$game_id, d$team, d$name), paste(d$game_id, d$id))
  copy <- duplicated(person)
  if (any(copy)) {
    first <- match(person[copy], person)
    if (!isTRUE(all(as.matrix(d[which(copy), num]) == as.matrix(d[first, num]))))
      stop("one name appears twice in a team's game with different stats")
    d <- d[!copy, , drop = FALSE]
  }
  bad <- colSums(is.na(d[num]))
  if (any(bad > 0)) stop("missing values among played rows: ", paste(names(bad)[bad > 0], bad[bad > 0], collapse = ", "))
  if (anyDuplicated(d[c("game_id", "id")])) stop("duplicate player-games")
  d <- d[order(d$season, d$id, d$date, d$game_id), , drop = FALSE]
  rownames(d) <- NULL
  d
}

# The games of every player who counts for a window: at least n games, 15+
# minutes a game over the last n, and a game in the 14 days to `as_of`.
# d: one season from hp_clean_box(). Returns a list, one data frame per player.
hp_eligible <- function(d, n, as_of) {
  if (length(unique(d$season)) > 1L) stop("hp_eligible() takes one season at a time")
  as_of <- as.Date(as_of)
  past <- d[d$date <= as_of, , drop = FALSE]
  Filter(function(g) nrow(g) >= n && mean(utils::tail(g$min, n)) >= HP_MIN_MPG &&
           as.integer(as_of - g$date[nrow(g)]) <= HP_ACTIVE_DAYS, split(past, past$id))
}

# One row per eligible player: identity from his newest game, the window's
# averages (now_*) and his earlier games' averages (usual_*, NA under 10 games).
hp_window_rows <- function(d, n, as_of) {
  L <- hp_eligible(d, n, as_of)
  if (!length(L)) return(NULL)
  k <- names(HP_STATS)
  rows <- lapply(L, function(g) {
    known <- g$name[!is.na(g$name) & nzchar(g$name)]  # the source has left names blank
    m <- nrow(g); w <- g[(m - n + 1L):m, , drop = FALSE]; before <- g[seq_len(m - n), , drop = FALSE]
    now <- colMeans(w[k])
    usual <- if (nrow(before) >= HP_USUAL_GAMES) colMeans(before[k]) else stats::setNames(rep(NA_real_, length(k)), k)
    cbind(data.frame(id = g$id[m], name = if (length(known)) known[length(known)] else "Name not listed", team = g$team[m], position = g$position[m],
                     minutes = mean(w$min), last_game = w$date[n],
                     earlier_games = nrow(before), stringsAsFactors = FALSE),
          as.data.frame(as.list(stats::setNames(now, paste0("now_", k)))),
          as.data.frame(as.list(stats::setNames(usual, paste0("usual_", k)))))
  })
  out <- do.call(rbind, rows); rownames(out) <- NULL
  out
}

# z-scores for one stat and window. `now`: window averages of every eligible
# player (the league). `usual`: the same players' earlier averages, put on the
# league scale of `now`, so the difference is the player's own change.
# The difference is taken from the published 2-decimal scores, so it adds up.
hp_score <- function(now, usual, z_type) {
  na <- rep(NA_real_, length(now))
  if (length(now) < SS_MIN_GROUP) return(data.frame(z = na, usual_z = na, diff = na, percentile = na))
  t_now <- z_transform(now, z_type); s <- stats::sd(t_now)
  if (is.na(s) || s <= 0) return(data.frame(z = na, usual_z = na, diff = na, percentile = percentile_midrank(now)))
  z <- round((t_now - mean(t_now)) / s, 2)
  u <- round((z_transform(usual, z_type) - mean(t_now)) / s, 2)
  data.frame(z = z, usual_z = u, diff = round(z - u, 2), percentile = percentile_midrank(now))
}
