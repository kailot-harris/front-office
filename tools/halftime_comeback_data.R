# ==============================================================================
# tools/halftime_comeback_data.R - inputs for the halftime comeback study
# (front-office#380)
#
# Builds, per season, a small cache of
#   cache/halftime/states_<season>.rds   hc_game_states() of the season's
#                                        regular-season play-by-play;
#   cache/halftime/results_<season>.rds  completed regular-season results
#                                        (Elo inputs) from the ESPN schedule.
# Sources: hoopR::load_nba_pbp() and hoopR::load_nba_schedule() (ESPN, the same
# releases the leader reliability study uses). For the season in progress the
# pipeline's own play-by-play cache (cache/nba_pbp_<season>.rds) is read, and
# its results come from the same play-by-play (final scores).
#
# Usage: Rscript tools/halftime_comeback_data.R [primary_cache_dir]
# ==============================================================================

source("R/elo.R")
source("R/halftime_comebacks.R")

HC_DATA_DIR <- file.path("cache", "halftime")
dir.create(HC_DATA_DIR, recursive = TRUE, showWarnings = FALSE)

HC_NBA_TEAMS <- c("ATL", "BKN", "BOS", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GS",
                  "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NO", "NY",
                  "OKC", "ORL", "PHI", "PHX", "POR", "SA", "SAC", "TOR", "UTAH", "WSH")

hc_schedule_results <- function(season) {
  s <- as.data.frame(hoopR::load_nba_schedule(season))
  s <- s[as.integer(s$season_type) == 2L & s$status_type_completed %in% TRUE &
           s$home_abbreviation %in% HC_NBA_TEAMS & s$away_abbreviation %in% HC_NBA_TEAMS, ]
  data.frame(season = season, game_id = as.character(s$id), game_date = as.Date(substr(s$date, 1, 10)),
             home = s$home_abbreviation, away = s$away_abbreviation,
             home_pts = as.numeric(s$home_score), away_pts = as.numeric(s$away_score),
             neutral = s$neutral_site %in% TRUE, stringsAsFactors = FALSE)
}

hc_pbp_season <- function(season, primary_cache = NULL) {
  if (!is.null(primary_cache)) {
    f <- file.path(primary_cache, sprintf("nba_pbp_%d.rds", season))
    if (file.exists(f)) return(readRDS(f))
  }
  hoopR::load_nba_pbp(seasons = season)
}

args <- commandArgs(trailingOnly = TRUE)
primary_cache <- if (length(args)) args[1] else NULL
seasons_results <- 2016:2026            # Elo chain: 2016 seeds 2017; 2020 carries into 2021
seasons_states  <- c(2017:2019, 2021:2026)
current_season  <- 2027L

for (s in seasons_results) {
  f <- file.path(HC_DATA_DIR, sprintf("results_%d.rds", s))
  if (file.exists(f)) next
  message("results ", s); saveRDS(hc_schedule_results(s), f)
}
for (s in c(seasons_states, current_season)) {
  f <- file.path(HC_DATA_DIR, sprintf("states_%d.rds", s))
  if (file.exists(f) && s != current_season) next
  message("play-by-play ", s)
  p <- hc_pbp_season(s, if (s == current_season) primary_cache else NULL)
  st <- hc_game_states(p)
  st$season <- s
  message(sprintf("  %d games; dropped %s", nrow(st), paste(names(attr(st, "dropped")), unlist(attr(st, "dropped")), collapse = ", ")))
  saveRDS(st, f)
  rm(p); gc()
}
# Current season results from its own final scores (the release lags).
# Neutral sites from the pipeline's schedule cache when present.
cur <- readRDS(file.path(HC_DATA_DIR, sprintf("states_%d.rds", current_season)))
neutral_ids <- character(0)
sched_f <- if (!is.null(primary_cache)) file.path(primary_cache, sprintf("matchups_schedule_%d.rds", current_season)) else ""
if (file.exists(sched_f)) {
  sc <- readRDS(sched_f)
  neutral_ids <- as.character(sc$id[sc$neutral_site %in% TRUE])
}
saveRDS(data.frame(season = current_season, game_id = cur$game_id, game_date = cur$game_date,
                   home = cur$home, away = cur$away, home_pts = cur$final_home, away_pts = cur$final_away,
                   neutral = cur$game_id %in% neutral_ids, stringsAsFactors = FALSE),
        file.path(HC_DATA_DIR, sprintf("results_%d.rds", current_season)))
message("done")
