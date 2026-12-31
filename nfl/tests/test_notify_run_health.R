# ==============================================================================
# tests/test_notify_run_health.R - the ops alert describes the run as it went (NFL_analytics#494).
# Offline: the real run_stage() and log writer, planted stages in a temporary folder, no message sent.
# Run: Rscript tests/test_notify_run_health.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  cond <- tryCatch(cond, error = function(e) { detail <<- conditionMessage(e); FALSE })
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
source("config.R")
source("logging_utils.R")
NOTIFY_OPS_LIBRARY_ONLY <- TRUE
suppressPackageStartupMessages(source("notify_pipeline_ops.R"))
# The orchestrator runs every stage when sourced, so only its functions are taken from it.
pipeline_code <- parse("run_full_pipeline.R")
for (e in pipeline_code) if (is.call(e) && identical(e[[1]], as.name("<-")) && is.call(e[[3]]) && identical(e[[3]][[1]], as.name("function"))) eval(e, globalenv())

tmp <- tempfile("run_health_"); dir.create(tmp)
LOG_DIR <- tmp; LOG_FILE <- file.path(tmp, "nfl_pipeline.log")
.log_get_con <- function() stop("no log database in this test")
CACHE_DIR <- tmp
for (nm in c("CACHE_SCHEDULES", "CACHE_PREDICTION_ACCURACY_LOG", "CACHE_INJURIES")) assign(nm, file.path(tmp, "none.rds"))
hooks <- c("DISCORD_OPS_WEBHOOK_URL", "NFL_DISCORD_OPS_WEBHOOK_URL")
Sys.unsetenv(hooks)
posted <- NULL; n_posts <- 0L; answer <- 204
POST <- function(url, body, ...) { posted <<- body; n_posts <<- n_posts + 1L; list(status_code = answer) }   # nothing leaves the machine

gov <- list(total_games = 100L, su_accuracy = .6, rolling_su_accuracy = .6, brier_score = .22, brier_skill_score_tossup = .1,
            log_loss = .6, ece = .03)
stage <- function(code, name = "planted_stage.R") { f <- file.path(tmp, name); writeLines(code, f); f }
quiet <- function(expr) invisible(capture.output(suppressWarnings(suppressMessages(expr))))
begin <- function() quiet(log_info("Pipeline run started.", script = "run_full_pipeline.R"))
# One planted run, then the notifier. Returns the first embed and everything that would be sent.
run <- function(stages, start = TRUE, with_gov = TRUE, set = TRUE) {
  if (start) begin()
  quiet(stages)
  gov_file <- file.path(tmp, "accuracy_governance.rds")
  if (with_gov) saveRDS(gov, gov_file) else unlink(gov_file)
  posted <<- NULL
  if (set) Sys.setenv(DISCORD_OPS_WEBHOOK_URL = "http://localhost/test")
  on.exit(Sys.unsetenv(hooks))
  out <- capture.output(run_notify_pipeline_ops("NFL"))
  list(text = paste(unlist(lapply(posted$embeds, function(e) c(e$title, e$description))), collapse = "\n"),
       color = posted$embeds[[1]]$color, out = paste(out, collapse = "\n"))
}
claims_success <- function(r) grepl("success|healthy|white_check_mark|zero detected", r$text, ignore.case = TRUE)
shown <- function(r) substr(gsub("\n", " / ", r$text), 1, 300)

good <- stage("planted_fine <- function() TRUE", "good_stage.R")
fine <- function() run_stage(good, "Good stage", call_fn = "planted_fine")
r_ok <- run(fine())
ok("NRH-01 a clean run is called successful", grepl("Completed Successfully", r_ok$text), shown(r_ok))

boom <- stage("planted_boom <- function() stop('private detail from a provider')")
for (g in c(TRUE, FALSE)) {
  tag <- if (g) "" else " (no governance file)"
  r <- run({ fine(); run_stage(boom, "Planted failure", call_fn = "planted_boom"); fine() }, with_gov = g)
  ok(paste0("NRH-02 a failed stage is never a success", tag), nzchar(r$text) && !claims_success(r), shown(r))
  ok(paste0("NRH-03 and the stage is named, without the error text", tag),
     grepl("planted_stage.R", r$text) && !grepl("private detail", r$text), shown(r))
  warns <- stage("planted_warns <- function() log_warn('No depth chart: held back.', call = 'x()')")
  r <- run(run_stage(warns, "Planted warning", call_fn = "planted_warns"), with_gov = g)
  ok(paste0("NRH-04 a warning raised by a stage is never a success, and is shown", tag),
     nzchar(r$text) && !claims_success(r) && grepl("No depth chart: held back.", r$text, fixed = TRUE), shown(r))
}
ok("NRH-05 the colour is not the one of a clean run", !identical(r$color, r_ok$color))
r <- run(run_stage(file.path(tmp, "absent.R"), "Absent"))
ok("NRH-06 a skipped stage is reported", !claims_success(r) && grepl("absent.R", r$text), shown(r))
r <- run(run_stage(good, "No such function", call_fn = "not_defined_anywhere"))
ok("NRH-07 a stage whose function does not exist is reported", !claims_success(r) && grepl("not_defined_anywhere", r$text), shown(r))
r <- run(run_stage(good, "Old output", call_fn = "planted_fine", output = local({
  f <- file.path(tmp, "old.json"); writeLines("{}", f); Sys.setFileTime(f, Sys.time() - 86400); f })))
ok("NRH-08 an output that was not rewritten is reported", !claims_success(r) && grepl("old.json", r$text), shown(r))

r <- run(fine())
ok("NRH-09 problems of an earlier run are not carried over", grepl("Completed Successfully", r$text), shown(r))
r <- run({ for (i in 1:40) log_warn(paste("Planted warning", i, strrep("x", 400))); run_stage(boom, "Planted failure", call_fn = "planted_boom") })
ok("NRH-10 many warnings: the failure comes first, the count is given and Discord's limit is kept",
   regexpr("planted_stage.R", r$text) < regexpr("Planted warning", r$text) && grepl("40 warnings", r$text) && nchar(r$text) < 5000,
   paste(nchar(r$text), shown(r)))
unlink(LOG_FILE)
r <- run(NULL, start = FALSE)
ok("NRH-11 no log: not called successful, says it could not be checked", !claims_success(r) && grepl("could not be checked", r$text), shown(r))
quiet(log_info("half a log"))
r <- run(NULL, start = FALSE)
ok("NRH-12 a log without the start of the run: the same", !claims_success(r) && grepl("could not be checked", r$text), shown(r))
saveRDS(data.frame(home_team = "KC", away_team = "LV", home_score = NA, away_score = NA, week = 1L), CACHE_SCHEDULES)
r <- run(fine())
ok("NRH-13 a problem the notifier finds itself is not a success either", !claims_success(r) && grepl("no location", r$text), shown(r))
unlink(CACHE_SCHEDULES)

r <- run({
  log_warn("Something else.")
  log_warn("nflreadr load failed for season 1: provider text https://example.test/x", script = "a_stage.R")
  log_warn("The 2026 depth chart cannot be used: it could not be read. The adjustment is held back: no quarterback adjustment for any team.", script = "team_ratings_engine.R")
})
ok("NRH-19 the quarterback and depth-chart warnings come first",
   regexpr("could not be read. The adjustment is held back: no quarterback adjustment for any team.", r$text, fixed = TRUE) %in% seq_len(regexpr("Something else", r$text)), shown(r))
ok("NRH-20 error text inside a stage's own warning stays in the log",
   grepl("nflreadr load failed for season 1 (details are in the log)", r$text, fixed = TRUE) && !grepl("provider text|example.test", r$text), shown(r))

cat("--- nothing sent, and why ---\n")
r <- run({ fine(); run_stage(boom, "Planted failure", call_fn = "planted_boom") }, set = FALSE)
ok("NRH-14 no address: the output says nothing was sent and why",
   is.null(posted) && grepl("Nothing was sent: neither DISCORD_OPS_WEBHOOK_URL nor NFL_DISCORD_OPS_WEBHOOK_URL is set.", r$out, fixed = TRUE), r$out)
ok("NRH-15 and still lists what went wrong", grepl("planted_stage.R", r$out), r$out)
ok("NRH-16 CLAUDE.md has the same line", any(grepl("Nothing was sent: neither DISCORD_OPS_WEBHOOK_URL nor NFL_DISCORD_OPS_WEBHOOK_URL is set.",
                                                   readLines("CLAUDE.md", warn = FALSE), fixed = TRUE)))
answer <- 500; r <- run(fine()); answer <- 204
ok("NRH-17 a message that was refused is logged as a warning", any(grepl("[WARN]", readLines(LOG_FILE), fixed = TRUE)))

cat("--- one message for each run ---\n")
stage_calls <- Filter(function(e) is.call(e) && identical(e[[1]], as.name("run_stage")) && identical(e[[2]], "notify_pipeline_ops.R"), as.list(pipeline_code))
rm(NOTIFY_OPS_LIBRARY_ONLY); n_posts <- 0L
Sys.setenv(DISCORD_OPS_WEBHOOK_URL = "http://localhost/test")
begin(); quiet(eval(stage_calls[[1]], globalenv()))
Sys.unsetenv(hooks)
ok("NRH-18 the pipeline's notifier stage sends one message", length(stage_calls) == 1L && n_posts == 1L, paste(n_posts, "sent"))

unlink(tmp, recursive = TRUE)
cat(sprintf("\n%s\n", if (failures == 0L) "All run-health tests passed." else sprintf("%d FAILED", failures)))
if (failures > 0L) quit(status = 1)
