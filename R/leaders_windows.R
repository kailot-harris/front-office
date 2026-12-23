# ==============================================================================
# R/leaders_windows.R - Last 5 / 9 / 18 game windows on the league leaders cards
#
# Folds the retired Hot Players board into the leaders panel (owner,
# 2026-12-22). Six per-game stats get a card per window, computed exactly as
# the Hot Players board computed them (R/hot_players.R), so its reliability
# study (docs/research/hot_players_reliability.json) still applies:
#   - games: Hot Players cleaning (regular season, both teams NBA, minutes > 0,
#     a player listed twice under two ids kept once);
#   - qualifying: at least n games this season, 15+ minutes a game over the
#     last n, and a game in the 14 days to the through date;
#   - percentile and z over the window's own qualifying pool, on the scale the
#     study chose (`scales`), rounded as hp_score() does;
#   - ranked / early read / hidden, and every figure in a note, read from the
#     reliability file at build time, never typed here.
# Windows open after HP_MIN_LEAGUE_GAMES league games.
# Design: docs/superpowers/specs/2026-12-22-leaders-windows-design.md.
#
# Pure functions; sources nothing. Loaded by build_player_leaders.R after
# R/standard_scores.R, R/hot_players.R and R/leaders_filters.R; uses at call
# time pl_norm_abbr, pl_rank_rows and pl_card_views. Base R only.
# ==============================================================================

LW_STATS <- c("pts", "fg3m", "ast", "reb", "stl", "blk")
LW_RECENT_FIELDS <- c("game_id", "game_date", "player_id", "team", "opp", "min", LW_STATS)
LW_MAX_BYTES <- 1572864   # 1.5 MB: the whole player_leaders.json (owner limit)

# The other team in the same game_id; NA unless the game has exactly two teams.
lw_opponents <- function(g) {
  if (!nrow(g)) return(character(0))
  tm <- tapply(as.character(g$team), as.character(g$game_id), function(x) sort(unique(x[!is.na(x)])), simplify = FALSE)
  two <- vapply(tm, length, 0L) == 2L
  a <- vapply(tm, function(x) if (length(x) == 2L) x[1] else NA_character_, "")
  b <- vapply(tm, function(x) if (length(x) == 2L) x[2] else NA_character_, "")
  k <- as.character(g$game_id)
  out <- ifelse(g$team == a[k], b[k], a[k])
  out[!two[k] | is.na(g$team)] <- NA_character_
  unname(out)
}

# Leaders game rows (pl_game_rows_from_box() or pl_game_rows_from_espn()) put
# through hp_clean_box()'s rules: both teams NBA (HP_NBA_TEAMS in site codes),
# minutes above 0, an exact copy of a player under a second id dropped (the
# lower id stays; a differing pair stops), no missing stats, one row per
# player-game. Adds `opp` when absent. Ordered by player, date, game.
lw_clean_rows <- function(g) {
  g <- as.data.frame(g, stringsAsFactors = FALSE)
  if (!("opp" %in% names(g))) g$opp <- lw_opponents(g)
  nba <- pl_norm_abbr(HP_NBA_TEAMS)
  d <- g[g$team %in% nba & g$opp %in% nba & !is.na(g$min) & g$min > 0, , drop = FALSE]
  num <- c("min", LW_STATS)
  d <- d[order(d$game_id, d$team, d$player, suppressWarnings(as.numeric(d$player_id))), , drop = FALSE]
  named <- !is.na(d$player) & nzchar(d$player)
  person <- ifelse(named, paste(d$game_id, d$team, d$player), paste(d$game_id, d$player_id))
  copy <- duplicated(person)
  if (any(copy)) {
    first <- match(person[copy], person)
    if (!isTRUE(all(as.matrix(d[which(copy), num]) == as.matrix(d[first, num]))))
      stop("lw_clean_rows: one name appears twice in a team's game with different stats", call. = FALSE)
    d <- d[!copy, , drop = FALSE]
  }
  bad <- colSums(is.na(d[num]))
  if (any(bad > 0)) stop("lw_clean_rows: missing values among played rows: ",
                         paste(names(bad)[bad > 0], bad[bad > 0], collapse = ", "), call. = FALSE)
  if (anyDuplicated(d[c("game_id", "player_id")])) stop("lw_clean_rows: duplicate player-games", call. = FALSE)
  d <- d[order(d$player_id, d$game_date, d$game_id), , drop = FALSE]
  rownames(d) <- NULL
  d
}

# Every player with a game to `as_of`, however long ago (ruling R8: a player
# back from a layoff of 15+ days who plays in the evening refresh needs his
# earlier games): his newest max(HP_WINDOWS) games, LW_RECENT_FIELDS only,
# ordered by player, date, game.
lw_recent <- function(g, as_of) {
  empty <- as.data.frame(stats::setNames(lapply(LW_RECENT_FIELDS, function(f)
    if (f %in% c("min", LW_STATS)) numeric(0) else character(0)), LW_RECENT_FIELDS), stringsAsFactors = FALSE)
  if (is.null(g) || !nrow(g) || length(as_of) != 1L || is.na(as_of)) return(empty)
  as_of <- as.Date(as_of)
  g <- g[as.Date(g$game_date) <= as_of, , drop = FALSE]
  if (!nrow(g)) return(empty)
  g <- g[order(g$player_id, g$game_date, g$game_id), , drop = FALSE]
  from_end <- stats::ave(seq_len(nrow(g)), g$player_id, FUN = function(i) rev(seq_along(i)))
  out <- g[from_end <= max(HP_WINDOWS), LW_RECENT_FIELDS, drop = FALSE]
  out$game_id <- as.character(out$game_id); out$game_date <- as.character(out$game_date)
  out$player_id <- as.character(out$player_id)
  rownames(out) <- NULL
  out
}

# One row per player qualifying for the last n games to `as_of` (hp_eligible()'s
# rule): player_id, last game date, minutes and the six stats averaged over the
# window.
lw_window_frame <- function(recent, n, as_of) {
  empty <- data.frame(player_id = character(0), last_game = character(0), minutes = numeric(0),
                      stringsAsFactors = FALSE)
  for (s in LW_STATS) empty[[s]] <- numeric(0)
  if (is.null(recent) || !nrow(recent) || length(as_of) != 1L || is.na(as_of)) return(empty)
  as_of <- as.Date(as_of)
  past <- recent[as.Date(recent$game_date) <= as_of, , drop = FALSE]
  past <- past[order(past$player_id, past$game_date, past$game_id), , drop = FALSE]
  rows <- lapply(split(past, past$player_id), function(p) {
    m <- nrow(p)
    if (m < n) return(NULL)
    w <- p[(m - n + 1L):m, , drop = FALSE]
    if (mean(w$min) < HP_MIN_MPG || as.integer(as_of - as.Date(w$game_date[n])) > HP_ACTIVE_DAYS) return(NULL)
    cbind(data.frame(player_id = p$player_id[m], last_game = w$game_date[n], minutes = mean(w$min),
                     stringsAsFactors = FALSE),
          as.data.frame(as.list(colMeans(w[LW_STATS]))))
  })
  rows <- Filter(Negate(is.null), rows)
  if (!length(rows)) return(empty)
  out <- do.call(rbind, rows); rownames(out) <- NULL
  out
}

# Percentile and z of `x` over x itself, as hp_score() computes them: both NA
# under SS_MIN_GROUP values; z NA when the standard deviation is 0; z rounded to 2 places.
lw_scores <- function(x, z_type) {
  na <- rep(NA_real_, length(x))
  if (length(x) < SS_MIN_GROUP) return(data.frame(percentile = na, z = na))
  t <- z_transform(x, z_type); s <- stats::sd(t)
  pct <- percentile_midrank(x)
  if (is.na(s) || s <= 0) return(data.frame(percentile = pct, z = na))
  data.frame(percentile = pct, z = round((t - mean(t)) / s, 2))
}

# The study's result for one window and stat (r, status), and the stat's scale.
lw_reliability_of <- function(reliability, n, stat) {
  hit <- Filter(function(r) identical(as.integer(r$window), as.integer(n)) && identical(r$stat, stat),
                reliability$results)
  if (length(hit) != 1L) stop(sprintf("lw: no reliability result for %s over %d games", stat, n), call. = FALSE)
  z_type <- reliability$scales[[stat]]$z_type
  if (is.null(z_type)) stop(sprintf("lw: no scale for %s in the reliability file", stat), call. = FALSE)
  list(r = hit[[1]]$r, status = hit[[1]]$status, z_type = z_type)
}

# Card note from the file's own figures: NULL when ranked.
lw_note <- function(status, n, stat, r, bars) {
  label <- HP_STATS[[stat]]
  switch(status,
    ranked = NULL,
    early_read = sprintf(paste0("Early read, not ranked: over the last %d games, %s reach split-half agreement of %.2f ",
                                "in the reliability study, below the %.2f needed to rank."),
                         n, label, as.numeric(r), as.numeric(bars$ranked)),
    sprintf(paste0("Not stable enough over the last %d games: in the reliability study %s reach split-half ",
                   "agreement of %.2f, below the %.2f needed to show."),
            n, label, as.numeric(r), as.numeric(bars$early_read)))
}

# One open window. `players`: the player table (pl_player_table()); every
# qualifying player must be in it. Cards are keyed by stat; views as on the
# season cards (pl_card_views()), with percentile and z over the window's own
# qualifying pool (league; and position group, NA under SS_MIN_GROUP). A hidden
# card has no views.
lw_window <- function(recent, n, as_of, reliability, players) {
  fr <- lw_window_frame(recent, n, as_of)
  idx <- match(fr$player_id, players$player_id)
  if (anyNA(idx)) stop(sprintf("lw_window: last %d games: player(s) not in the player table: %s", n,
                               paste(utils::head(fr$player_id[is.na(idx)], 5L), collapse = ", ")), call. = FALSE)
  grp <- players$position_group[idx]
  cards <- list()
  for (s in LW_STATS) {
    rl <- lw_reliability_of(reliability, n, s)
    card <- list(key = s, reliability_status = rl$status, reliability = rl$r,
                 note = lw_note(rl$status, n, s, rl$r, reliability$bars), z_type = rl$z_type)
    if (!(rl$status %in% c("ranked", "early_read"))) {
      card$views <- structure(list(), names = character(0))
      cards[[s]] <- card
      next
    }
    q <- data.frame(player_id = fr$player_id, player = players$player[idx], position_group = grp,
                    value = fr[[s]], sample = rep(as.numeric(n), nrow(fr)), required = rep(as.numeric(n), nrow(fr)),
                    percentile_league = NA_real_, z_league = NA_real_, percentile_position = NA_real_,
                    z_position = NA_real_, stringsAsFactors = FALSE)
    if (identical(rl$status, "ranked") && nrow(q)) {
      lg <- lw_scores(q$value, rl$z_type)
      q$percentile_league <- lg$percentile; q$z_league <- lg$z
      for (p in unique(grp[!is.na(grp)])) {
        k <- which(!is.na(grp) & grp == p)
        ps <- lw_scores(q$value[k], rl$z_type)
        q$percentile_position[k] <- ps$percentile; q$z_position[k] <- ps$z
      }
    }
    q <- pl_rank_rows(q, FALSE)
    card$views <- pl_card_views(q, players, FALSE, list(gated = TRUE, status = rl$status))
    cards[[s]] <- card
  }
  list(games = as.integer(n), through_date = as.character(as.Date(as_of)), cards = cards)
}

# The three windows. Before HP_MIN_LEAGUE_GAMES league games each one waits
# (through_date NA, written as null: the contract's window schema needs the key).
lw_windows <- function(recent, league_games, as_of, reliability, players) {
  lapply(HP_WINDOWS, function(n) {
    head <- list(games = as.integer(n))
    if (league_games < HP_MIN_LEAGUE_GAMES || length(as_of) != 1L || is.na(as_of))
      return(c(head, list(status = "waiting", through_date = NA_character_, league_games = as.integer(league_games),
                          opens_after_league_games = HP_MIN_LEAGUE_GAMES)))
    w <- lw_window(recent, n, as_of, reliability, players)
    c(head, list(status = "open", through_date = w$through_date, league_games = as.integer(league_games),
                 opens_after_league_games = HP_MIN_LEAGUE_GAMES, cards = w$cards))
  })
}

# recent -> the payload's compact block (field order once, one array per game).
lw_recent_block <- function(recent) {
  list(fields = LW_RECENT_FIELDS,
       rows = lapply(seq_len(nrow(recent)), function(i) unname(lapply(LW_RECENT_FIELDS, function(f) recent[[f]][i]))))
}

# Rewrites the window views' player indices from one player table's order to
# another's (the evening refresh carries windows through a rebuilt table).
lw_remap_windows <- function(windows, old_ids, new_ids) {
  lapply(windows, function(w) {
    if (!is.null(w$cards)) w$cards <- lapply(w$cards, function(cd) {
      if (length(cd$views)) cd$views <- pl_remap_views(cd$views, old_ids, new_ids)
      cd
    })
    w
  })
}
