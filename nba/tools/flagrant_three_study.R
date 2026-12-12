# ==============================================================================
# tools/flagrant_three_study.R
#
# front-office#459: flagrant fouls on 3-point attempts (the 6- and 7-point
# possession), and the extension to all shooting fouls on 3-point attempts.
# RESEARCH ONLY: not wired into the pipeline, changes nothing on the site.
# Written with the stat-study skill, v1.
#
# WHAT IT DOES
#   1. Loads ESPN play-by-play (hoopR) per season with load_pbp_season_cached()
#      from cache/nba_pbp_<end year>.rds; regular season only. The season in
#      progress is cut at CUTOFF so a re-run reproduces the same numbers.
#   2. Detects fouls on 3-point attempts from their free-throw trips
#      (R/three_point_fouls.R, rule v2): 3 free throws = fouled on a missed
#      three; 1 free throw after the same player's made three 0-2 s earlier,
#      with a non-technical foul at the moment = and-one; a flagrant whose 3
#      free throws ESPN typed "Technical" = missed three. Rule v1 (same clock,
#      no foul needed, no technical-typed trips) is kept for the error rate.
#      Flagrant fouls are linked to their flagrant free-throw trip.
#   3. Points on the trip with the exact possession rules of
#      R/live_possession.R (flagrant free throws keep the ball).
#   4. League rates and mean points with 95% game-block bootstrap intervals;
#      shares of events reaching 6 or 7 points with Wilson intervals.
#   5. Flagrant: per-player counts and event lists only (verdict "do not rank").
#   6. Extension (all fouls on threes): split-half reliability (odd/even games
#      in date order, Pearson r at n per half, >= 30 player-seasons per point,
#      player-season bootstrap), bars 0.7 / 0.5 on the plain r.
#   7. Hand-check: reads docs/research/flagrant_three_handcheck.csv (verdicts
#      written by a person reading the play text) and reports the detection
#      rule's error rate. Stops if a required event has no verdict.
#
# Run from the repo root:
#   Rscript tools/flagrant_three_study.R
# Smoke run (fewer resamples):
#   FTS_N_BOOT=50 Rscript tools/flagrant_three_study.R
# Write the hand-check sheet (play text around every event to check) and stop:
#   FTS_HANDCHECK_SHEET=path/to/sheet.txt Rscript tools/flagrant_three_study.R
# ==============================================================================

# ---- Settings ------------------------------------------------------------------
ISSUE           <- 459L
SEED            <- ISSUE
N_BOOT          <- as.integer(Sys.getenv("FTS_N_BOOT", "1000"))
SEASONS_DONE    <- c(2024L, 2025L, 2026L)   # hoopR end years; completed seasons
CURRENT_SEASON  <- 2027L                    # 2026-27, in progress: displayed, never fitted
CUTOFF          <- as.Date(Sys.getenv("FTS_CUTOFF", "2026-12-10"))
CACHE_DIR       <- Sys.getenv("FTS_CACHE_DIR", "cache")
HAND_SAMPLE     <- 30L                      # random earlier-season events to hand-check
EXT_HAND_SAMPLE <- 30L                      # random non-flagrant fouls on threes to hand-check
EXT_V2_SAMPLE   <- 15L                      # random non-flagrant fouls only rule v2 finds
GRID_GAMES      <- seq(4L, 40L, 4L)         # games per half
GRID_ATTEMPTS   <- c(25L, 50L, 75L, 100L, 125L, 150L, 200L, 250L, 300L, 350L, 400L)
MIN_UNITS       <- 30L                      # player-seasons per grid point
BAR_RANKED      <- 0.7                      # owner rule 2026-12-09 (R/standard_scores.R)
BAR_EARLY       <- 0.5
OUT_DIR         <- "docs/research"
OUT_JSON        <- file.path(OUT_DIR, "flagrant_three_study_results.json")
OUT_EVENTS      <- file.path(OUT_DIR, "flagrant_three_events.csv")
HANDCHECK_CSV   <- file.path(OUT_DIR, "flagrant_three_handcheck.csv")
# First pass in the issue (unverified), for the reconciliation only.
FIRST_PASS      <- list(flagrant_fouls = 77L, on_three = 19L, made = 12L, missed = 7L)
# --------------------------------------------------------------------------------

t_start <- Sys.time()
PROJECT_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f) == 1L) normalizePath(file.path(dirname(normalizePath(f)), ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(getwd(), winslash = "/", mustWork = FALSE)
})
setwd(PROJECT_ROOT)
if (!file.exists("pbp_cache_utils.R") || !file.exists("R/live_possession.R"))
  stop("Run from the NBA Analytics repo root (pbp_cache_utils.R and R/live_possession.R not found).")
if (is.na(N_BOOT) || N_BOOT < 10L) stop("FTS_N_BOOT must be an integer >= 10.")
if (is.na(CUTOFF)) stop("FTS_CUTOFF must be a date (YYYY-MM-DD).")

suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
source("pbp_cache_utils.R")
source("R/live_possession.R")
source("R/three_point_fouls.R")
set.seed(SEED)

# ---- 1. Load -------------------------------------------------------------------
SEASONS <- c(SEASONS_DONE, CURRENT_SEASON)
EXTRA_COLS <- c("athlete_id_2", "athlete_id_3", "points_attempted", "home_score", "away_score",
                "home_team_abbrev", "away_team_abbrev", "coordinate_x_raw", "coordinate_y_raw")
load_season <- function(s) {
  raw <- load_pbp_season_cached(s, CACHE_DIR, current_season = CURRENT_SEASON,
                                fetch_fn = hoopR::load_nba_pbp, tag = "FTS",
                                today = CUTOFF + 1)
  if (is.null(raw) || !nrow(raw)) stop("No play-by-play for season ", s, " in ", CACHE_DIR)
  raw <- as.data.frame(raw)
  miss <- setdiff(EXTRA_COLS, names(raw))
  if (length(miss)) stop("season ", s, " is missing columns: ", paste(miss, collapse = ", "))
  rows_in <- nrow(raw)
  games_all <- length(unique(raw$game_id))
  extra <- raw[, c("game_id", "sequence_number", EXTRA_COLS)]
  d <- tpf_prepare(raw)
  dup <- attr(d, "duplicates_dropped")   # repeated (game_id, sequence_number) rows, first kept
  extra$game_id <- .tpf_chr(extra$game_id); extra$sequence_number <- as.numeric(extra$sequence_number)
  d <- left_join(d, extra[!duplicated(extra[, c("game_id", "sequence_number")]), ],
                 by = c("game_id", "sequence_number"))
  for (cl in c("athlete_id_2", "athlete_id_3")) d[[cl]] <- .tpf_chr(d[[cl]])
  d$points_attempted <- suppressWarnings(as.numeric(d$points_attempted))
  # 3-point field-goal attempts. ESPN's points_attempted is NA on almost every
  # 2023-24 shot, so where it is NA the shot is read from the play text ("three
  # point", "three pointer"), else, when the text names no two-point shot type,
  # from the court position (more than 22.5 ft from the basket). Where
  # points_attempted exists the fallback agrees on 99.6% or more of shots; the
  # agreement table is in the results (three_attempt_fallback_check).
  fg <- d$shooting_play & !d$is_ft
  txt3 <- grepl("three point|three-point|three pointer", d$text, ignore.case = TRUE)
  txt2 <- grepl("two point|layup|dunk|hook|tip", d$text, ignore.case = TRUE)
  far <- sqrt((as.numeric(d$coordinate_x_raw) - 25)^2 + as.numeric(d$coordinate_y_raw)^2) > 22.5
  d$three_fallback <- fg & (txt3 | (!txt2 & far %in% TRUE))
  d$three_fga <- fg & ifelse(is.na(d$points_attempted), d$three_fallback, d$points_attempted %in% 3)
  rows_reg <- nrow(d) + dup
  d <- d[d$game_date <= CUTOFF, ]
  if (dup > 0.001 * nrow(d)) stop("season ", s, ": ", dup, " duplicated (game_id, sequence_number) rows")
  rownames(d) <- NULL
  d$season <- s
  list(d = d, audit = list(season = s, rows_in = rows_in, games_in_file = games_all,
                           rows_regular_season = rows_reg, rows_after_cutoff = nrow(d),
                           rows_dropped_not_regular_season = rows_in - rows_reg,
                           rows_dropped_after_cutoff = rows_reg - nrow(d) - dup,
                           rows_dropped_duplicate_sequence = dup,
                           games = length(unique(d$game_id)),
                           first_date = format(min(d$game_date)), last_date = format(max(d$game_date)),
                           rows_missing_team_on_numbered_ft = sum(d$is_ft & !is.na(d$ft_n) & is.na(d$team_id)),
                           rows_missing_clock = sum(is.na(d$clock_display_value))))
}
seasons <- lapply(SEASONS, function(s) { message(">>> [FTS] Preparing season ", s); load_season(s) })
names(seasons) <- as.character(SEASONS)

# ---- 2. Detect -----------------------------------------------------------------
clock_sec <- function(x) {
  x <- as.character(x)
  ifelse(grepl(":", x), as.numeric(sub(":.*", "", x)) * 60 + as.numeric(sub(".*:", "", x)), as.numeric(x))
}
team_abbrev <- function(d, i) ifelse(d$team_id[i] == d$home_team_id[i], d$home_team_abbrev[i], d$away_team_abbrev[i])
row_txt <- function(d, i) ifelse(is.na(i), NA_character_, gsub("\\s+", " ", d$text[i]))

detect <- function(sd) {
  d <- sd$d
  trips <- rbind(tpf_trips(d), tpf_technical_typed_trips(d))
  trips <- trips[trips$ft_kind == "flagrant" | trips$ft_n %in% c(1L, 3L), ]
  trips <- trips[order(trips$first_row), ]
  cls <- tpf_classify_trips(d, trips)
  cls$season <- sd$audit$season
  ff <- tpf_flagrant_fouls(d, cls)
  list(d = d, cls = cls, ff = ff)
}
det <- lapply(seasons, detect)

# One row per fouled 3-point attempt (trip-centred), with points on the trip.
build_events <- function(x) {
  d <- x$d; cls <- x$cls[x$cls$on_three | x$cls$on_three_v1, ]
  if (!nrow(cls)) return(data.frame())
  rows <- lapply(seq_len(nrow(cls)), function(t) {
    tr <- cls[t, ]
    start <- if (!is.na(tr$shot_row)) tr$shot_row else min(c(tr$foul_row, tr$first_row), na.rm = TRUE)
    if (tr$shot == "missed3" && !is.na(tr$shot_row)) start <- tr$shot_row
    ft_rows <- tr$first_row:tr$last_row
    kind_ok <- if (tr$typed_technical) "technical" else tr$ft_kind
    ft_rows <- ft_rows[d$is_ft[ft_rows] & d$ft_kind[ft_rows] %in% kind_ok &
                         d$athlete_id_1[ft_rows] %in% d$athlete_id_1[tr$first_row]]
    tp <- tpf_trip_points(d, start, ft_rows)
    after <- if (tp$end_row > tr$last_row) (tr$last_row + 1L):tp$end_row else integer(0)
    after <- after[!grepl("Substitution|Timeout|Review|Challenge", d$type_text[after])]
    data.frame(
      season = tr$season, game_id = d$game_id[tr$first_row], game_date = format(d$game_date[tr$first_row]),
      home = d$home_team_abbrev[tr$first_row], away = d$away_team_abbrev[tr$first_row],
      period = d$period_number[tr$first_row], clock = d$clock_display_value[tr$first_row],
      flagrant = tr$ft_kind == "flagrant",
      shooter_id = d$athlete_id_1[tr$first_row], shooter = d$athlete_name_1[tr$first_row],
      shooter_team = team_abbrev(d, tr$first_row),
      fouler_id = if (is.na(tr$foul_row)) NA_character_ else d$athlete_id_1[tr$foul_row],
      fouler = if (is.na(tr$foul_row)) NA_character_ else d$athlete_name_1[tr$foul_row],
      fouler_team = if (is.na(tr$foul_row)) NA_character_ else team_abbrev(d, tr$foul_row),
      foul_type = tr$foul_type,
      three = ifelse(tr$shot == "made3", "made", "missed"),
      shot_points = ifelse(tr$shot == "made3", 3L, 0L),
      ft_made = tr$ft_made, ft_att = tr$ft_att, ft_trip_complete = tr$complete,
      points_after_fts = tp$points_after_fts, possession_points = tp$points,
      technical_ft_points_excluded = tp$technical_points, trip_ended_in_data = tp$ended,
      trip_out_of_order = tp$out_of_order, counted = tr$on_three, detected_by_v1 = tr$on_three_v1,
      fts_typed_technical = tr$typed_technical, shot_clock_gap = tr$shot_clock_gap,
      text_shot = row_txt(d, tr$shot_row), text_foul = row_txt(d, tr$foul_row),
      text_fts = paste(row_txt(d, ft_rows), collapse = " | "),
      text_after = paste(row_txt(d, after), collapse = " | "),
      shot_row = tr$shot_row, foul_row = tr$foul_row, first_ft_row = tr$first_row,
      last_ft_row = tr$last_row, end_row = tp$end_row,
      stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}
message(">>> [FTS] Building events (points on each trip)")
# events_any: every trip rule v1 or v2 counts (the hand-check samples were drawn
# from v1); events_all: the trips rule v2 counts, used for every result.
events_any <- do.call(rbind, lapply(det, build_events))
events_any$key <- paste(events_any$season, events_any$game_id, events_any$first_ft_row, sep = ":")
if (any(events_any$possession_points < events_any$shot_points + events_any$ft_made))
  stop("A trip has fewer points than its shot plus free throws: possession logic or data error.")
events_all <- events_any[events_any$counted, ]

# Flagrant fouls (foul-centred), each with its linked trip.
flag_fouls <- do.call(rbind, lapply(names(det), function(s) {
  x <- det[[s]]; ff <- x$ff; d <- x$d
  if (!nrow(ff)) return(data.frame())
  tr <- x$cls[ff$trip_index, ]
  data.frame(season = as.integer(s), game_id = d$game_id[ff$foul_row], foul_row = ff$foul_row,
             game_date = format(d$game_date[ff$foul_row]), period = d$period_number[ff$foul_row],
             clock = d$clock_display_value[ff$foul_row],
             foul_type = d$type_text[ff$foul_row], fouler = d$athlete_name_1[ff$foul_row],
             trip_found = !is.na(ff$trip_index), trip_n = tr$ft_n, trip_shot = tr$shot,
             trip_first_row = tr$first_row,
             on_three = !is.na(ff$trip_index) & tr$on_three %in% TRUE,
             on_three_v1 = !is.na(ff$trip_index) & tr$on_three_v1 %in% TRUE,
             typed_technical = !is.na(ff$trip_index) & tr$typed_technical %in% TRUE,
             made3_same_shooter = !is.na(ff$trip_index) & tr$made3_same_shooter %in% TRUE,
             other_player_made3 = !is.na(ff$trip_index) & tr$other_player_made3 %in% TRUE,
             n_trips_at_moment = ff$n_trips_at_moment, n_flagrants_at_moment = ff$n_flagrants_at_moment,
             stringsAsFactors = FALSE)
}))
flag_fouls$key <- paste(flag_fouls$season, flag_fouls$game_id, flag_fouls$foul_row, sep = ":")
flag_fouls$trip_key <- ifelse(flag_fouls$trip_found,
                              paste(flag_fouls$season, flag_fouls$game_id, flag_fouls$trip_first_row, sep = ":"), NA)

# Flagrant event table: foul-centred, joined to the trip-centred event.
fe <- flag_fouls[flag_fouls$on_three | flag_fouls$on_three_v1, ]
flag_events_any <- events_any[match(fe$trip_key, events_any$key), ]
if (any(is.na(flag_events_any$key))) stop("A flagrant foul on a three has no trip-centred event.")
flag_events_any$foul_key <- fe$key
flag_events <- flag_events_any[flag_events_any$counted, ]
# The fouler is the flagrant foul row itself.
flag_events$fouler <- fe$fouler
flag_events <- flag_events[order(flag_events$season, flag_events$game_date, flag_events$game_id, flag_events$first_ft_row), ]

# ---- 3. Comparability check across seasons --------------------------------------
type_counts <- do.call(rbind, lapply(names(det), function(s) {
  d <- det[[s]]$d; g <- length(unique(d$game_id))
  tt <- c("Flagrant Foul Type 1", "Flagrant Foul Type 2", "Shooting Foul",
          "Free Throw - Flagrant 1 of 1", "Free Throw - Flagrant 1 of 2", "Free Throw - Flagrant 1 of 3",
          "Free Throw - 1 of 1", "Free Throw - 1 of 3", "Clear Path Foul")
  cnt <- sapply(tt, function(z) sum(d$type_text == z))
  fga3 <- sum(d$three_fga)
  data.frame(season = as.integer(s), games = g, type = c(tt, "recorded 3-point attempts"),
             count = c(cnt, fga3), per_game = round(c(cnt, fga3) / g, 3), stringsAsFactors = FALSE)
}))
three_attempt_fallback_check <- lapply(names(det), function(s) {
  d <- det[[s]]$d; fg <- d$shooting_play & !d$is_ft; k <- fg & !is.na(d$points_attempted)
  list(season = as.integer(s), shots = sum(fg), shots_missing_points_attempted = sum(fg & is.na(d$points_attempted)),
       both_three = sum(k & d$points_attempted %in% 3 & d$three_fallback),
       points_attempted_three_fallback_two = sum(k & d$points_attempted %in% 3 & !d$three_fallback),
       points_attempted_two_fallback_three = sum(k & d$points_attempted %in% 2 & d$three_fallback),
       agreement_pct = round(100 * mean((d$points_attempted[k] %in% 3) == d$three_fallback[k]), 2))
})
# Flagrant FT rows whose type text has no "k of n" (would escape detection).
unparsed <- sapply(det, function(x) sum(grepl("^Free Throw - Flagrant", x$d$type_text) & is.na(x$d$ft_n)))
if (any(unparsed > 0)) stop("Flagrant free-throw rows with no 'k of n' in the type text: ", paste(unparsed, collapse = ","))

# ---- 4. Hand-check ---------------------------------------------------------------
# The samples were drawn when the rule was v1; they are drawn from the v1
# populations so the seeded draws stay the ones that were read. Events that
# only rule v2 finds are checked as their own sets.
flag_earlier <- flag_events_any[flag_events_any$season %in% SEASONS_DONE & flag_events_any$detected_by_v1, ]
flag_earlier <- flag_earlier[order(flag_earlier$foul_key), ]
hand_sample_keys <- sort(sample(flag_earlier$foul_key, min(HAND_SAMPLE, nrow(flag_earlier))))
# Earlier-season near misses (under v1): flagrant fouls not detected whose trip
# is 1 FT, or whose FT shooter has a 3-point shot at the same moment. Kept on
# the raw points_attempted (as drawn and read), so 2023-24 relies on the 1-FT test.
near_miss <- function() {
  out <- character(0)
  for (s in as.character(SEASONS_DONE)) {
    x <- det[[s]]; d <- x$d
    ff <- flag_fouls[flag_fouls$season == as.integer(s) & !flag_fouls$on_three_v1 &
                       flag_fouls$trip_found & !flag_fouls$typed_technical, ]
    for (i in seq_len(nrow(ff))) {
      f <- ff$trip_first_row[i]
      w <- .tpf_same_moment(d, f)
      has3 <- any(d$shooting_play[w] & !d$is_ft[w] & d$points_attempted[w] %in% 3 & d$athlete_id_1[w] %in% d$athlete_id_1[f])
      if (has3 || ff$trip_n[i] == 1L) out <- c(out, ff$key[i])
    }
  }
  sort(out)
}
near_keys <- near_miss()
ext_pool <- events_any[!events_any$flagrant & events_any$detected_by_v1, ]
ext_pool <- ext_pool[order(ext_pool$key), ]
ext_sample_keys <- sort(sample(ext_pool$key, min(EXT_HAND_SAMPLE, nrow(ext_pool))))
current_keys <- sort(flag_fouls$key[flag_fouls$season == CURRENT_SEASON])
v2_flag_keys <- sort(setdiff(flag_events$foul_key[flag_events$season %in% SEASONS_DONE & !flag_events$detected_by_v1],
                             c(near_keys, hand_sample_keys)))
ext_v2_pool <- events_all[!events_all$flagrant & !events_all$detected_by_v1, ]
ext_v2_pool <- ext_v2_pool[order(ext_v2_pool$key), ]
ext_v2_keys <- sort(sample(ext_v2_pool$key, min(EXT_V2_SAMPLE, nrow(ext_v2_pool))))

tg <- function(keys, set) data.frame(key = as.character(keys), set = rep(set, length(keys)), stringsAsFactors = FALSE)
hand_targets <- rbind(tg(current_keys, "current_all_flagrant"), tg(hand_sample_keys, "earlier_random_detected"),
                      tg(near_keys, "earlier_near_miss"), tg(v2_flag_keys, "earlier_v2_added"),
                      tg(ext_sample_keys, "extension_random"), tg(ext_v2_keys, "extension_v2_added_random"))

context_block <- function(key, set) {
  p <- strsplit(key, ":")[[1]]; s <- p[1]; d <- det[[s]]$d; r <- as.integer(p[3])
  if (startsWith(set, "extension")) {
    ev <- events_any[events_any$key == key, ]; lo <- min(c(ev$shot_row, ev$foul_row, ev$first_ft_row), na.rm = TRUE); hi <- ev$end_row
    rule <- sprintf("rule: fouled %s three; shooter %s; fouler %s; trip points %d", ev$three, ev$shooter, ev$fouler, ev$possession_points)
  } else {
    fr <- flag_fouls[flag_fouls$key == key, ]
    ev <- flag_events_any[flag_events_any$foul_key == key, ]
    lo <- r; hi <- if (nrow(ev)) ev$end_row else if (!is.na(fr$trip_first_row)) fr$trip_first_row + 3L else r + 6L
    if (nrow(ev)) lo <- min(c(ev$shot_row, r), na.rm = TRUE)
    rule <- if (nrow(ev)) sprintf("rule: ON THREE (%s); shooter %s; fouler %s; FT %d/%d; trip points %d",
                                  ev$three, ev$shooter, ev$fouler, ev$ft_made, ev$ft_att, ev$possession_points)
            else sprintf("rule: not on three (trip n = %s, shot = %s)", fr$trip_n, fr$trip_shot)
  }
  lo <- max(1L, lo - 4L); hi <- min(nrow(d), hi + 1L)
  w <- lo:hi; w <- w[d$game_id[w] == d$game_id[r]]
  c(sprintf("=== %s [%s] %s %s@%s", key, set, format(d$game_date[r]), d$away_team_abbrev[r], d$home_team_abbrev[r]), rule,
    sprintf("  %5d Q%d %6s %-4s %-32s %s", w, d$period_number[w], d$clock_display_value[w],
            ifelse(is.na(d$team_id[w]), "", team_abbrev(d, w)), substr(d$type_text[w], 1, 32), gsub("\\s+", " ", d$text[w])), "")
}
sheet_path <- Sys.getenv("FTS_HANDCHECK_SHEET", "")
if (nzchar(sheet_path)) {
  lines <- unlist(mapply(context_block, hand_targets$key, hand_targets$set, SIMPLIFY = FALSE, USE.NAMES = FALSE))
  writeLines(lines, sheet_path)
  write.csv(hand_targets, sub("\\.txt$", "_targets.csv", sheet_path), row.names = FALSE)
  message(">>> [FTS] Hand-check sheet written to ", sheet_path, " (", nrow(hand_targets), " items). Stopping.")
  quit(save = "no", status = 0)
}
if (!file.exists(HANDCHECK_CSV)) stop("Hand-check verdicts not found: ", HANDCHECK_CSV,
                                      ". Write the sheet with FTS_HANDCHECK_SHEET and record verdicts first.")
hc <- read.csv(HANDCHECK_CSV, stringsAsFactors = FALSE)
need_cols <- c("key", "set", "verdict", "note")
if (!all(need_cols %in% names(hc))) stop("Hand-check CSV needs columns: ", paste(need_cols, collapse = ", "))
if (!all(hc$verdict %in% c("on3_made", "on3_missed", "not_on3", "unclear")))
  stop("Hand-check verdicts must be on3_made, on3_missed, not_on3 or unclear.")
missing_hc <- setdiff(paste(hand_targets$set, hand_targets$key), paste(hc$set, hc$key))
if (length(missing_hc)) stop(length(missing_hc), " hand-check targets have no verdict, e.g. ", missing_hc[1])
hc <- merge(hand_targets, hc, by = c("key", "set"))
rule_label <- function(key, set, v1 = FALSE) {
  if (startsWith(set, "extension")) {
    ev <- events_any[events_any$key == key, ]
  } else ev <- flag_events_any[flag_events_any$foul_key == key, ]
  ok <- nrow(ev) == 1L && (if (v1) ev$detected_by_v1 else ev$counted)
  if (ok) paste0("on3_", ev$three) else "not_on3"
}
hc$rule <- mapply(rule_label, hc$key, hc$set)
hc$rule_v1 <- mapply(rule_label, hc$key, hc$set, MoreArgs = list(v1 = TRUE))
hc$unclear <- hc$verdict == "unclear"
summ <- function(h, rule_col) {
  r <- h[[rule_col]]; v <- h$verdict; on <- v %in% c("on3_made", "on3_missed")
  data.frame(set = h$set[1], rule = rule_col, checked = nrow(h), unclear = sum(h$unclear),
             judged = sum(!h$unclear), disagree = sum(r != v & !h$unclear),
             rule_on3 = sum(r != "not_on3"), hand_on3 = sum(on),
             false_pos = sum(r != "not_on3" & v == "not_on3"),
             false_neg = sum(r == "not_on3" & on),
             made_missed_swapped = sum(r != "not_on3" & on & r != v),
             unclear_rule_on3 = sum(h$unclear & r != "not_on3"), stringsAsFactors = FALSE)
}
hc_summary <- do.call(rbind, c(lapply(split(hc, hc$set), summ, rule_col = "rule"),
                               lapply(split(hc, hc$set), summ, rule_col = "rule_v1")))
rownames(hc_summary) <- NULL
flag_hc <- hc[hc$set != "extension_random", ]

# ---- 5. League rates and points --------------------------------------------------
q95 <- function(x) { x <- x[is.finite(x)]; if (length(x) < 10) return(c(NA, NA)); unname(quantile(x, c(0.025, 0.975))) }
wilson <- function(k, n, z = 1.959964) {
  if (n == 0) return(c(NA, NA)); p <- k / n
  c((p + z^2 / (2 * n) - z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2))) / (1 + z^2 / n),
    (p + z^2 / (2 * n) + z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2))) / (1 + z^2 / n))
}
# Game-block bootstrap of sum(num) / sum(den) * scale; returns the draws.
boot_ratio_draws <- function(num, den, scale = 1) {
  G <- length(num)
  vapply(seq_len(N_BOOT), function(b) { i <- sample.int(G, G, replace = TRUE); sum(num[i]) / sum(den[i]) * scale }, 0)
}
game_frame <- function(s) {
  d <- det[[as.character(s)]]$d
  g <- sort(unique(d$game_id))
  fga3 <- tapply(d$three_fga, factor(d$game_id, levels = g), sum)
  ffl <- flag_fouls[flag_fouls$season == s, ]
  ev <- flag_events[flag_events$season == s, ]
  ext <- events_all[events_all$season == s, ]
  cnt <- function(ids) as.numeric(table(factor(ids, levels = g)))
  data.frame(game_id = g, fga3 = as.numeric(fga3),
             missed3_fouled = cnt(ext$game_id[ext$three == "missed"]),
             flagrant = cnt(ffl$game_id), flag3 = cnt(ev$game_id),
             flag3_made = cnt(ev$game_id[ev$three == "made"]), flag3_missed = cnt(ev$game_id[ev$three == "missed"]),
             flag3_pts = as.numeric(tapply(ev$possession_points, factor(ev$game_id, levels = g), sum, default = 0)),
             ext3 = cnt(ext$game_id), stringsAsFactors = FALSE)
}
gf <- lapply(SEASONS, game_frame); names(gf) <- as.character(SEASONS)
gf_pooled <- do.call(rbind, gf[as.character(SEASONS_DONE)])

rate_row <- function(g, label) {
  att3 <- g$fga3 + g$missed3_fouled
  d100 <- boot_ratio_draws(g$flag3, rep(1, nrow(g)), 100)
  d1k <- boot_ratio_draws(g$flag3, att3, 1000)
  dsh <- boot_ratio_draws(g$flag3, g$flagrant, 100)
  dall <- boot_ratio_draws(g$flagrant, rep(1, nrow(g)), 100)
  dext <- boot_ratio_draws(g$ext3, att3, 1000)
  list(label = label, games = nrow(g), flagrant_fouls = sum(g$flagrant),
       flagrant_per_100_games = 100 * sum(g$flagrant) / nrow(g), flagrant_per_100_games_ci = q95(dall),
       flagrant_on_three = sum(g$flag3), made = sum(g$flag3_made), missed = sum(g$flag3_missed),
       three_point_attempts = sum(att3),
       per_100_games = 100 * sum(g$flag3) / nrow(g), per_100_games_ci = q95(d100),
       per_1000_threes = 1000 * sum(g$flag3) / sum(att3), per_1000_threes_ci = q95(d1k),
       share_of_flagrants_pct = 100 * sum(g$flag3) / sum(g$flagrant), share_of_flagrants_ci = q95(dsh),
       all_fouls_on_three = sum(g$ext3), all_fouls_on_three_per_1000_threes = 1000 * sum(g$ext3) / sum(att3),
       all_fouls_on_three_per_1000_threes_ci = q95(dext),
       draws_per_100 = d100, draws_per_1000 = d1k)
}
rates <- c(lapply(SEASONS, function(s) rate_row(gf[[as.character(s)]], as.character(s))),
           list(rate_row(gf_pooled, "2024-2026 pooled")))
names(rates) <- c(as.character(SEASONS), "pooled")
ratio_ci <- function(a, b) q95(a / b)
trend <- list(
  ratio_2026_vs_2024_per_1000_threes = list(point = rates[["2026"]]$per_1000_threes / rates[["2024"]]$per_1000_threes,
                                            ci = ratio_ci(rates[["2026"]]$draws_per_1000, rates[["2024"]]$draws_per_1000)),
  ratio_2027_vs_2026_per_1000_threes = list(point = rates[["2027"]]$per_1000_threes / rates[["2026"]]$per_1000_threes,
                                            ci = ratio_ci(rates[["2027"]]$draws_per_1000, rates[["2026"]]$draws_per_1000)),
  ratio_2027_vs_pooled_per_1000_threes = list(point = rates[["2027"]]$per_1000_threes / rates[["pooled"]]$per_1000_threes,
                                              ci = ratio_ci(rates[["2027"]]$draws_per_1000, rates[["pooled"]]$draws_per_1000)))
for (k in names(rates)) rates[[k]]$draws_per_100 <- rates[[k]]$draws_per_1000 <- NULL

points_row <- function(ev, games_ev, label) {
  ooo <- sum(ev$trip_out_of_order)
  ev <- ev[!ev$trip_out_of_order, ]
  n <- nrow(ev)
  if (!n) return(list(label = label, n = 0L))
  by_g <- split(ev$possession_points, ev$game_id)
  sums <- vapply(by_g, sum, 0); cnts <- vapply(by_g, length, 0)
  draws <- boot_ratio_draws(sums, cnts)
  k6 <- sum(ev$possession_points >= 6); k7 <- sum(ev$possession_points >= 7)
  list(label = label, n = n, mean_points = mean(ev$possession_points), mean_points_ci = q95(draws),
       median_points = median(ev$possession_points), range = range(ev$possession_points),
       six_or_more = k6, six_or_more_pct = 100 * k6 / n, six_or_more_ci_pct = 100 * wilson(k6, n),
       seven_or_more = k7, seven_or_more_pct = 100 * k7 / n, seven_or_more_ci_pct = 100 * wilson(k7, n),
       distribution = as.list(table(factor(ev$possession_points, levels = 0:max(10, max(ev$possession_points))))),
       mean_points_after_fts = mean(ev$points_after_fts),
       ft_made = sum(ev$ft_made), ft_att = sum(ev$ft_att),
       trips_not_ended_in_data = sum(!ev$trip_ended_in_data),
       trips_out_of_order_excluded = ooo,
       technical_ft_points_excluded = sum(ev$technical_ft_points_excluded))
}
# Sensitivity: flagrant fouls the rule leaves out that could be on a three.
sensitivity <- lapply(SEASONS, function(s) {
  f <- flag_fouls[flag_fouls$season == s, ]
  list(season = s, counted = sum(f$on_three),
       made3_then_two_flagrant_fts = sum(!f$on_three & f$made3_same_shooter & f$trip_n %in% 2L),
       one_ft_to_other_player_after_teammate_made3 = sum(!f$on_three & f$other_player_made3 & f$trip_n %in% 1L),
       v1_count = sum(f$on_three_v1), v2_added_clock_gap = sum(f$on_three & !f$on_three_v1 & !f$typed_technical),
       v2_added_technical_typed = sum(f$on_three & f$typed_technical))
})
names(sensitivity) <- as.character(SEASONS)

pts <- list()
for (s in SEASONS) pts[[as.character(s)]] <- points_row(flag_events[flag_events$season == s, ], NULL, as.character(s))
pts[["pooled"]] <- points_row(flag_events[flag_events$season %in% SEASONS_DONE, ], NULL, "2024-2026 pooled")
pts[["pooled_made"]] <- points_row(flag_events[flag_events$season %in% SEASONS_DONE & flag_events$three == "made", ], NULL, "pooled, made three")
pts[["pooled_missed"]] <- points_row(flag_events[flag_events$season %in% SEASONS_DONE & flag_events$three == "missed", ], NULL, "pooled, missed three")
pts[["all_seasons"]] <- points_row(flag_events, NULL, "2024-2027 all")
nonflag <- events_all[!events_all$flagrant, ]
pts[["nonflagrant_pooled"]] <- points_row(nonflag[nonflag$season %in% SEASONS_DONE, ], NULL, "non-flagrant fouls on threes, pooled (context)")

# ---- 6. Players (flagrant): counts and lists only ---------------------------------
count_table <- function(ev, who) {
  ev <- ev[!is.na(ev[[paste0(who, "_id")]]) | who == "fouler", ]
  nm <- ev[[who]]
  tb <- sort(table(nm), decreasing = TRUE)
  list(players = length(tb), with_1 = sum(tb == 1), with_2 = sum(tb == 2), with_3_plus = sum(tb >= 3),
       max = if (length(tb)) max(tb) else 0L,
       two_or_more = if (any(tb >= 2)) as.list(tb[tb >= 2]) else list())
}
players <- list()
for (s in SEASONS) {
  ev <- flag_events[flag_events$season == s, ]
  players[[as.character(s)]] <- list(drew = count_table(ev, "shooter"), committed = count_table(ev, "fouler"))
}
evp <- flag_events[flag_events$season %in% SEASONS_DONE, ]
players[["pooled"]] <- list(drew = count_table(evp, "shooter"), committed = count_table(evp, "fouler"))

# ---- 7. First-pass reconciliation (current season) --------------------------------
fp <- local({
  x <- det[[as.character(CURRENT_SEASON)]]; d <- x$d
  ff <- flag_fouls[flag_fouls$season == CURRENT_SEASON, ]
  made_near <- vapply(seq_len(nrow(ff)), function(i) {
    r <- ff$foul_row[i]; w <- .tpf_same_moment(d, r)
    lo <- max(1L, r - 15L); w <- lo:r; w <- w[d$game_id[w] == d$game_id[r] & d$period_number[w] == d$period_number[r]]
    any(d$shooting_play[w] & !d$is_ft[w] & d$scoring_play[w] & d$score_value[w] %in% 3 &
          abs(clock_sec(d$clock_display_value[w]) - clock_sec(d$clock_display_value[r])) <= 1)
  }, TRUE)
  fp_made <- made_near & ff$trip_found
  fp_missed <- ff$trip_found & ff$trip_n %in% 3L
  list(flagrant_fouls = nrow(ff), first_pass_rule_made = sum(fp_made), first_pass_rule_missed = sum(fp_missed & !fp_made),
       this_study_made = sum(flag_events$season == CURRENT_SEASON & flag_events$three == "made"),
       this_study_missed = sum(flag_events$season == CURRENT_SEASON & flag_events$three == "missed"),
       dropped_by_this_study = ff$key[fp_made & !ff$on_three],
       issue_first_pass = FIRST_PASS)
})

# ---- 8. Extension: reliability of fouls on threes ---------------------------------
player_games <- function(s) {
  d <- det[[as.character(s)]]$d
  ids <- rbind(data.frame(game_id = d$game_id, pid = d$athlete_id_1, date = d$game_date),
               data.frame(game_id = d$game_id, pid = d$athlete_id_2, date = d$game_date),
               data.frame(game_id = d$game_id, pid = d$athlete_id_3, date = d$game_date))
  ids <- ids[!is.na(ids$pid) & ids$pid != "" & ids$pid != "NA", ]
  pg <- ids[!duplicated(ids[, c("game_id", "pid")]), ]
  fga3 <- d[d$three_fga & !is.na(d$athlete_id_1), ]
  ev <- events_all[events_all$season == s, ]
  k <- function(g, p) paste(g, p)
  pk <- k(pg$game_id, pg$pid)
  tab <- function(keys) { t <- table(keys); v <- as.numeric(t[pk]); v[is.na(v)] <- 0; v }
  pg$drawn <- tab(k(ev$game_id, ev$shooter_id))
  pg$committed <- tab(k(ev$game_id[!is.na(ev$fouler_id)], ev$fouler_id[!is.na(ev$fouler_id)]))
  pg$opps <- tab(k(fga3$game_id, fga3$athlete_id_1)) + tab(k(ev$game_id[ev$three == "missed"], ev$shooter_id[ev$three == "missed"]))
  pg$season <- s
  pg <- pg[order(pg$pid, pg$date, pg$game_id), ]
  pg$k <- ave(seq_len(nrow(pg)), pg$pid, FUN = seq_along)
  pg$half <- ifelse(pg$k %% 2 == 1, "A", "B")
  pg$unit <- paste(s, pg$pid)
  pg
}
pgs <- do.call(rbind, lapply(SEASONS_DONE, player_games))
units <- sort(unique(pgs$unit))
U <- length(units)
boot_w <- t(vapply(seq_len(N_BOOT), function(b) tabulate(match(sample(units, U, replace = TRUE), units), U), numeric(U)))

# Per unit: value in each half at n (games or attempts); NA when not reached.
half_values <- function(measure, n, by = c("games", "attempts")) {
  by <- match.arg(by)
  vals <- lapply(c("A", "B"), function(h) {
    x <- pgs[pgs$half == h, ]
    x <- x[order(x$unit, x$date, x$game_id), ]
    x$j <- ave(seq_len(nrow(x)), x$unit, FUN = seq_along)
    if (by == "games") {
      x <- x[x$j <= n, ]
      a <- tapply(x[[measure]], x$unit, sum); m <- tapply(x$j, x$unit, max)
      v <- ifelse(m >= n, a / n, NA)
    } else {
      x$cum_o <- ave(x$opps, x$unit, FUN = cumsum)
      x$cum_d <- ave(x$drawn, x$unit, FUN = cumsum)
      reach <- x[x$cum_o >= n, ]
      reach <- reach[!duplicated(reach$unit), ]
      v <- setNames(rep(NA_real_, length(unique(x$unit))), sort(unique(x$unit)))
      v[reach$unit] <- reach$cum_d / reach$cum_o
      attr(v, "size") <- setNames(reach$cum_o, reach$unit)
    }
    out <- rep(NA_real_, U); names(out) <- units
    out[names(v)] <- v
    list(v = out, size = attr(v, "size"))
  })
  sizes <- c(vals[[1]]$size, vals[[2]]$size)
  list(A = vals[[1]]$v, B = vals[[2]]$v, mean_size = if (length(sizes)) mean(sizes) else n)
}
wcor <- function(a, b, w) {
  sw <- sum(w); if (sw <= 0) return(NA_real_)
  ma <- sum(w * a) / sw; mb <- sum(w * b) / sw
  va <- sum(w * (a - ma)^2); vb <- sum(w * (b - mb)^2)
  if (va <= 0 || vb <= 0) return(NA_real_)
  sum(w * (a - ma) * (b - mb)) / sqrt(va * vb)
}
sb <- function(r) 2 * r / (1 + r)
curve <- function(measure, grid, by) {
  rows <- lapply(grid, function(n) {
    hv <- half_values(measure, n, by)
    ok <- !is.na(hv$A) & !is.na(hv$B)
    nu <- sum(ok)
    if (nu < MIN_UNITS) return(NULL)
    a <- hv$A[ok]; b <- hv$B[ok]
    r <- suppressWarnings(cor(a, b))
    bw <- boot_w[, ok, drop = FALSE]
    rb <- apply(bw, 1, function(w) wcor(a, b, w))
    data.frame(n = n, units = nu, mean_realised = hv$mean_size, mean_per_half = mean(c(a, b)),
               r = r, r_lo = q95(rb)[1], r_hi = q95(rb)[2], sb = sb(r), share_units_zero_both = mean(a == 0 & b == 0))
  })
  rows <- do.call(rbind, rows)
  attr(rows, "boot") <- NULL
  rows
}
crossing <- function(cv, measure, grid, by, bar) {
  if (is.null(cv) || !nrow(cv)) return(list(bar = bar, n = NA, note = "no grid point with enough units"))
  hit <- cv$n[cv$r >= bar]
  list(bar = bar, n = if (length(hit)) min(hit) else NA, reached_in_grid = length(hit) > 0,
       max_r = max(cv$r), at_n = cv$n[which.max(cv$r)])
}
# Rest-of-season check for per-game measures: first n games vs the rest (>= n).
rest_of_season <- function(measure, grid) {
  do.call(rbind, lapply(grid, function(n) {
    x <- pgs[order(pgs$unit, pgs$date, pgs$game_id), ]
    x$j <- ave(seq_len(nrow(x)), x$unit, FUN = seq_along)
    tot <- tapply(x$j, x$unit, max)
    keep <- names(tot)[tot >= 2 * n]
    x <- x[x$unit %in% keep, ]
    if (length(keep) < MIN_UNITS) return(NULL)
    first <- tapply(x[[measure]][x$j <= n], x$unit[x$j <= n], mean)
    rest <- tapply(x[[measure]][x$j > n], x$unit[x$j > n], mean)
    data.frame(n = n, units = length(keep), r = suppressWarnings(cor(first[keep], rest[keep])))
  }))
}
message(">>> [FTS] Reliability curves (", N_BOOT, " resamples)")
rel <- list(
  drawn_per_game = list(unit = "games", curve = curve("drawn", GRID_GAMES, "games"),
                        rest = rest_of_season("drawn", GRID_GAMES)),
  committed_per_game = list(unit = "games", curve = curve("committed", GRID_GAMES, "games"),
                            rest = rest_of_season("committed", GRID_GAMES)),
  drawn_per_three_attempt = list(unit = "3-point attempts (recorded + fouled misses)",
                                 curve = curve("drawn", GRID_ATTEMPTS, "attempts")))
for (m in names(rel)) {
  rel[[m]]$cross_ranked <- crossing(rel[[m]]$curve, m, NULL, NULL, BAR_RANKED)
  rel[[m]]$cross_early <- crossing(rel[[m]]$curve, m, NULL, NULL, BAR_EARLY)
  r_max <- rel[[m]]$cross_ranked$max_r
  rel[[m]]$verdict <- if (!is.na(rel[[m]]$cross_ranked$n)) "rank / show" else if (!is.na(rel[[m]]$cross_early$n)) "early read" else "do not rank (hidden)"
}
# Bootstrap interval on the crossing n (draws recomputed per resample).
cross_boot <- function(measure, grid, by, bar) {
  per_n <- lapply(grid, function(n) {
    hv <- half_values(measure, n, by); ok <- !is.na(hv$A) & !is.na(hv$B)
    if (sum(ok) < MIN_UNITS) return(rep(NA_real_, N_BOOT))
    a <- hv$A[ok]; b <- hv$B[ok]; bw <- boot_w[, ok, drop = FALSE]
    apply(bw, 1, function(w) wcor(a, b, w))
  })
  M <- do.call(cbind, per_n)
  first <- apply(M, 1, function(r) { h <- which(r >= bar); if (length(h)) grid[min(h)] else NA })
  list(ci = if (sum(!is.na(first)) >= 10) unname(quantile(first, c(0.025, 0.975), type = 1, na.rm = TRUE)) else c(NA, NA),
       share_not_reached = mean(is.na(first)))
}
rel$drawn_per_game$cross_early$boot <- cross_boot("drawn", GRID_GAMES, "games", BAR_EARLY)
rel$drawn_per_game$cross_ranked$boot <- cross_boot("drawn", GRID_GAMES, "games", BAR_RANKED)
rel$committed_per_game$cross_early$boot <- cross_boot("committed", GRID_GAMES, "games", BAR_EARLY)
rel$drawn_per_three_attempt$cross_early$boot <- cross_boot("drawn", GRID_ATTEMPTS, "attempts", BAR_EARLY)
rel$drawn_per_three_attempt$cross_ranked$boot <- cross_boot("drawn", GRID_ATTEMPTS, "attempts", BAR_RANKED)

# Current season (displayed context): most drawn / committed, counts only.
cur_ev <- events_all[events_all$season == CURRENT_SEASON, ]
cur_pg <- player_games(CURRENT_SEASON)
top_counts <- function(ids, names_, k = 10) {
  t <- sort(table(ids), decreasing = TRUE); t <- t[seq_len(min(k, length(t)))]
  gp <- table(cur_pg$pid)
  data.frame(player = names_[match(names(t), ids)], id = names(t), count = as.integer(t),
             games = as.integer(gp[names(t)]), stringsAsFactors = FALSE)
}
ext_current <- list(
  events = nrow(cur_ev), flagrant = sum(cur_ev$flagrant), made = sum(cur_ev$three == "made"),
  fouler_not_found = sum(is.na(cur_ev$fouler_id)),
  most_drawn = top_counts(cur_ev$shooter_id, cur_ev$shooter),
  most_committed = top_counts(cur_ev$fouler_id[!is.na(cur_ev$fouler_id)], cur_ev$fouler[!is.na(cur_ev$fouler_id)]),
  max_games_played = max(table(cur_pg$pid)))
ext_counts <- lapply(SEASONS, function(s) {
  e <- events_all[events_all$season == s, ]
  list(season = s, events = nrow(e), made = sum(e$three == "made"), missed = sum(e$three == "missed"),
       flagrant = sum(e$flagrant), fouler_not_found = sum(is.na(e$fouler_id)),
       foul_types = as.list(table(e$foul_type, useNA = "ifany")))
})

# ---- 9. Second derivations ----------------------------------------------------------
# (a) flagrant-on-three count trip-centred vs foul-centred
second <- lapply(SEASONS, function(s) {
  trip_c <- sum(events_all$season == s & events_all$flagrant)
  foul_c <- sum(flag_events$season == s)
  # (b) by type text alone: flagrant trips of 3, plus flagrant trips of 1 after the same player's made three
  d <- det[[as.character(s)]]$d
  n3 <- sum(d$type_text == "Free Throw - Flagrant 1 of 3")
  list(season = s, trip_centred = trip_c, foul_centred = foul_c, flagrant_1_of_3_rows = n3,
       missed_from_events = sum(flag_events$season == s & flag_events$three == "missed"))
})
# (c) points on the trip re-derived from the score columns (home_score /
#     away_score after the end row minus before the start row, technical FT
#     points removed). ESPN sometimes carries stale scores on late rows, so
#     disagreements are counted, not forced.
score_check <- local({
  rows <- lapply(seq_len(nrow(flag_events)), function(i) {
    e <- flag_events[i, ]; d <- det[[as.character(e$season)]]$d
    start <- min(c(e$shot_row, e$foul_row, e$first_ft_row), na.rm = TRUE)
    col <- if (d$team_id[e$first_ft_row] == d$home_team_id[e$first_ft_row]) "home_score" else "away_score"
    v <- suppressWarnings(as.numeric(d[[col]]))
    before <- if (start > 1 && d$game_id[start - 1] == e$game_id) v[start - 1] else 0
    v[e$end_row] - before - e$technical_ft_points_excluded
  })
  alt <- unlist(rows)
  list(events = nrow(flag_events), agree = sum(alt == flag_events$possession_points, na.rm = TRUE),
       disagree_keys = flag_events$foul_key[which(alt != flag_events$possession_points)],
       mean_by_scores_pooled = mean(alt[flag_events$season %in% SEASONS_DONE]),
       mean_by_events_pooled = mean(flag_events$possession_points[flag_events$season %in% SEASONS_DONE]))
})
# Shot + free throws made + points after the free throws should equal the trip
# total; it cannot when rows inside the trip are out of order.
readd_bad <- flag_events$possession_points != flag_events$shot_points + flag_events$ft_made + flag_events$points_after_fts
readd <- list(events = nrow(flag_events), disagree = sum(readd_bad),
              disagree_keys = flag_events$foul_key[readd_bad],
              disagree_out_of_order = sum(readd_bad & flag_events$trip_out_of_order))

# ---- 10. Write -----------------------------------------------------------------------
dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)
ev_out <- flag_events[, c("season", "game_id", "game_date", "away", "home", "period", "clock",
                          "shooter", "shooter_team", "fouler", "fouler_team", "foul_type", "three",
                          "ft_made", "ft_att", "points_after_fts", "possession_points",
                          "technical_ft_points_excluded", "trip_ended_in_data", "trip_out_of_order",
                          "fts_typed_technical", "shot_clock_gap", "detected_by_v1",
                          "text_shot", "text_foul", "text_fts", "text_after", "foul_key")]
names(ev_out)[names(ev_out) == "three"] <- "made_or_missed"
ev_out$hand_checked <- ev_out$foul_key %in% flag_hc$key
ev_out$hand_verdict <- flag_hc$verdict[match(ev_out$foul_key, flag_hc$key)]
write.csv(ev_out, OUT_EVENTS, row.names = FALSE, na = "")

source_commit <- tryCatch(system("git rev-parse HEAD", intern = TRUE), error = function(e) NA_character_)
res <- list(
  study = "flagrant_three", issue = "front-office#459", skill = "stat-study v1",
  settings = list(seed = SEED, n_boot = N_BOOT, seasons_completed = SEASONS_DONE, current_season = CURRENT_SEASON,
                  cutoff = format(CUTOFF), grid_games = GRID_GAMES, grid_attempts = GRID_ATTEMPTS,
                  min_units = MIN_UNITS, bar_ranked = BAR_RANKED, bar_early_read = BAR_EARLY,
                  interval_rates = "95% percentile, game-block bootstrap",
                  interval_shares_6_7 = "95% Wilson (events ~1 per game, treated as unclustered)",
                  interval_reliability = "95% percentile, player-season block bootstrap",
                  source_commit = source_commit, run_at = format(Sys.time(), tz = "UTC", usetz = TRUE)),
  audit = list(seasons = lapply(seasons, `[[`, "audit"), type_counts = type_counts,
               flagrant_fouls_without_trip = as.list(tapply(!flag_fouls$trip_found, flag_fouls$season, sum)),
               flagrant_fouls_sharing_moment = as.list(tapply(flag_fouls$n_flagrants_at_moment > 1, flag_fouls$season, sum)),
               runtime_minutes = NA),
  rates = rates, trend = trend, sensitivity = sensitivity, points = pts, players_flagrant = players,
  flagrant_verdict = "do not rank",
  first_pass_reconciliation = fp,
  hand_check = list(summary = hc_summary, rows = hc[, c("key", "set", "rule", "rule_v1", "verdict", "note")]),
  three_attempt_fallback_check = three_attempt_fallback_check,
  second_derivation = list(counts = second, points_readd_consistent = readd, points_from_score_columns = score_check),
  extension = list(counts = ext_counts, reliability = rel, current_season = ext_current),
  landing_space_reason = list(recorded = FALSE,
    note = "ESPN text reads '<name> flagrant foul type 1'; NBA stats playbyplayv3 reads '<name> FLAGRANT.FOUL.TYPE1 (P1.T2) (official)'. Neither names a reason."))
res$audit$runtime_minutes <- round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 1)
writeLines(toJSON(res, auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE, dataframe = "rows"), OUT_JSON)
message(">>> [FTS] Wrote ", OUT_JSON, " and ", OUT_EVENTS, " in ", res$audit$runtime_minutes, " min")
