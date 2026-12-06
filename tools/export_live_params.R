# ==============================================================================
# tools/export_live_params.R - live parameters + ESPN team crosswalk (NBA_analytics#350)
#
# Writes two inputs for the in-game companion (front-office#247), which runs in
# the browser and must not hand-type any model constant:
#   web/public/data/live_params.json    model constants for live win probability
#   web/public/data/team_crosswalk.json ESPN team id / abbreviation <-> pipeline team
#
# Every number in live_params.json is read from a named R object at export time:
# config.R (MARGIN_SIGMA, HCA_POINTS, LIVE_POINTS_PER_POSSESSION,
# LIVE_OFFENSIVE_REBOUND_RATE, MODEL_VERSION) and R/elo.R (ELO_*, the one
# shared Elo definition). No value is typed in this file; `source_objects` in the
# payload names the object behind each field. The crosswalk is config.R's
# NBA_TEAM_CROSSWALK, validated (30 teams, no gap, no duplicate) before writing.
#
# Usage:
#   Rscript tools/export_live_params.R          # writes both files
#   source("tools/export_live_params.R")        # defines functions only
# run_full_pipeline.R runs it as a stage (call_fn = "run_export_live_params").
# NBA_SKIP_STAGE_AUTORUN=1 also suppresses the write when run as a script.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

LIVE_PARAMS_SCHEMA_VERSION    <- "1.0"
TEAM_CROSSWALK_SCHEMA_VERSION <- "1.0"
TEAM_CROSSWALK_COLUMNS <- c("team", "espn_id", "espn_abbr", "short_display_name")

.lp_utc_now <- function(now = Sys.time()) format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

# Load config.R and R/elo.R into one environment (so this file never relies on
# whatever happens to be in the caller's global environment).
lp_load_sources <- function(root = ".") {
  env <- new.env(parent = globalenv())
  sys.source(file.path(root, "config.R"), envir = env)
  sys.source(file.path(root, "R", "elo.R"), envir = env)
  if (file.exists(file.path(root, "R", "live_wp.R"))) {
    sys.source(file.path(root, "R", "live_wp.R"), envir = env)
  }
  env
}

# Fetch a named object; stop() if missing, so a renamed constant fails loudly
# instead of exporting a stale or typed value.
.lp_get <- function(env, name) {
  if (!exists(name, envir = env, inherits = FALSE)) {
    stop(sprintf("export_live_params: %s is not defined in config.R / R/elo.R", name), call. = FALSE)
  }
  get(name, envir = env, inherits = FALSE)
}

# field path -> source object. Order is payload order.
LIVE_PARAMS_SOURCES <- list(
  model_version                    = "config.R MODEL_VERSION",
  "win_probability.margin_sigma"   = "config.R MARGIN_SIGMA",
  "win_probability.home_court_points" = "config.R HCA_POINTS",
  "win_probability.points_per_possession" = "config.R LIVE_POINTS_PER_POSSESSION",
  "win_probability.offensive_rebound_rate" = "config.R LIVE_OFFENSIVE_REBOUND_RATE",
  "win_probability.injury_attenuation" = "config.R LIVE_INJURY_ATTENUATION",
  "accountability_start_date"      = "config.R LIVE_ACCOUNTABILITY_START_DATE",
  "elo.k"                          = "R/elo.R ELO_K",
  "elo.home_advantage"             = "R/elo.R ELO_HOME_ADV",
  "elo.mean"                       = "R/elo.R ELO_MEAN",
  "elo.season_carry"               = "R/elo.R ELO_CARRY",
  "elo.logistic_scale"             = "R/elo.R ELO_LOGISTIC_SCALE",
  "elo.points_per_margin_point"    = "R/elo.R ELO_POINTS_PER_MARGIN_POINT",
  "elo.mov_multiplier.offset"      = "R/elo.R ELO_MOV_OFFSET",
  "elo.mov_multiplier.exponent"    = "R/elo.R ELO_MOV_EXPONENT",
  "elo.mov_multiplier.base"        = "R/elo.R ELO_MOV_BASE",
  "elo.mov_multiplier.elo_diff_coef" = "R/elo.R ELO_MOV_ELO_DIFF_COEF"
)

.lp_build_player_values <- function(env, root = ".") {
  att <- .lp_get(env, "LIVE_INJURY_ATTENUATION")
  rapm_path <- file.path(root, "cache", "rapm_ratings.rds")
  pb_path   <- file.path(root, "cache", "nba_player_box_2027.rds")
  if (!exists("build_live_player_values", envir = env, inherits = FALSE) ||
      !file.exists(rapm_path) || !file.exists(pb_path)) {
    return(list(
      replacement_rapm = 0,
      attenuation      = att,
      n_players        = 0L,
      source           = "cache/rapm_ratings.rds + cache/nba_player_box_2027.rds (absent in this clone)",
      by_athlete_id    = stats::setNames(list(), character(0))
    ))
  }
  rapm_df <- as.data.frame(readRDS(rapm_path))
  pb_df   <- as.data.frame(readRDS(pb_path))
  pv <- env$build_live_player_values(rapm_df, pb_df, attenuation = att)
  pv$source <- "cache/rapm_ratings.rds + cache/nba_player_box_2027.rds (R/live_wp.R build_live_player_values)"
  pv
}

build_live_params <- function(env, now = Sys.time(), root = ".") {
  g <- function(field) .lp_get(env, sub("^.* ", "", LIVE_PARAMS_SOURCES[[field]]))
  list(
    schema_version = LIVE_PARAMS_SCHEMA_VERSION,
    generated_at   = .lp_utc_now(now),
    sport          = "nba",
    season_label   = .lp_get(env, "season_label")(),
    model_version  = g("model_version"),
    accountability_start_date = g("accountability_start_date"),
    win_probability = list(
      margin_sigma      = g("win_probability.margin_sigma"),
      home_court_points = g("win_probability.home_court_points"),
      points_per_possession  = g("win_probability.points_per_possession"),
      offensive_rebound_rate = g("win_probability.offensive_rebound_rate"),
      injury_attenuation     = g("win_probability.injury_attenuation"),
      formula = paste(
        "P(home win) = pnorm((expected home margin) / margin_sigma); home_court_points is added to the home side's expected margin.",
        "In game: pnorm((lead + a + (m + injury_adj) * f) / (margin_sigma * sqrt(f))), f = share of regulation left, m = pre-game margin,",
        "injury_adj = net home margin shift from late scratches & official ruled-out players (player_values),",
        "a = +points_per_possession/2 with the home ball, -points_per_possession/2 with the away ball, and after a miss",
        "(2 * offensive_rebound_rate - 1) * points_per_possession/2 for the shooter's side (docs/live_possession_backtest.md, docs/live_wp_calibration.md)."
      )
    ),
    player_values = .lp_build_player_values(env, root = root),
    elo = list(
      k                       = g("elo.k"),
      home_advantage          = g("elo.home_advantage"),
      mean                    = g("elo.mean"),
      season_carry            = g("elo.season_carry"),
      logistic_scale          = g("elo.logistic_scale"),
      points_per_margin_point = g("elo.points_per_margin_point"),
      mov_multiplier = list(
        offset        = g("elo.mov_multiplier.offset"),
        exponent      = g("elo.mov_multiplier.exponent"),
        base          = g("elo.mov_multiplier.base"),
        elo_diff_coef = g("elo.mov_multiplier.elo_diff_coef"),
        formula = "M = (|margin| + offset)^exponent / (base + elo_diff_coef * winner_elo_diff)"
      )
    ),
    source_objects = LIVE_PARAMS_SOURCES
  )
}

# Stops on anything but exactly the 30 pipeline teams, each once, with a unique
# non-empty ESPN id, ESPN abbreviation and nickname. `all_teams` is the site's
# 30-team list (config.R ROTATION_ALL_TEAMS).
validate_team_crosswalk <- function(cw, all_teams) {
  cw <- as.data.frame(cw, stringsAsFactors = FALSE)
  miss_cols <- setdiff(TEAM_CROSSWALK_COLUMNS, names(cw))
  if (length(miss_cols)) stop(sprintf("team crosswalk: missing column(s) %s", paste(miss_cols, collapse = ", ")), call. = FALSE)
  for (col in TEAM_CROSSWALK_COLUMNS) {
    v <- as.character(cw[[col]])
    if (any(is.na(v) | !nzchar(trimws(v)))) stop(sprintf("team crosswalk: empty %s", col), call. = FALSE)
    dup <- unique(v[duplicated(v)])
    if (length(dup)) stop(sprintf("team crosswalk: duplicate %s: %s", col, paste(dup, collapse = ", ")), call. = FALSE)
  }
  missing <- setdiff(all_teams, cw$team)
  if (length(missing)) stop(sprintf("team crosswalk: missing team(s) %s", paste(missing, collapse = ", ")), call. = FALSE)
  extra <- setdiff(cw$team, all_teams)
  if (length(extra)) stop(sprintf("team crosswalk: unknown team(s) %s", paste(extra, collapse = ", ")), call. = FALSE)
  if (nrow(cw) != length(all_teams)) stop(sprintf("team crosswalk: %d rows, expected %d", nrow(cw), length(all_teams)), call. = FALSE)
  if (any(!grepl("^[0-9]+$", cw$espn_id))) stop("team crosswalk: espn_id must be a numeric string", call. = FALSE)
  invisible(TRUE)
}

build_team_crosswalk <- function(env, now = Sys.time()) {
  cw <- .lp_get(env, "NBA_TEAM_CROSSWALK")
  validate_team_crosswalk(cw, .lp_get(env, "ROTATION_ALL_TEAMS"))
  cw <- cw[order(cw$team), TEAM_CROSSWALK_COLUMNS, drop = FALSE]
  list(
    schema_version = TEAM_CROSSWALK_SCHEMA_VERSION,
    generated_at   = .lp_utc_now(now),
    sport          = "nba",
    source = "config.R NBA_TEAM_CROSSWALK; ESPN ids/abbreviations from site.api.espn.com .../basketball/nba/teams",
    team_count = nrow(cw),
    teams = lapply(seq_len(nrow(cw)), function(i) as.list(cw[i, , drop = FALSE]))
  )
}

.lp_json_text <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, pretty = TRUE,
                                                           null = "null", na = "null", digits = NA))

run_export_live_params <- function(root = ".", now = Sys.time()) {
  env <- lp_load_sources(root)
  lp <- build_live_params(env, now, root = root)
  cw <- build_team_crosswalk(env, now)
  lp_path <- .lp_get(env, "WEB_JSON_LIVE_PARAMS")
  cw_path <- .lp_get(env, "WEB_JSON_TEAM_CROSSWALK")
  writeLines(.lp_json_text(lp), lp_path, useBytes = TRUE)
  writeLines(.lp_json_text(cw), cw_path, useBytes = TRUE)
  message(sprintf(">>> export_live_params: wrote %s and %s (%d teams)", lp_path, cw_path, cw$team_count))
  invisible(list(live_params = lp_path, team_crosswalk = cw_path))
}

local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (!any(grepl("export_live_params\\.R$", f))) return(invisible(NULL))
  if (nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN", ""))) return(invisible(NULL))
  setwd(normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE))
  run_export_live_params()
})
