# ==============================================================================
# tools/wpa_change_board_lib.R - study-only helpers for issue 676 (win probability added on the
# Change board). Rules: docs/research/wpa_change_board_rules.json. Sourcing runs nothing.
# Needs R/hot_players.R, R/change_board.R, R/change_board_fields.R and tools/change_board_study_lib.R first.
# The two stats are added to CB_STAT_DEFS in memory only; the published board is not touched.
# ==============================================================================
WCB_STATS <- c(wpa_raw = "wpa_total", wpa_neutral = "wpa_neutral_total")
WCB_WINDOWS <- c(5L, 9L, 18L, 25L, 30L)
WCB_BOARD_WINDOWS <- c(5L, 9L, 18L)
WCB_SEED <- 676L
WCB_FIXDEN <- c(fixden = 5L, fixden_2 = 51L, fixden_3 = 52L, fixden_4 = 53L, fixden_5 = 54L)
WCB_SHUFFLE1 <- c(shuffle1 = 1L, shuffle1_2 = 11L, shuffle1_3 = 12L)
WCB_SHUFFLE3 <- c(shuffle3 = 2L)

wcb_add_stats <- function() {
  for (s in names(WCB_STATS)) CB_STAT_DEFS[[s]] <<- .cb_def(s, "per36", "up", WCB_STATS[[s]], "min", 36)
}
wcb_compile <- function(dir) Rcpp::sourceCpp("tools/wpa_change_board_shuffle.cpp", cacheDir = dir)

# One season: hp_clean_box() minutes joined to the per-game files on game id and player id. A player-game
# with minutes but no figure is dropped and counted. `not_counted`: games outside the standings (the Cup final).
wcb_load <- function(box_file, wpa_dir, not_counted = character()) {
  raw <- as.data.frame(readRDS(box_file)); d <- hp_clean_box(raw)
  d <- d[!d$game_id %in% not_counted, , drop = FALSE]
  w <- do.call(rbind, lapply(list.files(wpa_dir, "\\.json$", full.names = TRUE), function(f) {
    g <- jsonlite::fromJSON(f, simplifyVector = FALSE)
    data.frame(game_id = as.character(g$game_id), game_date = g$game_date, id = vapply(g$players, `[[`, "", "player_id"),
               wpa_total = vapply(g$players, function(p) as.numeric(p$wpa_total), 0),
               wpa_neutral_total = vapply(g$players, function(p) as.numeric(p$wpa_neutral_total), 0), stringsAsFactors = FALSE) }))
  kd <- paste(d$game_id, d$id); kw <- paste(w$game_id, w$id)
  if (anyDuplicated(kw)) stop("a player appears twice in one game file")
  m <- match(kd, kw)
  if (any(as.character(d$date) != w$game_date[m], na.rm = TRUE)) stop("game dates differ between the box scores and the game files")
  d$wpa_total <- w$wpa_total[m]; d$wpa_neutral_total <- w$wpa_neutral_total[m]
  games <- unique(d$game_id)
  list(all = d, d = wcb_order(d[!is.na(m), c("season", "game_id", "date", "id", "name", "team", "min", "wpa_total", "wpa_neutral_total")]),
       counts = list(games_box = length(games), games_with_figures = length(unique(w$game_id)), games_without = setdiff(games, w$game_id),
                     player_games_minutes = nrow(d), with_figure = sum(!is.na(m)), dropped_no_figure = sum(is.na(m)),
                     figure_without_minutes = sum(!kw %in% kd)))
}
wcb_order <- function(d) { d <- d[order(d$id, d$date, d$game_id), , drop = FALSE]; rownames(d) <- NULL; d }

# Every date with a game from the first date on which HP_MIN_LEAGUE_GAMES distinct games are played.
wcb_nights <- function(d) {
  g <- unique(d[c("game_id", "date")]); dates <- sort(unique(g$date))
  dates[cumsum(as.integer(table(factor(as.character(g$date), as.character(dates))))) >= HP_MIN_LEAGUE_GAMES]
}

# One permutation of each player's games. block 1: single games; block 3: runs of 3 games.
wcb_perm <- function(d, code, season, block = 1L) {
  set.seed(cbs_season_seed(WCB_SEED, season, code)); p <- integer(nrow(d))
  for (ix in split(seq_len(nrow(d)), d$id)) { k <- length(ix)
    p[ix] <- ix[if (block == 1L) sample.int(k) else {
      r <- split(seq_len(k), ceiling(seq_len(k) / block)); unlist(r[sample.int(length(r))], use.names = FALSE) }] }
  p
}
# Fixed denominator: the player's level never changes; games, dates and minutes keep their order. The residual is
# shuffled on a per-root-minute scale (root = FALSE: shuffled as it is), then the season total is put back.
wcb_fixed_den <- function(num, min, id, perm, root = TRUE) {
  s <- function(x) as.numeric(rowsum(x, id, reorder = FALSE)[match(id, unique(id)), 1L])
  M <- s(min); L <- s(num) / M; k <- if (root) sqrt(min) else 1
  y <- L * min + ((num - L * min) / k)[perm] * k
  y + min * (s(num) - s(y)) / M
}

# The runs of one season on the same games: a named list per run of min and both figures, aligned with d's rows.
wcb_runs <- function(d, season, full = TRUE) {
  col <- function(x) as.matrix(x[c("min", unname(WCB_STATS))])
  X <- col(d); out <- list(real = X)
  fx <- function(X, perm, root = TRUE) { for (s in WCB_STATS) X[, s] <- wcb_fixed_den(X[, s], X[, "min"], d$id, perm, root); X }
  p5 <- wcb_perm(d, WCB_FIXDEN[["fixden"]], season)
  if (!full) return(list(real = X, fixden = fx(X, p5)))
  for (r in names(WCB_FIXDEN)) out[[r]] <- fx(X, wcb_perm(d, WCB_FIXDEN[[r]], season))
  for (r in names(WCB_SHUFFLE1)) out[[r]] <- X[wcb_perm(d, WCB_SHUFFLE1[[r]], season), ]
  out$shuffle3 <- X[wcb_perm(d, WCB_SHUFFLE3[["shuffle3"]], season, 3L), ]
  out$unscaled <- fx(X, p5, root = FALSE)
  out
}

# p for every column (run) of one player's games; equals cb_shuffle_p() column by column (tests/test_wpa_change_board.R).
wcb_p <- function(num, den, n, seed, b = 2000L, b_more = 200000L, more_below = 0.01) {
  g <- nrow(num); rec <- seq_len(g) > g - n
  if (any(den <= 0) || anyNA(num) || anyNA(den)) stop("wcb_p(): figures must be known and minutes above 0")
  r <- colSums(num[rec, , drop = FALSE]) / colSums(den[rec, , drop = FALSE])
  e <- colSums(num[!rec, , drop = FALSE]) / colSums(den[!rec, , drop = FALSE])
  obs <- abs(r - e); tol <- 1e-9 * pmax(obs, abs(e), abs(r), 1e-12)
  set.seed(seed)
  p <- (1 + wcb_hits(num, den, n, b, CB_SHUFFLE_CHUNK, obs, tol)) / (1 + b)
  j <- which(p < more_below)
  if (length(j)) p[j] <- (1 + wcb_hits(num[, j, drop = FALSE], den[, j, drop = FALSE], n, b_more, CB_SHUFFLE_CHUNK, obs[j], tol[j])) / (1 + b_more)
  p
}

# All ten views of one night for every run. Eligibility, rates, seed and limit as cb_eligible() and cb_test_view().
wcb_night <- function(d, runs, through, windows = WCB_WINDOWS) {
  through <- as.Date(through); seed <- cbs_night_seed(WCB_SEED, through); past <- which(d$date <= through)
  by <- split(past, d$id[past]); rows <- list()
  for (id in names(by)) { ix <- by[[id]]; k <- length(ix)
    if (k < min(windows) + HP_USUAL_GAMES || as.integer(through - d$date[ix[k]]) > HP_ACTIVE_DAYS) next
    MIN <- vapply(runs, function(X) X[ix, "min"], numeric(k))
    for (n in windows) { if (k < n + HP_USUAL_GAMES) next
      rec <- seq_len(k) > k - n
      mr <- colMeans(MIN[rec, , drop = FALSE]); me <- colMeans(MIN[!rec, , drop = FALSE])
      ok <- which(mr >= HP_MIN_MPG & me >= HP_MIN_MPG); if (!length(ok)) next
      D <- MIN[, ok, drop = FALSE]
      for (s in names(WCB_STATS)) {
        N <- vapply(runs[ok], function(X) X[ix, WCB_STATS[[s]]], numeric(k))
        p <- wcb_p(N, D, n, seed + cb_player_seed(id, s, n))
        r <- 36 * colSums(N[rec, , drop = FALSE]) / colSums(D[rec, , drop = FALSE]); e <- 36 * colSums(N[!rec, , drop = FALSE]) / colSums(D[!rec, , drop = FALSE])
        rows[[length(rows) + 1L]] <- data.frame(run = names(runs)[ok], stat = s, n = n, id = id, games = k, change = r - e, earlier = e, recent = r,
                                                min_earlier = me[ok], min_recent = mr[ok], p = p, stringsAsFactors = FALSE)
      } } }
  if (!length(rows)) return(NULL)
  o <- do.call(rbind, rows); rownames(o) <- NULL
  o$listed <- ave(o$p, o$run, o$stat, o$n, FUN = function(p) stats::p.adjust(p, "BH")) <= CB_BH_Q
  cbind(night = through, o)
}

# The owner's rule. zero chance listings: the ratio counts as met.
wcb_pass <- function(real, chance, nights) (chance == 0 | real >= 4 * chance) & real >= 10 * nights / 53
wcb_verdict <- function(real, chance, nights, other = integer()) {
  p <- wcb_pass(real, chance, nights)
  near <- c(wcb_pass(real + 1, chance, nights), if (real > 0) wcb_pass(real - 1, chance, nights), wcb_pass(real, chance + 1, nights),
            if (chance > 0) wcb_pass(real, chance - 1, nights), if (length(other)) wcb_pass(real, other, nights))
  list(result = if (p) "pass" else "fail", borderline = any(near != p))
}

# First listing of each player in a view and direction. x: listed rows of one run.
wcb_first <- function(x) {
  x$direction <- ifelse(x$change > 0, "up", "down"); x <- x[order(x$night), , drop = FALSE]
  x[!duplicated(paste(x$stat, x$n, x$id, x$direction)), , drop = FALSE]
}
# Level over the next 5 usable games against the earlier level on the listing night. NA: under 5 later games.
wcb_held <- function(first, d, X, k = 5L) {
  if (!nrow(first)) return(cbind(first, next_level = numeric(), held = logical()))
  v <- vapply(seq_len(nrow(first)), function(i) { ix <- which(d$id == first$id[i] & d$date > first$night[i])
    if (length(ix) < k) return(NA_real_)
    ix <- ix[seq_len(k)]; 36 * sum(X[ix, WCB_STATS[[first$stat[i]]]]) / sum(X[ix, "min"]) }, 0)
  first$next_level <- v; first$held <- sign(v - first$earlier) == sign(first$change); first
}

# Made-up season for tests: 100 players, 70 games each over 140 days; `jump` moves the first 10 players late.
wcb_synth <- function(seed = 1L, season = 2099L, jump = 0, players = 100L, games = 70L) {
  set.seed(seed); start <- as.Date("2098-10-20")
  wcb_order(do.call(rbind, lapply(seq_len(players), function(i) {
    t <- (i - 1L) %% 10L; day <- 2L * seq_len(games) - (t %% 2L)
    m <- pmax(1, round(rnorm(games, runif(1, 12, 34), 5))); lev <- rnorm(1, 0, 0.0015) + if (i <= 10L) jump * (seq_len(games) > 40L) else 0
    data.frame(season = season, game_id = sprintf("%d_%d", t, seq_len(games)), date = start + day, id = as.character(9000L + i), name = paste("made up", i), team = paste0("T", t), min = m,
               wpa_total = round(lev * m + rnorm(games) * 0.022 * sqrt(m), 4), wpa_neutral_total = round(2 * lev * m + rnorm(games) * 0.045 * sqrt(m), 4), stringsAsFactors = FALSE) })))
}
