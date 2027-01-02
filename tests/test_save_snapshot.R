# tools/save_snapshot.R saves dated copies of the published projections (#726).
# Builds a throwaway bare remote and clones in tempdir(); touches nothing else.
# Run from repo root: Rscript tests/test_save_snapshot.R
source("tools/save_snapshot.R")

fails <- 0L
check <- function(ok, label, detail = character(0)) {
  cat(sprintf("%s %s\n", if (isTRUE(ok)) "PASS" else "FAIL", label))
  if (!isTRUE(ok)) { fails <<- fails + 1L; if (length(detail)) cat(paste0("       ", detail, "\n"), sep = "") }
}
git <- function(dir, ...) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(dir), ...), stdout = TRUE, stderr = TRUE))
  if (!is.null(attr(out, "status")) && attr(out, "status") != 0L)
    stop(sprintf("git %s failed: %s", paste(c(...), collapse = " "), paste(out, collapse = " ")))
  invisible(out)
}
put <- function(path, text) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  con <- file(path, "wb"); on.exit(close(con)); writeBin(charToRaw(text), con)
}
utc <- function(x) as.POSIXct(x, tz = "UTC")
REPO <- normalizePath(".", winslash = "/")
TEAMS <- "web/public/data/projections_season_teams.json"
PLAYERS <- "web/public/data/projections_season_players.json"
META <- "web/public/data/projections_models_metadata.json"
SEASON <- list("2026-27" = list(opening = "2026-10-20", first_tip = "2026-10-20T19:00:00Z"))

# ---- which dates, and when each one ends -----------------------------------------------------
d <- snapshot_dates("2026-27", SEASON[["2026-27"]])
check(identical(d$date, c("2026-10-20", "2026-11-01", "2026-12-01", "2027-01-01", "2027-02-01",
                          "2027-03-01", "2027-04-01", "2027-05-01", "2027-06-01")),
      "the dates are opening night and the 1st of each month from November to June")
at <- function(date, col) format(d[[col]][d$date == date], "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
check(at("2026-10-20", "cutoff") == "2026-10-20T19:00:00Z", "opening night is cut off at the first tip")
check(at("2026-10-20", "ends") == "2026-10-21T03:59:59Z", "opening night ends with the day in New York")
check(at("2027-01-01", "cutoff") == "2027-01-02T04:59:59Z", "a winter date is cut off at the end of the day in New York")
check(at("2026-11-01", "cutoff") == "2026-11-02T04:59:59Z", "so is the day the clocks go back")
check(at("2027-05-01", "cutoff") == "2027-05-02T03:59:59Z", "so is a summer-time date")

# ---- the call in schedule_daily.bat -----------------------------------------------------------
bat <- readLines("schedule_daily.bat", warn = FALSE); code <- !grepl("^\\s*REM\\b", bat, ignore.case = TRUE)
call_at <- which(code & grepl("save_snapshot", bat, fixed = TRUE))
check(length(call_at) == 1L && grepl("^if \"%HISTORY_LIVE%\"==\"1\" %RSCRIPT% \"%PROJECT_DIR%\\\\tools\\\\save_snapshot.R\" >> \"%LOG_FILE%\" 2>&1$", bat[call_at]),
      "schedule_daily.bat calls it once, in live modes only, into the log")
check(length(call_at) == 1L && call_at > max(which(code & grepl("publish_web\\.R|commit_history\\.R", bat))) &&
        any(code & grepl("^exit /b %PIPELINE_EXIT%", bat) & seq_along(bat) > call_at), "after the publish, without changing the script's exit code")

# ---- throwaway repos ---------------------------------------------------------------------------
root <- file.path(tempdir(), "save snapshot test"); unlink(root, recursive = TRUE); dir.create(root)
# A remote and two clones. "author" publishes; "work" stands in for the primary checkout and
# converts line ends, as Git for Windows does by default.
scene <- function(name) {
  s <- list(remote = file.path(root, name, "remote.git"), author = file.path(root, name, "author"), work = file.path(root, name, "the work"))
  dir.create(file.path(root, name))
  system2("git", c("init", "-q", "--bare", "-b", "main", shQuote(s$remote)))
  for (w in c("author", "work")) {
    if (w == "work") { publish(s, "2026-10-18T04:44:00Z", "r1", players = TRUE); publish(s, "2026-10-20T20:00:00Z", "r2", players = TRUE) }
    suppressWarnings(system2("git", c("clone", "-q", "-c", paste0("core.autocrlf=", if (w == "work") "true" else "false"), shQuote(s$remote), shQuote(s[[w]])), stdout = TRUE, stderr = TRUE))
    git(s[[w]], "config", "user.name", "test"); git(s[[w]], "config", "user.email", "test@example.invalid")
    if (w == "author") git(s$author, "checkout", "-q", "-B", "main")
  }
  s
}
# One publish at a given time. Players are written only when asked, as in the real pipeline.
publish <- function(s, when, tag, players = FALSE, files = NULL) {
  put(file.path(s$author, ".gitattributes"), "data/snapshots/** -text\n")
  put(file.path(s$author, TEAMS), sprintf("[\"teams %s\"]\n", tag))
  if (players) put(file.path(s$author, PLAYERS), sprintf("[\"Joki\u0107 %s\"]\r\n[no newline at the end]", tag))
  put(file.path(s$author, META), sprintf("{\n  \"generated_at\": \"run-%s\",\n  \"season\": 2027\n}\n", tag))
  for (f in names(files)) put(file.path(s$author, f), files[[f]])
  Sys.setenv(GIT_AUTHOR_DATE = when, GIT_COMMITTER_DATE = when); on.exit(Sys.unsetenv(c("GIT_AUTHOR_DATE", "GIT_COMMITTER_DATE")))
  git(s$author, "add", "-A"); git(s$author, "commit", "-q", "-m", shQuote(paste("publish", tag))); git(s$author, "push", "-q", "origin", "main")
}
tip <- function(s) git(s$remote, "rev-parse", "main")[1]
blob <- function(s, rev, path) git(s$remote, "rev-parse", paste0(rev, ":", path))[1]
at_tag <- function(s, tag) git(s$remote, "log", "-1", "--format=%H", shQuote(paste0("--grep=publish ", tag, "$")), "main")[1]
# Everything about the checkout that the tool must leave alone.
state <- function(s) list(head = git(s$work, "rev-parse", "HEAD")[1], branch = git(s$work, "rev-parse", "--abbrev-ref", "HEAD")[1],
  status = git(s$work, "status", "--porcelain", "-u"), index = git(s$work, "ls-files", "-s"),
  files = tools::md5sum(list.files(s$work, recursive = TRUE, all.files = TRUE, full.names = TRUE, pattern = "json$|attributes$")))
run <- function(s, now, ...) {
  res <- NULL
  out <- capture.output(res <- save_snapshot(s$work, now = utc(now), seasons = SEASON, ...))
  c(res, list(out = out))
}
SNAP <- "data/snapshots/2026-27/"
manifest <- function(s) { f <- tempfile(); on.exit(unlink(f)); writeLines(git(s$remote, "show", paste0("main:", SNAP, "manifest.csv")), f); utils::read.csv(f, colClasses = "character") }

# 1. Not due: before opening night is over.
s <- scene("one"); t0 <- tip(s); before <- state(s)
r <- run(s, "2026-10-21 03:59:00")
check(r$status == "nothing" && tip(s) == t0, "not due: nothing is saved while opening night is still on", r$out)

# 2. Due: opening night, one minute later. The copy is the one published before the first tip.
r <- run(s, "2026-10-21 04:01:00")
check(r$status == "saved" && identical(r$dates, "2026-10-20") && tip(s) == r$commit, "due: opening night is saved and pushed", r$out)
check(git(s$remote, "rev-parse", "main^")[1] == t0, "its commit sits directly on the old origin/main")
check(identical(sort(git(s$remote, "diff-tree", "--no-commit-id", "--name-only", "-r", "main")),
                sort(paste0(SNAP, c("2026-10-20/projections_season_teams.json", "2026-10-20/projections_season_players.json",
                                    "2026-10-20/projections_models_metadata.json", "manifest.csv")))), "the commit holds the three files and the manifest only")
same <- vapply(c(TEAMS, PLAYERS, META), function(p) blob(s, "main", paste0(SNAP, "2026-10-20/", basename(p))) == blob(s, at_tag(s, "r1"), p), TRUE)
check(all(same), "each copy is byte for byte the version published before the cutoff, not the later one")
m <- manifest(s); f <- tempfile()
invisible(system2("git", c("-C", shQuote(s$remote), "cat-file", "blob", m$git_blob[2]), stdout = f))
check(identical(names(m), c("date", "file", "source_commit", "commit_date", "git_blob", "sha256", "model_run_stamp")) && nrow(m) == 3L &&
        all(m$source_commit == at_tag(s, "r1")) && all(m$model_run_stamp == "run-r1") && all(as.POSIXct(sub("(Z|[+]00:00)$", "", m$commit_date), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC") == utc("2026-10-18 04:44:00")) &&
        m$git_blob[2] == blob(s, at_tag(s, "r1"), PLAYERS) && m$sha256[2] == unname(tools::sha256sum(f)),
      "the manifest row has the source commit, its date, the blob id, the sha256 and the run stamp", capture.output(print(m)))
check(identical(state(s), before), "the primary checkout is clean and its HEAD, index and files are untouched")

# 3. Already saved.
t1 <- tip(s); r <- run(s, "2026-10-25 12:00:00")
check(r$status == "nothing" && tip(s) == t1, "already saved: a second run makes no commit", r$out)

# 4. Missed dates are taken from history, each as it stood then. Players were last written earlier.
publish_from <- function(s, ...) { git(s$author, "pull", "-q", "origin", "main"); publish(s, ...) }
publish_from(s, "2026-10-31T13:00:00Z", "r3", players = TRUE)
publish_from(s, "2026-11-02T04:30:00Z", "r4")
publish_from(s, "2026-11-02T05:30:00Z", "r5", players = TRUE)
publish_from(s, "2026-12-01T14:00:00Z", "r6")
publish_from(s, "2027-01-01T14:00:00Z", "r7")
t4 <- tip(s); old_manifest <- git(s$remote, "show", paste0("main:", SNAP, "manifest.csv"))
put(file.path(s$work, TEAMS), "[\"rebuilt here, never published\"]\n"); before <- state(s)
r <- run(s, "2027-01-01 15:00:00", dry_run = TRUE)
check(r$status == "dry-run" && identical(r$dates, c("2026-11-01", "2026-12-01")) && tip(s) == t4, "a dry run names the due dates and pushes nothing", r$out)
r <- run(s, "2027-01-01 15:00:00")
check(r$status == "saved" && identical(r$dates, c("2026-11-01", "2026-12-01")), "missed dates: both are caught up; today's date is not taken early", r$out)
m <- manifest(s)
check(identical(m$source_commit[4:9], unname(c(at_tag(s, "r4"), at_tag(s, "r3"), at_tag(s, "r4"), at_tag(s, "r6"), at_tag(s, "r5"), at_tag(s, "r6")))) &&
        identical(m$model_run_stamp[4:9], c("run-r4", "run-r3", "run-r4", "run-r6", "run-r5", "run-r6")),
      "each file carries the commit and run stamp it was last published with", capture.output(print(m)))
check(identical(head(git(s$remote, "show", paste0("main:", SNAP, "manifest.csv")), 4), old_manifest), "the rows already in the manifest are unchanged")
check(blob(s, "main", paste0(SNAP, "2026-12-01/projections_season_teams.json")) == blob(s, at_tag(s, "r6"), TEAMS), "a file changed in the working tree is not what gets saved")
check(identical(state(s), before), "a dirty checkout keeps its own changes and gains none")

# 5. The repo's own snapshot test passes on what the tool wrote.
git(s$work, "checkout", "-q", "--", "."); git(s$work, "pull", "-q", "--ff-only", "origin", "main")
owd <- setwd(s$work)
out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), shQuote(file.path(REPO, "tests/test_projection_snapshots.R")), stdout = TRUE, stderr = TRUE))
setwd(owd)
check(is.null(attr(out, "status")) && any(grepl("^PASS \\(a\\) all 9 ", out)) && any(grepl("^PASS \\(b\\).* 9 file", out)), "tests/test_projection_snapshots.R passes on the saved copies", tail(out, 6))

# 6. Someone else pushes between the fetch and the push: the first push is rejected, the second lands on theirs.
s <- scene("race"); mark <- file.path(root, "race", "pushed")
put(file.path(s$author, "README.md"), "other\n"); git(s$author, "add", "-A"); git(s$author, "commit", "-q", "-m", "other"); theirs <- git(s$author, "rev-parse", "HEAD")[1]
hook <- file.path(s$work, ".git/hooks/pre-push")
put(hook, sprintf("#!/bin/sh\n[ -f '%s' ] && exit 0\ntouch '%s'\nunset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX\ngit -C '%s' push -q origin main\n",
                  normalizePath(mark, "/", FALSE), normalizePath(mark, "/", FALSE), normalizePath(s$author, "/")))
Sys.chmod(hook, "755"); before <- state(s)
r <- run(s, "2026-10-22 12:00:00")
check(file.exists(mark) && sum(grepl("^\\[WARN\\].*push", r$out)) == 1L, "push rejected once: the log says so", r$out)
check(r$status == "saved" && tip(s) == r$commit && git(s$remote, "rev-parse", "main^")[1] == theirs, "the retry succeeds on top of the other push", r$out)
check(identical(state(s), before), "the primary checkout is still untouched")

# 7. The remote refuses every push. Run as the scheduled script runs it, with the real clock and dates.
s <- scene("refused")
git(s$author, "pull", "-q", "origin", "main")
publish(s, "2026-10-20T21:00:00Z", "r8", files = list("tools/save_snapshot.R" = paste0(paste(readLines(file.path(REPO, "tools/save_snapshot.R"), encoding = "UTF-8"), collapse = "\n"), "\n")))
git(s$work, "pull", "-q", "--ff-only", "origin", "main")
hook <- file.path(s$remote, "hooks/pre-receive"); put(hook, sprintf("#!/bin/sh\necho x >> '%s'\nexit 1\n", normalizePath(file.path(root, "tries"), "/", FALSE))); Sys.chmod(hook, "755")
t7 <- tip(s); before <- state(s)
cli <- function() suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), shQuote(file.path(s$work, "tools/save_snapshot.R")), stdout = TRUE, stderr = TRUE))
out <- cli()
check(length(readLines(file.path(root, "tries"))) == 2L && tip(s) == t7, "push refused: it is tried twice and nothing lands", out)
check(is.null(attr(out, "status")) && any(grepl("^\\[ERROR\\] save_snapshot: .*push", out)), "push refused twice: exit 0 and an [ERROR] line", out)
check(identical(state(s), before), "the primary checkout is untouched after the failure")

# 8. Other failures: exit 0, one [ERROR] line, nothing pushed.
git(s$work, "remote", "set-url", "origin", shQuote(file.path(root, "no such remote.git")))
out <- cli(); check(is.null(attr(out, "status")) && any(grepl("^\\[ERROR\\] save_snapshot: .*fetch", out)), "no remote: exit 0 and an [ERROR] line", out)
s <- scene("gap"); git(s$author, "pull", "-q", "origin", "main"); git(s$author, "rm", "-q", PLAYERS)
publish(s, "2026-10-30T12:00:00Z", "r9"); t8 <- tip(s)
r <- run(s, "2026-11-03 12:00:00")
check(any(grepl("^\\[ERROR\\] save_snapshot: 2026-11-01 .*projections_season_players", r$out)) && identical(r$dates, "2026-10-20"),
      "a file missing at one date's cutoff: that date is an [ERROR], the other date is still saved", r$out)
check(!length(git(s$remote, "ls-tree", "--name-only", "main", paste0(SNAP, "2026-11-01"))), "no part of the incomplete date is saved")
out <- capture.output(r <- save_snapshot(s$work, now = utc("2027-10-05 12:00:00"), seasons = SEASON, dry_run = TRUE))
check(any(grepl("^\\[ERROR\\] save_snapshot: .*2027-28", out)), "a season with no opening night listed is an [ERROR], not silence", out)

unlink(root, recursive = TRUE)
cat(sprintf("\n%d failure(s)\n", fails))
quit(status = if (fails) 1L else 0L)
