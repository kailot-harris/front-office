# ==============================================================================
# tools/injury_forecast_signal_phase0.R
# Phase 0 data & alignment audit for NBA_analytics#547
# Skill: stat-study v1.2
#
# Research only: reads primary caches and _sandbox/injury-study/data read-only.
# NEVER fits or scores any model on the held-out 2026-27 season.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})

set.seed(547)

PRIMARY_DIR <- Sys.getenv("NBA_PRIMARY_DIR", getwd())  # run from the primary checkout root, or set NBA_PRIMARY_DIR
PRIMARY_CACHE <- Sys.getenv("NBA_PRIMARY_CACHE", file.path(PRIMARY_DIR, "cache"))
INJURY_DIR <- Sys.getenv("INJURY_STUDY_DIR", "")
if (!nzchar(INJURY_DIR) || !dir.exists(INJURY_DIR)) {
  stop("Set the INJURY_STUDY_DIR environment variable to an existing folder (currently: '", INJURY_DIR, "')", call. = FALSE)
}
BT515_DIR <- Sys.getenv("BT515_DIR", "")
if (!nzchar(BT515_DIR) || !dir.exists(BT515_DIR)) {
  stop("Set the BT515_DIR environment variable to an existing folder (currently: '", BT515_DIR, "')", call. = FALSE)
}

req_files <- c(
  box_scores   = file.path(PRIMARY_DIR, "box_scores_cache.rds"),
  pred_log     = file.path(PRIMARY_CACHE, "prediction_accuracy_log.csv"),
  pbox_hist    = file.path(PRIMARY_CACHE, "player_box_scores_cache.rds"),
  pbox_2026    = file.path(PRIMARY_CACHE, "nba_player_box_2026.rds"),
  pbox_2027    = file.path(PRIMARY_CACHE, "nba_player_box_2027.rds"),
  run3_2025    = file.path(INJURY_DIR, "data", "phase4d_run3_narrow_players.csv"),
  run3_2026    = file.path(INJURY_DIR, "data", "final_run3_narrow_players.csv"),
  run1_2026    = file.path(INJURY_DIR, "data", "final_run1_narrow_players.csv"),
  abs_table    = file.path(INJURY_DIR, "data", "absence_table_players.csv"),
  rep_2025     = file.path(INJURY_DIR, "data", "phase3b_forecast_reports_players.csv"),
  rep_2026     = file.path(INJURY_DIR, "data", "final_forecast_reports_2026_players.csv")
)
missing_req <- req_files[!file.exists(req_files)]
if (length(missing_req) > 0) {
  stop("Missing required input files: ", paste(names(missing_req), missing_req, sep = "=", collapse = "; "))
}

# 1. Team game spine (regular season only, season_type == 2)
bs <- as.data.frame(readRDS(req_files[["box_scores"]]))
bs_cols <- names(bs)
bs_home <- bs %>%
  filter(season %in% 2024:2027, team_home_away == "home") %>%
  mutate(game_date = as.Date(game_date), game_id = as.character(game_id))

# Identify exhibition/All-Star games by team game count < 20 within a season
tcounts <- bs_home %>%
  count(season, team_id, team_short_display_name, name = "home_games")
exh_teams <- tcounts %>% filter(home_games < 10)

bs_reg <- bs_home %>%
  filter(!(paste(season, team_id) %in% paste(exh_teams$season, exh_teams$team_id))) %>%
  filter(!is.na(team_score), !is.na(opponent_team_score)) %>%
  distinct(game_id, .keep_all = TRUE)

# Check duplicate game_ids in raw bs_home
dup_games <- bs_home %>% count(game_id) %>% filter(n > 1)

# 2. Run 3 out-of-fold predictions (2024-25 and 2025-26)
r3_25 <- read.csv(req_files[["run3_2025"]], stringsAsFactors = FALSE) %>%
  mutate(season = 2025L, game_id = as.character(game_id))
r3_26 <- read.csv(req_files[["run3_2026"]], stringsAsFactors = FALSE) %>%
  mutate(season = 2026L, game_id = as.character(game_id))
r1_26_cols <- names(read.csv(req_files[["run1_2026"]], nrows = 2, stringsAsFactors = FALSE))

r3_all <- bind_rows(
  r3_25 %>% select(season, fold, athlete_id, game_id, y, base_rate, p),
  r3_26 %>% select(season, fold, athlete_id, game_id, y, base_rate, p)
)

# Join Run 3 player-games to absence_table_players for team_id and game_date
abs_tab <- read.csv(req_files[["abs_table"]], stringsAsFactors = FALSE) %>%
  mutate(game_id = as.character(game_id), game_date = as.Date(game_date)) %>%
  select(athlete_id, season, team_id, game_id, game_date) %>%
  distinct()

r3_joined <- r3_all %>%
  left_join(abs_tab, by = c("athlete_id", "season", "game_id"))

r3_game_cov <- r3_joined %>%
  group_by(season, game_id) %>%
  summarise(
    n_players = n(),
    n_teams = n_distinct(team_id[!is.na(team_id)]),
    mean_p = mean(p, na.rm = TRUE),
    na_p = sum(is.na(p)),
    .groups = "drop"
  )

# Compare against regular-season games in 2025 & 2026
bs_2526 <- bs_reg %>% filter(season %in% 2025:2026)
cov_by_season <- bs_2526 %>%
  left_join(r3_game_cov, by = c("season", "game_id")) %>%
  group_by(season) %>%
  summarise(
    reg_games = n(),
    games_with_r3 = sum(!is.na(n_players)),
    games_both_teams = sum(n_teams == 2, na.rm = TRUE),
    games_missing_r3 = sum(is.na(n_players)),
    median_players_per_game = median(n_players, na.rm = TRUE),
    min_players_per_game = min(n_players, na.rm = TRUE),
    na_p_rows = sum(na_p, na.rm = TRUE),
    .groups = "drop"
  )

# Note: Run 3 only models the "risk set" (players active/played/coach in their last game before D).
# Players already Out in the prior game are NOT in r3_all — check how many known-Out players exist!
abs_full <- read.csv(req_files[["abs_table"]], stringsAsFactors = FALSE) %>%
  mutate(game_id = as.character(game_id), game_date = as.Date(game_date)) %>%
  filter(season %in% 2025:2026)
risk_vs_all <- abs_full %>%
  group_by(season) %>%
  summarise(
    abs_table_rows = n(),
    abs_table_games = n_distinct(game_id),
    .groups = "drop"
  ) %>%
  left_join(
    r3_all %>% group_by(season) %>% summarise(r3_rows = n(), r3_games = n_distinct(game_id), .groups = "drop"),
    by = "season"
  ) %>%
  mutate(r3_share_of_rows = round(r3_rows / abs_table_rows, 4))

# 3. Check 2026-27 holdout inventory (COUNTS ONLY — no scoring!)
plog <- read.csv(req_files[["pred_log"]], stringsAsFactors = FALSE)
plog_27 <- plog %>%
  filter(season == 2027) %>%
  mutate(game_date = as.Date(game_date))
holdout_27 <- list(
  total_rows = nrow(plog_27),
  resolved_logged_pregame = sum(plog_27$status == "RESOLVED" & plog_27$log_source == "LOGGED_PREGAME", na.rm = TRUE),
  resolved_preweek = sum(plog_27$status == "RESOLVED" & plog_27$log_source == "BACKTEST_PREWEEK", na.rm = TRUE),
  pending_rows = sum(plog_27$status == "PENDING", na.rm = TRUE),
  date_min = as.character(min(plog_27$game_date, na.rm = TRUE)),
  date_max_resolved = as.character(max(plog_27$game_date[plog_27$status == "RESOLVED"], na.rm = TRUE)),
  has_component_snapshots = sum(!is.na(plog_27$comp_bottom_up)),
  bt515_exists = file.exists(file.path(BT515_DIR, "bt", "scored_games.csv")),
  bt515_rows = if (file.exists(file.path(BT515_DIR, "bt", "scored_games.csv"))) {
    nrow(read.csv(file.path(BT515_DIR, "bt", "scored_games.csv"), stringsAsFactors = FALSE))
  } else 0L
)

# 4. Check prediction_accuracy_log provenance for 2025 & 2026
plog_hist <- plog %>%
  filter(season %in% 2025:2026) %>%
  count(season, log_source, status)

# 5. Check forecast report coverage for 2025 & 2026
rep25 <- read.csv(req_files[["rep_2025"]], stringsAsFactors = FALSE)
rep26 <- read.csv(req_files[["rep_2026"]], stringsAsFactors = FALSE)
report_cov <- list(
  rep_2025_rows = nrow(rep25),
  rep_2025_dates = n_distinct(rep25$forecast_date),
  rep_2026_rows = nrow(rep26),
  rep_2026_dates = n_distinct(rep26$forecast_date),
  run1_2026_cols = r1_26_cols
)

audit <- list(
  skill = "stat-study v1.2",
  issue = 547L,
  seed = 547L,
  run_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
  exhibition_teams_dropped = exh_teams,
  duplicate_game_ids_in_box_scores = nrow(dup_games),
  r3_coverage_by_season = cov_by_season,
  risk_set_vs_absence_table = risk_vs_all,
  plog_hist_provenance = plog_hist,
  report_coverage = report_cov,
  holdout_2026_27_counts_only = holdout_27
)

dir.create("docs/research", recursive = TRUE, showWarnings = FALSE)
writeLines(
  toJSON(audit, auto_unbox = TRUE, pretty = TRUE, digits = 4, na = "null"),
  "docs/research/injury_forecast_signal_phase0.json"
)

cat("=== PHASE 0 AUDIT COMPLETE (NBA_analytics#547) ===\n")
cat("Exhibition team-seasons dropped:", nrow(exh_teams), "\n")
if (nrow(exh_teams) > 0) print(exh_teams)
cat("\nRun 3 coverage against regular-season box scores:\n")
print(cov_by_season)
cat("\nRisk set vs full absence table (important: already-Out players are outside Run 3 risk set!):\n")
print(risk_vs_all)
cat("\nprediction_accuracy_log historical provenance:\n")
print(plog_hist)
cat("\nrun1_2026 columns:", paste(r1_26_cols, collapse = ", "), "\n")
cat("\n2026-27 holdout inventory (counts only, unscored):\n")
str(holdout_27)
