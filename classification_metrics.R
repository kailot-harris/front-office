# ==============================================================================
# classification_metrics.R — Pure Base-R Classification Diagnostics Helpers
#
# Computes confusion matrix, precision/recall/specificity/F1 metrics, and
# breakdowns (confidence, forecast side, team, period) over graded forecasts,
# plus a one-line formatter for operational notifications.
#
# Positive class: home team wins (home_won == 1L).
# Predicted winner: home team when p_home >= 0.5, away team otherwise.
# Pure base R with zero side effects on source().
# ==============================================================================

.safe_rate <- function(num, denom) {
  if (denom > 0L) round(num / denom, 4) else NA_real_
}

.make_breakdown_row <- function(label, mask, correct_vec, small_n) {
  n_games <- as.integer(sum(mask))
  n_correct <- if (n_games > 0L) as.integer(sum(correct_vec[mask])) else 0L
  list(
    label       = as.character(label),
    games       = n_games,
    correct     = n_correct,
    accuracy    = .safe_rate(n_correct, n_games),
    smallSample = isTRUE(n_games < small_n)
  )
}

compute_classification_report <- function(p_home,
                                          home_won,
                                          home_team,
                                          away_team,
                                          period,
                                          small_n = 20L) {
  small_n <- as.integer(small_n)
  n_total <- length(p_home)

  p_num <- suppressWarnings(as.numeric(p_home))
  hw_int <- suppressWarnings(as.integer(home_won))
  ht_chr <- as.character(home_team)
  at_chr <- as.character(away_team)
  pd_chr <- as.character(period)

  valid <- if (n_total > 0L) {
    !is.na(p_num) & is.finite(p_num) & !is.na(hw_int) & (hw_int %in% c(0L, 1L))
  } else {
    logical(0)
  }

  games <- as.integer(sum(valid))
  excluded <- as.integer(n_total - games)

  p_v <- p_num[valid]
  y_v <- hw_int[valid]
  ht_v <- ht_chr[valid]
  at_v <- at_chr[valid]
  pd_v <- pd_chr[valid]

  pred_home <- p_v >= 0.5
  actual_home <- y_v == 1L

  tp <- as.integer(sum(pred_home & actual_home))
  fp <- as.integer(sum(pred_home & !actual_home))
  fn <- as.integer(sum(!pred_home & actual_home))
  tn <- as.integer(sum(!pred_home & !actual_home))

  f1_denom <- 2L * tp + fp + fn
  f1_val <- if (f1_denom > 0L) round((2 * tp) / f1_denom, 4) else NA_real_

  metrics <- list(
    accuracy              = .safe_rate(tp + tn, games),
    precision             = .safe_rate(tp, tp + fp),
    recall                = .safe_rate(tp, tp + fn),
    specificity           = .safe_rate(tn, tn + fp),
    f1                    = f1_val,
    precisionAwayForecast = .safe_rate(tn, tn + fn)
  )

  correct_vec <- pred_home == actual_home
  conf <- round(pmax(p_v, 1 - p_v), 6)

  conf_rows <- list(
    .make_breakdown_row("50-60%", conf >= 0.50 & conf < 0.60, correct_vec, small_n),
    .make_breakdown_row("60-70%", conf >= 0.60 & conf < 0.70, correct_vec, small_n),
    .make_breakdown_row("70-80%", conf >= 0.70 & conf < 0.80, correct_vec, small_n),
    .make_breakdown_row("80%+",   conf >= 0.80,               correct_vec, small_n)
  )

  side_rows <- list(
    .make_breakdown_row("Home team forecast to win", pred_home,  correct_vec, small_n),
    .make_breakdown_row("Away team forecast to win", !pred_home, correct_vec, small_n)
  )

  team_rows <- list()
  if (games > 0L) {
    all_teams <- unique(c(ht_v, at_v))
    all_teams <- all_teams[!is.na(all_teams) & nzchar(all_teams)]
    if (length(all_teams) > 0L) {
      unsorted_teams <- lapply(all_teams, function(tm) {
        mask <- (!is.na(ht_v) & ht_v == tm) | (!is.na(at_v) & at_v == tm)
        .make_breakdown_row(tm, mask, correct_vec, small_n)
      })
      t_small <- vapply(unsorted_teams, function(x) x$smallSample, logical(1))
      t_acc   <- vapply(unsorted_teams, function(x) x$accuracy, numeric(1))
      t_games <- vapply(unsorted_teams, function(x) x$games, integer(1))
      t_label <- vapply(unsorted_teams, function(x) x$label, character(1))
      ord <- order(
        t_small,
        is.na(t_acc),
        ifelse(is.na(t_acc), 0, t_acc),
        -t_games,
        t_label
      )
      team_rows <- unsorted_teams[ord]
    }
  }

  period_rows <- list()
  if (games > 0L) {
    periods_ordered <- unique(pd_v)
    periods_ordered <- periods_ordered[!is.na(periods_ordered) & nzchar(periods_ordered)]
    if (length(periods_ordered) > 0L) {
      period_rows <- lapply(periods_ordered, function(pd) {
        mask <- !is.na(pd_v) & pd_v == pd
        .make_breakdown_row(pd, mask, correct_vec, small_n)
      })
    }
  }

  list(
    games      = games,
    excluded   = excluded,
    matrix     = list(tp = tp, fp = fp, fn = fn, tn = tn),
    metrics    = metrics,
    breakdowns = list(
      confidence = conf_rows,
      side       = side_rows,
      team       = team_rows,
      period     = period_rows
    )
  )
}

format_classification_line <- function(report) {
  if (!is.list(report) || is.null(report$metrics)) {
    return(NULL)
  }
  m <- report$metrics
  fmt_pct <- function(x) {
    if (is.null(x) || length(x) == 0L || is.na(x)) {
      "not available"
    } else {
      sprintf("%.1f%%", as.numeric(x) * 100)
    }
  }
  sprintf(
    "Forecast metrics (home wins): precision %s | recall %s | specificity %s | F1 %s",
    fmt_pct(m$precision),
    fmt_pct(m$recall),
    fmt_pct(m$specificity),
    fmt_pct(m$f1)
  )
}

# Classification report for one diagnostics track block (genuine_pregame or
# historical_backtest). Used by export_web_datasets.R and tools/refresh_live_results.R
# (NFL_analytics#392), so both build the block's classification the same way.
.build_pred_block_classification <- function(rows) {
  if (is.null(rows) || nrow(rows) == 0L) {
    return(compute_classification_report(
      numeric(), integer(), character(), character(), character()
    ))
  }
  wk_num <- suppressWarnings(as.integer(rows$week))
  ord <- order(is.na(wk_num), wk_num, as.character(rows$week))
  rows_ord <- rows[ord, , drop = FALSE]
  hw <- ifelse(
    rows_ord$home_score == rows_ord$away_score,
    NA_integer_,
    as.integer(rows_ord$home_score > rows_ord$away_score)
  )
  compute_classification_report(
    p_home    = rows_ord$home_win_prob,
    home_won  = hw,
    home_team = rows_ord$home_team,
    away_team = rows_ord$away_team,
    period    = sprintf("Week %s", as.character(rows_ord$week))
  )
}
