# ==============================================================================
# tools/research_store/core.R -- research data store, sport-neutral core
#
# Library only (defines functions, runs nothing). Shared word for word by every
# sport's store; a sport file (tools/research_store/store.R) sources it first
# and then provides the sport's hosts, planners, validators and attribution
# through the interface in RS_SPORT_INTERFACE (checked by
# rs_check_sport_interface()). This file names no sport, source, host, endpoint,
# column or season: tests/testthat/test-research-store-core.R fails if it does.
# See docs/research/research_store.md, section "Core and sport file".
#
# Holds: store root, writer lock, manifest and failed list, checked rename, HTTP
# with a host allow-list, backoff, pause and cap limits, run windows, the paced
# fetcher, the copy loop of seeding from a local folder, derived-table currency
# (input hashes and meta), and the per-study approval check on GitHub.
#
# Writes go only under the store root (FO_RESEARCH_STORE), never into cache/,
# data/ or web/public/data/, so R/atomic_write.R (which loads with config.R) is
# not used. Raw files, derived tables and failed.csv are written to a temp file
# and renamed (rs_commit). Not atomic: manifest.csv lines (one append each; a
# partial last line is repaired at the next start) and the lock's owner.txt.
# ==============================================================================

# What a sport file must define before any core function is called. Core
# functions look these up by name when they run.
RS_SPORT_INTERFACE <- c(
  "RS_SPORT",            # default sport folder under the store root
  "RS_SCRIPT_VERSION",   # written to every manifest line and derived meta
  "RS_USER_AGENT",       # sent with every request
  "RS_ALLOWED_HOSTS",    # the only hosts http_get_curl() will contact
  "RS_ATTRIBUTION",      # named list: attribution text per source
  "validate_body",       # function(source, body, rel_path): NULL if good, else the reason
  "rs_attribution",      # function(source, body): attribution for a manifest line
  "rs_not_yet",          # function(p, status, this_year): TRUE if "not published yet"
  "rs_seed_source_path") # function(src, p): where plan row p sits in a local copy

# A sport file must also NOT redefine any name this file defines (constants
# such as RS_MAX_CAP or RS_NO_RUN_WINDOWS, or any function), and must call
# rs_check_approval_gh() (or pass it as `approve`) for any per-study request:
# the core does not enforce approval by itself.

# Stops naming every interface name the sport file has not defined, then every
# one of the wrong kind, before any request can be made.
rs_check_sport_interface <- function(env = parent.frame()) {
  miss <- RS_SPORT_INTERFACE[!vapply(RS_SPORT_INTERFACE, exists, TRUE, envir = env, inherits = FALSE)]
  if (length(miss)) stop("research store sport file lacks: ", paste(miss, collapse = ", "), call. = FALSE)
  v <- function(n) get(n, envir = env, inherits = FALSE)
  one_string <- function(x) is.character(x) && length(x) == 1L && !is.na(x) && nzchar(x)
  ok <- c(
    RS_SPORT = one_string(v("RS_SPORT")),
    RS_SCRIPT_VERSION = one_string(v("RS_SCRIPT_VERSION")),
    RS_USER_AGENT = one_string(v("RS_USER_AGENT")),
    RS_ALLOWED_HOSTS = is.character(v("RS_ALLOWED_HOSTS")) && length(v("RS_ALLOWED_HOSTS")) > 0L &&
      !anyNA(v("RS_ALLOWED_HOSTS")) && all(nzchar(v("RS_ALLOWED_HOSTS"))),
    RS_ATTRIBUTION = is.list(v("RS_ATTRIBUTION")) && length(v("RS_ATTRIBUTION")) > 0L &&
      !is.null(names(v("RS_ATTRIBUTION"))) && all(nzchar(names(v("RS_ATTRIBUTION")))) &&
      all(vapply(v("RS_ATTRIBUTION"), one_string, TRUE)),
    validate_body = is.function(v("validate_body")), rs_attribution = is.function(v("rs_attribution")),
    rs_not_yet = is.function(v("rs_not_yet")), rs_seed_source_path = is.function(v("rs_seed_source_path")))
  if (!all(ok)) stop("research store sport file has the wrong kind of: ", paste(names(ok)[!ok], collapse = ", "),
                     " (strings: one non-empty string; hosts: non-empty strings; attribution: named list of strings;",
                     " the rest: functions)", call. = FALSE)
  invisible(TRUE)
}

RS_MIN_PAUSE <- 2
RS_MAX_CAP <- 200L
RS_TRANSIENT_RUNS_TO_PERMANENT <- 3L   # a file failing in this many runs stops being retried

MANIFEST_COLS <- c("sport", "source", "season", "rel_path", "url", "fetched_at_utc",
                   "bytes", "sha256", "script_version", "http_status", "attribution", "origin")
FAILED_COLS <- c("rel_path", "url", "source", "season", "last_status", "reason", "runs_failed",
                 "permanent", "last_at_utc")

`%||%` <- function(a, b) if (is.null(a)) b else a
rs_now <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

# Checked rename: temp file -> target, renamed straight over the old file (R's
# file.rename replaces an existing target on Windows and Unix), so there is no
# moment without a target. Only if that rename fails is the old file moved to
# <dest>.old first; it is put back if the second rename fails too, and
# rs_restore_old() puts it back after a kill between the two renames.
rs_commit <- function(tmp, dest, rename = function(a, b) suppressWarnings(file.rename(a, b))) {
  if (!file.exists(tmp)) stop("temp file missing: ", tmp)
  if (rename(tmp, dest)) return(invisible(dest))   # failure handled below
  if (!file.exists(dest)) { unlink(tmp); stop("could not rename onto ", dest) }
  old <- paste0(dest, ".old")
  if (!rename(dest, old)) { unlink(tmp); stop("could not replace ", dest) }
  if (!rename(tmp, dest)) {
    back <- isTRUE(rename(old, dest)); unlink(tmp)
    stop("could not rename onto ", dest, if (back) "" else paste0("; the old file is kept as ", old,
                                                                   " and is put back at the next start"))
  }
  unlink(old)
  invisible(dest)
}

# After a kill between the two renames of the fallback path: target missing,
# <dest>.old present. Puts the old file back. TRUE if it did.
rs_restore_old <- function(dest) {
  old <- paste0(dest, ".old")
  if (file.exists(dest) || !file.exists(old)) return(FALSE)
  isTRUE(file.rename(old, dest))
}

# Text of a response body for checks: NUL bytes dropped (rawToChar() stops on
# them), and matching done on bytes, so no body can raise an error here.
rs_raw_text <- function(b) rawToChar(b[b != as.raw(0L)])

# ---- store root -----------------------------------------------------------------

rs_git_toplevel <- function(path) {
  p <- normalizePath(path, winslash = "/", mustWork = FALSE)
  repeat {
    if (file.exists(file.path(p, ".git"))) return(p)
    parent <- dirname(p)
    if (identical(parent, p)) return(NULL)
    p <- parent
  }
}

# Root of the store: FO_RESEARCH_STORE, no default. Refuses any path inside a git
# checkout or worktree (checked before anything is created).
research_store_root <- function(root = Sys.getenv("FO_RESEARCH_STORE"), create = FALSE) {
  if (!nzchar(root))
    stop("FO_RESEARCH_STORE is not set. Point it at the research store folder ",
         "(outside every git checkout); see docs/research/research_store.md.", call. = FALSE)
  repo <- rs_git_toplevel(root)
  if (!is.null(repo))
    stop("research store path is inside a git checkout or worktree (", repo, "): ", root,
         ". Use a folder outside every checkout.", call. = FALSE)
  if (create) dir.create(root, recursive = TRUE, showWarnings = FALSE)
  if (!dir.exists(root)) stop("research store not found: FO_RESEARCH_STORE=", root, call. = FALSE)
  normalizePath(root, winslash = "/")
}

rs_sport_dir <- function(root, sport = RS_SPORT) file.path(root, sport)

# ---- single-writer lock inside the store ------------------------------------------

# Folder lock <store>/<sport>/.writer-lock holding owner.txt (tag, pid, time).
# A lock older than `stale_hours` is treated as left behind by a killed run and
# taken over. Returns the tag, or NULL when another live run holds it.
rs_lock_acquire <- function(root, sport = RS_SPORT, stale_hours = 6, tag = NULL) {
  d <- file.path(rs_sport_dir(root, sport), ".writer-lock")
  dir.create(dirname(d), recursive = TRUE, showWarnings = FALSE)
  tag <- tag %||% sprintf("rs-%d-%s", Sys.getpid(), format(Sys.time(), "%Y%m%dT%H%M%OS3"))
  if (!dir.create(d, showWarnings = FALSE)) {
    age <- as.numeric(difftime(Sys.time(), file.mtime(d), units = "hours"))
    if (is.na(age) || age < stale_hours) return(NULL)
    unlink(d, recursive = TRUE)
    if (!dir.create(d, showWarnings = FALSE)) return(NULL)
  }
  wrote <- tryCatch({ writeLines(c(tag, rs_now()), file.path(d, "owner.txt")); TRUE }, error = function(e) FALSE,
                    warning = function(w) FALSE)
  if (!wrote) { unlink(d, recursive = TRUE); stop("could not write the store lock's owner.txt in ", d, call. = FALSE) }
  tag
}

rs_lock_release <- function(root, tag, sport = RS_SPORT) {
  d <- file.path(rs_sport_dir(root, sport), ".writer-lock")
  f <- file.path(d, "owner.txt")
  if (file.exists(f) && identical(readLines(f, n = 1L, warn = FALSE), tag)) unlink(d, recursive = TRUE)
  invisible(TRUE)
}

# ---- manifest -------------------------------------------------------------------

manifest_path <- function(root, sport = RS_SPORT) file.path(rs_sport_dir(root, sport), "manifest.csv")

rs_empty_df <- function(cols) as.data.frame(setNames(replicate(length(cols), character(0), simplify = FALSE), cols),
                                            stringsAsFactors = FALSE)

read_manifest <- function(root, sport = RS_SPORT) {
  p <- manifest_path(root, sport)
  if (!file.exists(p) || file.size(p) == 0) return(rs_empty_df(MANIFEST_COLS))
  m <- utils::read.csv(p, colClasses = "character", stringsAsFactors = FALSE)
  # No store was filled before `origin` was added; a manifest without it is
  # refused rather than appended to with a different column count.
  if (!identical(names(m), MANIFEST_COLS))
    stop("manifest columns differ from this version's (", paste(MANIFEST_COLS, collapse = ","), "): ", p, call. = FALSE)
  m
}

# One CSV line, written with a single writeBin call on an append connection.
rs_csv_line <- function(row, cols) {
  q <- function(x) paste0('"', gsub('"', '""', as.character(x), fixed = TRUE), '"')
  paste0(paste(vapply(cols, function(k) q(row[[k]] %||% ""), ""), collapse = ","), "\n")
}

rs_append_line <- function(path, row, cols) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  if (!file.exists(path) || file.size(path) == 0)
    writeBin(charToRaw(paste0(paste0('"', cols, '"', collapse = ","), "\n")), path)
  con <- file(path, open = "ab"); on.exit(close(con))
  writeBin(charToRaw(rs_csv_line(row, cols)), con)
}

append_manifest <- function(root, row, sport = RS_SPORT) rs_append_line(manifest_path(root, sport), row, MANIFEST_COLS)

# A run killed mid-append can leave a last line without its newline. Drop that
# partial line (its file is refetched). Also puts back manifest.csv.old (see
# rs_commit). Returns TRUE if a repair was made.
repair_manifest <- function(root, sport = RS_SPORT) {
  p <- manifest_path(root, sport)
  restored <- rs_restore_old(p)
  if (!file.exists(p) || file.size(p) == 0) return(restored)
  b <- readBin(p, "raw", file.size(p))
  if (b[length(b)] == as.raw(10L)) return(restored)
  nl <- which(b == as.raw(10L))
  keep <- if (length(nl)) b[seq_len(max(nl))] else raw(0)
  tmp <- paste0(p, ".part"); writeBin(keep, tmp); rs_commit(tmp, p)
  TRUE
}

# A file is done when the manifest lists it and the bytes on disk still match;
# with verify = TRUE its SHA-256 must match too (a mismatch is refetched).
manifest_done <- function(root, man, sport = RS_SPORT, verify = FALSE) {
  if (!nrow(man)) return(character(0))
  man <- man[!duplicated(man$rel_path, fromLast = TRUE), , drop = FALSE]
  paths <- file.path(rs_sport_dir(root, sport), man$rel_path)
  ok <- file.exists(paths) & file.size(paths) == as.numeric(man$bytes)
  if (verify) ok[ok] <- vapply(which(ok), function(i)
    identical(digest::digest(file = paths[i], algo = "sha256"), man$sha256[i]), TRUE)
  man$rel_path[ok]
}

# ---- failed-file list -------------------------------------------------------------

failed_path <- function(root, sport = RS_SPORT) file.path(rs_sport_dir(root, sport), "failed.csv")

read_failed <- function(root, sport = RS_SPORT) {
  p <- failed_path(root, sport)
  if (!file.exists(p) || file.size(p) == 0) return(rs_empty_df(FAILED_COLS))
  utils::read.csv(p, colClasses = "character", stringsAsFactors = FALSE)
}

# Records one failure for this run (counted once per run per file). Permanent
# when the failure is permanent by nature (redirect, 4xx other than 429/403) or the file has now failed in RS_TRANSIENT_RUNS_TO_PERMANENT runs.
# `count = FALSE` (a season not published yet) records it without counting the run.
record_failure <- function(root, p, status, reason, permanent, sport = RS_SPORT, count = TRUE) {
  f <- read_failed(root, sport)
  i <- match(p$rel_path, f$rel_path)
  prev <- if (is.na(i)) 0L else as.integer(f$runs_failed[i])
  runs <- prev + if (count) 1L else 0L
  perm <- isTRUE(permanent) || (count && runs >= RS_TRANSIENT_RUNS_TO_PERMANENT)
  row <- data.frame(rel_path = p$rel_path, url = p$url, source = p$source, season = as.character(p$season),
                    last_status = as.character(status), reason = reason, runs_failed = as.character(runs),
                    permanent = as.character(perm), last_at_utc = rs_now(), stringsAsFactors = FALSE)
  f <- if (is.na(i)) rbind(f, row) else { f[i, ] <- row; f }
  p_out <- failed_path(root, sport); tmp <- paste0(p_out, ".part")
  dir.create(dirname(p_out), recursive = TRUE, showWarnings = FALSE)
  utils::write.csv(f, tmp, row.names = FALSE); rs_commit(tmp, p_out)
  perm
}

clear_failure <- function(root, rel_path, sport = RS_SPORT) {
  f <- read_failed(root, sport)
  if (!rel_path %in% f$rel_path) return(invisible(FALSE))
  f <- f[f$rel_path != rel_path, , drop = FALSE]
  p_out <- failed_path(root, sport); tmp <- paste0(p_out, ".part")
  utils::write.csv(f, tmp, row.names = FALSE); rs_commit(tmp, p_out)
  invisible(TRUE)
}

permanent_failures <- function(root, sport = RS_SPORT) {
  f <- read_failed(root, sport); f$rel_path[f$permanent == "TRUE"]
}

# ---- HTTP ---------------------------------------------------------------------

rs_host <- function(url) sub("^https?://([^/:]+).*$", "\\1", url)

# Real HTTP layer. Redirects are not followed (a 3xx is a permanent failure), so
# no request can leave the allowed hosts (RS_ALLOWED_HOSTS). Returns list(status, body = raw,
# error = NULL|message, retry_after = header value or NULL). `fetch` is the curl
# call, replaceable so tests can prove no request is made.
http_get_curl <- function(url, timeout = 60, fetch = function(u, h) curl::curl_fetch_memory(u, handle = h)) {
  if (!rs_host(url) %in% RS_ALLOWED_HOSTS)
    return(list(status = NA_integer_, body = raw(0), error = paste("host not allowed:", rs_host(url))))
  h <- curl::new_handle(useragent = RS_USER_AGENT, timeout = timeout, followlocation = FALSE)
  r <- tryCatch(fetch(url, h), error = function(e) e)
  if (inherits(r, "error")) return(list(status = NA_integer_, body = raw(0), error = conditionMessage(r)))
  hd <- curl::parse_headers_list(r$headers)
  list(status = as.integer(r$status_code), body = r$content, error = NULL, retry_after = hd[["retry-after"]])
}

rs_rel <- function(source, season, file) file.path("raw", source, season, file)

# ---- per-study approval on GitHub --------------------------------------------------

RS_APPROVAL_OWNER <- "kailot-harris"     # the repository owner, whose comment is the approval

# gh CLI call: parsed JSON, or an error (offline, not signed in, not found).
# Always github.com, 30 s timeout. The `gh` found on PATH is trusted as found.
rs_gh_api <- function(path) {
  out <- suppressWarnings(system2("gh", c("api", "--hostname", "github.com", shQuote(path)),
                                  stdout = TRUE, stderr = FALSE, timeout = 30))
  st <- attr(out, "status")
  if (!is.null(st) && st != 0L) stop("gh api ", path, " failed (offline, not signed in, timed out, or not found)", call. = FALSE)
  jsonlite::parse_json(paste(out, collapse = "\n"))
}

# A request file, read once: its bytes are hashed and the same bytes parsed.
# `missing_msg` is the error when no file is given (the sport file words it).
rs_read_request_bytes <- function(request_file, missing_msg) {
  if (is.null(request_file) || !file.exists(request_file)) stop(missing_msg, call. = FALSE)
  raw <- readBin(request_file, "raw", file.size(request_file))
  if (any(raw == as.raw(0L))) stop("study request contains NUL bytes", call. = FALSE)
  list(rows = utils::read.csv(text = rawToChar(raw), colClasses = "character", stringsAsFactors = FALSE),
       sha256 = digest::digest(raw, algo = "sha256", serialize = FALSE))
}

# The line the owner posts to approve one request file: the full SHA-256 of its
# bytes, so any change to the file needs a new approval.
rs_approval_line <- function(study, sha256) sprintf("approve study %s %s", study, sha256)

# Checks the approval record; returns "<issue> <comment url>" or stops.
# Enforced: the issue is in a repository owned by RS_APPROVAL_OWNER, it exists,
# and one of its first 100 comments is by that account and has a line equal
# (trimmed, any case) to `line`. Not enforced: edited comments, comments past
# the first 100, anyone acting with the owner's own sign-in.
rs_check_approval_gh <- function(issue, line, gh_api = rs_gh_api) {
  m <- regmatches(issue, regexec("^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)#([0-9]+)$", issue))[[1]]
  if (length(m) != 4L) stop("approval_issue must look like owner/repo#123", call. = FALSE)
  if (!identical(m[2], RS_APPROVAL_OWNER))
    stop("approval_issue must be in a repository of ", RS_APPROVAL_OWNER, call. = FALSE)
  base <- sprintf("repos/%s/%s/issues/%s", m[2], m[3], m[4])
  iss <- tryCatch(gh_api(base), error = function(e) stop("approval not verified: ", conditionMessage(e), call. = FALSE))
  if (is.null(iss$number)) stop("approval not verified: ", issue, " not found", call. = FALSE)
  com <- tryCatch(gh_api(paste0(base, "/comments?per_page=100")),
                  error = function(e) stop("approval not verified: ", conditionMessage(e), call. = FALSE))
  want <- tolower(trimws(line))
  hit <- Filter(function(c) identical(c$user$login, RS_APPROVAL_OWNER) &&
                  want %in% tolower(trimws(strsplit(c$body %||% "", "\r?\n")[[1]])), com)
  if (!length(hit)) stop(sprintf("approval not verified: no comment by %s in %s with the line \"%s\" (post that line on its own to approve this exact file)",
                                 RS_APPROVAL_OWNER, issue, line), call. = FALSE)
  paste(issue, hit[[1]]$html_url %||% "")
}

# ---- backoff ------------------------------------------------------------------------

# Seconds from a Retry-After header: only a non-negative whole number of seconds
# counts. An HTTP-date, a negative or anything else is ignored (NA), and the
# exponential delay is used instead.
rs_retry_after_secs <- function(x) {
  if (is.null(x) || length(x) != 1L || !grepl("^\\s*[0-9]+\\s*$", x)) return(NA_real_)
  as.numeric(x)
}

# Wait before retry number `attempt` (1, 2, ...): base * 2^(attempt-1) + jitter,
# capped at `ceiling`; a valid Retry-After replaces it. Never below `pause`, so
# the fixed pause holds before every request, retries included. Returns NA when
# the server asks for more than `ceiling` seconds: the caller stops the run.
backoff_delay <- function(attempt, base = 4, ceiling = 120, retry_after = NULL,
                          jitter = function() stats::runif(1, 0, 1), pause = RS_MIN_PAUSE) {
  ra <- rs_retry_after_secs(retry_after)
  if (!is.na(ra)) return(if (ra > ceiling) NA_real_ else max(pause, ra))
  max(pause, min(ceiling, base * 2^(attempt - 1) + jitter()))
}

# 3xx, and 4xx other than 429/403, are permanent: never retried.
rs_permanent_status <- function(status) !is.na(status) && status >= 300L && status < 500L

# Pause and cap limits, enforced by the library itself, not only by the CLI.
rs_check_limits <- function(pause, cap) {
  if (!is.numeric(pause) || length(pause) != 1L || is.na(pause) || pause < RS_MIN_PAUSE)
    stop(sprintf("pause must be at least %g seconds", RS_MIN_PAUSE), call. = FALSE)
  if (!is.numeric(cap) || length(cap) != 1L || is.na(cap) || cap < 0 || cap > RS_MAX_CAP)
    stop(sprintf("cap must be 0-%d requests per run", RS_MAX_CAP), call. = FALSE)
  invisible(TRUE)
}

# ---- run windows ----------------------------------------------------------------------

# No-run windows (local clock): the shared compute windows. 08:30-10:00 is a fixed
# clock stand-in for "until the 09:00 pipeline has finished"; nothing here can
# see whether that pipeline is done.
RS_NO_RUN_WINDOWS <- list(c("17:45", "18:45"), c("01:45", "03:00"), c("08:30", "10:00"))

rs_minutes <- function(hhmm) { p <- as.integer(strsplit(hhmm, ":", fixed = TRUE)[[1]]); p[1] * 60L + p[2] }

in_no_run_window <- function(t = Sys.time(), windows = RS_NO_RUN_WINDOWS) {
  m <- as.integer(format(t, "%H")) * 60L + as.integer(format(t, "%M"))
  for (w in windows) if (m >= rs_minutes(w[1]) && m < rs_minutes(w[2])) return(paste(w, collapse = "-"))
  NULL
}

# Next occurrence of local clock time HH:MM after `from` (today, else tomorrow).
rs_deadline_at <- function(hhmm, from = Sys.time()) {
  if (!grepl("^([01][0-9]|2[0-3]):[0-5][0-9]$", hhmm)) stop("deadline must be HH:MM, got ", hhmm, call. = FALSE)
  d <- as.POSIXct(paste(format(from, "%Y-%m-%d"), hhmm), format = "%Y-%m-%d %H:%M", tz = "")
  if (d <= from) d <- d + 86400
  d
}

# should_stop() for run_fetch: deadline passed, or inside a no-run window.
make_should_stop <- function(deadline, clock = Sys.time, windows = RS_NO_RUN_WINDOWS) {
  function() {
    t <- clock()
    if (t >= deadline) return(sprintf("deadline %s reached", format(deadline, "%H:%M")))
    w <- in_no_run_window(t, windows)
    if (!is.null(w)) return(sprintf("no-run window %s", w))
    NULL
  }
}

# ---- the paced fetcher -------------------------------------------------------------

# Fetches `plan` rows in order. Waits `pause` seconds before every request after
# the first (retries wait max(pause, backoff)); sends at most `cap` requests,
# retries included. A transient failure (timeout, connection error, 5xx) is
# retried up to `max_retries` times. A permanent one (redirect, other 4xx) is
# never retried; a 200 with an invalid body is not retried in this run. Each failed file goes to failed.csv and the run
# moves on. Stops the run: 429 or 403 (never retried), a Retry-After above the
# ceiling, `max_consec_errors` failed files in a row, or `should_stop()` returning
# a reason (deadline, no-run window). A failed response is never written; a good
# one goes to `<file>.part`, is renamed over the target, then gets its manifest line.
run_fetch <- function(root, plan, http_get = http_get_curl, sleep = Sys.sleep,
                      pause = RS_MIN_PAUSE, cap = RS_MAX_CAP, max_consec_errors = 5L, sport = RS_SPORT,
                      max_retries = 3L, backoff_base = 4, backoff_ceiling = 120,
                      jitter = function() stats::runif(1, 0, 1), should_stop = function() NULL,
                      first_request = TRUE, now = rs_now, this_year = as.integer(format(Sys.Date(), "%Y")),
                      log = function(...) cat(..., "\n", sep = "")) {
  rs_check_limits(pause, cap)
  sent <- 0L; ok <- 0L; failed <- 0L; consec <- 0L; bytes <- 0; retries <- 0L; not_yet <- 0L
  stop_reason <- "plan done"; hard <- FALSE; halted <- FALSE
  for (i in seq_len(nrow(plan))) {
    p <- plan[i, ]
    attempt <- 0L; good <- FALSE; wait <- if (first_request && sent == 0L) 0 else pause
    last_status <- NA_integer_; problem <- NULL; permanent <- FALSE
    repeat {
      if (sent >= cap) { stop_reason <- sprintf("request cap %d reached", cap); halted <- TRUE; break }
      why <- should_stop()
      if (!is.null(why)) { stop_reason <- why; halted <- TRUE; log("[STOP] ", why); break }
      if (wait > 0) sleep(wait)
      r <- http_get(p$url)
      sent <- sent + 1L; attempt <- attempt + 1L
      last_status <- r$status %||% NA_integer_
      if (!is.na(last_status) && last_status %in% c(429L, 403L)) {
        stop_reason <- sprintf("HTTP %d from %s; stopping run", last_status, p$url)
        log("[STOP] ", stop_reason); hard <- TRUE; break
      }
      problem <- if (!is.null(r$error)) r$error
                 else if (is.na(last_status) || last_status != 200L) sprintf("HTTP %s", last_status)
                 else validate_body(p$source, r$body, p$rel_path)
      if (is.null(problem)) { good <- TRUE; break }
      permanent <- rs_permanent_status(last_status)
      bad_body <- !is.na(last_status) && last_status == 200L   # not retried now; again next run
      if (permanent || bad_body || attempt > max_retries) break
      d <- backoff_delay(attempt, backoff_base, backoff_ceiling, r$retry_after, jitter, pause)
      if (is.na(d)) {
        stop_reason <- sprintf("server asked to wait %s s (over %d s) at %s; stopping run",
                               r$retry_after, as.integer(backoff_ceiling), p$url)
        log("[STOP] ", stop_reason); hard <- TRUE; break
      }
      log(sprintf("[RETRY] %s: %s; retry %d in %.1fs", p$url, problem, attempt, d))
      retries <- retries + 1L; wait <- d
    }
    if (hard) { failed <- failed + 1L; break }
    if (halted) break
    # The rule is the sport's (rs_not_yet), the wording is fixed here: failed.csv
    # keeps this reason, and a sport file's report may read it (one greps
    # "not available yet"). Change both together.
    if (!good && rs_not_yet(p, last_status, this_year)) {
      not_yet <- not_yet + 1L
      record_failure(root, p, last_status, "not available yet (HTTP 404)", FALSE, sport, count = FALSE)
      log("[INFO] ", p$url, ": not available yet (HTTP 404); asked again next run")
      next
    }
    if (!good) {
      failed <- failed + 1L; consec <- consec + 1L
      perm <- record_failure(root, p, last_status, problem, permanent, sport)
      log("[WARN] ", p$url, ": ", problem, " after ", attempt, " attempt(s); ",
          if (perm) "marked permanent, not retried again" else "will retry next run",
          " (kept any existing file)")
      if (consec >= max_consec_errors) {
        stop_reason <- sprintf("%d consecutive failed files", consec); log("[STOP] ", stop_reason)
        hard <- TRUE; break
      }
      next
    }
    consec <- 0L
    dest <- file.path(rs_sport_dir(root, sport), p$rel_path)
    dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
    tmp <- paste0(dest, ".part")
    writeBin(r$body, tmp)
    wrote <- isTRUE(file.size(tmp) == length(r$body)) &&
      !inherits(tryCatch(rs_commit(tmp, dest), error = function(e) e), "error")
    if (!wrote) {
      unlink(tmp); failed <- failed + 1L
      log("[WARN] could not write ", dest); next
    }
    append_manifest(root, list(
      sport = sport, source = p$source, season = as.character(p$season), rel_path = p$rel_path,
      url = p$url, fetched_at_utc = now(), bytes = length(r$body),
      sha256 = digest::digest(file = dest, algo = "sha256"), script_version = RS_SCRIPT_VERSION,
      http_status = last_status, attribution = rs_attribution(p$source, r$body),
      origin = if (is.null(p$origin)) "fetched" else p$origin), sport)
    clear_failure(root, p$rel_path, sport)
    ok <- ok + 1L; bytes <- bytes + length(r$body)
  }
  list(sent = sent, ok = ok, failed = failed, retries = retries, bytes = bytes, not_yet = not_yet,
       stop_reason = stop_reason, hard_stop = hard, halted = halted)
}

# ---- seeding from a local copy: the copy loop ---------------------------------------------

# Checks a seed source folder: it exists and does not overlap the store.
# Returns its normalized path.
rs_seed_source_dir <- function(root, src) {
  if (!dir.exists(src)) stop("seed source folder not found: ", src, call. = FALSE)
  srcn <- normalizePath(src, winslash = "/"); rootn <- normalizePath(root, winslash = "/")
  if (startsWith(paste0(srcn, "/"), paste0(rootn, "/")) || startsWith(paste0(rootn, "/"), paste0(srcn, "/")))
    stop("seed source and store overlap: ", srcn, call. = FALSE)
  srcn
}

# Copies the files of `plan` from the local copy `srcn` (see rs_seed_source_dir)
# into the store: the source's bytes are read and written to new files in the
# store (no move, no link is made; a link inside the source is read through like
# any file); each file is checked with validate_body() exactly as a fetched
# one, written as .part and renamed, and gets a manifest line whose url is the
# file's usual URL, fetched_at_utc the source file's modification time (the copy
# keeps no fetch record), http_status empty and origin "seeded ... from a local
# copy". No network request is made.
rs_seed_copy <- function(root, srcn, plan, sport = RS_SPORT, should_stop = function() NULL,
                         log = function(...) cat(..., "\n", sep = "")) {
  out <- list(sent = 0L, ok = 0L, failed = 0L, missing = 0L, retries = 0L, bytes = 0, not_yet = 0L,
              stop_reason = "seed done", hard_stop = FALSE, halted = FALSE, planned = if (is.null(plan)) 0L else nrow(plan))
  for (i in seq_len(out$planned)) {
    p <- plan[i, ]
    why <- should_stop()
    if (!is.null(why)) { out$stop_reason <- why; out$halted <- TRUE; log("[STOP] ", why); break }
    f <- rs_seed_source_path(srcn, p)
    if (!file.exists(f)) { out$missing <- out$missing + 1L; log("[WARN] seed: not in the local copy: ", f); next }
    body <- readBin(f, "raw", file.size(f))
    problem <- validate_body(p$source, body, p$rel_path)
    if (!is.null(problem)) { out$failed <- out$failed + 1L; log("[WARN] seed: ", f, ": ", problem, "; not copied"); next }
    dest <- file.path(rs_sport_dir(root, sport), p$rel_path)
    dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
    tmp <- paste0(dest, ".part"); writeBin(body, tmp)
    if (!isTRUE(file.size(tmp) == length(body))) { unlink(tmp); out$failed <- out$failed + 1L; log("[WARN] seed: could not write ", dest); next }
    rs_commit(tmp, dest)
    append_manifest(root, list(
      sport = sport, source = p$source, season = as.character(p$season), rel_path = p$rel_path, url = p$url,
      fetched_at_utc = format(file.mtime(f), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), bytes = length(body),
      sha256 = digest::digest(file = dest, algo = "sha256"), script_version = RS_SCRIPT_VERSION, http_status = "",
      attribution = RS_ATTRIBUTION[[p$source]],
      origin = sprintf("seeded %s from a local copy; fetched_at_utc is the source file's modification time", rs_now())),
      sport)
    clear_failure(root, p$rel_path, sport)
    out$ok <- out$ok + 1L; out$bytes <- out$bytes + length(body)
  }
  out$failed <- out$failed + out$missing
  out
}

# ---- derived-table currency (input hashes and meta) ----------------------------------------

rs_save_derived <- function(root, table, name, x, sport = RS_SPORT) {
  d <- file.path(rs_sport_dir(root, sport), "derived", table); dir.create(d, recursive = TRUE, showWarnings = FALSE)
  tmp <- file.path(d, paste0(name, ".rds.part")); saveRDS(x, tmp)
  rs_commit(tmp, file.path(d, paste0(name, ".rds")))
}

# SHA-256 of the raw inputs as the manifest records them (latest line per file).
rs_input_hashes <- function(root, rels, sport = RS_SPORT) {
  man <- read_manifest(root, sport)
  man <- man[!duplicated(man$rel_path, fromLast = TRUE), , drop = FALSE]
  setNames(man$sha256[match(rels, man$rel_path)], rels)
}

# SHA-256 of the bytes on disk. Stops if they differ from the manifest: a table
# is never built from a file the manifest does not describe.
rs_disk_hashes <- function(root, rels, sport = RS_SPORT) {
  h <- vapply(rels, function(r) digest::digest(file = file.path(rs_sport_dir(root, sport), r), algo = "sha256"), "")
  m <- rs_input_hashes(root, rels, sport)
  bad <- rels[is.na(m) | m != h]
  if (length(bad)) stop("raw file(s) differ from their manifest line (run with --verify): ",
                        paste(bad, collapse = ", "), call. = FALSE)
  setNames(h, rels)
}

# Is a derived table current? Its recorded inputs equal the manifest's hashes
# for those files and this script version. Cheap (no hashing of raw files).
rs_derived_current <- function(root, name, sport = RS_SPORT) {
  meta <- rs_read_meta(root, name, sport)
  if (is.null(meta)) return(FALSE)
  rels <- setdiff(names(meta$inputs), "script")
  identical(unname(meta$inputs[["script"]]), RS_SCRIPT_VERSION) &&
    identical(unname(meta$inputs[rels]), unname(rs_input_hashes(root, rels, sport)))
}

rs_meta_path <- function(root, name, sport = RS_SPORT) file.path(rs_sport_dir(root, sport), "derived", "meta", paste0(name, ".rds"))
rs_read_meta <- function(root, name, sport = RS_SPORT) {
  f <- rs_meta_path(root, name, sport)
  if (file.exists(f)) tryCatch(readRDS(f), error = function(e) NULL) else NULL
}
