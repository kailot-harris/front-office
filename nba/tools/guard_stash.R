# ==============================================================================
# tools/guard_stash.R  (NBA_analytics#582; ported from NFL_analytics#455)
#
# The stash step of the checkout guard in schedule_daily.bat and
# tools/schedule_slot_c.bat. It wraps `git stash push -u` so that a failed stash
# never loses untracked files and the log never calls a tree "untouched" when
# git has already changed it.
#
# The failure it covers (seen in the NFL repo on 2026-12-20): `git stash push -u`
# saves the stash, then removes the untracked files and folders, then resets the
# tracked ones. When git cannot remove an untracked folder (there: an empty
# folder with the Windows ReadOnly attribute) it stops with exit 1 AFTER it has
# deleted untracked files and BEFORE it has reset the tracked ones. The files are
# then only in the stash's untracked parent, <stash>^3.
#
# This script:
#   1. Before stashing, on Windows, clears the ReadOnly attribute on the
#      untracked folders git is about to remove anyway (`git ls-files --others
#      --exclude-standard --directory`) and on the folders inside them. Folders
#      that resolve outside the repo (a junction) are skipped, and only folders
#      that really were read-only are reported. Nothing is deleted here.
#   2. Lists the untracked files, then runs `git stash push -u -m <message>`
#      with a short ASCII tag added to the message. The stash list is shared by
#      every worktree of the repo, and the tag is how this run knows its own
#      entry, whatever code page %DATE% came through.
#   3. If the stash fails but this run's entry exists (a partial stash), puts
#      back, in the working tree only, every file of <stash>^3 that is now
#      missing. It never drops, pops or applies the stash, and it never
#      overwrites a file that is still on disk.
#   4. If a new entry exists but cannot be confirmed as this run's, it restores
#      nothing after a failure: worktrees write the same output file names, so a matching name
#      does not prove matching content. It names the entry, the files that are
#      missing and the command that puts them back.
#
# After a partial stash it exits 1 even when everything was put back. That is
# intended: the tree is still dirty and its contents are also in the stash, so a
# person should look before the next run.
#
# Every line is printed as soon as it is known, so a crash after the stash still
# leaves the stash SHA and git's own output in the log.
#
# Line endings: a restored file is git's checkout of the stashed blob, so it gets
# the usual conversion. With core.autocrlf=true (the Git for Windows default) an
# LF file comes back CRLF: same content, different bytes. Pathspecs are literal,
# so a name with [ ] * ? never matches a neighbouring file.
#
# Unlike the NFL copy there is no pathspec argument: no NBA entry point stashes
# only part of the tree.
#
# CLI:  Rscript --vanilla tools/guard_stash.R <message>
#   exit 0: stashed, or nothing to stash
#   exit 1: the stash failed, or this script did; the log lines say what is known.
#   exit 2: no message given.
# ==============================================================================

.gs_git <- function(repo, args, input = NULL) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(repo), args),
                                  stdout = TRUE, stderr = TRUE, input = input))
  rc <- attr(out, "status")
  list(rc = if (is.null(rc)) 0L else as.integer(rc), out = out)
}

#' The newest stash entry's commit, or NA when there is none.
gs_top_stash <- function(repo) {
  r <- .gs_git(repo, c("rev-parse", "-q", "--verify", "refs/stash"))
  if (r$rc != 0L || !length(r$out)) NA_character_ else r$out[[1]]
}

#' Entries of the stash list newer than `prev`: list(sha, line), newest first,
#' or NULL when git cannot list them. Bytes only: a message can hold characters
#' that are not valid in this session's encoding.
gs_new_stashes <- function(repo, prev) {
  r <- .gs_git(repo, c("stash", "list", shQuote("--format=%H %gs")))
  if (r$rc != 0L || !length(r$out)) return(NULL)
  sha <- substr(iconv(r$out, "", "ASCII", sub = "?"), 1L, regexpr(" ", r$out, fixed = TRUE, useBytes = TRUE) - 1L)
  at <- if (is.na(prev)) NA_integer_ else match(prev, sha)
  n <- if (is.na(at)) length(sha) else at - 1L
  list(sha = sha[seq_len(n)], line = r$out[seq_len(n)])
}

#' The stash entry whose message carries this run's `tag`, or NA. Two separate
#' reads: the stash list, then the newest entry's own commit message.
gs_own_stash <- function(repo, prev, tag) {
  new <- gs_new_stashes(repo, prev)
  hit <- which(grepl(tag, new$line, fixed = TRUE, useBytes = TRUE))
  if (length(hit)) return(new$sha[[hit[[1]]]])
  top <- gs_top_stash(repo)
  if (is.na(top) || identical(top, prev)) return(NA_character_)
  m <- .gs_git(repo, c("show", "-s", "--format=%B", top))
  if (m$rc == 0L && any(grepl(tag, m$out, fixed = TRUE, useBytes = TRUE))) top else NA_character_
}

#' Short ASCII tag, unique to this run.
gs_run_tag <- function() sprintf("[guard-%d-%s]", Sys.getpid(), format(Sys.time(), "%Y%m%d%H%M%S", tz = "UTC"))

#' Run a git command that prints NUL-separated names (-z: never quoted, so any
#' file name comes back as is). character(0) when it prints nothing, NULL when it fails.
.gs_git_nul <- function(repo, args) {
  tmp <- tempfile("gs_nul_"); on.exit(unlink(tmp), add = TRUE)
  rc <- suppressWarnings(system2("git", c("-C", shQuote(repo), args), stdout = tmp, stderr = FALSE))
  if (!identical(as.integer(rc), 0L) || !file.exists(tmp)) return(NULL)
  if (!file.info(tmp)$size) return(character(0))
  raw <- readBin(tmp, "raw", file.info(tmp)$size)
  parts <- split(raw, cumsum(raw == as.raw(0L)))
  out <- vapply(parts, function(x) rawToChar(x[x != as.raw(0L)]), character(1))
  out <- out[nzchar(out)]
  Encoding(out) <- "UTF-8"
  unname(out)
}

#' Untracked, not-ignored folders git would remove whole (the `--directory` form).
gs_untracked_dirs <- function(repo) {
  out <- .gs_git_nul(repo, c("ls-files", "-z", "--others", "--exclude-standard", "--directory"))
  sub("/$", "", out[grepl("/$", out)])
}

#' Untracked, not-ignored files on disk now, or NULL when git cannot list them.
gs_untracked_files <- function(repo) {
  out <- .gs_git_nul(repo, c("ls-files", "-z", "--others", "--exclude-standard"))
  if (is.null(out)) NULL else out[file.exists(file.path(repo, out))]
}

#' Does this line of `attrib` output carry the ReadOnly flag? The flags are the
#' capitals before the path, which starts with "X:\\" or "\\\\server". NA for any
#' other text, such as an error message.
gs_attrib_readonly <- function(line) {
  if (!grepl("^[A-Z ]*([A-Za-z]:)?\\\\", line, perl = TRUE, useBytes = TRUE)) return(NA)
  flags <- sub("([A-Za-z]:)?\\\\.*$", "", line, perl = TRUE, useBytes = TRUE)
  grepl("R", flags, fixed = TRUE, useBytes = TRUE)
}

gs_is_readonly <- function(path) {
  out <- suppressWarnings(system2("attrib", shQuote(path), stdout = TRUE, stderr = TRUE))
  if (!length(out)) NA else gs_attrib_readonly(out[[1]])
}

#' `top` and every real folder under it, resolved. Links and junctions are never
#' entered, so one that points back at a parent cannot loop; they come back in
#' `links`, resolved. A folder is a link when it does not resolve to its own
#' name inside its resolved parent.
gs_real_dirs <- function(top) {
  norm <- function(p) normalizePath(p, winslash = "\\", mustWork = FALSE)
  is_link <- function(real, parent, name)
    tolower(gsub("\\", "/", real, fixed = TRUE)) != tolower(gsub("\\", "/", file.path(parent, name), fixed = TRUE))
  dirs <- links <- character(0)
  todo <- top
  while (length(todo)) {
    path <- todo[[1]]; todo <- todo[-1]
    real <- norm(path)
    if (is_link(real, norm(dirname(path)), basename(path))) { links[[path]] <- real; next }
    dirs <- c(dirs, real)
    todo <- c(todo, list.dirs(real, full.names = TRUE, recursive = FALSE))
  }
  list(dirs = dirs, links = links)
}

#' Clear the Windows ReadOnly attribute on the given folders and the folders
#' inside them. Junctions and links are never entered or changed. A no-op elsewhere.
#' Returns list(cleared, failed, skipped_outside): repo-relative or full paths
#' of folders that were read-only and are now writable, that were read-only and
#' still are, and links that resolve outside the repo.
gs_clear_readonly <- function(repo, dirs, is_windows = .Platform$OS.type == "windows") {
  res <- list(cleared = character(0), failed = character(0), skipped_outside = character(0))
  if (!is_windows || !length(dirs)) return(res)
  root <- tolower(normalizePath(repo, winslash = "\\", mustWork = TRUE))
  inside <- function(p) { p <- tolower(p); p == root || startsWith(p, paste0(root, "\\")) }
  for (d in dirs) {
    top <- file.path(repo, d)
    if (!dir.exists(top)) next
    found <- gs_real_dirs(top)
    res$skipped_outside <- c(res$skipped_outside, names(found$links)[!vapply(found$links, inside, logical(1))])
    # inside() again: `top` can itself lie under a link that leaves the repo.
    for (s in found$dirs[vapply(found$dirs, inside, logical(1))]) {
      if (!isTRUE(gs_is_readonly(s))) next
      suppressWarnings(system2("attrib", c("-R", shQuote(s)), stdout = FALSE, stderr = FALSE))
      rel <- gsub("\\\\", "/", substring(s, nchar(root) + 2L))
      if (isTRUE(gs_is_readonly(s))) res$failed <- c(res$failed, rel)
      else res$cleared <- c(res$cleared, rel)
    }
  }
  res
}

#' TRUE when tracked files differ from HEAD (staged or not).
gs_tracked_dirty <- function(repo) {
  .gs_git(repo, c("diff", "--quiet", "HEAD", "--"))$rc != 0L
}

#' Does the stash hold tracked changes (in the working tree or the index)?
#' NA when git cannot say.
gs_stash_has_tracked <- function(repo, stash) {
  rc <- vapply(c(stash, paste0(stash, "^2")), function(x)
    .gs_git(repo, c("diff", "--quiet", paste0(stash, "^1"), x, "--"))$rc, integer(1))
  if (any(rc == 1L)) TRUE else if (all(rc == 0L)) FALSE else NA
}

#' Files in the stash's untracked parent (<stash>^3); empty when it has none.
gs_stash_untracked_files <- function(repo, stash) {
  u <- .gs_git(repo, c("rev-parse", "-q", "--verify", paste0(stash, "^3")))
  if (u$rc != 0L || !length(u$out)) return(list(commit = NA_character_, files = character(0)))
  list(commit = u$out[[1]], files = .gs_git_nul(repo, c("ls-tree", "-r", "-z", "--name-only", u$out[[1]])))
}

#' Put back, in the working tree only, the untracked files of a partial stash
#' that are no longer on disk. Returns list(listed, removed, restored,
#' still_missing, restore_rc, restore_out); listed is NULL when git cannot list them.
gs_restore_untracked <- function(repo, stash) {
  su <- gs_stash_untracked_files(repo, stash)
  missing <- as.character(su$files[!file.exists(file.path(repo, su$files))])
  if (!length(missing)) return(list(listed = su$files, removed = character(0), restored = character(0), still_missing = character(0), restore_rc = NA_integer_, restore_out = character(0)))
  spec <- tempfile("gs_spec_")
  on.exit(unlink(spec), add = TRUE)
  con <- file(spec, "wb")
  for (p in missing) { writeBin(charToRaw(p), con); writeBin(as.raw(0L), con) }
  close(con)
  # --literal-pathspecs: a missing "a[1].json" must not match an existing "a1.json".
  r <- .gs_git(repo, c("--literal-pathspecs", "restore", paste0("--source=", su$commit), "--worktree",
                       paste0("--pathspec-from-file=", shQuote(spec)), "--pathspec-file-nul"))
  still <- missing[!file.exists(file.path(repo, missing))]
  list(listed = su$files, removed = missing, restored = setdiff(missing, still), still_missing = still,
       restore_rc = r$rc, restore_out = r$out)
}

#' Run the guarded stash. Returns list(ok, status, stash, lines). With
#' emit = TRUE every line is also printed, and flushed, as soon as it is known.
#' status: "stashed" | "nothing" | "failed" | "partial" | "unconfirmed"
guard_stash <- function(repo, message, is_windows = .Platform$OS.type == "windows", emit = FALSE) {
  lines <- character(0)
  say <- function(...) {
    l <- sprintf(...)
    lines <<- c(lines, l)
    if (emit) { cat(l, sep = "\n"); flush(stdout()) }
  }
  result <- function(ok, status, stash = NA_character_, ...)
    list(ok = ok, status = status, stash = stash, lines = lines, ...)
  prev <- gs_top_stash(repo)
  tag <- gs_run_tag()

  ro <- gs_clear_readonly(repo, gs_untracked_dirs(repo), is_windows = is_windows)
  if (length(ro$cleared))
    say("[GUARD] Cleared the ReadOnly attribute on %d read-only folder(s) inside untracked folders the stash removes: %s",
        length(ro$cleared), paste(ro$cleared, collapse = ", "))
  if (length(ro$failed))
    say("[WARN] Could not clear the ReadOnly attribute on %d folder(s): %s",
        length(ro$failed), paste(ro$failed, collapse = ", "))
  if (length(ro$skipped_outside))
    say("[WARN] Left alone %d folder(s) that resolve outside the repo (junction or link): %s",
        length(ro$skipped_outside), paste(ro$skipped_outside, collapse = ", "))

  before <- gs_untracked_files(repo)
  gone <- function() before[!file.exists(file.path(repo, before))]
  say("[GUARD] Running git stash push -u, tagged %s (newest stash before: %s).", tag, if (is.na(prev)) "none" else prev)
  r <- .gs_git(repo, c("stash", "push", "-u", "-m", shQuote(paste(message, tag))))
  for (l in r$out) say("%s", l)
  own <- gs_own_stash(repo, prev, tag)
  top <- gs_top_stash(repo)
  moved <- !identical(top, prev)

  if (r$rc == 0L && !is.na(own)) {
    say("[GUARD] Stashed as %s; recoverable with \"git stash apply %s\".", own, own)
    return(result(TRUE, "stashed", own))
  }
  if (is.na(own)) {
    missing <- gone()
    if (!moved && !is.null(before) && !length(missing)) {
      if (r$rc == 0L) {
        say("[GUARD] git stash reported nothing to stash.")
        return(result(TRUE, "nothing"))
      }
      say("[ERROR] Checkout guard: git stash -u FAILED with exit code %d - refusing to run. No stash entry was created and every untracked file is still on disk; the stash did not change the working tree.", r$rc)
      return(result(FALSE, "failed"))
    }
    if (r$rc == 0L && moved) {
      # git finished: the work is saved and both wrappers re-check that the tree is clean.
      say("[WARN] git stash succeeded, but its entry could not be confirmed as this run's. Newest stash now: %s; check it with \"git stash show --include-untracked %s\".", top, top)
      return(result(TRUE, "unconfirmed"))
    }
    say("[ERROR] Checkout guard: git stash -u ended with exit code %d, but no stash entry could be confirmed as this run's - refusing to run.", r$rc)
    sha <- character(0)
    if (moved) {
      sha <- gs_new_stashes(repo, prev)$sha
      if (!length(sha) && !is.na(top)) sha <- top
      say("[ERROR]   new stash entry, not confirmed: %s", if (length(sha)) sha else "none readable")
    }
    if (is.null(before)) say("[ERROR]   git could not list the untracked files before the stash, so missing files are unknown.")
    if (length(missing)) {
      say("[ERROR]   %d untracked file(s) are gone from the working tree and were not restored: stash not confirmed as this run's.", length(missing))
      for (p in missing) say("[ERROR]   missing: %s", p)
      if (length(sha))   # one line per entry: any of them can hold the files
        say("[ERROR]   If \"git show --stat %s^3\" lists them, \"git restore --source=%s^3 --worktree -- <file>\" puts one back.", sha, sha)
    }
    return(result(FALSE, "unconfirmed"))
  }

  say("[ERROR] Checkout guard: git stash -u FAILED with exit code %d AFTER saving stash %s (previous newest: %s) - refusing to run. The stash is kept (not dropped, popped or applied).",
      r$rc, own, if (is.na(prev)) "none" else prev)
  res <- gs_restore_untracked(repo, own)
  not_saved <- setdiff(gone(), res$listed)   # missing, but the stash does not hold them
  if (is.null(res$listed))
    say("[ERROR] git could not list the untracked files saved in %s, so none were put back.", own)
  if (!length(res$removed)) {
    if (!is.null(res$listed)) say("[GUARD] No untracked file saved in the stash is missing from the working tree; nothing to put back.")
  } else {
    say("[ERROR] Checkout guard: the tree was NOT untouched: git had removed %d untracked file(s) before failing; %d put back from the stash's untracked parent; %d still missing.",
        length(res$removed), length(res$restored), length(res$still_missing))
  }
  if (!is.na(res$restore_rc)) say("[%s]   git restore exit code %d", if (res$restore_rc == 0L) "GUARD" else "ERROR", res$restore_rc)
  for (l in res$restore_out) say("[%s]   git restore: %s", if (res$restore_rc == 0L) "GUARD" else "ERROR", l)
  for (p in res$restored) say("[GUARD]   put back: %s", p)
  for (p in res$still_missing) say("[ERROR]   still missing (look in %s^3): %s", own, p)
  for (p in not_saved)
    say(if (is.null(res$listed)) "[ERROR]   missing, and git could not say whether %s^3 holds it: %s"
        else "[ERROR]   missing, and NOT saved in %s^3: %s", own, p)

  has <- gs_stash_has_tracked(repo, own)
  if (is.na(has))
    say("[WARN] git could not say whether %s holds changes to tracked files; check \"git stash show %s\".", own, own)
  else if (!has)
    say("[GUARD] No changes to tracked files were stashed; only untracked files were involved.")
  else if (gs_tracked_dirty(repo))
    say("[GUARD] Tracked files still differ from HEAD in the working tree; the stashed copy of tracked changes is in %s.", own)
  else
    say("[ERROR] Tracked files now match HEAD in the working tree (git got as far as its reset step); the tracked changes are only in stash %s - recover with \"git stash apply %s\"; that command puts the tracked changes back and then stops with \"already exists, no checkout\" / \"could not restore untracked files from stash\" (exit 1) because the untracked files are already back - expected, nothing is overwritten.", own, own)
  result(FALSE, "partial", own, restore = c(res, list(not_saved = not_saved)))
}

#' The command line: returns the exit code. An R error is logged, never silent.
gs_main <- function(args, repo = getwd()) {
  if (length(args) < 1L) {
    cat("[ERROR] usage: Rscript tools/guard_stash.R <message>\n")
    return(2L)
  }
  tryCatch(if (isTRUE(guard_stash(repo, args[[1]], emit = TRUE)$ok)) 0L else 1L, error = function(e) {
    cat(sprintf("[ERROR] Checkout guard: guard_stash.R itself failed: %s. If a stash was saved, its files are in \"git stash list\"; check that untracked files are still on disk.\n",
                conditionMessage(e)))
    1L
  })
}

if (sys.nframe() == 0L) quit(status = gs_main(commandArgs(trailingOnly = TRUE)))
