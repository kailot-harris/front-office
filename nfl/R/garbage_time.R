# ==============================================================================
# R/garbage_time.R - functions for the study of lopsided late plays in the ratings
# (NFL_analytics#528). Rules: docs/research/garbage_time_rules.md/.json. Research only: no
# production script sources this file. Needs R/neutral_home_term.R (forecasts) and dplyr.
#
# A lopsided late play is read from the quarter and the score before the play, in the game the play
# belongs to. Ratings use earlier games only, so nothing from the forecast game is involved.
# ==============================================================================

# The plays the ratings are built from: epa_metrics_engine.R's own filter.
gt_rating_plays <- function(pbp) {
  need <- c("game_id", "season", "week", "game_date", "posteam", "defteam", "qtr", "score_differential", "epa")
  if (length(setdiff(need, names(pbp)))) stop("the plays lack: ", paste(setdiff(need, names(pbp)), collapse = ", "))
  p <- pbp[!is.na(pbp$posteam) & !is.na(pbp$defteam) & !is.na(pbp$epa), need]
  # A game's opening marker row can carry points but no score. In the first quarter that never matters.
  if (anyNA(p$qtr) || anyNA(p$score_differential[p$qtr > 1])) stop("a rated play has no quarter, or no score after the first quarter")
  p
}

# TRUE = quarter `qtr_min` or later (overtime counts) with a margin above `margin_over`, either way.
gt_late <- function(plays, qtr_min, margin_over) plays$qtr >= qtr_min & abs(plays$score_differential) > margin_over

# Each team-game's mean expected points added per play, on offence and allowed on defence, with
# `weight` on the flagged plays (0 = left out, 1 = production). NA when no weight is left.
gt_team_games <- function(plays, late, weight) {
  if (length(late) != nrow(plays) || anyNA(late)) stop("one flag per play is needed")
  w <- ifelse(late, weight, 1)
  one <- function(team) {
    x <- rowsum(cbind(epa = w * plays$epa, w = w, plays = 1, late = late), paste(plays$game_id, team))
    list(key = rownames(x), mean = unname(ifelse(x[, "w"] > 0, x[, "epa"] / x[, "w"], NA)), plays = unname(x[, "plays"]), late = unname(x[, "late"]))
  }
  off <- one(plays$posteam); def <- one(plays$defteam)
  if (!setequal(off$key, def$key)) stop("a team has plays on one side of a game only")
  i <- match(off$key, def$key)
  part <- strsplit(off$key, " ", fixed = TRUE)
  data.frame(game_id = vapply(part, `[`, "", 1), team = vapply(part, `[`, "", 2),
             off = off$mean, def = def$mean[i], off_plays = off$plays, def_plays = def$plays[i], off_late = off$late, def_late = def$late[i])
}

# Production's trailing mean (.roll_mean_trailing() in epa_metrics_engine.R): the last `size` games,
# this one included, across seasons.
gt_roll <- function(x, size) vapply(seq_along(x), function(i) mean(x[max(1L, i - size + 1L):i], na.rm = TRUE), 0)

# Production's ratings table with only its two rating columns rebuilt from `tg`. `sides` names the
# sides that change: "off", "def" or both. Everything else, the plays-per-game scale included, stays.
gt_table <- function(epa, tg, sides, size) {
  epa <- dplyr::arrange(epa, team, game_date, week)
  i <- match(paste(epa$game_id, epa$team), paste(tg$game_id, tg$team))
  if (anyNA(i)) stop(sum(is.na(i)), " team-game(s) of the ratings table have no plays")
  column <- c(off = "off_epa_per_play_roll", def = "def_epa_per_play_allowed_roll")
  for (s in sides) epa[[column[[s]]]] <- unsplit(lapply(split(tg[[s]][i], epa$team), gt_roll, size = size), epa$team)
  if (anyNA(epa[column])) stop("a team has no rating after a game")
  epa
}

# Forecasts of every game for production and for each variant, all through nht_forecasts().
# A variant is list(definition, weight, sides); a definition is list(qtr_min, margin_over).
gt_forecasts <- function(m, epa, plays, sch, fatigue, starters, seasons, definitions, variants) {
  keep <- c("game_id", "season", "week", "home_team", "away_team", "neutral", "home_raw", "away_raw", "home_prior", "away_prior",
            "home_gp", "away_gp", "ridge_margin", "elo_margin", "margin_forecast", "p")
  run <- function(table) nht_forecasts(m, table, sch, fatigue, starters, seasons)[keep]
  c(list(production = run(epa)), lapply(variants, function(v) {
    d <- definitions[[v$definition]]
    if (is.null(d)) stop("unknown definition ", v$definition)
    run(gt_table(epa, gt_team_games(plays, gt_late(plays, d$qtr_min, d$margin_over), v$weight), v$sides, m$ROLLING_WINDOW_SIZE))
  }))
}

# One row per game: result, blocks, and each version's win chance (p_*) and ratings half (ridge_*).
gt_games <- function(m, sch, forecasts, starters) {
  a <- forecasts$production
  s <- sch[match(a$game_id, sch$game_id), ]
  g <- data.frame(a[c("game_id", "season", "week")], game_type = s$game_type, home_team = a$home_team, away_team = a$away_team,
                  home_score = s$home_score, away_score = s$away_score, neutral = a$neutral, row.names = NULL)
  g$postseason <- g$game_type != "REG"
  g$home_team_season <- paste(g$season, m$current_team_code(g$home_team))
  g$y <- ifelse(g$home_score == g$away_score, NA, as.integer(g$home_score > g$away_score))
  flags <- m$compute_qb_backup_flags(starters)
  backup <- function(team) flags$qb_backup_started[match(paste(g$season, g$week, team), paste(flags$season, flags$week, flags$team))] %in% TRUE
  g$qb_shift <- m$QB_INJURY_RATING_PENALTY_PTS * (backup(g$away_team) - backup(g$home_team))
  g$elo_margin <- a$elo_margin
  for (v in names(forecasts)) {
    f <- forecasts[[v]]
    if (!identical(f$game_id, a$game_id) || !identical(f$elo_margin, a$elo_margin)) stop(v, " rates other games or changes the Elo half")
    g[[paste0("p_", v)]] <- f$p
    g[[paste0("ridge_", v)]] <- f$ridge_margin
    g[[paste0("half_", v)]] <- pnorm((f$ridge_margin + g$qb_shift) / m$NFL_MARGIN_SIGMA)
  }
  if (anyNA(g[setdiff(names(g), "y")])) stop("a rated game has a missing field")
  g
}
