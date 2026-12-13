# ==============================================================================
# forecast_factors.R
# "Why the model said this" for WNBA games (front-office#321, WM-2 of #308).
# Path: forecast_factors.R
#
# For every game in matchups_slates.json that carries a forecast, writes the
# factors behind that forecast to web/public/data/forecast_factors.json, in the
# shape the shared block reads (web/components/fo-shared/reasonShape.ts):
#
#   { game_id, generated_at, home_team, away_team, home_win_probability,
#     unit: "points", factors: [{ key, label, favors, size, description }] }
#
# NOTHING HERE IS A NEW MODEL. The forecasts build_matchups_dataset.R publishes
# are additive in points, then mapped to a chance with
# pnorm(margin / WNBA_MARGIN_SIGMA), so each factor is one term of that sum.
# Only forecasts made before the game get factors (owner decision 2026-12-12,
# below):
#
#   (A) logged_model - the per-game model logged before tip-off by
#       prediction_accuracy_logger.R. Its margin was
#         (home_net - away_net) + WNBA_HCA + fatigue_drag + star_power
#       (get_model_slate_probabilities(), removed with the betting engines in
#       1e551e6; see `git show 1e551e6^:market_odds_engine.R`). The log stores
#       the margin and three of the four terms (contrib_net_diff, contrib_hca,
#       contrib_fatigue). The fourth, the star-power term
#       (calculate_matchup_delta(): 0.15 x the gap between each side's best
#       player by RAPM), was never logged on its own, so it is recovered as the
#       logged margin minus the three logged terms. That is exact by the
#       formula, up to the log's own rounding (margin 4 dp, terms 3 dp).
#   (B) team_rating_differential - the fill-in for games the model never
#       predicted: (home_net - away_net) + WNBA_HCA, Net_Rating from
#       cache/projected_wnba_standings.rds. NO FACTORS. The rating is the
#       season-long one read when the stage runs, so for a played game it uses
#       games played after it: a hindsight number, not a pre-game forecast.
#       Owner decision 2026-12-12 (kailot-harris/WNBA_analytics#384): drop the
#       block for these games. A walk-forward study rebuilt the rating as of
#       each game day (branch research/321-asof-rating-backtest,
#       docs/research/asof_rating_backtest_study.md): on 293 regular-season
#       games the hindsight rating's Brier score was 0.020 lower (95% CI 0.009
#       to 0.031), so explaining it would explain a number that used later games.
#
# A game gets NO factors (an empty list, a `no_factors_reason` and a plain
# `no_factors_note`) when its forecast was not made before the game (basis B
# above), or when it cannot be split into the model's terms:
#   - logged_model_prob_only: the log kept only the win probability;
#   - a logged row whose terms are all zero or missing while its probability is
#     not 50% (2026-09-20 LA v POR: the slate fell back to a non-model source
#     for that game, so the logged number is not the sum of model terms).
# The block then shows its own "No breakdown for this game." line and the panel
# adds the note under it. Nothing is filled in to make the sum work.
#
# Sizes add up to the published projected_margin, and pnorm(sum / sigma) is the
# published home_win_prob (to the published rounding). tools/check_forecast_factors.R
# checks both for every game.
#
# Pre-game information: basis (A) terms were logged before tip-off; basis (B)
# gets no factors (above).
#
# Called by build_matchups_dataset.R right after it writes matchups_slates.json,
# so the two files are always written together. tools/backfill_forecast_factors.R
# writes it for a season whose matchups file is already published.
# ==============================================================================

FORECAST_FACTORS_SCHEMA_VERSION <- 1L

# Logged model terms, in the order the model added them.
FF_LOGGED_TERMS <- c("contrib_net_diff", "contrib_hca", "contrib_fatigue")

# What the panel says under "No breakdown for this game.", per no_factors_reason.
FF_NO_FACTORS_NOTES <- c(
  projection_not_pre_game    = "This game's projection was not made before the game.",
  model_terms_not_logged     = "The model logged only a win probability for this game, not the terms behind it.",
  logged_without_model_terms = "The number logged for this game did not come from the model's terms."
)

.ff_num <- function(x) {
  x <- suppressWarnings(as.numeric(x))
  if (length(x) == 0) NA_real_ else x[[1]]
}

.ff_chr <- function(x) if (is.null(x) || length(x) == 0 || is.na(x[[1]])) NA_character_ else as.character(x[[1]])

`%|na|%` <- function(a, b) if (length(a) == 0 || is.na(a[[1]])) b else a

.ff_pts <- function(x) sprintf("%.1f", abs(x))

# One factor (home perspective: a positive value helps the home team), or NULL
# for a zero or missing value: it pushes toward nobody.
.ff_factor <- function(key, label, home_value, description) {
  v <- .ff_num(home_value)
  if (is.na(v) || v == 0) return(NULL)
  list(key = key, label = label, favors = if (v > 0) "home" else "away",
       size = round(abs(v), 4), description = description)
}

# Largest first; ties keep their order.
.ff_order <- function(factors) {
  factors <- Filter(Negate(is.null), factors)
  if (length(factors) < 2) return(factors)
  sizes <- vapply(factors, function(f) f$size, numeric(1))
  factors[order(-sizes, seq_along(sizes))]
}

.ff_better_worse <- function(gap, home_name, away_name) {
  if (gap >= 0) sprintf("%s rated %s points per 100 possessions better than %s", home_name, .ff_pts(gap), away_name)
  else sprintf("%s rated %s points per 100 possessions better than %s", away_name, .ff_pts(gap), home_name)
}

#' Factors for one game.
#'
#' @param g a one-row list / data frame row with: projection_basis, projected_margin,
#'   home_win_prob, home_team_name, away_team_name, and for basis (A)
#'   contrib_net_diff / contrib_hca / contrib_fatigue.
#' @param hca WNBA_HCA (kept for the stage's call; basis B has no factors).
#' @return list(factors = <list>, no_factors_reason = <chr or NA>)
forecast_factors_for_game <- function(g, hca) {
  basis <- .ff_chr(g$projection_basis)
  home <- as.character(g$home_team_name)
  away <- as.character(g$away_team_name)
  margin <- .ff_num(g$projected_margin)
  none <- function(reason) list(factors = list(), no_factors_reason = reason)

  if (is.na(basis) || is.na(margin)) return(none("no_forecast"))

  # Hindsight fill-in, not a pre-game forecast: no factors (owner 2026-12-12).
  if (identical(basis, "team_rating_differential")) return(none("projection_not_pre_game"))

  if (identical(basis, "logged_model")) {
    terms <- vapply(FF_LOGGED_TERMS, function(k) .ff_num(g[[k]]), numeric(1))
    p <- .ff_num(g$home_win_prob)
    if (any(is.na(terms))) return(none("model_terms_not_logged"))
    # All-zero terms with a non-50% chance: the logged number did not come from
    # the model's terms (see the file header), so it cannot be split into them.
    if (all(terms == 0) && margin == 0 && !is.na(p) && abs(p - 0.5) > 0.0005) {
      return(none("logged_without_model_terms"))
    }
    net <- terms[["contrib_net_diff"]]
    hca_t <- terms[["contrib_hca"]]
    fat <- terms[["contrib_fatigue"]]
    star <- round(margin - sum(terms), 4)
    f <- list(
      .ff_factor("net_rating_gap", "Team strength", net, sprintf(
        "%s on season net rating, as the model read it before the game (half of each team's shooting luck taken out, very high or low ratings pulled in).",
        .ff_better_worse(net, home, away))),
      .ff_factor("home_court", "Home court", hca_t, sprintf(
        "The model's %s-point edge for the home team, %s.", .ff_pts(hca_t), home)),
      .ff_factor("rest_travel", "Rest and travel", fat, sprintf(
        "The model's rest and travel adjustment for this game: %s points toward %s.",
        .ff_pts(fat), if (fat > 0) home else away)),
      .ff_factor("star_power", "Best players", star, sprintf(
        "The gap between each team's best player by RAPM, a plus-minus rating, at 0.15 points per point of rating: %s points toward %s. The log did not store this term on its own, so it is the logged margin minus the other terms.",
        .ff_pts(star), if (star > 0) home else away))
    )
    return(list(factors = .ff_order(f), no_factors_reason = NA_character_))
  }

  if (identical(basis, "logged_model_prob_only")) return(none("model_terms_not_logged"))
  none("unknown_basis")
}

#' The forecast_factors.json payload for every game with a forecast.
#'
#' @param games data frame with game_id, game_date, home_team, away_team,
#'   home_team_name, away_team_name, has_prediction, projection_basis,
#'   projected_margin, home_win_prob, home_net, away_net and the logged contrib_* columns.
#' @param generated_at ISO-8601 UTC stamp: when the forecasts were written.
build_forecast_factors_payload <- function(games, generated_at, season, hca, sigma) {
  games <- as.data.frame(games, stringsAsFactors = FALSE)
  for (k in c("home_net", "away_net", FF_LOGGED_TERMS)) if (!k %in% names(games)) games[[k]] <- NA_real_
  keep <- !is.na(games$has_prediction) & as.logical(games$has_prediction)
  games <- games[keep, , drop = FALSE]
  rows <- lapply(seq_len(nrow(games)), function(i) {
    g <- as.list(games[i, , drop = FALSE])
    r <- forecast_factors_for_game(g, hca)
    basis <- as.character(g$projection_basis)
    list(
      game_id = as.character(g$game_id),
      game_date = format(as.Date(g$game_date)),
      generated_at = generated_at,
      home_team = as.character(g$home_team),
      away_team = as.character(g$away_team),
      # Rounded exactly as matchups_slates.json publishes them, so the two files agree.
      home_win_probability = round(.ff_num(g$home_win_prob), 4),
      unit = "points",
      projection_basis = basis,
      projected_margin = round(.ff_num(g$projected_margin), 2),
      factors = I(r$factors),
      no_factors_reason = r$no_factors_reason,
      no_factors_note = if (is.na(r$no_factors_reason)) NA_character_
                        else unname(FF_NO_FACTORS_NOTES[r$no_factors_reason]) %|na|% NA_character_
    )
  })
  list(
    schema_version = FORECAST_FACTORS_SCHEMA_VERSION,
    season = as.integer(season),
    generated_at = generated_at,
    unit = "points",
    margin_sigma = sigma,
    hca_points = hca,
    method = paste(
      "Each factor is one term of the forecast's projected margin in points (home perspective).",
      "The terms add up to projected_margin, and pnorm(projected_margin / margin_sigma) is home_win_probability."),
    games = I(rows)
  )
}

write_forecast_factors <- function(payload, path) {
  if (!dir.exists(dirname(path))) dir.create(dirname(path), recursive = TRUE)
  jsonlite::write_json(payload, path, auto_unbox = TRUE, na = "null", null = "null", digits = NA)
  invisible(path)
}

#' Reconcile a factors payload with the published forecasts.
#'
#' @param payload parsed forecast_factors.json (simplifyVector = FALSE)
#' @param matchups the `matchups` list of matchups_slates.json (simplifyVector = FALSE)
#' @return data frame, one row per forecast game: status is "ok", "no_factors" or
#'   a failure ("missing", "margin_mismatch", "probability_mismatch", "teams_mismatch",
#'   "bad_factor").
reconcile_forecast_factors <- function(payload, matchups, sigma,
                                       margin_tol = 0.006, prob_tol = 0.0006) {
  by_id <- setNames(payload$games, vapply(payload$games, function(x) as.character(x$game_id), ""))
  fc <- Filter(function(m) isTRUE(m$has_prediction), matchups)
  out <- lapply(fc, function(m) {
    id <- as.character(m$game_id)
    r <- by_id[[id]]
    row <- function(status, n = 0L, sum_pts = NA_real_, d_margin = NA_real_, d_prob = NA_real_)
      data.frame(game_id = id, game_date = m$game_date, basis = .ff_chr(m$projection_basis),
                 status = status, n_factors = n, factor_sum = sum_pts,
                 margin_diff = d_margin, prob_diff = d_prob, stringsAsFactors = FALSE)
    if (is.null(r)) return(row("missing"))
    if (!identical(r$home_team, m$home_team) || !identical(r$away_team, m$away_team)) return(row("teams_mismatch"))
    if (!isTRUE(all.equal(as.numeric(r$home_win_probability), as.numeric(m$home_win_prob))))
      return(row("probability_mismatch"))
    f <- r$factors
    if (length(f) == 0) return(row("no_factors"))
    ok <- vapply(f, function(x) is.character(x$key) && nzchar(x$label) && nzchar(x$description) &&
                   x$favors %in% c("home", "away") && is.numeric(x$size) && x$size > 0, logical(1))
    sizes <- vapply(f, function(x) as.numeric(x$size), numeric(1))
    if (!all(ok) || is.unsorted(rev(sizes))) return(row("bad_factor", length(f)))
    signed <- sum(vapply(f, function(x) if (identical(x$favors, "home")) x$size else -x$size, numeric(1)))
    d_margin <- signed - as.numeric(m$projected_margin)
    p_model <- pnorm(signed / sigma)
    d_prob <- p_model - as.numeric(m$home_win_prob)
    status <- if (abs(d_margin) > margin_tol) "margin_mismatch"
              else if (abs(d_prob) > prob_tol) "probability_mismatch"
              else "ok"
    row(status, length(f), signed, d_margin, d_prob)
  })
  do.call(rbind, out)
}
