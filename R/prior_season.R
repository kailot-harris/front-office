# ==============================================================================
# R/prior_season.R - helpers for the "carry last season's rating" forecast study
# (NBA_analytics#563). Research only; not sourced by any pipeline stage.
# Tested in tests/test_prior_season.R. Builds on R/q13_forecast.R (#559).
#
#   ps_franchise()     ESPN team abbreviation -> franchise key (relocations, renames).
#   ps_season_finals() one row per team-season: regular-season net rating over all games.
#   ps_after_n()       per unit, net rating over the first n games and over games n+1..end.
#   ps_blend()         rating shrunk toward a prior instead of toward zero (optionally fading).
#   ps_elo()           a plain running Elo, carried across seasons with a pull to the mean.
#   ps_crossover()     first n at which one correlation curve reaches another.
#   ps_block_means()   block bootstrap of column means (blocks = dates, teams, ...).
# ==============================================================================

# ESPN abbreviations that changed for the same franchise. Anything not listed maps to itself.
PS_FRANCHISE <- c(NJ = "BKN", NJN = "BKN", SEA = "OKC", NOH = "NO", NOK = "NO", NOP = "NO",
                  GS = "GS", GSW = "GS", SA = "SA", SAS = "SA", NY = "NY", NYK = "NY",
                  UTAH = "UTAH", UTA = "UTAH", WSH = "WSH", WAS = "WSH", PHO = "PHX", CHO = "CHA")
ps_franchise <- function(abbrev) {
  a <- as.character(abbrev)
  out <- unname(PS_FRANCHISE[a])
  ifelse(is.na(out), a, out)
}

# Regular-season net rating per team-season from the four sums (all its regular games).
ps_season_finals <- function(season, team, season_type, pf, nf, pa, na) {
  r <- season_type == 2L
  key <- paste(season[r], team[r])
  S <- rowsum(cbind(pf[r], nf[r], pa[r], na[r], 1), key)
  k <- rownames(S)
  data.frame(season = as.integer(sub(" .*", "", k)), team = sub("^[0-9]+ ", "", k),
             games = S[, 5], rating = qf_rating(S[, 1], S[, 2], S[, 3], S[, 4], empty = NA_real_),
             row.names = NULL, stringsAsFactors = FALSE)
}

# Per unit (in date order `ord`): rating over the first n games and over games after n,
# n = 1..max_n. NA where the unit has fewer than n + 1 games. Returns list(first, rest).
ps_after_n <- function(unit, ord, pf, nf, pa, na, max_n) {
  o <- order(unit, ord)
  u <- unit[o]; X <- cbind(pf, nf, pa, na)[o, , drop = FALSE]
  uu <- unique(u)
  first <- rest <- matrix(NA_real_, length(uu), max_n, dimnames = list(uu, NULL))
  for (i in seq_along(uu)) {
    s <- which(u == uu[i])
    C <- apply(X[s, , drop = FALSE], 2, cumsum)
    if (is.null(dim(C))) C <- matrix(C, nrow = 1)
    tot <- C[nrow(C), ]
    m <- min(max_n, nrow(C) - 1L)
    if (m < 1) next
    first[i, 1:m] <- qf_rating(C[1:m, 1], C[1:m, 2], C[1:m, 3], C[1:m, 4], empty = NA_real_)
    R <- sweep(-C[1:m, , drop = FALSE], 2, tot, "+")
    rest[i, 1:m] <- qf_rating(R[, 1], R[, 2], R[, 3], R[, 4], empty = NA_real_)
  }
  list(first = first, rest = rest)
}

# Rating after n games, shrunk toward rho * prior with a prior worth m games:
#   (n * r + m * f(n) * rho * prior) / (n + m),   f(n) = exp(-n / tau)  (tau = Inf: no fading)
# A missing prior counts as 0 (the league average), which gives n / (n + m) * r.
ps_blend <- function(r, n, prior, m, rho, tau = Inf) {
  stopifnot(m >= 0, length(r) == length(n))
  prior[is.na(prior)] <- 0
  f <- if (is.infinite(tau)) 1 else exp(-n / tau)
  (n * r + m * f * rho * prior) / (n + m)
}

# Plain Elo. `g` ordered by time with columns season, home, away, home_win (0/1).
# Pre-game home probability 1 / (1 + 10^(-(R_home + H - R_away) / 400)); after the game both
# ratings move by K * (result - probability). At the first game of each season every rating
# is pulled to 1500 by `carry_pull` (R = 1500 + (1 - carry_pull) * (R - 1500)) when the
# previous season is in `g`; otherwise every team starts at 1500. Returns the probabilities.
ps_elo <- function(g, K, H, carry_pull) {
  n <- nrow(g)
  if (n == 0) return(numeric(0))
  stopifnot(all(g$home_win %in% c(0, 1)), !is.unsorted(g$season))
  teams <- unique(c(g$home, g$away))
  R <- setNames(rep(1500, length(teams)), teams)
  hi <- match(g$home, teams); ai <- match(g$away, teams)
  p <- numeric(n); y <- g$home_win; s <- g$season
  seasons <- unique(s)
  start <- match(seasons, s)
  for (j in seq_along(seasons)) {
    if (j > 1 && seasons[j - 1] == seasons[j] - 1L) R <- 1500 + (1 - carry_pull) * (R - 1500)
    else R[] <- 1500
    end <- if (j < length(seasons)) start[j + 1] - 1L else n
    for (i in start[j]:end) {
      pr <- 1 / (1 + 10^(-(R[hi[i]] + H - R[ai[i]]) / 400))
      p[i] <- pr
      d <- K * (y[i] - pr)
      R[hi[i]] <- R[hi[i]] + d; R[ai[i]] <- R[ai[i]] - d
    }
  }
  p
}

# First n (from the grid) at which curve `a` is at least curve `b`; NA if never.
ps_crossover <- function(n, a, b) {
  w <- which(is.finite(a) & is.finite(b) & a >= b)
  if (!length(w)) NA_integer_ else as.integer(n[min(w)])
}

# Block bootstrap of column means: resample blocks with replacement, keep every row of a
# chosen block. Returns n_boot x ncol(S). The caller sets the seed.
ps_block_means <- function(S, block, n_boot) {
  S <- as.matrix(S)
  stopifnot(length(block) == nrow(S))
  sums <- rowsum(S, block); cnt <- as.vector(rowsum(rep(1, nrow(S)), block))
  nb <- length(cnt)
  W <- rmultinom(n_boot, nb, rep(1 / nb, nb))
  num <- crossprod(W, sums); den <- as.vector(crossprod(W, cnt))
  out <- num / den
  colnames(out) <- colnames(S)
  out
}

# Two-way block bootstrap of column means (NBA_analytics#563 amendment 2026-12-19). Each row
# (game) belongs to two blocks (home and away team-season). Blocks are drawn with replacement;
# a row's weight is the draw count of its first block plus that of its second, so both teams
# of a game are handled alike. Returns n_boot x ncol(S). The caller sets the seed.
ps_twoway_block_means <- function(S, block1, block2, n_boot) {
  S <- as.matrix(S)
  stopifnot(length(block1) == nrow(S), length(block2) == nrow(S))
  lev <- sort(unique(c(block1, block2)))
  i1 <- match(block1, lev); i2 <- match(block2, lev)
  nb <- length(lev)
  out <- matrix(NA_real_, n_boot, ncol(S), dimnames = list(NULL, colnames(S)))
  for (b in seq_len(n_boot)) {
    cnt <- tabulate(sample.int(nb, nb, TRUE), nb)
    w <- cnt[i1] + cnt[i2]
    out[b, ] <- colSums(S * w) / sum(w)
  }
  out
}
