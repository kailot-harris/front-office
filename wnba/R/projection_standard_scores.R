# ==============================================================================
# R/projection_standard_scores.R - ZS-1 percentile and z on the projection table
# (front-office#384; spec front-office#344 docs/zscore-convention.md 3.1-3.6 and
# the 2026-12-09 owner decision on projected values; inventory rows W-017 to
# W-020; ported from NBA_analytics#457)
#
# Projected values are ranked and labelled projected: percentile and z within
# the league and within the row's position group (G/F/C), with no split-half
# gate (a projection has no observed sample). The peer pool is every row of the
# projection table; a group under 10 publishes null.
#
# Pure functions on a data.frame; the caller writes the files. Needs
# R/standard_scores.R sourced first. Used by export_web_json.R and
# tools/attach_projection_standard_scores.R. Tested by
# tests/test_projection_standard_scores.R.
#
#   projection_pra()                     proj_pts + proj_reb + proj_ast, 1 dp
#   attach_projection_standard_scores()  adds proj_pra and the 16 new fields;
#                                        returns list(players, block)
#   projection_season_label()            WNBA season year -> "2026"
#
# Key order: proj_pra goes right after proj_ast and the 16 fields go right
# before is_outlier (or at the end when there is no is_outlier), so a published
# file rewritten with the same write_json() settings only gains lines.
# ==============================================================================

PROJ_SS_STATS <- c("proj_pts", "proj_reb", "proj_ast", "proj_pra")
PROJ_SS_Z_TYPE <- "sqrt"            # inventory W-017 to W-020
PROJ_SS_SAMPLE_UNIT <- "projected games"
PROJ_SS_SUFFIXES <- c("percentile_league", "z_league",
                      "percentile_position", "z_position")
# The sidecar that carries the block for the top-level-array players file.
PROJ_SS_SIDECAR <- "projections_season_players.standard_scores.json"

# Every new key a row gains, in the order they are added.
projection_ss_new_keys <- function() {
  c("proj_pra", as.vector(t(outer(PROJ_SS_STATS, PROJ_SS_SUFFIXES, paste, sep = "_"))))
}

# Projected PRA from the published (1 dp) per-game values, rounded to 1 dp like
# proj_pts / proj_reb / proj_ast.
projection_pra <- function(pts, reb, ast) {
  round(as.numeric(pts) + as.numeric(reb) + as.numeric(ast), 1)
}

# The WNBA season label is the single year ("2026"), the schema's WNBA form.
projection_season_label <- function(season) {
  sprintf("%d", as.integer(season))
}

# Insert named columns `new` (a list or data.frame of equal-length vectors)
# into df after column `after` (or before `before`); appended when the anchor
# is missing. Base R, keeps df's class (tibble or data.frame).
ss_insert_columns <- function(df, new, after = NULL, before = NULL) {
  old <- names(df)
  old_keep <- setdiff(old, names(new))
  pos <- if (!is.null(after) && after %in% old_keep) {
    match(after, old_keep)
  } else if (!is.null(before) && before %in% old_keep) {
    match(before, old_keep) - 1L
  } else {
    length(old_keep)
  }
  for (k in names(new)) df[[k]] <- new[[k]]
  ord <- append(old_keep, names(new), after = pos)
  df[, ord, drop = FALSE]
}

# Adds proj_pra and, for each of proj_pts, proj_reb, proj_ast, proj_pra:
# <key>_percentile_league, <key>_z_league, <key>_percentile_position,
# <key>_z_position. Existing columns are not changed (an existing proj_pra or
# score column is recomputed in place of the old one, so the step is
# idempotent). pts_zscore ... pra_zscore and is_outlier are untouched.
#   players  data.frame with proj_pts, proj_reb, proj_ast, position
#   season   season label for the block ("2026")
# Returns list(players = data.frame, block = list(standard_scores = ...)).
attach_projection_standard_scores <- function(players, season,
                                              positions = SS_WNBA_POSITIONS,
                                              min_group = SS_MIN_GROUP) {
  need <- c("proj_pts", "proj_reb", "proj_ast", "position")
  miss <- setdiff(need, names(players))
  if (length(miss)) {
    stop("attach_projection_standard_scores(): missing column(s) ",
         paste(miss, collapse = ", "))
  }
  if (!is.character(season) || length(season) != 1L || !grepl("^[0-9]{4}$", season)) {
    stop("attach_projection_standard_scores(): season must look like 2026")
  }
  n <- nrow(players)
  pra <- projection_pra(players$proj_pts, players$proj_reb, players$proj_ast)
  values <- list(proj_pts = as.numeric(players$proj_pts),
                 proj_reb = as.numeric(players$proj_reb),
                 proj_ast = as.numeric(players$proj_ast),
                 proj_pra = pra)
  pos <- as.character(players$position)
  pos[!(pos %in% positions)] <- NA_character_
  # No split-half gate: every row with a value is in the pool.
  sample <- rep(0, n)

  fields <- list()
  stats <- list()
  for (key in PROJ_SS_STATS) {
    res <- standard_scores(values[[key]], position = pos, sample = sample,
                           sample_minimum = 0, declared = PROJ_SS_Z_TYPE,
                           positions = positions, min_group = min_group)
    for (sfx in PROJ_SS_SUFFIXES) {
      fields[[paste(key, sfx, sep = "_")]] <- res$scores[[sfx]]
    }
    # Owner decision 2026-12-09: ranked, labelled projected, no split-half
    # minimum or agreement.
    stats[[key]] <- standard_score_stat_meta(
      z_type = res$z_type$z_type, lower_is_better = FALSE,
      peer_groups = res$peer_groups, sample_unit = PROJ_SS_SAMPLE_UNIT,
      basis = "projection")
  }

  out <- ss_insert_columns(players, list(proj_pra = pra), after = "proj_ast")
  out <- ss_insert_columns(out, fields, before = "is_outlier")
  list(players = out, block = build_standard_scores_block(season, stats))
}
