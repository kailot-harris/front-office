# ==============================================================================
# tests/test_publish_fo_contract_checks.R
#
# Assertion V of tools/publish_web.R (front-office#357): the aggregator's
# forecast-ledger check (gate 5) and WPA check (gate 6), run from the vendored
# copies in tools/fo-contract-checks/, on this repo before it publishes.
#   * passing files: V passes and touches nothing;
#   * a failing ledger: only forecast_ledger.json goes back to HEAD, other
#     pending changes stay for the publish, V is non-fatal;
#   * a failing WPA game file: player_wpa.json and wpa_games/ go back to HEAD
#     (new files removed, copies kept in the quarantine folder), non-fatal;
#   * a restored file that still fails: V is FATAL (publish nothing);
#   * a dry run (restore = FALSE) reports and changes nothing;
#   * A and F skip a file V kept, and the Discord notification names the
#     non-fatal restore.
#
# Every repo here is a throwaway git repo under tempdir(), seeded from
# tests/fixtures/fo_contract_checks/: a 6-row slice of this repo's ledger
# (3 backtest + 3 genuine rows) and one hand-made WPA game file (game id
# 900000001, "Fixture Player A-D"). WNBA publishes no WPA data yet, so that
# file is test-only: its numbers are made up to satisfy the gate 6 rules and
# describe no real game. The ledger check's live-site comparison is switched
# off (previous base "none"), so nothing here touches the network. Needs node.
#
# Usage: "C:\Program Files\R\R-4.5.2\bin\Rscript.exe" tests/test_publish_fo_contract_checks.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})

old_wd <- getwd()
setwd(REPO_ROOT)
source(file.path(REPO_ROOT, "tools", "publish_web.R"))

Sys.setenv(GIT_AUTHOR_NAME = "test", GIT_AUTHOR_EMAIL = "test@example.com",
           GIT_COMMITTER_NAME = "test", GIT_COMMITTER_EMAIL = "test@example.com")

n_pass <- 0L
n_fail <- 0L
check <- function(cond, label) {
  if (isTRUE(cond)) {
    n_pass <<- n_pass + 1L
    cat("  PASS:", label, "\n")
  } else {
    n_fail <<- n_fail + 1L
    cat("  FAIL:", label, "\n")
  }
}

FIX <- file.path(REPO_ROOT, "tests", "fixtures", "fo_contract_checks")
LEDGER <- "web/public/data/forecast_ledger.json"
GAME <- "web/public/data/wpa_games/900000001.json"
SEASON <- "web/public/data/player_wpa.json"
OTHER <- "web/public/data/other.json"

node <- unname(Sys.which("node"))
if (!nzchar(node)) {
  cat("FAIL: node is not on PATH; assertion V cannot run without it\n")
  quit(status = 1L)
}

git <- function(repo, ...) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(repo), "-c", "core.autocrlf=false",
                                           "-c", "commit.gpgsign=false", ...),
                                  stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  if (!is.null(st) && st != 0L) stop(paste(c(paste(..., collapse = " "), out), collapse = "\n"))
  invisible(as.character(out))
}
read_json <- function(repo, rel) jsonlite::fromJSON(file.path(repo, rel), simplifyVector = FALSE)
write_json <- function(repo, rel, x) {
  p <- file.path(repo, rel)
  dir.create(dirname(p), recursive = TRUE, showWarnings = FALSE)
  writeLines(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", digits = NA, pretty = TRUE), p)
}
status <- function(repo) git(repo, "status", "--porcelain", "--untracked-files=all")
same_as_head <- function(repo, rel) length(git(repo, "status", "--porcelain", "--", rel)) == 0L

# A git repo holding the fixtures at HEAD. `edit_committed` can change the
# ledger before the commit (to commit a bad one).
new_repo <- function(edit_committed = NULL) {
  repo <- normalizePath(tempfile("pw_fo_"), winslash = "/", mustWork = FALSE)
  dir.create(repo)
  git(repo, "init", "-q", "--initial-branch=main")
  # Repo-local, so .pw_git()'s checkout does not rewrite line endings either.
  git(repo, "config", "core.autocrlf", "false")
  # The ledger check's git comparison needs a commit before HEAD.
  writeLines("fixture repo", file.path(repo, "README.md"))
  git(repo, "add", "-A")
  git(repo, "commit", "-q", "-m", "init")
  dir.create(file.path(repo, dirname(GAME)), recursive = TRUE)
  invisible(file.copy(file.path(FIX, "forecast_ledger.json"), file.path(repo, LEDGER)))
  invisible(file.copy(file.path(FIX, "wpa_games", basename(GAME)), file.path(repo, GAME)))
  writeLines('{"x": 0}', file.path(repo, OTHER))
  if (!is.null(edit_committed)) edit_committed(repo)
  git(repo, "add", "-A")
  git(repo, "commit", "-q", "-m", "seed")
  repo
}
run_v <- function(repo, restore = TRUE) {
  q <- normalizePath(tempfile("pw_fo_q_"), winslash = "/", mustWork = FALSE)
  res <- .assert_fo_contract_checks(repo, restore = restore, node = node,
                                    quarantine_root = q, previous_base = "none")
  res$quarantine <- q
  res
}

cat("\n== the vendored copies match their manifest ==\n")
check(length(.pw_fo_vendor_problems()) == 0L, "tools/fo-contract-checks matches manifest.json")

cat("\n== rejected copies go to the repo's gitignored logs folder ==\n")
qroot <- .pw_fo_quarantine_root(REPO_ROOT)
check(identical(qroot, file.path(REPO_ROOT, "logs", "fo_contract_rejected")),
      "default folder is logs/fo_contract_rejected")
ign <- suppressWarnings(system2("git", c("-C", shQuote(REPO_ROOT), "check-ignore", "-q", "--no-index",
                                         "logs/fo_contract_rejected/20261211-000000/x.json")))
check(identical(as.integer(ign), 0L), "logs/fo_contract_rejected/ is gitignored, so the tree stays clean")

cat("\n== rejected copies older than 30 days are pruned ==\n")
proot <- tempfile("pw_fo_prune_")
now <- as.POSIXct("2026-12-11 12:00:00")
for (nm in c("20261101-080000", "20261115-080000", "20261205-080000", "notes")) {
  dir.create(file.path(proot, nm), recursive = TRUE)
}
pruned <- .pw_fo_prune_rejected(proot, keep_days = 30L, now = now)
check(identical(pruned, "20261101-080000"), "only the stamp folder older than 30 days goes")
check(all(dir.exists(file.path(proot, c("20261115-080000", "20261205-080000", "notes")))),
      "newer stamps and non-stamp folders stay")
check(length(.pw_fo_prune_rejected(file.path(proot, "absent"))) == 0L, "a missing folder is fine")
unlink(proot, recursive = TRUE)

cat("\n== passing files ==\n")
repo <- new_repo()
led <- read_json(repo, LEDGER)
new_row <- led$rows[[6]]
new_row$game_id <- "401857999"; new_row$home_team <- "IND"; new_row$away_team <- "MIN"
new_row$home_win_probability <- 0.525; new_row$home_won <- FALSE
led$rows[[7]] <- new_row                       # appending a row is allowed
write_json(repo, LEDGER, led)
writeLines('{"x": 1}', file.path(repo, OTHER))
before <- status(repo)
r <- run_v(repo)
check(isTRUE(r$pass) && !isTRUE(r$fatal), sprintf("V passes on valid files (%s)", r$summary))
check(identical(status(repo), before), "nothing in the working tree changed")
check(length(r$restored) == 0L && length(r$kept) == 0L, "nothing restored or kept")
check(.pw_kept_text(list(checks = list(r))) == "", "a passing V adds nothing to the notification")

cat("\n== a failing ledger is restored; the rest still publishes ==\n")
repo <- new_repo()
led <- read_json(repo, LEDGER)
led$rows[[2]] <- NULL                          # a row disappeared: append-only violation
write_json(repo, LEDGER, led)
writeLines('{"x": 2}', file.path(repo, OTHER))   # an unrelated pending change
game <- read_json(repo, GAME); game$generated_at <- "2026-12-10T06:00:00Z"
write_json(repo, GAME, game)                     # a valid WPA change, also pending
r <- run_v(repo)
check(!isTRUE(r$pass) && !isTRUE(r$fatal), sprintf("V reports, non-fatal (%s)", r$summary))
check(identical(r$restored, LEDGER), "only the ledger is restored")
check(identical(r$kept, "forecast_ledger.json"), "the ledger is passed to A/F as kept")
check(same_as_head(repo, LEDGER), "forecast_ledger.json is back at its HEAD version")
check(!same_as_head(repo, OTHER), "other.json keeps its pending change")
check(!same_as_head(repo, GAME), "the passing WPA change is left for the publish")
check(file.exists(file.path(r$quarantine, list.files(r$quarantine), LEDGER)),
      "the rejected ledger is saved in the quarantine folder")
check(any(grepl("[FAILED]  forecast ledger", r$detail, fixed = TRUE)) &&
      any(grepl("[RESTORED] web/public/data/forecast_ledger.json", r$detail, fixed = TRUE)),
      "the detail says what failed and what was restored")
kept_txt <- .pw_kept_text(list(checks = list(r)))
check(grepl("**V (aggregator forecast-ledger + WPA checks", kept_txt, fixed = TRUE) &&
      grepl("ledger restored", kept_txt, fixed = TRUE),
      "the Discord notification names the non-fatal restore")

cat("\n== A and F skip a file V kept ==\n")
a <- .assert_mtime_freshness(as.POSIXct("2100-01-01"), kept = "forecast_ledger.json")
check(!WEB_JSON_FORECAST_LEDGER %in% a$stale && any(grepl("[KEPT]", a$detail, fixed = TRUE)),
      "A reports the kept ledger as [KEPT], not stale")
f <- .assert_payload_provenance(as.POSIXct("2100-01-01"), kept = "forecast_ledger.json")
check(!"forecast_ledger.json" %in% f$stale && any(grepl("[KEPT]", f$detail, fixed = TRUE)),
      "F reports the kept ledger as [KEPT], not stale")

cat("\n== a failing WPA file is restored; the rest still publishes ==\n")
repo <- new_repo()
game <- read_json(repo, GAME); game$sport <- "nfl"             # wrong folder
write_json(repo, GAME, game)
extra <- game; extra$game_id <- "900000002"
write_json(repo, "web/public/data/wpa_games/900000002.json", extra)  # new, and bad
write_json(repo, SEASON, list(schema_version = 1L))             # new season file, bad
writeLines('{"x": 3}', file.path(repo, OTHER))
r <- run_v(repo)
check(!isTRUE(r$pass) && !isTRUE(r$fatal), sprintf("V reports, non-fatal (%s)", r$summary))
check(setequal(r$restored, c(SEASON, "web/public/data/wpa_games")), "player_wpa.json and wpa_games/ are restored")
check(identical(r$kept, "player_wpa.json"), "player_wpa.json is passed to A/F as kept")
check(same_as_head(repo, GAME), "the edited game file is back at HEAD")
check(!file.exists(file.path(repo, "web/public/data/wpa_games/900000002.json")),
      "the new failing game file is removed")
check(!file.exists(file.path(repo, SEASON)), "player_wpa.json, absent from HEAD, is removed")
check(!same_as_head(repo, OTHER), "other.json keeps its pending change")
check(same_as_head(repo, LEDGER), "the passing ledger is untouched")
qdir <- file.path(r$quarantine, list.files(r$quarantine))
check(file.exists(file.path(qdir, "web/public/data/wpa_games/900000002.json")) &&
      file.exists(file.path(qdir, SEASON)), "the rejected WPA files are saved in the quarantine folder")

cat("\n== a restored file that still fails blocks the publish ==\n")
repo <- new_repo(function(repo) {
  led <- read_json(repo, LEDGER)
  led$rows[[1]]$away_team <- led$rows[[1]]$home_team          # committed bad: teams must differ
  write_json(repo, LEDGER, led)
})
led <- read_json(repo, LEDGER); led$rows[[3]]$home_win_probability <- 1.5
write_json(repo, LEDGER, led)
r <- run_v(repo)
check(!isTRUE(r$pass) && isTRUE(r$fatal), sprintf("V is FATAL (%s)", r$summary))
check(length(r$restored) == 0L, "no file is reported as restored-and-passing")
check(any(grepl("still fails on the restored files", r$detail, fixed = TRUE)), "the detail says the restored copy fails")
fatal_listed <- Filter(function(ch) !isTRUE(ch$pass) && isTRUE(ch$fatal), list(r))
check(length(fatal_listed) == 1L && .pw_kept_text(list(checks = list(r))) == "",
      "a fatal V is listed with the fatal gate failures, not as a non-fatal restore")

cat("\n== a dry run reports and changes nothing ==\n")
repo <- new_repo()
led <- read_json(repo, LEDGER); led$rows[[2]] <- NULL
write_json(repo, LEDGER, led)
before <- status(repo)
r <- run_v(repo, restore = FALSE)
check(!isTRUE(r$pass) && !isTRUE(r$fatal), sprintf("V reports, non-fatal (%s)", r$summary))
check(identical(status(repo), before) && !same_as_head(repo, LEDGER), "the failing ledger is left in place")
check(!dir.exists(r$quarantine), "nothing is written to the quarantine folder")

cat("\n== an edited vendored copy is FATAL ==\n")
vend <- normalizePath(tempfile("pw_fo_vendor_"), winslash = "/", mustWork = FALSE)
dir.create(vend)
invisible(file.copy(list.files(.PW_FO_CHECKS_DIR, full.names = TRUE), vend, recursive = TRUE))
cat("// local edit\n", file = file.path(vend, "scripts", "wpa_check.mjs"), append = TRUE)
r <- .assert_fo_contract_checks(new_repo(), checks_dir = vend, node = node, previous_base = "none")
check(!isTRUE(r$pass) && isTRUE(r$fatal) && any(grepl("scripts/wpa_check.mjs: sha256", r$detail, fixed = TRUE)),
      "V refuses to run an edited copy")

setwd(old_wd)
cat(sprintf("\n%d passed, %d failed\n", n_pass, n_fail))
if (n_fail > 0L) quit(status = 1L)
