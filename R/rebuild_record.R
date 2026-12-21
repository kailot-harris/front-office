# ==============================================================================
# R/rebuild_record.R - when was each published file last rebuilt? (NBA_analytics#583)
#
# The data manifest's generated_at for a file with no stamp of its own is the
# time its CONTENT last changed (content-hash carry-forward). A file rebuilt
# every run with identical content therefore looks stale to publish gate
# assertion H. Owner decision (2026-12-20, NFL_analytics#456): H judges such
# files by when they were last REBUILT.
#
# Only the code that writes a file knows it was rebuilt, so the writer notes it
# here: rebuild_record_note(files) after a successful build. The record is a
# local file, cache/rebuild_record.json (cache/ is gitignored), never committed
# or published, so no published file changes because of it:
#   {"schema_version": 1, "data_dir": "<published folder>",
#    "files": {"<basename>.json": "<ISO-8601 UTC>", ...}}
# NBA_REBUILD_RECORD overrides the path (tests point it at a temp file). The
# record belongs to one published folder: the gate refuses a record whose
# data_dir is not its own, and a note into another folder's record starts it
# afresh, so a path shared by two checkouts can never mark the other's files.
#
# Tools that only re-read and rewrite an existing published file must NOT note
# it: that is not a rebuild (tools/attach_projection_standard_scores.R).
#
# rebuild_record_note() never raises: a failed note must not stop the pipeline.
# The gate fails closed instead (missing or unreadable record, or no entry).
#
# Known limits: entries for files no longer published are never pruned (the
# gate only reads entries for files on disk); two writers noting at the same
# moment could lose one update, which can only make the gate fail, never pass.
# Loaded by config.R, after R/atomic_write.R.
# ==============================================================================

REBUILD_RECORD_SCHEMA_VERSION <- 1L

rebuild_record_path <- function() {
  p <- Sys.getenv("NBA_REBUILD_RECORD", "")
  if (nzchar(p)) return(p)
  file.path(if (exists("CACHE_DIR")) CACHE_DIR else file.path(getwd(), "cache"), "rebuild_record.json")
}

# One published folder, however its path is written.
.rebuild_record_dir <- function(x) tolower(normalizePath(x, winslash = "/", mustWork = FALSE))

# Is this parsed record about `data_dir`? A record that names no folder is not.
rebuild_record_is_for <- function(r, data_dir) {
  is.character(r$data_dir) && length(r$data_dir) == 1L &&
    identical(.rebuild_record_dir(r$data_dir), .rebuild_record_dir(data_dir))
}

# Parsed record (list with $files, a named list of ISO strings), or NULL when
# the file is absent, unreadable, not a record, or of another schema version.
rebuild_record_read <- function(path = rebuild_record_path()) {
  if (is.null(path) || length(path) != 1L || is.na(path) || !file.exists(path)) return(NULL)
  r <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(r) || !identical(as.character(unlist(r$schema_version)), as.character(REBUILD_RECORD_SCHEMA_VERSION))) return(NULL)
  if (!is.list(r$files) || (length(r$files) && is.null(names(r$files)))) return(NULL)
  r
}

# `files` are full paths. Only files whose folder IS the published data folder
# (`data_dir`, default WEB_DATA_DIR) are noted, so a temp copy with a published
# name (tests, ad-hoc runs) can never mark the real file as rebuilt. Entries are
# keyed by basename, as the manifest is.
rebuild_record_note <- function(files, path = rebuild_record_path(), now = Sys.time(),
                                data_dir = if (exists("WEB_DATA_DIR")) WEB_DATA_DIR else NA_character_) {
  tryCatch({
    if (is.na(data_dir) || !dir.exists(data_dir)) stop("published data folder unknown")
    keep <- .rebuild_record_dir(dirname(files)) == .rebuild_record_dir(data_dir)
    if (!all(keep)) message(sprintf(">>> [REBUILD RECORD] not noted (outside the published data folder): %s",
                                    paste(basename(files[!keep]), collapse = ", ")))
    files <- files[keep]
    if (!length(files)) return(invisible(FALSE))
    r <- rebuild_record_read(path)
    entries <- if (is.null(r) || !rebuild_record_is_for(r, data_dir)) list() else r$files
    stamp <- format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    for (f in unique(basename(files))) entries[[f]] <- stamp
    entries <- entries[order(names(entries))]
    write_json_atomic(list(schema_version = REBUILD_RECORD_SCHEMA_VERSION,
                           data_dir = normalizePath(data_dir, winslash = "/", mustWork = FALSE), files = entries),
                      path, auto_unbox = TRUE, pretty = TRUE, null = "null")
    message(sprintf(">>> [REBUILD RECORD] noted %s at %s", paste(unique(basename(files)), collapse = ", "), stamp))
    invisible(TRUE)
  }, error = function(e) {
    # ">>> [WARN]" is the shape publish gate assertion D reports.
    message(sprintf(">>> [WARN] rebuild record: not updated for %s (%s)",
                    paste(basename(files), collapse = ", "), conditionMessage(e)))
    invisible(FALSE)
  })
}
