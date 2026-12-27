# ==============================================================================
# tools/neutral_home_term_study.R - forecasts with and without a home term at neutral sites
# (NFL_analytics#498). Rules: docs/research/neutral_home_term_rules.md/.json. Research only.
#
# Run from the repo root on a clean tree, with the listed data files in NHT_DATA_DIR:
#   NHT_DATA_DIR=<folder> Rscript tools/neutral_home_term_study.R
# Never downloads: it stops when a listed file is missing or its md5 differs.
# NHT_N_BOOT may lower the resamples for a smoke run.
# ==============================================================================
suppressPackageStartupMessages({library(dplyr); library(jsonlite)})
if (!file.exists("config.R")) stop("run from the repo root")
root <- normalizePath(".", winslash = "/")
source("R/neutral_home_term.R")
source("R/atomic_write.R")
rules <- fromJSON("docs/research/neutral_home_term_rules.json", simplifyVector = TRUE)
git <- function(...) system2("git", c(...), stdout = TRUE)
if (length(git("status", "--porcelain", "--untracked-files=no"))) stop("uncommitted changes to tracked files; commit first")
source_commit <- git("rev-parse", "HEAD")

data_dir <- Sys.getenv("NHT_DATA_DIR")
paths <- file.path(data_dir, rules$data_files$file)
if (!all(file.exists(paths))) stop("missing data files: ", paste(basename(paths)[!file.exists(paths)], collapse = ", "))
if (!identical(unname(tools::md5sum(paths)), rules$data_files$md5)) stop("a data file's md5 differs from the rules")
rd <- function(f) readRDS(file.path(data_dir, f))
epa <- rd("team_epa_metrics.rds"); epa$game_date <- as.Date(epa$game_date)
sch <- as.data.frame(rd("schedules_cache.rds")); sch$gameday <- as.Date(sch$gameday)
fatigue <- rd("fatigue_metrics.rds")
n_boot <- as.integer(Sys.getenv("NHT_N_BOOT", rules$n_boot))
seed <- rules$seed

# The base commit's own code, unpacked into a temporary folder.
tree <- tempfile("base_"); dir.create(tree)
tar_file <- tempfile(fileext = ".tar")
git("archive", "--format=tar", "-o", shQuote(tar_file), rules$base, "config.R", "team_ratings_engine.R", "R", "tools")
if (!file.exists(tar_file) || !file.size(tar_file)) stop("could not read the base commit ", rules$base)
untar(tar_file, exdir = tree, tar = "internal")
old <- nht_model_env(tree)
new <- nht_model_env(root)
if (exists("neutral_site_flags", envir = old, inherits = FALSE)) stop("the base tree already has the neutral rule")

seasons <- (new$MODERN_ERA_START_SEASON + 1L):max(sch$season)
depth <- bind_rows(lapply(new$MODERN_ERA_START_SEASON:max(sch$season), function(s) as.data.frame(rd(sprintf("depth_charts_%d.rds", s)))))
starters <- new$qb_starters_weekly_layout(depth)
cat("scoring old\n"); a_old <- nht_forecasts(old, epa, sch, fatigue, starters, seasons)
cat("scoring map\n"); a_map <- nht_forecasts(new, epa, sch[names(sch) != "location"], fatigue, starters, seasons)
cat("scoring new\n"); a_new <- nht_forecasts(new, epa, sch, fatigue, starters, seasons)
if (!identical(a_map$game_id, a_new$game_id)) stop("map and new cover different games")

i_old <- match(a_new$game_id, a_old$game_id)
g <- data.frame(a_new[c("game_id", "season", "week", "home_team", "away_team", "neutral", "home_margin")],
                p_old = a_old$p[i_old], p_map = a_map$p, p_new = a_new$p,
                margin_old = a_old$margin_forecast[i_old], margin_map = a_map$margin_forecast, margin_new = a_new$margin_forecast)
g$game_type <- sch$game_type[match(g$game_id, sch$game_id)]
g$listed <- g$game_id %in% new$NEUTRAL_SITE_GAME_IDS
g$block_team <- paste(g$season, new$current_team_code(g$home_team))
g$y <- ifelse(g$home_margin == 0, NA, as.integer(g$home_margin > 0))
d <- g[!is.na(g$y), ]

checks <- c(list("all games in the set" = function(x) rep(TRUE, nrow(x)),
                 "without the 20 listed games" = function(x) !x$listed,
                 "regular season only" = function(x) x$game_type == "REG",
                 "without 2020" = function(x) x$season != 2020),
            setNames(lapply(seasons, function(s) { force(s); function(x) x$season != s }), paste("without season", seasons)))
compare <- function(set, score, from, to, smallest) {
  x <- d[set, ]
  x$diff <- score(x[[to]], x$y) - score(x[[from]], x$y)
  rows <- list()
  for (ck in names(checks)) {
    z <- x[checks[[ck]](x), ]
    for (b in c("block_team", "season"))
      rows[[length(rows) + 1L]] <- data.frame(check = ck, block = if (b == "season") "season" else "home_team_season",
                                              nht_interval(z$diff, z[[b]], n_boot, seed))
  }
  tab <- bind_rows(rows)
  head2 <- tab[tab$check == "all games in the set", ]
  list(n_games = nrow(x), before = mean(score(x[[from]], x$y)), after = mean(score(x[[to]], x$y)),
       smallest_difference = smallest, detectable = max((head2$hi - head2$lo) / 2),
       verdict = nht_verdict(tab$lo, tab$hi, smallest), intervals = tab)
}
S <- rules$smallest_difference
neu <- d$neutral; everyone <- rep(TRUE, nrow(d)); both <- !is.na(d$p_old)
res <- list(
  neutral_brier = compare(neu, nht_brier, "p_map", "p_new", S$neutral),
  neutral_logloss = compare(neu, nht_logloss, "p_map", "p_new", S$neutral),
  all_brier = compare(everyone, nht_brier, "p_map", "p_new", S$all),
  all_logloss = compare(everyone, nht_logloss, "p_map", "p_new", S$all),
  map_brier = compare(both, nht_brier, "p_old", "p_map", S$all))

level <- function(set, p) { x <- d[set & !is.na(d[[p]]), ]
  list(n = nrow(x), brier = mean(nht_brier(x[[p]], x$y)), logloss = mean(nht_logloss(x[[p]], x$y)), correct = sum((x[[p]] > 0.5) == (x$y == 1))) }
gap <- function(m) nht_interval(g$home_margin[g$neutral] - g[[m]][g$neutral], g$block_team[g$neutral], n_boot, seed)
done <- sch[!is.na(sch$home_score) & !is.na(sch$away_score) & sch$season %in% seasons, ]
cur <- g$season == max(seasons)
# How much the neutral rows pull the ridge half's fitted home term (exploratory).
b0 <- function(x) as.numeric(as.matrix(coef(new$fit_ridge_massey(x), s = "lambda.min"))["(Intercept)", 1])
train <- a_new[a_new$season < max(seasons), ]
flag_known <- function(team) mean(paste(g$season, g$week, team)[g$game_type == "REG"] %in% paste(starters$season, starters$week, starters$team))

out <- list(
  settings = list(skill = rules$skill, issue = rules$issue, seed = seed, n_boot = n_boot, base = rules$base, seasons = range(seasons)),
  audit = list(source_commit = source_commit,
    completed_games = nrow(done), rated_old = nrow(a_old), rated_new = nrow(a_new), ties = sum(is.na(g$y)),
    unrated_new = setdiff(done$game_id, a_new$game_id),
    unrated_old_by_season = as.data.frame(table(season = done$season[!done$game_id %in% a_old$game_id]), stringsAsFactors = FALSE),
    unrated_old_by_team = as.data.frame(table(team = with(done[!done$game_id %in% a_old$game_id, ], c(home_team[home_team %in% names(new$RELOCATED_TEAM_CODES)], away_team[away_team %in% names(new$RELOCATED_TEAM_CODES)]))), stringsAsFactors = FALSE),
    duplicate_game_ids = sum(duplicated(sch$game_id)), missing_location = sum(is.na(done$location)),
    missing_game_type = sum(is.na(done$game_type)), location_values = as.list(table(done$location)),
    neutral_games = sum(g$neutral), neutral_decided = sum(neu), listed_decided = sum(d$listed),
    neutral_home_won = sum(d$y[neu]),
    neutral_by_season = as.data.frame(table(season = g$season[g$neutral]), stringsAsFactors = FALSE),
    qb_row_found_home = flag_known(g$home_team), qb_row_found_away = flag_known(g$away_team)),
  comparisons = res,
  levels = list(all_old = level(everyone, "p_old"), all_map = level(everyone, "p_map"), all_new = level(everyone, "p_new"),
                both_old = level(both, "p_old"), both_map = level(both, "p_map"), both_new = level(both, "p_new"),
                neutral_map = level(neu, "p_map"), neutral_new = level(neu, "p_new")),
  neutral_margin_gap = list(map = gap("margin_map"), new = gap("margin_new")),
  home_term_fitted = list(all_rows = b0(train), without_neutral_rows = b0(train[!train$neutral, ]), n_train = nrow(train), n_neutral = sum(train$neutral)),
  current_season = list(season = max(seasons), games = sum(cur), neutral_games = sum(cur & g$neutral),
    other_games_max_change_neutral_rule = max(abs(g$p_new - g$p_map)[cur & !g$neutral]),
    other_games_max_change_total = max(abs(g$p_new - g$p_old)[cur & !g$neutral]),
    other_games_mean_change_total = mean(abs(g$p_new - g$p_old)[cur & !g$neutral]),
    neutral_mean_change = mean((g$p_new - g$p_map)[cur & g$neutral]),
    map_old = level(d$season == max(seasons), "p_old"), new = level(d$season == max(seasons), "p_new")))
write_json_atomic(out, "docs/research/neutral_home_term_study_results.json", auto_unbox = TRUE, digits = 6, na = "null", pretty = TRUE)
num <- vapply(g, is.double, logical(1)); g[num] <- lapply(g[num], round, 6)
write_csv_atomic(g, "docs/research/neutral_home_term_study_games.csv", row.names = FALSE)
for (k in names(res)) with(res[[k]], cat(sprintf("%-16s n=%d %.4f -> %.4f  %s  (detectable %.4f)\n", k, n_games, before, after, verdict, detectable)))
