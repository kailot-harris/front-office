# ==============================================================================
# tools/change_board_study_lib.R - shared helpers for the Change board study tools
# (#613 change_board, #620 change_board_stats). Sourcing this file runs nothing.
#
# Needs R/hot_players.R, R/change_board.R and R/change_board_fields.R first.
# - Which study: env CB_RULES_JSON (default: the #613 rules file); outputs are
#   prefixed with the rules' `name`.
# - A rules file naming a stat CB_STAT_DEFS lacks is refused with a message (the
#   #613 rules name pra and stl, which this branch removed).
# - Shared compute lock: every run goes through with_lock() (stat-study v1.3,
#   recipe 6) on the path in env FO_COMPUTE_LOCK; no variable or no lock: stop().
# - Run windows (owner, 2026-12-23; rules Amendment 2): no R runs 17:45-18:45, 01:45-03:00, or from
#   08:30 until the 09:00 pipelines finish; no night starts if a window opens within the margin.
# ==============================================================================

CBS_DEFAULT_RULES <- "docs/research/change_board_rules.json"   # #613; the default the brief asks for
# Owner 2026-12-23 (rules Amendment 2): fixed windows; the morning window runs from 08:30 until
# the 09:00 pipelines finish (cbs_pipelines_done()). Overridden by the rules' amendment_2$run_windows
# or compute$run_windows when present.
CBS_RUN_WINDOWS <- c("17:45-18:45", "01:45-03:00", "08:30-09:00")
CBS_MORNING_FROM <- "08:30"; CBS_MORNING_AFTER <- "09:00"; CBS_MORNING_GIVE_UP <- "11:00"
# Confirmed read-only with `schtasks /query /fo csv` on 2026-12-23: the WNBA daily task is
# "WNBA Analytics Schedule Daily" (there is no "WNBA Analytics Daily Pipeline").
CBS_PIPELINE_TASKS <- c("NBA Analytics Daily Pipeline", "WNBA Analytics Schedule Daily")
CBS_NIGHT_MARGIN_DEFAULT <- 30L
# A pipeline process is one whose command line names either repo's schedule_daily.bat (any form) or
# the aggregator's slot runner run_slot_a.ps1 that the NBA task starts (fail-closed: more matches only
# skip more mornings).
CBS_PIPELINE_PROCESS_RE <- "schedule_daily|run_slot_a"
CBS_BOX_COLS <- c("min", "pts", "reb", "oreb", "dreb", "ast", "fg3m", "blk", "tov", "fgm", "fga", "ftm", "fta",
                  "ts_den", "usg_num", "usg_den")   # every field a view reads; a shuffle moves them together

cbs_rules_path <- function() { p <- Sys.getenv("CB_RULES_JSON"); if (nzchar(p)) p else CBS_DEFAULT_RULES }

# Read a rules file and refuse it if it names a stat the board no longer defines.
cbs_read_rules <- function(path = cbs_rules_path()) {
  if (!file.exists(path)) stop("rules file not found: ", path)
  r <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  if (is.null(r$name) || !nzchar(r$name)) stop("rules file has no name: ", path)
  st <- unique(c(unlist(r$views$stats), unlist(r$amendment_1$stats)))
  bad <- setdiff(st, names(CB_STAT_DEFS))
  if (length(bad)) stop(sprintf(paste0("rules file %s (study %s) names stats R/change_board.R CB_STAT_DEFS does not define: %s. ",
                                       "This branch's board cannot re-run that study; run it from the commit its results name ",
                                       "(audit.source_commit). Defined: %s"),
                                path, r$name, paste(bad, collapse = ", "), paste(names(CB_STAT_DEFS), collapse = ", ")), call. = FALSE)
  r
}

# Candidate minimums from the rules: list stat -> data.frame(attempts, min_den). NULL when none.
# ts_pct: an attempt is FGA + 0.44 FTA and ts_den is twice that (rules minimums.attempts).
CBS_DEN_PER_ATTEMPT <- c(ft_pct = 1, ts_pct = 2)
cbs_candidates <- function(rules) {
  m <- rules$minimums; if (is.null(m)) return(list())
  a <- as.numeric(unlist(m$candidates_attempts))
  out <- list()
  for (s in unlist(m$stats)) {
    if (!s %in% names(CBS_DEN_PER_ATTEMPT)) stop("no attempt unit for a minimum on ", s)
    out[[s]] <- data.frame(attempts = a, min_den = a * CBS_DEN_PER_ATTEMPT[[s]])
  }
  out
}

# The variants of the study: one row per stat x window x candidate (NA = no minimum).
cbs_variants <- function(stats, windows, cand) {
  v <- do.call(rbind, lapply(stats, function(s) do.call(rbind, lapply(windows, function(n) {
    if (is.null(cand[[s]])) data.frame(stat = s, window = n, min_attempts = NA_real_, min_den = NA_real_, stringsAsFactors = FALSE)
    else data.frame(stat = s, window = n, min_attempts = cand[[s]]$attempts, min_den = cand[[s]]$min_den, stringsAsFactors = FALSE)
  }))))
  v$key <- cbs_key(v$stat, v$window, v$min_attempts)
  v
}
cbs_key <- function(stat, window, min_attempts) {
  a <- rep_len(min_attempts, length(stat))
  ifelse(is.na(a), paste(stat, window), paste0(stat, " ", window, " m", a))
}

# ---- shared compute lock (stat-study recipe 6) ----------------------------------------------
cbs_lock_path <- function() {
  p <- Sys.getenv("FO_COMPUTE_LOCK")
  if (!nzchar(p)) stop("FO_COMPUTE_LOCK is not set: every study run must take the shared compute lock (rules compute.lock)", call. = FALSE)
  p
}
# Owner's lock rules (2026-12-23, rules Amendment 3):
#  - Take the lock with a plain, non-recursive dir.create(): it fails if the folder exists, so success
#    means we hold it and failure means someone else does. Never recursive = TRUE, never "create if
#    missing" (that form succeeds on an existing folder and two jobs would both think they hold it).
#  - If it is not acquired: stop with an error (non-zero exit). No retry, no wait, no fallback run.
#  - Remove it only if our own dir.create() made it (and it still carries our tag). Never clear a lock
#    that was already there, even if it looks stale: report it to the owner.
#  - Released by on.exit() on every exit R can run: normal end, stop()/error (including a stop at a
#    no-run window or a skipped morning) and an interrupt (Ctrl-C / Esc). A hard kill (taskkill /f,
#    power loss) cannot run on.exit(): the lock then stays, and the operator reports it, not clears it.
#  - The lock path comes only from env FO_COMPUTE_LOCK; messages name its basename, never the full path.
with_lock <- function(lock, expr, label = "study") {
  tag <- sprintf("%s %s %d %s", label, Sys.getenv("COMPUTERNAME"), Sys.getpid(), format(Sys.time(), "%s"))
  if (!dir.create(lock, showWarnings = FALSE, recursive = FALSE)) {
    held_by <- tryCatch(readLines(file.path(lock, "owner.txt"), warn = FALSE)[1], error = function(e) NA_character_, warning = function(w) NA_character_)
    stop("compute lock '", basename(lock), "' (FO_COMPUTE_LOCK) is held or cannot be created; not starting",
         "\n  held by: ", if (is.na(held_by)) "(no readable owner.txt)" else held_by,
         "\n  Do not remove it, even if it looks stale. Report it to the owner.", call. = FALSE)
  }
  created <- TRUE                                 # our own dir.create() made this folder
  owner <- file.path(lock, "owner.txt")
  # Registered before owner.txt is written, so a failure writing the tag still releases the lock.
  # Released if owner.txt carries our tag, or if it is missing and this process created the folder;
  # a tag that changed is someone else's: reported, never removed.
  on.exit({ cur <- if (file.exists(owner)) readLines(owner, warn = FALSE) else NULL
            if (identical(cur, tag) || (is.null(cur) && created)) unlink(lock, recursive = TRUE)
            else message("compute lock '", basename(lock), "': tag changed; not removed. Report it to the owner.") }, add = TRUE)
  writeLines(tag, owner)
  force(expr)
}

# Owner 2026-12-24: every study script that runs R takes the lock and stops if it cannot. A script
# calls cbs_lock_script(<its own path>, <label>) near its top: outside the lock it re-runs itself
# under with_lock() (FO_COMPUTE_LOCK unset or the lock held -> stop, non-zero, nothing run) and then
# exits with the script's status; inside, it returns and the script carries on. Inside, the script
# ends with cbs_exit(status), never quit(): quit() would skip with_lock()'s release.
cbs_lock_script <- function(script, label) {
  if (isTRUE(getOption("cbs.locked_script"))) return(invisible(FALSE))
  lock <- cbs_lock_path()                                   # stops if FO_COMPUTE_LOCK is unset
  status <- with_lock(lock, label = label, {
    old <- options(cbs.locked_script = TRUE)
    st <- tryCatch({ source(script, local = new.env(parent = globalenv()), print.eval = TRUE, echo = FALSE); 0L },
                   cbs_exit = function(e) e$status, finally = options(old))
    st
  })
  quit(save = "no", status = status)
}
cbs_exit <- function(status = 0L) {
  if (isTRUE(getOption("cbs.locked_script")))
    signalCondition(structure(class = c("cbs_exit", "condition"), list(message = "exit", call = NULL, status = as.integer(status))))
  quit(save = "no", status = status)
}

# ---- run windows ----------------------------------------------------------------------------
# Owner 2026-12-23, rules Amendment 2 (fix round 1):
#  - fixed windows 17:45-18:45 and 01:45-03:00, and a morning window from 08:30;
#  - the morning window ends only when every pipeline task in CBS_PIPELINE_TASKS shows a Last Run
#    Time today at or after 09:00 and none is Running. A task still Running keeps the window shut,
#    whatever the time of day (so the tasks are queried before every night from 08:30 to midnight);
#  - Amendment 3 (owner, the 11:00 rule no longer fails open): if at 11:00 or later the tasks are
#    still unconfirmed (query failed, task missing, no run today, or a date that cannot be parsed),
#    cbs_pipeline_process() looks for a running pipeline process. None found: go on with a logged
#    warning. One found, or cannot tell: skip this morning - the run stops (error, non-zero exit,
#    lock released by with_lock()), a report line says why, and nothing waits or retries;
#  - a night does not start if a window opens within the margin (env CBS_NIGHT_MARGIN_MIN, minutes,
#    default 30; part B sets it from the measured night time).
cbs_windows <- function(rules) {
  w <- unlist(rules$amendment_2$run_windows); if (length(w)) return(w)
  w <- unlist(rules$compute$run_windows); if (length(w)) w else CBS_RUN_WINDOWS
}
# TRUE when clock time `now` ("HH:MM" or POSIXct) is inside any "HH:MM-HH:MM" window (end exclusive).
cbs_in_window <- function(now = Sys.time(), windows = CBS_RUN_WINDOWS) {
  hm <- if (inherits(now, "POSIXt")) format(now, "%H:%M") else now
  mins <- function(x) { p <- as.integer(strsplit(x, ":", fixed = TRUE)[[1]]); p[1] * 60L + p[2] }
  t <- mins(hm)
  any(vapply(windows, function(w) { ab <- strsplit(w, "-", fixed = TRUE)[[1]]; a <- mins(ab[1]); b <- mins(ab[2])
    if (a <= b) t >= a && t < b else t >= a || t < b }, logical(1)))
}
cbs_margin_min <- function() {
  v <- Sys.getenv("CBS_NIGHT_MARGIN_MIN"); if (!nzchar(v)) return(CBS_NIGHT_MARGIN_DEFAULT)
  m <- suppressWarnings(as.integer(v))
  if (is.na(m) || m < 0L || as.character(m) != trimws(v)) stop("CBS_NIGHT_MARGIN_MIN must be a whole number of minutes >= 0, got ", v, call. = FALSE)
  m
}
# The run-safety schedule: fixed windows, the margin and the morning pipeline rule. Built once on the
# main process (the margin is read here) and handed to the workers as a value.
cbs_schedule <- function(rules) {
  mo <- rules$amendment_2$morning
  list(windows = cbs_windows(rules), margin_min = cbs_margin_min(),
       report = file.path("cache", paste0(rules$name, "_run_safety.log")),   # gitignored; skipped mornings and warnings
       morning = list(from = if (is.null(mo$from)) CBS_MORNING_FROM else mo$from,
                      after = if (is.null(mo$after)) CBS_MORNING_AFTER else mo$after,
                      give_up = if (is.null(mo$give_up)) CBS_MORNING_GIVE_UP else mo$give_up,
                      tasks = if (is.null(mo$tasks)) CBS_PIPELINE_TASKS else unlist(mo$tasks)))
}
# One scheduled task's Status and Last Run Time (read-only `schtasks /query`); NULL if the query
# fails or the task is missing. Tests stub this.
cbs_query_task <- function(name) {
  out <- tryCatch(suppressWarnings(system2("schtasks", c("/query", "/tn", shQuote(name, type = "cmd"), "/v", "/fo", "csv"),
                                           stdout = TRUE, stderr = TRUE)), error = function(e) NULL)
  if (is.null(out) || !is.null(attr(out, "status"))) return(NULL)
  x <- tryCatch(utils::read.csv(text = out, check.names = FALSE, stringsAsFactors = FALSE), error = function(e) NULL)
  if (is.null(x) || !nrow(x) || !all(c("Status", "Last Run Time") %in% names(x))) return(NULL)
  x <- x[x$Status != "Status", , drop = FALSE]            # schtasks repeats the header per trigger
  list(status = x$Status[1], last_run = as.POSIXct(x$`Last Run Time`[1], format = "%m/%d/%Y %I:%M:%S %p"))
}
# Is a pipeline process running? TRUE (found), FALSE (none), NA (cannot tell: the query failed or
# returned nothing parseable). Read-only Win32_Process query; the pattern is split so the query's own
# command line never matches it. Tests stub this.
cbs_pipeline_process <- function(pattern = CBS_PIPELINE_PROCESS_RE) {
  # The pattern travels in an env var and the script as -EncodedCommand, so no command line of the
  # query itself (powershell or a cmd wrapper) contains the pattern and matches it.
  old <- Sys.getenv("CBS_PROC_RE", unset = NA); Sys.setenv(CBS_PROC_RE = pattern)
  on.exit(if (is.na(old)) Sys.unsetenv("CBS_PROC_RE") else Sys.setenv(CBS_PROC_RE = old), add = TRUE)
  ps <- "$ProgressPreference = 'SilentlyContinue'; $ErrorActionPreference = 'Stop'; @(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match $env:CBS_PROC_RE }).Count"
  enc <- jsonlite::base64_enc(iconv(ps, "UTF-8", "UTF-16LE", toRaw = TRUE)[[1]])
  out <- tryCatch(suppressWarnings(system2("powershell.exe", c("-NoProfile", "-NonInteractive", "-EncodedCommand", enc),
                                           stdout = TRUE, stderr = FALSE)), error = function(e) NULL)
  if (is.null(out) || !is.null(attr(out, "status"))) return(NA)
  out <- trimws(out[nzchar(trimws(out))])
  if (length(out) != 1L || !grepl("^[0-9]+$", out)) return(NA)
  as.integer(out) > 0L
}
# Has the morning window ended? list(done, warn, skip): done = the pipelines have run today and
# finished (or, after give_up, no pipeline process is running: warn says so); skip = after give_up a
# pipeline process is running or that cannot be told - this morning's run must stop.
cbs_pipelines_done <- function(now, morning, query = cbs_query_task, process = cbs_pipeline_process) {
  after <- as.POSIXct(paste(format(now, "%Y-%m-%d"), morning$after), format = "%Y-%m-%d %H:%M")
  q <- lapply(stats::setNames(morning$tasks, morning$tasks), query)
  running <- vapply(q, function(t) !is.null(t) && identical(t$status, "Running"), logical(1))
  ran <- vapply(q, function(t) !is.null(t) && !is.na(t$last_run) && t$last_run >= after, logical(1))
  if (any(running)) return(list(done = FALSE, why = paste("still running:", paste(names(q)[running], collapse = ", "))))
  if (all(ran)) return(list(done = TRUE))
  why <- paste(vapply(names(q), function(k) if (is.null(q[[k]])) paste(k, "(query failed or task missing)") else if (!ran[[k]]) paste(k, "(no run today at or after", morning$after, ")") else "", ""), collapse = " ")
  if (format(now, "%H:%M") >= morning$give_up) {
    pr <- process()
    head <- paste0("morning window: pipelines not confirmed finished at ", format(now, "%H:%M"), " (", trimws(why), ")")
    if (isFALSE(pr)) return(list(done = TRUE, warn = paste0(head, "; no pipeline process is running, going on")))
    return(list(done = FALSE, skip = paste0(head, if (isTRUE(pr)) "; a pipeline process is running" else "; cannot tell whether a pipeline process is running",
                                            ": skipping this morning, run stopped")))
  }
  list(done = FALSE, why = trimws(why))
}
# May a night start at `now`? list(why, warn): why = NULL when it may, else the reason; warn = a
# give-up warning to log when going on unconfirmed.
cbs_blocked <- function(sched, now = Sys.time(), query = cbs_query_task, process = cbs_pipeline_process) {
  if (is.character(sched)) sched <- list(windows = sched, margin_min = 0L, morning = NULL)   # a bare window list
  ahead <- now + 60 * (0:sched$margin_min)
  if (any(vapply(ahead, function(t) cbs_in_window(t, sched$windows), logical(1))))
    return(list(why = sprintf("inside a no-run window or one opens within %d minutes (%s)", sched$margin_min, paste(sched$windows, collapse = ", "))))
  mo <- sched$morning
  if (is.null(mo)) return(list())
  hm <- format(now, "%H:%M"); hm_end <- format(ahead[length(ahead)], "%H:%M")
  if (hm < mo$from && hm_end >= mo$from) return(list(why = sprintf("the morning window opens at %s within %d minutes", mo$from, sched$margin_min)))
  if (hm < mo$from) return(list())
  pd <- cbs_pipelines_done(now, mo, query, process)
  if (!is.null(pd$skip)) return(list(skip = pd$skip))
  if (!pd$done) return(list(why = sprintf("morning window (from %s until the pipelines finish): %s", mo$from, pd$why)))
  list(warn = pd$warn)
}
cbs_warn_log <- function(msg, log = NULL, report = NULL) {
  message("WARNING: ", msg)
  if (!is.null(report)) { dir.create(dirname(report), showWarnings = FALSE, recursive = TRUE)
    cat(format(Sys.time(), "%Y-%m-%d %H:%M:%S"), "WARNING", msg, "\n", file = report, append = TRUE) }
  if (!is.null(log)) cat(format(Sys.time(), "%H:%M:%S"), "WARNING", msg, "\n", file = log, append = TRUE)
}
# Skipped morning: one report line (stderr, the run's log, the schedule's report file), then stop().
# The stop unwinds to with_lock(), which releases the lock; Rscript exits non-zero. No wait, no retry.
cbs_skip_morning <- function(msg, log = NULL, report = NULL) {
  cbs_warn_log(msg, log)
  if (!is.null(report)) { dir.create(dirname(report), showWarnings = FALSE, recursive = TRUE)
    cat(format(Sys.time(), "%Y-%m-%d %H:%M:%S"), "SKIPPED", msg, "\n", file = report, append = TRUE) }
  stop(msg, call. = FALSE)
}
cbs_refuse_in_window <- function(sched, now = Sys.time(), query = cbs_query_task, log = NULL, process = cbs_pipeline_process) {
  b <- cbs_blocked(sched, now, query, process)
  if (!is.null(b$skip)) cbs_skip_morning(b$skip, log, sched$report)
  if (!is.null(b$why)) stop(b$why, ": not starting", call. = FALSE)
  if (!is.null(b$warn)) cbs_warn_log(b$warn, log, sched$report)
  invisible(TRUE)
}
# Before each night: wait while blocked (results do not depend on timing).
cbs_wait_windows <- function(sched, log = NULL, query = cbs_query_task, sleep = Sys.sleep, now = Sys.time, process = cbs_pipeline_process) {
  repeat {
    b <- cbs_blocked(sched, now(), query, process)
    if (!is.null(b$skip)) cbs_skip_morning(b$skip, log, sched$report)
    if (is.null(b$why)) { if (!is.null(b$warn)) cbs_warn_log(b$warn, log, sched$report); return(invisible(TRUE)) }
    if (!is.null(log)) cat(format(now(), "%H:%M:%S"), "waiting:", b$why, "\n", file = log, append = TRUE)
    sleep(60)
  }
}

# ---- data -----------------------------------------------------------------------------------
# Warnings about short team-games (usage NA) are counted, not printed; any other warning stays.
cbs_box_fields_quiet <- function(raw, d) {
  short <- 0L
  out <- withCallingHandlers(cb_box_fields(raw, d), warning = function(w) {
    m <- conditionMessage(w)
    if (grepl("team minutes under", m, fixed = TRUE)) { short <<- as.integer(sub(".* for ([0-9]+) team-games.*", "\\1", m)); invokeRestart("muffleWarning") }
  })
  attr(out, "short_team_games") <- short
  out
}
# Box files listed in the rules: md5-checked, nine seasons only (2026-27 dropped unread), cleaned.
cbs_load_seasons <- function(rules, seasons) {
  box <- Sys.getenv(rules$data_dir_env)
  files <- vapply(rules$data_files, `[[`, "", "file"); md5 <- vapply(rules$data_files, `[[`, "", "md5")
  p <- file.path(box, files)
  if (!all(file.exists(p))) stop("missing box scores: ", paste(files[!file.exists(p)], collapse = ", "))
  got <- unname(tools::md5sum(p))
  if (!identical(got, unname(md5))) stop("a box-score file differs from the rules' copy: ", paste(files[got != md5], collapse = ", "))
  out <- list(); qual <- list()
  for (f in p) {
    raw <- as.data.frame(readRDS(f))
    raw <- raw[raw$season %in% seasons, , drop = FALSE]        # 2026-27 and anything else dropped unread
    for (s in sort(unique(raw$season))) {
      r <- raw[raw$season == s, , drop = FALSE]
      pass <- r$season_type %in% 2L & r$team_abbreviation %in% HP_NBA_TEAMS & r$opponent_team_abbreviation %in% HP_NBA_TEAMS &
        !(r$did_not_play %in% TRUE) & !is.na(r$minutes) & r$minutes > 0
      d <- cbs_box_fields_quiet(r, hp_clean_box(r))
      new <- c("fgm", "fga", "ftm", "fta", "oreb", "dreb", "tov")
      qual[[as.character(s)]] <- list(season = s, raw_rows = nrow(r), regular_season_rows = sum(r$season_type %in% 2L),
        played_rows = sum(pass), exact_copies_dropped = sum(pass) - nrow(d), rows_kept = nrow(d),
        players = length(unique(d$id)), games = length(unique(d$game_id)),
        first_date = as.character(min(d$date)), last_date = as.character(max(d$date)),
        player_dates_twice = sum(duplicated(d[c("id", "date")])), max_minutes = max(d$min),
        negative_stats = sum(d[c("pts", "reb", "ast", "fg3m", "stl", "blk")] < 0), negative_new_fields = sum(d[new] < 0),
        points_below_threes = sum(d$pts < 3 * d$fg3m), unnamed_rows = sum(is.na(d$name) | !nzchar(d$name)),
        ftm_above_fta = sum(d$ftm > d$fta), fgm_above_fga = sum(d$fgm > d$fga), fg3m_above_fgm = sum(d$fg3m > d$fgm),
        short_team_games = attr(d, "short_team_games"), usage_na_rows = sum(is.na(d$usg_den)))
      attr(d, "short_team_games") <- NULL
      out[[as.character(s)]] <- d
    }
  }
  if (!setequal(names(out), as.character(seasons))) stop("seasons missing from the box files")
  list(seasons = out[as.character(seasons)], quality = unname(qual[as.character(seasons)]))
}

# Made-up seasons for the smoke run, raw-shaped and cleaned by the real loader path
# (hp_clean_box + cb_box_fields). 10 teams x 8 players, 240 team minutes a game; in
# real order 15% of players change in points from 15 games before the end.
# size "small" (default rehearsal: 10 teams x 8 players, 75 games, 3 seasons) or "full" (timing run at
# about a real season's scale: 30 teams x 14 players, 82 games, 2 seasons). Made-up players only.
cbs_synth_size <- function() {
  z <- Sys.getenv("CB_SYNTH_SIZE", "small"); if (!z %in% c("small", "full")) stop("CB_SYNTH_SIZE must be small or full, got ", z, call. = FALSE)
  z
}
cbs_synth_seasons <- function(seed, seasons = NULL, size = cbs_synth_size()) {
  full <- identical(size, "full")
  if (is.null(seasons)) seasons <- if (full) c(2101L, 2102L) else c(2101L, 2102L, 2103L)
  n_teams <- if (full) 30L else 10L; n_players <- if (full) 14L else 8L; n_games <- if (full) 82L else 75L
  set.seed(seed)
  teams <- HP_NBA_TEAMS[seq_len(n_teams)]
  mk <- function(s) {
    D0 <- as.Date(sprintf("%d-10-20", s - 1L)); rows <- list()
    for (t in seq_along(teams)) {
      dates <- sort(sample(D0 + 0:170, n_games)); opp <- teams[(t %% n_teams) + 1L]
      share <- stats::runif(n_players, 0.6, 1.4)
      for (j in seq_len(n_players)) {
        g <- length(dates); jump <- if (stats::runif(1) < 0.15) c(rep(1, g - 15L), rep(1.6, 15L)) else rep(1, g)
        m <- pmax(1, 240 * share[j] / sum(share) + stats::rnorm(g, 0, 3))
        dnp <- stats::runif(g) < 0.1
        fga <- stats::rpois(g, 0.4 * m); fgm <- stats::rbinom(g, fga, 0.47); fg3m <- stats::rbinom(g, fgm, 0.3)
        fta <- stats::rpois(g, 0.12 * m); ftm <- stats::rbinom(g, fta, stats::runif(1, 0.6, 0.9))
        pts <- round((2 * fgm + fg3m + ftm) * jump); oreb <- stats::rpois(g, 0.05 * m); dreb <- stats::rpois(g, 0.15 * m)
        rows[[length(rows) + 1L]] <- data.frame(game_id = paste0(s, "-", t, "-", dates), season = s, season_type = 2L, game_date = as.character(dates),
          athlete_id = sprintf("%d%02d", t, j), athlete_display_name = sprintf("Made-up %d-%d", t, j), team_abbreviation = teams[t],
          opponent_team_abbreviation = opp, athlete_position_abbreviation = "G", minutes = round(m), did_not_play = dnp,
          points = pts, rebounds = oreb + dreb, assists = stats::rpois(g, 0.1 * m), steals = stats::rpois(g, 0.03 * m),
          blocks = stats::rpois(g, 0.02 * m), three_point_field_goals_made = fg3m, field_goals_made = fgm, field_goals_attempted = fga,
          free_throws_made = ftm, free_throws_attempted = fta, offensive_rebounds = oreb, defensive_rebounds = dreb,
          turnovers = stats::rpois(g, 0.06 * m), stringsAsFactors = FALSE)
      }
    }
    raw <- do.call(rbind, rows)
    d <- cbs_box_fields_quiet(raw, hp_clean_box(raw)); attr(d, "short_team_games") <- NULL
    d[order(d$id, d$date, d$game_id), , drop = FALSE]
  }
  list(seasons = stats::setNames(lapply(seasons, mk), seasons), quality = list())
}

# ---- nights, shuffles, seeds ----------------------------------------------------------------
cbs_season_nights <- function(d, step) {
  g <- unique(d[c("game_id", "date")]); per <- table(g$date)
  first <- as.Date(names(per)[which(cumsum(as.integer(per)) >= HP_MIN_LEAGUE_GAMES)[1L]])
  seq(first, max(d$date), by = step)
}
cbs_night_seed <- function(seed, nt) seed + as.integer(as.Date(nt) - as.Date("2000-01-01"))
cbs_season_seed <- function(seed, season, k) seed + 1000L * (as.integer(season) - 2000L) + as.integer(k)

# run 1: single games shuffled; run 2: runs of 3 games shuffled. Dates, ids, teams stay put;
# minutes and every box field a view reads move together.
cbs_shuffle_season <- function(d, run, season, seed, cols = intersect(CBS_BOX_COLS, names(d))) {
  set.seed(cbs_season_seed(seed, season, run))
  d <- d[order(d$id, d$date, d$game_id), , drop = FALSE]; rownames(d) <- NULL
  X <- as.matrix(d[cols])
  for (ix in split(seq_len(nrow(d)), d$id)) {
    k <- length(ix)
    perm <- if (run == 1L) sample.int(k) else {
      runs <- split(seq_len(k), ceiling(seq_len(k) / 3)); unlist(runs[sample.int(length(runs))], use.names = FALSE) }
    X[ix, ] <- X[ix[perm], , drop = FALSE]
  }
  d[cols] <- as.data.frame(X)
  d
}

# Fixed denominator (rules secondary fixed_denominator; #613 Amendment 1 for per-minute stats):
# real games, dates and denominators in real order; each numerator shared out over the player's
# games in proportion to the denominator, so the player's level never changes. ft_pct: one binomial
# draw per game at the player's season rate (makes never exceed attempts). usg: fga, fta and tov
# each shared out by usg_den, usg_num rebuilt. Games with an NA value keep it and are left out.
# One draw per player-season per stat, players in id order, stats in `stats` order, seed set once.
# Returns a list stat -> a copy of d (ordered by id, date, game) with that stat's numerator replaced.
cbs_share <- function(total, w) {
  if (abs(total - round(total)) > 1e-9) stop("cbs_share(): a numerator total is not a whole count")
  if (sum(w) <= 0) return(numeric(length(w)))
  as.vector(stats::rmultinom(1L, round(total), prob = w / sum(w)))
}
cbs_fixed_den <- function(d, season, seed, stats) {
  set.seed(cbs_season_seed(seed, season, 5L))
  d <- d[order(d$id, d$date, d$game_id), , drop = FALSE]; rownames(d) <- NULL
  num <- lapply(stats::setNames(stats, stats), function(s) d[[CB_STAT_DEFS[[s]]$num]])
  for (ix in split(seq_len(nrow(d)), d$id)) {          # ids in sorted order
    for (s in stats) {
      def <- CB_STAT_DEFS[[s]]; den <- d[[def$den]][ix]
      ok <- !is.na(den) & !is.na(d[[def$num]][ix]); j <- ix[ok]; w <- den[ok]
      if (!length(j)) next
      if (s == "ft_pct") {
        a <- d$fta[j]; rate <- if (sum(a) > 0) sum(d$ftm[j]) / sum(a) else 0
        num[[s]][j] <- stats::rbinom(length(j), a, rate)
      } else if (s == "usg") {
        part <- lapply(c(fga = "fga", fta = "fta", tov = "tov"), function(k) cbs_share(sum(d[[k]][j]), w))
        num[[s]][j] <- part$fga + 0.44 * part$fta + part$tov
      } else num[[s]][j] <- cbs_share(sum(d[[def$num]][j]), w)
    }
  }
  lapply(stats::setNames(stats, stats), function(s) { x <- d; x[[CB_STAT_DEFS[[s]]$num]] <- num[[s]]; x })
}

# Recent and earlier denominator sums of the rows cb_test_view() returned (same usable games).
cbs_view_dens <- function(d, stat, n, through, ids) {
  den <- CB_STAT_DEFS[[stat]]$den
  past <- cb_usable(d, stat, through); past <- past[past$id %in% ids, , drop = FALSE]
  sp <- split(past[[den]], past$id)
  r <- vapply(ids, function(i) { x <- sp[[i]]; k <- length(x); c(sum(x[(k - n + 1L):k]), sum(x[seq_len(k - n)])) }, numeric(2))
  list(recent = unname(r[1, ]), earlier = unname(r[2, ]))
}

# One stat x window on one night, at every candidate minimum: tested once at the smallest
# candidate (or with no minimum), larger candidates keep the rows whose recent and earlier
# denominators both reach them, BH redone (rules minimums.computation). Returns a list
# key -> rows (cb_test_view columns + min_attempts, den_recent, den_earlier, listed).
cbs_test_variants <- function(d, stat, n, through, seed, vrow, bh = CB_BH_Q) {
  v0 <- cb_test_view(d, stat, n, through, seed, min_den = min(vrow$min_den))
  dens <- cbs_view_dens(d, stat, n, through, v0$id)
  v0$den_recent <- dens$recent; v0$den_earlier <- dens$earlier
  out <- list()
  for (i in seq_len(nrow(vrow))) {
    md <- vrow$min_den[i]
    v <- if (is.na(md)) v0 else v0[v0$den_recent >= md & v0$den_earlier >= md, , drop = FALSE]
    v$listed <- if (nrow(v)) stats::p.adjust(v$p, "BH") <= bh else logical()
    v$min_attempts <- rep(vrow$min_attempts[i], nrow(v)); rownames(v) <- NULL
    out[[vrow$key[i]]] <- v
  }
  out
}

# ---- intervals ------------------------------------------------------------------------------
# Block bootstrap of a mean over nights: resample blocks; mean = sum(listed) / nights over the
# drawn blocks. Returns the quantiles at `probs` of the bootstrap means. `draws` (resamples x blocks
# matrix of block indices) may be passed so that several figures share one set of draws.
cbs_boot_mean <- function(x, block, probs, resamples, draws = NULL) {
  s <- tapply(x, block, sum); k <- tapply(x, block, length)
  B <- length(s)
  if (is.null(draws)) draws <- matrix(sample.int(B, resamples * B, replace = TRUE), resamples, B)
  m <- rowSums(matrix(s[draws], nrow(draws))) / rowSums(matrix(k[draws], nrow(draws)))
  list(q = unname(stats::quantile(m, probs, type = 7)), blocks = B)
}
