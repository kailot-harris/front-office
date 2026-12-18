# ==============================================================================
# tests/test_daily_forecast_logger.R  (NBA_analytics#515)
#
#   1. The switch: nba_daily_forecast_active() in both states and on the dates
#      either side of NBA_DAILY_FORECAST_START.
#   2. Switch off => byte-identical: log_todays_predictions() as frozen before #515
#      and from this branch, on the same fixtures, write byte-identical
#      prediction-log files and print the same lines, on a Tuesday and on a
#      non-Tuesday; also with the switch enabled but before the start date.
#   3. The window: only today's (America/New_York) games are logged.
#   4. The after-tip-off guard: a game inside the 15-minute cut-off, started,
#      or with no game_start is refused; dfl_assert_before_tip() stop()s.
#   5. Stale ratings: a ratings file from an earlier game day logs nothing.
#   6. Cutover: a game already in the log (weekly row) is never rewritten.
#   7. Switch on, fixture day 2027-01-01: rows are LOGGED_PREGAME, PENDING,
#      priced by the weekly projector's own function, and the forecast ledger
#      built from them passes gate 5 (forecast_ledger_check.mjs) on top of the
#      committed ledger.
#
# Needs no cache/: every input is a fixture. Usage:
#   Rscript tests/test_daily_forecast_logger.R
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(tibble) })

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
fails <- function(expr) inherits(tryCatch({ force(expr); NULL }, error = function(e) e), "error")
utc <- function(x) as.POSIXct(x, tz = "UTC")
`%||%` <- function(a, b) if (is.null(a)) b else a

Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
load_logger <- function() {
  e <- new.env(parent = globalenv())
  wd <- getwd(); on.exit(setwd(wd))
  invisible(capture.output(source(file.path(REPO_ROOT, "prediction_accuracy_logger.R"), local = e)))
  e
}
lg <- load_logger()
dfl <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "tools", "daily_forecast_logger.R"), envir = dfl)

# ---- fixtures ------------------------------------------------------------------
# Six teams and made-up ratings, from a fixture file (fixture values, not
# model output).
teams <- utils::read.csv(file.path(REPO_ROOT, "tests", "fixtures", "daily_forecast_team_ratings.csv"),
                         stringsAsFactors = FALSE)
fx_spine <- data.frame(
  game_id = c("401900001", "401900002", "401900003", "401900004", "401900005"),
  game_date = as.Date(c("2026-12-31", "2027-01-01", "2027-01-01", "2027-01-01", "2027-01-02")),
  # 2027-01-01 games: 15:30 ET, 19:30 ET, 22:30 ET. 22:30 ET is 03:30Z on Jan 2,
  # still game day Jan 1 in New York.
  start_date = c("2027-01-01T00:30Z", "2027-01-01T20:30Z", "2027-01-02T00:30Z",
                 "2027-01-02T03:30Z", "2027-01-03T00:30Z"),
  home_short_display_name = c("Celtics", "Knicks", "Heat", "Lakers", "Nuggets"),
  away_short_display_name = c("Heat", "Celtics", "Lakers", "Warriors", "Knicks"),
  home_abbreviation = c("BOS", "NY", "MIA", "LAL", "DEN"),
  away_abbreviation = c("MIA", "BOS", "LAL", "GS", "NY"),
  stringsAsFactors = FALSE)
fx_ratings <- local({
  v <- as.numeric(teams$rating)
  by <- function(x) c(setNames(x, teams$team_name), setNames(x, teams$team))
  list(rating = by(v), sd = by(rep(1.5, 6)), bottom_up = by(v), rapm = by(v * 0.8),
       shot_fatigue = by(v * 0.5), embeddings = by(v * 1.1),
       abbr = c(setNames(teams$team, teams$team_name), setNames(teams$team, teams$team)),
       n = 6L)
})
run_now <- utc("2027-01-01 14:00:00")          # 09:00 ET on game day
fresh_mtime <- utc("2027-01-01 13:55:00")
empty_log <- lg$.empty_prediction_log()

# ---- 1. switch -----------------------------------------------------------------
cat("switch\n")
act <- lg$nba_daily_forecast_active
ok("shipped default is off", identical(lg$NBA_DAILY_FORECAST_ENABLED, FALSE))
ok("shipped start date is 2027-01-01", identical(lg$NBA_DAILY_FORECAST_START, as.Date("2027-01-01")))
ok("off: inactive on 2027-01-01", !act(as.Date("2027-01-01")))
ok("off: inactive on 2027-03-01", !act(as.Date("2027-03-01")))
ok("enabled: inactive the day before start", !act(as.Date("2026-12-31"), enabled = TRUE))
ok("enabled: active on the start date", act(as.Date("2027-01-01"), enabled = TRUE))
ok("enabled: active after", act(as.Date("2027-02-10"), enabled = TRUE))
ok("NA date is inactive", !act(as.Date(NA), enabled = TRUE))

# ---- 2. switch off => byte-identical to the pre-#515 function ----------------------------
cat("switch off is byte-identical to the pre-#515 function\n")
# The pre-#515 function is frozen in tests/fixtures (CI checks out one commit
# with no origin/main). When origin/main is available locally, the fixture is
# also checked against it.
old_src <- readLines(file.path(REPO_ROOT, "tests", "fixtures", "log_todays_predictions_pre515.R"), warn = FALSE)
ok("frozen pre-#515 function readable", length(old_src) > 50L)
old_exprs <- parse(text = old_src, keep.source = FALSE)
old_def <- Filter(function(x) is.call(x) && identical(x[[1]], as.name("<-")) &&
                    identical(x[[2]], as.name("log_todays_predictions")), as.list(old_exprs))
ok("fixture defines log_todays_predictions once", length(old_def) == 1L)

fake_rows <- tibble(game_id = "401900002", game_date = as.Date("2027-01-01"), season = 2027L,
                    home_team = "Knicks", away_team = "Celtics",
                    prediction_timestamp = utc("2026-12-29 10:39:44"),
                    predicted_home_win_prob = 0.4321, status = "PENDING",
                    log_source = "LOGGED_PREGAME")
# Runs one version's log_todays_predictions in a sandbox: PROJECT_DIR has a
# fake weekly projector writing fixed rows; Sys.Date is pinned.
run_version <- function(version, today, enabled = FALSE) {
  e <- load_logger()
  sb <- normalizePath(tempfile("dfl-sb-"), winslash = "/", mustWork = FALSE); dir.create(file.path(sb, "tools"), recursive = TRUE)
  e$PROJECT_DIR <- sb
  e$PRED_LOG_RDS <- file.path(sb, "log.rds"); e$PRED_LOG_CSV <- file.path(sb, "log.csv")
  e$NBA_DAILY_FORECAST_ENABLED <- enabled
  e$Sys.Date <- function() as.Date(today)
  saveRDS(fake_rows, file.path(sb, "fixed.rds"))
  writeLines(c(
    "main <- function(do_write = FALSE) {",
    sprintf("  r <- readRDS('%s')", file.path(sb, "fixed.rds")),
    sprintf("  if (do_write) { saveRDS(r, '%s'); utils::write.csv(r, '%s', row.names = FALSE) }",
            e$PRED_LOG_RDS, e$PRED_LOG_CSV),
    "}"), file.path(sb, "tools", "project_week_predictions.R"))
  if (version == "old") eval(old_def[[1]], envir = e)
  e$get_prediction_log <- function() if (file.exists(PRED_LOG_RDS)) readRDS(PRED_LOG_RDS) else .empty_prediction_log()
  environment(e$get_prediction_log) <- e
  # The game-day path itself is tested below on fixtures; here only the
  # dispatch matters.
  if (version == "new") e$.log_game_day_predictions <- function(...) { cat("Game-day logging\n"); NULL }
  out <- capture.output(res <- e$log_todays_predictions())
  out <- gsub(sb, "<SB>", out, fixed = TRUE)
  files <- lapply(c(e$PRED_LOG_RDS, e$PRED_LOG_CSV), function(p)
    if (file.exists(p)) readBin(p, "raw", file.info(p)$size) else raw(0))
  list(out = out, files = files, wrote = file.exists(e$PRED_LOG_RDS))
}
for (cs in list(list("2026-12-29", FALSE, "Tuesday, switch off"),
                list("2026-12-30", FALSE, "Wednesday, switch off"),
                list("2027-01-05", FALSE, "Tuesday after start date, switch off"),
                list("2026-12-29", TRUE,  "Tuesday before start date, switch enabled"))) {
  o <- run_version("old", cs[[1]], cs[[2]]); n <- run_version("new", cs[[1]], cs[[2]])
  ok(sprintf("%s: same printed lines", cs[[3]]), identical(o$out, n$out))
  ok(sprintf("%s: prediction log RDS and CSV byte-identical", cs[[3]]), identical(o$files, n$files))
}
ok("Tuesday run really wrote the log (the comparison is not vacuous)",
   run_version("new", "2026-12-29")$wrote)
ok("non-Tuesday run wrote nothing", !run_version("new", "2026-12-30")$wrote)
gd <- run_version("new", "2027-01-05", enabled = TRUE)
ok("switch on after start: weekly projector is not run", !gd$wrote && any(grepl("Game-day logging", gd$out)))

# ---- 3-4. window and after-tip-off guard ---------------------------------------
cat("window and guards\n")
sel <- dfl$dfl_select_games(fx_spine, run_now, empty_log)
dec <- setNames(sel$decision, sel$game_id)
ok("previous day's game is not logged", dec[["401900001"]] == "not_today")
ok("next day's game is not logged", dec[["401900005"]] == "not_today")
ok("three game-day games are logged", all(dec[c("401900002", "401900003", "401900004")] == "log"))
ok("22:30 ET game (03:30Z next day) counts as game day Jan 1", dec[["401900004"]] == "log")
late <- dfl$dfl_select_games(fx_spine, utc("2027-01-01 20:16:00"), empty_log)
ok("14 min before tip is too late", late$decision[late$game_id == "401900002"] == "too_late")
edge <- dfl$dfl_select_games(fx_spine, utc("2027-01-01 20:15:00"), empty_log)
ok("exactly 15 min before tip is too late", edge$decision[edge$game_id == "401900002"] == "too_late")
early <- dfl$dfl_select_games(fx_spine, utc("2027-01-01 20:14:59"), empty_log)
ok("15 min and 1 s before tip is logged", early$decision[early$game_id == "401900002"] == "log")
after <- dfl$dfl_select_games(fx_spine, utc("2027-01-01 21:00:00"), empty_log)
ok("a started game is too late", after$decision[after$game_id == "401900002"] == "too_late")
nostart <- fx_spine; nostart$start_date[2] <- NA
ns <- dfl$dfl_select_games(nostart, run_now, empty_log)
ok("missing game_start is refused", ns$decision[ns$game_id == "401900002"] == "no_start")
ok("assert stops on a row inside the cut-off",
   fails(dfl$dfl_assert_before_tip(utc("2027-01-01 20:20:00"), utc("2027-01-01 20:30:00"))))
ok("assert stops on missing game_start",
   fails(dfl$dfl_assert_before_tip(run_now, as.POSIXct(NA))))
ok("assert passes a row well before tip",
   !fails(dfl$dfl_assert_before_tip(run_now, utc("2027-01-01 20:30:00"))))

# ---- 5. stale ratings -----------------------------------------------------------
cat("stale ratings\n")
proj <- dfl$dfl_load_projector(REPO_ROOT)
st <- dfl$dfl_build_game_day(run_now, fx_spine, fx_ratings, utc("2026-12-31 14:00:00"), empty_log, proj)
ok("yesterday's ratings log nothing", is.null(st$rows) && !st$ratings_ok)
ok("each game reported stale_ratings", all(st$report$decision == "stale_ratings"))
ok("missing ratings file is stale", !dfl$dfl_ratings_fresh(as.POSIXct(NA), run_now)$ok)

# ---- 6-7. switch on: fixture day, cutover, gate 5 ------------------------------
cat("switch on: 2027-01-01\n")
weekly <- tibble(game_id = "401900003", game_date = as.Date("2027-01-01"), season = 2027L,
                 home_team = "Heat", away_team = "Lakers",
                 prediction_timestamp = utc("2026-12-29 10:39:44"),
                 predicted_home_win_prob = 0.5555, .pred_Win = 0.5555, predicted_winner = "Heat",
                 status = "PENDING", log_source = "LOGGED_PREGAME")
existing <- bind_rows(empty_log, weekly)
gd_log <- lg$.log_game_day_predictions(existing_log = existing, persist = FALSE, now = run_now,
                                        spine = fx_spine, ratings = fx_ratings,
                                        ratings_mtime = fresh_mtime)
new_rows <- gd_log[gd_log$game_id != "401900003", ]
ok("two new rows (the weekly-logged game is skipped)", nrow(new_rows) == 2L &&
     setequal(new_rows$game_id, c("401900002", "401900004")))
ok("weekly-logged row is unchanged", identical(
  as.data.frame(gd_log[gd_log$game_id == "401900003", names(weekly)]), as.data.frame(weekly)))
ok("new rows are LOGGED_PREGAME and PENDING",
   all(new_rows$log_source == "LOGGED_PREGAME" & new_rows$status == "PENDING"))
ok("new rows stamped at the run time", all(as.numeric(new_rows$prediction_timestamp) == as.numeric(run_now)))
ref <- proj$.pwp_build_week_projections(fx_spine[fx_spine$game_id %in% new_rows$game_id, ], fx_spine,
                                        fx_ratings, prediction_timestamp = run_now)
ok("prices equal the weekly projector's own function",
   isTRUE(all.equal(ref$predicted_home_win_prob[order(ref$game_id)],
                    new_rows$predicted_home_win_prob[order(new_rows$game_id)])))

# Gate 5 on the ledger the first switched-on day would publish, on top of the
# committed ledger.
fl <- new.env(parent = globalenv())
sys.source(file.path(REPO_ROOT, "tools", "build_forecast_ledger.R"), envir = fl)
committed <- file.path(REPO_ROOT, "web", "public", "data", "forecast_ledger.json")
node_ok <- nzchar(Sys.which("node")) && file.exists(committed)
ok("node and the committed ledger are available", node_ok)
if (node_ok) {
  sched <- data.frame(game_id = fx_spine$game_id, game_date = as.character(fx_spine$game_date),
                      game_start = dfl$dfl_game_start(fx_spine),
                      home_short = fx_spine$home_short_display_name,
                      away_short = fx_spine$away_short_display_name,
                      home_team = c("BOS", "NYK", "MIA", "LAL", "DEN"),
                      away_team = c("MIA", "BOS", "LAL", "GSW", "NYK"),
                      home_won = NA, stringsAsFactors = FALSE)
  # Stand-in ids no real game uses, so the fixture never collides with a
  # committed row.
  cand <- fl$build_forecast_ledger_candidates(as.data.frame(gd_log), sched, 2027L, 0.55,
                                              utc("2027-01-01 14:05:00"))
  kinds <- vapply(cand$rows, function(r) r$kind, character(1))
  ok("all three Jan 1 rows are genuine", length(kinds) == 3L && all(kinds == "genuine"))
  # "previous" = the ledger as the Dec 29 weekly run would leave it (committed
  # rows plus the weekly-logged Jan 1 game); "after" = that plus the game-day
  # run on Jan 1. Gate 5's append-only check then sees the cutover row before
  # and after.
  wk_cand <- fl$build_forecast_ledger_candidates(as.data.frame(existing), sched, 2027L, 0.55,
                                                 utc("2026-12-29 10:45:00"))
  previous <- fl$merge_forecast_ledger(fl$read_forecast_ledger_rows(committed), wk_cand$rows)$rows
  ok("previous ledger holds the weekly-logged cutover row",
     any(vapply(previous, function(r) identical(r$game_id, "401900003"), logical(1))))
  merged <- fl$merge_forecast_ledger(previous, cand$rows)
  pick <- function(rows, id) Filter(function(r) identical(r$game_id, id), rows)[[1]]
  ok("cutover row identical before and after the game-day run",
     identical(pick(previous, "401900003"), pick(merged$rows, "401900003")))
  gate5 <- function(rows) {
    payload <- fl$forecast_ledger_payload(rows, fl$forecast_ledger_season_label(2027L),
                                          utc("2027-01-01 14:05:00"))
    repo <- tempfile("dfl-gate5-"); dir.create(file.path(repo, "web", "public", "data"), recursive = TRUE)
    writeLines(fl$forecast_ledger_json_text(payload), file.path(repo, "web", "public", "data", "forecast_ledger.json"))
    base <- tempfile("dfl-prev-"); dir.create(file.path(base, "nba", "data"), recursive = TRUE)
    prev_payload <- fl$forecast_ledger_payload(previous, fl$forecast_ledger_season_label(2027L),
                                               utc("2026-12-29 10:45:00"))
    writeLines(fl$forecast_ledger_json_text(prev_payload), file.path(base, "nba", "data", "forecast_ledger.json"))
    old <- Sys.getenv("FORECAST_LEDGER_PREVIOUS_BASE", unset = NA)
    Sys.setenv(FORECAST_LEDGER_PREVIOUS_BASE = base)
    on.exit(if (is.na(old)) Sys.unsetenv("FORECAST_LEDGER_PREVIOUS_BASE") else Sys.setenv(FORECAST_LEDGER_PREVIOUS_BASE = old))
    out <- suppressWarnings(system2("node", c(shQuote(file.path(REPO_ROOT, "tools", "fo-contract-checks", "scripts",
                                                                "forecast_ledger_check.mjs")),
                                             "--sport", "nba", "--repo", shQuote(repo)),
                                    stdout = TRUE, stderr = TRUE))
    list(status = attr(out, "status") %||% 0L, out = out)
  }
  g <- gate5(merged$rows); status <- g$status; out <- g$out
  ok("gate 5 passes on the first switched-on day's ledger", status == 0L)
  if (status != 0L) cat(paste0("    ", out, collapse = "\n"), "\n")
  # Control: the same ledger with one game-day row stamped after its tip-off
  # must fail, so the pass above is not vacuous.
  bad <- merged$rows
  j <- which(vapply(bad, function(r) identical(r$game_id, "401900002"), logical(1)))
  bad[[j]]$forecast_generated_at <- "2027-01-01T21:00:00Z"
  ok("control: gate 5 fails a genuine row stamped after tip-off", gate5(bad)$status != 0L)
  # Control: rewriting the weekly cutover row's forecast must fail append-only.
  bad2 <- merged$rows
  k <- which(vapply(bad2, function(r) identical(r$game_id, "401900003"), logical(1)))
  bad2[[k]]$home_win_probability <- 0.6
  ok("control: gate 5 fails a rewritten cutover row", gate5(bad2)$status != 0L)
}

# ---- 8. cutover-week boundary in tools/project_week_predictions.R --------------
cat("cutover-week boundary\n")
# Arbitrary Tuesday->Monday week (2027-01-12 to 2027-01-18) so the boundary is
# proven flexible for any owner-chosen start date, not hardcoded to Jan 1.
cutover_spine <- data.frame(
  game_id = c("401901001", "401901002", "401901003", "401901004"),
  game_date = as.Date(c("2027-01-12", "2027-01-14", "2027-01-15", "2027-01-17")),
  start_date = c("2027-01-13T00:30Z", "2027-01-15T00:30Z",
                 "2027-01-16T00:30Z", "2027-01-18T00:30Z"),
  home_short_display_name = c("Celtics", "Knicks", "Heat", "Lakers"),
  away_short_display_name = c("Heat", "Celtics", "Lakers", "Warriors"),
  home_abbreviation = c("BOS", "NY", "MIA", "LAL"),
  away_abbreviation = c("MIA", "BOS", "LAL", "GS"),
  stringsAsFactors = FALSE
)
ok("cutover helper: switch OFF leaves week untouched across START",
   identical(proj$.pwp_apply_daily_cutover(cutover_spine, enabled = FALSE, start = as.Date("2027-01-15")),
             cutover_spine))
trimmed_helper <- proj$.pwp_apply_daily_cutover(cutover_spine, enabled = TRUE, start = as.Date("2027-01-15"))
ok("cutover helper: switch ON trims games on/after arbitrary START",
   identical(trimmed_helper$game_id, c("401901001", "401901002")))
ok("cutover helper: switch ON with START on week start yields 0 rows",
   nrow(proj$.pwp_apply_daily_cutover(cutover_spine, enabled = TRUE, start = as.Date("2027-01-12"))) == 0L)

run_pwp_cutover <- function(enabled, start_date) {
  sb <- normalizePath(tempfile("pwp-cutover-"), winslash = "/", mustWork = FALSE)
  dir.create(sb, recursive = TRUE)
  pwp <- dfl$dfl_load_projector(REPO_ROOT)
  pwp$CACHE_DIR <- sb
  pwp$CACHE_PREDICTION_LOG <- file.path(sb, "prediction_accuracy_log.rds")
  pwp$PRED_LOG_CSV <- file.path(sb, "prediction_accuracy_log.csv")
  saveRDS(empty_log, pwp$CACHE_PREDICTION_LOG)
  pwp$.pwp_spine <- function() cutover_spine
  pwp$.pwp_ratings <- function() fx_ratings
  pwp$NBA_DAILY_FORECAST_ENABLED <- enabled
  pwp$NBA_DAILY_FORECAST_START <- as.Date(start_date)
  pwp$Sys.Date <- function() as.Date("2027-01-12")
  out <- capture.output(status <- pwp$main(do_write = TRUE, slate = 1L))
  written <- readRDS(pwp$CACHE_PREDICTION_LOG)
  list(status = status, out = out, ids = as.character(written$game_id),
       csv_exists = file.exists(pwp$PRED_LOG_CSV))
}

pwp_off <- run_pwp_cutover(enabled = FALSE, start_date = "2027-01-15")
ok("weekly main() switch OFF: logs all 4 games across START",
   pwp_off$status == 0L && identical(pwp_off$ids, c("401901001", "401901002", "401901003", "401901004")))
ok("weekly main() switch OFF: prints no cutover guard message",
   !any(grepl("cutover guard", pwp_off$out)))

pwp_on <- run_pwp_cutover(enabled = TRUE, start_date = "2027-01-15")
ok("weekly main() switch ON before START: trims to < START only",
   pwp_on$status == 0L && identical(pwp_on$ids, c("401901001", "401901002")))
ok("weekly main() switch ON before START: logs cutover guard message",
   any(grepl("trimmed 2 game\\(s\\) on/after 2027-01-15", pwp_on$out)))

pwp_zero <- run_pwp_cutover(enabled = TRUE, start_date = "2027-01-12")
ok("weekly main() switch ON when 0 games remain before START: exits 0 and writes nothing",
   pwp_zero$status == 0L && length(pwp_zero$ids) == 0L && !pwp_zero$csv_exists &&
     any(grepl("0 games before 2027-01-12", pwp_zero$out)))

cat(sprintf("\n%d checks, %d failure(s)\n", checks, failures))
if (failures > 0L) quit(status = 1L)
