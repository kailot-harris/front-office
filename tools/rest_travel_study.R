# ==============================================================================
# tools/rest_travel_study.R - how much do rest and travel move NBA results, and is
# production's travel-and-rest term the right size? (NBA_analytics#570; skill
# stat-study v1.2)
#
# Research only, and a BACKTEST throughout: nothing here is a ledger forecast and
# nothing feeds the pipeline or the site. Reads play-by-play read-only; writes only
# cache/rt/ (gitignored) and docs/research/rest_travel_*.
#
# Phases (RT_PHASE):
#   rules    fit seasons only. Builds the schedules and the schedule features, counts
#            games per feature value. Reads no result into any figure, scores nothing.
#   fit      needs the rules file. Descriptive tables, leave-one-season-out forecasts,
#            the size of production's term, look-ahead tests, hand-check sample, and
#            the frozen model (docs/research/rest_travel_frozen.json).
#   holdout  needs the frozen model. Scores 2024-25 and 2025-26 once; shows 2026-27
#            (in progress), never fitted. Refuses to run twice.
#
# Seed 570 (issue number).
# Usage: RT_PHASE=rules|fit|holdout Rscript tools/rest_travel_study.R
#   RT_N_BOOT      resamples for forecast scores and the term's size (default 2000);
#                  descriptive tables use min(1000, RT_N_BOOT). Smaller for a smoke run.
#   RT_PBP_DIR     folder with pbp_<season>.rds (#556 download; default ../fourth-quarter-556/cache/q4)
#   RT_SHARED_CACHE project cache for 2025-26 and 2026-27 (default ../../cache)
#   RT_OUT         output folder (default docs/research; a smoke run points it elsewhere)
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R")
source("R/live_possession.R")
source("R/fourth_quarter.R")
source("R/q13_forecast.R")
source("R/rest_travel.R")
source("R/atomic_write.R")
FTE <- new.env()     # production's arena table and drag function, sourced as a library only
local({ old <- setwd(tempdir()); on.exit(setwd(old))
  suppressWarnings(suppressMessages(sys.source(file.path(old, "fatigue_travel_engine.R"), envir = FTE))) })
ARENA <- as.data.frame(FTE$ARENA_DB)

PHASE <- Sys.getenv("RT_PHASE", "")
if (!PHASE %in% c("rules", "fit", "holdout", "lib")) stop("Set RT_PHASE to rules, fit or holdout (lib: define functions only, for tests)")
SEED <- 570L
N_BOOT <- as.integer(Sys.getenv("RT_N_BOOT", "2000"))
N_DESC <- min(1000L, N_BOOT)
PBP_DIR <- Sys.getenv("RT_PBP_DIR", file.path("..", "fourth-quarter-556", "cache", "q4"))
SHARED <- Sys.getenv("RT_SHARED_CACHE", file.path("..", "..", "cache"))
OWN <- file.path("cache", "rt")
OUT <- Sys.getenv("RT_OUT", file.path("docs", "research"))
RULES_JSON <- file.path(OUT, "rest_travel_rules.json")
FIT_JSON <- file.path(OUT, "rest_travel_study_results.json")
FROZEN_JSON <- file.path(OUT, "rest_travel_frozen.json")
HOLD_JSON <- file.path(OUT, "rest_travel_holdout_results.json")
if (PHASE != "lib") {                  # lib (tests) creates and writes nothing
  dir.create(OWN, recursive = TRUE, showWarnings = FALSE)
  dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
}
t_start <- Sys.time()

# ---- Rules fixed before any forecast is scored -----------------------------------------
# Fit seasons: the #556/#559 fit seasons in which every team's arena is in production's
# ARENA_DB (New Jersey to 2011-12 and Seattle to 2007-08 are not; nothing is fetched).
FIT <- c(2014L, 2018L, 2019L, 2021L, 2022L, 2023L, 2024L)
REST_ONLY <- c(2007L, 2008L, 2009L, 2010L, 2011L, 2012L)   # rest features only; season trend, no forecast
HOLDOUT <- c(2025L, 2026L)
CURRENT <- 2027L
EARLY_GAMES <- 20L
GRID_MAX <- 41L
MIN_UNITS <- 30L
C_PROD <- 1.702 / 11.8   # production's points -> log-odds: pnorm(m / 11.8), logistic approximation
TOO_FEW <- 30L
VARIANTS <- c("ref", "rest", "travel", "both", "prod_own", "prod_addon", "prod_scaled", "prod_refit")
VERDICT_VARIANTS <- setdiff(VARIANTS, "ref")

# ---- Loading (repeats #559's table code; nothing of #559 is edited) ---------------------
pbp_path <- function(s) if (s %in% c(2026L, 2027L)) file.path(SHARED, sprintf("nba_pbp_%d.rds", s)) else
  file.path(PBP_DIR, sprintf("pbp_%d.rds", s))
get_tg <- function(s) {
  f <- file.path(OWN, sprintf("tg_%d.rds", s))
  if (file.exists(f) && s != CURRENT) return(readRDS(f))
  p <- pbp_path(s)
  if (!file.exists(p)) stop("missing play-by-play file ", p, "; this script does not download")
  r <- qf_team_games(readRDS(p), QF_GARBAGE_RULE, tag = sprintf("RT %d", s))
  r$tg$season <- s
  r$counts$season <- s; r$counts$source <- p; r$counts$md5 <- unname(tools::md5sum(p))
  write_rds_atomic(r, f)
  r
}

# The full schedule: every league game in the file, including those failing #559's score
# checks (a dropped game still happened and still sets the next game's rest).
schedule_of <- function(r, s) {
  b <- r$bad
  league <- unique(r$tg$team)
  b <- b[b$home_team_abbrev %in% league & b$away_team_abbrev %in% league, ]
  data.frame(season = s, game_id = as.character(b$game_id), game_date = as.Date(b$game_date),
             season_type = as.integer(b$season_type), home = b$home_team_abbrev, away = b$away_team_abbrev,
             checks_failed = b$any, stringsAsFactors = FALSE)
}

FEAT_COLS <- c("rest", "restc", "b2b", "three_in_four", "run_index", "run5", "miles", "tz_shift", "tz_east",
               "tz_west", "alt_b2b", "alt_rested", "prod_rest", "prod_drag", "arena_known", "first_game",
               "prev_date", "prev_venue")
features_of <- function(sched) {
  ts <- rt_team_schedule(sched)
  ts <- rt_add_travel(ts, ARENA, FTE$arena_code)
  ts$restc <- ifelse(ts$first_game, 3, pmin(ts$rest, 3))
  ts$run5 <- pmin(ts$run_index, 5L)
  list(ts = ts, gf = rt_game_features(ts, FEAT_COLS))
}

# derived game-level columns used by the models and tables
derive <- function(G) {
  G$S <- G$a_prod_drag - G$h_prod_drag                         # production's schedule term (points, home)
  G$rest_diff <- G$h_restc - G$a_restc
  G$b2b_state <- ifelse(G$h_b2b & G$a_b2b, "both", ifelse(G$h_b2b, "home only", ifelse(G$a_b2b, "visitor only", "neither")))
  G$t34_state <- ifelse(G$h_three_in_four & G$a_three_in_four, "both", ifelse(G$h_three_in_four, "home only",
                        ifelse(G$a_three_in_four, "visitor only", "neither")))
  G$d_b2b <- as.numeric(G$a_prod_rest == 0 & !G$a_first_game) - as.numeric(G$h_prod_rest == 0 & !G$h_first_game)
  G
}
X_of <- function(G, v) {
  rest <- cbind(h_b2b = G$h_b2b, a_b2b = G$a_b2b, rest_diff = G$rest_diff,
                h_t34 = G$h_three_in_four, a_t34 = G$a_three_in_four)
  travel <- cbind(a_k_miles = G$a_miles / 1000, h_k_miles = G$h_miles / 1000, a_tz_east = G$a_tz_east,
                  a_tz_west = G$a_tz_west, a_trip = G$a_run5 - 1, h_stand = G$h_run5 - 1)
  comp <- cbind(d_k_miles = (G$a_miles - G$h_miles) / 1000, d_tz_east = G$a_tz_east - G$h_tz_east,
                d_tz_west = G$a_tz_west - G$h_tz_west, d_alt_b2b = G$a_alt_b2b - G$h_alt_b2b,
                d_alt_rested = G$a_alt_rested - G$h_alt_rested, d_b2b = G$d_b2b)
  storage.mode(rest) <- "double"; storage.mode(travel) <- "double"; storage.mode(comp) <- "double"
  switch(v, ref = NULL, rest = rest, travel = travel, both = cbind(rest, travel),
         prod_own = NULL, prod_addon = NULL, prod_scaled = cbind(S = G$S), prod_refit = comp)
}
PROD_CONST <- c(d_k_miles = RT_PROD$per_1000_miles, d_tz_east = RT_PROD$east_per_hour, d_tz_west = RT_PROD$west_per_hour,
                d_alt_b2b = RT_PROD$altitude_b2b, d_alt_rested = RT_PROD$altitude_rested, d_b2b = RT_PROD$b2b)

fit_logit <- function(X, y, offset = rep(0, length(y))) {
  fit <- suppressWarnings(glm.fit(X, y, family = binomial(), offset = offset))
  if (!fit$converged) stop("logistic fit did not converge")
  setNames(as.numeric(fit$coefficients), colnames(X))
}
design <- function(G, dA, v) {
  X <- cbind(intercept = 1, dA = dA, X_of(G, v))
  X
}
offset_of <- function(G, v) if (v == "prod_own") C_PROD * G$S else rep(0, nrow(G))
fit_variants <- function(G, dA, train) {
  y <- G$home_win[train]
  co <- list()
  for (v in setdiff(VARIANTS, "prod_addon")) co[[v]] <- fit_logit(design(G, dA, v)[train, , drop = FALSE], y, offset_of(G, v)[train])
  co
}
predict_variants <- function(G, dA, co, idx) {
  P <- sapply(setdiff(VARIANTS, "prod_addon"), function(v)
    plogis(as.vector(design(G, dA, v)[idx, , drop = FALSE] %*% co[[v]]) + offset_of(G, v)[idx]))
  P <- matrix(P, nrow = length(idx), dimnames = list(NULL, setdiff(VARIANTS, "prod_addon")))
  # production's term added on top of the reference, the reference's home term not refitted
  addon <- plogis(qlogis(P[, "ref"]) + C_PROD * G$S[idx])
  cbind(P, prod_addon = addon)[, VARIANTS, drop = FALSE]
}

# ratings: #559's full-game rating and its shrinkage
add_sums_a <- function(tg) {
  tg$pf_a <- tg$off_pts_q13 + tg$off_pts_q4_all; tg$nf_a <- tg$off_poss_q13 + tg$off_poss_q4_all
  tg$pa_a <- tg$def_pts_q13 + tg$def_pts_q4_all; tg$na_a <- tg$def_poss_q13 + tg$def_poss_q4_all
  P <- qf_prior_sums(paste(tg$season, tg$team), tg$game_date, tg[, c("pf_a", "nf_a", "pa_a", "na_a")])
  tg$r_a <- qf_rating(P[, 1], P[, 2], P[, 3], P[, 4], empty = 0)
  tg$n_prior <- P[, "n_prior"]
  tg
}
game_table <- function(tg) {
  h <- tg[tg$home, ]; a <- tg[!tg$home, ]
  a <- a[match(h$game_id, a$game_id), ]
  if (anyNA(a$game_id)) stop("a game without an away row")
  if (any(h$final_for == h$final_against)) stop("tied final score")
  data.frame(season = h$season, game_id = h$game_id, game_date = h$game_date, season_type = h$season_type,
             home = h$team, away = a$team, home_points = h$final_for, away_points = a$final_for,
             margin = h$final_for - h$final_against, home_win = as.numeric(h$final_for > h$final_against),
             n_home = h$n_prior, n_away = a$n_prior, rh_a = h$r_a, ra_a = a$r_a, stringsAsFactors = FALSE)
}
k_curves <- function(tg, seasons_out = NULL) {
  reg <- tg[tg$season_type == 2L, ]
  unit <- paste(reg$season, reg$team)
  M <- qf_half_matrices(unit, as.numeric(reg$game_date), reg$pf_a, reg$nf_a, reg$pa_a, reg$na_a, GRID_MAX)
  us <- as.integer(sub(" .*", "", rownames(M$A)))
  list(M = M, us = us)
}
k_fit <- function(kc, drop = NULL) { cv <- qf_curve(kc$M, if (is.null(drop)) NULL else !kc$us %in% drop, MIN_UNITS); qf_fit_k(cv$n, cv$r) }
dA_of <- function(G, k) qf_rel(G$n_home, k) * G$rh_a - qf_rel(G$n_away, k) * G$ra_a

load_seasons <- function(seasons) {
  parts <- lapply(seasons, get_tg)
  names(parts) <- seasons
  build_tables(parts)
}
# tables from loaded seasons (split out after review so tests can run it on synthetic seasons)
build_tables <- function(parts) {
  seasons <- as.integer(names(parts))
  sched <- do.call(rbind, Map(schedule_of, parts, seasons))
  tg <- add_sums_a(do.call(rbind, lapply(parts, `[[`, "tg")))
  fe <- lapply(split(sched, sched$season), function(s) features_of(s[, c("season", "game_id", "game_date", "home", "away")]))
  ts <- do.call(rbind, lapply(fe, `[[`, "ts")); gf <- do.call(rbind, lapply(fe, `[[`, "gf"))
  g <- game_table(tg)
  G <- merge(g, gf, by = "game_id", sort = FALSE)
  if (nrow(G) != nrow(g)) stop("a scored game has no schedule features")
  G <- derive(G[order(G$season, G$game_date, G$game_id), ])
  list(parts = parts, sched = sched, ts = ts, tg = tg, G = G)
}

# schedule completeness: games per team per regular season against the season's length
# Tuning and scoring path of the fit phase: k by fold, leave-one-season-out forecasts and the
# frozen fit. Only games of `seasons` enter; split out after review so the look-ahead test
# (tests/test_rest_travel_lookahead.R) runs this exact code on synthetic seasons.
fit_core <- function(L, seasons) {
  G <- L$G[L$G$season %in% seasons, ]                          # other seasons never enter
  kc <- k_curves(L$tg[L$tg$season %in% seasons, ])
  K_all <- k_fit(kc)
  K_fold <- sapply(seasons, function(s) k_fit(kc, s))
  P <- matrix(NA_real_, nrow(G), length(VARIANTS), dimnames = list(NULL, VARIANTS))
  fold_coef <- list()
  for (fi in seq_along(seasons)) {
    s <- seasons[fi]
    dA <- dA_of(G, K_fold[fi])
    train <- G$season != s & G$season_type == 2L
    test <- which(G$season == s)
    co <- fit_variants(G, dA, train)
    P[test, ] <- predict_variants(G, dA, co, test)
    fold_coef[[as.character(s)]] <- lapply(co, as.list)
  }
  if (anyNA(P)) stop("a fit-season game has no forecast")
  dA_all <- dA_of(G, K_all)
  frozen <- fit_variants(G, dA_all, G$season_type == 2L)
  list(K_all = K_all, K_fold = K_fold, P = P, fold_coef = fold_coef, dA_all = dA_all, frozen = frozen)
}

# The frozen fit, written by the fit phase and read back by the holdout phase (and by the look-ahead test).
write_frozen <- function(FC, train_games, path)
  wj(list(issue = 570L, k = FC$K_all, train_games = train_games, coefficients = lapply(FC$frozen, as.list), c_prod = C_PROD,
          generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z")), path, digits = 10)
read_frozen <- function(path) {
  FZ <- fromJSON(path, simplifyVector = TRUE)
  list(k = FZ$k, co = lapply(FZ$coefficients, unlist))
}
holdout_forecasts <- function(G, FZ) predict_variants(G, dA_of(G, FZ$k), FZ$co, seq_len(nrow(G)))

# Holdout gate (tightened after review). The holdout is scored once: refuse if a holdout result exists
# in the output folder or in the committed docs/research (so RT_OUT cannot bypass it), and require the
# frozen fit and the fit results to be tracked by git and unchanged against HEAD.
holdout_gate <- function(out = OUT, committed = file.path("docs", "research")) {
  hold <- unique(c(file.path(out, "rest_travel_holdout_results.json"), file.path(committed, "rest_travel_holdout_results.json")))
  if (any(file.exists(hold))) stop("holdout already scored (", paste(hold[file.exists(hold)], collapse = ", "), "); it is scored once")
  tracked <- suppressWarnings(system2("git", c("ls-files", "--", file.path(committed, "rest_travel_holdout_results.json")), stdout = TRUE, stderr = FALSE))
  if (length(tracked)) stop("a holdout result is tracked by git; it is scored once")
  for (f in c(file.path(out, "rest_travel_frozen.json"), file.path(out, "rest_travel_study_results.json"))) {
    if (!length(suppressWarnings(system2("git", c("ls-files", "--error-unmatch", "--", f), stdout = TRUE, stderr = FALSE))))
      stop(f, " is not tracked by git; commit the frozen fit and the fit results before the holdout")
    if (system2("git", c("diff", "--quiet", "HEAD", "--", f)) != 0) stop(f, " differs from HEAD; commit it before the holdout")
  }
  invisible(TRUE)
}

completeness <- function(sched) {
  r <- sched[sched$season_type == 2L, ]
  do.call(rbind, lapply(split(r, r$season), function(x) {
    n <- table(c(x$home, x$away))
    data.frame(season = x$season[1], regular_games = nrow(x), teams = length(n), min_team_games = min(n),
               max_team_games = max(n), modal_team_games = as.integer(names(which.max(table(n)))),
               teams_off_mode = paste(names(n)[n != as.integer(names(which.max(table(n))))], n[n != as.integer(names(which.max(table(n))))],
                                      sep = ":", collapse = " "),
               failed_checks = sum(x$checks_failed), stringsAsFactors = FALSE)
  }))
}

# counts by feature value: schedule only, no results
CATS <- function(G) list(
  b2b = G$b2b_state,
  rest_diff = sprintf("%+d", as.integer(G$rest_diff)),
  three_in_four = G$t34_state,
  visitor_tz = ifelse(G$a_tz_shift <= -2, "2-3 west", ifelse(G$a_tz_shift == -1, "1 west", ifelse(G$a_tz_shift == 0, "none",
                ifelse(G$a_tz_shift == 1, "1 east", "2-3 east")))),
  visitor_miles = as.character(cut(G$a_miles, c(-1, 250, 750, 1250, 1750, Inf),
                                   labels = c("0-250", "250-750", "750-1250", "1250-1750", "1750+"))),
  visitor_trip_game = ifelse(G$a_run_index >= 5, "5+", as.character(G$a_run_index)),
  home_stand_game = ifelse(G$h_run_index >= 5, "5+", as.character(G$h_run_index)),
  production_term = as.character(cut(G$S, c(-Inf, -0.005, 0.995, 1.995, 2.995, Inf),
                                     labels = c("below 0", "0 to 1", "1 to 2", "2 to 3", "3 and above"))))
count_table <- function(G) do.call(rbind, lapply(names(CATS(G)), function(f) {
  v <- CATS(G)[[f]]; t <- table(v)
  data.frame(feature = f, value = names(t), games = as.integer(t), stringsAsFactors = FALSE)
}))

wj <- function(x, path, digits = 4) write(toJSON(x, auto_unbox = TRUE, digits = digits, na = "null", pretty = TRUE), path)
verdict3 <- function(lo, hi) ifelse(is.na(lo) | is.na(hi), "too few to judge", ifelse(hi < 0, "better", ifelse(lo > 0, "worse", "no different")))

# ---- Rules phase --------------------------------------------------------------------------
if (PHASE == "rules") {
  L <- load_seasons(FIT)
  Lr <- load_seasons(REST_ONLY)
  regG <- L$G[L$G$season_type == 2L, ]
  arena_cover <- do.call(rbind, lapply(split(rbind(L$ts, Lr$ts), rbind(L$ts, Lr$ts)$season), function(x)
    data.frame(season = x$season[1], team_games = nrow(x), arena_known = sum(x$arena_known),
               codes_not_in_arena_table = paste(sort(unique(x$venue[!FTE$arena_code(x$venue) %in% ARENA$team])), collapse = " "))))
  rules <- list(
    issue = 570L, phase = "rules", skill = "stat-study v1.2", seed = SEED,
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
    seasons = list(fit = FIT, rest_only_trend = REST_ONLY, holdout = HOLDOUT, in_progress = CURRENT,
                   dropped = c(2020L, 2013L, 2015L, 2016L, 2017L),
                   note = "fit = #556/#559 fit seasons whose arenas are all in ARENA_DB; 2013, 2015-2017 are not #556 fit seasons; 2020 bubble"),
    variants = VARIANTS, verdict_variants = VERDICT_VARIANTS, c_prod = C_PROD, prod_constants = RT_PROD,
    settings = list(early_games = EARLY_GAMES, grid_max = GRID_MAX, min_units = MIN_UNITS, n_boot = 2000L,
                    n_boot_descriptive = 1000L, too_few = TOO_FEW),
    schedule_completeness = completeness(rbind(L$sched, Lr$sched)),
    arena_coverage = arena_cover,
    regular_games_scored_fit = nrow(regG),
    games_by_feature_value_fit = count_table(regG),
    data_checks = lapply(c(L$parts, Lr$parts), `[[`, "counts"),
    runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(rules, RULES_JSON)
  message("rules written: ", RULES_JSON)
  quit(status = 0)
}

if (PHASE != "lib" && !file.exists(RULES_JSON)) stop("rules file missing; run RT_PHASE=rules first and commit it")

# ---- Scoring helpers -------------------------------------------------------------------------
score_block <- function(P, y, dates, label, ref = "ref", n_boot = N_BOOT) {
  B <- (P - y)^2
  Lg <- apply(P, 2, function(p) qf_logloss(p, y))
  set.seed(SEED); bg <- qf_boot_means(cbind(B, Lg), n_boot)
  bd <- rt_boot_means(cbind(B, Lg), dates, n_boot, seed = SEED)
  k <- ncol(P); iB <- 1:k; iL <- k + 1:k; j <- match(ref, colnames(P))
  ci <- function(M) t(apply(M, 2, rt_q95))
  scores <- data.frame(set = label, model = colnames(P), games = length(y), home_wins = sum(y),
                       brier = colMeans(B), brier_lo = ci(bg[, iB])[, 1], brier_hi = ci(bg[, iB])[, 2],
                       logloss = colMeans(Lg), logloss_lo = ci(bg[, iL])[, 1], logloss_hi = ci(bg[, iL])[, 2],
                       accuracy = colMeans(qf_accuracy(P, y)), row.names = NULL, stringsAsFactors = FALSE)
  dgB <- ci(bg[, iB] - bg[, iB[j]]); ddB <- ci(bd[, iB] - bd[, iB[j]])
  dgL <- ci(bg[, iL] - bg[, iL[j]])
  diffs <- data.frame(set = label, model = colnames(P), against = ref, games = length(y),
                      brier_diff = colMeans(B) - mean(B[, j]), game_lo = dgB[, 1], game_hi = dgB[, 2],
                      date_lo = ddB[, 1], date_hi = ddB[, 2],
                      logloss_diff = colMeans(Lg) - mean(Lg[, j]), logloss_game_lo = dgL[, 1], logloss_game_hi = dgL[, 2],
                      row.names = NULL, stringsAsFactors = FALSE)[colnames(P) != ref, ]
  list(scores = scores, diffs = diffs)
}
SUBSETS <- function(G) list(regular_all = G$season_type == 2L,
  regular_early = G$season_type == 2L & pmin(G$n_home, G$n_away) < EARLY_GAMES,
  regular_later = G$season_type == 2L & pmin(G$n_home, G$n_away) >= EARLY_GAMES,
  postseason = G$season_type == 3L)
score_sets <- function(G, P, prefix) {
  ss <- SUBSETS(G); out <- list(scores = NULL, diffs = NULL, too_few = list())
  for (nm in names(ss)) {
    i <- ss[[nm]]
    if (sum(i) < TOO_FEW) { out$too_few[[paste0(prefix, nm)]] <- sum(i); next }
    r <- score_block(P[i, , drop = FALSE], G$home_win[i], G$game_date[i], paste0(prefix, nm))
    out$scores <- rbind(out$scores, r$scores); out$diffs <- rbind(out$diffs, r$diffs)
  }
  out
}
calib <- function(G, P) do.call(rbind, lapply(colnames(P), function(m) {
  i <- G$season_type == 2L; cbind(model = m, qf_fifths(P[i, m], G$home_win[i]))
}))

# descriptive table: per feature value, raw and strength-adjusted, game and date-block intervals
describe <- function(G, dA, n_boot = N_DESC) {
  co <- stats::lm.fit(cbind(1, dA), G$margin)$coefficients
  resid_m <- G$margin - (co[1] + co[2] * dA)
  pr <- plogis(as.vector(cbind(1, dA) %*% fit_logit(cbind(intercept = 1, dA = dA), G$home_win)))
  resid_w <- G$home_win - pr
  cats <- CATS(G)
  do.call(rbind, lapply(names(cats), function(f) {
    v <- cats[[f]]
    do.call(rbind, lapply(sort(unique(v)), function(val) {
      i <- which(v == val)
      M <- cbind(win = G$home_win[i], margin = G$margin[i], adj_margin = resid_m[i], adj_win = resid_w[i], S = G$S[i])
      few <- length(i) < TOO_FEW     # too few: counts and means only, no interval
      bg <- if (few) M[0, , drop = FALSE] else rt_boot_means(M, G$game_id[i], n_boot, seed = SEED)
      bd <- if (few) M[0, , drop = FALSE] else rt_boot_means(M, G$game_date[i], n_boot, seed = SEED)
      data.frame(feature = f, value = val, games = length(i), home_wins = sum(M[, "win"]), too_few = few,
                 home_win_share = mean(M[, "win"]), win_game_lo = rt_q95(bg[, "win"])[1], win_game_hi = rt_q95(bg[, "win"])[2],
                 mean_margin = mean(M[, "margin"]), margin_game_lo = rt_q95(bg[, "margin"])[1], margin_game_hi = rt_q95(bg[, "margin"])[2],
                 adj_margin = mean(M[, "adj_margin"]), adj_game_lo = rt_q95(bg[, "adj_margin"])[1], adj_game_hi = rt_q95(bg[, "adj_margin"])[2],
                 adj_date_lo = rt_q95(bd[, "adj_margin"])[1], adj_date_hi = rt_q95(bd[, "adj_margin"])[2],
                 adj_win = mean(M[, "adj_win"]), adj_win_game_lo = rt_q95(bg[, "adj_win"])[1], adj_win_game_hi = rt_q95(bg[, "adj_win"])[2],
                 mean_production_term = mean(M[, "S"]), stringsAsFactors = FALSE)
    }))
  }))
}

# size of production's term, in points: margin ~ 1 + dA + lambda * S, and by component
term_size <- function(G, dA, n_boot = N_BOOT) {
  X <- cbind(intercept = 1, dA = dA, S = G$S)
  co <- stats::lm.fit(X, G$margin)$coefficients
  bg <- rt_boot_coef(X, G$margin, G$game_id, n_boot, seed = SEED)
  bd <- rt_boot_coef(X, G$margin, G$game_date, n_boot, seed = SEED)
  Xc <- cbind(intercept = 1, dA = dA, X_of(G, "prod_refit"))
  cc <- stats::lm.fit(Xc, G$margin)$coefficients
  cg <- rt_boot_coef(Xc, G$margin, G$game_id, n_boot, seed = SEED)
  cd <- rt_boot_coef(Xc, G$margin, G$game_date, n_boot, seed = SEED)
  lg <- fit_logit(X, G$home_win)
  comps <- names(PROD_CONST)
  list(games = nrow(G), mean_S = mean(G$S), sd_S = sd(G$S),
       lambda = unname(co["S"]), lambda_game = rt_q95(bg[, "S"]), lambda_date = rt_q95(bd[, "S"]),
       home_term_points = unname(co["intercept"]), home_term_game = rt_q95(bg[, "intercept"]),
       lambda_logit_in_points = unname(lg["S"] / C_PROD),
       components = data.frame(component = comps, production = unname(PROD_CONST[comps]), fitted_points = unname(cc[comps]),
                               game_lo = apply(cg[, comps], 2, rt_q95)[1, ], game_hi = apply(cg[, comps], 2, rt_q95)[2, ],
                               date_lo = apply(cd[, comps], 2, rt_q95)[1, ], date_hi = apply(cd[, comps], 2, rt_q95)[2, ],
                               games_nonzero = colSums(Xc[, comps] != 0), row.names = NULL))
}
size_word <- function(lo, hi) ifelse(hi < 1, "too large", ifelse(lo > 1, "too small", "about right"))

# per-season rest effects (margin points; game bootstrap): needs no arena
season_effects <- function(G, dA, n_boot = N_DESC) {
  do.call(rbind, lapply(sort(unique(G$season)), function(s) {
    i <- which(G$season == s & G$season_type == 2L)
    X <- cbind(intercept = 1, dA = dA[i], h_b2b = G$h_b2b[i], a_b2b = G$a_b2b[i], rest_diff = G$rest_diff[i])
    co <- stats::lm.fit(X, G$margin[i])$coefficients
    bg <- rt_boot_coef(X, G$margin[i], G$game_id[i], n_boot, seed = SEED)
    known <- all(G$h_arena_known[i] & G$a_arena_known[i])
    lam <- if (known) { Xs <- cbind(1, dA[i], S = G$S[i]); b2 <- rt_boot_coef(Xs, G$margin[i], G$game_id[i], n_boot, seed = SEED)
      c(stats::lm.fit(Xs, G$margin[i])$coefficients[3], rt_q95(b2[, 3])) } else c(NA, NA, NA)
    data.frame(season = s, games = length(i), home_b2b_games = sum(G$h_b2b[i]), visitor_b2b_games = sum(G$a_b2b[i]),
               home_term = co[["intercept"]], visitor_b2b_points = co[["a_b2b"]], visitor_b2b_lo = rt_q95(bg[, "a_b2b"])[1],
               visitor_b2b_hi = rt_q95(bg[, "a_b2b"])[2], home_b2b_points = co[["h_b2b"]], home_b2b_lo = rt_q95(bg[, "h_b2b"])[1],
               home_b2b_hi = rt_q95(bg[, "h_b2b"])[2], rest_diff_points = co[["rest_diff"]], rest_diff_lo = rt_q95(bg[, "rest_diff"])[1],
               rest_diff_hi = rt_q95(bg[, "rest_diff"])[2], lambda = unname(lam[1]), lambda_lo = lam[2], lambda_hi = lam[3],
               too_few_b2b = min(sum(G$h_b2b[i]), sum(G$a_b2b[i])) < TOO_FEW)
  }))
}
# b2b gap (visitor b2b minus home b2b, adjusted margin points) by era, pooled
era_effects <- function(G, dA, eras, n_boot = N_DESC) {
  do.call(rbind, lapply(names(eras), function(e) {
    i <- which(G$season %in% eras[[e]] & G$season_type == 2L)
    if (!length(i)) return(NULL)
    X <- cbind(intercept = 1, dA = dA[i], h_b2b = G$h_b2b[i], a_b2b = G$a_b2b[i], rest_diff = G$rest_diff[i])
    for (s in eras[[e]][-1]) if (s %in% G$season[i]) X <- cbind(X, setNames(as.numeric(G$season[i] == s), paste0("s", s)))
    co <- stats::lm.fit(X, G$margin[i])$coefficients
    bg <- rt_boot_coef(X, G$margin[i], G$game_date[i], n_boot, seed = SEED)
    data.frame(era = e, seasons = paste(intersect(eras[[e]], G$season[i]), collapse = " "), games = length(i),
               visitor_b2b_games = sum(G$a_b2b[i]), home_b2b_games = sum(G$h_b2b[i]),
               visitor_b2b_points = co[["a_b2b"]], visitor_b2b_date_lo = rt_q95(bg[, "a_b2b"])[1], visitor_b2b_date_hi = rt_q95(bg[, "a_b2b"])[2],
               home_b2b_points = co[["h_b2b"]], home_b2b_date_lo = rt_q95(bg[, "h_b2b"])[1], home_b2b_date_hi = rt_q95(bg[, "h_b2b"])[2],
               rest_diff_points = co[["rest_diff"]], rest_diff_date_lo = rt_q95(bg[, "rest_diff"])[1], rest_diff_date_hi = rt_q95(bg[, "rest_diff"])[2])
  }))
}
b2b_share <- function(G) do.call(rbind, lapply(sort(unique(G$season)), function(s) {
  i <- G$season == s & G$season_type == 2L
  data.frame(season = s, games = sum(i), team_games = 2 * sum(i), b2b_team_games = sum(G$h_b2b[i]) + sum(G$a_b2b[i]),
             three_in_four_team_games = sum(G$h_three_in_four[i]) + sum(G$a_three_in_four[i]),
             visitor_mean_miles = mean(G$a_miles[i]), mean_production_term = mean(G$S[i]))
}))

# ---- Fit phase ----------------------------------------------------------------------------------
if (PHASE == "fit") {
  L <- load_seasons(FIT)
  G <- L$G
  if (!all(G$h_arena_known & G$a_arena_known)) stop("a fit-season game has an arena outside ARENA_DB")
  FC <- fit_core(L, FIT)
  K_all <- FC$K_all; K_fold <- FC$K_fold; P <- FC$P; fold_coef <- FC$fold_coef
  loso <- score_sets(G, P, "fit_loso_")
  per_season <- do.call(rbind, lapply(FIT, function(s) { i <- G$season == s & G$season_type == 2L
    data.frame(season = s, games = sum(i), model = VARIANTS, brier = colMeans((P[i, ] - G$home_win[i])^2), row.names = NULL) }))
  cal <- calib(G, P)
  # frozen model
  dA_all <- FC$dA_all
  reg <- G$season_type == 2L
  frozen <- FC$frozen
  write_frozen(FC, sum(reg), FROZEN_JSON)
  # descriptive and the term's size (fit seasons, in-sample adjustment; descriptive only)
  Gr <- G[reg, ]; dAr <- dA_all[reg]
  desc <- describe(Gr, dAr)
  size <- term_size(Gr, dAr)
  size$verdict_game <- size_word(size$lambda_game[1], size$lambda_game[2])
  size$verdict_date <- size_word(size$lambda_date[1], size$lambda_date[2])
  # sensitivity: without Toronto's 2020-21 home games (played in Tampa; ARENA_DB says Toronto)
  tam <- !(Gr$season == 2021L & Gr$home == "TOR")
  size_no_tampa <- term_size(Gr[tam, ], dAr[tam], n_boot = N_DESC)[c("games", "lambda", "lambda_game", "lambda_date")]
  # season trend: rest-only seasons too (no arena needed for rest)
  Lr <- load_seasons(REST_ONLY)
  Gall <- rbind(G[, intersect(names(G), names(Lr$G))], Lr$G[, intersect(names(G), names(Lr$G))])
  dA_trend <- dA_of(Gall, K_all)
  trend <- season_effects(Gall, dA_trend)
  eras <- list(`2006-07 to 2011-12` = REST_ONLY, `2013-14 to 2018-19` = c(2014L, 2018L, 2019L), `2020-21 to 2023-24` = c(2021L, 2022L, 2023L, 2024L))
  era <- era_effects(Gall, dA_trend, eras)
  shares <- b2b_share(Gall)
  # ---- look-ahead tests
  la <- list()
  # 1: schedule cut at each season's median date: features of earlier games unchanged
  la$truncation <- do.call(rbind, lapply(FIT, function(s) {
    sc <- L$sched[L$sched$season == s, c("season", "game_id", "game_date", "home", "away")]
    cut <- median(sc$game_date)
    a <- features_of(sc)$ts; b <- features_of(sc[sc$game_date <= cut, ])$ts
    m <- match(paste(b$game_id, b$team), paste(a$game_id, a$team))
    cols <- c("rest", "b2b", "three_in_four", "run_index", "miles", "tz_shift", "prod_drag")
    data.frame(season = s, cut = format(cut), team_games_checked = nrow(b),
               identical = sum(apply(sapply(cols, function(cl) mapply(identical, a[[cl]][m], b[[cl]])), 1, all)))
  }))
  # 2: the rating at a seeded 300 team-games, the slow way
  set.seed(SEED); samp <- sample(nrow(L$tg), 300); tg <- L$tg
  slow <- sapply(samp, function(i) { e <- tg[tg$season == tg$season[i] & tg$team == tg$team[i] & tg$game_date < tg$game_date[i], ]
    if (!nrow(e)) 0 else qf_rating(sum(e$pf_a), sum(e$nf_a), sum(e$pa_a), sum(e$na_a)) })
  la$rating_slow_way <- list(team_games = length(samp), max_abs_difference = max(abs(slow - tg$r_a[samp])))
  # 3: features use no result: scramble every score and recompute features
  la$no_result_input <- "features_of() receives season, game_id, game_date, home, away only (see load_seasons); no score column is passed"
  # ---- second derivation of the headline: production's own function row by row, then lm()
  ts <- L$ts
  slow_drag <- mapply(function(team, venue, prev, gap, first) {
    if (first) return(0)
    dr <- max(0, as.integer(round(gap)) - 1L)
    as.numeric(FTE$calculate_travel_fatigue(venue, prev, days_rest = dr, is_back_to_back = dr == 0L)$fatigue_drag_pts)
  }, ts$team, ts$venue, ts$prev_venue, ts$gap, ts$first_game)
  drag_match <- sum(abs(slow_drag - ts$prod_drag) < 1e-9)
  hk <- paste(ts$game_id, ts$is_home)
  S2 <- slow_drag[match(paste(Gr$game_id, FALSE), hk)] - slow_drag[match(paste(Gr$game_id, TRUE), hk)]
  lm2 <- stats::lm(Gr$margin ~ dAr + S2)
  second <- list(team_games = nrow(ts), drag_equal_to_production_function = drag_match,
                 lambda_lm = unname(coef(lm2)[3]), lambda_main = size$lambda,
                 lambda_se_lm = unname(sqrt(diag(vcov(lm2)))[3]))
  # ---- production's logged term in 2026-27 against this reproduction (schedule only, no result)
  prodlog <- tryCatch({
    lg <- utils::read.csv(file.path(SHARED, "prediction_accuracy_log.csv"), stringsAsFactors = FALSE)
    lg <- lg[lg$log_source == "LOGGED_PREGAME" & is.finite(lg$comp_schedule), ]
    r27 <- get_tg(CURRENT); s27 <- schedule_of(r27, CURRENT)
    f27 <- features_of(s27[, c("season", "game_id", "game_date", "home", "away")])$gf
    f27$S <- f27$a_prod_drag - f27$h_prod_drag
    m <- match(as.character(lg$game_id), f27$game_id)
    d <- lg$comp_schedule[!is.na(m)] - f27$S[m[!is.na(m)]]
    list(logged_games = nrow(lg), matched = sum(!is.na(m)), equal_to_0_01 = sum(abs(d) < 0.011),
         differ = sum(abs(d) >= 0.011), max_abs_difference = if (length(d)) max(abs(d)) else NA,
         differing_games = paste(lg$game_id[!is.na(m)][abs(d) >= 0.011], collapse = " "))
  }, error = function(e) list(error = conditionMessage(e)))
  # ---- hand-check sample: 30 seeded team-games from the fit seasons
  set.seed(SEED + 1L)
  hs <- ts[!ts$first_game, ][sample(sum(!ts$first_game), 30), ]
  hs$prev2 <- sapply(seq_len(nrow(hs)), function(i) { x <- ts[ts$season == hs$season[i] & ts$team == hs$team[i] & ts$game_date < hs$game_date[i], ]
    x <- tail(x, 3); paste(sprintf("%s %s %s", x$game_date, ifelse(x$is_home, "v", "@"), x$opp), collapse = "; ") })
  hand <- hs[, c("season", "game_id", "game_date", "team", "opp", "is_home", "venue", "prev_date", "prev_venue", "rest",
                 "b2b", "three_in_four", "run_index", "miles", "tz_shift", "prod_drag", "prev2")]
  utils::write.csv(hand, file.path(OUT, "rest_travel_handcheck.csv"), row.names = FALSE)
  # games table for a row-by-row match
  utils::write.csv(cbind(G[, c("season", "game_id", "game_date", "season_type", "home", "away", "margin", "home_win", "h_rest", "a_rest",
                               "h_b2b", "a_b2b", "h_three_in_four", "a_three_in_four", "a_miles", "h_miles", "a_tz_shift", "a_run_index",
                               "h_run_index", "S")], dA = dA_all, round(P, 5)), file.path(OUT, "rest_travel_games_fit.csv"), row.names = FALSE)
  write_rds_atomic(list(G = G, P = P, dA = dA_all), file.path(OWN, "fit_objects.rds"))
  res <- list(
    issue = 570L, phase = "fit", skill = "stat-study v1.2", seed = SEED, n_boot = N_BOOT, n_boot_descriptive = N_DESC,
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
    settings = list(fit = FIT, rest_only = REST_ONLY, c_prod = C_PROD, k_all = K_all, k_fold = setNames(as.list(K_fold), FIT)),
    games = list(regular = sum(reg), postseason = sum(G$season_type == 3L)),
    loso = loso, loso_per_season = per_season, calibration_loso = cal, fold_coefficients = fold_coef,
    frozen = lapply(frozen, as.list),
    descriptive = desc, term_size = size, term_size_without_tampa = size_no_tampa,
    season_effects = trend, era_effects = era, schedule_load = shares,
    lookahead = la, second_derivation = second, production_log_2027 = prodlog,
    schedule_completeness = completeness(rbind(L$sched, Lr$sched)),
    runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(res, FIT_JSON)
  message("fit written: ", FIT_JSON)
  quit(status = 0)
}

# ---- Holdout phase ----------------------------------------------------------------------------
if (PHASE == "holdout") {
  holdout_gate()
  FZ <- read_frozen(FROZEN_JSON)
  co <- FZ$co
  L <- load_seasons(c(HOLDOUT, CURRENT))
  G <- L$G
  unknown <- sum(!(G$h_arena_known & G$a_arena_known))
  if (unknown) stop(unknown, " holdout games with an arena outside ARENA_DB")
  dA <- dA_of(G, FZ$k)
  P <- holdout_forecasts(G, FZ)
  ho <- G$season %in% HOLDOUT
  cu <- G$season == CURRENT
  hold <- score_sets(G[ho, ], P[ho, , drop = FALSE], "holdout_")
  curr <- score_sets(G[cu, ], P[cu, , drop = FALSE], "current_")
  cal <- calib(G[ho, ], P[ho, , drop = FALSE])
  reg <- G$season_type == 2L
  size_h <- term_size(G[ho & reg, ], dA[ho & reg])
  size_h$verdict_game <- size_word(size_h$lambda_game[1], size_h$lambda_game[2])
  size_h$verdict_date <- size_word(size_h$lambda_date[1], size_h$lambda_date[2])
  size_c <- term_size(G[cu & reg, ], dA[cu & reg], n_boot = N_DESC)[c("games", "mean_S", "lambda", "lambda_game", "lambda_date")]
  desc_h <- describe(G[ho & reg, ], dA[ho & reg])
  trend_h <- season_effects(G, dA)
  shares_h <- b2b_share(G)
  # verdicts: LOSO and holdout, game and date block, must agree
  FR <- fromJSON(FIT_JSON, simplifyVector = TRUE)
  fl <- FR$loso$diffs; fl <- fl[fl$set == "fit_loso_regular_all", ]
  hd <- hold$diffs[hold$diffs$set == "holdout_regular_all", ]
  verdicts <- do.call(rbind, lapply(VERDICT_VARIANTS, function(v) {
    a <- fl[fl$model == v, ]; b <- hd[hd$model == v, ]
    vs <- c(verdict3(a$game_lo, a$game_hi), verdict3(a$date_lo, a$date_hi), verdict3(b$game_lo, b$game_hi), verdict3(b$date_lo, b$date_hi))
    data.frame(variant = v, loso_brier_diff = a$brier_diff, loso_game = vs[1], loso_date = vs[2],
               holdout_brier_diff = b$brier_diff, holdout_game_lo = b$game_lo, holdout_game_hi = b$game_hi,
               holdout_date_lo = b$date_lo, holdout_date_hi = b$date_hi, holdout_game = vs[3], holdout_date = vs[4],
               verdict = if (length(unique(vs)) == 1) vs[1] else "no different (checks disagree)", stringsAsFactors = FALSE)
  }))
  # second derivation of the holdout headline Brier differences from the saved table, by a plain loop
  sec <- sapply(VERDICT_VARIANTS, function(v) { i <- which(ho & reg); s <- 0
    for (j in i) s <- s + (P[j, v] - G$home_win[j])^2 - (P[j, "ref"] - G$home_win[j])^2; s / length(i) })
  utils::write.csv(cbind(G[, c("season", "game_id", "game_date", "season_type", "home", "away", "margin", "home_win", "h_rest", "a_rest",
                               "h_b2b", "a_b2b", "a_miles", "a_tz_shift", "S")], dA = dA, round(P, 5)),
                   file.path(OUT, "rest_travel_games_holdout.csv"), row.names = FALSE)
  res <- list(
    issue = 570L, phase = "holdout", skill = "stat-study v1.2", seed = SEED, n_boot = N_BOOT,
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
    games = list(holdout_regular = sum(ho & reg), holdout_post = sum(ho & !reg), current_regular = sum(cu & reg),
                 current_last_date = format(max(G$game_date[cu]))),
    md5 = lapply(L$parts, function(p) p$counts$md5),
    holdout = hold, current = curr, calibration_holdout = cal, verdicts = verdicts,
    term_size_holdout = size_h, term_size_current = size_c, descriptive_holdout = desc_h,
    season_effects = trend_h, schedule_load = shares_h,
    second_derivation_brier_diff = as.list(sec),
    schedule_completeness = completeness(L$sched),
    runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(res, HOLD_JSON)
  message("holdout written: ", HOLD_JSON)
}
