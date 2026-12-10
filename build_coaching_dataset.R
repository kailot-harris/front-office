# ==============================================================================
# build_coaching_dataset.R  (front-office#291, PA-5: MLB Coaching page)
#
# Writes web/public/data/coaching_staffs.json for the /coaches page and the
# Coaching section of each /teams/[team]/ page: per club, the current manager
# (record with the club, career record, tenure), the rest of the coaching staff,
# who managed the club's games in the current season, and measured per-game
# manager tendencies for that season.
#
# WHERE THE VALUES COME FROM - nothing is typed here. MLB Stats API
# (MLB_COACHING_STATS_API in config.R), cached under cache/coaching/:
#   * /teams/{id}/coaches               the staff listed today (manager + coaches)
#   * /teams/{id}/coaches?season=Y      every manager listed for a club-season,
#                                       MLB_COACHING_HISTORY_START..season
#   * /teams/{id}/coaches?date=D        the manager listed on a game date, used
#                                       to split a club-season between managers
#   * /schedule?sportId=1&season=Y&gameType=R
#                                       regular-season results, one row per game
#   * /game/{gamePk}/boxscore           per game and club: pinch hitters used,
#                                       pitchers used, intentional walks issued,
#                                       sacrifice bunts, stolen-base attempts
#   Club codes and names: the pipeline's team reference table
#   (get_canonical_mlb_teams() in tools/export_web_data.R, read the same way as
#   tools/build_teams_index.R reads it).
#
# CREDITING GAMES TO MANAGERS. A club-season whose listing names one manager is
# credited to that manager when the dated listing on its first and last game
# dates names the same person (or nobody). Otherwise every game is credited to
# the manager listed on that game's date (cd_resolve_game_managers). Records are
# regular season only; ties count as neither a win nor a loss.
#
# Usage (repo root):
#   Rscript --vanilla build_coaching_dataset.R     # fetch (cached) and write
#   source("build_coaching_dataset.R")             # helpers only, no writes
# Pipeline: run_full_pipeline.R Stage 14c (call_fn run_export_coaching), and the
# off-season run (schedule_weekly_offseason.ps1 / .bat Step 2d). Needs jsonlite.
# ==============================================================================

COACHING_FILENAME <- "coaching_staffs.json"
COACHING_TENDENCY_KEYS <- c(
  "pinch_hitters_per_game",
  "pitchers_per_game",
  "intentional_walks_per_game",
  "sac_bunts_per_game",
  "stolen_base_attempts_per_game"
)

.cd_or <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

.cd_cfg <- function(name, default) if (exists(name, inherits = TRUE)) get(name, inherits = TRUE) else default

# ------------------------------------------------------------------------------
# Parsing (pure)
# ------------------------------------------------------------------------------

#' One coaches listing (parsed JSON) -> data.frame(person_id, name, job, job_id, title).
cd_parse_listing <- function(j) {
  r <- .cd_or(j$roster, list())
  chr <- function(f) vapply(r, function(x) {
    v <- f(x)
    if (is.null(v) || !length(v) || is.na(v[1])) NA_character_ else as.character(v[1])
  }, character(1))
  data.frame(
    person_id = suppressWarnings(as.integer(chr(function(x) x$person$id))),
    name      = chr(function(x) x$person$fullName),
    job       = chr(function(x) x$job),
    job_id    = chr(function(x) x$jobId),
    title     = chr(function(x) x$title),
    stringsAsFactors = FALSE
  )
}

#' Manager rows of a parsed listing (Manager / Interim Manager), first row per person.
cd_listing_managers <- function(listing, job_ids = .cd_cfg("MLB_COACHING_MANAGER_JOB_IDS", c("MNGR", "NTRM"))) {
  m <- listing[!is.na(listing$job_id) & listing$job_id %in% job_ids & !is.na(listing$person_id), , drop = FALSE]
  m[!duplicated(m$person_id), , drop = FALSE]
}

#' The one manager a dated listing names, or NA when it names none or several people.
cd_manager_on_listing <- function(listing, job_ids = .cd_cfg("MLB_COACHING_MANAGER_JOB_IDS", c("MNGR", "NTRM"))) {
  m <- cd_listing_managers(listing, job_ids)
  if (nrow(m) == 1L) m$person_id[1] else NA_integer_
}

#' Parsed /schedule JSON -> one row per final regular-season game
#' (game_pk, date, home_id, away_id, winner_id; winner_id NA for a tie).
cd_parse_schedule <- function(j) {
  rows <- list()
  for (dt in .cd_or(j$dates, list())) {
    for (g in .cd_or(dt$games, list())) {
      if (!identical(as.character(.cd_or(g$status$codedGameState, "")), "F")) next
      h <- g$teams$home; a <- g$teams$away
      win <- if (isTRUE(h$isWinner)) h$team$id else if (isTRUE(a$isWinner)) a$team$id else NA
      rows[[length(rows) + 1L]] <- data.frame(
        game_pk = as.integer(g$gamePk),
        date = as.character(.cd_or(g$officialDate, dt$date)),
        home_id = as.integer(h$team$id),
        away_id = as.integer(a$team$id),
        winner_id = as.integer(win),
        stringsAsFactors = FALSE
      )
    }
  }
  if (!length(rows)) {
    return(data.frame(game_pk = integer(0), date = character(0), home_id = integer(0),
                      away_id = integer(0), winner_id = integer(0), stringsAsFactors = FALSE))
  }
  s <- do.call(rbind, rows)
  # A suspended game can be listed on two dates; keep its last (completion) date.
  s <- s[order(s$date), , drop = FALSE]
  s <- s[!duplicated(s$game_pk, fromLast = TRUE), , drop = FALSE]
  rownames(s) <- NULL
  s
}

#' Team-game view of a schedule: two rows per game (team_id, game_pk, date, result W/L/T).
cd_team_games <- function(sched) {
  if (!nrow(sched)) {
    return(data.frame(team_id = integer(0), game_pk = integer(0), date = character(0),
                      result = character(0), stringsAsFactors = FALSE))
  }
  res <- function(team, win) ifelse(is.na(win), "T", ifelse(win == team, "W", "L"))
  out <- rbind(
    data.frame(team_id = sched$home_id, game_pk = sched$game_pk, date = sched$date,
               result = res(sched$home_id, sched$winner_id), stringsAsFactors = FALSE),
    data.frame(team_id = sched$away_id, game_pk = sched$game_pk, date = sched$date,
               result = res(sched$away_id, sched$winner_id), stringsAsFactors = FALSE)
  )
  out[order(out$team_id, out$date, out$game_pk), , drop = FALSE]
}

#' Parsed boxscore JSON -> two rows (team_id, pinch_hitters, pitchers, ibb_issued,
#' sac_bunts, sb_attempts) for one game.
cd_parse_boxscore_usage <- function(j, game_pk) {
  side <- function(t) {
    players <- .cd_or(t$players, list())
    ph <- sum(vapply(players, function(p) {
      any(vapply(.cd_or(p$allPositions, list()), function(a) identical(a$abbreviation, "PH"), logical(1)))
    }, logical(1)))
    num <- function(x) { v <- suppressWarnings(as.numeric(.cd_or(x, NA))); if (is.na(v)) NA_real_ else v }
    bat <- .cd_or(t$teamStats$batting, list()); pit <- .cd_or(t$teamStats$pitching, list())
    data.frame(
      game_pk = as.integer(game_pk),
      team_id = as.integer(t$team$id),
      pinch_hitters = as.numeric(ph),
      pitchers = as.numeric(length(.cd_or(t$pitchers, list()))),
      ibb_issued = num(pit$intentionalWalks),
      sac_bunts = num(bat$sacBunts),
      sb_attempts = num(bat$stolenBases) + num(bat$caughtStealing),
      stringsAsFactors = FALSE
    )
  }
  rbind(side(j$teams$away), side(j$teams$home))
}

# ------------------------------------------------------------------------------
# Crediting games to managers (pure; the dated-listing lookup is injected)
# ------------------------------------------------------------------------------

#' Manager per game date of one club-season.
#'
#' @param game_dates character YYYY-MM-DD dates the club played
#' @param lookup function(date) -> person_id (integer) or NA: the manager the
#'   dated listing names on that date
#' @param step read every `step`-th date first, then every date between two
#'   reads that differ
#' @return named integer vector, date -> person_id (NA only when no read named anyone)
cd_resolve_game_managers <- function(game_dates, lookup, step = .cd_cfg("MLB_COACHING_PROBE_STEP", 7L)) {
  d <- sort(unique(as.character(game_dates)))
  n <- length(d)
  if (!n) return(stats::setNames(integer(0), character(0)))
  who <- rep(NA_integer_, n)
  read <- rep(FALSE, n)
  probe <- function(i) {
    if (!read[i]) {
      who[i] <<- as.integer(lookup(d[i]))[1]
      read[i] <<- TRUE
    }
  }
  for (i in unique(c(seq(1L, n, by = step), n))) probe(i)
  repeat {
    k <- which(read)
    widened <- FALSE
    for (j in seq_len(length(k) - 1L)) {
      a <- k[j]; b <- k[j + 1L]
      if (b - a > 1L && !identical(who[a], who[b])) {
        for (i in (a + 1L):(b - 1L)) probe(i)
        widened <- TRUE
      }
    }
    if (!widened) break
  }
  # Dates between two equal reads take that manager.
  k <- which(read)
  for (j in seq_len(length(k) - 1L)) {
    a <- k[j]; b <- k[j + 1L]
    if (b - a > 1L) who[(a + 1L):(b - 1L)] <- who[a]
  }
  # A date whose listing names nobody keeps the manager of the previous game date
  # (the listing can drop a manager on the day he leaves); leading gaps take the next.
  for (i in seq_len(n)[-1L]) if (is.na(who[i])) who[i] <- who[i - 1L]
  for (i in rev(seq_len(n - 1L))) if (is.na(who[i])) who[i] <- who[i + 1L]
  stats::setNames(who, d)
}

#' Credit one club-season's games.
#'
#' @param games cd_team_games() rows of this club and season
#' @param listed person_ids the season listing names as manager
#' @param lookup dated-listing lookup, as in cd_resolve_game_managers
#' @return games with person_id and method ("season_listing" | "dated_listing")
cd_credit_team_season <- function(games, listed, lookup, step = .cd_cfg("MLB_COACHING_PROBE_STEP", 7L)) {
  if (!nrow(games)) return(cbind(games, person_id = integer(0), method = character(0)))
  listed <- unique(listed[!is.na(listed)])
  dates <- sort(unique(games$date))
  if (length(listed) == 1L) {
    ends <- c(lookup(dates[1]), lookup(dates[length(dates)]))
    if (all(is.na(ends) | ends == listed)) {
      games$person_id <- listed
      games$method <- "season_listing"
      return(games)
    }
  }
  by_date <- cd_resolve_game_managers(dates, lookup, step)
  games$person_id <- unname(by_date[games$date])
  if (all(is.na(games$person_id)) && length(listed) == 1L) {
    games$person_id <- listed
    games$method <- "season_listing"
    return(games)
  }
  games$method <- "dated_listing"
  games
}

# ------------------------------------------------------------------------------
# Aggregation (pure)
# ------------------------------------------------------------------------------

.cd_wl <- function(r) list(wins = sum(r == "W"), losses = sum(r == "L"), games = length(r))

#' Record block for one person from credited games (all clubs, or one club).
cd_record <- function(credits, person_id, team_id = NULL, history_start = .cd_cfg("MLB_COACHING_HISTORY_START", 1990L)) {
  x <- credits[!is.na(credits$person_id) & credits$person_id == person_id, , drop = FALSE]
  if (!is.null(team_id)) x <- x[x$team_id == team_id, , drop = FALSE]
  if (!nrow(x)) return(NULL)
  wl <- .cd_wl(x$result)
  seasons <- sort(unique(x$season))
  out <- list(
    wins = wl$wins, losses = wl$losses, games = wl$games,
    win_pct = if (wl$wins + wl$losses > 0) round(wl$wins / (wl$wins + wl$losses), 3) else NULL,
    first_season = min(seasons), last_season = max(seasons), seasons = length(seasons)
  )
  if (is.null(team_id)) {
    out$clubs <- length(unique(x$team_id))
    out$possibly_truncated <- min(seasons) <= history_start
  }
  out
}

#' First season of the person's current unbroken run of seasons with this club,
#' ending at the latest season he has games with it; NULL with no games.
cd_stint_start <- function(credits, person_id, team_id) {
  s <- sort(unique(credits$season[!is.na(credits$person_id) & credits$person_id == person_id &
                                    credits$team_id == team_id]))
  if (!length(s)) return(NULL)
  i <- length(s)
  while (i > 1L && s[i - 1L] == s[i] - 1L) i <- i - 1L
  s[i]
}

.cd_rate <- function(total, n, min_n) {
  list(value = if (n >= min_n && n > 0) round(total / n, 2) else NULL, n = as.integer(n), min_n = as.integer(min_n))
}

#' Per-game tendencies over a set of team-game usage rows.
cd_tendencies <- function(usage, min_n = .cd_cfg("MLB_COACHING_MIN_GAMES", 20L)) {
  n <- nrow(usage)
  tot <- function(col) sum(usage[[col]], na.rm = TRUE)
  list(
    games = as.integer(n),
    pinch_hitters_per_game = .cd_rate(tot("pinch_hitters"), n, min_n),
    pitchers_per_game = .cd_rate(tot("pitchers"), n, min_n),
    intentional_walks_per_game = .cd_rate(tot("ibb_issued"), n, min_n),
    sac_bunts_per_game = .cd_rate(tot("sac_bunts"), n, min_n),
    stolen_base_attempts_per_game = .cd_rate(tot("sb_attempts"), n, min_n)
  )
}

#' Build the payload (pure).
#'
#' @param teams_ref data.frame(team_id, team, full_name)
#' @param staff_now named list team_id (character) -> parsed listing of today's staff
#' @param credits credited team-games: season, team_id, game_pk, date, result, person_id
#' @param usage per team-game usage for `season` (cd_parse_boxscore_usage rows)
#' @param person_names named character person_id -> name, for managers not on a staff listing
cd_build_payload <- function(teams_ref, staff_now, credits, usage, person_names, season,
                             now = Sys.time(),
                             history_start = .cd_cfg("MLB_COACHING_HISTORY_START", 1990L),
                             min_n = .cd_cfg("MLB_COACHING_MIN_GAMES", 20L),
                             job_ids = .cd_cfg("MLB_COACHING_MANAGER_JOB_IDS", c("MNGR", "NTRM"))) {
  season <- as.integer(season)
  cur <- credits[credits$season == season & !is.na(credits$person_id), , drop = FALSE]
  use <- merge(usage, cur[, c("game_pk", "team_id", "person_id")], by = c("game_pk", "team_id"))
  tend_for <- function(pid, team_id = NULL) {
    u <- use[use$person_id == pid, , drop = FALSE]
    if (!is.null(team_id)) u <- u[u$team_id == team_id, , drop = FALSE]
    if (!nrow(u)) return(NULL)
    t <- cd_tendencies(u, min_n)
    t$season <- season
    t$teams <- as.list(teams_ref$team[match(sort(unique(u$team_id)), teams_ref$team_id)])
    t
  }
  ref <- teams_ref[order(teams_ref$team), , drop = FALSE]
  teams <- lapply(seq_len(nrow(ref)), function(i) {
    tid <- as.integer(ref$team_id[i])
    lst <- staff_now[[as.character(tid)]]
    if (is.null(lst)) lst <- cd_parse_listing(list())
    mgrs <- cd_listing_managers(lst, job_ids)
    # Today's manager: the Manager row, else an Interim Manager row.
    pick <- if (any(mgrs$job_id == "MNGR")) which(mgrs$job_id == "MNGR")[1] else if (nrow(mgrs)) 1L else NA_integer_
    manager <- NULL
    if (!is.na(pick)) {
      pid <- mgrs$person_id[pick]
      manager <- list(
        person_id = pid,
        name = mgrs$name[pick],
        title = mgrs$title[pick],
        interim = identical(mgrs$job_id[pick], "NTRM"),
        club_stint_first_season = cd_stint_start(credits, pid, tid),
        club_record = cd_record(credits, pid, tid, history_start),
        career_record = cd_record(credits, pid, NULL, history_start),
        tendencies = tend_for(pid)
      )
    }
    staff_rows <- lst[!(lst$person_id %in% mgrs$person_id) | is.na(lst$job_id) | !(lst$job_id %in% job_ids), , drop = FALSE]
    staff <- lapply(seq_len(nrow(staff_rows)), function(k) list(
      person_id = staff_rows$person_id[k], name = staff_rows$name[k],
      job = staff_rows$job[k], title = staff_rows$title[k]))
    tg <- cur[cur$team_id == tid, , drop = FALSE]
    season_managers <- list()
    if (nrow(tg)) {
      firsts <- tapply(tg$date, tg$person_id, min)
      for (pid in as.integer(names(sort(firsts)))) {
        r <- tg$result[tg$person_id == pid]
        wl <- .cd_wl(r)
        season_managers[[length(season_managers) + 1L]] <- list(
          person_id = pid,
          name = unname(.cd_or(person_names[as.character(pid)], NA_character_)),
          first_game = unname(firsts[as.character(pid)]),
          last_game = max(tg$date[tg$person_id == pid]),
          wins = wl$wins, losses = wl$losses, games = wl$games,
          tendencies = tend_for(pid, tid)
        )
      }
    }
    list(
      team = ref$team[i],
      team_name = ref$full_name[i],
      manager = manager,
      staff = staff,
      season_managers = season_managers
    )
  })
  league <- cd_tendencies(usage, min_n)
  league$season <- season
  list(
    generated_at = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    season = season,
    staff_as_of = format(now, "%Y-%m-%d", tz = "UTC"),
    history_start_season = as.integer(history_start),
    through_date = if (nrow(cur)) max(cur$date) else NULL,
    min_games = as.integer(min_n),
    source = "MLB Stats API",
    league_tendencies = league,
    teams = teams
  )
}

# ------------------------------------------------------------------------------
# Fetching and caching (network)
# ------------------------------------------------------------------------------

cd_fetch_json <- function(url, tries = 3L) {
  err <- NULL
  for (i in seq_len(tries)) {
    out <- tryCatch(jsonlite::fromJSON(url, simplifyVector = FALSE), error = function(e) { err <<- e; NULL })
    if (!is.null(out)) return(out)
    Sys.sleep(i)
  }
  stop(sprintf("build_coaching_dataset: request failed after %d tries: %s (%s)",
               tries, url, if (is.null(err)) "no response" else conditionMessage(err)), call. = FALSE)
}

.cd_api <- function() .cd_cfg("MLB_COACHING_STATS_API", "https://statsapi.mlb.com/api/v1")

.cd_cached <- function(file, refresh, fetch) {
  if (!refresh && file.exists(file)) return(readRDS(file))
  val <- fetch()
  dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
  saveRDS(val, file)
  val
}

LISTING_FIELDS <- "roster,person,id,fullName,job,jobId,title"

#' Season listings of every club: list team_id -> parsed listing. Past seasons are
#' read from cache once fetched; the current season is refetched.
cd_season_listings <- function(season, team_ids, cache_dir, refresh = FALSE) {
  .cd_cached(file.path(cache_dir, sprintf("coach_listings_%d.rds", season)), refresh, function() {
    out <- lapply(team_ids, function(tid) cd_parse_listing(cd_fetch_json(sprintf(
      "%s/teams/%d/coaches?season=%d&fields=%s", .cd_api(), tid, season, LISTING_FIELDS))))
    stats::setNames(out, as.character(team_ids))
  })
}

cd_current_listings <- function(team_ids) {
  out <- lapply(team_ids, function(tid) cd_parse_listing(cd_fetch_json(sprintf(
    "%s/teams/%d/coaches?fields=%s", .cd_api(), tid, LISTING_FIELDS))))
  stats::setNames(out, as.character(team_ids))
}

cd_season_schedule <- function(season, cache_dir, refresh = FALSE) {
  .cd_cached(file.path(cache_dir, sprintf("schedule_%d.rds", season)), refresh, function() {
    cd_parse_schedule(cd_fetch_json(sprintf(
      "%s/schedule?sportId=1&season=%d&gameType=R&fields=dates,date,games,gamePk,officialDate,status,codedGameState,teams,away,home,team,id,isWinner",
      .cd_api(), season)))
  })
}

#' Dated-listing lookup for one club, memoised in cache/coaching/dated_<season>.rds.
cd_make_date_lookup <- function(team_id, season, cache_dir, job_ids) {
  file <- file.path(cache_dir, sprintf("dated_%d.rds", season))
  function(date) {
    memo <- if (file.exists(file)) readRDS(file) else
      data.frame(team_id = integer(0), date = character(0), person_id = integer(0), stringsAsFactors = FALSE)
    hit <- memo$person_id[memo$team_id == team_id & memo$date == date]
    if (length(hit)) return(hit[1])
    pid <- cd_manager_on_listing(cd_parse_listing(cd_fetch_json(sprintf(
      "%s/teams/%d/coaches?date=%s&fields=%s", .cd_api(), team_id, date, LISTING_FIELDS))), job_ids)
    memo <- rbind(memo, data.frame(team_id = as.integer(team_id), date = date, person_id = pid,
                                   stringsAsFactors = FALSE))
    saveRDS(memo, file)
    pid
  }
}

#' Per-game usage for the given games, fetched once per game and kept in cache.
cd_game_usage <- function(game_pks, season, cache_dir) {
  file <- file.path(cache_dir, sprintf("game_usage_%d.rds", season))
  have <- if (file.exists(file)) readRDS(file) else NULL
  todo <- setdiff(game_pks, if (is.null(have)) integer(0) else have$game_pk)
  fresh <- list()
  for (k in seq_along(todo)) {
    g <- todo[k]
    j <- cd_fetch_json(sprintf(
      "%s/game/%d/boxscore?fields=teams,away,home,team,id,pitchers,players,allPositions,abbreviation,teamStats,pitching,batting,intentionalWalks,sacBunts,stolenBases,caughtStealing",
      .cd_api(), g))
    fresh[[length(fresh) + 1L]] <- cd_parse_boxscore_usage(j, g)
    if (length(fresh) >= 200L || k == length(todo)) {
      have <- rbind(have, do.call(rbind, fresh))
      fresh <- list()
      dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
      saveRDS(have, file)
      message(sprintf("[build_coaching_dataset] boxscores cached: %d of %d new", k, length(todo)))
    }
  }
  if (is.null(have)) return(cd_parse_boxscore_usage(list(teams = list()), NA_integer_)[0, ])
  have[have$game_pk %in% game_pks, , drop = FALSE]
}

#' Team reference table, read from tools/export_web_data.R as build_teams_index.R does.
cd_teams_ref <- function(source_file = file.path("tools", "export_web_data.R")) {
  exprs <- parse(source_file, keep.source = FALSE)
  hit <- Filter(function(e) {
    is.call(e) && length(e) == 3L && as.character(e[[1]]) %in% c("<-", "=") &&
      identical(as.character(e[[2]]), "get_canonical_mlb_teams")
  }, as.list(exprs))
  if (length(hit) != 1L) stop("build_coaching_dataset: get_canonical_mlb_teams() not found once.", call. = FALSE)
  env <- new.env(parent = globalenv())
  eval(hit[[1]], envir = env)
  t <- as.data.frame(get("get_canonical_mlb_teams", envir = env)(), stringsAsFactors = FALSE)
  t[, c("team_id", "team", "full_name")]
}

# ------------------------------------------------------------------------------
# Pipeline entry point
# ------------------------------------------------------------------------------

#' Fetch (with cache), credit games, build and write coaching_staffs.json.
run_export_coaching <- function(out_path = .cd_cfg("WEB_JSON_COACHING_STAFFS", file.path("web", "public", "data", COACHING_FILENAME)),
                                cache_dir = if (exists("cache_path", mode = "function")) cache_path("coaching") else file.path("cache", "coaching"),
                                season = .cd_cfg("MLB_CURRENT_SEASON", as.integer(format(Sys.Date(), "%Y"))),
                                history_start = .cd_cfg("MLB_COACHING_HISTORY_START", 1990L),
                                teams_source = file.path("tools", "export_web_data.R"),
                                now = Sys.time()) {
  job_ids <- .cd_cfg("MLB_COACHING_MANAGER_JOB_IDS", c("MNGR", "NTRM"))
  step <- .cd_cfg("MLB_COACHING_PROBE_STEP", 7L)
  season <- as.integer(season)
  ref <- cd_teams_ref(teams_source)
  if (nrow(ref) != 30L || anyDuplicated(ref$team_id)) stop("build_coaching_dataset: team table is not 30 clubs.", call. = FALSE)
  team_ids <- as.integer(ref$team_id)

  staff_now <- cd_current_listings(team_ids)
  seasons <- seq.int(as.integer(history_start), season)
  listings <- lapply(seasons, function(y) cd_season_listings(y, team_ids, cache_dir, refresh = (y >= season)))
  names(listings) <- as.character(seasons)

  # People whose records the page shows: today's managers and every manager
  # listed by a club in the current season.
  names_by_id <- character(0)
  add_names <- function(l) for (x in l) {
    m <- cd_listing_managers(x, job_ids)
    names_by_id[as.character(m$person_id)] <<- m$name
  }
  add_names(staff_now)
  add_names(listings[[as.character(season)]])
  wanted <- as.integer(names(names_by_id))

  credits <- list()
  for (y in seasons) {
    tg_all <- NULL
    for (tid in team_ids) {
      listed <- cd_listing_managers(listings[[as.character(y)]][[as.character(tid)]], job_ids)$person_id
      if (!length(listed)) next
      if (y != season && !any(listed %in% wanted)) next
      if (is.null(tg_all)) tg_all <- cd_team_games(cd_season_schedule(y, cache_dir, refresh = (y >= season)))
      games <- tg_all[tg_all$team_id == tid, , drop = FALSE]
      if (!nrow(games)) next
      cr <- cd_credit_team_season(games, listed, cd_make_date_lookup(tid, y, cache_dir, job_ids), step)
      cr$season <- y
      credits[[length(credits) + 1L]] <- cr
    }
  }
  credits <- do.call(rbind, credits)
  # Name any credited current-season manager the listings above did not name.
  cur_ids <- unique(credits$person_id[credits$season == season & !is.na(credits$person_id)])
  for (pid in setdiff(as.character(cur_ids), names(names_by_id))) {
    p <- cd_fetch_json(sprintf("%s/people/%s?fields=people,id,fullName", .cd_api(), pid))
    names_by_id[pid] <- as.character(.cd_or(p$people[[1]]$fullName, NA_character_))
  }

  cur_games <- unique(credits$game_pk[credits$season == season])
  usage <- cd_game_usage(cur_games, season, cache_dir)
  payload <- cd_build_payload(ref, staff_now, credits, usage, names_by_id, season, now,
                              history_start = history_start, job_ids = job_ids)
  dir.create(dirname(out_path), recursive = TRUE, showWarnings = FALSE)
  writeLines(jsonlite::toJSON(payload, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA),
             out_path, useBytes = TRUE)
  invisible(out_path)
}

local({
  argv <- commandArgs(trailingOnly = FALSE)
  files <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  me <- files[grepl("build_coaching_dataset[.]R$", files)]
  if (!length(me)) return(invisible(NULL))
  root <- normalizePath(dirname(me[1]), winslash = "/", mustWork = FALSE)
  setwd(root)
  suppressPackageStartupMessages(library(jsonlite))
  Sys.setenv(MLB_SKIP_MANIFEST_AUTORUN = "1")
  source("config.R")
  out <- run_export_coaching()
  d <- jsonlite::fromJSON(out, simplifyVector = FALSE)
  cat(sprintf("[INFO] wrote %s: %d teams, season %s, generated_at %s\n",
              out, length(d$teams), d$season, d$generated_at))
})
