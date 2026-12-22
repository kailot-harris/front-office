# ==============================================================================
# tools/change_board_minutes_check.R - Change board fixed-minutes check (#613, rules Amendment 1)
#
# Each player keeps his real games, dates and minutes in real order; each stat's season
# total is redistributed across his games in proportion to minutes (one rmultinom draw),
# so his per-minute rate never changes. The board (cb_test_view(), unchanged) is run on
# the shuffled-season primary's nights; any listing is a role change or chance alone.
# Rules: docs/research/change_board_rules.md / .json, "Amendment 1". Fetches nothing.
#
# Usage: HP_BOX_DIR=<folder of player_box_*.rds> Rscript tools/change_board_minutes_check.R
# Smoke (made-up seasons, gitignored scratch folder): CB_SYNTHETIC=1 CB_N_BOOT=200 Rscript ...
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite); library(parallel) })
source("R/atomic_write.R"); source("R/hot_players.R"); source("R/change_board.R")

RULES <- fromJSON("docs/research/change_board_rules.json", simplifyVector = FALSE)
AM <- RULES$amendment_1; if (is.null(AM)) stop("rules Amendment 1 is not committed")
SEED <- as.integer(RULES$seed)
SEASONS <- as.integer(unlist(RULES$seasons))
STATS <- unlist(AM$stats); WINDOWS <- as.integer(unlist(AM$windows))
STEP <- as.integer(RULES$nights$no_change_every_days)       # Amendment 1: same nights as the primary
MIN_SHIFT <- as.numeric(AM$min_shift)                        # Amendment 1 secondary (b)
N_WORKERS <- as.integer(AM$compute$workers)
SYN <- identical(Sys.getenv("CB_SYNTHETIC"), "1"); NB <- Sys.getenv("CB_N_BOOT")
if (nzchar(NB) && !SYN) stop("CB_N_BOOT is for the synthetic smoke run only (set CB_SYNTHETIC=1)")
N_RESAMPLE <- if (nzchar(NB)) as.integer(NB) else as.integer(RULES$interval$resamples)
OUT_DIR <- if (SYN) "cache/change_board_minutes_smoke" else "docs/research"
dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)
if (!SYN && length(system("git status --porcelain --untracked-files=no", intern = TRUE))) stop("commit tracked changes first")
SOURCE_COMMIT <- system("git rev-parse HEAD", intern = TRUE)

load_seasons <- function() {
  box <- Sys.getenv(RULES$data_dir_env)
  files <- vapply(RULES$data_files, `[[`, "", "file"); md5 <- vapply(RULES$data_files, `[[`, "", "md5")
  p <- file.path(box, files)
  if (!all(file.exists(p))) stop("missing box scores: ", paste(files[!file.exists(p)], collapse = ", "))
  if (!identical(unname(tools::md5sum(p)), unname(md5))) stop("a box-score file differs from the rules' copy")
  out <- list()
  for (f in p) {
    raw <- as.data.frame(readRDS(f)); raw <- raw[raw$season %in% SEASONS, , drop = FALSE]   # 2026-27 dropped unread
    for (s in sort(unique(raw$season))) out[[as.character(s)]] <- hp_clean_box(raw[raw$season == s, , drop = FALSE])
  }
  if (!setequal(names(out), as.character(SEASONS))) stop("seasons missing from the box files")
  out[as.character(SEASONS)]
}
synth_seasons <- function() {   # made-up seasons: 10 teams x 8 players
  set.seed(SEED)
  mk <- function(s) {
    D0 <- as.Date(sprintf("%d-10-20", s - 1L)); rows <- list()
    for (t in 1:10) { dates <- sort(sample(D0 + 0:170, 75))
      for (j in 1:8) { play <- dates[stats::runif(75) < 0.9]; g <- length(play)
        m <- pmax(1, stats::rnorm(g, stats::runif(1, 14, 36), 4) * ifelse(seq_len(g) > g - 15 & stats::runif(1) < 0.2, 1.5, 1))
        x <- data.frame(season = s, game_id = paste0(s, "-", t, "-", play), date = play, id = sprintf("%d%02d", t, j), name = "Made-up",
                        team = paste0("T", t), position = "G", min = m, stringsAsFactors = FALSE)
        for (k in c("pts", "reb", "ast", "fg3m", "stl", "blk")) x[[k]] <- stats::rpois(g, stats::runif(1, 0.01, 0.6) * m)
        x$pra <- x$pts + x$reb + x$ast; rows[[length(rows) + 1L]] <- x } }
    d <- do.call(rbind, rows); d[order(d$id, d$date, d$game_id), ]
  }
  stats::setNames(lapply(2101:2103, mk), 2101:2103)
}

# Amendment 1 data: real minutes in real order; each stat's season total spread by minutes.
fixed_minutes <- function(d, season) {
  set.seed(SEED + 1000L * (as.integer(season) - 2000L) + 5L)
  d <- d[order(d$id, d$date, d$game_id), , drop = FALSE]; rownames(d) <- NULL
  for (ix in split(seq_len(nrow(d)), d$id)) {          # ids in sorted order
    m <- d$min[ix]
    for (s in STATS) d[[s]][ix] <- as.vector(stats::rmultinom(1L, sum(d[[s]][ix]), prob = m / sum(m)))
  }
  d
}
season_nights <- function(d, step) {
  g <- unique(d[c("game_id", "date")]); per <- table(g$date)
  first <- as.Date(names(per)[which(cumsum(as.integer(per)) >= HP_MIN_LEAGUE_GAMES)[1L]])
  seq(first, max(d$date), by = step)
}
night_seed <- function(nt) SEED + as.integer(as.Date(nt) - as.Date("2000-01-01"))

run_season <- function(season, seasons) {
  d <- fixed_minutes(seasons[[as.character(season)]], season)
  counts <- list(); rows <- list(); t0 <- Sys.time()
  for (nt in as.list(season_nights(seasons[[as.character(season)]], STEP))) for (s in STATS) for (n in WINDOWS) {
    v <- cb_test_view(d, s, n, nt, night_seed(nt))
    counts[[length(counts) + 1L]] <- data.frame(season = season, night = nt, stat = s, window = n, tested = nrow(v), listed = sum(v$listed))
    if (any(v$listed)) rows[[length(rows) + 1L]] <- cbind(data.frame(season = season, night = nt, stat = s, window = n), v[v$listed, ])
  }
  list(counts = do.call(rbind, counts), listed = if (length(rows)) do.call(rbind, rows) else NULL,
       minutes = as.numeric(difftime(Sys.time(), t0, units = "mins")))
}

boot_ci <- function(df, block, fn) {
  ix <- split(seq_len(nrow(df)), df[[block]])
  bt <- replicate(N_RESAMPLE, fn(df[unlist(ix[sample.int(length(ix), replace = TRUE)], use.names = FALSE), , drop = FALSE]))
  c(low = unname(stats::quantile(bt, 0.025)), high = unname(stats::quantile(bt, 0.975)), blocks = length(ix))
}

t_start <- Sys.time()
S <- if (SYN) synth_seasons() else load_seasons()
cl <- makePSOCKcluster(N_WORKERS)
invisible(clusterEvalQ(cl, { source("R/atomic_write.R"); source("R/hot_players.R"); source("R/change_board.R"); NULL }))
if (nzchar(NB)) { nb <- as.integer(NB); clusterExport(cl, "nb", envir = environment())
  invisible(clusterEvalQ(cl, { formals(cb_shuffle_p)$b <- nb; formals(cb_shuffle_p)$b_more <- 10L * nb; NULL })) }
clusterExport(cl, c("SEED", "STATS", "WINDOWS", "STEP", "fixed_minutes", "season_nights", "night_seed", "run_season"))
R <- parLapplyLB(cl, as.integer(names(S)), run_season, seasons = S)
stopCluster(cl)
counts <- do.call(rbind, lapply(R, `[[`, "counts")); listed <- do.call(rbind, lapply(R, `[[`, "listed"))
counts$season_month <- paste(counts$season, format(as.Date(counts$night), "%m"))

# real-games counts on the same nights (committed first-run CSV; absent in a smoke run)
real <- if (SYN) NULL else { x <- read.csv("docs/research/change_board_nightly_counts.csv", stringsAsFactors = FALSE); x[x$run == "real", ] }
set.seed(SEED)
views <- expand.grid(window = WINDOWS, stat = STATS, stringsAsFactors = FALSE)[, c("stat", "window")]
by_view <- do.call(rbind, lapply(seq_len(nrow(views)), function(i) {
  x <- counts[counts$stat == views$stat[i] & counts$window == views$window[i], ]
  mf <- function(y) mean(y$listed); a <- boot_ci(x, "season", mf); b <- boot_ci(x, "season_month", mf)
  out <- data.frame(stat = views$stat[i], window = views$window[i], nights = nrow(x), mean = mean(x$listed),
    season_low = a[["low"]], season_high = a[["high"]], season_blocks = a[["blocks"]], month_low = b[["low"]], month_high = b[["high"]], month_blocks = b[["blocks"]],
    nights_any = sum(x$listed > 0), max = max(x$listed), nights_untested = sum(x$tested == 0), stringsAsFactors = FALSE)
  if (!is.null(real)) {
    r <- real[real$stat == views$stat[i] & real$window == views$window[i], ]
    xs <- x[paste(x$season, x$night) %in% paste(r$season, r$night), ]
    out$paired_nights <- nrow(xs); out$mean_paired <- mean(xs$listed); out$real_mean <- mean(r$listed)
    out$ratio <- if (out$real_mean > 0) out$mean_paired / out$real_mean else NA_real_
  }
  out
}))
loso <- do.call(rbind, lapply(sort(unique(counts$season)), function(s) {
  mm <- stats::aggregate(listed ~ stat + window, counts[counts$season != s, ], mean)
  data.frame(season_left_out = s, max_view_mean = max(mm$listed), max_view = paste(mm$stat, mm$window)[which.max(mm$listed)], views_above_1 = sum(mm$listed > 1))
}))
pass <- all(by_view$mean <= 1)
nl <- if (is.null(listed)) 0L else nrow(listed)
shift <- if (nl) abs(listed$min_recent - listed$min_earlier) >= MIN_SHIFT else logical()
zero <- if (nl) listed$earlier36 == 0 | listed$recent36 == 0 else logical()
res <- list(
  settings = list(issue = 613L, seed = SEED, amendment = 1L, stats = STATS, windows = WINDOWS, every_days = STEP, resamples = N_RESAMPLE,
                  level = 95L, bar = 1, min_shift = MIN_SHIFT, workers = N_WORKERS, synthetic = SYN),
  audit = list(skill_version = RULES$skill, source_commit = SOURCE_COMMIT, run_date = as.character(Sys.Date()),
               runtime_minutes = round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 1),
               season_minutes = as.list(stats::setNames(round(vapply(R, `[[`, 0, "minutes"), 1), names(S)))),
  primary = list(by_view = by_view, max_mean = max(by_view$mean), max_view = paste(by_view$stat[which.max(by_view$mean)], by_view$window[which.max(by_view$mean)]),
                 max_season_high = max(by_view$season_high), view_nights = nrow(counts), nights_any_total = sum(counts$listed > 0),
                 untested_total = sum(counts$tested == 0), listed_total = sum(counts$listed), pass = pass),
  season_left_out = list(by_season = loso, worst = max(loso$max_view_mean), any_above_1 = any(loso$views_above_1 > 0)),
  secondary = list(
    ratio = if (is.null(real)) NULL else list(views_above_tenth = sum(by_view$ratio > 0.1, na.rm = TRUE), views = nrow(by_view),
                                              min = min(by_view$ratio, na.rm = TRUE), max = max(by_view$ratio, na.rm = TRUE)),
    listed_rows = list(listed = nl, minutes_shift = sum(shift), minutes_shift_share = if (nl) mean(shift) else NA_real_,
                       zero_side = sum(zero), zero_side_share = if (nl) mean(zero) else NA_real_)),
  verdicts = list(primary = if (pass) "pass: 1 or fewer listed a night in every view" else "fail: above 1 listed a night in at least one view",
                  meaning = if (pass) "a role change alone rarely gets a player listed" else "reported to the owner; any change to the board is the owner's decision"))
write_json_atomic(res, file.path(OUT_DIR, "change_board_minutes_results.json"), auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE, dataframe = "rows")
write_csv_atomic(counts[order(counts$season, counts$night, counts$stat, counts$window), setdiff(names(counts), "season_month")], file.path(OUT_DIR, "change_board_minutes_nightly_counts.csv"))
if (nl) write_csv_atomic(listed, file.path(OUT_DIR, "change_board_minutes_listed.csv"))
cat("wrote", OUT_DIR, "in", res$audit$runtime_minutes, "min\n")
if (SYN) print(by_view[c("stat", "window", "mean", "nights_any")])
