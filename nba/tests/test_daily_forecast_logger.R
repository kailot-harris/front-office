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
#   8. Cutover week in tools/project_week_predictions.R.
#   9. Only the 09:00 daily run logs (#600): the slot marker, ratings built by
#      this run, the morning window, and the US Eastern date. Without the
#      marker (aggregator change not merged) nothing is logged.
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
run_start <- utc("2027-01-01 13:40:00")
fresh_mtime <- utc("2027-01-01 13:55:00")
empty_log <- lg$.empty_prediction_log()

# ---- 1. switch -----------------------------------------------------------------
cat("switch\n")
act <- lg$nba_daily_forecast_active
ok("shipped switch is on (owner, 2026-12-22)", identical(lg$NBA_DAILY_FORECAST_ENABLED, TRUE))
ok("shipped start date is 2027-01-01", identical(lg$NBA_DAILY_FORECAST_START, as.Date("2027-01-01")))
ok("shipped tip-off cutoff is 15 minutes", identical(lg$NBA_DAILY_FORECAST_CUTOFF_MINS, 15))
ok("off: inactive on 2027-01-01", !act(as.Date("2027-01-01"), enabled = FALSE))
ok("off: inactive on 2027-03-01", !act(as.Date("2027-03-01"), enabled = FALSE))
ok("shipped: inactive on 2026-12-31, the last weekly day", !act(as.Date("2026-12-31")))
ok("shipped: active on 2027-01-01", act(as.Date("2027-01-01")))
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
  e$nba_forecast_today <- function(...) as.Date(today)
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
# The marker the 09:00 run carries changes nothing while the switch is off.
Sys.setenv(FRONT_OFFICE_SLOT = "A")
for (d in c("2026-12-29", "2026-12-30", "2027-01-05")) {
  o <- run_version("old", d); n <- run_version("new", d)
  ok(sprintf("%s, switch off, slot marker set: same lines and files", d),
     identical(o$out, n$out) && identical(o$files, n$files))
}
Sys.unsetenv("FRONT_OFFICE_SLOT")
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
                                        ratings_mtime = fresh_mtime,
                                        slot = "A", run_started = run_start)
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
  # The committed ledger gains rows every game day, and gate 5 refuses a row
  # made after the fixture file's stamp. So keep only what existed at the
  # fixture clock: forecast made by run_now, game already started (#730).
  as_of <- Filter(function(r) fl$.fl_parse_utc(r$forecast_generated_at) <= run_now &&
                    fl$.fl_parse_utc(r$game_start) < run_now,
                  fl$read_forecast_ledger_rows(committed))
  previous <- fl$merge_forecast_ledger(as_of, wk_cand$rows)$rows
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
  # Control: stamped after the file's own stamp but still before tip-off.
  late_stamp <- merged$rows
  late_stamp[[j]]$forecast_generated_at <- "2027-01-01T14:06:00Z"
  g_late <- gate5(late_stamp)
  ok("control: gate 5 fails a row stamped after the file's own stamp",
     g_late$status != 0L && any(grepl("is after the file's generated_at", g_late$out, fixed = TRUE)))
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

# ---- 9. only the 09:00 daily run logs (#600) -------------------------------------
cat("only the 09:00 daily run logs\n")
try_run <- function(slot = "A", run_started = run_start, mtime = fresh_mtime, now = run_now,
                    spine = fx_spine) {
  out <- capture.output(res <- lg$.log_game_day_predictions(
    existing_log = existing, persist = FALSE, now = now, spine = spine, ratings = fx_ratings,
    ratings_mtime = mtime, slot = slot, run_started = run_started))
  list(added = nrow(res) - nrow(existing), same = identical(res, existing), out = paste(out, collapse = "\n"))
}
refused <- function(r, why) r$same && grepl("nothing logged", r$out, fixed = TRUE) && grepl(why, r$out, fixed = TRUE)
ok("09:00 run logs (the refusals below are not vacuous)", try_run()$added == 2L)
ok("no marker: logs nothing and says why", refused(try_run(slot = ""), "FRONT_OFFICE_SLOT is not set"))
ok("NA marker: logs nothing", refused(try_run(slot = NA_character_), "not set"))
ok("marker B (18:00): logs nothing and says why", refused(try_run(slot = "B"), "only the 09:00 daily run"))
ok("marker C (02:00): logs nothing and says why", refused(try_run(slot = "C"), "only the 09:00 daily run"))
for (m in c(" A", "A ", "a", "a ", "AA")) {
  ok(sprintf("marker '%s' is not A: logs nothing", m), refused(try_run(slot = m), "only the 09:00 daily run"))
}
ok("unknown run start: logs nothing", refused(try_run(run_started = NULL), "start time of this pipeline run is unknown"))
ok("run start in the future: logs nothing", refused(try_run(run_started = run_now + 60), "after the current time"))
ok("run started on the previous Eastern day: logs nothing",
   refused(try_run(run_started = utc("2027-01-01 04:30:00")), "started on 2026-12-31"))
# The 02:00 slot wrote the ratings at 07:23Z the same day; the 09:00 run failed to rebuild them.
night <- try_run(mtime = utc("2027-01-01 07:23:00"))
ok("ratings from the 02:00 run, same day: logs nothing", night$same && grepl("before this run started", night$out))
ok("ratings one second older than the run start: logs nothing", try_run(mtime = run_start - 1)$same)
ok("shadow test path (no run start) still checks the day only",
   dfl$dfl_ratings_fresh(utc("2027-01-01 07:23:00"), run_now)$ok)
# A 09:14 ET tip-off, 14 minutes after this 09:00 ET run logs.
early_tip <- fx_spine; early_tip$start_date[2] <- "2027-01-01T14:14Z"
early_run <- try_run(spine = early_tip)
ok("15-minute cut-off still holds on the 09:00 run",
   early_run$added == 1L && grepl("401900002 Celtics at Knicks (2027-01-01T14:14:00Z): too_late", early_run$out, fixed = TRUE))
# Morning window, 08:00-12:59 ET (13:00Z-17:59Z in winter), for the start and the logging time.
at <- function(start, now) try_run(run_started = utc(start), mtime = utc(now) - 60, now = utc(now))
ok("hand run at 15:00 ET with marker A and its own ratings: logs nothing and says why",
   refused(at("2027-01-01 20:00:00", "2027-01-01 20:25:00"), "outside the morning window 08:00-12:59 ET"))
ok("started 07:59 ET: logs nothing", refused(at("2027-01-01 12:59:59", "2027-01-01 13:20:00"), "outside the morning window"))
ok("started 08:00 ET: logs", at("2027-01-01 13:00:00", "2027-01-01 13:20:00")$added == 2L)
ok("still logging at 12:59 ET: logs", at("2027-01-01 17:30:00", "2027-01-01 17:59:59")$added == 2L)
ok("reaches the logger at 13:00 ET: logs nothing", refused(at("2027-01-01 17:30:00", "2027-01-01 18:00:00"), "outside the morning window"))
# A day the 09:00 run misses must reach publish_web.R's stage-warning scan
# (assertion D). Its pattern is read from the source, so the two cannot drift.
warn_re <- local({
  src <- readLines(file.path(REPO_ROOT, "tools", "publish_web.R"), warn = FALSE)
  l <- src[grep("^\\.scan_stage_warnings <- function", src) + 2L]
  eval(parse(text = sub('^.*grep\\(("[^"]*").*$', "\\1", l))[[1]])
})
warned <- function(r) sum(grepl(warn_re, strsplit(r$out, "\n")[[1]]))
missed_day <- at("2027-01-01 20:00:00", "2027-01-01 20:10:00")
ok("marker A after the window: one [WARN] naming the games and the reason",
   warned(missed_day) == 1L && grepl("[WARN] prediction_accuracy_logger.R: 2 game(s) today without a logged forecast: the run started at 15:00 ET", missed_day$out, fixed = TRUE))
ok("marker A with ratings from the 02:00 run: one [WARN]",
   warned(night) == 1L && grepl("2 game(s) today without a logged forecast: ratings built", night$out, fixed = TRUE))
ok("marker A, one game inside the 15-minute cut-off: [WARN] for that game",
   warned(early_run) == 1L && grepl("1 game(s) today without a logged forecast: too_late", early_run$out, fixed = TRUE))
ok("a 09:00 run that logs every game: no [WARN]", warned(try_run()) == 0L)
ok("no marker, B or C: no [WARN], they are not meant to log",
   all(vapply(c("", "B", "C"), function(m) warned(try_run(slot = m)), numeric(1)) == 0))
late_now <- list(run_started = utc("2027-01-01 20:00:00"), now = utc("2027-01-01 20:10:00"))
ok("marker A refused on a day with no games: no [WARN]",
   warned(try_run(run_started = late_now$run_started, now = late_now$now, spine = fx_spine[c(1, 5), ])) == 0L)
# The schedule without today's two games that `existing` has no forecast for.
unlogged_today <- fx_spine$game_date == as.Date("2027-01-01") & !fx_spine$game_id %in% existing$game_id
ok("marker A refused when every game is already logged: no [WARN]", sum(unlogged_today) == 2L &&
   warned(try_run(run_started = late_now$run_started, now = late_now$now, spine = fx_spine[!unlogged_today, ])) == 0L)
off <- fx_spine; off$status_type_name <- "STATUS_SCHEDULED"; off$status_type_name[c(2, 4)] <- c("STATUS_POSTPONED", "STATUS_CANCELED")
ok("postponed and cancelled games are not counted as missed",
   warned(try_run(run_started = late_now$run_started, now = late_now$now, spine = off)) == 0L)
bad_spine <- try_run(run_started = late_now$run_started, now = late_now$now, spine = function() NULL)
ok("marker A refused and the schedule unreadable: still a [WARN], never an error",
   bad_spine$same && warned(bad_spine) == 1L && grepl("schedule unreadable", bad_spine$out, fixed = TRUE))
summer <- function(h) dfl$dfl_run_allowed("A", utc(paste0("2027-06-01 ", h, ":00:00")), utc(paste0("2027-06-01 ", h, ":05:00")))$ok
ok("window follows daylight saving time: 12:00Z in June is 08:00 ET, 17:00Z is 13:00 ET", summer("12") && !summer("17"))
ok("window equals the shadow test's", local({
  s <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", "shadow_forecast_lib.R"), envir = s)
  identical(lg$NBA_DAILY_FORECAST_WINDOW_HOURS_ET, s$SHADOW_WINDOW_HOURS_ET) }))

# Defaults, end to end through log_todays_predictions() with the switch on: the
# marker comes from the environment and the run start from run_full_pipeline.R's
# global pipeline_start_time.
dispatch <- function(marker, started) {
  e <- load_logger()
  sb <- tempfile("dfl-slot-"); dir.create(sb)
  e$PRED_LOG_RDS <- file.path(sb, "log.rds"); e$PRED_LOG_CSV <- file.path(sb, "log.csv")
  e$NBA_DAILY_FORECAST_ENABLED <- TRUE
  e$nba_forecast_today <- function(...) as.Date("2027-01-01")
  e$get_prediction_log <- function() existing
  real <- e$.log_game_day_predictions
  e$.log_game_day_predictions <- function(existing_log = NULL, persist = TRUE)
    real(existing_log = existing_log, persist = persist, now = run_now, spine = fx_spine,
         ratings = fx_ratings, ratings_mtime = fresh_mtime)
  if (is.null(marker)) Sys.unsetenv("FRONT_OFFICE_SLOT") else Sys.setenv(FRONT_OFFICE_SLOT = marker)
  if (!is.null(started)) assign("pipeline_start_time", started, envir = globalenv())
  on.exit({ Sys.unsetenv("FRONT_OFFICE_SLOT")
            if (!is.null(started)) rm("pipeline_start_time", envir = globalenv()) })
  out <- capture.output(res <- e$log_todays_predictions())
  list(n = nrow(res), wrote = file.exists(e$PRED_LOG_RDS), out = paste(out, collapse = "\n"))
}
d <- dispatch("A", run_start)
ok("switch on, marker A, pipeline run: rows written", d$n == 3L && d$wrote)
d <- dispatch(NULL, run_start)
ok("switch on, no marker (aggregator change missing, or a run by hand): nothing written, log says so",
   d$n == 1L && !d$wrote && grepl("nothing logged. FRONT_OFFICE_SLOT is not set", d$out, fixed = TRUE))
for (m in c("B", "C")) {
  d <- dispatch(m, run_start)
  ok(sprintf("switch on, refresh slot marker %s: nothing written, log says so", m),
     d$n == 1L && !d$wrote && grepl(sprintf('FRONT_OFFICE_SLOT is "%s"', m), d$out, fixed = TRUE))
}
d <- dispatch("A", NULL)
ok("switch on, logger run outside the pipeline: nothing written", d$n == 1L && !d$wrote)
ok("run_full_pipeline.R records pipeline_start_time before any stage", {
  src <- readLines(file.path(REPO_ROOT, "run_full_pipeline.R"), warn = FALSE)
  a <- grep("^pipeline_start_time <- Sys\\.time\\(\\)", src); b <- grep("^run_stage\\(", src)
  length(a) == 1L && a < min(b)
})
ok("schedule_daily.bat, shared by all three runs, does not set the marker",
   !any(grepl("FRONT_OFFICE_SLOT", readLines(file.path(REPO_ROOT, "schedule_daily.bat"), warn = FALSE))))

# US Eastern date.
ok("04:30Z on Jan 1 is still Dec 31 in New York",
   lg$nba_forecast_today(utc("2027-01-01 04:30:00")) == as.Date("2026-12-31"))
ok("05:00Z on Jan 1 is Jan 1 in New York",
   lg$nba_forecast_today(utc("2027-01-01 05:00:00")) == as.Date("2027-01-01"))
# The machine says Jan 1 but New York is still on Dec 31: the switch stays inactive.
et <- load_logger()
et$NBA_DAILY_FORECAST_ENABLED <- TRUE
et$Sys.Date <- function() as.Date("2027-01-01")
et$nba_forecast_today <- function(...) as.Date("2026-12-31")
et$.log_game_day_predictions <- function(...) stop("game-day path reached")
ok("the switch is judged on the Eastern date, not the machine's",
   !fails(capture.output(et$log_todays_predictions(existing_log = existing))))

cat(sprintf("\n%d checks, %d failure(s)\n", checks, failures))
if (failures > 0L) quit(status = 1L)
