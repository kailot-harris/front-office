# tests/test_coaching.R
# Offline tests for build_coaching_dataset.R (front-office#291). Runs the testthat
# file tests/testthat/test-coaching.R (which CI also runs) and prints one summary line.
# Usage (repo root): Rscript --vanilla tests/test_coaching.R
suppressPackageStartupMessages(library(testthat))
res <- as.data.frame(testthat::test_file("tests/testthat/test-coaching.R", reporter = "summary"))
failures <- sum(res$failed) + sum(res$error)
cat(sprintf("test_coaching: %d passed, %d failures\n", sum(res$passed), failures))
quit(status = if (failures > 0) 1L else 0L)
