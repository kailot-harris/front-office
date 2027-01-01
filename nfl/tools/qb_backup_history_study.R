# Live vs backtested quarterback-backup rule, walk-forward on 2003-2025 (NFL_analytics#490). Research only.
# Run from the repo root: QBR_DATA=<folder with the files in the rules JSON> Rscript tools/qb_backup_history_study.R
# Reads local files; downloads nothing and writes only under docs/research.
suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
DIR <- "docs/research"; NAME <- "qb_backup_history"
rules <- fromJSON(file.path(DIR, paste0(NAME, "_rules.json")))
git <- function(...) system2("git", shQuote(c(...)), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no", "--", "*.R", file.path(DIR, paste0(NAME, "_rules.json"))))) stop("uncommitted changes to tracked code")
source("config.R"); source("logging_utils.R"); source("team_ratings_engine.R")
for (f in c("backtest_common", "ridge_massey_model", "elo_model", "forecast_engine", "qb_injury_features")) source(file.path("tools", paste0(f, ".R")))
source("R/qb_backup_rule.R"); source("R/qb_backup_history.R")
if (NFL_MARGIN_SIGMA != rules$sigma || ELO_K_FACTOR != rules$elo_k || QB_INJURY_RATING_PENALTY_PTS != rules$penalty_pts) stop("config.R no longer matches the rules")
DATA <- Sys.getenv("QBR_DATA"); if (!nzchar(DATA)) stop("set QBR_DATA")
N_BOOT <- as.integer(Sys.getenv("QBR_N_BOOT", rules$n_boot))
for (f in rules$data_files) {
  p <- file.path(DATA, f$file)
  if (!file.exists(p)) stop("missing data file: ", f$file)
  if (unname(tools::md5sum(p)) != f$md5) stop("md5 differs: ", f$file)
}
rd <- function(k) as.data.frame(readRDS(file.path(DATA, rules$data_files[[k]]$file)))
epa <- rd("ratings") |> mutate(game_date = as.Date(game_date)); epa <- epa[epa$season <= 2025, ]
sch <- rd("schedules") |> mutate(gameday = as.Date(gameday)); all_epa_plays <- mean(rd("ratings")$n_off_plays, na.rm = TRUE)
sch <- sch[sch$season <= 2025, ]
SEASONS <- 2003:2025; SIG <- NFL_MARGIN_SIGMA; PTS <- QB_INJURY_RATING_PENALTY_PTS

# ---- first: reproduce the harness (club codes as in the file) ----
har <- rd("harness"); pr <- function(cand) { x <- har[har$candidate == cand, ]; setNames(x$home_win_prob, x$game_id) }
h0 <- qbh_base(epa, sch, SEASONS, all_epa_plays)
a <- pr("baseline_k3.6"); b <- pr("qb_injury_only"); prod <- pr("prod_ridge_elo_2model")
raw <- SIG * (qnorm(b[h0$game_id]) - qnorm(a[h0$game_id])); chart_unit <- round(raw / PTS)
if (anyNA(raw) || any(abs(raw - PTS * chart_unit) > 1e-6) || any(abs(chart_unit) > 1)) stop("harness adjustments not recovered")
p0 <- pnorm((h0$base + PTS * chart_unit) / SIG); gap <- abs(p0 - prod[h0$game_id])
harness <- list(games = nrow(h0), harness_games = length(prod), same_games = setequal(h0$game_id, names(prod)), brier = mean((p0 - h0$home_win)^2),
  harness_brier = mean((prod[h0$game_id] - h0$home_win)^2), largest_gap = max(gap), adjusted = sum(chart_unit != 0))
if (!harness$same_games || abs(harness$brier - harness$harness_brier) > rules$harness_tolerance) stop("harness score not reproduced: ", harness$brier)
cat("harness reproduced:", harness$games, "games\n")

# ---- population ----
m <- qbh_map(sch); reg <- m[m$game_type == "REG" & !is.na(m$home_score), ]
if (length(unique(c(reg$home_team, reg$away_team))) != 32L) stop("not 32 clubs")
base <- qbh_base(epa, m, SEASONS, mean(epa$n_off_plays[epa$season == 2002], na.rm = TRUE))
g <- base[base$game_id %in% reg$game_id, ]
regular <- sum(reg$season >= 2003); ties <- sum(g$home_margin == 0)
no_rating <- regular - nrow(g)
i <- match(g$game_id, reg$game_id)
g <- cbind(g, reg[i, c("home_qb_id", "away_qb_id", "home_score", "away_score")], in_harness = g$game_id %in% h0$game_id)
st <- qbr_starter_table(reg); f1 <- qbh_flags(st); f2 <- qbh_flags(st, reverse = TRUE)
for (s in c("home", "away")) for (k in c("live", "backtest")) {
  g[[paste(k, s, sep = "_")]] <- qbh_side(f1, g, s, k); g[[paste("rev", k, s, sep = "_")]] <- qbh_side(f2, g, s, k) }
for (k in c("live", "backtest", "rev_live", "rev_backtest")) g[[paste0("u_", k)]] <- qbh_unit(g[[paste0(k, "_home")]], g[[paste0(k, "_away")]])
g$y <- g$home_win
unknown <- list(live = sum(is.na(g$live_home)) + sum(is.na(g$live_away)), backtest = sum(is.na(g$backtest_home)) + sum(is.na(g$backtest_away)), starters = sum(is.na(st$gsis_id[st$season >= 2003])))
allg <- g; g <- g[g$home_margin != 0, ]
if (anyNA(g$base)) stop("a game has no forecast")
wk1 <- g$week == 1; if (!identical(g$live_home[wk1], g$backtest_home[wk1]) || !identical(g$live_away[wk1], g$backtest_away[wk1])) stop("the rules must agree in week one")
P <- function(u, k = PTS) pnorm((g$base + k * u) / SIG)
p <- list(removed = P(0), live = P(g$u_live), backtest = P(g$u_backtest)); rev <- list(live = P(g$u_rev_live), backtest = P(g$u_rev_backtest), removed = P(0))

# ---- scores ----
set.seed(rules$seed)
B <- rules$blocks; W <- sapply(B, function(k) qbh_weights(g, k, N_BOOT), simplify = FALSE)
SC <- list(brier = qbr_brier, logloss = qbr_logloss)
ci <- function(x, keep = rep(TRUE, nrow(g))) lapply(W, function(w) qbh_ci(x, w, keep, rules$level))
hw <- function(cis) max(vapply(cis, function(z) diff(z) / 2, 0))
versions <- lapply(p, function(q) lapply(SC, function(s) { x <- s(q, g$y); list(mean = mean(x), ci = ci(x)) }))
for (k in c("live", "backtest")) versions[[k]]$games <- list(adjusted = sum(g[[paste0("u_", k)]] != 0), pct = 100 * mean(g[[paste0("u_", k)]] != 0))
versions$removed$games <- list(adjusted = 0, pct = 0)
# an end that rounds to zero at the four decimals shown touches zero (Amendment 1)
touch <- function(cis) lapply(cis, function(z) ifelse(round(z, 4) == 0, 0, z))
judge <- function(d, d_rev, on = rep(TRUE, nrow(g)), with_harness = TRUE) {
  main <- ci(d, on); mn <- function(x, k) mean(x[k])
  chk <- list(tie_reversed = list(diff = mn(d_rev, on), ci = ci(d_rev, on)))
  if (with_harness) chk$harness_games <- list(diff = mn(d, on & g$in_harness), ci = ci(d, on & g$in_harness))
  out <- lapply(sort(unique(g$season[on])), function(s) list(dropped = s, diff = mn(d, on & g$season != s), ci = ci(d, on & g$season != s)))
  each <- unlist(lapply(out, function(z) z$ci), recursive = FALSE); ex <- vapply(touch(each), function(z) z[1] > 0 || z[2] < 0, NA)
  cis <- c(main, unlist(lapply(chk, function(z) z$ci), recursive = FALSE), each)
  z <- vapply(touch(cis), function(z) z[1] > 0 || z[2] < 0, NA); oth <- vapply(out, function(z) z$diff, 0)
  list(diff = mn(d, on), ci = main, sd = sd(d[on]), changed_games = sum(abs(d[on]) > 1e-9), detectable = hw(main), checks = chk, each_season_out = out,
    season_out = list(intervals = length(each), exclude_zero = sum(ex), min_diff = min(oth), max_diff = max(oth), seasons = paste(unique(rep(sort(unique(g$season[on])), each = length(B))[ex]), collapse = ", ")),
    all_intervals = length(cis), all_exclude_zero = sum(z), verdict = qbr_verdict(touch(cis), QBR_SMALLEST_BRIER))
}
pair <- function(x, z) lapply(SC, function(s) judge(s(p[[x]], g$y) - s(p[[z]], g$y), s(rev[[x]], g$y) - s(rev[[z]], g$y)))
pairs <- list(live_vs_backtest = pair("live", "backtest"), live_vs_removed = pair("live", "removed"), backtest_vs_removed = pair("backtest", "removed"))

# ---- each rule with its own points, fitted on earlier seasons only ----
tests <- rules$own_points_test[1]:rules$own_points_test[2]; T1 <- g$season %in% tests
own <- lapply(c(live = "u_live", backtest = "u_backtest", rev_live = "u_rev_live", rev_backtest = "u_rev_backtest"), function(u) {
  k <- qbh_own_points(g, u, tests); list(points = k, p = P(g[[u]], ifelse(T1, k[match(g$season, tests)], 0))) })
own_size <- c(list(games = sum(T1), first = tests[1], last = max(tests), by_season = data.frame(season = tests, live = own$live$points, backtest = own$backtest$points)),
  lapply(SC, function(s) judge(s(own$live$p, g$y) - s(own$backtest$p, g$y), s(own$rev_live$p, g$y) - s(own$rev_backtest$p, g$y), T1)),
  list(scores = lapply(list(live = own$live$p, backtest = own$backtest$p, removed = p$removed), function(q) mean(qbr_brier(q, g$y)[T1])),
    all_seasons = lapply(c(live = "u_live", backtest = "u_backtest"), function(u) qbh_fit_points(g, u, 2026))))

# ---- how far flagged teams fell short, by which rule flags them ----
type <- function(l, b) ifelse(l %in% TRUE & b %in% TRUE, "both", ifelse(l %in% TRUE, "live_only", ifelse(b %in% TRUE, "backtest_only", "neither")))
th <- type(g$live_home, g$backtest_home); ta <- type(g$live_away, g$backtest_away)
for (k in qbh_types) g[[paste0("x_", k)]] <- (ta == k) - (th == k)
est <- qbh_shortfall(g); bs <- lapply(W, function(w) apply(w, 2, function(v) qbh_shortfall(g, v)))
shortfall <- setNames(lapply(seq_along(qbh_types), function(k) list(team_games = sum(th == qbh_types[k]) + sum(ta == qbh_types[k]), points = est[[k]],
  ci = lapply(bs, function(z) unname(quantile(z[k, ], c(0.025, 0.975)))))), qbh_types)
part <- function(w) ifelse(w == 1, "week_1", ifelse(w <= 6, "weeks_2_6", ifelse(w <= 12, "weeks_7_12", "weeks_13_on")))
d0 <- qbr_brier(p$live, g$y) - qbr_brier(p$backtest, g$y)
cnt <- function(j) list(games = sum(j), live_any = sum((g$live_home %in% TRUE | g$live_away %in% TRUE)[j]), backtest_any = sum((g$backtest_home %in% TRUE | g$backtest_away %in% TRUE)[j]),
  live_sides = sum(c(g$live_home[j], g$live_away[j]), na.rm = TRUE), backtest_sides = sum(c(g$backtest_home[j], g$backtest_away[j]), na.rm = TRUE), both_sides = sum(c(th[j], ta[j]) == "both"),
  changed = sum(g$u_live[j] != g$u_backtest[j]), diff = mean(d0[j]), ci = if (any(d0[j] != 0)) ci(d0, j))
parts <- c(list(all = cnt(rep(TRUE, nrow(g)))), sapply(c("week_1", "weeks_2_6", "weeks_7_12", "weeks_13_on"), function(k) cnt(part(g$week) == k), simplify = FALSE))

# ---- calibration ----
calibration <- lapply(p, function(q) list(home_wins = sum(g$y), mean_forecast = 100 * mean(q), pct = 100 * mean(g$y), bins = lapply(1:5, function(k) { j <- pmin(floor(q * 5) + 1, 5) == k
  list(from = 20 * (k - 1), to = 20 * k, games = sum(j), won_pct = 100 * mean(g$y[j]), forecast_pct = 100 * mean(q[j])) })))

# ---- the stand-in: listed starters against depth charts ----
j <- match(g$game_id, h0$game_id); on <- !is.na(j) & g$season <= 2024; cu <- chart_unit[j]
dcs <- ifelse(on, qbr_brier(P(ifelse(on, cu, 0)), g$y) - qbr_brier(p$backtest, g$y), 0)
e25 <- qbr_established(rd("depth_2025")); s25 <- st[st$season == 2025, ]; l25 <- count(s25, team, gsis_id, sort = TRUE); l25 <- l25[!duplicated(l25$team), ]
standin <- list(games = sum(on), same_adjustment = sum((cu == g$u_backtest)[on]), chart_adjusted = sum(cu[on] != 0), listed_adjusted = sum(g$u_backtest[on] != 0), chart_minus_listed = mean(dcs[on]), ci = ci(dcs, on),
  established_teams = nrow(l25), established_same = sum(unname(e25[l25$team]) == l25$gsis_id))

# Amendment 1, exploratory: each source of the backtested rule against no adjustment, and the live rule on listed starters, same games
bc <- ifelse(on, qbr_brier(P(ifelse(on, cu, 0)), g$y), 0); b0 <- qbr_brier(p$removed, g$y)
standin$exploratory <- lapply(list(chart_minus_removed = bc - b0, listed_minus_removed = qbr_brier(p$backtest, g$y) - b0, live_listed_minus_chart = qbr_brier(p$live, g$y) - bc),
  function(x) { x <- ifelse(on, x, 0); list(diff = mean(x[on]), ci = ci(x, on)) })

# ---- write ----
seas <- g |> mutate(d = d0) |> group_by(season) |> summarise(games = n(), live = sum(live_home %in% TRUE) + sum(live_away %in% TRUE), backtest = sum(backtest_home %in% TRUE) + sum(backtest_away %in% TRUE), diff = mean(d), .groups = "drop")
write.csv(seas, file.path(DIR, paste0(NAME, "_seasons.csv")), row.names = FALSE)
r6 <- function(x) round(x, 8)
write.csv(allg |> transmute(game_id, season, week, home_team, away_team, home_score, away_score, home_qb_id, away_qb_id, in_harness, ridge_margin = r6(ridge_margin), elo_margin = r6(elo_margin), base = r6(base),
  live_home, live_away, backtest_home, backtest_away), file.path(DIR, paste0(NAME, "_games.csv")), row.names = FALSE)
nb <- list(season_week = n_distinct(paste(g$season, g$week)), team_season = n_distinct(c(paste(g$season, g$home_team), paste(g$season, g$away_team))))
res <- list(settings = c(rules[c("issue", "seed", "level", "smallest_difference", "penalty_pts")], list(n_boot = N_BOOT)),
  audit = list(skill_version = rules$skill_version, source_commit = git("rev-parse", "HEAD"), rules_commit = git("log", "--diff-filter=A", "--format=%h", "--", file.path(DIR, paste0(NAME, "_rules.json"))), data_files = rules$data_files),
  harness = harness, population = list(regular = regular, no_rating = no_rating, ties = ties, scored = nrow(g), added_to_harness = sum(!g$in_harness), blocks = nb, unknown_sides = unknown,
    seasons_live_lower = sum(seas$diff < 0), seasons = nrow(seas)),
  versions = versions, pairs = pairs, own_size = own_size, shortfall = shortfall, parts = parts, calibration = calibration, standin = standin,
  games_needed = ceiling(nrow(g) * (pairs$live_vs_backtest$brier$detectable / QBR_SMALLEST_BRIER)^2))
write_json(res, file.path(DIR, paste0(NAME, "_study_results.json")), auto_unbox = TRUE, digits = 6, na = "null", pretty = TRUE)
cat("done\n")
