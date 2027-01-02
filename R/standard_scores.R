# ==============================================================================
# R/standard_scores.R - percentile and z-score convention ZS-1
# (kailot-harris/front-office#384, first slice; spec front-office#344
# docs/zscore-convention.md sections 3.1-3.6 and 8). Ported from
# NBA_analytics#455 (same functions and rounding); WNBA peer groups are the
# same G/F/C as NBA.
#
# Pure functions, no I/O except derive_reliability_minimums(), which only reads
# already-parsed study lists. Nothing here writes a published file. Tested by
# tests/test_standard_scores.R.
#
#   percentile_midrank()     mid-rank percentile within a peer group:
#                            100 * (below + 0.5 * equal) / n, n counts the
#                            player; never 0 or 100; follows the raw value.
#   z_transform()            t(x) for z_type plain, log, sqrt, logit (empirical
#                            logit with the player's attempts), normal_score.
#   sample_skewness()        adjusted Fisher-Pearson sample skewness (G1).
#   resolve_z_type()         the z_type actually used: plain -> named transform
#                            when |skewness| > 1; sqrt -> normal_score when a
#                            peer value is negative.
#   group_scores()           percentile and z for one peer group (NA for every
#                            member when the group has fewer than 10).
#   standard_scores()        league and position (G/F/C) percentile and z for
#                            one stat, with the qualification rule (sample at
#                            or above the ranked minimum).
#   season_total_rows()      traded players: one row per player on season
#                            totals across teams (owner decision 8).
#   standard_outlier()       per-stat outlier: abs(round(z, 2)) >= 2.00, with
#                            direction up/down; position z for players, league
#                            z for teams.
#   reliability_status()     ranked / early_read / hidden for a sample, from
#                            the derived minimums.
#   apply_reliability()      NA percentile and z unless the status is ranked.
#   derive_reliability_minimums()
#                            per stat, the smallest study grid sample where the
#                            split-half r reaches 0.7 (ranked) and 0.5 (early
#                            read), in the stat's own unit; NA if never reached.
#   ss_apply_owner_decisions()
#                            the owner's stricter choices, read from a file,
#                            on top of the derived minimums.
#   standard_score_stat_meta() / build_standard_scores_block()
#                            the `standard_scores` metadata block (spec 3.6).
#                            basis "projection": ranked with no split-half
#                            gate (owner decision 2026-12-09).
#
# Rounding: base round(), as the existing is_outlier test uses, so a reader can
# recheck every published value from the file. Percentiles and z are computed
# from unrounded values and rounded only on output (1 dp and 2 dp).
# ==============================================================================

SS_CONVENTION_VERSION <- 1L
SS_OUTLIER_ABS_Z      <- 2.0
SS_MIN_GROUP          <- 10L
SS_SKEW_LIMIT         <- 1
SS_BAR_RANKED         <- 0.7
SS_BAR_EARLY_READ     <- 0.5
SS_Z_TYPES            <- c("plain", "log", "sqrt", "logit", "normal_score")
SS_WNBA_POSITIONS     <- c("G", "F", "C")

# ---- 3.1 Percentile ---------------------------------------------------------

# Mid-rank percentile of each x against `peers` (default: x itself). NA values
# in x give NA; NA peers are dropped. `digits = NULL` returns unrounded values
# (used by normal_score); the published value uses digits = 1.
percentile_midrank <- function(x, peers = x, digits = 1L) {
  peers <- peers[!is.na(peers)]
  n <- length(peers)
  out <- rep(NA_real_, length(x))
  if (n == 0L) return(out)
  srt <- sort(peers)
  ok <- !is.na(x)
  below <- findInterval(x[ok], srt, left.open = TRUE)  # count of peers < x
  upto  <- findInterval(x[ok], srt)                     # count of peers <= x
  out[ok] <- 100 * (below + 0.5 * (upto - below)) / n
  if (!is.null(digits)) out <- round(out, digits)
  out
}

# ---- 3.3 Transforms ---------------------------------------------------------

# t(x) for one z_type. `attempts` is required for logit (the player's attempts
# in the stat's sample unit) and `x` must then be a fraction in [0, 1].
# normal_score needs the peer values to compute the mid-rank percentile; pass
# them as `peers` (default x). Values outside a transform's domain give NA.
z_transform <- function(x, z_type, attempts = NULL, peers = x) {
  z_type <- match.arg(z_type, SS_Z_TYPES)
  switch(z_type,
    plain = as.numeric(x),
    log = {
      out <- rep(NA_real_, length(x)); ok <- !is.na(x) & x > 0
      out[ok] <- log(x[ok]); out
    },
    sqrt = {
      out <- rep(NA_real_, length(x)); ok <- !is.na(x) & x >= 0
      out[ok] <- sqrt(x[ok]); out
    },
    logit = {
      if (is.null(attempts)) stop("z_transform(): logit needs `attempts`")
      if (length(attempts) != length(x)) stop("z_transform(): attempts must match x")
      if (any(!is.na(x) & (x < 0 | x > 1))) {
        stop("z_transform(): logit needs a rate as a fraction in [0, 1]")
      }
      log((x * attempts + 0.5) / ((1 - x) * attempts + 0.5))
    },
    normal_score = qnorm(percentile_midrank(x, peers, digits = NULL) / 100)
  )
}

# ---- 3.2 Skewness check -----------------------------------------------------

# Adjusted Fisher-Pearson sample skewness G1 = g1 * sqrt(n (n - 1)) / (n - 2),
# g1 = m3 / m2^1.5 (the usual "sample skewness"). NA for n < 3 or no range.
sample_skewness <- function(x) {
  x <- x[!is.na(x)]
  n <- length(x)
  if (n < 3L) return(NA_real_)
  d <- x - mean(x)
  m2 <- mean(d^2)
  if (m2 == 0) return(NA_real_)
  g1 <- mean(d^3) / m2^1.5
  g1 * sqrt(n * (n - 1)) / (n - 2)
}

# The z_type actually used for a stat over its peer values.
#   declared       the class from the inventory (one of SS_Z_TYPES)
#   skew_transform the named transform a declared-plain stat moves to when
#                  |skewness| > 1 (required to move; if NULL it stays plain
#                  and the switch is reported as needed)
# Returns list(z_type, declared, skewness, switched, reason).
resolve_z_type <- function(peers, declared, skew_transform = NULL) {
  declared <- match.arg(declared, SS_Z_TYPES)
  used <- declared
  sk <- sample_skewness(peers)
  reason <- NA_character_
  switched <- FALSE
  if (declared == "plain" && !is.na(sk) && abs(sk) > SS_SKEW_LIMIT) {
    if (is.null(skew_transform)) {
      stop("resolve_z_type(): |skewness| > 1 but no named transform was given")
    }
    used <- match.arg(skew_transform, setdiff(SS_Z_TYPES, "plain"))
    switched <- TRUE
    reason <- sprintf("|skewness| %.2f > 1", abs(sk))
  }
  if (used == "sqrt" && any(!is.na(peers) & peers < 0)) {
    used <- "normal_score"
    switched <- TRUE
    reason <- if (is.na(reason)) "negative peer value under sqrt"
              else paste(reason, "; negative peer value under sqrt")
  }
  list(z_type = used, declared = declared, skewness = sk,
       switched = switched, reason = reason)
}

# ---- 3.4 One peer group -----------------------------------------------------

# Percentile (1 dp) and z (2 dp) for the members of one peer group.
#   x         raw values (all rows; non-members are ignored)
#   member    logical, TRUE for rows in this peer group (already qualified)
#   z_type    the resolved z_type
#   attempts  per-row attempts for logit
# A log stat also drops x <= 0 from the group (not on a payroll). A group with
# fewer than `min_group` members gives NA for every member.
group_scores <- function(x, member, z_type, attempts = NULL,
                         min_group = SS_MIN_GROUP) {
  z_type <- match.arg(z_type, SS_Z_TYPES)
  n_rows <- length(x)
  member <- member & !is.na(x)
  if (z_type == "log")   member <- member & x > 0
  if (z_type == "logit") member <- member & !is.na(attempts)
  idx <- which(member)
  pct <- rep(NA_real_, n_rows); z <- rep(NA_real_, n_rows)
  n <- length(idx)
  if (n < min_group) return(list(percentile = pct, z = z, n = 0L))
  xs <- x[idx]
  pct[idx] <- percentile_midrank(xs, xs, digits = 1L)
  tx <- z_transform(xs, z_type,
                    attempts = if (z_type == "logit") attempts[idx] else NULL,
                    peers = xs)
  s <- sd(tx)
  if (!is.na(s) && s > 0) z[idx] <- round((tx - mean(tx)) / s, 2)
  list(percentile = pct, z = z, n = n)
}

# ---- 3.4 League and position groups for one stat ----------------------------

# Returns a list:
#   scores  data.frame with percentile_league, z_league, percentile_position,
#           z_position (one row per input row; NA when not qualified)
#   z_type  the resolved type (list from resolve_z_type(), computed over the
#           qualified league group)
#   peer_groups list(league = n, position = list(G = n, F = n, C = n)), counts
#           of members actually used (0 for a group below the minimum of 10)
#
#   x               raw values
#   position        position group per row (NULL for teams: league only)
#   sample          the row's sample in the stat's unit
#   sample_minimum  the ranked minimum; rows below it (or NA) do not qualify.
#                   NA minimum (curve never reaches 0.7): nobody qualifies.
standard_scores <- function(x, position = NULL, sample, sample_minimum,
                            declared, skew_transform = NULL, attempts = NULL,
                            positions = SS_WNBA_POSITIONS,
                            min_group = SS_MIN_GROUP) {
  n_rows <- length(x)
  if (length(sample) != n_rows) stop("standard_scores(): sample must match x")
  qualified <- !is.na(x) & !is.na(sample) & !is.na(sample_minimum) &
    sample >= sample_minimum
  zt <- resolve_z_type(if (declared == "log") x[qualified & x > 0] else x[qualified],
                       declared, skew_transform)
  lg <- group_scores(x, qualified, zt$z_type, attempts, min_group)
  out <- data.frame(percentile_league = lg$percentile, z_league = lg$z)
  peer_groups <- list(league = lg$n)
  if (!is.null(position)) {
    if (length(position) != n_rows) stop("standard_scores(): position must match x")
    out$percentile_position <- rep(NA_real_, n_rows)
    out$z_position <- rep(NA_real_, n_rows)
    pos_n <- list()
    for (p in positions) {
      g <- group_scores(x, qualified & !is.na(position) & position == p,
                        zt$z_type, attempts, min_group)
      m <- !is.na(g$percentile) | !is.na(g$z)
      out$percentile_position[m] <- g$percentile[m]
      out$z_position[m] <- g$z[m]
      pos_n[[p]] <- g$n
    }
    peer_groups$position <- pos_n
  }
  list(scores = out, z_type = zt, peer_groups = peer_groups)
}

# ---- 3.4 Traded players: season totals ---------------------------------------

# Owner decision 8: a player stat enters the peer group on the player's season
# total across all teams, never one team's part. `rows` has one row per player
# per team; `sum_cols` are the additive columns (games, minutes, makes,
# attempts, points, ...). Returns one row per player: sum_cols summed, other
# columns taken from the player's first row, plus n_teams. Rates are not
# additive: recompute them from the summed parts after this call.
season_total_rows <- function(rows, id_col, sum_cols) {
  if (!nrow(rows)) return(cbind(rows, n_teams = integer(0)))
  miss <- setdiff(c(id_col, sum_cols), names(rows))
  if (length(miss)) stop("season_total_rows(): missing column ", miss[1])
  ids <- rows[[id_col]]
  first <- !duplicated(ids)
  out <- rows[first, , drop = FALSE]
  key <- factor(ids, levels = unique(ids))
  for (col in sum_cols) {
    out[[col]] <- as.numeric(tapply(rows[[col]], key, sum))
  }
  out$n_teams <- as.integer(tabulate(key))
  rownames(out) <- NULL
  out
}

# ---- 3.5 Outlier ------------------------------------------------------------

# Per-stat outlier on the published (2 dp) z. Players use the position z,
# teams the league z (pass the right column). Returns a data.frame with
# is_outlier (logical; FALSE when z is NA) and direction ("up", "down", NA).
standard_outlier <- function(z, abs_z = SS_OUTLIER_ABS_Z) {
  zr <- round(z, 2)
  flag <- !is.na(zr) & abs(zr) >= abs_z
  dir <- rep(NA_character_, length(z))
  dir[flag & zr > 0] <- "up"
  dir[flag & zr < 0] <- "down"
  data.frame(is_outlier = flag, direction = dir, stringsAsFactors = FALSE)
}

# Choose the z the outlier test uses for a level.
outlier_z_for_level <- function(scores, level = c("player", "team")) {
  level <- match.arg(level)
  if (level == "player") scores$z_position else scores$z_league
}

# ---- Reliability status -----------------------------------------------------

# ranked when the sample is at or above the ranked minimum (split-half r >= 0.7
# at that sample), early_read at or above the early-read minimum (0.5 to 0.7),
# hidden otherwise. An NA minimum means the curve never reaches that bar.
reliability_status <- function(sample, ranked_minimum, early_read_minimum) {
  out <- rep("hidden", length(sample))
  er <- !is.na(sample) & !is.na(early_read_minimum) & sample >= early_read_minimum
  rk <- !is.na(sample) & !is.na(ranked_minimum) & sample >= ranked_minimum
  out[er] <- "early_read"
  out[rk] <- "ranked"
  out
}

# Percentile and z only for ranked rows; early_read and hidden rows get NA.
apply_reliability <- function(scores, status) {
  keep <- status == "ranked"
  for (col in intersect(names(scores), c("percentile_league", "z_league",
                                         "percentile_position", "z_position"))) {
    scores[[col]][!keep] <- NA_real_
  }
  scores
}

# ---- Minimums from the study curves -----------------------------------------

# First grid sample (ascending) whose split-half r reaches `bar`; NA if none.
first_crossing <- function(n, r, bar) {
  o <- order(n); n <- n[o]; r <- r[o]
  hit <- which(!is.na(r) & r >= bar)
  if (length(hit)) n[hit[1]] else NA_real_
}

ss_curve_df <- function(curve, where) {
  if (!length(curve)) stop(sprintf("%s: empty split_half curve", where))
  get1 <- function(p, f) if (is.null(p[[f]])) NA_real_ else as.numeric(p[[f]])
  if (is.data.frame(curve)) {
    if (!all(c("n", "r") %in% names(curve))) {
      stop(sprintf("%s: split_half curve lacks n and r", where))
    }
    return(data.frame(n = as.numeric(curve$n), r = as.numeric(curve$r)))
  }
  if (!all(vapply(curve, function(p) all(c("n", "r") %in% names(p)), logical(1)))) {
    stop(sprintf("%s: split_half curve lacks n and r", where))
  }
  data.frame(n = vapply(curve, get1, numeric(1), f = "n"),
             r = vapply(curve, get1, numeric(1), f = "r"))
}

ss_published_point <- function(crossings, bar) {
  if (is.null(crossings)) return(NA_real_)
  if (is.data.frame(crossings)) {
    v <- crossings$point[abs(crossings$bar - bar) < 1e-9]
  } else {
    v <- unlist(lapply(crossings, function(cx)
      if (isTRUE(abs(cx$bar - bar) < 1e-9)) (if (is.null(cx$point)) NA_real_ else cx$point)))
  }
  if (length(v)) as.numeric(v[1]) else NA_real_
}

ss_check_grid <- function(n, grid, where) {
  if (is.null(grid)) stop(sprintf("%s: no settings grid for this unit", where))
  extra <- setdiff(n, as.numeric(unlist(grid)))
  if (length(extra)) {
    stop(sprintf("%s: curve samples not on the settings grid: %s",
                 where, paste(head(extra, 5), collapse = ", ")))
  }
}

# Derive ranked (0.7) and early-read (0.5) minimums for every stat in the
# leader study (`stats`), the RAPM part (`rapm$thresholds`) and the defensive
# study (`defensive$stats`, or the separate results file if given). Inputs are
# lists parsed with jsonlite::fromJSON(simplifyVector = FALSE).
#
# The grid sample n is the study's own: units per half (odd/even games), the
# same n the study's `crossings` and the defensive `recommended_minimums`
# report. `published_*` columns repeat the study's own crossing point so the
# two can be compared; `matches_published` is TRUE when both agree.
derive_reliability_minimums <- function(methodology, defensive_results = NULL,
                                        bars = c(ranked = SS_BAR_RANKED,
                                                 early_read = SS_BAR_EARLY_READ)) {
  st <- methodology$settings
  if (is.null(st)) stop("derive_reliability_minimums(): no settings block")
  unit_grid <- function(unit) {
    switch(unit,
      games = st$grid_games,
      fga = , fg3a = , fta = st$grid_attempts,
      minutes = st$grid_minutes,
      NULL)
  }
  rows <- list()
  add_row <- function(key, label, source, level, unit, unit_label, n, r,
                      crossings, final_status = NULL, final_minimum = NULL) {
    ranked <- first_crossing(n, r, bars[["ranked"]])
    early  <- first_crossing(n, r, bars[["early_read"]])
    pub_r  <- ss_published_point(crossings, bars[["ranked"]])
    pub_e  <- ss_published_point(crossings, bars[["early_read"]])
    matches <- identical(ranked, pub_r) && identical(early, pub_e)
    # A study that tests a second form of a stat can settle on a lower status
    # than this curve alone reaches; its rules-commit verdict then decides.
    if (!is.null(final_status)) {
      if (!final_status %in% c("ranked", "early_read", "hidden")) {
        stop(sprintf("%s: unknown final_status %s", key, final_status))
      }
      if (final_status != "hidden" && is.null(final_minimum)) {
        stop(sprintf("%s: final_status %s without a final_minimum", key, final_status))
      }
      if (final_status == "ranked") {
        ranked <- as.numeric(final_minimum)
      } else {
        ranked <- NA_real_
        early <- if (final_status == "early_read") as.numeric(final_minimum) else NA_real_
      }
    }
    rows[[length(rows) + 1L]] <<- data.frame(
      key = key, label = label, source = source, level = level,
      unit = unit, unit_label = unit_label,
      basis = "split-half r, n units per half",
      ranked_minimum = ranked, early_read_minimum = early,
      max_split_half_r = if (all(is.na(r))) NA_real_ else max(r, na.rm = TRUE),
      grid_max = max(n),
      published_ranked = pub_r, published_early_read = pub_e,
      matches_published = matches,
      stringsAsFactors = FALSE)
  }

  # Box-score and rate stats (WNBA_analytics#267, the NBA_analytics#253 method)
  for (key in names(methodology$stats)) {
    s <- methodology$stats[[key]]
    where <- sprintf("stats$%s", key)
    cv <- ss_curve_df(s$split_half, where)
    ss_check_grid(cv$n, unit_grid(s$unit), where)
    add_row(key, s$label, "leader_study", "player", s$unit, s$unit_label,
            cv$n, cv$r, s$crossings$split_half)
  }

  # RAPM: thresholds (players with at least n possessions per side per half)
  rp <- methodology$rapm
  if (!is.null(rp) && isTRUE(rp$available)) {
    mins <- methodology$minimums
    for (meas in unique(vapply(rp$thresholds, `[[`, character(1), "measure"))) {
      pts <- Filter(function(t) identical(t$measure, meas), rp$thresholds)
      n <- vapply(pts, function(t) as.numeric(t$lo), numeric(1))
      r <- vapply(pts, function(t) if (is.null(t$r)) NA_real_ else as.numeric(t$r), numeric(1))
      ss_check_grid(n, st$rapm_thresholds_per_side_per_half, sprintf("rapm$%s", meas))
      m <- Filter(function(z) identical(z$key, meas), mins)
      label <- if (length(m)) m[[1]]$label else meas
      unit <- if (length(m)) m[[1]]$unit else "possessions_per_side"
      add_row(meas, label, "rapm", "player", unit,
              "possessions per side (per half)", n, r,
              rp$crossings[[meas]]$split_half)
    }
  }

  # Clutch and defensive study (front-office#384,
  # docs/research/clutch_defense_reliability_study_results.json). Each stat names
  # its own grid (`grid_setting`) and its final status and minimum.
  dfn <- if (!is.null(defensive_results)) defensive_results else methodology$defensive
  if (!is.null(dfn)) {
    dst <- dfn$settings
    for (key in names(dfn$stats)) {
      s <- dfn$stats[[key]]
      where <- sprintf("defensive$stats$%s", key)
      cv <- ss_curve_df(s$split_half, where)
      grid <- if (!is.null(s$grid_setting)) dst[[s$grid_setting]]
              else switch(s$unit, minutes = dst$grid_minutes, dst$grid_shots)
      ss_check_grid(cv$n, grid, where)
      add_row(key, s$label, "defensive_study",
              if (is.null(s$level)) NA_character_ else s$level,
              s$unit, s$unit_label, cv$n, cv$r, s$crossings$split_half,
              s$final_status, s$final_minimum)
    }
  }
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  out
}

# ---- Owner decisions on top of a study --------------------------------------

# The owner can show a stat more strictly than its study allows (hide it, or ask
# for a larger sample). Those decisions live in their own JSON file beside the
# study's results, so the study's verdict stays as measured. This applies them
# to the rows of derive_reliability_minimums().
#   mins       rows of derive_reliability_minimums()
#   curves     named list "<source>:<key>" of data.frame(n, r)
#   decisions  parsed decisions file: list(decisions = list(list(key, date,
#              reason, study_status, study_minimum, status, minimum), ...))
#   source     the study's source name in `mins`
# Stops when a decision names a stat the study does not have, was made on a
# different verdict than the study now holds, is looser than the study, or asks
# for a minimum where the curve is not measured at or above the bar.
ss_apply_owner_decisions <- function(mins, curves, decisions, source,
                                     bars = c(ranked = SS_BAR_RANKED,
                                              early_read = SS_BAR_EARLY_READ)) {
  strictness <- c(ranked = 1L, early_read = 2L, hidden = 3L)
  num <- function(v) if (is.null(v) || !length(v) || is.na(v)) NA_real_ else as.numeric(v)
  if (!is.list(decisions) || !length(decisions$decisions)) {
    stop("owner decisions: the file holds no decisions")
  }
  seen <- character(0)
  for (d in decisions$decisions) {
    key <- d$key
    fail <- function(...) stop(sprintf("owner decision %s: %s", key, sprintf(...)), call. = FALSE)
    if (key %in% seen) fail("listed twice")
    seen <- c(seen, key)
    i <- which(mins$key == key & mins$source == source)
    if (length(i) != 1L) fail("the study has no such stat")
    if (!isTRUE(nzchar(d$reason)) || !isTRUE(grepl("^\\d{4}-\\d{2}-\\d{2}$", d$date))) {
      fail("needs a date and a reason")
    }
    if (!isTRUE(d$status %in% names(strictness))) fail("unknown status")
    was <- if (!is.na(mins$ranked_minimum[i])) "ranked"
           else if (!is.na(mins$early_read_minimum[i])) "early_read" else "hidden"
    was_min <- switch(was, ranked = mins$ranked_minimum[i],
                      early_read = mins$early_read_minimum[i], hidden = NA_real_)
    if (!identical(d$study_status, was) || !identical(num(d$study_minimum), as.numeric(was_min))) {
      fail("made on %s from %s, but the study now says %s from %s", d$study_status,
           num(d$study_minimum), was, was_min)
    }
    new_min <- num(d$minimum)
    if (d$status == "hidden") {
      if (!is.na(new_min)) fail("a hidden stat has no minimum")
      if (was == "hidden") fail("the study already hides it")
    } else {
      if (is.na(new_min)) fail("%s needs a minimum", d$status)
      if (strictness[[d$status]] < strictness[[was]] ||
          (d$status == was && new_min <= was_min)) fail("not stricter than the study")
      cv <- curves[[paste0(source, ":", key)]]
      r <- cv$r[cv$n == new_min]
      if (length(r) != 1L || is.na(r) || r < bars[[d$status]]) {
        fail("the curve is not at the %s bar at %s", d$status, new_min)
      }
    }
    mins$ranked_minimum[i] <- if (d$status == "ranked") new_min else NA_real_
    if (d$status == "hidden") mins$early_read_minimum[i] <- NA_real_
    if (d$status == "early_read") mins$early_read_minimum[i] <- new_min
  }
  mins
}

# ---- 3.6 standard_scores metadata block -------------------------------------

# Per-stat entry. `minimums` is one row of derive_reliability_minimums() (or
# NULL while the study has not covered the stat: status pending_335).
#   ranked      ranked minimum exists: sample_minimum = ranked minimum
#   early_read  only the 0.5 bar is reached: sample_minimum = early-read minimum
#   hidden      neither bar is reached: sample_minimum NA
# split_half_agreement is the study's split-half r at sample_minimum.
#
# basis = "projection" (owner decision 2026-12-09, spec section 8): projected
# values (proj_pts, proj_reb, proj_ast, proj_pra) are ranked with no split-half
# gate, so status is ranked and sample_minimum / split_half_agreement are NA.
# The entry then carries basis "projection"; observed stats leave basis out
# (the schema's default is observed).
standard_score_stat_meta <- function(z_type, lower_is_better, peer_groups,
                                     sample_unit, minimums = NULL,
                                     split_half_at_minimum = NA_real_,
                                     basis = c("observed", "projection")) {
  basis <- match.arg(basis)
  if (basis == "projection") {
    return(list(z_type = z_type,
                lower_is_better = isTRUE(lower_is_better),
                peer_groups = peer_groups,
                sample_unit = sample_unit,
                sample_minimum = NA_real_,
                split_half_agreement = NA_real_,
                status = "ranked",
                basis = "projection"))
  }
  if (is.null(minimums)) {
    status <- "pending_335"; sample_minimum <- NA_real_
  } else if (!is.na(minimums$ranked_minimum)) {
    status <- "ranked"; sample_minimum <- minimums$ranked_minimum
  } else if (!is.na(minimums$early_read_minimum)) {
    status <- "early_read"; sample_minimum <- minimums$early_read_minimum
  } else {
    status <- "hidden"; sample_minimum <- NA_real_
  }
  list(z_type = z_type,
       lower_is_better = isTRUE(lower_is_better),
       peer_groups = peer_groups,
       sample_unit = sample_unit,
       sample_minimum = sample_minimum,
       split_half_agreement = split_half_at_minimum,
       status = status)
}

# The whole block. `stats` is a named list of standard_score_stat_meta().
# Serialise with jsonlite::toJSON(auto_unbox = TRUE, na = "null").
build_standard_scores_block <- function(season, stats,
                                        convention_version = SS_CONVENTION_VERSION,
                                        outlier_abs_z = SS_OUTLIER_ABS_Z) {
  bad <- setdiff(unlist(lapply(stats, `[[`, "status")),
                 c("ranked", "early_read", "hidden", "pending_335"))
  if (length(bad)) stop("build_standard_scores_block(): unknown status ", bad[1])
  badz <- setdiff(unlist(lapply(stats, `[[`, "z_type")), SS_Z_TYPES)
  if (length(badz)) stop("build_standard_scores_block(): unknown z_type ", badz[1])
  list(standard_scores = list(
    convention_version = as.integer(convention_version),
    season = season,
    outlier_abs_z = outlier_abs_z,
    stats = stats))
}
