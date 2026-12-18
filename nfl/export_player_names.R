# ==============================================================================
# export_player_names.R - one full display name per player (NFL_analytics#433)
# Path: export_player_names.R
#
# Writes web/public/data/player_names.json (WEB_JSON_PLAYER_NAMES): one row per player with the
# canonical full name and every id the site joins on (GSIS, ESPN athlete id, PFR), plus the short
# forms ("T.Lawrence") the play-by-play feeds use for that player.
#
# Why: nflverse play-by-play and weekly stats write "T.Lawrence". Two published files copied that
# straight through (player_dna_profiles.json, momentum_board.json), so a visitor saw "A.Rodgers" on
# one page and "Aaron Rodgers" on the next, and site search listed 254 short names. The builders
# for those two files now ask this table for the name by GSIS id (pn_apply_names()), so the
# published files are right at the source.
#
# Source of the canonical name: nflreadr::load_players() display_name (CACHE_LEADERS_PLAYERS,
# one row per GSIS id, no duplicates on 2026-12-16). When that is missing, or is itself a short
# form, the 2026 roster full_name, then the weekly stats player_display_name. Never invented: a
# player none of them names is left out of the table and counted in `unresolved`.
#
# Rules (issue #433): key by id, never by name; suffixes and punctuation are shown as the source
# spells them ("Kenneth Walker III", "A.J. Brown" is a full name, not a short form); an ESPN id two
# players share is dropped for both rather than guessed.
#
# Pure builders take data frames, so tests/test_player_names.R runs offline. Only
# run_export_player_names() reads the caches and writes the file.
# ==============================================================================
if (!exists("WEB_JSON_PLAYER_NAMES") || !exists("PLAYER_NAMES_MIN_ESPN_RATE")) source("config.R")
if (!exists("log_info")) source("logging_utils.R")
if (!exists("load_player_id_crosswalk")) source("player_id_crosswalk.R")
if (!exists("lsl_espn_ids")) source("export_live_season_lines.R")
# Atomic writes (NFL_analytics#416): from config.R; loaded here when config.R was skipped.
if (!exists("write_json_atomic", mode = "function")) {
  for (.aw in file.path(c(if (exists("PROJECT_DIR")) PROJECT_DIR, ".", ".."), "R", "atomic_write.R")) {
    if (file.exists(.aw)) { source(.aw, local = TRUE); break }
  }
  rm(.aw)
}

# A play-by-play short form: one or two initials each followed by a period, then a capitalised
# surname glued on with no space ("T.Lawrence", "J.J.McCarthy", "A.O'Connell", "M.Penix Jr.").
# A full name that merely starts with initials ("A.J. Brown", "C.J. Stroud", "J. Michael
# Sturdivant") has a space or another period after them and does not match. The web contract test
# (web/tests/contracts/player_names.contract.test.ts) uses the same expression.
PN_SHORT_FORM_RE <- "^([A-Z]\\.){1,2}\\p{Lu}[\\p{L}'’-]"

# Roster statuses that keep a player in the table even with no 2026 stat line (a player on the
# active roster can still appear in a box score or a pre-game list).
PN_ROSTER_STATUSES <- c("ACT", "RES", "PUP", "SUS", "RSR", "EXE", "RSN")

pn_is_short_form <- function(x) {
  x <- as.character(x)
  !is.na(x) & grepl(PN_SHORT_FORM_RE, x, perl = TRUE)
}

# ------------------------------------------------------------------------------------------
# pn_canonical_names(): the canonical full name for each GSIS id, trying `sources` in order. A
# source value that is NA, empty or itself a short form is skipped. Returns a data frame
# (gsis_id, name, name_source); name is NA where no source had a usable one.
#   sources: named list of data frames, each with gsis_id and name
# ------------------------------------------------------------------------------------------
pn_canonical_names <- function(gsis_ids, sources) {
  out_name <- rep(NA_character_, length(gsis_ids))
  out_src <- rep(NA_character_, length(gsis_ids))
  for (label in names(sources)) {
    s <- sources[[label]]
    if (is.null(s) || !nrow(s)) next
    s <- s[!is.na(s$gsis_id) & !duplicated(as.character(s$gsis_id)), c("gsis_id", "name"), drop = FALSE]
    cand <- as.character(s$name)[match(gsis_ids, as.character(s$gsis_id))]
    usable <- !is.na(cand) & nzchar(trimws(cand)) & !pn_is_short_form(cand)
    take <- is.na(out_name) & usable
    out_name[take] <- trimws(cand[take])
    out_src[take] <- label
  }
  data.frame(gsis_id = gsis_ids, name = out_name, name_source = out_src, stringsAsFactors = FALSE)
}

# ------------------------------------------------------------------------------------------
# pn_build_table(): the rows and the envelope.
#   players   nflreadr::load_players() (gsis_id, display_name, short_name, espn_id, pfr_id,
#             latest_team, last_season, status)
#   stats     weekly player stats, optional (player_id, player_name, player_display_name)
#   rosters   current roster, optional (gsis_id, full_name)
#   crosswalk load_player_id_crosswalk(), optional; fills ESPN / PFR ids load_players() lacks
# Stops, writing nothing, when too few players cross to an ESPN id or when the table does not
# cover the players in `stats` (the join the builders depend on).
# ------------------------------------------------------------------------------------------
pn_build_table <- function(players, season = CURRENT_SEASON, stats = NULL, rosters = NULL,
                           crosswalk = NULL, now = Sys.time(), commit = NA_character_,
                           min_espn_rate = PLAYER_NAMES_MIN_ESPN_RATE,
                           min_stats_rate = PLAYER_NAMES_MIN_STATS_RATE) {
  need <- c("gsis_id", "display_name", "short_name", "espn_id", "pfr_id", "latest_team", "last_season", "status")
  miss <- setdiff(need, names(players))
  if (length(miss)) stop("export_player_names: load_players() lacks ", paste(miss, collapse = ", "), call. = FALSE)
  players <- players[!is.na(players$gsis_id) & nzchar(players$gsis_id), , drop = FALSE]
  players <- players[!duplicated(players$gsis_id), , drop = FALSE]     # never guess between two rows for one id

  stat_ids <- if (is.null(stats)) character(0) else unique(as.character(stats$player_id[!is.na(stats$player_id)]))
  keep <- !is.na(players$last_season) & players$last_season >= season &
    (players$status %in% PN_ROSTER_STATUSES | players$gsis_id %in% stat_ids)
  p <- players[keep, , drop = FALSE]
  if (!nrow(p)) stop("export_player_names: no players left for season ", season, call. = FALSE)
  ids <- as.character(p$gsis_id)

  sources <- list(
    load_players = data.frame(gsis_id = p$gsis_id, name = p$display_name, stringsAsFactors = FALSE),
    roster = if (!is.null(rosters) && all(c("gsis_id", "full_name") %in% names(rosters)))
      data.frame(gsis_id = rosters$gsis_id, name = rosters$full_name, stringsAsFactors = FALSE),
    stats = if (!is.null(stats) && "player_display_name" %in% names(stats))
      data.frame(gsis_id = stats$player_id, name = stats$player_display_name, stringsAsFactors = FALSE))
  nm <- pn_canonical_names(ids, sources)

  espn <- lsl_espn_ids(ids, p, crosswalk)
  pfr_primary <- as.character(p$pfr_id)
  pfr <- pfr_primary
  if (!is.null(crosswalk) && all(c("gsis_id", "pfr_id") %in% names(crosswalk))) {
    cw <- crosswalk[!is.na(crosswalk$gsis_id) & !is.na(crosswalk$pfr_id), , drop = FALSE]
    cw <- cw[!duplicated(cw$gsis_id), , drop = FALSE]
    pfr <- ifelse(is.na(pfr_primary) | !nzchar(pfr_primary), as.character(cw$pfr_id)[match(ids, cw$gsis_id)], pfr_primary)
  }
  # One ESPN id standing for two players would send a clicked name to the wrong profile.
  dupe_espn <- unique(espn[!is.na(espn)][duplicated(espn[!is.na(espn)])])
  if (length(dupe_espn)) {
    log_warn(sprintf("export_player_names: %d ESPN athlete id(s) map to 2+ players - left blank for each.", length(dupe_espn)),
             call = "pn_build_table()", ambiguous_ids = paste(utils::head(dupe_espn, 5), collapse = ", "))
    espn[espn %in% dupe_espn] <- NA_character_
  }

  # Short forms seen: nflverse's own short_name and the weekly stats player_name, by id.
  seen <- data.frame(gsis_id = ids, form = as.character(p$short_name), stringsAsFactors = FALSE)
  if (!is.null(stats) && "player_name" %in% names(stats)) {
    st <- stats[!is.na(stats$player_id) & !is.na(stats$player_name), c("player_id", "player_name"), drop = FALSE]
    seen <- rbind(seen, data.frame(gsis_id = as.character(st$player_id), form = as.character(st$player_name), stringsAsFactors = FALSE))
  }
  seen <- seen[!is.na(seen$form) & nzchar(seen$form), , drop = FALSE]
  forms <- split(seen$form, seen$gsis_id)

  has_name <- !is.na(nm$name)
  unresolved <- sum(!has_name)
  stats_in_table <- if (length(stat_ids)) mean(stat_ids %in% ids[has_name]) else NA_real_
  espn_rate <- mean(!is.na(espn[has_name]))
  if (!is.na(stats_in_table)) {
    assert_join_match_rate(sum(stat_ids %in% ids[has_name]), length(stat_ids), "player_names: stats player ids -> named rows",
                           min_match_rate = min_stats_rate)
    if (stats_in_table < min_stats_rate)
      stop(sprintf("export_player_names: only %.1f%% of the %d players with %d stats rows have a full name (floor %.0f%%) - not writing a table the builders cannot join",
                   stats_in_table * 100, length(stat_ids), season, min_stats_rate * 100), call. = FALSE)
  }
  assert_join_match_rate(sum(!is.na(espn[has_name])), sum(has_name), "player_names: gsis_id -> espn_id", min_match_rate = min_espn_rate)
  if (espn_rate < min_espn_rate)
    stop(sprintf("export_player_names: only %.1f%% of players crossed to an ESPN athlete id (floor %.0f%%) - not writing",
                 espn_rate * 100, min_espn_rate * 100), call. = FALSE)

  rows <- lapply(which(has_name), function(i) {
    f <- unique(forms[[ids[i]]]); f <- f[!is.na(f) & f != nm$name[i]]
    list(id = ids[i], name = nm$name[i],
         team = if (is.na(p$latest_team[i])) NULL else as.character(p$latest_team[i]),
         espn = if (is.na(espn[i])) NULL else espn[i],
         pfr = if (is.na(pfr[i]) || !nzchar(pfr[i])) NULL else pfr[i],
         short = I(as.character(f)))
  })
  rows <- rows[order(vapply(rows, function(r) r$id, ""))]
  list(schema_version = PLAYER_NAMES_SCHEMA_VERSION,
       generated_at = format(as.POSIXct(now, tz = "UTC"), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
       code_commit = commit,
       season = as.integer(season),
       player_count = length(rows),
       unresolved = as.integer(unresolved),
       espn_match_rate = round(espn_rate, 4),
       name_sources = as.list(table(nm$name_source[has_name])),
       players = rows)
}

# ------------------------------------------------------------------------------------------
# Reading the table and applying it. The Play Style, Momentum and rushing builders call these.
# ------------------------------------------------------------------------------------------
pn_read_table <- function(path = WEB_JSON_PLAYER_NAMES) {
  if (!file.exists(path)) return(NULL)
  j <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  if (!length(j$players)) return(NULL)
  data.frame(id = vapply(j$players, function(r) r$id, ""),
             name = vapply(j$players, function(r) r$name, ""), stringsAsFactors = FALSE)
}

# pn_apply_names(): the canonical name for each id, joined by id only. An id the table does not
# know (or a NULL table) keeps its source name; the counts say how many did, and how many of
# those are still a short form. Returns list(names, from_table, kept_source, kept_short).
pn_apply_names <- function(ids, source_names, table, label = "names") {
  ids <- as.character(ids); source_names <- as.character(source_names)
  canon <- if (is.null(table)) rep(NA_character_, length(ids)) else as.character(table$name)[match(ids, table$id)]
  use <- !is.na(canon) & nzchar(canon)
  out <- ifelse(use, canon, source_names)
  res <- list(names = out, from_table = sum(use), kept_source = sum(!use),
              kept_short = sum(!use & pn_is_short_form(source_names)))
  msg <- sprintf("%s: %d name(s) from the player names table by id, %d kept as the source spells them (%d still a short form).",
                 label, res$from_table, res$kept_source, res$kept_short)
  if (res$kept_short > 0L || is.null(table)) log_warn(msg, call = "pn_apply_names()") else log_info(msg, call = "pn_apply_names()")
  res
}

run_export_player_names <- function(out_file = WEB_JSON_PLAYER_NAMES,
                                    players_file = CACHE_LEADERS_PLAYERS,
                                    stats_file = CACHE_DNA_PLAYER_STATS,
                                    rosters_file = CACHE_ROSTERS,
                                    season = CURRENT_SEASON,
                                    crosswalk_fn = load_player_id_crosswalk,
                                    refresh_fn = function() nflreadr::load_players()) {
  # load_players() is one small table: refresh it when missing or older than a day, as Stage 14.4b does.
  if (!file.exists(players_file) ||
      as.numeric(difftime(Sys.time(), file.info(players_file)$mtime, units = "hours")) > 24) {
    fresh <- tryCatch(refresh_fn(), error = function(e) {
      log_warn(paste("export_player_names: load_players() refresh failed:", conditionMessage(e)), call = "run_export_player_names()")
      NULL })
    if (!is.null(fresh) && nrow(fresh)) saveRDS(fresh, players_file)
  }
  if (!file.exists(players_file)) stop("export_player_names: missing ", players_file, call. = FALSE)
  players <- as.data.frame(readRDS(players_file), stringsAsFactors = FALSE)
  read_opt <- function(f) if (!is.null(f) && file.exists(f)) as.data.frame(readRDS(f), stringsAsFactors = FALSE) else NULL
  stats <- read_opt(stats_file)
  if (!is.null(stats) && "season" %in% names(stats)) stats <- stats[!is.na(stats$season) & stats$season == season, , drop = FALSE]
  rosters <- read_opt(rosters_file)
  crosswalk <- tryCatch(crosswalk_fn(), error = function(e) {
    log_warn(paste("export_player_names: ff player-id crosswalk unavailable, using load_players() alone:", conditionMessage(e)),
             call = "run_export_player_names()")
    NULL })
  payload <- pn_build_table(players, season = season, stats = stats, rosters = rosters, crosswalk = crosswalk,
                            commit = tryCatch(trimws(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)[1]),
                                              error = function(e) NA_character_, warning = function(w) NA_character_))
  dir.create(dirname(out_file), showWarnings = FALSE, recursive = TRUE)
  # Shared atomic write (R/atomic_write.R, NFL_analytics#416): checked rename, close
  # warnings are errors, and the file must parse as JSON before it replaces the old one.
  write_json_atomic(payload, out_file, auto_unbox = TRUE, null = "null", na = "null", digits = NA, pretty = FALSE)
  log_info(sprintf("export_player_names: wrote %d players (%d unresolved, ESPN match %.1f%%) to %s",
                   payload$player_count, payload$unresolved, payload$espn_match_rate * 100, out_file), call = "run_export_player_names()")
  invisible(payload)
}
