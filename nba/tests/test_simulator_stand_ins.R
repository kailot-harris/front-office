# ==============================================================================
# tests/test_simulator_stand_ins.R
#
# Regression coverage for issue #283: no unlabelled stand-in reaches
# projections_season_*.json or playoff_series_matchups.json.
#
#   1. season_simulator.R: no "F" position default or synthetic player_id;
#      position/player_id come from the roster cache or are NA (null).
#   2. Missing variant inputs (bottom-up, RAPM, shot quality, similarity matrix)
#      publish null with a reason, are left out of that team's ensemble, and the
#      remaining weights are renormalised to 1. check_provenance() gates.
#   3. The placeholder player pool is gone: no real rotation -> no players.
#   4. playoff_simulator.R flags median-filled / unweighted tactical inputs.
#   5. shot_quality_engine.R stamps xfg_method truthfully with the prior-bin count.
#   6. xpoints_engine.R and live_calibration.R are deleted.
#
# Helper functions are evaluated straight from the scripts (parse + eval of the
# named definitions only). The end-to-end cases run season_simulator.R in a temp
# directory with fixture caches, so nothing under web/public/data is touched.
#
# Usage: Rscript tests/test_simulator_stand_ins.R
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (file.exists(file.path(base, "season_simulator.R"))) {
    normalizePath(base, winslash = "/", mustWork = FALSE)
  } else if (file.exists(file.path(base, "..", "season_simulator.R"))) {
    normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  } else {
    getwd()
  }
})

cat("=== Simulator stand-in tests (#283) ===\n")

`%||%` <- function(a, b) if (is.null(a)) b else a

n_fail <- 0L
check <- function(name, expr) {
  ok <- tryCatch(isTRUE(expr), error = function(e) {
    cat(sprintf("    error: %s\n", conditionMessage(e)))
    FALSE
  })
  cat(sprintf("  %s: %s\n", if (ok) "PASS" else "FAIL", name))
  if (!ok) n_fail <<- n_fail + 1L
  invisible(ok)
}

# Evaluate only the named top-level assignments of a script into an environment.
load_defs <- function(path, names) {
  env <- new.env(parent = globalenv())
  for (e in parse(path)) {
    if (is.call(e) && identical(e[[1]], as.name("<-")) && is.name(e[[2]]) &&
        as.character(e[[2]]) %in% names) {
      eval(e, envir = env)
    }
  }
  missing <- setdiff(names, ls(env))
  if (length(missing)) stop("definitions not found in ", path, ": ", paste(missing, collapse = ", "))
  env
}

season_path  <- file.path(REPO_ROOT, "season_simulator.R")
playoff_path <- file.path(REPO_ROOT, "playoff_simulator.R")
sq_path      <- file.path(REPO_ROOT, "shot_quality_engine.R")
season_src   <- paste(readLines(season_path, warn = FALSE), collapse = "\n")

# ------------------------------------------------------------------------------
# 1. Static checks
# ------------------------------------------------------------------------------
check("season_simulator.R has no \"F\" position default", !grepl('"F"', season_src, fixed = TRUE))
check("season_simulator.R has no row_number() player id", !grepl('paste0(team, "_", row_number())', season_src, fixed = TRUE))
check("season_simulator.R has no flat 0.2 similarity matrix", !grepl("matrix(0.2", season_src, fixed = TRUE))
check("season_simulator.R has no placeholder player pool", !grepl('"Player", rep(1:11', season_src, fixed = TRUE))
check("xpoints_engine.R is deleted", !file.exists(file.path(REPO_ROOT, "xpoints_engine.R")))
check("live_calibration.R is deleted", !file.exists(file.path(REPO_ROOT, "live_calibration.R")))
for (f in c("prediction_accuracy_logger.R", "roster_bottom_up_engine.R")) {
  check(sprintf("%s no longer sources live_calibration.R", f),
        !any(grepl("live_calibration", readLines(file.path(REPO_ROOT, f), warn = FALSE), fixed = TRUE)))
}

# ------------------------------------------------------------------------------
# 2. season_simulator.R helpers
# ------------------------------------------------------------------------------
ss <- load_defs(season_path, c(
  "VARIANT_KEYS", "ENSEMBLE_BASE_WEIGHTS", "ROTATION_SIZE", "center_available",
  "team_ensemble_weights", "team_variant_draws", "check_provenance", "gate_input",
  "select_real_rotation", "attach_roster_ids"
))

rm4 <- function(rows) {
  m <- matrix(1, nrow = rows, ncol = 4, dimnames = list(paste0("T", seq_len(rows)), ss$VARIANT_KEYS))
  m
}

local({
  m <- rm4(3)
  m[2, "rapm"] <- NA
  m[3, c("bottom_up", "shot_fatigue", "embeddings")] <- NA
  w <- ss$team_ensemble_weights(m)
  check("weight renormalisation: every team's weights sum to 1", all(abs(rowSums(w) - 1) < 1e-12))
  check("weight renormalisation: full team keeps the exact base weights",
        identical(unname(w[1, ]), unname(ss$ENSEMBLE_BASE_WEIGHTS)))
  check("weight renormalisation: missing RAPM -> 0.35/0.75, 0, 0.2/0.75, 0.2/0.75",
        isTRUE(all.equal(unname(w[2, ]), c(0.35, 0, 0.2, 0.2) / 0.75)))
  check("weight renormalisation: RAPM-only team -> RAPM weight 1",
        isTRUE(all.equal(unname(w[3, ]), c(0, 1, 0, 0))))
  m0 <- rm4(1); m0[1, ] <- NA
  check("weight renormalisation: team with no variant gets all-zero weights",
        all(ss$team_ensemble_weights(m0) == 0))

  set.seed(1)
  run_draw <- sample(1:4, 2000, replace = TRUE, prob = ss$ENSEMBLE_BASE_WEIGHTS)
  u <- runif(2000)
  draws <- ss$team_variant_draws(w, run_draw, u)
  check("ensemble draws: a full team uses the league-wide draw", identical(as.integer(draws[1, ]), as.integer(run_draw)))
  check("ensemble draws: a team never draws a variant it lacks", !any(draws[2, ] == 2L) && all(draws[3, ] == 2L))
  check("ensemble draws: draw shares follow the renormalised weights",
        abs(mean(draws[2, ] == 1L) - 0.35 / 0.75) < 0.04)
})

check("center_available: NA stays NA and the rest centre on their own mean",
      identical(ss$center_available(c(1, NA, 3)), c(-1, NA, 1)))

local({
  res_syn <- suppressMessages(ss$gate_input(data.frame(data_source = "SYNTHETIC_FALLBACK"), "x"))
  res_uns <- suppressMessages(ss$gate_input(data.frame(a = 1), "x"))
  res_uns_ok <- suppressMessages(ss$gate_input(data.frame(a = 1), "x", require_stamp = FALSE))
  res_real <- suppressMessages(ss$gate_input(data.frame(data_source = "hoopR"), "x"))
  check("check_provenance gate: SYNTHETIC input is rejected with a reason", !res_syn$ok && grepl("synthetic", res_syn$reason))
  check("check_provenance gate: unstamped input is rejected when a stamp is required", !res_uns$ok)
  check("check_provenance gate: unstamped standings pass when no stamp is expected", res_uns_ok$ok && res_uns_ok$status == "unstamped")
  check("check_provenance gate: real input passes", res_real$ok)
})

local({
  rot <- tibble(
    player_name = c("A One", "A Two", "A Rookie", "B One"),
    team = c("AAA", "AAA", "AAA", "BBB"),
    avg_min = c(30, 20, 25, 10),
    data_source = c("REAL_CURRENT_SEASON", "REAL_HISTORICAL_FALLBACK", "ROOKIE_BENCH_PRIOR", "SYNTHETIC_FALLBACK")
  )
  sel <- ss$select_real_rotation(rot, rotation_size = 2)
  check("placeholder pool: only REAL_* rows are projected", all(grepl("^REAL_", sel$data_source)))
  check("placeholder pool: a team with no real player has no rows", !"BBB" %in% sel$team)
  check("placeholder pool: a dropped placeholder lets the next real player in", setequal(sel$player_name, c("A One", "A Two")))
  check("placeholder pool: no rotation table -> zero rows", nrow(ss$select_real_rotation(NULL) %||% tibble()) == 0)

  roster <- tibble(player_name = c("A One", "A Two", "Dup Name", "Dup Name"),
                   position = c("G", "C", "F", "G"), player_id = c(11L, 12L, 13L, 14L))
  players <- tibble(player_name = c("A One", "a two", "Dup Name", "Nobody Here"), team = "AAA")
  out <- ss$attach_roster_ids(players, roster)
  check("position/player_id: matched names take the roster's values",
        identical(out$position[1:2], c("G", "C")) && identical(out$player_id[1:2], c("11", "12")))
  check("position/player_id: unknown or ambiguous names are NA, never \"F\" or a made-up id",
        all(is.na(out$position[3:4])) && all(is.na(out$player_id[3:4])))
  out2 <- ss$attach_roster_ids(players, NULL)
  check("position/player_id: no roster cache -> all NA", all(is.na(out2$position)) && all(is.na(out2$player_id)))
})

# ------------------------------------------------------------------------------
# 3. season_simulator.R end to end on fixture caches (temp directory)
# ------------------------------------------------------------------------------
TEAMS <- c("ATL", "BOS", "NOP", "CHI", "CLE", "DAL", "DEN", "DET", "GSW", "HOU",
           "IND", "LAC", "LAL", "MIA", "MIL", "MIN", "BKN", "NYK", "ORL", "PHI",
           "PHX", "POR", "SAC", "SAS", "OKC", "UTA", "WAS", "TOR", "MEM", "CHA")
NAMES <- c("Hawks", "Celtics", "Pelicans", "Bulls", "Cavaliers", "Mavericks", "Nuggets",
           "Pistons", "Warriors", "Rockets", "Pacers", "Clippers", "Lakers", "Heat", "Bucks",
           "Timberwolves", "Nets", "Knicks", "Magic", "76ers", "Suns", "Trail Blazers", "Kings",
           "Spurs", "Thunder", "Jazz", "Wizards", "Raptors", "Grizzlies", "Hornets")

write_fixtures <- function(dir, standings = TRUE, rapm = TRUE, sq = TRUE, sim = TRUE,
                           rapm_short_team = NULL, standings_drop_team = NULL,
                           sq_source = "hoopR season 2026") {
  cache <- file.path(dir, "cache")
  dir.create(cache, recursive = TRUE, showWarnings = FALSE)
  set.seed(7)
  if (standings) {
    df_st <- data.frame(Team = NAMES, Net_Rating = round(seq(-8, 8, length.out = 30), 2))
    if (!is.null(standings_drop_team)) {
      drop_name <- NAMES[match(standings_drop_team, TEAMS)]
      df_st <- df_st[df_st$Team != drop_name, , drop = FALSE]
    }
    saveRDS(df_st, file.path(cache, "projected_30_team_standings.rds"))
  }
  if (rapm) {
    r <- expand.grid(i = 1:8, team = TEAMS, stringsAsFactors = FALSE)
    r$total_rapm <- round(rnorm(nrow(r), 0, 2), 2)
    r$data_source <- "hoopR::load_nba_stats_possessions (2025-26)"
    r$season_label <- "2025-26"
    if (!is.null(rapm_short_team)) r <- r[!(r$team == rapm_short_team & r$i > 3), ]
    saveRDS(r, file.path(cache, "rapm_ratings.rds"))
  }
  if (sq) {
    saveRDS(data.frame(team = TEAMS, regression_edge_pts = round(rnorm(30), 2),
                       data_source = sq_source, source_seasons = "2026",
                       xfg_method = "empirical_league_baseline_with_parametric_prior_bins",
                       xfg_prior_bins = 9L),
            file.path(cache, "team_shot_quality.rds"))
  }
  if (sim) {
    m <- matrix(runif(30 * 30, -0.5, 1), 30, 30, dimnames = list(1:30, 1:30))
    diag(m) <- 1
    write.csv(m, file.path(dir, "team_similarity_matrix.csv"))
  }
}

run_season <- function(..., config = NULL) {
  dir <- tempfile("season_sim_")
  dir.create(dir)
  write_fixtures(dir, ...)
  file.copy(season_path, file.path(dir, "season_simulator.R"))
  # The simulator sources the ZS-1 helpers from R/ (front-office#383).
  dir.create(file.path(dir, "R"))
  file.copy(file.path(dirname(season_path), "R", c("standard_scores.R", "projection_standard_scores.R", "projection_outliers.R", "season_schedule.R",
                                                         "atomic_write.R", "rebuild_record.R")),
            file.path(dir, "R"))
  if (!is.null(config)) writeLines(config, file.path(dir, "config.R"))
  rscript <- file.path(R.home("bin"), "Rscript")
  old <- setwd(dir)
  on.exit(setwd(old), add = TRUE)
  log <- suppressWarnings(system2(rscript, "season_simulator.R", stdout = TRUE, stderr = TRUE))
  status <- attr(log, "status") %||% 0L
  out <- list(status = status, log = log, dir = dir)
  web <- file.path(dir, "web", "public", "data")
  if (status == 0L) {
    out$teams <- fromJSON(file.path(web, "projections_season_teams.json"), simplifyVector = FALSE)
    out$players <- fromJSON(file.path(web, "projections_season_players.json"), simplifyVector = FALSE)
    out$meta <- fromJSON(file.path(web, "projections_models_metadata.json"), simplifyVector = FALSE)
  }
  out
}
all_null <- function(teams, field) all(vapply(teams, function(t) is.null(t[[field]]), logical(1)))
none_null <- function(teams, field) all(vapply(teams, function(t) !is.null(t[[field]]), logical(1)))

cat("  -- running season_simulator.R on fixture caches (several runs) --\n")

full <- run_season()
check("e2e full inputs: run succeeds", full$status == 0L)
check("e2e full inputs: every variant published, no reasons",
      none_null(full$teams, "variant_rapm_mean_wins") &&
        all_null(full$teams, "variant_rapm_unavailable_reason"))
check("e2e full inputs: no real rotation -> player projections empty (no placeholder pool)",
      length(full$players) == 0L)
check("e2e full inputs: metadata gives the reason for the empty player projections",
      length(full$meta$players_unavailable) == 30L &&
        all(nzchar(vapply(full$meta$players_unavailable, `[[`, "", "reason"))))
check("e2e full inputs: metadata carries the shot-quality xfg method and prior-bin count",
      full$meta$models$variant_shot_fatigue$xfg_prior_bins == 9L)

# Rebuild record (NBA_analytics#583): the simulator notes its three undated files,
# only after its own publish contract passed. This config.R stands in for the real one.
rr_config <- c('CACHE_DIR <- file.path(getwd(), "cache")',
               'WEB_DATA_DIR <- file.path(getwd(), "web", "public", "data")',
               'source("R/atomic_write.R"); source("R/rebuild_record.R")')
rr_read <- function(run) {
  p <- file.path(run$dir, "cache", "rebuild_record.json")
  if (file.exists(p)) names(fromJSON(p, simplifyVector = FALSE)$files) else character(0)
}
check("e2e rebuild record: a run without the helper says so in a line gate assertion D reports",
      sum(grepl(">>> [WARN] season_simulator.R: R/rebuild_record.R is not loaded", full$log, fixed = TRUE)) == 1L)
old_rr <- Sys.getenv("NBA_REBUILD_RECORD", NA); Sys.unsetenv("NBA_REBUILD_RECORD")
noted <- run_season(config = rr_config)
check("e2e rebuild record: a good run notes exactly the three undated projection files",
      noted$status == 0L &&
        setequal(rr_read(noted), c("projections_season_teams.json", "projections_season_players.json",
                                   "projections_season_players.standard_scores.json")))
# Break the contract: the published teams file differs from the cache copy.
broken <- run_season(config = c(rr_config,
  'write_json <- function(x, path, ...) jsonlite::write_json(if (grepl("web/public/data/projections_season_teams[.]json$", path)) list() else x, path, ...)'))
check("e2e rebuild record: a run that fails its publish contract notes nothing",
      broken$status != 0L && any(grepl("Projection publish contract failed", broken$log)) &&
        length(rr_read(broken)) == 0L)
if (!is.na(old_rr)) Sys.setenv(NBA_REBUILD_RECORD = old_rr)

no_rapm <- run_season(rapm = FALSE)
check("e2e RAPM missing: variant_rapm_* null with a reason for every team",
      no_rapm$status == 0L && all_null(no_rapm$teams, "variant_rapm_mean_wins") &&
        all(vapply(no_rapm$teams, function(t) grepl("rapm_ratings.rds missing", t$variant_rapm_unavailable_reason), logical(1))))
check("e2e RAPM missing: metadata says not run and weights renormalise to 1",
      isFALSE(no_rapm$meta$models$variant_rapm$available) &&
        is.null(no_rapm$meta$models$ensemble$weights$variant_rapm) &&
        abs(sum(unlist(no_rapm$meta$models$ensemble$weights)) - 1) < 1e-3)
check("e2e RAPM missing: ensemble description no longer lists RAPM",
      !grepl("RAPM", no_rapm$meta$models$ensemble$description))

short <- run_season(rapm_short_team = "BOS")
bos <- Filter(function(t) t$team == "BOS", short$teams)[[1]]
check("e2e RAPM short for one team: that team's RAPM fields are null with a reason",
      short$status == 0L && is.null(bos$variant_rapm_mean_wins) && grepl("5 needed", bos$variant_rapm_unavailable_reason))
check("e2e RAPM short for one team: other teams keep RAPM",
      none_null(Filter(function(t) t$team != "BOS", short$teams), "variant_rapm_mean_wins"))
ov <- short$meta$models$ensemble$team_overrides$BOS
check("e2e RAPM short for one team: metadata team override leaves RAPM out, weights sum to 1",
      !is.null(ov) && is.null(ov$weights$variant_rapm) && !is.null(ov$left_out$variant_rapm) &&
        abs(sum(unlist(ov$weights)) - 1) < 1e-3)

syn_sq <- run_season(sq_source = "SYNTHETIC_FALLBACK")
check("e2e shot quality stamped synthetic: provenance gate drops the shot/fatigue variant",
      syn_sq$status == 0L && all_null(syn_sq$teams, "variant_shot_fatigue_mean_wins") &&
        all(vapply(syn_sq$teams, function(t) grepl("synthetic", t$variant_shot_fatigue_unavailable_reason), logical(1))))
no_sq <- run_season(sq = FALSE)
check("e2e shot quality missing: shot/fatigue variant null with a reason, not zero-filled",
      no_sq$status == 0L && all_null(no_sq$teams, "variant_shot_fatigue_mean_wins") &&
        isFALSE(no_sq$meta$models$variant_shot_fatigue$available))

no_sim <- run_season(sim = FALSE)
check("e2e similarity matrix missing: embeddings variant null with a reason (no flat matrix)",
      no_sim$status == 0L && all_null(no_sim$teams, "variant_embeddings_mean_wins") &&
        all(vapply(no_sim$teams, function(t) grepl("team_similarity_matrix.csv missing", t$variant_embeddings_unavailable_reason), logical(1))))
check("e2e similarity matrix missing: metadata does not claim 16-D embeddings",
      !grepl("16-D", no_sim$meta$models$variant_embeddings$name) &&
        !grepl("16-D", no_sim$meta$models$variant_embeddings$description))

no_bu <- run_season(standings = FALSE)
check("e2e bottom-up missing: bottom-up and the two variants built on it are null",
      no_bu$status == 0L && all_null(no_bu$teams, "variant_bottom_up_mean_wins") &&
        all_null(no_bu$teams, "variant_shot_fatigue_mean_wins") &&
        all_null(no_bu$teams, "variant_embeddings_mean_wins"))
check("e2e bottom-up missing: ensemble is RAPM alone with weight 1",
      identical(names(no_bu$meta$models$ensemble$weights), "variant_rapm") &&
        abs(no_bu$meta$models$ensemble$weights$variant_rapm - 1) < 1e-9)

none <- run_season(standings = FALSE, rapm = FALSE)
check("e2e no input for any team: the stage refuses to publish",
      none$status != 0L && any(grepl("Refusing to publish", none$log)))

one_only <- run_season(standings_drop_team = "BOS")
bos_one <- Filter(function(t) t$team == "BOS", one_only$teams)[[1]]
bos_ens_rtg <- readRDS(file.path(one_only$dir, "cache", "ensemble_team_ratings.rds"))
bos_rtg_val <- bos_ens_rtg$ensemble_net_rating[bos_ens_rtg$team == "BOS"]
ov_one <- one_only$meta$models$ensemble$team_overrides$BOS
check("e2e one team has only RAPM (1 real variant): finite blended rating and weights renormalised to 1",
      one_only$status == 0L && length(bos_rtg_val) == 1L && is.finite(bos_rtg_val) &&
        is.finite(bos_one$ensemble_mean_wins) &&
        !is.null(ov_one) && identical(names(ov_one$weights), "variant_rapm") &&
        abs(ov_one$weights$variant_rapm - 1) < 1e-9)

one_none <- run_season(standings_drop_team = "BOS", rapm_short_team = "BOS")
check("e2e one team has all four variants NA: the stage stops and names the team",
      one_none$status != 0L && any(grepl("Refusing to publish", one_none$log)) &&
        any(grepl("\\bBOS\\b", one_none$log)))

# ------------------------------------------------------------------------------
# 4. playoff_simulator.R tactical-input fill flags
# ------------------------------------------------------------------------------
ps <- load_defs(playoff_path, c("weighted_mean_safe", "scale_rating", "compute_empirical_tactical_ratings"))

local({
  sr <- suppressWarnings(ps$scale_rating(c(1, NA, 3), 0, 100, "m"))
  check("playoff scale_rating: a median-filled team is flagged league_median",
        identical(attr(sr, "filled"), c(NA, "league_median", NA)))
  wm <- ps$weighted_mean_safe(c(1, 3), c(NA, NA))
  check("playoff weighted_mean_safe: falling back to the unweighted mean is labelled",
        identical(attr(wm, "method"), "unweighted_mean") && wm == 2)

  mk_dna <- function(team, mpg) {
    d <- data.frame(team = rep(team, 2), projMpg = mpg)
    d$skillVector <- data.frame(pullup_3p = c(50, 60), drive_ast = c(40, 70), rim_protection = c(30, 20))
    d$categoryScores <- data.frame(finishing = c(55, 65), rebounding = c(45, 35))
    d
  }
  dna <- rbind(mk_dna("AAA", c(30, 20)), mk_dna("BBB", c(NA, NA)))
  def <- data.frame(team = c("AAA", "BBB", "CCC"), dRapm = c(1, -1, 0.5),
                    versatilityScore = c(60, 50, 40), projMpg = c(30, 30, 30))
  sb <- data.frame(totalClutchFga = c(10, 10))
  sb$rim <- data.frame(fgm = c(3, 2)); sb$mid <- data.frame(fgm = c(1, 1)); sb$three <- data.frame(fgm = c(1, 2))
  clutch <- data.frame(team = c("AAA", "BBB"))
  clutch$shotBreakdown <- sb
  tr <- suppressWarnings(ps$compute_empirical_tactical_ratings(c("AAA", "BBB", "CCC"), dna, def, clutch))
  filled <- attr(tr, "filled")
  check("playoff tactical flags: a team with every input measured has an empty flag",
        length(filled$AAA) == 0L)
  check("playoff tactical flags: unweighted DNA aggregate is named per rating",
        identical(filled$BBB$perimeterCreation, "unweighted_mean") &&
          identical(filled$BBB$interiorDominance, "unweighted_mean"))
  check("playoff tactical flags: a team with no DNA/clutch rows is flagged league_median",
        identical(filled$CCC$perimeterCreation, "league_median") &&
          identical(filled$CCC$clutchExecution, "league_median") &&
          is.null(filled$CCC$switchability))
  check("playoff tactical flags: serialise as {} when nothing was filled",
        as.character(toJSON(filled$AAA, auto_unbox = TRUE)) == "{}")
})

# ------------------------------------------------------------------------------
# 5. shot_quality_engine.R xfg_method stamp
# ------------------------------------------------------------------------------
sqe <- load_defs(sq_path, c("xfg_method_stamp"))
check("shot quality xfg_method: purely empirical only when no bin used the prior",
      sqe$xfg_method_stamp(0L) == "empirical_league_baseline")
check("shot quality xfg_method: prior bins are named in the stamp",
      sqe$xfg_method_stamp(9L) == "empirical_league_baseline_with_parametric_prior_bins")
sq_src <- paste(readLines(sq_path, warn = FALSE), collapse = "\n")
check("shot quality xfg_method: no unconditional empirical_league_baseline stamp",
      !grepl('xfg_method = "empirical_league_baseline"', sq_src, fixed = TRUE) &&
        grepl("xfg_prior_bins = n_prior_bins", sq_src, fixed = TRUE))

# ------------------------------------------------------------------------------
# 6. season_simulator.R games not yet on the schedule (zero-sum)
# ------------------------------------------------------------------------------
# The function moved to R/season_schedule.R (fix for the 2026-12-09 1,231-win
# season); tests/test_season_schedule.R covers the schedule side.
ug <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "R", "season_schedule.R"), envir = ug)
local({
  set.seed(7)
  ratings <- seq(-10, 10, length.out = 30)
  short <- c(3L, 8L, 12L, 17L, 21L, 24L, 28L, 30L)
  listed <- rep(82L, 30); listed[short] <- 81L
  x <- ug$simulate_unscheduled_games(ratings, 500, listed = listed, margin_sigma = 11.8)
  check("unscheduled games: 8 open games make exactly 4 wins in every season",
        all(colSums(x) == 4L))
  check("unscheduled games: only the short teams gain wins, at most one each",
        all(x[-short, ] == 0L) && all(x[short, ] <= 1L))
  check("unscheduled games: strong short teams win more often than weak ones",
        mean(x[30, ]) > mean(x[3, ]))

  listed_odd <- rep(82L, 30); listed_odd[c(5L, 10L, 15L)] <- 81L
  # 30 x 82 is even and each listed game fills two slots, so an odd number of
  # open slots means a broken listing; it stops instead of adding an unmatched win.
  y <- tryCatch(ug$simulate_unscheduled_games(ratings, 500, listed = listed_odd, margin_sigma = 11.8),
                error = function(e) conditionMessage(e))
  check("unscheduled games: an odd number of open slots stops (it cannot be paired)",
        is.character(y) && grepl("cannot be paired", y))
  over <- rep(82L, 30); over[c(2L, 9L)] <- 83L
  w <- tryCatch(ug$simulate_unscheduled_games(ratings, 5, listed = over, margin_sigma = 11.8),
                error = function(e) conditionMessage(e))
  check("unscheduled games: a team listed over 82 stops instead of being clamped",
        is.character(w) && grepl("more than 82", w))

  z <- ug$simulate_unscheduled_games(ratings, 10, listed = rep(82L, 30), margin_sigma = 11.8)
  check("unscheduled games: a full schedule adds nothing", all(z == 0L))
})

cat(sprintf("\n=== %s: %d failure(s) ===\n", if (n_fail == 0L) "PASS" else "FAIL", n_fail))
if (n_fail > 0L) quit(status = 1L)
