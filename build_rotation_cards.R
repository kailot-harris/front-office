# ==============================================================================
# build_rotation_cards.R
# NBA_analytics#303 (R5), part of the rotation analysis epic #294.
#
# Turns the ridge models of rotation_models.R (R3, #297) into the published
# rotation files of the C0 contract (docs/rotations_contract.md):
#
#   export_rotation_cards(team, season, out_dir)  -> <out_dir>/<team>_cards.json
#   export_rotation_map(team, season, out_dir)    -> <out_dir>/<team>_map.json
#   export_rotation_index(out_dir)                -> <out_dir>/index.json
#
# Both team files are built from the team's stints file written by
# export_rotation_stints() in build_rotation_events.R (R2, #299): the cards are
# fitted on it, and the map's on-court fractions come from its stint clocks. When
# the stints file is not in out_dir yet it is exported there first.
#
# Nothing here writes under web/public/data/; wiring these exports into the
# daily pipeline and the publish gate is R6 (#305).
#
# ------------------------------------------------------------------------------
# Card selection
# ------------------------------------------------------------------------------
# 1. Floors: rotation_floors() gives the minimum shared minutes per stat. Each
#    stat uses ROTATION_FLOOR_MINUTES_<STAT> when config.R defines it (the
#    per-stat reliability study, R4 #302) and ROTATION_FLOOR_MINUTES_DEFAULT
#    otherwise. No floor may be under ROTATION_FLOOR_MINUTES_MIN.
# 2. Family (#317): every stat is "impact" (it has a better direction) or
#    "style" (it does not), from ROTATION_STAT_CATEGORY_<STAT> in config.R via
#    rotation_stat_category(). Only Impact stats are tested and carded. Style
#    stats are not tested, never become cards and stay in the explorer.
# 3. Tests: every qualified pair x Impact stat (shared minutes at or above that
#    stat's floor) with a p-value is one test. All of a team's Impact tests are
#    corrected together with rotation_fdr_pass() / rotation_fdr_adjust() from
#    rotation_models.R: ROTATION_FDR_METHOD (Benjamini-Hochberg) at
#    ROTATION_FDR_Q. A test passes when its adjusted p is <= q and its bootstrap
#    interval excludes zero.
# 4. Shape checks: a passing test also needs a raw figure and a point estimate
#    inside its own percentile interval (contract invariants 11 and 12). A
#    passing test that misses either is counted in `dropped` and left out.
# 5. Ranking: by |adjusted| / se, the size of the adjusted effect in units of
#    its bootstrap standard error (the z behind the p-value), largest first.
#    Ties go to the smaller adjusted p, then contract stat order, then pair ids.
# 6. Caps: walking down the ranking, a finding becomes a card unless the cards
#    are full (ROTATION_MAX_CARDS) or its pair already has
#    ROTATION_MAX_CARDS_PER_PAIR cards; then it goes to `also_passed`. Ranks run
#    1..n over the cards and continue over also_passed.
# 7. near_qualifying: pair x Impact-stat combinations whose shared minutes are
#    under that stat's floor by at most ROTATION_NEAR_QUALIFYING_MINUTES (100),
#    with minutes_needed = floor - minutes, fewest minutes needed first.
# 8. unavailable_reason: null with at least one card, otherwise a neutral
#    sentence saying which part of the bar nothing has cleared yet.
#
# ------------------------------------------------------------------------------
# Map
# ------------------------------------------------------------------------------
# on_court[m] for a player in a game is the overlap of his stints with game
# minute m ([60 (m - 1), 60 m] elapsed seconds) divided by 60, so the five
# fractions of each minute add up to 5 whenever the stints cover the game.
# players[].share is the mean over the season's games of on_court for minutes
# 1..48 (a game the player did not play counts as 0); ot_share is his on-court
# overtime minutes over all of the team's overtime minutes (null with none).
# games[].margin[m] is this team's score margin after the last play-by-play
# event at or before the end of minute m (the running home and away score,
# signed to this team's side); the last entry is checked against the final
# score in the stints file.
# ==============================================================================

if (!exists("ROTATION_FDR_Q") && file.exists("config.R")) source("config.R")
if (!exists("rotation_fdr_pass")) {
  .rc_here <- if (file.exists("rotation_models.R")) "." else {
    a <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
    if (length(a) == 1L) dirname(normalizePath(a)) else "."
  }
  source(file.path(.rc_here, "rotation_models.R"))
}

# Fallbacks so the file can be sourced on its own (values mirror config.R).
if (!exists("ROTATION_FLOOR_MINUTES_MIN"))  ROTATION_FLOOR_MINUTES_MIN <- 100
if (!exists("ROTATION_MAX_CARDS"))          ROTATION_MAX_CARDS <- 9
if (!exists("ROTATION_MAX_CARDS_PER_PAIR")) ROTATION_MAX_CARDS_PER_PAIR <- 3
# The 30 team codes and the teams with live rotation pages (all of them); the
# canonical list is ROTATION_ALL_TEAMS in config.R.
if (!exists("ROTATION_ALL_TEAMS")) {
  ROTATION_ALL_TEAMS <- c("ATL", "BOS", "BKN", "CHA", "CHI", "CLE", "DAL", "DEN", "DET", "GSW",
                          "HOU", "IND", "LAC", "LAL", "MEM", "MIA", "MIL", "MIN", "NOP", "NYK",
                          "OKC", "ORL", "PHI", "PHX", "POR", "SAC", "SAS", "TOR", "UTA", "WAS")
}
if (!exists("ROTATION_PILOT_TEAMS"))        ROTATION_PILOT_TEAMS <- ROTATION_ALL_TEAMS

# Width of the near-qualifying window below each stat's floor, in shared minutes
# (issue #303: "pairs within 100 minutes of a stat's floor").
ROTATION_NEAR_QUALIFYING_MINUTES <- 100

.rc_label <- function(season) sprintf("%d-%02d", as.integer(season) - 1L, as.integer(season) %% 100L)
.rc_time <- function(t = Sys.time()) format(as.POSIXct(t), tz = "UTC", "%Y-%m-%dT%H:%M:%SZ")
.rc_write <- function(obj, path) {
  if (!dir.exists(dirname(path))) dir.create(dirname(path), recursive = TRUE)
  jsonlite::write_json(obj, path, auto_unbox = TRUE, digits = NA, na = "null", null = "null",
                       pretty = FALSE)
  path
}

# ------------------------------------------------------------------------------
# Floors
# ------------------------------------------------------------------------------
rotation_floors <- function(stats = ROTATION_STATS) {
  fl <- setNames(numeric(length(stats)), stats)
  for (s in stats) {
    fl[[s]] <- as.numeric(get0(paste0("ROTATION_FLOOR_MINUTES_", toupper(s)),
                               ifnotfound = ROTATION_FLOOR_MINUTES_DEFAULT))
  }
  low <- !is.finite(fl) | fl < ROTATION_FLOOR_MINUTES_MIN
  if (any(low)) {
    stop(sprintf("rotation_floors: floor(s) under ROTATION_FLOOR_MINUTES_MIN (%s): %s",
                 ROTATION_FLOOR_MINUTES_MIN,
                 paste(sprintf("%s=%s", names(fl)[low], fl[low]), collapse = ", ")))
  }
  fl
}

# ------------------------------------------------------------------------------
# Categories (#317)
# ------------------------------------------------------------------------------
# The category of each stat: "impact" or "style", read from
# ROTATION_STAT_CATEGORY_<STAT>. It sets the test family: only Impact stats are
# tested and carded. A missing or unknown value is an error; there is no
# default.
ROTATION_CATEGORIES <- c("impact", "style")
rotation_stat_category <- function(stat) {
  vapply(as.character(stat), function(s) {
    nm <- paste0("ROTATION_STAT_CATEGORY_", toupper(s))
    v <- get0(nm, ifnotfound = NULL)
    if (is.null(v)) stop(sprintf("rotation_stat_category: %s is not defined (config.R)", nm))
    if (!(length(v) == 1L && v %in% ROTATION_CATEGORIES)) {
      stop(sprintf("rotation_stat_category: %s must be \"impact\" or \"style\", not %s",
                   nm, paste(format(v), collapse = ", ")))
    }
    v
  }, character(1), USE.NAMES = FALSE)
}

# ------------------------------------------------------------------------------
# Selection
# ------------------------------------------------------------------------------
# fit: fit_rotation_models() output for one team (all pair x stat rows).
# Returns list(cards, also_passed, near_qualifying) as data frames, plus
# `tests` (number of Impact tests corrected together), `passed` (tests that
# passed the FDR rule) and `dropped` (passing tests left out by the shape
# checks). Style rows are never tested, carded or listed as near-qualifying.
select_rotation_cards <- function(fit, floors = rotation_floors(),
                                  q = ROTATION_FDR_Q, method = ROTATION_FDR_METHOD,
                                  max_cards = ROTATION_MAX_CARDS,
                                  max_per_pair = ROTATION_MAX_CARDS_PER_PAIR,
                                  near_window = ROTATION_NEAR_QUALIFYING_MINUTES) {
  fit$floor <- unname(floors[fit$stat])
  fit$qualified <- fit$minutes >= fit$floor
  # The family (#317): Impact stats only.
  fit <- fit[rotation_stat_category(fit$stat) == "impact", , drop = FALSE]

  tested <- fit[fit$qualified & is.finite(fit$p_value), , drop = FALSE]
  tested$p_adjusted <- rotation_fdr_adjust(tested$p_value, method = method)
  tested$passed_fdr <- rotation_fdr_pass(tested$p_value, tested$interval_low,
                                         tested$interval_high, q = q, method = method)
  pass <- tested[tested$passed_fdr, , drop = FALSE]
  shape_ok <- is.finite(pass$raw) & is.finite(pass$adjusted) &
    pass$interval_low <= pass$adjusted & pass$adjusted <= pass$interval_high
  dropped <- pass[!shape_ok, , drop = FALSE]
  pass <- pass[shape_ok, , drop = FALSE]

  # Rank by |adjusted| / se: how many bootstrap standard errors the adjusted
  # effect sits from zero. Ties: smaller adjusted p, contract stat order, ids.
  pass$score <- abs(pass$adjusted) / pass$se
  pass <- pass[order(-pass$score, pass$p_adjusted, match(pass$stat, ROTATION_STATS),
                     pass$player_a_id, pass$player_b_id), , drop = FALSE]

  pair <- paste(pass$player_a_id, pass$player_b_id, sep = "|")
  is_card <- logical(nrow(pass))
  per_pair <- list()
  for (i in seq_len(nrow(pass))) {
    used <- per_pair[[pair[i]]] %||% 0L
    if (sum(is_card) < max_cards && used < max_per_pair) {
      is_card[i] <- TRUE
      per_pair[[pair[i]]] <- used + 1L
    }
  }
  cards <- pass[is_card, , drop = FALSE]
  also <- pass[!is_card, , drop = FALSE]
  cards$rank <- seq_len(nrow(cards))
  also$rank <- nrow(cards) + seq_len(nrow(also))

  near <- fit[!fit$qualified & fit$minutes >= fit$floor - near_window, , drop = FALSE]
  # Minutes are written truncated to 2 decimals, so minutes_needed is
  # floor - written minutes and stays positive.
  near$minutes <- floor(near$minutes * 100) / 100
  near$minutes_needed <- near$floor - near$minutes
  near <- near[near$minutes_needed > 0, , drop = FALSE]
  near <- near[order(near$minutes_needed, match(near$stat, ROTATION_STATS),
                     near$player_a_id, near$player_b_id), , drop = FALSE]

  rownames(cards) <- NULL; rownames(also) <- NULL; rownames(near) <- NULL
  list(cards = cards, also_passed = also, near_qualifying = near,
       tests = nrow(tested), passed = sum(tested$passed_fdr), dropped = dropped)
}

# Plain-language reason for an empty card area (null when there is a card).
# The floors quoted are those of the Impact stats, the only ones carded (#317).
rotation_unavailable_reason <- function(sel, floors) {
  if (nrow(sel$cards) > 0) return(NULL)
  fl <- unique(unname(floors[rotation_stat_category(names(floors)) == "impact"]))
  floor_txt <- if (length(fl) == 1L) sprintf("%s shared minutes", format(fl)) else
    sprintf("%s to %s shared minutes, depending on the stat", format(min(fl)), format(max(fl)))
  if (sel$tests == 0L) {
    return(sprintf(paste0("No pair of teammates has reached the minimum of %s yet this season, ",
                          "so no pair has been tested."), floor_txt))
  }
  sprintf(paste0("None of the %d pair and stat combinations tested this season has passed the bar yet: ",
                 "an interval that excludes zero and the false discovery rate check at %s%%."),
          sel$tests, format(100 * ROTATION_FDR_Q))
}

# Card numbers are rounded to 4 decimals unless rounding would move an interval
# end onto zero.
.rc_round <- function(x, keep_sign = FALSE) {
  r <- round(x, 4)
  if (keep_sign && (r == 0 || sign(r) != sign(x))) x else r
}

.rc_card <- function(r, season) {
  low <- .rc_round(r$interval_low, keep_sign = TRUE)
  high <- .rc_round(r$interval_high, keep_sign = TRUE)
  adj <- .rc_round(r$adjusted)
  if (adj < low || adj > high) adj <- r$adjusted
  list(rank = as.integer(r$rank),
       player_a_id = r$player_a_id, player_a_name = r$player_a_name,
       player_b_id = r$player_b_id, player_b_name = r$player_b_name,
       stat = r$stat, adjusted = adj, raw = .rc_round(r$raw),
       interval_low = low, interval_high = high,
       minutes = round(r$minutes, 2), possessions = round(r$possessions, 2),
       passed_fdr = isTRUE(r$passed_fdr),
       explorer = list(season = season, on = list(r$player_a_id, r$player_b_id), off = list()))
}

# ------------------------------------------------------------------------------
# Cards export
# ------------------------------------------------------------------------------
.rc_stints_path <- function(team, season, out_dir, stints_path) {
  if (!is.null(stints_path)) return(stints_path)
  p <- file.path(out_dir, sprintf("%s_stints_%s.json", tolower(team), .rc_label(season)))
  if (!file.exists(p)) {
    if (!exists("export_rotation_stints")) source("build_rotation_events.R")
    export_rotation_stints(team, season, out_dir)
  }
  p
}

# Writes <out_dir>/<team>_cards.json. Returns, invisibly, list(path, selection,
# fit, runtime_s) where runtime_s is the model fit time (all 11 stats, n_boot
# refits).
#   stints_path: the team's stints file (default <out_dir>/<team>_stints_<season>.json,
#                exported there first when missing)
#   n_boot:      bootstrap refits behind each interval (ROTATION_BOOTSTRAP_N)
#   seed:        optional seed for the game draws
export_rotation_cards <- function(team, season, out_dir, stints_path = NULL,
                                  n_boot = ROTATION_BOOTSTRAP_N, seed = NULL,
                                  generated_at = Sys.time()) {
  team <- toupper(team)
  label <- .rc_label(season)
  sp <- .rc_stints_path(team, season, out_dir, stints_path)
  stints <- jsonlite::fromJSON(sp, simplifyVector = FALSE)
  if (!identical(stints$team, team) || !identical(stints$season, label)) {
    stop(sprintf("export_rotation_cards: %s holds %s %s, not %s %s.", sp, stints$team,
                 stints$season, team, label))
  }
  floors <- rotation_floors()
  t0 <- proc.time()[["elapsed"]]
  fit <- fit_rotation_models(stints, floors = floors, n_boot = n_boot, seed = seed)
  runtime <- proc.time()[["elapsed"]] - t0
  sel <- select_rotation_cards(fit, floors)

  rows <- function(df) lapply(seq_len(nrow(df)), function(i) .rc_card(df[i, , drop = FALSE], label))
  near <- lapply(seq_len(nrow(sel$near_qualifying)), function(i) {
    r <- sel$near_qualifying[i, , drop = FALSE]
    list(player_a_id = r$player_a_id, player_a_name = r$player_a_name,
         player_b_id = r$player_b_id, player_b_name = r$player_b_name,
         stat = r$stat, minutes = r$minutes, minutes_needed = round(r$minutes_needed, 2))
  })
  out <- list(team = team, season = label, generated_at = .rc_time(generated_at),
              fdr_q = ROTATION_FDR_Q, bootstrap_n = as.integer(n_boot),
              floors = as.list(floors),
              cards = rows(sel$cards), also_passed = rows(sel$also_passed),
              near_qualifying = near,
              unavailable_reason = rotation_unavailable_reason(sel, floors))
  path <- .rc_write(out, file.path(out_dir, sprintf("%s_cards.json", tolower(team))))
  invisible(list(path = path, selection = sel, fit = fit, runtime_s = runtime))
}

# ------------------------------------------------------------------------------
# Map
# ------------------------------------------------------------------------------
# Margin at the end of each game minute from a game's scoring timeline.
#   t:            elapsed game seconds of each event (non-decreasing in play order)
#   home_score, away_score: running score after each event
#   is_home:      whether the file's team was at home
#   periods:      periods played
#   final_margin: the final margin from this team's side; the last entry must
#                 equal it (an error otherwise)
rotation_minute_margins <- function(t, home_score, away_score, is_home, periods, final_margin) {
  n <- game_length_minutes(periods)
  ok <- is.finite(t) & is.finite(home_score) & is.finite(away_score)
  t <- t[ok]; hs <- cummax(home_score[ok]); as_ <- cummax(away_score[ok])
  side <- if (isTRUE(is_home)) 1 else -1
  m <- vapply(seq_len(n), function(k) {
    i <- which(t <= 60 * k)
    if (!length(i)) 0 else side * (hs[max(i)] - as_[max(i)])
  }, numeric(1))
  if (m[n] != final_margin) {
    stop(sprintf("rotation_minute_margins: last minute margin %s != final margin %s", m[n], final_margin))
  }
  m
}

# Per-game margins from play-by-play rows (hoopR columns) for the games of a
# parsed stints file. Returns a named list game_id -> numeric vector.
rotation_pbp_margins <- function(stints, pbp) {
  pbp$game_id <- as.character(pbp$game_id)
  out <- list()
  for (g in stints$games) {
    rows <- pbp[pbp$game_id == g$game_id, , drop = FALSE]
    if (!nrow(rows)) stop(sprintf("rotation_pbp_margins: no play-by-play for game %s", g$game_id))
    rows <- rows[order(rows$game_play_number), , drop = FALSE]
    out[[g$game_id]] <- rotation_minute_margins(
      event_elapsed_seconds(rows), as.numeric(rows$home_score), as.numeric(rows$away_score),
      g$is_home, g$periods, g$team_points - g$opponent_points)
  }
  out
}

# Builds the map object from a parsed stints file and per-game margins.
rotation_map_from_stints <- function(stints, margins, generated_at = Sys.time()) {
  games <- stints$games
  st <- stints$stints
  names_ <- setNames(vapply(stints$players, function(p) as.character(p$player_name), character(1)),
                     vapply(stints$players, function(p) as.character(p$player_id), character(1)))
  ids <- sort(unique(unlist(lapply(st, function(s) unlist(s$lineup)))))
  by_game <- split(st, vapply(st, function(s) as.character(s$game_id), character(1)))

  reg <- 48L
  share_sum <- matrix(0, length(ids), reg, dimnames = list(ids, NULL))
  ot_on <- setNames(numeric(length(ids)), ids)
  ot_total <- 0
  game_out <- vector("list", length(games))
  for (gi in seq_along(games)) {
    g <- games[[gi]]
    n <- game_length_minutes(g$periods)
    on <- matrix(0, length(ids), n, dimnames = list(ids, NULL))
    for (s in by_game[[g$game_id]] %||% list()) {
      lo <- s$start_clock; hi <- s$end_clock
      first <- floor(lo / 60) + 1L
      last <- ceiling(hi / 60)
      for (m in seq(first, last)) {
        ov <- (min(hi, 60 * m) - max(lo, 60 * (m - 1))) / 60
        if (ov > 0) on[unlist(s$lineup), m] <- on[unlist(s$lineup), m] + ov
      }
    }
    played <- ids[rowSums(on) > 0]
    share_sum <- share_sum + on[, seq_len(reg), drop = FALSE]
    if (n > reg) {
      ot_on <- ot_on + rowSums(on[, (reg + 1):n, drop = FALSE])
      ot_total <- ot_total + (n - reg)
    }
    mg <- margins[[g$game_id]]
    if (length(mg) != n) stop(sprintf("rotation_map_from_stints: game %s margin has %d minutes, want %d",
                                     g$game_id, length(mg), n))
    game_out[[gi]] <- list(
      game_id = g$game_id, game_date = g$game_date, opponent = g$opponent,
      is_home = isTRUE(g$is_home), periods = as.integer(g$periods),
      margin = as.numeric(mg),
      players = lapply(played, function(pid) list(player_id = pid,
                                                  on_court = round(unname(on[pid, ]), 4))))
  }
  ng <- length(games)
  players <- lapply(ids, function(pid) list(
    player_id = pid,
    player_name = if (is.na(names_[pid])) pid else unname(names_[pid]),
    share = round(unname(if (ng) share_sum[pid, ] / ng else share_sum[pid, ]), 4),
    ot_share = if (ot_total > 0) round(unname(ot_on[pid]) / ot_total, 4) else NULL))
  list(team = stints$team, season = stints$season, generated_at = .rc_time(generated_at),
       players = players, games = game_out)
}

# Writes <out_dir>/<team>_map.json from the team's stints file and the season's
# play-by-play (cache/nba_pbp_<season>.rds unless `pbp` is given).
export_rotation_map <- function(team, season, out_dir, stints_path = NULL, pbp = NULL,
                                generated_at = Sys.time()) {
  team <- toupper(team)
  sp <- .rc_stints_path(team, season, out_dir, stints_path)
  stints <- jsonlite::fromJSON(sp, simplifyVector = FALSE)
  if (is.null(pbp)) {
    cache_dir <- if (exists("CACHE_DIR")) CACHE_DIR else "cache"
    pbp <- as.data.frame(readRDS(file.path(cache_dir, sprintf("nba_pbp_%d.rds", as.integer(season)))))
  }
  map <- rotation_map_from_stints(stints, rotation_pbp_margins(stints, pbp), generated_at)
  path <- .rc_write(map, file.path(out_dir, sprintf("%s_map.json", tolower(team))))
  invisible(list(path = path, games = length(map$games), players = length(map$players)))
}

# ------------------------------------------------------------------------------
# Index
# ------------------------------------------------------------------------------
# Writes <out_dir>/index.json: all 30 teams (ROTATION_ALL_TEAMS), pilot_active
# exactly for ROTATION_PILOT_TEAMS (the teams with live rotation pages), and
# the seasons that have stint files in out_dir (the current season always
# first), newest first.
export_rotation_index <- function(out_dir, current_season = CURRENT_SEASON,
                                  generated_at = Sys.time()) {
  cur <- .rc_label(current_season)
  files <- list.files(out_dir, pattern = "^[a-z]{3}_stints_[0-9]{4}-[0-9]{2}[.]json$")
  seasons <- unique(c(cur, sub("^[a-z]{3}_stints_([0-9]{4}-[0-9]{2})[.]json$", "\\1", files)))
  seasons <- seasons[seasons <= cur]
  seasons <- sort(seasons, decreasing = TRUE)
  out <- list(generated_at = .rc_time(generated_at), current_season = cur,
              seasons = as.list(seasons),
              teams = lapply(ROTATION_ALL_TEAMS, function(t)
                list(team = t, pilot_active = t %in% ROTATION_PILOT_TEAMS)))
  invisible(.rc_write(out, file.path(out_dir, "index.json")))
}
