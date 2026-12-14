# ==============================================================================
# build_rotation_dataset.R
# NBA_analytics#305 (R6), part of the rotation analysis epic #294.
#
#   run_rotation_dataset()   the daily rotation stage (run_full_pipeline.R)
#
# Writes every team's rotation files (docs/rotations_contract.md) under
# web/public/data/rotations/:
#   * current season (CURRENT_SEASON) only, every run, per team: stints (R2,
#     export_rotation_stints), cards (R3 models + R5 selection,
#     export_rotation_cards, ROTATION_BOOTSTRAP_N refits), estimates (every
#     tested pairing per minutes option, export_rotation_estimates in
#     build_rotation_estimates.R) and map (export_rotation_map);
#   * league_estimates.json (export_rotation_league_estimates in
#     build_rotation_league_estimates.R) and index.json, every run.
# Teams are ROTATION_PILOT_TEAMS: all 30 teams, the ones with live rotation pages.
#
# STALE SEASONS
# -------------
# After a team's current-season files are swapped in, any published
# <team>_stints_<YYYY-YY>.json of that team whose season is not the current
# one is deleted (exactly that file-name pattern, that team only), and each
# deletion is logged as ">>> [ROTATION] <TEAM>: deleted <file>". A team whose
# current-season publish failed keeps every old file, stale seasons included.
# The index is built afterwards, so its `seasons` lists only the seasons that
# still have stint files.
#
# ATOMIC, PER TEAM
# ----------------
# Each team is built into its own temporary directory and checked there with
# validate_rotation_files() (rotation_file_checks.R, the same check the
# publish gate runs). Only a team whose every file was built and passed
# replaces its published files, and the swap itself is all-or-nothing: each
# new file is first copied into the published directory under a hidden
# temporary name, then every old file is moved aside and every new one moved
# into place; if any move fails, the old files are moved back. A team that
# fails at any step keeps all of its old files and the other teams still
# update. The index is built and checked the same way. Nothing partial is
# left in the published directory (hidden temporary names start with a dot,
# which no reader, validator or manifest listing reads, and are removed).
#
# SHRINK GUARD
# ------------
# A build can pass validation and still be nearly empty (when the exporter
# excludes most games). Before a team's files are replaced, its new stints file
# is compared with the published one of the same season: the team is HELD (all
# of its files kept) when the new file has fewer games, or when the export
# excluded more than half of the team's played games. With no published stints
# file for this season nothing is held. A hold is reported like a failure, and
# one summary line lists every held team with its counts.
#
# ISOLATION
# ---------
# run_rotation_dataset() never throws. Every failure (inputs that cannot be
# loaded, an export error, a validation problem, a failed swap) is caught and
# reported through message() as
#     >>> [ROTATION-FAILED] <unit>: <reason>
# and the function returns normally, so run_stage() reports the stage as
# COMPLETED and the rest of the pipeline and the NBA publish go on. That tag
# is deliberately not one of the [WARN] / [FAIL] / [FAILED] shapes that
# publish gate assertion D treats as stage warnings: D lists rotation
# failures in its report but never fails on them, even under
# --strict-warnings, and stays strict for every other stage (see D's header
# in tools/publish_web.R). Only a failure to source this very file would reach
# run_stage() as a [FAILED] line; the modules it needs are sourced inside the
# entry function, under the same catch.
#
# No `output =` is declared for this stage in run_full_pipeline.R on purpose:
# a team that fails keeps its previous files, so a declared output would trip
# .check_stage_output()'s staleness WARN on exactly the days the isolation is
# working.
# ==============================================================================

if (!exists("CURRENT_SEASON") && file.exists("config.R")) source("config.R")

ROTATION_FAILED_TAG <- ">>> [ROTATION-FAILED]"

.rds_note_failure <- function(unit, reason) {
  message(sprintf("%s %s: %s", ROTATION_FAILED_TAG, unit, gsub("[\r\n]+", " ", reason)))
}

# Source the rotation modules this stage needs, unless already loaded.
.rds_load_modules <- function() {
  if (!exists("export_rotation_stints", mode = "function")) source("build_rotation_events.R")
  if (!exists("export_rotation_cards", mode = "function")) source("build_rotation_cards.R")
  if (!exists("export_rotation_estimates", mode = "function")) source("build_rotation_estimates.R")
  if (!exists("export_rotation_league_estimates", mode = "function")) source("build_rotation_league_estimates.R")
  if (!exists("validate_rotation_files", mode = "function")) source("rotation_file_checks.R")
  invisible(TRUE)
}

# The exporters the stage calls. Tests replace any of them; a list without
# `estimates` or `league_estimates` (older test stubs) skips that file.
#   stints(team, season, out_dir)                       -> writes <team>_stints_<label>.json
#   cards(team, season, out_dir, stints_path)           -> writes <team>_cards.json
#   estimates(team, season, out_dir, stints_path)       -> writes <team>_estimates.json
#   map(team, season, out_dir, stints_path)             -> writes <team>_map.json
#   league_estimates(publish_dir, out_dir, season)      -> writes league_estimates.json
#   index(out_dir, current_season)                      -> writes index.json
rotation_default_exporters <- function(n_boot = ROTATION_BOOTSTRAP_N) {
  inputs <- new.env()
  load_inputs <- function(season) {
    key <- as.character(season)
    if (is.null(inputs[[key]])) inputs[[key]] <- load_rotation_inputs(season)
    inputs[[key]]
  }
  pbp_of <- function(season) load_inputs(season)$pbp
  list(
    stints = function(team, season, out_dir)
      export_rotation_stints(team, season, out_dir, inputs = load_inputs(season)),
    cards = function(team, season, out_dir, stints_path)
      export_rotation_cards(team, season, out_dir, stints_path = stints_path, n_boot = n_boot),
    estimates = function(team, season, out_dir, stints_path)
      export_rotation_estimates(team, season, out_dir, stints_path = stints_path, n_boot = n_boot),
    map = function(team, season, out_dir, stints_path)
      export_rotation_map(team, season, out_dir, stints_path = stints_path, pbp = pbp_of(season)),
    league_estimates = function(publish_dir, out_dir, current_season)
      export_rotation_league_estimates(publish_dir, out_dir = out_dir, season = current_season),
    index = function(out_dir, current_season)
      export_rotation_index(out_dir, current_season = current_season)
  )
}

.rds_label <- function(season) sprintf("%d-%02d", as.integer(season) - 1L, as.integer(season) %% 100L)

# Replace the published copies of every file in `src_dir` as one unit.
# Returns TRUE, or stops (after restoring the old files) on any failure.
rotation_swap_in <- function(src_dir, publish_dir) {
  if (!dir.exists(publish_dir)) dir.create(publish_dir, recursive = TRUE)
  files <- list.files(src_dir)
  if (!length(files)) stop("nothing to publish")
  tmp <- file.path(publish_dir, paste0(".", files, ".new"))
  bak <- file.path(publish_dir, paste0(".", files, ".old"))
  dst <- file.path(publish_dir, files)
  on.exit(unlink(tmp), add = TRUE)
  # 1. Copy every new file next to its target under a hidden name.
  copied <- file.copy(file.path(src_dir, files), tmp, overwrite = TRUE)
  if (!all(copied)) {
    unlink(tmp)
    stop(sprintf("could not copy %s into %s", paste(files[!copied], collapse = ", "), publish_dir))
  }
  # 2. Move old files aside and new files into place; undo everything on a failure.
  moved_old <- logical(length(files)); moved_new <- logical(length(files))
  undo <- function() {
    for (i in which(moved_new)) unlink(dst[i])
    for (i in which(moved_old)) file.rename(bak[i], dst[i])
    unlink(tmp)
  }
  for (i in seq_along(files)) {
    if (file.exists(dst[i])) {
      moved_old[i] <- file.rename(dst[i], bak[i])
      if (!moved_old[i]) { undo(); stop(sprintf("could not move the old %s aside", files[i])) }
    }
    moved_new[i] <- file.rename(tmp[i], dst[i])
    if (!moved_new[i]) { undo(); stop(sprintf("could not move the new %s into place", files[i])) }
  }
  unlink(bak[moved_old])
  TRUE
}

# Number of games in a stints file; NA when absent or unreadable.
.rds_game_count <- function(path) {
  if (!file.exists(path)) return(NA_integer_)
  tryCatch(length(jsonlite::fromJSON(path, simplifyVector = FALSE)$games),
           error = function(e) NA_integer_)
}

# The shrink guard (see the header). `excluded` is the export's excluded-game
# count, NA when the exporter does not report one. Returns NULL (publish) or
# list(published, new, excluded) (hold).
.rds_shrink_hold <- function(new_path, old_path, excluded) {
  old <- .rds_game_count(old_path)
  if (is.na(old)) return(NULL)
  new <- .rds_game_count(new_path)
  if (is.na(new)) return(NULL)   # unreadable new file: the validator reports it
  mostly_excluded <- !is.na(excluded) && excluded > new
  if (new >= old && !mostly_excluded) return(NULL)
  list(published = old, new = new, excluded = excluded)
}

# Build, check and publish one team. Returns list(ok, files, held) and never throws.
.rds_team <- function(team, season, publish_dir, stage_root, exporters, validator) {
  team <- toupper(team)
  dir <- file.path(stage_root, tolower(team))
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  cur <- .rds_label(season)

  t0 <- proc.time()[["elapsed"]]
  res <- tryCatch({
    export <- exporters$stints(team, season, dir)
    excluded <- if (is.list(export) && is.data.frame(export$excluded)) nrow(export$excluded) else NA_integer_
    if (!is.na(excluded)) message(sprintf(">>> [ROTATION] %s: stints export excluded %d game(s)", team, excluded))
    sp <- file.path(dir, sprintf("%s_stints_%s.json", tolower(team), cur))
    if (!file.exists(sp)) stop(sprintf("the stints export wrote no %s", basename(sp)))
    # Before the slow model fits: a held team needs none of them.
    held <- .rds_shrink_hold(sp, file.path(publish_dir, basename(sp)), excluded)
    if (!is.null(held)) {
      .rds_note_failure(sprintf("%s %s", team, cur), sprintf(
        "held by the shrink guard: new stints file has %d game(s), published has %d, excluded %s - its previously published files are kept",
        held$new, held$published, held$excluded))
      return(list(ok = FALSE, files = character(0), held = held,
                  runtime_s = proc.time()[["elapsed"]] - t0, deleted = character(0)))
    }
    exporters$cards(team, season, dir, sp)
    if (!is.null(exporters$estimates)) exporters$estimates(team, season, dir, sp)
    exporters$map(team, season, dir, sp)
    want <- c(basename(sp), sprintf("%s_cards.json", tolower(team)), sprintf("%s_map.json", tolower(team)),
              if (!is.null(exporters$estimates)) sprintf("%s_estimates.json", tolower(team)))
    missing <- want[!file.exists(file.path(dir, want))]
    if (length(missing)) stop(sprintf("missing after export: %s", paste(missing, collapse = ", ")))
    probs <- validator(dir)
    if (length(probs)) stop(sprintf("%d validation problem(s): %s", length(probs), paste(head(probs, 5), collapse = "; ")))
    rotation_swap_in(dir, publish_dir)
    list(ok = TRUE, files = list.files(dir))
  }, error = function(e) {
    .rds_note_failure(sprintf("%s %s", team, cur),
                      paste0(conditionMessage(e), " - its previously published files are kept"))
    list(ok = FALSE, files = character(0))
  })
  res$runtime_s <- proc.time()[["elapsed"]] - t0
  res$deleted <- character(0)
  if (isTRUE(res$ok)) {
    message(sprintf(">>> [ROTATION] %s: published %s in %.1f s", team, paste(res$files, collapse = ", "),
                    res$runtime_s))
    # Only after this team's current-season files are in place.
    res$deleted <- rotation_remove_stale_stints(team, season, publish_dir)
  }
  res
}

# Delete the published <team>_stints_<YYYY-YY>.json files of `team` whose
# season is not `season`. Only that exact file-name pattern, only that team.
# Logs each deletion; a file that cannot be deleted is reported through
# .rds_note_failure() and left in place. Returns the names deleted. Never throws.
rotation_remove_stale_stints <- function(team, season, publish_dir) {
  tryCatch({
    slug <- tolower(team)
    if (!grepl("^[a-z]{3}$", slug)) stop(sprintf("unexpected team code %s", team))
    keep <- sprintf("%s_stints_%s.json", slug, .rds_label(season))
    found <- list.files(publish_dir, pattern = sprintf("^%s_stints_[0-9]{4}-[0-9]{2}[.]json$", slug))
    stale <- setdiff(found, keep)
    deleted <- character(0)
    for (f in stale) {
      unlink(file.path(publish_dir, f))
      if (file.exists(file.path(publish_dir, f))) {
        .rds_note_failure(sprintf("%s stale stints", toupper(team)), sprintf("could not delete %s", f))
      } else {
        message(sprintf(">>> [ROTATION] %s: deleted %s (not the current season)", toupper(team), f))
        deleted <- c(deleted, f)
      }
    }
    deleted
  }, error = function(e) {
    .rds_note_failure(sprintf("%s stale stints", toupper(team)), conditionMessage(e))
    character(0)
  })
}

# Build league_estimates.json from the published <team>_estimates.json files in
# publish_dir, check it, and swap it in. Never throws; keeps the old file on failure.
.rds_league_estimates <- function(season, publish_dir, stage_root, exporters, validator) {
  tryCatch({
    out <- file.path(stage_root, "league_estimates")
    dir.create(out, recursive = TRUE, showWarnings = FALSE)
    exporters$league_estimates(publish_dir, out, season)
    if (!file.exists(file.path(out, "league_estimates.json")))
      stop("the league_estimates export wrote no league_estimates.json")
    probs <- validator(out)
    if (length(probs)) stop(paste(head(probs, 5), collapse = "; "))
    rotation_swap_in(out, publish_dir)
    message(">>> [ROTATION] league_estimates.json published")
    TRUE
  }, error = function(e) {
    .rds_note_failure("league_estimates.json",
                      paste0(conditionMessage(e), " - the previously published league_estimates.json is kept"))
    FALSE
  })
}

# Build index.json against what is published now (the seasons listed are the
# seasons that have stint files in publish_dir), check it, and swap it in.
.rds_index <- function(season, publish_dir, stage_root, exporters, validator) {
  tryCatch({
    build <- file.path(stage_root, "index_build")
    out <- file.path(stage_root, "index")
    dir.create(build, recursive = TRUE, showWarnings = FALSE)
    dir.create(out, recursive = TRUE, showWarnings = FALSE)
    # Empty stand-ins carrying only the published stint file NAMES, which is
    # all export_rotation_index() reads from its directory.
    pub <- list.files(publish_dir, pattern = "^[a-z]{3}_stints_[0-9]{4}-[0-9]{2}[.]json$")
    if (length(pub)) file.create(file.path(build, pub))
    exporters$index(build, season)
    if (!file.exists(file.path(build, "index.json"))) stop("the index export wrote no index.json")
    file.copy(file.path(build, "index.json"), file.path(out, "index.json"), overwrite = TRUE)
    probs <- validator(out)
    if (length(probs)) stop(paste(head(probs, 5), collapse = "; "))
    rotation_swap_in(out, publish_dir)
    message(">>> [ROTATION] index.json published")
    TRUE
  }, error = function(e) {
    .rds_note_failure("index.json", paste0(conditionMessage(e), " - the previously published index is kept"))
    FALSE
  })
}

# The stage entry point. Never throws; returns, invisibly,
# list(ok = <teams published>, failed = <teams that kept old files>,
#      held = <those of `failed` held by the shrink guard>,
#      league_estimates = TRUE/FALSE/NA, index = TRUE/FALSE, runtime_s = <seconds>).
run_rotation_dataset <- function(teams = ROTATION_PILOT_TEAMS,
                                 season = CURRENT_SEASON,
                                 publish_dir = file.path(WEB_DATA_DIR, "rotations"),
                                 exporters = NULL,
                                 validator = NULL,
                                 stage_root = tempfile("rotation_stage_")) {
  t0 <- proc.time()[["elapsed"]]
  held_notes <- character(0)
  result <- list(ok = character(0), failed = character(0), held = character(0), league_estimates = NA,
                 index = FALSE, runtime_s = NA_real_)
  result <- tryCatch({
    .rds_load_modules()
    if (is.null(exporters)) exporters <- rotation_default_exporters()
    if (is.null(validator)) validator <- validate_rotation_files
    dir.create(stage_root, recursive = TRUE, showWarnings = FALSE)
    for (tm in teams) {
      r <- .rds_team(tm, season, publish_dir, stage_root, exporters, validator)
      if (isTRUE(r$ok)) result$ok <- c(result$ok, toupper(tm)) else result$failed <- c(result$failed, toupper(tm))
      if (!is.null(r$held)) {
        result$held <- c(result$held, toupper(tm))
        held_notes <- c(held_notes, sprintf("%s (published %d, new %d, excluded %s)", toupper(tm),
                                            r$held$published, r$held$new, r$held$excluded))
      }
    }
    if (!is.null(exporters$league_estimates)) {
      result$league_estimates <- .rds_league_estimates(season, publish_dir, stage_root, exporters, validator)
    }
    result$index <- .rds_index(season, publish_dir, stage_root, exporters, validator)
    result
  }, error = function(e) {
    .rds_note_failure("stage", paste0(conditionMessage(e), " - published rotation files are unchanged"))
    result$failed <- setdiff(toupper(teams), result$ok)
    result
  })
  unlink(stage_root, recursive = TRUE)
  if (length(held_notes))
    message(sprintf(">>> [ROTATION] shrink guard held %d team(s), old files kept: %s",
                    length(held_notes), paste(held_notes, collapse = ", ")))
  result$runtime_s <- proc.time()[["elapsed"]] - t0
  message(sprintf(">>> [ROTATION] stage finished in %.1f s: published %s; kept old files for %s; index %s",
                  result$runtime_s,
                  if (length(result$ok)) paste(result$ok, collapse = ", ") else "none",
                  if (length(result$failed)) paste(result$failed, collapse = ", ") else "none",
                  if (isTRUE(result$index)) "published" else "kept"))
  invisible(result)
}
