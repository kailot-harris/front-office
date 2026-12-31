# ==============================================================================
# export_live_qb_rosters.R  (NFL_analytics#282, live QB-change detection)
#
# Writes web/public/data/live_qb_rosters.json (WEB_JSON_LIVE_QB_ROSTERS) on every pipeline
# run (Stage 14.0c), the input the browser's web/lib/live/qbChange.ts needs:
#   * teams: for each of the 32 nflverse teams, its quarterbacks (gsis_id, name, play-text
#     short name, the short names ESPN play text may use) and the pre-game `starter`, which is
#     the starter the team-ratings engine assumes: the most recent depth-chart snapshot's
#     pos_rank 1 QB. team_ratings_engine.R's get_live_qb_backup_flags() reads the same rows but,
#     unlike this file, ignores old charts and a first QB without an id (#490).
#   * qb_change: margin_shift_pts, min_consecutive_passes and the back-test summary, copied
#     from LIVE_QB_CHANGE_FIT_FILE, which tools/live_qb_change/backtest_qb_change.R writes.
#   * status: "shipped" only if that back-test's gate passed and its rule matches config.R
#     (LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES); otherwise "not_shipped" and the browser must
#     not apply the shift.
#
# Quarterbacks: CACHE_ROSTERS rows for CURRENT_SEASON at position QB, on the team, whose status
# is not in LIVE_QB_CHANGE_EXCLUDED_ROSTER_STATUSES. The starter is always included. Team keys
# are nflverse abbreviations (LA, not LAR); the ESPN side maps through nfl_team_crosswalk.json.
#
# Any missing input stop()s before writing, so the stage fails and the stale file is flagged.
# Sourcing defines functions only; run_full_pipeline.R calls run_export_live_qb_rosters().
# ==============================================================================

if (!exists("LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES") || !exists("WEB_JSON_LIVE_QB_ROSTERS")) source("config.R")
if (!exists("depth_chart_problem")) source(file.path("tools", "qb_injury_features.R"))
if (!exists("qbc_short_name")) source(file.path("tools", "live_qb_change", "qb_change_rule.R"))

.lqr_iso_now <- function(now = Sys.time()) format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

.lqr_git_commit <- function() {
  out <- tryCatch(suppressWarnings(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)),
                  error = function(e) character(0))
  if (length(out) == 1 && grepl("^[0-9a-f]{40}$", out)) out else NA_character_
}

# Current starter per team: the latest `dt`
# snapshot's pos_abb == "QB" & pos_rank == 1 row. depth: nflreadr::load_depth_charts(CURRENT_SEASON).
lqr_current_starters <- function(depth) {
  problem <- depth_chart_problem(depth)
  if (!is.null(problem)) stop("the depth chart cannot be used: ", problem)
  d <- depth[depth$pos_abb %in% "QB" & depth$pos_rank %in% 1 & !is.na(depth$gsis_id), , drop = FALSE]
  d <- d[order(d$team, d$dt, decreasing = c(FALSE, TRUE), method = "radix"), , drop = FALSE]
  d <- d[!duplicated(d$team), , drop = FALSE]
  setNames(as.character(d$gsis_id), d$team)
}

# Active week of the season: the first week with an unplayed game, else the last week.
lqr_active_week <- function(sch, season) {
  s <- sch[sch$season == season, , drop = FALSE]
  if (!nrow(s)) stop("no ", season, " games in the schedule")
  open <- s$week[is.na(s$home_score) | is.na(s$away_score)]
  as.integer(if (length(open)) min(open) else max(s$week))
}

# Copy the back-test summary; status is "shipped" only if the gate passed with today's rule.
lqr_qb_change_block <- function(fit) {
  if (is.null(fit)) {
    return(list(status = "not_shipped",
                qb_change = list(margin_shift_pts = 0, min_consecutive_passes = LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES,
                                 backtest = list(passed = FALSE, note = "no back-test fit file"))))
  }
  b <- fit$backtest
  same_rule <- identical(as.integer(fit$min_consecutive_passes), as.integer(LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES))
  shipped <- isTRUE(b$passed) && identical(fit$status, "shipped") && same_rule
  list(status = if (shipped) "shipped" else "not_shipped",
       qb_change = list(
         margin_shift_pts = as.numeric(fit$margin_shift_pts),
         min_consecutive_passes = as.integer(LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES),
         backtest = list(
           passed = isTRUE(b$passed) && same_rule,
           fit_generated_at = fit$generated_at, fit_code_commit = fit$code_commit,
           train_seasons = as.integer(unlist(b$train_seasons)), n_train_changes = as.integer(b$n_train_changes),
           shift_ci95 = as.numeric(unlist(b$shift_ci95_bootstrap)),
           test_season = as.integer(b$test_season), n_games = as.integer(b$n_games), n_plays = as.integer(b$n_plays),
           shifted_log_loss = as.numeric(b$shifted_log_loss), unshifted_log_loss = as.numeric(b$unshifted_log_loss),
           diff_ci95 = as.numeric(unlist(b$diff_ci95)),
           report = "docs/live_qb_change_backtest.md")))
}

# Pure builder. starters: named gsis_id vector (team -> starter); rosters: CACHE_ROSTERS rows.
build_live_qb_rosters <- function(starters, rosters, fit, season, week, teams = names(NFL_TEAMS),
                                  now = Sys.time(), commit = .lqr_git_commit()) {
  ros <- rosters[rosters$season == season & !is.na(rosters$gsis_id), , drop = FALSE]
  missing <- setdiff(teams, names(starters)[!is.na(starters)])
  if (length(missing)) stop("no depth-chart starter for: ", paste(missing, collapse = ", "))
  out_teams <- list()
  for (tm in teams) {
    st <- unname(starters[[tm]])
    qb <- ros[ros$team %in% tm & ros$position %in% "QB" &
                !(ros$status %in% LIVE_QB_CHANGE_EXCLUDED_ROSTER_STATUSES), , drop = FALSE]
    if (!(st %in% qb$gsis_id)) {
      add <- ros[ros$gsis_id %in% st, , drop = FALSE]
      if (!nrow(add)) stop(sprintf("starter %s for %s is not on the %d roster", st, tm, season))
      qb <- rbind(add[nrow(add), , drop = FALSE], qb)
    }
    qb <- qb[!duplicated(qb$gsis_id), , drop = FALSE]
    qb <- qb[order(qb$gsis_id != st, qb$last_name, qb$first_name), , drop = FALSE]   # starter first
    sn <- qbc_short_name(qb$football_name, qb$first_name, qb$last_name)
    # A short name two of the team's QBs share cannot tell them apart: keep it on the starter only
    # (a change is then not detected for that backup; it never fires falsely).
    dup <- unique(sn$short[duplicated(sn$short)])
    rows <- list()
    for (i in seq_len(nrow(qb))) {
      if (sn$short[i] %in% dup && qb$gsis_id[i] != st) next
      rows[[length(rows) + 1L]] <- list(gsis_id = qb$gsis_id[i], name = qb$full_name[i],
                                        short = sn$short[i], espn_short = I(sn$variants[[i]]))
    }
    out_teams[[tm]] <- list(starter = sn$short[qb$gsis_id == st][1], qbs = rows)
  }
  qc <- lqr_qb_change_block(fit)
  list(schema_version = LIVE_QB_ROSTERS_SCHEMA_VERSION, generated_at = .lqr_iso_now(now), code_commit = commit,
       season = as.integer(season), week = as.integer(week), status = qc$status,
       qb_change = qc$qb_change, teams = out_teams)
}

run_export_live_qb_rosters <- function(out_file = WEB_JSON_LIVE_QB_ROSTERS, fit_file = LIVE_QB_CHANGE_FIT_FILE,
                                       load_charts = function(season) nflreadr::load_depth_charts(seasons = season)) {
  for (f in c(CACHE_ROSTERS, CACHE_SCHEDULES)) if (!file.exists(f)) stop("export_live_qb_rosters: missing ", f)
  depth <- as.data.frame(load_charts(CURRENT_SEASON))
  starters <- lqr_current_starters(depth)
  fit <- if (file.exists(fit_file)) jsonlite::fromJSON(fit_file, simplifyVector = FALSE) else NULL
  week <- lqr_active_week(readRDS(CACHE_SCHEDULES), CURRENT_SEASON)
  payload <- build_live_qb_rosters(starters, readRDS(CACHE_ROSTERS), fit, CURRENT_SEASON, week)
  dir.create(dirname(out_file), recursive = TRUE, showWarnings = FALSE)
  txt <- jsonlite::toJSON(payload, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA)
  writeLines(txt, out_file, useBytes = TRUE)
  message(sprintf("  OK wrote %s (%d teams, %d QBs, week %d, status %s)", out_file, length(payload$teams),
                  sum(vapply(payload$teams, function(t) length(t$qbs), 0L)), payload$week, payload$status))
  invisible(payload)
}
