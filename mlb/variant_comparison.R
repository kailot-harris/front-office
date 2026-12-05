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

#' US Eastern calendar date of a UTC start time ("2026-06-17T01:05:00Z" is
#' the evening of 2026-06-16 in New York).
.game_day_et <- function(utc_iso) {
  t <- as.POSIXct(substr(as.character(utc_iso), 1, 19), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC")
  format(t, "%Y-%m-%d", tz = "America/New_York")
}

#' Walk-forward run-expectation forecasts, one per game.
#'
#' For a game played on Eastern date D, each team's expected win% comes from
#' its runs scored and allowed in games on dates before D only, through
#' win_pct_fn(rs, ra, games). The two win% values are combined with log5, and
#' home field enters as the league's home win rate over the same earlier games:
#'   odds = [pH / (1 - pH)] / [pA / (1 - pA)] * [h / (1 - h)]
#' No game on D (a doubleheader opener, say) feeds another game on D. A game
#' gets NA when either team has no earlier game, when no earlier game exists
#' for the home rate, or when the odds are undefined (both win% at 1, or both
#' at 0).
#'
#' @param games Data frame with game_date (UTC ISO), home_team, away_team,
#'   home_score, away_score. One row per game.
#' @param win_pct_fn Function(rs, ra, games) returning expected win%.
#' @return Numeric vector of home win probabilities, aligned to games.
walkforward_run_expectation <- function(games, win_pct_fn) {
  g <- as.data.frame(games, stringsAsFactors = FALSE)
  needed <- c("game_date", "home_team", "away_team", "home_score", "away_score")
  missing_cols <- setdiff(needed, names(g))
  if (length(missing_cols) > 0L) {
    stop(sprintf("walkforward_run_expectation: missing %s", paste(missing_cols, collapse = ", ")), call. = FALSE)
  }
  n <- nrow(g)
  out <- rep(NA_real_, n)
  if (n == 0L) return(out)
  day <- .game_day_et(g$game_date)
  hs <- as.numeric(g$home_score)
  as_ <- as.numeric(g$away_score)
  teams <- sort(unique(c(as.character(g$home_team), as.character(g$away_team))))
  rs <- stats::setNames(numeric(length(teams)), teams)
  ra <- rs
  gp <- rs
  home_wins <- 0
  played <- 0
  for (d in sort(unique(day[!is.na(day)]))) {
    idx <- which(day == d)
    ht <- as.character(g$home_team[idx])
    at <- as.character(g$away_team[idx])
    if (played > 0) {
      ph <- ifelse(gp[ht] > 0, win_pct_fn(rs[ht], ra[ht], gp[ht]), NA_real_)
      pa <- ifelse(gp[at] > 0, win_pct_fn(rs[at], ra[at], gp[at]), NA_real_)
      h <- home_wins / played
      odds <- (ph / (1 - ph)) / (pa / (1 - pa)) * (h / (1 - h))
      p <- ifelse(is.infinite(odds), 1, odds / (1 + odds))
      p[is.nan(odds) | is.na(odds)] <- NA_real_
      out[idx] <- as.numeric(p)
    }
    # Fold this date's results in only after every game on it is forecast.
    for (k in seq_along(idx)) {
      i <- idx[k]
      rs[ht[k]] <- rs[ht[k]] + hs[i]; ra[ht[k]] <- ra[ht[k]] + as_[i]; gp[ht[k]] <- gp[ht[k]] + 1
      rs[at[k]] <- rs[at[k]] + as_[i]; ra[at[k]] <- ra[at[k]] + hs[i]; gp[at[k]] <- gp[at[k]] + 1
      home_wins <- home_wins + as.numeric(hs[i] > as_[i])
      played <- played + 1
    }
  }
  out
}

#' Walk-forward logistic forecasts from preseason team ratings.
#'
#' For a game on US Eastern date D the model
#'   logit P(home win) = a + b * (offense_home - offense_away)
#'                         + c * (pitching_home - pitching_away)
#' is fit on every game from dates before D and applied to D's games. A game
#' gets NA when either team has no rating, when fewer than `min_games` earlier
#' games exist, or when the fit does not converge.
#'
#' @param games data.frame(game_date (UTC ISO), home_team_id, away_team_id,
#'   home_won).
#' @param ratings Output of preseason_team_ratings().
#' @param min_games Earlier games required before a fit is attempted. The
#'   default is the number of coefficients, the least a fit can use.
#' @return list(p_home = numeric aligned to games, coef = last fit's
#'   coefficients or NULL).
walkforward_rating_logistic <- function(games, ratings, min_games = 3L) {
  g <- as.data.frame(games, stringsAsFactors = FALSE)
  n <- nrow(g)
  p_out <- rep(NA_real_, n)
  if (n == 0L) return(list(p_home = p_out, coef = NULL))
  hi <- match(as.integer(g$home_team_id), ratings$team_id)
  ai <- match(as.integer(g$away_team_id), ratings$team_id)
  x <- data.frame(
    d_off = ratings$offense[hi] - ratings$offense[ai],
    d_pit = ratings$pitching[hi] - ratings$pitching[ai]
  )
  y <- as.integer(g$home_won)
  usable <- stats::complete.cases(x) & !is.na(y)
  day <- .game_day_et(g$game_date)
  last_coef <- NULL
  for (d in sort(unique(day[!is.na(day)]))) {
    today <- which(day == d)
    train <- which(day < d & usable)
    if (length(train) < min_games) next
    fit <- tryCatch(
      suppressWarnings(stats::glm(y ~ d_off + d_pit, family = stats::binomial(),
                                  data = cbind(x[train, , drop = FALSE], y = y[train]))),
      error = function(e) NULL
    )
    if (is.null(fit) || !isTRUE(fit$converged) || any(!is.finite(stats::coef(fit)))) next
    last_coef <- stats::coef(fit)
    pred_rows <- today[stats::complete.cases(x[today, , drop = FALSE])]
    if (length(pred_rows) > 0L) {
      p_out[pred_rows] <- as.numeric(stats::predict(fit, newdata = x[pred_rows, , drop = FALSE], type = "response"))
    }
  }
  list(p_home = p_out, coef = last_coef)
}

#' Build variant_comparison.json content from the walk-forward Elo history.
#'
#' Production is the published home_win_prob (starting-pitcher adjusted Elo).
#' The one variant is the same logistic formula on the base Elo ratings, i.e.
#' production without the starting-pitcher adjustment.
#'
#' With win_pct_fn, a research backtest of the run-expectation engine is
#' added: walkforward_run_expectation() on the same games, using that
#' function (the engine's calc_pythagorean_win_pct()) on earlier dates only.
#'
#' @param elo_hist Data frame from cache/ratings/mlb_elo_history.rds.
#' @param generated_at ISO timestamp string.
#' @param win_pct_fn Optional function(rs, ra, games) for the run-expectation
#'   backtest; NULL leaves that variant out.
#' @param preseason Optional list(marcel = ratings, bayes = ratings) from
#'   preseason_ratings() (mlb_preseason_backtest.R). Each becomes a research
#'   row in the run-history population via walkforward_rating_logistic().
#'   Needs win_pct_fn, since it shares that population.
#' @return list(populations, generatedAt, sources).
build_mlb_variant_comparison <- function(elo_hist, generated_at, win_pct_fn = NULL, preseason = NULL) {
  if (!is.null(preseason) && is.null(win_pct_fn)) {
    stop("preseason rows share the run-history population; pass win_pct_fn too.", call. = FALSE)
  }
  sources <- list(
    "cache/ratings/mlb_elo_history.rds",
    "mlb_elo_engine.R",
    "variant_comparison.R"
  )
  if (!is.null(win_pct_fn)) {
    sources <- c(sources, list("mlb_pythag_baseline.R"))
  }
  if (!is.null(preseason)) {
    sources <- c(sources, list("mlb_preseason_backtest.R", "mlb_marcel_baseline.R", "mlb_bayes_pooling.R"))
  }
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

  # One forecast per game. The Elo engine keeps one row per game_pk (a
  # resumed game is counted once, at its original start), so game_pk is the
  # key; refuse a history that still repeats one rather than grade it twice.
  if (anyDuplicated(h$game_pk) > 0) {
    stop("Elo history repeats a game_pk; rebuild it with the current engine.", call. = FALSE)
  }
  row_key <- as.character(h$game_pk)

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
  populations <- list(pop)

  if (!is.null(win_pct_fn)) {
    if (!all(c("home_score", "away_score") %in% names(h))) {
      stop("Run-expectation backtest needs home_score and away_score in the Elo history.", call. = FALSE)
    }
    p_bt <- walkforward_run_expectation(
      data.frame(
        game_date  = h$game_date,
        home_team  = h$home_team_name,
        away_team  = h$away_team_name,
        home_score = h$home_score,
        away_score = h$away_score,
        stringsAsFactors = FALSE
      ),
      win_pct_fn
    )
    # Preseason rows: ratings frozen at Opening Day, mapped to win
    # probabilities by a logistic fit on earlier days' games only.
    pre_p <- list()
    if (!is.null(preseason)) {
      if (!"home_team_id" %in% names(h) || !"away_team_id" %in% names(h)) {
        stop("Preseason backtest needs home_team_id and away_team_id in the Elo history.", call. = FALSE)
      }
      for (nm in intersect(c("marcel", "bayes"), names(preseason))) {
        pre_p[[nm]] <- walkforward_rating_logistic(
          data.frame(game_date = h$game_date, home_team_id = h$home_team_id,
                     away_team_id = h$away_team_id, home_won = h$home_won,
                     stringsAsFactors = FALSE),
          preseason[[nm]]
        )$p_home
      }
    }
    # Its own population: every row graded on exactly the games every
    # backtest could forecast, so nothing is pooled across different game sets.
    keep <- !is.na(p_bt)
    for (pp in pre_p) keep <- keep & !is.na(pp)
    hk <- h[keep, , drop = FALSE]
    rk <- row_key[keep]
    bt_production <- production_rows[keep, , drop = FALSE]
    bt_variants <- list(
      list(
        id         = "base_elo_run_history",
        name       = base_elo$name,
        family     = NULL,
        provenance = "component_signal",
        game_id    = rk,
        p_home     = .elo_logistic(hk$base_home_elo, hk$base_away_elo)
      ),
      list(
        id         = "run_expectation_backtest",
        name       = "Pythagenpat run expectation, walk-forward",
        family     = NULL,
        provenance = "research_backtest",
        game_id    = rk,
        p_home     = p_bt[keep]
      )
    )
    pre_names <- c(
      marcel = "Marcel 3-year projections, preseason",
      bayes  = "Empirical Bayes player pooling, preseason"
    )
    for (nm in names(pre_p)) {
      bt_variants <- c(bt_variants, list(list(
        id         = sprintf("%s_preseason_backtest", nm),
        name       = unname(pre_names[nm]),
        family     = NULL,
        provenance = "research_backtest",
        game_id    = rk,
        p_home     = pre_p[[nm]][keep]
      )))
    }
    bt_note <- paste(
      "The Pythagenpat row is a research backtest: each game uses only runs from",
      "earlier dates, with the league home win rate to date as home field.",
      sprintf("The %d games where either team had not yet played are left out of this table.", sum(!keep)),
      "Its exponent follows each team's run environment, ((RS + RA) / G)^z, with z fitted on 2024 games."
    )
    if (length(pre_p) > 0L) {
      bt_note <- paste(
        bt_note,
        "The preseason rows rate each club from its Opening Day roster using only earlier seasons:",
        "Marcel projects on-base and ERA from the three prior years; Empirical Bayes pools the prior",
        "year's wOBA and xFIP. A logistic fit on earlier days' games turns the rating gaps into a home",
        "win probability. Ratings stay frozen at Opening Day, so trades and injuries are not seen."
      )
    }
    populations <- c(populations, list(compute_variant_comparison(
      rows_by_variant = bt_variants,
      production_rows = bt_production,
      population = list(
        id = "walk_forward_run_history",
        label = paste(label, "- games where both teams had already played"),
        note = bt_note
      ),
      production = list(id = "starting_pitcher_elo_run_history", name = "Starting-pitcher Elo (production)", family = NULL)
    )))
  }

  list(populations = populations, generatedAt = generated_at, sources = sources)
}
