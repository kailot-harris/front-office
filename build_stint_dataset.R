# ==============================================================================
# build_stint_dataset.R
# Extracts stint-level lineup data from ESPN play-by-play.
#
# A "stint" is a span of play during which both five-man lineups are unchanged.
# Stints are cut at every substitution and at every period boundary.
#
# Output: cache/stint_lineups.rds, one row per (stint x player on floor):
#   stint_id     integer index of stint_key (a factor index: NOT stable across runs)
#   player_id, player_name, team, is_home
#   possessions  estimated possessions in the stint (both teams, halved); 0 for a
#                stint that has floor time but no possession-ending events
#   net_points   the HOME team's margin over the stint (home points minus away
#                points). By design every row of a stint, home or away player,
#                carries this same home-side value; consumers flip it for away
#                rows (docs/rotations_contract.md, "The team_margin flip").
#   game_id, game_date, season, period
#   stint_key    stable id "<game_id>-<period>-<n>", n counting stints within the
#                period from 1 (contract stint id)
#   start_clock, end_clock  elapsed game seconds since the opening tip: 720 per
#                regulation period, 300 per overtime (2880 = end of regulation)
#   minutes      (end_clock - start_clock) / 60
#   game_periods periods played in the game (4 + overtimes); the game lasts
#                48 + 5 * (game_periods - 4) minutes
#   first_play, last_play  the stint's span of game_play_number: the play-by-play
#                rows whose events belong to it (build_rotation_events.R, #299);
#                NA for a stint with floor time but no rows
#   attr "unresolved"  data.frame(game_id, period, reason) of periods dropped
#                because their lineups could not be pinned to five a side
#
# Each period's stints are back to back from the period's start to its end, so a
# team's stint minutes add up to the game length; games where a period or stint
# could not be pinned to two clean fives fall short and are listed by
# tools/check_stint_minutes.R (#296).
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(hoopR)
})

if (file.exists("config.R")) source("config.R")
.cache_dir <- if (exists("CACHE_DIR")) CACHE_DIR else "cache"
if (!dir.exists(.cache_dir)) dir.create(.cache_dir, recursive = TRUE)

message(">>> [STINTS] Building stint-level lineup dataset from play-by-play...")

# Seasons to pool. RAPM needs volume, so the current season is backfilled with the
# prior one exactly as shot_quality_engine.R does for its rolling window.
.current_season <- if (exists("CURRENT_SEASON")) CURRENT_SEASON else 2027
STINT_SEASONS <- as.integer(Sys.getenv("STINT_SEASONS", paste(c(.current_season, .current_season - 1), collapse = ",")) |>
                              strsplit(",") |> unlist())

# ------------------------------------------------------------------------------
# Play-by-play ingestion (cached per season)
# ------------------------------------------------------------------------------
# The current season is refreshed when its cache is behind, and the seasons are
# bound after their column types are made to agree (pbp_cache_utils.R, #143).
source("pbp_cache_utils.R")
source("pbp_espn_fallback.R")   # per-game ESPN top-up when the release stalls
source("stint_clock_utils.R")

load_pbp <- function(seasons) {
  frames <- lapply(seasons, function(sn)
    load_pbp_season_cached(sn, .cache_dir, .current_season, hoopR::load_nba_pbp, tag = "STINTS",
                           fallback = espn_fallback_config("pbp")))
  keep <- !vapply(frames, is.null, TRUE)
  if (!any(keep)) return(NULL)
  pbp_bind_seasons(frames[keep], labels = paste0("season_", seasons[keep]), tag = "STINTS")
}

# ------------------------------------------------------------------------------
# Authoritative player -> team mapping
# ------------------------------------------------------------------------------
# Event `team_id` is NOT reliably the acting player's team: on fouls, goaltending
# and kicked-ball violations it can name the opponent, which silently assigns
# players to the wrong side of the ridge design. The player box score states each
# athlete's team per game directly, so side assignment comes from there instead.
load_player_teams <- function(seasons, pbp = NULL) {
  frames <- list()
  for (sn in seasons) {
    got <- load_player_box_season_cached(
      sn, .cache_dir, .current_season, hoopR::load_nba_player_box, tag = "STINTS",
      fallback = espn_fallback_config("player_box"),
      reference_date = if (sn == .current_season) box_reference_date(pbp, if (exists("CACHE_TEAM_BOX")) CACHE_TEAM_BOX else NULL) else NULL)
    if (!is.null(got) && nrow(got) > 0) frames[[length(frames) + 1]] <- as.data.frame(got)
  }
  if (length(frames) == 0) return(NULL)

  bind_rows(frames) %>%
    filter(!is.na(athlete_id), !is.na(team_abbreviation)) %>%
    transmute(
      game_id = as.character(game_id),
      player_id = as.character(athlete_id),
      team = fix_abbr(team_abbreviation),
      is_home = tolower(as.character(home_away)) == "home",
      starter = as.logical(starter)
    ) %>%
    distinct(game_id, player_id, .keep_all = TRUE)
}

# Possession estimation, the game clock and per-game stint extraction live in
# stint_clock_utils.R (sourced above) so the minutes test can run them on a fixture.

# ------------------------------------------------------------------------------
# Driver
# ------------------------------------------------------------------------------
build_stint_dataset <- function() {
  pbp <- load_pbp(STINT_SEASONS)
  if (is.null(pbp)) stop("No play-by-play available; cannot build stint_lineups.rds.")

  rosters <- load_player_teams(STINT_SEASONS, pbp)
  if (is.null(rosters)) stop("No player box data available; cannot assign players to teams.")
  roster_by_game <- split(rosters, rosters$game_id)

  pbp <- pbp[!is.na(pbp$game_play_number) & !is.na(pbp$period_number), ]
  pbp$game_id <- as.character(pbp$game_id)
  game_ids <- unique(pbp$game_id)
  message(sprintf(">>> [STINTS] Parsing %s games across seasons %s...",
                  format(length(game_ids), big.mark = ","),
                  paste(STINT_SEASONS, collapse = ", ")))

  split_games <- split(pbp, pbp$game_id)
  results <- vector("list", length(split_games))
  unresolved <- list()
  done <- 0L
  for (k in seq_along(split_games)) {
    gid <- names(split_games)[k]
    results[[k]] <- tryCatch(extract_game_stints(split_games[[k]], roster_by_game[[gid]]),
                             error = function(e) NULL)
    if (!is.null(attr(results[[k]], "unresolved"))) unresolved[[length(unresolved) + 1]] <- attr(results[[k]], "unresolved")
    done <- done + 1L
    if (done %% 250 == 0) message(sprintf("    ... %d / %d games", done, length(split_games)))
  }

  parsed <- bind_rows(results)
  if (nrow(parsed) == 0) stop("Play-by-play parsed but produced no usable stints.")

  # Globally unique stint ids across games
  parsed <- parsed %>%
    mutate(stint_key = paste(game_id, period, local_stint, sep = "-")) %>%
    mutate(stint_id = as.integer(factor(stint_key))) %>%
    select(stint_id, player_id, player_name, team, is_home, possessions, net_points,
           game_id, game_date, season, period,
           stint_key, start_clock, end_clock, minutes, game_periods,
           first_play, last_play)

  n_stints <- length(unique(parsed$stint_id))
  n_games <- length(unique(parsed$game_id))
  coverage <- n_games / length(game_ids)

  # Independent check: the first stint of period 1 is the opening lineup, which the
  # box score reports directly. Agreement here is evidence the substitution replay
  # is tracking the floor correctly rather than drifting.
  opening <- parsed %>%
    filter(period == 1) %>%
    group_by(game_id) %>%
    filter(stint_id == min(stint_id)) %>%
    ungroup() %>%
    select(game_id, player_id)
  box_starters <- rosters %>% filter(starter) %>% select(game_id, player_id)
  agree <- opening %>%
    inner_join(box_starters %>% mutate(is_box_starter = TRUE),
               by = c("game_id", "player_id"))
  starter_rate <- if (nrow(opening) > 0) nrow(agree) / nrow(opening) else NA_real_
  message(sprintf(">>> [STINTS] Opening-lineup check: %.1f%% of inferred period-1 starters match the box score starter flag.",
                  starter_rate * 100))

  # Periods whose lineups could not be pinned to five a side (and so carry no
  # stints) travel with the file, so the minutes check can say why a game is short.
  attr(parsed, "unresolved") <- if (length(unresolved)) do.call(rbind, unresolved) else NULL
  if (length(unresolved)) {
    message(sprintf(">>> [STINTS] %d period(s) in %d game(s) dropped: lineups could not be pinned to five a side.",
                    nrow(attr(parsed, "unresolved")), length(unique(attr(parsed, "unresolved")$game_id))))
  }

  out_path <- file.path(.cache_dir, "stint_lineups.rds")
  saveRDS(parsed, out_path)

  message(sprintf(">>> [STINTS] Extracted %s stints over %d games (%.1f%% of games yielded usable lineups).",
                  format(n_stints, big.mark = ","), n_games, coverage * 100))
  message(sprintf(">>> [STINTS] %s player-stint rows, %d distinct players, median %.1f possessions/stint.",
                  format(nrow(parsed), big.mark = ","),
                  length(unique(parsed$player_id)),
                  median(parsed$possessions)))
  message(sprintf(">>> [STINTS] Saved to %s.", out_path))
  invisible(parsed)
}

if (!interactive()) {
  invisible(build_stint_dataset())
}
