# ==============================================================================
# tools/home_advantage_study.R -- MLB-Analytics#307. Research only.
#
# Home advantage by season and the size of the forecast's home term. Rules:
# docs/research/home_advantage_study_rules.md (committed before this script).
#
# Stages (HA307_STAGE):
#   fit      reads fit seasons (2012-2019, 2021-2023) and 2020 only; writes the
#            fit section. Never opens a holdout season's file.
#   holdout  reads every season, recomputes the fit section and stops unless it
#            matches the committed fit section exactly, then adds the holdout
#            section (scored once).
# HA307_N_BOOT shrinks every resample count for a smoke run.
#
# Inputs (git-ignored, see tools/home_advantage_fetch_schedules.R):
#   cache/home_advantage/raw/schedule_<S>.json  2012-2023, 2025
#   cache/ingest/mlb_schedule_<S>.rds           2024, 2026
# Outputs: docs/research/home_advantage_study_results.json; the per-game table is not
#   committed: cache/home_advantage/home_advantage_study_games.csv (stage games rebuilds it)
# Usage (repo root): Rscript --vanilla tools/home_advantage_study.R
# ==============================================================================
suppressPackageStartupMessages(library(jsonlite))
if (!file.exists("config.R")) stop("run from the repo root")
source("tools/home_advantage_helpers.R")

ISSUE <- 307L
STAGE <- Sys.getenv("HA307_STAGE", "fit")
if (!STAGE %in% c("fit", "holdout", "games")) stop("HA307_STAGE must be fit, holdout or games")
NB_ENV <- suppressWarnings(as.integer(Sys.getenv("HA307_N_BOOT", "")))
N_DESC <- if (is.na(NB_ENV)) 1000L else NB_ENV
N_PRED <- if (is.na(NB_ENV)) 2000L else NB_ENV
FIT <- HA_FIT_SEASONS
HOLD <- HA_HOLDOUT_SEASONS
TUNE <- HA_TUNE_SEASONS
H_GRID <- HA_HALFLIFE_GRID
N_GRID <- HA_SPLIT_HALF_N_GRID
INGEST_SEASONS <- HA_INGEST_SEASONS
OUT_JSON <- "docs/research/home_advantage_study_results.json"
OUT_CSV <- "cache/home_advantage/home_advantage_study_games.csv"   # git-ignored; never committed
r4 <- function(x) round(x, 4)

# ---- Part 1: production's home term (values read from config.R) -----------------
cfg <- new.env()
sys.source("config.R", envir = cfg)
HFA <- cfg$MLB_ELO_HOME_FIELD_ADVANTAGE
TRAVEL <- cfg$MLB_ELO_TRAVEL_PENALTY_COEFFICIENT
if (!is.numeric(HFA) || !is.numeric(TRAVEL)) stop("production constants not found in config.R")
P0 <- ha_elo_p0(HFA, TRAVEL)
part1 <- list(file = "config.R", constant = "MLB_ELO_HOME_FIELD_ADVANTAGE", hfa_elo_points = HFA,
              travel_constant = "MLB_ELO_TRAVEL_PENALTY_COEFFICIENT", travel_coef = TRAVEL,
              travel_points = r4(-TRAVEL * 500^(1 / 3)),
              total_home_points = r4(HFA - TRAVEL * 500^(1 / 3)),
              p0_hfa_only = r4(1 / (1 + 10^(-HFA / 400))), p0_with_travel = r4(P0),
              enters = "mlb_elo_engine.R simulate_elo_walkforward(): adj_home_elo <- base_home_elo + params$hfa + home_rest_adj + home_pitcher_adj; road side gets the travel term")

# ---- Load ----------------------------------------------------------------------------
load_season <- function(s) {
  if (s %in% INGEST_SEASONS) {
    f <- sprintf("cache/ingest/mlb_schedule_%d.rds", s)
    if (!file.exists(f)) stop("missing ", f)
    return(ha_from_ingest(readRDS(f), s))
  }
  f <- sprintf("cache/home_advantage/raw/schedule_%d.json", s)
  if (!file.exists(f)) stop("missing ", f, "; run tools/home_advantage_fetch_schedules.R")
  ha_parse_api_schedule(jsonlite::fromJSON(f, simplifyVector = FALSE), s)
}
SEASONS <- if (STAGE == "fit") sort(c(FIT, 2020L)) else sort(c(FIT, 2020L, HOLD))
raw <- do.call(rbind, lapply(SEASONS, load_season))

audit <- list(); kept <- list(); post <- list(); named_ties <- list()
for (s in SEASONS) {
  r <- raw[raw$season == s, ]
  cl <- ha_clean(r)
  gm <- cl$games
  for (f in c("home_id", "away_id", "venue_id", "official_date", "home_series_number"))
    if (anyNA(gm[[f]])) stop(sprintf("season %d: %d missing %s", s, sum(is.na(gm[[f]])), f))
  if (any(gm$home_id == gm$away_id)) stop("home equals away in ", s)
  audit[[as.character(s)]] <- list(
    source = unique(r$source), rows_listed = nrow(r), regular_rows = sum(r$game_type == "R"),
    games_kept = nrow(gm), duplicate_listings_dropped = nrow(cl$duplicates),
    ties_dropped = nrow(cl$ties),
    not_final_status = as.list(cl$not_final_status),
    postseason_games = length(unique(cl$postseason$game_pk)),
    doubleheader_games = sum(gm$double_header %in% c("Y", "S")),
    scheduled_7_inning = sum(gm$scheduled_innings == 7, na.rm = TRUE),
    reverse_home_away = sum(gm$reverse_home_away),
    linescore_known = sum(!is.na(gm$innings_played)),
    extra_inning_games = sum(gm$innings_played > 9, na.rm = TRUE))
  if (nrow(cl$ties)) named_ties[[as.character(s)]] <- cl$ties[, c("game_pk", "official_date", "away_name", "home_name", "away_score", "home_score")]
  kept[[as.character(s)]] <- gm
  post[[as.character(s)]] <- cl$postseason[!duplicated(cl$postseason$game_pk), ]
}
G <- do.call(rbind, kept); rownames(G) <- NULL
G <- ha_flag_venues(G)
G$date <- as.integer(as.Date(G$official_date))
G$series_api <- paste(G$season, G$home_id, G$home_series_number)
G$series_contig <- paste0("c", ha_series_contig(G))
G$team_season <- paste(G$season, G$home_id)
G$diff <- G$home_score - G$away_score
G$diff8 <- G$home_runs8 - G$away_runs8

# series check: blocks of one rule that split into several blocks of the other
sp <- function(a, b) sum(tapply(b, a, function(v) length(unique(v))) > 1)
series_check <- list(api_series = length(unique(G$series_api)), contig_series = length(unique(G$series_contig)),
                     api_split_by_contig = sp(G$series_api, G$series_contig),
                     contig_split_by_api = sp(G$series_contig, G$series_api))
if (any(tapply(G$season, G$series_api, function(v) length(unique(v))) > 1)) stop("series spans seasons")

afp <- G[G$away_from_park, c("season", "official_date", "away_name", "home_name", "venue_name")]
afp_by_venue <- aggregate(list(games = rep(1L, nrow(afp))), list(season = afp$season, venue = afp$venue_name), sum)
afp_by_venue <- afp_by_venue[order(afp_by_venue$season, afp_by_venue$venue), ]
reloc <- unique(G[G$relocated, c("season", "home_name", "venue_name")][!G$away_from_park[G$relocated], ])
reloc <- reloc[order(reloc$season, reloc$home_name), ]

# ---- Part 2 helpers ----------------------------------------------------------------
share_block <- function(g, seed) {
  set.seed(seed)
  ci_g <- ha_boot_ratio(g$home_won, rep(1, nrow(g)), seq_len(nrow(g)), N_DESC)
  ci_s <- ha_boot_ratio(g$home_won, rep(1, nrow(g)), g$series_api, N_DESC)
  ci_t <- ha_boot_ratio(g$home_won, rep(1, nrow(g)), g$team_season, N_DESC)
  list(games = nrow(g), home_wins = sum(g$home_won), share = r4(mean(g$home_won)),
       ci_game = r4(ci_g), ci_series = r4(ci_s), ci_team_season = r4(ci_t))
}
season_row <- function(g, seed) {
  b <- share_block(g, seed)
  hw <- g[g$home_won == 1 & !is.na(g$bottom9_played), ]
  c(b, list(series = length(unique(g$series_api)),
            mean_home_runs = r4(mean(g$home_score)), mean_road_runs = r4(mean(g$away_score)),
            mean_diff_final = r4(mean(g$diff)),
            diff8_games = sum(!is.na(g$diff8)),
            mean_diff_after8 = if (any(!is.na(g$diff8))) r4(mean(g$diff8, na.rm = TRUE)) else NA,
            home_wins_no_bottom9 = if (nrow(hw)) sum(!hw$bottom9_played) else NA,
            home_wins_linescore_known = nrow(hw)))
}
trend <- function(g, seed) {
  set.seed(seed)
  x <- g$season; y <- g$home_won
  list(seasons = sort(unique(x)), games = nrow(g), slope_pts_per_season = r4(100 * ha_slope(x, y)),
       ci_game = r4(100 * ha_boot_slope(x, y, seq_len(nrow(g)), N_DESC)),
       ci_series = r4(100 * ha_boot_slope(x, y, g$series_api, N_DESC)),
       ci_team_season = r4(100 * ha_boot_slope(x, y, g$team_season, N_DESC)))
}
contrast <- function(g, in_a, label, seed) {
  set.seed(seed)
  grp <- in_a
  d <- mean(g$home_won[grp]) - mean(g$home_won[!grp])
  list(label = label, games_a = sum(grp), wins_a = sum(g$home_won[grp]), share_a = r4(mean(g$home_won[grp])),
       games_b = sum(!grp), wins_b = sum(g$home_won[!grp]), share_b = r4(mean(g$home_won[!grp])),
       diff_pts = r4(100 * d),
       ci_game = r4(100 * ha_boot_diff(g$home_won, grp, seq_len(nrow(g)), N_DESC)),
       ci_series = r4(100 * ha_boot_diff(g$home_won, grp, g$series_api, N_DESC)),
       ci_team_season = r4(100 * ha_boot_diff(g$home_won, grp, g$team_season, N_DESC)))
}
dispersion <- function(g) {
  tab <- table(g$season, g$home_won)
  ct <- suppressWarnings(stats::chisq.test(tab))
  sh <- tapply(g$home_won, g$season, mean); n <- tapply(g$home_won, g$season, length)
  pbar <- mean(g$home_won)
  list(seasons = as.integer(names(sh)), chisq = r4(unname(ct$statistic)), df = unname(ct$parameter),
       p_value = r4(ct$p.value), observed_var_pts2 = r4(1e4 * stats::var(sh)),
       chance_var_pts2 = r4(1e4 * mean(pbar * (1 - pbar) / n)),
       between_season_sd_pts = r4(100 * sqrt(max(0, stats::var(sh) - mean(pbar * (1 - pbar) / n)))))
}

# ---- Part 3 helpers -------------------------------------------------------------------
team_games <- function(g) {
  h <- data.frame(unit = paste(g$season, g$home_id), season = g$season, team = g$home_id, ord = g$game_start,
                  pk = g$game_pk, at_home = TRUE, won = g$home_won, stringsAsFactors = FALSE)
  a <- data.frame(unit = paste(g$season, g$away_id), season = g$season, team = g$away_id, ord = g$game_start,
                  pk = g$game_pk, at_home = FALSE, won = 1L - g$home_won, stringsAsFactors = FALSE)
  x <- rbind(h, a)
  x[order(x$unit, x$ord, x$pk, method = "radix"), ]
}
reliability <- function(g, seed) {
  tg <- team_games(g)
  grid <- lapply(N_GRID, function(n) {
    hv <- ha_half_values(tg, n)
    if (nrow(hv) < 30) return(list(n_per_half = n, units = nrow(hv), r = NA))
    r <- stats::cor(hv$A, hv$B)
    set.seed(seed + n)
    bs <- replicate(N_DESC, { i <- sample.int(nrow(hv), nrow(hv), TRUE); suppressWarnings(stats::cor(hv$A[i], hv$B[i])) })
    ci <- if (sum(is.finite(bs)) >= 10) unname(stats::quantile(bs, c(0.025, 0.975), na.rm = TRUE)) else c(NA, NA)
    list(n_per_half = n, units = nrow(hv), r = r4(r), ci = r4(ci), spearman_brown = r4(ha_sb(r)))
  })
  # variance split on full seasons
  u <- split(tg, tg$unit)
  H <- vapply(u, function(d) mean(d$won[d$at_home]) - mean(d$won[!d$at_home]), numeric(1))
  ch <- vapply(u, function(d) { nh <- sum(d$at_home); na <- sum(!d$at_home); p <- mean(d$won)
    p * (1 - p) / nh + p * (1 - p) / na }, numeric(1))
  vs <- list(team_seasons = length(H), mean_H_pts = r4(100 * mean(H)), observed_var_pts2 = r4(1e4 * stats::var(H)),
             chance_var_pts2 = r4(1e4 * mean(ch)),
             true_share_of_var = r4(max(0, stats::var(H) - mean(ch)) / stats::var(H)),
             true_sd_pts = r4(100 * sqrt(max(0, stats::var(H) - mean(ch)))))
  # second derivation: first n home and road games vs the rest of the season
  rest <- lapply(c(20, 40), function(n) {
    v <- t(vapply(u, function(d) {
      hh <- d$won[d$at_home]; aa <- d$won[!d$at_home]
      if (length(hh) < 2 * n || length(aa) < 2 * n) return(c(NA, NA))
      c(mean(hh[1:n]) - mean(aa[1:n]), mean(hh[-(1:n)]) - mean(aa[-(1:n)]))
    }, numeric(2)))
    v <- v[stats::complete.cases(v), , drop = FALSE]
    list(first_n = n, units = nrow(v), r = if (nrow(v) >= 30) r4(stats::cor(v[, 1], v[, 2])) else NA)
  })
  # persistence: same franchise, season s vs next season present
  hs <- data.frame(season = as.integer(sub(" .*", "", names(H))), team = sub(".* ", "", names(H)), H = H)
  seasons <- sort(unique(hs$season))
  nxt <- setNames(c(seasons[-1], NA), seasons)
  hs$next_season <- nxt[as.character(hs$season)]
  m <- merge(hs, hs, by.x = c("team", "next_season"), by.y = c("team", "season"))
  pers <- list(pairs = nrow(m), r = if (nrow(m) >= 30) r4(stats::cor(m$H.x, m$H.y)) else NA)
  rr <- vapply(grid, function(z) if (is.na(z$r)) NA_real_ else z$r, numeric(1))
  maxr <- suppressWarnings(max(rr, na.rm = TRUE))
  verdict <- if (is.finite(maxr) && maxr >= 0.7) "rank" else if (is.finite(maxr) && maxr >= 0.5) "early read" else "do not rank"
  list(grid = grid, variance_split = vs, first_n_vs_rest = rest, persistence = pers,
       max_r = r4(maxr), verdict = verdict)
}

# ---- Fit section ----------------------------------------------------------------------
fit_section <- function() {
  M <- G[G$season %in% FIT & !G$away_from_park, ]
  M20 <- G[G$season %in% c(FIT, 2020L) & !G$away_from_park, ]
  by_season <- lapply(sort(c(FIT, 2020L)), function(s) c(list(season = s), season_row(G[G$season == s & !G$away_from_park, ], ISSUE + s)))
  sens <- list(
    with_2020 = share_block(M20, ISSUE + 1),
    including_away_from_park = share_block(G[G$season %in% FIT, ], ISSUE + 2),
    excluding_relocated = share_block(M[!M$relocated, ], ISSUE + 3),
    excluding_scheduled_7_inning = share_block(M[!(M$scheduled_innings %in% 7L), ], ISSUE + 4),
    trend_with_2020 = trend(M20, ISSUE + 5))
  tune_g <- ha_tune_input(M, TUNE, HOLD)
  tn <- ha_tune_halflife(tune_g, TUNE, H_GRID)
  list(seasons = FIT, pooled = share_block(M, ISSUE), by_season = by_season,
       trend = trend(M, ISSUE + 10), dispersion = dispersion(M), sensitivity = sens,
       reliability = reliability(M, ISSUE + 100),
       part4_fit = list(C0_p0 = r4(P0), C1_fit_share = r4(mean(M$home_won)), C1_games = nrow(M),
                        tune_seasons = TUNE, halflife_grid = as.character(H_GRID),
                        halflife_chosen = as.character(tn$h), tune_brier = as.list(r4(tn$brier * 1e4) / 1e4)))
}

common <- list(
  settings = list(issue = ISSUE, seed = ISSUE, stage = STAGE, skill = "stat-study v1.2",
                  n_boot_descriptive = N_DESC, n_boot_predictive = N_PRED,
                  fit_seasons = FIT, holdout_seasons = HOLD, dropped_from_fit = 2020L,
                  rules = "docs/research/home_advantage_study_rules.md"),
  part1 = part1)

# ---- Games stage: rebuild the per-game table only (no fitting, no scoring) ---------
# The table is kept out of the repo (owner, 2026-12-19). This rebuilds it from the
# cache with the forecast columns the holdout stage wrote: C0 production's share, C1 the
# fit-season share, C2 the previous season's share, C3 the running figure at the
# committed half-life. Nothing is scored and the results JSON is not touched.
if (STAGE == "games") {
  committed <- jsonlite::fromJSON(OUT_JSON, simplifyVector = FALSE)
  if (!identical(committed$settings$stage, "holdout")) stop("the committed results are not from the holdout stage")
  FM <- G[G$season %in% FIT & !G$away_from_park, ]
  HG <- G[G$season %in% HOLD & !G$away_from_park, ]
  HG <- HG[order(HG$date, HG$game_start, HG$game_pk, method = "radix"), ]
  prev_share <- function(s) mean(G$home_won[G$season == s - 1L & !G$away_from_park])
  C1 <- mean(FM$home_won)
  H_CH <- as.numeric(committed$fit$part4_fit$halflife_chosen)
  HG$p_C0 <- P0
  HG$p_C1 <- C1
  HG$p_C2 <- vapply(HG$season, prev_share, numeric(1))
  HG$p_C3 <- ha_ewma_path(HG$date, HG$home_won, H_CH, C1)
  GG <- merge(G, HG[, c("game_pk", "p_C0", "p_C1", "p_C2", "p_C3")], by = "game_pk", all.x = TRUE)
  GG <- GG[order(GG$game_start, GG$game_pk, method = "radix"), ]
  dir.create(dirname(OUT_CSV), recursive = TRUE, showWarnings = FALSE)
  utils::write.csv(GG[, c("game_pk", "season", "official_date", "home_name", "away_name", "home_score", "away_score",
                          "home_won", "venue_name", "away_from_park", "relocated", "double_header", "scheduled_innings",
                          "innings_played", "diff8", "series_api", "series_contig", "source",
                          "p_C0", "p_C1", "p_C2", "p_C3")],
                   OUT_CSV, row.names = FALSE)
  ties_csv <- file.path(dirname(OUT_CSV), "home_advantage_study_ties.csv")
  utils::write.csv(do.call(rbind, named_ties), ties_csv, row.names = FALSE)
  cat("[INFO] per-game table rebuilt at", OUT_CSV, "and tied games at", ties_csv, "(not committed)\n")
  quit(save = "no", status = 0)
}

FIT_SEC <- fit_section()
ser <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, digits = 4, na = "null"))

if (STAGE == "fit") {
  fit_audit <- list(per_season = audit, ties = lapply(named_ties, nrow), series_check = series_check,
                    away_from_park = afp_by_venue, relocated = reloc)
  out <- c(common, list(audit = fit_audit, fit = FIT_SEC))
  # never overwrite committed holdout results: a fit run then writes to the ignored cache
  fit_json <- ha_fit_output_path(OUT_JSON)
  dir.create(dirname(fit_json), recursive = TRUE, showWarnings = FALSE)
  writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), fit_json)
  cat("[INFO] fit-stage results written to", fit_json, "\n")
  utils::write.csv(G[, c("game_pk", "season", "official_date", "home_name", "away_name", "home_score", "away_score",
                         "home_won", "venue_name", "away_from_park", "relocated", "double_header", "scheduled_innings",
                         "innings_played", "diff8", "series_api", "series_contig", "source")],
                   OUT_CSV, row.names = FALSE)
  cat("[INFO] fit stage written\n")
  quit(save = "no", status = 0)
}

# ---- Holdout stage ------------------------------------------------------------------------
committed <- jsonlite::fromJSON(OUT_JSON, simplifyVector = FALSE)
# scored once: refuse if the committed results already hold a holdout stage
if (identical(committed$settings$stage, "holdout") || !is.null(committed$part4))
  stop("the committed results already hold the holdout stage; refusing to score the holdout again")
if (!identical(committed$settings$stage, "fit") && is.null(committed$fit)) stop("no committed fit section")
if (!identical(ser(committed$fit), ser(jsonlite::fromJSON(ser(FIT_SEC), simplifyVector = FALSE))))
  stop("recomputed fit section differs from the committed one; not scoring the holdout")
cat("[INFO] fit section reproduced exactly\n")

ALLX <- G[G$season != 2020L & !G$away_from_park, ]
HG <- G[G$season %in% HOLD & !G$away_from_park, ]
FM <- G[G$season %in% FIT & !G$away_from_park, ]

hold_desc <- list(
  by_season = lapply(HOLD, function(s) c(list(season = s), season_row(G[G$season == s & !G$away_from_park, ], ISSUE + s))),
  pooled = share_block(HG, ISSUE + 20),
  fit_vs_holdout = contrast(rbind(FM, HG), c(rep(TRUE, nrow(FM)), rep(FALSE, nrow(HG))), "fit seasons minus holdout seasons", ISSUE + 21),
  trend_all = trend(ALLX, ISSUE + 22),
  trend_all_with_2020 = trend(G[!G$away_from_park, ], ISSUE + 23),
  break_runner_rule = contrast(ALLX, ALLX$season <= 2019, "2012-2019 minus 2021-2026", ISSUE + 24),
  break_pitch_clock = {
    z <- ALLX[ALLX$season >= 2021, ]
    contrast(z, z$season <= 2022, "2021-2022 minus 2023-2026", ISSUE + 25) },
  dispersion_all = dispersion(ALLX),
  sensitivity = list(including_away_from_park = share_block(G[G$season %in% HOLD, ], ISSUE + 26),
                     excluding_relocated = share_block(HG[!HG$relocated, ], ISSUE + 27)),
  reliability_all = reliability(ALLX, ISSUE + 200))

# Part 4 scores (scored once)
HG <- HG[order(HG$date, HG$game_start, HG$game_pk, method = "radix"), ]
prev_share <- function(s) mean(G$home_won[G$season == s - 1L & !G$away_from_park])
C1 <- mean(FM$home_won)
H_CH <- as.numeric(FIT_SEC$part4_fit$halflife_chosen)
HG$p_C0 <- P0
HG$p_C1 <- C1
HG$p_C2 <- vapply(HG$season, prev_share, numeric(1))
HG$p_C3 <- ha_ewma_path(HG$date, HG$home_won, H_CH, C1)
score <- function(col, seed) {
  y <- HG$home_won
  db <- ha_brier(HG[[col]], y) - ha_brier(HG$p_C0, y)
  dl <- ha_logloss(HG[[col]], y) - ha_logloss(HG$p_C0, y)
  one <- rep(1, length(y))
  set.seed(seed)
  cis <- list(game = ha_boot_ratio(db, one, seq_along(y), N_PRED),
              series = ha_boot_ratio(db, one, HG$series_api, N_PRED),
              team_season = ha_boot_ratio(db, one, HG$team_season, N_PRED))
  set.seed(seed + 1)
  cil <- ha_boot_ratio(dl, one, HG$series_api, N_PRED)
  lo <- vapply(cis, `[`, numeric(1), 1); hi <- vapply(cis, `[`, numeric(1), 2)
  verdict <- if (all(hi < 0)) "closer than production" else if (all(lo > 0)) "further than production" else "cannot be told apart"
  list(mean_forecast = r4(mean(HG[[col]])), brier = r4(mean(ha_brier(HG[[col]], y))) ,
       brier_x1e4 = round(1e4 * mean(ha_brier(HG[[col]], y)), 2),
       logloss = r4(mean(ha_logloss(HG[[col]], y))),
       diff_brier_x1e4 = round(1e4 * mean(db), 2),
       ci_game_x1e4 = round(1e4 * cis$game, 2), ci_series_x1e4 = round(1e4 * cis$series, 2),
       ci_team_season_x1e4 = round(1e4 * cis$team_season, 2),
       diff_logloss_x1e4 = round(1e4 * mean(dl), 2), ci_logloss_series_x1e4 = round(1e4 * cil, 2),
       verdict = verdict)
}
part4 <- list(games = nrow(HG), home_wins = sum(HG$home_won), observed_share = r4(mean(HG$home_won)),
              C2_values = as.list(setNames(r4(vapply(HOLD, prev_share, numeric(1))), HOLD)),
              halflife = FIT_SEC$part4_fit$halflife_chosen,
              C0 = score("p_C0", ISSUE + 40), C1 = score("p_C1", ISSUE + 41),
              C2 = score("p_C2", ISSUE + 42), C3 = score("p_C3", ISSUE + 43))

# Part 5: production's ledger (2026, backtest rows). Read the plain way.
led <- jsonlite::fromJSON("web/public/data/forecast_ledger.json")
lr <- led$rows
lr$game_pk <- as.integer(lr$game_id)
lr <- lr[lr$game_pk %in% G$game_pk[G$season == 2026L & !G$away_from_park], ]
part5 <- list(rows = nrow(lr), kinds = as.list(table(lr$kind)),
              mean_forecast = r4(mean(lr$home_win_probability)), observed_share = r4(mean(as.numeric(lr$home_won))),
              brier = r4(mean(ha_brier(lr$home_win_probability, as.numeric(lr$home_won)))),
              label = "backtest; engine settings shipped after SB-8c, so in-sample for those settings; not logged before the games")

# SB-8d figures, quoted from its committed results (not re-run here)
sb <- jsonlite::fromJSON("docs/research/model_upgrade_sb8d_results.json", simplifyVector = FALSE)
dl <- sb$scopes$`pooled/regular`$deltas
pick <- function(k) { v <- dl[[k]]; if (is.null(v)) NULL else lapply(v, function(z) round(1e4 * z, 1)) }
sb8d <- list(test_seasons = unlist(sb$test_seasons),
             games = sb$scopes$`pooled/regular`$metrics$production$n,
             hfa20_vs_testA_x1e4 = pick("t1a_hfa20|vs_test_A"),
             prior_vs_testA_x1e4 = pick("t1b_hfa_prior|vs_test_A"),
             prior_inseason_vs_testA_x1e4 = pick("t1bu_hfa_prior_inseason|vs_test_A"),
             season_estimates = lapply(sb$fitted$hfa_season_estimates, function(z) round(z, 1)),
             lambda_by_fold = lapply(sb$fitted$t1b, function(z) z$lambda),
             n0_by_fold = lapply(sb$fitted$t1bu, function(z) z$n0 %||% "off"))

full_audit <- list(per_season = audit, ties = lapply(named_ties, nrow), series_check = series_check,
                   away_from_park = afp_by_venue, relocated = reloc,
                   postseason_games = sum(vapply(post, nrow, integer(1))))
out <- c(common, list(audit = full_audit, fit = FIT_SEC, holdout = hold_desc, part4 = part4,
                      part5 = part5, sb8d = sb8d))
out$settings$stage <- "holdout"
writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), OUT_JSON)
HG_out <- HG[, c("game_pk", "p_C0", "p_C1", "p_C2", "p_C3")]
GG <- merge(G, HG_out, by = "game_pk", all.x = TRUE)
GG <- GG[order(GG$game_start, GG$game_pk, method = "radix"), ]
utils::write.csv(GG[, c("game_pk", "season", "official_date", "home_name", "away_name", "home_score", "away_score",
                        "home_won", "venue_name", "away_from_park", "relocated", "double_header", "scheduled_innings",
                        "innings_played", "diff8", "series_api", "series_contig", "source",
                        "p_C0", "p_C1", "p_C2", "p_C3")],
                 OUT_CSV, row.names = FALSE)
cat("[INFO] holdout stage written (scored once)\n")
