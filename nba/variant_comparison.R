# ==============================================================================
# variant_comparison.R - per-variant grading for the /variants page (Plan C)
#
# Every variant is graded with compute_classification_report() on exactly the
# games the production row is graded on. A variant whose game ids differ from
# production stops the build: there is no partial or pooled comparison.
#
# Pure base R. Used by accuracy_governance.R, which writes
# web/public/data/variant_comparison.json (serialize with na = "null").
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

# ==============================================================================
# NBA-specific builder (NBA_analytics#357)
#
# Weight provenance: git log -S PWP_WEIGHTS -- tools/project_week_predictions.R
# proves PWP_WEIGHTS was introduced on 2026-11-15 (commit 15decf54) and never
# changed since. Rows logged before that timestamp cannot be vouched for by
# today's PWP_WEIGHTS constant and are excluded from component reconstruction.
# ==============================================================================

NBA_PWP_WEIGHTS_EFFECTIVE_UTC <- as.POSIXct("2026-11-15 00:00:00", tz = "UTC")

NBA_VARIANT_SPECS <- list(
  list(id = "component_bottom_up",    weight_key = "bottom_up",    col = "comp_bottom_up",    name = "Bottom-Up BPM",         family = "Component signal"),
  list(id = "component_rapm",         weight_key = "rapm",         col = "comp_rapm",         name = "Possession-Level RAPM", family = "Component signal"),
  list(id = "component_shot_fatigue", weight_key = "shot_fatigue", col = "comp_shot_fatigue", name = "Shot Quality & Fatigue", family = "Component signal"),
  list(id = "component_embeddings",   weight_key = "embeddings",   col = "comp_embeddings",   name = "16-D Embeddings",        family = "Component signal")
)

read_pwp_weights <- function(path = NULL) {
  if (is.null(path)) {
    path <- if (file.exists("tools/project_week_predictions.R")) {
      "tools/project_week_predictions.R"
    } else if (exists("PROJECT_DIR", inherits = TRUE) &&
               file.exists(file.path(PROJECT_DIR, "tools", "project_week_predictions.R"))) {
      file.path(PROJECT_DIR, "tools", "project_week_predictions.R")
    } else {
      stop("read_pwp_weights: cannot locate tools/project_week_predictions.R", call. = FALSE)
    }
  }
  exprs <- parse(file = path, keep.source = FALSE)
  env <- new.env(parent = baseenv())
  found <- FALSE
  for (e in exprs) {
    if (is.call(e) && identical(e[[1]], as.name("<-")) &&
        identical(e[[2]], as.name("PWP_WEIGHTS"))) {
      eval(e, envir = env)
      found <- TRUE
      break
    }
  }
  if (!found || !exists("PWP_WEIGHTS", envir = env, inherits = FALSE)) {
    stop("read_pwp_weights: PWP_WEIGHTS assignment not found in ", path, call. = FALSE)
  }
  w <- get("PWP_WEIGHTS", envir = env, inherits = FALSE)
  req <- vapply(NBA_VARIANT_SPECS, `[[`, "", "weight_key")
  if (!is.numeric(w) || is.null(names(w)) || !all(req %in% names(w))) {
    stop("read_pwp_weights: invalid PWP_WEIGHTS structure", call. = FALSE)
  }
  w <- w[req]
  if (any(!is.finite(w)) || any(w <= 0)) {
    stop("read_pwp_weights: weights must be finite and positive", call. = FALSE)
  }
  w
}

.vc_parse_posix_utc <- function(x) {
  if (inherits(x, "POSIXt")) {
    out <- as.POSIXct(x)
    attr(out, "tzone") <- "UTC"
    return(out)
  }
  chr <- trimws(as.character(x))
  chr <- sub("Z$", "", sub("T", " ", chr, fixed = TRUE))
  suppressWarnings(as.POSIXct(chr, format = "%Y-%m-%d %H:%M:%S", tz = "UTC"))
}

build_nba_variant_comparison <- function(log_df,
                                         generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                                         weights = NULL,
                                         effective_utc = NBA_PWP_WEIGHTS_EFFECTIVE_UTC,
                                         sources = c("cache/prediction_accuracy_log.rds", "tools/project_week_predictions.R")) {
  if (is.null(weights)) weights <- read_pwp_weights()

  if (!is.data.frame(log_df) || nrow(log_df) == 0L) {
    return(list(
      generated_at = generated_at,
      populations  = list(),
      generatedAt  = generated_at,
      sources      = as.list(sources)
    ))
  }

  req_cols <- c("game_id", "game_date", "home_team", "away_team",
                "predicted_home_win_prob", "actual_winner", "status", "log_source",
                "prediction_timestamp", "comp_bottom_up", "comp_rapm",
                "comp_shot_fatigue", "comp_embeddings", "comp_home_court",
                "comp_schedule", "sigma_game")
  if (!all(req_cols %in% names(log_df))) {
    return(list(
      generated_at = generated_at,
      populations  = list(),
      generatedAt  = generated_at,
      sources      = as.list(sources)
    ))
  }

  # Strict population boundary: BACKTEST_SEEDED and BACKTEST_PREWEEK never enter.
  genuine_resolved <- log_df[
    !is.na(log_df$log_source) & log_df$log_source == "LOGGED_PREGAME" &
      !is.na(log_df$status) & log_df$status == "RESOLVED" &
      !is.na(log_df$predicted_home_win_prob) & is.finite(log_df$predicted_home_win_prob) &
      !is.na(log_df$actual_winner) & nzchar(as.character(log_df$actual_winner)),
    ,
    drop = FALSE
  ]
  n_total_genuine <- nrow(genuine_resolved)

  pts <- .vc_parse_posix_utc(genuine_resolved$prediction_timestamp)
  vouched <- !is.na(pts) & pts >= effective_utc

  comp_cols <- c("comp_bottom_up", "comp_rapm", "comp_shot_fatigue", "comp_embeddings",
                 "comp_home_court", "sigma_game")
  finite_comps <- rep(TRUE, nrow(genuine_resolved))
  for (cn in comp_cols) {
    v <- suppressWarnings(as.numeric(genuine_resolved[[cn]]))
    finite_comps <- finite_comps & is.finite(v)
  }
  finite_comps <- finite_comps & (suppressWarnings(as.numeric(genuine_resolved$sigma_game)) > 0)

  sub <- genuine_resolved[vouched & finite_comps, , drop = FALSE]
  if (nrow(sub) == 0L) {
    return(list(
      generated_at = generated_at,
      populations  = list(),
      generatedAt  = generated_at,
      sources      = as.list(sources)
    ))
  }

  gd <- suppressWarnings(as.Date(sub$game_date))
  ord <- order(is.na(gd), gd, as.character(sub$game_id))
  sub <- sub[ord, , drop = FALSE]
  gd <- gd[ord]

  sched_raw <- suppressWarnings(as.numeric(sub$comp_schedule))
  n_sched_na <- as.integer(sum(is.na(sched_raw) | !is.finite(sched_raw)))
  sched0 <- ifelse(is.na(sched_raw) | !is.finite(sched_raw), 0, sched_raw)
  hca <- as.numeric(sub$comp_home_court)
  sig <- as.numeric(sub$sigma_game)

  period_labels <- ifelse(!is.na(gd), format(gd, "%b %Y"), "")
  prod_rows <- data.frame(
    game_id   = as.character(sub$game_id),
    p_home    = as.numeric(sub$predicted_home_win_prob),
    home_won  = as.integer(as.character(sub$actual_winner) == as.character(sub$home_team)),
    home_team = as.character(sub$home_team),
    away_team = as.character(sub$away_team),
    period    = period_labels,
    stringsAsFactors = FALSE
  )

  rows_by_variant <- lapply(NBA_VARIANT_SPECS, function(sp) {
    comp_val <- as.numeric(sub[[sp$col]])
    w <- as.numeric(weights[[sp$weight_key]])
    margin <- comp_val / w + hca + sched0
    p_home <- stats::pnorm(margin / sig)
    list(
      id         = sp$id,
      name       = sp$name,
      family     = sp$family,
      provenance = "component_signal",
      game_id    = prod_rows$game_id,
      p_home     = p_home
    )
  })

  eff_date <- format(effective_utc, "%Y-%m-%d", tz = "UTC")
  sched_note <- if (n_sched_na > 0L) {
    sprintf("%d of these %d games lacked travel schedule context (comp_schedule NA) and omitted that term as 0, matching project_week_predictions.R.", n_sched_na, nrow(sub))
  } else {
    sprintf("All %d games carried finite schedule context (comp_schedule NA count: 0; NA is treated as 0 when absent, matching project_week_predictions.R).", nrow(sub))
  }

  note <- sprintf(
    "Graded on %d of %d resolved pre-game forecasts with logged component snapshots (logged from %s onward, using PWP_WEIGHTS read from tools/project_week_predictions.R). Each component variant reconstructs margin = comp_X / weight_X + comp_home_court + comp_schedule, so every row is a component signal graded on identical games; earlier pre-game games and seeded/pre-week backtests stay excluded. %s",
    nrow(sub), n_total_genuine, eff_date, sched_note
  )

  pop <- compute_variant_comparison(
    rows_by_variant = rows_by_variant,
    production_rows = prod_rows,
    population = list(
      id    = "genuine_component_logged",
      label = "2026-27 season, pre-game logged with component signals",
      note  = note
    ),
    production = list(
      id     = "ensemble_production",
      name   = "Ensemble (Production)",
      family = "Production"
    )
  )

  list(
    generated_at = generated_at,
    populations  = list(pop),
    generatedAt  = generated_at,
    sources      = as.list(sources)
  )
}

write_nba_variant_comparison <- function(log_df = NULL,
                                         log_path = NULL,
                                         out_path = NULL,
                                         weights_path = NULL,
                                         generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")) {
  if (is.null(log_df)) {
    if (is.null(log_path)) {
      log_path <- if (exists("CACHE_PREDICTION_LOG", inherits = TRUE)) {
        get("CACHE_PREDICTION_LOG", inherits = TRUE)
      } else {
        file.path("cache", "prediction_accuracy_log.rds")
      }
    }
    if (!file.exists(log_path)) {
      stop(sprintf("write_nba_variant_comparison: log not found at %s", log_path), call. = FALSE)
    }
    log_df <- readRDS(log_path)
  }
  if (is.null(out_path)) {
    out_path <- if (exists("WEB_JSON_VARIANT_COMPARISON", inherits = TRUE)) {
      get("WEB_JSON_VARIANT_COMPARISON", inherits = TRUE)
    } else {
      file.path("web", "public", "data", "variant_comparison.json")
    }
  }
  weights <- read_pwp_weights(weights_path)
  payload <- build_nba_variant_comparison(log_df, generated_at = generated_at, weights = weights)
  dir.create(dirname(out_path), recursive = TRUE, showWarnings = FALSE)
  txt <- jsonlite::toJSON(payload, pretty = TRUE, auto_unbox = TRUE,
                          na = "null", null = "null", digits = 6)
  con <- file(out_path, open = "wb")
  on.exit(close(con), add = TRUE)
  writeBin(charToRaw(paste0(gsub("\r\n", "\n", as.character(txt)), "\n")), con)
  invisible(payload)
}
