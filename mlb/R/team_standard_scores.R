# ==============================================================================
# R/team_standard_scores.R - ZS-1 standard_scores for MLB projections_season_teams.json
# (front-office#479, spec front-office#344 docs/zscore-convention.md 3.1-3.6)
#
# Projected/model team measures (team_rgs, team_woba_pooled, team_xfip_pooled)
# are left unranked (`status = "hidden"`, `null` percentiles/z-scores per owner
# rule on #479), while observed team measures (run_differential, luck_wins)
# derive status and split_half_agreement from
# docs/research/team_reliability_study_results.json (also unranked / null).
#
# Sidecar: projections_season_teams.standard_scores.json (top-level array).
# Pure functions; needs R/standard_scores.R sourced first.
# ==============================================================================

MLB_TEAM_PROJ_SPECS <- list(
  team_rgs         = list(declared = "plain", lower = FALSE, unit = "projected starts"),
  team_woba_pooled = list(declared = "plain", lower = FALSE, unit = "projected PA"),
  team_xfip_pooled = list(declared = "plain", lower = TRUE,  unit = "projected BF")
)

MLB_TEAM_OBS_SPECS <- list(
  run_differential = list(declared = "plain", lower = FALSE, unit = "games"),
  luck_wins        = list(declared = "plain", lower = FALSE, unit = "games")
)

load_mlb_team_study <- function(path = NULL) {
  if (is.null(path)) {
    roots <- unique(c(if (exists("PROJECT_DIR")) PROJECT_DIR, getwd(), file.path(getwd(), "..")))
    cand <- file.path(roots, "docs", "research", "team_reliability_study_results.json")
    hit <- cand[file.exists(cand)]
    if (!length(hit)) stop("team_reliability_study_results.json not found")
    path <- hit[1]
  }
  jsonlite::fromJSON(path, simplifyVector = FALSE)
}

attach_mlb_team_standard_scores <- function(teams_df, season,
                                            unrounded_values = NULL,
                                            study = load_mlb_team_study(),
                                            min_group = SS_MIN_GROUP) {
  if (!is.data.frame(teams_df) || !nrow(teams_df)) {
    stop("attach_mlb_team_standard_scores(): teams_df must be a non-empty data.frame")
  }
  season <- as.character(season)
  n <- nrow(teams_df)
  stats_meta <- list()

  for (k in names(MLB_TEAM_PROJ_SPECS)) {
    sp <- MLB_TEAM_PROJ_SPECS[[k]]
    teams_df[[paste0(k, "_percentile_league")]] <- rep(NA_real_, n)
    teams_df[[paste0(k, "_z_league")]] <- rep(NA_real_, n)
    stats_meta[[k]] <- list(
      z_type = sp$declared,
      lower_is_better = sp$lower,
      peer_groups = list(league = 0L),
      sample_unit = sp$unit,
      sample_minimum = NA_real_,
      split_half_agreement = NA_real_,
      status = "hidden",
      basis = "projection"
    )
  }

  for (k in names(MLB_TEAM_OBS_SPECS)) {
    sp <- MLB_TEAM_OBS_SPECS[[k]]
    res_k <- study$results[[k]]
    if (is.null(res_k)) stop("missing study result for ", k)
    r_80 <- as.numeric(res_k$r_at_80)
    verdict <- as.character(res_k$verdict)
    status <- switch(verdict, rank = "ranked", early_read = "early_read", "hidden")
    min_n <- if (!is.null(res_k$min_games_rank)) as.integer(res_k$min_games_rank)
             else if (!is.null(res_k$min_games_early_read)) as.integer(res_k$min_games_early_read)
             else NA_real_

    teams_df[[paste0(k, "_percentile_league")]] <- rep(NA_real_, n)
    teams_df[[paste0(k, "_z_league")]] <- rep(NA_real_, n)
    stats_meta[[k]] <- list(
      z_type = sp$declared,
      lower_is_better = sp$lower,
      peer_groups = list(league = 0L),
      sample_unit = sp$unit,
      sample_minimum = min_n,
      split_half_agreement = round(r_80, 4),
      status = status,
      basis = "observed"
    )
  }

  list(
    teams = teams_df,
    block = build_standard_scores_block(season, stats_meta)
  )
}
