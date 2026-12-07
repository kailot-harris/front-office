# ==============================================================================
# export_live_season_lines.R  (NFL_analytics#307 phase 1, Hot & cold season norm)
#
# Writes web/public/data/live_season_lines.json (WEB_JSON_LIVE_SEASON_LINES) on every pipeline
# run (Stage 14.4d): one season total line per offensive player, keyed by the ESPN athlete id.
#
# Why the ESPN id is the key: the live companion's only player identifier is the one ESPN's box
# score returns (web/lib/live/espnAdapter.ts BoxAthleteSchema -> athlete.id). nflverse keys
# everything on gsis_id, so this export does the crossing once, in the pipeline, where a bad
# match rate can stop the run - not in the browser, where a missed player just silently goes
# ungraded. CLAUDE.md's ID-crosswalk rule applies: nflreadr::load_players() supplies
# gsis_id -> espn_id, nflreadr::load_ff_playerids() (player_id_crosswalk.R) fills the few rows
# it misses, and the match rate is asserted (LIVE_SEASON_LINES_MIN_MATCH_RATE) before writing.
# A name-based join is not used at any point.
#
# WHICH STATS A LINE CARRIES (the decision #307 asks for)
# NBA's SeasonLine (NBA_analytics web/lib/live/hotCold.ts) is minutes, points and shot volume,
# because basketball has one scoring currency and a per-minute rate to prorate it with. NFL has
# neither: production splits by role, and a box score reports no per-player playing time. So the
# NFL line is per-game, with games played as the denominator, and carries the three categories
# ESPN's box score reports for offensive players - the same three #307 names as the minimum:
#   passing    completions, attempts, yards, tds, interceptions
#   rushing    carries, yards, tds
#   receiving  receptions, targets, yards, tds
# Totals are exported, never rates: the UI divides by `games` itself, so a changed proration
# rule is a browser change and does not need a pipeline run to take effect. Defensive, kicking,
# punting and return lines are deliberately absent - those categories have no stable per-game
# norm a "hot or cold tonight" read could use (a kicker's attempts are the offense's doing), and
# including them would mean publishing lines the tab would have to ignore.
#
# `games` is the number of weekly stat lines the player has in the season, i.e. games in which
# the player recorded something - nflverse writes no row for a player who did not. That is the
# denominator the per-game norm divides by; a player who was active but never touched the ball
# is not counted as a game, which is the right denominator for comparing production.
#
# Shape: columnar (`players` is a record of equal-length arrays), the same shape NBA's
# player_leaders.json season_totals block uses, so the browser port stays close to NBA's
# seasonLinesFromLeaders(). It is also several times smaller than an array of row objects.
#
# Any missing input, an unparseable stats table or a match rate below the floor stop()s before
# writing, so the stage fails and the publish gate flags the stale file.
# Sourcing defines functions only; run_full_pipeline.R calls run_export_live_season_lines().
# ==============================================================================

if (!exists("WEB_JSON_LIVE_SEASON_LINES") || !exists("LIVE_SEASON_LINES_MIN_MATCH_RATE")) source("config.R")
if (!exists("log_info")) source("logging_utils.R")
if (!exists("load_player_id_crosswalk")) source("player_id_crosswalk.R")

.lsl_iso_now <- function(now = Sys.time()) format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

.lsl_git_commit <- function() {
  out <- tryCatch(suppressWarnings(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)),
                  error = function(e) character(0))
  if (length(out) == 1 && grepl("^[0-9a-f]{40}$", out)) out else NA_character_
}

# The season columns a line carries, nflverse name -> exported name. Order is the order the
# JSON arrays appear in; the exported names are what web/lib/live/hotCold.ts reads.
LSL_STAT_COLUMNS <- c(
  completions           = "completions",
  attempts              = "pass_attempts",
  passing_yards         = "passing_yards",
  passing_tds           = "passing_tds",
  passing_interceptions = "interceptions",
  carries               = "carries",
  rushing_yards         = "rushing_yards",
  rushing_tds           = "rushing_tds",
  receptions            = "receptions",
  targets               = "targets",
  receiving_yards       = "receiving_yards",
  receiving_tds         = "receiving_tds"
)

# ------------------------------------------------------------------------------------------
# lsl_season_totals(): weekly nflverse player stats -> one row per player, season totals.
# Keeps LIVE_SEASON_LINES_SEASON_TYPE rows of `season` only, and only players with at least
# LIVE_SEASON_LINES_MIN_TOUCHES of (pass attempts + carries + targets).
# ------------------------------------------------------------------------------------------
lsl_season_totals <- function(pstats, season = CURRENT_SEASON,
                              season_type = LIVE_SEASON_LINES_SEASON_TYPE,
                              min_touches = LIVE_SEASON_LINES_MIN_TOUCHES) {
  need <- c("player_id", "player_display_name", "position", "team", "season", "week",
            "season_type", names(LSL_STAT_COLUMNS))
  if (!is.data.frame(pstats)) stop("export_live_season_lines: player stats is not a data frame")
  missing <- setdiff(need, names(pstats))
  if (length(missing)) stop("export_live_season_lines: player stats lacks columns: ",
                            paste(missing, collapse = ", "))

  d <- pstats[!is.na(pstats$season) & pstats$season == season &
                !is.na(pstats$season_type) & pstats$season_type == season_type &
                !is.na(pstats$player_id) & nzchar(as.character(pstats$player_id)), , drop = FALSE]
  if (!nrow(d)) stop(sprintf("export_live_season_lines: no %s %s rows in the player stats table",
                             season, season_type))

  for (col in names(LSL_STAT_COLUMNS)) {
    v <- suppressWarnings(as.numeric(d[[col]]))
    v[is.na(v)] <- 0
    d[[col]] <- v
  }
  d$player_id <- as.character(d$player_id)
  d <- d[order(d$player_id, d$week), , drop = FALSE]

  ids <- unique(d$player_id)
  split_idx <- split(seq_len(nrow(d)), factor(d$player_id, levels = ids))
  out <- data.frame(player_id = ids, stringsAsFactors = FALSE)
  out$name <- vapply(split_idx, function(i) as.character(d$player_display_name[i[1]]), character(1), USE.NAMES = FALSE)
  # Position and team from the player's most recent week: a mid-season trade or position change
  # should show the current one next to tonight's box score.
  out$position <- vapply(split_idx, function(i) as.character(d$position[i[length(i)]]), character(1), USE.NAMES = FALSE)
  out$team     <- vapply(split_idx, function(i) as.character(d$team[i[length(i)]]), character(1), USE.NAMES = FALSE)
  out$games    <- vapply(split_idx, length, integer(1), USE.NAMES = FALSE)
  for (col in names(LSL_STAT_COLUMNS)) {
    out[[LSL_STAT_COLUMNS[[col]]]] <- vapply(split_idx, function(i) sum(d[[col]][i]), numeric(1), USE.NAMES = FALSE)
  }

  touches <- out$pass_attempts + out$carries + out$targets
  out <- out[out$games > 0 & touches >= min_touches, , drop = FALSE]
  out[order(out$player_id), , drop = FALSE]
}

# ------------------------------------------------------------------------------------------
# lsl_espn_ids(): gsis_id -> ESPN athlete id. `players` is nflreadr::load_players()
# (gsis_id, espn_id); `crosswalk` is load_player_id_crosswalk() and fills only the rows
# load_players() has no espn_id for. Returns a character vector aligned with `gsis_ids`, NA
# where neither source knows the player. Where both have an id they disagree on, load_players()
# wins: it is nflverse's own table and tracks the current season, while the ff crosswalk is a
# merged third-party list (1 disagreement in 1580 overlapping 2026 players, 2026-12-06).
# ------------------------------------------------------------------------------------------
lsl_espn_ids <- function(gsis_ids, players, crosswalk = NULL) {
  pick <- function(tbl, label) {
    if (is.null(tbl)) return(rep(NA_character_, length(gsis_ids)))
    if (!is.data.frame(tbl) || !all(c("gsis_id", "espn_id") %in% names(tbl)))
      stop("export_live_season_lines: ", label, " lacks gsis_id/espn_id")
    t <- tbl[!is.na(tbl$gsis_id) & !is.na(tbl$espn_id), c("gsis_id", "espn_id"), drop = FALSE]
    t$gsis_id <- as.character(t$gsis_id)
    t <- t[!duplicated(t$gsis_id), , drop = FALSE]      # never guess between two rows for one id
    as.character(t$espn_id)[match(gsis_ids, t$gsis_id)]
  }
  primary <- pick(players, "load_players()")
  ifelse(is.na(primary), pick(crosswalk, "the ff player-id crosswalk"), primary)
}

# ------------------------------------------------------------------------------------------
# build_live_season_lines(): pure builder. `totals` is lsl_season_totals() output. Drops rows
# with no ESPN id (ungradable in the browser) and any ESPN id two players share, then stop()s
# if the matched share fell below min_match_rate.
# ------------------------------------------------------------------------------------------
build_live_season_lines <- function(totals, players, crosswalk = NULL, season = CURRENT_SEASON,
                                    through_date = NA_character_, through_week = NA_integer_,
                                    now = Sys.time(), commit = .lsl_git_commit(),
                                    min_match_rate = LIVE_SEASON_LINES_MIN_MATCH_RATE) {
  if (!nrow(totals)) stop("export_live_season_lines: no players left after the touches filter")
  espn <- lsl_espn_ids(totals$player_id, players, crosswalk)

  matched <- sum(!is.na(espn))
  assert_join_match_rate(matched, nrow(totals), "live_season_lines gsis_id -> espn_id",
                         min_match_rate = min_match_rate)
  rate <- matched / nrow(totals)
  if (rate < min_match_rate) {
    stop(sprintf("export_live_season_lines: only %d/%d (%.1f%%) players crossed to an ESPN athlete id, below the %.0f%% floor (config.R LIVE_SEASON_LINES_MIN_MATCH_RATE) - not writing a mostly-unjoinable file",
                 matched, nrow(totals), rate * 100, min_match_rate * 100))
  }

  keep <- !is.na(espn)
  # One ESPN id standing for two players would attach the wrong season norm to someone's night.
  dupes <- unique(espn[keep][duplicated(espn[keep])])
  if (length(dupes)) {
    log_warn(sprintf("export_live_season_lines: %d ESPN athlete id(s) map to 2+ players this season - dropping rather than guessing.",
                     length(dupes)), call = "build_live_season_lines()",
             ambiguous_ids = paste(utils::head(dupes, 5), collapse = ", "))
    keep <- keep & !(espn %in% dupes)
  }
  t <- totals[keep, , drop = FALSE]
  espn <- espn[keep]
  ord <- order(as.integer(espn), espn)
  t <- t[ord, , drop = FALSE]
  espn <- espn[ord]

  cols <- list(espn_athlete_id = espn, gsis_id = t$player_id, name = t$name,
               position = t$position, team = t$team, games = as.integer(t$games))
  for (col in unname(LSL_STAT_COLUMNS)) cols[[col]] <- as.numeric(t[[col]])

  list(schema_version = LIVE_SEASON_LINES_SCHEMA_VERSION,
       generated_at = .lsl_iso_now(now),
       code_commit = commit,
       season = as.integer(season),
       season_type = LIVE_SEASON_LINES_SEASON_TYPE,
       through_date = if (length(through_date) != 1L || is.na(through_date)) NA_character_ else as.character(through_date),
       through_week = if (length(through_week) != 1L || is.na(through_week)) NA_integer_ else as.integer(through_week),
       stat_columns = unname(LSL_STAT_COLUMNS),
       match_rate = round(rate, 4),
       player_count = nrow(t),
       players = lapply(cols, function(x) if (length(x) == 1L) I(x) else x))
}

# lsl_through(): the last game date and week the exported totals include. The weekly stats
# table carries no date, so the game ids in it are crossed to CACHE_SCHEDULES gameday - that
# date is what the data manifest's lag gate reads, so a season-lines file that stopped
# updating is caught by the same gate every other game-dated artifact goes through.
lsl_through <- function(pstats, schedules, season = CURRENT_SEASON,
                        season_type = LIVE_SEASON_LINES_SEASON_TYPE) {
  d <- pstats[!is.na(pstats$season) & pstats$season == season &
                !is.na(pstats$season_type) & pstats$season_type == season_type, , drop = FALSE]
  week <- if (nrow(d)) suppressWarnings(max(as.integer(d$week), na.rm = TRUE)) else NA_integer_
  date <- NA_character_
  if (nrow(d) && is.data.frame(schedules) && all(c("game_id", "gameday") %in% names(schedules))) {
    gd <- as.character(schedules$gameday)[match(unique(as.character(d$game_id)), as.character(schedules$game_id))]
    gd <- gd[!is.na(gd) & nzchar(gd)]
    if (length(gd)) date <- max(gd)
  }
  list(date = date, week = if (is.finite(week)) as.integer(week) else NA_integer_)
}

run_export_live_season_lines <- function(out_file = WEB_JSON_LIVE_SEASON_LINES,
                                         stats_file = CACHE_DNA_PLAYER_STATS,
                                         players_file = CACHE_LEADERS_PLAYERS,
                                         schedules_file = CACHE_SCHEDULES,
                                         season = CURRENT_SEASON,
                                         crosswalk_fn = load_player_id_crosswalk) {
  for (f in c(stats_file, players_file, schedules_file)) {
    if (!file.exists(f)) stop("export_live_season_lines: missing ", f)
  }
  pstats <- as.data.frame(readRDS(stats_file), stringsAsFactors = FALSE)
  players <- as.data.frame(readRDS(players_file), stringsAsFactors = FALSE)
  schedules <- as.data.frame(readRDS(schedules_file), stringsAsFactors = FALSE)
  # crosswalk_fn is an argument so the offline tests can run this end to end without the
  # nflreadr fetch load_player_id_crosswalk() falls back to when its cache is absent.
  crosswalk <- tryCatch(crosswalk_fn(), error = function(e) {
    log_warn(paste("export_live_season_lines: ff player-id crosswalk unavailable, using load_players() alone:",
                   conditionMessage(e)), call = "run_export_live_season_lines()")
    NULL
  })

  totals <- lsl_season_totals(pstats, season = season)
  through <- lsl_through(pstats, schedules, season = season)
  payload <- build_live_season_lines(totals, players, crosswalk, season = season,
                                     through_date = through$date, through_week = through$week)

  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  txt <- jsonlite::toJSON(payload, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA)
  writeLines(txt, out_file, useBytes = TRUE)
  message(sprintf("  OK wrote %s (%d players, through week %s / %s, %.1f%% id match)", out_file,
                  payload$player_count, as.character(payload$through_week),
                  as.character(payload$through_date), payload$match_rate * 100))
  invisible(payload)
}
