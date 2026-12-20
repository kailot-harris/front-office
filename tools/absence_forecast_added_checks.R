# Added checks for NBA_analytics#569 after review of PR #573. Rules fixed before running in
# docs/research/absence_forecast_added_checks_rules.md (run once). Reads saved per-game forecasts only;
# re-scores nothing and changes no verdict.
# Usage (repo root): Rscript tools/absence_forecast_added_checks.R
# Writes docs/research/absence_forecast_added_checks.json
suppressPackageStartupMessages(library(jsonlite))
source(file.path("R", "q13_forecast.R"))
source(file.path("R", "absence_forecast.R"))
OUT_JSON <- file.path("docs", "research", "absence_forecast_added_checks.json")
if (file.exists(OUT_JSON)) stop("added checks already run once; report instead")
SEED <- 569L
N_BOOT <- 2000L
OWN <- file.path("cache", "absence")
SHARED <- Sys.getenv("ABS_SHARED_CACHE", file.path("..", "..", "cache"))
INJ <- file.path("data", "history", "injury_history.csv")
md5 <- function(f) unname(tools::md5sum(f))

fo <- readRDS(file.path(OWN, "fit_objects.rds"))
ho <- readRDS(file.path(OWN, "holdout_objects.rds"))
reg <- function(o) { i <- o$g$season_type == 2L; list(g = o$g[i, ], P = o$P[i, , drop = FALSE]) }
F <- reg(fo); H <- reg(ho)
stopifnot(nrow(F$g) == 15472L, nrow(H$g) == 2458L)
# The cached objects must reproduce the committed figures before they are used (added after the
# second review of #573, as #560 did in 50b0eda2): each paired Brier difference, rounded as committed,
# equals the one in docs/research/absence_forecast_holdout_results.json$verdicts.
local({
  committed <- jsonlite::fromJSON(file.path("docs", "research", "absence_forecast_holdout_results.json"))$verdicts
  b <- function(p, y) (p - y)^2
  for (i in seq_len(nrow(committed))) {
    m <- committed$model[i]; a <- committed$against[i]
    fd <- round(mean(b(F$P[, m], F$g$home_win) - b(F$P[, a], F$g$home_win)), 4)
    hd <- round(mean(b(H$P[, m], H$g$home_win) - b(H$P[, a], H$g$home_win)), 4)
    if (!isTRUE(all.equal(fd, committed$fit_brier_diff[i])) || !isTRUE(all.equal(hd, committed$holdout_brier_diff[i])))
      stop("cached objects do not reproduce the committed ", m, "-", a, " Brier difference: ",
           fd, "/", hd, " against ", committed$fit_brier_diff[i], "/", committed$holdout_brier_diff[i])
  }
})

# two-way (pigeonhole) team-season bootstrap of a per-game statistic d
ts_boot <- function(g, d) {
  th <- paste(g$season, g$home); ta <- paste(g$season, g$away)
  lv <- sort(unique(c(th, ta))); ih <- match(th, lv); ia <- match(ta, lv); K <- length(lv)
  set.seed(SEED)
  b <- vapply(seq_len(N_BOOT), function(r) {
    cnt <- tabulate(sample.int(K, K, replace = TRUE), K)
    w <- cnt[ih] * cnt[ia]
    sum(w * d) / sum(w)
  }, 0)
  list(team_seasons = K, lo = unname(quantile(b, 0.025)), hi = unname(quantile(b, 0.975)))
}
bs <- function(p, y) (p - y)^2
comps <- list(c("miss", "ref"), c("value", "ref"), c("value", "miss"))
frozen_verdict <- c("miss-ref" = "better", "value-ref" = "better", "value-miss" = "no different (checks disagree)")
agree <- function(v, lo, hi) if (grepl("^better", v)) hi < 0 else if (grepl("^no different", v)) lo <= 0 && hi >= 0 else NA
ts <- list()
for (set in c("fit_loso", "holdout")) {
  X <- if (set == "fit_loso") F else H
  for (cp in comps) {
    d <- bs(X$P[, cp[1]], X$g$home_win) - bs(X$P[, cp[2]], X$g$home_win)
    r <- ts_boot(X$g, d); key <- paste(cp, collapse = "-")
    ts[[length(ts) + 1]] <- data.frame(set = set, comparison = key, games = length(d), team_seasons = r$team_seasons,
      brier_diff = mean(d), lo_team_season = r$lo, hi_team_season = r$hi, frozen_verdict = frozen_verdict[[key]],
      team_season_agrees = agree(frozen_verdict[[key]], r$lo, r$hi), stringsAsFactors = FALSE)
  }
}
ts <- do.call(rbind, ts); print(ts)

# per-season miss - ref with a week-block interval
per <- do.call(rbind, lapply(list(F, H), function(X) do.call(rbind, lapply(split(seq_len(nrow(X$g)), X$g$season), function(i) {
  g <- X$g[i, ]; d <- bs(X$P[i, "miss"], g$home_win) - bs(X$P[i, "ref"], g$home_win)
  wk <- ab_week_block(g$game_date)
  set.seed(SEED); q <- qf_q95(ab_cluster_boot(cbind(d), wk, N_BOOT)[, 1])
  side <- c(g$miss_home, g$miss_away)
  data.frame(season = g$season[1], set = if (g$season[1] %in% c(2025L, 2026L)) "holdout" else "fit_loso", games = length(i),
             weeks = length(unique(wk)), miss_minus_ref = mean(d), lo_week = q[1], hi_week = q[2],
             share_team_games_with_absent = mean(side > 0), stringsAsFactors = FALSE)
}))))
print(per)

# stricter-version recount from the study's own injury file
absc <- ho$absc
inj <- read.csv(INJ, stringsAsFactors = FALSE)
inj$saved <- as.POSIXct(inj$saved_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
cv <- absc[absc$covered, ]
lo2 <- mapply(function(p, d, t) any(as.character(inj$player_id) == p & inj$report_date == format(d) & inj$status == "Out" &
                                    inj$saved < t), cv$player, cv$game_date, cv$tip)
strict <- list(injury_file = INJ, md5 = md5(INJ), absent_regulars = nrow(cv), listed_out_before_tip = sum(lo2),
               saved_in_holdout_objects = sum(cv$listed_out), rows_differing = sum(lo2 != cv$listed_out))
print(strict)

gr <- list(QF_GARBAGE_RULE = QF_GARBAGE_RULE, identical_to_c_25_20_15 = identical(QF_GARBAGE_RULE, c(25, 20, 15)))
print(gr)
files <- c(INJ, file.path(SHARED, "nba_player_box_2027.rds"), file.path(SHARED, "player_box_scores_cache.rds"))
write_json(list(issue = 569L, label = "added checks after review of #573; nothing re-scored; rules in absence_forecast_added_checks_rules.md",
                generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), n_boot = N_BOOT, seed = SEED,
                team_season_block = ts, per_season = per, strict_recount = strict, garbage_rule = gr,
                md5 = setNames(as.list(vapply(files, md5, "")), basename(files))),
           OUT_JSON, auto_unbox = TRUE, digits = NA, pretty = TRUE, na = "null")
cat("wrote", OUT_JSON, "\n")
