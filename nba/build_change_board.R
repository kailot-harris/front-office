# ==============================================================================
# build_change_board.R - Change board data layer
#
# Writes web/public/data/change_board.json, read by the Change board page: for
# each stat and window (last 9 or 18 games), the players whose per-minute level
# over the window differs from their own earlier games this season by more than
# shuffling the games explains (R/change_board.R), split into Improved and
# Slumped. It describes games already played; it says nothing about later ones.
# Design: docs/superpowers/specs/2026-12-21-change-board-design.md (with its two
# owner amendments of 2026-12-22).
#
# INPUTS (real files only; a missing one stops the stage, nothing is fetched):
#   cache/nba_player_box_<season>.rds              current-season box scores
#   data/nba_prior_player_ids.csv                  players with an earlier NBA season
#   web/public/data/projections_season_teams.json  each team's conference
#
# SEED: the through date as a number (20261221 for 2026-12-21), so a rebuild of
# the same night is identical. Each player's tests and start date add their own
# offset (cb_player_seed), as in the #613 study.
#
# The Hot Players stage's helpers (cleaning, team codes, rookies and the guards
# that keep a good board on disk) are reused from build_hot_players.R.
# ==============================================================================
.CB_DIR <- local({
  f <- sub("^--file=", "", commandArgs(FALSE)[grepl("^--file=", commandArgs(FALSE))])
  d <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (file.exists(file.path(d, "R", "change_board.R"))) d else getwd()
})
suppressPackageStartupMessages(library(jsonlite))
.cb_env <- environment()
# Load build_hot_players.R's functions without running the Hot Players stage.
local({
  old <- Sys.getenv("NBA_SKIP_STAGE_AUTORUN", unset = NA)
  Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
  on.exit(if (is.na(old)) Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN") else Sys.setenv(NBA_SKIP_STAGE_AUTORUN = old))
  sys.source(file.path(.CB_DIR, "build_hot_players.R"), envir = .cb_env)
})
if (!exists("WEB_JSON_CHANGE_BOARD")) source(file.path(.CB_DIR, "config.R"), local = TRUE)
source(file.path(.CB_DIR, "R", "change_board.R"), local = TRUE)

# The parts a change_board.json must have besides its season (see hp_read_board).
CB_BOARD_PARTS <- c("windows", "rules")
# A build slower than this many seconds prints a [WARN] line (not a gate failure).
CB_SLOW_SECS <- 120

cb_seed <- function(through) as.integer(format(as.Date(through), "%Y%m%d"))

# A Change board file also carries date_display and never Hot Players' boards, so a
# Hot Players file (which has windows and rules-like parts) is never taken for one.
# tools/publish_web.R's .PW_BOARDS repeats this check; tests/test_change_board.R
# keeps the two in step.
cb_is_board <- function(j) is.character(j$date_display) && length(j$date_display) == 1L && is.null(j$boards)

# The published change per 36: the unrounded change rounded to 1 decimal, or to 2
# when 1 decimal would show 0.0 (a listed change is never shown as no change).
cb_published_change <- function(change) {
  c1 <- round(change, 1)
  ifelse(c1 == 0, round(change, 2), c1)
}

# Row order within a list: the published change, largest first (Improved) or most
# negative first (Slumped), then the unrounded change the same way, then id.
cb_list_order <- function(pub, change, id, improved) {
  if (improved) order(-pub, -change, id) else order(pub, change, id)
}

# Listed players of one view as published rows, largest change first.
# v: cb_test_view() output. d: the cleaned season. Returns list(improved, slumped).
cb_view_rows <- function(d, v, stat, n, through, seed, conferences, prior, season) {
  L <- v[v$listed, , drop = FALSE]
  if (!nrow(L)) return(list(improved = list(), slumped = list()))
  rook <- hp_rookie(L$id, prior, season)
  if (anyNA(rook)) cat(sprintf("[WARN] build_change_board: rookie not known for %d listed players (%s, last %d games; after a new season starts, run tools/update_prior_player_ids.R)\n",
                               sum(is.na(rook)), stat, n))
  pub <- cb_published_change(L$change36)
  rows <- lapply(seq_len(nrow(L)), function(i) {
    id <- L$id[i]
    g <- d[d$id == id & d$date <= through, , drop = FALSE]
    g <- g[order(g$date, g$game_id), , drop = FALSE]; m <- nrow(g)
    st <- cb_start(g[[stat]], g$min, g$date, sign(L$change36[i]), seed = seed + cb_player_seed(id, stat, n))
    known <- g$name[!is.na(g$name) & nzchar(g$name)]   # the source has left names blank
    team <- hp_site_team(g$team[m]); conf <- unname(conferences[team])
    if (is.na(conf)) stop("no conference for team ", team, call. = FALSE)
    pos <- substr(g$position[m], 1, 1)
    e36 <- round(L$earlier36[i], 1); r36 <- round(L$recent36[i], 1)
    list(id = id, name = if (length(known)) known[length(known)] else "Name not listed", team = team,
         position = if (!is.na(pos) && pos %in% SS_NBA_POSITIONS) pos else NA, conference = conf, rookie = rook[i],
         # The change is the unrounded change rounded once (cb_published_change), so it is
         # never 0.0 and keeps the list in order; it is within 0.1 of recent36 - earlier36.
         earlier36 = e36, recent36 = r36, change36 = pub[i],
         min_earlier = round(L$min_earlier[i], 1), min_recent = round(L$min_recent[i], 1),
         # Amendment 1: the estimated start only; its range is not published.
         since = if (is.na(st$start_date)) NA else as.character(st$start_date),
         games_since = if (is.na(st$games_since)) NA else st$games_since)
  })
  up <- L$change36 > 0
  list(improved = rows[which(up)[cb_list_order(pub[up], L$change36[up], L$id[up], TRUE)]],
       slumped = rows[which(!up)[cb_list_order(pub[!up], L$change36[!up], L$id[!up], FALSE)]])
}

cb_build_payload <- function(d, prior, conferences, season, now = Sys.time()) {
  # A new season with no regular-season games yet: an empty board for that season,
  # never last season's.
  if (!nrow(d)) d <- d[0, ] else if (!identical(unique(d$season), as.integer(season))) stop("build_change_board: box scores are not the current season's")
  league_games <- length(unique(d$game_id))
  waiting <- league_games < HP_MIN_LEAGUE_GAMES   # before 150 league games: an empty board
  through <- if (nrow(d) && !waiting) max(d$date) else NA
  seed <- if (is.na(through)) NA_integer_ else cb_seed(through)
  windows <- lapply(CB_WINDOWS, function(n) list(n = n, stats = lapply(CB_STATS, function(s) {
    v <- if (!waiting) cb_test_view(d, s, n, through, seed)
    r <- if (is.null(v)) list(improved = list(), slumped = list()) else cb_view_rows(d, v, s, n, through, seed, conferences, prior, season)
    list(key = s, label = HP_STATS[[s]], tested = if (is.null(v)) 0L else nrow(v), improved = r$improved, slumped = r$slumped)
  })))
  list(
    season = sprintf("%d-%02d", season - 1L, season %% 100L), generated_at = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    through_date = if (is.na(through)) NULL else as.character(through), league_games = league_games,
    date_display = CB_DATE_DISPLAY,
    rules = list(min_minutes = HP_MIN_MPG, active_days = HP_ACTIVE_DAYS, earlier_min_games = HP_USUAL_GAMES,
                 min_league_games = HP_MIN_LEAGUE_GAMES, q = CB_BH_Q, windows = CB_WINDOWS),
    windows = windows)
}

build_change_board <- function(season = CURRENT_SEASON,
                               player_box_path = file.path(CACHE_DIR, sprintf("nba_player_box_%d.rds", season)),
                               prior_path = file.path(PROJECT_DIR, "data", "nba_prior_player_ids.csv"),
                               teams_path = WEB_JSON_PROJECTIONS_SEASON_TEAMS,
                               output_json = WEB_JSON_CHANGE_BOARD, now = Sys.time()) {
  t0 <- Sys.time()
  label <- sprintf("%d-%02d", as.integer(season) - 1L, as.integer(season) %% 100L)
  for (p in c(prior_path, teams_path)) if (!file.exists(p)) stop("build_change_board: missing input ", basename(p), call. = FALSE)
  if (!file.exists(player_box_path) && !hp_may_write_empty(output_json, label, CB_BOARD_PARTS, cb_is_board))
    stop("build_change_board: missing input ", basename(player_box_path), call. = FALSE)
  d <- if (file.exists(player_box_path)) hp_clean_box(readRDS(player_box_path)) else NULL
  if (is.null(d) || !nrow(d)) {
    if (!hp_may_write_empty(output_json, label, CB_BOARD_PARTS, cb_is_board))
      stop("build_change_board: no played regular-season games, but ", label, " has already started", call. = FALSE)
    d <- hp_clean_box(data.frame(game_id = character(0), season = integer(0), season_type = integer(0), game_date = character(0),
      athlete_id = character(0), athlete_display_name = character(0), team_abbreviation = character(0),
      opponent_team_abbreviation = character(0), athlete_position_abbreviation = character(0), minutes = numeric(0),
      did_not_play = logical(0), points = numeric(0), rebounds = numeric(0), assists = numeric(0), steals = numeric(0),
      blocks = numeric(0), three_point_field_goals_made = numeric(0)))
  }
  hp_check_teams(d, "build_change_board")
  # Under 150 league games the board is empty; that may replace only an empty or
  # another season's board, never an open one (a partial input must not wipe it).
  if (length(unique(d$game_id)) < HP_MIN_LEAGUE_GAMES && !hp_may_write_empty(output_json, label, CB_BOARD_PARTS, cb_is_board))
    stop(sprintf("build_change_board: only %d league games in the input, but %s's board is already open",
                 length(unique(d$game_id)), label), call. = FALSE)
  if (nrow(d) && hp_board_is_newer(output_json, label, max(d$date), CB_BOARD_PARTS, cb_is_board))
    stop(sprintf("build_change_board: the input ends %s, but the board on disk already runs later; keeping it",
                 format(max(d$date))), call. = FALSE)
  tm <- fromJSON(teams_path)
  payload <- cb_build_payload(d, utils::read.csv(prior_path, colClasses = c("character", "integer")),
                              stats::setNames(tm$conference, tm$team), as.integer(season), now)
  write_json_atomic(payload, output_json, auto_unbox = TRUE, na = "null", null = "null", digits = 4)
  counts <- vapply(payload$windows, function(w) sprintf("last %d: %d improved, %d slumped", w$n,
    sum(vapply(w$stats, function(s) length(s$improved), 0L)), sum(vapply(w$stats, function(s) length(s$slumped), 0L))), "")
  cat(sprintf(">>> [CHANGE BOARD] Wrote %s (through %s) in %.0fs: %s\n", output_json,
              if (is.null(payload$through_date)) "waiting for 150 league games" else payload$through_date,
              as.numeric(difftime(Sys.time(), t0, units = "secs")), paste(counts, collapse = "; ")))
  took <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  # No ">>> " prefix: a slow night is reported, never a stage warning for the publish gate's D scan.
  if (took > CB_SLOW_SECS) cat(sprintf("[WARN] build_change_board: took %.0fs\n", took))
  invisible(payload)
}

if (!nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN"))) build_change_board()
