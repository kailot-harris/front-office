# ==============================================================================
# tools/home_advantage_study.R - how large is NBA home advantage, season by
# season and team by team, and does a home term that moves with results
# (Elo-style) forecast better than a fixed one? (NBA_analytics#561;
# skill stat-study v1.2)
#
# Research only, and a BACKTEST throughout: nothing here is a ledger forecast,
# nothing feeds the pipeline or the site. Reads play-by-play read-only; writes
# only cache/ha/ (gitignored) and docs/research/home_advantage_*.
#
# Phases (HA_PHASE):
#   rules    fit seasons only. Builds team-game tables, counts games and the
#            schedule fields. Scores no forecast, fits nothing.
#   fit      fit seasons only; needs the rules file. Question 1 on fit seasons,
#            question 2 (reliability), question 3 leave-one-season-out, look-ahead
#            tests, and the frozen settings the holdout is scored with.
#   holdout  needs the frozen settings. Scores 2024-25 and 2025-26 once; shows
#            2026-27 (never fitted); question 1 over every season; question 4.
#            Refuses to run twice. HA_DRY=1 rehearses it on two fit seasons.
#
# Seed 561 (issue number).
# Usage: HA_PHASE=rules|fit|holdout Rscript tools/home_advantage_study.R
#   HA_N_BOOT        bootstrap resamples (default 2000; smaller for a smoke run)
#   HA_PBP_DIR       folder with pbp_<season>.rds, the #556 download
#                    (default ../fourth-quarter-556/cache/q4, read-only)
#   HA_SHARED_CACHE  project cache folder for 2025-26 and 2026-27 (default ../../cache)
#   HA_BOX           team box-score cache (default ../../box_scores_cache.rds)
#   HA_LEDGER        forecast ledger to read (holdout phase; required, no default)
#   HA_CONFIG        file holding HCA_POINTS and MARGIN_SIGMA (default config.R)
# ==============================================================================

suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R")
source("R/live_possession.R")
source("R/fourth_quarter.R")
source("R/q13_forecast.R")
source("R/home_advantage.R")

PHASE <- Sys.getenv("HA_PHASE", "")
if (!PHASE %in% c("rules", "fit", "holdout")) stop("Set HA_PHASE to rules, fit or holdout")
SEED <- 561L
N_BOOT <- as.integer(Sys.getenv("HA_N_BOOT", "2000"))
PBP_DIR <- Sys.getenv("HA_PBP_DIR", file.path("..", "fourth-quarter-556", "cache", "q4"))
SHARED <- Sys.getenv("HA_SHARED_CACHE", file.path("..", "..", "cache"))
BOX_PATH <- Sys.getenv("HA_BOX", file.path("..", "..", "box_scores_cache.rds"))
# The ledger is only read (question 4). It has no default here: pass the published ledger file.
LEDGER_PATH <- Sys.getenv("HA_LEDGER", "")
CONFIG_R <- Sys.getenv("HA_CONFIG", "config.R")
OWN <- file.path("cache", "ha")
OUT <- file.path("docs", "research")
RULES_JSON <- file.path(OUT, "home_advantage_rules.json")
FIT_JSON <- file.path(OUT, "home_advantage_study_results.json")
FROZEN_JSON <- file.path(OUT, "home_advantage_frozen.json")
HOLD_JSON <- file.path(OUT, "home_advantage_holdout_results.json")
dir.create(OWN, recursive = TRUE, showWarnings = FALSE)
t_start <- Sys.time()

Q4_RULES <- fromJSON(file.path(OUT, "fourth_quarter_rules.json"), simplifyVector = TRUE)
Q13_RULES <- fromJSON(file.path(OUT, "q13_forecast_rules.json"), simplifyVector = TRUE)
Q13_FROZEN <- fromJSON(file.path(OUT, "q13_forecast_frozen.json"), simplifyVector = TRUE)
FIT <- as.integer(Q4_RULES$seasons$usable_fit)
HOLDOUT <- c(2025L, 2026L)
CURRENT <- 2027L
LIMITED_CROWDS <- 2021L       # 2020-21: most games with no or few fans
if (any(FIT %in% c(HOLDOUT, CURRENT, 2020L))) stop("holdout, current or 2019-20 season in the fit list")

# ---- Rules fixed before any forecast is scored ----------------------------------------
GARBAGE_MAIN <- c(25, 20, 15)
EARLY_GAMES <- 20L
GRID_MAX_A <- 41L               # games per half, the a_shrunk curve (as #559)
GRID_MAX_HA <- 20L              # home games (and road games) per half, question 2
MIN_UNITS <- 30L
REST_CAP <- 3L
K_GRID_LEAGUE_WIN <- c(0, 1e-4, 2e-4, 5e-4, 1e-3, 2e-3, 5e-3, 1e-2, 2e-2, 5e-2)
K_GRID_LEAGUE_MARGIN <- K_GRID_LEAGUE_WIN / 20      # margin residuals are about 20x a win residual
K_GRID_TEAM_WIN <- c(0, 1e-3, 2e-3, 5e-3, 1e-2, 2e-2, 5e-2, 0.1, 0.2)
K_GRID_TEAM_MARGIN <- K_GRID_TEAM_WIN / 20
VARIANTS <- c(a = "fixed home term from the other fit seasons (reference, #559's a_shrunk)",
              b = "previous season's league home term",
              c_win = "league term, Elo-style update on wins", c_margin = "league term, Elo-style update on points margin",
              d_win = "per-team term, Elo-style update on wins", d_margin = "per-team term, Elo-style update on points margin",
              e_season = "per-team term from this season's earlier home and road games, shrunk by its reliability",
              e_prev = "per-team term from last season's home and road games, shrunk by the across-season r",
              f = "fixed league term plus rest-day difference, back-to-back flags and time zones crossed by the visitor")
REFS <- c("a", "b")
TEAMS_NAMED <- c("DEN", "UTAH")   # named before any result (altitude); reported, not picked out

# ---- arena time zones read from the repo (no values typed here) -------------------------
read_arena <- function() {
  ex <- parse("fatigue_travel_engine.R")
  env <- new.env(); env$tibble <- function(...) data.frame(..., stringsAsFactors = FALSE)
  for (e in ex) if (is.call(e) && identical(e[[1]], as.name("<-")) &&
                    as.character(e[[2]]) %in% c("ARENA_DB", "ESPN_TO_ARENA_CODE")) eval(e, env)
  list(db = env$ARENA_DB, espn = env$ESPN_TO_ARENA_CODE)
}
ARENA <- read_arena()
# Clubs that moved or were renamed inside the fit seasons are placed at the city they played in.
LEGACY_CITY <- c(NJ = "BKN", NJN = "BKN", SEA = "POR", NOK = "OKC")   # SEA (Seattle): Pacific, as Portland
team_tz <- function(code) {
  x <- as.character(code)
  x <- ifelse(x %in% names(ARENA$espn), ARENA$espn[x], x)
  x <- ifelse(x %in% names(LEGACY_CITY), LEGACY_CITY[x], x)
  ARENA$db$timezone_offset[match(x, ARENA$db$team)]
}

# ---- Loading -----------------------------------------------------------------------------
pbp_path <- function(s) if (s %in% c(2026L, 2027L)) file.path(SHARED, sprintf("nba_pbp_%d.rds", s)) else
  file.path(PBP_DIR, sprintf("pbp_%d.rds", s))
get_tg <- function(s) {
  f <- file.path(OWN, sprintf("tg_%d.rds", s))
  if (file.exists(f) && s != CURRENT) return(readRDS(f))
  p <- pbp_path(s)
  if (!file.exists(p)) stop("missing play-by-play file ", p, "; this script does not download")
  md5 <- unname(tools::md5sum(p))
  r <- qf_team_games(readRDS(p), GARBAGE_MAIN, tag = sprintf("HA %d", s))
  r$tg$season <- s
  r$counts$season <- s; r$counts$source <- p; r$counts$md5 <- md5
  saveRDS(r, f)
  r
}

# team-game table -> one row per game with a_shrunk inputs, margins, schedule fields
build_games <- function(tg) {
  tg$pf <- tg$off_pts_q13 + tg$off_pts_q4_all; tg$nf <- tg$off_poss_q13 + tg$off_poss_q4_all
  tg$pa <- tg$def_pts_q13 + tg$def_pts_q4_all; tg$na <- tg$def_poss_q13 + tg$def_poss_q4_all
  key <- paste(tg$season, tg$team)
  P <- qf_prior_sums(key, tg$game_date, tg[, c("pf", "nf", "pa", "na")])
  tg$r_a <- qf_rating(P[, 1], P[, 2], P[, 3], P[, 4], empty = 0)
  tg$n_prior <- P[, "n_prior"]
  tg$margin <- tg$final_for - tg$final_against
  reg <- tg$season_type == 2L
  # earlier home and road margins, regular season, same season
  HR <- matrix(0, nrow(tg), 4, dimnames = list(NULL, c("n_home", "sum_home", "n_road", "sum_road")))
  HR[reg, ] <- ha_prior_home_road(key[reg], tg$game_date[reg], tg$home[reg], tg$margin[reg])
  tg <- cbind(tg, setNames(as.data.frame(HR), paste0("pr_", colnames(HR))))
  tg$rest <- ha_rest_days(key, tg$game_date, REST_CAP)
  venue <- ifelse(tg$home, tg$team, tg$opp)
  tg$tz_crossed <- ha_tz_crossed(key, tg$game_date, team_tz(venue), team_tz(tg$team))
  h <- tg[tg$home, ]; a <- tg[!tg$home, ]
  a <- a[match(h$game_id, a$game_id), ]
  if (anyNA(a$game_id)) stop("a game without an away row")
  if (any(h$final_for == h$final_against)) stop("tied final score")
  g <- data.frame(season = h$season, game_id = h$game_id, game_date = h$game_date, season_type = h$season_type,
                  home = h$team, away = a$team, home_points = h$final_for, away_points = a$final_for,
                  margin = h$margin, home_win = as.numeric(h$margin > 0), overtime = h$periods > 4,
                  n_home = h$n_prior, n_away = a$n_prior, rh_a = h$r_a, ra_a = a$r_a,
                  pr_n_home = h$pr_n_home, pr_sum_home = h$pr_sum_home, pr_n_road = h$pr_n_road, pr_sum_road = h$pr_sum_road,
                  rest_home = h$rest, rest_away = a$rest, tz_away = a$tz_crossed, stringsAsFactors = FALSE)
  if (anyNA(g$tz_away)) stop("time zone missing for: ", paste(unique(c(g$home, g$away)[is.na(team_tz(c(g$home, g$away)))]), collapse = ", "))
  g <- g[order(g$game_date, g$game_id), ]
  rownames(g) <- NULL
  list(g = g, tg = tg)
}

# team-season home-minus-road margins (regular season), for question 2 and e_prev
team_seasons <- function(tg) {
  r <- tg[tg$season_type == 2L, ]
  k <- paste(r$season, r$team)
  agg <- function(sel, f) tapply(r$margin[sel], k[sel], f)
  ks <- sort(unique(k))
  data.frame(key = ks, season = as.integer(sub(" .*", "", ks)), team = sub("^[0-9]+ ", "", ks),
             n_home = as.vector(agg(r$home, length)[ks]), n_road = as.vector(agg(!r$home, length)[ks]),
             home_margin = as.vector(agg(r$home, mean)[ks]), road_margin = as.vector(agg(!r$home, mean)[ks]),
             var_home = as.vector(agg(r$home, var)[ks]), var_road = as.vector(agg(!r$home, var)[ks]),
             stringsAsFactors = FALSE)
}

wj <- function(x, path, digits = 4) write(toJSON(x, auto_unbox = TRUE, digits = digits, na = "null", pretty = TRUE), path)
SUBSETS <- function(g) list(
  regular_all = g$season_type == 2L,
  regular_early = g$season_type == 2L & pmin(g$n_home, g$n_away) < EARLY_GAMES,
  regular_later = g$season_type == 2L & pmin(g$n_home, g$n_away) >= EARLY_GAMES,
  postseason = g$season_type == 3L)

# ---- Rules phase ---------------------------------------------------------------------------
if (PHASE == "rules") {
  counts <- list(); sched <- list()
  for (s in FIT) {
    t0 <- Sys.time(); r <- get_tg(s); counts[[as.character(s)]] <- r$counts
    message(sprintf("%d: kept %s regular, %s post (%.0fs)", s, r$counts$regular_games_kept, r$counts$post_games_kept,
                    as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  }
  tg <- do.call(rbind, lapply(FIT, function(s) get_tg(s)$tg))
  # the team-game rows must equal #559's (its cache, read-only, where present)
  q13chk <- do.call(rbind, lapply(FIT, function(s) {
    f <- file.path("..", "q13-forecast-559", "cache", "q13", sprintf("tg_%d.rds", s))
    if (!file.exists(f)) return(data.frame(season = s, identical_to_559 = NA))
    o <- readRDS(f)$tg; o$season <- NULL; m <- tg[tg$season == s, ]; m$season <- NULL
    data.frame(season = s, identical_to_559 = isTRUE(all.equal(o, m, check.attributes = FALSE)))
  }))
  codes <- sort(unique(c(tg$team, tg$opp)))
  tzc <- data.frame(code = codes, tz = team_tz(codes))
  G <- build_games(tg)$g      # schedule fields only are summarised here; no forecast
  ss <- SUBSETS(G)
  by_season <- do.call(rbind, lapply(FIT, function(s) data.frame(season = s,
    regular_all = sum(ss$regular_all & G$season == s), regular_early = sum(ss$regular_early & G$season == s),
    regular_later = sum(ss$regular_later & G$season == s), postseason = sum(ss$postseason & G$season == s))))
  reg <- G$season_type == 2L
  sched <- list(rest_home = as.list(table(G$rest_home[reg])), rest_away = as.list(table(G$rest_away[reg])),
                tz_crossed_by_visitor = as.list(table(G$tz_away[reg])),
                back_to_back_home = sum(G$rest_home[reg] == 1), back_to_back_away = sum(G$rest_away[reg] == 1),
                time_zone_by_code = tzc, legacy_codes_placed = as.list(LEGACY_CITY),
                missing = paste("no venue field: games played at a neutral site (international games, the NBA Cup final)",
                                "are counted at the listed home team's arena; offsets are standard time all season",
                                "(Arizona's lack of daylight time is ignored); no flight or departure data"))
  rules <- list(issue = 561L, phase = "rules", skill = "stat-study v1.2", seed = SEED,
                generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
                seasons = list(fit = FIT, holdout = HOLDOUT, in_progress = CURRENT, dropped_by_rule = 2020L,
                               limited_crowds = LIMITED_CROWDS),
                variants = as.list(VARIANTS), references = REFS, teams_named_before_results = TEAMS_NAMED,
                settings = list(early_games = EARLY_GAMES, grid_max_a = GRID_MAX_A, grid_max_ha = GRID_MAX_HA,
                                min_units = MIN_UNITS, rest_cap = REST_CAP, n_boot = 2000L, logloss_clamp = 1e-6,
                                k_grid_league_win = K_GRID_LEAGUE_WIN, k_grid_league_margin = K_GRID_LEAGUE_MARGIN,
                                k_grid_team_win = K_GRID_TEAM_WIN, k_grid_team_margin = K_GRID_TEAM_MARGIN),
                games_by_set = by_season, games_by_set_total = as.list(colSums(by_season[, -1])),
                team_games_identical_to_559 = q13chk, schedule_fields = sched, data_checks = counts,
                runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(rules, RULES_JSON)
  message("rules written: ", RULES_JSON)
  quit(status = 0)
}

if (!file.exists(RULES_JSON)) stop("rules file missing; run HA_PHASE=rules first and commit it")
RULES <- fromJSON(RULES_JSON, simplifyVector = TRUE)

# ---- Shared pieces for fitting and scoring ---------------------------------------------------
# own-season home win share (regular season) and its logit
season_share <- function(g) {
  r <- g[g$season_type == 2L, ]
  data.frame(season = sort(unique(r$season)), games = as.vector(table(r$season)),
             home_wins = as.vector(tapply(r$home_win, r$season, sum)),
             share = as.vector(tapply(r$home_win, r$season, mean)),
             home_margin = as.vector(tapply(r$margin, r$season, mean)))
}
prev_share_of <- function(s, shares) {
  q <- Q13_RULES$previous_season_home_win_share
  if (s %in% q$season) return(q$rate[q$season == s])          # #559's table (fit seasons, 2024-25)
  if ((s - 1L) %in% shares$season) return(shares$share[shares$season == s - 1L])
  stop("no previous-season home win share for ", s)
}

# fitted pieces from training games (regular season): a map, points model, shrink k's
fit_pieces <- function(g, train, k_a, ts_train, prev_logit_mean) {
  D <- qf_rel(g$n_home, k_a) * g$rh_a - qf_rel(g$n_away, k_a) * g$ra_a
  co <- qf_fit_map(D[train], g$home_win[train])
  lmf <- lm.fit(cbind(1, D[train]), g$margin[train])$coefficients
  cpl <- co[["slope"]] / lmf[2]
  # question 2 pieces from training team-seasons only
  tsr <- ts_train
  list(D = D, intercept = co[["intercept"]], slope = co[["slope"]], pts_intercept = unname(lmf[1]), beta = unname(lmf[2]),
       cpl = unname(cpl), home_margin_mean = mean(g$margin[train]), prev_logit_mean = prev_logit_mean)
}

pick_K <- function(grid, path_fun, g, D, train, slope) {
  br <- sapply(grid, function(K) { h <- path_fun(K); mean((plogis(h[train] + slope * D[train]) - g$home_win[train])^2) })
  list(K = grid[which.min(br)], brier_by_K = data.frame(K = grid, train_brier = br))
}

# Forecasts of every variant for games `test`, given fitted pieces `fp` and settings `st`
# (K's, k_ha, r_across, f coefficients). Paths run over all games in g (date order).
variant_probs <- function(g, fp, st, prev_dev, upd) {
  D <- fp$D
  h_a <- rep(fp$intercept, nrow(g))
  h_b <- fp$intercept + qlogis(g$prev_share) - fp$prev_logit_mean
  h_cw <- ha_elo_league(g$game_date, D, g$home_win, g$margin, fp$slope, fp$intercept, st$K_c_win, "win", update = upd)
  h_cm <- ha_elo_league(g$game_date, D, g$home_win, g$margin, fp$slope, fp$intercept, st$K_c_margin, "margin",
                        cpl = fp$cpl, beta = fp$beta, update = upd)
  h_dw <- ha_elo_team(g$game_date, g$home, D, g$home_win, g$margin, fp$slope, fp$intercept, st$K_d_win, "win", update = upd)
  h_dm <- ha_elo_team(g$game_date, g$home, D, g$home_win, g$margin, fp$slope, fp$intercept, st$K_d_margin, "margin",
                      cpl = fp$cpl, beta = fp$beta, update = upd)
  # e_season: this season's earlier home and road games of the home team
  have <- g$pr_n_home > 0 & g$pr_n_road > 0
  dev <- ifelse(have, ((g$pr_sum_home / pmax(g$pr_n_home, 1)) - (g$pr_sum_road / pmax(g$pr_n_road, 1))) / 2 -
                  fp$home_margin_mean, 0)
  w <- ifelse(have, qf_rel(pmin(g$pr_n_home, g$pr_n_road), st$k_ha), 0)
  h_es <- fp$intercept + fp$cpl * w * dev
  h_ep <- fp$intercept + fp$cpl * st$r_across * prev_dev
  X <- cbind(1, D, g$rest_home - g$rest_away, g$rest_home == 1, g$rest_away == 1, g$tz_away)
  p_f <- plogis(as.vector(X %*% st$f_coef))
  P <- cbind(a = plogis(h_a + fp$slope * D), b = plogis(h_b + fp$slope * D),
             c_win = plogis(h_cw + fp$slope * D), c_margin = plogis(h_cm + fp$slope * D),
             d_win = plogis(h_dw + fp$slope * D), d_margin = plogis(h_dm + fp$slope * D),
             e_season = plogis(h_es + fp$slope * D), e_prev = plogis(h_ep + fp$slope * D), f = p_f)
  list(P = P, H = cbind(a = h_a, b = h_b, c_win = h_cw, c_margin = h_cm, d_win = h_dw, d_margin = h_dm,
                        e_season = h_es, e_prev = h_ep))
}

# settings tuned on training games only
tune <- function(g, fp, train, ts_train, upd) {
  D <- fp$D
  kc_w <- pick_K(K_GRID_LEAGUE_WIN, function(K) ha_elo_league(g$game_date, D, g$home_win, g$margin, fp$slope, fp$intercept, K, "win", update = upd), g, D, train, fp$slope)
  kc_m <- pick_K(K_GRID_LEAGUE_MARGIN, function(K) ha_elo_league(g$game_date, D, g$home_win, g$margin, fp$slope, fp$intercept, K, "margin", cpl = fp$cpl, beta = fp$beta, update = upd), g, D, train, fp$slope)
  kd_w <- pick_K(K_GRID_TEAM_WIN, function(K) ha_elo_team(g$game_date, g$home, D, g$home_win, g$margin, fp$slope, fp$intercept, K, "win", update = upd), g, D, train, fp$slope)
  kd_m <- pick_K(K_GRID_TEAM_MARGIN, function(K) ha_elo_team(g$game_date, g$home, D, g$home_win, g$margin, fp$slope, fp$intercept, K, "margin", cpl = fp$cpl, beta = fp$beta, update = upd), g, D, train, fp$slope)
  q2 <- q2_pieces(ts_train$tg, ts_train$ts)
  X <- cbind(1, D, g$rest_home - g$rest_away, g$rest_home == 1, g$rest_away == 1, g$tz_away)
  ff <- suppressWarnings(glm.fit(X[train, ], g$home_win[train], family = binomial()))
  if (!ff$converged) stop("schedule-term fit did not converge")
  list(K_c_win = kc_w$K, K_c_margin = kc_m$K, K_d_win = kd_w$K, K_d_margin = kd_m$K,
       k_ha = q2$k_ha, r_across = max(0, q2$r_across), f_coef = setNames(as.numeric(ff$coefficients),
       c("intercept", "rating_diff", "rest_diff", "home_back_to_back", "away_back_to_back", "visitor_time_zones")),
       grids = list(c_win = kc_w$brier_by_K, c_margin = kc_m$brier_by_K, d_win = kd_w$brier_by_K, d_margin = kd_m$brier_by_K))
}

# question 2 numbers needed by the forecasts: within-season curve -> k_ha; across-season r
q2_pieces <- function(tg, ts) {
  r <- tg[tg$season_type == 2L, ]
  cv <- ha_split_half(paste(r$season, r$team), as.numeric(r$game_date), r$home, r$margin, GRID_MAX_HA, MIN_UNITS)
  k_ha <- if (all(cv$r <= 0)) 1e4 else qf_fit_k(cv$n, pmax(cv$r, 0))
  ac <- across_pairs(ts)
  list(curve = cv, k_ha = k_ha, r_across = if (nrow(ac) >= MIN_UNITS) cor(ac$x, ac$y) else 0, pairs = nrow(ac))
}
across_pairs <- function(ts) {
  ts$dev <- (ts$home_margin - ts$road_margin) / 2 - ave((ts$home_margin - ts$road_margin) / 2, ts$season)
  nx <- ts[, c("season", "team", "dev")]; nx$season <- nx$season - 1L
  m <- merge(ts[, c("season", "team", "dev")], nx, by = c("season", "team"), suffixes = c("", "_next"))
  data.frame(season = m$season, team = m$team, x = m$dev, y = m$dev_next)
}
# previous season's deviation for each game's home team (0 when that season is absent)
prev_dev_for <- function(g, ts) {
  ts$dev <- (ts$home_margin - ts$road_margin) / 2 - ave((ts$home_margin - ts$road_margin) / 2, ts$season)
  v <- ts$dev[match(paste(g$season - 1L, g$home), paste(ts$season, ts$team))]
  list(dev = ifelse(is.na(v), 0, v), missing = sum(is.na(v)))
}

# scores with game-bootstrap and date-block intervals, paired differences against refs
score_block <- function(P, y, dates, label, refs = REFS, n_boot = N_BOOT) {
  refs <- intersect(refs, colnames(P))
  B <- sapply(colnames(P), function(m) qf_brier(P[, m], y))
  L <- sapply(colnames(P), function(m) qf_logloss(P[, m], y))
  if (is.null(dim(B))) { B <- matrix(B, nrow = 1); L <- matrix(L, nrow = 1) }
  k <- ncol(P); iB <- 1:k; iL <- k + 1:k
  res <- list()
  for (bt in c("game", "date")) {
    set.seed(SEED)
    bs <- ha_boot_means(cbind(B, L), if (bt == "game") seq_along(y) else as.character(dates), n_boot)
    ci <- function(M) t(apply(M, 2, ha_q95))
    res[[bt]] <- list(
      scores = data.frame(set = label, bootstrap = bt, model = colnames(P), games = length(y), home_wins = sum(y),
                          dates = length(unique(dates)), brier = colMeans(B), brier_lo = ci(bs[, iB])[, 1], brier_hi = ci(bs[, iB])[, 2],
                          logloss = colMeans(L), logloss_lo = ci(bs[, iL])[, 1], logloss_hi = ci(bs[, iL])[, 2],
                          row.names = NULL, stringsAsFactors = FALSE),
      diffs = do.call(rbind, lapply(refs, function(r) {
        j <- match(r, colnames(P))
        dB <- bs[, iB] - bs[, iB[j]]; dL <- bs[, iL] - bs[, iL[j]]
        data.frame(set = label, bootstrap = bt, model = colnames(P), against = r, games = length(y),
                   brier_diff = colMeans(B) - mean(B[, j]), brier_diff_lo = ci(dB)[, 1], brier_diff_hi = ci(dB)[, 2],
                   logloss_diff = colMeans(L) - mean(L[, j]), logloss_diff_lo = ci(dL)[, 1], logloss_diff_hi = ci(dL)[, 2],
                   row.names = NULL, stringsAsFactors = FALSE)[colnames(P) != r, ]
      })))
  }
  list(scores = rbind(res$game$scores, res$date$scores), diffs = rbind(res$game$diffs, res$date$diffs))
}
score_sets <- function(g, P, prefix) {
  ss <- SUBSETS(g)
  res <- lapply(names(ss), function(nm) {
    i <- ss[[nm]]
    if (sum(i) < 30) return(list(scores = NULL, diffs = NULL, too_few = setNames(sum(i), paste0(prefix, nm))))
    c(score_block(P[i, , drop = FALSE], g$home_win[i], paste(g$season[i], g$game_date[i]), paste0(prefix, nm)), list(too_few = NULL))
  })
  list(scores = do.call(rbind, lapply(res, `[[`, "scores")), diffs = do.call(rbind, lapply(res, `[[`, "diffs")),
       too_few = unlist(lapply(res, `[[`, "too_few")))
}
verdict3 <- function(lo, hi) ifelse(is.na(lo) | is.na(hi), "too few to judge",
                                    ifelse(hi < 0, "better", ifelse(lo > 0, "worse", "no different")))
fifths <- function(g, P) do.call(rbind, lapply(colnames(P), function(m) {
  i <- g$season_type == 2L; cbind(model = m, qf_fifths(P[i, m], g$home_win[i])) }))

# question 1 per season: win share and mean home margin, game and date-block intervals
q1_table <- function(g, n_boot = 1000L) {
  r <- g[g$season_type == 2L, ]
  do.call(rbind, lapply(sort(unique(r$season)), function(s) {
    x <- r[r$season == s, ]
    out <- list()
    for (bt in c("game", "date")) {
      set.seed(SEED)
      b <- ha_boot_means(cbind(x$home_win, x$margin), if (bt == "game") seq_len(nrow(x)) else as.character(x$game_date), n_boot)
      out[[bt]] <- c(ha_q95(b[, 1]), ha_q95(b[, 2]))
    }
    data.frame(season = s, games = nrow(x), dates = length(unique(x$game_date)), home_wins = sum(x$home_win),
               share = mean(x$home_win), share_lo_game = out$game[1], share_hi_game = out$game[2],
               share_lo_date = out$date[1], share_hi_date = out$date[2],
               home_margin = mean(x$margin), margin_lo_game = out$game[3], margin_hi_game = out$game[4],
               margin_lo_date = out$date[3], margin_hi_date = out$date[4],
               overtime_games = sum(x$overtime), postseason_games = sum(g$season == s & g$season_type == 3L),
               postseason_home_wins = sum(g$home_win[g$season == s & g$season_type == 3L]))
  }))
}

load_seasons <- function(seasons) {
  parts <- lapply(seasons, get_tg)
  tg <- do.call(rbind, lapply(parts, `[[`, "tg"))
  bg <- build_games(tg)
  list(g = bg$g, tg = bg$tg, counts = lapply(parts, `[[`, "counts"))
}
# k of a_shrunk from its odd/even curve (#559's method) on the team-seasons in `keep`
k_a_from <- function(tg, keep_seasons) {
  reg <- tg[tg$season_type == 2L & tg$season %in% keep_seasons, ]
  M <- qf_half_matrices(paste(reg$season, reg$team), as.numeric(reg$game_date), reg$pf, reg$nf, reg$pa, reg$na, GRID_MAX_A)
  cv <- qf_curve(M, NULL, MIN_UNITS)
  qf_fit_k(cv$n, cv$r)
}

# ---- Fit phase ---------------------------------------------------------------------------------
if (PHASE == "fit") {
  la <- load_seasons(FIT)
  g <- la$g; tg <- la$tg
  ts <- team_seasons(tg)
  shares <- season_share(g)
  g$prev_share <- sapply(g$season, prev_share_of, shares = shares)
  pd <- prev_dev_for(g, ts)
  upd <- g$season_type == 2L
  # question 2 on all fit seasons (descriptive)
  q2 <- q2_pieces(tg, ts)
  set.seed(SEED)
  ac <- across_pairs(ts)
  ac_boot <- replicate(1000, { i <- sample.int(nrow(ac), nrow(ac), TRUE); cor(ac$x[i], ac$y[i]) })
  ts$diff <- ts$home_margin - ts$road_margin
  ts$diff_c <- ts$diff - ave(ts$diff, ts$season)
  ts$chance_var <- ts$var_home / ts$n_home + ts$var_road / ts$n_road
  vsplit <- function(d) { obs <- var(d$diff_c); ch <- mean(d$chance_var); c(observed = obs, chance = ch, real = obs - ch, share_real = (obs - ch) / obs) }
  vs <- vsplit(ts)
  vs_boot <- replicate(1000, vsplit(ts[sample.int(nrow(ts), nrow(ts), TRUE), ]))
  # curve bootstrap over team-seasons, within-season r at the largest n
  r_units <- unique(paste(ts$season, ts$team))
  reg <- tg[tg$season_type == 2L, ]; ureg <- paste(reg$season, reg$team)
  idx <- split(seq_along(ureg), ureg)
  cv_boot <- replicate(1000, {
    pick <- sample(r_units, length(r_units), TRUE)
    rows <- unlist(idx[pick], use.names = FALSE)
    uu <- rep(seq_along(pick), times = lengths(idx[pick]))
    c2 <- ha_split_half(uu, as.numeric(reg$game_date[rows]), reg$home[rows], reg$margin[rows], GRID_MAX_HA, MIN_UNITS)
    c2$r[nrow(c2)] })
  team_tab <- do.call(rbind, lapply(sort(unique(ts$team)), function(t) {
    x <- ts[ts$team == t, ]
    data.frame(team = t, seasons = nrow(x), home_games = sum(x$n_home), road_games = sum(x$n_road),
               mean_diff_vs_league = mean(x$diff_c), se_chance = sqrt(sum(x$chance_var)) / nrow(x),
               lo = mean(x$diff_c) - 1.96 * sqrt(sum(x$chance_var)) / nrow(x),
               hi = mean(x$diff_c) + 1.96 * sqrt(sum(x$chance_var)) / nrow(x))
  }))
  team_tab$rank_of_teams <- rank(-team_tab$mean_diff_vs_league, ties.method = "min")
  team_tab$teams_ranked <- nrow(team_tab)
  # leave-one-season-out
  P <- matrix(NA_real_, nrow(g), length(VARIANTS), dimnames = list(NULL, names(VARIANTS)))
  Hterm <- P[, 1:8]
  folds <- list(); blind <- list()
  for (s in FIT) {
    train <- g$season != s & g$season_type == 2L
    test <- g$season == s
    k_a <- k_a_from(tg, setdiff(FIT, s))
    sh_tr <- shares[shares$season != s, ]
    fp <- fit_pieces(g, train, k_a, NULL, mean(qlogis(sh_tr$share)))
    upd_tr <- ha_update_mask(g$season_type, g$season, s)   # the left-out season never moves the tuning paths
    st <- tune(g, fp, train, list(tg = tg[tg$season != s, ], ts = ts[ts$season != s, ]), upd_tr)
    # blind check: scramble the left-out season's results; nothing tuned may change
    g3 <- g; set.seed(SEED + s)
    g3$home_win[test] <- rbinom(sum(test), 1, 0.5); g3$margin[test] <- ifelse(g3$home_win[test] == 1, 1, -1) * (1 + rpois(sum(test), 10))
    st3 <- tune(g3, fit_pieces(g3, train, k_a, NULL, mean(qlogis(sh_tr$share))), train,
                list(tg = tg[tg$season != s, ], ts = ts[ts$season != s, ]), upd_tr)
    # compares the chosen steps and the whole Brier-by-step grid of every tuned path
    tuned <- c("K_c_win", "K_c_margin", "K_d_win", "K_d_margin", "k_ha", "r_across", "f_coef", "grids")
    blind[[as.character(s)]] <- identical(st[tuned], st3[tuned])
    if (!blind[[as.character(s)]]) stop(sprintf("fold %d: tuning moved when the left-out season's results were scrambled (look-ahead)", s))
    vp <- variant_probs(g, fp, st, pd$dev, upd)
    P[test, ] <- vp$P[test, ]; Hterm[test, ] <- vp$H[test, ]
    folds[[as.character(s)]] <- list(left_out = s, k_a = k_a, intercept = fp$intercept, slope = fp$slope,
                                     pts_intercept = fp$pts_intercept, beta = fp$beta, cpl = fp$cpl,
                                     K_c_win = st$K_c_win, K_c_margin = st$K_c_margin, K_d_win = st$K_d_win,
                                     K_d_margin = st$K_d_margin, k_ha = st$k_ha, r_across = st$r_across, f_coef = as.list(st$f_coef))
    message(sprintf("fold %d done (%.0fs)", s, as.numeric(difftime(Sys.time(), t_start, units = "secs"))))
  }
  if (anyNA(P)) stop("a fit-season game has no forecast")
  loso <- score_sets(g, P, "fit_loso_")
  per_season <- do.call(rbind, lapply(FIT, function(s) {
    i <- g$season == s & g$season_type == 2L
    data.frame(season = s, games = sum(i), model = colnames(P), brier = colMeans(qf_brier(P[i, ], g$home_win[i])), row.names = NULL)
  }))
  term_by_season <- do.call(rbind, lapply(FIT, function(s) {
    i <- g$season == s & g$season_type == 2L
    data.frame(season = s, variant = colnames(Hterm), mean_term_logit = colMeans(Hterm[i, ]),
               equal_teams_home_win = colMeans(plogis(Hterm[i, ])), row.names = NULL)
  }))
  # frozen settings for the holdout: all fit seasons
  train <- g$season_type == 2L
  k_all <- k_a_from(tg, FIT)
  fp <- fit_pieces(g, train, k_all, NULL, mean(qlogis(shares$share)))
  st <- tune(g, fp, train, list(tg = tg, ts = ts), upd)
  vp_all <- variant_probs(g, fp, st, pd$dev, upd)
  # look-ahead test: scramble results on or after each season's median date; no term up to it may move
  cut <- as.Date(tapply(g$game_date[train], g$season[train], median), origin = "1970-01-01")
  late <- g$game_date >= cut[as.character(g$season)]
  g2 <- g; set.seed(SEED)
  g2$home_win[late] <- rbinom(sum(late), 1, 0.5); g2$margin[late] <- round(rnorm(sum(late), 0, 15)) + 0.5
  vp2 <- variant_probs(g2, fp, st, pd$dev, upd)
  on_before <- g$game_date <= cut[as.character(g$season)]
  la_test <- list(cut = "each fit season's median regular-season date; every result on or after it replaced at random",
                  note = "season paths carry over between seasons, so only games up to the first season's cut are expected to stay fixed for c and d; per season for a, b, e_season, f",
                  first_cut = format(cut[1]),
                  games_up_to_first_cut = sum(g$game_date <= cut[1]),
                  unchanged_up_to_first_cut = sapply(colnames(vp_all$P), function(m) sum(abs(vp_all$P[g$game_date <= cut[1], m] - vp2$P[g$game_date <= cut[1], m]) < 1e-12)),
                  e_season_unchanged_on_or_before_cut = sum(abs(vp_all$P[on_before, "e_season"] - vp2$P[on_before, "e_season"]) < 1e-12),
                  games_on_or_before_cut = sum(on_before),
                  changed_after_first_cut_c_win = sum(abs(vp_all$P[g$game_date > cut[1], "c_win"] - vp2$P[g$game_date > cut[1], "c_win"]) > 1e-12))
  q1 <- q1_table(g)
  saveRDS(list(g = g, P = P, H = Hterm, ts = ts), file.path(OWN, "fit_objects.rds"))
  # once the holdout is scored the committed frozen file is never rewritten: a re-run's copy goes
  # to this worktree's own cache, and the run stops if the tuned settings differ from the frozen ones
  frozen_out <- if (file.exists(HOLD_JSON)) file.path(OWN, "frozen_rerun.json") else FROZEN_JSON
  if (frozen_out != FROZEN_JSON) message("holdout already scored: frozen settings of this re-run written to ", frozen_out)
  wj(list(issue = 561L, note = "frozen on fit seasons before the holdout was loaded by this study; full precision",
          generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
          k_a = k_all, k_a_559 = Q13_FROZEN$k$a, intercept = fp$intercept, slope = fp$slope, pts_intercept = fp$pts_intercept,
          beta = fp$beta, cpl = fp$cpl, home_margin_mean = fp$home_margin_mean, prev_logit_mean = fp$prev_logit_mean,
          K_c_win = st$K_c_win, K_c_margin = st$K_c_margin, K_d_win = st$K_d_win, K_d_margin = st$K_d_margin,
          k_ha = st$k_ha, r_across = st$r_across, f_coef = as.list(st$f_coef),
          final_state = list(c_win = tail(vp_all$H[, "c_win"], 1), c_margin = tail(vp_all$H[, "c_margin"], 1))),
     frozen_out, digits = NA)
  if (frozen_out != FROZEN_JSON) {
    keys <- c("k_a", "intercept", "slope", "pts_intercept", "beta", "cpl", "K_c_win", "K_c_margin", "K_d_win", "K_d_margin", "k_ha", "r_across", "f_coef")
    if (!isTRUE(all.equal(fromJSON(FROZEN_JSON)[keys], fromJSON(frozen_out)[keys])))
      stop("re-run's frozen settings differ from the committed frozen file; the holdout used the committed one. Report, do not overwrite.")
  }
  out <- list(issue = 561L, phase = "fit", skill = "stat-study v1.2", seed = SEED,
              generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), label = "backtest; nothing here is a ledger forecast",
              settings = list(fit_seasons = FIT, n_boot = N_BOOT, variants = as.list(VARIANTS), references = REFS),
              audit = list(data_checks = la$counts, look_ahead_scramble = la_test,
                           loso_tuning_blind_to_left_out_season = blind,
                           loso_update_rule = "while tuning with a season left out, its games do not move the Elo-style paths; the term is held across it as across any gap",
                           previous_season_dev_missing_games = pd$missing,
                           k_a_all_fit = k_all, k_a_559_frozen = Q13_FROZEN$k$a),
              question1_fit_seasons = q1,
              question2 = list(within_season_curve = q2$curve, k_ha = q2$k_ha,
                               r_at_max_n_bootstrap_ci = ha_q95(cv_boot),
                               across_season = list(pairs = nrow(ac), r = cor(ac$x, ac$y), ci = ha_q95(ac_boot)),
                               variance_split = as.list(vs),
                               variance_split_ci = list(share_real = ha_q95(vs_boot["share_real", ]), real = ha_q95(vs_boot["real", ])),
                               teams = team_tab, named_teams = team_tab[team_tab$team %in% TEAMS_NAMED, ],
                               team_seasons = ts[, c("season", "team", "n_home", "n_road", "home_margin", "road_margin", "diff", "diff_c")]),
              question3 = list(folds = folds, scores = loso$scores, paired_differences = loso$diffs, too_few = loso$too_few,
                               brier_by_season = per_season, home_term_by_season = term_by_season, calibration_fifths = fifths(g, P),
                               tuning_grids_all_fit = st$grids),
              runtime_secs = as.numeric(difftime(Sys.time(), t_start, units = "secs")))
  wj(out, FIT_JSON)
  message("fit results written")
  quit(status = 0)
}

# ---- Holdout phase ------------------------------------------------------------------------------
if (PHASE == "holdout") {
  if (!file.exists(FROZEN_JSON) || !file.exists(FIT_JSON)) stop("fit results or frozen settings missing")
  if (!nzchar(LEDGER_PATH) && Sys.getenv("HA_DRY", "") != "1") stop("set HA_LEDGER to the forecast ledger file")
  if (Sys.getenv("HA_DRY", "") == "1") {
    HOLDOUT <- c(2023L, 2024L); FIT <- setdiff(FIT, HOLDOUT)
    OUT <- file.path(OWN, "dry"); dir.create(OUT, showWarnings = FALSE)
    HOLD_JSON <- file.path(OUT, "dry_holdout.json")
    if (file.exists(HOLD_JSON)) file.remove(HOLD_JSON)
    message("DRY RUN on fit seasons 2022-23 and 2023-24; not the holdout")
  }
  if (file.exists(HOLD_JSON)) stop("holdout already scored; it is scored once. Remove nothing; report instead.")
  FZ <- fromJSON(FROZEN_JSON, simplifyVector = TRUE)
  FITRES <- fromJSON(FIT_JSON, simplifyVector = TRUE)
  dry <- Sys.getenv("HA_DRY", "") == "1"
  seasons <- if (dry) c(FIT, HOLDOUT) else c(FIT, HOLDOUT, CURRENT)
  la <- load_seasons(seasons)
  g <- la$g; tg <- la$tg
  ts <- team_seasons(tg)
  shares <- season_share(g)
  g$prev_share <- sapply(g$season, prev_share_of, shares = shares)
  pd <- prev_dev_for(g, ts)
  upd <- g$season_type == 2L
  fp <- list(D = qf_rel(g$n_home, FZ$k_a) * g$rh_a - qf_rel(g$n_away, FZ$k_a) * g$ra_a,
             intercept = FZ$intercept, slope = FZ$slope, pts_intercept = FZ$pts_intercept, beta = FZ$beta, cpl = FZ$cpl,
             home_margin_mean = FZ$home_margin_mean, prev_logit_mean = FZ$prev_logit_mean)
  st <- list(K_c_win = FZ$K_c_win, K_c_margin = FZ$K_c_margin, K_d_win = FZ$K_d_win, K_d_margin = FZ$K_d_margin,
             k_ha = FZ$k_ha, r_across = FZ$r_across, f_coef = unlist(FZ$f_coef))
  vp <- variant_probs(g, fp, st, pd$dev, upd)      # paths run from the first fit season; frozen settings
  hold <- g$season %in% HOLDOUT
  gh <- g[hold, ]; Ph <- vp$P[hold, ]
  pooled <- score_sets(gh, Ph, "holdout_")
  per <- lapply(HOLDOUT, function(s) { i <- gh$season == s; score_sets(gh[i, ], Ph[i, , drop = FALSE], sprintf("holdout_%d_", s)) })
  # verdicts: regular season Brier, date-block bootstrap decides; game bootstrap shown beside
  vd <- do.call(rbind, lapply(REFS, function(r) do.call(rbind, lapply(setdiff(names(VARIANTS), r), function(m) {
    pick <- function(tab, set, bt) tab[tab$set == set & tab$model == m & tab$against == r & tab$bootstrap == bt, ]
    h <- pick(pooled$diffs, "holdout_regular_all", "date"); hg <- pick(pooled$diffs, "holdout_regular_all", "game")
    f <- pick(FITRES$question3$paired_differences, "fit_loso_regular_all", "date")
    fg <- pick(FITRES$question3$paired_differences, "fit_loso_regular_all", "game")
    vh <- verdict3(h$brier_diff_lo, h$brier_diff_hi); vf <- verdict3(f$brier_diff_lo, f$brier_diff_hi)
    data.frame(variant = m, against = r,
               holdout_games = h$games, holdout_brier_diff = h$brier_diff, holdout_lo_date = h$brier_diff_lo, holdout_hi_date = h$brier_diff_hi,
               holdout_lo_game = hg$brier_diff_lo, holdout_hi_game = hg$brier_diff_hi, holdout_verdict = vh,
               fit_games = f$games, fit_brier_diff = f$brier_diff, fit_lo_date = f$brier_diff_lo, fit_hi_date = f$brier_diff_hi,
               fit_lo_game = fg$brier_diff_lo, fit_hi_game = fg$brier_diff_hi, fit_verdict = vf,
               verdict = if (vh == vf) vh else "no different (checks disagree)", stringsAsFactors = FALSE)
  }))))
  term_hold <- do.call(rbind, lapply(sort(unique(g$season)), function(s) {
    i <- g$season == s & g$season_type == 2L
    data.frame(season = s, variant = colnames(vp$H), mean_term_logit = colMeans(vp$H[i, ]),
               equal_teams_home_win = colMeans(plogis(vp$H[i, ])), row.names = NULL)
  }))
  gout <- cbind(gh[, c("season", "game_id", "game_date", "season_type", "home", "away", "home_points", "away_points",
                       "home_win", "n_home", "n_away", "rest_home", "rest_away", "tz_away")], round(Ph, 5))
  write.csv(gout, file.path(OUT, "home_advantage_holdout_games.csv"), row.names = FALSE)
  res <- list(issue = 561L, phase = "holdout", skill = "stat-study v1.2", seed = SEED, dry_run = dry,
              generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), label = "backtest; nothing here is a ledger forecast",
              settings = list(holdout = HOLDOUT, n_boot = N_BOOT, frozen = FROZEN_JSON, frozen_generated_at = FZ$generated_at),
              audit = list(data_checks = la$counts[as.character(seasons) %in% as.character(c(HOLDOUT, CURRENT))],
                           previous_shares = data.frame(season = sort(unique(g$season)),
                                                        prev_share = sapply(sort(unique(g$season)), prev_share_of, shares = shares))),
              pooled = list(scores = pooled$scores, paired_differences = pooled$diffs, too_few = pooled$too_few),
              per_season = lapply(per, function(p) list(scores = p$scores, paired_differences = p$diffs, too_few = p$too_few)),
              calibration_fifths = fifths(gh, Ph), verdicts = vd, home_term_by_season = term_hold)
  if (!dry) {
    # 2026-27: shown, never fitted
    cur <- g$season == CURRENT
    gc <- g[cur, ]; Pc <- vp$P[cur, ]
    sc <- score_sets(gc, Pc, "in_progress_2026_27_")
    # question 1 over every season, with 2019-20 and the box-score cache as a second source
    q1 <- q1_table(g)
    box <- readRDS(BOX_PATH)
    bh <- box[box$team_home_away == "home" & as.integer(box$season_type) == 2L & !is.na(box$team_winner), ]
    bh <- bh[!duplicated(as.character(bh$game_id)), ]
    cntb <- table(box$team_abbreviation[as.integer(box$season_type) == 2L], box$season[as.integer(box$season_type) == 2L])
    bh <- bh[sapply(seq_len(nrow(bh)), function(i) cntb[bh$team_abbreviation[i], as.character(bh$season[i])] >= 20 &&
                      cntb[bh$opponent_team_abbreviation[i], as.character(bh$season[i])] >= 20), ]
    bh$margin <- as.numeric(bh$team_score) - as.numeric(bh$opponent_team_score)
    box_q1 <- do.call(rbind, lapply(sort(unique(bh$season)), function(s) {
      x <- bh[bh$season == s, ]
      set.seed(SEED); b <- ha_boot_means(cbind(as.logical(x$team_winner), x$margin), as.character(as.Date(x$game_date)), 1000)
      data.frame(season = s, games = nrow(x), home_wins = sum(as.logical(x$team_winner)), share = mean(as.logical(x$team_winner)),
                 share_lo_date = ha_q95(b[, 1])[1], share_hi_date = ha_q95(b[, 1])[2], home_margin = mean(x$margin),
                 margin_lo_date = ha_q95(b[, 2])[1], margin_hi_date = ha_q95(b[, 2])[2])
    }))
    # 2019-20 split at the 2020-03-11 suspension: before, and the bubble (all at one site)
    b20 <- bh[bh$season == 2020, ]
    bub <- as.Date(b20$game_date) > as.Date("2020-03-12")
    bubble <- data.frame(part = c("2019-20 before 2020-03-12", "2019-20 bubble (one site, no fans)"),
                         games = c(sum(!bub), sum(bub)), home_wins = c(sum(as.logical(b20$team_winner[!bub])), sum(as.logical(b20$team_winner[bub]))),
                         home_margin = c(mean(b20$margin[!bub]), mean(b20$margin[bub])))
    bubble$share <- bubble$home_wins / bubble$games
    # trend or step: season means, regular season, 2020-21 and 2026-27 left out; leave-one-season-out errors
    tq <- q1[!q1$season %in% c(LIMITED_CROWDS, CURRENT), ]
    fit_step <- function(d, b) { x <- as.numeric(d$season >= b); lm.wfit(cbind(1, x), d$y, d$w) }
    trend_cmp <- function(yname) {
      d <- data.frame(season = tq$season, y = tq[[yname]], w = tq$games)
      breaks <- d$season[-c(1:2, nrow(d))]
      best_break <- function(dd) { b <- dd$season[-c(1:2, nrow(dd))]; b[which.min(sapply(b, function(x) sum(fit_step(dd, x)$residuals^2 * dd$w)))] }
      err <- do.call(rbind, lapply(seq_len(nrow(d)), function(i) {
        tr <- d[-i, ]; te <- d[i, ]
        c0 <- sum(tr$y * tr$w) / sum(tr$w)
        cl <- lm.wfit(cbind(1, tr$season), tr$y, tr$w)$coefficients
        bb <- best_break(tr); cs <- fit_step(tr, bb)$coefficients
        data.frame(season = te$season, constant = te$y - c0, linear = te$y - (cl[1] + cl[2] * te$season),
                   step = te$y - (cs[1] + cs[2] * (te$season >= bb)), step_break = bb)
      }))
      bb <- best_break(d); fs <- fit_step(d, bb); fl <- lm.wfit(cbind(1, d$season), d$y, d$w)
      list(break_season_all = bb, step_before = unname(fs$coefficients[1]), step_after = unname(sum(fs$coefficients)),
           linear_per_season = unname(fl$coefficients[2]),
           weighted_sse = c(linear = sum(fl$residuals^2 * d$w), step = sum(fs$residuals^2 * d$w)),
           loso_rmse = c(constant = sqrt(mean(err$constant^2)), linear = sqrt(mean(err$linear^2)), step = sqrt(mean(err$step^2))),
           loso_errors = err)
    }
    trend <- list(share = trend_cmp("share"), margin = trend_cmp("home_margin"),
                  seasons_used = tq$season, note = "2020-21 (limited crowds) and 2026-27 (in progress) left out; seasons not in the study set are gaps")
    # question 4: the production forecast with a different home term (in-sample, one partial season)
    led <- fromJSON(LEDGER_PATH, simplifyVector = TRUE)
    lr <- led$rows; lr <- lr[lr$kind == "genuine" & !is.na(lr$home_won), ]
    m <- match(as.character(lr$game_id), gc$game_id)
    lr$y <- as.numeric(lr$home_won)
    hs <- seq(0, 3, by = 0.1)
    PP <- ha_home_curve(lr$home_win_probability, hs, ha_read_constant(CONFIG_R, "HCA_POINTS"),
                        ha_read_constant(CONFIG_R, "MARGIN_SIGMA"))
    BB <- (PP - lr$y)^2
    curve <- list()
    for (bt in c("game", "date")) {
      set.seed(SEED)
      bs <- ha_boot_means(BB, if (bt == "game") seq_len(nrow(lr)) else as.character(lr$game_date), N_BOOT)
      ref <- bs[, "H2.4"]
      curve[[bt]] <- data.frame(bootstrap = bt, home_points = hs, brier = colMeans(BB),
                                brier_lo = apply(bs, 2, ha_q95)[1, ], brier_hi = apply(bs, 2, ha_q95)[2, ],
                                diff_vs_2_40 = colMeans(BB) - mean(BB[, "H2.4"]),
                                diff_lo = apply(bs - ref, 2, ha_q95)[1, ], diff_hi = apply(bs - ref, 2, ha_q95)[2, ], row.names = NULL)
    }
    best <- hs[which.min(colMeans(BB))]
    set.seed(SEED)
    best_boot <- replicate(N_BOOT, { i <- sample.int(nrow(lr), nrow(lr), TRUE); hs[which.min(colMeans(BB[i, , drop = FALSE]))] })
    dts <- unique(lr$game_date)
    best_boot_date <- replicate(N_BOOT, { dd <- sample(dts, length(dts), TRUE)
      i <- unlist(lapply(dd, function(x) which(lr$game_date == x))); hs[which.min(colMeans(BB[i, , drop = FALSE]))] })
    prod <- list(label = "in-sample, one partial season, approximate (per-team sd terms ignored)",
                 rows = nrow(lr), matched_to_play_by_play = sum(!is.na(m)),
                 results_agree = sum(lr$y[!is.na(m)] == gc$home_win[m[!is.na(m)]]),
                 home_wins = sum(lr$y), first_date = min(lr$game_date), last_date = max(lr$game_date), dates = length(dts),
                 ledger_md5 = unname(tools::md5sum(LEDGER_PATH)), ledger_generated_at = led$generated_at,
                 mean_logged_probability = mean(lr$home_win_probability),
                 curve = rbind(curve$game, curve$date), lowest_brier_home_points = best,
                 lowest_brier_home_points_ci_game = ha_q95(best_boot), lowest_brier_home_points_ci_date = ha_q95(best_boot_date))
    # 2026-27 variants beside production on the ledger's games
    ok <- !is.na(m)
    Pl <- cbind(production = lr$home_win_probability[ok], Pc[m[ok], , drop = FALSE])
    prod$variants_on_ledger_games <- score_block(Pl, lr$y[ok], lr$game_date[ok], "in_progress_2026_27_ledger_genuine", refs = c("production", "a"))
    write.csv(cbind(gc[, c("season", "game_id", "game_date", "season_type", "home", "away", "home_points", "away_points",
                           "home_win", "n_home", "n_away")], round(Pc, 5),
                    production_ledger = lr$home_win_probability[match(gc$game_id, as.character(lr$game_id))]),
              file.path(OUT, "home_advantage_2026_27_in_progress_games.csv"), row.names = FALSE)
    write.csv(q1, file.path(OUT, "home_advantage_by_season.csv"), row.names = FALSE)
    res$in_progress <- list(season = CURRENT, through = format(max(gc$game_date)), games = nrow(gc), note = "shown only; never fitted",
                            scores = sc$scores, paired_differences = sc$diffs, too_few = sc$too_few)
    res$question1 <- list(by_season = q1, box_cache_second_source = box_q1, season_2019_20 = bubble, trend_or_step = trend)
    res$question4 <- prod
  }
  saveRDS(list(g = g, P = vp$P, H = vp$H), file.path(OWN, if (dry) "dry_objects.rds" else "holdout_objects.rds"))
  res$runtime_secs <- as.numeric(difftime(Sys.time(), t_start, units = "secs"))
  wj(res, HOLD_JSON)
  message(if (dry) "dry run done" else "holdout scored once")
}
