# ==============================================================================
# tools/model_upgrade/evaluate_sb8d.R -- SB-8d (MLB-Analytics#228). Research only.
#
# Calibration and accuracy round on top of Test A (carry-over kept = 0.5).
# Walk-forward over test seasons 2018, 2019, 2021-2026; every choice for test
# season T uses seasons before T only (2020 never trains or scores).
#
#   1a   Test A with home advantage 20, nothing else changed
#   1b   Test A with a per-season home advantage from earlier seasons, shrunk
#        toward their long-run mean (shrinkage fitted walk-forward)
#   1bu  1b plus an in-season update from games on earlier dates (strength
#        fitted walk-forward; "off" is allowed)
#   2a   base engine (better of Test A and 1a) started from the in-house seed
#        shrunk toward average (shrinkage fitted walk-forward)
#   2b   base engine plus a seed offset that decays with games played
#        (start weight and decay fitted walk-forward; ratings unchanged)
#   2ab  2a's shrunk start plus 2b's decaying offset for the rest of the seed
#   3_*  penalised intercept/slope calibration (March-May and June on), fitted
#        on earlier test seasons' out-of-sample predictions, penalty chosen
#        walk-forward; applied to the best of 1-2, the SB-8c stack and SB-8c step 2
#
# Reuses cache/model_upgrade/sb8c_games.rds (production, Test A, SB-8c models)
# and the fast engine. Writes docs/research/model_upgrade_sb8d_results.json and
# cache/model_upgrade/sb8d_games.rds.
#
# Retrosheet: The information used here was obtained free of charge from and is
# copyrighted by Retrosheet. Interested parties may contact Retrosheet at
# "www.retrosheet.org".
#
# Usage: Rscript --vanilla tools/model_upgrade/evaluate_sb8d.R
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite); library(dplyr); library(tibble) })
source("config.R")
source("tools/model_upgrade/pregame_features.R")
source("tools/model_upgrade/carryover.R"); co_load_engine()
source("tools/model_upgrade/history.R")
source("tools/model_upgrade/fast_engine.R")
source("tools/model_upgrade/sb8c_models.R")
source("tools/model_upgrade/sb8d_models.R")

ALL    <- 2012:2026
TEST   <- c(2018L, 2019L, 2021:2026)
FIT0   <- 2015L
SKIP   <- 2020L
N_BOOT <- 2000L
N_BOOT_CAL <- 500L
TOL    <- 2e-5            # an on/off switch (in-season update) must beat "off" by this much
SHIP_TOL <- 1e-4          # revised ship rule: no season worse than the baseline by more than this
set.seed(228)
train_seasons <- function(T) sb8c_train_seasons(T, FIT0, SKIP)
t0 <- Sys.time()
say <- function(...) cat(sprintf("[%5.0fs] ", as.numeric(Sys.time() - t0, units = "secs")), ..., "\n", sep = "")

G <- readRDS(file.path(MU_DIR, "sb8c_games.rds"))
REG <- G$game_type == "R"

# ---- data --------------------------------------------------------------------------
dat  <- lapply(ALL, hs_load_season); names(dat) <- ALL
prep <- lapply(dat, fe_prepare);     names(prep) <- ALL
reg  <- hs_register(); birth <- setNames(reg$birth, as.character(reg$mlbam))
n_games <- sapply(prep, `[[`, "n")
engine_check <- sapply(c("2019", "2026"), function(s) fe_check_against_production(dat[[s]]))
stopifnot(all(engine_check < 1e-4))
say("data loaded; fast engine still matches production (max ", max(engine_check), ")")

DEF <- fe_default_par()
with_hfa <- function(h) { p <- DEF; p$hfa <- h; p }

# A chain over every season; `par_fn(s)` settings, `init_fn(s, prev_final)` start ratings.
chain <- function(par_fn = function(s) DEF, n0 = Inf, init_fn = function(s, prev) fe_carry(prev, 0.5), seasons = ALL) {
  out <- list(); prev <- NULL
  for (s in seasons) { sc <- as.character(s)
    r <- fe_run(prep[[sc]], par_fn(s), init_fn(s, prev), NULL, n0); out[[sc]] <- r; prev <- r$final }
  out
}
sse_of <- function(ch) sapply(names(ch), function(s) sum((ch[[s]]$games$p - prep[[s]]$home_won)^2))
tb <- function(sse, T) { s <- intersect(as.character(train_seasons(T)), names(sse)); sum(sse[s]) / sum(n_games[s]) }

# ---- Test A and 1a ----------------------------------------------------------------
A   <- chain();                         sse_A   <- sse_of(A)
H20 <- chain(function(s) with_hfa(20)); sse_H20 <- sse_of(H20)
chkA <- max(abs(unlist(lapply(as.character(TEST), function(s) {
  g <- G[G$season == as.integer(s) & REG, ]; A[[s]]$games$p[match(g$game_pk, A[[s]]$games$game_pk)] - g$p_A }))))
stopifnot(chkA < 1e-9)
say("Test A reproduces the saved SB-8c predictions (max diff ", signif(chkA, 2), ")")

# ---- 1b: per-season home advantage --------------------------------------------------
h_est <- setNames(sapply(as.character(ALL), function(s) hfa_season_estimate(A[[s]]$games, prep[[s]]$home_won, DEF)), ALL)
LAM_H <- c(0, 0.25, 0.5, 0.75, 1)
N0    <- c(Inf, 8000, 4000, 2000, 1000)
hb_fn <- function(lam) function(s) with_hfa(hfa_prior(h_est, s, lam, SKIP, DEF$hfa))
hb <- lapply(LAM_H, function(l) chain(hb_fn(l))); names(hb) <- LAM_H
hb_sse <- lapply(hb, sse_of)
step1b <- lapply(TEST, function(T) {
  b <- sapply(hb_sse, tb, T = T); lam <- LAM_H[which.min(b)]
  list(lambda = lam, hfa = hfa_prior(h_est, T, lam, SKIP, DEF$hfa), train_brier = setNames(b, LAM_H))
}); names(step1b) <- TEST
hbu <- list()
for (lam in unique(sapply(step1b, `[[`, "lambda"))) for (n0 in N0[-1])
  hbu[[paste(lam, n0)]] <- chain(hb_fn(lam), n0)
step1bu <- lapply(TEST, function(T) {
  lam <- step1b[[as.character(T)]]$lambda
  b <- c(tb(hb_sse[[as.character(lam)]], T), sapply(N0[-1], function(n0) tb(sse_of(hbu[[paste(lam, n0)]]), T)))
  k <- which.min(b); if (b[1] - b[k] <= TOL) k <- 1L
  list(lambda = lam, n0 = N0[k], train_brier = setNames(b, N0))
}); names(step1bu) <- TEST
say("1b fitted: lambda ", paste(sapply(step1b, `[[`, "lambda"), collapse = " "),
    "; in-season n0 ", paste(sapply(step1bu, `[[`, "n0"), collapse = " "))

# ---- base for test 2 -------------------------------------------------------------
base_train <- t(sapply(TEST, function(T) c(test_A = tb(sse_A, T), h20 = tb(sse_H20, T))))
rownames(base_train) <- TEST
pooled_reg <- function(ch) { s <- as.character(TEST); sum(sse_of(ch)[s]) / sum(n_games[s]) }
base_is_1a <- pooled_reg(H20) < pooled_reg(A)
BASE <- if (base_is_1a) H20 else A
BPAR <- if (base_is_1a) with_hfa(20) else DEF
say("base for test 2: ", if (base_is_1a) "1a (home advantage 20)" else "Test A")

# ---- seeds (as SB-8c step 5, carry feature from the base chain) ---------------------
lines <- function(s) if (s >= min(ALL)) dat[[as.character(s)]] else NULL
team_proj <- do.call(rbind, lapply(FIT0:max(ALL), function(s) {
  ro <- readRDS(file.path(MU_DIR, "rosters", sprintf("opening_%d.rds", s)))
  tp <- mc_team_projection(mc_project(s, lines, birth), ro); tp$season <- s; tp }))
season_winpct <- function(s) { P <- prep[[as.character(s)]]
  sapply(P$teams, function(t) { ti <- match(t, P$teams); mean(c(P$home_won[P$h == ti], 1 - P$home_won[P$a == ti])) }) }
team_tab <- do.call(rbind, lapply(FIT0:max(ALL), function(s) {
  prev <- BASE[[as.character(s - 1)]]$final; P <- prep[[as.character(s)]]; wp <- season_winpct(s)
  tp <- team_proj[team_proj$season == s, ]
  data.frame(season = s, team = P$teams, carry_dev = unname(prev[P$teams] - mean(prev)),
             off_runs = tp$off_runs[match(P$teams, as.character(tp$team_id))],
             pit_runs = tp$pit_runs[match(P$teams, as.character(tp$team_id))],
             target_dev = unname(400 * log10(wp / (1 - wp)))) }))
SEEDED <- setdiff(2016:max(ALL), SKIP)            # seasons with at least one earlier fitting season
pred_dev <- list(); seed_coef <- list()
for (s in SEEDED) {
  f <- lm(target_dev ~ carry_dev + off_runs + pit_runs, data = team_tab[team_tab$season %in% train_seasons(s), ])
  te <- team_tab[team_tab$season == s, ]
  pred_dev[[as.character(s)]] <- setNames(unname(predict(f, te)), te$team); seed_coef[[as.character(s)]] <- as.list(coef(f))
}
open_base <- lapply(setNames(SEEDED, SEEDED), function(s) fe_carry(BASE[[as.character(s - 1)]]$final, 0.5))

# ---- 2a: shrunk seed as the opening rating ----------------------------------------
LAM_S <- seq(0.3, 1.0, 0.1)
run2a <- lapply(LAM_S, function(l) lapply(setNames(SEEDED, SEEDED), function(s)
  fe_run(prep[[as.character(s)]], BPAR, 1500 + l * pred_dev[[as.character(s)]], NULL)))
names(run2a) <- LAM_S
sse2a <- lapply(run2a, sse_of)
step2a <- lapply(TEST, function(T) { b <- sapply(sse2a, tb, T = T)
  list(lambda = LAM_S[which.min(b)], train_brier = setNames(b, LAM_S)) }); names(step2a) <- TEST
say("2a fitted: lambda ", paste(sapply(step2a, `[[`, "lambda"), collapse = " "))

# ---- 2b / 2ab: decaying seed offset ------------------------------------------------
gp <- lapply(setNames(SEEDED, SEEDED), function(s) games_played_before(prep[[as.character(s)]]))
W0  <- c(0, 0.25, 0.5, 0.75, 1)
TAU <- c(10, 20, 40, 80, 160)
WT  <- expand.grid(w0 = W0, tau = TAU); WT <- WT[!(WT$w0 == 0 & WT$tau != TAU[1]), ]
off_p <- function(run, s, d, w0, tau) { P <- prep[[as.character(s)]]; g <- gp[[as.character(s)]]
  seed_offset_prob(run$games$p, P$teams[P$h], P$teams[P$a], g$nh, g$na, d, w0, tau) }
off_sse <- function(run_of, d_of, w0, tau) sapply(setNames(as.character(SEEDED), SEEDED), function(s)
  sum((off_p(run_of(s), as.integer(s), d_of(s), w0, tau) - prep[[s]]$home_won)^2))
d2b <- function(s) 1500 + pred_dev[[as.character(s)]] - open_base[[as.character(s)]][names(pred_dev[[as.character(s)]])]
sse2b <- lapply(seq_len(nrow(WT)), function(j) off_sse(function(s) BASE[[s]], d2b, WT$w0[j], WT$tau[j]))
step2b <- lapply(TEST, function(T) { b <- sapply(sse2b, tb, T = T); j <- which.min(b)
  list(w0 = WT$w0[j], tau = WT$tau[j], train_brier = min(b)) }); names(step2b) <- TEST
step2ab <- lapply(TEST, function(T) {
  lam <- step2a[[as.character(T)]]$lambda
  d2ab <- function(s) (1 - lam) * pred_dev[[as.character(s)]]
  b <- sapply(seq_len(nrow(WT)), function(j) tb(off_sse(function(s) run2a[[as.character(lam)]][[s]], d2ab, WT$w0[j], WT$tau[j]), T))
  j <- which.min(b); list(lambda = lam, w0 = WT$w0[j], tau = WT$tau[j], train_brier = min(b))
}); names(step2ab) <- TEST
say("2b fitted: ", paste(sapply(step2b, function(x) paste0(x$w0, "/", x$tau)), collapse = " "),
    "; 2ab: ", paste(sapply(step2ab, function(x) paste0(x$lambda, ":", x$w0, "/", x$tau)), collapse = " "))

# ---- per-game predictions for the test seasons -----------------------------------
pick <- function(g, run, hfa_post) {
  p <- run$games$p[match(g$game_pk, run$games$game_pk)]; post <- g$game_type != "R"
  if (any(post)) p[post] <- co_postseason_prob(run$final[as.character(g$home_team_id[post])],
                                               run$final[as.character(g$away_team_id[post])], hfa_post)
  p }
pick_off <- function(g, run, hfa_post, s, d, w0, tau) {
  p <- pick(g, run, hfa_post); P <- prep[[as.character(s)]]; gpS <- gp[[as.character(s)]]
  i <- match(g$game_pk, P$game_pk); post <- g$game_type != "R"
  nh <- gpS$nh[i]; na <- gpS$na[i]
  nh[post] <- gpS$total[as.character(g$home_team_id[post])]; na[post] <- gpS$total[as.character(g$away_team_id[post])]
  seed_offset_prob(p, g$home_team_id, g$away_team_id, nh, na, d, w0, tau) }
for (col in c("p_1a", "p_1b", "p_1bu", "p_2a", "p_2b", "p_2ab")) G[[col]] <- NA_real_
for (T in TEST) {
  Tc <- as.character(T); i <- which(G$season == T); g <- G[i, ]
  G$p_1a[i] <- pick(g, H20[[Tc]], 20)
  hT <- step1b[[Tc]]$hfa
  G$p_1b[i] <- pick(g, hb[[as.character(step1b[[Tc]]$lambda)]][[Tc]], hT)
  u <- step1bu[[Tc]]
  ru <- if (is.finite(u$n0)) hbu[[paste(u$lambda, u$n0)]][[Tc]] else hb[[as.character(u$lambda)]][[Tc]]
  G$p_1bu[i] <- pick(g, ru, ru$final_hfa)
  la <- step2a[[Tc]]$lambda
  G$p_2a[i] <- pick(g, run2a[[as.character(la)]][[Tc]], BPAR$hfa)
  b <- step2b[[Tc]]
  G$p_2b[i] <- pick_off(g, BASE[[Tc]], BPAR$hfa, T, d2b(T), b$w0, b$tau)
  ab <- step2ab[[Tc]]
  G$p_2ab[i] <- pick_off(g, run2a[[as.character(ab$lambda)]][[Tc]], BPAR$hfa, T, (1 - ab$lambda) * pred_dev[[Tc]], ab$w0, ab$tau)
}
stopifnot(!anyNA(G[c("p_1a", "p_1b", "p_1bu", "p_2a", "p_2b", "p_2ab")]))

# ---- 3: penalised calibration step ------------------------------------------------
brier <- function(p, y) mean((p - y)^2)
NEW12 <- c("1a" = "p_1a", "1b" = "p_1b", "1bu" = "p_1bu", "2a" = "p_2a", "2b" = "p_2b", "2ab" = "p_2ab")
best12 <- names(NEW12)[which.min(sapply(NEW12, function(m) brier(G[[m]][REG], G$home_won[REG])))]
PCAL_GRID <- c(0, 100, 300, 1000, 3000, 10000, Inf)
G$early <- G$split == "mar_may"
calibrate <- function(col) {
  d <- data.frame(season = G$season[REG], p = G[[col]][REG], y = G$home_won[REG], early = G$early[REG])
  out <- rep(NA_real_, nrow(G)); fits <- list()
  for (T in TEST) {
    ch <- pcal_choose_lambda(d, T, PCAL_GRID); tr <- d[d$season < T, ]
    f <- pcal_fit(tr$p, tr$y, tr$early, ch$lambda); i <- G$season == T
    out[i] <- pcal_apply(f, G[[col]][i], G$early[i])
    fits[[as.character(T)]] <- list(lambda = ch$lambda, fit = as.list(f), validation_sse = as.list(ch$score))
  }
  list(p = out, fits = fits)
}
CAL_ON <- c(best = NEW12[[best12]], stack = "p_6", step2 = "p_2")
cal <- lapply(CAL_ON, calibrate)
G$p_3best <- cal$best$p; G$p_3stack <- cal$stack$p; G$p_3step2 <- cal$step2$p
saveRDS(G, file.path(MU_DIR, "sb8d_games.rds"))
say("calibration step fitted (best of 1-2: ", best12, ")")

# ---- metrics -------------------------------------------------------------------------
clip <- function(p) pmin(pmax(p, 1e-4), 1 - 1e-4)
logloss <- function(p, y) { p <- pmin(pmax(p, 1e-6), 1 - 1e-6); -mean(y * log(p) + (1 - y) * log(1 - p)) }
calib <- function(p, y) { X <- cbind(1, qlogis(clip(p)))
  unname(suppressWarnings(glm.fit(X, y, family = binomial()))$coefficients) }
murphy <- function(p, y, bins = 10) {             # as calibration_sb8c.R
  b <- cut(p, unique(quantile(p, seq(0, 1, length.out = bins + 1))), include.lowest = TRUE)
  n <- tapply(y, b, length); pb <- tapply(p, b, mean); ob <- tapply(y, b, mean); ybar <- mean(y)
  c(rel = sum(n * (pb - ob)^2) / length(y), res = sum(n * (ob - ybar)^2) / length(y), unc = ybar * (1 - ybar),
    ece = sum(n * abs(pb - ob)) / length(y)) }
summ <- function(p, y, rec, ci = FALSE) {
  cb <- calib(p, y); m <- murphy(p, y)
  o <- list(n = length(y), brier = brier(p, y), log_loss = logloss(p, y), bss_coin = 1 - brier(p, y) / 0.25,
            bss_record = 1 - brier(p, y) / brier(rec, y), in_the_large = mean(p) - mean(y),
            calib_intercept = cb[1], calib_slope = cb[2], reliability = m[["rel"]], resolution = m[["res"]],
            ece = m[["ece"]], sharpness_sd = sd(p))
  if (ci) { bt <- replicate(N_BOOT_CAL, { i <- sample.int(length(y), replace = TRUE); calib(p[i], y[i]) })
    o$calib_intercept_ci <- unname(quantile(bt[1, ], c(.025, .975))); o$calib_slope_ci <- unname(quantile(bt[2, ], c(.025, .975))) }
  o }

MODELS <- c(production = "p_prod", test_A = "p_A", t1a_hfa20 = "p_1a", t1b_hfa_prior = "p_1b",
            t1bu_hfa_prior_inseason = "p_1bu", t2a_seed_shrunk = "p_2a", t2b_seed_decay = "p_2b",
            t2ab_seed_shrunk_decay = "p_2ab", t3_cal_best = "p_3best", sb8c_step2_settings = "p_2",
            t3_cal_step2 = "p_3step2", sb8c_stack = "p_6", t3_cal_stack = "p_3stack")
CANDS <- setdiff(names(MODELS), c("production", "test_A"))
boot_many <- function(i) {
  y <- G$home_won[i]
  sq <- sapply(MODELS, function(m) (G[[m]][i] - y)^2); colnames(sq) <- names(MODELS)
  cmp <- list(); for (m in c("test_A", CANDS)) cmp[[paste0(m, "|vs_production")]] <- sq[, m] - sq[, "production"]
  for (m in CANDS) cmp[[paste0(m, "|vs_test_A")]] <- sq[, m] - sq[, "test_A"]
  cmp[["t3_cal_stack|vs_sb8c_stack"]] <- sq[, "t3_cal_stack"] - sq[, "sb8c_stack"]
  cmp[["t3_cal_step2|vs_sb8c_step2_settings"]] <- sq[, "t3_cal_step2"] - sq[, "sb8c_step2_settings"]
  cmp[["t3_cal_best|vs_uncalibrated"]] <- sq[, "t3_cal_best"] - (G[[CAL_ON[["best"]]]][i] - y)^2
  D <- do.call(cbind, cmp); n <- nrow(D); B <- matrix(NA_real_, N_BOOT, ncol(D))
  for (b in seq_len(N_BOOT)) B[b, ] <- colMeans(D[sample.int(n, replace = TRUE), , drop = FALSE])
  out <- list()
  for (j in seq_len(ncol(D))) out[[colnames(D)[j]]] <- list(diff = mean(D[, j]), lo95 = unname(quantile(B[, j], 0.025)),
                                                            hi95 = unname(quantile(B[, j], 0.975)))
  out }
scopes <- list()
for (ts in c(as.character(TEST), "pooled")) {
  sea <- if (ts == "pooled") TEST else as.integer(ts)
  for (sp in c("regular", "mar_may", "jun_on", "postseason")) {
    i <- G$season %in% sea & (if (sp == "regular") REG else G$split == sp)
    if (!any(i)) next
    y <- G$home_won[i]; rec <- G$p_record[i]; ci <- ts == "pooled"
    m <- list(home_record = summ(rec, y, rec))
    for (nm in names(MODELS)) m[[nm]] <- summ(G[[MODELS[[nm]]]][i], y, rec, ci)
    scopes[[paste(ts, sp, sep = "/")]] <- list(metrics = m, deltas = boot_many(which(i)))
  }
  say("scope ", ts, " done")
}

# ---- ship rule (revised) ---------------------------------------------------------
rule <- function(pooled, per) list(pooled = pooled, worst_season = names(per)[which.max(per)], worst_season_diff = max(per),
                                   seasons_worse_than_tolerance = names(per)[per > SHIP_TOL],
                                   passes = pooled$hi95 < 0 && all(per <= SHIP_TOL))
ship_one <- function(sc, key) rule(sc[["pooled/regular"]]$deltas[[key]],
  sapply(as.character(TEST), function(s) sc[[paste0(s, "/regular")]]$deltas[[key]]$diff))
ship <- list()
for (m in CANDS) ship[[m]] <- list(vs_test_A = ship_one(scopes, paste0(m, "|vs_test_A")),
                                   vs_production = ship_one(scopes, paste0(m, "|vs_production")))
ship[["test_A"]] <- list(vs_production = ship_one(scopes, "test_A|vs_production"))
s8 <- jsonlite::fromJSON("docs/research/model_upgrade_sb8c_results.json", simplifyVector = FALSE)$scopes
ship_sb8c <- list()
for (m in c("test_A", "step1_pitcher_prior", "step2_tuned_settings", "step4_runs_model", "step5_preseason_seed",
            "step5_carry_regression", "step6_stack")) {
  ship_sb8c[[m]] <- list(vs_production = ship_one(s8, paste0(m, "|vs_production")))
  if (m != "test_A") ship_sb8c[[m]]$vs_test_A <- ship_one(s8, paste0(m, "|vs_test_A"))
}

per_season_calib <- lapply(MODELS, function(col) do.call(rbind, lapply(TEST, function(T) {
  i <- G$season == T & REG; cb <- calib(G[[col]][i], G$home_won[i])
  data.frame(season = T, intercept = cb[1], slope = cb[2]) })))

out <- list(generated_by = "tools/model_upgrade/evaluate_sb8d.R", test_seasons = TEST, fit_first_season = FIT0,
            excluded_season = SKIP, n_boot = N_BOOT, n_boot_calibration = N_BOOT_CAL, ship_tolerance = SHIP_TOL,
            switch_tolerance = TOL, fast_engine_max_abs_diff_vs_production = as.list(engine_check),
            test_A_reproduction_max_diff = chkA,
            fitted = list(
              hfa_season_estimates = as.list(h_est),
              t1b = step1b, t1bu = step1bu, t1b_lambda_grid = LAM_H, t1bu_n0_grid = N0,
              base_for_test2 = if (base_is_1a) "1a" else "test_A", base_train_brier = base_train,
              seed_coefficients = seed_coef, t2a = step2a, t2a_lambda_grid = LAM_S,
              t2b = step2b, t2ab = step2ab, t2b_grid = list(w0 = W0, tau = TAU),
              t3_best_of_1_2 = best12, t3_lambda_grid = PCAL_GRID, t3 = lapply(cal, `[[`, "fits")),
            scopes = scopes, per_season_calibration = per_season_calib,
            ship_rule = ship, ship_rule_sb8c_rescored = ship_sb8c)
writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 7, pretty = TRUE, null = "null", na = "null"),
           "docs/research/model_upgrade_sb8d_results.json")

# ---- console summary ----------------------------------------------------------------
cat("\nSeason home-edge estimates:\n"); print(round(h_est, 1))
for (sp in c("regular", "mar_may", "jun_on", "postseason")) {
  cat(sprintf("\n== pooled/%s ==\n", sp)); sc <- scopes[[paste0("pooled/", sp)]]
  for (nm in names(MODELS)) { r <- sc$metrics[[nm]]
    cat(sprintf("%-26s brier=%.5f ll=%.5f int=%+.3f slope=%.2f REL=%.1f RES=%.1f ece=%.4f\n", nm, r$brier, r$log_loss,
                r$calib_intercept, r$calib_slope, r$reliability * 1e4, r$resolution * 1e4, r$ece)) }
  for (k in names(sc$deltas)) { d <- sc$deltas[[k]]
    cat(sprintf("  %-46s %+.2f [%+.2f, %+.2f]\n", k, d$diff * 1e4, d$lo95 * 1e4, d$hi95 * 1e4)) }
}
cat("\nShip rule vs Test A (revised):\n")
for (m in CANDS) { r <- ship[[m]]$vs_test_A
  cat(sprintf("%-26s pass=%s worst=%s %+.2f\n", m, r$passes, r$worst_season, r$worst_season_diff * 1e4)) }
cat("\nSB-8c re-scored vs Test A:\n")
for (m in names(ship_sb8c)) { r <- ship_sb8c[[m]]$vs_test_A %||% ship_sb8c[[m]]$vs_production
  cat(sprintf("%-26s pass=%s worst=%s %+.2f\n", m, r$passes, r$worst_season, r$worst_season_diff * 1e4)) }
say("done")
