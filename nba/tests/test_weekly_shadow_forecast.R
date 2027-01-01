# ==============================================================================
# tests/test_weekly_shadow_forecast.R  (NBA_analytics#699)
#
# The weekly shadow step (tools/weekly_shadow_forecast.R), its place in
# schedule_daily.bat, and the one-off file of the 30 site forecasts of
# 2026-12-29. That the step cannot hold up or fail the daily run is tested on
# Windows by tools/test_weekly_shadow_step.ps1.
#
# Usage: Rscript tests/test_weekly_shadow_forecast.R
# ==============================================================================

suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })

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
  if (isTRUE(tryCatch(cond, error = function(e) { cat(sprintf("        error: %s\n", conditionMessage(e))); FALSE })))
    cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
`%||%` <- function(a, b) if (is.null(a)) b else a
err_msg <- function(expr) tryCatch({ force(expr); "" }, error = function(e) conditionMessage(e))
utc <- function(x) as.POSIXct(x, tz = "UTC")
new_dir <- function() { d <- tempfile("shadow-timing-"); dir.create(d); normalizePath(d, winslash = "/") }
bytes <- function(p) if (file.exists(p)) readBin(p, "raw", file.info(p)$size) else raw(0)

load_tool <- function(f) { e <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", f), envir = e); e }
st <- load_tool("shadow_timing_log.R")
ws <- load_tool("weekly_shadow_forecast.R")
bf <- load_tool("backfill_weekly_shadow_2026_12_29.R")
git_status <- function() system2("git", c("-C", shQuote(REPO_ROOT), "status", "--porcelain", "--ignored"), stdout = TRUE)
status_before <- git_status()

# ---- fixtures ----------------------------------------------------------------------
# The season opens on Tuesday 2026-10-20, so weeks run Tuesday to Monday.
game <- function(id, date, start, home, away) data.frame(
  game_id = id, game_date = as.Date(date), start_date = start,
  home_short_display_name = home, away_short_display_name = away,
  home_abbreviation = ab[[home]], away_abbreviation = ab[[away]],
  status_type_completed = FALSE, home_winner = NA, stringsAsFactors = FALSE)
ab <- c(Celtics = "BOS", Knicks = "NYK", Heat = "MIA", Lakers = "LAL", Stars = "STR")
SPINE <- rbind(
  game("100", "2026-10-20", "2026-10-20T23:00Z", "Celtics", "Knicks"),
  game("101", "2027-01-05", "2027-01-06T00:30Z", "Knicks", "Celtics"),
  game("102", "2027-01-06", "2027-01-07T00:30Z", "Heat", "Lakers"),
  game("103", "2027-01-11", "2027-01-12T01:00Z", "Celtics", "Heat"),
  game("104", "2027-01-12", "2027-01-13T01:00Z", "Lakers", "Knicks"))
RATINGS <- local({
  bu <- c(4, 2, -1, 1); ra <- c(5, 1, 0, 2); sf <- c(1, 3, -2, 0); em <- c(2, 2, 1, -3)
  data.frame(team = unname(ab[1:4]), team_name = names(ab)[1:4],
             ensemble_net_rating = 0.35 * bu + 0.25 * ra + 0.20 * sf + 0.20 * em, rating_disagreement_sd = 1,
             rating_bottom_up = bu, rating_rapm = ra, rating_shot_fatigue = sf, rating_embeddings = em)
})
TUE <- utc("2027-01-05 07:35:00")   # 02:35 US Eastern
proj <- ws$ws_projector(REPO_ROOT)
cache_with <- function(spine = SPINE, built = TUE - 600) {
  d <- new_dir()
  saveRDS(spine, file.path(d, sprintf("matchups_schedule_%s.rds", get("MATCHUPS_HOOPR_SEASON", proj))))
  p <- file.path(d, "ensemble_team_ratings.rds"); saveRDS(RATINGS, p)
  if (is.null(built)) unlink(p) else Sys.setFileTime(p, built)
  d
}
run <- function(now = TUE, dir = new_dir(), cache = cache_with()) {
  r <- NULL
  out <- utils::capture.output(r <- ws$weekly_shadow_run(REPO_ROOT, dir = dir, cache_dir = cache, clock = function() now))
  list(result = r, out = paste(out, collapse = "\n"), dir = dir, rows = st$read_shadow_timing(dir))
}

# ---- the step ------------------------------------------------------------------------
cat("weekly step\n")
a <- run()
ok("on the week's first day the whole Tuesday-to-Monday week is saved, and no other game",
   identical(a$rows$game_id, c("101", "102", "103")))
ok("the rows are weekly shadow rows that name the step as their source",
   all(a$rows$timing == "weekly") && all(a$rows$role == "shadow") && all(a$rows$source == "weekly shadow step"))
ok("the generated time is the clock and the model run is the ratings file's time",
   all(a$rows$forecast_generated_at == "2027-01-05T07:35:00Z") && all(a$rows$model_run_at == "2027-01-05T07:25:00Z"))
ok("the model version is this checkout's commit",
   nzchar(a$rows$model_version[1]) && startsWith(
     system2("git", c("-C", shQuote(REPO_ROOT), "rev-parse", "HEAD"), stdout = TRUE), a$rows$model_version[1]))
ok("the numbers are the weekly projector's own", local({
  s <- SPINE[SPINE$game_id %in% c("101", "102", "103"), ]
  pj <- ws$ws_projector(REPO_ROOT, cache_with())
  p <- as.data.frame(pj$.pwp_build_week_projections(s, SPINE, pj$.pwp_ratings(), TUE))
  isTRUE(all.equal(as.numeric(a$rows$home_win_prob), p$predicted_home_win_prob)) }))
ok("the published switch does not trim the shadow week", local({
  pj <- ws$ws_projector(REPO_ROOT)
  nrow(pj$.pwp_apply_daily_cutover(SPINE, TRUE, as.Date("2027-01-01"))) == 1L && nrow(a$rows) == 3L }))
b <- run(now = TUE + 6.7 * 3600, dir = a$dir, cache = cache_with(built = TUE + 6.6 * 3600))
ok("a second run the same morning changes nothing", identical(b$rows, a$rows) && grepl("0 saved, 3 already there", b$out))
ok("a second run adds a game the first one missed", local({
  d <- new_dir(); run(dir = d, cache = cache_with(SPINE[SPINE$game_id != "102", ]))
  identical(sort(run(now = TUE + 6.7 * 3600, dir = d, cache = cache_with(built = TUE + 6.6 * 3600))$rows$game_id),
            c("101", "102", "103")) }))
ok("the 02:00 run's rows and the 09:00 run's have different sources, also in one file", local({
  d <- new_dir(); run(dir = d, cache = cache_with(SPINE[SPINE$game_id != "102", ]))
  r <- run(now = TUE + 6.7 * 3600, dir = d, cache = cache_with(built = TUE + 6.6 * 3600))$rows
  late <- r$game_id == "102"
  all(r$source[late] == "weekly shadow step; game-morning run") && all(r$source[!late] == "weekly shadow step") }))
ok("a row made from 06:00 US Eastern on is a game-morning one, before it is not", local({
  src <- function(t) unique(run(now = utc(t), cache = cache_with(built = utc(t) - 600))$rows$source)
  identical(c(src("2027-01-05 10:59:00"), src("2027-01-05 11:00:00")),
            c("weekly shadow step", "weekly shadow step; game-morning run")) }))
skips <- function(r, text) nrow(r$rows) == 0L && !length(list.files(r$dir)) && grepl(text, r$out) && !grepl("WARN", r$out)
ok("Wednesday is not due", skips(run(now = TUE + 86400, cache = cache_with(built = TUE + 86400 - 600)), "not due"))
ok("Tuesday afternoon is not due: a re-run is no weekly morning forecast",
   skips(run(now = utc("2027-01-05 18:00:00"), cache = cache_with(built = utc("2027-01-05 17:50:00"))), "not due"))
ok("Tuesday 12:59 US Eastern still is",
   nrow(run(now = utc("2027-01-05 17:59:00"), cache = cache_with(built = utc("2027-01-05 17:50:00")))$rows) == 3L)
ok("a week without games saves nothing", skips(run(cache = cache_with(SPINE[SPINE$game_id %in% c("100", "104"), ])), "no games"))
stopped <- function(text, ...) {
  d <- new_dir(); m <- err_msg(run(dir = d, ...))
  if (!grepl(text, m)) cat("        got:", m, "\n")
  grepl(text, m) && !length(list.files(d))
}
ok("yesterday's ratings stop it", stopped("ratings written 2027-01-04", cache = cache_with(built = TUE - 86400)))
ok("missing ratings stop it", stopped("ratings file missing", cache = cache_with(built = NULL)))
ok("a missing shadow folder stops it and is not made", local({
  d <- file.path(new_dir(), "none")
  grepl("does not exist", err_msg(ws$weekly_shadow_run(REPO_ROOT, dir = d, cache_dir = cache_with(), clock = function() TUE))) &&
    !dir.exists(d) }))
star <- run(cache = cache_with(rbind(SPINE, game("105", "2027-01-08", "2027-01-09T01:00Z", "Stars", "Heat"))))
ok("a game with an unrated team is left out with a warning; the others are saved",
   identical(star$rows$game_id, c("101", "102", "103")) && grepl("\\[WARN\\].*105.*no rating", star$out))
late <- run(cache = cache_with(rbind(SPINE, game("106", "2027-01-05", "2027-01-05T07:00Z", "Lakers", "Heat"))))
ok("a game that has tipped off is refused with a warning; the others are saved",
   identical(sort(late$rows$game_id), c("101", "102", "103")) && grepl("\\[WARN\\].*106.*tip-off", late$out))
ok("the saving clock is read after pricing: a tip-off passed meanwhile is refused", local({
  d <- new_dir(); n <- 0L
  clock <- function() { n <<- n + 1L; if (n == 1L) TUE else utc("2027-01-06 00:31:00") }
  utils::capture.output(ws$weekly_shadow_run(REPO_ROOT, dir = d, cache_dir = cache_with(), clock = clock))
  identical(st$read_shadow_timing(d)$game_id, c("102", "103")) }))
ok("the default folder is beside the other shadow files, outside the checkout", local({
  old <- Sys.getenv("NBA_TIMING_SHADOW_DIR", unset = NA); Sys.unsetenv("NBA_TIMING_SHADOW_DIR")
  on.exit(if (!is.na(old)) Sys.setenv(NBA_TIMING_SHADOW_DIR = old))
  d1 <- ws$ws_default_dir("C:/w/NBA Analytics"); Sys.setenv(NBA_TIMING_SHADOW_DIR = "C:/other")
  d2 <- ws$ws_default_dir("C:/w/NBA Analytics"); Sys.unsetenv("NBA_TIMING_SHADOW_DIR")
  identical(c(d1, d2), c("C:/w/shadow_forecast/nba_timing", "C:/other")) }))
ok("run as a script, a failure is a [WARN] line and exit 1", local({
  Sys.setenv(NBA_TIMING_SHADOW_DIR = file.path(tempdir(), "no-such-folder")); on.exit(Sys.unsetenv("NBA_TIMING_SHADOW_DIR"))
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
    shQuote(file.path(REPO_ROOT, "tools", "weekly_shadow_forecast.R")), stdout = TRUE, stderr = TRUE))
  identical(attr(out, "status"), 1L) && any(grepl("^\\[WARN\\] weekly shadow: .*does not exist", out)) }))

# ---- its place in the daily run ---------------------------------------------------------
cat("schedule_daily.bat\n")
bat <- readLines(file.path(REPO_ROOT, "schedule_daily.bat"), warn = FALSE)
code <- which(!grepl("^\\s*(REM|::)", bat, ignore.case = TRUE) & nzchar(trimws(bat)))
at <- function(p) code[grepl(p, bat[code])]
step <- at("weekly_shadow")
ok("the step is called once, through the wrapper, on live runs only",
   length(step) == 1L && grepl('^if "%HISTORY_LIVE%"=="1" powershell .*weekly_shadow_step\\.ps1', bat[step]))
ok("it runs after the publish, the history commit and the backup",
   length(step) == 1L && step > max(at("publish_web|commit_history\\.R|gh.* workflow run")) &&
     step > max(at("backup_accumulated_cache\\.ps1")))
ok("only the exit with the pipeline's own code follows it",
   identical(trimws(bat[code[code > step & !grepl("^echo\\.", bat[code])]]), "exit /b %PIPELINE_EXIT%"))

# ---- the 30 site forecasts of 2026-12-29 ---------------------------------------------------
cat("backfill\n")
GEN <- "2026-12-29T14:12:55Z"
site <- function(id, date, home, away, prob, margin, sched = 0.43, gen = GEN) list(
  match = list(game_id = id, game_date = date, home_team_name = home, away_team_name = away, predicted_home_win_prob = prob),
  detail = list(game_id = id, generated_at = gen, data = list(predicted_home_win_prob = prob, predicted_margin = margin,
    sigma_game = 11.9198, margin_waterfall = Map(function(k, p) list(key = k, points = p),
      c("bottom_up", "rapm", "shot_fatigue", "embeddings", "home_court", "schedule", "rounding"),
      c(0.76, -0.72, 0.08, 0.43, 0, sched, -0.01), USE.NAMES = FALSE))))
SITE <- list(site("201", "2027-01-01", "Celtics", "Spurs", 0.5324, 0.97), site("202", "2027-01-04", "Heat", "Lakers", 0.5324, 0.97))
reader <- function(games) {
  files <- c(list(matchups_slates.json = list(matchups = c(lapply(games, `[[`, "match"),
    list(list(game_id = "299", game_date = "2027-01-05", home_team_name = "Heat", away_team_name = "Celtics", predicted_home_win_prob = 0.5))))),
    setNames(lapply(games, `[[`, "detail"), sprintf("explainability/%s.json", vapply(games, function(g) g$match$game_id, ""))))
  function(path) { x <- files[[path]]; if (is.null(x)) stop("no file ", path); fromJSON(toJSON(x, auto_unbox = TRUE, digits = NA), simplifyVector = FALSE) }
}
START <- setNames(utc(c("2027-01-02 00:00:00", "2027-01-05 00:30:00")), c("201", "202"))
made <- function(games = SITE, start = START, n = length(games)) bf$backfill_rows(reader(games), start, st, proj$PWP_WEIGHTS, expected = n)
rows <- made()
ok("the games of 2027-01-01 to 01-04 are taken, and no later one", identical(rows$game_id, c("201", "202")))
ok("they carry their true generated time, not a weekly run's time", all(rows$forecast_generated_at == GEN))
ok("the source says what they are", all(rows$source == paste(
  "site forecast made 2026-12-29 09:12 US Eastern; committed 09:19 in 9ce0e744; not the 02:24 weekly run;",
  "points rounded to 2 decimals")))
ok("points and probability are the site's own", all(rows$home_win_prob == "0.5324") && all(rows$points_bottom_up == "0.7600") &&
     all(rows$points_schedule == "0.4300") && all(rows$margin_sigma == "11.9198"))
ok("model run and code version are those of that run",
   all(rows$model_run_at == "2026-12-29T14:10:45Z") && all(rows$model_version == "b6d0e0c7"))
ok("the unchanged writer takes them before the first tip-off", local({
  r <- st$append_shadow_timing(rows, new_dir(), utc("2026-12-31 17:00:00")); nrow(r$added) == 2L && nrow(r$refused) == 0L }))
ok("and refuses a game that has tipped off, true generated time or not", local({
  r <- st$append_shadow_timing(rows, new_dir(), utc("2027-01-02 00:00:00")); identical(r$refused$game_id, "201") }))
ok("another count than expected stops it", grepl("expected 30", err_msg(made(n = 30L))))
ok("a probability that differs between the two site files stops it", local({
  g <- SITE; g[[1]]$match$predicted_home_win_prob <- 0.54; grepl("differ", err_msg(made(g))) }))
ok("a forecast of another run stops it", local({
  g <- SITE; g[[2]]$detail$generated_at <- "2026-12-30T14:12:55Z"; grepl("another run", err_msg(made(g))) }))
ok("a game without a known tip-off stops it", grepl("tip-off", err_msg(made(start = START[1]))))
ok("a missing component stops it", local({
  g <- SITE; g[[1]]$detail$data$margin_waterfall[[2]] <- NULL; grepl("rapm", err_msg(made(g))) }))

ok("the checkout is unchanged", identical(git_status(), status_before))
cat(sprintf("\n%d checks, %d failed\n", checks, failures))
if (failures > 0L) quit(status = 1L)
