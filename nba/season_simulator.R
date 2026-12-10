# ==============================================================================
# season_simulator.R
# Phase 1: 1,000-Season Monte Carlo Projections Engine & Frontend Exporter
# Multi-Model Variant Simulation (RAPM, Bottom-Up, Shot/Fatigue, Embeddings, Ensemble)
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(jsonlite)
})

# ------------------------------------------------------------------------------
# 1. Environment & Paths Configuration
# ------------------------------------------------------------------------------
if (file.exists("config.R")) {
  source("config.R")
}

# Fallbacks for running stand-alone from a checkout without config.R.
if (!exists("CACHE_DIR")) CACHE_DIR <- file.path(getwd(), "cache")
if (!exists("WEB_DATA_DIR")) WEB_DATA_DIR <- file.path(getwd(), "web", "public", "data")
if (!dir.exists(CACHE_DIR)) dir.create(CACHE_DIR, recursive = TRUE)
if (!dir.exists(WEB_DATA_DIR)) dir.create(WEB_DATA_DIR, recursive = TRUE)

# Timestamp for the publish contract at the end of this script: every cache and
# web JSON artifact must be rewritten at or after this instant.
simulator_started_at <- Sys.time()

# Ensure local cache directory exists in worktree
if (!dir.exists("cache")) {
  dir.create("cache", recursive = TRUE)
}

# Resolve input cache directories (check local worktree cache first, then CACHE_DIR)
get_cache_file <- function(filename) {
  local_path <- file.path("cache", filename)
  if (file.exists(local_path)) return(local_path)
  if (exists("CACHE_DIR") && file.exists(file.path(CACHE_DIR, filename))) {
    return(file.path(CACHE_DIR, filename))
  }
  return(local_path)
}

MARGIN_SIGMA  <- if (exists("MARGIN_SIGMA")) MARGIN_SIGMA else 11.8
HCA_PTS       <- 2.40
N_SIMS        <- 1000
# Both Monte Carlo blocks (team ensemble and per-player season) are seeded from this
# single constant so the stage is reproducible: unchanged inputs must yield identical
# published projections, otherwise every run churns the committed JSON and leaves
# downstream datasets referencing a stale draw.
SIM_SEED      <- 424242
CURR_SEASON   <- if (exists("CURRENT_SEASON")) CURRENT_SEASON else 2026

cat("\n==================================================================\n")
cat("   NBA SEASON-LONG PROJECTIONS: 1,000-SEASON MONTE CARLO ENGINE   \n")
cat(sprintf("   Simulations: %d | Margin Sigma: %.1f | Season: %d\n", N_SIMS, MARGIN_SIGMA, CURR_SEASON))
cat("==================================================================\n\n")

# ------------------------------------------------------------------------------
# 2. Canonical 30 NBA Teams Reference
# ------------------------------------------------------------------------------
NBA_TEAMS <- tibble::tribble(
  ~team_id, ~team, ~team_name,      ~conference, ~division,
  1L,       "ATL", "Hawks",         "East",      "Southeast",
  2L,       "BOS", "Celtics",       "East",      "Atlantic",
  3L,       "NOP", "Pelicans",      "West",      "Southwest",
  4L,       "CHI", "Bulls",         "East",      "Central",
  5L,       "CLE", "Cavaliers",     "East",      "Central",
  6L,       "DAL", "Mavericks",     "West",      "Southwest",
  7L,       "DEN", "Nuggets",       "West",      "Northwest",
  8L,       "DET", "Pistons",       "East",      "Central",
  9L,       "GSW", "Warriors",      "West",      "Pacific",
  10L,      "HOU", "Rockets",       "West",      "Southwest",
  11L,      "IND", "Pacers",        "East",      "Central",
  12L,      "LAC", "Clippers",      "West",      "Pacific",
  13L,      "LAL", "Lakers",        "West",      "Pacific",
  14L,      "MIA", "Heat",          "East",      "Southeast",
  15L,      "MIL", "Bucks",         "East",      "Central",
  16L,      "MIN", "Timberwolves",  "West",      "Northwest",
  17L,      "BKN", "Nets",          "East",      "Atlantic",
  18L,      "NYK", "Knicks",        "East",      "Atlantic",
  19L,      "ORL", "Magic",         "East",      "Southeast",
  20L,      "PHI", "76ers",         "East",      "Atlantic",
  21L,      "PHX", "Suns",          "West",      "Pacific",
  22L,      "POR", "Trail Blazers", "West",      "Northwest",
  23L,      "SAC", "Kings",         "West",      "Pacific",
  24L,      "SAS", "Spurs",         "West",      "Southwest",
  25L,      "OKC", "Thunder",       "West",      "Northwest",
  26L,      "UTA", "Jazz",          "West",      "Northwest",
  27L,      "WAS", "Wizards",       "East",      "Southeast",
  28L,      "TOR", "Raptors",       "East",      "Atlantic",
  29L,      "MEM", "Grizzlies",     "West",      "Southwest",
  30L,      "CHA", "Hornets",       "East",      "Southeast"
)

# Standard abbreviation normalizer
normalize_abbr <- function(abbr) {
  recode <- c(
    "GS" = "GSW", "NO" = "NOP", "NY" = "NYK",
    "SA" = "SAS", "UTAH" = "UTA", "WSH" = "WAS"
  )
  if (abbr %in% names(recode)) recode[[abbr]] else abbr
}

# ------------------------------------------------------------------------------
# 3. Schedule Construction (Balanced 1,230-Game Matrix: 41 Home / 41 Away)
# ------------------------------------------------------------------------------
cat("[1/6] Generating balanced 82-game regular season schedule (1,230 games)...\n")

n_teams <- nrow(NBA_TEAMS)
# Round-robin 2 games (1 home, 1 away) between all 435 pairs = 870 games (29 home, 29 away per team)
base_pairs <- t(combn(n_teams, 2))
base_sched <- rbind(
  data.frame(home = base_pairs[, 1], away = base_pairs[, 2]),
  data.frame(home = base_pairs[, 2], away = base_pairs[, 1])
)

# Balanced 12 extra home and away games per team using circulant graph offsets (360 games)
extra_home <- rep(1:n_teams, each = 12)
extra_away <- unlist(lapply(1:n_teams, function(i) ((i - 1 + 1:12) %% n_teams) + 1))
extra_sched <- data.frame(home = extra_home, away = extra_away)

schedule_df <- rbind(base_sched, extra_sched)
stopifnot(nrow(schedule_df) == 1230)
stopifnot(all(table(schedule_df$home) == 41))
stopifnot(all(table(schedule_df$away) == 41))
schedule_df$completed <- FALSE
schedule_df$home_won  <- NA
schedule_source <- "SYNTHETIC_BALANCED"

# Real schedule and results. The balanced matrix above is only a fallback: with it,
# every run re-simulated all 82 games from scratch and ignored games already played,
# so projections only moved when ratings moved (they sat unchanged from Nov 13 to
# Nov 21, 2026). With the real schedule, completed regular-season games count as
# played and only the remaining games are simulated.
real_sched_path <- if (exists("CACHE_MATCHUPS_SCHEDULE")) {
  CACHE_MATCHUPS_SCHEDULE(CURR_SEASON)
} else {
  get_cache_file(sprintf("matchups_schedule_%d.rds", CURR_SEASON))
}
if (file.exists(real_sched_path)) {
  rs <- readRDS(real_sched_path)
  if ("season_type" %in% names(rs)) rs <- rs[rs$season_type == 2, , drop = FALSE]
  # The NBA Cup championship (type "CC") is a regular-season game that does not
  # count in the standings, so it is not part of the 82-game schedule simulated here.
  if ("type_abbreviation" %in% names(rs)) {
    rs <- rs[is.na(rs$type_abbreviation) | rs$type_abbreviation == "STD", , drop = FALSE]
  }
  rs <- rs[!duplicated(rs$game_id), , drop = FALSE]
  h_abbr <- vapply(as.character(rs$home_abbreviation), normalize_abbr, character(1))
  a_abbr <- vapply(as.character(rs$away_abbreviation), normalize_abbr, character(1))
  real_df <- data.frame(
    home = match(h_abbr, NBA_TEAMS$team),
    away = match(a_abbr, NBA_TEAMS$team),
    completed = as.logical(rs$status_type_completed) %in% TRUE,
    home_score = suppressWarnings(as.numeric(rs$home_score)),
    away_score = suppressWarnings(as.numeric(rs$away_score))
  )
  real_df <- real_df[!is.na(real_df$home) & !is.na(real_df$away), , drop = FALSE]
  real_df$completed <- real_df$completed & !is.na(real_df$home_score) & !is.na(real_df$away_score)
  real_df$home_won  <- ifelse(real_df$completed, real_df$home_score > real_df$away_score, NA)
  # Accept only a full schedule (the NBA Cup can leave a team at 80-82 listed games).
  per_team <- table(factor(c(real_df$home, real_df$away), levels = 1:n_teams))
  if (nrow(real_df) >= 1200 && all(per_team >= 80)) {
    schedule_df <- real_df[, c("home", "away", "completed", "home_won")]
    schedule_source <- "REAL_SCHEDULE"
  } else {
    message(sprintf(">>> [WARN] Real schedule incomplete (%d games, min %d per team); using balanced fallback.",
                    nrow(real_df), min(per_team)))
  }
} else {
  message(sprintf(">>> [WARN] %s missing; using balanced fallback schedule.", real_sched_path))
}

cat(sprintf("      Schedule: %s, %d games (%d completed, %d to simulate).\n",
            schedule_source, nrow(schedule_df), sum(schedule_df$completed),
            sum(!schedule_df$completed)))

# ------------------------------------------------------------------------------
# 4. Load & Compute Model Ratings for 4 Variants
# ------------------------------------------------------------------------------
cat("[2/6] Computing ratings for 4 model variants...\n")

# Missing inputs (issue #283). A variant whose input is missing -- for one team or
# for the whole run -- is NOT fed a zero or a flat matrix. Its rating for that team
# is NA, its published fields are null with a reason, and it is left out of that
# team's ensemble with the remaining weights renormalised to sum to 1.
VARIANT_KEYS <- c("bottom_up", "rapm", "shot_fatigue", "embeddings")
ENSEMBLE_BASE_WEIGHTS <- c(bottom_up = 0.35, rapm = 0.25, shot_fatigue = 0.20, embeddings = 0.20)

# Centre a rating vector on the teams that have one; NA stays NA.
center_available <- function(x) {
  x <- as.numeric(x)
  if (all(is.na(x))) return(x)
  round(x - mean(x, na.rm = TRUE), 2)
}

# Per-team ensemble weights. `rating_mat` is teams x variants (NA = unavailable).
# Each row keeps the base weights of the variants that team has, rescaled to sum
# to 1. A row with no variant at all is all zeros (the caller refuses to publish).
team_ensemble_weights <- function(rating_mat, base_weights = ENSEMBLE_BASE_WEIGHTS) {
  avail <- !is.na(rating_mat)
  w <- sweep(avail * 1.0, 2, base_weights[colnames(rating_mat)], `*`)
  tot <- rowSums(w)
  # Rows that already sum to 1 (every variant present) keep the exact base weights.
  rescale <- tot > 0 & abs(tot - 1) > 1e-9
  w[rescale, ] <- w[rescale, , drop = FALSE] / tot[rescale]
  w
}

# Variant drawn for each simulated season, per team. Teams whose weights equal
# the run-level weights share `run_draw` (one draw for the league, unchanged from
# before); a team that lacks a variant the run has maps the shared uniforms
# `u_draw` through its own renormalised weights instead.
team_variant_draws <- function(weights, run_draw, u_draw = NULL) {
  n_t <- nrow(weights)
  draws <- matrix(rep(run_draw, each = n_t), nrow = n_t)
  run_w <- colSums(weights > 0) > 0
  for (i in seq_len(n_t)) {
    if (all((weights[i, ] > 0) == run_w)) next
    if (is.null(u_draw)) stop("team_variant_draws: u_draw is required when a team's variants differ from the run's.")
    cum <- cumsum(weights[i, ])
    draws[i, ] <- 1L + vapply(u_draw, function(u) sum(u >= cum[-length(cum)]), integer(1))
  }
  draws
}

# Provenance guard: the engines now stamp a `data_source` column onto their outputs.
# A cache artifact that is stamped SYNTHETIC_FALLBACK -- or predates the stamp
# entirely -- is not an observation, and the variant built on it carries no
# information about real teams. `gate_input()` acts on this: a failed check
# removes the input (the variant is skipped), it is not only logged.
check_provenance <- function(df, label) {
  src <- if ("data_source" %in% names(df)) unique(as.character(df$data_source)) else NA_character_
  if (length(src) == 0 || all(is.na(src))) {
    message(sprintf(">>> [PROVENANCE] %s carries no data_source stamp; treat it as unverified (regenerate it to find out).", label))
    return(invisible("unstamped"))
  }
  if (any(grepl("SYNTHETIC", src, ignore.case = TRUE))) {
    message(sprintf(">>> [PROVENANCE] %s is SYNTHETIC (%s). This variant is not evidence about real teams.",
                    label, paste(src, collapse = ", ")))
    return(invisible("synthetic"))
  }
  message(sprintf(">>> [PROVENANCE] %s sourced from %s.", label, paste(src, collapse = ", ")))
  invisible("real")
}

# Gate an input on its provenance. Returns list(ok, status, reason). A SYNTHETIC
# stamp always fails; a missing stamp fails when `require_stamp` is TRUE (the
# engines that write RAPM and shot quality stamp every artifact, so an unstamped
# copy is stale or foreign). The bottom-up standings carry no stamp at all, so
# that input is gated on SYNTHETIC only and its status is reported as "unstamped".
gate_input <- function(df, label, require_stamp = TRUE) {
  status <- check_provenance(df, label)
  if (identical(status, "synthetic")) {
    return(list(ok = FALSE, status = status,
                reason = sprintf("%s is stamped synthetic; not evidence about real teams", label)))
  }
  if (identical(status, "unstamped") && require_stamp) {
    return(list(ok = FALSE, status = status,
                reason = sprintf("%s carries no data_source stamp; provenance unverified", label)))
  }
  list(ok = TRUE, status = status, reason = NA_character_)
}

# Per-team reasons a variant is unavailable (NA = available), filled below.
variant_reason <- matrix(NA_character_, nrow = n_teams, ncol = length(VARIANT_KEYS),
                         dimnames = list(NBA_TEAMS$team, VARIANT_KEYS))
input_provenance <- list()

# --- Variant 1: Production Bottom-Up Rotation BPM ---
standings_path <- get_cache_file("projected_30_team_standings.rds")
rating_bu <- setNames(rep(NA_real_, n_teams), NBA_TEAMS$team)
if (file.exists(standings_path)) {
  standings <- readRDS(standings_path)
  bu_gate <- gate_input(standings, "projected_30_team_standings.rds (Variant 1)", require_stamp = FALSE)
  input_provenance$bottom_up <- bu_gate$status
  if (bu_gate$ok) {
    bu_map <- setNames(suppressWarnings(as.numeric(standings$Net_Rating)), standings$Team)
    for (i in seq_len(n_teams)) {
      tn <- NBA_TEAMS$team_name[i]
      if (tn %in% names(bu_map) && is.finite(bu_map[[tn]])) {
        rating_bu[i] <- bu_map[[tn]]
      } else {
        variant_reason[i, "bottom_up"] <- "team has no net rating in projected_30_team_standings.rds"
      }
    }
  } else {
    variant_reason[, "bottom_up"] <- bu_gate$reason
  }
} else {
  message(">>> [WARN] projected_30_team_standings.rds missing; the bottom-up variant (and the two built on it) is not run.")
  input_provenance$bottom_up <- "missing"
  variant_reason[, "bottom_up"] <- "projected_30_team_standings.rds missing"
}
# Center at 0.00 over the teams that have a rating
rating_bu <- center_available(rating_bu)

# Which NBA season a variant's inputs were actually observed in. Several engines now
# stamp a `season_label` / `source_seasons` column onto their artifacts; this reads it
# back so the exported metadata (and the web UI built on it) can say "2025-26" next to
# a number rather than leaving the reader to assume it describes the season being
# projected. Returns NULL when an artifact carries no season stamp -- the UI then shows
# nothing rather than a guess.
expand_season_label <- function(lab) {
  lab <- trimws(as.character(lab))
  vapply(lab, function(x) {
    if (grepl("^\\d{4}-\\d{2}$", x)) {
      paste0(substr(x, 1, 4), "-", substr(x, 1, 2), substr(x, 6, 7))
    } else {
      x
    }
  }, character(1), USE.NAMES = FALSE)
}

read_season_label <- function(df) {
  if (is.null(df)) return(NULL)
  if ("season_label" %in% names(df)) {
    lab <- unique(as.character(df$season_label))
    lab <- lab[!is.na(lab) & lab != ""]
    if (length(lab) > 0) {
      return(paste(sort(expand_season_label(lab)), collapse = " + "))
    }
  }
  # shot_quality_engine.R stamps `source_seasons` in hoopR end-year numbering
  # ("2026+2027"), which has to be expanded to display spans.
  if ("source_seasons" %in% names(df)) {
    raw <- unique(unlist(strsplit(as.character(df$source_seasons), "\\+")))
    raw <- suppressWarnings(as.integer(trimws(raw)))
    raw <- sort(raw[!is.na(raw)])
    if (length(raw) > 0) {
      return(paste(sprintf("%d-%d", raw - 1L, raw), collapse = " + "))
    }
  }
  NULL
}

# --- Variant 2: Possession-Level RAPM (ORAPM / DRAPM) ---
rapm_path <- get_cache_file("rapm_ratings.rds")
rapm_season_label <- NULL
rating_rapm_raw <- setNames(rep(NA_real_, n_teams), NBA_TEAMS$team)
if (file.exists(rapm_path)) {
  rapm_df <- readRDS(rapm_path)
  rapm_gate <- gate_input(rapm_df, "rapm_ratings.rds (Variant 2)")
  input_provenance$rapm <- rapm_gate$status
  if (rapm_gate$ok) {
    rapm_season_label <- read_season_label(rapm_df)
    if (!is.null(rapm_season_label)) {
      message(sprintf(">>> [PROVENANCE] rapm_ratings.rds was fit on the %s season.", rapm_season_label))
    }
    # Proportional weights for 10-man rotation
    rot_weights <- c(36, 34, 32, 28, 26, 24, 22, 18, 10, 10) / 240 * 5.0
    for (i in seq_len(n_teams)) {
      tm <- NBA_TEAMS$team[i]
      tm_players <- rapm_df %>% filter(team == tm, is.finite(total_rapm)) %>% arrange(desc(total_rapm))
      if (nrow(tm_players) >= 5) {
        n_p <- min(nrow(tm_players), length(rot_weights))
        rating_rapm_raw[i] <- sum(head(tm_players$total_rapm, n_p) * rot_weights[1:n_p])
      } else {
        variant_reason[i, "rapm"] <- sprintf(
          "only %d RAPM-rated player(s) on the team in rapm_ratings.rds; 5 needed", nrow(tm_players))
      }
    }
  } else {
    variant_reason[, "rapm"] <- rapm_gate$reason
  }
} else {
  message(">>> [WARN] rapm_ratings.rds missing; the RAPM variant is not run.")
  input_provenance$rapm <- "missing"
  variant_reason[, "rapm"] <- "rapm_ratings.rds missing"
}
rating_rapm <- center_available(rating_rapm_raw)

# --- Variant 3: Shot-Quality Regression & Circadian Travel Fatigue ---
sq_path <- get_cache_file("team_shot_quality.rds")
sq_season_label <- NULL
sq_xfg_method <- NULL
sq_xfg_prior_bins <- NULL
sq_adj <- setNames(rep(NA_real_, n_teams), NBA_TEAMS$team)
if (file.exists(sq_path)) {
  sq_df <- readRDS(sq_path)
  sq_gate <- gate_input(sq_df, "team_shot_quality.rds (Variant 3)")
  input_provenance$shot_fatigue <- sq_gate$status
  if (sq_gate$ok) {
    sq_season_label <- read_season_label(sq_df)
    if ("xfg_method" %in% names(sq_df)) {
      sq_xfg_method <- paste(sort(unique(as.character(sq_df$xfg_method))), collapse = " + ")
    }
    if ("xfg_prior_bins" %in% names(sq_df)) {
      sq_xfg_prior_bins <- max(as.integer(sq_df$xfg_prior_bins), na.rm = TRUE)
    }
    sq_map <- setNames(suppressWarnings(as.numeric(sq_df$regression_edge_pts)), sq_df$team)
    # Full season regress 60% of shot-luck residuals
    for (i in seq_len(n_teams)) {
      tm <- NBA_TEAMS$team[i]
      if (tm %in% names(sq_map) && is.finite(sq_map[[tm]])) {
        sq_adj[i] <- sq_map[[tm]] * 0.60
      } else {
        variant_reason[i, "shot_fatigue"] <- "team missing from team_shot_quality.rds"
      }
    }
  } else {
    variant_reason[, "shot_fatigue"] <- sq_gate$reason
  }
} else {
  message(">>> [WARN] team_shot_quality.rds missing; the shot-quality/fatigue variant is not run.")
  input_provenance$shot_fatigue <- "missing"
  variant_reason[, "shot_fatigue"] <- "team_shot_quality.rds missing"
}

# Arena coordinates for travel fatigue
ARENA_COORDS <- tibble::tribble(
  ~team, ~lat, ~lon, ~tz, ~alt,
  "BOS", 42.3662,  -71.0621, -5,  141,
  "BKN", 40.6826,  -73.9754, -5,   56,
  "NYK", 40.7505,  -73.9934, -5,   33,
  "PHI", 39.9012,  -75.1720, -5,   39,
  "TOR", 43.6435,  -79.3791, -5,  251,
  "CHI", 41.8807,  -87.6742, -6,  597,
  "CLE", 41.4965,  -81.6882, -5,  653,
  "DET", 42.3411,  -83.0553, -5,  600,
  "IND", 39.7640,  -86.1555, -5,  715,
  "MIL", 43.0451,  -87.9174, -6,  617,
  "ATL", 33.7573,  -84.3963, -5, 1020,
  "CHA", 35.2251,  -80.8392, -5,  751,
  "MIA", 25.7814,  -80.1870, -5,    6,
  "ORL", 28.5392,  -81.3839, -5,   82,
  "WAS", 38.8982,  -77.0209, -5,   25,
  "DEN", 39.7487, -105.0077, -7, 5280,
  "MIN", 44.9795,  -93.2761, -6,  830,
  "OKC", 35.4634,  -97.5151, -6, 1201,
  "POR", 45.5316, -122.6668, -8,   50,
  "UTA", 40.7683, -111.9011, -7, 4226,
  "GSW", 37.7680, -122.3877, -8,   10,
  "LAC", 34.0430, -118.2673, -8,  233,
  "LAL", 34.0430, -118.2673, -8,  233,
  "PHX", 33.4457, -112.0712, -7, 1086,
  "SAC", 38.6491, -121.4997, -8,   30,
  "DAL", 32.7905,  -96.8103, -6,  430,
  "HOU", 29.7508,  -95.3621, -6,   80,
  "MEM", 35.1382,  -90.0505, -6,  337,
  "NOP", 29.9490,  -90.0821, -6,    3,
  "SAS", 29.4270,  -98.4375, -6,  650
)

# Great circle distance
haversine_mi <- function(lat1, lon1, lat2, lon2) {
  r <- 3958.8
  p1 <- lat1 * pi / 180; p2 <- lat2 * pi / 180
  dp <- (lat2 - lat1) * pi / 180; dl <- (lon2 - lon1) * pi / 180
  a <- sin(dp/2)^2 + cos(p1)*cos(p2)*sin(dl/2)^2
  r * 2 * atan2(sqrt(a), sqrt(1 - a))
}

# Calculate average road travel drag per team across the schedule
coord_map <- ARENA_COORDS %>% right_join(NBA_TEAMS %>% select(team_id, team), by = "team") %>% arrange(team_id)
road_fatigue_penalty <- numeric(n_teams)

for (i in 1:n_teams) {
  road_games <- schedule_df$home[schedule_df$away == i]
  drags <- sapply(road_games, function(h) {
    dist <- haversine_mi(coord_map$lat[i], coord_map$lon[i], coord_map$lat[h], coord_map$lon[h])
    tz_diff <- abs(coord_map$tz[h] - coord_map$tz[i])
    alt_tax <- if (coord_map$alt[h] >= 4000 && coord_map$alt[i] < 2000) 1.2 else 0.0
    (dist / 1000) * 0.40 + tz_diff * 0.25 + alt_tax
  })
  road_fatigue_penalty[i] <- mean(drags)
}
fatigue_adj <- -(road_fatigue_penalty - mean(road_fatigue_penalty))

# Built on the bottom-up rating, so a team without one has no shot/fatigue rating.
no_bu <- is.na(rating_bu) & is.na(variant_reason[, "shot_fatigue"])
variant_reason[no_bu, "shot_fatigue"] <- "bottom-up rating unavailable (this variant is built on it)"
rating_sf_raw <- rating_bu + sq_adj + fatigue_adj
rating_sf <- center_available(rating_sf_raw)

# --- Variant 4: 16-D Team Latent Style Embeddings ---
emb_file <- if (file.exists("team_similarity_matrix.csv")) {
  "team_similarity_matrix.csv"
} else if (exists("CACHE_SIMILARITY") && file.exists(CACHE_SIMILARITY)) {
  CACHE_SIMILARITY
} else {
  NULL
}

style_centrality <- setNames(rep(NA_real_, n_teams), NBA_TEAMS$team)
if (!is.null(emb_file)) {
  input_provenance$embeddings <- "team_similarity_matrix.csv"
  sim_raw <- read.csv(emb_file, row.names = 1, check.names = FALSE)
  # Extract submatrix for 1:30 (ids absent from the file come back as NA rows/cols)
  ids <- as.character(NBA_TEAMS$team_id)
  sim_sub <- matrix(NA_real_, n_teams, n_teams, dimnames = list(ids, ids))
  r_ok <- intersect(ids, rownames(sim_raw))
  c_ok <- intersect(ids, colnames(sim_raw))
  sim_sub[r_ok, c_ok] <- as.matrix(sim_raw[r_ok, c_ok])
  emb_ok <- apply(sim_sub, 1, function(r) all(is.finite(r)))
  if (any(emb_ok)) {
    # Style adaptation factor: teams with favorable style matchups overperform
    sim_valid <- sim_sub[emb_ok, , drop = FALSE]
    style_centrality[emb_ok] <- (rowMeans(sim_valid) - mean(sim_valid)) * 3.5
  }
  variant_reason[!emb_ok, "embeddings"] <- "team has no complete row in team_similarity_matrix.csv"
} else {
  message(">>> [WARN] team_similarity_matrix.csv missing; the embeddings variant is not run.")
  input_provenance$embeddings <- "missing"
  variant_reason[, "embeddings"] <- "team_similarity_matrix.csv missing"
}
no_bu <- is.na(rating_bu) & is.na(variant_reason[, "embeddings"])
variant_reason[no_bu, "embeddings"] <- "bottom-up rating unavailable (this variant is built on it)"
rating_emb_raw <- rating_bu + style_centrality
rating_emb <- center_available(rating_emb_raw)

rating_mat <- cbind(bottom_up = rating_bu, rapm = rating_rapm,
                    shot_fatigue = rating_sf, embeddings = rating_emb)
rownames(rating_mat) <- NBA_TEAMS$team
# Every NA rating has a reason, and no reason is left on a rating that exists.
variant_reason[!is.na(rating_mat)] <- NA_character_
stopifnot(all(is.na(rating_mat) == !is.na(variant_reason)))

sd_or_na <- function(x) if (sum(!is.na(x)) > 1) sd(x, na.rm = TRUE) else NA_real_
cat(sprintf("      Variant ratings ready: bottom_up (sd=%.2f), rapm (sd=%.2f), shot_fatigue (sd=%.2f), embeddings (sd=%.2f)\n",
            sd_or_na(rating_bu), sd_or_na(rating_rapm), sd_or_na(rating_sf), sd_or_na(rating_emb)))
n_missing_by_variant <- colSums(is.na(rating_mat))
for (k in VARIANT_KEYS[n_missing_by_variant > 0]) {
  message(sprintf(">>> [WARN] Variant %s unavailable for %d team(s): %s", k, n_missing_by_variant[[k]],
                  paste(NBA_TEAMS$team[is.na(rating_mat[, k])], collapse = ", ")))
}

# ------------------------------------------------------------------------------
# 5. Fast Vectorized Monte Carlo Simulation Engine
# ------------------------------------------------------------------------------
cat("[3/6] Simulating 1,000 seasons for all 4 model variants...\n")

# Best-of-7 series win probability formula
prob_best_of_7 <- function(p_game) {
  p_game <- pmax(0.01, pmin(0.99, p_game))
  q <- 1 - p_game
  p_game^4 * (1 + 4*q + 10*q^2 + 20*q^3)
}

# Playoff tournament simulation for 1 season
simulate_season_playoffs <- function(team_wins, team_ratings, east_idx, west_idx) {
  # Tie-breaking with uniform noise
  noise <- runif(length(team_wins), 0, 1e-4)
  rank_scores <- team_wins + noise
  
  # Rank conference teams 1..15
  east_order <- east_idx[order(rank_scores[east_idx], decreasing = TRUE)]
  west_order <- west_idx[order(rank_scores[west_idx], decreasing = TRUE)]
  
  # Seeds 1-6 qualify directly
  east_playoffs <- east_order[1:6]
  west_playoffs <- west_order[1:6]
  
  # Play-In Tournament (Seeds 7-10)
  sim_game <- function(t1, t2) {
    p <- pnorm((team_ratings[t1] - team_ratings[t2] + HCA_PTS) / MARGIN_SIGMA)
    if (runif(1) < p) t1 else t2
  }
  
  # East Play-In
  w7_8  <- sim_game(east_order[7], east_order[8])
  l7_8  <- if (w7_8 == east_order[7]) east_order[8] else east_order[7]
  w9_10 <- sim_game(east_order[9], east_order[10])
  w_final_east <- sim_game(l7_8, w9_10)
  east_playoffs <- c(east_playoffs, w7_8, w_final_east)
  
  # West Play-In
  w7_8_w  <- sim_game(west_order[7], west_order[8])
  l7_8_w  <- if (w7_8_w == west_order[7]) west_order[8] else west_order[7]
  w9_10_w <- sim_game(west_order[9], west_order[10])
  w_final_west <- sim_game(l7_8_w, w9_10_w)
  west_playoffs <- c(west_playoffs, w7_8_w, w_final_west)
  
  # Best-of-7 series between high seed and low seed
  sim_series <- function(high, low) {
    p_h <- pnorm((team_ratings[high] - team_ratings[low] + HCA_PTS) / MARGIN_SIGMA)
    p_a <- pnorm((team_ratings[high] - team_ratings[low] - HCA_PTS) / MARGIN_SIGMA)
    p_avg <- (4 * p_h + 3 * p_a) / 7
    p_ser <- prob_best_of_7(p_avg)
    if (runif(1) < p_ser) high else low
  }
  
  # East Bracket (8 teams)
  e_r1_1 <- sim_series(east_playoffs[1], east_playoffs[8])
  e_r1_2 <- sim_series(east_playoffs[4], east_playoffs[5])
  e_r1_3 <- sim_series(east_playoffs[2], east_playoffs[7])
  e_r1_4 <- sim_series(east_playoffs[3], east_playoffs[6])
  
  e_r2_1 <- sim_series(e_r1_1, e_r1_2)
  e_r2_2 <- sim_series(e_r1_3, e_r1_4)
  east_champ <- sim_series(e_r2_1, e_r2_2)
  
  # West Bracket (8 teams)
  w_r1_1 <- sim_series(west_playoffs[1], west_playoffs[8])
  w_r1_2 <- sim_series(west_playoffs[4], west_playoffs[5])
  w_r1_3 <- sim_series(west_playoffs[2], west_playoffs[7])
  w_r1_4 <- sim_series(west_playoffs[3], west_playoffs[6])
  
  w_r2_1 <- sim_series(w_r1_1, w_r1_2)
  w_r2_2 <- sim_series(w_r1_3, w_r1_4)
  west_champ <- sim_series(w_r2_1, w_r2_2)
  
  # NBA Finals (HCA to team with more regular season wins)
  champ <- if (team_wins[east_champ] >= team_wins[west_champ]) {
    sim_series(east_champ, west_champ)
  } else {
    sim_series(west_champ, east_champ)
  }
  
  list(
    playoff_teams = c(east_playoffs, west_playoffs),
    champion = champ
  )
}

# Games not yet on the schedule. The NBA Cup leaves games unassigned: two per team
# until its group stage ends, then one for each knockout-round team until the
# bracket is set. Those games are between teams that are short of 82, so each
# simulated season pairs the short teams' open games at random and plays them at a
# neutral site with both teams' ratings: every win has a matching loss and the
# league total stays at 1,230. Playing them against an average opponent instead
# added wins with no matching losses; once only the knockout teams (the Cup's
# stronger teams) were short, the league total ran about 0.3 to 0.6 wins high.
# An odd number of open games leaves one, which is played against an average
# opponent (its only fallback).
# Returns a 30 x n_sims integer matrix of wins from those games.
simulate_unscheduled_games <- function(ratings, n_sims,
                                       listed = table(factor(c(schedule_df$home, schedule_df$away),
                                                             levels = seq_len(n_teams)))) {
  extra <- matrix(0L, nrow = n_teams, ncol = n_sims)
  n_missing <- pmax(82L - as.integer(listed), 0L)
  slots <- rep(seq_len(n_teams), n_missing)
  if (!length(slots)) return(extra)
  n_pairs <- length(slots) %/% 2L
  for (s in seq_len(n_sims)) {
    perm <- slots[sample(length(slots))]
    if (n_pairs > 0) {
      a <- perm[seq(1L, 2L * n_pairs, by = 2L)]
      b <- perm[seq(2L, 2L * n_pairs, by = 2L)]
      a_won <- runif(n_pairs) < pnorm((ratings[a] - ratings[b]) / MARGIN_SIGMA)
      winners <- ifelse(a_won, a, b)
      extra[, s] <- extra[, s] + tabulate(winners, nbins = n_teams)
    }
    if (length(slots) %% 2L == 1L) {
      odd <- perm[length(perm)]
      extra[odd, s] <- extra[odd, s] + as.integer(runif(1) < pnorm(ratings[odd] / MARGIN_SIGMA))
    }
  }
  extra
}

# Run Monte Carlo simulation for a given variant
simulate_variant <- function(ratings, n_sims = 1000) {
  # Expected margin for each game
  h_ratings <- ratings[schedule_df$home]
  a_ratings <- ratings[schedule_df$away]
  game_margins <- (h_ratings - a_ratings) + HCA_PTS
  p_home_win <- pnorm(game_margins / MARGIN_SIGMA)
  
  # Vectorized random simulation across all games and seasons
  u_matrix <- matrix(runif(nrow(schedule_df) * n_sims), nrow = nrow(schedule_df), ncol = n_sims)
  home_won <- (u_matrix < p_home_win)
  # Games already played keep their real result in every simulated season.
  done <- which(schedule_df$completed)
  if (length(done)) home_won[done, ] <- schedule_df$home_won[done]
  
  # Team wins matrix (30 teams x n_sims)
  wins_matrix <- matrix(0L, nrow = n_teams, ncol = n_sims)
  home_indices <- lapply(1:n_teams, function(i) which(schedule_df$home == i))
  away_indices <- lapply(1:n_teams, function(i) which(schedule_df$away == i))
  
  for (i in 1:n_teams) {
    h_wins <- colSums(home_won[home_indices[[i]], , drop = FALSE])
    a_wins <- colSums(!home_won[away_indices[[i]], , drop = FALSE])
    wins_matrix[i, ] <- h_wins + a_wins
  }
  wins_matrix <- wins_matrix + simulate_unscheduled_games(ratings, n_sims)
  
  # Conference indices
  east_idx <- which(NBA_TEAMS$conference == "East")
  west_idx <- which(NBA_TEAMS$conference == "West")
  
  playoffs_matrix <- matrix(0L, nrow = n_teams, ncol = n_sims)
  title_matrix    <- matrix(0L, nrow = n_teams, ncol = n_sims)
  
  for (s in 1:n_sims) {
    po_res <- simulate_season_playoffs(wins_matrix[, s], ratings, east_idx, west_idx)
    playoffs_matrix[po_res$playoff_teams, s] <- 1L
    title_matrix[po_res$champion, s] <- 1L
  }
  
  list(
    wins_matrix = wins_matrix,
    playoffs_matrix = playoffs_matrix,
    title_matrix = title_matrix,
    mean_wins = round(rowMeans(wins_matrix), 1),
    median_wins = round(apply(wins_matrix, 1, median), 1),
    sd_wins = round(apply(wins_matrix, 1, sd), 2),
    p10 = round(apply(wins_matrix, 1, quantile, 0.10), 1),
    p25 = round(apply(wins_matrix, 1, quantile, 0.25), 1),
    p50 = round(apply(wins_matrix, 1, quantile, 0.50), 1),
    p75 = round(apply(wins_matrix, 1, quantile, 0.75), 1),
    p90 = round(apply(wins_matrix, 1, quantile, 0.90), 1),
    playoff_prob = round(rowMeans(playoffs_matrix), 4),
    title_prob = round(rowMeans(title_matrix), 4)
  )
}

# Per-team ensemble weights over the variants each team actually has.
ens_weights <- team_ensemble_weights(rating_mat)
no_variant_teams <- NBA_TEAMS$team[rowSums(ens_weights) == 0]
if (length(no_variant_teams) > 0) {
  # No input at all for these teams: there is nothing real to project from, and
  # the downstream stages (matchups, playoff simulator) need a rating for every
  # team. Refuse to publish rather than invent one; the previous artifacts stay.
  stop(sprintf(paste0(
    "No model variant has a real input for %d team(s) (%s): %s. Refusing to publish ",
    "season projections without a rating for every team."),
    length(no_variant_teams), paste(no_variant_teams, collapse = ", "),
    paste(unique(na.omit(as.vector(variant_reason[no_variant_teams, , drop = FALSE]))), collapse = "; ")),
    call. = FALSE)
}

rating_ensemble_raw <- numeric(n_teams)
for (k in VARIANT_KEYS) {
  has_k <- ens_weights[, k] > 0
  rating_ensemble_raw[has_k] <- rating_ensemble_raw[has_k] + ens_weights[has_k, k] * rating_mat[has_k, k]
}

# A variant that is missing for some teams still needs an opponent strength for
# them when it simulates the league. It uses that team's ensemble rating, built
# only from the variants the team does have (a real-derived value, recorded in the
# metadata); the team's own fields for that variant are published as null.
set.seed(SIM_SEED)
variant_sims <- list()
for (k in VARIANT_KEYS) {
  r_k <- rating_mat[, k]
  if (all(is.na(r_k))) next
  r_k[is.na(r_k)] <- rating_ensemble_raw[is.na(r_k)]
  variant_sims[[k]] <- simulate_variant(unname(r_k), n_sims = N_SIMS)
}

# ------------------------------------------------------------------------------
# 6. Ensemble Blend (35% Bottom-Up, 25% RAPM, 20% Shot-Fatigue, 20% Embeddings,
#    renormalised per team over the variants that team has)
# ------------------------------------------------------------------------------
cat("[4/6] Computing weighted ensemble blend...\n")

rating_ensemble <- round(rating_ensemble_raw, 2)

# RATING-SCALE DISAGREEMENT. How far apart the four models put this team, as a
# weight-respecting SD around the blend, in the same net-rating points the
# margin is expressed in. This is NOT the win-total SD (`ensemble_sd_wins`),
# which is the spread of simulated 82-game outcomes; this is the spread of the
# four *inputs*, so a team the models agree on gets a narrow number and one they
# argue over gets a wide one. build_matchups_dataset.R adds the two sides'
# values in quadrature to MARGIN_SIGMA, widening a game's win probability
# toward 0.5 exactly where the ensemble is least sure of the teams in it.
# Weights sum to 1, so this is the weighted variance around the weighted mean.
D_sq <- (rating_mat - rating_ensemble_raw)^2
D_sq[ens_weights == 0] <- 0
rating_disagreement_sd <- round(sqrt(vapply(seq_len(n_teams), function(i) {
  as.numeric(D_sq[i, , drop = FALSE] %*% ens_weights[i, ])
}, numeric(1))), 2)
cat(sprintf(paste0(
  "      Rating-scale disagreement SD: mean %.2f, range %.2f .. %.2f pts ",
  "(widest: %s)\n"),
  mean(rating_disagreement_sd), min(rating_disagreement_sd),
  max(rating_disagreement_sd),
  NBA_TEAMS$team[which.max(rating_disagreement_sd)]))

# Mixture for the width, exact blend for the mean. Each simulated season is taken
# whole from one variant, chosen with the blend weights. Averaging the four win
# matrices season-by-season cancelled most of the game-to-game randomness and left
# the win-total SD about half its real size (under 2 wins with 60+ games left), so
# the median, SD and percentiles below describe this mixture.
# The mean does not (issue #322): the draw is seeded, so the realised share of
# seasons per variant is the same on every run and is not the blend weights (for
# example 0.337 / 0.270 / 0.205 / 0.188 against 0.35 / 0.25 / 0.20 / 0.20). For a
# team the variants disagree on, that fixed tilt plus subsample noise moved the
# mixture's row mean about half a win off the blend. ensemble_mean_wins is
# therefore the exact weighted blend of the variant means, the same way
# ensemble_playoff_prob and ensemble_title_prob are computed.
# The league-wide draw uses the weights of the variants this run has; a team
# missing one of those variants maps the same seeded uniforms through its own
# renormalised weights.
run_has_variant <- colSums(ens_weights > 0) > 0
set.seed(SIM_SEED + 1L)
ens_draw <- sample(1:4, N_SIMS, replace = TRUE, prob = ENSEMBLE_BASE_WEIGHTS * run_has_variant)
team_differs <- apply(ens_weights > 0, 1, function(r) !all(r == run_has_variant))
u_draw <- if (any(team_differs)) runif(N_SIMS) else NULL
draw_mat <- team_variant_draws(ens_weights, ens_draw, u_draw)
ensemble_wins_matrix <- matrix(0, nrow = n_teams, ncol = N_SIMS)
for (k in seq_along(VARIANT_KEYS)) {
  idx <- which(draw_mat == k)
  if (length(idx)) ensemble_wins_matrix[idx] <- variant_sims[[VARIANT_KEYS[k]]]$wins_matrix[idx]
}

# Exact weighted blend of the variant mean wins (#322). `weights` is teams x
# variants (0 = the team does not have that variant); `sims` is a named list of
# variant simulations, each with a teams x sims `wins_matrix`, or NULL for a
# variant that did not run. Only variants with weight > 0 contribute.
weighted_variant_mean_wins <- function(weights, sims, keys = colnames(weights)) {
  acc <- numeric(nrow(weights))
  for (k in keys) {
    s <- sims[[k]]
    if (is.null(s)) next
    has_k <- weights[, k] > 0
    if (any(has_k)) acc[has_k] <- acc[has_k] + weights[has_k, k] * rowMeans(s$wins_matrix)[has_k]
  }
  round(acc, 1)
}
ensemble_mean_wins   <- weighted_variant_mean_wins(ens_weights, variant_sims, VARIANT_KEYS)
ensemble_median_wins <- round(apply(ensemble_wins_matrix, 1, median), 1)
ensemble_sd_wins     <- round(apply(ensemble_wins_matrix, 1, sd), 2)
ensemble_p10         <- round(apply(ensemble_wins_matrix, 1, quantile, 0.10), 1)
ensemble_p25         <- round(apply(ensemble_wins_matrix, 1, quantile, 0.25), 1)
ensemble_p50         <- round(apply(ensemble_wins_matrix, 1, quantile, 0.50), 1)
ensemble_p75         <- round(apply(ensemble_wins_matrix, 1, quantile, 0.75), 1)
ensemble_p90         <- round(apply(ensemble_wins_matrix, 1, quantile, 0.90), 1)

weighted_variant_prob <- function(field) {
  acc <- numeric(n_teams)
  for (k in VARIANT_KEYS) {
    has_k <- ens_weights[, k] > 0
    if (any(has_k)) acc[has_k] <- acc[has_k] + ens_weights[has_k, k] * variant_sims[[k]][[field]][has_k]
  }
  round(acc, 4)
}
ensemble_playoff_prob <- weighted_variant_prob("playoff_prob")
ensemble_title_prob   <- weighted_variant_prob("title_prob")

# One variant's published block: the simulated value where the team has the
# variant, NA (JSON null) where it does not, plus the reason.
variant_block <- function(k) {
  s <- variant_sims[[k]]
  has_k <- !is.na(rating_mat[, k])
  take <- function(field) if (is.null(s)) rep(NA_real_, n_teams) else ifelse(has_k, s[[field]], NA_real_)
  out <- tibble::tibble(
    mean_wins = take("mean_wins"), median_wins = take("median_wins"), sd_wins = take("sd_wins"),
    p10 = take("p10"), p25 = take("p25"), p50 = take("p50"), p75 = take("p75"), p90 = take("p90"),
    playoff_prob = take("playoff_prob"), title_prob = take("title_prob"),
    unavailable_reason = unname(variant_reason[, k])
  )
  names(out) <- paste0("variant_", k, "_", names(out))
  out
}

# Build 30-Team Final Projection Table
team_projections <- NBA_TEAMS %>%
  mutate(
    # Ensemble metrics
    ensemble_mean_wins   = ensemble_mean_wins,
    ensemble_median_wins = ensemble_median_wins,
    ensemble_sd_wins     = ensemble_sd_wins,
    ensemble_p10         = ensemble_p10,
    ensemble_p25         = ensemble_p25,
    ensemble_p50         = ensemble_p50,
    ensemble_p75         = ensemble_p75,
    ensemble_p90         = ensemble_p90,
    ensemble_playoff_prob = ensemble_playoff_prob,
    ensemble_title_prob   = ensemble_title_prob,
    
    # Aliases
    proj_wins   = ensemble_mean_wins,
    proj_losses = round(82 - ensemble_mean_wins, 1),
    win_pct     = round(ensemble_mean_wins / 82, 3)
  ) %>%
  bind_cols(variant_block("bottom_up"), variant_block("rapm"),
            variant_block("shot_fatigue"), variant_block("embeddings")) %>%
  arrange(desc(ensemble_mean_wins)) %>%
  mutate(rank = row_number()) %>%
  relocate(rank, team_id, team, team_name, conference, division, proj_wins, proj_losses, win_pct)

cat(sprintf("      Generated 30-team projections. League average wins: %.1f\n", mean(team_projections$proj_wins)))

# ------------------------------------------------------------------------------
# 7. Player Level Projections with Stochastic Injury/Rest Hazard
# ------------------------------------------------------------------------------
cat("[5/6] Simulating player-level distributions with stochastic hazard (>=300 rotation players)...\n")

if (file.exists("roster_join_utils.R")) {
  source("roster_join_utils.R")
}

ROTATION_SIZE <- 11L

# Keep only rotation rows whose production comes from real box scores, then take
# each team's top ROTATION_SIZE by minutes. build_real_rotation_table() can return
# placeholder rows (SYNTHETIC_FALLBACK / SYNTHETIC_PRIORS when a cache is missing,
# ROOKIE_BENCH_PRIOR for players with no box score); none of those is an
# observation, so none is projected (issue #283). A wide pull first, so dropping a
# placeholder row lets the next real player in rather than shortening the team.
select_real_rotation <- function(rosters, rotation_size = ROTATION_SIZE) {
  if (is.null(rosters)) return(NULL)
  if (nrow(rosters) == 0 || !"data_source" %in% names(rosters)) {
    return(rosters[0, , drop = FALSE])
  }
  rosters %>%
    filter(grepl("^REAL_", as.character(data_source))) %>%
    group_by(team) %>%
    arrange(desc(avg_min), .by_group = TRUE) %>%
    slice_head(n = rotation_size) %>%
    ungroup()
}

# Position and player_id come from the active roster cache (hoopR/ESPN roster),
# matched on the normalised player name. A name the cache does not hold exactly
# once gets NA for both (published as null) -- never a default position or a
# made-up id.
attach_roster_ids <- function(players, roster_df) {
  players$position  <- rep(NA_character_, nrow(players))
  players$player_id <- rep(NA_character_, nrow(players))
  if (is.null(roster_df) || nrow(roster_df) == 0 || nrow(players) == 0) return(players)
  norm <- function(x) gsub("\\s+", " ", gsub("[^a-z ]", "", tolower(trimws(x))))
  key <- norm(roster_df$player_name)
  unique_keys <- names(which(table(key) == 1))
  lookup <- roster_df[key %in% unique_keys, , drop = FALSE]
  lookup_key <- norm(lookup$player_name)
  m <- match(norm(players$player_name), lookup_key)
  pos <- as.character(lookup$position)[m]
  pid <- as.character(lookup$player_id)[m]
  players$position  <- ifelse(!is.na(pos) & nzchar(pos), pos, NA_character_)
  players$player_id <- ifelse(!is.na(pid) & nzchar(pid), pid, NA_character_)
  players
}

# Load active rotation players (11 per team = 330 players when every team has a real rotation)
rosters_raw <- if (exists("build_real_rotation_table")) {
  build_real_rotation_table(rotation_size = 60)
} else {
  NULL
}

player_base <- select_real_rotation(rosters_raw)
if (is.null(player_base)) player_base <- tibble(player_name = character(0), team = character(0))
if (nrow(player_base) > 0) {
  player_base <- player_base %>% mutate(team = vapply(as.character(team), normalize_abbr, character(1)))
}

# Teams with no real rotation get no player projections, with the reason recorded
# in the metadata (players_unavailable) rather than a placeholder pool.
player_teams_missing <- setdiff(NBA_TEAMS$team, unique(player_base$team))
players_unavailable <- lapply(player_teams_missing, function(tm) {
  list(team = tm, reason = if (is.null(rosters_raw) || nrow(rosters_raw) == 0) {
    "no rotation table (roster_join_utils.R or the active roster cache is unavailable)"
  } else {
    "no player with real box-score production in the rotation table"
  })
})
if (length(player_teams_missing) > 0) {
  message(sprintf(">>> [WARN] No real rotation for %d team(s); their player projections are empty: %s",
                  length(player_teams_missing), paste(player_teams_missing, collapse = ", ")))
}

roster_meta_path <- get_cache_file("active_rosters_cache.rds")
active_rosters_df <- if (file.exists(roster_meta_path)) readRDS(roster_meta_path) else NULL
player_base <- attach_roster_ids(player_base, active_rosters_df)
n_unmatched_roster <- sum(is.na(player_base$position) | is.na(player_base$player_id))
message(sprintf(">>> [ROSTER] %d of %d projected player(s) not matched to the active roster cache; position and player_id published as null for them.",
                n_unmatched_roster, nrow(player_base)))

n_players <- nrow(player_base)

# Stochastic simulation for each player across 1,000 seasons
set.seed(SIM_SEED)
sim_games_mat <- matrix(0L, nrow = n_players, ncol = N_SIMS)
sim_pts_mat   <- matrix(0.0, nrow = n_players, ncol = N_SIMS)
sim_reb_mat   <- matrix(0.0, nrow = n_players, ncol = N_SIMS)
sim_ast_mat   <- matrix(0.0, nrow = n_players, ncol = N_SIMS)
sim_mpg_mat   <- matrix(0.0, nrow = n_players, ncol = N_SIMS)

injury_df <- if (exists("CACHE_INJURY_DATA") && file.exists(CACHE_INJURY_DATA)) {
  tryCatch(readRDS(CACHE_INJURY_DATA), error = function(e) NULL)
} else {
  NULL
}
injury_penalty_map <- c(
  "Out" = 0.45, "Doubtful" = 0.25, "Questionable" = 0.15,
  "Day-To-Day" = 0.10, "Probable" = 0.05
)

for (p in seq_len(n_players)) {
  # Durability / load management prior: Beta distribution centered around ~72 games (0.88),
  # adjusted by current injury report status when available.
  inj_penalty <- 0.0
  if (!is.null(injury_df) && nrow(injury_df) > 0) {
    inj_match <- injury_df$status[
      (!is.na(injury_df$player_id) & as.character(injury_df$player_id) == as.character(player_base$player_id[p])) |
      (!is.na(injury_df$player_name) & tolower(trimws(injury_df$player_name)) == tolower(trimws(player_base$player_name[p])))
    ]
    if (length(inj_match) > 0 && inj_match[1] %in% names(injury_penalty_map)) {
      inj_penalty <- unname(injury_penalty_map[inj_match[1]])
    }
  }
  base_avail <- 0.88 * (1.0 - inj_penalty)
  p_avail <- rbeta(N_SIMS, shape1 = base_avail * 30, shape2 = (1 - base_avail) * 30)
  
  # Occasional severe injury shock (3% probability of missing substantial time)
  injury_shock <- runif(N_SIMS) < 0.03
  p_avail[injury_shock] <- p_avail[injury_shock] * runif(sum(injury_shock), 0.35, 0.65)
  
  games_played <- rbinom(N_SIMS, size = 82, prob = p_avail)
  games_played <- pmax(10, games_played) # Floor at 10 games
  
  # Minute variation per season
  mpg <- pmax(6.0, rnorm(N_SIMS, mean = player_base$avg_min[p], sd = 1.2))
  
  # Production rates per minute
  rate_pts <- player_base$pts_mu[p] / max(8.0, player_base$avg_min[p])
  rate_reb <- player_base$reb_mu[p] / max(8.0, player_base$avg_min[p])
  rate_ast <- player_base$ast_mu[p] / max(8.0, player_base$avg_min[p])
  
  # Simulated season totals
  tot_pts <- games_played * pmax(1.0, rnorm(N_SIMS, mean = rate_pts * mpg, sd = 1.5))
  tot_reb <- games_played * pmax(0.5, rnorm(N_SIMS, mean = rate_reb * mpg, sd = 0.8))
  tot_ast <- games_played * pmax(0.2, rnorm(N_SIMS, mean = rate_ast * mpg, sd = 0.6))
  
  sim_games_mat[p, ] <- games_played
  sim_mpg_mat[p, ]   <- mpg
  sim_pts_mat[p, ]   <- tot_pts
  sim_reb_mat[p, ]   <- tot_reb
  sim_ast_mat[p, ]   <- tot_ast
}

# Aggregate player distributions
# Unrounded simulation means, taken once so the published per-game rates and
# season totals below are derived from the SAME numbers rather than computed
# independently and reconciled afterwards.
mean_games     <- rowMeans(sim_games_mat)
mean_pts_total <- rowMeans(sim_pts_mat)
mean_reb_total <- rowMeans(sim_reb_mat)
mean_ast_total <- rowMeans(sim_ast_mat)

player_projections <- tibble(
  player_id       = player_base$player_id,
  player_name     = player_base$player_name,
  team            = player_base$team,
  position        = player_base$position,
  
  # Projected games & minutes
  proj_games      = round(mean_games, 1),
  proj_mpg        = round(rowMeans(sim_mpg_mat), 1),
  proj_min_total  = round(rowMeans(sim_games_mat * sim_mpg_mat), 1),
  
  # Projected per-game stats.
  #
  # These are the SEASON RATE, mean(total) / mean(games), not the mean of each
  # simulation's own per-game ratio. The two are different statistics: a player
  # whose minutes and availability are correlated across simulations has
  # E[pts/games] != E[pts]/E[games] (Jensen), and the published totals below are
  # E[pts]. Publishing the mean-of-ratios here left season totals that did not
  # reconcile with per_game * games by up to 5.3 points - a real inconsistency
  # between two numbers on the same row of the same page, not a rounding
  # artifact. The rate is also what a "per game" figure on a season projection
  # means: total production divided by games played.
  proj_pts        = round(mean_pts_total / mean_games, 1),
  proj_reb        = round(mean_reb_total / mean_games, 1),
  proj_ast        = round(mean_ast_total / mean_games, 1),

  # Projected season totals, straight off the unrounded simulation. These are
  # the source of truth; the per-game rates above are derived from them, so the
  # identity total == per_game * games now holds exactly before publishing and
  # the only residual is the 1-decimal rounding of the three published figures.
  proj_pts_total  = round(mean_pts_total, 1),
  proj_reb_total  = round(mean_reb_total, 1),
  proj_ast_total  = round(mean_ast_total, 1),
  
  # Quantile distributions: Points
  pts_p10         = round(apply(sim_pts_mat / sim_games_mat, 1, quantile, 0.10), 1),
  pts_p25         = round(apply(sim_pts_mat / sim_games_mat, 1, quantile, 0.25), 1),
  pts_p50         = round(apply(sim_pts_mat / sim_games_mat, 1, quantile, 0.50), 1),
  pts_p75         = round(apply(sim_pts_mat / sim_games_mat, 1, quantile, 0.75), 1),
  pts_p90         = round(apply(sim_pts_mat / sim_games_mat, 1, quantile, 0.90), 1),
  
  # Quantile distributions: Rebounds
  reb_p10         = round(apply(sim_reb_mat / sim_games_mat, 1, quantile, 0.10), 1),
  reb_p25         = round(apply(sim_reb_mat / sim_games_mat, 1, quantile, 0.25), 1),
  reb_p50         = round(apply(sim_reb_mat / sim_games_mat, 1, quantile, 0.50), 1),
  reb_p75         = round(apply(sim_reb_mat / sim_games_mat, 1, quantile, 0.75), 1),
  reb_p90         = round(apply(sim_reb_mat / sim_games_mat, 1, quantile, 0.90), 1),
  
  # Quantile distributions: Assists
  ast_p10         = round(apply(sim_ast_mat / sim_games_mat, 1, quantile, 0.10), 1),
  ast_p25         = round(apply(sim_ast_mat / sim_games_mat, 1, quantile, 0.25), 1),
  ast_p50         = round(apply(sim_ast_mat / sim_games_mat, 1, quantile, 0.50), 1),
  ast_p75         = round(apply(sim_ast_mat / sim_games_mat, 1, quantile, 0.75), 1),
  ast_p90         = round(apply(sim_ast_mat / sim_games_mat, 1, quantile, 0.90), 1),
  
  # Quantile distributions: Games Played
  games_p10       = round(apply(sim_games_mat, 1, quantile, 0.10), 1),
  games_p25       = round(apply(sim_games_mat, 1, quantile, 0.25), 1),
  games_p50       = round(apply(sim_games_mat, 1, quantile, 0.50), 1),
  games_p75       = round(apply(sim_games_mat, 1, quantile, 0.75), 1),
  games_p90       = round(apply(sim_games_mat, 1, quantile, 0.90), 1),
  
  # Uncertainty (standard deviation)
  games_sd        = round(apply(sim_games_mat, 1, sd), 1),
  pts_sd          = round(apply(sim_pts_mat / sim_games_mat, 1, sd), 1),
  reb_sd          = round(apply(sim_reb_mat / sim_games_mat, 1, sd), 1),
  ast_sd          = round(apply(sim_ast_mat / sim_games_mat, 1, sd), 1)
)

# Compute outlier z-scores across active player pool
pts_mu_all <- mean(player_projections$proj_pts)
pts_sd_all <- sd(player_projections$proj_pts)
reb_mu_all <- mean(player_projections$proj_reb)
reb_sd_all <- sd(player_projections$proj_reb)
ast_mu_all <- mean(player_projections$proj_ast)
ast_sd_all <- sd(player_projections$proj_ast)
pra_all    <- player_projections$proj_pts + player_projections$proj_reb + player_projections$proj_ast
pra_mu_all <- mean(pra_all)
pra_sd_all <- sd(pra_all)

player_projections <- player_projections %>%
  mutate(
    pts_zscore = round((proj_pts - pts_mu_all) / pts_sd_all, 2),
    reb_zscore = round((proj_reb - reb_mu_all) / reb_sd_all, 2),
    ast_zscore = round((proj_ast - ast_mu_all) / ast_sd_all, 2),
    pra_zscore = round(((proj_pts + proj_reb + proj_ast) - pra_mu_all) / pra_sd_all, 2),
    is_outlier = abs(pts_zscore) >= 2.0 | abs(reb_zscore) >= 2.0 | abs(ast_zscore) >= 2.0
  ) %>%
  arrange(desc(proj_pts))

cat(sprintf("      Generated projections for %d rotation players. Outlier players flagged: %d\n",
            nrow(player_projections), sum(player_projections$is_outlier)))

# ZS-1 percentile and z on the projected values (front-office#383): adds
# proj_pra and <key>_percentile_league / _z_league / _percentile_position /
# _z_position for proj_pts, proj_reb, proj_ast, proj_pra. The legacy *_zscore
# columns and is_outlier above are unchanged. The standard_scores block goes to
# a sidecar file because the published table is a top-level array.
source(file.path("R", "standard_scores.R"))
source(file.path("R", "projection_standard_scores.R"))
proj_ss <- attach_projection_standard_scores(player_projections,
                                             projection_season_label(CURR_SEASON))
player_projections <- proj_ss$players
projection_ss_block <- proj_ss$block
rm(proj_ss)

# ------------------------------------------------------------------------------
# 8. Export RDS & JSON Artifacts
# ------------------------------------------------------------------------------
cat("[6/6] Exporting RDS caches and Next.js frontend JSON schemas...\n")

# Model metadata schema
projected_season_label <- sprintf("%d-%d", CURR_SEASON - 1L, CURR_SEASON)
prior_season_label     <- sprintf("%d-%d", CURR_SEASON - 2L, CURR_SEASON - 1L)

# What each variant actually ran on (issue #283): availability, the run-level
# weights after dropping a variant no team has, and the teams whose ensemble used
# a different set of variants.
drop_null <- function(x) Filter(Negate(is.null), x)
variant_teams_available <- colSums(!is.na(rating_mat))
run_weights <- ENSEMBLE_BASE_WEIGHTS * run_has_variant
if (!all(run_has_variant)) run_weights <- round(run_weights / sum(run_weights), 4)
variant_status <- function(k) {
  n_ok <- unname(variant_teams_available[[k]])
  reasons <- unique(na.omit(unname(variant_reason[, k])))
  drop_null(list(
    available = n_ok > 0,
    teams_available = n_ok,
    teams_unavailable = if (n_ok < n_teams) I(NBA_TEAMS$team[is.na(rating_mat[, k])]) else NULL,
    unavailable_reason = if (length(reasons)) paste(reasons, collapse = "; ") else NULL,
    input_provenance = input_provenance[[k]]
  ))
}
team_overrides <- list()
for (i in which(team_differs)) {
  used <- VARIANT_KEYS[ens_weights[i, ] > 0]
  left_out <- VARIANT_KEYS[ens_weights[i, ] == 0 & run_has_variant]
  team_overrides[[NBA_TEAMS$team[i]]] <- list(
    weights = setNames(as.list(round(unname(ens_weights[i, used]), 4)), paste0("variant_", used)),
    left_out = setNames(as.list(unname(variant_reason[i, left_out])), paste0("variant_", left_out))
  )
}
variants_used <- VARIANT_KEYS[run_has_variant]
join_and <- function(x) {
  x <- unname(x)
  if (length(x) <= 1) return(paste(x, collapse = ""))
  paste0(paste(head(x, -1), collapse = ", "), ", and ", tail(x, 1))
}
# A variant that did not run does not keep a name that claims its method (e.g. "16-D").
not_run_name <- function(name, k) if (run_has_variant[[k]]) name else paste0(sub("^16-D ", "", name), " (not run)")
not_run_desc <- function(desc, k) {
  if (run_has_variant[[k]]) desc else paste0("Not run: ", variant_status(k)$unavailable_reason, ".")
}

metadata_obj <- list(
  # 1.2 adds the projected `season_label` and full-year per-model
  # `source_season_label`, so the UI can distinguish the season being PROJECTED
  # from the season each variant's inputs were OBSERVED in.
  # 1.3 (issue #283) adds per-variant availability (`available`,
  # `teams_available`, `teams_unavailable`, `unavailable_reason`,
  # `input_provenance`), the ensemble's `team_overrides`, and the player-side
  # `players_unmatched_roster` / `players_unavailable`.
  schema_version       = "1.3",
  pipeline_stage       = "season_long_projections",
  generated_at         = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
  season               = CURR_SEASON,
  season_label         = projected_season_label,
  n_simulations        = N_SIMS,
  margin_sigma         = MARGIN_SIGMA,
  home_court_advantage = HCA_PTS,
  total_schedule_games = n_teams * 82L / 2L,
  completed_games = sum(schedule_df$completed),
  schedule_source = schedule_source,
  teams_count          = nrow(team_projections),
  players_count        = nrow(player_projections),
  players_unmatched_roster = n_unmatched_roster,
  # Always an array: [] when every team has a real rotation.
  players_unavailable  = players_unavailable,
  models = list(
    ensemble = drop_null(list(
      name = "Multi-Model Ensemble Blend",
      weights = setNames(as.list(unname(run_weights[variants_used])), paste0("variant_", variants_used)),
      description = paste0(
        "Weighted blend of ",
        join_and(c(bottom_up = "production bottom-up", rapm = "possession-level RAPM",
                   shot_fatigue = "shot quality fatigue", embeddings = "style embeddings")[variants_used]),
        if (length(team_overrides)) "; teams missing a variant use the remaining weights renormalised (team_overrides)" else ""),
      team_overrides = if (length(team_overrides)) team_overrides else NULL
    )),
    variant_bottom_up = drop_null(c(list(
      name = not_run_name("Production Bottom-Up Rotation BPM", "bottom_up"),
      weight = unname(run_weights[["bottom_up"]]),
      description = not_run_desc("Minute-weighted player BPM ratings aggregated over 240-minute active roster rotations", "bottom_up"),
      # Player BPM and rotation form come from the last completed season; only the
      # schedule and simulation horizon are 2026-2027.
      source_season_label = if (run_has_variant[["bottom_up"]]) prior_season_label else NULL
    ), variant_status("bottom_up"))),
    variant_rapm = drop_null(c(list(
      name = not_run_name("Possession-Level RAPM (ORAPM / DRAPM)", "rapm"),
      weight = unname(run_weights[["rapm"]]),
      description = not_run_desc(paste0("Ridge-regularized adjusted plus-minus fit one row per possession, ",
                           "separating offensive and defensive impact, centered across league"), "rapm"),
      # The season the ratings were OBSERVED in, which is not the season being
      # projected: hoopR publishes no possession table for a season in progress.
      source_season_label = rapm_season_label
    ), variant_status("rapm"))),
    variant_shot_fatigue = drop_null(c(list(
      name = not_run_name("Shot Quality & Circadian Travel Fatigue", "shot_fatigue"),
      weight = unname(run_weights[["shot_fatigue"]]),
      description = not_run_desc("Bottom-up ratings adjusted for spatial shot-quality regression and travel/circadian rest fatigue", "shot_fatigue"),
      source_season_label = sq_season_label,
      xfg_method = sq_xfg_method,
      xfg_prior_bins = sq_xfg_prior_bins
    ), variant_status("shot_fatigue"))),
    variant_embeddings = drop_null(c(list(
      name = not_run_name("16-D Style Latent Embeddings", "embeddings"),
      weight = unname(run_weights[["embeddings"]]),
      description = not_run_desc(paste0("Bottom-up ratings shifted by each team's mean cosine similarity to the league ",
                                        "in a 16-D team style embedding (team_similarity_matrix.csv)"), "embeddings"),
      # The similarity matrix is estimated from the last completed season's style
      # profile, so the observed input span is the prior season.
      source_season_label = if (run_has_variant[["embeddings"]]) prior_season_label else NULL
    ), variant_status("embeddings")))
  )
)

# Export targets.
# Cache is the internal artifact store; WEB_DATA_DIR is the directory Next.js
# serves. Both copies are written on every run so publishing projections needs
# no manual copy step (issue #18).
out_teams_rds    <- file.path(CACHE_DIR, "projections_season_teams.rds")
out_players_rds  <- file.path(CACHE_DIR, "projections_season_players.rds")
out_ensemble_ratings_rds <- file.path(CACHE_DIR, "ensemble_team_ratings.rds")
out_teams_json   <- file.path(CACHE_DIR, "projections_season_teams.json")
out_players_json <- file.path(CACHE_DIR, "projections_season_players.json")
# Sidecar with the players file's standard_scores block (front-office#383).
out_players_ss_json <- file.path(CACHE_DIR, "projections_season_players.standard_scores.json")
out_meta_json    <- file.path(CACHE_DIR, "projections_models_metadata.json")

web_teams_json   <- file.path(WEB_DATA_DIR, "projections_season_teams.json")
web_players_json <- file.path(WEB_DATA_DIR, "projections_season_players.json")
web_players_ss_json <- file.path(WEB_DATA_DIR, "projections_season_players.standard_scores.json")
web_meta_json    <- file.path(WEB_DATA_DIR, "projections_models_metadata.json")

# Write RDS
saveRDS(team_projections, out_teams_rds)
saveRDS(player_projections, out_players_rds)
ensemble_ratings_df <- tibble::tibble(
  team = NBA_TEAMS$team,
  team_name = NBA_TEAMS$team_name,
  ensemble_net_rating = rating_ensemble,
  rating_bottom_up = rating_bu,
  rating_rapm = rating_rapm,
  rating_shot_fatigue = rating_sf,
  rating_embeddings = rating_emb,
  proj_wins = ensemble_mean_wins,
  # Spread of simulated 82-game win totals. Reported, not consumed per game:
  # it is on the wins scale, not the margin scale.
  proj_wins_sd = ensemble_sd_wins,
  # Spread of the four model ratings around the blend, in net-rating points -
  # the margin-scale uncertainty build_matchups_dataset.R folds into a game's
  # sigma so the blend's own disagreement reaches the published win probability.
  rating_disagreement_sd = rating_disagreement_sd
)
saveRDS(ensemble_ratings_df, out_ensemble_ratings_rds)
cat(sprintf("      Saved: %s (%d rows)\n", out_teams_rds, nrow(team_projections)))
cat(sprintf("      Saved: %s (%d rows)\n", out_players_rds, nrow(player_projections)))
cat(sprintf("      Saved: %s (%d teams)\n", out_ensemble_ratings_rds, nrow(ensemble_ratings_df)))

# Write cache JSON (pretty, auto_unbox for clean API ingestion) and publish the
# exact same payloads to the web data directory.
write_json(team_projections, out_teams_json, pretty = TRUE, auto_unbox = TRUE, na = "null")
write_json(player_projections, out_players_json, pretty = TRUE, auto_unbox = TRUE, na = "null")
write_json(metadata_obj, out_meta_json, pretty = TRUE, auto_unbox = TRUE)
write_json(team_projections, web_teams_json, pretty = TRUE, auto_unbox = TRUE, na = "null")
write_json(player_projections, web_players_json, pretty = TRUE, auto_unbox = TRUE, na = "null")
write_json(projection_ss_block, out_players_ss_json, pretty = TRUE, auto_unbox = TRUE, na = "null")
write_json(projection_ss_block, web_players_ss_json, pretty = TRUE, auto_unbox = TRUE, na = "null")
write_json(metadata_obj, web_meta_json, pretty = TRUE, auto_unbox = TRUE)
cat(sprintf("      Saved: %s\n", out_teams_json))
cat(sprintf("      Saved: %s\n", out_players_json))
cat(sprintf("      Saved: %s\n", out_meta_json))
cat(sprintf("      Published: %s\n", web_teams_json))
cat(sprintf("      Published: %s\n", web_players_json))
cat(sprintf("      Published: %s\n", web_players_ss_json))
cat(sprintf("      Published: %s\n", web_meta_json))

# ------------------------------------------------------------------------------
# Publish contract (issue #18)
# ------------------------------------------------------------------------------
# A "successful" simulator run that leaves any of the six JSON artifacts
# untouched (or publishes a different payload than the cache copy) would let the
# site serve stale projections. Fail loudly instead: both the cache and web
# copies must exist, have been rewritten during this run, and carry the same
# generated_at / season_label.
published_json <- c(
  out_teams_json, out_players_json, out_meta_json,
  web_teams_json, web_players_json, web_meta_json,
  out_players_ss_json, web_players_ss_json
)

missing_json <- published_json[!file.exists(published_json)]
if (length(missing_json) > 0) {
  stop(sprintf(
    "Projection publish contract failed; missing artifact(s): %s",
    paste(missing_json, collapse = ", ")
  ), call. = FALSE)
}

published_mtimes <- file.info(published_json)$mtime
stale_json <- published_json[
  is.na(published_mtimes) |
    as.numeric(difftime(published_mtimes, simulator_started_at, units = "secs")) < -1
]
if (length(stale_json) > 0) {
  stop(sprintf(
    "Projection publish contract failed; artifact(s) not rewritten by this run: %s",
    paste(stale_json, collapse = ", ")
  ), call. = FALSE)
}

for (pair in list(
  c(out_teams_json, web_teams_json),
  c(out_players_json, web_players_json),
  c(out_players_ss_json, web_players_ss_json),
  c(out_meta_json, web_meta_json)
)) {
  cache_md5 <- unname(tools::md5sum(pair[[1]]))
  web_md5   <- unname(tools::md5sum(pair[[2]]))
  if (!identical(cache_md5, web_md5)) {
    stop(sprintf(
      "Projection publish contract failed; web copy does not match cache copy:\n  cache: %s\n  web:   %s",
      pair[[1]], pair[[2]]
    ), call. = FALSE)
  }
}

cache_meta <- fromJSON(out_meta_json)
web_meta   <- fromJSON(web_meta_json)
if (!identical(cache_meta$generated_at, web_meta$generated_at) ||
    !identical(cache_meta$season_label, web_meta$season_label)) {
  stop(sprintf(
    "Projection publish contract failed; metadata mismatch (cache generated_at=%s season=%s, web generated_at=%s season=%s).",
    cache_meta$generated_at, cache_meta$season_label,
    web_meta$generated_at, web_meta$season_label
  ), call. = FALSE)
}

generated_at_ct <- as.POSIXct(web_meta$generated_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
if (is.na(generated_at_ct) ||
    as.numeric(difftime(generated_at_ct, simulator_started_at, units = "secs")) < -2) {
  stop(sprintf(
    "Projection publish contract failed; web metadata generated_at (%s) predates this run (%s).",
    web_meta$generated_at, format(simulator_started_at, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  ), call. = FALSE)
}

cat(sprintf("      Publish contract OK: 6 JSON artifacts rewritten and web copies match cache (%s, %s)\n",
            web_meta$generated_at, web_meta$season_label))

cat("\n==================================================================\n")
cat("      SEASON SIMULATOR RUN COMPLETED SUCCESSFULLY (<90s)          \n")
cat("==================================================================\n\n")
