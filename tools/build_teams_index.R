# ==============================================================================
# WNBA Analytics - teams_index.json writer (team crosswalk for My Teams)
# Path: <repo root>/tools/build_teams_index.R
#
# Refs kailot-harris/front-office#315 (MT-4) and #312 (MT-1, the shared My Teams
# code that reads this file through loadTeamsIndex()/parseTeamsIndex()).
#
# Writes web/public/data/teams_index.json:
#   { "generated_at": "...", "teams": [
#       { "team": "LV", "name": "Las Vegas Aces", "short_name": "Aces", "espn_abbr": "LV" }, ... ] }
#
# Sources (nothing is typed by hand here):
#   * team, name   config.R's WNBA_TEAMS, the repo's single source of truth for
#                  franchise abbreviations and names (expansion teams included).
#                  The same abbreviations key matchups_slates.json and therefore
#                  landing_digest.json (home / away / movers team).
#   * short_name   the last word of the full name: the nickname, the same rule
#                  prediction_accuracy_logger.R uses to match box_scores_cache.rds's
#                  team_short_display_name ("Las Vegas Aces" -> "Aces").
#   * espn_abbr    ESPN's own `abbreviation` for the team, as sync_rosters.R stored
#                  it in cache/active_rosters_cache.rds (team_abbreviation, next to
#                  the canonical team_name). Left out for a team the cache does not
#                  list, or for every team when the cache is absent (offline CI).
#
# Live all year (config.R WEB_DATA_FILES and WEB_DATA_FILES_OFFSEASON, like the
# forecast ledger), so every run restamps generated_at.
#
# Usage:
#   Rscript tools/build_teams_index.R      # writes the file
#   source("tools/build_teams_index.R")    # functions only (pipeline call_fn)
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

if (!exists("log_info", mode = "function")) source("logging_utils.R")
if (!exists("WNBA_TEAMS")) source("config.R")
# Atomic writes (WNBA_analytics#385); config.R loads them, this covers a caller
# that defined WNBA_TEAMS without it.
if (!exists("write_json_atomic", mode = "function")) source(file.path("R", "atomic_write.R"))

TI_OUT_PATH     <- if (exists("WEB_JSON_TEAMS_INDEX")) WEB_JSON_TEAMS_INDEX else
  file.path("web", "public", "data", "teams_index.json")
TI_ROSTERS_PATH <- file.path(CACHE_DIR, "active_rosters_cache.rds")

.ti_utc_now <- function(now = Sys.time()) format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

#' Nickname from a full team name: its last word.
ti_short_name <- function(full_name) sub("^.*[[:space:]]", "", trimws(full_name))

#' ESPN abbreviation per canonical team name, from the active-rosters cache rows
#' (columns team_abbreviation, team_name). Returns a named character vector
#' (names = full team names); empty when the rows are missing or malformed.
ti_espn_abbr_lookup <- function(rosters) {
  empty <- setNames(character(0), character(0))
  if (is.null(rosters)) return(empty)
  rosters <- tryCatch(as.data.frame(rosters, stringsAsFactors = FALSE), error = function(e) NULL)
  if (is.null(rosters) || !all(c("team_abbreviation", "team_name") %in% names(rosters))) return(empty)
  ab <- as.character(rosters$team_abbreviation)
  nm <- as.character(rosters$team_name)
  keep <- !is.na(ab) & nzchar(trimws(ab)) & !is.na(nm) & nzchar(trimws(nm))
  ab <- trimws(ab[keep]); nm <- trimws(nm[keep])
  first <- !duplicated(nm)
  setNames(ab[first], nm[first])
}

#' Build the payload (pure: no file I/O).
#' @param teams named character vector, abbreviation -> full name (config.R WNBA_TEAMS).
#' @param espn named character vector from ti_espn_abbr_lookup().
build_teams_index <- function(teams = WNBA_TEAMS, espn = ti_espn_abbr_lookup(NULL), now = Sys.time()) {
  abbr <- names(teams)
  if (is.null(abbr) || any(is.na(abbr) | !nzchar(abbr)) || anyDuplicated(abbr)) {
    stop("build_teams_index(): team abbreviations must be named, non-empty and unique")
  }
  rows <- lapply(seq_along(teams), function(i) {
    name <- unname(as.character(teams[[i]]))
    row <- list(team = abbr[[i]], name = name, short_name = ti_short_name(name))
    e <- unname(espn[name])
    if (length(e) == 1 && !is.na(e) && nzchar(e)) row$espn_abbr <- e
    row
  })
  list(generated_at = .ti_utc_now(now), teams = rows)
}

#' Write the payload as pretty JSON through the shared atomic writer
#' (R/atomic_write.R, WNBA_analytics#385): temp file beside the target, close
#' warnings are errors, the JSON must read back, checked rename.
write_teams_index <- function(payload, path = TI_OUT_PATH) {
  write_json_atomic(payload, path, pretty = TRUE, auto_unbox = TRUE, null = "null", digits = NA)
  invisible(path)
}

#' Pipeline entry point (call_fn): read the roster cache if present, write the file.
run_teams_index <- function(out_path = TI_OUT_PATH, rosters_path = TI_ROSTERS_PATH, now = Sys.time()) {
  rosters <- NULL
  if (file.exists(rosters_path)) {
    rosters <- tryCatch(readRDS(rosters_path), error = function(e) {
      log_warn(sprintf("teams_index: %s unreadable (%s); espn_abbr left out", rosters_path, conditionMessage(e)))
      NULL
    })
  } else {
    log_warn(sprintf("teams_index: %s missing; espn_abbr left out", rosters_path))
  }
  payload <- build_teams_index(WNBA_TEAMS, ti_espn_abbr_lookup(rosters), now)
  write_teams_index(payload, out_path)
  n_espn <- sum(vapply(payload$teams, function(r) !is.null(r$espn_abbr), logical(1)))
  log_info(sprintf("teams_index: %d teams (%d with espn_abbr) -> %s", length(payload$teams), n_espn, out_path))
  invisible(payload)
}

# Self-run only as a top-level Rscript. run_stage() source()s inside a function
# (sys.nframe() > 0), so the pipeline registers this with call_fn and it runs once.
if (!interactive() && sys.nframe() == 0) {
  run_teams_index()
}
