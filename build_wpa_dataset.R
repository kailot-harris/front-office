# ==============================================================================
# build_wpa_dataset.R - Season Win Probability Added (front-office#343, WP-1)
#
# Writes, from the published game-flow archives and box scores only:
#   web/public/data/player_wpa.json          season tally (WP-0 contract shape)
#   web/public/data/wpa_games/<game_id>.json one file per final game
#   web/public/data/wpa_methodology.json     split-half reliability curves, the
#                                            minimums they give, and the proposed
#                                            method choices awaiting the owner
# Method: R/wpa.R. Contract: front-office docs/win-probability-added.md.
#
# Base R + jsonlite only (no cache, no API), so it runs both as a pipeline stage
# and in .github/workflows/archive-flow.yml right after new flow files land.
#
# Usage: Rscript build_wpa_dataset.R
# Set NBA_SKIP_STAGE_AUTORUN=1 to source this file for its definitions only.
# ==============================================================================

.WPA_DIR <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  ofile <- NULL
  for (fr in sys.frames()) {
    cand <- tryCatch(get("ofile", envir = fr, inherits = FALSE), error = function(e) NULL)
    if (is.character(cand) && length(cand) == 1L && nzchar(cand)) ofile <- cand
  }
  base <- if (!is.null(ofile)) dirname(ofile)
          else if (length(f) == 1L && nzchar(f) && grepl("build_wpa_dataset\\.R$", f)) dirname(f)
          else getwd()
  normalizePath(base, winslash = "/", mustWork = FALSE)
})

source(file.path(.WPA_DIR, "R", "wpa.R"), local = FALSE)
if (!exists("CLUTCH_HYBRID_EVENT_WEIGHT") || !exists("WEB_DATA_DIR")) {
  source(file.path(.WPA_DIR, "config.R"), local = FALSE)
}
# Atomic writes (NBA_analytics#514); config.R loads them, this covers a run without it.
if (!exists("write_atomic", mode = "function")) {
  source(file.path(.WPA_DIR, "R", "atomic_write.R"), local = FALSE)
}

WPA_GRID_PLAYS <- seq(100, 4000, by = 100)

.wpa_json_text <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", na = "null", digits = NA, pretty = FALSE))

#' Write x unless the file already holds the same content apart from its
#' generated_at stamp (so a rerun with no new game leaves every file untouched).
wpa_write_json <- function(x, path) {
  if (file.exists(path) && !is.null(x$generated_at)) {
    old <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
    if (!is.null(old$generated_at)) {
      same <- x
      same$generated_at <- old$generated_at
      on_disk <- readLines(path, warn = FALSE, encoding = "UTF-8")
      if (length(on_disk) == 1L && identical(.wpa_json_text(same), on_disk)) {
        return(invisible(FALSE))
      }
    }
  }
  # Shared atomic write (R/atomic_write.R, NBA_analytics#514): checked rename,
  # close warnings are errors, the JSON must read back.
  write_lines_atomic(.wpa_json_text(x), path, useBytes = TRUE)
  invisible(TRUE)
}

wpa_season_label <- function(end_year) sprintf("%d-%02d", end_year - 1L, end_year %% 100L)

build_wpa_dataset <- function(data_dir = WEB_DATA_DIR, now = Sys.time(), event_weight = CLUTCH_HYBRID_EVENT_WEIGHT) {
  flow_dir <- file.path(data_dir, "flow")
  games_dir <- file.path(data_dir, "games")
  out_dir <- file.path(data_dir, "wpa_games")
  generated_at <- format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  files <- sort(list.files(flow_dir, pattern = "^[0-9]+\\.json$", full.names = TRUE))
  games <- Filter(Negate(is.null), lapply(files, wpa_read_game, games_dir = games_dir))
  if (!length(games)) stop("build_wpa_dataset: no final game-flow archives with a curve in ", flow_dir)
  season <- max(vapply(games, `[[`, integer(1), "season"))
  games <- Filter(function(g) g$season == season, games)
  season_label <- wpa_season_label(season)

  # League game time per play (fraction of regulation) for moment importance.
  game_sec <- vapply(games, function(g) {
    per <- max(vapply(g$plays, `[[`, integer(1), "period"))
    WPA_REGULATION_SEC + 300 * max(0, per - 4)
  }, numeric(1))
  n_plays <- vapply(games, function(g) length(g$plays), integer(1))
  dtf <- (sum(game_sec) / sum(n_plays)) / WPA_REGULATION_SEC

  # Pass 1: expected |change| before every play; the reference is their league mean.
  expected <- lapply(games, function(g) {
    per <- vapply(g$plays, `[[`, integer(1), "period")
    clk <- vapply(g$plays, `[[`, numeric(1), "clock")
    f_after <- wpa_remaining_fraction(per, clk)
    wpa_expected_abs_change(c(g$start, g$wp[-length(g$wp)]), c(1, f_after[-length(f_after)]), dtf)
  })
  reference <- mean(unlist(expected))

  # Pass 2: attribution and per-game files.
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  old <- list.files(out_dir, pattern = "\\.json$", full.names = TRUE)
  pg_rows <- list(); team_rows <- list(); written <- character(0)
  for (k in seq_along(games)) {
    g <- games[[k]]
    imp <- expected[[k]] / reference
    att <- wpa_attribute_game(g, imp, event_weight)
    pl <- wpa_game_players(g, att)
    payload <- wpa_game_payload(g, pl, att, imp, reference, generated_at, season_label)
    path <- file.path(out_dir, paste0(g$game_id, ".json"))
    wpa_write_json(payload, path)
    written <- c(written, normalizePath(path, winslash = "/", mustWork = FALSE))
    if (nrow(pl)) {
      pl$game_id <- g$game_id; pl$game_date <- g$game_date
      pg_rows[[k]] <- pl
    }
    hc <- g$home_end - g$start
    team_rows[[k]] <- data.frame(team = c(g$home, g$away), game_id = g$game_id, wp_change = c(hc, -hc),
                                 unattributed = unname(att$unattributed[c("home", "away")]), stringsAsFactors = FALSE)
  }
  stale <- setdiff(normalizePath(old, winslash = "/", mustWork = FALSE), written)
  if (length(stale)) file.remove(stale)

  pg <- do.call(rbind, pg_rows)
  pg$total <- pg$off + pg$dev + pg$dsh
  pg$n_total <- pg$n_off + pg$n_dev + pg$n_dsh
  tg <- do.call(rbind, team_rows)
  teams <- lapply(sort(unique(tg$team)), function(t) {
    s <- tg[tg$team == t, ]
    list(team = t, games = length(unique(s$game_id)), wp_change = .r(sum(s$wp_change)), unattributed = .r(sum(s$unattributed)))
  })
  team_games <- vapply(teams, `[[`, integer(1), "games"); names(team_games) <- vapply(teams, `[[`, "", "team")

  # Reliability: split-half on WPA per play on the floor, current season only.
  pg$key <- paste(pg$player_id, pg$team, sep = "|")
  pg_units <- pg[pg$plays > 0, ]
  curves <- list()
  for (stat in c("total", "off", "dev", "dsh", "n_total")) {
    curves[[stat]] <- wpa_split_half_curve(
      data.frame(key = pg_units$key, game_date = pg_units$game_date, game_id = pg_units$game_id,
                 units = pg_units$plays, value = pg_units[[stat]], stringsAsFactors = FALSE),
      WPA_GRID_PLAYS)
  }
  cv <- curves$total
  minimums <- list(ranked = wpa_minimum(cv, WPA_RELIABILITY_BARS[["ranked"]]),
                   early_read = wpa_minimum(cv, WPA_RELIABILITY_BARS[["early_read"]]))
  split_value <- if (!is.null(minimums$ranked)) cv$r[cv$n == minimums$ranked]
                 else if (any(!is.na(cv$r))) max(cv$r, na.rm = TRUE) else NA_real_

  keys <- unique(pg$key)
  players <- lapply(keys, function(key) {
    s <- pg[pg$key == key, ]
    s <- s[order(-s$total, s$game_date), ]
    tot <- sum(s$total); ng <- nrow(s)
    top <- head(s[s$total > 0, ], WPA_TOP_GAMES)
    list(
      player_id = s$player_id[1], player_name = s$player_name[1], team = s$team[1],
      position = names(sort(table(s$position), decreasing = TRUE))[1], games = ng,
      wpa_offense = .r(sum(s$off)), wpa_defense_events = .r(sum(s$dev)), wpa_defense_shared = .r(sum(s$dsh)),
      wpa_total = .r(tot),
      wpa_neutral_offense = .r(sum(s$n_off)), wpa_neutral_defense_events = .r(sum(s$n_dev)),
      wpa_neutral_defense_shared = .r(sum(s$n_dsh)), wpa_neutral_total = .r(sum(s$n_total)),
      wpa_per_game = .r(tot / ng), season_share = .r(tot / WPA_SEASON_GAMES),
      sample_count = as.integer(sum(s$plays)),
      # Percentile and z-score: pending front-office#344; null until then.
      wpa_total_percentile_league = NULL, wpa_total_z_league = NULL,
      wpa_total_percentile_position = NULL, wpa_total_z_position = NULL,
      top_games = lapply(seq_len(nrow(top)), function(i) list(game_id = top$game_id[i], game_date = top$game_date[i], wpa_total = .r(top$total[i])))
    )
  })
  players <- players[order(-vapply(players, `[[`, numeric(1), "wpa_total"))]
  through <- max(vapply(games, `[[`, "", "game_date"))

  season_payload <- list(
    schema_version = WPA_SCHEMA_VERSION, sport = "nba", season = season_label,
    generated_at = generated_at, through_date = through, season_games = WPA_SEASON_GAMES,
    parts_available = list(offense = TRUE, defense_events = TRUE, defense_shared = TRUE),
    reliability = list(split_half_agreement = if (is.na(split_value)) NULL else round(split_value, 4),
                       sample_unit = WPA_SAMPLE_UNIT, sample_minimum = minimums$ranked),
    teams = teams, players = players)
  wpa_write_json(season_payload, file.path(data_dir, "player_wpa.json"))

  curve_json <- function(cvx) lapply(seq_len(nrow(cvx)), function(i) list(
    n = cvx$n[i], r = if (is.na(cvx$r[i])) NULL else round(cvx$r[i], 4),
    r_sb = if (is.na(cvx$r_sb[i])) NULL else round(cvx$r_sb[i], 4), n_players = cvx$n_players[i]))
  methodology <- list(
    schema_version = 1L, sport = "nba", season = season_label, generated_at = generated_at, through_date = through,
    issue = "front-office#343", contract = "front-office#342 (docs/win-probability-added.md)",
    status = "proposed",
    games = length(games), players = length(players),
    sample_unit = WPA_SAMPLE_UNIT,
    reliability_method = "Split-half, as NBA_analytics#253 (tools/leader_reliability_study.R): each player's games this season in date order, odd games against even games; at sample size n the WPA per play on the floor over the shortest run of whole games reaching n plays in each half, correlated across players (Pearson). A point is reported with at least 30 players. r_sb = 2r / (1 + r) is the projected reliability of 2n plays.",
    bars = list(ranked = WPA_RELIABILITY_BARS[["ranked"]], early_read = WPA_RELIABILITY_BARS[["early_read"]]),
    minimums = list(ranked = minimums$ranked, early_read = minimums$early_read),
    minimums_note = if (is.null(minimums$early_read))
      "No sample size on this season's curve reaches 0.5, so every season WPA value is withheld from ranking and shown only as a withheld row until the curve reaches the bar."
      else if (is.null(minimums$ranked)) "The curve reaches 0.5 but not 0.7: players at or above the early-read minimum are shown grayed as an early read; nobody is ranked."
      else "Players at or above the ranked minimum are ranked; between the two minimums they are an early read.",
    curves = lapply(curves, curve_json),
    importance = list(reference = signif(reference, 6), seconds_per_play = round(dtf * WPA_REGULATION_SEC, 3),
                      neutral_importance_floor = WPA_NEUTRAL_FLOOR),
    event_weight = event_weight,
    proposed = WPA_PROPOSED
  )
  wpa_write_json(methodology, file.path(data_dir, "wpa_methodology.json"))
  cat(sprintf(">>> [WPA] %d games, %d player rows, through %s; minimums ranked=%s early_read=%s (split-half %s)\n",
              length(games), length(players), through, minimums$ranked %||% "none", minimums$early_read %||% "none",
              if (is.na(split_value)) "n/a" else sprintf("%.3f", split_value)))
  invisible(list(season = season_payload, methodology = methodology))
}

if (!nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN"))) {
  build_wpa_dataset()
}
