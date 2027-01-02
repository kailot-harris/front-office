# The saved projection copies under data/snapshots/ never change once they are on main (#726).
#   (a) every row of a season's manifest.csv names a file that exists with that git blob id and
#       sha256, and every saved file has a row;
#   (b) compared with origin/main, no saved file is changed or removed and no manifest row is
#       changed or removed. (a) alone passes when a file and its row are edited together.
# (b) needs the ref origin/main. Where it is missing, (b) FAILS in CI (the CI variable is set, and
# ci.yml fetches main first) and is SKIPPED anywhere else, with a line saying so.
# Both checks are first run on throwaway repos broken on purpose, so a check that stopped
# catching anything fails here. Run from repo root: Rscript tests/test_projection_snapshots.R

COLS <- c("date", "file", "source_commit", "commit_date", "git_blob", "sha256", "model_run_stamp")
SNAP <- "data/snapshots"

fails <- 0L
check <- function(ok, label, detail = character(0)) {
  cat(sprintf("%s %s\n", if (isTRUE(ok)) "PASS" else "FAIL", label))
  if (!isTRUE(ok)) { fails <<- fails + 1L; if (length(detail)) cat(paste0("       ", detail, "\n"), sep = "") }
}
git <- function(dir, ...) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(dir), ...), stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  list(ok = is.null(st) || st == 0L, out = as.character(out))
}
blob_ids <- function(repo, paths) {
  if (!length(paths)) return(character(0))
  r <- git(repo, "hash-object", "--no-filters", "--", shQuote(paths))
  if (!r$ok || length(r$out) != length(paths)) stop("git hash-object failed: ", paste(r$out, collapse = " "))
  r$out
}
manifests <- function(repo) Sys.glob(file.path(repo, SNAP, "*", "manifest.csv"))
read_manifest <- function(path) utils::read.csv(path, colClasses = "character", check.names = FALSE)

# (a) Problems between each manifest and the files beside it; character(0) when there are none.
manifest_problems <- function(repo) {
  found <- manifests(repo)
  if (!length(found)) return("no data/snapshots/<season>/manifest.csv")
  bad <- character(0)
  for (m in found) {
    season <- basename(dirname(m)); rows <- read_manifest(m)
    if (!identical(names(rows), COLS)) { bad <- c(bad, paste(season, "manifest: unexpected columns")); next }
    if (!nrow(rows)) bad <- c(bad, paste(season, "manifest has no rows"))
    rel <- file.path(SNAP, season, rows$date, rows$file)
    if (anyDuplicated(rel)) bad <- c(bad, paste("listed twice:", unique(rel[duplicated(rel)])))
    there <- file.exists(file.path(repo, rel))
    if (any(!there)) bad <- c(bad, paste("missing file:", rel[!there]))
    wrong <- blob_ids(repo, rel[there]) != rows$git_blob[there]
    if (any(wrong)) bad <- c(bad, paste("blob id differs from the manifest:", rel[there][wrong]))
    wrong <- unname(tools::sha256sum(file.path(repo, rel[there]))) != rows$sha256[there]
    if (any(wrong)) bad <- c(bad, paste("sha256 differs from the manifest:", rel[there][wrong]))
    saved <- file.path(SNAP, season, setdiff(list.files(dirname(m), recursive = TRUE, all.files = TRUE), "manifest.csv"))
    if (length(extra <- setdiff(saved, rel))) bad <- c(bad, paste("no manifest row:", extra))
  }
  bad
}

# (b) What to compare with: the point where this branch left origin/main, so a branch that is
# merely behind does not look like it removed a newer copy. In a shallow clone that point is not
# there and origin/main itself is used. NA when there is no origin/main at all.
compare_base <- function(repo) {
  tip <- git(repo, "rev-parse", "-q", "--verify", shQuote("origin/main^{commit}"))
  if (!tip$ok) return(NA_character_)
  fork <- git(repo, "merge-base", "HEAD", "origin/main")
  if (fork$ok && length(fork$out)) fork$out[1] else tip$out[1]
}
# What a missing origin/main means: a failure in CI, so losing the fetch step cannot quietly turn
# (b) off; a skip on any other checkout.
missing_main <- function(ci = Sys.getenv("CI")) if (tolower(ci) %in% c("", "0", "false")) "SKIP" else "FAIL"
# Problems against that commit, with the number of files and rows compared as attributes.
history_problems <- function(repo, base) {
  ls <- git(repo, "ls-tree", "-r", base, "--", paste0(SNAP, "/"))
  if (!ls$ok) stop("git ls-tree failed: ", paste(ls$out, collapse = " "))
  part <- regmatches(ls$out, regexec("^\\d+ blob ([0-9a-f]+)\t(.*)$", ls$out, perl = TRUE))
  id <- vapply(part, `[`, "", 2); path <- vapply(part, `[`, "", 3)
  is_manifest <- basename(path) == "manifest.csv"
  bad <- character(0); n_rows <- 0L
  there <- file.exists(file.path(repo, path))
  if (any(!there)) bad <- c(bad, paste("removed:", path[!there]))
  cmp <- there & !is_manifest
  wrong <- blob_ids(repo, path[cmp]) != id[cmp]
  if (any(wrong)) bad <- c(bad, paste("changed:", path[cmp][wrong]))
  for (i in which(is_manifest & there)) {
    old <- git(repo, "cat-file", "blob", id[i])$out
    gone <- setdiff(old, readLines(file.path(repo, path[i]), warn = FALSE))
    n_rows <- n_rows + length(old) - 1L
    if (length(gone)) bad <- c(bad, paste0("manifest row changed or removed: ", gone))
  }
  structure(bad, files = sum(!is_manifest), rows = n_rows)
}

# ---- the checks catch what they are for ------------------------------------------------------
cat("checks on throwaway repos\n")
root <- file.path(tempdir(), "projection snapshots test"); unlink(root, recursive = TRUE); dir.create(root)
put <- function(path, text) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  con <- file(path, "wb"); on.exit(close(con)); writeBin(charToRaw(text), con)
}
row_for <- function(repo, date, file) {
  rel <- file.path(SNAP, "2026-27", date, file)
  paste(date, file, strrep("a", 40), "2026-11-01T09:00:00-05:00", blob_ids(repo, rel),
        tools::sha256sum(file.path(repo, rel)), "2026-11-01T14:00:00Z", sep = ",")
}
write_rows <- function(repo, rows)
  put(file.path(repo, SNAP, "2026-27", "manifest.csv"), paste0(paste(c(paste(COLS, collapse = ","), rows), collapse = "\n"), "\n"))
must <- function(...) { r <- git(...); if (!r$ok) stop(paste(r$out, collapse = " ")); invisible(r) }
# A repo whose origin/main holds two copies for one date, one of them with CRLF line ends.
fresh <- function(name) {
  repo <- file.path(root, name); dir.create(repo)
  must(repo, "init", "-q", "-b", "main")
  for (kv in list(c("user.name", "test"), c("user.email", "test@example.invalid"), c("core.autocrlf", "true"))) must(repo, "config", kv[1], kv[2])
  put(file.path(repo, ".gitattributes"), "data/snapshots/** -text\n")
  put(file.path(repo, SNAP, "2026-27/2026-11-01/teams.json"), "[1]\n")
  put(file.path(repo, SNAP, "2026-27/2026-11-01/players.json"), "[2]\r\n")
  write_rows(repo, c(row_for(repo, "2026-11-01", "teams.json"), row_for(repo, "2026-11-01", "players.json")))
  must(repo, "add", "-A"); must(repo, "commit", "-q", "-m", "one"); must(repo, "update-ref", "refs/remotes/origin/main", "HEAD")
  repo
}
teams <- function(repo) file.path(repo, SNAP, "2026-27/2026-11-01/teams.json")
both <- function(repo) list(a = manifest_problems(repo), b = history_problems(repo, compare_base(repo)))
hit <- function(x, pattern) any(grepl(pattern, x))

r <- fresh("good"); p <- both(r)
check(!length(p$a) && !length(p$b) && attr(p$b, "files") == 2L && attr(p$b, "rows") == 2L, "an untouched repo passes both checks", c(p$a, p$b))
put(file.path(r, SNAP, "2026-27/2026-12-01/teams.json"), "[3]\n")
check(hit(manifest_problems(r), "no manifest row: .*2026-12-01"), "(a) catches a saved file with no row")
write_rows(r, c(row_for(r, "2026-11-01", "teams.json"), row_for(r, "2026-11-01", "players.json"), row_for(r, "2026-12-01", "teams.json")))
p <- both(r); check(!length(p$a) && !length(p$b), "a new date with its row passes both checks", c(p$a, p$b))

r <- fresh("edited"); put(teams(r), "[9]\n"); p <- both(r)
check(hit(p$a, "blob id differs") && hit(p$a, "sha256 differs"), "(a) catches an edited file")
check(hit(p$b, "^changed: .*teams"), "(b) catches an edited file")
r <- fresh("edited together"); put(teams(r), "[9]\n")
write_rows(r, c(row_for(r, "2026-11-01", "teams.json"), row_for(r, "2026-11-01", "players.json"))); p <- both(r)
check(!length(p$a), "(a) alone misses a file edited together with its row")
check(hit(p$b, "^changed: ") && hit(p$b, "manifest row changed"), "(b) catches it")
r <- fresh("line ends"); put(file.path(r, SNAP, "2026-27/2026-11-01/players.json"), "[2]\n"); p <- both(r)
check(hit(p$a, "blob id differs") && hit(p$b, "^changed: "), "both catch a change of line ends only")
r <- fresh("deleted"); unlink(teams(r)); p <- both(r)
check(hit(p$a, "missing file") && hit(p$b, "^removed: .*teams"), "both catch a deleted file")
r <- fresh("row gone"); unlink(teams(r)); write_rows(r, row_for(r, "2026-11-01", "players.json")); p <- both(r)
check(!length(p$a) && hit(p$b, "^removed: ") && hit(p$b, "manifest row changed or removed"), "(b) catches a file removed together with its row")
r <- fresh("all gone"); unlink(file.path(r, SNAP), recursive = TRUE); p <- both(r)
check(hit(p$a, "no data/snapshots") && hit(p$b, "^removed: .*manifest"), "both catch the whole folder going away")

r <- fresh("behind"); must(r, "checkout", "-q", "-b", "feature")
put(file.path(r, SNAP, "2026-27/2026-12-01/teams.json"), "[3]\n"); must(r, "add", "-A"); must(r, "commit", "-q", "-m", "newer")
must(r, "update-ref", "refs/remotes/origin/main", "HEAD"); must(r, "checkout", "-q", "main")
check(!length(history_problems(r, compare_base(r))), "a branch that is only behind origin/main passes (b)")
must(r, "update-ref", "-d", "refs/remotes/origin/main")
check(is.na(compare_base(r)), "a missing origin/main is recognised")
check(missing_main("true") == "FAIL" && missing_main("1") == "FAIL", "a missing origin/main is a failure in CI")
check(missing_main("") == "SKIP" && missing_main("false") == "SKIP", "a missing origin/main is a skip outside CI")
unlink(root, recursive = TRUE)

# ---- this repo ---------------------------------------------------------------------------------
cat("this repo\n")
bad <- manifest_problems(".")
n <- sum(vapply(manifests("."), function(m) nrow(read_manifest(m)), 0L))
check(!length(bad), sprintf("(a) all %d saved files match their manifest row", n), bad)
base <- compare_base(".")
if (is.na(base) && missing_main() == "FAIL") {
  check(FALSE, "(b) saved copies against origin/main",
        "this is CI and there is no origin/main to compare with: ci.yml must fetch main before the R tests")
} else if (is.na(base)) {
  cat("SKIP (b) saved copies against origin/main: this checkout has no origin/main, so a copy changed together with its manifest row would NOT be caught here.\n")
} else {
  bad <- history_problems(".", base)
  check(!length(bad), sprintf("(b) nothing saved on origin/main changed: %d file(s) and %d manifest row(s) compared with %s",
                              attr(bad, "files"), attr(bad, "rows"), substr(base, 1, 8)), bad)
}

cat(sprintf("\n%d failure(s)\n", fails))
quit(status = if (fails) 1L else 0L)
