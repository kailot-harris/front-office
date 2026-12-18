# ==============================================================================
# tools/home_advantage_study_supplement.R  (WNBA_analytics#398, review of PR 400)
#
# Figures the independent review asked for, computed WITHOUT re-running the
# holdout stage: from the committed per-game CSV and results JSON, plus the
# box score and schedule caches (read only) for the Cup final hand-check and
# file fingerprints. No candidate is refitted and no forecast is re-scored.
#
# Writes docs/research/home_advantage_study_supplement.json.
# Usage (repo root): Rscript tools/home_advantage_study_supplement.R
# Env: WNBA_HA_DATA_ROOT (default repo root), HA_N_BOOT_DESC (default 1000).
# ==============================================================================

local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f)) setwd(normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE))
})
suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
source("config.R")
source("rolling_margin_model.R")
source("R/home_advantage.R")

ISSUE <- 398L
DATA_ROOT <- Sys.getenv("WNBA_HA_DATA_ROOT", ".")
N_DESC <- as.integer(Sys.getenv("HA_N_BOOT_DESC", "1000"))
csv <- read.csv("docs/research/home_advantage_study_games.csv", colClasses = c(game_id = "character"))
csv$game_date <- as.Date(csv$game_date)
res <- fromJSON("docs/research/home_advantage_study_results.json", simplifyVector = FALSE)
out <- list(note = "supplement for the PR 400 review; the holdout stage was not re-run")

# 1. Fingerprints of the data files read.
files <- c("data/box_scores_cache.rds", "cache/wnba_schedule_cache.rds", "cache/prediction_accuracy_log.rds")
out$data_files <- lapply(files, function(f) { p <- file.path(DATA_ROOT, f)
  list(file = f, bytes = unname(file.size(p)), md5 = unname(tools::md5sum(p))) })

# 2. Reconcile with config.R's 2.38 (2019 and 2021-2023).
rec <- csv[csv$season %in% c(2019, 2021, 2022, 2023) & !csv$cup_final & !is.na(csv$resid), ]
rec_all <- csv[csv$season %in% c(2019, 2021, 2022, 2023) & !is.na(csv$resid), ]
out$reconcile_config_comment <- list(seasons = c(2019, 2021, 2022, 2023),
  rated_games_without_cup_finals = nrow(rec), mean = mean(rec$resid), se = sd(rec$resid) / sqrt(nrow(rec)),
  rated_games_with_cup_finals = nrow(rec_all), mean_with_cup_finals = mean(rec_all$resid))

# 3. What two equal teams get in production.
out$equal_teams_home_win_probability <- pnorm(WNBA_HCA / WNBA_MARGIN_SIGMA)

# 4. Effective rolling window of production's model, measured on a toy league.
toy <- do.call(rbind, lapply(1:30, function(i) {
  m <- if (i == 1) 1000 else 0; d <- as.Date("2030-05-01") + i; id <- sprintf("T%03d", i)
  rbind(data.frame(game_id = id, season = 2030, game_date = d, team_short_display_name = "A",
                   opponent_team_short_display_name = "B", team_home_away = "home", team_score = 100 + m,
                   opponent_team_score = 100 - (i %% 2 == 0), team_winner = TRUE),
        data.frame(game_id = id, season = 2030, game_date = d, team_short_display_name = "B",
                   opponent_team_short_display_name = "A", team_home_away = "away", team_score = 100 - (i %% 2 == 0),
                   opponent_team_score = 100 + m, team_winner = FALSE)) }))
rdt <- ha_rating_diff(toy, ROLLING_WINDOW_SIZE)
out$rolling_window <- list(config_value = ROLLING_WINDOW_SIZE,
  games_averaged_at_most = sum(abs(rdt$rating_diff) > 10))

# 5. Days without a pre-game rating, per season (from the results audit).
out$no_pregame_rating <- lapply(res$audit$games_per_season, function(g) list(season = g$season, games = g$no_pregame_rating))

# 6. Part 3 with intervals: split-half r by team-season bootstrap; holdout variance split.
tg_of <- function(r) rbind(
  data.frame(unit = paste(r$season, r$home_team), game_date = r$game_date, game_id = r$game_id, is_home = TRUE, resid = r$resid),
  data.frame(unit = paste(r$season, r$away_team), game_date = r$game_date, game_id = r$game_id, is_home = FALSE, resid = -r$resid))
part3 <- function(period) {
  r <- csv[csv$period == period & !csv$cup_final & !is.na(csv$resid), ]
  tg <- tg_of(r); units <- unique(tg$unit)
  curve <- lapply(3:8, function(n) {
    x <- ha_split_half(tg, n)
    if (x$units < 30) return(list(n_per_half = n, team_seasons = x$units, r = NA, reported = FALSE))
    set.seed(ISSUE)
    bs <- replicate(N_DESC, { pick <- sample(units, length(units), replace = TRUE)
      tt <- do.call(rbind, lapply(seq_along(pick), function(i) { z <- tg[tg$unit == pick[i], ]; z$unit <- i; z }))
      ha_split_half(tt, n)$r })
    q <- quantile(bs, c(0.025, 0.975), na.rm = TRUE, names = FALSE)
    list(n_per_half = n, team_seasons = x$units, r = x$r, r_lo = q[1], r_hi = q[2], n_blocks = length(units), reported = TRUE) })
  fig <- tg %>% group_by(unit) %>% summarise(f = mean(resid[is_home]) - mean(resid[!is_home]),
    se2 = var(resid[is_home]) / sum(is_home) + var(resid[!is_home]) / sum(!is_home), .groups = "drop")
  list(period = period, curve = curve, team_seasons = nrow(fig), variance_observed = var(fig$f),
       variance_chance = mean(fig$se2), share_not_chance = max(0, 1 - mean(fig$se2) / var(fig$f)))
}
out$part3_fit <- part3("fit"); out$part3_holdout <- part3("holdout")

# 7. Cup final hand-check, as far as the cache allows (no venue field).
box <- readRDS(file.path(DATA_ROOT, "data/box_scores_cache.rds")); box <- box[box$season_type == 2, ]
g <- ha_game_rows(box)
out$cup_final_check <- lapply(res$audit$cup_finals$games, function(cf) {
  s <- cf$season; gs <- g[g$season == s, ]; d <- as.Date(cf$date)
  days <- sort(unique(gs$game_date))
  cnt <- table(c(gs$home_team, gs$away_team))
  pair <- c(cf$listed_home, cf$listed_away)
  meet <- gs[gs$home_team %in% pair & gs$away_team %in% pair, ]
  med <- median(as.numeric(gs$game_id))
  list(season = s, game_id = cf$game_id, date = cf$date,
       league_games_that_day = sum(gs$game_date == d),
       days_since_previous_league_game = as.integer(d - max(days[days < d])),
       days_to_next_league_game = as.integer(min(days[days > d]) - d),
       finalists_games = as.integer(cnt[pair]), usual_games = as.integer(names(which.max(table(as.integer(cnt))))),
       meetings = nrow(meet),
       id_distance_from_median = abs(as.numeric(cf$game_id) - med),
       next_largest_meeting_id_distance = sort(abs(as.numeric(meet$game_id) - med), decreasing = TRUE)[2],
       venue = "not in the cache")
})

# 8. Teams per season (franchise changes) and postseason without 2020.
out$teams_per_season <- lapply(split(csv, csv$season), function(x) list(season = x$season[1],
  teams = length(unique(c(x$home_team, x$away_team))), team_list = sort(unique(c(x$home_team, x$away_team)))))
names(out$teams_per_season) <- NULL
ps <- res$holdout$postseason$by_season
keep <- Filter(function(p) p$season != 2020, ps)
out$postseason_without_2020 <- list(games = sum(vapply(keep, function(p) p$games, 0)),
  home_wins = sum(vapply(keep, function(p) p$home_wins, 0)))
out$postseason_without_2020$home_share <- out$postseason_without_2020$home_wins / out$postseason_without_2020$games

write_lines_atomic(as.character(toJSON(out, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE)),
                   "docs/research/home_advantage_study_supplement.json", check = "json")
message("supplement written")
