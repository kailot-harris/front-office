# ==============================================================================
# build_hot_players.R - Hot Players board data layer
#
# Writes web/public/data/hot_players.json, read by /hot-players: every player's
# average over his last 5, 9 and 18 games as a z-score against the league, with
# his usual level (earlier games this season) on the same scale.
#
# INPUTS (real files only; a missing one stops the stage, nothing is fetched):
#   cache/nba_player_box_<season>.rds              current-season box scores
#   docs/research/hot_players_reliability.json     which stats may be ranked, and
#                                                  each stat's scale (one-off check)
#   data/nba_prior_player_ids.csv                  players with an earlier NBA season
#   web/public/data/projections_season_teams.json  each team's conference
#
# RELIABILITY (owner rule 2026-12-09): a stat is ranked in a window only when the
# check found r >= 0.7; from 0.5 to 0.7 its averages are listed with no z-score
# or rank; below 0.5 it is left out of that window.
#
# ROOKIES: a player with no game in an earlier season. The list is refreshed
# once a season by tools/update_prior_player_ids.R (it holds each id's latest season). If it does not reach last
# season, or a new id is old enough to predate it, rookie is null, never a guess.
# ==============================================================================
.HP_DIR <- local({
  f <- sub("^--file=", "", commandArgs(FALSE)[grepl("^--file=", commandArgs(FALSE))])
  d <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (file.exists(file.path(d, "R", "hot_players.R"))) d else getwd()
})
suppressPackageStartupMessages(library(jsonlite))
if (!exists("CACHE_DIR") || !exists("WEB_JSON_HOT_PLAYERS") || !exists("write_json_atomic"))
  source(file.path(.HP_DIR, "config.R"), local = TRUE)
source(file.path(.HP_DIR, "R", "standard_scores.R"), local = TRUE)
source(file.path(.HP_DIR, "R", "hot_players.R"), local = TRUE)

HP_ABBR <- c(GS = "GSW", SA = "SAS", NY = "NYK", UTAH = "UTA", NO = "NOP", WSH = "WAS")
HP_STAT_FIELDS <- c("avg", "usual_avg", "z", "usual_z", "diff", "percentile", "rank")
HP_NEW_ID_FLOOR <- 4000000  # ESPN ids below this were issued before the prior list starts (2016-17)

hp_site_team <- function(x) { hit <- x %in% names(HP_ABBR); x[hit] <- HP_ABBR[x[hit]]; unname(x) }

# TRUE, FALSE or NA (not known). prior: data frame player_id, last_season.
hp_rookie <- function(ids, prior, season) {
  if (!nrow(prior) || max(prior$last_season) != season - 1L) return(rep(NA, length(ids)))
  out <- !(ids %in% as.character(prior$player_id))
  out[out & as.numeric(ids) < HP_NEW_ID_FLOOR] <- NA
  out
}

# diff_reliability: results of tools/hot_players_diff_reliability.R. A difference
# with no result there (or NULL) is hidden. Kept on purpose while HP_SHOW_DIFF is
# FALSE: the planned change board reuses it (owner 2026-12-21).
hp_build_payload <- function(d, reliability, prior, conferences, season, now = Sys.time(), diff_reliability = NULL) {
  # A new season with no regular-season games yet: an empty board for that season,
  # never last season's.
  if (!nrow(d)) d <- d[0, ] else if (!identical(unique(d$season), as.integer(season))) stop("build_hot_players: box scores are not the current season's")
  league_games <- length(unique(d$game_id))
  waiting <- league_games < HP_MIN_LEAGUE_GAMES   # before 150 league games: an empty board
  through <- if (nrow(d) && !waiting) max(d$date) else NA; k <- names(HP_STATS)
  found <- reliability$results
  status_of <- function(n, s) {
    hit <- Filter(function(r) r$window == n && r$stat == s, found)
    if (length(hit) != 1L) stop(sprintf("no reliability result for %s over %d games", s, n))
    hit[[1]]
  }
  windows <- list(); board <- list()
  for (n in HP_WINDOWS) {
    r <- if (!waiting) hp_window_rows(d, n, through)
    # Too few players to compare: the window stays empty until 10 qualify.
    if (!is.null(r) && nrow(r) < SS_MIN_GROUP) r <- NULL
    if (!is.null(r)) {
      r$team <- hp_site_team(r$team); r$conference <- unname(conferences[r$team])
      if (anyNA(r$conference)) stop("no conference for team ", paste(unique(r$team[is.na(r$conference)]), collapse = ", "))
      r$position <- ifelse(substr(r$position, 1, 1) %in% SS_NBA_POSITIONS, substr(r$position, 1, 1), NA)
      r$rookie <- hp_rookie(r$id, prior, season)
      if (anyNA(r$rookie)) cat(sprintf("[WARN] build_hot_players: rookie not known for %d players in the last-%d window (after a new season starts, run tools/update_prior_player_ids.R)\n", sum(is.na(r$rookie)), n))
    }
    diff_of <- function(s) { h <- Filter(function(r) r$window == n && r$stat == s, diff_reliability$results)
      if (length(h) == 1L) h[[1]] else list(status = "hidden", r = NULL) }
    stat_meta <- lapply(k, function(s) { x <- status_of(n, s); y <- if (x$status == "ranked") diff_of(s) else list(status = "hidden", r = NULL)
      list(key = s, status = x$status, reliability = x$r, diff_status = y$status, diff_reliability = y$r) })
    windows[[length(windows) + 1L]] <- list(games = n, player_count = if (is.null(r)) 0L else nrow(r), stats = stat_meta)
    rows <- list()
    if (!is.null(r)) {
      cols <- list()
      for (m in stat_meta) if (m$status != "hidden") {
        s <- m$key; now_v <- r[[paste0("now_", s)]]; us_v <- r[[paste0("usual_", s)]]
        sc <- if (m$status == "ranked") hp_score(now_v, us_v, reliability$scales[[s]]$z_type) else NULL
        if (!is.null(sc) && m$diff_status == "hidden") sc$diff <- NA_real_
        cols[[s]] <- list(now = round(now_v, 1), usual = round(us_v, 1), sc = sc,
                          rank = if (is.null(sc) || anyNA(sc$z)) NULL else rank(-round(now_v, 6), ties.method = "min", na.last = "keep"))
      }
      num <- function(v, i) if (is.null(v) || is.na(v[i])) NA else v[i]
      rows <- lapply(order(r$name, r$id), function(i) list(
        player_id = r$id[i], player = r$name[i], team = r$team[i], position = r$position[i],
        conference = r$conference[i], rookie = r$rookie[i], minutes = round(r$minutes[i], 1),
        last_game = as.character(r$last_game[i]), earlier_games = r$earlier_games[i],
        # Order: HP_STAT_FIELDS. Arrays keep the page small (about 280 players x 3 windows x 7 stats).
        stats = lapply(cols, function(cc) list(cc$now[i], num(cc$usual, i), num(cc$sc$z, i), num(cc$sc$usual_z, i),
                                               num(cc$sc$diff, i), num(cc$sc$percentile, i), num(cc$rank, i)))))
    }
    board[[length(board) + 1L]] <- list(games = n, players = rows)
  }
  list(
    schema_version = 1L, generated_at = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    season = sprintf("%d-%02d", season - 1L, season %% 100L), through_date = if (is.na(through)) NULL else as.character(through),
    default_window = HP_DEFAULT_WINDOW, default_stat = HP_DEFAULT_STAT,
    league_games = league_games,
    rules = list(min_minutes = HP_MIN_MPG, active_days = HP_ACTIVE_DAYS, usual_min_games = HP_USUAL_GAMES,
                 min_league_games = HP_MIN_LEAGUE_GAMES),
    stats = lapply(k, function(s) list(key = s, label = HP_STATS[[s]], scale = reliability$scales[[s]]$z_type)),
    stat_fields = HP_STAT_FIELDS, windows = windows, boards = board)
}

# The parts a board file must have besides its season. A file holding only a season
# (or a season and a date) is not a board: it is never kept, rolled back to or
# replaced as if it were one.
HP_BOARD_PARTS <- c("windows", "boards")

# The board on disk, or NULL when it is not a board: unreadable, no "YYYY-YY" season,
# any of `parts` missing or not a list, or `check(board)` not TRUE (the change board
# passes its own; Hot Players has none).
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

build_hot_players <- function(season = CURRENT_SEASON,
                              player_box_path = file.path(CACHE_DIR, sprintf("nba_player_box_%d.rds", season)),
                              reliability_path = file.path(PROJECT_DIR, "docs", "research", "hot_players_reliability.json"),
                              diff_reliability_path = file.path(PROJECT_DIR, "docs", "research", "hot_players_diff_reliability.json"),
                              prior_path = file.path(PROJECT_DIR, "data", "nba_prior_player_ids.csv"),
                              teams_path = WEB_JSON_PROJECTIONS_SEASON_TEAMS,
                              output_json = WEB_JSON_HOT_PLAYERS, now = Sys.time()) {
  label <- sprintf("%d-%02d", as.integer(season) - 1L, as.integer(season) %% 100L)
  for (p in c(reliability_path, if (HP_SHOW_DIFF) diff_reliability_path, prior_path, teams_path))
    if (!file.exists(p)) stop("build_hot_players: missing input ", basename(p), call. = FALSE)
  if (!file.exists(player_box_path) && !hp_may_write_empty(output_json, label))
    stop("build_hot_players: missing input ", basename(player_box_path), call. = FALSE)
  d <- if (file.exists(player_box_path)) hp_clean_box(readRDS(player_box_path)) else NULL
  if (is.null(d) || !nrow(d)) {
    if (!hp_may_write_empty(output_json, label))
      stop("build_hot_players: no played regular-season games, but ", label, " has already started", call. = FALSE)
    d <- hp_clean_box(data.frame(game_id = character(0), season = integer(0), season_type = integer(0), game_date = character(0),
      athlete_id = character(0), athlete_display_name = character(0), team_abbreviation = character(0),
      opponent_team_abbreviation = character(0), athlete_position_abbreviation = character(0), minutes = numeric(0),
      did_not_play = logical(0), points = numeric(0), rebounds = numeric(0), assists = numeric(0), steals = numeric(0),
      blocks = numeric(0), three_point_field_goals_made = numeric(0)))
  }
  hp_check_teams(d)
  # Under 150 league games the board is empty; that may replace only an empty or
  # another season's board, never a full one (a partial input must not wipe it).
  if (length(unique(d$game_id)) < HP_MIN_LEAGUE_GAMES && !hp_may_write_empty(output_json, label))
    stop(sprintf("build_hot_players: only %d league games in the input, but %s's board is already open",
                 length(unique(d$game_id)), label), call. = FALSE)
  if (nrow(d) && hp_board_is_newer(output_json, label, max(d$date)))
    stop(sprintf("build_hot_players: the input ends %s, but the board on disk already runs later; keeping it",
                 format(max(d$date))), call. = FALSE)
  tm <- fromJSON(teams_path)
  payload <- hp_build_payload(d, fromJSON(reliability_path, simplifyVector = FALSE),
                              utils::read.csv(prior_path, colClasses = c("character", "integer")),
                              stats::setNames(tm$conference, tm$team), as.integer(season), now,
                              if (HP_SHOW_DIFF) fromJSON(diff_reliability_path, simplifyVector = FALSE))
  write_json_atomic(payload, output_json, auto_unbox = TRUE, na = "null", null = "null", digits = 4)
  cat(sprintf(">>> [HOT PLAYERS] Wrote %s (through %s): %s players in the last %s games\n", output_json, payload$through_date,
              paste(vapply(payload$windows, `[[`, 0L, "player_count"), collapse = "/"), paste(HP_WINDOWS, collapse = "/")))
  invisible(payload)
}

if (!nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN"))) build_hot_players()
