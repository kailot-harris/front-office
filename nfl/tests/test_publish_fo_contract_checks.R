# ==============================================================================
# tests/test_publish_fo_contract_checks.R  (front-office#357)
#
# publish_web.R assertion J runs the aggregator's forecast-ledger check (gate 5)
# and Win Probability Added check (gate 6), vendored in tools/fo-contract-checks/,
# against the checkout. A failing ledger or WPA file is put back to its last
# committed version and the rest of the payload still publishes; a committed
# version that fails too blocks the publish.
#
# Runs the REAL vendored node scripts against temp git repos built from the
# aggregator's own fixtures (tests/fixtures/fo_contract_checks/, copied from
# front-office tools/fixtures/ at the pinned commit). The fixtures are NBA
# rows, so the checks run with sport = "nba"; the sport code is the only
# difference from a real NFL run. Offline: FORECAST_LEDGER_PREVIOUS_BASE=none
# skips the live-site comparison and the git comparison does the work.
# Never touches this checkout's own web/public/data.
#
# Usage: Rscript tests/test_publish_fo_contract_checks.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else file.path(getwd(), "tests")
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
setwd(REPO_ROOT)
source(file.path(REPO_ROOT, "tools", "publish_web.R"))
setwd(REPO_ROOT)

if (!nzchar(Sys.which("node"))) {
  cat("[SKIP] node is not on PATH; assertion J runs the vendored node checks\n")
  quit(status = 0L)
}
Sys.setenv(FORECAST_LEDGER_PREVIOUS_BASE = "none")

FIX      <- file.path(REPO_ROOT, "tests", "fixtures", "fo_contract_checks")
CHECKS   <- normalizePath(file.path(REPO_ROOT, "tools", "fo-contract-checks"), winslash = "/")
DATA     <- file.path("web", "public", "data")
LEDGER   <- file.path(DATA, "forecast_ledger.json")
SEASON   <- file.path(DATA, "player_wpa.json")
GAME     <- file.path(DATA, "wpa_games", "fixture-0001.json")
OTHER    <- file.path(DATA, "standings_projections.json")

g <- function(dir, ...) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(dir), ...), stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  list(ok = is.null(st) || st == 0L, out = as.character(out))
}
put <- function(dir, rel, fixture) {
  dir.create(dirname(file.path(dir, rel)), recursive = TRUE, showWarnings = FALSE)
  invisible(file.copy(file.path(FIX, fixture), file.path(dir, rel), overwrite = TRUE))
}
same <- function(a, b) identical(readBin(a, "raw", file.size(a)), readBin(b, "raw", file.size(b)))

# A temp repo whose HEAD holds valid ledger + WPA files. The ledger check's git
# comparison needs a commit before HEAD, so the data lands in a second commit.
# `wpa_committed` lets a case commit a broken WPA game file.
make_repo <- function(wpa_committed = "wpa_game_valid.json") {
  d <- normalizePath(tempfile("pw_fo_"), winslash = "/", mustWork = FALSE)
  dir.create(d)
  system2("git", c("init", "-q", shQuote(d)), stdout = FALSE, stderr = FALSE)
  g(d, "config", "user.email", "t@example.com"); g(d, "config", "user.name", "t")
  g(d, "config", "core.autocrlf", "false"); g(d, "config", "commit.gpgsign", "false")
  writeLines("fixture repo", file.path(d, "README.md"))
  g(d, "add", "-A"); g(d, "commit", "-q", "-m", "init")
  put(d, LEDGER, "forecast_ledger_valid.json")
  put(d, SEASON, "wpa_season_valid.json")
  put(d, GAME, wpa_committed)
  writeLines('{"v": 1}', file.path(d, OTHER))
  g(d, "add", "-A"); g(d, "commit", "-q", "-m", "data")
  d
}
assert_j <- function(d, restore = TRUE) {
  q <- tempfile("pw_fo_q_")
  list(res = .assert_fo_contract_checks(d, restore = restore, sport = "nba", data_dir = DATA,
                                        checks_dir = CHECKS, quarantine_dir = q),
       q = q)
}
# Prefixed so the gate's own "[FAIL]" detail lines are not counted as test
# failures by .github/scripts/run-tests.R (it counts lines starting "[FAIL]").
show <- function(r) cat(paste0("  > ", r$detail, collapse = "\n"), "\n")

# ---- 1. passing files ---------------------------------------------------------
proot <- tempfile("pw_fo_prune_")
for (nm in c("20261101-080000", "20261115-080000", "20261205-080000", "notes")) {
  dir.create(file.path(proot, nm), recursive = TRUE)
}
ok("prune: only the stamp folder older than 30 days goes (front-office#357)",
   identical(.pw_fo_prune_rejected(proot, keep_days = 30L, now = as.POSIXct("2026-12-11 12:00:00")),
             "20261101-080000"))
ok("prune: newer stamps and non-stamp folders stay",
   all(dir.exists(file.path(proot, c("20261115-080000", "20261205-080000", "notes")))))
ok("prune: a missing folder is fine", length(.pw_fo_prune_rejected(file.path(proot, "absent"))) == 0L)
unlink(proot, recursive = TRUE)

d <- make_repo()
writeLines('{"v": 2}', file.path(d, OTHER))           # a regenerated non-ledger payload
r <- assert_j(d)$res
show(r)
ok("passing: J passes", isTRUE(r$pass))
ok("passing: J is not fatal", !isTRUE(r$fatal))
ok("passing: nothing reverted", length(r$reverted) == 0L)
ok("passing: summary names all three checks", grepl("ledger ok", r$summary) && grepl("wpa ok", r$summary) &&
     grepl("standard_scores ok", r$summary))
ok("passing: the other payload is untouched", identical(readLines(file.path(d, OTHER)), '{"v": 2}'))

# ---- 2. failing ledger is reverted, the rest publishes --------------------------
d <- make_repo()
put(d, LEDGER, "forecast_ledger_late_forecast.json")   # late genuine row + edited past row
writeLines('{"v": 2}', file.path(d, OTHER))
j <- assert_j(d); r <- j$res
show(r)
ok("ledger: J does not pass", !isTRUE(r$pass))
ok("ledger: J is NOT fatal (the rest publishes)", identical(r$fatal, FALSE))
ok("ledger: reverted exactly the ledger", identical(r$reverted, LEDGER))
ok("ledger: the ledger is back to the committed bytes",
   identical(g(d, "status", "--porcelain", "--", LEDGER)$out, character(0)))
ok("ledger: the other payload keeps its new content",
   identical(readLines(file.path(d, OTHER)), '{"v": 2}') &&
     length(g(d, "status", "--porcelain", "--", OTHER)$out) == 1L)
ok("ledger: WPA files untouched and passing", grepl("wpa ok", r$summary))
ok("ledger: the reason is printed", any(grepl("late forecast", r$detail)))
ok("ledger: the rejected copy is kept",
   same(file.path(j$q, "ledger", LEDGER), file.path(FIX, "forecast_ledger_late_forecast.json")))

# ---- 3. failing WPA file is reverted -------------------------------------------
d <- make_repo()
put(d, GAME, "wpa_game_sum_broken.json")
put(d, file.path(DATA, "wpa_games", "fixture-9999.json"), "wpa_game_sum_broken.json")  # new, not in HEAD
put(d, LEDGER, "forecast_ledger_valid.json")
writeLines('{"v": 2}', file.path(d, OTHER))
r <- assert_j(d)$res
show(r)
ok("wpa: J does not pass", !isTRUE(r$pass))
ok("wpa: J is NOT fatal", identical(r$fatal, FALSE))
ok("wpa: reverted player_wpa.json and wpa_games/",
   setequal(r$reverted, c(SEASON, file.path(DATA, "wpa_games"))))
ok("wpa: the game file is back to the committed bytes", same(file.path(d, GAME), file.path(FIX, "wpa_game_valid.json")))
ok("wpa: a new game file HEAD does not have is moved out",
   !file.exists(file.path(d, DATA, "wpa_games", "fixture-9999.json")))
ok("wpa: the ledger is untouched and passing", grepl("ledger ok", r$summary))
ok("wpa: the other payload keeps its new content", identical(readLines(file.path(d, OTHER)), '{"v": 2}'))
ok("wpa: the reason is printed", any(grepl("sum to team failed", r$detail)))

# ---- 3b. failing standard scores (gate 7) are reverted, the rest publishes -------
SSFILE <- file.path(DATA, "player_leaders.json")
d <- make_repo()
put(d, SSFILE, "standard_scores_valid.json")
g(d, "add", "-A"); g(d, "commit", "-q", "-m", "standard-scores")
put(d, SSFILE, "standard_scores_pending_not_null.json")   # a percentile on a pending stat
r <- assert_j(d)$res
show(r)
ok("standard scores: J does not pass", !isTRUE(r$pass))
ok("standard scores: J is NOT fatal", identical(r$fatal, FALSE))
ok("standard scores: player_leaders.json is back to the committed bytes",
   same(file.path(d, SSFILE), file.path(FIX, "standard_scores_valid.json")))
ok("standard scores: the reason is printed", any(grepl("null unless ranked", r$detail)))
ok("standard scores: ledger and WPA untouched and passing",
   grepl("ledger ok", r$summary) && grepl("wpa ok", r$summary))
ok("standard scores: every Players-hub file is restored together",
   all(c(SSFILE, file.path(DATA, "player_qb_profiles.standard_scores.json"), file.path(DATA, "passing")) %in% r$reverted))

# ---- 4. committed version fails too -> fatal ------------------------------------
d <- make_repo(wpa_committed = "wpa_game_sum_broken.json")
r <- assert_j(d)$res
show(r)
ok("committed-bad: J is FATAL", isTRUE(r$fatal) && !isTRUE(r$pass))
ok("committed-bad: summary says the committed version fails",
   grepl("committed version fails too", r$summary))

# ---- 5. dry run never touches the tree -----------------------------------------
d <- make_repo()
put(d, LEDGER, "forecast_ledger_late_forecast.json")
r <- assert_j(d, restore = FALSE)$res
ok("dry run: J reports the failure, not fatal", !isTRUE(r$pass) && identical(r$fatal, FALSE))
ok("dry run: the failing ledger is left in place",
   same(file.path(d, LEDGER), file.path(FIX, "forecast_ledger_late_forecast.json")))
ok("dry run: summary says what a live run would do", grepl("would restore", r$summary))

# ---- 6. edited vendored copy -> fatal, nothing runs ------------------------------
tv <- tempfile("pw_fo_vendor_"); dir.create(tv)
invisible(file.copy(file.path(CHECKS, c("scripts", "schemas", "manifest.json")), tv, recursive = TRUE))
cat("// local edit\n", file = file.path(tv, "scripts", "forecast_ledger_check.mjs"), append = TRUE)
d <- make_repo()
r <- .assert_fo_contract_checks(d, restore = TRUE, sport = "nba", data_dir = DATA, checks_dir = tv,
                                quarantine_dir = tempfile())
ok("tampered vendor: J is FATAL", isTRUE(r$fatal) && !isTRUE(r$pass))
ok("tampered vendor: names the edited file", any(grepl("forecast_ledger_check.mjs", r$detail)))

# ---- 7. the gate wires J in ------------------------------------------------------
src <- readLines(file.path(REPO_ROOT, "tools", "publish_web.R"))
ok("publish_web() runs J before the manifest refresh",
   min(grep(".assert_fo_contract_checks(repo_root", src, fixed = TRUE)) <
     min(grep("write_data_manifest(WEB_DATA_DIR)", src, fixed = TRUE)))
ok("publish_web() reports J in its checks list", any(grepl("^\\s*fo_check\\s*$", src)))

cat(sprintf("\n%s\n", if (failures == 0L) "ALL PASSED" else sprintf("%d FAILED", failures)))
quit(status = if (failures == 0L) 0L else 1L)
