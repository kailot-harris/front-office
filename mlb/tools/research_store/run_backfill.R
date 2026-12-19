# ==============================================================================
# tools/research_store/run_backfill.R -- MLB-Analytics#308 one paced fetch run
#
# Usage (repo root):
#   Rscript --vanilla tools/research_store/run_backfill.R [--sources=retrosheet,chadwick]
#       [--seasons=2012:2025] [--cap=200] [--pause=2] [--deadline=00:45] [--verify]
#       [--report-only]
#   Stats API, per study only (request file of at most 100 rows):
#   Rscript --vanilla tools/research_store/run_backfill.R --sources=statsapi --study-request=<file.csv>
#   Seed from a local copy instead of fetching (no network request):
#   Rscript --vanilla tools/research_store/run_backfill.R --seed-from=<folder> [--seasons=2012:2025]
#
# Store: FO_RESEARCH_STORE (required, no default, outside every git checkout).
# Writes only under <store>/mlb/: raw/, manifest.csv, failed.csv,
# derived/, completeness.csv, logs/run_<UTC>.log, logs/last_run.json.
# Refuses to start inside a no-run window (--report-only too), stops sending at
# --deadline or on entering a window, and holds a single-writer lock inside the
# store. The whole run is one function, rs_cli(): the lock is released on every
# exit, an uncaught error included.
#
# Exit codes: 0 ok (progress made, or nothing left, no failures); 1 setup error
# or an unexpected error; 2 hard stop (HTTP 429/403, Retry-After over the
# ceiling, 5 failed files in a row); 3 started inside a no-run window; 4 a
# season's derived tables could not be built; 5 no progress, or files failed
# this run; 6 another run holds the store lock. Building and the report are
# skipped (and logged) once the clock is inside a no-run window.
# Not called by any pipeline stage.
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite) })
if (!exists("run_backfill", mode = "function")) {
  here <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])))
  source(file.path(here, "store.R"))
}

# Ends rs_cli_body() with an exit status (caught in rs_cli()).
rs_exit <- function(status, msg = NULL) {
  if (!is.null(msg)) cat(msg, "\n", sep = "")
  stop(structure(class = c("rs_exit", "error", "condition"),
                 list(message = sprintf("exit %d", status), call = NULL, status = as.integer(status))))
}

# Returns the exit status. `http_get`, `sleep`, `clock` and `store` are
# replaceable for tests.
rs_cli <- function(args, http_get = http_get_curl, sleep = Sys.sleep, clock = Sys.time,
                   store = Sys.getenv("FO_RESEARCH_STORE"), this_year = as.integer(format(clock(), "%Y")),
                   approve = rs_check_approval_gh) {
  tryCatch(rs_cli_body(args, http_get, sleep, clock, store, this_year, approve),
           rs_exit = function(e) e$status,
           error = function(e) { cat("[FAIL] unexpected error: ", conditionMessage(e), "\n", sep = ""); 1L })
}

rs_cli_body <- function(args, http_get, sleep, clock, store, this_year, approve) {
  known <- c("cap", "pause", "sources", "seasons", "deadline", "verify", "report-only", "study-request", "seed-from")
  bad_args <- setdiff(sub("^--([^=]+).*$", "\\1", args), known)
  if (length(bad_args)) rs_exit(1L, paste0("[FAIL] unknown argument(s): ", paste(bad_args, collapse = ", ")))
  opt <- function(name, default) {
    a <- grep(paste0("^--", name, "(=|$)"), args, value = TRUE)
    if (!length(a)) return(default)
    v <- sub(paste0("^--", name, "=?"), "", a[1]); if (nzchar(v)) v else TRUE
  }
  fail_setup <- function(msg) rs_exit(1L, paste0("[FAIL] ", msg))
  setup <- function(expr) tryCatch(expr, rs_exit = function(e) stop(e), error = function(e) fail_setup(conditionMessage(e)))

  cap <- suppressWarnings(as.integer(opt("cap", RS_MAX_CAP)))
  pause <- suppressWarnings(as.numeric(opt("pause", RS_MIN_PAUSE)))
  sources <- strsplit(opt("sources", "retrosheet,chadwick"), ",", fixed = TRUE)[[1]]
  seasons <- setup(parse_seasons(opt("seasons", "2012:2025")))
  study_request <- opt("study-request", NULL)
  if (!length(sources) || !all(sources %in% c("statsapi", "retrosheet", "chadwick")))
    fail_setup("--sources must be statsapi, retrosheet and/or chadwick, comma-separated")
  seed_from <- opt("seed-from", NULL)
  if (isTRUE(seed_from)) fail_setup("--seed-from needs a folder: --seed-from=<folder>")
  if (!is.null(seed_from) && "statsapi" %in% sources) fail_setup("--seed-from copies Retrosheet and Chadwick files only")
  deadline <- setup(rs_deadline_at(opt("deadline", "00:45"), from = clock()))
  verify <- isTRUE(opt("verify", FALSE))
  report_only <- isTRUE(opt("report-only", FALSE))
  if (!is.null(seed_from) && (verify || report_only)) fail_setup("--seed-from cannot be combined with --verify or --report-only")
  if ("statsapi" %in% sources) {
    if (is.null(study_request) || isTRUE(study_request))
      fail_setup("--sources=statsapi needs --study-request=<file.csv> (per-study, non-bulk use only)")
    # Checks the file only; the GitHub approval check runs in run_backfill(),
    # after the window check, and not at all under --report-only.
    setup(plan_statsapi_study(study_request, approve = function(issue, line) "not checked yet"))
    cat("[INFO] approval line for this request file: ", { q <- rs_read_request(study_request); rs_approval_line(q$rows$study[1], q$sha256) }, "\n", sep = "")
  }
  setup(rs_check_limits(pause, cap))

  w <- in_no_run_window(clock())
  if (!is.null(w)) rs_exit(3L, paste0("[SKIP] start time is inside no-run window ", w, "; nothing done"))

  root <- setup(research_store_root(store, create = TRUE))
  log_dir <- file.path(rs_sport_dir(root), "logs"); dir.create(log_dir, recursive = TRUE, showWarnings = FALSE)
  t0 <- clock()
  log_file <- file.path(log_dir, sprintf("run_%s.log", format(t0, "%Y%m%dT%H%M%SZ", tz = "UTC")))
  logf <- function(...) {
    line <- paste0(rs_now(), " ", ...)
    cat(line, "\n", sep = ""); cat(line, "\n", sep = "", file = log_file, append = TRUE)
  }

  tag <- rs_lock_acquire(root)
  if (is.null(tag)) { logf("[SKIP] another run holds the store lock; nothing done"); rs_exit(6L) }
  on.exit(rs_lock_release(root, tag), add = TRUE)   # inside a function, so it runs on every exit

  logf("[START] ", RS_SCRIPT_VERSION, " cap=", cap, " pause=", pause, "s sources=", paste(sources, collapse = ","),
       " seasons=", paste(range(seasons), collapse = "-"), " deadline=", format(deadline, "%Y-%m-%d %H:%M"),
       if (verify) " verify" else "", if (report_only) " report-only" else "",
       if (!is.null(seed_from)) " seed-from-local-copy" else "")
  if (repair_manifest(root)) logf("[WARN] manifest.csv repaired (a partial last line dropped, or manifest.csv.old put back)")

  res <- if (report_only) {
    list(sent = 0L, ok = 0L, failed = 0L, retries = 0L, bytes = 0, not_yet = 0L, stop_reason = "report only",
         hard_stop = FALSE, halted = FALSE, planned = 0L)
  } else if (!is.null(seed_from)) {
    seed_from_local(root, seed_from, seasons, sources, should_stop = make_should_stop(deadline, clock = clock),
                    log = function(...) logf(...))
  } else {
    run_backfill(root, seasons, sources, cap, pause, http_get = http_get, sleep = sleep, approve = approve,
                 should_stop = make_should_stop(deadline, clock = clock), verify = verify,
                 study_request = study_request, this_year = this_year, log = function(...) logf(...))
  }
  secs <- as.numeric(difftime(clock(), t0, units = "secs"))

  built <- 0L; derive_failed <- 0L; window_skip <- NULL
  for (s in seasons) {
    window_skip <- in_no_run_window(clock())
    if (!is.null(window_skip)) break
    st <- tryCatch(build_derived_season(root, s), error = function(e) { logf("[FAIL] derive ", s, ": ", conditionMessage(e)); "error" })
    if (identical(st, "built")) { built <- built + 1L; logf("[INFO] derived tables built for ", s) }
    if (identical(st, "error")) derive_failed <- derive_failed + 1L
  }
  if (is.null(window_skip)) window_skip <- in_no_run_window(clock())

  rep <- NULL
  if (!is.null(window_skip)) {
    logf("[STOP] no-run window ", window_skip, ": derived tables and completeness report not done this run")
  } else {
    rep <- completeness_report(root, seasons)
    tmp <- file.path(rs_sport_dir(root), "completeness.csv.part")
    utils::write.csv(rep, tmp, row.names = FALSE); rs_commit(tmp, file.path(rs_sport_dir(root), "completeness.csv"))
    for (i in seq_len(nrow(rep))) with(rep[i, ], logf(sprintf(
      "[SEASON] %d archive=%s failed=%s register_files=%d derived=%s games=%s regular=%s team_regular=%s-%s dropped=%s orphan_games=%s/%s no_pitching=%s no_batting=%s dup_gids=%s unmapped_lines=%s",
      season, archive, if (nzchar(archive_failed)) archive_failed else "-", register_files, derived, games, regular_games,
      team_regular_min, team_regular_max, dropped_games, orphan_pitching_games, orphan_batting_games,
      no_pitching_lines, no_batting_lines, duplicate_gids, unmapped_player_lines)))
  }

  no_progress <- !report_only && res$planned > res$not_yet && res$ok == 0L
  summary <- list(started_utc = format(t0, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), seconds = round(secs, 1),
                  requests = res$sent, retries = res$retries, ok = res$ok, failed = res$failed,
                  not_available_yet = res$not_yet, bytes = res$bytes, stop_reason = res$stop_reason,
                  hard_stop = res$hard_stop, no_progress = no_progress, derived_built = built,
                  derive_failed = derive_failed, report_skipped = !is.null(window_skip),
                  seasons_complete = if (is.null(rep)) NA else sum(rep$derived), log = basename(log_file))
  tmp <- file.path(log_dir, "last_run.json.part")
  jsonlite::write_json(summary, tmp, auto_unbox = TRUE, pretty = TRUE); rs_commit(tmp, file.path(log_dir, "last_run.json"))
  logf(sprintf("[END] requests=%d ok=%d failed=%d not_available_yet=%d retries=%d bytes=%.0f seconds=%.1f stop=%s",
               res$sent, res$ok, res$failed, res$not_yet, res$retries, res$bytes, secs, res$stop_reason))
  if (res$hard_stop) { logf("[FAIL] hard stop: ", res$stop_reason); return(2L) }
  if (derive_failed > 0L) { logf(sprintf("[FAIL] derived tables could not be built for %d season(s)", derive_failed)); return(4L) }
  if (no_progress) { logf("[FAIL] no file fetched this run although work remained (", res$stop_reason, ")"); return(5L) }
  if (res$failed > 0L) { logf(sprintf("[FAIL] %d file(s) failed this run; see failed.csv", res$failed)); return(5L) }
  0L
}

if (sys.nframe() == 0L) quit(status = rs_cli(commandArgs(trailingOnly = TRUE)), save = "no")
