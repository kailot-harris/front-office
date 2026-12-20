# tests/test_guard_stash.R  (NFL_analytics#454)
# Offline tests for tools/guard_stash.R, the stash step of the checkout guard in
# schedule_daily.bat and schedule_publish.bat. Each test uses a throwaway git
# repo; no network, no pipeline cache.
#
# The 2026-12-20 failure is reproduced by making git unable to remove an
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

# Every test repo path contains a space, like the real checkout ("NFL Analytics").
# autocrlf = NULL leaves the machine's own setting in force.
new_repo <- function(autocrlf = "false") {
  tmp <- tempfile("gs repo "); dir.create(tmp)
  g <- function(...) system2("git", c("-C", shQuote(tmp), ...), stdout = FALSE, stderr = FALSE)
  g("init", "-q"); g("config", "user.email", "t@example.com"); g("config", "user.name", "t")
  if (!is.null(autocrlf)) g("config", "core.autocrlf", autocrlf)
  dir.create(file.path(tmp, "web/public/data/rushing"), recursive = TRUE)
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
writeLines("{}", file.path(repo, "web/public/data/rushing/p1.json"))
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
dir.create(file.path(repo, "web/public/data/wpa_games"))
put(file.path(repo, "web/public/data/wpa_games/401873125.json"), '{"game":401873125}\n')
put(file.path(repo, "web/public/data/rushing/00-0037132.json"), '{"id":"00-0037132"}\n')
want <- c(bytes(file.path(repo, "web/public/data/wpa_games/401873125.json")),
          bytes(file.path(repo, "web/public/data/rushing/00-0037132.json")))
before <- sort(porcelain(repo))
lock_dir(file.path(repo, "web/public/data/wpa_games"))
# is_windows = FALSE: do not clear the attribute first, so git fails as it did on 2026-12-20.
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
unlock_dir(file.path(repo, "web/public/data/wpa_games"))
got <- c(bytes(file.path(repo, "web/public/data/wpa_games/401873125.json")),
         bytes(file.path(repo, "web/public/data/rushing/00-0037132.json")))
ok("GS-03 partial stash: not ok, status 'partial', stash entry kept",
   !isTRUE(r$ok) && identical(r$status, "partial") && stash_count(repo) == 1L)
ok("GS-04 partial stash, core.autocrlf=false: every untracked file git removed is back with identical bytes",
   identical(got, want) && length(r$restore$removed) >= 1L && !length(r$restore$still_missing))
ok("GS-05 partial stash: the working tree is exactly as before the stash (nothing staged)",
   identical(sort(porcelain(repo)), before))
ok("GS-06 partial stash: the log never calls the tree untouched, and says what was put back",
   !any(grepl("is untouched", r$lines)) && any(grepl("NOT untouched", r$lines)) &&
     any(grepl("put back", r$lines)) &&
     any(grepl("Tracked files still differ from HEAD", r$lines)))
cleanup(repo)

# --- 4. prevention: a read-only empty untracked folder no longer blocks ------
# (the exact state of web/app/coaching and web/app/salary-cap on 2026-12-20)
if (is_win) {
  repo <- new_repo()
  writeLines('{"v":2}', file.path(repo, "web/public/data/index.json"))
  writeLines("{}", file.path(repo, "web/public/data/rushing/p1.json"))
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

# --- 5. pathspec form (schedule_publish.bat on main) --------------------------
repo <- new_repo()
writeLines('{"v":2}', file.path(repo, "web/public/data/index.json"))
writeLines("changed", file.path(repo, "web/app/page.tsx"))
spec <- tempfile(); con <- file(spec, "wb"); writeBin(c(charToRaw("web/app/page.tsx"), as.raw(0L)), con); close(con)
r <- guard_stash(repo, "test-auto-stash", pathspec_file = spec)
ok("GS-08 pathspec: only the listed file is stashed, pipeline output stays for the gate",
   isTRUE(r$ok) && identical(porcelain(repo), " M web/public/data/index.json"))
cleanup(repo)

# --- 6. CLI exit codes --------------------------------------------------------
repo <- new_repo()
rs <- file.path(R.home("bin"), "Rscript")
old <- setwd(repo)
rc0 <- system2(rs, c(shQuote(file.path(root, "tools/guard_stash.R")), "test-auto-stash"), stdout = FALSE, stderr = FALSE)
writeLines('{"v":2}', file.path(repo, "web/public/data/index.json"))
dir.create(file.path(repo, "web/public/data/wpa_games"))
writeLines("{}", file.path(repo, "web/public/data/wpa_games/1.json"))
lock_dir(file.path(repo, "web/public/data/wpa_games"))
# On Windows the CLI clears ReadOnly itself, so it succeeds; elsewhere the parent lock makes it fail.
rc1 <- system2(rs, c(shQuote(file.path(root, "tools/guard_stash.R")), "test-auto-stash"), stdout = FALSE, stderr = FALSE)
setwd(old)
if (dir.exists(file.path(repo, "web/public/data/wpa_games"))) unlock_dir(file.path(repo, "web/public/data/wpa_games"))
ok("GS-09 CLI: exit 0 on a clean tree", rc0 == 0L)
if (is_win) {
  ok("GS-10 CLI: exit 0 when the read-only folder is cleared first", rc1 == 0L)
} else {
  ok("GS-10 CLI: exit 1 on a partial stash, and the untracked file is back",
        rc1 == 1L && file.exists(file.path(repo, "web/public/data/wpa_games/1.json")))
}
cleanup(repo)

# --- 7. line endings under core.autocrlf=true (Git for Windows' default) -------
# A restored file is git's checkout of the stashed blob, so it gets checkout
# line-ending conversion. This records what happens instead of hiding it.
repo <- new_repo(autocrlf = "true")
dir.create(file.path(repo, "web/public/data/wpa_games"))
put(file.path(repo, "web/public/data/wpa_games/1.json"), '{"a":1}\n')
lf <- bytes(file.path(repo, "web/public/data/wpa_games/1.json"))
lock_dir(file.path(repo, "web/public/data/wpa_games"))
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
unlock_dir(file.path(repo, "web/public/data/wpa_games"))
got <- bytes(file.path(repo, "web/public/data/wpa_games/1.json"))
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

# --- 8b. which untracked folders the pathspec form may clear ----------------
ok("GS-20 gs_dirs_in_pathspec: keeps folders a pathspec names, lies in, or contains; drops the rest",
   identical(gs_dirs_in_pathspec(c("web/app/old", "web/app/coaching", "web/public/data/wpa_games", "web"),
                                 c("web/app/old/x.tsx", "web/public/data/wpa_games")),
             c("web/app/old", "web/public/data/wpa_games", "web")) &&
     identical(gs_dirs_in_pathspec(c("a", "b"), NULL), c("a", "b")))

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
dir.create(file.path(repo, "web/public/data/wpa_games"))
put(file.path(repo, "web/public/data/wpa_games/9.json"), "x\n")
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
   identical(res$still_missing, "web/public/data/wpa_games/9.json") && identical(res$restore_rc, 128L) &&
     identical(res$restore_out, "fatal: simulated restore failure"))
cleanup(repo)

# --- 10. a partial stash with an earlier stash already present ---------------
repo <- new_repo()
put(file.path(repo, "web/app/page.tsx"), "older work\n")
invisible(gitq(repo, "stash", "push", "-u", "-m", "earlier"))
older <- gs_top_stash(repo)
put(file.path(repo, "web/public/data/index.json"), '{"v":2}\n')
dir.create(file.path(repo, "web/public/data/wpa_games"))
put(file.path(repo, "web/public/data/wpa_games/2.json"), "two\n")
lock_dir(file.path(repo, "web/public/data/wpa_games"))
r <- guard_stash(repo, "test-auto-stash", is_windows = FALSE)
unlock_dir(file.path(repo, "web/public/data/wpa_games"))
ok("GS-16 earlier stash present: restores from the NEW stash, keeps both, logs the previous SHA",
   identical(r$status, "partial") && !identical(r$stash, older) && stash_count(repo) == 2L &&
     identical(bytes(file.path(repo, "web/public/data/wpa_games/2.json")), charToRaw("two\n")) &&
     any(grepl(older, r$lines, fixed = TRUE)))
cleanup(repo)

# --- 11. pathspec form + partial stash ---------------------------------------
repo <- new_repo()
dir.create(file.path(repo, "web/app/old"))
put(file.path(repo, "web/app/old/x.tsx"), "x\n")
put(file.path(repo, "web/public/data/index.json"), '{"v":2}\n')
spec <- tempfile(); con <- file(spec, "wb"); writeBin(c(charToRaw("web/app/old/x.tsx"), as.raw(0L)), con); close(con)
lock_dir(file.path(repo, "web/app/old"))
r <- guard_stash(repo, "test-auto-stash", pathspec_file = spec, is_windows = FALSE)
unlock_dir(file.path(repo, "web/app/old"))
if (identical(r$status, "partial")) {
  ok("GS-17 pathspec + partial stash: the listed untracked file is back, the output outside the pathspec untouched",
     identical(bytes(file.path(repo, "web/app/old/x.tsx")), charToRaw("x\n")) &&
       identical(bytes(file.path(repo, "web/public/data/index.json")), charToRaw('{"v":2}\n')))
} else {
  skip("GS-17 pathspec + partial stash", sprintf("git did not fail with a pathspec here (status %s)", r$status))
}
cleanup(repo)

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
} else {
  skip("GS-18/19 read-only clearing and junctions", "Windows only")
}

cat(sprintf("%d skipped\n", skips))
if (failures > 0L) { cat(sprintf("%d failure(s)\n", failures)); quit(status = 1L) }
cat("All guard_stash tests passed\n")
