# Saves a dated copy of the published season projections under data/snapshots/ (#726).
#
#   Rscript tools/save_snapshot.R [--dry-run]
#
# The projections are overwritten on every publish, so a later check of how they did needs
# copies from fixed dates: opening night, then the 1st of each month from November to June.
# schedule_daily.bat runs this after the publish step of a live run. Each run saves every date
# that is over and has no folder on origin/main yet, so a missed day is made up by the next run.
#
# A copy is the exact bytes that were on origin/main at that date's cutoff, taken from git
# history. Nothing is read from the working tree and no figure is worked out again here.
# The cutoff is the end of the day in New York; for opening night it is the first tip-off.
# data/snapshots/<season>/manifest.csv says which commit each file came from.
#
# The copies go in their own commit, built on origin/main in a temporary index and pushed, with
# one retry. HEAD, the index and the working tree are never touched: local main gets the commit
# at the next fast-forward (tools/ff_main.bat). Every problem is an [ERROR] line and the exit
# code is always 0, so this can never stop a publish.
#
# Base R only. Tests: tests/test_save_snapshot.R; the saved copies: tests/test_projection_snapshots.R

# One line per season. From 1 October a season missing here is an [ERROR] on every run.
# first_tip is the scheduled start, in UTC, of the first game on opening night. In 2026-27 that
# really is 3:00 PM in New York: BOS at DET, game_start in web/public/data/forecast_ledger.json.
SNAPSHOT_SEASONS <- list(
  "2026-27" = list(opening = "2026-10-20", first_tip = "2026-10-20T19:00:00Z")
)
SNAPSHOT_FILES <- file.path("web/public/data", c("projections_season_teams.json", "projections_season_players.json",
                                                 "projections_models_metadata.json"))
# The team and player files carry no time of their own; this one has the model run's.
SNAPSHOT_STAMP_FILE <- SNAPSHOT_FILES[3]
SNAPSHOT_COLS <- c("date", "file", "source_commit", "commit_date", "git_blob", "sha256", "model_run_stamp")

# A season's dates, the moment each copy is taken as of, and the moment the date is over.
snapshot_dates <- function(season, info) {
  y <- as.integer(substr(season, 1, 4))
  date <- c(info$opening, sprintf("%d-%02d-01", c(y, y, rep(y + 1L, 6)), c(11:12, 1:6)))
  ends <- do.call(c, lapply(date, function(d) as.POSIXct(paste(d, "23:59:59"), tz = "America/New_York")))
  attr(ends, "tzone") <- "UTC"
  cutoff <- ends
  cutoff[1] <- as.POSIXct(info$first_tip, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  data.frame(season = season, date = date, cutoff = cutoff, ends = ends)
}

.ss_git <- function(repo_root, args, index_file = NULL) {
  # R on Windows points HOME at Documents, where git finds no .gitconfig and no identity.
  profile <- Sys.getenv("USERPROFILE")
  if (nzchar(profile) && file.exists(file.path(profile, ".gitconfig"))) {
    home <- Sys.getenv("HOME"); Sys.setenv(HOME = profile); on.exit(Sys.setenv(HOME = home), add = TRUE)
  }
  if (!is.null(index_file)) {
    Sys.setenv(GIT_INDEX_FILE = index_file); on.exit(Sys.unsetenv("GIT_INDEX_FILE"), add = TRUE)
  }
  out <- suppressWarnings(system2("git", c("-C", shQuote(repo_root), args), stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  list(ok = is.null(st) || st == 0L, out = as.character(out))
}
# Same, but a failure stops with what git said.
.ss_must <- function(repo_root, what, args, index_file = NULL) {
  r <- .ss_git(repo_root, args, index_file)
  if (!r$ok) stop(what, " failed: ", paste(utils::tail(r$out, 3), collapse = " | "), call. = FALSE)
  r$out
}
# The one line of the output that looks like the answer, past any warning git printed.
.ss_line <- function(repo_root, what, args, pattern = "^[0-9a-f]{40}$", index_file = NULL) {
  hit <- grep(pattern, .ss_must(repo_root, what, args, index_file), value = TRUE)
  if (length(hit) != 1L) stop(what, " gave no usable answer", call. = FALSE)
  hit
}
.ss_blob_to_file <- function(repo_root, id) {
  f <- tempfile("snapshot-blob-")
  st <- suppressWarnings(system2("git", c("-C", shQuote(repo_root), "cat-file", "blob", id), stdout = f, stderr = FALSE))
  if (st != 0L) stop("git cat-file blob ", id, " failed", call. = FALSE)
  f
}

# The manifest rows for one date: which commit last wrote each file before the cutoff.
.ss_rows <- function(repo_root, tip, date, cutoff) {
  before <- format(cutoff, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  as_of <- .ss_line(repo_root, "finding the commit at the cutoff",
                    c("rev-list", "-1", "--first-parent", paste0("--before=", before), tip))
  rows <- lapply(SNAPSHOT_FILES, function(path) {
    blob <- .ss_line(repo_root, paste("finding", path, "at the cutoff"), c("rev-parse", "-q", "--verify", paste0(as_of, ":", path)))
    src <- strsplit(.ss_line(repo_root, paste("finding the commit that wrote", path),
                             c("log", "-1", shQuote("--format=%H %cI"), as_of, "--", path), "^[0-9a-f]{40} \\S+$"), " ")[[1]]
    meta <- .ss_blob_to_file(repo_root, paste0(src[1], ":", SNAPSHOT_STAMP_FILE)); on.exit(unlink(meta), add = TRUE)
    text <- paste(readLines(meta, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
    stamp <- regmatches(text, regexec("\"generated_at\"\\s*:\\s*\"([^\",]+)\"", text))[[1]][2]
    if (is.na(stamp)) stop("no generated_at in ", SNAPSHOT_STAMP_FILE, " at ", src[1], call. = FALSE)
    bytes <- .ss_blob_to_file(repo_root, blob); on.exit(unlink(bytes), add = TRUE)
    data.frame(date = date, file = basename(path), source_commit = src[1], commit_date = src[2],
               git_blob = blob, sha256 = unname(tools::sha256sum(bytes)), model_run_stamp = stamp)
  })
  do.call(rbind, rows)
}

# The manifest on origin/main with the new rows added at the end, as a file to hash.
.ss_manifest <- function(repo_root, tip, path, rows) {
  old <- .ss_git(repo_root, c("rev-parse", "-q", "--verify", paste0(tip, ":", path)))
  text <- paste(SNAPSHOT_COLS, collapse = ",")
  bytes <- charToRaw(paste0(text, "\n"))
  if (old$ok) {
    f <- .ss_blob_to_file(repo_root, old$out[1]); on.exit(unlink(f))
    bytes <- readBin(f, "raw", file.size(f))
    if (!identical(readLines(f, n = 1L, warn = FALSE), text)) stop(path, " has unexpected columns", call. = FALSE)
    if (bytes[length(bytes)] != as.raw(10L)) bytes <- c(bytes, as.raw(10L))
  }
  new <- paste0(do.call(paste, c(unname(as.list(rows[SNAPSHOT_COLS])), sep = ",")), "\n", collapse = "")
  out <- tempfile("snapshot-manifest-")
  writeBin(c(bytes, charToRaw(new)), out)
  out
}

# Builds the commit on top of origin/main without touching the checkout; returns its id.
.ss_commit <- function(repo_root, tip, rows) {
  idx <- tempfile("snapshot-index-"); msg <- tempfile("snapshot-msg-")
  on.exit(unlink(c(idx, msg)))
  .ss_must(repo_root, "git read-tree", c("read-tree", tip), idx)
  add <- function(blob, path) .ss_must(repo_root, "git update-index",
    c("update-index", "--add", "--cacheinfo", paste("100644", blob, path, sep = ",")), idx)
  for (season in unique(rows$season)) {
    r <- rows[rows$season == season, ]; dir <- paste0("data/snapshots/", season)
    for (i in seq_len(nrow(r))) add(r$git_blob[i], paste(dir, r$date[i], r$file[i], sep = "/"))
    f <- .ss_manifest(repo_root, tip, paste0(dir, "/manifest.csv"), r)
    add(.ss_line(repo_root, "git hash-object", c("hash-object", "-w", "--no-filters", "--", shQuote(f))), paste0(dir, "/manifest.csv"))
    unlink(f)
  }
  dates <- unique(rows$date)
  writeLines(c(sprintf("data: save the published projections for %s", paste(dates, collapse = ", ")), "",
               "Exact copies of the files on origin/main at each date's cutoff, taken from git history",
               "by tools/save_snapshot.R. The source commits are in the season's manifest.csv."), msg)
  tree <- .ss_line(repo_root, "git write-tree", "write-tree", index_file = idx)
  .ss_line(repo_root, "git commit-tree", c("commit-tree", tree, "-p", tip, "-F", shQuote(msg)))
}

# status: "nothing", "dry-run", "saved" or "failed". dates: those saved (or due, in a dry run).
save_snapshot <- function(repo_root, now = Sys.time(), seasons = SNAPSHOT_SEASONS, dry_run = FALSE) {
  say <- function(level, ...) cat(sprintf("[%s] save_snapshot: %s\n", level, paste0(...)))
  done <- function(status, dates = character(0), commit = NA_character_)
    invisible(list(status = status, dates = dates, commit = commit))

  y <- as.integer(format(now, "%Y", tz = "America/New_York"))
  if (as.integer(format(now, "%m", tz = "America/New_York")) < 10L) y <- y - 1L
  season_now <- sprintf("%d-%02d", y, (y + 1L) %% 100L)
  if (!season_now %in% names(seasons))
    say("ERROR", "no opening night is listed for ", season_now, ", so none of its projections are being saved. Add it to SNAPSHOT_SEASONS.")
  due <- do.call(rbind, Map(snapshot_dates, names(seasons), seasons))
  due <- due[as.numeric(due$ends) < as.numeric(now), ]

  tryCatch({
    for (attempt in 1:2) {
      .ss_must(repo_root, "git fetch origin main", c("fetch", "-q", "origin", "main"))
      tip <- .ss_line(repo_root, "git rev-parse origin/main", c("rev-parse", "origin/main"))
      # git writes each saved path on its own line; a date with any file there is already saved.
      have <- .ss_must(repo_root, "git ls-tree", c("ls-tree", "-r", "--name-only", tip, "--", "data/snapshots/"))
      todo <- due[!paste(due$season, due$date, sep = "/") %in% sub("^data/snapshots/([^/]+/[^/]+)/.*$", "\\1", have), ]
      rows <- NULL
      for (i in seq_len(nrow(todo))) {
        r <- tryCatch(.ss_rows(repo_root, tip, todo$date[i], todo$cutoff[i]), error = function(e) {
          if (attempt == 1L) say("ERROR", todo$date[i], " not saved: ", conditionMessage(e))
          NULL
        })
        if (!is.null(r)) rows <- rbind(rows, cbind(season = todo$season[i], r))
      }
      if (is.null(rows)) {
        if (!nrow(todo)) say("INFO", "nothing to save: ", nrow(due), " date(s) over, all of them on origin/main.")
        return(done(if (nrow(todo)) "failed" else "nothing"))
      }
      dates <- unique(rows$date)
      if (dry_run) {
        say("INFO", "dry run, nothing saved. Due: ", paste(dates, collapse = ", "))
        return(done("dry-run", dates))
      }
      commit <- .ss_commit(repo_root, tip, rows)
      push <- .ss_git(repo_root, c("push", "origin", paste0(commit, ":refs/heads/main")))
      if (push$ok) {
        say("INFO", "saved ", paste(dates, collapse = ", "), " and pushed ", substr(commit, 1, 9), ".")
        return(done("saved", dates, commit))
      }
      why <- paste(utils::tail(push$out, 3), collapse = " | ")
      if (attempt == 1L) say("WARN", "push rejected, trying once more on a new origin/main: ", why)
    }
    say("ERROR", "push failed twice, so ", paste(dates, collapse = ", "), " is not saved; the next live run tries again: ", why)
    done("failed")
  }, error = function(e) {
    say("ERROR", "nothing saved; the next live run tries again: ", conditionMessage(e))
    done("failed")
  })
}

.ss_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
if (length(.ss_file) == 1L && basename(.ss_file) == "save_snapshot.R") {
  tryCatch({
    here <- normalizePath(gsub("~+~", " ", .ss_file, fixed = TRUE), winslash = "/")
    save_snapshot(dirname(dirname(here)), dry_run = "--dry-run" %in% commandArgs(TRUE))
  }, error = function(e) cat(sprintf("[ERROR] save_snapshot: %s\n", conditionMessage(e))))
  quit(status = 0L)
}
