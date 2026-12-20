# ==============================================================================
# tools/q13_forecast_study.R - does a team rating built from the first three
# quarters forecast NBA game results better than the usual figures?
# (NBA_analytics#559; skill stat-study v1.2)
#
# Research only, and a BACKTEST throughout: nothing here is a ledger forecast,
# nothing feeds the pipeline or the site. Reads play-by-play read-only; writes
# only cache/q13/ (gitignored) and docs/research/q13_forecast_*.
#
# Phases (Q13_PHASE):
#   rules    fit seasons only. Derives team-game tables, counts games, sets the
#            previous-season home win shares. Scores no forecast, computes no rating.
#   fit      fit seasons only; needs the rules file. Reliability curves,
#            leave-one-season-out scores, look-ahead tests, and the frozen model
#            (docs/research/q13_forecast_frozen.json) the holdout is scored with.
#   holdout  needs the frozen model. Scores 2024-25 and 2025-26 once; shows
#            2026-27 (in progress), never fitted. Refuses to run twice.
#
# Seed 559 (issue number).
# Usage: Q13_PHASE=rules|fit|holdout Rscript tools/q13_forecast_study.R
#   Q13_N_BOOT        game-bootstrap resamples (default 2000; smaller for a smoke run)
#   Q13_PBP_DIR       folder with pbp_<season>.rds, the #556 download
#                     (default ../fourth-quarter-556/cache/q4, read-only)
#   Q13_SHARED_CACHE  project cache folder for 2025-26 and 2026-27 (default ../../cache)
#   Q13_BOX           team box-score cache (default ../../box_scores_cache.rds)
#   Q13_LEDGER        forecast ledger (default ../../web/public/data/forecast_ledger.json)
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R")
source("R/live_possession.R")
source("R/fourth_quarter.R")
source("R/q13_forecast.R")
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
LEDGER_FNS <- new.env()
sys.source("tools/build_forecast_ledger.R", envir = LEDGER_FNS)   # defines functions only

PHASE <- Sys.getenv("Q13_PHASE", "")
if (!PHASE %in% c("rules", "fit", "holdout")) stop("Set Q13_PHASE to rules, fit or holdout")
SEED <- 559L
N_BOOT <- as.integer(Sys.getenv("Q13_N_BOOT", "2000"))
PBP_DIR <- Sys.getenv("Q13_PBP_DIR", file.path("..", "fourth-quarter-556", "cache", "q4"))
SHARED <- Sys.getenv("Q13_SHARED_CACHE", file.path("..", "..", "cache"))
BOX_PATH <- Sys.getenv("Q13_BOX", file.path("..", "..", "box_scores_cache.rds"))
LEDGER_PATH <- Sys.getenv("Q13_LEDGER", file.path("..", "..", "web", "public", "data", "forecast_ledger.json"))
OWN <- file.path("cache", "q13")
OUT <- file.path("docs", "research")
RULES_JSON <- file.path(OUT, "q13_forecast_rules.json")
FIT_JSON <- file.path(OUT, "q13_forecast_study_results.json")
FROZEN_JSON <- file.path(OUT, "q13_forecast_frozen.json")
HOLD_JSON <- file.path(OUT, "q13_forecast_holdout_results.json")
dir.create(OWN, recursive = TRUE, showWarnings = FALSE)
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
t_start <- Sys.time()

Q4_RULES <- fromJSON(file.path(OUT, "fourth_quarter_rules.json"), simplifyVector = TRUE)
FIT <- as.integer(Q4_RULES$seasons$usable_fit)      # the fit seasons of #556
HOLDOUT <- c(2025L, 2026L)
CURRENT <- 2027L
if (any(FIT %in% c(HOLDOUT, CURRENT, 2020L))) stop("holdout, current or 2019-20 season in the fit list")

# ---- Rules fixed before any forecast is scored ---------------------------------------
GARBAGE_MAIN <- QF_GARBAGE_RULE   # the #556 rule, named in R/q13_forecast.R
EARLY_GAMES <- 20L              # a game is "early" when either team has played fewer than this
GRID_MAX <- 41L                 # games per half for the reliability curve
MIN_UNITS <- 30L
BASES <- c(a = "full game", b = "quarters 1-3", c = "full game, garbage time dropped", d = "quarter 1")
SENS <- c(a_est = "full game, estimated possessions", b_est = "quarters 1-3, estimated possessions",
          a_margin = "full game, points margin per game", b_margin = "quarters 1-3, points margin per game")
REFS <- c("coin_flip", "home_record", "a")   # paired differences are taken against each of these

# ---- Loading --------------------------------------------------------------------------
pbp_path <- function(s) if (s %in% c(2026L, 2027L)) file.path(SHARED, sprintf("nba_pbp_%d.rds", s)) else
  file.path(PBP_DIR, sprintf("pbp_%d.rds", s))
get_tg <- function(s) {
  f <- file.path(OWN, sprintf("tg_%d.rds", s))
  if (file.exists(f) && s != CURRENT) return(readRDS(f))
  p <- pbp_path(s)
  if (!file.exists(p)) stop("missing play-by-play file ", p, "; this script does not download")
  md5 <- unname(tools::md5sum(p))
  r <- qf_team_games(readRDS(p), GARBAGE_MAIN, tag = sprintf("Q13 %d", s))
  r$tg$season <- s
  r$counts$season <- s; r$counts$source <- p; r$counts$md5 <- md5
  r$counts$md5_as_checked_in_556 <- {
    m <- Q4_RULES$data_checks[[as.character(s)]]$md5
    if (is.null(m)) NA else identical(m, md5)
  }
  saveRDS(r, f)
  r
}

# candidate sums: points for, possessions for, points against, possessions against
add_sums <- function(tg) {
  g100 <- rep(100, nrow(tg))
  reg_pf <- tg$off_pts_q13 + tg$off_pts_q4_all; reg_pa <- tg$def_pts_q13 + tg$def_pts_q4_all
  S <- list(
    a = list(reg_pf, tg$off_poss_q13 + tg$off_poss_q4_all, reg_pa, tg$def_poss_q13 + tg$def_poss_q4_all),
    b = list(tg$off_pts_q13, tg$off_poss_q13, tg$def_pts_q13, tg$def_poss_q13),
    c = list(tg$off_pts_q13 + tg$off_pts_q4_main, tg$off_poss_q13 + tg$off_poss_q4_main,
             tg$def_pts_q13 + tg$def_pts_q4_main, tg$def_poss_q13 + tg$def_poss_q4_main),
    d = list(tg$off_pts_q1, tg$off_poss_q1, tg$def_pts_q1, tg$def_poss_q1),
    a_est = list(reg_pf, tg$off_est_q13 + tg$off_est_q4, reg_pa, tg$def_est_q13 + tg$def_est_q4),
    b_est = list(tg$off_pts_q13, tg$off_est_q13, tg$def_pts_q13, tg$def_est_q13),
    a_margin = list(reg_pf, g100, reg_pa, g100),
    b_margin = list(tg$off_pts_q13, g100, tg$def_pts_q13, g100))
  for (b in names(S)) for (i in 1:4) tg[[paste0(c("pf_", "nf_", "pa_", "na_")[i], b)]] <- S[[b]][[i]]
  tg
}

# walk-forward ratings (games of the same team and season on a strictly earlier date)
add_ratings <- function(tg) {
  key <- paste(tg$season, tg$team)
  for (b in c(names(BASES), names(SENS))) {
    cols <- paste0(c("pf_", "nf_", "pa_", "na_"), b)
    P <- qf_prior_sums(key, tg$game_date, tg[, cols])
    tg[[paste0("r_", b)]] <- qf_rating(P[, 1], P[, 2], P[, 3], P[, 4], empty = 0)
    tg$n_prior <- P[, "n_prior"]
  }
  # the look-ahead control: quarters 1-3 over the whole season, this game included
  tot <- rowsum(as.matrix(tg[, c("pf_b", "nf_b", "pa_b", "na_b")]), key)[key, , drop = FALSE]
  tg$r_b_leak <- qf_rating(tot[, 1], tot[, 2], tot[, 3], tot[, 4])
  tg
}

game_table <- function(tg) {
  h <- tg[tg$home, ]; a <- tg[!tg$home, ]
  a <- a[match(h$game_id, a$game_id), ]
  if (anyNA(a$game_id)) stop("a game without an away row")
  if (any(h$final_for == h$final_against)) stop("tied final score")
  g <- data.frame(season = h$season, game_id = h$game_id, game_date = h$game_date, season_type = h$season_type,
                  home = h$team, away = a$team, home_points = h$final_for, away_points = a$final_for,
                  home_win = as.numeric(h$final_for > h$final_against), overtime = h$periods > 4,
                  n_home = h$n_prior, n_away = a$n_prior, stringsAsFactors = FALSE)
  for (b in c(names(BASES), names(SENS), "b_leak")) {
    g[[paste0("rh_", b)]] <- h[[paste0("r_", b)]]; g[[paste0("ra_", b)]] <- a[[paste0("r_", b)]]
  }
  g[order(g$season, g$game_date, g$game_id), ]
}

# the home-record baseline: the ledger's own definition (tools/build_forecast_ledger.R),
# given only games on earlier dates
home_record_baseline <- function(g, prev_rate) {
  out <- numeric(nrow(g))
  for (s in unique(g$season)) {
    i <- which(g$season == s)
    start <- as.POSIXct(paste(g$game_date[i], "00:00:00"), tz = "UTC")
    res <- data.frame(home_team = g$home[i], away_team = g$away[i], home_won = g$home_win[i] == 1,
                      game_start = start, stringsAsFactors = FALSE)
    out[i] <- LEDGER_FNS$baseline_home_record(g$home[i], g$away[i], start, res, prev_rate[[as.character(s)]])
  }
  out
}

prev_home_rate <- function(s, box = NULL) {
  p <- s - 1L
  if (file.exists(pbp_path(p)) && p != 2020L) {
    t <- get_tg(p)$tg
    r <- t[t$home & t$season_type == 2L, ]
    tied <- sum(r$final_for == r$final_against)      # a final score the release has wrong; left out
    r <- r[r$final_for != r$final_against, ]
    return(list(season = s, previous = p, source = "play-by-play finals, games passing the checks",
                games = nrow(r), home_wins = sum(r$final_for > r$final_against), tied_finals_left_out = tied,
                rate = mean(r$final_for > r$final_against)))
  }
  if (is.null(box)) box <- readRDS(BOX_PATH)
  b <- box[box$season == p & as.integer(box$season_type) == 2L, ]
  cnt <- table(b$team_abbreviation)
  nba <- names(cnt)[cnt >= 20]
  rate <- LEDGER_FNS$previous_season_home_win_rate(box, s, nba)
  hb <- b[b$team_home_away == "home" & b$team_abbreviation %in% nba & b$opponent_team_abbreviation %in% nba &
            !is.na(b$team_winner), ]
  hb <- hb[!duplicated(as.character(hb$game_id)), ]
  list(season = s, previous = p, source = "team box-score cache (no play-by-play file for that season)",
       games = nrow(hb), home_wins = sum(as.logical(hb$team_winner)), tied_finals_left_out = 0L, rate = rate)
}

# ---- Scoring ---------------------------------------------------------------------------
# P: games x models matrix of home win probabilities. Returns per-model scores with
# game-bootstrap intervals and paired differences (model minus reference; negative
# Brier or log-loss difference = the model scored better).
score_block <- function(P, y, label, refs = REFS, n_boot = N_BOOT) {
  set.seed(SEED)
  refs <- intersect(refs, colnames(P))
  B <- sapply(colnames(P), function(m) qf_brier(P[, m], y))
  L <- sapply(colnames(P), function(m) qf_logloss(P[, m], y))
  A <- sapply(colnames(P), function(m) qf_accuracy(P[, m], y))
  bs <- qf_boot_means(cbind(B, L, A), n_boot)
  k <- ncol(P); iB <- 1:k; iL <- k + 1:k; iA <- 2 * k + 1:k
  ci <- function(M) t(apply(M, 2, qf_q95))
  tab <- data.frame(set = label, model = colnames(P), games = length(y), home_wins = sum(y),
                    brier = colMeans(B), brier_lo = ci(bs[, iB])[, 1], brier_hi = ci(bs[, iB])[, 2],
                    logloss = colMeans(L), logloss_lo = ci(bs[, iL])[, 1], logloss_hi = ci(bs[, iL])[, 2],
                    accuracy = colMeans(A), accuracy_lo = ci(bs[, iA])[, 1], accuracy_hi = ci(bs[, iA])[, 2],
                    row.names = NULL, stringsAsFactors = FALSE)
  diffs <- do.call(rbind, lapply(refs, function(r) {
    j <- match(r, colnames(P))
    dB <- bs[, iB] - bs[, iB[j]]; dL <- bs[, iL] - bs[, iL[j]]; dA <- bs[, iA] - bs[, iA[j]]
    data.frame(set = label, model = colnames(P), against = r, games = length(y),
               brier_diff = colMeans(B) - mean(B[, j]), brier_diff_lo = ci(dB)[, 1], brier_diff_hi = ci(dB)[, 2],
               logloss_diff = colMeans(L) - mean(L[, j]), logloss_diff_lo = ci(dL)[, 1], logloss_diff_hi = ci(dL)[, 2],
               accuracy_diff = colMeans(A) - mean(A[, j]), accuracy_diff_lo = ci(dA)[, 1], accuracy_diff_hi = ci(dA)[, 2],
               row.names = NULL, stringsAsFactors = FALSE)[colnames(P) != r, ]
  }))
  list(scores = tab, diffs = diffs)
}
SUBSETS <- function(g) list(
  regular_all = g$season_type == 2L,
  regular_early = g$season_type == 2L & pmin(g$n_home, g$n_away) < EARLY_GAMES,
  regular_later = g$season_type == 2L & pmin(g$n_home, g$n_away) >= EARLY_GAMES,
  postseason = g$season_type == 3L)
score_sets <- function(g, P, prefix = "") {
  ss <- SUBSETS(g)
  res <- lapply(names(ss), function(nm) {
    i <- ss[[nm]]
    if (sum(i) < 30) return(list(scores = data.frame(set = paste0(prefix, nm), model = NA, games = sum(i)), diffs = NULL))
    score_block(P[i, , drop = FALSE], g$home_win[i], paste0(prefix, nm))
  })
  list(scores = do.call(rbind, lapply(res, function(r) if (ncol(r$scores) > 3) r$scores)),
       diffs = do.call(rbind, lapply(res, `[[`, "diffs")),
       too_few = unlist(lapply(res, function(r) if (ncol(r$scores) == 3) setNames(r$scores$games, r$scores$set))))
}
verdict3 <- function(lo, hi) ifelse(is.na(lo) | is.na(hi), "too few to judge",
                                    ifelse(hi < 0, "better", ifelse(lo > 0, "worse", "no different")))

# probabilities for a set of games, given k per base and a coefficient table
diffs_for <- function(g, k) {
  D <- list()
  for (b in names(BASES)) {
    D[[b]] <- g[[paste0("rh_", b)]] - g[[paste0("ra_", b)]]
    D[[paste0(b, "_shrunk")]] <- qf_rel(g$n_home, k[[b]]) * g[[paste0("rh_", b)]] -
      qf_rel(g$n_away, k[[b]]) * g[[paste0("ra_", b)]]
  }
  for (b in c(names(SENS), "b_leak")) D[[b]] <- g[[paste0("rh_", b)]] - g[[paste0("ra_", b)]]
  as.data.frame(D)
}
MODELS <- c(as.vector(rbind(names(BASES), paste0(names(BASES), "_shrunk"))), names(SENS), "b_leak")

load_all <- function(seasons) {
  parts <- lapply(seasons, get_tg)
  tg <- do.call(rbind, lapply(parts, `[[`, "tg"))
  list(tg = add_ratings(add_sums(tg)), counts = lapply(parts, `[[`, "counts"))
}
wj <- function(x, path, digits = 4) write(toJSON(x, auto_unbox = TRUE, digits = digits, na = "null", pretty = TRUE), path)

# ---- Rules phase -------------------------------------------------------------------------
if (PHASE == "rules") {
  need_prev <- setdiff(FIT - 1L, c(FIT, 2020L))
  counts <- list()
  for (s in sort(c(FIT, need_prev))) {
    t0 <- Sys.time(); r <- get_tg(s); counts[[as.character(s)]] <- r$counts
    message(sprintf("%d: kept %s regular, %s post (%.0fs)", s, r$counts$regular_games_kept, r$counts$post_games_kept,
                    as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  }
  box <- readRDS(BOX_PATH)
  prev <- lapply(c(FIT, HOLDOUT, CURRENT), function(s) if ((s - 1L) %in% c(HOLDOUT)) NULL else prev_home_rate(s, box))
  prev <- Filter(Negate(is.null), prev)
  # game counts by set, from the schedule alone (no rating, no score)
  tg <- do.call(rbind, lapply(FIT, function(s) get_tg(s)$tg))
  P <- qf_prior_sums(paste(tg$season, tg$team), tg$game_date, matrix(1, nrow(tg), 1))
  tg$n_prior <- P[, "n_prior"]
  h <- tg[tg$home, ]; a <- tg[!tg$home, ]; a <- a[match(h$game_id, a$game_id), ]
  g <- data.frame(season = h$season, season_type = h$season_type, n_home = h$n_prior, n_away = a$n_prior)
  ss <- SUBSETS(g)
  by_season <- do.call(rbind, lapply(FIT, function(s) data.frame(season = s,
    regular_all = sum(ss$regular_all & g$season == s), regular_early = sum(ss$regular_early & g$season == s),
    regular_later = sum(ss$regular_later & g$season == s), postseason = sum(ss$postseason & g$season == s))))
  same_day <- sum(duplicated(paste(tg$season, tg$team, tg$game_date)))
  rules <- list(
    issue = 559L, phase = "rules", skill = "stat-study v1.2", seed = SEED,
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
    seasons = list(fit = FIT, holdout = HOLDOUT, in_progress = CURRENT, dropped_by_rule = 2020L,
                   note = "fit seasons are the usable fit seasons of NBA_analytics#556 (fourth_quarter_rules.json)"),
    candidates = as.list(BASES), shrunk = "each candidate times n / (n + k), n = the team's games so far, k fitted to that candidate's odd/even split-half curve on fit seasons",
    sensitivity = as.list(SENS), references = REFS,
    settings = list(garbage_rule = GARBAGE_MAIN, early_games = EARLY_GAMES, grid_max = GRID_MAX, min_units = MIN_UNITS,
                    n_boot = 2000L, logloss_clamp = 1e-6,
                    baseline_prior_wins = LEDGER_FNS$BASELINE_PRIOR_WINS, baseline_prior_losses = LEDGER_FNS$BASELINE_PRIOR_LOSSES),
    previous_season_home_win_share = do.call(rbind, lapply(prev, as.data.frame)),
    games_by_set = by_season,
    games_by_set_total = as.list(colSums(by_season[, -1])),
    same_team_two_games_one_date = same_day,
    data_checks = counts,
    runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(rules, RULES_JSON)
  message("rules written: ", RULES_JSON)
  quit(status = 0)
}

if (!file.exists(RULES_JSON)) stop("rules file missing; run Q13_PHASE=rules first and commit it")
RULES <- fromJSON(RULES_JSON, simplifyVector = TRUE)
PREV <- setNames(RULES$previous_season_home_win_share$rate, RULES$previous_season_home_win_share$season)

# winners against the team box-score cache (a different source), where it has the season
winner_check <- function(g) {
  box <- readRDS(BOX_PATH)
  b <- box[box$team_home_away == "home" & !is.na(box$team_winner), c("game_id", "team_winner", "team_score")]
  b <- b[!duplicated(as.character(b$game_id)), ]
  m <- match(g$game_id, as.character(b$game_id))
  do.call(rbind, lapply(sort(unique(g$season)), function(s) {
    i <- g$season == s
    data.frame(season = s, games = sum(i), in_box_cache = sum(!is.na(m[i])),
               winner_agrees = sum(as.logical(b$team_winner[m[i]]) == (g$home_win[i] == 1), na.rm = TRUE),
               home_points_agree = sum(as.numeric(b$team_score[m[i]]) == g$home_points[i], na.rm = TRUE))
  }))
}

# ---- Fit phase ----------------------------------------------------------------------------
if (PHASE == "fit") {
  la <- load_all(FIT)
  tg <- la$tg
  g <- game_table(tg)
  g$home_record <- home_record_baseline(g, PREV)
  reg <- tg[tg$season_type == 2L, ]
  unit <- paste(reg$season, reg$team)
  # reliability curves, per candidate; k per left-out season and on all fit seasons
  set.seed(SEED)
  curves <- list(); K_all <- list(); K_fold <- list(); k_ci <- list()
  for (b in names(BASES)) {
    M <- qf_half_matrices(unit, as.numeric(reg$game_date), reg[[paste0("pf_", b)]], reg[[paste0("nf_", b)]],
                          reg[[paste0("pa_", b)]], reg[[paste0("na_", b)]], GRID_MAX)
    us <- as.integer(sub(" .*", "", rownames(M$A)))
    cv <- qf_curve(M, NULL, MIN_UNITS)
    K_all[[b]] <- qf_fit_k(cv$n, cv$r)
    cv$fitted <- qf_rel(cv$n, K_all[[b]]); cv$candidate <- b
    curves[[b]] <- cv
    K_fold[[b]] <- sapply(FIT, function(s) { c2 <- qf_curve(M, us != s, MIN_UNITS); qf_fit_k(c2$n, c2$r) })
    nU <- nrow(M$A)
    bk <- replicate(1000, { i <- sample.int(nU, nU, TRUE)
      c2 <- qf_curve(list(A = M$A[i, , drop = FALSE], B = M$B[i, , drop = FALSE]), NULL, MIN_UNITS)
      if (is.null(c2) || nrow(c2) < 3) NA else qf_fit_k(c2$n, c2$r) })
    k_ci[[b]] <- qf_q95(bk)
  }
  # leave-one-season-out: the map from rating difference to probability, and k, come from the other seasons
  P <- matrix(NA_real_, nrow(g), length(MODELS), dimnames = list(NULL, MODELS))
  fold_coef <- list()
  for (fi in seq_along(FIT)) {
    s <- FIT[fi]
    k <- lapply(K_fold, function(v) v[fi])
    D <- diffs_for(g, k)
    train <- g$season != s & g$season_type == 2L
    test <- g$season == s
    for (m in MODELS) {
      co <- qf_fit_map(D[[m]][train], g$home_win[train])
      P[test, m] <- qf_predict(co, D[[m]][test])
      fold_coef[[length(fold_coef) + 1]] <- data.frame(left_out = s, model = m, intercept = co[["intercept"]], slope = co[["slope"]])
    }
  }
  if (anyNA(P)) stop("a fit-season game has no forecast")
  P <- cbind(coin_flip = 0.5, home_record = g$home_record, P)
  loso <- score_sets(g, P, "fit_loso_")
  per_season <- do.call(rbind, lapply(FIT, function(s) {
    i <- g$season == s & g$season_type == 2L
    data.frame(season = s, games = sum(i), model = colnames(P), brier = colMeans(qf_brier(P[i, ], g$home_win[i])), row.names = NULL)
  }))
  cal <- do.call(rbind, lapply(setdiff(colnames(P), "coin_flip"), function(m) {
    i <- g$season_type == 2L
    cbind(model = m, qf_fifths(P[i, m], g$home_win[i]))
  }))
  # frozen model for the holdout: all fit seasons
  D <- diffs_for(g, K_all)
  train <- g$season_type == 2L
  frozen_coef <- do.call(rbind, lapply(MODELS, function(m) {
    co <- qf_fit_map(D[[m]][train], g$home_win[train])
    data.frame(model = m, intercept = co[["intercept"]], slope = co[["slope"]], train_games = sum(train))
  }))
  # look-ahead test 1: recompute a seeded sample of ratings the slow way (filter, then sum)
  set.seed(SEED)
  samp <- sample(nrow(tg), 600)
  slow <- t(sapply(samp, function(i) {
    e <- tg[tg$season == tg$season[i] & tg$team == tg$team[i] & tg$game_date < tg$game_date[i], ]
    c(n = nrow(e), sapply(names(BASES), function(b) if (!nrow(e)) 0 else
      qf_rating(sum(e[[paste0("pf_", b)]]), sum(e[[paste0("nf_", b)]]), sum(e[[paste0("pa_", b)]]), sum(e[[paste0("na_", b)]]))))
  }))
  fast <- cbind(n = tg$n_prior[samp], sapply(names(BASES), function(b) tg[[paste0("r_", b)]][samp]))
  la1 <- list(team_games_checked = length(samp), max_abs_difference = max(abs(slow - fast)),
              identical_to_1e9 = sum(apply(abs(slow - fast) < 1e-9, 1, all)))
  # look-ahead test 2: scramble everything on or after a cut date; earlier forecasts must not move
  tg2 <- tg
  cut <- as.Date(tapply(tg$game_date[tg$season_type == 2L], tg$season[tg$season_type == 2L], median), origin = "1970-01-01")
  late <- tg2$game_date >= cut[as.character(tg2$season)]
  sum_cols <- grep("^(pf|nf|pa|na)_", names(tg2), value = TRUE)
  for (cl in sum_cols) tg2[[cl]][late] <- tg2[[cl]][late] * runif(sum(late), 0.2, 3) + 1
  tg2 <- add_ratings(tg2)
  rc <- paste0("r_", names(BASES))
  same_before <- apply(abs(as.matrix(tg[, rc]) - as.matrix(tg2[, rc])) < 1e-9, 1, all)
  la2 <- list(cut = "each season's median regular-season date; every sum on or after it replaced by a random value",
              team_games_on_or_before_cut = sum(tg$game_date <= cut[as.character(tg$season)]),
              unchanged_on_or_before_cut = sum(same_before & tg$game_date <= cut[as.character(tg$season)]),
              team_games_after_cut = sum(tg$game_date > cut[as.character(tg$season)]),
              changed_after_cut = sum(!same_before & tg$game_date > cut[as.character(tg$season)]))
  # the fourth-quarter study's own team-game tables, where its cache is present
  q4chk <- do.call(rbind, lapply(FIT, function(s) {
    f <- file.path(PBP_DIR, sprintf("tg_%d.rds", s))
    if (!file.exists(f)) return(data.frame(season = s, rows = NA, rows_matched = NA, all_equal = NA))
    o <- readRDS(f)$tg; mine <- tg[tg$season == s, ]
    m <- match(paste(mine$game_id, mine$team), paste(o$game_id, o$team))
    cl <- c("off_pts_q13", "off_poss_q13", "def_pts_q13", "def_poss_q13", "off_pts_q4_all", "off_poss_q4_all",
            "off_pts_q4_main", "off_poss_q4_main", "def_pts_q4_main", "def_poss_q4_main")
    data.frame(season = s, rows = nrow(mine), rows_matched = sum(!is.na(m)),
               all_equal = nrow(o) == nrow(mine) && !anyNA(m) && all(as.matrix(mine[, cl]) == as.matrix(o[m, cl])))
  }))
  league_mean <- sapply(names(BASES), function(b) max(abs(tapply(reg[[paste0("r_", b)]][reg$n_prior >= 10],
                                                                 reg$season[reg$n_prior >= 10], mean))))
  saveRDS(list(g = g, P = P), file.path(OWN, "fit_objects.rds"))
  wj(list(issue = 559L, note = "frozen on fit seasons before the holdout was loaded; full precision",
          generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
          k = K_all, coefficients = frozen_coef), FROZEN_JSON, digits = NA)
  out <- list(issue = 559L, phase = "fit", skill = "stat-study v1.2", seed = SEED,
              generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), label = "backtest; nothing here is a ledger forecast",
              settings = list(fit_seasons = FIT, n_boot = N_BOOT, models = MODELS, references = REFS,
                              early_games = EARLY_GAMES, garbage_rule = GARBAGE_MAIN),
              audit = list(data_checks = la$counts, winners_vs_box_cache = winner_check(g),
                           team_games_vs_fourth_quarter_study = q4chk,
                           largest_season_mean_rating_after_10_games = as.list(league_mean),
                           look_ahead_slow_recompute = la1, look_ahead_scramble = la2),
              results = list(games = nrow(g), reliability_curves = do.call(rbind, curves),
                             k = data.frame(candidate = names(BASES), k = unlist(K_all), k_lo = sapply(k_ci, `[`, 1),
                                            k_hi = sapply(k_ci, `[`, 2), k_fold_min = sapply(K_fold, min), k_fold_max = sapply(K_fold, max)),
                             frozen_coefficients = frozen_coef, fold_coefficients = do.call(rbind, fold_coef),
                             scores = loso$scores, paired_differences = loso$diffs, too_few = loso$too_few,
                             brier_by_season = per_season, calibration_fifths = cal),
              runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(out, FIT_JSON)
  message("fit results written")
  quit(status = 0)
}

# ---- Holdout phase -------------------------------------------------------------------------
if (PHASE == "holdout") {
  if (!file.exists(FROZEN_JSON) || !file.exists(FIT_JSON)) stop("fit results or frozen model missing")
  # Q13_DRY=1 rehearses this phase on two FIT seasons and writes under cache/q13/dry only,
  # so a coding error is found without loading or scoring the holdout.
  if (Sys.getenv("Q13_DRY", "") == "1") {
    HOLDOUT <- c(2023L, 2024L)
    OUT <- file.path(OWN, "dry"); dir.create(OUT, showWarnings = FALSE)
    HOLD_JSON <- file.path(OUT, "dry_holdout.json")
    if (file.exists(HOLD_JSON)) file.remove(HOLD_JSON)
    message("DRY RUN on fit seasons 2022-23 and 2023-24; not the holdout")
  }
  if (file.exists(HOLD_JSON)) stop("holdout already scored; it is scored once. Remove nothing; report instead.")
  FZ <- fromJSON(FROZEN_JSON, simplifyVector = TRUE)
  FITRES <- fromJSON(FIT_JSON, simplifyVector = TRUE)
  K <- FZ$k; CO <- FZ$coefficients
  # home win shares of the seasons before 2025-26 and 2026-27: known before those seasons began
  prev_late <- lapply(c(2026L, 2027L), prev_home_rate)
  for (p in prev_late) PREV[[as.character(p$season)]] <- p$rate
  probs <- function(g) {
    D <- diffs_for(g, K)
    P <- sapply(MODELS, function(m) qf_predict(c(intercept = CO$intercept[CO$model == m], slope = CO$slope[CO$model == m]), D[[m]]))
    cbind(coin_flip = 0.5, home_record = home_record_baseline(g, PREV), P)
  }
  la <- load_all(HOLDOUT)
  g <- game_table(la$tg)
  P <- probs(g)
  pooled <- score_sets(g, P, "holdout_")
  per <- lapply(HOLDOUT, function(s) { i <- g$season == s; score_sets(g[i, ], P[i, , drop = FALSE], sprintf("holdout_%d_", s)) })
  cal <- do.call(rbind, lapply(setdiff(colnames(P), "coin_flip"), function(m) {
    i <- g$season_type == 2L; cbind(model = m, qf_fifths(P[i, m], g$home_win[i])) }))
  # verdicts: regular season, Brier, against the home-record baseline and against candidate a
  cand <- setdiff(MODELS, c(names(SENS), "b_leak"))
  vd <- do.call(rbind, lapply(c("home_record", "a"), function(r) do.call(rbind, lapply(setdiff(cand, r), function(m) {
    h <- pooled$diffs[pooled$diffs$set == "holdout_regular_all" & pooled$diffs$model == m & pooled$diffs$against == r, ]
    f <- FITRES$results$paired_differences
    f <- f[f$set == "fit_loso_regular_all" & f$model == m & f$against == r, ]
    vh <- verdict3(h$brier_diff_lo, h$brier_diff_hi); vf <- verdict3(f$brier_diff_lo, f$brier_diff_hi)
    data.frame(candidate = m, against = r,
               holdout_games = h$games, holdout_brier_diff = h$brier_diff, holdout_lo = h$brier_diff_lo, holdout_hi = h$brier_diff_hi,
               holdout_verdict = vh,
               fit_games = f$games, fit_brier_diff = f$brier_diff, fit_lo = f$brier_diff_lo, fit_hi = f$brier_diff_hi, fit_verdict = vf,
               verdict = if (vh == vf) vh else "no different (checks disagree)", stringsAsFactors = FALSE)
  }))))
  gout <- cbind(g[, c("season", "game_id", "game_date", "season_type", "home", "away", "home_points", "away_points",
                      "home_win", "n_home", "n_away")], round(P[, c("home_record", cand)], 5))
  write.csv(gout, file.path(OUT, "q13_forecast_holdout_games.csv"), row.names = FALSE)
  # 2026-27: shown, never fitted. The ledger's genuine production forecasts beside it.
  lc <- load_all(CURRENT)
  gc <- game_table(lc$tg)
  Pc <- probs(gc)
  cur <- score_sets(gc, Pc, "in_progress_2026_27_")
  led <- fromJSON(LEDGER_PATH, simplifyVector = TRUE)
  lr <- led$rows
  lr <- lr[lr$kind == "genuine" & !is.na(lr$home_won), ]
  m <- match(as.character(lr$game_id), gc$game_id)
  ok <- !is.na(m)
  Pl <- cbind(production = lr$home_win_probability[ok], ledger_home_record = lr$baseline_home_record[ok], Pc[m[ok], , drop = FALSE])
  prod <- if (sum(ok) >= 30) score_block(Pl, gc$home_win[m[ok]], "in_progress_2026_27_ledger_genuine_games",
                                         refs = c("production", "home_record")) else NULL
  ledger <- list(file = LEDGER_PATH, md5 = unname(tools::md5sum(LEDGER_PATH)), generated_at = led$generated_at,
                 genuine_final_rows = nrow(lr), matched_to_play_by_play = sum(ok),
                 unmatched_game_ids = paste(lr$game_id[!ok], collapse = "; "),
                 results_agree = sum((lr$home_won[ok]) == (gc$home_win[m[ok]] == 1)),
                 scores = prod$scores, paired_differences = prod$diffs)
  write.csv(cbind(gc[, c("season", "game_id", "game_date", "season_type", "home", "away", "home_points", "away_points",
                         "home_win", "n_home", "n_away")], round(Pc[, c("home_record", cand)], 5),
                  production_ledger = lr$home_win_probability[match(gc$game_id, as.character(lr$game_id))]),
            file.path(OUT, "q13_forecast_2026_27_in_progress_games.csv"), row.names = FALSE)
  # a Q13_DRY rehearsal keeps its object in its own folder, never over the real one
  saveRDS(list(g = g, P = P, gc = gc, Pc = Pc),
          file.path(if (Sys.getenv("Q13_DRY", "") == "1") OUT else OWN, "holdout_objects.rds"))
  out <- list(issue = 559L, phase = "holdout", skill = "stat-study v1.2", seed = SEED,
              generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), label = "backtest; nothing here is a ledger forecast",
              settings = list(holdout = HOLDOUT, n_boot = N_BOOT, frozen_model = FROZEN_JSON, frozen_generated_at = FZ$generated_at,
                              previous_season_home_win_share = do.call(rbind, lapply(prev_late, as.data.frame))),
              audit = list(data_checks = c(la$counts, lc$counts), winners_vs_box_cache = winner_check(rbind(g, gc))),
              pooled = list(scores = pooled$scores, paired_differences = pooled$diffs, too_few = pooled$too_few),
              per_season = lapply(per, function(p) list(scores = p$scores, paired_differences = p$diffs, too_few = p$too_few)),
              calibration_fifths = cal, verdicts = vd,
              in_progress = list(season = CURRENT, through = format(max(gc$game_date)), games = nrow(gc), note = "shown only; never fitted",
                                 scores = cur$scores, paired_differences = cur$diffs, too_few = cur$too_few, ledger = ledger),
              runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(out, HOLD_JSON)
  message("holdout scored once")
}
