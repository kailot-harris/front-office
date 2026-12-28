# ==============================================================================
# variant_comparison.R - per-variant grading for the /variants page (Plan C)
#
# Every variant is graded with compute_classification_report() on exactly the
# games the production row is graded on. A variant whose game ids differ from
# production stops the build: there is no partial or pooled comparison.
#
# Pure base R. The NFL builder also needs config.R (current_team_code()).
# ==============================================================================

if (!exists("compute_classification_report", mode = "function", inherits = TRUE)) {
  .vc_cls_path <- if (file.exists("classification_metrics.R")) {
    "classification_metrics.R"
  } else if (file.exists(file.path("..", "classification_metrics.R"))) {
    file.path("..", "classification_metrics.R")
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

# ==============================================================================
# NFL-specific builder (NFL_analytics#276)
# ==============================================================================

NFL_VARIANT_CATALOG <- list(
  prod_ridge_elo_2model = list(
    name = "Production 2-Model Ensemble (Ridge + Elo)",
    family = "Production",
    provenance = "production"
  ),
  baseline_k3.6 = list(
    name = "EPA Shrinkage Baseline (K = 3.6)",
    family = "Baseline",
    provenance = "research_backtest"
  ),
  qb_injury_only = list(
    name = "EPA Shrinkage Baseline (+ QB injury)",
    family = "Baseline",
    provenance = "research_backtest"
  ),
  phase1_combined = list(
    name = "EPA Shrinkage Baseline (+ Phase 1)",
    family = "Baseline",
    provenance = "research_backtest"
  ),
  ridge_only = list(
    name = "Ridge Massey",
    family = "Ridge",
    provenance = "research_backtest"
  ),
  ridge_phase1_combined = list(
    name = "Ridge Massey (+ Phase 1)",
    family = "Ridge",
    provenance = "research_backtest"
  ),
  ridge_situational_only = list(
    name = "Ridge Massey, situational EPA",
    family = "Ridge",
    provenance = "research_backtest"
  ),
  ridge_situational_phase1_combined = list(
    name = "Ridge Massey, situational EPA (+ Phase 1)",
    family = "Ridge",
    provenance = "research_backtest"
  ),
  ridge_participation_only = list(
    name = "Ridge Massey, participation features",
    family = "Ridge",
    provenance = "research_backtest"
  ),
  ridge_participation_phase1_combined = list(
    name = "Ridge Massey, participation features (+ Phase 1)",
    family = "Ridge",
    provenance = "research_backtest"
  ),
  elo_mov = list(
    name = "Elo, margin of victory",
    family = "Elo",
    provenance = "research_backtest"
  ),
  elo_phase1_combined = list(
    name = "Elo, margin of victory (+ Phase 1)",
    family = "Elo",
    provenance = "research_backtest"
  ),
  kalman_pure = list(
    name = "Kalman state-space filter",
    family = "Kalman",
    provenance = "research_backtest"
  ),
  kalman_phase1_combined = list(
    name = "Kalman state-space filter (+ Phase 1)",
    family = "Kalman",
    provenance = "research_backtest"
  ),
  ensemble_ridge_elo = list(
    name = "Ridge + Elo ensemble (+ Phase 1)",
    family = "Ensembles",
    provenance = "research_backtest"
  ),
  ensemble_ridge_situational_elo = list(
    name = "Ridge situational + Elo ensemble (+ Phase 1)",
    family = "Ensembles",
    provenance = "research_backtest"
  ),
  ensemble_ridge_elo_kalman = list(
    name = "Ridge + Elo + Kalman ensemble (+ Phase 1)",
    family = "Ensembles",
    provenance = "research_backtest"
  ),
  gbm_stack = list(
    name = "Gradient boosted trees (GBM stack)",
    family = "GBM",
    provenance = "research_backtest"
  )
)

.nfl_variant_id <- function(cand) {
  # Normalize candidate key to ^[a-z0-9_]+$ matching VariantComparisonSchema.
  gsub("[^a-z0-9_]+", "_", tolower(cand))
}

build_nfl_variant_comparison <- function(pergame_df,
                                         generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                                         sources = c("cache/model_comparison_pergame.rds", "tools/model_backtest_harness.R")) {
  if (is.null(pergame_df) || !is.data.frame(pergame_df) || nrow(pergame_df) == 0L) {
    return(list(
      generated_at = generated_at,
      populations  = list(),
      generatedAt  = generated_at,
      sources      = as.list(sources)
    ))
  }

  req_cols <- c("candidate", "game_id", "season", "week",
                "home_team", "away_team", "home_win", "home_win_prob")
  miss_cols <- setdiff(req_cols, names(pergame_df))
  if (length(miss_cols) > 0L) {
    stop(sprintf("build_nfl_variant_comparison: missing column(s): %s", paste(miss_cols, collapse = ", ")), call. = FALSE)
  }

  cands_found <- unique(as.character(pergame_df$candidate))
  unknown <- setdiff(cands_found, names(NFL_VARIANT_CATALOG))
  if (length(unknown) > 0L) {
    stop(sprintf("build_nfl_variant_comparison: uncataloged candidate(s): %s", paste(unknown, collapse = ", ")), call. = FALSE)
  }
  if (!"prod_ridge_elo_2model" %in% cands_found) {
    stop("build_nfl_variant_comparison: production candidate 'prod_ridge_elo_2model' is absent", call. = FALSE)
  }

  prod_sub <- pergame_df[pergame_df$candidate == "prod_ridge_elo_2model", , drop = FALSE]
  ord <- order(as.integer(prod_sub$season), as.integer(prod_sub$week), as.character(prod_sub$game_id))
  prod_sub <- prod_sub[ord, , drop = FALSE]

  # The per-game cache keeps the schedule's code of the season (OAK, SD, STL); the team
  # breakdown lists each club once, under today's code.
  prod_rows <- data.frame(
    game_id   = as.character(prod_sub$game_id),
    p_home    = as.numeric(prod_sub$home_win_prob),
    home_won  = as.integer(prod_sub$home_win),
    home_team = current_team_code(prod_sub$home_team),
    away_team = current_team_code(prod_sub$away_team),
    period    = as.character(prod_sub$season),
    stringsAsFactors = FALSE
  )

  other_names <- setdiff(names(NFL_VARIANT_CATALOG), "prod_ridge_elo_2model")
  other_names <- other_names[other_names %in% cands_found]
  rows_by_variant <- lapply(other_names, function(cn) {
    meta <- NFL_VARIANT_CATALOG[[cn]]
    sub <- pergame_df[pergame_df$candidate == cn, , drop = FALSE]
    list(
      id         = .nfl_variant_id(cn),
      name       = meta$name,
      family     = meta$family,
      provenance = meta$provenance,
      game_id    = as.character(sub$game_id),
      p_home     = as.numeric(sub$home_win_prob)
    )
  })

  n_exact_half <- sum(is.finite(prod_rows$p_home) & prod_rows$p_home == 0.5)
  seasons <- sort(unique(as.integer(prod_sub$season)))
  note <- sprintf(
    "All %d harness candidates graded on the same %d walk-forward games (%d-%d). Home team is the forecast winner at p >= 0.5 (%d games at exactly 0.5 for production); the 17 non-production models are research backtests grouped by family.",
    length(other_names) + 1L, nrow(prod_rows), min(seasons), max(seasons), n_exact_half
  )

  prod_meta <- NFL_VARIANT_CATALOG[["prod_ridge_elo_2model"]]
  pop <- compute_variant_comparison(
    rows_by_variant = rows_by_variant,
    production_rows = prod_rows,
    population = list(
      id    = "nfl_walkforward_2003_2025",
      label = sprintf("%d-%d seasons, walk-forward backtest", min(seasons), max(seasons)),
      note  = note
    ),
    production = list(
      id     = .nfl_variant_id("prod_ridge_elo_2model"),
      name   = prod_meta$name,
      family = prod_meta$family
    )
  )

  list(
    generated_at = generated_at,
    populations  = list(pop),
    generatedAt  = generated_at,
    sources      = as.list(sources)
  )
}

write_nfl_variant_comparison <- function(pergame_path = NULL,
                                         out_path = NULL,
                                         generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")) {
  if (is.null(pergame_path)) {
    cache_dir <- if (exists("CACHE_DIR", inherits = TRUE)) get("CACHE_DIR", inherits = TRUE) else "cache"
    pergame_path <- file.path(cache_dir, "model_comparison_pergame.rds")
  }
  if (!file.exists(pergame_path)) {
    stop(sprintf("write_nfl_variant_comparison: per-game cache missing at %s", pergame_path), call. = FALSE)
  }
  if (is.null(out_path)) {
    out_path <- if (exists("WEB_JSON_VARIANT_COMPARISON", inherits = TRUE)) {
      get("WEB_JSON_VARIANT_COMPARISON", inherits = TRUE)
    } else {
      file.path("web", "public", "data", "variant_comparison.json")
    }
  }
  pergame <- readRDS(pergame_path)
  payload <- build_nfl_variant_comparison(pergame, generated_at = generated_at)
  dir.create(dirname(out_path), recursive = TRUE, showWarnings = FALSE)
  txt <- jsonlite::toJSON(payload, pretty = TRUE, auto_unbox = TRUE,
                          na = "null", null = "null", digits = 6)
  con <- file(out_path, open = "wb")
  on.exit(close(con), add = TRUE)
  writeBin(charToRaw(paste0(gsub("\r\n", "\n", as.character(txt)), "\n")), con)
  invisible(payload)
}
