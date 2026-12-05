# ==============================================================================
# tests/test_live_qb_change.R - live QB-change rule, fit and export (NFL_analytics#282).
# Offline, base R plus jsonlite; writes only to tempdir().
#   1. the rule: the shared cases in web/tests/fixtures/live/qb_change_rule_cases.json (the
#      vitest suite runs the same file against web/lib/live/qbChange.ts), counted passes, and
#      the per-game flags on a synthetic game (state at the snap, trick plays, two-point tries)
#   2. the formula helpers: remaining fraction, live probability, margin adjustment
#   3. leak-free fit: every back-test fold was fitted on seasons before the season it scores,
#      no fit includes the gate season, and the gate verdict follows its own numbers
#   4. the export: build_live_qb_rosters() on synthetic inputs, and the committed
#      live_qb_rosters.json (32 teams, a starter in each team's list, status = the fit's gate)
#   5. wiring: config.R section, pipeline stage, manifest spec
#   6. (local only, [SKIP] without NFL_LIVE_WP_DATA_DIR) the rule on a real 2026 game
# Run: Rscript tests/test_live_qb_change.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
skip <- function(label, why) cat(sprintf("[SKIP] %s -- %s\n", label, why))
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages(library(jsonlite))
source("config.R")
source(file.path("tools", "live_qb_change", "qb_change_rule.R"))
source("export_live_qb_rosters.R")

# ---- 1. the rule ---------------------------------------------------------------------------
cases <- fromJSON(file.path("web", "tests", "fixtures", "live", "qb_change_rule_cases.json"), simplifyVector = FALSE)$cases
ok("QC-01 shared rule-case file has cases", length(cases) >= 8L)
for (c in cases) {
  got <- qbc_rule_states(as.character(unlist(c$passers)), as.logical(unlist(c$is_qb)),
                         if (is.null(c$starter)) NA_character_ else c$starter, c$min_passes)
  ok(sprintf("QC-02 rule case: %s", c$name), identical(got, as.logical(unlist(c$expected))),
     paste(got, collapse = ","))
}

pbp <- data.frame(
  play_type    = c("pass", "pass", "pass", "qb_spike", "pass", "no_play", "run", "pass", "pass"),
  pass_attempt = c(1, 1, 1, 0, 1, 1, 0, 1, 1),
  sack         = c(0, 1, 0, 0, 0, 0, 0, 0, 0),
  passer_player_id = c("S", "S", "B", "B", "B", "B", NA, "B", "B"),
  desc = c("S pass", "S sacked", "B pass", "B spiked", "TWO-POINT CONVERSION ATTEMPT. B pass", "B pass - No Play",
           "RB run", "B pass", "B pass"),
  stringsAsFactors = FALSE)
ok("QC-03 counted passes skip sacks, spikes, two-point tries, no-plays and runs",
   identical(qbc_is_counted_pass(pbp), c(TRUE, FALSE, TRUE, FALSE, FALSE, FALSE, FALSE, TRUE, TRUE)))

g <- data.frame(
  home_team = "KC", away_team = "LA",
  posteam = c("KC", "KC", "LA", "KC", "KC", "KC", "KC", "LA", "KC"),
  play_type = "pass", pass_attempt = 1, sack = 0,
  passer_player_id = c("S", "B", "L", "WR", "B", "B", "S", "L", "B"),
  desc = "pass", stringsAsFactors = FALSE)
fl <- qbc_game_flags(g, qb_ids = c("S", "B", "L"), min_passes = 2L)
ok("QC-04 home change active at the snap after the 2nd straight backup pass (trick play in between ignored)",
   identical(fl$home_active, c(FALSE, FALSE, FALSE, FALSE, FALSE, TRUE, TRUE, FALSE, FALSE)),
   paste(fl$home_active, collapse = ","))
ok("QC-05 away team with its starter only is never flagged", !any(fl$away_active))
ok("QC-06 one event: KC, starter S, backup B, trigger row 5, starter came back",
   NROW(fl$events) == 1L && fl$events$team == "KC" && fl$events$starter == "S" && fl$events$backup == "B" &&
     fl$events$trigger_row == 5L && isTRUE(fl$events$starter_returned))

# ---- 2. formula helpers --------------------------------------------------------------------
ok("QC-07 remaining fraction: kickoff 1, half 0.5, end of Q4 0, OT clock over regulation",
   isTRUE(all.equal(qbc_remaining_fraction(c(1, 3, 4, 5), c(900, 900, 0, 600)),
                    c(1, 0.5, 0, 600 / (NFL_GAME_MINUTES * 60)))))
ok("QC-08 live probability: kickoff = pnorm(m / sigma); f = 0 settles on the lead",
   isTRUE(all.equal(qbc_live_wp(0, 3, 1), pnorm(3 / NFL_MARGIN_SIGMA))) &&
     identical(qbc_live_wp(c(3, -3, 0), 0, 0), c(1, 0, 0.5)))
ok("QC-09 margin adjustment: home change m - s, away change m + s",
   identical(qbc_adjust_margin(3, c(FALSE, TRUE, FALSE, TRUE), c(FALSE, FALSE, TRUE, TRUE), 2.5), c(3, 0.5, 5.5, 3)))
sn <- qbc_short_name(c("Pat", NA, "Michael"), c("Patrick", "Joe", "Michael"), c("Mahomes", "Milton III", "Penix Jr."))
ok("QC-10 play-text names: football name initial, suffix dropped (suffixed form kept as a variant)",
   identical(sn$short, c("P.Mahomes", "J.Milton", "M.Penix")) && "M.Penix Jr." %in% sn$variants[[3]])

# ---- 3. leak-free fit ------------------------------------------------------------------------
fit_ok <- file.exists(LIVE_QB_CHANGE_FIT_FILE)
ok("QC-11 fit file exists", fit_ok)
if (fit_ok) {
  fit <- fromJSON(LIVE_QB_CHANGE_FIT_FILE, simplifyVector = FALSE)
  b <- fit$backtest
  cv_seasons <- vapply(b$cv, function(x) as.integer(x$season), 0L)
  ok("QC-12 rolling-origin folds are exactly LIVE_QB_CHANGE_CV_SEASONS", identical(cv_seasons, as.integer(LIVE_QB_CHANGE_CV_SEASONS)))
  ok("QC-13 every fold trained only on seasons before the one it scores",
     all(vapply(b$cv, function(x) max(unlist(x$train_seasons)) < x$season &&
                  min(unlist(x$train_seasons)) >= LIVE_QB_CHANGE_FIRST_TRAIN_SEASON, TRUE)))
  ok("QC-14 no training fit includes 2026 / the gate season",
     max(unlist(b$train_seasons)) < LIVE_QB_CHANGE_TEST_SEASON && b$test_season == LIVE_QB_CHANGE_TEST_SEASON &&
       all(vapply(b$cv, function(x) max(unlist(x$train_seasons)) < LIVE_QB_CHANGE_TEST_SEASON, TRUE)))
  gate <- b$n_plays > 0 && b$shifted_log_loss <= b$unshifted_log_loss && unlist(b$diff_ci95)[1] <= 0
  ok("QC-15 gate verdict follows its own numbers, with >= 1000 resamples",
     identical(isTRUE(b$passed), isTRUE(gate)) && identical(fit$status, if (gate) "shipped" else "not_shipped") &&
       b$bootstrap_n >= 1000L && b$bootstrap_n == LIVE_QB_CHANGE_BOOTSTRAP_N && b$bootstrap_seed == LIVE_QB_CHANGE_BOOTSTRAP_SEED)
  ok("QC-16 fit uses today's rule (min_consecutive_passes = config)",
     fit$min_consecutive_passes == LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES)
  ok("QC-17 report exists and states the verdict and shift written by the script",
     file.exists(LIVE_QB_CHANGE_REPORT) && {
       rep <- paste(readLines(LIVE_QB_CHANGE_REPORT, warn = FALSE), collapse = "\n")
       grepl(sprintf("Verdict: %s", if (gate) "PASSED" else "FAILED"), rep, fixed = TRUE) &&
         grepl(sprintf("margin_shift_pts = %s points", formatC(fit$margin_shift_pts, format = "f", digits = 2)), rep, fixed = TRUE)
     })
}

# ---- 4. the export ---------------------------------------------------------------------------
ros <- data.frame(
  season = 2026L, team = c("KC", "KC", "KC", "KC", "LA", "LA", "LA"),
  position = c("QB", "QB", "QB", "WR", "QB", "QB", "QB"),
  status = c("ACT", "ACT", "CUT", "ACT", "ACT", "RES", "ACT"),
  gsis_id = c("00-1", "00-2", "00-3", "00-4", "00-5", "00-6", "00-7"),
  full_name = c("Patrick Mahomes", "Justin Fields", "Cut Guy", "Wide Out", "Matthew Stafford", "Stetson Bennett", "Sam Bennett"),
  first_name = c("Patrick", "Justin", "Cut", "Wide", "Matthew", "Stetson", "Sam"),
  last_name = c("Mahomes", "Fields", "Guy", "Out", "Stafford", "Bennett", "Bennett"),
  football_name = c("Patrick", "Justin", "Cut", "Wide", "Matthew", "Stetson", "Sam"),
  stringsAsFactors = FALSE)
fake_fit <- list(status = "shipped", min_consecutive_passes = LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES, margin_shift_pts = 1.25,
                 generated_at = "2026-12-04T00:00:00Z", code_commit = NA,
                 backtest = list(passed = TRUE, train_seasons = list(2002L, 2025L), n_train_changes = 10L,
                                 shift_ci95_bootstrap = list(0, 2), test_season = 2026L, n_games = 3L, n_plays = 30L,
                                 shifted_log_loss = 0.4, unshifted_log_loss = 0.5, diff_ci95 = list(-0.2, 0.01)))
p <- build_live_qb_rosters(c(KC = "00-1", LA = "00-6"), ros, fake_fit, 2026L, 13L, teams = c("KC", "LA"), commit = NA_character_)
ok("QC-18 export: starter first, cut players and non-QBs left out",
   identical(vapply(p$teams$KC$qbs, `[[`, "", "gsis_id"), c("00-1", "00-2")) && p$teams$KC$starter == "P.Mahomes")
ok("QC-19 export: a reserve-list starter is kept; a shared short name stays on the starter only",
   p$teams$LA$starter == "S.Bennett" && identical(vapply(p$teams$LA$qbs, `[[`, "", "gsis_id"), c("00-6", "00-5")))
ok("QC-20 export: shipped fit -> status shipped with its shift; a stale rule -> not_shipped",
   p$status == "shipped" && p$qb_change$margin_shift_pts == 1.25 &&
     build_live_qb_rosters(c(KC = "00-1"), ros, modifyList(fake_fit, list(min_consecutive_passes = 99L)), 2026L, 13L,
                           teams = "KC", commit = NA_character_)$status == "not_shipped" &&
     build_live_qb_rosters(c(KC = "00-1"), ros, NULL, 2026L, 13L, teams = "KC", commit = NA_character_)$status == "not_shipped")
ok("QC-21 export: a team with no depth-chart starter stop()s",
   inherits(tryCatch(build_live_qb_rosters(c(KC = "00-1"), ros, fake_fit, 2026L, 13L, teams = c("KC", "LA")), error = identity), "error"))
dc <- data.frame(dt = c("2026-12-01T00:00:00Z", "2026-12-04T00:00:00Z", "2026-12-04T00:00:00Z", "2026-12-04T00:00:00Z"),
                 team = c("KC", "KC", "KC", "LA"), gsis_id = c("00-2", "00-1", "00-2", "00-5"),
                 pos_abb = "QB", pos_rank = c(1L, 1L, 2L, 1L), stringsAsFactors = FALSE)
ok("QC-22 starter = latest depth-chart snapshot's pos_rank 1 QB (as the team-ratings engine reads it)",
   identical(lqr_current_starters(dc), c(KC = "00-1", LA = "00-5")))

js_ok <- file.exists(WEB_JSON_LIVE_QB_ROSTERS)
ok("QC-23 committed live_qb_rosters.json exists", js_ok)
if (js_ok) {
  js <- fromJSON(WEB_JSON_LIVE_QB_ROSTERS, simplifyVector = FALSE)
  ok("QC-24 committed JSON: all 32 nflverse teams, each starter among its qbs",
     setequal(names(js$teams), names(NFL_TEAMS)) && length(js$teams) == 32L &&
       all(vapply(js$teams, function(t) t$starter %in% vapply(t$qbs, `[[`, "", "short"), TRUE)))
  ok("QC-25 committed JSON: top-level shape and qb entries per contract section 5",
     identical(names(js), c("schema_version", "generated_at", "code_commit", "season", "week", "status", "qb_change", "teams")) &&
       js$schema_version == LIVE_QB_ROSTERS_SCHEMA_VERSION && js$season == CURRENT_SEASON &&
       all(c("margin_shift_pts", "min_consecutive_passes", "backtest") %in% names(js$qb_change)) &&
       all(vapply(js$teams, function(t) all(vapply(t$qbs, function(q) identical(names(q), c("gsis_id", "name", "short", "espn_short")), TRUE)), TRUE)))
  if (fit_ok) ok("QC-26 committed JSON status equals the fit's gate verdict, same shift",
                 js$status == fit$status && isTRUE(js$qb_change$backtest$passed) == isTRUE(fit$backtest$passed) &&
                   js$qb_change$margin_shift_pts == fit$margin_shift_pts)
}

# ---- 5. wiring -------------------------------------------------------------------------------
cfg <- readLines("config.R", warn = FALSE)
sec <- grep("Live QB change (#282)", cfg, fixed = TRUE)
ok("QC-27 config.R has the 'Live QB change (#282)' section, holding every LIVE_QB_CHANGE_ constant",
   length(sec) >= 1L && all(grep("^LIVE_QB_CHANGE_[A-Z_]+\\s*<-", cfg) > sec[1]))
pipe <- paste(readLines("run_full_pipeline.R", warn = FALSE), collapse = "\n")
ok("QC-28 pipeline stage runs after team_ratings_engine.R with the file as strict output",
   grepl('run_stage("export_live_qb_rosters.R"', pipe, fixed = TRUE) &&
     grepl('call_fn = "run_export_live_qb_rosters"', pipe, fixed = TRUE) &&
     grepl("output = WEB_JSON_LIVE_QB_ROSTERS, strict_output = TRUE", pipe, fixed = TRUE) &&
     regexpr('run_stage("team_ratings_engine.R"', pipe, fixed = TRUE) < regexpr('run_stage("export_live_qb_rosters.R"', pipe, fixed = TRUE))
Sys.setenv(NFL_SKIP_MANIFEST_AUTORUN = "1"); source(file.path("tools", "write_data_manifest.R"))
man <- fromJSON(file.path(WEB_DATA_DIR, "data_manifest.json"), simplifyVector = FALSE)
ok("QC-29 manifest spec and data_manifest.json list live_qb_rosters.json (builder export_live_qb_rosters.R)",
   "live_qb_rosters.json" %in% names(DATA_MANIFEST_SPECS) &&
     identical(man$datasets[["live_qb_rosters.json"]]$builder, "export_live_qb_rosters.R"))

# ---- 6. a real game (local only) -------------------------------------------------------------
dd <- Sys.getenv(LIVE_QB_CHANGE_DATA_DIR_ENV, "")
if (!nzchar(dd) || !file.exists(file.path(dd, sprintf("pbp_%d.rds", LIVE_QB_CHANGE_TEST_SEASON)))) {
  skip("QC-30 rule on real 2026 play-by-play", paste(LIVE_QB_CHANGE_DATA_DIR_ENV, "not set (shared nflverse extract)"))
} else {
  pb <- readRDS(file.path(dd, sprintf("pbp_%d.rds", LIVE_QB_CHANGE_TEST_SEASON)))
  r <- readRDS(file.path(dd, "rosters_2002_2026.rds"))
  qbs <- unique(r$gsis_id[r$season == LIVE_QB_CHANGE_TEST_SEASON & (r$position %in% "QB" | r$depth_chart_position %in% "QB")])
  ids <- unique(pb$game_id)
  n_ev <- 0L
  for (gid in ids) {
    gg <- pb[pb$game_id == gid, , drop = FALSE]
    gg <- gg[order(gg$play_id), , drop = FALSE]
    n_ev <- n_ev + NROW(qbc_game_flags(gg, qbs, LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES)$events)
  }
  ok("QC-30 rule on real 2026 play-by-play finds changes in a minority of team-games",
     n_ev > 0L && n_ev < length(ids), sprintf("%d changes in %d games", n_ev, length(ids)))
}

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0L) quit(status = 1L)
