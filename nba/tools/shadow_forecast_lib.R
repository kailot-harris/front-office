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
                      "shadow_inj_offset_prob", "shadow_inj_bu_prob",
                      "shadow_ratings_prob",
                      "weekly_logged_at", "weekly_prob", "diff", "home_won")

# Frozen #547 morning injury-report parameters (2024-26 completed seasons, zero tuning).
SHADOW_INJ_BETA <- 0.04320
SHADOW_INJ_ABSENCE_RATES <- c(
  Out          = 0.972,
  Doubtful     = 0.916,
  Questionable = 0.405,
  none         = 0.0987
)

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
  for (col in setdiff(SHADOW_GAME_COLS, names(df))) {
    df[[col]] <- rep(NA_character_, nrow(df))
  }
  df[, SHADOW_GAME_COLS, drop = FALSE]
}

write_shadow_games <- function(df, dir) {
  for (col in setdiff(SHADOW_GAME_COLS, names(df))) {
    df[[col]] <- rep(NA_character_, nrow(df))
  }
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

# ---- morning injury shadow arms (#515 x #547) --------------------------------
.shadow_norm_name <- function(x) {
  s <- as.character(x)
  tr <- suppressWarnings(iconv(s, to = "ASCII//TRANSLIT"))
  s <- ifelse(is.na(tr), s, tr)
  gsub(" +", " ", trimws(tolower(gsub("[^A-Za-z0-9 ]", "", s))))
}

# Injury cache freshness guard: mtime in America/New_York must equal today's
# game day and must not be newer than `now`. Fails open for the injury arms
# only (never blocks the base shadow record).
shadow_injury_fresh <- function(mtime, now, tz = "America/New_York") {
  if (length(mtime) != 1L || is.na(mtime)) {
    return(list(ok = FALSE, reason = "injury cache missing"))
  }
  id <- as.Date(format(as.POSIXct(mtime), "%Y-%m-%d", tz = tz))
  td <- as.Date(format(as.POSIXct(now), "%Y-%m-%d", tz = tz))
  if (is.na(id) || is.na(td) || id != td) {
    return(list(ok = FALSE, reason = sprintf("injury cache written %s, today is %s",
                                            format(id), format(td))))
  }
  if (as.numeric(as.POSIXct(mtime)) > as.numeric(as.POSIXct(now))) {
    return(list(ok = FALSE, reason = "injury cache is newer than the run time"))
  }
  list(ok = TRUE, reason = "")
}

# Option A (#547 frozen logit offset):
#   plogis(qlogis(p_clamped) + 0.04320 * delta_rep_pts)
# where delta_rep_pts = away_miss_pts - home_miss_pts, using frozen 2024-26
# empirical absence rates above the "none" baseline and pre-game player impact
# pmax(0, (bpm + 2.0) * (avg_min / 36)).
shadow_injury_offset_probs <- function(home_team, away_team, shadow_prob,
                                       injury_df, player_ratings,
                                       beta = SHADOW_INJ_BETA,
                                       rates = SHADOW_INJ_ABSENCE_RATES) {
  n <- length(shadow_prob)
  out <- rep(NA_real_, n)
  if (!n || is.null(injury_df) || is.null(player_ratings)) return(out)

  team_miss <- numeric(0)
  inj <- as.data.frame(injury_df, stringsAsFactors = FALSE)
  pr  <- as.data.frame(player_ratings, stringsAsFactors = FALSE)

  if (nrow(inj) > 0L && nrow(pr) > 0L) {
    inj <- inj[inj$status %in% c("Out", "Doubtful", "Questionable"), , drop = FALSE]
    if (nrow(inj) > 0L) {
      sev <- match(inj$status, c("Questionable", "Doubtful", "Out"), nomatch = 0L)
      inj$.sev <- sev
      inj$.pid <- if ("player_id" %in% names(inj)) {
        pid <- trimws(as.character(inj$player_id))
        ifelse(is.na(pid) | !nzchar(pid), NA_character_, pid)
      } else {
        rep(NA_character_, nrow(inj))
      }
      inj$.norm <- .shadow_norm_name(inj$player_name)
      inj$.key <- ifelse(!is.na(inj$.pid), paste0("id:", inj$.pid), paste0("nm:", inj$.norm))
      inj <- inj[order(-inj$.sev), , drop = FALSE]
      inj <- inj[!duplicated(paste(inj$team_name, inj$.key, sep = "|")), , drop = FALSE]

      pr_pid <- if ("athlete_id" %in% names(pr)) {
        pid <- trimws(as.character(pr$athlete_id))
        ifelse(is.na(pid) | !nzchar(pid), NA_character_, pid)
      } else if ("player_id" %in% names(pr)) {
        pid <- trimws(as.character(pr$player_id))
        ifelse(is.na(pid) | !nzchar(pid), NA_character_, pid)
      } else {
        rep(NA_character_, nrow(pr))
      }
      pr_norm <- .shadow_norm_name(pr$player_name)
      pr_bpm <- as.numeric(pr$bpm)
      pr_min <- as.numeric(pr$avg_min)

      bpm <- rep(NA_real_, nrow(inj))
      avg_min <- rep(NA_real_, nrow(inj))

      # Match player_id first, then fallback to normalized player_name
      hit_id <- match(inj$.pid, pr_pid)
      has_id <- !is.na(inj$.pid) & !is.na(hit_id)
      bpm[has_id] <- pr_bpm[hit_id[has_id]]
      avg_min[has_id] <- pr_min[hit_id[has_id]]

      unm <- which(is.na(bpm))
      if (length(unm) > 0L) {
        hit_nm <- match(inj$.norm[unm], pr_norm)
        has_nm <- !is.na(hit_nm) & nzchar(inj$.norm[unm])
        bpm[unm[has_nm]] <- pr_bpm[hit_nm[has_nm]]
        avg_min[unm[has_nm]] <- pr_min[hit_nm[has_nm]]
      }

      bpm[is.na(bpm)] <- -2.0
      avg_min[is.na(avg_min)] <- 0.0
      imp_pts <- pmax(0.0, (bpm + 2.0) * (avg_min / 36.0))
      p_excess <- pmax(0.0, unname(rates[inj$status]) - unname(rates[["none"]]))
      miss_pts <- p_excess * imp_pts
      team_miss <- tapply(miss_pts, inj$team_name, sum, na.rm = TRUE)
    }
  }

  for (i in seq_len(n)) {
    p <- as.numeric(shadow_prob[i])
    if (is.na(p)) next
    h_miss <- if (home_team[i] %in% names(team_miss)) as.numeric(team_miss[[home_team[i]]]) else 0.0
    a_miss <- if (away_team[i] %in% names(team_miss)) as.numeric(team_miss[[away_team[i]]]) else 0.0
    delta_rep_pts <- a_miss - h_miss
    p_clamped <- pmin(pmax(p, 1e-5), 1 - 1e-5)
    out[i] <- round(stats::plogis(stats::qlogis(p_clamped) + beta * delta_rep_pts), 4)
  }
  out
}

# Option B (bottom-up engine delta):
#   bu_delta = (nrtg_home_inj - nrtg_home_base) - (nrtg_away_inj - nrtg_away_base)
#   shadow_inj_bu_prob = pnorm((predicted_margin + bu_delta) / sigma_game)
shadow_injury_bu_probs <- function(home_team, away_team, shadow_prob,
                                   predicted_margin, sigma_game,
                                   injury_df, active_rosters, player_ratings,
                                   compute_team_live_rating_fn,
                                   default_sigma = 11.8) {
  n <- length(shadow_prob)
  out <- rep(NA_real_, n)
  if (!n || is.null(injury_df) || is.null(active_rosters) || is.null(player_ratings) ||
      is.null(compute_team_live_rating_fn)) {
    return(out)
  }

  priced_idx <- which(!is.na(shadow_prob))
  if (!length(priced_idx)) return(out)

  teams <- unique(c(home_team[priced_idx], away_team[priced_idx]))
  empty_inj <- data.frame(team_name = character(0), player_name = character(0),
                          player_id = integer(0), status = character(0),
                          stringsAsFactors = FALSE)
  team_delta <- setNames(numeric(length(teams)), teams)
  for (tm in teams) {
    base_res <- compute_team_live_rating_fn(tm, active_rosters, player_ratings, empty_inj)
    inj_res  <- compute_team_live_rating_fn(tm, active_rosters, player_ratings, injury_df)
    team_delta[[tm]] <- as.numeric(inj_res$net_rating) - as.numeric(base_res$net_rating)
  }

  for (i in priced_idx) {
    p <- as.numeric(shadow_prob[i])
    sig <- if (length(sigma_game) >= i && is.finite(sigma_game[i]) && sigma_game[i] > 0) {
      as.numeric(sigma_game[i])
    } else {
      default_sigma
    }
    base_m <- if (length(predicted_margin) >= i && is.finite(predicted_margin[i])) {
      as.numeric(predicted_margin[i])
    } else {
      stats::qnorm(pmin(pmax(p, 1e-5), 1 - 1e-5)) * sig
    }
    bu_delta <- team_delta[[home_team[i]]] - team_delta[[away_team[i]]]
    p_bu <- stats::pnorm((base_m + bu_delta) / sig)
    out[i] <- round(pmin(pmax(p_bu, 1e-5), 1 - 1e-5), 4)
  }
  out
}

# Paired comparison of Daily-Base vs Option A (offset) and Option B (bottom-up)
# on finished morning-window games with non-NA injury-arm probabilities.
shadow_compare_injury <- function(games, n_boot = 2000L, seed = 515L, min_n = 20L) {
  inw <- shadow_in_window(games$shadow_logged_at)
  has_all <- !is.na(games$shadow_prob) &
    !is.na(games$shadow_inj_offset_prob) &
    !is.na(games$shadow_inj_bu_prob) &
    !is.na(games$home_won)
  g <- games[inw & has_all, , drop = FALSE]
  n <- nrow(g)
  res <- list(n = n, min_n = min_n, ready = n >= min_n)
  if (!res$ready) return(res)

  y <- as.numeric(g$home_won == "TRUE")
  pb <- as.numeric(g$shadow_prob)
  po <- as.numeric(g$shadow_inj_offset_prob)
  pbu <- as.numeric(g$shadow_inj_bu_prob)
  ll <- function(p) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); -(y * log(p) + (1 - y) * log(1 - p)) }

  bb <- (pb - y)^2; bo <- (po - y)^2; bbu <- (pbu - y)^2
  do <- bo - bb
  dbu <- bbu - bb

  set.seed(seed)
  boot_idx <- replicate(n_boot, sample.int(n, n, replace = TRUE))
  boot_do <- colMeans(matrix(do[boot_idx], nrow = n))
  boot_dbu <- colMeans(matrix(dbu[boot_idx], nrow = n))

  res$base_correct <- sum((pb >= 0.5) == (y == 1))
  res$offset_correct <- sum((po >= 0.5) == (y == 1))
  res$bu_correct <- sum((pbu >= 0.5) == (y == 1))
  res$brier_base <- mean(bb)
  res$brier_offset <- mean(bo)
  res$brier_bu <- mean(bbu)
  res$logloss_base <- mean(ll(pb))
  res$logloss_offset <- mean(ll(po))
  res$logloss_bu <- mean(ll(pbu))
  res$brier_diff_offset <- mean(do)
  res$brier_diff_offset_ci <- unname(stats::quantile(boot_do, c(0.025, 0.975)))
  res$brier_diff_bu <- mean(dbu)
  res$brier_diff_bu_ci <- unname(stats::quantile(boot_dbu, c(0.025, 0.975)))
  res$mean_abs_diff_offset <- mean(abs(po - pb))
  res$mean_abs_diff_bu <- mean(abs(pbu - pb))
  res$n_boot <- n_boot
  res
}

# ---- in-season ratings arm (NBA_analytics#637) -------------------------------
# The published ratings with `new - old` box-score team ratings put through the
# blend the way season_simulator.R does: the shots/fatigue and team-profile
# ratings are built on the box-score rating, so all three move and are recentred;
# the possession rating does not. `old` must reproduce the published box-score
# ratings, otherwise the difference would be measured from the wrong place.
SHADOW_BOX_BUILT <- c("bottom_up", "shot_fatigue", "embeddings")

shadow_reblend_ratings <- function(R0, old, new, weights, tol = 0.05) {
  no <- function(reason) list(ok = FALSE, ratings = NULL, reason = reason)
  teams <- names(old)
  if (length(teams) != R0$n || !setequal(teams, names(new)) || !all(teams %in% names(R0$abbr))) {
    return(no("a team is missing from the recomputed ratings"))
  }
  new <- new[teams]
  M <- vapply(names(weights), function(k) as.numeric(R0[[k]][teams]), numeric(length(teams)))
  if (!all(is.finite(c(M, old, new)))) return(no("a team rating is missing or not a number"))
  if (max(abs(old - M[, "bottom_up"])) > tol) {
    return(no("recomputed player ratings do not match the published ones"))
  }
  blend <- c(M %*% weights)
  if (max(abs(blend - R0$rating[teams])) > tol) {
    return(no("the published blend does not match its parts"))
  }
  d <- unname(new - old)
  if (all(d == 0)) return(list(ok = TRUE, ratings = R0, reason = ""))
  for (k in SHADOW_BOX_BUILT) {
    v <- M[, k] + d
    M[, k] <- round(v - mean(v), 2)
  }
  blend <- c(M %*% weights)
  put <- function(v) c(setNames(v, teams), setNames(v, unname(R0$abbr[teams])))
  R <- R0
  R$rating <- put(round(blend, 2))[names(R0$rating)]
  R$sd <- put(round(sqrt(c((M - blend)^2 %*% weights)), 2))[names(R0$sd)]
  for (k in SHADOW_BOX_BUILT) R[[k]] <- put(M[, k])[names(R0[[k]])]
  list(ok = TRUE, ratings = R, reason = "")
}

# Paired comparison of the in-season ratings arm with the normal shadow forecast on
# finished morning-window games. Negative = the arm was closer.
shadow_compare_ratings <- function(games, n_boot = 2000L, seed = 637L, min_n = 20L) {
  keep <- shadow_in_window(games$shadow_logged_at) & !is.na(games$shadow_prob) &
    !is.na(games$shadow_ratings_prob) & !is.na(games$home_won)
  g <- games[keep, , drop = FALSE]
  n <- nrow(g)
  res <- list(n = n, min_n = min_n, ready = n >= min_n)
  if (!res$ready) return(res)
  y <- as.numeric(g$home_won == "TRUE")
  p0 <- as.numeric(g$shadow_prob); p1 <- as.numeric(g$shadow_ratings_prob)
  ll <- function(p) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); -(y * log(p) + (1 - y) * log(1 - p)) }
  d <- ll(p1) - ll(p0)
  set.seed(seed)
  boot <- vapply(seq_len(n_boot), function(i) mean(d[sample.int(n, n, replace = TRUE)]), numeric(1))
  res$base_correct <- sum((p0 >= 0.5) == (y == 1))
  res$arm_correct <- sum((p1 >= 0.5) == (y == 1))
  res$logloss_base <- mean(ll(p0)); res$logloss_arm <- mean(ll(p1))
  res$logloss_diff <- mean(d)
  res$logloss_diff_ci <- unname(stats::quantile(boot, c(0.025, 0.975)))
  res$mean_abs_diff <- mean(abs(p1 - p0))
  res$n_boot <- n_boot
  res
}
