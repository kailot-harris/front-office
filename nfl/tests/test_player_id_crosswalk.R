# ==============================================================================
# tests/test_player_id_crosswalk.R - the two fetched caches that are no longer committed
# (NFL_analytics#450): cache/player_id_crosswalk.rds and cache/participation_cache.rds.
# Offline, base R; writes only to tempdir(). Every table below is SYNTHETIC (made-up ids
# and "Synthetic Player" names, built in this file); no fetched row is read or stored.
#   1. neither file is tracked, and .gitignore names both exactly
#   2. load_player_id_crosswalk(): a missing cache is fetched once and written atomically;
#      a present cache is read without a fetch; a failed or unusable fetch writes nothing;
#      an unreadable cache is refetched instead of failing every later run
#   3. tools/participation_features.R writes its fetched cache through write_rds_atomic()
# Run: Rscript tests/test_player_id_crosswalk.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
skip <- function(label, why) cat(sprintf("[SKIP] %s -- %s\n", label, why))
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
source("config.R")
source("logging_utils.R")
source("player_id_crosswalk.R")

UNTRACKED <- c("cache/participation_cache.rds", "cache/player_id_crosswalk.rds")

# ---- 1. not tracked, and ignored ---------------------------------------------------------
ok("XW-01 config.R still points both constants at the two cache files",
   identical(basename(CACHE_PARTICIPATION), "participation_cache.rds") &&
     identical(basename(CACHE_PLAYER_ID_CROSSWALK), "player_id_crosswalk.rds") &&
     identical(basename(dirname(CACHE_PLAYER_ID_CROSSWALK)), "cache"))
ignore_lines <- trimws(readLines(".gitignore", warn = FALSE))
ok("XW-02 .gitignore names both files exactly (no wider pattern)",
   all(UNTRACKED %in% ignore_lines), paste(setdiff(UNTRACKED, ignore_lines), collapse = ", "))

git <- function(args) suppressWarnings(system2("git", args, stdout = TRUE, stderr = FALSE))
in_git <- identical(tryCatch(git(c("rev-parse", "--is-inside-work-tree"))[1], error = function(e) NA_character_), "true")
if (in_git) {
  tracked <- git(c("ls-files", "--", UNTRACKED))
  ok("XW-03 git tracks neither file", length(tracked) == 0L, paste(tracked, collapse = ", "))
  ignored <- git(c("check-ignore", "--no-index", "--", UNTRACKED))
  ok("XW-04 git check-ignore matches both files", setequal(ignored, UNTRACKED), paste(ignored, collapse = ", "))
} else {
  skip("XW-03 git tracks neither file", "not inside a git work tree")
  skip("XW-04 git check-ignore matches both files", "not inside a git work tree")
}

# ---- 2. load_player_id_crosswalk() -------------------------------------------------------
# SYNTHETIC crosswalk: five made-up players. Rows 4 and 5 share one gsis_id, the fault the
# real table has (two players on one id), so both must be dropped.
synthetic_ids <- function() data.frame(
  gsis_id = c("00-9000001", "00-9000002", NA, "00-9000004", "00-9000004"),
  espn_id = c("9000001", "9000002", "9000003", "9000004", "9000005"),
  pfr_id  = c("SynthA00", "SynthB00", "SynthC00", "SynthD00", "SynthE00"),
  name    = paste("Synthetic Player", LETTERS[1:5]),
  stringsAsFactors = FALSE)
calls <- 0L
fetch_ok <- function() { calls <<- calls + 1L; synthetic_ids() }
tmp_dir <- file.path(tempdir(), "xw450"); unlink(tmp_dir, recursive = TRUE); dir.create(tmp_dir)
leftovers <- function() list.files(tmp_dir, all.files = TRUE, pattern = "\\.tmp$")

cf <- file.path(tmp_dir, "player_id_crosswalk.rds")
got <- load_player_id_crosswalk(cache_file = cf, fetch_fn = fetch_ok)
ok("XW-10 a missing cache is fetched once", calls == 1L)
ok("XW-11 the shared gsis_id is dropped for both players, the NA gsis_id row is kept",
   identical(got$name, paste("Synthetic Player", c("A", "B", "C"))), paste(got$name, collapse = ", "))
ok("XW-12 the cache file holds exactly what was returned and no temp file is left",
   file.exists(cf) && identical(readRDS(cf), got) && length(leftovers()) == 0L)

again <- tryCatch(load_player_id_crosswalk(cache_file = cf, fetch_fn = function() stop("must not fetch")),
                  error = function(e) e)
ok("XW-13 a present cache is read without a fetch", identical(again, got))

cf2 <- file.path(tmp_dir, "absent.rds")
err <- tryCatch(load_player_id_crosswalk(cache_file = cf2, fetch_fn = function() stop("offline")), error = function(e) e)
ok("XW-14 a failed fetch is an error and writes nothing",
   inherits(err, "error") && !file.exists(cf2) && length(leftovers()) == 0L)

for (bad in list(empty = synthetic_ids()[0, ], no_ids = data.frame(name = "Synthetic Player A"), not_a_table = NULL)) {
  err <- tryCatch(load_player_id_crosswalk(cache_file = cf2, fetch_fn = function() bad), error = function(e) e)
  ok(sprintf("XW-15 an unusable fetch (%s) is an error and writes nothing",
             if (is.null(bad)) "NULL" else sprintf("%d rows, %d cols", nrow(bad), ncol(bad))),
     inherits(err, "error") && !file.exists(cf2))
}

before <- unname(tools::md5sum(cf))
err <- tryCatch(load_player_id_crosswalk(force_refresh = TRUE, cache_file = cf, fetch_fn = function() stop("offline")),
                error = function(e) e)
ok("XW-16 a failed forced refresh leaves the existing cache unchanged",
   inherits(err, "error") && identical(unname(tools::md5sum(cf)), before))

cf3 <- file.path(tmp_dir, "corrupt.rds")
writeBin(as.raw(c(1, 2, 3, 4)), cf3)
calls <- 0L
healed <- tryCatch(load_player_id_crosswalk(cache_file = cf3, fetch_fn = fetch_ok), error = function(e) e)
ok("XW-17 an unreadable cache is refetched and replaced, not a failure on every later run",
   is.data.frame(healed) && calls == 1L && identical(tryCatch(readRDS(cf3), error = function(e) NULL), healed))
writeBin(as.raw(c(1, 2, 3, 4)), cf3)
err <- tryCatch(load_player_id_crosswalk(cache_file = cf3, fetch_fn = function() stop("offline")), error = function(e) e)
ok("XW-18 an unreadable cache with a failed fetch is an error and the file is left in place",
   inherits(err, "error") && file.exists(cf3))

# ---- 3. the participation tool's fetched cache -------------------------------------------
tool <- readLines(file.path("tools", "participation_features.R"), warn = FALSE)
code <- tool[!grepl("^\\s*#", tool)]
ok("XW-20 tools/participation_features.R writes CACHE_PARTICIPATION through write_rds_atomic()",
   any(grepl("write_rds_atomic\\(\\s*trimmed\\s*,\\s*CACHE_PARTICIPATION\\s*\\)", code)) &&
     !any(grepl("saveRDS\\([^)]*CACHE_PARTICIPATION\\s*\\)", code)))
xw_src <- readLines("player_id_crosswalk.R", warn = FALSE)
xw_code <- xw_src[!grepl("^\\s*#", xw_src)]
ok("XW-21 player_id_crosswalk.R has no saveRDS() onto the cache", !any(grepl("saveRDS\\(", xw_code)))

unlink(tmp_dir, recursive = TRUE)
cat(sprintf("\n%s: %d failure(s)\n", if (failures == 0L) "PASS" else "FAIL", failures))
if (failures > 0L) quit(status = 1L)
