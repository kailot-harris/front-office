# ==============================================================================
# tests/test_refresh_game_details.R - Slot B/C game detail refresh tests (#338)
#
# Offline (no network, no cache/, base R + jsonlite only):
#   1. Clean loading of tools/refresh_game_details.R from scratch cwd
#   2. Parity: espn_summary_to_game_detail_inputs() -> build_game_detail_payload()
#      produces identical detail JSON (apart from generated_at) to direct
#      team_box / player_box / pbp -> build_game_detail_payload(), including
#      OT game_flow from tests/fixtures/game_flow_pbp_ot_game.csv
#   3. Fail-safety & reconciliation: fetch/parse errors leave existing files
#      byte-for-byte unchanged; mismatched PBP leaves game_flow = NULL while
#      box_score and efficiency_factors populate; existing completed files and
#      missing files are untouched
#   4. End-to-end refresh_live_results() integration: memoized summary_fetcher
#      calls each game_id at most once across leaders + game_details, preserves
#      explainability untouched, and keeps score/digest/leaders fail-safe
#
# Usage: Rscript tests/test_refresh_game_details.R
# ==============================================================================

suppressPackageStartupMessages({
  library(jsonlite)
})

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") {
    normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  } else {
    normalizePath(base, winslash = "/", mustWork = FALSE)
  }
})

failures <- 0L
checks <- 0L

ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) {
    cat(sprintf("  PASS  %s\n", label))
  } else {
    failures <<- failures + 1L
    cat(sprintf("  FAIL  %s\n", label))
  }
}

section <- function(title) cat(sprintf("\n== %s ==\n", title))

# ------------------------------------------------------------------------------
section("1. Clean load from scratch working directory")
# ------------------------------------------------------------------------------
scratch <- tempfile("rgd_scratch_")
dir.create(scratch, recursive = TRUE)
old_wd <- getwd()
setwd(scratch)
rgd_env <- new.env(parent = globalenv())
gbd_env <- new.env(parent = globalenv())
load_out <- capture.output({
  sys.source(file.path(REPO_ROOT, "tools", "refresh_game_details.R"), envir = rgd_env)
  sys.source(file.path(REPO_ROOT, "build_game_details.R"), envir = gbd_env)
})
setwd(old_wd)
unlink(scratch, recursive = TRUE)

ok("tools/refresh_game_details.R loads cleanly from scratch cwd with zero stdout",
   is.function(rgd_env$espn_summary_to_game_detail_inputs) &&
     is.function(rgd_env$refresh_game_details) &&
     length(load_out) == 0L)

# ------------------------------------------------------------------------------
section("2. Parity: ESPN summary adapter vs direct build_game_detail_payload()")
# ------------------------------------------------------------------------------
# Construct a real-shape game (GS away 110 @ NO home 102, 2026-11-12) in BOTH
# hoopR-style data.frames and ESPN summary JSON format.
tb_direct <- data.frame(
  game_id                           = c("9001", "9001"),
  game_date                         = c("2026-11-12", "2026-11-12"),
  team_id                           = c("9", "3"),
  team_abbreviation                 = c("GS", "NO"),
  team_name                         = c("Warriors", "Pelicans"),
  team_short_display_name           = c("Warriors", "Pelicans"),
  team_home_away                    = c("away", "home"),
  team_score                        = c(110L, 102L),
  team_winner                       = c(TRUE, FALSE),
  field_goals_made                  = c(40L, 36L),
  field_goals_attempted             = c(80L, 85L),
  three_point_field_goals_made      = c(12L, 10L),
  three_point_field_goals_attempted = c(30L, 28L),
  free_throws_made                  = c(18L, 20L),
  free_throws_attempted             = c(22L, 25L),
  offensive_rebounds                = c(10L, 12L),
  defensive_rebounds                = c(32L, 28L),
  total_rebounds                    = c(42L, 40L),
  assists                           = c(25L, 21L),
  steals                            = c(8L, 6L),
  blocks                            = c(5L, 4L),
  turnovers                         = c(11L, 14L),
  team_turnovers                    = c(2L, 1L),
  total_turnovers                   = c(13L, 15L),
  fouls                             = c(18L, 20L),
  points_in_paint                   = c(48L, 42L),
  fast_break_points                 = c(16L, 11L),
  turnover_points                   = c(19L, 13L),
  largest_lead                      = c(14L, 5L),
  stringsAsFactors                  = FALSE
)

mk_pb <- function(tid, abbr, ha, aid, nm, snm, jer, pos, st, dnp, act, ej, rsn,
                  mn, pts, fgm, fga, fg3m, fg3a, ftm, fta, oreb, dreb, reb,
                  ast, stl, blk, tov, pf, pm) {
  data.frame(
    game_id = "9001", game_date = "2026-11-12",
    athlete_id = as.character(aid), athlete_display_name = nm,
    athlete_short_name = snm, athlete_jersey = jer,
    athlete_position_abbreviation = pos,
    team_id = as.character(tid), team_abbreviation = abbr, home_away = ha,
    starter = st, did_not_play = dnp, active = act, ejected = ej, reason = rsn,
    minutes = mn, points = pts,
    field_goals_made = fgm, field_goals_attempted = fga,
    three_point_field_goals_made = fg3m, three_point_field_goals_attempted = fg3a,
    free_throws_made = ftm, free_throws_attempted = fta,
    offensive_rebounds = oreb, defensive_rebounds = dreb, rebounds = reb,
    assists = ast, steals = stl, blocks = blk, turnovers = tov, fouls = pf,
    plus_minus = pm, stringsAsFactors = FALSE
  )
}

pb_direct <- rbind(
  mk_pb("9", "GS", "away", "101", "Alpha Star", "A. Star", "30", "G", TRUE, FALSE, TRUE, FALSE, NA_character_,
        36, 35, 13, 24, 5, 10, 4, 5, 2, 6, 8, 8, 2, 1, 3, 2, "+12"),
  mk_pb("9", "GS", "away", "102", "Beta Guard", "B. Guard", "0", "G", TRUE, FALSE, TRUE, FALSE, "COACH'S DECISION",
        34, 25, 9, 18, 3, 7, 4, 4, 3, 5, 8, 5, 2, 1, 2, 3, "+8"),
  mk_pb("9", "GS", "away", "103", "Gamma Wing", "G. Wing", "22", "F", TRUE, FALSE, TRUE, FALSE, NA_character_,
        35, 18, 7, 14, 2, 6, 2, 3, 2, 8, 10, 4, 1, 1, 2, 4, "+6"),
  mk_pb("9", "GS", "away", "104", "Delta Fwd", "D. Fwd", "23", "F", TRUE, FALSE, TRUE, FALSE, NA_character_,
        35, 12, 4, 10, 1, 4, 3, 4, 1, 5, 6, 3, 1, 1, 2, 3, "+4"),
  mk_pb("9", "GS", "away", "105", "Epsilon Ctr", "E. Ctr", "5", "C", TRUE, FALSE, TRUE, FALSE, NA_character_,
        30, 8, 3, 6, 0, 1, 2, 2, 1, 4, 5, 2, 1, 1, 1, 3, "+2"),
  mk_pb("9", "GS", "away", "106", "Zeta Sixth", "Z. Sixth", "8", "G", FALSE, FALSE, TRUE, FALSE, NA_character_,
        70, 12, 4, 8, 1, 2, 3, 4, 1, 4, 5, 2, 1, 0, 1, 3, "+8"),
  mk_pb("9", "GS", "away", "109", "Aaron Injured", "A. Injured", NA_character_, "C", FALSE, TRUE, FALSE, FALSE, "LEFT KNEE SPRAIN",
        NA_real_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_,
        NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_character_),
  mk_pb("3", "NO", "home", "201", "Home Star A", "H. Star A", "1", "F", TRUE, FALSE, TRUE, FALSE, NA_character_,
        48, 30, 11, 25, 4, 10, 4, 5, 4, 8, 12, 7, 2, 2, 4, 5, "-4"),
  mk_pb("3", "NO", "home", "202", "Home Two", "H. Two", "2", "G", TRUE, FALSE, TRUE, FALSE, NA_character_,
        48, 25, 9, 20, 3, 8, 4, 5, 3, 6, 9, 6, 2, 1, 3, 5, "-6"),
  mk_pb("3", "NO", "home", "203", "Home Three", "H. Three", "3", "G", TRUE, FALSE, TRUE, FALSE, NA_character_,
        48, 20, 7, 18, 2, 5, 4, 5, 2, 6, 8, 4, 1, 1, 3, 4, "-8"),
  mk_pb("3", "NO", "home", "204", "Home Four", "H. Four", "4", "F", TRUE, FALSE, TRUE, FALSE, NA_character_,
        48, 15, 5, 12, 1, 3, 4, 5, 2, 4, 6, 2, 1, 0, 2, 3, "-8"),
  mk_pb("3", "NO", "home", "205", "Home Bench", "H. Bench", "5", "C", FALSE, FALSE, TRUE, FALSE, NA_character_,
        48, 12, 4, 10, 0, 2, 4, 5, 1, 4, 5, 2, 0, 0, 2, 3, "-4")
)

pbp_direct <- data.frame(
  game_id         = rep("9001", 8),
  sequence_number = c(1, 5, 10, 15, 20, 25, 30, 35),
  period_number   = c(1L, 1L, 2L, 2L, 3L, 3L, 4L, 4L),
  clock_minutes   = c(12, 10, 8, 0, 6, 0, 4, 0),
  clock_seconds   = c(0, 30, 15, 45.8, 0, 12.5, 20, 0),
  home_score      = c(0L, 25L, 25L, 52L, 76L, 76L, 95L, 102L),
  away_score      = c(0L, 28L, 30L, 55L, 80L, 84L, 100L, 110L),
  stringsAsFactors = FALSE
)

# Build equivalent ESPN summary JSON object.
espn_keys <- list(
  "minutes", "points",
  "fieldGoalsMade-fieldGoalsAttempted",
  "threePointFieldGoalsMade-threePointFieldGoalsAttempted",
  "freeThrowsMade-freeThrowsAttempted",
  "rebounds", "assists", "turnovers", "steals", "blocks",
  "offensiveRebounds", "defensiveRebounds", "fouls", "plusMinus"
)

to_espn_athletes <- function(df) {
  lapply(seq_len(nrow(df)), function(i) {
    r <- df[i, ]
    stats_list <- if (isTRUE(r$did_not_play)) {
      list()
    } else {
      list(
        as.character(r$minutes),
        as.character(r$points),
        sprintf("%d-%d", r$field_goals_made, r$field_goals_attempted),
        sprintf("%d-%d", r$three_point_field_goals_made, r$three_point_field_goals_attempted),
        sprintf("%d-%d", r$free_throws_made, r$free_throws_attempted),
        as.character(r$rebounds),
        as.character(r$assists),
        as.character(r$turnovers),
        as.character(r$steals),
        as.character(r$blocks),
        as.character(r$offensive_rebounds),
        as.character(r$defensive_rebounds),
        as.character(r$fouls),
        as.character(r$plus_minus)
      )
    }
    list(
      athlete = list(
        id = as.character(r$athlete_id),
        displayName = r$athlete_display_name,
        shortName = r$athlete_short_name,
        jersey = if (is.na(r$athlete_jersey)) NULL else r$athlete_jersey,
        position = list(abbreviation = r$athlete_position_abbreviation)
      ),
      starter = isTRUE(r$starter),
      didNotPlay = isTRUE(r$did_not_play),
      active = isTRUE(r$active),
      ejected = isTRUE(r$ejected),
      reason = if (is.na(r$reason)) NULL else r$reason,
      stats = stats_list
    )
  })
}

to_espn_team <- function(r) {
  list(
    team = list(
      id = as.character(r$team_id),
      abbreviation = r$team_abbreviation,
      name = r$team_name,
      shortDisplayName = r$team_short_display_name
    ),
    statistics = list(
      list(name = "fieldGoalsMade-fieldGoalsAttempted", displayValue = sprintf("%d-%d", r$field_goals_made, r$field_goals_attempted)),
      list(name = "threePointFieldGoalsMade-threePointFieldGoalsAttempted", displayValue = sprintf("%d-%d", r$three_point_field_goals_made, r$three_point_field_goals_attempted)),
      list(name = "freeThrowsMade-freeThrowsAttempted", displayValue = sprintf("%d-%d", r$free_throws_made, r$free_throws_attempted)),
      list(name = "totalRebounds", displayValue = as.character(r$total_rebounds)),
      list(name = "offensiveRebounds", displayValue = as.character(r$offensive_rebounds)),
      list(name = "defensiveRebounds", displayValue = as.character(r$defensive_rebounds)),
      list(name = "assists", displayValue = as.character(r$assists)),
      list(name = "steals", displayValue = as.character(r$steals)),
      list(name = "blocks", displayValue = as.character(r$blocks)),
      list(name = "turnovers", displayValue = as.character(r$turnovers)),
      list(name = "teamTurnovers", displayValue = as.character(r$team_turnovers)),
      list(name = "totalTurnovers", displayValue = as.character(r$total_turnovers)),
      list(name = "fouls", displayValue = as.character(r$fouls)),
      list(name = "pointsInPaint", displayValue = as.character(r$points_in_paint)),
      list(name = "fastBreakPoints", displayValue = as.character(r$fast_break_points)),
      list(name = "turnoverPoints", displayValue = as.character(r$turnover_points)),
      list(name = "largestLead", displayValue = as.character(r$largest_lead))
    )
  )
}

to_espn_plays <- function(df) {
  lapply(seq_len(nrow(df)), function(i) {
    r <- df[i, ]
    sec_str <- if (r$clock_seconds == floor(r$clock_seconds)) {
      sprintf("%02d", as.integer(r$clock_seconds))
    } else {
      sprintf("%04.1f", r$clock_seconds)
    }
    clk <- if (r$clock_minutes == 0 && r$clock_seconds < 60 && (i %% 2L == 0L)) {
      # Also exercise sub-minute displayValue without colon (e.g. "45.8", "0.0").
      sprintf("%.1f", r$clock_seconds)
    } else {
      sprintf("%d:%s", as.integer(r$clock_minutes), sec_str)
    }
    list(
      sequenceNumber = as.character(r$sequence_number),
      period = list(number = as.integer(r$period_number)),
      clock = list(displayValue = clk),
      homeScore = as.integer(r$home_score),
      awayScore = as.integer(r$away_score)
    )
  })
}

summary_9001 <- list(
  header = list(
    competitions = list(list(
      date = "2026-11-12T23:00Z",
      competitors = list(
        list(
          id = "3", homeAway = "home", score = "102", winner = FALSE,
          team = list(id = "3", abbreviation = "NO", name = "Pelicans", shortDisplayName = "Pelicans")
        ),
        list(
          id = "9", homeAway = "away", score = "110", winner = TRUE,
          team = list(id = "9", abbreviation = "GS", name = "Warriors", shortDisplayName = "Warriors")
        )
      )
    ))
  ),
  boxscore = list(
    teams = list(to_espn_team(tb_direct[1, ]), to_espn_team(tb_direct[2, ])),
    players = list(
      list(team = list(id = "9", abbreviation = "GS"),
           statistics = list(list(keys = espn_keys, athletes = to_espn_athletes(pb_direct[pb_direct$team_id == "9", ])))),
      list(team = list(id = "3", abbreviation = "NO"),
           statistics = list(list(keys = espn_keys, athletes = to_espn_athletes(pb_direct[pb_direct$team_id == "3", ]))))
    )
  ),
  plays = to_espn_plays(pbp_direct)
)

inputs_9001 <- rgd_env$espn_summary_to_game_detail_inputs(summary_9001, "9001", game_date = "2026-11-12")
payload_from_direct <- gbd_env$build_game_detail_payload(
  game_id = "9001", team_box_game = tb_direct, player_box_game = pb_direct,
  slate = 4L, slate_label = "Week 4 \u00b7 Nov 10 \u2013 Nov 16",
  game_date = "2026-11-12", is_completed = TRUE,
  season = 2027L, season_label = "2026-2027",
  generated_at = "2026-11-13T01:00:00Z", pbp_game = pbp_direct
)
payload_from_espn <- gbd_env$build_game_detail_payload(
  game_id = "9001", team_box_game = inputs_9001$team_box, player_box_game = inputs_9001$player_box,
  slate = 4L, slate_label = "Week 4 \u00b7 Nov 10 \u2013 Nov 16",
  game_date = "2026-11-12", is_completed = TRUE,
  season = 2027L, season_label = "2026-2027",
  generated_at = "2026-11-13T05:00:00Z", pbp_game = inputs_9001$pbp
)

json_direct <- gbd_env$.strip_generated_at_text(gbd_env$serialize_game_detail_json(payload_from_direct))
json_espn   <- gbd_env$.strip_generated_at_text(gbd_env$serialize_game_detail_json(payload_from_espn))
ok("Parity: ESPN summary adapter -> build_game_detail_payload matches direct pipeline JSON identically (ignoring generated_at)",
   identical(json_direct, json_espn) &&
     isTRUE(payload_from_espn$data$has_box_score) &&
     !is.null(payload_from_espn$data$game_flow) &&
     identical(payload_from_espn$data$away_team$teamAbbr, "GSW") &&
     identical(payload_from_espn$data$home_team$teamAbbr, "NOP"))

# Also verify OT game_flow parity using real fixture tests/fixtures/game_flow_pbp_ot_game.csv.
gf_pbp <- read.csv(file.path(REPO_ROOT, "tests", "fixtures", "game_flow_pbp_ot_game.csv"), stringsAsFactors = FALSE)
summary_ot <- summary_9001
summary_ot$header$competitions[[1]]$competitors[[1]]$score <- "125"
summary_ot$header$competitions[[1]]$competitors[[2]]$score <- "117"
summary_ot$plays <- to_espn_plays(transform(gf_pbp, sequence_number = game_play_number))
inputs_ot <- rgd_env$espn_summary_to_game_detail_inputs(summary_ot, "401909299", game_date = "2026-11-13")
flow_direct <- gbd_env$build_game_flow(gf_pbp, final_home = 125L, final_away = 117L, game_id = "401909299")$flow
flow_espn   <- gbd_env$build_game_flow(inputs_ot$pbp, final_home = 125L, final_away = 117L, game_id = "401909299")$flow
ok("OT game_flow via ESPN plays[] matches direct PBP game_flow identically",
   identical(gbd_env$serialize_game_detail_json(flow_direct), gbd_env$serialize_game_detail_json(flow_espn)))

# ------------------------------------------------------------------------------
section("3. refresh_game_details(): fail-safety, reconciliation, preservation")
# ------------------------------------------------------------------------------
tmp_dir <- tempfile("rgd_unit_")
games_dir <- file.path(tmp_dir, "games")
dir.create(games_dir, recursive = TRUE)

expl_sample <- list(
  projection_basis = "primary_ensemble",
  predicted_margin = -3.5,
  predicted_home_win_prob = 0.3835,
  sigma_game = 11.8,
  margin_waterfall = list(
    list(key = "bottom_up", label = "Bottom-up BPM", points = -1.5, detail = "model snapshot")
  ),
  schedule_context_available = TRUE,
  logged_forecast = NULL,
  entering_baselines = NULL,
  xgboost_shap = NULL
)

write_pending_detail <- function(gid, away_abbr, away_name, home_abbr, home_name,
                                 expl = expl_sample, slate = 4L, slate_label = "Week 4 \u00b7 Nov 10 \u2013 Nov 16",
                                 game_date = "2026-11-12", completed = FALSE) {
  p <- list(
    schema_version = "1.0",
    generated_at = "2026-11-12T12:00:00Z",
    sport = "nba",
    endpoint = "game_detail",
    season = 2027L,
    season_label = "2026-2027",
    data = list(
      game_id = gid,
      slate = slate,
      slate_label = slate_label,
      game_date = game_date,
      weekday = "Thu",
      is_completed = completed,
      has_box_score = FALSE,
      away_team = list(teamAbbr = away_abbr, teamName = away_name, score = NULL, is_winner = NULL),
      home_team = list(teamAbbr = home_abbr, teamName = home_name, score = NULL, is_winner = NULL),
      efficiency_factors = NULL,
      context_splits = NULL,
      box_score = NULL,
      explainability = expl,
      game_flow = NULL
    )
  )
  out_p <- file.path(games_dir, sprintf("%s.json", gid))
  gbd_env$write_game_json_if_changed(p, out_p)
  out_p
}

p_9001 <- write_pending_detail("9001", "GSW", "Golden State", "NOP", "New Orleans")
p_fail <- write_pending_detail("9002", "BOS", "Boston", "NYK", "New York")
p_bad  <- write_pending_detail("9003", "LAL", "Los Angeles", "MIA", "Miami")
p_mism <- write_pending_detail("9004", "GSW", "Warriors", "NOP", "Pelicans")
# Already completed game with box_score -> must NOT be fetched or touched.
p_done <- file.path(games_dir, "9005.json")
gbd_env$write_game_json_if_changed(payload_from_espn, p_done)

bytes_fail_before <- readBin(p_fail, "raw", file.info(p_fail)$size)
bytes_bad_before  <- readBin(p_bad,  "raw", file.info(p_bad)$size)
bytes_done_before <- readBin(p_done, "raw", file.info(p_done)$size)

# Mismatched PBP final for 9004 (last play says 99-110 instead of 102-110).
summary_mism <- summary_9001
summary_mism$plays[[length(summary_mism$plays)]]$homeScore <- 99L

fetched_ids <- character(0)
mock_fetch <- function(gid) {
  fetched_ids <<- c(fetched_ids, gid)
  if (gid == "9001") return(summary_9001)
  if (gid == "9002") return(NULL)
  if (gid == "9003") return(list(boxscore = list()))
  if (gid == "9004") return(summary_mism)
  if (gid == "9005") stop("9005 already has box_score and must not be fetched")
  NULL
}

matchups_df <- data.frame(
  game_id      = c("9001", "9002", "9003", "9004", "9005", "9006", "9007"),
  game_date    = rep("2026-11-12", 7),
  is_completed = c(TRUE, TRUE, TRUE, TRUE, TRUE, TRUE, FALSE),
  stringsAsFactors = FALSE
)

logs <- character(0)
res_batch <- rgd_env$refresh_game_details(
  matchups = matchups_df,
  games_dir = games_dir,
  fetch_summary = mock_fetch,
  now = as.POSIXct("2026-11-13 05:00:00", tz = "UTC"),
  log_fn = function(m) logs <<- c(logs, m)
)

ok("Batch status is partial (2 updated: 9001 & 9004; 2 failed: 9002 & 9003)",
   identical(res_batch$status, "partial") &&
     res_batch$n_updated == 2L &&
     res_batch$n_failed == 2L &&
     setequal(res_batch$updated_ids, c("9001", "9004")) &&
     setequal(res_batch$failed_ids, c("9002", "9003")))

ok("Fetch failure (9002) and parse failure (9003) leave existing JSON byte-for-byte unchanged",
   identical(readBin(p_fail, "raw", file.info(p_fail)$size), bytes_fail_before) &&
     identical(readBin(p_bad, "raw", file.info(p_bad)$size), bytes_bad_before))

ok("Already-complete game (9005) is never fetched and stays byte-for-byte unchanged; missing file (9006) not created",
   !("9005" %in% fetched_ids) &&
     !("9006" %in% fetched_ids) &&
     !("9007" %in% fetched_ids) &&
     !file.exists(file.path(games_dir, "9006.json")) &&
     !file.exists(file.path(games_dir, "9007.json")) &&
     identical(readBin(p_done, "raw", file.info(p_done)$size), bytes_done_before))

updated_9001 <- jsonlite::fromJSON(p_9001, simplifyVector = FALSE)
ok("9001 populated box_score, efficiency_factors, context_splits, game_flow and preserved explainability + team names",
   isTRUE(updated_9001$data$is_completed) &&
     isTRUE(updated_9001$data$has_box_score) &&
     !is.null(updated_9001$data$box_score) &&
     length(updated_9001$data$efficiency_factors) == 8L &&
     length(updated_9001$data$context_splits) == 8L &&
     !is.null(updated_9001$data$game_flow) &&
     identical(updated_9001$data$away_team$teamAbbr, "GSW") &&
     identical(updated_9001$data$away_team$teamName, "Golden State") &&
     identical(updated_9001$data$home_team$teamAbbr, "NOP") &&
     identical(updated_9001$data$home_team$teamName, "New Orleans") &&
     identical(updated_9001$data$away_team$score, 110L) &&
     identical(updated_9001$data$home_team$score, 102L) &&
     identical(updated_9001$data$explainability$predicted_margin, expl_sample$predicted_margin) &&
     identical(updated_9001$data$explainability$margin_waterfall[[1]]$key, "bottom_up"))

updated_9004 <- jsonlite::fromJSON(p_mism, simplifyVector = FALSE)
ok("Mismatched PBP (9004) leaves game_flow = NULL while box_score and efficiency_factors populate",
   isTRUE(updated_9004$data$has_box_score) &&
     !is.null(updated_9004$data$box_score) &&
     !is.null(updated_9004$data$efficiency_factors) &&
     is.null(updated_9004$data$game_flow) &&
     any(grepl("9004", logs, fixed = TRUE)))

# Verify zero betting vocabulary in the generated game detail JSON.
raw_9001 <- paste(readLines(p_9001, warn = FALSE), collapse = "\n")
ok("Refreshed detail JSON contains zero betting terms",
   !grepl("\\b(betting[ _-]odds|odds[ _-]on|american_odds|decimal_odds|fractional_odds|market_odds|implied_probability|wagers?|stakes?|moneyline|parlay|sportsbook|bookmaker|vig|vigorish|spreads?|over_under|over/under|overUnder|bets?|betting|gambling|sharp_book|value_bets)\\b",
          raw_9001, ignore.case = TRUE, perl = TRUE))

unlink(tmp_dir, recursive = TRUE)

# ------------------------------------------------------------------------------
section("4. End-to-end refresh_live_results(): memoization + fail-safe orchestration")
# ------------------------------------------------------------------------------
rlr_env <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "tools", "refresh_live_results.R"), envir = rlr_env)
ple <- new.env(parent = globalenv())
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
suppressMessages(sys.source(file.path(REPO_ROOT, "build_player_leaders.R"), envir = ple))
Sys.unsetenv("NBA_SKIP_STAGE_AUTORUN")

e2e_dir <- tempfile("rgd_e2e_")
e2e_games <- file.path(e2e_dir, "games")
dir.create(e2e_games, recursive = TRUE)

# Real ESPN box fixture (401910036: MEM @ CHA, 117-111) augmented with header + plays.
fx_401910036 <- jsonlite::fromJSON(file.path(REPO_ROOT, "tests", "fixtures", "espn_summary_401910036.json"), simplifyVector = FALSE)
fx_401910036$header <- list(
  competitions = list(list(
    date = "2026-11-23T23:00Z",
    competitors = list(
      list(id = "29", homeAway = "away", score = "117", winner = TRUE,
           team = list(id = "29", abbreviation = "MEM", name = "Grizzlies", shortDisplayName = "Grizzlies")),
      list(id = "30", homeAway = "home", score = "111", winner = FALSE,
           team = list(id = "30", abbreviation = "CHA", name = "Hornets", shortDisplayName = "Hornets"))
    )
  ))
)
fx_401910036$plays <- list(
  list(sequenceNumber = "1", period = list(number = 1L), clock = list(displayValue = "12:00"), homeScore = 0L, awayScore = 0L),
  list(sequenceNumber = "2", period = list(number = 1L), clock = list(displayValue = "10:00"), homeScore = 30L, awayScore = 28L),
  list(sequenceNumber = "3", period = list(number = 2L), clock = list(displayValue = "0:00"), homeScore = 58L, awayScore = 59L),
  list(sequenceNumber = "4", period = list(number = 3L), clock = list(displayValue = "0:00"), homeScore = 85L, awayScore = 88L),
  list(sequenceNumber = "5", period = list(number = 4L), clock = list(displayValue = "0:00"), homeScore = 111L, awayScore = 117L)
)

# Write matchups_slates.json with pending game 401910036 and pending game 8888 (missing detail file).
m_df <- data.frame(
  game_id = c("401910036", "8888"),
  game_date = c("2026-11-23", "2026-11-23"),
  away_team = c("MEM", "BOS"),
  home_team = c("CHA", "NYK"),
  is_completed = c(FALSE, FALSE),
  has_box_score = c(FALSE, FALSE),
  has_game_detail = c(TRUE, FALSE),
  home_score = c(NA_integer_, NA_integer_),
  away_score = c(NA_integer_, NA_integer_),
  actual_margin = c(NA_integer_, NA_integer_),
  actual_winner = c(NA_character_, NA_character_),
  predicted_winner = c("MEM", "BOS"),
  prediction_correct = c(NA, NA),
  slate = c(1L, 1L),
  stringsAsFactors = FALSE
)
slates_payload <- list(
  completed_games = 0L,
  pending_games = 2L,
  matchups = m_df,
  slates = data.frame(slate = 1L, graded_total = 0L, correct_total = 0L, accuracy_pct = NA_real_)
)
mp_path <- file.path(e2e_dir, "matchups_slates.json")
writeLines(jsonlite::toJSON(slates_payload, auto_unbox = TRUE, na = "null", pretty = TRUE), mp_path)

# Empty player_leaders.json.
lp_path <- file.path(e2e_dir, "player_leaders.json")
ple$pl_write_payload(
  ple$pl_build_payload(
    ple$pl_empty_totals(),
    data.frame(team_id = character(0), team = character(0), games = numeric(0), stringsAsFactors = FALSE),
    character(0), list(), list(player_box = "fixture")
  ),
  lp_path
)

# Pending detail file for 401910036 with explainability that must stay untouched.
d_401910036_path <- file.path(e2e_games, "401910036.json")
gbd_env$write_game_json_if_changed(list(
  schema_version = "1.0",
  generated_at = "2026-11-23T12:00:00Z",
  sport = "nba",
  endpoint = "game_detail",
  season = 2027L,
  season_label = "2026-2027",
  data = list(
    game_id = "401910036",
    slate = 5L,
    slate_label = "Week 5",
    game_date = "2026-11-23",
    weekday = "Mon",
    is_completed = FALSE,
    has_box_score = FALSE,
    away_team = list(teamAbbr = "MEM", teamName = "Grizzlies", score = NULL, is_winner = NULL),
    home_team = list(teamAbbr = "CHA", teamName = "Hornets", score = NULL, is_winner = NULL),
    efficiency_factors = NULL,
    context_splits = NULL,
    box_score = NULL,
    explainability = expl_sample,
    game_flow = NULL
  )
), d_401910036_path)

fetch_counts <- list()
counting_summary_fetcher <- function(gid) {
  gid <- as.character(gid)
  fetch_counts[[gid]] <<- (fetch_counts[[gid]] %||% 0L) + 1L
  if (gid == "401910036") return(fx_401910036)
  NULL
}

e2e_res <- rlr_env$refresh_live_results(
  dates = "2026-11-23",
  payload_path = mp_path,
  fetcher = function(dates) data.frame(
    game_id = "401910036", is_final = TRUE,
    home_score = 111L, away_score = 117L, stringsAsFactors = FALSE
  ),
  today = as.Date("2026-11-24"),
  summary_fetcher = counting_summary_fetcher,
  now = as.POSIXct("2026-11-24 02:00:00", tz = "UTC")
)

d_after <- jsonlite::fromJSON(d_401910036_path, simplifyVector = FALSE)
m_after <- jsonlite::fromJSON(mp_path, simplifyVector = FALSE)$matchups
m1 <- m_after[[1]]

ok("Memoization: summary_fetcher called exactly once for 401910036 across leaders + game_details",
   identical(fetch_counts[["401910036"]], 1L))
ok("E2E refresh updates leaders AND game_details while patching scores",
   e2e_res$n_changed == 1L &&
     identical(e2e_res$leaders$status, "updated") &&
     identical(e2e_res$game_details$status, "updated") &&
     identical(e2e_res$game_details$updated_ids, "401910036"))
ok("E2E detail file populated box_score, efficiency_factors, context_splits, game_flow and preserved explainability",
   isTRUE(d_after$data$is_completed) &&
     isTRUE(d_after$data$has_box_score) &&
     !is.null(d_after$data$box_score) &&
     !is.null(d_after$data$efficiency_factors) &&
     !is.null(d_after$data$context_splits) &&
     !is.null(d_after$data$game_flow) &&
     identical(d_after$data$slate, 5L) &&
     identical(d_after$data$slate_label, "Week 5") &&
     identical(d_after$data$explainability$predicted_margin, expl_sample$predicted_margin))
ok("E2E matchups_slates.json reconciles has_box_score=TRUE and has_game_detail=TRUE after box score refresh",
   identical(m1$has_box_score, TRUE) && identical(m1$has_game_detail, TRUE))

# Re-run must be a no-op with 0 summary fetches.
fetch_counts <- list()
e2e_again <- rlr_env$refresh_live_results(
  dates = character(0),
  payload_path = mp_path,
  today = as.Date("2026-11-24"),
  summary_fetcher = function(gid) stop("must not fetch on up-to-date re-run"),
  now = as.POSIXct("2026-11-24 03:00:00", tz = "UTC")
)
ok("Re-run after update is a no-op with zero summary fetches",
   e2e_again$n_changed == 0L &&
     identical(e2e_again$leaders$status, "up_to_date") &&
     identical(e2e_again$game_details$status, "up_to_date") &&
     length(fetch_counts) == 0L)

# Failed game_detail summary fetch does not break score patching.
d_fail_path <- file.path(e2e_games, "8888.json")
gbd_env$write_game_json_if_changed(list(
  schema_version = "1.0",
  generated_at = "2026-11-23T12:00:00Z",
  sport = "nba", endpoint = "game_detail",
  season = 2027L, season_label = "2026-2027",
  data = list(
    game_id = "8888", slate = 5L, slate_label = "Week 5",
    game_date = "2026-11-23", weekday = "Mon",
    is_completed = FALSE, has_box_score = FALSE,
    away_team = list(teamAbbr = "BOS", teamName = "Celtics", score = NULL, is_winner = NULL),
    home_team = list(teamAbbr = "NYK", teamName = "Knicks", score = NULL, is_winner = NULL),
    efficiency_factors = NULL, context_splits = NULL, box_score = NULL,
    explainability = expl_sample, game_flow = NULL
  )
), d_fail_path)
bytes_8888_before <- readBin(d_fail_path, "raw", file.info(d_fail_path)$size)
e2e_fail <- suppressWarnings(rlr_env$refresh_live_results(
  dates = "2026-11-23",
  payload_path = mp_path,
  fetcher = function(dates) data.frame(
    game_id = "8888", is_final = TRUE,
    home_score = 105L, away_score = 109L, stringsAsFactors = FALSE
  ),
  today = as.Date("2026-11-24"),
  summary_fetcher = function(gid) stop("network timeout"),
  now = as.POSIXct("2026-11-24 04:00:00", tz = "UTC")
))
ok("Summary fetch error still patches scores in matchups_slates.json and leaves 8888.json byte-for-byte unchanged",
   e2e_fail$n_changed == 1L &&
     !is.null(e2e_fail$file) &&
     identical(e2e_fail$game_details$status, "failed") &&
     identical(readBin(d_fail_path, "raw", file.info(d_fail_path)$size), bytes_8888_before))

unlink(e2e_dir, recursive = TRUE)

# ------------------------------------------------------------------------------
section("5. Nightly close-out (#372): parity, two-writer rule, morning clear, grading immutability")
# ------------------------------------------------------------------------------
nc_dir <- tempfile("rgd_nightly_372_")
nc_games <- file.path(nc_dir, "games")
dir.create(nc_games, recursive = TRUE)

# (a) Fixture parity: nightly preliminary file equals 09:00 file field for field
# except explainability (NULL) and source ("nightly_preliminary").
nc_matchups <- data.frame(
  game_id        = "9001",
  slate          = 4L,
  slate_label    = "Week 4",
  game_date      = "2026-11-12",
  away_team      = "GSW",
  away_team_name = "Warriors",
  home_team      = "NOP",
  home_team_name = "Pelicans",
  is_completed   = TRUE,
  stringsAsFactors = FALSE
)
nc_now <- as.POSIXct("2026-11-13 04:00:00", tz = "UTC")
nc_gen_at <- format(nc_now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

res_nc <- rgd_env$refresh_game_details(
  matchups       = nc_matchups,
  games_dir      = nc_games,
  fetch_summary  = function(gid) summary_9001,
  now            = nc_now,
  create_missing = TRUE,
  source         = "nightly_preliminary",
  season         = 2027L,
  season_label   = "2026-2027"
)

p_nc_9001 <- file.path(nc_games, "9001.json")
ok("Nightly close-out creates missing games/9001.json with source='nightly_preliminary'",
   identical(res_nc$status, "updated") &&
     identical(res_nc$updated_ids, "9001") &&
     file.exists(p_nc_9001))

nightly_obj <- jsonlite::fromJSON(p_nc_9001, simplifyVector = FALSE)
morning_obj <- gbd_env$build_game_detail_payload(
  game_id         = "9001",
  team_box_game   = tb_direct,
  player_box_game = pb_direct,
  slate           = 4L,
  slate_label     = "Week 4",
  game_date       = "2026-11-12",
  is_completed    = TRUE,
  season          = 2027L,
  season_label    = "2026-2027",
  away_team_meta  = list(teamAbbr = "GSW", teamName = "Warriors"),
  home_team_meta  = list(teamAbbr = "NOP", teamName = "Pelicans"),
  generated_at    = nc_gen_at,
  explainability  = expl_sample,
  pbp_game        = pbp_direct
)
# Round-trip morning_obj through JSON so list/scalar representation matches disk.
p_morning_ref <- file.path(nc_dir, "morning_ref.json")
gbd_env$write_game_json_if_changed(morning_obj, p_morning_ref)
morning_disk <- jsonlite::fromJSON(p_morning_ref, simplifyVector = FALSE)

nightly_cmp <- nightly_obj
nightly_cmp$source <- NULL
morning_cmp <- morning_disk
morning_cmp$data$explainability <- NULL

ok("Nightly preliminary file equals 09:00 file field for field except explainability and source",
   identical(nightly_obj$source, "nightly_preliminary") &&
     is.null(nightly_obj$data$explainability) &&
     is.null(morning_disk$source) &&
     identical(nightly_cmp, morning_cmp))

# (b) Morning run always overwrites preliminary file and clears `source`.
exp_res <- gbd_env$export_game_details(
  team_box               = tb_direct,
  player_box             = pb_direct,
  games                  = nc_matchups,
  out_dir                = nc_games,
  season                 = 2027L,
  season_label           = "2026-2027",
  generated_at           = "2026-11-13T14:00:00Z",
  explainability_by_game = list("9001" = expl_sample),
  pbp                    = pbp_direct,
  log_fn                 = function(m) invisible(NULL)
)
after_morning <- jsonlite::fromJSON(p_nc_9001, simplifyVector = FALSE)
ok("Morning export_game_details() overwrites nightly_preliminary file, clears source, restores explainability",
   exp_res$written == 1L &&
     is.null(after_morning$source) &&
     !is.null(after_morning$data$explainability))

# (c) Two-writer rule: night job never overwrites a morning-finalized file.
morning_bytes <- readBin(p_nc_9001, "raw", file.info(p_nc_9001)$size)
res_nc_rerun <- rgd_env$refresh_game_details(
  matchups       = nc_matchups,
  games_dir      = nc_games,
  fetch_summary  = function(gid) stop("must not fetch morning-finalized game"),
  now            = as.POSIXct("2026-11-13 23:00:00", tz = "UTC"),
  create_missing = TRUE,
  source         = "nightly_preliminary"
)
ok("Two-writer rule: night job never overwrites a morning-finalized file (no source field)",
   identical(res_nc_rerun$status, "up_to_date") &&
     res_nc_rerun$n_updated == 0L &&
     identical(readBin(p_nc_9001, "raw", file.info(p_nc_9001)$size), morning_bytes))

# (d) End-to-end grading immutability + missing games/<id>.json creation via refresh_live_results().
nc_mp_path <- file.path(nc_dir, "matchups_slates.json")
nc_games2 <- file.path(nc_dir, "games_e2e")
dir.create(nc_games2, recursive = TRUE)
nc_mp_before <- list(
  generated_at = "2026-11-23T12:00:00Z",
  season = 2027L,
  season_label = "2026-2027",
  total_games = 1L,
  completed_games = 0L,
  pending_games = 1L,
  games_with_projection = 1L,
  slates = list(list(
    slate = 5L, slate_label = "Week 5: Nov 21 - Nov 27",
    games_total = 1L, graded_total = 0L, correct_total = 0L, accuracy_pct = NULL
  )),
  matchups = list(list(
    game_id = "401910036", slate = 5L, game_date = "2026-11-23", weekday = "Mon",
    away_team = "MEM", away_team_name = "Grizzlies",
    home_team = "CHA", home_team_name = "Hornets",
    is_completed = FALSE, has_box_score = FALSE, has_game_detail = FALSE,
    has_projection = TRUE, projection_basis = "logged_model_margin",
    predicted_winner = "MEM", predicted_margin = -3.4,
    predicted_home_win_prob = 0.391, predicted_away_win_prob = 0.609,
    away_score = NULL, home_score = NULL, actual_winner = NULL, prediction_correct = NULL
  ))
)
writeLines(jsonlite::toJSON(nc_mp_before, auto_unbox = TRUE, null = "null", pretty = TRUE), nc_mp_path)

nc_e2e <- rlr_env$refresh_live_results(
  dates = "2026-11-23",
  payload_path = nc_mp_path,
  games_dir = nc_games2,
  fetcher = function(dates) data.frame(
    game_id = "401910036", is_final = TRUE,
    home_score = 111L, away_score = 117L, stringsAsFactors = FALSE
  ),
  today = as.Date("2026-11-24"),
  summary_fetcher = function(gid) fx_401910036,
  now = as.POSIXct("2026-11-24 03:35:00", tz = "UTC")
)
nc_mp_after <- jsonlite::fromJSON(nc_mp_path, simplifyVector = FALSE)
row_after <- nc_mp_after$matchups[[1L]]
p_new_game <- file.path(nc_games2, "401910036.json")
new_game_obj <- jsonlite::fromJSON(p_new_game, simplifyVector = FALSE)

ok("End-to-end nightly close-out grades pick, creates preliminary games/<id>.json, sets flags, and never alters predictions",
   nc_e2e$n_changed == 1L &&
     file.exists(p_new_game) &&
     identical(new_game_obj$source, "nightly_preliminary") &&
     identical(new_game_obj$data$slate_label, "Week 5: Nov 21 - Nov 27") &&
     isTRUE(row_after$is_completed) &&
     isTRUE(row_after$has_box_score) &&
     isTRUE(row_after$has_game_detail) &&
     identical(row_after$actual_winner, "MEM") &&
     isTRUE(row_after$prediction_correct) &&
     identical(row_after$predicted_winner, "MEM") &&
     identical(row_after$predicted_margin, -3.4) &&
     identical(row_after$predicted_home_win_prob, 0.391) &&
     identical(row_after$predicted_away_win_prob, 0.609) &&
     isTRUE(row_after$has_projection) &&
     identical(row_after$projection_basis, "logged_model_margin"))

# (e) #147 single home for attribution: creating a missing detail file folds
# explainability/<id>.json into data.explainability and removes the standalone file.
fe_root <- file.path(nc_dir, "fold")
fe_games <- file.path(fe_root, "games")
fe_expl <- file.path(fe_root, "explainability")
dir.create(fe_games, recursive = TRUE)
dir.create(fe_expl, recursive = TRUE)
fe_write_expl <- function(path, gid) {
  writeLines(jsonlite::toJSON(list(schema_version = "1.0", game_id = gid,
                                   generated_at = "2026-11-12T14:00:00Z", data = expl_sample),
                              auto_unbox = TRUE, null = "null", pretty = TRUE, digits = NA), path)
}
fe_expl_path <- file.path(fe_expl, "9001.json")
fe_write_expl(fe_expl_path, "9001")
expl_on_disk <- jsonlite::fromJSON(fe_expl_path, simplifyVector = FALSE)$data
res_fe <- rgd_env$refresh_game_details(
  matchups       = nc_matchups,
  games_dir      = fe_games,
  fetch_summary  = function(gid) summary_9001,
  now            = nc_now,
  create_missing = TRUE,
  source         = "nightly_preliminary",
  season         = 2027L,
  season_label   = "2026-2027"
)
fe_obj <- jsonlite::fromJSON(file.path(fe_games, "9001.json"), simplifyVector = FALSE)
ok("Creating a missing detail folds explainability/<id>.json into data.explainability and removes the file (#147)",
   identical(res_fe$updated_ids, "9001") &&
     identical(res_fe$explainability_removed_ids, "9001") &&
     !file.exists(fe_expl_path) &&
     identical(fe_obj$data$explainability, expl_on_disk) &&
     identical(fe_obj$source, "nightly_preliminary"))

# (f) End to end: refresh_live_results() clears has_explainability for the game.
fe_mp_path <- file.path(fe_root, "matchups_slates.json")
fe_mp <- nc_mp_before
fe_mp$matchups[[1L]]$has_explainability <- TRUE
writeLines(jsonlite::toJSON(fe_mp, auto_unbox = TRUE, null = "null", pretty = TRUE), fe_mp_path)
fe_expl_path2 <- file.path(fe_expl, "401910036.json")
fe_write_expl(fe_expl_path2, "401910036")
fe_e2e <- rlr_env$refresh_live_results(
  dates = "2026-11-23",
  payload_path = fe_mp_path,
  games_dir = fe_games,
  fetcher = function(dates) data.frame(
    game_id = "401910036", is_final = TRUE,
    home_score = 111L, away_score = 117L, stringsAsFactors = FALSE
  ),
  today = as.Date("2026-11-24"),
  summary_fetcher = function(gid) fx_401910036,
  now = as.POSIXct("2026-11-24 03:35:00", tz = "UTC")
)
fe_row <- jsonlite::fromJSON(fe_mp_path, simplifyVector = FALSE)$matchups[[1L]]
fe_game <- jsonlite::fromJSON(file.path(fe_games, "401910036.json"), simplifyVector = FALSE)
ok("End-to-end nightly close-out moves attribution into games/<id>.json and clears has_explainability (#147)",
   isTRUE(fe_row$has_game_detail) &&
     identical(fe_row$has_explainability, FALSE) &&
     !file.exists(fe_expl_path2) &&
     !is.null(fe_game$data$explainability))

unlink(nc_dir, recursive = TRUE)

cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
