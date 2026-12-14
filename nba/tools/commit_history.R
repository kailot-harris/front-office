# tools/commit_history.R
#
# Commit the day's data/history rows to main on their own, apart from the
# publish gate (after NBA_analytics#472).
#
# Why: tools/publish_web.R stages data/history in the same all-or-nothing
# commit as the web payload. When any assertion blocks, or the push fails, a
# day's history rows stay uncommitted in the shared primary checkout. The next
# run's checkout guard stashes them, and the writers cannot write a past date
# again, so the rows were lost or recovered by hand from stashes (#472,
# NFL_analytics#382). schedule_daily.bat now runs this script after the
# publish step on every live run, blocked or not, and on the path where the
# pipeline itself failed.
#
# What it does:
#   1. git fetch origin main.
#   2. For each file in HISTORY_FILES, compare the working copy with the same
#      path on origin/main (blob ids, so line-ending filters apply). Unchanged
#      files are skipped; if none changed it prints one line and stops. After a
#      publish that went through, this is the normal outcome.
#   3. Row check, per changed file: the header must match, and every row on
#      origin/main must still be present unchanged, except
#        - rows of the newest date on origin/main (writers replace their own
#          latest period: the last run of a day rewrites that day's ratings,
#          the momentum board rewrites the current week), and
#        - rows older than the oldest date left in the file (pruning).
#      Anything else means a run rewrote history it should not touch; the
#      script refuses, commits nothing, and prints an [ERROR] line.
#   4. Builds the commit with a temporary index on top of origin/main
#      (read-tree, hash-object, update-index, write-tree, commit-tree). The
#      working tree, the real index and HEAD are not touched, so the
#      regenerated web files a blocked publish leaves behind stay as they are.
#   5. git push origin <commit>:refs/heads/main. A rejected push (someone
#      pushed in between) is retried once on the new tip.
#   6. If the local main was at the old origin/main, moves it to the new
#      commit with `git reset --mixed` (working tree untouched), so the history
#      files are clean and the next guard has nothing of theirs to stash.
#
# It never fails the scheduled run: every outcome exits 0 and prints a
# [HISTORY], [WARN] or [ERROR] line for the log.
#
# Usage (from anywhere):
#   Rscript tools/commit_history.R            # commit and push if needed
#   Rscript tools/commit_history.R --dry-run  # check and report, change nothing
#
# Base R only: it must run when the pipeline's packages are what failed.

# Tracked history files and the column that holds each row's date. Keep in
# step with tools/publish_web.R's hist_paths.
HISTORY_FILES <- c(
  "data/history/ratings_history.csv"       = "date",
  "data/history/momentum_rank_history.csv" = "week_start",
  "data/history/momentum_forward_log.csv"  = "as_of_date",
  "data/history/roster_history.csv"        = "date",
  "data/history/injury_history.csv"        = "date",
  "data/history/rating_sd_history.csv"     = "date"
)
CH_SPORT  <- "NBA"
CH_REPO   <- "NBA_analytics"
CH_BRANCH <- "main"

.ch_git <- function(repo_root, args, index_file = NULL) {
  # R on Windows rewrites HOME to "<USERPROFILE>/Documents", so git launched
  # from a Task Scheduler .bat cannot find ~/.gitconfig, its identity or its
  # credential helper. Same fix as tools/publish_web.R's .pw_git().
  up <- Sys.getenv("USERPROFILE", "")
  if (nzchar(up) && file.exists(file.path(up, ".gitconfig"))) Sys.setenv(HOME = up)
  if (!is.null(index_file)) {
    old <- Sys.getenv("GIT_INDEX_FILE", NA)
    Sys.setenv(GIT_INDEX_FILE = index_file)
    on.exit(if (is.na(old)) Sys.unsetenv("GIT_INDEX_FILE") else Sys.setenv(GIT_INDEX_FILE = old),
            add = TRUE)
  }
  out <- suppressWarnings(system2("git", c("-C", shQuote(repo_root), args),
                                  stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status")
  list(ok = is.null(status) || identical(as.integer(status), 0L),
       out = as.character(out))
}

.ch_read_csv <- function(lines) {
  lines <- sub("\r$", "", lines)
  lines <- lines[nzchar(lines)]
  if (!length(lines)) return(NULL)
  utils::read.csv(text = paste(lines, collapse = "\n"), colClasses = "character",
                  check.names = FALSE, na.strings = character(0),
                  stringsAsFactors = FALSE)
}

# Returns "" when `new_lines` keeps every row of `old_lines` it must keep,
# otherwise a short reason.
check_history_rows <- function(old_lines, new_lines, date_col) {
  old <- .ch_read_csv(old_lines)
  new <- .ch_read_csv(new_lines)
  if (is.null(old)) return("")
  if (is.null(new)) return("the working copy is empty")
  if (!identical(names(old), names(new))) {
    return(sprintf("header changed (was: %s; now: %s)",
                   paste(names(old), collapse = ","), paste(names(new), collapse = ",")))
  }
  if (!date_col %in% names(old)) return(sprintf("no '%s' column", date_col))
  if (!nrow(old)) return("")
  key <- function(df) do.call(paste, c(unname(as.list(df)), sep = "\x1f"))
  missing <- !(key(old) %in% key(new))
  if (!any(missing)) return("")
  old_dates <- old[[date_col]]
  newest_old <- max(old_dates)
  oldest_new <- if (nrow(new)) min(new[[date_col]]) else ""
  allowed <- old_dates == newest_old | old_dates < oldest_new
  bad <- missing & !allowed
  if (!any(bad)) return("")
  sprintf("%d row(s) already on %s were changed or removed (first: %s = %s)",
          sum(bad), CH_BRANCH, date_col, old_dates[bad][1])
}

.ch_newest <- function(lines, date_col) {
  df <- tryCatch(.ch_read_csv(lines), error = function(e) NULL)
  if (is.null(df) || !nrow(df) || !date_col %in% names(df)) return(NA_character_)
  max(df[[date_col]])
}

commit_history <- function(repo_root, files = HISTORY_FILES, branch = CH_BRANCH,
                           dry_run = FALSE, attempts = 2L) {
  say <- function(...) cat(sprintf(...), "\n", sep = "")
  remote_ref <- paste0("origin/", branch)
  result <- list(status = "failed", commit = NA_character_, files = character(0))

  for (attempt in seq_len(attempts)) {
    fetched <- .ch_git(repo_root, c("fetch", "-q", "origin", branch))
    if (!fetched$ok) {
      say("[WARN] commit_history: git fetch origin %s failed; history not committed. %s",
          branch, paste(fetched$out, collapse = " "))
      return(invisible(result))
    }
    base <- .ch_git(repo_root, c("rev-parse", remote_ref))$out[1]

    changed <- character(0)
    for (f in names(files)) {
      path <- file.path(repo_root, f)
      if (!file.exists(path)) next
      blob_new <- .ch_git(repo_root, c("hash-object", paste0("--path=", f), shQuote(path)))
      blob_old <- .ch_git(repo_root, c("rev-parse", "-q", "--verify", paste0(base, ":", f)))
      if (!blob_new$ok) {
        say("[WARN] commit_history: could not hash %s; history not committed.", f)
        return(invisible(result))
      }
      if (blob_old$ok && identical(blob_new$out[1], blob_old$out[1])) next
      changed <- c(changed, f)
    }
    if (!length(changed)) {
      say("[HISTORY] data/history already matches %s (%s); nothing to commit.",
          remote_ref, substr(base, 1, 8))
      result$status <- "nothing"
      return(invisible(result))
    }

    newest <- character(0)
    for (f in changed) {
      new_lines <- readLines(file.path(repo_root, f), warn = FALSE, encoding = "UTF-8")
      old <- .ch_git(repo_root, c("show", paste0(base, ":", f)))
      why <- if (old$ok) check_history_rows(old$out, new_lines, files[[f]]) else ""
      if (nzchar(why)) {
        say("[ERROR] commit_history: %s: %s. Nothing committed; the rows stay in the working tree (and in the daily backup).",
            f, why)
        result$status <- "refused"
        return(invisible(result))
      }
      newest <- c(newest, .ch_newest(new_lines, files[[f]]))
    }
    newest <- if (all(is.na(newest))) "unknown date" else max(newest, na.rm = TRUE)

    if (dry_run) {
      say("[HISTORY] dry run: would commit %s on top of %s.", paste(changed, collapse = ", "),
          substr(base, 1, 8))
      result$status <- "dry-run"
      result$files <- changed
      return(invisible(result))
    }

    index <- tempfile("commit-history-index-")
    on.exit(unlink(index), add = TRUE)
    step <- .ch_git(repo_root, c("read-tree", base), index_file = index)
    for (f in changed) {
      if (!step$ok) break
      blob <- .ch_git(repo_root, c("hash-object", "-w", paste0("--path=", f),
                                   shQuote(file.path(repo_root, f))))
      step <- if (blob$ok) {
        .ch_git(repo_root, c("update-index", "--add", "--cacheinfo",
                             paste0("100644,", blob$out[1], ",", f)), index_file = index)
      } else blob
    }
    tree <- if (step$ok) .ch_git(repo_root, "write-tree", index_file = index) else step
    msg <- sprintf("Record %s history rows through %s apart from the publish\n\nCommitted by tools/commit_history.R from the scheduled run: %s.",
                   CH_SPORT, newest, paste(changed, collapse = ", "))
    msg_file <- tempfile("commit-history-msg-")
    on.exit(unlink(msg_file), add = TRUE)
    writeLines(msg, msg_file, useBytes = TRUE)
    commit <- if (tree$ok) {
      .ch_git(repo_root, c("commit-tree", tree$out[1], "-p", base, "-F", shQuote(msg_file)))
    } else tree
    if (!commit$ok) {
      say("[WARN] commit_history: building the commit failed; history not committed. %s",
          paste(commit$out, collapse = " "))
      return(invisible(result))
    }
    sha <- commit$out[1]

    pushed <- .ch_git(repo_root, c("push", "-q", "origin", paste0(sha, ":refs/heads/", branch)))
    if (!pushed$ok) {
      if (attempt < attempts) {
        say("[WARN] commit_history: push rejected; fetching %s and trying once more.", remote_ref)
        next
      }
      say("[WARN] commit_history: push to %s %s rejected twice; history not committed. %s",
          CH_REPO, branch, paste(pushed$out, collapse = " "))
      return(invisible(result))
    }
    say("[HISTORY] committed and pushed %s (%s) to %s %s: %s.", substr(sha, 1, 8), newest,
        CH_REPO, branch, paste(changed, collapse = ", "))
    result$status <- "committed"
    result$commit <- sha
    result$files <- changed

    head <- .ch_git(repo_root, c("rev-parse", "HEAD"))$out[1]
    cur <- .ch_git(repo_root, c("rev-parse", "--abbrev-ref", "HEAD"))$out[1]
    if (identical(cur, branch) && identical(head, base)) {
      moved <- .ch_git(repo_root, c("reset", "--mixed", "-q", sha))
      if (moved$ok) {
        say("[HISTORY] local %s moved to %s; the working tree was not touched.", branch,
            substr(sha, 1, 8))
      } else {
        say("[WARN] commit_history: could not move local %s to %s; the next run's fast-forward will. %s",
            branch, substr(sha, 1, 8), paste(moved$out, collapse = " "))
      }
    } else {
      say("[HISTORY] local HEAD (%s on %s) was not at the old %s, so it was left alone; the next run's fast-forward picks the commit up.",
          substr(head, 1, 8), cur, remote_ref)
    }
    return(invisible(result))
  }
  invisible(result)
}

# CLI: run only when invoked as `Rscript tools/commit_history.R`, not when
# source()d by a test.
.ch_file_arg <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
if (length(.ch_file_arg) && identical(basename(.ch_file_arg[1]), "commit_history.R")) {
  .ch_root <- normalizePath(file.path(dirname(normalizePath(.ch_file_arg[1])), ".."),
                            winslash = "/")
  tryCatch(
    commit_history(.ch_root, dry_run = "--dry-run" %in% commandArgs(TRUE)),
    error = function(e) cat(sprintf("[WARN] commit_history: %s; history not committed.\n",
                                    conditionMessage(e)))
  )
  quit(status = 0L)
}
