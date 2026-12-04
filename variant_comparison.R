# ==============================================================================
# variant_comparison.R - per-variant grading for the /variants page (Plan C)
#
# Every variant is graded with compute_classification_report() on exactly the
# games the production row is graded on. A variant whose game ids differ from
# production stops the build: there is no partial or pooled comparison.
#
# Pure base R. Used by tools/export_web_data.R, which writes
# web/public/data/variant_comparison.json (serialize with na = "null").
# ==============================================================================

if (!exists("compute_classification_report", mode = "function", inherits = TRUE)) {
  .vc_cls_path <- if (file.exists("classification_metrics.R")) {
    "classification_metrics.R"
  } else if (exists("MLB_ROOT_DIR", inherits = TRUE) &&
             file.exists(file.path(MLB_ROOT_DIR, "classification_metrics.R"))) {
    file.path(MLB_ROOT_DIR, "classification_metrics.R")
  } else {
    NULL
  }
  if (!is.null(.vc_cls_path)) {
    source(.vc_cls_path, local = TRUE)
  }
}

VARIANT_PROVENANCE <- c("production", "research_backtest", "component_signal")

#' 95% Wilson score interval for a proportion.
#'
#' @param correct Number of correct forecasts.
#' @param n Number of graded games.
#' @return list(low, high) rounded to 4 decimals, or NA when n is 0.
wilson_interval <- function(correct, n) {
  n <- as.numeric(n)
  correct <- as.numeric(correct)
  if (length(n) != 1L || is.na(n) || n <= 0) {
    return(NA)
  }
  if (is.na(correct) || correct < 0 || correct > n) {
    stop("wilson_interval: correct must be between 0 and n", call. = FALSE)
  }
  z <- stats::qnorm(0.975)
  p <- correct / n
  denom <- 1 + z^2 / n
  centre <- p + z^2 / (2 * n)
  half <- z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2))
  list(
    low  = round(max(0, (centre - half) / denom), 4),
    high = round(min(1, (centre + half) / denom), 4)
  )
}

.variant_entry <- function(id, name, family, provenance, report) {
  if (!provenance %in% VARIANT_PROVENANCE) {
    stop(sprintf("Variant '%s': unknown provenance '%s'", id, provenance), call. = FALSE)
  }
  correct <- report$matrix$tp + report$matrix$tn
  list(
    id               = as.character(id),
    name             = as.character(name),
    family           = if (is.null(family)) NA_character_ else as.character(family),
    provenance       = provenance,
    classification   = report,
    accuracyInterval = wilson_interval(correct, report$games)
  )
}

#' Grade a set of variants against production on the same games.
#'
#' @param rows_by_variant List of variants, each a list with id, name,
#'   family (or NULL), provenance, game_id and p_home (one per game).
#' @param production_rows Data frame with game_id, p_home, home_won,
#'   home_team, away_team and period, in the order breakdown periods should
#'   appear. Its p_home is the production forecast.
#' @param population List with id, label and note (note may be NA).
#' @param production Named list with id, name and family for the production row.
#' @return One population block: list(id, label, games, note, variants), with
#'   the production row first.
compute_variant_comparison <- function(rows_by_variant,
                                       production_rows,
                                       population,
                                       production) {
  pr <- as.data.frame(production_rows, stringsAsFactors = FALSE)
  needed <- c("game_id", "p_home", "home_won", "home_team", "away_team", "period")
  missing_cols <- setdiff(needed, names(pr))
  if (length(missing_cols) > 0L) {
    stop(sprintf("production_rows is missing: %s", paste(missing_cols, collapse = ", ")), call. = FALSE)
  }
  prod_ids <- as.character(pr$game_id)
  if (anyNA(prod_ids) || anyDuplicated(prod_ids) > 0L) {
    stop("production_rows game ids must be unique and present", call. = FALSE)
  }

  grade <- function(p) {
    compute_classification_report(
      p_home    = p,
      home_won  = pr$home_won,
      home_team = pr$home_team,
      away_team = pr$away_team,
      period    = pr$period
    )
  }

  prod_entry <- .variant_entry(
    production$id, production$name, production$family, "production", grade(pr$p_home)
  )

  others <- lapply(rows_by_variant, function(v) {
    ids <- as.character(v$game_id)
    if (length(ids) != length(v$p_home)) {
      stop(sprintf("Variant '%s': game_id and p_home lengths differ", v$id), call. = FALSE)
    }
    if (anyDuplicated(ids) > 0L || !setequal(ids, prod_ids) || length(ids) != length(prod_ids)) {
      stop(sprintf(
        "Variant '%s' is not graded on the production games (%d variant ids, %d production ids, %d in common)",
        v$id, length(unique(ids)), length(prod_ids), length(intersect(ids, prod_ids))
      ), call. = FALSE)
    }
    p_aligned <- as.numeric(v$p_home)[match(prod_ids, ids)]
    .variant_entry(v$id, v$name, v$family, v$provenance, grade(p_aligned))
  })

  list(
    id       = as.character(population$id),
    label    = as.character(population$label),
    games    = prod_entry$classification$games,
    note     = if (is.null(population$note)) NA_character_ else as.character(population$note),
    variants = c(list(prod_entry), others)
  )
}

.elo_logistic <- function(home_elo, away_elo) {
  1 / (1 + 10^(-(home_elo - away_elo) / 400))
}

#' Build variant_comparison.json content from the walk-forward Elo history.
#'
#' Production is the published home_win_prob (starting-pitcher adjusted Elo).
#' The one variant is the same logistic formula on the base Elo ratings, i.e.
#' production without the starting-pitcher adjustment.
#'
#' @param elo_hist Data frame from cache/ratings/mlb_elo_history.rds.
#' @param generated_at ISO timestamp string.
#' @return list(populations, generatedAt, sources).
build_mlb_variant_comparison <- function(elo_hist, generated_at) {
  sources <- list(
    "cache/ratings/mlb_elo_history.rds",
    "mlb_elo_engine.R",
    "variant_comparison.R"
  )
  h <- as.data.frame(elo_hist, stringsAsFactors = FALSE)
  needed <- c("game_pk", "game_date", "home_team_name", "away_team_name",
              "home_won", "home_win_prob", "base_home_elo", "base_away_elo")
  if (nrow(h) == 0L || length(setdiff(needed, names(h))) > 0L) {
    return(list(populations = list(), generatedAt = generated_at, sources = sources))
  }
  h <- h[!is.na(h$home_win_prob) & !is.na(h$home_won), , drop = FALSE]
  if (nrow(h) == 0L) {
    return(list(populations = list(), generatedAt = generated_at, sources = sources))
  }

  d <- suppressWarnings(as.Date(substr(as.character(h$game_date), 1, 10)))
  ord <- order(d, na.last = TRUE)
  h <- h[ord, , drop = FALSE]
  d <- d[ord]

  # One forecast per history row. The key adds the start time because a
  # game_pk can appear on more than one row (a resumed game); the published
  # diagnostics grade every row, so the comparison does too.
  row_key <- paste(h$game_pk, h$game_date, sep = "@")

  production_rows <- data.frame(
    game_id   = row_key,
    p_home    = h$home_win_prob,
    home_won  = as.integer(h$home_won),
    home_team = as.character(h$home_team_name),
    away_team = as.character(h$away_team_name),
    period    = ifelse(is.na(d), "All", format(d, "%b %Y")),
    stringsAsFactors = FALSE
  )

  season <- suppressWarnings(max(as.integer(format(d, "%Y")), na.rm = TRUE))
  label <- if (is.finite(season)) {
    sprintf("%d season, walk-forward", season)
  } else {
    "Walk-forward season"
  }

  base_elo <- list(
    id         = "base_elo",
    name       = "Elo without the starting-pitcher adjustment",
    family     = NULL,
    provenance = "component_signal",
    game_id    = row_key,
    p_home     = .elo_logistic(h$base_home_elo, h$base_away_elo)
  )

  pop <- compute_variant_comparison(
    rows_by_variant = list(base_elo),
    production_rows = production_rows,
    population = list(id = "walk_forward", label = label, note = NA_character_),
    production = list(id = "starting_pitcher_elo", name = "Starting-pitcher Elo (production)", family = NULL)
  )

  list(populations = list(pop), generatedAt = generated_at, sources = sources)
}
