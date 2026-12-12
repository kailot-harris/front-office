# ==============================================================================
# mlb_live_wp_model.R - MLB live win-probability model (front-office#433, PAR-5)
#
# The site's own MLB live win probability (records: front-office
# docs/adr/0002-mlb-uses-its-own-live-win-probability-model.md and
# docs/adr/0003-mlb-2026-held-out-of-the-model-fit.md). Not ESPN's, not MLB's
# own win-probability feed, not Statcast's win-expectancy columns: this file
# never requests or reads any of those fields.
#
# Method
#   1. Play-by-play: MLB Stats API /api/v1/game/{gamePk}/playByPlay, filtered with
#      `fields=` to the plate-appearance result, inning, half, outs, runners and
#      score after each play. The game state before each plate appearance is the
#      state after the previous one (or the start of the half-inning).
#   2. Fit: for every base-out state (24) and each half (top = away team batting,
#      bottom = home team batting), the distribution of runs scored from that
#      state to the end of the half-inning, 0..RUNS_CAP (RUNS_CAP or more lumped).
#      These are the multinomial maximum-likelihood estimates (counts / total)
#      from complete half-innings of the fit seasons. Bottom halves of the 9th
#      and later are left out of the fit, because a walk-off cuts them short.
#   3. Table: win expectancy for every inning (1-9, and one extra-inning table),
#      half, outs, base state and score difference, by backward induction over
#      the game (Markov chain over half-innings), with the rules: the home team
#      does not bat in the 9th or later when ahead, a bottom half of the 9th or
#      later ends the game as soon as the home team leads, and a game tied after
#      9 goes to extra innings. Extra innings start with a runner on second in
#      the regular season (2020 on) and with the bases empty in the postseason,
#      so there are two tables. Extra innings repeat, so their value is solved
#      exactly (one linear equation), not cut off.
#   4. Pre-game shift (same approach as NBA and NFL): with WE the table value
#      for the state and WE0 the table value at the first pitch,
#        P(home) = Phi( Phi^-1(WE) + (Phi^-1(p_pre) - Phi^-1(WE0)) * sqrt(f) )
#      p_pre is the site's logged pre-game home win probability and f is the
#      share of regulation outs (54) still to be played, 1 at the first pitch.
#      It is the NBA/NFL formula Phi((lead + m f) / (sigma sqrt f)) with the
#      score-and-time part replaced by the fitted table: the team-strength part
#      m sqrt(f) / sigma shrinks with sqrt(f). At the first pitch P = p_pre
#      exactly. No parameter of the shift is fitted, so nothing is tuned on 2026.
#
# Seasons: the fit uses 2023-2025, the seasons with the current rules (pitch
# clock, larger bases, shift limits; the runner on second in extra innings is
# permanent). 2026 is held out (ADR 0003) and is used only for the evaluation.
#
# Usage
#   Rscript mlb_live_wp_model.R             fetch (cached), fit, export, evaluate
#   Rscript mlb_live_wp_model.R --no-fetch  use cached play-by-play only
# Writes web/public/data/live/live_wp_model.json and
# docs/live_wp_holdout_2026.json. Play-by-play caches go to
# cache/ingest/live_wp_pbp_<season>_<type>.rds, or to $MLB_LIVE_WP_PBP_DIR.
# ==============================================================================

suppressPackageStartupMessages({
  library(jsonlite)
})

if (!exists("cache_path")) source("config.R")

LWP_FIT_SEASONS      <- 2023:2025
LWP_HOLDOUT_SEASONS  <- 2026L
LWP_RUNS_CAP         <- 10L   # runs to the end of a half-inning: 0..9, and 10+
LWP_LEAD_INTERNAL    <- 40L   # internal score-difference grid for the induction
LWP_LEAD_EXPORT      <- 12L   # exported grid: home lead -12..12, clamped beyond
LWP_DIGITS           <- 5L
LWP_REGULATION_OUTS  <- 54L
LWP_MODEL_VERSION    <- "mlb-we-fit2023-2025-v1"
LWP_STATSAPI         <- "https://statsapi.mlb.com/api/v1"
LWP_POSTSEASON_TYPES <- c("F", "D", "L", "W")
LWP_PBP_FIELDS <- paste(
  "allPlays", "about", "inning", "isTopInning", "count", "outs", "result",
  "awayScore", "homeScore", "matchup", "postOnFirst", "postOnSecond",
  "postOnThird", "id", sep = ","
)
LWP_MODEL_PATH   <- file.path("web", "public", "data", "live", "live_wp_model.json")
LWP_HOLDOUT_PATH <- file.path("docs", "live_wp_holdout_2026.json")

# ------------------------------------------------------------------ fetching
lwp_pbp_cache_file <- function(season, type) {
  dir <- Sys.getenv("MLB_LIVE_WP_PBP_DIR")
  name <- sprintf("live_wp_pbp_%d_%s.rds", season, type)
  if (nzchar(dir)) {
    dir.create(dir, recursive = TRUE, showWarnings = FALSE)
    return(file.path(dir, name))
  }
  cache_path("ingest", name)
}

#' Final games of a season from the MLB Stats API schedule.
lwp_schedule <- function(season, game_types) {
  url <- sprintf(
    "%s/schedule?sportId=1&season=%d&gameType=%s&fields=dates,games,gamePk,gameType,status,abstractGameState",
    LWP_STATSAPI, season, paste(game_types, collapse = ",")
  )
  resp <- httr2::req_perform(httr2::req_retry(httr2::request(url), max_tries = 4))
  js <- httr2::resp_body_json(resp, simplifyVector = FALSE)
  rows <- list()
  for (d in js$dates) for (g in d$games) {
    rows[[length(rows) + 1L]] <- data.frame(
      game_pk = as.integer(g$gamePk), game_type = g$gameType,
      state = g$status$abstractGameState, stringsAsFactors = FALSE
    )
  }
  if (!length(rows)) return(data.frame(game_pk = integer(), game_type = character()))
  out <- do.call(rbind, rows)
  out <- out[out$state == "Final", c("game_pk", "game_type")]
  out[!duplicated(out$game_pk), , drop = FALSE]
}

#' Plate-appearance states of one game from its parsed playByPlay JSON.
#'
#' One row per plate appearance with the state before it (inning, top,
#' outs_pre, bases_pre, away_pre, home_pre) and after it. bases are a bitmask:
#' 1 = runner on first, 2 = second, 4 = third. `ghost_runner` says whether an
#' extra inning starts with a runner on second (regular season since 2020).
lwp_parse_game <- function(pbp, game_pk, ghost_runner = TRUE) {
  plays <- pbp$allPlays
  n <- length(plays)
  if (n == 0L) return(NULL)
  num <- function(x) if (is.null(x)) NA_integer_ else as.integer(x)
  inning <- vapply(plays, function(p) num(p$about$inning), integer(1))
  top <- vapply(plays, function(p) isTRUE(p$about$isTopInning), logical(1))
  outs_post <- vapply(plays, function(p) num(p$count$outs), integer(1))
  bases_post <- vapply(plays, function(p) {
    m <- p$matchup
    as.integer(!is.null(m$postOnFirst)) + 2L * as.integer(!is.null(m$postOnSecond)) +
      4L * as.integer(!is.null(m$postOnThird))
  }, integer(1))
  away_post <- vapply(plays, function(p) num(p$result$awayScore), integer(1))
  home_post <- vapply(plays, function(p) num(p$result$homeScore), integer(1))
  if (anyNA(c(inning, outs_post, away_post, home_post))) return(NULL)

  new_half <- c(TRUE, inning[-1] != inning[-n] | top[-1] != top[-n])
  lag1 <- function(x, first) c(first, x[-n])
  outs_pre <- ifelse(new_half, 0L, lag1(outs_post, 0L))
  start_bases <- if (ghost_runner) ifelse(inning >= 10L, 2L, 0L) else rep(0L, n)
  bases_pre <- ifelse(new_half, start_bases, lag1(bases_post, 0L))
  away_pre <- lag1(away_post, 0L)
  home_pre <- lag1(home_post, 0L)
  data.frame(
    game_pk = as.integer(game_pk), play = seq_len(n), inning = inning, top = top,
    outs_pre = as.integer(outs_pre), bases_pre = as.integer(bases_pre),
    away_pre = away_pre, home_pre = home_pre,
    outs_post = outs_post, bases_post = bases_post,
    away_post = away_post, home_post = home_post
  )
}

#' Fetch and parse play-by-play for a season (cached per season and game type).
lwp_fetch_season <- function(season, kind = c("regular", "postseason"), fetch = TRUE,
                             max_active = 8L) {
  kind <- match.arg(kind)
  cache_file <- lwp_pbp_cache_file(season, kind)
  have <- if (file.exists(cache_file)) readRDS(cache_file) else NULL
  if (!fetch) {
    if (is.null(have)) stop("No cached play-by-play for ", season, " ", kind, ": ", cache_file)
    return(have)
  }
  types <- if (kind == "regular") "R" else LWP_POSTSEASON_TYPES
  sched <- lwp_schedule(season, types)
  todo <- setdiff(sched$game_pk, unique(have$game_pk))
  message(sprintf("[live_wp] %d %s: %d final games, %d to fetch", season, kind,
                  nrow(sched), length(todo)))
  parsed <- if (is.null(have)) list() else list(have)
  chunks <- split(todo, ceiling(seq_along(todo) / 200))
  for (chunk in chunks) {
    reqs <- lapply(chunk, function(pk) {
      httr2::req_retry(httr2::request(sprintf("%s/game/%d/playByPlay?fields=%s",
                                              LWP_STATSAPI, pk, LWP_PBP_FIELDS)),
                       max_tries = 4)
    })
    resps <- httr2::req_perform_parallel(reqs, on_error = "continue", max_active = max_active,
                                         progress = FALSE)
    for (k in seq_along(chunk)) {
      r <- resps[[k]]
      if (inherits(r, "error") || !inherits(r, "httr2_response")) next
      js <- tryCatch(httr2::resp_body_json(r, simplifyVector = FALSE), error = function(e) NULL)
      if (is.null(js)) next
      g <- lwp_parse_game(js, chunk[k], ghost_runner = kind == "regular")
      if (!is.null(g)) {
        g$season <- as.integer(season)
        g$game_type <- sched$game_type[match(chunk[k], sched$game_pk)]
        parsed[[length(parsed) + 1L]] <- g
      }
    }
    out <- do.call(rbind, parsed)
    saveRDS(out, cache_file)
    message(sprintf("[live_wp]   %d games cached", length(unique(out$game_pk))))
  }
  out <- if (length(parsed)) do.call(rbind, parsed) else have
  saveRDS(out, cache_file)
  out
}

# ------------------------------------------------------------------ game outcomes
#' One row per game: final score, winner, last inning. Games that ended before
#' the 9th (weather) or tied are flagged and left out of fit and evaluation.
lwp_game_outcomes <- function(states) {
  last <- states[!duplicated(states$game_pk, fromLast = TRUE), ]
  max_inning <- tapply(states$inning, states$game_pk, max)
  out <- data.frame(
    game_pk = last$game_pk, home_final = last$home_post, away_final = last$away_post,
    last_inning = as.integer(max_inning[as.character(last$game_pk)])
  )
  out$home_won <- as.integer(out$home_final > out$away_final)
  out$usable <- out$last_inning >= 9L & out$home_final != out$away_final
  out
}

# ------------------------------------------------------------------ fit
#' Runs scored from each plate-appearance state to the end of its half-inning,
#' for complete half-innings only (ended on the third out). Bottom halves of
#' the 9th and later are dropped (walk-offs cut them short).
lwp_half_inning_rows <- function(states, outcomes) {
  states <- states[states$game_pk %in% outcomes$game_pk[outcomes$usable], ]
  half_id <- paste(states$game_pk, states$inning, states$top)
  last_idx <- !duplicated(half_id, fromLast = TRUE)
  ended3 <- tapply(states$outs_post[last_idx] == 3L, half_id[last_idx], any)
  bat_post <- ifelse(states$top, states$away_post, states$home_post)
  bat_pre <- ifelse(states$top, states$away_pre, states$home_pre)
  end_score <- tapply(bat_post[last_idx], half_id[last_idx], max)
  keep <- ended3[half_id] & !( !states$top & states$inning >= 9L ) & states$outs_pre < 3L
  keep[is.na(keep)] <- FALSE
  data.frame(
    top = states$top[keep],
    state = states$outs_pre[keep] * 8L + states$bases_pre[keep],
    runs = as.integer(end_score[half_id[keep]] - bat_pre[keep])
  )
}

#' Run distributions: list(top, bottom), each a 24 x (RUNS_CAP + 1) matrix,
#' row = outs * 8 + bases (+1), column = runs 0..RUNS_CAP (last = cap or more).
lwp_fit_run_distributions <- function(rows, runs_cap = LWP_RUNS_CAP, min_n = 200L) {
  fit_half <- function(r) {
    if (any(r$runs < 0L)) stop("negative runs to end of half-inning in the play-by-play")
    cnt <- matrix(0, 24, runs_cap + 1L)
    capped <- pmin(r$runs, runs_cap)
    tab <- table(factor(r$state, levels = 0:23), factor(capped, levels = 0:runs_cap))
    cnt[] <- as.numeric(tab)
    n <- rowSums(cnt)
    if (any(n < min_n)) {
      stop(sprintf("base-out state(s) with fewer than %d plate appearances: %s",
                   min_n, paste(which(n < min_n) - 1L, collapse = ", ")))
    }
    list(p = cnt / n, n = n)
  }
  t <- fit_half(rows[rows$top, ])
  b <- fit_half(rows[!rows$top, ])
  list(top = t$p, bottom = b$p, n_top = t$n, n_bottom = b$n)
}

# ------------------------------------------------------------------ table
.lwp_shift <- function(v, k) {
  n <- length(v)
  v[pmin(pmax(seq_len(n) + k, 1L), n)]
}
# Value of a half from each of the 24 states, given the value V (over the
# score grid) of whatever follows each possible number of runs. sign = +1 when
# the home team bats (lead + r), -1 when the away team bats (lead - r).
.lwp_half <- function(P, after, sign) {
  out <- matrix(0, 24, length(after))
  for (r in 0:(ncol(P) - 1L)) {
    shifted <- .lwp_shift(after, sign * r)
    out <- out + outer(P[, r + 1L], shifted)
  }
  out
}

#' Win-expectancy table (home team) for one extra-inning rule.
#'
#' Returns an array [inning 1..10, half 1..2 (top, bottom), outs 1..3,
#' bases 1..8, lead index] over the internal lead grid -L..L. Inning 10 stands
#' for every extra inning (they are identical). `extras_start_bases` is the
#' base state an extra half-inning starts from (2 = runner on second, 0 = empty).
lwp_we_table <- function(rd, extras_start_bases, L = LWP_LEAD_INTERNAL) {
  lead <- -L:L
  nL <- length(lead)
  st0 <- 1L                          # 0 outs, bases empty (row index)
  stx <- extras_start_bases + 1L     # 0 outs, extra-inning start
  tab <- array(NA_real_, c(10L, 2L, 3L, 8L, nL))
  put <- function(i, h, M) for (o in 0:2) tab[i, h, o + 1L, , ] <<- M[o * 8L + 1:8, ]

  late <- function(X) {
    # After the bottom of the 9th or any extra inning: home ahead wins, behind
    # loses, tied goes to the next extra inning (value X at lead 0).
    G <- ifelse(lead > 0, 1, ifelse(lead < 0, 0, X))
    bot <- .lwp_half(rd$bottom, G, +1)        # walk-off: any lead > 0 ends at 1
    bot_start9 <- ifelse(lead > 0, 1, bot[st0, ])
    bot_startx <- ifelse(lead > 0, 1, bot[stx, ])
    top9 <- .lwp_half(rd$top, bot_start9, -1)
    topx <- .lwp_half(rd$top, bot_startx, -1)
    list(bot = bot, top9 = top9, topx = topx, X = topx[stx, L + 1L])
  }
  a <- late(0)$X
  b <- late(1)$X - a
  X <- a / (1 - b)
  lt <- late(X)
  if (abs(lt$X - X) > 1e-10) stop("extra-inning value did not solve")
  put(10L, 1L, lt$topx); put(10L, 2L, lt$bot)
  put(9L, 1L, lt$top9); put(9L, 2L, lt$bot)

  next_top <- lt$top9[st0, ]
  for (i in 8:1) {
    bot <- .lwp_half(rd$bottom, next_top, +1)
    top <- .lwp_half(rd$top, bot[st0, ], -1)
    put(i, 1L, top); put(i, 2L, bot)
    next_top <- top[st0, ]
  }
  tab
}

#' Cut the internal grid to the exported lead range and round.
lwp_export_grid <- function(tab, L = LWP_LEAD_INTERNAL, E = LWP_LEAD_EXPORT, digits = LWP_DIGITS) {
  keep <- (L + 1L - E):(L + 1L + E)
  round(tab[, , , , keep, drop = FALSE], digits)
}

# ------------------------------------------------------------------ evaluate (R mirror of mlbLiveWp.js)
#' Table lookup for vectors of states; tab is an exported array (lead -E..E).
lwp_lookup <- function(tab, inning, top, outs, bases, lead) {
  E <- (dim(tab)[5] - 1L) %/% 2L
  i <- pmin(inning, 10L)
  h <- ifelse(top, 1L, 2L)
  d <- pmin(pmax(lead, -E), E) + E + 1L
  tab[cbind(i, h, outs + 1L, bases + 1L, d)]
}

#' Share of regulation outs still to be played (1 at the first pitch).
lwp_remaining_fraction <- function(inning, top, outs) {
  i <- pmin(inning, 9L)
  left <- (9L - i) * 6L + (3L - outs) + ifelse(top, 3L, 0L)
  left / LWP_REGULATION_OUTS
}

#' Pre-game shift: Phi(Phi^-1(WE) + (Phi^-1(p_pre) - Phi^-1(WE0)) sqrt(f)).
lwp_shifted <- function(we, we0, p_pre, f) {
  out <- stats::pnorm(stats::qnorm(we) + (stats::qnorm(p_pre) - stats::qnorm(we0)) * sqrt(f))
  out[we <= 0] <- 0
  out[we >= 1] <- 1
  out
}

.lwp_scores <- function(p, y) {
  pc <- pmin(pmax(p, 1e-6), 1 - 1e-6)
  list(brier = mean((p - y)^2), log_loss = -mean(y * log(pc) + (1 - y) * log(1 - pc)))
}

.lwp_calibration <- function(p, y, bins = 10L) {
  b <- pmin(floor(p * bins), bins - 1L)
  rows <- lapply(0:(bins - 1L), function(k) {
    sel <- b == k
    if (!any(sel)) return(NULL)
    list(bin = sprintf("%.1f-%.1f", k / bins, (k + 1) / bins), n = sum(sel),
         mean_predicted = round(mean(p[sel]), 4), observed = round(mean(y[sel]), 4))
  })
  rows <- Filter(Negate(is.null), rows)
  gaps <- vapply(rows, function(r) abs(r$mean_predicted - r$observed), numeric(1))
  ns <- vapply(rows, function(r) r$n, numeric(1))
  list(bins = rows, ece = round(sum(gaps * ns) / sum(ns), 4), max_gap = round(max(gaps), 4))
}

#' Every plate-appearance state of usable games joined to the outcome and the
#' logged pre-game probability (NA when the game has none).
lwp_eval_frame <- function(states, outcomes, pregame = NULL) {
  ok <- outcomes$game_pk[outcomes$usable]
  s <- states[states$game_pk %in% ok & states$outs_pre < 3L, ]
  s$home_won <- outcomes$home_won[match(s$game_pk, outcomes$game_pk)]
  s$lead <- s$home_pre - s$away_pre
  s$p_pre <- if (is.null(pregame)) NA_real_ else pregame$p[match(s$game_pk, pregame$game_pk)]
  s
}

#' Scores for a frame of states against one exported table.
lwp_evaluate <- function(fr, tab) {
  we <- lwp_lookup(tab, fr$inning, fr$top, fr$outs_pre, fr$bases_pre, fr$lead)
  we0 <- lwp_lookup(tab, 1L, TRUE, 0L, 0L, 0L)
  y <- fr$home_won
  res <- list(
    games = length(unique(fr$game_pk)), plate_appearances = nrow(fr),
    table_only = c(.lwp_scores(we, y), .lwp_calibration(we, y))
  )
  has_pre <- !is.na(fr$p_pre)
  if (any(has_pre)) {
    f <- lwp_remaining_fraction(fr$inning, fr$top, fr$outs_pre)
    sh <- lwp_shifted(we[has_pre], we0, fr$p_pre[has_pre], f[has_pre])
    yy <- y[has_pre]
    res$games_with_pregame <- length(unique(fr$game_pk[has_pre]))
    res$plate_appearances_with_pregame <- sum(has_pre)
    res$pregame_only <- .lwp_scores(fr$p_pre[has_pre], yy)
    res$table_only_same_games <- .lwp_scores(we[has_pre], yy)
    res$shifted <- c(.lwp_scores(sh, yy), .lwp_calibration(sh, yy))
    phase <- cut(pmin(fr$inning[has_pre], 10L), c(0, 3, 6, 9, 10),
                 labels = c("innings_1_3", "innings_4_6", "innings_7_9", "extra_innings"))
    res$by_phase <- lapply(split(seq_along(yy), phase), function(ix) {
      list(plate_appearances = length(ix),
           pregame_only_brier = round(mean((fr$p_pre[has_pre][ix] - yy[ix])^2), 4),
           table_only_brier = round(mean((we[has_pre][ix] - yy[ix])^2), 4),
           shifted_brier = round(mean((sh[ix] - yy[ix])^2), 4))
    })
    first <- fr$play[has_pre] == 1L
    res$first_pitch_max_abs_gap <- max(abs(sh[first] - fr$p_pre[has_pre][first]))
  }
  round_list <- function(x) if (is.list(x)) lapply(x, round_list) else if (is.double(x)) round(x, 4) else x
  round_list(res)
}

# ------------------------------------------------------------------ export
.lwp_nest <- function(tab) {
  d <- dim(tab)
  lapply(seq_len(d[1]), function(i) lapply(seq_len(d[2]), function(h)
    lapply(seq_len(d[3]), function(o) lapply(seq_len(d[4]), function(b) tab[i, h, o, b, ]))))
}

#' States the JS module is checked against: R's table value and shifted value.
lwp_parity_sample <- function(tabs) {
  cases <- expand.grid(inning = c(1L, 5L, 9L, 10L, 12L), top = c(TRUE, FALSE),
                       outs = c(0L, 2L), bases = c(0L, 3L, 7L), lead = c(-13L, -2L, 0L, 1L, 4L),
                       p_pre = c(0.38, 0.5432, 0.67), KEEP.OUT.ATTRS = FALSE)
  cases <- cases[seq(1L, nrow(cases), by = 13L), ]   # every 13th state keeps the file small
  out <- list()
  for (variant in names(tabs)) {
    tab <- tabs[[variant]]
    we <- lwp_lookup(tab, cases$inning, cases$top, cases$outs, cases$bases, cases$lead)
    we0 <- lwp_lookup(tab, 1L, TRUE, 0L, 0L, 0L)
    f <- lwp_remaining_fraction(cases$inning, cases$top, cases$outs)
    sh <- lwp_shifted(we, we0, cases$p_pre, f)
    for (k in seq_len(nrow(cases))) {
      out[[length(out) + 1L]] <- list(
        variant = variant, inning = cases$inning[k], half = if (cases$top[k]) "top" else "bottom",
        outs = cases$outs[k], bases = cases$bases[k], lead = cases$lead[k],
        pregame_home_prob = cases$p_pre[k], table_wp = we[k], wp = sh[k]
      )
    }
  }
  out
}

lwp_code_commit <- function() {
  x <- tryCatch(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE),
                error = function(e) "", warning = function(w) "")
  if (length(x) == 1L && nchar(x) == 40L) x else "unknown"
}

lwp_build_model <- function(rd, tabs, fit_info, holdout_summary, generated_at) {
  list(
    schema_version = 1L,
    sport = "mlb",
    model = "win_expectancy_table",
    model_version = LWP_MODEL_VERSION,
    generated_at = generated_at,
    code_commit = lwp_code_commit(),
    fit = fit_info,
    held_out_seasons = list(LWP_HOLDOUT_SEASONS),
    decisions = list("front-office docs/adr/0002-mlb-uses-its-own-live-win-probability-model.md",
                     "front-office docs/adr/0003-mlb-2026-held-out-of-the-model-fit.md"),
    encoding = list(
      table_index = "tables[variant][inning - 1][half][outs][bases][lead - lead_min]",
      innings = "1..9; index 9 (the 10th entry) is every extra inning",
      half = list("top", "bottom"),
      outs = list(0L, 1L, 2L),
      bases = "bitmask: 1 = runner on first, 2 = runner on second, 4 = runner on third",
      lead = "home runs minus away runs before the plate appearance",
      lead_min = -LWP_LEAD_EXPORT, lead_max = LWP_LEAD_EXPORT,
      lead_outside_range = "clamped to lead_min / lead_max",
      variants = list(regular_season = "extra innings start with a runner on second",
                      postseason = "extra innings start with the bases empty")
    ),
    extras_start_bases = list(regular_season = 2L, postseason = 0L),
    pregame_shift = list(
      formula = "Phi(Phi^-1(WE) + (Phi^-1(p_pre) - Phi^-1(WE0)) * sqrt(f))",
      we0 = "table value at inning 1, top, 0 outs, bases empty, lead 0",
      f = "regulation outs still to be played / regulation_outs; extra innings count the current inning's outs only",
      regulation_outs = LWP_REGULATION_OUTS,
      fitted_parameters = 0L
    ),
    holdout_2026 = holdout_summary,
    run_distributions = list(
      runs_cap = LWP_RUNS_CAP,
      row = "outs * 8 + bases",
      top = lapply(seq_len(24), function(k) round(rd$top[k, ], 6)),
      bottom = lapply(seq_len(24), function(k) round(rd$bottom[k, ], 6)),
      n_top = as.integer(rd$n_top), n_bottom = as.integer(rd$n_bottom)
    ),
    tables = lapply(tabs, .lwp_nest),
    parity_sample = lwp_parity_sample(tabs)
  )
}

# ------------------------------------------------------------------ main
run_live_wp_fit <- function(fetch = TRUE, generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")) {
  if (any(LWP_FIT_SEASONS %in% LWP_HOLDOUT_SEASONS)) stop("a held-out season is in the fit seasons")
  fit_states <- do.call(rbind, lapply(LWP_FIT_SEASONS, lwp_fetch_season, kind = "regular", fetch = fetch))
  if (any(fit_states$season %in% LWP_HOLDOUT_SEASONS)) stop("held-out season rows reached the fit")
  fit_out <- lwp_game_outcomes(fit_states)
  rows <- lwp_half_inning_rows(fit_states, fit_out)
  rd <- lwp_fit_run_distributions(rows)

  tabs <- list(
    regular_season = lwp_export_grid(lwp_we_table(rd, 2L)),
    postseason     = lwp_export_grid(lwp_we_table(rd, 0L))
  )

  fit_frame <- lwp_eval_frame(fit_states, fit_out)
  in_sample <- lwp_evaluate(fit_frame, tabs$regular_season)

  # Held-out 2026: the site's logged pre-game probabilities from the forecast ledger.
  ledger <- jsonlite::fromJSON(file.path("web", "public", "data", "forecast_ledger.json"))
  pregame <- data.frame(game_pk = as.integer(ledger$rows$game_id),
                        p = as.numeric(ledger$rows$home_win_probability),
                        kind = ledger$rows$kind)
  ho_reg <- lwp_fetch_season(LWP_HOLDOUT_SEASONS, "regular", fetch = fetch)
  ho_post <- tryCatch(lwp_fetch_season(LWP_HOLDOUT_SEASONS, "postseason", fetch = fetch),
                      error = function(e) NULL)
  ev_reg <- lwp_evaluate(lwp_eval_frame(ho_reg, lwp_game_outcomes(ho_reg), pregame), tabs$regular_season)
  ev_post <- if (!is.null(ho_post) && nrow(ho_post)) {
    lwp_evaluate(lwp_eval_frame(ho_post, lwp_game_outcomes(ho_post), pregame), tabs$postseason)
  } else NULL

  fit_info <- list(
    source = "MLB Stats API play-by-play, /api/v1/game/{gamePk}/playByPlay, plate-appearance results, runners and score only (no win-probability fields requested or read)",
    seasons = as.list(LWP_FIT_SEASONS),
    game_type = "R (regular season)",
    games = length(unique(fit_out$game_pk[fit_out$usable])),
    games_left_out = sum(!fit_out$usable),
    plate_appearances_in_fit = nrow(rows),
    method = "runs to end of half-inning by base-out state and half (multinomial MLE), then backward induction over innings",
    in_sample_2023_2025 = in_sample[c("games", "plate_appearances", "table_only")]
  )
  holdout <- list(
    season = LWP_HOLDOUT_SEASONS,
    pregame_source = "web/public/data/forecast_ledger.json home_win_probability",
    pregame_kinds = as.list(table(pregame$kind)),
    regular_season = ev_reg,
    postseason = ev_post
  )
  model <- lwp_build_model(rd, tabs, fit_info, list(
    regular_season = ev_reg[c("games", "games_with_pregame", "plate_appearances_with_pregame",
                              "pregame_only", "table_only_same_games", "first_pitch_max_abs_gap")],
    shifted_brier = ev_reg$shifted$brier, shifted_log_loss = ev_reg$shifted$log_loss,
    shifted_ece = ev_reg$shifted$ece,
    detail = LWP_HOLDOUT_PATH
  ), generated_at)

  dir.create(dirname(LWP_MODEL_PATH), recursive = TRUE, showWarnings = FALSE)
  writeLines(jsonlite::toJSON(model, auto_unbox = TRUE, digits = NA, null = "null"), LWP_MODEL_PATH)
  writeLines(jsonlite::toJSON(holdout, auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null"),
             LWP_HOLDOUT_PATH)
  message("[live_wp] wrote ", LWP_MODEL_PATH, " and ", LWP_HOLDOUT_PATH)
  invisible(list(model = model, holdout = holdout, rd = rd, tabs = tabs))
}

if (sys.nframe() == 0L) {
  args <- commandArgs(trailingOnly = TRUE)
  run_live_wp_fit(fetch = !("--no-fetch" %in% args))
}
