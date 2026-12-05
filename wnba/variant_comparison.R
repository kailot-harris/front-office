# ==============================================================================
# variant_comparison.R - per-variant grading for the /variants page (Plan C)
#
# Every variant is graded with compute_classification_report() on exactly the
# games the production row is graded on. A variant whose game ids differ from
# production stops the build: there is no partial or pooled comparison.
#
# Pure base R.
# ==============================================================================

if (!exists("compute_classification_report", mode = "function", inherits = TRUE)) {
  .vc_cls_path <- if (file.exists("classification_metrics.R")) {
    "classification_metrics.R"
  } else if (exists("PROJECT_DIR", inherits = TRUE) &&
             file.exists(file.path(PROJECT_DIR, "classification_metrics.R"))) {
    file.path(PROJECT_DIR, "classification_metrics.R")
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

.wnba_holdout_production_probs <- function(box_df,
                                           game_ids,
                                           window_size = 12L,
                                           hca = 2.40,
                                           sigma = 14.0) {
  window_size <- as.integer(window_size)
  hca <- as.numeric(hca)
  sigma <- as.numeric(sigma)
  ids <- as.character(game_ids)
  b <- as.data.frame(box_df, stringsAsFactors = FALSE)
  need <- c(
    "game_id", "season", "game_date", "team_short_display_name",
    "team_home_away", "team_score", "opponent_team_score"
  )
  miss <- setdiff(need, names(b))
  if (length(miss) > 0L) {
    stop(sprintf("box_scores is missing: %s", paste(miss, collapse = ", ")), call. = FALSE)
  }

  gd <- as.Date(b$game_date)
  tm <- as.character(b$team_short_display_name)
  ssn <- as.integer(b$season)
  gid <- as.character(b$game_id)
  ha <- as.character(b$team_home_away)
  margin <- as.numeric(b$team_score) - as.numeric(b$opponent_team_score)

  ord <- order(tm, ssn, gd, gid, na.last = TRUE)
  tm_o <- tm[ord]
  ssn_o <- ssn[ord]
  gid_o <- gid[ord]
  ha_o <- ha[ord]
  m_o <- margin[ord]

  n <- length(ord)
  roll_o <- rep(NA_real_, n)
  key <- paste(tm_o, ssn_o, sep = "|")
  grp_starts <- which(c(TRUE, key[-1L] != key[-n]))
  grp_ends <- c(grp_starts[-1L] - 1L, n)
  for (g_idx in seq_along(grp_starts)) {
    s <- grp_starts[g_idx]
    e <- grp_ends[g_idx]
    vals <- m_o[s:e]
    k <- length(vals)
    lagged <- if (k > 1L) c(NA_real_, vals[-k]) else NA_real_
    r_vals <- rep(NA_real_, k)
    if (k > 1L) {
      for (i in 2:k) {
        lo <- max(1L, i - window_size)
        w <- lagged[lo:i]
        if (!all(is.na(w))) {
          r_vals[i] <- mean(w, na.rm = TRUE)
        }
      }
    }
    roll_o[s:e] <- r_vals
  }

  home_idx <- which(ha_o == "home")
  away_idx <- which(ha_o == "away")
  home_roll_lu <- stats::setNames(roll_o[home_idx], gid_o[home_idx])
  away_roll_lu <- stats::setNames(roll_o[away_idx], gid_o[away_idx])

  hr <- unname(home_roll_lu[ids])
  ar <- unname(away_roll_lu[ids])
  if (anyNA(hr) || anyNA(ar)) {
    bad <- ids[is.na(hr) | is.na(ar)]
    stop(sprintf(
      ".wnba_holdout_production_probs: missing rolling-margin inputs for %d game(s), e.g. %s",
      length(bad), bad[1L]
    ), call. = FALSE)
  }

  predicted_margin <- (hr - ar) + hca
  pmin(pmax(stats::pnorm(predicted_margin / sigma), 1e-4), 1 - 1e-4)
}

build_wnba_variant_comparison <- function(calib_df,
                                          ml_cv_obj,
                                          hyperparam_obj,
                                          holdout_pergame_df,
                                          box_df,
                                          window_size = 12L,
                                          hca = 2.40,
                                          sigma = 14.0,
                                          generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                                          sources = c(
                                            "tools/build_calibration_cache.R",
                                            "cache/model_calibration_input.rds",
                                            "cache/ml_benchmark_cv_results.rds",
                                            "cache/hyperparam_backtest_phase2_results.rds",
                                            "tools/build_model_benchmark_cache.R",
                                            "cache/model_benchmark_pergame.rds",
                                            "data/box_scores_cache.rds"
                                          )) {
  cal <- as.data.frame(calib_df, stringsAsFactors = FALSE)
  cal_need <- c("game_id", "season", "game_date", "home_team", "away_team", ".pred_Win", "target_home_win")
  if (!all(cal_need %in% names(cal))) {
    stop("calib_df is missing required columns", call. = FALSE)
  }
  cal_ord <- order(as.integer(cal$season), as.Date(cal$game_date), as.character(cal$game_id))
  cal <- cal[cal_ord, , drop = FALSE]

  prod_loso <- data.frame(
    game_id   = as.character(cal$game_id),
    p_home    = as.numeric(cal$.pred_Win),
    home_won  = as.integer(as.character(cal$target_home_win) == "Win"),
    home_team = as.character(cal$home_team),
    away_team = as.character(cal$away_team),
    period    = as.character(as.integer(cal$season)),
    stringsAsFactors = FALSE
  )

  rf_base <- as.data.frame(ml_cv_obj$baseline_oof_table, stringsAsFactors = FALSE)
  rf_imp <- as.data.frame(ml_cv_obj$improved_oof_table, stringsAsFactors = FALSE)
  ta <- as.data.frame(hyperparam_obj$track_a$oof_table, stringsAsFactors = FALSE)
  ta_pred_margin <- as.numeric(ta$actual_margin) - as.numeric(ta$oof_residual)

  loso_variants <- list(
    list(
      id         = "rf_baseline_loso",
      name       = "Random Forest baseline",
      family     = "Random Forest",
      provenance = "research_backtest",
      game_id    = as.character(rf_base$game_id),
      p_home     = as.numeric(rf_base$.pred_Win)
    ),
    list(
      id         = "rf_embeddings_loso",
      name       = "Random Forest + embedding similarity",
      family     = "Random Forest",
      provenance = "research_backtest",
      game_id    = as.character(rf_imp$game_id),
      p_home     = as.numeric(rf_imp$.pred_Win)
    ),
    list(
      id         = "track_a_margin_loso",
      name       = "Track A damped rolling-margin model",
      family     = "Rolling margin",
      provenance = "research_backtest",
      game_id    = as.character(ta$game_id),
      p_home     = stats::pnorm(ta_pred_margin / as.numeric(sigma))
    )
  )

  pop_loso <- compute_variant_comparison(
    rows_by_variant = loso_variants,
    production_rows = prod_loso,
    population = list(
      id    = "loso_2019_2026",
      label = "2019-2026 seasons, leave-one-season-out",
      note  = paste(
        "All four rows are graded on the exact 1,902 games in the 2019-2026",
        "calibration set (through August 30, 2026), matching the calibration",
        "accuracy on Diagnostics. Track A converts its out-of-fold predicted",
        "margin (actual_margin - oof_residual) to win probability via",
        "WNBA_MARGIN_SIGMA (home forecast when margin >= 0)."
      )
    ),
    production = list(
      id     = "production_loso",
      name   = "Production rolling-margin formula",
      family = NULL
    )
  )

  bg <- as.data.frame(holdout_pergame_df, stringsAsFactors = FALSE)
  hold_need <- c("model", "game_id", "game_date", "home_team", "away_team", "target_home_win", "home_win_prob")
  if (!all(hold_need %in% names(bg))) {
    stop("holdout_pergame_df is missing required columns", call. = FALSE)
  }
  lr <- bg[as.character(bg$model) == "Logistic Regression", , drop = FALSE]
  rf <- bg[as.character(bg$model) == "Random Forest", , drop = FALSE]
  xg <- bg[as.character(bg$model) == "XGBoost", , drop = FALSE]
  if (nrow(lr) == 0L || nrow(rf) == 0L || nrow(xg) == 0L) {
    stop("holdout_pergame_df must contain Logistic Regression, Random Forest, and XGBoost rows", call. = FALSE)
  }

  lr_ord <- order(as.Date(lr$game_date), as.character(lr$game_id))
  spine <- lr[lr_ord, , drop = FALSE]
  spine_dates <- as.Date(spine$game_date)
  prod_holdout_p <- .wnba_holdout_production_probs(
    box_df      = box_df,
    game_ids    = spine$game_id,
    window_size = window_size,
    hca         = hca,
    sigma       = sigma
  )

  prod_holdout <- data.frame(
    game_id   = as.character(spine$game_id),
    p_home    = prod_holdout_p,
    home_won  = as.integer(spine$target_home_win),
    home_team = as.character(spine$home_team),
    away_team = as.character(spine$away_team),
    period    = format(spine_dates, "%b %Y"),
    stringsAsFactors = FALSE
  )

  holdout_variants <- list(
    list(
      id         = "logistic_regression_2026",
      name       = "Logistic regression",
      family     = NULL,
      provenance = "research_backtest",
      game_id    = as.character(lr$game_id),
      p_home     = as.numeric(lr$home_win_prob)
    ),
    list(
      id         = "random_forest_2026",
      name       = "Random Forest",
      family     = NULL,
      provenance = "research_backtest",
      game_id    = as.character(rf$game_id),
      p_home     = as.numeric(rf$home_win_prob)
    ),
    list(
      id         = "xgboost_2026",
      name       = "XGBoost",
      family     = NULL,
      provenance = "research_backtest",
      game_id    = as.character(xg$game_id),
      p_home     = as.numeric(xg$home_win_prob)
    )
  )

  pop_holdout <- compute_variant_comparison(
    rows_by_variant = holdout_variants,
    production_rows = prod_holdout,
    population = list(
      id    = "holdout_2026",
      label = "2026 season holdout",
      note  = sprintf(
        paste(
          "Graded on the %d holdout games from May through October 2026",
          "(trained on 2019-2025 with rolling window %d). Production accuracy",
          "here differs from the 1,902-game Diagnostics headline because this",
          "set covers 2026 only, including September and October postseason",
          "games added after the 2019-2026 calibration snapshot."
        ),
        nrow(spine),
        as.integer(window_size)
      )
    ),
    production = list(
      id     = "production_holdout_2026",
      name   = "Production rolling-margin formula",
      family = NULL
    )
  )

  list(
    generated_at = generated_at,
    populations  = list(pop_loso, pop_holdout),
    generatedAt  = generated_at,
    sources      = as.list(sources)
  )
}

write_wnba_variant_comparison <- function(out_path = NULL,
                                          cache_dir = NULL,
                                          box_path = NULL,
                                          window_size = NULL,
                                          hca = NULL,
                                          sigma = NULL,
                                          generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                                          strict = TRUE) {
  if (is.null(out_path)) {
    out_path <- if (exists("WEB_JSON_VARIANT_COMPARISON", inherits = TRUE)) {
      get("WEB_JSON_VARIANT_COMPARISON", inherits = TRUE)
    } else {
      file.path("web", "public", "data", "variant_comparison.json")
    }
  }
  if (is.null(cache_dir)) {
    cache_dir <- if (exists("CACHE_DIR", inherits = TRUE)) {
      get("CACHE_DIR", inherits = TRUE)
    } else {
      "cache"
    }
  }
  if (is.null(box_path)) {
    box_path <- if (exists("CACHE_TEAM_BOX", inherits = TRUE)) {
      get("CACHE_TEAM_BOX", inherits = TRUE)
    } else {
      file.path("data", "box_scores_cache.rds")
    }
  }
  if (is.null(window_size)) {
    window_size <- if (exists("ROLLING_WINDOW_SIZE", inherits = TRUE)) {
      as.integer(get("ROLLING_WINDOW_SIZE", inherits = TRUE))
    } else {
      12L
    }
  }
  if (is.null(hca)) {
    hca <- if (exists("WNBA_HCA", inherits = TRUE)) {
      as.numeric(get("WNBA_HCA", inherits = TRUE))
    } else {
      2.40
    }
  }
  if (is.null(sigma)) {
    sigma <- if (exists("WNBA_MARGIN_SIGMA", inherits = TRUE)) {
      as.numeric(get("WNBA_MARGIN_SIGMA", inherits = TRUE))
    } else {
      14.0
    }
  }

  req <- list(
    calib    = file.path(cache_dir, "model_calibration_input.rds"),
    ml_cv    = file.path(cache_dir, "ml_benchmark_cv_results.rds"),
    hyp      = file.path(cache_dir, "hyperparam_backtest_phase2_results.rds"),
    holdout  = file.path(cache_dir, "model_benchmark_pergame.rds"),
    box      = box_path
  )
  missing_files <- unlist(req)[!file.exists(unlist(req))]
  if (length(missing_files) > 0L) {
    msg <- sprintf("write_wnba_variant_comparison: missing cache(s): %s", paste(missing_files, collapse = ", "))
    if (isTRUE(strict)) stop(msg, call. = FALSE)
    warning(msg)
    payload <- list(
      generated_at = generated_at,
      populations  = list(),
      generatedAt  = generated_at,
      sources      = as.list(character(0))
    )
  } else {
    payload <- build_wnba_variant_comparison(
      calib_df           = readRDS(req$calib),
      ml_cv_obj          = readRDS(req$ml_cv),
      hyperparam_obj     = readRDS(req$hyp),
      holdout_pergame_df = readRDS(req$holdout),
      box_df             = readRDS(req$box),
      window_size        = window_size,
      hca                = hca,
      sigma              = sigma,
      generated_at       = generated_at
    )
  }

  dir.create(dirname(out_path), recursive = TRUE, showWarnings = FALSE)
  txt <- jsonlite::toJSON(payload, pretty = TRUE, auto_unbox = TRUE,
                          na = "null", null = "null", digits = 6)
  con <- file(out_path, open = "wb")
  on.exit(close(con), add = TRUE)
  writeBin(charToRaw(paste0(gsub("\r\n", "\n", as.character(txt)), "\n")), con)
  invisible(payload)
}
