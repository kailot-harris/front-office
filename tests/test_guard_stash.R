# tests/test_guard_stash.R  (NBA_analytics#582; ported from NFL_analytics#455)
# Offline tests for tools/guard_stash.R, the stash step of the checkout guard in
# schedule_daily.bat and tools/schedule_slot_c.bat. Each test uses a throwaway git
# repo; no network, no pipeline cache.
#
# The failure seen in the NFL repo on 2026-12-20 is reproduced by making git unable to remove an
# untracked folder after it has deleted the files inside it: on Windows with the
# ReadOnly attribute (as in the incident), elsewhere by making the folder's
# parent read-only (rmdir then fails with "Permission denied").
failures <- 0L
skips <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
skip <- function(label, why) { cat(sprintf("[SKIP] %s (%s)\n", label, why)); skips <<- skips + 1L }

root <- normalizePath(getwd(), winslash = "/")
source(file.path(root, "tools/guard_stash.R"))
is_win <- .Platform$OS.type == "windows"

# Every test repo path contains a space, like the real checkout ("NBA Analytics").
# autocrlf = NULL leaves the machine's own setting in force.
new_repo <- function(autocrlf = "false") {
  tmp <- tempfile("gs repo "); dir.create(tmp)
  g <- function(...) system2("git", c("-C", shQuote(tmp), ...), stdout = FALSE, stderr = FALSE)
  g("init", "-q"); g("config", "user.email", "t@example.com"); g("config", "user.name", "t")
  if (!is.null(autocrlf)) g("config", "core.autocrlf", autocrlf)
  dir.create(file.path(tmp, "web/public/data/players"), recursive = TRUE)
  dir.create(file.path(tmp, "web/app"), recursive = TRUE)
  writeLines('{"v":1}', file.path(tmp, "web/public/data/index.json"))
  writeLines("page", file.path(tmp, "web/app/page.tsx"))
  g("add", "-A"); g("commit", "-q", "-m", "init")
  tmp
}
porcelain <- function(repo) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(repo), "status", "--porcelain", "-uall"), stdout = TRUE, stderr = FALSE))
  out[nzchar(out)]
}
put <- function(path, text) writeBin(charToRaw(text), path)   # exact bytes, LF only
bytes <- function(path) readBin(path, "raw", file.info(path)$size)
gitq <- function(repo, ...) suppressWarnings(system2("git", c("-C", shQuote(repo), ...), stdout = TRUE, stderr = TRUE))
stash_count <- function(repo) {
  length(suppressWarnings(system2("git", c("-C", shQuote(repo), "stash", "list"), stdout = TRUE, stderr = FALSE)))
}
lock_dir <- function(path) {  # make git unable to remove `path`
  if (is_win) system2("attrib", c("+R", shQuote(normalizePath(path, winslash = "\\"))), stdout = FALSE)
  else Sys.chmod(dirname(path), "0555")
}
unlock_dir <- function(path) {
  if (is_win) system2("attrib", c("-R", shQuote(normalizePath(path, winslash = "\\"))), stdout = FALSE)
  else Sys.chmod(dirname(path), "0755")
}
cleanup <- function(repo) {
  for (d in list.dirs(repo, full.names = TRUE)) {
    if (is_win) system2("attrib", c("-R", shQuote(normalizePath(d, winslash = "\\"))), stdout = FALSE, stderr = FALSE)
    else Sys.chmod(d, "0755")
  }
  unlink(repo, recursive = TRUE, force = TRUE)
}

# --- 1. clean tree: nothing to stash -----------------------------------------
repo <- new_repo()
r <- guard_stash(repo, "test-auto-stash")
ok("GS-01 clean tree: ok, status 'nothing', no stash entry",
   isTRUE(r$ok) && identical(r$status, "nothing") && stash_count(repo) == 0L)
cleanup(repo)

# --- 2. ordinary dirty tree: stashed, tree clean ------------------------------
repo <- new_repo()
writeLines('{"v":2}', file.path(repo, "web/public/data/index.json"))
writeLines("{}", file.path(repo, "web/public/data/players/p1.json"))
r <- guard_stash(repo, "test-auto-stash")
ok("GS-02 dirty tree (tracked + untracked output): stashed, one entry, tree clean",
   isTRUE(r$ok) && identical(r$status, "stashed") && stash_count(repo) == 1L && !length(porcelain(repo)))
cleanup(repo)

# --- 3. the 2026-12-20 partial stash: untracked output is put back -----------
# A blocked publish left tracked and untracked output on main; an untracked
# folder git cannot remove makes `git stash push -u` fail after it saved the
# stash and deleted the untracked files.
repo <- new_repo()
writeLines('{"v":2}', file.path(repo, "web/public/data/index.json"))
dir.create(file.path(repo, "web/public/data/boxscores"))
put(file.path(repo, "web/public/data/boxscores/401811234.json"), '{"game":401811234}\n')
put(file.path(repo, "web/public/data/players/1628973.json"), '{"id":"1628973"}\n')
want <- c(bytes(file.path(repo, "web/public/data/boxscores/401811234.json")),
          bytes(file.path(repo, "web/public/data/players/1628973.json")))
before <- sort(porcelain(repo))
lock_dir(file.path(repo, "web/public/data/boxscores"))
# is_windows = FALSE: do not clear the attribute first, so git fails as it did on 2026-12-20.
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
unlock_dir(file.path(repo, "web/public/data/boxscores"))
got <- c(bytes(file.path(repo, "web/public/data/boxscores/401811234.json")),
         bytes(file.path(repo, "web/public/data/players/1628973.json")))
ok("GS-03 partial stash: not ok, status 'partial', stash entry kept",
   !isTRUE(r$ok) && identical(r$status, "partial") && stash_count(repo) == 1L)
ok("GS-04 partial stash, core.autocrlf=false: every untracked file git removed is back with identical bytes",
   identical(got, want) && length(r$restore$removed) >= 1L && !length(r$restore$still_missing))
ok("GS-05 partial stash: the working tree is exactly as before the stash (nothing staged)",
   identical(sort(porcelain(repo)), before))
ok("GS-06 partial stash: the log never calls the tree untouched, and says what was put back",
   !any(grepl("is untouched", r$lines)) && any(grepl("NOT untouched", r$lines)) &&
     any(grepl("put back", r$lines)) &&
     any(grepl("Tracked files still differ from HEAD", r$lines)) &&
     !any(grepl("only in stash|No changes to tracked files", r$lines)))
ok("GS-27 a restore that worked still logs git restore's exit code",
   any(grepl("[GUARD]   git restore exit code 0", r$lines, fixed = TRUE)))
cleanup(repo)

# --- 4. prevention: a read-only empty untracked folder no longer blocks ------
if (is_win) {
  repo <- new_repo()
  writeLines('{"v":2}', file.path(repo, "web/public/data/index.json"))
  writeLines("{}", file.path(repo, "web/public/data/players/p1.json"))
  dir.create(file.path(repo, "web/app/coaching"))
  lock_dir(file.path(repo, "web/app/coaching"))
  r <- guard_stash(repo, "test-auto-stash")
  ok("GS-07 read-only empty untracked folder: stash completes, tree clean, so the next compute can start",
     isTRUE(r$ok) && identical(r$status, "stashed") && !length(porcelain(repo)) &&
       any(grepl("Cleared the ReadOnly attribute on 1 read-only folder.*web/app/coaching$", r$lines)))
  cleanup(repo)
} else {
  skip("GS-07 read-only empty untracked folder", "the ReadOnly attribute exists only on Windows")
}

# --- 6. CLI exit codes --------------------------------------------------------
repo <- new_repo()
rs <- file.path(R.home("bin"), "Rscript")
old <- setwd(repo)
rc0 <- system2(rs, c(shQuote(file.path(root, "tools/guard_stash.R")), "test-auto-stash"), stdout = FALSE, stderr = FALSE)
writeLines('{"v":2}', file.path(repo, "web/public/data/index.json"))
dir.create(file.path(repo, "web/public/data/boxscores"))
writeLines("{}", file.path(repo, "web/public/data/boxscores/1.json"))
lock_dir(file.path(repo, "web/public/data/boxscores"))
# On Windows the CLI clears ReadOnly itself, so it succeeds; elsewhere the parent lock makes it fail.
rc1 <- system2(rs, c(shQuote(file.path(root, "tools/guard_stash.R")), "test-auto-stash"), stdout = FALSE, stderr = FALSE)
setwd(old)
if (dir.exists(file.path(repo, "web/public/data/boxscores"))) unlock_dir(file.path(repo, "web/public/data/boxscores"))
ok("GS-09 CLI: exit 0 on a clean tree", rc0 == 0L)
if (is_win) {
  ok("GS-10 CLI: exit 0 when the read-only folder is cleared first", rc1 == 0L)
} else {
  ok("GS-10 CLI: exit 1 on a partial stash, and the untracked file is back",
        rc1 == 1L && file.exists(file.path(repo, "web/public/data/boxscores/1.json")))
}
cleanup(repo)

# A file this process holds open makes git's own delete fail on Windows, so the
# CLI's exit 1 is tested there too. Elsewhere GS-10 already covers it.
if (is_win) {
  repo <- new_repo()
  put(file.path(repo, "web/app/a_first.txt"), "first\n"); put(file.path(repo, "web/app/z_open.txt"), "open\n")
  held <- file(file.path(repo, "web/app/z_open.txt"), "rb")
  env <- Sys.getenv("GIT_ASK_YESNO", NA); Sys.setenv(GIT_ASK_YESNO = "false")   # no "try again?" prompt
  old <- setwd(repo)
  out <- suppressWarnings(system2(rs, c("--vanilla", shQuote(file.path(root, "tools/guard_stash.R")), "test-auto-stash"),
                                  stdout = TRUE, stderr = TRUE))
  setwd(old); close(held)
  if (is.na(env)) Sys.unsetenv("GIT_ASK_YESNO") else Sys.setenv(GIT_ASK_YESNO = env)
  ok("GS-28 CLI on Windows, file held open: exit 1, the deleted file is back, stash kept",
     identical(attr(out, "status"), 1L) && any(grepl("put back: web/app/a_first.txt", out, fixed = TRUE)) &&
       identical(bytes(file.path(repo, "web/app/a_first.txt")), charToRaw("first\n")) && stash_count(repo) == 1L)
  cleanup(repo)
} else {
  skip("GS-28 CLI with a file held open", "an open file can be deleted outside Windows")
}

# --- 7. line endings under core.autocrlf=true (Git for Windows' default) -------
# A restored file is git's checkout of the stashed blob, so it gets checkout
# line-ending conversion. This records what happens instead of hiding it.
repo <- new_repo(autocrlf = "true")
dir.create(file.path(repo, "web/public/data/boxscores"))
put(file.path(repo, "web/public/data/boxscores/1.json"), '{"a":1}\n')
lf <- bytes(file.path(repo, "web/public/data/boxscores/1.json"))
lock_dir(file.path(repo, "web/public/data/boxscores"))
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
unlock_dir(file.path(repo, "web/public/data/boxscores"))
got <- bytes(file.path(repo, "web/public/data/boxscores/1.json"))
strip_cr <- function(b) b[b != as.raw(13L)]
ok("GS-11 autocrlf=true: the file is back with the same content apart from line endings",
   identical(r$status, "partial") && identical(strip_cr(got), lf))
if (is_win) {
  ok("GS-12 autocrlf=true on Windows: an LF file comes back CRLF (documented; bytes differ)",
     identical(got, charToRaw('{"a":1}\r\n')))
} else {
  skip("GS-12 autocrlf=true CRLF conversion", "core.autocrlf=true converts to CRLF only on Windows")
}
cleanup(repo)

# --- 8. literal pathspecs: a bracket name never matches a neighbour ----------
# As a glob, "web/app/teams/[team]/a[1].json" matches "web/app/teams/t/a1.json"
# ([team] matches one of t,e,a,m; [1] matches "1"). Without --literal-pathspecs
# the restore would overwrite that neighbour's newer local content.
repo <- new_repo()
d <- file.path(repo, "web/app/teams/[team]"); dir.create(d, recursive = TRUE)
dt <- file.path(repo, "web/app/teams/t"); dir.create(dt, recursive = TRUE)
put(file.path(d, "a[1].json"), "stashed-bracket\n")
put(file.path(d, "a1.json"), "stashed-plain\n")
put(file.path(dt, "a1.json"), "stashed-t\n")
invisible(gitq(repo, "stash", "push", "-u", "-m", "test-literal"))
st <- gs_top_stash(repo)
dir.create(d, recursive = TRUE, showWarnings = FALSE); dir.create(dt, recursive = TRUE, showWarnings = FALSE)
put(file.path(d, "a1.json"), "local-plain\n")         # existing, not missing
put(file.path(dt, "a1.json"), "local-t\n")            # existing, not missing, glob-matching neighbour
res <- gs_restore_untracked(repo, st)
ok("GS-13 bracket names: missing a[1].json is put back from the stash",
   identical(res$restored, "web/app/teams/[team]/a[1].json") &&
     identical(bytes(file.path(d, "a[1].json")), charToRaw("stashed-bracket\n")))
ok("GS-14 bracket names: neighbours a glob would match (teams/t/a1.json) and [team]/a1.json are not touched",
   identical(bytes(file.path(dt, "a1.json")), charToRaw("local-t\n")) &&
     identical(bytes(file.path(d, "a1.json")), charToRaw("local-plain\n")))
cleanup(repo)

# --- 8c. untracked folder names are read as is (-z, no quoting) -----------
repo <- new_repo()
odd <- enc2utf8("web/app/caf\u00e9 \u00fcber dir")
dir.create(file.path(repo, odd)); put(file.path(repo, odd, "f.txt"), "f\n")
got <- gs_untracked_dirs(repo); Encoding(got) <- "UTF-8"
ok("GS-21 gs_untracked_dirs: a non-ASCII folder name with spaces is listed unescaped",
   odd %in% got)
cleanup(repo)

# --- 9. the still-missing branch: restore fails, and says why ----------------
# git restore cannot be made to fail portably from a real tree here (it replaces
# a blocking file with the folder), so the restore call itself is simulated:
# .gs_git returns exit 128 with an error line for "restore" and runs git for
# everything else.
repo <- new_repo()
dir.create(file.path(repo, "web/public/data/boxscores"))
put(file.path(repo, "web/public/data/boxscores/9.json"), "x\n")
invisible(gitq(repo, "stash", "push", "-u", "-m", "test-still-missing"))
st <- gs_top_stash(repo)
real_gs_git <- .gs_git
.gs_git <- function(repo, args, input = NULL) {
  if ("restore" %in% args) return(list(rc = 128L, out = "fatal: simulated restore failure"))
  real_gs_git(repo, args, input)
}
res <- gs_restore_untracked(repo, st)
.gs_git <- real_gs_git
ok("GS-15 still missing (simulated restore failure): reported as still missing, with exit code and output",
   identical(res$still_missing, "web/public/data/boxscores/9.json") && identical(res$restore_rc, 128L) &&
     identical(res$restore_out, "fatal: simulated restore failure"))
cleanup(repo)

# --- 10. a partial stash with an earlier stash already present ---------------
repo <- new_repo()
put(file.path(repo, "web/app/page.tsx"), "older work\n")
invisible(gitq(repo, "stash", "push", "-u", "-m", "earlier"))
older <- gs_top_stash(repo)
put(file.path(repo, "web/public/data/index.json"), '{"v":2}\n')
dir.create(file.path(repo, "web/public/data/boxscores"))
put(file.path(repo, "web/public/data/boxscores/2.json"), "two\n")
lock_dir(file.path(repo, "web/public/data/boxscores"))
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
unlock_dir(file.path(repo, "web/public/data/boxscores"))
ok("GS-16 earlier stash present: restores from the NEW stash, keeps both, logs the previous SHA",
   identical(r$status, "partial") && !identical(r$stash, older) && stash_count(repo) == 2L &&
     identical(bytes(file.path(repo, "web/public/data/boxscores/2.json")), charToRaw("two\n")) &&
     any(grepl(older, r$lines, fixed = TRUE)))
cleanup(repo)

# --- 11. another session's stash is never mistaken for ours -----------------
# The stash list is shared by all worktrees. If our stash fails without saving
# and another worktree pushed meanwhile, its files must not be put into this tree.
repo <- new_repo()
other <- tempfile("gs other wt ")
invisible(gitq(repo, "worktree", "add", "-q", "-b", "other", shQuote(other)))
put(file.path(other, "web/app/theirs.txt"), "theirs\n")
put(file.path(repo, "web/app/ours.txt"), "ours\n")
real_gs_git <- .gs_git
.gs_git <- function(repo, args, input = NULL) {
  if ("push" %in% args) {   # someone else's push lands, ours fails without saving
    real_gs_git(other, c("stash", "push", "-u", "-m", "someone-else"))
    return(list(rc = 1L, out = "fatal: simulated stash failure"))
  }
  real_gs_git(repo, args, input)
}
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
.gs_git <- real_gs_git
ok("GS-22 another worktree's new stash (our failure simulated): named as not confirmed, its file is not put into this tree",
   identical(r$status, "unconfirmed") && !isTRUE(r$ok) && stash_count(repo) == 1L &&
     !file.exists(file.path(repo, "web/app/theirs.txt")) && file.exists(file.path(repo, "web/app/ours.txt")) &&
     any(grepl(paste("not confirmed:", gs_top_stash(repo)), r$lines, fixed = TRUE)) && !any(grepl("are gone", r$lines)))
invisible(gitq(repo, "worktree", "remove", "--force", shQuote(other)))
cleanup(repo)

# --- 11b. the message the wrappers pass: spaces, slashes, a padded hour --------
repo <- new_repo()
put(file.path(repo, "web/app/x.txt"), "x\n")
r <- guard_stash(repo, "schedule_daily.bat auto-stash Sun 12/20/2026  9:00:02.71")
ok("GS-23 wrapper message with a double space: our stash is recognised",
   isTRUE(r$ok) && identical(r$status, "stashed") && identical(r$stash, gs_top_stash(repo)))
cleanup(repo)
repo <- new_repo()
put(file.path(repo, "web/app/x.txt"), "x\n")
# The same message with bytes that are not valid UTF-8, as a wrong code page gives.
.gs_git <- function(repo, args, input = NULL) {
  r <- real_gs_git(repo, args, input)
  if (any(c("list", "show") %in% args)) r$out <- vapply(r$out, function(l) { b <- charToRaw(l); b[b == charToRaw("Z")] <- as.raw(0xE9); rawToChar(b) }, "")
  r
}
r <- guard_stash(repo, "schedule_daily.bat auto-stash 20 dZc. 2026")
.gs_git <- real_gs_git
ok("GS-29 a message that comes back in another code page: our stash is still recognised by its tag",
   isTRUE(r$ok) && identical(r$status, "stashed") && identical(r$stash, gs_top_stash(repo)))
cleanup(repo)

# --- 11c. a partial stash that removed no file says so ------------------------
repo <- new_repo()
put(file.path(repo, "web/public/data/index.json"), '{"v":2}\n')
.gs_git <- function(repo, args, input = NULL) {
  if ("push" %in% args) {   # the stash is saved, then git fails before removing anything
    sha <- real_gs_git(repo, c("stash", "create"))$out[[1]]
    real_gs_git(repo, c("stash", "store", "-m", args[[length(args)]], sha))
    return(list(rc = 1L, out = "fatal: simulated failure after saving"))
  }
  real_gs_git(repo, args, input)
}
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
.gs_git <- real_gs_git
ok("GS-24 partial stash with no file removed (simulated): the log does not claim git removed files",
   identical(r$status, "partial") && !any(grepl("NOT untouched", r$lines)) &&
     any(grepl("nothing to put back", r$lines)) && identical(porcelain(repo), " M web/public/data/index.json"))
cleanup(repo)

# --- 11e. untracked files only: no claim about tracked changes ----------------
partial_repo <- function() {   # one untracked file in a folder git cannot remove
  repo <- new_repo()
  dir.create(file.path(repo, "web/public/data/boxscores"))
  put(file.path(repo, "web/public/data/boxscores/7.json"), "seven\n")
  lock_dir(file.path(repo, "web/public/data/boxscores"))
  repo
}
f7 <- "web/public/data/boxscores/7.json"
repo <- partial_repo()
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
unlock_dir(file.path(repo, "web/public/data/boxscores"))
ok("GS-30 partial stash with untracked files only: says no tracked changes were stashed, and nothing else about them",
   identical(r$status, "partial") && file.exists(file.path(repo, f7)) &&
     sum(grepl("No changes to tracked files were stashed", r$lines)) == 1L &&
     !any(grepl("Tracked files (now|still)|only in stash", r$lines)))
cleanup(repo)

repo <- new_repo()
put(file.path(repo, "web/public/data/index.json"), '{"v":2}\n'); put(file.path(repo, "web/app/n.txt"), "n\n")
.gs_git <- function(repo, args, input = NULL) {   # git finishes its reset, then reports a failure
  r <- real_gs_git(repo, args, input)
  if ("push" %in% args) r$rc <- 1L
  r
}
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
.gs_git <- real_gs_git
ok("GS-31 partial stash after the reset (simulated): says the tracked changes are only in the stash",
   identical(r$status, "partial") && file.exists(file.path(repo, "web/app/n.txt")) &&
     any(grepl("the tracked changes are only in stash", r$lines)) &&
     !any(grepl("No changes to tracked files|Tracked files still differ", r$lines)))
cleanup(repo)

# --- 11f. the stash cannot be confirmed as ours --------------------------------
no_list <- function(also_show) function(repo, args, input = NULL) {
  if ("list" %in% args || (also_show && "show" %in% args)) return(list(rc = 0L, out = character(0)))
  real_gs_git(repo, args, input)
}
repo <- partial_repo()
.gs_git <- no_list(FALSE)
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
.gs_git <- real_gs_git
unlock_dir(file.path(repo, "web/public/data/boxscores"))
ok("GS-32 git stash list gives nothing (simulated), real partial stash: confirmed from the commit, file put back",
   identical(r$status, "partial") && identical(r$stash, gs_top_stash(repo)) && file.exists(file.path(repo, f7)))
cleanup(repo)

repo <- partial_repo()
.gs_git <- no_list(TRUE)
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
.gs_git <- real_gs_git
unlock_dir(file.path(repo, "web/public/data/boxscores"))
ok("GS-33 neither read confirms the stash: names the SHA and the missing file, restores nothing, never says unchanged",
   identical(r$status, "unconfirmed") && !isTRUE(r$ok) && !file.exists(file.path(repo, f7)) &&
     any(grepl(paste("not confirmed:", gs_top_stash(repo)), r$lines, fixed = TRUE)) &&
     any(grepl(paste("missing:", f7), r$lines, fixed = TRUE)) &&
     any(grepl("not restored: stash not confirmed as this run's", r$lines)) &&
     !any(grepl("did not change|not changed|No stash entry was created", r$lines)))
cleanup(repo)

repo <- new_repo()
put(file.path(repo, "web/app/x.txt"), "x\n")
.gs_git <- no_list(TRUE)
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
.gs_git <- real_gs_git
ok("GS-34 the same with a stash that worked: ok, the SHA is logged, never 'nothing to stash'",
   isTRUE(r$ok) && identical(r$status, "unconfirmed") && any(grepl(gs_top_stash(repo), r$lines, fixed = TRUE)) &&
     !any(grepl("nothing to stash", r$lines)))
cleanup(repo)

# Two entries land and neither can be confirmed: the hint names both.
repo <- new_repo()
put(file.path(repo, "web/app/x.txt"), "x\n")
.gs_git <- function(repo, args, input = NULL) {
  if ("push" %in% args) {
    real_gs_git(repo, c("stash", "push", "-u", "-m", "one")); put(file.path(repo, "web/app/y.txt"), "y\n")
    real_gs_git(repo, c("stash", "push", "-u", "-m", "two"))
    return(list(rc = 1L, out = "fatal: simulated"))
  }
  real_gs_git(repo, args, input)
}
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
.gs_git <- real_gs_git
shas <- gitq(repo, "stash", "list", "--format=%H")
ok("GS-42 two unconfirmed new stashes (simulated): the restore hint is given for each of them",
   identical(r$status, "unconfirmed") && length(shas) == 2L &&
     all(vapply(shas, function(s) any(grepl(paste0("git restore --source=", s, "^3"), r$lines, fixed = TRUE)), logical(1))))
cleanup(repo)

# A file that vanished for another reason is not blamed on our stash.
repo <- new_repo()
put(file.path(repo, "web/app/x.txt"), "x\n"); put(file.path(repo, "web/app/lost.txt"), "lost\n")
.gs_git <- function(repo, args, input = NULL) {
  if ("push" %in% args) unlink(file.path(repo, "web/app/lost.txt"))
  r <- real_gs_git(repo, args, input)
  if ("push" %in% args) r$rc <- 1L
  r
}
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
.gs_git <- real_gs_git
ok("GS-43 a missing file our stash does not hold (simulated) is reported as not saved, not as 'look in' the stash",
   identical(r$status, "partial") && file.exists(file.path(repo, "web/app/x.txt")) &&
     any(grepl("missing, and NOT saved in .*: web/app/lost.txt$", r$lines)) && !any(grepl("look in", r$lines)) &&
     any(grepl("removed 1 untracked file\\(s\\) before failing; 1 put back .*; 0 still missing", r$lines)))
cleanup(repo)

# git fails before saving anything, and the file vanishes for another reason.
repo <- new_repo()
put(file.path(repo, "web/app/x.txt"), "x\n")
.gs_git <- function(repo, args, input = NULL) {
  if ("push" %in% args) return(list(rc = 1L, out = "fatal: simulated failure before saving"))
  real_gs_git(repo, args, input)
}
r1 <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
.gs_git <- function(repo, args, input = NULL) {
  if ("push" %in% args) { unlink(file.path(repo, "web/app/x.txt")); return(list(rc = 1L, out = "fatal: simulated")) }
  real_gs_git(repo, args, input)
}
r2 <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
.gs_git <- real_gs_git
ok("GS-35 no new stash: 'did not change the working tree' only while every untracked file is still there",
   identical(r1$status, "failed") && any(grepl("did not change the working tree", r1$lines)) &&
     identical(r2$status, "unconfirmed") && !any(grepl("did not change", r2$lines)) &&
     any(grepl("missing: web/app/x.txt", r2$lines, fixed = TRUE)))
cleanup(repo)

# --- 11g. a crash after the stash leaves what was known in the log -------------
repo <- partial_repo()
real_restore <- gs_restore_untracked
gs_restore_untracked <- function(repo, stash) stop("simulated crash")
out <- capture.output(rc <- gs_main("test-auto-stash", repo = {
  real_clear <- gs_clear_readonly
  gs_clear_readonly <- function(...) list(cleared = character(0), failed = character(0), skipped_outside = character(0))
  repo
}))
gs_restore_untracked <- real_restore; gs_clear_readonly <- real_clear
unlock_dir(file.path(repo, "web/public/data/boxscores"))
ok("GS-36 crash after the stash (simulated): exit 1, the log has the stash SHA, git's output and the error",
   identical(rc, 1L) && any(grepl(paste("AFTER saving stash", gs_top_stash(repo)), out, fixed = TRUE)) &&
     any(grepl("Saved working directory", out)) && any(grepl("guard_stash.R itself failed: simulated crash", out, fixed = TRUE)))
cleanup(repo)

# --- 11h. reading attrib's output ----------------------------------------------
ok("GS-37 attrib lines: drive and UNC paths are read, an R in the path is not a flag, other text is NA",
   isTRUE(gs_attrib_readonly("A    R               C:\\Repo\\READ")) && isFALSE(gs_attrib_readonly("A                    C:\\Repo\\READ")) &&
     isTRUE(gs_attrib_readonly("     R               \\\\SERVER\\Repo")) && isFALSE(gs_attrib_readonly("                     \\\\SERVER\\Repo")) &&
     is.na(gs_attrib_readonly("Path not found - R:\\x")) && is.na(gs_attrib_readonly("")))

# --- 11d. the scheduled wrappers use the helper; the rotated log is ignored ---
for (w in c("schedule_daily.bat", "tools/schedule_slot_c.bat")) {
  txt <- readLines(file.path(root, w), warn = FALSE)
  code <- txt[!grepl("^\\s*(REM|echo)\\b", txt, ignore.case = TRUE)]
  call_at <- grep("%RSCRIPT%.*guard_stash\\.R\"", code)[1]
  ok(sprintf("GS-25 %s: stashes only through tools\\guard_stash.R, with Rscript resolved first", w),
     !is.na(call_at) && !any(grepl("git stash (push|-u|save|pop|drop|clear)", code)) &&
       isTRUE(grep("^where Rscript", code)[1] < call_at) && isTRUE(grep("if not defined RSCRIPT", code)[1] < call_at))
  ok(sprintf("GS-38 %s: checks that the helper exists first, and any non-zero exit code stops the run", w),
     isTRUE(grep("^if \"%DIRTY%\"==\"1\" if not exist .*guard_stash\\.R\" \\($", code)[1] < call_at) &&
       grepl("set STASH_RC=!ERRORLEVEL!", code[call_at + 1L], fixed = TRUE) &&
       grepl('if not "!STASH_RC!"=="0" (', code[call_at + 2L], fixed = TRUE))
}
# git stash can exit 0 and leave something behind, so both wrappers look again.
for (w in c("schedule_daily.bat", "tools/schedule_slot_c.bat")) {
  code <- readLines(file.path(root, w), warn = FALSE)
  at <- function(re) grep(re, code)[1]
  ok(sprintf("GS-40 %s: re-checks branch and clean tree after the checkout and before the pull, exit 3 if not", w),
     isTRUE(at("^git checkout main") < at("set POST_BRANCH=")) && isTRUE(at("set POST_BRANCH=") < at("^set POST_DIRTY=0")) &&
       isTRUE(at('^if "%POST_DIRTY%"=="1" \\($') < at("^\\s*call .*ff_main\\.bat")) &&
       grepl("exit /b 3", paste(code[at('^if "%POST_DIRTY%"=="1" \\($') + 1:3], collapse = " ")))
}
# The real guard section of each wrapper, cut off before the pull, run by cmd.
if (is_win) {
  for (w in c("schedule_daily.bat", "tools/schedule_slot_c.bat")) {
    code <- readLines(file.path(root, w), warn = FALSE)
    code <- c(code[seq_len(grep("^set FF_BEFORE=|^call .*ff_main\\.bat", code)[1] - 1L)], "echo guard passed, stopping here>> \"%LOG_FILE%\"", "exit /b 0")
    run <- function(nested) {
      repo <- new_repo(); on.exit(cleanup(repo))
      dir.create(file.path(repo, "tools"))
      file.copy(file.path(root, c("tools/guard_stash.R", "tools/git_noninteractive.cmd")), file.path(repo, "tools"))
      file.copy(file.path(root, ".gitignore"), repo)
      writeBin(charToRaw(paste0(code, "\r\n", collapse = "")), file.path(repo, w))
      gitq(repo, "add", "-A"); gitq(repo, "commit", "-q", "-m", "wrapper"); gitq(repo, "branch", "-M", "main")
      if (nested) {
        sub <- file.path(repo, "web/sub"); dir.create(sub); gitq(sub, "init", "-q")
        gitq(sub, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "--allow-empty", "-m", "x")
      }
      keep <- Sys.getenv(c("NBA_PROJECT_DIR", "NBA_IGNORE_SEASON_GUARD"), NA, names = TRUE)
      Sys.setenv(NBA_PROJECT_DIR = normalizePath(repo, winslash = "\\"), NBA_IGNORE_SEASON_GUARD = "1")
      old <- setwd(repo)
      rc <- system2("cmd", c("/c", paste0(".\\", gsub("/", "\\", w, fixed = TRUE)), "dryrun"), stdout = FALSE, stderr = FALSE)
      setwd(old)
      for (v in names(keep)) if (is.na(keep[[v]])) Sys.unsetenv(v) else do.call(Sys.setenv, as.list(keep[v]))
      log <- readLines(file.path(repo, "pipeline_execution.log"), warn = FALSE)
      list(rc = rc, cut = any(trimws(log) == "guard passed, stopping here"), dirty = any(grepl("tree is still dirty", log)))
    }
    clean <- run(FALSE); left <- run(TRUE)
    ok(sprintf("GS-41 %s: a clean tree goes on; a nested git repo the stash leaves behind stops the run with exit 3", w),
       clean$rc == 0L && clean$cut && !clean$dirty && left$rc == 3L && !left$cut && left$dirty)
  }
} else {
  skip("GS-41 the wrappers' guard section run by cmd", "Windows only")
}
# Asked of git with this repo's .gitignore alone, not this machine's info/exclude.
repo <- new_repo()
invisible(file.copy(file.path(root, ".gitignore"), repo))
invisible(gitq(repo, "add", "-A")); invisible(gitq(repo, "commit", "-q", "-m", "ignore"))
for (f in c(".checkout_guard.tmp", ".slotc_guard.tmp")) put(file.path(repo, f), "x")
ok("GS-39 the guards' own temp files do not make a fresh clone dirty", !length(porcelain(repo)))
cleanup(repo)
ok("GS-26 the rotated log pipeline_execution.log.old is listed in .gitignore, so rotation leaves the tree clean",
   "pipeline_execution.log.old" %in% trimws(readLines(file.path(root, ".gitignore"), warn = FALSE)))

# --- 12. read-only clearing: only real read-only folders, never outside the repo
if (is_win) {
  repo <- new_repo()
  outside <- tempfile("gs outside "); dir.create(outside)
  system2("attrib", c("+R", shQuote(normalizePath(outside, winslash = "\\"))), stdout = FALSE)
  dir.create(file.path(repo, "web/app/plain"))               # untracked, never read-only
  put(file.path(repo, "web/app/plain/f.txt"), "f\n")
  dir.create(file.path(repo, "web/app/linked"))
  put(file.path(repo, "web/app/linked/g.txt"), "g\n")
  system2("cmd", c("/c", "mklink", "/J",
                   shQuote(normalizePath(file.path(repo, "web/app/linked"), winslash = "\\", mustWork = FALSE) |> paste0("\\j")),
                   shQuote(normalizePath(outside, winslash = "\\"))), stdout = FALSE, stderr = FALSE)
  ro <- gs_clear_readonly(repo, gs_untracked_dirs(repo))
  ok("GS-18 a folder that was never read-only is not reported as cleared",
     !length(ro$cleared) && !length(ro$failed))
  ok("GS-19 a junction to a folder outside the repo is skipped and its target stays read-only",
     length(ro$skipped_outside) == 1L && isTRUE(gs_is_readonly(normalizePath(outside, winslash = "\\"))))
  system2("cmd", c("/c", "rmdir", shQuote(normalizePath(file.path(repo, "web/app/linked"), winslash = "\\") |> paste0("\\j"))),
          stdout = FALSE, stderr = FALSE)                      # remove the link only, before any recursive cleanup
  system2("attrib", c("-R", shQuote(normalizePath(outside, winslash = "\\"))), stdout = FALSE)
  unlink(outside, recursive = TRUE)
  cleanup(repo)

  # A junction that points back at its own parent: walked once, never entered.
  repo <- new_repo()
  a <- file.path(repo, "web/app/a"); dir.create(file.path(a, "ro"), recursive = TRUE)
  put(file.path(a, "ro/f.txt"), "f\n")
  loop <- paste0(normalizePath(a, winslash = "\\"), "\\loop")
  system2("cmd", c("/c", "mklink", "/J", shQuote(loop), shQuote(normalizePath(a, winslash = "\\"))), stdout = FALSE, stderr = FALSE)
  lock_dir(file.path(a, "ro"))
  made <- dir.exists(loop)
  walk <- gs_real_dirs(a)
  ro <- gs_clear_readonly(repo, "web/app/a")
  system2("cmd", c("/c", "rmdir", shQuote(loop)), stdout = FALSE, stderr = FALSE)   # the link only, before cleanup
  ok("GS-44 a junction loop: each real folder is visited once, the link is not entered, the read-only folder is cleared",
     made && identical(sort(basename(walk$dirs)), c("a", "ro")) && length(walk$links) == 1L &&
       identical(ro$cleared, "web/app/a/ro") && !length(ro$failed) && !length(ro$skipped_outside))
  cleanup(repo)
} else {
  skip("GS-18/19/44 read-only clearing and junctions", "Windows only")
}

cat(sprintf("%d skipped\n", skips))
if (failures > 0L) { cat(sprintf("%d failure(s)\n", failures)); quit(status = 1L) }
cat("All guard_stash tests passed\n")
