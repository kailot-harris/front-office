# ==============================================================================
# tests/test_refresh_push_retry.R
#
# NBA_analytics#728: the refresh workflow's push must survive another commit
# landing on main between its checkout and its push. tools/push_refresh_commit.sh
# pushes the one refresh commit; when main moved it replays the commit on the new
# main and pushes again, 3 pushes at most. When git cannot combine the two sides
# it fails and names the files; it never picks a side and never force-pushes.
#
# Every repo here is a throwaway under tempdir(): a bare "remote", a shallow
# clone standing in for the workflow runner, and a second clone standing in for
# the other writer. Nothing touches the real remote.
#
# Usage: Rscript tests/test_refresh_push_retry.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
})
SCRIPT <- file.path(REPO_ROOT, "tools", "push_refresh_commit.sh")

# On Windows a bare "bash" can be the WSL launcher; use the one shipped with git.
BASH <- if (.Platform$OS.type != "windows") "bash" else {
  exec_path <- system2("git", "--exec-path", stdout = TRUE)[[1]]
  normalizePath(file.path(exec_path, "..", "..", "..", "bin", "bash.exe"), winslash = "/", mustWork = TRUE)
}

Sys.setenv(GIT_AUTHOR_NAME = "test", GIT_AUTHOR_EMAIL = "test@example.com",
           GIT_COMMITTER_NAME = "test", GIT_COMMITTER_EMAIL = "test@example.com",
           PUSH_RETRY_WAIT_SECONDS = "0")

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

git <- function(repo, ...) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(repo), ...), stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  if (!is.null(st) && st != 0L) stop(paste(c(paste(..., collapse = " "), out), collapse = "\n"))
  invisible(as.character(out))
}
configure <- function(repo) {
  git(repo, "config", "core.autocrlf", "false")
  git(repo, "config", "commit.gpgsign", "false")
}
write_lf <- function(path, lines) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  con <- file(path, "wb")
  on.exit(close(con))
  writeLines(lines, con, sep = "\n")
}
commit_file <- function(repo, rel, lines, message) {
  write_lf(file.path(repo, rel), lines)
  git(repo, "add", "--", rel)
  git(repo, "commit", "-q", "-m", shQuote(message))
}
sha <- function(repo, ref = "HEAD") git(repo, "rev-parse", ref)[[1]]

SLATES <- "web/public/data/matchups_slates.json"
FLOW   <- "web/public/data/flow/401.json"
rows   <- sprintf("row %02d", 1:12)
edit   <- function(i, value) replace(rows, i, value)

# A bare remote with a seed commit, the other writer's clone, and the runner's
# depth-1 clone (what actions/checkout makes) holding one unpushed refresh commit.
new_fixture <- function() {
  root <- normalizePath(tempfile("refresh_push_"), winslash = "/", mustWork = FALSE)
  dir.create(root)
  remote <- file.path(root, "remote.git")
  git(root, "init", "-q", "--bare", "--initial-branch=main", shQuote(remote))
  other <- file.path(root, "other")
  git(root, "clone", "-q", "-c", "core.autocrlf=false", shQuote(remote), shQuote(other))
  configure(other)
  git(other, "checkout", "-q", "-B", "main")
  commit_file(other, "older.txt", "older", "older history")
  commit_file(other, SLATES, rows, "seed")
  git(other, "push", "-q", "origin", "main")
  runner <- file.path(root, "runner")
  url <- paste0("file://", if (startsWith(remote, "/")) "" else "/", remote)
  git(root, "clone", "-q", "-c", "core.autocrlf=false", "--depth", "1", shQuote(url), shQuote(runner))
  configure(runner)
  commit_file(runner, SLATES, edit(2, "refreshed"), "refresh")
  list(root = root, remote = remote, other = other, runner = runner, refresh = sha(runner))
}
move_main <- function(fx, rel, lines) {
  commit_file(fx$other, rel, lines, "other writer")
  git(fx$other, "push", "-q", "origin", "main")
  sha(fx$other)
}
run_push <- function(fx) {
  old <- setwd(fx$runner)
  on.exit(setwd(old))
  out <- suppressWarnings(system2(BASH, shQuote(SCRIPT), stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  cat(paste0("    | ", out), sep = "\n")
  list(status = if (is.null(st)) 0L else as.integer(st), out = paste(out, collapse = "\n"))
}
remote_file <- function(fx, rel) git(fx$remote, "show", paste0("main:", rel))
rebasing <- function(fx) any(dir.exists(file.path(fx$runner, ".git", c("rebase-merge", "rebase-apply"))))

cat("main did not move\n")
fx <- new_fixture()
r <- run_push(fx)
check(r$status == 0L, "exits 0")
check(sha(fx$remote, "main") == fx$refresh, "remote main is the refresh commit")

cat("(a) main moved, no file in common\n")
fx <- new_fixture()
theirs <- move_main(fx, FLOW, "flow")
r <- run_push(fx)
check(r$status == 0L, "exits 0")
check(sha(fx$remote, "main~1") == theirs, "refresh commit sits directly on the other writer's commit")
check(identical(remote_file(fx, SLATES), edit(2, "refreshed")), "refreshed file is on main")
check(identical(remote_file(fx, FLOW), "flow"), "other writer's file is kept")

refused <- function(fx, theirs, r) {
  check(r$status != 0L, "exits non-zero")
  check(grepl("::error::", r$out, fixed = TRUE) && grepl("same file", r$out, fixed = TRUE) &&
          grepl(SLATES, r$out, fixed = TRUE), "error names the file both sides changed")
  check(sha(fx$remote, "main") == theirs, "remote main is left as the other writer pushed it")
  check(sha(fx$runner) == fx$refresh && !rebasing(fx), "refresh commit is left as it was, no rebase in progress")
}

cat("(b) main moved, same line of the same file\n")
fx <- new_fixture()
theirs <- move_main(fx, SLATES, edit(2, "theirs"))
refused(fx, theirs, run_push(fx))

cat("(b2) main moved, same file, edits far enough apart for git to combine\n")
fx <- new_fixture()
theirs <- move_main(fx, SLATES, edit(11, "theirs"))
r <- run_push(fx)
check(r$status == 0L, "exits 0")
check(identical(remote_file(fx, SLATES), replace(edit(2, "refreshed"), 11, "theirs")), "both edits are on main")

cat("(d) main moved and the runner has an unrelated modified tracked file\n")
fx <- new_fixture()
theirs <- move_main(fx, FLOW, "flow")
write_lf(file.path(fx$runner, "older.txt"), "dirtied by the run")
r <- run_push(fx)
check(r$status == 0L, "exits 0")
check(sha(fx$remote, "main~1") == theirs, "refresh commit is on top of the new main")
check(identical(remote_file(fx, "older.txt"), "older"), "the uncommitted edit is not pushed")

cat("(e) the replay fails for a reason that is not a conflict\n")
fx <- new_fixture()
theirs <- move_main(fx, FLOW, "flow")
write_lf(file.path(fx$runner, FLOW), "untracked file in the way")
r <- run_push(fx)
check(r$status != 0L, "exits non-zero")
check(grepl("::error::", r$out, fixed = TRUE) && grepl("could not replay", r$out, fixed = TRUE) &&
        !grepl("same file", r$out, fixed = TRUE), "error does not claim both sides changed a file")
check(sha(fx$remote, "main") == theirs && sha(fx$runner) == fx$refresh && !rebasing(fx), "nothing changed")

cat("(c) main moves before every push\n")
fx <- new_fixture()
attempts <- file.path(fx$root, "attempts.txt")
hook <- file.path(fx$runner, ".git", "hooks", "pre-push")
write_lf(hook, c("#!/bin/sh",
                 "unset GIT_DIR GIT_WORK_TREE",
                 sprintf("echo x >> '%s'", attempts),
                 sprintf("git -C '%s' commit -q --allow-empty -m moved", fx$other),
                 sprintf("git -C '%s' push -q origin main", fx$other)))
Sys.chmod(hook, "755")
r <- run_push(fx)
check(r$status != 0L, "exits non-zero")
check(file.exists(attempts) && length(readLines(attempts)) == 3L, "gives up after exactly 3 pushes")
check(grepl("::error::", r$out, fixed = TRUE) && grepl("after 3 attempts", r$out, fixed = TRUE),
      "error says it gave up after 3 attempts")
check(identical(remote_file(fx, SLATES), rows), "refresh commit is not on main")

cat("push fails while main stays put (stands in for auth or network)\n")
fx <- new_fixture()
before <- sha(fx$remote, "main")
git(fx$runner, "remote", "set-url", "--push", "origin", shQuote(file.path(fx$root, "missing.git")))
r <- run_push(fx)
check(r$status != 0L, "exits non-zero")
check(grepl("attempt 3 of 3", r$out, fixed = TRUE) && grepl("after 3 attempts", r$out, fixed = TRUE),
      "retries, then gives up")
check(sha(fx$remote, "main") == before && sha(fx$runner) == fx$refresh, "nothing changed")

cat(sprintf("\n%d passed, %d failed\n", n_pass, n_fail))
if (n_fail > 0L) quit(status = 1L)
