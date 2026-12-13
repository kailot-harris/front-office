# tools/shadow_daily_report.R - read the game-day shadow test in one place (#515)
#
# Prints the latest day's record and the running comparison of the shadow
# (game-day) forecast against the weekly-logged forecast on the same finished
# games. Exits 1 if any game day from the first record through yesterday
# (America/New_York) has no record, or through today with --require-today.
#
# Skill: walk-forward-backtest v1.0 / stat-study v1.2: Brier and log-loss, counts
# beside every rate, a 95% interval from a bootstrap over games (2000
# resamples, seed 515).
#
# Usage:
#   NBA_SHADOW_DIR=<folder> Rscript tools/shadow_daily_report.R [--require-today]

suppressPackageStartupMessages(library(jsonlite))

.rp_root <- function() {
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f) == 1L && nzchar(f)) return(normalizePath(file.path(dirname(f), ".."), winslash = "/"))
  normalizePath(getwd(), winslash = "/")
}

shadow_report <- function(root, now = Sys.time(), require_today = FALSE,
                          dir = Sys.getenv("NBA_SHADOW_DIR", unset = ""),
                          n_boot = as.integer(Sys.getenv("NBA_SHADOW_N_BOOT", "2000"))) {
  lib <- new.env(parent = globalenv())
  sys.source(file.path(root, "tools", "shadow_forecast_lib.R"), envir = lib)
  dir <- lib$shadow_dir(dir)
  today <- as.Date(format(now, "%Y-%m-%d", tz = "America/New_York"))
  through <- if (require_today) today else today - 1L

  recs <- sort(list.files(file.path(dir, "records"), pattern = "\\.json$", full.names = TRUE))
  cat("================================================================\n")
  cat("NBA game-day forecast shadow test (#515)\n")
  cat("Skill: walk-forward-backtest v1.0 / stat-study v1.2\n")
  cat("================================================================\n")
  if (!length(recs)) {
    cat("No records yet.\n")
    return(invisible(list(status = 1L, missed = as.Date(character(0)))))
  }
  last <- fromJSON(recs[length(recs)], simplifyVector = TRUE)
  cat(sprintf("Latest record: %s (run %s), ratings %s\n", last$game_day, last$run_time,
              if (isTRUE(last$ratings_ok)) "from today's run" else paste("STALE:", last$ratings_reason)))
  cat(sprintf("  %d game(s): %d priced, %d refused\n", last$n_games, last$n_priced, last$n_refused))
  if (length(last$games) && NROW(last$games)) {
    g <- as.data.frame(last$games)
    print(g[, intersect(c("away_team", "home_team", "game_start", "decision", "shadow_prob",
                          "weekly_prob", "diff"), names(g))], row.names = FALSE)
  }

  games <- lib$read_shadow_games(dir)
  refused <- games[games$decision != "log", , drop = FALSE]
  cat(sprintf("\nAll days: %d record(s), %d game(s) seen, %d refused (%s)\n",
              length(recs), nrow(games), nrow(refused),
              if (nrow(refused)) paste(names(table(refused$decision)), table(refused$decision), sep = " ", collapse = ", ") else "none"))
  no_weekly <- sum(games$decision == "log" & is.na(games$weekly_prob))
  cat(sprintf("Priced games with no weekly genuine forecast to compare: %d\n", no_weekly))

  cmp <- lib$shadow_compare(games, n_boot = n_boot)
  if (cmp$n_outside_window > 0) {
    cat(sprintf("Excluded from the comparison: %d game(s) priced outside 08:00-12:59 ET (%s)\n",
                cmp$n_outside_window, paste(cmp$outside_days, collapse = ", ")))
  }
  cat(sprintf("\nFinished games with both forecasts, priced in the morning window: %d\n", cmp$n))
  if (cmp$n > 0) {
    pct <- function(k) sprintf("%d of %d (%.0f%%)", k, cmp$n, 100 * k / cmp$n)
    cat(sprintf("  picked the winner   shadow %s | weekly %s\n", pct(cmp$shadow_correct), pct(cmp$weekly_correct)))
    cat(sprintf("  Brier score         shadow %.4f | weekly %.4f (lower is better)\n", cmp$brier_shadow, cmp$brier_weekly))
    cat(sprintf("  log-loss            shadow %.4f | weekly %.4f\n", cmp$logloss_shadow, cmp$logloss_weekly))
    cat(sprintf("  Brier difference    %+.4f, 95%% interval %+.4f to %+.4f (game bootstrap, %d resamples)\n",
                cmp$brier_diff, cmp$brier_diff_ci[1], cmp$brier_diff_ci[2], cmp$n_boot))
    cat(sprintf("  mean |shadow - weekly| probability: %.4f\n", cmp$mean_abs_prob_diff))
    cat("  (negative difference = the game-day forecast was closer; an interval that\n")
    cat("   includes 0 means these games cannot tell the two apart)\n")
  }

  missed <- lib$shadow_missed_days(dir, through)
  status <- 0L
  if (length(missed)) {
    cat(sprintf("\n[ERROR] %d day(s) with no shadow record: %s\n", length(missed),
                paste(format(missed), collapse = ", ")))
    status <- 1L
  } else {
    first <- sub("\\.json$", "", basename(recs[1]))
    if (as.Date(first) > through) cat(sprintf("\nFirst record is %s; no earlier day to check.\n", first))
    else cat(sprintf("\nNo missed days from %s through %s.\n", first, format(through)))
  }
  invisible(list(status = status, missed = missed, compare = cmp))
}

if (sys.nframe() == 0L) {
  a <- commandArgs(trailingOnly = TRUE)
  res <- tryCatch(shadow_report(.rp_root(), require_today = "--require-today" %in% a),
                  error = function(e) { cat(sprintf("[SHADOW REPORT] ERROR: %s\n", conditionMessage(e))); NULL })
  quit(status = if (is.null(res)) 1L else res$status)
}
