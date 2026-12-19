# ==============================================================================
# tools/research_store/store.R -- MLB-Analytics#308 research data store
#
# Library only (defines functions, runs nothing). Paced, resumable fetcher,
# per-file manifest, failed-file list, derived tables, read-only loader and
# completeness report for the store described in docs/research/research_store.md.
# History comes from Retrosheet plus the Chadwick register. The MLB Stats API is
# per-study only (an owner-approved request file of at most 100 requests): its
# notice permits only individual, non-commercial, non-bulk use.
#
# Not sourced by the daily pipeline, the site build or any scheduled entrypoint.
# Needs: jsonlite, digest, curl (curl only for real HTTP; tests inject a fake).
#
# Writes go only under the store root (FO_RESEARCH_STORE), never into cache/,
# data/ or web/public/data/, so R/atomic_write.R (which loads with config.R) is
# not used. Raw files, derived tables, failed.csv, completeness.csv and
# last_run.json are written to a temp file and renamed (rs_commit). Not atomic:
# manifest.csv lines (one append each; a partial last line is repaired at the
# next start), the run log, the lock's owner.txt and a study's provenance_file.
# ==============================================================================

RS_SCRIPT_VERSION <- "research_store/2.3.0"
RS_USER_AGENT <- paste0(
  "front-office-research-store/2.3 (historical research data, paced; ",
  "https://github.com/kailot-harris/MLB-Analytics/issues/308)")
RS_STATSAPI <- "https://statsapi.mlb.com/api/v1"
RS_ALLOWED_HOSTS <- c("statsapi.mlb.com", "www.retrosheet.org", "raw.githubusercontent.com")
RS_MIN_PAUSE <- 2
RS_MAX_CAP <- 200L
RS_TRANSIENT_RUNS_TO_PERMANENT <- 3L   # a file failing in this many runs stops being retried

RS_ATTRIBUTION <- list(
  statsapi = paste(
    "Data from the MLB Stats API (statsapi.mlb.com), copyright MLB Advanced Media, L.P.;",
    "use subject to the terms at http://gdx.mlb.com/components/copyright.txt"),
  retrosheet = paste(
    "The information used here was obtained free of charge from and is copyrighted",
    "by Retrosheet. Interested parties may contact Retrosheet at \"www.retrosheet.org\"."),
  chadwick = paste(
    "Chadwick Baseball Bureau register (github.com/chadwickbureau/register),",
    "Open Data Commons Attribution License (ODC-By)")   # version not stated: licence text not yet read
)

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

rs_sport_dir <- function(root, sport = "mlb") file.path(root, sport)

# ---- single-writer lock inside the store ------------------------------------------

# Folder lock <store>/<sport>/.writer-lock holding owner.txt (tag, pid, time).
# A lock older than `stale_hours` is treated as left behind by a killed run and
# taken over. Returns the tag, or NULL when another live run holds it.
rs_lock_acquire <- function(root, sport = "mlb", stale_hours = 6, tag = NULL) {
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

rs_lock_release <- function(root, tag, sport = "mlb") {
  d <- file.path(rs_sport_dir(root, sport), ".writer-lock")
  f <- file.path(d, "owner.txt")
  if (file.exists(f) && identical(readLines(f, n = 1L, warn = FALSE), tag)) unlink(d, recursive = TRUE)
  invisible(TRUE)
}

# ---- manifest -------------------------------------------------------------------

manifest_path <- function(root, sport = "mlb") file.path(rs_sport_dir(root, sport), "manifest.csv")

rs_empty_df <- function(cols) as.data.frame(setNames(replicate(length(cols), character(0), simplify = FALSE), cols),
                                            stringsAsFactors = FALSE)

read_manifest <- function(root, sport = "mlb") {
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

append_manifest <- function(root, row, sport = "mlb") rs_append_line(manifest_path(root, sport), row, MANIFEST_COLS)

# A run killed mid-append can leave a last line without its newline. Drop that
# partial line (its file is refetched). Also puts back manifest.csv.old (see
# rs_commit). Returns TRUE if a repair was made.
repair_manifest <- function(root, sport = "mlb") {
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
manifest_done <- function(root, man, sport = "mlb", verify = FALSE) {
  if (!nrow(man)) return(character(0))
  man <- man[!duplicated(man$rel_path, fromLast = TRUE), , drop = FALSE]
  paths <- file.path(rs_sport_dir(root, sport), man$rel_path)
  ok <- file.exists(paths) & file.size(paths) == as.numeric(man$bytes)
  if (verify) ok[ok] <- vapply(which(ok), function(i)
    identical(digest::digest(file = paths[i], algo = "sha256"), man$sha256[i]), TRUE)
  man$rel_path[ok]
}

# ---- failed-file list -------------------------------------------------------------

failed_path <- function(root, sport = "mlb") file.path(rs_sport_dir(root, sport), "failed.csv")

read_failed <- function(root, sport = "mlb") {
  p <- failed_path(root, sport)
  if (!file.exists(p) || file.size(p) == 0) return(rs_empty_df(FAILED_COLS))
  utils::read.csv(p, colClasses = "character", stringsAsFactors = FALSE)
}

# Records one failure for this run (counted once per run per file). Permanent
# when the failure is permanent by nature (redirect, 4xx other than 429/403) or the file has now failed in RS_TRANSIENT_RUNS_TO_PERMANENT runs.
# `count = FALSE` (a season not published yet) records it without counting the run.
record_failure <- function(root, p, status, reason, permanent, sport = "mlb", count = TRUE) {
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

clear_failure <- function(root, rel_path, sport = "mlb") {
  f <- read_failed(root, sport)
  if (!rel_path %in% f$rel_path) return(invisible(FALSE))
  f <- f[f$rel_path != rel_path, , drop = FALSE]
  p_out <- failed_path(root, sport); tmp <- paste0(p_out, ".part")
  utils::write.csv(f, tmp, row.names = FALSE); rs_commit(tmp, p_out)
  invisible(TRUE)
}

permanent_failures <- function(root, sport = "mlb") {
  f <- read_failed(root, sport); f$rel_path[f$permanent == "TRUE"]
}

# ---- HTTP ---------------------------------------------------------------------

rs_host <- function(url) sub("^https?://([^/:]+).*$", "\\1", url)

# Real HTTP layer. Redirects are not followed (a 3xx is a permanent failure), so
# no request can leave the three allowed hosts. Returns list(status, body = raw,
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

# ---- plan -----------------------------------------------------------------------

rs_rel <- function(source, season, file) file.path("raw", source, season, file)

# Retrosheet: the biographical file plus one parsed-CSV archive per season.
plan_retrosheet <- function(seasons, settled) {
  rel <- c(rs_rel("retrosheet", "all", "biodata.zip"),
           rs_rel("retrosheet", seasons, sprintf("%dcsvs.zip", seasons)))
  url <- c("https://www.retrosheet.org/downloads/biodata.zip",
           sprintf("https://www.retrosheet.org/downloads/%d/%dcsvs.zip", seasons, seasons))
  keep <- !rel %in% settled
  if (!any(keep)) return(NULL)
  data.frame(source = "retrosheet", season = c("all", seasons)[keep], rel_path = rel[keep], url = url[keep],
             origin = "fetched", stringsAsFactors = FALSE)
}

# Chadwick register: 16 people files (Retrosheet id <-> MLBAM id, birth dates).
plan_chadwick <- function(settled) {
  h <- c(0:9, letters[1:6])
  rel <- rs_rel("chadwick", "all", sprintf("people-%s.csv", h))
  url <- sprintf("https://raw.githubusercontent.com/chadwickbureau/register/master/data/people-%s.csv", h)
  keep <- !rel %in% settled
  if (!any(keep)) return(NULL)
  data.frame(source = "chadwick", season = "all", rel_path = rel[keep], url = url[keep],
             origin = "fetched", stringsAsFactors = FALSE)
}

# MLB Stats API, per study only. The MLB notice at gdx.mlb.com/components/copyright.txt
# permits "Only individual, non-commercial, non-bulk use of the Materials", so
# there is no Stats API backfill. A study supplies a request file (CSV) with
# columns study, season, endpoint, approval_issue; endpoint is one of
#   schedule?sportId=1&season=YYYY[&gameType=...][&hydrate=...]
#   game/<gamePk>/boxscore
#   people?personIds=<id>[,<id>...]
# At most RS_STUDY_MAX_REQUESTS rows and RS_STUDY_MAX_IDS ids per people request;
# season must be 2012-2026 (and equal the schedule's season). approval_issue
# (one value, "owner/repo#N") must name an issue in a repository of
# RS_APPROVAL_OWNER carrying a comment by that account with a line reading
# exactly "approve study <study> <SHA-256 of the request file's bytes, 64 hex>"
# (rs_approval_line()); `approve` checks it (rs_check_approval_gh: GitHub,
# through the gh CLI; offline or any error refuses). The check is called by
# run_backfill(), after the no-run-window check; R callers can pass another
# `approve` or call run_fetch() with a plan of their own (a library, not a lock). Nothing limits the number of
# study files or the total across studies. Files land under raw/statsapi/study/<study>/.
RS_STUDY_MAX_REQUESTS <- 100L
RS_STUDY_MAX_IDS <- 50L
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
rs_read_request <- function(request_file) {
  if (is.null(request_file) || !file.exists(request_file))
    stop("statsapi needs --study-request=<file>: the Stats API is per-study only (non-bulk)", call. = FALSE)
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
RS_STUDY_ENDPOINT <- c(
  schedule = "^schedule\\?sportId=1&season=(20[0-9]{2})(&gameType=[A-Z,]+)?(&hydrate=[a-z,]+)?$",
  boxscore = "^game/([0-9]+)/boxscore$",
  people   = "^people\\?personIds=([0-9]+(,[0-9]+)*)$")

plan_statsapi_study <- function(request_file, settled = character(0), approve = rs_check_approval_gh) {
  req <- rs_read_request(request_file); r <- req$rows
  need <- c("study", "season", "endpoint", "approval_issue")
  if (!setequal(names(r), need) || length(names(r)) != length(need))
    stop("study request needs exactly the columns ", paste(need, collapse = ", "), call. = FALSE)
  if (!nrow(r)) stop("study request is empty", call. = FALSE)
  if (nrow(r) > RS_STUDY_MAX_REQUESTS)
    stop(sprintf("study request has %d rows; the limit is %d", nrow(r), RS_STUDY_MAX_REQUESTS), call. = FALSE)
  if (length(unique(r$study)) != 1L || !grepl("^[a-z0-9][a-z0-9_-]{2,40}$", r$study[1]))
    stop("study request must name one study (lower case, digits, - or _)", call. = FALSE)
  if (length(unique(r$approval_issue)) != 1L || !grepl("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#[0-9]+$", r$approval_issue[1]))
    stop("every row needs the same approval_issue, written owner/repo#123", call. = FALSE)
  if (any(!grepl("^20[0-9]{2}$", r$season)) || any(as.integer(r$season) < 2012L | as.integer(r$season) > 2026L))
    stop("every row needs season 2012-2026", call. = FALSE)
  if (any(duplicated(r$endpoint))) stop("study request repeats an endpoint", call. = FALSE)
  kind <- vapply(r$endpoint, function(e) {
    k <- names(RS_STUDY_ENDPOINT)[vapply(RS_STUDY_ENDPOINT, grepl, TRUE, x = e)]
    if (length(k) != 1L) stop("endpoint not allowed: ", e, call. = FALSE)
    k
  }, "")
  sch <- kind == "schedule"
  if (any(sub(RS_STUDY_ENDPOINT[["schedule"]], "\\1", r$endpoint[sch]) != r$season[sch]))
    stop("a schedule row's season differs from the season in its endpoint", call. = FALSE)
  ids <- lengths(strsplit(sub(RS_STUDY_ENDPOINT[["people"]], "\\1", r$endpoint[kind == "people"]), ",", fixed = TRUE))
  if (any(ids > RS_STUDY_MAX_IDS))
    stop(sprintf("a people request names more than %d ids", RS_STUDY_MAX_IDS), call. = FALSE)
  file <- ifelse(kind == "schedule", sprintf("schedule_%s.json", sub(RS_STUDY_ENDPOINT[["schedule"]], "\\1", r$endpoint)),
          ifelse(kind == "boxscore", sprintf("boxscore_%s.json", sub(RS_STUDY_ENDPOINT[["boxscore"]], "\\1", r$endpoint)),
                 sprintf("people_%s.json", substr(digest::digest(r$endpoint, algo = "sha256", serialize = FALSE), 1, 12))))
  if (any(duplicated(file))) stop("study request has two endpoints mapping to one file", call. = FALSE)
  rel <- file.path("raw", "statsapi", "study", r$study[1], file)
  keep <- !rel %in% settled
  if (!any(keep)) return(NULL)
  line <- rs_approval_line(r$study[1], req$sha256)
  ok <- approve(r$approval_issue[1], line)
  data.frame(source = "statsapi", season = r$season[keep], rel_path = rel[keep],
             url = paste0(RS_STATSAPI, "/", r$endpoint[keep]),
             origin = paste0("fetched; \"", line, "\" in ", ok), stringsAsFactors = FALSE)
}

# ---- validation of a response -------------------------------------------------------

# NULL when the body is what this request should return; otherwise the reason.
# A 200 carrying an error payload fails here (it lacks the expected key).
validate_body <- function(source, body, rel_path = "") {
  if (!length(body)) return("empty body")
  if (source %in% c("statsapi", "chadwick") && any(body == as.raw(0L))) return("body has NUL bytes")
  if (source == "statsapi") {
    j <- tryCatch(jsonlite::parse_json(rs_raw_text(body)), error = function(e) NULL)
    if (is.null(j)) return("body is not JSON")
    key <- if (grepl("/schedule_[0-9]{4}\\.json$", rel_path)) "dates"
           else if (grepl("/boxscore_[0-9]+\\.json$", rel_path)) "teams"
           else if (grepl("/people_[0-9a-f]+\\.json$", rel_path)) "people" else NULL
    if (!is.null(key) && is.null(j[[key]])) return(sprintf("JSON lacks '%s'", key))
    if (identical(key, "teams") && (is.null(j$teams$home) || is.null(j$teams$away))) return("boxscore lacks home/away")
    if (identical(key, "dates") && !length(j$dates)) return("schedule has no dates")
    if (identical(key, "people") && !length(j$people)) return("people list is empty")
    return(NULL)
  }
  if (source == "retrosheet") {
    if (!identical(body[1:2], charToRaw("PK"))) return("body is not a zip")
    tmp <- tempfile(fileext = ".zip"); on.exit(unlink(tmp)); writeBin(body, tmp)
    lst <- tryCatch(utils::unzip(tmp, list = TRUE), error = function(e) NULL, warning = function(w) NULL)
    if (is.null(lst) || !nrow(lst)) return("zip has no readable central directory")
    return(NULL)
  }
  if (source == "chadwick") {
    # Whole body: the header, a final newline (a download cut mid-line has none),
    # and every row parsed with a key_person. A cut exactly at a line end passes.
    if (body[length(body)] != as.raw(10L)) return("register file does not end with a newline (cut off?)")
    x <- tryCatch(utils::read.csv(text = rs_raw_text(body), colClasses = "character", na.strings = ""),
                  error = function(e) NULL, warning = function(w) NULL)
    if (is.null(x)) return("register file does not parse as CSV")
    if (!all(c("key_person", "key_mlbam", "key_retro") %in% names(x))) return("register header not recognised")
    if (!nrow(x)) return("register file has no data rows")
    if (anyNA(x$key_person)) return("register file has rows without key_person")
    return(NULL)
  }
  "unknown source"
}

rs_attribution <- function(source, body) {
  if (source == "statsapi") {
    m <- tryCatch({
      txt <- rs_raw_text(body[seq_len(min(length(body), 4000L))])
      regmatches(txt, regexpr('"copyright"\\s*:\\s*"[^"]*"', txt, useBytes = TRUE))
    }, error = function(e) character(0))
    if (length(m)) return(sub('^"copyright"\\s*:\\s*"', "", sub('"$', "", m, useBytes = TRUE), useBytes = TRUE))
  }
  RS_ATTRIBUTION[[source]]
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

# A 404 for a Retrosheet season archive of this year or last year means "not
# published yet": recorded, retried next run, never made permanent, not a failure.
rs_not_yet <- function(p, status, this_year) {
  identical(as.integer(status), 404L) && p$source == "retrosheet" && grepl("^[0-9]{4}$", p$season) &&
    as.integer(p$season) >= this_year - 1L
}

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

# Strict --seasons parser: "2015", "2012:2026" or "2012,2015,2019"; 2012-2026 only.
parse_seasons <- function(x) {
  x <- gsub("\\s", "", x)
  s <- if (grepl("^[0-9]{4}:[0-9]{4}$", x)) { r <- as.integer(strsplit(x, ":")[[1]]); seq(r[1], r[2]) }
       else if (grepl("^[0-9]{4}(,[0-9]{4})*$", x)) as.integer(strsplit(x, ",")[[1]])
       else stop("--seasons must look like 2015, 2012:2026 or 2012,2015; got ", x, call. = FALSE)
  if (!length(s) || any(s < 2012L | s > 2026L)) stop("--seasons must be within 2012-2026", call. = FALSE)
  sort(unique(s))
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
                      pause = RS_MIN_PAUSE, cap = RS_MAX_CAP, max_consec_errors = 5L, sport = "mlb",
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

# Plans and fetches every requested source in turn. Sources are independent: a
# failed file in one source is recorded and skipped and the run goes on. Only a
# hard stop, the cap, or should_stop() ends the run early. "statsapi" needs
# `study_request` (see plan_statsapi_study()).
run_backfill <- function(root, seasons = 2012:2025, sources = c("retrosheet", "chadwick"), cap = 200L,
                         pause = RS_MIN_PAUSE, max_consec_errors = 5L, http_get = http_get_curl, sleep = Sys.sleep,
                         sport = "mlb", max_retries = 3L, jitter = function() stats::runif(1, 0, 1),
                         should_stop = function() NULL, verify = FALSE, study_request = NULL,
                         this_year = as.integer(format(Sys.Date(), "%Y")), approve = rs_check_approval_gh,
                         log = function(...) cat(..., "\n", sep = "")) {
  rs_check_limits(pause, cap)
  total <- list(sent = 0L, ok = 0L, failed = 0L, retries = 0L, bytes = 0, not_yet = 0L,
                stop_reason = "nothing left to fetch", hard_stop = FALSE, halted = FALSE, planned = 0L)
  bad <- character(0)
  if (verify) {
    # A file whose SHA-256 no longer matches its manifest line is moved aside to
    # <file>.corrupt (kept, not deleted) and refetched. If the move fails, the
    # file stays but is still refetched (it is kept out of the settled list).
    # Only files this run would fetch are checked, so nothing is moved aside
    # without being fetched again in the same run.
    scope <- c(if ("retrosheet" %in% sources) plan_retrosheet(seasons, character(0))$rel_path,
               if ("chadwick" %in% sources) plan_chadwick(character(0))$rel_path,
               if ("statsapi" %in% sources)   # scope only: the approval is checked once, below
                 plan_statsapi_study(study_request, approve = function(issue, line) "")$rel_path)
    man <- read_manifest(root, sport)
    man <- man[man$rel_path %in% scope, , drop = FALSE]
    bad <- setdiff(manifest_done(root, man, sport), manifest_done(root, man, sport, verify = TRUE))
    for (b in bad) {
      f <- file.path(rs_sport_dir(root, sport), b)
      if (isTRUE(suppressWarnings(file.rename(f, paste0(f, ".corrupt"))))) log("[WARN] --verify: ", b, " failed SHA-256; moved to .corrupt, will be refetched")
      else log("[WARN] --verify: ", b, " failed SHA-256; could NOT be moved aside; will be refetched over it")
    }
  }
  settled <- function() setdiff(c(manifest_done(root, read_manifest(root, sport), sport), permanent_failures(root, sport)), bad)
  first <- TRUE
  fetch <- function(plan) {   # TRUE = keep going
    if (is.null(plan) || !nrow(plan)) return(TRUE)
    total$planned <<- total$planned + nrow(plan)
    res <- run_fetch(root, plan, http_get, sleep, pause, cap - total$sent, max_consec_errors, sport,
                     max_retries = max_retries, jitter = jitter, should_stop = should_stop,
                     first_request = first, this_year = this_year, log = log)
    if (res$sent > 0L) first <<- FALSE
    for (k in c("sent", "ok", "failed", "retries", "bytes", "not_yet")) total[[k]] <<- total[[k]] + res[[k]]
    if (res$hard_stop || res$halted) {
      total$stop_reason <<- res$stop_reason; total$hard_stop <<- res$hard_stop; total$halted <<- res$halted
      return(FALSE)
    }
    TRUE
  }
  if ("retrosheet" %in% sources && !fetch(plan_retrosheet(seasons, settled()))) return(total)
  if ("chadwick" %in% sources && !fetch(plan_chadwick(settled()))) return(total)
  if ("statsapi" %in% sources && !fetch(plan_statsapi_study(study_request, settled(), approve = approve))) return(total)
  total
}

# ---- seeding from a local copy (owner's option C) ----------------------------------------

# Where a raw file sits in a local copy laid out like tools/model_upgrade's
# cache: <src>/retrosheet/biodata.zip, <src>/retrosheet/<YYYY>csvs.zip,
# <src>/chadwick/people-<h>.csv.
rs_seed_source_path <- function(src, p) file.path(src, p$source, basename(p$rel_path))

# Copies the planned Retrosheet and Chadwick files from a local copy into the
# store: the source's bytes are read and written to new files in the store (no
# move, no link is made; a link inside the source is read through like any
# file); the source and store folders may not overlap; each file is
# checked with validate_body() exactly as a fetched one, written as .part and
# renamed, and gets a manifest line whose url is the file's usual URL,
# fetched_at_utc the source file's modification time (the copy keeps no fetch
# record), http_status empty and origin "seeded ... from a local copy". Files the
# manifest already holds are skipped. No network request is made.
seed_from_local <- function(root, src, seasons = 2012:2025, sources = c("retrosheet", "chadwick"), sport = "mlb",
                            should_stop = function() NULL, log = function(...) cat(..., "\n", sep = "")) {
  if (!dir.exists(src)) stop("seed source folder not found: ", src, call. = FALSE)
  srcn <- normalizePath(src, winslash = "/"); rootn <- normalizePath(root, winslash = "/")
  if (startsWith(paste0(srcn, "/"), paste0(rootn, "/")) || startsWith(paste0(rootn, "/"), paste0(srcn, "/")))
    stop("seed source and store overlap: ", srcn, call. = FALSE)
  if (!all(sources %in% c("retrosheet", "chadwick"))) stop("only retrosheet and chadwick files can be seeded", call. = FALSE)
  settled <- manifest_done(root, read_manifest(root, sport), sport)
  plan <- rbind(if ("retrosheet" %in% sources) plan_retrosheet(seasons, settled),
                if ("chadwick" %in% sources) plan_chadwick(settled))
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

# ---- derived tables from Retrosheet (re-runnable; reads raw only) ----------------------

# Retrosheet franchise code -> MLB Stats API team id, and game types; copied from
# tools/model_upgrade/history.R (SB-8c), which this file does not source.
RS_TEAM_ID <- c(ANA = 108L, ARI = 109L, ATL = 144L, BAL = 110L, BOS = 111L, CHA = 145L,
                CHN = 112L, CIN = 113L, CLE = 114L, COL = 115L, DET = 116L, HOU = 117L,
                KCA = 118L, LAN = 119L, MIA = 146L, FLO = 146L, MIL = 158L, MIN = 142L,
                NYA = 147L, NYN = 121L, OAK = 133L, ATH = 133L, PHI = 143L, PIT = 134L,
                SDN = 135L, SEA = 136L, SFN = 137L, SLN = 138L, TBA = 139L, TEX = 140L,
                TOR = 141L, WAS = 120L)
# As in history.R, other Retrosheet game types are dropped: "playoff" (tiebreaker
# games, e.g. one in 2013 and two in 2018) and "allstar". The completeness
# report counts what was dropped per season.
RS_GAME_TYPE <- c(regular = "R", wildcard = "F", divisionseries = "D", lcs = "L", worldseries = "W")

# Chadwick register from the raw people files: one row per person with an MLBAM id.
build_register <- function(root, sport = "mlb") {
  fs <- file.path(rs_sport_dir(root, sport), rs_rel("chadwick", "all", sprintf("people-%s.csv", c(0:9, letters[1:6]))))
  if (!all(file.exists(fs))) stop("Chadwick register incomplete in the store (", sum(file.exists(fs)), "/16 files)")
  cols <- c("key_mlbam", "key_retro", "birth_year", "birth_month", "birth_day", "mlb_played_last")
  reg <- do.call(rbind, lapply(fs, function(f) {
    x <- utils::read.csv(f, colClasses = "character", na.strings = "")
    miss <- setdiff(cols, names(x)); if (length(miss)) stop(basename(f), " lacks ", paste(miss, collapse = ", "))
    x[!is.na(x$key_mlbam) & !is.na(x$key_retro), cols]
  }))
  data.frame(mlbam = as.integer(reg$key_mlbam), retro = reg$key_retro,
             birth = as.Date(sprintf("%s-%s-%s", reg$birth_year, ifelse(is.na(reg$birth_month), "7", reg$birth_month),
                                     ifelse(is.na(reg$birth_day), "1", reg$birth_day)), format = "%Y-%m-%d"),
             mlb_played_last = suppressWarnings(as.integer(reg$mlb_played_last)), stringsAsFactors = FALSE)
}

rs_time24 <- function(t) {
  t <- toupper(trimws(t)); out <- rep(NA_character_, length(t))
  ok <- !is.na(t) & grepl("^[0-9]{1,2}:[0-9]{2}(AM|PM)$", t)
  hm <- strsplit(sub("(AM|PM)$", "", t[ok]), ":")
  h <- as.integer(vapply(hm, `[`, "", 1)) %% 12L + ifelse(grepl("PM$", t[ok]), 12L, 0L)
  out[ok] <- sprintf("%02d:%s", h, vapply(hm, `[`, "", 2))
  out
}

# One season from <season>gameinfo.csv / pitching.csv / batting.csv (inside the
# raw zip) into schedule / pitching / batting, the columns the SB-8 tables use.
# game_pk is a surrogate (season * 100000 + order), ordered exactly as
# history.R orders it (date, start time, game number, game id), so the same
# Retrosheet file gives the same game_pk in both; it is NOT the MLB gamePk.
# retro_gid is the Retrosheet game id. Player ids are MLBAM ids via the register
# (NA if unmapped). `source_types` counts every game type in gameinfo.csv.
convert_retrosheet_season <- function(dir, season, reg) {
  rd <- function(x) {
    f <- file.path(dir, sprintf("%d%s.csv", season, x))
    if (!file.exists(f)) stop("Retrosheet archive for ", season, " lacks ", basename(f))
    utils::read.csv(f, colClasses = "character", na.strings = "")
  }
  gi <- rd("gameinfo")
  source_types <- table(gi$gametype)
  all_gid <- gi$gid
  gi <- gi[gi$gametype %in% names(RS_GAME_TYPE), , drop = FALSE]
  bad <- setdiff(c(gi$hometeam, gi$visteam), names(RS_TEAM_ID))
  if (length(bad)) stop("unmapped team code(s) in ", season, ": ", paste(bad, collapse = ", "))
  date <- as.Date(gi$date, "%Y%m%d")
  t24 <- rs_time24(gi$starttime)
  start <- paste0(format(date), "T", ifelse(is.na(t24), "19:00", t24), ":00")   # history.R's default for a blank time
  ord <- order(date, start, as.integer(gi$number), gi$gid)
  gi <- gi[ord, ]; date <- date[ord]
  pk <- season * 100000L + seq_len(nrow(gi)); pk_of <- setNames(pk, gi$gid)
  sched <- data.frame(
    game_pk = pk, retro_gid = gi$gid, season = as.integer(season), game_type = unname(RS_GAME_TYPE[gi$gametype]),
    official_date = format(date), local_start = rs_time24(gi$starttime), status = "Final",
    double_header = ifelse(gi$number == "0", "N", "Y"), game_number = pmax(1L, as.integer(gi$number)),
    home_team_id = unname(RS_TEAM_ID[gi$hometeam]), away_team_id = unname(RS_TEAM_ID[gi$visteam]),
    home_team = gi$hometeam, away_team = gi$visteam,
    home_score = as.integer(gi$hruns), away_score = as.integer(gi$vruns), stringsAsFactors = FALSE)
  idmap <- setNames(reg$mlbam, reg$retro)
  num <- function(x) suppressWarnings(as.numeric(x))
  pt <- rd("pitching")
  orphan_pitching <- length(setdiff(unique(pt$gid), all_gid))   # games with lines but no gameinfo row
  pt <- pt[pt$gid %in% gi$gid & pt$stattype == "value", , drop = FALSE]
  pitching <- data.frame(
    game_pk = unname(pk_of[pt$gid]), side = ifelse(pt$vishome == "h", "home", "away"),
    team_id = unname(RS_TEAM_ID[pt$team]), pitcher_id = unname(idmap[pt$id]), retro_id = pt$id,
    appearance = as.integer(pt$p_seq), outs = num(pt$p_ipouts), k = num(pt$p_k), bb = num(pt$p_w),
    hbp = num(pt$p_hbp), h = num(pt$p_h), r = num(pt$p_r), er = num(pt$p_er), hr = num(pt$p_hr),
    bf = num(pt$p_bfp), stringsAsFactors = FALSE)
  pitching <- pitching[order(pitching$game_pk, pitching$side, pitching$appearance), , drop = FALSE]
  bt <- rd("batting")
  orphan_batting <- length(setdiff(unique(bt$gid), all_gid))
  bt <- bt[bt$gid %in% gi$gid & bt$stattype == "value", , drop = FALSE]
  batting <- data.frame(
    game_pk = unname(pk_of[bt$gid]), side = ifelse(bt$vishome == "h", "home", "away"),
    team_id = unname(RS_TEAM_ID[bt$team]), batter_id = unname(idmap[bt$id]), retro_id = bt$id,
    slot = ifelse(bt$b_seq == "1", as.integer(bt$b_lp), NA_integer_),
    pa = num(bt$b_pa), ab = num(bt$b_ab), h = num(bt$b_h), d2 = num(bt$b_d), d3 = num(bt$b_t),
    hr = num(bt$b_hr), bb = num(bt$b_w), hbp = num(bt$b_hbp), sf = num(bt$b_sf), so = num(bt$b_k),
    stringsAsFactors = FALSE)
  # A batter who changes lineup slot appears more than once; sum to one row per game.
  key <- paste(batting$game_pk, batting$side, batting$retro_id)
  first <- !duplicated(key)
  stat <- c("pa", "ab", "h", "d2", "d3", "hr", "bb", "hbp", "sf", "so")
  agg <- rowsum(as.matrix(batting[stat]), key, reorder = FALSE)
  bt1 <- batting[first, , drop = FALSE]; bt1[stat] <- agg[key[first], , drop = FALSE]
  st <- tapply(batting$slot, key, function(v) if (all(is.na(v))) NA_integer_ else min(v, na.rm = TRUE))
  bt1$slot <- as.integer(st[key[first]])
  rownames(bt1) <- NULL; rownames(pitching) <- NULL
  list(schedule = sched, pitching = pitching, batting = bt1,
       duplicate_gids = sum(duplicated(gi$gid)), source_types = c(source_types),
       orphan_pitching_games = orphan_pitching, orphan_batting_games = orphan_batting)
}

rs_save_derived <- function(root, table, name, x, sport = "mlb") {
  d <- file.path(rs_sport_dir(root, sport), "derived", table); dir.create(d, recursive = TRUE, showWarnings = FALSE)
  tmp <- file.path(d, paste0(name, ".rds.part")); saveRDS(x, tmp)
  rs_commit(tmp, file.path(d, paste0(name, ".rds")))
}

RS_REGISTER_REL <- rs_rel("chadwick", "all", sprintf("people-%s.csv", c(0:9, letters[1:6])))

# SHA-256 of the raw inputs as the manifest records them (latest line per file).
rs_input_hashes <- function(root, rels, sport = "mlb") {
  man <- read_manifest(root, sport)
  man <- man[!duplicated(man$rel_path, fromLast = TRUE), , drop = FALSE]
  setNames(man$sha256[match(rels, man$rel_path)], rels)
}

# SHA-256 of the bytes on disk. Stops if they differ from the manifest: a table
# is never built from a file the manifest does not describe.
rs_disk_hashes <- function(root, rels, sport = "mlb") {
  h <- vapply(rels, function(r) digest::digest(file = file.path(rs_sport_dir(root, sport), r), algo = "sha256"), "")
  m <- rs_input_hashes(root, rels, sport)
  bad <- rels[is.na(m) | m != h]
  if (length(bad)) stop("raw file(s) differ from their manifest line (run with --verify): ",
                        paste(bad, collapse = ", "), call. = FALSE)
  setNames(h, rels)
}

# Is a derived table current? Its recorded inputs equal the manifest's hashes
# for those files and this script version. Cheap (no hashing of raw files).
rs_derived_current <- function(root, name, sport = "mlb") {
  meta <- rs_read_meta(root, name, sport)
  if (is.null(meta)) return(FALSE)
  rels <- setdiff(names(meta$inputs), "script")
  identical(unname(meta$inputs[["script"]]), RS_SCRIPT_VERSION) &&
    identical(unname(meta$inputs[rels]), unname(rs_input_hashes(root, rels, sport)))
}

rs_meta_path <- function(root, name, sport = "mlb") file.path(rs_sport_dir(root, sport), "derived", "meta", paste0(name, ".rds"))
rs_read_meta <- function(root, name, sport = "mlb") {
  f <- rs_meta_path(root, name, sport)
  if (file.exists(f)) tryCatch(readRDS(f), error = function(e) NULL) else NULL
}

# Builds derived/{schedule,pitching,batting}/<season>.rds and derived/register/all.rds
# from raw files only, when the season's zip and all 16 register files are held.
# Each build records its inputs' SHA-256 (and the script version) in
# derived/meta/<name>.rds; a table is rebuilt whenever those differ, so a
# refetched raw file or a new script version is never hidden by an old table.
# Returns "built", "current" or "missing inputs".
build_derived_season <- function(root, season, sport = "mlb") {
  done <- manifest_done(root, read_manifest(root, sport), sport)
  zip_rel <- rs_rel("retrosheet", season, sprintf("%dcsvs.zip", season))
  if (!zip_rel %in% done || !all(RS_REGISTER_REL %in% done)) return("missing inputs")
  reg_file <- file.path(rs_sport_dir(root, sport), "derived", "register", "all.rds")
  if (!rs_derived_current(root, "register", sport) || !file.exists(reg_file)) {
    reg_in <- c(rs_disk_hashes(root, RS_REGISTER_REL, sport), script = RS_SCRIPT_VERSION)
    rs_save_derived(root, "register", "all", build_register(root, sport), sport)
    rs_save_derived(root, "meta", "register", list(inputs = reg_in, built_at_utc = rs_now()), sport)
  }
  tbl <- file.path(rs_sport_dir(root, sport), "derived", c("schedule", "pitching", "batting"), paste0(season, ".rds"))
  if (rs_derived_current(root, season, sport) && all(file.exists(tbl))) return("current")
  s_in <- c(rs_disk_hashes(root, c(zip_rel, RS_REGISTER_REL), sport), script = RS_SCRIPT_VERSION)
  reg <- readRDS(reg_file)
  zip <- file.path(rs_sport_dir(root, sport), zip_rel)
  want <- sprintf("%d%s.csv", season, c("gameinfo", "pitching", "batting"))
  members <- utils::unzip(zip, list = TRUE)$Name
  members <- members[basename(members) %in% want]          # only the 3 files used, not plays.csv
  tmp <- tempfile("rs-unzip-"); dir.create(tmp); on.exit(unlink(tmp, recursive = TRUE))
  if (length(members)) utils::unzip(zip, files = members, exdir = tmp, junkpaths = TRUE)
  out <- convert_retrosheet_season(tmp, season, reg)
  for (nm in c("schedule", "pitching", "batting")) rs_save_derived(root, nm, season, out[[nm]], sport)
  rs_save_derived(root, "meta", season, list(inputs = s_in, source_types = out$source_types,
                                             orphan_pitching_games = out$orphan_pitching_games,
                                             orphan_batting_games = out$orphan_batting_games,
                                             built_at_utc = rs_now()), sport)
  "built"
}

# ---- loader for studies (read-only) ----------------------------------------------------

# Reads derived tables from the store. Never fetches. Stops naming every missing
# season, and every season whose tables no longer match their raw inputs (a raw
# file refetched since, or a newer script version): rebuild those first. table: "schedule", "pitching", "batting" (per season) or "register".
# The result carries attr "provenance": the derived files read, with SHA-256;
# `provenance_file` also writes the raw files behind them (path, sha256,
# fetched_at) to CSV, so a study can record exactly what it read.
load_research_store <- function(table, seasons = NULL, sport = "mlb", root = Sys.getenv("FO_RESEARCH_STORE"),
                                provenance_file = NULL) {
  root <- research_store_root(root)
  stopifnot(length(table) == 1L, table %in% c("schedule", "pitching", "batting", "register"))
  sd <- rs_sport_dir(root, sport)
  if (table == "register") {
    files <- file.path(sd, "derived", "register", "all.rds")
    if (!file.exists(files)) stop("research store has no Chadwick register yet; this loader never fetches.", call. = FALSE)
    if (!rs_derived_current(root, "register", sport))
      stop("the register table does not match its raw files; rebuild it (run_backfill.R --report-only).", call. = FALSE)
  } else {
    if (!length(seasons)) stop("name the seasons to load", call. = FALSE)
    files <- file.path(sd, "derived", table, paste0(seasons, ".rds"))
    miss <- seasons[!file.exists(files)]
    if (length(miss))
      stop(sprintf("research store has no %s %s for season(s) %s. The store is filled from Retrosheet ",
                   sport, table, paste(miss, collapse = ", ")),
           "(docs/research/research_store.md); this loader never fetches.", call. = FALSE)
    stale <- seasons[!vapply(seasons, function(s) rs_derived_current(root, s, sport), TRUE)]
    if (length(stale))
      stop(sprintf("%s tables for season(s) %s do not match their raw files; rebuild them ", table,
                   paste(stale, collapse = ", ")), "(run_backfill.R --report-only).", call. = FALSE)
  }
  out <- do.call(rbind, lapply(files, readRDS)); rownames(out) <- NULL
  prov <- data.frame(kind = "derived", file = sub(paste0("^", root, "/"), "", files),
                     sha256 = vapply(files, function(f) digest::digest(file = f, algo = "sha256"), ""),
                     fetched_at_utc = NA_character_, origin = "derived", stringsAsFactors = FALSE, row.names = NULL)
  attr(out, "provenance") <- prov
  if (!is.null(provenance_file)) {
    man <- read_manifest(root, sport)
    man <- man[!duplicated(man$rel_path, fromLast = TRUE), , drop = FALSE]
    use <- man$source == "chadwick" |
      (man$source == "retrosheet" & man$season %in% as.character(seasons))
    rawp <- data.frame(kind = "raw", file = file.path(sport, man$rel_path[use]), sha256 = man$sha256[use],
                       fetched_at_utc = man$fetched_at_utc[use], origin = man$origin[use], stringsAsFactors = FALSE)
    utils::write.csv(rbind(prov, rawp), provenance_file, row.names = FALSE)
  }
  out
}

# Paths and SHA-256 of one study's Stats API files (raw JSON, read-only).
study_files <- function(study, sport = "mlb", root = Sys.getenv("FO_RESEARCH_STORE")) {
  root <- research_store_root(root)
  man <- read_manifest(root, sport)
  man <- man[startsWith(man$rel_path, file.path("raw", "statsapi", "study", study, "")), , drop = FALSE]
  if (!nrow(man)) stop("research store has no files for study ", study, call. = FALSE)
  data.frame(path = file.path(rs_sport_dir(root, sport), man$rel_path), sha256 = man$sha256,
             url = man$url, fetched_at_utc = man$fetched_at_utc, origin = man$origin, stringsAsFactors = FALSE)
}

# ---- completeness report -----------------------------------------------------------

# One row per season: Retrosheet archive held / failed; games kept; regular
# season games; the fewest and most regular games (home plus away) of any team
# (informational: a team short of 162 usually means a game never made up); game
# types dropped; games with lines in pitching.csv or batting.csv but no
# gameinfo.csv row (orphans: they are left out of the tables); kept games
# without pitching or batting lines; duplicate Retrosheet game ids; player lines
# not mapped to an MLBAM id; whether the derived tables are current.
# No per-season count is typed in. NOTHING here can detect an archive published
# short, i.e. a game missing from all three files alike.
completeness_report <- function(root, seasons = 2012:2025, sport = "mlb") {
  sd <- rs_sport_dir(root, sport)
  done <- manifest_done(root, read_manifest(root, sport), sport)
  fl <- read_failed(root, sport)
  reg_files <- sum(RS_REGISTER_REL %in% done)
  do.call(rbind, lapply(seasons, function(s) {
    zip_rel <- rs_rel("retrosheet", s, sprintf("%dcsvs.zip", s))
    f <- fl[fl$rel_path == zip_rel, , drop = FALSE]
    built <- file.exists(file.path(sd, "derived", "schedule", paste0(s, ".rds"))) && rs_derived_current(root, s, sport)
    row <- data.frame(season = s, archive = zip_rel %in% done,
                      archive_failed = if (nrow(f)) paste0(f$last_status, if (f$permanent == "TRUE") " permanent"
                                                           else if (grepl("not available yet", f$reason)) " not available yet"
                                                           else " retrying") else "",
                      register_files = reg_files, derived = built, games = NA_integer_, regular_games = NA_integer_,
                      team_regular_min = NA_integer_, team_regular_max = NA_integer_, dropped_games = NA_character_,
                      orphan_pitching_games = NA_integer_, orphan_batting_games = NA_integer_,
                      no_pitching_lines = NA_integer_, no_batting_lines = NA_integer_, duplicate_gids = NA_integer_,
                      unmapped_player_lines = NA_integer_, stringsAsFactors = FALSE)
    meta <- rs_read_meta(root, s, sport)
    if (built && !is.null(meta)) {
      sc <- readRDS(file.path(sd, "derived", "schedule", paste0(s, ".rds")))
      pt <- readRDS(file.path(sd, "derived", "pitching", paste0(s, ".rds")))
      bt <- readRDS(file.path(sd, "derived", "batting", paste0(s, ".rds")))
      row$games <- nrow(sc); row$regular_games <- sum(sc$game_type == "R")
      st <- meta$source_types
      row$orphan_pitching_games <- as.integer(meta$orphan_pitching_games %||% NA)
      row$orphan_batting_games <- as.integer(meta$orphan_batting_games %||% NA)
      reg_g <- sc[sc$game_type == "R", , drop = FALSE]
      if (nrow(reg_g)) {
        tg <- table(c(reg_g$home_team_id, reg_g$away_team_id))
        row$team_regular_min <- as.integer(min(tg)); row$team_regular_max <- as.integer(max(tg))
      }
      dr <- st[!names(st) %in% names(RS_GAME_TYPE)]
      row$dropped_games <- if (length(dr)) paste(sprintf("%s:%d", names(dr), as.integer(dr)), collapse = ";") else ""
      row$no_pitching_lines <- sum(!sc$game_pk %in% pt$game_pk)
      row$no_batting_lines <- sum(!sc$game_pk %in% bt$game_pk)
      row$duplicate_gids <- sum(duplicated(sc$retro_gid))
      row$unmapped_player_lines <- sum(is.na(pt$pitcher_id)) + sum(is.na(bt$batter_id))
    }
    row
  }))
}
