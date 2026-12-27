# ==============================================================================
# R/change_board.R - Change board: shuffle test and per-view false-alarm limit
# A player is listed when their level in a stat (a ratio of sums, num / den: per
# minute for counts, per attempt for the rates) over the last n games differs from
# their own earlier games this season by more than shuffling the games explains.
# Needs R/hot_players.R first (HP_MIN_MPG, HP_ACTIVE_DAYS, HP_USUAL_GAMES).
# Base R + stats only.
# ==============================================================================

CB_SHUFFLE_CHUNK <- 5000L   # shuffles per matrix; keeps the 0/1 matrix small
CB_WINDOWS <- c(5L, 9L, 18L) # design: last 5, 9 or 18 games against the earlier games
CB_BH_Q    <- 0.10          # design: Benjamini-Hochberg at 10% per view
# Stat definitions, in board order. Counting stats are per 36 minutes; the three
# rates are percentage points. Each stat is num / den (den = minutes for per36).
# Columns come from hp_clean_box() plus cb_box_fields() (R/change_board_fields.R).
# min_den: the smallest denominator sum a player needs in the recent stretch and,
# separately, in the earlier stretch to be tested for the stat (NA: no minimum).
# Owner decision of 2026-12-24 (study kailot-harris/NBA_analytics#620): free-throw %
# needs 20 attempts per stretch (FTA is its denominator); true shooting % needs
# ts_den >= 40, which is 20 attempts (ts_den = 2 * (FGA + 0.44 * FTA); it is hidden
# in every window and never published, kept at 40 for consistency).
.cb_def <- function(label, unit, better, num, den, scale, min_den = NA_real_)
  list(label = label, unit = unit, better = better, num = num, den = den, scale = scale, min_den = min_den)
CB_STAT_DEFS <- list(
  pts    = .cb_def("Points",             "per36", "up",   "pts",     "min",     36),
  reb    = .cb_def("Rebounds",           "per36", "up",   "reb",     "min",     36),
  oreb   = .cb_def("Offensive rebounds", "per36", "up",   "oreb",    "min",     36),
  dreb   = .cb_def("Defensive rebounds", "per36", "up",   "dreb",    "min",     36),
  ast    = .cb_def("Assists",            "per36", "up",   "ast",     "min",     36),
  fg3m   = .cb_def("Threes made",        "per36", "up",   "fg3m",    "min",     36),
  blk    = .cb_def("Blocks",             "per36", "up",   "blk",     "min",     36),
  tov    = .cb_def("Turnovers",          "per36", "down", "tov",     "min",     36),
  ft_pct = .cb_def("Free-throw %",       "pct",   "up",   "ftm",     "fta",    100, min_den = 20),
  ts_pct = .cb_def("True shooting %",    "pct",   "up",   "pts",     "ts_den", 100, min_den = 40),
  usg    = .cb_def("Usage rate",         "pct",   "up",   "usg_num", "usg_den", 100))
CB_STATS <- names(CB_STAT_DEFS)
# Views (stat:window) the board tests and publishes: an allow-list, so a new stat, a new
# window or a mistyped entry is hidden by default. Owner decision of 2026-12-24, from the
# study kailot-harris/NBA_analytics#620 (full record, which tests/test_change_board_stats.R
# checks this list against: docs/research/change_board_stats_owner_decision.json). The rule:
# a view is shown if its real listings are at least 4 times the listings the fixed-denominator
# chance baseline gives AND at least 10, over 53 past-season nights. The rule and the floor
# were chosen after seeing the results; they can only hide views, never add a listing.
# Borderline views under that rule (exactly 4x, one listing from flipping): oreb:9, dreb:5, ft_pct:18.
# Owner follow-up of 2026-12-26, after the pull request review (same record, "final"): ft_pct:18
# is hidden, and oreb:9, dreb:5 and dreb:9 are shown greyed as early reads (CB_EARLY_READ_VIEWS).
# Every stat:window pair, stat-major (board order).
CB_ALL_VIEWS <- as.vector(t(outer(CB_STATS, CB_WINDOWS, paste, sep = ":")))
# An entry that is not a stat:window pair of CB_STATS x CB_WINDOWS stops the load (a typo
# would otherwise hide a view silently).
cb_allowed_views <- function(shown, all = CB_ALL_VIEWS) {
  bad <- setdiff(shown, all)
  if (length(bad)) stop("CB_SHOWN_VIEWS names views that do not exist: ", paste(bad, collapse = ", "), call. = FALSE)
  all[all %in% shown]
}
CB_SHOWN_VIEWS <- cb_allowed_views(c("pts:9", "pts:18", "reb:9", "reb:18", "oreb:9", "dreb:5", "dreb:9", "dreb:18",
                                     "ast:5", "ast:9", "ast:18", "usg:5", "usg:9", "usg:18"))
CB_HIDDEN_VIEWS <- setdiff(CB_ALL_VIEWS, CB_SHOWN_VIEWS)
# Shown views the page greys as early reads, with their past-season listings: real games against
# the fixed-denominator chance baseline over the 53 nights (owner decision record, shown_views).
CB_EARLY_READ_VIEWS <- list(
  "oreb:9" = c(real = 20L, chance = 5L),
  "dreb:5" = c(real = 28L, chance = 7L),
  "dreb:9" = c(real = 17L, chance = 4L))
if (!all(names(CB_EARLY_READ_VIEWS) %in% CB_SHOWN_VIEWS)) stop("CB_EARLY_READ_VIEWS names a view that is not shown", call. = FALSE)
cb_view_early_read <- function(stat, n) paste(stat, n, sep = ":") %in% names(CB_EARLY_READ_VIEWS)
cb_view_shown <- function(stat, n) paste(stat, n, sep = ":") %in% CB_SHOWN_VIEWS
# Windows with at least one shown stat, and the shown stats of one window, in board order.
cb_shown_windows <- function() CB_WINDOWS[vapply(CB_WINDOWS, function(n) any(cb_view_shown(CB_STATS, n)), logical(1))]
cb_shown_stats <- function(n) CB_STATS[cb_view_shown(CB_STATS, n)]
# Design Amendment 2 (study #613): the start is shown to the day.
CB_DATE_DISPLAY <- "date"

# Rates as a ratio of sums: sum(num) / sum(den) over each stretch (per minute when
# den is minutes). recent: logical, TRUE for the recent games.
cb_rates <- function(num, den, recent) {
  e <- sum(num[!recent]) / sum(den[!recent]); r <- sum(num[recent]) / sum(den[recent])
  list(earlier = e, recent = r, change = r - e)
}

# Two-sided shuffle p = (1 + #{|shuffled| >= |observed|}) / (1 + B). Each shuffle
# picks n_recent games as "recent"; a game's numerator and denominator stay together.
# A shuffled draw whose recent or earlier denominator sums to 0 has no rate and
# counts as a hit (as extreme as the observed change), so p never falls for it.
# b shuffles first; when p < more_below, a fresh run of b_more decides p.
# attr "b" = shuffles run in total. The caller's RNG state is restored.
cb_shuffle_p <- function(num, den, n_recent, seed, b = 2000L, b_more = 200000L, more_below = 0.01) {
  g <- length(num); n_recent <- as.integer(n_recent)
  if (length(den) != g || n_recent < 1L || n_recent >= g) stop("cb_shuffle_p(): need 1 <= n_recent < games")
  if (anyNA(num) || anyNA(den) || any(den < 0)) stop("cb_shuffle_p(): num and den must be known, den >= 0")
  X <- sum(num); M <- sum(den)
  pos <- as.numeric(den > 0); P0 <- sum(pos)   # games with a rate
  idx <- seq_len(g)
  rr <- cb_rates(num, den, idx > g - n_recent)
  obs <- abs(rr$change)
  if (!is.finite(obs)) stop("cb_shuffle_p(): the observed recent or earlier denominator sums to 0")
  # Exact ties must count as ties. The band scales with the levels too: a true change of 0
  # leaves obs as rounding noise (~1e-17), against which a band of 1e-9 * obs is useless.
  tol <- 1e-9 * max(obs, abs(rr$earlier), abs(rr$recent), 1e-12)
  count_run <- function(B) {
    hits <- 0; done <- 0L
    while (done < B) {
      k <- min(CB_SHUFFLE_CHUNK, B - done)
      # k random n_recent-subsets: sort each row of uniforms (one sort on row + u)
      u <- matrix(stats::runif(k * g), k, g)
      o <- order(as.vector(row(u)) + as.vector(u))
      rk <- integer(k * g); rk[o] <- rep(idx, k)
      S <- matrix(as.numeric(rk <= n_recent), k, g)
      sx <- as.vector(S %*% num); sm <- as.vector(S %*% den)
      ch <- sx / sm - (X - sx) / (M - sm)
      none <- !is.finite(ch)
      # A side made only of den == 0 games: decided by counting those games, since
      # M - sm can come out as rounding noise instead of exactly 0.
      if (P0 < g) { sp <- as.vector(S %*% pos); none <- none | sp == 0 | sp == P0 }
      hits <- hits + sum(none | abs(ch) >= obs - tol)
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

cb_check_stat <- function(stat, d) {
  if (length(stat) != 1L || !stat %in% names(CB_STAT_DEFS)) stop("unknown stat: ", paste(stat, collapse = ", "))
  cols <- c(CB_STAT_DEFS[[stat]]$num, CB_STAT_DEFS[[stat]]$den)
  miss <- setdiff(cols, names(d))
  if (length(miss)) stop("box rows lack columns for ", stat, ": ", paste(miss, collapse = ", "), " (run cb_box_fields())")
  invisible(cols)
}

# One season's rows to `through` that carry a value for `stat`, ordered by player,
# date and game. A game whose numerator or denominator is NA (usage in a team-game
# with under CB_TEAM_MIN_FLOOR minutes, R/change_board_fields.R) is dropped for that
# stat only, before the recent/earlier split: the window is then the player's last n
# games with a usable value, and his other stats keep that game.
cb_usable <- function(d, stat, through) {
  cols <- cb_check_stat(stat, d)
  past <- d[d$date <= as.Date(through) & !is.na(d[[cols[1L]]]) & !is.na(d[[cols[2L]]]), , drop = FALSE]
  past[order(past$id, past$date, past$game_id), , drop = FALSE]
}

# Ids who count for window n and `stat`, on the games with a usable value (cb_usable):
# >= n + 10 games to `through`, 15+ minutes a game over the recent n and over the
# earlier games, a game in the 14 days to `through`, the stat's denominator summing
# to more than 0 in both stretches, and to at least min_den in both when min_den is
# not NA (NA: no further minimum). d: one season from hp_clean_box() (+ cb_box_fields()).
cb_eligible <- function(d, n, through, stat = "pts", min_den = CB_STAT_DEFS[[stat]]$min_den) {
  if (length(unique(d$season)) > 1L) stop("cb_eligible() takes one season at a time")
  if (!(is.numeric(min_den) && length(min_den) == 1L))
    stop("cb_eligible(): min_den must be one number (NA_real_ for no minimum), got ", paste(deparse(min_den), collapse = " "))
  through <- as.Date(through)
  past <- cb_usable(d, stat, through)
  den <- CB_STAT_DEFS[[stat]]$den
  keep <- vapply(split(past, past$id), function(g) {
    k <- nrow(g)
    if (k < n + HP_USUAL_GAMES) return(FALSE)
    rec <- (k - n + 1L):k; ear <- seq_len(k - n)
    dr <- sum(g[[den]][rec]); de <- sum(g[[den]][ear])
    mean(g$min[rec]) >= HP_MIN_MPG && mean(g$min[ear]) >= HP_MIN_MPG &&
      as.integer(through - g$date[k]) <= HP_ACTIVE_DAYS &&
      dr > 0 && de > 0 && (is.na(min_den) || (dr >= min_den && de >= min_den))
  }, logical(1))
  names(keep)[keep]
}

# Seed offset from the player, stat and window (not their rank), so their p is stable.
cb_player_seed <- function(id, stat, n) {
  u <- utf8ToInt(paste(id, stat, n))
  as.integer(sum(as.numeric(u) * seq_along(u)) %% 1000003)
}

# One stat x one window: a row per eligible player, tested by shuffling, with
# `listed` = Benjamini-Hochberg at 10% over this call's tests. change/earlier/recent
# are in the stat's unit (scale: per 36 minutes, or percentage points); change > 0
# means the number went up (for turnovers, worse). min_earlier/min_recent are minutes
# a game over the usable games of each stretch.
cb_test_view <- function(d, stat, n, through, seed, min_den = CB_STAT_DEFS[[stat]]$min_den) {
  cb_check_stat(stat, d)
  def <- CB_STAT_DEFS[[stat]]
  through <- as.Date(through)
  ids <- cb_eligible(d, n, through, stat, min_den)
  past <- cb_usable(d, stat, through)
  past <- past[past$id %in% ids, , drop = FALSE]
  rows <- lapply(seq_along(ids), function(i) {
    g <- past[past$id == ids[i], , drop = FALSE]; k <- nrow(g)
    recent <- seq_len(k) > k - n
    num <- g[[def$num]]; den <- g[[def$den]]
    r <- cb_rates(num, den, recent)
    data.frame(id = ids[i], change = def$scale * r$change, earlier = def$scale * r$earlier, recent = def$scale * r$recent,
               min_earlier = mean(g$min[!recent]), min_recent = mean(g$min[recent]),
               p = as.numeric(cb_shuffle_p(num, den, n, seed = seed + cb_player_seed(ids[i], stat, n))), stringsAsFactors = FALSE)
  })
  out <- if (length(rows)) do.call(rbind, rows) else
    data.frame(id = character(), change = numeric(), earlier = numeric(), recent = numeric(),
               min_earlier = numeric(), min_recent = numeric(), p = numeric(), stringsAsFactors = FALSE)
  out$listed <- if (nrow(out)) stats::p.adjust(out$p, "BH") <= CB_BH_Q else logical()
  rownames(out) <- NULL
  out
}

# Best "last k games are after" split for one series. Each side's level is its
# ratio of sums (num / den); the score is the den-weighted residual sum of squares
# of per-game rates around the side's level (den > 0 in every game). Among candidates whose
# (after - before) has the sign of `sign`, returns the k with the smallest score,
# or NA_integer_ if none agrees.
cb_best_k <- function(num, den, sign, max_back, min_back, min_earlier) {
  g <- length(num)
  ks <- seq.int(min_back, min(max_back, g - min_earlier))
  if (length(ks) == 0L || ks[1L] > ks[length(ks)]) return(NA_integer_)
  cm <- cumsum(den); cs <- cumsum(num); cq <- cumsum(num^2 / den)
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
# already cut at `through`. Games with den == 0 (no free throws, say) carry no rate
# and are dropped before dating; games_since and the range count the games kept (the published games_since is recounted over games played, in cb_view_rows).
# Returns the estimated start date (first game of the
# "after" side), a 10th-90th percentile range from b resamples (each side's games
# resampled within that side; the full candidate span if under half the resamples agree), and games_since = k. NA dates if no candidate agrees
# with `sign`. The caller's RNG state is restored.
cb_start <- function(num, den, dates, sign, seed, max_back = 40L, min_back = 3L, min_earlier = 10L, b = 1000L) {
  # `sign` the argument shadows base::sign(); R skips non-functions when a call is looked up, so sign(x) still works.
  if (length(den) != length(num) || length(dates) != length(num)) stop("cb_start(): num, den and dates must be the same length")
  stopifnot(!anyNA(num), !anyNA(den), all(den >= 0))
  kept <- den > 0
  num <- num[kept]; den <- den[kept]; dates <- dates[kept]
  g <- length(num)
  none <- list(start_date = as.Date(NA), low_date = as.Date(NA), high_date = as.Date(NA), games_since = NA_integer_, n_used = 0L)
  k <- cb_best_k(num, den, sign, max_back, min_back, min_earlier)
  if (is.na(k)) return(none)
  had <- exists(".Random.seed", envir = globalenv(), inherits = FALSE)
  if (had) old <- get(".Random.seed", envir = globalenv())
  on.exit(if (had) assign(".Random.seed", old, envir = globalenv()) else if (exists(".Random.seed", envir = globalenv(), inherits = FALSE)) rm(".Random.seed", envir = globalenv()), add = TRUE)
  set.seed(seed)
  before <- seq_len(g - k); after <- (g - k + 1L):g
  starts <- rep(NA_integer_, b)
  for (i in seq_len(b)) {
    j <- c(before[sample.int(length(before), replace = TRUE)], after[sample.int(length(after), replace = TRUE)])
    kk <- cb_best_k(num[j], den[j], sign, max_back, min_back, min_earlier)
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
