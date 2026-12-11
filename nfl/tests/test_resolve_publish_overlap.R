# tests/test_resolve_publish_overlap.R
# Offline tests for tools/resolve_publish_overlap.R: when the publish's fast-forward
# is blocked only by regenerated pipeline output that origin/main also changed, the
# local copies are backed up and stashed and main is fast-forwarded; every other
# blocked case is left alone (exit 3, nothing changed). Throwaway git repos, no network.
failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s\n", label)); failures <<- failures + 1L }
}
source("config.R")
source("tools/publish_guard.R")
source("tools/resolve_publish_overlap.R")

# --- pure helpers ------------------------------------------------------------
ok("overlap_paths intersects and normalises slashes",
   identical(overlap_paths(c("web\\public\\data\\a.json", "x.R"), c("web/public/data/a.json", "y.R")),
             "web/public/data/a.json"))
ok("all_pipeline_output accepts files under the output dirs",
   all_pipeline_output(c("web/public/data/a.json", "web/public/animations/b.gif"), PIPELINE_OUTPUT_DIRS))
ok("all_pipeline_output rejects a history CSV (individual output file)",
   !all_pipeline_output("data/history/ratings_history.csv", PIPELINE_OUTPUT_DIRS))
ok("all_pipeline_output rejects a prefix lookalike", !all_pipeline_output("web/public/data_extra/a.json", PIPELINE_OUTPUT_DIRS))
ok("all_pipeline_output is FALSE for no paths", !all_pipeline_output(character(0), PIPELINE_OUTPUT_DIRS))

# --- real repos: origin (bare), an upstream writer, and the "primary" ---------
mk_repos <- function() {
  base <- tempfile("rpo_"); dir.create(base)
  g <- function(dir, ...) system2("git", c("-C", shQuote(dir), ...), stdout = FALSE, stderr = FALSE)
  origin <- file.path(base, "origin.git"); up <- file.path(base, "up"); prim <- file.path(base, "prim")
  system2("git", c("init", "-q", "--bare", "-b", "main", shQuote(origin)), stdout = FALSE, stderr = FALSE)
  system2("git", c("clone", "-q", shQuote(origin), shQuote(up)), stdout = FALSE, stderr = FALSE)
  for (d in up) { g(d, "config", "user.email", "t@example.com"); g(d, "config", "user.name", "t"); g(d, "checkout", "-q", "-b", "main") }
  dir.create(file.path(up, "web/public/data"), recursive = TRUE)
  dir.create(file.path(up, "data/history"), recursive = TRUE)
  writeLines('{"generated_at":"t0"}', file.path(up, "web/public/data/a.json"))
  writeLines('{"generated_at":"t0"}', file.path(up, "web/public/data/b.json"))
  writeLines("date,v", file.path(up, "data/history/ratings_history.csv"))
  writeLines("x <- 1", file.path(up, "code.R"))
  g(up, "add", "-A"); g(up, "commit", "-q", "-m", "init"); g(up, "push", "-q", "origin", "main")
  system2("git", c("clone", "-q", "-b", "main", shQuote(origin), shQuote(prim)), stdout = FALSE, stderr = FALSE)
  g(prim, "config", "user.email", "t@example.com"); g(prim, "config", "user.name", "t")
  list(base = base, up = up, prim = prim, g = g,
       upstream_change = function(path, text) {
         writeLines(text, file.path(up, path)); g(up, "add", "-A")
         g(up, "commit", "-q", "-m", paste("upstream", path)); g(up, "push", "-q", "origin", "main")
         g(prim, "fetch", "-q", "origin", "main")
       })
}
head_of <- function(r, dir) system2("git", c("-C", shQuote(dir), "rev-parse", "HEAD"), stdout = TRUE)
stashes <- function(r) system2("git", c("-C", shQuote(r$prim), "stash", "list", "--format=%gs"), stdout = TRUE)

# 1. The real case: a.json changed upstream and dirty here (stamp only); b.json dirty only here.
r <- mk_repos()
r$upstream_change("web/public/data/a.json", '{"generated_at":"t1","through":"12-10"}')
writeLines('{"generated_at":"t2"}', file.path(r$prim, "web/public/data/a.json"))
writeLines('{"generated_at":"t2"}', file.path(r$prim, "web/public/data/b.json"))
bk <- file.path(r$base, "backups")
res <- resolve_publish_overlap(r$prim, PIPELINE_OUTPUT_DIRS, bk, stamp = "T1")
ok("overlap of pipeline output only: exit 0", res$code == 0L)
ok("main fast-forwarded to origin/main", identical(head_of(r, r$prim), head_of(r, r$up)))
ok("overlapping file now holds the upstream version",
   identical(readLines(file.path(r$prim, "web/public/data/a.json")), '{"generated_at":"t1","through":"12-10"}'))
ok("local version backed up", identical(readLines(file.path(bk, "publish-overlap-T1/web/public/data/a.json")), '{"generated_at":"t2"}'))
ok("local version stashed under its tag", any(grepl("publish-overlap T1", stashes(r), fixed = TRUE)))
ok("non-overlapping dirty output left in place",
   identical(readLines(file.path(r$prim, "web/public/data/b.json")), '{"generated_at":"t2"}'))
ok("log lines say the pipeline must be re-run", any(grepl("re-run", res$lines)))
unlink(r$base, recursive = TRUE)

# 2. Overlap includes a history CSV: left for a person, nothing changed.
r <- mk_repos()
r$upstream_change("data/history/ratings_history.csv", "date,v\n12-10,1")
writeLines("date,v\n12-11,2", file.path(r$prim, "data/history/ratings_history.csv"))
before <- head_of(r, r$prim)
res <- resolve_publish_overlap(r$prim, PIPELINE_OUTPUT_DIRS, file.path(r$base, "b"), stamp = "T2")
ok("history CSV overlap: exit 3", res$code == 3L)
ok("history CSV overlap: main not moved, no stash, local edit kept",
   identical(head_of(r, r$prim), before) && !length(stashes(r)) &&
     identical(readLines(file.path(r$prim, "data/history/ratings_history.csv")), c("date,v", "12-11,2")))
unlink(r$base, recursive = TRUE)

# 3. Overlap includes code: left for a person.
r <- mk_repos()
r$upstream_change("code.R", "x <- 2")
writeLines("x <- 3", file.path(r$prim, "code.R"))
res <- resolve_publish_overlap(r$prim, PIPELINE_OUTPUT_DIRS, file.path(r$base, "b"), stamp = "T3")
ok("code overlap: exit 3 and no stash", res$code == 3L && !length(stashes(r)))
unlink(r$base, recursive = TRUE)

# 4. Diverged main (a local-only commit): left for a person.
r <- mk_repos()
r$upstream_change("web/public/data/a.json", '{"generated_at":"t1"}')
writeLines('{"generated_at":"local"}', file.path(r$prim, "web/public/data/b.json"))
r$g(r$prim, "commit", "-q", "-am", "local-only")
res <- resolve_publish_overlap(r$prim, PIPELINE_OUTPUT_DIRS, file.path(r$base, "b"), stamp = "T4")
ok("diverged main: exit 3", res$code == 3L && any(grepl("diverged", res$lines)))
unlink(r$base, recursive = TRUE)

# 5. Behind but nothing overlaps (ff failed for some other reason): left for a person.
r <- mk_repos()
r$upstream_change("web/public/data/a.json", '{"generated_at":"t1"}')
writeLines('{"generated_at":"t2"}', file.path(r$prim, "web/public/data/b.json"))
res <- resolve_publish_overlap(r$prim, PIPELINE_OUTPUT_DIRS, file.path(r$base, "b"), stamp = "T5")
ok("no overlap: exit 3 and no stash", res$code == 3L && !length(stashes(r)))
unlink(r$base, recursive = TRUE)

# 6. The publish wrapper wires it in publish mode only, and re-runs the pipeline.
bat <- readLines("schedule_publish.bat", warn = FALSE)
ok("schedule_publish.bat calls resolve_publish_overlap.R", any(grepl("tools\\resolve_publish_overlap.R", bat, fixed = TRUE)))
ok("only in publish mode", any(grepl('if /i "%MODE%"=="publish" (', bat, fixed = TRUE)))
ok("re-runs run_full_pipeline.R when NFL_PUBLISH_RERUN_PIPELINE is set",
   any(grepl("NFL_PUBLISH_RERUN_PIPELINE", bat, fixed = TRUE)) &&
     any(grepl('%RSCRIPT% "run_full_pipeline.R"', bat, fixed = TRUE)))

if (failures > 0L) { cat(sprintf("%d failure(s)\n", failures)); quit(status = 1L) }
cat("All resolve_publish_overlap tests passed\n")
