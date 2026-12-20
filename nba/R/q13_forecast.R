# ==============================================================================
# R/q13_forecast.R - helpers for the first-three-quarters forecast backtest
# (NBA_analytics#559). Research only; not sourced by any pipeline stage.
# Tested in tests/test_q13_forecast.R.
#
# Needs R/fourth_quarter.R (possession states, garbage-time flag) and
# pbp_cache_utils.R (pbp_apply_play_order) loaded first for qf_team_games().
#
#   qf_team_games()   season play-by-play -> one row per team per game with points
#                     and possessions by part of the game (same game checks and
#                     possession count as tools/fourth_quarter_study.R).
#   qf_prior_sums()   sums over a team's earlier games (strictly earlier date).
#   qf_rating()       net points per 100 possessions from four sums.
#   qf_half_matrices(), qf_curve(), qf_fit_k(), qf_rel()
#                     odd/even split-half reliability by games, and the
#                     one-number curve r(n) = n / (n + k) fitted to it.
#   qf_fit_map(), qf_predict()   rating difference -> home win probability.
#   qf_brier(), qf_logloss(), qf_accuracy(), qf_fifths(), qf_boot_means()
# ==============================================================================

QF_NEED <- c("game_id", "game_date", "season_type", "period_number", "clock_display_value", "home_score",
             "away_score", "type_text", "team_id", "home_team_id", "away_team_id", "home_team_abbrev",
             "away_team_abbrev", "shooting_play", "scoring_play", "score_value", "game_play_number")
QF_NO_ACTOR <- c("End Period", "End Game", "Timeout", "Official Timeout", "Short Timeout", "Full Timeout",
                 "Start Period", "Start Game", "")
QF_PARTS <- c("q1", "q13", "q4_all", "q4_main")
# Garbage-time rule of NBA_analytics#556: a fourth-quarter lead of at least 25 with more than 9
# minutes left, 20 with 6 to 9, or 15 with 6 or fewer (the arguments of fq_trigger()).
QF_GARBAGE_RULE <- c(25, 20, 15)

# One season of play-by-play -> team-game rows. `garbage_rule` as fq_trigger().
# Returns list(tg, bad, counts). Stops on missing columns.
qf_team_games <- function(d, garbage_rule = QF_GARBAGE_RULE, tag = "Q13") {
  d <- as.data.frame(d)
  miss <- setdiff(QF_NEED, names(d))
  if (length(miss)) stop("play-by-play lacks columns: ", paste(miss, collapse = ", "))
  counts <- list(rows_in = nrow(d))
  d <- pbp_apply_play_order(d, tag = tag)
  for (cl in c("game_id", "team_id", "home_team_id", "away_team_id")) d[[cl]] <- .pbp_as_character(d[[cl]])
  d$type_text <- as.character(d$type_text); d$type_text[is.na(d$type_text)] <- ""
  d$season_type <- as.integer(d$season_type)
  gst <- d[!duplicated(d$game_id), c("game_id", "season_type")]
  counts$games_by_season_type <- as.list(table(gst$season_type))
  d <- d[d$season_type %in% c(2L, 3L), , drop = FALSE]
  exact_dup <- duplicated(d[, QF_NEED])
  counts$duplicate_rows_exact_dropped <- sum(exact_dup)
  d <- d[!exact_dup, , drop = FALSE]
  counts$duplicate_keys_not_exact <- sum(duplicated(paste(d$game_id, d$game_play_number)))
  d <- d[order(d$game_id, d$game_play_number), , drop = FALSE]
  rownames(d) <- NULL
  for (cl in c("game_date", "period_number", "home_score", "away_score", "clock_display_value"))
    counts[[paste0("na_", cl)]] <- sum(is.na(d[[cl]]))
  actor <- !d$type_text %in% QF_NO_ACTOR
  counts$na_team_id_on_action_plays <- sum(is.na(d$team_id) & actor)
  d$home_score <- as.numeric(d$home_score); d$away_score <- as.numeric(d$away_score)
  d$period_number <- as.integer(d$period_number)
  d$score_value <- suppressWarnings(as.numeric(d$score_value))
  d$scoring_play <- !is.na(d$scoring_play) & as.logical(d$scoring_play)
  d$shooting_play <- !is.na(d$shooting_play) & as.logical(d$shooting_play)
  d$side <- ifelse(!is.na(d$team_id) & d$team_id == d$home_team_id, "home",
                   ifelse(!is.na(d$team_id) & d$team_id == d$away_team_id, "away", NA_character_))
  n <- nrow(d)
  newg <- c(TRUE, d$game_id[-1] != d$game_id[-n])
  dh <- c(NA, diff(d$home_score)); da <- c(NA, diff(d$away_score))
  dh[newg] <- d$home_score[newg]; da[newg] <- d$away_score[newg]
  dec <- (!is.na(dh) & dh < 0) | (!is.na(da) & da < 0)
  last <- !duplicated(d$game_id, fromLast = TRUE)
  ftp <- startsWith(d$type_text, "Free Throw")
  sv <- ifelse(d$scoring_play & ftp, 1, ifelse(d$scoring_play & !is.na(d$score_value), d$score_value, 0))
  sp <- rowsum(cbind(h = sv * (d$side %in% "home"), a = sv * (d$side %in% "away")), d$game_id)
  fin <- data.frame(game_id = d$game_id[last], fh = d$home_score[last], fa = d$away_score[last], stringsAsFactors = FALSE)
  fin$sh <- sp[fin$game_id, "h"]; fin$sa <- sp[fin$game_id, "a"]
  fin$mismatch <- is.na(fin$fh) | is.na(fin$fa) | fin$fh != fin$sh | fin$fa != fin$sa
  side_share <- tapply(!is.na(d$side[actor]), d$game_id[actor], mean)
  low_side <- names(side_share)[side_share < 0.9]
  per_max <- tapply(d$period_number, d$game_id, max)
  short <- names(per_max)[per_max < 4]
  bad <- data.frame(game_id = fin$game_id, finals = fin$mismatch, score_decrease = fin$game_id %in% d$game_id[dec],
                    team_ids = fin$game_id %in% low_side, short = fin$game_id %in% short, stringsAsFactors = FALSE)
  bad$any <- bad$finals | bad$score_decrease | bad$team_ids | bad$short
  gm <- d[newg, c("game_id", "game_date", "season_type", "home_team_abbrev", "away_team_abbrev")]
  bad <- merge(bad, gm, by = "game_id")
  counts$regular_games <- sum(gm$season_type == 2L); counts$post_games <- sum(gm$season_type == 3L)
  counts$regular_games_bad_any <- sum(bad$any & bad$season_type == 2L)
  counts$post_games_bad_any <- sum(bad$any & bad$season_type == 3L)
  counts$bad_regular_games_listed <- paste(sprintf("%s %s %s@%s", bad$game_id, bad$game_date, bad$away_team_abbrev,
                                                   bad$home_team_abbrev)[bad$any & bad$season_type == 2L], collapse = "; ")
  keep <- !d$game_id %in% bad$game_id[bad$any]
  d <- d[keep, , drop = FALSE]; dh <- dh[keep]; da <- da[keep]
  rownames(d) <- NULL
  n <- nrow(d)
  if (n == 0) stop("no games left after the game checks")
  newg <- c(TRUE, d$game_id[-1] != d$game_id[-n])
  d$pts_home <- dh; d$pts_away <- da
  d$margin_before <- c(0, d$home_score[-n] - d$away_score[-n]); d$margin_before[newg] <- 0
  d$secs <- fq_clock_secs(d$clock_display_value)
  d$state <- fq_states(d$game_id, d$type_text, d$side, d$shooting_play, d$scoring_play)
  q4 <- d$period_number == 4
  d$gt <- FALSE
  d$gt[q4] <- fq_garbage(d$game_id[q4], abs(d$margin_before[q4]), d$secs[q4], garbage_rule)
  ps <- fq_possessions(d$game_id, d$period_number, d$state, d$type_text, d$side)
  d$poss_start_home <- as.integer(table(factor(ps$row[ps$side == "home"], levels = seq_len(n))))
  d$poss_start_away <- as.integer(table(factor(ps$row[ps$side == "away"], levels = seq_len(n))))
  # final score, overtime included, before regulation-only sums
  lastr <- !duplicated(d$game_id, fromLast = TRUE)
  final <- data.frame(game_id = d$game_id[lastr], fh = d$home_score[lastr], fa = d$away_score[lastr],
                      periods = as.integer(per_max[d$game_id[lastr]]), stringsAsFactors = FALSE)
  rownames(final) <- final$game_id
  r <- d[d$period_number <= 4, , drop = FALSE]
  part <- list(q1 = r$period_number == 1, q13 = r$period_number <= 3, q4_all = r$period_number == 4,
               q4_main = r$period_number == 4 & !r$gt)
  fga <- r$shooting_play & !startsWith(r$type_text, "Free Throw")
  fta <- startsWith(r$type_text, "Free Throw")
  tov <- .fq_is_turnover(r$type_text)
  orb <- r$type_text == "Offensive Rebound"
  est <- fga + 0.44 * fta + tov - orb          # box-score possession estimate, per play
  cols <- list()
  for (sd in c("home", "away")) {
    me <- r$side %in% sd
    pts <- if (sd == "home") r$pts_home else r$pts_away
    pts[is.na(pts)] <- 0
    pst <- if (sd == "home") r$poss_start_home else r$poss_start_away
    m <- do.call(cbind, lapply(QF_PARTS, function(p) cbind(pts * part[[p]], pst * part[[p]])))
    colnames(m) <- as.vector(rbind(paste0("pts_", QF_PARTS), paste0("poss_", QF_PARTS)))
    m <- cbind(m, est_q13 = est * me * part$q13, est_q4 = est * me * part$q4_all)
    cols[[sd]] <- rowsum(m, r$game_id)
  }
  ids <- rownames(cols$home)
  first <- r[!duplicated(r$game_id), ]
  rownames(first) <- first$game_id
  mk <- function(me, op, is_home) {
    a <- cols[[me]][ids, , drop = FALSE]; b <- cols[[op]][ids, , drop = FALSE]
    off <- a; colnames(off) <- paste0("off_", colnames(a))
    def <- b; colnames(def) <- paste0("def_", colnames(b))
    data.frame(game_id = ids, game_date = as.Date(first[ids, "game_date"]), season_type = first[ids, "season_type"],
               team = if (is_home) first[ids, "home_team_abbrev"] else first[ids, "away_team_abbrev"],
               opp = if (is_home) first[ids, "away_team_abbrev"] else first[ids, "home_team_abbrev"],
               home = is_home,
               final_for = if (is_home) final[ids, "fh"] else final[ids, "fa"],
               final_against = if (is_home) final[ids, "fa"] else final[ids, "fh"],
               periods = final[ids, "periods"],
               off, def, stringsAsFactors = FALSE, check.names = FALSE)
  }
  tg <- rbind(mk("home", "away", TRUE), mk("away", "home", FALSE))
  rownames(tg) <- NULL
  cnt <- table(tg$team[tg$season_type == 2L])
  league <- names(cnt)[cnt >= 20]
  odd <- unique(tg$game_id[!tg$team %in% league])
  counts$non_league_games_dropped <- paste(unique(sprintf("%s %s v %s", tg$game_id, tg$team, tg$opp)[tg$game_id %in% odd & tg$home]),
                                           collapse = "; ")
  tg <- tg[!tg$game_id %in% odd, , drop = FALSE]
  counts$league_teams <- length(league)
  counts$tied_finals <- sum(tg$final_for == tg$final_against) / 2
  counts$regular_games_kept <- sum(tg$season_type == 2L) / 2
  counts$post_games_kept <- sum(tg$season_type == 3L) / 2
  counts$ot_games_kept <- sum(tg$periods > 4) / 2
  list(tg = tg, bad = bad, counts = counts)
}

# Sums of the columns of X over rows with the same key and a strictly earlier
# date. Returns a matrix in the input row order with an extra column `n_prior`
# (number of such rows). Two rows of a key on one date see the same history.
qf_prior_sums <- function(key, date, X) {
  X <- as.matrix(X)
  stopifnot(length(key) == nrow(X), length(date) == nrow(X), !anyNA(key), !anyNA(date))
  if (anyNA(X)) stop("qf_prior_sums: missing values in the sums")
  d <- as.numeric(date)
  o <- order(key, d)
  Xo <- cbind(X[o, , drop = FALSE], n_prior = 1)
  ko <- key[o]; do <- d[o]
  C <- apply(Xo, 2, cumsum)
  if (is.null(dim(C))) C <- matrix(C, nrow = 1, dimnames = list(NULL, colnames(Xo)))
  before <- C - Xo                                   # all earlier rows, any key
  first_key <- match(ko, ko)                         # first row of the key
  first_kd <- match(paste(ko, do), paste(ko, do))    # first row of the key on that date
  out <- before[first_kd, , drop = FALSE] - before[first_key, , drop = FALSE]
  res <- matrix(NA_real_, nrow(out), ncol(out), dimnames = list(NULL, colnames(Xo)))
  res[o, ] <- out
  res
}

# Net points per 100 possessions. No possessions on either side -> `empty`
# (the league mean, 0 for a net figure).
qf_rating <- function(pf, nf, pa, na, empty = 0) {
  ok <- nf > 0 & na > 0
  out <- rep(empty, length(pf))
  out[ok] <- 100 * (pf[ok] / nf[ok] - pa[ok] / na[ok])
  out
}

qf_rel <- function(n, k) n / (n + k)

# Odd/even halves in date order within each unit; rating from the first n games
# of each half, n = 1..max_n. `ord` gives date order within unit. Returns
# list(A, B) of unit x n matrices (NA where a half has fewer than n games).
qf_half_matrices <- function(unit, ord, pf, nf, pa, na, max_n) {
  o <- order(unit, ord)
  u <- unit[o]
  k <- ave(seq_along(u), u, FUN = seq_along)
  half <- ifelse(k %% 2 == 1, "A", "B")
  j <- (k + 1L) %/% 2L
  uu <- unique(u)
  mats <- lapply(c("A", "B"), function(h) {
    sel <- half == h & j <= max_n
    key <- paste(u[sel], h)
    cs <- function(x) ave(x[o][sel], key, FUN = cumsum)
    r <- qf_rating(cs(pf), cs(nf), cs(pa), cs(na), empty = NA_real_)
    M <- matrix(NA_real_, length(uu), max_n, dimnames = list(uu, NULL))
    M[cbind(match(u[sel], uu), j[sel])] <- r
    M
  })
  names(mats) <- c("A", "B")
  mats
}

# Split-half r at each n over the units in `keep` (logical or names); a grid
# point needs min_units units with both halves.
qf_curve <- function(mats, keep = NULL, min_units = 30L) {
  A <- mats$A; B <- mats$B
  if (!is.null(keep)) { A <- A[keep, , drop = FALSE]; B <- B[keep, , drop = FALSE] }
  out <- lapply(seq_len(ncol(A)), function(n) {
    ok <- is.finite(A[, n]) & is.finite(B[, n])
    if (sum(ok) < min_units) return(NULL)
    data.frame(n = n, units = sum(ok), r = cor(A[ok, n], B[ok, n]))
  })
  do.call(rbind, out)
}

# Least-squares fit of r(n) = n / (n + k) to a measured curve. k is the number
# of games at which the figure is half signal, half chance.
qf_fit_k <- function(n, r) {
  stopifnot(length(n) == length(r), length(n) >= 3)
  f <- function(lk) sum((r - n / (n + exp(lk)))^2)
  exp(optimize(f, c(log(0.01), log(10000)))$minimum)
}

# Rating difference -> home win probability, by logistic regression.
qf_fit_map <- function(diff, y) {
  stopifnot(length(diff) == length(y), all(y %in% c(0, 1)), !anyNA(diff))
  fit <- suppressWarnings(glm.fit(cbind(1, diff), y, family = binomial()))
  if (!fit$converged) stop("qf_fit_map: logistic fit did not converge")
  setNames(as.numeric(fit$coefficients), c("intercept", "slope"))
}
qf_predict <- function(coef, diff) plogis(coef[["intercept"]] + coef[["slope"]] * diff)

qf_brier <- function(p, y) (p - y)^2
qf_logloss <- function(p, y, eps = 1e-6) {
  p <- pmin(pmax(p, eps), 1 - eps)
  -(y * log(p) + (1 - y) * log(1 - p))
}
# A forecast of exactly 0.5 picks nobody and scores half.
qf_accuracy <- function(p, y) ifelse(p == 0.5, 0.5, as.numeric((p > 0.5) == (y == 1)))

# Calibration by fifth of the forecast (equal-count groups, ties by order).
qf_fifths <- function(p, y, groups = 5L) {
  n <- length(p)
  g <- ceiling(groups * rank(p, ties.method = "first") / n)
  do.call(rbind, lapply(seq_len(groups), function(i) {
    s <- g == i
    data.frame(fifth = i, games = sum(s), mean_forecast = mean(p[s]), home_wins = sum(y[s]),
               home_win_share = mean(y[s]), lowest = min(p[s]), highest = max(p[s]))
  }))
}

# Game bootstrap: resample rows (games) of the per-game score matrix S with
# replacement; returns n_boot x ncol(S) column means. The caller sets the seed.
qf_boot_means <- function(S, n_boot, chunk = 200L) {
  S <- as.matrix(S)
  n <- nrow(S)
  out <- matrix(NA_real_, 0, ncol(S), dimnames = list(NULL, colnames(S)))
  done <- 0L
  while (done < n_boot) {
    b <- min(chunk, n_boot - done)
    W <- rmultinom(b, n, rep(1 / n, n))
    out <- rbind(out, crossprod(W, S) / n)
    done <- done + b
  }
  out
}
qf_q95 <- function(x) { x <- x[is.finite(x)]; if (length(x) < 10) c(NA_real_, NA_real_) else unname(quantile(x, c(.025, .975))) }
