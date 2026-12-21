# tests/test_run_tests_classification.R
# Offline tests for the runner's rules (WNBA#412): a test_*.R anywhere that is
# neither run nor skipped must be reported; a file that prints a failure, asserts
# nothing or writes to the repo must fail. Throwaway git repos only.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
source(".github/scripts/test-classification.R")

root <- tempfile("classify_")
for (d in c("tools", "tests", "tests/unit", "tests/fixtures", "tests/unit/sub")) {
  dir.create(file.path(root, d), recursive = TRUE)
}
touch <- function(rel) invisible(file.create(file.path(root, rel)))
git <- function(...) system2("git", c("-C", shQuote(root), ...), stdout = TRUE, stderr = TRUE)
invisible(git("init", "-q"))
dir.create(file.path(root, "renv/library"), recursive = TRUE)
dir.create(file.path(root, "tests/helpers"), recursive = TRUE)
invisible(lapply(c("tools/test_a.R", "tests/test_b.R", "tests/unit/test_c.R",
                   "tools/helper.R", "tests/helper_x.R", "tests/unit/test_notes.txt",
                   "tests/unit/sub/test_nested.R", "renv/library/test_vendored.R",
                   "tests/helpers/test_helper.R"), touch))

present <- list_test_files(root)
ok("finds test_*.R at any depth",
   identical(present, c("tests/test_b.R", "tests/unit/sub/test_nested.R",
                        "tests/unit/test_c.R", "tools/test_a.R")))
ok("ignores helpers, non-R files and vendored libraries",
   !any(grepl("helper|notes|vendored", present)))
present <- setdiff(present, "tests/unit/sub/test_nested.R")

all_ok <- check_test_classification(present, run = c("tools/test_a.R", "tests/test_b.R"),
                                    skip_names = "tests/unit/test_c.R")
ok("run + skip cover everything: nothing reported",
   !length(all_ok$unclassified) && !length(all_ok$vanished) && !length(all_ok$duplicated))

miss_tests <- check_test_classification(present, run = c("tools/test_a.R", "tests/unit/test_c.R"), skip_names = character(0))
ok("an unlisted tests/test_*.R is reported", identical(miss_tests$unclassified, "tests/test_b.R"))
miss_unit <- check_test_classification(present, run = c("tools/test_a.R", "tests/test_b.R"), skip_names = character(0))
ok("an unlisted tests/unit/test_*.R is reported", identical(miss_unit$unclassified, "tests/unit/test_c.R"))
miss_tools <- check_test_classification(present, run = c("tests/test_b.R", "tests/unit/test_c.R"), skip_names = character(0))
ok("an unlisted tools/test_*.R is still reported", identical(miss_tools$unclassified, "tools/test_a.R"))

gone <- check_test_classification(present, run = c(present, "tests/test_gone.R"), skip_names = character(0))
ok("a listed file missing from disk is reported", identical(gone$vanished, "tests/test_gone.R"))
twice <- check_test_classification(present, run = present, skip_names = "tests/test_b.R")
ok("a file both run and skipped is reported", identical(twice$duplicated, "tests/test_b.R"))

# A file added after the lists were written is caught.
touch("tests/unit/test_new_after_the_fact.R")
later <- check_test_classification(list_test_files(root),
                                   run = c(present, "tests/unit/sub/test_nested.R"), skip_names = character(0))
ok("a new tests/unit file nobody listed is reported", identical(later$unclassified, "tests/unit/test_new_after_the_fact.R"))

# The real repository, including a test file outside tools/ and tests/.
real <- list_test_files(".")
ok("real repo: finds this file", "tests/test_run_tests_classification.R" %in% real)
ok("real repo: finds tools/offseason/test_regex_extraction.R",
   "tools/offseason/test_regex_extraction.R" %in% real)

# ---------------------------------------------------------------- run verdicts
source(".github/scripts/runner-rules.R")
tag <- function(x) paste0("[", x, "]")   # keeps sample lines out of this file's own count
n <- count_results(c(paste(tag("PASS"), "a"), "  PASS  b", "PASS c", "PASS: d",
                     "Test passed with 3 successes.", "-- Skip: e --",
                     paste(">>>", tag("FAIL"), "child.R"), "0 failure(s)"))
ok("counts all three pass styles and skips", identical(unname(n), c(7L, 0L, 1L)) ||
     all(n == c(7, 0, 1)))
ok("counts both failure styles", count_results(c(paste(tag("FAIL"), "x"), "  FAIL  y"))[["fail"]] == 2)
ok("exit 0 with a printed failure fails", !is.null(file_problem(0L, 5, 1)))
ok("exit 0 with no assertion fails", !is.null(file_problem(0L, 0, 0)))
ok("a non-zero exit fails", !is.null(file_problem(1L, 5, 0)))
ok("a file that changed the repo fails", !is.null(file_problem(0L, 5, 0, "cache/x.json")))
ok("a clean run passes", is.null(file_problem(0L, 5, 0)))
both <- file_problem(1L, 5, 0, "cache/x.json")
ok("a non-zero exit still names the changed files",
   grepl("exit code 1", both) && grepl("cache/x.json", both, fixed = TRUE))
ok("an old testthat is refused, 3.2.0 is not",
   !is.null(testthat_problem("3.1.10")) && is.null(testthat_problem("3.2.0")))

# ------------------------------------------------------ source_without_entry()
source("tests/helpers/source_without_entry.R")
script <- file.path(root, "entry.R")
ran <- function() exists("entry_ran", envir = globalenv(), inherits = FALSE)
writeLines(c("loaded_fn <- function() 1", "if (!interactive()) entry_ran <- TRUE"), script)
source_without_entry(script)
ok("source_without_entry loads functions and skips the entry point",
   exists("loaded_fn") && !ran())
writeLines("stop('boom')", script)
try(source_without_entry(script), silent = TRUE)
ok("source_without_entry removes its fake interactive() after an error",
   !exists("interactive", envir = globalenv(), inherits = FALSE))

dir.create(file.path(root, "cache"))
writeLines("cache/", file.path(root, ".gitignore"))
writeLines("one", file.path(root, "cache/ignored.json"))
writeLines("one", file.path(root, "tools/test_a.R"))
before <- snapshot_tree(root)
ok("an untouched tree reports nothing", !length(changed_paths(before, snapshot_tree(root))))
writeLines("two", file.path(root, "cache/ignored.json"))
writeLines("two", file.path(root, "tools/test_a.R"))
touch("cache/new.json")
ok("rewritten and new files are reported, ignored ones too",
   identical(changed_paths(before, snapshot_tree(root)),
             c("cache/ignored.json", "cache/new.json", "tools/test_a.R")))

# run-tests.R itself, run in the throwaway repo, stops on a file it does not list.
dir.create(file.path(root, ".github/scripts"), recursive = TRUE)
invisible(file.copy(list.files(".github/scripts", pattern = "[.]R$", full.names = TRUE),
                    file.path(root, ".github/scripts")))
old_wd <- setwd(root)
out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
                                ".github/scripts/run-tests.R", stdout = TRUE, stderr = TRUE))
setwd(old_wd)
ok("run-tests.R stops on an unlisted test file",
   !is.null(attr(out, "status")) && any(grepl("not classified", out)) &&
     any(grepl("test_nested.R", out, fixed = TRUE)))

unlink(root, recursive = TRUE)
if (failures > 0L) { cat(sprintf("%d failure(s)\n", failures)); quit(status = 1L) }
cat("All classification rule tests passed\n")
