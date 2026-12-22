# ==============================================================================
# R/change_board.R - Change board: shuffle test and per-view false-alarm limit
# A player is listed when their per-minute level over the last n games differs from
# their own earlier games this season by more than shuffling the games explains.
# Needs R/hot_players.R first (HP_STATS, HP_MIN_MPG, HP_ACTIVE_DAYS, HP_USUAL_GAMES).
# Base R + stats only.
# ==============================================================================

CB_SHUFFLE_CHUNK <- 5000L   # shuffles per matrix; keeps the 0/1 matrix small
CB_WINDOWS <- c(9L, 18L)    # design: last 9 or 18 games against the earlier games
CB_BH_Q    <- 0.10          # design: Benjamini-Hochberg at 10% per view
# Owner, 2026-12-22 (design Amendment 1, after study #613): steals are dropped from
# this board, so it shows six stats. HP_STATS keeps steals for Hot Players.
CB_STATS <- c("pra", "pts", "reb", "ast", "fg3m", "blk")
# Design Amendment 2 (study #613): the start is shown to the day.
CB_DATE_DISPLAY <- "date"

# Per-minute rates. recent: logical, TRUE for the recent games.
cb_rates <- function(stat, min, recent) {
  e <- sum(stat[!recent]) / sum(min[!recent]); r <- sum(stat[recent]) / sum(min[recent])
  list(earlier = e, recent = r, change = r - e)
}

# Two-sided shuffle p = (1 + #{|shuffled| >= |observed|}) / (1 + B). Each shuffle
# picks n_recent games as "recent"; a game's stat and minutes stay together.
# b shuffles first; when p < more_below, a fresh run of b_more decides p.
# attr "b" = shuffles run in total. The caller's RNG state is restored.
cb_shuffle_p <- function(stat, min, n_recent, seed, b = 2000L, b_more = 200000L, more_below = 0.01) {
  g <- length(stat); n_recent <- as.integer(n_recent)
  if (length(min) != g || n_recent < 1L || n_recent >= g) stop("cb_shuffle_p(): need 1 <= n_recent < games")
  X <- sum(stat); M <- sum(min)
  idx <- seq_len(g)
  obs <- abs(cb_rates(stat, min, idx > g - n_recent)$change)
  tol <- 1e-9 * max(obs, 1e-12)            # exact ties must count as ties
  count_run <- function(B) {
    hits <- 0; done <- 0L
    while (done < B) {
      k <- min(CB_SHUFFLE_CHUNK, B - done)
      # k random n_recent-subsets: sort each row of uniforms (one sort on row + u)
      u <- matrix(stats::runif(k * g), k, g)
      o <- order(as.vector(row(u)) + as.vector(u))
      rk <- integer(k * g); rk[o] <- rep(idx, k)
      S <- matrix(as.numeric(rk <= n_recent), k, g)
      sx <- as.vector(S %*% stat); sm <- as.vector(S %*% min)
      ch <- sx / sm - (X - sx) / (M - sm)
      hits <- hits + sum(abs(ch) >= obs - tol)
      done <- done + k
    }
    (1 + hits) / (1 + B)
  }
  had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
  if (had) old <- get(".Random.seed", envir = globalenv())
  on.exit(if (had) assign(".Random.seed", old, envir = globalenv()) else if (exists(".Random.seed", envir = globalenv(), inherits = FALSE)) rm(".Random.seed", envir = globalenv()), add = TRUE)
  set.seed(seed)
  p <- count_run(b); total <- b
  if (p < more_below) { p <- count_run(b_more); total <- b + b_more }
  attr(p, "b") <- total
  p
}

# Ids who count for window n: >= n + 10 games to `through`, 15+ minutes a game over
# the recent n and over the earlier games, and a game in the 14 days to `through`.
# d: one season from hp_clean_box().
cb_eligible <- function(d, n, through) {
  if (length(unique(d$season)) > 1L) stop("cb_eligible() takes one season at a time")
  through <- as.Date(through)
  past <- d[d$date <= through, , drop = FALSE]
  past <- past[order(past$id, past$date, past$game_id), , drop = FALSE]
  keep <- vapply(split(past, past$id), function(g) {
    k <- nrow(g)
    k >= n + HP_USUAL_GAMES &&
      mean(g$min[(k - n + 1L):k]) >= HP_MIN_MPG && mean(g$min[seq_len(k - n)]) >= HP_MIN_MPG &&
      as.integer(through - g$date[k]) <= HP_ACTIVE_DAYS
  }, logical(1))
  names(keep)[keep]
}

# Seed offset from the player, stat and window (not their rank), so their p is stable.
cb_player_seed <- function(id, stat, n) {
  u <- utf8ToInt(paste(id, stat, n))
  as.integer(sum(as.numeric(u) * seq_along(u)) %% 1000003)
}

# One stat x one window: a row per eligible player, tested by shuffling, with
# `listed` = Benjamini-Hochberg at 10% over this call's tests. change36 > 0 means up.
cb_test_view <- function(d, stat, n, through, seed) {
  if (!stat %in% names(HP_STATS)) stop("unknown stat: ", stat)
  through <- as.Date(through)
  ids <- cb_eligible(d, n, through)
  past <- d[d$date <= through & d$id %in% ids, , drop = FALSE]
  past <- past[order(past$id, past$date, past$game_id), , drop = FALSE]
  rows <- lapply(seq_along(ids), function(i) {
    g <- past[past$id == ids[i], , drop = FALSE]; k <- nrow(g)
    recent <- seq_len(k) > k - n
    r <- cb_rates(g[[stat]], g$min, recent)
    data.frame(id = ids[i], change36 = 36 * r$change, earlier36 = 36 * r$earlier, recent36 = 36 * r$recent,
               min_earlier = mean(g$min[!recent]), min_recent = mean(g$min[recent]),
               p = as.numeric(cb_shuffle_p(g[[stat]], g$min, n, seed = seed + cb_player_seed(ids[i], stat, n))), stringsAsFactors = FALSE)
  })
  out <- if (length(rows)) do.call(rbind, rows) else
    data.frame(id = character(), change36 = numeric(), earlier36 = numeric(), recent36 = numeric(),
               min_earlier = numeric(), min_recent = numeric(), p = numeric(), stringsAsFactors = FALSE)
  out$listed <- if (nrow(out)) stats::p.adjust(out$p, "BH") <= CB_BH_Q else logical()
  rownames(out) <- NULL
  out
}

# Best "last k games are after" split for one series. Each side's level is its
# minutes-weighted per-minute rate; the score is the minutes-weighted residual sum
# of squares of per-game rates around the side's level. Among candidates whose
# (after - before) has the sign of `sign`, returns the k with the smallest score,
# or NA_integer_ if none agrees.
cb_best_k <- function(stat, min, sign, max_back, min_back, min_earlier) {
  g <- length(stat)
  ks <- seq.int(min_back, min(max_back, g - min_earlier))
  if (length(ks) == 0L || ks[1L] > ks[length(ks)]) return(NA_integer_)
  cm <- cumsum(min); cs <- cumsum(stat); cq <- cumsum(stat^2 / min)
  nb <- g - ks                                   # games before
  mb <- cm[nb]; sb <- cs[nb]; qb <- cq[nb]
  ma <- cm[g] - mb; sa <- cs[g] - sb; qa <- cq[g] - qb
  lb <- sb / mb; la <- sa / ma
  score <- (qb - sb^2 / mb) + (qa - sa^2 / ma)
  agree <- sign(la - lb) == sign(sign)
  agree[is.na(agree)] <- FALSE
  if (!any(agree)) return(NA_integer_)
  score[!agree] <- Inf
  ks[which.min(score)]
}

# When did the change start? Inputs: one player's games this season in date order,
# already cut at `through`. Returns the estimated start date (first game of the
# "after" side), a 10th-90th percentile range from b resamples (each side's games
# resampled within that side; the full candidate span if under half the resamples agree), and games_since = k. NA dates if no candidate agrees
# with `sign`. The caller's RNG state is restored.
cb_start <- function(stat, min, dates, sign, seed, max_back = 40L, min_back = 3L, min_earlier = 10L, b = 1000L) {
  # `sign` the argument shadows base::sign(); R skips non-functions when a call is looked up, so sign(x) still works.
  stopifnot(all(min > 0))
  g <- length(stat)
  if (length(min) != g || length(dates) != g) stop("cb_start(): stat, min and dates must be the same length")
  none <- list(start_date = as.Date(NA), low_date = as.Date(NA), high_date = as.Date(NA), games_since = NA_integer_, n_used = 0L)
  k <- cb_best_k(stat, min, sign, max_back, min_back, min_earlier)
  if (is.na(k)) return(none)
  had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
  if (had) old <- get(".Random.seed", envir = globalenv())
  on.exit(if (had) assign(".Random.seed", old, envir = globalenv()) else if (exists(".Random.seed", envir = globalenv(), inherits = FALSE)) rm(".Random.seed", envir = globalenv()), add = TRUE)
  set.seed(seed)
  before <- seq_len(g - k); after <- (g - k + 1L):g
  starts <- rep(NA_integer_, b)
  for (i in seq_len(b)) {
    j <- c(before[sample.int(length(before), replace = TRUE)], after[sample.int(length(after), replace = TRUE)])
    kk <- cb_best_k(stat[j], min[j], sign, max_back, min_back, min_earlier)
    if (!is.na(kk)) starts[i] <- g - kk + 1L
  }
  n_used <- sum(!is.na(starts))
  sp <- g - k + 1L
  kmax <- min(max_back, g - min_earlier)
  r <- cb_range(starts, b, sp, g - kmax + 1L, g - min_back + 1L)
  list(start_date = dates[sp], low_date = dates[r[1L]], high_date = dates[r[2L]], games_since = as.integer(k), n_used = as.integer(n_used))
}

# Range widened to include the estimate: positions (low, high) from percentile pair q and start position sp.
cb_widen_range <- function(q, sp) c(min(q[1L], sp), max(q[2L], sp))

# Range of start positions. When fewer than half the b resamples found an agreeing
# start (including none), the range is the full candidate span (pos_lo, pos_hi),
# which always contains the estimate; otherwise the 10th-90th percentiles, widened.
cb_range <- function(starts, b, sp, pos_lo, pos_hi) {
  n_used <- sum(!is.na(starts))
  if (n_used == 0L || n_used < b / 2) return(c(min(pos_lo, sp), max(pos_hi, sp)))
  cb_widen_range(stats::quantile(starts, c(0.1, 0.9), na.rm = TRUE, type = 1, names = FALSE), sp)
}
