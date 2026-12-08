# ==============================================================================
# tools/refresh_game_details.R - Preliminary ESPN NFL Box Score Builder
#
# Builds per-game web/public/data/games/<game_id>.json files from ESPN's public
# NFL summary endpoint using base R + jsonlite ONLY (no local nflverse .rds
# caches, no dplyr, no nflreadr). Designed to run in GitHub Actions ~35 minutes
# after each NFL final (NFL_analytics#289), before the morning workstation
# pipeline runs tools/game_details_builder.R.
#
# TWO-WRITER RULE:
#   1. Nightly close-out (this script) writes games/<game_id>.json with
#      top-level `source = "espn_preliminary"`. It NEVER overwrites a file that
#      the morning run has already finalized (completed with box score and NO
#      `source` field). Re-runs are idempotent.
#   2. Morning full run (tools/game_details_builder.R) remains authoritative:
#      once nflverse caches contain stats for the game, it overwrites any
#      `espn_preliminary` file and omits `source`.
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))

if (!exists("NFL_TEAMS") || !exists("NFL_ESPN_TEAM_CROSSWALK")) {
  if (file.exists("config.R")) {
    source("config.R")
  }
}

ESPN_NFL_SUMMARY_URL <-
  "https://site.api.espn.com/apis/site/v2/sports/football/nfl/summary?event=%s"

.rgd_null_coalesce <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

.rgd_is_scalar_na <- function(x) {
  is.null(x) || length(x) == 0L || (length(x) == 1L && is.na(x))
}

.rgd_parse_int <- function(x, default = NA_integer_) {
  if (.rgd_is_scalar_na(x)) return(default)
  s <- trimws(as.character(x)[1L])
  if (!nzchar(s) || identical(s, "--") || identical(s, "-")) return(default)
  val <- suppressWarnings(as.integer(s))
  if (is.na(val)) default else val
}

.rgd_parse_num <- function(x, default = NA_real_) {
  if (.rgd_is_scalar_na(x)) return(default)
  s <- trimws(as.character(x)[1L])
  if (!nzchar(s) || identical(s, "--") || identical(s, "-")) return(default)
  val <- suppressWarnings(as.numeric(s))
  if (is.na(val) || !is.finite(val)) default else val
}

.rgd_split_pair <- function(x, sep = "/") {
  if (.rgd_is_scalar_na(x)) return(c(NA_integer_, NA_integer_))
  s <- trimws(as.character(x)[1L])
  if (!nzchar(s) || identical(s, "--")) return(c(NA_integer_, NA_integer_))
  parts <- strsplit(s, sep, fixed = TRUE)[[1L]]
  if (length(parts) != 2L) return(c(NA_integer_, NA_integer_))
  c(.rgd_parse_int(parts[1L]), .rgd_parse_int(parts[2L]))
}

#' Map ESPN team abbreviation or team id to canonical nflverse abbreviation
.rgd_espn_to_nflverse_abbr <- function(espn_abbr = NULL, espn_team_id = NULL, crosswalk = NULL) {
  abbr_raw <- if (!.rgd_is_scalar_na(espn_abbr)) toupper(trimws(as.character(espn_abbr)[1L])) else ""
  id_raw <- if (!.rgd_is_scalar_na(espn_team_id)) trimws(as.character(espn_team_id)[1L]) else ""

  # 1. Crosswalk teams list (from nfl_team_crosswalk.json)
  if (!is.null(crosswalk) && !is.null(crosswalk$teams) && length(crosswalk$teams) > 0L) {
    for (tm in crosswalk$teams) {
      if (nzchar(id_raw) && identical(as.character(tm$espn_team_id), id_raw)) {
        return(as.character(tm$nflverse_abbr))
      }
      if (nzchar(abbr_raw) && identical(toupper(as.character(tm$espn_abbr)), abbr_raw)) {
        return(as.character(tm$nflverse_abbr))
      }
    }
  }

  # 2. config.R NFL_ESPN_TEAM_CROSSWALK
  if (exists("NFL_ESPN_TEAM_CROSSWALK") && is.data.frame(NFL_ESPN_TEAM_CROSSWALK)) {
    cw <- NFL_ESPN_TEAM_CROSSWALK
    if (nzchar(id_raw)) {
      hit <- which(as.character(cw$espn_team_id) == id_raw)
      if (length(hit) > 0L) return(as.character(cw$nflverse_abbr[hit[1L]]))
    }
    if (nzchar(abbr_raw)) {
      hit <- which(toupper(as.character(cw$espn_abbr)) == abbr_raw)
      if (length(hit) > 0L) return(as.character(cw$nflverse_abbr[hit[1L]]))
    }
  }

  # 3. Direct known ESPN -> nflverse aliases
  if (identical(abbr_raw, "LAR")) return("LA")
  if (identical(abbr_raw, "WSH")) return("WAS")
  if (nzchar(abbr_raw)) return(abbr_raw)
  NA_character_
}

#' Build game_id -> espn_event_id lookup list from nfl_team_crosswalk.json
load_espn_event_id_map <- function(crosswalk_path = NULL, crosswalk = NULL) {
  cw <- crosswalk
  if (is.null(cw) && !is.null(crosswalk_path) && file.exists(crosswalk_path)) {
    cw <- tryCatch(
      jsonlite::fromJSON(crosswalk_path, simplifyVector = FALSE),
      error = function(e) NULL
    )
  }
  out <- list()
  if (is.null(cw) || is.null(cw$games) || length(cw$games) == 0L) {
    return(out)
  }
  for (g in cw$games) {
    gid <- as.character(.rgd_null_coalesce(g$game_id, ""))
    eid <- as.character(.rgd_null_coalesce(g$espn_event_id, ""))
    if (nzchar(gid) && nzchar(eid)) {
      out[[gid]] <- eid
    }
  }
  out
}

#' Fetch ESPN NFL game summary JSON (injectable for offline tests)
fetch_espn_nfl_summary <- function(espn_event_id) {
  url <- sprintf(ESPN_NFL_SUMMARY_URL, as.character(espn_event_id))
  jsonlite::fromJSON(url, simplifyVector = FALSE)
}

#' Check whether an existing games/<id>.json was finalized by the morning run
#'
#' Two-writer rule: a file is morning-finalized when it has a completed payload
#' with box_score AND no `source` field (i.e. not `_preliminary`).
is_morning_finalized_game_detail <- function(path) {
  if (!file.exists(path)) return(FALSE)
  env <- tryCatch(
    jsonlite::fromJSON(path, simplifyVector = FALSE),
    error = function(e) NULL
  )
  if (is.null(env) || !is.list(env)) return(FALSE)

  src <- env$source
  if (!is.null(src) && is.character(src) && nzchar(trimws(src[1L]))) {
    return(FALSE)
  }

  d <- env$data
  if (is.null(d) || !is.list(d)) return(FALSE)
  isTRUE(d$is_completed) && (isTRUE(d$has_box_score) || !is.null(d$box_score))
}

#' Parse ESPN boxscore$players entry for one team into NflPlayerBoxRow list
.rgd_parse_team_players <- function(team_player_block, team_abbr) {
  if (is.null(team_player_block) || is.null(team_player_block$statistics)) {
    return(list())
  }

  players_by_id <- list()
  player_order <- character(0)

  ensure_player <- function(athlete) {
    if (is.null(athlete)) return(NULL)
    raw_id <- trimws(as.character(.rgd_null_coalesce(athlete$id, "")))
    raw_name <- trimws(as.character(.rgd_null_coalesce(
      athlete$displayName,
      .rgd_null_coalesce(athlete$shortName, "")
    )))
    if (!nzchar(raw_name) || nchar(raw_name) < 2L) return(NULL)

    pid <- if (nzchar(raw_id) && nchar(raw_id) >= 2L) {
      raw_id
    } else if (nzchar(raw_id)) {
      paste0("espn_", raw_id)
    } else {
      paste0("espn_", gsub("[^a-z0-9]+", "_", tolower(raw_name)))
    }

    if (is.null(players_by_id[[pid]])) {
      pos <- NULL
      if (!is.null(athlete$position) && !is.null(athlete$position$abbreviation)) {
        pos_str <- trimws(as.character(athlete$position$abbreviation)[1L])
        if (nzchar(pos_str)) pos <- pos_str
      }
      players_by_id[[pid]] <<- list(
        playerId   = pid,
        playerName = raw_name,
        teamAbbr   = team_abbr,
        position   = pos,
        categories = character(0),
        snap_pct   = NULL
      )
      player_order <<- c(player_order, pid)
    }
    pid
  }

  add_category <- function(pid, cat_name) {
    cur <- players_by_id[[pid]]$categories
    if (!(cat_name %in% cur)) {
      players_by_id[[pid]]$categories <<- c(cur, cat_name)
    }
  }

  for (stat_group in team_player_block$statistics) {
    gname <- tolower(trimws(as.character(.rgd_null_coalesce(stat_group$name, ""))))
    labels <- toupper(trimws(unlist(stat_group$labels)))
    athletes <- stat_group$athletes
    if (is.null(athletes) || length(athletes) == 0L || length(labels) == 0L) next

    label_val <- function(stats_vec, label_name) {
      idx <- match(label_name, labels)
      if (is.na(idx) || idx > length(stats_vec)) return(NULL)
      stats_vec[[idx]]
    }

    for (ath_entry in athletes) {
      pid <- ensure_player(ath_entry$athlete)
      if (is.null(pid)) next
      sv <- ath_entry$stats
      if (is.null(sv) || length(sv) == 0L) next

      if (identical(gname, "passing")) {
        ca <- .rgd_split_pair(label_val(sv, "C/ATT"), "/")
        comp <- if (is.na(ca[1L])) 0L else max(0L, ca[1L])
        att  <- if (is.na(ca[2L])) 0L else max(0L, ca[2L])
        yds  <- .rgd_parse_int(label_val(sv, "YDS"), 0L)
        tds  <- max(0L, .rgd_parse_int(label_val(sv, "TD"), 0L))
        ints <- max(0L, .rgd_parse_int(label_val(sv, "INT"), 0L))
        sk   <- .rgd_split_pair(label_val(sv, "SACKS"), "-")
        sacks_suf <- if (is.na(sk[1L])) 0L else max(0L, sk[1L])
        sack_yds  <- if (is.na(sk[2L])) 0L else sk[2L]

        if (att > 0L || comp > 0L || yds != 0L || tds > 0L || ints > 0L || sacks_suf > 0L) {
          add_category(pid, "passing")
          players_by_id[[pid]]$completions           <- comp
          players_by_id[[pid]]$attempts              <- att
          players_by_id[[pid]]$passing_yards         <- yds
          players_by_id[[pid]]$passing_tds           <- tds
          players_by_id[[pid]]$passing_interceptions <- ints
          players_by_id[[pid]]$sacks_suffered        <- sacks_suf
          players_by_id[[pid]]$sack_yards_lost       <- sack_yds
          players_by_id[[pid]]$passing_epa           <- NULL
          players_by_id[[pid]]$passing_cpoe          <- NULL
        }
      } else if (identical(gname, "rushing")) {
        car <- max(0L, .rgd_parse_int(label_val(sv, "CAR"), 0L))
        yds <- .rgd_parse_int(label_val(sv, "YDS"), 0L)
        tds <- max(0L, .rgd_parse_int(label_val(sv, "TD"), 0L))
        if (car > 0L || yds != 0L || tds > 0L) {
          add_category(pid, "rushing")
          players_by_id[[pid]]$carries       <- car
          players_by_id[[pid]]$rushing_yards <- yds
          players_by_id[[pid]]$rushing_tds   <- tds
          players_by_id[[pid]]$rushing_epa   <- NULL
        }
      } else if (identical(gname, "receiving")) {
        rec  <- max(0L, .rgd_parse_int(label_val(sv, "REC"), 0L))
        yds  <- .rgd_parse_int(label_val(sv, "YDS"), 0L)
        tds  <- max(0L, .rgd_parse_int(label_val(sv, "TD"), 0L))
        tgts <- max(0L, .rgd_parse_int(label_val(sv, "TGTS"), rec))
        if (rec > 0L || tgts > 0L || yds != 0L || tds > 0L) {
          add_category(pid, "receiving")
          players_by_id[[pid]]$receptions      <- rec
          players_by_id[[pid]]$targets         <- tgts
          players_by_id[[pid]]$receiving_yards <- yds
          players_by_id[[pid]]$receiving_tds   <- tds
          players_by_id[[pid]]$receiving_epa   <- NULL
        }
      } else if (identical(gname, "defensive")) {
        tot   <- max(0L, .rgd_parse_int(label_val(sv, "TOT"), 0L))
        solo  <- max(0L, .rgd_parse_int(label_val(sv, "SOLO"), 0L))
        asst  <- max(0L, tot - solo)
        sacks <- max(0, .rgd_parse_num(label_val(sv, "SACKS"), 0))
        tfl   <- max(0L, .rgd_parse_int(label_val(sv, "TFL"), 0L))
        pd    <- max(0L, .rgd_parse_int(label_val(sv, "PD"), 0L))
        qbh   <- max(0L, .rgd_parse_int(label_val(sv, "QB HTS"), 0L))
        if (tot > 0L || solo > 0L || sacks > 0 || tfl > 0L || pd > 0L || qbh > 0L) {
          add_category(pid, "defense")
          players_by_id[[pid]]$def_tackles_solo     <- solo
          players_by_id[[pid]]$def_tackle_assists   <- asst
          players_by_id[[pid]]$def_tackles_for_loss <- tfl
          players_by_id[[pid]]$def_sacks            <- round(sacks, 1)
          players_by_id[[pid]]$def_qb_hits          <- qbh
          players_by_id[[pid]]$def_pass_defended    <- pd
          if (is.null(players_by_id[[pid]]$def_interceptions)) {
            players_by_id[[pid]]$def_interceptions <- 0L
          }
        }
      } else if (identical(gname, "interceptions")) {
        ints <- max(0L, .rgd_parse_int(label_val(sv, "INT"), 0L))
        if (ints > 0L) {
          add_category(pid, "defense")
          players_by_id[[pid]]$def_interceptions <- ints
          if (is.null(players_by_id[[pid]]$def_tackles_solo)) {
            players_by_id[[pid]]$def_tackles_solo <- 0L
          }
          if (is.null(players_by_id[[pid]]$def_tackle_assists)) {
            players_by_id[[pid]]$def_tackle_assists <- 0L
          }
          if (is.null(players_by_id[[pid]]$def_sacks)) {
            players_by_id[[pid]]$def_sacks <- 0
          }
        }
      } else if (identical(gname, "kicking")) {
        fg <- .rgd_split_pair(label_val(sv, "FG"), "/")
        xp <- .rgd_split_pair(label_val(sv, "XP"), "/")
        fg_m <- if (is.na(fg[1L])) 0L else max(0L, fg[1L])
        fg_a <- if (is.na(fg[2L])) 0L else max(0L, fg[2L])
        xp_m <- if (is.na(xp[1L])) 0L else max(0L, xp[1L])
        xp_a <- if (is.na(xp[2L])) 0L else max(0L, xp[2L])
        lg_raw <- .rgd_parse_int(label_val(sv, "LONG"), NA_integer_)
        fg_lg <- if (!is.na(lg_raw) && lg_raw >= 0L && lg_raw <= 100L) lg_raw else NULL

        if (fg_a > 0L || xp_a > 0L || fg_m > 0L || xp_m > 0L) {
          add_category(pid, "kicking")
          players_by_id[[pid]]$fg_made  <- fg_m
          players_by_id[[pid]]$fg_att   <- fg_a
          players_by_id[[pid]]$fg_long  <- fg_lg
          players_by_id[[pid]]$pat_made <- xp_m
          players_by_id[[pid]]$pat_att  <- xp_a
        }
      }
    }
  }

  rows <- list()
  for (pid in player_order) {
    p <- players_by_id[[pid]]
    if (length(p$categories) == 0L) next
    p$categories <- I(as.character(p$categories))
    rows[[length(rows) + 1L]] <- p
  }
  rows
}

#' Build category leaders from parsed player box rows (mirrors game_details_builder.R)
.rgd_build_leaders <- function(away_players, home_players, away_tm, home_tm) {
  leaders <- list()

  pick_team_leaders <- function(players, tm) {
    if (length(players) == 0L) return()

    # 1. Passing
    passers <- Filter(function(p) "passing" %in% as.character(p$categories), players)
    if (length(passers) > 0L) {
      ord <- order(
        -vapply(passers, function(p) as.numeric(.rgd_null_coalesce(p$passing_yards, 0L)), numeric(1)),
        -vapply(passers, function(p) as.numeric(.rgd_null_coalesce(p$completions, 0L)), numeric(1)),
        vapply(passers, function(p) p$playerName, character(1))
      )
      top <- passers[[ord[1L]]]
      leaders[[length(leaders) + 1L]] <<- list(
        category   = "passing",
        teamAbbr   = tm,
        playerId   = top$playerId,
        playerName = top$playerName,
        stat_line  = sprintf("%d/%d, %d YDS, %d TD",
                             as.integer(.rgd_null_coalesce(top$completions, 0L)),
                             as.integer(.rgd_null_coalesce(top$attempts, 0L)),
                             as.integer(.rgd_null_coalesce(top$passing_yards, 0L)),
                             as.integer(.rgd_null_coalesce(top$passing_tds, 0L)))
      )
    }

    # 2. Rushing
    rushers <- Filter(function(p) "rushing" %in% as.character(p$categories), players)
    if (length(rushers) > 0L) {
      ord <- order(
        -vapply(rushers, function(p) as.numeric(.rgd_null_coalesce(p$rushing_yards, 0L)), numeric(1)),
        -vapply(rushers, function(p) as.numeric(.rgd_null_coalesce(p$rushing_tds, 0L)), numeric(1)),
        -vapply(rushers, function(p) as.numeric(.rgd_null_coalesce(p$carries, 0L)), numeric(1)),
        vapply(rushers, function(p) p$playerName, character(1))
      )
      top <- rushers[[ord[1L]]]
      leaders[[length(leaders) + 1L]] <<- list(
        category   = "rushing",
        teamAbbr   = tm,
        playerId   = top$playerId,
        playerName = top$playerName,
        stat_line  = sprintf("%d CAR, %d YDS, %d TD",
                             as.integer(.rgd_null_coalesce(top$carries, 0L)),
                             as.integer(.rgd_null_coalesce(top$rushing_yards, 0L)),
                             as.integer(.rgd_null_coalesce(top$rushing_tds, 0L)))
      )
    }

    # 3. Receiving
    receivers <- Filter(function(p) "receiving" %in% as.character(p$categories), players)
    if (length(receivers) > 0L) {
      ord <- order(
        -vapply(receivers, function(p) as.numeric(.rgd_null_coalesce(p$receiving_yards, 0L)), numeric(1)),
        -vapply(receivers, function(p) as.numeric(.rgd_null_coalesce(p$receiving_tds, 0L)), numeric(1)),
        -vapply(receivers, function(p) as.numeric(.rgd_null_coalesce(p$receptions, 0L)), numeric(1)),
        vapply(receivers, function(p) p$playerName, character(1))
      )
      top <- receivers[[ord[1L]]]
      leaders[[length(leaders) + 1L]] <<- list(
        category   = "receiving",
        teamAbbr   = tm,
        playerId   = top$playerId,
        playerName = top$playerName,
        stat_line  = sprintf("%d REC, %d YDS, %d TD",
                             as.integer(.rgd_null_coalesce(top$receptions, 0L)),
                             as.integer(.rgd_null_coalesce(top$receiving_yards, 0L)),
                             as.integer(.rgd_null_coalesce(top$receiving_tds, 0L)))
      )
    }

    # 4. Defense
    defenders <- Filter(function(p) "defense" %in% as.character(p$categories), players)
    if (length(defenders) > 0L) {
      ord <- order(
        -vapply(defenders, function(p) as.numeric(.rgd_null_coalesce(p$def_sacks, 0)), numeric(1)),
        -vapply(defenders, function(p) as.numeric(.rgd_null_coalesce(p$def_interceptions, 0L)), numeric(1)),
        -vapply(defenders, function(p) as.numeric(.rgd_null_coalesce(p$def_tackles_solo, 0L)), numeric(1)),
        vapply(defenders, function(p) p$playerName, character(1))
      )
      top <- defenders[[ord[1L]]]
      sacks <- as.numeric(.rgd_null_coalesce(top$def_sacks, 0))
      ints  <- as.integer(.rgd_null_coalesce(top$def_interceptions, 0L))
      solo  <- as.integer(.rgd_null_coalesce(top$def_tackles_solo, 0L))
      asst  <- as.integer(.rgd_null_coalesce(top$def_tackle_assists, 0L))
      parts <- character(0)
      if (sacks > 0) parts <- c(parts, sprintf("%.1f SCK", sacks))
      if (ints > 0L) parts <- c(parts, sprintf("%d INT", ints))
      if (solo > 0L) parts <- c(parts, sprintf("%d TKL", solo))
      if (length(parts) == 0L) parts <- c(sprintf("%d TKL", asst))
      leaders[[length(leaders) + 1L]] <<- list(
        category   = "defense",
        teamAbbr   = tm,
        playerId   = top$playerId,
        playerName = top$playerName,
        stat_line  = paste(parts, collapse = ", ")
      )
    }
  }

  pick_team_leaders(away_players, away_tm)
  pick_team_leaders(home_players, home_tm)

  if (length(leaders) == 0L) NULL else I(leaders)
}

#' Build team_stats array reconciling player sums (contract invariant) + ESPN team totals
.rgd_build_team_stats <- function(away_team_block, home_team_block, away_players, home_players) {
  get_espn_stat <- function(team_block, stat_name) {
    if (is.null(team_block) || is.null(team_block$statistics)) return(NULL)
    for (st in team_block$statistics) {
      if (identical(as.character(.rgd_null_coalesce(st$name, "")), stat_name)) {
        return(st$displayValue)
      }
    }
    NULL
  }

  sum_field <- function(players, field) {
    if (length(players) == 0L) return(0L)
    sum(vapply(players, function(p) as.integer(.rgd_null_coalesce(p[[field]], 0L)), integer(1)))
  }

  # Reconcile passing_yards, rushing_yards, total_yards, and completions_attempts
  # directly from parsed player rows so player-to-team counting stat parity
  # (web/tests/contracts/game-detail.test.ts) holds exactly.
  away_pass_yd <- sum_field(away_players, "passing_yards")
  home_pass_yd <- sum_field(home_players, "passing_yards")
  away_rush_yd <- sum_field(away_players, "rushing_yards")
  home_rush_yd <- sum_field(home_players, "rushing_yards")
  away_tot_yd  <- away_pass_yd + away_rush_yd
  home_tot_yd  <- home_pass_yd + home_rush_yd

  away_comp <- sum_field(away_players, "completions")
  away_att  <- sum_field(away_players, "attempts")
  home_comp <- sum_field(home_players, "completions")
  home_att  <- sum_field(home_players, "attempts")

  away_to <- .rgd_parse_int(get_espn_stat(away_team_block, "turnovers"), NA_integer_)
  home_to <- .rgd_parse_int(get_espn_stat(home_team_block, "turnovers"), NA_integer_)
  away_fd <- .rgd_parse_int(get_espn_stat(away_team_block, "firstDowns"), NA_integer_)
  home_fd <- .rgd_parse_int(get_espn_stat(home_team_block, "firstDowns"), NA_integer_)

  away_pen <- get_espn_stat(away_team_block, "totalPenaltiesYards")
  home_pen <- get_espn_stat(home_team_block, "totalPenaltiesYards")
  away_sk  <- get_espn_stat(away_team_block, "sacksYardsLost")
  home_sk  <- get_espn_stat(home_team_block, "sacksYardsLost")

  I(list(
    list(stat_key = "total_yards", label = "Total Yards",
         away_value = away_tot_yd, home_value = home_tot_yd),
    list(stat_key = "passing_yards", label = "Passing Yards",
         away_value = away_pass_yd, home_value = home_pass_yd),
    list(stat_key = "rushing_yards", label = "Rushing Yards",
         away_value = away_rush_yd, home_value = home_rush_yd),
    list(stat_key = "completions_attempts", label = "Comp / Att",
         away_value = sprintf("%d/%d", away_comp, away_att),
         home_value = sprintf("%d/%d", home_comp, home_att)),
    list(stat_key = "turnovers", label = "Turnovers",
         away_value = if (is.na(away_to)) NULL else away_to,
         home_value = if (is.na(home_to)) NULL else home_to),
    list(stat_key = "penalties_yards", label = "Penalties - Yards",
         away_value = if (is.null(away_pen)) NULL else as.character(away_pen),
         home_value = if (is.null(home_pen)) NULL else as.character(home_pen)),
    list(stat_key = "first_downs", label = "First Downs",
         away_value = if (is.na(away_fd)) NULL else away_fd,
         home_value = if (is.na(home_fd)) NULL else home_fd),
    list(stat_key = "sacks_yards_lost", label = "Sacks - Yards Lost",
         away_value = if (is.null(away_sk)) NULL else as.character(away_sk),
         home_value = if (is.null(home_sk)) NULL else as.character(home_sk))
  ))
}

#' Pure transform: ESPN NFL summary + matchup row -> GameDetailEnvelope list
#'
#' @param summary Parsed JSON list from ESPN NFL summary endpoint.
#' @param matchup_row Single-row data.frame or named list from matchups_current_week.json.
#' @param crosswalk Optional parsed nfl_team_crosswalk.json list.
#' @param generated_at Optional ISO-8601 UTC timestamp string.
#' @return GameDetailEnvelope list with top-level source = "espn_preliminary",
#'   or NULL if the summary does not carry a usable box score.
espn_summary_to_game_detail_envelope <- function(summary,
                                                 matchup_row,
                                                 crosswalk = NULL,
                                                 generated_at = format(as.POSIXlt(Sys.time(), tz = "UTC"), "%Y-%m-%dT%H:%M:%SZ")) {
  if (is.null(summary) || is.null(summary$boxscore)) return(NULL)
  bs <- summary$boxscore
  if (is.null(bs$players) || length(bs$players) == 0L) return(NULL)

  m <- if (is.data.frame(matchup_row)) as.list(matchup_row[1L, , drop = FALSE]) else as.list(matchup_row)
  gid <- as.character(m$game_id)
  season_int <- as.integer(m$season)
  week_int <- as.integer(m$week)
  away_tm <- as.character(m$away_team)
  home_tm <- as.character(m$home_team)

  # Match ESPN boxscore$players and boxscore$teams blocks to away_tm / home_tm
  find_team_block <- function(blocks, target_abbr) {
    if (is.null(blocks) || length(blocks) == 0L) return(NULL)
    for (blk in blocks) {
      tm_info <- blk$team
      if (is.null(tm_info)) next
      mapped <- .rgd_espn_to_nflverse_abbr(tm_info$abbreviation, tm_info$id, crosswalk = crosswalk)
      if (identical(mapped, target_abbr)) return(blk)
    }
    NULL
  }

  away_player_blk <- find_team_block(bs$players, away_tm)
  home_player_blk <- find_team_block(bs$players, home_tm)
  if (is.null(away_player_blk) && is.null(home_player_blk)) return(NULL)

  away_team_blk <- find_team_block(bs$teams, away_tm)
  home_team_blk <- find_team_block(bs$teams, home_tm)

  away_players <- .rgd_parse_team_players(away_player_blk, away_tm)
  home_players <- .rgd_parse_team_players(home_player_blk, home_tm)
  if (length(away_players) == 0L && length(home_players) == 0L) return(NULL)

  away_score <- .rgd_parse_int(m$away_score, NA_integer_)
  home_score <- .rgd_parse_int(m$home_score, NA_integer_)
  if (is.na(away_score) || is.na(home_score)) {
    # Fallback to ESPN header competitors if matchup row lacked scores
    comps <- tryCatch(summary$header$competitions[[1L]]$competitors, error = function(e) NULL)
    if (!is.null(comps)) {
      for (c_item in comps) {
        c_abbr <- .rgd_espn_to_nflverse_abbr(c_item$team$abbreviation, c_item$team$id, crosswalk = crosswalk)
        if (identical(c_abbr, away_tm) && is.na(away_score)) away_score <- .rgd_parse_int(c_item$score, NA_integer_)
        if (identical(c_abbr, home_tm) && is.na(home_score)) home_score <- .rgd_parse_int(c_item$score, NA_integer_)
      }
    }
  }
  if (is.na(away_score) || is.na(home_score)) return(NULL)

  # Forecast copied straight from matchup row (never recomputed or altered)
  forecast_data <- NULL
  has_proj <- !identical(m$has_projection, FALSE) && !.rgd_is_scalar_na(m$projected_margin)
  if (isTRUE(has_proj)) {
    pred_correct <- if (.rgd_is_scalar_na(m$prediction_correct)) NULL else isTRUE(m$prediction_correct)
    forecast_data <- list(
      projected_margin   = round(as.numeric(m$projected_margin), 1) + 0,
      home_win_prob      = if (.rgd_is_scalar_na(m$home_win_prob)) NULL else as.numeric(m$home_win_prob),
      away_win_prob      = if (.rgd_is_scalar_na(m$away_win_prob)) NULL else as.numeric(m$away_win_prob),
      home_power_rating  = if (.rgd_is_scalar_na(m$home_power_rating)) NULL else as.numeric(m$home_power_rating),
      away_power_rating  = if (.rgd_is_scalar_na(m$away_power_rating)) NULL else as.numeric(m$away_power_rating),
      prediction_correct = pred_correct
    )
  }

  valid_weekdays <- c("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")
  weekday_val <- if (!.rgd_is_scalar_na(m$weekday) && as.character(m$weekday) %in% valid_weekdays) {
    as.character(m$weekday)
  } else NULL

  gametime_val <- if (!.rgd_is_scalar_na(m$gametime) && grepl("^\\d{2}:\\d{2}$", as.character(m$gametime))) {
    as.character(m$gametime)
  } else NULL

  away_name <- if (!.rgd_is_scalar_na(m$away_team_name) && nzchar(as.character(m$away_team_name))) {
    as.character(m$away_team_name)
  } else if (exists("NFL_TEAMS") && away_tm %in% names(NFL_TEAMS)) {
    unname(NFL_TEAMS[[away_tm]])
  } else away_tm

  home_name <- if (!.rgd_is_scalar_na(m$home_team_name) && nzchar(as.character(m$home_team_name))) {
    as.character(m$home_team_name)
  } else if (exists("NFL_TEAMS") && home_tm %in% names(NFL_TEAMS)) {
    unname(NFL_TEAMS[[home_tm]])
  } else home_tm

  team_stats <- .rgd_build_team_stats(away_team_blk, home_team_blk, away_players, home_players)
  leaders <- .rgd_build_leaders(away_players, home_players, away_tm, home_tm)

  season_lbl <- sprintf("%d-%d", season_int, season_int + 1L)

  payload <- list(
    game_id             = gid,
    season              = season_int,
    season_label        = season_lbl,
    week                = week_int,
    week_label          = sprintf("Week %d", week_int),
    gameday             = as.character(m$gameday),
    weekday             = weekday_val,
    gametime            = gametime_val,
    is_completed        = TRUE,
    has_box_score       = TRUE,
    away_team           = list(
      teamAbbr  = away_tm,
      teamName  = away_name,
      score     = away_score,
      is_winner = (away_score > home_score)
    ),
    home_team           = list(
      teamAbbr  = home_tm,
      teamName  = home_name,
      score     = home_score,
      is_winner = (home_score > away_score)
    ),
    forecast            = forecast_data,
    efficiency_factors  = NULL,
    team_stats          = team_stats,
    leaders             = leaders,
    box_score           = list(
      away_players = I(away_players),
      home_players = I(home_players)
    ),
    injury_designations = NULL,
    explainability      = NULL
  )

  list(
    schema_version = "1.0",
    generated_at   = generated_at,
    sport          = "nfl",
    endpoint       = "game_detail",
    season         = season_int,
    season_label   = season_lbl,
    game_id        = gid,
    source         = "espn_preliminary",
    data           = payload
  )
}

#' Fields this script cannot build from ESPN but the pipeline may already have
#' written into a preliminary file. They are all pregame (frozen attribution,
#' entering efficiency, injury report), so a later box-score refresh must keep them.
.RGD_PIPELINE_FIELDS <- c("explainability", "efficiency_factors", "injury_designations")

#' Keep non-null pipeline fields from the existing preliminary file
.rgd_carry_forward_pipeline_fields <- function(envelope, out_file) {
  if (!file.exists(out_file)) return(envelope)
  existing <- tryCatch(
    jsonlite::fromJSON(out_file, simplifyVector = FALSE),
    error = function(e) NULL
  )
  if (is.null(existing) || is.null(existing$data)) return(envelope)
  for (f in .RGD_PIPELINE_FIELDS) {
    if (is.null(envelope$data[[f]]) && !is.null(existing$data[[f]])) {
      envelope$data[f] <- list(existing$data[[f]])
    }
  }
  envelope
}

#' Write preliminary game detail JSON only if non-timestamp content changed
.rgd_write_envelope_if_changed <- function(envelope, out_file) {
  cand_json <- as.character(jsonlite::toJSON(envelope, auto_unbox = TRUE, pretty = 2, null = "null"))
  if (file.exists(out_file)) {
    exist_json <- paste(readLines(out_file, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
    strip_pattern <- '"generated_at"\\s*:\\s*"[^"]*",?'
    if (identical(trimws(gsub(strip_pattern, "", cand_json)),
                  trimws(gsub(strip_pattern, "", exist_json)))) {
      return(FALSE)
    }
  }
  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  writeLines(cand_json, out_file, useBytes = TRUE)
  TRUE
}

#' Refresh preliminary ESPN box score files for completed NFL games
#'
#' Enforces the two-writer rule: never overwrites a morning-finalized file
#' (completed with box score and no `source` field). Idempotent on re-run.
#'
#' @param matchups data.frame of matchup rows from matchups_current_week.json.
#' @param games_dir Directory containing web/public/data/games/<game_id>.json.
#' @param crosswalk_path Path to nfl_team_crosswalk.json (game_id -> espn_event_id).
#' @param crosswalk Optional pre-loaded crosswalk list (overrides crosswalk_path).
#' @param fetch_summary Injectable function(espn_event_id) -> parsed ESPN summary list.
#' @param target_game_ids Optional character vector restricting which games to evaluate.
#' @return list(written, skipped_finalized, skipped_unchanged, skipped_no_event_id, errors, files)
refresh_game_details <- function(matchups,
                                 games_dir = if (exists("WEB_GAMES_DIR")) WEB_GAMES_DIR else file.path("web", "public", "data", "games"),
                                 crosswalk_path = if (exists("WEB_DATA_DIR")) file.path(WEB_DATA_DIR, "nfl_team_crosswalk.json") else file.path("web", "public", "data", "nfl_team_crosswalk.json"),
                                 crosswalk = NULL,
                                 fetch_summary = NULL,
                                 target_game_ids = NULL) {
  if (is.null(matchups) || nrow(matchups) == 0L) {
    return(list(written = 0L, skipped_finalized = 0L, skipped_unchanged = 0L,
                skipped_no_event_id = 0L, errors = character(0), files = character(0)))
  }

  cw <- crosswalk
  if (is.null(cw) && !is.null(crosswalk_path) && file.exists(crosswalk_path)) {
    cw <- tryCatch(
      jsonlite::fromJSON(crosswalk_path, simplifyVector = FALSE),
      error = function(e) NULL
    )
  }
  event_map <- load_espn_event_id_map(crosswalk = cw)
  fetcher <- if (is.null(fetch_summary)) fetch_espn_nfl_summary else fetch_summary

  completed_mask <- !is.na(matchups$is_completed) & matchups$is_completed
  done_idx <- which(completed_mask)

  written <- 0L
  skipped_finalized <- 0L
  skipped_unchanged <- 0L
  skipped_no_event_id <- 0L
  errors <- character(0)
  files <- character(0)

  for (i in done_idx) {
    row <- matchups[i, , drop = FALSE]
    gid <- as.character(row$game_id[1L])
    if (!is.null(target_game_ids) && !(gid %in% target_game_ids)) next

    out_file <- file.path(games_dir, sprintf("%s.json", gid))

    # Two-writer rule: never touch a morning-finalized file (no `source` field)
    if (is_morning_finalized_game_detail(out_file)) {
      skipped_finalized <- skipped_finalized + 1L
      next
    }

    espn_id <- event_map[[gid]]
    if (is.null(espn_id) || !nzchar(espn_id)) {
      skipped_no_event_id <- skipped_no_event_id + 1L
      next
    }

    summary <- tryCatch(
      fetcher(espn_id),
      error = function(e) {
        errors <<- c(errors, sprintf("%s (espn=%s): %s", gid, espn_id, conditionMessage(e)))
        NULL
      }
    )
    if (is.null(summary)) next

    env <- tryCatch(
      espn_summary_to_game_detail_envelope(summary, row, crosswalk = cw),
      error = function(e) {
        errors <<- c(errors, sprintf("%s parse error: %s", gid, conditionMessage(e)))
        NULL
      }
    )
    if (is.null(env)) next

    env <- .rgd_carry_forward_pipeline_fields(env, out_file)

    if (.rgd_write_envelope_if_changed(env, out_file)) {
      written <- written + 1L
      files <- c(files, out_file)
    } else {
      skipped_unchanged <- skipped_unchanged + 1L
    }
  }

  list(
    written             = written,
    skipped_finalized   = skipped_finalized,
    skipped_unchanged   = skipped_unchanged,
    skipped_no_event_id = skipped_no_event_id,
    errors              = errors,
    files               = files
  )
}
