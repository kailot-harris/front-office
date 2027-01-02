# ==============================================================================
# build_defense_dataset.R
# Feature 5: Defensive Versatility & Coverage Matrix
# Quantifies:
# 1. Positional Versatility (Shannon Entropy across 5 positions: PG, SG, SF, PF, C)
# 2. Rim deterrence: the measured rim-share shift (front-office#336): the
#    player's on-floor share of opponent shots at the rim minus his off-floor
#    share, in the same games (the DS-1 shot chart's measure)
# 3. Defensive Role Archetype (Anchor, POA Stopper, Roaming Disrupter, Switch Wing, Chaser)
# 4. Point-of-Attack Screen Navigation and Blow-By Prevention Score
#
# All affine clamp heuristics, synthetic matchup formulas, and hardcoded player
# overrides have been eliminated (Issue #82, following WNBA Issue #144 precedent).
# All metrics are derived from empirical PBP events (cache/nba_pbp_<CURRENT_SEASON>.rds),
# regular-season box scores (cache/nba_player_box_<CURRENT_SEASON>.rds), the
# current-season stints (cache/stint_lineups.rds) and ridge RAPM.
#
# Exports defensive_metrics.json for Next.js web application.
#
# Data window (front-office#109):
#   Seasons: the current season (CURRENT_SEASON in config.R, labelled via
#     season_label(); 2027 = 2026-27): cache/nba_pbp_<CURRENT_SEASON>.rds and
#     cache/nba_player_box_<CURRENT_SEASON>.rds (the script stops if either is
#     missing; no fallback to another season, front-office#191). The JSON exports
#     season, throughDate (latest game_date in the play-by-play input), generatedAt
#     and rapmSeason.
#     dRapm (front-office#336, owner decision 2026-12-10) is the Leaders page's
#     current-season fit, cache/rapm_ratings_leaders.rds (LEADERS_RAPM_CACHE_FILE,
#     fit by build_player_leaders.R on CURRENT_SEASON possessions); no third fit
#     is made. Its season_label is exported as rapmSeason; a file for another
#     season is not used (dRapm null for every player, no fallback).
#     cache/rapm_ratings.rds (the ensemble's last-completed-season fit) is still
#     read, unpublished, only as the dRAPM input of poaNavigation and so of the
#     role, which stay exactly as before #336 (owner question in #336).
#     Measured rim-share shift (rimDeterrenceIndex): opponent field-goal attempts
#     from the same play-by-play, zoned as the team shot chart does
#     (R/team_shot_defence.R, R/defensive_onoff.R classify_shot_zone; rim = a
#     2-point shot within 4 ft), each joined to the defending five through the
#     stint whose play span holds it (cache/stint_lineups.rds, the stints behind
#     web/public/data/rotations/). On/off counts: R/defensive_onoff.R
#     player_game_onoff(), off-floor counted only in games the player played.
#     The player list comes from the 2026-27 season projections. No
#     season-type filter is applied to the play-by-play or box scores.
#   Filters: box-score rows with more than 0 minutes. Matchup events are plays whose
#     text contains "block" or "steal", and "Shooting Foul" plays paired with the
#     next play's player as the shooter; an event counts only when the opponent's
#     position is known. The point-of-attack score is a weighted formula over
#     those rates, not measured opponent shooting. The rim number is measured
#     opponent shot locations (above), not a formula.
#   Reliability (owner rule, 2026-12-09; unchanged thresholds): rimDeterrenceIndex
#     and dRapm carry a per-player status from the existing study curves:
#     rimDeterrenceIndex from det_player_rim in
#     docs/research/defensive_reliability_study_results.json (sample: opponent
#     shots faced on the floor), dRapm from leader_methodology.json rapm drapm
#     (sample: defensive possessions). ranked at split-half 0.7 or more,
#     early_read from 0.5, hidden below: a hidden value is published as null with
#     its status and sample, never replaced by another number.
#   Minimum sample: none. Every projected player is listed. Per-36 rates use at least
#     40 minutes (eff_min). No imputation (front-office#191): a player with no
#     current-season box row has every box-derived metric (rim, POA, role) published
#     as null, a player with no observed matchup events (or no box row) has null
#     matchupDist/versatilityScore, and a player absent from the RAPM fit has null
#     dRapm (no position constants, no projection stand-ins). Role and POA also
#     require dRapm / their inputs, so they are null when any input is null. Where
#     matchup events exist, shares add 15 position-based prior events (smoothing).
#     Player DNA reads this file, so both boards null the same players.
#   Known issues: #82 (formula proxies, role thresholds); #336 (the Primary Rim
#     Anchor role still keys on an internal, unpublished copy of the old
#     box-score rim formula until the owner picks its replacement).
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
  library(tibble)
})

# Source global config
config_path <- if (file.exists("config.R")) "config.R" else "../config.R"
source(config_path)
# Percentile and z-score convention ZS-1 (front-office#383): adds
# <stat>PercentileLeague / ZLeague / PercentilePosition / ZPosition to each
# profile and a top-level standard_scores block. No existing value changes.
source(file.path(dirname(config_path), "R", "standard_scores.R"))
source(file.path(dirname(config_path), "R", "clutch_defense_standard_scores.R"))
source(file.path(dirname(config_path), "R", "defensive_onoff.R"))
source(file.path(dirname(config_path), "R", "team_shot_defence.R"))

cat(">>> [DEFENSIVE METRICS] Initializing Defensive Versatility & Coverage Engine...\n")

# Load existing player projections
proj_players_file <- WEB_JSON_PROJECTIONS_SEASON_PLAYERS  # config.R
if (!file.exists(proj_players_file)) {
  stop("Missing projections_season_players.json")
}

players_df <- jsonlite::fromJSON(proj_players_file)
cat(sprintf(">>> Loaded %d player projections for %s season.\n", nrow(players_df), season_label()))

# Load empirical data caches
box_file <- current_season_cache("player_box")  # stop()s if missing
pbp_file <- current_season_cache("pbp")          # stop()s if missing
# Internal only: the ensemble's last-completed-season fit, the dRAPM input of
# poaNavigation (and so of the role), unchanged by #336. Never published as dRapm.
rapm_file <- file.path(CACHE_DIR, "rapm_ratings.rds")
# Published dRapm: the Leaders page's current-season fit (#336).
rapm_cur_file <- file.path(CACHE_DIR, LEADERS_RAPM_CACHE_FILE)  # config.R
stint_file <- file.path(CACHE_DIR, "stint_lineups.rds")
if (!file.exists(stint_file)) stop("Missing ", stint_file, " (build_stint_dataset.R): the measured rim shift needs it")

has_rapm <- file.exists(rapm_file)

box_df <- readRDS(box_file)
pbp <- readRDS(pbp_file)
rapm_df <- if (has_rapm) readRDS(rapm_file) else NULL
through_date <- data_through_date(pbp, box_df)
cat(sprintf(">>> Season %s, data through %s (earlier of play-by-play and player box).\n", season_label(), through_date))
one_label <- function(df) {
  if (is.null(df) || !("season_label" %in% names(df))) return(NA_character_)
  u <- unique(as.character(df$season_label)); if (length(u) == 1L) u else NA_character_
}
rapm_cur_df <- if (file.exists(rapm_cur_file)) readRDS(rapm_cur_file) else NULL
rapm_season <- one_label(rapm_cur_df)
if (!identical(rapm_season, season_label())) {
  # No fallback to another season's fit: dRapm is null for every player.
  cat(sprintf(">>> [NOTE] %s covers %s, not %s; dRapm is published as null.\n", LEADERS_RAPM_CACHE_FILE,
              ifelse(is.na(rapm_season), "no season", rapm_season), season_label()))
  rapm_cur_df <- NULL
  rapm_season <- NA_character_
}

# Clean name helper for RAPM alignment
clean_name <- function(x) {
  x <- gsub("[éèêë]", "e", x, ignore.case = TRUE)
  x <- gsub("[áàâä]", "a", x, ignore.case = TRUE)
  x <- gsub("[íìîï]", "i", x, ignore.case = TRUE)
  x <- gsub("[óòôö]", "o", x, ignore.case = TRUE)
  x <- gsub("[úùûü]", "u", x, ignore.case = TRUE)
  x <- gsub("[ćč]", "c", x, ignore.case = TRUE)
  x <- gsub("[ñ]", "n", x, ignore.case = TRUE)
  x <- gsub("[š]", "s", x, ignore.case = TRUE)
  x <- gsub("[ž]", "z", x, ignore.case = TRUE)
  x <- gsub("\\s+(jr\\.?|sr\\.?|ii|iii|iv)$", "", x, ignore.case = TRUE)
  tolower(gsub("[^a-z]", "", x))
}

# Internal (poaNavigation and role only): last-completed-season dRAPM by name.
rapm_lookup <- if (!is.null(rapm_df)) {
  rapm_clean <- rapm_df %>%
    mutate(c_name = clean_name(player_name)) %>%
    distinct(c_name, .keep_all = TRUE)
  setNames(rapm_clean$drapm, rapm_clean$c_name)
} else {
  numeric(0)
}
# Published dRapm: the current-season fit, by name (its ids are NBA Stats ids),
# with each player's defensive possessions as the reliability sample.
rapm_cur <- if (!is.null(rapm_cur_df)) {
  rapm_cur_df %>%
    mutate(c_name = clean_name(player_name)) %>%
    distinct(c_name, .keep_all = TRUE)
} else NULL
rapm_cur_drapm <- if (!is.null(rapm_cur)) setNames(rapm_cur$drapm, rapm_cur$c_name) else numeric(0)
rapm_cur_poss <- if (!is.null(rapm_cur)) setNames(as.numeric(rapm_cur$def_possessions), rapm_cur$c_name) else numeric(0)

# ------------------------------------------------------------------------------
# 0. Reliability minimums (owner rule; existing study figures only)
# ------------------------------------------------------------------------------
# The ZS-1 reliability rows (R/clutch_defense_standard_scores.R
# cd_ss_reliability -> derive_reliability_minimums). Missing study files stop
# the stage: without them no status can be given, and nothing is shown instead.
study_json <- file.path(dirname(config_path), "docs", "research", "defensive_reliability_study_results.json")
clutch_study_json <- file.path(dirname(config_path), "docs", "research", "clutch_reliability_study_results.json")
clutch_decisions_json <- file.path(dirname(clutch_study_json), CD_SS_CLUTCH_DECISIONS_FILE)
for (f in c(WEB_JSON_LEADER_METHODOLOGY, study_json, clutch_study_json, clutch_decisions_json)) if (!file.exists(f)) stop("Missing reliability study file ", f)
reliability <- cd_ss_reliability(jsonlite::fromJSON(WEB_JSON_LEADER_METHODOLOGY, simplifyVector = FALSE),
                                 jsonlite::fromJSON(study_json, simplifyVector = FALSE),
                                 jsonlite::fromJSON(clutch_study_json, simplifyVector = FALSE),
                                 jsonlite::fromJSON(clutch_decisions_json, simplifyVector = FALSE))
min_row <- function(source, key) {
  m <- reliability$minimums
  r <- m[m$source == source & m$key == key, , drop = FALSE]
  if (nrow(r) != 1L) stop(sprintf("No study curve %s %s for the reliability rule", source, key))
  r
}
RIM_CURVE <- list(source = "defensive_study", key = "det_player_rim")
DRAPM_CURVE <- list(source = "rapm", key = "drapm")
rim_min <- min_row(RIM_CURVE$source, RIM_CURVE$key)
drapm_min <- min_row(DRAPM_CURVE$source, DRAPM_CURVE$key)
cat(sprintf(">>> Reliability: rim shift max split-half %.4f (ranked from %s, early read from %s shots); dRAPM max %.4f (ranked from %s, early read from %s possessions).\n",
            rim_min$max_split_half_r, rim_min$ranked_minimum, rim_min$early_read_minimum,
            drapm_min$max_split_half_r, drapm_min$ranked_minimum, drapm_min$early_read_minimum))

# ------------------------------------------------------------------------------
# 0b. Measured rim-share shift per player (front-office#336)
# ------------------------------------------------------------------------------
stints_cur <- readRDS(stint_file)
stints_cur <- stints_cur[as.integer(stints_cur$season) == CURRENT_SEASON, , drop = FALSE]
rim_shots <- rim_shift_opponent_shots(as.data.frame(pbp))
rim_js <- join_shots_to_stints(rim_shots, stints_cur)
rim_shift <- player_rim_shift(rim_js)
cat(sprintf(">>> Rim shift: %d opponent shots, %d (%.1f%%) joined to a stint; %d players.\n",
            nrow(rim_shots), nrow(rim_js), 100 * nrow(rim_js) / max(1, nrow(rim_shots)), nrow(rim_shift)))
rim_shift_map <- setNames(split(rim_shift, rim_shift$player_id), rim_shift$player_id)

# ------------------------------------------------------------------------------
# 1. Shooter Detailed Position Mapping (PG, SG, SF, PF, C) from Box Scores
# ------------------------------------------------------------------------------
# ESPN lists most players as G, F or C but can send a finer listing ("PF"), so
# each game's listing is grouped first (NBA_analytics#674). A player with no
# grouped listing gets no position, with a [WARN] line: events against him are
# left out of the matchup counts below, never counted as against a center.
p_stats <- box_df %>%
  filter(!is.na(minutes), as.numeric(minutes) > 0) %>%
  mutate(pos_group = cd_ss_position_group(athlete_position_abbreviation)) %>%
  group_by(athlete_id = as.character(athlete_id)) %>%
  summarise(
    pos = if (all(is.na(pos_group))) NA_character_ else names(which.max(table(pos_group))),
    listings = paste(unique(athlete_position_abbreviation), collapse = ", "),
    games = n(),
    ast_pg = sum(as.numeric(assists), na.rm = TRUE) / games,
    reb_pg = sum(as.numeric(rebounds), na.rm = TRUE) / games,
    .groups = "drop"
  ) %>%
  mutate(
    detailed_pos = case_when(
      pos == "G" & ast_pg >= 3.8 ~ "PG",
      pos == "G" ~ "SG",
      pos == "F" & reb_pg >= 5.8 ~ "PF",
      pos == "F" ~ "SF",
      pos == "C" ~ "C"
    )
  )
for (i in which(is.na(p_stats$detailed_pos))) {
  cat(sprintf(">>> [WARN] build_defense_dataset.R: player id %s has box-score position '%s', which is not a guard, forward or center listing; events against this player are left out of the matchup shares.\n",
              p_stats$athlete_id[i], p_stats$listings[i]))
}

pos_map <- setNames(p_stats$detailed_pos, p_stats$athlete_id)

# ------------------------------------------------------------------------------
# 2. Extract Empirical Defensive Events from PBP
# ------------------------------------------------------------------------------
# Blocks: athlete_id_2 (defender) vs athlete_id_1 (shooter)
blk_events <- pbp %>%
  filter(grepl("block", text, ignore.case = TRUE), !is.na(athlete_id_2), !is.na(athlete_id_1)) %>%
  transmute(
    def_id = as.character(athlete_id_2),
    opp_id = as.character(athlete_id_1)
  )

# Steals: athlete_id_2 (defender) vs athlete_id_1 (ballhandler)
stl_events <- pbp %>%
  filter(grepl("steal", text, ignore.case = TRUE), !is.na(athlete_id_2), !is.na(athlete_id_1)) %>%
  transmute(
    def_id = as.character(athlete_id_2),
    opp_id = as.character(athlete_id_1)
  )

# Shooting fouls: athlete_id_1 is defender committing foul, lead athlete_id_1 is shooter
pbp_lead <- lead(pbp$athlete_id_1)
foul_events <- pbp %>%
  mutate(next_athlete = pbp_lead) %>%
  filter(grepl("Shooting Foul", type_text), !is.na(athlete_id_1), !is.na(next_athlete)) %>%
  transmute(
    def_id = as.character(athlete_id_1),
    opp_id = as.character(next_athlete)
  )

all_def_events <- bind_rows(blk_events, stl_events, foul_events) %>%
  mutate(opp_pos = pos_map[opp_id]) %>%
  filter(!is.na(opp_pos))

cat(sprintf(">>> Processed %d empirical defensive interactions across PBP.\n", nrow(all_def_events)))

def_matchups <- all_def_events %>%
  group_by(def_id) %>%
  summarise(
    n_events = n(),
    n_pg = sum(opp_pos == "PG"),
    n_sg = sum(opp_pos == "SG"),
    n_sf = sum(opp_pos == "SF"),
    n_pf = sum(opp_pos == "PF"),
    n_c  = sum(opp_pos == "C"),
    .groups = "drop"
  )

# ------------------------------------------------------------------------------
# 3. Defensive Box Score Rates
# ------------------------------------------------------------------------------
box_def <- box_df %>%
  filter(!is.na(minutes), as.numeric(minutes) > 0) %>%
  group_by(athlete_id = as.character(athlete_id)) %>%
  summarise(
    min_tot = sum(as.numeric(minutes), na.rm = TRUE),
    blk_tot = sum(as.numeric(blocks), na.rm = TRUE),
    stl_tot = sum(as.numeric(steals), na.rm = TRUE),
    dreb_tot = sum(as.numeric(defensive_rebounds), na.rm = TRUE),
    .groups = "drop"
  ) %>%
  mutate(
    eff_min = pmax(min_tot, 40.0),
    blk_per36 = (blk_tot / eff_min) * 36,
    stl_per36 = (stl_tot / eff_min) * 36,
    dreb_per36 = (dreb_tot / eff_min) * 36
  )

box_def_map <- setNames(split(box_def, box_def$athlete_id), box_def$athlete_id)
matchup_map <- setNames(split(def_matchups, def_matchups$def_id), def_matchups$def_id)

max_blk <- max(box_def$blk_per36, na.rm = TRUE)
if (is.na(max_blk) || max_blk == 0) max_blk <- 4.5
max_stl <- max(box_def$stl_per36, na.rm = TRUE)
if (is.na(max_stl) || max_stl == 0) max_stl <- 3.5

# Shannon entropy function across positional match-up fractions
calc_shannon_entropy <- function(p_dist) {
  p_dist <- p_dist[p_dist > 0]
  if (length(p_dist) <= 1) return(0)
  H <- -sum(p_dist * log(p_dist))
  H_max <- log(5) # 5 positions
  score <- (H / H_max) * 100
  return(round(score, 1))
}

# Empirical positional priors for matchup smoothing (15 pseudo-counts)
prior_guard   <- c(pg = 6.0, sg = 6.0, sf = 2.0, pf = 0.8, c = 0.2)
prior_forward <- c(pg = 2.5, sg = 3.5, sf = 5.0, pf = 3.0, c = 1.0)
prior_center  <- c(pg = 0.8, sg = 1.2, sf = 3.0, pf = 4.0, c = 6.0)

defensive_profiles <- list()

for (i in seq_len(nrow(players_df))) {
  p <- players_df[i, ]
  name <- p$player_name
  pos <- p$position
  team <- p$team
  pid <- as.character(p$player_id)
  c_name <- clean_name(name)

  is_guard <- pos == "G"
  is_center <- pos == "C"
  is_forward <- pos == "F"

  # Internal dRAPM (last completed season): input of poaNavigation and the role
  # only, as before #336. Not published.
  # Not in the RAPM fit -> NA; never a position constant.
  d_rapm <- if (c_name %in% names(rapm_lookup)) round(unname(rapm_lookup[c_name]), 2) else NA_real_

  # Published dRapm: current-season fit, through the reliability rule. Not in
  # the fit -> sample 0 (hidden, null); never a position constant.
  d_rapm_cur <- if (c_name %in% names(rapm_cur_drapm)) round(unname(rapm_cur_drapm[c_name]), 2) else NA_real_
  d_rapm_sample <- if (c_name %in% names(rapm_cur_poss)) unname(rapm_cur_poss[c_name]) else 0
  d_rapm_gate <- gate_by_reliability(d_rapm_cur, d_rapm_sample, drapm_min$ranked_minimum, drapm_min$early_read_minimum)

  # Measured rim-share shift, through the reliability rule. No on-floor
  # opponent shot -> sample 0 (hidden, null).
  rs <- rim_shift_map[[pid]]
  rim_sample <- if (!is.null(rs)) rs$on_all else 0
  rim_value <- if (!is.null(rs) && is.finite(rs$rim_shift_pp)) round(rs$rim_shift_pp, 1) else NA_real_
  rim_gate <- gate_by_reliability(rim_value, rim_sample, rim_min$ranked_minimum, rim_min$early_read_minimum)

  # Defensive box stats
  b_stat <- box_def_map[[pid]]
  # No current-season box row -> NA (published as null); never a projection stand-in.
  has_box_row <- !is.null(b_stat)
  blk_per36 <- if (has_box_row) b_stat$blk_per36 else NA_real_
  stl_per36 <- if (has_box_row) b_stat$stl_per36 else NA_real_
  dreb_per36 <- if (has_box_row) b_stat$dreb_per36 else NA_real_

  # Matchup distribution derived from empirical PBP events with Bayes smoothing
  prior <- if (is_guard) prior_guard else if (is_forward) prior_forward else prior_center
  m_row <- matchup_map[[pid]]

  obs_pg <- if (!is.null(m_row)) m_row$n_pg else 0
  obs_sg <- if (!is.null(m_row)) m_row$n_sg else 0
  obs_sf <- if (!is.null(m_row)) m_row$n_sf else 0
  obs_pf <- if (!is.null(m_row)) m_row$n_pf else 0
  obs_c  <- if (!is.null(m_row)) m_row$n_c  else 0

  # Matchup shares need observed events AND a box row: with neither, the 15-event
  # positional prior would be the whole published value, so it is published as null.
  has_matchups <- has_box_row && !is.null(m_row)

  smooth_pg <- obs_pg + prior["pg"]
  smooth_sg <- obs_sg + prior["sg"]
  smooth_sf <- obs_sf + prior["sf"]
  smooth_pf <- obs_pf + prior["pf"]
  smooth_c  <- obs_c  + prior["c"]

  total_m <- smooth_pg + smooth_sg + smooth_sf + smooth_pf + smooth_c
  m_pg_pct <- round((smooth_pg / total_m) * 100, 1)
  m_sg_pct <- round((smooth_sg / total_m) * 100, 1)
  m_sf_pct <- round((smooth_sf / total_m) * 100, 1)
  m_pf_pct <- round((smooth_pf / total_m) * 100, 1)
  m_c_pct  <- round(100 - (m_pg_pct + m_sg_pct + m_sf_pct + m_pf_pct), 1)

  dist_vector <- c(m_pg_pct, m_sg_pct, m_sf_pct, m_pf_pct, m_c_pct) / 100
  versatility_score <- if (has_matchups) calc_shannon_entropy(dist_vector) else NA_real_
  if (!has_matchups) m_pg_pct <- m_sg_pct <- m_sf_pct <- m_pf_pct <- m_c_pct <- NA_real_

  # INTERNAL, NOT PUBLISHED (front-office#336): the old box-score rim formula
  # (blocks, defensive rebounds and frontcourt matchup share), kept only so the
  # Primary Rim Anchor role below stays exactly as before until the owner
  # decides what replaces it. Never written to the JSON or the RDS.
  rim_presence <- (m_c_pct + m_pf_pct) / 100
  rim_factor <- (blk_per36 / max_blk) * 0.65 + (pmin(dreb_per36, 12.0) / 12.0) * 0.20 + rim_presence * 0.15
  role_rim_formula <- round(2.2 - rim_factor * 16.5, 1)

  # POA Screen Navigation derived empirically from steals, perimeter matchups, and dRAPM
  perim_share <- (m_pg_pct + m_sg_pct) / 100
  poa_factor <- (stl_per36 / max_stl) * 0.45 + perim_share * 0.35 + (pmax(0, d_rapm + 1.0) / 6.0) * 0.20
  poa_navigation <- round(45.0 + poa_factor * 52.0, 1)

  # Defensive Role Archetype dynamically assigned from empirical profile
  # The rim condition uses the internal box-score copy above (#336 owner question).
  role_inputs <- c(role_rim_formula, poa_navigation, versatility_score, dreb_per36)
  defensive_role <- if (anyNA(role_inputs)) NA_character_ else
                    if (is_center && role_rim_formula <= -6.0) "Primary Rim Anchor" else
                    if (is_guard && poa_navigation >= 75.0) "Point-of-Attack Stopper" else
                    if (versatility_score >= 82.0) "1-Through-5 Switch Eraser" else
                    if (is_forward && dreb_per36 >= 5.5) "Roaming Weakside Disrupter" else
                    if (is_guard) "Perimeter Chaser & Stunter" else
                    "Positional Frontcourt Connector"

  defensive_profiles[[i]] <- list(
    playerId = pid,
    playerName = name,
    team = team,
    position = pos,
    projMpg = p$proj_mpg,
    defensiveRole = defensive_role,
    versatilityScore = versatility_score,
    # Measured rim-share shift, percentage points; negative = opponents took a
    # smaller share of their shots at the rim while he was on the floor.
    rimDeterrenceIndex = rim_gate$value,
    rimDeterrenceIndexStatus = rim_gate$status,
    rimDeterrenceIndexSample = as.integer(rim_sample),
    poaNavigation = poa_navigation,
    dRapm = d_rapm_gate$value,
    dRapmStatus = d_rapm_gate$status,
    dRapmSample = as.integer(d_rapm_sample),
    # Blocks, steals and fouls behind matchupDist, versatilityScore and
    # poaNavigation: their sample (front-office#383).
    matchupEvents = if (is.null(m_row)) 0L else as.integer(m_row$n_events),
    matchupDist = if (has_matchups) list(
      pgPct = m_pg_pct,
      sgPct = m_sg_pct,
      sfPct = m_sf_pct,
      pfPct = m_pf_pct,
      cPct = m_c_pct
    ) else NA
  )
}

# ------------------------------------------------------------------------------
# Export JSON & RDS
# ------------------------------------------------------------------------------
output_json <- WEB_JSON_DEFENSIVE_METRICS  # config.R
defense_payload <- list(
  season = season_label(),
  throughDate = through_date,
  generatedAt = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
  rapmSeason = if (is.na(rapm_season)) NULL else rapm_season,
  profiles = defensive_profiles
)
# ZS-1 standard scores (front-office#383): JSON only; the RDS cache below (read
# by build_player_dna_dataset.R) keeps the profiles as before. #336: the shared
# spec list still describes the old box-score rim keys, so this stage passes
# its own copy: rimDfgDelta is gone, rimDeterrenceIndex is the measured shift on
# the study's det_player_rim curve (opponent shots on the floor), and dRapm's
# sample is the current fit's defensive possessions. Same curves and rule as
# the per-player statuses above.
defense_specs <- CD_SS_DEFENSE_STATS
defense_specs$rimDfgDelta <- NULL
defense_specs$rimDeterrenceIndex <- cd_ss_spec(
  "rimDeterrenceIndex", "rimDeterrenceIndex", "plain", TRUE, "opp_shots_on_floor",
  curve = RIM_CURVE, sample = "rim_opp_shots_on_floor")
defense_specs$dRapm$sample <- "drapm_def_possessions"
profile_ids <- vapply(defensive_profiles, `[[`, character(1), "playerId")
defense_samples <- list(
  rim_opp_shots_on_floor = setNames(vapply(defensive_profiles, function(p) as.numeric(p$rimDeterrenceIndexSample), numeric(1)), profile_ids),
  drapm_def_possessions = setNames(vapply(defensive_profiles, function(p) as.numeric(p$dRapmSample), numeric(1)), profile_ids))
defense_payload <- attach_clutch_defense_standard_scores(defense_payload, defense_specs, reliability, defense_samples)
attr(defense_payload, "cd_sources") <- NULL
jsonlite::write_json(defense_payload, output_json, pretty = TRUE, auto_unbox = TRUE, na = "null")
cat(sprintf(">>> [SUCCESS] Wrote %d Defensive profiles to '%s'.\n", length(defensive_profiles), output_json))

if (!dir.exists("cache")) dir.create("cache", recursive = TRUE)
saveRDS(defensive_profiles, "cache/defensive_metrics.rds")
cat(">>> [SUCCESS] Cached RDS in 'cache/defensive_metrics.rds'.\n")
