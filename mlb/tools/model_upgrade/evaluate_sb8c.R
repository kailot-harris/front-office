# ==============================================================================
# tools/model_upgrade/evaluate_sb8c.R -- SB-8c (MLB-Analytics#226)
#
# Six research steps, each measured against production and against Test A
# (SB-8b: carry-over kept = 0.5), walk-forward over test seasons 2018, 2019 and
# 2021-2026. Every fitted choice for test season T uses seasons 2015..T-1 only
# (2020 excluded from fitting and scoring; it is run through every chain so
# ratings carry). 2012-2014 are history only (burn-in and projection inputs).
#
#   production  published ledger (2026) / production engine rerun (2018-2025)
#   test_A      production engine, ratings carried over with kept = 0.5
#   step1       Test A + pitcher start rGS from earlier seasons (R chosen per fold)
#   step2       step 1 + engine settings fitted walk-forward (coordinate descent
#               on a small grid; a setting moves only if it improves the
#               training Brier by more than SB8C_TOL)
#   step4       online Poisson runs model, recalibrated on earlier seasons
#   step5       Test A engine started from an in-house preseason seed
#               (Marcel-style projection over the opening-day roster + carry-over)
#   step5_carry_reg  the same seed with the projection left out (comparison)
#   step6       stacked logistic regression of step 2, step 4 and the projection
#
# Inputs: cache/model_upgrade/ (SB-8 API cache 2022-2026; Retrosheet 2012-2021
# via history.R; rosters/opening_<S>.rds) and web/public/data/forecast_ledger.json.
# Writes only docs/research/model_upgrade_sb8c_results.json.
#
# Retrosheet: The information used here was obtained free of charge from and is
# copyrighted by Retrosheet. Interested parties may contact Retrosheet at
# "www.retrosheet.org".
#
# Usage: Rscript --vanilla tools/model_upgrade/evaluate_sb8c.R
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite); library(dplyr); library(tibble) })
source("config.R")
source("tools/model_upgrade/pregame_features.R")
source("tools/model_upgrade/carryover.R"); co_load_engine()
source("tools/model_upgrade/history.R")
source("tools/model_upgrade/fast_engine.R")
source("tools/model_upgrade/sb8c_models.R")
source("tools/build_forecast_ledger.R")

ALL    <- 2012:2026
TEST   <- c(2018L, 2019L, 2021:2026)
FIT0   <- 2015L
SKIP   <- 2020L
N_BOOT <- 2000L
SB8C_TOL <- 2e-5
set.seed(226)
train_seasons <- function(T) sb8c_train_seasons(T, FIT0, SKIP)
t0 <- Sys.time()
say <- function(...) cat(sprintf("[%5.0fs] ", as.numeric(Sys.time() - t0, units = "secs")), ..., "\n", sep = "")

# ---- data --------------------------------------------------------------------------
dat  <- lapply(ALL, hs_load_season); names(dat) <- ALL
prep <- lapply(dat, fe_prepare);     names(prep) <- ALL
reg  <- hs_register(); birth <- setNames(reg$birth, as.character(reg$mlbam))
say("data loaded: ", sum(sapply(prep, `[[`, "n")), " regular-season games")

# The fast engine must reproduce the production engine (rounded to 4 dp).
engine_check <- sapply(c("2019", "2026"), function(s) fe_check_against_production(dat[[s]]))
stopifnot(all(engine_check < 1e-4))

DEF <- fe_default_par()
cfg_key <- function(par, kept, R) paste(c(unlist(par), kept, R), collapse = "|")

# pitcher priors for every R in the grid, every season (each uses seasons < s)
R_GRID <- c(5, 10, 20, 40)
priors <- lapply(R_GRID, function(R) setNames(lapply(ALL, function(s) pm_pitcher_prior(prep, s, R)), ALL))
names(priors) <- R_GRID
prior_fn <- function(R) if (is.na(R)) function(s) NULL else function(s) priors[[as.character(R)]][[as.character(s)]]

# ---- engine chains with memo -------------------------------------------------------
memo <- new.env()
run_cfg <- function(par, kept, R) {
  key <- cfg_key(par, kept, R)
  if (!is.null(memo[[key]])) return(memo[[key]])
  ch <- fe_chain(prep, ALL, kept, function(s) par, prior_fn(R))
  sse <- setNames(sapply(names(ch), function(s) sum((ch[[s]]$games$p - prep[[s]]$home_won)^2)), names(ch))
  out <- list(chain = ch, sse = sse); assign(key, out, envir = memo); out
}
n_games <- sapply(prep, `[[`, "n")
train_brier <- function(rc, T) { s <- as.character(train_seasons(T)); sum(rc$sse[s]) / sum(n_games[s]) }

prod_run <- run_cfg(DEF, 0, NA)
A_run    <- run_cfg(DEF, 0.5, NA)
say("production and Test A chains done")

# ---- step 1: pitcher prior, R per fold -----------------------------------------
step1_R <- sapply(TEST, function(T) R_GRID[which.min(sapply(R_GRID, function(R) train_brier(run_cfg(DEF, 0.5, R), T)))])
names(step1_R) <- TEST
say("step 1 R: ", paste(names(step1_R), step1_R, sep = "=", collapse = " "))

# ---- step 2: walk-forward settings --------------------------------------------
GRID <- list(k = c(3, 4, 5, 6), hfa = c(10, 14.9, 20, 25), rest = c(0, 1.15, 2.3, 4),
             blend = c(2.5, 3.5, 4.7, 6, 7.5), w_pitcher = c(0.05, 0.10, 0.15),
             w_team = c(0.025, 0.05, 0.10), kept = c(0.25, 0.5, 0.75), R = R_GRID)
tune_fold <- function(T) {
  cur <- c(DEF[c("k", "hfa", "rest", "blend", "w_pitcher", "w_team")], kept = 0.5, R = step1_R[[as.character(T)]])
  ev <- function(cf) { p <- DEF; p[names(GRID)[1:6]] <- cf[names(GRID)[1:6]]; train_brier(run_cfg(p, cf$kept, cf$R), T) }
  best <- ev(cur)
  for (pass in 1:2) {
    moved <- FALSE
    for (nm in names(GRID)) {
      for (v in setdiff(GRID[[nm]], cur[[nm]])) {
        cf <- cur; cf[[nm]] <- v; b <- ev(cf)
        if (b < best - SB8C_TOL) { best <- b; cur <- cf; moved <- TRUE }
      }
    }
    if (!moved) break
  }
  c(cur, train_brier = best)
}
step2_cfg <- lapply(TEST, tune_fold); names(step2_cfg) <- TEST
cfg_par <- function(cf) { p <- DEF; p[names(GRID)[1:6]] <- cf[names(GRID)[1:6]]; p }
say("step 2 tuned (", length(ls(memo)), " configs evaluated)")

# ---- step 4: runs model -----------------------------------------------------------
RM_GRID <- expand.grid(alpha = c(0.0005, 0.001, 0.002), kept = c(0.25, 0.5, 0.75))
rm_chains <- lapply(seq_len(nrow(RM_GRID)), function(i) {
  rc <- rm_chain(prep, ALL, RM_GRID$alpha[i], RM_GRID$kept[i])
  lapply(rc, function(r) { r$games$x <- qlogis(pmin(pmax(r$games$p, 1e-4), 1 - 1e-4)); r })
})
rm_train <- function(i, T) {
  s <- as.character(train_seasons(T))
  x <- unlist(lapply(s, function(z) rm_chains[[i]][[z]]$games$x)); y <- unlist(lapply(s, function(z) prep[[z]]$home_won))
  f <- glm(y ~ x, family = binomial); list(fit = f, brier = mean((fitted(f) - y)^2))
}
step4_sel <- lapply(TEST, function(T) {
  b <- sapply(seq_len(nrow(RM_GRID)), function(i) rm_train(i, T)$brier)
  i <- which.min(b); f <- rm_train(i, T)$fit
  list(i = i, alpha = RM_GRID$alpha[i], kept = RM_GRID$kept[i], intercept = unname(coef(f)[1]), slope = unname(coef(f)[2]))
})
names(step4_sel) <- TEST
say("step 4 runs model selected")

# ---- step 5: in-house preseason projection and seed --------------------------------
lines <- function(s) if (s >= min(ALL)) dat[[as.character(s)]] else NULL
team_proj <- do.call(rbind, lapply(FIT0:max(ALL), function(s) {
  ro <- readRDS(file.path(MU_DIR, "rosters", sprintf("opening_%d.rds", s)))
  # roster dates are each team's first regular-season game (set before first pitch)
  tp <- mc_team_projection(mc_project(s, lines, birth), ro)
  tp$season <- s; tp
}))
season_winpct <- function(s) {
  P <- prep[[as.character(s)]]
  sapply(P$teams, function(t) { ti <- match(t, P$teams)
    mean(c(P$home_won[P$h == ti], 1 - P$home_won[P$a == ti])) })
}
team_tab <- do.call(rbind, lapply(FIT0:max(ALL), function(s) {
  prev <- A_run$chain[[as.character(s - 1)]]$final       # Test A chain, end of S-1
  P <- prep[[as.character(s)]]
  wp <- season_winpct(s)
  tp <- team_proj[team_proj$season == s, ]
  data.frame(season = s, team = P$teams, carry_dev = unname(prev[P$teams] - mean(prev)),
             off_runs = tp$off_runs[match(P$teams, as.character(tp$team_id))],
             pit_runs = tp$pit_runs[match(P$teams, as.character(tp$team_id))],
             share_known = tp$share_known[match(P$teams, as.character(tp$team_id))],
             win_pct = unname(wp), target_dev = unname(400 * log10(wp / (1 - wp))))
}))
seed_fits <- list(); seeds <- list(); seeds_carry <- list()
for (T in TEST) {
  tr <- team_tab[team_tab$season %in% train_seasons(T), ]
  f  <- lm(target_dev ~ carry_dev + off_runs + pit_runs, data = tr)
  fc <- lm(target_dev ~ carry_dev, data = tr)
  te <- team_tab[team_tab$season == T, ]
  seeds[[as.character(T)]]       <- setNames(1500 + predict(f, te), te$team)
  seeds_carry[[as.character(T)]] <- setNames(1500 + predict(fc, te), te$team)
  seed_fits[[as.character(T)]] <- list(projection = as.list(coef(f)), projection_se = as.list(sqrt(diag(vcov(f)))),
                                       carry_only = as.list(coef(fc)), n_team_seasons = nrow(tr),
                                       r2_projection = summary(f)$r.squared, r2_carry_only = summary(fc)$r.squared)
}
# out-of-sample team-level check: projected vs realised strength in test seasons
seed_team_check <- do.call(rbind, lapply(TEST, function(T) {
  te <- team_tab[team_tab$season == T, ]
  data.frame(season = T, rmse_seed = sqrt(mean((seeds[[as.character(T)]][te$team] - 1500 - te$target_dev)^2)),
             rmse_carry_reg = sqrt(mean((seeds_carry[[as.character(T)]][te$team] - 1500 - te$target_dev)^2)),
             rmse_testA_start = sqrt(mean((0.5 * te$carry_dev - te$target_dev)^2)),
             cor_projection_winpct = cor(te$off_runs + te$pit_runs, te$win_pct))
}))
say("step 5 seeds fitted")

# ---- per-game predictions for every model -------------------------------------------
post_prob <- function(final, g, hfa) co_postseason_prob(final[as.character(g$home_team_id)], final[as.character(g$away_team_id)], hfa)
lg <- function(p) qlogis(pmin(pmax(p, 0.001), 0.999))
ledger <- jsonlite::fromJSON("web/public/data/forecast_ledger.json")$rows
home_rate <- function(season) {
  e <- MLB_LEAGUE_HOME_WIN_RATE[[as.character(season)]]
  if (!is.null(e)) return(e$home_wins / e$games)
  g <- mu_games(hs_load_season(season)$schedule); g <- g[g$game_type == "R" & g$home_score != g$away_score, ]
  mean(g$home_won)
}

# Builds one season's frame. Needs a fold (test season) for fitted pieces; the
# same function also produces training-season rows of the stack inputs for that fold.
season_frame <- function(s, T) {
  sc <- as.character(s); Tc <- as.character(T)
  g <- mu_games(dat[[sc]]$schedule)
  g <- g[, c("game_pk", "season", "game_type", "official_date", "game_start", "home_team_id", "away_team_id", "home_won")]
  reg <- g$game_type == "R"; post <- !reg
  pick <- function(run_games, final, hfa) { p <- run_games$p[match(g$game_pk, run_games$game_pk)]
    p[post] <- post_prob(final, g[post, ], hfa); p }
  ch <- function(rc) rc$chain[[sc]]
  g$p_engine <- pick(ch(prod_run)$games, ch(prod_run)$final, DEF$hfa)
  g$p_A      <- pick(ch(A_run)$games, ch(A_run)$final, DEF$hfa)
  r1 <- run_cfg(DEF, 0.5, step1_R[[Tc]]); g$p_1 <- pick(ch(r1)$games, ch(r1)$final, DEF$hfa)
  cf <- step2_cfg[[Tc]]; p2 <- cfg_par(cf); r2 <- run_cfg(p2, cf$kept, cf$R)
  g$p_2 <- pick(ch(r2)$games, ch(r2)$final, p2$hfa)
  sel <- step4_sel[[Tc]]; rr <- rm_chains[[sel$i]][[sc]]
  xr <- rr$games$x[match(g$game_pk, rr$games$game_pk)]
  if (any(post)) { fin <- rr$final
    lh <- exp(fin$mu + fin$eta + fin$off[as.character(g$home_team_id[post])] - fin$def[as.character(g$away_team_id[post])])
    la <- exp(fin$mu + fin$off[as.character(g$away_team_id[post])] - fin$def[as.character(g$home_team_id[post])])
    xr[post] <- qlogis(rm_prob(lh, la)) }
  g$x_runs <- xr
  g$p_4 <- plogis(sel$intercept + sel$slope * xr)
  tp <- team_proj[team_proj$season == s, ]
  pr <- setNames(tp$off_runs + tp$pit_runs, tp$team_id)
  g$proj_diff <- unname(pr[as.character(g$home_team_id)] - pr[as.character(g$away_team_id)]) / 10   # ~ wins
  if (s == T) {
    e5 <- fe_run(prep[[sc]], DEF, seeds[[Tc]], NULL)
    g$p_5 <- pick(e5$games, e5$final, DEF$hfa)
    e5c <- fe_run(prep[[sc]], DEF, seeds_carry[[Tc]], NULL)
    g$p_5c <- pick(e5c$games, e5c$final, DEF$hfa)
  } else g$p_5 <- g$p_5c <- NA_real_
  g
}

frames <- list(); stack_fits <- list()
for (T in TEST) {
  Tc <- as.character(T)
  te <- season_frame(T, T)
  tr <- do.call(rbind, lapply(train_seasons(T), function(s) season_frame(s, T)))
  tr <- tr[tr$game_type == "R", ]
  tr$x_2 <- lg(tr$p_2); te$x_2 <- lg(te$p_2)
  fs <- glm(home_won ~ x_2 + x_runs + proj_diff, family = binomial, data = tr)
  te$p_6 <- predict(fs, te, type = "response")
  stack_fits[[Tc]] <- list(coef = as.list(coef(fs)), se = as.list(sqrt(diag(vcov(fs)))), n_train = nrow(tr),
                           train_seasons = train_seasons(T))
  # baseline_home_record exactly as the ledger computes it
  res <- data.frame(home_team = as.character(te$home_team_id), away_team = as.character(te$away_team_id),
                    season = T, game_start = .fl_parse_utc(te$game_start), home_won = te$home_won == 1L)
  tg <- data.frame(game_pk = te$game_pk, home_team = res$home_team, away_team = res$away_team, season = T,
                   cutoff = .fl_parse_utc(te$game_start))
  te$p_record_calc <- baseline_home_record(tg, res, home_rate_fn = home_rate)
  te$p_ledger <- ledger$home_win_probability[match(as.character(te$game_pk), ledger$game_id)]
  te$p_record_ledger <- ledger$baseline_home_record[match(as.character(te$game_pk), ledger$game_id)]
  frames[[Tc]] <- te
  say("fold ", T, " done")
}
G <- do.call(rbind, frames); rownames(G) <- NULL
G$p_prod   <- ifelse(!is.na(G$p_ledger), G$p_ledger, G$p_engine)
G$p_record <- ifelse(!is.na(G$p_record_ledger), G$p_record_ledger, G$p_record_calc)
G$split    <- ifelse(G$game_type != "R", "postseason", ifelse(as.integer(substr(G$official_date, 6, 7)) <= 5, "mar_may", "jun_on"))
REG <- G$game_type == "R"
stopifnot(!anyNA(G[c("p_prod", "p_A", "p_1", "p_2", "p_4", "p_5", "p_5c", "p_6", "p_record")]))
stopifnot(sum(REG & G$season >= 2024) == 7288L)     # same games as SB-8 / SB-8b
saveRDS(G, file.path(MU_DIR, "sb8c_games.rds"))

# ---- metrics -------------------------------------------------------------------------
brier <- function(p, y) mean((p - y)^2)
logloss <- function(p, y) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); -mean(y * log(p) + (1 - y) * log(1 - p)) }
calib <- function(p, y) { x <- qlogis(pmin(pmax(p, 1e-4), 1 - 1e-4))
  if (sd(x) < 1e-9) return(c(intercept = NA, slope = NA))
  cf <- coef(glm(y ~ x, family = binomial)); c(intercept = unname(cf[1]), slope = unname(cf[2])) }
ece <- function(p, y, bins = 10) {
  if (length(unique(p)) < bins) return(abs(mean(p) - mean(y)))
  b <- cut(p, unique(quantile(p, seq(0, 1, length.out = bins + 1))), include.lowest = TRUE)
  sum(tapply(seq_along(p), b, function(i) length(i) * abs(mean(p[i]) - mean(y[i]))), na.rm = TRUE) / length(p) }
summ <- function(p, y, rec) { cb <- calib(p, y)
  list(n = length(y), brier = brier(p, y), log_loss = logloss(p, y), accuracy = mean((p > 0.5) == (y == 1)),
       bss_coin = 1 - brier(p, y) / 0.25, bss_record = 1 - brier(p, y) / brier(rec, y),
       calib_intercept = cb[["intercept"]], calib_slope = cb[["slope"]], ece = ece(p, y)) }

MODELS <- c(production = "p_prod", production_rerun = "p_engine", test_A = "p_A", step1_pitcher_prior = "p_1",
            step2_tuned_settings = "p_2", step4_runs_model = "p_4", step5_preseason_seed = "p_5",
            step5_carry_regression = "p_5c", step6_stack = "p_6")
CANDS <- setdiff(names(MODELS), c("production", "production_rerun"))
boot_many <- function(i) {        # paired bootstrap, the same resamples for every comparison
  y <- G$home_won[i]
  sq <- sapply(MODELS, function(m) (G[[m]][i] - y)^2); colnames(sq) <- unname(MODELS)
  sq <- cbind(sq, record = (G$p_record[i] - y)^2)
  cmp <- list()
  for (m in CANDS) { cmp[[paste0(m, "|vs_production")]] <- sq[, MODELS[[m]]] - sq[, "p_prod"]
                     if (m != "test_A") cmp[[paste0(m, "|vs_test_A")]] <- sq[, MODELS[[m]]] - sq[, "p_A"] }
  cmp[["production|vs_home_record"]] <- sq[, "p_prod"] - sq[, "record"]
  D <- do.call(cbind, cmp); n <- nrow(D)
  B <- matrix(NA_real_, N_BOOT, ncol(D))
  for (b in seq_len(N_BOOT)) B[b, ] <- colMeans(D[sample.int(n, replace = TRUE), , drop = FALSE])
  out <- list()
  for (j in seq_len(ncol(D))) out[[colnames(D)[j]]] <- list(diff = mean(D[, j]), lo95 = unname(quantile(B[, j], 0.025)),
                                                            hi95 = unname(quantile(B[, j], 0.975)), share_better = mean(B[, j] < 0))
  out
}
scopes <- list()
for (ts in c(as.character(TEST), "pooled")) {
  sea <- if (ts == "pooled") TEST else as.integer(ts)
  for (sp in c("regular", "mar_may", "jun_on", "postseason")) {
    i <- G$season %in% sea & (if (sp == "regular") REG else G$split == sp)
    if (!any(i)) next
    y <- G$home_won[i]; rec <- G$p_record[i]
    m <- list(coin_flip = summ(rep(0.5, sum(i)), y, rec), home_record = summ(rec, y, rec))
    for (nm in names(MODELS)) m[[nm]] <- summ(G[[MODELS[[nm]]]][i], y, rec)
    scopes[[paste(ts, sp, sep = "/")]] <- list(metrics = m, deltas = boot_many(which(i)))
  }
  say("scope ", ts, " done")
}

# ---- ship rule -----------------------------------------------------------------------
ship <- lapply(CANDS, function(m) {
  pooled <- scopes[["pooled/regular"]]$deltas[[paste0(m, "|vs_production")]]
  per <- sapply(as.character(TEST), function(s) scopes[[paste0(s, "/regular")]]$deltas[[paste0(m, "|vs_production")]]$diff)
  vsA <- scopes[["pooled/regular"]]$deltas[[paste0(m, "|vs_test_A")]]
  perA <- if (m == "test_A") NULL else sapply(as.character(TEST), function(s) scopes[[paste0(s, "/regular")]]$deltas[[paste0(m, "|vs_test_A")]]$diff)
  list(pooled_vs_production = pooled, seasons_worse_than_production = names(per)[per > 0],
       passes_vs_production = pooled$hi95 < 0 && all(per <= 0),
       pooled_vs_test_A = vsA, seasons_worse_than_test_A = if (is.null(perA)) NULL else names(perA)[perA > 0],
       passes_vs_test_A = if (is.null(vsA)) NA else (vsA$hi95 < 0 && all(perA <= 0)))
})
names(ship) <- CANDS

out <- list(generated_by = "tools/model_upgrade/evaluate_sb8c.R", test_seasons = TEST, fit_first_season = FIT0,
            excluded_season = SKIP, history_seasons = ALL, n_boot = N_BOOT, tolerance = SB8C_TOL,
            sources = list(seasons_2012_2021 = "Retrosheet parsed CSVs", seasons_2022_2026 = "MLB Stats API (SB-8 cache)",
                           ids_birth_dates = "Chadwick Bureau register", opening_day_rosters = "MLB Stats API roster by date"),
            fast_engine_max_abs_diff_vs_production = as.list(engine_check),
            step1_R = as.list(step1_R), step2_settings = step2_cfg, step2_grid = GRID,
            step4_runs_model = step4_sel, step5_seed_fits = seed_fits, step5_team_check = seed_team_check,
            step6_stack = stack_fits, gradient_boosting = "not run (see write-up)",
            scopes = scopes, ship_rule = ship,
            coverage = list(regular_games = as.list(table(G$season[REG])), postseason_games = as.list(table(G$season[!REG])),
                            baseline_record_max_abs_diff_vs_ledger_2026 = max(abs(G$p_record_calc - G$p_record_ledger), na.rm = TRUE),
                            projection_share_of_roster_known = mean(team_proj$share_known)))
writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 6, pretty = TRUE, null = "null", na = "null"),
           "docs/research/model_upgrade_sb8c_results.json")

# ---- console summary -------------------------------------------------------------------
cat("\nStep 1 R:", paste(names(step1_R), step1_R, sep = "=", collapse = " "), "\n")
cat("Step 2 settings:\n"); print(do.call(rbind, lapply(step2_cfg, unlist)))
cat("Step 4:\n"); print(do.call(rbind, lapply(step4_sel, unlist)))
cat("Step 5 seed fits:\n"); print(do.call(rbind, lapply(seed_fits, function(f) unlist(c(f$projection, r2 = f$r2_projection, r2c = f$r2_carry_only)))))
print(seed_team_check)
cat("Step 6 stack:\n"); print(do.call(rbind, lapply(stack_fits, function(f) unlist(f$coef))))
for (sc in names(scopes)) {
  cat(sprintf("\n== %s ==\n", sc))
  for (m in names(scopes[[sc]]$metrics)) { r <- scopes[[sc]]$metrics[[m]]
    cat(sprintf("%-24s n=%5d brier=%.5f ll=%.5f bss_coin=%+.4f bss_rec=%+.4f cal=%+.3f/%.3f ece=%.4f\n", m, r$n, r$brier, r$log_loss,
                r$bss_coin, r$bss_record, r$calib_intercept, r$calib_slope, r$ece)) }
  for (d in names(scopes[[sc]]$deltas)) { x <- scopes[[sc]]$deltas[[d]]
    cat(sprintf("  %-40s %+.5f [%+.5f, %+.5f]\n", d, x$diff, x$lo95, x$hi95)) }
}
cat("\nShip rule:\n"); for (m in names(ship)) cat(sprintf("%-24s vs prod pass=%s worse=%s | vs A pass=%s worse=%s\n", m,
  ship[[m]]$passes_vs_production, paste(ship[[m]]$seasons_worse_than_production, collapse = ","),
  ship[[m]]$passes_vs_test_A, paste(ship[[m]]$seasons_worse_than_test_A, collapse = ",")))
say("done")
