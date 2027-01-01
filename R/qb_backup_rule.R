# Functions for the quarterback-backup rule comparison (NFL_analytics#490). Research only: nothing
# in the pipeline sources this file. Rules: docs/research/qb_backup_rule_rules.md.

QBR_SMALLEST_BRIER <- 0.0002 # qb_backup_rule_rules.json, smallest_difference.brier
QBR_PENALTY_PTS <- 1.6       # config.R, QB_INJURY_RATING_PENALTY_PTS
QBR_BLOCKS <- c("week", "team")

# Home win probability after replacing the logged adjustment (points) with another one.
qbr_prob <- function(margin, logged_step, new_step, sigma) stats::pnorm((margin - logged_step + new_step) / sigma)

# Points added to the home margin; an unknown flag counts as no backup, as in the engine.
qbr_step <- function(home_flag, away_flag, pts = QBR_PENALTY_PTS) {
  pts * ((away_flag %in% TRUE) - (home_flag %in% TRUE))
}

qbr_brier <- function(p, y) (p - y)^2
qbr_logloss <- function(p, y) -(y * log(p) + (1 - y) * log(1 - p))

# The live rule's established starter: most rows as first quarterback over a whole depth-chart file.
qbr_established <- function(dc) {
  q <- dc[dc$pos_abb %in% "QB" & dc$pos_rank %in% 1, ]
  e <- dplyr::count(q, team, gsis_id, sort = TRUE) |>
    dplyr::group_by(team) |> dplyr::slice_head(n = 1) |> dplyr::ungroup()
  stats::setNames(e$gsis_id, e$team)
}

# One row per team and week from the schedules cache's listed starters.
qbr_starter_table <- function(sch) {
  one <- function(side) data.frame(season = sch$season, week = sch$week, game_id = sch$game_id,
    team = sch[[paste0(side, "_team")]], gsis_id = sch[[paste0(side, "_qb_id")]], stringsAsFactors = FALSE)
  rbind(one("home"), one("away"))
}

# Bootstrap weights, one row per game and one column per resample.
# week: weeks drawn with replacement. team: teams drawn with replacement; a game's weight is the product
# of its two teams' draws, so all of a team's games move together.
qbr_weights <- function(g, block, n_boot, teams = sort(unique(c(g$home_team, g$away_team)))) {
  draw <- function(k) stats::rmultinom(n_boot, k, rep(1 / k, k))
  if (block == "week") {
    u <- sort(unique(g$week)); return(draw(length(u))[match(g$week, u), , drop = FALSE])
  }
  if (block != "team") stop("unknown block: ", block)
  d <- draw(length(teams))
  d[match(g$home_team, teams), , drop = FALSE] * d[match(g$away_team, teams), , drop = FALSE]
}
qbr_n_blocks <- function(g, block) if (block == "week") length(unique(g$week)) else length(unique(c(g$home_team, g$away_team)))

qbr_ci <- function(x, w, level = 95) {
  m <- colSums(w * x) / colSums(w)
  a <- (1 - level / 100) / 2
  unname(stats::quantile(m[is.finite(m)], c(a, 1 - a)))
}

# Difference of two group means (in minus out), resampled together.
qbr_ci_groups <- function(x, inside, w, level = 95) {
  m <- colSums(w * x * inside) / colSums(w * inside) - colSums(w * x * !inside) / colSums(w * !inside)
  a <- (1 - level / 100) / 2
  unname(stats::quantile(m[is.finite(m)], c(a, 1 - a)))
}

# Verdict phrase for a list of intervals of (first minus second), lower score better.
qbr_verdict <- function(cis, smallest) {
  s <- vapply(cis, function(ci) if (ci[2] < 0) -1 else if (ci[1] > 0) 1 else 0, 0)
  near <- vapply(cis, function(ci) min(abs(ci)), 0)
  if (all(s == 0)) return("cannot be told apart")
  if (any(s == 0) || length(unique(s)) > 1) return("cannot be told apart (checks disagree)")
  paste0(if (s[1] < 0) "better" else "worse", if (all(near > smallest)) "" else ", by less than the difference that matters")
}
