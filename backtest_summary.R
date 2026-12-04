# ==============================================================================
# Production backtest figures, read from the backtest harness output
# ==============================================================================
# tools/model_backtest_harness.R saves list(comparison, calibration_tables,
# run_at). This reads one candidate row from it. Nothing is computed or filled
# in here: with no file, or no row for the candidate, every figure is NA.
# ==============================================================================

read_production_backtest <- function(path, candidate = "prod_ridge_elo_2model") {
  out <- list(candidate = candidate, brier = NA_real_, logloss = NA_real_,
              n_games = NA_integer_, run_at = NA_character_)
  if (!file.exists(path)) return(out)

  saved <- tryCatch(readRDS(path), error = function(e) NULL)
  tbl <- saved$comparison
  if (!is.data.frame(tbl)) return(out)

  row <- tbl[which(tbl$candidate == candidate), , drop = FALSE]
  if (nrow(row) != 1L) return(out)

  number <- function(column) suppressWarnings(as.numeric(row[[column]]))
  found <- list(
    brier = round(number("brier"), 4),
    logloss = round(number("logloss"), 4),
    n_games = as.integer(number("n_games")),
    run_at = if (inherits(saved$run_at, "POSIXt")) {
      format(saved$run_at, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    } else {
      character(0)
    })
  invalid <- names(found)[!vapply(found, .one_value, logical(1))]
  if (length(invalid) > 0L) {
    message(sprintf("[backtest summary] production_backtest omitted: row '%s' has no single value for %s",
                    candidate, paste(invalid, collapse = ", ")))
    return(out)
  }
  out[names(found)] <- found
  out
}

.one_value <- function(x) length(x) == 1L && !is.na(x)

# The model_diagnostics.json block: the reader's result when every figure is
# present, otherwise NULL so the key is left out. tools/refresh_live_results.R
# round-trips that file and would rewrite a null inside an object as {}.
production_backtest_block <- function(summary) {
  if (!all(vapply(summary, .one_value, logical(1)))) return(NULL)
  summary
}
