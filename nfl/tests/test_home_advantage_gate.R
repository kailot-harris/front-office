# tests/test_home_advantage_gate.R -- the holdout gate of the home advantage study (NFL_analytics#439)
# Runs `ha_holdout_gate()` (tools/home_advantage_core.R) in a throwaway git repository with
# synthetic files. Run: Rscript tests/test_home_advantage_gate.R
suppressPackageStartupMessages({ library(testthat); library(jsonlite) })
root_dir <- if (file.exists("config.R")) getwd() else normalizePath(file.path(dirname(sys.frame(1)$ofile %||% "."), ".."))
source(file.path(root_dir, "R", "atomic_write.R"))
source(file.path(root_dir, "tools", "home_advantage_core.R"))

make_repo <- function(tag) {
  d <- file.path(tempdir(), paste0("ha439_gate_", tag, "_", Sys.getpid()))
  unlink(d, recursive = TRUE); dir.create(file.path(d, "tools"), recursive = TRUE)
  dir.create(file.path(d, "out"))
  g <- function(...) system2("git", c("-C", shQuote(d), ...), stdout = FALSE, stderr = FALSE)
  g("init", "-q"); g("config", "user.email", "test@example.invalid"); g("config", "user.name", "test")
  g("config", "core.autocrlf", "false")
  for (f in c("study.R", "helpers.R", "core.R")) writeLines("# code", file.path(d, "tools", f))
  writeLines('{"W": 5}', file.path(d, "out", "frozen.json"))
  writeLines('{"fit": 1}', file.path(d, "out", "fit.json"))
  g("add", "-A"); g("commit", "-q", "-m", "fit")
  list(dir = d, g = g,
       files = list(results = file.path(d, "out", "results.json"), frozen = file.path(d, "out", "frozen.json"),
                    fit = file.path(d, "out", "fit.json"), games = file.path(d, "out", "games.csv"),
                    code = file.path(d, "tools", c("study.R", "helpers.R", "core.R"))),
       receipt = file.path(d, "out", "receipt.json"))
}
gate <- function(x, approval = "") ha_holdout_gate(x$dir, x$files, x$receipt, approval)

test_that("a clean, committed fit passes and leaves a started receipt before any forecast", {
  x <- make_repo("ok")
  rc <- gate(x)
  expect_true(file.exists(x$receipt))
  saved <- fromJSON(x$receipt)
  expect_true(nzchar(saved$started))
  expect_null(saved$finished)
  expect_false(saved$forecasts_existed)
  expect_match(saved$frozen_blob, "^[0-9a-f]{40}$")
  expect_identical(saved$frozen_blob, system2("git", c("-C", shQuote(x$dir), "rev-parse", "HEAD:out/frozen.json"), stdout = TRUE))
})

test_that("an existing per-game file is refused without the owner's approval", {
  x <- make_repo("games")
  writeLines("game_id,p_ref", x$files$games)
  expect_error(gate(x), "per-game|clean tree")
  x$g("add", "-A"); x$g("commit", "-q", "-m", "games")       # even when committed
  expect_error(gate(x), "owner's approval")
  rc <- gate(x, approval = "owner, 2026-12-18")
  expect_true(fromJSON(x$receipt)$forecasts_existed)
  expect_identical(fromJSON(x$receipt)$approval, "owner, 2026-12-18")
})

test_that("a crashed run's receipt does not block the check, but its per-game file does", {
  x <- make_repo("crash")
  gate(x)                                    # started receipt written; then the run 'crashes'
  writeLines("game_id,p_ref", x$files$games) # after writing forecasts
  expect_error(gate(x), "per-game|clean tree")
})

test_that("committed results, changed fit files, uncommitted code and a dirty tree are refused", {
  x <- make_repo("results"); writeLines("{}", x$files$results); x$g("add", "-A"); x$g("commit", "-q", "-m", "r")
  expect_error(gate(x), "already scored")
  x <- make_repo("fit"); writeLines('{"W": 8}', x$files$frozen)
  expect_error(gate(x), "unchanged against HEAD")
  x <- make_repo("code"); x$g("rm", "-q", "--cached", "tools/core.R")
  x$g("commit", "-q", "-m", "drop"); expect_error(gate(x), "must be committed")
  x <- make_repo("dirty"); writeLines("x", file.path(x$dir, "stray.txt"))
  expect_error(gate(x), "clean tree")
})
