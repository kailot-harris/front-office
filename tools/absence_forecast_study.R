# ==============================================================================
# tools/absence_forecast_study.R - how wrong is a results-based team rating when
# key players are missing, and does knowing who is out improve the forecast?
# (NBA_analytics#569; skill stat-study v1.2)
#
# Research only, and a BACKTEST throughout: nothing here is a ledger forecast,
# nothing feeds the pipeline or the site. Reads play-by-play read-only; writes
# only cache/absence/ (gitignored) and docs/research/absence_forecast_*.
#
# Reference forecast: the shrunk full-game rating `a_shrunk` of NBA_analytics#559
# (R/q13_forecast.R, unchanged), rebuilt here and checked equal to #559's saved
# forecasts.
#
# Phases (ABS_PHASE):
#   rules    fit seasons and 2026-27 absences only: data checks, absence counts,
#            the hand-check lists. Scores no forecast.
#   fit      fit seasons: leave-one-season-out scores, look-ahead tests, frozen
#            coefficients (docs/research/absence_forecast_frozen.json).
#   holdout  needs the frozen file. Scores 2024-25 and 2025-26 once; shows 2026-27
#            (never fitted) and the production comparison. Refuses to run twice.
#
# Seed 569 (issue number).
# Usage: ABS_PHASE=rules|fit|holdout Rscript tools/absence_forecast_study.R
#   ABS_N_BOOT        bootstrap resamples (default 2000; smaller for a smoke run)
#   ABS_PBP_DIR       pbp_<season>.rds of the #556 download (default ../fourth-quarter-556/cache/q4, read-only)
#   ABS_SHARED_CACHE  project cache for 2025-26, 2026-27 and player box scores (default ../../cache)
#   ABS_Q13_DIR       the #559 worktree, for its saved forecasts (default ../q13-forecast-559)
#   ABS_LEDGER        forecast ledger (default ../../web/public/data/forecast_ledger.json)
#   ABS_INJURY        injury history (default data/history/injury_history.csv)
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R")
source("R/live_possession.R")
source("R/fourth_quarter.R")
source("R/q13_forecast.R")
source("R/absence_forecast.R")

PHASE <- Sys.getenv("ABS_PHASE", "")
if (!PHASE %in% c("rules", "fit", "holdout")) stop("Set ABS_PHASE to rules, fit or holdout")
SEED <- 569L
N_BOOT <- as.integer(Sys.getenv("ABS_N_BOOT", "2000"))
PBP_DIR <- Sys.getenv("ABS_PBP_DIR", file.path("..", "fourth-quarter-556", "cache", "q4"))
SHARED <- Sys.getenv("ABS_SHARED_CACHE", file.path("..", "..", "cache"))
Q13_DIR <- Sys.getenv("ABS_Q13_DIR", file.path("..", "q13-forecast-559"))
LEDGER_PATH <- Sys.getenv("ABS_LEDGER", file.path("..", "..", "web", "public", "data", "forecast_ledger.json"))
INJ_PATH <- Sys.getenv("ABS_INJURY", file.path("data", "history", "injury_history.csv"))
OWN <- file.path("cache", "absence")
OUT <- file.path("docs", "research")
RULES_JSON <- file.path(OUT, "absence_forecast_rules.json")
FIT_JSON <- file.path(OUT, "absence_forecast_study_results.json")
FROZEN_JSON <- file.path(OUT, "absence_forecast_frozen.json")
HOLD_JSON <- file.path(OUT, "absence_forecast_holdout_results.json")
dir.create(OWN, recursive = TRUE, showWarnings = FALSE)
t_start <- Sys.time()

Q4_RULES <- fromJSON(file.path(OUT, "fourth_quarter_rules.json"), simplifyVector = TRUE)
FIT <- as.integer(Q4_RULES$seasons$usable_fit)      # the 13 fit seasons of #556 and #559
HOLDOUT <- c(2025L, 2026L)
CURRENT <- 2027L

# ---- Rules fixed before any forecast is scored ---------------------------------------
GARBAGE_MAIN <- QF_GARBAGE_RULE   # the #556 rule, named in R/q13_forecast.R (#560)
REG_MIN <- 0.05        # a regular: at least 5% of the team's player-minutes so far (about 12 minutes a game)
MIN_PRIOR <- 3L        # the team has played at least 3 earlier games that season
S0 <- 30000            # value shrinkage: 500 minutes of zero on-floor plus-minus added
GRID_MAX <- 41L; MIN_UNITS <- 30L   # #559's reliability curve, for k
LARGE <- 0.10          # production comparison: |missing-share difference| >= 0.10 is "large"
MIN_SET <- 30L         # fewer games than this: "too few to judge"
MODELS <- c(ref = "a_shrunk (#559 reference)", miss = "a_shrunk + missing-share difference",
            value = "a_shrunk + missing-share difference + value-weighted difference")
HAND_N <- 30L

wj <- function(x, path, digits = 4) write(toJSON(x, auto_unbox = TRUE, digits = digits, na = "null", pretty = TRUE), path)

# ---- Loading --------------------------------------------------------------------------
pbp_path <- function(s) if (s %in% c(2026L, 2027L)) file.path(SHARED, sprintf("nba_pbp_%d.rds", s)) else
  file.path(PBP_DIR, sprintf("pbp_%d.rds", s))

# team-games (#559's qf_team_games) and player-games for one season, cached.
# 2026-27 is cached once at its first build (the file grows daily); its md5 and
# last date are recorded so every phase uses the same games.
get_season <- function(s) {
  f <- file.path(OWN, sprintf("season_%d.rds", s))
  if (file.exists(f)) return(readRDS(f))
  p <- pbp_path(s)
  if (!file.exists(p)) stop("missing play-by-play file ", p, "; this script does not download")
  md5 <- unname(tools::md5sum(p))
  d <- readRDS(p)
  t0 <- Sys.time()
  q <- qf_team_games(d, GARBAGE_MAIN, tag = sprintf("ABS %d", s))
  q$tg$season <- s
  keep <- unique(q$tg$game_id)
  a <- ab_player_games(d, keep_games = keep, tag = sprintf("ABS %d", s))
  rm(d); gc(verbose = FALSE)
  a$pg$season <- s
  # the player rows must name the same team codes as the team-game table
  bad_team <- !paste(a$pg$game_id, a$pg$team) %in% paste(q$tg$game_id, q$tg$team)
  out <- list(season = s, source = p, md5 = md5, tg = q$tg, pg = a$pg[!bad_team, ], periods = a$periods,
              counts = c(q$counts, a$counts, list(player_rows_team_not_in_games = sum(bad_team),
                                                  last_date = format(max(q$tg$game_date)),
                                                  secs = as.numeric(difftime(Sys.time(), t0, units = "secs")))))
  saveRDS(out, f)
  message(sprintf("%d: %d team-games, %d player-games (%.0fs)", s, nrow(q$tg), nrow(a$pg), out$counts$secs))
  out
}

# absences for a set of seasons; `leak` = the leaking control
absences <- function(S, leak = FALSE) {
  pg <- do.call(rbind, lapply(S, `[[`, "pg"))
  tgm <- do.call(rbind, lapply(S, function(x) x$tg[, c("season", "game_id", "game_date", "team")]))
  ab_absence(pg, tgm, REG_MIN, MIN_PRIOR, S0, leak = leak)
}

# #559's walk-forward rating `a` and the game table
add_a <- function(tg) {
  tg$pf <- tg$off_pts_q13 + tg$off_pts_q4_all; tg$nf <- tg$off_poss_q13 + tg$off_poss_q4_all
  tg$pa <- tg$def_pts_q13 + tg$def_pts_q4_all; tg$na <- tg$def_poss_q13 + tg$def_poss_q4_all
  P <- qf_prior_sums(paste(tg$season, tg$team), tg$game_date, tg[, c("pf", "nf", "pa", "na")])
  tg$r_a <- qf_rating(P[, 1], P[, 2], P[, 3], P[, 4], empty = 0)
  tg$n_prior <- P[, "n_prior"]
  tg
}
game_table <- function(tg, ab) {
  key <- paste(ab$game_id, ab$team)
  tg <- cbind(tg, ab[match(paste(tg$game_id, tg$team), key), c("miss_share", "miss_value", "absent_regulars", "left_roster", "early")])
  if (anyNA(tg$miss_share)) stop("a team-game without an absence row")
  h <- tg[tg$home, ]; a <- tg[!tg$home, ]
  a <- a[match(h$game_id, a$game_id), ]
  if (anyNA(a$game_id)) stop("a game without an away row")
  if (any(h$final_for == h$final_against)) stop("tied final score")
  g <- data.frame(season = h$season, game_id = h$game_id, game_date = h$game_date, season_type = h$season_type,
                  home = h$team, away = a$team, home_points = h$final_for, away_points = a$final_for,
                  home_win = as.numeric(h$final_for > h$final_against), n_home = h$n_prior, n_away = a$n_prior,
                  rh_a = h$r_a, ra_a = a$r_a,
                  miss_home = h$miss_share, miss_away = a$miss_share, value_home = h$miss_value, value_away = a$miss_value,
                  absent_home = h$absent_regulars, absent_away = a$absent_regulars, stringsAsFactors = FALSE)
  g$miss_diff <- g$miss_away - g$miss_home         # positive: the away side is missing more
  g$value_diff <- g$value_away - g$value_home
  g$week <- ab_week_block(g$game_date)
  g[order(g$season, g$game_date, g$game_id), ]
}
design <- function(g, k, model) {
  D <- qf_rel(g$n_home, k) * g$rh_a - qf_rel(g$n_away, k) * g$ra_a
  switch(model, ref = cbind(1, D), miss = cbind(1, D, g$miss_diff), value = cbind(1, D, g$miss_diff, g$value_diff))
}
fit_glm <- function(X, y) {
  f <- suppressWarnings(glm.fit(X, y, family = binomial()))
  if (!f$converged) stop("logistic fit did not converge")
  as.numeric(f$coefficients)
}
k_curve <- function(tg, seasons) {
  reg <- tg[tg$season_type == 2L & tg$season %in% seasons, ]
  M <- qf_half_matrices(paste(reg$season, reg$team), as.numeric(reg$game_date), reg$pf, reg$nf, reg$pa, reg$na, GRID_MAX)
  M
}

# ---- Scoring ---------------------------------------------------------------------------
# P: games x models. Scores, game-bootstrap and week-block intervals, paired
# differences against each reference (negative = the model scored better).
score_block <- function(P, g, label, refs = c("ref", "miss")) {
  y <- g$home_win
  if (length(y) < MIN_SET) return(list(scores = data.frame(set = label, games = length(y), note = "too few to judge"), diffs = NULL))
  B <- sapply(colnames(P), function(m) qf_brier(P[, m], y))
  L <- sapply(colnames(P), function(m) qf_logloss(P[, m], y))
  k <- ncol(P); iB <- 1:k; iL <- k + 1:k
  set.seed(SEED); bg <- ab_cluster_boot(cbind(B, L), g$game_id, N_BOOT)
  set.seed(SEED); bw <- ab_cluster_boot(cbind(B, L), g$week, N_BOOT)
  ci <- function(M) t(apply(M, 2, qf_q95))
  tab <- data.frame(set = label, model = colnames(P), games = length(y), weeks = length(unique(g$week)), home_wins = sum(y),
                    brier = colMeans(B), brier_lo_week = ci(bw[, iB])[, 1], brier_hi_week = ci(bw[, iB])[, 2],
                    logloss = colMeans(L), logloss_lo_week = ci(bw[, iL])[, 1], logloss_hi_week = ci(bw[, iL])[, 2],
                    accuracy = colMeans(sapply(colnames(P), function(m) qf_accuracy(P[, m], y))),
                    row.names = NULL, stringsAsFactors = FALSE)
  refs <- intersect(refs, colnames(P))
  diffs <- do.call(rbind, lapply(refs, function(r) {
    j <- match(r, colnames(P))
    dg <- bg[, iB] - bg[, iB[j]]; dw <- bw[, iB] - bw[, iB[j]]; dlw <- bw[, iL] - bw[, iL[j]]
    data.frame(set = label, model = colnames(P), against = r, games = length(y),
               brier_diff = colMeans(B) - mean(B[, j]),
               lo_game = ci(dg)[, 1], hi_game = ci(dg)[, 2], lo_week = ci(dw)[, 1], hi_week = ci(dw)[, 2],
               logloss_diff = colMeans(L) - mean(L[, j]), logloss_lo_week = ci(dlw)[, 1], logloss_hi_week = ci(dlw)[, 2],
               row.names = NULL, stringsAsFactors = FALSE)[colnames(P) != r, ]
  }))
  list(scores = tab, diffs = diffs)
}
verdict3 <- function(lo, hi) ifelse(is.na(lo) | is.na(hi), "too few to judge",
                                    ifelse(hi < 0, "better", ifelse(lo > 0, "worse", "no different")))
SETS <- function(g) list(regular_all = g$season_type == 2L, postseason = g$season_type == 3L,
                         regular_large_absence_gap = g$season_type == 2L & abs(g$miss_diff) >= LARGE)

score_sets <- function(g, P, prefix) {
  ss <- SETS(g)
  res <- lapply(names(ss), function(nm) score_block(P[ss[[nm]], , drop = FALSE], g[ss[[nm]], ], paste0(prefix, nm)))
  list(scores = do.call(rbind, lapply(res, function(r) if ("model" %in% names(r$scores)) r$scores)),
       diffs = do.call(rbind, lapply(res, `[[`, "diffs")),
       too_few = do.call(rbind, lapply(res, function(r) if (!"model" %in% names(r$scores)) r$scores)))
}

# error of a forecast (actual minus expected, home side) by bin of the missing-share
# difference, with game-bootstrap and week-block intervals
by_bin <- function(g, p, label, groups = NULL) {
  grp <- if (is.null(groups)) ab_bin(g$miss_diff) else groups
  e <- g$home_win - p
  set.seed(SEED)
  do.call(rbind, lapply(levels(grp), function(b) {
    i <- which(grp == b)
    if (!length(i)) return(data.frame(set = label, group = b, games = 0))
    mg <- if (length(i) >= MIN_SET) qf_q95(ab_cluster_boot(cbind(e[i]), g$game_id[i], N_BOOT)[, 1]) else c(NA, NA)
    mw <- if (length(i) >= MIN_SET) qf_q95(ab_cluster_boot(cbind(e[i]), g$week[i], N_BOOT)[, 1]) else c(NA, NA)
    data.frame(set = label, group = b, games = length(i), weeks = length(unique(g$week[i])),
               mean_miss_diff = mean(g$miss_diff[i]), home_wins = sum(g$home_win[i]), mean_forecast = mean(p[i]),
               home_win_share = mean(g$home_win[i]), error = mean(e[i]), lo_game = mg[1], hi_game = mg[2],
               lo_week = mw[1], hi_week = mw[2], note = if (length(i) < MIN_SET) "too few to judge" else "",
               stringsAsFactors = FALSE)
  }))
}
fifths_of <- function(x) factor(ceiling(5 * rank(x, ties.method = "first") / length(x)), levels = 1:5,
                                labels = paste("fifth", 1:5))

# absence description: how often, how much
describe_absence <- function(g, label) {
  r <- g$season_type == 2L
  side <- c(g$miss_home[r], g$miss_away[r])
  list(set = label, regular_games = sum(r), team_games = length(side),
       team_games_with_an_absent_regular = sum(side > 0), share_with_absent = mean(side > 0),
       missing_share_quartiles_when_any = if (any(side > 0)) as.list(quantile(side[side > 0], c(.25, .5, .75))) else NULL,
       missing_share_max = max(side),
       games_large_gap = sum(abs(g$miss_diff[r]) >= LARGE),
       absent_regulars_per_team_game = mean(c(g$absent_home[r], g$absent_away[r])))
}

# ---- Rules phase -------------------------------------------------------------------------
if (PHASE == "rules") {
  S <- lapply(c(FIT, CURRENT), get_season)
  names(S) <- c(FIT, CURRENT)
  starters <- do.call(rbind, lapply(S, function(x) {
    p <- x$periods
    data.frame(season = x$season, team_periods = nrow(p), exactly_5 = sum(p$on_at_start == 5),
               fewer = sum(p$on_at_start < 5), more = sum(p$on_at_start > 5))
  }))
  # automated check: play-by-play minutes and appearances against the player box score
  box <- readRDS(file.path(SHARED, "player_box_scores_cache.rds"))
  box_check <- function(x, box) {
    b <- box[as.integer(box$season) == x$season, ]
    if (!nrow(b)) return(NULL)
    b$game_id <- as.character(b$game_id); b$player <- as.character(b$athlete_id)
    b$min <- suppressWarnings(as.numeric(b$minutes)); b$min[is.na(b$min)] <- 0
    b <- b[b$game_id %in% x$pg$game_id, ]
    m <- match(paste(b$game_id, b$player), paste(x$pg$game_id, x$pg$player))
    played <- b$min > 0
    pm <- x$pg$secs[m] / 60
    list(season = x$season, box_rows = nrow(b), box_played = sum(played),
         played_and_appeared = sum(played & !is.na(m)), played_not_appeared = sum(played & is.na(m)),
         not_played_but_appeared = sum(!played & !is.na(m)),
         minutes_correlation = cor(b$min[played & !is.na(m)], pm[played & !is.na(m)]),
         minutes_within_1 = mean(abs(b$min[played & !is.na(m)] - pm[played & !is.na(m)]) <= 1),
         minutes_within_3 = mean(abs(b$min[played & !is.na(m)] - pm[played & !is.na(m)]) <= 3),
         median_abs_minutes_diff = median(abs(b$min[played & !is.na(m)] - pm[played & !is.na(m)])))
  }
  bc <- Filter(Negate(is.null), lapply(S, box_check, box = box))
  ab_fit <- absences(S[as.character(FIT)])
  ab_cur <- absences(S[as.character(CURRENT)])
  desc <- lapply(c(FIT, CURRENT), function(s) {
    x <- S[[as.character(s)]]; ab <- if (s == CURRENT) ab_cur else ab_fit
    g <- game_table(add_a(x$tg), ab$tg[ab$tg$season == s, ])
    describe_absence(g, as.character(s))
  })
  # hand-check lists: seeded 30 regular-season games from 2023-24 (fit) and 30 from 2026-27
  set.seed(SEED)
  hand <- do.call(rbind, lapply(list(c(2024L), c(CURRENT)), function(ss) {
    ab <- if (ss == CURRENT) ab_cur else ab_fit
    x <- S[[as.character(ss)]]
    ids <- unique(x$tg$game_id[x$tg$season_type == 2L])
    pick <- sample(ids, HAND_N)
    bx <- if (ss == CURRENT) readRDS(file.path(SHARED, "nba_player_box_2027.rds")) else box[as.integer(box$season) == ss, ]
    bx$game_id <- as.character(bx$game_id); bx$player <- as.character(bx$athlete_id)
    do.call(rbind, lapply(pick, function(gid) {
      teams <- x$tg[x$tg$game_id == gid, "team"]
      do.call(rbind, lapply(teams, function(tm) {
        a <- ab$absent[ab$absent$game_id == gid & ab$absent$team == tm, ]
        row <- ab$tg[ab$tg$game_id == gid & ab$tg$team == tm, ]
        b <- bx[bx$game_id == gid, ]
        nm <- function(p) { z <- unique(c(b$athlete_display_name[b$player == p], box$athlete_display_name[as.character(box$athlete_id) == p])); if (length(z)) z[1] else "(not in box)" }
        data.frame(season = ss, game_id = gid, game_date = format(row$game_date), team = tm, early = row$early,
                   regulars = row$regulars, absent_regulars = row$absent_regulars, miss_share = round(row$miss_share, 3),
                   absent = if (nrow(a)) paste(sprintf("%s [%s] w=%.3f box:%s", vapply(a$player, nm, ""), a$player, a$weight,
                     vapply(a$player, function(p) { z <- b[b$player == p, ]; if (!nrow(z)) "no row" else
                       sprintf("min=%s dnp=%s reason=%s", z$minutes[1], z$did_not_play[1], z$reason[1]) }, "")), collapse = " | ") else "",
                   stringsAsFactors = FALSE)
      }))
    }))
  }))
  write.csv(hand, file.path(OUT, "absence_forecast_handcheck_list.csv"), row.names = FALSE)
  # injury history: what it covers
  inj <- read.csv(INJ_PATH, stringsAsFactors = FALSE)
  rules <- list(issue = 569L, phase = "rules", skill = "stat-study v1.2", seed = SEED,
                generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
                seasons = list(fit = FIT, holdout = HOLDOUT, in_progress = CURRENT),
                settings = list(reg_min = REG_MIN, min_prior = MIN_PRIOR, value_shrink_secs = S0, large_gap = LARGE,
                                bins = AB_BREAKS, min_set = MIN_SET, n_boot = 2000L, models = as.list(MODELS),
                                verdict_interval = "week block", hand_n = HAND_N),
                sources = lapply(S, function(x) list(season = x$season, file = x$source, md5 = x$md5, last_date = x$counts$last_date)),
                data_checks = lapply(S, `[[`, "counts"),
                period_start_lineups = starters,
                minutes_vs_player_box = bc,
                absence_description = desc,
                injury_history = list(file = INJ_PATH, rows = nrow(inj), report_dates = sort(unique(inj$report_date)),
                                      statuses = as.list(table(inj$status)), saved_at_range = range(inj$saved_at)),
                runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(rules, RULES_JSON)
  message("rules written")
  quit(status = 0)
}

if (!file.exists(RULES_JSON)) stop("rules file missing; run ABS_PHASE=rules first and commit it")

# ---- Fit phase ----------------------------------------------------------------------------
if (PHASE == "fit") {
  S <- lapply(FIT, get_season); names(S) <- FIT
  tg <- add_a(do.call(rbind, lapply(S, `[[`, "tg")))
  ab <- absences(S); abl <- absences(S, leak = TRUE)
  g <- game_table(tg, ab$tg)
  gl <- game_table(tg, abl$tg); gl <- gl[match(g$game_id, gl$game_id), ]
  M <- k_curve(tg, FIT)
  us <- as.integer(sub(" .*", "", rownames(M$A)))
  cv <- qf_curve(M, NULL, MIN_UNITS); K_all <- qf_fit_k(cv$n, cv$r)
  K_fold <- sapply(FIT, function(s) { c2 <- qf_curve(M, us != s, MIN_UNITS); qf_fit_k(c2$n, c2$r) })
  P <- matrix(NA_real_, nrow(g), 4, dimnames = list(NULL, c(names(MODELS), "miss_leak")))
  fold_coef <- list()
  for (fi in seq_along(FIT)) {
    s <- FIT[fi]
    train <- g$season != s & g$season_type == 2L; test <- g$season == s
    for (m in names(MODELS)) {
      X <- design(g, K_fold[fi], m); co <- fit_glm(X[train, , drop = FALSE], g$home_win[train])
      P[test, m] <- plogis(X[test, , drop = FALSE] %*% co)
      fold_coef[[length(fold_coef) + 1]] <- data.frame(left_out = s, model = m, term = colnames(X) %||% seq_along(co), coef = co)
    }
    X <- design(gl, K_fold[fi], "miss"); co <- fit_glm(X[train, , drop = FALSE], gl$home_win[train])
    P[test, "miss_leak"] <- plogis(X[test, , drop = FALSE] %*% co)
  }
  if (anyNA(P)) stop("a fit-season game has no forecast")
  # check: the reference equals #559's saved leave-one-season-out a_shrunk
  q13 <- readRDS(file.path(Q13_DIR, "cache", "q13", "fit_objects.rds"))
  mq <- match(g$game_id, q13$g$game_id)
  ref_check <- list(games = nrow(g), matched = sum(!is.na(mq)),
                    max_abs_diff = max(abs(P[, "ref"] - q13$P[mq, "a_shrunk"]), na.rm = TRUE),
                    k_all = K_all, k_all_559 = fromJSON(file.path(Q13_DIR, OUT, "q13_forecast_frozen.json"))$k$a)
  loso <- score_sets(g, P, "fit_loso_")
  reg <- g$season_type == 2L
  bins <- rbind(by_bin(g[reg, ], P[reg, "ref"], "fit_loso_ref"), by_bin(g[reg, ], P[reg, "miss"], "fit_loso_miss"),
                by_bin(g[reg, ], P[reg, "value"], "fit_loso_value"))
  fif <- fifths_of(g$miss_diff[reg])
  cal5 <- rbind(by_bin(g[reg, ], P[reg, "ref"], "fit_loso_ref_fifths", fif), by_bin(g[reg, ], P[reg, "miss"], "fit_loso_miss_fifths", fif))
  cal5$fifth_range <- rep(tapply(g$miss_diff[reg], fif, function(x) sprintf("%.3f to %.3f", min(x), max(x))), 2)
  calp <- do.call(rbind, lapply(names(MODELS), function(m) cbind(model = m, qf_fifths(P[reg, m], g$home_win[reg]))))
  # frozen coefficients: all fit seasons
  frozen <- lapply(names(MODELS), function(m) { X <- design(g, K_all, m); fit_glm(X[reg, , drop = FALSE], g$home_win[reg]) })
  names(frozen) <- names(MODELS)
  # look-ahead test 1: slow recompute of 300 seeded team-games' missing shares
  set.seed(SEED)
  pg <- do.call(rbind, lapply(S, `[[`, "pg"))
  samp <- sample(which(!ab$tg$early), 300)
  slow <- sapply(samp, function(i) {
    r <- ab$tg[i, ]
    e <- pg[pg$season == r$season & pg$team == r$team & pg$game_date < r$game_date, ]
    w <- tapply(e$secs, e$player, sum) / sum(e$secs)
    here <- pg$player[pg$game_id == r$game_id & pg$team == r$team]
    cand <- names(w)[w >= REG_MIN & !names(w) %in% here]
    keep <- vapply(cand, function(p) { z <- pg[pg$season == r$season & pg$player == p & pg$game_date < r$game_date, ]
      z$team[which.max(z$game_date)] == r$team }, TRUE)
    sum(w[cand[keep]])
  })
  la1 <- list(team_games_checked = length(samp), max_abs_difference = max(abs(slow - ab$tg$miss_share[samp])))
  # look-ahead test 2: scramble player rows on or after each season's median date
  pg2 <- pg
  cut <- tapply(as.numeric(pg$game_date), pg$season, median)
  late <- as.numeric(pg2$game_date) >= cut[as.character(pg2$season)]
  set.seed(SEED)
  pg2$secs[late] <- pg2$secs[late] * runif(sum(late), 0.2, 3) + 1; pg2$pm[late] <- pg2$pm[late] + rnorm(sum(late), 0, 10)
  S2 <- lapply(S, function(x) { x$pg <- pg2[pg2$season == x$season, ]; x })
  ab2 <- absences(S2)
  m2 <- match(paste(ab$tg$game_id, ab$tg$team), paste(ab2$tg$game_id, ab2$tg$team))
  before <- as.numeric(ab$tg$game_date) < cut[as.character(ab$tg$season)]
  same <- abs(ab$tg$miss_share - ab2$tg$miss_share[m2]) < 1e-12 & abs(ab$tg$miss_value - ab2$tg$miss_value[m2]) < 1e-9
  la2 <- list(cut = "each season's median date; seconds and plus-minus on or after it replaced by random values",
              team_games_before_cut = sum(before), unchanged_before_cut = sum(same & before),
              team_games_after_cut_changed = sum(!same & !before), team_games_after_cut = sum(!before))
  saveRDS(list(g = g, P = P), file.path(OWN, "fit_objects.rds"))
  wj(list(issue = 569L, note = "frozen on fit seasons before the holdout was loaded; full precision",
          generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), k = K_all,
          coefficients = lapply(frozen, as.list)), FROZEN_JSON, digits = NA)
  out <- list(issue = 569L, phase = "fit", skill = "stat-study v1.2", seed = SEED,
              generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), label = "backtest; nothing here is a ledger forecast",
              settings = list(fit_seasons = FIT, n_boot = N_BOOT, models = as.list(MODELS)),
              audit = list(reference_vs_559 = ref_check, look_ahead_slow_recompute = la1, look_ahead_scramble = la2,
                           k_fold = setNames(as.list(K_fold), FIT)),
              results = list(games = nrow(g), absence = describe_absence(g, "fit"),
                             scores = loso$scores, paired_differences = loso$diffs, too_few = loso$too_few,
                             error_by_gap = bins, calibration_by_gap_fifth = cal5, calibration_by_forecast_fifth = calp,
                             fold_coefficients = do.call(rbind, fold_coef), frozen = lapply(frozen, as.list)),
              runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(out, FIT_JSON)
  message("fit results written")
  quit(status = 0)
}

# ---- Holdout phase -------------------------------------------------------------------------
if (PHASE == "holdout") {
  if (!file.exists(FROZEN_JSON) || !file.exists(FIT_JSON)) stop("fit results or frozen model missing")
  if (file.exists(HOLD_JSON)) stop("holdout already scored; it is scored once. Remove nothing; report instead.")
  if (!file.exists(LEDGER_PATH)) stop("forecast ledger not found: ", LEDGER_PATH)
  FZ <- fromJSON(FROZEN_JSON, simplifyVector = TRUE)
  FITRES <- fromJSON(FIT_JSON, simplifyVector = TRUE)
  probs <- function(g) sapply(names(MODELS), function(m) as.vector(plogis(design(g, FZ$k, m) %*% unlist(FZ$coefficients[[m]]))))
  S <- lapply(HOLDOUT, get_season); names(S) <- HOLDOUT
  g <- game_table(add_a(do.call(rbind, lapply(S, `[[`, "tg"))), absences(S)$tg)
  P <- probs(g)
  # reference equals #559's saved holdout a_shrunk
  q13 <- readRDS(file.path(Q13_DIR, "cache", "q13", "holdout_objects.rds"))
  mq <- match(g$game_id, q13$g$game_id)
  ref_check <- list(games = nrow(g), matched = sum(!is.na(mq)), max_abs_diff = max(abs(P[, "ref"] - q13$P[mq, "a_shrunk"]), na.rm = TRUE))
  pooled <- score_sets(g, P, "holdout_")
  per <- lapply(HOLDOUT, function(s) { i <- g$season == s; score_sets(g[i, ], P[i, , drop = FALSE], sprintf("holdout_%d_", s)) })
  reg <- g$season_type == 2L
  bins <- rbind(by_bin(g[reg, ], P[reg, "ref"], "holdout_ref"), by_bin(g[reg, ], P[reg, "miss"], "holdout_miss"),
                by_bin(g[reg, ], P[reg, "value"], "holdout_value"))
  fif <- fifths_of(g$miss_diff[reg])
  cal5 <- rbind(by_bin(g[reg, ], P[reg, "ref"], "holdout_ref_fifths", fif), by_bin(g[reg, ], P[reg, "miss"], "holdout_miss_fifths", fif))
  cal5$fifth_range <- rep(tapply(g$miss_diff[reg], fif, function(x) sprintf("%.3f to %.3f", min(x), max(x))), 2)
  # verdicts: regular season Brier, week-block interval; holdout and leave-one-season-out must agree
  vd <- do.call(rbind, lapply(list(c("miss", "ref"), c("value", "ref"), c("value", "miss")), function(mr) {
    h <- pooled$diffs[pooled$diffs$set == "holdout_regular_all" & pooled$diffs$model == mr[1] & pooled$diffs$against == mr[2], ]
    f <- FITRES$results$paired_differences
    f <- f[f$set == "fit_loso_regular_all" & f$model == mr[1] & f$against == mr[2], ]
    vh <- verdict3(h$lo_week, h$hi_week); vf <- verdict3(f$lo_week, f$hi_week)
    data.frame(model = mr[1], against = mr[2], holdout_games = h$games, holdout_brier_diff = h$brier_diff,
               holdout_lo = h$lo_week, holdout_hi = h$hi_week, holdout_verdict = vh,
               fit_games = f$games, fit_brier_diff = f$brier_diff, fit_lo = f$lo_week, fit_hi = f$hi_week, fit_verdict = vf,
               verdict = if (vh == vf) vh else "no different (checks disagree)", stringsAsFactors = FALSE)
  }))
  write.csv(cbind(g[, c("season", "game_id", "game_date", "season_type", "home", "away", "home_win", "n_home", "n_away",
                        "miss_home", "miss_away", "miss_diff", "value_diff", "absent_home", "absent_away")], round(P, 5)),
            file.path(OUT, "absence_forecast_holdout_games.csv"), row.names = FALSE)
  # 2026-27: shown, never fitted
  Sc <- list(get_season(CURRENT))
  abc <- absences(Sc)
  gc <- game_table(add_a(Sc[[1]]$tg), abc$tg)
  Pc <- probs(gc)
  cur <- score_sets(gc, Pc, "in_progress_2026_27_")
  regc <- gc$season_type == 2L
  cur_bins <- by_bin(gc[regc, ], Pc[regc, "ref"], "in_progress_ref")
  # production comparison: the ledger's genuine rows with a final result
  led <- fromJSON(LEDGER_PATH, simplifyVector = TRUE)
  lr <- led$rows; lr <- lr[lr$kind == "genuine" & !is.na(lr$home_won), ]
  m <- match(as.character(lr$game_id), gc$game_id); ok <- !is.na(m)
  gl <- gc[m[ok], ]
  Pl <- cbind(production = lr$home_win_probability[ok], Pc[m[ok], , drop = FALSE])
  parts <- list(all = rep(TRUE, nrow(gl)), small_gap = abs(gl$miss_diff) < LARGE, large_gap = abs(gl$miss_diff) >= LARGE,
                home_missing_more = gl$miss_diff <= -LARGE, away_missing_more = gl$miss_diff >= LARGE)
  prod <- lapply(names(parts), function(nm) { i <- parts[[nm]]
    score_block(Pl[i, , drop = FALSE], gl[i, ], paste0("ledger_genuine_", nm), refs = c("ref", "production")) })
  # stricter version: only regulars listed Out in a report saved before that game's own tip-off (earliest box time per game;
  # bx$game_date_time is POSIXct in America/New_York, checked in tools/absence_forecast_review_checks.R)
  inj <- read.csv(INJ_PATH, stringsAsFactors = FALSE)
  bx <- readRDS(file.path(SHARED, "nba_player_box_2027.rds"))
  tip <- tapply(as.POSIXct(bx$game_date_time, tz = "America/New_York"), as.character(bx$game_id), min)
  absc <- abc$absent
  absc$tip <- as.POSIXct(tip[absc$game_id], origin = "1970-01-01", tz = "America/New_York")
  inj$saved <- as.POSIXct(inj$saved_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  covered_dates <- sort(unique(inj$report_date))
  absc$covered <- format(absc$game_date) %in% covered_dates
  absc$listed_out <- mapply(function(p, d, t) any(as.character(inj$player_id) == p & inj$report_date == format(d) &
                                                   inj$status == "Out" & inj$saved < t), absc$player, absc$game_date, absc$tip)
  gcov <- gc[format(gc$game_date) %in% covered_dates, ]
  strict_share <- function(gid, tm) { z <- absc[absc$game_id == gid & absc$team == tm & absc$listed_out, ]; sum(z$weight) }
  gcov$strict_home <- mapply(strict_share, gcov$game_id, gcov$home); gcov$strict_away <- mapply(strict_share, gcov$game_id, gcov$away)
  strict <- list(report_dates = covered_dates, games_covered = nrow(gcov),
                 absent_regulars_on_covered_dates = sum(absc$covered), of_which_listed_out_before_tip = sum(absc$covered & absc$listed_out),
                 missing_share_total = sum(gcov$miss_home + gcov$miss_away),
                 missing_share_listed_out = sum(gcov$strict_home + gcov$strict_away),
                 note = "too few games to score a forecast on; shown as coverage only",
                 games = gcov[, c("game_id", "game_date", "home", "away", "miss_home", "miss_away", "strict_home", "strict_away")])
  write.csv(cbind(gc[, c("season", "game_id", "game_date", "season_type", "home", "away", "home_win", "miss_home", "miss_away",
                         "miss_diff", "value_diff")], round(Pc, 5),
                  production_ledger = lr$home_win_probability[match(gc$game_id, as.character(lr$game_id))]),
            file.path(OUT, "absence_forecast_2026_27_games.csv"), row.names = FALSE)
  saveRDS(list(g = g, P = P, gc = gc, Pc = Pc, gl = gl, Pl = Pl, absc = absc), file.path(OWN, "holdout_objects.rds"))
  out <- list(issue = 569L, phase = "holdout", skill = "stat-study v1.2", seed = SEED,
              generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), label = "backtest; nothing here is a ledger forecast",
              settings = list(holdout = HOLDOUT, n_boot = N_BOOT, frozen_generated_at = FZ$generated_at),
              audit = list(reference_vs_559 = ref_check,
                           data_checks = lapply(c(S, Sc), function(x) c(x$counts, list(md5 = x$md5)))),
              absence = list(holdout = describe_absence(g, "holdout"), in_progress = describe_absence(gc, "2026-27")),
              pooled = pooled, per_season = per, error_by_gap = bins, calibration_by_gap_fifth = cal5, verdicts = vd,
              in_progress = list(season = CURRENT, through = format(max(gc$game_date)), games = nrow(gc), note = "shown only; never fitted",
                                 scores = cur$scores, paired_differences = cur$diffs, error_by_gap = cur_bins,
                                 ledger = list(file = LEDGER_PATH, md5 = unname(tools::md5sum(LEDGER_PATH)), generated_at = led$generated_at,
                                               genuine_final_rows = nrow(lr), matched = sum(ok),
                                               results_agree = sum(lr$home_won[ok] == (gc$home_win[m[ok]] == 1)),
                                               parts = lapply(prod, function(p) list(scores = p$scores, paired_differences = p$diffs)))),
              stricter_injury_report = strict,
              runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(out, HOLD_JSON)
  message("holdout scored once")
}
