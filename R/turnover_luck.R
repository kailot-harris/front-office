# ==============================================================================
# R/turnover_luck.R - functions for the turnover luck study (NFL_analytics#527).
# Rules: docs/research/turnover_luck_rules.md/.json. Research only: no production script sources
# this file. The forecast part needs R/neutral_home_term.R (forecasts) and dplyr.
# ==============================================================================

TL_CLASSES <- c("pass", "run", "other", "defence")   # rules key definitions.classes
TL_LOOKBACK <- 3L                                    # rules key forecast.constants: seasons S-3 to S-1
TL_VERSIONS <- c("recovery", "fumbles", "interceptions", "turnovers")   # rules key forecast.versions

# ---- plays ---------------------------------------------------------------------------------------
# One row per play with the study's own fields. `now` maps old team codes to today's.
tl_plays <- function(p, now = identity) {
  need <- c("game_id", "play_id", "season", "season_type", "play_type", "posteam", "defteam", "interception", "fumble", "fumble_forced",
            "fumble_out_of_bounds", "fumble_lost", "fumbled_1_team", "pass_attempt", "sack", "epa")
  if (length(setdiff(need, names(p)))) stop("the plays lack: ", paste(setdiff(need, names(p)), collapse = ", "))
  if (anyDuplicated(p[c("game_id", "play_id")])) stop("a play is listed twice")
  one <- function(x) x %in% 1
  team <- function(x) ifelse(is.na(x) | x == "", NA, now(as.character(x)))
  q <- data.frame(p[c("game_id", "play_id", "season", "season_type", "epa")], pos = team(p$posteam), def = team(p$defteam),
                  int = one(p$interception), thrown = one(p$pass_attempt) & !one(p$sack), fumble = one(p$fumble), forced = one(p$fumble) & one(p$fumble_forced),
                  lost = one(p$fumble_lost), loose = one(p$fumble) & !one(p$fumble_out_of_bounds))
  event <- q$int | q$fumble | q$lost
  if (any(q$lost & !q$fumble)) stop("a lost fumble is not marked as a fumble")
  if (anyNA(q$pos[event]) || anyNA(q$def[event])) stop("a turnover play has no team")
  if (any(q$int & !q$thrown)) stop("an interception is not marked as a pass thrown")
  q$fumbler <- ifelse(q$fumble, team(p$fumbled_1_team), NA)
  if (anyNA(q$fumbler[q$fumble]) || any(q$fumbler[q$fumble] != q$pos[q$fumble] & q$fumbler[q$fumble] != q$def[q$fumble])) stop("a fumble has no fumbling team in the game")
  q$other <- ifelse(q$fumbler == q$pos, q$def, q$pos)
  q$kind <- ifelse(!q$fumble, NA, ifelse(q$fumbler == q$def, "defence", ifelse(p$play_type %in% c("pass", "run"), p$play_type, "other")))
  q
}

# League rate at which each kind of loose ball is lost, one value per class.
tl_loss_rate <- function(q) {
  k <- q$loose; r <- tapply(q$lost[k], factor(q$kind[k], TL_CLASSES), mean)
  if (anyNA(r)) stop("a kind of loose ball never happened")
  r
}

# ---- team-games -----------------------------------------------------------------------------------
# Counts for both teams of every game, regular season. `games`: game_id, season, gameday, home_team,
# away_team, home_score, away_score with today's team codes.
tl_team_games <- function(q, games) {
  q <- q[q$season_type == "REG", ]
  g <- games[games$game_id %in% q$game_id, ]
  if (!setequal(g$game_id, q$game_id) || anyDuplicated(g$game_id)) stop("the plays and the schedule hold different games")
  if (anyNA(g$home_score) || anyNA(g$away_score)) stop("a game has no score")
  t <- rbind(data.frame(g[c("game_id", "season", "gameday")], team = g$home_team, opponent = g$away_team, points = g$home_score - g$away_score),
             data.frame(g[c("game_id", "season", "gameday")], team = g$away_team, opponent = g$home_team, points = g$away_score - g$home_score))
  key <- paste(t$game_id, t$team)
  on <- function(k, team, value = 1) { v <- rep(value, length.out = nrow(q))[k]; if (!any(k)) return(rep(0, nrow(t)))
    x <- rowsum(v, paste(q$game_id[k], team[k])); if (!all(rownames(x) %in% key)) stop("a play belongs to a team that is not in the game")
    i <- match(key, rownames(x)); ifelse(is.na(i), 0, x[i, 1]) }
  t$int_thrown <- on(q$int, q$pos); t$int_caught <- on(q$int, q$def)
  t$passes <- on(q$thrown & !is.na(q$pos), q$pos); t$passes_faced <- on(q$thrown & !is.na(q$def), q$def)
  t$own_fumbles <- on(q$fumble, q$fumbler); t$forced <- on(q$forced, q$other)
  t$fumbles_lost <- on(q$lost, q$fumbler); t$fumbles_taken <- on(q$lost, q$other)
  t$loose_own <- on(q$loose, q$fumbler); t$loose_opp <- on(q$loose, q$other)
  t$kept <- on(q$loose & !q$lost, q$fumbler); t$won <- on(q$loose & q$lost, q$other)
  rate <- vapply(split(q, q$season), tl_loss_rate, setNames(numeric(4), TL_CLASSES))
  z <- rep(NA_real_, nrow(q)); k <- q$loose; z[k] <- rate[cbind(match(q$kind[k], TL_CLASSES), match(q$season[k], colnames(rate)))]
  t$kept_expected <- on(k, q$fumbler, 1 - z); t$won_expected <- on(k, q$other, z)
  t$own_noise <- on(k, q$fumbler, z * (1 - z)); t$opp_noise <- on(k, q$other, z * (1 - z))
  t <- t[order(t$season, t$team, t$gameday, t$game_id), ]
  t$unit <- paste(t$season, t$team)
  t$k <- ave(seq_len(nrow(t)), t$unit, FUN = seq_along)
  rownames(t) <- NULL
  t
}

# Each measure as sums: value = sum(num) / sum(den). `expect` is what the season's league rate gives;
# `noise` is the binomial variance of num for shares and rates, NA for per-game counts.
tl_measures <- function(t) {
  season_rate <- function(num, den) ave(num, t$season, FUN = sum) / ave(den, t$season, FUN = sum)
  game <- function(x) { one <- rep(1, nrow(t)); list(num = x, den = one, expect = season_rate(x, one), noise = NULL) }
  rate <- function(x, d) { p <- season_rate(x, d); list(num = 100 * x, den = d, expect = 100 * p * d, noise = 1e4 * p * (1 - p) * d) }
  share <- function(x, d, e, v) list(num = x, den = d, expect = e, noise = v)
  with(t, list(
    margin = game(int_caught + fumbles_taken - int_thrown - fumbles_lost), takeaways = game(int_caught + fumbles_taken), giveaways = game(int_thrown + fumbles_lost),
    int_thrown = game(int_thrown), int_caught = game(int_caught), own_fumbles = game(own_fumbles), forced = game(forced),
    fumbles_lost = game(fumbles_lost), fumbles_taken = game(fumbles_taken),
    int_thrown_rate = rate(int_thrown, passes), int_caught_rate = rate(int_caught, passes_faced),
    recovery_share = share(kept + won, loose_own + loose_opp, kept_expected + won_expected, own_noise + opp_noise),
    recovery_own = share(kept, loose_own, kept_expected, own_noise), recovery_opp = share(won, loose_opp, won_expected, opp_noise),
    point_diff = game(points)))
}

# Sum of num (minus expect when adjusted) over den for the rows in `keep`, by unit; NA when den is 0.
tl_value <- function(m, unit, units, keep = TRUE, adjusted = TRUE) {
  k <- rep(keep, length.out = length(unit)); x <- if (adjusted) m$num - m$expect else m$num
  s <- rowsum(cbind(x[k], m$den[k]), unit[k]); i <- match(units, rownames(s)); d <- s[i, 2]
  unname(ifelse(!is.na(d) & d > 0, s[i, 1] / d, NA))
}

# Halves A and B at n games each: odd and even games among the first 2n. Units with fewer games are NA.
tl_halves <- function(m, t, units, n, adjusted = TRUE) {
  enough <- units %in% t$unit[t$k == 2 * n]; cut <- t$k <= 2 * n
  h <- function(odd) { v <- tl_value(m, t$unit, units, cut & (t$k %% 2 == odd), adjusted); v[!enough] <- NA; v }
  list(a = h(1), b = h(0))
}

# ---- intervals ------------------------------------------------------------------------------------
# Whole blocks drawn with replacement: how often each unit appears in each resample.
tl_weights <- function(block, n_boot, seed) {
  set.seed(seed); b <- unique(block); draws <- matrix(sample.int(length(b), length(b) * n_boot, TRUE), ncol = n_boot)
  apply(draws, 2, tabulate, nbins = length(b))[match(block, b), , drop = FALSE]
}
# Pearson r under each column of weights, over the units with both values.
tl_cor <- function(a, b, w = matrix(1, length(a), 1)) {
  force(w); k <- !is.na(a) & !is.na(b); a <- a[k] - mean(a[k]); b <- b[k] - mean(b[k]); w <- w[k, , drop = FALSE]; s <- colSums(w)
  ma <- colSums(w * a) / s; mb <- colSums(w * b) / s
  (colSums(w * a * b) / s - ma * mb) / sqrt((colSums(w * a^2) / s - ma^2) * (colSums(w * b^2) / s - mb^2))
}
tl_q95 <- function(x, level) if (sum(is.finite(x)) < 10) c(NA, NA) else unname(quantile(x[is.finite(x)], c((1 - level) / 2, (1 + level) / 2)))
# First grid point at or above the bar; Inf when none is.
tl_cross <- function(r, grid, bar) apply(r >= bar, 1, function(x) if (any(x, na.rm = TRUE)) grid[which(x)[1]] else Inf)

# Share of the differences between team-seasons that chance alone would give (rules key variance_split).
tl_chance <- function(m, t, units, w = matrix(1, length(units), 1)) {
  v <- tl_value(m, t$unit, units); season <- as.integer(sub(" .*", "", units)); lost_df <- length(unique(season))
  x <- m$num - m$expect
  noise <- if (is.null(m$noise)) { u <- factor(t$unit, units); as.numeric(tapply(x, u, var) / table(u)) } else
    { s <- rowsum(cbind(m$noise, m$den), t$unit); s <- s[match(units, rownames(s)), ]; s[, 1] / s[, 2]^2 }
  n <- colSums(w); mean_v <- colSums(w * v) / n
  between <- (colSums(w * v^2) / n - mean_v^2) * length(units) / (length(units) - lost_df)
  colSums(w * noise) / n / between
}
tl_split_word <- function(lo, hi) if (lo > .5) "mostly chance" else if (hi < .5) "mostly lasting" else "cannot tell"

# A franchise's value in one season and in the next.
tl_pairs <- function(v, units) {
  season <- as.integer(sub(" .*", "", units)); team <- sub("^\\S+ ", "", units)
  j <- match(paste(season + 1L, team), units); k <- !is.na(j) & !is.na(v) & !is.na(v[j])
  data.frame(team = team[k], season = season[k], now = v[k], after = v[j[k]])
}

# ---- forecast versions ------------------------------------------------------------------------------
# League rates and points per event for season S. `q`: rated plays of earlier seasons only, with `cached`
# TRUE where epa is on the scale the ratings use. A later season in `q` stops the run.
tl_constants <- function(q, season) {
  if (!nrow(q) || any(q$season >= season)) stop("constants for ", season, " may use earlier seasons only")
  q <- q[q$season >= season - TL_LOOKBACK, ]
  own_lost <- q$lost & !is.na(q$fumbler) & q$fumbler == q$pos
  e <- if (any(q$cached)) q$cached else rep(TRUE, nrow(q)); gap <- function(a, b) mean(q$epa[e & a]) - mean(q$epa[e & b])
  points <- vapply(TL_CLASSES, function(cl) { k <- q$loose & q$kind %in% cl; gap(k & q$lost, k & !q$lost) }, 0)
  out <- list(seasons = sort(unique(q$season)), points_seasons = sort(unique(q$season[e])), loss_rate = tl_loss_rate(q), recovery_points = points,
              fumble_rate = mean(own_lost), fumble_points = gap(own_lost, !q$int & !q$lost),
              int_rate = mean(q$int[q$thrown]), int_points = gap(q$int, q$thrown & !q$int))
  if (anyNA(unlist(out))) stop("a rate or a points figure for ", season, " is missing")
  out
}

# Points to take off each rated play so that the version's events count at the league rate.
tl_take_off <- function(q, constants, version) {
  if (!version %in% TL_VERSIONS) stop("unknown version ", version)
  own_lost <- q$lost & !is.na(q$fumbler) & q$fumbler == q$pos
  fumbles <- constants$fumble_points * (own_lost - constants$fumble_rate)
  ints <- constants$int_points * ifelse(q$thrown, q$int - constants$int_rate, 0)
  if (version == "fumbles") return(fumbles)
  if (version == "interceptions") return(ints)
  if (version == "turnovers") return(fumbles + ints)
  i <- match(q$kind, TL_CLASSES)
  ifelse(q$loose, constants$recovery_points[i] * (q$lost - constants$loss_rate[i]), 0) |> unname()
}

# Each team-game's mean expected points per play, offence and allowed on defence.
tl_ratings <- function(q, epa) {
  if (length(epa) != nrow(q) || anyNA(epa)) stop("one value per play is needed")
  one <- function(team) rowsum(cbind(epa, 1), paste(q$game_id, team))
  o <- one(q$pos); d <- one(q$def)
  if (!setequal(rownames(o), rownames(d))) stop("a team has plays on one side of a game only")
  d <- d[match(rownames(o), rownames(d)), ]
  data.frame(key = rownames(o), off = unname(o[, 1] / o[, 2]), def = unname(d[, 1] / d[, 2]), off_plays = unname(o[, 2]))
}

# Production's ratings table with its two rating columns rebuilt: the mean of the last `size` games,
# this one included, across seasons (.roll_mean_trailing() in epa_metrics_engine.R).
tl_table <- function(epa, ratings, size) {
  epa <- dplyr::arrange(epa, team, game_date, week)
  i <- match(paste(epa$game_id, epa$team), ratings$key)
  if (anyNA(i)) stop(sum(is.na(i)), " team-game(s) of the ratings table have no plays")
  roll <- function(x) vapply(seq_along(x), function(j) mean(x[max(1L, j - size + 1L):j]), 0)
  for (s in c("off", "def")) {
    column <- c(off = "off_epa_per_play_roll", def = "def_epa_per_play_allowed_roll")[[s]]
    epa[[column]] <- unsplit(lapply(split(ratings[[s]][i], epa$team), roll), epa$team)
  }
  epa
}

# Ratings tables for every version. `q`: rated plays of all seasons; seasons before `first` only feed constants.
tl_tables <- function(q, epa, first, size) {
  seasons <- sort(unique(q$season[q$season >= first])); off <- lapply(TL_VERSIONS, function(v) numeric(nrow(q))); names(off) <- TL_VERSIONS
  constants <- setNames(lapply(seasons, function(s) tl_constants(q[q$season < s, ], s)), seasons)
  for (s in seasons) { k <- q$season == s; for (v in TL_VERSIONS) off[[v]][k] <- tl_take_off(q[k, ], constants[[as.character(s)]], v) }
  k <- q$season >= first
  list(constants = constants, tables = lapply(c(list(production = 0 * q$epa), off), function(x) tl_table(epa, tl_ratings(q[k, ], (q$epa - x)[k]), size)))
}

# Forecasts of every game for each ratings table, all through nht_forecasts().
tl_forecasts <- function(m, tables, sch, fatigue, starters, seasons) lapply(tables, function(x) nht_forecasts(m, x, sch, fatigue, starters, seasons))

# One row per game: result, blocks, and each version's win chance (p_*), ratings margin (ridge_*) and ratings half (half_*).
tl_games <- function(m, sch, forecasts, starters) {
  a <- forecasts$production; s <- sch[match(a$game_id, sch$game_id), ]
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
    g[[paste0("p_", v)]] <- f$p; g[[paste0("ridge_", v)]] <- f$ridge_margin
    g[[paste0("half_", v)]] <- pnorm((f$ridge_margin + g$qb_shift) / m$NFL_MARGIN_SIGMA)
  }
  if (anyNA(g[setdiff(names(g), "y")])) stop("a rated game has a missing field")
  g
}

# ---- this season's teams ------------------------------------------------------------------------------
# Wins above half the games per point of season point difference.
tl_win_slope <- function(t) {
  s <- rowsum(cbind(points = t$points, half_wins = (t$points > 0) - (t$points < 0)), t$unit)
  sum(s[, 1] * s[, 2] / 2) / sum(s[, 1]^2)
}
