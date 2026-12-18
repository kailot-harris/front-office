# ==============================================================================
# R/team_standard_scores.R - ZS-1 standard_scores for NFL team files
# (front-office#479, spec front-office#344 docs/zscore-convention.md 3.1-3.6)
#
# Derives status and split_half_agreement dynamically from
# docs/research/team_reliability_study_results.json and actual sample sizes
# (games_in_sample = 4 for 4-game rolling EPA/success measures in both
# standings_projections.json and team_epa_profiles.json; games_played for
# season-to-date scoring measures in standings_projections.json).
#
# Emits NA_real_ (serialized as JSON null) for <key>_percentile_league and
# <key>_z_league when unranked, plus the `standard_scores` metadata block:
#   - standings_projections.json: top-level `standard_scores` block
#   - team_epa_profiles.json: sidecar `team_epa_profiles.standard_scores.json`
#
# Pure functions; needs R/standard_scores.R sourced first.
# ==============================================================================

NFL_STANDINGS_SS_MAP <- list(
  off_epa_roll   = list(study_key = "off_epa_per_play", z_type = "plain", lower = FALSE, rolling_window = TRUE),
  def_epa_roll   = list(study_key = "def_epa_per_play", z_type = "plain", lower = TRUE,  rolling_window = TRUE),
  net_epa_roll   = list(study_key = "net_epa_per_play", z_type = "plain", lower = FALSE, rolling_window = TRUE),
  points_for     = list(study_key = "points_for",       z_type = "sqrt",  lower = FALSE, rolling_window = FALSE),
  points_against = list(study_key = "points_against",   z_type = "sqrt",  lower = TRUE,  rolling_window = FALSE),
  point_diff     = list(study_key = "point_diff",       z_type = "plain", lower = FALSE, rolling_window = FALSE)
)

NFL_EPA_PROFILES_SS_MAP <- list(
  off_epa_per_play = list(study_key = "off_epa_per_play", z_type = "plain", lower = FALSE, rolling_window = TRUE),
  def_epa_per_play = list(study_key = "def_epa_per_play", z_type = "plain", lower = TRUE,  rolling_window = TRUE),
  net_epa_per_play = list(study_key = "net_epa_per_play", z_type = "plain", lower = FALSE, rolling_window = TRUE),
  off_success_rate = list(study_key = "off_success_rate", z_type = "logit", lower = FALSE, rolling_window = TRUE),
  def_success_rate = list(study_key = "def_success_rate", z_type = "logit", lower = TRUE,  rolling_window = TRUE)
)

load_nfl_team_study <- function(path = NULL) {
  if (is.null(path)) {
    roots <- unique(c(if (exists("PROJECT_DIR")) PROJECT_DIR, getwd(), file.path(getwd(), "..")))
    cand <- file.path(roots, "docs", "research", "team_reliability_study_results.json")
    hit <- cand[file.exists(cand)]
    if (!length(hit)) stop("team_reliability_study_results.json not found")
    path <- hit[1]
  }
  jsonlite::fromJSON(path, simplifyVector = FALSE)
}

derive_nfl_stat_meta <- function(spec, sample_n, study) {
  sk <- spec$study_key
  curve <- study$curves[[sk]]
  res <- study$results[[sk]]
  if (is.null(curve) || is.null(res)) {
    stop("missing study curve/result for ", sk)
  }
  ns <- vapply(curve, function(pt) as.integer(pt$n_per_half), integer(1))
  rs <- vapply(curve, function(pt) as.numeric(pt$split_half_r), numeric(1))
  # Clamp sample_n to the study's grid range (4 for 4-game rolling window; max 8/half for season)
  eff_n <- max(min(ns), min(as.integer(sample_n), max(ns)))
  idx <- which(ns == eff_n)
  r_at_n <- if (length(idx)) rs[idx[1]] else rs[length(rs)]

  min_rank <- if (is.null(res$min_games_rank)) NA_integer_ else as.integer(res$min_games_rank)
  min_early <- if (is.null(res$min_games_early_read)) NA_integer_ else as.integer(res$min_games_early_read)

  status <- if (!is.na(min_rank) && sample_n >= min_rank && r_at_n >= SS_BAR_RANKED) {
    "ranked"
  } else if (!is.na(min_early) && sample_n >= min_early && r_at_n >= SS_BAR_EARLY_READ) {
    "early_read"
  } else {
    "hidden"
  }
  sample_min <- if (!is.na(min_rank)) min_rank else if (!is.na(min_early) && status == "early_read") min_early else NA_real_

  list(
    z_type = spec$z_type,
    lower_is_better = spec$lower,
    peer_groups = list(league = 0L),
    sample_unit = "games",
    sample_minimum = sample_min,
    split_half_agreement = round(r_at_n, 4),
    status = status,
    basis = "observed"
  )
}

attach_standings_standard_scores <- function(payload, study = load_nfl_team_study(),
                                             rolling_window_games = 4L) {
  if (is.null(payload$teams) || !length(payload$teams)) {
    stop("attach_standings_standard_scores(): payload$teams is empty")
  }
  season <- as.character(payload$season)
  min_gp <- min(vapply(payload$teams, function(r) as.integer(r$games_played %||% 0L), integer(1)), na.rm = TRUE)

  meta <- list()
  for (k in names(NFL_STANDINGS_SS_MAP)) {
    sp <- NFL_STANDINGS_SS_MAP[[k]]
    sn <- if (sp$rolling_window) as.integer(rolling_window_games) else min_gp
    meta[[k]] <- derive_nfl_stat_meta(sp, sn, study)
  }

  for (i in seq_along(payload$teams)) {
    row <- payload$teams[[i]]
    for (k in names(NFL_STANDINGS_SS_MAP)) {
      row[[paste0(k, "_percentile_league")]] <- NA_real_
      row[[paste0(k, "_z_league")]] <- NA_real_
    }
    payload$teams[[i]] <- row
  }
  payload$standard_scores <- build_standard_scores_block(season, meta)$standard_scores
  payload
}

attach_team_epa_standard_scores <- function(rows, season, study = load_nfl_team_study()) {
  if (!length(rows)) stop("attach_team_epa_standard_scores(): rows is empty")
  season <- as.character(season)
  min_win <- min(vapply(rows, function(r) as.integer(r$games_in_sample %||% 0L), integer(1)), na.rm = TRUE)

  meta <- list()
  for (k in names(NFL_EPA_PROFILES_SS_MAP)) {
    meta[[k]] <- derive_nfl_stat_meta(NFL_EPA_PROFILES_SS_MAP[[k]], min_win, study)
  }

  for (i in seq_along(rows)) {
    row <- rows[[i]]
    for (k in names(NFL_EPA_PROFILES_SS_MAP)) {
      row[[paste0(k, "_percentile_league")]] <- NA_real_
      row[[paste0(k, "_z_league")]] <- NA_real_
    }
    rows[[i]] <- row
  }
  list(
    rows = rows,
    block = build_standard_scores_block(season, meta)
  )
}
