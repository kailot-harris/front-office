# ==============================================================================
# tools/model_upgrade/pregame_features.R -- SB-8 (MLB-Analytics#218)
#
# Pre-game inputs for the candidate game models, built walk-forward from the
# files tools/model_upgrade/fetch_game_inputs.R writes to cache/model_upgrade/.
# Every input for a game played on calendar date D uses only games whose
# official date is before D (plus the previous season), so nothing from the
# game itself or later in the same day leaks in. Two inputs are the game's
# own announced facts, known before first pitch:
#
#   - the starting pitcher (the probable pitcher; taken from the boxscore's
#     first pitcher, which is who actually started), and
#   - the starting lineup (the nine batters in the batting order; lineups are
#     posted a few hours before first pitch).
#
# Output shape (one row per team per game, "team_game_inputs") is meant to be
# reusable by the planned Rotation & Bullpen page (front-office#290):
#
#   game_pk, season, official_date, game_start, game_type, team_id, side,
#   opponent_id, starter_id, starter_hand, starter_fip, starter_exp_ip,
#   starter_runs_above_avg, starter_prior_ip, bp_pitches_1d, bp_pitches_3d,
#   bp_arms_back_to_back, bp_fip, lineup_woba, lineup_platoon_adv, lineup_known
#
# Nothing here is wired into production. Base R only (plus jsonlite elsewhere).
# ==============================================================================

MU_DIR <- file.path("cache", "model_upgrade")

# Shrinkage constants. Fixed in advance (not tuned on test seasons): regression
# toward the league mean of roughly a month of starts / a month of PA.
MU_STARTER_REG_IP   <- 40    # innings of league-average pitching added to a starter's line
MU_STARTER_REG_OUTS <- 5     # starts of league-average depth added to a starter's outs per start
MU_PRIOR_WEIGHT     <- 0.6   # weight of last season's line relative to this season's
MU_RELIEF_REG_IP    <- 60    # league-average innings added to a team bullpen line
MU_BATTER_REG_PA    <- 200   # league-average PA added to a batter's line
MU_FIP_CONST        <- 3.10  # constant added to FIP's (13HR + 3(BB+HBP) - 2K) / IP * 9

mu_load_season <- function(season, dir = MU_DIR) {
  f <- function(x) {
    p <- file.path(dir, sprintf("%s_%d.rds", x, season))
    if (!file.exists(p)) stop("missing ", p, "; run tools/model_upgrade/fetch_game_inputs.R ", season)
    readRDS(p)
  }
  list(season = season, schedule = f("schedule"), pitching = f("pitching"),
       batting = f("batting"), people = f("people"))
}

#' One row per completed game: the row actually played (a postponed or suspended
#' game keeps its gamePk; the first Final row, i.e. the original start of a
#' resumed game, is kept, matching completed_regular_season_games()).
mu_games <- function(sched) {
  s <- sched[sched$status %in% c("Final", "Completed Early", "Game Over") &
               !is.na(sched$home_score) & !is.na(sched$away_score), , drop = FALSE]
  s <- s[order(s$game_start, s$game_pk), , drop = FALSE]
  s <- s[!duplicated(s$game_pk), , drop = FALSE]
  s$date <- as.Date(s$official_date)
  s$home_won <- as.integer(s$home_score > s$away_score)
  rownames(s) <- NULL
  s
}

# Cumulative per-key sums of columns `cols` over rows with date < target date.
# `hist`: data.frame(key, date, cols...); `q`: data.frame(key, date).
.mu_cum_before <- function(hist, q, cols) {
  out <- matrix(0, nrow(q), length(cols), dimnames = list(NULL, cols))
  if (!nrow(hist) || !nrow(q)) return(as.data.frame(out))
  agg <- stats::aggregate(hist[cols], by = list(key = hist$key, date = hist$date), FUN = sum)
  agg <- agg[order(agg$key, agg$date), , drop = FALSE]
  by_key <- split(seq_len(nrow(agg)), agg$key)
  qi <- split(seq_len(nrow(q)), q$key)
  for (k in intersect(names(qi), names(by_key))) {
    rows <- by_key[[k]]
    cs <- apply(as.matrix(agg[rows, cols, drop = FALSE]), 2, cumsum)
    if (is.null(dim(cs))) cs <- matrix(cs, nrow = 1, dimnames = list(NULL, cols))
    idx <- findInterval(as.numeric(q$date[qi[[k]]]) - 0.5, as.numeric(agg$date[rows]))
    hit <- idx > 0
    if (any(hit)) out[qi[[k]][hit], ] <- cs[idx[hit], , drop = FALSE]
  }
  as.data.frame(out)
}

.mu_with_dates <- function(x, games) {
  x$date <- games$date[match(x$game_pk, games$game_pk)]
  x[!is.na(x$date), , drop = FALSE]
}

# Season totals per key (previous season, all of it known before Opening Day).
.mu_totals <- function(hist, cols) {
  if (is.null(hist) || !nrow(hist)) return(NULL)
  stats::aggregate(hist[cols], by = list(key = hist$key), FUN = sum)
}

.mu_fip_num <- function(d) 13 * d$hr + 3 * (d$bb + d$hbp) - 2 * d$k

#' Starter inputs. starter_runs_above_avg = (league FIP - starter FIP) * expected
#' innings / 9: runs the starter is expected to save versus an average starter.
mu_starter_inputs <- function(cur, prior = NULL) {
  g <- mu_games(cur$schedule)
  p <- .mu_with_dates(cur$pitching, g)
  for (cc in c("outs", "k", "bb", "hbp", "hr")) p[[cc]][is.na(p[[cc]])] <- 0
  p$fipn <- .mu_fip_num(p)
  p$starts <- as.integer(p$appearance == 1L)
  st <- p[p$appearance == 1L, , drop = FALSE]
  st$key <- as.character(st$pitcher_id)
  cols <- c("outs", "fipn", "starts")

  # Starting-pitcher lines only (relief outings are a different job).
  q <- data.frame(key = st$key, date = st$date)
  cum <- .mu_cum_before(st, q, cols)

  pr <- NULL
  if (!is.null(prior)) {
    gp <- mu_games(prior$schedule)
    pp <- .mu_with_dates(prior$pitching, gp)
    for (cc in c("outs", "k", "bb", "hbp", "hr")) pp[[cc]][is.na(pp[[cc]])] <- 0
    pp$fipn <- .mu_fip_num(pp); pp$starts <- as.integer(pp$appearance == 1L)
    pp <- pp[pp$appearance == 1L, , drop = FALSE]; pp$key <- as.character(pp$pitcher_id)
    pr <- .mu_totals(pp, cols)
  }
  pm <- if (is.null(pr)) NULL else pr[match(st$key, pr$key), cols]
  if (is.null(pm)) pm <- as.data.frame(matrix(0, nrow(st), 3, dimnames = list(NULL, cols)))
  pm[is.na(pm)] <- 0

  # League starter rates from all starts before the date (this season) plus the
  # prior season, so the shrink target is itself pre-game.
  lg_q <- data.frame(key = "lg", date = st$date)
  lg_h <- st; lg_h$key <- "lg"
  lg_cum <- .mu_cum_before(lg_h, lg_q, cols)
  lg_prior <- if (is.null(pr)) c(outs = 0, fipn = 0, starts = 0) else colSums(pr[cols])
  lg_outs <- lg_cum$outs + lg_prior[["outs"]]
  lg_fipn <- lg_cum$fipn + lg_prior[["fipn"]]
  lg_starts <- lg_cum$starts + lg_prior[["starts"]]
  lg_rate <- ifelse(lg_outs > 0, lg_fipn / (lg_outs / 3), 0.3)         # fipn per IP
  lg_depth <- ifelse(lg_starts > 0, lg_outs / lg_starts, 16)            # outs per start

  w <- MU_PRIOR_WEIGHT
  ip <- (cum$outs + w * pm$outs) / 3
  fipn <- cum$fipn + w * pm$fipn
  starts <- cum$starts + w * pm$starts
  rate <- (fipn + lg_rate * MU_STARTER_REG_IP) / (ip + MU_STARTER_REG_IP)
  depth <- (cum$outs + w * pm$outs + lg_depth * MU_STARTER_REG_OUTS) / (starts + MU_STARTER_REG_OUTS)
  fip <- rate * 9 + MU_FIP_CONST
  lg_fip <- lg_rate * 9 + MU_FIP_CONST
  hand <- cur$people$pitch_hand[match(st$pitcher_id, cur$people$player_id)]
  data.frame(game_pk = st$game_pk, side = st$side, team_id = st$team_id,
             starter_id = st$pitcher_id, starter_hand = hand,
             starter_fip = round(fip, 3), starter_exp_ip = round(depth / 3, 2),
             starter_runs_above_avg = round((lg_fip - fip) * (depth / 3) / 9, 3),
             starter_prior_ip = round(pm$outs / 3, 1), starter_season_ip = round(cum$outs / 3, 1),
             stringsAsFactors = FALSE)
}

#' Bullpen rest/workload and quality per team, before the game's date.
mu_bullpen_inputs <- function(cur, prior = NULL) {
  g <- mu_games(cur$schedule)
  p <- .mu_with_dates(cur$pitching, g)
  for (cc in c("outs", "k", "bb", "hbp", "hr", "pitches")) p[[cc]][is.na(p[[cc]])] <- 0
  rel <- p[p$appearance > 1L, , drop = FALSE]
  rel$fipn <- .mu_fip_num(rel)
  # Team-game targets
  tg <- rbind(data.frame(game_pk = g$game_pk, team_id = g$home_team_id, date = g$date),
              data.frame(game_pk = g$game_pk, team_id = g$away_team_id, date = g$date))
  daily <- stats::aggregate(rel["pitches"], by = list(team_id = rel$team_id, date = rel$date), FUN = sum)
  key_d <- paste(daily$team_id, as.numeric(daily$date))
  look <- function(team, date) { v <- daily$pitches[match(paste(team, as.numeric(date)), key_d)]; ifelse(is.na(v), 0, v) }
  tg$bp_pitches_1d <- look(tg$team_id, tg$date - 1)
  tg$bp_pitches_3d <- tg$bp_pitches_1d + look(tg$team_id, tg$date - 2) + look(tg$team_id, tg$date - 3)
  # Relievers who pitched on each of the two previous days (commonly unavailable).
  arm_day <- unique(data.frame(team_id = rel$team_id, pid = rel$pitcher_id, d = as.numeric(rel$date)))
  k1 <- paste(arm_day$team_id, arm_day$pid, arm_day$d)
  b2b <- stats::aggregate(list(n = (paste(arm_day$team_id, arm_day$pid, arm_day$d - 1) %in% k1)),
                          by = list(team_id = arm_day$team_id, d = arm_day$d), FUN = sum)
  # b2b$n on day d = arms who pitched on d and d-1 -> unavailable-ish on d+1
  tg$bp_arms_back_to_back <- {
    v <- b2b$n[match(paste(tg$team_id, as.numeric(tg$date) - 1), paste(b2b$team_id, b2b$d))]
    ifelse(is.na(v), 0, v)
  }
  # Bullpen quality: team relief FIP to date (+ prior season), shrunk.
  rel$key <- as.character(rel$team_id)
  cum <- .mu_cum_before(rel, data.frame(key = as.character(tg$team_id), date = tg$date), c("outs", "fipn"))
  pr <- NULL
  if (!is.null(prior)) {
    gp <- mu_games(prior$schedule)
    pp <- .mu_with_dates(prior$pitching, gp)
    for (cc in c("outs", "k", "bb", "hbp", "hr")) pp[[cc]][is.na(pp[[cc]])] <- 0
    pp <- pp[pp$appearance > 1L, , drop = FALSE]; pp$fipn <- .mu_fip_num(pp); pp$key <- as.character(pp$team_id)
    pr <- .mu_totals(pp, c("outs", "fipn"))
  }
  pm <- if (is.null(pr)) data.frame(outs = rep(0, nrow(tg)), fipn = 0) else pr[match(as.character(tg$team_id), pr$key), c("outs", "fipn")]
  pm[is.na(pm)] <- 0
  lg_h <- rel; lg_h$key <- "lg"
  lgc <- .mu_cum_before(lg_h, data.frame(key = "lg", date = tg$date), c("outs", "fipn"))
  lg_prior <- if (is.null(pr)) c(outs = 0, fipn = 0) else colSums(pr[c("outs", "fipn")])
  lg_rate <- ifelse(lgc$outs + lg_prior[["outs"]] > 0,
                    (lgc$fipn + lg_prior[["fipn"]]) / ((lgc$outs + lg_prior[["outs"]]) / 3), 0.3)
  w <- MU_PRIOR_WEIGHT
  ip <- (cum$outs + w * pm$outs) / 3
  tg$bp_fip <- round(((cum$fipn + w * pm$fipn + lg_rate * MU_RELIEF_REG_IP) / (ip + MU_RELIEF_REG_IP)) * 9 + MU_FIP_CONST, 3)
  tg$bp_fip_lg <- round(lg_rate * 9 + MU_FIP_CONST, 3)
  tg$date <- NULL
  tg
}

# Linear-weight on-base value per PA (wOBA-style; fixed weights, no scale).
.mu_woba_num <- function(d) {
  singles <- d$h - d$d2 - d$d3 - d$hr
  0.69 * d$bb + 0.72 * d$hbp + 0.88 * singles + 1.25 * d$d2 + 1.60 * d$d3 + 2.03 * d$hr
}

#' Lineup quality and platoon advantage versus the opposing starter's hand.
mu_lineup_inputs <- function(cur, prior = NULL, starters) {
  g <- mu_games(cur$schedule)
  b <- .mu_with_dates(cur$batting, g)
  for (cc in c("pa", "h", "d2", "d3", "hr", "bb", "hbp")) b[[cc]][is.na(b[[cc]])] <- 0
  b$wn <- .mu_woba_num(b); b$key <- as.character(b$batter_id)
  cum <- .mu_cum_before(b, data.frame(key = b$key, date = b$date), c("pa", "wn"))
  pr <- NULL
  if (!is.null(prior)) {
    gp <- mu_games(prior$schedule)
    pb <- .mu_with_dates(prior$batting, gp)
    for (cc in c("pa", "h", "d2", "d3", "hr", "bb", "hbp")) pb[[cc]][is.na(pb[[cc]])] <- 0
    pb$wn <- .mu_woba_num(pb); pb$key <- as.character(pb$batter_id)
    pr <- .mu_totals(pb, c("pa", "wn"))
  }
  pm <- if (is.null(pr)) data.frame(pa = rep(0, nrow(b)), wn = 0) else pr[match(b$key, pr$key), c("pa", "wn")]
  pm[is.na(pm)] <- 0
  lg_h <- b; lg_h$key <- "lg"
  lgc <- .mu_cum_before(lg_h, data.frame(key = "lg", date = b$date), c("pa", "wn"))
  lg_prior <- if (is.null(pr)) c(pa = 0, wn = 0) else colSums(pr[c("pa", "wn")])
  lg_rate <- ifelse(lgc$pa + lg_prior[["pa"]] > 0, (lgc$wn + lg_prior[["wn"]]) / (lgc$pa + lg_prior[["pa"]]), 0.31)
  w <- MU_PRIOR_WEIGHT
  b$rating <- (cum$wn + w * pm$wn + lg_rate * MU_BATTER_REG_PA) / (cum$pa + w * pm$pa + MU_BATTER_REG_PA)
  b$rel <- b$rating - lg_rate
  # Platoon: batter has the advantage when he bats from the side opposite the
  # opposing starter's throwing hand; switch hitters always do.
  b$bat_side <- cur$people$bat_side[match(b$batter_id, cur$people$player_id)]
  opp_side <- ifelse(b$side == "home", "away", "home")
  opp_hand <- starters$starter_hand[match(paste(b$game_pk, opp_side), paste(starters$game_pk, starters$side))]
  b$adv <- as.integer(b$bat_side == "S" | (!is.na(opp_hand) & ((b$bat_side == "L" & opp_hand == "R") | (b$bat_side == "R" & opp_hand == "L"))))
  b$adv[is.na(b$adv)] <- 0L
  a <- stats::aggregate(list(lineup_woba = b$rel, lineup_platoon_adv = b$adv, n = rep(1L, nrow(b))),
                        by = list(game_pk = b$game_pk, side = b$side), FUN = sum)
  a$lineup_woba <- round(a$lineup_woba / a$n, 4)   # mean over the lineup, relative to league
  a$lineup_known <- a$n >= 9L
  a$n <- NULL
  a
}

#' Team-game input table for one season (see header for columns).
mu_team_game_inputs <- function(cur, prior = NULL) {
  g <- mu_games(cur$schedule)
  st <- mu_starter_inputs(cur, prior)
  bp <- mu_bullpen_inputs(cur, prior)
  lu <- mu_lineup_inputs(cur, prior, st)
  base <- rbind(
    data.frame(game_pk = g$game_pk, side = "home", team_id = g$home_team_id, opponent_id = g$away_team_id),
    data.frame(game_pk = g$game_pk, side = "away", team_id = g$away_team_id, opponent_id = g$home_team_id))
  base$season <- cur$season
  base$official_date <- g$official_date[match(base$game_pk, g$game_pk)]
  base$game_start <- g$game_start[match(base$game_pk, g$game_pk)]
  base$game_type <- g$game_type[match(base$game_pk, g$game_pk)]
  k <- function(x) paste(x$game_pk, x$side)
  st_cols <- setdiff(names(st), c("game_pk", "side", "team_id"))
  base[st_cols] <- st[match(k(base), k(st)), st_cols]
  bp_cols <- setdiff(names(bp), c("game_pk", "team_id"))
  base[bp_cols] <- bp[match(paste(base$game_pk, base$team_id), paste(bp$game_pk, bp$team_id)), bp_cols]
  lu_cols <- setdiff(names(lu), c("game_pk", "side"))
  base[lu_cols] <- lu[match(k(base), k(lu)), lu_cols]
  base$lineup_known[is.na(base$lineup_known)] <- FALSE
  base[order(base$game_start, base$game_pk, base$side), , drop = FALSE]
}
