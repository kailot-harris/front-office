# The three planned fixes for overconfidence (issue 637, steps 4 and 5). Rules: docs/research/overconfidence_fix_rules.md.
# Needs tools/overconfidence_lib.R. Seasons are named by the year they end; 2025 and 2026 are the holdout and must never enter.
FX_LEARN_ONLY <- 2019L; FX_SCORED <- 2020:2024
FX_FIXES <- c("home", "shrink", "update")
FX_UPDATE <- c(1.5, 3, 6, 12)                      # weights tried on this season's box scores
FX_HOME <- 2.4; FX_SIGMA <- 11.8                   # live values
FX_WEIGHTS <- c(.35, .25, .20, .20)                # box-score rating, possession ratings, shots and fatigue, team profile
FX_BOX_SHARE <- sum(FX_WEIGHTS[-2])                # the last two are the box-score rating plus an add-on
FX_SMALLEST <- .002
FX_GRID <- local({ g <- expand.grid(a = 0:20, b = 0:20, c = 0:20); g <- g[rowSums(g) <= 20, ]; unname(as.matrix(cbind(g, 20 - rowSums(g)))) / 20 })
FX_CHECKS <- c("main", paste("without", oc_label(FX_SCORED)), "weekly forecasts", "without each team's first 10 games", "with the Cup final")

# ---- player and team ratings (the live box-score formula, with this season's games added) ----
fx_box <- function(b) {
  n <- function(v) { v <- suppressWarnings(as.numeric(v)); v[is.na(v)] <- 0; v }
  x <- data.frame(id = as.integer(b$athlete_id), nm = as.character(b$athlete_display_name), dt = as.Date(b$game_date), season = as.integer(b$season), min = as.numeric(b$minutes),
                  pts = n(b$points), reb = n(b$rebounds), ast = n(b$assists), stl = n(b$steals), blk = n(b$blocks), tov = n(b$turnovers), pm = n(b$plus_minus), stringsAsFactors = FALSE)
  x[which(x$min > 8), ]
}
.fx_cols <- c("min", "pts", "reb", "ast", "stl", "blk", "tov", "pm")
.fx_sum <- function(x, w) { m <- as.matrix(x[, .fx_cols]); r <- rowsum(cbind(m * w, tm = x$min, n = 1), x$id); l <- !duplicated(x$id, fromLast = TRUE); list(m = r, nm = setNames(x$nm[l], x$id[l])) }
# the three earlier seasons, already summed; the live code gives its two latest seasons 1.5
fx_past <- function(prev, SE) {
  x <- fx_box(prev); if (!nrow(x) || any(x$season >= SE) || any(x$season < SE - 3)) stop("earlier box scores must come from the three seasons before ", SE)
  .fx_sum(x, ifelse(x$season >= SE - 2, 1.5, 1))
}
# cur: fx_box() of this season's games, or NULL for the current forecast; only games before D count
fx_bpm <- function(past, cur, D, w) {
  m <- past$m; nm <- past$nm
  if (!is.null(cur)) { x <- cur[cur$dt < D, ]
    if (nrow(x)) { k <- .fx_sum(x, w); all <- rbind(m, k$m); m <- rowsum(all, rownames(all)); nm[names(k$nm)] <- k$nm } }
  m <- m[m[, "tm"] >= 200, , drop = FALSE]; r <- m[, .fx_cols[-1]] / m[, "min"] * 36; tm <- m[, "tm"]
  bs <- .55 * r[, "pts"] + .60 * r[, "reb"] + 1.10 * r[, "ast"] + 1.40 * r[, "stl"] + 1.20 * r[, "blk"] - 1.25 * r[, "tov"]; pm <- r[, "pm"]
  mu <- function(v) sum(v * tm) / sum(tm)
  v <- .5 * (bs - mu(bs)) + .5 * (pm - mu(pm)) * tm / (tm + 500)
  o <- data.frame(id = as.integer(rownames(m)), nm = unname(nm[rownames(m)]), bpm = round(pmax(-5, pmin(12, unname(v))), 2), am = unname(tm / m[, "n"]), stringsAsFactors = FALSE)
  o <- o[order(o$id), ]; rownames(o) <- NULL; o
}
# one rating per group (a team, or a team in one game): top nine by minutes and rating, before league centring
fx_rate <- function(group, id, nm, P) {
  i <- match(id, P$id); j <- is.na(i); i[j] <- match(nm[j], P$nm)
  b <- P$bpm[i]; b[is.na(b)] <- -2; a <- P$am[i]; a[is.na(a)] <- 15
  o <- order(group, -a * (b + 5.5)); g <- group[o]; b <- b[o]; a <- a[o]
  k <- ave(seq_along(g), g, FUN = seq_along) <= 9
  s <- rowsum(cbind(b * a, a)[k, , drop = FALSE], g[k])
  setNames(round(pmax(-10.5, pmin(14, 5 * s[, 1] / s[, 2])), 2), rownames(s))
}
# M: the four stored ratings per team; d: change in the centred box-score rating. Two other ratings move with it.
fx_reblend <- function(M, d) {
  c0 <- function(v) round(v - mean(v), 2)
  if (any(d != 0)) for (k in c(1, 3, 4)) M[, k] <- c0(M[, k] + d)
  e <- c(M %*% FX_WEIGHTS); list(net = round(e, 2), sd = round(sqrt(c((M - e)^2 %*% FX_WEIGHTS)), 2), M = M)
}
fx_sigma <- function(sh, sa) round(sqrt(FX_SIGMA^2 + sh^2 + sa^2), 4)

# The live functions themselves, for proving the fast ones. Only the season weights line is replaced.
fx_live_functions <- function(e, file = "roster_bottom_up_engine.R") {
  for (x in parse(file)) if (is.call(x) && identical(x[[1]], as.name("<-")) && as.character(x[[2]])[1] %in% c("get_player_bpm_ratings", ".norm_player_name", "compute_team_live_rating")) eval(x, e)
  parent.env(e) <- globalenv(); stopifnot(length(ls(e, all.names = TRUE)) == 3); invisible(e)
}
fx_live_bpm <- function(e, file, SE, w) {
  t <- paste(deparse(e$get_player_bpm_ratings, width.cutoff = 500), collapse = "\n"); old <- "if_else(season >= 2025, 1.5, 1)"
  if (lengths(regmatches(t, gregexpr(old, t, fixed = TRUE))) != 1) stop("live season weights not found")
  g <- new.env(parent = e); g$CACHE_PLAYER_BOX <- file
  live <- eval(parse(text = sub(old, sprintf("if_else(season >= %d, %s, if_else(season >= %d, 1.5, 1.0))", SE, w, SE - 2L), t, fixed = TRUE))[[1]], g)
  # The file already holds the season's games, so the live switch added later (#640) must stay off here.
  if ("in_season" %in% names(formals(live))) live(in_season = FALSE) else live()
}

# ---- one fix at a time ----
# d: one row per game with gap, sched, home_on, sigma, days, h1..h4, a1..a4, gap_<w>, sigma_<w>; see tools/overconfidence_fix.R
.fx_p <- function(margin, sigma) pmin(.9999, pmax(.0001, round(pnorm(margin / sigma), 4)))
.fx_side <- function(d, s) as.matrix(d[, paste0(s, 1:4)])
fx_apply <- function(d, set, fix, sigma = TRUE) {
  home <- FX_HOME * d$home_on
  switch(fix,
    home = .fx_p(d$gap + set$home * d$home_on + d$sched, d$sigma),
    shrink = .fx_p(pmax(0, set$a + set$b * d$days) * d$gap + home + d$sched, d$sigma),
    update = .fx_p(d[[paste0("gap_", set$weight)]] + home + d$sched, d[[paste0("sigma_", set$weight)]]),
    reweight = { w <- c(set$w1, set$w2, set$w3, set$w4); H <- .fx_side(d, "h"); A <- .fx_side(d, "a"); eh <- c(H %*% w); ea <- c(A %*% w)
      sd <- function(M, e) round(sqrt(pmax(0, c(M^2 %*% w) - e^2)), 2)
      extra <- if (is.null(d$extra)) 0 else d$extra * sum(w[-2])
      .fx_p(round(eh, 2) - round(ea, 2) + extra + home + d$sched, if (sigma) fx_sigma(sd(H, eh), sd(A, ea)) else d$sigma) },
    stop("unknown fix"))
}
.fx_ll <- function(p, y) -(y * log(p) + (1 - y) * log(1 - p))
# Every learned setting comes through here, from seasons before `season` only.
fx_learn <- function(d, season, fix) {
  if (!all(d$season %in% OC_SEASONS)) stop("season outside 2018-19 to 2023-24")
  d <- d[d$season < season & !d$cup_final, ]; if (!nrow(d)) stop("nothing earlier to learn from")
  probit <- function(X, off) unname(glm.fit(X / d$sigma, d$y, offset = off / d$sigma, family = binomial("probit"))$coefficients)
  pick <- function(sets) sets[[which.min(vapply(sets, function(s) mean(.fx_ll(fx_apply(d, s, fix), d$y)), 0))]]
  switch(fix,
    home = list(home = probit(cbind(d$home_on), d$gap + d$sched)),
    shrink = { k <- probit(cbind(d$gap, d$gap * d$days), FX_HOME * d$home_on + d$sched); list(a = k[1], b = k[2]) },
    update = pick(lapply(FX_UPDATE, function(w) list(weight = w))),
    reweight = pick(lapply(seq_len(nrow(FX_GRID)), function(i) list(w1 = FX_GRID[i, 1], w2 = FX_GRID[i, 2], w3 = FX_GRID[i, 3], w4 = FX_GRID[i, 4]))),
    stop("unknown fix"))
}
# learn on `learn`, forecast the scored seasons of `d` with the settings frozen for each season
fx_walk <- function(learn, d, fix, settings = NULL) {
  if (!all(d$season %in% OC_SEASONS)) stop("season outside 2018-19 to 2023-24")
  if (is.null(settings)) settings <- do.call(rbind, lapply(FX_SCORED, function(s) data.frame(season = s, learned_from = if (s == 2020) "2018-19" else "2018-19 on",
    games = sum(learn$season < s & !learn$cup_final), as.data.frame(fx_learn(learn, s, fix)))))
  d <- d[d$season %in% FX_SCORED, ]; p <- rep(NA_real_, nrow(d))
  for (i in seq_len(nrow(settings))) { k <- d$season == settings$season[i]; if (any(k)) p[k] <- fx_apply(d[k, ], as.list(settings[i, ]), fix) }
  list(settings = settings, p = p)
}
# the same games with line-ups of the players who really appeared; game sigma stays as forecast
fx_actual <- function(d) {
  dl <- c("dl", paste0("dl_", FX_UPDATE)); d <- d[stats::complete.cases(d[, dl]), ]
  d$gap <- d$gap + d$dl; d$extra <- d$dl / FX_BOX_SHARE
  for (w in FX_UPDATE) { g <- paste0("gap_", w); d[[g]] <- d[[g]] + d[[paste0("dl_", w)]] }
  d$p <- .fx_p(d$gap + FX_HOME * d$home_on + d$sched, d$sigma); d$x <- qlogis(d$p); d$ll <- .fx_ll(d$p, d$y); d
}

# ---- decisions ----
fx_pass <- function(r, slope_fixed, slope_now) all(r$est >= FX_SMALLEST) && setequal(r$block, OC_BLOCKS) && all(round(r$lo, 4) > 0) && abs(slope_fixed - 1) < abs(slope_now - 1)
fx_winner <- function(pass, gain) if (any(pass)) names(which.max(gain[names(pass)[pass]])) else NA_character_
fx_shrink_ok <- function(gain, slope_fixed, slope_now, lo) gain > 0 && abs(slope_fixed - 1) < abs(slope_now - 1) && !any(round(lo, 3) > 1)
fx_verdict <- function(r) { lo <- round(r$lo, 4); hi <- round(r$hi, 4)
  say <- function(word, near) if (all(abs(near) > FX_SMALLEST)) word else paste0(word, ", by less than the difference that matters")
  if (all(lo > 0)) say("better", lo) else if (all(hi < 0)) say("worse", hi) else if (all(lo <= 0 & hi >= 0)) "cannot be told apart" else "cannot be told apart (checks disagree)" }

# ---- everything ----
# daily and weekly: one row per game each, all six seasons, oc_prepare() output plus the columns above, Cup final still in.
fx_score <- function(daily, weekly, n_boot = 2000, seed = 637) {
  if (!setequal(daily$game_id, weekly$game_id)) stop("daily and weekly cover different games")
  sc <- function(d) d[d$season %in% FX_SCORED, ]; D <- sc(daily); K <- sc(weekly); A <- fx_actual(D)
  P <- list(); PW <- list(); PA <- list(); S <- list()
  add <- function(k) { z <- fx_walk(daily, daily, k); S[[k]] <<- z$settings; P[[k]] <<- z$p; PW[[k]] <<- fx_walk(NULL, weekly, k, z$settings)$p; PA[[k]] <<- fx_walk(NULL, A, k, z$settings)$p }
  for (k in FX_FIXES) add(k)
  one <- function(z, p, b, w, which) { L <- .fx_ll(p, z$y); X <- qlogis(p); g <- z$ll - L; o <- list()
    if ("gain" %in% which) { v <- colSums(w * g) / colSums(w); o$gain <- data.frame(stat = "gain", est = mean(g), lo = quantile(v, .025), hi = quantile(v, .975)) }
    if ("slope" %in% which) { q <- z; q$x <- X; i <- oc_interval(q, oc_slope, w); o$slope <- data.frame(stat = "slope", est = oc_slope(q), lo = i[["lo"]], hi = i[["hi"]]) }
    cbind(block = b, n = nrow(z), do.call(rbind, o), blocks = attr(w, "k"), optimistic = attr(w, "k") < 30) }
  main <- !D$cup_final
  sel <- c(list(main), lapply(FX_SCORED, function(s) main & D$season != s), list(!K$cup_final, main & D$min_played >= 10, rep(TRUE, nrow(D)))); names(sel) <- FX_CHECKS
  over <- function(ks) { r <- do.call(rbind, lapply(FX_CHECKS, function(ch) { wk <- ch == "weekly forecasts"; Z <- if (wk) K else D; i <- sel[[ch]]
    do.call(rbind, lapply(OC_BLOCKS, function(b) { w <- oc_weights(Z[i, ], b, n_boot, seed); do.call(rbind, lapply(ks, function(k) cbind(check = ch, fix = k, one(Z[i, ], if (k == "now") Z$p[i] else (if (wk) PW else P)[[k]][i], b, w, if (k == "now") "slope" else c("gain", "slope"))))) })) })); rownames(r) <- NULL; r }
  I <- over(FX_FIXES); N <- over("now")
  est <- function(I, k, st, ch = "main") I$est[I$check == ch & I$fix == k & I$stat == st][1]
  passes <- function(I, ks, ch = "main") vapply(setNames(nm = ks), function(k) fx_pass(I[I$check == ch & I$fix == k & I$stat == "gain", ], est(I, k, "slope", ch), est(N, "now", "slope", ch)), NA)
  gains <- function(I, ks) vapply(setNames(nm = ks), function(k) est(I, k, "gain"), 0)
  pass <- passes(I, FX_FIXES); win <- fx_winner(pass, gains(I, FX_FIXES)); backup <- NULL; ks <- FX_FIXES
  if (is.na(win)) { add("reweight"); J <- over("reweight"); pb <- passes(J, "reweight"); if (pb) win <- "reweight"
    backup <- list(passes = unname(pb), verdict = fx_verdict(J[J$stat == "gain", ]), settings = S$reweight); I <- rbind(I, J); ks <- c(ks, "reweight"); pass <- c(pass, pb) }
  pass_w <- passes(I, ks, "weekly forecasts")
  # line-ups of the players who appeared
  a <- !A$cup_final; Z <- A[a, ]
  T <- do.call(rbind, lapply(OC_BLOCKS, function(b) { w <- oc_weights(Z, b, n_boot, seed); do.call(rbind, lapply(c("now", ks), function(k) cbind(fix = k, one(Z, if (k == "now") Z$p else PA[[k]][a], b, w, if (k == "now") "slope" else c("gain", "slope"))))) })); rownames(T) <- NULL
  g <- function(k, st, col = "est") T[T$fix == k & T$stat == st, col]
  okay <- vapply(setNames(nm = ks), function(k) fx_shrink_ok(g(k, "gain")[1], g(k, "slope")[1], g("now", "slope")[1], g(k, "slope", "lo")), NA)
  aa <- fx_actual(daily)
  others <- setdiff(names(pass)[pass], win)
  versus <- if (length(others)) do.call(rbind, lapply(OC_BLOCKS, function(b) { w <- oc_weights(D[main, ], b, n_boot, seed); do.call(rbind, lapply(others, function(k) { z <- .fx_ll(P[[k]], D$y)[main] - .fx_ll(P[[win]], D$y)[main]; v <- colSums(w * z) / colSums(w)
    data.frame(winner = win, other = k, block = b, gain = mean(z), lo = quantile(v, .025), hi = quantile(v, .975), blocks = attr(w, "k"), row.names = NULL) })) }))
  part <- function(name, z, i, Q) do.call(rbind, lapply(c("now", ks), function(k) { p <- if (k == "now") z$p[i] else Q[[k]][i]; y <- z$y[i]; q <- z[i, ]; q$x <- qlogis(p); f <- p >= .5
    data.frame(part = name, fix = k, games = sum(i), log_loss = mean(.fx_ll(p, y)), brier = mean((p - y)^2), slope = oc_slope(q), favorite_chance = mean(pmax(p, 1 - p)), favorites_won = sum(ifelse(f, y, 1 - y))) }))
  parts <- do.call(rbind, c(list(part("all, daily", D, main, P), part("all, weekly", K, !K$cup_final, PW)), lapply(FX_SCORED, function(s) part(oc_label(s), D, main & D$season == s, P)),
                            list(part("a team's first 10 games", D, main & D$min_played < 10, P), part("players who appeared", A, a, PA))))
  winner <- if (is.na(win)) "none" else win
  list(winner = winner, answer = if (winner == "none") "no fix found" else if (okay[[winner]]) "passes the bar and the over-shrinking check" else "passes the bar, fails the over-shrinking check",
       passes = pass, passes_weekly = pass_w, weekly_disagrees = any(pass != pass_w[names(pass)]), verdict = lapply(setNames(nm = ks), function(k) fx_verdict(I[I$fix == k & I$stat == "gain", ])),
       settings = S[FX_FIXES], backup = backup,
       over_shrinking = list(result = if (winner == "none") "not run: no winner" else if (okay[[winner]]) "passes" else "fails", every_fix = okay, games = sum(a), games_without_box_score = nrow(D) - nrow(A), intervals = T,
                             settings_if_learned_there = lapply(setNames(nm = FX_FIXES), function(k) fx_walk(aa, aa, k)$settings)),
       winner_against_other_passing = versus, intervals = I, intervals_now = N, parts = parts,
       forecasts = data.frame(season = D$season, game_id = D$game_id, p_now = D$p, as.data.frame(P), weekly = as.data.frame(c(list(now = K$p[match(D$game_id, K$game_id)]), lapply(PW, function(p) p[match(D$game_id, K$game_id)])))))
}
