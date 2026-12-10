# ==============================================================================
# tools/build_teams_index.R  (front-office#316, MT-5 of My Teams #308)
#
# Writes web/public/data/teams_index.json: the MLB team list that the shared My
# Teams picker (web/components/fo-shared/TeamPicker.tsx, loadTeamsIndex) reads,
# for this app and for the other three sport apps and the landing page on the
# same origin.
#
#   {"generated_at": "...", "teams": [{"team": "NYY", "name": "New York Yankees",
#                                      "short_name": "Yankees"}, ...]}
#
# WHERE THE VALUES COME FROM - nothing is typed here:
#   * The pipeline's team reference table, get_canonical_mlb_teams() in
#     tools/export_web_data.R. Stage 14 builds projections_season_teams.json
#     (and so every team-page route /mlb/teams/[team]/) from that same table.
#     The function is read out of that file by parsing it, so this producer runs
#     none of the exporter's other code.
#   * team       = the table's `team`: the site abbreviation every published MLB
#                  payload already uses (ARI, ATH, CHW, KC, SD, SF, TB, WSH ...),
#                  i.e. the codes in matchups/week-NN.json, from which
#                  landing_digest.json takes its team codes.
#   * name       = the table's `full_name` ("New York Yankees", "Athletics").
#   * short_name = the table's `team_name` ("Yankees", "Blue Jays").
#   * espn_abbr  = PROPOSED: left out. The pipeline holds no ESPN team
#                  abbreviation for MLB, and the shared loader treats the field
#                  as optional ("where known", front-office#316). Owner decision.
#   Rows are sorted by team. generated_at is this run's time (UTC).
#   Player DNA rows (67 of which have a null team) are never read.
#
# Stops without writing when the table is missing, has an empty or duplicated
# field, does not hold 30 clubs, or (when projections_season_teams.json is on
# disk) does not hold exactly that file's teams, so a bad index is never
# published.
#
# Usage (repo root):
#   Rscript --vanilla tools/build_teams_index.R     # write the file
#   source("tools/build_teams_index.R")             # helpers only, no writes
# Pipeline: run_full_pipeline.R Stage 14a (call_fn run_build_teams_index), and the
# off-season run (schedule_weekly_offseason.ps1 / .bat Step 2c). Needs jsonlite.
# ==============================================================================

TEAMS_INDEX_FILENAME  <- "teams_index.json"
TEAMS_INDEX_SOURCE    <- file.path("tools", "export_web_data.R")
TEAMS_INDEX_SOURCE_FN <- "get_canonical_mlb_teams"
TEAMS_INDEX_N_TEAMS   <- 30L

#' Read get_canonical_mlb_teams() out of tools/export_web_data.R without running
#' anything else in that file, and return its table.
ti_reference_table <- function(source_file = TEAMS_INDEX_SOURCE, fn_name = TEAMS_INDEX_SOURCE_FN) {
  if (!file.exists(source_file)) stop(sprintf("build_teams_index: %s is absent.", source_file))
  exprs <- parse(source_file, keep.source = FALSE)
  hit <- Filter(function(e) {
    is.call(e) && length(e) == 3L && as.character(e[[1]]) %in% c("<-", "=") &&
      identical(as.character(e[[2]]), fn_name)
  }, as.list(exprs))
  if (length(hit) != 1L) stop(sprintf("build_teams_index: %s() not found once in %s.", fn_name, source_file))
  env <- new.env(parent = globalenv())
  eval(hit[[1]], envir = env)
  as.data.frame(get(fn_name, envir = env)(), stringsAsFactors = FALSE)
}

#' Build the index list from the reference table.
#' @param route_teams team codes of projections_season_teams.json, or NULL to skip that check
build_teams_index <- function(ref, now = Sys.time(), route_teams = NULL,
                              n_teams = TEAMS_INDEX_N_TEAMS) {
  need <- c("team", "team_name", "full_name")
  if (!is.data.frame(ref) || !all(need %in% names(ref)))
    stop("build_teams_index: reference table has no team, team_name and full_name columns.")
  t <- ref[, need, drop = FALSE]
  for (k in need) t[[k]] <- trimws(as.character(t[[k]]))
  bad <- Reduce(`|`, lapply(need, function(k) is.na(t[[k]]) | !nzchar(t[[k]])))
  if (any(bad)) stop(sprintf("build_teams_index: %d reference row(s) with an empty field.", sum(bad)))
  if (anyDuplicated(t$team)) stop("build_teams_index: duplicated team in the reference table.")
  if (nrow(t) != n_teams)
    stop(sprintf("build_teams_index: reference table has %d teams, expected %d.", nrow(t), n_teams))
  if (!is.null(route_teams) && !setequal(t$team, route_teams))
    stop(sprintf("build_teams_index: teams differ from projections_season_teams.json (missing: %s; extra: %s).",
                 paste(setdiff(route_teams, t$team), collapse = ","),
                 paste(setdiff(t$team, route_teams), collapse = ",")))
  t <- t[order(t$team), , drop = FALSE]
  rows <- lapply(seq_len(nrow(t)), function(i) list(
    team = t$team[i],
    name = t$full_name[i],
    short_name = t$team_name[i]))
  list(generated_at = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), teams = rows)
}

#' Team codes of a published projections_season_teams.json, or NULL when absent.
ti_route_teams <- function(path) {
  if (!file.exists(path)) return(NULL)
  d <- jsonlite::fromJSON(path, simplifyVector = TRUE)
  if (is.data.frame(d) && "team" %in% names(d)) return(as.character(d$team))
  stop(sprintf("build_teams_index: %s has no team column.", path))
}

ti_write <- function(index, path) {
  txt <- jsonlite::toJSON(index, auto_unbox = TRUE, pretty = TRUE)
  writeLines(txt, path, useBytes = TRUE)
  invisible(path)
}

#' Pipeline entry point (run_full_pipeline.R Stage 14a, right after Stage 14).
run_build_teams_index <- function(data_dir = if (exists("WEB_DATA_DIR")) WEB_DATA_DIR else file.path("web", "public", "data"),
                                  now = Sys.time(), source_file = TEAMS_INDEX_SOURCE) {
  idx <- build_teams_index(ti_reference_table(source_file), now,
                           route_teams = ti_route_teams(file.path(data_dir, "projections_season_teams.json")))
  ti_write(idx, file.path(data_dir, TEAMS_INDEX_FILENAME))
}

local({
  argv <- commandArgs(trailingOnly = FALSE)
  files <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  me <- files[grepl("build_teams_index[.]R$", files)]
  if (!length(me)) return(invisible(NULL))
  root <- normalizePath(dirname(dirname(me[1])), winslash = "/", mustWork = FALSE)
  setwd(root)
  suppressPackageStartupMessages(library(jsonlite))
  data_dir <- file.path("web", "public", "data")
  out <- run_build_teams_index(data_dir = data_dir)
  d <- jsonlite::fromJSON(out, simplifyVector = FALSE)
  cat(sprintf("[INFO] wrote %s: %d teams, generated_at %s\n", out, length(d$teams), d$generated_at))
})
