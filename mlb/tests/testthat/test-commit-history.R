# tools/commit_history.R commits data/history apart from the publish gate.
# Its checks build throwaway git repos and live in a standalone script
# (tests/test_commit_history.R, shared with the other sport repos); this runs
# it in its own process and fails if any of its checks fail.
test_that("tools/commit_history.R passes its throwaway-repo checks", {
  root <- if (file.exists("config.R")) "." else normalizePath("../..", winslash = "/")
  old <- setwd(root)
  on.exit(setwd(old), add = TRUE)
  rscript <- file.path(R.home("bin"), "Rscript")
  out <- suppressWarnings(system2(rscript, c("--vanilla", "tests/test_commit_history.R"),
                                  stdout = TRUE, stderr = TRUE))
  expect_null(attr(out, "status"), info = paste(out, collapse = "\n"))
  expect_true(any(grepl("^0 failure\\(s\\)$", out)), info = paste(out, collapse = "\n"))
})
