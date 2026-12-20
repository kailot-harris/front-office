# ==============================================================================
# R/rebuild_record.R - when was each published file last rebuilt? (NFL_analytics#456)
#
# The data manifest's generated_at for a file with no stamp of its own is the
# time its CONTENT last changed (content-hash carry-forward). A file rebuilt
# every run with identical content therefore looks stale to publish gate
# assertion H. The owner decided (2026-12-20) that H judges such files by when
# they were last REBUILT.
#
# Only the code that writes a file knows it was rebuilt, so the writer notes it
# here: rebuild_record_note(files) after a successful write. The record is a
# local, untracked file (logs/rebuild_record.json, gitignored), never committed
# or published, so no published file changes because of it:
#   {"schema_version": 1, "files": {"<basename>.json": "<ISO-8601 UTC>", ...}}
#
# Writes are atomic (temp file in the same folder, then rename), so a run that
# dies part way leaves the previous record intact; the files that run did not
# reach keep their older times, and H fails on them once they pass max_lag_days.
# rebuild_record_note() never raises: a failed note must not stop the pipeline.
# The gate fails closed instead (missing or unreadable record, or no entry).
#
# Known limits: entries for files no longer published are never pruned (the
# gate only reads entries for files on disk); two writers noting at the same
# moment could lose one update (read-modify-write, no lock), which can only
# make the gate fail, never pass; the record does not store a content hash:
# the gate only needs to know the writer ran (liveness), and the manifest
# already hashes the content it publishes.
# ==============================================================================

REBUILD_RECORD_SCHEMA_VERSION <- 1L

rebuild_record_path <- function() {
  p <- Sys.getenv("NFL_REBUILD_RECORD", "")
  if (nzchar(p)) return(p)
  root <- if (exists("PROJECT_DIR")) get("PROJECT_DIR") else getwd()
  file.path(root, "logs", "rebuild_record.json")
}

# Parsed record (list with $files, a named list of ISO strings), or NULL when
# the file is absent, unreadable, or not a record.
rebuild_record_read <- function(path = rebuild_record_path()) {
  if (is.null(path) || is.na(path) || !file.exists(path)) return(NULL)
  r <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(r) || !is.list(r$files) || (length(r$files) && is.null(names(r$files)))) return(NULL)
  r
}

# `files` are full paths. Only files whose folder IS the published data folder
# (`data_dir`, default WEB_DATA_DIR) are noted, so a temp copy with a published
# name (tests, ad-hoc runs) can never mark the real file as rebuilt. Entries are
# keyed by basename, as the manifest is.
rebuild_record_note <- function(files, path = rebuild_record_path(), now = Sys.time(),
                                data_dir = if (exists("WEB_DATA_DIR")) get("WEB_DATA_DIR") else NA_character_) {
  tryCatch({
    if (is.na(data_dir) || !dir.exists(data_dir)) stop("published data folder unknown")
    norm <- function(x) tolower(normalizePath(x, winslash = "/", mustWork = FALSE))
    keep <- norm(dirname(files)) == norm(data_dir)
    if (!all(keep)) message(sprintf(">>> [REBUILD RECORD] not noted (outside the published data folder): %s",
                                    paste(files[!keep], collapse = ", ")))
    files <- files[keep]
    if (!length(files)) return(invisible(FALSE))
    r <- rebuild_record_read(path)
    entries <- if (is.null(r)) list() else r$files
    stamp <- format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    for (f in unique(basename(files))) entries[[f]] <- stamp
    entries <- entries[order(names(entries))]
    txt <- as.character(jsonlite::toJSON(list(schema_version = REBUILD_RECORD_SCHEMA_VERSION,
                                              files = entries), auto_unbox = TRUE, pretty = TRUE))
    if (!dir.exists(dirname(path))) stop("folder does not exist: ", dirname(path))
    if (exists("write_lines_atomic", mode = "function")) {
      write_lines_atomic(txt, path, useBytes = TRUE, check = "json")
    } else {
      tmp <- file.path(dirname(path), paste0(".", basename(path), ".", Sys.getpid(), ".tmp"))
      on.exit(if (file.exists(tmp)) unlink(tmp), add = TRUE)
      writeLines(txt, tmp, useBytes = TRUE)
      jsonlite::fromJSON(tmp)
      if (!file.rename(tmp, path)) stop("rename failed")
    }
    invisible(TRUE)
  }, error = function(e) {
    message(sprintf(">>> [REBUILD RECORD] not updated for %s (%s)",
                    paste(basename(files), collapse = ", "), conditionMessage(e)))
    invisible(FALSE)
  })
}
