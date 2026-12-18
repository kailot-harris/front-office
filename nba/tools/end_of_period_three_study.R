# ==============================================================================
# tools/end_of_period_three_study.R
#
# kailot-harris/front-office#476: NBA end-of-period 3-point attempts and
# heaves (2024-25 before the 2025-26 heave rule vs 2025-26 and 2026-27 after).
# RESEARCH ONLY: not wired into the pipeline, changes nothing on the site.
# Written with the stat-study skill, v1.2.
#
# WHAT IT DOES
#   1. Loads ESPN play-by-play (hoopR) via load_pbp_season_cached() from
#      cache/nba_pbp_<end year>.rds (regular season only; All-Star exhibition
#      games dropped and counted; 2026-27 held out at CUTOFF).
#   2. Extracts all end-of-period 3-point attempts (wide frame: clock <= 5.0 s;
#      +/- 0.5 s sensitivity around 3.0 s and 5.0 s) using unclamped raw court
#      coordinates (x = coordinate_x_raw - 25, y = coordinate_y_raw + 4, rim at
#      (0, 5.25)), banded into normal_three (<=27 ft), deep_three (28-35 ft),
#      heave (36-46 ft), and backcourt (47+ ft).
#   3. Infers backcourt origin from the last substantive preceding event and
#      elapsed time, checks the 2025-26 NBA heave rule criteria (Q1-Q3, <=3.0 s,
#      36+ ft, backcourt origin), and reports Q4/OT separately split by whether
#      the score margin at shot time was within 1 possession (<= 3 pts).
#   4. Identifies period-ending held-ball possessions (using R/live_possession.R)
#      where a team ended the period holding possession without an FGA or
#      shooting-foul FT, with primary "could have attempted" threshold >= 1.0 s
#      (sensitivity >= 0.5 s and >= 2.0 s).
#   5. Computes Q1 attempt-vs-hold rates, Q2 make rates and points per attempt
#      with 95% game-block bootstrap CIs (1,000 resamples, seed 476), Q3
#      split-half reliability (leader_reliability_study.R method: odd/even games,
#      >=30 units, plain r bars 0.7 / 0.5; never ranking players by heave make
#      rate), and Q4 before-vs-after comparisons.
#   6. Reads docs/research/end_of_period_three_handcheck.csv (or writes the
#      context sheet via EOP_HANDCHECK_SHEET) and reports hand-verification
#      error rates for distance and backcourt-origin rules.
#
# Run from the repo root:
#   Rscript tools/end_of_period_three_study.R
# Smoke run (fewer bootstrap resamples):
#   EOP_N_BOOT=50 Rscript tools/end_of_period_three_study.R
# Write hand-check sheet and stop:
#   EOP_HANDCHECK_SHEET=sheet.txt Rscript tools/end_of_period_three_study.R
# ==============================================================================

# ---- Settings ----------------------------------------------------------------
ISSUE           <- 476L
SEED            <- ISSUE
N_BOOT          <- as.integer(Sys.getenv("EOP_N_BOOT", "1000"))
SEASONS_DONE    <- c(2025L, 2026L)          # hoopR end years: 2024-25 (before), 2025-26 (after)
CURRENT_SEASON  <- 2027L                    # 2026-27 (in progress, displayed separately)
SEASONS         <- c(SEASONS_DONE, CURRENT_SEASON)
CUTOFF          <- as.Date(Sys.getenv("EOP_CUTOFF", "2026-12-16"))
CACHE_DIR       <- Sys.getenv("EOP_CACHE_DIR", "cache")
WIDE_CLOCK_S    <- 5.0
SENS_MAX_CLOCK  <- 5.5
HEAVE_CLOCK_S   <- 3.0
HEAVE_DIST_FT   <- 36L                      # round(dist_ft) >= 36 (~35.75 ft center circle extended)
BACKCOURT_ELAP  <- 8.0                      # NBA 8-second backcourt rule
HELD_MIN_EXPORT <- 0.5                      # minimum time left to export a held-ball row
HELD_PRIMARY_S  <- 1.0                      # primary "could have attempted" cutoff (see 2024-25 clock note)
HAND_RAND_N     <- 40L                      # deterministic random sample across bands & seasons
HAND_NEAR_N     <- 15L                      # deterministic near-miss sample (5.0 < clock <= 5.5 or short "Heave")
GRID_GAMES      <- seq(8L, 40L, 4L)         # games per half for reliability
MIN_UNITS       <- 30L                      # minimum units per grid point
BAR_RANKED      <- 0.7                      # owner rule 2026-12-09 (R/standard_scores.R)
BAR_EARLY       <- 0.5
OUT_DIR         <- "docs/research"
OUT_ATTEMPTS    <- file.path(OUT_DIR, "end_of_period_three_attempts.csv")
OUT_HELD        <- file.path(OUT_DIR, "end_of_period_held_possessions.csv")
OUT_JSON        <- file.path(OUT_DIR, "end_of_period_three_study_results.json")
HANDCHECK_CSV   <- file.path(OUT_DIR, "end_of_period_three_handcheck.csv")
# ------------------------------------------------------------------------------

t_start <- Sys.time()
PROJECT_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f) == 1L) normalizePath(file.path(dirname(normalizePath(f)), ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(getwd(), winslash = "/", mustWork = FALSE)
})
setwd(PROJECT_ROOT)
if (!file.exists("pbp_cache_utils.R") || !file.exists("R/live_possession.R")) {
  stop("Run from the NBA Analytics repo root (pbp_cache_utils.R and R/live_possession.R not found).")
}
if (is.na(N_BOOT) || N_BOOT < 10L) stop("EOP_N_BOOT must be an integer >= 10.")
if (is.na(CUTOFF)) stop("EOP_CUTOFF must be a date (YYYY-MM-DD).")

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})
source("pbp_cache_utils.R")
source("R/live_possession.R")
if (file.exists("R/atomic_write.R")) source("R/atomic_write.R")
set.seed(SEED)

# ---- Helpers -----------------------------------------------------------------
season_lbl <- function(s) sprintf("%d-%02d", as.integer(s) - 1L, as.integer(s) %% 100L)

parse_clock_s <- function(x) {
  x <- as.character(x)
  suppressWarnings(ifelse(grepl(":", x, fixed = TRUE),
                          as.numeric(sub(":.*", "", x)) * 60 + as.numeric(sub(".*:", "", x)),
                          as.numeric(x)))
}

as_chr_id <- function(x) {
  if (is.double(x)) {
    o <- sprintf("%.0f", x)
    o[is.na(x)] <- NA_character_
    return(o)
  }
  as.character(x)
}

ESPN_ABBR_FIX <- c(GS = "GSW", SA = "SAS", NY = "NYK", UTAH = "UTA", NO = "NOP", WSH = "WAS")
canon_abbr <- function(x) {
  s <- toupper(trimws(as.character(x)))
  hit <- !is.na(s) & s %in% names(ESPN_ABBR_FIX)
  s[hit] <- unname(ESPN_ABBR_FIX[s[hit]])
  s
}

dist_band_from_round <- function(rdist) {
  ifelse(rdist <= 27, "normal_three",
  ifelse(rdist <= 35, "deep_three",
  ifelse(rdist <= 46, "heave", "backcourt")))
}

extract_shooter_from_text <- function(txt) {
  m <- regexec("^(.+?)\\s+(?:makes|misses)\\b", as.character(txt), perl = TRUE)
  out <- vapply(regmatches(as.character(txt), m), function(z) if (length(z) >= 2L) trimws(z[2]) else NA_character_, "")
  # Handle "Blocker blocks Shooter 's ..."
  blk <- grepl("\\s+blocks\\s+", as.character(txt), perl = TRUE)
  if (any(blk)) {
    mb <- regexec("^.+?\\s+blocks\\s+(.+?)\\s*'s\\b", as.character(txt[blk]), perl = TRUE)
    out[blk] <- vapply(regmatches(as.character(txt[blk]), mb),
                       function(z) if (length(z) >= 2L) trimws(z[2]) else NA_character_, "")
  }
  out
}

is_admin_or_explanatory <- function(type) {
  grepl("^(Substitution|Instant Replay|Coach's Challenge|Ref-Initiated Review|Official Timeout|No Turnover|Defensive Goaltending)", type) |
    grepl("Technical", type, fixed = TRUE) |
    grepl("Delay", type, ignore.case = TRUE) |
    grepl("Ejection", type, ignore.case = TRUE)
}

classify_origin <- function(d, target_row, target_side, window_rows) {
  p <- d$period_number[target_row]
  w <- window_rows[window_rows < target_row]
  if (!length(w)) {
    return(list(origin_type = "PERIOD_START", origin_category = "period_start",
                origin_clock_s = if (p <= 4L) 720 else 300,
                elapsed_s = (if (p <= 4L) 720 else 300) - d$sec[target_row],
                timeout_advanced = FALSE, backcourt_origin = FALSE, origin_row = NA_integer_))
  }
  adv_to <- FALSE
  orig_k <- NA_integer_
  for (kk in rev(w)) {
    tp <- d$type_text[kk]
    if (grepl("Timeout", tp, ignore.case = TRUE)) {
      if (p >= 4L && !is.na(d$sec[kk]) && d$sec[kk] <= 120) adv_to <- TRUE
      next
    }
    if (is_admin_or_explanatory(tp)) next
    orig_k <- kk
    break
  }
  if (is.na(orig_k)) {
    return(list(origin_type = "PERIOD_START", origin_category = "period_start",
                origin_clock_s = if (p <= 4L) 720 else 300,
                elapsed_s = (if (p <= 4L) 720 else 300) - d$sec[target_row],
                timeout_advanced = adv_to, backcourt_origin = FALSE, origin_row = NA_integer_))
  }
  tp <- d$type_text[orig_k]
  sk <- d$side[orig_k]
  elap <- d$sec[orig_k] - d$sec[target_row]
  cat_k <- if (tp == "Defensive Rebound" && identical(sk, target_side)) "def_rebound"
    else if (tp == "Offensive Rebound" && identical(sk, target_side)) "off_rebound"
    else if (!identical(sk, target_side) && isTRUE(d$scoring_play[orig_k])) "opp_score"
    else if (!identical(sk, target_side) &&
             (grepl("Turnover", tp, fixed = TRUE) || tp %in% c("Traveling", "Offensive Foul", "Offensive Charge"))) "opp_turnover"
    else if (tp %in% c("Jumpball", "Jump Ball")) "jump_ball"
    else if (grepl("Foul|Violation|Kicked", tp, ignore.case = TRUE)) "stoppage_foul_viol"
    else "other"
  bc <- (cat_k %in% c("def_rebound", "opp_score", "opp_turnover")) &&
        !adv_to &&
        (is.na(elap) || elap <= BACKCOURT_ELAP)
  list(origin_type = tp, origin_category = cat_k,
       origin_clock_s = d$sec[orig_k], elapsed_s = elap,
       timeout_advanced = adv_to, backcourt_origin = bc, origin_row = orig_k)
}

q95 <- function(x) {
  x <- x[is.finite(x)]
  if (length(x) < 10L) return(c(NA_real_, NA_real_))
  unname(quantile(x, c(0.025, 0.975)))
}

wilson <- function(k, n, z = 1.959964) {
  if (n <= 0) return(c(NA_real_, NA_real_))
  p <- k / n
  c((p + z^2 / (2 * n) - z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2))) / (1 + z^2 / n),
    (p + z^2 / (2 * n) + z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2))) / (1 + z^2 / n))
}

boot_ratio_draws <- function(num, den, scale = 1, n_boot = N_BOOT) {
  G <- length(num)
  if (G == 0L) return(rep(NA_real_, n_boot))
  vapply(seq_len(n_boot), function(b) {
    i <- sample.int(G, G, replace = TRUE)
    dn <- sum(den[i])
    if (dn <= 0) NA_real_ else sum(num[i]) / dn * scale
  }, numeric(1))
}

# ---- 1. Load and audit seasons -----------------------------------------------
REQ_COLS <- c("game_id", "game_play_number", "sequence_number", "type_text", "text",
              "period_number", "clock_display_value", "team_id", "athlete_id_1",
              "athlete_id_2", "athlete_id_3", "athlete_name_1", "athlete_name_2",
              "home_team_id", "away_team_id", "home_team_abbrev", "away_team_abbrev",
              "home_score", "away_score", "shooting_play", "scoring_play",
              "score_value", "points_attempted", "coordinate_x_raw", "coordinate_y_raw",
              "game_date", "season_type", "start_quarter_seconds_remaining")

no_net_fetch <- function(seasons) {
  stop("Network fetch disabled; cache missing or behind for season ", paste(seasons, collapse = ","), call. = FALSE)
}

load_and_audit_season <- function(s) {
  cache_path <- file.path(CACHE_DIR, sprintf("nba_pbp_%d.rds", s))
  if (!file.exists(cache_path)) stop("Missing required cache file: ", cache_path)
  raw <- load_pbp_season_cached(s, CACHE_DIR, current_season = CURRENT_SEASON,
                                fetch_fn = no_net_fetch, tag = "EOP", today = CUTOFF + 1L)
  raw <- as.data.frame(raw)
  miss <- setdiff(REQ_COLS, names(raw))
  if (length(miss)) stop("Season ", s, " missing required columns: ", paste(miss, collapse = ", "))

  rows_in <- nrow(raw)
  games_in <- length(unique(raw$game_id))
  has_heave_col <- "is_end_period_heave" %in% names(raw)

  # Separate season_type == 2 (regular season) vs playoffs / play-in
  rows_postseason <- sum(raw$season_type %in% 3)
  rows_playin     <- sum(raw$season_type %in% 5)
  rows_other_st   <- sum(!(raw$season_type %in% c(2, 3, 5)))
  d <- raw[raw$season_type %in% 2, , drop = FALSE]

  # Normalize IDs and types
  for (cl in c("game_id", "team_id", "athlete_id_1", "athlete_id_2", "athlete_id_3",
               "home_team_id", "away_team_id")) {
    d[[cl]] <- as_chr_id(d[[cl]])
  }
  d$game_date <- as.Date(substr(as.character(d$game_date), 1, 10))
  d$sequence_number <- as.numeric(d$sequence_number)
  d$period_number <- as.integer(d$period_number)
  d$score_value <- suppressWarnings(as.numeric(d$score_value))
  d$points_attempted <- suppressWarnings(as.numeric(d$points_attempted))
  d$home_score <- suppressWarnings(as.numeric(d$home_score))
  d$away_score <- suppressWarnings(as.numeric(d$away_score))
  d$shooting_play <- d$shooting_play %in% TRUE | d$shooting_play %in% "TRUE"
  d$scoring_play  <- d$scoring_play %in% TRUE | d$scoring_play %in% "TRUE"
  d$home_abbr <- canon_abbr(d$home_team_abbrev)
  d$away_abbr <- canon_abbr(d$away_team_abbrev)

  # Cutoff for current season
  rows_after_cutoff <- sum(d$game_date > CUTOFF, na.rm = TRUE)
  d <- d[d$game_date <= CUTOFF, , drop = FALSE]

  # Identify and drop All-Star tournament/exhibition games (teams appearing < 10 games in season)
  g_meta <- d[!duplicated(d$game_id), c("game_id", "game_date", "home_abbr", "away_abbr")]
  tb_teams <- table(c(g_meta$home_abbr, g_meta$away_abbr))
  asg_teams <- names(tb_teams[tb_teams < 10L])
  asg_games <- if (length(asg_teams)) {
    g_meta$game_id[g_meta$home_abbr %in% asg_teams | g_meta$away_abbr %in% asg_teams]
  } else character(0)
  rows_asg <- sum(d$game_id %in% asg_games)
  d <- d[!(d$game_id %in% asg_games), , drop = FALSE]

  # Order and drop duplicate (game_id, sequence_number)
  d <- d[order(d$game_id, d$game_play_number, d$sequence_number), , drop = FALSE]
  dup <- duplicated(d[, c("game_id", "sequence_number")])
  n_dup <- sum(dup)
  if (n_dup > 0.001 * nrow(d)) stop("Season ", s, " excessive duplicates: ", n_dup)
  d <- d[!dup, , drop = FALSE]
  rownames(d) <- NULL

  # Count running-score drops in play order
  score_drop_games <- 0L
  score_drop_rows <- 0L
  for (rows in split(seq_len(nrow(d)), d$game_id)) {
    dh <- diff(d$home_score[rows]); da <- diff(d$away_score[rows])
    bad <- (!is.na(dh) & dh < 0) | (!is.na(da) & da < 0)
    if (any(bad)) {
      score_drop_games <- score_drop_games + 1L
      score_drop_rows <- score_drop_rows + sum(bad)
    }
  }

  # Derived shot/clock/coord fields
  d$sec <- parse_clock_s(d$clock_display_value)
  d$x_ft <- as.numeric(d$coordinate_x_raw) - 25.0
  d$y_ft <- as.numeric(d$coordinate_y_raw) + 4.0
  d$dist_ft <- sqrt(d$x_ft^2 + (d$y_ft - 5.25)^2)
  d$dist_round <- round(d$dist_ft)
  d$side <- ifelse(!is.na(d$team_id) & d$team_id == d$home_team_id, "home",
            ifelse(!is.na(d$team_id) & d$team_id == d$away_team_id, "away", NA_character_))

  # Field checks on shooting plays
  sh <- d$shooting_play & !startsWith(as.character(d$type_text), "Free Throw")
  if (any(is.na(d$points_attempted[sh]))) stop("Season ", s, " has missing points_attempted on FGAs.")
  if (any(is.na(d$coordinate_x_raw[sh]) | is.na(d$coordinate_y_raw[sh]))) stop("Season ", s, " missing coords on FGAs.")
  if (any(is.na(d$sec[sh]))) stop("Season ", s, " unparseable clock on FGAs.")

  # Possession states per game
  d$state <- NA_character_
  for (g in split(seq_len(nrow(d)), d$game_id)) {
    d$state[g] <- possession_states(d$type_text[g], d$side[g], d$shooting_play[g], d$scoring_play[g])
  }

  # Sub-second clock digit check for <= 5.0 s
  sub_5 <- d$sec[!is.na(d$sec) & d$sec <= 5.0]
  tenths_present <- sort(unique(round((sub_5 - floor(sub_5)) * 10)))

  # Team game counts check
  g_kept <- d[!duplicated(d$game_id), c("game_id", "game_date", "home_abbr", "away_abbr")]
  t_cnt <- table(c(g_kept$home_abbr, g_kept$away_abbr))
  extra_83 <- names(t_cnt[t_cnt == 83L])
  nba_cup_championship_n <- if (s %in% SEASONS_DONE && length(extra_83) > 0L) {
    as.integer(length(extra_83) / 2L)
  } else 0L

  # 3PA text vs points_attempted agreement
  pa3 <- sh & (d$points_attempted %in% 3)
  txt3 <- sh & grepl("three point|three-point|three pointer", d$text, ignore.case = TRUE)
  heave_tt <- sh & grepl("heave", d$type_text, ignore.case = TRUE)

  audit <- list(
    season = s,
    season_label = season_lbl(s),
    cols_in_cache = ncol(raw),
    has_is_end_period_heave = has_heave_col,
    rows_in = rows_in,
    games_in = games_in,
    rows_dropped_playoffs = rows_postseason,
    rows_dropped_playin = rows_playin,
    rows_dropped_other_season_type = rows_other_st,
    rows_dropped_after_cutoff = rows_after_cutoff,
    all_star_games_dropped = length(asg_games),
    all_star_teams = as.character(asg_teams),
    rows_dropped_all_star = rows_asg,
    duplicates_dropped = n_dup,
    rows_kept = nrow(d),
    games_kept = nrow(g_kept),
    nba_cup_championship_games_included = nba_cup_championship_n,
    teams_with_83_games = as.character(extra_83),
    teams_with_81_games = as.character(names(t_cnt[t_cnt == 81L])),
    first_date = format(min(d$game_date)),
    last_date = format(max(d$game_date)),
    score_decrease_games = score_drop_games,
    score_decrease_rows = score_drop_rows,
    fg_total = sum(sh),
    fg_3pa_pa3 = sum(pa3),
    fg_missing_points_attempted = sum(is.na(d$points_attempted[sh])),
    fg_missing_coords = sum(is.na(d$coordinate_x_raw[sh]) | is.na(d$coordinate_y_raw[sh])),
    fg_missing_athlete_id = sum(is.na(d$athlete_id_1[sh])),
    fg_missing_athlete_name = sum(is.na(d$athlete_name_1[sh])),
    fg_3pa_missing_athlete_name = sum(is.na(d$athlete_name_1[pa3])),
    heave_type_text_count = sum(heave_tt),
    heave_type_text_made = sum(heave_tt & d$scoring_play),
    heave_type_text_under_36ft = sum(heave_tt & d$dist_round < 36),
    subsecond_tenths_observed_le5s = tenths_present,
    clock_vs_start_qtr_sec_mismatch = sum(abs(d$sec - as.numeric(d$start_quarter_seconds_remaining)) > 0.11, na.rm = TRUE)
  )
  list(d = d, audit = audit, g_meta = g_kept)
}

message(">>> [EOP] Loading and auditing seasons: ", paste(SEASONS, collapse = ", "))
seasons_data <- lapply(SEASONS, load_and_audit_season)
names(seasons_data) <- as.character(SEASONS)

# ---- 2. Extract 3PA attempts (<= 5.5s for sensitivity, <= 5.0s primary) -------
extract_attempts <- function(sd) {
  d <- sd$d
  s <- sd$audit$season
  sh <- d$shooting_play & !startsWith(as.character(d$type_text), "Free Throw")
  is_3pa <- sh & (d$points_attempted %in% 3)
  idx <- which(is_3pa & !is.na(d$sec) & d$sec <= SENS_MAX_CLOCK)
  if (!length(idx)) return(data.frame())

  # Group row ranges per (game_id, period_number) once for fast lookup
  gp_key <- paste(d$game_id, d$period_number, sep = ":")
  gp_ranges <- split(seq_len(nrow(d)), gp_key)

  rows <- lapply(idx, function(i) {
    gk <- paste(d$game_id[i], d$period_number[i], sep = ":")
    w <- gp_ranges[[gk]]
    sd_i <- d$side[i]
    orig <- classify_origin(d, i, sd_i, w)

    is_home <- identical(sd_i, "home")
    team_ab <- if (is_home) d$home_abbr[i] else d$away_abbr[i]
    opp_ab  <- if (is_home) d$away_abbr[i] else d$home_abbr[i]

    # Score BEFORE shot (subtract score_value if shot scored!)
    pts <- if (d$scoring_play[i]) as.integer(d$score_value[i]) else 0L
    h_pre <- d$home_score[i] - if (is_home) pts else 0L
    a_pre <- d$away_score[i] - if (!is_home) pts else 0L
    sc_team <- if (is_home) h_pre else a_pre
    sc_opp  <- if (is_home) a_pre else h_pre
    margin_pre <- sc_team - sc_opp

    shooter_nm <- d$athlete_name_1[i]
    if (is.na(shooter_nm) || !nzchar(trimws(shooter_nm))) {
      shooter_nm <- extract_shooter_from_text(d$text[i])
    }
    is_blk <- grepl("\\s+blocks\\s+", d$text[i], perl = TRUE)
    blocker_nm <- if (is_blk && !is.na(d$athlete_name_2[i])) d$athlete_name_2[i] else NA_character_

    # Check if made 3PA had an and-one FT immediately after
    and_one_ft <- FALSE
    if (d$scoring_play[i]) {
      aft <- w[w > i & w <= i + 6L]
      and_one_ft <- any(d$type_text[aft] %in% c("Free Throw - 1 of 1", "Free Throw - Flagrant 1 of 1") &
                          d$side[aft] %in% sd_i)
    }

    rdist <- d$dist_round[i]
    band <- dist_band_from_round(rdist)
    p <- d$period_number[i]
    in_5 <- d$sec[i] <= WIDE_CLOCK_S
    in_3 <- d$sec[i] <= HEAVE_CLOCK_S
    rule_elig <- (p <= 3L) && in_3 && (band %in% c("heave", "backcourt")) && orig$backcourt_origin

    ih_col <- if ("is_end_period_heave" %in% names(d)) isTRUE(d$is_end_period_heave[i]) else NA

    data.frame(
      season = s,
      season_label = season_lbl(s),
      game_id = d$game_id[i],
      game_date = format(d$game_date[i]),
      away_team = d$away_abbr[i],
      home_team = d$home_abbr[i],
      period = p,
      period_group = if (p <= 3L) "Q1-Q3" else "Q4/OT",
      clock_display = d$clock_display_value[i],
      clock_s = d$sec[i],
      sequence_number = d$sequence_number[i],
      team = team_ab,
      opponent = opp_ab,
      shooter_id = d$athlete_id_1[i],
      shooter = shooter_nm,
      made = isTRUE(d$scoring_play[i]),
      points = if (isTRUE(d$scoring_play[i])) 3L else 0L,
      and_one_ft = and_one_ft,
      x_raw = d$coordinate_x_raw[i],
      y_raw = d$coordinate_y_raw[i],
      x_ft = round(d$x_ft[i], 2),
      y_ft = round(d$y_ft[i], 2),
      dist_ft = round(d$dist_ft[i], 2),
      dist_round = rdist,
      dist_band = band,
      type_text = d$type_text[i],
      is_heave_type_text = grepl("heave", d$type_text[i], ignore.case = TRUE),
      hoopr_is_eop_heave = ih_col,
      is_blocked = is_blk,
      blocker = blocker_nm,
      score_team_before = sc_team,
      score_opp_before = sc_opp,
      margin_before = margin_pre,
      abs_margin_before = abs(margin_pre),
      margin_within_3 = abs(margin_pre) <= 3,
      origin_type = orig$origin_type,
      origin_category = orig$origin_category,
      origin_clock_s = orig$origin_clock_s,
      elapsed_s = round(orig$elapsed_s, 2),
      timeout_advanced = orig$timeout_advanced,
      backcourt_origin = orig$backcourt_origin,
      in_5s_frame = in_5,
      in_3s_cutoff = in_3,
      nba_heave_rule_eligible = rule_elig,
      row_idx = i,
      origin_row_idx = orig$origin_row,
      text = gsub("\\s+", " ", d$text[i]),
      stringsAsFactors = FALSE
    )
  })
  out <- do.call(rbind, rows)
  out <- out[order(out$season, out$game_date, out$game_id, out$period, -out$clock_s, out$sequence_number), ]
  rownames(out) <- NULL
  out$attempt_key <- paste(out$season, out$game_id, out$period, out$sequence_number, sep = ":")
  out
}

message(">>> [EOP] Extracting end-of-period 3PA attempts...")
attempts_55 <- do.call(rbind, lapply(seasons_data, extract_attempts))
attempts <- attempts_55[attempts_55$in_5s_frame, , drop = FALSE]
rownames(attempts) <- NULL

# ---- 3. Extract period-ending possessions & held balls -----------------------
extract_periods_and_held <- function(sd) {
  d <- sd$d
  s <- sd$audit$season
  sh <- d$shooting_play & !startsWith(as.character(d$type_text), "Free Throw")
  is_3pa <- sh & (d$points_attempted %in% 3)
  is_ft <- startsWith(as.character(d$type_text), "Free Throw")

  gp_key <- paste(d$game_id, d$period_number, sep = ":")
  gp_split <- split(seq_len(nrow(d)), gp_key)

  per_rows <- lapply(gp_split, function(rows) {
    active <- rows[!(d$type_text[rows] %in% c("End Period", "End Game"))]
    if (!length(active)) return(NULL)
    r1 <- active[1]
    p <- d$period_number[r1]
    gid <- d$game_id[r1]
    gdate <- format(d$game_date[r1])

    non_admin <- active[!grepl("Substitution|Instant Replay|Coach's Challenge", d$type_text[active], ignore.case = TRUE)]
    if (!length(non_admin)) return(NULL)
    last_non_admin <- tail(non_admin, 1L)
    st_end <- d$state[last_non_admin]

    fgs_5 <- active[sh[active] & !is.na(d$sec[active]) & d$sec[active] <= WIDE_CLOCK_S]
    last_fg <- if (length(fgs_5)) tail(fgs_5, 1L) else NA_integer_

    # Determine period-ending shot outcome (if any) AND whether a team held the ball
    held <- FALSE
    held_kind <- NA_character_
    held_side <- NA_character_
    k_start <- NA_integer_
    shot_outcome <- "no_fg_5s"
    last_fg_sec <- if (!is.na(last_fg)) d$sec[last_fg] else NA_real_

    if (!is.na(last_fg)) {
      fg_sd <- d$side[last_fg]
      other_sd <- if (identical(fg_sd, "home")) "away" else "home"
      if (is_3pa[last_fg]) {
        rd <- d$dist_round[last_fg]
        shot_outcome <- paste0("3pa_", dist_band_from_round(rd))
      } else {
        shot_outcome <- "2pa"
      }
      if (identical(st_end, other_sd)) {
        non_o <- active[active >= last_fg & d$state[active] != other_sd]
        cand <- if (!length(non_o)) active[active >= last_fg & d$state[active] == other_sd]
                else active[active > tail(non_o, 1L) & d$state[active] == other_sd]
        if (length(cand)) {
          k_start <- cand[1]
          held <- TRUE
          held_kind <- "after_opp_fg"
          held_side <- other_sd
        }
      }
    } else if (st_end %in% c("home", "away")) {
      non_s <- active[d$state[active] != st_end]
      cand <- if (!length(non_s)) active else active[active > tail(non_s, 1L) & d$state[active] == st_end]
      k_start <- if (length(cand)) cand[1] else active[1]
      ft_same <- active[active >= k_start & is_ft[active] & d$side[active] == st_end & d$sec[active] <= WIDE_CLOCK_S]
      if (!length(ft_same)) {
        held <- TRUE
        held_kind <- "no_fg_5s"
        held_side <- st_end
      } else {
        shot_outcome <- "ft_only_5s"
      }
    } else {
      shot_outcome <- paste0("ended_", st_end)
    }

    # For held balls, evaluate backcourt origin & score margin at k_start
    time_left <- if (held) d$sec[k_start] else NA_real_
    orig_type <- if (held) d$type_text[k_start] else NA_character_
    orig_cat <- NA_character_; bc_orig <- NA; adv_to <- FALSE
    hold_team <- NA_character_; opp_team <- NA_character_
    sc_hold <- NA_integer_; sc_opp <- NA_integer_; margin_hold <- NA_integer_
    holder_id <- NA_character_; holder_nm <- NA_character_; holder_role <- NA_character_
    hold_text <- NA_character_

    if (held) {
      is_home <- identical(held_side, "home")
      hold_team <- if (is_home) d$home_abbr[k_start] else d$away_abbr[k_start]
      opp_team  <- if (is_home) d$away_abbr[k_start] else d$home_abbr[k_start]
      sc_hold <- if (is_home) d$home_score[k_start] else d$away_score[k_start]
      sc_opp  <- if (is_home) d$away_score[k_start] else d$home_score[k_start]
      margin_hold <- sc_hold - sc_opp

      # Check origin of k_start (note: k_start itself IS the gaining play or post-made-FG inbound!)
      sk <- d$side[k_start]
      tp <- d$type_text[k_start]
      mid_after <- if (k_start < tail(active, 1L)) (k_start + 1L):tail(active, 1L) else integer(0)
      adv_to <- (p >= 4L) && any(grepl("Timeout", d$type_text[mid_after], ignore.case = TRUE) &
                                  d$sec[mid_after] <= 120, na.rm = TRUE)
      orig_cat <- if (tp == "Defensive Rebound" && identical(sk, held_side)) "def_rebound"
        else if (tp == "Offensive Rebound" && identical(sk, held_side)) "off_rebound"
        else if (!identical(sk, held_side) && isTRUE(d$scoring_play[k_start])) "opp_score"
        else if (!identical(sk, held_side) &&
                 (grepl("Turnover", tp, fixed = TRUE) || tp %in% c("Traveling", "Offensive Foul", "Offensive Charge"))) "opp_turnover"
        else if (tp %in% c("Jumpball", "Jump Ball")) "jump_ball"
        else if (grepl("Foul|Violation|Kicked", tp, ignore.case = TRUE)) "stoppage_foul_viol"
        else "other"
      bc_orig <- (orig_cat %in% c("def_rebound", "opp_score", "opp_turnover")) && !adv_to
      hold_text <- gsub("\\s+", " ", d$text[k_start])

      if (orig_cat == "def_rebound" && !grepl("team rebound", hold_text, ignore.case = TRUE)) {
        holder_id <- d$athlete_id_1[k_start]
        holder_nm <- d$athlete_name_1[k_start]
        holder_role <- "def_rebounder"
      } else if (orig_cat == "opp_turnover" && !is.na(d$athlete_id_2[k_start]) &&
                 grepl("steals", hold_text, ignore.case = TRUE)) {
        holder_id <- d$athlete_id_2[k_start]
        holder_nm <- d$athlete_name_2[k_start]
        holder_role <- "stealer"
      }
    }

    data.frame(
      season = s, season_label = season_lbl(s), game_id = gid, game_date = gdate,
      away_team = d$away_abbr[r1], home_team = d$home_abbr[r1],
      period = p, period_group = if (p <= 3L) "Q1-Q3" else "Q4/OT",
      st_end = st_end, shot_outcome = shot_outcome, last_fg_sec = last_fg_sec,
      held = held, held_kind = held_kind, held_side = held_side,
      holding_team = hold_team, opponent_team = opp_team,
      time_left_s = time_left,
      could_attempt_0_5s = held && !is.na(time_left) && time_left >= 0.5,
      could_attempt_1_0s = held && !is.na(time_left) && time_left >= 1.0,
      could_attempt_2_0s = held && !is.na(time_left) && time_left >= 2.0,
      in_5s_window = held && !is.na(time_left) && time_left <= 5.0,
      in_3s_window = held && !is.na(time_left) && time_left <= 3.0,
      origin_type = orig_type, origin_category = orig_cat,
      timeout_advanced = adv_to, backcourt_origin = bc_orig,
      score_holding_team = sc_hold, score_opp_team = sc_opp,
      margin_holding_team = margin_hold, abs_margin = abs(margin_hold),
      margin_within_3 = if (is.na(margin_hold)) NA else abs(margin_hold) <= 3,
      holding_team_leading = if (is.na(margin_hold)) NA else margin_hold > 0,
      holder_player_id = holder_id, holder_player = holder_nm, holder_role = holder_role,
      origin_text = hold_text,
      stringsAsFactors = FALSE
    )
  })
  do.call(rbind, Filter(Negate(is.null), per_rows))
}

message(">>> [EOP] Extracting period endings and held-ball possessions...")
periods <- do.call(rbind, lapply(seasons_data, extract_periods_and_held))
held_poss <- periods[periods$could_attempt_0_5s, , drop = FALSE]
held_poss <- held_poss[order(held_poss$season, held_poss$game_date, held_poss$game_id, held_poss$period), ]
rownames(held_poss) <- NULL

# ---- 4. Hand-check sheet / verification --------------------------------------
# Deterministic targets:
#   (a) EVERY made heave (dist_round >= 36, <= 5.0 s) in 2026-27
#   (b) Deterministic random sample of 40 attempts across the 4 bands x 3 seasons
#   (c) Near-miss set of 15 items: short "Heave Jump Shot" (<36 ft) & (5.0, 5.5]s 3PA
set.seed(SEED)
made_heaves_27 <- attempts[attempts$season == CURRENT_SEASON & attempts$made & attempts$dist_round >= HEAVE_DIST_FT, ]
made_heaves_27 <- made_heaves_27[order(made_heaves_27$attempt_key), ]

# Sample 40 attempts stratified across 3 seasons x 4 bands (3 per cell = 36 + 4 additional = 40)
pool_40 <- attempts[!(attempts$attempt_key %in% made_heaves_27$attempt_key), ]
pool_40 <- pool_40[order(pool_40$attempt_key), ]
cells <- split(pool_40$attempt_key, paste(pool_40$season, pool_40$dist_band, sep = "|"))
picked_36 <- unlist(lapply(sort(names(cells)), function(k) {
  v <- sort(cells[[k]])
  sample(v, min(3L, length(v)))
}), use.names = FALSE)
rem_pool <- sort(setdiff(pool_40$attempt_key, picked_36))
extra_4 <- sample(rem_pool, HAND_RAND_N - length(picked_36))
rand40_keys <- sort(c(picked_36, extra_4))

# Near-miss / edge-case set: up to 8 short-dist "Heave Jump Shot" (<36ft) + 7 from (5.0, 5.5]s
short_heave_pool <- sort(attempts$attempt_key[attempts$is_heave_type_text & attempts$dist_round < HEAVE_DIST_FT])
near_55_pool <- sort(attempts_55$attempt_key[!attempts_55$in_5s_frame])
near_keys <- c(
  sample(short_heave_pool, min(8L, length(short_heave_pool))),
  sample(near_55_pool, min(7L, length(near_55_pool)))
)

mk_tgt <- function(keys, set_name) {
  data.frame(key = keys, set = rep(set_name, length(keys)), stringsAsFactors = FALSE)
}
hand_targets <- rbind(
  mk_tgt(made_heaves_27$attempt_key, "2027_made_heaves_all"),
  mk_tgt(rand40_keys, "random_40_across_bands_seasons"),
  mk_tgt(near_keys, "near_miss_15")
)

context_for_attempt <- function(key, set_name) {
  r <- attempts_55[attempts_55$attempt_key == key, ]
  d <- seasons_data[[as.character(r$season)]]$d
  i <- r$row_idx
  lo <- max(1L, i - 5L)
  hi <- min(nrow(d), i + 2L)
  w <- lo:hi
  w <- w[d$game_id[w] == d$game_id[i] & d$period_number[w] == d$period_number[i]]
  hdr <- sprintf("=== %s [%s] %s %s@%s P%d %s ===",
                 key, set_name, r$game_date, r$away_team, r$home_team, r$period, r$clock_display)
  rule <- sprintf("rule: team=%s shooter=%s band=%s (dist=%.1f, r=%d) made=%s origin=%s (%s, elap=%.1fs) backcourt=%s heave_rule=%s",
                  r$team, r$shooter, r$dist_band, r$dist_ft, r$dist_round, r$made,
                  r$origin_category, r$origin_type, ifelse(is.na(r$elapsed_s), -1, r$elapsed_s),
                  r$backcourt_origin, r$nba_heave_rule_eligible)
  lines <- sprintf("  %s clk=%6s tm=%-3s sh=%s sc=%s pa=%s (%4.1f,%4.1f->%.1f) %-24s | %s",
                   ifelse(w == i, ">>", "  "), d$clock_display_value[w],
                   ifelse(is.na(d$side[w]), "NA", ifelse(d$side[w] == "home", d$home_abbr[w], d$away_abbr[w])),
                   ifelse(d$shooting_play[w], "T", "F"), ifelse(d$scoring_play[w], "T", "F"),
                   ifelse(is.na(d$points_attempted[w]), "-", as.character(d$points_attempted[w])),
                   d$x_ft[w], d$y_ft[w], d$dist_ft[w],
                   substr(d$type_text[w], 1, 24), gsub("\\s+", " ", d$text[w]))
  c(hdr, rule, lines, "")
}

sheet_path <- Sys.getenv("EOP_HANDCHECK_SHEET", "")
if (nzchar(sheet_path)) {
  lines <- unlist(mapply(context_for_attempt, hand_targets$key, hand_targets$set,
                         SIMPLIFY = FALSE, USE.NAMES = FALSE))
  writeLines(lines, sheet_path)
  write.csv(hand_targets, sub("\\.txt$", "_targets.csv", sheet_path), row.names = FALSE)
  message(">>> [EOP] Hand-check sheet written to ", sheet_path, " (", nrow(hand_targets), " items). Stopping.")
  quit(save = "no", status = 0L)
}

if (!file.exists(HANDCHECK_CSV)) {
  stop("Hand-check CSV not found: ", HANDCHECK_CSV,
       ". Generate sheet with EOP_HANDCHECK_SHEET first and record verdicts.")
}
hc <- read.csv(HANDCHECK_CSV, stringsAsFactors = FALSE)
need_hc <- c("key", "set", "verdict_3pa", "verdict_dist_band", "verdict_backcourt", "note")
if (!all(need_hc %in% names(hc))) stop("Hand-check CSV missing columns: ", paste(setdiff(need_hc, names(hc)), collapse = ", "))
miss_hc <- setdiff(paste(hand_targets$set, hand_targets$key), paste(hc$set, hc$key))
if (length(miss_hc)) stop(length(miss_hc), " hand-check targets lack verdicts, e.g. ", miss_hc[1])

hc_m <- merge(hand_targets, hc, by = c("key", "set"), all.x = TRUE)
hc_m <- merge(hc_m, attempts_55[, c("attempt_key", "season", "dist_band", "backcourt_origin",
                                    "clock_s", "in_5s_frame", "dist_ft", "text")],
              by.x = "key", by.y = "attempt_key", all.x = TRUE)
hc_summary <- do.call(rbind, lapply(split(hc_m, hc_m$set), function(h) {
  n <- nrow(h)
  n_3pa_ok   <- sum(h$verdict_3pa == "yes")
  n_dist_jud <- sum(h$verdict_dist_band != "unclear")
  n_dist_err <- sum(h$verdict_dist_band != "unclear" & h$verdict_dist_band != h$dist_band)
  n_bc_jud   <- sum(h$verdict_backcourt != "unclear")
  n_bc_err   <- sum(h$verdict_backcourt != "unclear" &
                    ((h$verdict_backcourt == "yes") != h$backcourt_origin))
  data.frame(
    set = h$set[1], checked = n,
    three_pa_confirmed = n_3pa_ok,
    dist_judged = n_dist_jud, dist_unclear = sum(h$verdict_dist_band == "unclear"),
    dist_errors = n_dist_err,
    dist_error_rate_pct = if (n_dist_jud) round(100 * n_dist_err / n_dist_jud, 2) else NA_real_,
    backcourt_judged = n_bc_jud, backcourt_unclear = sum(h$verdict_backcourt == "unclear"),
    backcourt_errors = n_bc_err,
    backcourt_error_rate_pct = if (n_bc_jud) round(100 * n_bc_err / n_bc_jud, 2) else NA_real_,
    stringsAsFactors = FALSE
  )
}))
rownames(hc_summary) <- NULL

# ---- 5. Q1: Attempt vs Hold rates --------------------------------------------
message(">>> [EOP] Computing Q1 attempt vs hold & Q2 PPA with ", N_BOOT, " bootstrap resamples...")

# For Q1-Q3 period-level & opportunity-level analysis
# Wait: an opportunity in Q1-Q3 with 1.0..5.0s left where a team either shot or held:
#   - Any period-ending 3PA/2PA in <= 5.0s that had backcourt_origin == TRUE & origin_clock_s in [1.0, 5.0]
#   - OR any period-ending held ball >= 1.0s & <= 5.0s & backcourt_origin == TRUE
# Let's build a game-level summary table for Q1-Q3 and Q4/OT so game-block bootstrap is exact!
build_game_summary <- function(s) {
  d <- seasons_data[[as.character(s)]]$d
  g_ids <- sort(unique(d$game_id))
  att_s <- attempts[attempts$season == s, ]
  per_s <- periods[periods$season == s, ]
  hld_s <- held_poss[held_poss$season == s, ]

  cnt_g <- function(ids) as.numeric(table(factor(ids, levels = g_ids)))

  # Q1-Q3 counts
  aq <- att_s[att_s$period_group == "Q1-Q3", ]
  pq <- per_s[per_s$period_group == "Q1-Q3", ]
  hq <- hld_s[hld_s$period_group == "Q1-Q3", ]

  # Late backcourt opportunities in Q1-Q3 (origin_clock_s in [1.0, 5.0] and backcourt_origin)
  # Combine backcourt-origin shots (using all FGA <= 5s from periods where shot_outcome != no_fg_5s, OR from attempts + 2PA!)
  # Let's get all Q1-Q3 FGAs <= 5.0s from d directly to include 2PAs with backcourt_origin in [1.0, 5.0]s!
  sh <- d$shooting_play & !startsWith(as.character(d$type_text), "Free Throw")
  fg_q13_5 <- which(sh & d$period_number <= 3L & !is.na(d$sec) & d$sec <= WIDE_CLOCK_S)
  gp_ranges <- split(seq_len(nrow(d)), paste(d$game_id, d$period_number, sep = ":"))
  opp_rows <- lapply(fg_q13_5, function(i) {
    w <- gp_ranges[[paste(d$game_id[i], d$period_number[i], sep = ":")]]
    or <- classify_origin(d, i, d$side[i], w)
    if (!or$backcourt_origin || is.na(or$origin_clock_s) || or$origin_clock_s < HELD_PRIMARY_S || or$origin_clock_s > WIDE_CLOCK_S) {
      return(NULL)
    }
    is3 <- d$points_attempted[i] %in% 3
    rd <- d$dist_round[i]
    kind <- if (!is3) "two_pa" else if (rd >= HEAVE_DIST_FT) "heave_36plus" else "closer_3pa"
    data.frame(game_id = d$game_id[i], kind = kind, in_3s_orig = or$origin_clock_s <= HEAVE_CLOCK_S,
               stringsAsFactors = FALSE)
  })
  opp_shots <- do.call(rbind, Filter(Negate(is.null), opp_rows))
  if (is.null(opp_shots)) opp_shots <- data.frame(game_id = character(0), kind = character(0), in_3s_orig = logical(0))
  hq_bc <- hq[hq$could_attempt_1_0s & hq$in_5s_window & hq$backcourt_origin, ]

  # Q4/OT counts
  a4 <- att_s[att_s$period_group == "Q4/OT", ]
  h4 <- hld_s[hld_s$period_group == "Q4/OT", ]

  data.frame(
    season = s,
    game_id = g_ids,
    q13_periods = cnt_g(pq$game_id),
    q13_eop3 = cnt_g(aq$game_id),
    q13_heave_36plus = cnt_g(aq$game_id[aq$dist_round >= HEAVE_DIST_FT]),
    q13_heave_36_46  = cnt_g(aq$game_id[aq$dist_band == "heave"]),
    q13_backcourt_47 = cnt_g(aq$game_id[aq$dist_band == "backcourt"]),
    q13_deep_28_35   = cnt_g(aq$game_id[aq$dist_band == "deep_three"]),
    q13_normal_le27  = cnt_g(aq$game_id[aq$dist_band == "normal_three"]),
    q13_rule_elig    = cnt_g(aq$game_id[aq$nba_heave_rule_eligible]),
    q13_held_1s      = cnt_g(hq$game_id[hq$could_attempt_1_0s]),
    q13_held_1_5s    = cnt_g(hq$game_id[hq$could_attempt_1_0s & hq$in_5s_window]),
    q13_held_0_5s    = cnt_g(hq$game_id[hq$could_attempt_0_5s]),
    q13_held_2s      = cnt_g(hq$game_id[hq$could_attempt_2_0s]),
    # Late backcourt opportunities (origin 1.0..5.0s)
    bc_opp_heave     = cnt_g(opp_shots$game_id[opp_shots$kind == "heave_36plus"]),
    bc_opp_closer3   = cnt_g(opp_shots$game_id[opp_shots$kind == "closer_3pa"]),
    bc_opp_2pa       = cnt_g(opp_shots$game_id[opp_shots$kind == "two_pa"]),
    bc_opp_held      = cnt_g(hq_bc$game_id),
    # Strict 1.0..3.0s backcourt opportunities
    bc3_opp_heave    = cnt_g(opp_shots$game_id[opp_shots$kind == "heave_36plus" & opp_shots$in_3s_orig]),
    bc3_opp_closer3  = cnt_g(opp_shots$game_id[opp_shots$kind == "closer_3pa" & opp_shots$in_3s_orig]),
    bc3_opp_2pa      = cnt_g(opp_shots$game_id[opp_shots$kind == "two_pa" & opp_shots$in_3s_orig]),
    bc3_opp_held     = cnt_g(hq_bc$game_id[hq_bc$in_3s_window]),
    # Q4/OT controls
    q4_periods       = cnt_g(per_s$game_id[per_s$period_group == "Q4/OT"]),
    q4_heave_36plus  = cnt_g(a4$game_id[a4$dist_round >= HEAVE_DIST_FT]),
    q4_heave_le3s    = cnt_g(a4$game_id[a4$dist_round >= HEAVE_DIST_FT & a4$in_3s_cutoff]),
    q4_held_1s       = cnt_g(h4$game_id[h4$could_attempt_1_0s]),
    q4_held_1s_w3    = cnt_g(h4$game_id[h4$could_attempt_1_0s & h4$margin_within_3]),
    q4_held_1s_gt3   = cnt_g(h4$game_id[h4$could_attempt_1_0s & !h4$margin_within_3]),
    stringsAsFactors = FALSE
  )
}

gf_list <- lapply(SEASONS, build_game_summary)
names(gf_list) <- as.character(SEASONS)

summarize_q1_q4 <- function(g, label) {
  n_g <- nrow(g)
  tot_bc5 <- g$bc_opp_heave + g$bc_opp_closer3 + g$bc_opp_2pa + g$bc_opp_held
  tot_bc3 <- g$bc3_opp_heave + g$bc3_opp_closer3 + g$bc3_opp_2pa + g$bc3_opp_held
  hh5 <- g$q13_heave_36plus + g$q13_held_1_5s
  hh_all <- g$q13_heave_36plus + g$q13_held_1s

  ci_pct <- function(num, den) {
    dr <- boot_ratio_draws(num, den, 100)
    list(count = sum(num), denom = sum(den), pct = 100 * sum(num) / sum(den), ci = q95(dr), draws = dr)
  }
  ci_per100 <- function(num, den = rep(1, n_g)) {
    dr <- boot_ratio_draws(num, den, 100)
    list(count = sum(num), denom = sum(den), per_100 = 100 * sum(num) / sum(den), ci = q95(dr), draws = dr)
  }

  list(
    label = label,
    games = n_g,
    q13_periods = sum(g$q13_periods),
    q4_periods = sum(g$q4_periods),
    # Q1-Q3 volume per 100 games
    q13_eop3_per100g = ci_per100(g$q13_eop3),
    q13_normal_per100g = ci_per100(g$q13_normal_le27),
    q13_deep_per100g = ci_per100(g$q13_deep_28_35),
    q13_heave_36_46_per100g = ci_per100(g$q13_heave_36_46),
    q13_backcourt_47_per100g = ci_per100(g$q13_backcourt_47),
    q13_heave_36plus_per100g = ci_per100(g$q13_heave_36plus),
    q13_rule_elig_per100g = ci_per100(g$q13_rule_elig),
    q13_held_1s_per100g = ci_per100(g$q13_held_1s),
    q13_held_1_5s_per100g = ci_per100(g$q13_held_1_5s),
    q13_held_0_5s_per100g = ci_per100(g$q13_held_0_5s),
    q13_held_2s_per100g = ci_per100(g$q13_held_2s),
    # Q1-Q3 shares in backcourt 1-5s opportunities
    bc5_total = sum(tot_bc5),
    bc5_heave_pct = ci_pct(g$bc_opp_heave, tot_bc5),
    bc5_closer3_pct = ci_pct(g$bc_opp_closer3, tot_bc5),
    bc5_2pa_pct = ci_pct(g$bc_opp_2pa, tot_bc5),
    bc5_held_pct = ci_pct(g$bc_opp_held, tot_bc5),
    # Strict 1-3s backcourt opportunities
    bc3_total = sum(tot_bc3),
    bc3_heave_pct = ci_pct(g$bc3_opp_heave, tot_bc3),
    bc3_closer3_pct = ci_pct(g$bc3_opp_closer3, tot_bc3),
    bc3_2pa_pct = ci_pct(g$bc3_opp_2pa, tot_bc3),
    bc3_held_pct = ci_pct(g$bc3_opp_held, tot_bc3),
    # Heaves vs Held (1-5s and all >=1s)
    heaves_vs_held_1_5s_pct = ci_pct(g$q13_heave_36plus, hh5),
    heaves_vs_held_all_1s_pct = ci_pct(g$q13_heave_36plus, hh_all),
    # Q4/OT controls
    q4_heave_36plus_per100g = ci_per100(g$q4_heave_36plus),
    q4_heave_le3s_per100g = ci_per100(g$q4_heave_le3s),
    q4_held_1s_per100g = ci_per100(g$q4_held_1s),
    q4_held_1s_within3 = sum(g$q4_held_1s_w3),
    q4_held_1s_gt3 = sum(g$q4_held_1s_gt3)
  )
}

set.seed(SEED)
q1_q4_by_season <- lapply(SEASONS, function(s) summarize_q1_q4(gf_list[[as.character(s)]], season_lbl(s)))
names(q1_q4_by_season) <- as.character(SEASONS)
q1_q4_after_pool <- summarize_q1_q4(rbind(gf_list[["2026"]], gf_list[["2027"]]), "2025-27 after")

# Before vs After ratios (2025-26 vs 2024-25, 2026-27 vs 2024-25)
ratio_ci <- function(a, b) {
  list(ratio = mean(a, na.rm = TRUE) / mean(b, na.rm = TRUE), ci = q95(a / b))
}
before_after_ratios <- list(
  q13_rule_elig_26_vs_25 = list(
    ratio = q1_q4_by_season[["2026"]]$q13_rule_elig_per100g$per_100 / q1_q4_by_season[["2025"]]$q13_rule_elig_per100g$per_100,
    ci = q95(q1_q4_by_season[["2026"]]$q13_rule_elig_per100g$draws / q1_q4_by_season[["2025"]]$q13_rule_elig_per100g$draws)
  ),
  q13_rule_elig_27_vs_25 = list(
    ratio = q1_q4_by_season[["2027"]]$q13_rule_elig_per100g$per_100 / q1_q4_by_season[["2025"]]$q13_rule_elig_per100g$per_100,
    ci = q95(q1_q4_by_season[["2027"]]$q13_rule_elig_per100g$draws / q1_q4_by_season[["2025"]]$q13_rule_elig_per100g$draws)
  ),
  q13_backcourt_47_26_vs_25 = list(
    ratio = q1_q4_by_season[["2026"]]$q13_backcourt_47_per100g$per_100 / q1_q4_by_season[["2025"]]$q13_backcourt_47_per100g$per_100,
    ci = q95(q1_q4_by_season[["2026"]]$q13_backcourt_47_per100g$draws / q1_q4_by_season[["2025"]]$q13_backcourt_47_per100g$draws)
  ),
  q13_held_1_5s_26_vs_25 = list(
    ratio = q1_q4_by_season[["2026"]]$q13_held_1_5s_per100g$per_100 / q1_q4_by_season[["2025"]]$q13_held_1_5s_per100g$per_100,
    ci = q95(q1_q4_by_season[["2026"]]$q13_held_1_5s_per100g$draws / q1_q4_by_season[["2025"]]$q13_held_1_5s_per100g$draws)
  ),
  q13_normal_26_vs_25 = list(
    ratio = q1_q4_by_season[["2026"]]$q13_normal_per100g$per_100 / q1_q4_by_season[["2025"]]$q13_normal_per100g$per_100,
    ci = q95(q1_q4_by_season[["2026"]]$q13_normal_per100g$draws / q1_q4_by_season[["2025"]]$q13_normal_per100g$draws)
  ),
  q4_heave_36plus_26_vs_25 = list(
    ratio = q1_q4_by_season[["2026"]]$q4_heave_36plus_per100g$per_100 / q1_q4_by_season[["2025"]]$q4_heave_36plus_per100g$per_100,
    ci = q95(q1_q4_by_season[["2026"]]$q4_heave_36plus_per100g$draws / q1_q4_by_season[["2025"]]$q4_heave_36plus_per100g$draws)
  )
)
# Strip large draw vectors before saving JSON
strip_draws <- function(x) {
  if (!is.list(x)) return(x)
  x$draws <- NULL
  lapply(x, strip_draws)
}
q1_q4_by_season_clean <- lapply(q1_q4_by_season, strip_draws)
q1_q4_after_pool_clean <- strip_draws(q1_q4_after_pool)

# ---- 6. Q2: Make rates & Points per attempt (by band, period, margin) -------
ppa_stats <- function(df, label) {
  n <- nrow(df)
  if (!n) return(data.frame(group = label, n = 0L, made = 0L, fg_pct = NA_real_, fg_lo = NA_real_, fg_hi = NA_real_,
                            ppa = NA_real_, ppa_lo = NA_real_, ppa_hi = NA_real_,
                            wilson_lo = NA_real_, wilson_hi = NA_real_, and_ones = 0L, stringsAsFactors = FALSE))
  k <- sum(df$made)
  # Game-block bootstrap over games in df (include games with attempts; cluster by game_id)
  by_g <- split(df$made, paste(df$season, df$game_id))
  mk_g <- vapply(by_g, sum, numeric(1))
  at_g <- vapply(by_g, length, numeric(1))
  dr <- boot_ratio_draws(mk_g, at_g, 1)
  ci_fg <- q95(dr)
  w_ci <- wilson(k, n)
  data.frame(
    group = label, n = n, made = k,
    fg_pct = round(100 * k / n, 2), fg_lo = round(100 * ci_fg[1], 2), fg_hi = round(100 * ci_fg[2], 2),
    ppa = round(3 * k / n, 3), ppa_lo = round(3 * ci_fg[1], 3), ppa_hi = round(3 * ci_fg[2], 3),
    wilson_lo = round(100 * w_ci[1], 2), wilson_hi = round(100 * w_ci[2], 2),
    and_ones = sum(df$and_one_ft),
    stringsAsFactors = FALSE
  )
}

BANDS <- c("normal_three", "deep_three", "heave", "backcourt")
set.seed(SEED)
ppa_rows <- list()
for (s_nm in c(as.character(SEASONS), "all_3_seasons", "2026_27_after")) {
  sub <- if (s_nm == "all_3_seasons") attempts
         else if (s_nm == "2026_27_after") attempts[attempts$season %in% c(2026L, 2027L), ]
         else attempts[attempts$season == as.integer(s_nm), ]
  lbl_s <- if (s_nm == "all_3_seasons") "All 3 seasons (2024-27)"
           else if (s_nm == "2026_27_after") "After rule (2025-27)"
           else season_lbl(as.integer(s_nm))

  # Q1-Q3 by band + 36+ combined + all bands
  q13_sub <- sub[sub$period_group == "Q1-Q3", ]
  for (b in BANDS) {
    ppa_rows[[length(ppa_rows) + 1L]] <- cbind(season = lbl_s, period_group = "Q1-Q3", margin_split = "all",
                                               ppa_stats(q13_sub[q13_sub$dist_band == b, ], b))
  }
  ppa_rows[[length(ppa_rows) + 1L]] <- cbind(season = lbl_s, period_group = "Q1-Q3", margin_split = "all",
                                             ppa_stats(q13_sub[q13_sub$dist_round >= HEAVE_DIST_FT, ], "all_36plus"))
  ppa_rows[[length(ppa_rows) + 1L]] <- cbind(season = lbl_s, period_group = "Q1-Q3", margin_split = "all",
                                             ppa_stats(q13_sub[q13_sub$nba_heave_rule_eligible, ], "nba_rule_eligible"))
  ppa_rows[[length(ppa_rows) + 1L]] <- cbind(season = lbl_s, period_group = "Q1-Q3", margin_split = "all",
                                             ppa_stats(q13_sub, "all_3pa_le5s"))

  # Q4/OT overall and split by <= 3 pts vs > 3 pts
  q4_sub <- sub[sub$period_group == "Q4/OT", ]
  for (ms in c("all", "within_3", "gt_3")) {
    q4m <- if (ms == "all") q4_sub else if (ms == "within_3") q4_sub[q4_sub$margin_within_3, ] else q4_sub[!q4_sub$margin_within_3, ]
    for (b in BANDS) {
      ppa_rows[[length(ppa_rows) + 1L]] <- cbind(season = lbl_s, period_group = "Q4/OT", margin_split = ms,
                                                 ppa_stats(q4m[q4m$dist_band == b, ], b))
    }
    ppa_rows[[length(ppa_rows) + 1L]] <- cbind(season = lbl_s, period_group = "Q4/OT", margin_split = ms,
                                               ppa_stats(q4m[q4m$dist_round >= HEAVE_DIST_FT, ], "all_36plus"))
    ppa_rows[[length(ppa_rows) + 1L]] <- cbind(season = lbl_s, period_group = "Q4/OT", margin_split = ms,
                                               ppa_stats(q4m, "all_3pa_le5s"))
  }
}
ppa_table <- do.call(rbind, ppa_rows)

# Q4/OT held-ball split by margin <=3 vs >3 and leading vs trailing/tied
q4_held_split <- do.call(rbind, lapply(SEASONS, function(s) {
  h <- held_poss[held_poss$season == s & held_poss$period_group == "Q4/OT" & held_poss$could_attempt_1_0s, ]
  do.call(rbind, lapply(c("within_3", "gt_3"), function(ms) {
    sub <- if (ms == "within_3") h[h$margin_within_3, ] else h[!h$margin_within_3, ]
    data.frame(
      season = season_lbl(s), margin_split = ms, n = nrow(sub),
      leading = sum(sub$holding_team_leading), tied_or_trailing = sum(!sub$holding_team_leading),
      tied = sum(sub$margin_holding_team == 0), trailing = sum(sub$margin_holding_team < 0),
      stringsAsFactors = FALSE
    )
  }))
}))

# ---- 7. Sensitivity checks (+/- 0.5s clock & distance boundary) --------------
clock_sensitivity <- do.call(rbind, lapply(SEASONS, function(s) {
  a <- attempts_55[attempts_55$season == s & attempts_55$period_group == "Q1-Q3", ]
  q4 <- attempts_55[attempts_55$season == s & attempts_55$period_group == "Q4/OT", ]
  data.frame(
    season = season_lbl(s),
    q13_36plus_le_2_5s = sum(a$clock_s <= 2.5 & a$dist_round >= HEAVE_DIST_FT),
    q13_36plus_le_3_0s = sum(a$clock_s <= 3.0 & a$dist_round >= HEAVE_DIST_FT),
    q13_36plus_le_3_5s = sum(a$clock_s <= 3.5 & a$dist_round >= HEAVE_DIST_FT),
    q13_36plus_le_4_5s = sum(a$clock_s <= 4.5 & a$dist_round >= HEAVE_DIST_FT),
    q13_36plus_le_5_0s = sum(a$clock_s <= 5.0 & a$dist_round >= HEAVE_DIST_FT),
    q13_36plus_le_5_5s = sum(a$clock_s <= 5.5 & a$dist_round >= HEAVE_DIST_FT),
    q13_all3pa_le_4_5s = sum(a$clock_s <= 4.5),
    q13_all3pa_le_5_0s = sum(a$clock_s <= 5.0),
    q13_all3pa_le_5_5s = sum(a$clock_s <= 5.5),
    q4_all3pa_le_4_5s  = sum(q4$clock_s <= 4.5),
    q4_all3pa_le_5_0s  = sum(q4$clock_s <= 5.0),
    q4_all3pa_le_5_5s  = sum(q4$clock_s <= 5.5),
    dist_36plus_round  = sum(a$clock_s <= 3.0 & a$dist_round >= 36),
    dist_35_75_plus    = sum(a$clock_s <= 3.0 & a$dist_ft >= 35.75),
    dist_36_0_plus     = sum(a$clock_s <= 3.0 & a$dist_ft >= 36.0),
    stringsAsFactors = FALSE
  )
}))

# ---- 8. Q3: Who takes vs declines & Split-half reliability -----------------
message(">>> [EOP] Running split-half reliability (", N_BOOT, " resamples)...")

build_player_games <- function(s) {
  d <- seasons_data[[as.character(s)]]$d
  ids <- rbind(
    data.frame(game_id = d$game_id, pid = d$athlete_id_1, date = d$game_date, stringsAsFactors = FALSE),
    data.frame(game_id = d$game_id, pid = d$athlete_id_2, date = d$game_date, stringsAsFactors = FALSE),
    data.frame(game_id = d$game_id, pid = d$athlete_id_3, date = d$game_date, stringsAsFactors = FALSE)
  )
  ids <- ids[!is.na(ids$pid) & nzchar(ids$pid) & ids$pid != "NA", ]
  pg <- ids[!duplicated(ids[, c("game_id", "pid")]), ]
  pk <- paste(pg$game_id, pg$pid)

  att_s <- attempts[attempts$season == s & attempts$period_group == "Q1-Q3", ]
  hv <- att_s[att_s$dist_round >= HEAVE_DIST_FT, ]
  tab_a <- function(sub) {
    t <- table(paste(sub$game_id, sub$shooter_id))
    v <- as.numeric(t[pk]); v[is.na(v)] <- 0; v
  }
  pg$heaves <- tab_a(hv)
  pg$eop3   <- tab_a(att_s)

  # Player defensive-rebound holds in Q1-Q3 [1.0, 5.0]s
  hld_p <- held_poss[held_poss$season == s & held_poss$period_group == "Q1-Q3" &
                     held_poss$could_attempt_1_0s & held_poss$in_5s_window &
                     held_poss$holder_role %in% "def_rebounder", ]
  th <- table(paste(hld_p$game_id, hld_p$holder_player_id))
  vh <- as.numeric(th[pk]); vh[is.na(vh)] <- 0
  pg$def_reb_held <- vh

  pg$season <- s
  pg$unit <- paste(s, pg$pid, sep = "_")
  pg <- pg[order(pg$unit, pg$date, pg$game_id), ]
  pg$k <- ave(seq_len(nrow(pg)), pg$unit, FUN = seq_along)
  pg$half <- ifelse(pg$k %% 2L == 1L, "A", "B")
  pg
}

build_team_games <- function(s) {
  d <- seasons_data[[as.character(s)]]$d
  g_meta <- d[!duplicated(d$game_id), c("game_id", "game_date", "home_abbr", "away_abbr")]
  tg <- rbind(
    data.frame(game_id = g_meta$game_id, date = g_meta$game_date, team = g_meta$home_abbr, stringsAsFactors = FALSE),
    data.frame(game_id = g_meta$game_id, date = g_meta$game_date, team = g_meta$away_abbr, stringsAsFactors = FALSE)
  )
  tk <- paste(tg$game_id, tg$team)
  att_s <- attempts[attempts$season == s & attempts$period_group == "Q1-Q3", ]
  hv <- att_s[att_s$dist_round >= HEAVE_DIST_FT, ]
  hld_s <- held_poss[held_poss$season == s & held_poss$period_group == "Q1-Q3", ]

  tab_t <- function(gids, tms) {
    t <- table(paste(gids, tms))
    v <- as.numeric(t[tk]); v[is.na(v)] <- 0; v
  }
  tg$heaves <- tab_t(hv$game_id, hv$team)
  tg$eop3   <- tab_t(att_s$game_id, att_s$team)
  tg$held_1s <- tab_t(hld_s$game_id[hld_s$could_attempt_1_0s], hld_s$holding_team[hld_s$could_attempt_1_0s])
  tg$held_1_5s <- tab_t(hld_s$game_id[hld_s$could_attempt_1_0s & hld_s$in_5s_window],
                        hld_s$holding_team[hld_s$could_attempt_1_0s & hld_s$in_5s_window])
  tg$heave_plus_held5 <- tg$heaves + tg$held_1_5s
  tg$season <- s
  tg$unit <- paste(s, tg$team, sep = "_")
  tg <- tg[order(tg$unit, tg$date, tg$game_id), ]
  tg$k <- ave(seq_len(nrow(tg)), tg$unit, FUN = seq_along)
  tg$half <- ifelse(tg$k %% 2L == 1L, "A", "B")
  tg
}

wcor <- function(a, b, w) {
  sw <- sum(w); if (sw <= 0) return(NA_real_)
  ma <- sum(w * a) / sw; mb <- sum(w * b) / sw
  va <- sum(w * (a - ma)^2); vb <- sum(w * (b - mb)^2)
  if (va <= 0 || vb <= 0) return(NA_real_)
  sum(w * (a - ma) * (b - mb)) / sqrt(va * vb)
}
sb <- function(r) 2 * r / (1 + r)
first_cross <- function(grid, v, bar) { i <- which(!is.na(v) & v >= bar); if (length(i)) grid[i[1]] else NA_real_ }

run_reliability_suite <- function(df, measure, den_col = NULL, grid = GRID_GAMES,
                                  season_center = FALSE, seed_offset = 0L) {
  units <- sort(unique(df$unit))
  U <- length(units)
  set.seed(SEED + seed_offset)
  boot_w <- t(vapply(seq_len(N_BOOT), function(b) tabulate(sample.int(U, U, replace = TRUE), U), numeric(U)))

  unit_seasons <- sub("_.*", "", units)

  half_vals <- function(n) {
    vals <- lapply(c("A", "B"), function(h) {
      x <- df[df$half == h, ]
      x$j <- ave(seq_len(nrow(x)), x$unit, FUN = seq_along)
      x <- x[x$j <= n, ]
      cnt <- tapply(x$j, x$unit, max)
      num <- tapply(x[[measure]], x$unit, sum)
      den <- if (is.null(den_col)) cnt else tapply(x[[den_col]], x$unit, sum)
      v <- rep(NA_real_, U); names(v) <- units
      common <- names(cnt)[cnt >= n & den > 0]
      v[common] <- num[common] / den[common]
      if (season_center) {
        for (sn in unique(unit_seasons)) {
          idx_s <- unit_seasons == sn & is.finite(v)
          if (sum(idx_s) > 1L) v[idx_s] <- v[idx_s] - mean(v[idx_s])
        }
      }
      v
    })
    list(A = vals[[1]], B = vals[[2]])
  }

  # Rest-of-season check (first n games vs remaining games >= n)
  ros_r <- function(n) {
    if (season_center) return(NA_real_)
    tot <- tapply(df$k, df$unit, max)
    keep <- names(tot)[tot >= 2L * n]
    if (length(keep) < MIN_UNITS) return(NA_real_)
    sub <- df[df$unit %in% keep, ]
    f <- sub[sub$k <= n, ]; r <- sub[sub$k > n, ]
    num_f <- tapply(f[[measure]], f$unit, sum)
    den_f <- if (is.null(den_col)) tapply(f$k, f$unit, length) else tapply(f[[den_col]], f$unit, sum)
    num_r <- tapply(r[[measure]], r$unit, sum)
    den_r <- if (is.null(den_col)) tapply(r$k, r$unit, length) else tapply(r[[den_col]], r$unit, sum)
    vf <- num_f[keep] / den_f[keep]; vr <- num_r[keep] / den_r[keep]
    ok <- is.finite(vf) & is.finite(vr)
    if (sum(ok) < MIN_UNITS) return(NA_real_)
    suppressWarnings(cor(vf[ok], vr[ok]))
  }

  boot_mat <- matrix(NA_real_, nrow = length(grid), ncol = N_BOOT)
  curve_rows <- list()
  for (gi in seq_along(grid)) {
    n <- grid[gi]
    hv <- half_vals(n)
    ok <- is.finite(hv$A) & is.finite(hv$B)
    nu <- sum(ok)
    if (nu < MIN_UNITS) next
    a <- hv$A[ok]; b <- hv$B[ok]
    r <- suppressWarnings(cor(a, b))
    bw <- boot_w[, ok, drop = FALSE]
    rb <- apply(bw, 1, function(w) wcor(a, b, w))
    boot_mat[gi, ] <- rb
    ci <- q95(rb)
    ci_sb <- q95(sb(rb))
    curve_rows[[length(curve_rows) + 1L]] <- data.frame(
      n = n, units = nu, r = round(r, 4), r_lo = round(ci[1], 4), r_hi = round(ci[2], 4),
      sb = round(sb(r), 4), sb_lo = round(ci_sb[1], 4), sb_hi = round(ci_sb[2], 4),
      ros_r = round(ros_r(n), 4),
      zero_both_share = round(mean(a == 0 & b == 0), 4),
      stringsAsFactors = FALSE
    )
  }
  curve <- if (length(curve_rows)) do.call(rbind, curve_rows) else data.frame()
  cross_info <- function(bar) {
    if (!nrow(curve)) return(list(bar = bar, n = NA_real_, lo = NA_real_, hi = NA_real_, share_not_reached = 1))
    pt <- first_cross(curve$n, curve$r, bar)
    bc <- apply(boot_mat, 2, function(col) {
      i <- which(!is.na(col) & col >= bar)
      if (length(i)) grid[i[1]] else Inf
    })
    qs <- if (sum(is.finite(bc)) >= 10L) unname(quantile(bc, c(0.025, 0.975), type = 1)) else c(Inf, Inf)
    list(bar = bar, n = if (is.finite(pt)) pt else NULL,
         lo = if (is.finite(qs[1])) qs[1] else NULL,
         hi = if (is.finite(qs[2])) qs[2] else NULL,
         share_not_reached = round(mean(!is.finite(bc)), 4))
  }
  cr_r <- cross_info(BAR_RANKED); cr_e <- cross_info(BAR_EARLY)
  max_r <- if (nrow(curve)) max(curve$r, na.rm = TRUE) else NA_real_
  verdict <- if (!is.null(cr_r$n)) "rank / show" else if (!is.null(cr_e$n)) "early read" else "do not rank (hidden)"
  # Between-unit vs within-unit variance decomposition at largest grid point with >= MIN_UNITS
  var_split <- NULL
  if (nrow(curve)) {
    n_max <- max(curve$n)
    hv <- half_vals(n_max)
    ok <- is.finite(hv$A) & is.finite(hv$B)
    a <- hv$A[ok]; b <- hv$B[ok]
    m <- 0.5 * (a + b)
    var_tot <- var(m)
    var_noise <- 0.25 * var(a - b)
    cov_ab <- cov(a, b)
    var_split <- list(
      n_per_half = n_max,
      units = sum(ok),
      var_total_2n = signif(var_tot, 4),
      var_between_signal = signif(cov_ab, 4),
      var_within_noise_2n = signif(var_noise, 4),
      between_share_of_total_pct = if (var_tot > 0) round(100 * max(0, cov_ab) / var_tot, 1) else NA_real_,
      noise_share_of_total_pct = if (var_tot > 0) round(100 * min(1, var_noise / var_tot), 1) else NA_real_
    )
  }
  list(curve = curve, cross_ranked = cr_r, cross_early = cr_e, max_r = max_r,
       variance_split_at_max_n = var_split, verdict = verdict)
}

pg_list <- lapply(SEASONS_DONE, build_player_games)
names(pg_list) <- as.character(SEASONS_DONE)
pg_pool <- do.call(rbind, pg_list)

tg_list <- lapply(SEASONS_DONE, build_team_games)
names(tg_list) <- as.character(SEASONS_DONE)
tg_pool <- do.call(rbind, tg_list)

rel <- list(
  player_heaves_per_game_pooled = run_reliability_suite(pg_pool, "heaves", NULL, GRID_GAMES, FALSE, 1L),
  player_heaves_per_game_2025   = run_reliability_suite(pg_list[["2025"]], "heaves", NULL, GRID_GAMES, FALSE, 2L),
  player_heaves_per_game_2026   = run_reliability_suite(pg_list[["2026"]], "heaves", NULL, GRID_GAMES, FALSE, 3L),
  player_heaves_per_game_centered = run_reliability_suite(pg_pool, "heaves", NULL, GRID_GAMES, TRUE, 4L),
  player_eop3_per_game_pooled   = run_reliability_suite(pg_pool, "eop3", NULL, GRID_GAMES, FALSE, 5L),
  team_heaves_per_game_pooled   = run_reliability_suite(tg_pool, "heaves", NULL, GRID_GAMES, FALSE, 6L),
  team_heaves_per_game_centered = run_reliability_suite(tg_pool, "heaves", NULL, GRID_GAMES, TRUE, 7L),
  team_heaves_per_game_2026     = run_reliability_suite(tg_list[["2026"]], "heaves", NULL, GRID_GAMES, FALSE, 8L),
  team_held_1s_per_game_centered = run_reliability_suite(tg_pool, "held_1s", NULL, GRID_GAMES, TRUE, 9L),
  team_held_1s_per_game_2026    = run_reliability_suite(tg_list[["2026"]], "held_1s", NULL, GRID_GAMES, FALSE, 10L),
  team_heave_rate_centered      = run_reliability_suite(tg_pool, "heaves", "heave_plus_held5", GRID_GAMES, TRUE, 11L),
  team_heave_rate_pooled        = run_reliability_suite(tg_pool, "heaves", "heave_plus_held5", GRID_GAMES, FALSE, 12L)
)

# Current season (2026-27) max games played and player/team plain counts
cur_pg <- build_player_games(CURRENT_SEASON)
cur_max_gp <- max(table(cur_pg$pid))

# Plain count summaries (no heave make rate ranking!)
player_counts_summary <- lapply(SEASONS, function(s) {
  a <- attempts[attempts$season == s & attempts$period_group == "Q1-Q3", ]
  hv <- a[a$dist_round >= HEAVE_DIST_FT, ]
  pg <- if (s == CURRENT_SEASON) cur_pg else pg_list[[as.character(s)]]
  gp <- table(pg$pid)
  tb_hv <- sort(table(hv$shooter_id), decreasing = TRUE)
  top_hv_ids <- names(head(tb_hv, 10L))
  top_takers <- data.frame(
    player_id = top_hv_ids,
    player = hv$shooter[match(top_hv_ids, hv$shooter_id)],
    heaves = as.integer(tb_hv[top_hv_ids]),
    games = as.integer(gp[top_hv_ids]),
    stringsAsFactors = FALSE
  )
  # Made heaves counts (NEVER make rate!)
  tb_mk <- sort(table(hv$shooter[hv$made]), decreasing = TRUE)
  # Defensive-rebound holds [1.0, 5.0]s
  hd <- held_poss[held_poss$season == s & held_poss$period_group == "Q1-Q3" &
                    held_poss$could_attempt_1_0s & held_poss$in_5s_window &
                    held_poss$holder_role %in% "def_rebounder", ]
  tb_hd <- sort(table(hd$holder_player), decreasing = TRUE)
  list(
    season = season_lbl(s),
    players_with_1plus_heave = length(tb_hv),
    players_with_5plus_heaves = sum(tb_hv >= 5L),
    players_with_10plus_heaves = sum(tb_hv >= 10L),
    max_heaves_by_player = if (length(tb_hv)) max(tb_hv) else 0L,
    top_10_takers_counts_only = top_takers,
    players_with_2plus_made_heaves = if (any(tb_mk >= 2L)) as.list(tb_mk[tb_mk >= 2L]) else list(),
    max_made_heaves_by_player = if (length(tb_mk)) max(tb_mk) else 0L,
    def_reb_held_max = if (length(tb_hd)) max(tb_hd) else 0L,
    def_reb_held_top5 = if (length(tb_hd)) as.list(head(tb_hd, 5L)) else list()
  )
})
names(player_counts_summary) <- as.character(SEASONS)

team_counts_summary <- lapply(SEASONS, function(s) {
  a <- attempts[attempts$season == s & attempts$period_group == "Q1-Q3", ]
  hv <- a[a$dist_round >= HEAVE_DIST_FT, ]
  hld <- held_poss[held_poss$season == s & held_poss$period_group == "Q1-Q3" & held_poss$could_attempt_1_0s, ]
  hld5 <- hld[hld$in_5s_window, ]
  g_meta <- seasons_data[[as.character(s)]]$g_meta
  teams <- sort(unique(c(g_meta$home_abbr, g_meta$away_abbr)))
  gp <- table(c(g_meta$home_abbr, g_meta$away_abbr))
  cnt_t <- function(v) { t <- table(factor(v, levels = teams)); as.integer(t) }
  df <- data.frame(
    team = teams,
    games = as.integer(gp[teams]),
    q13_heaves = cnt_t(hv$team),
    q13_held_1s = cnt_t(hld$holding_team),
    q13_held_1_5s = cnt_t(hld5$holding_team),
    stringsAsFactors = FALSE
  )
  df$heave_share_of_heave_plus_held5 <- round(df$q13_heaves / pmax(df$q13_heaves + df$q13_held_1_5s, 1), 3)
  df[order(-df$q13_heaves, df$team), ]
})
names(team_counts_summary) <- as.character(SEASONS)

# Team Y2Y correlation (2024-25 vs 2025-26)
tm_25_26 <- merge(team_counts_summary[["2025"]], team_counts_summary[["2026"]], by = "team", suffixes = c("_25", "_26"))
team_y2y <- list(
  n_teams = nrow(tm_25_26),
  r_heaves_per_game = round(cor(tm_25_26$q13_heaves_25 / tm_25_26$games_25,
                                tm_25_26$q13_heaves_26 / tm_25_26$games_26), 4),
  r_held_1s_per_game = round(cor(tm_25_26$q13_held_1s_25 / tm_25_26$games_25,
                                 tm_25_26$q13_held_1s_26 / tm_25_26$games_26), 4),
  r_heave_share = round(cor(tm_25_26$heave_share_of_heave_plus_held5_25,
                            tm_25_26$heave_share_of_heave_plus_held5_26), 4)
)

# Poisson dispersion check across teams for rare/noisy team counts
poisson_dispersion <- function(df, count_col, label) {
  y <- df[[count_col]]
  g <- df$games
  rate <- sum(y) / sum(g)
  exp_y <- rate * g
  chisq <- sum((y - exp_y)^2 / exp_y)
  df_n <- length(y) - 1L
  obs_v <- var(y)
  exp_v <- mean(exp_y)
  list(
    metric = label,
    teams = length(y),
    total_events = sum(y),
    mean_count = round(mean(y), 2),
    obs_var = round(obs_v, 2),
    poisson_chance_var = round(exp_v, 2),
    chance_share_pct = round(100 * min(1, exp_v / obs_v), 1),
    dispersion = round(chisq / df_n, 2),
    chisq = round(chisq, 2),
    df = df_n,
    p_value = signif(stats::pchisq(chisq, df = df_n, lower.tail = FALSE), 3)
  )
}
team_dispersion <- list(
  heaves_2025 = poisson_dispersion(team_counts_summary[["2025"]], "q13_heaves", "2024-25 Q1-Q3 heaves"),
  heaves_2026 = poisson_dispersion(team_counts_summary[["2026"]], "q13_heaves", "2025-26 Q1-Q3 heaves"),
  held_1_5s_2025 = poisson_dispersion(team_counts_summary[["2025"]], "q13_held_1_5s", "2024-25 Q1-Q3 held 1.0-5.0s"),
  held_1_5s_2026 = poisson_dispersion(team_counts_summary[["2026"]], "q13_held_1_5s", "2025-26 Q1-Q3 held 1.0-5.0s")
)

# ---- 9. Write deterministic CSVs & JSON, then second derivations -------------
dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)

sanitize_csv_df <- function(df) {
  for (cl in names(df)) {
    if (is.character(df[[cl]])) {
      df[[cl]] <- trimws(gsub("[[:space:]]+", " ", df[[cl]]))
    }
  }
  df
}

csv_att_cols <- c("season", "season_label", "game_id", "game_date", "away_team", "home_team",
                  "period", "period_group", "clock_display", "clock_s", "sequence_number",
                  "team", "opponent", "shooter_id", "shooter", "made", "points", "and_one_ft",
                  "x_raw", "y_raw", "x_ft", "y_ft", "dist_ft", "dist_round", "dist_band",
                  "type_text", "is_heave_type_text", "hoopr_is_eop_heave", "is_blocked", "blocker",
                  "score_team_before", "score_opp_before", "margin_before", "abs_margin_before",
                  "margin_within_3", "origin_type", "origin_category", "origin_clock_s",
                  "elapsed_s", "timeout_advanced", "backcourt_origin", "in_3s_cutoff",
                  "nba_heave_rule_eligible", "attempt_key", "text")
att_export <- sanitize_csv_df(attempts[, csv_att_cols])

csv_held_cols <- c("season", "season_label", "game_id", "game_date", "away_team", "home_team",
                   "period", "period_group", "shot_outcome", "last_fg_sec", "held_kind",
                   "holding_team", "opponent_team", "time_left_s", "could_attempt_0_5s",
                   "could_attempt_1_0s", "could_attempt_2_0s", "in_5s_window", "in_3s_window",
                   "origin_type", "origin_category", "timeout_advanced", "backcourt_origin",
                   "score_holding_team", "score_opp_team", "margin_holding_team", "abs_margin",
                   "margin_within_3", "holding_team_leading", "holder_player_id", "holder_player",
                   "holder_role", "origin_text")
held_export <- sanitize_csv_df(held_poss[, csv_held_cols])

if (exists("write_csv_atomic")) {
  write_csv_atomic(att_export, OUT_ATTEMPTS)
  write_csv_atomic(held_export, OUT_HELD)
} else {
  write.csv(att_export, OUT_ATTEMPTS, row.names = FALSE, na = "")
  write.csv(held_export, OUT_HELD, row.names = FALSE, na = "")
}

# Second derivations (read back CSVs + independent text/hoopR checks)
att_disk <- utils::read.csv(OUT_ATTEMPTS, stringsAsFactors = FALSE)
held_disk <- utils::read.csv(OUT_HELD, stringsAsFactors = FALSE)
att_lines <- length(readLines(OUT_ATTEMPTS, warn = FALSE))
held_lines <- length(readLines(OUT_HELD, warn = FALSE))

# 2nd derivation 1: CSV read-back matches memory counts & physical lines
csv_check <- list(
  attempt_rows_mem = nrow(att_export), attempt_rows_csv = nrow(att_disk), attempt_physical_lines = att_lines,
  attempt_made_mem = sum(att_export$made), attempt_made_csv = sum(att_disk$made),
  held_rows_mem = nrow(held_export), held_rows_csv = nrow(held_disk), held_physical_lines = held_lines,
  held_1s_mem = sum(held_export$could_attempt_1_0s), held_1s_csv = sum(held_disk$could_attempt_1_0s),
  exact_match = (nrow(att_export) == nrow(att_disk)) && (att_lines == nrow(att_export) + 1L) &&
                (sum(att_export$made) == sum(att_disk$made)) &&
                (nrow(held_export) == nrow(held_disk)) && (held_lines == nrow(held_export) + 1L) &&
                (sum(held_export$could_attempt_1_0s) == sum(held_disk$could_attempt_1_0s))
)
if (!csv_check$exact_match) stop("CSV read-back mismatch against in-memory tables!")

# 2nd derivation 2: compare against text-reported distance & hoopR is_end_period_heave
dist_recheck <- do.call(rbind, lapply(SEASONS, function(s) {
  a <- att_disk[att_disk$season == s, ]
  m <- regexec("([0-9]+)-foot", a$text)
  txt_ft <- suppressWarnings(as.numeric(vapply(regmatches(a$text, m), function(z) if (length(z) >= 2L) z[2] else NA_character_, "")))
  ok <- is.finite(txt_ft)
  band_txt <- dist_band_from_round(txt_ft[ok])
  agree_band <- sum(band_txt == a$dist_band[ok])
  # Compare against hoopR is_end_period_heave where available
  has_ih <- any(!is.na(a$hoopr_is_eop_heave))
  data.frame(
    season = season_lbl(s),
    rows_with_text_foot = sum(ok),
    median_coord_minus_text_ft = round(median(a$dist_ft[ok] - txt_ft[ok]), 3),
    max_abs_diff_ft = round(max(abs(a$dist_ft[ok] - txt_ft[ok])), 3),
    band_agreement_with_text_n = agree_band,
    band_agreement_pct = round(100 * agree_band / sum(ok), 2),
    hoopr_eop_heave_q13_count = if (has_ih) sum(a$period_group == "Q1-Q3" & a$hoopr_is_eop_heave %in% TRUE) else NA_integer_,
    our_rule_q13_count = sum(a$nba_heave_rule_eligible),
    overlap_with_hoopr = if (has_ih) sum(a$nba_heave_rule_eligible & (a$hoopr_is_eop_heave %in% TRUE)) else NA_integer_,
    stringsAsFactors = FALSE
  )
}))

# 2nd derivation 3: period conservation check across all regular-season periods
period_conservation <- do.call(rbind, lapply(SEASONS, function(s) {
  p <- periods[periods$season == s, ]
  n_tot <- nrow(p)
  n_shot_end <- sum(!p$held & !(p$shot_outcome %in% c("no_fg_5s", "ended_none", "ended_loose_home", "ended_loose_away")))
  n_held_05 <- sum(p$could_attempt_0_5s)
  n_held_sub05 <- sum(p$held & !p$could_attempt_0_5s)
  n_ended_none <- sum(!p$held & p$shot_outcome %in% c("no_fg_5s", "ended_none", "ended_loose_home", "ended_loose_away"))
  data.frame(
    season = season_lbl(s),
    total_periods = n_tot,
    ended_on_shot_or_ft = n_shot_end,
    held_ge_0_5s = n_held_05,
    held_under_0_5s = n_held_sub05,
    ended_loose_or_none = n_ended_none,
    sum_parts = n_shot_end + n_held_05 + n_held_sub05 + n_ended_none,
    conserved = (n_tot == n_shot_end + n_held_05 + n_held_sub05 + n_ended_none),
    stringsAsFactors = FALSE
  )
}))
if (!all(period_conservation$conserved)) stop("Period conservation check failed!")

source_commit <- tryCatch(system("git rev-parse HEAD", intern = TRUE), error = function(e) NA_character_)
res <- list(
  study = "end_of_period_three",
  issue = "kailot-harris/front-office#476",
  skill = "stat-study v1.2",
  settings = list(
    seed = SEED,
    n_boot = N_BOOT,
    seasons_completed = SEASONS_DONE,
    current_season = CURRENT_SEASON,
    cutoff = format(CUTOFF),
    wide_clock_s = WIDE_CLOCK_S,
    heave_clock_s = HEAVE_CLOCK_S,
    heave_dist_ft = HEAVE_DIST_FT,
    backcourt_elapsed_max_s = BACKCOURT_ELAP,
    held_primary_s = HELD_PRIMARY_S,
    held_export_min_s = HELD_MIN_EXPORT,
    grid_games = GRID_GAMES,
    min_units = MIN_UNITS,
    bar_ranked = BAR_RANKED,
    bar_early_read = BAR_EARLY,
    interval_method = "95% percentile game-block bootstrap (1,000 resamples); Wilson check on proportions",
    interval_reliability = "95% percentile unit-block bootstrap",
    source_commit = source_commit,
    run_at = format(Sys.time(), tz = "UTC", usetz = TRUE)
  ),
  audit = list(
    seasons = lapply(seasons_data, `[[`, "audit"),
    attempt_rows_csv = nrow(att_export),
    held_possession_rows_csv = nrow(held_export),
    runtime_minutes = NA_real_
  ),
  q1_attempt_vs_hold = list(
    by_season = q1_q4_by_season_clean,
    after_pooled_2026_27 = q1_q4_after_pool_clean,
    before_vs_after_ratios = before_after_ratios
  ),
  q2_ppa_and_make_rate = list(
    table = ppa_table,
    q4_held_margin_split = q4_held_split
  ),
  sensitivity = clock_sensitivity,
  q3_reliability_and_counts = list(
    current_season_max_games_played = cur_max_gp,
    reliability = rel,
    team_poisson_dispersion = team_dispersion,
    player_counts = player_counts_summary,
    team_counts = team_counts_summary,
    team_year_to_year_25_vs_26 = team_y2y
  ),
  hand_check = list(
    summary = hc_summary,
    rows = hc_m[, c("key", "set", "season", "dist_band", "backcourt_origin", "clock_s",
                    "in_5s_frame", "verdict_3pa", "verdict_dist_band", "verdict_backcourt", "note")]
  ),
  second_derivations = list(
    csv_readback = csv_check,
    distance_and_hoopr_recheck = dist_recheck,
    period_conservation = period_conservation
  )
)
res$audit$runtime_minutes <- round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 2)

json_txt <- toJSON(res, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE, dataframe = "rows")
if (exists("write_lines_atomic")) {
  write_lines_atomic(json_txt, OUT_JSON)
} else {
  writeLines(json_txt, OUT_JSON)
}
message(">>> [EOP] Wrote ", OUT_ATTEMPTS, " (", nrow(att_export), " rows), ",
        OUT_HELD, " (", nrow(held_export), " rows), and ", OUT_JSON,
        " in ", res$audit$runtime_minutes, " min")
