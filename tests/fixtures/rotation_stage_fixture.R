# ==============================================================================
# tests/fixtures/rotation_stage_fixture.R
# TEST-ONLY fixtures for tests/test_rotation_stage.R and
# tests/test_rotation_file_checks.R (NBA_analytics#305, R6).
#
# Built from the contract fixtures in web/tests/fixtures/rotations/ (made-up
# players "Test Guard One" ..., reserved ids 9000001.. and games 900000001..;
# see docs/rotations_contract.md, "Test-only fixtures"). The LAL files are the
# NYK fixtures relabelled to LAL, plus lal_cards_empty.json as LAL's cards.
# These are toy values and must never be copied into web/public/data/; the
# synthetic-data guard in rotation_file_checks.R rejects them by design, so the
# tests run the structural checks with fixture_guard = FALSE.
# ==============================================================================

.rsf_src <- function(repo_root) file.path(repo_root, "web", "tests", "fixtures", "rotations")

.rsf_read <- function(repo_root, f) jsonlite::fromJSON(file.path(.rsf_src(repo_root), f), simplifyVector = FALSE)

write_rotation_fixture <- function(obj, path) {
  jsonlite::write_json(obj, path, auto_unbox = TRUE, digits = NA, na = "null", null = "null", pretty = TRUE)
  invisible(path)
}

# Swap the team code everywhere it names "this team", and the opponent code the
# other way, so a relabelled file never plays itself.
.rsf_relabel <- function(obj, team) {
  if (identical(team, "NYK")) return(obj)
  obj$team <- team
  fix_opp <- function(x) { if (identical(x$opponent, team)) x$opponent <- "NYK"; x }
  if (!is.null(obj$games)) obj$games <- lapply(obj$games, fix_opp)
  if (!is.null(obj$stints)) obj$stints <- lapply(obj$stints, fix_opp)
  obj
}

# One fixture object. kind: "stints", "cards", "estimates", "map" or "index".
# Estimates: nyk_estimates.json (matches nyk_cards.json), relabelled for other teams.
rotation_fixture_obj <- function(repo_root, kind, team = "NYK", season_label = "2026-27",
                                 generated_at = "2026-12-01T12:00:00Z") {
  obj <- switch(kind,
    stints = .rsf_relabel(.rsf_read(repo_root, "nyk_stints_2026-27.json"), team),
    cards  = if (identical(team, "NYK")) .rsf_read(repo_root, "nyk_cards.json")
             else .rsf_relabel(.rsf_read(repo_root, "lal_cards_empty.json"), team),
    map    = .rsf_relabel(.rsf_read(repo_root, "nyk_map.json"), team),
    estimates = .rsf_relabel(.rsf_read(repo_root, "nyk_estimates.json"), team),
    index  = .rsf_read(repo_root, "index.json"))
  if (kind %in% c("stints")) obj$season <- season_label
  obj$generated_at <- generated_at
  obj
}

# A published-shape directory with NYK and LAL current-season files and index.json.
# estimates = TRUE adds each team's <team>_estimates.json.
# league_estimates = TRUE adds league_estimates.json built from the directory.
rotation_fixture_dir <- function(repo_root, dest = tempfile("rot_pub_"), teams = c("NYK", "LAL"),
                                 generated_at = "2026-12-01T12:00:00Z", estimates = FALSE,
                                 league_estimates = FALSE) {
  dir.create(dest, recursive = TRUE, showWarnings = FALSE)
  for (tm in teams) {
    lt <- tolower(tm)
    write_rotation_fixture(rotation_fixture_obj(repo_root, "stints", tm, generated_at = generated_at),
                           file.path(dest, sprintf("%s_stints_2026-27.json", lt)))
    write_rotation_fixture(rotation_fixture_obj(repo_root, "cards", tm, generated_at = generated_at),
                           file.path(dest, sprintf("%s_cards.json", lt)))
    write_rotation_fixture(rotation_fixture_obj(repo_root, "map", tm, generated_at = generated_at),
                           file.path(dest, sprintf("%s_map.json", lt)))
    if (isTRUE(estimates))
      write_rotation_fixture(rotation_fixture_obj(repo_root, "estimates", tm, generated_at = generated_at),
                             file.path(dest, sprintf("%s_estimates.json", lt)))
  }
  write_rotation_fixture(rotation_fixture_obj(repo_root, "index", generated_at = generated_at),
                         file.path(dest, "index.json"))
  if (isTRUE(league_estimates)) {
    if (!exists("export_rotation_league_estimates", mode = "function")) {
      source(file.path(repo_root, "build_rotation_league_estimates.R"))
    }
    export_rotation_league_estimates(
      dest, out_dir = dest, season = "2026-27",
      generated_at = as.POSIXct(generated_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    )
  }
  dest
}
