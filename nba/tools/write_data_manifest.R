# ==============================================================================
# NBA Analytics - web data manifest writer (front-office#102 / front-office#191)
# Path: <repo root>/tools/write_data_manifest.R
#
# Writes web/public/data/data_manifest.json: one sidecar entry per top-level
# web/public/data/*.json payload saying WHEN it was generated, WHICH game date
# its content actually runs through, which builder writes it, how far it may
# trail the schedule before the publish gate (tools/publish_web.R assertion H)
# blocks, and its `lifecycle` (NBA_analytics#235: "live" for every file in
# season; verified by publish_web.R assertion L).
#
# Subdirectory datasets (DM_SUBDIR_SPEC, NBA_analytics#305): the rotation files
# under web/public/data/rotations/ are listed as "rotations/<file>" with builder
# build_rotation_dataset.R and max_lag_days null (never lag-checked).
#
# Usage:
#   Rscript tools/write_data_manifest.R            # writes the manifest
#   source("tools/write_data_manifest.R")          # defines functions only
# NBA_SKIP_STAGE_AUTORUN=1 also suppresses the write when run as a script.
#
# DERIVATION RULES - read from the payload bytes only:
#   through_date  the latest game date the payload's CONTENT carries, via a
#                 per-dataset extractor (DM_COVERAGE) -> through_date_source
#                 "payload:<field path>". Payloads whose content carries no game
#                 date (profiles, indexes, catalogs, cap sheets) get NULL,
#                 through_date_source "not_game_dated" and a coverage_note; the
#                 gate checks those on a time stamp only and labels them
#                 [UNDATED]: generated_at when the payload carries its own stamp,
#                 else the local rebuild record (R/rebuild_record.R,
#                 NBA_analytics#583), because a carried-forward generated_at is
#                 the last CONTENT change. through_date is NEVER derived from generated_at, so
#                 a payload rebuilt today from a stale cache still reads stale.
#   generated_at  the payload's own embedded stamp when it has one
#                 (stamp_source "payload:<field>"). Otherwise content-hash
#                 carry-forward (stamp_source "manifest:content_hash"): if the
#                 previous manifest recorded the same content_sha256 for the
#                 file, its generated_at is carried forward unchanged; otherwise
#                 the file is stamped with this writer run's time. File-system
#                 times and VCS history are never consulted: a checkout rewrites
#                 the former and the latter only moves when bytes change.
#   top-level generated_at changes only when some dataset entry (or the
#   schedule date) changed, so an idle publish produces no manifest diff.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

`%||%` <- function(a, b) if (is.null(a)) b else a

# The Change board sentence names the stats and windows the board shows, from
# R/change_board.R (CB_STAT_DEFS labels, CB_HIDDEN_VIEWS), so it cannot drift from them.
.dm_change_board_description <- function() {
  # Find R/change_board.R from the script's own path (Rscript, or source() of this file) or the
  # working directory, so it works from any directory this file is run or sourced from.
  argv <- commandArgs(FALSE); f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  of <- unlist(lapply(sys.frames(), function(fr) if (exists("ofile", envir = fr, inherits = FALSE)) get("ofile", envir = fr) else NULL))
  pd <- Sys.getenv("PROJECT_DIR")   # set by schedule_daily.bat; tried first when R/change_board.R is there
  roots <- c(if (nzchar(pd) && file.exists(file.path(pd, "R", "change_board.R"))) pd,
             if (length(f)) dirname(dirname(f[1])), if (length(of)) dirname(dirname(of[1])), ".")
  cand <- file.path(roots, "R", "change_board.R"); cand <- cand[file.exists(cand)]
  if (!length(cand)) stop("write_data_manifest.R: cannot find R/change_board.R from the script path or the working directory")
  e <- new.env(); sys.source(cand[1], envir = e)
  w <- e$cb_shown_windows()
  if (!length(w)) stop("write_data_manifest.R: no Change board view is shown (CB_HIDDEN_VIEWS hides all of them); cannot describe the file")
  st <- unique(unlist(lapply(w, e$cb_shown_stats)))
  lab <- tolower(vapply(e$CB_STAT_DEFS[e$CB_STATS[e$CB_STATS %in% st]], `[[`, "", "label"))
  or_list <- function(x) if (length(x) < 2L) paste(x) else paste0(paste(x[-length(x)], collapse = ", "), " or ", x[length(x)])
  sprintf("Players whose %s over their last %s games differ from their own earlier games this season by more than chance usually explains (Change board page).",
          or_list(lab), if (length(w) == 1L) paste(w) else or_list(w))
}

# The manifest describes every dataset, so a fault in the Change board code must not stop it
# (run_full_pipeline.R keeps the board's stage apart for the same reason). On any error the
# entry gets a general sentence and a [WARN] line says why; the other entries are unaffected.
DM_CHANGE_BOARD_FALLBACK <- "Players whose recent games differ from their own earlier games this season by more than chance usually explains (Change board page)."
.dm_change_board_description_safe <- function(describe = .dm_change_board_description) {
  tryCatch(describe(), error = function(e) {
    cat(sprintf("[WARN] write_data_manifest.R: Change board description fell back to the general sentence: %s\n", conditionMessage(e)))
    DM_CHANGE_BOARD_FALLBACK
  })
}

# One plain sentence per dataset: what the file is for and which page reads
# it. Published as each entry's `description`; the site's llms.txt (the guide
# for AI agents, front-office tools/build_llms_txt.mjs) reads it from there.
# Adding a dataset means adding a line here too (tests check every published
# file has one). Keep the wording inside the betting-term policy.
DM_DESCRIPTIONS <- list(
  "cba_cap_sheet.json"               = "Team payrolls, cap space, and salary cap, tax and apron lines (Payroll & Cap page).",
  "clutch_leverage_metrics.json"     = "Player performance in high-pressure, late-game moments (True Clutch Index page).",
  "coaching_metrics.json"            = "Coaching ratings and percentiles by team (Coaching Staffs page).",
  "defensive_metrics.json"           = "Player and team defensive ratings (Defense page).",
  "forecast_ledger.json"             = "Every game's pre-game home win probability with the time it was made, two simple baselines and the result, kept append-only and marked genuine (made before tip-off) or backtest (Four-Model Scoreboard).",
  "landing_digest.json"              = "League summary for the site's landing page: today's and yesterday's games, the model's record and biggest movers.",
  "leader_methodology.json"          = "How the player leaderboards are calculated (leaderboard methodology page).",
  "halftime_comebacks.json"          = "Halftime comeback study: how often teams trailing at halftime win, by deficit, against an expectation, and whether comeback performance is a reliable team trait (Methodology page).",
  "change_board.json"                = .dm_change_board_description_safe(),
  "live_params.json"                 = "Model settings used to compute live in-game win probability.",
  "matchups_slates.json"             = "Games by date with model win probabilities and graded results (Matchups page).",
  "momentum_board.json"              = "Team form and momentum ratings (Momentum Board page).",
  "momentum_methodology.json"        = "How the Momentum Board is calculated.",
  "offseason_draft.json"             = "Draft picks and prospects (Offseason Moves page).",
  "offseason_teams.json"             = "Each team's offseason additions, departures and projected change in wins (Offseason Moves page).",
  "offseason_transactions.json"      = "Offseason trades, signings and releases (Offseason Moves page).",
  "trade_catalog.json"               = "In-season trades, signings and waiver claims, one record per deal.",
  "player_dna_profiles.json"         = "Player skill percentiles and most similar players (Player DNA & Peer Comps page).",
  "player_leaders.json"              = "Season player leaderboards.",
  "player_wpa.json"                  = "Season win probability added per player: offense, defense and on-floor shared parts with neutral values (Players page and player panel).",
  "playoff_series_matchups.json"     = "Playoff series matchups and simulated series outcomes (Playoff Simulator page).",
  "postseason.json"                  = "The real play-in and playoff bracket: each series's state, the model's prediction recorded before Game 1 and the graded result (Postseason page).",
  "projections_diagnostics.json"     = "Forecast accuracy grading against actual results (Diagnostics page).",
  "projections_models_metadata.json" = "Descriptions and settings of the forecast models.",
  "projections_season_players.json"  = "Player season projections (Player Ratings & Projections page).",
  "projections_season_players.standard_scores.json" = "Percentile and z-score metadata for the player season projections (ZS-1 sidecar, front-office#383).",
  "projections_season_teams.json"    = "Team season projections from the season simulation: projected wins, playoff and title chances (Season Standings page).",
  "shots_index.json"                 = "List of players with shot chart data, with shot counts (Shot Charts page).",
  "shots_metadata.json"              = "League shooting averages by court zone and the shot sample's dates (Shot Charts page).",
  "team_crosswalk.json"              = "Team names, abbreviations and IDs used across the data files.",
  "teams_index.json"                 = "Every team's code, full name, short name and ESPN abbreviation, for choosing teams to follow (My Teams).",
  "variant_comparison.json"          = "Side-by-side results of alternative model versions (Model Variants page).",
  "visual_media_index.json"          = "Index of charts and animations (Visual Gallery page).",
  "wpa_methodology.json"             = "How season win probability added is measured: reliability curves, minimums and proposed method choices (Players page)."
)

# Per-dataset specification. Every top-level payload must be listed; a payload
# on disk that is missing here is written with builder "<unregistered>", which
# assertion H rejects - adding a dataset means adding a row.
#
# max_lag_days: allowance (days) between the schedule's latest completed game
# date and the dataset's through_date (or, for not_game_dated datasets, the UTC
# date of generated_at).
#   2  daily pipeline outputs, one missed run of slack (lag 0 when healthy).
#      shots_*: NBA#205's PBP refresh is live and shots_metadata.json's content
#      runs through the schedule date, so no PBP-specific slack is needed.
#   10 projections_season_teams/players: bare arrays with no stamp, so their
#      generated_at is content-hash carry-forward, which only advances when the
#      bytes change - and these change only when inputs move (the committed
#      history shows gaps of up to ~7 days between real changes).
#      Since NBA_analytics#583 the gate ages these by the rebuild record instead.
DM_SPEC <- list(
  "cba_cap_sheet.json"               = list(builder = "build_cba_cap_dataset.R",    max_lag_days = 2L,
    coverage_note = "Cap/payroll snapshot; content carries no game date."),
  "clutch_leverage_metrics.json"     = list(builder = "build_clutch_dataset.R",     max_lag_days = 2L),
  "coaching_metrics.json"            = list(builder = "build_coaching_dataset.R",   max_lag_days = 2L,
    coverage_note = "Per-staff ratings; content carries no game date."),
  "defensive_metrics.json"           = list(builder = "build_defense_dataset.R",    max_lag_days = 2L),
  "forecast_ledger.json"             = list(builder = "build_forecast_ledger.R",    max_lag_days = 2L),
  "change_board.json"                = list(builder = "build_change_board.R",       max_lag_days = 2L,
    coverage_note = "Regular-season games only, so its own through_date stands still in the All-Star break and playoffs; aged by when it was built."),
  "landing_digest.json"              = list(builder = "build_landing_digest.R", max_lag_days = 2L,
    coverage_note = "No final game in the digest's yesterday list (off day or off-season)."),
  "matchups_slates.json"             = list(builder = "build_matchups_dataset.R",   max_lag_days = 2L),
  "momentum_board.json"              = list(builder = "build_momentum_dataset.R",   max_lag_days = 2L),
  "momentum_methodology.json"        = list(builder = "publish_momentum_methodology.R", max_lag_days = 0L,
    static_reason = "Frozen momentum measures study results (study run date and source commit inside the file); copied by tools/publish_momentum_methodology.R only when the study is re-run, never by the daily pipeline."),
  "leader_methodology.json"          = list(builder = "build_leader_methodology.R", max_lag_days = 0L,
    static_reason = "Frozen leader reliability study results plus config.R owner minimums (study run date and source commit inside the file); built by tools/build_leader_methodology.R when the study or minimums change, never by the daily pipeline."),
  "halftime_comebacks.json"          = list(builder = "build_halftime_comebacks.R", max_lag_days = 0L,
    static_reason = "Frozen halftime comeback study results (front-office#380; study run date, source commit and games-through date inside the file); built by tools/build_halftime_comebacks.R when the study is re-run, never by the daily pipeline."),
  "player_leaders.json"              = list(builder = "build_player_leaders.R",     max_lag_days = 2L),
  # Season WPA (front-office#343): rebuilt by the nightly archive workflow and the pipeline.
  "player_wpa.json"                  = list(builder = "build_wpa_dataset.R",        max_lag_days = 2L),
  "wpa_methodology.json"             = list(builder = "build_wpa_dataset.R",        max_lag_days = 2L),
  "live_params.json"                 = list(builder = "export_live_params.R",       max_lag_days = 2L,
    coverage_note = "Model constants from config.R / R/elo.R (NBA_analytics#350); content carries no game date."),
  "team_crosswalk.json"              = list(builder = "export_live_params.R",       max_lag_days = 2L,
    coverage_note = "ESPN <-> pipeline team crosswalk (NBA_analytics#350); content carries no game date."),
  "teams_index.json"                 = list(builder = "export_teams_index.R",       max_lag_days = 2L,
    coverage_note = "My Teams index from team_crosswalk.json (front-office#313); content carries no game date."),
  "visual_media_index.json"          = list(builder = "export_visual_media_index.R", max_lag_days = 2L,
    coverage_note = "Media inventory (per-item build stamps); content carries no game date."),
  "player_dna_profiles.json"         = list(builder = "build_player_dna_dataset.R", max_lag_days = 2L),
  "playoff_series_matchups.json"     = list(builder = "playoff_simulator.R",        max_lag_days = 2L,
    coverage_note = "Series simulation catalog; content carries no game date."),
  "postseason.json"                  = list(builder = "export_postseason.R",        max_lag_days = 2L,
    coverage_note = "No play-in or playoff game is final yet."),
  "projections_diagnostics.json"     = list(builder = "accuracy_governance.R",      max_lag_days = 2L,
    coverage_note = "Aggregate accuracy metrics (resolved-game counts, no per-game dates); exposing a coverage date needs a builder change."),
  "variant_comparison.json"          = list(builder = "accuracy_governance.R",      max_lag_days = 2L,
    coverage_note = "Per-variant component-signal grading on resolved pre-game games; calendar month labels only, no per-game dates."),
  "projections_models_metadata.json" = list(builder = "season_simulator.R",         max_lag_days = 2L,
    coverage_note = "Model metadata catalog; content carries no game date."),
  "projections_season_players.json"  = list(builder = "season_simulator.R",         max_lag_days = 10L,
    coverage_note = "Season-long player projections; content carries no game date or stamp."),
  "projections_season_players.standard_scores.json" = list(builder = "season_simulator.R", max_lag_days = 10L,
    coverage_note = "Standard-scores metadata for the season-long player projections; content carries no game date or stamp."),
  "projections_season_teams.json"    = list(builder = "season_simulator.R",         max_lag_days = 10L,
    coverage_note = "Season-long team projections; content carries no game date or stamp."),
  "shots_index.json"                 = list(builder = "build_shot_chart_dataset.R", max_lag_days = 2L,
    coverage_note = "Player shot index (counts only); content carries no game date. Coverage lives in shots_metadata.json."),
  "shots_metadata.json"              = list(builder = "build_shot_chart_dataset.R", max_lag_days = 2L),
  "offseason_draft.json"             = list(builder = "build_offseason_dataset.R",  max_lag_days = 0L,
    static_reason = "Static 2026 off-season draft snapshot (labeled in the UI per NBA#193); not refreshed in-season."),
  "offseason_teams.json"             = list(builder = "build_offseason_dataset.R",  max_lag_days = 0L,
    static_reason = "2026 off-season team-moves snapshot (labeled in the UI per NBA#193): the move set is frozen; only its baseline wins are re-derived per run, so it carries no game-date coverage."),
  "offseason_transactions.json"      = list(builder = "build_offseason_dataset.R",  max_lag_days = 0L,
    static_reason = "Hand-curated 2026 off-season transaction catalog; an input to build_offseason_dataset.R, not a per-run output."),
  "trade_catalog.json"               = list(builder = "validate_trade_catalog.R",   max_lag_days = 0L,
    static_reason = "Hand-committed in-season move catalog, changed only when a move is recorded; checked by tools/validate_trade_catalog.R, not a per-run output.")
)

# Subdirectory datasets (NBA_analytics#305). Each subdirectory of the data dir
# listed here is scanned for files matching `pattern`; each match gets an entry
# keyed "<subdir>/<file>" (e.g. "rotations/nyk_cards.json"). Rotation files are
# never lag-checked: the rotation stage keeps a team's last good files when it
# fails, and the publish gate must not block on that, so max_lag_days is NULL
# (lag_checked = FALSE). Assertion H checks top-level payloads only; the gate's
# assertion R validates the rotation files. through_date is the latest
# games[].game_date for stints and map files; cards, estimates, index and
# league_estimates carry no game date (not_game_dated).
.dm_games_date <- function(j) {
  d <- vapply(j$games %||% list(), function(g)
    if (is.null(g$game_date)) NA_character_ else as.character(g$game_date), character(1))
  d <- d[!is.na(d)]
  list(date = if (length(d)) as.character(max(as.Date(d))) else NA_character_, source = "payload:games[].game_date")
}
DM_SUBDIR_SPEC <- list(
  "rotations" = list(
    pattern = "^([a-z]{3}_(stints_[0-9]{4}-[0-9]{2}|cards|estimates|map)|index|league_estimates)[.]json$",
    builder = "build_rotation_dataset.R", lag_checked = FALSE,
    coverage = function(f) if (grepl("_(stints_[0-9]{4}-[0-9]{2}|map)[.]json$", f)) .dm_games_date else NULL,
    coverage_note = "Rotation file (NBA#305): not lag-checked; a failed rotation stage keeps the last good files.",
    description = "Per-team rotation files: player minutes, lineups and stints (Rotations pages). Start from index.json.")
)

# Coverage extractors: filename -> function(parsed payload) -> list(date, source).
# Each field was chosen by inspecting the committed payload.
.dm_date_field <- function(field) function(j) {
  v <- if (is.list(j) && !is.null(names(j))) j[[field]] else NULL
  list(date = if (is.null(v)) NA_character_ else as.character(v), source = paste0("payload:", field))
}
DM_COVERAGE <- list(
  "clutch_leverage_metrics.json" = .dm_date_field("throughDate"),
  "defensive_metrics.json"       = .dm_date_field("throughDate"),
  "player_dna_profiles.json"     = .dm_date_field("throughDate"),
  "shots_metadata.json"          = .dm_date_field("through_date"),
  "momentum_board.json"          = .dm_date_field("through_date"),
  "player_leaders.json"          = .dm_date_field("through_date"),
  "player_wpa.json"              = .dm_date_field("through_date"),
  "wpa_methodology.json"         = .dm_date_field("through_date"),
  "landing_digest.json" = function(j) {
    # Latest FINAL game in yesterday[]: never generated_at or slate_date.
    d <- vapply(j$yesterday %||% list(), function(g)
      if (isTRUE(g$final) && !is.null(g$game_date)) as.character(g$game_date) else NA_character_, character(1))
    d <- d[!is.na(d)]
    list(date = if (length(d)) as.character(max(as.Date(d))) else NA_character_,
         source = "payload:yesterday[final].game_date")
  },
  "forecast_ledger.json" = function(j) {
    # Latest game date with a final result in the ledger.
    d <- vapply(j$rows %||% list(), function(r)
      if (is.logical(r$home_won) && length(r$home_won) == 1L && !is.na(r$home_won)) as.character(r$game_date) else NA_character_,
      character(1))
    d <- d[!is.na(d)]
    list(date = if (length(d)) as.character(max(as.Date(d))) else NA_character_,
         source = "payload:rows[home_won].game_date")
  },
  "postseason.json" = function(j) {
    # Latest final play-in or playoff game.
    games <- c(j$play_in$games %||% list(), unlist(lapply(j$rounds %||% list(), function(r)
      unlist(lapply(r$series %||% list(), function(s) s$games %||% list()), recursive = FALSE)), recursive = FALSE))
    d <- vapply(games, function(g)
      if (identical(g$state, "final") && !is.null(g$game_date)) as.character(g$game_date) else NA_character_, character(1))
    d <- d[!is.na(d)]
    list(date = if (length(d)) as.character(max(as.Date(d))) else NA_character_,
         source = "payload:play_in.games[final] + rounds[].series[].games[final].game_date")
  },
  "matchups_slates.json" = function(j) {
    d <- vapply(j$matchups %||% list(), function(m)
      if (isTRUE(m$is_completed)) as.character(m$game_date) else NA_character_, character(1))
    d <- d[!is.na(d)]
    list(date = if (length(d)) as.character(max(as.Date(d))) else NA_character_,
         source = "payload:matchups[is_completed].game_date")
  }
)

DM_SOURCE_SEASON <- "2026-27"
DM_FILE_NAME <- "data_manifest.json"
DM_LIFECYCLE_FIELDS <- c("season", "final_through_date", "frozen_sha256", "frozen_at")

# Lifecycle helper (NBA_analytics#235). Uses config.R's nba_data_lifecycle()
# when loaded; otherwise assigns "live" to every top-level file in season.
.dm_default_lifecycle_fn <- function() {
  if (exists("nba_data_lifecycle", mode = "function")) {
    get("nba_data_lifecycle", mode = "function")
  } else {
    function(files) {
      files <- basename(files)
      out <- lapply(files, function(f) list(lifecycle = "live"))
      names(out) <- files
      out
    }
  }
}

.dm_utc <- function(x) format(as.POSIXct(x), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

.dm_parse_stamp <- function(val) {
  if (is.null(val) || !length(val) || is.na(val[1]) || !nzchar(val[1])) return(NA)
  v <- sub(" ", "T", as.character(val[1]), fixed = TRUE)
  if (grepl("Z$", v)) as.POSIXct(sub("Z$", "", v), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC")
  else as.POSIXct(v, format = "%Y-%m-%dT%H:%M:%S", tz = "")   # no suffix = pipeline-local time
}

# Embedded stamp: top-level keys first, then metadata.generated_at, then a
# stamp carried by the elements of a top-level array (coaching_metrics.json:
# [].provenance.generatedAt, local time; the latest is used).
.dm_embedded_stamp <- function(j) {
  if (is.list(j) && !is.null(names(j))) {
    for (k in c("generated_at", "generatedAt", "updated_at", "lastPublished")) {
      t <- .dm_parse_stamp(j[[k]])
      if (!is.na(t)) return(list(time = t, source = paste0("payload:", k)))
    }
    t <- .dm_parse_stamp(j$metadata$generated_at)
    if (!is.na(t)) return(list(time = t, source = "payload:metadata.generated_at"))
  } else if (is.list(j) && length(j)) {
    paths <- list(c("generated_at"), c("generatedAt"), c("provenance", "generatedAt"))
    for (p in paths) {
      v <- unique(unlist(lapply(j, function(e) {
        for (k in p) { if (!is.list(e)) return(NULL); e <- e[[k]] }
        e
      })))
      if (length(v) >= 1L) {
        t <- .dm_parse_stamp(max(v))
        if (!is.na(t)) return(list(time = t, source = paste0("payload:[].", paste(p, collapse = "."))))
      }
    }
  }
  NULL
}

# Latest date on which a (non-TBD) game in the schedule cache is completed.
# NA when the cache is absent/unreadable or carries no completion column.
dm_latest_completed_schedule_date <- function(schedule_path) {
  if (is.null(schedule_path) || !length(schedule_path) || is.na(schedule_path) ||
      !file.exists(schedule_path)) return(as.Date(NA))
  s <- tryCatch(as.data.frame(readRDS(schedule_path)), error = function(e) NULL)
  if (is.null(s) || !nrow(s) || !"game_date" %in% names(s)) return(as.Date(NA))
  done <- if ("status_type_completed" %in% names(s)) as.logical(s$status_type_completed)
          else if ("status_type_state" %in% names(s)) s$status_type_state == "post"
          else return(as.Date(NA))
  if (all(c("home_short_display_name", "away_short_display_name") %in% names(s))) {
    tbd <- s$home_short_display_name == "TBD" | s$away_short_display_name == "TBD"
    done <- done & !(tbd %in% TRUE)
  }
  gd <- as.Date(as.character(s$game_date))[done %in% TRUE]
  gd <- gd[!is.na(gd)]
  if (!length(gd)) as.Date(NA) else max(gd)
}

.dm_entry <- function(path, spec, prev_entry, now, lc = NULL) {
  f <- basename(path)
  sha <- unname(as.character(tools::sha256sum(path)))
  j <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)

  st <- if (!is.null(j)) .dm_embedded_stamp(j) else NULL
  if (!is.null(st)) {
    gen <- .dm_utc(st$time); stamp_source <- st$source
  } else {
    stamp_source <- "manifest:content_hash"
    gen <- if (!is.null(prev_entry) && identical(prev_entry$content_sha256, sha) &&
               !is.null(prev_entry$generated_at)) prev_entry$generated_at else .dm_utc(now)
  }

  static <- !is.null(spec$static_reason)
  through <- NA_character_; through_source <- "not_game_dated"
  note <- spec$coverage_note %||% NULL
  ext <- if (is.function(spec$coverage)) spec$coverage(f) else DM_COVERAGE[[f]]
  if (static) {
    through_source <- "static"; note <- NULL
  } else if (!is.null(ext) && !is.null(j)) {
    r <- ext(j)
    if (!is.na(r$date) && !is.na(as.Date(r$date, optional = TRUE))) {
      through <- format(as.Date(r$date)); through_source <- r$source; note <- NULL
    } else {
      note <- sprintf("extractor %s found no game date in the payload", r$source)
    }
  } else if (is.null(note)) {
    note <- "no coverage extractor registered; content treated as not game-dated"
  }

  entry <- list(
    description         = spec$description %||% DM_DESCRIPTIONS[[f]],
    generated_at        = gen,
    through_date        = if (is.na(through)) NULL else through,
    through_date_source = through_source,
    stamp_source        = stamp_source,
    content_sha256      = sha,
    coverage_note       = note,
    source_season       = DM_SOURCE_SEASON,
    builder             = spec$builder %||% "<unregistered>",
    max_lag_days        = if (isFALSE(spec$lag_checked)) NULL else as.integer(spec$max_lag_days %||% 0L),
    static              = static,
    static_reason       = spec$static_reason %||% NULL
  )
  if (!is.null(lc) && !is.null(lc$lifecycle)) {
    entry$lifecycle <- lc$lifecycle
    if (identical(lc$lifecycle, "season_final")) {
      for (k in DM_LIFECYCLE_FIELDS) if (!is.null(lc[[k]])) entry[[k]] <- lc[[k]]
    }
  }
  entry
}

.dm_read_prev <- function(prev_path) {
  if (is.null(prev_path) || !file.exists(prev_path)) return(NULL)
  tryCatch(jsonlite::fromJSON(prev_path, simplifyVector = FALSE), error = function(e) NULL)
}

build_data_manifest <- function(data_dir = file.path("web", "public", "data"),
                                schedule_path = NULL,
                                now = Sys.time(),
                                prev_manifest = .dm_read_prev(file.path(data_dir, DM_FILE_NAME)),
                                lifecycle_fn = .dm_default_lifecycle_fn()) {
  files <- setdiff(sort(list.files(data_dir, pattern = "\\.json$")), DM_FILE_NAME)
  lifecycles <- if (is.function(lifecycle_fn)) lifecycle_fn(files) else list()
  datasets <- list()
  for (f in files) {
    datasets[[f]] <- .dm_entry(file.path(data_dir, f), DM_SPEC[[f]] %||% list(),
                               prev_manifest$datasets[[f]], now,
                               lc = lifecycles[[f]])
  }
  for (sub in names(DM_SUBDIR_SPEC)) {
    sd <- file.path(data_dir, sub)
    if (!dir.exists(sd)) next
    spec <- DM_SUBDIR_SPEC[[sub]]
    sfiles <- sort(list.files(sd, pattern = spec$pattern))
    slc <- if (is.function(lifecycle_fn) && length(sfiles)) lifecycle_fn(sfiles) else list()
    for (f in sfiles) {
      key <- paste0(sub, "/", f)
      datasets[[key]] <- .dm_entry(file.path(sd, f), spec, prev_manifest$datasets[[key]], now,
                                   lc = slc[[f]])
    }
  }
  sched <- dm_latest_completed_schedule_date(schedule_path)
  if (is.na(sched) && !is.null(datasets[["matchups_slates.json"]]$through_date)) {
    # No schedule cache (offline checkout): the latest graded game in the
    # published slate's content is the best committed evidence of coverage.
    sched <- as.Date(datasets[["matchups_slates.json"]]$through_date)
  }
  sched_chr <- if (is.na(sched)) NULL else format(sched)

  # Round-trip through JSON so the comparison sees exactly what would be written.
  norm <- function(x) jsonlite::fromJSON(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null"),
                                         simplifyVector = FALSE)
  unchanged <- !is.null(prev_manifest) && !is.null(prev_manifest$generated_at) &&
    identical(norm(datasets), norm(prev_manifest$datasets)) &&
    identical(sched_chr, prev_manifest$schedule_through_date)
  list(schema_version = 1L, sport = "nba",
       generated_at = if (unchanged) prev_manifest$generated_at else .dm_utc(now),
       schedule_through_date = sched_chr,
       datasets = datasets)
}

write_data_manifest <- function(data_dir = file.path("web", "public", "data"), ...) {
  m <- build_data_manifest(data_dir = data_dir, ...)
  out <- file.path(data_dir, DM_FILE_NAME)
  txt <- jsonlite::toJSON(m, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
  writeLines(txt, out, useBytes = TRUE)
  invisible(out)
}

local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (!any(grepl("write_data_manifest\\.R$", f))) return(invisible(NULL))
  if (nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN", ""))) return(invisible(NULL))
  root <- normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE)
  setwd(root)
  sched <- NULL
  lc_fn <- NULL
  if (file.exists("config.R")) {
    env <- new.env()
    ok <- tryCatch({ sys.source("config.R", envir = env); TRUE }, error = function(e) FALSE)
    if (ok && exists("CACHE_MATCHUPS_SCHEDULE", envir = env))
      sched <- env$CACHE_MATCHUPS_SCHEDULE(env$MATCHUPS_HOOPR_SEASON)
    if (ok && exists("nba_data_lifecycle", envir = env))
      lc_fn <- env$nba_data_lifecycle
  }
  out <- if (is.function(lc_fn)) {
    write_data_manifest(schedule_path = sched, lifecycle_fn = lc_fn)
  } else {
    write_data_manifest(schedule_path = sched)
  }
  message(sprintf(">>> write_data_manifest: wrote %s", out))
})
