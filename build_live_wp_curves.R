# ==============================================================================
# build_live_wp_curves.R - one win-probability curve per final WNBA game
# (front-office#401, epic #333; WNBA season WPA, #402, builds on these files)
#
# Writes, for every final game of a season, web/public/data/flow/<espn_game_id>.json
# in the game-flow archive shape NBA uses (NBA_analytics#371, NBA web/lib/flow/
# archiveSchema.ts): the same header and play fields, `sport: "wnba"`, and the
# sport detail in a per-play `wnba` block shaped like NBA's `nba` block. Each play
# carries homeWp, the home team's win probability after the play, from the shared
# live formula with WNBA settings (R/live_wp.R, R/live_possession.R), and
# `wpInputs` records the pre-game margin and sigma used.
#
# Also writes web/public/data/live_params.json, the settings the WNBA live cards
# read (margin sigma, home edge, possession term), from config.R.
#
# Inputs:
#   - play-by-play: wehoop::load_wnba_pbp(season) (ESPN), or $WNBA_PBP_SEASON_RDS
#     (an .rds of the same rows) when set;
#   - pre-game: web/public/data/matchups_slates.json, the site's projection for
#     each game (projected_margin, home_win_prob; the logged model where there
#     is one, else the team rating difference plus the home edge), through the
#     shared pregameMargin() rule (R/live_wp.R live_pregame_margin()).
# A game with no usable pre-game projection gets null wpInputs and a null homeWp
# on every play: no figure, never a default.
#
# Stored values do not move when the model is refit: a game whose file exists is
# left alone unless rebuild = TRUE (as NBA's archive job writes each game once).
#
# Id guard (WNBA_analytics#421, R/flow_athlete_check.R): before a game is written,
# every athleteIds entry must be on that game's own player box score
# (CACHE_PLAYER_BOX, or $WNBA_PLAYER_BOX_RDS when set) and every id must carry one
# name across the archives. A game that fails is not written and is listed in
# the run's output; the run then stops with an error after the loop. Under
# --rebuild a refused game keeps its previous file (never deleted), and the error
# says how many. Plays whose
# stored name is absent from the description are only reported.
#
# Converted archives (WNBA_analytics#431): a file with a textVersion holds site-written play
# text (WNBA_analytics#417). This script writes the provider's text, so --rebuild keeps such a
# file and says how many; --force-text overwrites them anyway (the text must then be converted
# again with web/scripts/describe-flow.mjs).
#
# Usage: Rscript build_live_wp_curves.R [season] [--rebuild] [--force-text]   (default: the
# season in matchups_slates.json). Not wired into run_full_pipeline.R yet.
# ==============================================================================

if (sys.nframe() == 0L) local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (length(f)) setwd(normalizePath(dirname(f[1]), winslash = "/", mustWork = FALSE))
})
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source("R/live_wp.R")
source("R/live_possession.R")
source("R/flow_athlete_check.R")

FLOW_SCHEMA_VERSION <- 1L

.flow_clock_sec <- function(x) {
  x <- as.character(x)
  ifelse(grepl(":", x),
         suppressWarnings(as.numeric(sub(":.*", "", x)) * 60 + as.numeric(sub(".*:", "", x))),
         suppressWarnings(as.numeric(x)))
}

# NULL-only fallback (base R's %||% semantics, named so it is not mistaken for
# logging_utils.R's hardened one).
.flow_or <- function(a, b) if (is.null(a)) b else a
`%or%` <- .flow_or

.flow_iso <- function(x) {
  if (is.null(x) || is.na(x) || !nzchar(x)) return(NULL)
  t <- as.POSIXct(sub("Z$", "", as.character(x)), format = "%Y-%m-%dT%H:%M:%OS", tz = "UTC")
  if (is.na(t)) NULL else format(t, "%Y-%m-%dT%H:%M:%OS3Z", tz = "UTC")
}

#' The live settings the curves and the WNBA live cards use.
live_params_payload <- function(season) {
  list(
    schema_version = "1.0",
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    sport = "wnba",
    season_label = as.character(season),
    win_probability = list(
      margin_sigma = WNBA_MARGIN_SIGMA,
      home_court_points = WNBA_HCA,
      points_per_possession = WNBA_LIVE_POINTS_PER_POSSESSION,
      offensive_rebound_rate = WNBA_LIVE_OFFENSIVE_REBOUND_RATE,
      regulation_minutes = LIVE_REGULATION_SEC / 60,
      quarter_minutes = LIVE_REGULATION_PERIOD_SEC / 60,
      overtime_minutes = LIVE_OT_PERIOD_SEC / 60,
      formula = paste(
        "P(home win) = pnorm((expected home margin) / margin_sigma) before tip-off; home_court_points is in the",
        "home side's expected margin. In game: pnorm((lead + a + m * f) / (margin_sigma * sqrt(f))), f = share of",
        "the 40-minute regulation left (overtime: the 5-minute period's clock over 40 minutes), m = pre-game margin,",
        "a = +points_per_possession/2 with the home ball, -points_per_possession/2 with the away ball, and after a",
        "miss (2 * offensive_rebound_rate - 1) * points_per_possession/2 for the shooting side.",
        "Validation: live_wp_validation.json."
      )
    )
  )
}

#' Pre-game inputs by game id from matchups_slates.json (games with a projection).
read_pregame <- function(path = WEB_JSON_MATCHUPS_SLATES) {
  if (!file.exists(path)) return(list(season = NA_integer_, games = list()))
  ms <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  out <- list()
  for (g in ms$matchups) {
    if (isFALSE(g$has_prediction)) next
    out[[as.character(g$game_id)]] <- list(
      predicted_margin = if (is.null(g$projected_margin)) NA_real_ else as.numeric(g$projected_margin),
      predicted_home_win_prob = if (is.null(g$home_win_prob)) NA_real_ else as.numeric(g$home_win_prob),
      home_team = g$home_team, away_team = g$away_team, basis = g$projection_basis %or% NA_character_
    )
  }
  list(season = as.integer(ms$season), games = out)
}

#' One game's archive (a list ready for toJSON), or NULL if the feed is not a
#' finished league game. `rows` is the game's play-by-play in feed order.
build_game_curve <- function(rows, pre, sigma = WNBA_MARGIN_SIGMA,
                             ppp = WNBA_LIVE_POINTS_PER_POSSESSION, oreb = WNBA_LIVE_OFFENSIVE_REBOUND_RATE,
                             generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%OS3Z", tz = "UTC")) {
  n <- nrow(rows)
  if (n == 0L || !identical(as.character(rows$type_text[n]), "End Game")) return(NULL)
  hs <- as.numeric(rows$home_score); as_ <- as.numeric(rows$away_score)
  if (anyNA(hs) || anyNA(as_) || hs[n] == as_[n]) return(NULL)
  # League games only: the feed also carries the All-Star game (e.g. COOP v SPO), which is
  # not on the site's slate and has no pre-game rating.
  if (!all(c(rows$home_team_abbrev[1], rows$away_team_abbrev[1]) %in% names(WNBA_TEAMS))) return(NULL)

  home_id <- as.character(rows$home_team_id[1]); away_id <- as.character(rows$away_team_id[1])
  team_id <- as.character(rows$team_id)
  side <- ifelse(!is.na(team_id) & team_id == home_id, "home", ifelse(!is.na(team_id) & team_id == away_id, "away", NA_character_))
  shooting <- rows$shooting_play %in% TRUE
  scoring <- rows$scoring_play %in% TRUE
  type <- as.character(rows$type_text)
  period <- as.integer(rows$period_number)
  clock <- pmax(0, .flow_clock_sec(rows$clock_display_value))
  if (anyNA(period) || anyNA(clock) || any(period < 1L)) return(NULL)
  state <- possession_states(type, side, shooting, scoring)

  # Margin and sigma, or nulls.
  pm <- if (is.null(pre)) NULL else live_pregame_margin(pre$predicted_margin, pre$predicted_home_win_prob, sigma)
  margin <- if (is.null(pm)) NA_real_ else pm$margin
  wp <- if (is.na(margin)) rep(NA_real_, n) else
    live_home_wp_in(hs - as_, period, clock, margin, sigma, possession_points(state, ppp, oreb))

  # Each athlete's side, from the plays they are first-named on (team_id is theirs there).
  ids <- lapply(1:3, function(k) as.character(rows[[paste0("athlete_id_", k)]]))
  nms <- lapply(1:3, function(k) as.character(rows[[paste0("athlete_name_", k)]] %or% rep(NA_character_, n)))
  own <- !is.na(ids[[1]]) & !is.na(side)
  side_of <- tapply(side[own], ids[[1]][own], function(s) names(sort(table(s), decreasing = TRUE))[1])

  plays <- vector("list", n)
  for (i in seq_len(n)) {
    a_ids <- character(0); a_names <- character(0); a_sides <- list()
    for (k in 1:3) {
      id <- ids[[k]][i]
      if (is.na(id) || !nzchar(id)) next
      a_ids <- c(a_ids, id)
      a_names <- c(a_names, if (is.na(nms[[k]][i])) "" else nms[[k]][i])
      s <- side_of[id]
      a_sides[[length(a_sides) + 1L]] <- if (is.na(s)) NULL else unname(s)
    }
    pts <- if (scoring[i]) as.integer(rows$score_value[i] %or% 0L) else 0L
    pa <- suppressWarnings(as.integer(rows$points_attempted[i]))
    plays[[i]] <- list(
      order = i - 1L, period = period[i], clockSec = clock[i],
      wallclock = .flow_iso(rows$wallclock[i]),
      homeScore = as.integer(hs[i]), awayScore = as.integer(as_[i]),
      side = if (is.na(side[i])) NULL else side[i],
      type = type[i], text = as.character(rows$text[i] %or% ""), scoring = scoring[i],
      athleteIds = I(a_ids),
      homeWp = if (is.na(wp[i])) NULL else wp[i],
      wnba = list(points = if (is.na(pts)) 0L else pts, shooting = shooting[i],
                  pointsAttempted = if (is.na(pa)) NULL else pa,
                  athleteNames = I(a_names), athleteSides = a_sides)
    )
  }

  team <- function(id, abbr, name, mascot, score, code) list(
    id = id, abbr = code %or% abbr, name = trimws(paste(name, mascot)), score = as.integer(score))
  list(
    schemaVersion = FLOW_SCHEMA_VERSION, sport = "wnba",
    gameId = as.character(rows$game_id[1]), season = as.integer(rows$season[1]),
    date = as.character(as.Date(rows$game_date[1])), generatedAt = generated_at, status = "final",
    home = team(home_id, rows$home_team_abbrev[1], rows$home_team_name[1], rows$home_team_mascot[1], hs[n], pre$home_team),
    away = team(away_id, rows$away_team_abbrev[1], rows$away_team_name[1], rows$away_team_mascot[1], as_[n], pre$away_team),
    periods = max(period),
    wpInputs = list(margin = if (is.na(margin)) NULL else margin, sigma = if (is.na(margin)) NULL else sigma),
    plays = plays
  )
}

#' JSON text for one archive. NULLs become null, and athleteSides keep their nulls.
curve_json <- function(arch) {
  jsonlite::toJSON(arch, auto_unbox = TRUE, null = "null", na = "null", digits = NA)
}

load_season_pbp <- function(season) {
  rds <- Sys.getenv("WNBA_PBP_SEASON_RDS", "")
  p <- if (nzchar(rds)) readRDS(rds) else wehoop::load_wnba_pbp(season)
  p <- as.data.frame(p)
  p[p$season == season, , drop = FALSE]
}

load_season_box <- function(season) {
  rds <- Sys.getenv("WNBA_PLAYER_BOX_RDS", "")
  path <- if (nzchar(rds)) rds else CACHE_PLAYER_BOX
  if (!file.exists(path)) return(NULL)   # every game then fails closed (no_box_score)
  b <- as.data.frame(readRDS(path))
  b[as.integer(b$season) == as.integer(season), , drop = FALSE]
}

#' TRUE when the archive at `path` carries a textVersion (its play text is site-written).
#' textVersion sits right after generatedAt, so the first 600 bytes are enough.
flow_has_text_version <- function(path) {
  if (!file.exists(path)) return(FALSE)
  con <- file(path, "rb"); on.exit(close(con))
  head <- rawToChar(readBin(con, "raw", 600L))
  grepl("\"textVersion\":[0-9]", head)
}

run_live_wp_curves <- function(season = NULL, rebuild = FALSE, force_text = FALSE) {
  pre <- read_pregame()
  if (is.null(season)) season <- pre$season
  if (is.na(season)) stop("build_live_wp_curves: no season (matchups_slates.json missing)")
  dir.create(WEB_FLOW_DIR, recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(live_params_payload(season), WEB_JSON_LIVE_PARAMS, auto_unbox = TRUE, pretty = TRUE, digits = NA)

  p <- load_season_pbp(season)
  box_ids <- flow_box_ids_by_game(load_season_box(season))
  refused <- list(); unexplained <- 0L
  by_game <- split(seq_len(nrow(p)), as.character(p$game_id))
  # Games being rebuilt are left out of the name scan, so their old files do not
  # count against their new names.
  on_disk <- flow_names_on_disk(WEB_FLOW_DIR, exclude = if (rebuild) names(by_game) else character(0))
  written <- 0L; kept <- 0L; kept_converted <- character(0); skipped <- character(0); no_inputs <- character(0)
  for (gid in names(by_game)) {
    path <- file.path(WEB_FLOW_DIR, paste0(gid, ".json"))
    if (file.exists(path) && !rebuild) { kept <- kept + 1L; next }
    if (rebuild && !force_text && flow_has_text_version(path)) { kept_converted <- c(kept_converted, gid); next }
    arch <- build_game_curve(p[by_game[[gid]], , drop = FALSE], pre$games[[gid]])
    if (is.null(arch)) { skipped <- c(skipped, gid); next }
    chk <- flow_check_game(arch, box_ids[[gid]], on_disk)
    if (!chk$ok) { refused[[gid]] <- chk$failures; next }
    unexplained <- unexplained + sum(chk$absent$status == "unexplained")
    if (is.null(arch$wpInputs$margin)) no_inputs <- c(no_inputs, gid)
    writeLines(curve_json(arch), path, useBytes = TRUE)
    written <- written + 1L
  }
  missing_pbp <- setdiff(names(pre$games), names(by_game))
  cat(sprintf(">>> [DONE] live WP curves %s: %d written, %d kept, %d not final or not a league game, %d without pre-game inputs (homeWp null), %d slate games without play-by-play\n",
              season, written, kept, length(skipped), length(no_inputs), length(missing_pbp)))
  if (length(kept_converted)) cat(sprintf(">>> [KEPT] %d archive(s) with site-written play text were not rebuilt (WNBA_analytics#431); --force-text overwrites them with the provider's text\n", length(kept_converted)))
  if (length(missing_pbp)) cat(">>> no play-by-play yet:", paste(missing_pbp, collapse = ", "), "\n")
  if (unexplained) cat(sprintf(">>> [REPORT] %d athlete names absent from their play description (not on the known lists); run tools/check_flow_athletes.R\n", unexplained))
  if (length(refused)) {
    for (gid in names(refused)) { f <- refused[[gid]]
      cat(sprintf(">>> [REFUSED] %s: %s\n", gid, paste(unique(paste0(f$check, ifelse(is.na(f$athlete_id), "", paste0(" ", f$athlete_id)))), collapse = "; "))) }
    kept_old <- sum(file.exists(file.path(WEB_FLOW_DIR, paste0(names(refused), ".json"))))
    stop(paste0(sprintf("build_live_wp_curves: %d game(s) not written, failed the athlete id check (WNBA_analytics#421)", length(refused)),
                if (kept_old) sprintf("; %d of them keep their previous file, so the folder mixes old and new archives until they pass", kept_old) else ""))
  }
  invisible(list(written = written, kept = kept, kept_converted = kept_converted, skipped = skipped, no_inputs = no_inputs, missing_pbp = missing_pbp))
}

if (sys.nframe() == 0L) {
  args <- commandArgs(trailingOnly = TRUE)
  yr <- suppressWarnings(as.integer(args[!startsWith(args, "--")][1]))
  run_live_wp_curves(season = if (is.na(yr)) NULL else yr, rebuild = "--rebuild" %in% args, force_text = "--force-text" %in% args)
}
