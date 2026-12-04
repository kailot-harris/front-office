# ==============================================================================
# tests/test_live_params_export.R - live_params.json + ESPN <-> nflverse team crosswalk
# (NFL_analytics#268). Offline, base R plus jsonlite; writes only to tempdir().
#   1. crosswalk covers all 32 NFL_TEAMS, ids/abbreviations unique, LA/LAR and WAS/WSH
#   2. the validator fails on a missing team, a duplicate team, a duplicate ESPN id and an
#      unmapped / id-less schedule game (and build_team_crosswalk() stop()s on them)
#   3. every 2026 schedule game maps on both sides: the nflverse schedules cache when present
#      (local runs), and always the published matchups_current_week.json (CI has no cache)
#   4. live_params values equal the config.R / tools/elo_model.R objects (no re-typed values)
#   5. the committed JSON files agree with config.R; pipeline / gate / manifest wiring
# Run: Rscript tests/test_live_params_export.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source("export_live_params.R")
norm <- function(p) gsub("\\\\", "/", p)
xw <- NFL_ESPN_TEAM_CROSSWALK
S <- as.integer(CURRENT_SEASON)

# ---- 1. crosswalk coverage --------------------------------------------------------------
ok("LP-01 crosswalk has exactly the 32 NFL_TEAMS, each once",
   nrow(xw) == 32L && NFL_TEAM_COUNT == 32L && setequal(xw$nflverse_abbr, names(NFL_TEAMS)) && !anyDuplicated(xw$nflverse_abbr))
ok("LP-02 ESPN ids and abbreviations unique and non-blank",
   !anyDuplicated(xw$espn_team_id) && !anyDuplicated(xw$espn_abbr) && all(nzchar(xw$espn_team_id)) && all(grepl("^[0-9]+$", xw$espn_team_id)))
ok("LP-03 the known abbreviation differences: LA = LAR (id 14), WAS = WSH (id 28)",
   xw$espn_abbr[xw$nflverse_abbr == "LA"] == "LAR" && xw$espn_team_id[xw$nflverse_abbr == "LA"] == "14" &&
     xw$espn_abbr[xw$nflverse_abbr == "WAS"] == "WSH" && xw$espn_team_id[xw$nflverse_abbr == "WAS"] == "28" &&
     sum(xw$espn_abbr != xw$nflverse_abbr) == 2L)
ok("LP-04 validator passes on the real crosswalk", length(nfl_validate_team_crosswalk(xw)) == 0L)

# ---- 2. validator negative cases ----------------------------------------------------------
sched_ok <- data.frame(game_id = c("2026_01_NE_SEA", "2026_01_SF_LA"), week = 1L,
                       home_team = c("SEA", "LA"), away_team = c("NE", "SF"),
                       espn = c("401872656", "401872657"), stringsAsFactors = FALSE)
has <- function(p, pat) any(grepl(pat, p))
p <- nfl_validate_team_crosswalk(xw[xw$nflverse_abbr != "KC", ])
ok("LP-05 fails on a missing team (KC removed)", has(p, "missing from crosswalk: KC"), paste(p, collapse = "; "))
p <- nfl_validate_team_crosswalk(rbind(xw, xw[xw$nflverse_abbr == "DAL", ]))
ok("LP-06 fails on a duplicate team (DAL twice)", has(p, "duplicate nflverse_abbr: DAL"), paste(p, collapse = "; "))
x2 <- xw; x2$espn_team_id[x2$nflverse_abbr == "NYJ"] <- x2$espn_team_id[x2$nflverse_abbr == "NYG"]
p <- nfl_validate_team_crosswalk(x2)
ok("LP-07 fails on a duplicate ESPN id", has(p, "duplicate espn_team_id"), paste(p, collapse = "; "))
x3 <- xw; x3$nflverse_abbr[x3$nflverse_abbr == "LA"] <- "LAR"
p <- nfl_validate_team_crosswalk(x3)
ok("LP-08 fails on a non-nflverse abbreviation (LAR in the nflverse column)",
   has(p, "missing from crosswalk: LA") && has(p, "not in NFL_TEAMS: LAR"), paste(p, collapse = "; "))
bad_sched <- rbind(sched_ok, data.frame(game_id = "2026_01_OAK_KC", week = 1L, home_team = "KC", away_team = "OAK",
                                        espn = "401872999", stringsAsFactors = FALSE))
p <- nfl_validate_team_crosswalk(xw, schedule = bad_sched)
ok("LP-09 fails on a schedule game with an unmapped team", has(p, "unmapped team: 2026_01_OAK_KC"), paste(p, collapse = "; "))
s4 <- sched_ok; s4$espn[2] <- NA
p <- nfl_validate_team_crosswalk(xw, schedule = s4)
ok("LP-10 fails on a schedule game without an ESPN event id", has(p, "without an ESPN event id: 2026_01_SF_LA"), paste(p, collapse = "; "))
s5 <- sched_ok; s5$espn[2] <- s5$espn[1]
ok("LP-11 fails on a duplicate ESPN event id", has(nfl_validate_team_crosswalk(xw, schedule = s5), "duplicate ESPN event ids"))
ok("LP-12 build_team_crosswalk() stop()s on an unmapped game, so nothing is written",
   inherits(tryCatch(build_team_crosswalk(bad_sched), error = function(e) e), "error"))
ok("LP-13 fails on an empty schedule", has(nfl_validate_team_crosswalk(xw, schedule = sched_ok[0, ]), "no games"))

# ---- 3. the real 2026 schedule -------------------------------------------------------------
if (file.exists(CACHE_SCHEDULES)) {
  s <- .lp_load_schedule()
  p <- nfl_validate_team_crosswalk(xw, schedule = s)
  ok(sprintf("LP-14 every %d nflverse schedule game (cache) maps on both sides with an ESPN event id", S),
     nrow(s) >= 272L && length(p) == 0L, sprintf("%d games; %s", nrow(s), paste(p, collapse = "; ")))
} else {
  cat("[SKIP] LP-14 nflverse schedules cache absent (CI); LP-15 covers the published schedule\n")
}
m <- fromJSON(WEB_JSON_MATCHUPS_CURRENT_WEEK, simplifyVector = TRUE)$matchups
m <- m[m$season == S, c("game_id", "week", "home_team", "away_team")]
p <- nfl_validate_team_crosswalk(xw, schedule = m)
ok(sprintf("LP-15 every %d game in matchups_current_week.json maps on both sides", S),
   nrow(m) >= 272L && length(p) == 0L, sprintf("%d games; %s", nrow(m), paste(p, collapse = "; ")))

# ---- 4. live_params values come from the R objects ----------------------------------------
lp <- build_live_params(now = as.POSIXct("2026-12-04 06:00:00", tz = "UTC"), commit = strrep("a", 40))
ok("LP-16 sigma and home advantage are NFL_MARGIN_SIGMA / NFL_HCA (sigma 12.6)",
   identical(lp$win_probability$margin_sigma, NFL_MARGIN_SIGMA) && identical(lp$win_probability$home_field_advantage_pts, NFL_HCA) &&
     NFL_MARGIN_SIGMA == 12.6)
ok("LP-17 Elo values are the config.R / tools/elo_model.R objects",
   identical(lp$elo$k_factor, ELO_K_FACTOR) && identical(lp$elo$home_field_advantage_elo, ELO_HCA_POINTS) &&
     identical(lp$elo$mov_multiplier_c, ELO_MOV_C) && identical(lp$elo$elo_points_per_margin_pt, ELO_POINTS_PER_MARGIN_PT) &&
     identical(lp$elo$initial_rating, ELO_INITIAL_RATING) && identical(lp$elo$season_carryover, ELO_SEASON_CARRYOVER))
ok("LP-18 model version, QB penalty, game minutes, schema version from config.R",
   lp$model_version == paste0(NFL_PREGAME_MODEL_ID, "@aaaaaaaaaaaa") && identical(lp$qb_injury_rating_penalty_pts, QB_INJURY_RATING_PENALTY_PTS) &&
     identical(lp$game_minutes, NFL_GAME_MINUTES) && identical(lp$schema_version, LIVE_PARAMS_SCHEMA_VERSION) &&
     lp$generated_at == "2026-12-04T06:00:00Z" && names(lp)[1] == "generated_at")
src <- readLines("export_live_params.R", warn = FALSE)
code <- sub("#.*$", "", src)
code <- code[!grepl('^\\s*(formula|mov_multiplier_formula|update_formula|[a-z_]+ = ")', code)]
ok("LP-19 export_live_params.R re-types no model figure (no 12.6, 1.93, 28, 48, 2.2, 25, 1500, 1.6)",
   !any(grepl("\\b(12\\.6|1\\.93|28|48|2\\.2|25|1500|1\\.6)\\b", code)))

# Round trip through the real writer into a temp dir.
tmp <- tempfile("lp_"); dir.create(tmp)
run_export_live_params(file.path(tmp, "lp.json"), file.path(tmp, "xw.json"), schedule = sched_ok)
rt <- fromJSON(file.path(tmp, "lp.json"), simplifyVector = FALSE)
rx <- fromJSON(file.path(tmp, "xw.json"), simplifyVector = FALSE)
ok("LP-20 written JSON keeps full precision (season_carryover) and sigma 12.6",
   abs(rt$elo$season_carryover - ELO_SEASON_CARRYOVER) < 1e-12 && rt$win_probability$margin_sigma == 12.6)
ok("LP-21 written crosswalk maps SF@LA to ESPN 25 @ 14 and event 401872657",
   { g <- Filter(function(z) z$game_id == "2026_01_SF_LA", rx$games)[[1]]
     g$espn_event_id == "401872657" && g$home_espn_team_id == "14" && g$away_espn_team_id == "25" && g$home_espn_abbr == "LAR" })

# ---- 5. committed files and wiring ---------------------------------------------------------
if (file.exists(WEB_JSON_LIVE_PARAMS) && file.exists(WEB_JSON_TEAM_CROSSWALK)) {
  pub <- fromJSON(WEB_JSON_LIVE_PARAMS, simplifyVector = FALSE)
  pxw <- fromJSON(WEB_JSON_TEAM_CROSSWALK, simplifyVector = TRUE)
  ok("LP-22 published live_params.json agrees with config.R",
     pub$win_probability$margin_sigma == NFL_MARGIN_SIGMA && pub$win_probability$home_field_advantage_pts == NFL_HCA &&
       pub$elo$k_factor == ELO_K_FACTOR && pub$elo$mov_multiplier_c == ELO_MOV_C && pub$model$id == NFL_PREGAME_MODEL_ID)
  ok("LP-23 published crosswalk: 32 teams equal to config.R, all games mapped",
     pxw$team_count == 32L && setequal(paste(pxw$teams$nflverse_abbr, pxw$teams$espn_abbr, pxw$teams$espn_team_id),
                                       paste(xw$nflverse_abbr, xw$espn_abbr, xw$espn_team_id)) &&
       nrow(pxw$games) == pxw$schedule_check$games_checked && length(pxw$schedule_check$unmapped_games) == 0L &&
       all(pxw$games$home_team %in% xw$nflverse_abbr) && all(pxw$games$away_team %in% xw$nflverse_abbr) &&
       !anyDuplicated(pxw$games$espn_event_id))
} else ok("LP-22/23 published files exist", FALSE)
pipe <- paste(readLines("run_full_pipeline.R", warn = FALSE), collapse = "\n")
ok("LP-24 pipeline stage calls run_export_live_params with WEB_LIVE_LAYER_FILES as output",
   grepl('run_stage("export_live_params.R"', pipe, fixed = TRUE) && grepl('call_fn = "run_export_live_params"', pipe, fixed = TRUE) &&
     grepl("output = WEB_LIVE_LAYER_FILES", pipe, fixed = TRUE))
ok("LP-25 both files are WEB_DATA_FILES members (publish gate) under web/public/data",
   all(WEB_LIVE_LAYER_FILES %in% WEB_DATA_FILES) &&
     identical(norm(WEB_LIVE_LAYER_FILES), c("web/public/data/live_params.json", "web/public/data/nfl_team_crosswalk.json")))
Sys.setenv(NFL_SKIP_MANIFEST_AUTORUN = "1"); source(file.path("tools", "write_data_manifest.R"))
man <- fromJSON(file.path(WEB_DATA_DIR, "data_manifest.json"), simplifyVector = FALSE)
ok("LP-26 manifest specs and data_manifest.json list both files as live, builder export_live_params.R",
   all(c("live_params.json", "nfl_team_crosswalk.json") %in% names(DATA_MANIFEST_SPECS)) &&
     all(vapply(c("live_params.json", "nfl_team_crosswalk.json"), function(f)
       identical(man$datasets[[f]]$builder, "export_live_params.R") && identical(man$datasets[[f]]$lifecycle, "live"), TRUE)))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
