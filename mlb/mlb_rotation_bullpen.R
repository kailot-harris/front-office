# ==============================================================================
# mlb_rotation_bullpen.R  (front-office#290, PA-4: MLB Rotation & Bullpen page)
#
# Writes web/public/data/rotation_bullpen.json (WEB_JSON_ROTATION_BULLPEN): how each club
# used its pitching staff and lineup over one completed regular season (ROTATION_BULLPEN_SEASON).
#
#   rotation  every pitcher with ROTATION_MIN_STARTS+ starts: starts, innings per start, days
#             of rest between his starts for this club, and the club's last turn through the
#             rotation (walking back from its last game until a starter repeats).
#   bullpen   every reliever with BULLPEN_MIN_APPEARANCES+ relief appearances for the club:
#             saves, holds, blown saves, the inning he entered, the score when he entered and
#             FanGraphs gmLI (average leverage when he entered). Roles follow a fixed rule:
#             closer = most saves (BULLPEN_CLOSER_MIN_SAVES+), setup = up to
#             BULLPEN_SETUP_MAX non-closers with the most holds (BULLPEN_SETUP_MIN_HOLDS+),
#             everyone else middle relief.
#   lineups   the starting nine of every game: the most used batter in each batting-order slot,
#             split by the opposing starter's throwing hand, and starts by fielding position
#             (with starts against right- and left-handed starters, which shows platoons).
#
# INPUTS (real data only; nothing is invented or filled in):
#   - MLB Stats API schedule (cache/ingest/mlb_schedule_<season>.rds, mlb_ingest.R): the list
#     of completed regular-season games (game_type R) and their dates.
#   - MLB Stats API per-game box score and play-by-play (statsapi.mlb.com/api/v1/game/<pk>/
#     boxscore and /playByPlay, fetched with a `fields` filter so only the needed fields come
#     back). The extracted rows are cached in cache/specialty/rotation_bullpen_games_<season>.rds
#     and only games not yet in that cache are fetched.
#   - FanGraphs pitcher leaderboard (cache/stats_sync/fg_pitchers.rds, mlb_stats_sync.R): gmLI.
#
# Sourcing defines functions only; run_full_pipeline.R calls run_export_rotation_bullpen().
# ==============================================================================

if (!exists("WEB_JSON_ROTATION_BULLPEN") || !exists("ROTATION_BULLPEN_SEASON")) source("config.R")
if (!exists("write_atomic", mode = "function")) source(file.path("R", "atomic_write.R"))
if (!exists("log_warn", mode = "function")) {
  log_warn <- function(msg, ...) message("[WARN] ", msg)
}
suppressPackageStartupMessages(library(jsonlite))
`%||%` <- function(a, b) if (is.null(a)) b else a

RB_SCHEMA_VERSION <- 1L
RB_API <- "https://statsapi.mlb.com/api/v1/game/%s/%s"
RB_BOX_FIELDS <- paste0(
  "teams,away,home,team,id,abbreviation,battingOrder,pitchers,players,person,fullName,",
  "allPositions,stats,pitching,saves,holds,blownSaves,gamesStarted,outs"
)
RB_PBP_FIELDS <- "allPlays,about,inning,isTopInning,result,awayScore,homeScore,matchup,pitcher,id,pitchHand,code"
RB_ABBR_FIXUPS <- c(AZ = "ARI", CWS = "CHW", WSN = "WSH", OAK = "ATH", KCR = "KC", SDP = "SD",
                    SFG = "SF", TBR = "TB")
RB_POSITIONS <- c("C", "1B", "2B", "3B", "SS", "LF", "CF", "RF", "DH")
RB_ENTRY_INNING_BUCKETS <- c("1-5", "6", "7", "8", "9+")
RB_SCORE_STATES <- c("lead_4plus", "lead_1_3", "tied", "trail_1_3", "trail_4plus")

rb_norm_abbr <- function(x) {
  x <- toupper(trimws(as.character(x)))
  hit <- !is.na(x) & x %in% names(RB_ABBR_FIXUPS)
  x[hit] <- RB_ABBR_FIXUPS[x[hit]]
  x
}

# ------------------------------------------------------------------------------
# Fetch (network). Each returns the parsed JSON list, or NULL after retries.
# ------------------------------------------------------------------------------
rb_fetch_json <- function(url, tries = 3L) {
  for (i in seq_len(tries)) {
    res <- tryCatch({
      con <- url(url, open = "rb", headers = c("User-Agent" = "Mozilla/5.0"))
      on.exit(close(con), add = TRUE)
      jsonlite::fromJSON(paste(readLines(con, warn = FALSE, encoding = "UTF-8"), collapse = ""),
                         simplifyVector = FALSE)
    }, error = function(e) NULL)
    if (!is.null(res)) return(res)
    Sys.sleep(i)
  }
  NULL
}
rb_fetch_box <- function(game_pk) {
  rb_fetch_json(sprintf(paste0(RB_API, "?fields=%s"), game_pk, "boxscore", RB_BOX_FIELDS))
}
rb_fetch_pbp <- function(game_pk) {
  rb_fetch_json(sprintf(paste0(RB_API, "?fields=%s"), game_pk, "playByPlay", RB_PBP_FIELDS))
}

# ------------------------------------------------------------------------------
# Extract (pure): one game's box score + play-by-play -> pitching and lineup rows.
# ------------------------------------------------------------------------------
.rb_num <- function(x) if (is.null(x) || !length(x)) 0 else as.numeric(x)

#' @return list(pitching = data.frame, lineup = data.frame)
rb_extract_game <- function(box, pbp, game_pk, game_date) {
  if (is.null(box$teams$away) || is.null(box$teams$home)) {
    stop(sprintf("box score for %s has no away/home teams", game_pk), call. = FALSE)
  }
  plays <- pbp$allPlays %||% list()
  # Score before each play: the previous play's result (0-0 before the first).
  n_pl <- length(plays)
  pre_away <- numeric(n_pl); pre_home <- numeric(n_pl)
  pitcher_of <- character(n_pl); top_of <- logical(n_pl); inning_of <- integer(n_pl)
  hand_of <- character(n_pl)
  a <- 0; h <- 0
  for (k in seq_len(n_pl)) {
    p <- plays[[k]]
    pre_away[k] <- a; pre_home[k] <- h
    pitcher_of[k] <- as.character(p$matchup$pitcher$id %||% NA)
    top_of[k] <- isTRUE(p$about$isTopInning)
    inning_of[k] <- as.integer(p$about$inning %||% NA)
    hand_of[k] <- as.character(p$matchup$pitchHand$code %||% NA)
    a <- .rb_num(p$result$awayScore %||% a); h <- .rb_num(p$result$homeScore %||% h)
  }
  abbr <- c(away = rb_norm_abbr(box$teams$away$team$abbreviation),
            home = rb_norm_abbr(box$teams$home$team$abbreviation))
  starter_hand <- c(away = NA_character_, home = NA_character_)
  pit_rows <- list(); lu_rows <- list()
  for (side in c("away", "home")) {
    t <- box$teams[[side]]
    opp <- if (side == "away") "home" else "away"
    players <- t$players %||% list()
    pids <- vapply(t$pitchers %||% list(), function(x) as.character(x), "")
    for (j in seq_along(pids)) {
      pl <- players[[paste0("ID", pids[j])]]
      st <- pl$stats$pitching %||% list()
      # This side pitches while the other side bats: home pitches in the top half.
      first <- which(pitcher_of == pids[j] & top_of == (side == "home"))[1]
      inn <- if (is.na(first)) NA_integer_ else inning_of[first]
      diff <- if (is.na(first)) NA_real_ else if (side == "home") pre_home[first] - pre_away[first]
              else pre_away[first] - pre_home[first]
      if (j == 1L && !is.na(first)) starter_hand[[side]] <- hand_of[first]
      pit_rows[[length(pit_rows) + 1L]] <- data.frame(
        game_pk = as.character(game_pk), game_date = as.character(game_date),
        team = abbr[[side]], team_id = as.character(t$team$id %||% NA), opp = abbr[[opp]],
        pitcher_id = pids[j], pitcher = as.character(pl$person$fullName %||% NA),
        order = j, last = j == length(pids),
        outs = .rb_num(st$outs), saves = .rb_num(st$saves), holds = .rb_num(st$holds),
        blown_saves = .rb_num(st$blownSaves),
        entry_inning = inn, entry_score_diff = diff,
        stringsAsFactors = FALSE
      )
    }
  }
  for (side in c("away", "home")) {
    t <- box$teams[[side]]
    opp <- if (side == "away") "home" else "away"
    players <- t$players %||% list()
    order_ids <- vapply(t$battingOrder %||% list(), function(x) as.character(x), "")
    for (s in seq_along(order_ids)) {
      pl <- players[[paste0("ID", order_ids[s])]]
      pos <- pl$allPositions[[1]]$abbreviation %||% NA_character_
      lu_rows[[length(lu_rows) + 1L]] <- data.frame(
        game_pk = as.character(game_pk), game_date = as.character(game_date),
        team = abbr[[side]], slot = s, player_id = order_ids[s],
        player = as.character(pl$person$fullName %||% NA), position = as.character(pos),
        opp_starter_hand = unname(starter_hand[[opp]]),
        stringsAsFactors = FALSE
      )
    }
  }
  list(
    pitching = if (length(pit_rows)) do.call(rbind, pit_rows) else NULL,
    lineup = if (length(lu_rows)) do.call(rbind, lu_rows) else NULL
  )
}

# Completed regular-season games (game_pk, date) from the cached MLB schedule.
rb_completed_regular_games <- function(schedule) {
  s <- as.data.frame(schedule, stringsAsFactors = FALSE)
  s <- s[!vapply(s, is.list, logical(1))]
  keep <- as.character(s$game_type) == "R" &
    as.character(s$status_detailed_state) %in% c("Final", "Completed Early", "Game Over")
  s <- s[keep, , drop = FALSE]
  s <- s[!duplicated(s$game_pk), , drop = FALSE]
  data.frame(game_pk = as.character(s$game_pk), game_date = substr(as.character(s$official_date), 1, 10),
             stringsAsFactors = FALSE)
}

#' Extract rows for every game, reusing the cache and fetching only missing games.
#' A game whose box score or play-by-play cannot be fetched is skipped (and counted).
rb_load_game_extracts <- function(games, cache_file, fetch_box = rb_fetch_box, fetch_pbp = rb_fetch_pbp,
                                  save_every = 100L) {
  cached <- if (!is.null(cache_file) && file.exists(cache_file)) readRDS(cache_file) else
    list(pitching = NULL, lineup = NULL, game_pks = character(0))
  todo <- games[!(games$game_pk %in% cached$game_pks), , drop = FALSE]
  if (nrow(todo)) message(sprintf(">>> [ROTATION & BULLPEN] fetching %d game(s) from MLB Stats API", nrow(todo)))
  pit <- list(cached$pitching); lu <- list(cached$lineup); done <- cached$game_pks
  failed <- character(0)
  save_now <- function() {
    if (is.null(cache_file)) return(invisible(NULL))
    dir.create(dirname(cache_file), recursive = TRUE, showWarnings = FALSE)
    saveRDS(list(pitching = do.call(rbind, pit), lineup = do.call(rbind, lu), game_pks = done), cache_file)
  }
  for (i in seq_len(nrow(todo))) {
    pk <- todo$game_pk[i]
    box <- fetch_box(pk); pbp <- if (is.null(box)) NULL else fetch_pbp(pk)
    r <- if (is.null(box) || is.null(pbp)) NULL else
      tryCatch(rb_extract_game(box, pbp, pk, todo$game_date[i]), error = function(e) NULL)
    if (is.null(r)) { failed <- c(failed, pk); next }
    pit[[length(pit) + 1L]] <- r$pitching; lu[[length(lu) + 1L]] <- r$lineup; done <- c(done, pk)
    if (i %% save_every == 0L) {
      save_now(); pit <- list(do.call(rbind, pit)); lu <- list(do.call(rbind, lu))
      message(sprintf(">>> [ROTATION & BULLPEN] %d / %d fetched", i, nrow(todo)))
    }
  }
  if (nrow(todo)) save_now()
  list(pitching = do.call(rbind, pit), lineup = do.call(rbind, lu),
       game_pks = intersect(done, games$game_pk), failed = failed)
}

# ------------------------------------------------------------------------------
# Build (pure)
# ------------------------------------------------------------------------------
.rb_round <- function(x, d = 1) if (is.null(x) || !length(x) || is.na(x)) NULL else round(x, d)

#' Season-end rotation turn: walk back from the club's last game, collecting starters until one
#' repeats; returned in the order they pitched.
rb_last_turn <- function(starts) {
  s <- starts[order(starts$game_date, starts$game_pk, decreasing = TRUE), , drop = FALSE]
  seen <- character(0)
  for (i in seq_len(nrow(s))) {
    if (s$pitcher_id[i] %in% seen) break
    seen <- c(seen, s$pitcher_id[i])
  }
  rev(seen)
}

#' Days of rest between consecutive starts (date difference minus one).
rb_rest_days <- function(dates) {
  d <- sort(as.Date(dates))
  if (length(d) < 2L) return(integer(0))
  as.integer(diff(d)) - 1L
}

rb_entry_bucket <- function(inning) {
  out <- rep(NA_character_, length(inning))
  out[!is.na(inning) & inning <= 5] <- "1-5"
  out[!is.na(inning) & inning == 6] <- "6"
  out[!is.na(inning) & inning == 7] <- "7"
  out[!is.na(inning) & inning == 8] <- "8"
  out[!is.na(inning) & inning >= 9] <- "9+"
  out
}

rb_score_state <- function(diff) {
  out <- rep(NA_character_, length(diff))
  out[!is.na(diff) & diff >= 4] <- "lead_4plus"
  out[!is.na(diff) & diff >= 1 & diff <= 3] <- "lead_1_3"
  out[!is.na(diff) & diff == 0] <- "tied"
  out[!is.na(diff) & diff <= -1 & diff >= -3] <- "trail_1_3"
  out[!is.na(diff) & diff <= -4] <- "trail_4plus"
  out
}

.rb_counts <- function(x, levels) {
  as.list(setNames(vapply(levels, function(l) sum(x == l, na.rm = TRUE), integer(1)), levels))
}

rb_build_rotation <- function(tp, min_starts) {
  st <- tp[tp$order == 1L, , drop = FALSE]
  if (!nrow(st)) return(list(turn = list(), starters = list(), other_starts = 0L))
  ids <- unique(st$pitcher_id)
  rows <- lapply(ids, function(id) {
    s <- st[st$pitcher_id == id, , drop = FALSE]
    rest <- rb_rest_days(s$game_date)
    normal <- rest[rest <= ROTATION_LONG_BREAK_DAYS]
    list(
      pitcher_id = id, pitcher = s$pitcher[1], starts = nrow(s),
      ip_per_start = .rb_round(sum(s$outs) / 3 / nrow(s), 2),
      outs_total = sum(s$outs),
      median_rest_days = if (length(normal)) stats::median(normal) else NULL,
      rest_4_or_less = sum(normal <= 4), rest_5 = sum(normal == 5), rest_6_plus = sum(normal >= 6),
      long_breaks = sum(rest > ROTATION_LONG_BREAK_DAYS),
      first_start = min(s$game_date), last_start = max(s$game_date)
    )
  })
  n <- vapply(rows, `[[`, 0L, "starts")
  ip <- vapply(rows, function(r) r$outs_total, 0)
  ord <- order(-n, -ip)
  rows <- rows[ord]; n <- n[ord]
  keep <- n >= min_starts
  turn_ids <- rb_last_turn(st)
  turn <- lapply(seq_along(turn_ids), function(k) {
    s <- st[st$pitcher_id == turn_ids[k], , drop = FALSE]
    list(slot = k, pitcher_id = turn_ids[k], pitcher = s$pitcher[1], date = max(s$game_date))
  })
  list(turn = turn,
       starters = lapply(rows[keep], function(r) { r$outs_total <- NULL; r }),
       other_starts = as.integer(sum(n[!keep])))
}

rb_build_bullpen <- function(tp, fg, min_apps) {
  rp <- tp[tp$order > 1L, , drop = FALSE]
  if (!nrow(rp)) return(list())
  ids <- unique(rp$pitcher_id)
  rows <- lapply(ids, function(id) {
    r <- rp[rp$pitcher_id == id, , drop = FALSE]
    li <- if (!is.null(fg)) fg$gmLI[match(id, fg$mlbam_id)] else NA
    list(
      pitcher_id = id, pitcher = r$pitcher[1], appearances = nrow(r),
      saves = as.integer(sum(r$saves)), holds = as.integer(sum(r$holds)),
      blown_saves = as.integer(sum(r$blown_saves)), games_finished = as.integer(sum(r$last)),
      outs_per_appearance = .rb_round(sum(r$outs) / nrow(r), 2),
      gm_li = .rb_round(li, 2),
      entry_inning = .rb_counts(rb_entry_bucket(r$entry_inning), RB_ENTRY_INNING_BUCKETS),
      entry_score = .rb_counts(rb_score_state(r$entry_score_diff), RB_SCORE_STATES)
    )
  })
  apps <- vapply(rows, `[[`, 0L, "appearances")
  rows <- rows[apps >= min_apps]
  if (!length(rows)) return(list())
  sv <- vapply(rows, `[[`, 0L, "saves"); hd <- vapply(rows, `[[`, 0L, "holds")
  ap <- vapply(rows, `[[`, 0L, "appearances")
  role <- rep("middle", length(rows))
  closer <- order(-sv, -ap)[1]
  if (sv[closer] >= BULLPEN_CLOSER_MIN_SAVES) role[closer] <- "closer"
  cand <- which(role != "closer" & hd >= BULLPEN_SETUP_MIN_HOLDS)
  cand <- cand[order(-hd[cand], -ap[cand])]
  role[head(cand, BULLPEN_SETUP_MAX)] <- "setup"
  for (k in seq_along(rows)) rows[[k]]$role <- role[k]
  rank <- match(role, c("closer", "setup", "middle"))
  rows[order(rank, -hd, -sv, -ap)]
}

.rb_top <- function(df, n) {
  if (!nrow(df)) return(list())
  tab <- aggregate(list(starts = rep(1L, nrow(df))), by = list(player_id = df$player_id), FUN = sum)
  tab$player <- df$player[match(tab$player_id, df$player_id)]
  tab$vs_rhp <- vapply(tab$player_id, function(p) sum(df$player_id == p & df$opp_starter_hand %in% "R"), 0L)
  tab$vs_lhp <- vapply(tab$player_id, function(p) sum(df$player_id == p & df$opp_starter_hand %in% "L"), 0L)
  tab <- tab[order(-tab$starts, tab$player), , drop = FALSE]
  lapply(seq_len(min(n, nrow(tab))), function(i) list(
    player_id = tab$player_id[i], player = tab$player[i], starts = as.integer(tab$starts[i]),
    vs_rhp = as.integer(tab$vs_rhp[i]), vs_lhp = as.integer(tab$vs_lhp[i])))
}

rb_build_lineups <- function(tl, top_n) {
  games <- unique(tl[, c("game_pk", "opp_starter_hand")])
  by_hand <- function(hand) {
    g <- tl[tl$opp_starter_hand %in% hand, , drop = FALSE]
    lapply(1:9, function(s) {
      d <- g[g$slot == s, , drop = FALSE]
      list(slot = s, players = lapply(.rb_top(d, top_n), function(p) p[c("player_id", "player", "starts")]))
    })
  }
  positions <- lapply(RB_POSITIONS, function(pos) {
    d <- tl[tl$position %in% pos, , drop = FALSE]
    top <- .rb_top(d, top_n)
    lead_r <- if (nrow(d)) names(which.max(table(d$player_id[d$opp_starter_hand %in% "R"]))) else NULL
    lead_l <- if (nrow(d)) names(which.max(table(d$player_id[d$opp_starter_hand %in% "L"]))) else NULL
    list(position = pos, players = top,
         platoon = !is.null(lead_r) && !is.null(lead_l) && length(lead_r) && length(lead_l) && lead_r != lead_l)
  })
  orders <- vapply(split(tl, tl$game_pk), function(d) paste(d$player_id[order(d$slot)], collapse = "-"), "")
  list(
    games = nrow(games),
    games_vs_rhp = sum(games$opp_starter_hand %in% "R"),
    games_vs_lhp = sum(games$opp_starter_hand %in% "L"),
    distinct_lineups = length(unique(orders)),
    batting_order_vs_rhp = by_hand("R"),
    batting_order_vs_lhp = by_hand("L"),
    positions = positions
  )
}

#' Build the payload (pure).
#' @param pitching,lineup data.frames from rb_extract_game (all games of the season)
#' @param fg data.frame(mlbam_id, gmLI) or NULL
#' @param team_names named character: abbreviation -> club name
build_rotation_bullpen <- function(pitching, lineup, fg, team_names, season, generated_at,
                                   games_expected, games_missing = character(0),
                                   min_starts = ROTATION_MIN_STARTS,
                                   min_apps = BULLPEN_MIN_APPEARANCES,
                                   top_n = LINEUP_TOP_N) {
  teams <- sort(unique(c(pitching$team, lineup$team)))
  dates <- c(pitching$game_date, lineup$game_date)
  list(
    schema_version = RB_SCHEMA_VERSION,
    generated_at = generated_at,
    season = as.integer(season),
    season_label = sprintf("%d regular season", as.integer(season)),
    through_date = if (length(dates)) max(dates) else NULL,
    games = length(unique(c(pitching$game_pk, lineup$game_pk))),
    games_expected = as.integer(games_expected),
    games_missing = as.list(games_missing),
    rules = list(
      rotation_min_starts = min_starts,
      long_break_days = ROTATION_LONG_BREAK_DAYS,
      bullpen_min_appearances = min_apps,
      closer_min_saves = BULLPEN_CLOSER_MIN_SAVES,
      setup_min_holds = BULLPEN_SETUP_MIN_HOLDS,
      setup_max = BULLPEN_SETUP_MAX,
      lineup_top_n = top_n
    ),
    sources = list(
      games = "MLB Stats API box scores and play-by-play (statsapi.mlb.com), regular-season games",
      leverage = "FanGraphs pitcher leaderboard: gmLI, average leverage index when the pitcher entered the game (all clubs that season)"
    ),
    teams = lapply(teams, function(t) {
      tp <- pitching[pitching$team == t, , drop = FALSE]
      tl <- lineup[lineup$team == t, , drop = FALSE]
      list(
        team = t, team_name = unname(team_names[t]) %||% t,
        games = length(unique(c(tp$game_pk, tl$game_pk))),
        rotation = rb_build_rotation(tp, min_starts),
        bullpen = rb_build_bullpen(tp, fg, min_apps),
        lineups = rb_build_lineups(tl, top_n)
      )
    })
  )
}

# Atomic write through the shared helper R/atomic_write.R (MLB-Analytics#292); a
# failed write or rename stops the stage and leaves the published file as it was.
rb_write_payload <- function(payload, path) {
  write_lines_atomic(jsonlite::toJSON(payload, auto_unbox = TRUE, null = "null", pretty = TRUE, digits = NA),
                     path, useBytes = TRUE)
}

# ------------------------------------------------------------------------------
# Stage entry point
# ------------------------------------------------------------------------------
run_export_rotation_bullpen <- function(
  season = ROTATION_BULLPEN_SEASON,
  schedule_file = cache_path("ingest", sprintf("mlb_schedule_%d.rds", season), create = FALSE),
  fg_pitchers_file = cache_path("stats_sync", "fg_pitchers.rds", create = FALSE),
  extract_cache_file = cache_path("specialty", sprintf("rotation_bullpen_games_%d.rds", season)),
  output_json = WEB_JSON_ROTATION_BULLPEN,
  fetch_box = rb_fetch_box, fetch_pbp = rb_fetch_pbp,
  now = Sys.time()
) {
  if (!file.exists(schedule_file)) stop("schedule cache missing: ", schedule_file, call. = FALSE)
  sched <- readRDS(schedule_file)
  games <- rb_completed_regular_games(sched)
  if (!nrow(games)) stop(sprintf("no completed %d regular-season games in the schedule", season), call. = FALSE)
  ex <- rb_load_game_extracts(games, extract_cache_file, fetch_box, fetch_pbp)
  if (length(ex$failed)) {
    log_warn(sprintf("Rotation & Bullpen: %d game(s) could not be fetched; they are listed in games_missing",
                     length(ex$failed)))
  }
  if (is.null(ex$pitching) || !nrow(ex$pitching)) stop("no game rows extracted", call. = FALSE)
  keep <- ex$game_pks
  pitching <- ex$pitching[ex$pitching$game_pk %in% keep, , drop = FALSE]
  lineup <- ex$lineup[ex$lineup$game_pk %in% keep, , drop = FALSE]

  fg <- NULL
  if (file.exists(fg_pitchers_file)) {
    f <- as.data.frame(readRDS(fg_pitchers_file))
    if (all(c("xMLBAMID", "gmLI") %in% names(f))) {
      if ("Season" %in% names(f)) f <- f[as.integer(f$Season) == as.integer(season), , drop = FALSE]
      fg <- data.frame(mlbam_id = as.character(f$xMLBAMID), gmLI = suppressWarnings(as.numeric(f$gmLI)),
                       stringsAsFactors = FALSE)
    }
  }
  s <- as.data.frame(sched, stringsAsFactors = FALSE)
  id_name <- c(setNames(as.character(s$teams_home_team_name), as.character(s$teams_home_team_id)),
               setNames(as.character(s$teams_away_team_name), as.character(s$teams_away_team_id)))
  ab <- unique(pitching[, c("team", "team_id")])
  team_names <- setNames(unname(id_name[ab$team_id]), ab$team)
  payload <- build_rotation_bullpen(
    pitching, lineup, fg, team_names, season,
    generated_at = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    games_expected = nrow(games), games_missing = sort(setdiff(games$game_pk, keep))
  )
  rb_write_payload(payload, output_json)
  message(sprintf(">>> [ROTATION & BULLPEN] wrote %s (%d teams, %d games)", output_json,
                  length(payload$teams), payload$games))
  invisible(payload)
}
