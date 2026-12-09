# ==============================================================================
# tools/build_teams_index.R  (front-office#314, MT-3 of My Teams #308)
#
# Writes web/public/data/teams_index.json: the NFL team list the shared My Teams
# picker (web/components/fo-shared/TeamPicker.tsx, loadTeamsIndex) reads, for this
# app and for the other three sport apps and the landing page on the same origin.
#
#   {"generated_at": "...", "teams": [{"team": "KC", "name": "Kansas City Chiefs",
#                                      "short_name": "Chiefs", "espn_abbr": "KC"}, ...]}
#
# WHERE THE VALUES COME FROM - nothing is typed here:
#   * Every row is read from the published web/public/data/nfl_team_crosswalk.json
#     (export_live_params.R, Stage 14.0b), which is itself config.R's
#     NFL_ESPN_TEAM_CROSSWALK joined to NFL_TEAMS.
#   * team       = crosswalk nflverse_abbr, the abbreviation every other NFL payload
#                  (standings, matchups, landing_digest.json movers) and the team-page
#                  route /nfl/teams/[team]/ already use (LA, not LAR; WAS, not WSH).
#   * name       = crosswalk team_name (config.R NFL_TEAMS).
#   * short_name = the last word of team_name ("Kansas City Chiefs" -> "Chiefs",
#                  "San Francisco 49ers" -> "49ers"). Every current NFL club name ends
#                  in its nickname, so this is a derivation, not a lookup table.
#   * espn_abbr  = crosswalk espn_abbr.
#   Rows are sorted by team. generated_at is this run's time (UTC).
#
# Stops without writing when the crosswalk is absent, has a missing field, or does
# not hold exactly the NFL_TEAMS clubs (when config.R is loaded), so a bad file is
# never published.
#
# Usage:
#   Rscript tools/build_teams_index.R          # write the file
#   source("tools/build_teams_index.R")        # helpers only, no writes
# Needs jsonlite only.
# ==============================================================================

TEAMS_INDEX_FILENAME     <- "teams_index.json"
TEAMS_INDEX_CROSSWALK    <- "nfl_team_crosswalk.json"

#' Nickname: the last word of a club's full name.
ti_short_name <- function(name) {
  vapply(strsplit(trimws(as.character(name)), "[[:space:]]+"), function(w) w[length(w)], "")
}

#' Build the index list from a parsed crosswalk (jsonlite::fromJSON(simplifyVector = TRUE)).
build_teams_index <- function(crosswalk, now = Sys.time(),
                              expected_teams = if (exists("NFL_TEAMS")) names(NFL_TEAMS) else NULL) {
  t <- crosswalk$teams
  need <- c("nflverse_abbr", "espn_abbr", "team_name")
  if (!is.data.frame(t) || !all(need %in% names(t)))
    stop("build_teams_index: crosswalk has no teams table with nflverse_abbr, espn_abbr and team_name.")
  t <- t[, need, drop = FALSE]
  bad <- !nzchar(trimws(t$nflverse_abbr)) | !nzchar(trimws(t$team_name)) | !nzchar(trimws(t$espn_abbr)) |
    is.na(t$nflverse_abbr) | is.na(t$team_name) | is.na(t$espn_abbr)
  if (any(bad)) stop(sprintf("build_teams_index: %d crosswalk row(s) with an empty field.", sum(bad)))
  if (anyDuplicated(t$nflverse_abbr)) stop("build_teams_index: duplicated team in the crosswalk.")
  if (!is.null(expected_teams) && !setequal(t$nflverse_abbr, expected_teams))
    stop(sprintf("build_teams_index: crosswalk teams differ from NFL_TEAMS (missing: %s; extra: %s).",
                 paste(setdiff(expected_teams, t$nflverse_abbr), collapse = ","),
                 paste(setdiff(t$nflverse_abbr, expected_teams), collapse = ",")))
  t <- t[order(t$nflverse_abbr), , drop = FALSE]
  rows <- lapply(seq_len(nrow(t)), function(i) list(
    team = t$nflverse_abbr[i],
    name = t$team_name[i],
    short_name = ti_short_name(t$team_name[i]),
    espn_abbr = t$espn_abbr[i]))
  list(generated_at = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), teams = rows)
}

ti_write <- function(index, path) {
  txt <- jsonlite::toJSON(index, auto_unbox = TRUE, pretty = TRUE)
  writeLines(txt, path, useBytes = TRUE)
  invisible(path)
}

#' Pipeline entry point (run_full_pipeline.R Stage 14.0b2, right after export_live_params.R).
run_build_teams_index <- function(data_dir = if (exists("WEB_DATA_DIR")) WEB_DATA_DIR else file.path("web", "public", "data"),
                                  now = Sys.time()) {
  cp <- file.path(data_dir, TEAMS_INDEX_CROSSWALK)
  if (!file.exists(cp)) stop(sprintf("build_teams_index: %s is absent - run export_live_params.R first.", cp))
  cw <- jsonlite::fromJSON(cp, simplifyVector = TRUE)
  out <- file.path(data_dir, TEAMS_INDEX_FILENAME)
  ti_write(build_teams_index(cw, now), out)
}

local({
  argv <- commandArgs(trailingOnly = FALSE)
  files <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (!any(grepl("build_teams_index[.]R$", files))) return(invisible(NULL))
  root <- normalizePath(dirname(dirname(files[grepl("build_teams_index[.]R$", files)][1])),
                        winslash = "/", mustWork = FALSE)
  setwd(root)
  suppressPackageStartupMessages(library(jsonlite))
  if (file.exists("config.R")) source("config.R")
  out <- run_build_teams_index()
  d <- jsonlite::fromJSON(out, simplifyVector = FALSE)
  cat(sprintf("wrote %s: %d teams, generated_at %s\n", out, length(d$teams), d$generated_at))
})
