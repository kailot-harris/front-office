# ==============================================================================
# tools/home_advantage_study.R
# Study: NFL home advantage by season and the size of the forecast's home term
# (NFL_analytics#439). Research only: nothing in the pipeline or site reads its output.
#
# Rules: docs/research/home_advantage_rules.md (committed before any forecast was scored).
#
# Phases (env HA_PHASE):
#   rules   - data checks and counts only; writes docs/research/home_advantage_rules.json
#   fit     - walk-forward scores on fit seasons 2005-2015, tunes W and lambda on 2003-2015,
#             writes docs/research/home_advantage_frozen.json and _fit.json
#   holdout - needs the frozen file committed; forecasts the holdout ONCE (per-game CSV),
#             then parts 2, 3, 4 and 5; writes docs/research/home_advantage_study_results.json
#
# Env: HA_CACHE_DIR (folder holding schedules_cache.rds; default config.R's CACHE_DIR),
#      HA_N_BOOT (resamples for descriptive intervals, default 1000; predictive use 2x),
#      HA_OUT_DIR (output folder; tests only).
# Run from the repo root: Rscript tools/home_advantage_study.R
# ==============================================================================

resolve_root <- function() {
  env <- Sys.getenv("NFL_PROJECT_DIR", "")
  if (nzchar(env) && file.exists(file.path(env, "config.R"))) return(env)
  fa <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  if (length(fa)) {
    d <- normalizePath(file.path(dirname(sub("^--file=", "", fa[1])), ".."), winslash = "/")
    if (file.exists(file.path(d, "config.R"))) return(d)
  }
  if (file.exists("config.R")) return(getwd())
  stop("cannot find the repo root (config.R)")
}
setwd(resolve_root())
suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})
source("config.R")
source(file.path("tools", "elo_model.R"))
source(file.path("tools", "home_advantage_helpers.R"))
source(file.path("tools", "home_advantage_core.R"))

ISSUE <- 439L
SEED <- ISSUE
PHASE <- Sys.getenv("HA_PHASE", "holdout")
N_BOOT <- as.integer(Sys.getenv("HA_N_BOOT", "1000"))
N_BOOT_PRED <- 2L * N_BOOT
FIRST_SEASON <- MODERN_ERA_START_SEASON            # 2002
FIT_SEASONS <- 2002:2015
SCORED_FIT <- 2005:2015
TUNE_FIRST <- 2003L
HOLDOUT <- 2016:2025
SHOWN <- CURRENT_SEASON                            # 2026, never fitted
W_GRID <- c(1L, 2L, 3L, 5L, 8L)
LAMBDA_GRID <- c(0.0005, 0.001, 0.002, 0.005, 0.01, 0.02)
SIGMA <- NFL_MARGIN_SIGMA
H_REF <- NFL_HCA
OUT <- Sys.getenv("HA_OUT_DIR", file.path("docs", "research"))  # override only for tests
F_RULES <- file.path(OUT, "home_advantage_rules.json")
F_FROZEN <- file.path(OUT, "home_advantage_frozen.json")
F_FIT <- file.path(OUT, "home_advantage_fit.json")
F_GAMES <- file.path(OUT, "home_advantage_study_games.csv")
F_RESULTS <- file.path(OUT, "home_advantage_study_results.json")
LEDGER <- file.path("web", "public", "data", "forecast_ledger.json")

write_json_out <- function(x, path) {
  write_lines_atomic(toJSON(x, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE), path)
}
git_head <- function() tryCatch(system2("git", c("rev-parse", "HEAD"), stdout = TRUE),
                                error = function(e) NA_character_)

# ---- Load and check -------------------------------------------------------------------
cache_dir <- Sys.getenv("HA_CACHE_DIR", CACHE_DIR)
sched_path <- file.path(cache_dir, "schedules_cache.rds")
if (!file.exists(sched_path)) stop("schedules cache not found; set HA_CACHE_DIR")
sch_raw <- readRDS(sched_path)
max_season <- if (PHASE == "fit" || PHASE == "rules") max(FIT_SEASONS) else SHOWN
g <- ha_prepare_games(sch_raw, FIRST_SEASON, max_season)
if (any(is.na(g$stadium_id))) stop("completed games with no stadium_id")

# Played elsewhere: listed as home, but not at the home team's most-used stadium that season.
home_rows <- g[!g$neutral, c("home_team_season", "stadium_id")]
modal <- tapply(home_rows$stadium_id, home_rows$home_team_season,
                function(v) names(sort(table(v), decreasing = TRUE))[1])
g$home_stadium <- unname(modal[g$home_team_season])
g$elsewhere <- unname(!g$neutral & g$stadium_id != g$home_stadium)
g$neutral_any <- g$neutral | g$elsewhere
g$main <- g$regular & !g$neutral_any                 # main analysis set

season_counts <- g |>
  group_by(season) |>
  summarise(games = n(), postseason = sum(!regular), regular = sum(regular),
            neutral_listed = sum(neutral), played_elsewhere = sum(elsewhere),
            main_games = sum(main), ties = sum(tie), .groups = "drop")
neutral_list <- g[g$neutral_any, c("game_id", "season", "game_type", "home_team", "away_team",
                                   "stadium", "neutral", "elsewhere")]
neutral_list[] <- lapply(neutral_list, function(v) unname(as.vector(v)))
season_counts <- as.data.frame(season_counts)

if (PHASE == "rules") {
  write_json_out(list(
    issue = ISSUE, phase = "rules", source_commit = git_head(),
    note = "Counts only. No margin, win share or forecast score is computed in this phase.",
    settings = list(fit_seasons = FIT_SEASONS, scored_fit = SCORED_FIT, holdout = HOLDOUT,
                    shown = SHOWN, w_grid = W_GRID, lambda_grid = LAMBDA_GRID, sigma = SIGMA,
                    h_ref = H_REF, n_boot = N_BOOT, n_boot_pred = N_BOOT_PRED, seed = SEED),
    counts_fit_seasons = season_counts,
    neutral_and_elsewhere_fit_seasons = neutral_list
  ), F_RULES)
  message("rules phase written: ", F_RULES)
  quit(save = "no", status = 0)
}

# ---- Strength (production Elo) and home terms: tools/home_advantage_core.R -------------
CFG <- ha_core_cfg(elo_k = ELO_K_FACTOR, pts_per_margin = ELO_POINTS_PER_MARGIN_PT, sigma = SIGMA,
                   h_ref = H_REF, w_grid = W_GRID, lambda_grid = LAMBDA_GRID,
                   first_season = FIRST_SEASON, fit_last = max(FIT_SEASONS),
                   scored_fit = SCORED_FIT, tune_first = TUNE_FIRST)
forecast_all <- function(g, ...) ha_forecast_all(g, CFG)

summ_set <- function(df, variants, set_rows, label) {
  n <- length(set_rows)
  res <- list(label = label, games = n, ties = sum(df$tie[set_rows]),
              too_few_to_judge = n < 30)
  if (n == 0) return(res)
  res$brier <- sapply(variants, function(v) mean(df[[paste0("b_", v)]][set_rows]))
  res$logloss <- sapply(variants, function(v) mean(ha_logloss(df[[paste0("p_", v)]][set_rows],
                                                                 df$y[set_rows])))
  if (n >= 30) {
    res$diff_vs_ref <- lapply(setNames(setdiff(variants, "ref"), setdiff(variants, "ref")), function(v) {
      x <- df[[paste0("b_", v)]][set_rows] - df$b_ref[set_rows]
      gi <- ha_block_boot(x, df$game_id[set_rows], N_BOOT_PRED, SEED)
      wi <- ha_block_boot(x, df$week_block[set_rows], N_BOOT_PRED, SEED)
      ti <- ha_block_boot(x, df$home_team_season[set_rows], N_BOOT_PRED, SEED)
      verdict <- if (wi["hi"] < 0 && ti["hi"] < 0) "better" else
        if (wi["lo"] > 0 && ti["lo"] > 0) "worse" else "cannot be told apart"
      list(mean = mean(x), game = as.list(gi), week = as.list(wi), team_season = as.list(ti),
           verdict = verdict)
    })
  }
  res
}

# ---- Fit phase -------------------------------------------------------------------------
if (PHASE == "fit") {
  core <- ha_fit_core(g, CFG)
  fa <- core$fa; df <- core$scored; variants <- core$variants
  choose_w <- core$choose_w; choose_l <- core$choose_l
  main_rows <- which(df$main)
  # Look-ahead check: replace results from the first date of 2010 on; nothing earlier moves.
  cut <- min(g$gameday[g$season == 2010])
  g2 <- g
  set.seed(SEED)
  flip <- g2$gameday >= cut
  g2$home_score[flip] <- sample(0:40, sum(flip), TRUE); g2$away_score[flip] <- sample(0:40, sum(flip), TRUE)
  g2$margin <- g2$home_score - g2$away_score
  g2$y <- ifelse(g2$margin > 0, 1, ifelse(g2$margin < 0, 0, 0.5))
  core2 <- ha_fit_core(g2, CFG); fa2 <- core2$fa
  before <- g$gameday < cut
  la_terms <- max(abs(cbind(fa$sp, fa$dy, fa$expanding)[before, ] -
                      cbind(fa2$sp, fa2$dy, fa2$expanding)[before, ]), na.rm = TRUE)
  la_d <- max(abs(fa$g$d[before] - fa2$g$d[before]))
  la_choice <- all(core2$choose_w[1:6] == choose_w[1:6]) && all(core2$choose_l[1:6] == choose_l[1:6])
  if (la_terms != 0 || la_d != 0 || !la_choice) stop("look-ahead check failed")
  # Frozen settings: W and lambda on 2003-2015, fixed term = 2002-2015 mean residual.
  frozen <- c(list(issue = ISSUE, made_from = "fit seasons 2002-2015 only"),
              core$frozen[c("W", "lambda", "h_fixed", "h0_dynamic")],
              list(tune_seasons = c(TUNE_FIRST, max(FIT_SEASONS))),
              core$frozen[c("tune_brier_season_prev", "tune_brier_dynamic")])
  write_json_out(frozen, F_FROZEN)
  fit <- list(issue = ISSUE, phase = "fit", source_commit = git_head(),
              walk_forward_choices = data.frame(season = SCORED_FIT, W = W_GRID[choose_w],
                                                lambda = LAMBDA_GRID[choose_l]),
              lookahead_check = list(cut_date = as.character(cut), max_change_terms = la_terms,
                                     max_change_strength = la_d, choices_unchanged = la_choice),
              main = summ_set(df, variants, main_rows, "fit seasons 2005-2015, non-neutral regular season"))
  write_json_out(fit, F_FIT)
  message("fit phase written: ", F_FROZEN, ", ", F_FIT)
  quit(save = "no", status = 0)
}

# ---- Holdout phase ---------------------------------------------------------------------
if (PHASE != "holdout") stop("unknown HA_PHASE: ", PHASE)
if (!file.exists(F_FROZEN)) stop("frozen settings missing: run the fit phase first")
F_RECEIPT <- file.path(OUT, "home_advantage_holdout_receipt.json")
holdout_receipt <- ha_holdout_gate(
  repo = getwd(),
  files = list(results = F_RESULTS, frozen = F_FROZEN, fit = F_FIT, games = F_GAMES,
               code = file.path("tools", c("home_advantage_study.R", "home_advantage_helpers.R", "home_advantage_core.R"))),
  receipt = F_RECEIPT, approval = Sys.getenv("HA_RESCORE_APPROVED", ""))
frozen <- fromJSON(F_FROZEN)
fit_res <- fromJSON(F_FIT, simplifyVector = FALSE)

holdout_crash_note <- if (file.exists(F_GAMES)) paste(
  "The first holdout run wrote the per-game forecasts, then stopped at the second-derivation check:",
  "the plain loop that re-derives the dynamic term started from the frozen start value, which the",
  "frozen file stores to 4 decimals. The loop now starts from the exact value. No score was printed",
  "or read before the stop; the next run re-read the saved forecasts and did not forecast again.") else NULL
fa <- forecast_all(g, NA, NA, NULL)     # strength path and residuals (results of earlier games only)
df <- fa$g
if (file.exists(F_GAMES)) {
  message("per-game forecasts already exist: re-reading them, not forecasting again")
  saved <- read.csv(F_GAMES, stringsAsFactors = FALSE)
  if (!all(saved$game_id == df$game_id)) stop("saved per-game file does not match the games")
  for (nm in grep("^(h|p)_", names(saved), value = TRUE)) df[[nm]] <- saved[[nm]]
} else {
  h <- cbind(ref = H_REF, zero = 0, fixed = frozen$h_fixed,
             season_prev = fa$sp[, paste0("W", frozen$W)],
             dynamic = fa$dy[, paste0("L", frozen$lambda)])
  for (v in colnames(h)) {
    df[[paste0("h_", v)]] <- h[, v]
    df[[paste0("p_", v)]] <- ha_prob(df$d, h[, v], SIGMA)
  }
  out_cols <- c("game_id", "season", "game_type", "week", "gameday", "home_team", "away_team",
                "home_score", "away_score", "margin", "y", "stadium", "neutral", "elsewhere", "main",
                "d", "resid", grep("^(h|p)_", names(df), value = TRUE))
  write_csv_atomic(df[, out_cols], F_GAMES)
  message("per-game forecasts written once: ", F_GAMES)
}
variants <- c("ref", "zero", "fixed", "season_prev", "dynamic")
for (v in variants) df[[paste0("b_", v)]] <- ha_brier(df[[paste0("p_", v)]], df$y)
df$p_zero_neutral <- ha_prob(df$d, 0, SIGMA)

ho <- df$season %in% HOLDOUT
part4 <- list(
  frozen = frozen,
  fit_seasons = fit_res$main,
  walk_forward_choices = fit_res$walk_forward_choices,
  lookahead_check = fit_res$lookahead_check,
  holdout_main = summ_set(df, variants, which(ho & df$main), "holdout 2016-2025, non-neutral regular season"),
  holdout_main_without_2020 = summ_set(df, variants, which(ho & df$main & df$season != 2020),
                                       "holdout without 2020"),
  holdout_main_2020_only = summ_set(df, variants, which(df$season == 2020 & df$main), "2020 only"),
  holdout_postseason = summ_set(df, variants, which(ho & !df$regular & !df$neutral_any),
                                "holdout postseason, non-neutral"),
  holdout_elsewhere_as_home = summ_set(df, variants, which(ho & df$regular & !df$neutral),
                                       "holdout regular season, played-elsewhere games counted as home"),
  shown_2026 = summ_set(df, variants, which(df$season == SHOWN & df$main), "2026 to date, shown once")
)
# Neutral games: production's term (ref) against h = 0.
nrows <- which((ho | df$season == SHOWN) & df$neutral_any)
df$b_zero_neutral <- ha_brier(df$p_zero_neutral, df$y)
part4$neutral_games <- list(
  games = length(nrows), too_few_to_judge = length(nrows) < 30,
  brier_ref = mean(df$b_ref[nrows]), brier_zero = mean(df$b_zero_neutral[nrows]),
  listed_home_wins = sum(df$y[nrows] == 1), ties = sum(df$tie[nrows]),
  diff_zero_minus_ref = if (length(nrows) >= 30) list(
    mean = mean(df$b_zero_neutral[nrows] - df$b_ref[nrows]),
    game = as.list(ha_block_boot(df$b_zero_neutral[nrows] - df$b_ref[nrows], df$game_id[nrows], N_BOOT_PRED, SEED)),
    week = as.list(ha_block_boot(df$b_zero_neutral[nrows] - df$b_ref[nrows], df$week_block[nrows], N_BOOT_PRED, SEED))) else NULL)
# Calibration by fifth, holdout main set.
cal <- lapply(setNames(variants, variants), function(v) {
  r <- which(ho & df$main); p <- df[[paste0("p_", v)]][r]
  q <- cut(p, unique(quantile(p, 0:5 / 5)), include.lowest = TRUE, labels = FALSE)
  do.call(rbind, lapply(sort(unique(q)), function(k) data.frame(
    fifth = k, games = sum(q == k), mean_forecast = mean(p[q == k]), home_win_share = mean(df$y[r][q == k]))))
})
part4$calibration_holdout <- cal

# ---- Part 2: by season ------------------------------------------------------------------
season_tab <- do.call(rbind, lapply(sort(unique(df$season)), function(s) {
  r <- which(df$season == s & df$main)
  ci <- function(x, b) ha_block_boot(x, b, N_BOOT, SEED)
  out <- data.frame(season = s, games = length(r), home_wins = sum(df$y[r] == 1), ties = sum(df$tie[r]),
                    win_share = mean(df$y[r]), mean_margin = mean(df$margin[r]),
                    mean_adjusted = mean(df$resid[r]))
  for (m in c("win_share", "mean_margin", "mean_adjusted")) {
    x <- switch(m, win_share = df$y[r], mean_margin = df$margin[r], mean_adjusted = df$resid[r])
    for (bt in c("game", "week", "team_season")) {
      b <- switch(bt, game = df$game_id[r], week = df$week_block[r], team_season = df$home_team_season[r])
      iv <- ci(x, b)
      out[[paste0(m, "_", bt, "_lo")]] <- iv["lo"]; out[[paste0(m, "_", bt, "_hi")]] <- iv["hi"]
      out[[paste0("blocks_", bt)]] <- iv["n_blocks"]
    }
  }
  out
}))
rownames(season_tab) <- NULL
trend_for <- function(keep, col) {
  st <- season_tab[keep, ]
  tm <- ha_trend_models(st$season, st[[col]], st$games)
  set.seed(SEED)
  sl <- replicate(N_BOOT, {
    j <- sample.int(nrow(st), nrow(st), TRUE)
    if (length(unique(st$season[j])) < 3) return(NA_real_)
    unname(coef(lm(st[[col]][j] ~ st$season[j], weights = st$games[j]))[2])
  })
  c(tm, list(slope_lo = unname(quantile(sl, 0.025, na.rm = TRUE)),
             slope_hi = unname(quantile(sl, 0.975, na.rm = TRUE)), season_blocks = nrow(st)))
}
compl <- season_tab$season <= max(HOLDOUT)
part2 <- list(by_season = season_tab, trend = list(
  margin_without_2020 = trend_for(compl & season_tab$season != 2020, "mean_margin"),
  margin_with_2020 = trend_for(compl, "mean_margin"),
  win_share_without_2020 = trend_for(compl & season_tab$season != 2020, "win_share"),
  adjusted_without_2020 = trend_for(compl & season_tab$season != 2020, "mean_adjusted")))
period_diff <- function(col_x, excl2020) {
  r <- which(df$main & df$season <= max(HOLDOUT) & (!excl2020 | df$season != 2020))
  x <- col_x[r]; grp <- df$season[r] %in% HOLDOUT
  boot_one <- function(block) {
    bl <- block[r]; set.seed(SEED)
    stat <- replicate(N_BOOT, {
      vals <- sapply(c(FALSE, TRUE), function(gp) {
        ub <- unique(bl[grp == gp]); pick <- sample(ub, length(ub), TRUE)
        idx <- unlist(split(which(grp == gp), bl[grp == gp])[pick], use.names = FALSE)
        mean(x[idx])
      })
      vals[2] - vals[1]
    })
    list(lo = unname(quantile(stat, 0.025)), hi = unname(quantile(stat, 0.975)),
         n_blocks = length(unique(bl)))
  }
  list(fit_mean = mean(x[!grp]), holdout_mean = mean(x[grp]), fit_games = sum(!grp),
       holdout_games = sum(grp), diff = mean(x[grp]) - mean(x[!grp]),
       week = boot_one(df$week_block), team_season = boot_one(df$home_team_season))
}
part2$fit_vs_holdout <- list(
  margin_without_2020 = period_diff(df$margin, TRUE), margin_with_2020 = period_diff(df$margin, FALSE),
  win_share_without_2020 = period_diff(df$y, TRUE), adjusted_without_2020 = period_diff(df$resid, TRUE))

# ---- Part 3: team trait -----------------------------------------------------------------
rel_rows <- which(df$main & df$season <= max(HOLDOUT) & df$season != 2020)
tg <- rbind(
  data.frame(unit = paste(df$home_team[rel_rows], df$season[rel_rows]), team = df$home_team[rel_rows],
             season = df$season[rel_rows], is_home = TRUE, gameday = df$gameday[rel_rows],
             raw = df$margin[rel_rows], adj = df$resid[rel_rows]),
  data.frame(unit = paste(df$away_team[rel_rows], df$season[rel_rows]), team = df$away_team[rel_rows],
             season = df$season[rel_rows], is_home = FALSE, gameday = df$gameday[rel_rows],
             raw = -df$margin[rel_rows], adj = -df$resid[rel_rows]))
tg <- tg[order(tg$unit, tg$is_home, tg$gameday), ]
tg$ord <- ave(seq_len(nrow(tg)), tg$unit, tg$is_home, FUN = seq_along)
split_curve <- do.call(rbind, lapply(1:4, function(n) {
  a <- ha_split_half(transform(tg, value = raw), n); b <- ha_split_half(transform(tg, value = adj), n)
  data.frame(n_per_half = n, games_played = 4 * n, r_raw = a$r, sb_raw = ha_spearman_brown(a$r),
             r_adjusted = b$r, sb_adjusted = ha_spearman_brown(b$r), team_seasons = a$n_units)
}))
ts <- tg |> group_by(unit, team, season) |>
  summarise(ha_raw = mean(raw[is_home]) - mean(raw[!is_home]),
            chance_var = var(raw[is_home]) / sum(is_home) + var(raw[!is_home]) / sum(!is_home),
            .groups = "drop") |>
  group_by(season) |> mutate(centred = ha_raw - mean(ha_raw)) |> ungroup()
nxt <- ts |> transmute(team, season = season - 1L, centred_next = centred)
pairs <- inner_join(ts, nxt, by = c("team", "season"))
set.seed(SEED)
r_across_boot <- replicate(N_BOOT, { j <- sample.int(nrow(pairs), nrow(pairs), TRUE)
  cor(pairs$centred[j], pairs$centred_next[j]) })
var_share <- function(d) (var(d$centred) - mean(d$chance_var, na.rm = TRUE)) / var(d$centred)
set.seed(SEED)
vs_boot <- replicate(N_BOOT, var_share(ts[sample.int(nrow(ts), nrow(ts), TRUE), ]))
max_r <- max(split_curve$r_raw, na.rm = TRUE)
part3 <- list(
  team_seasons = nrow(ts), seasons = sort(unique(ts$season)),
  split_half = split_curve,
  across_seasons = list(pairs = nrow(pairs), r = cor(pairs$centred, pairs$centred_next),
                        lo = unname(quantile(r_across_boot, 0.025)), hi = unname(quantile(r_across_boot, 0.975))),
  variance_split = list(real_share = var_share(ts), lo = unname(quantile(vs_boot, 0.025)),
                        hi = unname(quantile(vs_boot, 0.975)), observed_var = var(ts$centred),
                        chance_var = mean(ts$chance_var, na.rm = TRUE), team_season_blocks = nrow(ts)),
  verdict = if (max_r >= 0.7) "rank" else if (max_r >= 0.5) "early read" else "do not rank")

# ---- Part 5: production's logged forecasts (in-sample) ----------------------------------
led <- fromJSON(LEDGER)$rows
gen <- led[led$kind == "genuine" & !is.na(led$home_won), ]
gen$y <- as.numeric(gen$home_won)
gen$neutral_any <- df$neutral_any[match(gen$game_id, df$game_id)]
gen$week_block <- df$week_block[match(gen$game_id, df$game_id)]
if (any(is.na(gen$week_block))) stop("ledger rows without a matching completed game")
deltas <- round(seq(-3, 3, by = 0.1), 1)
curve <- sapply(deltas, function(dl) mean(ha_brier(pnorm(qnorm(gen$home_win_probability) + dl / SIGMA), gen$y)))
best <- deltas[which.min(curve)]
xb <- ha_brier(pnorm(qnorm(gen$home_win_probability) + best / SIGMA), gen$y) -
      ha_brier(gen$home_win_probability, gen$y)
part5 <- list(
  label = "in-sample, one partial season (2026), genuine ledger rows with a result",
  games = nrow(gen), neutral_games = sum(gen$neutral_any), too_few_to_judge = nrow(gen) < 30,
  brier_logged = mean(ha_brier(gen$home_win_probability, gen$y)),
  home_win_share = mean(gen$y), mean_logged_probability = mean(gen$home_win_probability),
  best_delta = best, brier_at_best = min(curve),
  diff_best_minus_logged = list(mean = mean(xb),
    game = as.list(ha_block_boot(xb, gen$game_id, N_BOOT_PRED, SEED)),
    week = as.list(ha_block_boot(xb, gen$week_block, N_BOOT_PRED, SEED))),
  curve = data.frame(delta = deltas, brier = curve))

# ---- Second derivations -----------------------------------------------------------------
loop_margin <- numeric(0)
for (s in sort(unique(df$season))) {
  tot <- 0; n <- 0
  for (i in seq_len(nrow(sch_raw))) {
    if (sch_raw$season[i] == s && sch_raw$game_type[i] == "REG" && !is.na(sch_raw$home_score[i]) &&
        sch_raw$location[i] == "Home" && !(sch_raw$game_id[i] %in% df$game_id[df$elsewhere])) {
      tot <- tot + sch_raw$home_score[i] - sch_raw$away_score[i]; n <- n + 1
    }
  }
  loop_margin[as.character(s)] <- tot / n
}
loop_dyn <- function() {
  if (abs(fa$h0 - frozen$h0_dynamic) > 1e-4) stop("dynamic start differs from the frozen one")
  h <- fa$h0; out <- numeric(nrow(df)); last <- as.Date(NA); pend <- integer(0)
  for (i in seq_len(nrow(df))) {
    if (df$season[i] == FIRST_SEASON) { out[i] <- h; next }
    if (!is.na(last) && df$gameday[i] != last) {
      for (j in pend) h <- h + frozen$lambda * (df$resid[j] - h); pend <- integer(0)
    }
    out[i] <- h; last <- df$gameday[i]; if (df$main[i]) pend <- c(pend, i)
  }
  out
}
ld <- loop_dyn()
hm <- which(ho & df$main)
b_ref_loop <- 0; b_dyn_loop <- 0
for (i in hm) {
  b_ref_loop <- b_ref_loop + (pnorm((df$d[i] + NFL_HCA) / SIGMA) - df$y[i])^2
  b_dyn_loop <- b_dyn_loop + (pnorm((df$d[i] + ld[i]) / SIGMA) - df$y[i])^2
}
second <- list(
  season_margin_max_abs_diff = max(abs(loop_margin[as.character(season_tab$season)] - season_tab$mean_margin)),
  holdout_brier_ref_loop = b_ref_loop / length(hm), holdout_brier_dynamic_loop = b_dyn_loop / length(hm),
  holdout_brier_ref_abs_diff = abs(b_ref_loop / length(hm) - mean(df$b_ref[hm])),
  holdout_brier_dynamic_abs_diff = abs(b_dyn_loop / length(hm) - mean(df$b_dynamic[hm])))
if (second$season_margin_max_abs_diff > 1e-9 || second$holdout_brier_ref_abs_diff > 1e-12 ||
    second$holdout_brier_dynamic_abs_diff > 1e-12) stop("second derivation does not match")

# ---- Audit and write ---------------------------------------------------------------------
results <- list(
  issue = ISSUE, skill = "stat-study v1.2", source_commit = git_head(),
  settings = list(fit_seasons = FIT_SEASONS, scored_fit = SCORED_FIT, holdout = HOLDOUT, shown = SHOWN,
                  sigma = SIGMA, h_ref = H_REF, elo_hca_points = ELO_HCA_POINTS,
                  elo_points_per_margin_pt = ELO_POINTS_PER_MARGIN_PT, elo_k = ELO_K_FACTOR,
                  n_boot = N_BOOT, n_boot_pred = N_BOOT_PRED, seed = SEED),
  audit = list(season_counts = season_counts, neutral_and_elsewhere = neutral_list,
               duplicates = 0L, missing_scores_in_completed = 0L,
               holdout_crash_note = holdout_crash_note,
               production_home_term_elo_points = ELO_HCA_POINTS / ELO_POINTS_PER_MARGIN_PT),
  part2 = part2, part3 = part3, part4 = part4, part5 = part5, second_derivation = second)
write_json_out(results, F_RESULTS)
holdout_receipt$finished <- format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z")
holdout_receipt$results_blob <- system2("git", c("hash-object", "--", F_RESULTS), stdout = TRUE)
holdout_receipt$games_blob <- system2("git", c("hash-object", "--", F_GAMES), stdout = TRUE)
write_json_out(holdout_receipt, F_RECEIPT)
message("results written: ", F_RESULTS)
