# ==============================================================================
# tools/change_board_study.R - Change board past-seasons check (NBA_analytics#613)
#
# Does the board stay quiet when nothing changed, what does it list on the real
# games, and how far off is its estimate of when a change began?
# Rules (committed first): docs/research/change_board_rules.md / _rules.json.
# Calls the board's own functions (R/change_board.R) unchanged. Fetches nothing.
#
# Usage (repo root):
#   HP_BOX_DIR=<folder of player_box_*.rds> Rscript tools/change_board_study.R
# Smoke run on made-up seasons only (writes to a temp folder, never docs/):
#   CB_SYNTHETIC=1 CB_N_BOOT=50 Rscript tools/change_board_study.R
# ==============================================================================
suppressPackageStartupMessages({ library(jsonlite); library(parallel) })
source("R/atomic_write.R"); source("R/hot_players.R"); source("R/change_board.R")

RULES_JSON <- "docs/research/change_board_rules.json"
RULES <- fromJSON(RULES_JSON, simplifyVector = FALSE)
SEED <- as.integer(RULES$seed)                          # rules: seed = issue 613
SEASONS <- as.integer(unlist(RULES$seasons))            # rules: nine seasons, no 2020, no 2027
STATS <- unlist(RULES$views$stats); WINDOWS <- as.integer(unlist(RULES$views$windows))
STEP_NC <- as.integer(RULES$nights$no_change_every_days)            # rules: 14
STEP_RP <- as.integer(RULES$nights$real_and_planted_every_days)     # rules: 28
PLANTS_PER_VIEW <- 3L                                   # rules: runs.planted "3 random eligible players"
START_MIN_BACK <- 3L; START_MAX_BACK <- 40L; START_MIN_EARLIER <- 10L   # rules: as cb_start() searches
BH_LEVEL <- 0.10                                        # design: BH at 10% per view, as cb_test_view()
DISPLAY_CUTS <- c(date = 3, week = 7)                   # rules: secondary display_rule
N_WORKERS <- 4L                                         # rules: at most 4 parallel R processes
SYN <- identical(Sys.getenv("CB_SYNTHETIC"), "1")
NB <- Sys.getenv("CB_N_BOOT")
if (nzchar(NB) && !SYN) stop("CB_N_BOOT is for the synthetic smoke run only (set CB_SYNTHETIC=1)")
N_RESAMPLE <- if (nzchar(NB)) as.integer(NB) else as.integer(RULES$interval$resamples)
START_B <- if (nzchar(NB)) max(20L, as.integer(NB) %/% 2L) else 1000L        # design: cb_start b = 1000
OUT_DIR <- if (SYN) "cache/change_board_smoke" else "docs/research"   # smoke: gitignored scratch folder
dir.create(OUT_DIR, showWarnings = FALSE, recursive = TRUE)

if (!SYN && length(system("git status --porcelain --untracked-files=no", intern = TRUE))) stop("commit tracked changes first")
SOURCE_COMMIT <- system("git rev-parse HEAD", intern = TRUE)
CACHE <- file.path(if (SYN) OUT_DIR else "cache/change_board_study", if (SYN) "syn" else SOURCE_COMMIT)
dir.create(CACHE, showWarnings = FALSE, recursive = TRUE)

# ---- data --------------------------------------------------------------------------------------
load_seasons <- function() {
  box <- Sys.getenv(RULES$data_dir_env)
  files <- vapply(RULES$data_files, `[[`, "", "file"); md5 <- vapply(RULES$data_files, `[[`, "", "md5")
  p <- file.path(box, files)
  if (!all(file.exists(p))) stop("missing box scores: ", paste(files[!file.exists(p)], collapse = ", "))
  got <- unname(tools::md5sum(p))
  if (!identical(got, unname(md5))) stop("a box-score file differs from the rules' copy: ", paste(files[got != md5], collapse = ", "))
  out <- list(); qual <- list()
  for (f in p) {
    raw <- as.data.frame(readRDS(f))
    raw <- raw[raw$season %in% SEASONS, , drop = FALSE]        # 2026-27 and anything else dropped unread
    for (s in sort(unique(raw$season))) {
      r <- raw[raw$season == s, , drop = FALSE]
      pass <- r$season_type %in% 2L & r$team_abbreviation %in% HP_NBA_TEAMS & r$opponent_team_abbreviation %in% HP_NBA_TEAMS &
        !(r$did_not_play %in% TRUE) & !is.na(r$minutes) & r$minutes > 0
      d <- hp_clean_box(r)
      qual[[as.character(s)]] <- list(season = s, raw_rows = nrow(r), regular_season_rows = sum(r$season_type %in% 2L),
        played_rows = sum(pass), exact_copies_dropped = sum(pass) - nrow(d), rows_kept = nrow(d),
        players = length(unique(d$id)), games = length(unique(d$game_id)),
        first_date = as.character(min(d$date)), last_date = as.character(max(d$date)),
        player_dates_twice = sum(duplicated(d[c("id", "date")])), max_minutes = max(d$min),
        negative_stats = sum(d[c("pts", "reb", "ast", "fg3m", "stl", "blk")] < 0),
        points_below_threes = sum(d$pts < 3 * d$fg3m), unnamed_rows = sum(is.na(d$name) | !nzchar(d$name)))
      out[[as.character(s)]] <- d
    }
  }
  if (!setequal(names(out), as.character(SEASONS))) stop("seasons missing from the box files")
  list(seasons = out[as.character(SEASONS)], quality = unname(qual[as.character(SEASONS)]))
}

# Made-up seasons for the smoke run: 10 teams x 8 players; in "real" order 15% of players change.
synth_seasons <- function() {
  set.seed(SEED)
  mk <- function(s) {
    D0 <- as.Date(sprintf("%d-10-20", s - 1L)); rows <- list()
    for (t in 1:10) {
      dates <- sort(sample(D0 + 0:170, 75))
      for (j in 1:8) {
        play <- dates[stats::runif(75) < 0.9]; g <- length(play)
        mu <- stats::runif(1, 14, 36); m <- pmax(1, stats::rnorm(g, mu, 4)); rate <- stats::runif(6, 0.01, 0.6)
        jump <- if (stats::runif(1) < 0.15) c(rep(1, g - 15L), rep(1.6, 15L)) else rep(1, g)
        st <- vapply(rate, function(x) stats::rpois(g, x * m * jump), numeric(g))
        rows[[length(rows) + 1L]] <- data.frame(season = s, game_id = paste0(s, "-", t, "-", play), date = play,
          id = sprintf("%d%02d", t, j), name = sprintf("Made-up %d-%d", t, j), team = paste0("T", t), position = "G", min = m,
          pts = st[, 1], reb = st[, 2], ast = st[, 3], fg3m = pmin(st[, 4], st[, 1] %/% 3), stl = st[, 5], blk = st[, 6], stringsAsFactors = FALSE)
      }
    }
    d <- do.call(rbind, rows); d$pra <- d$pts + d$reb + d$ast
    d[order(d$season, d$id, d$date, d$game_id), , drop = FALSE]
  }
  ss <- c(2101L, 2102L, 2103L)
  list(seasons = stats::setNames(lapply(ss, mk), ss), quality = list())
}

# ---- nights, shuffles, seeds ------------------------------------------------------------------
season_nights <- function(d, step) {
  g <- unique(d[c("game_id", "date")]); per <- table(g$date)
  first <- as.Date(names(per)[which(cumsum(as.integer(per)) >= HP_MIN_LEAGUE_GAMES)[1L]])
  seq(first, max(d$date), by = step)
}
night_seed <- function(nt) SEED + as.integer(as.Date(nt) - as.Date("2000-01-01"))
order_seed <- function(season, run) SEED + 1000L * (as.integer(season) - 2000L) + as.integer(run)

# run 1: single games shuffled; run 2: runs of 3 games shuffled. Dates, ids, teams stay put;
# minutes and every stat move together.
shuffle_season <- function(d, run, season) {
  set.seed(order_seed(season, run))
  cols <- c("min", "pts", "reb", "ast", "fg3m", "stl", "blk", "pra")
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

player_games <- function(d, id, nt) {
  g <- d[d$id == id & d$date <= nt, , drop = FALSE]
  g[order(g$date, g$game_id), , drop = FALSE]
}

# ---- one season, one run ----------------------------------------------------------------------
run_job <- function(job, seasons) {
  season <- job$season; mode <- job$mode
  f <- file.path(CACHE, sprintf("%s_%d.rds", mode, season))
  if (file.exists(f)) return(f)
  d0 <- seasons[[as.character(season)]]
  d <- switch(mode, real = d0, shuffle1 = shuffle_season(d0, 1L, season), shuffle3 = shuffle_season(d0, 2L, season))
  nights_nc <- season_nights(d0, STEP_NC)
  nights <- if (mode == "real") nights_nc[seq(1L, length(nights_nc), by = 2L)] else nights_nc
  log <- file.path(CACHE, sprintf("%s_%d.log", mode, season))
  counts <- list(); rows <- list(); dating <- list(); t0 <- Sys.time()
  for (i in seq_along(nights)) {
    nt <- nights[i]; seed <- night_seed(nt)
    for (s in STATS) for (n in WINDOWS) {
      v <- cb_test_view(d, s, n, nt, seed)
      counts[[length(counts) + 1L]] <- data.frame(run = mode, season = season, night = nt, stat = s, window = n,
        tested = nrow(v), listed = sum(v$listed), improved = sum(v$listed & v$change36 > 0), slumped = sum(v$listed & v$change36 < 0))
      if (nrow(v)) rows[[length(rows) + 1L]] <- cbind(data.frame(run = mode, season = season, night = nt, stat = s, window = n, stringsAsFactors = FALSE), v)
      if (mode == "real") for (id in v$id[v$listed]) {
        g <- player_games(d, id, nt); ch <- v$change36[v$id == id]
        st <- cb_start(g[[s]], g$min, g$date, sign(ch), seed = seed + cb_player_seed(id, s, n), b = START_B)
        dating[[length(dating) + 1L]] <- data.frame(season = season, night = nt, stat = s, window = n, id = id,
          name = utils::tail(g$name, 1), team = utils::tail(g$team, 1), games = nrow(g),
          start_date = st$start_date, low_date = st$low_date, high_date = st$high_date, games_since = st$games_since, n_used = st$n_used, stringsAsFactors = FALSE)
      }
    }
    cat(sprintf("%s %s %d %s night %d/%d %.0fs\n", format(Sys.time(), "%H:%M:%S"), mode, season, format(nt), i, length(nights),
                as.numeric(difftime(Sys.time(), t0, units = "secs"))), file = log, append = TRUE)
  }
  out <- list(counts = do.call(rbind, counts), rows = do.call(rbind, rows), dating = if (length(dating)) do.call(rbind, dating) else NULL,
              secs = as.numeric(difftime(Sys.time(), t0, units = "secs")), source_commit = SOURCE_COMMIT)
  saveRDS(out, f)
  f
}

# ---- planted changes (run 4) ------------------------------------------------------------------
plant_job <- function(season, seasons, m, check = FALSE) {
  f <- file.path(CACHE, sprintf("planted_%d.rds", season))
  if (file.exists(f)) return(f)
  d0 <- seasons[[as.character(season)]]; d1 <- shuffle_season(d0, 1L, season)
  r1 <- readRDS(file.path(CACHE, sprintf("shuffle1_%d.rds", season)))$rows
  nights_nc <- season_nights(d0, STEP_NC); nights <- nights_nc[seq(1L, length(nights_nc), by = 2L)]
  set.seed(order_seed(season, 4L))
  out <- list(); skipped <- list(); equiv <- NULL; t0 <- Sys.time()
  for (nt in as.list(nights)) for (s in STATS) for (n in WINDOWS) {
    key <- paste(s, n, sep = "_")
    if (is.na(m[key])) { skipped[[length(skipped) + 1L]] <- data.frame(season = season, night = nt, stat = s, window = n, why = "no real-order median"); next }
    V <- r1[r1$night == nt & r1$stat == s & r1$window == n, , drop = FALSE]
    if (!nrow(V)) next
    seed <- night_seed(nt)
    pick <- V$id[sample.int(nrow(V), min(PLANTS_PER_VIEW, nrow(V)))]
    planted <- list(); series <- list()
    for (id in pick) {
      g <- player_games(d1, id, nt); G <- nrow(g)
      kmax <- min(START_MAX_BACK, G - START_MIN_EARLIER)
      ks <- START_MIN_BACK:kmax; k_true <- ks[sample.int(length(ks), 1L)]
      dir <- if (stats::runif(1) < 0.5) 1 else -1
      before <- seq_len(G - k_true); e <- 36 * sum(g[[s]][before]) / sum(g$min[before])
      if (e == 0) { skipped[[length(skipped) + 1L]] <- data.frame(season = season, night = nt, stat = s, window = n, why = "zero rate before the start"); next }
      fct <- 1 + dir * m[[key]] / e; flipped <- FALSE
      if (fct <= 0) { dir <- 1; fct <- 1 + m[[key]] / e; flipped <- TRUE }
      x <- g[[s]]; after <- (G - k_true + 1L):G; x[after] <- x[after] * fct
      p <- as.numeric(cb_shuffle_p(x, g$min, n, seed = seed + cb_player_seed(id, s, n)))
      r <- cb_rates(x, g$min, seq_len(G) > G - n)
      V$change36[V$id == id] <- 36 * r$change; V$p[V$id == id] <- p
      series[[id]] <- list(x = x, g = g)
      planted[[id]] <- data.frame(season = season, night = nt, stat = s, window = n, id = id, games = G, true_games_since = k_true,
        direction = dir, flipped_up = flipped, factor = fct, size36 = m[[key]], earlier36_before_start = e, change36 = 36 * r$change, p = p, stringsAsFactors = FALSE)
    }
    if (!length(planted)) next
    V$listed <- stats::p.adjust(V$p, "BH") <= BH_LEVEL
    for (id in names(planted)) {
      P <- planted[[id]]; P$listed <- V$listed[V$id == id]; P$listed_dir <- P$listed && sign(P$change36) == P$direction
      P$est_games_since <- NA_integer_; P$low_back <- NA_integer_; P$high_back <- NA_integer_
      if (P$listed_dir) {
        g <- series[[id]]$g; G <- nrow(g)
        st <- cb_start(series[[id]]$x, g$min, g$date, P$direction, seed = seed + cb_player_seed(id, s, n), b = START_B)
        P$est_games_since <- st$games_since
        P$low_back <- G - match(st$high_date, g$date) + 1L; P$high_back <- G - match(st$low_date, g$date) + 1L
      }
      out[[length(out) + 1L]] <- P
    }
    # Check planted_equivalence (rules): cb_test_view() itself on the planted data, once.
    if (check && is.null(equiv)) {
      dp <- d1
      for (id in names(planted)) { g <- series[[id]]$g; dp[match(paste(id, g$game_id), paste(dp$id, dp$game_id)), s] <- series[[id]]$x }
      w <- cb_test_view(dp, s, n, nt, seed)
      a <- V[order(V$id), ]; b <- w[order(w$id), ]
      same <- identical(a$id, b$id) && isTRUE(all.equal(a$p, b$p, tolerance = 0)) && identical(a$listed, b$listed)
      bad <- a; bad$p[bad$id == names(planted)[1]] <- bad$p[bad$id == names(planted)[1]] * 2    # planted error
      caught <- !(isTRUE(all.equal(bad$p, b$p, tolerance = 0)))
      equiv <- list(season = season, night = as.character(nt), stat = s, window = n, players = nrow(b), planted = length(planted),
                    same_p_and_listed = same, planted_error_caught = caught)
    }
  }
  res <- list(planted = do.call(rbind, out), skipped = if (length(skipped)) do.call(rbind, skipped) else NULL, equivalence = equiv,
              secs = as.numeric(difftime(Sys.time(), t0, units = "secs")), source_commit = SOURCE_COMMIT)
  saveRDS(res, f)
  f
}

# ---- intervals --------------------------------------------------------------------------------
# Block bootstrap: resample blocks of rows with replacement; stat_fn on the stacked rows.
boot_ci <- function(df, block, stat_fn) {
  ix <- split(seq_len(nrow(df)), df[[block]])
  bt <- replicate(N_RESAMPLE, stat_fn(df[unlist(ix[sample.int(length(ix), replace = TRUE)], use.names = FALSE), , drop = FALSE]))
  list(low = unname(stats::quantile(bt, 0.025, na.rm = TRUE)), high = unname(stats::quantile(bt, 0.975, na.rm = TRUE)), blocks = length(ix))
}
with_ci <- function(df, stat_fn) {
  a <- boot_ci(df, "season", stat_fn); b <- boot_ci(df, "season_month", stat_fn)
  list(estimate = stat_fn(df), season_low = a$low, season_high = a$high, season_blocks = a$blocks,
       month_low = b$low, month_high = b$high, month_blocks = b$blocks)
}
add_blocks <- function(df) { df$month <- format(as.Date(df$night), "%m"); df$season_month <- paste(df$season, df$month); df }
p90 <- function(x) unname(stats::quantile(x, 0.9, type = 7))

# ---- main -------------------------------------------------------------------------------------
t_start <- Sys.time()
data <- if (SYN) synth_seasons() else load_seasons()
S <- data$seasons; season_ids <- as.integer(names(S))
cl <- makePSOCKcluster(N_WORKERS)
invisible(clusterEvalQ(cl, { suppressPackageStartupMessages(library(jsonlite)); source("R/atomic_write.R"); source("R/hot_players.R"); source("R/change_board.R"); NULL }))
if (nzchar(NB)) {   # smoke only: shrink the board's shuffle counts in the workers
  nb <- as.integer(NB); clusterExport(cl, "nb", envir = environment())
  invisible(clusterEvalQ(cl, { formals(cb_shuffle_p)$b <- nb; formals(cb_shuffle_p)$b_more <- 10L * nb; NULL }))
}
clusterExport(cl, c("SEED", "STATS", "WINDOWS", "STEP_NC", "STEP_RP", "PLANTS_PER_VIEW", "START_MIN_BACK", "START_MAX_BACK", "START_MIN_EARLIER",
                    "BH_LEVEL", "START_B", "CACHE", "SOURCE_COMMIT", "season_nights", "night_seed", "order_seed", "shuffle_season",
                    "player_games", "run_job", "plant_job"))
jobs <- c(lapply(season_ids, function(s) list(season = s, mode = "real")),
          lapply(season_ids, function(s) list(season = s, mode = "shuffle1")),
          lapply(season_ids, function(s) list(season = s, mode = "shuffle3")))
files <- parLapplyLB(cl, jobs, run_job, seasons = S)
R <- lapply(files, readRDS)
counts <- add_blocks(do.call(rbind, lapply(R, `[[`, "counts")))
real_rows <- do.call(rbind, lapply(R[vapply(jobs, `[[`, "", "mode") == "real"], `[[`, "rows"))
real_listed <- real_rows[real_rows$listed, , drop = FALSE]
m <- vapply(STATS, function(s) vapply(WINDOWS, function(n) {
  x <- abs(real_listed$change36[real_listed$stat == s & real_listed$window == n]); if (length(x)) stats::median(x) else NA_real_ }, 0), numeric(length(WINDOWS)))
m <- stats::setNames(as.vector(m), as.vector(outer(WINDOWS, STATS, function(n, s) paste(s, n, sep = "_"))))
pfiles <- parLapplyLB(cl, season_ids, function(s, seasons, m, first) plant_job(s, seasons, m, check = s == first), seasons = S, m = m, first = season_ids[1])
stopCluster(cl)
PL <- lapply(pfiles, readRDS)
planted <- do.call(rbind, lapply(PL, `[[`, "planted"))
skipped <- do.call(rbind, lapply(PL, `[[`, "skipped"))
equiv <- Filter(Negate(is.null), lapply(PL, `[[`, "equivalence"))[[1]]
dating_real <- do.call(rbind, lapply(R, `[[`, "dating"))

set.seed(SEED)
views <- expand.grid(window = WINDOWS, stat = STATS, stringsAsFactors = FALSE)[, c("stat", "window")]
mean_listed <- function(x) mean(x$listed)
any_listed <- function(x) mean(x$listed > 0)
view_table <- function(run) do.call(rbind, lapply(seq_len(nrow(views)), function(i) {
  x <- counts[counts$run == run & counts$stat == views$stat[i] & counts$window == views$window[i], ]
  a <- with_ci(x, mean_listed); b <- with_ci(x, any_listed)
  data.frame(stat = views$stat[i], window = views$window[i], nights = nrow(x), mean = a$estimate, season_low = a$season_low, season_high = a$season_high,
             month_low = a$month_low, month_high = a$month_high, nights_any = sum(x$listed > 0), share_any = b$estimate,
             share_season_low = b$season_low, share_season_high = b$season_high, max = max(x$listed), mean_tested = mean(x$tested),
             season_blocks = a$season_blocks, month_blocks = a$month_blocks, stringsAsFactors = FALSE)
}))
prim <- view_table("shuffle1"); chk3 <- view_table("shuffle3"); realv <- view_table("real")
pass <- all(prim$mean <= 1)

# shuffle3 minus shuffle1, nights paired
pair <- merge(counts[counts$run == "shuffle1", c("season", "night", "stat", "window", "listed", "season_month")],
              counts[counts$run == "shuffle3", c("season", "night", "stat", "window", "listed")], by = c("season", "night", "stat", "window"), suffixes = c("_1", "_3"))
diff3 <- do.call(rbind, lapply(seq_len(nrow(views)), function(i) {
  x <- pair[pair$stat == views$stat[i] & pair$window == views$window[i], ]
  a <- with_ci(x, function(y) mean(y$listed_3 - y$listed_1))
  data.frame(stat = views$stat[i], window = views$window[i], nights = nrow(x), diff = a$estimate, season_low = a$season_low, season_high = a$season_high,
             month_low = a$month_low, month_high = a$month_high, stringsAsFactors = FALSE)
}))
flag3 <- any(abs(diff3$diff) > 1)

# each season left out
loso <- do.call(rbind, lapply(season_ids, function(s) {
  x <- counts[counts$run == "shuffle1" & counts$season != s, ]
  mm <- stats::aggregate(listed ~ stat + window, x, mean)
  data.frame(season_left_out = s, max_view_mean = max(mm$listed), max_view = paste(mm$stat, mm$window)[which.max(mm$listed)],
             views_above_1 = sum(mm$listed > 1), stringsAsFactors = FALSE)
}))

# real order by month (all views pooled) and per view
rc <- counts[counts$run == "real", ]
by_month <- do.call(rbind, lapply(sort(unique(rc$month)), function(mo) {
  x <- rc$listed[rc$month == mo]
  data.frame(month = mo, view_nights = length(x), nights = length(unique(paste(rc$season, rc$night)[rc$month == mo])), median = stats::median(x),
             min = min(x), max = max(x), mean = mean(x), stringsAsFactors = FALSE)
}))
by_view_month <- stats::aggregate(listed ~ stat + window + month, rc, function(x) c(median = stats::median(x), min = min(x), max = max(x), n = length(x)))
by_view_month <- cbind(by_view_month[c("stat", "window", "month")], as.data.frame(by_view_month$listed))
realv$median <- vapply(seq_len(nrow(views)), function(i) stats::median(rc$listed[rc$stat == views$stat[i] & rc$window == views$window[i]]), 0)
realv$min <- vapply(seq_len(nrow(views)), function(i) min(rc$listed[rc$stat == views$stat[i] & rc$window == views$window[i]]), 0)
realv$size36_median <- unname(m[paste(realv$stat, realv$window, sep = "_")])
all_zero <- all(by_view_month$median == 0)

# planted changes: dating error
planted$error <- abs(planted$est_games_since - planted$true_games_since)
planted <- add_blocks(planted)
L <- planted[planted$listed_dir, , drop = FALSE]
med_err <- with_ci(L, function(x) stats::median(x$error)); p90_err <- with_ci(L, function(x) p90(x$error))
in_range <- L$true_games_since >= L$low_back & L$true_games_since <= L$high_back
dating_by_view <- do.call(rbind, lapply(seq_len(nrow(views)), function(i) {
  x <- planted[planted$stat == views$stat[i] & planted$window == views$window[i], ]; y <- x[x$listed_dir, ]
  data.frame(stat = views$stat[i], window = views$window[i], size36 = unname(m[paste(views$stat[i], views$window[i], sep = "_")]), planted = nrow(x),
             listed = sum(x$listed_dir), listed_wrong_direction = sum(x$listed & !x$listed_dir),
             median_error = if (nrow(y)) stats::median(y$error) else NA_real_, p90_error = if (nrow(y)) p90(y$error) else NA_real_, stringsAsFactors = FALSE)
}))
rule <- if (!nrow(L) || is.na(med_err$estimate)) "none: no planted change was listed" else if (med_err$estimate <= DISPLAY_CUTS[["date"]]) "date" else if (med_err$estimate <= DISPLAY_CUTS[["week"]]) "week" else "month"

# exploratory: listed by chance relative to listed on real games, per view
explore <- data.frame(stat = prim$stat, window = prim$window, no_change_mean = prim$mean, real_mean = realv$mean,
                      ratio = ifelse(realv$mean > 0, prim$mean / realv$mean, NA_real_), stringsAsFactors = FALSE)

secs <- vapply(R, `[[`, 0, "secs"); names(secs) <- vapply(jobs, function(j) paste(j$mode, j$season), "")
res <- list(
  settings = list(issue = 613L, seed = SEED, seasons = season_ids, stats = STATS, windows = WINDOWS, no_change_every_days = STEP_NC,
                  real_and_planted_every_days = STEP_RP, plants_per_view = PLANTS_PER_VIEW, bh_level = BH_LEVEL, resamples = N_RESAMPLE,
                  start_resamples = START_B, level = 95L, bar = 1, display_cut_date = DISPLAY_CUTS[["date"]], display_cut_week = DISPLAY_CUTS[["week"]],
                  synthetic = SYN, workers = N_WORKERS),
  audit = list(skill_version = RULES$skill, source_commit = SOURCE_COMMIT, rules_file = RULES_JSON, run_date = as.character(Sys.Date()),
               data_files = RULES$data_files, runtime_minutes = round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 1),
               job_minutes = as.list(round(secs / 60, 1)), plant_minutes = round(sum(vapply(PL, `[[`, 0, "secs")) / 60, 1)),
  data_quality = data$quality,
  nights = list(no_change = sum(counts$run == "shuffle1") / nrow(views), real = sum(counts$run == "real") / nrow(views),
                planted_nights = length(unique(paste(planted$season, planted$night)))),
  primary = list(by_view = prim, max_mean = max(prim$mean), max_view = paste(prim$stat[which.max(prim$mean)], prim$window[which.max(prim$mean)]),
                 max_season_high = max(prim$season_high), views_above_bar = sum(prim$mean > 1), nights_any_total = sum(prim$nights_any), view_nights = sum(prim$nights),
                 pass = pass),
  checks = list(shuffle3 = list(by_view = chk3, diff_by_view = diff3, max_abs_diff = max(abs(diff3$diff)), flag = flag3),
                season_left_out = list(by_season = loso, worst = max(loso$max_view_mean), any_above_1 = any(loso$views_above_1 > 0),
                                       seasons_above = paste(loso$season_left_out[loso$views_above_1 > 0], collapse = ", ")),
                planted_equivalence = equiv),
  secondary = list(real = list(by_view = realv, by_month = by_month, nights_any_total = sum(realv$nights_any), view_nights = sum(realv$nights),
                               listed_rows = nrow(real_listed), all_months_median_zero = all_zero),
                   dating = list(planted = nrow(planted), listed = nrow(L), listed_wrong_direction = sum(planted$listed & !planted$listed_dir),
                                 not_listed = sum(!planted$listed), skipped_zero_rate = sum(skipped$why == "zero rate before the start"),
                                 skipped_no_median = sum(skipped$why == "no real-order median"), flipped_up = sum(planted$flipped_up),
                                 median_error = med_err, p90_error = p90_err, by_view = dating_by_view,
                                 true_in_range = sum(in_range), true_in_range_share = mean(in_range),
                                 exact = sum(L$error == 0), within_3 = sum(L$error <= 3), within_7 = sum(L$error <= 7)),
                   display_rule = rule),
  exploratory = list(chance_vs_real = explore, real_dating = list(listed = if (is.null(dating_real)) 0L else nrow(dating_real),
                     median_games_since = if (is.null(dating_real)) NA_real_ else stats::median(dating_real$games_since, na.rm = TRUE))),
  verdicts = list(
    primary = if (pass) "pass: 1 or fewer listed a night in every view" else "fail: above 1 listed a night in at least one view",
    study = if (pass) "show (launch when the owner agrees)" else "do not show until the owner decides",
    shuffle3 = if (flag3) "reported: the two no-change runs differ by more than 1 a night in at least one view" else "the two no-change runs differ by 1 or less a night in every view",
    season_left_out = if (any(loso$views_above_1 > 0)) "a view moves above 1 without some season" else "every view stays at or under 1 with any one season left out",
    display_rule = rule,
    real = if (all_zero) "nearly always zero: owner decides whether to keep the board" else "lists players on real games"))
write_json_atomic(res, file.path(OUT_DIR, "change_board_results.json"), auto_unbox = TRUE, digits = 4, na = "null", pretty = TRUE, dataframe = "rows")
write_csv_atomic(counts[order(counts$run, counts$season, counts$night, counts$stat, counts$window), ], file.path(OUT_DIR, "change_board_nightly_counts.csv"))
write_csv_atomic(real_listed[order(real_listed$season, real_listed$night, real_listed$stat, real_listed$window, real_listed$id), ], file.path(OUT_DIR, "change_board_listed_real.csv"))
if (!is.null(dating_real)) write_csv_atomic(dating_real, file.path(OUT_DIR, "change_board_dating_real.csv"))
write_csv_atomic(planted, file.path(OUT_DIR, "change_board_planted.csv"))
cat("wrote", OUT_DIR, "in", round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 1), "min\n")
if (SYN) { print(prim[c("stat", "window", "mean", "nights_any")]); print(dating_by_view); cat("rule:", rule, "\n"); str(equiv) }
