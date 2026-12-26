# ==============================================================================
# build_player_leaders.R - NBA league leaders panel data layer (NBA_analytics#254)
#
# Writes web/public/data/player_leaders.json, read by the leaders panel at the
# top of /players. One card per stat, grouped as scoring, shooting, playmaking,
# rebounding, defense and impact; each card carries the top 10 for All, Guards,
# Forwards and Centers, its own through date and a noise-note flag.
#
# INPUTS (real caches only; a missing box-score input stops the stage):
#   cache/nba_player_box_<season>.rds     player box scores (current season)
#   cache/matchups_team_box_<season>.rds  team box scores (rate denominators and
#                                         team games played)
#   cache/rapm_ratings_leaders.rds        offensive, defensive and total RAPM and
#                                         possessions per side (impact cards), fit
#                                         here each 09:00 run on the CURRENT season's
#                                         possessions (pl_fit_leader_rapm). The
#                                         ensemble's cache/rapm_ratings.rds is not
#                                         read or written. Used only when its
#                                         `season` is the current season; otherwise
#                                         the impact cards are empty with a reason.
#                                         No fallback to a past season, and no
#                                         synthetic RAPM path. The fit stores
#                                         `through_date`, the date of the last
#                                         game in its possessions (front-office#450);
#                                         the RAPM cards show it as their through
#                                         date. RAPM rows take their player id,
#                                         name, team and position from the box-score
#                                         totals, so a player reads the same on every
#                                         card (front-office#451).
#
# RELIABILITY GATE (RAPM cards, front-office#451; owner rule 2026-12-09): a RAPM
# card is ranked only when its stat's split-half agreement reaches 0.7; from 0.5
# to 0.7 its rows are listed unranked (rank null) as an early read; below 0.5, or
# with no study figure, no rows are listed. Status and figures come from
# leader_methodology.json (see pl_reliability_gate).
#
# QUALIFYING (config.R, LEADERS_*): the per-game cards (points, rebounds,
# assists, turnovers, 3-pointers made, offensive rebounds, steals, blocks) use the
# NBA 70% rule: the player must have played in at least 70% of his CURRENT team's
# games (LEADERS_MIN_GAMES_SHARE_PCT; 58 of 82 over a full season). Every other
# minimum is the owner's full-season (82-game) bar from #253 and scales with the
# player's current team's games played:
# required = minimum * team_games_played / LEADERS_FULL_SEASON_GAMES.
# A traded player's sample counts every game he played this season, for any
# team, and is held to the bar of the team he played for most recently.
#
# RANKING: per-game average, percentage or rate; highest leads, except turnovers
# and turnover rate, where the lowest leads. Ties share a rank.
#
# RATE FORMULAS: Basketball Reference definitions, taken from the leader
# reliability study (tools/leader_reliability_study.R on research/leader-reliability),
# summed over the player's games: value = sum(numerator) / sum(denominator), with
# share_g = MP_g / (TmMP_g / 5) and TmMP_g the sum of the team's player minutes.
#
# EVENING REFRESH: the payload carries `season_totals` (per-player sums of every
# numerator and denominator, the team games played and the game ids included),
# so tools/refresh_live_results.R can add a night's box scores from ESPN's public
# game summary without any cache and rebuild the box-score cards with the same
# functions. This file therefore loads jsonlite and base R only.
#
# STANDARD SCORES (ZS-1, front-office#383; convention docs/zscore-convention.md
# 3.1-3.6 on front-office#344): every leader row also carries
# percentile_league, z_league, percentile_position and z_position, computed by
# R/standard_scores.R over every player in the card's per-player data whose
# sample reaches the stat's ranked minimum (split-half r >= 0.7 in
# web/public/data/leader_methodology.json; a season minimum equals that
# per-half n). That pool is not the card's own (owner) minimum. Stats that are
# not ranked publish null for everyone. Each row also names its card `key`, so a
# reader (and the aggregator's gate 7) can find the stat in the top-level
# `standard_scores` block. No existing value changes.
#
# GAME WINDOWS (League Leaders game windows design, 2026-12-22): `windows` holds
# Last 5 / 9 / 18 game cards for points, threes, assists, rebounds, steals and
# blocks, computed as the retired Hot Players board did (R/leaders_windows.R),
# with ranked / early read / hidden and every figure read from
# docs/research/hot_players_reliability.json. `recent_games` holds each
# player's newest 18 games (every player with a game this season, however long
# ago) so the evening refresh can roll the windows forward.
# The whole file must stay under LW_MAX_BYTES (1.5 MB); a larger file stops.
#
# Set NBA_SKIP_STAGE_AUTORUN=1 to source this file for its definitions only.
# ==============================================================================

.LEADERS_DIR <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  ofile <- NULL
  for (fr in sys.frames()) {
    cand <- tryCatch(get("ofile", envir = fr, inherits = FALSE), error = function(e) NULL)
    if (is.character(cand) && length(cand) == 1L && nzchar(cand)) ofile <- cand
  }
  base <- if (!is.null(ofile)) dirname(ofile)
          else if (length(f) == 1L && nzchar(f) && grepl("build_player_leaders\\.R$", f)) dirname(f)
          else getwd()
  normalizePath(base, winslash = "/", mustWork = FALSE)
})

suppressPackageStartupMessages(library(jsonlite))

if (!exists("CACHE_DIR") || !exists("WEB_JSON_PLAYER_LEADERS") ||
    !exists("LEADERS_STUDY_SOURCE_COMMIT")) {
  source(file.path(.LEADERS_DIR, "config.R"), local = TRUE)
}
# Percentile and z-score convention ZS-1 (front-office#383): pure helpers.
# Looked up beside this file, then in the working directory and PROJECT_DIR
# (tools/refresh_live_results.R sources this file from the repo root while its
# own frame points .LEADERS_DIR at tools/).
# R/hot_players.R (hp_rookie and the Hot Players window rules), R/leaders_filters.R
# (conference and rookie lists) and R/leaders_windows.R (last 5/9/18 game
# windows) are found the same way, in that order after R/standard_scores.R.
for (.ss_name in c("standard_scores.R", "hot_players.R", "leaders_filters.R", "leaders_windows.R")) {
  .ss_file <- file.path(unique(c(.LEADERS_DIR, getwd(), if (exists("PROJECT_DIR")) PROJECT_DIR)),
                        "R", .ss_name)
  .ss_file <- .ss_file[file.exists(.ss_file)]
  if (!length(.ss_file)) stop(sprintf("build_player_leaders.R: cannot find R/%s", .ss_name), call. = FALSE)
  source(.ss_file[1], local = TRUE)
}
rm(.ss_file, .ss_name)
# The game-window reliability file, found the same way (the evening refresh
# rebuilds the windows with it); NA when none is found.
PL_RELIABILITY_FILE <- local({
  f <- file.path(unique(c(.LEADERS_DIR, getwd(), if (exists("PROJECT_DIR")) PROJECT_DIR)),
                 "docs", "research", "hot_players_reliability.json")
  f <- f[file.exists(f)]
  if (length(f)) normalizePath(f[1], winslash = "/") else NA_character_
})

`%||%` <- function(a, b) if (is.null(a)) b else a

# ------------------------------------------------------------------------------
# Definitions
# ------------------------------------------------------------------------------
PL_SCHEMA_VERSION <- 2L
PL_TOP_N <- 10L
PL_POSITIONS <- c("all", "G", "F", "C")
PL_POSITION_LABELS <- c(all = "All", G = "Guards", F = "Forwards", C = "Centers")
PL_GROUPS <- list(
  list(key = "scoring",    label = "Scoring"),
  list(key = "shooting",   label = "Shooting"),
  list(key = "playmaking", label = "Playmaking"),
  list(key = "rebounding", label = "Rebounding"),
  list(key = "defense",    label = "Defense"),
  list(key = "impact",     label = "Impact"))
PL_NOT_ENOUGH <- "Not enough games yet"
PL_NOISE_TEXT <- "Mostly noise at season sample sizes: treat the order as rough."

# ESPN / hoopR abbreviation dialect -> the codes the rest of the site uses.
PL_ABBR_FIXUPS <- c(GS = "GSW", SA = "SAS", NY = "NYK", UTAH = "UTA", NO = "NOP",
                    NOLA = "NOP", WSH = "WAS", PHO = "PHX")
pl_norm_abbr <- function(x) {
  x <- toupper(trimws(as.character(x)))
  hit <- !is.na(x) & x %in% names(PL_ABBR_FIXUPS)
  x[hit] <- PL_ABBR_FIXUPS[x[hit]]
  x
}

# Box-score position -> filter group. ESPN lists many players broadly ("F", "G");
# a combined listing ("G-F") takes its first letter. Anything else has no group
# and appears under All only.
pl_position_group <- function(pos) {
  p <- toupper(trimws(as.character(pos)))
  first <- substr(p, 1L, 1L)
  out <- ifelse(p %in% c("PG", "SG"), "G",
         ifelse(p %in% c("SF", "PF"), "F", first))
  out[!(out %in% c("G", "F", "C"))] <- NA_character_
  out
}

# Per-player additive sums. The share-weighted team sums are the rate
# denominators' building blocks (study formulas, see header).
PL_SUM_FIELDS <- c("games", "min", "fgm", "fga", "fg3m", "fg3a", "ftm", "fta",
                   "oreb", "dreb", "reb", "ast", "stl", "blk", "tov", "pts",
                   "s_tm_fgm", "s_orb_chances", "s_drb_chances", "s_tm_poss_used",
                   "ctx_missing_games")
PL_ID_FIELDS <- c("player_id", "player", "team_id", "team", "position",
                  "last_game_date", "last_game_id")

# Stat catalogue. unit = what the sample counts; min = config.R constant name.
# reliability_gate: the card follows the owner's reliability rule (2026-12-09,
# front-office#344 / #451) on its own rows: ranked only when the stat's
# standard_scores status is "ranked" (split-half r >= 0.7); "early_read"
# (0.5 to 0.7) publishes the rows unranked (rank null); anything else ("hidden",
# or "pending_335" when the study has no figure) publishes no rows. The RAPM cards
# carry the gate (front-office#451); the box-score cards are unchanged.
.pl_stat <- function(key, label, group, kind, unit, min, lower = FALSE, noise = FALSE,
                     num = NULL, den = NULL, rapm_col = NULL, floor_min = NULL) {
  list(key = key, label = label, group = group, kind = kind, unit = unit, min = min,
       lower_is_better = lower, noise = noise, num = num, den = den, rapm_col = rapm_col,
       floor_min = floor_min, reliability_gate = identical(kind, "rapm"))
}
.ones <- function(t) t$games
PL_STATS <- list(
  .pl_stat("pts",  "Points per game",             "scoring",    "per_game", "games",   "LEADERS_MIN_GAMES_SHARE_PCT",  num = function(t) t$pts,  den = .ones),
  .pl_stat("fg3m", "3-pointers made per game",    "scoring",    "per_game", "games",   "LEADERS_MIN_GAMES_SHARE_PCT",  num = function(t) t$fg3m, den = .ones),
  # USG% = 100 * ((FGA + 0.44 * FTA + TOV) * (TmMP / 5)) / (MP * (TmFGA + 0.44 * TmFTA + TmTOV))
  .pl_stat("usg_pct", "Usage rate",               "scoring",    "rate",     "minutes", "LEADERS_MIN_MINUTES_USG_PCT",
           num = function(t) 100 * (t$fga + 0.44 * t$fta + t$tov), den = function(t) t$s_tm_poss_used),
  .pl_stat("fg_pct",  "Field goal %",             "shooting",   "shooting", "fga",     "LEADERS_MIN_FGA_FG_PCT",   num = function(t) t$fgm,  den = function(t) t$fga),
  .pl_stat("fg3_pct", "3-point %",                "shooting",   "shooting", "fg3a",    "LEADERS_MIN_FG3A_FG3_PCT", noise = TRUE,
           num = function(t) t$fg3m, den = function(t) t$fg3a),
  .pl_stat("ft_pct",  "Free throw %",             "shooting",   "shooting", "fta",     "LEADERS_MIN_FTA_FT_PCT",   num = function(t) t$ftm,  den = function(t) t$fta),
  # eFG% = (FG + 0.5 * 3P) / FGA
  .pl_stat("efg_pct", "Effective field goal %",   "shooting",   "rate",     "minutes", "LEADERS_MIN_MINUTES_EFG_PCT", noise = TRUE,
           num = function(t) t$fgm + 0.5 * t$fg3m, den = function(t) t$fga),
  # TS% = PTS / (2 * (FGA + 0.44 * FTA))
  .pl_stat("ts_pct",  "True shooting %",          "shooting",   "rate",     "minutes", "LEADERS_MIN_MINUTES_TS_PCT", noise = TRUE,
           num = function(t) t$pts, den = function(t) 2 * (t$fga + 0.44 * t$fta)),
  .pl_stat("ast",  "Assists per game",            "playmaking", "per_game", "games",   "LEADERS_MIN_GAMES_SHARE_PCT",  num = function(t) t$ast,  den = .ones),
  # AST% = 100 * AST / (((MP / (TmMP / 5)) * TmFG) - FG)
  .pl_stat("ast_pct", "Assist rate",              "playmaking", "rate",     "minutes", "LEADERS_MIN_MINUTES_AST_PCT",
           num = function(t) 100 * t$ast, den = function(t) t$s_tm_fgm - t$fgm),
  .pl_stat("tov",  "Turnovers per game",          "playmaking", "per_game", "games",   "LEADERS_MIN_GAMES_SHARE_PCT",  lower = TRUE,
           floor_min = "LEADERS_MIN_MINUTES_TOV_PER_GAME",
           num = function(t) t$tov,  den = .ones),
  # TOV% = 100 * TOV / (FGA + 0.44 * FTA + TOV)
  .pl_stat("tov_pct", "Turnover rate",            "playmaking", "rate",     "minutes", "LEADERS_MIN_MINUTES_TOV_PCT", lower = TRUE,
           num = function(t) 100 * t$tov, den = function(t) t$fga + 0.44 * t$fta + t$tov),
  .pl_stat("reb",  "Rebounds per game",           "rebounding", "per_game", "games",   "LEADERS_MIN_GAMES_SHARE_PCT",  num = function(t) t$reb,  den = .ones),
  .pl_stat("oreb", "Offensive rebounds per game", "rebounding", "per_game", "games",   "LEADERS_MIN_GAMES_SHARE_PCT",  num = function(t) t$oreb, den = .ones),
  # ORB% = 100 * ORB * (TmMP / 5) / (MP * (TmORB + OppDRB))
  .pl_stat("orb_pct", "Offensive rebound rate",   "rebounding", "rate",     "minutes", "LEADERS_MIN_MINUTES_ORB_PCT",
           num = function(t) 100 * t$oreb, den = function(t) t$s_orb_chances),
  # DRB% = 100 * DRB * (TmMP / 5) / (MP * (TmDRB + OppORB))
  .pl_stat("drb_pct", "Defensive rebound rate",   "rebounding", "rate",     "minutes", "LEADERS_MIN_MINUTES_DRB_PCT",
           num = function(t) 100 * t$dreb, den = function(t) t$s_drb_chances),
  .pl_stat("stl",  "Steals per game",             "defense",    "per_game", "games",   "LEADERS_MIN_GAMES_SHARE_PCT",  num = function(t) t$stl,  den = .ones),
  .pl_stat("blk",  "Blocks per game",             "defense",    "per_game", "games",   "LEADERS_MIN_GAMES_SHARE_PCT",  num = function(t) t$blk,  den = .ones),
  .pl_stat("orapm",      "Offensive RAPM", "impact", "rapm", "possessions_per_side", "LEADERS_MIN_POSS_PER_SIDE_RAPM", noise = TRUE, rapm_col = "orapm"),
  .pl_stat("drapm",      "Defensive RAPM", "impact", "rapm", "possessions_per_side", "LEADERS_MIN_POSS_PER_SIDE_RAPM", noise = TRUE, rapm_col = "drapm"),
  .pl_stat("total_rapm", "Total RAPM",     "impact", "rapm", "possessions_per_side", "LEADERS_MIN_POSS_PER_SIDE_RAPM", noise = TRUE, rapm_col = "total_rapm"))
names(PL_STATS) <- vapply(PL_STATS, `[[`, "", "key")

PL_UNIT_LABELS <- c(games = "games played", fga = "field goal attempts",
                    fg3a = "3-point attempts", fta = "free throw attempts",
                    minutes = "minutes", possessions_per_side = "possessions on each side")
PL_FORMAT <- c(per_game = "per_game", shooting = "pct", rate = "pct", rapm = "rapm")
# eFG% and TS% are fractions like the shooting %; the other rates are already 0-100.
.pl_format <- function(st) {
  if (st$kind == "rate" && !(st$key %in% c("efg_pct", "ts_pct"))) "rate" else PL_FORMAT[[st$kind]]
}

# Per-game cards use the NBA 70% rule (share of team games); every other card
# uses a full-season bar scaled by team games played.
pl_is_share_rule <- function(st) identical(st$unit, "games")
pl_games_share <- function() as.numeric(LEADERS_MIN_GAMES_SHARE_PCT) / 100
# Full-season minimum for a stat, read from config.R by name (never retyped here).
# For the 70% rule it is the games needed over a full season: ceiling(0.70 x 82) = 58.
pl_minimum <- function(st) {
  if (pl_is_share_rule(st)) return(ceiling(round(pl_games_share() * LEADERS_FULL_SEASON_GAMES, 6)))
  as.numeric(get(st$min))
}
# Optional second bar in minutes (turnovers per game only); NA when the card has none.
pl_minutes_floor <- function(st) if (is.null(st$floor_min)) NA_real_ else as.numeric(get(st$floor_min))

# required = minimum * team_games_played / 82
pl_required <- function(minimum, team_games_played, base = LEADERS_FULL_SEASON_GAMES) {
  minimum * team_games_played / base
}
# NBA 70% rule: required = 0.70 * team_games_played (games, not rounded; a player
# qualifies when games >= 70% of team games, i.e. games >= ceiling(0.70 x team games)).
pl_required_share <- function(team_games_played, share = pl_games_share()) {
  share * team_games_played
}
pl_card_required <- function(st, minimum, team_games_played) {
  if (pl_is_share_rule(st)) pl_required_share(team_games_played) else pl_required(minimum, team_games_played)
}

# ------------------------------------------------------------------------------
# Standard scores (ZS-1, front-office#383)
# ------------------------------------------------------------------------------
# Declared z_type per card (inventory docs/zscore-inventory/nba.md N-040..N-060).
# Per-game counts: sqrt. Bounded rates: empirical logit, with the rate as a
# fraction (the 0-100 rates are divided by 100) and n the player's sample in the
# card's unit. eFG%, TS% and RAPM: plain; if the skewness check moves them, they
# go to normal_score (eFG% and TS% can exceed 1, so logit does not apply).
PL_SS_Z_TYPES <- c(
  pts = "sqrt", fg3m = "sqrt", ast = "sqrt", tov = "sqrt", reb = "sqrt",
  oreb = "sqrt", stl = "sqrt", blk = "sqrt",
  usg_pct = "logit", fg_pct = "logit", fg3_pct = "logit", ft_pct = "logit",
  ast_pct = "logit", tov_pct = "logit", orb_pct = "logit", drb_pct = "logit",
  efg_pct = "plain", ts_pct = "plain",
  orapm = "plain", drapm = "plain", total_rapm = "plain")
PL_SS_SKEW_TRANSFORM <- "normal_score"
PL_SS_ROW_FIELDS <- c("percentile_league", "z_league", "percentile_position", "z_position")

# Rate value -> fraction for logit (0-100 rates are divided by 100).
pl_ss_fraction <- function(st, value) {
  if (st$kind == "rate" && !(st$key %in% c("efg_pct", "ts_pct"))) value / 100 else value
}

pl_ss_methodology_path <- function() {
  if (exists("WEB_JSON_LEADER_METHODOLOGY")) WEB_JSON_LEADER_METHODOLOGY
  else file.path(.LEADERS_DIR, "web", "public", "data", "leader_methodology.json")
}

# Ranked / early-read minimums per stat, plus the split-half r at each grid
# point, read once from leader_methodology.json. NULL (every stat
# pending_335, all fields null) when the study file is missing or unreadable.
pl_ss_minimums <- local({
  memo <- NULL
  function(path = pl_ss_methodology_path(), refresh = FALSE) {
    if (!refresh && !is.null(memo) && identical(memo$path, path)) return(memo$value)
    value <- tryCatch({
      if (!file.exists(path)) stop("missing ", path)
      m <- jsonlite::fromJSON(path, simplifyVector = FALSE)
      mins <- derive_reliability_minimums(m)
      curves <- list()
      for (key in names(m$stats)) curves[[key]] <- ss_curve_df(m$stats[[key]]$split_half, key)
      if (!is.null(m$rapm) && isTRUE(m$rapm$available)) {
        for (meas in unique(vapply(m$rapm$thresholds, `[[`, character(1), "measure"))) {
          pts <- Filter(function(t) identical(t$measure, meas), m$rapm$thresholds)
          curves[[meas]] <- data.frame(
            n = vapply(pts, function(t) as.numeric(t$lo), numeric(1)),
            r = vapply(pts, function(t) if (is.null(t$r)) NA_real_ else as.numeric(t$r), numeric(1)))
        }
      }
      list(minimums = mins, curves = curves)
    }, error = function(e) {
      message(">>> [LEADERS] standard scores: no reliability minimums (", conditionMessage(e),
              "); every stat is pending_335")
      NULL
    })
    memo <<- list(path = path, value = value)
    value
  }
})

# Percentile / z for every candidate row of one card, and the stat's entry in
# the standard_scores block. `cand` needs value, sample and position (NULL or
# no rows: nobody qualifies). Returns list(scores = data.frame aligned with
# cand, meta = standard_score_stat_meta()).
pl_standard_scores <- function(st, cand, ss = pl_ss_minimums()) {
  n <- if (is.null(cand)) 0L else nrow(cand)
  mrow <- if (is.null(ss)) NULL else ss$minimums[ss$minimums$key == st$key, , drop = FALSE]
  if (!is.null(mrow) && !nrow(mrow)) mrow <- NULL
  ranked_min <- if (is.null(mrow)) NA_real_ else mrow$ranked_minimum
  declared <- PL_SS_Z_TYPES[[st$key]]
  x <- if (n) pl_ss_fraction(st, as.numeric(cand$value)) else numeric(0)
  x[!is.finite(x)] <- NA_real_
  sample <- if (n) as.numeric(cand$sample) else numeric(0)
  pos <- if (n) pl_position_group(cand$position) else character(0)
  # A logit rate outside [0, 1] (possible for a constructed rate on a tiny
  # sample) cannot use the empirical logit: such a stat moves to normal_score.
  qual <- !is.na(x) & !is.na(sample) & !is.na(ranked_min) & sample >= ranked_min
  if (declared == "logit" && any(qual & (x < 0 | x > 1))) declared <- "normal_score"
  res <- if (n) {
    standard_scores(x, position = pos, sample = sample, sample_minimum = ranked_min,
                    declared = declared, skew_transform = PL_SS_SKEW_TRANSFORM,
                    attempts = if (declared == "logit") sample else NULL)
  } else {
    list(scores = data.frame(percentile_league = numeric(0), z_league = numeric(0),
                             percentile_position = numeric(0), z_position = numeric(0)),
         z_type = list(z_type = declared),
         peer_groups = list(league = 0L, position = setNames(as.list(rep(0L, 3L)), SS_NBA_POSITIONS)))
  }
  status <- reliability_status(sample, ranked_min,
                               if (is.null(mrow)) NA_real_ else mrow$early_read_minimum)
  scores <- apply_reliability(res$scores, status)
  meta <- standard_score_stat_meta(
    z_type = res$z_type$z_type, lower_is_better = st$lower_is_better,
    peer_groups = res$peer_groups, sample_unit = st$unit, minimums = mrow)
  if (!is.null(ss) && !is.null(mrow) && !is.na(meta$sample_minimum)) {
    cv <- ss$curves[[st$key]]
    r <- if (is.null(cv)) numeric(0) else cv$r[!is.na(cv$n) & cv$n == meta$sample_minimum]
    if (length(r) && !is.na(r[1])) meta$split_half_agreement <- r[1]
  }
  list(scores = scores, meta = meta)
}

# The standard_scores block for a list of cards. A card built in this run holds
# its entry in `ss_meta`; a card copied through from a published file (the
# evening refresh's RAPM cards) takes its entry from `prev_stats`, or, if that
# has none, an entry computed with no candidates.
pl_standard_scores_block <- function(cards, season_lbl, prev_stats = NULL) {
  stats <- list()
  for (cd in cards) {
    meta <- cd$ss_meta
    if (is.null(meta)) meta <- prev_stats[[cd$key]]
    if (is.null(meta)) meta <- pl_standard_scores(PL_STATS[[cd$key]], NULL)$meta
    stats[[cd$key]] <- meta
  }
  build_standard_scores_block(season_lbl, stats)$standard_scores
}

# ------------------------------------------------------------------------------
# Per-player-game rows (one shape for both sources: hoopR caches and ESPN summary)
# ------------------------------------------------------------------------------
PL_GAME_COLS <- c("game_id", "game_date", "player_id", "player", "team_id", "team",
                  "position", "min", "fgm", "fga", "fg3m", "fg3a", "ftm", "fta",
                  "oreb", "dreb", "reb", "ast", "stl", "blk", "tov", "pts")
PL_TEAM_COLS <- c("game_id", "team_id", "tm_fgm", "tm_fga", "tm_fta", "tm_tov",
                  "tm_oreb", "tm_dreb")

# Join team context (team totals, opponent rebounds, team minutes) onto player rows.
pl_attach_team_context <- function(g, team) {
  team <- team[!duplicated(team[, c("game_id", "team_id")]), , drop = FALSE]
  opp <- team[, c("game_id", "team_id", "tm_oreb", "tm_dreb")]
  # The opponent is the other team in the same game.
  opp_rows <- lapply(seq_len(nrow(team)), function(i) {
    o <- team[team$game_id == team$game_id[i] & team$team_id != team$team_id[i], , drop = FALSE]
    if (nrow(o) == 1L) c(o$tm_oreb, o$tm_dreb) else c(NA_real_, NA_real_)
  })
  team$opp_oreb <- vapply(opp_rows, `[`, 0, 1L)
  team$opp_dreb <- vapply(opp_rows, `[`, 0, 2L)
  tm_min <- stats::aggregate(min ~ game_id + team_id, data = g, FUN = sum)
  names(tm_min)[3] <- "tm_min"
  g <- merge(g, tm_min, by = c("game_id", "team_id"), all.x = TRUE)
  g <- merge(g, team, by = c("game_id", "team_id"), all.x = TRUE)
  g
}

# Played rows only: not did-not-play and minutes recorded (the study's rule).
pl_game_rows_from_box <- function(pb, tb) {
  pb <- as.data.frame(pb); tb <- as.data.frame(tb)
  if ("season_type" %in% names(pb)) pb <- pb[pb$season_type %in% 2L, , drop = FALSE]
  if ("season_type" %in% names(tb)) tb <- tb[tb$season_type %in% 2L, , drop = FALSE]
  dnp <- !is.na(pb$did_not_play) & pb$did_not_play
  played <- pb[!dnp & !is.na(pb$minutes), , drop = FALSE]
  g <- data.frame(
    game_id   = as.character(played$game_id),
    game_date = as.character(as.Date(played$game_date)),
    player_id = as.character(played$athlete_id),
    player    = as.character(played$athlete_display_name),
    team_id   = as.character(played$team_id),
    team      = pl_norm_abbr(played$team_abbreviation),
    position  = as.character(played$athlete_position_abbreviation),
    min  = as.numeric(played$minutes),
    fgm  = as.numeric(played$field_goals_made),  fga  = as.numeric(played$field_goals_attempted),
    fg3m = as.numeric(played$three_point_field_goals_made),
    fg3a = as.numeric(played$three_point_field_goals_attempted),
    ftm  = as.numeric(played$free_throws_made),  fta  = as.numeric(played$free_throws_attempted),
    oreb = as.numeric(played$offensive_rebounds), dreb = as.numeric(played$defensive_rebounds),
    reb  = as.numeric(played$rebounds), ast = as.numeric(played$assists),
    stl  = as.numeric(played$steals),   blk = as.numeric(played$blocks),
    tov  = as.numeric(played$turnovers), pts = as.numeric(played$points),
    stringsAsFactors = FALSE)
  team <- data.frame(
    game_id = as.character(tb$game_id), team_id = as.character(tb$team_id),
    tm_fgm = as.numeric(tb$field_goals_made), tm_fga = as.numeric(tb$field_goals_attempted),
    tm_fta = as.numeric(tb$free_throws_attempted), tm_tov = as.numeric(tb$turnovers),
    tm_oreb = as.numeric(tb$offensive_rebounds), tm_dreb = as.numeric(tb$defensive_rebounds),
    stringsAsFactors = FALSE)
  pl_attach_team_context(g, team)
}

# Team games played, from team rows (game_id, team_id, team).
pl_team_games_from_rows <- function(rows) {
  rows <- rows[!duplicated(rows[, c("game_id", "team_id")]), , drop = FALSE]
  if (!nrow(rows)) return(data.frame(team_id = character(0), team = character(0),
                                     games = numeric(0), stringsAsFactors = FALSE))
  n <- table(rows$team_id)
  abbr <- tapply(rows$team, rows$team_id, function(x) x[length(x)])
  data.frame(team_id = names(n), team = unname(as.character(abbr[names(n)])),
             games = as.numeric(n), stringsAsFactors = FALSE)
}

# ------------------------------------------------------------------------------
# Season totals (additive, so a refresh can add games without the caches)
# ------------------------------------------------------------------------------
pl_empty_totals <- function() {
  df <- as.data.frame(setNames(replicate(length(PL_ID_FIELDS), character(0), simplify = FALSE), PL_ID_FIELDS),
                      stringsAsFactors = FALSE)
  for (f in PL_SUM_FIELDS) df[[f]] <- numeric(0)
  df
}

# Per-row contributions -> per-player sums for one batch of games.
pl_contributions <- function(g) {
  share <- g$min / (g$tm_min / 5)
  ctx <- cbind(share, g$tm_fgm, g$tm_fga, g$tm_fta, g$tm_tov, g$tm_oreb, g$tm_dreb,
               g$opp_oreb, g$opp_dreb)
  missing <- !stats::complete.cases(ctx) | is.na(g$tm_min) | g$tm_min <= 0
  share[missing] <- 0
  z <- function(x) ifelse(missing, 0, x)
  g$games <- 1
  g$s_tm_fgm       <- z(share * g$tm_fgm)
  g$s_orb_chances  <- z(share * (g$tm_oreb + g$opp_dreb))
  g$s_drb_chances  <- z(share * (g$tm_dreb + g$opp_oreb))
  g$s_tm_poss_used <- z(share * (g$tm_fga + 0.44 * g$tm_fta + g$tm_tov))
  g$ctx_missing_games <- as.numeric(missing)
  g
}

# Add a batch of player-game rows (already carrying team context) to totals.
pl_add_games <- function(totals, g) {
  if (!nrow(g)) return(totals)
  g <- pl_contributions(g)
  g <- g[order(g$game_date, g$game_id), , drop = FALSE]
  sums <- stats::aggregate(g[, PL_SUM_FIELDS], by = list(player_id = g$player_id), FUN = sum)
  latest <- g[!duplicated(g$player_id, fromLast = TRUE),
              c("player_id", "player", "team_id", "team", "position", "game_date", "game_id")]
  names(latest)[6:7] <- c("last_game_date", "last_game_id")
  add <- merge(latest, sums, by = "player_id")
  out <- totals
  for (i in seq_len(nrow(add))) {
    k <- match(add$player_id[i], out$player_id)
    if (is.na(k)) {
      out[nrow(out) + 1L, ] <- add[i, names(out)]
    } else {
      for (f in PL_SUM_FIELDS) out[[f]][k] <- out[[f]][k] + add[[f]][i]
      # Identity follows the most recent game (traded players move to the new team).
      if (is.na(out$last_game_date[k]) || add$last_game_date[i] >= out$last_game_date[k]) {
        for (f in setdiff(PL_ID_FIELDS, "player_id")) out[[f]][k] <- add[[f]][i]
      }
    }
  }
  out
}

pl_add_team_games <- function(team_games, rows) {
  new <- pl_team_games_from_rows(rows)
  for (i in seq_len(nrow(new))) {
    k <- match(new$team_id[i], team_games$team_id)
    if (is.na(k)) team_games[nrow(team_games) + 1L, ] <- new[i, names(team_games)]
    else { team_games$games[k] <- team_games$games[k] + new$games[i]; team_games$team[k] <- new$team[i] }
  }
  team_games
}

# ------------------------------------------------------------------------------
# Cards
# ------------------------------------------------------------------------------
.pl_round <- function(x, d = 4L) ifelse(is.finite(x), round(x, d), NA_real_)

# Rank qualified rows. Highest first unless lower_is_better; ties share a rank
# (on the value as published, 4 decimals) and are listed by name.
pl_rank_rows <- function(df, lower_is_better) {
  if (!nrow(df)) return(df)
  v <- round(df$value, 6)
  ord <- if (lower_is_better) order(v, df$player) else order(-v, df$player)
  df <- df[ord, , drop = FALSE]
  key <- if (lower_is_better) round(df$value, 4) else -round(df$value, 4)
  df$rank <- as.integer(rank(key, ties.method = "min"))
  df
}

.pl_leader_list <- function(df, key, n = PL_TOP_N) {
  df <- utils::head(df, n)
  lapply(seq_len(nrow(df)), function(i) list(
    rank = if (is.na(df$rank[i])) NULL else df$rank[i], player_id = df$player_id[i], player = df$player[i],
    team = df$team[i], position = if (is.na(df$position[i])) NULL else df$position[i],
    position_group = if (is.na(df$position_group[i])) NULL else df$position_group[i],
    value = .pl_round(df$value[i]), sample = .pl_round(df$sample[i], 1L),
    required = .pl_round(df$required[i], 1L), team_games_played = df$team_games_played[i],
    key = key,
    percentile_league = .pl_ss_num(df, "percentile_league", i),
    z_league = .pl_ss_num(df, "z_league", i),
    percentile_position = .pl_ss_num(df, "percentile_position", i),
    z_position = .pl_ss_num(df, "z_position", i)))
}

# One standard-score field of row i (NA, written as null, when absent).
.pl_ss_num <- function(df, col, i) if (col %in% names(df)) df[[col]][i] else NA_real_

# Reliability gate (front-office#451): the card's status, its note and whether
# its rows may carry a rank or be listed at all. `ss_minimums` is the
# pl_ss_minimums() value; every figure in the note comes from
# leader_methodology.json (the study's split-half curve), never typed here.
pl_reliability_gate <- function(st, status, ss_minimums = pl_ss_minimums()) {
  if (!isTRUE(st$reliability_gate)) return(list(gated = FALSE, status = status, note = NULL))
  mrow <- if (is.null(ss_minimums)) NULL else ss_minimums$minimums[ss_minimums$minimums$key == st$key, , drop = FALSE]
  cv <- if (is.null(ss_minimums)) NULL else ss_minimums$curves[[st$key]]
  cv <- if (is.null(cv)) NULL else cv[!is.na(cv$r), , drop = FALSE]
  fmt_n <- function(n) format(n, big.mark = ",", scientific = FALSE, trim = TRUE)
  at <- function(n) {
    r <- if (is.null(cv)) numeric(0) else cv$r[cv$n == n]
    if (length(r)) sprintf("%.2f", r[1]) else NULL
  }
  note <- switch(status,
    ranked = NULL,
    early_read = {
      n <- if (!is.null(mrow) && nrow(mrow)) mrow$early_read_minimum else NA_real_
      r <- if (is.na(n)) NULL else at(n)
      paste0("Early read, not ranked: in the reliability study ", st$label, " reaches split-half agreement of ",
             if (is.null(r)) "0.5" else r,
             if (is.na(n)) "" else sprintf(" only at %s %s per half", fmt_n(n), PL_UNIT_LABELS[[st$unit]]),
             ", below the 0.7 needed to rank.")
    },
    {
      if (is.null(cv) || !nrow(cv)) {
        paste0("Hidden: the reliability study has no split-half figure for ", st$label,
               ", so it is treated as below the 0.5 bar.")
      } else {
        k <- which.max(cv$r)
        sprintf(paste0("Hidden: in the reliability study %s never reaches split-half agreement of 0.5 ",
                       "(highest %.2f, at %s %s per half). A stat is shown from 0.5 and ranked from 0.7."),
                st$label, cv$r[k], fmt_n(cv$n[k]), PL_UNIT_LABELS[[st$unit]])
      }
    })
  list(gated = TRUE, status = status, note = note)
}

# Assemble a card from a candidate frame (player_id, player, team, position,
# value, sample, team_games_played) for stat `st`.
pl_card <- function(st, cand, through_date, through_date_null_reason = NULL,
                    unavailable_reason = NULL, ss_minimums = pl_ss_minimums()) {
  minimum <- pl_minimum(st)
  if (is.null(cand) || !nrow(cand)) cand <- data.frame(player_id = character(0), player = character(0),
    team = character(0), position = character(0), value = numeric(0), sample = numeric(0),
    team_games_played = numeric(0), stringsAsFactors = FALSE)
  cand$required <- pl_card_required(st, minimum, cand$team_games_played)
  cand$position_group <- pl_position_group(cand$position)
  # Standard scores over the whole per-player pool (not only the card's qualifiers).
  ss <- pl_standard_scores(st, cand, ss_minimums)
  for (f in PL_SS_ROW_FIELDS) cand[[f]] <- ss$scores[[f]]
  floor_min <- pl_minutes_floor(st)
  share_rule <- pl_is_share_rule(st)
  # Small tolerance so 0.70 x team games (floating point) never drops a player at exactly 70%.
  keep <- is.finite(cand$value) & is.finite(cand$required) & cand$sample + 1e-9 >= cand$required
  if (!is.na(floor_min)) {
    mins <- if ("minutes" %in% names(cand)) as.numeric(cand$minutes) else rep(NA_real_, nrow(cand))
    keep <- keep & !is.na(mins) & mins >= pl_required(floor_min, cand$team_games_played)
  }
  q <- cand[keep, , drop = FALSE]
  q <- pl_rank_rows(q, st$lower_is_better)
  gate <- pl_reliability_gate(st, ss$meta$status, ss_minimums)
  leaders <- list(); counts <- list()
  for (p in PL_POSITIONS) {
    sub <- if (p == "all") q else q[!is.na(q$position_group) & q$position_group == p, , drop = FALSE]
    if (p != "all" && nrow(sub)) sub$rank <- as.integer(rank(
      if (st$lower_is_better) round(sub$value, 4) else -round(sub$value, 4), ties.method = "min"))
    counts[[p]] <- nrow(sub)
    if (gate$gated && gate$status != "ranked") {
      # Below the 0.7 bar: never ranked. Below 0.5 (or no figure): not listed at all.
      if (nrow(sub)) sub$rank <- NA_integer_
      if (gate$status != "early_read") sub <- sub[0, , drop = FALSE]
    }
    leaders[[p]] <- .pl_leader_list(sub, st$key)
  }
  empty <- nrow(q) == 0L
  list(
    key = st$key, label = st$label, group = st$group, kind = st$kind, format = .pl_format(st),
    lower_is_better = st$lower_is_better, unit = st$unit, unit_label = PL_UNIT_LABELS[[st$unit]],
    minimum_full_season = minimum, minimum_constant = st$min,
    minimum_rule = if (share_rule) "share_of_team_games" else "scaled_full_season",
    minimum_share_pct = if (share_rule) as.integer(LEADERS_MIN_GAMES_SHARE_PCT) else NULL,
    minimum_minutes_full_season = if (is.na(floor_min)) NULL else floor_min,
    minimum_minutes_constant = st$floor_min,
    through_date = through_date, through_date_null_reason = through_date_null_reason,
    noise_note = st$noise, noise_note_text = if (st$noise) PL_NOISE_TEXT else NULL,
    status = if (empty) "not_enough_games" else "ok",
    status_text = if (empty) PL_NOT_ENOUGH else NULL,
    null_reason = if (!empty) NULL else (unavailable_reason %||%
      if (share_rule) sprintf("No player has played in %d%% of his team's games yet%s.",
              as.integer(LEADERS_MIN_GAMES_SHARE_PCT),
              if (is.na(floor_min)) "" else sprintf(" and reached the minutes bar (%s minutes over a full season, scaled)", format(floor_min, big.mark = ",")))
      else sprintf("No player has reached the scaled minimum yet (%s %s%s over a full season, scaled by team games played).",
              format(minimum, big.mark = ","), PL_UNIT_LABELS[[st$unit]],
              if (is.na(floor_min)) "" else sprintf(" and %s minutes", format(floor_min, big.mark = ",")))),
    candidates = nrow(cand), qualified_count = counts,
    reliability_status = if (gate$gated) gate$status else NULL,
    reliability_note = gate$note,
    leaders = leaders,
    # Internal: this card's standard_scores block entry; pl_build_payload moves
    # it into the block and drops it from the card.
    ss_meta = ss$meta,
    # Internal: what pl_card_views() needs; pl_build_payload turns it into the
    # card's `views` (conference x player group x position) and drops it.
    view_source = list(q = q, gate = gate))
}

# Box-score cards (everything except impact) from season totals.
pl_box_cards <- function(totals, team_games, through_date) {
  tg <- team_games$games[match(totals$team_id, team_games$team_id)]
  cards <- list()
  for (st in PL_STATS) {
    if (st$kind == "rapm") next
    num <- st$num(totals); den <- st$den(totals)
    value <- ifelse(den > 0, num / den, NA_real_)
    # Rates need team context for every game; a player with a game lacking it gets
    # no rate (null, never imputed) and is not ranked.
    if (st$kind == "rate" && !(st$key %in% c("efg_pct", "ts_pct"))) value[totals$ctx_missing_games > 0] <- NA_real_
    sample <- switch(st$unit, games = totals$games, fga = totals$fga, fg3a = totals$fg3a,
                     fta = totals$fta, minutes = totals$min)
    cand <- data.frame(player_id = totals$player_id, player = totals$player, team = totals$team,
                       position = totals$position, value = value, sample = sample,
                       minutes = totals$min, team_games_played = tg, stringsAsFactors = FALSE)
    cards[[st$key]] <- pl_card(st, cand, through_date)
  }
  cards
}

# ------------------------------------------------------------------------------
# RAPM identity and through date (front-office#450, #451)
# ------------------------------------------------------------------------------
# Name key for matching the RAPM fit's names (NBA Stats DISPLAY_FIRST_LAST, with
# accents: "Luka Dončić") to the box-score names (ESPN, "Luka Doncic"): accents
# transliterated, lower case, a trailing Jr./Sr./II/III/IV dropped, letters only.
# Same rule as rapm_engine.R's normalize_player_name(), in base R.
pl_name_key <- function(x) {
  x <- enc2utf8(as.character(x))
  x <- iconv(x, from = "UTF-8", to = "ASCII//TRANSLIT", sub = "")
  x <- tolower(x)
  x <- gsub("\\b(jr|sr|ii|iii|iv)\\.?\\s*$", "", x)
  x <- gsub("[^a-z ]", "", x)
  trimws(gsub("\\s+", " ", x))
}

# One display identity per player on every leader card: the box-score season
# totals (ESPN player id, display name, latest team and position) are the only
# source. Each RAPM row is matched to a totals row by name key; when two totals
# rows share a key, the one on the RAPM row's team wins, otherwise the row stays
# unmatched. Unmatched rows keep the fit's own id, name and team, with no
# position. Returns a data frame aligned with `rapm`.
pl_rapm_identity <- function(rapm, totals) {
  n <- nrow(rapm)
  out <- data.frame(player_id = as.character(rapm$player_id), player = as.character(rapm$player_name),
                    team = pl_norm_abbr(rapm$team), position = rep(NA_character_, n),
                    matched = rep(FALSE, n), stringsAsFactors = FALSE)
  if (!n || is.null(totals) || !nrow(totals)) return(out)
  tk <- pl_name_key(totals$player)
  rk <- pl_name_key(rapm$player_name)
  for (i in seq_len(n)) {
    if (!nzchar(rk[i])) next
    hit <- which(tk == rk[i])
    if (length(hit) > 1L) hit <- hit[totals$team[hit] == out$team[i]]
    if (length(hit) != 1L) next
    out$player_id[i] <- as.character(totals$player_id[hit])
    out$player[i] <- as.character(totals$player[hit])
    out$team[i] <- as.character(totals$team[hit])
    out$position[i] <- as.character(totals$position[hit])
    out$matched[i] <- TRUE
  }
  out
}

# Date of the last game in the RAPM input (front-office#450). The possession table
# (NBA Stats game ids) carries no dates, so each of its games is matched to a
# box-score game (ESPN ids, with dates): within each pair of teams, the k-th
# meeting by NBA Stats game id is the k-th meeting by date. `team_games` has one
# row per team per game: game_id, game_date, team, opponent (regular season).
# Returns list(through_date = "YYYY-MM-DD" or NA, games, matched). The date is NA
# unless every game in the input is matched.
pl_rapm_through_date <- function(possessions, team_map, team_games,
                                 prefixes = c("002")) {
  na_out <- function(games = 0L, matched = 0L) list(through_date = NA_character_, games = games, matched = matched)
  if (is.null(possessions) || !nrow(possessions) || is.null(team_games) || !nrow(team_games)) return(na_out())
  pg <- data.frame(game_id = as.character(possessions$game_id),
                   a = pl_norm_abbr(unname(team_map[as.character(possessions$offense_team_id)])),
                   b = pl_norm_abbr(unname(team_map[as.character(possessions$defense_team_id)])),
                   stringsAsFactors = FALSE)
  pg <- pg[substr(pg$game_id, 1, 3) %in% prefixes, , drop = FALSE]
  pg <- pg[!duplicated(pg$game_id), , drop = FALSE]
  if (!nrow(pg)) return(na_out())
  pair <- function(a, b) ifelse(is.na(a) | is.na(b), NA_character_, ifelse(a < b, paste(a, b), paste(b, a)))
  pg$pair <- pair(pg$a, pg$b)
  eg <- data.frame(game_id = as.character(team_games$game_id),
                   game_date = as.character(as.Date(team_games$game_date)),
                   pair = pair(pl_norm_abbr(team_games$team), pl_norm_abbr(team_games$opponent)),
                   stringsAsFactors = FALSE)
  eg <- eg[!duplicated(eg$game_id) & !is.na(eg$pair) & !is.na(eg$game_date), , drop = FALSE]
  pg <- pg[order(pg$pair, pg$game_id), , drop = FALSE]
  eg <- eg[order(eg$pair, eg$game_date, eg$game_id), , drop = FALSE]
  pg$k <- stats::ave(seq_len(nrow(pg)), pg$pair, FUN = seq_along)
  eg$k <- if (nrow(eg)) stats::ave(seq_len(nrow(eg)), eg$pair, FUN = seq_along) else integer(0)
  hit <- match(paste(pg$pair, pg$k), paste(eg$pair, eg$k))
  hit[is.na(pg$pair)] <- NA_integer_
  matched <- sum(!is.na(hit))
  if (matched < nrow(pg)) return(na_out(nrow(pg), matched))
  list(through_date = max(eg$game_date[hit]), games = nrow(pg), matched = matched)
}

# Impact cards from the leader RAPM fit. Current season only.
pl_rapm_cards <- function(rapm, team_games, totals, season = CURRENT_SEASON,
                          rapm_file = sprintf("cache/%s", LEADERS_RAPM_CACHE_FILE),
                          ss_minimums = pl_ss_minimums()) {
  stats_rapm <- Filter(function(s) s$kind == "rapm", PL_STATS)
  reason <- NULL; cand_base <- NULL
  through <- NULL
  through_reason <- sprintf(paste0("%s carries no through date (fit before the date was recorded, or not every ",
                                   "game in the RAPM input could be dated); RAPM updates in the 09:00 run only."),
                            rapm_file)
  if (is.null(rapm) || !nrow(rapm)) {
    reason <- sprintf("%s is missing or empty, so no RAPM can be shown.", rapm_file)
    through_reason <- reason
  } else {
    rs <- unique(as.integer(rapm$season))
    if (!identical(rs, as.integer(season))) {
      lab <- unique(as.character(rapm$season_label %||% rs))
      reason <- sprintf(paste0("%s holds the %s fit, not %s. RAPM for %s has not been fit yet, ",
                               "and the panel does not fall back to a past season."),
                        rapm_file, paste(lab, collapse = ", "), season_label(season), season_label(season))
      through_reason <- reason
    } else {
      # Through date: the last game in the RAPM input, stored with the fit (#450).
      td <- if ("through_date" %in% names(rapm)) unique(as.character(rapm$through_date)) else NA_character_
      td <- td[!is.na(td) & grepl("^\\d{4}-\\d{2}-\\d{2}$", td)]
      if (length(td) == 1L) through <- td
      # One identity per player: the box-score totals (#451).
      id <- pl_rapm_identity(rapm, totals)
      tg <- team_games$games[match(id$team, pl_norm_abbr(team_games$team))]
      sample <- pmin(as.numeric(rapm$off_possessions), as.numeric(rapm$def_possessions))
      cand_base <- data.frame(player_id = id$player_id, player = id$player,
                              team = id$team, position = id$position, sample = sample, team_games_played = tg,
                              stringsAsFactors = FALSE)
    }
  }
  cards <- list()
  for (st in stats_rapm) {
    cand <- NULL
    if (!is.null(cand_base)) { cand <- cand_base; cand$value <- as.numeric(rapm[[st$rapm_col]]) }
    cards[[st$key]] <- pl_card(st, cand, through_date = through,
      through_date_null_reason = if (is.null(through)) through_reason else NULL,
      unavailable_reason = reason, ss_minimums = ss_minimums)
  }
  cards
}

# ------------------------------------------------------------------------------
# Payload
# ------------------------------------------------------------------------------
# The game windows' rules (League Leaders game windows design, 2026-12-22): every
# figure from the HP_* constants (R/hot_players.R) and, when given, the
# reliability file's bars (docs/research/hot_players_reliability.json). Without
# the file there is no early-read text.
# "5, 9 and 18" from the window sizes (as the methodology heading joins them).
pl_join_and <- function(x) {
  x <- as.character(x)
  if (length(x) <= 1L) return(paste(x, collapse = ""))
  paste(paste(x[-length(x)], collapse = ", "), "and", x[length(x)])
}

pl_window_methods <- function(reliability = NULL, windows = HP_WINDOWS) {
  bars <- reliability$bars
  out <- list(
    games = windows,
    min_minutes_per_game = HP_MIN_MPG,
    active_days = HP_ACTIVE_DAYS,
    opens_after_league_games = HP_MIN_LEAGUE_GAMES,
    qualifying_text = sprintf(paste0(
      "A player qualifies for a last-n-games card with at least n games this season, %s+ minutes a game over ",
      "those n games and a game in the last %d days to the card's through date."),
      format(HP_MIN_MPG), as.integer(HP_ACTIVE_DAYS)),
    opens_text = sprintf("The windows open after %d league games; before that each one waits and the cards show the whole season.",
                         as.integer(HP_MIN_LEAGUE_GAMES)),
    description = paste0(
      "The Last ", pl_join_and(windows), " games options describe games already played: each card averages the player's ",
      "most recent n games, for any team, and ranks qualifying players by that average. ",
      "Percentiles and z-scores compare the window's qualifying players with each other."),
    study = paste0(
      "Each stat and window is ranked, an early read or hidden by the game-window reliability study ",
      "(split-half agreement over n games, past regular seasons)."))
  if (!is.null(bars$ranked) && !is.null(bars$early_read)) {
    out$ranked_bar <- bars$ranked
    out$early_read_bar <- bars$early_read
    out$early_read_text <- sprintf(paste0(
      "Early read, not ranked: in the game-window reliability study this stat's split-half agreement over this ",
      "many games is at least %.2f but below the %.2f needed to rank."),
      as.numeric(bars$early_read), as.numeric(bars$ranked))
  }
  out
}

pl_methods <- function(reliability = NULL) {
  mins <- lapply(PL_STATS, function(st) list(
    key = st$key, label = st$label, unit = st$unit, unit_label = PL_UNIT_LABELS[[st$unit]],
    minimum_full_season = pl_minimum(st), constant = st$min,
    rule = if (pl_is_share_rule(st)) "share_of_team_games" else "scaled_full_season",
    minimum_minutes_full_season = if (is.na(pl_minutes_floor(st))) NULL else pl_minutes_floor(st),
    minimum_minutes_constant = st$floor_min))
  list(
    scaling_rule = sprintf("per-game cards: games >= %d%% of team games played; other cards: required = minimum x team games played / %d",
      as.integer(LEADERS_MIN_GAMES_SHARE_PCT), LEADERS_FULL_SEASON_GAMES),
    scaling_text = sprintf(paste0(
      "Per-game cards (points, rebounds, assists, turnovers, 3-pointers made, offensive rebounds, steals and blocks) ",
      "use the NBA rule: a player must have played in at least %d%% of his current team's games (%d of %d over a full season; ",
      "after 24 team games, 17 games). Turnovers per game also needs the scaled minutes bar. ",
      "Every other minimum is a full-season (%d-game) bar set by the owner after reviewing the reliability study's curves; ",
      "the study did not choose them. That bar scales with the team games played by the player's current team: ",
      "required = minimum x team games played / %d. For example, after 41 team games the free throw %% bar is 125 attempts."),
      as.integer(LEADERS_MIN_GAMES_SHARE_PCT), as.integer(ceiling(round(pl_games_share() * LEADERS_FULL_SEASON_GAMES, 6))),
      LEADERS_FULL_SEASON_GAMES, LEADERS_FULL_SEASON_GAMES, LEADERS_FULL_SEASON_GAMES),
    games_share_pct = as.integer(LEADERS_MIN_GAMES_SHARE_PCT),
    traded_players = paste0(
      "A traded player's sample counts every game he played this season, for any team, and is held to the bar ",
      "of the team he played for most recently."),
    position_note = paste0(
      "Positions are the box-score listing, and some players are listed broadly (for example \"F\"). ",
      "A combined listing such as \"G-F\" counts under its first letter."),
    ranking = "Ranked by per-game average, percentage or rate. For turnovers and turnover rate the lowest figure leads. Ties share a rank.",
    noise_note = paste0(
      "The 3-point %, effective field goal %, true shooting % and RAPM cards are mostly noise at season sample sizes ",
      "(split-half reliability at the chosen minimums: 3P% about 0.26; eFG% and TS% about 0.63; total RAPM about 0.59)."),
    rate_formulas = list(
      efg_pct = "(FG + 0.5 x 3P) / FGA",
      ts_pct  = "PTS / (2 x (FGA + 0.44 x FTA))",
      tov_pct = "100 x TOV / (FGA + 0.44 x FTA + TOV)",
      orb_pct = "100 x ORB x (TmMP / 5) / (MP x (TmORB + OppDRB))",
      drb_pct = "100 x DRB x (TmMP / 5) / (MP x (TmDRB + OppORB))",
      ast_pct = "100 x AST / (((MP / (TmMP / 5)) x TmFG) - FG)",
      usg_pct = "100 x ((FGA + 0.44 x FTA + TOV) x (TmMP / 5)) / (MP x (TmFGA + 0.44 x TmFTA + TmTOV))",
      summing = "Summed over the player's games: value = sum of numerators / sum of denominators. TmMP is the sum of the team's player minutes in that game."),
    refresh = paste0(
      "Box-score and rate cards update in the 09:00 pipeline run and in the evening score refreshes. ",
      "RAPM cards update in the 09:00 run only. Each card shows its own through date."),
    sample = "Regular-season games only. A game counts when the player is not listed as did-not-play and has minutes recorded.",
    study_source_commit = LEADERS_STUDY_SOURCE_COMMIT,
    base_games = LEADERS_FULL_SEASON_GAMES,
    minimums = unname(mins),
    nulls = "Values that cannot be supported are null with a reason; nothing is imputed or synthesised.",
    windows = pl_window_methods(reliability))
}

.pl_cols <- function(df) lapply(as.list(df), function(x) I(if (is.numeric(x)) round(x, 4) else x))

# `players`: pl_player_table() (conference and rookie per player), or NULL for
# no filtered lists (cards then carry no `views`). Players listed on a card but
# not in the table (an unmatched RAPM fit row) are added with rookie unknown and
# the conference of their team in `team_conferences`.
pl_build_payload <- function(totals, team_games, game_ids, impact_cards, sources,
                             now = Sys.time(), season = CURRENT_SEASON,
                             prev_standard_scores = NULL, players = NULL, team_conferences = NULL,
                             windows_input = NULL) {
  through <- if (nrow(totals)) max(totals$last_game_date, na.rm = TRUE) else NULL
  box <- pl_box_cards(totals, team_games, through)
  all_cards <- c(box, impact_cards)
  order_keys <- names(PL_STATS)
  cards <- unname(all_cards[order_keys[order_keys %in% names(all_cards)]])
  ss_block <- pl_standard_scores_block(cards, season_label(season), prev_standard_scores)
  if (!is.null(players)) {
    extra <- do.call(rbind, lapply(cards, function(cd) {
      q <- cd$view_source$q
      if (is.null(q) || !nrow(q)) return(NULL)
      data.frame(player_id = as.character(q$player_id), player = as.character(q$player), team = as.character(q$team),
                 position = as.character(q$position), stringsAsFactors = FALSE)
    }))
    if (!is.null(extra)) {
      extra$position_group <- pl_position_group(extra$position)
      extra$conference <- .pl_conference_of(extra$team, team_conferences)
      extra$rookie <- NA
      players <- pl_merge_players(players, extra)
    }
    cards <- lapply(cards, function(cd) {
      if (!is.null(cd$view_source))
        cd$views <- pl_card_views(cd$view_source$q, players, cd$lower_is_better, cd$view_source$gate)
      cd
    })
  }
  cards <- lapply(cards, function(cd) { cd$ss_meta <- NULL; cd$view_source <- NULL; cd })
  tg <- team_games[order(team_games$team), , drop = FALSE]
  views_meta <- if (is.null(players)) NULL else list(
    players = pl_players_block(players),
    team_conferences = if (is.null(team_conferences)) NULL else as.list(team_conferences[order(names(team_conferences))]),
    filters = pl_filters_block())
  # Game windows (needs the final player table): windows_input is
  # list(recent, league_games, as_of, reliability), or NULL for none. A failure
  # here drops windows and recent_games only (ruling R12, pl_windows_guard()).
  windows_meta <- if (is.null(players) || is.null(windows_input)) NULL else pl_windows_guard(list(
    windows = lw_windows(windows_input$recent, windows_input$league_games, windows_input$as_of,
                         windows_input$reliability, players),
    recent_games = lw_recent_block(windows_input$recent)))
  c(list(
    schema_version = PL_SCHEMA_VERSION,
    generated_at = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    season = season_label(season),
    through_date = through,
    position_filters = lapply(PL_POSITIONS, function(p) list(key = p, label = PL_POSITION_LABELS[[p]])),
    groups = PL_GROUPS,
    cards = cards,
    methods = pl_methods(if (is.null(windows_meta)) NULL else windows_input$reliability),
    sources = sources,
    season_totals = list(
      description = paste0("Per-player season sums behind the box-score cards (numerators, denominators and samples), ",
                           "team games played and the game ids included, so the evening refresh can add new games."),
      game_ids = I(sort(unique(as.character(game_ids)))),
      team_games = .pl_cols(tg),
      players = .pl_cols(totals[order(totals$player_id), , drop = FALSE])),
    standard_scores = ss_block,
    default_window = PL_DEFAULT_WINDOW), views_meta, windows_meta)
}

# Ruling R12 (League Leaders game windows): a failure anywhere in the game
# windows (their inputs, the reliability file, the window cards) never stops the
# leaders stage. The payload is written without `windows` and `recent_games`
# (season cards, players and views as usual), one WARN line names the error and
# a ">>> [LEADERS] game windows skipped:" line goes to the run log, where publish
# check D lists it as isolated and never fatal (tools/publish_web.R).
# Returns `expr`'s value, or NULL after an error.
pl_windows_guard <- function(expr) {
  tryCatch(expr, error = function(e) {
    message(sprintf("[WARN] leaders windows skipped: %s", conditionMessage(e)))
    cat(sprintf(">>> [LEADERS] game windows skipped: %s\n", conditionMessage(e)))
    NULL
  })
}

pl_json_text <- function(payload) {
  # json_verbatim = TRUE would also change how a value the caller had already classed "json" is
  # written, so such a payload takes the old path whole.
  if (pl_json_has_class(payload)) {
    return(as.character(jsonlite::toJSON(payload, auto_unbox = TRUE, pretty = FALSE,
                                         null = "null", na = "null", digits = NA)))
  }
  as.character(jsonlite::toJSON(pl_json_prep(payload), auto_unbox = TRUE, pretty = FALSE,
                                null = "null", na = "null", digits = NA, json_verbatim = TRUE))
}
pl_json_has_class <- function(x) {   # unclass(): a classed list such as POSIXlt is walked as plain fields
  inherits(x, "json") || (is.list(x) && any(vapply(unclass(x), pl_json_has_class, logical(1))))
}

# Speed only; the bytes written are the same. jsonlite dispatches per element on a nested list,
# so the payload's many "rows" blocks (lists of short lists of scalars) took most of a write: 7.7 s
# of 8 for the 1.1 MB file on 2026-12-24, and most of tests/test_leaders_windows.R's run time.
# pl_json_prep() writes each such block in one vectorised call, as a data frame of values, and
# hands it to toJSON() as verbatim JSON. A block it is not sure about (a cell longer than 1 or with
# attributes, an empty vector or list, a column mixing types, a logical NA among numbers) keeps
# the per-element path, so the output is
# byte-identical (tests/test_leaders_windows.R compares the two on its payloads and edge cases).
pl_json_rows_df <- function(x) {
  if (!is.list(x) || !is.null(attributes(x)) || !length(x)) return(NULL)
  if (!all(vapply(x, function(r) is.list(r) && is.null(attributes(r)), logical(1)))) return(NULL)
  w <- unique(lengths(x)); if (length(w) != 1L || w < 1L) return(NULL)
  flat <- unlist(x, recursive = FALSE, use.names = FALSE)
  len <- lengths(flat); typ <- vapply(flat, typeof, "")
  if (any(len > 1L) || !all(vapply(flat, function(v) is.null(attributes(v)), logical(1)))) return(NULL)
  if (any(len == 0L & typ != "NULL")) return(NULL)   # an empty vector or list writes [], not null
  typ[typ %in% c("integer", "double")] <- "num"
  if (!all(typ %in% c("num", "character", "logical", "NULL"))) return(NULL)
  m <- matrix(seq_along(flat), nrow = w)   # column j of the rows is row j of m
  cols <- vector("list", w)
  for (j in seq_len(w)) {
    k <- m[j, ]; tk <- typ[k]; kind <- setdiff(unique(tk), "NULL")
    if (length(kind) > 1L) return(NULL)
    vals <- flat[k[tk != "NULL"]]; v <- unlist(vals, use.names = FALSE)   # a typed NA writes null both ways
    na <- if (!length(kind)) NA else switch(kind, character = NA_character_, logical = NA,
                                            num = if (all(vapply(vals, is.integer, NA))) NA_integer_ else NA_real_)
    col <- rep(na, length(k)); col[tk != "NULL"] <- v
    cols[[j]] <- col
  }
  names(cols) <- paste0("V", seq_len(w))
  as.data.frame(cols, stringsAsFactors = FALSE, optional = TRUE)
}
pl_json_prep <- function(x) {
  # Anything with a class (data frames, dates, versions) or with dimensions is left as it is, so
  # jsonlite writes it, and everything inside it, exactly as before.
  if (!is.list(x) || is.object(x) || !is.null(dim(x))) return(x)
  df <- pl_json_rows_df(x)
  if (!is.null(df)) return(structure(as.character(jsonlite::toJSON(df, dataframe = "values", na = "null", digits = NA)),
                                     class = "json"))
  y <- lapply(x, pl_json_prep); attributes(y) <- attributes(x); y
}

# Stops, writing nothing, when the file as written (line ending included) is
# over LW_MAX_BYTES (owner limit). The size is measured on write_lines_atomic()'s
# temp file, so the target is left as it was.
pl_write_payload <- function(payload, path) {
  txt <- pl_json_text(payload)
  write_lines_atomic(txt, path, useBytes = TRUE, check = "json", writer = function(text, tmp) {
    writeLines(text, tmp, useBytes = TRUE)
    size <- file.size(tmp)
    if (size > LW_MAX_BYTES) stop(sprintf("player_leaders.json is %s bytes, over the 1.5 MB limit",
                                          format(size, scientific = FALSE)), call. = FALSE)
  })
  invisible(path)
}

# Read season totals back out of a published payload.
pl_read_totals <- function(payload) {
  st <- payload$season_totals
  players <- as.data.frame(lapply(st$players, unlist), stringsAsFactors = FALSE)
  if (!nrow(players) || !ncol(players)) players <- pl_empty_totals()
  for (f in PL_ID_FIELDS) players[[f]] <- as.character(players[[f]])
  for (f in PL_SUM_FIELDS) players[[f]] <- as.numeric(players[[f]])
  tg <- as.data.frame(lapply(st$team_games, unlist), stringsAsFactors = FALSE)
  if (!nrow(tg) || !ncol(tg)) tg <- data.frame(team_id = character(0), team = character(0),
                                               games = numeric(0), stringsAsFactors = FALSE)
  tg$team_id <- as.character(tg$team_id); tg$team <- as.character(tg$team); tg$games <- as.numeric(tg$games)
  list(players = players[, c(PL_ID_FIELDS, PL_SUM_FIELDS)], team_games = tg[, c("team_id", "team", "games")],
       game_ids = as.character(unlist(st$game_ids)))
}

# The payload's `recent_games` block -> data frame (LW_RECENT_FIELDS), or NULL
# when the payload has none (schema 1).
pl_read_recent <- function(payload) {
  blk <- payload$recent_games
  if (is.null(blk) || is.null(blk$fields)) return(NULL)
  f <- unlist(blk$fields)
  if (!identical(f, LW_RECENT_FIELDS)) stop("pl_read_recent: recent_games fields are not LW_RECENT_FIELDS", call. = FALSE)
  if (!length(blk$rows)) return(lw_recent(NULL, NA))
  out <- as.data.frame(stats::setNames(lapply(seq_along(f), function(k) {
    v <- lapply(blk$rows, function(r) r[[k]])
    v[vapply(v, is.null, logical(1))] <- NA
    if (f[k] %in% c("min", LW_STATS)) as.numeric(unlist(v)) else as.character(unlist(v))
  }), f), stringsAsFactors = FALSE)
  out
}

# The payload's player table (pl_read_player_table()), or NULL (schema 1).
pl_read_players <- function(payload) pl_read_player_table(payload)

# The refresh's player table: one row per player in `totals`, team and
# position from his newest NBA v NBA game tonight (pl_nba_identity()), else his
# row in the old table, else team NA (only non-NBA games so far); plus the old
# table's other rows (RAPM-only players). Rookie flags come from the old table
# (NA for a player new to it). A new player on an NBA team missing from
# team_conferences stops (pl_player_table()).
pl_refresh_player_table <- function(totals, conf, old_players, night_rows) {
  table <- pl_player_table(totals, conf, prior = NULL, season = CURRENT_SEASON,
                           identity = pl_nba_identity(totals, night_rows, fallback = old_players))
  if (!is.null(old_players)) {
    table$rookie <- old_players$rookie[match(table$player_id, old_players$player_id)]
    table <- pl_merge_players(table, old_players)
  }
  table
}

# ------------------------------------------------------------------------------
# Evening refresh: ESPN game summary -> the same player-game rows
# ------------------------------------------------------------------------------
PL_ESPN_SUMMARY <- "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/summary?event=%s"

# Returns the parsed summary, or NULL (with a warning) on any failure.
pl_espn_fetch_summary <- function(game_id) {
  tryCatch({
    con <- url(sprintf(PL_ESPN_SUMMARY, game_id), open = "rb", headers = c("User-Agent" = "Mozilla/5.0"))
    on.exit(close(con), add = TRUE)
    jsonlite::fromJSON(paste(readLines(con, warn = FALSE), collapse = ""), simplifyVector = FALSE)
  }, error = function(e) {
    warning(sprintf("ESPN summary fetch failed for %s: %s", game_id, conditionMessage(e)), call. = FALSE)
    NULL
  })
}

.pl_split_made_att <- function(x) {
  p <- strsplit(as.character(x), "-", fixed = TRUE)[[1]]
  if (length(p) != 2L) return(c(NA_real_, NA_real_))
  suppressWarnings(as.numeric(p))
}

# Player-game rows (with team context) from one ESPN game summary. Stops when the
# summary lacks the box score, so the caller can leave the leaders file unchanged.
pl_game_rows_from_espn <- function(j, game_id, game_date) {
  box <- j$boxscore
  if (is.null(box$teams) || length(box$teams) != 2L || is.null(box$players) || length(box$players) != 2L) {
    stop(sprintf("summary for %s has no two-team box score", game_id), call. = FALSE)
  }
  team_rows <- lapply(box$teams, function(t) {
    s <- setNames(lapply(t$statistics, `[[`, "displayValue"), vapply(t$statistics, `[[`, "", "name"))
    fg <- .pl_split_made_att(s[["fieldGoalsMade-fieldGoalsAttempted"]] %||% NA)
    ft <- .pl_split_made_att(s[["freeThrowsMade-freeThrowsAttempted"]] %||% NA)
    num <- function(k) suppressWarnings(as.numeric(s[[k]] %||% NA))
    data.frame(game_id = as.character(game_id), team_id = as.character(t$team$id),
               team = pl_norm_abbr(t$team$abbreviation),
               tm_fgm = fg[1], tm_fga = fg[2], tm_fta = ft[2], tm_tov = num("turnovers"),
               tm_oreb = num("offensiveRebounds"), tm_dreb = num("defensiveRebounds"),
               stringsAsFactors = FALSE)
  })
  team <- do.call(rbind, team_rows)
  rows <- list()
  for (side in box$players) {
    tid <- as.character(side$team$id)
    st <- side$statistics[[1]]
    keys <- unlist(st$keys)
    for (a in st$athletes) {
      if (isTRUE(a$didNotPlay)) next
      v <- setNames(as.list(unlist(lapply(a$stats, function(x) x %||% NA))), keys)
      if (!length(a$stats) || is.null(v$minutes) || is.na(suppressWarnings(as.numeric(v$minutes)))) next
      fg <- .pl_split_made_att(v[["fieldGoalsMade-fieldGoalsAttempted"]])
      f3 <- .pl_split_made_att(v[["threePointFieldGoalsMade-threePointFieldGoalsAttempted"]])
      ft <- .pl_split_made_att(v[["freeThrowsMade-freeThrowsAttempted"]])
      n <- function(k) suppressWarnings(as.numeric(v[[k]] %||% NA))
      rows[[length(rows) + 1L]] <- data.frame(
        game_id = as.character(game_id), game_date = as.character(game_date),
        player_id = as.character(a$athlete$id), player = as.character(a$athlete$displayName),
        team_id = tid, team = team$team[match(tid, team$team_id)],
        position = as.character(a$athlete$position$abbreviation %||% NA),
        min = n("minutes"), fgm = fg[1], fga = fg[2], fg3m = f3[1], fg3a = f3[2],
        ftm = ft[1], fta = ft[2], oreb = n("offensiveRebounds"), dreb = n("defensiveRebounds"),
        reb = n("rebounds"), ast = n("assists"), stl = n("steals"), blk = n("blocks"),
        tov = n("turnovers"), pts = n("points"), stringsAsFactors = FALSE)
    }
  }
  if (!length(rows)) stop(sprintf("summary for %s lists no players who played", game_id), call. = FALSE)
  g <- do.call(rbind, rows)
  if (anyNA(g[, c("fgm", "fga", "fg3m", "fg3a", "ftm", "fta", "pts")])) {
    stop(sprintf("summary for %s has unparsable player box-score fields", game_id), call. = FALSE)
  }
  list(players = pl_attach_team_context(g, team[, PL_TEAM_COLS]),
       teams = team[, c("game_id", "team_id", "team")])
}

PL_REFRESH_MAX_GAMES <- 30L

#' Add newly finished games' box scores to player_leaders.json.
#'
#' All or nothing: if any game's summary cannot be fetched or parsed, the file is
#' left exactly as it was (and the caller's score patching is unaffected).
#' @param matchups Matchup rows (game_id, game_date, is_completed).
#' @param fetch_summary function(game_id) -> parsed ESPN summary or NULL.
#' Also rolls the Last 5/9/18 game windows forward from the payload's
#' `recent_games` (schema 2); a payload without them (schema 1) is patched
#' without windows.
#' A failure in the windows block (ruling R12) writes the file without windows
#' and recent_games and logs one "[WARN] leaders windows skipped:" line.
#' @return list(status, n_games, file, windows): windows is "updated",
#'   "skipped_old_schema" or "skipped_error" when the file was written, absent
#'   otherwise.
pl_refresh_leaders <- function(path, matchups, fetch_summary = pl_espn_fetch_summary,
                               max_games = PL_REFRESH_MAX_GAMES, now = Sys.time()) {
  if (!file.exists(path)) return(list(status = "no_file", n_games = 0L, file = NULL))
  payload <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  tot <- pl_read_totals(payload)
  done <- !is.na(matchups$is_completed) & matchups$is_completed
  ids <- as.character(matchups$game_id[done])
  dates <- substr(as.character(matchups$game_date[done]), 1, 10)
  new <- !(ids %in% tot$game_ids)
  if (!any(new)) return(list(status = "up_to_date", n_games = 0L, file = NULL))
  if (sum(new) > max_games) {
    return(list(status = sprintf("skipped: %d games missing, more than %d; left for the 09:00 run", sum(new), max_games),
                n_games = 0L, file = NULL))
  }
  batches <- list(); teams <- list()
  for (k in which(new)) {
    j <- fetch_summary(ids[k])
    if (is.null(j)) return(list(status = sprintf("fetch_failed: %s", ids[k]), n_games = 0L, file = NULL))
    r <- tryCatch(pl_game_rows_from_espn(j, ids[k], dates[k]), error = function(e) e)
    if (inherits(r, "error")) return(list(status = sprintf("parse_failed: %s", conditionMessage(r)), n_games = 0L, file = NULL))
    batches[[length(batches) + 1L]] <- r$players
    teams[[length(teams) + 1L]] <- r$teams
  }
  g <- do.call(rbind, batches)
  players <- pl_add_games(tot$players, g)
  team_games <- pl_add_team_games(tot$team_games, do.call(rbind, teams))
  impact <- Filter(function(cd) identical(cd$group, "impact"), payload$cards)
  names(impact) <- vapply(impact, `[[`, "", "key")
  sources <- payload$sources
  sources$evening_refresh <- sprintf("%d game(s) added from ESPN's public game summary by tools/refresh_live_results.R", length(batches))
  # Filtered lists: the player table is rebuilt from the payload's own rows and
  # team_conferences (no prior-ids file here). Rookie flags are kept; a player new
  # to the table gets rookie unknown. Without team_conferences (schema 1), no views.
  # Every player in recent_games and in tonight's rows is in `players` (season
  # totals), so the table is complete before any p index is assigned.
  conf <- if (is.null(payload$team_conferences)) NULL else unlist(payload$team_conferences)
  old_players <- pl_read_players(payload)
  table <- if (is.null(conf)) NULL else pl_refresh_player_table(players, conf, old_players, g)
  # Game windows: tonight's rows (Hot Players cleaning) join recent_games; the
  # as-of date is the newest game there, and league games grow by tonight's
  # cleaned (NBA v NBA) game ids, the build's count, so an All-Star game in
  # season_totals$game_ids is never counted.
  old_recent <- pl_read_recent(payload)
  windows_input <- NULL
  windows_status <- "skipped_old_schema"
  if (!is.null(old_recent) && !is.null(payload$windows) && !is.null(table)) {
    windows_status <- "updated"
    windows_input <- pl_windows_guard({
      if (is.na(PL_RELIABILITY_FILE)) stop("pl_refresh_leaders: cannot find docs/research/hot_players_reliability.json", call. = FALSE)
      night <- lw_clean_rows(g)
      night <- night[!(night$game_id %in% tot$game_ids), LW_RECENT_FIELDS, drop = FALSE]
      all_recent <- rbind(old_recent[!(old_recent$game_id %in% night$game_id), , drop = FALSE], night)
      miss <- setdiff(unique(all_recent$player_id), table$player_id)
      if (length(miss)) stop(sprintf("pl_refresh_leaders: recent_games player(s) not in the player table: %s",
                                     paste(utils::head(miss, 5L), collapse = ", ")), call. = FALSE)
      as_of <- if (nrow(all_recent)) max(as.character(all_recent$game_date)) else NA_character_
      old_league <- unique(vapply(payload$windows, function(w) as.integer(w$league_games %||% NA_integer_), 0L))
      if (length(old_league) != 1L || is.na(old_league)) stop("pl_refresh_leaders: windows disagree on league_games", call. = FALSE)
      list(recent = lw_recent(all_recent, as_of),
           league_games = old_league + length(unique(night$game_id)), as_of = as_of,
           reliability = jsonlite::fromJSON(PL_RELIABILITY_FILE, simplifyVector = FALSE))
    })
    if (is.null(windows_input)) windows_status <- "skipped_error"
  } else if (!is.null(payload$windows)) {
    message(sprintf("[LEADERS] evening refresh: game windows dropped (the payload has no %s); the 09:00 build restores them",
                    if (is.null(table)) "player table or team conferences" else "recent_games"))
  }
  # The copied-through RAPM cards' views point into the old table's order.
  impact <- lapply(impact, function(cd) {
    if (is.null(table) || is.null(old_players)) cd$views <- NULL
    else if (!is.null(cd$views)) cd$views <- pl_remap_views(cd$views, old_players$player_id, table$player_id)
    cd
  })
  out <- pl_build_payload(players, team_games, c(tot$game_ids, ids[new]), impact, sources, now = now,
                          prev_standard_scores = payload$standard_scores$stats,
                          players = table, team_conferences = conf, windows_input = windows_input)
  # The remap above assumes pl_build_payload added no player to the table.
  if (!is.null(table) && length(out$players$rows) != nrow(table))
    stop("pl_refresh_leaders: the player table grew after p indices were assigned", call. = FALSE)
  # pl_build_payload() dropped the windows after an error (it logged the WARN).
  if (!is.null(windows_input) && is.null(out$windows)) windows_status <- "skipped_error"
  # Nothing schema 2 written (no player table, so no views, and no windows): the
  # file keeps the input's schema_version rather than claiming schema 2.
  if (is.null(out$players) && is.null(out$windows))
    out$schema_version <- as.integer(payload$schema_version %||% 1L)
  pl_write_payload(out, path)
  list(status = "updated", n_games = length(batches), file = path, windows = windows_status)
}

# ------------------------------------------------------------------------------
# Current-season RAPM for the impact cards
# ------------------------------------------------------------------------------
# Fits RAPM on the CURRENT season's possessions with rapm_engine.R's own model and
# writes it to cache/<LEADERS_RAPM_CACHE_FILE>. The ensemble's cache/rapm_ratings.rds
# is never touched. The possession table is re-downloaded every run, because the
# in-progress season grows daily; if that download fails, the last downloaded copy
# of THIS season's possessions is used (real data, one day older). Returns NULL,
# with a message, when there is no current-season data at all.
# `team_games` (game_id, game_date, team, opponent; one row per team per game)
# dates the fit: the last game in its possessions is written beside the ratings
# as `through_date` (front-office#450), with `through_games` and
# `through_games_dated`. NA when not every game can be dated.
pl_fit_leader_rapm <- function(season = CURRENT_SEASON,
                               out_path = file.path(CACHE_DIR, LEADERS_RAPM_CACHE_FILE),
                               engine = "rapm_engine.R", team_games = NULL) {
  old <- Sys.getenv("NBA_SKIP_STAGE_AUTORUN", unset = NA)
  Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
  on.exit(if (is.na(old)) Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN") else
    Sys.setenv(NBA_SKIP_STAGE_AUTORUN = old), add = TRUE)
  tryCatch({
    eng <- new.env(parent = globalenv())
    source(engine, local = eng)
    cache <- eng$load_or_build_possession_cache(season, force_refresh = TRUE)
    if (is.null(cache)) cache <- eng$load_or_build_possession_cache(season, force_refresh = FALSE)
    if (is.null(cache) || is.null(cache$possessions) || !nrow(cache$possessions)) {
      message(sprintf(">>> [LEADERS] No %s possessions published yet; RAPM cards stay empty.", season_label(season)))
      return(NULL)
    }
    fit <- eng$estimate_rapm_from_possessions(cache, out_path = out_path)
    pl_stamp_rapm_through_date(fit, cache, team_games, out_path)
  }, error = function(e) {
    message(">>> [LEADERS] Current-season RAPM fit failed: ", conditionMessage(e))
    NULL
  })
}

# Adds through_date / through_games / through_games_dated to a fit and rewrites
# `out_path`. The prefixes are the engine's own (RAPM_GAME_PREFIXES).
pl_stamp_rapm_through_date <- function(fit, cache, team_games, out_path) {
  if (is.null(fit) || !nrow(fit)) return(fit)
  prefixes <- trimws(strsplit(Sys.getenv("RAPM_GAME_PREFIXES", "002"), ",")[[1]])
  td <- pl_rapm_through_date(cache$possessions, cache$team_map, team_games, prefixes = prefixes)
  fit$through_date <- td$through_date
  fit$through_games <- as.integer(td$games)
  fit$through_games_dated <- as.integer(td$matched)
  message(sprintf(">>> [LEADERS] RAPM input through %s (%d of %d games dated).",
                  if (is.na(td$through_date)) "n/a" else td$through_date, td$matched, td$games))
  saveRDS(fit, out_path)
  fit
}

# Team-game rows (game_id, game_date, team, opponent) from the team box score.
pl_team_game_dates <- function(tb) {
  tb <- as.data.frame(tb)
  if ("season_type" %in% names(tb)) tb <- tb[tb$season_type %in% 2L, , drop = FALSE]
  data.frame(game_id = as.character(tb$game_id), game_date = as.character(as.Date(tb$game_date)),
             team = pl_norm_abbr(tb$team_abbreviation), opponent = pl_norm_abbr(tb$opponent_team_abbreviation),
             stringsAsFactors = FALSE)
}

# ------------------------------------------------------------------------------
# Stage entry point (09:00 pipeline)
# ------------------------------------------------------------------------------
build_player_leaders <- function(season = CURRENT_SEASON,
                                 player_box_path = file.path(CACHE_DIR, sprintf("nba_player_box_%d.rds", season)),
                                 team_box_path = CACHE_MATCHUPS_TEAM_BOX(season),
                                 rapm_path = file.path(CACHE_DIR, LEADERS_RAPM_CACHE_FILE),
                                 output_json = WEB_JSON_PLAYER_LEADERS,
                                 fit_rapm = TRUE,
                                 prior_path = file.path(PROJECT_DIR, "data", "nba_prior_player_ids.csv"),
                                 teams_path = WEB_JSON_PROJECTIONS_SEASON_TEAMS,
                                 reliability_path = file.path(PROJECT_DIR, "docs", "research", "hot_players_reliability.json"),
                                 now = Sys.time()) {
  inputs <- list(
    list(path = player_box_path, what = "current-season input"),
    list(path = team_box_path, what = "current-season input"),
    list(path = prior_path, what = "input (prior-season player ids, data/nba_prior_player_ids.csv)"),
    list(path = teams_path, what = "input (team conferences, projections_season_teams.json)"))
  # The game-window reliability file is read inside the windows guard below: a
  # missing or bad one skips the windows only (ruling R12).
  for (inp in inputs) {
    if (!file.exists(inp$path)) stop(sprintf("build_player_leaders: missing %s %s", inp$what, inp$path), call. = FALSE)
  }
  pb <- readRDS(player_box_path); tb <- readRDS(team_box_path)
  g <- pl_game_rows_from_box(pb, tb)
  totals <- pl_add_games(pl_empty_totals(), g)
  conferences <- pl_team_conferences(teams_path)
  # Team and conference from each player's newest NBA v NBA game (an All-Star
  # game never moves a player; a player with only non-NBA games has team NA).
  players <- pl_player_table(totals, conferences,
                             utils::read.csv(prior_path, colClasses = c("character", "integer")), season,
                             identity = pl_nba_identity(totals, g))
  if (anyNA(players$rookie)) cat(sprintf(paste0("[LEADERS] rookie status not known for %d of %d players; they are ",
                                                "listed under All players only (after a new season starts, run ",
                                                "tools/update_prior_player_ids.R)\n"),
                                         sum(is.na(players$rookie)), nrow(players)))
  tb2 <- as.data.frame(tb)
  if ("season_type" %in% names(tb2)) tb2 <- tb2[tb2$season_type %in% 2L, , drop = FALSE]
  team_games <- pl_team_games_from_rows(data.frame(
    game_id = as.character(tb2$game_id), team_id = as.character(tb2$team_id),
    team = pl_norm_abbr(tb2$team_abbreviation), stringsAsFactors = FALSE))
  if (fit_rapm) pl_fit_leader_rapm(season, out_path = rapm_path, team_games = pl_team_game_dates(tb))
  rapm <- if (file.exists(rapm_path)) as.data.frame(readRDS(rapm_path)) else NULL
  impact <- pl_rapm_cards(rapm, team_games, totals, season,
                          rapm_file = sprintf("cache/%s", basename(rapm_path)))
  sources <- list(
    player_box = sprintf("cache/nba_player_box_%d.rds (hoopR, regular season)", season),
    team_box = sprintf("cache/matchups_team_box_%d.rds (hoopR, regular season)", season),
    rapm = sprintf("cache/%s (%s)", basename(rapm_path), if (is.null(rapm)) "missing" else
      paste(unique(as.character(rapm$data_source)), collapse = "; ")))
  sources$prior_player_ids <- sprintf("data/%s (rookie status)", basename(prior_path))
  sources$team_conferences <- sprintf("%s (conference of each player's current team)", basename(teams_path))
  sources$window_reliability <- sprintf("docs/research/%s (game windows: ranked, early read or hidden, and scale)",
                                        basename(reliability_path))
  # Game windows: Hot Players cleaning and qualifying on the same box scores.
  # Any failure skips the windows only (ruling R12, pl_windows_guard()).
  windows_input <- pl_windows_guard({
    if (!file.exists(reliability_path))
      stop(sprintf("missing input (game-window reliability, hot_players_reliability.json) %s", reliability_path), call. = FALSE)
    clean <- lw_clean_rows(g)
    as_of <- if (nrow(clean)) max(as.character(clean$game_date)) else NA_character_
    list(recent = lw_recent(clean, as_of), league_games = length(unique(clean$game_id)),
         as_of = as_of, reliability = jsonlite::fromJSON(reliability_path, simplifyVector = FALSE))
  })
  payload <- pl_build_payload(totals, team_games, unique(g$game_id), impact, sources, now = now, season = season,
                              players = players, team_conferences = conferences, windows_input = windows_input)
  pl_write_payload(payload, output_json)
  for (w in payload$windows) {
    # Qualifier count from the first card that lists anyone (every shown card counts the same pool).
    n_q <- Filter(Negate(is.null), lapply(w$cards, function(cd) cd$views$all.all.all$count))
    cat(sprintf(">>> [LEADERS] Last %d games: %s\n", w$games, if (identical(w$status, "open"))
      sprintf("open through %s, %s players qualify", w$through_date,
              if (length(n_q)) as.character(n_q[[1]]) else "n/a (every card hidden)")
      else sprintf("waiting (%d of %d league games)", w$league_games, w$opens_after_league_games)))
  }
  ok <- vapply(payload$cards, function(cd) cd$status == "ok", logical(1))
  cat(sprintf(">>> [LEADERS] Wrote %s (through %s): %d of %d cards have qualifiers; empty: %s\n",
              output_json, payload$through_date %||% "n/a", sum(ok), length(ok),
              paste(vapply(payload$cards[!ok], `[[`, "", "key"), collapse = ", ")))
  invisible(payload)
}

if (!nzchar(Sys.getenv("NBA_SKIP_STAGE_AUTORUN"))) {
  build_player_leaders()
}
