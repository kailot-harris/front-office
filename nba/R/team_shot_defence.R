# ==============================================================================
# R/team_shot_defence.R - team defensive shot chart (front-office#337 DS-1,
# team level). Pure functions, no I/O; used by build_team_shot_defence.R and
# tested by tests/test_team_shot_defence.R.
#
# For each defence and zone, current season only:
#   share shift      the defence's opponent shot share in the zone minus the
#                    league's ("deterrence", RS-1 key det_team_<zone>)
#   contest diff     opponent accuracy in the zone against this defence minus
#                    the league's ("contest", RS-1 key con_team_<zone>)
#   shots faced      opponent field-goal attempts against this defence; the
#                    sample unit RS-1 measured team reliability in ("opp_shots")
#
# Zones are RS-1's (R/defensive_onoff.R classify_shot_zone), so the minimums the
# RS-1 study computed apply to the same zone definitions. Team values are shrunk
# with the shot-charts empirical-Bayes rule (web/lib/shotChartUtils.ts
# computeZoneMetrics: (made + 15 x league) / (attempts + 15)), and each interval
# is the matching beta posterior's central 95%.
#
# Tiers follow the owner's reliability rule (2026-12-09) with RS-1's own team
# minimums read from leader_methodology.json (defensive.recommended_minimums):
#   ranked     shots faced >= the 0.7 minimum
#   early_read shots faced >= the 0.5 minimum (greyed, unranked, with count)
#   hidden     otherwise, or when RS-1 found no minimum: values are not published
# A number can also be HELD (TSD_HOLDS): it has enough shots, but the number itself
# is under review. Held numbers publish tier "hidden", no values and a `hold`
# reason, so the page never says "not enough shots" about them.
# Wording is descriptive ("against this defence"); nothing here estimates why.
# ==============================================================================

# Callers source R/defensive_onoff.R first (classify_shot_zone).
if (!exists("classify_shot_zone", mode = "function")) {
  stop("R/team_shot_defence.R: source R/defensive_onoff.R first (classify_shot_zone)")
}

TSD_ZONES <- c("rim", "paint", "mid_range", "corner_3", "above_break_3")
TSD_ZONE_LABELS <- c(rim = "Rim", paint = "Paint (non-rim)", mid_range = "Mid-range",
                     corner_3 = "Corner 3", above_break_3 = "Above-the-break 3")
# Pseudo-shot weight of the shot-charts empirical-Bayes prior. Same constant as
# M_PRIOR_WEIGHT in web/lib/shotChartUtils.ts (computeZoneMetrics); not tuned here.
TSD_EB_PRIOR_WEIGHT <- 15
TSD_INTERVAL_LEVEL <- 0.95
TSD_TIERS <- c("ranked", "early_read", "hidden")
# Numbers not published for now, by measure and zone, with the reason
# (NBA_analytics#626). Rim and paint shares, and accuracy at the rim, appear to
# include how each home arena records shot distance. RS-1's odd/even split cannot
# see that: both halves hold the same home arena. To lift a hold, remove its entry
# here, its caveat in build_team_shot_defence.R, and its mention in the panel note
# and the "Under review" text on the methodology page.
TSD_HOLDS <- list(share = c(rim = "arena_recording", paint = "arena_recording"),
                  contest = c(rim = "arena_recording"))
TSD_HOLD_ISSUE <- "NBA_analytics#626"

# ESPN play-by-play raw coordinates (feet; x 0..50 across, y from the backboard
# plane with the hoop at (25, 1.25), see build_shot_chart_dataset.R) to NBA Stats
# legacy coordinates (tenths of a foot, hoop at (0, 0)), so classify_shot_zone()
# applies unchanged.
espn_raw_to_legacy <- function(x_raw, y_raw) {
  list(x = (as.numeric(x_raw) - 25) * 10, y = (as.numeric(y_raw) - 1.25) * 10)
}

# Field-goal attempts from an ESPN play-by-play frame, one row per shot, with the
# defending team's ESPN id. Free throws are excluded; regular season only.
tsd_opponent_shots <- function(pbp) {
  need <- c("game_id", "game_date", "team_id", "home_team_id", "away_team_id", "shooting_play",
            "type_text", "scoring_play", "points_attempted", "coordinate_x_raw", "coordinate_y_raw")
  miss <- setdiff(need, names(pbp))
  if (length(miss)) stop("tsd_opponent_shots: play-by-play lacks ", paste(miss, collapse = ", "))
  keep <- !is.na(pbp$shooting_play) & as.logical(pbp$shooting_play) &
    !grepl("Free Throw", pbp$type_text, ignore.case = TRUE)
  if ("season_type" %in% names(pbp)) keep <- keep & !is.na(pbp$season_type) & pbp$season_type == 2
  s <- pbp[keep, , drop = FALSE]
  tid <- as.character(s$team_id); hid <- as.character(s$home_team_id); aid <- as.character(s$away_team_id)
  def <- ifelse(tid == hid, aid, ifelse(tid == aid, hid, NA_character_))
  leg <- espn_raw_to_legacy(s$coordinate_x_raw, s$coordinate_y_raw)
  out <- data.frame(
    game_id = as.character(s$game_id), game_date = as.character(s$game_date),
    shooting_team_id = tid, defense_team_id = def,
    made = !is.na(s$scoring_play) & as.logical(s$scoring_play),
    zone = classify_shot_zone(leg$x, leg$y, s$points_attempted),
    stringsAsFactors = FALSE)
  out[!is.na(out$defense_team_id) & !is.na(out$zone), , drop = FALSE]
}

# Per defence: games, opponent attempts and makes by zone, all attempts.
tsd_team_counts <- function(shots) {
  teams <- sort(unique(shots$defense_team_id))
  out <- data.frame(team_id = teams, stringsAsFactors = FALSE)
  idx <- match(shots$defense_team_id, teams)
  out$games <- vapply(teams, function(t) length(unique(shots$game_id[shots$defense_team_id == t])), integer(1))
  for (z in TSD_ZONES) {
    out[[paste0("att_", z)]] <- tabulate(idx[shots$zone == z], length(teams))
    out[[paste0("made_", z)]] <- tabulate(idx[shots$zone == z & shots$made], length(teams))
  }
  out$att_all <- tabulate(idx, length(teams))
  out
}

# League share and accuracy by zone, from the same shots.
tsd_league <- function(shots) {
  n <- nrow(shots)
  lapply(stats::setNames(TSD_ZONES, TSD_ZONES), function(z) {
    a <- sum(shots$zone == z); m <- sum(shots$zone == z & shots$made)
    list(attempts = a, made = m, share = if (n) a / n else NA_real_, accuracy = if (a) m / a else NA_real_)
  })
}

# Empirical-Bayes rate (shot-charts rule) and its beta-posterior interval.
tsd_eb_rate <- function(k, n, prior, w = TSD_EB_PRIOR_WEIGHT, level = TSD_INTERVAL_LEVEL) {
  a <- k + w * prior; b <- (n - k) + w * (1 - prior)
  q <- (1 - level) / 2
  list(raw = ifelse(n > 0, k / n, NA_real_), shrunk = a / (a + b),
       lo = stats::qbeta(q, a, b), hi = stats::qbeta(1 - q, a, b),
       se = sqrt(a * b / ((a + b)^2 * (a + b + 1))))
}

# Minimums by RS-1 key from leader_methodology.json's `defensive` block.
# Returns list(<key> = list(early_read, ranked, status)); NULL entries where RS-1
# recommends none.
tsd_minimums <- function(defensive) {
  recs <- defensive$recommended_minimums
  if (is.null(recs) || !length(recs)) stop("tsd_minimums: leader_methodology defensive.recommended_minimums is missing")
  out <- list()
  for (r in recs) {
    out[[r$key]] <- list(early_read = r$early_read$recommended_minimum, ranked = r$ranked$recommended_minimum,
                         unit = r$unit, status = r$ranked$status)
  }
  for (z in TSD_ZONES) for (k in c("det_team_", "con_team_")) {
    if (is.null(out[[paste0(k, z)]])) stop("tsd_minimums: no RS-1 entry for ", paste0(k, z))
  }
  out
}

# Owner rule, with RS-1's minimums. A NULL minimum means the bar is never reached.
tsd_tier <- function(n, mins) {
  if (!is.null(mins$ranked) && !is.na(n) && n >= mins$ranked) return("ranked")
  if (!is.null(mins$early_read) && !is.na(n) && n >= mins$early_read) return("early_read")
  "hidden"
}

# RS-1's split-half agreement at the largest grid size not above n (NULL below the grid).
tsd_agreement <- function(defensive, key, n) {
  sh <- defensive$stats[[key]]$split_half
  if (is.null(sh) || !length(sh)) return(NULL)
  ns <- vapply(sh, function(p) as.numeric(p$n), numeric(1))
  rs <- vapply(sh, function(p) if (is.null(p$r)) NA_real_ else as.numeric(p$r), numeric(1))
  ok <- which(ns <= n & !is.na(rs))
  if (!length(ok)) return(NULL)
  i <- ok[which.max(ns[ok])]
  list(n = ns[i], r = rs[i])
}

# Percentile among the defences in the pool: share of the others with a smaller
# value (0 = smallest, 100 = largest), and z within the pool.
tsd_percentile <- function(v) {
  n <- length(v)
  if (n < 2) return(rep(NA_real_, n))
  vapply(v, function(x) 100 * (sum(v < x) + 0.5 * (sum(v == x) - 1)) / (n - 1), numeric(1))
}
tsd_z <- function(v) {
  if (length(v) < 2 || stats::sd(v) == 0) return(rep(NA_real_, length(v)))
  (v - mean(v)) / stats::sd(v)
}

# Pearson r with a Fisher-z 95% interval (no resampling, so no random numbers).
tsd_cor_test <- function(x, y) {
  ok <- is.finite(x) & is.finite(y)
  n <- sum(ok)
  if (n < 4) return(list(n = n, r = NULL, lo = NULL, hi = NULL))
  r <- stats::cor(x[ok], y[ok])
  se <- 1 / sqrt(n - 3); zc <- stats::qnorm(0.975)
  list(n = n, r = r, lo = tanh(atanh(r) - zc * se), hi = tanh(atanh(r) + zc * se))
}

.tsd_r <- function(x, d = 4) if (is.null(x) || length(x) == 0 || is.na(x)) NULL else round(x, d)

# One measure (share or contest) for every defence in one zone.
# counts: k (zone attempts for share, zone makes for contest), n (all attempts,
# or zone attempts), prior (league share or accuracy), sample (shots faced, the
# tier unit). Hidden values are published as null.
tsd_measure <- function(k, n, prior, sample, mins, key, defensive) {
  eb <- tsd_eb_rate(k, n, prior)
  tiers <- vapply(sample, tsd_tier, "", mins = mins)
  diff <- eb$shrunk - prior
  pool <- tiers == "ranked"
  pct <- rep(NA_real_, length(k)); z <- rep(NA_real_, length(k))
  pct[pool] <- tsd_percentile(diff[pool]); z[pool] <- tsd_z(diff[pool])
  lapply(seq_along(k), function(i) {
    shown <- tiers[i] != "hidden"
    ag <- tsd_agreement(defensive, key, sample[i])
    list(
      key = key, tier = tiers[i],
      value = if (shown) .tsd_r(diff[i]) else NULL,
      raw = if (shown) .tsd_r(eb$raw[i] - prior) else NULL,
      team_rate = if (shown) .tsd_r(eb$shrunk[i]) else NULL,
      league_rate = .tsd_r(prior),
      interval_lo = if (shown) .tsd_r(eb$lo[i] - prior) else NULL,
      interval_hi = if (shown) .tsd_r(eb$hi[i] - prior) else NULL,
      se = if (shown) .tsd_r(eb$se[i], 5) else NULL,
      percentile = if (tiers[i] == "ranked") .tsd_r(pct[i], 1) else NULL,
      z_league = if (tiers[i] == "ranked") .tsd_r(z[i], 3) else NULL,
      attempts = as.integer(n[i]),
      minimums = list(early_read = mins$early_read, ranked = mins$ranked),
      agreement = ag,
      hold = NULL)
  })
}

# Withholds a list of measures: tier hidden, every derived value null, `hold` set.
# The league rate, sample and minimums stay (they are not about this defence's
# number); RS-1's agreement goes, because it is the figure in question.
tsd_hold <- function(measures, reason) {
  lapply(measures, function(m) {
    m$tier <- "hidden"
    for (f in c("value", "raw", "team_rate", "interval_lo", "interval_hi", "se",
                "percentile", "z_league", "agreement")) m[f] <- list(NULL)
    m$hold <- reason
    m
  })
}

# The combined 3-point share (corner + above the break). RS-1 measured the two
# zones separately and has no combined minimum, so the PROPOSED tier is the lower
# of the two zones' tiers (owner decision).
tsd_lower_tier <- function(a, b) TSD_TIERS[max(match(a, TSD_TIERS), match(b, TSD_TIERS))]

# All measures for all defences. counts: tsd_team_counts(); league: tsd_league().
tsd_build <- function(counts, league, defensive, holds = TSD_HOLDS) {
  mins <- tsd_minimums(defensive)
  per_zone <- list()
  for (z in TSD_ZONES) {
    kd <- paste0("det_team_", z); kc <- paste0("con_team_", z)
    per_zone[[z]] <- list(
      share = tsd_measure(counts[[paste0("att_", z)]], counts$att_all, league[[z]]$share, counts$att_all,
                          mins[[kd]], kd, defensive),
      contest = tsd_measure(counts[[paste0("made_", z)]], counts[[paste0("att_", z)]], league[[z]]$accuracy,
                            counts$att_all, mins[[kc]], kc, defensive))
    for (kind in names(holds)) if (z %in% names(holds[[kind]])) {
      per_zone[[z]][[kind]] <- tsd_hold(per_zone[[z]][[kind]], holds[[kind]][[z]])
    }
  }
  # Combined 3-point share for the scatter's y axis.
  k3 <- counts$att_corner_3 + counts$att_above_break_3
  lg3 <- league$corner_3$share + league$above_break_3$share
  eb3 <- tsd_eb_rate(k3, counts$att_all, lg3)
  three <- lapply(seq_len(nrow(counts)), function(i) {
    t <- tsd_lower_tier(per_zone$corner_3$share[[i]]$tier, per_zone$above_break_3$share[[i]]$tier)
    shown <- t != "hidden"
    list(key = "det_team_three_combined", tier = t, tier_rule = "proposed: lower of the corner 3 and above-the-break 3 tiers",
         value = if (shown) .tsd_r(eb3$shrunk[i] - lg3) else NULL,
         interval_lo = if (shown) .tsd_r(eb3$lo[i] - lg3) else NULL,
         interval_hi = if (shown) .tsd_r(eb3$hi[i] - lg3) else NULL,
         league_rate = .tsd_r(lg3), attempts = as.integer(counts$att_all[i]))
  })
  list(per_zone = per_zone, three = three, minimums = mins)
}

# Tier counts by zone and measure: list(<zone> = list(share = c(ranked=, early_read=, hidden=), contest = ...)).
tsd_tier_counts <- function(built) {
  cnt <- function(ms) {
    t <- vapply(ms, `[[`, "", "tier")
    stats::setNames(as.list(vapply(TSD_TIERS, function(x) sum(t == x), integer(1))), TSD_TIERS)
  }
  out <- lapply(built$per_zone, function(pz) list(share = cnt(pz$share), contest = cnt(pz$contest)))
  out$three_point_combined <- list(share = cnt(built$three))
  out
}

# The two ideas from the issue, tested at team level across defences whose two
# shifts are both shown (early read or ranked).
#   Idea 1 (rim protection pushes shots outward): a defence whose opponents take
#     fewer of their shots at the rim sees more of them from three -> r(rim, 3) < 0.
#   Idea 2 (perimeter defence pushes shooters into the mid-range): a defence whose
#     opponents take fewer threes sees more mid-range shots -> r(3, mid) < 0.
# Shares sum to 1, so some negative association is built in; the page says so.
tsd_hypothesis_test <- function(built, teams) {
  val <- function(ms) vapply(ms, function(m) if (is.null(m$value)) NA_real_ else m$value, numeric(1))
  rim <- val(built$per_zone$rim$share); three <- val(built$three); mid <- val(built$per_zone$mid_range$share)
  ct <- function(r) list(n = r$n, r = .tsd_r(r$r, 3), interval_lo = .tsd_r(r$lo, 3), interval_hi = .tsd_r(r$hi, 3))
  q <- is.finite(rim) & is.finite(three)
  list(
    idea_rim_pushes_out = c(list(x = "rim share shift", y = "3-point share shift", predicted_sign = "negative"),
                            ct(tsd_cor_test(rim, three))),
    idea_perimeter_pushes_mid = c(list(x = "3-point share shift", y = "mid-range share shift", predicted_sign = "negative"),
                                  ct(tsd_cor_test(three, mid))),
    quadrants = list(
      fewer_rim_more_three = sum(q & rim < 0 & three > 0), fewer_rim_fewer_three = sum(q & rim < 0 & three < 0),
      more_rim_more_three = sum(q & rim > 0 & three > 0), more_rim_fewer_three = sum(q & rim > 0 & three < 0)),
    teams_in_test = teams[q])
}
