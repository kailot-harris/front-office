# How run-tests.R reads one test file's run: what it counts, when the file fails,
# and whether it wrote to the repo. Kept apart so
# tests/test_run_tests_classification.R can exercise it.

# Assertion lines come in three styles: "[PASS] label", "  PASS  label" (or
# "PASS: label"), and testthat's "Test passed with N successes" per block.
# ">>> [FAIL] x.R" is test_render_weekly_gifs.R printing the child scripts it
# makes fail on purpose.
count_results <- function(out) {
  tt <- grep("Test passed with [0-9]+ success", out, value = TRUE)
  tt_n <- sum(as.integer(sub(".*Test passed with ([0-9]+) success.*", "\\1", tt)))
  pass <- grepl("[PASS]", out, fixed = TRUE) | grepl("^\\s*PASS(:|\\s)", out, useBytes = TRUE)
  fail <- (grepl("[FAIL]", out, fixed = TRUE) & !grepl(">>> [FAIL]", out, fixed = TRUE)) |
    grepl("^\\s*FAIL(:|\\s)", out, useBytes = TRUE)
  c(pass = sum(pass) + tt_n, fail = sum(fail),
    skip = sum(grepl("Skip: ", out, fixed = TRUE, useBytes = TRUE)))
}

# The pass count reads testthat's "Test passed with N successes", printed since
# testthat 3.2.0. An older one would make every testthat file look empty.
testthat_problem <- function(version) {
  if (package_version(version) >= "3.2.0") return(NULL)
  paste0("testthat ", version, " is too old for this runner; install 3.2.0 or newer.")
}

# NULL when the file passes, otherwise every reason it fails. Exit status alone is not
# enough: a file can print a failure and exit 0, or assert nothing at all.
file_problem <- function(status, pass, fail, changed = character(0)) {
  why <- character(0)
  if (status != 0L) {
    why <- paste("exit code", status)
  } else if (fail > 0L) {
    why <- paste(fail, "failed assertion(s) but exit code 0")
  } else if (pass == 0L) {
    why <- "no assertion ran"
  }
  # Always named: the next file's snapshot starts from the changed tree.
  if (length(changed)) why <- c(why, paste("changed repo files:", paste(changed, collapse = ", ")))
  if (length(why)) paste(why, collapse = "; ") else NULL
}

# md5 of every file a test must leave alone: what git sees (tracked, or new and
# not ignored) plus everything under cache/, data/ and web/public/data/, ignored
# files included.
snapshot_tree <- function(root = ".") {
  git <- system2("git", c("-C", shQuote(root), "-c", "core.quotepath=off",
                          "ls-files", "--cached", "--others", "--exclude-standard"),
                 stdout = TRUE)
  if (!is.null(attr(git, "status"))) stop("git ls-files failed in ", root)
  data_dirs <- c("cache", "data", "web/public/data")
  extra <- unlist(lapply(data_dirs, function(d) {
    hits <- list.files(file.path(root, d), recursive = TRUE, all.files = TRUE)
    if (length(hits)) paste(d, hits, sep = "/") else character(0)
  }))
  paths <- sort(unique(c(git, extra)))
  paths <- paths[!grepl("^(renv|logs|[.]rlib|[.]claude)/|(^|/)node_modules/", paths)]
  paths <- paths[file.exists(file.path(root, paths))]
  stats::setNames(unname(tools::md5sum(file.path(root, paths))), paths)
}

# Paths added, removed or rewritten with different bytes.
changed_paths <- function(before, after) {
  both <- intersect(names(before), names(after))
  sort(c(setdiff(names(before), names(after)), setdiff(names(after), names(before)),
         both[before[both] != after[both]]))
}
