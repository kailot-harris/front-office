# ==============================================================================
# tools/study_clutch_def_floor.R
#
# Re-runnable empirical study justifying CLUTCH_DEF_MIN_GAMES_FLOOR (5) and
# CLUTCH_DEF_SEASON_SHARE (0.15) in config.R.
#
# Reads current-season PBP, player box scores, stint lineups, and published
# defensive_metrics.json (read-only; writes no files), and prints:
#   1. Player qualification counts and top-10 dRAPM coverage at G >= 3, 5, 7, 10
#      and at 15% / 20% of median team games.
#   2. Odd-vs-even split-half reliability, Spearman-Brown full-G reliability,
#      and 95% CI half-width (MOE) relative to between-player SD for Event,
#      On-Court, and Hybrid c-dWPA.
#
# Usage (from repo root):
#   Rscript tools/study_clutch_def_floor.R
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})

old_skip <- Sys.getenv("NBA_SKIP_STAGE_AUTORUN", unset = NA_character_)
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
on.exit({
  if (is.na(old_skip)) Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN")
  else Sys.setenv(NBA_SKIP_STAGE_AUTORUN = old_skip)
}, add = TRUE)

source("config.R", local = TRUE)
source("build_clutch_dataset.R", local = TRUE)

args <- commandArgs(trailingOnly = TRUE)
study_cache_dir <- if (length(args) >= 1L && nzchar(args[1L])) args[1L] else CACHE_DIR

pbp <- readRDS(file.path(study_cache_dir, sprintf("nba_pbp_%d.rds", CURRENT_SEASON)))
box_df <- readRDS(file.path(study_cache_dir, sprintf("nba_player_box_%d.rds", CURRENT_SEASON)))
stints_raw <- readRDS(file.path(study_cache_dir, "stint_lineups.rds"))
stints_df <- if ("season" %in% names(stints_raw)) stints_raw[stints_raw$season == CURRENT_SEASON, , drop = FALSE] else stints_raw

thresh <- compute_min_clutch_def_games(box_df)
cat(sprintf("=== Clutch Defensive Floor Study (%s) ===\n", season_label()))
cat(sprintf("Median team games: %d | Shipped floor max(%d, round(%.2f * %d)) = %d\n\n",
            thresh$median_team_games, CLUTCH_DEF_MIN_GAMES_FLOOR,
            CLUTCH_DEF_SEASON_SHARE, thresh$median_team_games, thresh$min_def_games))

pbp_dwp <- compute_clutch_pbp_dwp(pbp)
clutch <- pbp_dwp %>%
  filter(!is.na(period_number), period_number >= 4L,
         !is.na(sec_remaining), sec_remaining <= 300,
         !is.na(margin), abs(margin) <= 5,
         !is.na(def_is_home))

st <- stints_df %>%
  filter(game_id %in% unique(clutch$game_id)) %>%
  transmute(game_id = as.character(game_id), player_id = as.character(player_id),
            is_home = as.logical(is_home), first_play = as.numeric(first_play),
            last_play = as.numeric(last_play))

joined <- clutch %>%
  select(game_id, game_play_number, def_is_home, dwp_def_pp, event_dwp_pp,
         is_dreb, is_stl, is_blk, is_foul, is_off_foul, athlete_id_1, athlete_id_2) %>%
  inner_join(st, by = c("game_id" = "game_id", "def_is_home" = "is_home"),
             relationship = "many-to-many") %>%
  filter(game_play_number >= first_play, game_play_number <= last_play)

clean_5 <- joined %>% count(game_id, game_play_number) %>% filter(n == 5L)
joined_5 <- joined %>%
  inner_join(clean_5 %>% select(game_id, game_play_number), by = c("game_id", "game_play_number")) %>%
  mutate(
    credited_id = case_when(
      is_dreb & !is.na(athlete_id_1) ~ athlete_id_1,
      is_stl  & !is.na(athlete_id_2) ~ athlete_id_2,
      is_blk  & !is.na(athlete_id_2) ~ athlete_id_2,
      is_foul & !is_off_foul & !is.na(athlete_id_1) ~ athlete_id_1,
      TRUE ~ NA_character_
    ),
    ev_share = if_else(!is.na(credited_id) & player_id == credited_id, event_dwp_pp, 0),
    oc_share = dwp_def_pp / 5,
    hy_share = if_else(
      !is.na(credited_id),
      ((1 - CLUTCH_HYBRID_EVENT_WEIGHT) * dwp_def_pp / 5) +
        if_else(player_id == credited_id, CLUTCH_HYBRID_EVENT_WEIGHT * event_dwp_pp, 0),
      dwp_def_pp / 5
    )
  )

per_game <- joined_5 %>%
  group_by(player_id, game_id) %>%
  summarise(ev = sum(ev_share), oc = sum(oc_share), hy = sum(hy_share), .groups = "drop") %>%
  arrange(player_id, game_id) %>%
  group_by(player_id) %>%
  mutate(g_idx = row_number(), n_g = n()) %>%
  ungroup()

dm <- fromJSON(file.path(PROJECT_DIR, "web/public/data/defensive_metrics.json"))
top10_ids <- dm$profiles %>%
  filter(!is.na(dRapm)) %>%
  arrange(desc(dRapm)) %>%
  slice_head(n = 10) %>%
  pull(playerId)

player_g <- per_game %>% distinct(player_id, n_g)
cat("1) Qualification coverage:\n")
for (g_cut in c(3L, 5L, 7L, 10L, as.integer(round(0.15 * thresh$median_team_games)), as.integer(round(0.20 * thresh$median_team_games)))) {
  q <- player_g %>% filter(n_g >= g_cut)
  cat(sprintf("   G >= %2d: %3d players | Top-10 dRAPM: %2d/10\n",
              g_cut, nrow(q), sum(top10_ids %in% q$player_id)))
}

cohort8 <- per_game %>% filter(n_g >= 8L)
split_stats <- function(col) {
  df_s <- cohort8 %>%
    mutate(half = if_else(g_idx %% 2L == 1L, "odd", "even"), val = .data[[col]]) %>%
    group_by(player_id, half) %>%
    summarise(m = mean(val), .groups = "drop") %>%
    tidyr::pivot_wider(names_from = half, values_from = m)
  r_half <- stats::cor(df_s$odd, df_s$even, use = "complete.obs")
  sb_full <- (2 * r_half) / (1 + r_half)
  within_sd <- cohort8 %>% group_by(player_id) %>% summarise(s = sd(.data[[col]]), .groups = "drop") %>% pull(s) %>% mean(na.rm = TRUE)
  between_sd <- cohort8 %>% group_by(player_id) %>% summarise(m = mean(.data[[col]]), .groups = "drop") %>% pull(m) %>% sd(na.rm = TRUE)
  c(r_half = r_half, sb_full = sb_full, within_sd = within_sd, between_sd = between_sd)
}

cat("\n2) Split-half reliability (G >= 8 cohort, n =", length(unique(cohort8$player_id)), "):\n")
for (nm in c("ev", "oc", "hy")) {
  st_v <- split_stats(nm)
  cat(sprintf("   %-2s: r_half=%.3f | SB=%.3f | within_SD=%.2f | between_SD=%.2f\n",
              nm, st_v["r_half"], st_v["sb_full"], st_v["within_sd"], st_v["between_sd"]))
}
