# ==============================================================================
# R/standard_scores.R - percentile and z-score convention ZS-1, MLB
# (kailot-harris/front-office#385, first slice; spec front-office#344
# docs/zscore-convention.md sections 3.1-3.6 and 8; port of NBA_analytics#455)
#
# Pure functions, no I/O. Nothing here reads the cache or writes a published
# file. Tested by tests/testthat/test-standard-scores.R.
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
#   standard_scores()        league and position percentile and z for one
#                            stat, with the qualification rule (sample at or
#                            above the ranked minimum). MLB position groups:
#                            batters IF / OF / C_DH, pitchers SP / RP (the
#                            leader cards' groups, build_player_leaders.R).
#   season_total_rows()      traded players: one row per player with the
#                            additive season components summed across teams,
#                            so the peer group uses the season total.
#   scores_to_team_rows()    copy a player's season-total scores back onto each
#                            of his per-team rows.
#   standard_outlier()       per-stat outlier: abs(round(z, 2)) >= 2.00, with
#                            direction up/down; position z for players, league
#                            z for teams.
#   reliability_status()     ranked / early_read / hidden for a sample, from
#                            the derived minimums.
#   apply_reliability()      NA percentile and z unless the status is ranked.
#   derive_reliability_minimums()
#                            per study stat, the smallest grid sample where the
#                            split-half r reaches 0.7 (ranked) and 0.5 (early
#                            read), in the stat's own unit; NA if never reached.
#   players_hub_minimums()   the Players-hub inventory rows
#                            (docs/zscore-inventory/mlb.md) joined to those
#                            minimums; rows with no study curve are
#                            pending_335.
#   standard_score_stat_meta() / build_standard_scores_block()
#                            the `standard_scores` metadata block (spec 3.6).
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
SS_MLB_BATTER_POSITIONS  <- c("IF", "OF", "C_DH")
SS_MLB_PITCHER_POSITIONS <- c("SP", "RP")
SS_MLB_POSITIONS      <- c(SS_MLB_BATTER_POSITIONS, SS_MLB_PITCHER_POSITIONS)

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
# in the stat's sample unit, e.g. PA for K%) and `x` must then be a fraction in
# [0, 1]. normal_score needs the peer values to compute the mid-rank
# percentile; pass them as `peers` (default x). Values outside a transform's
# domain give NA.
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
#                  |skewness| > 1 (required to move; if NULL it is an error)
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

# The MLB position set a stat uses: batter groups (IF / OF / C_DH) or pitcher
# groups (SP / RP). A stat's rows are all batters or all pitchers; a mix, or a
# label outside the five groups, is an error. NA positions are ignored.
mlb_position_set <- function(position) {
  p <- unique(position[!is.na(position)])
  bad <- setdiff(p, SS_MLB_POSITIONS)
  if (length(bad)) {
    stop("mlb_position_set(): unknown position group ", bad[1],
         " (use IF, OF, C_DH, SP or RP)")
  }
  bat <- any(p %in% SS_MLB_BATTER_POSITIONS)
  pit <- any(p %in% SS_MLB_PITCHER_POSITIONS)
  if (bat && pit) stop("mlb_position_set(): batter and pitcher groups mixed in one stat")
  if (pit) SS_MLB_PITCHER_POSITIONS else SS_MLB_BATTER_POSITIONS
}

# Returns a list:
#   scores  data.frame with percentile_league, z_league, percentile_position,
#           z_position (one row per input row; NA when not qualified)
#   z_type  the resolved type (list from resolve_z_type(), computed over the
#           qualified league group)
#   peer_groups list(league = n, position = list(IF = n, OF = n, C_DH = n) or
#           list(SP = n, RP = n)), counts of members actually used (0 for a
#           group below the minimum of 10)
#
#   x               raw values (season totals for traded players; see
#                   season_total_rows())
#   position        position group per row (NULL for teams: league only)
#   sample          the row's sample in the stat's unit
#   sample_minimum  the ranked minimum; rows below it (or NA) do not qualify.
#                   NA minimum (curve never reaches 0.7): nobody qualifies.
#   positions       the groups to score; default from mlb_position_set().
#                   Pass "SP" alone for a starters-only stat (rGS) or "RP"
#                   alone for a relievers-only stat (saves).
standard_scores <- function(x, position = NULL, sample, sample_minimum,
                            declared, skew_transform = NULL, attempts = NULL,
                            positions = NULL,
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
    if (is.null(positions)) positions <- mlb_position_set(position)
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

# ---- 3.4 Traded players: season totals across teams --------------------------

# One row per player for the peer group. `rows` holds one row per player per
# team; `sum_cols` are the additive season components (PA, AB, H, BB, SO, BF,
# outs, ...), summed across the player's teams so rates are recomputed from
# the season total, never averaged. Other columns come from the player's first
# row (keep the position group there). Output order follows the first
# appearance of each id.
season_total_rows <- function(rows, id_col, sum_cols) {
  miss <- setdiff(c(id_col, sum_cols), names(rows))
  if (length(miss)) stop("season_total_rows(): missing column ", miss[1])
  ids <- rows[[id_col]]
  first <- !duplicated(ids)
  out <- rows[first, , drop = FALSE]
  key <- factor(ids, levels = ids[first])
  for (col in sum_cols) {
    out[[col]] <- as.numeric(tapply(rows[[col]], key, sum))
  }
  out$n_team_rows <- as.integer(table(key))
  rownames(out) <- NULL
  out
}

# Copy season-total scores (one row per id) back onto per-team rows, so each
# of a traded player's team rows shows the same season-total percentile and z.
scores_to_team_rows <- function(total_scores, total_ids, row_ids) {
  if (anyDuplicated(total_ids)) stop("scores_to_team_rows(): duplicate ids in totals")
  m <- match(row_ids, total_ids)
  out <- total_scores[m, , drop = FALSE]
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

# Derive ranked (0.7) and early-read (0.5) minimums for every stat in the MLB
# leader study (docs/research/leader_reliability_study_results.json, built by
# tools/leader_reliability_study.R, MLB-Analytics#162). Input is the list
# parsed with jsonlite::fromJSON(simplifyVector = FALSE).
#
# The grid sample n is the study's own: units per half (odd/even games), the
# same n the study's `crossings` report. Owner decision (front-office#383,
# 2026-12-09): the season minimum equals this per-half n, not 2n.
# `published_*` columns repeat the study's own crossing point so the two can
# be compared; `matches_published` is TRUE when both agree.
derive_reliability_minimums <- function(study,
                                        bars = c(ranked = SS_BAR_RANKED,
                                                 early_read = SS_BAR_EARLY_READ)) {
  st <- study$settings
  if (is.null(st)) stop("derive_reliability_minimums(): no settings block")
  if (!length(study$stats)) stop("derive_reliability_minimums(): no stats block")
  unit_grid <- function(unit) {
    switch(unit,
      pa  = st$grid_pa,
      bf  = st$grid_bf,
      app = st$grid_appearances,
      NULL)
  }
  rows <- list()
  for (key in names(study$stats)) {
    s <- study$stats[[key]]
    where <- sprintf("stats$%s", key)
    cv <- ss_curve_df(s$split_half, where)
    ss_check_grid(cv$n, unit_grid(s$unit), where)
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

# ---- Players-hub inventory rows and their study curves -----------------------

# Every Players-hub stat the inventory (aggregator docs/zscore-inventory/mlb.md)
# classes plain or transformed, in the inventory's order, with the study key
# whose curve sets its minimum (NA: no curve yet -> pending_335). Keys are named
# per meaning, never stat1_* (owner decision 20). Left alone and not listed:
# composites and flags (M-025, M-026, M-034), ranges and context (M-035, M-036,
# M-054, M-058, M-062, M-066, M-072, M-073), DNA percentiles (M-055, M-056),
# copies (M-057), outside-provider values (M-060, M-061; decision 18) and the
# fireman index, shutdowns and meltdowns (M-065; decision 17).
#   basis  "projection" for the projection file (no observed sample), else
#          "observed".
SS_MLB_PLAYERS_HUB <- data.frame(
  inventory_id = c(
    "M-019", "M-020", "M-021", "M-022", "M-023", "M-023", "M-024", "M-024",
    "M-027", "M-028", "M-029", "M-030", "M-031", "M-032", "M-033", "M-033",
    "M-037", "M-038", "M-039", "M-040", "M-041", "M-042", "M-043", "M-044",
    "M-045", "M-046", "M-047", "M-048", "M-049", "M-050", "M-051", "M-052",
    "M-053",
    "M-059", "M-063", "M-063", "M-063", "M-063", "M-063", "M-064",
    "M-067", "M-068", "M-069", "M-070", "M-071"),
  stat = c(
    "proj_woba", "proj_iso", "proj_obp", "proj_hr", "proj_bb", "proj_so",
    "k_pct_pooled (batters)", "bb_pct_pooled (batters)",
    "proj_xfip", "proj_era", "rgs", "proj_so (pitchers)", "proj_bb (pitchers)",
    "k_per_9", "k_pct_pooled (pitchers)", "bb_pct_pooled (pitchers)",
    "avg", "obp", "slg", "ops", "hr", "sb", "woba", "k_pct",
    "bb_pct", "barrel_pct", "era", "fip", "whip", "p_k_pct", "p_bb_pct", "ip",
    "saves",
    "clutch base and high-leverage metric", "risp_avg", "risp_obp", "risp_slg",
    "risp_woba", "risp_ops", "fireman strand rate",
    "batter exit velocity and distance", "hard_hit_pct", "pitcher velocity",
    "pitcher strike, zone, whiff, called-strike %", "pitch movement"),
  z_type = c(
    "plain", "plain", "plain", "sqrt", "sqrt", "sqrt", "logit", "logit",
    "plain", "normal_score", "plain", "sqrt", "sqrt", "plain", "logit", "logit",
    "logit", "logit", "plain", "plain", "sqrt", "sqrt", "plain", "logit",
    "logit", "logit", "normal_score", "plain", "plain", "logit", "logit", "sqrt",
    "sqrt",
    "plain", "logit", "logit", "plain", "plain", "plain", "logit",
    "plain", "logit", "plain", "logit", "plain"),
  positions = c(
    rep("IF/OF/C_DH", 8),
    "SP/RP", "SP/RP", "SP", "SP/RP", "SP/RP", "SP/RP", "SP/RP", "SP/RP",
    rep("IF/OF/C_DH", 10),
    rep("SP/RP", 6), "RP",
    "IF/OF/C_DH/SP/RP", rep("IF/OF/C_DH", 5), "RP",
    "IF/OF/C_DH", "IF/OF/C_DH", "SP/RP", "SP/RP", "SP/RP"),
  unit = c(
    rep("pa", 8),
    "bf", "bf", "starts", "bf", "bf", "outs", "bf", "bf",
    rep("pa", 10),
    rep("bf", 5), "app", "relief_app",
    "high_leverage_pa_bf", rep("risp_pa", 5), "inherited_runners",
    "batted_balls", "batted_balls", "pitches", "pitches", "pitches"),
  study_key = c(
    rep(NA, 16),
    "avg", "obp", "slg", "ops", "hr_pa", "sb_pa", "woba", "k_pct",
    "bb_pct", "barrel", "era", "fip", "whip", "pk_pct", "pbb_pct", "ip_app",
    "sv_rel",
    rep(NA, 12)),
  basis = c(rep("projection", 16), rep("observed", 29)),
  stringsAsFactors = FALSE)

# Join the inventory rows to derived minimums. `ranked` / `early_read` are the
# minimum as text: a number, "never" (the curve never reaches the bar) or
# "pending_335" (no study curve for this stat).
players_hub_minimums <- function(mins, hub = SS_MLB_PLAYERS_HUB) {
  m <- match(hub$study_key, mins$key)
  missing_key <- !is.na(hub$study_key) & is.na(m)
  if (any(missing_key)) {
    stop("players_hub_minimums(): study key not in the study: ",
         hub$study_key[missing_key][1])
  }
  fmt <- function(v, has) ifelse(!has, "pending_335",
                                 ifelse(is.na(v), "never", format(v, trim = TRUE)))
  has <- !is.na(m)
  r <- mins$ranked_minimum[m]; e <- mins$early_read_minimum[m]
  status <- ifelse(!has, "pending_335",
                   ifelse(!is.na(r), "ranked",
                          ifelse(!is.na(e), "early_read", "hidden")))
  data.frame(hub,
             ranked = fmt(r, has), early_read = fmt(e, has),
             max_split_half_r = mins$max_split_half_r[m],
             status = status, stringsAsFactors = FALSE)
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
