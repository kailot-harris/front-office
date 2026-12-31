# ==============================================================================
# tools/garbage_time_study.R - do the ratings forecast better without lopsided late plays?
# (NFL_analytics#528). Rules: docs/research/garbage_time_rules.md/.json. Research only.
#
# Run from the repo root on a clean tree, with the listed data files in GTS_DATA_DIR:
#   GTS_DATA_DIR=<folder> Rscript tools/garbage_time_study.R
# Never downloads: it stops when a listed file is missing or its md5 differs.
# GTS_N_BOOT may lower the resamples for a smoke run. GTS_REBUILD_ONLY=1 stops after the production
# forecasts have been matched with the published ones, before any score.
# GTS_EXPORT_DIR (optional) receives plays and ratings as CSV for tools/garbage_time_check.py.
# ==============================================================================
suppressPackageStartupMessages({library(dplyr); library(jsonlite)})
if (!file.exists("config.R")) stop("run from the repo root")
root <- normalizePath(".", winslash = "/")
source("R/neutral_home_term.R")
source("R/postseason_ratings.R")   # psr_interval(), psr_verdict(), psr_max_gap(), psr_calibration()
source("R/garbage_time.R")
source("R/atomic_write.R")
at <- function(f) file.path("docs/research", paste0("garbage_time_", f))
rules <- fromJSON(at("rules.json"))
git <- function(...) system2("git", c(...), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files; commit first")
own <- c("R/garbage_time.R", "tools/garbage_time_study.R")
if (!setequal(git("ls-files", own), own)) stop("the study's own code is not committed")

data_dir <- Sys.getenv("GTS_DATA_DIR")
paths <- file.path(data_dir, rules$data_files$file)
if (!all(file.exists(paths))) stop("missing data files: ", paste(basename(paths)[!file.exists(paths)], collapse = ", "))
if (!identical(unname(tools::md5sum(paths)), rules$data_files$md5)) stop("a data file's md5 differs from the rules")
rd <- function(f) as.data.frame(readRDS(file.path(data_dir, f)))
seasons <- 2003:2025
n_boot <- as.integer(Sys.getenv("GTS_N_BOOT", rules$n_boot)); seed <- rules$seed; level <- rules$interval_level
set.seed(seed)
m <- nht_model_env(root)
A <- rules$definitions$A
if (A$margin_over != m$GARBAGE_TIME_ABS_SCORE_DIFF) stop("definition A is not the limit in config.R")
epa <- rd("team_epa_metrics.rds"); epa$game_date <- as.Date(epa$game_date)
sch <- rd("schedules_cache.rds"); sch$gameday <- as.Date(sch$gameday)
fatigue <- rd("fatigue_metrics.rds")
sch <- sch[sch$season >= m$MODERN_ERA_START_SEASON & sch$season <= max(seasons), ]
if (anyDuplicated(sch$game_id) || anyNA(sch$game_type) || anyNA(sch$gameday)) stop("the schedule has a repeated game or a gap")
if (anyNA(sch$home_score) || anyNA(sch$away_score)) stop("a game of a finished season has no score")

# ---- 1. plays: the ratings table must come back from them -------------------------------------------
cat("plays\n")
pbp <- rd("pbp_cache.rds")
pbp <- pbp[pbp$season >= m$MODERN_ERA_START_SEASON & pbp$season <= max(seasons), ]
if (anyDuplicated(pbp[c("game_id", "play_id")])) stop("a play is listed twice")
plays <- gt_rating_plays(pbp)
no_score <- sum(is.na(plays$score_differential))
if (nrow(plays) != rules$expected_plays$rated || no_score != rules$expected_plays$without_score) stop("the number of plays differs from the rules")
if (!setequal(plays$game_id, sch$game_id)) stop("the plays and the schedule hold different games")
scale_plays <- mean(epa$n_off_plays, na.rm = TRUE)   # production's scale: the whole file's average
epa <- epa[epa$season <= max(seasons), ]
raw <- gt_team_games(plays, rep(FALSE, nrow(plays)), 1)
i <- match(paste(epa$game_id, epa$team), paste(raw$game_id, raw$team))
if (anyNA(i) || nrow(raw) != nrow(epa) || any(raw$off_plays[i] != epa$n_off_plays)) stop("the plays and the ratings table hold different team-games")
rebuilt <- gt_table(epa, raw, c("off", "def"), m$ROLLING_WINDOW_SIZE); sorted <- arrange(epa, team, game_date, week)
ratings_gap <- max(abs(rebuilt$off_epa_per_play_roll - sorted$off_epa_per_play_roll), abs(rebuilt$def_epa_per_play_allowed_roll - sorted$def_epa_per_play_allowed_roll))
cat("largest gap between the ratings table and its rebuild from plays:", format(ratings_gap), "\n")
if (ratings_gap > rules$forecast$ratings_tolerance) stop("the plays do not give the ratings table back")
epa$n_off_plays <- scale_plays

# ---- 2. forecasts: production must match the published ones, before any score --------------------------
cat("forecasts\n")
starters <- m$get_qb_starter_table(c(m$MODERN_ERA_START_SEASON, seasons), sch, load_fn = function(season) rd(sprintf("depth_charts_%d.rds", season)))
fc <- gt_forecasts(m, epa, plays, sch, fatigue, starters, seasons, rules$definitions, rules$variants)
g <- gt_games(m, sch, fc, starters)
want <- rules$forecast$must_match
blob <- tempfile(); system2("git", c("cat-file", "blob", paste0("HEAD:", want$file)), stdout = blob)
published <- read.csv(want$file)
match_gap <- psr_max_gap(data.frame(game_id = g$game_id, p = g$p_production), data.frame(game_id = published$game_id, p = published[[want$column]]), "p")
cat("largest gap to the published forecasts:", format(match_gap), "over", nrow(g), "games\n")
if (match_gap > want$tolerance) stop("the rebuilt forecasts differ from the published ones; nothing was scored")
d <- g[!is.na(g$y), ]
counts <- list(rated = nrow(g), ties = sum(is.na(g$y)), scored = nrow(d), regular = sum(!d$postseason), postseason = sum(d$postseason),
               blocks_home_team_season = n_distinct(d$home_team_season), blocks_season = n_distinct(d$season))
if (!isTRUE(all.equal(counts, lapply(rules$expected_counts, as.integer)))) stop("game counts differ from the rules: ", paste(names(counts), counts, collapse = ", "))
if (nzchar(Sys.getenv("GTS_REBUILD_ONLY"))) { cat("ratings, forecasts and counts match; stopping before any score\n"); quit(status = 0) }

# ---- 3. comparisons ------------------------------------------------------------------------------------
cat("scores\n")
score_of <- list(brier = nht_brier, logloss = nht_logloss)
groups <- list(regular = !d$postseason, postseason = d$postseason)
all_games <- rules$checks[1]
checks <- c(setNames(list(rep(TRUE, nrow(d)), d$season != 2020, !d$neutral), rules$checks[1:3]),
            setNames(lapply(seasons, function(s) d$season != s), paste("without season", seasons)))
compare <- function(what) {   # what: list(new, old, score, games); new and old are columns of the per-game table
  k0 <- groups[[what$games]]
  new <- score_of[[what$score]](d[[what$new]], d$y); old <- score_of[[what$score]](d[[what$old]], d$y)
  smallest <- rules$smallest_difference[[what$games]][[what$score]]
  iv <- bind_rows(lapply(names(checks), function(ck) bind_rows(lapply(rules$blocks, function(b) {
    k <- k0 & checks[[ck]]
    data.frame(check = ck, block = b, psr_interval((new - old)[k], d[[b]][k], n_boot, seed, level))
  }))))
  main <- iv[iv$check == all_games, ]
  verdict <- psr_verdict(iv$lo, iv$hi, smallest); detectable <- max((main$hi - main$lo) / 2)
  list(games = sum(k0), new = mean(new[k0]), old = mean(old[k0]), estimate = main$estimate[1], smallest_difference = smallest, detectable = detectable,
       verdict = verdict, too_few_to_judge = startsWith(verdict, "cannot be told apart") && detectable > smallest, intervals = iv)
}
comparisons <- lapply(c(setNames(list(rules$primary), rules$primary$name), rules$secondary), compare)

# ---- 4. shown without a verdict --------------------------------------------------------------------------
versions <- names(fc)
levels <- lapply(groups, function(k) bind_rows(lapply(versions, function(v) {
  p <- d[[paste0("p_", v)]][k]; h <- d[[paste0("half_", v)]][k]; y <- d$y[k]; cal <- psr_calibration(p, y)
  data.frame(version = v, games = sum(k), brier = mean(nht_brier(p, y)), logloss = mean(nht_logloss(p, y)), correct = sum((p > .5) == (y == 1)),
             slope = cal$slope, intercept = cal$intercept, ratings_brier = mean(nht_brier(h, y)), ratings_logloss = mean(nht_logloss(h, y)),
             mean_move = mean(abs(p - d$p_production[k])), largest_move = max(abs(p - d$p_production[k])), other_side = sum((p > .5) != (d$p_production[k] > .5)))
})))
reg <- d[!d$postseason, ]
new <- "p_drop_A"
calibration <- list(production = psr_calibration(reg$p_production, reg$y)$groups, drop_A = psr_calibration(reg[[new]], reg$y)$groups)
by_season <- reg |> group_by(season) |> summarise(games = n(), production = mean(nht_brier(p_production, y)), drop_A = mean(nht_brier(p_drop_A, y)), .groups = "drop") |>
  mutate(difference = drop_A - production) |> as.data.frame()

# Plays left out, by team-season; and each season's plain and adjusted averages under definition A.
late <- lapply(rules$definitions, function(x) gt_late(plays, x$qtr_min, x$margin_over))
season_of <- setNames(sch$season, sch$game_id)
tgs <- lapply(late, function(l) gt_team_games(plays, l, 0))
ts <- bind_rows(lapply(split(seq_len(nrow(raw)), paste(season_of[raw$game_id], raw$team)), function(j) {
  row <- data.frame(season = season_of[[raw$game_id[j[1]]]], team = raw$team[j[1]], games = length(j), off_plays = sum(raw$off_plays[j]), def_plays = sum(raw$def_plays[j]))
  for (n in names(late)) { row[[paste0("off_late_", n)]] <- sum(tgs[[n]]$off_late[j]); row[[paste0("def_late_", n)]] <- sum(tgs[[n]]$def_late[j]) }
  a <- tgs$A
  row$off_raw <- weighted.mean(raw$off[j], raw$off_plays[j]); row$off_adjusted <- weighted.mean(a$off[j], (a$off_plays - a$off_late)[j])
  row$def_raw <- weighted.mean(raw$def[j], raw$def_plays[j]); row$def_adjusted <- weighted.mean(a$def[j], (a$def_plays - a$def_late)[j])
  row
}))
removed <- bind_rows(lapply(names(late), function(n) {
  o <- 100 * ts[[paste0("off_late_", n)]] / ts$off_plays; f <- 100 * ts[[paste0("def_late_", n)]] / ts$def_plays
  data.frame(definition = n, plays = nrow(plays), late = sum(late[[n]]), games = n_distinct(plays$game_id), games_with_late = n_distinct(plays$game_id[late[[n]]]),
             team_seasons = nrow(ts), off_min = min(o), off_median = median(o), off_max = max(o), def_min = min(f), def_median = median(f), def_max = max(f),
             fewest_plays_left = min(tgs[[n]]$off_plays - tgs[[n]]$off_late))
}))
by_team <- ts |> group_by(team) |> summarise(across(c(off_plays, def_plays, starts_with("off_late_"), starts_with("def_late_")), sum), .groups = "drop") |> as.data.frame()

out <- list(
  settings = list(skill = rules$skill, issue = rules$issue, seed = seed, n_boot = n_boot, base = rules$base, seasons = range(seasons), interval_level = level),
  audit = list(source_commit = git("rev-parse", "HEAD"), rules_commit = git("log", "--diff-filter=A", "--format=%H", "--", at("rules.json")), counts = counts,
    published_games_md5_matches = identical(unname(tools::md5sum(blob)), want$md5_committed_bytes), published_max_gap_p = match_gap, ratings_max_gap = ratings_gap,
    play_rows = nrow(pbp), rated_plays = nrow(plays), plays_without_score = no_score, plays_without_epa = sum(!is.na(pbp$posteam) & is.na(pbp$epa)), team_games = nrow(raw),
    qb_adjusted = list(regular = sum(reg$qb_shift != 0), postseason = sum(d$qb_shift[d$postseason] != 0))),
  comparisons = comparisons, levels = levels, calibration = calibration, by_season = by_season, removed = removed, by_team = by_team)
write_json_atomic(out, at("study_results.json"), auto_unbox = TRUE, digits = 8, na = "null", pretty = TRUE)
num <- c("elo_margin", grep("^(p|ridge|half)_", names(g), value = TRUE)); gx <- g[setdiff(names(g), grep("^half_", names(g), value = TRUE))]
num <- intersect(num, names(gx)); gx[num] <- lapply(gx[num], round, 6)
write_csv_atomic(gx, at("study_games.csv"), row.names = FALSE)
r6 <- c("off_raw", "off_adjusted", "def_raw", "def_adjusted"); ts[r6] <- lapply(ts[r6], round, 6)
write_csv_atomic(ts, at("study_team_seasons.csv"), row.names = FALSE)
export <- Sys.getenv("GTS_EXPORT_DIR")
if (nzchar(export)) {
  dir.create(export, showWarnings = FALSE, recursive = TRUE)
  write_csv_atomic(pbp[c("game_id", "play_id", "posteam", "defteam", "qtr", "score_differential", "epa")], file.path(export, "plays.csv"), row.names = FALSE)
  write_csv_atomic(sch[c("game_id", "season", "week", "game_type", "gameday", "home_team", "away_team", "home_score", "away_score", "location")], file.path(export, "schedule.csv"), row.names = FALSE)
  write_csv_atomic(bind_rows(lapply(versions, function(v) cbind(version = v, fc[[v]]))), file.path(export, "ratings.csv"), row.names = FALSE)
  writeLines(format(scale_plays, digits = 15), file.path(export, "scale.txt"))
}
for (k in names(comparisons)) with(comparisons[[k]], cat(sprintf("%-22s %.5f  %s%s  (detectable %.5f)\n", k, estimate, verdict, if (too_few_to_judge) "; too few to judge" else "", detectable)))
