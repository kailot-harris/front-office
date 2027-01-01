# ==============================================================================
# tests/test_shadow_timing_log.R  (NBA_analytics#699)
#
# The shadow file for the weekly-against-daily comparison: its fields, its
# append-only writer, the tip-off check, and that no shadow row can reach the
# published forecast ledger or a published game file.
#
# Usage: Rscript tests/test_shadow_timing_log.R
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

st  <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", "shadow_timing_log.R"), envir = st)
fl  <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", "build_forecast_ledger.R"), envir = fl)
dfl <- new.env(parent = globalenv()); sys.source(file.path(REPO_ROOT, "tools", "daily_forecast_logger.R"), envir = dfl)

git_status <- function() system2("git", c("-C", shQuote(REPO_ROOT), "status", "--porcelain", "--ignored"), stdout = TRUE)
status_before <- git_status()

# ---- fixtures: rows from the real weekly pricing function ------------------------
spine <- data.frame(
  game_id = c("101", "102", "103"),
  game_date = as.Date(c("2027-01-05", "2027-01-06", "2027-01-11")),
  start_date = c("2027-01-06T00:30Z", "2027-01-07T00:30Z", "2027-01-12T01:00Z"),
  home_short_display_name = c("Knicks", "Heat", "Celtics"),
  away_short_display_name = c("Celtics", "Lakers", "Heat"),
  home_abbreviation = c("NY", "MIA", "BOS"), away_abbreviation = c("BOS", "LAL", "MIA"),
  status_type_completed = FALSE, home_winner = NA, stringsAsFactors = FALSE)
ratings <- local({
  ab <- c(Celtics = "BOS", Knicks = "NYK", Heat = "MIA", Lakers = "LAL")
  by <- function(x) c(x, setNames(unname(x), ab))
  # Made-up ratings from each team's place in the list, a different rule per
  # component, so a mixed-up component changes the result.
  i <- setNames(seq_along(ab), names(ab))
  bu <- i; ra <- max(i) - i; sf <- i %% 3; em <- i^2 / 4
  list(rating = by(0.35 * bu + 0.25 * ra + 0.20 * sf + 0.20 * em), sd = by(bu * 0 + 1), bottom_up = by(bu),
       rapm = by(ra), shot_fatigue = by(sf), embeddings = by(em), abbr = c(ab, setNames(ab, ab)), n = 4L)
})
gen <- utc("2027-01-05 07:35:00")
proj <- dfl$dfl_load_projector(REPO_ROOT)
priced <- as.data.frame(proj$.pwp_build_week_projections(spine, spine, ratings, gen))
starts <- dfl$dfl_game_start(spine)[match(priced$game_id, spine$game_id)]
build <- function(p = priced, s = starts, timing = "weekly", source = "weekly shadow step", ...) st$shadow_timing_rows(
  p, game_start = s, timing = timing, weights = proj$PWP_WEIGHTS,
  model_run_at = utc("2027-01-05 07:20:00"), model_version = "abc1234", source = source, ...)

# ---- format ------------------------------------------------------------------------
cat("fields\n")
rows <- build()
ok("one row per game, with exactly the documented columns",
   nrow(rows) == 3L && identical(names(rows), c("game_id", "game_date", "game_start", "home_team", "away_team",
     "timing", "role", "source", "forecast_generated_at", "model_run_at", "model_version", "home_win_prob",
     "prob_bottom_up", "prob_rapm", "prob_shot_fatigue", "prob_embeddings",
     "points_bottom_up", "points_rapm", "points_shot_fatigue", "points_embeddings",
     "points_home_court", "points_schedule", "margin_sigma")))
ok("each row says where it came from, and a row that does not is refused", local({
  no_source <- st$append_shadow_timing(build(source = ""), new_dir(), gen)
  all(rows$source == "weekly shadow step") && nrow(no_source$added) == 0L && all(no_source$refused$reason == "no source") }))
ok("ids, date, tip-off, timing, run and time are recorded",
   identical(rows$game_id, c("101", "102", "103")) && rows$game_date[1] == "2027-01-05" &&
   rows$game_start[1] == "2027-01-06T00:30:00Z" && all(rows$timing == "weekly") &&
   all(rows$forecast_generated_at == "2027-01-05T07:35:00Z") &&
   all(rows$model_run_at == "2027-01-05T07:20:00Z") && all(rows$model_version == "abc1234"))
ok("every row says it is a shadow forecast", identical(rows$role, rep("shadow", 3)))
ok("blended probability is the one the projector priced",
   isTRUE(all.equal(as.numeric(rows$home_win_prob), priced$predicted_home_win_prob)))
hand <- function(col, w) pnorm((priced[[col]] / w + priced$comp_home_court +
  ifelse(is.na(priced$comp_schedule), 0, priced$comp_schedule)) / priced$sigma_game)
ok("bottom-up probability",       isTRUE(all.equal(as.numeric(rows$prob_bottom_up),    hand("comp_bottom_up", 0.35),    tolerance = 1e-5)))
ok("plus-minus probability",      isTRUE(all.equal(as.numeric(rows$prob_rapm),         hand("comp_rapm", 0.25),         tolerance = 1e-5)))
ok("shot and fatigue probability", isTRUE(all.equal(as.numeric(rows$prob_shot_fatigue), hand("comp_shot_fatigue", 0.20), tolerance = 1e-5)))
ok("team similarity probability", isTRUE(all.equal(as.numeric(rows$prob_embeddings),   hand("comp_embeddings", 0.20),   tolerance = 1e-5)))
no_sched <- priced; no_sched$comp_schedule[1] <- NA
ok("a missing schedule term counts as zero", as.numeric(build(no_sched)$prob_rapm[1]) > 0 &&
   isTRUE(all.equal(as.numeric(build(no_sched)$prob_rapm[1]),
     pnorm((priced$comp_rapm[1] / 0.25 + 2.4) / priced$sigma_game[1]), tolerance = 1e-5)))
ok("an unknown timing is refused", grepl("timing", err_msg(build(timing = "monthly"))))

# ---- writer ------------------------------------------------------------------------
cat("append-only writer\n")
d <- new_dir()
r1 <- st$append_shadow_timing(rows, d, now = gen + 60)
p <- file.path(d, "forecast_timing_shadow.csv")
ok("a first write saves every game", nrow(r1$added) == 3L && file.exists(p) && nrow(st$read_shadow_timing(d)) == 3L)
ok("rows read back as written", identical(st$read_shadow_timing(d), rows))
b1 <- bytes(p)
again <- as.data.frame(proj$.pwp_build_week_projections(spine, spine,
  modifyList(ratings, list(rating = ratings$rating * 2)), gen + 3600))
again$comp_bottom_up <- again$predicted_margin - again$comp_home_court - ifelse(is.na(again$comp_schedule), 0, again$comp_schedule) -
  again$comp_rapm - again$comp_shot_fatigue - again$comp_embeddings
again_rows <- build(again)
ok("the second forecast really differs", !identical(again_rows$home_win_prob, rows$home_win_prob))
r2 <- st$append_shadow_timing(again_rows, d, now = gen + 3660)
ok("a second forecast for the same game and timing is not saved", nrow(r2$added) == 0L && nrow(r2$already) == 3L)
ok("and the file is unchanged, byte for byte", identical(bytes(p), b1))
r3 <- st$append_shadow_timing(build(timing = "daily")[1:2, ], d, now = gen + 60)
b3 <- bytes(p)
ok("the other timing for the same game is its own row", nrow(r3$added) == 2L && nrow(st$read_shadow_timing(d)) == 5L)
ok("earlier rows keep their exact bytes after an append",
   length(b3) > length(b1) && identical(b3[seq_along(b1)], b1))
ok("two rows for one game and timing in one batch are refused",
   grepl("duplicate", err_msg(st$append_shadow_timing(rows[c(1, 1), ], new_dir(), now = gen + 60))))
ok("a batch with other columns is refused",
   grepl("columns", err_msg(st$append_shadow_timing(cbind(rows, season = "2027"), new_dir(), now = gen + 60))))
damaged <- function(edit) { dd <- new_dir(); st$append_shadow_timing(rows[1:2, ], dd, now = gen + 60)
  f <- file.path(dd, "forecast_timing_shadow.csv"); writeLines(edit(readLines(f)), f); b <- bytes(f)
  m <- err_msg(st$append_shadow_timing(rows[3, ], dd, now = gen + 60)); list(msg = m, same = identical(b, bytes(f))) }
x <- damaged(function(l) character(0))
ok("an empty existing file stops the writer and is left as it was", nzchar(x$msg) && x$same)
emptied <- new_dir(); file.create(file.path(emptied, "forecast_timing_shadow.csv"))
ok("reading an empty file stops too, it is not taken for a file with no games", grepl("empty", err_msg(st$read_shadow_timing(emptied))))
x <- damaged(function(l) c(l[1:2], substr(l[3], 1, 20)))
ok("a cut-off existing row stops the writer and is left as it was", nzchar(x$msg) && x$same)
x <- damaged(function(l) c(l[1:2], l[2]))
ok("a doubled existing row stops the writer", grepl("duplicate", x$msg) && x$same)

# ---- tip-off check -----------------------------------------------------------------
cat("tip-off check\n")
refused <- function(r, now) { dd <- new_dir(); a <- st$append_shadow_timing(r, dd, now = now); list(a = a, saved = tryCatch(st$read_shadow_timing(dd), error = function(e) r[0, ])) }
late <- rows; late$forecast_generated_at[1] <- "2027-01-06T00:30:00Z"
x <- refused(late, utc("2027-01-06 00:30:00"))
ok("a row made at the tip-off is refused, the other games are saved",
   identical(x$a$refused$game_id, "101") && grepl("tip-off", x$a$refused$reason) && identical(x$saved$game_id, c("102", "103")))
# The clock at writing decides too, so a back-dated time cannot pass.
x <- refused(rows, utc("2027-01-06 03:00:00"))
ok("a row saved after the tip-off is refused, whatever time it claims",
   identical(x$a$refused$game_id, "101") && !"101" %in% x$saved$game_id)
x <- refused(rows, gen - 3600)
ok("a row dated in the future is refused", nrow(x$a$refused) == 3L && grepl("future", x$a$refused$reason[1]))
no_tip <- build(s = replace(starts, 2, as.POSIXct(NA)))
x <- refused(no_tip, gen + 60)
ok("a game with no known tip-off is refused", identical(x$a$refused$game_id, "102"))
x <- refused(build(replace(priced, "comp_rapm", replace(priced$comp_rapm, 3, NA))), gen + 60)
ok("a row with a missing component is refused, so a later run can still save it",
   identical(x$a$refused$game_id, "103") && grepl("prob_rapm", x$a$refused$reason))
x <- refused(build(replace(priced, "comp_rapm", priced$comp_rapm + 5)), gen + 60)
ok("a row whose components do not add up to its blend is refused",
   nrow(x$a$refused) == 3L && grepl("add up", x$a$refused$reason[1]))
x <- refused(replace(rows, "model_version", "abc,1234"), gen + 60)
ok("a value with a comma is refused, it would break the file", nrow(x$a$refused) == 3L && grepl("comma", x$a$refused$reason[1]))
x <- refused(replace(rows, "prob_embeddings", "1.000000"), gen + 60)
ok("a component probability of 0 or 1 is refused", nrow(x$a$refused) == 3L && grepl("between 0 and 1", x$a$refused$reason[1]))
x <- refused(replace(rows, "role", "published"), gen + 60)
ok("a row not marked shadow is refused", nrow(x$a$refused) == 3L && nrow(x$saved) == 0L)
x <- damaged(function(l) sub("2027-01-05T07:35:00Z", "2027-01-08T07:35:00Z", l, fixed = TRUE))
ok("a file already holding a row made after its tip-off stops the writer", grepl("tip-off", x$msg) && x$same)

# ---- where it may live ---------------------------------------------------------------
cat("location\n")
ok("no folder given is refused", grepl("folder", err_msg(st$append_shadow_timing(rows, "", now = gen + 60))))
for (sub in c("web/public/data", "cache", "data/history")) {
  t <- file.path(REPO_ROOT, sub)
  ok(sprintf("%s is refused", sub), grepl("inside a git work tree", err_msg(st$append_shadow_timing(rows, t, now = gen + 60))) &&
       !file.exists(file.path(t, "forecast_timing_shadow.csv")))
}

# ---- never published -------------------------------------------------------------------
cat("isolation from the published ledger and game files\n")
sched <- data.frame(game_id = spine$game_id, game_date = as.character(spine$game_date), game_start = starts,
                    home_short = spine$home_short_display_name, away_short = spine$away_short_display_name,
                    home_team = c("NYK", "MIA", "BOS"), away_team = c("BOS", "LAL", "MIA"), home_won = NA,
                    stringsAsFactors = FALSE)
cand <- function(log) fl$build_forecast_ledger_candidates(log, sched, 2027L, 0.55, now = gen + 7200)$rows
daily_log <- priced; daily_log$prediction_timestamp <- utc("2027-01-05 14:20:00")
published <- cand(daily_log)
ok("the ledger builder does publish the real log rows (control)", length(published) == 3L)
ok("the ledger builder finds no forecast in the shadow file", length(cand(st$read_shadow_timing(d))) == 0L)
mixed <- suppressWarnings(dplyr::bind_rows(mutate(daily_log, across(everything(), as.character)), st$read_shadow_timing(d)))
mixed$season <- as.integer(mixed$season); mixed$predicted_home_win_prob <- as.numeric(mixed$predicted_home_win_prob)
mixed$prediction_timestamp <- c(daily_log$prediction_timestamp, rep(as.POSIXct(NA), nrow(mixed) - 3L))
ok("shadow rows mixed into the log leave the ledger rows identical", identical(cand(mixed), published))
payload <- function(r) fl$forecast_ledger_payload(r, "2026-27", gen + 86400)
ok("the ledger contract accepts the published rows (control)", identical(err_msg(fl$validate_forecast_ledger(payload(published))), ""))
ok("the ledger contract refuses a raw shadow row",
   nzchar(err_msg(fl$validate_forecast_ledger(payload(c(published[-1], list(as.list(rows[1, ]))))))))
# A complete ledger row that also carries one shadow column.
ok("the ledger contract refuses a ledger row carrying a shadow field",
   grepl("101.*fields", err_msg(fl$validate_forecast_ledger(payload(c(published[-1], list(c(published[[1]], role = "shadow"))))))))
# If someone renames the columns, only the values give a shadow row away.
smuggled <- cand(priced)
ok("a shadow forecast passed off as a published row is found", identical(st$shadow_timing_leaks(rows, smuggled), c("101", "102", "103")))
ok("published forecasts of the same games are not flagged", length(st$shadow_timing_leaks(rows, published)) == 0L)

# Only these files may name the shadow file, its library or its columns. A
# builder or page that starts reading it must be added here, on purpose, and
# must never write the ledger or a game file (#700 plans its own file).
ALLOWED <- c("README.md", "tests/test_shadow_timing_log.R", "tests/test_weekly_shadow_forecast.R",
             "tools/backfill_weekly_shadow_2026_12_29.R", "tools/backup_accumulated_cache.ps1",
             "tools/shadow_timing_log.R", "tools/test_backup_accumulated_cache.ps1", "tools/weekly_shadow_forecast.R")
names_shadow <- function(root) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(root), "grep", "--untracked", "-l", "-E",
    shQuote("forecast_timing_shadow|shadow_timing|prob_shot_fatigue|prob_embeddings")), stdout = TRUE, stderr = TRUE))
  if (!(attr(out, "status") %||% 0L) %in% c(0L, 1L)) stop("git grep failed: ", paste(out, collapse = " "))
  sort(as.character(out))
}
found <- names_shadow(REPO_ROOT)
cat(sprintf("        files naming it: %s\n", paste(found, collapse = ", ")))
ok("no builder, page or published file names the shadow file", all(found %in% ALLOWED))
ok("the search does see this library (control)", "tools/shadow_timing_log.R" %in% found)
fx <- new_dir(); system2("git", c("init", "-q", shQuote(fx)))
dir.create(file.path(fx, "web", "public", "data"), recursive = TRUE)
writeLines('x <- read.csv("forecast_timing_shadow.csv")', file.path(fx, "build_matchups_dataset.R"))
writeLines('{"prob_shot_fatigue": 0.5}', file.path(fx, "web", "public", "data", "game.json"))
ok("the search catches a game builder that reads it and a data file that holds it",
   identical(names_shadow(fx), c("build_matchups_dataset.R", "web/public/data/game.json")))

ok("the checkout is unchanged", identical(git_status(), status_before))
cat(sprintf("\n%d checks, %d failed\n", checks, failures))
if (failures > 0L) quit(status = 1L)
