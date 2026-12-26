# ==============================================================================
# tests/test_run_tests.R - the CI R-test runner fails closed (NBA_analytics#623)
#
# Runs .github/scripts/run-tests.R on small suites of its own in a temporary
# folder and checks that every way a file can go wrong fails the step:
# a non-zero exit, a crash, running out of time (the files still running are
# named and the files never started are listed), and a misspelled run-alone
# name. Also checks that a run-alone file runs last and alone, and that a
# process a passing file leaves behind is stopped.
#
# Usage: Rscript tests/test_run_tests.R   (from the repository root)
# ==============================================================================

runner <- normalizePath(file.path(".github", "scripts", "run-tests.R"), mustWork = TRUE)
rscript <- file.path(R.home("bin"), "Rscript")
fails <- 0L
ok <- function(label, cond) {
  cat(sprintf("  %s  %s\n", if (isTRUE(cond)) "PASS" else "FAIL", label))
  if (!isTRUE(cond)) fails <<- fails + 1L
}

# One suite: files is a named list of R code, one entry per tests/test_<name>.R.
run_suite <- function(files, serial = "none", budget = "1140") {
  d <- tempfile("runner"); dir.create(file.path(d, "tests"), recursive = TRUE)
  for (n in names(files)) writeLines(files[[n]], file.path(d, "tests", paste0("test_", n, ".R")))
  r <- processx::run(rscript, runner, wd = d, error_on_status = FALSE, timeout = 120,
                     env = c("current", R_TEST_SERIAL = serial, R_TEST_BUDGET_SECS = budget,
                             R_TEST_WORKERS = "2", GITHUB_STEP_SUMMARY = ""))
  list(status = r$status, out = r$stdout, err = r$stderr, dir = d)
}
stamp <- function(tag) sprintf('cat(sprintf("%%.2f %s\\n", as.numeric(Sys.time())))', tag)

cat("1. passes and failures\n")
r <- run_suite(list(a = "cat('a\\n')", b = "cat('b\\n')"))
ok("two passing files: the step exits 0", r$status == 0L)
r <- run_suite(list(a = "cat('a\\n')", b = "quit(status = 3)"))
ok("a file exiting 3: the step exits 1 and the table shows 3 (fail)", r$status == 1L && grepl("| 3 (fail) |", r$out, fixed = TRUE))
r <- run_suite(list(a = "cat('a\\n')", b = "stop('boom')"))
ok("a file that stops with an error: the step exits 1", r$status == 1L)
r <- run_suite(list(a = "cat('a\\n')", b = "tools::pskill(Sys.getpid())"))
ok("a file that kills itself: the step exits 1", r$status == 1L)

cat("2. out of time\n")
# test_a and test_b each start a process that writes a marker after 6 s, then sleep 60 s. The budget
# is 3 s, so the runner must stop both files and the processes they started before the markers are
# written. (A process started from the file, not the file itself: processx already stops the files
# when the runner exits, so only the started processes show whether kill_tree() ran. On Windows they
# end with their parent anyway, so there this check cannot fail; it is meant for the Linux CI host.)
# test_c is run-alone, so it waits and never starts.
mk_kid <- function(marker) {
  k <- tempfile("kid", fileext = ".R")   # a script file: no shell quoting, which differs by platform
  writeLines(sprintf("Sys.sleep(6); writeLines('x', %s)", deparse(marker)), k); k
}
starts_kid <- function(marker) sprintf("system2(%s, %s, wait = FALSE); Sys.sleep(60)", deparse(rscript), deparse(mk_kid(marker)))
ma <- tempfile("slow_a"); mb <- tempfile("slow_b")
r <- run_suite(list(a = starts_kid(ma), b = starts_kid(mb), c = "cat('c\\n')"), budget = "3", serial = "tests/test_c.R")
Sys.sleep(5)
ok("over the budget: the step exits 1", r$status == 1L)
ok("over the budget: the processes both running files started were stopped before they wrote their markers", !file.exists(ma) && !file.exists(mb))
ok("over the budget: the running files are named and the unstarted one listed",
   grepl("still running, stopped: tests/test_a.R", r$out, fixed = TRUE) &&
     grepl("still running, stopped: tests/test_b.R", r$out, fixed = TRUE) &&
     grepl("never started (1): tests/test_c.R", r$out, fixed = TRUE))
ok("over the budget: the summary counts no run-alone file, since the one listed never ran", grepl("(0 run alone)", r$out, fixed = TRUE))

cat("3. the run-alone list\n")
bad_name <- function(serial) {
  r <- run_suite(list(a = "cat('a\\n')"), serial = serial)
  r$status == 1L && grepl("SERIAL names files that are not in the test list", r$err, fixed = TRUE) &&
    !grepl("R tests:", r$out, fixed = TRUE)
}
ok("a run-alone name that does not exist stops the run with its message", bad_name("tests/test_missing.R"))
ok("a run-alone name spelled another way (./tests/..., a folder) stops the run with its message",
   bad_name("./tests/test_a.R") && bad_name("tests"))
r <- run_suite(list(a = c(stamp("start a"), "Sys.sleep(2)", stamp("end a")),
                    b = c(stamp("start b"), "Sys.sleep(1)", stamp("end b")),
                    c = c(stamp("start c"), "Sys.sleep(2)", stamp("end c"))),
               serial = "tests/test_a.R")
t <- function(tag) as.numeric(sub(" .*", "", grep(paste0(" ", tag, "$"), strsplit(r$out, "\r?\n")[[1]], value = TRUE)))
ok("the run-alone file starts after every other file has ended",
   r$status == 0L && t("start a") >= max(t("end b"), t("end c")))
ok("the summary counts the run-alone files that ran", grepl("(1 run alone)", r$out, fixed = TRUE))
ok("the override is announced", grepl("R_TEST_SERIAL is set: the run-alone list is tests/test_a.R", r$out, fixed = TRUE))

cat("4. a process left behind by a passing file\n")
# test_a starts a process that would write the marker 4 s later, and passes at once. test_b runs
# alone after it, waits 6 s and fails if the marker was written, so it fails only if that process
# was still running beside it.
# On Windows this check cannot fail: such a process already ends with the file that started it,
# kill_tree() or not. It is meant for Linux (the CI host), where the process outlives its parent
# and only kill_tree() stops it; there the runner must also name the pid it stopped.
marker <- tempfile("leftover")
kid <- tempfile("kid", fileext = ".R")   # a script file: no shell quoting, which differs by platform
writeLines(sprintf("Sys.sleep(4); writeLines('x', %s)", deparse(marker)), kid)
r <- run_suite(list(a = sprintf("system2(%s, %s, wait = FALSE); cat('a\\n')", deparse(rscript), deparse(kid)),
                    b = sprintf("Sys.sleep(6); if (file.exists(%s)) quit(status = 5)", deparse(marker))),
               serial = "tests/test_b.R")
ok("a process a passing file left running is stopped before the next file runs", r$status == 0L && !file.exists(marker))
if (.Platform$OS.type != "windows") {
  ok("the runner names the process it stopped",
     grepl("stopped [0-9]+ process\\(es\\) left running by tests/test_a.R: pid [0-9]+", r$out))
}

cat("5. reporting what was stopped (runs on every platform)\n")
# Calls the runner's own stop_leftovers() on a live process and on a kill_tree() that fails.
src <- readLines(runner)
a <- grep("^stop_leftovers <- function", src)
b <- a - 2L + grep("^next_i <- 1L", src[a:length(src)])[1]   # it ends just before the main loop starts
sl <- new.env(); eval(parse(text = src[a:b]), envir = sl)
sl$tests <- "tests/test_x.R"
sl$procs <- list(processx::process$new(rscript, c("-e", "Sys.sleep(30)")))
Sys.sleep(1)
said <- paste(capture.output(res <- tryCatch({ sl$stop_leftovers(1L); "ok" }, error = function(e) conditionMessage(e))), collapse = "\n")
sl$procs[[1]]$wait(5000)   # on Linux the killed process is reaped a moment after kill_tree() returns
if (!grepl("stopped [0-9]+ process", said)) cat("    stop_leftovers() printed: ", said, "\n", sep = "")
ok("a live leftover is stopped and its pid printed",
   identical(res, "ok") && !sl$procs[[1]]$is_alive() &&
     grepl("stopped [0-9]+ process\\(es\\) left running by tests/test_x.R: pid [0-9]+", said))
sl$procs <- list(list(kill_tree = function() stop("no ps here")))
said <- paste(capture.output(res <- tryCatch({ sl$stop_leftovers(1L); "ok" }, error = function(e) conditionMessage(e))), collapse = "\n")
ok("a failing kill_tree() is printed, not fatal",
   identical(res, "ok") && grepl("could not stop processes left by tests/test_x.R: no ps here", said, fixed = TRUE))

cat(sprintf("\n%s\n", if (fails) sprintf("%d check(s) FAILED", fails) else "all checks passed"))
quit(status = if (fails) 1L else 0L)
