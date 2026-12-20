# ==============================================================================
# tools/prior_season_added_checks.R - checks added after review of PR #572
# (NBA_analytics#563). They decide nothing: no rule, constant or verdict changes,
# and nothing is re-scored. Reads the saved objects of the fit and holdout phases.
#   1. fit-season per-game forecasts as CSV (for the second derivation);
#   2. Elo keyed by franchise instead of abbreviation (SEA -> OKC, NJ -> BKN carried
#      across, as the rules described), fit seasons only, same fold rule as d;
#   3. c minus b, paired, on fit seasons and on the already-scored holdout forecasts.
# Seed 563. Usage: Rscript tools/prior_season_added_checks.R
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
source("R/q13_forecast.R")
source("R/prior_season.R")
SEED <- 563L
OWN <- file.path("cache", "ps563")
OUT <- file.path("docs", "research")
RES <- fromJSON(file.path(OUT, "prior_season_study_results.json"), simplifyVector = TRUE)
RULES <- fromJSON(file.path("docs", "research", "prior_season_rules.json"), simplifyVector = TRUE)
EARLY <- as.integer(RULES$settings$early_games)      # 20, from the rules
N_BOOT <- as.integer(Sys.getenv("PS_N_BOOT", as.character(RULES$settings$n_boot)))
B <- RULES$bounds
FIT <- as.integer(RES$settings$fit_seasons)
F <- readRDS(file.path(OWN, "fit_objects.rds"))
H <- readRDS(file.path(OWN, "holdout_objects.rds"))
g <- F$g; P <- F$P; gall <- F$gall
if (nrow(g) != nrow(P)) stop("fit objects do not line up")

# 1. per-game CSV
fit_csv <- file.path(OUT, "prior_season_fit_games.csv")
write.csv(cbind(g[, c("season", "game_id", "game_date", "season_type", "home", "away", "home_points", "away_points",
                      "home_win", "n_home", "n_away", "rh", "ra", "ph", "pa", "has_prior")], round(P[, -1], 6)),
          fit_csv, row.names = FALSE)

paired <- function(p1, p0, y, dates, label) {
  d <- qf_brier(p1, y) - qf_brier(p0, y)
  dl <- qf_logloss(p1, y) - qf_logloss(p0, y)
  set.seed(SEED); bg <- qf_boot_means(cbind(d, dl), N_BOOT)
  set.seed(SEED); bd <- ps_block_means(cbind(d, dl), as.character(dates), N_BOOT)
  data.frame(set = label, games = length(y), brier_diff = mean(d), lo = qf_q95(bg[, 1])[1], hi = qf_q95(bg[, 1])[2],
             date_lo = qf_q95(bd[, 1])[1], date_hi = qf_q95(bd[, 1])[2],
             logloss_diff = mean(dl), logloss_lo = qf_q95(bg[, 2])[1], logloss_hi = qf_q95(bg[, 2])[2])
}
sets <- function(gg) list(regular_all = gg$season_type == 2L,
                          regular_early = gg$season_type == 2L & pmin(gg$n_home, gg$n_away) < EARLY,
                          regular_later = gg$season_type == 2L & pmin(gg$n_home, gg$n_away) >= EARLY)

# 2. Elo by franchise, leave-one-season-out with d's fold rule
gf <- gall; gf$home <- gf$home_fr; gf$away <- gf$away_fr
infit <- gf$season %in% FIT
fit_elo <- function(train) {
  y <- gf$home_win[train]
  obj <- function(x) mean(qf_logloss(ps_elo(gf, x[1], x[2], x[3])[train], y))
  start <- unlist(RES$results$frozen$d[c("K", "H", "pull")])        # d's frozen constants as the start
  o <- optim(start, obj, method = "L-BFGS-B", lower = c(B$elo_K[1], B$elo_H[1], B$elo_pull[1]),
             upper = c(B$elo_K[2], B$elo_H[2], B$elo_pull[2]))
  x <- unname(o$par); c(K = x[1], H = x[2], pull = x[3], converged = o$convergence == 0)
}
pf <- rep(NA_real_, nrow(g)); folds <- list()
for (s in FIT) {
  th <- fit_elo(gf$season %in% setdiff(FIT, c(s, s + 1L)) & gf$season_type == 2L)
  pf[g$season == s] <- ps_elo(gf, th[["K"]], th[["H"]], th[["pull"]])[infit][g$season == s]
  folds[[as.character(s)]] <- as.list(th)
  message("franchise Elo fold ", s)
}
moved <- unique(c(g$game_id[g$home != g$home_fr | g$away != g$away_fr]))
elo_fr <- do.call(rbind, lapply(names(sets(g)), function(nm) { i <- sets(g)[[nm]]
  rbind(cbind(comparison = "d_elo_franchise minus d_elo", paired(pf[i], P[i, "d_elo"], g$home_win[i], g$game_date[i], nm)),
        cbind(comparison = "d_elo_franchise minus a_shrunk", paired(pf[i], P[i, "a_shrunk"], g$home_win[i], g$game_date[i], nm))) }))
seasons_differ <- tapply(abs(pf - P[, "d_elo"]) > 1e-12, g$season, sum)

# 3. c minus b
cb <- rbind(
  do.call(rbind, lapply(names(sets(g)), function(nm) { i <- sets(g)[[nm]]
    cbind(phase = "fit seasons, leave-one-season-out", paired(P[i, "c_fade"], P[i, "b_prior"], g$home_win[i], g$game_date[i], nm)) })),
  do.call(rbind, lapply(names(sets(H$g)), function(nm) { i <- sets(H$g)[[nm]]
    cbind(phase = "holdout (forecasts already scored; not re-scored)",
          paired(H$P[i, "c_fade"], H$P[i, "b_prior"], H$g$home_win[i], H$g$game_date[i], nm)) })))

out <- list(issue = 563L, note = "added after review of PR #572; decides nothing; no rule, constant or verdict changed",
            n_boot = N_BOOT, fit_games_csv = fit_csv,
            elo_by_franchise = list(games_with_a_renamed_team_key = length(moved),
                                    fit_games_whose_forecast_differs_by_season = as.list(seasons_differ),
                                    folds = folds, paired = elo_fr),
            c_minus_b = cb)
write(toJSON(out, auto_unbox = TRUE, digits = 5, na = "null", pretty = TRUE), file.path(OUT, "prior_season_added_checks.json"))
print(elo_fr); print(seasons_differ); print(cb)
