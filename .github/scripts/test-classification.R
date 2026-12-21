# The rule behind run-tests.R's "every test file is run or skipped" guard.
#
# Kept apart from run-tests.R so tests/test_run_tests_classification.R can call
# it on a throwaway repo. run-tests.R sources this file and stops on any
# problem it reports.
#
# A test file is any test_*.R in the repo, at any depth. Each must be named in
# exactly one of the RUN lists or the SKIP list; a file that is in neither is the
# gap that left 29 files unrun until WNBA#412.

# Sorted paths relative to `root`: files git sees (tracked, or new and not yet
# ignored). Vendored libraries, agent worktrees and test helpers are left out.
list_test_files <- function(root = ".") {
  git <- system2("git", c("-C", shQuote(root), "-c", "core.quotepath=off",
                          "ls-files", "--cached", "--others", "--exclude-standard"),
                 stdout = TRUE)
  if (!is.null(attr(git, "status"))) stop("git ls-files failed in ", root)
  git <- git[grepl("(^|/)test_[^/]*[.][Rr]$", git)]
  git <- git[!grepl("^(renv|[.]claude|[.]rlib|tests/helpers)/|(^|/)node_modules/", git)]
  sort(unique(git[file.exists(file.path(root, git))]))
}

# Returns a list: unclassified (on disk, in neither list), vanished (listed,
# not on disk), duplicated (listed more than once, or in RUN and SKIP).
check_test_classification <- function(present, run, skip_names) {
  classified <- c(run, skip_names)
  list(
    unclassified = setdiff(present, classified),
    vanished     = setdiff(classified, present),
    duplicated   = unique(classified[duplicated(classified)])
  )
}
