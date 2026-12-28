# ==============================================================================
# export_postseason.R  (front-office#287, PA-1: NFL Postseason page)
#
# Writes web/public/data/postseason.json (WEB_JSON_POSTSEASON): the real NFL playoff
# bracket for CURRENT_SEASON, read off the nflverse schedule (CACHE_SCHEDULES rows whose
# game_type is WC, DIV, CON or SB), with each game's state, the model's forecast and,
# once the game is final, the forecast graded against the result.
#
# This is NOT the Playoff Simulator (/playoffs). That page shows a projected field from the
# current standings plus a Monte Carlo bracket. This file only ever holds games the NFL has
# actually scheduled; before the first Wild Card game is on the schedule, `status` is
# "not_set" and `rounds` holds no games.
#
# Forecasts, two kinds, never mixed:
#   * "pregame": the forecast_ledger.json row of kind "genuine" for the game (written before
#     kickoff, export_forecast_ledger.R). This is the only kind a final game is graded on, so
#     the grade here always agrees with the published forecast ledger.
#   * "current": for a game not yet final and with no genuine ledger row, the latest
#     projection in CACHE_PROJECTED_MATCHUPS. It changes until kickoff and is never graded.
#   A final game with no genuine ledger row gets forecast = null: nothing is reconstructed.
#
# Seeds come from playoff_picture.json (the official tiebreaker order, playoff_simulator.R),
# used only once every regular-season game is final, and only if every Wild Card game on the
# schedule pairs seed s (home) with seed 9 - s in the same conference. Otherwise seeds are
# left out (seeds_verified = false) and the bracket still shows the scheduled games.
#
# A second file, postseason_projected_field.json (WEB_JSON_POSTSEASON_PROJECTED, NFL_analytics#507),
# holds the field as it would stand if the season ended now, for the bracket the page draws before
# the league schedules games. It is written by its own function and has no game ids and no
# forecasts, so nothing projected can be mistaken for a scheduled game or reach the grading above.
#
# Sourcing defines functions only; run_full_pipeline.R calls run_export_postseason() and
# run_export_projected_field().
# ==============================================================================

if (!exists("WEB_JSON_POSTSEASON") || !exists("NFL_DIVISIONS")) source("config.R")
if (!exists("log_warn", mode = "function")) {
  log_warn <- function(msg, ...) message("[WARN] ", msg)
}
`%||%` <- function(a, b) if (is.null(a)) b else a

POSTSEASON_SCHEMA_VERSION <- 1L
POSTSEASON_ROUNDS <- list(
  list(code = "WC",  key = "wild_card",  label = "Wild Card"),
  list(code = "DIV", key = "divisional", label = "Divisional"),
  list(code = "CON", key = "conference", label = "Conference Championships"),
  list(code = "SB",  key = "super_bowl", label = "Super Bowl")
)
POSTSEASON_GAME_TYPES <- vapply(POSTSEASON_ROUNDS, `[[`, "", "code")

.ps_iso <- function(t) if (is.na(t)) NA_character_ else format(as.POSIXct(t), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

# Kickoff instant from the schedule's US Eastern gameday + gametime; NA when either is missing.
ps_kickoff <- function(gameday, gametime) {
  if (is.na(gameday) || is.na(gametime) || !nzchar(as.character(gametime))) return(as.POSIXct(NA))
  tm <- as.character(gametime)
  if (nchar(tm) == 5L) tm <- paste0(tm, ":00")
  as.POSIXct(paste(as.character(gameday), tm), format = "%Y-%m-%d %H:%M:%S", tz = "America/New_York")
}

ps_conference <- function(team) {
  d <- unname(NFL_DIVISIONS[team])
  ifelse(is.na(d), NA_character_, substr(d, 1, 3))
}

.ps_done <- function(s) !is.na(s$home_score) & !is.na(s$away_score)

# Regular-season results per team from completed REG games: list(record = "12-5" or "11-5-1",
# wins, losses, ties, games, win_pct). A tie counts as half a win, the NFL's own rule.
ps_record_table <- function(reg) {
  reg <- reg[.ps_done(reg), , drop = FALSE]
  teams <- sort(unique(c(reg$home_team, reg$away_team)))
  out <- list()
  for (t in teams) {
    g <- reg[reg$home_team == t | reg$away_team == t, , drop = FALSE]
    pf <- ifelse(g$home_team == t, g$home_score, g$away_score)
    pa <- ifelse(g$home_team == t, g$away_score, g$home_score)
    w <- sum(pf > pa); l <- sum(pf < pa); ti <- sum(pf == pa)
    out[[t]] <- list(record = if (ti > 0) sprintf("%d-%d-%d", w, l, ti) else sprintf("%d-%d", w, l),
                     wins = w, losses = l, ties = ti, games = nrow(g), win_pct = (w + ti / 2) / nrow(g))
  }
  out
}

ps_records <- function(reg) lapply(ps_record_table(reg), `[[`, "record")

# Seeds from playoff_picture.json, as list(AFC = list(team -> seed), NFC = ...), or NULL when the
# regular season is not over or the Wild Card schedule disagrees with them.
ps_seeds <- function(picture, reg, wc_games) {
  if (is.null(picture) || !nrow(reg) || !all(.ps_done(reg))) return(NULL)
  conf_seeds <- function(x) {
    if (is.null(x) || !length(x)) return(NULL)
    if (is.data.frame(x)) x <- lapply(seq_len(nrow(x)), function(i) as.list(x[i, , drop = FALSE]))
    setNames(as.list(vapply(x, function(r) as.integer(r$seed), 0L)), vapply(x, function(r) as.character(r$team), ""))
  }
  seeds <- list(AFC = conf_seeds(picture$afc_seeds), NFC = conf_seeds(picture$nfc_seeds))
  if (length(seeds$AFC) != NFL_PLAYOFF_TEAMS_PER_CONF || length(seeds$NFC) != NFL_PLAYOFF_TEAMS_PER_CONF) return(NULL)
  pair_total <- NFL_PLAYOFF_TEAMS_PER_CONF + NFL_PLAYOFF_BYES_PER_CONF + 1L  # 2v7, 3v6, 4v5 -> 9
  for (i in seq_len(nrow(wc_games))) {
    g <- wc_games[i, , drop = FALSE]
    conf <- ps_conference(g$home_team)
    hs <- seeds[[conf]][[g$home_team]]; as <- seeds[[conf]][[g$away_team]]
    if (is.null(hs) || is.null(as) || hs + as != pair_total || hs > as) {
      log_warn(sprintf("export_postseason: %s does not match the playoff_picture seeds; seeds left out", g$game_id))
      return(NULL)
    }
  }
  seeds
}

.ps_team <- function(team, names, seeds, records) {
  conf <- ps_conference(team)
  list(team = team,
       name = names[[team]] %||% team,
       seed = if (is.null(seeds)) NA_integer_ else (seeds[[conf]][[team]] %||% NA_integer_),
       record = records[[team]] %||% NA_character_)
}

.ps_ledger_genuine <- function(ledger) {
  out <- list()
  for (r in ledger$rows %||% list()) if (identical(r$kind, "genuine")) out[[r$game_id]] <- r
  out
}

# Build the postseason list. `sched` = CACHE_SCHEDULES, `ledger` = parsed forecast_ledger.json
# (or NULL), `projected` = CACHE_PROJECTED_MATCHUPS (or NULL), `picture` = parsed
# playoff_picture.json (or NULL), `names` = named list team -> full name.
build_postseason <- function(sched, ledger = NULL, projected = NULL, picture = NULL, names = list(),
                             season = CURRENT_SEASON, now = Sys.time()) {
  s <- sched[sched$season == season, , drop = FALSE]
  reg <- s[!is.na(s$game_type) & s$game_type == "REG", , drop = FALSE]
  post <- s[!is.na(s$game_type) & s$game_type %in% POSTSEASON_GAME_TYPES, , drop = FALSE]
  wc <- post[post$game_type == "WC", , drop = FALSE]
  seeds <- if (nrow(wc)) ps_seeds(picture, reg, wc) else NULL
  records <- ps_records(reg)
  genuine <- .ps_ledger_genuine(ledger)
  proj <- if (!is.null(projected) && nrow(projected)) projected[projected$season == season, , drop = FALSE] else NULL

  graded <- 0L; correct <- 0L
  rounds <- lapply(POSTSEASON_ROUNDS, function(rd) {
    g <- post[post$game_type == rd$code, , drop = FALSE]
    if (nrow(g)) g <- g[order(as.character(g$gameday), as.character(g$gametime), g$game_id), , drop = FALSE]
    games <- lapply(seq_len(nrow(g)), function(i) {
      x <- g[i, , drop = FALSE]
      ko <- ps_kickoff(x$gameday, x$gametime)
      done <- .ps_done(x)
      state <- if (done) "final" else if (!is.na(ko) && as.numeric(now) >= as.numeric(ko)) "in_progress" else "scheduled"
      winner <- if (done && x$home_score != x$away_score) (if (x$home_score > x$away_score) x$home_team else x$away_team) else NA_character_
      neutral <- "location" %in% names(x) && identical(as.character(x$location), "Neutral")
      forecast <- NULL
      gr <- genuine[[x$game_id]]
      if (!is.null(gr)) {
        forecast <- list(kind = "pregame", home_win_probability = gr$home_win_probability,
                         generated_at = gr$forecast_generated_at)
      } else if (!done && !is.null(proj)) {
        pi <- match(x$game_id, proj$game_id)
        if (!is.na(pi) && !is.na(proj$home_win_prob[pi]))
          forecast <- list(kind = "current", home_win_probability = round(as.numeric(proj$home_win_prob[pi]), 3),
                           generated_at = NA_character_)
      }
      correct_pick <- NA
      if (done && !is.na(winner) && !is.null(forecast) && identical(forecast$kind, "pregame")) {
        picked_home <- forecast$home_win_probability >= 0.5
        correct_pick <- picked_home == (winner == x$home_team)
        graded <<- graded + 1L
        if (correct_pick) correct <<- correct + 1L
      }
      list(game_id = x$game_id,
           conference = if (rd$code == "SB") NA_character_ else ps_conference(x$home_team),
           gameday = as.character(x$gameday),
           kickoff = .ps_iso(ko),
           neutral_site = neutral,
           state = state,
           home = .ps_team(x$home_team, names, seeds, records),
           away = .ps_team(x$away_team, names, seeds, records),
           home_score = if (done) as.integer(x$home_score) else NA_integer_,
           away_score = if (done) as.integer(x$away_score) else NA_integer_,
           winner = winner,
           forecast = forecast %||% NA,  # NA -> JSON null
           forecast_correct = correct_pick)
    })
    list(code = rd$code, key = rd$key, label = rd$label, games = games)
  })

  n_post <- nrow(post)
  sb <- post[post$game_type == "SB", , drop = FALSE]
  status <- if (!n_post) "not_set"
            else if (nrow(sb) && all(.ps_done(sb))) "complete"
            else "in_progress"
  list(schema_version = POSTSEASON_SCHEMA_VERSION,
       sport = "nfl",
       season = as.integer(season),
       generated_at = .ps_iso(now),
       status = status,
       regular_season_complete = nrow(reg) > 0 && all(.ps_done(reg)),
       seeds_verified = !is.null(seeds),
       rounds = rounds,
       summary = list(games_scheduled = n_post, games_final = sum(.ps_done(post)),
                      graded = graded, correct = correct))
}

ps_to_json <- function(x) jsonlite::toJSON(x, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA)

.ps_read_json <- function(path) {
  if (!file.exists(path)) return(NULL)
  tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) {
    log_warn(sprintf("export_postseason: %s could not be parsed (%s)", path, conditionMessage(e)))
    NULL
  })
}

ps_team_names <- function(standings) {
  out <- list()
  for (t in standings$teams %||% list()) out[[as.character(t$team)]] <- as.character(t$team_name)
  out
}

run_export_postseason <- function(out_file = WEB_JSON_POSTSEASON,
                                  schedule_file = CACHE_SCHEDULES,
                                  projected_file = CACHE_PROJECTED_MATCHUPS,
                                  ledger_file = WEB_JSON_FORECAST_LEDGER,
                                  picture_file = WEB_JSON_PLAYOFF_PICTURE,
                                  standings_file = WEB_JSON_STANDINGS_PROJECTIONS,
                                  now = Sys.time()) {
  if (!file.exists(schedule_file)) stop("export_postseason: missing ", schedule_file)
  res <- build_postseason(as.data.frame(readRDS(schedule_file)),
                          ledger = .ps_read_json(ledger_file),
                          projected = if (file.exists(projected_file)) as.data.frame(readRDS(projected_file)) else NULL,
                          picture = .ps_read_json(picture_file),
                          names = ps_team_names(.ps_read_json(standings_file)),
                          now = now)
  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  writeLines(ps_to_json(res), out_file, useBytes = TRUE)
  message(sprintf("  OK wrote %s (status %s, %d postseason game(s), %d final, %d graded)",
                  out_file, res$status, res$summary$games_scheduled, res$summary$games_final, res$summary$graded))
  invisible(res)
}

# ------------------------------------------------------------------------------
# Projected field (postseason_projected_field.json, NFL_analytics#507)
# ------------------------------------------------------------------------------

PROJECTED_FIELD_SCHEMA_VERSION <- 1L

# Clubs level on win percentage, compared only where the tiebreakers decide a place: division
# winners among themselves, and wild cards together with the clubs left out of the field.
.pf_level <- function(rows, table, conf) {
  pct <- function(t) round(table[[t]]$win_pct, 6)
  winners <- Filter(function(r) identical(r$role, "division_winner"), rows)
  cards <- Filter(function(r) !identical(r$role, "division_winner"), rows)
  teams_of <- function(x) vapply(x, `[[`, "", "team")
  outside <- setdiff(names(table)[ps_conference(names(table)) %in% conf], teams_of(rows))
  groups <- list()
  add <- function(in_teams, out_teams) {
    for (p in unique(vapply(in_teams, pct, 0))) {
      a <- in_teams[vapply(in_teams, pct, 0) == p]
      b <- out_teams[vapply(out_teams, pct, 0) == p]
      if (length(a) + length(b) < 2L) next
      recs <- unique(vapply(c(a, b), function(t) table[[t]]$record, ""))
      groups[[length(groups) + 1L]] <<- list(
        record = if (length(recs) == 1L) recs else NA_character_,  # same percentage, different ties
        in_field = as.list(a), out = as.list(b))
    }
  }
  add(teams_of(winners), character(0))
  add(teams_of(cards), outside)
  groups
}

# The clubs seeded into a bye, from seeds already checked against the Wild Card schedule.
.pf_byes <- function(seeds, standings, records) {
  names_by_team <- ps_team_names(standings)
  out <- list()
  for (conf in names(seeds)) for (t in names(seeds[[conf]])) {
    if (seeds[[conf]][[t]] > NFL_PLAYOFF_BYES_PER_CONF) next
    out[[length(out) + 1L]] <- list(conference = conf, seed = seeds[[conf]][[t]], team = t,
                                    name = names_by_team[[t]] %||% t, record = records[[t]] %||% NA_character_)
  }
  out
}

# The current seeds with records, or a status saying why there is no projected field:
#   "no_games"      no regular-season game is final yet
#   "bracket_set"   every Wild Card game is on the schedule, so postseason.json has the real field.
#                   `byes` then names the two clubs without a Wild Card game, which no schedule row
#                   does until the Divisional round; empty when the seeds fail ps_seeds()'s check
#   "not_available" the seeds are missing or from another season, or the schedule's records do not
#                   match the seeds' win percentage and games played (the two came from different
#                   runs). Seeds are never shown beside records they were not computed from.
# `picture` = parsed playoff_picture.json, `standings` = parsed standings_projections.json. `as_of`
# is when the seeds were computed; `generated_at` is when this file was built.
build_projected_field <- function(sched, picture, standings, season = CURRENT_SEASON, now = Sys.time()) {
  s <- sched[sched$season == season & !is.na(sched$game_type), , drop = FALSE]
  reg <- s[s$game_type == "REG", , drop = FALSE]
  res <- function(status, as_of = NA_character_, conferences = list(), byes = list()) {
    list(schema_version = PROJECTED_FIELD_SCHEMA_VERSION, sport = "nfl", season = as.integer(season),
         generated_at = .ps_iso(now), as_of = as_of, status = status, conferences = conferences, byes = byes)
  }
  as_of <- as.character(picture$generated_at %||% NA_character_)
  if (!nrow(reg) || !any(.ps_done(reg))) return(res("no_games", as_of))
  wc_total <- 2L * (NFL_PLAYOFF_TEAMS_PER_CONF - NFL_PLAYOFF_BYES_PER_CONF) %/% 2L
  wc <- s[s$game_type == "WC", , drop = FALSE]
  if (nrow(wc) >= wc_total) {
    same_season <- identical(as.integer(picture$season %||% NA), as.integer(season))
    return(res("bracket_set", as_of, byes = .pf_byes(if (same_season) ps_seeds(picture, reg, wc), standings, ps_records(reg))))
  }
  withhold <- function(why) {
    log_warn(sprintf("export_postseason: projected field withheld, %s", why))
    res("not_available", as_of)
  }
  if (is.null(picture) || is.na(as_of)) return(withhold("playoff_picture.json is missing"))
  if (!identical(as.integer(picture$season %||% NA), as.integer(season))) return(withhold("playoff_picture.json is from another season"))

  table <- ps_record_table(reg)
  standing <- list()
  for (t in standings$teams %||% list()) standing[[as.character(t$team)]] <- t
  pair_total <- NFL_PLAYOFF_TEAMS_PER_CONF + NFL_PLAYOFF_BYES_PER_CONF + 1L

  conferences <- list()
  for (conf in c("AFC", "NFC")) {
    seeds <- picture[[paste0(tolower(conf), "_seeds")]] %||% list()
    if (length(seeds) != NFL_PLAYOFF_TEAMS_PER_CONF) return(withhold(sprintf("%s does not have %d seeds", conf, NFL_PLAYOFF_TEAMS_PER_CONF)))
    seeds <- seeds[order(vapply(seeds, function(r) as.integer(r$seed), 0L))]
    rows <- list()
    for (r in seeds) {
      rec <- table[[r$team]]; st <- standing[[r$team]]
      if (is.null(rec) || is.null(st) || abs(rec$win_pct - as.numeric(r$win_pct)) > 0.00051 ||
          !identical(as.integer(st$games_played), as.integer(rec$games)))
        return(withhold(sprintf("%s's record in the schedule does not match its seed", r$team)))
      rows[[length(rows) + 1L]] <- list(
        seed = as.integer(r$seed), team = r$team, name = as.character(st$team_name %||% r$team),
        role = if (as.integer(r$seed) <= NFL_PLAYOFF_DIVISION_WINNERS_PER_CONF) "division_winner" else "wildcard",
        record = rec$record, win_pct = round(rec$win_pct, 3),
        playoff_prob = as.numeric(st$playoff_prob %||% NA_real_))
    }
    bubble <- Filter(function(b) isTRUE(as.numeric(b$playoff_prob %||% NA) > 0), picture[[paste0(tolower(conf), "_bubble")]] %||% list())
    conferences[[length(conferences) + 1L]] <- list(
      conference = conf,
      seeds = rows,
      wild_card = lapply(seq.int(NFL_PLAYOFF_BYES_PER_CONF + 1L, (pair_total - 1L) %/% 2L),
                         function(h) list(home_seed = as.integer(h), away_seed = as.integer(pair_total - h))),
      next_out = lapply(bubble, function(b) list(team = b$team, name = as.character(b$team_name %||% b$team),
                                                 playoff_prob = as.numeric(b$playoff_prob))),
      level_on_record = .pf_level(rows, table, conf))
  }
  res("projected", as_of, conferences)
}

run_export_projected_field <- function(out_file = WEB_JSON_POSTSEASON_PROJECTED,
                                       schedule_file = CACHE_SCHEDULES,
                                       picture_file = WEB_JSON_PLAYOFF_PICTURE,
                                       standings_file = WEB_JSON_STANDINGS_PROJECTIONS,
                                       season = CURRENT_SEASON, now = Sys.time()) {
  if (!file.exists(schedule_file)) stop("export_postseason: missing ", schedule_file)
  res <- build_projected_field(as.data.frame(readRDS(schedule_file)), .ps_read_json(picture_file),
                               .ps_read_json(standings_file), season = season, now = now)
  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  write_lines_atomic(ps_to_json(res), out_file, useBytes = TRUE)
  message(sprintf("  OK wrote %s (status %s)", out_file, res$status))
  invisible(res)
}
