# The scheduled run scripts are plain text. A control byte in one is almost
# always an escape sequence that was expanded by mistake: "tools\build" written
# through a string that turned "\b" into a backspace, which breaks the path and
# stops the run at that step.

.sched_root <- function() {
  if (file.exists("config.R")) return(".")
  if (file.exists("../../config.R")) return(normalizePath("../..", winslash = "/"))
  Sys.getenv("MLB_PROJECT_DIR", unset = ".")
}

test_that("scheduler scripts contain no control characters other than tab, CR and LF", {
  files <- list.files(.sched_root(), pattern = "^schedule_.*[.](bat|ps1)$", full.names = TRUE)
  expect_gt(length(files), 0L)
  for (f in files) {
    b <- as.integer(readBin(f, "raw", file.info(f)$size))
    bad <- which(b < 32L & !(b %in% c(9L, 10L, 13L)))
    expect_length(bad, 0L)
  }
})

test_that("no scheduler path has a tab where a backslash-t was meant", {
  files <- list.files(.sched_root(), pattern = "^schedule_.*[.](bat|ps1)$", full.names = TRUE)
  for (f in files) {
    txt <- readLines(f, warn = FALSE)
    expect_false(any(grepl("%[A-Z_]+%\tools", txt, useBytes = TRUE)), info = f)
  }
})
