# ==============================================================================
# tools/model_upgrade/evaluate_carryover.R -- SB-8b (MLB-Analytics#219)
#
# Tests carrying team ratings over between seasons, using only data the
# production model already reads (results and starting-pitcher lines).
#
#   Production  published ledger (2026) / production engine rerun (2024-25),
#               exactly as in SB-8 (evaluate_model_upgrade.R)
#   Test A      production engine, each team starting the season at
#               1500 + kept * (last season's final rating - league mean);
#               kept chosen from {0, 0.25, 0.5, 0.75} on earlier seasons only
#   Test B      Test A log-odds + starting pitcher quality (SB-8 S1 input),
#               logistic regression fitted on earlier seasons only
#   (S1, the SB-8 production + starter step, is shown for reference.)
#
# Walk-forward folds as SB-8: test 2024 (chosen/trained on 2023), 2025
# (2023-24), 2026 (2023-25). 2022 is a burn-in season that only supplies the
# final ratings 2023 starts from. Same 7,288 regular-season games. Splits:
# March-May, June onward, postseason (2024-26; ledger-style forecasts from
# end-of-regular-season ratings). Game-level bootstrap intervals for every
# gain over production.
#
# Reads cache/model_upgrade/ (fetch_game_inputs.R, seasons 2022-2026, and
# team_game_inputs_<S>.rds from evaluate_model_upgrade.R) and the published
# forecast_ledger.json. Writes only docs/research/model_upgrade_sb8b_results.json.
#
# Usage: Rscript --vanilla tools/model_upgrade/evaluate_carryover.R
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite); library(dplyr); library(tibble) })
source("config.R")
source("tools/model_upgrade/pregame_features.R")
source("tools/model_upgrade/carryover.R")
co_load_engine()
source("tools/build_forecast_ledger.R")

ALL_SEASONS  <- 2022:2026          # 2022 = burn-in for 2023's start ratings
SEASONS      <- 2023:2026
TEST_SEASONS <- 2024:2026
GRID         <- c(0, 0.25, 0.5, 0.75)
N_BOOT       <- 2000L
set.seed(219)

home_rate <- function(season) {
  e <- MLB_LEAGUE_HOME_WIN_RATE[[as.character(season)]]
  if (!is.null(e)) return(e$home_wins / e$games)
  g <- mu_games(readRDS(file.path(MU_DIR, sprintf("schedule_%d.rds", season))))
  g <- g[g$game_type == "R" & g$home_score != g$away_score, ]
  mean(g$home_won)
}

# ---- data ----------------------------------------------------------------------
dat <- lapply(ALL_SEASONS, mu_load_season); names(dat) <- ALL_SEASONS
ledger <- jsonlite::fromJSON("web/public/data/forecast_ledger.json")$rows
engine <- co_make_carry_engine()

# Production engine, unmodified, on each season (SB-8's p_engine).
prod_engine <- lapply(SEASONS, function(s) { r <- co_run_season(dat[[as.character(s)]], NULL, simulate_elo_walkforward); r })
names(prod_engine) <- SEASONS

# Carry-over chains, one per kept fraction (2022 burn-in starts at 1500).
chains <- lapply(GRID, function(k) co_run_chain(dat, ALL_SEASONS, k, engine))
names(chains) <- as.character(GRID)

# kept = 0 must reproduce the production engine exactly.
for (s in SEASONS) {
  a <- chains[["0"]][[as.character(s)]]$games; b <- prod_engine[[as.character(s)]]$games
  stopifnot(identical(a$game_pk, b$game_pk), max(abs(a$p - b$p)) == 0)
}

rows <- list()
for (s in SEASONS) {
  d <- dat[[as.character(s)]]
  g <- mu_games(d$schedule)
  g <- g[, c("game_pk", "season", "game_type", "official_date", "game_start", "home_team_id", "away_team_id", "home_won")]
  pe <- prod_engine[[as.character(s)]]
  g$p_engine <- pe$games$p[match(g$game_pk, pe$games$game_pk)]
  for (k in names(chains)) {
    ch <- chains[[k]][[as.character(s)]]
    pr <- ch$games$p[match(g$game_pk, ch$games$game_pk)]
    post <- g$game_type != "R"
    pr[post] <- co_postseason_prob(ch$final[as.character(g$home_team_id[post])], ch$final[as.character(g$away_team_id[post])])
    g[[paste0("p_k", k)]] <- pr
  }
  # engine-style postseason forecast for the production rerun as well
  post <- g$game_type != "R"
  g$p_engine[post] <- co_postseason_prob(pe$final[as.character(g$home_team_id[post])], pe$final[as.character(g$away_team_id[post])])
  tgi <- readRDS(file.path(MU_DIR, sprintf("team_game_inputs_%d.rds", s)))
  h <- tgi[tgi$side == "home", ]; a <- tgi[tgi$side == "away", ]
  h <- h[match(g$game_pk, h$game_pk), ]; a <- a[match(g$game_pk, a$game_pk), ]
  z <- function(x) ifelse(is.na(x), 0, x)
  g$d_starter <- z(h$starter_runs_above_avg) - z(a$starter_runs_above_avg)
  # baseline_home_record exactly as the ledger computes it (every completed
  # game before the cutoff counts, postseason included; matches the ledger's
  # 2026 values to 0, regular season and postseason)
  res <- data.frame(home_team = as.character(g$home_team_id), away_team = as.character(g$away_team_id),
                    season = s, game_start = .fl_parse_utc(g$game_start), home_won = g$home_won == 1L)
  tg <- data.frame(game_pk = g$game_pk, home_team = as.character(g$home_team_id), away_team = as.character(g$away_team_id),
                   season = s, cutoff = .fl_parse_utc(g$game_start))
  g$p_record_calc <- if (s %in% TEST_SEASONS) baseline_home_record(tg, res, home_rate_fn = home_rate) else NA_real_
  g$p_ledger <- ledger$home_win_probability[match(as.character(g$game_pk), ledger$game_id)]
  g$p_record_ledger <- ledger$baseline_home_record[match(as.character(g$game_pk), ledger$game_id)]
  rows[[as.character(s)]] <- g
}
G <- do.call(rbind, rows); rownames(G) <- NULL
G$p_prod   <- ifelse(!is.na(G$p_ledger), G$p_ledger, G$p_engine)
G$p_record <- ifelse(!is.na(G$p_record_ledger), G$p_record_ledger, G$p_record_calc)
G$month    <- as.integer(substr(G$official_date, 6, 7))
G$split    <- ifelse(G$game_type != "R", "postseason", ifelse(G$month <= 5, "mar_may", "jun_on"))
lg <- function(p) qlogis(pmin(pmax(p, 0.001), 0.999))
G$x_prod_engine <- lg(G$p_engine)
REG <- G$game_type == "R"
stopifnot(sum(REG & G$season %in% TEST_SEASONS) == 7288L)

# ---- metrics -------------------------------------------------------------------
brier <- function(p, y) mean((p - y)^2)
calib <- function(p, y) {
  x <- qlogis(pmin(pmax(p, 1e-4), 1 - 1e-4))
  if (sd(x) < 1e-9) return(c(intercept = NA, slope = NA))
  cf <- coef(glm(y ~ x, family = binomial)); c(intercept = unname(cf[1]), slope = unname(cf[2]))
}
ece <- function(p, y, bins = 10) {
  if (length(unique(p)) < bins) return(abs(mean(p) - mean(y)))
  b <- cut(p, unique(quantile(p, seq(0, 1, length.out = bins + 1))), include.lowest = TRUE)
  sum(tapply(seq_along(p), b, function(i) length(i) * abs(mean(p[i]) - mean(y[i]))), na.rm = TRUE) / length(p)
}
summ <- function(p, y, rec) {
  cb <- calib(p, y)
  list(n = length(y), brier = brier(p, y), accuracy = mean((p > 0.5) == (y == 1)),
       bss_coin = 1 - brier(p, y) / brier(rep(0.5, length(y)), y),
       bss_record = 1 - brier(p, y) / brier(rec, y),
       calib_intercept = cb[["intercept"]], calib_slope = cb[["slope"]], ece = ece(p, y))
}
boot_diff <- function(p1, p0, y) {        # Brier(p1) - Brier(p0); negative = p1 better
  d <- (p1 - y)^2 - (p0 - y)^2
  bs <- vapply(seq_len(N_BOOT), function(i) mean(d[sample.int(length(d), replace = TRUE)]), numeric(1))
  list(diff = mean(d), lo95 = unname(quantile(bs, 0.025)), hi95 = unname(quantile(bs, 0.975)),
       share_better = mean(bs < 0))
}

# ---- Test A: choose kept on earlier seasons only -----------------------------------
grid_brier <- sapply(names(chains), function(k) sapply(SEASONS, function(s) {
  i <- REG & G$season == s; brier(G[[paste0("p_k", k)]][i], G$home_won[i]) }))
rownames(grid_brier) <- SEASONS
chosen <- sapply(TEST_SEASONS, function(ts) {
  tr <- REG & G$season < ts
  names(chains)[which.min(sapply(names(chains), function(k) brier(G[[paste0("p_k", k)]][tr], G$home_won[tr])))]
})
names(chosen) <- TEST_SEASONS

G$p_A <- NA_real_; G$p_B <- NA_real_; G$p_S1 <- NA_real_
fits <- list()
for (ts in TEST_SEASONS) {
  k <- chosen[[as.character(ts)]]
  G$x_A <- lg(G[[paste0("p_k", k)]])
  te <- G$season == ts                 # regular season and postseason of the test season
  tr <- REG & G$season < ts
  G$p_A[te] <- G[[paste0("p_k", k)]][te]
  fB <- glm(home_won ~ x_A + d_starter, family = binomial, data = G[tr, ])
  fS <- glm(home_won ~ x_prod_engine + d_starter, family = binomial, data = G[tr, ])
  G$p_B[te]  <- predict(fB, G[te, ], type = "response")
  G$p_S1[te] <- predict(fS, G[te, ], type = "response")
  fits[[as.character(ts)]] <- list(kept = as.numeric(k), test_B = as.list(coef(fB)), test_B_se = as.list(sqrt(diag(vcov(fB)))),
                                   S1 = as.list(coef(fS)), n_train = sum(tr))
}
# Postseason: production and Test A use the ledger's end-of-regular-season
# formula (no pitcher term); Test B and S1 apply their regular-season fits to
# those log-odds plus the starter difference for the postseason game.

MODELS <- c(production = "p_prod", production_rerun = "p_engine", test_A = "p_A", test_B = "p_B", S1_reference = "p_S1")
scopes <- list()
for (ts in c(as.character(TEST_SEASONS), "pooled")) {
  sea <- if (ts == "pooled") TEST_SEASONS else as.integer(ts)
  for (sp in c("regular", "mar_may", "jun_on", "postseason")) {
    i <- G$season %in% sea & (if (sp == "regular") REG else G$split == sp)
    if (!any(i)) next
    y <- G$home_won[i]; rec <- G$p_record[i]
    m <- list(coin_flip = summ(rep(0.5, sum(i)), y, rec), home_record = summ(rec, y, rec))
    for (nm in names(MODELS)) m[[nm]] <- summ(G[[MODELS[[nm]]]][i], y, rec)
    dlt <- list()
    for (nm in c("test_A", "test_B", "S1_reference")) {
      dlt[[nm]] <- list(vs_production = boot_diff(G[[MODELS[[nm]]]][i], G$p_prod[i], y),
                        vs_production_rerun = boot_diff(G[[MODELS[[nm]]]][i], G$p_engine[i], y))
    }
    dlt$production_vs_home_record <- boot_diff(G$p_prod[i], rec, y)
    scopes[[paste(ts, sp, sep = "/")]] <- list(metrics = m, deltas = dlt)
  }
}

out <- list(generated_by = "tools/model_upgrade/evaluate_carryover.R", grid = GRID,
            burn_in_season = 2022, seasons = SEASONS, test_seasons = TEST_SEASONS, n_boot = N_BOOT,
            grid_regular_season_brier = as.data.frame(grid_brier), chosen_kept = as.list(chosen),
            fits = fits, scopes = scopes,
            coverage = list(regular_games = as.list(table(G$season[REG])), postseason_games = as.list(table(G$season[!REG])),
                            postseason_rerun_vs_ledger_2026_mean_abs = mean(abs(G$p_engine - G$p_ledger)[!REG & G$season == 2026], na.rm = TRUE),
                            baseline_record_max_abs_diff_vs_ledger_2026 = max(abs(G$p_record_calc - G$p_record_ledger), na.rm = TRUE)))
writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 6, pretty = TRUE, null = "null", na = "null"),
           "docs/research/model_upgrade_sb8b_results.json")

# ---- console summary -------------------------------------------------------------
cat("\nRegular-season Brier by kept fraction (rows = season):\n"); print(round(grid_brier, 5))
cat("Chosen kept per test season:", paste(names(chosen), chosen, sep = "=", collapse = "  "), "\n")
for (sc in names(scopes)) {
  cat(sprintf("\n== %s ==\n", sc))
  for (m in names(scopes[[sc]]$metrics)) { r <- scopes[[sc]]$metrics[[m]]
    cat(sprintf("%-17s n=%4d brier=%.4f bss_coin=%+.4f bss_rec=%+.4f cal=%+.3f/%.3f ece=%.4f\n", m, r$n, r$brier,
                r$bss_coin, r$bss_record, r$calib_intercept, r$calib_slope, r$ece)) }
  for (m in names(scopes[[sc]]$deltas)) { dd <- scopes[[sc]]$deltas[[m]]
    if (!is.null(dd$vs_production)) cat(sprintf("  %-13s vs prod %+.5f [%+.5f, %+.5f]  vs rerun %+.5f [%+.5f, %+.5f]\n", m,
      dd$vs_production$diff, dd$vs_production$lo95, dd$vs_production$hi95,
      dd$vs_production_rerun$diff, dd$vs_production_rerun$lo95, dd$vs_production_rerun$hi95))
    else cat(sprintf("  prod - record %+.5f [%+.5f, %+.5f]\n", dd$diff, dd$lo95, dd$hi95)) }
}
cat("\nFits:\n"); str(fits)
str(out$coverage)
