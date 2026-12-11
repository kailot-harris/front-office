# ==============================================================================
# R/season_schedule.R - the 82-game schedule season_simulator.R simulates, and the
# conservation rule every simulated season must satisfy. Tested by
# tests/test_season_schedule.R.
#
# CONSERVATION. Every NBA regular-season game that counts in the standings has
# exactly one winner, and each of the 30 teams plays 82 of them, so every
# simulated season has 30 x 82 / 2 = 1,230 wins in it: no more, no fewer. The
# web contract test (web/tests/contracts/invariants.test.ts, "zero-sum schedule
# conservation") checks the published sum of projected wins against 1,230, and
# the publish gate's assertion G runs it.
#
# WHY THIS FILE EXISTS (2026-12-09). ESPN listed the NBA Cup championship
# (SA vs BOS, Fri Dec 11, game 401909456, type "CC") as a regular-season game
# (season_type 2). The simulator read every season_type 2 row as part of the
# 82-game season, so SAS and BOS were each simulated over 83 games and the
# league total was 1,231. The 09:00 run's gate correctly failed G with
# "sum(proj_wins)=1231" and nothing was published. NBA_analytics#452 then kept
# only standard (type "STD") games, which fixed that one game. What it did not
# fix is that nothing in R noticed: simulate_unscheduled_games() clamps a team's
# open slots at zero, so a team listed over 82 was simulated over its full list
# and the extra wins reached the payload with no warning; the first thing to
# notice was the web test, 20 minutes later, after every other stage had run.
#
# So the rule is now enforced where the schedule is read:
#   * a team listed for MORE than 82 standings games is a hard error that names
#     the teams and the games between them (a non-standings game slipping past
#     the type filter, or one game listed twice under two game ids);
#   * a team listed for FEWER is fine: the NBA Cup leaves knockout games
#     unassigned, and simulate_unscheduled_games() plays them in matched pairs;
#   * every simulated season's league total must be exactly 1,230 wins
#     (assert_season_wins_conserved()).
# ==============================================================================

SEASON_GAMES_PER_TEAM <- 82L

# Total wins in one season for n_teams teams.
season_total_wins <- function(n_teams, games_per_team = SEASON_GAMES_PER_TEAM) {
  as.integer(n_teams * games_per_team / 2L)
}

# Keep the rows that count in the standings: regular season (season_type 2) and
# standard games. Type "CC" (NBA Cup championship) is a regular-season game that
# does not count in the standings; a missing type is kept (older caches).
season_standings_games <- function(rs) {
  rs <- as.data.frame(rs, stringsAsFactors = FALSE)
  if ("season_type" %in% names(rs)) rs <- rs[rs$season_type %in% 2L, , drop = FALSE]
  if ("type_abbreviation" %in% names(rs)) {
    rs <- rs[is.na(rs$type_abbreviation) | rs$type_abbreviation == "STD", , drop = FALSE]
  }
  rs[!duplicated(rs$game_id), , drop = FALSE]
}

# Build the simulator's schedule from the cached ESPN schedule.
#   rs         : cache/matchups_schedule_<season>.rds contents
#   team_abbrs : the simulator's team order (NBA_TEAMS$team)
#   normalize  : function mapping one ESPN abbreviation to the simulator's
# Returns list(schedule, per_team, status, message):
#   status "ok"         - schedule is a data.frame (home, away, completed, home_won)
#   status "incomplete" - too few games listed to trust (caller falls back)
# Stops when any team is listed for more than games_per_team standings games.
build_season_schedule <- function(rs, team_abbrs, normalize = identity,
                                  games_per_team = SEASON_GAMES_PER_TEAM) {
  n_teams <- length(team_abbrs)
  rs <- season_standings_games(rs)
  h_abbr <- vapply(as.character(rs$home_abbreviation), normalize, character(1), USE.NAMES = FALSE)
  a_abbr <- vapply(as.character(rs$away_abbreviation), normalize, character(1), USE.NAMES = FALSE)
  real_df <- data.frame(
    game_id = as.character(rs$game_id),
    home = match(h_abbr, team_abbrs),
    away = match(a_abbr, team_abbrs),
    completed = as.logical(rs$status_type_completed) %in% TRUE,
    home_score = suppressWarnings(as.numeric(rs$home_score)),
    away_score = suppressWarnings(as.numeric(rs$away_score)),
    stringsAsFactors = FALSE
  )
  # Unassigned games (TBD opponents) do not map to a team and are left to
  # simulate_unscheduled_games().
  real_df <- real_df[!is.na(real_df$home) & !is.na(real_df$away), , drop = FALSE]
  real_df$completed <- real_df$completed & !is.na(real_df$home_score) & !is.na(real_df$away_score)
  real_df$home_won  <- ifelse(real_df$completed, real_df$home_score > real_df$away_score, NA)

  per_team <- as.integer(table(factor(c(real_df$home, real_df$away), levels = seq_len(n_teams))))
  names(per_team) <- team_abbrs

  over <- which(per_team > games_per_team)
  if (length(over)) {
    pair <- real_df[real_df$home %in% over & real_df$away %in% over, , drop = FALSE]
    stop(sprintf(paste0(
      "season schedule: %s listed for more than %d standings games (%s). ",
      "A team's season is %d games; a non-standings game (e.g. the NBA Cup final) ",
      "or one game listed under two game ids would put %d wins into the league total ",
      "instead of %d. Games between those teams: %s"),
      paste(team_abbrs[over], collapse = ", "), games_per_team,
      paste(sprintf("%s=%d", team_abbrs[over], per_team[over]), collapse = ", "),
      games_per_team,
      nrow(real_df) + sum(pmax(games_per_team - per_team, 0L)) %/% 2L,
      season_total_wins(n_teams, games_per_team),
      if (nrow(pair)) paste(sprintf("%s %s@%s", pair$game_id, team_abbrs[pair$away], team_abbrs[pair$home]),
                            collapse = "; ") else "<none>"),
      call. = FALSE)
  }

  # Accept only a nearly full schedule (the NBA Cup can leave a team at 80-82).
  if (nrow(real_df) < 1200L * n_teams / 30L || any(per_team < games_per_team - 2L)) {
    return(list(schedule = NULL, per_team = per_team, status = "incomplete",
                message = sprintf("Real schedule incomplete (%d games, min %d per team)",
                                  nrow(real_df), min(per_team))))
  }
  list(schedule = real_df[, c("home", "away", "completed", "home_won")],
       per_team = per_team, status = "ok", message = NULL)
}

# Games not yet on the schedule. The NBA Cup leaves games unassigned: two per team
# until its group stage ends, then one for each knockout-round team until the
# bracket is set. Those games are between teams that are short of 82, so each
# simulated season pairs the short teams' open games at random and plays them at a
# neutral site with both teams' ratings: every win has a matching loss and the
# league total stays at 1,230. Playing them against an average opponent instead
# added wins with no matching losses; once only the knockout teams (the Cup's
# stronger teams) were short, the league total ran about 0.3 to 0.6 wins high.
# The open slots always pair up: 30 x 82 is even and each listed game fills two
# slots, so with no team over 82 (build_season_schedule() stops on that) the
# number of open slots is even. An odd count means the listing is broken.
# Returns an n_teams x n_sims integer matrix of wins from those games.
simulate_unscheduled_games <- function(ratings, n_sims, listed, margin_sigma,
                                       games_per_team = SEASON_GAMES_PER_TEAM) {
  n_teams <- length(listed)
  extra <- matrix(0L, nrow = n_teams, ncol = n_sims)
  listed <- as.integer(listed)
  if (any(listed > games_per_team)) {
    stop(sprintf("simulate_unscheduled_games: team(s) %s listed for more than %d games.",
                 paste(which(listed > games_per_team), collapse = ", "), games_per_team), call. = FALSE)
  }
  n_missing <- games_per_team - listed
  slots <- rep(seq_len(n_teams), n_missing)
  if (!length(slots)) return(extra)
  if (length(slots) %% 2L == 1L) {
    stop(sprintf("simulate_unscheduled_games: %d open slots cannot be paired into games.",
                 length(slots)), call. = FALSE)
  }
  n_pairs <- length(slots) %/% 2L
  for (s in seq_len(n_sims)) {
    perm <- slots[sample(length(slots))]
    a <- perm[seq(1L, 2L * n_pairs, by = 2L)]
    b <- perm[seq(2L, 2L * n_pairs, by = 2L)]
    a_won <- runif(n_pairs) < pnorm((ratings[a] - ratings[b]) / margin_sigma)
    winners <- ifelse(a_won, a, b)
    extra[, s] <- extra[, s] + tabulate(winners, nbins = n_teams)
  }
  extra
}

# Every simulated season must hold exactly n_teams x 82 / 2 wins. Stops naming
# the first offending seasons; returns TRUE invisibly otherwise.
assert_season_wins_conserved <- function(wins_matrix, label = "simulation",
                                         games_per_team = SEASON_GAMES_PER_TEAM) {
  expected <- season_total_wins(nrow(wins_matrix), games_per_team)
  totals <- colSums(wins_matrix)
  bad <- which(totals != expected)
  if (length(bad)) {
    stop(sprintf("%s: %d of %d simulated seasons do not hold %d wins (e.g. season %d has %d).",
                 label, length(bad), length(totals), expected, bad[1], totals[bad[1]]), call. = FALSE)
  }
  invisible(TRUE)
}
