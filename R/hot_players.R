# ==============================================================================
# R/hot_players.R - window, score and board-file helpers (the retired Hot Players board's)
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

# ---- Shared with the Change board (moved from the retired build_hot_players.R, no body changes) ----
HP_ABBR <- c(GS = "GSW", SA = "SAS", NY = "NYK", UTAH = "UTA", NO = "NOP", WSH = "WAS")
HP_NEW_ID_FLOOR <- 4000000  # ESPN ids below this were issued before the prior list starts (2016-17)

hp_site_team <- function(x) { hit <- x %in% names(HP_ABBR); x[hit] <- HP_ABBR[x[hit]]; unname(x) }

# TRUE, FALSE or NA (not known). prior: data frame player_id, last_season.
hp_rookie <- function(ids, prior, season) {
  if (!nrow(prior) || max(prior$last_season) != season - 1L) return(rep(NA, length(ids)))
  out <- !(ids %in% as.character(prior$player_id))
  out[out & as.numeric(ids) < HP_NEW_ID_FLOOR] <- NA
  out
}

# The parts a board file must have besides its season. A file holding only a season
# (or a season and a date) is not a board: it is never kept, rolled back to or
# replaced as if it were one.
HP_BOARD_PARTS <- c("windows", "boards")

# The board on disk, or NULL when it is not a board: unreadable, no "YYYY-YY" season,
# any of `parts` missing or not a list, or `check(board)` not TRUE (the change board
# passes its own).
hp_read_board <- function(path, parts = HP_BOARD_PARTS, check = NULL) {
  old <- tryCatch(fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(old) || !is.character(old$season) || length(old$season) != 1L || !grepl("^\\d{4}-\\d{2}$", old$season)) return(NULL)
  if (!all(vapply(parts, function(k) is.list(old[[k]]), logical(1)))) return(NULL)
  if (!is.null(check) && !isTRUE(check(old))) return(NULL)
  old
}

# An empty board is written only before the season's first game: when there is no
# board yet, the board is another season's, or it is this season's empty board.
# Otherwise no games means bad input, so the run stops and the last good file stays.
# `parts`: the board's own structure (the change board passes its own).
hp_may_write_empty <- function(output_json, season_label, parts = HP_BOARD_PARTS, check = NULL) {
  if (!file.exists(output_json)) return(TRUE)
  old <- hp_read_board(output_json, parts, check)
  # An unreadable board, or one without a "YYYY-YY" season or its parts, is not proof
  # the season has not started: stop rather than overwrite it.
  if (is.null(old)) return(FALSE)
  !identical(old$season, season_label) || is.null(old$through_date)
}

# TRUE when this season's board on disk already runs past `through` (owner 2026-12-21,
# "Fix first"): a shorter input must not roll the board back to an older date. The
# same date (a rerun) writes. An empty board (null date), another season's, one that
# is not a board, or a through_date that is not a date never trips it.
hp_board_is_newer <- function(output_json, season_label, through, parts = HP_BOARD_PARTS, check = NULL) {
  if (!file.exists(output_json)) return(FALSE)
  old <- hp_read_board(output_json, parts, check)
  if (is.null(old) || !identical(old$season, season_label) || !is.character(old$through_date) || length(old$through_date) != 1L) return(FALSE)
  isTRUE(as.Date(old$through_date, format = "%Y-%m-%d") > as.Date(through))
}

# All 30 teams appear once the season is two weeks old; fewer means team codes
# changed (e.g. GS to GSW) and a team is being dropped without notice.
# `who`: the stage named in the error (the Change board passes its own).
hp_check_teams <- function(d, who = "build_hot_players") {
  if (nrow(d) && as.numeric(max(d$date) - min(d$date)) >= 14 && length(unique(d$team)) < length(HP_NBA_TEAMS))
    stop(sprintf("%s: only %d of %d teams in two weeks of games; missing %s", who, length(unique(d$team)),
                 length(HP_NBA_TEAMS), paste(setdiff(HP_NBA_TEAMS, d$team), collapse = ", ")), call. = FALSE)
  invisible(TRUE)
}
