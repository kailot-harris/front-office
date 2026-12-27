# ==============================================================================
# export_live_params.R  (NFL_analytics#268, In-Game Companion Phase 0)
#
# Writes two files for the browser live layer, on every pipeline run (Stage 14.0b):
#   * web/public/data/live_params.json      - the pre-game model's constants
#   * web/public/data/nfl_team_crosswalk.json - ESPN <-> nflverse team crosswalk, plus
#     the nflverse game_id <-> ESPN event id map for the current season's schedule
#
# NO LITERALS: every model value below is read from an R object, never re-typed here.
#   - NFL_MARGIN_SIGMA, NFL_HCA, ELO_K_FACTOR, QB_INJURY_RATING_PENALTY_PTS, NFL_GAME_MINUTES,
#     NFL_PREGAME_MODEL_ID, CURRENT_SEASON, the schema versions and NFL_ESPN_TEAM_CROSSWALK
#     come from config.R.
#   - ELO_HCA_POINTS, ELO_MOV_C, ELO_POINTS_PER_MARGIN_PT, ELO_INITIAL_RATING and
#     ELO_SEASON_CARRYOVER are the FiveThirtyEight reference constants that tools/elo_model.R
#     deliberately keeps local (see its header and config.R's ELO_K_FACTOR comment). This
#     script sources tools/elo_model.R, the same file team_ratings_engine.R uses, and reads
#     those objects; it never restates them.
# Each value's source object is recorded in the payload's `sources` block.
#
# The crosswalk is validated before anything is written (nfl_validate_team_crosswalk()):
# every nflverse team exactly once, unique ESPN ids and abbreviations, and every game in the
# CURRENT_SEASON nflverse schedule (CACHE_SCHEDULES) mapped on both sides with an ESPN event
# id. Any problem stop()s, so the stage fails and the publish gate blocks the stale file.
#
# Sourcing defines functions only; run_full_pipeline.R calls run_export_live_params().
# ==============================================================================

if (!exists("NFL_MARGIN_SIGMA") || !exists("NFL_ESPN_TEAM_CROSSWALK")) source("config.R")
if (!exists("ELO_MOV_C") || !exists("ELO_HCA_POINTS")) source(file.path("tools", "elo_model.R"))

.lp_iso_now <- function(now = Sys.time()) format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

.lp_git_commit <- function() {
  out <- tryCatch(suppressWarnings(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)),
                  error = function(e) character(0))
  if (length(out) == 1 && grepl("^[0-9a-f]{40}$", out)) out else NA_character_
}

# Returns a character vector of problems (empty = valid).
# xw: data.frame(nflverse_abbr, espn_abbr, espn_team_id); teams: expected nflverse abbrs;
# schedule: data.frame with game_id, home_team, away_team and (optionally) espn.
nfl_validate_team_crosswalk <- function(xw, teams = names(NFL_TEAMS), schedule = NULL) {
  p <- character(0)
  need <- c("nflverse_abbr", "espn_abbr", "espn_team_id")
  if (!is.data.frame(xw) || !all(need %in% names(xw))) return("crosswalk lacks columns nflverse_abbr/espn_abbr/espn_team_id")
  for (col in need) {
    v <- xw[[col]]
    if (any(is.na(v) | !nzchar(v))) p <- c(p, sprintf("blank %s in crosswalk", col))
    d <- unique(v[duplicated(v)])
    if (length(d)) p <- c(p, sprintf("duplicate %s: %s", col, paste(d, collapse = ", ")))
  }
  missing <- setdiff(teams, xw$nflverse_abbr)
  extra   <- setdiff(xw$nflverse_abbr, teams)
  if (length(missing)) p <- c(p, sprintf("nflverse teams missing from crosswalk: %s", paste(missing, collapse = ", ")))
  if (length(extra))   p <- c(p, sprintf("crosswalk teams not in NFL_TEAMS: %s", paste(extra, collapse = ", ")))
  if (!is.null(schedule)) {
    if (!nrow(schedule)) {
      p <- c(p, "schedule has no games")
    } else {
      bad <- !(schedule$home_team %in% xw$nflverse_abbr) | !(schedule$away_team %in% xw$nflverse_abbr)
      if (any(bad)) p <- c(p, sprintf("schedule games with an unmapped team: %s",
                                      paste(head(schedule$game_id[bad], 10), collapse = ", ")))
      if ("espn" %in% names(schedule)) {
        e <- as.character(schedule$espn)
        if (any(is.na(e) | !nzchar(e))) p <- c(p, sprintf("schedule games without an ESPN event id: %s",
                                                          paste(head(schedule$game_id[is.na(e) | !nzchar(e)], 10), collapse = ", ")))
        de <- unique(e[!is.na(e) & duplicated(e)])
        if (length(de)) p <- c(p, sprintf("duplicate ESPN event ids: %s", paste(de, collapse = ", ")))
      }
      dg <- unique(schedule$game_id[duplicated(schedule$game_id)])
      if (length(dg)) p <- c(p, sprintf("duplicate game_id: %s", paste(dg, collapse = ", ")))
    }
  }
  p
}

build_live_params <- function(now = Sys.time(), commit = .lp_git_commit()) {
  list(
    generated_at   = .lp_iso_now(now),
    schema_version = LIVE_PARAMS_SCHEMA_VERSION,
    sport          = "nfl",
    season         = as.integer(CURRENT_SEASON),
    model_version  = if (is.na(commit)) NFL_PREGAME_MODEL_ID else paste0(NFL_PREGAME_MODEL_ID, "@", substr(commit, 1, 12)),
    model = list(id = NFL_PREGAME_MODEL_ID, code_commit = commit),
    win_probability = list(
      margin_sigma             = NFL_MARGIN_SIGMA,
      home_field_advantage_pts = NFL_HCA,
      formula = "home_win_prob = pnorm(projected_margin / margin_sigma); projected_margin includes home_field_advantage_pts, except at a neutral site"
    ),
    elo = list(
      k_factor                 = ELO_K_FACTOR,
      home_field_advantage_elo = ELO_HCA_POINTS,
      mov_multiplier_c         = ELO_MOV_C,
      elo_points_per_margin_pt = ELO_POINTS_PER_MARGIN_PT,
      initial_rating           = ELO_INITIAL_RATING,
      season_carryover         = ELO_SEASON_CARRYOVER,
      mov_multiplier_formula   = "log(max(abs(margin), 1) + 1) * mov_multiplier_c / (0.001 * winner_elo_diff + mov_multiplier_c)",
      update_formula           = "rating_shift = k_factor * mov_multiplier * (actual - expected)"
    ),
    qb_injury_rating_penalty_pts = QB_INJURY_RATING_PENALTY_PTS,
    game_minutes = NFL_GAME_MINUTES,
    accountability_start_date = LIVE_ACCOUNTABILITY_START_DATE,
    sources = list(
      margin_sigma = "config.R NFL_MARGIN_SIGMA",
      home_field_advantage_pts = "config.R NFL_HCA",
      k_factor = "config.R ELO_K_FACTOR",
      home_field_advantage_elo = "tools/elo_model.R ELO_HCA_POINTS",
      mov_multiplier_c = "tools/elo_model.R ELO_MOV_C",
      elo_points_per_margin_pt = "tools/elo_model.R ELO_POINTS_PER_MARGIN_PT",
      initial_rating = "tools/elo_model.R ELO_INITIAL_RATING",
      season_carryover = "tools/elo_model.R ELO_SEASON_CARRYOVER",
      qb_injury_rating_penalty_pts = "config.R QB_INJURY_RATING_PENALTY_PTS",
      game_minutes = "config.R NFL_GAME_MINUTES",
      accountability_start_date = "config.R LIVE_ACCOUNTABILITY_START_DATE",
      model_id = "config.R NFL_PREGAME_MODEL_ID",
      code_commit = "git rev-parse HEAD at export time"
    )
  )
}

# schedule: nflverse schedule rows for the season (game_id, week, home_team, away_team, espn).
build_team_crosswalk <- function(schedule, now = Sys.time(), xw = NFL_ESPN_TEAM_CROSSWALK) {
  problems <- nfl_validate_team_crosswalk(xw, names(NFL_TEAMS), schedule)
  if (length(problems)) stop("team crosswalk check failed: ", paste(problems, collapse = "; "))
  id_of <- setNames(xw$espn_team_id, xw$nflverse_abbr)
  ab_of <- setNames(xw$espn_abbr, xw$nflverse_abbr)
  schedule <- schedule[order(schedule$week, schedule$game_id), , drop = FALSE]
  teams <- lapply(seq_len(nrow(xw)), function(i) list(
    nflverse_abbr = xw$nflverse_abbr[i], espn_abbr = xw$espn_abbr[i],
    espn_team_id = xw$espn_team_id[i], team_name = unname(NFL_TEAMS[[xw$nflverse_abbr[i]]])))
  games <- lapply(seq_len(nrow(schedule)), function(i) {
    g <- schedule[i, ]
    list(game_id = g$game_id, espn_event_id = as.character(g$espn), week = as.integer(g$week),
         home_team = g$home_team, away_team = g$away_team,
         home_espn_abbr = unname(ab_of[[g$home_team]]), away_espn_abbr = unname(ab_of[[g$away_team]]),
         home_espn_team_id = unname(id_of[[g$home_team]]), away_espn_team_id = unname(id_of[[g$away_team]]))
  })
  list(
    generated_at   = .lp_iso_now(now),
    schema_version = TEAM_CROSSWALK_SCHEMA_VERSION,
    sport          = "nfl",
    season         = as.integer(CURRENT_SEASON),
    team_count     = nrow(xw),
    source = list(
      teams = "config.R NFL_ESPN_TEAM_CROSSWALK (ESPN ids verified against site.api.espn.com/apis/site/v2/sports/football/nfl/teams)",
      schedule = "nflreadr::load_schedules() via cache/schedules_cache.rds (CACHE_SCHEDULES), column espn = ESPN event id"
    ),
    teams = teams,
    schedule_check = list(season = as.integer(CURRENT_SEASON), games_checked = nrow(schedule),
                          unmapped_games = list(), passed = TRUE),
    games = games
  )
}

.lp_write_json <- function(x, path) {
  txt <- jsonlite::toJSON(x, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA)
  writeLines(txt, path, useBytes = TRUE)
  cat(sprintf("  OK Exported: %s (%.1f KB)\n", path, file.size(path) / 1024))
  invisible(path)
}

.lp_load_schedule <- function(path = CACHE_SCHEDULES, season = CURRENT_SEASON) {
  if (!file.exists(path)) stop("schedules cache not found: ", path)
  s <- readRDS(path)
  s <- as.data.frame(s[s$season == season, c("game_id", "week", "home_team", "away_team", "espn"), drop = FALSE],
                     stringsAsFactors = FALSE)
  s
}

run_export_live_params <- function(out_params = WEB_JSON_LIVE_PARAMS, out_crosswalk = WEB_JSON_TEAM_CROSSWALK,
                                   schedule = .lp_load_schedule(), now = Sys.time()) {
  xw <- build_team_crosswalk(schedule, now = now)   # validates first; stop()s on any gap
  .lp_write_json(build_live_params(now = now), out_params)
  .lp_write_json(xw, out_crosswalk)
  invisible(c(out_params, out_crosswalk))
}
