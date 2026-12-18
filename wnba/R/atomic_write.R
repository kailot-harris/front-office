# ==============================================================================
# R/atomic_write.R - write a file so that a failed write never damages it
# (WNBA_analytics#385; ported from NBA_analytics#514 / NBA_analytics#522)
#
# On 2026-12-11 the NBA scheduler's disk filled during a run. saveRDS(),
# write_json(), writeLines() and write.csv() open their target, empty it and
# then write, so every write that died part way left a 0-byte or cut-off file
# where the good one had been. R also reports a failed final flush only as the
# warning "Problem closing connection", so a stage can print "OK wrote" for a
# broken file. This repo writes the same way, so it has the same exposure.
#
# write_atomic() fixes both:
#   1. the writer writes to a temp file in the target's own folder (same drive,
#      so the rename is a move, not a copy). The temp name starts with "." and
#      ends in ".tmp", so neither the backup script's name patterns nor the web
#      publish pick it up;
#   2. any warning raised while writing (including "Problem closing
#      connection") is turned into an error;
#   3. the temp file must be non-empty and must read back (readRDS for .rds,
#      jsonlite::fromJSON for .json, read.csv for .csv, a non-empty readLines
#      with no NUL bytes for anything else);
#   4. for an append-only target (append_only = TRUE) the new file may not have
#      fewer rows than the file it replaces, unless the caller passes min_rows,
#      the row count it expects after removing rows on purpose. An existing
#      target that cannot be read is never overwritten: restore it from backup;
#   5. the temp file is renamed over the target, and a failed rename is an
#      error. There is no file.copy() fallback.
# On any failure the temp file is deleted, the target is left byte-identical
# and the call stops with an error naming the target.
#
# Loaded by config.R; files that can run without config.R source it themselves.
# New writers of cache/, data/history/ and web/public/data/ files should use
# these functions.
# ==============================================================================

# Which read-back check a path gets when check = "auto".
.aw_kind_from_path <- function(path) {
  ext <- tolower(tools::file_ext(path))
  if (ext %in% c("rds", "json", "csv")) ext else "lines"
}

# Turn every warning raised by expr into an error.
.aw_strict <- function(expr) {
  withCallingHandlers(expr, warning = function(w) {
    stop(conditionMessage(w), call. = FALSE)
  })
}

# Read a written file back; returns the object (errors if it cannot be read).
.aw_read_back <- function(path, kind) {
  .aw_strict(switch(kind,
    rds   = readRDS(path),
    json  = jsonlite::fromJSON(path, simplifyVector = FALSE),
    csv   = utils::read.csv(path, stringsAsFactors = FALSE, check.names = FALSE),
    lines = {
      # A cut-off write on a full disk can leave NUL padding; text never has it.
      bytes <- readBin(path, what = "raw", n = file.info(path)$size)
      if (any(bytes == as.raw(0))) stop("the file contains NUL bytes", call. = FALSE)
      readLines(path, warn = FALSE)
    },
    none  = TRUE
  ))
}

# Default row count of a read-back object: rows of a data frame, else length.
.aw_rows <- function(obj) if (is.data.frame(obj)) nrow(obj) else length(obj)

# Close any connection the writer left open on the temp file (a writer that
# stops part way leaves its connection open, and Windows then cannot delete the
# file).
.aw_close_leaked <- function(before, tmp) {
  now <- getAllConnections()
  tmp_norm <- normalizePath(tmp, winslash = "/", mustWork = FALSE)
  for (n in setdiff(now, before)) {
    if (n <= 2L) next
    con <- tryCatch(getConnection(n), error = function(e) NULL)
    if (is.null(con)) next
    desc <- tryCatch(summary(con)$description, error = function(e) "")
    if (identical(normalizePath(desc, winslash = "/", mustWork = FALSE), tmp_norm)) {
      try(suppressWarnings(close(con)), silent = TRUE)
    }
  }
}

#' Write a file atomically through `writer`.
#'
#' @param path        target file.
#' @param writer      function(tmp) that writes the whole file to `tmp`.
#' @param check       read-back check: "auto" (by extension), "rds", "json",
#'                    "csv", "lines" or "none" (size check only).
#' @param append_only TRUE for files that only ever gain rows (the prediction
#'                    log, the forecast ledger, the ratings history): refuse a
#'                    new file with fewer rows than the existing one.
#' @param min_rows    only for a caller that removes rows ON PURPOSE: the row
#'                    count it expects. With append_only = TRUE it replaces the
#'                    comparison with the existing file; the new file must still
#'                    have at least this many rows.
#' @param count_rows  optional function(obj) giving the row count of a read-back
#'                    object (default: nrow of a data frame, else length).
#' @return invisible(path). Stops, leaving the target unchanged, on any failure.
write_atomic <- function(path, writer,
                         check = c("auto", "rds", "json", "csv", "lines", "none"),
                         append_only = FALSE, min_rows = NULL, count_rows = NULL) {
  check <- match.arg(check)
  if (identical(check, "auto")) check <- .aw_kind_from_path(path)
  if (!is.function(writer)) stop("write_atomic: `writer` must be a function(tmp)", call. = FALSE)
  if (is.null(count_rows)) count_rows <- .aw_rows

  fail <- function(why) {
    stop(sprintf("atomic write of %s failed: %s. The existing file was left unchanged.",
                 path, why), call. = FALSE)
  }

  dir <- dirname(path)
  if (!dir.exists(dir)) dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  if (!dir.exists(dir)) fail(sprintf("folder %s does not exist and could not be created", dir))

  tmp <- tempfile(pattern = paste0(".", basename(path), "."), tmpdir = dir, fileext = ".tmp")
  cons_before <- getAllConnections()
  on.exit({
    .aw_close_leaked(cons_before, tmp)
    if (file.exists(tmp)) unlink(tmp, force = TRUE)
  }, add = TRUE)

  # 1-2. Write to the temp file; a warning (e.g. "Problem closing connection")
  #      counts as a failure.
  err <- tryCatch({ .aw_strict(writer(tmp)); NULL }, error = function(e) conditionMessage(e))
  if (!is.null(err)) fail(sprintf("writer error: %s", err))

  # 3. The temp file must exist, be non-empty and read back.
  size <- file.info(tmp)$size
  if (is.na(size)) fail("the writer did not create the temp file")
  if (size <= 0) fail("the temp file is empty (0 bytes)")
  obj <- tryCatch(.aw_read_back(tmp, check), error = function(e) e)
  if (inherits(obj, "error")) {
    fail(sprintf("the temp file does not read back as %s (%s)", check, conditionMessage(obj)))
  }
  if (identical(check, "lines") && length(obj) == 0L) fail("the temp file reads back as no lines")

  # 4. Append-only targets may not lose rows by accident.
  if (isTRUE(append_only)) {
    n_new <- count_rows(obj)
    if (!is.null(min_rows)) {
      if (n_new < min_rows) {
        fail(sprintf("append-only file would have %d rows, fewer than the %d the caller expects",
                     n_new, as.integer(min_rows)))
      }
    } else if (file.exists(path)) {
      n_old <- tryCatch(count_rows(.aw_read_back(path, if (identical(check, "none")) "lines" else check)),
                        error = function(e) e)
      if (inherits(n_old, "error")) {
        fail(sprintf(paste0("the existing append-only file cannot be read (%s), so its row count ",
                            "cannot be compared; restore it from a backup instead of overwriting it"),
                     conditionMessage(n_old)))
      }
      if (n_new < n_old) {
        fail(sprintf("append-only file would shrink from %d to %d rows", n_old, n_new))
      }
    }
  }

  # 5. Move into place; a failed rename is an error.
  ok <- tryCatch(file.rename(tmp, path), warning = function(w) FALSE, error = function(e) FALSE)
  if (!isTRUE(ok)) fail(sprintf("could not rename the temp file %s over it", basename(tmp)))
  invisible(path)
}

# Every wrapper below force()s its data argument before write_atomic() runs.
# R arguments are lazy: without force() the payload expression would first be
# evaluated inside .aw_strict(), so a harmless warning raised while computing
# it (not while writing) would fail the write. Forced first, such a warning is
# printed as usual and only warnings from the writer itself fail the write.

#' saveRDS(x, path) through write_atomic(). `writer(x, tmp)` is a test seam.
write_rds_atomic <- function(x, path, append_only = FALSE, min_rows = NULL,
                             writer = function(x, tmp) saveRDS(x, tmp)) {
  force(x)
  write_atomic(path, function(tmp) writer(x, tmp), check = "rds",
               append_only = append_only, min_rows = min_rows)
}

#' jsonlite::write_json(x, path, ...) through write_atomic(). `...` goes to
#' write_json (pretty, auto_unbox, na, null, digits, ...).
write_json_atomic <- function(x, path, ..., append_only = FALSE, min_rows = NULL,
                              count_rows = NULL,
                              writer = function(x, tmp, ...) jsonlite::write_json(x, tmp, ...)) {
  force(x)
  write_atomic(path, function(tmp) writer(x, tmp, ...), check = "json",
               append_only = append_only, min_rows = min_rows, count_rows = count_rows)
}

#' writeLines(text, path, useBytes = useBytes) through write_atomic(). A .json
#' path is read back as JSON; anything else must read back as at least one line.
write_lines_atomic <- function(text, path, useBytes = FALSE, check = "auto",
                               append_only = FALSE, min_rows = NULL, count_rows = NULL,
                               writer = function(text, tmp) writeLines(text, tmp, useBytes = useBytes)) {
  force(text)
  write_atomic(path, function(tmp) writer(text, tmp), check = check,
               append_only = append_only, min_rows = min_rows, count_rows = count_rows)
}

#' utils::write.csv(df, path, row.names = row.names, na = na) through write_atomic().
write_csv_atomic <- function(df, path, row.names = FALSE, na = "NA",
                             append_only = FALSE, min_rows = NULL,
                             writer = function(df, tmp) utils::write.csv(df, tmp, row.names = row.names, na = na)) {
  force(df)
  write_atomic(path, function(tmp) writer(df, tmp), check = "csv",
               append_only = append_only, min_rows = min_rows)
}

#' Write the prediction log's .rds and its .csv copy as a pair. The .rds is the
#' log; the .csv is written only after the .rds is safely in place, so a failed
#' .rds write leaves both files as they were. The row-count check runs on the
#' .rds (the .csv holds the same rows, so it is not counted a second time).
#'
#' @param csv_path NULL to write the .rds only.
#' @param min_rows see write_atomic(); pass it only where rows are removed on purpose.
write_rds_csv_pair_atomic <- function(df, rds_path, csv_path = NULL,
                                      append_only = TRUE, min_rows = NULL,
                                      rds_writer = function(x, tmp) saveRDS(x, tmp)) {
  force(df)
  write_rds_atomic(df, rds_path, append_only = append_only, min_rows = min_rows,
                   writer = rds_writer)
  if (!is.null(csv_path)) write_csv_atomic(df, csv_path, row.names = FALSE, na = "")
  invisible(rds_path)
}
