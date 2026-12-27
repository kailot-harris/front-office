# ==============================================================================
# tools/change_board_minutes_check.R - Change board fixed-denominator check, standalone
# (#613 rules Amendment 1 "fixed minutes"; #620 secondary "fixed_denominator")
#
# Each player keeps the real games, dates and denominators in real order; each stat's
# numerator is shared out over the player's games in proportion to the denominator
# (cbs_fixed_den(), tools/change_board_study_lib.R: one rmultinom draw; ft_pct one binomial
# draw per game at the season rate; usage from fga, fta, tov shared by usg_den), so the
# player's level never changes. The board (cb_test_view(), unchanged) is run on the no-change
# nights; any listing is a change in the denominator or chance alone.
# Which study: env CB_RULES_JSON (default #613's rules); outputs prefixed with the rules'
# name + "_minutes" (#613: rules whose amendment_1 names stats, the fixed-minutes check) or
# + "_fixden" (#620: the fixed_denominator secondary; the #620 rules' own amendment_1 is a rules
# amendment, not this check). The #620 study script runs the same check itself (run "fixden"), and
# that run is the authoritative one; this standalone form's verdict is not (its results say so).
# Fetches nothing.
#
# Refuses to start (before reading any box score) when the rules name a stat the board does
# not define, FO_COMPUTE_LOCK is unset or its lock cannot be taken, or inside a no-run window.
#
# Lock (owner's rules, rules Amendment 3): FO_COMPUTE_LOCK names the shared lock folder; keep the
#   path out of every tracked file. Not acquired -> the script stops (non-zero), no retry. It is
#   released on a normal end, an error, a window stop and Ctrl-C; a hard kill (taskkill /f, power
#   loss) leaves it in place: report such a lock to the owner, never clear it.
# Usage: CB_RULES_JSON=<rules> FO_COMPUTE_LOCK=<lock dir> HP_BOX_DIR=<folder of player_box_*.rds> \
#          Rscript tools/change_board_minutes_check.R
# Smoke (made-up seasons, gitignored scratch folder): CB_SYNTHETIC=1 CB_N_BOOT=200 ... Rscript ...
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite); library(parallel) })
source("R/atomic_write.R"); source("R/hot_players.R"); source("R/change_board.R"); source("R/change_board_fields.R")
source("tools/change_board_study_lib.R")

RULES_JSON <- cbs_rules_path()
RULES <- cbs_read_rules(RULES_JSON)                     # stops on a stat CB_STAT_DEFS lacks
LOCK <- cbs_lock_path()                                 # stops if FO_COMPUTE_LOCK is unset
NAME <- RULES$name
AM <- if (!is.null(RULES$amendment_1$stats)) RULES$amendment_1 else NULL   # #613 fixed-minutes check only (fix round 1)
FD <- Filter(function(x) identical(x$name, "fixed_denominator"), RULES$secondary)
if (is.null(AM) && !length(FD)) stop("the rules hold neither a fixed-minutes amendment_1 (with stats) nor a fixed_denominator secondary")
PREFIX <- paste0(NAME, if (!is.null(AM)) "_minutes" else "_fixden")
SEED <- as.integer(RULES$seed); ISSUE <- as.integer(RULES$issue)
SEASONS <- as.integer(unlist(RULES$seasons))
STATS <- if (!is.null(AM)) unlist(AM$stats) else unlist(RULES$views$stats)
WINDOWS <- as.integer(unlist(if (!is.null(AM)) AM$windows else RULES$views$windows))
CAND <- if (!is.null(AM)) list() else cbs_candidates(RULES)
VARIANTS <- cbs_variants(STATS, WINDOWS, CAND)
if (!length(STATS) || is.null(VARIANTS) || !nrow(VARIANTS)) stop("no views to test from ", RULES_JSON)
FAMILY_RULE <- is.null(AM) && !is.null(RULES$primary$family_rule)
FAMILY <- if (is.null(RULES$views$count)) nrow(unique(VARIANTS[c("stat", "window")])) else as.integer(RULES$views$count)
ALPHA_F <- 0.05 / FAMILY
STEP <- as.integer(RULES$nights$no_change_every_days)       # same nights as the primary
MIN_SHIFT <- if (!is.null(AM$min_shift)) as.numeric(AM$min_shift) else 8   # #613 Amendment 1 secondary (b)
N_WORKERS <- as.integer(if (!is.null(AM$compute$workers)) AM$compute$workers else if (!is.null(RULES$compute$workers)) RULES$compute$workers else 4L)
WINDOWS_NORUN <- cbs_schedule(RULES)            # fixed windows, margin, morning pipeline rule (Amendment 2)
SYN <- identical(Sys.getenv("CB_SYNTHETIC"), "1"); NB <- Sys.getenv("CB_N_BOOT")
if (nzchar(NB) && !SYN) stop("CB_N_BOOT is for the synthetic smoke run only (set CB_SYNTHETIC=1)")
N_RESAMPLE <- if (nzchar(NB)) as.integer(NB) else as.integer(RULES$interval$resamples)
OUT_DIR <- if (SYN) file.path("cache", paste0(PREFIX, if (cbs_synth_size() == "full") "_smoke_full" else "_smoke")) else "docs/research"

run_season <- function(season, seasons) {
  d0 <- seasons[[as.character(season)]]
  dfix <- cbs_fixed_den(d0, season, SEED, STATS)
  counts <- list(); rows <- list(); t0 <- Sys.time()
  for (nt in as.list(cbs_season_nights(d0, STEP))) {
    cbs_wait_windows(WINDOWS_NORUN)
    for (s in STATS) for (n in WINDOWS) {
      vr <- VARIANTS[VARIANTS$stat == s & VARIANTS$window == n, , drop = FALSE]
      vv <- cbs_test_variants(dfix[[s]], s, n, nt, cbs_night_seed(SEED, nt), vr)
      for (k in seq_len(nrow(vr))) {
        v <- vv[[vr$key[k]]]
        counts[[length(counts) + 1L]] <- data.frame(season = season, night = nt, stat = s, window = n, min_attempts = vr$min_attempts[k],
                                                    tested = nrow(v), listed = sum(v$listed), stringsAsFactors = FALSE)
        if (any(v$listed)) rows[[length(rows) + 1L]] <- cbind(data.frame(season = season, night = nt, stat = s, window = n, stringsAsFactors = FALSE),
                                                              v[v$listed, setdiff(names(v), "min_attempts")], min_attempts = vr$min_attempts[k])
      }
    }
  }
  list(counts = do.call(rbind, counts), listed = if (length(rows)) do.call(rbind, rows) else NULL,
       minutes = as.numeric(difftime(Sys.time(), t0, units = "mins")))
}

main <- function() {
  cbs_refuse_in_window(WINDOWS_NORUN)
  if (!SYN && length(system("git status --porcelain --untracked-files=no", intern = TRUE))) stop("commit tracked changes first")
  dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)
  SOURCE_COMMIT <- system("git rev-parse HEAD", intern = TRUE)
  t_start <- Sys.time()
  S <- if (SYN) cbs_synth_seasons(SEED)$seasons else cbs_load_seasons(RULES, SEASONS)$seasons
  cl <- makePSOCKcluster(N_WORKERS); on.exit(try(stopCluster(cl), silent = TRUE), add = TRUE)
  invisible(clusterEvalQ(cl, { source("R/atomic_write.R"); source("R/hot_players.R"); source("R/change_board.R"); source("R/change_board_fields.R")
    source("tools/change_board_study_lib.R"); NULL }))
  if (nzchar(NB)) { nb <- as.integer(NB); clusterExport(cl, "nb", envir = environment())
    invisible(clusterEvalQ(cl, { formals(cb_shuffle_p)$b <- nb; formals(cb_shuffle_p)$b_more <- 10L * nb; NULL })) }
  clusterExport(cl, c("SEED", "STATS", "WINDOWS", "VARIANTS", "STEP", "WINDOWS_NORUN", "run_season"))
  R <- parLapplyLB(cl, as.integer(names(S)), run_season, seasons = S)
  stopCluster(cl)
  counts <- do.call(rbind, lapply(R, `[[`, "counts")); listed <- do.call(rbind, lapply(R, `[[`, "listed"))
  counts$season_month <- paste(counts$season, format(as.Date(counts$night), "%m"))
  counts$key <- cbs_key(counts$stat, counts$window, counts$min_attempts)

  # real-games counts on the same nights (the study's committed nightly counts; absent in a smoke run)
  rf <- file.path("docs/research", paste0(NAME, "_nightly_counts.csv"))
  real <- if (SYN || !file.exists(rf)) NULL else { x <- read.csv(rf, stringsAsFactors = FALSE); x <- x[x$run == "real", ]
    x$key <- cbs_key(x$stat, x$window, if ("min_attempts" %in% names(x)) x$min_attempts else NA_real_); x }
  set.seed(SEED)
  probs <- c(0.025, 0.975, ALPHA_F / 2, 1 - ALPHA_F / 2)
  by_view <- do.call(rbind, lapply(seq_len(nrow(VARIANTS)), function(i) {
    x <- counts[counts$key == VARIANTS$key[i], ]
    a <- cbs_boot_mean(x$listed, x$season, probs, N_RESAMPLE); b <- cbs_boot_mean(x$listed, x$season_month, probs[1:2], N_RESAMPLE)
    out <- data.frame(stat = VARIANTS$stat[i], window = VARIANTS$window[i], min_attempts = VARIANTS$min_attempts[i], key = VARIANTS$key[i],
      nights = nrow(x), mean = mean(x$listed), season_low = a$q[1], season_high = a$q[2], family_high = a$q[4], season_blocks = a$blocks,
      month_low = b$q[1], month_high = b$q[2], month_blocks = b$blocks, nights_any = sum(x$listed > 0), max = max(x$listed),
      nights_untested = sum(x$tested == 0), stringsAsFactors = FALSE)
    out$pass <- if (FAMILY_RULE) out$family_high <= 1 else out$mean <= 1
    if (!is.null(real)) {
      r <- real[real$key == VARIANTS$key[i], ]
      xs <- x[paste(x$season, x$night) %in% paste(r$season, r$night), ]
      out$paired_nights <- nrow(xs); out$mean_paired <- mean(xs$listed); out$real_mean <- mean(r$listed)
      out$ratio <- if (out$real_mean > 0) out$mean_paired / out$real_mean else NA_real_
    }
    out
  }))
  loso <- do.call(rbind, lapply(sort(unique(counts$season)), function(s) {
    mm <- stats::aggregate(listed ~ key, counts[counts$season != s, ], mean)
    data.frame(season_left_out = s, max_view_mean = max(mm$listed), max_view = mm$key[which.max(mm$listed)], views_above_1 = sum(mm$listed > 1))
  }))
  pass <- all(by_view$pass)
  nl <- if (is.null(listed)) 0L else nrow(listed)
  shift <- if (nl) abs(listed$min_recent - listed$min_earlier) >= MIN_SHIFT else logical()
  zero <- if (nl) listed$earlier == 0 | listed$recent == 0 else logical()
  res <- list(
    settings = list(issue = ISSUE, seed = SEED, name = NAME, amendment = if (!is.null(AM)) 1L else NULL, stats = STATS, windows = WINDOWS,
                    every_days = STEP, resamples = N_RESAMPLE, level = 95L, family_rule = FAMILY_RULE, family_level = 1 - ALPHA_F,
                    bar = 1, min_shift = MIN_SHIFT, workers = N_WORKERS, synthetic = SYN),
    audit = list(skill_version = RULES$skill, source_commit = SOURCE_COMMIT, rules_file = RULES_JSON, run_date = as.character(Sys.Date()),
                 runtime_minutes = round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 1),
                 season_minutes = as.list(stats::setNames(round(vapply(R, `[[`, 0, "minutes"), 1), names(S)))),
    primary = list(by_view = by_view, max_mean = max(by_view$mean), max_view = by_view$key[which.max(by_view$mean)],
                   max_season_high = max(by_view$season_high), view_nights = nrow(counts), nights_any_total = sum(counts$listed > 0),
                   untested_total = sum(counts$tested == 0), listed_total = sum(counts$listed), pass = pass),
    season_left_out = list(by_season = loso, worst = max(loso$max_view_mean), any_above_1 = any(loso$views_above_1 > 0)),
    secondary = list(
      ratio = if (is.null(real)) NULL else list(views_above_tenth = sum(by_view$ratio > 0.1, na.rm = TRUE), views = nrow(by_view),
                                                min = min(by_view$ratio, na.rm = TRUE), max = max(by_view$ratio, na.rm = TRUE)),
      listed_rows = list(listed = nl, minutes_shift = sum(shift), minutes_shift_share = if (nl) mean(shift) else NA_real_,
                         zero_side = sum(zero), zero_side_share = if (nl) mean(zero) else NA_real_)),
    authoritative = if (is.null(AM)) "no: the study script's fixden run is the authoritative fixed-denominator check" else "yes (#613 Amendment 1)",
    verdicts = list(primary = if (pass) "pass: every view meets the bar" else "fail: at least one view above the bar",
                    meaning = if (pass) "a change in the denominator alone rarely gets a player listed" else "reported to the owner; any change to the board is the owner's decision"))
  write_json_atomic(res, file.path(OUT_DIR, paste0(PREFIX, "_results.json")), auto_unbox = TRUE, digits = 6, na = "null", pretty = TRUE, dataframe = "rows")
  write_csv_atomic(counts[order(counts$season, counts$night, counts$stat, counts$window, counts$min_attempts), setdiff(names(counts), c("season_month", "key"))],
                   file.path(OUT_DIR, paste0(PREFIX, "_nightly_counts.csv")))
  if (nl) write_csv_atomic(listed, file.path(OUT_DIR, paste0(PREFIX, "_listed.csv")))
  cat("wrote", OUT_DIR, "in", res$audit$runtime_minutes, "min\n")
  if (SYN) print(by_view[c("key", "mean", "family_high", "nights_any")])
  invisible(res)
}

with_lock(LOCK, main(), label = PREFIX)
