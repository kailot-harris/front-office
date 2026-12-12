# ==============================================================================
# tools/model_upgrade/evaluate_sb8e.R -- SB-8e (MLB-Analytics#229). Research only.
#
# Decaying K and per-ballpark home advantage, on top of the baseline = Test A
# plus the SB-8c step 2 settings (fitted walk-forward per fold, read from
# docs/research/model_upgrade_sb8c_results.json and reproduced here exactly).
# Walk-forward over test seasons 2018, 2019, 2021-2026; every choice for test
# season T uses seasons before T only (2020 never trains or scores).
#
#   t1   K_n = K_base (1 + a exp(-n / tau)), n = the team's games before this
#        game; a, tau and K_base fitted per fold (a = 0 = no change)
#   t1v  the same with a scaled per team by how far its opening rating was
#        regressed (mean 1)
#   t2a  home advantage = league value + park deviation from all earlier
#        seasons pooled, shrunk toward 0 (shrinkage n0 fitted per fold)
#   t2b  2a with earlier seasons down-weighted by a half-life
#   t2c  2b plus breaks (new park key, or a sourced change in pk_changes());
#        seasons before a break get a fitted discount (0 = full reset)
#   t2d  2c plus an in-season per-park update from earlier dates (strong prior;
#        must beat "off" by TOL on training seasons)
#   combo  each fold's better test-1 setting with its best test-2 setting
#
# Park keys: Retrosheet site (2012-2021); API venue (2022 on) mapped to the
# same key through the 2022-2025 seasons both sources cover.
#
# Writes docs/research/model_upgrade_sb8e_results.json and
# cache/model_upgrade/sb8e_games.rds.
#
# Retrosheet: The information used here was obtained free of charge from and is
# copyrighted by Retrosheet. Interested parties may contact Retrosheet at
# "www.retrosheet.org". Player ids via the Chadwick Baseball Bureau register
# (ODC-By).
#
# Usage: Rscript --vanilla tools/model_upgrade/evaluate_sb8e.R
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite) })
source("config.R")
source("tools/model_upgrade/pregame_features.R")
source("tools/model_upgrade/carryover.R"); co_load_engine()
source("tools/model_upgrade/history.R")
source("tools/model_upgrade/fast_engine.R")
source("tools/model_upgrade/sb8c_models.R")
source("tools/model_upgrade/sb8e_models.R")

ALL    <- 2012:2026
TEST   <- c(2018L, 2019L, 2021:2026)
FIT0   <- 2015L
SKIP   <- 2020L
N_BOOT <- 2000L
N_BOOT_CAL <- 500L
TOL    <- 2e-5            # an on/off switch (2d in-season update) must beat "off" by this much
SHIP_TOL <- 1e-4          # ship rule: no season worse than the baseline by more than this
MIN_GAMES <- 81           # a park needs this much history to leave the league value
set.seed(229)
train_seasons <- function(T) sb8c_train_seasons(T, FIT0, SKIP)
t0 <- Sys.time()
say <- function(...) cat(sprintf("[%5.0fs] ", as.numeric(Sys.time() - t0, units = "secs")), ..., "\n", sep = "")

G <- readRDS(file.path(MU_DIR, "sb8c_games.rds"))
G <- G[, c("game_pk", "season", "game_type", "official_date", "home_team_id", "away_team_id", "home_won",
           "p_prod", "p_A", "p_2", "p_record", "split")]
REG <- G$game_type == "R"

# ---- data --------------------------------------------------------------------------
dat  <- lapply(ALL, hs_load_season); names(dat) <- ALL
prep <- lapply(dat, fe_prepare);     names(prep) <- ALL
n_games <- sapply(prep, `[[`, "n")
engine_check <- sapply(c("2019", "2026"), function(s) fe_check_against_production(dat[[s]]))
stopifnot(all(engine_check < 1e-4))
say("data loaded; fast engine still matches production (max ", max(engine_check), ")")

# ---- park keys -----------------------------------------------------------------------
RETRO <- ALL[ALL < HS_API_FIRST]
API   <- ALL[ALL >= HS_API_FIRST]
OVERLAP <- intersect(API, as.integer(list.files(HS_RETRO_DIR, pattern = "^[0-9]{4}$")))
vmap <- pk_venue_map(OVERLAP, function(y) dat[[as.character(y)]]$schedule)
bp <- utils::read.csv(file.path(HS_RETRO_DIR, "bio", "ballparks0.csv"), colClasses = "character")
park_name <- function(k) { nm <- trimws(bp$name[match(k, bp$site)]); ifelse(is.na(nm), k, nm) }
KEY <- character(0)
for (s in ALL) {
  sch <- dat[[as.character(s)]]$schedule
  k <- if (s %in% RETRO) { r <- pk_retro_sites(s); r$site[match(sch$game_pk, r$game_pk)] } else pk_api_key(sch$venue_id, vmap)
  stopifnot(!anyNA(k))
  KEY[as.character(sch$game_pk)] <- k
}
for (s in names(prep)) prep[[s]]$key <- unname(KEY[as.character(prep[[s]]$game_pk)])
G$key <- unname(KEY[as.character(G$game_pk)]); stopifnot(!anyNA(G$key))
key_table <- do.call(rbind, lapply(ALL, function(s) { P <- prep[[as.character(s)]]
  data.frame(key = P$key, season = s, team = P$teams[P$h]) }))
key_summary <- do.call(rbind, lapply(split(key_table, key_table$key), function(d) {
  tm <- sort(table(d$team), decreasing = TRUE)
  data.frame(key = d$key[1], name = park_name(d$key[1]), first = min(d$season), last = max(d$season),
             regular_games = nrow(d), main_home_team_id = names(tm)[1],
             api_venue_ids = paste(vmap$venue_id[vmap$site == d$key[1]], collapse = ";"))
}))
rownames(key_summary) <- NULL
CH <- pk_changes()
stopifnot(all(CH$site %in% key_summary$key), all(nzchar(CH$source)))
say("park keys: ", nrow(key_summary), " keys, ", nrow(vmap), " API venues mapped")

# ---- fold configurations (SB-8c step 2) ----------------------------------------------
DEF <- fe_default_par()
S2 <- jsonlite::fromJSON("docs/research/model_upgrade_sb8c_results.json", simplifyVector = FALSE)$step2_settings
cfg_par <- function(cf) { p <- DEF; for (nm in c("k", "hfa", "rest", "blend", "w_pitcher", "w_team")) p[[nm]] <- cf[[nm]]; p }
cfg_key <- function(cf) paste(unlist(cf[c("k", "hfa", "rest", "blend", "w_pitcher", "w_team", "kept", "R")]), collapse = "|")
FOLD_CFG <- lapply(as.character(TEST), function(T) S2[[T]]); names(FOLD_CFG) <- TEST
CFGS <- unique(lapply(FOLD_CFG, function(cf) cf[c("k", "hfa", "rest", "blend", "w_pitcher", "w_team", "kept", "R")]))
names(CFGS) <- sapply(CFGS, cfg_key)
fold_ck <- sapply(FOLD_CFG, cfg_key)
priors <- lapply(unique(sapply(CFGS, `[[`, "R")), function(R) setNames(lapply(ALL, function(s) pm_pitcher_prior(prep, s, R)), ALL))
names(priors) <- unique(sapply(CFGS, `[[`, "R"))

# ---- chains ---------------------------------------------------------------------------
# opts: kbase (NA = fold k), a, tau, variant, t2 = list(n0, hl, disc) or NULL, pn0 (Inf = no 2d)
OFF <- list(kbase = NA, a = 0, tau = 10, variant = FALSE, t2 = NULL, pn0 = Inf)
opt <- function(...) { o <- OFF; a <- list(...); o[names(a)] <- a; o }
okey <- function(ck, o) paste(ck, o$kbase, o$a, o$tau, o$variant,
                              if (is.null(o$t2)) "none" else paste(unlist(o$t2), collapse = ","), o$pn0, sep = "#")
ST <- list()           # per config: per-park per-season residual stats from the base chain
DEVM <- new.env()
dev_for <- function(ck, s, t2) {
  k <- paste(ck, s, paste(unlist(t2), collapse = ","))
  if (is.null(DEVM[[k]])) assign(k, pk_deviation(ST[[ck]], s, t2$n0, t2$hl, t2$disc, CH, MIN_GAMES), envir = DEVM)
  DEVM[[k]]
}
chain <- function(ck, o, keep = FALSE) {
  cf <- CFGS[[ck]]; par <- cfg_par(cf); if (!is.na(o$kbase)) par$k <- o$kbase
  out <- list(sse = setNames(numeric(length(ALL)), ALL), seasons = list()); prev <- NULL
  for (s in ALL) { sc <- as.character(s); P <- prep[[sc]]
    off <- NULL; dv <- NULL
    if (!is.null(o$t2)) { dv <- dev_for(ck, s, o$t2)$dev; off <- unname(dv[P$key]); off[is.na(off)] <- 0 }
    pk <- NULL; ukeys <- NULL
    if (is.finite(o$pn0)) { ukeys <- unique(P$key); pk <- match(P$key, ukeys) }
    ks <- if (o$variant) pk_regress_scale(prev, cf$kept) else NULL
    r <- fe_run(P, par, fe_carry(prev, cf$kept), priors[[as.character(cf$R)]][[sc]], Inf,
                k_a = o$a, k_tau = o$tau, k_scale = ks, hfa_off = off, park = pk, park_n0 = o$pn0)
    out$sse[sc] <- sum((r$games$p - P$home_won)^2)
    if (keep) out$seasons[[sc]] <- list(game_pk = P$game_pk, p = r$games$p, off = r$games$hfa_off, final = r$final,
                                        hfa = par$hfa, dev = dv,
                                        park_add = if (!is.null(ukeys)) setNames(r$final_park_add, ukeys) else NULL)
    prev <- r$final
  }
  out
}
MEMO <- new.env()
sse_of <- function(ck, o) { k <- okey(ck, o); if (is.null(MEMO[[k]])) assign(k, chain(ck, o)$sse, envir = MEMO); MEMO[[k]] }
train_brier <- function(sse, T) { s <- as.character(train_seasons(T)); sum(sse[s]) / sum(n_games[s]) }

# base chains and park stats per configuration
BASE <- lapply(names(CFGS), function(ck) chain(ck, OFF, keep = TRUE)); names(BASE) <- names(CFGS)
for (ck in names(CFGS)) {
  B <- BASE[[ck]]$seasons
  ST[[ck]] <- do.call(rbind, lapply(ALL, function(s) { sc <- as.character(s); P <- prep[[sc]]
    pk_season_stats(B[[sc]]$p, P$home_won, P$key, s) }))
  assign(okey(ck, OFF), BASE[[ck]]$sse, envir = MEMO)
}

# predictions for one test season from a kept chain
predict_season <- function(ch, T) {
  Tc <- as.character(T); s <- ch$seasons[[Tc]]; i <- which(G$season == T)
  g <- G[i, ]; reg <- g$game_type == "R"
  p <- s$p[match(g$game_pk, s$game_pk)]
  if (any(!reg)) {
    h <- s$hfa + (if (is.null(s$dev)) 0 else { d <- unname(s$dev[g$key[!reg]]); d[is.na(d)] <- 0; d }) +
      (if (is.null(s$park_add)) 0 else { d <- unname(s$park_add[g$key[!reg]]); d[is.na(d)] <- 0; d })
    p[!reg] <- co_postseason_prob(s$final[as.character(g$home_team_id[!reg])], s$final[as.character(g$away_team_id[!reg])], h)
  }
  list(i = i, p = p)
}
fill <- function(col, picks) {           # picks: per fold list(ck, o)
  G[[col]] <<- NA_real_
  for (T in TEST) { pc <- picks[[as.character(T)]]
    pr <- predict_season(chain(pc$ck, pc$o, keep = TRUE), T); G[[col]][pr$i] <<- pr$p }
}

# baseline reproduction
fill("p_base", lapply(setNames(as.list(TEST), TEST), function(T) list(ck = fold_ck[[as.character(T)]], o = OFF)))
chk_base <- max(abs(G$p_base - G$p_2))
stopifnot(chk_base < 1e-9)
say("baseline reproduces SB-8c step 2 (max diff ", signif(chk_base, 3), ")")

choose <- function(T, grid) {           # grid: list of opts; first is the simplest
  ck <- fold_ck[[as.character(T)]]
  sc <- sapply(grid, function(o) train_brier(sse_of(ck, o), T))
  on <- which(sapply(grid, function(o) o$a > 0 || !is.null(o$t2) || is.finite(o$pn0)))
  jo <- on[which.min(sc[on])]
  j <- which.min(sc); list(ck = ck, o = grid[[j]], train_brier = sc[[j]], train_brier_base = train_brier(sse_of(ck, OFF), T),
                           on = list(ck = ck, o = grid[[jo]], train_brier = sc[[jo]], train_brier_base = train_brier(sse_of(ck, OFF), T)))
}

# ---- test 1: decaying K ------------------------------------------------------------------
KB  <- c(2.5, 3, 4, 5); AA <- c(0, 0.5, 1, 2, 3); TAU <- c(5, 10, 20, 40)
grid1 <- function(variant) { g <- list()
  for (kb in KB) for (a in AA) for (tau in if (a == 0) 10 else TAU)
    g[[length(g) + 1]] <- opt(kbase = kb, a = a, tau = if (a == 0) 10 else tau, variant = variant && a > 0)
  g }
first_base <- function(g, T) {           # put the fold's own K with a = 0 (the baseline) first, so ties keep it
  k0 <- FOLD_CFG[[as.character(T)]]$k
  j <- which(sapply(g, function(o) o$a == 0 && o$kbase == k0)); c(g[j], g[-j]) }
sel1 <- list(); sel1v <- list()
for (T in TEST) { Tc <- as.character(T)
  sel1[[Tc]]  <- choose(T, first_base(grid1(FALSE), T))
  sel1v[[Tc]] <- choose(T, first_base(grid1(TRUE), T))
  say("test 1 fold ", T, ": K=", sel1[[Tc]]$o$kbase, " a=", sel1[[Tc]]$o$a, " tau=", sel1[[Tc]]$o$tau,
      " | variant K=", sel1v[[Tc]]$o$kbase, " a=", sel1v[[Tc]]$o$a, " tau=", sel1v[[Tc]]$o$tau)
}
fill("p_t1", sel1); fill("p_t1v", sel1v)
fill("p_t1_on", lapply(sel1, `[[`, "on"))           # supplementary: best a > 0 setting, forced on

# ---- test 2: park home advantage -----------------------------------------------------------
N0 <- c(Inf, 2592, 1296, 648, 324, 162, 81); HL <- c(Inf, 16, 8, 4, 2); DISC <- c(1, 0.5, 0.25, 0)
t2o <- function(n0, hl = Inf, disc = 1) if (is.infinite(n0)) OFF else opt(t2 = list(n0 = n0, hl = hl, disc = disc))
g2a <- lapply(N0, t2o)
g2b <- unlist(lapply(N0, function(n0) if (is.infinite(n0)) list(OFF) else lapply(HL, function(h) t2o(n0, h))), recursive = FALSE)
g2c <- unlist(lapply(N0, function(n0) if (is.infinite(n0)) list(OFF) else
  unlist(lapply(HL, function(h) lapply(DISC, function(d) t2o(n0, h, d))), recursive = FALSE)), recursive = FALSE)
PN0 <- c(Inf, 2000, 1000, 500, 250)
sel2 <- list(a = list(), b = list(), c = list(), d = list())
for (T in TEST) { Tc <- as.character(T)
  sel2$a[[Tc]] <- choose(T, g2a); sel2$b[[Tc]] <- choose(T, g2b); sel2$c[[Tc]] <- choose(T, g2c)
  base_o <- sel2$c[[Tc]]$o
  dg <- lapply(PN0, function(n) { o <- base_o; o$pn0 <- n; o })
  d <- choose(T, dg)
  if (d$train_brier > sel2$c[[Tc]]$train_brier - TOL) d <- c(sel2$c[[Tc]][c("ck", "o", "train_brier", "train_brier_base")])
  sel2$d[[Tc]] <- d
  f <- function(x) if (is.null(x$o$t2)) "off" else sprintf("n0=%s hl=%s disc=%s", x$o$t2$n0, x$o$t2$hl, x$o$t2$disc)
  say("test 2 fold ", T, ": 2a ", f(sel2$a[[Tc]]), " | 2b ", f(sel2$b[[Tc]]), " | 2c ", f(sel2$c[[Tc]]),
      " | 2d pn0=", sel2$d[[Tc]]$o$pn0)
}
fill("p_t2a", sel2$a); fill("p_t2b", sel2$b); fill("p_t2c", sel2$c); fill("p_t2d", sel2$d)
fill("p_t2c_on", lapply(sel2$c, `[[`, "on"))        # supplementary: best park setting, forced on
# training-Brier curve over the shrinkage n0 (2a, no decay), per fold
n0_curve <- lapply(setNames(as.list(TEST), TEST), function(T) { ck <- fold_ck[[as.character(T)]]
  b <- train_brier(sse_of(ck, OFF), T)
  setNames(as.list(sapply(g2a[-1], function(o) (b - train_brier(sse_of(ck, o), T)) * 1e4)), N0[-1]) })

# ---- combination ------------------------------------------------------------------------------
selc <- list()
for (T in TEST) { Tc <- as.character(T)
  b1 <- if (sel1v[[Tc]]$train_brier < sel1[[Tc]]$train_brier) sel1v[[Tc]] else sel1[[Tc]]
  c2 <- list(sel2$a[[Tc]], sel2$b[[Tc]], sel2$c[[Tc]], sel2$d[[Tc]])
  b2 <- c2[[which.min(sapply(c2, `[[`, "train_brier"))]]
  o <- b2$o; o[c("kbase", "a", "tau", "variant")] <- b1$o[c("kbase", "a", "tau", "variant")]
  selc[[Tc]] <- list(ck = b1$ck, o = o, train_brier = train_brier(sse_of(b1$ck, o), T),
                     train_brier_base = b1$train_brier_base, test1_from = if (identical(b1, sel1v[[Tc]])) "t1v" else "t1")
}
fill("p_combo", selc)
stopifnot(!anyNA(G[c("p_base", "p_t1", "p_t1v", "p_t2a", "p_t2b", "p_t2c", "p_t2d", "p_combo", "p_t1_on", "p_t2c_on")]))
saveRDS(G, file.path(MU_DIR, "sb8e_games.rds"))
say("all candidates scored")

# ---- park deviations: latest fold, stability, noise ---------------------------------------------
LATEST <- max(TEST)
show_t2 <- function(x) if (is.null(x$o$t2)) list(n0 = "Inf (off)") else x$o$t2
park_fold <- function(T, t2) {          # deviations used for season T under t2 settings
  d <- pk_deviation(ST[[fold_ck[[as.character(T)]]]], T, t2$n0, t2$hl, t2$disc, CH, MIN_GAMES)
  data.frame(key = names(d$dev), dev = as.numeric(d$dev), lo95 = as.numeric(d$dev - 1.96 * d$se),
             hi95 = as.numeric(d$dev + 1.96 * d$se), raw = as.numeric(d$raw), raw_lo95 = as.numeric(d$raw - 1.96 * d$raw_se),
             raw_hi95 = as.numeric(d$raw + 1.96 * d$raw_se), raw_se = as.numeric(d$raw_se), games = as.numeric(d$games))
}
# report settings: the latest fold's 2c choice if it is on, else its best "on" setting
rep_t2 <- if (!is.null(sel2$c[[as.character(LATEST)]]$o$t2)) sel2$c[[as.character(LATEST)]]$o$t2 else sel2$c[[as.character(LATEST)]]$on$o$t2
latest <- park_fold(LATEST, rep_t2)
latest$name <- park_name(latest$key)
latest <- latest[latest$games >= MIN_GAMES, ]
latest$p_raw <- 2 * pnorm(-abs(latest$raw / latest$raw_se))
latest$p_holm <- p.adjust(latest$p_raw, "holm")
latest <- latest[order(-latest$raw), ]
# heterogeneity across parks (all earlier seasons, unweighted, no shrinkage), DerSimonian-Laird
het <- function(T) {
  d <- pk_deviation(ST[[fold_ck[[as.character(T)]]]], T, Inf, Inf, 1, NULL, MIN_GAMES)
  ok <- d$games >= 243; y <- d$raw[ok]; v <- d$raw_se[ok]^2; w <- 1 / v
  mu <- sum(w * y) / sum(w); Q <- sum(w * (y - mu)^2); df <- sum(ok) - 1
  tau2 <- max(0, (Q - df) / (sum(w) - sum(w^2) / sum(w)))
  list(season = T, parks = sum(ok), Q = Q, df = df, p_value = pchisq(Q, df, lower.tail = FALSE), tau_elo = sqrt(tau2),
       mean_raw = mu, median_raw_se = median(sqrt(v)))
}
heterogeneity <- lapply(TEST, het); names(heterogeneity) <- TEST
# split-half: parks' raw home edge in odd vs even seasons (2012-2025, 2020 out), no park changes in between ignored
half <- function(par_seasons, ck) { st <- ST[[ck]]; st <- st[st$season %in% par_seasons, ]
  R <- tapply(st$R, st$key, sum); W <- tapply(st$W, st$key, sum); n <- tapply(st$n, st$key, sum)
  data.frame(key = names(R), raw = ELO_PER_LOGIT * as.numeric(R / W), se = ELO_PER_LOGIT / sqrt(as.numeric(W)), n = as.numeric(n)) }
ck_latest <- fold_ck[[as.character(LATEST)]]
odd <- half(setdiff(seq(2013, 2025, 2), SKIP), ck_latest); even <- half(setdiff(seq(2012, 2024, 2), SKIP), ck_latest)
sh <- merge(odd, even, by = "key", suffixes = c("_odd", "_even")); sh <- sh[sh$n_odd >= 243 & sh$n_even >= 243, ]
ct <- cor.test(sh$raw_odd, sh$raw_even)
reliab <- function(x, se) max(0, 1 - mean(se^2) / var(x))      # share of the variation that is not noise
split_half <- list(parks = nrow(sh), cor = unname(ct$estimate), cor_ci = unname(ct$conf.int), p_value = ct$p.value,
                   reliability_odd = reliab(sh$raw_odd, sh$se_odd), reliability_even = reliab(sh$raw_even, sh$se_even),
                   sd_raw_odd = sd(sh$raw_odd), rms_se_odd = sqrt(mean(sh$se_odd^2)))
# fold-to-fold stability of the deviations each fold used
fold_dev <- lapply(TEST, function(T) { x <- sel2$c[[as.character(T)]]; if (is.null(x$o$t2)) x <- x$on
  if (is.null(x$o$t2)) NULL else { d <- park_fold(T, x$o$t2); setNames(d$dev, d$key)[d$games >= MIN_GAMES] } })
names(fold_dev) <- TEST
stab <- list()
for (j in seq_along(TEST)[-1]) { a <- fold_dev[[j - 1]]; b <- fold_dev[[j]]
  if (is.null(a) || is.null(b)) next
  k <- intersect(names(a), names(b)); if (length(k) < 5 || sd(a[k]) == 0 || sd(b[k]) == 0) next
  stab[[paste(TEST[j - 1], TEST[j], sep = "-")]] <- list(parks = length(k), cor = cor(a[k], b[k]), mean_abs_change = mean(abs(a[k] - b[k]))) }
real_parks <- het(LATEST)$p_value < 0.05 && split_half$p_value < 0.05 && split_half$cor > 0
say("park report done; heterogeneity p=", signif(het(LATEST)$p_value, 3), ", split-half r=", round(split_half$cor, 2))

# ---- test 3 diagnostic (only if park differences are real) ---------------------------------------
test3 <- NULL
if (real_parks) {
  ck <- ck_latest
  pf <- do.call(rbind, lapply(setdiff(ALL[ALL < LATEST], SKIP), function(s) { P <- prep[[as.character(s)]]
    data.frame(key = P$key, season = s, runs = P$home_runs + P$away_runs) }))
  lg_runs <- mean(pf$runs)
  run_env <- tapply(pf$runs, pf$key, mean) / lg_runs
  bat <- do.call(rbind, lapply(setdiff(ALL[ALL < LATEST], SKIP), function(s) { b <- dat[[as.character(s)]]$batting
    b$key <- KEY[as.character(b$game_pk)]; b <- b[!is.na(b$key), ]
    data.frame(key = b$key, side = b$side, hr = b$hr, pa = b$pa) }))
  hr_park <- tapply(bat$hr, bat$key, sum) / tapply(bat$pa, bat$key, sum)
  hr_home <- with(bat[bat$side == "home", ], tapply(hr, key, sum) / tapply(pa, key, sum))
  hr_away <- with(bat[bat$side == "away", ], tapply(hr, key, sum) / tapply(pa, key, sum))
  lg_hr <- sum(bat$hr) / sum(bat$pa)
  d <- pk_deviation(ST[[ck]], LATEST, Inf, Inf, 1, NULL, MIN_GAMES)
  x <- data.frame(key = names(d$raw), raw = as.numeric(d$raw), se = as.numeric(d$raw_se), games = as.numeric(d$games))
  x <- x[x$games >= 243, ]
  x$run_env <- as.numeric(run_env[x$key]); x$hr_env <- as.numeric(hr_park[x$key] / lg_hr)
  x$altitude <- as.numeric(x$key == "DEN02")
  # roster fit: home batters' HR rate edge over visitors at the same park (home club built for its park)
  x$roster_fit <- as.numeric((hr_home[x$key] - hr_away[x$key]) / lg_hr)
  fit1 <- function(f) { m <- lm(f, x, weights = 1 / x$se^2); s <- summary(m)
    list(formula = deparse(f), coef = as.list(coef(m)), se = as.list(s$coefficients[, 2]), p = as.list(s$coefficients[, 4]),
         r2 = s$r.squared) }
  test3 <- list(parks = nrow(x), note = "Diagnostic only, not a candidate. Weighted by 1/se^2; raw park home edge (Elo) from all seasons before the latest fold.",
                models = list(fit1(raw ~ run_env), fit1(raw ~ hr_env), fit1(raw ~ altitude), fit1(raw ~ roster_fit),
                              fit1(raw ~ run_env + altitude + roster_fit)),
                data = x)
  say("test 3 diagnostic run")
}

# ---- metrics -------------------------------------------------------------------------
brier <- function(p, y) mean((p - y)^2)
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

MODELS <- c(production = "p_prod", test_A = "p_A", baseline_step2 = "p_base", t1_decay_k = "p_t1",
            t1v_decay_k_regressed = "p_t1v", t2a_park_pooled = "p_t2a", t2b_park_halflife = "p_t2b",
            t2c_park_breaks = "p_t2c", t2d_park_inseason = "p_t2d", combo_t1_t2 = "p_combo",
            t1_forced_on = "p_t1_on", t2c_forced_on = "p_t2c_on")
CANDS <- setdiff(names(MODELS), c("production", "test_A", "baseline_step2"))
boot_many <- function(i) {
  y <- G$home_won[i]
  sq <- sapply(MODELS, function(m) (G[[m]][i] - y)^2); colnames(sq) <- names(MODELS)
  cmp <- list()
  for (m in CANDS) cmp[[paste0(m, "|vs_baseline")]] <- sq[, m] - sq[, "baseline_step2"]
  for (m in c("baseline_step2", CANDS)) cmp[[paste0(m, "|vs_test_A")]] <- sq[, m] - sq[, "test_A"]
  for (m in c("test_A", "baseline_step2", CANDS)) cmp[[paste0(m, "|vs_production")]] <- sq[, m] - sq[, "production"]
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

# ---- ship rule ----------------------------------------------------------------------------
rule <- function(pooled, per) list(pooled = pooled, worst_season = names(per)[which.max(per)], worst_season_diff = max(per),
                                   seasons_worse_than_tolerance = names(per)[per > SHIP_TOL],
                                   passes = pooled$hi95 < 0 && all(per <= SHIP_TOL))
ship_one <- function(key) rule(scopes[["pooled/regular"]]$deltas[[key]],
  sapply(as.character(TEST), function(s) scopes[[paste0(s, "/regular")]]$deltas[[key]]$diff))
ship <- list()
for (m in CANDS) ship[[m]] <- list(vs_baseline = ship_one(paste0(m, "|vs_baseline")),
                                   vs_test_A = ship_one(paste0(m, "|vs_test_A")),
                                   vs_production = ship_one(paste0(m, "|vs_production")))
ship[["baseline_step2"]] <- list(vs_test_A = ship_one("baseline_step2|vs_test_A"),
                                 vs_production = ship_one("baseline_step2|vs_production"))

per_season_calib <- lapply(MODELS, function(col) do.call(rbind, lapply(TEST, function(T) {
  i <- G$season == T & REG; cb <- calib(G[[col]][i], G$home_won[i])
  data.frame(season = T, intercept = cb[1], slope = cb[2]) })))

pick_out <- function(x) list(kbase = x$o$kbase, a = x$o$a, tau = x$o$tau, variant = x$o$variant,
                             park = show_t2(x), park_inseason_n0 = x$o$pn0,
                             train_brier = x$train_brier, train_brier_baseline = x$train_brier_base,
                             train_gain_1e4 = (x$train_brier_base - x$train_brier) * 1e4)
out <- list(generated_by = "tools/model_upgrade/evaluate_sb8e.R", test_seasons = TEST, fit_first_season = FIT0,
            excluded_season = SKIP, n_boot = N_BOOT, n_boot_calibration = N_BOOT_CAL, ship_tolerance = SHIP_TOL,
            switch_tolerance = TOL, min_park_games = MIN_GAMES,
            fast_engine_max_abs_diff_vs_production = as.list(engine_check),
            baseline_reproduction_max_diff = chk_base,
            fold_configs = FOLD_CFG,
            park_keys = list(venue_map = vmap, keys = key_summary, changes = CH),
            fitted = list(
              grids = list(t1 = list(kbase = KB, a = AA, tau = TAU), t2 = list(n0 = N0, half_life = HL, discount = DISC),
                           t2d_n0 = PN0),
              t1 = lapply(sel1, pick_out), t1v = lapply(sel1v, pick_out),
              t2a = lapply(sel2$a, pick_out), t2b = lapply(sel2$b, pick_out), t2c = lapply(sel2$c, pick_out),
              t2d = lapply(sel2$d, pick_out), combo = lapply(selc, function(x) c(pick_out(x), test1_from = x$test1_from)),
              t1_forced_on = lapply(sel1, function(x) pick_out(x$on)), t2c_forced_on = lapply(sel2$c, function(x) pick_out(x$on)),
              t2a_n0_curve_train_gain_1e4 = n0_curve),
            parks = list(report_fold = LATEST, report_settings = rep_t2, latest = latest,
                         heterogeneity = heterogeneity, split_half = split_half, fold_stability = stab,
                         differences_real = real_parks),
            test3 = test3,
            scopes = scopes, per_season_calibration = per_season_calib, ship_rule = ship)
writeLines(jsonlite::toJSON(out, auto_unbox = TRUE, digits = 7, pretty = TRUE, null = "null", na = "null"),
           "docs/research/model_upgrade_sb8e_results.json")

# ---- console summary ----------------------------------------------------------------
for (sp in c("regular", "mar_may", "jun_on", "postseason")) {
  cat(sprintf("\n== pooled/%s ==\n", sp)); sc <- scopes[[paste0("pooled/", sp)]]
  for (nm in names(MODELS)) { r <- sc$metrics[[nm]]
    cat(sprintf("%-24s brier=%.5f ll=%.5f int=%+.3f slope=%.2f REL=%.1f RES=%.1f ece=%.4f\n", nm, r$brier, r$log_loss,
                r$calib_intercept, r$calib_slope, r$reliability * 1e4, r$resolution * 1e4, r$ece)) }
  for (k in grep("vs_baseline", names(sc$deltas), value = TRUE)) { d <- sc$deltas[[k]]
    cat(sprintf("  %-40s %+.2f [%+.2f, %+.2f]\n", k, d$diff * 1e4, d$lo95 * 1e4, d$hi95 * 1e4)) }
}
cat("\nShip rule vs baseline:\n")
for (m in CANDS) { r <- ship[[m]]$vs_baseline
  cat(sprintf("%-24s pass=%s pooled=%+.2f [%+.2f,%+.2f] worst=%s %+.2f\n", m, r$passes, r$pooled$diff * 1e4,
              r$pooled$lo95 * 1e4, r$pooled$hi95 * 1e4, r$worst_season, r$worst_season_diff * 1e4)) }
cat("\nParks, latest fold:\n"); print(head(latest[, c("key", "name", "dev", "lo95", "hi95", "raw", "p_holm", "games")], 40), digits = 3)
cat("\nHeterogeneity:\n"); print(do.call(rbind, lapply(heterogeneity, as.data.frame)), digits = 3)
cat("\nSplit half:\n"); str(split_half)
say("done")
