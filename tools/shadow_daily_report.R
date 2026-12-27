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
  inj_note <- if (is.null(last$injury_ok)) {
    ""
  } else if (isTRUE(last$injury_ok)) {
    ", injuries from today's run"
  } else {
    sprintf(", injuries unavailable (%s)", if (is.null(last$injury_reason)) "stale/missing" else last$injury_reason)
  }
  cat(sprintf("Latest record: %s (run %s), ratings %s%s\n", last$game_day, last$run_time,
              if (isTRUE(last$ratings_ok)) "from today's run" else paste("STALE:", last$ratings_reason),
              inj_note))
  cat(sprintf("  %d game(s): %d priced, %d refused\n", last$n_games, last$n_priced, last$n_refused))
  if (length(last$games) && NROW(last$games)) {
    g <- as.data.frame(last$games)
    print(g[, intersect(c("away_team", "home_team", "game_start", "decision", "shadow_prob",
                          "shadow_inj_offset_prob", "shadow_inj_bu_prob",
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

  inj_cmp <- lib$shadow_compare_injury(games, n_boot = n_boot)
  if (isTRUE(inj_cmp$ready)) {
    pct_i <- function(k) sprintf("%d of %d (%.0f%%)", k, inj_cmp$n, 100 * k / inj_cmp$n)
    cat(sprintf("\nFinished morning-window games with injury shadow arms: %d\n", inj_cmp$n))
    cat(sprintf("  picked the winner   base %s | offset %s | bottom-up %s\n",
                pct_i(inj_cmp$base_correct), pct_i(inj_cmp$offset_correct), pct_i(inj_cmp$bu_correct)))
    cat(sprintf("  Brier score         base %.4f | offset %.4f | bottom-up %.4f (lower is better)\n",
                inj_cmp$brier_base, inj_cmp$brier_offset, inj_cmp$brier_bu))
    cat(sprintf("  log-loss            base %.4f | offset %.4f | bottom-up %.4f\n",
                inj_cmp$logloss_base, inj_cmp$logloss_offset, inj_cmp$logloss_bu))
    cat(sprintf("  Brier diff (offset - base)     %+.4f, 95%% CI %+.4f to %+.4f (%d resamples)\n",
                inj_cmp$brier_diff_offset, inj_cmp$brier_diff_offset_ci[1],
                inj_cmp$brier_diff_offset_ci[2], inj_cmp$n_boot))
    cat(sprintf("  Brier diff (bottom-up - base)  %+.4f, 95%% CI %+.4f to %+.4f (%d resamples)\n",
                inj_cmp$brier_diff_bu, inj_cmp$brier_diff_bu_ci[1],
                inj_cmp$brier_diff_bu_ci[2], inj_cmp$n_boot))
    cat(sprintf("  mean |inj - base|              offset %.4f | bottom-up %.4f\n",
                inj_cmp$mean_abs_diff_offset, inj_cmp$mean_abs_diff_bu))
  } else {
    cat(sprintf("\nInjury-arm paired comparison: %d of %d finished morning-window games (reporting starts at n >= %d).\n",
                inj_cmp$n, inj_cmp$min_n, inj_cmp$min_n))
  }

  if (any(!is.na(games$shadow_ratings_prob))) {
    rc <- lib$shadow_compare_ratings(games, n_boot = n_boot)
    cat("\nWith this season's games in the player ratings (#637):\n")
    if (isTRUE(rc$ready)) {
      cat(sprintf("  finished morning-window games: %d\n", rc$n))
      cat(sprintf("  picked the winner   normal %d | changed %d\n", rc$base_correct, rc$arm_correct))
      cat(sprintf("  log-loss            normal %.4f | changed %.4f (lower is better)\n", rc$logloss_base, rc$logloss_arm))
      cat(sprintf("  log-loss difference %+.4f, 95%% interval %+.4f to %+.4f (game bootstrap, %d resamples)\n",
                  rc$logloss_diff, rc$logloss_diff_ci[1], rc$logloss_diff_ci[2], rc$n_boot))
      cat(sprintf("  mean |changed - normal| probability: %.4f\n", rc$mean_abs_diff))
    } else {
      cat(sprintf("  %d of %d finished morning-window games needed before a comparison is shown.\n", rc$n, rc$min_n))
    }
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
  invisible(list(status = status, missed = missed, compare = cmp, injury_compare = inj_cmp))
}

if (sys.nframe() == 0L) {
  a <- commandArgs(trailingOnly = TRUE)
  res <- tryCatch(shadow_report(.rp_root(), require_today = "--require-today" %in% a),
                  error = function(e) { cat(sprintf("[SHADOW REPORT] ERROR: %s\n", conditionMessage(e))); NULL })
  quit(status = if (is.null(res)) 1L else res$status)
}
