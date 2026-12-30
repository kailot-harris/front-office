# ==============================================================================
# NFL Official Playoff Tiebreaker Procedures
# Path: nfl_tiebreakers.R
#
# Replaces playoff_simulator.R's DELIBERATELY SIMPLIFIED tiebreak (win% -> games_played ->
# alphabetical) with the NFL's real, official multi-step procedure. Sourced by
# playoff_simulator.R; part of the pipeline DAG (stage 7), not a tools/ one-off.
#
# LIVE-VERIFIED PROCEDURE (WebSearch + WebFetch against nfl.com/standings/tie-breaking-
# procedures and espn.com's tiebreaker explainer, 2026-09-17 - re-verify at the start of a
# future season per CLAUDE.md's re-verification discipline; the NFL has changed these rules
# before, e.g. adding conference record and removing the pure coin-toss-first order):
#
# Two clubs, SAME DIVISION (in order):
#   1. Head-to-head        2. Division record        3. Common games
#   4. Conference record   5. Strength of victory     6. Strength of schedule
#   7. Combined rank, points scored/allowed, CONFERENCE teams
#   8. Combined rank, points scored/allowed, ALL teams
#   9. Net points, common games   10. Net points, all games
#   11. Net touchdowns, all games   12. Coin toss
#
# Three+ clubs, SAME DIVISION: identical list; step 1 is the best win percentage in games among
# the tied clubs, NOT a sweep (re-read on nfl.com 2026-12-29, NFL_analytics#540).
#
# Two clubs, WILD CARD (different divisions):
#   1. Head-to-head (if applicable)   2. Conference record   3. Common games (min. 4)
#   4. Strength of victory   5. Strength of schedule
#   6. Combined rank, CONFERENCE teams   7. Combined rank, ALL teams
#   8. Net points, conference games   9. Net points, all games
#   10. Net touchdowns, all games   11. Coin toss
#
# Three+ clubs, WILD CARD: first reduce to one candidate per division (apply the division
# tiebreaker among any same-division clubs in the group, keep only the top finisher active),
# then apply the two-club wild-card list above, except that step 1 becomes a head-to-head sweep:
# it counts only if one club beat every other tied club or lost to every other tied club, and is
# skipped otherwise (re-read on nfl.com 2026-12-29, NFL_analytics#540).
#
# ONE CLUB AT A TIME (re-read on nfl.com 2026-12-29, NFL_analytics#540): only one club advances per
# tie-break. A step that separates the clubs drops all but the best; those still level go back to
# step 1 of the list for their number of clubs, until one is left. That club takes the place, and
# all the others, dropped ones included, start again at step 1 for the next place. For wild cards
# a division's next club enters once the club ahead of it is placed; the order within a division is
# worked out once and kept.
#
# DOCUMENTED SCOPE LIMITATIONS (an honest gap, not a silent omission):
#   - "Net touchdowns in all games" and "coin toss" (the final two of ~12 steps) are NOT
#     implemented. Net touchdowns would require pulling full CACHE_PBP touchdown-play data
#     (a separate, expensive data dependency) for a criterion that is exceedingly rarely the
#     actual deciding factor in real NFL history (every other criterion above it has to tie
#     first, including net points in ALL games - i.e. matching combined season-long point
#     differential exactly). A coin toss is irreducibly random in reality anyway. Both are
#     replaced by a single deterministic alphabetical fallback, matching the prior simplified
#     script's own final tiebreak - this keeps pipeline output reproducible rather than
#     introducing real randomness for a criterion this repo cannot verify happened.
#   - Common games need at least four common OPPONENTS here, in both lists. The league's minimum is
#     four games, and its division list has no minimum.
#   - A step that one of the tied clubs has no figure for (no conference game played yet, say) is
#     skipped. The league's text covers finished seasons only, where this does not come up.
#
# No top-level side effects beyond function definitions - safe to source() from any script.
# ==============================================================================

.pct <- function(w, l, t) {
  g <- w + l + t
  ifelse(g > 0, (w + 0.5 * t) / g, NA_real_)
}

# ------------------------------------------------------------------------------------------
# build_tiebreak_data(): from CACHE_SCHEDULES, CURRENT_SEASON REG games. Returns
# list(game_log, records) - game_log is long-format one-row-per-team-per-game (with division/
# conference game flags), records is one row per NFL_TEAMS team with season win/loss/tie/points
# totals and win_pct (NA for a team with 0 completed games, same convention playoff_simulator.R
# already used).
# ------------------------------------------------------------------------------------------
build_tiebreak_data <- function(sch) {
  completed <- sch |>
    dplyr::filter(season == CURRENT_SEASON, game_type == "REG",
                  !is.na(home_score), !is.na(away_score))

  game_log <- dplyr::bind_rows(
    completed |> dplyr::transmute(team = home_team, opponent = away_team,
                                   own_score = home_score, opp_score = away_score),
    completed |> dplyr::transmute(team = away_team, opponent = home_team,
                                   own_score = away_score, opp_score = home_score)
  ) |>
    dplyr::mutate(
      win  = as.integer(own_score > opp_score),
      loss = as.integer(own_score < opp_score),
      tie  = as.integer(own_score == opp_score),
      team_conf = sub(" .*$", "", NFL_DIVISIONS[team]),
      opp_conf  = sub(" .*$", "", NFL_DIVISIONS[opponent]),
      team_div  = NFL_DIVISIONS[team],
      opp_div   = NFL_DIVISIONS[opponent],
      is_division_game   = team_div == opp_div,
      is_conference_game = team_conf == opp_conf
    )

  totals <- game_log |>
    dplyr::group_by(team) |>
    dplyr::summarise(wins = sum(win), losses = sum(loss), ties = sum(tie),
                      games_played = dplyr::n(),
                      points_for = sum(own_score), points_against = sum(opp_score),
                      .groups = "drop")

  all_teams <- data.frame(team = names(NFL_TEAMS), stringsAsFactors = FALSE)
  records <- all_teams |>
    dplyr::left_join(totals, by = "team") |>
    dplyr::mutate(
      wins = ifelse(is.na(wins), 0L, wins), losses = ifelse(is.na(losses), 0L, losses),
      ties = ifelse(is.na(ties), 0L, ties),
      games_played = ifelse(is.na(games_played), 0L, games_played),
      points_for = ifelse(is.na(points_for), 0, points_for),
      points_against = ifelse(is.na(points_against), 0, points_against),
      win_pct = ifelse(games_played > 0, .pct(wins, losses, ties), NA_real_)
    )

  list(game_log = game_log, records = records)
}

# ------------------------------------------------------------------------------------------
# Criterion functions. Each takes `group` (character vector of >=2 tied team abbreviations,
# all in the same conference) and returns either NULL (criterion not applicable - skip to the
# next one) or a named numeric vector (one value per group member) where HIGHER IS ALWAYS
# BETTER (rank-based criteria are negated so this convention holds everywhere).
# ------------------------------------------------------------------------------------------
.crit_head_to_head <- function(game_log) function(group) {
  sub <- game_log |> dplyr::filter(team %in% group, opponent %in% group)
  if (nrow(sub) == 0) return(NULL)
  rec <- sub |> dplyr::group_by(team) |>
    dplyr::summarise(w = sum(win), l = sum(loss), t = sum(tie), .groups = "drop")
  if (!all(group %in% rec$team)) return(NULL)  # not every member played another member
  vals <- stats::setNames(.pct(rec$w, rec$l, rec$t), rec$team)
  if (length(unique(vals)) <= 1) return(NULL)
  vals[group]
}

# Step 1 for clubs from different divisions. League rule for three or more clubs (nfl.com
# tie-breaking procedures, read 2026-12-29): head-to-head counts only when one club beat each of
# the others (it goes first) or lost to each of the others (it goes last). Otherwise the step is
# skipped, however good a club's partial record is: in 2014 Dallas had beaten Seattle but not met
# Green Bay (NFL_analytics#540). Two clubs compare their record against each other.
.crit_head_to_head_sweep <- function(game_log) function(group) {
  if (length(group) == 2) return(.crit_head_to_head(game_log)(group))
  sub <- game_log |> dplyr::filter(team %in% group, opponent %in% group)
  n_others <- length(group) - 1L
  vals <- vapply(group, function(tm) {
    own <- sub[sub$team == tm, ]
    if (length(unique(own$opponent)) < n_others) return(0)
    if (all(own$win == 1L)) 1 else if (all(own$loss == 1L)) -1 else 0
  }, numeric(1))
  if (all(vals == 0)) return(NULL)
  stats::setNames(vals, group)
}

.crit_division_record <- function(game_log) function(group) {
  sub <- game_log |> dplyr::filter(team %in% group, is_division_game)
  if (nrow(sub) == 0) return(NULL)
  rec <- sub |> dplyr::group_by(team) |>
    dplyr::summarise(w = sum(win), l = sum(loss), t = sum(tie), .groups = "drop")
  full <- stats::setNames(rep(NA_real_, length(group)), group)
  vals <- stats::setNames(.pct(rec$w, rec$l, rec$t), rec$team)
  full[names(vals)] <- vals
  if (length(unique(stats::na.omit(full))) <= 1) return(NULL)
  full
}

.crit_conference_record <- function(game_log) function(group) {
  sub <- game_log |> dplyr::filter(team %in% group, is_conference_game)
  if (nrow(sub) == 0) return(NULL)
  rec <- sub |> dplyr::group_by(team) |>
    dplyr::summarise(w = sum(win), l = sum(loss), t = sum(tie), .groups = "drop")
  full <- stats::setNames(rep(NA_real_, length(group)), group)
  vals <- stats::setNames(.pct(rec$w, rec$l, rec$t), rec$team)
  full[names(vals)] <- vals
  if (length(unique(stats::na.omit(full))) <= 1) return(NULL)
  full
}

# Common-opponent set is a function of exactly which clubs are being compared - computed fresh
# for each candidate group, per the official "common games" definition (opponents ALL tied
# clubs have played, minimum four).
.common_opponents <- function(game_log, group) {
  opp_sets <- lapply(group, function(tm) unique(game_log$opponent[game_log$team == tm]))
  Reduce(intersect, opp_sets)
}

.crit_common_games <- function(game_log) function(group) {
  common_opps <- .common_opponents(game_log, group)
  if (length(common_opps) < 4) return(NULL)
  sub <- game_log |> dplyr::filter(team %in% group, opponent %in% common_opps)
  rec <- sub |> dplyr::group_by(team) |>
    dplyr::summarise(w = sum(win), l = sum(loss), t = sum(tie), .groups = "drop")
  full <- stats::setNames(rep(NA_real_, length(group)), group)
  vals <- stats::setNames(.pct(rec$w, rec$l, rec$t), rec$team)
  full[names(vals)] <- vals
  if (length(unique(stats::na.omit(full))) <= 1) return(NULL)
  full
}

# Strength of victory / schedule: aggregate (not averaged) win-loss-tie record of every
# opponent beaten (SOV) or played (SOS), counted once per game (a division rival played twice
# counts twice), per the official "aggregate of all teams" wording.
.strength <- function(game_log, records, group, victory_only) {
  wlt <- stats::setNames(
    lapply(seq_len(nrow(records)), function(i) records[i, c("wins", "losses", "ties", "games_played")]),
    records$team
  )
  vapply(group, function(tm) {
    rows <- game_log |> dplyr::filter(team == tm)
    if (victory_only) rows <- rows |> dplyr::filter(win == 1)
    if (nrow(rows) == 0) return(NA_real_)
    opp_w <- vapply(rows$opponent, function(o) wlt[[o]]$wins, numeric(1))
    opp_l <- vapply(rows$opponent, function(o) wlt[[o]]$losses, numeric(1))
    opp_t <- vapply(rows$opponent, function(o) wlt[[o]]$ties, numeric(1))
    .pct(sum(opp_w), sum(opp_l), sum(opp_t))
  }, numeric(1)) |> stats::setNames(group)
}

.crit_strength_of_victory <- function(game_log, records) function(group) {
  vals <- .strength(game_log, records, group, victory_only = TRUE)
  if (length(unique(stats::na.omit(vals))) <= 1) return(NULL)
  vals
}
.crit_strength_of_schedule <- function(game_log, records) function(group) {
  vals <- .strength(game_log, records, group, victory_only = FALSE)
  if (length(unique(stats::na.omit(vals))) <= 1) return(NULL)
  vals
}

# Best combined ranking in points scored/allowed - lower rank sum wins, so this returns the
# NEGATIVE rank sum to keep this file's "higher is always better" convention.
.combined_rank <- function(records, scope_teams) {
  sub <- records[records$team %in% scope_teams, ]
  rank_pf <- rank(-sub$points_for, ties.method = "min")
  rank_pa <- rank(sub$points_against, ties.method = "min")
  stats::setNames(-(rank_pf + rank_pa), sub$team)
}

.crit_combined_rank_conference <- function(records) function(group) {
  conf <- unique(sub(" .*$", "", NFL_DIVISIONS[group]))
  if (length(conf) != 1) return(NULL)  # should not happen - wild-card groups are single-conference
  scope_teams <- names(NFL_DIVISIONS)[sub(" .*$", "", NFL_DIVISIONS) == conf]
  vals <- .combined_rank(records, scope_teams)[group]
  if (length(unique(vals)) <= 1) return(NULL)
  vals
}
.crit_combined_rank_all <- function(records) function(group) {
  vals <- .combined_rank(records, names(NFL_DIVISIONS))[group]
  if (length(unique(vals)) <= 1) return(NULL)
  vals
}

.crit_net_points_all <- function(records) function(group) {
  sub <- records[match(group, records$team), ]
  vals <- stats::setNames(sub$points_for - sub$points_against, group)
  if (length(unique(vals)) <= 1) return(NULL)
  vals
}
.crit_net_points_conference <- function(game_log) function(group) {
  sub <- game_log |> dplyr::filter(team %in% group, is_conference_game) |>
    dplyr::group_by(team) |> dplyr::summarise(pf = sum(own_score), pa = sum(opp_score), .groups = "drop")
  full <- stats::setNames(rep(NA_real_, length(group)), group)
  vals <- stats::setNames(sub$pf - sub$pa, sub$team)
  full[names(vals)] <- vals
  if (length(unique(stats::na.omit(full))) <= 1) return(NULL)
  full
}
.crit_net_points_common <- function(game_log) function(group) {
  common_opps <- .common_opponents(game_log, group)
  if (length(common_opps) < 4) return(NULL)
  sub <- game_log |> dplyr::filter(team %in% group, opponent %in% common_opps) |>
    dplyr::group_by(team) |> dplyr::summarise(pf = sum(own_score), pa = sum(opp_score), .groups = "drop")
  full <- stats::setNames(rep(NA_real_, length(group)), group)
  vals <- stats::setNames(sub$pf - sub$pa, sub$team)
  full[names(vals)] <- vals
  if (length(unique(stats::na.omit(full))) <= 1) return(NULL)
  full
}

# ------------------------------------------------------------------------------------------
# .advance_one(): the one club of `group` (tied team abbreviations, already equal win_pct) that wins
# the tie-break. `criteria` = criterion functions in the official order. The first one that separates
# the clubs keeps only the best; if several are still level they start again at criteria[[1]]. Falls
# back to the first club in alphabetical order if no criterion separates them (standing in for net
# touchdowns/coin toss - see header).
# ------------------------------------------------------------------------------------------
.advance_one <- function(group, criteria) {
  while (length(group) > 1) {
    best <- group
    for (crit in criteria) {
      vals <- crit(group)
      if (is.null(vals) || anyNA(vals)) next  # cannot compare all the clubs
      best <- names(vals)[vals == max(vals)]
      if (length(best) < length(group)) break
    }
    if (length(best) == length(group)) return(sort(group)[1])
    group <- best
  }
  group
}

# ------------------------------------------------------------------------------------------
# resolve_division_ties() / resolve_wildcard_ties(): the two public entry points. Both return
# `group` reordered best-to-worst. `game_log`/`records` come from build_tiebreak_data().
# ------------------------------------------------------------------------------------------
resolve_division_ties <- function(group, game_log, records) {
  if (length(group) <= 1) return(group)
  criteria <- list(
    .crit_head_to_head(game_log),
    .crit_division_record(game_log),
    .crit_common_games(game_log),
    .crit_conference_record(game_log),
    .crit_strength_of_victory(game_log, records),
    .crit_strength_of_schedule(game_log, records),
    .crit_combined_rank_conference(records),
    .crit_combined_rank_all(records),
    .crit_net_points_common(game_log),
    .crit_net_points_all(records)
  )
  ordered <- character(0)
  while (length(group) > 0) {
    ordered <- c(ordered, .advance_one(group, criteria))
    group <- setdiff(group, ordered)
  }
  ordered
}

resolve_wildcard_ties <- function(group, game_log, records) {
  if (length(group) <= 1) return(group)

  # One queue per division, best club first. Only the front of each queue is compared.
  queues <- lapply(split(group, NFL_DIVISIONS[group]), resolve_division_ties, game_log, records)

  criteria <- list(
    .crit_head_to_head_sweep(game_log),
    .crit_conference_record(game_log),
    .crit_common_games(game_log),
    .crit_strength_of_victory(game_log, records),
    .crit_strength_of_schedule(game_log, records),
    .crit_combined_rank_conference(records),
    .crit_combined_rank_all(records),
    .crit_net_points_conference(game_log),
    .crit_net_points_all(records)
  )
  ordered <- character(0)
  while (length(queues) > 0) {
    fronts <- vapply(queues, `[`, character(1), 1L, USE.NAMES = FALSE)
    placed <- .advance_one(fronts, criteria)
    ordered <- c(ordered, placed)
    queues <- Filter(length, lapply(queues, setdiff, placed))
  }
  ordered
}

# ------------------------------------------------------------------------------------------
# order_by_record(): given a data.frame with columns team/win_pct (and any others), returns it
# reordered best-to-worst - grouping by win_pct (NA last, treated as its own worst tier,
# alphabetical within it) and calling `tiebreak_fn` on any tier with more than one team.
# ------------------------------------------------------------------------------------------
order_by_record <- function(df, tiebreak_fn, game_log, records) {
  if (nrow(df) == 0) return(df)
  na_rows <- df[is.na(df$win_pct), , drop = FALSE]
  ranked_rows <- df[!is.na(df$win_pct), , drop = FALSE]

  pct_tiers <- sort(unique(ranked_rows$win_pct), decreasing = TRUE)
  ordered_teams <- unlist(lapply(pct_tiers, function(p) {
    tier <- ranked_rows$team[ranked_rows$win_pct == p]
    if (length(tier) > 1) tiebreak_fn(tier, game_log, records) else tier
  }), use.names = FALSE)

  na_teams <- sort(na_rows$team)
  all_ordered <- c(ordered_teams, na_teams)
  df[match(all_ordered, df$team), , drop = FALSE]
}
