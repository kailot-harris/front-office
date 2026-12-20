# ==============================================================================
# R/home_advantage.R - helpers for the home-advantage study (NBA_analytics#561).
# Research only; not sourced by any pipeline stage. Tested in
# tests/test_home_advantage.R.
#
#   ha_boot_means()     bootstrap of column means, resampling whole blocks
#                       (a block of one row = the game bootstrap).
#   ha_elo_league()     league home term updated Elo-style, one date at a time.
#   ha_elo_team()       per-team home term updated the same way.
#   ha_prior_home_road() a team's home and road margin sums over earlier dates.
#   ha_split_half()     odd/even split-half reliability of home minus road margin.
#   ha_probit_shift()   move a probability by a change in points on the probit scale.
#   ha_rest_days(), ha_tz_crossed()   schedule terms from game dates alone.
# ==============================================================================

# S: rows x columns of per-row scores. block: one label per row. Each resample
# draws blocks with replacement (as many as there are blocks) and returns the
# mean over the rows of the drawn blocks. Returns n_boot x ncol(S). The caller
# sets the seed.
ha_boot_means <- function(S, block, n_boot, chunk = 200L) {
  S <- as.matrix(S)
  stopifnot(length(block) == nrow(S), !anyNA(block))
  f <- factor(block)
  sums <- rowsum(S, f, reorder = TRUE)
  cnt <- as.numeric(table(f))
  nb <- length(cnt)
  out <- matrix(NA_real_, 0, ncol(S), dimnames = list(NULL, colnames(S)))
  done <- 0L
  while (done < n_boot) {
    b <- min(chunk, n_boot - done)
    W <- rmultinom(b, nb, rep(1 / nb, nb))          # nb x b draw counts
    out <- rbind(out, crossprod(W, sums) / as.vector(crossprod(W, cnt)))
    done <- done + b
  }
  out
}
ha_q95 <- function(x) { x <- x[is.finite(x)]; if (length(x) < 10) c(NA_real_, NA_real_) else unname(quantile(x, c(.025, .975))) }

# League home term, Elo-style. Games must be in date order. Every game on a date
# is forecast with the term as it stood after the previous date; then the
# updates of that date are added. h is on the logit scale.
#   type "win":    h <- h + K * (y - p)
#   type "margin": h <- h + K * cpl * (margin - (h / cpl + beta * D))
#                  (cpl = logit units per point, so the update is in logit units)
# `update` (logical) says which games move the term (e.g. regular season only).
# Returns the term used for each game.
ha_elo_league <- function(date, D, y, margin, slope, h0, K, type = c("win", "margin"),
                          cpl = NA_real_, beta = NA_real_, update = rep(TRUE, length(y))) {
  type <- match.arg(type)
  n <- length(y)
  stopifnot(length(date) == n, length(D) == n, length(margin) == n, length(update) == n)
  d <- as.numeric(date)
  if (is.unsorted(d)) stop("ha_elo_league: games must be in date order")
  if (type == "margin" && (!is.finite(cpl) || !is.finite(beta))) stop("margin update needs cpl and beta")
  h_used <- numeric(n)
  h <- h0
  starts <- which(c(TRUE, d[-1] != d[-n]))
  ends <- c(starts[-1] - 1L, n)
  for (j in seq_along(starts)) {
    i <- starts[j]:ends[j]
    h_used[i] <- h
    u <- i[update[i]]
    if (length(u)) {
      if (type == "win") h <- h + K * sum(y[u] - plogis(h + slope * D[u]))
      else h <- h + K * cpl * sum(margin[u] - (h / cpl + beta * D[u]))
    }
  }
  h_used
}

# Per-team home term: each team's term starts at h0 (named vector or one number)
# and is moved only by that team's home games, by the same rule. Date batches as
# above (a team plays at most once a date, so this only fixes the order).
ha_elo_team <- function(date, home_team, D, y, margin, slope, h0, K, type = c("win", "margin"),
                        cpl = NA_real_, beta = NA_real_, update = rep(TRUE, length(y))) {
  type <- match.arg(type)
  n <- length(y)
  d <- as.numeric(date)
  if (is.unsorted(d)) stop("ha_elo_team: games must be in date order")
  teams <- unique(home_team)
  st <- setNames(rep(if (length(h0) == 1) h0 else NA_real_, length(teams)), teams)
  if (length(h0) > 1) st[] <- h0[teams]
  if (anyNA(st)) stop("ha_elo_team: no starting term for some team")
  h_used <- numeric(n)
  starts <- which(c(TRUE, d[-1] != d[-n]))
  ends <- c(starts[-1] - 1L, n)
  for (j in seq_along(starts)) {
    i <- starts[j]:ends[j]
    h_used[i] <- st[home_team[i]]
    u <- i[update[i]]
    if (length(u)) {
      hu <- st[home_team[u]]
      step <- if (type == "win") K * (y[u] - plogis(hu + slope * D[u])) else
        K * cpl * (margin[u] - (hu / cpl + beta * D[u]))
      st[home_team[u]] <- hu + step        # one home game per team per date
    }
  }
  h_used
}

# A team's earlier home and road games (strictly earlier date, same key):
# returns n_home, sum_home, n_road, sum_road of `margin` (team's point margin).
ha_prior_home_road <- function(key, date, is_home, margin) {
  stopifnot(!anyNA(key), !anyNA(date), !anyNA(is_home), !anyNA(margin))
  X <- cbind(n_home = as.numeric(is_home), sum_home = margin * is_home,
             n_road = as.numeric(!is_home), sum_road = margin * !is_home)
  qf_prior_sums(key, date, X)[, 1:4, drop = FALSE]
}

# Split-half reliability of home margin minus road margin within each unit.
# Home games and road games are each split odd/even in date order; half A
# takes the first n odd home and first n odd road games, half B the even ones.
# Returns data.frame(n, units, r, spearman_brown).
ha_split_half <- function(unit, date, is_home, margin, max_n, min_units = 30L) {
  o <- order(unit, is_home, date)
  u <- unit[o]; h <- is_home[o]; m <- margin[o]
  grp <- paste(u, h)
  k <- ave(seq_along(grp), grp, FUN = seq_along)
  half <- ifelse(k %% 2 == 1, "A", "B")
  j <- (k + 1L) %/% 2L
  uu <- unique(u)
  cm <- function(sel) {
    key <- paste(grp[sel], half[sel])
    v <- ave(m[sel], key, FUN = cumsum) / j[sel]
    M <- matrix(NA_real_, length(uu), max_n)
    M[cbind(match(u[sel], uu), j[sel])] <- v
    M
  }
  sel <- j <= max_n
  get <- function(hh, hv) { s <- sel & half == hh & h == hv; cm(s) }
  A <- get("A", TRUE) - get("A", FALSE)
  B <- get("B", TRUE) - get("B", FALSE)
  out <- lapply(seq_len(max_n), function(n) {
    ok <- is.finite(A[, n]) & is.finite(B[, n])
    if (sum(ok) < min_units) return(NULL)
    r <- cor(A[ok, n], B[ok, n])
    data.frame(n = n, units = sum(ok), r = r, spearman_brown = 2 * r / (1 + r))
  })
  do.call(rbind, out)
}

# Probit-scale shift: the production forecast is pnorm(margin / sigma) (per-team
# sd terms ignored here), so a change of `delta_pts` in the home term moves it to
# pnorm(qnorm(p) + delta_pts / sigma).
ha_probit_shift <- function(p, delta_pts, sigma = 11.8) {
  stopifnot(all(p > 0 & p < 1, na.rm = TRUE))
  pnorm(qnorm(p) + delta_pts / sigma)
}

# Days since the team's previous game in the same key (season), capped; the
# first game of a key gets `first`.
ha_rest_days <- function(key, date, cap = 3L, first = cap) {
  o <- order(key, date)
  d <- as.numeric(date[o]); k <- key[o]
  prev <- c(NA, d[-length(d)]); prev[c(TRUE, k[-1] != k[-length(k)])] <- NA
  r <- pmin(d - prev, cap); r[is.na(r)] <- first
  out <- numeric(length(r)); out[o] <- r
  out
}

# Time zones crossed by a team arriving at this game's venue from its previous
# game's venue (same key); first game of a key: from its own home venue.
# tz_venue: offset of this game's venue; tz_own: offset of the team's own home.
ha_tz_crossed <- function(key, date, tz_venue, tz_own) {
  o <- order(key, date)
  k <- key[o]; v <- tz_venue[o]
  prev <- c(NA, v[-length(v)]); prev[c(TRUE, k[-1] != k[-length(k)])] <- NA
  prev[is.na(prev)] <- tz_own[o][is.na(prev)]
  out <- numeric(length(v)); out[o] <- abs(v - prev)
  out
}

# Which games may move an Elo-style path while tuning with one season left out:
# regular-season games of every season except the left-out one. The term is
# held where it stood across the left-out season (as across any gap between
# study seasons). NBA_analytics#561 review: the first version let the left-out
# season's results move the path the step size was tuned on.
ha_update_mask <- function(season_type, season, left_out = NULL) {
  as.integer(season_type) == 2L & !(season %in% left_out)
}

# Probit-scale curve of the production forecast over home terms `hs` (points),
# from logged probabilities `p` made with home term `h_logged` and scale `sigma`.
# Returns a games x terms matrix of probabilities.
ha_home_curve <- function(p, hs, h_logged, sigma) {
  P <- sapply(hs, function(H) ha_probit_shift(p, H - h_logged, sigma))
  if (is.null(dim(P))) P <- matrix(P, nrow = length(p))
  colnames(P) <- sprintf("H%.1f", hs)
  P
}

# A named constant read from an R file's top-level assignments (e.g. config.R),
# without running the file.
ha_read_constant <- function(path, name) {
  for (e in parse(path)) if (is.call(e) && as.character(e[[1]]) %in% c("<-", "=") &&
                             identical(as.character(e[[2]]), name)) return(eval(e[[3]], baseenv()))
  stop("constant ", name, " not found in ", path)
}
