# ==============================================================================
# R/standard_scores.R - percentile and z-score convention ZS-1, NFL
# (front-office#386, first slice; spec front-office#344 docs/zscore-convention.md
# sections 3.1-3.6 and 8; ported from NBA_analytics#455 R/standard_scores.R)
#
# Pure functions, no I/O. derive_reliability_minimums() only reads an
# already-parsed study list. Nothing here writes a published file. Tested by
# tests/test_standard_scores.R.
#
#   nfl_position_group()     the published position mapping (decision 6):
#                            offence QB / RB / WR / TE, defence DL / LB / DB.
#   ss_season_totals()       one row per player: a traded player's per-team
#                            rows summed to his season total (decision 8).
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
#   standard_scores()        league and position (QB/RB/WR/TE/DL/LB/DB)
#                            percentile and z for one stat, with the
#                            qualification rule (sample at or above the ranked
#                            minimum).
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
#                            The season minimum is that per-half n, not 2n
#                            (owner, front-office#383, 2026-12-09).
#   ss_nfl_players_hub_stats()
#                            the Players-hub rows the inventory ranks, with the
#                            study curve each one uses (NA: no curve yet,
#                            status pending_335).
#   standard_score_stat_meta() / build_standard_scores_block()
#                            the `standard_scores` metadata block (spec 3.6).
#
# Rounding: base round(), as the NBA helper does, so a reader can recheck every
# published value from the file. Percentiles and z are computed from unrounded
# values and rounded only on output (1 dp and 2 dp).
# ==============================================================================

SS_CONVENTION_VERSION <- 1L
SS_OUTLIER_ABS_Z      <- 2.0
SS_MIN_GROUP          <- 10L
SS_SKEW_LIMIT         <- 1
SS_BAR_RANKED         <- 0.7
SS_BAR_EARLY_READ     <- 0.5
SS_Z_TYPES            <- c("plain", "log", "sqrt", "logit", "normal_score")
SS_NFL_OFFENCE        <- c("QB", "RB", "WR", "TE")
SS_NFL_DEFENCE        <- c("DL", "LB", "DB")
SS_NFL_POSITIONS      <- c(SS_NFL_OFFENCE, SS_NFL_DEFENCE)

# ---- 3.4 Position groups (decision 6) ---------------------------------------

# The published mapping from a row's `position` string (nflverse rosters and
# the leader rows) to its peer group. Offence keeps QB / RB / WR / TE (FB and
# HB count as RB). Defence: line DE / DT / NT / DL / EDGE / IDL -> DL;
# linebackers LB / ILB / MLB / OLB -> LB; secondary CB / S / SS / FS / SAF /
# DB / NB -> DB. OLB follows the roster string (LB), whatever the scheme.
# Anything else (OL, K, P, LS, missing) has no position group: league only.
SS_NFL_POSITION_MAP <- c(
  QB = "QB",
  RB = "RB", FB = "RB", HB = "RB",
  WR = "WR",
  TE = "TE",
  DE = "DL", DT = "DL", NT = "DL", DL = "DL", EDGE = "DL", IDL = "DL",
  LB = "LB", ILB = "LB", MLB = "LB", OLB = "LB",
  CB = "DB", S = "DB", SS = "DB", FS = "DB", SAF = "DB", DB = "DB", NB = "DB")

nfl_position_group <- function(position) {
  key <- toupper(trimws(as.character(position)))
  out <- unname(SS_NFL_POSITION_MAP[key])
  out[is.na(key)] <- NA_character_
  as.character(out)
}

# ---- 3.4 Traded players: season totals (decision 8) ------------------------

# One row per player per team in, one row per player out: the count columns
# (`sum_cols`: numerators and samples such as yards, dropbacks, games) are
# summed over every team, so a rate computed afterwards is the season-total
# rate. `keep_cols` take the player's most recent row (by `order_col` when
# given, else the last row as supplied), e.g. team and position.
ss_season_totals <- function(df, id_col, sum_cols, keep_cols = character(0),
                             order_col = NULL) {
  if (!nrow(df)) return(df[, c(id_col, keep_cols, sum_cols), drop = FALSE])
  if (!is.null(order_col)) df <- df[order(df[[order_col]]), , drop = FALSE]
  ids <- unique(df[[id_col]])
  grp <- match(df[[id_col]], ids)
  out <- data.frame(ids, stringsAsFactors = FALSE)
  names(out) <- id_col
  last <- vapply(seq_along(ids), function(i) max(which(grp == i)), integer(1))
  for (k in keep_cols) out[[k]] <- df[[k]][last]
  for (s in sum_cols) {
    v <- as.numeric(df[[s]])
    tot <- vapply(seq_along(ids), function(i) {
      vi <- v[grp == i]
      if (all(is.na(vi))) NA_real_ else sum(vi, na.rm = TRUE)
    }, numeric(1))
    out[[s]] <- tot
  }
  out
}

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
#                  |skewness| > 1 (required to move; if NULL it is an error,
#                  so the switch is never skipped silently)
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
#   peer_groups list(league = n, position = list(QB = n, ..., DB = n)), counts
#           of members actually used (0 for a group below the minimum of 10)
#
#   x               raw values, one row per player (season totals; see
#                   ss_season_totals() for traded players)
#   position        position GROUP per row (QB/RB/WR/TE/DL/LB/DB, from
#                   nfl_position_group(); NULL for teams: league only)
#   sample          the row's sample in the stat's unit
#   sample_minimum  the ranked minimum; rows below it (or NA) do not qualify.
#                   NA minimum (curve never reaches 0.7): nobody qualifies.
standard_scores <- function(x, position = NULL, sample, sample_minimum,
                            declared, skew_transform = NULL, attempts = NULL,
                            positions = SS_NFL_POSITIONS,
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
    bad <- setdiff(unique(position[!is.na(position)]), positions)
    if (length(bad)) {
      stop("standard_scores(): position must be a group (", paste(positions, collapse = "/"),
           "); map it with nfl_position_group() first, got ", bad[1])
    }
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

# The study's settings grid for a stat unit (NFL_analytics#229 study:
# docs/research/leader_reliability_study_results.json). Designed carries and
# PFR carries share grid_carries.
ss_unit_grid <- function(settings, unit) {
  switch(unit,
    games = settings$grid_games,
    dropbacks = settings$grid_dropbacks,
    carries = , pfr_carries = , designed_carries = settings$grid_carries,
    targets = settings$grid_targets,
    def_snaps = settings$grid_def_snaps,
    NULL)
}

# Derive ranked (0.7) and early-read (0.5) minimums for every stat in the
# leader study (`study$stats`). Input is the study results list parsed with
# jsonlite::fromJSON(simplifyVector = FALSE).
#
# The grid sample n is the study's own: units per half (odd/even games), the
# same n the study's `crossings` report. The season minimum is that n, not 2n
# (owner, front-office#383, 2026-12-09). `published_*` columns repeat the
# study's own split-half crossing point so the two can be compared;
# `matches_published` is TRUE when both agree.
derive_reliability_minimums <- function(study,
                                        bars = c(ranked = SS_BAR_RANKED,
                                                 early_read = SS_BAR_EARLY_READ)) {
  st <- study$settings
  if (is.null(st)) stop("derive_reliability_minimums(): no settings block")
  if (!length(study$stats)) stop("derive_reliability_minimums(): no stats in the study")
  rows <- list()
  for (key in names(study$stats)) {
    s <- study$stats[[key]]
    where <- sprintf("stats$%s", key)
    cv <- ss_curve_df(s$split_half, where)
    ss_check_grid(cv$n, ss_unit_grid(st, s$unit), where)
    ranked <- first_crossing(cv$n, cv$r, bars[["ranked"]])
    early  <- first_crossing(cv$n, cv$r, bars[["early_read"]])
    pub_r  <- ss_published_point(s$crossings$split_half, bars[["ranked"]])
    pub_e  <- ss_published_point(s$crossings$split_half, bars[["early_read"]])
    rows[[length(rows) + 1L]] <- data.frame(
      key = key, label = s$label,
      group = if (is.null(s$group)) NA_character_ else s$group,
      unit = s$unit, unit_label = s$unit_label,
      basis = "split-half r, n units per half",
      ranked_minimum = ranked, early_read_minimum = early,
      max_split_half_r = if (all(is.na(cv$r))) NA_real_ else max(cv$r, na.rm = TRUE),
      grid_max = max(cv$n),
      published_ranked = pub_r, published_early_read = pub_e,
      matches_published = identical(ranked, pub_r) && identical(early, pub_e),
      stringsAsFactors = FALSE)
  }
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  out
}

# ---- Players-hub inventory (docs/zscore-inventory/nfl.md, F-034 to F-073) ---

# Every Players-hub row the inventory ranks (plain or transformed), with its
# declared z_type, sample unit and the study curve that sets its minimum.
# `study_key` NA: the study has no curve for that exact stat yet, so the stat
# is pending_335 (no minimum picked by hand). A curve is used only where the
# published value is the study's own definition (build_player_leaders.R takes
# its stat definitions from the study).
ss_nfl_players_hub_stats <- function() {
  r <- function(id, key, file, z_type, peer, sample_unit, study_key = NA_character_) {
    data.frame(id = id, key = key, file = file, z_type = z_type, peer = peer,
               sample_unit = sample_unit, study_key = study_key,
               stringsAsFactors = FALSE)
  }
  pl <- "player_leaders.json"; qb <- "player_qb_profiles.json"
  dna <- "player_dna_profiles.json"; cl <- "clutch_leverage_metrics.json"
  pa <- "passing_index.json"
  do.call(rbind, list(
    r("F-034", "pass_ypg",   pl, "sqrt",  "QB",       "games",            "pass_ypg"),
    r("F-035", "pass_td",    pl, "sqrt",  "QB",       "season_total"),
    r("F-036", "pass_epa",   pl, "plain", "QB",       "dropbacks",        "pass_epa"),
    r("F-037", "pass_cpoe",  pl, "plain", "QB",       "dropbacks",        "pass_cpoe"),
    r("F-038", "pass_succ",  pl, "logit", "QB",       "dropbacks",        "pass_succ"),
    r("F-039", "sack_rate",  pl, "logit", "QB",       "dropbacks",        "sack_rate"),
    r("F-040", "int_rate",   pl, "logit", "QB",       "dropbacks",        "int_rate"),
    r("F-041", "rush_ypg",   pl, "sqrt",  "position", "games",            "rush_ypg"),
    r("F-042", "rush_epa",   pl, "plain", "position", "designed_carries", "rush_epa"),
    r("F-043", "rush_succ",  pl, "logit", "position", "designed_carries", "rush_succ"),
    r("F-044", "rush_yac",   pl, "plain", "position", "designed_carries", "rush_yac"),
    r("F-045", "rec_ypg",    pl, "sqrt",  "position", "games",            "rec_ypg"),
    r("F-046", "receptions", pl, "sqrt",  "position", "season_total"),
    r("F-047", "rec_epa",    pl, "plain", "position", "targets",          "rec_epa"),
    r("F-048", "catch_rate", pl, "logit", "position", "targets",          "catch_rate"),
    r("F-049", "sacks",      pl, "sqrt",  "DL/LB/DB", "season_total"),
    r("F-050", "def_int",    pl, "sqrt",  "DL/LB/DB", "season_total"),
    r("F-051", "tfl",        pl, "sqrt",  "DL/LB/DB", "season_total"),
    r("F-052", "pressures",  pl, "sqrt",  "DL/LB/DB", "season_total"),
    r("F-053", "total_epa",  pl, "plain", "position", "season_total"),
    r("F-055", "off_epa_roll",  qb, "plain", "QB", "dropbacks"),
    r("F-056", "off_cpoe_roll", qb, "plain", "QB", "dropbacks"),
    r("F-061", "statsSummary.epaPerPlay", dna, "plain", "position", "plays"),
    r("F-063", "clutchEpa, baselineEpa", cl, "plain", "QB", "clutch_dropbacks"),
    r("F-064", "clutchEpaDelta", cl, "plain", "QB", "clutch_dropbacks"),
    r("F-065", "clutchSuccessRate, baselineSuccessRate", cl, "logit", "QB", "clutch_dropbacks"),
    r("F-066", "clutchCpoe", cl, "plain", "QB", "clutch_dropbacks"),
    r("F-067", "turnoverFragility", cl, "plain", "QB", "clutch_dropbacks"),
    r("F-068", "fourthDownConversionRate", cl, "logit", "QB", "fourth_down_attempts"),
    r("F-070", "comp_pct", pa, "logit", "QB", "pass_attempts"),
    r("F-071", "avg_cpoe", pa, "plain", "QB", "pass_attempts"),
    r("F-072", "avg_epa",  pa, "plain", "QB", "pass_attempts")))
}

# ---- 3.6 standard_scores metadata block -------------------------------------

# Per-stat entry. `minimums` is one row of derive_reliability_minimums() (or
# NULL while the study has not covered the stat: status pending_335).
#   ranked      ranked minimum exists: sample_minimum = ranked minimum
#   early_read  only the 0.5 bar is reached: sample_minimum = early-read minimum
#   hidden      neither bar is reached: sample_minimum NA
# split_half_agreement is the study's split-half r at sample_minimum.
standard_score_stat_meta <- function(z_type, lower_is_better, peer_groups,
                                     sample_unit, minimums = NULL,
                                     split_half_at_minimum = NA_real_) {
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
