# tools/commit_history.R commits data/history rows apart from the publish.
# Builds a throwaway bare remote and clone in tempdir(); touches nothing else.
# Run from repo root: Rscript tests/test_commit_history.R
source("tools/commit_history.R")

fails <- 0L
check <- function(ok, label) {
  cat(sprintf("%s %s\n", if (isTRUE(ok)) "PASS" else "FAIL", label))
  if (!isTRUE(ok)) fails <<- fails + 1L
}
git <- function(dir, ...) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(dir), ...), stdout = TRUE, stderr = TRUE))
  if (!is.null(attr(out, "status")) && attr(out, "status") != 0L)
    stop(sprintf("git %s failed: %s", paste(c(...), collapse = " "), paste(out, collapse = " ")))
  invisible(out)
}
write_lines <- function(dir, rel, lines) {
  dir.create(dirname(file.path(dir, rel)), recursive = TRUE, showWarnings = FALSE)
  writeLines(lines, file.path(dir, rel))
}
ratings <- "data/history/ratings_history.csv"
rank    <- "data/history/momentum_rank_history.csv"
fwd     <- "data/history/momentum_forward_log.csv"
# Fixed file set, so the test does not depend on this repo's HISTORY_FILES.
files   <- setNames(c("date", "week_start", "as_of_date"), c(ratings, rank, fwd))

root <- file.path(tempdir(), "commit-history-test")
unlink(root, recursive = TRUE)
dir.create(root)
remote <- file.path(root, "remote.git")
work   <- file.path(root, "work")
other  <- file.path(root, "other")
system2("git", c("init", "-q", "--bare", "-b", "main", shQuote(remote)))
system2("git", c("clone", "-q", shQuote(remote), shQuote(work)), stderr = TRUE)
for (d in work) {
  git(d, "config", "user.name", "test"); git(d, "config", "user.email", "test@example.invalid")
  git(d, "config", "core.autocrlf", "false"); git(d, "checkout", "-q", "-b", "main")
}
write_lines(work, ratings, c("date,team,metric,value", "2026-12-09,BOS,net,1.0", "2026-12-10,BOS,net,1.5"))
write_lines(work, rank, c("week_start,as_of,window,team,rank", "2026-11-30,2026-12-06,5,BOS,3",
                          "2026-12-07,2026-12-09,5,BOS,4"))
write_lines(work, fwd, c("as_of_date,team,w5", "2026-12-10,BOS,0.1"))
write_lines(work, "web/public/data/a.json", "{\"v\":1}")
git(work, "add", "-A"); git(work, "commit", "-q", "-m", "init"); git(work, "push", "-q", "origin", "main")
remote_tip <- function() git(remote, "rev-parse", "main")[1]
remote_files <- function(sha) git(remote, "diff-tree", "--no-commit-id", "--name-only", "-r", sha)

# 1. Nothing changed: no commit.
tip0 <- remote_tip()
r <- commit_history(work, files = files)
check(identical(r$status, "nothing") && identical(remote_tip(), tip0), "unchanged history makes no commit")

# 2. A blocked publish leaves today's rows and a regenerated web file in the tree.
write_lines(work, ratings, c("date,team,metric,value", "2026-12-09,BOS,net,1.0", "2026-12-10,BOS,net,1.5",
                             "2026-12-11,BOS,net,2.0"))
write_lines(work, fwd, c("as_of_date,team,w5", "2026-12-10,BOS,0.1", "2026-12-11,BOS,0.2"))
write_lines(work, "web/public/data/a.json", "{\"v\":2}")
r <- commit_history(work, files = files)
check(identical(r$status, "committed"), "new rows are committed")
check(identical(remote_tip(), r$commit), "the commit is on the remote main")
check(identical(sort(remote_files(r$commit)), sort(c(fwd, ratings))), "the commit holds only the changed history files")
check(identical(git(remote, "rev-parse", "main^")[1], tip0), "its parent is the old remote tip")
st <- git(work, "status", "--porcelain")
check(identical(trimws(st), "M web/public/data/a.json"), "history is clean locally; the web file is still dirty")
check(identical(git(work, "rev-parse", "HEAD")[1], r$commit), "local main moved to the new commit")

# 3. Rewriting an older row is refused.
tip1 <- remote_tip()
write_lines(work, ratings, c("date,team,metric,value", "2026-12-09,BOS,net,9.9", "2026-12-10,BOS,net,1.5",
                             "2026-12-11,BOS,net,2.0", "2026-12-12,BOS,net,2.1"))
r <- commit_history(work, files = files)
check(identical(r$status, "refused") && identical(remote_tip(), tip1), "a changed old row is refused and nothing is pushed")
git(work, "checkout", "-q", "--", ratings)

# 4. The newest period may be rewritten (rank history replaces its current week),
#    and pruning old rows is allowed.
write_lines(work, rank, c("week_start,as_of,window,team,rank", "2026-12-07,2026-12-11,5,BOS,2"))
r <- commit_history(work, files = files)
check(identical(r$status, "committed"), "current-week rewrite plus pruning is committed")

# 5. A header change is refused.
tip2 <- remote_tip()
write_lines(work, fwd, c("as_of_date,team,w10", "2026-12-10,BOS,0.1", "2026-12-11,BOS,0.2", "2026-12-12,BOS,0.3"))
r <- commit_history(work, files = files)
check(identical(r$status, "refused") && identical(remote_tip(), tip2), "a header change is refused")
git(work, "checkout", "-q", "--", fwd)

# 6. Someone else pushed meanwhile: the commit goes on top of their tip, and
#    the local branch (not at that tip) is left alone.
invisible(system2("git", c("clone", "-q", shQuote(remote), shQuote(other)), stderr = TRUE))
git(other, "config", "user.name", "test"); git(other, "config", "user.email", "test@example.invalid")
write_lines(other, "README.md", "other")
git(other, "add", "-A"); git(other, "commit", "-q", "-m", "other"); git(other, "push", "-q", "origin", "main")
their_tip <- remote_tip()
local_head <- git(work, "rev-parse", "HEAD")[1]
write_lines(work, fwd, c("as_of_date,team,w5", "2026-12-10,BOS,0.1", "2026-12-11,BOS,0.2", "2026-12-12,BOS,0.3"))
r <- commit_history(work, files = files)
check(identical(r$status, "committed") && identical(git(remote, "rev-parse", "main^")[1], their_tip),
      "the commit lands on top of a newer remote tip")
check(identical(git(work, "rev-parse", "HEAD")[1], local_head), "a local branch behind the remote is not moved")

# 7. Dry run changes nothing.
write_lines(work, fwd, c("as_of_date,team,w5", "2026-12-10,BOS,0.1", "2026-12-11,BOS,0.2", "2026-12-12,BOS,0.3",
                         "2026-12-13,BOS,0.4"))
tip3 <- remote_tip()
r <- commit_history(work, files = files, dry_run = TRUE)
check(identical(r$status, "dry-run") && identical(remote_tip(), tip3), "dry run pushes nothing")

# 8. Unit checks of the row rule.
check(nzchar(check_history_rows(c("d,x", "1,a", "2,b"), c("d,x", "2,b"), "d")) == FALSE, "pruning the oldest date is allowed")
check(nzchar(check_history_rows(c("d,x", "1,a", "2,b", "3,c"), c("d,x", "1,a", "3,c"), "d")), "dropping a middle date is refused")

unlink(root, recursive = TRUE)
cat(sprintf("\n%d failure(s)\n", fails))
quit(status = if (fails) 1L else 0L)
