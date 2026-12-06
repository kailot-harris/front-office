# ==============================================================================
# tests/test_live_params_export.R (NBA_analytics#350)
#
#   1. live_params.json values equal the config.R / R/elo.R objects they name,
#      and tools/export_live_params.R types none of them.
#   2. NBA_TEAM_CROSSWALK covers all 30 teams exactly once, agrees with the
#      repo's ESPN conventions (build_game_details.R ESPN_ABBR_FIXUPS,
#      team_name_resolver.R, load_embeddings.R's ESPN id table), and
#      validate_team_crosswalk() fails on any missing or duplicate team.
#   3. Both files are WEB_DATA_FILES members, listed in the manifest spec and
#      exported by a run_full_pipeline.R stage; the committed files match.
#
# Usage: Rscript tests/test_live_params_export.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L
checks   <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
fails <- function(expr) inherits(tryCatch({ force(expr); NULL }, error = function(e) e), "error")

Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
lp_env <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "tools", "export_live_params.R"), envir = lp_env)
src <- lp_env$lp_load_sources(REPO_ROOT)

# ---- 1. live_params ----------------------------------------------------------
now <- as.POSIXct("2026-12-04 12:00:00", tz = "UTC")
lp <- lp_env$build_live_params(src, now)
ok("margin_sigma is config.R MARGIN_SIGMA (11.8)",
   identical(lp$win_probability$margin_sigma, src$MARGIN_SIGMA) && lp$win_probability$margin_sigma == 11.8)
ok("home_court_points is config.R HCA_POINTS", identical(lp$win_probability$home_court_points, src$HCA_POINTS))
ok("possession term inputs are config.R LIVE_POINTS_PER_POSSESSION / LIVE_OFFENSIVE_REBOUND_RATE",
   identical(lp$win_probability$points_per_possession, src$LIVE_POINTS_PER_POSSESSION) &&
     identical(lp$win_probability$offensive_rebound_rate, src$LIVE_OFFENSIVE_REBOUND_RATE))
ok("model_version is config.R MODEL_VERSION", identical(lp$model_version, src$MODEL_VERSION))
ok("Elo k / home / mean / carry / scale / points-per-margin are R/elo.R objects",
   identical(lp$elo$k, src$ELO_K) && identical(lp$elo$home_advantage, src$ELO_HOME_ADV) &&
     identical(lp$elo$mean, src$ELO_MEAN) && identical(lp$elo$season_carry, src$ELO_CARRY) &&
     identical(lp$elo$logistic_scale, src$ELO_LOGISTIC_SCALE) &&
     identical(lp$elo$points_per_margin_point, src$ELO_POINTS_PER_MARGIN_POINT))
mm <- lp$elo$mov_multiplier
ok("MOV multiplier constants are R/elo.R objects",
   identical(mm$offset, src$ELO_MOV_OFFSET) && identical(mm$exponent, src$ELO_MOV_EXPONENT) &&
     identical(mm$base, src$ELO_MOV_BASE) && identical(mm$elo_diff_coef, src$ELO_MOV_ELO_DIFF_COEF))
ok("exported MOV constants reproduce elo_mov_multiplier()",
   isTRUE(all.equal((abs(-12) + mm$offset)^mm$exponent / (mm$base + mm$elo_diff_coef * 85),
                    src$elo_mov_multiplier(-12, 85))))
ok("schema_version and UTC generated_at present",
   identical(lp$schema_version, "1.0") && identical(lp$generated_at, "2026-12-04T12:00:00Z"))
ok("every source_objects entry names an existing object",
   all(vapply(lp$source_objects, function(s) exists(sub("^.* ", "", s), envir = src, inherits = FALSE), logical(1))))
code <- readLines(file.path(REPO_ROOT, "tools", "export_live_params.R"), warn = FALSE)
code <- sub("#.*$", "", code)
ok("export script types none of the constant values",
   !any(grepl("11\\.8|2\\.4\\b|\\b0\\.75\\b|\\b0\\.006\\b|\\b7\\.5\\b|\\b1500\\b|\\b400\\b|\"5\\.0\"", code)))

# ---- 2. crosswalk -------------------------------------------------------------
cw <- src$NBA_TEAM_CROSSWALK
teams <- src$ROTATION_ALL_TEAMS
ok("crosswalk validates against ROTATION_ALL_TEAMS", isTRUE(lp_env$validate_team_crosswalk(cw, teams)))
ok("crosswalk has 30 rows", nrow(cw) == 30L)
ok("validate fails on a missing team", fails(lp_env$validate_team_crosswalk(cw[-5, ], teams)))
dup <- cw; dup$team[2] <- dup$team[1]
ok("validate fails on a duplicate team", fails(lp_env$validate_team_crosswalk(dup, teams)))
dup_id <- cw; dup_id$espn_id[3] <- dup_id$espn_id[4]
ok("validate fails on a duplicate ESPN id", fails(lp_env$validate_team_crosswalk(dup_id, teams)))
dup_ab <- cw; dup_ab$espn_abbr[3] <- dup_ab$espn_abbr[4]
ok("validate fails on a duplicate ESPN abbreviation", fails(lp_env$validate_team_crosswalk(dup_ab, teams)))
extra <- rbind(cw, data.frame(team = "SEA", espn_id = "99", espn_abbr = "SEA", short_display_name = "SuperSonics"))
ok("validate fails on an unknown 31st team", fails(lp_env$validate_team_crosswalk(extra, teams)))
blank <- cw; blank$espn_id[7] <- ""
ok("validate fails on an empty ESPN id", fails(lp_env$validate_team_crosswalk(blank, teams)))

gbd_env <- new.env(parent = globalenv())
old <- setwd(tempdir())
invisible(capture.output(source(file.path(REPO_ROOT, "build_game_details.R"), local = gbd_env)))
setwd(old)
ok("canonical_nba_abbr(espn_abbr) == team for all 30 (build_game_details.R ESPN_ABBR_FIXUPS)",
   identical(gbd_env$canonical_nba_abbr(cw$espn_abbr), cw$team))

rn_env <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "team_name_resolver.R"), envir = rn_env)
ok("short_display_name set equals NBA_CANONICAL_NICKNAMES",
   setequal(cw$short_display_name, rn_env$NBA_CANONICAL_NICKNAMES))
ok("resolve_team_name(team) == short_display_name for all 30",
   identical(rn_env$resolve_team_name(cw$team), cw$short_display_name))

emb <- readLines(file.path(REPO_ROOT, "load_embeddings.R"), warn = FALSE)
rows <- regmatches(emb, regexpr("^\\s*[0-9]+L,\\s*\"[^\"]+\",\\s*\"[A-Z]+\"", emb))
emb_tab <- do.call(rbind, lapply(rows, function(r) {
  p <- regmatches(r, gregexpr("[0-9]+L|\"[^\"]+\"", r))[[1]]
  data.frame(id = sub("L$", "", p[1]), name = gsub("\"", "", p[2]), abbr = gsub("\"", "", p[3]))
}))
m <- merge(cw, emb_tab, by.x = "espn_id", by.y = "id")
ok("ESPN ids/abbrs/names match load_embeddings.R's ESPN table (30 joins)",
   nrow(m) == 30L && identical(m$espn_abbr, m$abbr) && identical(m$short_display_name, m$name))

# ---- 3. registration + committed files ----------------------------------------
ok("both files are WEB_DATA_FILES members",
   all(c(src$WEB_JSON_LIVE_PARAMS, src$WEB_JSON_TEAM_CROSSWALK) %in% src$WEB_DATA_FILES))
dm_env <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "tools", "write_data_manifest.R"), envir = dm_env)
ok("both files are in the manifest spec with builder export_live_params.R",
   identical(dm_env$DM_SPEC[["live_params.json"]]$builder, "export_live_params.R") &&
     identical(dm_env$DM_SPEC[["team_crosswalk.json"]]$builder, "export_live_params.R"))
pipe <- readLines(file.path(REPO_ROOT, "run_full_pipeline.R"), warn = FALSE)
ok("run_full_pipeline.R runs tools/export_live_params.R as a stage",
   any(grepl("run_stage\\(\"tools/export_live_params.R\"", pipe)))
ok("pipeline banner reads MODEL_VERSION", any(grepl("ENGINE v%s STARTED", pipe, fixed = TRUE)))

lp_file <- jsonlite::fromJSON(src$WEB_JSON_LIVE_PARAMS, simplifyVector = FALSE)
cw_file <- jsonlite::fromJSON(src$WEB_JSON_TEAM_CROSSWALK, simplifyVector = FALSE)
have_pv_caches <- file.exists(file.path("cache", "rapm_ratings.rds")) &&
  file.exists(file.path("cache", "nba_player_box_2027.rds"))
strip <- function(x) {
  x$generated_at <- NULL
  if (!have_pv_caches) x$player_values <- NULL
  x
}
norm <- function(x) jsonlite::fromJSON(lp_env$.lp_json_text(x), simplifyVector = FALSE)
ok("committed live_params.json matches a fresh build", identical(strip(lp_file), strip(norm(lp))))
ok("committed live_params.json carries valid player_values block",
   is.list(lp_file$player_values) &&
     is.numeric(lp_file$player_values$n_players) &&
     lp_file$player_values$n_players > 0L &&
     identical(lp_file$player_values$attenuation, src$LIVE_INJURY_ATTENUATION))
ok("committed team_crosswalk.json matches a fresh build",
   identical(strip(cw_file), strip(norm(lp_env$build_team_crosswalk(src, now)))))
ok("committed crosswalk lists 30 distinct teams",
   length(cw_file$teams) == 30L && !anyDuplicated(vapply(cw_file$teams, `[[`, "", "team")))

cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
