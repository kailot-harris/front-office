# ------------------------------------------------------------------------------
# publish_web.R assertion J (front-office#357): the aggregator's forecast-ledger
# check (gate 5) and Win Probability Added check (gate 6), vendored in
# tools/fo-contract-checks/, run against the checkout. A failing ledger or WPA
# file is put back to its last committed version and the rest of the payload
# still publishes; a committed version that fails too blocks the publish.
#
# Runs the REAL vendored node scripts against temp git repos built from the
# aggregator's own fixtures (tests/fixtures/fo_contract_checks/, byte-for-byte
# copies of front-office tools/fixtures/ at the pinned commit). The fixtures
# are NBA rows, so the checks run with sport = "nba"; the sport code is the
# only difference from a real MLB run. Offline: FORECAST_LEDGER_PREVIOUS_BASE
# = none skips the live-site comparison and the git comparison does the work.
# Never touches this checkout's own web/public/data. Never prints the gate's
# detail lines (they contain "[FAIL]").
# ------------------------------------------------------------------------------
if (!file.exists("config.R")) {
  if (file.exists("../../config.R")) setwd(normalizePath("../..", winslash = "/"))
  else stop("Cannot locate the project root (no config.R).", call. = FALSE)
}
suppressPackageStartupMessages(library(testthat))

source("tools/publish_web.R")

fo_fix    <- normalizePath(file.path("tests", "fixtures", "fo_contract_checks"), winslash = "/")
fo_checks <- normalizePath(file.path("tools", "fo-contract-checks"), winslash = "/")
fo_data   <- "web/public/data"
fo_ledger <- file.path(fo_data, "forecast_ledger.json")
fo_season <- file.path(fo_data, "player_wpa.json")
fo_game   <- file.path(fo_data, "wpa_games", "fixture-0001.json")
fo_other  <- file.path(fo_data, "standings_projections.json")

fo_git <- function(dir, ...) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(dir), ...), stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  list(ok = is.null(st) || st == 0L, out = as.character(out))
}
fo_put <- function(dir, rel, fixture) {
  dir.create(dirname(file.path(dir, rel)), recursive = TRUE, showWarnings = FALSE)
  file.copy(file.path(fo_fix, fixture), file.path(dir, rel), overwrite = TRUE)
}
fo_same <- function(a, b) identical(readBin(a, "raw", file.size(a)), readBin(b, "raw", file.size(b)))

# A temp repo whose HEAD holds valid ledger + WPA files. The ledger check's git
# comparison needs a commit before HEAD, so the data lands in a second commit.
fo_make_repo <- function(wpa_committed = "wpa_game_valid.json") {
  d <- normalizePath(tempfile("pw_fo_"), winslash = "/", mustWork = FALSE)
  dir.create(d)
  fo_git(d, "init", "-q")
  fo_git(d, "config", "user.email", "t@example.invalid"); fo_git(d, "config", "user.name", "t")
  fo_git(d, "config", "core.autocrlf", "false"); fo_git(d, "config", "commit.gpgsign", "false")
  writeLines("fixture repo", file.path(d, "README.md"))
  fo_git(d, "add", "-A"); fo_git(d, "commit", "-q", "-m", "init")
  fo_put(d, fo_ledger, "forecast_ledger_valid.json")
  fo_put(d, fo_season, "wpa_season_valid.json")
  fo_put(d, fo_game, wpa_committed)
  writeLines('{"v": 1}', file.path(d, fo_other))
  fo_git(d, "add", "-A"); fo_git(d, "commit", "-q", "-m", "data")
  d
}
fo_assert_j <- function(d, restore = TRUE, checks_dir = fo_checks) {
  q <- tempfile("pw_fo_q_")
  list(res = .assert_fo_contract_checks(d, restore = restore, sport = "nba", data_dir = fo_data,
                                        checks_dir = checks_dir, quarantine_dir = q),
       q = q)
}
fo_skip <- function() {
  skip_if(!nzchar(Sys.which("node")), "node is not on PATH; assertion J runs the vendored node checks")
  skip_if(!nzchar(Sys.which("git")), "git not available")
  Sys.setenv(FORECAST_LEDGER_PREVIOUS_BASE = "none")
}

test_that("rejected copies older than 30 days are pruned (front-office#357)", {
  proot <- tempfile("pw_fo_prune_")
  on.exit(unlink(proot, recursive = TRUE), add = TRUE)
  now <- as.POSIXct("2026-12-11 12:00:00")
  for (nm in c("20261101-080000", "20261115-080000", "20261205-080000", "notes")) {
    dir.create(file.path(proot, nm), recursive = TRUE)
  }
  expect_identical(.pw_fo_prune_rejected(proot, keep_days = 30L, now = now), "20261101-080000")
  expect_true(all(dir.exists(file.path(proot, c("20261115-080000", "20261205-080000", "notes")))))
  expect_length(.pw_fo_prune_rejected(file.path(proot, "absent")), 0L)
})

test_that("passing files: J passes, reverts nothing, touches nothing else", {
  fo_skip()
  d <- fo_make_repo()
  writeLines('{"v": 2}', file.path(d, fo_other))   # a regenerated non-ledger payload
  r <- fo_assert_j(d)$res
  expect_true(r$pass)
  expect_false(isTRUE(r$fatal))
  expect_length(r$reverted, 0L)
  expect_match(r$summary, "ledger ok")
  expect_match(r$summary, "wpa ok")
  expect_identical(readLines(file.path(d, fo_other)), '{"v": 2}')
})

test_that("a failing ledger is reverted to HEAD and the rest publishes", {
  fo_skip()
  d <- fo_make_repo()
  fo_put(d, fo_ledger, "forecast_ledger_late_forecast.json")   # late genuine row + edited past row
  writeLines('{"v": 2}', file.path(d, fo_other))
  j <- fo_assert_j(d); r <- j$res
  expect_false(r$pass)
  expect_identical(r$fatal, FALSE)                              # not fatal: the rest publishes
  expect_identical(r$reverted, fo_ledger)
  expect_identical(fo_git(d, "status", "--porcelain", "--", fo_ledger)$out, character(0))
  expect_identical(readLines(file.path(d, fo_other)), '{"v": 2}')
  expect_length(fo_git(d, "status", "--porcelain", "--", fo_other)$out, 1L)
  expect_match(r$summary, "wpa ok")
  expect_true(any(grepl("late forecast", r$detail)))            # the reason is reported
  expect_true(fo_same(file.path(j$q, "ledger", fo_ledger),
                      file.path(fo_fix, "forecast_ledger_late_forecast.json")))
})

test_that("a failing WPA file is reverted, a new one is moved out, the rest publishes", {
  fo_skip()
  d <- fo_make_repo()
  fo_put(d, fo_game, "wpa_game_sum_broken.json")
  fo_put(d, file.path(fo_data, "wpa_games", "fixture-9999.json"), "wpa_game_sum_broken.json")  # not in HEAD
  writeLines('{"v": 2}', file.path(d, fo_other))
  r <- fo_assert_j(d)$res
  expect_false(r$pass)
  expect_identical(r$fatal, FALSE)
  expect_setequal(r$reverted, c(fo_season, file.path(fo_data, "wpa_games")))
  expect_true(fo_same(file.path(d, fo_game), file.path(fo_fix, "wpa_game_valid.json")))
  expect_false(file.exists(file.path(d, fo_data, "wpa_games", "fixture-9999.json")))
  expect_match(r$summary, "ledger ok")
  expect_identical(readLines(file.path(d, fo_other)), '{"v": 2}')
  expect_true(any(grepl("sum to team failed", r$detail)))
})

test_that("a committed version that fails too blocks the publish", {
  fo_skip()
  d <- fo_make_repo(wpa_committed = "wpa_game_sum_broken.json")
  r <- fo_assert_j(d)$res
  expect_false(r$pass)
  expect_true(isTRUE(r$fatal))
  expect_match(r$summary, "committed version fails too")
})

test_that("a dry run reports the failure but never touches the tree", {
  fo_skip()
  d <- fo_make_repo()
  fo_put(d, fo_ledger, "forecast_ledger_late_forecast.json")
  r <- fo_assert_j(d, restore = FALSE)$res
  expect_false(r$pass)
  expect_identical(r$fatal, FALSE)
  expect_true(fo_same(file.path(d, fo_ledger), file.path(fo_fix, "forecast_ledger_late_forecast.json")))
  expect_match(r$summary, "would restore")
})

test_that("an edited vendored copy is fatal and names the file", {
  fo_skip()
  tv <- tempfile("pw_fo_vendor_"); dir.create(tv)
  file.copy(file.path(fo_checks, c("scripts", "schemas", "manifest.json")), tv, recursive = TRUE)
  cat("// local edit\n", file = file.path(tv, "scripts", "forecast_ledger_check.mjs"), append = TRUE)
  r <- fo_assert_j(fo_make_repo(), checks_dir = tv)$res
  expect_true(isTRUE(r$fatal))
  expect_false(r$pass)
  expect_true(any(grepl("forecast_ledger_check.mjs", r$detail)))
})

test_that("held-back files are not counted stale by A or F", {
  future <- Sys.time() + 86400 * 365
  a <- .assert_mtime_freshness(future, held_back = basename(WEB_DATA_FILES))
  expect_length(a$stale, 0L)
  expect_true(any(grepl("[HELD BACK]", a$detail, fixed = TRUE)))
  d <- tempfile("pw_fo_f_"); dir.create(d)
  writeLines('{"generated_at": "2020-01-01T00:00:00Z"}', file.path(d, "forecast_ledger.json"))
  f <- .assert_payload_provenance_offseason(future, manifest = list(datasets = list()), data_dir = d,
                                            held_back = "forecast_ledger.json")
  expect_length(f$stale, 0L)
  f2 <- .assert_payload_provenance_offseason(future, manifest = list(datasets = list()), data_dir = d)
  expect_identical(f2$stale, "forecast_ledger.json")
})

test_that("publish_web() runs J before the manifest refresh and reports it", {
  src <- readLines(file.path("tools", "publish_web.R"))
  j_call <- grep(".assert_fo_contract_checks(repo_root", src, fixed = TRUE)
  expect_length(j_call, 1L)
  expect_lt(j_call, grep("dm_env$write_data_manifest()", src, fixed = TRUE)[1])
  expect_true(any(grepl("^\\s*fo_check\\s*$", src)))
  expect_true(any(grepl("Held Back (Assertion J)", src, fixed = TRUE)))
})
