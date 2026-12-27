# ==============================================================================
# tools/live_qb_change/backtest_qb_change.R - fit and back-test of the live QB-change
# margin shift (NFL_analytics#282). Research script, NOT a pipeline stage: it reads the
# nflverse play-by-play extract outside the repo (env var LIVE_QB_CHANGE_DATA_DIR_ENV,
# read-only) and writes two committed files:
#   * LIVE_QB_CHANGE_FIT_FILE  (tools/live_qb_change/qb_change_fit.json) - the fitted shift,
#     its uncertainty, the back-test and the gate verdict; export_live_qb_rosters.R copies
#     these into web/public/data/live_qb_rosters.json every pipeline run.
#   * LIVE_QB_CHANGE_REPORT    (docs/live_qb_change_backtest.md) - written from the numbers.
#
# Method (every value below comes from code; nothing is typed into the report):
#   1. Detection: tools/live_qb_change/qb_change_rule.R on every regular-season and
#      postseason game, seasons LIVE_QB_CHANGE_FIRST_TRAIN_SEASON..LIVE_QB_CHANGE_TEST_SEASON.
#   2. Pre-game margin m: the production Elo walk-forward (tools/elo_model.R
#      run_elo_walkforward, ELO_K_FACTOR, no fatigue), elo_margin_pts per game. It uses only
#      games before each game, so it is leak-free for every season. It is not the production
#      margin (that is a 50/50 Ridge + Elo ensemble whose Ridge half has no stored walk-forward
#      history before 2026), and it carries no pre-game backup-QB penalty; the history starter
#      is the first QB who threw, so a detected change is always an in-game change.
#   3. Effect: for each team-game whose change switched on, at the first snap after the
#      trigger: f = remaining fraction (live formula), lead = home lead, final = home margin.
#      Shortfall y = (m f - (final - lead)) for a home change, the negative for an away one:
#      how far the changing team's remaining margin fell below the formula's expectation m f.
#      Under the formula the remaining margin has variance sigma^2 f, so the maximum-likelihood
#      shift is shift = sum(y) / sum(f) (weighted least squares through the origin, weights 1/f),
#      with standard error sigma / sqrt(sum f) and a game-bootstrap interval.
#   4. Back-test: per-play log loss of today's formula (qbc_live_wp, NFL_MARGIN_SIGMA) on every
#      snap while a change is active, with the shift (qbc_adjust_margin) vs without. Rolling
#      origin: each season s in LIVE_QB_CHANGE_CV_SEASONS fitted on seasons < s only; then the
#      gate season LIVE_QB_CHANGE_TEST_SEASON to date, fitted on seasons < it only.
#   5. Gate: shifted log loss <= unshifted on the gate season AND the game-clustered bootstrap
#      95% interval of (shifted - unshifted) has lower bound <= 0 (LIVE_QB_CHANGE_BOOTSTRAP_N
#      resamples, seed LIVE_QB_CHANGE_BOOTSTRAP_SEED). status = "shipped" only if it passes.
#
# Games that end tied are left out of the log loss (no home-win label). Run:
#   NFL_LIVE_WP_DATA_DIR=<folder> Rscript tools/live_qb_change/backtest_qb_change.R
# ==============================================================================

.qbc_root <- function() {
  env <- Sys.getenv("NFL_PROJECT_DIR", "")
  if (nzchar(env) && file.exists(file.path(env, "config.R"))) return(normalizePath(env))
  a <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  if (length(a)) {
    d <- normalizePath(file.path(dirname(sub("^--file=", "", a[1])), "..", ".."), mustWork = FALSE)
    if (file.exists(file.path(d, "config.R"))) return(d)
  }
  if (file.exists("config.R")) return(normalizePath("."))
  stop("backtest_qb_change.R: cannot find the project root (config.R)")
}

qbc_load_inputs <- function(data_dir) {
  need <- c(file.path(data_dir, sprintf("pbp_%d.rds", LIVE_QB_CHANGE_FIRST_TRAIN_SEASON:LIVE_QB_CHANGE_TEST_SEASON)),
            file.path(data_dir, "rosters_2002_2026.rds"))
  miss <- need[!file.exists(need)]
  if (length(miss)) stop("missing shared nflverse files: ", paste(basename(miss), collapse = ", "))
  ros <- readRDS(file.path(data_dir, "rosters_2002_2026.rds"))
  is_qb <- ros$position %in% "QB" | ros$depth_chart_position %in% "QB"
  qb_ids <- split(ros$gsis_id[is_qb & !is.na(ros$gsis_id)], ros$season[is_qb & !is.na(ros$gsis_id)])
  list(rosters = ros, qb_ids = lapply(qb_ids, unique))
}

qbc_elo_margins <- function(sch) {
  done <- sch[!is.na(sch$home_score) & !is.na(sch$away_score) &
                sch$season >= MODERN_ERA_START_SEASON & sch$season <= CURRENT_SEASON, , drop = FALSE]
  done$gameday <- as.Date(done$gameday)
  # No `location` column: the finished backtest keeps the home term it was registered with (NFL_analytics#498).
  done$location <- NULL
  wf <- run_elo_walkforward(done, data.frame(game_id = character(0), team = character(0),
                                             fatigue_drag_pts = numeric(0)), ELO_K_FACTOR)
  setNames(wf$elo_margin_pts, wf$game_id)
}

# One season -> list(events, plays)
qbc_season_tables <- function(pbp, qb_ids, elo_margin, min_passes) {
  pbp <- pbp[pbp$season_type %in% c("REG", "POST"), , drop = FALSE]
  pbp <- pbp[order(pbp$game_id, pbp$play_id), , drop = FALSE]
  games <- split(seq_len(nrow(pbp)), pbp$game_id)
  ev_out <- list(); pl_out <- list()
  for (gid in names(games)) {
    g <- pbp[games[[gid]], , drop = FALSE]
    m <- unname(elo_margin[gid])
    if (is.na(m) || all(is.na(g$result))) next
    fl <- qbc_game_flags(g, qb_ids, min_passes)
    if (is.null(fl$events)) next
    th <- g$total_home_score; ta <- g$total_away_score
    th[is.na(th)] <- 0; ta[is.na(ta)] <- 0
    lead_post <- cummax(th) - cummax(ta)
    lead <- c(0, head(lead_post, -1))            # home lead at the snap
    f <- qbc_remaining_fraction(g$qtr, g$quarter_seconds_remaining)
    result <- g$result[!is.na(g$result)][1]
    ok <- !is.na(g$play_type) & !is.na(f) & f > 0
    for (k in seq_len(nrow(fl$events))) {
      e <- fl$events[k, ]
      r <- which(seq_len(nrow(g)) > e$trigger_row & ok)[1]
      if (is.na(r)) next
      sgn <- if (e$side == "home") 1 else -1
      nm <- function(id) { x <- g$passer_player_name[g$passer_player_id %in% id]; if (length(x)) x[1] else NA_character_ }
      ev_out[[length(ev_out) + 1L]] <- data.frame(
        season = g$season[1], week = g$week[1], game_id = gid, side = e$side, team = e$team,
        starter = nm(e$starter), backup = nm(e$backup), qtr = g$qtr[r],
        clock = g$quarter_seconds_remaining[r], f = f[r], lead = lead[r], margin = m, result = result,
        shortfall = sgn * (m * f[r] - (result - lead[r])), team_lead = sgn * lead[r],
        starter_returned = e$starter_returned, stringsAsFactors = FALSE)
    }
    act <- (fl$home_active | fl$away_active) & ok
    if (any(act) && result != 0) {
      pl_out[[length(pl_out) + 1L]] <- data.frame(
        season = g$season[1], game_id = gid, lead = lead[act], f = f[act], margin = m,
        home_active = fl$home_active[act], away_active = fl$away_active[act],
        y = as.integer(result > 0), stringsAsFactors = FALSE)
    }
  }
  list(events = do.call(rbind, ev_out), plays = do.call(rbind, pl_out))
}

qbc_fit_shift <- function(ev) {
  if (is.null(ev) || !nrow(ev)) return(list(shift = 0, se = NA_real_, n = 0L, sum_f = 0))
  list(shift = sum(ev$shortfall) / sum(ev$f), se = NFL_MARGIN_SIGMA / sqrt(sum(ev$f)),
       n = nrow(ev), sum_f = sum(ev$f))
}

qbc_logloss <- function(p, y, eps = LIVE_QB_CHANGE_LOGLOSS_EPS) {
  p <- pmin(pmax(p, eps), 1 - eps)
  -(y * log(p) + (1 - y) * log(1 - p))
}

qbc_play_losses <- function(pl, shift) {
  p0 <- qbc_live_wp(pl$lead, pl$margin, pl$f)
  p1 <- qbc_live_wp(pl$lead, qbc_adjust_margin(pl$margin, pl$home_active, pl$away_active, shift), pl$f)
  data.frame(game_id = pl$game_id, l0 = qbc_logloss(p0, pl$y), l1 = qbc_logloss(p1, pl$y))
}

qbc_bootstrap <- function(ls, n_boot, seed) {
  by_g <- split(ls$l1 - ls$l0, ls$game_id)
  sums <- vapply(by_g, sum, 0); ns <- vapply(by_g, length, 0L)
  set.seed(seed)
  G <- length(sums)
  draws <- vapply(seq_len(n_boot), function(b) { i <- sample.int(G, G, replace = TRUE); sum(sums[i]) / sum(ns[i]) }, 0)
  unname(stats::quantile(draws, c(0.025, 0.975)))
}

run_live_qb_change_backtest <- function(data_dir = Sys.getenv(LIVE_QB_CHANGE_DATA_DIR_ENV, ""),
                                        fit_file = LIVE_QB_CHANGE_FIT_FILE, report = LIVE_QB_CHANGE_REPORT) {
  if (!nzchar(data_dir) || !dir.exists(data_dir)) stop("set ", LIVE_QB_CHANGE_DATA_DIR_ENV, " to the nflverse extract folder")
  inp <- qbc_load_inputs(data_dir)
  if (!file.exists(CACHE_SCHEDULES)) stop("schedules cache not found: ", CACHE_SCHEDULES)
  elo_margin <- qbc_elo_margins(readRDS(CACHE_SCHEDULES))
  seasons <- LIVE_QB_CHANGE_FIRST_TRAIN_SEASON:LIVE_QB_CHANGE_TEST_SEASON
  tabs <- list()
  n_games <- integer(0)
  for (s in seasons) {
    pbp <- readRDS(file.path(data_dir, sprintf("pbp_%d.rds", s)))
    n_games[as.character(s)] <- length(unique(pbp$game_id[pbp$season_type %in% c("REG", "POST")]))
    tabs[[as.character(s)]] <- qbc_season_tables(pbp, inp$qb_ids[[as.character(s)]], elo_margin,
                                                 LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES)
    cat(sprintf("  season %d: %d games, %d detected changes, %d active snaps\n", s, n_games[as.character(s)],
                NROW(tabs[[as.character(s)]]$events), NROW(tabs[[as.character(s)]]$plays)))
  }
  events <- do.call(rbind, lapply(tabs, `[[`, "events"))
  plays  <- do.call(rbind, lapply(tabs, `[[`, "plays"))
  rownames(events) <- NULL; rownames(plays) <- NULL

  fold <- function(s) {
    train <- events[events$season >= LIVE_QB_CHANGE_FIRST_TRAIN_SEASON & events$season < s, , drop = FALSE]
    fit <- qbc_fit_shift(train)
    pl <- plays[plays$season == s, , drop = FALSE]
    ls <- if (NROW(pl)) qbc_play_losses(pl, fit$shift) else data.frame(game_id = character(0), l0 = numeric(0), l1 = numeric(0))
    list(season = s, train_seasons = range(train$season), n_train_changes = fit$n, shift = fit$shift,
         n_games = length(unique(ls$game_id)), n_plays = nrow(ls),
         unshifted_log_loss = if (nrow(ls)) mean(ls$l0) else NA_real_,
         shifted_log_loss = if (nrow(ls)) mean(ls$l1) else NA_real_, losses = ls)
  }
  cv <- lapply(LIVE_QB_CHANGE_CV_SEASONS, fold)
  test <- fold(LIVE_QB_CHANGE_TEST_SEASON)
  ci <- if (test$n_plays) qbc_bootstrap(test$losses, LIVE_QB_CHANGE_BOOTSTRAP_N, LIVE_QB_CHANGE_BOOTSTRAP_SEED) else c(NA, NA)
  cv_all <- do.call(rbind, lapply(cv, `[[`, "losses"))
  cv_ci <- qbc_bootstrap(cv_all, LIVE_QB_CHANGE_BOOTSTRAP_N, LIVE_QB_CHANGE_BOOTSTRAP_SEED)
  passed <- isTRUE(test$n_plays > 0 && test$shifted_log_loss <= test$unshifted_log_loss && ci[1] <= 0)

  # Shipped shift = the gate fold's fit (seasons < test season); its game-bootstrap interval.
  train <- events[events$season < LIVE_QB_CHANGE_TEST_SEASON, , drop = FALSE]
  fit <- qbc_fit_shift(train)
  set.seed(LIVE_QB_CHANGE_BOOTSTRAP_SEED)
  tg <- split(seq_len(nrow(train)), train$game_id)
  bs <- vapply(seq_len(LIVE_QB_CHANGE_BOOTSTRAP_N), function(b) {
    i <- unlist(tg[sample.int(length(tg), length(tg), replace = TRUE)], use.names = FALSE)
    sum(train$shortfall[i]) / sum(train$f[i])
  }, 0)
  shift_ci <- unname(stats::quantile(bs, c(0.025, 0.975)))

  # Name check: constructed play-text names vs nflverse passer names, gate-season QBs who threw.
  ros <- inp$rosters
  tq <- ros[ros$season == LIVE_QB_CHANGE_TEST_SEASON & (ros$position %in% "QB") & !is.na(ros$gsis_id), , drop = FALSE]
  tq <- tq[!duplicated(tq$gsis_id), , drop = FALSE]
  pbp_t <- readRDS(file.path(data_dir, sprintf("pbp_%d.rds", LIVE_QB_CHANGE_TEST_SEASON)))
  pn <- pbp_t[!is.na(pbp_t$passer_player_id) & pbp_t$passer_player_id %in% tq$gsis_id, c("passer_player_id", "passer_player_name")]
  pn <- pn[!duplicated(pn$passer_player_id), , drop = FALSE]
  sn <- qbc_short_name(tq$football_name, tq$first_name, tq$last_name)
  built <- setNames(sn$variants, tq$gsis_id)
  name_hits <- vapply(seq_len(nrow(pn)), function(i) pn$passer_player_name[i] %in% built[[pn$passer_player_id[i]]], TRUE)
  name_misses <- if (any(!name_hits)) paste(sprintf("%s (built %s)", pn$passer_player_name[!name_hits],
                                                    vapply(built[pn$passer_player_id[!name_hits]], `[`, "", 1)), collapse = "; ") else ""

  by_season <- data.frame(season = seasons, games = as.integer(n_games[as.character(seasons)]),
                          changes = vapply(seasons, function(s) sum(events$season == s), 0L),
                          starter_returned = vapply(seasons, function(s) sum(events$season == s & events$starter_returned), 0L))
  commit <- tryCatch(suppressWarnings(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)), error = function(e) NA_character_)
  out <- list(
    schema_version = 1L,
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    code_commit = if (length(commit) == 1 && grepl("^[0-9a-f]{40}$", commit)) commit else NA_character_,
    status = if (passed) "shipped" else "not_shipped",
    margin_shift_pts = fit$shift,
    min_consecutive_passes = LIVE_QB_CHANGE_MIN_CONSECUTIVE_PASSES,
    backtest = list(
      metric = "log_loss", formula = "today's score-and-clock formula, pnorm((lead + m f) / (sigma sqrt f))",
      pregame_margin_source = "production Elo walk-forward (tools/elo_model.R), elo_margin_pts, leak-free",
      train_seasons = range(train$season), n_train_changes = fit$n,
      shift_se_model = fit$se, shift_ci95_bootstrap = shift_ci,
      test_season = LIVE_QB_CHANGE_TEST_SEASON, n_games = test$n_games, n_plays = test$n_plays,
      shifted_log_loss = test$shifted_log_loss, unshifted_log_loss = test$unshifted_log_loss,
      diff_ci95 = ci, bootstrap_n = LIVE_QB_CHANGE_BOOTSTRAP_N, bootstrap_seed = LIVE_QB_CHANGE_BOOTSTRAP_SEED,
      passed = passed,
      cv = lapply(cv, function(x) list(season = x$season, train_seasons = x$train_seasons,
                                        n_train_changes = x$n_train_changes, shift = x$shift,
                                        n_games = x$n_games, n_plays = x$n_plays,
                                        shifted_log_loss = x$shifted_log_loss, unshifted_log_loss = x$unshifted_log_loss)),
      cv_pooled = list(n_plays = nrow(cv_all), shifted_log_loss = mean(cv_all$l1), unshifted_log_loss = mean(cv_all$l0),
                       diff_ci95 = cv_ci),
      changes_by_season = setNames(as.list(by_season$changes), by_season$season),
      name_check = list(season = LIVE_QB_CHANGE_TEST_SEASON, passers = nrow(pn), matched = sum(name_hits))
    )
  )
  txt <- jsonlite::toJSON(out, auto_unbox = TRUE, pretty = TRUE, digits = NA, na = "null", null = "null")
  writeLines(txt, fit_file, useBytes = TRUE)
  cat(sprintf("  OK wrote %s\n", fit_file))
  qbc_write_report(report, out, by_season, cv, test, events, cv_all, name_misses)
  invisible(out)
}

qbc_write_report <- function(path, out, by_season, cv, test, events, cv_all, name_misses) {
  b <- out$backtest
  f4 <- function(x) formatC(x, format = "f", digits = 4)
  f2 <- function(x) formatC(x, format = "f", digits = 2)
  clk <- function(s) sprintf("%d:%02d", s %/% 60, round(s %% 60))
  L <- c(
    "# Live QB-change adjustment: back-test (#282)", "",
    sprintf("Generated by `tools/live_qb_change/backtest_qb_change.R` on %s (code commit %s). Every number below is computed by that script; nothing is typed by hand.",
            out$generated_at, if (is.na(out$code_commit)) "unknown" else substr(out$code_commit, 1, 12)), "",
    "## Rule", "",
    sprintf("A change for a team is active once a rostered quarterback who is not the pre-game starter has thrown %d consecutive pass attempts for the team and the starter has not thrown since; it clears when the starter throws again. Only thrown passes count (no sacks, scrambles, spikes, two-point tries or plays wiped out by a penalty). Passes by non-quarterbacks are ignored. In history the starter is the team's first passer who is a rostered quarterback; live it is the starter the team-ratings engine assumed (`live_qb_rosters.json`).",
            out$min_consecutive_passes), "",
    "Pre-game margin in history: the production Elo walk-forward margin (`tools/elo_model.R`), which uses only earlier games. It is not the production Ridge + Elo ensemble (no walk-forward Ridge history exists before 2026) and carries no pre-game backup-QB penalty, so the detected changes are in-game changes only.", "",
    "## Detected changes per season", "",
    "| Season | Games | Changes detected | Starter came back |", "| --- | --- | --- | --- |",
    sprintf("| %d | %d | %d | %d |", by_season$season, by_season$games, by_season$changes, by_season$starter_returned), "",
    "## Fitted shift", "",
    sprintf("Fitted on seasons %d-%d (%d changes): **margin_shift_pts = %s points** of pre-game margin (the changing team's remaining margin falls short of the formula's expectation by this times the remaining fraction of the game). Model standard error %s; game-bootstrap 95%% interval [%s, %s] (%d resamples, seed %d).",
            b$train_seasons[1], b$train_seasons[2], b$n_train_changes, f2(out$margin_shift_pts), f2(b$shift_se_model),
            f2(b$shift_ci95_bootstrap[1]), f2(b$shift_ci95_bootstrap[2]), b$bootstrap_n, b$bootstrap_seed), "",
    "## Rolling-origin back-test (each season fitted on earlier seasons only)", "",
    "Per-play log loss of today's score-and-clock formula on every snap while a change is active, with and without the shift. Games ending tied are left out.", "",
    "| Season | Trained on | Changes in fit | Shift | Games | Plays | Log loss, shifted | Log loss, unshifted | Shifted - unshifted |",
    "| --- | --- | --- | --- | --- | --- | --- | --- | --- |",
    vapply(cv, function(x) sprintf("| %d | %d-%d | %d | %s | %d | %d | %s | %s | %s |", x$season, x$train_seasons[1], x$train_seasons[2],
                                   x$n_train_changes, f2(x$shift), x$n_games, x$n_plays, f4(x$shifted_log_loss),
                                   f4(x$unshifted_log_loss), f4(x$shifted_log_loss - x$unshifted_log_loss)), ""),
    sprintf("| **Pooled %d-%d** | | | | | %d | %s | %s | %s (95%% CI [%s, %s]) |", min(LIVE_QB_CHANGE_CV_SEASONS), max(LIVE_QB_CHANGE_CV_SEASONS),
            b$cv_pooled$n_plays, f4(b$cv_pooled$shifted_log_loss), f4(b$cv_pooled$unshifted_log_loss),
            f4(b$cv_pooled$shifted_log_loss - b$cv_pooled$unshifted_log_loss), f4(b$cv_pooled$diff_ci95[1]), f4(b$cv_pooled$diff_ci95[2])), "",
    sprintf("## Gate: season %d to date", b$test_season), "",
    sprintf("Fitted on seasons %d-%d only. %d games, %d active snaps.", b$train_seasons[1], b$train_seasons[2], b$n_games, b$n_plays), "",
    sprintf("- Log loss with the shift: %s", f4(b$shifted_log_loss)),
    sprintf("- Log loss without it: %s", f4(b$unshifted_log_loss)),
    sprintf("- Shifted - unshifted: %s, game-clustered bootstrap 95%% interval [%s, %s] (%d resamples, seed %d)",
            f4(b$shifted_log_loss - b$unshifted_log_loss), f4(b$diff_ci95[1]), f4(b$diff_ci95[2]), b$bootstrap_n, b$bootstrap_seed),
    sprintf("- Rule: shifted <= unshifted (%s) AND interval lower bound <= 0 (%s)",
            if (isTRUE(b$shifted_log_loss <= b$unshifted_log_loss)) "yes" else "no", if (isTRUE(b$diff_ci95[1] <= 0)) "yes" else "no"), "",
    sprintf("**Verdict: %s** (`status: %s`).", if (b$passed) "PASSED" else "FAILED", out$status), ""
  )
  # Plain reading of the numbers, chosen by the numbers themselves.
  ci_has_zero <- b$shift_ci95_bootstrap[1] <= 0 && b$shift_ci95_bootstrap[2] >= 0
  cv_d <- b$cv_pooled$shifted_log_loss - b$cv_pooled$unshifted_log_loss
  L <- c(L, "## Reading", "",
         sprintf("- The fitted shift's interval %s 0: %s", if (ci_has_zero) "includes" else "excludes",
                 if (ci_has_zero) "on history a hand-over to the backup carries no measurable effect on the rest of the game beyond what the score already shows. The adjustment is small either way." else
                   "the hand-over has a measurable effect on the rest of the game beyond the score."),
         sprintf("- Pooled over %d-%d the shift made the log loss %s by %s; the gate is about the %d season only and asks that the shift not hurt there (it is not a test that it helps).",
                 min(LIVE_QB_CHANGE_CV_SEASONS), max(LIVE_QB_CHANGE_CV_SEASONS), if (cv_d > 0) "worse" else "better",
                 f4(abs(cv_d)), b$test_season), "")
  # False-trigger review: changes where the starter came back, and mop-up changes in blowouts.
  recent <- events[events$season >= max(LIVE_QB_CHANGE_CV_SEASONS) - 1L, , drop = FALSE]
  back <- head(recent[recent$starter_returned, , drop = FALSE], 6)
  mop <- head(recent[!recent$starter_returned & abs(recent$lead) >= 17, , drop = FALSE], 6)
  row <- function(d) sprintf("| %s | %s | %s -> %s | Q%d %s | %+d | %s |", d$game_id, d$team, d$starter, d$backup, d$qtr,
                             clk(d$clock), as.integer(d$team_lead), if (d$starter_returned) "yes" else "no")
  L <- c(L, "## False-trigger review", "",
         sprintf("Seasons %d-%d: %d changes, of which %d saw the starter come back (a short absence, e.g. a one-series injury check) and %d came with a lead of 17 or more either way (mop-up time). Both are real hand-overs under the rule, and both are in the fit and the back-test, so the shift is an average over them. Examples checked:",
                 min(recent$season), max(recent$season), nrow(recent), sum(recent$starter_returned), sum(abs(recent$lead) >= 17)), "",
         "| Game | Team | Starter -> backup | Detected at | Team lead | Starter came back |", "| --- | --- | --- | --- | --- | --- |",
         if (nrow(back)) vapply(seq_len(nrow(back)), function(i) row(back[i, ]), "") else character(0),
         if (nrow(mop)) vapply(seq_len(nrow(mop)), function(i) row(mop[i, ]), "") else character(0), "",
         "Trick plays: a pass by a player who is not a rostered quarterback (running back, receiver) never starts or breaks a streak, so it cannot trigger a change.", "",
         "## Play-text names", "",
         sprintf("The roster export builds each quarterback's play-text name from the nflverse roster (first initial of the name he goes by, a dot, last name). Season %d: %d of %d quarterbacks who threw a pass match their nflverse passer name.%s",
                 b$name_check$season, b$name_check$matched, b$name_check$passers,
                 if (nzchar(name_misses)) paste0(" Not matched: ", name_misses, ".") else ""), "")
  writeLines(L, path, useBytes = TRUE)
  cat(sprintf("  OK wrote %s\n", path))
}

if (sys.nframe() == 0L) {
  setwd(.qbc_root())
  suppressPackageStartupMessages({ library(dplyr); library(jsonlite) })
  source("config.R")
  source(file.path("tools", "elo_model.R"))
  source(file.path("tools", "live_qb_change", "qb_change_rule.R"))
  run_live_qb_change_backtest()
}
