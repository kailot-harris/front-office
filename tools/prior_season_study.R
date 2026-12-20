# ==============================================================================
# tools/prior_season_study.R - does starting each team from last season's rating,
# instead of from the league average, improve game forecasts, and for how many
# games does last season still matter? (NBA_analytics#563; skill stat-study v1.2)
#
# Research only, and a BACKTEST throughout: nothing here is a ledger forecast and
# nothing feeds the pipeline or the site. Builds on #559 (R/q13_forecast.R,
# tools/q13_forecast_study.R): same team-game tables, same full-game rating, same
# home-record baseline. Reads the #559 team-game tables (cache/ps563/tg_<season>.rds,
# copies of that study's cache/q13 files), the ledger and the box-score cache
# read-only; writes only cache/ps563/ (gitignored) and docs/research/prior_season_*.
#
# Phases (PS_PHASE):
#   rules    no rating, no score: seasons, franchise matching, which team-seasons have
#            a previous season, game counts per set, search bounds.
#   fit      fit seasons only. Season-to-season correlations and the crossover game,
#            leave-one-season-out scores, look-ahead tests, frozen constants.
#   holdout  scores 2024-25 and 2025-26 once with the frozen constants; shows 2026-27.
#            Refuses to run twice. PS_DRY=1 rehearses it on 2022-23 and 2023-24.
#
# Seed 563 (issue number).
# Usage: PS_PHASE=rules|fit|holdout Rscript tools/prior_season_study.R
#   PS_N_BOOT     resamples for scores (default 2000); descriptive work uses half of it
#   PS_TG_DIR     team-game tables (default cache/ps563)
#   PS_PRIMARY    primary checkout, read only (default "../../NBA Analytics")
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R")
source("R/q13_forecast.R")
source("R/prior_season.R")
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
LEDGER_FNS <- new.env()
sys.source("tools/build_forecast_ledger.R", envir = LEDGER_FNS)   # defines functions only

PHASE <- Sys.getenv("PS_PHASE", "")
if (!PHASE %in% c("rules", "fit", "holdout")) stop("Set PS_PHASE to rules, fit or holdout")
SEED <- 563L
N_BOOT <- as.integer(Sys.getenv("PS_N_BOOT", "2000"))
N_BOOT_DESC <- max(50L, N_BOOT %/% 2L)
TG_DIR <- Sys.getenv("PS_TG_DIR", file.path("cache", "ps563"))
PRIMARY <- Sys.getenv("PS_PRIMARY", file.path("..", "..", "NBA Analytics"))
LEDGER_PATH <- file.path(PRIMARY, "web", "public", "data", "forecast_ledger.json")
OWN <- file.path("cache", "ps563")
OUT <- file.path("docs", "research")
RULES_JSON <- file.path(OUT, "prior_season_rules.json")
FIT_JSON <- file.path(OUT, "prior_season_study_results.json")
FROZEN_JSON <- file.path(OUT, "prior_season_frozen.json")
HOLD_JSON <- file.path(OUT, "prior_season_holdout_results.json")
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
t_start <- Sys.time()
TIED_DROPPED <- ""

Q13_RULES <- fromJSON(file.path(OUT, "q13_forecast_rules.json"), simplifyVector = TRUE)
Q13_FROZEN <- fromJSON(file.path(OUT, "q13_forecast_frozen.json"), simplifyVector = TRUE)
Q13_FIT <- fromJSON(file.path(OUT, "q13_forecast_study_results.json"), simplifyVector = TRUE)
FIT <- as.integer(Q13_RULES$seasons$fit)
HOLDOUT <- c(2025L, 2026L)
CURRENT <- 2027L
WARMUP <- c(2006L, 2013L, 2017L)          # loaded only as previous seasons / Elo warm-up; never scored
if (any(FIT %in% c(HOLDOUT, CURRENT, 2020L, WARMUP))) stop("season lists overlap")

# ---- Rules fixed before any forecast is scored ---------------------------------------
EARLY_GAMES <- 20L         # "first 20 games": either team has played fewer than 20 games before this one
GRID_MAX <- 41L
MIN_UNITS <- 30L
MIN_PRIOR_GAMES <- 20L     # a previous season counts for a team only with >= 20 regular games passing the checks
MODELS <- c(a_shrunk = "#559 full-game rating times n / (n + k), toward the league average (reference)",
            b_prior = "toward rho x last season's final rating, prior worth m games",
            c_fade = "as b, the prior's pull fading as exp(-n / tau)",
            d_elo = "plain Elo carried across seasons, pulled toward 1500 by a fitted share between seasons")
REFS <- c("a_shrunk", "home_record")
BOUNDS <- list(rho = c(0, 1.5), m = c(0.5, 400), tau = c(1, 1000), elo_K = c(1, 80), elo_H = c(0, 250), elo_pull = c(0, 1))

# ---- Loading --------------------------------------------------------------------------
load_tg <- function(seasons) {
  do.call(rbind, lapply(seasons, function(s) {
    f <- file.path(TG_DIR, sprintf("tg_%d.rds", s))
    if (!file.exists(f)) stop("missing team-game table ", f, "; this script does not download or rebuild")
    t <- readRDS(f)$tg
    t$season <- s
    t$fr <- ps_franchise(t$team)
    t$pf <- t$off_pts_q13 + t$off_pts_q4_all; t$nf <- t$off_poss_q13 + t$off_poss_q4_all
    t$pa <- t$def_pts_q13 + t$def_pts_q4_all; t$na <- t$def_poss_q13 + t$def_poss_q4_all
    t[, c("season", "game_id", "game_date", "season_type", "team", "opp", "fr", "home", "final_for", "final_against",
          "periods", "pf", "nf", "pa", "na")]
  }))
}
tg_md5 <- function(seasons) setNames(lapply(seasons, function(s) unname(tools::md5sum(file.path(TG_DIR, sprintf("tg_%d.rds", s))))), seasons)

# walk-forward rating, games so far, and last season's final rating (franchise-matched)
add_ratings <- function(tg) {
  key <- paste(tg$season, tg$team)
  P <- qf_prior_sums(key, tg$game_date, tg[, c("pf", "nf", "pa", "na")])
  tg$r <- qf_rating(P[, 1], P[, 2], P[, 3], P[, 4], empty = 0)
  tg$n_prior <- P[, "n_prior"]
  fin <- ps_season_finals(tg$season, tg$fr, tg$season_type, tg$pf, tg$nf, tg$pa, tg$na)
  fin <- fin[fin$games >= MIN_PRIOR_GAMES, ]
  m <- match(paste(tg$season - 1L, tg$fr), paste(fin$season, fin$team))
  tg$prior <- fin$rating[m]
  tg$prior_games <- fin$games[m]
  tg
}

game_table <- function(tg) {
  h <- tg[tg$home, ]; a <- tg[!tg$home, ]
  a <- a[match(h$game_id, a$game_id), ]
  if (anyNA(a$game_id)) stop("a game without an away row")
  tied <- h$final_for == h$final_against   # a final score the release has wrong (2005-06 warm-up only); no winner
  if (any(tied & h$season %in% c(FIT, HOLDOUT, CURRENT))) stop("tied final score in a scored season")
  TIED_DROPPED <<- paste(sprintf("%s %s %s@%s", h$game_id, h$game_date, a$team, h$team)[tied], collapse = "; ")
  h <- h[!tied, ]; a <- a[!tied, ]
  g <- data.frame(season = h$season, game_id = h$game_id, game_date = h$game_date, season_type = h$season_type,
                  home = h$team, away = a$team, home_fr = h$fr, away_fr = a$fr,
                  home_points = h$final_for, away_points = a$final_for,
                  home_win = as.numeric(h$final_for > h$final_against), n_home = h$n_prior, n_away = a$n_prior,
                  rh = h$r, ra = a$r, ph = h$prior, pa = a$prior, stringsAsFactors = FALSE)
  g$has_prior <- !is.na(g$ph) & !is.na(g$pa)
  g[order(g$season, g$game_date, g$game_id), ]
}

prev_rate_table <- function(tg_prev_seasons) {
  r <- as.list(setNames(Q13_RULES$previous_season_home_win_share$rate, Q13_RULES$previous_season_home_win_share$season))
  for (s in tg_prev_seasons) {        # home win share of season s - 1 from its play-by-play finals
    t <- load_tg(s - 1L); t <- t[t$home & t$season_type == 2L & t$final_for != t$final_against, ]
    r[[as.character(s)]] <- mean(t$final_for > t$final_against)
  }
  r
}
home_record_baseline <- function(g, prev_rate) {
  out <- numeric(nrow(g))
  for (s in unique(g$season)) {
    i <- which(g$season == s)
    if (is.null(prev_rate[[as.character(s)]])) { out[i] <- NA_real_; next }   # warm-up seasons: not scored
    start <- as.POSIXct(paste(g$game_date[i], "00:00:00"), tz = "UTC")
    res <- data.frame(home_team = g$home[i], away_team = g$away[i], home_won = g$home_win[i] == 1,
                      game_start = start, stringsAsFactors = FALSE)
    out[i] <- LEDGER_FNS$baseline_home_record(g$home[i], g$away[i], start, res, prev_rate[[as.character(s)]])
  }
  out
}

# ---- Candidates ----------------------------------------------------------------------
est_b <- function(g, th, fade) {
  tau <- if (fade) th[["tau"]] else Inf
  list(h = ps_blend(g$rh, g$n_home, g$ph, th[["m"]], th[["rho"]], tau),
       a = ps_blend(g$ra, g$n_away, g$pa, th[["m"]], th[["rho"]], tau))
}
prob_b <- function(g, th, fade) { e <- est_b(g, th, fade); plogis(th[["intercept"]] + th[["slope"]] * (e$h - e$a)) }

fit_blend <- function(g, fade) {
  y <- g$home_win
  unpack <- function(x) {
    th <- c(rho = x[1], m = exp(x[2]), intercept = x[3], slope = x[4])
    if (fade) th <- c(th, tau = exp(x[5]))
    th
  }
  obj <- function(x) mean(qf_logloss(prob_b(g, unpack(x), fade), y))
  lo <- c(BOUNDS$rho[1], log(BOUNDS$m[1]), -3, 0); hi <- c(BOUNDS$rho[2], log(BOUNDS$m[2]), 3, 1)
  starts <- list(c(0.5, log(10), 0.4, 0.1), c(0.9, log(30), 0.4, 0.1))
  if (fade) { lo <- c(lo, log(BOUNDS$tau[1])); hi <- c(hi, log(BOUNDS$tau[2])); starts <- lapply(starts, c, log(20)) }
  best <- NULL
  for (s0 in starts) {
    o <- optim(s0, obj, method = "L-BFGS-B", lower = lo, upper = hi)
    if (is.null(best) || o$value < best$value) best <- o
  }
  c(unpack(best$par), train_logloss = best$value, converged = best$convergence == 0)
}

fit_elo <- function(gall, train) {
  y <- gall$home_win[train]
  obj <- function(x) mean(qf_logloss(ps_elo(gall, x[1], x[2], x[3])[train], y))
  lo <- c(BOUNDS$elo_K[1], BOUNDS$elo_H[1], BOUNDS$elo_pull[1]); hi <- c(BOUNDS$elo_K[2], BOUNDS$elo_H[2], BOUNDS$elo_pull[2])
  o <- optim(c(20, 60, 0.25), obj, method = "L-BFGS-B", lower = lo, upper = hi)
  c(K = o$par[1], H = o$par[2], pull = o$par[3], train_logloss = o$value, converged = o$convergence == 0)
}

fit_a <- function(tg, g, train_seasons) {
  reg <- tg[tg$season_type == 2L & tg$season %in% train_seasons, ]
  M <- qf_half_matrices(paste(reg$season, reg$team), as.numeric(reg$game_date), reg$pf, reg$nf, reg$pa, reg$na, GRID_MAX)
  cv <- qf_curve(M, NULL, MIN_UNITS)
  k <- qf_fit_k(cv$n, cv$r)
  tr <- g$season %in% train_seasons & g$season_type == 2L
  d <- qf_rel(g$n_home, k) * g$rh - qf_rel(g$n_away, k) * g$ra
  co <- qf_fit_map(d[tr], g$home_win[tr])
  c(k = k, co)
}
prob_a <- function(g, th) qf_predict(th, qf_rel(g$n_home, th[["k"]]) * g$rh - qf_rel(g$n_away, th[["k"]]) * g$ra)

# ---- Scoring ---------------------------------------------------------------------------
# Paired differences (model minus reference; negative = the model scored better) with two
# intervals: game bootstrap (games resampled) and date block (whole dates resampled).
score_block <- function(P, y, dates, label, refs = REFS, n_boot = N_BOOT) {
  refs <- intersect(refs, colnames(P))
  B <- sapply(colnames(P), function(m) qf_brier(P[, m], y))
  L <- sapply(colnames(P), function(m) qf_logloss(P[, m], y))
  A <- sapply(colnames(P), function(m) qf_accuracy(P[, m], y))
  set.seed(SEED); bs <- qf_boot_means(cbind(B, L, A), n_boot)
  set.seed(SEED); bd <- ps_block_means(cbind(B, L, A), as.character(dates), n_boot)
  k <- ncol(P); iB <- 1:k; iL <- k + 1:k; iA <- 2 * k + 1:k
  ci <- function(M) t(apply(M, 2, qf_q95))
  tab <- data.frame(set = label, model = colnames(P), games = length(y), home_wins = sum(y),
                    brier = colMeans(B), brier_lo = ci(bs[, iB])[, 1], brier_hi = ci(bs[, iB])[, 2],
                    logloss = colMeans(L), logloss_lo = ci(bs[, iL])[, 1], logloss_hi = ci(bs[, iL])[, 2],
                    accuracy = colMeans(A), row.names = NULL, stringsAsFactors = FALSE)
  diffs <- do.call(rbind, lapply(refs, function(r) {
    j <- match(r, colnames(P))
    dB <- bs[, iB] - bs[, iB[j]]; dL <- bs[, iL] - bs[, iL[j]]
    eB <- bd[, iB] - bd[, iB[j]]; eL <- bd[, iL] - bd[, iL[j]]
    data.frame(set = label, model = colnames(P), against = r, games = length(y), dates = length(unique(dates)),
               brier_diff = colMeans(B) - mean(B[, j]), brier_diff_lo = ci(dB)[, 1], brier_diff_hi = ci(dB)[, 2],
               brier_diff_date_lo = ci(eB)[, 1], brier_diff_date_hi = ci(eB)[, 2],
               logloss_diff = colMeans(L) - mean(L[, j]), logloss_diff_lo = ci(dL)[, 1], logloss_diff_hi = ci(dL)[, 2],
               logloss_diff_date_lo = ci(eL)[, 1], logloss_diff_date_hi = ci(eL)[, 2],
               row.names = NULL, stringsAsFactors = FALSE)[colnames(P) != r, ]
  }))
  list(scores = tab, diffs = diffs)
}
SUBSETS <- function(g) list(
  regular_all = g$season_type == 2L,
  regular_early = g$season_type == 2L & pmin(g$n_home, g$n_away) < EARLY_GAMES,
  regular_later = g$season_type == 2L & pmin(g$n_home, g$n_away) >= EARLY_GAMES,
  regular_with_prior = g$season_type == 2L & g$has_prior,
  regular_with_prior_early = g$season_type == 2L & g$has_prior & pmin(g$n_home, g$n_away) < EARLY_GAMES,
  regular_no_prior = g$season_type == 2L & !g$has_prior,
  postseason = g$season_type == 3L)
score_sets <- function(g, P, prefix = "") {
  ss <- SUBSETS(g)
  res <- lapply(names(ss), function(nm) {
    i <- ss[[nm]]
    if (sum(i) < 30) return(list(too_few = setNames(sum(i), paste0(prefix, nm))))
    score_block(P[i, , drop = FALSE], g$home_win[i], g$game_date[i], paste0(prefix, nm))
  })
  list(scores = do.call(rbind, lapply(res, `[[`, "scores")), diffs = do.call(rbind, lapply(res, `[[`, "diffs")),
       too_few = unlist(lapply(res, `[[`, "too_few")))
}
verdict3 <- function(lo, hi) ifelse(is.na(lo) | is.na(hi), "too few to judge",
                                    ifelse(hi < 0, "better", ifelse(lo > 0, "worse", "no different")))
calib <- function(g, P) do.call(rbind, lapply(setdiff(colnames(P), "coin_flip"), function(m) {
  i <- g$season_type == 2L; cbind(model = m, qf_fifths(P[i, m], g$home_win[i])) }))
wj <- function(x, path, digits = 4) write(toJSON(x, auto_unbox = TRUE, digits = digits, na = "null", pretty = TRUE), path)
stamp <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z")

# ---- Rules phase -------------------------------------------------------------------------
if (PHASE == "rules") {
  seasons <- sort(c(WARMUP, FIT))
  tg <- load_tg(seasons)
  # which team-seasons have a previous season: presence and game counts only, no rating
  cnt <- aggregate(list(games = rep(1, sum(tg$season_type == 2L))),
                   list(season = tg$season[tg$season_type == 2L], fr = tg$fr[tg$season_type == 2L]), sum)
  ok_prev <- cnt[cnt$games >= MIN_PRIOR_GAMES, ]
  avail <- do.call(rbind, lapply(FIT, function(s) {
    teams <- cnt$fr[cnt$season == s]
    has <- teams %in% ok_prev$fr[ok_prev$season == s - 1L]
    data.frame(season = s, teams = length(teams), teams_with_previous_season = sum(has),
               without = paste(teams[!has], collapse = " "), stringsAsFactors = FALSE)
  }))
  abbrev <- do.call(rbind, lapply(seasons, function(s) data.frame(season = s,
    abbreviations = paste(sort(unique(tg$team[tg$season == s])), collapse = " "))))
  P <- qf_prior_sums(paste(tg$season, tg$team), tg$game_date, matrix(1, nrow(tg), 1))
  tg$n_prior <- P[, "n_prior"]
  h <- tg[tg$home & tg$season %in% FIT, ]; a <- tg[!tg$home & tg$season %in% FIT, ]; a <- a[match(h$game_id, a$game_id), ]
  hp <- paste(h$season - 1L, h$fr) %in% paste(ok_prev$season, ok_prev$fr)
  ap <- paste(a$season - 1L, a$fr) %in% paste(ok_prev$season, ok_prev$fr)
  g <- data.frame(season = h$season, season_type = h$season_type, n_home = h$n_prior, n_away = a$n_prior, has_prior = hp & ap)
  ss <- SUBSETS(g)
  by_season <- do.call(rbind, lapply(FIT, function(s) as.data.frame(c(list(season = s), lapply(ss, function(i) sum(i & g$season == s))))))
  rules <- list(
    issue = 563L, phase = "rules", skill = "stat-study v1.2", seed = SEED, generated_at = stamp(),
    builds_on = "NBA_analytics#559 (PR #560, branch research/q13-forecast-559, head edb38ab3)",
    seasons = list(fit = FIT, holdout = HOLDOUT, in_progress = CURRENT, warm_up_only = WARMUP, dropped_by_rule = 2020L,
                   missing = c(2015L, 2016L, 2020L)),
    team_game_tables = list(dir = TG_DIR, md5 = tg_md5(seasons)),
    franchise_map = as.list(PS_FRANCHISE), abbreviations_by_season = abbrev,
    previous_season_available = avail,
    models = as.list(MODELS), references = REFS, bounds = BOUNDS,
    settings = list(early_games = EARLY_GAMES, grid_max = GRID_MAX, min_units = MIN_UNITS,
                    min_prior_games = MIN_PRIOR_GAMES, n_boot = 2000L, n_boot_descriptive = 1000L, logloss_clamp = 1e-6),
    games_by_set = by_season, games_by_set_total = as.list(colSums(by_season[, -1])),
    runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(rules, RULES_JSON)
  message("rules written: ", RULES_JSON)
  quit(status = 0)
}

if (!file.exists(RULES_JSON)) stop("rules file missing; run PS_PHASE=rules first and commit it")
RULES <- fromJSON(RULES_JSON, simplifyVector = TRUE)

# ---- Fit phase ----------------------------------------------------------------------------
if (PHASE == "fit") {
  seasons <- sort(c(WARMUP, FIT))
  tg <- add_ratings(load_tg(seasons))
  gall <- game_table(tg)                       # warm-up seasons included, for Elo
  g <- gall[gall$season %in% FIT, ]
  g$home_record <- home_record_baseline(g, prev_rate_table(integer(0)))
  infit <- gall$season %in% FIT

  # -- 1. descriptive: last season's final vs this season after n games ---------------------
  reg <- tg[tg$season_type == 2L & tg$season %in% FIT, ]
  unit <- paste(reg$season, reg$team)
  AN <- ps_after_n(unit, as.numeric(reg$game_date), reg$pf, reg$nf, reg$pa, reg$na, GRID_MAX)
  ui <- match(rownames(AN$first), unit)
  U <- data.frame(unit = rownames(AN$first), season = reg$season[ui], fr = reg$fr[ui], prior = reg$prior[ui],
                  stringsAsFactors = FALSE)
  fin <- ps_season_finals(reg$season, reg$team, reg$season_type, reg$pf, reg$nf, reg$pa, reg$na)
  U$final <- fin$rating[match(U$unit, paste(fin$season, fin$team))]
  U$games <- fin$games[match(U$unit, paste(fin$season, fin$team))]
  keepU <- !is.na(U$prior)
  curve_fun <- function(idx) {
    F <- AN$first[idx, , drop = FALSE]; R <- AN$rest[idx, , drop = FALSE]; p <- U$prior[idx]; f <- U$final[idx]
    cc <- function(x, y) { ok <- is.finite(x) & is.finite(y); if (sum(ok) < MIN_UNITS) NA_real_ else cor(x[ok], y[ok]) }
    data.frame(n = 1:GRID_MAX,
               units = sapply(1:GRID_MAX, function(n) sum(is.finite(F[, n]) & is.finite(R[, n]))),
               r_this_season_vs_rest = sapply(1:GRID_MAX, function(n) cc(F[, n], R[, n])),
               r_last_season_vs_rest = sapply(1:GRID_MAX, function(n) cc(p, R[, n])),
               r_this_season_vs_final = sapply(1:GRID_MAX, function(n) cc(F[, n], f)),
               r_last_season_vs_final = rep(cc(p, f), GRID_MAX))
  }
  idx0 <- which(keepU)
  cur <- curve_fun(idx0)
  cross_rest <- ps_crossover(cur$n, cur$r_this_season_vs_rest, cur$r_last_season_vs_rest)
  cross_final <- ps_crossover(cur$n, cur$r_this_season_vs_final, cur$r_last_season_vs_final)
  # season-to-season correlation of final ratings, per pair and pooled, with regression slope
  pairs <- do.call(rbind, lapply(FIT, function(s) { i <- keepU & U$season == s
    if (!any(i)) return(NULL)
    data.frame(previous = s - 1L, season = s, teams = sum(i), r = cor(U$prior[i], U$final[i]),
               slope = unname(coef(lm(U$final[i] ~ U$prior[i]))[2])) }))
  # team-block bootstrap: resample franchises, keep all their seasons
  set.seed(SEED)
  frs <- unique(U$fr[idx0])
  bt <- replicate(N_BOOT_DESC, {
    pick <- sample(frs, length(frs), TRUE)
    idx <- unlist(lapply(pick, function(f) idx0[U$fr[idx0] == f]))
    cv <- curve_fun(idx)
    c(r_final = cor(U$prior[idx], U$final[idx]), slope = unname(coef(lm(U$final[idx] ~ U$prior[idx]))[2]),
      cross_rest = ps_crossover(cv$n, cv$r_this_season_vs_rest, cv$r_last_season_vs_rest),
      cross_final = ps_crossover(cv$n, cv$r_this_season_vs_final, cv$r_last_season_vs_final),
      setNames(cv$r_this_season_vs_rest - cv$r_last_season_vs_rest, paste0("gap_rest_", cv$n)))
  })
  ci2 <- function(v) qf_q95(v)
  cur$gap_rest <- cur$r_this_season_vs_rest - cur$r_last_season_vs_rest
  cur$gap_rest_lo <- apply(bt[grep("^gap_rest_", rownames(bt)), ], 1, ci2)[1, ]
  cur$gap_rest_hi <- apply(bt[grep("^gap_rest_", rownames(bt)), ], 1, ci2)[2, ]
  descriptive <- list(
    team_seasons = sum(keepU), team_seasons_without_previous = sum(!keepU),
    without_previous_listed = paste(U$unit[!keepU], collapse = "; "), franchises = length(frs),
    pooled_r_final = cor(U$prior[idx0], U$final[idx0]), pooled_r_final_ci = ci2(bt["r_final", ]),
    pooled_slope = unname(coef(lm(U$final[idx0] ~ U$prior[idx0]))[2]), pooled_slope_ci = ci2(bt["slope", ]),
    pairs = pairs, curve = cur,
    crossover_rest_of_season = cross_rest, crossover_rest_ci = ci2(bt["cross_rest", ]),
    crossover_rest_never_by_41_share = mean(is.na(bt["cross_rest", ])),
    crossover_final = cross_final, crossover_final_ci = ci2(bt["cross_final", ]),
    crossover_final_never_by_41_share = mean(is.na(bt["cross_final", ])),
    bootstrap = sprintf("team block (franchise), %d resamples", N_BOOT_DESC))
  message(sprintf("crossover: rest-of-season %s, final %s", cross_rest, cross_final))

  # -- 2. leave-one-season-out -------------------------------------------------------------
  cand <- names(MODELS)
  P <- matrix(NA_real_, nrow(g), length(cand), dimnames = list(NULL, cand))
  folds <- list()
  for (s in FIT) {
    t0 <- Sys.time()
    test <- g$season == s
    tr_a <- setdiff(FIT, s)                 # #559's own fold rule
    tr_b <- setdiff(FIT, c(s, s + 1L))      # also drop the season whose prior comes from s
    th_a <- fit_a(tg, g, tr_a)
    gb <- g[g$season %in% tr_b & g$season_type == 2L, ]
    th_b <- fit_blend(gb, FALSE); th_c <- fit_blend(gb, TRUE)
    th_d <- fit_elo(gall, gall$season %in% tr_b & gall$season_type == 2L)
    pe <- ps_elo(gall, th_d[["K"]], th_d[["H"]], th_d[["pull"]])
    P[test, "a_shrunk"] <- prob_a(g[test, ], th_a)
    P[test, "b_prior"] <- prob_b(g[test, ], th_b, FALSE)
    P[test, "c_fade"] <- prob_b(g[test, ], th_c, TRUE)
    P[test, "d_elo"] <- pe[infit][test]
    folds[[as.character(s)]] <- list(left_out = s, a = as.list(th_a), b = as.list(th_b), c = as.list(th_c), d = as.list(th_d))
    message(sprintf("fold %d done (%.0fs)", s, as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  }
  if (anyNA(P)) stop("a fit-season game has no forecast")
  P <- cbind(coin_flip = 0.5, home_record = g$home_record, P)
  loso <- score_sets(g, P, "fit_loso_")
  per_season <- do.call(rbind, lapply(FIT, function(s) { i <- g$season == s & g$season_type == 2L
    data.frame(season = s, games = sum(i), has_prior = all(g$has_prior[i]), model = colnames(P),
               brier = colMeans(qf_brier(P[i, , drop = FALSE], g$home_win[i])), row.names = NULL) }))
  # by games played (either team's smaller count), regular season: where does the prior stop helping?
  bins <- cut(pmin(g$n_home, g$n_away), c(-1, 4, 9, 19, 29, 39, 59, 100), labels = c("0-4", "5-9", "10-19", "20-29", "30-39", "40-59", "60+"))
  by_n <- do.call(rbind, lapply(levels(bins), function(b) { i <- bins == b & g$season_type == 2L & g$has_prior
    if (sum(i) < 30) return(NULL)
    sb <- score_block(P[i, , drop = FALSE], g$home_win[i], g$game_date[i], paste0("fit_loso_with_prior_n_", b), refs = "a_shrunk")
    sb$diffs }))
  # a_shrunk must reproduce #559's leave-one-season-out score (same data, same fold rule)
  q13a <- Q13_FIT$results$scores
  q13a <- q13a[q13a$set == "fit_loso_regular_all" & q13a$model == "a_shrunk", ]
  mine <- loso$scores[loso$scores$set == "fit_loso_regular_all" & loso$scores$model == "a_shrunk", ]
  repro <- list(q13_brier = q13a$brier, this_brier = mine$brier, q13_games = q13a$games, this_games = mine$games,
                abs_difference = abs(q13a$brier - mine$brier))

  # -- 3. frozen constants: all fit seasons ------------------------------------------------
  greg <- g[g$season_type == 2L, ]
  FZ <- list(a = as.list(fit_a(tg, g, FIT)), b = as.list(fit_blend(greg, FALSE)), c = as.list(fit_blend(greg, TRUE)),
             d = as.list(fit_elo(gall, infit & gall$season_type == 2L)))
  q13k <- list(q13_frozen_k = Q13_FROZEN$k$a, this_k = FZ$a$k)

  # -- 4. look-ahead tests -----------------------------------------------------------------
  set.seed(SEED)
  samp <- sample(which(tg$season %in% FIT), 600)
  slow <- t(sapply(samp, function(i) {
    e <- tg[tg$season == tg$season[i] & tg$team == tg$team[i] & tg$game_date < tg$game_date[i], ]
    pv <- tg[tg$season == tg$season[i] - 1L & tg$fr == tg$fr[i] & tg$season_type == 2L, ]
    pr <- if (nrow(pv) >= MIN_PRIOR_GAMES) qf_rating(sum(pv$pf), sum(pv$nf), sum(pv$pa), sum(pv$na)) else NA
    c(n = nrow(e), r = if (!nrow(e)) 0 else qf_rating(sum(e$pf), sum(e$nf), sum(e$pa), sum(e$na)), prior = pr)
  }))
  fast <- cbind(n = tg$n_prior[samp], r = tg$r[samp], prior = tg$prior[samp])
  dd <- abs(slow - fast); dd[is.na(slow) & is.na(fast)] <- 0
  la1 <- list(team_games_checked = length(samp), max_abs_difference = max(dd, na.rm = TRUE),
              prior_missing_disagreements = sum(xor(is.na(slow[, "prior"]), is.na(fast[, "prior"]))))
  # scramble every game of one fit season on or after its median date (sums and results);
  # every forecast before the cut, in that season and earlier ones, must not move
  S_T <- 2023L
  cutd <- median(tg$game_date[tg$season == S_T & tg$season_type == 2L])
  tg2 <- load_tg(seasons)
  late <- tg2$season == S_T & tg2$game_date >= cutd
  for (cl in c("pf", "nf", "pa", "na")) tg2[[cl]][late] <- tg2[[cl]][late] * runif(sum(late), 0.2, 3) + 1
  flip <- tg2$game_id %in% unique(tg2$game_id[late])[c(TRUE, FALSE)]
  tmp <- tg2$final_for[flip]; tg2$final_for[flip] <- tg2$final_against[flip]; tg2$final_against[flip] <- tmp
  tg2 <- add_ratings(tg2); gall2 <- game_table(tg2)
  probs_all <- function(ga) cbind(a = prob_a(ga, unlist(FZ$a)), b = prob_b(ga, unlist(FZ$b), FALSE),
                                  c = prob_b(ga, unlist(FZ$c), TRUE), d = ps_elo(ga, FZ$d$K, FZ$d$H, FZ$d$pull))
  p1 <- probs_all(gall); p2 <- probs_all(gall2[match(gall$game_id, gall2$game_id), ])
  # Elo must be run in time order on the scrambled table itself
  p2[, "d"] <- ps_elo(gall2, FZ$d$K, FZ$d$H, FZ$d$pull)[match(gall$game_id, gall2$game_id)]
  before <- gall$season < S_T | (gall$season == S_T & gall$game_date <= cutd)
  after <- gall$season == S_T & gall$game_date > cutd
  same <- apply(abs(p1 - p2) < 1e-9, 1, all)   # #559 tolerance; cumulative sums move by ~1e-12 when later rows change
  la2 <- list(season = S_T, cut = format(cutd), rule = "sums on or after the cut times a random factor, half those games' results flipped",
              games_before_or_on_cut = sum(before), unchanged_before_or_on_cut = sum(same & before),
              games_after_cut_same_season = sum(after), changed_after_cut = sum(!same & after),
              next_season_games_changed = sum(!same & gall$season == S_T + 1L))

  saveRDS(list(g = g, P = P, gall = gall, U = U, AN = AN), file.path(OWN, "fit_objects.rds"))
  wj(list(issue = 563L, note = "frozen on fit seasons before the holdout was loaded; full precision",
          generated_at = stamp(), constants = FZ), FROZEN_JSON, digits = NA)
  out <- list(issue = 563L, phase = "fit", skill = "stat-study v1.2", seed = SEED, generated_at = stamp(),
              label = "backtest; nothing here is a ledger forecast",
              settings = list(fit_seasons = FIT, warm_up = WARMUP, n_boot = N_BOOT, n_boot_descriptive = N_BOOT_DESC,
                              models = MODELS, references = REFS, early_games = EARLY_GAMES),
              audit = list(team_game_md5 = tg_md5(seasons), a_shrunk_reproduces_559 = repro, k_vs_559_frozen = q13k,
                           tied_finals_dropped_from_game_table = TIED_DROPPED, look_ahead_slow_recompute = la1, look_ahead_scramble = la2,
                           games_fit = nrow(g), games_with_prior = sum(g$has_prior), games_without_prior = sum(!g$has_prior),
                           games_without_prior_by_season = as.list(table(g$season[!g$has_prior]))),
              results = list(descriptive = descriptive, folds = folds, frozen = FZ,
                             scores = loso$scores, paired_differences = loso$diffs, too_few = loso$too_few,
                             by_games_played = by_n, brier_by_season = per_season, calibration_fifths = calib(g, P)),
              runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(out, FIT_JSON)
  message("fit results written")
  quit(status = 0)
}

# ---- Holdout phase -------------------------------------------------------------------------
if (PHASE == "holdout") {
  if (!file.exists(FROZEN_JSON) || !file.exists(FIT_JSON)) stop("fit results or frozen constants missing")
  DRY <- Sys.getenv("PS_DRY", "") == "1"
  seasons <- sort(c(WARMUP, FIT, HOLDOUT, CURRENT))
  if (DRY) {
    HOLDOUT <- c(2023L, 2024L); seasons <- sort(c(WARMUP, FIT))
    OUT <- file.path(OWN, "dry"); dir.create(OUT, showWarnings = FALSE)
    HOLD_JSON <- file.path(OUT, "dry_holdout.json"); if (file.exists(HOLD_JSON)) file.remove(HOLD_JSON)
    message("DRY RUN on fit seasons 2022-23 and 2023-24; not the holdout")
  }
  if (file.exists(HOLD_JSON)) stop("holdout already scored; it is scored once. Remove nothing; report instead.")
  FZ <- fromJSON(FROZEN_JSON, simplifyVector = TRUE)$constants
  FITRES <- fromJSON(FIT_JSON, simplifyVector = TRUE)
  tg <- add_ratings(load_tg(seasons))
  gall <- game_table(tg)
  gall$home_record <- home_record_baseline(gall, prev_rate_table(if (DRY) integer(0) else c(2026L, 2027L)))
  pe <- ps_elo(gall, FZ$d$K, FZ$d$H, FZ$d$pull)
  probs <- function(ga, pe_sub) cbind(coin_flip = 0.5, home_record = ga$home_record,
                                       a_shrunk = prob_a(ga, unlist(FZ$a)), b_prior = prob_b(ga, unlist(FZ$b), FALSE),
                                       c_fade = prob_b(ga, unlist(FZ$c), TRUE), d_elo = pe_sub)
  hi <- gall$season %in% HOLDOUT
  g <- gall[hi, ]; P <- probs(g, pe[hi])
  pooled <- score_sets(g, P, "holdout_")
  per <- lapply(HOLDOUT, function(s) { i <- g$season == s; score_sets(g[i, ], P[i, , drop = FALSE], sprintf("holdout_%d_", s)) })
  cand <- setdiff(names(MODELS), "a_shrunk")
  vd <- do.call(rbind, lapply(c("a_shrunk", "home_record"), function(r) do.call(rbind, lapply(setdiff(c("a_shrunk", cand), r), function(m) {
    rows <- function(D, set) D[D$set == set & D$model == m & D$against == r, ]
    out1 <- lapply(c("regular_all", "regular_early", "regular_later"), function(ss) {
      h <- rows(pooled$diffs, paste0("holdout_", ss)); f <- rows(FITRES$results$paired_differences, paste0("fit_loso_", ss))
      vh <- verdict3(h$brier_diff_lo, h$brier_diff_hi); vf <- verdict3(f$brier_diff_lo, f$brier_diff_hi)
      vdt <- verdict3(h$brier_diff_date_lo, h$brier_diff_date_hi)
      data.frame(candidate = m, against = r, set = ss, holdout_games = h$games, holdout_brier_diff = h$brier_diff,
                 holdout_lo = h$brier_diff_lo, holdout_hi = h$brier_diff_hi, holdout_date_lo = h$brier_diff_date_lo,
                 holdout_date_hi = h$brier_diff_date_hi, holdout_verdict = vh, holdout_verdict_date_block = vdt,
                 fit_games = f$games, fit_brier_diff = f$brier_diff, fit_lo = f$brier_diff_lo, fit_hi = f$brier_diff_hi,
                 fit_verdict = vf, verdict = if (vh == vf && vh == vdt) vh else "no different (checks disagree)",
                 stringsAsFactors = FALSE)
    })
    do.call(rbind, out1) }))))
  ra <- pooled$scores[pooled$scores$set == "holdout_regular_all" & pooled$scores$model %in% cand, ]
  best <- ra$model[which.min(ra$brier)]
  write.csv(cbind(g[, c("season", "game_id", "game_date", "season_type", "home", "away", "home_points", "away_points",
                        "home_win", "n_home", "n_away", "rh", "ra", "ph", "pa", "has_prior")], round(P[, -1], 6)),
            file.path(OUT, "prior_season_holdout_games.csv"), row.names = FALSE)
  # worked example: one seeded regular-season holdout game with both teams 5+ games in and a prior
  set.seed(SEED)
  wi <- sample(which(g$season_type == 2L & g$has_prior & pmin(g$n_home, g$n_away) >= 5), 1)
  wg <- g[wi, ]
  side <- function(team) { e <- tg[tg$season == wg$season & tg$team == team & tg$game_date < wg$game_date, ]
    pv <- tg[tg$season == wg$season - 1L & tg$fr == ps_franchise(team) & tg$season_type == 2L, ]
    list(team = team, games_before = nrow(e), pts_for = sum(e$pf), poss_for = sum(e$nf), pts_against = sum(e$pa),
         poss_against = sum(e$na), last_season_games = nrow(pv), last_season_pts_for = sum(pv$pf), last_season_poss_for = sum(pv$nf),
         last_season_pts_against = sum(pv$pa), last_season_poss_against = sum(pv$na)) }
  worked <- list(game_id = wg$game_id, date = format(wg$game_date), home = side(wg$home), away = side(wg$away),
                 home_win = wg$home_win, constants_b = FZ$b, constants_a = FZ$a,
                 rating_home = wg$rh, rating_away = wg$ra, prior_home = wg$ph, prior_away = wg$pa,
                 p_a_shrunk = P[wi, "a_shrunk"], p_b_prior = P[wi, "b_prior"])
  if (DRY) { wj(list(dry = TRUE, pooled = pooled$scores, verdicts = vd, best = best), HOLD_JSON); message("dry run done"); quit(status = 0) }
  # 2026-27: shown only; production beside the best candidate on the ledger's genuine rows
  ci <- gall$season == CURRENT
  gc <- gall[ci, ]; Pc <- probs(gc, pe[ci])
  curres <- score_sets(gc, Pc, "in_progress_2026_27_")
  led <- fromJSON(LEDGER_PATH, simplifyVector = TRUE)
  lr <- led$rows; lr <- lr[lr$kind == "genuine" & !is.na(lr$home_won), ]
  m <- match(as.character(lr$game_id), gc$game_id); ok <- !is.na(m)
  Pl <- cbind(production = lr$home_win_probability[ok], Pc[m[ok], c("home_record", "a_shrunk", cand), drop = FALSE])
  yl <- gc$home_win[m[ok]]
  prod <- if (sum(ok) >= 30) score_block(Pl, yl, gc$game_date[m[ok]], "in_progress_ledger_genuine", refs = c("production", "a_shrunk")) else NULL
  ledger <- list(file = LEDGER_PATH, md5 = unname(tools::md5sum(LEDGER_PATH)), generated_at = led$generated_at,
                 genuine_final_rows = nrow(lr), matched = sum(ok), unmatched_game_ids = paste(lr$game_id[!ok], collapse = "; "),
                 results_agree = sum(lr$home_won[ok] == (yl == 1)), best_candidate = best,
                 scores = prod$scores, paired_differences = prod$diffs)
  write.csv(cbind(gc[, c("season", "game_id", "game_date", "season_type", "home", "away", "home_win", "n_home", "n_away", "has_prior")],
                  round(Pc[, -1], 6), production_ledger = lr$home_win_probability[match(gc$game_id, as.character(lr$game_id))]),
            file.path(OUT, "prior_season_2026_27_games.csv"), row.names = FALSE)
  saveRDS(list(g = g, P = P, gc = gc, Pc = Pc), file.path(OWN, "holdout_objects.rds"))
  out <- list(issue = 563L, phase = "holdout", skill = "stat-study v1.2", seed = SEED, generated_at = stamp(),
              label = "backtest; nothing here is a ledger forecast",
              settings = list(holdout = HOLDOUT, n_boot = N_BOOT, frozen = FROZEN_JSON, team_game_md5 = tg_md5(seasons)),
              audit = list(games_holdout = nrow(g), without_prior = sum(!g$has_prior), elo_run_seasons = unique(gall$season)),
              pooled = pooled, per_season = per, calibration_fifths = calib(g, P), verdicts = vd, best_candidate = best,
              worked_example = worked,
              in_progress = list(season = CURRENT, through = format(max(gc$game_date)), games = nrow(gc), note = "shown only; never fitted",
                                 scores = curres$scores, paired_differences = curres$diffs, too_few = curres$too_few, ledger = ledger),
              runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(out, HOLD_JSON)
  message("holdout scored once")
}
