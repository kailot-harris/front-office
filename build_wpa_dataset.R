# ==============================================================================
# build_wpa_dataset.R - NFL season Win Probability Added (front-office#400, WP-2)
#
# Writes, from the published game-flow archives (web/public/data/flow/) only:
#   web/public/data/player_wpa.json           season tally (WP-0 contract shape)
#   web/public/data/wpa_games/<game_id>.json  one file per final game
# Method: R/wpa.R. Contract: front-office docs/win-probability-added.md
# (front-office#342); checked by the deploy's gate 6 (scripts/wpa_check.mjs, vendored
# here in tools/fo-contract-checks/).
#
# Ids: game_id is the ESPN event id, the id of the flow file the curve comes from. Players
# are named in the feed by ESPN athlete id; they are published under the GSIS id the site's
# player pages use, through nflreadr::load_players() (CACHE_LEADERS_PLAYERS, refreshed by
# Stage 14.4b) with the ff crosswalk (player_id_crosswalk.R) as fallback. A player neither
# table knows keeps the ESPN id and position "-". The stage stops below
# WPA_MIN_ID_MATCH_RATE rather than publishing a mostly-unjoinable file.
#
# Pipeline wiring: Stage 14.4h of run_full_pipeline.R via run_build_wpa_dataset().
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))
if (!exists("WPA_SCHEMA_VERSION")) source("config.R")
source(file.path("R", "wpa.R"))
# Atomic writes (NFL_analytics#416): from config.R; loaded here when config.R was skipped.
if (!exists("write_lines_atomic", mode = "function")) {
  for (.aw in file.path(c(if (exists("PROJECT_DIR")) PROJECT_DIR, ".", ".."), "R", "atomic_write.R")) {
    if (file.exists(.aw)) { source(.aw, local = TRUE); break }
  }
  rm(.aw)
}

.wpa_json_text <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", na = "null",
                                                           digits = NA, pretty = FALSE))

#' Write x unless the file already holds the same content apart from its
#' generated_at stamp (a rerun with no new game leaves every file untouched).
wpa_write_json <- function(x, path) {
  if (file.exists(path) && !is.null(x$generated_at)) {
    old <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
    if (!is.null(old$generated_at)) {
      same <- x
      same$generated_at <- old$generated_at
      on_disk <- readLines(path, warn = FALSE, encoding = "UTF-8")
      if (length(on_disk) == 1L && identical(.wpa_json_text(same), on_disk)) return(invisible(FALSE))
    }
  }
  # Shared atomic write (R/atomic_write.R, NFL_analytics#416): checked rename, close
  # warnings are errors, and the file must parse as JSON before it replaces the old one.
  write_lines_atomic(.wpa_json_text(x), path, useBytes = TRUE)
  invisible(TRUE)
}

#' ESPN athlete id -> list(player_id = GSIS id, player_name, position). `players` is
#' nflreadr::load_players() (gsis_id, espn_id, display_name, position); `crosswalk` is
#' load_player_id_crosswalk() (espn_id, gsis_id, name, position) and fills only ids the
#' players table lacks. An ESPN id or GSIS id that maps to two players is dropped.
wpa_people_map <- function(espn_ids, players, crosswalk = NULL) {
  pick <- function(tbl, name_col) {
    if (!is.data.frame(tbl) || !all(c("gsis_id", "espn_id") %in% names(tbl))) return(NULL)
    t <- as.data.frame(tbl, stringsAsFactors = FALSE)
    t <- t[!is.na(t$gsis_id) & !is.na(t$espn_id) & nzchar(as.character(t$espn_id)), , drop = FALSE]
    nm <- if (name_col %in% names(t)) as.character(t[[name_col]]) else rep(NA_character_, nrow(t))
    pos <- if ("position" %in% names(t)) as.character(t$position) else rep(NA_character_, nrow(t))
    data.frame(espn_id = as.character(t$espn_id), gsis_id = as.character(t$gsis_id), name = nm, position = pos,
               stringsAsFactors = FALSE)
  }
  a <- pick(players, "display_name")
  b <- pick(crosswalk, "name")
  tab <- rbind(a, if (!is.null(b) && !is.null(a)) b[!b$espn_id %in% a$espn_id, , drop = FALSE] else b)
  out <- list()
  if (is.null(tab) || !nrow(tab)) return(out)
  dup_espn <- unique(tab$espn_id[duplicated(tab$espn_id)])
  tab <- tab[!tab$espn_id %in% dup_espn, , drop = FALSE]
  tab <- tab[tab$espn_id %in% espn_ids, , drop = FALSE]
  dup_gsis <- unique(tab$gsis_id[duplicated(tab$gsis_id)])
  tab <- tab[!tab$gsis_id %in% dup_gsis, , drop = FALSE]
  for (i in seq_len(nrow(tab))) {
    out[[tab$espn_id[i]]] <- list(
      player_id = tab$gsis_id[i],
      player_name = if (!is.na(tab$name[i]) && nzchar(tab$name[i])) tab$name[i] else NULL,
      position = if (!is.na(tab$position[i]) && nzchar(tab$position[i])) tab$position[i] else NULL)
  }
  out
}

#' The whole build from already-read games; returns the season payload and the
#' per-game payloads (pure: no file access). Used by the stage and the tests.
wpa_build <- function(games, people = list(), generated_at, season_games = NFL_SEASON_GAMES) {
  season <- max(vapply(games, `[[`, integer(1), "season"))
  games <- Filter(function(g) g$season == season, games)
  season_label <- as.character(season)

  # League game time per play (fraction of regulation) for moment importance.
  reg_sec <- LIVE_WP_REG_PERIODS * LIVE_WP_PERIOD_SEC
  game_sec <- vapply(games, function(g) {
    per <- max(vapply(g$plays, `[[`, integer(1), "period"))
    reg_sec + LIVE_WP_OT_PERIOD_SEC * max(0, per - LIVE_WP_REG_PERIODS)
  }, numeric(1))
  n_plays <- vapply(games, function(g) length(g$plays), integer(1))
  dtf <- (sum(game_sec) / sum(n_plays)) / reg_sec

  # Pass 1: expected |change| before every play; the reference is their league mean.
  expected <- lapply(games, function(g) {
    per <- vapply(g$plays, `[[`, integer(1), "period")
    clk <- vapply(g$plays, `[[`, numeric(1), "clock")
    f_after <- wpa_remaining_fraction(per, clk)
    wpa_expected_abs_change(c(g$start, g$wp[-length(g$wp)]), c(1, f_after[-length(f_after)]), dtf)
  })
  reference <- mean(unlist(expected))

  # Pass 2: attribution and per-game payloads.
  game_payloads <- list(); pg_rows <- list(); team_rows <- list(); class_counts <- list()
  for (k in seq_along(games)) {
    g <- games[[k]]
    imp <- expected[[k]] / reference
    att <- wpa_attribute_game(g, imp)
    class_counts[[k]] <- att$classes
    pl <- wpa_game_players(g, att, people)
    game_payloads[[g$game_id]] <- wpa_game_payload(g, pl, att, imp, reference, generated_at, season_label)
    if (nrow(pl)) {
      pl$game_id <- g$game_id; pl$game_date <- g$game_date
      pg_rows[[k]] <- pl
    }
    hc <- g$home_end - g$start
    team_rows[[k]] <- data.frame(team = c(g$home, g$away), game_id = g$game_id, wp_change = c(hc, -hc),
                                 unattributed = unname(att$unattributed[c("home", "away")]), stringsAsFactors = FALSE)
  }

  pg <- do.call(rbind, pg_rows)
  pg$total <- pg$off + pg$dev
  pg$n_total <- pg$n_off + pg$n_dev
  tg <- do.call(rbind, team_rows)
  teams <- lapply(sort(unique(tg$team)), function(t) {
    s <- tg[tg$team == t, ]
    list(team = t, games = length(unique(s$game_id)), wp_change = .r(sum(s$wp_change)), unattributed = .r(sum(s$unattributed)))
  })

  # Reliability: split-half on WPA per credited play, current season only.
  pg$key <- paste(pg$player_id, pg$team, sep = "|")
  curve <- wpa_split_half_curve(
    data.frame(key = pg$key, game_date = pg$game_date, game_id = pg$game_id, units = pg$plays, value = pg$total,
               stringsAsFactors = FALSE),
    WPA_GRID_PLAYS)
  ranked_min <- wpa_minimum(curve, WPA_RELIABILITY_RANKED)
  split_value <- if (!is.null(ranked_min)) curve$r[curve$n == ranked_min]
                 else if (any(!is.na(curve$r))) max(curve$r, na.rm = TRUE) else NA_real_

  keys <- unique(pg$key)
  by_key <- split(pg, factor(pg$key, levels = keys))
  players <- lapply(keys, function(key) {
    s <- by_key[[key]]
    s <- s[order(-s$total, s$game_date), ]
    tot <- sum(s$total); ng <- length(unique(s$game_id))
    top <- utils::head(s[s$total > 0, ], WPA_TOP_GAMES)
    list(
      player_id = s$player_id[1], player_name = s$player_name[1], team = s$team[1],
      position = names(sort(table(s$position), decreasing = TRUE))[1], games = ng,
      wpa_offense = .r(sum(s$off)), wpa_defense_events = .r(sum(s$dev)), wpa_defense_shared = NULL,
      wpa_total = .r(tot),
      wpa_neutral_offense = .r(sum(s$n_off)), wpa_neutral_defense_events = .r(sum(s$n_dev)),
      wpa_neutral_defense_shared = NULL, wpa_neutral_total = .r(sum(s$n_total)),
      wpa_per_game = .r(tot / ng), season_share = .r(tot / season_games),
      sample_count = as.integer(sum(s$plays)),
      # Percentile and z-score: pending front-office#344; null until then.
      wpa_total_percentile_league = NULL, wpa_total_z_league = NULL,
      wpa_total_percentile_position = NULL, wpa_total_z_position = NULL,
      top_games = lapply(seq_len(nrow(top)), function(i) list(game_id = top$game_id[i], game_date = top$game_date[i],
                                                             wpa_total = .r(top$total[i])))
    )
  })
  players <- players[order(-vapply(players, `[[`, numeric(1), "wpa_total"))]
  through <- max(vapply(games, `[[`, "", "game_date"))

  season_payload <- list(
    schema_version = WPA_SCHEMA_VERSION, sport = "nfl", season = season_label,
    generated_at = generated_at, through_date = through, season_games = as.integer(season_games),
    parts_available = list(offense = TRUE, defense_events = TRUE, defense_shared = FALSE),
    reliability = list(split_half_agreement = if (is.na(split_value)) NULL else round(split_value, 4),
                       sample_unit = WPA_SAMPLE_UNIT, sample_minimum = ranked_min),
    teams = teams, players = players)
  list(season = season_payload, games = game_payloads, curve = curve, reference = reference, dtf = dtf,
       classes = table(unlist(class_counts)))
}

run_build_wpa_dataset <- function(data_dir = WEB_DATA_DIR, players_file = CACHE_LEADERS_PLAYERS,
                                  crosswalk_fn = NULL, now = Sys.time()) {
  flow_dir <- file.path(data_dir, "flow")
  out_dir <- file.path(data_dir, "wpa_games")
  generated_at <- format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  team_map <- as.list(NFL_ESPN_TEAM_CROSSWALK$nflverse_abbr)
  names(team_map) <- NFL_ESPN_TEAM_CROSSWALK$espn_abbr

  files <- sort(list.files(flow_dir, pattern = "^[0-9]+\\.json$", full.names = TRUE))
  games <- Filter(Negate(is.null), lapply(files, wpa_read_game, team_map = team_map))
  if (!length(games)) stop("build_wpa_dataset: no final game-flow archives with a curve in ", flow_dir)

  if (!file.exists(players_file)) stop("build_wpa_dataset: missing ", players_file)
  players <- as.data.frame(readRDS(players_file), stringsAsFactors = FALSE)
  if (is.null(crosswalk_fn)) {
    crosswalk_fn <- function() {
      if (!exists("load_player_id_crosswalk")) source("player_id_crosswalk.R")
      load_player_id_crosswalk()
    }
  }
  crosswalk <- tryCatch(crosswalk_fn(), error = function(e) {
    message("build_wpa_dataset: ff player-id crosswalk unavailable, using load_players() alone: ", conditionMessage(e))
    NULL
  })
  espn_ids <- unique(unlist(lapply(games, function(g) names(g$player_side))))
  people <- wpa_people_map(espn_ids, players, crosswalk)
  res <- wpa_build(games, people, generated_at)

  # Match rate over every player the feed names this season.
  rate <- if (length(espn_ids)) mean(espn_ids %in% names(people)) else 1
  if (rate < WPA_MIN_ID_MATCH_RATE) {
    stop(sprintf("build_wpa_dataset: only %.1f%% of named players map to a GSIS id (bar %.0f%%)",
                 100 * rate, 100 * WPA_MIN_ID_MATCH_RATE))
  }

  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  old <- normalizePath(list.files(out_dir, pattern = "\\.json$", full.names = TRUE), winslash = "/", mustWork = FALSE)
  written <- character(0)
  for (id in names(res$games)) {
    path <- file.path(out_dir, paste0(id, ".json"))
    wpa_write_json(res$games[[id]], path)
    written <- c(written, normalizePath(path, winslash = "/", mustWork = FALSE))
  }
  stale <- setdiff(old, written)
  if (length(stale)) file.remove(stale)
  wpa_write_json(res$season, file.path(data_dir, "player_wpa.json"))
  # NFL_analytics#467: an unchanged season file keeps its old generated_at (a
  # content time), so gate H's clock check reads when this step last ran from
  # the rebuild record, noted whether the file was rewritten or left as is.
  if (exists("rebuild_record_note", mode = "function"))
    rebuild_record_note(file.path(data_dir, "player_wpa.json"))

  s <- res$season
  message(sprintf(">>> [WPA] %d games, %d player rows, through %s; %.1f%% of named players on GSIS ids; split-half %s, ranked minimum %s",
                  length(res$games), length(s$players), s$through_date, 100 * rate,
                  if (is.null(s$reliability$split_half_agreement)) "n/a" else sprintf("%.3f", s$reliability$split_half_agreement),
                  s$reliability$sample_minimum %||% "none"))
  invisible(res)
}
