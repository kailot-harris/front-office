# ==============================================================================
# rotation_models.R
# Rotation analysis (NBA_analytics#297, R3 of epic #294): ridge models with
# player and pair terms, plus a game-level bootstrap, for the 11 rotation stats.
# ==============================================================================
#
# INPUT
# -----
# One team's stints file in the C0 contract shape (docs/rotations_contract.md,
# section 1: `rotations/<team>_stints_<season>.json`), parsed with
# jsonlite::fromJSON(). Either parse mode works (simplifyVector = FALSE or the
# default); a file path is also accepted. Nothing here reads cache/ or writes
# any file: R2 (#299) writes the stints file, R5 (#303) turns this output into
# cards (FDR correction via rotation_fdr_pass(), caps, near-qualifying list).
#
# WHAT IS FITTED, PER STAT
# ------------------------
# Every stat in the contract is `100 * numerator / denominator` over a set of
# stints (summed counts, never an average of per-stint rates). The numerators
# and denominators below are exactly the contract's formulas.
#
# Team stats (10 of the 11): one row per stint with a positive denominator.
#   y_s = 100 * num_s / den_s,  weight w_s = den_s
#   y_s = b0 + sum_{i in lineup_s} b_i + sum_{pairs p fully on in s} g_p + e_s
# Weighting by the stat's own denominator makes the weighted mean of y over any
# set of stints equal the contract's ratio of sums, so the fit is on the same
# scale the explorer shows. Ratings are weighted by possessions, rebound rates
# by their chances, ast_rate by FGM, and so on.
#
# Usage (the 11th) is a per-player share, so its rows are player-stints:
#   y_is = 100 * plays_is / team_plays_s,  plays = fga + 0.44 * fta + tov,
#   weight = team_plays_s
#   y_is = b0 + b_i + sum_{j on floor, j != i} t_j
#          + sum_{pairs p containing i, partner on floor} g_p + e_is
# b_i is the player's own usage level and t_j a teammate's general pull on
# everyone else's share (a high-usage teammate lowers it).
# For a pair the reported usage effect is the change in the two players'
# COMBINED share when they share the floor (2 * g_p, since g_p moves each of the
# two rows). Raw usage for a pair is the combined share when together minus the
# sum of each player's own share when on without the other. The contract defines
# usage only for one player; this pair reading is R3's and the explorer (W3)
# should use the same one so the card's raw figure reproduces.
#
# Player terms: every player in the file. Pair terms: every pair of teammates
# whose shared minutes are at or above that stat's floor (`floors`, default
# ROTATION_FLOOR_MINUTES_DEFAULT for every stat; R4 passes per-stat floors). The
# pair coefficient g_p is the "adjusted" figure: what the pair adds together
# beyond the sum of the two players' own effects and their teammates'.
#
# Only this team's five are in the design (the contract has no opponent
# lineups), so opponent quality is not adjusted for; over a season each pair
# faces a broad mix of opponents, and the raw-versus-adjusted gap is about
# teammates, which is what a rotation card is about.
#
# PENALTY
# -------
# Ridge via the normal equations, (X'WX + Lambda) b = X'Wy, the same solver as
# solve_ridge_rapm() in rapm_engine.R, with an unpenalised intercept (rapm
# centres y instead, which is equivalent when the intercept is free). Because
# every row has exactly five player indicators, player terms are collinear with
# the intercept; the ridge resolves that the same way it does in rapm.
#
# rapm's lambda (3000 possessions, from 5-fold CV on the league-wide possession
# table) does not transfer: here the weights are in each stat's own denominator
# and one team's season is ~1/15 of the league. So lambda is set per stat as the
# weight that stat accumulates in ROTATION_RIDGE_PRIOR_MINUTES minutes of play:
#   lambda = prior_minutes * sum(w) / sum(minutes)
# i.e. each term starts with a prior worth that many minutes at zero. With the
# default of 100 minutes, a pair at the 300-minute floor keeps about 3/4 of its
# raw signal (shrinkage n / (n + lambda)); a pair at 1,000 minutes about 9/10.
# The player terms (and usage's teammate terms) get a much weaker prior,
# ROTATION_RIDGE_PLAYER_PRIOR_MINUTES (1 minute), only enough to resolve their
# collinearity with the intercept. Before #318 they shared the pair prior, and
# that biased the pair terms under no effect: a shrunk player term leaves part
# of the player's own level in the residual, and pairs of players who share the
# floor a lot soak it up. Usage, where player levels differ most (each player's
# own share), was hit hardest: its z = adjusted / se had a standard deviation of about 1.24
# instead of 1 under no effect, and its adjustment often flipped the raw
# figure's sign. With weak player priors it is about 1.0 (#318 study).
#
# UNCERTAINTY
# -----------
# `n_boot` refits (ROTATION_BOOTSTRAP_N = 1000 by default), each resampling
# whole GAMES with replacement: a game drawn k times enters with its stints'
# weights multiplied by k. Resampling games rather than stints keeps the
# within-game dependence (same opponent, same night, the same stint-to-stint
# carry-over) inside each draw. The same game draws are used for all 11 stats.
# X'WX and X'Wy are built once per game, so a refit is a weighted sum of 82
# small matrices and one p x p solve.
#   interval: 2.5% and 97.5% percentiles of the refitted pair coefficient.
#   se: delete-one-game jackknife standard error of `adjusted`: refit with
#       each game left out in turn (G refits over the G games with rows for
#       the stat), se = sqrt((G - 1) / G * sum((theta_(g) - mean)^2)). It does
#       not depend on the bootstrap draws or the seed.
#   p_value: two-sided t approximation from that SE with G - 1 degrees of
#            freedom, t = adjusted / se,  p_value = 2 * pt(-|t|, G - 1).
#            NA when se is 0 or not finite.
#   p_value_bootstrap: the count-based bootstrap p kept for reference,
#            (1 + #{b* on the far side of 0}) / (B + 1), doubled and capped at
#            1, where the far side is the smaller tail.
# The bootstrap is seedable (`seed`) and `n_boot` is an argument so tests can
# run fewer refits.
#
# WHY A JACKKNIFE SE AND A t REFERENCE (#318)
# -------------------------------------------
# Until #318 the p came from the standard deviation of the bootstrap refits
# with a normal reference. Under no effect that p ran small: on the no-effect
# study (tools/study_rotation_pvalue_calibration.R) the share with p < 0.01
# was about 0.015-0.020 for most stats and 0.04 for usage, against 0.01. Two
# causes: the ridge bias above (usage), and a bootstrap SE about 5% too small
# for the other stats, as is usual for a cluster bootstrap with ~80 clusters
# and pair terms that only use the games the pair played. The jackknife SE is
# the standard conservative cluster SE (equivalent to the CR3 sandwich for a
# linear fit), and the t reference with G - 1 degrees of freedom accounts for
# estimating it from G games. Together they bring every stat's share with
# p < 0.01 to about 0.01 (see that script's output). Neither has a floor like
# the count-based p, which cannot go below 2 / (B + 1): R5 corrects across a
# team's pair x Impact tests, and a lone real effect needs a p far below that.
#
# MULTIPLE-TEST CORRECTION
# ------------------------
# The correction is p.adjust(p, ROTATION_FDR_METHOD) at ROTATION_FDR_Q across
# a team's qualified pair x Impact-stat tests only (the stats with a better
# direction, ROTATION_STAT_CATEGORY_<STAT> == "impact"; #317), and a test
# passes when the adjusted p is <= ROTATION_FDR_Q and the interval excludes
# zero. Style tests are not corrected and never become cards. The method is
# Benjamini-Hochberg ("BH"), an owner decision (#317) that replaced
# Benjamini-Yekutieli over all 11 stats (#297). With the pre-#318 p the share
# of no-effect seeds with any false card was about 0.20 for BH on Impact; with
# the calibrated p it is at or below the nominal 0.10 (the #318 study's
# output gives the share and its interval). The caller chooses the family: rotation_fdr_pass() below adjusts
# whatever vector it is given, and R5 (#303) passes it the Impact tests; card
# selection is R5's.
#
# OUTPUT
# ------
# fit_rotation_models() returns one row per pair (any two teammates who shared
# the floor) x stat, all 11 stats. Columns: team, season, player_a_id,
# player_a_name, player_b_id, player_b_name (a < b by id), stat, minutes,
# possessions (shared), floor, qualified (minutes >= floor), adjusted,
# interval_low, interval_high, se, p_value, p_value_bootstrap, raw, n_boot.
# Model columns are NA for pairs under the floor (R5's near-qualifying list) and
# raw is NA when either side of the split has no denominator.
# Units: points per 100 possessions for the ratings, percentage points for the
# rest, as in the contract.
# ==============================================================================

if (!exists("ROTATION_BOOTSTRAP_N") && file.exists("config.R")) source("config.R")

# Fallbacks so the file can be sourced on its own (values mirror config.R).
if (!exists("ROTATION_BOOTSTRAP_N"))           ROTATION_BOOTSTRAP_N <- 1000
if (!exists("ROTATION_FLOOR_MINUTES_DEFAULT")) ROTATION_FLOOR_MINUTES_DEFAULT <- 300
if (!exists("ROTATION_FDR_Q"))                 ROTATION_FDR_Q <- 0.10
if (!exists("ROTATION_FDR_METHOD"))            ROTATION_FDR_METHOD <- "BH"

# Prior strength of every pair term, in minutes of play. See PENALTY above.
ROTATION_RIDGE_PRIOR_MINUTES <- 100
# Prior strength of the player (and usage teammate) terms, in minutes of play:
# only enough to resolve their collinearity with the intercept (#318).
ROTATION_RIDGE_PLAYER_PRIOR_MINUTES <- 1

# Contract order (web/tests/contracts/schemas.ts ROTATION_STAT_KEYS).
ROTATION_STATS <- c("net_rating", "off_rating", "def_rating", "ast_rate", "ts_pct",
                    "shot_mix", "tov_rate", "oreb_rate", "dreb_rate", "usage",
                    "opp_efg_pct")

# ------------------------------------------------------------------------------
# Loader: parsed C0 stints file -> flat per-stint table plus lineup matrices.
# ------------------------------------------------------------------------------
.rot_num <- function(v) if (is.null(v)) NA_real_ else as.numeric(v)

load_rotation_stints <- function(x) {
  if (is.character(x) && length(x) == 1L) {
    x <- jsonlite::fromJSON(x, simplifyVector = FALSE)
  } else if (is.data.frame(x$stints)) {
    # Default fromJSON() parse: round-trip once to the list-of-lists shape.
    x <- jsonlite::fromJSON(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null",
                                             na = "null", digits = NA),
                            simplifyVector = FALSE)
  }
  st <- x$stints
  if (!length(st)) stop("load_rotation_stints: the stints file has no stints.")

  f  <- function(name) vapply(st, function(s) .rot_num(s[[name]]), numeric(1))
  os <- function(name) vapply(st, function(s) .rot_num(s$opponent_shooting[[name]]), numeric(1))

  lineup <- t(vapply(st, function(s) {
    l <- vapply(s$lineup, as.character, character(1))
    if (length(l) != 5L) stop(sprintf("stint %s: lineup has %d players, not 5.", s$stint_id, length(l)))
    l
  }, character(5)))

  pc_fields <- c("fga_rim", "fgm_rim", "fga_mid", "fgm_mid", "fga_three", "fgm_three",
                 "fta", "ftm", "ast", "tov", "oreb", "dreb")
  # counts[stint, slot, field], slot order = lineup order (contract invariant 3).
  counts <- array(0, dim = c(length(st), 5L, length(pc_fields)),
                  dimnames = list(NULL, NULL, pc_fields))
  for (k in seq_along(st)) {
    pcs <- st[[k]]$player_counts
    ids <- vapply(pcs, function(p) as.character(p$player_id), character(1))
    if (!identical(ids, lineup[k, ])) {
      stop(sprintf("stint %s: player_counts are not in lineup order.", st[[k]]$stint_id))
    }
    for (j in 1:5) counts[k, j, ] <- vapply(pc_fields, function(fn) .rot_num(pcs[[j]][[fn]]), numeric(1))
  }
  tot <- apply(counts, c(1, 3), sum)

  df <- data.frame(
    game_id         = vapply(st, function(s) as.character(s$game_id), character(1)),
    minutes         = f("minutes"),
    possessions     = f("possessions"),
    team_points     = f("team_points"),
    opponent_points = f("opponent_points"),
    oreb_chances    = f("oreb_chances"),
    dreb_chances    = f("dreb_chances"),
    opp_fga = os("fga"), opp_fgm = os("fgm"), opp_fg3a = os("fg3a"),
    opp_fg3m = os("fg3m"), opp_fta = os("fta"), opp_ftm = os("ftm"),
    stringsAsFactors = FALSE
  )
  for (fn in pc_fields) df[[fn]] <- tot[, fn]
  df$FGA <- df$fga_rim + df$fga_mid + df$fga_three
  df$FGM <- df$fgm_rim + df$fgm_mid + df$fgm_three

  plays <- counts[, , "fga_rim"] + counts[, , "fga_mid"] + counts[, , "fga_three"] +
    0.44 * counts[, , "fta"] + counts[, , "tov"]
  if (is.null(dim(plays))) plays <- matrix(plays, nrow = 1L)

  roster <- vapply(x$players %||% list(), function(p) as.character(p$player_id), character(1))
  names_ <- vapply(x$players %||% list(), function(p) as.character(p$player_name %||% NA_character_),
                   character(1))
  ids <- sort(unique(c(roster, as.vector(lineup))))
  pname <- setNames(rep(NA_character_, length(ids)), ids)
  pname[roster] <- names_

  list(team = as.character(x$team %||% NA_character_),
       season = as.character(x$season %||% NA_character_),
       stints = df, lineup = lineup, plays = plays,
       player_ids = ids, player_names = pname)
}

`%||%` <- function(a, b) if (is.null(a)) b else a

# ------------------------------------------------------------------------------
# Stat definitions: per-stint numerator and denominator, contract formulas.
# ------------------------------------------------------------------------------
rotation_stat_parts <- function(df, stat) {
  switch(stat,
    net_rating  = list(num = df$team_points - df$opponent_points, den = df$possessions),
    off_rating  = list(num = df$team_points,                      den = df$possessions),
    def_rating  = list(num = df$opponent_points,                  den = df$possessions),
    ast_rate    = list(num = df$ast,                              den = df$FGM),
    ts_pct      = list(num = df$team_points,                      den = 2 * (df$FGA + 0.44 * df$fta)),
    shot_mix    = list(num = df$fga_rim + df$fga_three,           den = df$FGA),
    tov_rate    = list(num = df$tov,                              den = df$FGA + 0.44 * df$fta + df$tov),
    oreb_rate   = list(num = df$oreb,                             den = df$oreb_chances),
    dreb_rate   = list(num = df$dreb,                             den = df$dreb_chances),
    opp_efg_pct = list(num = df$opp_fgm + 0.5 * df$opp_fg3m,      den = df$opp_fga),
    usage       = list(num = NULL,                                den = df$FGA + 0.44 * df$fta + df$tov),
    stop(sprintf("unknown rotation stat '%s'", stat))
  )
}

.ratio <- function(num, den) {
  d <- sum(den)
  if (!is.finite(d) || d <= 0) NA_real_ else 100 * sum(num) / d
}

# Raw on/off figure for one pair and stat (contract: both on minus not together;
# usage: see header).
rotation_raw <- function(d, stat, a, b) {
  on_a <- rowSums(d$lineup == a) > 0
  on_b <- rowSums(d$lineup == b) > 0
  both <- on_a & on_b
  parts <- rotation_stat_parts(d$stints, stat)
  if (stat != "usage") {
    return(.ratio(parts$num[both], parts$den[both]) - .ratio(parts$num[!both], parts$den[!both]))
  }
  pl <- function(id) rowSums(d$plays * (d$lineup == id))
  den <- parts$den
  together <- .ratio(pl(a)[both] + pl(b)[both], den[both])
  apart    <- .ratio(pl(a)[on_a & !on_b], den[on_a & !on_b]) +
              .ratio(pl(b)[on_b & !on_a], den[on_b & !on_a])
  together - apart
}

# ------------------------------------------------------------------------------
# Design builder. Returns X (dense; one team's season is ~1,800 x <100), y, w,
# row minutes, row game index, and which columns are pair terms.
# ------------------------------------------------------------------------------
build_rotation_design <- function(d, stat, pairs) {
  df <- d$stints
  ids <- d$player_ids
  parts <- rotation_stat_parts(df, stat)
  n_s <- nrow(df)

  if (stat != "usage") {
    keep <- is.finite(parts$den) & parts$den > 0
    P <- matrix(0, n_s, length(ids), dimnames = list(NULL, ids))
    for (j in 1:5) P[cbind(seq_len(n_s), match(d$lineup[, j], ids))] <- 1
    Q <- matrix(0, n_s, nrow(pairs))
    for (k in seq_len(nrow(pairs))) Q[, k] <- P[, pairs$a[k]] * P[, pairs$b[k]]
    X <- cbind(1, P, Q)[keep, , drop = FALSE]
    y <- 100 * parts$num[keep] / parts$den[keep]
    w <- parts$den[keep]
    mins <- df$minutes[keep]
    game <- df$game_id[keep]
    pair_scale <- 1
  } else {
    # Player-stint rows.
    s_idx <- rep(seq_len(n_s), times = 5)
    slot  <- rep(1:5, each = n_s)
    pid   <- d$lineup[cbind(s_idx, slot)]
    den   <- parts$den[s_idx]
    keep  <- is.finite(den) & den > 0
    n_r <- length(s_idx)
    P <- matrix(0, n_r, length(ids), dimnames = list(NULL, ids))
    P[cbind(seq_len(n_r), match(pid, ids))] <- 1
    # Teammate terms: the other four on the floor (a high-usage teammate lowers
    # everyone else's share).
    Tm <- matrix(0, n_s, length(ids))
    for (j in 1:5) Tm[cbind(seq_len(n_s), match(d$lineup[, j], ids))] <- 1
    Tm <- Tm[s_idx, , drop = FALSE] - P
    onfloor <- function(id) rowSums(d$lineup == id)[s_idx] > 0
    Q <- matrix(0, n_r, nrow(pairs))
    for (k in seq_len(nrow(pairs))) {
      a <- pairs$a[k]; b <- pairs$b[k]
      Q[, k] <- ((pid == a) & onfloor(b)) | ((pid == b) & onfloor(a))
    }
    X <- cbind(1, P, Tm, Q)[keep, , drop = FALSE]
    y <- (100 * d$plays[cbind(s_idx, slot)] / den)[keep]
    w <- den[keep]
    mins <- df$minutes[s_idx][keep]
    game <- df$game_id[s_idx][keep]
    pair_scale <- 2   # combined share of the two players
  }
  list(X = X, y = y, w = w, minutes = mins, game = game,
       pair_cols = ncol(X) - nrow(pairs) + seq_len(nrow(pairs)),
       pair_scale = pair_scale)
}

# ------------------------------------------------------------------------------
# Ridge fit with game-level bootstrap. Per-game X'WX and X'Wy are precomputed
# so each refit is a weighted sum plus one solve.
# ------------------------------------------------------------------------------
fit_rotation_ridge <- function(des, game_levels, boot_counts,
                               prior_minutes = ROTATION_RIDGE_PRIOR_MINUTES,
                               player_prior_minutes = ROTATION_RIDGE_PLAYER_PRIOR_MINUTES) {
  X <- des$X; p <- ncol(X)
  w_per_min <- sum(des$w) / sum(des$minutes)
  lambda <- prior_minutes * w_per_min
  pen_v <- c(0, rep(player_prior_minutes * w_per_min, p - 1L))
  pen_v[des$pair_cols] <- lambda
  pen <- diag(pen_v, p)

  g <- match(des$game, game_levels)
  G <- length(game_levels)
  A <- matrix(0, p * p, G)
  B <- matrix(0, p, G)
  for (gi in unique(g)) {
    r <- which(g == gi)
    Xg <- X[r, , drop = FALSE]
    wg <- des$w[r]
    A[, gi] <- as.vector(crossprod(Xg, wg * Xg))
    B[, gi] <- as.vector(crossprod(Xg, wg * des$y[r]))
  }
  solve_one <- function(cnt) {
    lhs <- matrix(A %*% cnt, p, p) + pen
    as.vector(solve(lhs, B %*% cnt))
  }
  pc <- des$pair_cols
  est <- solve_one(rep(1, G))[pc] * des$pair_scale
  boot <- if (is.null(boot_counts) || !ncol(boot_counts)) {
    matrix(numeric(0), length(pc), 0)
  } else {
    AC <- A %*% boot_counts
    BC <- B %*% boot_counts
    vapply(seq_len(ncol(boot_counts)), function(k) {
      solve(matrix(AC[, k], p, p) + pen, BC[, k])[pc]
    }, numeric(length(pc))) * des$pair_scale
  }
  if (is.null(dim(boot))) boot <- matrix(boot, nrow = length(pc))
  # Delete-one-game jackknife over the games that have rows for this stat.
  used <- sort(unique(g))
  n_g <- length(used)
  jk_se <- rep(NA_real_, length(pc))
  if (n_g >= 2L) {
    a_all <- as.vector(A %*% rep(1, G)); b_all <- as.vector(B %*% rep(1, G))
    jk <- vapply(used, function(gi) {
      solve(matrix(a_all - A[, gi], p, p) + pen, b_all - B[, gi])[pc]
    }, numeric(length(pc))) * des$pair_scale
    if (is.null(dim(jk))) jk <- matrix(jk, nrow = length(pc))
    jk_se <- sqrt((n_g - 1) / n_g * rowSums((jk - rowMeans(jk))^2))
  }
  list(estimate = est, boot = boot, lambda = lambda, jk_se = jk_se, df = n_g - 1L)
}

# Percentile interval and count-based bootstrap p from the refits, and the
# jackknife SE with its t-based p, for one pair term. See UNCERTAINTY above.
.boot_summary <- function(est, b, se, df) {
  p_t <- if (is.finite(se) && se > 0 && df >= 1L) 2 * stats::pt(-abs(est / se), df) else NA_real_
  B <- length(b)
  if (!B) return(c(low = NA, high = NA, se = se, p = p_t, p_boot = NA))
  lo <- sum(b <= 0); hi <- sum(b >= 0)
  q <- stats::quantile(b, c(0.025, 0.975), names = FALSE, type = 7)
  c(low = q[1], high = q[2], se = se, p = p_t,
    p_boot = min(1, 2 * (1 + min(lo, hi)) / (B + 1)))
}

# ------------------------------------------------------------------------------
# Entry point.
#   x             parsed C0 stints file (or a path to one)
#   floors        NULL (ROTATION_FLOOR_MINUTES_DEFAULT for every stat), one
#                 number for every stat, or a named vector overriding some stats
#   n_boot        bootstrap refits (ROTATION_BOOTSTRAP_N)
#   seed          optional integer; set before the game draws
#   prior_minutes ridge prior strength of the pair terms in minutes (PENALTY)
#   player_prior_minutes  the same for player and teammate terms
#   stats         subset of ROTATION_STATS to fit (default all 11)
# ------------------------------------------------------------------------------
fit_rotation_models <- function(x, floors = NULL, n_boot = ROTATION_BOOTSTRAP_N,
                                seed = NULL, prior_minutes = ROTATION_RIDGE_PRIOR_MINUTES,
                                stats = ROTATION_STATS,
                                player_prior_minutes = ROTATION_RIDGE_PLAYER_PRIOR_MINUTES) {
  d <- if (is.list(x) && !is.null(x$lineup) && !is.null(x$stints) && is.data.frame(x$stints) &&
           !is.null(x$player_ids)) x else load_rotation_stints(x)

  fl <- setNames(rep(ROTATION_FLOOR_MINUTES_DEFAULT, length(ROTATION_STATS)), ROTATION_STATS)
  if (!is.null(floors)) {
    if (is.null(names(floors))) {
      if (length(floors) != 1L) stop("floors: give one number or a named vector by stat.")
      fl[] <- floors
    } else {
      bad <- setdiff(names(floors), ROTATION_STATS)
      if (length(bad)) stop(sprintf("floors: unknown stat(s) %s", paste(bad, collapse = ", ")))
      fl[names(floors)] <- floors
    }
  }
  stopifnot(all(stats %in% ROTATION_STATS), n_boot >= 0)

  # All pairs that shared the floor, with shared minutes and possessions.
  df <- d$stints
  ids <- d$player_ids
  pr <- list()
  for (k in seq_len(nrow(df))) {
    l <- sort(d$lineup[k, ])
    cmb <- utils::combn(l, 2)
    pr[[k]] <- data.frame(a = cmb[1, ], b = cmb[2, ], minutes = df$minutes[k],
                          possessions = df$possessions[k], stringsAsFactors = FALSE)
  }
  pr <- do.call(rbind, pr)
  pairs <- stats::aggregate(cbind(minutes, possessions) ~ a + b, data = pr, FUN = sum)
  pairs <- pairs[order(-pairs$minutes, pairs$a, pairs$b), , drop = FALSE]
  rownames(pairs) <- NULL

  game_levels <- sort(unique(df$game_id))
  if (!is.null(seed)) set.seed(seed)
  boot_counts <- if (n_boot > 0) {
    stats::rmultinom(n_boot, length(game_levels), rep(1 / length(game_levels), length(game_levels)))
  } else NULL

  out <- list()
  for (st in stats) {
    q_idx <- which(pairs$minutes >= fl[[st]])
    res <- data.frame(
      team = d$team, season = d$season,
      player_a_id = pairs$a, player_a_name = unname(d$player_names[pairs$a]),
      player_b_id = pairs$b, player_b_name = unname(d$player_names[pairs$b]),
      stat = st, minutes = pairs$minutes, possessions = pairs$possessions,
      floor = fl[[st]], qualified = pairs$minutes >= fl[[st]],
      adjusted = NA_real_, interval_low = NA_real_, interval_high = NA_real_,
      se = NA_real_, p_value = NA_real_, p_value_bootstrap = NA_real_,
      raw = vapply(seq_len(nrow(pairs)), function(k) rotation_raw(d, st, pairs$a[k], pairs$b[k]),
                   numeric(1)),
      n_boot = as.integer(n_boot),
      stringsAsFactors = FALSE
    )
    if (length(q_idx)) {
      des <- build_rotation_design(d, st, pairs[q_idx, c("a", "b"), drop = FALSE])
      if (nrow(des$X) > 0) {
        fit <- fit_rotation_ridge(des, game_levels, boot_counts, prior_minutes,
                                  player_prior_minutes)
        res$adjusted[q_idx] <- fit$estimate
        sm <- vapply(seq_along(q_idx), function(k)
          .boot_summary(fit$estimate[k], fit$boot[k, ], fit$jk_se[k], fit$df), numeric(5))
        res$interval_low[q_idx]      <- sm["low", ]
        res$interval_high[q_idx]     <- sm["high", ]
        res$se[q_idx]                <- sm["se", ]
        res$p_value[q_idx]           <- sm["p", ]
        res$p_value_bootstrap[q_idx] <- sm["p_boot", ]
      }
    }
    out[[st]] <- res
  }
  ans <- do.call(rbind, out)
  rownames(ans) <- NULL
  ans
}

# ------------------------------------------------------------------------------
# FDR rule shared with R5 (#303). Pass the vectors for ALL of one team's
# qualified pair x stat tests at once: the adjustment counts every non-NA
# p_value. Returns the adjusted p (rotation_fdr_adjust) or a logical pass flag
# (rotation_fdr_pass: adjusted p <= q and an interval excluding zero; FALSE
# where p_value or the interval is NA).
# ------------------------------------------------------------------------------
rotation_fdr_adjust <- function(p_value, method = ROTATION_FDR_METHOD) {
  stats::p.adjust(p_value, method = method)
}

rotation_fdr_pass <- function(p_value, interval_low, interval_high,
                              q = ROTATION_FDR_Q, method = ROTATION_FDR_METHOD) {
  adj <- rotation_fdr_adjust(p_value, method = method)
  pass <- adj <= q & (interval_low > 0 | interval_high < 0)
  pass[is.na(pass)] <- FALSE
  pass
}
