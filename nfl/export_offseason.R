# ==============================================================================
# export_offseason.R  (front-office#292, PA-6 part 2: NFL Offseason page)
#
# Writes web/public/data/offseason.json (WEB_JSON_OFFSEASON) for the Roster & Payroll hub's
# Offseason page. Four sections, each from real nflverse data only:
#
#   * free_agents: pending free agents, i.e. every active OverTheCap contract
#     (nflreadr::load_contracts()) whose final contract season is CURRENT_SEASON
#     (year_signed + years - 1, OTC's own contract length). League top list plus each
#     team's list (top OFFSEASON_FA_PER_TEAM by APY) with every team's full count and APY total.
#   * cap: next-season (CURRENT_SEASON + 1) cap commitments per team: the sum of the
#     next-season `cap_number` in each active contract's season_history (rows on the
#     contract's own team), and the count of players whose contract runs into that season.
#     Cap space is published only once OFFSEASON_NEXT_CAP_CEILING is set (NA until the league
#     announces the cap); before then cap_space is null. Dead money from released players is
#     not in load_contracts(), so it is not in these totals (stated on the page).
#   * draft_order: next draft's first round, from CACHE_SCHEDULES only. Non-playoff teams
#     (picks 1-18) once the regular season is over and the whole playoff field is on the
#     schedule; then each playoff round's losers once that round is final; Super Bowl loser
#     and winner last. Inside each group: worse win percentage first, then lower strength of
#     schedule (opponents' combined regular-season win percentage). Ties left after that are
#     flagged, not broken (the NFL breaks them by further rules and a coin flip). Picks moved
#     by trade or forfeited are not reflected: original slots only.
#   * trades: trades from nflreadr::load_trades() dated after CURRENT_SEASON's Super Bowl.
#     Empty until the Super Bowl is played; latest_source_date says how far the feed runs.
#
# No cache snapshot of either nflreadr feed: when a fetch fails, that section is carried forward
# from the previously published offseason.json (same season) with its original fetched_at stamp.
#
# Sourcing defines functions only; run_full_pipeline.R calls run_export_offseason().
# ==============================================================================

if (!exists("WEB_JSON_OFFSEASON") || !exists("OTC_TEAM_ABBR")) source("config.R")
if (!exists("log_warn", mode = "function")) {
  log_warn <- function(msg, ...) message("[WARN] ", msg)
}
`%||%` <- function(a, b) if (is.null(a)) b else a

OFFSEASON_SCHEMA_VERSION <- 1L
OFFSEASON_POST_GROUPS <- list(
  list(code = "WC",  group = "wild_card_loser"),
  list(code = "DIV", group = "divisional_loser"),
  list(code = "CON", group = "conference_loser"),
  list(code = "SB",  group = "super_bowl_loser")
)

.os_iso <- function(t) format(as.POSIXct(t), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
.os_done <- function(s) !is.na(s$home_score) & !is.na(s$away_score)
.os_num <- function(x) suppressWarnings(as.numeric(x))

# ------------------------------------------------------------------------------
# Contracts
# ------------------------------------------------------------------------------

# Active contracts with an nflverse team abbreviation; multi-team labels ("JAX/ATL") are dropped.
os_active_contracts <- function(contracts) {
  a <- contracts[contracts$is_active %in% TRUE, , drop = FALSE]
  a$team_abbr <- unname(OTC_TEAM_ABBR[as.character(a$team)])
  a <- a[!is.na(a$team_abbr), , drop = FALSE]
  a$final_season <- as.integer(a$year_signed) + as.integer(a$years) - 1L
  a
}

.os_fa_row <- function(r) {
  list(player = as.character(r$player),
       position = as.character(r$position),
       team = as.character(r$team_abbr),
       apy = round(.os_num(r$apy), 2),
       value = round(.os_num(r$value), 2),
       # OTC sometimes lists more guaranteed than total value; capped at value, as the
       # Payroll & Cap export does.
       guaranteed = round(min(.os_num(r$guaranteed), .os_num(r$value)), 2),
       year_signed = as.integer(r$year_signed),
       years = as.integer(r$years))
}

.os_fa_list <- function(df) {
  if (!nrow(df)) return(list())
  lapply(seq_len(nrow(df)), function(i) .os_fa_row(df[i, , drop = FALSE]))
}

# Next-season cap number of one contract (its season_history row for `year` on its own team).
os_next_cap_number <- function(history, year, team_nickname) {
  if (is.null(history) || !is.data.frame(history) || !nrow(history)) return(NA_real_)
  r <- history[as.character(history$year) == as.character(year) &
                 as.character(history$team) == team_nickname, , drop = FALSE]
  if (!nrow(r)) return(NA_real_)
  sum(.os_num(r$cap_number), na.rm = TRUE)
}

build_os_contracts <- function(contracts, season = CURRENT_SEASON, cap_ceiling = OFFSEASON_NEXT_CAP_CEILING,
                               fa_per_team = OFFSEASON_FA_PER_TEAM, fa_league_top = OFFSEASON_FA_LEAGUE_TOP) {
  a <- os_active_contracts(contracts)
  next_season <- as.integer(season) + 1L
  a$apy_num <- .os_num(a$apy)
  a$next_cap <- vapply(seq_len(nrow(a)), function(i)
    os_next_cap_number(a$season_history[[i]], next_season, as.character(a$team[i])), 0)

  fa <- a[!is.na(a$final_season) & a$final_season == season, , drop = FALSE]
  fa <- fa[order(-fa$apy_num, fa$player), , drop = FALSE]

  teams <- sort(unname(OTC_TEAM_ABBR))
  by_team <- list()
  cap_teams <- lapply(teams, function(tm) {
    tc <- a[a$team_abbr == tm, , drop = FALSE]
    tf <- fa[fa$team_abbr == tm, , drop = FALSE]
    by_team[[tm]] <<- .os_fa_list(head(tf, fa_per_team))
    committed <- round(sum(tc$next_cap, na.rm = TRUE), 2)
    list(team = tm,
         name = unname(NFL_TEAMS[tm]),
         committed = committed,
         players_under_contract = sum(!is.na(tc$final_season) & tc$final_season >= next_season),
         cap_space = if (is.na(cap_ceiling)) NA_real_ else round(cap_ceiling - committed, 2),
         pending_fa_count = nrow(tf),
         pending_fa_apy = round(sum(tf$apy_num, na.rm = TRUE), 2))
  })

  list(
    free_agents = list(final_season = as.integer(season),
                       total = nrow(fa),
                       total_apy = round(sum(fa$apy_num, na.rm = TRUE), 2),
                       per_team_limit = as.integer(fa_per_team),
                       league_top = .os_fa_list(head(fa, fa_league_top)),
                       by_team = by_team),
    cap = list(season = next_season,
               cap_ceiling = if (is.na(cap_ceiling)) NA_real_ else cap_ceiling,
               teams = cap_teams)
  )
}

# ------------------------------------------------------------------------------
# Season phase and draft order (schedule only)
# ------------------------------------------------------------------------------

os_phase <- function(sched, season = CURRENT_SEASON) {
  s <- sched[sched$season == season & !is.na(sched$game_type), , drop = FALSE]
  reg <- s[s$game_type == "REG", , drop = FALSE]
  sb <- s[s$game_type == "SB", , drop = FALSE]
  if (!nrow(reg) || !all(.os_done(reg))) return("regular_season")
  if (!nrow(sb) || !all(.os_done(sb))) return("postseason")
  "offseason"
}

# Per-team W/L/T, win percentage and strength of schedule from final regular-season games.
os_team_records <- function(reg) {
  reg <- reg[.os_done(reg), , drop = FALSE]
  teams <- sort(unique(c(reg$home_team, reg$away_team)))
  rec <- data.frame(team = teams, w = 0L, l = 0L, t = 0L, stringsAsFactors = FALSE)
  for (i in seq_len(nrow(reg))) {
    g <- reg[i, ]
    h <- match(g$home_team, teams); a <- match(g$away_team, teams)
    if (g$home_score > g$away_score) { rec$w[h] <- rec$w[h] + 1L; rec$l[a] <- rec$l[a] + 1L }
    else if (g$home_score < g$away_score) { rec$w[a] <- rec$w[a] + 1L; rec$l[h] <- rec$l[h] + 1L }
    else { rec$t[h] <- rec$t[h] + 1L; rec$t[a] <- rec$t[a] + 1L }
  }
  gp <- rec$w + rec$l + rec$t
  rec$win_pct <- ifelse(gp > 0, (rec$w + 0.5 * rec$t) / gp, NA_real_)
  rec$sos <- vapply(teams, function(tm) {
    opp <- c(reg$away_team[reg$home_team == tm], reg$home_team[reg$away_team == tm])
    k <- match(opp, teams)
    den <- sum(gp[k])
    if (!den) NA_real_ else sum(rec$w[k] + 0.5 * rec$t[k]) / den
  }, 0)
  rec
}

.os_record_str <- function(r) if (r$t > 0) sprintf("%d-%d-%d", r$w, r$l, r$t) else sprintf("%d-%d", r$w, r$l)

.os_group_rows <- function(teams, rec, group) {
  r <- rec[match(teams, rec$team), , drop = FALSE]
  r <- r[order(r$win_pct, r$sos, r$team), , drop = FALSE]
  key <- paste(r$win_pct, r$sos)
  dup <- key %in% key[duplicated(key)]
  lapply(seq_len(nrow(r)), function(i) list(team = r$team[i], group = group,
                                             record = .os_record_str(r[i, ]),
                                             win_pct = round(r$win_pct[i], 3),
                                             sos = round(r$sos[i], 3),
                                             tie_unresolved = dup[i]))
}

.os_loser <- function(g) ifelse(g$home_score > g$away_score, g$away_team, g$home_team)

build_os_draft_order <- function(sched, season = CURRENT_SEASON) {
  s <- sched[sched$season == season & !is.na(sched$game_type), , drop = FALSE]
  reg <- s[s$game_type == "REG", , drop = FALSE]
  post <- s[s$game_type %in% c("WC", "DIV", "CON", "SB"), , drop = FALSE]
  out <- list(draft_year = as.integer(season) + 1L, status = "not_set", picks = list())
  if (!nrow(reg) || !all(.os_done(reg))) return(out)
  rec <- os_team_records(reg)
  field <- unique(c(post$home_team[post$game_type %in% c("WC", "DIV")],
                    post$away_team[post$game_type %in% c("WC", "DIV")]))
  if (length(field) < NFL_PLAYOFF_FIELD) return(out)

  rows <- .os_group_rows(setdiff(rec$team, field), rec, "non_playoff")
  for (grp in OFFSEASON_POST_GROUPS) {
    g <- post[post$game_type == grp$code, , drop = FALSE]
    if (!nrow(g) || !all(.os_done(g))) break
    rows <- c(rows, .os_group_rows(.os_loser(g), rec, grp$group))
    if (grp$code == "SB") {
      winner <- ifelse(g$home_score > g$away_score, g$home_team, g$away_team)
      rows <- c(rows, .os_group_rows(winner, rec, "super_bowl_winner"))
    }
  }
  for (i in seq_along(rows)) {
    rows[[i]] <- c(list(pick = i), rows[[i]], list(name = unname(NFL_TEAMS[rows[[i]]$team])))
  }
  out$picks <- rows
  out$status <- if (length(rows) >= NFL_TEAM_COUNT) "complete" else "partial"
  out
}

# ------------------------------------------------------------------------------
# Trades
# ------------------------------------------------------------------------------

build_os_trades <- function(trades, sched, season = CURRENT_SEASON) {
  latest <- if (!is.null(trades) && nrow(trades)) format(max(as.Date(trades$trade_date), na.rm = TRUE)) else NA_character_
  sb <- sched[sched$season == season & !is.na(sched$game_type) & sched$game_type == "SB", , drop = FALSE]
  sb_done <- nrow(sb) > 0 && all(.os_done(sb))
  out <- list(available = !is.null(trades), window_start = NA_character_,
              latest_source_date = latest, trades = list())
  if (!sb_done) return(out)
  start <- as.Date(max(as.character(sb$gameday)))
  out$window_start <- format(start)
  if (is.null(trades) || !nrow(trades)) return(out)
  t <- trades[!is.na(trades$trade_date) & as.Date(trades$trade_date) > start, , drop = FALSE]
  if (!nrow(t)) return(out)
  ids <- unique(t$trade_id[order(as.Date(t$trade_date), t$trade_id)])
  out$trades <- lapply(rev(ids), function(id) {
    x <- t[t$trade_id == id, , drop = FALSE]
    items <- lapply(seq_len(nrow(x)), function(i) {
      r <- x[i, , drop = FALSE]
      is_pick <- !is.na(r$pick_season)
      list(from = as.character(r$gave), to = as.character(r$received),
           kind = if (is_pick) "pick" else "player",
           player = if (is_pick) NA_character_ else as.character(r$pfr_name),
           pick_season = if (is_pick) as.integer(r$pick_season) else NA_integer_,
           pick_round = if (is_pick) as.integer(r$pick_round) else NA_integer_,
           pick_number = if (is_pick) as.integer(r$pick_number) else NA_integer_,
           conditional = is_pick && isTRUE(as.integer(r$conditional) == 1L))
    })
    list(trade_id = as.integer(id), trade_date = format(as.Date(x$trade_date[1])),
         teams = sort(unique(c(x$gave, x$received))), items = items)
  })
  out
}

# ------------------------------------------------------------------------------
# Whole payload
# ------------------------------------------------------------------------------

# `contracts` = load_contracts() rows (or NULL), `trades` = load_trades() rows (or NULL),
# `prev` = the previously published offseason.json, parsed (or NULL). A section whose source is
# NULL is carried forward from `prev` for the same season, keeping its original fetched_at
# stamp; with no usable `prev`, contracts are required (stop) and trades are marked unavailable.
build_offseason <- function(contracts, sched, trades = NULL, season = CURRENT_SEASON, now = Sys.time(),
                            contracts_fetched_at = NA_character_, trades_fetched_at = NA_character_,
                            cap_ceiling = OFFSEASON_NEXT_CAP_CEILING, prev = NULL) {
  sched <- as.data.frame(sched)
  if (!is.null(prev) && !identical(as.integer(prev$season %||% NA), as.integer(season))) prev <- NULL
  if (!is.null(contracts)) {
    ct <- build_os_contracts(contracts, season = season, cap_ceiling = cap_ceiling)
  } else if (!is.null(prev$free_agents) && !is.null(prev$cap)) {
    log_warn("export_offseason: no fresh contracts; pending free agents and cap commitments carried forward from the previous offseason.json")
    ct <- list(free_agents = prev$free_agents, cap = prev$cap)
    contracts_fetched_at <- prev$sources$contracts_fetched_at %||% NA_character_
  } else {
    stop("export_offseason: no contracts data and no previous offseason.json for season ", season)
  }
  if (!is.null(trades)) {
    tr <- build_os_trades(trades, sched, season)
  } else if (!is.null(prev$trades)) {
    log_warn("export_offseason: no fresh trades; trades section carried forward from the previous offseason.json")
    tr <- prev$trades
    trades_fetched_at <- prev$sources$trades_fetched_at %||% NA_character_
  } else {
    tr <- build_os_trades(NULL, sched, season)
  }
  list(schema_version = OFFSEASON_SCHEMA_VERSION,
       sport = "nfl",
       season = as.integer(season),
       next_season = as.integer(season) + 1L,
       generated_at = .os_iso(now),
       phase = os_phase(sched, season),
       sources = list(contracts = "OverTheCap via nflreadr::load_contracts()",
                      contracts_fetched_at = contracts_fetched_at,
                      trades = "nflverse via nflreadr::load_trades()",
                      trades_fetched_at = trades_fetched_at,
                      schedule = "nflverse via nflreadr::load_schedules()"),
       free_agents = ct$free_agents,
       cap = ct$cap,
       draft_order = build_os_draft_order(sched, season),
       trades = tr)
}

os_to_json <- function(x) jsonlite::toJSON(x, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA)

# One nflreadr fetch; NULL (with a warning) on any failure or an empty result.
.os_fetch <- function(label, loader) {
  tryCatch({
    d <- as.data.frame(loader())
    if (!nrow(d)) stop("no rows")
    d
  }, error = function(e) {
    log_warn(sprintf("export_offseason: %s fetch failed (%s)", label, conditionMessage(e)))
    NULL
  })
}

.os_read_prev <- function(path) {
  if (!file.exists(path)) return(NULL)
  tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) {
    log_warn(sprintf("export_offseason: previous %s could not be parsed (%s)", path, conditionMessage(e)))
    NULL
  })
}

# `contracts_loader` / `trades_loader` default to nflreadr; tests pass stubs (or NULL to skip).
run_export_offseason <- function(out_file = WEB_JSON_OFFSEASON,
                                 schedule_file = CACHE_SCHEDULES,
                                 contracts_loader = function() nflreadr::load_contracts(),
                                 trades_loader = function() nflreadr::load_trades(),
                                 now = Sys.time()) {
  if (!file.exists(schedule_file)) stop("export_offseason: missing ", schedule_file)
  have_pkg <- requireNamespace("nflreadr", quietly = TRUE)
  fetched_at <- .os_iso(Sys.time())
  contracts <- if (!is.null(contracts_loader)) .os_fetch("load_contracts()", contracts_loader) else NULL
  trades <- if (!is.null(trades_loader)) .os_fetch("load_trades()", trades_loader) else NULL
  if (!have_pkg && (is.null(contracts) || is.null(trades))) log_warn("export_offseason: package nflreadr is not installed")
  res <- build_offseason(contracts, readRDS(schedule_file), trades = trades, now = now,
                         contracts_fetched_at = fetched_at, trades_fetched_at = fetched_at,
                         prev = .os_read_prev(out_file))
  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  writeLines(os_to_json(res), out_file, useBytes = TRUE)
  message(sprintf("  OK wrote %s (phase %s, %d pending free agents, draft order %s, %d offseason trade(s))",
                  out_file, res$phase, res$free_agents$total, res$draft_order$status, length(res$trades$trades)))
  invisible(res)
}
