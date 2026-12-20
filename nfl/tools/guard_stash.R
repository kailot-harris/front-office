# ==============================================================================
# tools/guard_stash.R  (NFL_analytics#454)
#
# The stash step of the checkout guard in schedule_daily.bat and
# schedule_publish.bat. It wraps `git stash push -u` so that a failed stash never
# loses untracked pipeline output and never reports a tree as "untouched" when
# git has already changed it.
#
# What went wrong on 2026-12-20: `git stash push -u` saves the stash, then
# removes the untracked files and folders, then resets the tracked ones. Two
# empty untracked folders had the Windows ReadOnly attribute. Git for Windows
# cannot remove a read-only folder ("failed to remove web/app/coaching/:
# Permission denied"), so it stopped with exit 1 AFTER it had deleted three
# untracked output files and BEFORE it reset the tracked ones. The old guard
# then logged "the dirty tree is untouched". The files were only in the stash's
# untracked parent, and the publish gate failed on the missing rusher file.
#
# This script:
#   1. Before stashing, on Windows, clears the ReadOnly attribute on the
#      untracked folders git is about to remove anyway (the folders listed by
#      `git ls-files --others --exclude-standard --directory`, limited to the
#      pathspec when one is given) and on the folders inside them. Only folders
#      that resolve inside the repo are touched (a junction pointing outside is
#      skipped), and only folders that really were read-only are reported.
#      Nothing is deleted here; it only lets git's own clean-up finish.
#   2. Runs `git stash push -u -m <message>` (optionally limited to a NUL-separated
#      pathspec file, as schedule_publish.bat does on main).
#   3. If the stash fails but a new stash entry was created (a partial stash),
#      it puts back, in the working tree only, every file of the stash's
#      untracked parent that is now missing, from that stash commit. It never
#      drops, pops or applies the stash. Then it reports what happened.
#
# Line endings: a restored file is git's checkout of the blob in <stash>^3, so
# it gets the same line-ending conversion as any checkout (core.autocrlf, which
# is true by default in Git for Windows). Its content matches what was stashed,
# but its line endings can differ from the bytes the pipeline wrote: with
# autocrlf=true an LF file comes back CRLF. Pathspecs are literal, so a name
# with [ ] * ? never matches a neighbouring file.
#
# CLI:  Rscript tools/guard_stash.R <message> [pathspec_nul_file]
#   exit 0: stashed, or nothing to stash
#   exit 1: the stash failed; the log lines say whether a partial stash exists,
#           how many untracked files git removed and how many were put back.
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

#' Untracked, not-ignored folders git would remove whole (the `--directory` form).
#' Read with -z (NUL-separated, never quoted), so any folder name comes back as is.
gs_untracked_dirs <- function(repo) {
  tmp <- tempfile("gs_ls_"); on.exit(unlink(tmp), add = TRUE)
  rc <- suppressWarnings(system2("git", c("-C", shQuote(repo), "ls-files", "-z", "--others",
                                          "--exclude-standard", "--directory"), stdout = tmp, stderr = FALSE))
  if (!identical(as.integer(rc), 0L) || !file.exists(tmp) || !file.info(tmp)$size) return(character(0))
  out <- gs_read_pathspec_file(tmp)
  sub("/$", "", out[grepl("/$", out)])
}

#' Keep only the folders a stash limited to `pathspecs` would remove: a folder
#' is kept when a pathspec names it, lies inside it, or contains it.
gs_dirs_in_pathspec <- function(dirs, pathspecs) {
  if (is.null(pathspecs)) return(dirs)
  p <- sub("/+$", "", gsub("\\\\", "/", pathspecs))
  dirs[vapply(dirs, function(d) any(p == d | startsWith(p, paste0(d, "/")) | startsWith(d, paste0(p, "/"))), logical(1))]
}

#' Read a NUL-separated pathspec file into a character vector.
gs_read_pathspec_file <- function(path) {
  raw <- readBin(path, "raw", file.info(path)$size)
  parts <- split(raw, cumsum(raw == as.raw(0L)))
  out <- vapply(parts, function(x) rawToChar(x[x != as.raw(0L)]), character(1))
  out <- out[nzchar(out)]
  Encoding(out) <- "UTF-8"
  unname(out)
}

#' Does Windows `attrib` report the ReadOnly flag on this path?
gs_is_readonly <- function(path) {
  out <- suppressWarnings(system2("attrib", shQuote(path), stdout = TRUE, stderr = TRUE))
  if (!length(out)) return(NA)
  flags <- sub("[A-Za-z]:\\\\.*$", "", out[[1]])
  grepl("R", flags, fixed = TRUE)
}

#' Clear the Windows ReadOnly attribute on the given folders and the folders
#' inside them, staying inside the repo (a junction or link that resolves
#' outside it is skipped, with everything under it). A no-op elsewhere.
#' Returns list(cleared, failed, skipped_outside): repo-relative or full paths
#' of folders that were read-only and are now writable, that were read-only and
#' still are, and that resolve outside the repo.
gs_clear_readonly <- function(repo, dirs, is_windows = .Platform$OS.type == "windows") {
  res <- list(cleared = character(0), failed = character(0), skipped_outside = character(0))
  if (!is_windows || !length(dirs)) return(res)
  root <- tolower(normalizePath(repo, winslash = "\\", mustWork = TRUE))
  inside <- function(p) { p <- tolower(p); p == root || startsWith(p, paste0(root, "\\")) }
  for (d in dirs) {
    top <- file.path(repo, d)
    if (!dir.exists(top)) next
    # list.dirs() follows junctions, so every candidate is resolved and checked.
    subs <- c(top, list.dirs(top, full.names = TRUE, recursive = TRUE)[-1])
    real <- normalizePath(subs, winslash = "\\", mustWork = FALSE)
    out_idx <- !vapply(real, inside, logical(1))
    res$skipped_outside <- c(res$skipped_outside, subs[out_idx])
    for (s in unique(real[!out_idx])) {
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

#' Files in the stash's untracked parent (<stash>^3); empty when it has none.
gs_stash_untracked_files <- function(repo, stash) {
  u <- .gs_git(repo, c("rev-parse", "-q", "--verify", paste0(stash, "^3")))
  if (u$rc != 0L || !length(u$out)) return(list(commit = NA_character_, files = character(0)))
  f <- .gs_git(repo, c("-c", "core.quotepath=off", "ls-tree", "-r", "--name-only", u$out[[1]]))
  list(commit = u$out[[1]], files = if (f$rc == 0L) f$out else character(0))
}

#' Put back, in the working tree only, the untracked files of a partial stash
#' that are no longer on disk. Returns list(removed, restored, still_missing).
gs_restore_untracked <- function(repo, stash) {
  su <- gs_stash_untracked_files(repo, stash)
  missing <- su$files[!file.exists(file.path(repo, su$files))]
  if (!length(missing)) return(list(removed = character(0), restored = character(0), still_missing = character(0), restore_rc = NA_integer_, restore_out = character(0)))
  spec <- tempfile("gs_spec_")
  on.exit(unlink(spec), add = TRUE)
  con <- file(spec, "wb")
  for (p in missing) { writeBin(charToRaw(p), con); writeBin(as.raw(0L), con) }
  close(con)
  # --literal-pathspecs: a missing "a[1].json" must not match an existing "a1.json".
  r <- .gs_git(repo, c("--literal-pathspecs", "restore", paste0("--source=", su$commit), "--worktree",
                       paste0("--pathspec-from-file=", spec), "--pathspec-file-nul"))
  still <- missing[!file.exists(file.path(repo, missing))]
  list(removed = missing, restored = setdiff(missing, still), still_missing = still,
       restore_rc = r$rc, restore_out = r$out)
}

#' Run the guarded stash. Returns list(ok, status, stash, lines).
#' status: "stashed" | "nothing" | "failed" | "partial"
guard_stash <- function(repo, message, pathspec_file = NULL,
                        is_windows = .Platform$OS.type == "windows") {
  lines <- character(0)
  say <- function(...) lines <<- c(lines, sprintf(...))
  prev <- gs_top_stash(repo)

  specs <- if (!is.null(pathspec_file) && nzchar(pathspec_file)) gs_read_pathspec_file(pathspec_file) else NULL
  ro <- gs_clear_readonly(repo, gs_dirs_in_pathspec(gs_untracked_dirs(repo), specs), is_windows = is_windows)
  if (length(ro$cleared))
    say("[GUARD] Cleared the ReadOnly attribute on %d read-only folder(s) inside untracked folders the stash removes: %s",
        length(ro$cleared), paste(ro$cleared, collapse = ", "))
  if (length(ro$failed))
    say("[WARN] Could not clear the ReadOnly attribute on %d folder(s): %s",
        length(ro$failed), paste(ro$failed, collapse = ", "))
  if (length(ro$skipped_outside))
    say("[WARN] Left alone %d folder(s) that resolve outside the repo (junction or link): %s",
        length(ro$skipped_outside), paste(ro$skipped_outside, collapse = ", "))

  args <- c("stash", "push", "-u", "-m", shQuote(message))
  if (!is.null(pathspec_file) && nzchar(pathspec_file))
    args <- c(args, paste0("--pathspec-from-file=", shQuote(pathspec_file)), "--pathspec-file-nul")
  r <- .gs_git(repo, args)
  for (l in r$out) say("%s", l)
  now <- gs_top_stash(repo)
  created <- !is.na(now) && !identical(now, prev)

  if (r$rc == 0L) {
    if (created) say("[GUARD] Stashed as %s (stash@{0}); recoverable with \"git stash apply %s\".", now, now)
    else say("[GUARD] git stash reported nothing to stash.")
    return(list(ok = TRUE, status = if (created) "stashed" else "nothing", stash = if (created) now else NA_character_, lines = lines))
  }

  if (!created) {
    say("[ERROR] Checkout guard: git stash -u FAILED with exit code %d and created no stash entry - refusing to run. The working tree was not changed by the stash.", r$rc)
    return(list(ok = FALSE, status = "failed", stash = NA_character_, lines = lines))
  }

  res <- gs_restore_untracked(repo, now)
  say("[ERROR] Checkout guard: git stash -u FAILED with exit code %d AFTER saving stash %s (stash@{0}, previous=%s) - refusing to run. The stash is kept (not dropped, popped or applied).",
      r$rc, now, if (is.na(prev)) "none" else prev)
  say("[ERROR] Checkout guard: the tree was NOT untouched: git had removed %d untracked file(s) before failing; %d put back from the stash's untracked parent; %d still missing.",
      length(res$removed), length(res$restored), length(res$still_missing))
  for (p in res$restored) say("[GUARD]   put back: %s", p)
  for (p in res$still_missing) say("[ERROR]   still missing (only in %s^3): %s", now, p)
  if (length(res$still_missing)) {
    say("[ERROR]   git restore exit code %d", res$restore_rc)
    for (l in res$restore_out) say("[ERROR]   git restore: %s", l)
  }
  if (gs_tracked_dirty(repo))
    say("[GUARD] Tracked files still differ from HEAD in the working tree; the stashed copy of tracked changes is in %s.", now)
  else
    say("[ERROR] Tracked files now match HEAD in the working tree (git got as far as its reset step); the tracked changes are only in stash %s - recover with \"git stash apply %s\"; that command puts the tracked changes back and then stops with \"already exists, no checkout\" / \"could not restore untracked files from stash\" (exit 1) because the untracked files are already back - expected, nothing is overwritten.", now, now)
  list(ok = FALSE, status = "partial", stash = now, lines = lines, restore = res)
}

if (sys.nframe() == 0L) {
  a <- commandArgs(trailingOnly = TRUE)
  if (length(a) < 1L) {
    cat("usage: Rscript tools/guard_stash.R <message> [pathspec_nul_file]\n")
    quit(status = 2L)
  }
  res <- guard_stash(getwd(), a[[1]], if (length(a) >= 2L) a[[2]] else NULL)
  cat(res$lines, sep = "\n")
  quit(status = if (isTRUE(res$ok)) 0L else 1L)
}
