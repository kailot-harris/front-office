# ==============================================================================
# tools/game_fade_study.R - how fast should older games fade in the team ratings?
# (NFL_analytics#536). Rules: docs/research/game_fade_rules.md/.json. Research only.
#
# Run from the repo root on a clean tree, with the listed data files in GFS_DATA_DIR:
#   GFS_DATA_DIR=<folder> Rscript tools/game_fade_study.R
# Never downloads: it stops when a listed file is missing or its md5 differs.
# GFS_N_BOOT may lower the resamples for a smoke run. GFS_REBUILD_ONLY=1 stops after production's
# forecasts have been matched with the published ones, before any other fade is built.
# GFS_EXPORT_DIR (optional) receives per-game figures and ratings for tools/game_fade_check.py.
# ==============================================================================
suppressPackageStartupMessages({library(dplyr); library(jsonlite)})
if (!file.exists("config.R")) stop("run from the repo root")
root <- normalizePath(".", winslash = "/")
source("R/neutral_home_term.R")
source("R/postseason_ratings.R")   # psr_interval(), psr_verdict(), psr_max_gap(), psr_calibration()
source("R/garbage_time.R")         # gt_roll(), gt_games()
source("R/game_fade.R")
source("R/atomic_write.R")
at <- function(f) file.path("docs/research", paste0("game_fade_", f))
rules <- fromJSON(at("rules.json"))
git <- function(...) system2("git", c(...), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files; commit first")
own <- c("R/game_fade.R", "tools/game_fade_study.R")
if (!setequal(git("ls-files", own), own)) stop("the study's own code is not committed")

data_dir <- Sys.getenv("GFS_DATA_DIR")
paths <- file.path(data_dir, rules$data_files$file)
if (!all(file.exists(paths))) stop("missing data files: ", paste(basename(paths)[!file.exists(paths)], collapse = ", "))
if (!identical(unname(tools::md5sum(paths)), rules$data_files$md5)) stop("a data file's md5 differs from the rules")
rd <- function(f) as.data.frame(readRDS(file.path(data_dir, f)))
seasons <- 2003:2025; first_fit <- rules$fit_seasons$first; score <- rules$score_seasons[1]:rules$score_seasons[2]
n_boot <- as.integer(Sys.getenv("GFS_N_BOOT", rules$n_boot)); seed <- rules$seed; level <- rules$interval_level
versions <- names(rules$versions)
set.seed(seed)
m <- nht_model_env(root)
epa <- rd("team_epa_metrics.rds"); epa$game_date <- as.Date(epa$game_date)
sch <- rd("schedules_cache.rds"); sch$gameday <- as.Date(sch$gameday)
fatigue <- rd("fatigue_metrics.rds")
sch <- sch[sch$season >= m$MODERN_ERA_START_SEASON & sch$season <= max(seasons), ]
if (anyDuplicated(sch$game_id) || anyNA(sch$game_type) || anyNA(sch$gameday)) stop("the schedule has a repeated game or a gap")
if (anyNA(sch$home_score) || anyNA(sch$away_score)) stop("a game of a finished season has no score")

# ---- 1. the ratings table must come back from its own per-game figures --------------------------------
scale_plays <- mean(epa$n_off_plays, na.rm = TRUE)   # production's scale: the whole file's average
epa <- epa[epa$season <= max(seasons), ]
if (anyDuplicated(epa[c("game_id", "team")]) || !setequal(epa$game_id, sch$game_id) || any(table(epa$game_id) != 2)) stop("the ratings table and the schedule hold different games")
sorted <- arrange(epa, team, game_date, week); rebuilt <- gf_table(epa, list(type = "window"), m$ROLLING_WINDOW_SIZE)
ratings_gap <- max(abs(rebuilt$off_epa_per_play_roll - sorted$off_epa_per_play_roll), abs(rebuilt$def_epa_per_play_allowed_roll - sorted$def_epa_per_play_allowed_roll))
cat("largest gap between the ratings table and its rebuild:", format(ratings_gap), "\n")
if (ratings_gap > rules$forecast$ratings_tolerance) stop("the per-game figures do not give the ratings table back")
epa$n_off_plays <- scale_plays

# ---- 2. forecasts: production must match the published ones, before any other fade ----------------------
starters <- m$get_qb_starter_table(c(m$MODERN_ERA_START_SEASON, seasons), sch, load_fn = function(season) rd(sprintf("depth_charts_%d.rds", season)))
want <- rules$forecast$must_match
blob <- tempfile(); system2("git", c("cat-file", "blob", paste0("HEAD:", want$file)), stdout = blob)
published <- read.csv(want$file)
prod <- nht_forecasts(m, epa, sch, fatigue, starters, seasons)
match_gap <- psr_max_gap(prod[c("game_id", "p")], data.frame(game_id = published$game_id, p = published[[want$column]]), "p")
cat("largest gap to the published forecasts:", format(match_gap), "over", nrow(prod), "games\n")
if (match_gap > want$tolerance) stop("the rebuilt forecasts differ from the published ones; nothing was scored")
part_of <- function(week) c("early", "middle", "late")[1 + (week >= rules$parts$middle[1]) + (week >= rules$parts$late[1])]
s <- sch[match(prod$game_id, sch$game_id), ]; k <- s$season %in% score & s$home_score != s$away_score; r <- k & s$game_type == "REG"
counts <- list(rated = nrow(s), ties = sum(s$home_score == s$away_score), scored = sum(k), regular = sum(r), postseason = sum(k & !r),
  early = sum(part_of(s$week[r]) == "early"), middle = sum(part_of(s$week[r]) == "middle"), late = sum(part_of(s$week[r]) == "late"),
  blocks_home_team_season = n_distinct(paste(s$season, m$current_team_code(s$home_team))[r]), blocks_season = n_distinct(s$season[r]))
if (!isTRUE(all.equal(counts, lapply(rules$expected_counts, as.integer)))) stop("game counts differ from the rules: ", paste(names(counts), counts, collapse = ", "))
if (nzchar(Sys.getenv("GFS_REBUILD_ONLY"))) { cat("ratings, forecasts and counts match; stopping before any other fade\n"); quit(status = 0) }

cat("forecasts of every version\n")
fc <- gf_forecasts(m, epa, sch, fatigue, starters, seasons, rules$versions)
g <- gt_games(m, sch, fc, starters)
if (!identical(g$p_production, prod$p)) stop("production changed between two runs")
all_scored <- g[!is.na(g$y), ]

# ---- 3. picks, then comparisons --------------------------------------------------------------------------
picks <- gf_picks(all_scored, first_fit, score, versions)
d <- gf_add_picked(all_scored, picks)
part <- part_of(d$week)
score_of <- list(brier = nht_brier, logloss = nht_logloss)
groups <- c(list(regular = !d$postseason), lapply(setNames(nm = c("early", "middle", "late")), function(x) !d$postseason & part == x), list(postseason = d$postseason))
all_games <- rules$checks[1]
checks <- c(setNames(list(rep(TRUE, nrow(d)), !d$neutral), rules$checks[1:2]), setNames(lapply(score, function(x) d$season != x), paste("without season", score)))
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

# ---- 4. is one rate settled? ---------------------------------------------------------------------------------
fit <- all_scored[all_scored$season >= first_fit & !all_scored$postseason, ]
share_row <- function(rows, through) bind_rows(lapply(rules$blocks, function(b)
  data.frame(through = through, block = b, games = nrow(rows), n_blocks = n_distinct(rows[[b]]), t(gf_pick_shares(rows, versions, b, n_boot, seed)))))
shares <- bind_rows(lapply(c(score - 1L, max(score)) |> unique(), function(y) share_row(fit[fit$season <= y, ], y)))
last <- shares[shares$through == max(score), ]
season_brier <- as.data.frame(t(vapply(split(fit, fit$season), function(x) colMeans(gf_misses(x, versions)), numeric(length(versions)))))
by_season <- data.frame(season = as.integer(rownames(season_brier)), games = as.vector(table(fit$season)), season_brier, lowest = versions[max.col(-as.matrix(season_brier), "first")], row.names = NULL)
by_season$pick <- unname(picks[as.character(by_season$season)])
stability <- list(picks = data.frame(season = score, pick = unname(picks)), shares = shares, by_season = by_season,
  settled = n_distinct(picks) == 1 && all(last[[picks[[1]]]] >= .95), all_seasons_pick = versions[which.min(colMeans(gf_misses(fit, versions)))])

# ---- 5. shown without a verdict --------------------------------------------------------------------------------
levels <- lapply(groups, function(k) bind_rows(lapply(c("picked", versions), function(v) {
  p <- d[[paste0("p_", v)]][k]; h <- d[[paste0("half_", v)]][k]; y <- d$y[k]; cal <- psr_calibration(p, y)
  data.frame(version = v, games = sum(k), brier = mean(nht_brier(p, y)), logloss = mean(nht_logloss(p, y)), correct = sum((p > .5) == (y == 1)),
             slope = cal$slope, intercept = cal$intercept, ratings_brier = mean(nht_brier(h, y)),
             mean_move = mean(abs(p - d$p_production[k])), largest_move = max(abs(p - d$p_production[k])), other_side = sum((p > .5) != (d$p_production[k] > .5)))
})))
reg <- d[!d$postseason, ]
calibration <- list(production = psr_calibration(reg$p_production, reg$y)$groups, picked = psr_calibration(reg$p_picked, reg$y)$groups)

out <- list(
  settings = list(skill = rules$skill, issue = rules$issue, seed = seed, n_boot = n_boot, base = rules$base, interval_level = level),
  audit = list(source_commit = git("rev-parse", "HEAD"), rules_commit = git("log", "--diff-filter=A", "--format=%H", "--", at("rules.json")), counts = counts,
    published_games_md5_matches = identical(unname(tools::md5sum(blob)), want$md5_committed_bytes), published_max_gap_p = match_gap, ratings_max_gap = ratings_gap, team_games = nrow(epa),
    fit_games = list(first_pick = sum(fit$season < min(score)), last_pick = sum(fit$season < max(score)))),
  comparisons = comparisons, stability = stability, levels = levels, calibration = calibration)
write_json_atomic(out, at("study_results.json"), auto_unbox = TRUE, digits = 8, na = "null", pretty = TRUE)
gx <- g[setdiff(names(g), grep("^half_", names(g), value = TRUE))]
num <- c("elo_margin", grep("^(p|ridge)_", names(gx), value = TRUE)); gx[num] <- lapply(gx[num], round, 6)
write_csv_atomic(gx, at("study_games.csv"), row.names = FALSE)
export <- Sys.getenv("GFS_EXPORT_DIR")
if (nzchar(export)) {
  dir.create(export, showWarnings = FALSE, recursive = TRUE)
  write_csv_atomic(epa[c("game_id", "season", "week", "game_date", "team", "off_epa_per_play", "def_epa_per_play_allowed")], file.path(export, "team_games.csv"), row.names = FALSE)
  write_csv_atomic(sch[c("game_id", "season", "week", "game_type", "gameday", "home_team", "away_team", "home_score", "away_score", "location")], file.path(export, "schedule.csv"), row.names = FALSE)
  keep <- c("game_id", "home_raw", "away_raw", "home_prior", "away_prior", "home_gp", "away_gp", "ridge_margin")
  write_csv_atomic(bind_rows(lapply(versions, function(v) cbind(version = v, fc[[v]][keep]))), file.path(export, "ratings.csv"), row.names = FALSE)
  writeLines(format(scale_plays, digits = 15), file.path(export, "scale.txt"))
}
print(stability[c("picks", "settled", "all_seasons_pick")])
for (n in names(comparisons)) with(comparisons[[n]], cat(sprintf("%-28s %.5f  %s%s  (detectable %.5f)\n", n, estimate, verdict, if (too_few_to_judge) "; too few to judge" else "", detectable)))
