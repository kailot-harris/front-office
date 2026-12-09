# ==============================================================================
# tools/model_upgrade/sb8c_models.R -- SB-8c (MLB-Analytics#226) model pieces
#
# Research only. Every function that builds an input for season S takes the
# season explicitly and reads only seasons before S (plus, for the preseason
# projection, the opening-day roster, set before the team's first game). The
# look-ahead tests in tests/testthat/test-model-upgrade-sb8c.R change season-S
# data and check these outputs do not move.
#
#   step 1  pm_pitcher_prior()   pitcher start rGS from earlier seasons
#   step 4  rm_run()/rm_prob()   online Poisson team runs model
#   step 5  mc_project()         in-house Marcel-style player projections and
#           mc_team_projection() their roll-up over the opening-day roster
# ==============================================================================

SB8C_MARCEL_W <- c(5, 4, 3)   # weights of seasons S-1, S-2, S-3 (Marcel)

# ---- step 1: pitcher prior -------------------------------------------------------
#' Start rGS for every pitcher who started in S-1..S-3: Marcel-weighted mean
#' Game Score over those starts, regressed toward the league starter mean with
#' `R` starts of league-average pitching. Pitchers with no earlier starts get no
#' prior (the engine then treats them exactly as production does).
pm_pitcher_prior <- function(prep, season, R, w = SB8C_MARCEL_W) {
  rows <- list()
  for (j in seq_along(w)) {
    P <- prep[[as.character(season - j)]]
    if (is.null(P)) next
    rows[[j]] <- data.frame(pid = c(P$pids[P$hp[P$h_has]], P$pids[P$ap[P$a_has]]),
                            gs = c(P$h_gs[P$h_has], P$a_gs[P$a_has]), w = w[j])
  }
  x <- do.call(rbind, rows)
  if (is.null(x)) return(numeric())
  x <- x[!is.na(x$pid) & !is.na(x$gs), ]
  if (!nrow(x)) return(numeric())
  lg <- sum(x$w * x$gs) / sum(x$w)
  num <- tapply(x$w * x$gs, x$pid, sum); den <- tapply(x$w, x$pid, sum)
  # den counts weighted starts; R is in weighted starts of weight 5 (S-1)
  out <- (num + R * w[1] * lg) / (den + R * w[1])
  setNames(as.numeric(out), names(out))
}

# ---- step 4: runs model ------------------------------------------------------------
#' Online Poisson team model. Expected runs
#'   home: exp(mu + eta + off[home] - def[away]),  away: exp(mu + off[away] - def[home]).
#' After each game every rating takes one gradient step of the Poisson
#' log-likelihood (step `alpha`; league level and home edge at alpha/10). The
#' pre-game expectations for game i use ratings after game i-1 only.
#' `init` = list(off, def, mu, eta) from last season, shrunk by `kept`.
rm_run <- function(P, alpha, kept, init = NULL) {
  nT <- length(P$teams)
  off <- def <- setNames(rep(0, nT), P$teams); mu <- log(4.4); eta <- 0.03
  if (!is.null(init)) {
    o <- init$off[P$teams]; d <- init$def[P$teams]
    off[!is.na(o)] <- kept * (o[!is.na(o)] - mean(init$off)); def[!is.na(d)] <- kept * (d[!is.na(d)] - mean(init$def))
    mu <- init$mu; eta <- init$eta
  }
  n <- P$n; lh <- la <- numeric(n)
  a2 <- alpha / 10
  for (i in seq_len(n)) {
    h <- P$h[i]; a <- P$a[i]
    lh[i] <- exp(mu + eta + off[h] - def[a]); la[i] <- exp(mu + off[a] - def[h])
    eh <- P$home_runs[i] - lh[i]; ea <- P$away_runs[i] - la[i]
    off[h] <- off[h] + alpha * eh; def[a] <- def[a] - alpha * eh
    off[a] <- off[a] + alpha * ea; def[h] <- def[h] - alpha * ea
    mu <- mu + a2 * (eh + ea) / 2; eta <- eta + a2 * (eh - ea) / 2
  }
  list(games = data.frame(game_pk = P$game_pk, lam_h = lh, lam_a = la, p = rm_prob(lh, la)),
       final = list(off = off, def = def, mu = mu, eta = eta))
}

#' P(home wins) when home and away runs are independent Poisson; a tie after
#' nine goes to extra innings, counted as a coin flip.
rm_prob <- function(lh, la, kmax = 30L) {
  k <- 0:kmax
  pm <- function(l) outer(l, k, function(l, k) stats::dpois(k, l))
  dh <- pm(lh); da <- pm(la)
  cda <- t(apply(da, 1, cumsum))
  below <- cbind(0, cda[, -ncol(cda), drop = FALSE])       # P(A < k)
  rowSums(dh * below) + 0.5 * rowSums(dh * da)
}

rm_chain <- function(prep, seasons, alpha, kept) {
  out <- list(); prev <- NULL
  for (s in seasons) {
    r <- rm_run(prep[[as.character(s)]], alpha, kept, prev)
    out[[as.character(s)]] <- r; prev <- r$final
  }
  out
}

# ---- step 5: in-house Marcel-style projection -------------------------------------
SB8C_BAT_REG_PA <- 1200   # weighted PA of league-average added (Marcel)
SB8C_PIT_REG_BF <- 1200   # weighted batters faced of league-average added
SB8C_WOBA_W <- c(bb = 0.69, hbp = 0.72, b1 = 0.89, b2 = 1.27, b3 = 1.62, hr = 2.10)

.mc_age_mult <- function(age) ifelse(is.na(age), 1, ifelse(age < 29, 1 + 0.006 * (29 - age), 1 - 0.003 * (age - 29)))

#' Player projections for season S from regular-season lines of S-1..S-3.
#' `lines(season)` returns list(batting, pitching, schedule) for a season.
#' Batters: wOBA-weight run value per PA relative to that season's league
#' rate. Pitchers: FIP core (13HR + 3(BB+HBP) - 2K) per batter faced relative to
#' the league rate (lower is better). Both Marcel-weighted 5/4/3 by
#' opportunities, regressed toward league average, age-adjusted (Marcel: +0.6%
#' per year under 29, -0.3% per year over 29, on the absolute rate), with
#' Marcel playing time 0.5*last + 0.1*the one before + a floor.
mc_project <- function(season, lines, birth) {
  bat <- list(); pit <- list()
  for (j in seq_along(SB8C_MARCEL_W)) {
    d <- lines(season - j)
    if (is.null(d)) next
    reg <- d$schedule$game_pk[d$schedule$game_type == "R"]
    b <- d$batting[d$batting$game_pk %in% reg, ]
    b1 <- b$h - b$d2 - b$d3 - b$hr
    num <- SB8C_WOBA_W[["bb"]] * b$bb + SB8C_WOBA_W[["hbp"]] * b$hbp + SB8C_WOBA_W[["b1"]] * b1 +
      SB8C_WOBA_W[["b2"]] * b$d2 + SB8C_WOBA_W[["b3"]] * b$d3 + SB8C_WOBA_W[["hr"]] * b$hr
    bs <- rowsum(cbind(num = num, pa = b$pa), b$batter_id)
    lgb <- sum(num) / sum(b$pa)
    bat[[j]] <- data.frame(id = rownames(bs), j = j, pa = bs[, "pa"], rel = bs[, "num"] / pmax(bs[, "pa"], 1) - lgb, lg = lgb)
    p <- d$pitching[d$pitching$game_pk %in% reg, ]
    fc <- 13 * p$hr + 3 * (p$bb + p$hbp) - 2 * p$k
    ps <- rowsum(cbind(fc = fc, bf = p$bf), p$pitcher_id)
    lgp <- sum(fc) / sum(p$bf)
    pit[[j]] <- data.frame(id = rownames(ps), j = j, bf = ps[, "bf"], rel = ps[, "fc"] / pmax(ps[, "bf"], 1) - lgp, lg = lgp)
  }
  age <- function(ids) as.numeric(as.Date(sprintf("%d-07-01", season)) - birth[ids]) / 365.25
  marcel <- function(x, opp, regn, floor) {
    x$w <- SB8C_MARCEL_W[x$j]
    lg <- sum(unique(x[c("j", "lg")])$lg * SB8C_MARCEL_W[unique(x[c("j", "lg")])$j]) / sum(SB8C_MARCEL_W[unique(x$j)])
    num <- tapply(x$w * x[[opp]] * x$rel, x$id, sum); den <- tapply(x$w * x[[opp]], x$id, sum)
    rel <- num / (den + regn)
    last <- tapply(ifelse(x$j == 1, x[[opp]], 0), x$id, sum); prev <- tapply(ifelse(x$j == 2, x[[opp]], 0), x$id, sum)
    ids <- names(rel)
    a <- age(ids)
    rel_aged <- (lg + rel) * .mc_age_mult(a) - lg
    data.frame(id = ids, rel = as.numeric(rel_aged), opp = as.numeric(0.5 * last + 0.1 * prev + floor), age = a,
               stringsAsFactors = FALSE)
  }
  list(batters = marcel(do.call(rbind, bat), "pa", SB8C_BAT_REG_PA, 200),
       pitchers = marcel(do.call(rbind, pit), "bf", SB8C_PIT_REG_BF, 75))
}

#' Team projection over the opening-day roster: opportunity-weighted mean of the
#' players' projected rates, in runs per season above average (offense) and runs
#' prevented per season above average (pitching). Unknown players (no MLB line
#' in S-1..S-3) count as league average with the playing-time floor.
mc_team_projection <- function(proj, roster, team_pa = 6200, team_bf = 6200) {
  out <- lapply(split(roster, roster$team_id), function(r) {
    is_p <- r$position %in% c("P", "TWP"); is_b <- r$position != "P"
    bi <- match(as.character(r$player_id[is_b]), proj$batters$id)
    pi <- match(as.character(r$player_id[is_p]), proj$pitchers$id)
    brel <- ifelse(is.na(bi), 0, proj$batters$rel[bi]); bopp <- ifelse(is.na(bi), 200, proj$batters$opp[bi])
    prel <- ifelse(is.na(pi), 0, proj$pitchers$rel[pi]); popp <- ifelse(is.na(pi), 75, proj$pitchers$opp[pi])
    data.frame(team_id = r$team_id[1],
               off_runs = sum(brel * bopp) / sum(bopp) / 1.2 * team_pa,      # wOBA scale -> runs
               pit_runs = -sum(prel * popp) / sum(popp) / 9 * team_bf,      # FIP core per BF / 9 = runs per BF
               n_batters = sum(is_b), n_pitchers = sum(is_p),
               share_known = mean(c(!is.na(bi), !is.na(pi))))
  })
  do.call(rbind, out)
}

# ---- walk-forward folds -------------------------------------------------------------
#' Seasons a fit for test season T may use: 2015..T-1, without 2020.
sb8c_train_seasons <- function(T, first = 2015L, skip = 2020L) setdiff(first:(T - 1L), skip)
