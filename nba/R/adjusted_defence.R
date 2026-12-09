# ==============================================================================
# R/adjusted_defence.R - helpers for the adjusted defence study
# (front-office#338 DS-2, study only)
#
# Pure functions, no I/O. Used by tools/adjusted_defence_study.R and tested by
# tests/test_adjusted_defence.R. Zones, the clock parser and the reliability
# machinery (boot_cor, sb, q95, cross_summary) come from R/defensive_onoff.R
# (front-office#335 RS-1) so the two studies share one method.
#
#   join_shots_to_possessions() each shot -> the row of the possession it
#                           belongs to (same rule as join_shots_to_lineups():
#                           game, period, shooting team, end <= clock <= start,
#                           ties to the earlier possession).
#   build_player_design()   sparse 0/1 design: one column per player as a
#                           defender (D:id) and one per player on offence (O:id).
#   game_folds()            K cross-validation folds of whole games.
#   ridge_path_eigen()      ridge coefficients for a lambda grid from one eigen
#                           decomposition; optional prior (shrink toward beta0
#                           instead of zero).
#   ridge_solve()           ridge coefficients for one lambda (Cholesky).
#   ridge_cv()              lambda by K-fold cross-validation over games
#                           (held-out mean squared error).
#   odd_even_games()        half A / half B by schedule order (odd/even game),
#                           the RS-1 / NBA_analytics#253 halving.
#   threshold_curve()       split-half agreement of two coefficient vectors
#                           among defenders with at least n on-floor opponent
#                           shots in each half, over a grid of n.
#   onfloor_overlap()       teammate pairs that share the floor in at least a
#                           given share of the smaller player's possessions.
#   overlap_groups()        connected groups of such pairs.
#
# Model: linear-probability ridge, as rapm_engine.R does for points. y is the
# 0/1 outcome centred on its (weighted) mean, so each coefficient reads as a
# shift in percentage points against an average player. The penalty is
# lambda * ||beta - beta0||^2 with beta0 = 0 (plain ridge) or the previous
# season's estimate (prior-informed ridge).
# ==============================================================================

# shots: game_id, period, team_id (shooting team), secs
# poss:  game_id, period, offense_team_id, start_seconds_remaining, end_seconds_remaining
# Returns the matching row index of poss for every shot (NA when none).
join_shots_to_possessions <- function(shots, poss) {
  stopifnot(requireNamespace("data.table", quietly = TRUE))
  S <- data.table::data.table(
    sid = seq_len(nrow(shots)), game_id = as.character(shots$game_id),
    period = as.integer(shots$period), team = as.character(shots$team_id),
    t = as.numeric(shots$secs))
  P <- data.table::data.table(
    pid = seq_len(nrow(poss)), game_id = as.character(poss$game_id),
    period = as.integer(poss$period), team = as.character(poss$offense_team_id),
    start = as.numeric(poss$start_seconds_remaining), end = as.numeric(poss$end_seconds_remaining))
  m <- P[S, on = .(game_id, period, team, start >= t, end <= t),
         .(sid = i.sid, pid = x.pid, pstart = x.start), nomatch = NA, allow.cartesian = TRUE]
  data.table::setorder(m, sid, -pstart, pid)
  m <- m[!duplicated(m$sid)]
  m$pid[match(seq_len(nrow(shots)), m$sid)]
}

# def, off: character matrices (rows = shots, 5 columns each). players: the
# column universe (character ids). Returns a sparse n x (2 * length(players))
# matrix, columns "D:<id>" then "O:<id>".
build_player_design <- function(def, off, players) {
  stopifnot(requireNamespace("Matrix", quietly = TRUE))
  n <- nrow(def); p <- length(players)
  di <- match(as.vector(def), players); oi <- match(as.vector(off), players)
  rows <- rep(seq_len(n), times = ncol(def))
  ok_d <- !is.na(di); ok_o <- !is.na(oi)
  Matrix::sparseMatrix(
    i = c(rows[ok_d], rep(seq_len(n), times = ncol(off))[ok_o]),
    j = c(di[ok_d], p + oi[ok_o]), x = 1, dims = c(n, 2L * p),
    dimnames = list(NULL, c(paste0("D:", players), paste0("O:", players))))
}

# Whole games into K folds, in a seeded random order.
game_folds <- function(game_ids, K = 5L, seed = 338L) {
  g <- sort(unique(as.character(game_ids)))
  set.seed(seed)
  f <- sample(rep_len(seq_len(K), length(g)))
  setNames(f, g)[as.character(game_ids)]
}

# Ridge path for a grid of lambdas from one eigen decomposition of X'WX.
# XtX: p x p (dense or sparse), Xty: p-vector. beta0: prior (NULL = zero).
# Returns a p x length(lambdas) matrix.
ridge_path_eigen <- function(XtX, Xty, lambdas, beta0 = NULL) {
  e <- eigen(as.matrix(XtX), symmetric = TRUE)
  V <- e$vectors; d <- pmax(e$values, 0)
  out <- matrix(NA_real_, length(Xty), length(lambdas))
  for (i in seq_along(lambdas)) {
    rhs <- as.numeric(Xty) + if (is.null(beta0)) 0 else lambdas[i] * beta0
    out[, i] <- V %*% (crossprod(V, rhs) / (d + lambdas[i]))
  }
  out
}

# One lambda: (X'WX + lambda I) beta = X'Wy + lambda beta0.
ridge_solve <- function(XtX, Xty, lambda, beta0 = NULL) {
  A <- as.matrix(XtX); diag(A) <- diag(A) + lambda
  rhs <- as.numeric(Xty) + if (is.null(beta0)) 0 else lambda * beta0
  R <- chol(A)
  as.numeric(backsolve(R, forwardsolve(t(R), rhs)))
}

# K-fold CV over games. X: sparse design, y: 0/1 outcome (uncentred), folds:
# fold id per row. The training mean is the intercept. Returns the lambda with
# the lowest held-out mean squared error, and the curve.
# y may be a matrix of several outcomes sharing one design (the location
# models): one eigen decomposition per fold serves them all. beta0: NULL, a
# vector (one outcome) or a matrix with one column per outcome. Returns one
# entry per outcome.
ridge_cv <- function(X, y, folds, lambdas, beta0 = NULL) {
  Y <- as.matrix(y); q <- ncol(Y)
  B0 <- if (is.null(beta0)) NULL else as.matrix(beta0)
  K <- sort(unique(folds))
  sse <- array(0, c(q, length(K), length(lambdas))); nn <- numeric(length(K))
  for (k in seq_along(K)) {
    tr <- folds != K[k]
    Xt <- X[tr, , drop = FALSE]
    e <- eigen(as.matrix(Matrix::crossprod(Xt)), symmetric = TRUE)
    V <- e$vectors; d <- pmax(e$values, 0)
    Xte <- X[!tr, , drop = FALSE]
    for (j in seq_len(q)) {
      mu <- mean(Y[tr, j])
      Vty <- crossprod(V, as.numeric(Matrix::crossprod(Xt, Y[tr, j] - mu)))
      Vtb <- if (is.null(B0)) 0 else crossprod(V, B0[, j])
      for (i in seq_along(lambdas)) {
        b <- V %*% ((Vty + lambdas[i] * Vtb) / (d + lambdas[i]))
        pred <- as.numeric(Xte %*% b) + mu
        sse[j, k, i] <- sum((pred - Y[!tr, j])^2)
      }
    }
    nn[k] <- sum(!tr)
  }
  lapply(seq_len(q), function(j) {
    mse <- colSums(matrix(sse[j, , ], nrow = length(K))) / sum(nn)
    list(lambda = lambdas[which.min(mse)], lambdas = lambdas, mse = mse,
         at_edge = which.min(mse) %in% c(1L, length(lambdas)))
  })
}

# Plain fit on rows (optionally weighted): returns coefficients and the mean.
ridge_fit_rows <- function(X, y, lambda, w = NULL, beta0 = NULL) {
  if (is.null(w)) w <- rep(1, length(y))
  keep <- w > 0
  Xk <- X[keep, , drop = FALSE]; yk <- y[keep]; wk <- w[keep]
  mu <- sum(wk * yk) / sum(wk)
  XtX <- Matrix::crossprod(Xk, Xk * wk)
  Xty <- Matrix::crossprod(Xk, wk * (yk - mu))
  list(beta = ridge_solve(XtX, Xty, lambda, beta0), mean = mu)
}

# Half A = odd-numbered games in schedule order (game id), half B = even.
odd_even_games <- function(game_ids) {
  g <- sort(unique(as.character(game_ids)))
  h <- setNames(ifelse(seq_along(g) %% 2L == 1L, "A", "B"), g)
  unname(h[as.character(game_ids)])
}

# Split-half agreement over a grid of minimum samples. bA, bB: coefficient per
# defender in each half; nA, nB: his on-floor opponent shots in each half.
# W: bootstrap weight matrix over the defenders (rows) as in RS-1's make_W.
threshold_curve <- function(bA, bB, nA, nB, grid, W, min_players = 30L) {
  rows <- vector("list", length(grid)); sh_b <- matrix(NA_real_, length(grid), ncol(W))
  for (gi in seq_along(grid)) {
    n <- grid[gi]
    ok <- is.finite(bA) & is.finite(bB) & nA >= n & nB >= n
    k <- sum(ok)
    r <- if (k >= min_players) stats::cor(bA[ok], bB[ok]) else NA_real_
    if (k >= min_players) sh_b[gi, ] <- boot_cor(W, which(ok), bA[ok], bB[ok])
    ci <- q95(sh_b[gi, ]); ci_sb <- q95(sb(sh_b[gi, ]))
    rows[[gi]] <- data.frame(n = n, n_players = k,
      mean_realised_units = if (k > 0) mean(c(nA[ok], nB[ok])) else NA_real_,
      r = r, r_lo = ci[1], r_hi = ci[2], sb_sample = 2 * n, r_sb = sb(r),
      r_sb_lo = ci_sb[1], r_sb_hi = ci_sb[2])
  }
  list(curve = do.call(rbind, rows), boot = sh_b)
}

# Teammate on-floor overlap. poss: team_id plus p1..p5 (the five players of
# that team on the floor for the possession; use offence and defence rows).
# A pair is returned when both share a team, the smaller player has at least
# min_poss possessions, and joint / min(single) >= min_share.
onfloor_overlap <- function(team, P, min_share = 0.9, min_poss = 300L) {
  team <- as.character(team)
  P <- matrix(as.character(as.matrix(P)), nrow = NROW(P))
  long_team <- rep(team, times = ncol(P)); long_pl <- as.vector(P)
  ok <- !is.na(long_pl)
  key1 <- paste(long_team[ok], long_pl[ok], sep = "|")
  single <- table(key1)
  out <- list()
  for (tm in sort(unique(team))) {
    rows <- which(team == tm)
    Pt <- P[rows, , drop = FALSE]
    pl <- sort(unique(as.vector(Pt[!is.na(Pt)])))
    cnt <- as.numeric(single[paste(tm, pl, sep = "|")])
    big <- pl[cnt >= min_poss]
    if (length(big) < 2L) next
    M <- Matrix::sparseMatrix(i = rep(seq_len(nrow(Pt)), ncol(Pt))[!is.na(match(as.vector(Pt), big))],
                              j = stats::na.omit(match(as.vector(Pt), big)), x = 1,
                              dims = c(nrow(Pt), length(big)))
    J <- as.matrix(Matrix::crossprod(M))
    s <- diag(J)
    idx <- which(upper.tri(J), arr.ind = TRUE)
    share <- J[idx] / pmin(s[idx[, 1]], s[idx[, 2]])
    hit <- share >= min_share
    if (any(hit)) out[[tm]] <- data.frame(team_id = tm,
      player_a = big[idx[hit, 1]], player_b = big[idx[hit, 2]],
      poss_a = s[idx[hit, 1]], poss_b = s[idx[hit, 2]], poss_together = J[idx][hit],
      share_of_smaller = share[hit], stringsAsFactors = FALSE)
  }
  if (!length(out)) return(data.frame(team_id = character(0), player_a = character(0),
    player_b = character(0), poss_a = numeric(0), poss_b = numeric(0),
    poss_together = numeric(0), share_of_smaller = numeric(0)))
  res <- do.call(rbind, out); rownames(res) <- NULL
  res[order(-res$share_of_smaller), ]
}

# Connected groups of the overlap pairs (union-find). Returns a list of
# character vectors, largest first.
overlap_groups <- function(a, b) {
  a <- as.character(a); b <- as.character(b)
  ids <- sort(unique(c(a, b))); par <- setNames(ids, ids)
  find <- function(x) { while (par[[x]] != x) x <- par[[x]]; x }
  for (i in seq_along(a)) { ra <- find(a[i]); rb <- find(b[i]); if (ra != rb) par[[rb]] <- ra }
  roots <- vapply(ids, find, "")
  g <- unname(split(ids, roots))
  g[order(-lengths(g))]
}
