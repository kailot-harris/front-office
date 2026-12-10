# ==============================================================================
# tools/export_teams_index.R - My Teams index (front-office#313, MT-2)
#
# Writes web/public/data/teams_index.json, the list the shared My Teams picker
# (web/components/fo-shared/TeamPicker.tsx, loadTeamsIndex) reads from every
# sport app:
#
#   {"generated_at": "...", "sport": "nba", "source": "...", "team_count": 30,
#    "teams": [{"team": "ATL", "name": "Atlanta Hawks", "short_name": "Hawks",
#               "espn_abbr": "ATL"}, ...]}
#
# Derived from the published team_crosswalk.json (team, espn_abbr,
# short_display_name -> short_name) plus config.R NBA_TEAM_FULL_NAMES (name).
# generated_at is the crosswalk's own stamp, so the file only changes when the
# crosswalk does. `team` is the pipeline code every other payload uses
# (landing_digest.json, team pages /teams/<TEAM>).
#
# Usage:
#   Rscript tools/export_teams_index.R          # writes the file
#   source("tools/export_teams_index.R")        # defines functions only
# run_full_pipeline.R runs it as a stage right after tools/export_live_params.R
# (call_fn = "run_export_teams_index"). NBA_SKIP_STAGE_AUTORUN=1 also
# suppresses the write when run as a script.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

TEAMS_INDEX_FIELDS <- c("team", "name", "short_name", "espn_abbr")

# crosswalk: parsed team_crosswalk.json (list with generated_at and teams[]).
# full_names: named character vector, team code -> full name.
build_teams_index <- function(crosswalk, full_names) {
  rows <- crosswalk$teams
  if (!is.list(rows) || !length(rows)) stop("teams index: crosswalk has no teams", call. = FALSE)
  codes <- vapply(rows, function(r) as.character(r$team %||% NA_character_), character(1))
  if (any(is.na(codes) | !nzchar(codes))) stop("teams index: crosswalk row without a team code", call. = FALSE)
  if (anyDuplicated(codes)) stop(sprintf("teams index: duplicate team(s) %s",
                                         paste(unique(codes[duplicated(codes)]), collapse = ", ")), call. = FALSE)
  missing <- setdiff(codes, names(full_names))
  if (length(missing)) stop(sprintf("teams index: no full name for %s", paste(missing, collapse = ", ")), call. = FALSE)
  extra <- setdiff(names(full_names), codes)
  if (length(extra)) stop(sprintf("teams index: full name for unknown team(s) %s", paste(extra, collapse = ", ")), call. = FALSE)
  stamp <- crosswalk$generated_at
  if (is.null(stamp) || !nzchar(stamp)) stop("teams index: crosswalk has no generated_at", call. = FALSE)

  ord <- order(codes)
  teams <- lapply(rows[ord], function(r) {
    out <- list(team = r$team, name = unname(full_names[[r$team]]),
                short_name = r$short_display_name, espn_abbr = r$espn_abbr)
    for (f in TEAMS_INDEX_FIELDS) {
      if (is.null(out[[f]]) || !nzchar(out[[f]])) stop(sprintf("teams index: %s has no %s", r$team, f), call. = FALSE)
    }
    out
  })
  list(
    generated_at = stamp,
    sport        = "nba",
    source       = "team_crosswalk.json (team, espn_abbr, short_display_name); config.R NBA_TEAM_FULL_NAMES (name)",
    team_count   = length(teams),
    teams        = teams
  )
}

`%||%` <- function(a, b) if (is.null(a)) b else a

.ti_json_text <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, pretty = TRUE,
                                                           null = "null", na = "null", digits = NA))

run_export_teams_index <- function(root = ".") {
  env <- new.env(parent = globalenv())
  sys.source(file.path(root, "config.R"), envir = env)
  cw_path <- get("WEB_JSON_TEAM_CROSSWALK", envir = env)
  out_path <- get("WEB_JSON_TEAMS_INDEX", envir = env)
  if (!file.exists(cw_path)) stop(sprintf("teams index: %s not found", cw_path), call. = FALSE)
  cw <- jsonlite::fromJSON(cw_path, simplifyVector = FALSE)
  idx <- build_teams_index(cw, get("NBA_TEAM_FULL_NAMES", envir = env))
  writeLines(.ti_json_text(idx), out_path, useBytes = TRUE)
  message(sprintf(">>> export_teams_index: wrote %s (%d teams)", out_path, idx$team_count))
  invisible(out_path)
}

local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (!any(grepl("export_teams_index\\.R$", f))) return(invisible(NULL))
  if (nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN", ""))) return(invisible(NULL))
  setwd(normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE))
  run_export_teams_index()
})
