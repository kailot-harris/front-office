# ==============================================================================
# tests/test_build_game_details.R
#
# Unit, contract, idempotency, and empirical cache tests for build_game_details.R
# and config.R (Tier 1a -- Matchup Game Detail v3 Phase 1).
#
# Works standalone on synthetic fixtures even when cache/ is absent, and also
# validates empirical invariants against cache/matchups_team_box_2027.rds and
# cache/nba_player_box_2027.rds when present. Writes only to tempdir().
#
# Usage: Rscript --vanilla tests/test_build_game_details.R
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
checks   <- 0L

ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) {
    cat(sprintf("  PASS  %s\n", label))
  } else {
    failures <<- failures + 1L
    cat(sprintf("  FAIL  %s\n", label))
  }
}

near_eq <- function(a, b, tol = 1e-6) {
  !is.null(a) && !is.null(b) && is.numeric(a) && is.numeric(b) &&
    length(a) == 1L && length(b) == 1L && abs(a - b) <= tol
}

section <- function(title) cat(sprintf("\n== %s ==\n", title))
canon <- function(x) normalizePath(x, winslash = "/", mustWork = FALSE)

# ------------------------------------------------------------------------------
section("1. Sourcing config.R and build_game_details.R from scratch cwd")
# ------------------------------------------------------------------------------

cfg_env <- new.env(parent = globalenv())
source(file.path(REPO_ROOT, "config.R"), local = cfg_env)

ok("config.R defines CACHE_MATCHUPS_PLAYER_BOX function",
   is.function(cfg_env$CACHE_MATCHUPS_PLAYER_BOX))
ok("CACHE_MATCHUPS_PLAYER_BOX(2027) matches nba_player_box_2027.rds",
   grepl("nba_player_box_2027[.]rds$", cfg_env$CACHE_MATCHUPS_PLAYER_BOX(2027)) &&
     identical(canon(cfg_env$CACHE_MATCHUPS_PLAYER_BOX(2027)),
               canon(file.path(cfg_env$CACHE_DIR, "nba_player_box_2027.rds"))))
ok("config.R defines WEB_GAMES_DIR as <WEB_DATA_DIR>/games",
   identical(canon(cfg_env$WEB_GAMES_DIR),
             canon(file.path(cfg_env$WEB_DATA_DIR, "games"))))

mod_env <- new.env(parent = globalenv())
wd_before <- canon(getwd())
scratch_dir <- file.path(tempdir(), "gbd_source_scratch")
if (dir.exists(scratch_dir)) unlink(scratch_dir, recursive = TRUE)
dir.create(scratch_dir, recursive = TRUE)

setwd(scratch_dir)
load_out <- capture.output({
  source(file.path(REPO_ROOT, "build_game_details.R"), local = mod_env)
})
wd_after <- canon(getwd())
setwd(wd_before)

ok("build_game_details.R loads cleanly from scratch directory",
   is.function(mod_env$build_game_detail_payload) &&
     is.function(mod_env$export_game_details) &&
     is.function(mod_env$write_game_json_if_changed) &&
     is.function(mod_env$.game_detail_changed_paths))
ok("build_game_details.R produces zero stdout side effects on source()",
   length(load_out) == 0L)
ok("build_game_details.R leaves working directory untouched",
   identical(wd_after, canon(scratch_dir)))
ok("build_game_details.R creates no files in scratch directory on source()",
   length(list.files(scratch_dir, all.files = TRUE, no.. = TRUE)) == 0L)
unlink(scratch_dir, recursive = TRUE)

# Bind module helpers for testing.
attach_env <- mod_env

# ------------------------------------------------------------------------------
section("2. Abbreviation normalization and character numeric parsing")
# ------------------------------------------------------------------------------

raw_abbrs <- c("GS", "SA", "NY", "UTAH", "NO", "WSH", "BOS", "LAL")
exp_abbrs <- c("GSW", "SAS", "NYK", "UTA", "NOP", "WAS", "BOS", "LAL")
ok("canonical_nba_abbr normalizes all 6 ESPN variants",
   identical(mod_env$canonical_nba_abbr(raw_abbrs), exp_abbrs))

parsed_pm <- mod_env$parse_num_or_na(c("62", "-14", "+7", "", NA))
ok("parse_num_or_na parses signed strings and turns blanks/NA to NA",
   identical(parsed_pm[1:3], c(62, -14, 7)) && all(is.na(parsed_pm[4:5])))

# ------------------------------------------------------------------------------
section("3. Synthetic fixtures: formulas, classification, tie-breakers, nulls")
# ------------------------------------------------------------------------------

make_team_row <- function(game_id, game_date, team_id, abbr, name, home_away,
                          score, winner, fgm, fga, fg3m, fg3a, ftm, fta,
                          oreb, dreb, reb, ast, stl, blk, tov, team_tov,
                          total_tov, pf, pip, fbp, top, lead) {
  data.frame(
    game_id                           = as.integer(game_id),
    game_date                         = as.Date(game_date),
    team_id                           = as.integer(team_id),
    team_abbreviation                 = as.character(abbr),
    team_name                         = as.character(name),
    team_short_display_name           = as.character(name),
    team_home_away                    = as.character(home_away),
    team_score                        = as.integer(score),
    team_winner                       = as.logical(winner),
    field_goals_made                  = as.integer(fgm),
    field_goals_attempted             = as.integer(fga),
    three_point_field_goals_made      = as.integer(fg3m),
    three_point_field_goals_attempted = as.integer(fg3a),
    free_throws_made                  = as.integer(ftm),
    free_throws_attempted             = as.integer(fta),
    offensive_rebounds                = as.integer(oreb),
    defensive_rebounds                = as.integer(dreb),
    total_rebounds                    = as.integer(reb),
    assists                           = as.integer(ast),
    steals                            = as.integer(stl),
    blocks                            = as.integer(blk),
    turnovers                         = as.integer(tov),
    team_turnovers                    = as.integer(team_tov),
    total_turnovers                   = as.integer(total_tov),
    fouls                             = as.integer(pf),
    points_in_paint                   = as.character(pip),
    fast_break_points                 = as.character(fbp),
    turnover_points                   = as.character(top),
    largest_lead                      = as.character(lead),
    stringsAsFactors                  = FALSE
  )
}

make_player_row <- function(game_id, game_date, team_id, abbr, home_away,
                            athlete_id, name, short_name, jersey = "1",
                            pos = "G", starter = TRUE, dnp = FALSE,
                            reason = NA_character_, minutes = 24,
                            pts = 0, fgm = 0, fga = 0, fg3m = 0, fg3a = 0,
                            ftm = 0, fta = 0, oreb = 0, dreb = 0, reb = 0,
                            ast = 0, stl = 0, blk = 0, tov = 0, pf = 0,
                            plus_minus = "0") {
  data.frame(
    game_id                           = as.integer(game_id),
    game_date                         = as.Date(game_date),
    athlete_id                        = as.integer(athlete_id),
    athlete_display_name              = as.character(name),
    athlete_short_name                = as.character(short_name),
    athlete_jersey                    = as.character(jersey),
    athlete_position_abbreviation     = as.character(pos),
    team_id                           = as.integer(team_id),
    team_abbreviation                 = as.character(abbr),
    home_away                         = as.character(home_away),
    starter                           = as.logical(starter),
    did_not_play                      = as.logical(dnp),
    reason                            = as.character(reason),
    minutes                           = as.numeric(minutes),
    points                            = as.integer(pts),
    field_goals_made                  = as.integer(fgm),
    field_goals_attempted             = as.integer(fga),
    three_point_field_goals_made      = as.integer(fg3m),
    three_point_field_goals_attempted = as.integer(fg3a),
    free_throws_made                  = as.integer(ftm),
    free_throws_attempted             = as.integer(fta),
    offensive_rebounds                = as.integer(oreb),
    defensive_rebounds                = as.integer(dreb),
    rebounds                          = as.integer(reb),
    assists                           = as.integer(ast),
    steals                            = as.integer(stl),
    blocks                            = as.integer(blk),
    turnovers                         = as.integer(tov),
    fouls                             = as.integer(pf),
    plus_minus                        = as.character(plus_minus),
    stringsAsFactors                  = FALSE
  )
}

# Game 9001: GS (away, 110) @ NO (home, 102) on 2026-11-12
# Away (GS): FGM=40, FGA=80, FG3M=12, FG3A=30, FTM=18, FTA=22, OREB=10, DREB=32, REB=42,
#            AST=25, STL=8, BLK=5, TOV=11, team_tov=2, total_tov=13, PF=18
# Home (NO): FGM=36, FGA=85, FG3M=10, FG3A=28, FTM=20, FTA=25, OREB=12, DREB=28, REB=40,
#            AST=21, STL=6, BLK=4, TOV=14, team_tov=1, total_tov=15, PF=20
tb_9001 <- rbind(
  make_team_row(9001, "2026-11-12", 9, "GS", "Warriors", "away", 110, TRUE,
                40, 80, 12, 30, 18, 22, 10, 32, 42, 25, 8, 5, 11, 2, 13, 18,
                "48", "16", "19", "14"),
  make_team_row(9001, "2026-11-12", 3, "NO", "Pelicans", "home", 102, FALSE,
                36, 85, 10, 28, 20, 25, 12, 28, 40, 21, 6, 4, 14, 1, 15, 20,
                "42", "11", "13", "5")
)

# Away players sum to exact team totals (except team_tov=2, so player tov sums to 11):
# - Starter 1 (Alpha): 36m, 35 pts, 13/24 FG, 5/10 3PT, 4/5 FT, 2 OR, 6 DR, 8 REB, 8 AST, 2 STL, 1 BLK, 3 TOV, 2 PF
#   GmSc = 35 + 0.4*13 - 0.7*24 - 0.4*(5-4) + 0.7*2 + 0.3*6 + 2 + 0.7*8 + 0.7*1 - 0.4*2 - 3 = 30.7
# - Starter 2 (Beta, reason="COACH'S DECISION" but did_not_play=FALSE!): 34m, 25 pts, 9/18 FG, 3/7 3PT, 4/4 FT,
#   3 OR, 5 DR, 8 REB, 5 AST, 2 STL, 1 BLK, 2 TOV, 3 PF -> GmSc = 22.6
# - Starter 3 (Gamma): 100m? Wait keep total minutes = 240: 36 + 34 + 35 + 35 + 30 + 30 + 40 + 0 = 240
#   Starter 3 (Gamma): 35m, 18 pts, 7/14 FG, 2/6 3PT, 2/3 FT, 2 OR, 8 DR, 10 REB, 4 AST, 1 STL, 1 BLK, 2 TOV, 4 PF
# - Starter 4 (Delta): 35m, 12 pts, 4/10 FG, 1/4 3PT, 3/4 FT, 1 OR, 5 DR, 6 REB, 3 AST, 1 STL, 1 BLK, 2 TOV, 3 PF
# - Starter 5 (Epsilon): 30m, 8 pts, 3/6 FG, 0/1 3PT, 2/2 FT, 1 OR, 4 DR, 5 REB, 2 AST, 1 STL, 1 BLK, 1 TOV, 3 PF
# - Bench 1 (Zeta, starter=FALSE): 40m, 12 pts, 4/8 FG, 1/2 3PT, 3/4 FT, 1 OR, 4 DR, 5 REB, 2 AST, 1 STL, 0 BLK, 1 TOV, 3 PF
# - Bench 2 (Sub-minute active: min=0, ast=1, everything else 0): MUST stay active, excluded from top_performers
# - Bench 3 (Zero-minute zero-stat: dnp=FALSE, min=0, all stats=0): MUST go to away_inactive
# - DNP 1 (Aaron Injured: dnp=TRUE, min=NA, reason="LEFT KNEE SPRAIN"): MUST go to away_inactive
pb_9001 <- rbind(
  make_player_row(9001, "2026-11-12", 9, "GS", "away", 101, "Alpha Star", "A. Star", "30", "G", TRUE, FALSE, NA_character_,
                  36, 35, 13, 24, 5, 10, 4, 5, 2, 6, 8, 8, 2, 1, 3, 2, "+12"),
  make_player_row(9001, "2026-11-12", 9, "GS", "away", 102, "Beta Guard", "B. Guard", "0", "G", TRUE, FALSE, "COACH'S DECISION",
                  34, 25, 9, 18, 3, 7, 4, 4, 3, 5, 8, 5, 2, 1, 2, 3, "+8"),
  make_player_row(9001, "2026-11-12", 9, "GS", "away", 103, "Gamma Wing", "G. Wing", "22", "F", TRUE, FALSE, NA_character_,
                  35, 18, 7, 14, 2, 6, 2, 3, 2, 8, 10, 4, 1, 1, 2, 4, "+6"),
  make_player_row(9001, "2026-11-12", 9, "GS", "away", 104, "Delta Fwd", "D. Fwd", "23", "F", TRUE, FALSE, NA_character_,
                  35, 12, 4, 10, 1, 4, 3, 4, 1, 5, 6, 3, 1, 1, 2, 3, "+4"),
  make_player_row(9001, "2026-11-12", 9, "GS", "away", 105, "Epsilon Ctr", "E. Ctr", "5", "C", TRUE, FALSE, NA_character_,
                  30, 8, 3, 6, 0, 1, 2, 2, 1, 4, 5, 2, 1, 1, 1, 3, "+2"),
  make_player_row(9001, "2026-11-12", 9, "GS", "away", 106, "Zeta Sixth", "Z. Sixth", "8", "G", FALSE, FALSE, NA_character_,
                  70, 12, 4, 8, 1, 2, 3, 4, 1, 4, 5, 2, 1, 0, 1, 3, "+8"),
  make_player_row(9001, "2026-11-12", 9, "GS", "away", 107, "Sub Minute", "S. Minute", "99", "G", FALSE, FALSE, "COACH'S DECISION",
                  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, "0"),
  make_player_row(9001, "2026-11-12", 9, "GS", "away", 108, "Zero Stat", "Z. Stat", "98", "F", FALSE, FALSE, "COACH'S DECISION",
                  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, "0"),
  make_player_row(9001, "2026-11-12", 9, "GS", "away", 109, "Aaron Injured", "A. Injured", NA_character_, "C", FALSE, TRUE, "LEFT KNEE SPRAIN",
                  NA_real_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_,
                  NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_integer_, NA_character_),

  # Home (NO) players: sum exactly to home team totals (102 pts, 36/85 FG, 10/28 3PT, 20/25 FT, 12/28/40 REB, 21 AST, 6 STL, 4 BLK, 14 TOV, 20 PF)
  # Include tie-breaker test:
  # - Home Star A (22.7 GmSc, 25 pts, 36m) vs Away Beta Guard (22.7 GmSc, 25 pts, 34m): Home Star A wins on minutes (36 > 34)!
  # - Home Bench A (15 pts, starter=FALSE) + Home Bench B (8 pts, starter=FALSE) -> bench_points = 23
  make_player_row(9001, "2026-11-12", 3, "NO", "home", 201, "Home Star A", "H. Star A", "1", "F", TRUE, FALSE, NA_character_,
                  36, 25, 9, 18, 3, 7, 4, 4, 3, 5, 8, 5, 2, 1, 2, 3, "-4"),
  make_player_row(9001, "2026-11-12", 3, "NO", "home", 202, "Home Two", "H. Two", "2", "G", TRUE, FALSE, NA_character_,
                  48, 22, 8, 20, 2, 6, 4, 5, 2, 6, 8, 6, 1, 1, 3, 4, "-6"),
  make_player_row(9001, "2026-11-12", 3, "NO", "home", 203, "Home Three", "H. Three", "3", "G", TRUE, FALSE, NA_character_,
                  44, 18, 6, 15, 2, 5, 4, 5, 2, 5, 7, 4, 1, 1, 3, 4, "-8"),
  make_player_row(9001, "2026-11-12", 3, "NO", "home", 204, "Home Four", "H. Four", "4", "F", TRUE, FALSE, NA_character_,
                  40, 14, 5, 12, 1, 4, 3, 4, 2, 4, 6, 2, 1, 0, 2, 3, "-8"),
  make_player_row(9001, "2026-11-12", 3, "NO", "home", 205, "Home Five", "H. Five", "5", "C", TRUE, FALSE, NA_character_,
                  32, 0, 0, 4, 0, 2, 0, 0, 1, 4, 5, 1, 0, 1, 2, 2, "-8"),
  make_player_row(9001, "2026-11-12", 3, "NO", "home", 206, "Home Bench A", "H. Bench A", "6", "G", FALSE, FALSE, NA_character_,
                  24, 15, 5, 10, 2, 4, 3, 4, 1, 2, 3, 2, 1, 0, 1, 2, "-4"),
  make_player_row(9001, "2026-11-12", 3, "NO", "home", 207, "Home Bench B", "H. Bench B", "7", "F", FALSE, FALSE, NA_character_,
                  16, 8, 3, 6, 0, 0, 2, 3, 1, 2, 3, 1, 0, 0, 1, 2, "-2")
)

payload_9001 <- mod_env$build_game_detail_payload(
  game_id         = "9001",
  team_box_game   = tb_9001,
  player_box_game = pb_9001,
  slate           = 4L,
  slate_label     = "Week 4 \u00b7 Nov 10 \u2013 Nov 16",
  game_date       = "2026-11-12",
  is_completed    = TRUE,
  season          = 2027L,
  season_label    = "2026-2027",
  generated_at    = "2026-11-15T12:00:00Z"
)

d <- payload_9001$data
ok("Envelope metadata fields match v3 section 3",
   identical(payload_9001$schema_version, "1.0") &&
     identical(payload_9001$sport, "nba") &&
     identical(payload_9001$endpoint, "game_detail") &&
     identical(payload_9001$season, 2027L) &&
     identical(payload_9001$season_label, "2026-2027") &&
     is.null(d$explainability) &&
     is.null(d$game_flow))

ok("Team abbreviations normalized GS->GSW and NO->NOP",
   identical(d$away_team$teamAbbr, "GSW") &&
     identical(d$home_team$teamAbbr, "NOP") &&
     identical(d$away_team$score, 110L) &&
     identical(d$home_team$score, 102L) &&
     isTRUE(d$away_team$is_winner) &&
     identical(d$home_team$is_winner, FALSE))

# Hand-calculated Dean Oliver possessions & efficiency factors for 9001:
# poss_h = 85 + 0.44*25 - 1.07 * (12 / (12 + 32)) * (85 - 36) + 15 = 85 + 11 - 1.07*(12/44)*49 + 15 = 96.700909...
# poss_a = 80 + 0.44*22 - 1.07 * (10 / (10 + 28)) * (80 - 40) + 13 = 80 + 9.68 - 1.07*(10/38)*40 + 13 = 91.416842...
exp_poss_h <- 85 + 0.44 * 25 - 1.07 * (12 / 44) * (85 - 36) + 15
exp_poss_a <- 80 + 0.44 * 22 - 1.07 * (10 / 38) * (80 - 40) + 13
exp_poss   <- 0.5 * (exp_poss_h + exp_poss_a)
exp_away_efg  <- round(100 * (40 + 0.5 * 12) / 80, 1)
exp_away_ts   <- round(100 * 110 / (2 * (80 + 0.44 * 22)), 1)
exp_away_tov  <- round(100 * 13 / (80 + 0.44 * 22 + 13), 1)
exp_away_oreb <- round(100 * 10 / (10 + 28), 1)
exp_away_ftar <- round(100 * 22 / 80, 1)
exp_away_ortg <- round(100 * 110 / exp_poss, 1)
exp_home_ortg <- round(100 * 102 / exp_poss, 1)
exp_pace      <- round(48 * exp_poss / 48, 1)

ef_by_key <- setNames(d$efficiency_factors, vapply(d$efficiency_factors, `[[`, character(1), "key"))
ok("efficiency_factors has all 8 keys in spec order",
   identical(names(ef_by_key), c("efg_pct", "ts_pct", "tov_pct", "oreb_pct", "fta_rate", "ortg", "drtg", "pace")))
ok("efg_pct matches exact formula", near_eq(ef_by_key$efg_pct$away_value, exp_away_efg))
ok("ts_pct matches exact formula", near_eq(ef_by_key$ts_pct$away_value, exp_away_ts))
ok("tov_pct uses total_turnovers", near_eq(ef_by_key$tov_pct$away_value, exp_away_tov))
ok("oreb_pct matches exact formula", near_eq(ef_by_key$oreb_pct$away_value, exp_away_oreb))
ok("fta_rate matches exact formula, label, and unit",
   near_eq(ef_by_key$fta_rate$away_value, exp_away_ftar) &&
     identical(ef_by_key$fta_rate$unit, "per100fga") &&
     grepl("attempts per 100 field-goal attempts", ef_by_key$fta_rate$label, fixed = TRUE))
ok("ortg, drtg, pace match Dean Oliver possessions and drtg == opp$ortg",
   near_eq(d$box_score$away_totals$possessions_est, round(exp_poss, 1)) &&
     near_eq(ef_by_key$ortg$away_value, exp_away_ortg) &&
     near_eq(ef_by_key$ortg$home_value, exp_home_ortg) &&
     identical(ef_by_key$drtg$away_value, ef_by_key$ortg$home_value) &&
     identical(ef_by_key$drtg$home_value, ef_by_key$ortg$away_value) &&
     near_eq(ef_by_key$pace$away_value, exp_pace) &&
     identical(ef_by_key$tov_pct$higher_is_better, FALSE) &&
     identical(ef_by_key$drtg$higher_is_better, FALSE) &&
     is.null(ef_by_key$pace$higher_is_better))

cs_by_key <- setNames(d$context_splits, vapply(d$context_splits, `[[`, character(1), "key"))
ok("context_splits has all 8 keys and bench_points sums active non-starters",
   identical(names(cs_by_key), c("points_in_paint", "fast_break_points", "turnover_points",
                                 "bench_points", "largest_lead", "assists", "steals", "blocks")) &&
     identical(cs_by_key$points_in_paint$away_value, 48L) &&
     identical(cs_by_key$bench_points$away_value, 12L) &&
     identical(cs_by_key$bench_points$home_value, 23L))

# Player classification & sorting checks:
away_pids <- vapply(d$box_score$away_players, `[[`, character(1), "playerId")
away_inact_names <- vapply(d$box_score$away_inactive, `[[`, character(1), "playerName")
ok("Active players keep Beta (reason='COACH'S DECISION') and Sub Minute (0 min + 1 ast)",
   all(c("102", "107") %in% away_pids) &&
     identical(away_pids, c("101", "103", "104", "102", "105", "106", "107")))
ok("Inactive players route Zero Stat and Aaron Injured sorted by playerName ASC",
   identical(away_inact_names, c("Aaron Injured", "Zero Stat")) &&
     identical(d$box_score$away_inactive[[1]]$reason, "LEFT KNEE SPRAIN") &&
     is.null(d$box_score$away_players[[1]]$jersey) == FALSE &&
     identical(d$box_score$away_players[[4]]$jersey, "0"))

# Active player sums match team totals on all 12 non-rebound + 3 rebound stats:
sum_field <- function(players, fld) sum(vapply(players, `[[`, integer(1), fld))
ok("Away active player sums equal team totals for all 12 non-rebound counting stats",
   sum_field(d$box_score$away_players, "points") == d$box_score$away_totals$points &&
     sum_field(d$box_score$away_players, "fgm") == d$box_score$away_totals$fgm &&
     sum_field(d$box_score$away_players, "fga") == d$box_score$away_totals$fga &&
     sum_field(d$box_score$away_players, "fg3m") == d$box_score$away_totals$fg3m &&
     sum_field(d$box_score$away_players, "fg3a") == d$box_score$away_totals$fg3a &&
     sum_field(d$box_score$away_players, "ftm") == d$box_score$away_totals$ftm &&
     sum_field(d$box_score$away_players, "fta") == d$box_score$away_totals$fta &&
     sum_field(d$box_score$away_players, "ast") == d$box_score$away_totals$ast &&
     sum_field(d$box_score$away_players, "stl") == d$box_score$away_totals$stl &&
     sum_field(d$box_score$away_players, "blk") == d$box_score$away_totals$blk &&
     sum_field(d$box_score$away_players, "tov") == d$box_score$away_totals$tov &&
     sum_field(d$box_score$away_players, "pf") == d$box_score$away_totals$pf &&
     d$box_score$away_totals$team_tov == 2L &&
     d$box_score$away_totals$total_tov == 13L)

# Hollinger Game Score & top_performers tie-breaker check:
alpha_gmsc <- d$box_score$away_players[[1]]$game_score
ok("Hollinger Game Score matches exact formula for Alpha Star (30.7)",
   near_eq(alpha_gmsc, 30.7))
tp_ids <- vapply(d$box_score$top_performers, `[[`, character(1), "playerId")
ok("top_performers returns top 3 with minutes > 0 and breaks ties by minutes DESC",
   identical(tp_ids, c("101", "201", "102")) && !("107" %in% tp_ids))

# Tie-breaker check on points DESC and playerName ASC when game_score ties:
tp_cands <- list(
  list(teamAbbr = "GSW", playerId = "1", playerName = "Zed",   points = 20L, reb = 5L, ast = 5L, minutes = 30, game_score = 20.0),
  list(teamAbbr = "GSW", playerId = "2", playerName = "Bob",   points = 20L, reb = 5L, ast = 5L, minutes = 30, game_score = 20.0),
  list(teamAbbr = "NOP", playerId = "3", playerName = "Aaron", points = 24L, reb = 2L, ast = 2L, minutes = 28, game_score = 20.0),
  list(teamAbbr = "NOP", playerId = "4", playerName = "Carl",  points = 18L, reb = 8L, ast = 8L, minutes = 35, game_score = 20.0)
)
tp_sorted <- mod_env$.select_top_performers(tp_cands, n = 3L)
ok("top_performers breaks equal game_score by points DESC, minutes DESC, playerName ASC",
   identical(vapply(tp_sorted, `[[`, character(1), "playerId"), c("3", "2", "1")))

# ------------------------------------------------------------------------------
# 3b. Team totals that contradict the player rows are reconciled to the player sums (#181)
# ------------------------------------------------------------------------------
# Game 401910000 (2026-11-17): the source's NOP team row said 97 FGA while its own player
# rows summed to 98. Fixture: 9001 with the home team row revised to FGA 86 (players: 85)
# and TOV 15 / team_tov 1 / total_tov 16 (players: 14), player rows untouched.
tb_bad <- tb_9001
h_row <- tb_bad$team_home_away == "home"
tb_bad$field_goals_attempted[h_row] <- 86L
tb_bad$turnovers[h_row] <- 15L
tb_bad$total_turnovers[h_row] <- 16L

recon_log <- character(0)
payload_bad <- mod_env$build_game_detail_payload(
  game_id = "9001", team_box_game = tb_bad, player_box_game = pb_9001,
  slate = 4L, slate_label = "Week 4 · Nov 10 – Nov 16", game_date = "2026-11-12",
  is_completed = TRUE, season = 2027L, season_label = "2026-2027",
  generated_at = "2026-11-15T12:00:00Z",
  log_fn = function(msg) recon_log <<- c(recon_log, msg)
)
hb <- payload_bad$data$box_score
ok("Reconciled home fga/tov equal the player sums (85, 14) and total_tov keeps tov + team_tov (15)",
   identical(hb$home_totals$fga, 85L) &&
     identical(sum_field(hb$home_players, "fga"), 85L) &&
     identical(hb$home_totals$tov, 14L) &&
     identical(hb$home_totals$total_tov, 15L))
ok("Every counting stat the contract checks equals the active-player sum on both sides",
   all(vapply(c("away", "home"), function(sd) {
     tot <- hb[[paste0(sd, "_totals")]]
     pl <- hb[[paste0(sd, "_players")]]
     all(vapply(c("points", mod_env$GAME_DETAIL_RECONCILED_STATS),
                function(s) identical(as.integer(sum_field(pl, s)), as.integer(tot[[s]])), logical(1)))
   }, logical(1))))
ok("Derived values (percentages, possessions, ratings, pace, efficiency factors) are recomputed from the reconciled totals",
   identical(hb$home_totals, payload_9001$data$box_score$home_totals) &&
     identical(hb$away_totals, payload_9001$data$box_score$away_totals) &&
     identical(payload_bad$data$efficiency_factors, payload_9001$data$efficiency_factors))
ok("One warning line per reconciled stat names the game, team, stat and both values",
   length(recon_log) == 3L &&
     grepl("Game detail 9001 home (NOP) fga: team total 86 disagrees with player rows 85", recon_log[1], fixed = TRUE) &&
     grepl("Game detail 9001 home (NOP) tov: team total 15 disagrees with player rows 14", recon_log[2], fixed = TRUE) &&
     grepl("total_tov: team total 16 becomes 15", recon_log[3], fixed = TRUE))

# entering_baselines.realized is computed upstream from the team rows alone; after a
# reconciliation it must follow the published efficiency factors (contract identity).
tb_hist_r <- rbind(transform(tb_9001, game_id = 9000L, game_date = as.Date("2026-11-05")), tb_bad)
eb_bad <- mod_env$build_entering_baselines("9001", "2026-11-12", "GSW", "NOP", tb_hist_r,
                                           mod_env$compute_game_realized_factors(tb_bad))
payload_bad_ex <- mod_env$build_game_detail_payload(
  game_id = "9001", team_box_game = tb_bad, player_box_game = pb_9001,
  slate = 4L, game_date = "2026-11-12", generated_at = "2026-11-15T12:00:00Z",
  explainability = list(entering_baselines = eb_bad), log_fn = function(msg) NULL
)
eb_out <- payload_bad_ex$data$explainability$entering_baselines
ef_out <- payload_bad_ex$data$efficiency_factors
ef_val <- function(key, fld) ef_out[[which(vapply(ef_out, `[[`, character(1), "key") == key)]][[fld]]
ok("entering_baselines realized/difference follow the reconciled efficiency factors",
   !is.null(eb_bad) && length(eb_out) == 2L &&
     all(vapply(seq_len(2L), function(i) all(vapply(eb_out[[i]]$factors, function(f) {
       real <- ef_val(f$key, c("away_value", "home_value")[i])
       identical(f$realized, real) &&
         (is.null(f$entering) || near_eq(f$difference, round(real - f$entering, 1L)))
     }, logical(1))), logical(1))) &&
     !identical(eb_bad[[2]]$factors, eb_out[[2]]$factors))

# Points that do not add up to the final score are never reconciled: the game is left as
# the source has it, so the contract fails and a human looks at it.
tb_pts <- tb_bad
tb_pts$team_score[h_row] <- 103L
pts_log <- character(0)
payload_pts <- mod_env$build_game_detail_payload(
  game_id = "9001", team_box_game = tb_pts, player_box_game = pb_9001,
  slate = 4L, game_date = "2026-11-12", generated_at = "2026-11-15T12:00:00Z",
  log_fn = function(msg) pts_log <<- c(pts_log, msg)
)
ok("When player points disagree with the score, nothing is reconciled and the disagreement is logged",
   identical(payload_pts$data$box_score$home_totals$fga, 86L) &&
     identical(payload_pts$data$box_score$home_totals$tov, 15L) &&
     identical(payload_pts$data$box_score$home_totals$points, 103L) &&
     length(pts_log) == 1L &&
     grepl("player points sum to 102 but the final score is 103", pts_log[1], fixed = TRUE))

# Overtime game_minutes test (sum_min = 265 -> 53 min):
pb_ot <- pb_9001
pb_ot$minutes[pb_ot$athlete_id == 101] <- 61 # away sum_min = 240 + 25 = 265 -> 53
payload_ot <- mod_env$build_game_detail_payload(
  game_id = "9001", team_box_game = tb_9001, player_box_game = pb_ot,
  slate = 4L, game_date = "2026-11-12", generated_at = "2026-11-15T12:00:00Z"
)
exp_pace_ot <- round(48 * exp_poss / 53, 1)
ok("Overtime game uses max(round(min/5), 48) = 53 for pace",
   near_eq(payload_ot$data$box_score$away_totals$pace, exp_pace_ot) &&
     near_eq(payload_ot$data$box_score$home_totals$pace, exp_pace_ot))

# Zero-denominator & JSON array test:
tb_zero <- rbind(
  make_team_row(9002, "2026-11-12", 1, "ATL", "Hawks", "away", 0, FALSE,
                0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                NA_character_, NA_character_, NA_character_, NA_character_),
  make_team_row(9002, "2026-11-12", 2, "BOS", "Celtics", "home", 0, FALSE,
                0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                NA_character_, NA_character_, NA_character_, NA_character_)
)
pb_zero <- rbind(
  # Single active player (0 pts, 1 ast, 0 min -> length 1 away_players, length 0 away_inactive, length 0 top_performers)
  make_player_row(9002, "2026-11-12", 1, "ATL", "away", 301, "Solo Active", "S. Active", "11", "G", TRUE, FALSE, NA_character_,
                  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, NA_character_),
  # Single inactive player on home side (length 0 home_players, length 1 home_inactive)
  make_player_row(9002, "2026-11-12", 2, "BOS", "home", 302, "Solo Inactive", "S. Inactive", "7", "F", FALSE, TRUE, NA_character_,
                  NA_real_, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, NA_character_)
)
payload_zero <- mod_env$build_game_detail_payload(
  game_id = "9002", team_box_game = tb_zero, player_box_game = pb_zero,
  slate = 4L, game_date = "2026-11-12", generated_at = "2026-11-15T12:00:00Z"
)
zero_json <- mod_env$serialize_game_detail_json(payload_zero)
zero_parsed <- jsonlite::fromJSON(zero_json, simplifyVector = FALSE)

at_z <- payload_zero$data$box_score$away_totals
ap_z <- payload_zero$data$box_score$away_players[[1]]
ef_z <- setNames(payload_zero$data$efficiency_factors,
                 vapply(payload_zero$data$efficiency_factors, `[[`, character(1), "key"))

ok("Zero denominators produce NULL (never NaN or Inf) for all ratios",
   is.null(at_z$fg_pct) && is.null(at_z$fg3_pct) && is.null(at_z$ft_pct) &&
     is.null(at_z$efg_pct) && is.null(at_z$ts_pct) &&
     is.null(at_z$possessions_est) && is.null(at_z$ortg) &&
     is.null(at_z$drtg) && is.null(at_z$pace) &&
     is.null(ef_z$tov_pct$away_value) && is.null(ef_z$oreb_pct$away_value) &&
     is.null(ef_z$fta_rate$away_value) &&
     is.null(ap_z$fg_pct) && is.null(ap_z$efg_pct) && is.null(ap_z$ts_pct) &&
     is.null(ap_z$plus_minus))

ok("Raw JSON never emits NaN, Infinity, or NA strings",
   !grepl(":\\s*NaN\\b|:\\s*-?Infinity\\b|:\\s*\"NA\"", zero_json, perl = TRUE))

ok("Arrays serialize as JSON arrays [...] even at length 0 or 1",
   grepl('"away_players"\\s*:\\s*\\[\\s*\\{', zero_json, perl = TRUE) &&
     grepl('"home_players"\\s*:\\s*\\[\\s*\\]', zero_json, perl = TRUE) &&
     grepl('"away_inactive"\\s*:\\s*\\[\\s*\\]', zero_json, perl = TRUE) &&
     grepl('"home_inactive"\\s*:\\s*\\[\\s*\\{', zero_json, perl = TRUE) &&
     grepl('"top_performers"\\s*:\\s*\\[\\s*\\]', zero_json, perl = TRUE) &&
     is.list(zero_parsed$data$box_score$away_players) &&
     length(zero_parsed$data$box_score$away_players) == 1L)

# Naming convention check (only teamAbbr, teamName, playerId, playerName are camelCase):
collect_keys <- function(x) {
  if (!is.list(x)) return(character(0))
  nms <- names(x)
  out <- if (!is.null(nms)) nms[nzchar(nms)] else character(0)
  for (el in x) out <- c(out, collect_keys(el))
  unique(out)
}
all_keys <- collect_keys(payload_9001)
camel_keys <- all_keys[grepl("[A-Z]", all_keys)]
ok("Only teamAbbr, teamName, playerId, playerName use camelCase",
   setequal(camel_keys, c("teamAbbr", "teamName", "playerId", "playerName")))

# Zero-betting term guard on serialized JSON:
betting_re <- "\\b(bet|bets|betting|wager|wagers|odds|sportsbook|bookmaker|moneyline|parlay|vig|juice|bankroll|payout|handicap)\\b"
json_9001 <- mod_env$serialize_game_detail_json(payload_9001)
ok("Serialized payload contains zero betting terms",
   !grepl(betting_re, json_9001, ignore.case = TRUE, perl = TRUE))

# ------------------------------------------------------------------------------
section("4. Churn control, no rebuild window, and idempotency")
# ------------------------------------------------------------------------------

tmp_games_dir <- file.path(tempdir(), "gbd_churn_test")
if (dir.exists(tmp_games_dir)) unlink(tmp_games_dir, recursive = TRUE)
dir.create(tmp_games_dir, recursive = TRUE)

today_ref <- as.Date("2026-11-15")

# Games:
# - 9001: 2026-11-12 (3 days old, has box score)
# - 9003: 2026-11-08 (7 days old, has box score)
# - 9004: 2026-11-01 (14 days old, has box score; still rebuilt every run, since there is no window)
# - 9005: 2026-11-14 (completed, missing player_box -> has_box_score FALSE, no file)
# - 9006: 2026-11-18 (unplayed, is_completed FALSE -> has_box_score FALSE, no file)
tb_9003 <- tb_9001; tb_9003$game_id <- 9003L; tb_9003$game_date <- as.Date("2026-11-08")
pb_9003 <- pb_9001; pb_9003$game_id <- 9003L; pb_9003$game_date <- as.Date("2026-11-08")
tb_9004 <- tb_9001; tb_9004$game_id <- 9004L; tb_9004$game_date <- as.Date("2026-11-01")
pb_9004 <- pb_9001; pb_9004$game_id <- 9004L; pb_9004$game_date <- as.Date("2026-11-01")
tb_9005 <- tb_9001; tb_9005$game_id <- 9005L; tb_9005$game_date <- as.Date("2026-11-14")

tb_batch <- rbind(tb_9001, tb_9003, tb_9004, tb_9005)
pb_batch <- rbind(pb_9001, pb_9003, pb_9004)
games_batch <- data.frame(
  game_id      = c("9001", "9003", "9004", "9005", "9006"),
  game_date    = as.Date(c("2026-11-12", "2026-11-08", "2026-11-01", "2026-11-14", "2026-11-18")),
  slate        = c(4L, 3L, 2L, 4L, 5L),
  slate_label  = c("Week 4", "Week 3", "Week 2", "Week 4", "Week 5"),
  is_completed = c(TRUE, TRUE, TRUE, TRUE, FALSE),
  stringsAsFactors = FALSE
)

res1 <- mod_env$export_game_details(
  team_box     = tb_batch,
  player_box   = pb_batch,
  games        = games_batch,
  out_dir      = tmp_games_dir,
  season       = 2027L,
  season_label = "2026-2027",
  today_date   = today_ref,
  generated_at = "2026-11-15T10:00:00Z"
)

ok("Run 1 writes 3 files and skips 2 games lacking full box scores",
   res1$written == 3L &&
     res1$unchanged == 0L &&
     res1$skipped_no_box_score == 2L &&
     file.exists(file.path(tmp_games_dir, "9001.json")) &&
     file.exists(file.path(tmp_games_dir, "9003.json")) &&
     file.exists(file.path(tmp_games_dir, "9004.json")) &&
     !file.exists(file.path(tmp_games_dir, "9005.json")) &&
     !file.exists(file.path(tmp_games_dir, "9006.json")))

# Record exact bytes and timestamps after Run 1, pause briefly, then Run 2 with new generated_at:
Sys.sleep(0.05)
bytes_before <- lapply(c("9001.json", "9003.json", "9004.json"), function(f) {
  p <- file.path(tmp_games_dir, f)
  readBin(p, "raw", file.info(p)$size)
})

res2 <- mod_env$export_game_details(
  team_box     = tb_batch,
  player_box   = pb_batch,
  games        = games_batch,
  out_dir      = tmp_games_dir,
  season       = 2027L,
  season_label = "2026-2027",
  today_date   = today_ref,
  generated_at = "2026-11-15T18:30:00Z"
)

bytes_after <- lapply(c("9001.json", "9003.json", "9004.json"), function(f) {
  p <- file.path(tmp_games_dir, f)
  readBin(p, "raw", file.info(p)$size)
})

ok("Run 2 with new generated_at writes 0 files (all 3 rebuilt and unchanged), leaves bytes untouched",
   res2$written == 0L &&
     res2$unchanged == 3L &&
     nrow(res2$updates) == 0L &&
     identical(bytes_before, bytes_after) &&
     identical(jsonlite::fromJSON(file.path(tmp_games_dir, "9001.json"))$generated_at,
               "2026-11-15T10:00:00Z"))

# Run 3: stat correction on 9001 updates only 9001.json. The correction lands on both the
# team row and a player row (an assist credited to Alpha Star), so the feed stays
# self-consistent; a team-row-only change is reconciled to the player rows (section 3b).
tb_batch_corr <- tb_batch
tb_batch_corr$assists[tb_batch_corr$game_id == 9001L & tb_batch_corr$team_home_away == "away"] <- 26L
pb_batch_corr <- pb_batch
pb_batch_corr$assists[pb_batch_corr$game_id == 9001L & pb_batch_corr$athlete_id == 101L] <- 9L
res3 <- mod_env$export_game_details(
  team_box     = tb_batch_corr,
  player_box   = pb_batch_corr,
  games        = games_batch,
  out_dir      = tmp_games_dir,
  season       = 2027L,
  season_label = "2026-2027",
  today_date   = today_ref,
  generated_at = "2026-11-15T19:00:00Z"
)
ok("Stat correction rewrites only the changed game (9001) and reports it as an update",
   res3$written == 1L && identical(res3$written_ids, "9001") &&
     res3$updated == 1L && res3$created == 0L && res3$unchanged == 2L &&
     identical(res3$updates$game_id, "9001") &&
     grepl("data.box_score.away_totals.ast", res3$updates$changed_fields, fixed = TRUE))

# Frozen-game-file drift (2026-11-16). A game more than 7 days old used to be skipped once
# its file existed, so a late feed correction reached matchups_slates.json but not
# games/<id>.json, failed contract test P2-c and blocked the publish. Reproduce both shapes
# seen that day on 9004 (14 days old):
#   (a) a box-score correction to that game (one defensive rebound added to one player), and
#   (b) no box-score change, but a new "entering" baseline because an earlier game changed.
# After each, the file must match what the slate is given.
p_9004 <- file.path(tmp_games_dir, "9004.json")
logged <- character(0)
capture_log <- function(msg) logged <<- c(logged, msg)

tb_drift <- tb_batch_corr
pb_drift <- pb_batch_corr
a_idx <- which(pb_drift$game_id == 9004L & pb_drift$athlete_id == 101L)
pb_drift$defensive_rebounds[a_idx] <- pb_drift$defensive_rebounds[a_idx] + 1L
pb_drift$rebounds[a_idx] <- pb_drift$rebounds[a_idx] + 1L
t_idx <- which(tb_drift$game_id == 9004L & tb_drift$team_home_away == "away")
tb_drift$defensive_rebounds[t_idx] <- tb_drift$defensive_rebounds[t_idx] + 1L
tb_drift$total_rebounds[t_idx] <- tb_drift$total_rebounds[t_idx] + 1L
dreb_before <- jsonlite::fromJSON(p_9004)$data$box_score$away_totals$dreb

res_a <- mod_env$export_game_details(
  team_box = tb_drift, player_box = pb_drift, games = games_batch,
  out_dir = tmp_games_dir, season = 2027L, season_label = "2026-2027",
  today_date = today_ref, generated_at = "2026-11-15T20:00:00Z", log_fn = capture_log
)
dreb_after <- jsonlite::fromJSON(p_9004)$data$box_score$away_totals$dreb
ok("(a) A correction to a 14-day-old game reaches its file (away dreb +1)",
   identical(res_a$written_ids, "9004") && res_a$updated == 1L &&
     identical(as.integer(dreb_after), as.integer(dreb_before) + 1L))
ok("(a) The update is logged with the game, its age and the changed fields",
   identical(res_a$updates$days_old, 14L) &&
     grepl("data.box_score.away_totals.dreb", res_a$updates$changed_fields, fixed = TRUE) &&
     length(logged) == 1L &&
     grepl("Game detail 9004 (2026-11-01, 14 days old) updated", logged[1], fixed = TRUE) &&
     grepl("dreb", logged[1], fixed = TRUE))

expl_old <- list(projection_basis = "primary_ensemble", predicted_margin = 3.1,
                 entering_baselines = list(list(team = "away",
                   factors = list(list(key = "orb_pct", entering = 28.4, realized = 31.0, difference = 2.6)))))
expl_new <- expl_old
expl_new$entering_baselines[[1]]$factors[[1]]$entering <- 28.3
expl_new$entering_baselines[[1]]$factors[[1]]$difference <- 2.7
run_with_expl <- function(expl, stamp) mod_env$export_game_details(
  team_box = tb_drift, player_box = pb_drift, games = games_batch,
  out_dir = tmp_games_dir, season = 2027L, season_label = "2026-2027",
  today_date = today_ref, generated_at = stamp, log_fn = capture_log,
  explainability_by_game = list("9004" = expl)
)
invisible(run_with_expl(expl_old, "2026-11-15T21:00:00Z"))
logged <- character(0)
res_b <- run_with_expl(expl_new, "2026-11-15T22:00:00Z")
file_expl <- jsonlite::fromJSON(p_9004, simplifyVector = FALSE)$data$explainability
ok("(b) With no box-score change, a new entering baseline still reaches the 14-day-old file, matching the slate's value",
   identical(res_b$written_ids, "9004") &&
     isTRUE(all.equal(file_expl, jsonlite::fromJSON(jsonlite::toJSON(expl_new, auto_unbox = TRUE, digits = NA),
                                                    simplifyVector = FALSE))) &&
     identical(sort(strsplit(res_b$updates$changed_fields, ", ")[[1]]),
               sort(c("data.explainability.entering_baselines[0].factors[0].entering",
                      "data.explainability.entering_baselines[0].factors[0].difference"))))

logged <- character(0)
res_c <- run_with_expl(expl_new, "2026-11-15T23:00:00Z")
ok("Re-running with unchanged inputs writes nothing and logs nothing (churn stays at zero)",
   res_c$written == 0L && res_c$unchanged == 3L && length(logged) == 0L)

unlink(tmp_games_dir, recursive = TRUE)

# ------------------------------------------------------------------------------
section("5. Empirical cache validation (optional when cache RDS files exist)")
# ------------------------------------------------------------------------------

tb_path <- cfg_env$CACHE_MATCHUPS_TEAM_BOX(2027)
pb_path <- cfg_env$CACHE_MATCHUPS_PLAYER_BOX(2027)

if (file.exists(tb_path) && file.exists(pb_path)) {
  emp_tb <- as.data.frame(readRDS(tb_path))
  emp_pb <- as.data.frame(readRDS(pb_path))
  emp_out_dir <- file.path(tempdir(), "gbd_empirical_test")
  if (dir.exists(emp_out_dir)) unlink(emp_out_dir, recursive = TRUE)
  dir.create(emp_out_dir, recursive = TRUE)

  emp_games <- mod_env$.derive_games_from_team_box(emp_tb)
  emp_res1 <- mod_env$export_game_details(
    team_box     = emp_tb,
    player_box   = emp_pb,
    games        = emp_games,
    out_dir      = emp_out_dir,
    season       = 2027L,
    season_label = "2026-2027",
    today_date   = as.Date("2026-11-15"),
    generated_at = "2026-11-15T12:00:00Z"
  )
  emp_res2 <- mod_env$export_game_details(
    team_box     = emp_tb,
    player_box   = emp_pb,
    games        = emp_games,
    out_dir      = emp_out_dir,
    season       = 2027L,
    season_label = "2026-2027",
    today_date   = as.Date("2026-11-15"),
    generated_at = "2026-11-15T18:00:00Z"
  )

  expected_n <- length(intersect(emp_tb$game_id, emp_pb$game_id))
  ok(sprintf("Empirical export wrote all %d overlapping games on run 1", expected_n),
     emp_res1$written == expected_n && emp_res1$games_with_box_score == expected_n)
  ok("Empirical export rewrote 0 files on run 2",
     emp_res2$written == 0L)

  # Check contract invariants across all exported empirical JSON files:
  json_files <- list.files(emp_out_dir, pattern = "\\.json$", full.names = TRUE)
  bad_json <- 0L
  drtg_mismatch <- 0L
  pts_mismatch <- 0L
  reb_diff_games <- character(0)
  nonreb_diff_games <- character(0)

  nonreb_stats <- c("points", "fgm", "fga", "fg3m", "fg3a", "ftm", "fta", "ast", "stl", "blk", "tov", "pf")
  reb_stats <- c("oreb", "dreb", "reb")

  for (jf in json_files) {
    raw <- mod_env$.read_utf8_text(jf)
    if (grepl(":\\s*NaN\\b|:\\s*-?Infinity\\b|:\\s*\"NA\"", raw, perl = TRUE)) {
      bad_json <- bad_json + 1L
    }
    obj <- jsonlite::fromJSON(raw, simplifyVector = FALSE)
    gd <- obj$data
    if (!isTRUE(gd$has_box_score) || is.null(gd$box_score)) bad_json <- bad_json + 1L
    at <- gd$box_score$away_totals
    ht <- gd$box_score$home_totals
    if (!identical(at$drtg, ht$ortg) || !identical(ht$drtg, at$ortg)) {
      drtg_mismatch <- drtg_mismatch + 1L
    }

    for (side in list(list(tot = at, pl = gd$box_score$away_players, nm = gd$away_team$teamAbbr),
                      list(tot = ht, pl = gd$box_score$home_players, nm = gd$home_team$teamAbbr))) {
      for (st in nonreb_stats) {
        s_p <- sum(vapply(side$pl, `[[`, integer(1), st))
        s_t <- side$tot[[st]]
        if (s_p != s_t) {
          if (st == "points") pts_mismatch <- pts_mismatch + 1L
          if (abs(s_p - s_t) > 1L) bad_json <- bad_json + 1L
          nonreb_diff_games <- c(nonreb_diff_games,
                                 sprintf("%s %s %s (%d vs %d)", gd$game_id, side$nm, st, s_p, s_t))
        }
      }
      for (st in reb_stats) {
        s_p <- sum(vapply(side$pl, `[[`, integer(1), st))
        s_t <- side$tot[[st]]
        if (s_p != s_t) {
          if (abs(s_p - s_t) > 1L) bad_json <- bad_json + 1L
          reb_diff_games <- c(reb_diff_games,
                              sprintf("%s %s %s (%d vs %d)", gd$game_id, side$nm, st, s_p, s_t))
        }
      }
    }
  }

  ok("All empirical game JSONs have valid non-NaN/Inf/NA serialization and drtg == opp$ortg",
     bad_json == 0L && drtg_mismatch == 0L && pts_mismatch == 0L)

  if (length(reb_diff_games) > 0L) {
    cat(sprintf("  INFO  Source feed 1-rebound diffs (%d team-stat pairs): %s\n",
                length(reb_diff_games), paste(reb_diff_games, collapse = "; ")))
  }
  if (length(nonreb_diff_games) > 0L) {
    cat(sprintf("  INFO  Source cache-age 1-unit diffs (%d team-stat pairs, tb vs pb timestamp): %s\n",
                length(nonreb_diff_games), paste(nonreb_diff_games, collapse = "; ")))
  }

  # Spot-check empirical edge cases in cache:
  # - Sub-30-second active players stay in away_players/home_players:
  g_cryer <- jsonlite::fromJSON(file.path(emp_out_dir, "401909285.json"), simplifyVector = FALSE)
  cryer_ids <- vapply(c(g_cryer$data$box_score$away_players, g_cryer$data$box_score$home_players),
                      `[[`, character(1), "playerId")
  cryer_names <- vapply(c(g_cryer$data$box_score$away_players, g_cryer$data$box_score$home_players),
                        `[[`, character(1), "playerName")
  cryer_tp <- vapply(g_cryer$data$box_score$top_performers, `[[`, character(1), "playerName")
  ok("Empirical sub-30s player (LJ Cryer, 0 min + 1 ast in 401909285) stays active and out of top_performers",
     ("LJ Cryer" %in% cryer_names) && !("LJ Cryer" %in% cryer_tp) && length(cryer_ids) > 0L)

  # - Active player with COACH'S DECISION in reason (401909960 Kyle Kuzma):
  g_kuzma <- jsonlite::fromJSON(file.path(emp_out_dir, "401909960.json"), simplifyVector = FALSE)
  kuzma_names <- vapply(g_kuzma$data$box_score$away_players, `[[`, character(1), "playerName")
  ok("Empirical active player with reason='COACH'S DECISION' (Kyle Kuzma in 401909960) stays active",
     "Kyle Kuzma" %in% kuzma_names)

  # - Empirical OT game + abbreviation normalization (401909942 ORL @ GS -> GSW, 53 min):
  g_ot <- jsonlite::fromJSON(file.path(emp_out_dir, "401909942.json"), simplifyVector = FALSE)
  exp_ot_pace <- round(48 * g_ot$data$box_score$away_totals$possessions_est / 53, 1)
  ok("Empirical OT game 401909942 normalizes GS->GSW and uses 53-minute pace",
     identical(g_ot$data$home_team$teamAbbr, "GSW") &&
       abs(g_ot$data$box_score$home_totals$pace - exp_ot_pace) <= 0.2)

  unlink(emp_out_dir, recursive = TRUE)
} else {
  cat("  SKIP  cache RDS files absent; empirical verification skipped\n")
}

# ------------------------------------------------------------------------------
section("6. tools/refresh_live_results.R preserves has_box_score & has_game_detail")
# ------------------------------------------------------------------------------

rlr_env <- new.env(parent = globalenv())
wd_before_rlr <- getwd()
setwd(REPO_ROOT)
source(file.path(REPO_ROOT, "tools", "refresh_live_results.R"), local = rlr_env)
setwd(wd_before_rlr)

rlr_tmp_dir <- file.path(tempdir(), "gbd_rlr_preserve_test")
if (dir.exists(rlr_tmp_dir)) unlink(rlr_tmp_dir, recursive = TRUE)
dir.create(rlr_tmp_dir, recursive = TRUE)

rlr_fixture <- list(
  season = 2027L,
  season_label = "2026-2027",
  generated_at = "2026-11-15T10:00:00Z",
  slate_granularity = "week_of_season",
  season_start_date = "2026-11-01",
  season_end_date = "2026-11-16",
  schedule_source = "hoopR::load_nba_schedule(seasons = 2027)",
  active_slate = 2L,
  available_slates = c(1L, 2L),
  total_games = 3L,
  completed_games = 1L,
  pending_games = 2L,
  games_with_projection = 3L,
  games_without_projection = 0L,
  games_logged_basis = 3L,
  games_ratings_basis = 0L,
  games_ensemble_basis = 0L,
  ratings_source = "fixture",
  rating_match_rate_pct = 100,
  logged_predictions_in_season = 3L,
  logged_predictions_matched = 3L,
  join_match_rate_pct = 100,
  graded_games_available = TRUE,
  grading_state = "graded",
  slates = list(
    list(
      slate = 1L, label = "Week 1", start_date = "2026-11-01", end_date = "2026-11-07",
      status = "past", games_total = 1L, logged_projection_total = 1L,
      ratings_projection_total = 0L, ensemble_projection_total = 0L,
      graded_total = 1L, correct_total = 1L, accuracy_pct = 100
    ),
    list(
      slate = 2L, label = "Week 2", start_date = "2026-11-10", end_date = "2026-11-16",
      status = "active", games_total = 2L, logged_projection_total = 2L,
      ratings_projection_total = 0L, ensemble_projection_total = 0L,
      graded_total = 0L, correct_total = 0L, accuracy_pct = NULL
    )
  ),
  matchups = list(
    list(
      game_id = "1001", slate = 1L, game_date = "2026-11-05", weekday = "Thu",
      season = 2027L, home_team = "BOS", away_team = "NYK",
      home_team_name = "Celtics", away_team_name = "Knicks",
      is_completed = TRUE, has_projection = TRUE,
      projection_basis = "logged_model_margin", predicted_margin = 5.5,
      predicted_home_win_prob = 0.68, predicted_away_win_prob = 0.32,
      predicted_winner = "BOS", home_score = 112L, away_score = 104L,
      actual_margin = 8L, actual_winner = "BOS", prediction_correct = TRUE,
      has_box_score = TRUE, has_game_detail = TRUE
    ),
    list(
      game_id = "1002", slate = 2L, game_date = "2026-11-15", weekday = "Sun",
      season = 2027L, home_team = "DEN", away_team = "LAL",
      home_team_name = "Nuggets", away_team_name = "Lakers",
      is_completed = FALSE, has_projection = TRUE,
      projection_basis = "logged_model_margin", predicted_margin = 4.2,
      predicted_home_win_prob = 0.64, predicted_away_win_prob = 0.36,
      predicted_winner = "DEN", home_score = NULL, away_score = NULL,
      actual_margin = NULL, actual_winner = NULL, prediction_correct = NULL,
      has_box_score = FALSE, has_game_detail = FALSE
    ),
    list(
      game_id = "1003", slate = 2L, game_date = "2026-11-15", weekday = "Sun",
      season = 2027L, home_team = "GSW", away_team = "PHX",
      home_team_name = "Warriors", away_team_name = "Suns",
      is_completed = FALSE, has_projection = TRUE,
      projection_basis = "logged_model_margin", predicted_margin = 2.0,
      predicted_home_win_prob = 0.56, predicted_away_win_prob = 0.44,
      predicted_winner = "GSW", home_score = NULL, away_score = NULL,
      actual_margin = NULL, actual_winner = NULL, prediction_correct = NULL,
      has_box_score = FALSE, has_game_detail = FALSE
    )
  )
)

rlr_json_direct <- file.path(rlr_tmp_dir, "slates_direct.json")
jsonlite::write_json(rlr_fixture, rlr_json_direct, pretty = TRUE,
                     auto_unbox = TRUE, null = "null", digits = NA)

mock_espn_results <- data.frame(
  game_id    = c("1001", "1002", "1003"),
  home_score = c(112L, 120L, NA_integer_),
  away_score = c(104L, 110L, NA_integer_),
  is_final   = c(TRUE, TRUE, FALSE),
  stringsAsFactors = FALSE
)

parsed_direct <- jsonlite::fromJSON(rlr_json_direct, simplifyVector = TRUE)
parsed_direct$matchups$game_id <- as.character(parsed_direct$matchups$game_id)
patched_direct <- rlr_env$apply_results(parsed_direct$matchups, mock_espn_results)
parsed_direct$matchups <- patched_direct$rows
recomputed_direct <- rlr_env$recompute_summary(parsed_direct)

ok("apply_results() + recompute_summary() patch newly finalized game without altering detail flags",
   patched_direct$n_changed == 1L &&
     recomputed_direct$completed_games == 2L &&
     recomputed_direct$pending_games == 1L &&
     identical(recomputed_direct$matchups$is_completed, c(TRUE, TRUE, FALSE)) &&
     identical(recomputed_direct$matchups$has_box_score, c(TRUE, FALSE, FALSE)) &&
     identical(recomputed_direct$matchups$has_game_detail, c(TRUE, FALSE, FALSE)))

rlr_json_e2e <- file.path(rlr_tmp_dir, "slates_e2e.json")
jsonlite::write_json(rlr_fixture, rlr_json_e2e, pretty = TRUE,
                     auto_unbox = TRUE, null = "null", digits = NA)

rlr_res <- rlr_env$refresh_live_results(
  dates        = "2026-11-15",
  payload_path = rlr_json_e2e,
  fetcher      = function(d) mock_espn_results,
  today        = as.Date("2026-11-15")
)

e2e_raw <- mod_env$.read_utf8_text(rlr_json_e2e)
e2e_parsed <- jsonlite::fromJSON(e2e_raw, simplifyVector = FALSE)
e2e_by_id <- setNames(e2e_parsed$matchups, vapply(e2e_parsed$matchups, `[[`, character(1), "game_id"))

ok("refresh_live_results() round-trip keeps TRUE/FALSE detail flags intact on completed, newly-finalized, and pending rows",
   rlr_res$n_changed == 1L &&
     !is.null(rlr_res$file) &&
     !grepl(':\\s*"NA"', e2e_raw, perl = TRUE) &&
     identical(e2e_by_id[["1001"]]$is_completed, TRUE) &&
     identical(e2e_by_id[["1001"]]$has_box_score, TRUE) &&
     identical(e2e_by_id[["1001"]]$has_game_detail, TRUE) &&
     identical(e2e_by_id[["1002"]]$is_completed, TRUE) &&
     identical(e2e_by_id[["1002"]]$home_score, 120L) &&
     identical(e2e_by_id[["1002"]]$away_score, 110L) &&
     identical(e2e_by_id[["1002"]]$actual_winner, "DEN") &&
     identical(e2e_by_id[["1002"]]$prediction_correct, TRUE) &&
     identical(e2e_by_id[["1002"]]$has_box_score, FALSE) &&
     identical(e2e_by_id[["1002"]]$has_game_detail, FALSE) &&
     identical(e2e_by_id[["1003"]]$is_completed, FALSE) &&
     identical(e2e_by_id[["1003"]]$has_box_score, FALSE) &&
     identical(e2e_by_id[["1003"]]$has_game_detail, FALSE))

unlink(rlr_tmp_dir, recursive = TRUE)

# ------------------------------------------------------------------------------
section("7. Phase 2 explainability builders: waterfall, logged_forecast, entering_baselines, TreeSHAP")
# ------------------------------------------------------------------------------

ens_p2 <- data.frame(
  team                   = c("BOS", "NYK", "LAL"),
  team_name              = c("Celtics", "Knicks", "Lakers"),
  ensemble_net_rating    = c(7.37, 2.00, -1.50),
  rating_bottom_up       = c(7.39, 2.00, -1.40),
  rating_rapm            = c(7.35, 2.00, -1.50),
  rating_shot_fatigue    = c(7.36, 2.00, -1.55),
  rating_embeddings      = c(7.38, 2.00, -1.60),
  rating_disagreement_sd = c(1.25, 0.80, 1.10),
  stringsAsFactors = FALSE
)

# 7a. primary_ensemble waterfall: rounding step <= 0.02, pnorm probability, zero residual drift
sched_adj_p2 <- 0.42
expected_margin_p2 <- (7.37 - 2.00) + 2.40 + sched_adj_p2 # 8.19
expected_sigma_p2 <- round(sqrt(11.8^2 + 1.25^2 + 0.80^2), 4)
expected_prob_p2 <- round(pnorm(expected_margin_p2 / sqrt(11.8^2 + 1.25^2 + 0.80^2)), 4)

# Note: raw step sum = 1.8865+1.3375+1.0720+1.0760+2.40+0.42 = 8.192 -> rounded steps:
# 1.89 + 1.34 + 1.07 + 1.08 + 2.40 + 0.42 = 8.20 vs 8.19 -> rounding step = -0.01
game_ens_row <- list(
  game_id                 = "8001",
  game_date               = "2026-11-20",
  home_team               = "BOS",
  away_team               = "NYK",
  home_name               = "Celtics",
  away_name               = "Knicks",
  is_completed            = FALSE,
  projection_basis        = "primary_ensemble",
  predicted_margin        = round(expected_margin_p2, 2),
  predicted_home_win_prob = expected_prob_p2,
  schedule_adjustment     = sched_adj_p2,
  home_fatigue_drag       = 0.15,
  away_fatigue_drag       = 0.57
)
expl_ens <- mod_env$build_game_explainability(
  game_row         = game_ens_row,
  ensemble_ratings = ens_p2
)
wf_ens_pts <- vapply(expl_ens$margin_waterfall, `[[`, numeric(1), "points")
wf_ens_keys <- vapply(expl_ens$margin_waterfall, `[[`, character(1), "key")
rounding_idx <- which(wf_ens_keys == "rounding")
ok("primary_ensemble emits 6 components + rounding residual <= 0.02 summing to predicted_margin",
   length(expl_ens$margin_waterfall) == 7L &&
     length(rounding_idx) == 1L &&
     abs(wf_ens_pts[rounding_idx]) <= 0.02 + 1e-9 &&
     abs(round(sum(wf_ens_pts), 2) - expl_ens$predicted_margin) < 1e-9 &&
     identical(expl_ens$sigma_game, expected_sigma_p2) &&
     abs(pnorm(expl_ens$predicted_margin / expl_ens$sigma_game) - expl_ens$predicted_home_win_prob) < 5e-4 &&
     is.null(expl_ens$logged_forecast) &&
     is.null(expl_ens$entering_baselines))

# 7b. Hard failure when |residual| > 0.02 (attribution drift guard)
drifted_row <- game_ens_row
drifted_row$predicted_margin <- round(expected_margin_p2, 2) + 0.05
drift_caught <- tryCatch({
  mod_env$build_margin_waterfall(drifted_row, ensemble_ratings = ens_p2)
  FALSE
}, error = function(e) grepl("attribution drift", conditionMessage(e)))
ok("build_margin_waterfall stops when |residual| > 0.02", isTRUE(drift_caught))

# 7c. Pre-P2-b logged game (NA snapshots): must NOT fall back to current ensemble_ratings
pre_p2b_log <- list(
  game_id                 = "log-old-1",
  prediction_timestamp    = as.POSIXct("2026-10-25 18:00:00", tz = "UTC"),
  log_source              = "LOGGED_PREGAME",
  predicted_margin        = 3.50,
  predicted_home_win_prob = 0.6200,
  comp_bottom_up          = NA_real_,
  comp_rapm               = NA_real_,
  comp_shot_fatigue       = NA_real_,
  comp_embeddings         = NA_real_,
  comp_home_court         = NA_real_,
  comp_schedule           = NA_real_,
  sigma_game              = NA_real_
)
pre_p2b_game <- list(
  game_id                 = "8002",
  game_date               = "2026-10-25",
  home_team               = "BOS",
  away_team               = "NYK",
  is_completed            = TRUE,
  projection_basis        = "logged_model_margin",
  predicted_margin        = 3.50,
  predicted_home_win_prob = 0.6200,
  home_score              = 110L,
  away_score              = 104L
)
expl_pre_p2b <- mod_env$build_game_explainability(
  game_row         = pre_p2b_game,
  ensemble_ratings = ens_p2,
  log_row          = pre_p2b_log
)
ok("Pre-P2-b logged game returns margin_waterfall=NULL, sigma_game=NULL, and valid logged_forecast scores",
   is.null(expl_pre_p2b$margin_waterfall) &&
     is.null(expl_pre_p2b$sigma_game) &&
     !is.null(expl_pre_p2b$logged_forecast) &&
     identical(expl_pre_p2b$logged_forecast$prediction_timestamp, "2026-10-25T18:00:00Z") &&
     identical(expl_pre_p2b$logged_forecast$log_source, "LOGGED_PREGAME") &&
     abs(expl_pre_p2b$logged_forecast$brier_component - round((0.62 - 1)^2, 6)) < 1e-9 &&
     abs(expl_pre_p2b$logged_forecast$log_loss_component - round(-log(0.62), 6)) < 1e-9)

# Pending logged game emits NULL brier_component and log_loss_component
pending_logged_game <- pre_p2b_game
pending_logged_game$is_completed <- FALSE
expl_pending_log <- mod_env$build_game_explainability(
  game_row = pending_logged_game,
  log_row  = pre_p2b_log
)
ok("Pending logged game keeps logged_forecast metadata with NULL Brier and log_loss",
   !is.null(expl_pending_log$logged_forecast) &&
     identical(expl_pending_log$logged_forecast$log_source, "LOGGED_PREGAME") &&
     is.null(expl_pending_log$logged_forecast$brier_component) &&
     is.null(expl_pending_log$logged_forecast$log_loss_component))

# 7d. P2-b logged game (finite snapshot cols) emits waterfall from log snapshot, ignoring altered ensemble_ratings
p2b_log <- list(
  game_id                 = "log-p2b-1",
  prediction_timestamp    = as.POSIXct("2026-11-16 14:00:00", tz = "UTC"),
  log_source              = "LOGGED_PREGAME",
  predicted_margin        = 4.10,
  predicted_home_win_prob = 0.6350,
  comp_bottom_up          = 0.903,
  comp_rapm               = 0.402,
  comp_shot_fatigue       = 0.200,
  comp_embeddings         = 0.100,
  comp_home_court         = 2.400,
  comp_schedule           = 0.100,
  sigma_game              = 12.0125
)
p2b_game <- list(
  game_id                 = "8003",
  game_date               = "2026-11-16",
  home_team               = "BOS",
  away_team               = "NYK",
  is_completed            = FALSE,
  projection_basis        = "logged_model_margin",
  predicted_margin        = 4.10,
  predicted_home_win_prob = 0.6350
)
expl_p2b <- mod_env$build_game_explainability(
  game_row         = p2b_game,
  ensemble_ratings = ens_p2,
  log_row          = p2b_log
)
wf_p2b_pts <- vapply(expl_p2b$margin_waterfall, `[[`, numeric(1), "points")
ok("P2-b logged game emits waterfall from frozen snapshot (not current ratings) with logged sigma_game",
   !is.null(expl_p2b$margin_waterfall) &&
     length(expl_p2b$margin_waterfall) == 6L &&
     abs(expl_p2b$margin_waterfall[[1]]$points - 0.90) < 1e-9 &&
     abs(sum(wf_p2b_pts) - 4.10) < 1e-9 &&
     identical(expl_p2b$sigma_game, 12.0125))

# 7e. BACKTEST_PREWEEK & BACKTEST_SEEDED provenance and team_rating_differential guard
for (bt_src in c("BACKTEST_PREWEEK", "BACKTEST_SEEDED")) {
  bt_log <- pre_p2b_log
  bt_log$log_source <- bt_src
  bt_game <- pre_p2b_game
  bt_game$projection_basis <- "margin_from_logged_win_prob"
  expl_bt <- mod_env$build_game_explainability(bt_game, ensemble_ratings = ens_p2, log_row = bt_log)
  ok(sprintf("%s provenance preserved without substituting current ratings", bt_src),
     is.null(expl_bt$margin_waterfall) &&
       !is.null(expl_bt$logged_forecast) &&
       identical(expl_bt$logged_forecast$log_source, bt_src))
}
legacy_row <- list(game_id = "8004", projection_basis = "team_rating_differential", predicted_margin = 2.0)
ok("team_rating_differential maps projection_basis and margin_waterfall to NULL",
   is.null(mod_env$build_margin_waterfall(legacy_row, ensemble_ratings = ens_p2)) &&
     is.null(mod_env$build_game_explainability(legacy_row, ensemble_ratings = ens_p2)$projection_basis))

# 7f. Pooled entering_baselines: distinct from mean of per-game percentages, strictly causal, 0-prior-game NULL
# Game 1 (2026-11-01): GS (normalizes -> GSW) away vs BOS home -> GSW shot poorly on low FGA
# Game 2 (2026-11-03): GS away vs LAL home -> GSW shot hot on high FGA
# Target game (2026-11-10): GSW away vs BOS home; Future game (2026-11-15) must be ignored!
tb_hist <- data.frame(
  game_id = c("g1", "g1", "g2", "g2", "g_target", "g_target", "g_future", "g_future"),
  game_date = as.Date(c("2026-11-01", "2026-11-01", "2026-11-03", "2026-11-03",
                        "2026-11-10", "2026-11-10", "2026-11-15", "2026-11-15")),
  team_abbreviation = c("GS", "BOS", "GS", "LAL", "GSW", "BOS", "GSW", "NYK"),
  team_home_away = c("away", "home", "away", "home", "away", "home", "away", "home"),
  team_score = c(80, 100, 140, 110, 112, 108, 220, 90),
  field_goals_made = c(25, 38, 55, 40, 42, 40, 90, 30),
  field_goals_attempted = c(60, 82, 100, 88, 84, 86, 100, 80),
  three_point_field_goals_made = c(5, 10, 20, 10, 12, 10, 30, 8),
  free_throws_made = c(25, 14, 10, 20, 16, 18, 10, 22),
  free_throws_attempted = c(30, 18, 12, 24, 20, 22, 12, 26),
  offensive_rebounds = c(10, 8, 15, 10, 9, 10, 25, 6),
  defensive_rebounds = c(28, 30, 35, 30, 32, 30, 40, 20),
  total_turnovers = c(20, 12, 10, 14, 12, 13, 1, 30),
  stringsAsFactors = FALSE
)
target_rf <- mod_env$compute_game_realized_factors(tb_hist[tb_hist$game_id == "g_target", ])
eb_target <- mod_env$build_entering_baselines(
  game_id          = "g_target",
  game_date        = "2026-11-10",
  away_team        = "GSW",
  home_team        = "BOS",
  team_box_df      = tb_hist,
  realized_factors = target_rf
)
# Expected GSW pooled across g1+g2:
# eFG% = 100 * ((25+55) + 0.5*(5+20)) / (60+100) = 100 * 92.5 / 160 = 57.8 (vs mean(45.8, 65.0)=55.4)
# OREB% = 100 * (10+15) / ((10+15) + (30+30)) = 100 * 25 / 85 = 29.4
# FTA rate = 100 * (30+12) / (60+100) = 26.25 -> 26.2 or 26.3 via safe_ratio round
gsw_eb <- eb_target[[1]]
bos_eb <- eb_target[[2]]
gsw_factors <- setNames(gsw_eb$factors, vapply(gsw_eb$factors, `[[`, character(1), "key"))
realized_efg_away <- target_rf[[1]]$away_value
ok("entering_baselines computes pooled totals (not mean of averages), canonicalizes GS->GSW, excludes future games",
   !is.null(eb_target) &&
     length(eb_target) == 2L &&
     identical(gsw_eb$teamAbbr, "GSW") &&
     identical(gsw_eb$prior_games_n, 2L) &&
     identical(bos_eb$teamAbbr, "BOS") &&
     identical(bos_eb$prior_games_n, 1L) &&
     identical(vapply(gsw_eb$factors, `[[`, character(1), "key"),
               c("efg_pct", "tov_pct", "oreb_pct", "fta_rate", "ortg")) &&
     identical(gsw_factors$efg_pct$entering, round(100 * 92.5 / 160, 1)) &&
     abs(gsw_factors$efg_pct$entering - mean(c(round(100 * 27.5 / 60, 1), round(100 * 65 / 100, 1)))) > 1.5 &&
     identical(gsw_factors$oreb_pct$entering, round(100 * 25 / 85, 1)) &&
     identical(gsw_factors$efg_pct$realized, realized_efg_away) &&
     identical(gsw_factors$efg_pct$difference, round(realized_efg_away - gsw_factors$efg_pct$entering, 1)))

eb_zero_prior <- mod_env$build_entering_baselines(
  game_id          = "g1",
  game_date        = "2026-11-01",
  away_team        = "GSW",
  home_team        = "BOS",
  team_box_df      = tb_hist,
  realized_factors = target_rf
)
ok("entering_baselines returns NULL when either team has 0 prior games", is.null(eb_zero_prior))

# 7g. xgboost_shap attachment + NULL + Phase 2 JSON naming & zero-betting invariants
mock_shap <- list(
  model_id = "xgboost_feature_fusion_v1",
  model_label = "XGBoost Feature Fusion (TreeSHAP)",
  train_seasons_label = "2018-19..2025-26",
  window_games = 18L,
  away_prior_games_n = 2L,
  home_prior_games_n = 1L,
  base_value_log_odds = 0.21,
  total_log_odds = 0.45,
  predicted_home_win_prob = 0.6106,
  factors = list(
    list(feature = "diff_roll_ts", label = "18-Game True Shooting Diff",
         feature_value = 0.04, z_score = 1.2, shap_log_odds = 0.24, shap_prob_approx = 0.055)
  )
)
tb_g_p2 <- tb_9001
tb_g_p2$game_id <- 8801L
pb_g_p2 <- pb_9001
pb_g_p2$game_id <- 8801L
expl_full_p2 <- mod_env$build_game_explainability(
  game_row         = list(
    game_id = "8801", game_date = "2026-11-10",
    home_team = "BOS", away_team = "GSW",
    is_completed = TRUE, projection_basis = "logged_model_margin",
    predicted_margin = 4.10, predicted_home_win_prob = 0.6350,
    home_score = 108L, away_score = 112L
  ),
  log_row          = p2b_log,
  shap_entry       = mock_shap,
  team_box_df      = tb_hist,
  realized_factors = target_rf
)
payload_p2 <- mod_env$build_game_detail_payload(
  game_id         = "8801",
  team_box_game   = tb_g_p2,
  player_box_game = pb_g_p2,
  slate           = 2L,
  game_date       = as.Date("2026-11-10"),
  is_completed    = TRUE,
  explainability  = expl_full_p2
)
json_p2 <- mod_env$serialize_game_detail_json(payload_p2)
camel_p2 <- collect_keys(payload_p2)
camel_p2 <- camel_p2[grepl("[A-Z]", camel_p2)]
ok("Phase 2 GameDetail payload attaches xgboost_shap array, preserves camelCase & zero-betting rules",
   identical(payload_p2$data$explainability$xgboost_shap$model_id, "xgboost_feature_fusion_v1") &&
     grepl('"factors"\\s*:\\s*\\[\\s*\\{', json_p2, perl = TRUE) &&
     setequal(camel_p2, c("teamAbbr", "teamName", "playerId", "playerName")) &&
     !grepl(betting_re, json_p2, ignore.case = TRUE, perl = TRUE))

expl_no_shap <- mod_env$build_game_explainability(
  game_row = game_ens_row, ensemble_ratings = ens_p2, shap_entry = NULL
)
ok("NULL shap_entry serializes xgboost_shap as null",
   is.null(expl_no_shap$xgboost_shap) &&
     grepl('"xgboost_shap"\\s*:\\s*null', mod_env$serialize_game_detail_json(expl_no_shap), perl = TRUE))

# 7h. Phase 2 backfill upgrade of old Phase 1 file + 0-write idempotency on Run #2
p2_tmp_dir <- file.path(tempdir(), "gbd_p2_backfill_test")
if (dir.exists(p2_tmp_dir)) unlink(p2_tmp_dir, recursive = TRUE)
dir.create(p2_tmp_dir, recursive = TRUE)

old_p1_payload <- mod_env$build_game_detail_payload(
  game_id = "8801", team_box_game = tb_g_p2, player_box_game = pb_g_p2,
  slate = 1L, game_date = as.Date("2026-10-25"), is_completed = TRUE,
  generated_at = "2026-10-26T00:00:00Z", explainability = NULL
)
invisible(mod_env$write_game_json_if_changed(old_p1_payload, file.path(p2_tmp_dir, "8801.json")))

games_p2_tbl <- data.frame(
  game_id = "8801", game_date = as.Date("2026-10-25"), slate = 1L,
  slate_label = "Week 1", is_completed = TRUE,
  stringsAsFactors = FALSE
)
exp_map_p2 <- list("8801" = expl_full_p2)
bf_run1 <- mod_env$export_game_details(
  team_box = tb_g_p2, player_box = pb_g_p2, games = games_p2_tbl,
  out_dir = p2_tmp_dir, today_date = as.Date("2026-11-15"),
  generated_at = "2026-11-15T12:00:00Z", explainability_by_game = exp_map_p2
)
bf_run2 <- mod_env$export_game_details(
  team_box = tb_g_p2, player_box = pb_g_p2, games = games_p2_tbl,
  out_dir = p2_tmp_dir, today_date = as.Date("2026-11-15"),
  generated_at = "2026-11-15T13:00:00Z", explainability_by_game = exp_map_p2
)
ok("Phase 2 backfill updates >7d Phase 1 null file once, then Run #2 is unchanged (0 written)",
   bf_run1$written == 1L &&
     bf_run2$written == 0L &&
     identical(bf_run2$game_status$action[1], "unchanged"))
unlink(p2_tmp_dir, recursive = TRUE)

# ------------------------------------------------------------------------------
section("8. tools/refresh_live_results.R preserves Phase 2 log_source and has_explainability (no inline explainability)")
# ------------------------------------------------------------------------------
# Issue #147: slate rows no longer carry the attribution payload; they carry the
# has_explainability flag, and the payload lives in games/<id>.json or
# explainability/<id>.json. refresh_live_results() rewrites matchups_slates.json
# between full runs, so it must keep the flag as written and never re-add the
# inline field. It does not touch the per-game files.
rlr_p2_dir <- file.path(tempdir(), "gbd_rlr_p2_test")
if (dir.exists(rlr_p2_dir)) unlink(rlr_p2_dir, recursive = TRUE)
dir.create(rlr_p2_dir, recursive = TRUE)

rlr_p2_fixture <- rlr_fixture
rlr_p2_fixture$matchups[[1]]$log_source <- "LOGGED_PREGAME"
rlr_p2_fixture$matchups[[1]]$has_explainability <- FALSE  # has a detail file
rlr_p2_fixture$matchups[[2]]$log_source <- "LOGGED_PREGAME"
rlr_p2_fixture$matchups[[2]]$has_explainability <- TRUE   # completes in this refresh
rlr_p2_fixture$matchups[[3]]$projection_basis <- "primary_ensemble"
rlr_p2_fixture$matchups[[3]]$log_source <- NULL
rlr_p2_fixture$matchups[[3]]$has_explainability <- TRUE

rlr_p2_path <- file.path(rlr_p2_dir, "slates_p2.json")
jsonlite::write_json(rlr_p2_fixture, rlr_p2_path, pretty = TRUE,
                     auto_unbox = TRUE, null = "null", digits = NA)
rlr_p2_res <- rlr_env$refresh_live_results(
  dates        = "2026-11-15",
  payload_path = rlr_p2_path,
  fetcher      = function(d) mock_espn_results,
  today        = as.Date("2026-11-15")
)
rlr_p2_parsed <- jsonlite::fromJSON(mod_env$.read_utf8_text(rlr_p2_path), simplifyVector = FALSE)
p2_by_id <- setNames(rlr_p2_parsed$matchups, vapply(rlr_p2_parsed$matchups, `[[`, character(1), "game_id"))
ok("refresh_live_results() preserves log_source and has_explainability, and never adds inline explainability",
   rlr_p2_res$n_changed == 1L &&
     identical(p2_by_id[["1001"]]$log_source, "LOGGED_PREGAME") &&
     identical(p2_by_id[["1001"]]$has_explainability, FALSE) &&
     identical(p2_by_id[["1001"]]$has_game_detail, TRUE) &&
     identical(p2_by_id[["1002"]]$log_source, "LOGGED_PREGAME") &&
     isTRUE(p2_by_id[["1002"]]$is_completed) &&
     identical(p2_by_id[["1002"]]$has_explainability, TRUE) &&
     identical(p2_by_id[["1002"]]$has_game_detail, FALSE) &&
     is.null(p2_by_id[["1003"]]$log_source) &&
     identical(p2_by_id[["1003"]]$has_explainability, TRUE) &&
     !any(vapply(rlr_p2_parsed$matchups, function(m) "explainability" %in% names(m), logical(1))))

# The payloads the rows used to carry still build and serialize as explainability
# file envelopes with the shared writer, and a second write with only a new
# generated_at is a no-op (write only on change).
expl_env_path <- file.path(rlr_p2_dir, "explainability", "1003.json")
expl_env <- list(schema_version = "1.0", game_id = "1003",
                 generated_at = "2026-11-16T10:00:00Z", data = expl_ens)
first_write <- mod_env$write_game_json_if_changed(expl_env, expl_env_path)
expl_env$generated_at <- "2026-11-16T11:00:00Z"
second_write <- mod_env$write_game_json_if_changed(expl_env, expl_env_path)
expl_back <- jsonlite::fromJSON(mod_env$.read_utf8_text(expl_env_path), simplifyVector = FALSE)
ok("explainability/<id>.json envelope writes once, skips a generated_at-only rewrite, and round-trips the payload",
   isTRUE(first_write) && identical(second_write, FALSE) &&
     identical(expl_back$game_id, "1003") &&
     identical(expl_back$schema_version, "1.0") &&
     length(expl_back$data$margin_waterfall) == 7L)
unlink(rlr_p2_dir, recursive = TRUE)

# ------------------------------------------------------------------------------
section("9. game_flow from real play-by-play (fixture: game 401909299, ATL at CHI, 1 OT)")
# ------------------------------------------------------------------------------
# tests/fixtures/game_flow_pbp_ot_game.csv is a slice of cache/nba_pbp_2027.rds for
# game 401909299: every row where the score changed plus the first row of each period.
# Box-score final from cache/matchups_team_box_2027.rds: CHI (home) 125, ATL (away) 117.
gf_pbp <- read.csv(file.path(REPO_ROOT, "tests", "fixtures", "game_flow_pbp_ot_game.csv"),
                   stringsAsFactors = FALSE)
gf_log <- character(0)
gf_res <- mod_env$build_game_flow(gf_pbp, final_home = 125L, final_away = 117L,
                                  game_id = "401909299",
                                  log_fn = function(m) gf_log <<- c(gf_log, m))
gf <- gf_res$flow
tl <- gf$timeline
sc_rows <- gf_pbp[c(TRUE, diff(gf_pbp$home_score) != 0 | diff(gf_pbp$away_score) != 0) &
                    (gf_pbp$home_score + gf_pbp$away_score) > 0, ]
ok("game_flow filled and nothing logged for a reconciling game",
   identical(gf_res$reason, "filled") && length(gf_log) == 0L)
ok("timeline starts with a 0-0 tip-off point at elapsed 0, period 1",
   identical(tl[[1]]$home_score, 0L) && identical(tl[[1]]$away_score, 0L) &&
     tl[[1]]$elapsed_sec == 0 && identical(tl[[1]]$period, 1L) && is.null(tl[[1]]$model_home_win_prob))
ok("one timeline point per scoring play, in order, with margin = home - away",
   length(tl) == nrow(sc_rows) + 1L &&
     all(vapply(seq_len(nrow(sc_rows)), function(i)
       tl[[i + 1L]]$home_score == sc_rows$home_score[i] && tl[[i + 1L]]$away_score == sc_rows$away_score[i] &&
         tl[[i + 1L]]$margin == sc_rows$home_score[i] - sc_rows$away_score[i], logical(1))) &&
     all(diff(vapply(tl, function(p) p$elapsed_sec, numeric(1))) >= 0))
ot_pts <- Filter(function(p) p$period == 5L, tl)
last_row <- sc_rows[nrow(sc_rows), ]
ok("elapsed_sec runs past regulation in OT (2880 + 300 - clock) and every model_home_win_prob is null",
   length(ot_pts) > 0L && all(vapply(ot_pts, function(p) p$elapsed_sec > 2880 && p$elapsed_sec <= 3180, logical(1))) &&
     near_eq(tl[[length(tl)]]$elapsed_sec, 2880 + 300 - (last_row$clock_minutes * 60 + last_row$clock_seconds), 0.051) &&
     all(vapply(tl, function(p) is.null(p$model_home_win_prob), logical(1))))
ok("elapsed_sec helper: Q2 at 6:00 = 1080, OT1 at 5:00 = 2880, OT2 at 0:00 = 3480",
   identical(mod_env$game_flow_elapsed_sec(c(2L, 5L, 6L), c(360, 300, 0)), c(1080, 2880, 3480)))
end_by_p <- function(col) vapply(1:5, function(p) max(gf_pbp[[col]][gf_pbp$period_number <= p]), numeric(1))
ok("linescore labels 1-4 then OT1, and per-period points sum to the final",
   identical(unlist(gf$linescore$periods), c("1", "2", "3", "4", "OT1")) &&
     identical(as.numeric(unlist(gf$linescore$home_period_pts)), diff(c(0, end_by_p("home_score")))) &&
     identical(as.numeric(unlist(gf$linescore$away_period_pts)), diff(c(0, end_by_p("away_score")))) &&
     sum(unlist(gf$linescore$home_period_pts)) == 125 && sum(unlist(gf$linescore$away_period_pts)) == 117)
mg <- c(0, sc_rows$home_score - sc_rows$away_score)
exp_changes <- 0L; cur <- 0
for (m in mg) { s <- sign(m); if (s != 0) { if (cur != 0 && s != cur) exp_changes <- exp_changes + 1L; cur <- s } }
exp_ties <- sum(vapply(2:length(mg), function(i) mg[i] == 0 && mg[i - 1L] != 0, logical(1)))
ok("largest leads are the largest positive margin per side",
   gf$largest_lead_home == max(0, mg) && gf$largest_lead_away == max(0, -mg))
ok("lead_changes counts switches of leader (ties alone are not a change)",
   gf$lead_changes == exp_changes && exp_changes > 0L)
ok("times_tied counts the score becoming tied after tip-off",
   gf$times_tied == exp_ties && exp_ties > 0L)
gf_log <- character(0)
bad <- mod_env$build_game_flow(gf_pbp, final_home = 127L, final_away = 117L, game_id = "401909299",
                               log_fn = function(m) gf_log <<- c(gf_log, m))
ok("final score disagreeing with the box score gives NULL game_flow and logs the game",
   is.null(bad$flow) && identical(bad$reason, "reconcile") &&
     length(gf_log) == 1L && grepl("401909299", gf_log[1], fixed = TRUE))
gf_log <- character(0)
miss <- mod_env$build_game_flow(gf_pbp[0, ], final_home = 125L, final_away = 117L, game_id = "401909299",
                                log_fn = function(m) gf_log <<- c(gf_log, m))
ok("missing play-by-play gives NULL game_flow and logs the game",
   is.null(miss$flow) && identical(miss$reason, "missing_pbp") && grepl("401909299", gf_log[1], fixed = TRUE))

# export_game_details wiring: filled / missing / reconcile statuses, and serialized JSON shape.
gf_tb <- data.frame(game_id = "401909299", game_date = "2026-11-12", season = 2027L, season_type = 2L,
                    team_home_away = c("away", "home"), team_abbreviation = c("ATL", "CHI"),
                    team_score = c(117, 125), team_winner = c(FALSE, TRUE), stringsAsFactors = FALSE)
gf_dir <- file.path(tempdir(), "gbd_game_flow"); unlink(gf_dir, recursive = TRUE); dir.create(gf_dir)
gf_payload <- mod_env$build_game_detail_payload(
  game_id = "401909299", team_box_game = gf_tb,
  player_box_game = data.frame(game_id = "401909299", stringsAsFactors = FALSE)[0, , drop = FALSE],
  pbp_game = gf_pbp, log_fn = function(m) NULL)
ok("payload without a box score keeps game_flow NULL (incomplete games stay null)",
   is.null(gf_payload$data$game_flow))
js <- jsonlite::fromJSON(mod_env$serialize_game_detail_json(list(game_flow = gf)), simplifyVector = FALSE)$game_flow
ok("serialized game_flow keeps arrays and null model_home_win_prob",
   is.list(js$linescore$periods) && length(js$linescore$periods) == 5L &&
     "model_home_win_prob" %in% names(js$timeline[[1]]) && is.null(js$timeline[[1]]$model_home_win_prob))
unlink(gf_dir, recursive = TRUE)

# ------------------------------------------------------------------------------
cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
