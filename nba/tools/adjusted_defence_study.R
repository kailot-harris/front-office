# ==============================================================================
# tools/adjusted_defence_study.R
#
# front-office#338 (DS-2), STUDY ONLY: an adjusted (ridge, RAPM-style) model of
# where opponents shoot and how well, while a defender is on the floor, tested
# with the RS-1 reliability rule (front-office#335, tools/defensive_reliability_study.R).
# Not wired into the pipeline; no page shows an adjusted value. The finding is
# published on the Defense methodology page.
#
# MODEL
#   One row per opponent field-goal attempt in the regular season (NBA Stats
#   shots joined to the published possession table, as RS-1 does). Inputs: the
#   five defenders (columns D:<player>) and the five offensive players (columns
#   O:<player>) on the floor, 0/1. Linear-probability ridge, as rapm_engine.R:
#   y is centred on its mean and the penalty lambda * ||beta||^2 shrinks every
#   player toward zero. A defender's coefficient is the shift (in percentage
#   points) in the outcome while he is on the floor, against an average
#   defender, with the other nine players on the floor accounted for.
#   - Location ("deterrence, adjusted"): one model per zone, outcome = 1 when
#     the shot came from that zone. One model per zone rather than one
#     multinomial model: the zones have very different base rates and noise, so
#     each gets its own cross-validated lambda; the five linear models share one
#     design, so they are fitted from one decomposition, and they answer the
#     same per-zone question RS-1 asks of the raw measure.
#   - Contest ("contest, adjusted"): one model per zone on the shots from that
#     zone, outcome = made.
#   - Lambda: 5-fold cross-validation over whole games (held-out mean squared
#     error), separately per model and season; reported with its curve.
#   - Intervals: bootstrap over games (resample the season's games with
#     replacement, refit at the chosen lambda), 2.5 and 97.5 percentiles.
#
# RELIABILITY (RS-1 rule; owner: ranked at >= 0.7, "early read" 0.5 to 0.7)
#   Halves: games in schedule order (NBA game id), odd-numbered games half A,
#   even-numbered half B (the RS-1 / NBA_analytics#253 halving; here the split
#   is league-wide because the model is fitted jointly on all games). The model
#   is refitted on each half at the season's lambda. Split-half agreement is the
#   Pearson r of the defenders' two estimates among defenders with at least n
#   on-floor opponent shots in each half, over the RS-1 shots grid;
#   Spearman-Brown 2r / (1 + r) projects to a 2n sample; 95% intervals from
#   1,000 defender bootstrap resamples; points need >= 30 defenders.
#   Seasons: 2026-27 (current, partial) first; 2025-26 (last complete season)
#   as the full-season check.
#
# PRIOR-INFORMED VARIANT (tested because one season fails)
#   Penalty lambda * ||beta - beta0||^2, beta0 = the same model's full-season
#   estimate from the previous season (0 for players without one). Lambda is
#   cross-validated again with the prior. Because the same prior would sit in
#   both halves and overstate agreement, the test follows RS-1's starting-
#   estimate test: the prior-informed estimate from one half is correlated with
#   the plain estimate from the other half, which the prior never touches (both
#   directions, averaged). The naive both-halves-with-prior agreement is also
#   reported and labelled as overstated.
#
# INSEPARABLE PLAYERS: teammates who share the floor in >= 90% of the smaller
#   player's possessions (offence and defence, >= 300 possessions), 2026-27.
#
# Data (copied into this checkout's cache/, never linked):
#   cache/drs_shots_<s>.rds   hoopR::load_nba_stats_shots (RS-1 format)
#   cache/nba_possessions_<s>.rds (rapm_engine.R cache) or cache/ds2_poss_<s>.rds
#                             hoopR::load_nba_stats_possessions with offence
#                             and defence lineups
# Run from the project root:
#   Rscript tools/adjusted_defence_study.R
#   DS2_N_BOOT_GAMES=50 Rscript tools/adjusted_defence_study.R   # reduced run
# Output: docs/research/adjusted_defence_study_results.json and the page summary
#   web/lib/adjustedDefenceStudy.json (numbers the Defense methodology page reads).
# ==============================================================================

CUR_SEASON    <- 2027L                     # hoopR end-year numbering: 2026-27
SEASONS       <- c(2025L, 2026L, 2027L)    # 2025 only as the prior for 2026
REL_SEASONS   <- c(2027L, 2026L)
SEED          <- 338L
N_BOOT_GAMES  <- as.integer(Sys.getenv("DS2_N_BOOT_GAMES", "500"))
N_BOOT_REL    <- 1000L
LAMBDAS       <- round(10^seq(1, 6, by = 0.125), 1)
GRID_ATTEMPTS <- c(seq(10, 100, 10), seq(125, 500, 25), seq(550, 800, 50))   # #253 grid
GRID_SHOTS    <- c(GRID_ATTEMPTS, seq(900, 1500, 100), seq(1750, 3500, 250)) # RS-1 grid
REF_BARS      <- c(0.5, 0.6, 0.7, 0.8)
MIN_PLAYERS   <- 30L
MIN_SHOTS_PUBLISH <- 250L                  # defenders listed with intervals
RUN_KIND      <- if (N_BOOT_GAMES >= 500L) "full" else "reduced"

t_start <- Sys.time()
PROJECT_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f) == 1L) normalizePath(file.path(dirname(normalizePath(f)), ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(getwd(), winslash = "/", mustWork = FALSE)
})
setwd(PROJECT_ROOT)
if (!file.exists("rapm_engine.R")) stop("Run from the NBA Analytics project root.")
suppressPackageStartupMessages({ library(jsonlite); library(data.table); library(Matrix) })
source(file.path("R", "defensive_onoff.R"))
source(file.path("R", "adjusted_defence.R"))

CACHE <- "cache"
say <- function(...) message(sprintf("[%s] ", format(Sys.time(), "%H:%M:%S")), sprintf(...))
say("Adjusted defence study (%s run): seasons %s, %d game resamples, seed %d",
    RUN_KIND, paste(SEASONS, collapse = ","), N_BOOT_GAMES, SEED)

# ==============================================================================
# 1. Data
# ==============================================================================
LINEUP_COLS <- c(paste0("off_player_", 1:5), paste0("def_player_", 1:5))
load_poss <- function(s) {
  a <- file.path(CACHE, sprintf("nba_possessions_%d.rds", s))
  b <- file.path(CACHE, sprintf("ds2_poss_%d.rds", s))
  x <- if (file.exists(a)) readRDS(a)$possessions else if (file.exists(b)) readRDS(b) else
    stop(sprintf("no possession table with lineups for %d in %s", s, CACHE))
  x <- as.data.frame(x)
  miss <- setdiff(c("game_id", "period", "offense_team_id", "defense_team_id",
                    "start_seconds_remaining", "end_seconds_remaining", LINEUP_COLS), names(x))
  if (length(miss)) stop(sprintf("possessions %d lack: %s", s, paste(miss, collapse = ", ")))
  x
}
load_names <- function() {
  f <- file.path(CACHE, sprintf("nba_possessions_%d.rds", CUR_SEASON))
  fn <- readRDS(f)$full_names
  setNames(as.character(fn$player_name), as.character(fn$player_id))
}

prep_season <- function(s) {
  sh <- as.data.frame(readRDS(file.path(CACHE, sprintf("drs_shots_%d.rds", s))))
  if (!all(unique(sh$season) == s)) stop(sprintf("shots season column drifted for %d", s))
  po <- load_poss(s)
  sh <- sh[substr(as.character(sh$game_id), 1, 3) == "002", , drop = FALSE]
  po <- po[substr(as.character(po$game_id), 1, 3) == "002", , drop = FALSE]
  sh$secs <- clock_to_seconds(sh$clock)
  sh$made <- sh$shot_result == "Made"
  sh$zone <- classify_shot_zone(sh$x_legacy, sh$y_legacy, sh$shot_value)
  pid <- join_shots_to_possessions(sh, po)
  D <- sapply(1:5, function(k) as.character(po[[paste0("def_player_", k)]])[pid])
  O <- sapply(1:5, function(k) as.character(po[[paste0("off_player_", k)]])[pid])
  full <- !is.na(pid) & rowSums(is.na(D)) == 0 & rowSums(is.na(O)) == 0
  usable <- full & !is.na(sh$zone)
  audit <- list(season = s, regular_season_shots = nrow(sh), shots_zone_missing = sum(is.na(sh$zone)),
    shots_without_possession_match = sum(is.na(pid)),
    shots_with_incomplete_lineup = sum(!is.na(pid) & !full),
    shots_used = sum(usable), share_used = round(sum(usable) / nrow(sh), 4),
    regular_season_games = length(unique(sh$game_id[usable])))
  sh <- sh[usable, , drop = FALSE]; D <- D[usable, , drop = FALSE]; O <- O[usable, , drop = FALSE]
  players <- sort(unique(c(as.vector(D), as.vector(O))))
  X <- build_player_design(D, O, players)
  Y <- sapply(DEF_ZONES, function(z) as.numeric(sh$zone == z))
  list(season = s, game_id = as.character(sh$game_id), zone = sh$zone, made = as.numeric(sh$made),
       def_team = as.character(po$defense_team_id[pid[usable]]),
       X = X, Y = Y, players = players, audit = audit, poss = po)
}

# ==============================================================================
# 2. Fits
# ==============================================================================
MODELS <- c(paste0("det_adj_player_", DEF_ZONES), paste0("con_adj_player_", DEF_ZONES))
model_zone <- function(m) sub("^(det|con)_adj_player_", "", m)
model_rows <- function(d, m, keep = rep(TRUE, length(d$zone))) {
  if (startsWith(m, "det_")) keep else keep & d$zone == model_zone(m)
}
model_y <- function(d, m) if (startsWith(m, "det_")) d$Y[, model_zone(m)] else d$made

# Cross-validated lambda for every model; prior: named list of beta0 vectors.
cv_season <- function(d, prior = NULL) {
  folds <- game_folds(d$game_id, 5L, SEED)
  out <- list()
  det <- paste0("det_adj_player_", DEF_ZONES)
  B0 <- if (is.null(prior)) NULL else sapply(det, function(m) prior[[m]])
  cvs <- ridge_cv(d$X, d$Y, folds, LAMBDAS, B0)
  for (i in seq_along(det)) out[[det[i]]] <- cvs[[i]]
  for (z in DEF_ZONES) {
    m <- paste0("con_adj_player_", z); r <- d$zone == z
    out[[m]] <- ridge_cv(d$X[r, , drop = FALSE], d$made[r], folds[r], LAMBDAS,
                         if (is.null(prior)) NULL else prior[[m]])[[1]]
  }
  out
}

# Fit every model on a subset of games (weights w per row; NULL = all rows).
fit_all <- function(d, lambdas, w = NULL, prior = NULL) {
  if (is.null(w)) w <- rep(1, nrow(d$X))
  out <- list()
  # location models share one design: one weighted cross-product
  k <- w > 0
  Xk <- d$X[k, , drop = FALSE]; wk <- w[k]
  XtX <- Matrix::crossprod(Xk, Xk * wk)
  for (z in DEF_ZONES) {
    m <- paste0("det_adj_player_", z); y <- d$Y[k, z]
    mu <- sum(wk * y) / sum(wk)
    out[[m]] <- ridge_solve(XtX, Matrix::crossprod(Xk, wk * (y - mu)), lambdas[[m]],
                            if (is.null(prior)) NULL else prior[[m]])
  }
  for (z in DEF_ZONES) {
    m <- paste0("con_adj_player_", z)
    out[[m]] <- ridge_fit_rows(d$X[d$zone == z, , drop = FALSE], d$made[d$zone == z], lambdas[[m]],
                               w[d$zone == z], if (is.null(prior)) NULL else prior[[m]])$beta
  }
  out
}
d_part <- function(beta, players) setNames(beta[seq_along(players)], players)
align_prior <- function(fit_prev, players_prev, players_now) {
  lapply(fit_prev, function(b) {
    pD <- setNames(b[seq_along(players_prev)], players_prev)
    pO <- setNames(b[length(players_prev) + seq_along(players_prev)], players_prev)
    v <- c(unname(pD[players_now]), unname(pO[players_now])); v[is.na(v)] <- 0; v
  })
}

data_by <- list(); cv_by <- list(); fit_by <- list(); lam_by <- list(); audit <- list()
for (s in SEASONS) {
  d <- prep_season(s)
  say("Season %d: %d shots used of %d, %d players, %d games", s, d$audit$shots_used,
      d$audit$regular_season_shots, length(d$players), d$audit$regular_season_games)
  cv <- cv_season(d)
  lam <- lapply(cv, `[[`, "lambda")
  fit_by[[as.character(s)]] <- fit_all(d, lam)
  data_by[[as.character(s)]] <- d; cv_by[[as.character(s)]] <- cv; lam_by[[as.character(s)]] <- lam
  audit[[as.character(s)]] <- d$audit
  say("Season %d lambdas: %s", s, paste(sprintf("%s=%g", sub("_adj_player", "", names(lam)), unlist(lam)), collapse = " "))
}

# ==============================================================================
# 3. Bootstrap intervals by game, current season
# ==============================================================================
dc <- data_by[[as.character(CUR_SEASON)]]
games_cur <- sort(unique(dc$game_id)); gi_row <- match(dc$game_id, games_cur)
set.seed(SEED)
boot_coef <- lapply(MODELS, function(m) matrix(NA_real_, length(dc$players), N_BOOT_GAMES))
names(boot_coef) <- MODELS
for (b in seq_len(N_BOOT_GAMES)) {
  mult <- tabulate(sample.int(length(games_cur), length(games_cur), replace = TRUE), length(games_cur))
  fb <- fit_all(dc, lam_by[[as.character(CUR_SEASON)]], w = mult[gi_row])
  for (m in MODELS) boot_coef[[m]][, b] <- fb[[m]][seq_along(dc$players)]
  if (b %% 50 == 0) say("Game bootstrap %d / %d", b, N_BOOT_GAMES)
}
names_map <- load_names()
n_on_cur <- Matrix::colSums(dc$X[, seq_along(dc$players)])
def_team_cur <- local({
  D <-dc$X[, seq_along(dc$players)]
  # most frequent defence for each defender (traded players: the team he faced most shots for)
  tt <- tapply(seq_len(nrow(D)), dc$def_team, function(r) Matrix::colSums(D[r, , drop = FALSE]))
  M <- do.call(cbind, tt); colnames(M) <- names(tt)
  colnames(M)[max.col(M, ties.method = "first")]
})
team_map_cur <- readRDS(file.path(CACHE, sprintf("nba_possessions_%d.rds", CUR_SEASON)))$team_map
pub <- which(n_on_cur >= MIN_SHOTS_PUBLISH)
defenders <- lapply(pub, function(j) {
  pid <- dc$players[j]
  est <- lapply(MODELS, function(m) {
    q <- quantile(boot_coef[[m]][j, ], c(0.025, 0.975), na.rm = TRUE)
    list(estimate = round(100 * fit_by[[as.character(CUR_SEASON)]][[m]][j], 3),
         lo = round(100 * q[[1]], 3), hi = round(100 * q[[2]], 3))
  })
  names(est) <- MODELS
  list(player_id = pid, player_name = unname(names_map[pid]),
       team = unname(team_map_cur[def_team_cur[j]]), opp_shots_on_floor = n_on_cur[[j]],
       estimates_pct_points = est)
})
excl0 <- vapply(MODELS, function(m) {
  lo <- apply(boot_coef[[m]][pub, , drop = FALSE], 1, quantile, 0.025, na.rm = TRUE)
  hi <- apply(boot_coef[[m]][pub, , drop = FALSE], 1, quantile, 0.975, na.rm = TRUE)
  mean(lo > 0 | hi < 0)
}, 0)

# ==============================================================================
# 4. Reliability: split-half by game, one season and prior-informed
# ==============================================================================
make_W <- function(n, seed) {
  set.seed(seed)
  W <- matrix(0, nrow = n, ncol = N_BOOT_REL)
  for (b in seq_len(N_BOOT_REL)) W[, b] <- tabulate(sample.int(n, n, replace = TRUE), n)
  W
}
crossings_of <- function(tc) list(
  split_half     = lapply(REF_BARS, function(b) cross_summary(GRID_SHOTS, tc$curve$r, tc$boot, b)),
  spearman_brown = lapply(REF_BARS, function(b) cross_summary(GRID_SHOTS, tc$curve$r_sb, sb(tc$boot), b, scale = 2)))
best_of <- function(cv) {
  c0 <- cv[is.finite(cv$r), ]
  if (!nrow(c0)) return(NULL)
  i <- which.max(c0$r)
  list(max_r = round(c0$r[i], 4), at_n = c0$n[i], n_players = c0$n_players[i],
       r_sb = if (!is.null(c0$r_sb)) round(c0$r_sb[i], 4) else NULL)
}
df_rows <- function(d) lapply(seq_len(nrow(d)), function(i) as.list(d[i, , drop = FALSE]))
reached <- function(cx, bar) !is.null(cx$split_half[[which(REF_BARS == bar)]]$point)

reliability <- list(); prior_inf <- list()
for (s in REL_SEASONS) {
  d <- data_by[[as.character(s)]]; lam <- lam_by[[as.character(s)]]
  h <- odd_even_games(d$game_id)
  wA <- as.numeric(h == "A"); wB <- as.numeric(h == "B")
  fA <- fit_all(d, lam, wA); fB <- fit_all(d, lam, wB)
  np <- length(d$players); Dc <- seq_len(np)
  nA <- Matrix::colSums(d$X[h == "A", Dc]); nB <- Matrix::colSums(d$X[h == "B", Dc])
  W <- make_W(np, SEED)
  rel_s <- list()
  for (m in MODELS) {
    tc <- threshold_curve(fA[[m]][Dc], fB[[m]][Dc], nA, nB, GRID_SHOTS, W, MIN_PLAYERS)
    cx <- crossings_of(tc)
    rel_s[[m]] <- list(lambda = lam[[m]], split_half = df_rows(tc$curve), crossings = cx,
      best = best_of(tc$curve), reaches_0_5 = reached(cx, 0.5), reaches_0_7 = reached(cx, 0.7))
  }
  reliability[[as.character(s)]] <- list(season = s, halves_games = c(A = sum(!duplicated(d$game_id[h == "A"])),
    B = sum(!duplicated(d$game_id[h == "B"]))), measures = rel_s)
  say("Season %d split-half done", s)

  # prior-informed: previous season's full estimate as beta0
  ps <- as.character(s - 1L)
  if (!is.null(fit_by[[ps]])) {
    prior <- align_prior(fit_by[[ps]], data_by[[ps]]$players, d$players)
    cvp <- cv_season(d, prior); lamp <- lapply(cvp, `[[`, "lambda")
    pA <- fit_all(d, lamp, wA, prior); pB <- fit_all(d, lamp, wB, prior)
    has_prior <- vapply(seq_len(np), function(j) any(prior[[1]][j] != 0), TRUE)
    pri_s <- list()
    for (m in MODELS) {
      t1 <- threshold_curve(pA[[m]][Dc], fB[[m]][Dc], nA, nB, GRID_SHOTS, W, MIN_PLAYERS)
      t2 <- threshold_curve(pB[[m]][Dc], fA[[m]][Dc], nB, nA, GRID_SHOTS, W, MIN_PLAYERS)
      cur <- t1$curve; cur$r <- (t1$curve$r + t2$curve$r) / 2
      cur$r_lo <- NA_real_; cur$r_hi <- NA_real_
      bm <- (t1$boot + t2$boot) / 2
      for (gi in seq_len(nrow(cur))) { q <- q95(bm[gi, ]); cur$r_lo[gi] <- q[1]; cur$r_hi[gi] <- q[2] }
      cur$sb_sample <- NULL; cur$r_sb <- NULL; cur$r_sb_lo <- NULL; cur$r_sb_hi <- NULL
      cx <- list(cross_half = lapply(REF_BARS, function(b) cross_summary(GRID_SHOTS, cur$r, bm, b)))
      naive <- threshold_curve(pA[[m]][Dc], pB[[m]][Dc], nA, nB, GRID_SHOTS, W, MIN_PLAYERS)
      plain <- reliability[[as.character(s)]]$measures[[m]]
      pri_s[[m]] <- list(lambda = lamp[[m]], lambda_cv_at_edge = cvp[[m]]$at_edge,
        cross_half = df_rows(cur), crossings = cx,
        best = best_of(cur), reaches_0_5 = !is.null(cx$cross_half[[1]]$point),
        reaches_0_7 = !is.null(cx$cross_half[[3]]$point),
        naive_both_halves_with_prior_overstated = best_of(naive$curve),
        plain_split_half_best = plain$best)
    }
    prior_inf[[as.character(s)]] <- list(season = s, prior_season = s - 1L,
      defenders_with_prior = sum(has_prior), defenders = np, measures = pri_s)
    say("Season %d prior-informed done", s)
  }
}

# ==============================================================================
# 5. Inseparable players, current season
# ==============================================================================
po <- dc$poss
both <- rbind(
  data.frame(team = po$offense_team_id, setNames(po[, paste0("off_player_", 1:5)], paste0("p", 1:5))),
  data.frame(team = po$defense_team_id, setNames(po[, paste0("def_player_", 1:5)], paste0("p", 1:5))))
ov <- onfloor_overlap(both$team, both[, paste0("p", 1:5)], min_share = 0.9, min_poss = 300L)
grp <- overlap_groups(ov$player_a, ov$player_b)
inseparable <- lapply(seq_len(nrow(ov)), function(i) list(
  team = unname(team_map_cur[ov$team_id[i]]),
  player_a = list(id = ov$player_a[i], name = unname(names_map[ov$player_a[i]]), possessions = ov$poss_a[i]),
  player_b = list(id = ov$player_b[i], name = unname(names_map[ov$player_b[i]]), possessions = ov$poss_b[i]),
  possessions_together = ov$poss_together[i], share_of_smaller = round(ov$share_of_smaller[i], 4)))
say("Inseparable pairs: %d in %d groups", nrow(ov), length(grp))

# ==============================================================================
# 6. Results
# ==============================================================================
label_of <- function(m) sprintf("%s, adjusted, player: %s",
  if (startsWith(m, "det_")) "Deterrence" else "Contest", DEF_ZONE_LABELS[[model_zone(m)]])
cur_rel <- reliability[[as.character(CUR_SEASON)]]$measures
cur_pri <- prior_inf[[as.character(CUR_SEASON)]]$measures
x05 <- function(cx) {
  c5 <- cx[[which(REF_BARS == 0.5)]]
  list(point = c5$point, lo = c5$lo, hi = c5$hi, share_not_reached = round(c5$share_not_reached, 3))
}
summary_rows <- lapply(MODELS, function(m) {
  full_rel <- reliability[[as.character(CUR_SEASON - 1L)]]$measures[[m]]
  full_pri <- prior_inf[[as.character(CUR_SEASON - 1L)]]$measures[[m]]
  cross_05 <- list(current = x05(cur_rel[[m]]$crossings$split_half),
    last_full_season = x05(full_rel$crossings$split_half),
    current_prior_informed = x05(cur_pri[[m]]$crossings$cross_half),
    last_full_season_prior_informed = x05(full_pri$crossings$cross_half))
  list(key = m, label = label_of(m), family = if (startsWith(m, "det_")) "deterrence" else "contest",
       zone = model_zone(m),
       current = list(best = cur_rel[[m]]$best, reaches_0_5 = cur_rel[[m]]$reaches_0_5, reaches_0_7 = cur_rel[[m]]$reaches_0_7,
                      lambda = cur_rel[[m]]$lambda),
       current_prior_informed = list(best = cur_pri[[m]]$best, reaches_0_5 = cur_pri[[m]]$reaches_0_5,
                                     reaches_0_7 = cur_pri[[m]]$reaches_0_7),
       last_full_season = list(best = full_rel$best, reaches_0_5 = full_rel$reaches_0_5, reaches_0_7 = full_rel$reaches_0_7),
       last_full_season_prior_informed = list(best = full_pri$best, reaches_0_5 = full_pri$reaches_0_5,
                                              reaches_0_7 = full_pri$reaches_0_7),
       crossing_0_5_per_half = cross_05,
       share_of_listed_defenders_interval_excludes_zero = round(excl0[[m]], 4))
})
names(summary_rows) <- MODELS
any_pass <- function(field, bar) any(vapply(summary_rows, function(x) isTRUE(x[[field]][[paste0("reaches_", sub("\\.", "_", bar))]]), TRUE))
verdict <- list(
  one_season_reaches_0_5 = any_pass("current", "0.5") || any_pass("last_full_season", "0.5"),
  one_season_reaches_0_7 = any_pass("current", "0.7") || any_pass("last_full_season", "0.7"),
  prior_informed_reaches_0_5 = any_pass("current_prior_informed", "0.5") || any_pass("last_full_season_prior_informed", "0.5"),
  prior_informed_reaches_0_7 = any_pass("current_prior_informed", "0.7") || any_pass("last_full_season_prior_informed", "0.7"))
# Proposed minimums (RS-1 method: the split-half crossing point, opponent shots
# on the floor per half). The full season 2025-26 is the reference because the
# 2026-27 points rest on few defenders; owner to confirm.
recommended <- unname(lapply(summary_rows, function(x) {
  ref <- x$crossing_0_5_per_half$last_full_season
  list(key = x$key, label = x$label, unit = "opponent shots faced while on the floor, per half",
       early_read = list(bar = 0.5, proposed_minimum = ref$point, interval_lo = ref$lo, interval_hi = ref$hi,
                         share_of_resamples_not_reaching = ref$share_not_reached, reference_season = "2025-26"),
       ranked = list(bar = 0.7, proposed_minimum = NULL, note = "not reached in any season or variant tested"),
       status = "proposed, owner to confirm; not used by any page")
}))
verdict$ship_adjusted_view <- isTRUE(verdict$one_season_reaches_0_7) || isTRUE(verdict$prior_informed_reaches_0_7)

cv_json <- lapply(names(cv_by), function(s) lapply(cv_by[[s]], function(c)
  list(lambda = c$lambda, at_edge = c$at_edge, mse = signif(c$mse, 7))))
names(cv_json) <- names(cv_by)

runtime_min <- as.numeric(difftime(Sys.time(), t_start, units = "mins"))
results <- list(
  issue = "front-office#338", study_of = "front-office#335 (RS-1) reliability rule",
  note = "Study only. No page shows an adjusted value; the adjusted view (front-office#337 chart) ships only if a measure passes the reliability rule.",
  run = RUN_KIND, run_date = format(Sys.Date()),
  settings = list(current_season = CUR_SEASON, current_season_label = "2026-27", seasons_loaded = SEASONS,
    reliability_seasons = REL_SEASONS, seed = SEED, n_boot_games = N_BOOT_GAMES, n_boot_reliability = N_BOOT_REL,
    lambda_grid = LAMBDAS, cv_folds = 5L, grid_shots = GRID_SHOTS, reference_bars = REF_BARS,
    min_players_per_point = MIN_PLAYERS, min_opp_shots_listed = MIN_SHOTS_PUBLISH, zones = DEF_ZONES),
  model = list(
    form = "linear-probability ridge, y centred on its mean, penalty lambda * ||beta - beta0||^2 (beta0 = 0 plain; previous season's estimate prior-informed)",
    inputs = "five defenders (D:<player>) and five offensive players (O:<player>) on the floor for each opponent field-goal attempt, 0/1",
    location = "one model per zone, outcome = shot came from the zone; separate cross-validated lambda per zone because base rates and noise differ by zone; the five share one design",
    contest = "one model per zone on that zone's shots, outcome = made",
    units = "coefficients are percentage-point shifts while the defender is on the floor, against an average defender",
    lambda_selection = "5-fold cross-validation over whole games, held-out mean squared error",
    intervals = "bootstrap over games of the current season, 2.5 and 97.5 percentiles"),
  halving_method = paste(
    "Odd/even games in schedule order (NBA game id), as RS-1 and NBA_analytics#253. The model is fitted jointly on",
    "all games, so the split is league-wide: odd-numbered games of the season form half A, even-numbered half B,",
    "and each half is refitted at the season's lambda. Agreement is the Pearson r of the two halves' estimates among",
    "defenders with at least n on-floor opponent shots in each half."),
  prior_test_method = paste(
    "Prior-informed ridge: shrink toward the previous season's estimate instead of zero, lambda cross-validated",
    "again. The prior-informed estimate from one half is correlated with the plain estimate from the other half",
    "(which the prior never touches), both directions averaged, as RS-1 correlates its starting-estimate blend",
    "with the rest of the season. Both halves fitted with the same prior would overstate agreement; that number",
    "is reported only as naive_both_halves_with_prior_overstated."),
  data_audit = unname(audit), lambda_cv = cv_json,
  verdict = verdict, summary = summary_rows, recommended_minimums = recommended,
  reliability_one_season = reliability, reliability_prior_informed = prior_inf,
  inseparable = list(rule = "teammates sharing the floor in >= 90% of the smaller player's possessions (offence and defence), smaller player >= 300 possessions, 2026-27 regular season",
                     pairs = inseparable, n_pairs = length(inseparable),
                     groups = lapply(grp, function(g) unname(names_map[g])), n_groups = length(grp)),
  defenders = list(season = "2026-27", min_opp_shots_on_floor = MIN_SHOTS_PUBLISH, n = length(defenders),
                   players = defenders),
  runtime_minutes = round(runtime_min, 2))
dir.create(file.path("docs", "research"), showWarnings = FALSE, recursive = TRUE)
out <- file.path("docs", "research", "adjusted_defence_study_results.json")
writeLines(toJSON(results, auto_unbox = TRUE, digits = 4, null = "null", na = "null", pretty = TRUE), out)

# Page summary: only what the Defense methodology page prints.
page <- list(issue = "front-office#338", run = RUN_KIND, run_date = format(Sys.Date()),
  results_file = "docs/research/adjusted_defence_study_results.json",
  current_season_label = "2026-27", last_full_season_label = "2025-26",
  shots_used = list(current = audit[[as.character(CUR_SEASON)]]$shots_used,
                    last_full = audit[[as.character(CUR_SEASON - 1L)]]$shots_used),
  games = list(current = audit[[as.character(CUR_SEASON)]]$regular_season_games,
               last_full = audit[[as.character(CUR_SEASON - 1L)]]$regular_season_games),
  n_boot_games = N_BOOT_GAMES, verdict = verdict,
  measures = unname(lapply(summary_rows, function(x) list(key = x$key, label = x$label, family = x$family, zone = x$zone,
    lambda = x$current$lambda,
    current_best = x$current$best, last_full_best = x$last_full_season$best,
    current_prior_best = x$current_prior_informed$best, last_full_prior_best = x$last_full_season_prior_informed$best,
    x05 = lapply(x$crossing_0_5_per_half, function(c) c$point),
    reaches_0_5_any = isTRUE(x$current$reaches_0_5) || isTRUE(x$last_full_season$reaches_0_5) ||
      isTRUE(x$current_prior_informed$reaches_0_5) || isTRUE(x$last_full_season_prior_informed$reaches_0_5),
    reaches_0_7_any = isTRUE(x$current$reaches_0_7) || isTRUE(x$last_full_season$reaches_0_7) ||
      isTRUE(x$current_prior_informed$reaches_0_7) || isTRUE(x$last_full_season_prior_informed$reaches_0_7)))),
  inseparable = list(n_pairs = length(inseparable), n_groups = length(grp),
    pairs = lapply(inseparable, function(p) list(team = p$team, a = p$player_a$name, b = p$player_b$name,
                                                 share = p$share_of_smaller))))
writeLines(toJSON(page, auto_unbox = TRUE, digits = 4, null = "null", na = "null", pretty = TRUE),
           file.path("web", "lib", "adjustedDefenceStudy.json"))
say("Done in %.1f minutes (%s run). Wrote %s and web/lib/adjustedDefenceStudy.json", runtime_min, RUN_KIND, out)
