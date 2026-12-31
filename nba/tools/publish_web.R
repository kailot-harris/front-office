# ==============================================================================
# NBA Analytics - Web Artifact Publish Gate
# Path: <repo root>/tools/publish_web.R
#
# Ported from NFL Analytics' tools/publish_web.R (its GitHub issue #38) on
# 2026-10-26, as step 3a of the four-sport publish-cadence work, by way of the
# MLB port written the same day. Read NFL's header for the full rationale behind
# the shared assertions; this header records only what is DIFFERENT about NBA,
# because a verbatim restatement would be a second copy free to drift.
#
# WHY THIS EXISTS
# ---------------
# run_stage() swallows a stage failure and the pipeline continues, so
# "the run finished" is not a safe precondition for deploying. This gate
# asserts on the ARTIFACTS, never on an exit code.
#
# Default mode is a DRY RUN: every assertion runs, a report is printed naming
# exactly what would be published, and nothing is committed or pushed. Any
# failed fatal assertion => publish nothing, exit non-zero, leave yesterday's
# correct site up rather than a half-updated one.
#
# WHAT NBA ALREADY HAD, AND WHY THIS IS STILL WORTH ADDING
# --------------------------------------------------------
# NBA is the one sport of the four that was not flying blind. It already has
# TWO staleness defences the siblings lack:
#   * .check_stage_output() (run_full_pipeline.R:20-47) checks every declared
#     stage output's mtime against that stage's own start, per stage, as it
#     goes; and
#   * the projection publish guard (run_full_pipeline.R:200-236) reads
#     projections_models_metadata.json's embedded generated_at and
#     season_label and HARD-STOPS the run when they do not describe this run.
# That second one is the same idea as assertion F below, and NBA had it first;
# the MLB port generalised it after finding a payload that a mtime check
# called fresh and a generated_at stamp called two days old.
#
# What NBA did NOT have is anything between "the pipeline produced good
# artifacts" and "the artifacts are on the live site". schedule_daily.bat
# committed and pushed web/public/data unconditionally, on the sole condition
# that run_full_pipeline.R exited 0 -- and the guards above cover 3 of the 12
# published payloads, so a stale cba_cap_sheet.json or matchups_slates.json
# shipped without a word. This gate covers all twelve and is the thing the
# .bat now calls instead of pushing on its own.
#
# THE ASSERTIONS
#   A  mtime freshness - every entry of config.R's WEB_DATA_FILES has an mtime
#      later than the run start. The twelve filenames are NEVER re-typed here;
#      they are read from config.R, which is also where each builder now gets
#      its output path. See config.R for the deliberate non-members
#      (offseason_transactions.json is an input catalog; the shots_* tree is
#      written out of band; projections_diagnostics.json has no writer at all).
#   B  slate agreement - the season game count and active slate are
#      INDEPENDENTLY recomputed from CACHE_MATCHUPS_SCHEDULE() and compared to
#      what build_matchups_dataset.R actually published in matchups_slates.json.
#      See .compute_slate_from_schedule() for the rule and for why it is
#      reimplemented rather than imported.
#   C  non-empty diff  - `git status --porcelain` must show real pending changes
#      under WEB_DATA_DIR before any commit is attempted. Without it a publish
#      reports success while pushing nothing.
#   D  warning scan    - surfaces run_stage()'s own [WARN] and [FAIL] lines
#      from the run window. Reporting-only by default, fatal under
#      --strict-warnings. NBA's equivalent of the sibling repos' exporter-log
#      scan; because this repo logs through message() rather than a structured
#      logger, the matcher keys off .check_stage_output()'s own output format.
#      The isolated rotation stage's ">>> [ROTATION-FAILED] <unit>: ..." lines
#      (NBA#305) are listed separately and are NEVER fatal, even under
#      --strict-warnings; every other stage is scanned as before.
#   E  publish branch  - HEAD must be on the branch the aggregator's
#      sync-sports.yml actually subtree-pulls (main). The commit+push below
#      pushes `origin HEAD`, so from a feature branch the data would be
#      committed there, pushed, and reported as published while
#      sync-sports.yml went on pulling main and the site never changed. Fatal,
#      and checked BEFORE anything is committed. schedule_daily.bat's old
#      `git push origin HEAD` had exactly this hole.
#   F  payload provenance - reads the embedded `generated_at` stamp of every
#      payload that carries one and requires it to be at or after the run
#      start. This generalises run_full_pipeline.R's existing projection guard
#      from 3 payloads to however many carry a stamp, and it is the assertion
#      that catches staleness A is structurally incapable of seeing: an mtime
#      is a property of the filesystem, so any git checkout, restore, stash or
#      merge satisfies A over unchanged bytes. (That is not hypothetical -- it
#      is how MLB's two-day-stale projections survived a green run and a clean
#      tree on 2026-10-25.)
#
#   G  web contracts  - runs the web suite's `contracts` stage against the
#      UNCOMMITTED payload, so a payload whose numbers disagree with each
#      other cannot be published. Every other assertion here asks when a file
#      was written, whether its bytes changed, what the log said or whose
#      branch it is on; none reads the numbers inside. Ported from WNBA on
#      2026-10-26 -- see this assertion's own header for what prompted it.
#      Fatal, with web/tests/known-issues.json as the documented escape valve.
#
#   H  data manifest + schedule coverage (front-office#102/#191) - every
#      top-level payload is stamped in web/public/data/data_manifest.json and
#      no non-static dataset trails the schedule by more than its max_lag_days.
#      Content-dated through_date; not-game-dated payloads checked on
#      generated_at ([UNDATED]). Live runs refresh the manifest first; dry
#      runs never write it.
#
#   L  data-file lifecycle + frozen-file integrity (NBA_analytics#235) - every
#      top-level payload in web/public/data/ (excluding data_manifest.json)
#      carries a valid `lifecycle` in c("live", "season_final", "archived") in
#      data_manifest.json; any missing or unknown lifecycle fails. Any
#      `season_final` entry must also carry season, final_through_date,
#      frozen_sha256 and frozen_at, and its bytes must still match
#      frozen_sha256. In season, every file is `live`; A-H are unchanged.
#
#   R  rotation files (NBA_analytics#305) - when web/public/data/rotations/
#      exists, validate_rotation_files() (rotation_file_checks.R) must report
#      no problem: schema keys and types, key contract invariants, the
#      synthetic-data (test-fixture) guard and the betting-term guard. Fatal.
#      Passes when the directory is absent and never requires the files to be
#      fresh (they are not in WEB_DATA_FILES, so A and F never see them).
#
#      KNOWN GAP, reported rather than silently tolerated: only 2 of NBA's 12
#      published payloads carry a `generated_at` at all. F names the other ten
#      in its detail lines rather than implying it has checked them. Stamping
#      every payload is a builder change, not a gate change, and is left as
#      follow-up.
#
#   V  aggregator gates 5 and 6 (front-office#357) - runs front-office's
#      forecast-ledger check and Win Probability Added check, vendored in
#      tools/fo-contract-checks/ with a sha256 manifest, on this checkout. A
#      failing forecast_ledger.json, or failing player_wpa.json / wpa_games/,
#      is put back to its last committed version and everything else
#      publishes (non-fatal); a restored file that still fails, an edited
#      vendored copy or a missing node is FATAL. See the assertion's header.
#
# ONE DEPLOY PATH
# ---------------
# This file commits and pushes NBA_analytics and NOTHING ELSE. It does not
# subtree-pull and it does not push front-office. The aggregator's
# .github/workflows/sync-sports.yml is the single mechanism that moves the live
# site. Pushing NBA_analytics triggers no deploy on its own -- it makes the
# artifacts available for sync-sports.yml to pull on its next run or dispatch.
#
# ------------------------------------------------------------------------------
# ## Failure reproductions
# ------------------------------------------------------------------------------
# A FAILS (no mutation, nothing written):
#     Rscript -e "source('tools/publish_web.R'); print(publish_web(dry_run = TRUE, run_start = Sys.time())\$assertions_failed)"
#
# B FAILS (no mutation):
#     Rscript -e "source('tools/publish_web.R'); print(.assert_slate_agreement(published_override = list(active_slate = 99L, total_games = 1L))\$summary)"
#
# C FAILS: the DEFAULT state of a checkout whose web/ tree is already committed,
#   so no setup is required. The dry run reports "CLEAN against HEAD".
#
# E FAILS (no mutation):
#     Rscript -e "source('tools/publish_web.R'); print(publish_web(dry_run = TRUE, publish_branch = 'no-such-branch')\$assertions_failed)"
#
# D's matcher, on synthetic text, with no setup:
#     Rscript -e "source('tools/publish_web.R'); print(.scan_stage_warnings(c('>>> NBA QUANTITATIVE ENGINE v5.0 STARTED: 2026-10-25 08:00:02', '>>> [WARN] build_x.R: declared output ... was NOT rewritten')))"
#
# D with an isolated rotation failure, on synthetic text (passes even when strict):
#     Rscript -e "source('tools/publish_web.R'); r <- .assert_log_scan(c('>>> NBA QUANTITATIVE ENGINE v5.0 STARTED: 2026-10-25 08:00:02', '>>> [ROTATION-FAILED] NYK 2026-27: export failed'), TRUE); print(c(r\$pass, r\$summary))"
#
# R FAILS (no mutation): point it at the contract fixtures, which the
#   synthetic-data guard rejects:
#     Rscript -e "source('tools/publish_web.R'); print(.assert_rotation_files('web/tests/fixtures/rotations')\$summary)"
#
# V on the committed files (read-only when restore = FALSE):
#     Rscript -e "source('tools/publish_web.R'); print(.assert_fo_contract_checks(.pw_repo_root(), restore = FALSE)\$summary)"
#
# F's parser, on one real file:
#     Rscript -e "source('tools/publish_web.R'); print(.pw_payload_generated_at(WEB_JSON_MATCHUPS_SLATES))"
# ==============================================================================

# ------------------------------------------------------------------------------
# Bootstrap: setwd() to this script's project root, then source config.R by bare
# filename (repo convention - the repo root is deliberately flat).
# ------------------------------------------------------------------------------
.publish_web_project_root <- function() {
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  if (length(f) == 1 && nzchar(f) && file.exists(f)) {
    cand <- normalizePath(dirname(dirname(f)), winslash = "/", mustWork = FALSE)
    if (file.exists(file.path(cand, "config.R"))) return(cand)
  }
  # source()d (no --file=): walk up from the working directory looking for config.R.
  d <- normalizePath(getwd(), winslash = "/", mustWork = FALSE)
  for (i in 1:6) {
    if (file.exists(file.path(d, "config.R"))) return(d)
    p <- dirname(d)
    if (identical(p, d)) break
    d <- p
  }
  stop("publish_web.R: cannot locate the project root (no config.R found).")
}

local({
  root <- .publish_web_project_root()
  if (!identical(normalizePath(getwd(), winslash = "/", mustWork = FALSE), root)) setwd(root)
})

suppressPackageStartupMessages({
  library(jsonlite)
})
source("config.R")

WEB_MEDIA_DIR <- file.path(PROJECT_DIR, "web", "public", "media")
if (!dir.exists(WEB_MEDIA_DIR)) dir.create(WEB_MEDIA_DIR, recursive = TRUE)

# Synchronize media outputs (cache/*.gif, cache/*.png) into web/public/media/
.pw_sync_media <- function(dry_run = FALSE) {
  if (!dir.exists(WEB_MEDIA_DIR)) dir.create(WEB_MEDIA_DIR, recursive = TRUE)
  source_cache <- if (exists("CACHE_DIR")) CACHE_DIR else file.path(PROJECT_DIR, "cache")
  if (!dir.exists(source_cache)) return(character(0))

  media_files <- list.files(source_cache, pattern = "\\.(gif|png)$", full.names = TRUE, ignore.case = TRUE)
  copied <- character(0)
  for (mf in media_files) {
    dest <- file.path(WEB_MEDIA_DIR, basename(mf))
    if (!dry_run) {
      ok <- file.copy(mf, dest, overwrite = TRUE)
      if (ok) copied <- c(copied, dest)
    } else {
      copied <- c(copied, dest)
    }
  }
  copied
}

# ------------------------------------------------------------------------------
# Small helpers
# ------------------------------------------------------------------------------
.pw_git <- function(repo, args) {
  # cmd.exe (and Task Scheduler's .bat-launched non-interactive session) does not
  # resolve HOME the way Git Bash does, so git can't find ~/.gitconfig and refuses
  # to commit with "unable to auto-detect email address" (NFL_analytics#53). Pass
  # identity explicitly via -c so commits don't depend on HOME/USERPROFILE
  # resolution in the invoking shell.
  # R on Windows rewrites HOME to "<USERPROFILE>/Documents", while Git for
  # Windows stores ~/.gitconfig at "<USERPROFILE>/.gitconfig". Point HOME at
  # USERPROFILE when .gitconfig lives there so both git config and git commit
  # resolve the user's global git config and credential helper.
  up <- Sys.getenv("USERPROFILE", "")
  if (nzchar(up) && file.exists(file.path(up, ".gitconfig"))) {
    Sys.setenv(HOME = up)
  }
  # `git rebase` writes commits too (the publish push step rebases onto
  # origin), so it gets the same explicit identity as `git commit`.
  if (args[1] %in% c("commit", "rebase")) {
    user_name <- Sys.getenv("GIT_AUTHOR_NAME", Sys.getenv("GIT_COMMITTER_NAME", ""))
    user_email <- Sys.getenv("GIT_AUTHOR_EMAIL", Sys.getenv("GIT_COMMITTER_EMAIL", ""))
    if (!nzchar(user_name) || !nzchar(user_email)) {
      cfg <- suppressWarnings(system2("git", c("-C", shQuote(repo), "config", "--global", "--get-regexp", "^user\\."),
                                       stdout = TRUE, stderr = TRUE,
                                       env = paste0("HOME=", Sys.getenv("USERPROFILE", Sys.getenv("HOME")))))
      if (is.null(attr(cfg, "status"))) {
        for (line in cfg) {
          if (startsWith(line, "user.name ")) user_name <- sub("^user\\.name ", "", line)
          if (startsWith(line, "user.email ")) user_email <- sub("^user\\.email ", "", line)
        }
      }
    }
    if (nzchar(user_name) && nzchar(user_email)) {
      args <- c("-c", shQuote(paste0("user.name=", user_name)),
                "-c", shQuote(paste0("user.email=", user_email)), args)
    }
  }
  out <- suppressWarnings(system2("git", c("-C", shQuote(repo), args),
                                  stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status")
  list(ok = is.null(status) || identical(as.integer(status), 0L),
       out = if (is.null(out)) character(0) else as.character(out))
}

.pw_repo_root <- function(start = getwd()) {
  r <- .pw_git(start, c("rev-parse", "--show-toplevel"))
  if (!r$ok || !length(r$out)) return(NA_character_)
  normalizePath(r$out[1], winslash = "/", mustWork = FALSE)
}

.pw_rel_to_repo <- function(path, repo_root) {
  if (is.na(repo_root)) return(path)
  p <- normalizePath(path, winslash = "/", mustWork = FALSE)
  r <- paste0(sub("/$", "", repo_root), "/")
  if (startsWith(p, r)) substring(p, nchar(r) + 1L) else p
}

# ------------------------------------------------------------------------------
# Run-start discovery.
#
# This repo has no structured logger. run_full_pipeline.R:6-9 prints
#   >>> NBA QUANTITATIVE ENGINE v5.0 STARTED: 2026-10-25 08:00:02
# through message(), and schedule_daily.bat redirects that into
# config.R's LOG_FILE. That banner is the only machine-readable run marker in
# the repo, so it is what this parses. The version number is matched loosely
# ("ENGINE.*STARTED") on purpose: the banner has been through at least one
# version bump, and a gate that silently stops finding the run start after the
# next one would fail open, which is the whole failure class this file exists
# to prevent. Overridable for tests and for republishing a historical run.
# ------------------------------------------------------------------------------
.pw_detect_run_start <- function(log_lines) {
  hits <- grep("NBA QUANTITATIVE ENGINE.*STARTED", log_lines)
  if (!length(hits)) return(NA)
  last <- log_lines[tail(hits, 1)]
  ts <- sub("^.*STARTED:[[:space:]]*", "", last)
  ts <- sub("[[:space:]]*$", "", ts)
  as.POSIXct(ts, format = "%Y-%m-%d %H:%M:%S", tz = "")
}

# ------------------------------------------------------------------------------
# ASSERTION A - mtime freshness
# ------------------------------------------------------------------------------
.assert_mtime_freshness <- function(run_start, kept = character(0)) {
  files <- WEB_DATA_FILES          # <- the twelve names come from config.R ONLY
  files <- files[!(basename(files) %in% kept & file.exists(files))]
  info  <- file.info(files)
  stale <- character(0)
  rows  <- vector("list", length(files))
  for (i in seq_along(files)) {
    f  <- files[i]
    mt <- info$mtime[i]
    present <- !is.na(info$size[i])
    fresh <- present && !is.na(mt) && !is.na(run_start) && mt > run_start
    rows[[i]] <- sprintf("    %-9s %-40s mtime=%s", if (fresh) "[FRESH]" else "[STALE]",
                         basename(f),
                         if (present && !is.na(mt)) format(mt, "%Y-%m-%d %H:%M:%S") else "<absent>")
    if (!fresh) stale <- c(stale, f)
  }
  list(id = "A", name = "mtime freshness (WEB_DATA_FILES newer than run start)",
       pass = length(stale) == 0, fatal = TRUE,
       detail = unlist(rows), stale = stale,
       summary = sprintf("%d/%d published datasets regenerated after run start %s",
                         length(files) - length(stale), length(files),
                         if (is.na(run_start)) "<unknown>" else format(run_start, "%Y-%m-%d %H:%M:%S")))
}

# ------------------------------------------------------------------------------
# ASSERTION B - slate agreement.
#
# Independent re-derivation of the published slate header from the schedule
# cache, using the same documented rule as build_matchups_dataset.R:
#   * drop TBD-vs-TBD fixtures -- ESPN ships NBA Cup knockout placeholders
#     before the groups finish, and they are not games yet
#     (build_matchups_dataset.R:229-236);
#   * season_start = the earliest remaining game date;
#   * slate index = floor((date - season_start) / 7) + 1;
#   * active slate = the slate whose date span contains today, else the first
#     slate before the season opens and the last one after it ends.
#
# The RULE is reimplemented here rather than imported, and that is the point:
# sourcing build_matchups_dataset.R would make this an echo of the thing under
# test (and would re-run a hoopR pull). What IS imported is every CONSTANT
# (MATCHUPS_HOOPR_SEASON, CACHE_MATCHUPS_SCHEDULE, WEB_JSON_MATCHUPS_SLATES),
# per CLAUDE.md's single-source-of-truth rule -- constants from config.R, logic
# independent. MATCHUPS_HOOPR_SEASON moved into config.R for exactly this
# reason; see the note there, and note that it is deliberately NOT
# CURRENT_SEASON.
# ------------------------------------------------------------------------------
.compute_slate_from_schedule <- function(season = MATCHUPS_HOOPR_SEASON,
                                         schedule_path = NULL) {
  if (is.null(schedule_path)) schedule_path <- CACHE_MATCHUPS_SCHEDULE(season)
  empty <- list(active_slate = NA_integer_, total_games = NA_integer_,
                season_start = NA, season_end = NA, path = schedule_path, note = NULL)
  if (!file.exists(schedule_path)) {
    empty$note <- sprintf("%s is absent", basename(schedule_path))
    return(empty)
  }
  sched <- tryCatch(as.data.frame(readRDS(schedule_path)), error = function(e) NULL)
  if (is.null(sched)) {
    empty$note <- "schedule cache unreadable"
    return(empty)
  }
  need <- c("game_date", "home_short_display_name", "away_short_display_name")
  if (!all(need %in% names(sched))) {
    empty$note <- sprintf("schedule cache lacks %s",
                          paste(setdiff(need, names(sched)), collapse = ", "))
    return(empty)
  }

  tbd <- sched$home_short_display_name == "TBD" | sched$away_short_display_name == "TBD"
  tbd[is.na(tbd)] <- FALSE
  s <- sched[!tbd, , drop = FALSE]
  gd <- as.Date(s$game_date)
  s <- s[!is.na(gd), , drop = FALSE]
  gd <- gd[!is.na(gd)]
  if (!nrow(s)) {
    empty$note <- "no dated games in the schedule cache"
    return(empty)
  }

  season_start <- min(gd)
  season_end   <- max(gd)
  slate <- as.integer(floor(as.numeric(gd - season_start) / 7) + 1)
  bounds <- data.frame(slate = slate, date = gd)
  starts <- tapply(bounds$date, bounds$slate, min)
  ends   <- tapply(bounds$date, bounds$slate, max)
  ids    <- as.integer(names(starts))
  starts <- as.Date(starts, origin = "1970-01-01")
  ends   <- as.Date(ends,   origin = "1970-01-01")

  today <- Sys.Date()
  in_today <- ids[starts <= today & ends >= today]
  active <- if (length(in_today) > 0) min(in_today)
            else if (today < season_start) min(ids)
            else max(ids)

  list(active_slate = as.integer(active),
       total_games = as.integer(nrow(s)),
       season_start = season_start, season_end = season_end,
       path = schedule_path, note = NULL)
}

.assert_slate_agreement <- function(season = MATCHUPS_HOOPR_SEASON,
                                    published_override = NULL) {
  computed <- .compute_slate_from_schedule(season)
  note <- computed$note
  published <- list(active_slate = NA_integer_, total_games = NA_integer_)

  if (!is.null(published_override)) {
    published <- published_override
  } else if (!file.exists(WEB_JSON_MATCHUPS_SLATES)) {
    note <- c(note, sprintf("%s is absent", basename(WEB_JSON_MATCHUPS_SLATES)))
  } else {
    j <- tryCatch(jsonlite::fromJSON(WEB_JSON_MATCHUPS_SLATES, simplifyVector = TRUE),
                  error = function(e) {
                    note <<- c(note, paste("unparseable JSON:", conditionMessage(e)))
                    NULL
                  })
    if (!is.null(j)) {
      if (!is.null(j$active_slate)) published$active_slate <- as.integer(j$active_slate[1])
      if (!is.null(j$total_games))  published$total_games  <- as.integer(j$total_games[1])
    }
  }

  have <- !is.na(computed$active_slate) && !is.na(published$active_slate) &&
          !is.na(computed$total_games) && !is.na(published$total_games)
  pass <- have &&
          identical(computed$active_slate, published$active_slate) &&
          identical(computed$total_games, published$total_games)

  list(id = "B", name = "slate agreement (schedule cache vs published matchups_slates)",
       pass = pass, fatal = TRUE,
       computed = computed, published = published,
       detail = c(
         sprintf("    recomputed from %-30s : slate=%s games=%s", basename(computed$path),
                 ifelse(is.na(computed$active_slate), "<NA>", computed$active_slate),
                 ifelse(is.na(computed$total_games), "<NA>", computed$total_games)),
         sprintf("    published in    %-30s : slate=%s games=%s", basename(WEB_JSON_MATCHUPS_SLATES),
                 ifelse(is.na(published$active_slate), "<NA>", published$active_slate),
                 ifelse(is.na(published$total_games), "<NA>", published$total_games)),
         sprintf("    hoopR season    : %d (NOT CURRENT_SEASON - see config.R)", as.integer(season)),
         if (length(note)) paste("    note:", note)),
       summary = sprintf("slate computed=%s published=%s | games computed=%s published=%s",
                         ifelse(is.na(computed$active_slate), "<NA>", computed$active_slate),
                         ifelse(is.na(published$active_slate), "<NA>", published$active_slate),
                         ifelse(is.na(computed$total_games), "<NA>", computed$total_games),
                         ifelse(is.na(published$total_games), "<NA>", published$total_games)))
}

# ------------------------------------------------------------------------------
# ASSERTION C - non-empty diff under the published tree (web/public/data or
# web/public/media). Resolved against the RUNTIME git root, never a hardcoded
# path, so a worktree is reported against its own repository.
# Media-only changes (e.g. Slot C regenerating nba_predictions_today.png on a
# quiet night when JSON payloads are unchanged) are valid publishes (#130).
# ------------------------------------------------------------------------------
.assert_nonempty_diff <- function(repo_root) {
  if (is.na(repo_root)) {
    return(list(id = "C", name = "non-empty diff under web/public/data or web/public/media",
                pass = FALSE, fatal = TRUE, changed = character(0), paths = character(0),
                detail = "    could not resolve a git repository for the working directory",
                summary = "no git repo"))
  }
  rel_data <- .pw_rel_to_repo(WEB_DATA_DIR, repo_root)
  rel_media <- if (exists("WEB_MEDIA_DIR") && nzchar(WEB_MEDIA_DIR)) {
    .pw_rel_to_repo(WEB_MEDIA_DIR, repo_root)
  } else {
    character(0)
  }
  watch_paths <- unique(c(rel_data, rel_media))
  r <- .pw_git(repo_root, c("status", "--porcelain", "--", watch_paths))
  changed <- if (r$ok) r$out[nzchar(r$out)] else character(0)
  list(id = "C", name = "non-empty diff under web/public/data or web/public/media",
       pass = length(changed) > 0, fatal = TRUE, changed = changed, paths = rel_data,
       detail = if (length(changed)) paste0("    ", changed)
                else sprintf("    CLEAN against HEAD - nothing to publish (repo: %s)", repo_root),
       summary = sprintf("%d pending change(s) under %s", length(changed),
                         paste(watch_paths, collapse = ", ")))
}

# ------------------------------------------------------------------------------
# ASSERTION D - stage warning scan for the run window.
#
# run_stage() and .check_stage_output() report through message(), in two fixed
# shapes (run_full_pipeline.R:40-46):
#     >>> [WARN] <script>: declared output '<path>' was NOT rewritten ...
#     >>> [FAIL] <script>: ...
# and run_stage() reports a crashed stage through warning() as
#     >>> [FAILED] <script>: <message>
# The log carries no per-line timestamps, so the run window is taken as
# "everything after the last run-start banner" rather than by parsing times --
# which is exactly as precise here, since the banner is printed once per run.
#
# ISOLATED ROTATION FAILURES (NBA_analytics#305). The rotation stage
# (build_rotation_dataset.R) never throws; it reports each failed unit as
#     >>> [ROTATION-FAILED] <unit>: <reason>
# and keeps that unit's last good files. That tag is NOT one of the three
# shapes above (.scan_stage_warnings()'s pattern needs WARN/FAIL/FAILED right
# after the bracket), so it never counts as a stage warning. D lists those
# lines separately (.scan_rotation_failures()) in its detail and summary and
# never fails on them, even with fail_on_warnings (--strict-warnings). Every
# other stage is scanned exactly as before. Today D is reporting-only in the
# scheduled run anyway (schedule_daily.bat's default mode passes --publish
# without --strict-warnings), so this matters only in the strict modes.
# ------------------------------------------------------------------------------
.pw_run_window <- function(log_lines) {
  starts <- grep("NBA QUANTITATIVE ENGINE.*STARTED", log_lines)
  if (length(starts)) log_lines[tail(starts, 1):length(log_lines)] else log_lines
}

.scan_stage_warnings <- function(log_lines) {
  window <- .pw_run_window(log_lines)
  hits <- grep(">>> \\[(WARN|FAIL|FAILED)\\]", window, value = TRUE)
  # The gate's own blank-row lines (below) are not a stage's warning: a second gate
  # run in the same window must not count it, or fail on it in the strict modes.
  as.character(hits[!grepl(.PW_TSQ_MARK, hits, fixed = TRUE)])
}

.scan_rotation_failures <- function(log_lines) {
  window <- .pw_run_window(log_lines)
  as.character(grep(">>> \\[ROTATION-FAILED\\]", window, value = TRUE))
}

# ISOLATED CAP-SHEET FAILURE: the pipeline logs ">>> [CAP-SHEET-FAILED]" and
# leaves the last good cba_cap_sheet.json. A, F and H then skip that one file's
# freshness so it cannot block the other pages; G still validates its contents.
.pw_scan_cap_sheet_failures <- function(log_lines) {
  as.character(grep(">>> \\[CAP-SHEET-FAILED\\]", .pw_run_window(log_lines), value = TRUE))
}

# SKIPPED LEAGUE LEADERS GAME WINDOWS (ruling R12): the leaders stage writes
# player_leaders.json without its Last 5/9/18 game windows and logs
# ">>> [LEADERS] game windows skipped: <msg>". D lists that line as isolated and
# names it in its summary, and never fails on it (not even with
# fail_on_warnings): the season cards are published as usual.
.pw_scan_leaders_windows_skipped <- function(log_lines) {
  as.character(grep(">>> \\[LEADERS\\] game windows skipped:", .pw_run_window(log_lines), value = TRUE))
}

# ISOLATED BOARD FAILURES: the same rule as the cap sheet, for the Change board.
# Its stage logs its own marker and leaves its last good file.
# `parts` and `check` repeat the builder's CB_BOARD_PARTS and cb_is_board (a Change
# board also has date_display and no `boards`); tests/test_change_board.R keeps them
# in step. check = NULL: parts only. (The Hot Players board was retired into the
# League Leaders windows; its marker and file are no longer read.)
.PW_BOARDS <- list(
  list(file = "change_board.json", marker = "CHANGE-BOARD-FAILED", label = "Change board", parts = c("windows", "rules"),
       check = function(j) is.character(j$date_display) && length(j$date_display) == 1L && is.null(j$boards)))

.pw_scan_board_failures <- function(log_lines, marker) {
  as.character(grep(sprintf(">>> \\[%s\\]", marker), .pw_run_window(log_lines), value = TRUE))
}

# A kept board is exempt only while it is this season's board; D then reports how
# many days old it is (never fatal). A kept board from another season is also exempt
# but D raises a WRONG SEASON warning (owner 2026-12-21: "Only alert").
# A kept board older than .PW_BOARD_WARN_DAYS gets a [WARN] line in D (non-fatal).
# Readable means a "YYYY-YY" season AND the board's own parts (lists): a file holding
# only a season is not a board to keep. A board with a `check` must also pass it.
.PW_BOARD_WARN_DAYS <- 3L
.pw_board_kept <- function(file, parts, web_data_dir = WEB_DATA_DIR, season = CURRENT_SEASON, now = Sys.time(), check = NULL) {
  p <- file.path(web_data_dir, file)
  j <- if (file.exists(p)) tryCatch(jsonlite::fromJSON(p, simplifyVector = FALSE), error = function(e) NULL)
  want <- sprintf("%d-%02d", as.integer(season) - 1L, as.integer(season) %% 100L)
  t <- if (is.character(j$generated_at) && length(j$generated_at) == 1L) as.POSIXct(j$generated_at, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC") else NA
  readable <- is.list(j) && is.character(j$season) && length(j$season) == 1L && isTRUE(grepl("^\\d{4}-\\d{2}$", j$season)) &&
    all(vapply(parts, function(k) is.list(j[[k]]), logical(1))) && (is.null(check) || isTRUE(check(j)))
  list(ok = readable && identical(j$season, want), readable = readable, season = if (is.character(j$season)) j$season[1] else "none", want = want,
       days = if (is.na(t)) NA_integer_ else as.integer(floor(difftime(now, t, units = "days"))))
}

# One board's failure state for D: hits (marker lines), k (kept file), stale (another
# season's), bad (no readable board: D fails), old (kept board past the warn days).
.pw_board_state <- function(b, log_lines, web_data_dir, season, now) {
  hits <- .pw_scan_board_failures(log_lines, b$marker)
  k <- if (length(hits)) .pw_board_kept(b$file, b$parts, web_data_dir, season, now, b$check)
  list(b = b, hits = hits, k = k,
       stale = length(hits) > 0 && k$readable && !k$ok,
       bad = length(hits) > 0 && !k$readable,
       old = length(hits) > 0 && k$ok && !is.na(k$days) && k$days > .PW_BOARD_WARN_DAYS)
}

.pw_kept_files <- function(log_lines, web_data_dir = WEB_DATA_DIR, season = CURRENT_SEASON) {
  c(if (length(.pw_scan_cap_sheet_failures(log_lines))) "cba_cap_sheet.json",
    unlist(lapply(.PW_BOARDS, function(b)
      if (length(.pw_scan_board_failures(log_lines, b$marker)) && .pw_board_kept(b$file, b$parts, web_data_dir, season, check = b$check)$readable) b$file)),
    character(0))
}

# BLANK SHOT QUALITY ROWS (NBA_analytics#663, #667): a game with no play-by-play
# leaves both teams' rolling shot quality rows blank with a reason, and gate G
# accepts up to four such teams. D says so in the log and the Discord post, so a
# blank that lasts for days is seen, with the count against G's cap
# (NBA_analytics#669). It is never fatal, not even with fail_on_warnings, and it
# changes nothing G accepts or blocks.
# Returns the blank teams by window, in the file's window order. Attribute
# "reasons": each blank team's recorded reasons (null_reasons$row on both ends,
# every window), NA where an end records none.
.pw_shot_quality_blanks <- function(web_data_dir = WEB_DATA_DIR) {
  p <- file.path(web_data_dir, "momentum_board.json")
  tsq <- if (file.exists(p)) tryCatch(jsonlite::fromJSON(p, simplifyVector = FALSE)$team_shot_quality, error = function(e) NULL)
  out <- list(); why <- list()
  for (k in as.character(unlist(tsq$windows))) {
    for (r in tsq$by_window[[k]]$rows) {
      if (!is.list(r) || !isFALSE(r$complete)) next   # not a row object, or a complete row
      team <- if (is.character(r$team) && length(r$team) == 1L && nzchar(trimws(r$team))) r$team else "unknown team"
      out[[k]] <- sort(c(out[[k]], team))
      for (e in c("offence", "defence")) {
        x <- r[[e]]$null_reasons$row
        why[[team]] <- unique(c(why[[team]], if (is.character(x) && length(x) == 1L && nzchar(trimws(x))) x else NA_character_))
      }
    }
  }
  attr(out, "reasons") <- why
  out
}

# The cap gate G applies, read from the test helper that owns it so the two cannot
# drift. NA when the helper cannot be read; the line then gives the count alone.
.PW_TSQ_HELPER <- file.path("web", "tests", "helpers", "shotQualityBlanks.ts")
.pw_shot_quality_cap <- function(helper = file.path(PROJECT_DIR, .PW_TSQ_HELPER)) {
  src <- if (file.exists(helper)) readLines(helper, warn = FALSE) else character(0)
  m <- regmatches(src, regexec("^export const MAX_BLANK_TEAMS = ([0-9]+);", src))
  n <- unlist(lapply(m, function(x) if (length(x) == 2L) x[2]))
  if (length(n) == 1L) as.integer(n) else NA_integer_
}

.PW_TSQ_MARK <- "publish_web: rolling shot quality "
.PW_TSQ_BLANK_MARK <- paste0(.PW_TSQ_MARK, "is blank for")
.PW_TSQ_UNREAD_MARK <- paste0(.PW_TSQ_MARK, "blank-row check could not be read")
.pw_shot_quality_blank_count <- function(blanks, cap = .pw_shot_quality_cap()) {
  n <- length(unique(unlist(blanks)))
  if (is.na(cap)) sprintf("%d team(s)", n) else sprintf("%d of at most %d team(s)", n, cap)
}
# What the rows themselves record, in words. One reason shared by every blank
# row is quoted; a missing or differing reason is said plainly, with its teams.
.pw_shot_quality_blank_reasons <- function(blanks) {
  why <- attr(blanks, "reasons")
  teams <- sort(unique(unlist(blanks)))
  pairs <- do.call(rbind, lapply(teams, function(t) data.frame(team = t, reason = if (length(why[[t]])) why[[t]] else NA_character_, stringsAsFactors = FALSE)))
  tidy <- function(x) substr(gsub("[[:space:]]+", " ", x), 1L, 120L)
  given <- unique(pairs$reason[!is.na(pairs$reason)])
  none <- unique(pairs$team[is.na(pairs$reason)])
  if (length(given) == 1L && !length(none)) return(sprintf("the recorded reason is \"%s\"", tidy(given)))
  if (!length(given)) return(sprintf("the rows record no reason (%s)", paste(none, collapse = ", ")))
  parts <- c(vapply(given, function(g) sprintf("\"%s\" (%s)", tidy(g), paste(unique(pairs$team[which(pairs$reason == g)]), collapse = ", ")), character(1)),
             if (length(none)) sprintf("no reason recorded (%s)", paste(none, collapse = ", ")))
  paste("the rows do not record one shared reason:", paste(parts, collapse = "; "))
}

.pw_shot_quality_blank_line <- function(blanks, cap = .pw_shot_quality_cap()) {
  if (!length(blanks)) return(character(0))
  sprintf(">>> [WARN] %s %s (%s) in window(s) %s; %s.",
          .PW_TSQ_BLANK_MARK, .pw_shot_quality_blank_count(blanks, cap),
          paste(sort(unique(unlist(blanks))), collapse = ", "), paste(names(blanks), collapse = ", "),
          .pw_shot_quality_blank_reasons(blanks))
}

# The warning path must never stop the gate or hide its report: any error while
# reading the block becomes one [WARN] line with the error message.
.pw_shot_quality_blank_report <- function(web_data_dir = WEB_DATA_DIR, cap = .pw_shot_quality_cap()) {
  tryCatch(.pw_shot_quality_blank_line(.pw_shot_quality_blanks(web_data_dir), cap),
           error = function(e) sprintf(">>> [WARN] %s: %s", .PW_TSQ_UNREAD_MARK,
                                       substr(gsub("[[:space:]]+", " ", conditionMessage(e)), 1L, 200L)))
}

.assert_log_scan <- function(log_lines, fail_on_warnings, web_data_dir = WEB_DATA_DIR,
                             season = CURRENT_SEASON, now = Sys.time(), tsq_cap = .pw_shot_quality_cap()) {
  warns <- .scan_stage_warnings(log_lines)
  rot <- .scan_rotation_failures(log_lines)
  cap <- .pw_scan_cap_sheet_failures(log_lines)
  lws <- .pw_scan_leaders_windows_skipped(log_lines)
  tsq_blank <- .pw_shot_quality_blank_report(web_data_dir, tsq_cap)
  tsq_unread <- any(grepl(.PW_TSQ_UNREAD_MARK, tsq_blank, fixed = TRUE))
  bs <- lapply(.PW_BOARDS, .pw_board_state, log_lines = log_lines, web_data_dir = web_data_dir, season = season, now = now)
  any_bad <- any(vapply(bs, function(x) x$bad, logical(1)))   # a failed board with nothing readable to keep: D fails
  isolated <- c(rot, cap, lws, unlist(lapply(bs, function(x) if (!x$bad) x$hits)))
  board_detail <- unlist(lapply(bs, function(x) { f <- x$b$file; c(
    if (x$bad) paste0("    [BLOCK]    ", x$hits, sprintf(" (no readable %s to keep)", f)),
    # Owner, 2026-12-21 ("Only alert"): a kept board from another season warns and never blocks.
    if (x$stale) sprintf("    [WARN]     WRONG SEASON: the kept %s is season %s, not %s; the site shows last season's board until the stage succeeds", f, x$k$season, x$k$want),
    if (x$old) sprintf("    [WARN]     the kept %s was built %d days ago; the %s stage has failed since", f, x$k$days, x$b$label)) }))
  board_summary <- paste(vapply(bs, function(x) { l <- x$b$label
    if (x$bad) sprintf("; %s FAILED and there is no readable board to keep (fatal)", l)
    else if (x$stale) sprintf("; %s FAILED, kept board is season %s, not %s (WARN: wrong season; not counted as a failure)", l, x$k$season, x$k$want)
    else if (length(x$hits)) sprintf("; %s FAILED, last good file kept, built %s day(s) ago (%snot counted as a failure)", l, x$k$days, if (x$old) "WARN: stale; " else "")
    else "" }, character(1)), collapse = "")
  list(id = "D", name = "stage [WARN]/[FAIL] scan of the pipeline log",
       pass = !(fail_on_warnings && length(warns) > 0) && !any_bad,
       fatal = fail_on_warnings || any_bad,
       warnings = warns,
       rotation_failures = rot,
       shot_quality_blanks = tsq_blank,
       detail = c(if (length(warns)) paste0("    ", warns)
                  else "    no stage [WARN]/[FAIL] lines since the last run-start banner",
                  if (length(isolated)) paste0("    [ISOLATED, never fatal] ", isolated),
                  if (length(tsq_blank)) paste0("    ", tsq_blank),
                  board_detail),
       summary = sprintf("%d stage warning(s) surfaced%s%s%s%s%s%s", length(warns),
                         if (fail_on_warnings) " (fatal)" else " (reported, non-fatal)",
                         if (length(rot)) sprintf("; %d isolated rotation failure(s) (never fatal)", length(rot)) else "",
                         if (length(cap)) "; cap sheet FAILED, last good file kept (never fatal)" else "",
                         if (length(lws)) "; League Leaders game windows skipped (never fatal)" else "",
                         if (tsq_unread) "; blank-row check of rolling shot quality could not be read (never fatal)"
                         else if (length(tsq_blank)) "; rolling shot quality rows blank (never fatal)" else "",
                         board_summary))
}

# ------------------------------------------------------------------------------
# ASSERTION E - publish branch.
# ------------------------------------------------------------------------------
.pw_current_branch <- function(repo_root) {
  if (is.na(repo_root)) return(NA_character_)
  r <- .pw_git(repo_root, c("rev-parse", "--abbrev-ref", "HEAD"))
  if (!r$ok || !length(r$out)) return(NA_character_)
  b <- trimws(r$out[1])
  if (!nzchar(b) || identical(b, "HEAD")) NA_character_ else b
}

.assert_publish_branch <- function(repo_root, publish_branch) {
  branch <- .pw_current_branch(repo_root)
  pass <- !is.na(branch) && identical(branch, publish_branch)
  list(id = "E", name = "publish branch (HEAD is the ref the aggregator pulls)",
       pass = pass, fatal = TRUE, branch = branch,
       detail = c(sprintf("    HEAD is on                 : %s",
                          ifelse(is.na(branch), "<detached HEAD or no repo>", branch)),
                  sprintf("    sync-sports.yml pulls      : %s", publish_branch),
                  if (!pass)
                    "    note: `push origin HEAD` would land on a ref CI never reads - the push would succeed and the site would not change."),
       summary = sprintf("HEAD=%s expected=%s",
                         ifelse(is.na(branch), "<NA>", branch), publish_branch))
}

# ------------------------------------------------------------------------------
# ASSERTION F - payload provenance.
#
# Reads the `generated_at` stamp out of each WEB_DATA_FILES payload that has one
# and requires it to be no older than the run start. Generalises
# run_full_pipeline.R's existing projection publish guard to every stamped
# payload; see this file's header for why an mtime assertion cannot do this job.
#
# Only the top of each file is read: these payloads reach several MB and
# `generated_at` is written in the first object, so slurping the whole document
# through jsonlite to reach one scalar would slow every scheduled run for
# nothing. The regex is anchored on the key, not on a position.
#
# Timezone: NBA's two stamped payloads disagree with each other --
# projections_models_metadata.json writes "...Z" (UTC) and
# matchups_slates.json writes no suffix (local). Both are honoured rather than
# assumed: a trailing Z is parsed as UTC, its absence as local time. Guessing
# one convention for both would have made one of the two off by the UTC offset,
# which on a 08:00 local run is four hours -- easily enough to turn a fresh
# payload stale or a stale one fresh.
# ------------------------------------------------------------------------------
.pw_payload_generated_at <- function(path, head_bytes = 4096L) {
  if (!file.exists(path)) return(NA)
  con <- file(path, open = "rb")
  on.exit(close(con), add = TRUE)
  raw <- readBin(con, "raw", n = head_bytes)
  txt <- rawToChar(raw[raw != as.raw(0)])
  Encoding(txt) <- "UTF-8"
  m <- regmatches(txt, regexpr('"generated_at"[[:space:]]*:[[:space:]]*"[^"]+"', txt))
  if (!length(m)) return(NA)
  val <- sub('^.*:[[:space:]]*"([^"]+)".*$', "\\1", m[1])
  if (grepl("Z$", val)) {
    as.POSIXct(sub("Z$", "", val), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC")
  } else {
    as.POSIXct(val, format = "%Y-%m-%dT%H:%M:%S", tz = "")
  }
}

.assert_payload_provenance <- function(run_start, kept = character(0)) {
  files <- WEB_DATA_FILES
  files <- files[!(basename(files) %in% kept & file.exists(files))]
  rows <- character(0)
  stale <- character(0)
  unstamped <- character(0)
  for (f in files) {
    g <- .pw_payload_generated_at(f)
    if (is.na(g)) {
      unstamped <- c(unstamped, basename(f))
      next
    }
    fresh <- !is.na(run_start) && g >= run_start
    if (!fresh) stale <- c(stale, basename(f))
    rows <- c(rows, sprintf("    %-9s %-40s generated_at=%s",
                            if (fresh) "[FRESH]" else "[STALE]", basename(f),
                            format(g, "%Y-%m-%d %H:%M:%S %Z")))
  }
  if (length(unstamped)) {
    rows <- c(rows,
              sprintf("    [NO STAMP] %d payload(s) carry no generated_at, so F cannot speak for them:",
                      length(unstamped)),
              paste0("               ", unstamped))
  }
  list(id = "F", name = "payload provenance (embedded generated_at at or after run start)",
       pass = length(stale) == 0, fatal = TRUE,
       stale = stale, unstamped = unstamped,
       detail = rows,
       summary = sprintf("%d stamped payload(s) fresh, %d stale, %d carry no stamp",
                         length(files) - length(stale) - length(unstamped),
                         length(stale), length(unstamped)))
}

# ------------------------------------------------------------------------------
# ASSERTION G - web dataset contracts.
#
# Ported from WNBA Analytics' tools/publish_web.R on 2026-10-26, the same day
# and for the same reason: WNBA's gate reported all six of its assertions PASS
# at 08:01 over payloads its own web contract suite rejects -- projected wins
# summing to 331.00 against the total_schedule_games = 330 published beside
# them.
#
# The hole is not WNBA's. Every assertion in this file asks WHEN a payload was
# written, WHETHER its bytes changed, WHAT the log said or WHOSE branch it is
# on. None of them reads the numbers inside and asks whether they agree with
# each other, so a fresh, diffed, correctly-stamped payload full of wrong
# numbers clears every one of them.
#
# The suite that does ask already exists in this repo and runs in CI -- but CI
# runs over the COMMITTED tree, i.e. after a publish, which is too late to
# stop one. G points the same assertions at the UNCOMMITTED payload, through
# the suite's own `contracts` and `components` stages (`--only=contracts,components`).
# Vitest over JSON + jsdom component renders against the real web/public/data/*.json
# payloads, with no Next.js build and no browser.
#
# ONLY `contracts,components`. typecheck, lint, build and e2e are claims about
# the code, and the code is not what this gate is deciding about.
#
# Lettered G in all three repos even though this file has A to F, so the
# letter means the same thing in every sport's report.
#
# FATAL, with a documented escape valve: web/tests/known-issues.json. The
# runner reports a listed failure as KNOWN and still exits 0, so a defect
# judged shippable stays shippable - once someone has written down its id,
# severity, title and fix. An UNDOCUMENTED contract failure blocks the
# publish. That is the policy the merge gate already runs on; this reuses it
# rather than inventing a second one.
#
# "Cannot verify" is fatal too, not a silent pass: an absent web/node_modules
# means the check did not run, which is not the same as the check passing.
# --skip-contracts overrides that deliberately and says so in the report.
# ------------------------------------------------------------------------------
.PW_WEB_DIR     <- "web"
.PW_WEB_RUNNER  <- file.path("scripts", "run-test-suite.mjs")

.pw_contract_result <- function(pass, fatal, summary, detail) {
  list(id = "G", name = "web dataset contracts & components (vitest node + jsdom)",
       pass = pass, fatal = fatal, summary = summary, detail = detail)
}

# Web dependency guard (front-office#252). G must run the suite with the
# packages web/package-lock.json pins. On 2026-12-03/04 the primary checkout
# still had vitest 4.1.12 installed under a 5.1.2 lockfile (nothing on the
# scheduled path ran `npm ci` after the upgrade), vitest 4 ignored the config's
# 15 s testTimeout, and slow component tests failed G at random at 5 s.
#
# .pw_web_deps_drift() compares the lockfile's packages with npm's hidden
# lockfile (node_modules/.package-lock.json, rewritten by every install) and
# returns one line per difference; empty means in step. Optional packages that
# are absent were skipped by npm for this platform and are not drift.
.pw_web_deps_drift <- function(web_dir) {
  lock_path   <- file.path(web_dir, "package-lock.json")
  hidden_path <- file.path(web_dir, "node_modules", ".package-lock.json")
  if (!file.exists(lock_path)) return("web/package-lock.json is absent")
  if (!file.exists(hidden_path)) return("node_modules/.package-lock.json is absent (no npm install record)")
  rd <- function(p) tryCatch(jsonlite::fromJSON(p, simplifyVector = FALSE)$packages, error = function(e) NULL)
  lock <- rd(lock_path); inst <- rd(hidden_path)
  if (is.null(lock)) return("web/package-lock.json has no readable packages map")
  if (is.null(inst)) return("node_modules/.package-lock.json has no readable packages map")
  out <- character(0)
  for (k in names(lock)) {
    if (!startsWith(k, "node_modules/")) next
    want <- lock[[k]]$version
    have <- inst[[k]]$version
    name <- sub("^.*node_modules/", "", k)
    if (is.null(have)) {
      if (!isTRUE(lock[[k]]$optional)) out <- c(out, sprintf("%s: not installed, lockfile %s", name, want))
    } else if (!identical(have, want)) {
      out <- c(out, sprintf("%s: installed %s, lockfile %s", name, have, want))
    }
  }
  out
}

.pw_npm_ci <- function(web_dir) {
  old_wd <- getwd(); on.exit(setwd(old_wd), add = TRUE)
  setwd(web_dir)
  args <- c("ci", "--no-audit", "--no-fund")
  out <- if (.Platform$OS.type == "windows") {
    suppressWarnings(system2("cmd.exe", c("/c", "npm", args), stdout = TRUE, stderr = TRUE))
  } else {
    suppressWarnings(system2("npm", args, stdout = TRUE, stderr = TRUE))
  }
  st <- attr(out, "status")
  if (is.null(st)) 0L else as.integer(st)
}

# Reinstall only when the install is out of step, then re-check. Returns
# list(ok, detail); detail lines go into G's report either way.
.pw_ensure_web_deps <- function(web_dir, install = .pw_npm_ci) {
  drift <- .pw_web_deps_drift(web_dir)
  if (!length(drift)) {
    return(list(ok = TRUE, detail = "    [DEPS]    web/node_modules matches package-lock.json"))
  }
  shown <- head(drift, 5)
  more  <- if (length(drift) > 5) sprintf("    [DEPS]    ... and %d more", length(drift) - 5) else character(0)
  head_lines <- c(sprintf("    [DEPS]    web/node_modules out of step with package-lock.json (%d package(s)); running npm ci",
                          length(drift)),
                  paste0("    [DEPS]      ", shown), more)
  status <- install(web_dir)
  if (!identical(as.integer(status), 0L)) {
    return(list(ok = FALSE, detail = c(head_lines,
      sprintf("    [BLOCK]   npm ci failed (exit %d); the suite would run against the wrong packages", as.integer(status)))))
  }
  after <- .pw_web_deps_drift(web_dir)
  if (length(after)) {
    return(list(ok = FALSE, detail = c(head_lines,
      "    [BLOCK]   npm ci finished but node_modules is still out of step:",
      paste0("    [BLOCK]     ", head(after, 5)))))
  }
  list(ok = TRUE, detail = c(head_lines, "    [DEPS]    npm ci done; node_modules now matches package-lock.json"))
}

.assert_web_contracts <- function(skip = FALSE) {
  if (isTRUE(skip)) {
    return(.pw_contract_result(
      TRUE, FALSE, "skipped at the caller's request (--skip-contracts)",
      "    [SKIP]    the payload's internal consistency was NOT checked this run"))
  }

  web_dir <- normalizePath(.PW_WEB_DIR, winslash = "/", mustWork = FALSE)
  runner  <- file.path(web_dir, .PW_WEB_RUNNER)

  if (!file.exists(runner)) {
    return(.pw_contract_result(
      FALSE, TRUE, sprintf("no contract runner at %s - cannot verify", runner),
      "    [BLOCK]   expected web/scripts/run-test-suite.mjs; this repo has no suite to point at"))
  }
  if (!dir.exists(file.path(web_dir, "node_modules"))) {
    return(.pw_contract_result(
      FALSE, TRUE, "web/node_modules is absent - cannot verify",
      c("    [BLOCK]   run `npm ci` in web/ once on this machine, then re-run the gate.",
        "    [BLOCK]   Not verifying is not the same as verifying: pass --skip-contracts",
        "    [BLOCK]   to publish anyway, and the report will say the check was skipped.")))
  }
  node <- Sys.which("node")
  if (!nzchar(node)) {
    return(.pw_contract_result(
      FALSE, TRUE, "node is not on PATH - cannot verify",
      "    [BLOCK]   the contract suite needs node; install it or pass --skip-contracts"))
  }
  deps <- .pw_ensure_web_deps(web_dir)
  if (!isTRUE(deps$ok)) {
    return(.pw_contract_result(
      FALSE, TRUE, "web/node_modules does not match package-lock.json - cannot verify",
      deps$detail))
  }

  # The runner resolves its own paths from import.meta.dirname, but it spawns
  # npx vitest, which does not - so the working directory has to be web/.
  old_wd <- getwd()
  on.exit(setwd(old_wd), add = TRUE)
  setwd(web_dir)
  out <- suppressWarnings(system2(node, c(shQuote(.PW_WEB_RUNNER), "--only=contracts,components"),
                                  stdout = TRUE, stderr = TRUE))
  st  <- attr(out, "status")
  setwd(old_wd)
  status <- if (is.null(st)) 0L else as.integer(st)
  out <- if (is.null(out)) character(0) else as.character(out)

  # The runner's own summary block is the report; quoting it beats
  # re-describing it, and it already distinguishes KNOWN from NEW.
  start <- grep("TEST SUITE SUMMARY", out, fixed = TRUE)
  tail_lines <- if (length(start)) out[seq(max(start), length(out))] else tail(out, 20)
  tail_lines <- tail_lines[nzchar(trimws(tail_lines))]
  detail <- c(deps$detail, paste0("    ", tail_lines))

  counts <- grep("passed", out, fixed = TRUE, value = TRUE)
  counts <- trimws(counts[length(counts)])

  .pw_contract_result(
    status == 0L, TRUE,
    sprintf("%s - %s", if (status == 0L) "no undocumented contract or component failures" else
            "payload FAILS the contract or component suite; publishing it would ship the defect",
            if (length(counts) && nzchar(counts)) counts else sprintf("runner exit %d", status)),
    detail)
}

# ------------------------------------------------------------------------------
# ASSERTION H - data manifest completeness + schedule coverage
# (front-office#102 sidecar, front-office#191 lag gate).
#
# web/public/data/data_manifest.json (tools/write_data_manifest.R) stamps every
# top-level payload with generated_at / through_date / builder / max_lag_days /
# static. H requires:
#   * the manifest exists and parses, and EVERY top-level *.json beside it is
#     listed with a UTC ISO-8601 generated_at, a builder and a boolean static
#     (always checked, even offline - an unlisted payload is unaccounted for);
#   * when the schedule's latest completed game date is known, every non-static
#     dataset's through_date trails it by at most max_lag_days (off-season, i.e.
#     schedule <= through_date, passes); a static dataset passes only with a
#     non-empty static_reason;
#   * a not_game_dated dataset is aged by a time stamp instead: its payload
#     stamp, or, when it has none (stamp_source manifest:content_hash), the time
#     its writer last REBUILT it, from the local record cache/rebuild_record.json
#     (R/rebuild_record.R, NBA_analytics#583). A missing or unreadable record, one
#     for another data folder, no entry, or a bad time FAILS. A checkout that has a schedule cache but has
#     never run the pipeline therefore fails H.
# With no schedule cache (CI, sandbox) only completeness is enforced, and the
# summary says so. Every dataset gets a detail line so a dry run prints each
# one's coverage date. Self-contained: works when write_data_manifest.R is not
# present beside this file (tests isolate publish_web.R).
# ------------------------------------------------------------------------------
.PW_MANIFEST_FILE <- "data_manifest.json"

.pw_dm_script <- function() file.path(PROJECT_DIR, "tools", "write_data_manifest.R")

.pw_latest_completed_schedule_date <- function(schedule_path) {
  if (exists("dm_latest_completed_schedule_date", mode = "function")) {
    return(dm_latest_completed_schedule_date(schedule_path))
  }
  if (is.null(schedule_path) || is.na(schedule_path) || !file.exists(schedule_path)) return(as.Date(NA))
  s <- tryCatch(as.data.frame(readRDS(schedule_path)), error = function(e) NULL)
  if (is.null(s) || !nrow(s) || !"game_date" %in% names(s)) return(as.Date(NA))
  done <- if ("status_type_completed" %in% names(s)) as.logical(s$status_type_completed)
          else if ("status_type_state" %in% names(s)) s$status_type_state == "post"
          else return(as.Date(NA))
  gd <- as.Date(as.character(s$game_date))[done %in% TRUE]
  gd <- gd[!is.na(gd)]
  if (!length(gd)) as.Date(NA) else max(gd)
}

.pw_nzstr <- function(x) is.character(x) && length(x) == 1L && !is.na(x) && nzchar(x)

.pw_is_utc_iso <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) &&
    grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", x) &&
    !is.na(as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
}

.pw_h_result <- function(pass, summary, detail, extra = list()) {
  c(list(id = "H", name = "data manifest completeness + schedule coverage (FO#102/#191)",
         pass = pass, fatal = TRUE, summary = summary, detail = detail), extra)
}

# Why the rebuild record gives no usable time for file `f`, or NULL when it does.
.pw_rebuilt_problem <- function(rec, f, now = Sys.time(), web_data_dir = WEB_DATA_DIR) {
  if (is.null(rec)) return("record missing or unreadable, or of another schema version; a pipeline run writes it")
  if (!rebuild_record_is_for(rec, web_data_dir)) {
    return(sprintf("record is for another data folder: %s", if (is.null(rec$data_dir)) "none named" else paste(rec$data_dir, collapse = " ")))
  }
  if (!f %in% names(rec$files)) {
    return("no entry for this file: its writer failed or has not run yet, or does not call rebuild_record_note(), see R/rebuild_record.R")
  }
  rt <- rec$files[[f]]
  if (is.null(rt)) return("entry is null")
  if (!is.character(rt) || length(rt) != 1L) return(sprintf("entry is not a time stamp (%s)", class(rt)[1]))
  if (!.pw_is_utc_iso(rt)) return(sprintf("entry is not ISO-8601 UTC: %s", rt))
  if (as.POSIXct(rt, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC") > now + 86400) {
    return(sprintf("rebuilt time %s is more than a day in the future (clock error or hand edit)", rt))
  }
  NULL
}

.assert_manifest_and_coverage <- function(web_data_dir = WEB_DATA_DIR,
                                          schedule_through_date = NULL,
                                          schedule_path = CACHE_MATCHUPS_SCHEDULE(MATCHUPS_HOOPR_SEASON),
                                          kept = character(0),
                                          rebuild_record = rebuild_record_path(),
                                          now = Sys.time()) {
  mpath <- file.path(web_data_dir, .PW_MANIFEST_FILE)
  if (!file.exists(mpath)) {
    return(.pw_h_result(FALSE, sprintf("%s is absent", .PW_MANIFEST_FILE),
                        "    [BLOCK]   run `Rscript tools/write_data_manifest.R`"))
  }
  m <- tryCatch(jsonlite::fromJSON(mpath, simplifyVector = FALSE), error = function(e) e)
  if (inherits(m, "error") || !is.list(m) || !is.list(m$datasets)) {
    return(.pw_h_result(FALSE, sprintf("%s does not parse as a manifest", .PW_MANIFEST_FILE),
                        paste("    [BLOCK]  ", if (inherits(m, "error")) conditionMessage(m) else "no datasets object")))
  }
  on_disk <- setdiff(sort(list.files(web_data_dir, pattern = "\\.json$")), .PW_MANIFEST_FILE)

  sched <- if (!is.null(schedule_through_date)) as.Date(schedule_through_date)
           else .pw_latest_completed_schedule_date(schedule_path)
  sched_known <- length(sched) == 1L && !is.na(sched)

  rows <- character(0); bad <- character(0)
  rec <- rebuild_record_read(rebuild_record)
  for (f in on_disk) {
    e <- m$datasets[[f]]
    if (is.null(e)) {
      bad <- c(bad, f)
      rows <- c(rows, sprintf("    %-10s %-36s not listed in %s", "[MISSING]", f, .PW_MANIFEST_FILE))
      next
    }
    problems <- c(
      if (!.pw_is_utc_iso(e$generated_at)) "generated_at not UTC ISO-8601",
      if (!is.character(e$builder) || !nzchar(e$builder) || identical(e$builder, "<unregistered>")) "no builder",
      if (!is.logical(e$static) || length(e$static) != 1L) "static not boolean",
      if (!.pw_nzstr(e$through_date_source)) "no through_date_source",
      if (!.pw_nzstr(e$stamp_source)) "no stamp_source",
      if (!is.null(e$content_sha256) && !grepl("^[0-9a-f]{64}$", as.character(e$content_sha256)[1])) "content_sha256 not sha256 hex",
      if (!is.null(e$coverage_note) && !.pw_nzstr(e$coverage_note)) "coverage_note not a string",
      if (identical(e$stamp_source, "manifest:content_hash") && is.null(e$content_sha256)) "content-hash stamp without content_sha256")
    if (length(problems)) {
      bad <- c(bad, f)
      rows <- c(rows, sprintf("    %-10s %-36s %s", "[UNSTAMPED]", f, paste(problems, collapse = "; ")))
      next
    }
    if (f %in% kept) {
      rows <- c(rows, sprintf("    %-10s %-36s last good file kept after an isolated failure; lag not checked", "[KEPT]", f))
      next
    }
    td <- if (is.null(e$through_date)) NA_character_ else as.character(e$through_date)
    if (isTRUE(e$static)) {
      ok <- is.character(e$static_reason) && nzchar(e$static_reason)
      if (!ok) bad <- c(bad, f)
      rows <- c(rows, sprintf("    %-10s %-36s through=%-10s %s", if (ok) "[STATIC]" else "[LAGGING]", f,
                              ifelse(is.na(td), "<none>", td),
                              if (ok) e$static_reason else "static without a static_reason"))
      next
    }
    lag_max <- suppressWarnings(as.integer(e$max_lag_days))
    if (!sched_known) {
      rows <- c(rows, sprintf("    %-10s %-36s through=%-10s (schedule unknown; lag not checked)",
                              if (is.na(td)) "[UNDATED]" else "[OK]", f, ifelse(is.na(td), "<none>", td)))
      next
    }
    if (identical(e$through_date_source, "not_game_dated") && is.na(td)) {
      # Content carries no game date: checked on a time stamp only, never passed
      # silently as fresh. A payload stamp is used as is. A manifest:content_hash
      # stamp only moves when the content changes, so these files are judged by
      # when they were last REBUILT, from the local record (NBA_analytics#583).
      stamp_lbl <- "generated"; stamp_val <- e$generated_at
      if (identical(e$stamp_source, "manifest:content_hash")) {
        why <- .pw_rebuilt_problem(rec, f, now, web_data_dir)
        if (!is.null(why)) {
          bad <- c(bad, f)
          rows <- c(rows, sprintf("    %-10s %-36s no valid rebuilt time in the rebuild record (%s)",
                                  "[NOREBUILD]", f, why))
          next
        }
        # The schedule's dates are US Eastern game dates, so take the rebuild's
        # Eastern date too: an evening run must not count as a day fresher.
        stamp_lbl <- "rebuilt"
        stamp_val <- format(as.POSIXct(rec$files[[f]], format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                            "%Y-%m-%d", tz = "America/New_York")
      }
      gdate <- as.Date(substr(stamp_val, 1L, 10L))
      if (length(lag_max) != 1L || is.na(lag_max)) {
        ok <- FALSE; lag <- NA_integer_
      } else {
        lag <- as.integer(sched - gdate); ok <- lag <= lag_max
      }
      if (!ok) bad <- c(bad, f)
      rows <- c(rows, sprintf("    %-10s %-36s %s=%s lag=%sd max=%sd%s", if (ok) "[UNDATED]" else "[LAGGING]",
                              f, stamp_lbl, format(gdate), ifelse(is.na(lag), "NA", max(lag, 0L)),
                              ifelse(is.na(lag_max), "NA", lag_max),
                              if (.pw_nzstr(e$coverage_note)) paste0(" (", e$coverage_note, ")") else ""))
      next
    }
    if (is.na(td) || length(lag_max) != 1L || is.na(lag_max)) {
      bad <- c(bad, f)
      rows <- c(rows, sprintf("    %-10s %-36s through=%-10s no through_date/max_lag_days on a non-static dataset",
                              "[LAGGING]", f, ifelse(is.na(td), "<none>", td)))
      next
    }
    lag <- as.integer(sched - as.Date(td))
    ok <- lag <= lag_max      # off-season / ahead of schedule => lag <= 0 => pass
    if (!ok) bad <- c(bad, f)
    rows <- c(rows, sprintf("    %-10s %-36s through=%s lag=%dd max=%dd", if (ok) "[OK]" else "[LAGGING]",
                            f, td, max(lag, 0L), lag_max))
  }
  # Subdirectory entries (e.g. "rotations/nyk_cards.json", NBA#305) are listed
  # for the record only: H checks top-level payloads, assertion R the rotations.
  phantom <- setdiff(names(m$datasets)[!grepl("/", names(m$datasets), fixed = TRUE)], on_disk)
  if (length(phantom)) rows <- c(rows, sprintf("    [NOTE]     manifest lists %s with no file on disk", phantom))

  summary <- if (!sched_known) {
    sprintf("%d/%d dataset(s) stamped; schedule cache absent; manifest completeness verified%s",
            length(on_disk) - length(bad), length(on_disk), if (length(bad)) " - FAILED" else "")
  } else {
    sprintf("%d/%d dataset(s) within lag of schedule through %s", length(on_disk) - length(bad),
            length(on_disk), format(sched))
  }
  .pw_h_result(length(bad) == 0L, summary,
               c(sprintf("    schedule through : %s", if (sched_known) format(sched) else "<unknown>"), rows),
               list(failing = bad, schedule_through_date = if (sched_known) format(sched) else NA_character_))
}

# Live publishes refresh the manifest right before the gate; dry runs never write.
.pw_refresh_manifest <- function(dry_run, web_data_dir = WEB_DATA_DIR,
                                 schedule_path = CACHE_MATCHUPS_SCHEDULE(MATCHUPS_HOOPR_SEASON)) {
  if (isTRUE(dry_run)) return(invisible(FALSE))
  script <- .pw_dm_script()
  if (!file.exists(script)) return(invisible(FALSE))
  env <- new.env()
  ok <- tryCatch({
    sys.source(script, envir = env)
    env$write_data_manifest(data_dir = web_data_dir, schedule_path = schedule_path)
    TRUE
  }, error = function(e) {
    message(sprintf(">>> [WARN] publish_web: data manifest refresh failed: %s", conditionMessage(e)))
    FALSE
  })
  invisible(ok)
}

# ------------------------------------------------------------------------------
# ASSERTION L - data-file lifecycle + frozen-file integrity (NBA_analytics#235).
#
# Every top-level web/public/data/*.json (excluding data_manifest.json) must
# have a manifest entry with a valid `lifecycle` in WEB_DATA_LIFECYCLES
# ("live", "season_final", "archived"). Missing or unknown lifecycle FAILS.
# Any `season_final` entry must carry season, final_through_date, frozen_sha256
# and frozen_at, and the file's current CRLF-normalised sha256 must match
# frozen_sha256.
# ------------------------------------------------------------------------------
.pw_valid_lifecycles <- function() {
  if (exists("WEB_DATA_LIFECYCLES")) WEB_DATA_LIFECYCLES else c("live", "season_final", "archived")
}

.pw_lifecycle_sha256 <- function(path) {
  if (exists("nba_lifecycle_sha256", mode = "function")) {
    return(nba_lifecycle_sha256(path))
  }
  if (!file.exists(path)) return(NA_character_)
  sz <- file.info(path)$size
  b <- if (is.na(sz) || sz == 0) raw(0) else readBin(path, "raw", n = sz)
  cr <- which(b == as.raw(13L))
  if (length(cr)) {
    crlf <- cr[cr < length(b) & b[pmin(cr + 1L, length(b))] == as.raw(10L)]
    if (length(crlf)) b <- b[-crlf]
  }
  unname(as.character(tools::sha256sum(bytes = b)))
}

.pw_l_result <- function(pass, summary, detail, extra = list()) {
  c(list(id = "L", name = "data-file lifecycle + frozen-file integrity (NBA#235)",
         pass = pass, fatal = TRUE, summary = summary, detail = detail), extra)
}

.assert_lifecycle <- function(web_data_dir = WEB_DATA_DIR,
                              manifest = NULL,
                              expected = NULL) {
  if (is.null(manifest)) {
    mpath <- file.path(web_data_dir, .PW_MANIFEST_FILE)
    if (!file.exists(mpath)) {
      return(.pw_l_result(FALSE, sprintf("%s is absent", .PW_MANIFEST_FILE),
                          "    [BLOCK]   run `Rscript tools/write_data_manifest.R`",
                          list(problems = sprintf("%s is absent", .PW_MANIFEST_FILE), failing = character(0))))
    }
    manifest <- tryCatch(jsonlite::fromJSON(mpath, simplifyVector = FALSE), error = function(e) e)
    if (inherits(manifest, "error")) {
      msg <- conditionMessage(manifest)
      return(.pw_l_result(FALSE, sprintf("%s does not parse as a manifest", .PW_MANIFEST_FILE),
                          paste("    [BLOCK]  ", msg),
                          list(problems = msg, failing = character(0))))
    }
  }
  if (!is.list(manifest) || !is.list(manifest$datasets)) {
    return(.pw_l_result(FALSE, sprintf("%s does not parse as a manifest", .PW_MANIFEST_FILE),
                        "    [BLOCK]   no datasets object",
                        list(problems = "no datasets object", failing = character(0))))
  }

  on_disk <- setdiff(sort(list.files(web_data_dir, pattern = "\\.json$")), .PW_MANIFEST_FILE)
  valid_lc <- .pw_valid_lifecycles()
  exp <- if (is.function(expected)) expected(on_disk) else NULL

  problems <- character(0)
  failing <- character(0)
  lines <- character(0)
  counts <- stats::setNames(integer(length(valid_lc)), valid_lc)

  for (f in on_disk) {
    e <- manifest$datasets[[f]]
    if (is.null(e) || !is.list(e)) {
      failing <- c(failing, f)
      problems <- c(problems, sprintf("%s not listed in %s", f, .PW_MANIFEST_FILE))
      lines <- c(lines, sprintf("    %-14s %-36s not listed in %s", "[MISSING]", f, .PW_MANIFEST_FILE))
      next
    }
    lc <- e$lifecycle
    if (is.null(lc) || (is.character(lc) && length(lc) == 1L && (is.na(lc) || !nzchar(trimws(lc))))) {
      failing <- c(failing, f)
      problems <- c(problems, sprintf("%s has no lifecycle", f))
      lines <- c(lines, sprintf("    %-14s %-36s missing lifecycle", "[NO LIFECYCLE]", f))
      next
    }
    if (!is.character(lc) || length(lc) != 1L || !(lc %in% valid_lc)) {
      lc_str <- paste(as.character(lc), collapse = ",")
      failing <- c(failing, f)
      problems <- c(problems, sprintf("%s unknown lifecycle '%s'", f, lc_str))
      lines <- c(lines, sprintf("    %-14s %-36s unknown lifecycle '%s'", "[FAIL]", f, lc_str))
      next
    }
    if (!is.null(exp)) {
      want <- exp[[f]]$lifecycle
      if (!identical(as.character(if (is.null(want)) "<none>" else want), lc)) {
        failing <- c(failing, f)
        problems <- c(problems, sprintf("%s lifecycle %s != config %s", f, lc, if (is.null(want)) "<none>" else want))
        lines <- c(lines, sprintf("    %-14s %-36s manifest says %s, config assigns %s",
                                  "[FAIL]", f, lc, if (is.null(want)) "<none>" else want))
        next
      }
    }
    counts[[lc]] <- counts[[lc]] + 1L
    if (!identical(lc, "season_final")) {
      lines <- c(lines, sprintf("    %-14s %s", sprintf("[%s]", toupper(lc)), f))
      next
    }
    req_fields <- c("season", "final_through_date", "frozen_sha256", "frozen_at")
    miss <- Filter(function(k) {
      v <- e[[k]]
      is.null(v) || length(v) != 1L || is.na(v) || !nzchar(trimws(as.character(v)))
    }, req_fields)
    if (length(miss)) {
      failing <- c(failing, f)
      problems <- c(problems, sprintf("%s season_final missing %s", f, paste(miss, collapse = ", ")))
      lines <- c(lines, sprintf("    %-14s %-36s season_final without %s", "[FAIL]", f, paste(miss, collapse = ", ")))
      next
    }
    if (!grepl("^[0-9a-f]{64}$", as.character(e$frozen_sha256))) {
      failing <- c(failing, f)
      problems <- c(problems, sprintf("%s invalid frozen_sha256", f))
      lines <- c(lines, sprintf("    %-14s %-36s frozen_sha256 not 64-char hex", "[FAIL]", f))
      next
    }
    if (!is.null(exp) && !is.null(exp[[f]]$frozen_sha256) &&
        !identical(as.character(exp[[f]]$frozen_sha256), as.character(e$frozen_sha256))) {
      failing <- c(failing, f)
      problems <- c(problems, sprintf("%s frozen_sha256 disagrees with registry", f))
      lines <- c(lines, sprintf("    %-14s %-36s manifest frozen_sha256 differs from expected", "[FAIL]", f))
      next
    }
    actual <- .pw_lifecycle_sha256(file.path(web_data_dir, f))
    if (!identical(actual, as.character(e$frozen_sha256))) {
      failing <- c(failing, f)
      problems <- c(problems, sprintf("%s changed since frozen", f))
      lines <- c(lines, sprintf("    %-14s %-36s season %s frozen at %s, hash now %s (frozen %s)",
                                "[CHANGED]", f, as.character(e$season), as.character(e$frozen_at),
                                substr(actual, 1L, 12L), substr(as.character(e$frozen_sha256), 1L, 12L)))
      next
    }
    lines <- c(lines, sprintf("    %-14s %-36s season %s, hash matches frozen %s",
                              "[SEASON_FINAL]", f, as.character(e$season), as.character(e$frozen_at)))
  }

  pass <- length(problems) == 0L
  summary <- if (pass) {
    sprintf("%d file(s): %d live, %d season_final (hash verified), %d archived",
            length(on_disk), counts[["live"]], counts[["season_final"]], counts[["archived"]])
  } else {
    sprintf("%d problem(s): %s", length(problems), paste(problems, collapse = "; "))
  }
  .pw_l_result(pass, summary, lines, list(problems = problems, failing = failing, counts = counts))
}

# ------------------------------------------------------------------------------
# ASSERTION R - published rotation files (NBA_analytics#305).
#
# Runs validate_rotation_files() (rotation_file_checks.R, the same check the
# rotation stage runs before it swaps a team's files in) over
# web/public/data/rotations/ when that directory exists: schema keys and
# types, the contract's key invariants (team and season match the file name,
# card caps, Impact stats only, intervals that exclude zero, the 30-team
# index), the synthetic-data guard (no test-fixture names or reserved fixture
# ids) and the betting-term guard. FATAL on any problem.
#
# It passes when the directory is absent (nothing published yet) and it NEVER
# asks whether the files are fresh: the rotation stage keeps a team's last good
# files when it fails, and that must not block the NBA publish. For the same
# reason the rotation files are not in WEB_DATA_FILES, so A (mtime) and F
# (generated_at) never see them, and H/L check only top-level payloads.
# Lettered R because G, H, I and L are taken.
#
# fixture_guard = FALSE exists for the R tests only (they run the structural
# checks on the contract fixtures, which the guard rejects by design);
# publish_web() always runs the guard.
# ------------------------------------------------------------------------------
.pw_r_result <- function(pass, summary, detail, problems = character(0)) {
  list(id = "R", name = "published rotation files (schema, invariants, fixture + betting guards; NBA#305)",
       pass = pass, fatal = TRUE, summary = summary, detail = detail, problems = problems)
}

.assert_rotation_files <- function(rot_dir = file.path(WEB_DATA_DIR, "rotations"),
                                   fixture_guard = TRUE) {
  if (!dir.exists(rot_dir)) {
    return(.pw_r_result(TRUE, "no rotation files published (directory absent)",
                        sprintf("    [ABSENT]  %s does not exist; nothing to check", basename(rot_dir))))
  }
  files <- sort(list.files(rot_dir))
  checker <- file.path(PROJECT_DIR, "rotation_file_checks.R")
  if (!file.exists(checker)) {
    return(.pw_r_result(FALSE, "rotation files present but rotation_file_checks.R is absent - cannot verify",
                        "    [BLOCK]   expected rotation_file_checks.R at the repo root"))
  }
  env <- new.env()
  problems <- tryCatch({
    sys.source(checker, envir = env)
    env$validate_rotation_files(rot_dir, fixture_guard = fixture_guard)
  }, error = function(e) sprintf("validator error: %s", conditionMessage(e)))
  pass <- length(problems) == 0L
  detail <- c(sprintf("    %-9s %s", if (pass) "[OK]" else "[CHECKED]", if (length(files)) files else "<empty directory>"),
              if (!pass) paste0("    [PROBLEM] ", utils::head(problems, 20)),
              if (length(problems) > 20) sprintf("    +%d more problem(s)", length(problems) - 20),
              "    freshness is never required for rotation files (a failed stage keeps the last good files)")
  .pw_r_result(pass,
               if (pass) sprintf("%d rotation file(s) valid (freshness not required)", length(files))
               else sprintf("%d problem(s) in %d rotation file(s)", length(problems), length(files)),
               detail, problems)
}

# ------------------------------------------------------------------------------
# ASSERTION V - the aggregator's forecast-ledger and WPA checks
# (front-office gates 5 and 6, front-office#357).
#
# The aggregator's deploy runs scripts/forecast_ledger_check.mjs (gate 5) and
# scripts/wpa_check.mjs (gate 6) over all four sports, and either one failing
# blocks the deploy for every sport. V runs the same two scripts on this
# checkout first, so a bad file is stopped here instead:
#   * forecast_ledger.json fails -> it is put back to its last committed
#     version (`git checkout HEAD -- <that file>`), the rest publishes;
#   * player_wpa.json or anything in wpa_games/ fails -> player_wpa.json and
#     wpa_games/ are put back the same way (files new since HEAD are removed),
#     the rest publishes.
# The rejected files are copied to cache/fo_contract_rejected/<time>/ first, so
# nothing the pipeline wrote is lost. The check then runs again on the restored
# files; if they still fail, V is FATAL and nothing is published rather than
# push a file known to be bad. A restored file is passed to A, F and H as
# "kept" (like the cap sheet), so its older stamp does not block the publish.
#
# The scripts are vendored, not fetched: tools/fo-contract-checks/ holds
# byte-for-byte copies at one front-office commit, with sha256s in its
# manifest.json. V refuses to run an edited copy (FATAL), and it is FATAL when
# node is missing: not checking is not the same as passing.
#
# Dry runs never touch the working tree: a failing check is reported as
# "would restore" (non-fatal) and the restored version is not re-checked.
# V runs before the data manifest refresh so the manifest describes the files
# that are actually published. Lettered V (vendored) because A-I, L and R are
# taken.
# ------------------------------------------------------------------------------
.PW_FO_CHECKS_DIR <- file.path(PROJECT_DIR, "tools", "fo-contract-checks")

# One entry per aggregator check: the script, the paths it judges (relative to
# the repo root) and the top-level payload names A/F/H skip once restored.
.PW_FO_CHECKS <- list(
  list(key = "ledger", label = "forecast ledger (gate 5)",
       script = "scripts/forecast_ledger_check.mjs",
       paths = "web/public/data/forecast_ledger.json",
       kept = "forecast_ledger.json"),
  list(key = "wpa", label = "Win Probability Added (gate 6)",
       script = "scripts/wpa_check.mjs",
       paths = c("web/public/data/player_wpa.json", "web/public/data/wpa_games"),
       kept = "player_wpa.json")
)

.pw_v_result <- function(pass, fatal, summary, detail, restored = character(0), kept = character(0)) {
  list(id = "V", name = "aggregator forecast-ledger + WPA checks (gates 5/6, front-office#357)",
       pass = pass, fatal = fatal, summary = summary, detail = detail,
       restored = restored, kept = kept)
}

# Problems with the vendored copies, one line each; empty means every file
# matches tools/fo-contract-checks/manifest.json.
.pw_fo_vendor_problems <- function(dir = .PW_FO_CHECKS_DIR) {
  mpath <- file.path(dir, "manifest.json")
  if (!file.exists(mpath)) return(sprintf("%s is absent", mpath))
  m <- tryCatch(jsonlite::fromJSON(mpath, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(m) || !is.list(m$files) || !length(m$files)) return("manifest.json lists no files")
  needed <- vapply(.PW_FO_CHECKS, function(ch) ch$script, character(1))
  out <- sprintf("%s: not listed in manifest.json", setdiff(needed, names(m$files)))
  for (f in names(m$files)) {
    p <- file.path(dir, f)
    if (!file.exists(p)) { out <- c(out, sprintf("%s: missing", f)); next }
    got <- unname(as.character(tools::sha256sum(p)))
    if (!identical(got, as.character(m$files[[f]]$sha256))) {
      out <- c(out, sprintf("%s: sha256 %s does not match manifest.json (edited copy?)", f, got))
    }
  }
  out
}

.pw_fo_run_check <- function(node, script, repo_root, previous_base = "") {
  if (nzchar(previous_base)) {
    old <- Sys.getenv("FORECAST_LEDGER_PREVIOUS_BASE", NA)
    Sys.setenv(FORECAST_LEDGER_PREVIOUS_BASE = previous_base)
    on.exit(if (is.na(old)) Sys.unsetenv("FORECAST_LEDGER_PREVIOUS_BASE")
            else Sys.setenv(FORECAST_LEDGER_PREVIOUS_BASE = old), add = TRUE)
  }
  out <- suppressWarnings(system2(node, c(shQuote(script), "--sport", "nba", "--repo", shQuote(repo_root)),
                                  stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  list(status = if (is.null(st)) 0L else as.integer(st),
       out = if (is.null(out)) character(0) else as.character(out))
}

# Rejected copies live in the repo's own logs/ folder (gitignored) and are kept
# 30 days (owner decision 2026-12-11, front-office#357; the same rule in all
# four sports).
.PW_FO_REJECTED_KEEP_DAYS <- 30L

# Delete stamp folders (YYYYmmdd-HHMMSS) under `root` older than `keep_days`.
# Only folders whose name parses as a stamp are touched. Returns their names.
.pw_fo_prune_rejected <- function(root, keep_days = .PW_FO_REJECTED_KEEP_DAYS, now = Sys.time()) {
  if (!dir.exists(root)) return(character(0))
  dirs <- list.dirs(root, recursive = FALSE, full.names = TRUE)
  when <- as.POSIXct(basename(dirs), format = "%Y%m%d-%H%M%S", tz = "")
  old <- dirs[!is.na(when) & as.numeric(difftime(now, when, units = "days")) > keep_days]
  for (d in old) unlink(d, recursive = TRUE)
  basename(old)
}

# Put `rels` back to HEAD: copy what is there now into `quarantine`, check out
# the HEAD version of each path, and remove files that are new since HEAD (a
# path absent from HEAD is removed outright). Touches nothing outside `rels`.
.pw_fo_restore <- function(repo_root, rels, quarantine) {
  detail <- character(0)
  for (rel in rels) {
    p <- file.path(repo_root, rel)
    if (file.exists(p)) {
      dest <- file.path(quarantine, dirname(rel))
      dir.create(dest, recursive = TRUE, showWarnings = FALSE)
      file.copy(p, dest, recursive = TRUE, overwrite = TRUE)
    }
    in_head <- .pw_git(repo_root, c("ls-tree", "-r", "--name-only", "HEAD", "--", rel))
    if (!in_head$ok) return(list(ok = FALSE, detail = c(detail, sprintf("    [BLOCK]   git ls-tree failed for %s", rel))))
    if (length(in_head$out[nzchar(in_head$out)])) {
      co <- .pw_git(repo_root, c("checkout", "HEAD", "--", rel))
      if (!co$ok) {
        return(list(ok = FALSE, detail = c(detail, sprintf("    [BLOCK]   git checkout HEAD -- %s failed: %s",
                                                           rel, paste(co$out, collapse = " ")))))
      }
      detail <- c(detail, sprintf("    [RESTORED] %s (last committed version)", rel))
    } else {
      detail <- c(detail, sprintf("    [RESTORED] %s (not in HEAD: removed)", rel))
    }
    extra <- .pw_git(repo_root, c("ls-files", "--others", "--exclude-standard", "--", rel))
    new_files <- if (extra$ok) extra$out[nzchar(extra$out)] else character(0)
    if (length(new_files)) {
      file.remove(file.path(repo_root, new_files))
      detail <- c(detail, sprintf("    [RESTORED] removed %d file(s) under %s that are not in HEAD",
                                  length(new_files), rel))
    }
  }
  list(ok = TRUE, detail = c(detail, sprintf("    [KEPT]    rejected copies saved under %s", quarantine)))
}

.assert_fo_contract_checks <- function(repo_root, restore = TRUE,
                                       checks_dir = .PW_FO_CHECKS_DIR,
                                       node = unname(Sys.which("node")),
                                       quarantine_root = file.path(PROJECT_DIR, "logs", "fo_contract_rejected"),
                                       previous_base = Sys.getenv("FORECAST_LEDGER_PREVIOUS_BASE", "")) {
  if (is.na(repo_root)) {
    return(.pw_v_result(FALSE, TRUE, "no git repo - cannot run the checks",
                        "    [BLOCK]   could not resolve a git repository for the working directory"))
  }
  if (!nzchar(node)) {
    return(.pw_v_result(FALSE, TRUE, "node is not on PATH - cannot verify",
                        "    [BLOCK]   the aggregator's checks are Node scripts; install Node 22"))
  }
  vendor <- .pw_fo_vendor_problems(checks_dir)
  if (length(vendor)) {
    return(.pw_v_result(FALSE, TRUE, "vendored check files do not match their manifest - cannot verify",
                        c(paste0("    [BLOCK]   ", vendor),
                          "    [BLOCK]   re-pin with `node tools/fo-contract-checks/sync.mjs <front-office sha>`")))
  }
  stamp <- format(Sys.time(), "%Y%m%d-%H%M%S")
  detail <- character(0); restored <- character(0); kept <- character(0)
  states <- character(0); fatal <- FALSE
  if (isTRUE(restore)) {
    pruned <- .pw_fo_prune_rejected(quarantine_root)
    if (length(pruned)) {
      detail <- c(detail, sprintf("    [PRUNED]  %d rejected-copy folder(s) older than %d days under %s",
                                  length(pruned), .PW_FO_REJECTED_KEEP_DAYS, quarantine_root))
    }
  }
  show <- function(lines) paste0("      ", utils::head(lines[nzchar(trimws(lines))], 12))
  for (ch in .PW_FO_CHECKS) {
    script <- file.path(checks_dir, ch$script)
    first <- .pw_fo_run_check(node, script, repo_root, previous_base)
    if (first$status == 0L) {
      states[ch$key] <- "ok"
      detail <- c(detail, sprintf("    [OK]      %s", ch$label))
      next
    }
    detail <- c(detail, sprintf("    [FAILED]  %s (exit %d):", ch$label, first$status), show(first$out))
    if (!isTRUE(restore)) {
      states[ch$key] <- "would restore"
      detail <- c(detail, sprintf("    [DRY RUN] a live run would restore %s to HEAD and publish the rest",
                                  paste(ch$paths, collapse = " + ")))
      next
    }
    rs <- .pw_fo_restore(repo_root, ch$paths, file.path(quarantine_root, stamp))
    detail <- c(detail, rs$detail)
    if (!isTRUE(rs$ok)) { states[ch$key] <- "restore failed"; fatal <- TRUE; next }
    again <- .pw_fo_run_check(node, script, repo_root, previous_base)
    if (again$status == 0L) {
      states[ch$key] <- "restored"
      restored <- c(restored, ch$paths); kept <- c(kept, ch$kept)
      detail <- c(detail, sprintf("    [OK]      %s passes on the restored files; publishing everything else", ch$label))
    } else {
      states[ch$key] <- "restored copy fails"
      fatal <- TRUE
      detail <- c(detail, sprintf("    [BLOCK]   %s still fails on the restored files (exit %d):", ch$label, again$status),
                  show(again$out))
    }
  }
  pass <- all(states == "ok")
  summary <- paste(sprintf("%s %s", c(ledger = "ledger", wpa = "WPA")[names(states)], states), collapse = "; ")
  if (fatal) summary <- paste0(summary, " - BLOCKED rather than push a file known to fail")
  else if (length(restored)) summary <- paste0(summary, " (non-fatal: last committed version kept, the rest publishes)")
  else if (!pass) summary <- paste0(summary, " (non-fatal on a dry run; nothing was changed)")
  .pw_v_result(pass, fatal, summary, detail, restored, kept)
}

# ------------------------------------------------------------------------------
# ASSERTION I - SHAP coverage for prior-history games (NBA_analytics#279).
#
# Using only the uncommitted web/public/data/ files, verifies that every game
# where both teams already have at least one completed game strictly before
# game_date (d < g$game_date, matching web/tests/contracts/game_detail.contract.test.ts)
# has a non-null xgboost_shap payload in games/<id>.json (when has_game_detail
# is true) or explainability/<id>.json (when has_explainability is true).
# Missing attribution files for games marked has_game_detail/has_explainability
# are also flagged. Non-fatal (fatal = FALSE) at rollout.
# ------------------------------------------------------------------------------
.assert_shap_coverage <- function(web_data_dir = WEB_DATA_DIR, max_ids = 20L) {
  or_else <- function(x, y) if (is.null(x)) y else x
  res_fn <- function(pass, summary, detail, flagged_ids = character(0), prior_total = 0L) {
    list(id = "I",
         name = "SHAP coverage for prior-history games (NBA#279)",
         pass = pass,
         fatal = FALSE,
         flagged_ids = flagged_ids,
         prior_history_count = prior_total,
         summary = summary,
         detail = detail)
  }

  slates_path <- file.path(web_data_dir, "matchups_slates.json")
  if (!file.exists(slates_path)) {
    return(res_fn(
      FALSE,
      "matchups_slates.json missing (reported, non-fatal)",
      "    [WARN]    cannot check xgboost_shap coverage without matchups_slates.json"))
  }

  ms <- tryCatch(
    jsonlite::fromJSON(slates_path, simplifyVector = FALSE),
    error = function(e) NULL
  )
  if (is.null(ms) || is.null(ms$matchups)) {
    return(res_fn(
      FALSE,
      "matchups_slates.json unreadable (reported, non-fatal)",
      "    [WARN]    failed to parse matchups_slates.json for xgboost_shap coverage"))
  }

  matchups <- ms$matchups
  completed_dates <- new.env(hash = TRUE, parent = emptyenv())
  for (g in matchups) {
    if (!isTRUE(g$is_completed)) next
    gd <- as.character(or_else(g$game_date, ""))
    for (tm in c(as.character(or_else(g$away_team, "")),
                 as.character(or_else(g$home_team, "")))) {
      if (!nzchar(tm)) next
      completed_dates[[tm]] <- c(completed_dates[[tm]], gd)
    }
  }

  prior_total <- 0L
  flagged_ids <- character(0)
  flagged_labels <- character(0)

  for (g in matchups) {
    away <- as.character(or_else(g$away_team, ""))
    home <- as.character(or_else(g$home_team, ""))
    gd   <- as.character(or_else(g$game_date, ""))
    away_prior <- sum(or_else(completed_dates[[away]], character(0)) < gd)
    home_prior <- sum(or_else(completed_dates[[home]], character(0)) < gd)
    if (away_prior < 1L || home_prior < 1L) next

    prior_total <- prior_total + 1L
    gid <- as.character(or_else(g$game_id, ""))
    reason <- NULL

    if (isTRUE(g$has_game_detail)) {
      src_path <- file.path(web_data_dir, "games", paste0(gid, ".json"))
      if (!file.exists(src_path)) {
        reason <- "missing games/<id>.json"
      } else {
        obj <- tryCatch(jsonlite::fromJSON(src_path, simplifyVector = FALSE),
                        error = function(e) NULL)
        shap <- if (is.null(obj)) NULL else obj$data$explainability$xgboost_shap
        if (is.null(shap)) reason <- "xgboost_shap is null"
      }
    } else if (isTRUE(g$has_explainability)) {
      src_path <- file.path(web_data_dir, "explainability", paste0(gid, ".json"))
      if (!file.exists(src_path)) {
        reason <- "missing explainability/<id>.json"
      } else {
        obj <- tryCatch(jsonlite::fromJSON(src_path, simplifyVector = FALSE),
                        error = function(e) NULL)
        shap <- if (is.null(obj)) NULL else obj$data$xgboost_shap
        if (is.null(shap)) reason <- "xgboost_shap is null"
      }
    } else {
      reason <- "no attribution source"
    }

    if (!is.null(reason)) {
      flagged_ids <- c(flagged_ids, gid)
      flagged_labels <- c(flagged_labels, sprintf("%s (%s %s @ %s: %s)", gid, gd, away, home, reason))
    }
  }

  n_flagged <- length(flagged_ids)
  if (n_flagged == 0L) {
    return(res_fn(
      TRUE,
      sprintf("0 of %d prior-history game(s) missing xgboost_shap", prior_total),
      sprintf("    all %d prior-history game(s) carry non-null xgboost_shap", prior_total),
      flagged_ids, prior_total))
  }

  shown <- utils::head(flagged_labels, max_ids)
  detail <- paste0("    ", shown)
  if (n_flagged > max_ids) {
    detail <- c(detail, sprintf("    +%d more", n_flagged - max_ids))
  }
  res_fn(
    FALSE,
    sprintf("%d of %d prior-history game(s) missing xgboost_shap (reported, non-fatal)",
            n_flagged, prior_total),
    detail,
    flagged_ids, prior_total)
}

# ------------------------------------------------------------------------------
# Commit / push sequence. ONLY reached when dry_run = FALSE and every fatal
# assertion passed. Commits the published tree and pushes NBA_analytics --
# nothing more. The deploy belongs to the aggregator's sync-sports.yml.
#
# Commits can land on origin/<publish_branch> while the pipeline runs (on
# 2026-11-24 two dependency PRs merged mid-run, the plain push was rejected
# with "fetch first", and the publish commit was stranded locally). So after
# committing, the push step:
#   1. fetches origin/<publish_branch>;
#   2. if that tip is not already an ancestor of HEAD, rebases the publish
#      commit onto it (publish commits only touch generated data, so a rebase
#      is right; never a merge commit, never an autostash);
#   3. pushes; if the push is rejected, repeats 1-2 once and pushes once more.
# A rebase that conflicts ONLY on web/public/data/data_manifest.json is resolved
# by rebuilding the manifest from the rebased tree and continuing
# (.pw_resolve_manifest_only_conflict, NBA_analytics#362).
# Any failure after the commit (fetch error, rebase conflict, second push
# rejection) aborts the rebase if one is in progress and moves the branch back
# to origin/<publish_branch> with `git reset --mixed`, which touches no
# working-tree file. No local commit is left behind, the checkout is in step
# with origin, and the regenerated files stay in the working tree for the next
# run. Never `reset --hard`, never `git stash` (the stash stack is shared by
# every checkout of the repo).
# ------------------------------------------------------------------------------
.pw_short_sha <- function(repo_root, ref) {
  r <- .pw_git(repo_root, c("rev-parse", "--short=12", ref))
  if (r$ok && length(r$out)) r$out[[1]] else "<unknown>"
}

# ------------------------------------------------------------------------------
# Manifest-only rebase conflicts (NBA_analytics#362).
#
# web/public/data/data_manifest.json is generated, and both publish commits and
# code PRs change it. On 2026-12-04 PR #360 merged between the publish commit and
# the push, the rebase conflicted on the manifest alone, and the publish was
# abandoned. Picking either side is wrong: the right resolution is to rebuild the
# manifest from the rebased tree. So when a rebase stops with the manifest as its
# ONLY conflicted path, this:
#   1. reads both sides' manifests from the index (stage 2 = the remote tip,
#      stage 3 = the publish commit) and merges their dataset entries, the
#      publish commit's winning, so unchanged files keep their stamps;
#   2. rebuilds the manifest with the rebased tree's tools/write_data_manifest.R
#      (so dataset specs added by the remote change are honoured);
#   3. stages it and runs `git rebase --continue` (no editor), repeating if the
#      next replayed commit stops the same way.
# Any other conflicted path, an error while rebuilding, or a failed continue
# returns ok = FALSE and the caller abandons as before.
# ------------------------------------------------------------------------------
PW_MANIFEST_REL <- "web/public/data/data_manifest.json"

.pw_conflicted_paths <- function(repo_root) {
  r <- .pw_git(repo_root, c("diff", "--name-only", "--diff-filter=U"))
  if (!r$ok) return(NA_character_)
  out <- trimws(r$out)
  out[nzchar(out)]
}

.pw_index_manifest <- function(repo_root, stage) {
  r <- .pw_git(repo_root, c("show", sprintf(":%d:%s", stage, PW_MANIFEST_REL)))
  if (!r$ok) return(NULL)
  tryCatch(jsonlite::fromJSON(paste(r$out, collapse = "\n"), simplifyVector = FALSE),
           error = function(e) NULL)
}

.pw_rebuild_conflicted_manifest <- function(repo_root) {
  ours <- .pw_index_manifest(repo_root, 2L)
  theirs <- .pw_index_manifest(repo_root, 3L)
  prev <- if (!is.null(theirs)) theirs else ours
  if (!is.null(prev)) {
    ds <- if (!is.null(ours$datasets)) ours$datasets else list()
    for (k in names(theirs$datasets)) ds[[k]] <- theirs$datasets[[k]]
    prev$datasets <- ds
    # Force a fresh top-level generated_at: the merged tree is new content.
    prev$generated_at <- NULL
  }
  script <- file.path(repo_root, "tools", "write_data_manifest.R")
  if (!file.exists(script)) script <- .pw_dm_script()
  if (!file.exists(script)) stop("tools/write_data_manifest.R not found")
  sched <- tryCatch(CACHE_MATCHUPS_SCHEDULE(MATCHUPS_HOOPR_SEASON), error = function(e) NULL)
  env <- new.env()
  sys.source(script, envir = env)
  env$write_data_manifest(data_dir = file.path(repo_root, "web", "public", "data"),
                          schedule_path = sched, prev_manifest = prev)
  invisible(TRUE)
}

.pw_resolve_manifest_only_conflict <- function(repo_root, note, max_rounds = 5L) {
  for (round in seq_len(max_rounds)) {
    paths <- .pw_conflicted_paths(repo_root)
    if (length(paths) == 0L || anyNA(paths)) {
      return(list(ok = FALSE, why = "", res = NULL))
    }
    if (!identical(paths, PW_MANIFEST_REL)) {
      return(list(ok = FALSE, why = sprintf("conflicted paths: %s", paste(paths, collapse = ", ")),
                  res = NULL))
    }
    built <- tryCatch({ .pw_rebuild_conflicted_manifest(repo_root); "" },
                      error = function(e) conditionMessage(e))
    if (nzchar(built)) {
      return(list(ok = FALSE, why = sprintf("manifest rebuild failed: %s", built), res = NULL))
    }
    added <- .pw_git(repo_root, c("add", "--", PW_MANIFEST_REL))
    note(sprintf("regenerate %s after a manifest-only rebase conflict (NBA_analytics)", PW_MANIFEST_REL),
         added)
    if (!added$ok) return(list(ok = FALSE, why = "git add of the rebuilt manifest failed", res = NULL))
    message(sprintf(">>> publish_web: rebase conflicted only on %s; rebuilt it from the rebased tree.",
                    PW_MANIFEST_REL))
    old_editor <- Sys.getenv("GIT_EDITOR", NA)
    Sys.setenv(GIT_EDITOR = "true")
    cont <- .pw_git(repo_root, c("rebase", "--continue"))
    if (is.na(old_editor)) Sys.unsetenv("GIT_EDITOR") else Sys.setenv(GIT_EDITOR = old_editor)
    if (cont$ok) return(list(ok = TRUE, why = "", res = cont))
  }
  list(ok = FALSE, why = "rebase --continue did not finish", res = NULL)
}

.pw_do_publish <- function(repo_root, rel_paths, commit_message, publish_branch = "main") {
  steps <- list()
  note <- function(label, res) {
    steps[[length(steps) + 1L]] <<- list(label = label, ok = res$ok, out = res$out)
    invisible(res$ok)
  }
  record <- function(label, res) {
    note(label, res)
    if (!res$ok) stop(sprintf("publish_web: step failed: %s\n%s", label,
                              paste(res$out, collapse = "\n")), call. = FALSE)
    invisible(TRUE)
  }
  remote_ref <- paste0("origin/", publish_branch)

  # Undo the local publish commit without touching the working tree, then fail.
  abandon <- function(label, res) {
    note(label, res)
    # Harmless when no rebase is in progress; its result is recorded either way.
    note("git rebase --abort (NBA_analytics)",
         .pw_git(repo_root, c("rebase", "--abort")))
    reset <- .pw_git(repo_root, c("reset", "--mixed", "-q", remote_ref))
    note(sprintf("git reset --mixed %s (NBA_analytics)", remote_ref), reset)
    state <- if (reset$ok) {
      sprintf(paste0("The local %s branch was moved back to %s (%s), so the checkout is ",
                     "in step with origin and no local publish commit is left behind. ",
                     "The regenerated files are still in the working tree for the next run."),
              publish_branch, remote_ref, .pw_short_sha(repo_root, remote_ref))
    } else {
      sprintf(paste0("ALSO, moving the local %s branch back to %s FAILED, so the local ",
                     "publish commit may still be on the branch; inspect `git status` ",
                     "and `git log %s..HEAD` before the next run.\n%s"),
              publish_branch, remote_ref, remote_ref, paste(reset$out, collapse = "\n"))
    }
    stop(sprintf(paste0("publish_web: step failed: %s\n%s\n",
                        "publish_web: the publish commit was NOT pushed to NBA_analytics %s. %s"),
                 label, paste(res$out, collapse = "\n"), publish_branch, state),
         call. = FALSE)
  }

  # Steps 1-2: fetch the remote tip and rebase the publish commit onto it.
  sync_onto_remote <- function() {
    fetch_label <- sprintf("git fetch origin %s (NBA_analytics)", publish_branch)
    fetched <- .pw_git(repo_root, c("fetch", "origin", publish_branch))
    if (!fetched$ok) abandon(fetch_label, fetched)
    note(fetch_label, fetched)
    tip <- .pw_short_sha(repo_root, remote_ref)
    message(sprintf(">>> publish_web: fetched %s (remote tip %s).", remote_ref, tip))
    anc <- .pw_git(repo_root, c("merge-base", "--is-ancestor", remote_ref, "HEAD"))
    if (anc$ok) {
      message(sprintf(">>> publish_web: HEAD already contains %s %s; no rebase needed.",
                      remote_ref, tip))
      return(invisible(TRUE))
    }
    rebase_label <- sprintf("git rebase %s (NBA_analytics)", remote_ref)
    rebased <- .pw_git(repo_root, c("rebase", "--no-autostash", remote_ref))
    if (!rebased$ok) {
      # A conflict only in the generated manifest is resolved by regenerating
      # it against the rebased tree (NBA_analytics#362); anything else aborts.
      resolved <- .pw_resolve_manifest_only_conflict(repo_root, note)
      if (!isTRUE(resolved$ok)) {
        abandon(sprintf("%s - conflict or error, rebase aborted%s", rebase_label,
                        if (nzchar(resolved$why)) paste0(" (", resolved$why, ")") else ""),
                rebased)
      }
      rebased <- resolved$res
    }
    note(rebase_label, rebased)
    message(sprintf(">>> publish_web: rebased the publish commit onto the remote tip %s %s (HEAD now %s).",
                    remote_ref, tip, .pw_short_sha(repo_root, "HEAD")))
    invisible(TRUE)
  }

  rel_media <- .pw_rel_to_repo(WEB_MEDIA_DIR, repo_root)
  # Landing-digest ratings history (NBA#213), the Momentum Board's rank
  # history (MOMENTUM_RANK_HISTORY in config.R) and its forward log
  # (MOMENTUM_FORWARD_LOG in config.R): tracked, outside web/public,
  # and staged by their exact paths without -f (they must never be gitignored),
  # each only when it exists.
  hist_paths <- c("data/history/ratings_history.csv",
                  "data/history/momentum_rank_history.csv",
                  "data/history/momentum_forward_log.csv",
                  # Dated roster / injury / rating-SD copies (#515).
                  "data/history/roster_history.csv",
                  "data/history/injury_history.csv",
                  "data/history/rating_sd_history.csv",
                  # Finished-season forecast ledgers (FORECAST_LEDGER_ARCHIVE_DIR).
                  "data/forecast_ledger_archive")
  rel_hist <- hist_paths[file.exists(file.path(repo_root, hist_paths))]
  all_paths <- unique(c(rel_paths, rel_media, rel_hist))
  record("git add web/public/data & web/public/media",
         .pw_git(repo_root, c("add", "-A", "--", all_paths)))
  record("git commit (NBA_analytics)",
         .pw_git(repo_root, c("commit", "-m", shQuote(commit_message))))

  sync_onto_remote()
  push_label <- "git push origin HEAD (NBA_analytics)"
  pushed <- .pw_git(repo_root, c("push", "origin", "HEAD"))
  if (!pushed$ok) {
    note(sprintf("%s - rejected, retrying once after fetch + rebase", push_label), pushed)
    message(sprintf(">>> publish_web: push to %s was rejected; fetching and rebasing once more.",
                    remote_ref))
    sync_onto_remote()
    pushed <- .pw_git(repo_root, c("push", "origin", "HEAD"))
    if (!pushed$ok) abandon(sprintf("%s - rejected a second time", push_label), pushed)
  }
  note(push_label, pushed)
  message(sprintf(">>> publish_web: pushed %s to %s.", .pw_short_sha(repo_root, "HEAD"), remote_ref))
  steps
}

# ------------------------------------------------------------------------------
# Deploy observability notification (ported from NFL_analytics#40 / #41).
#
# Posts the publish gate outcome to NBA_DISCORD_WEBHOOK (with fallback to
# DISCORD_WEBHOOK_URL, read via Sys.getenv, never hardcoded). A BLOCKED live
# publish also falls back to DISCORD_WEBHOOK, the name set on the pipeline host,
# except in slot A, whose wrapper (front-office run_slot_a.ps1) posts the block
# itself. `poster(url, body)` is replaceable so tests never reach Discord.
#   * On success or dry-run pass: active_slate, total_games, and any stage
#     [WARN]/[FAIL] lines surfaced during the run window.
#   * On blocked gate: the specific assertion(s) that failed plus any stage
#     [WARN]/[FAIL] lines.
# ------------------------------------------------------------------------------
.pw_discord_post <- function(url, body) httr::POST(url, body = body, encode = "json", httr::timeout(6))

.pw_notify_discord <- function(result, poster = .pw_discord_post) {
  webhook_url <- Sys.getenv("NBA_DISCORD_WEBHOOK", Sys.getenv("DISCORD_WEBHOOK_URL", ""))
  if (!nzchar(webhook_url) && isTRUE(result$blocked) && !isTRUE(result$dry_run) &&
      !identical(Sys.getenv("FRONT_OFFICE_SLOT"), "A")) {
    webhook_url <- Sys.getenv("DISCORD_WEBHOOK", "")
  }
  slate <- if (!is.null(result$slate_published)) result$slate_published$active_slate else NA
  tot_games <- if (!is.null(result$slate_published)) result$slate_published$total_games else NA
  warns <- result$stage_warnings

  status_label <- if (isTRUE(result$blocked)) {
    "BLOCKED (Assertion Failed)"
  } else if (isTRUE(result$published)) {
    "PUBLISHED TO MAIN"
  } else {
    "DRY RUN PASSED"
  }

  color <- if (isTRUE(result$blocked)) 15158332L else if (isTRUE(result$published)) 3066993L else 3447003L

  failed_checks <- Filter(function(ch) !isTRUE(ch$pass) && isTRUE(ch$fatal), result$checks)
  failed_text <- if (length(failed_checks)) {
    paste(vapply(failed_checks, function(ch) sprintf("**%s (%s):** %s", ch$id, ch$name, ch$summary), character(1)),
          collapse = "\n")
  } else {
    "None (all fatal assertions passed)"
  }

  warn_text <- if (length(warns)) {
    paste(head(warns, 5), collapse = "\n")
  } else {
    "None in run window"
  }
  if (nchar(warn_text) > 950) warn_text <- paste0(substr(warn_text, 1, 950), "...")

  fields <- list(
    list(name = "Status", value = sprintf("`%s`", status_label), inline = TRUE),
    list(name = "Active Slate", value = sprintf("`%s`", ifelse(is.na(slate), "<NA>", slate)), inline = TRUE),
    list(name = "Total Games", value = sprintf("`%s`", ifelse(is.na(tot_games), "<NA>", tot_games)), inline = TRUE),
    list(name = "Fatal Gate Failures", value = failed_text, inline = FALSE),
    list(name = "Stage [WARN]/[FAIL] Lines", value = paste0("```\n", warn_text, "\n```"), inline = FALSE)
  )
  # Blank rolling shot quality rows (NBA_analytics#669): the count against the cap, teams and windows.
  if (length(result$shot_quality_blanks)) {
    fields <- c(fields, list(list(name = "Blank Shot Quality Rows", inline = FALSE,
      value = sub("^.*rolling shot quality (is blank for )?", "", paste(result$shot_quality_blanks, collapse = "\n")))))
  }

  payload <- list(
    username = "NBA Quant Terminal",
    embeds = list(
      list(
        title = paste("NBA Web Publish Gate \u2022", status_label),
        description = sprintf("Run start: `%s` | Passed: `%s`",
                              if (is.na(result$run_start)) "<undetected>" else format(result$run_start, "%Y-%m-%d %H:%M:%S"),
                              paste(result$assertions_passed, collapse = ", ")),
        color = color,
        fields = fields,
        footer = list(text = paste("tools/publish_web.R \u2022", format(Sys.time(), "%Y-%m-%d %H:%M:%S")))
      )
    )
  )

  if (!nzchar(webhook_url)) {
    message(sprintf(">>> publish_web: no Discord webhook set for this outcome; skipping Discord notification (status=%s, slate=%s, total_games=%s, warnings=%d).",
                    status_label, ifelse(is.na(slate), "NA", slate), ifelse(is.na(tot_games), "NA", tot_games), length(warns)))
    return(invisible(FALSE))
  }

  if (!requireNamespace("httr", quietly = TRUE)) {
    message(">>> [WARN] publish_web: httr not installed; cannot post Discord notification.")
    return(invisible(FALSE))
  }

  res <- tryCatch(
    poster(webhook_url, payload),
    error = function(e) list(status_code = 500L, message = conditionMessage(e))
  )
  ok <- !is.null(res$status_code) && res$status_code %in% c(200L, 204L)
  if (ok) {
    message(sprintf(">>> publish_web: posted deploy outcome to Discord (status_code=%s).", res$status_code))
  } else {
    message(sprintf(">>> [WARN] publish_web: Discord webhook POST did not return 200/204 (status_code=%s).", res$status_code))
  }
  invisible(ok)
}

# ------------------------------------------------------------------------------
# GitHub issue notification for a blocked live publish (NBA_analytics#145).
#
# The Discord path above needs a webhook that is not set on the host, so a
# blocked 09:00 run went unnoticed for ~100 minutes. This reports the block
# where the owner already gets notified: a GitHub issue labelled
# `publish-blocked`, through the host's existing `gh` login.
#   * BLOCKED and live: comment on the open `publish-blocked` issue, or (after
#     making sure the label exists) open one. Never a second open one.
#   * Successful live publish: if one is open, comment that publishing has
#     recovered and close it.
#   * Dry runs never call gh (the call sites only fire on live runs, and the
#     notifier refuses a dry-run result as well).
#
# NOTIFICATION NEVER CHANGES THE GATE'S OUTCOME. Every gh failure (binary
# missing, not logged in, no network, non-zero exit, timeout) is caught and
# logged as a `>>> publish_web:` line; nothing here touches `result` or the
# exit code. Each gh call is bounded by system2(timeout = .PW_GH_TIMEOUT_SEC).
#
# The gh call is injectable (`runner`, and publish_web(gh_runner = )) so the
# tests drive this with a recording fake and never touch GitHub. A runner is
# function(args) -> list(status = <int>, out = <character>).
#
# The repo is private, but issue text still leaves this machine (GitHub email
# and mobile notifications, and anyone later given access), so every line goes
# through .pw_sanitize_public(), which strips the repo root, the home
# directory, any remaining absolute path, the host name and the user name.
# ------------------------------------------------------------------------------
.PW_GH_REPO        <- "kailot-harris/NBA_analytics"
.PW_GH_LABEL       <- "publish-blocked"
.PW_GH_TIMEOUT_SEC <- 60
.PW_GH_FALLBACK    <- "C:/Program Files/GitHub CLI/gh.exe"

# Task Scheduler's PATH may not include gh: NBA_GH_BIN override, then PATH,
# then the host's install location. "" when none exists.
.pw_gh_bin <- function() {
  override <- Sys.getenv("NBA_GH_BIN", "")
  if (nzchar(override)) return(if (file.exists(override)) override else "")
  on_path <- unname(Sys.which("gh"))
  if (nzchar(on_path)) return(on_path)
  if (file.exists(.PW_GH_FALLBACK)) return(.PW_GH_FALLBACK)
  ""
}

.pw_gh_default_runner <- function(args) {
  gh <- .pw_gh_bin()
  if (!nzchar(gh)) stop("gh CLI not found (checked NBA_GH_BIN, PATH and ", .PW_GH_FALLBACK, ")")
  old <- Sys.getenv(c("GH_PROMPT_DISABLED", "GH_NO_UPDATE_NOTIFIER"), unset = NA)
  on.exit({
    for (nm in names(old)) if (is.na(old[[nm]])) Sys.unsetenv(nm) else do.call(Sys.setenv, as.list(old[nm]))
  }, add = TRUE)
  Sys.setenv(GH_PROMPT_DISABLED = "1", GH_NO_UPDATE_NOTIFIER = "1")
  out <- suppressWarnings(system2(gh, shQuote(args), stdout = TRUE, stderr = TRUE,
                                  timeout = .PW_GH_TIMEOUT_SEC))
  st <- attr(out, "status")
  list(status = if (is.null(st)) 0L else as.integer(st),
       out = if (is.null(out)) character(0) else as.character(out))
}

.pw_regex_escape <- function(s) gsub("([][{}()+*^$|\\\\?.])", "\\\\\\1", s, perl = TRUE)

# Strip machine-specific detail from text bound for the GitHub issue tracker.
.pw_sanitize_public <- function(x,
                                repo_root = c(.pw_repo_root(), if (exists("PROJECT_DIR")) PROJECT_DIR),
                                home = c(Sys.getenv("USERPROFILE"), Sys.getenv("HOME"), path.expand("~")),
                                host = c(Sys.info()[["nodename"]], Sys.getenv("COMPUTERNAME")),
                                user = c(Sys.info()[["user"]], Sys.getenv("USERNAME"))) {
  if (!length(x)) return(character(0))
  x <- as.character(x)
  x[is.na(x)] <- ""
  variants <- function(p) {
    p <- p[!is.na(p) & nzchar(p)]
    if (!length(p)) return(character(0))
    fwd <- gsub("\\\\", "/", p)
    v <- unique(c(fwd, gsub("/", "\\\\", fwd), gsub("/", "\\\\\\\\", fwd)))
    v[order(nchar(v), decreasing = TRUE)]
  }
  replace_paths <- function(x, paths, placeholder) {
    for (p in variants(paths)) x <- gsub(.pw_regex_escape(p), placeholder, x, perl = TRUE, ignore.case = TRUE)
    x
  }
  # Longest first: the repo root lives under the home directory.
  x <- replace_paths(x, repo_root, "<repo>")
  x <- replace_paths(x, home, "<home>")
  # Any absolute path left over (another drive, a temp dir, a profile path).
  x <- gsub("(?<![A-Za-z0-9])[A-Za-z]:[\\\\/][^\\s'\"`<>|]*", "<path>", x, perl = TRUE)
  x <- gsub("(?<![A-Za-z0-9._-])/(?:home|Users)/[^\\s/'\"`<>|]+", "<home>", x, perl = TRUE)
  for (w in unique(c(host, user))) {
    if (is.na(w) || nchar(w) < 2L) next
    x <- gsub(sprintf("(?<![A-Za-z0-9])%s(?![A-Za-z0-9])", .pw_regex_escape(w)),
              if (w %in% host) "<host>" else "<user>", x, perl = TRUE, ignore.case = TRUE)
  }
  x
}

.pw_run_date <- function(result) {
  if (!is.null(result$run_start) && !is.na(result$run_start)) format(result$run_start, "%Y-%m-%d") else format(Sys.Date())
}

.pw_failed_fatal <- function(result) {
  Filter(function(ch) !isTRUE(ch$pass) && isTRUE(ch$fatal), result$checks)
}

.pw_gh_issue_title <- function(result) {
  ids <- vapply(.pw_failed_fatal(result), function(ch) as.character(ch$id), character(1))
  .pw_sanitize_public(sprintf("Publish gate blocked on %s: assertion%s %s",
                              .pw_run_date(result), if (length(ids) == 1L) "" else "s",
                              if (length(ids)) paste(ids, collapse = ", ") else "<none recorded>"))
}

.pw_gh_issue_body <- function(result, heading = "The NBA web publish gate blocked a live run") {
  fence <- function(lines) c("```", gsub("```", "'''", lines, fixed = TRUE), "```")
  run_time <- if (!is.null(result$run_start) && !is.na(result$run_start)) format(result$run_start, "%Y-%m-%d %H:%M") else "<undetected>"
  failed <- .pw_failed_fatal(result)
  body <- c(sprintf("## %s (%s)", heading, .pw_run_date(result)), "",
            sprintf("Run start: `%s`. Nothing was published; the live site still shows the last published data.", run_time),
            "", "### Failing fatal assertions", "")
  if (!length(failed)) body <- c(body, "- none recorded")
  for (ch in failed) body <- c(body, sprintf("- **%s** (%s): %s", ch$id, ch$name, ch$summary))
  for (ch in failed) {
    detail <- trimws(as.character(unlist(ch$detail)), which = "right")
    detail <- detail[nzchar(trimws(detail))]
    if (!length(detail)) next
    body <- c(body, "", sprintf("#### %s: first lines of output", ch$id), "", fence(head(detail, 15)))
    if (length(detail) > 15) body <- c(body, sprintf("(%d more line(s) in the local log)", length(detail) - 15))
  }
  # V restoring a file is not fatal, but the issue should still say it happened.
  for (ch in Filter(function(ch) identical(ch$id, "V") && !isTRUE(ch$pass) && !isTRUE(ch$fatal), result$checks)) {
    body <- c(body, "", "### Kept at the last committed version (non-fatal)", "",
              sprintf("- **%s** (%s): %s", ch$id, ch$name, ch$summary))
    detail <- trimws(as.character(unlist(ch$detail)), which = "right")
    detail <- detail[nzchar(trimws(detail))]
    if (length(detail)) body <- c(body, "", fence(head(detail, 15)))
  }
  warns <- as.character(unlist(result$stage_warnings))
  body <- c(body, "", sprintf("### Stage warnings (%d in the run window%s)", length(warns),
                              if (length(warns) > 5) ", first 5 shown" else ""), "")
  body <- c(body, if (length(warns)) fence(head(warns, 5)) else "None in the run window.")
  body <- c(body, "", "---",
            sprintf("Posted by `tools/publish_web.R` (#145). This issue is closed automatically by the next successful live publish."))
  paste(.pw_sanitize_public(body), collapse = "\n")
}

.pw_gh_recovery_body <- function(result) {
  run_time <- if (!is.null(result$run_start) && !is.na(result$run_start)) format(result$run_start, "%Y-%m-%d %H:%M") else "<undetected>"
  paste(.pw_sanitize_public(c(
    sprintf("## Publishing recovered (%s)", .pw_run_date(result)), "",
    sprintf("The run starting `%s` passed every fatal assertion and pushed to `%s`. Closing.",
            run_time, if (is.null(result$publish_branch)) "main" else result$publish_branch),
    "", "---", "Posted by `tools/publish_web.R` (#145).")), collapse = "\n")
}

.pw_notify_github <- function(result, runner = NULL, repo = .PW_GH_REPO, label = .PW_GH_LABEL) {
  if (is.null(runner)) runner <- .pw_gh_default_runner
  tryCatch({
    if (isTRUE(result$dry_run)) return(invisible("skipped: dry run"))
    blocked   <- isTRUE(result$blocked)
    published <- isTRUE(result$published)
    if (!blocked && !published) return(invisible("skipped: not a live outcome"))

    gh <- function(args, what) {
      res <- tryCatch(runner(args), error = function(e) list(status = NA_integer_, out = conditionMessage(e)))
      st <- suppressWarnings(as.integer(res$status))
      if (length(st) != 1L || is.na(st) || st != 0L) {
        stop(sprintf("gh %s failed (exit %s%s): %s", what,
                     if (length(st) == 1L && !is.na(st)) st else "NA",
                     if (identical(st, 124L)) ", timed out" else "",
                     paste(head(as.character(res$out), 3), collapse = " | ")), call. = FALSE)
      }
      as.character(res$out)
    }
    with_body <- function(text, f) {
      path <- tempfile("publish_web_gh_", fileext = ".md")
      on.exit(unlink(path), add = TRUE)
      writeLines(text, path, useBytes = TRUE)
      f(path)
    }

    open_out <- gh(c("issue", "list", "--repo", repo, "--label", label, "--state", "open",
                     "--json", "number", "--jq", ".[].number", "--limit", "20"), "issue list")
    open_nums <- suppressWarnings(as.integer(trimws(open_out)))
    open_nums <- sort(open_nums[!is.na(open_nums)])
    existing <- if (length(open_nums)) open_nums[[1]] else NA_integer_

    if (blocked) {
      if (!is.na(existing)) {
        with_body(.pw_gh_issue_body(result, "Blocked again"), function(p)
          gh(c("issue", "comment", existing, "--repo", repo, "--body-file", p), "issue comment"))
        message(sprintf(">>> publish_web: commented on open %s issue #%d.", label, existing))
        return(invisible(sprintf("commented #%d", existing)))
      }
      labels <- gh(c("label", "list", "--repo", repo, "--search", label, "--json", "name",
                     "--jq", ".[].name", "--limit", "100"), "label list")
      if (!(label %in% trimws(labels))) {
        gh(c("label", "create", label, "--repo", repo, "--color", "B60205",
             "--description", "The publish gate blocked a live run (opened by tools/publish_web.R)"),
           "label create")
        message(sprintf(">>> publish_web: created the %s label.", label))
      }
      out <- with_body(.pw_gh_issue_body(result), function(p)
        gh(c("issue", "create", "--repo", repo, "--title", .pw_gh_issue_title(result),
             "--label", label, "--body-file", p), "issue create"))
      message(sprintf(">>> publish_web: opened %s issue %s", label, paste(tail(out, 1), collapse = "")))
      return(invisible("created"))
    }

    # Successful live publish.
    if (is.na(existing)) return(invisible("nothing open"))
    with_body(.pw_gh_recovery_body(result), function(p)
      gh(c("issue", "comment", existing, "--repo", repo, "--body-file", p), "issue comment"))
    gh(c("issue", "close", existing, "--repo", repo), "issue close")
    message(sprintf(">>> publish_web: publishing recovered; closed %s issue #%d.", label, existing))
    invisible(sprintf("closed #%d", existing))
  }, error = function(e) {
    message(sprintf(">>> [WARN] publish_web: GitHub %s notification skipped: %s",
                    label, conditionMessage(e)))
    invisible("failed")
  })
}

# ------------------------------------------------------------------------------
# Pipeline-crash alert (NBA_analytics#161, follow-up to #145).
#
# #145 covered the gate only. When run_full_pipeline.R itself exits non-zero,
# schedule_daily.bat never reaches publish_web.R, so nothing is opened and the
# site goes stale silently. tools/notify_pipeline_failure.R (called from the
# .bat's failure branch) calls .pw_notify_pipeline_failure() below: it opens one
# `pipeline-failed` issue, or comments on the open one, carrying a sanitized
# tail of the run log. Same contract as .pw_notify_github(): the gh runner is
# injectable, every line goes through .pw_sanitize_public(), and nothing here
# can throw or touch an exit code. The issue is closed by hand once the
# pipeline is healthy again (a recurring crash comments on it instead of
# opening a new one each night).
# ------------------------------------------------------------------------------
.PW_GH_LABEL_CRASH <- "pipeline-failed"

.pw_pipeline_failure_body <- function(exit_code, log_tail, when, heading) {
  fence <- function(lines) c("```", gsub("```", "'''", lines, fixed = TRUE), "```")
  body <- c(sprintf("## %s (%s)", heading, format(when, "%Y-%m-%d %H:%M")), "",
            sprintf("`run_full_pipeline.R` exited with code `%s` before the publish gate ran.", exit_code),
            "Nothing was published; the live site still shows the last published data.", "",
            sprintf("### Last %d line(s) of the run log", length(log_tail)), "",
            if (length(log_tail)) fence(log_tail) else "The run log could not be read.",
            "", "---",
            "Posted by `tools/notify_pipeline_failure.R` (#161). Close this issue once a scheduled run is healthy again.")
  paste(.pw_sanitize_public(body), collapse = "\n")
}

.pw_notify_pipeline_failure <- function(exit_code, log_path = NULL, runner = NULL,
                                        repo = .PW_GH_REPO, label = .PW_GH_LABEL_CRASH,
                                        tail_lines = 40L, when = Sys.time()) {
  if (is.null(runner)) runner <- .pw_gh_default_runner
  tryCatch({
    log_tail <- character(0)
    if (!is.null(log_path) && file.exists(log_path)) {
      log_tail <- tryCatch(utils::tail(readLines(log_path, warn = FALSE, encoding = "UTF-8"), tail_lines),
                           error = function(e) character(0))
      log_tail <- log_tail[nzchar(trimws(log_tail))]
    }
    gh <- function(args, what) {
      res <- tryCatch(runner(args), error = function(e) list(status = NA_integer_, out = conditionMessage(e)))
      st <- suppressWarnings(as.integer(res$status))
      if (length(st) != 1L || is.na(st) || st != 0L) {
        stop(sprintf("gh %s failed (exit %s): %s", what, if (length(st) == 1L && !is.na(st)) st else "NA",
                     paste(head(as.character(res$out), 3), collapse = " | ")), call. = FALSE)
      }
      as.character(res$out)
    }
    with_body <- function(text, f) {
      path <- tempfile("pipeline_failed_gh_", fileext = ".md")
      on.exit(unlink(path), add = TRUE)
      writeLines(text, path, useBytes = TRUE)
      f(path)
    }
    open_out <- gh(c("issue", "list", "--repo", repo, "--label", label, "--state", "open",
                     "--json", "number", "--jq", ".[].number", "--limit", "20"), "issue list")
    open_nums <- sort(suppressWarnings(as.integer(trimws(open_out))))
    open_nums <- open_nums[!is.na(open_nums)]
    if (length(open_nums)) {
      with_body(.pw_pipeline_failure_body(exit_code, log_tail, when, "Failed again"), function(p)
        gh(c("issue", "comment", open_nums[[1]], "--repo", repo, "--body-file", p), "issue comment"))
      message(sprintf(">>> notify_pipeline_failure: commented on open %s issue #%d.", label, open_nums[[1]]))
      return(invisible(sprintf("commented #%d", open_nums[[1]])))
    }
    labels <- gh(c("label", "list", "--repo", repo, "--search", label, "--json", "name",
                   "--jq", ".[].name", "--limit", "100"), "label list")
    if (!(label %in% trimws(labels))) {
      gh(c("label", "create", label, "--repo", repo, "--color", "B60205",
           "--description", "run_full_pipeline.R crashed before the publish gate (opened by tools/notify_pipeline_failure.R)"),
         "label create")
    }
    title <- .pw_sanitize_public(sprintf("Pipeline crashed on %s (exit %s)", format(when, "%Y-%m-%d"), exit_code))
    out <- with_body(.pw_pipeline_failure_body(exit_code, log_tail, when, "The NBA pipeline crashed before the publish gate"),
                     function(p) gh(c("issue", "create", "--repo", repo, "--title", title,
                                      "--label", label, "--body-file", p), "issue create"))
    message(sprintf(">>> notify_pipeline_failure: opened %s issue %s", label, paste(tail(out, 1), collapse = "")))
    invisible("created")
  }, error = function(e) {
    message(sprintf(">>> [WARN] notify_pipeline_failure: GitHub %s notification skipped: %s", label, conditionMessage(e)))
    invisible("failed")
  })
}

# ------------------------------------------------------------------------------
# publish_web() - the explicitly-callable entry point.
#
# Deliberately NOT guarded by a `sys.nframe() == 0`-style top-level-only check:
# that is a documented silent-no-op failure mode across this estate (it is
# issue #1 in this very repo), because source()ing from an orchestrator changes
# frame depth, so the guard no-ops while still reporting success. Callers invoke
# this function explicitly; the CLI wrapper at the bottom keys off
# commandArgs(), not frame depth.
# ------------------------------------------------------------------------------
publish_web <- function(dry_run = TRUE,
                        run_start = NULL,
                        season = MATCHUPS_HOOPR_SEASON,
                        publish_branch = "main",
                        fail_on_exporter_warnings = FALSE,
                        skip_contracts = FALSE,
                        commit_message = NULL,
                        gh_runner = NULL) {
  # gh_runner: injectable gh call for .pw_notify_github() (tests only); NULL
  # means the real gh CLI. It never affects the gate's decision.

  repo_root <- .pw_repo_root()
  log_lines <- if (file.exists(LOG_FILE)) readLines(LOG_FILE, warn = FALSE) else character(0)
  if (is.null(run_start)) run_start <- .pw_detect_run_start(log_lines)
  if (is.null(commit_message)) {
    commit_message <- sprintf("Publish NBA web artifacts from the %s pipeline run",
                              if (is.na(run_start)) format(Sys.Date()) else format(run_start, "%Y-%m-%d %H:%M"))
  }

  synced_media <- .pw_sync_media(dry_run = dry_run)
  # V first: on a live run it may put the ledger or WPA files back to HEAD, and
  # the manifest refresh and every later assertion must see the restored files.
  fo_checks <- .assert_fo_contract_checks(repo_root, restore = !dry_run)
  kept <- unique(c(.pw_kept_files(log_lines), fo_checks$kept))
  .pw_refresh_manifest(dry_run, schedule_path = CACHE_MATCHUPS_SCHEDULE(season))

  checks <- list(
    .assert_mtime_freshness(run_start, kept),
    .assert_slate_agreement(season),
    .assert_nonempty_diff(repo_root),
    .assert_publish_branch(repo_root, publish_branch),
    .assert_log_scan(log_lines, fail_on_exporter_warnings),
    .assert_payload_provenance(run_start, kept),
    .assert_web_contracts(skip_contracts),
    .assert_manifest_and_coverage(WEB_DATA_DIR, schedule_path = CACHE_MATCHUPS_SCHEDULE(season),
                                  kept = kept),
    .assert_lifecycle(WEB_DATA_DIR),
    .assert_shap_coverage(WEB_DATA_DIR),
    .assert_rotation_files(file.path(WEB_DATA_DIR, "rotations")),
    fo_checks
  )

  passed  <- vapply(checks, function(ch) isTRUE(ch$pass), logical(1))
  fatal   <- vapply(checks, function(ch) isTRUE(ch$fatal), logical(1))
  blocked <- any(!passed & fatal)

  # ---- report ----------------------------------------------------------------
  cat("\n================================================================\n")
  cat(sprintf("NBA web publish gate  [%s]\n",
              if (dry_run) "DRY RUN - nothing will be published" else "LIVE PUBLISH"))
  cat("================================================================\n")
  cat(sprintf("  repo root        : %s\n", ifelse(is.na(repo_root), "<not a git repo>", repo_root)))
  cat(sprintf("  publish branch   : %s\n", publish_branch))
  cat(sprintf("  hoopR season     : %d\n", as.integer(season)))
  cat(sprintf("  pipeline log     : %s (%d lines)\n", LOG_FILE, length(log_lines)))
  cat(sprintf("  run start        : %s\n",
              ifelse(is.na(run_start), "<undetected>", format(run_start, "%Y-%m-%d %H:%M:%S"))))
  cat(sprintf("  schedule cache   : %s\n", CACHE_MATCHUPS_SCHEDULE(season)))
  cat("\n-- Assertions --------------------------------------------------\n")
  for (ch in checks) {
    cat(sprintf("  [%s] %s. %s - %s\n",
                if (ch$pass) "PASS" else if (ch$fatal) "FAIL" else "WARN",
                ch$id, ch$name, ch$summary))
    cat(paste0(ch$detail, collapse = "\n"), "\n", sep = "")
  }

  cat("\n-- Would publish -----------------------------------------------\n")
  cat(sprintf("  %d dataset(s) asserted from %s:\n", length(WEB_DATA_FILES), WEB_DATA_DIR))
  for (f in WEB_DATA_FILES) cat(sprintf("    - %s\n", basename(f)))
  cat(sprintf("  commit message   : %s\n", commit_message))
  cat(sprintf("  push sequence    : commit -> fetch + rebase onto origin -> push NBA_analytics %s (deploy belongs to the aggregator's sync-sports.yml)\n",
              publish_branch))

  if (length(fo_checks$restored)) {
    cat(sprintf("  restored to HEAD : %s (assertion V; the rest publishes)\n",
                paste(fo_checks$restored, collapse = ", ")))
    message(sprintf(">>> [WARN] publish_web: assertion V - %s failed the aggregator's check; restored the last committed version, publishing the rest.",
                    paste(fo_checks$restored, collapse = ", ")))
  }

  for (l in checks[[5]]$shot_quality_blanks) message(l)

  cat("\n-- Verdict -----------------------------------------------------\n")
  if (blocked) {
    cat("  BLOCKED - at least one fatal assertion failed. PUBLISHING NOTHING.\n")
    cat("  Yesterday's correct site stays up rather than a half-updated one.\n")
    for (ch in checks[!passed & fatal]) {
      message(sprintf(">>> [WARN] publish_web: assertion %s FAILED (%s) - publishing nothing. %s",
                      ch$id, ch$name, ch$summary))
    }
  } else if (dry_run) {
    cat("  ALL ASSERTIONS PASSED - a live run would publish the artifacts listed above.\n")
  } else {
    cat("  ALL ASSERTIONS PASSED - proceeding to commit and push.\n")
  }
  cat("================================================================\n\n")

  result <- list(
    dry_run = dry_run, blocked = blocked, run_start = run_start, season = as.integer(season),
    repo_root = repo_root, publish_branch = publish_branch,
    assertions_passed = as.character(vapply(checks[passed], function(ch) ch$id, character(1))),
    assertions_failed = as.character(vapply(checks[!passed], function(ch) ch$id, character(1))),
    slate_computed = checks[[2]]$computed,
    slate_published = checks[[2]]$published,
    publish_branch_actual = checks[[4]]$branch,
    stage_warnings = checks[[5]]$warnings,
    shot_quality_blanks = checks[[5]]$shot_quality_blanks,
    stale_payloads = checks[[6]]$stale,
    unstamped_payloads = checks[[6]]$unstamped,
    pending_changes = checks[[3]]$changed,
    synced_media = synced_media,
    contracts_pass = isTRUE(checks[[7]]$pass),
    manifest_pass = isTRUE(checks[[8]]$pass),
    lifecycle_pass = isTRUE(checks[[9]]$pass),
    rotation_failures = checks[[5]]$rotation_failures,
    rotations_pass = isTRUE(checks[[11]]$pass),
    fo_contract_pass = isTRUE(fo_checks$pass),
    fo_contract_restored = fo_checks$restored,
    checks = checks, published = FALSE, steps = list()
  )

  if (blocked || dry_run) {
    if (blocked && !dry_run) {
      .pw_notify_discord(result)
      .pw_notify_github(result, runner = gh_runner)
    }
    return(invisible(result))
  }

  result$steps <- .pw_do_publish(repo_root, checks[[3]]$paths, commit_message, publish_branch)
  result$published <- TRUE
  message(sprintf(">>> publish_web: web artifacts committed and pushed to NBA_analytics %s. The site changes when the aggregator's sync-sports.yml next pulls; this script does not deploy.",
                  publish_branch))
  .pw_notify_discord(result)
  .pw_notify_github(result, runner = gh_runner)
  invisible(result)
}

# ------------------------------------------------------------------------------
# CLI wrapper. Keyed off commandArgs() - i.e. "was I invoked as
# `Rscript tools/publish_web.R`" - NOT off sys.nframe(). source()ing this file
# from another script or from `Rscript -e` defines the function and runs
# nothing.
#   Rscript tools/publish_web.R                  # dry run (default)
#   Rscript tools/publish_web.R --publish        # live publish
#   Rscript tools/publish_web.R --strict-warnings
#   Rscript tools/publish_web.R --skip-contracts   # G cannot run; say so loudly
# Exit status: 0 only when nothing fatal failed; 1 on any fatal failure, so a
# scheduled caller can branch on it.
# ------------------------------------------------------------------------------
local({
  argv <- commandArgs(trailingOnly = FALSE)
  files <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (!any(grepl("publish_web\\.R$", files))) return(invisible(NULL))
  opts <- commandArgs(trailingOnly = TRUE)
  known_opts <- c("--publish", "--strict-warnings", "--skip-contracts")
  unknown_opts <- setdiff(opts, known_opts)
  if (length(unknown_opts)) {
    stop(sprintf(
      "publish_web.R: unknown CLI option(s): %s. Valid options: %s",
      paste(shQuote(unknown_opts), collapse = ", "),
      paste(known_opts, collapse = ", ")
    ), call. = FALSE)
  }
  res <- publish_web(dry_run = !("--publish" %in% opts),
                     fail_on_exporter_warnings = "--strict-warnings" %in% opts,
                     skip_contracts = "--skip-contracts" %in% opts)
  quit(status = if (isTRUE(res$blocked)) 1L else 0L)
})
