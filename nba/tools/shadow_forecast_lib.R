# tools/shadow_forecast_lib.R - shared pieces of the game-day shadow test (#515)
#
# The shadow test runs the game-day logger (tools/daily_forecast_logger.R) every
# day until the switch goes live, and writes ONLY to the folder named by
# NBA_SHADOW_DIR. That folder must be outside every git checkout: worktree
# cleanup deletes ignored files, and nothing here may reach web/public/data,
# the prediction log or the forecast ledger.
#
# Layout of NBA_SHADOW_DIR:
#   records/<YYYY-MM-DD>.json  one per game day (America/New_York), written by
#                              that day's first run and never rewritten
#   games.csv                  one row per game the shadow saw on its game day,
#                              graded in place once the game is final
#
# Skill: walk-forward-backtest v1.0 / stat-study v1.2 for the metrics: Brier and
# log-loss with a game-block bootstrap (2000 resamples, seed 515).

`%||%` <- function(a, b) if (is.null(a)) b else a

SHADOW_GAME_COLS <- c("game_id", "game_day", "game_start", "home_team", "away_team",
                      "decision", "shadow_logged_at", "shadow_prob",
                      "weekly_logged_at", "weekly_prob", "diff", "home_won")

# ---- where the record lives --------------------------------------------------
# TRUE when `path` is inside a git work tree or a .git folder, and also when
# that cannot be decided (git missing, refused, or an unexpected answer): the
# guard fails closed. Junctions and symlinks are resolved first.
.shadow_in_git <- function(path, git = Sys.getenv("NBA_SHADOW_GIT", unset = "git")) {
  p <- normalizePath(path, winslash = "/", mustWork = FALSE)
  while (!dir.exists(p)) {
    up <- dirname(p); if (identical(up, p)) return(TRUE); p <- up
  }
  real <- normalizePath(p, winslash = "/", mustWork = TRUE)
  for (start in unique(c(p, real))) {
    d <- start
    repeat {
      if (identical(basename(d), ".git") || file.exists(file.path(d, ".git"))) return(TRUE)
      up <- dirname(d); if (identical(up, d)) break; d <- up
    }
  }
  out <- suppressWarnings(tryCatch(
    system2(git, c("-C", shQuote(real), "rev-parse", "--is-inside-work-tree"),
            stdout = TRUE, stderr = TRUE),
    error = function(e) structure("git could not run", status = 127L)))
  status <- attr(out, "status") %||% 0L
  txt <- paste(out, collapse = " ")
  if (status == 0L) return(!identical(trimws(out[1]), "false"))
  # The one answer that means "not in a repository".
  !grepl("not a git repository", txt, ignore.case = TRUE)
}

# Returns the shadow dir, created if needed, or stop()s when it is unset or
# inside a git work tree.
shadow_dir <- function(dir = Sys.getenv("NBA_SHADOW_DIR", unset = ""),
                       git = Sys.getenv("NBA_SHADOW_GIT", unset = "git")) {
  if (!nzchar(dir)) {
    stop("NBA_SHADOW_DIR is not set. Point it at a folder outside every git checkout.", call. = FALSE)
  }
  if (.shadow_in_git(dir, git = git)) {
    stop(sprintf("NBA_SHADOW_DIR (%s) is inside a git work tree, or git could not confirm it is not. The shadow record must live outside every checkout.",
                 dir), call. = FALSE)
  }
  dir.create(file.path(dir, "records"), recursive = TRUE, showWarnings = FALSE)
  normalizePath(dir, winslash = "/", mustWork = TRUE)
}

.iso <- function(x) ifelse(is.na(x), NA_character_, format(x, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))

# ---- games table ---------------------------------------------------------------
read_shadow_games <- function(dir) {
  p <- file.path(dir, "games.csv")
  if (!file.exists(p)) {
    df <- as.data.frame(setNames(replicate(length(SHADOW_GAME_COLS), character(0), simplify = FALSE),
                                 SHADOW_GAME_COLS), stringsAsFactors = FALSE)
    return(df)
  }
  df <- utils::read.csv(p, colClasses = "character", na.strings = c("", "NA"))
  df[, SHADOW_GAME_COLS, drop = FALSE]
}

write_shadow_games <- function(df, dir) {
  tmp <- file.path(dir, "games.csv.tmp")
  utils::write.csv(df[, SHADOW_GAME_COLS, drop = FALSE], tmp, row.names = FALSE, na = "")
  file.rename(tmp, file.path(dir, "games.csv"))
}

# The weekly arm: the genuine row in the prediction log for each game, if any.
weekly_forecast_for <- function(log_df, game_ids, keys, game_start) {
  n <- length(game_ids)
  out <- data.frame(weekly_logged_at = rep(NA_character_, n), weekly_prob = rep(NA_real_, n),
                    stringsAsFactors = FALSE)
  if (is.null(log_df) || !nrow(log_df)) return(out)
  lk <- paste(format(as.Date(log_df$game_date)), log_df$home_team, log_df$away_team)
  for (i in seq_len(n)) {
    j <- which(as.character(log_df$game_id) == game_ids[i] | lk == keys[i])
    j <- j[!is.na(log_df$log_source[j]) & log_df$log_source[j] == "LOGGED_PREGAME"]
    if (!length(j)) next
    j <- j[1]
    ts <- as.POSIXct(log_df$prediction_timestamp[j])
    if (is.na(ts) || is.na(game_start[i]) || as.numeric(ts) >= as.numeric(game_start[i])) next
    out$weekly_logged_at[i] <- .iso(ts)
    out$weekly_prob[i] <- as.numeric(log_df$predicted_home_win_prob[j])
  }
  out
}

# Fill home_won from the schedule for games that are final.
grade_shadow_games <- function(games, spine) {
  if (!nrow(games)) return(games)
  done <- if ("status_type_completed" %in% names(spine)) as.logical(spine$status_type_completed) else
    rep(NA, nrow(spine))
  hw <- if ("home_winner" %in% names(spine)) as.logical(spine$home_winner) else rep(NA, nrow(spine))
  m <- match(games$game_id, as.character(spine$game_id))
  fill <- is.na(games$home_won) & !is.na(m)
  fill[fill] <- done[m[fill]] %in% TRUE & !is.na(hw[m[fill]])
  games$home_won[fill] <- ifelse(hw[m[fill]], "TRUE", "FALSE")
  games
}

# ---- comparison ----------------------------------------------------------------
# Paired comparison on games with both forecasts and a result. Brier and
# log-loss per arm; the paired Brier difference (shadow minus weekly, negative
# = shadow closer) with a 95% interval from a bootstrap over games.
# The shadow stands in for the 09:00 run, so only games priced in the morning
# window (08:00-12:59 ET) are compared; others are counted, never dropped from
# the record. 2026-12-12 (priced at 20:25 ET) falls outside it.
SHADOW_WINDOW_HOURS_ET <- 8:12
shadow_in_window <- function(logged_at, tz = "America/New_York") {
  t <- as.POSIXct(sub("Z$", "", sub("T", " ", logged_at)), tz = "UTC")
  h <- as.integer(format(t, "%H", tz = tz))
  !is.na(h) & h %in% SHADOW_WINDOW_HOURS_ET
}

shadow_compare <- function(games, n_boot = 2000L, seed = 515L) {
  priced <- !is.na(games$shadow_prob)
  inw <- shadow_in_window(games$shadow_logged_at)
  outside <- games[priced & !inw, , drop = FALSE]
  g <- games[priced & inw & !is.na(games$weekly_prob) & !is.na(games$home_won), , drop = FALSE]
  n <- nrow(g)
  res <- list(n = n, n_outside_window = nrow(outside),
              outside_days = sort(unique(outside$game_day)))
  if (!n) return(res)
  y <- as.numeric(g$home_won == "TRUE")
  ps <- as.numeric(g$shadow_prob); pw <- as.numeric(g$weekly_prob)
  ll <- function(p) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); -(y * log(p) + (1 - y) * log(1 - p)) }
  bs <- (ps - y)^2; bw <- (pw - y)^2
  d <- bs - bw
  set.seed(seed)
  boot <- vapply(seq_len(n_boot), function(i) mean(d[sample.int(n, n, replace = TRUE)]), numeric(1))
  res$shadow_correct <- sum((ps >= 0.5) == (y == 1))
  res$weekly_correct <- sum((pw >= 0.5) == (y == 1))
  res$brier_shadow <- mean(bs); res$brier_weekly <- mean(bw)
  res$logloss_shadow <- mean(ll(ps)); res$logloss_weekly <- mean(ll(pw))
  res$brier_diff <- mean(d)
  res$brier_diff_ci <- unname(stats::quantile(boot, c(0.025, 0.975)))
  res$mean_abs_prob_diff <- mean(abs(ps - pw))
  res$n_boot <- n_boot
  res
}

# Game days from the first record to `through` that have no record file.
shadow_missed_days <- function(dir, through) {
  f <- list.files(file.path(dir, "records"), pattern = "^\\d{4}-\\d{2}-\\d{2}\\.json$")
  if (!length(f)) return(as.Date(character(0)))
  have <- as.Date(sub("\\.json$", "", f))
  if (through < min(have)) return(as.Date(character(0)))
  want <- seq(min(have), as.Date(through), by = "day")
  want[!want %in% have]
}
