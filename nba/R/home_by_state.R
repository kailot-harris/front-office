# ==============================================================================
# R/home_by_state.R - helpers for the home-advantage-by-game-state study
# (NBA_analytics#564; rules in docs/research/home_by_state_rules.md)
#
# Research only; not sourced by any pipeline stage. Tested in
# tests/test_home_by_state.R. Possession states and starts come from
# R/fourth_quarter.R (fq_states, fq_possessions), not re-implemented here.
#
#   hbs_is_personal_foul()  type text -> personal foul (not technical)
#   hbs_is_close_late()     period, seconds left, margin -> close-and-late flag
#   hbs_quarter_label()     period -> "Q1".."Q4", "OT"
#   hbs_in_progress()       per play, the row of the possession in progress
#   hbs_quarter_start_margin() per game and period, home-minus-road margin at its start
#   hbs_per100()            home-minus-road points per 100 possessions
#   hbs_boot_weights()      block-bootstrap weight matrix (blocks = games or dates)
# ==============================================================================

HBS_CL_SECS <- 300      # 5:00 or less left in the fourth quarter
HBS_CL_MARGIN <- 5      # absolute margin of 5 or fewer

hbs_is_personal_foul <- function(type) {
  type <- as.character(type); type[is.na(type)] <- ""
  (grepl("Foul", type, fixed = TRUE) & !grepl("Technical", type, fixed = TRUE)) | type == "Offensive Charge"
}

hbs_is_free_throw <- function(type) {
  type <- as.character(type); type[is.na(type)] <- ""
  startsWith(type, "Free Throw")
}

# Close and late: Q4 with 5:00 or less left, or any overtime period, and
# |margin| <= 5 before the play. NA seconds in Q4 -> FALSE (counted by the study).
hbs_is_close_late <- function(period, secs, margin) {
  period <- as.integer(period)
  late <- (period == 4L & !is.na(secs) & secs <= HBS_CL_SECS) | (!is.na(period) & period > 4L)
  !is.na(late) & late & !is.na(margin) & abs(margin) <= HBS_CL_MARGIN
}

# Margin "before the possession's first play" (rules). A possession start row is
# the play that hands the ball over (a made basket, a last free throw, a rebound),
# so the new possession's first play comes after it: use the running margin AFTER
# the start row. An implicit start (the acting side's own possession at a period's
# opening play) begins at that play: use the margin before it. NA after -> before.
# (Fixed 2026-12-18 after the round-1 hand-check found the first pass used the
# margin before the start row.)
hbs_start_margin <- function(margin_before, margin_after, implicit) {
  out <- ifelse(implicit, margin_before, margin_after)
  ifelse(is.na(out), margin_before, out)
}

hbs_quarter_label <- function(period) {
  period <- as.integer(period)
  ifelse(period > 4L, "OT", paste0("Q", period))
}

# For each play, the row index of the latest possession start at or before it in
# the same game and period; NA when none yet (the play then classifies itself).
# `starts` = row indices of possession starts (duplicates allowed).
hbs_in_progress <- function(game, period, starts) {
  n <- length(game)
  mark <- rep(0L, n)
  mark[unique(starts)] <- unique(starts)
  idx <- cummax(mark)
  key <- paste(game, period)
  ok <- idx > 0L
  ok[ok] <- key[idx[ok]] == key[ok]
  out <- rep(NA_integer_, n)
  out[ok] <- idx[ok]
  out
}

# The possession a PLAY belongs to. A non-implicit possession start row is the play
# that ends the previous possession (a made basket, last free throw, defensive
# rebound, turnover), so its points, free throws and fouls belong to the possession
# in progress BEFORE it (same game and period); NA when there is none. Other plays
# belong to the possession in progress (`ip`, from hbs_in_progress()).
hbs_play_row <- function(game, period, ip, handover) {
  n <- length(ip)
  prev_ip <- c(NA_integer_, ip[-n])
  same <- c(FALSE, game[-1] == game[-n] & period[-1] == period[-n])
  ifelse(handover, ifelse(same, prev_ip, NA_integer_), ip)
}

# Margin (home minus road) at the start of each period of each game: the running
# score after the last play of the previous period. Plays in play order.
hbs_quarter_start_margin <- function(game, period, home_score, away_score) {
  n <- length(game)
  key <- paste(game, period)
  first <- !duplicated(key)
  prev_margin <- c(0, (home_score - away_score)[-n])
  newg <- c(TRUE, game[-1] != game[-n])
  prev_margin[newg] <- 0
  data.frame(game_id = game[first], period = as.integer(period[first]),
             margin = prev_margin[first], stringsAsFactors = FALSE)
}

hbs_per100 <- function(h_pts, h_poss, a_pts, a_poss) 100 * (h_pts / h_poss - a_pts / a_poss)

# Weight matrix B x n_items: each row is a block bootstrap draw. `block` gives
# each item's block (game id or date); whole blocks are drawn with replacement
# and every item in a drawn block gets that block's count.
hbs_boot_weights <- function(block, B) {
  f <- factor(block)
  nb <- nlevels(f)
  cnt <- matrix(0L, B, nb)
  for (b in seq_len(B)) cnt[b, ] <- tabulate(sample.int(nb, nb, replace = TRUE), nb)
  cnt[, as.integer(f), drop = FALSE]
}

hbs_q95 <- function(x) {
  x <- x[is.finite(x)]
  if (length(x) < 10) return(c(NA_real_, NA_real_))
  unname(quantile(x, c(0.025, 0.975)))
}

# ---- Statistics path used by tools/home_by_state_study.R ---------------------------------
# Moved here unchanged in arithmetic (only globals turned into arguments) so the look-ahead
# test can run the study's own scoring path on synthetic data. X: game x column matrix of
# summed values named "<cell>::<value>"; G: one row per game (game_id, game_date, season,
# season_type, home_team_abbrev, away_team_abbrev).

hbs_stat_fun <- function(S, cell_names) {      # S: matrix (rows = draws) of summed columns
  g <- function(k, v) S[, paste0(k, "::", v)]
  out <- list()
  for (k in cell_names) {
    n <- g(k, "n"); hpo <- g(k, "hpo"); apo <- g(k, "apo")
    out[[paste0(k, "::per100")]] <- hbs_per100(g(k, "hp"), hpo, g(k, "ap"), apo)
    out[[paste0(k, "::per_game")]] <- (g(k, "hp") - g(k, "ap")) / n
    out[[paste0(k, "::per_all_games")]] <- (g(k, "hp") - g(k, "ap")) / S[, "ALL::n"]
    out[[paste0(k, "::fta_per_game")]] <- (g(k, "hf") - g(k, "af")) / n
    out[[paste0(k, "::pf_per_game")]] <- (g(k, "hpf") - g(k, "apf")) / n
    out[[paste0(k, "::fta_per100")]] <- 100 * (g(k, "hf") / hpo - g(k, "af") / apo)
    out[[paste0(k, "::pf_per100")]] <- 100 * (g(k, "hpf") / hpo - g(k, "apf") / apo)
    out[[paste0(k, "::pf2_per_game")]] <- (g(k, "hpf2") - g(k, "apf2")) / n
    out[[paste0(k, "::pf2_per100")]] <- 100 * (g(k, "hpf2") / hpo - g(k, "apf2") / apo)
  }
  for (m in c("drop", "keep")) {
    for (v in c("per100", "fta_per100", "pf_per100", "pf2_per100"))
      out[[sprintf("CL_minus_REST|%s::%s", m, v)]] <- out[[sprintf("CL|%s::%s", m, v)]] - out[[sprintf("REST|%s::%s", m, v)]]
  }
  do.call(cbind, out)
}

hbs_boot_draws <- function(X, rows, block, B, cell_names) {
  Xg <- X[rows, , drop = FALSE]
  res <- NULL; done <- 0
  while (done < B) {
    b <- min(100, B - done)
    W <- hbs_boot_weights(block[rows], b)
    res <- rbind(res, hbs_stat_fun(W %*% Xg, cell_names))
    done <- done + b
  }
  res
}

# Block choices for the bootstrap: the game; the date (all games that day); the home
# team-season (all of one team's home games in a season, so several games of one team).
hbs_blocks <- function(G, rows, which = c("game", "date", "team")) {
  all <- list(game = G$game_id, date = as.character(G$game_date), team = paste(G$season, G$home_team_abbrev))
  all[which]
}

# Verdict over every block choice: "beyond chance" when every interval excludes zero,
# "cannot be told apart" when none does, "checks disagree" otherwise. mde = the
# smallest true value the widest interval could detect (80% power, 5% two-sided):
# 2.8 standard errors, the standard error taken as the half-width / 1.96.
hbs_verdict <- function(lo, hi) {
  ok <- is.finite(lo) & is.finite(hi)
  if (!any(ok)) return(list(verdict = NA_character_, mde = NA_real_))
  ex <- (lo[ok] > 0) | (hi[ok] < 0)
  v <- if (all(ex)) "beyond chance" else if (!any(ex)) "cannot be told apart" else "checks disagree"
  list(verdict = v, mde = 2.8 * max((hi[ok] - lo[ok]) / 2) / 1.96)
}

hbs_summarise_group <- function(X, G, rows, label, cell_names, B, small_games, dates = TRUE,
                                blocks = if (dates) c("game", "date", "team") else "game") {
  if (!length(rows)) return(NULL)
  cols <- colnames(X)
  S <- matrix(colSums(X[rows, , drop = FALSE]), 1, dimnames = list(NULL, cols))
  est <- hbs_stat_fun(S, cell_names)[1, ]
  bl <- hbs_blocks(G, rows, blocks)
  draws <- lapply(bl, function(b) hbs_boot_draws(X, rows, b, B, cell_names))
  tab <- data.frame(group = label, key = names(est), stringsAsFactors = FALSE)
  tab$cell <- sub("::.*$", "", tab$key); tab$measure <- sub("^.*::", "", tab$key)
  tab$estimate <- unname(est)
  for (bk in c("game", "date", "team")) {
    if (bk %in% blocks) {
      ii <- apply(draws[[bk]], 2, hbs_q95)
      tab[[paste0("lo_", bk)]] <- ii[1, ]; tab[[paste0("hi_", bk)]] <- ii[2, ]
      tab[[paste0("blocks_", bk)]] <- length(unique(bl[[bk]][rows]))
    } else { tab[[paste0("lo_", bk)]] <- NA; tab[[paste0("hi_", bk)]] <- NA; tab[[paste0("blocks_", bk)]] <- NA }
  }
  vv <- lapply(seq_len(nrow(tab)), function(i) hbs_verdict(
    c(tab$lo_game[i], tab$lo_date[i], tab$lo_team[i]), c(tab$hi_game[i], tab$hi_date[i], tab$hi_team[i])))
  tab$verdict <- vapply(vv, `[[`, "", "verdict"); tab$mde <- vapply(vv, `[[`, 0, "mde")
  tab$few_blocks <- pmin(tab$blocks_game, tab$blocks_date, tab$blocks_team, na.rm = TRUE) < 30
  cnt <- data.frame(cell = cell_names, games_in_cell = S[1, paste0(cell_names, "::n")],
                    home_poss = S[1, paste0(cell_names, "::hpo")], road_poss = S[1, paste0(cell_names, "::apo")],
                    home_pts = S[1, paste0(cell_names, "::hp")], road_pts = S[1, paste0(cell_names, "::ap")],
                    home_fta = S[1, paste0(cell_names, "::hf")], road_fta = S[1, paste0(cell_names, "::af")],
                    home_pf = S[1, paste0(cell_names, "::hpf")], road_pf = S[1, paste0(cell_names, "::apf")],
                    home_pf2 = S[1, paste0(cell_names, "::hpf2")], road_pf2 = S[1, paste0(cell_names, "::apf2")],
                    stringsAsFactors = FALSE)
  tab <- merge(tab, cnt, by = "cell", all.x = TRUE, sort = FALSE)
  tab$games_in_group <- length(rows)
  tab$small <- !is.na(tab$games_in_cell) & tab$games_in_cell < small_games
  list(table = tab, draws = draws, games = length(rows), home_wins = NA)
}

hbs_home_win <- function(X, rows) {
  hw <- X[rows, "GAME|keep::hp"] > X[rows, "GAME|keep::ap"]
  list(games = length(rows), home_wins = sum(hw), share = mean(hw))
}

# Difference of two groups' estimates, with intervals from independent bootstraps of
# each group under each block choice they share, and a verdict over those choices.
hbs_compare <- function(res, a, b, cmp_keys) {
  if (is.null(res[[a]]) || is.null(res[[b]])) return(NULL)
  ea <- res[[a]]$table; eb <- res[[b]]$table
  bks <- intersect(names(res[[a]]$draws), names(res[[b]]$draws))
  do.call(rbind, lapply(cmp_keys, function(k) {
    est <- ea$estimate[ea$key == k] - eb$estimate[eb$key == k]
    hbs_cmp_row(paste(a, "minus", b), k, est,
                lapply(setNames(bks, bks), function(bk) res[[a]]$draws[[bk]][, k] - res[[b]]$draws[[bk]][, k]))
  }))
}

# Paired difference of two keys within one group (same resampled games).
hbs_compare_within <- function(r, label, ka, kb) {
  est <- r$table$estimate[r$table$key == ka] - r$table$estimate[r$table$key == kb]
  hbs_cmp_row(paste(label, "within:", sub("::.*$", "", ka), "minus", sub("::.*$", "", kb)),
              paste0(ka, " - ", kb), est, lapply(r$draws, function(d) d[, ka] - d[, kb]))
}

hbs_cmp_row <- function(label, key, est, dl) {
  ci <- lapply(dl, hbs_q95)
  g <- function(bk, i) if (!is.null(ci[[bk]])) ci[[bk]][i] else NA_real_
  vv <- hbs_verdict(c(g("game", 1), g("date", 1), g("team", 1)), c(g("game", 2), g("date", 2), g("team", 2)))
  data.frame(comparison = label, key = key, estimate = est, lo = g("game", 1), hi = g("game", 2),
             excludes_zero = !is.na(g("game", 1)) && (g("game", 1) > 0 || g("game", 2) < 0),
             lo_date = g("date", 1), hi_date = g("date", 2), lo_team = g("team", 1), hi_team = g("team", 2),
             verdict = vv$verdict, mde = vv$mde, stringsAsFactors = FALSE)
}

# Per-team split-half reliability (skill section 5) over the given rows (the study passes
# older regular-season games only).
hbs_team_rel <- function(X, G, rows, cellk, label, seed, min_units, bar_rank, bar_early) {
  g <- G[rows, ]; x <- X[rows, , drop = FALSE]
  v <- function(k) x[, paste0(cellk, "::", k)]
  tg <- rbind(
    data.frame(season = g$season, team = g$home_team_abbrev, date = g$game_date, gid = g$game_id, home = TRUE,
               op = v("hp"), dp = v("ap"), opo = v("hpo"), dpo = v("apo")),
    data.frame(season = g$season, team = g$away_team_abbrev, date = g$game_date, gid = g$game_id, home = FALSE,
               op = v("ap"), dp = v("hp"), opo = v("apo"), dpo = v("hpo")))
  tg <- tg[order(tg$season, tg$team, tg$date, tg$gid), ]
  key <- paste(tg$season, tg$team)
  tg$half <- ifelse(ave(seq_along(key), key, FUN = seq_along) %% 2 == 1, "A", "B")
  agg <- aggregate(cbind(op, dp, opo, dpo) ~ season + team + half + home, data = tg, FUN = sum)
  fig <- function(h) {
    a <- agg[agg$half == h, ]
    hm <- a[a$home, ]; rd <- a[!a$home, ]
    m <- merge(hm, rd, by = c("season", "team"), suffixes = c(".h", ".r"))
    ok <- m$opo.h > 0 & m$dpo.h > 0 & m$opo.r > 0 & m$dpo.r > 0
    m$f <- ifelse(ok, 100 * (m$op.h / m$opo.h - m$dp.h / m$dpo.h) - 100 * (m$op.r / m$opo.r - m$dp.r / m$dpo.r), NA)
    m$poss <- m$opo.h + m$dpo.h + m$opo.r + m$dpo.r
    m[, c("season", "team", "f", "poss")]
  }
  A <- fig("A"); Bh <- fig("B")
  m <- merge(A, Bh, by = c("season", "team"), suffixes = c(".a", ".b"))
  m <- m[is.finite(m$f.a) & is.finite(m$f.b), ]
  if (nrow(m) < min_units) return(list(cell = label, units = nrow(m), verdict = "too few to judge"))
  r <- cor(m$f.a, m$f.b)
  set.seed(seed)
  rb <- replicate(1000, { i <- sample.int(nrow(m), replace = TRUE); suppressWarnings(cor(m$f.a[i], m$f.b[i])) })
  ci <- hbs_q95(rb)
  tot <- var(c(m$f.a, m$f.b)); noise <- var(m$f.a - m$f.b) / 2
  verdict <- if (r >= bar_rank && ci[1] >= bar_early) "rank" else if (r >= bar_early) "early read" else "do not rank"
  list(cell = label, units = nrow(m), r = r, lo = ci[1], hi = ci[2], spearman_brown_full_season = 2 * r / (1 + r),
       median_possessions_per_half = median(c(m$poss.a, m$poss.b)),
       share_of_variance_between_units = max(0, (tot - noise) / tot), verdict = verdict)
}
