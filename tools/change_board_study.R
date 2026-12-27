# ==============================================================================
# tools/change_board_study.R - Change board past-seasons check
# (#613 change_board; #620 change_board_stats)
#
# Does the board stay quiet when nothing changed, what does it list on the real
# games, and how far off is its estimate of when a change began? Which study: the
# rules file in env CB_RULES_JSON (default docs/research/change_board_rules.json,
# #613); every output is prefixed with the rules' `name`. Calls the board's own
# functions (R/change_board.R) unchanged. Fetches nothing. Helpers:
# tools/change_board_study_lib.R.
#
# Refuses to start (before reading any box score) when: the rules name a stat the
# board does not define (the #613 rules name pra and stl, removed on this branch);
# FO_COMPUTE_LOCK is unset or the lock it names cannot be taken; the clock is inside
# a no-run window; tracked files are uncommitted (real runs).
#
# Lock (owner's rules, rules Amendment 3): FO_COMPUTE_LOCK names the shared lock folder; keep the
#   path out of every tracked file. Not acquired -> the script stops (non-zero), no retry. It is
#   released on a normal end, an error, a window stop and Ctrl-C; a hard kill (taskkill /f, power
#   loss) leaves it in place: report such a lock to the owner, never clear it.
# Usage (repo root):
#   CB_RULES_JSON=docs/research/change_board_stats_rules.json FO_COMPUTE_LOCK=<lock dir> \
#     HP_BOX_DIR=<folder of player_box_*.rds> Rscript tools/change_board_study.R
# Smoke run on made-up seasons only (writes to cache/<name>_smoke, never docs/):
#   CB_SYNTHETIC=1 CB_N_BOOT=50 CB_RULES_JSON=... FO_COMPUTE_LOCK=<lock dir> Rscript tools/change_board_study.R
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite); library(parallel) })
source("R/atomic_write.R"); source("R/hot_players.R"); source("R/change_board.R"); source("R/change_board_fields.R")
source("tools/change_board_study_lib.R")

RULES_JSON <- cbs_rules_path()
RULES <- cbs_read_rules(RULES_JSON)                     # stops on a stat CB_STAT_DEFS lacks
LOCK <- cbs_lock_path()                                 # stops if FO_COMPUTE_LOCK is unset
NAME <- RULES$name
SEED <- as.integer(RULES$seed)                          # rules: seed = the issue
ISSUE <- as.integer(RULES$issue)
SEASONS <- as.integer(unlist(RULES$seasons))            # rules: nine seasons, no 2020, no 2027
STATS <- unlist(RULES$views$stats); WINDOWS <- as.integer(unlist(RULES$views$windows))
FAMILY <- if (is.null(RULES$views$count)) length(STATS) * length(WINDOWS) else as.integer(RULES$views$count)
FAMILY_RULE <- !is.null(RULES$primary$family_rule)      # #620: Bonferroni over the views; #613: plain mean <= 1
FIXDEN <- any(vapply(RULES$secondary, function(x) identical(x$name, "fixed_denominator"), logical(1)))
CAND <- cbs_candidates(RULES)
STEP_NC <- as.integer(RULES$nights$no_change_every_days)            # rules: 14
STEP_RP <- as.integer(RULES$nights$real_and_planted_every_days)     # rules: 28
PLANTS_PER_VIEW <- 3L                                   # rules: runs.planted "3 random eligible players"
START_MIN_BACK <- 3L; START_MAX_BACK <- 40L; START_MIN_EARLIER <- 10L   # rules: as cb_start() searches
BH_LEVEL <- CB_BH_Q                                     # design: BH at 10% per view, as cb_test_view()
DISPLAY_CUTS <- c(date = 3, week = 7)                   # rules: secondary display_rule
BAR <- 1                                                # rules: primary bar, 1 listed a night
N_WORKERS <- if (is.null(RULES$compute$workers)) 4L else as.integer(RULES$compute$workers)
WINDOWS_NORUN <- cbs_schedule(RULES)            # fixed windows, margin, morning pipeline rule (Amendment 2)
SYN <- identical(Sys.getenv("CB_SYNTHETIC"), "1")
NB <- Sys.getenv("CB_N_BOOT")
if (nzchar(NB) && !SYN) stop("CB_N_BOOT is for the synthetic smoke run only (set CB_SYNTHETIC=1)")
N_RESAMPLE <- if (nzchar(NB)) as.integer(NB) else as.integer(RULES$interval$resamples)
N_RESAMPLE_DATING <- if (nzchar(NB)) as.integer(NB) else if (is.null(RULES$interval$dating_resamples)) N_RESAMPLE else as.integer(RULES$interval$dating_resamples)
START_B <- if (nzchar(NB)) max(20L, as.integer(NB) %/% 2L) else 1000L        # design: cb_start b = 1000
ALPHA_F <- 0.05 / FAMILY                                 # rules: family level 1 - 0.05/33
PROBS <- c(lo95 = 0.025, hi95 = 0.975, loF = ALPHA_F / 2, hiF = 1 - ALPHA_F / 2)
OUT_DIR <- if (SYN) file.path("cache", paste0(NAME, if (cbs_synth_size() == "full") "_smoke_full" else "_smoke")) else "docs/research"   # smoke: gitignored scratch folder
VARIANTS <- cbs_variants(STATS, WINDOWS, CAND)
better_up <- function(s) CB_STAT_DEFS[[s]]$better == "up"
out_file <- function(suffix) file.path(OUT_DIR, paste0(NAME, "_", suffix))

# ---- one season, one run ----------------------------------------------------------------------
run_job <- function(job, seasons) {
  season <- job$season; mode <- job$mode
  f <- file.path(CACHE, sprintf("%s_%d.rds", mode, season))
  if (file.exists(f)) return(f)
  d0 <- seasons[[as.character(season)]]
  d <- switch(mode, real = d0, shuffle1 = cbs_shuffle_season(d0, 1L, season, SEED), shuffle3 = cbs_shuffle_season(d0, 2L, season, SEED),
              fixden = NULL)
  dfix <- if (mode == "fixden") cbs_fixed_den(d0, season, SEED, STATS) else NULL
  nights_nc <- cbs_season_nights(d0, STEP_NC)
  nights <- if (mode == "real") nights_nc[seq(1L, length(nights_nc), by = 2L)] else nights_nc
  log <- file.path(CACHE, sprintf("%s_%d.log", mode, season))
  counts <- list(); rows <- list(); dating <- list(); meq <- list(); t0 <- Sys.time()
  for (i in seq_along(nights)) {
    cbs_wait_windows(WINDOWS_NORUN, log)
    nt <- nights[i]; seed <- cbs_night_seed(SEED, nt)
    for (s in STATS) for (n in WINDOWS) {
      ds <- if (mode == "fixden") dfix[[s]] else d
      vr <- VARIANTS[VARIANTS$stat == s & VARIANTS$window == n, , drop = FALSE]
      vv <- cbs_test_variants(ds, s, n, nt, seed, vr, BH_LEVEL)
      # Check minimum_equivalence: the season's first night on which the largest candidate tests anyone.
      vkey <- paste(s, n)
      if (mode == "shuffle1" && nrow(vr) > 1L && is.null(meq[[vkey]]) && nrow(vv[[vr$key[nrow(vr)]]]) > 0L) {
        meq[[vkey]] <- lapply(seq_len(nrow(vr))[-1L], function(k) {
          a <- vv[[vr$key[k]]]; b <- cb_test_view(ds, s, n, nt, seed, min_den = vr$min_den[k])
          same <- identical(a$id, b$id) && isTRUE(all.equal(a$p, b$p, tolerance = 0)) && identical(a$listed, b$listed)
          bad <- a[-1L, , drop = FALSE]                                     # planted error: one player dropped
          caught <- !(identical(bad$id, b$id) && identical(bad$listed, b$listed))
          list(season = season, night = as.character(nt), stat = s, window = n, min_attempts = vr$min_attempts[k],
               players = nrow(b), same = same, planted_error_caught = caught)
        })
      }
      for (k in seq_len(nrow(vr))) {
        v <- vv[[vr$key[k]]]; up <- better_up(s)
        counts[[length(counts) + 1L]] <- data.frame(run = mode, season = season, night = nt, stat = s, window = n,
          min_attempts = vr$min_attempts[k], tested = nrow(v), listed = sum(v$listed),
          improved = sum(v$listed & (if (up) v$change > 0 else v$change < 0)), slumped = sum(v$listed & (if (up) v$change < 0 else v$change > 0)),
          stringsAsFactors = FALSE)
        if (nrow(v)) rows[[length(rows) + 1L]] <- cbind(data.frame(run = mode, season = season, night = nt, stat = s, window = n, stringsAsFactors = FALSE), v)
      }
      if (mode == "real") {
        ids <- unique(unlist(lapply(vr$key, function(k) vv[[k]]$id[vv[[k]]$listed])))
        past <- cb_usable(d, s, nt); def <- CB_STAT_DEFS[[s]]
        for (id in ids) {
          g <- past[past$id == id, , drop = FALSE]
          ch <- vv[[1L]]$change[vv[[1L]]$id == id]
          st <- cb_start(g[[def$num]], g[[def$den]], g$date, sign(ch), seed = seed + cb_player_seed(id, s, n), b = START_B)
          lk <- vapply(vr$key, function(k) id %in% vv[[k]]$id[vv[[k]]$listed], logical(1))
          dating[[length(dating) + 1L]] <- data.frame(season = season, night = nt, stat = s, window = n, id = id,
            listed_at = paste(ifelse(is.na(vr$min_attempts[lk]), "none", vr$min_attempts[lk]), collapse = " "),
            name = utils::tail(g$name, 1), team = utils::tail(g$team, 1), games = nrow(g), games_with_den = sum(g[[def$den]] > 0),
            start_date = st$start_date, low_date = st$low_date, high_date = st$high_date, games_since = st$games_since, n_used = st$n_used,
            stringsAsFactors = FALSE)
        }
      }
    }
    cat(sprintf("%s %s %d %s night %d/%d %.0fs\n", format(Sys.time(), "%H:%M:%S"), mode, season, format(nt), i, length(nights),
                as.numeric(difftime(Sys.time(), t0, units = "secs"))), file = log, append = TRUE)
  }
  out <- list(counts = do.call(rbind, counts), rows = do.call(rbind, rows), dating = if (length(dating)) do.call(rbind, dating) else NULL,
              min_equivalence = unlist(unname(meq), recursive = FALSE),
              secs = as.numeric(difftime(Sys.time(), t0, units = "secs")), source_commit = SOURCE_COMMIT)
  write_rds_atomic(out, f)   # atomic: a rerun reuses this file, so a half-written one must never exist
  f
}

# ---- planted changes ------------------------------------------------------------------------
# One planted player: the series of usable games (cb_usable) to the night. The true start is drawn
# over the games with den > 0 (the games cb_start dates); the numerator from the true start on is
# multiplied by f = 1 +/- m / e (rules runs.planted).
plant_one <- function(g, s, m) {
  def <- CB_STAT_DEFS[[s]]; x <- g[[def$num]]; den <- g[[def$den]]
  pos <- which(den > 0); Gp <- length(pos)
  kmax <- min(START_MAX_BACK, Gp - START_MIN_EARLIER)
  if (kmax < START_MIN_BACK) return(list(why = "too few games with a denominator"))
  ks <- START_MIN_BACK:kmax; k_true <- ks[sample.int(length(ks), 1L)]
  dir <- if (stats::runif(1) < 0.5) 1 else -1
  start <- pos[Gp - k_true + 1L]; before <- seq_len(start - 1L); after <- start:length(x)
  e <- def$scale * sum(x[before]) / sum(den[before])
  if (e == 0) return(list(why = "zero rate before the start"))
  f_up <- 1 + m / e; f_dn <- 1 - m / e
  up_ok <- !(s == "ft_pct" && any(x[after] * f_up > den[after] + 1e-9)); dn_ok <- f_dn > 0
  flipped <- "no"
  if (dir == 1 && !up_ok) { if (dn_ok) { dir <- -1; flipped <- "down" } else return(list(why = "no possible direction")) }
  if (dir == -1 && !dn_ok) { if (up_ok) { dir <- 1; flipped <- "up" } else return(list(why = "no possible direction")) }
  fct <- if (dir == 1) f_up else f_dn
  x[after] <- x[after] * fct
  list(x = x, den = den, k_true = k_true, dir = dir, fct = fct, e = e, flipped = flipped)
}

plant_job <- function(season, seasons, m, check = FALSE) {
  f <- file.path(CACHE, sprintf("planted_%d.rds", season))
  if (file.exists(f)) return(f)
  d0 <- seasons[[as.character(season)]]; d1 <- cbs_shuffle_season(d0, 1L, season, SEED)
  r1 <- readRDS(file.path(CACHE, sprintf("shuffle1_%d.rds", season)))$rows
  nights_nc <- cbs_season_nights(d0, STEP_NC); nights <- nights_nc[seq(1L, length(nights_nc), by = 2L)]
  set.seed(cbs_season_seed(SEED, season, 4L))
  out <- list(); skipped <- list(); equiv <- NULL; t0 <- Sys.time()
  skip <- function(nt, s, n, ma, why) skipped[[length(skipped) + 1L]] <<- data.frame(season = season, night = nt, stat = s, window = n,
                                                                                  min_attempts = ma, why = why, stringsAsFactors = FALSE)
  for (nt in as.list(nights)) {
    cbs_wait_windows(WINDOWS_NORUN)
    for (vi in seq_len(nrow(VARIANTS))) {
      s <- VARIANTS$stat[vi]; n <- VARIANTS$window[vi]; ma <- VARIANTS$min_attempts[vi]; key <- VARIANTS$key[vi]; def <- CB_STAT_DEFS[[s]]
      if (is.na(m[key])) { skip(nt, s, n, ma, "no real-order median"); next }
      V <- r1[r1$night == nt & r1$stat == s & r1$window == n & (if (is.na(ma)) is.na(r1$min_attempts) else r1$min_attempts %in% ma), , drop = FALSE]
      if (!nrow(V)) next
      seed <- cbs_night_seed(SEED, nt)
      past <- cb_usable(d1, s, nt)
      pick <- V$id[sample.int(nrow(V), min(PLANTS_PER_VIEW, nrow(V)))]
      planted <- list(); series <- list()
      for (id in pick) {
        g <- past[past$id == id, , drop = FALSE]; G <- nrow(g)
        pl <- plant_one(g, s, m[[key]])
        if (!is.null(pl$why)) { skip(nt, s, n, ma, pl$why); next }
        p <- as.numeric(cb_shuffle_p(pl$x, pl$den, n, seed = seed + cb_player_seed(id, s, n)))
        r <- cb_rates(pl$x, pl$den, seq_len(G) > G - n)
        V$change[V$id == id] <- def$scale * r$change; V$p[V$id == id] <- p
        series[[id]] <- list(x = pl$x, g = g)
        planted[[id]] <- data.frame(season = season, night = nt, stat = s, window = n, min_attempts = ma, id = id, games = G,
          games_with_den = sum(pl$den > 0), true_games_since = pl$k_true, direction = pl$dir, flipped = pl$flipped, factor = pl$fct,
          size = m[[key]], earlier_before_start = pl$e, change = def$scale * r$change, p = p, stringsAsFactors = FALSE)
      }
      if (!length(planted)) next
      V$listed <- stats::p.adjust(V$p, "BH") <= BH_LEVEL
      for (id in names(planted)) {
        P <- planted[[id]]; P$listed <- V$listed[V$id == id]; P$listed_dir <- P$listed && sign(P$change) == P$direction
        P$est_games_since <- NA_integer_; P$low_back <- NA_integer_; P$high_back <- NA_integer_
        if (P$listed_dir) {
          g <- series[[id]]$g; den <- g[[def$den]]
          st <- cb_start(series[[id]]$x, den, g$date, P$direction, seed = seed + cb_player_seed(id, s, n), b = START_B)
          kd <- g$date[den > 0]; Gp <- length(kd)            # cb_start counts the games with den > 0
          P$est_games_since <- st$games_since
          P$low_back <- Gp - match(st$high_date, kd) + 1L; P$high_back <- Gp - match(st$low_date, kd) + 1L
        }
        out[[length(out) + 1L]] <- P
      }
      # Check planted_equivalence (rules): cb_test_view() itself on the planted data, once.
      if (check && is.null(equiv)) {
        dp <- d1
        for (id in names(planted)) { g <- series[[id]]$g; dp[match(paste(id, g$game_id), paste(dp$id, dp$game_id)), def$num] <- series[[id]]$x }
        w <- cb_test_view(dp, s, n, nt, seed, min_den = VARIANTS$min_den[vi])
        a <- V[order(V$id), ]; b <- w[order(w$id), ]
        same <- identical(a$id, b$id) && isTRUE(all.equal(a$p, b$p, tolerance = 0)) && identical(a$listed, b$listed)
        bad <- a; bad$p[bad$id == names(planted)[1]] <- bad$p[bad$id == names(planted)[1]] * 2    # planted error
        caught <- !(isTRUE(all.equal(bad$p, b$p, tolerance = 0)))
        equiv <- list(season = season, night = as.character(nt), stat = s, window = n, min_attempts = ma, players = nrow(b), planted = length(planted),
                      same_p_and_listed = same, planted_error_caught = caught)
      }
    }
  }
  res <- list(planted = do.call(rbind, out), skipped = if (length(skipped)) do.call(rbind, skipped) else NULL, equivalence = equiv,
              secs = as.numeric(difftime(Sys.time(), t0, units = "secs")), source_commit = SOURCE_COMMIT)
  write_rds_atomic(res, f)   # atomic: a rerun reuses this file, so a half-written one must never exist
  f
}

# ---- intervals --------------------------------------------------------------------------------
add_blocks <- function(df) { df$month <- format(as.Date(df$night), "%m"); df$season_month <- paste(df$season, df$month); df }
p90 <- function(x) unname(stats::quantile(x, 0.9, type = 7))
# Mean listed a night with season-block (95% and family level) and season-month (95%) intervals.
mean_ci <- function(x) {
  a <- cbs_boot_mean(x$listed, x$season, PROBS, N_RESAMPLE); b <- cbs_boot_mean(x$listed, x$season_month, PROBS[1:2], N_RESAMPLE)
  list(mean = mean(x$listed), season_low = a$q[1], season_high = a$q[2], family_low = a$q[3], family_high = a$q[4], season_blocks = a$blocks,
       month_low = b$q[1], month_high = b$q[2], month_blocks = b$blocks)
}
passes <- function(ci) if (FAMILY_RULE) ci$family_high <= BAR else ci$mean <= BAR
# Statistic on rows (medians of dating error): row block bootstrap, 95%.
row_ci <- function(df, block, fn) {
  ix <- split(seq_len(nrow(df)), df[[block]])
  bt <- replicate(N_RESAMPLE_DATING, fn(df[unlist(ix[sample.int(length(ix), replace = TRUE)], use.names = FALSE), , drop = FALSE]))
  list(low = unname(stats::quantile(bt, 0.025, na.rm = TRUE)), high = unname(stats::quantile(bt, 0.975, na.rm = TRUE)), blocks = length(ix))
}
with_row_ci <- function(df, fn) {
  if (!nrow(df)) return(list(estimate = NA_real_))
  a <- row_ci(df, "season", fn); b <- row_ci(df, "season_month", fn)
  list(estimate = fn(df), season_low = a$low, season_high = a$high, season_blocks = a$blocks, month_low = b$low, month_high = b$high, month_blocks = b$blocks)
}
of_variant <- function(df, vi) df[df$stat == VARIANTS$stat[vi] & df$window == VARIANTS$window[vi] &
                                   (if (is.na(VARIANTS$min_attempts[vi])) is.na(df$min_attempts) else df$min_attempts %in% VARIANTS$min_attempts[vi]), , drop = FALSE]

# ---- main -------------------------------------------------------------------------------------
main <- function() {
  cbs_refuse_in_window(WINDOWS_NORUN)
  if (!SYN && length(system("git status --porcelain --untracked-files=no", intern = TRUE))) stop("commit tracked changes first")
  dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)
  SOURCE_COMMIT <<- system("git rev-parse HEAD", intern = TRUE)
  CACHE <<- file.path(if (SYN) OUT_DIR else file.path("cache", paste0(NAME, "_study")), if (SYN) "syn" else SOURCE_COMMIT)
  dir.create(CACHE, showWarnings = FALSE, recursive = TRUE)
  t_start <- Sys.time()
  data <- if (SYN) cbs_synth_seasons(SEED) else cbs_load_seasons(RULES, SEASONS)
  S <- data$seasons; season_ids <- as.integer(names(S))
  cl <- makePSOCKcluster(N_WORKERS); on.exit(try(stopCluster(cl), silent = TRUE), add = TRUE)
  invisible(clusterEvalQ(cl, { suppressPackageStartupMessages(library(jsonlite)); source("R/atomic_write.R"); source("R/hot_players.R")
    source("R/change_board.R"); source("R/change_board_fields.R"); source("tools/change_board_study_lib.R"); NULL }))
  if (nzchar(NB)) {   # smoke only: shrink the board's shuffle counts in the workers
    nb <- as.integer(NB); clusterExport(cl, "nb", envir = environment())
    invisible(clusterEvalQ(cl, { formals(cb_shuffle_p)$b <- nb; formals(cb_shuffle_p)$b_more <- 10L * nb; NULL }))
  }
  clusterExport(cl, c("SEED", "STATS", "WINDOWS", "VARIANTS", "STEP_NC", "STEP_RP", "PLANTS_PER_VIEW", "START_MIN_BACK", "START_MAX_BACK",
                      "START_MIN_EARLIER", "BH_LEVEL", "START_B", "CACHE", "SOURCE_COMMIT", "WINDOWS_NORUN", "better_up", "run_job", "plant_one", "plant_job"))
  modes <- c("real", "shuffle1", "shuffle3", if (FIXDEN) "fixden")
  jobs <- unlist(lapply(modes, function(md) lapply(season_ids, function(s) list(season = s, mode = md))), recursive = FALSE)
  files <- parLapplyLB(cl, jobs, run_job, seasons = S)
  R <- lapply(files, readRDS); jm <- vapply(jobs, `[[`, "", "mode")
  counts <- add_blocks(do.call(rbind, lapply(R, `[[`, "counts")))
  # Tested rows kept here: every real-order row, and the rate stats' rows of the other runs (for the
  # denominator figures); the planted run reads run shuffle1's rows from its own cache file.
  rows <- add_blocks(do.call(rbind, lapply(R, function(r) { x <- r$rows; x[x$run == "real" | x$stat %in% c("usg", names(CAND)), , drop = FALSE] })))
  real_listed <- rows[rows$run == "real" & rows$listed, , drop = FALSE]
  m <- vapply(seq_len(nrow(VARIANTS)), function(vi) { x <- abs(of_variant(real_listed, vi)$change); if (length(x)) stats::median(x) else NA_real_ }, 0)
  names(m) <- VARIANTS$key
  cbs_wait_windows(WINDOWS_NORUN)
  pfiles <- parLapplyLB(cl, season_ids, function(s, seasons, m, first) plant_job(s, seasons, m, check = s == first), seasons = S, m = m, first = season_ids[1])
  stopCluster(cl)
  PL <- lapply(pfiles, readRDS)
  planted <- do.call(rbind, lapply(PL, `[[`, "planted"))
  skipped <- do.call(rbind, lapply(PL, `[[`, "skipped"))
  equiv <- Filter(Negate(is.null), lapply(PL, `[[`, "equivalence")); equiv <- if (length(equiv)) equiv[[1]] else NULL
  min_eq <- unlist(lapply(R[jm == "shuffle1"], `[[`, "min_equivalence"), recursive = FALSE)
  dating_real <- do.call(rbind, lapply(R, `[[`, "dating"))
  cbs_wait_windows(WINDOWS_NORUN)

  set.seed(SEED)                                          # rules: bootstrap seed, once
  view_table <- function(run) do.call(rbind, lapply(seq_len(nrow(VARIANTS)), function(vi) {
    x <- of_variant(counts[counts$run == run, ], vi); a <- mean_ci(x)
    data.frame(stat = VARIANTS$stat[vi], window = VARIANTS$window[vi], min_attempts = VARIANTS$min_attempts[vi], key = VARIANTS$key[vi],
               nights = nrow(x), mean = a$mean, season_low = a$season_low, season_high = a$season_high,
               family_low = a$family_low, family_high = a$family_high, month_low = a$month_low, month_high = a$month_high,
               pass_family = passes(a), nights_any = sum(x$listed > 0), share_any = mean(x$listed > 0), max = max(x$listed),
               mean_tested = mean(x$tested), nights_none_tested = sum(x$tested == 0), season_blocks = a$season_blocks, month_blocks = a$month_blocks,
               stringsAsFactors = FALSE)
  }))
  prim <- view_table("shuffle1"); chk3 <- view_table("shuffle3"); realv <- view_table("real")
  fixv <- if (FIXDEN) view_table("fixden") else NULL

  # one in ten: fixed-denominator mean on the real (28-day) nights / real mean
  if (FIXDEN) {
    rn <- unique(paste(counts$season, counts$night)[counts$run == "real"])
    fixv$paired_nights <- NA_integer_; fixv$mean_paired <- NA_real_; fixv$real_mean <- realv$mean
    for (vi in seq_len(nrow(VARIANTS))) {
      x <- of_variant(counts[counts$run == "fixden", ], vi); x <- x[paste(x$season, x$night) %in% rn, ]
      fixv$paired_nights[vi] <- nrow(x); fixv$mean_paired[vi] <- mean(x$listed)
    }
    fixv$ratio <- ifelse(fixv$real_mean > 0, fixv$mean_paired / fixv$real_mean, NA_real_)
    fixv$above_tenth <- fixv$ratio > 0.1
  }

  # shuffle3 minus shuffle1, nights paired
  k3 <- c("season", "night", "stat", "window", "min_attempts")
  c1 <- counts[counts$run == "shuffle1", ]; c3 <- counts[counts$run == "shuffle3", ]
  pair <- merge(c1[c(k3, "listed", "season_month")], c3[c(k3, "listed")], by = k3, suffixes = c("_1", "_3"))
  diff3 <- do.call(rbind, lapply(seq_len(nrow(VARIANTS)), function(vi) {
    x <- of_variant(pair, vi); x$listed <- x$listed_3 - x$listed_1; a <- mean_ci(x)
    data.frame(key = VARIANTS$key[vi], stat = VARIANTS$stat[vi], window = VARIANTS$window[vi], min_attempts = VARIANTS$min_attempts[vi],
               nights = nrow(x), diff = a$mean, season_low = a$season_low, season_high = a$season_high, month_low = a$month_low, month_high = a$month_high,
               stringsAsFactors = FALSE)
  }))
  flag3 <- any(abs(diff3$diff) > BAR)

  # each season left out: mean and family-level upper end on the remaining seasons
  loso_rows <- do.call(rbind, lapply(c("shuffle1", if (FIXDEN) "fixden"), function(run) do.call(rbind, lapply(season_ids, function(s) {
    do.call(rbind, lapply(seq_len(nrow(VARIANTS)), function(vi) {
      x <- of_variant(counts[counts$run == run & counts$season != s, ], vi)
      a <- cbs_boot_mean(x$listed, x$season, PROBS[c("hiF", "hi95")], N_RESAMPLE)
      data.frame(run = run, season_left_out = s, key = VARIANTS$key[vi], mean = mean(x$listed), family_high = a$q[1], season_high = a$q[2],
                 pass = if (FAMILY_RULE) a$q[1] <= BAR else mean(x$listed) <= BAR, stringsAsFactors = FALSE)
    }))
  }))))
  loso_by_season <- do.call(rbind, lapply(season_ids, function(s) {
    x <- loso_rows[loso_rows$run == "shuffle1" & loso_rows$season_left_out == s, ]
    data.frame(season_left_out = s, max_view_mean = max(x$mean), max_view = x$key[which.max(x$mean)], views_above_1 = sum(x$mean > BAR),
               views_failing = sum(!x$pass), failing = paste(x$key[!x$pass], collapse = ", "), stringsAsFactors = FALSE)
  }))

  # minimum rule (rules minimums.rule)
  VARIANTS$primary_pass <- prim$pass_family
  VARIANTS$fixden_pass <- if (FIXDEN) fixv$pass_family else NA
  VARIANTS$loso_pass <- vapply(VARIANTS$key, function(k) all(loso_rows$pass[loso_rows$key == k]), logical(1))
  VARIANTS$all_pass <- VARIANTS$primary_pass & (if (FIXDEN) VARIANTS$fixden_pass else TRUE) & VARIANTS$loso_pass
  minimum <- lapply(names(CAND), function(s) {
    per_window <- lapply(WINDOWS, function(n) {
      x <- VARIANTS[VARIANTS$stat == s & VARIANTS$window == n, ]
      ok <- x$min_attempts[x$all_pass]
      list(window = n, candidates = x[c("min_attempts", "min_den", "primary_pass", "fixden_pass", "loso_pass", "all_pass")],
           proposed = if (length(ok)) min(ok) else NA_real_)
    })
    pr <- vapply(per_window, `[[`, 0, "proposed")
    list(stat = s, by_window = per_window, largest_proposed = if (any(!is.na(pr))) max(pr, na.rm = TRUE) else NA_real_,
         windows_without = paste(WINDOWS[is.na(pr)], collapse = ", "))
  })
  names(minimum) <- names(CAND)

  # per view verdict (stat x window)
  view_verdicts <- do.call(rbind, lapply(STATS, function(s) do.call(rbind, lapply(WINDOWS, function(n) {
    x <- VARIANTS[VARIANTS$stat == s & VARIANTS$window == n, ]
    if (s %in% names(CAND)) {
      pr <- minimum[[s]]$by_window[[match(n, WINDOWS)]]$proposed
      data.frame(stat = s, window = n, pass = !is.na(pr), proposed_min_attempts = pr, fixden_pass = NA, loso_pass = NA, stringsAsFactors = FALSE)
    } else data.frame(stat = s, window = n, pass = x$primary_pass, proposed_min_attempts = NA_real_, fixden_pass = x$fixden_pass,
                      loso_pass = x$loso_pass, stringsAsFactors = FALSE)
  }))))

  # smallest denominators among tested player-nights (usage per window; ft/ts per candidate)
  den_rows <- rows[rows$stat %in% c("usg", names(CAND)) & rows$run %in% c("shuffle1", "fixden", "real"), , drop = FALSE]
  dens <- if (nrow(den_rows)) do.call(rbind, lapply(split(den_rows, list(den_rows$run, den_rows$stat, den_rows$window,
                                                       ifelse(is.na(den_rows$min_attempts), "none", den_rows$min_attempts)), drop = TRUE), function(x) {
    ir <- which.min(x$den_recent); ie <- which.min(x$den_earlier)
    data.frame(run = x$run[1], stat = x$stat[1], window = x$window[1], min_attempts = x$min_attempts[1], tested_rows = nrow(x),
               min_recent = x$den_recent[ir], min_recent_season = x$season[ir], min_recent_night = as.character(x$night[ir]),
               min_earlier = x$den_earlier[ie], min_earlier_season = x$season[ie], min_earlier_night = as.character(x$night[ie]),
               p01_recent = unname(stats::quantile(x$den_recent, 0.01)), p01_earlier = unname(stats::quantile(x$den_earlier, 0.01)),
               stringsAsFactors = FALSE)
  })) else NULL
  if (!is.null(dens)) rownames(dens) <- NULL

  # real order by month (all views pooled) and per view
  rc <- counts[counts$run == "real", ]
  by_month <- do.call(rbind, lapply(sort(unique(rc$month)), function(mo) {
    x <- rc$listed[rc$month == mo]
    data.frame(month = mo, view_nights = length(x), nights = length(unique(paste(rc$season, rc$night)[rc$month == mo])), median = stats::median(x),
               min = min(x), max = max(x), mean = mean(x), stringsAsFactors = FALSE)
  }))
  rc$key <- cbs_key(rc$stat, rc$window, rc$min_attempts)
  by_view_month <- stats::aggregate(listed ~ key + month, rc, function(x) c(median = stats::median(x), min = min(x), max = max(x), n = length(x)))
  by_view_month <- cbind(by_view_month[c("key", "month")], as.data.frame(by_view_month$listed))
  realv$median <- vapply(realv$key, function(k) stats::median(rc$listed[rc$key == k]), 0)
  realv$min <- vapply(realv$key, function(k) min(rc$listed[rc$key == k]), 0)
  realv$size_median <- unname(m[realv$key])
  all_zero <- all(by_view_month$median == 0)

  # planted changes: dating error, per view and pooled by group (per-36 stats, rates, all)
  planted$error <- abs(planted$est_games_since - planted$true_games_since)
  planted <- add_blocks(planted)
  planted$group <- ifelse(vapply(planted$stat, function(s) CB_STAT_DEFS[[s]]$unit, "") == "per36", "per36", "rate")
  L <- planted[planted$listed_dir, , drop = FALSE]
  pooled <- function(x, np) list(planted = np, listed = nrow(x), median_error = with_row_ci(x, function(y) stats::median(y$error)),
                                 p90_error = with_row_ci(x, function(y) p90(y$error)))
  dating_pooled <- list(all = pooled(L, nrow(planted)), per36 = pooled(L[L$group == "per36", ], sum(planted$group == "per36")),
                        rate = pooled(L[L$group == "rate", ], sum(planted$group == "rate")))
  in_range <- L$true_games_since >= L$low_back & L$true_games_since <= L$high_back
  rule_of <- function(med) if (is.na(med)) "none: no planted change was listed" else if (med <= DISPLAY_CUTS[["date"]]) "date" else if (med <= DISPLAY_CUTS[["week"]]) "week" else "month"
  dating_by_view <- do.call(rbind, lapply(seq_len(nrow(VARIANTS)), function(vi) {
    x <- of_variant(planted, vi); y <- x[x$listed_dir, ]
    med <- if (nrow(y)) stats::median(y$error) else NA_real_
    data.frame(key = VARIANTS$key[vi], stat = VARIANTS$stat[vi], window = VARIANTS$window[vi], min_attempts = VARIANTS$min_attempts[vi],
               size = unname(m[VARIANTS$key[vi]]), planted = nrow(x), listed = sum(x$listed_dir), listed_wrong_direction = sum(x$listed & !x$listed_dir),
               flipped_up = sum(x$flipped == "up"), flipped_down = sum(x$flipped == "down"),
               median_error = med, p90_error = if (nrow(y)) p90(y$error) else NA_real_, display = rule_of(med), stringsAsFactors = FALSE)
  }))
  rule <- rule_of(dating_pooled$all$median_error$estimate)
  coarser <- dating_by_view$key[dating_by_view$display %in% c("week", "month")]

  # re-run of #613's views beside its known scores (rules checks.rerun_613)
  ks <- RULES$known_scores; rerun <- NULL
  if (!is.null(RULES$views$already_passed_613) && length(ks)) {
    k_prim <- ks[[1]]$by_view; k_fix <- if (length(ks) >= 3) ks[[3]]$by_view else list()
    get_k <- function(lst, s, n, f) { h <- Filter(function(r) r$stat == s && r$window == n, lst); if (length(h)) h[[1]][[f]] else NA_real_ }
    ap <- RULES$views$already_passed_613
    rerun <- do.call(rbind, lapply(unlist(ap$stats), function(s) do.call(rbind, lapply(as.integer(unlist(ap$windows)), function(n) {
      i <- which(prim$stat == s & prim$window == n & is.na(prim$min_attempts))
      data.frame(stat = s, window = n, mean = prim$mean[i], season_high = prim$season_high[i], family_high = prim$family_high[i],
                 fixden_mean = if (FIXDEN) fixv$mean[i] else NA_real_, mean_613 = get_k(k_prim, s, n, "mean"),
                 season_high_613 = get_k(k_prim, s, n, "season_high"), fixed_minutes_mean_613 = get_k(k_fix, s, n, "mean"), stringsAsFactors = FALSE)
    }))))
  }

  secs <- vapply(R, `[[`, 0, "secs"); names(secs) <- vapply(jobs, function(j) paste(j$mode, j$season), "")
  res <- list(
    settings = list(issue = ISSUE, seed = SEED, name = NAME, seasons = season_ids, stats = STATS, windows = WINDOWS, family_size = FAMILY,
                    family_level = 1 - ALPHA_F, family_upper_quantile = unname(PROBS[["hiF"]]), family_rule = FAMILY_RULE,
                    minimum_candidates = lapply(CAND, function(x) x$attempts), no_change_every_days = STEP_NC,
                    real_and_planted_every_days = STEP_RP, plants_per_view = PLANTS_PER_VIEW, bh_level = BH_LEVEL, resamples = N_RESAMPLE,
                    dating_resamples = N_RESAMPLE_DATING, start_resamples = START_B, level = 95L, bar = BAR,
                    display_cut_date = DISPLAY_CUTS[["date"]], display_cut_week = DISPLAY_CUTS[["week"]], synthetic = SYN, workers = N_WORKERS),
    audit = list(skill_version = RULES$skill, source_commit = SOURCE_COMMIT, rules_file = RULES_JSON, run_date = as.character(Sys.Date()),
                 data_files = RULES$data_files, runtime_minutes = round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 1),
                 job_minutes = as.list(round(secs / 60, 1)), plant_minutes = round(sum(vapply(PL, `[[`, 0, "secs")) / 60, 1)),
    data_quality = data$quality,
    nights = list(no_change = sum(counts$run == "shuffle1") / nrow(VARIANTS), real = sum(counts$run == "real") / nrow(VARIANTS),
                  planted_nights = length(unique(paste(planted$season, planted$night)))),
    primary = list(by_view = prim, max_mean = max(prim$mean), max_view = prim$key[which.max(prim$mean)],
                   max_family_high = max(prim$family_high), max_season_high = max(prim$season_high), views_failing_family = sum(!prim$pass_family),
                   failing = paste(prim$key[!prim$pass_family], collapse = ", "), view_verdicts = view_verdicts,
                   views_passed = sum(view_verdicts$pass), views = nrow(view_verdicts)),
    minimums = minimum,
    checks = list(shuffle3 = list(by_view = chk3, diff_by_view = diff3, max_abs_diff = max(abs(diff3$diff)), flag = flag3),
                  season_left_out = list(by_season = loso_by_season, rows = loso_rows, worst = max(loso_by_season$max_view_mean),
                                         any_above_1 = any(loso_by_season$views_above_1 > 0), any_failing = any(loso_by_season$views_failing > 0),
                                         seasons_failing = paste(loso_by_season$season_left_out[loso_by_season$views_failing > 0], collapse = ", ")),
                  minimum_equivalence = list(cases = min_eq, n = length(min_eq), all_same = all(vapply(min_eq, `[[`, TRUE, "same")),
                                             all_caught = all(vapply(min_eq, `[[`, TRUE, "planted_error_caught"))),
                  planted_equivalence = equiv,
                  rerun_613 = rerun),
    secondary = list(
      fixed_denominator = if (FIXDEN) list(by_view = fixv, views_failing_family = sum(!fixv$pass_family), failing = paste(fixv$key[!fixv$pass_family], collapse = ", "),
                                           views_above_tenth = sum(fixv$above_tenth, na.rm = TRUE), max_mean = max(fixv$mean)) else NULL,
      denominators = dens,
      real = list(by_view = realv, by_month = by_month, nights_any_total = sum(realv$nights_any), view_nights = sum(realv$nights),
                  listed_rows = nrow(real_listed), all_months_median_zero = all_zero),
      dating = list(planted = nrow(planted), listed = nrow(L), listed_wrong_direction = sum(planted$listed & !planted$listed_dir),
                    not_listed = sum(!planted$listed), skipped = if (is.null(skipped)) list() else as.list(table(skipped$why)),
                    flipped_up = sum(planted$flipped == "up"), flipped_down = sum(planted$flipped == "down"),
                    pooled = dating_pooled, by_view = dating_by_view,
                    true_in_range = sum(in_range), true_in_range_share = mean(in_range),
                    exact = sum(L$error == 0), within_3 = sum(L$error <= 3), within_7 = sum(L$error <= 7)),
      display_rule = list(pooled = rule, views_coarser = paste(coarser, collapse = ", "), n_views_coarser = length(coarser))),
    exploratory = list(real_dating = list(listed = if (is.null(dating_real)) 0L else nrow(dating_real),
                       median_games_since = if (is.null(dating_real)) NA_real_ else stats::median(dating_real$games_since, na.rm = TRUE))),
    verdicts = list(
      primary = sprintf("%d of %d views pass", sum(view_verdicts$pass), nrow(view_verdicts)),
      failing_views = paste(paste(view_verdicts$stat, view_verdicts$window)[!view_verdicts$pass], collapse = ", "),
      shuffle3 = if (flag3) "reported: the two no-change runs differ by more than 1 a night in at least one view" else "the two no-change runs differ by 1 or less a night in every view",
      season_left_out = if (any(loso_by_season$views_failing > 0)) "a view fails without some season" else "every view still passes with any one season left out",
      display_rule = rule,
      real = if (all_zero) "nearly always zero: owner decides whether to keep the board" else "lists players on real games",
      owner = "the owner picks the shown views and the ft_pct / ts_pct minimums"))
  write_json_atomic(res, out_file("results.json"), auto_unbox = TRUE, digits = 6, na = "null", pretty = TRUE, dataframe = "rows")
  drop_blocks <- function(df) df[setdiff(names(df), c("month", "season_month"))]
  write_csv_atomic(drop_blocks(counts[order(counts$run, counts$season, counts$night, counts$stat, counts$window, counts$min_attempts), ]), out_file("nightly_counts.csv"))
  write_csv_atomic(drop_blocks(real_listed[order(real_listed$season, real_listed$night, real_listed$stat, real_listed$window,
                                                 real_listed$min_attempts, real_listed$id), ]), out_file("listed_real.csv"))
  if (!is.null(dating_real)) write_csv_atomic(dating_real, out_file("dating_real.csv"))
  write_csv_atomic(drop_blocks(planted), out_file("planted.csv"))
  cat("wrote", OUT_DIR, "in", round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 1), "min\n")
  if (SYN) { print(prim[c("key", "mean", "family_high", "pass_family")]); print(view_verdicts); cat("rule:", rule, "\n"); str(equiv) }
  invisible(res)
}

SOURCE_COMMIT <- NA_character_; CACHE <- NA_character_
with_lock(LOCK, main(), label = NAME)
