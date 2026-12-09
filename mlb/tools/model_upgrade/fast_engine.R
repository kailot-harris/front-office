# ==============================================================================
# tools/model_upgrade/fast_engine.R -- SB-8c (MLB-Analytics#226)
#
# A plain-vector re-implementation of the production walk-forward
# (mlb_elo_engine.R simulate_elo_walkforward(), park factors absent as in every
# research rerun), so the engine settings can be searched over many seasons in
# seconds. It must agree with the production function: fe_check_against_production()
# compares every pre-game probability (tests/testthat/test-model-upgrade-sb8c.R
# and evaluate_sb8c.R both run it). Research-only extensions, all off by
# default so the defaults ARE production:
#
#   init_elo   named team start ratings (SB-8b carry-over)
#   init_prgs  named pitcher start rGS (SB-8c step 1 pitcher prior)
#   par        every engine setting (SB-8c step 2 search)
#   hfa_n0     in-season home-advantage update (SB-8d test 1b; Inf = off). Uses
#              only games from EARLIER DATES, never the same day's games.
#   k_a, k_tau, k_scale  decaying K (SB-8e test 1; k_a = 0 = off). Each side's
#              K is k * (1 + k_a * k_scale[team] * exp(-n / k_tau)), n = that
#              team's games played BEFORE this game in the season. Each side
#              moves by its own K, so the update is no longer zero-sum.
#   hfa_off    per-game home-advantage offset (SB-8e test 2: park deviation
#              from earlier seasons; NULL = off)
#   park, park_n0  in-season per-park update (SB-8e test 2d; Inf = off): the
#              park's offset moves by its home-edge residuals from EARLIER DATES.
#
# Pre-game only: the probability for game i is computed from state built from
# games 1..i-1 (ordered by start time, then id) before game i's result is read.
# ==============================================================================

#' Engine settings as production reads them from config.R.
fe_default_par <- function() {
  list(k = 4, hfa = MLB_ELO_HOME_FIELD_ADVANTAGE, travel = MLB_ELO_TRAVEL_PENALTY_COEFFICIENT,
       rest = MLB_ELO_REST_POINT_VALUE, blend = MLB_ELO_STARTING_PITCHER_BLEND_COEF,
       w_pitcher = 0.10, w_team = 0.05, init_rgs = 50)
}

#' Flatten one season (SB-8 table shapes) into the vectors the loop needs.
fe_prepare <- function(d) {
  s <- d$schedule
  s <- s[s$game_type == "R" & s$status %in% c("Final", "Completed Early", "Game Over") &
           !is.na(s$home_score) & !is.na(s$away_score) & !is.na(s$home_team_id) & !is.na(s$away_team_id), ]
  s <- s[order(s$game_start, s$game_pk, method = "radix"), ]
  s <- s[!duplicated(s$game_pk), ]
  teams <- as.character(unique(c(s$away_team_id, s$home_team_id)))
  st <- d$pitching[d$pitching$appearance == 1L, ]
  st <- st[!duplicated(paste(st$game_pk, st$side)), ]
  w <- MLB_ELO_GAME_SCORE_WEIGHTS
  st$gs <- w$base + w$strikeouts * st$k + w$outs * st$outs + w$walks * st$bb + w$hits * st$h +
    w$runs * st$r + w$homeruns * st$hr
  pick <- function(side) st[match(paste(s$game_pk, side), paste(st$game_pk, st$side)), ]
  hs <- pick("home"); as <- pick("away")
  pids <- unique(as.character(c(hs$pitcher_id, as$pitcher_id)))
  pids <- pids[!is.na(pids) & nzchar(pids)]
  pidx <- function(x) match(as.character(x), pids)
  list(season = d$season, game_pk = s$game_pk, official_date = s$official_date,
       date = as.integer(as.Date(substr(s$game_start, 1, 10))),
       h = match(as.character(s$home_team_id), teams), a = match(as.character(s$away_team_id), teams),
       home_won = as.numeric(s$home_score > s$away_score), margin = abs(s$home_score - s$away_score),
       home_runs = s$home_score, away_runs = s$away_score,
       hp = pidx(hs$pitcher_id), ap = pidx(as$pitcher_id), h_has = !is.na(hs$game_pk), a_has = !is.na(as$game_pk),
       h_gs = hs$gs, a_gs = as$gs, h_ip = hs$outs / 3, a_ip = as$outs / 3,
       teams = teams, pids = pids, n = nrow(s))
}

#' Run one season. Returns per-game pre-game probability and its parts, plus
#' the end-of-season state.
fe_run <- function(P, par = fe_default_par(), init_elo = NULL, init_prgs = NULL, hfa_n0 = Inf,
                   k_a = 0, k_tau = 10, k_scale = NULL, hfa_off = NULL, park = NULL, park_n0 = Inf) {
  nT <- length(P$teams); nP <- length(P$pids)
  elo <- rep(1500, nT)
  if (!is.null(init_elo)) { m <- unname(init_elo[P$teams]); elo[!is.na(m)] <- m[!is.na(m)] }
  trgs <- rep(par$init_rgs, nT)
  prgs <- rep(NA_real_, nP)                      # NA = not yet known to the engine
  if (!is.null(init_prgs) && nP) { m <- unname(init_prgs[P$pids]); prgs[!is.na(m)] <- m[!is.na(m)] }
  iph <- vector("list", nP)
  last <- rep(NA_integer_, nT)
  travel <- par$travel * 500^(1 / 3)
  n <- P$n
  p <- base_h <- base_a <- padj_h <- padj_a <- rest_h <- rest_a <- hfa_used <- numeric(n)
  upd <- is.finite(hfa_n0)
  sr <- sw <- 0; pend_r <- pend_w <- 0; cur_date <- NA_integer_   # home-edge residual sums (1b)
  hfa_now <- par$hfa
  dk <- k_a != 0                                 # decaying K (SB-8e test 1)
  if (dk) { gp <- integer(nT); ks <- rep(1, nT)
    if (!is.null(k_scale)) { m <- unname(k_scale[P$teams]); ks[!is.na(m)] <- m[!is.na(m)] } }
  off <- if (is.null(hfa_off)) numeric(n) else hfa_off
  pu <- is.finite(park_n0) && !is.null(park)     # in-season per-park update (SB-8e test 2d)
  if (pu) { nK <- max(park); psr <- psw <- ppr <- ppw <- numeric(nK); padd <- numeric(nK); pdate <- NA_integer_ }
  off_used <- numeric(n)
  opener <- function(pi) {
    v <- iph[[pi]]
    length(v) >= 5 && mean(utils::tail(v, 10), na.rm = TRUE) < 2 && any(utils::tail(v, 20) < 2)
  }
  for (i in seq_len(n)) {
    h <- P$h[i]; a <- P$a[i]; dt <- P$date[i]
    if (upd && !identical(dt, cur_date)) {        # a new date: fold in the finished earlier dates
      sr <- sr + pend_r; sw <- sw + pend_w; pend_r <- pend_w <- 0; cur_date <- dt
      hfa_now <- par$hfa + (400 / log(10)) * sr / (sw + 0.25 * hfa_n0)
    }
    if (pu && !identical(dt, pdate)) {
      psr <- psr + ppr; psw <- psw + ppw; ppr[] <- 0; ppw[] <- 0; pdate <- dt
      padd <- (400 / log(10)) * psr / (psw + 0.25 * park_n0)
    }
    bh <- elo[h]; ba <- elo[a]
    oi <- off[i] + (if (pu) padd[park[i]] else 0)
    rh <- if (is.na(last[h])) 1 else dt - last[h] - 1
    ra <- if (is.na(last[a])) 1 else dt - last[a] - 1
    rh <- min(3, max(0, rh)) * par$rest; ra <- min(3, max(0, ra)) * par$rest
    hp <- P$hp[i]; ap <- P$ap[i]
    hr <- if (is.na(hp) || is.na(prgs[hp])) trgs[h] else prgs[hp]
    ar <- if (is.na(ap) || is.na(prgs[ap])) trgs[a] else prgs[ap]
    if (!is.na(hp) && opener(hp)) hr <- trgs[h]
    if (!is.na(ap) && opener(ap)) ar <- trgs[a]
    ph <- par$blend * (hr - trgs[h]); pa <- par$blend * (ar - trgs[a])
    diff <- (bh + hfa_now + oi + rh + ph) - (ba + travel + ra + pa)
    pr <- 1 / (1 + 10^(-diff / 400))
    mov <- log(P$margin[i] + 1) * (2.2 / (abs(diff) * 0.001 + 2.2))
    if (dk) {
      kh <- par$k * (1 + k_a * ks[h] * exp(-gp[h] / k_tau)); ka <- par$k * (1 + k_a * ks[a] * exp(-gp[a] / k_tau))
      elo[h] <- bh + kh * mov * (P$home_won[i] - pr); elo[a] <- ba - ka * mov * (P$home_won[i] - pr)
      gp[h] <- gp[h] + 1L; gp[a] <- gp[a] + 1L
    } else {
      shift <- par$k * mov * (P$home_won[i] - pr)
      elo[h] <- bh + shift; elo[a] <- ba - shift
    }
    if (pu) { ppr[park[i]] <- ppr[park[i]] + P$home_won[i] - pr; ppw[park[i]] <- ppw[park[i]] + pr * (1 - pr) }
    off_used[i] <- oi
    last[h] <- dt; last[a] <- dt
    if (upd) { pend_r <- pend_r + P$home_won[i] - pr; pend_w <- pend_w + pr * (1 - pr) }
    hfa_used[i] <- hfa_now
    p[i] <- pr; base_h[i] <- bh; base_a[i] <- ba; padj_h[i] <- ph; padj_a[i] <- pa; rest_h[i] <- rh; rest_a[i] <- ra
    if (P$h_has[i] && !is.na(hp)) {
      cur <- if (is.na(prgs[hp])) par$init_rgs else prgs[hp]
      prgs[hp] <- cur * (1 - par$w_pitcher) + P$h_gs[i] * par$w_pitcher
      iph[[hp]] <- c(iph[[hp]], P$h_ip[i])
      trgs[h] <- trgs[h] * (1 - par$w_team) + P$h_gs[i] * par$w_team
    }
    if (P$a_has[i] && !is.na(ap)) {
      cur <- if (is.na(prgs[ap])) par$init_rgs else prgs[ap]
      prgs[ap] <- cur * (1 - par$w_pitcher) + P$a_gs[i] * par$w_pitcher
      iph[[ap]] <- c(iph[[ap]], P$a_ip[i])
      trgs[a] <- trgs[a] * (1 - par$w_team) + P$a_gs[i] * par$w_team
    }
  }
  list(games = data.frame(game_pk = P$game_pk, p = p, base_h = base_h, base_a = base_a,
                          padj_h = padj_h, padj_a = padj_a, rest_h = rest_h, rest_a = rest_a, hfa = hfa_used,
                          hfa_off = off_used),
       final = setNames(elo, P$teams),
       final_hfa = if (upd) par$hfa + (400 / log(10)) * (sr + pend_r) / (sw + pend_w + 0.25 * hfa_n0) else par$hfa,
       final_prgs = setNames(prgs, P$pids)[!is.na(prgs)],
       final_park_add = if (pu) (400 / log(10)) * (psr + ppr) / (psw + ppw + 0.25 * park_n0) else NULL)
}

#' Season-start team ratings from last season's final ratings (SB-8b).
fe_carry <- function(final, kept, mean_elo = 1500) {
  if (is.null(final) || kept == 0) return(NULL)
  mean_elo + kept * (final - mean(final))
}

#' Chain seasons through the engine. `prior_fn(season)` may return named
#' pitcher start rGS (step 1); `par_fn(season)` the settings for that season.
fe_chain <- function(prep, seasons, kept = 0, par_fn = function(s) fe_default_par(), prior_fn = function(s) NULL) {
  out <- list(); prev <- NULL
  for (s in seasons) {
    r <- fe_run(prep[[as.character(s)]], par_fn(s), fe_carry(prev, kept), prior_fn(s))
    out[[as.character(s)]] <- r
    prev <- r$final
  }
  out
}

#' Max |p_fast - p_production| over one season, production engine on the same
#' inputs (needs carryover.R's co_load_engine()/co_run_season()).
fe_check_against_production <- function(d, init = NULL) {
  pr <- co_run_season(d, init, co_make_carry_engine())
  fa <- fe_run(fe_prepare(d), init_elo = init)
  stopifnot(identical(as.numeric(pr$games$game_pk), as.numeric(fa$games$game_pk)))
  max(abs(pr$games$p - fa$games$p))
}
