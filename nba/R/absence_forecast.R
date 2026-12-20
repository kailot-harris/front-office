# ==============================================================================
# R/absence_forecast.R - helpers for the missing-players forecast study
# (NBA_analytics#569). Research only; not sourced by any pipeline stage.
# Tested in tests/test_absence_forecast.R.
#
# Needs R/fourth_quarter.R (fq_clock_secs) and pbp_cache_utils.R
# (pbp_apply_play_order, .pbp_as_character) loaded first for ab_player_games().
#
#   ab_player_games()  season play-by-play -> one row per player per game: team,
#                      seconds on the floor and on-floor plus-minus, from
#                      substitutions and period-start lineups.
#   ab_absence()       per team-game: which regulars did not appear, their summed
#                      minutes share over the team's EARLIER games ("missing
#                      share"), and a value-weighted version. Earlier games only.
#   ab_cluster_boot()  cluster bootstrap of column means (game or date block).
#   ab_week_block()    Monday-start week of a date, the date block.
# ==============================================================================

AB_NEED <- c("game_id", "game_date", "season_type", "period_number", "clock_display_value", "type_text",
             "team_id", "home_team_id", "away_team_id", "home_team_abbrev", "away_team_abbrev",
             "athlete_id_1", "athlete_id_2", "athlete_id_3", "home_score", "away_score", "game_play_number")

# Period length in seconds: 12 minutes in regulation, 5 in overtime.
ab_period_secs <- function(period) ifelse(period <= 4, 720, 300)

# One season of play-by-play -> list(pg = player-game rows, periods = team-period
# starter counts, counts). `keep_games`: game ids to use (those passing the
# game checks of qf_team_games); NULL keeps all regular-season and postseason games.
#
# Rules:
# - A player's team in a game is the team on most rows where he is the first
#   athlete, or the player leaving on a substitution. Ids never seen in those
#   roles are counted (`unmapped_ids`) and dropped.
# - He "appeared" if his id is on any row of the game (any athlete slot).
# - On the floor at the start of a period: his first row in that period is not
#   him entering on a substitution. Entering puts him on, leaving takes him off.
#   A player on the floor for a whole period with no row is missed (the
#   starters count per team-period is returned so this can be measured).
# - Plus-minus: the change in his team's score margin while he is on.
ab_player_games <- function(d, keep_games = NULL, tag = "ABS") {
  d <- as.data.frame(d)
  miss <- setdiff(AB_NEED, names(d))
  if (length(miss)) stop("play-by-play lacks columns: ", paste(miss, collapse = ", "))
  d <- pbp_apply_play_order(d[, AB_NEED], tag = tag)
  for (cl in c("game_id", "team_id", "home_team_id", "away_team_id", "athlete_id_1", "athlete_id_2", "athlete_id_3"))
    d[[cl]] <- .pbp_as_character(d[[cl]])
  d$season_type <- as.integer(d$season_type)
  d <- d[d$season_type %in% c(2L, 3L), , drop = FALSE]
  if (!is.null(keep_games)) d <- d[d$game_id %in% keep_games, , drop = FALSE]
  if (!nrow(d)) stop("no games")
  d <- d[!duplicated(d), , drop = FALSE]
  d <- d[order(d$game_id, d$game_play_number), , drop = FALSE]
  rownames(d) <- NULL
  n <- nrow(d)
  d$type_text <- as.character(d$type_text); d$type_text[is.na(d$type_text)] <- ""
  d$period_number <- as.integer(d$period_number)
  d$clock <- fq_clock_secs(d$clock_display_value)
  counts <- list(rows = n, games = length(unique(d$game_id)), na_clock = sum(is.na(d$clock)),
                 na_period = sum(is.na(d$period_number)))
  if (anyNA(d$period_number)) stop("missing period numbers")
  # rows with no clock take the previous row's clock in the same period
  if (anyNA(d$clock)) {
    gp <- paste(d$game_id, d$period_number)
    for (i in which(is.na(d$clock))) if (i > 1 && gp[i] == gp[i - 1]) d$clock[i] <- d$clock[i - 1]
    d$clock[is.na(d$clock)] <- ab_period_secs(d$period_number[is.na(d$clock)])
  }
  hs <- as.numeric(d$home_score); as_ <- as.numeric(d$away_score)
  margin <- hs - as_                                    # home margin after the row
  newg <- c(TRUE, d$game_id[-1] != d$game_id[-n])
  if (anyNA(margin)) {                                   # carry the last known score forward
    for (i in which(is.na(margin))) margin[i] <- if (newg[i]) 0 else margin[i - 1]
  }
  before <- c(0, margin[-n]); before[newg] <- 0         # home margin before the row
  sub <- d$type_text == "Substitution"
  # player -> team in each game
  r1 <- data.frame(game_id = d$game_id, player = d$athlete_id_1, team_id = d$team_id, stringsAsFactors = FALSE)
  r2 <- data.frame(game_id = d$game_id[sub], player = d$athlete_id_2[sub], team_id = d$team_id[sub], stringsAsFactors = FALSE)
  rr <- rbind(r1, r2)
  rr <- rr[!is.na(rr$player) & !is.na(rr$team_id) & rr$player != "0", ]
  tab <- as.data.frame(table(key = paste(rr$game_id, rr$player), team_id = rr$team_id), stringsAsFactors = FALSE)
  tab <- tab[tab$Freq > 0, ]
  tab <- tab[order(tab$key, -tab$Freq), ]
  tab <- tab[!duplicated(tab$key), ]
  team_of <- setNames(tab$team_id, tab$key)
  # every occurrence: kind in (enter), out (leave), act (any other slot)
  occ <- rbind(
    data.frame(row = seq_len(n), player = d$athlete_id_1, kind = ifelse(sub, "in", "act"), stringsAsFactors = FALSE),
    data.frame(row = seq_len(n), player = d$athlete_id_2, kind = ifelse(sub, "out", "act"), stringsAsFactors = FALSE),
    data.frame(row = seq_len(n), player = d$athlete_id_3, kind = "act", stringsAsFactors = FALSE))
  occ <- occ[!is.na(occ$player) & occ$player != "0", ]
  occ$game_id <- d$game_id[occ$row]
  occ$team_id <- unname(team_of[paste(occ$game_id, occ$player)])
  counts$unmapped_ids <- length(unique(paste(occ$game_id, occ$player)[is.na(occ$team_id)]))
  occ <- occ[!is.na(occ$team_id), ]
  occ$period <- d$period_number[occ$row]
  occ <- occ[order(occ$game_id, occ$period, occ$player, occ$row, match(occ$kind, c("out", "act", "in"))), ]
  pp <- paste(occ$game_id, occ$period, occ$player)
  first <- !duplicated(pp)
  # starters: first row in the period is not entering
  st <- occ[first, c("game_id", "period", "player", "team_id")]
  st$starter <- occ$kind[first] != "in"
  # toggles: substitution rows only, in row order
  tg <- occ[occ$kind %in% c("in", "out"), ]
  tg <- tg[order(tg$game_id, tg$period, tg$player, tg$row), ]
  tg$state <- tg$kind == "in"
  tg$clock <- d$clock[tg$row]
  tg$margin <- margin[tg$row]
  # period start and end: clock and home margin
  gpk <- paste(d$game_id, d$period_number)
  pfirst <- !duplicated(gpk); plast <- !duplicated(gpk, fromLast = TRUE)
  pstart <- setNames(before[pfirst], gpk[pfirst])
  pend <- setNames(margin[plast], gpk[plast])
  plen <- setNames(ab_period_secs(d$period_number[pfirst]), gpk[pfirst])
  # walk each player-period
  st$key <- paste(st$game_id, st$period, st$player)
  tg$key <- paste(tg$game_id, tg$period, tg$player)
  # vectorised walk: each toggle closes the interval since the previous state change
  kp <- match(paste(st$game_id, st$period), names(plen))
  ti <- match(tg$key, st$key)                       # player-period of each toggle (tg is sorted by key, row)
  firstt <- !duplicated(tg$key)
  prev_on <- c(NA, tg$state[-nrow(tg)]); prev_c <- c(NA, tg$clock[-nrow(tg)]); prev_m <- c(NA, tg$margin[-nrow(tg)])
  if (nrow(tg)) {
    prev_on[firstt] <- st$starter[ti[firstt]]
    prev_c[firstt] <- plen[kp[ti[firstt]]]
    prev_m[firstt] <- pstart[kp[ti[firstt]]]
  }
  ds <- ifelse(prev_on, prev_c - tg$clock, 0); dm <- ifelse(prev_on, tg$margin - prev_m, 0)
  secs <- as.numeric(tapply(c(ds, 0), factor(c(ti, NA), levels = seq_len(nrow(st))), sum)); secs[is.na(secs)] <- 0
  pmh <- as.numeric(tapply(c(dm, 0), factor(c(ti, NA), levels = seq_len(nrow(st))), sum)); pmh[is.na(pmh)] <- 0
  # the last state runs to the end of the period
  lastt <- !duplicated(tg$key, fromLast = TRUE)
  end_on <- st$starter; end_c <- unname(plen[kp]); end_m <- unname(pstart[kp])
  end_on[ti[lastt]] <- tg$state[lastt]; end_c[ti[lastt]] <- tg$clock[lastt]; end_m[ti[lastt]] <- tg$margin[lastt]
  secs <- secs + ifelse(end_on, end_c, 0)
  pmh <- pmh + ifelse(end_on, unname(pend[names(plen)[kp]]) - end_m, 0)
  st$secs <- pmax(secs, 0)
  gm <- d[newg, c("game_id", "game_date", "season_type", "home_team_id", "away_team_id", "home_team_abbrev", "away_team_abbrev")]
  rownames(gm) <- gm$game_id
  is_home <- st$team_id == gm[st$game_id, "home_team_id"]
  st$pm <- ifelse(is_home, pmh, -pmh)
  st$team <- ifelse(is_home, gm[st$game_id, "home_team_abbrev"], gm[st$game_id, "away_team_abbrev"])
  counts$player_periods_on_neither_team <- sum(!st$team_id %in% c(gm[st$game_id, "home_team_id"], gm[st$game_id, "away_team_id"]))
  st <- st[st$team_id == gm[st$game_id, "home_team_id"] | st$team_id == gm[st$game_id, "away_team_id"], ]
  periods <- aggregate(starter ~ game_id + period + team, data = st, FUN = sum)
  names(periods)[names(periods) == "starter"] <- "on_at_start"
  key <- paste(st$game_id, st$team, st$player)
  agg <- rowsum(cbind(secs = st$secs, pm = st$pm), key)
  fr <- st[!duplicated(key), c("game_id", "team", "player")]
  pg <- data.frame(game_id = fr$game_id, game_date = as.Date(gm[fr$game_id, "game_date"]),
                   season_type = gm[fr$game_id, "season_type"], team = fr$team, player = fr$player,
                   secs = agg[paste(fr$game_id, fr$team, fr$player), "secs"],
                   pm = agg[paste(fr$game_id, fr$team, fr$player), "pm"], stringsAsFactors = FALSE)
  rownames(pg) <- NULL
  counts$player_games <- nrow(pg)
  list(pg = pg, periods = periods, counts = counts)
}

# Per team-game absences, from earlier games only.
# pg: player-game rows (season, game_id, game_date, team, player, secs, pm) for the
#     players who appeared. tgm: team-games (season, game_id, game_date, team).
# Rules (all from the team's games of the same season on a strictly earlier date):
# - weight w = player's seconds / the team's player-seconds (sums to 1 over players)
# - a "regular" has w >= reg_min; only teams with at least min_prior earlier games
#   have regulars (otherwise the missing share is 0 and `early` is TRUE)
# - a regular is "absent" if he did not appear in this game, unless his most
#   recent appearance before this date was for another team (he has left the roster)
# - value: shrunk on-floor plus-minus per 48 minutes, 2880 * pm / (secs + s0),
#   minus the team's own net per 48 over the same games; value-weighted
#   missing = sum over absent regulars of w * value
# leak = TRUE computes weights and values from the whole season, this game
# included: the deliberately leaking control.
ab_absence <- function(pg, tgm, reg_min = 0.05, min_prior = 3L, s0 = 30000, leak = FALSE) {
  need <- c("season", "game_id", "game_date", "team", "player", "secs", "pm")
  if (length(setdiff(need, names(pg)))) stop("pg lacks: ", paste(setdiff(need, names(pg)), collapse = ", "))
  if (anyNA(pg[, need])) stop("ab_absence: missing values in player-games")
  tgm$key <- paste(tgm$season, tgm$team)
  if (any(duplicated(paste(tgm$key, tgm$game_date)))) stop("a team has two games on one date")
  pg$key <- paste(pg$season, pg$team)
  pg$d <- as.numeric(pg$game_date)
  # each player's appearances in date order, for the "left the roster" rule
  ap <- pg[order(pg$season, pg$player, pg$d), c("season", "player", "team", "d")]
  ap_split <- split(seq_len(nrow(ap)), paste(ap$season, ap$player))
  last_team_before <- function(season, player, date) {
    idx <- ap_split[[paste(season, player)]]
    if (is.null(idx)) return(NA_character_)
    j <- idx[ap$d[idx] < date]
    if (!length(j)) NA_character_ else ap$team[j[length(j)]]
  }
  out <- vector("list", length(unique(tgm$key)))
  absent_rows <- list()
  i_out <- 0L
  for (k in unique(tgm$key)) {
    tt <- tgm[tgm$key == k, ]
    tt <- tt[order(tt$game_date), ]
    pp <- pg[pg$key == k, ]
    players <- sort(unique(pp$player))
    G <- nrow(tt); P <- length(players)
    S <- matrix(0, G, P, dimnames = list(tt$game_id, players)); M <- S; A <- S
    if (P > 0) {
      ix <- cbind(match(pp$game_id, tt$game_id), match(pp$player, players))
      okx <- !is.na(ix[, 1])
      S[ix[okx, , drop = FALSE]] <- pp$secs[okx]; M[ix[okx, , drop = FALSE]] <- pp$pm[okx]; A[ix[okx, , drop = FALSE]] <- 1
    }
    if (leak) {
      PS <- matrix(colSums(S), G, P, byrow = TRUE); PM <- matrix(colSums(M), G, P, byrow = TRUE)
      nprior <- rep(G, G)
    } else {
      PS <- apply(S, 2, cumsum) - S; PM <- apply(M, 2, cumsum) - M
      if (G == 1) { PS <- matrix(0, 1, P); PM <- matrix(0, 1, P) }
      nprior <- seq_len(G) - 1L
    }
    PS <- matrix(PS, G, P); PM <- matrix(PM, G, P)
    tot <- rowSums(PS)
    W <- PS / ifelse(tot > 0, tot, NA)
    W[is.na(W)] <- 0
    team48 <- ifelse(tot > 0, 2880 * rowSums(PM) / tot, 0)     # team net per 48 (sum pm = 5 x margin, sum secs = 5 x game secs)
    V <- ifelse(PS + s0 > 0, 2880 * PM / pmax(PS + s0, 1e-9), 0) - team48
    V <- matrix(V, G, P)
    reg <- W >= reg_min & nprior >= min_prior
    absent <- reg & A == 0
    # left the roster: last appearance before this date was for another team
    for (cidx in which(colSums(absent) > 0)) for (r in which(absent[, cidx])) {
      lt <- last_team_before(tt$season[r], players[cidx], as.numeric(tt$game_date[r]))
      if (!is.na(lt) && lt != tt$team[r]) absent[r, cidx] <- FALSE
    }
    left <- reg & A == 0 & !absent
    i_out <- i_out + 1L
    out[[i_out]] <- data.frame(season = tt$season, game_id = tt$game_id, game_date = tt$game_date, team = tt$team,
                               n_prior = nprior, early = nprior < min_prior,
                               regulars = rowSums(reg), absent_regulars = rowSums(absent), left_roster = rowSums(left),
                               miss_share = rowSums(W * absent), miss_value = rowSums(W * V * absent),
                               team48 = team48, stringsAsFactors = FALSE)
    if (any(absent)) {
      wi <- which(absent, arr.ind = TRUE)
      absent_rows[[i_out]] <- data.frame(season = tt$season[wi[, 1]], game_id = tt$game_id[wi[, 1]],
                                         game_date = tt$game_date[wi[, 1]], team = tt$team[wi[, 1]],
                                         player = players[wi[, 2]], weight = W[wi], value = V[wi],
                                         prior_secs = PS[wi], prior_games_appeared = (apply(A, 2, cumsum) - A)[wi],
                                         stringsAsFactors = FALSE)
    }
  }
  res <- do.call(rbind, out)
  rownames(res) <- NULL
  list(tg = res, absent = do.call(rbind, absent_rows))
}

# Monday-start week, the date block for the block bootstrap.
ab_week_block <- function(date) {
  d <- as.Date(date)
  format(d - (as.integer(format(d, "%u")) - 1L), "%Y-%m-%d")
}

# Cluster bootstrap: resample whole clusters with replacement; returns
# n_boot x ncol(S) means over the resampled rows. The caller sets the seed.
ab_cluster_boot <- function(S, cluster, n_boot) {
  S <- as.matrix(S)
  stopifnot(nrow(S) == length(cluster))
  cl <- as.integer(factor(cluster))
  K <- max(cl)
  sums <- rowsum(S, cl)
  cnt <- as.numeric(table(cl))
  out <- matrix(NA_real_, n_boot, ncol(S), dimnames = list(NULL, colnames(S)))
  for (b in seq_len(n_boot)) {
    w <- tabulate(sample.int(K, K, replace = TRUE), K)
    out[b, ] <- colSums(sums * w) / sum(cnt * w)
  }
  out
}

# Bins of the missing-share difference (away minus home; positive = the away side
# is missing more). Fixed in the rules before any score.
AB_BREAKS <- c(-Inf, -0.20, -0.10, -0.03, 0.03, 0.10, 0.20, Inf)
# Bins are closed on the left (right = FALSE): d < -0.20, -0.20 <= d < -0.10, ..., d >= 0.20, where d = away minus
# home. Labels state that exactly (2026-12-19, after review of #573). The committed result JSONs were written with the
# earlier labels; old -> new: "home missing >=0.20 more" -> "home missing >0.20 more", "home 0.10-0.20 more" ->
# "home >0.10 to 0.20 more", "home 0.03-0.10 more" -> "home >0.03 to 0.10 more", "within 0.03" ->
# "within 0.03 (home <=0.03 more, away <0.03 more)", "away 0.03-0.10 more" -> "away 0.03 to <0.10 more",
# "away 0.10-0.20 more" -> "away 0.10 to <0.20 more", "away missing >=0.20 more" unchanged. Bins are unchanged.
AB_LABELS <- c("home missing >0.20 more", "home >0.10 to 0.20 more", "home >0.03 to 0.10 more",
               "within 0.03 (home <=0.03 more, away <0.03 more)", "away 0.03 to <0.10 more", "away 0.10 to <0.20 more",
               "away missing >=0.20 more")
ab_bin <- function(x) cut(x, AB_BREAKS, right = FALSE, labels = AB_LABELS)
