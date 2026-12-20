# ==============================================================================
# tools/prior_season_rederive.R - second derivation of the headline numbers of
# NBA_analytics#563 by a different code path. Reads the team-game tables and the
# published CSV/JSON only; uses none of R/prior_season.R.
#   1. season-to-season correlation of final ratings and the crossover curve, by a
#      plain loop over team-seasons (no cumulative sums, no matrix helper);
#   2. holdout and fit-season Brier differences against a_shrunk from the published
#      games CSVs (the fit CSV was added after review of PR #572).
# Usage: Rscript tools/prior_season_rederive.R   (after the holdout phase)
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
RES <- fromJSON("docs/research/prior_season_study_results.json", simplifyVector = TRUE)
HOLD <- fromJSON("docs/research/prior_season_holdout_results.json", simplifyVector = TRUE)
RULES <- fromJSON("docs/research/prior_season_rules.json", simplifyVector = TRUE)
MIN_PRIOR <- as.integer(RULES$settings$min_prior_games)   # 20, from the rules
EARLY <- as.integer(RULES$settings$early_games)           # 20, from the rules
FIT <- RES$settings$fit_seasons
fr <- function(a) { a[a == "SEA"] <- "OKC"; a[a == "NJ"] <- "BKN"; a }
rating <- function(e) 100 * (sum(e$pf) / sum(e$nf) - sum(e$pa) / sum(e$na))
rows <- list()
for (s in FIT) {
  for (p in c(s - 1L, s)) if (is.null(rows[[as.character(p)]]) && file.exists(f <- sprintf("cache/ps563/tg_%d.rds", p))) {
    t <- readRDS(f)$tg; t <- t[t$season_type == 2L, ]
    t$pf <- t$off_pts_q13 + t$off_pts_q4_all; t$nf <- t$off_poss_q13 + t$off_poss_q4_all
    t$pa <- t$def_pts_q13 + t$def_pts_q4_all; t$na <- t$def_poss_q13 + t$def_poss_q4_all
    t$fr <- fr(t$team); rows[[as.character(p)]] <- t
  }
}
ns <- sort(unique(c(1L, 10L, 20L, 41L, RES$results$descriptive$crossover_rest_of_season,
                    RES$results$descriptive$crossover_final)))
ns <- ns[!is.na(ns)]
recs <- list()
for (s in FIT) {
  prev <- rows[[as.character(s - 1L)]]; cur <- rows[[as.character(s)]]
  if (is.null(prev)) next
  for (tm in unique(cur$fr)) {
    pv <- prev[prev$fr == tm, ]; if (nrow(pv) < MIN_PRIOR) next
    e <- cur[cur$fr == tm, ]; e <- e[order(e$game_date, e$game_id), ]
    r <- c(season = s, prior = rating(pv), final = rating(e))
    for (n in ns) r[paste0(c("first_", "rest_"), n)] <- c(rating(e[1:n, ]), rating(e[-(1:n), ]))
    recs[[length(recs) + 1]] <- r
  }
}
D <- as.data.frame(do.call(rbind, recs))
cv <- RES$results$descriptive$curve
cmp <- do.call(rbind, lapply(ns, function(n) data.frame(n = n,
  this_vs_rest_rederived = cor(D[[paste0("first_", n)]], D[[paste0("rest_", n)]]),
  this_vs_rest_published = cv$r_this_season_vs_rest[cv$n == n],
  last_vs_rest_rederived = cor(D$prior, D[[paste0("rest_", n)]]),
  last_vs_rest_published = cv$r_last_season_vs_rest[cv$n == n])))
pair <- list(team_seasons = nrow(D), r_rederived = cor(D$prior, D$final),
             r_published = RES$results$descriptive$pooled_r_final)
# holdout Brier differences from the CSV
g <- read.csv("docs/research/prior_season_holdout_games.csv", stringsAsFactors = FALSE)
reg <- g$season_type == 2
early <- reg & pmin(g$n_home, g$n_away) < EARLY
sets <- list(regular_all = reg, regular_early = early, regular_later = reg & !early)
pub <- HOLD$pooled$diffs
hb <- do.call(rbind, lapply(names(sets), function(nm) do.call(rbind, lapply(c("b_prior", "c_fade", "d_elo"), function(m) {
  i <- sets[[nm]]
  data.frame(set = nm, model = m, games = sum(i),
             rederived = mean((g[[m]][i] - g$home_win[i])^2) - mean((g$a_shrunk[i] - g$home_win[i])^2),
             published = pub$brier_diff[pub$set == paste0("holdout_", nm) & pub$model == m & pub$against == "a_shrunk"])
}))))
# fit-season Brier differences from the per-game CSV (written by tools/prior_season_added_checks.R)
gf <- read.csv("docs/research/prior_season_fit_games.csv", stringsAsFactors = FALSE)
rf <- gf$season_type == 2; ef <- rf & pmin(gf$n_home, gf$n_away) < EARLY
fsets <- list(regular_all = rf, regular_early = ef, regular_later = rf & !ef)
fpub <- RES$results$paired_differences
fb <- do.call(rbind, lapply(names(fsets), function(nm) do.call(rbind, lapply(c("b_prior", "c_fade", "d_elo"), function(m) {
  i <- fsets[[nm]]
  data.frame(set = nm, model = m, games = sum(i),
             rederived = mean((gf[[m]][i] - gf$home_win[i])^2) - mean((gf$a_shrunk[i] - gf$home_win[i])^2),
             published = fpub$brier_diff[fpub$set == paste0("fit_loso_", nm) & fpub$model == m & fpub$against == "a_shrunk"])
}))))
print(fb)
out <- list(issue = 563L, note = "second derivation by a different code path", correlations = cmp, season_to_season = pair,
            holdout_brier_differences = hb, fit_brier_differences = fb,
            max_abs_difference = max(abs(c(cmp$this_vs_rest_rederived - cmp$this_vs_rest_published,
                                           cmp$last_vs_rest_rederived - cmp$last_vs_rest_published,
                                           pair$r_rederived - pair$r_published, hb$rederived - hb$published, fb$rederived - fb$published))))
write(toJSON(out, auto_unbox = TRUE, digits = 8, pretty = TRUE), "docs/research/prior_season_rederive.json")
print(cmp); print(pair); print(hb); cat("max abs difference:", out$max_abs_difference, "\n")
