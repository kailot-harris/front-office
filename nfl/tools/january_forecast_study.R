# ==============================================================================
# tools/january_forecast_study.R - were pre-game win chances as good on past playoff games as on
# regular-season games? (NFL_analytics#535). Rules: docs/research/january_forecast_rules.md/.json.
# Research only.
#
# Run from the repo root on a clean tree, with the listed data files in JFS_DATA_DIR:
#   JFS_DATA_DIR=<folder> Rscript tools/january_forecast_study.R
# Never downloads: it stops when a listed file is missing or its md5 differs.
# JFS_N_BOOT may lower the resamples for a smoke run. JFS_REBUILD_ONLY=1 stops after the forecasts
# have been matched with the published ones, before any score.
# JFS_EXPORT_DIR (optional) receives the schedule as CSV for tools/january_forecast_check.py.
# ==============================================================================
suppressPackageStartupMessages({library(dplyr); library(jsonlite)})
if (!file.exists("config.R")) stop("run from the repo root")
root <- normalizePath(".", winslash = "/")
source("R/neutral_home_term.R")
source("R/postseason_ratings.R")   # psr_interval(), psr_verdict()
source("R/january_forecast.R")
source("R/atomic_write.R")
at <- function(f) file.path("docs/research", paste0("january_forecast_", f))
rules <- fromJSON(at("rules.json"))
git <- function(...) system2("git", c(...), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files; commit first")
own <- c("R/january_forecast.R", "tools/january_forecast_study.R")
if (!setequal(git("ls-files", own), own)) stop("the study's own code is not committed")

data_dir <- Sys.getenv("JFS_DATA_DIR")
paths <- file.path(data_dir, rules$data_files$file)
if (!all(file.exists(paths))) stop("missing data files: ", paste(basename(paths)[!file.exists(paths)], collapse = ", "))
if (!identical(unname(tools::md5sum(paths)), rules$data_files$md5)) stop("a data file's md5 differs from the rules")
rd <- function(f) as.data.frame(readRDS(file.path(data_dir, f)))
epa <- rd("team_epa_metrics.rds"); epa$game_date <- as.Date(epa$game_date)
sch <- rd("schedules_cache.rds"); sch$gameday <- as.Date(sch$gameday)
fatigue <- rd("fatigue_metrics.rds")
n_boot <- as.integer(Sys.getenv("JFS_N_BOOT", rules$n_boot)); seed <- rules$seed; level <- rules$interval_level
seasons <- 2003:2025
m <- nht_model_env(root)
if (m$MODERN_ERA_START_SEASON != JFS_BASELINE_FIRST_SEASON) stop("the first season is not the one in the rules")
sch <- sch[sch$season >= m$MODERN_ERA_START_SEASON & sch$season <= max(seasons), ]
if (anyDuplicated(sch$game_id) || anyNA(sch$game_type) || anyNA(sch$gameday)) stop("the schedule has a repeated game or a gap")
if (anyNA(sch$home_score) || anyNA(sch$away_score)) stop("a game of a finished season has no score")

# ---- 1. rebuild and match, before any score ---------------------------------------------------------
cat("rebuild\n")
starters <- m$get_qb_starter_table(c(m$MODERN_ERA_START_SEASON, seasons), sch, load_fn = function(season) rd(sprintf("depth_charts_%d.rds", season)))
g <- jfs_games(m, epa, sch, fatigue, starters, seasons)
want <- rules$forecast$must_match
blob <- tempfile(); system2("git", c("cat-file", "blob", paste0("HEAD:", want$file)), stdout = blob)
published <- read.csv(want$file)
match_gap <- psr_max_gap(g, data.frame(game_id = published$game_id, p = published[[want$column]]), "p")
cat("largest gap to the published forecasts:", format(match_gap), "over", nrow(g), "games\n")
if (match_gap > want$tolerance) stop("the rebuilt forecasts differ from the published ones; nothing was scored")
if (max(abs(pnorm(g$margin_forecast / m$NFL_MARGIN_SIGMA) - g$p)) > 1e-12) stop("the win chance is not the margin through the normal curve")

d <- g[!is.na(g$y), ]
counts <- list(rated = nrow(g), ties = sum(is.na(g$y)), scored = nrow(d), regular = sum(!d$postseason), postseason = sum(d$postseason),
               blocks_home_team_season = n_distinct(d$home_team_season), blocks_season = n_distinct(d$season), blocks_game = n_distinct(d$game),
               postseason_super_bowls = sum(d$game_type == "SB"), postseason_neutral = sum(d$postseason & d$neutral))
if (!isTRUE(all.equal(counts, lapply(rules$expected_counts, as.integer)))) stop("game counts differ from the rules: ", paste(names(counts), counts, collapse = ", "))
if (nzchar(Sys.getenv("JFS_REBUILD_ONLY"))) { cat("forecasts and counts match; stopping before any score\n"); quit(status = 0) }

# ---- 2. comparisons ---------------------------------------------------------------------------------
cat("scores\n")
score_of <- list(brier = nht_brier, logloss = nht_logloss, own = jfs_own)
all_games <- rules$checks[1]
checks <- c(setNames(list(rep(TRUE, nrow(d)), d$season != 2020, !d$neutral), rules$checks[1:3]),
            setNames(lapply(seasons, function(s) d$season != s), paste("without season", seasons)))
finish <- function(x, smallest) {
  main <- x$intervals[x$intervals$check == all_games, ]
  x$estimate <- main$estimate[1]
  x$smallest_difference <- smallest
  x$detectable <- max((main$hi - main$lo) / 2)
  x$verdict <- psr_verdict(x$intervals$lo, x$intervals$hi, smallest)
  x$too_few_to_judge <- startsWith(x$verdict, "cannot be told apart") && x$detectable > smallest
  x
}
run_checks <- function(one) bind_rows(lapply(names(checks), function(ck) bind_rows(lapply(rules$blocks, function(b)
  data.frame(check = ck, block = b, one(checks[[ck]], d[[b]]))))))
smallest_of <- function(score) rules$smallest_difference[[if (score == "logloss") "logloss" else "brier"]]
gap <- function(score) {
  s <- score_of[[score]](d$p, d$y)
  finish(list(n_postseason = sum(d$postseason), n_regular = sum(!d$postseason), postseason = mean(s[d$postseason]), regular = mean(s[!d$postseason]),
              intervals = run_checks(function(k, b) jfs_gap(s[k], d$postseason[k], b[k], n_boot, seed, level))), smallest_of(score))
}
against <- function(base, score) {
  s <- score_of[[score]](d$p, d$y); z <- score_of[[score]](d[[paste0("p_", base)]], d$y); po <- d$postseason
  finish(list(n_postseason = sum(po), forecast = mean(s[po]), baseline = mean(z[po]),
              intervals = run_checks(function(k, b) psr_interval((s - z)[k & po], b[k & po], n_boot, seed, level))), smallest_of(score))
}
comparisons <- list(gap_brier = gap("brier"), gap_logloss = gap("logloss"), gap_own = gap("own"))
for (score in c("brier", "logloss")) for (b in names(rules$baselines)) comparisons[[paste(b, score, sep = "_")]] <- against(b, score)
if (names(comparisons)[1] != rules$primary$name || !setequal(names(comparisons)[-1], names(rules$secondary))) stop("comparisons differ from the rules")

# ---- 3. shown without a verdict ----------------------------------------------------------------------
describe <- function(k, p = d$p) {
  x <- d[k, ]; p <- p[k]
  s <- list(brier = nht_brier(p, x$y), logloss = nht_logloss(p, x$y), correct = as.numeric((p > 0.5) == (x$y == 1)))
  list(games = nrow(x), brier = mean(s$brier), logloss = mean(s$logloss), correct = sum(s$correct), favourite = mean(pmax(p, 1 - p)), expected_brier = mean(p * (1 - p)),
       home_won = sum(x$y), forecast_home = mean(p), intervals = bind_rows(lapply(names(s), function(n) bind_rows(lapply(rules$blocks, function(b)
         data.frame(figure = n, block = b, psr_interval(s[[n]], x[[b]], n_boot, seed, level)))))))
}
po <- d$postseason
levels <- list(postseason = describe(po), regular = describe(!po))
baseline_levels <- list(postseason = lapply(d[po, c("p_coin", "p_home", "p_seed")], function(p) list(brier = mean(nht_brier(p, d$y[po])), logloss = mean(nht_logloss(p, d$y[po])), lowest = min(p), highest = max(p))),
                        regular = lapply(d[!po, c("p_coin", "p_home")], function(p) list(brier = mean(nht_brier(p, d$y[!po])), logloss = mean(nht_logloss(p, d$y[!po])), lowest = min(p), highest = max(p))))
cat("calibration\n")
calibration <- list(lines = jfs_calibration(d$p, d$y, po, d$home_team_season, n_boot, seed, level),
                    postseason = jfs_bins(d$p[po], d$y[po], 5), regular = jfs_bins(d$p[!po], d$y[!po], 10))
by_season <- d[po, ] |> group_by(season) |> summarise(games = n(), brier = mean(nht_brier(p, y)), expected_brier = mean(p * (1 - p)), correct = sum((p > 0.5) == (y == 1)), .groups = "drop") |> as.data.frame()
seeds <- jfs_seed_check(root, m, sch, d)

out <- list(
  settings = list(skill = rules$skill, issue = rules$issue, seed = seed, n_boot = n_boot, base = rules$base, seasons = range(seasons), interval_level = level),
  audit = list(source_commit = git("rev-parse", "HEAD"), rules_commit = git("log", "--diff-filter=A", "--format=%H", "--", at("rules.json")), counts = counts,
    published_games_md5_matches = identical(unname(tools::md5sum(blob)), want$md5_committed_bytes), published_max_gap_p = match_gap,
    missing_forecasts = sum(is.na(d$p)), schedule_games = nrow(sch), unrated_games = nrow(sch) - sum(sch$season == 2002) - nrow(g),
    qb_adjusted = list(postseason = sum(d$qb_shift[po] != 0), regular = sum(d$qb_shift[!po] != 0)),
    seed_check = list(games = nrow(seeds), agrees = sum(seeds$agrees), differs = seeds[!seeds$agrees, ])),
  comparisons = comparisons, levels = levels, baseline_levels = baseline_levels, calibration = calibration, by_season = by_season,
  exploratory = list(postseason_without_qb_adjustment = describe(po, d$p_no_qb)[c("games", "brier", "logloss", "correct")]))
write_json_atomic(out, at("study_results.json"), auto_unbox = TRUE, digits = 8, na = "null", pretty = TRUE)
gx <- g[setdiff(names(g), c("game", "p_coin"))]
num <- c("margin_forecast", "p", "p_no_qb", "p_home", "p_seed"); gx[num] <- lapply(gx[num], round, 6)
write_csv_atomic(gx, at("study_games.csv"), row.names = FALSE)
export <- Sys.getenv("JFS_EXPORT_DIR")
if (nzchar(export)) {
  dir.create(export, showWarnings = FALSE, recursive = TRUE)
  write_csv_atomic(sch[c("game_id", "season", "week", "game_type", "gameday", "home_team", "away_team", "home_score", "away_score", "location", "stadium")], file.path(export, "schedule.csv"), row.names = FALSE)
}
for (k in names(comparisons)) with(comparisons[[k]], cat(sprintf("%-14s %.5f  %s%s  (detectable %.5f)\n", k, estimate, verdict, if (too_few_to_judge) "; too few to judge" else "", detectable)))
