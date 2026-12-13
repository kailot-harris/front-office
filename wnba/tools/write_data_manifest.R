# ==============================================================================
# WNBA Analytics - Data manifest sidecar writer
# Path: <repo root>/tools/write_data_manifest.R
#
# Refs kailot-harris/front-office#102 (per-dataset freshness manifest) and
# kailot-harris/front-office#191 (schedule-coverage lag gate).
#
# Writes web/public/data/data_manifest.json: one entry for EVERY top-level
# web/public/data/*.json payload (the manifest itself excluded), recording when
# each payload was generated, the latest game date its CONTENT actually covers,
# and whether it is an archived static snapshot that no pipeline stage rebuilds.
# tools/publish_web.R Assertion I reads this file.
#
# Stamps (FO#102): a payload's own stamp field is used when present. Otherwise
# the stamp is carried forward from the previous manifest while the payload's
# sha256 is unchanged, and set to the writer run time when the bytes change.
# File mtimes and git history are never consulted.
#
# Coverage (FO#191): through_date comes only from game dates inside the payload
# (DM_COVERAGE_EXTRACTORS). Payloads with no game dates get through_date = null,
# through_date_source = "not_game_dated" and a coverage_note; it is never
# derived from generated_at.
#
# Lifecycle (WNBA#250): each entry also carries `lifecycle` (live | season_final
# | archived) as config.R's wnba_data_lifecycle() assigns it; season_final
# entries add season, final_through_date, frozen_sha256 and frozen_at from the
# registry tools/freeze_season.R writes. publish_web.R Assertion L reads them.
#
# Usage:
#   Rscript tools/write_data_manifest.R          # writes the manifest
#   source("tools/write_data_manifest.R")        # defines functions only
# Setting WNBA_SKIP_MANIFEST_AUTORUN=1 suppresses the write even under Rscript.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

DM_SCHEMA_VERSION <- 1L
DM_MANIFEST_NAME  <- "data_manifest.json"
DM_STATIC_REASON  <- "Archived static snapshot (no pipeline stage rebuilds)"

# Archived payloads (labeled in the UI as archived snapshots, WNBA#212).
DM_STATIC_DATASETS <- c(
  "cba_cap_sheet.json",
  "offseason_draft.json",
  "offseason_teams.json",
  "offseason_transactions.json",
  "live_params.json",
  "live_wp_validation.json",
  "player_wpa.json",
  "wpa_methodology.json"
)

# Static files with their own builder and reason (default: "archived" and DM_STATIC_REASON).
DM_STATIC_BUILDERS <- list(
  "live_params.json"        = list(builder = "build_live_wp_curves.R",
                                   reason = "In-game win probability settings; change only when the model is refit"),
  "live_wp_validation.json" = list(builder = "tools/derive_live_wp.R",
                                   reason = "In-game win probability validation on held-out seasons; changes only when the model is refit"),
  "player_wpa.json"         = list(builder = "build_wpa_dataset.R",
                                   reason = "Finished 2026 season's win probability added; rebuilt by build_wpa_dataset.R when game-flow archives change"),
  "wpa_methodology.json"    = list(builder = "build_wpa_dataset.R",
                                   reason = "Reliability study for the finished 2026 season's win probability added; rebuilt with player_wpa.json")
)

.dm_or <- function(a, b) if (!is.null(a) && length(a) > 0 && !is.na(a[[1]])) a else b

.dm_utc <- function(t) format(as.POSIXct(t, tz = "UTC"), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

# Parse an ISO-8601 / "YYYY-MM-DD HH:MM:SS" stamp to POSIXct UTC, NA on failure.
.dm_parse_time <- function(x) {
  if (is.null(x) || !length(x) || is.na(x[[1]]) || !nzchar(as.character(x[[1]]))) return(as.POSIXct(NA))
  s <- sub("Z$", "", sub("T", " ", as.character(x[[1]])))
  s <- sub("\\.[0-9]+$", "", s)
  as.POSIXct(s, tz = "UTC", tryFormats = c("%Y-%m-%d %H:%M:%S", "%Y-%m-%d %H:%M", "%Y-%m-%d"),
             optional = TRUE)
}

# ------------------------------------------------------------------------------
# Stamps
# ------------------------------------------------------------------------------
DM_STAMP_FIELDS <- list(
  generated_at = "generated_at",
  updated_at = "updated_at",
  generatedAt = "generatedAt",
  "metadata.generated_at" = c("metadata", "generated_at"),
  lastPublished = "lastPublished"
)

.dm_embedded_stamp <- function(j) {
  if (is.null(j) || is.null(names(j))) return(NULL)
  for (nm in names(DM_STAMP_FIELDS)) {
    v <- tryCatch(Reduce(function(o, k) if (is.list(o) && !is.null(names(o))) o[[k]] else NULL,
                         DM_STAMP_FIELDS[[nm]], j),
                  error = function(e) NULL)
    t <- .dm_parse_time(v)
    if (!is.na(t)) return(list(time = t, source = paste0("payload:", nm)))
  }
  NULL
}

# Raw-byte sha256. tools::sha256sum (base R >= 4.5) when present, so the writer needs
# no extra package; digest is the fallback for older R. Both hash the file's bytes.
.dm_sha256 <- function(path) {
  if (exists("sha256sum", envir = asNamespace("tools"), inherits = FALSE)) {
    unname(as.character(tools::sha256sum(path)))
  } else {
    digest::digest(file = path, algo = "sha256")
  }
}

# ------------------------------------------------------------------------------
# Lifecycle (WNBA#250). Assigned by config.R's wnba_data_lifecycle(), which reads
# the freeze/thaw registry tools/freeze_season.R writes. The writer only copies
# what config.R assigns; it never decides a lifecycle itself. When config.R is
# not loaded the entries carry no lifecycle, and publish_web.R's assertion L
# fails on that rather than guessing.
# ------------------------------------------------------------------------------
DM_LIFECYCLE_FIELDS <- c("season", "final_through_date", "frozen_sha256", "frozen_at")

.dm_default_lifecycle_fn <- function() {
  if (exists("wnba_data_lifecycle", mode = "function")) get("wnba_data_lifecycle", mode = "function") else NULL
}

# ------------------------------------------------------------------------------
# Coverage extractors: latest game date genuinely present in each payload.
# Fields chosen by inspecting the committed payloads.
# ------------------------------------------------------------------------------
.dm_max_date <- function(x) {
  d <- suppressWarnings(as.Date(substr(as.character(unlist(x)), 1, 10)))
  d <- d[!is.na(d)]
  if (!length(d)) NA_character_ else format(max(d))
}

DM_COVERAGE_EXTRACTORS <- list(
  "matchups_slates.json" = list(
    source = "payload:matchups[].game_date (is_completed)",
    fn = function(j) .dm_max_date(lapply(Filter(function(g) isTRUE(g$is_completed), j$matchups),
                                         `[[`, "game_date"))),
  # Why the model said this (front-office#321): one entry per forecast game.
  "forecast_factors.json" = list(
    source = "payload:games[].game_date",
    fn = function(j) .dm_max_date(lapply(j$games, `[[`, "game_date"))),
  "finals_game_predictions_2026.json" = list(
    source = "payload:games[].gameDate (resultAvailable)",
    fn = function(j) .dm_max_date(lapply(Filter(function(g) isTRUE(g$resultAvailable), j$games),
                                         `[[`, "gameDate"))),
  "finals_series_backtest_2026.json" = list(
    source = "payload:games[].gameDate",
    fn = function(j) .dm_max_date(lapply(j$games, `[[`, "gameDate"))),
  "playoff_bracket_2026.json" = list(
    source = "payload:series[].games[].gameDate",
    fn = function(j) .dm_max_date(lapply(j$series, function(s) lapply(s$games, `[[`, "gameDate")))),
  # Landing digest (WNBA#224): latest FINAL game in yesterday[]. Off-season /
  # no-final days yield NA -> not_game_dated with a coverage_note; never generated_at.
  "landing_digest.json" = list(
    source = "payload:yesterday[].game_date (final)",
    fn = function(j) .dm_max_date(lapply(Filter(function(g) isTRUE(g$final), j$yesterday),
                                         `[[`, "game_date"))),
  # Forecast ledger: latest game with a recorded result (home_won not null).
  "forecast_ledger.json" = list(
    source = "payload:rows[].game_date (home_won not null)",
    fn = function(j) .dm_max_date(lapply(Filter(function(r) !is.null(r$home_won), j$rows),
                                         `[[`, "game_date"))),
  "offseason_transactions.json" = list(
    source = "payload:[].date",
    fn = function(j) .dm_max_date(lapply(j, `[[`, "date"))),
  "player_leaders.json" = list(
    source = "payload:through_date",
    fn = function(j) .dm_max_date(j$through_date))
)

# One plain sentence per dataset: what the file is for and which page reads
# it. Published as each entry's `description`; the site's llms.txt (the guide
# for AI agents, front-office tools/build_llms_txt.mjs) reads it from there.
# Adding a dataset means adding a line here too (tests check every published
# file has one). Keep the wording inside the betting-term policy.
DM_DESCRIPTIONS <- list(
  "cba_cap_sheet.json"               = "Team payrolls and the league's hard cap, floor and max and min salaries (Payroll & Cap page).",
  "clutch_leverage_metrics.json"     = "Player scoring in high-pressure, late-game moments (True Clutch Index page).",
  "coaching_metrics.json"            = "Head coach ratings and percentiles by team (Coaching Staffs page).",
  "defensive_metrics.json"           = "Player defensive roles and ratings (Defense page).",
  "finals_game_predictions_2026.json" = "2026 Finals game-by-game win probabilities and series length chances (Postseason page).",
  "finals_series_backtest_2026.json" = "2026 Finals series forecasts replayed game by game from the data available at each point (Postseason page).",
  "forecast_factors.json"            = "For each game forecast made before the game, the terms its win probability adds up from: team strength, home court, rest and travel, best players (the game panel's \"Why the model said this\"); other games say why there is none.",
  "forecast_ledger.json"             = "Every game forecast with when it was made, marked genuine (made before the game) or backtest (rebuilt later), next to two simple baselines and the result.",
  "live_params.json"                 = "Settings of the in-game win probability: margin standard deviation, home edge, possession value and game clock.",
  "live_wp_validation.json"          = "How the in-game win probability scored on held-out seasons against pre-game only (Methodology page).",
  "landing_digest.json"              = "League summary for the site's landing page: today's and yesterday's games, the model's record and biggest movers.",
  "matchups_slates.json"             = "Games by date with model win probabilities and graded results (Matchups page).",
  "offseason_draft.json"             = "Draft order with each team's projected record.",
  "offseason_monitor.json"           = "Weekly offseason report editions (Offseason Moves page).",
  "offseason_teams.json"             = "Each team's offseason additions, departures and projected change in wins.",
  "offseason_transactions.json"      = "Offseason trades, signings and releases, with sources.",
  "player_dna_profiles.json"         = "Player skill percentiles and most similar players (Player DNA & Peer Comps page).",
  "player_leaders.json"              = "Season player leaderboards.",
  "player_wpa.json"                  = "Season win probability added per player: offense, defense and on-floor shared parts with neutral values.",
  "wpa_methodology.json"             = "How season win probability added is measured: reliability curves, minimums and proposed method choices.",
  "playoff_bracket_2026.json"        = "2026 playoff bracket: series, results and forecasts (Postseason page).",
  "playoff_series_matchups.json"     = "Playoff series matchups, simulated series outcomes and past brackets (Playoff Simulator page).",
  "projections_diagnostics.json"     = "Forecast accuracy grading against actual results (Diagnostics page).",
  "projections_models_metadata.json" = "Descriptions and settings of the forecast models.",
  "projections_season_players.json"  = "Player season projections (Player Ratings & Projections page).",
  "projections_season_players.standard_scores.json" = "Percentile and z-score settings for the player projections: z type, peer groups and status per stat.",
  "clutch_leverage_metrics.standard_scores.json"    = "Percentile and z-score settings for the clutch profiles: z type, peer groups and status per stat.",
  "defensive_metrics.standard_scores.json"          = "Percentile and z-score settings for the defensive profiles: z type, peer groups and status per stat.",
  "projections_season_teams.json"    = "Team season projections from the season simulation: projected wins, playoff and title chances (Season Standings page).",
  "shots_index.json"                 = "List of players with shot chart data, with shot counts (Shot Charts page).",
  "shots_metadata.json"              = "League shooting averages by court zone and the shot sample's dates (Shot Charts page).",
  "teams_index.json"                 = "Every current team with its abbreviation, full name, short name and ESPN abbreviation (used to follow teams).",
  "variant_comparison.json"          = "Side-by-side results of alternative model versions (Model Variants page).",
  "visual_media_index.json"          = "Index of charts and animations (Visual Gallery page)."
)

DM_UNDATED_NOTES <- c(
  "playoff_series_matchups.json" = "Current-season team ratings plus historical 2022-2025 brackets; no current-season game dates",
  "offseason_monitor.json" = "Off-season edition calendar; not game-dated",
  "projections_models_metadata.json" = "Model metadata catalog; not game-dated",
  "projections_diagnostics.json" = "Aggregate calibration diagnostics; no per-game dates",
  "projections_season_teams.json" = "Season-long team projections; no game dates",
  "projections_season_players.json" = "Season-long player projections; no game dates",
  "projections_season_players.standard_scores.json" = "Percentile and z-score settings; not game-dated",
  "clutch_leverage_metrics.standard_scores.json" = "Percentile and z-score settings; not game-dated",
  "defensive_metrics.standard_scores.json" = "Percentile and z-score settings; not game-dated",
  "shots_index.json" = "Player shot-file index; not game-dated",
  "shots_metadata.json" = "League shot-zone averages; no game dates",
  "clutch_leverage_metrics.json" = "Season player profiles; no game dates",
  "coaching_metrics.json" = "Coaching staff profiles; no game dates",
  "defensive_metrics.json" = "Season player profiles; no game dates",
  "player_dna_profiles.json" = "Season player profiles; no game dates",
  "cba_cap_sheet.json" = "Cap sheet; not game-dated",
  "offseason_draft.json" = "Draft order; not game-dated",
  "offseason_teams.json" = "Team off-season profiles; not game-dated",
  "visual_media_index.json" = "Media inventory (per-item build stamps); content carries no game date",
  "variant_comparison.json" = "Per-variant classification comparison; no per-game dates",
  "teams_index.json" = "Team crosswalk; not game-dated",
  "live_params.json" = "Model settings; not game-dated",
  "live_wp_validation.json" = "Held-out validation of past seasons; not game-dated",
  "player_wpa.json" = "Season tally through its through_date; per-game files in wpa_games/",
  "wpa_methodology.json" = "Reliability study of player_wpa.json; not game-dated"
)

.dm_read_previous <- function(path) {
  if (!file.exists(path)) return(NULL)
  tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
}

#' Latest completed game date in the schedule cache, or NA when the cache is
#' absent/unreadable (offline CI). Returns a Date.
dm_latest_completed_schedule_date <- function(schedule_path = file.path("cache", "wnba_schedule_cache.rds"),
                                              season = NULL) {
  if (is.null(schedule_path) || !file.exists(schedule_path)) return(as.Date(NA))
  s <- tryCatch(as.data.frame(readRDS(schedule_path)), error = function(e) NULL)
  if (is.null(s) || !"game_date" %in% names(s)) return(as.Date(NA))
  if (!is.null(season) && "season" %in% names(s)) {
    s <- s[!is.na(s$season) & as.integer(s$season) == as.integer(season), , drop = FALSE]
  }
  if ("is_completed" %in% names(s)) {
    s <- s[!is.na(s$is_completed) & as.logical(s$is_completed), , drop = FALSE]
  }
  if (!nrow(s)) return(as.Date(NA))
  d <- suppressWarnings(as.Date(substr(as.character(s$game_date), 1, 10)))
  if (all(is.na(d))) return(as.Date(NA))
  max(d, na.rm = TRUE)
}

#' Build the manifest as an R list (does not write). `previous` defaults to the
#' manifest already on disk and drives content-hash carry-forward.
build_data_manifest <- function(data_dir = file.path("web", "public", "data"),
                                schedule_path = file.path("cache", "wnba_schedule_cache.rds"),
                                static_datasets = DM_STATIC_DATASETS,
                                now = Sys.time(),
                                previous = .dm_read_previous(file.path(data_dir, DM_MANIFEST_NAME)),
                                extractors = DM_COVERAGE_EXTRACTORS,
                                lifecycle_fn = .dm_default_lifecycle_fn()) {
  files <- sort(list.files(data_dir, pattern = "\\.json$", full.names = FALSE))
  files <- setdiff(files, DM_MANIFEST_NAME)
  lifecycles <- if (is.function(lifecycle_fn)) lifecycle_fn(files) else list()
  sched_date <- dm_latest_completed_schedule_date(schedule_path)
  prev_entries <- if (!is.null(previous)) previous$datasets else list()
  names(prev_entries) <- vapply(prev_entries, function(e) as.character(.dm_or(e$file, "")), character(1))

  datasets <- lapply(files, function(f) {
    p <- file.path(data_dir, f)
    j <- tryCatch(jsonlite::fromJSON(p, simplifyVector = FALSE), error = function(e) NULL)
    sha <- .dm_sha256(p)
    st <- .dm_embedded_stamp(j)
    if (!is.null(st)) {
      gen <- .dm_utc(st$time); stamp_src <- st$source
    } else {
      pe <- prev_entries[[f]]
      gen <- if (!is.null(pe) && identical(pe$content_sha256, sha) && !is.null(pe$generated_at))
        pe$generated_at else .dm_utc(now)
      stamp_src <- "manifest:content_hash"
    }
    is_static <- f %in% static_datasets
    ex <- extractors[[f]]
    through <- if (!is.null(ex) && !is.null(j)) tryCatch(ex$fn(j), error = function(e) NA_character_) else NA_character_
    if (is.na(through)) {
      through_src <- "not_game_dated"
      note <- if (identical(f, "landing_digest.json")) "No final game in yesterday[] (off-season or no games yesterday)" else
        if (!is.null(ex)) "Extractor found no game date in payload" else
        .dm_or(unname(DM_UNDATED_NOTES[f]), "No game-dated field in payload")
    } else {
      through_src <- ex$source
      note <- NULL
    }
    lag <- if (is_static || is.na(sched_date) || is.na(through)) NULL else as.integer(sched_date - as.Date(through))
    entry <- list(
      file = f,
      generated_at = gen,
      stamp_source = stamp_src,
      content_sha256 = sha,
      through_date = if (is.na(through)) NULL else through,
      through_date_source = through_src,
      description = DM_DESCRIPTIONS[[f]],
      coverage_note = note,
      builder = if (!is.null(DM_STATIC_BUILDERS[[f]])) DM_STATIC_BUILDERS[[f]]$builder else if (is_static) "archived" else "run_full_pipeline.R",
      static = is_static
    )
    if (is_static) entry$static_reason <- if (!is.null(DM_STATIC_BUILDERS[[f]])) DM_STATIC_BUILDERS[[f]]$reason else DM_STATIC_REASON
    if (!is.null(lag)) entry$lag_days <- lag
    lc <- lifecycles[[f]]
    if (!is.null(lc) && !is.null(lc$lifecycle)) {
      entry$lifecycle <- lc$lifecycle
      if (identical(lc$lifecycle, "season_final")) {
        for (k in DM_LIFECYCLE_FIELDS) if (!is.null(lc[[k]])) entry[[k]] <- lc[[k]]
      }
    }
    entry
  })

  sched_str <- if (is.na(sched_date)) NULL else format(sched_date)
  # Top-level generated_at moves only when some entry (or the schedule date) changed.
  top_gen <- .dm_utc(now)
  if (!is.null(previous) && !is.null(previous$generated_at)) {
    enc <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null"))
    if (identical(enc(previous$datasets), enc(datasets)) &&
        identical(previous$schedule_through_date, sched_str)) {
      top_gen <- previous$generated_at
    }
  }

  list(
    schema_version = DM_SCHEMA_VERSION,
    sport = "wnba",
    generated_at = top_gen,
    schedule_through_date = sched_str,
    datasets = datasets
  )
}

#' Build and write the manifest. Returns the output path invisibly.
write_data_manifest <- function(data_dir = file.path("web", "public", "data"),
                                schedule_path = file.path("cache", "wnba_schedule_cache.rds"),
                                ...) {
  m <- build_data_manifest(data_dir = data_dir, schedule_path = schedule_path, ...)
  out <- file.path(data_dir, DM_MANIFEST_NAME)
  txt <- jsonlite::toJSON(m, auto_unbox = TRUE, pretty = TRUE, null = "null")
  writeLines(txt, out, useBytes = TRUE)
  invisible(out)
}

# ------------------------------------------------------------------------------
# CLI guard: only runs under `Rscript tools/write_data_manifest.R`.
# ------------------------------------------------------------------------------
local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (interactive() || !any(grepl("write_data_manifest\\.R$", f))) return(invisible(NULL))
  if (nzchar(Sys.getenv("WNBA_SKIP_MANIFEST_AUTORUN"))) return(invisible(NULL))
  root <- normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE)
  if (file.exists(file.path(root, "config.R"))) {
    setwd(root)
    source("config.R")  # lifecycle assignment (WNBA#250)
  }
  out <- write_data_manifest()
  m <- jsonlite::fromJSON(out, simplifyVector = FALSE)
  cat(sprintf("Wrote %s (%d datasets, schedule_through_date=%s)\n", out, length(m$datasets),
              if (is.null(m$schedule_through_date)) "null" else m$schedule_through_date))
})
