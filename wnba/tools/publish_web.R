# ==============================================================================
# WNBA Analytics - Web Artifact Publish Gate
# Path: <repo root>/tools/publish_web.R
#
# Ported from NFL Analytics' tools/publish_web.R (its GitHub issue #38) on
# 2026-10-26, as step 3a of the four-sport publish-cadence work, by way of the
# MLB and NBA ports written the same day. Read NFL's header for the full
# rationale behind the shared assertions; this header records only what is
# DIFFERENT about WNBA, because a verbatim restatement would be a second copy
# free to drift from the original.
#
# WHY THIS EXISTS
# ---------------
# Every script in this repo is deliberately fail-safe: "check file.exists(),
# fall back to a clearly labeled synthetic value, never hard-crash the
# pipeline" (CLAUDE.md). That is the right design for a daily unattended run,
# and it is exactly why a pipeline exit code cannot authorise a deploy -- a run
# that fell back to synthetic data for every stage still exits 0. This gate
# asserts on the ARTIFACTS, never on an exit code.
#
# Default mode is a DRY RUN: every assertion runs, a report is printed naming
# exactly what would be published, and nothing is committed or pushed. Any
# failed fatal assertion => publish nothing, exit non-zero, leave yesterday's
# correct site up rather than a half-updated one.
#
# WHAT WNBA HAD BEFORE THIS
# -------------------------
# No publish path at all. schedule_daily.bat ran the pipeline, graded bets and
# refreshed the slate, and then stopped -- no commit, no push. Every byte of
# output this repo produced reached the live site only when a human ran a sync
# by hand. That is the gap 3b closes, and this file is the gate it closes it
# behind.
#
# THE SEVEN ASSERTIONS
#   A  mtime freshness - every entry of config.R's WEB_DATA_FILES has an mtime
#      later than the run start. The nineteen filenames are NEVER re-typed
#      here; they are read from config.R, which is now also where
#      pipeline_stages.R's stage `output =` fields and export_web_json.R's
#      write targets get their paths. Unlike the NBA and MLB ports, WNBA has no
#      non-members: every JSON in web/public/data is written by a stage this
#      pipeline runs. See config.R for why that differs from NBA despite the
#      two repos looking alike.
#   B  schedule coverage - the season, the team count and the game count are
#      INDEPENDENTLY recomputed from CACHE_WNBA_SCHEDULE and compared to the
#      header projections_models_metadata.json actually published. See
#      .compute_coverage_from_schedule() for the rule, and read the note there
#      about `total_schedule_games` before treating its sub-check as a bug.
#   C  non-empty diff  - `git status --porcelain` must show real pending changes
#      under WEB_DATA_DIR / WEB_MEDIA_DIR before any commit is attempted.
#      WEB_MEDIA_DIR is included because the bracket page's net-rating
#      trajectory GIF is a published artifact too (config.R's
#      MEDIA_NET_RATING_TRAJECTORY_GIF), and a publish that committed the JSON
#      without it would ship a page referencing last week's animation.
#   D  fallback scan   - surfaces SYNTHETIC_FALLBACK and [WARN] lines from the
#      run window. This is WNBA's most load-bearing reporting assertion, and it
#      is the one that differs most from the siblings: because every script here
#      falls back to labelled synthetic values rather than failing, the log is
#      the ONLY place that substitution is visible. The artifact looks
#      structurally perfect either way. Reporting-only by default, fatal under
#      --strict-warnings.
#   E  publish branch  - HEAD must be on the branch the aggregator's
#      sync-sports.yml actually subtree-pulls (main). The commit+push below
#      pushes `origin HEAD`, so from a feature branch the data would be
#      committed there, pushed, and reported as published while
#      sync-sports.yml went on pulling main and the site never changed. Fatal,
#      and checked BEFORE anything is committed.
#   F  payload provenance - reads the embedded `generated_at` stamp of every
#      payload that carries one and requires it to be at or after the run
#      start. It is the assertion that catches staleness A is structurally
#      incapable of seeing: an mtime is a property of the filesystem, so any
#      git checkout, restore, stash or merge satisfies A over unchanged bytes.
#      That is not hypothetical -- it is how MLB's two-day-stale projections
#      survived a green run and a clean tree on 2026-10-25, which is where this
#      assertion came from.
#
#      KNOWN GAP, reported rather than silently tolerated: only 1 of WNBA's 18
#      published payloads carries a `generated_at` at all -- the weakest
#      coverage of the four sports. F names the other seventeen in its detail
#      lines rather than implying it has checked them. Stamping every payload is
#      an exporter change, not a gate change, and is left as follow-up; it is
#      the single highest-value follow-up this port leaves behind.
#
#   G  web contracts - runs the web suite's `contracts` stage against the
#      UNCOMMITTED payload. A to F ask when a file was written, whether its
#      bytes changed, what the log said, whose branch it is on and when the
#      payload says it was generated; none of them reads the numbers inside
#      and asks whether they agree with each other. Added 2026-10-26 after
#      all six passed at 08:01 over a payload whose projected wins summed to
#      331 against the 330 published beside them. Fatal, with
#      web/tests/known-issues.json as the documented escape valve.
#
#   L  lifecycle (WNBA#250) - every data file's manifest entry carries a
#      lifecycle (live | season_final | archived) that matches config.R, and
#      every season_final file still hashes to its frozen_sha256. A file with no
#      lifecycle fails in both modes. Off-season, F and I run in full on LIVE
#      files only; season_final files are pinned by L's hash check instead of
#      being stamp/lag-checked; archived files are listed. In-season, A-I are
#      unchanged. Freeze a finished season with tools/freeze_season.R.
#
#   V  aggregator gates 5 and 6 (front-office#357) - runs front-office's
#      forecast-ledger check and Win Probability Added check, vendored in
#      tools/fo-contract-checks/ with a sha256 manifest, on this checkout. A
#      failing forecast_ledger.json, or failing player_wpa.json / wpa_games/,
#      is put back to its last committed version and everything else
#      publishes (non-fatal); a restored file that still fails, an edited
#      vendored copy or a missing node is FATAL. See the assertion's header.
#
# SEASONAL SCOPE
# --------------
# The WNBA season runs ~May to end of October and schedule_daily.bat refuses to
# run the pipeline outside it (see that file's seasonal guard, and
# WNBA_REPLICATION_PLAN.md (e) risk #1). This gate does NOT carry its own
# seasonal guard, on purpose: out of season there is no run, so there is no run
# start, so assertion A fails and the gate blocks. Blocking is the correct
# out-of-season behaviour and it falls out of the existing assertions rather
# than needing a second copy of the season window to drift from the .bat's.
#
# ONE DEPLOY PATH
# ---------------
# This file commits and pushes WNBA_analytics and NOTHING ELSE. It does not
# subtree-pull and it does not push front-office. The aggregator's
# .github/workflows/sync-sports.yml is the single mechanism that moves the live
# site. Pushing WNBA_analytics triggers no deploy on its own -- it makes the
# artifacts available for sync-sports.yml to pull on its next run or dispatch.
#
# ------------------------------------------------------------------------------
# ## Failure reproductions
# ------------------------------------------------------------------------------
# Per CLAUDE.md, inline multi-line `Rscript -e` segfaults on this machine, so
# each of these is written as a one-liner. Anything longer goes in a temp .R
# file.
#
# A FAILS (no mutation, nothing written):
#     Rscript -e "source('tools/publish_web.R'); print(publish_web(dry_run = TRUE, run_start = Sys.time())$assertions_failed)"
#
# B FAILS (no mutation):
#     Rscript -e "source('tools/publish_web.R'); print(.assert_schedule_coverage(published_override = list(season = 1999L, teams_count = 2L, total_schedule_games = 1L))$summary)"
#
# C FAILS: the DEFAULT state of a checkout whose web/ tree is already
#   committed, so no setup is required. The dry run reports "CLEAN against HEAD".
#
# E FAILS (no mutation):
#     Rscript -e "source('tools/publish_web.R'); print(publish_web(dry_run = TRUE, publish_branch = 'no-such-branch')$assertions_failed)"
#
# D's matcher, on synthetic text, with no setup:
#     Rscript -e "source('tools/publish_web.R'); print(.scan_fallback_warnings(c('[2026-10-25 08:00:00] [WARN] [x.R] Using SYNTHETIC_FALLBACK roster'), as.POSIXct('2026-10-25 07:00:00')))"
#
# F's parser, on the one stamped payload:
#     Rscript -e "source('tools/publish_web.R'); print(.pw_payload_generated_at(WEB_JSON_PROJECTIONS_MODELS_METADATA))"
#
# V on the committed files (read-only when restore = FALSE):
#     Rscript -e "source('tools/publish_web.R'); print(.assert_fo_contract_checks(.pw_repo_root(), restore = FALSE)$summary)"
# ==============================================================================

# ------------------------------------------------------------------------------
# Bootstrap. tools/ scripts in this repo setwd() to the project root before
# source()ing dependencies by bare filename (CLAUDE.md, "Folder layout"), so
# they run correctly regardless of invocation location. The root is DERIVED,
# never hardcoded -- a second absolute path would be a second thing to drift.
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
source("logging_utils.R")
source("config.R")

.PW_LOG_SCRIPT <- "publish_web.R"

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
  # rebase rewrites commits, so it needs a committer identity too.
  if (length(args) && args[1] %in% c("commit", "rebase")) {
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
# Run-start discovery. Parsed from LOG_FILE's own "Pipeline run started." marker
# (run_full_pipeline.R:47, in logging_utils.R's
# "[YYYY-MM-DD HH:MM:SS] [LEVEL] [script] msg" format), so a scheduled
# unattended run has nothing to pass in. Overridable for tests and for
# republishing a specific historical run.
# ------------------------------------------------------------------------------
.pw_log_timestamp <- function(lines) {
  ts <- sub("^\\[([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2})\\].*$", "\\1", lines)
  ts[!grepl("^[0-9]{4}-", ts)] <- NA_character_
  as.POSIXct(ts, format = "%Y-%m-%d %H:%M:%S", tz = "")
}

.pw_detect_run_start <- function(log_lines) {
  # The in-season pipeline logs "Pipeline run started"; the offseason DAG
  # (build_offseason_monitor.R) never does, so matching only that marker made
  # offseason publishes pick up a stale run from weeks earlier. Match the
  # offseason init line too and take the latest of either.
  hits <- grep("Pipeline run started|Initializing Offseason Dynamics Monitor weekly DAG run",
               log_lines)
  if (!length(hits)) return(NA)
  tail(.pw_log_timestamp(log_lines[hits]), 1)
}

# ------------------------------------------------------------------------------
# ASSERTION A - mtime freshness
# ------------------------------------------------------------------------------
# `kept`: basenames assertion V put back to their last committed version; they
# are reported [KEPT] and not required to be fresh.
.assert_mtime_freshness <- function(run_start, mode = "inseason", kept = character(0)) {
  files <- if (identical(mode, "offseason")) {
    if (exists("WEB_DATA_FILES_OFFSEASON")) WEB_DATA_FILES_OFFSEASON else file.path(WEB_DATA_DIR, "offseason_monitor.json")
  } else {
    WEB_DATA_FILES
  }
  info  <- file.info(files)
  stale <- character(0)
  rows  <- vector("list", length(files))
  for (i in seq_along(files)) {
    f  <- files[i]
    mt <- info$mtime[i]
    present <- !is.na(info$size[i])
    if (basename(f) %in% kept) {
      rows[[i]] <- sprintf("    %-9s %-40s last committed version kept by assertion V", "[KEPT]", basename(f))
      next
    }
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
# ASSERTION B - schedule coverage.
#
# Independent re-derivation of the published metadata header from the schedule
# cache. CACHE_WNBA_SCHEDULE is long-form -- one row per TEAM per scheduled
# game, so twice the game count (config.R documents this) -- which is itself the
# reason this has to be recomputed rather than read: a naive nrow() would report
# double and look plausible.
#
#   * season       : CURRENT_SEASON, cross-checked against the `season` column
#                    actually present in the cache AND against the season the
#                    exporter published. Three-way, because this repo has a
#                    documented history of season-scope slips.
#   * teams_count  : distinct franchise abbreviations in the schedule, after
#                    dropping the exhibition/All-Star codes wehoop ships
#                    (CLAUDE.md: DEL, WIL, ALL, USA, STE, CLA, COL, COOP,
#                    SPO...). The filter is `%in% names(WNBA_TEAMS)`, the
#                    documented rule, with CONN -> CON normalised first --
#                    without that normalisation the Connecticut Sun are silently
#                    dropped, which is the exact ported bug CLAUDE.md warns
#                    about.
#   * total_schedule_games : the distinct regular-season (season_type == 2)
#                    game count.
#
# READ THIS BEFORE TREATING THE GAME-COUNT SUB-CHECK AS A BUG. The exporter's
# published `total_schedule_games` is NOT measured from the schedule at all --
# export_web_json.R:419 computes it as WNBA_TEAM_COUNT * WNBA_SEASON_GAMES / 2,
# i.e. 15 * 44 / 2 = 330, a pure structural constant. The real 2026 schedule
# holds 332 distinct regular-season games. So the published figure is a
# league-structure expectation wearing a measurement's name, and it is off by
# two against the actual slate.
#
# This sub-check is therefore REPORTED, NOT FATAL, and carries a tolerance. It
# is kept rather than dropped because the comparison is genuinely useful -- a
# schedule that diverged from 15*44/2 by twenty games would mean a truncated or
# wrong-season wehoop pull -- but failing a publish over a two-game gap that is
# the exporter's own arithmetic, not a data defect, would make the gate
# permanently red, and a permanently red gate is one everybody learns to
# ignore. The right fix is for the exporter to publish the measured count (and
# ideally both); that is an exporter change, noted here as follow-up.
# ------------------------------------------------------------------------------
.pw_normalize_team_abbr <- function(x) {
  # The CONN -> CON normalisation documented in CLAUDE.md. Deliberately not
  # imported from daily_ingest.R's normalize_team_abbreviation(): sourcing that
  # file runs an ingestion script. This is the one rule it applies that matters
  # for a team COUNT, and it is stated here with that limitation named rather
  # than silently reimplementing the whole helper.
  x <- as.character(x)
  ifelse(x == "CONN", "CON", x)
}

.compute_coverage_from_schedule <- function(season = CURRENT_SEASON,
                                            schedule_path = CACHE_WNBA_SCHEDULE) {
  empty <- list(season = NA_integer_, teams_count = NA_integer_,
                total_schedule_games = NA_integer_, completed_games = NA_integer_,
                last_completed = NA, path = schedule_path, note = NULL)
  if (!file.exists(schedule_path)) {
    empty$note <- sprintf("%s is absent", basename(schedule_path))
    return(empty)
  }
  sched <- tryCatch(as.data.frame(readRDS(schedule_path)), error = function(e) NULL)
  if (is.null(sched)) {
    empty$note <- "schedule cache unreadable"
    return(empty)
  }
  need <- c("game_id", "game_date", "season", "season_type", "team_abbreviation")
  if (!all(need %in% names(sched))) {
    empty$note <- sprintf("schedule cache lacks %s",
                          paste(setdiff(need, names(sched)), collapse = ", "))
    return(empty)
  }

  s <- sched[!is.na(sched$season) & as.integer(sched$season) == as.integer(season), , drop = FALSE]
  if (!nrow(s)) {
    empty$note <- sprintf("schedule cache holds no season-%d rows", as.integer(season))
    return(empty)
  }

  abbr <- .pw_normalize_team_abbr(s$team_abbreviation)
  franchises <- unique(abbr[abbr %in% names(WNBA_TEAMS)])

  games <- s[!duplicated(s$game_id), , drop = FALSE]
  regular <- games[!is.na(games$season_type) & as.integer(games$season_type) == 2L, , drop = FALSE]

  completed <- if ("is_completed" %in% names(games)) {
    games[!is.na(games$is_completed) & as.logical(games$is_completed), , drop = FALSE]
  } else {
    games[0, , drop = FALSE]
  }
  last_completed <- if (nrow(completed)) max(as.Date(completed$game_date), na.rm = TRUE) else NA

  list(season = as.integer(season),
       teams_count = length(franchises),
       total_schedule_games = as.integer(nrow(regular)),
       completed_games = as.integer(nrow(completed)),
       last_completed = last_completed,
       path = schedule_path, note = NULL)
}

.assert_offseason_coverage <- function(monitor_path = WEB_JSON_OFFSEASON_MONITOR) {
  if (!file.exists(monitor_path)) {
    return(list(
      id = "B", name = "off-season schedule coverage (valid week bounds 1-30 and phase tags)",
      pass = FALSE, fatal = TRUE,
      detail = sprintf("    [FAIL] Offseason monitor artifact missing: %s", basename(monitor_path)),
      summary = "offseason_monitor.json missing"
    ))
  }
  
  ds <- tryCatch(jsonlite::fromJSON(monitor_path, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(ds)) {
    return(list(
      id = "B", name = "off-season schedule coverage (valid week bounds 1-30 and phase tags)",
      pass = FALSE, fatal = TRUE,
      detail = "    [FAIL] Unparseable offseason_monitor.json",
      summary = "unparseable JSON"
    ))
  }
  
  valid_phases <- c(
    "Post-Finals Review",
    "Draft Lottery & Overseas Tracking",
    "Qualifying Offers & Core Window",
    "Free Agency Signings",
    "NCAA Tournament & Draft Prep",
    "2027 Draft",
    "Training Camp Transition"
  )
  
  wk <- ds$currentWeekNumber
  phase <- ds$activePhase
  
  week_ok <- !is.null(wk) && is.numeric(wk) && wk >= 1 && wk <= 30
  phase_ok <- !is.null(phase) && (phase %in% valid_phases)
  
  pass <- week_ok && phase_ok
  
  list(
    id = "B", name = "off-season schedule coverage (valid week bounds 1-30 and phase tags)",
    pass = pass, fatal = TRUE,
    detail = c(
      sprintf("    week number   : %s  %s (bound: 1 to 30)", ifelse(is.null(wk), "<NULL>", wk), if (week_ok) "[OK]" else "[FAIL]"),
      sprintf("    active phase  : %s  %s", ifelse(is.null(phase), "<NULL>", phase), if (phase_ok) "[OK]" else "[FAIL]")
    ),
    summary = sprintf("week=%s phase='%s'", ifelse(is.null(wk), "<NA>", wk), ifelse(is.null(phase), "<NA>", phase))
  )
}

.assert_schedule_coverage <- function(season = CURRENT_SEASON,
                                      game_count_tolerance = 8L,
                                      published_override = NULL) {
  computed <- .compute_coverage_from_schedule(season)
  note <- computed$note
  published <- list(season = NA_integer_, teams_count = NA_integer_,
                    total_schedule_games = NA_integer_)

  if (!is.null(published_override)) {
    published <- published_override
  } else if (!file.exists(WEB_JSON_PROJECTIONS_MODELS_METADATA)) {
    note <- c(note, sprintf("%s is absent", basename(WEB_JSON_PROJECTIONS_MODELS_METADATA)))
  } else {
    j <- tryCatch(jsonlite::fromJSON(WEB_JSON_PROJECTIONS_MODELS_METADATA,
                                     simplifyVector = TRUE),
                  error = function(e) {
                    note <<- c(note, paste("unparseable JSON:", conditionMessage(e)))
                    NULL
                  })
    if (!is.null(j)) {
      if (!is.null(j$season))      published$season      <- as.integer(j$season[1])
      if (!is.null(j$teams_count)) published$teams_count <- as.integer(j$teams_count[1])
      if (!is.null(j$total_schedule_games)) {
        published$total_schedule_games <- as.integer(j$total_schedule_games[1])
      }
    }
  }

  # FATAL sub-checks: the season the site claims, and the number of franchises.
  season_ok <- !is.na(published$season) && identical(published$season, as.integer(season))
  teams_ok  <- !is.na(computed$teams_count) && !is.na(published$teams_count) &&
               identical(computed$teams_count, published$teams_count) &&
               identical(computed$teams_count, as.integer(WNBA_TEAM_COUNT))
  # REPORTED sub-check: see the long note above on why this one is not fatal.
  games_gap <- if (is.na(computed$total_schedule_games) || is.na(published$total_schedule_games)) {
    NA_integer_
  } else {
    as.integer(abs(computed$total_schedule_games - published$total_schedule_games))
  }
  games_within <- !is.na(games_gap) && games_gap <= game_count_tolerance

  pass <- isTRUE(season_ok) && isTRUE(teams_ok)

  list(id = "B", name = "schedule coverage (schedule cache vs published metadata header)",
       pass = pass, fatal = TRUE,
       computed = computed, published = published, games_gap = games_gap,
       detail = c(
         sprintf("    season        computed=%s published=%s  %s",
                 ifelse(is.na(computed$season), "<NA>", computed$season),
                 ifelse(is.na(published$season), "<NA>", published$season),
                 if (season_ok) "[OK]" else "[FAIL]"),
         sprintf("    franchises    computed=%s published=%s  (WNBA_TEAM_COUNT=%d) %s",
                 ifelse(is.na(computed$teams_count), "<NA>", computed$teams_count),
                 ifelse(is.na(published$teams_count), "<NA>", published$teams_count),
                 as.integer(WNBA_TEAM_COUNT),
                 if (teams_ok) "[OK]" else "[FAIL]"),
         sprintf("    reg. games    measured=%s published=%s  gap=%s tol=%d %s",
                 ifelse(is.na(computed$total_schedule_games), "<NA>", computed$total_schedule_games),
                 ifelse(is.na(published$total_schedule_games), "<NA>", published$total_schedule_games),
                 ifelse(is.na(games_gap), "<NA>", games_gap),
                 as.integer(game_count_tolerance),
                 if (games_within) "[reported, not fatal]" else "[reported, OUT OF TOLERANCE]"),
         "    note: the published game count is WNBA_TEAM_COUNT * WNBA_SEASON_GAMES / 2,",
         "          a structural constant, not a measurement - see this assertion's header.",
         sprintf("    completed     %s game(s), last on %s",
                 ifelse(is.na(computed$completed_games), "<NA>", computed$completed_games),
                 ifelse(is.na(computed$last_completed), "<NA>", format(computed$last_completed))),
         sprintf("    recomputed from %s", basename(computed$path)),
         if (length(note)) paste("    note:", note)),
       summary = sprintf("season=%s teams=%s/%s games measured=%s published=%s (gap %s)",
                         ifelse(is.na(published$season), "<NA>", published$season),
                         ifelse(is.na(computed$teams_count), "<NA>", computed$teams_count),
                         ifelse(is.na(published$teams_count), "<NA>", published$teams_count),
                         ifelse(is.na(computed$total_schedule_games), "<NA>", computed$total_schedule_games),
                         ifelse(is.na(published$total_schedule_games), "<NA>", published$total_schedule_games),
                         ifelse(is.na(games_gap), "<NA>", games_gap)))
}

# ------------------------------------------------------------------------------
# ASSERTION C - non-empty diff under the published trees.
# Resolved against the RUNTIME git root, never a hardcoded path.
# WEB_MEDIA_DIR is included alongside WEB_DATA_DIR; see the header note on the
# bracket page's trajectory GIF.
# ------------------------------------------------------------------------------
.assert_nonempty_diff <- function(repo_root, mode = "inseason") {
  if (is.na(repo_root)) {
    return(list(id = "C", name = "non-empty diff under web/public/{data,media}",
                pass = FALSE, fatal = TRUE, changed = character(0), paths = character(0),
                detail = "    could not resolve a git repository for the working directory",
                summary = "no git repo"))
  }
  rel <- c(.pw_rel_to_repo(WEB_DATA_DIR, repo_root),
           .pw_rel_to_repo(WEB_MEDIA_DIR, repo_root))
  r <- .pw_git(repo_root, c("status", "--porcelain", "--", rel))
  changed <- if (r$ok) r$out[nzchar(r$out)] else character(0)
  if (identical(mode, "offseason") && length(changed) > 0 && exists("WEB_DATA_FILES_OFFSEASON")) {
    off_bases <- basename(WEB_DATA_FILES_OFFSEASON)
    # Match lines where changed file matches any off-season file
    is_off <- vapply(changed, function(line) {
      any(vapply(off_bases, function(b) grepl(b, line, fixed = TRUE), logical(1)))
    }, logical(1))
    changed <- changed[is_off]
  }
  list(id = "C", name = if (identical(mode, "offseason")) "non-empty diff under off-season artifacts" else "non-empty diff under web/public/{data,media}",
       pass = length(changed) > 0, fatal = TRUE, changed = changed, paths = rel,
       detail = if (length(changed)) paste0("    ", changed)
                else sprintf("    CLEAN against HEAD - nothing to publish (repo: %s)", repo_root),
       summary = sprintf("%d pending change(s) under %s", length(changed),
                         paste(rel, collapse = " / ")))
}

# ------------------------------------------------------------------------------
# ASSERTION D - synthetic-fallback and warning scan for the run window.
#
# Matches both the repo's SYNTHETIC_FALLBACK marker and plain [WARN] lines.
# SYNTHETIC_FALLBACK is matched case-sensitively on the marker itself rather
# than on a script field, because the fallback is logged from inside sourced
# function bodies whose recorded script name is not reliably the file name --
# the same reason NFL's exporter scan matches on the message instead.
# ------------------------------------------------------------------------------
.scan_fallback_warnings <- function(log_lines, run_start) {
  idx <- grep("SYNTHETIC_FALLBACK|\\[WARN\\]", log_lines)
  if (!length(idx)) return(character(0))
  hits <- log_lines[idx]
  if (!is.na(run_start)) {
    ts <- .pw_log_timestamp(hits)
    hits <- hits[!is.na(ts) & ts >= run_start]
  }
  as.character(hits)
}

.assert_log_scan <- function(log_lines, run_start, fail_on_warnings, mode = "inseason", allow_degraded = FALSE) {
  warns <- .scan_fallback_warnings(log_lines, run_start)
  synth <- grep("SYNTHETIC_FALLBACK", warns, value = TRUE)
  
  manifest_ok <- TRUE
  manifest_detail <- character(0)
  if (identical(mode, "offseason")) {
    manifest_path <- file.path("cache", "ingestion_manifest.json")
    if (file.exists(manifest_path)) {
      mf <- tryCatch(jsonlite::fromJSON(manifest_path, simplifyVector = FALSE), error = function(e) NULL)
      comp_health <- if (!is.null(mf$composite_health)) mf$composite_health else "UNKNOWN"
      wire_status <- if (!is.null(mf$adapters$league_wire$status)) mf$adapters$league_wire$status else "UNKNOWN"
      
      if (identical(wire_status, "FAILED")) {
        if (allow_degraded) {
          manifest_detail <- c(manifest_detail, "    [WARN] league_wire is FAILED but publication allowed via --allow-degraded (promotion frozen)")
        } else {
          manifest_ok <- FALSE
          manifest_detail <- c(manifest_detail, "    [FAIL] league_wire is FAILED - publication blocked per Blueprint §2")
        }
      } else if (!identical(comp_health, "HEALTHY") && !allow_degraded) {
        manifest_ok <- FALSE
        manifest_detail <- c(manifest_detail, sprintf("    [FAIL] Ingestion manifest composite_health is %s (must be HEALTHY for quiet-week)", comp_health))
      } else {
        manifest_detail <- c(manifest_detail, sprintf("    [OK] Ingestion manifest composite_health: %s (league_wire: %s)", comp_health, wire_status))
      }
    } else {
      manifest_detail <- c(manifest_detail, "    [WARN] cache/ingestion_manifest.json absent")
    }
  }
  
  pass <- !(fail_on_warnings && length(warns) > 0) && manifest_ok
  
  list(id = "D", name = if (identical(mode, "offseason")) "fallback scan & ingestion health gate" else "synthetic-fallback / [WARN] scan of the pipeline log",
       pass = pass,
       fatal = if (identical(mode, "offseason")) TRUE else fail_on_warnings,
       warnings = warns, synthetic = synth,
       detail = c(manifest_detail, if (length(warns)) paste0("    ", warns)
                else "    no SYNTHETIC_FALLBACK or [WARN] lines in the run window"),
       summary = if (identical(mode, "offseason")) {
         sprintf("%d warning(s); health gate %s", length(warns), if (manifest_ok) "HEALTHY" else "FAILED")
       } else {
         sprintf("%d warning(s), %d of them SYNTHETIC_FALLBACK%s",
                 length(warns), length(synth),
                 if (fail_on_warnings) " (fatal)" else " (reported, non-fatal)")
       })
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
# Only the top of each file is read: these payloads reach several MB and
# `generated_at` is written in the first object, so slurping each whole document
# through jsonlite to reach one scalar would slow every scheduled run for
# nothing. The regex is anchored on the key, not on a position.
#
# A trailing "Z" is parsed as UTC and its absence as local time. WNBA's single
# stamped payload writes the Z form, but the NBA port found two payloads in one
# repo disagreeing about it, so the parser handles both rather than assuming the
# convention holds -- on an 08:00 local run, guessing wrong is a four-hour
# error, easily enough to call a stale payload fresh.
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

# Off-season scoping (WNBA#250). In-season F is unchanged: it walks
# WEB_DATA_FILES and an unstamped payload is reported, not failed. Off-season it
# walks every top-level data file by its manifest lifecycle:
#   live          stamp must be at or after run start; NO stamp FAILS, because a
#                 live off-season file is exactly what this run claims to rebuild
#   season_final  not read for a stamp; its bytes are pinned by frozen_sha256 and
#                 assertion L fails on any change
#   archived      not read (static snapshot)
#   (none)        checked as live here, and assertion L fails it outright
.assert_payload_provenance <- function(run_start, mode = "inseason", manifest = NULL,
                                       data_dir = WEB_DATA_DIR, kept = character(0)) {
  if (identical(mode, "offseason")) {
    return(.assert_payload_provenance_offseason(run_start, manifest, data_dir, kept = kept))
  }
  files <- WEB_DATA_FILES
  rows <- character(0)
  stale <- character(0)
  unstamped <- character(0)
  for (f in files) {
    if (basename(f) %in% kept) {
      rows <- c(rows, sprintf("    %-9s %-40s last committed version kept by assertion V", "[KEPT]", basename(f)))
      next
    }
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
              sprintf("    [NO STAMP] %d of %d payload(s) carry no generated_at, so F cannot speak",
                      length(unstamped), length(files)),
              "               for them. This is the weakest provenance coverage of the four",
              "               sports; stamping the rest is the top follow-up from this port.",
              paste0("               ", unstamped))
  }
  list(id = "F", name = "payload provenance (embedded generated_at at or after run start)",
       pass = length(stale) == 0, fatal = TRUE,
       stale = stale, unstamped = unstamped,
       detail = rows,
       summary = paste0(sprintf("%d stamped payload(s) fresh, %d stale, %d carry no stamp",
                                length(files) - length(stale) - length(unstamped) - sum(basename(files) %in% kept),
                                length(stale), length(unstamped)),
                        if (any(basename(files) %in% kept))
                          sprintf(", %d kept by V", sum(basename(files) %in% kept)) else ""))
}

.pw_manifest_entries <- function(manifest) {
  entries <- if (is.null(manifest) || !is.list(manifest$datasets)) list() else manifest$datasets
  names(entries) <- vapply(entries, function(e) as.character(e$file %||% ""), character(1))
  entries
}

.pw_data_files <- function(data_dir) {
  setdiff(sort(list.files(data_dir, pattern = "\\.json$")), "data_manifest.json")
}

.assert_payload_provenance_offseason <- function(run_start, manifest, data_dir, kept = character(0)) {
  entries <- .pw_manifest_entries(manifest)
  files <- .pw_data_files(data_dir)
  rows <- character(0); stale <- character(0); unstamped <- character(0)
  frozen <- character(0); archived <- character(0); checked <- 0L
  for (f in files) {
    if (f %in% kept) {
      rows <- c(rows, sprintf("    %-9s %-40s last committed version kept by assertion V", "[KEPT]", f))
      next
    }
    lc <- entries[[f]]$lifecycle
    if (identical(lc, "season_final")) {
      frozen <- c(frozen, f)
      rows <- c(rows, sprintf("    %-9s %-40s season %s final (bytes pinned by frozen_sha256, see L)",
                              "[FROZEN]", f, as.character(entries[[f]]$season %||% "?")))
      next
    }
    if (identical(lc, "archived")) {
      archived <- c(archived, f)
      rows <- c(rows, sprintf("    %-9s %-40s archived snapshot, not rebuilt", "[ARCHIVED]", f))
      next
    }
    checked <- checked + 1L
    tag <- if (is.null(lc)) " (NO LIFECYCLE - checked as live)" else ""
    g <- .pw_payload_generated_at(file.path(data_dir, f))
    if (is.na(g)) {
      unstamped <- c(unstamped, f)
      rows <- c(rows, sprintf("    %-9s %-40s live file carries no generated_at%s", "[NO STAMP]", f, tag))
      next
    }
    fresh <- !is.na(run_start) && g >= run_start
    if (!fresh) stale <- c(stale, f)
    rows <- c(rows, sprintf("    %-9s %-40s generated_at=%s%s",
                            if (fresh) "[FRESH]" else "[STALE]", f,
                            format(g, "%Y-%m-%d %H:%M:%S %Z"), tag))
  }
  if (length(stale) || length(unstamped)) {
    rows <- c(rows, "    A stale or unstamped LIVE file blocks. If it is a finished season's file that no",
              "    off-season stage rebuilds, freeze it: Rscript tools/freeze_season.R --season <yyyy>")
  }
  list(id = "F", name = "payload provenance (live files: embedded generated_at at or after run start)",
       pass = length(stale) == 0 && length(unstamped) == 0, fatal = TRUE,
       stale = stale, unstamped = unstamped, frozen = frozen, archived = archived,
       detail = rows,
       summary = sprintf("off-season: %d live file(s) checked - %d fresh, %d stale, %d unstamped; %d season_final, %d archived not stamp-checked",
                         checked, checked - length(stale) - length(unstamped), length(stale),
                         length(unstamped), length(frozen), length(archived)))
}

# ------------------------------------------------------------------------------
# ASSERTION G - web dataset contracts.
#
# THE GAP THIS CLOSES, measured 2026-10-26. That morning the gate reported all
# six assertions PASS at 08:01 over payloads the web contract suite REJECTS:
# web/tests/contracts/invariants.test.ts' zero-sum check reads
# sum(proj_wins) = 331.00 against the total_schedule_games = 330 published in
# the same payload set.
#
# A to F ask WHEN a file was written, WHETHER its bytes changed, WHAT the log
# said, WHOSE branch it is on and WHEN the payload says it was generated. Not
# one of them reads the numbers inside and asks whether they agree with each
# other. A fresh, diffed, correctly-stamped payload full of wrong numbers
# passes all six.
#
# The suite that does ask already exists, and as of today it runs in CI - but
# CI runs over the COMMITTED tree, i.e. after a publish, which is too late to
# stop one. Pointing its `contracts` and `components` stages (`--only=contracts,components`)
# at the uncommitted payload is the whole of this assertion. It runs vitest over
# JSON + jsdom component renders against web/public/data/*.json: no browser, no build.
#
# ONLY `contracts,components`. typecheck, lint, build and e2e are claims about
# the code, and the code is not what this gate is deciding about.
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
# Commit / push sequence. ONLY reached when dry_run = FALSE and every fatal
# assertion passed. Commits the published trees and pushes WNBA_analytics --
# nothing more. The deploy belongs to the aggregator's sync-sports.yml.
#
# The pipeline runs for a long time, and commits (dependency PRs, fixes) can land
# on origin/<publish_branch> while it does. A plain `git push` is then rejected
# ("fetch first") and the publish commit stays behind locally, so the checkout
# diverges and the next run's push fails too. So after the commit the push step:
#   1. fetches origin/<branch>;
#   2. rebases the publish commit onto it when origin/<branch> is not already an
#      ancestor of HEAD (publish commits only touch generated data, so a rebase
#      is right; a merge commit is never created);
#   3. pushes; on a rejection it repeats 1-2 once and pushes once more.
# On a rebase conflict or a second rejection it runs `git rebase --abort`, then
# `git reset --mixed origin/<branch>`: the branch is back in step with origin and
# the regenerated files stay in the working tree for the next run. It never
# runs `reset --hard`, `git stash` or `git merge`.
# ------------------------------------------------------------------------------
.pw_rev <- function(repo_root, ref) {
  r <- .pw_git(repo_root, c("rev-parse", "--verify", "--quiet", ref))
  if (r$ok && length(r$out)) r$out[1] else NA_character_
}

.pw_unwind_publish_commit <- function(repo_root, branch, reason, detail = character(0)) {
  abort <- character(0)
  git_dir <- .pw_git(repo_root, c("rev-parse", "--git-dir"))
  in_rebase <- git_dir$ok && length(git_dir$out) && {
    gd <- git_dir$out[1]
    if (!grepl("^([A-Za-z]:)?/", gd)) gd <- file.path(repo_root, gd)
    dir.exists(file.path(gd, "rebase-merge")) || dir.exists(file.path(gd, "rebase-apply"))
  }
  if (isTRUE(in_rebase)) {
    ab <- .pw_git(repo_root, c("rebase", "--abort"))
    abort <- c("git rebase --abort:", ab$out)
    log_info("publish_web: rebase aborted.", script = .PW_LOG_SCRIPT)
  }
  target <- paste0("origin/", branch)
  rs <- .pw_git(repo_root, c("reset", "--mixed", "--quiet", target))
  tip <- .pw_rev(repo_root, "HEAD")
  msg <- if (rs$ok) {
    sprintf(paste0(
      "publish_web: the publish commit was NOT pushed (%s). The checkout is back in step with %s ",
      "(local %s reset to %s; no local commit is left behind). The regenerated files are still in ",
      "the working tree for the next run."),
      reason, target, branch, substr(tip, 1, 12))
  } else {
    sprintf(paste0(
      "publish_web: the publish commit was NOT pushed (%s), and `git reset --mixed %s` also failed, ",
      "so the local publish commit may still be on %s. Reset it by hand before the next run."),
      reason, target, branch)
  }
  log_warn(msg, script = .PW_LOG_SCRIPT)
  stop(paste(c(msg, detail, abort, if (!rs$ok) rs$out), collapse = "\n"), call. = FALSE)
}

# Fetch origin/<branch> and rebase HEAD onto it when needed. Returns invisibly;
# stops via .pw_unwind_publish_commit() on a fetch failure or rebase conflict.
.pw_fetch_and_rebase <- function(repo_root, branch, record) {
  target <- paste0("origin/", branch)
  # Explicit refspec so origin/<branch> is updated even with a narrow fetch config.
  f <- .pw_git(repo_root, c("fetch", "origin",
                            sprintf("+refs/heads/%s:refs/remotes/origin/%s", branch, branch)))
  record(sprintf("git fetch origin %s", branch), f, fatal = FALSE)
  if (!f$ok) .pw_unwind_publish_commit(repo_root, branch, sprintf("git fetch origin %s failed", branch), f$out)
  remote_tip <- .pw_rev(repo_root, target)
  log_info(sprintf("publish_web: fetched %s (remote tip %s).", target, substr(remote_tip, 1, 12)),
           script = .PW_LOG_SCRIPT)
  anc <- .pw_git(repo_root, c("merge-base", "--is-ancestor", target, "HEAD"))
  if (anc$ok) {
    log_info(sprintf("publish_web: %s is already an ancestor of HEAD; no rebase needed.", target),
             script = .PW_LOG_SCRIPT)
    return(invisible(TRUE))
  }
  rb <- .pw_git(repo_root, c("rebase", target))
  record(sprintf("git rebase %s", target), rb, fatal = FALSE)
  if (!rb$ok) {
    .pw_unwind_publish_commit(repo_root, branch,
      sprintf("rebase onto %s (%s) conflicted", target, substr(remote_tip, 1, 12)), rb$out)
  }
  log_info(sprintf("publish_web: rebased the publish commit onto the remote tip %s (%s); HEAD is now %s.",
                   target, remote_tip, .pw_rev(repo_root, "HEAD")), script = .PW_LOG_SCRIPT)
  invisible(TRUE)
}

# Push HEAD after syncing with origin/<branch>; one retry on rejection.
.pw_sync_and_push <- function(repo_root, branch, record) {
  for (attempt in 1:2) {
    .pw_fetch_and_rebase(repo_root, branch, record)
    p <- .pw_git(repo_root, c("push", "origin", "HEAD"))
    record(sprintf("git push origin HEAD (WNBA_analytics, attempt %d)", attempt), p, fatal = FALSE)
    if (p$ok) {
      log_info(sprintf("publish_web: pushed %s to origin/%s.", .pw_rev(repo_root, "HEAD"), branch),
               script = .PW_LOG_SCRIPT)
      return(invisible(TRUE))
    }
    log_warn(sprintf("publish_web: git push attempt %d rejected: %s", attempt,
                     paste(p$out, collapse = " | ")), script = .PW_LOG_SCRIPT)
  }
  .pw_unwind_publish_commit(repo_root, branch, "git push was rejected twice", p$out)
}

.pw_do_publish <- function(repo_root, rel_paths, commit_message, publish_branch = NULL) {
  if (is.null(publish_branch)) publish_branch <- .pw_current_branch(repo_root)
  steps <- list()
  record <- function(label, res, fatal = TRUE) {
    steps[[length(steps) + 1L]] <<- list(label = label, ok = res$ok, out = res$out)
    if (fatal && !res$ok) stop(sprintf("publish_web: step failed: %s\n%s", label,
                                       paste(res$out, collapse = "\n")))
    invisible(TRUE)
  }
  record("git add web/public/{data,media}",
         .pw_git(repo_root, c("add", "--", rel_paths)))
  record("git commit (WNBA_analytics)",
         .pw_git(repo_root, c("commit", "-m", shQuote(commit_message))))
  .pw_sync_and_push(repo_root, publish_branch, record)
  steps
}

# ------------------------------------------------------------------------------
# Deploy observability notification (ported from NFL_analytics#40 / #41).
#
# Posts the publish gate outcome to WNBA_DISCORD_WEBHOOK (with fallback to
# DISCORD_WEBHOOK_URL and DISCORD_WEBHOOK, read via Sys.getenv, never hardcoded):
#   * On success or dry-run pass: season, completed_games, and any fallback /
#     exporter [WARN] lines surfaced during the run window.
#   * On blocked gate: the specific assertion(s) that failed plus any fallback /
#     exporter [WARN] lines.
# ------------------------------------------------------------------------------
# Assertion V restoring a file is not fatal, but the notification still says
# it happened, in the same "**id (name):** summary" form as a fatal failure.
# Empty when V passed or was fatal (a fatal V is listed with the failures).
.pw_kept_text <- function(result) {
  v <- Filter(function(ch) identical(ch$id, "V") && !isTRUE(ch$pass) && !isTRUE(ch$fatal), result$checks)
  if (!length(v)) return("")
  txt <- paste(vapply(v, function(ch) sprintf("**%s (%s):** %s", ch$id, ch$name, ch$summary), character(1)),
               collapse = "\n")
  if (nchar(txt) > 1000) txt <- paste0(substr(txt, 1, 1000), "...")
  txt
}

.pw_notify_discord <- function(result) {
  webhook_url <- Sys.getenv("WNBA_DISCORD_WEBHOOK",
                            Sys.getenv("DISCORD_WEBHOOK_URL",
                                       Sys.getenv("DISCORD_WEBHOOK", "")))
  season_val <- if (!is.null(result$coverage_published)) result$coverage_published$season else result$season
  comp_games <- if (!is.null(result$coverage_computed)) result$coverage_computed$completed_games else NA
  warns <- result$fallback_warnings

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
    list(name = "Season", value = sprintf("`%s`", ifelse(is.na(season_val), "<NA>", season_val)), inline = TRUE),
    list(name = "Completed Games", value = sprintf("`%s`", ifelse(is.na(comp_games), "<NA>", comp_games)), inline = TRUE),
    list(name = "Fatal Gate Failures", value = failed_text, inline = FALSE),
    list(name = "Exporter / Fallback [WARN] Lines", value = paste0("```\n", warn_text, "\n```"), inline = FALSE)
  )
  kept_text <- .pw_kept_text(result)
  if (nzchar(kept_text)) {
    fields <- c(fields, list(list(name = "Kept at the last committed version (non-fatal)",
                                  value = kept_text, inline = FALSE)))
  }

  payload <- list(
    username = "WNBA Quant Terminal",
    embeds = list(
      list(
        title = paste("WNBA Web Publish Gate \u2022", status_label),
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
    log_info(sprintf("publish_web: WNBA_DISCORD_WEBHOOK / DISCORD_WEBHOOK_URL not set; skipping Discord notification (status=%s, season=%s, completed_games=%s, warnings=%d).",
                     status_label, ifelse(is.na(season_val), "NA", season_val), ifelse(is.na(comp_games), "NA", comp_games), length(warns)),
             script = .PW_LOG_SCRIPT)
    return(invisible(FALSE))
  }

  if (!requireNamespace("httr", quietly = TRUE)) {
    log_warn("publish_web: httr not installed; cannot post Discord notification.", script = .PW_LOG_SCRIPT)
    return(invisible(FALSE))
  }

  res <- tryCatch(
    httr::POST(webhook_url, body = payload, encode = "json", httr::timeout(6)),
    error = function(e) list(status_code = 500L, message = conditionMessage(e))
  )
  ok <- !is.null(res$status_code) && res$status_code %in% c(200L, 204L)
  if (ok) {
    log_info("publish_web: posted deploy outcome to WNBA_DISCORD_WEBHOOK.", script = .PW_LOG_SCRIPT, status_code = res$status_code)
  } else {
    log_warn("publish_web: Discord webhook POST did not return 200/204.", script = .PW_LOG_SCRIPT, status_code = res$status_code)
  }
  invisible(ok)
}

# ------------------------------------------------------------------------------
# publish_web() - the explicitly-callable entry point.
#
# Deliberately NOT guarded by a `sys.nframe() == 0`-style top-level-only check:
# that is a documented silent-no-op failure mode originating in THIS repo
# (docs/WNBA_REPLICATION_PLAN.md section 1, cited by all three sibling repos),
# because source()ing from an orchestrator changes frame depth, so the guard
# no-ops while still reporting success. Callers invoke this function
# explicitly; the CLI wrapper at the bottom keys off commandArgs(), not frame
# depth.
# ------------------------------------------------------------------------------

# ------------------------------------------------------------------------------
# Scoped Zero-Betting Guard (Blueprint §7)
# Whitelists mathematical draft lottery terminology while blocking commercial sportsbook
# and wagering terms.
# ------------------------------------------------------------------------------
.assert_zero_betting_guard <- function() {
  web_dir <- file.path("web", "public", "data")
  files_to_scan <- list.files(web_dir, pattern = "\\.json$", full.names = TRUE)
  
  forbidden_commercial <- c(
    "draftkings", "fanduel", "betmgm", "caesars", "pointsbet", "bet365", "sportsbook"
  )
  # Term list per the front-office "Betting-term policy" (aggregator CLAUDE.md, owner
  # 2026-12-04): bet-price forms of odds and actual bet words. Bare "odds", log_odds,
  # favorite(s), upset(s) and juice (a player's name) are allowed and not listed.
  forbidden_wagering <- c(
    "\\bbetting odds\\b", "\\bodds-on\\b",
    "\\b(american|decimal|fractional|market)[_ -]?odds\\b", "\\bimplied[_ -]?probability\\b",
    "\\bwager(s|ed|ing)?\\b", "\\bstake(s|d)?\\b", "\\bmoneylines?\\b", "\\bparlays?\\b",
    "\\bbookmakers?\\b", "\\bvig\\b", "\\bvigorish\\b", "\\bspreads?\\b",
    "\\bover/under\\b", "\\bover_?under\\b", "\\bbets?\\b", "\\bbettors?\\b", "\\bbetting\\b",
    "\\bgambl(e|er|ers|ing)\\b"
  )
  
  # Terms specifically whitelisted for Draft Lottery
  lottery_whitelist <- c(
    "329 chances in 1,000",
    "draft lottery",
    "lottery odds",
    "ping pong ball combinations",
    "ping pong balls",
    "lottery seed",
    "chances in 1,000"
  )
  
  violations <- character(0)
  
  for (f in files_to_scan) {
    txt <- tryCatch(readLines(f, warn = FALSE), error = function(e) character(0))
    raw_str <- paste(txt, collapse = " ")
    
    # Whitelist masking: replace legitimate lottery phrases with safe token
    clean_str <- raw_str
    for (wl in lottery_whitelist) {
      clean_str <- gsub(wl, "[LOTTERY_WHITELISTED]", clean_str, ignore.case = TRUE)
    }
    
    # 1. Commercial domains
    for (fc in forbidden_commercial) {
      if (grepl(fc, clean_str, ignore.case = TRUE)) {
        violations <- c(violations, sprintf("%s contains forbidden commercial domain term '%s'", basename(f), fc))
      }
    }
    # 2. Wagering terminology
    for (fw in forbidden_wagering) {
      if (grepl(fw, clean_str, ignore.case = TRUE)) {
        violations <- c(violations, sprintf("%s contains forbidden wagering term '%s'", basename(f), fw))
      }
    }
  }
  
  pass <- length(violations) == 0
  list(
    id = "Z",
    name = "scoped zero-betting guard (wagering term scanner with lottery whitelist)",
    pass = pass,
    fatal = TRUE,
    detail = if (pass) "    no forbidden wagering or commercial sportsbook terms found" else paste0("    [FAIL] ", violations),
    summary = if (pass) "compliant (lottery terms whitelisted)" else sprintf("%d violation(s) detected", length(violations))
  )
}

# ------------------------------------------------------------------------------
# ASSERTION I - data manifest completeness + schedule-coverage lag gate
# (Refs kailot-harris/front-office#102 and #191).
#
# data_manifest.json must list every top-level web/public/data/*.json (itself
# excluded) with a valid UTC ISO-8601 generated_at. A non-static dataset whose
# through_date trails the latest completed scheduled game by more than
# max_lag_days fails. Off-season (schedule_through_date <= through_date) passes.
# static: true is allowed only with a non-empty static_reason. When the schedule
# date is unknown (cache absent, offline CI) the lag comparison is skipped and
# said so; completeness is still enforced.
# ------------------------------------------------------------------------------
.pw_is_utc_iso <- function(x) {
  is.character(x) && length(x) == 1 && grepl("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$", x, perl = TRUE) &&
    !is.na(as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
}

# Landing digest contract (WNBA#224, front-office#200 spec section 1). Returns a
# character vector of problems (empty = OK).
.pw_landing_digest_problems <- function(path) {
  d <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(d)) return("unparseable")
  p <- character(0)
  req <- c("schema_version", "sport", "generated_at", "slate_date", "season_state",
           "next_milestone", "today", "yesterday", "record", "calibration", "movers")
  miss <- setdiff(req, names(d))
  if (length(miss)) p <- c(p, paste("missing field(s):", paste(miss, collapse = ", ")))
  if (!identical(as.integer(d$schema_version %||% NA), 1L)) p <- c(p, "schema_version != 1")
  if (!.pw_is_utc_iso(d$generated_at)) p <- c(p, "generated_at not UTC ISO-8601")
  if (!is.null(d$season_state) && !d$season_state %in% c("regular", "postseason", "offseason", "preseason"))
    p <- c(p, "invalid season_state")
  for (k in c("season", "last_7")) if (is.null(d$record[[k]]$games)) p <- c(p, sprintf("record$%s incomplete", k))
  if (length(d$calibration) != 5L) p <- c(p, "calibration must have 5 buckets")
  if (!all(c("1", "7", "21") %in% names(d$movers$windows))) p <- c(p, "movers windows 1/7/21 missing")
  ok_ps <- c("available", "no_model", "not_yet_run")
  for (g in c(d$today, d$yesterday)) {
    if (!(g$prediction_status %||% "") %in% ok_ps) { p <- c(p, "bad prediction_status"); break }
  }
  unique(p)
}

# Forecast ledger contract v1 (build_forecast_ledger.R). Returns a character
# vector of problems (empty = OK). The rule that matters most: a "genuine" row's
# forecast_generated_at must be strictly before its game_start.
.pw_forecast_ledger_problems <- function(path) {
  d <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(d)) return("unparseable")
  p <- character(0)
  miss <- setdiff(c("schema_version", "sport", "season", "generated_at", "rows"), names(d))
  if (length(miss)) return(paste("missing field(s):", paste(miss, collapse = ", ")))
  if (!identical(as.integer(d$schema_version %||% NA), 1L)) p <- c(p, "schema_version != 1")
  if (!identical(d$sport, "wnba")) p <- c(p, "sport != wnba")
  if (!.pw_is_utc_iso(d$generated_at)) p <- c(p, "generated_at not UTC ISO-8601")
  req <- c("game_id", "game_date", "game_start", "home_team", "away_team", "kind",
           "forecast_generated_at", "home_win_probability", "baseline_coin_flip",
           "baseline_home_record", "home_won")
  keys <- character(0)
  for (r in d$rows) {
    if (length(setdiff(req, names(r)))) { p <- c(p, "row missing field(s)"); next }
    if (!r$kind %in% c("genuine", "backtest")) p <- c(p, "invalid kind")
    if (!.pw_is_utc_iso(r$game_start) || !.pw_is_utc_iso(r$forecast_generated_at)) {
      p <- c(p, "row time not UTC ISO-8601"); next
    }
    if (identical(r$kind, "genuine") && !(r$forecast_generated_at < r$game_start))
      p <- c(p, sprintf("genuine row %s forecast not before game_start", r$game_id))
    if (r$forecast_generated_at > d$generated_at)
      p <- c(p, sprintf("row %s forecast_generated_at after file generated_at", r$game_id))
    if (!is.character(r$game_id)) p <- c(p, "game_id not a string")
    if (!all(grepl("^[A-Z]{2,4}$", c(r$home_team, r$away_team))) || identical(r$home_team, r$away_team))
      p <- c(p, sprintf("row %s team codes invalid or equal", r$game_id))
    for (k in c("home_win_probability", "baseline_home_record")) {
      v <- r[[k]]
      if (!is.numeric(v) || length(v) != 1 || is.na(v) || v <= 0 || v >= 1)
        p <- c(p, sprintf("%s not strictly inside (0,1)", k))
    }
    if (!identical(as.numeric(r$baseline_coin_flip), 0.5)) p <- c(p, "baseline_coin_flip != 0.5")
    if (!is.null(r$home_won) && !is.logical(r$home_won)) p <- c(p, "home_won not boolean/null")
    keys <- c(keys, paste(r$game_id, r$kind))
  }
  if (anyDuplicated(keys)) p <- c(p, "duplicate (game_id, kind) rows")
  unique(p)
}

#
# Off-season scoping (WNBA#250): with mode = "offseason", completeness (listed,
# valid UTC generated_at) is still enforced for EVERY file, but the stamp/lag
# checks run on live files only. A season_final entry is reported [FROZEN] and
# its bytes are verified against frozen_sha256 by assertion L; an archived entry
# is reported [ARCHIVED]. An entry with no lifecycle is checked as live (and L
# fails it). In-season (the default) this function is unchanged.
# `manifest` lets the caller pass the manifest object to assert against (the
# off-season dry run passes an in-memory preview); NULL reads data_dir's file.
.assert_manifest_and_coverage <- function(data_dir = file.path("web", "public", "data"),
                                          max_lag_days = 3L,
                                          schedule_through_date = NULL,
                                          dry_run = TRUE,
                                          mode = "inseason",
                                          manifest = NULL) {
  mpath <- file.path(data_dir, "data_manifest.json")
  base <- list(id = "I", name = "data manifest completeness + schedule-coverage lag",
               fatal = TRUE)
  offseason <- identical(mode, "offseason")
  if (offseason) base$name <- "data manifest completeness + schedule-coverage lag (lag on live files)"
  if (is.null(manifest) && !file.exists(mpath)) {
    return(c(base, list(pass = FALSE, detail = sprintf("    [MISSING] %s", mpath),
                        summary = "data_manifest.json is absent")))
  }
  m <- if (!is.null(manifest)) manifest else
    tryCatch(jsonlite::fromJSON(mpath, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(m) || !is.list(m$datasets)) {
    return(c(base, list(pass = FALSE, detail = "    [FAIL] data_manifest.json is unparseable or lacks datasets",
                        summary = "manifest unreadable")))
  }
  problems <- character(0)
  if (!.pw_is_utc_iso(m$generated_at)) problems <- c(problems, "manifest generated_at is not UTC ISO-8601")

  sched <- schedule_through_date %||% m$schedule_through_date
  sched_d <- if (is.null(sched) || (length(sched) == 1 && is.na(sched))) as.Date(NA) else
    suppressWarnings(as.Date(as.character(sched)))
  notes <- character(0)
  if (is.na(sched_d)) notes <- "    [NOTE] schedule_through_date unknown (schedule cache absent?) - lag comparison skipped"

  on_disk <- setdiff(sort(list.files(data_dir, pattern = "\\.json$")), "data_manifest.json")
  entries <- m$datasets
  names(entries) <- vapply(entries, function(e) as.character(e$file %||% ""), character(1))
  lines <- character(0)
  for (f in on_disk) {
    e <- entries[[f]]
    if (is.null(e)) {
      lines <- c(lines, sprintf("    [MISSING] %s - not listed in manifest", f))
      problems <- c(problems, sprintf("%s unlisted", f)); next
    }
    if (!.pw_is_utc_iso(e$generated_at)) {
      lines <- c(lines, sprintf("    [MISSING] %s - generated_at absent or not UTC ISO-8601", f))
      problems <- c(problems, sprintf("%s unstamped", f)); next
    }
    if (offseason && identical(e$lifecycle, "season_final")) {
      lines <- c(lines, sprintf("    [FROZEN] %s - season %s final through %s (bytes checked by L)",
                                f, as.character(e$season %||% "?"), as.character(e$final_through_date %||% "?")))
      next
    }
    if (offseason && identical(e$lifecycle, "archived")) {
      lines <- c(lines, sprintf("    [ARCHIVED] %s - generated %s, not rebuilt", f, e$generated_at))
      next
    }
    if (isTRUE(e$static)) {
      if (is.null(e$static_reason) || !nzchar(trimws(as.character(e$static_reason)))) {
        lines <- c(lines, sprintf("    [MISSING] %s - static without static_reason", f))
        problems <- c(problems, sprintf("%s static without reason", f))
      } else {
        lines <- c(lines, sprintf("    [STATIC] %s - generated %s (%s)", f, e$generated_at, e$static_reason))
      }
      next
    }
    for (fld in c("stamp_source", "through_date_source")) {
      if (is.null(e[[fld]]) || !nzchar(as.character(e[[fld]]))) {
        problems <- c(problems, sprintf("%s lacks %s", f, fld))
      }
    }
    if (identical(e$through_date_source, "not_game_dated")) {
      # Undated content is checked on generated_at freshness only (FO#191).
      gen_d <- as.Date(substr(e$generated_at, 1, 10))
      if (is.null(e$coverage_note) || !nzchar(as.character(e$coverage_note))) {
        problems <- c(problems, sprintf("%s not_game_dated without coverage_note", f))
      }
      if (!is.na(sched_d) && as.integer(sched_d - gen_d) > max_lag_days) {
        lines <- c(lines, sprintf("    [LAGGING] %s - undated, generated %s, schedule through %s (lag %d > %d days)",
                                  f, gen_d, sched_d, as.integer(sched_d - gen_d), as.integer(max_lag_days)))
        problems <- c(problems, sprintf("%s undated and generated %d days before schedule", f,
                                        as.integer(sched_d - gen_d)))
      } else {
        lines <- c(lines, sprintf("    [UNDATED] %s - generated %s (%s)", f, gen_d, e$coverage_note %||% ""))
      }
      next
    }
    thr <- suppressWarnings(as.Date(as.character(e$through_date %||% NA)))
    if (is.na(thr)) {
      lines <- c(lines, sprintf("    [MISSING] %s - through_date absent", f))
      problems <- c(problems, sprintf("%s no through_date", f)); next
    }
    if (!is.na(sched_d)) {
      lag <- as.integer(sched_d - thr)
      if (lag > max_lag_days) {
        lines <- c(lines, sprintf("    [LAGGING] %s - through %s, schedule through %s (lag %d > %d days)",
                                  f, thr, sched_d, lag, as.integer(max_lag_days)))
        problems <- c(problems, sprintf("%s lagging %d days", f, lag)); next
      }
      lines <- c(lines, sprintf("    [OK] %s - through %s (lag %d day(s))", f, thr, max(lag, 0L)))
    } else {
      lines <- c(lines, sprintf("    [OK] %s - through %s (lag not evaluated)", f, thr))
    }
  }
  if ("landing_digest.json" %in% on_disk) {
    dp <- .pw_landing_digest_problems(file.path(data_dir, "landing_digest.json"))
    if (length(dp)) {
      lines <- c(lines, sprintf("    [FAIL] landing_digest.json - %s", dp))
      problems <- c(problems, paste("landing_digest.json", dp))
    }
  }
  if ("forecast_ledger.json" %in% on_disk) {
    fp <- .pw_forecast_ledger_problems(file.path(data_dir, "forecast_ledger.json"))
    if (length(fp)) {
      lines <- c(lines, sprintf("    [FAIL] forecast_ledger.json - %s", fp))
      problems <- c(problems, paste("forecast_ledger.json", fp))
    }
  }
  stale_entries <- setdiff(names(entries), on_disk)
  if (length(stale_entries)) {
    lines <- c(lines, sprintf("    [NOTE] manifest lists %s which is not on disk", stale_entries))
  }
  if (isTRUE(dry_run)) cat(paste0(c("  Assertion I coverage:", notes, lines), collapse = "\n"), "\n", sep = "")
  pass <- length(problems) == 0
  c(base, list(pass = pass, coverage = lines, problems = problems,
               detail = c(notes, lines),
               summary = if (pass) sprintf("%d dataset(s) covered", length(on_disk))
                         else sprintf("%d problem(s): %s", length(problems), paste(problems, collapse = "; "))))
}

# ------------------------------------------------------------------------------
# ASSERTION L - data-file lifecycle + frozen-file integrity (WNBA#250). Both modes.
#
#   * every top-level data file must have a manifest entry with a lifecycle in
#     WEB_DATA_LIFECYCLES; no lifecycle FAILS (classify the file in config.R)
#   * the manifest's lifecycle must match what config.R assigns now
#     (`expected`), so a stale manifest cannot carry an old classification
#   * season_final entries must carry season, final_through_date, frozen_sha256
#     and frozen_at, and the file's current content hash (CRLF-normalised, see
#     config.R's wnba_lifecycle_sha256) must equal frozen_sha256; any change
#     to a frozen file FAILS
# ------------------------------------------------------------------------------
.assert_lifecycle <- function(data_dir = WEB_DATA_DIR, manifest = NULL,
                              expected = function(files) wnba_data_lifecycle(files)) {
  base <- list(id = "L", name = "data-file lifecycle + frozen-file integrity", fatal = TRUE)
  if (is.null(manifest)) {
    mpath <- file.path(data_dir, "data_manifest.json")
    manifest <- if (file.exists(mpath))
      tryCatch(jsonlite::fromJSON(mpath, simplifyVector = FALSE), error = function(e) NULL) else NULL
  }
  if (is.null(manifest) || !is.list(manifest$datasets)) {
    return(c(base, list(pass = FALSE, problems = "manifest absent or unreadable",
                        detail = "    [FAIL] no readable data_manifest.json to read lifecycles from",
                        summary = "manifest absent or unreadable")))
  }
  entries <- .pw_manifest_entries(manifest)
  files <- .pw_data_files(data_dir)
  exp <- if (is.function(expected)) expected(files) else list()
  problems <- character(0); lines <- character(0)
  counts <- c(live = 0L, season_final = 0L, archived = 0L)
  for (f in files) {
    e <- entries[[f]]
    lc <- e$lifecycle
    if (is.null(lc) || !nzchar(as.character(lc))) {
      lines <- c(lines, sprintf("    [NO LIFECYCLE] %s - assign one in config.R (WEB_DATA_SEASON_FILES / WEB_DATA_FILES_OFFSEASON / WEB_DATA_ARCHIVED_FILES)", f))
      problems <- c(problems, sprintf("%s has no lifecycle", f)); next
    }
    if (!lc %in% WEB_DATA_LIFECYCLES) {
      lines <- c(lines, sprintf("    [FAIL] %s - unknown lifecycle '%s'", f, lc))
      problems <- c(problems, sprintf("%s unknown lifecycle %s", f, lc)); next
    }
    want <- exp[[f]]$lifecycle
    if (is.function(expected) && !identical(as.character(want %||% "<none>"), as.character(lc))) {
      lines <- c(lines, sprintf("    [FAIL] %s - manifest says %s, config.R assigns %s (stale manifest?)",
                                f, lc, want %||% "<none>"))
      problems <- c(problems, sprintf("%s lifecycle %s != config %s", f, lc, want %||% "<none>")); next
    }
    counts[[lc]] <- counts[[lc]] + 1L
    if (!identical(lc, "season_final")) {
      lines <- c(lines, sprintf("    [%s] %s", toupper(lc), f)); next
    }
    miss <- Filter(function(k) is.null(e[[k]]) || !nzchar(as.character(e[[k]])),
                   c("season", "final_through_date", "frozen_sha256", "frozen_at"))
    if (length(miss)) {
      lines <- c(lines, sprintf("    [FAIL] %s - season_final without %s", f, paste(miss, collapse = ", ")))
      problems <- c(problems, sprintf("%s season_final missing %s", f, paste(miss, collapse = ", "))); next
    }
    want_sha <- exp[[f]]$frozen_sha256
    if (is.function(expected) && !identical(as.character(want_sha %||% ""), as.character(e$frozen_sha256))) {
      lines <- c(lines, sprintf("    [FAIL] %s - manifest frozen_sha256 differs from the lifecycle registry", f))
      problems <- c(problems, sprintf("%s frozen_sha256 disagrees with registry", f)); next
    }
    actual <- wnba_lifecycle_sha256(file.path(data_dir, f))
    if (!identical(actual, as.character(e$frozen_sha256))) {
      lines <- c(lines, sprintf("    [CHANGED] %s - season %s was frozen at %s, content hash now %s (frozen %s)",
                                f, e$season, e$frozen_at, substr(actual, 1, 12), substr(e$frozen_sha256, 1, 12)))
      problems <- c(problems, sprintf("%s changed since frozen", f)); next
    }
    lines <- c(lines, sprintf("    [SEASON_FINAL] %s - season %s, hash matches frozen %s", f, e$season, e$frozen_at))
  }
  pass <- length(problems) == 0
  c(base, list(pass = pass, problems = problems, detail = lines, counts = counts,
               summary = if (pass) sprintf("%d file(s): %d live, %d season_final (hash verified), %d archived",
                                           length(files), counts[["live"]], counts[["season_final"]], counts[["archived"]])
                         else sprintf("%d problem(s): %s", length(problems), paste(problems, collapse = "; "))))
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
#     the rest publishes. WNBA publishes no WPA files yet; the check passes
#     with a warning until it does.
# The rejected files are copied first to fo_contract_rejected/<time>/ under the
# backup root (WNBA_BACKUP_ROOT, default %USERPROFILE%\front-office-backups\wnba,
# the same root tools/backup_accumulated_cache.ps1 uses), outside the checkout
# so the scheduled runs' `git stash -u` never picks them up. The check then
# runs again on the restored files; if they still fail, V is FATAL and nothing
# is published rather than push a file known to be bad. A restored file is
# passed to A and F as "kept", so its older mtime / generated_at stamp does not
# block the rest of the publish.
#
# The scripts are vendored, not fetched: tools/fo-contract-checks/ holds
# byte-for-byte copies at one front-office commit, with sha256s in its
# manifest.json. V refuses to run an edited copy (FATAL), and it is FATAL when
# node is missing: not checking is not the same as passing.
#
# Dry runs never touch the working tree: a failing check is reported as
# "would restore" (non-fatal) and the restored version is not re-checked.
# V runs before the data manifest refresh so the manifest describes the files
# that are actually published. Lettered V (vendored), as in NBA_analytics.
# ------------------------------------------------------------------------------
.PW_FO_CHECKS_DIR <- file.path(PROJECT_DIR, "tools", "fo-contract-checks")

# One entry per aggregator check: the script, the paths it judges (relative to
# the repo root) and the top-level payload names A/F skip once restored.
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

# Rejected copies live in the repo's own logs/ folder (gitignored) and are kept
# 30 days (owner decision 2026-12-11, front-office#357; the same rule in all
# four sports). They used to go under %USERPROFILE%\front-office-backups.
.PW_FO_REJECTED_KEEP_DAYS <- 30L

.pw_fo_quarantine_root <- function(repo_root = getwd()) {
  file.path(repo_root, "logs", "fo_contract_rejected")
}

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
  out <- suppressWarnings(system2(node, c(shQuote(script), "--sport", "wnba", "--repo", shQuote(repo_root)),
                                  stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  list(status = if (is.null(st)) 0L else as.integer(st),
       out = if (is.null(out)) character(0) else as.character(out))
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
    } else if (file.exists(p)) {
      unlink(p, recursive = TRUE)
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
                                       quarantine_root = .pw_fo_quarantine_root(repo_root),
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
  show <- function(lines) {
    lines <- utils::head(lines[nzchar(trimws(lines))], 12)
    if (length(lines)) paste0("      ", lines) else character(0)
  }
  for (ch in .PW_FO_CHECKS) {
    script <- file.path(checks_dir, ch$script)
    first <- .pw_fo_run_check(node, script, repo_root, previous_base)
    if (first$status == 0L) {
      states[ch$key] <- "ok"
      warn <- first$out[grepl("warn:", first$out, fixed = TRUE)]
      detail <- c(detail, sprintf("    [OK]      %s", ch$label), show(warn))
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

# Off-season dry run: the manifest a live run would assert against. A live run
# refreshes data_manifest.json before asserting (.pw_refresh_manifest); a dry
# run must not write, so it builds the same manifest in memory instead.
.pw_preview_manifest <- function() {
  writer <- file.path("tools", "write_data_manifest.R")
  if (!file.exists(writer)) return(NULL)
  env <- new.env()
  old <- Sys.getenv("WNBA_SKIP_MANIFEST_AUTORUN")
  Sys.setenv(WNBA_SKIP_MANIFEST_AUTORUN = "1")
  on.exit(Sys.setenv(WNBA_SKIP_MANIFEST_AUTORUN = old), add = TRUE)
  tryCatch({
    sys.source(writer, envir = env)
    env$build_data_manifest(data_dir = WEB_DATA_DIR, schedule_path = CACHE_WNBA_SCHEDULE)
  }, error = function(e) {
    log_warn(paste("publish_web: manifest preview failed:", conditionMessage(e)), script = .PW_LOG_SCRIPT)
    NULL
  })
}

# Refresh the manifest (live runs only). Missing writer is non-fatal.
.pw_refresh_manifest <- function() {
  writer <- file.path("tools", "write_data_manifest.R")
  if (!file.exists(writer)) return(invisible(FALSE))
  env <- new.env()
  ok <- tryCatch({
    sys.source(writer, envir = env)
    env$write_data_manifest(schedule_path = CACHE_WNBA_SCHEDULE)
    TRUE
  }, error = function(e) {
    log_warn(paste("publish_web: manifest refresh failed:", conditionMessage(e)), script = .PW_LOG_SCRIPT)
    FALSE
  })
  invisible(ok)
}

publish_web <- function(dry_run = TRUE,
                        run_start = NULL,
                        season = CURRENT_SEASON,
                        publish_branch = "main",
                        fail_on_exporter_warnings = FALSE,
                        skip_contracts = FALSE,
                        commit_message = NULL,
                        mode = "inseason",
                        allow_degraded = FALSE) {

  repo_root <- .pw_repo_root()
  log_lines <- if (file.exists(LOG_FILE)) readLines(LOG_FILE, warn = FALSE) else character(0)
  if (is.null(run_start)) run_start <- .pw_detect_run_start(log_lines)
  if (is.null(commit_message)) {
    commit_message <- sprintf("Publish WNBA web artifacts from the %s pipeline run",
                              if (is.na(run_start)) format(Sys.Date()) else format(run_start, "%Y-%m-%d %H:%M"))
  }

  # V first: on a live run it may put the ledger or WPA files back to HEAD, and
  # the manifest refresh and every later assertion must see the restored files.
  # A dry run only reports.
  fo_checks <- .assert_fo_contract_checks(repo_root, restore = !isTRUE(dry_run))
  kept <- fo_checks$kept

  # Refresh data_manifest.json on live runs only; a dry run never mutates it.
  if (!isTRUE(dry_run)) .pw_refresh_manifest()
  # Manifest for F/I/L. Live: the refreshed file on disk. Off-season dry run: an
  # in-memory preview of what the live run would write (WNBA#250). In-season dry
  # run: the file on disk, as before.
  manifest_obj <- if (isTRUE(dry_run) && identical(mode, "offseason")) .pw_preview_manifest() else NULL
  if (is.null(manifest_obj)) {
    mp <- file.path(WEB_DATA_DIR, "data_manifest.json")
    manifest_obj <- if (file.exists(mp))
      tryCatch(jsonlite::fromJSON(mp, simplifyVector = FALSE), error = function(e) NULL) else NULL
    manifest_src <- "data_manifest.json on disk"
  } else {
    manifest_src <- "in-memory preview (dry run; nothing written)"
  }

  checks <- list(
    .assert_mtime_freshness(run_start, mode = mode, kept = kept),
    if (identical(mode, "offseason")) .assert_offseason_coverage() else .assert_schedule_coverage(season),
    .assert_nonempty_diff(repo_root, mode = mode),
    .assert_publish_branch(repo_root, publish_branch),
    .assert_log_scan(log_lines, run_start, fail_on_exporter_warnings, mode = mode, allow_degraded = allow_degraded),
    .assert_payload_provenance(run_start, mode = mode, manifest = manifest_obj, kept = kept),
    .assert_web_contracts(skip_contracts),
    .assert_zero_betting_guard(),
    if (identical(mode, "offseason"))
      .assert_manifest_and_coverage(WEB_DATA_DIR, dry_run = dry_run, mode = mode, manifest = manifest_obj)
    else .assert_manifest_and_coverage(WEB_DATA_DIR, dry_run = dry_run),
    .assert_lifecycle(WEB_DATA_DIR, manifest = manifest_obj),
    fo_checks
  )

  passed  <- vapply(checks, function(ch) isTRUE(ch$pass), logical(1))
  fatal   <- vapply(checks, function(ch) isTRUE(ch$fatal), logical(1))
  blocked <- any(!passed & fatal)

  # ---- report ----------------------------------------------------------------
  cat("\n================================================================\n")
  cat(sprintf("WNBA web publish gate  [%s]\n",
              if (dry_run) "DRY RUN - nothing will be published" else "LIVE PUBLISH"))
  cat("================================================================\n")
  cat(sprintf("  repo root        : %s\n", ifelse(is.na(repo_root), "<not a git repo>", repo_root)))
  cat(sprintf("  publish branch   : %s\n", publish_branch))
  cat(sprintf("  season           : %d\n", as.integer(season)))
  cat(sprintf("  pipeline log     : %s (%d lines)\n", LOG_FILE, length(log_lines)))
  cat(sprintf("  run start        : %s\n",
              ifelse(is.na(run_start), "<undetected>", format(run_start, "%Y-%m-%d %H:%M:%S"))))
  cat(sprintf("  schedule cache   : %s\n", CACHE_WNBA_SCHEDULE))
  cat(sprintf("  data manifest    : %s\n", manifest_src))
  cat("\n-- Assertions --------------------------------------------------\n")
  for (ch in checks) {
    cat(sprintf("  [%s] %s. %s - %s\n",
                if (ch$pass) "PASS" else if (ch$fatal) "FAIL" else "WARN",
                ch$id, ch$name, ch$summary))
    cat(paste0(ch$detail, collapse = "\n"), "\n", sep = "")
  }

  cat("\n-- Would publish -----------------------------------------------\n")
  published_files <- if (identical(mode, "offseason")) {
    if (exists("WEB_DATA_FILES_OFFSEASON")) WEB_DATA_FILES_OFFSEASON else file.path(WEB_DATA_DIR, "offseason_monitor.json")
  } else {
    WEB_DATA_FILES
  }
  cat(sprintf("  %d dataset(s) asserted from %s (mode: %s):\n", length(published_files), WEB_DATA_DIR, mode))
  for (f in published_files) cat(sprintf("    - %s\n", basename(f)))
  media <- if (dir.exists(WEB_MEDIA_DIR)) list.files(WEB_MEDIA_DIR) else character(0)
  cat(sprintf("  %d visual-media file(s) from %s\n", length(media), WEB_MEDIA_DIR))
  cat(sprintf("  commit message   : %s\n", commit_message))
  cat(sprintf("  push sequence    : commit -> push WNBA_analytics %s (deploy belongs to the aggregator's sync-sports.yml)\n",
              publish_branch))

  if (length(fo_checks$restored)) {
    cat(sprintf("  restored to HEAD : %s (assertion V; the rest publishes)\n",
                paste(fo_checks$restored, collapse = ", ")))
    log_warn(sprintf("publish_web: assertion V - %s failed the aggregator's check; restored the last committed version, publishing the rest. %s",
                     paste(fo_checks$restored, collapse = ", "), fo_checks$summary), script = .PW_LOG_SCRIPT)
  }

  cat("\n-- Verdict -----------------------------------------------------\n")
  if (blocked) {
    cat("  BLOCKED - at least one fatal assertion failed. PUBLISHING NOTHING.\n")
    cat("  Yesterday's correct site stays up rather than a half-updated one.\n")
    for (ch in checks[!passed & fatal]) {
      log_warn(sprintf("publish_web: assertion %s FAILED (%s) - publishing nothing. %s",
                       ch$id, ch$name, ch$summary), script = .PW_LOG_SCRIPT)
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
    coverage_computed = checks[[2]]$computed,
    coverage_published = checks[[2]]$published,
    publish_branch_actual = checks[[4]]$branch,
    fallback_warnings = checks[[5]]$warnings,
    synthetic_fallbacks = checks[[5]]$synthetic,
    stale_payloads = checks[[6]]$stale,
    unstamped_payloads = checks[[6]]$unstamped,
    contracts_pass = isTRUE(checks[[7]]$pass),
    pending_changes = checks[[3]]$changed,
    fo_contract_pass = isTRUE(fo_checks$pass),
    fo_contract_restored = fo_checks$restored,
    checks = checks, published = FALSE, steps = list()
  )

  if (blocked || dry_run) {
    if (blocked && !dry_run) .pw_notify_discord(result)
    return(invisible(result))
  }

  result$steps <- .pw_do_publish(repo_root, checks[[3]]$paths, commit_message, publish_branch)
  result$published <- TRUE
  
  # Atomic Baseline Promotion (Blueprint §2 & §7): S_staged -> S_baseline only after commit succeeds
  if (identical(mode, "offseason")) {
    if (isTRUE(allow_degraded)) {
      log_warn("publish_web: --allow-degraded in effect; baseline promotion is FROZEN.", script = .PW_LOG_SCRIPT)
    } else {
      staged_file <- file.path("cache", "league_state_staged.json")
      baseline_file <- file.path("cache", "league_state_baseline.json")
      if (file.exists(staged_file)) {
        file.copy(staged_file, baseline_file, overwrite = TRUE)
        log_info("publish_web: Atomic baseline promotion succeeded (league_state_staged.json -> league_state_baseline.json).", script = .PW_LOG_SCRIPT)

        # The promotion lands AFTER the publish commit, so without this the
        # baseline (and the manifest the ingest step updated) stay modified-but-
        # uncommitted, and the next weekly run's checkout-safety stash would roll
        # the baseline back. Commit + push them as a follow-up commit.
        state_paths <- c(baseline_file, file.path("cache", "ingestion_manifest.json"))
        state_paths <- state_paths[file.exists(file.path(repo_root, state_paths))]
        if (length(state_paths)) {
          add_res <- .pw_git(repo_root, c("add", "--", state_paths))
          dirty <- .pw_git(repo_root, c("diff", "--cached", "--quiet", "--", state_paths))
          if (!add_res$ok) {
            stop("publish_web: failed to stage promoted baseline/manifest:\n", paste(add_res$out, collapse = "\n"))
          }
          if (!dirty$ok) {  # --quiet exits 1 when there ARE staged changes
            c_res <- .pw_git(repo_root, c("commit", "-m", shQuote("Promote WNBA offseason baseline after publish"), "--", state_paths))
            if (!c_res$ok) {
              stop("publish_web: baseline/manifest commit failed; baseline is promoted on disk but NOT committed:\n",
                   paste(c_res$out, collapse = "\n"))
            }
            # Same fetch/rebase/retry push as the publish commit; on failure it
            # resets the branch to origin and leaves the promoted files on disk.
            .pw_sync_and_push(repo_root, publish_branch,
                              function(label, res, fatal = FALSE) invisible(TRUE))
            log_info("publish_web: committed and pushed promoted baseline + ingestion manifest.", script = .PW_LOG_SCRIPT)
          }
        }
      }
    }
  }
  
  log_info(sprintf("publish_web: web artifacts committed and pushed to WNBA_analytics %s. The site changes when the aggregator's sync-sports.yml next pulls; this script does not deploy.",
                   publish_branch), script = .PW_LOG_SCRIPT)
  .pw_notify_discord(result)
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
  mode_opt <- grep("^--mode=", opts, value = TRUE)
  mode_val <- if (length(mode_opt) > 0) sub("^--mode=", "", mode_opt[1]) else "inseason"
  
  known_opts <- c("--publish", "--strict-warnings", "--skip-contracts", "--allow-degraded", "--dry-run")
  opts_without_param <- opts[!grepl("^--mode=", opts)]
  unknown_opts <- setdiff(opts_without_param, known_opts)
  if (length(unknown_opts)) {
    stop(sprintf(
      "publish_web.R: unknown CLI option(s): %s. Valid options: %s, --mode=<inseason|offseason>",
      paste(shQuote(unknown_opts), collapse = ", "),
      paste(known_opts, collapse = ", ")
    ), call. = FALSE)
  }
  res <- publish_web(dry_run = !("--publish" %in% opts),
                     fail_on_exporter_warnings = "--strict-warnings" %in% opts,
                     skip_contracts = "--skip-contracts" %in% opts,
                     mode = mode_val,
                     allow_degraded = "--allow-degraded" %in% opts)
  quit(status = if (isTRUE(res$blocked)) 1L else 0L)
})
