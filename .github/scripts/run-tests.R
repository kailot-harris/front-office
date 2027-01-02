# Run every tests/test_*.R in its own R process and aggregate the results.
#
# Each file is a self-contained script that prints PASS/FAIL lines and exits
# non-zero on failure (there is no testthat harness here). A separate process
# per file keeps one file's global state out of the next one's.
#
# A repository state with no test files is reported, not treated as a pass with
# a green tick and nothing behind it. It is also not a failure: tests/ arrives
# with the stage-bootstrap work, and main is expected to be without it until
# that merges.

tests <- sort(Sys.glob(file.path("tests", "test_*.R")))

summarise <- function(lines) {
  path <- Sys.getenv("GITHUB_STEP_SUMMARY")
  if (nzchar(path)) cat(paste(lines, collapse = "\n"), "\n", file = path, append = TRUE)
  cat(paste(lines, collapse = "\n"), "\n")
}

if (length(tests) == 0L) {
  summarise(c("### R tests: none found",
              "",
              "`tests/test_*.R` matched no files, so nothing ran.",
              "This is expected only until the stage-bootstrap tests land on this branch."))
  quit(status = 0L)
}

rscript <- file.path(R.home("bin"), "Rscript")

# Two files at a time (R_TEST_WORKERS, default 2), each in its own R process as before, so the step
# takes about half as long (scheduled CI timed out on 2026-12-23 and 2026-12-24, front-office#519).
# The step's limit is 35 minutes: a step sharing the CI machine runs up to about 4 times slower
# (NBA_analytics#733).
# - Order: the other files in sorted order, then the SERIAL files, each alone, in sorted order.
#   SERIAL files write into the checkout (cache/, web/public/media/ ...) or read what another test
#   writes there; running them last keeps them from holding up the queue and keeps every other
#   file from seeing what they write. How the list was made: the note above SERIAL.
# - Output: "started <file>" when a file starts; its whole output, then its time, when it ends.
#   Every 60 s, the files still running. A process that crashes counts as a failure.
# - Time: once R_TEST_BUDGET_SECS (default 2040, one minute under the step's limit) have passed,
#   the files still running are named with the end of their output, stopped and failed, and the
#   files never started are listed, so a timeout says where the time went.
# How SERIAL was made (2026-12-25): every test file was run alone, in order, on a fresh checkout
# with an empty cache/, as CI has, and the checkout was listed before and after each one. Three
# left files behind: test_phase3_viz.R (web/public/media/), test_phase4_viz.R (cache/ GIFs and
# logos), test_phase5_maintenance.R (web/test-results/). test_phase2_viz.R deletes and rebuilds
# cache images when cache data is present (it skips on CI, so the probe could not see it). Added
# because they read those places or run web/ scripts: the three batch viz tests and
# test_publish_gate_components.R. A new test that writes into the checkout goes here.
SERIAL <- file.path("tests", c("test_batch_a_viz.R", "test_batch_b_viz.R", "test_batch_c_viz.R",
                               "test_phase2_viz.R", "test_phase3_viz.R", "test_phase4_viz.R",
                               "test_phase5_maintenance.R", "test_publish_gate_components.R"))
# R_TEST_SERIAL (comma-separated paths, or "none") replaces the list; only tests/test_run_tests.R
# uses it, to run this script on a small suite of its own.
ser_env <- Sys.getenv("R_TEST_SERIAL")
if (nzchar(ser_env)) {
  SERIAL <- if (identical(ser_env, "none")) character(0) else strsplit(ser_env, ",", fixed = TRUE)[[1]]
  cat(sprintf("R_TEST_SERIAL is set: the run-alone list is %s\n",
              if (length(SERIAL)) paste(SERIAL, collapse = ", ") else "empty"))
}
# Each name must match a test file exactly as listed above ("tests/test_x.R"); any other spelling
# would silently turn running alone off for that file.
missing_serial <- setdiff(SERIAL, tests)
if (length(missing_serial)) stop("SERIAL names files that are not in the test list (write them as tests/test_<name>.R): ",
                                 paste(missing_serial, collapse = ", "), call. = FALSE)
num_env <- function(name, default) {
  v <- suppressWarnings(as.numeric(Sys.getenv(name, default)))
  if (is.na(v) || v < 1) stop(name, " must be a number >= 1", call. = FALSE)
  v
}
workers <- as.integer(num_env("R_TEST_WORKERS", "2")); budget <- num_env("R_TEST_BUDGET_SECS", "2040")

tests <- c(setdiff(tests, SERIAL), intersect(tests, SERIAL))
results <- data.frame(file = tests, status = NA_integer_, seconds = NA_real_, stringsAsFactors = FALSE)
work <- tempfile("rtests"); dir.create(work)
logf <- file.path(work, sprintf("%03d.log", seq_along(tests)))
procs <- vector("list", length(tests)); started <- rep(NA_real_, length(tests))
t_start <- proc.time()[["elapsed"]]; now <- function() proc.time()[["elapsed"]]
running <- function() which(!is.na(started) & is.na(results$status))
show_file <- function(i) {
  cat(sprintf("\n================ %s ================\n", tests[[i]]))
  if (file.exists(logf[[i]])) writeLines(readLines(logf[[i]], warn = FALSE))
  cat(sprintf("---------------- %s: %.0f s%s ----------------\n", tests[[i]], results$seconds[[i]],
              if (results$status[[i]] != 0L) sprintf(", exit %d", results$status[[i]]) else ""))
}
# Stops whatever file i started that is still running, and says so: the pids killed, or the error.
# kill_tree() returns a named integer vector: the pids, named by process name.
stop_leftovers <- function(i) tryCatch({
  k <- procs[[i]]$kill_tree()
  if (length(k)) cat(sprintf("stopped %d process(es) left running by %s: pid %s\n", length(k), tests[[i]],
                             paste(sprintf("%s (%s)", k, names(k)), collapse = ", ")))
}, error = function(e) cat(sprintf("could not stop processes left by %s: %s\n", tests[[i]], conditionMessage(e))))
next_i <- 1L; last_beat <- now(); out_of_time <- FALSE
while (next_i <= length(tests) || length(running())) {
  for (i in running()) if (!procs[[i]]$is_alive()) {
    st <- procs[[i]]$get_exit_status()
    results$status[[i]] <- if (is.null(st) || is.na(st)) 1L else as.integer(st)
    results$seconds[[i]] <- now() - started[[i]]
    # A process the file started and left running (even after a pass) is stopped, so it cannot
    # overlap the next file, a run-alone file included.
    stop_leftovers(i)
    show_file(i)
  }
  if (now() - t_start > budget) { out_of_time <- TRUE; break }
  while (next_i <= length(tests)) {
    r <- running()
    can <- if (tests[[next_i]] %in% SERIAL) !length(r) else length(r) < workers
    if (!can) break
    cat(sprintf("started %s (%.0f s into the step)\n", tests[[next_i]], now() - t_start))
    procs[[next_i]] <- processx::process$new(rscript, tests[[next_i]], stdout = logf[[next_i]], stderr = "2>&1")
    started[[next_i]] <- now(); next_i <- next_i + 1L
  }
  if (now() - last_beat >= 60) {
    r <- running(); last_beat <- now()
    cat(sprintf("still running at %.0f s: %s\n", now() - t_start,
                paste(sprintf("%s (%.0f s)", tests[r], now() - started[r]), collapse = ", ")))
  }
  Sys.sleep(0.2)
}
if (out_of_time) {
  cat(sprintf("\n######## out of time: %.0f s used of R_TEST_BUDGET_SECS = %.0f ########\n", now() - t_start, budget))
  for (i in running()) {
    tryCatch(procs[[i]]$kill_tree(), error = function(e) procs[[i]]$kill())   # its own children too
    results$status[[i]] <- 124L; results$seconds[[i]] <- now() - started[[i]]
    cat(sprintf("still running, stopped: %s after %.0f s; the end of its output:\n", tests[[i]], results$seconds[[i]]))
    if (file.exists(logf[[i]])) writeLines(tail(readLines(logf[[i]], warn = FALSE), 20L))
  }
  never <- which(is.na(started))
  if (length(never)) cat(sprintf("never started (%d): %s\n", length(never), paste(tests[never], collapse = ", ")))
  results <- results[!is.na(started), , drop = FALSE]
}

failed <- results[results$status != 0L, , drop = FALSE]

slowest <- head(results[order(-results$seconds), , drop = FALSE], 10L)
summarise(c(
  sprintf("### R tests: %d file(s) run, %d failure(s), %.0f s in all, %d at a time (%d run alone)%s", nrow(results), nrow(failed), now() - t_start, workers, sum(results$file %in% SERIAL),
          if (out_of_time) sprintf("; OUT OF TIME, %d file(s) never started", length(tests) - nrow(results)) else ""),
  "",
  "| test file | exit code | seconds |",
  "| --- | --- | --- |",
  sprintf("| `%s` | %s | %.0f |", results$file,
          ifelse(results$status == 0L, "0 (pass)", paste0(results$status, " (fail)")), results$seconds),
  "",
  "Slowest files:",
  "",
  sprintf("- `%s`: %.0f s", slowest$file, slowest$seconds)
))

if (nrow(failed) || out_of_time) quit(status = 1L)
