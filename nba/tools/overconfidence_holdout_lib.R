# The one-time holdout test of the player-ratings fix (issue 637, step 5). Rules: docs/research/overconfidence_holdout_rules.md.
# Needs tools/overconfidence_lib.R and tools/overconfidence_fix_lib.R. Nothing is learned here.
HO_SEASONS <- 2025:2026; HO_WEIGHT <- 12; HO_GAIN <- .001; HO_SEASON_WORSE <- .002; HO_BOOT <- 2000; HO_SEED <- 637
HO_CHECKS <- c("main", paste(oc_label(HO_SEASONS), "alone"), "weekly forecasts", "without each team's first 10 games", "with the Cup finals")
# the tested functions with one constant swapped, so the originals keep refusing these seasons
.ho_with <- function(f, ...) { environment(f) <- list2env(list(...), parent = environment(f)); f }
ho_prepare <- function(d) .ho_with(oc_prepare, OC_SEASONS = HO_SEASONS)(d)
ho_verdict <- function(r) .ho_with(fx_verdict, FX_SMALLEST = HO_GAIN)(r)
ho_same_as_frozen <- function(z) identical(z$fix, "update") && isTRUE(z$weight == HO_WEIGHT) && isTRUE(z$smallest_gain == HO_GAIN) && isTRUE(z$season_worse_limit == HO_SEASON_WORSE) && isTRUE(z$home == FX_HOME) &&
  isTRUE(z$sigma == FX_SIGMA) && identical(as.integer(z$seasons), HO_SEASONS) && isTRUE(z$n_boot == HO_BOOT) && isTRUE(z$seed == HO_SEED) && identical(z$checks, HO_CHECKS) && setequal(z$blocks, OC_BLOCKS)
ho_pass <- function(gain, season_gains, slope_fixed, slope_now) gain >= HO_GAIN && length(season_gains) == 2 && all(season_gains >= -HO_SEASON_WORSE) && abs(slope_fixed - 1) < abs(slope_now - 1)

# Ratings with this season's games at one weight, for one season's rebuilt forecasts. Same steps as --ratings in tools/overconfidence_fix.R. Reads no result.
# S: the season's games without score columns; box: this season's; prev: the three seasons before; f: forecast files; live: fx_live_functions()
ho_ratings <- function(SE, S, box, prev, f, live, w = HO_WEIGHT, live_weights = c(1.5, 6, 12)) {
  if (any(c("home_score", "away_score", "home_winner", "away_winner") %in% names(S))) stop("the schedule must come without results")
  op <- min(as.Date(S$game_date)); box <- box[box$season_type %in% 2 & as.character(box$game_id) %in% as.character(S$game_id), ]; past <- fx_past(prev, SE); cur <- fx_box(box)
  RC <- paste0("rating_", c("bottom_up", "rapm", "shot_fatigue", "embeddings")); on <- box[!is.na(box$minutes) & box$minutes > 0, ]; spot <- round(length(f) * c(.35, .8)); e1 <- e3 <- c(); e2 <- list(); rows <- list()
  rate <- function(ro, P, teams) { v <- fx_rate(ro$team_name, ro$player_id, ro$player_name, P)[teams]; if (anyNA(v)) stop("a team has no rating"); v }
  mid <- function(v) round(v - mean(v), 2)
  for (i in seq_along(f)) {
    z <- readRDS(f[i]); D <- as.Date(z$date); R <- as.data.frame(z$ratings); g <- z$forecasts; M <- as.matrix(R[, RC])
    ro <- mc_games_only_roster(box, prev, D, op + 13, SE - 1, 1200); PT <- list(now = fx_bpm(past, NULL, D, NA), new = fx_bpm(past, cur, D, w))
    raw <- lapply(PT, function(P) rate(ro, P, R$team_name)); cen <- lapply(raw, mid); e1 <- c(e1, abs(cen$now - M[, 1]))
    if (i %in% spot) for (lw in live_weights) { t <- tempfile(fileext = ".rds"); saveRDS(dplyr::bind_rows(prev, box[as.Date(box$game_date) < D, ]), t); L <- fx_live_bpm(live, t, SE, lw); unlink(t)
      v <- vapply(R$team_name, function(k) live$compute_team_live_rating(k, dplyr::as_tibble(ro), L)$net_rating, 0); e2[[length(e2) + 1]] <- data.frame(date = format(D), off = max(abs(mid(v) - mid(rate(ro, fx_bpm(past, cur, D, lw), R$team_name))))) }
    h <- match(g$home_team, R$team_name); a <- match(g$away_team, R$team_name); stopifnot(!anyNA(h), !anyNA(a), all(g$comp_home_court %in% c(0, FX_HOME)))
    sched <- ifelse(is.na(g$comp_schedule), 0, g$comp_schedule); home_on <- as.numeric(g$comp_home_court != 0)
    fit <- lapply(cen, function(k) fx_reblend(M, k - cen$now)); stopifnot(max(abs(fit$now$net - R$ensemble_net_rating)) < .011)
    gap <- function(k) round(fit[[k]]$net[h] - fit[[k]]$net[a], 2); sg <- function(k) fx_sigma(fit[[k]]$sd[h], fit[[k]]$sd[a])
    e3 <- c(e3, abs(pnorm((gap("now") + FX_HOME * home_on + sched) / sg("now")) - g$predicted_home_win_prob))
    o <- on[as.character(on$game_id) %in% as.character(g$game_id), ]; key <- paste(o$game_id, o$team_name)
    dl <- function(k) { r <- fx_rate(key, as.integer(o$athlete_id), o$athlete_display_name, PT[[k]]); r1 <- function(t) unname(r[paste(g$game_id, t)]); FX_BOX_SHARE * ((r1(g$home_team) - r1(g$away_team)) - unname(raw[[k]][g$home_team] - raw[[k]][g$away_team])) }
    q <- data.frame(season = SE, game_id = as.character(g$game_id), game_date = as.Date(g$game_date), as_of = D, weekly_run = g$weekly_run %in% TRUE, home_on = home_on, sched = sched, gap = gap("now"), sigma = sg("now"), dl = dl("now"))
    q[[paste0("gap_", w)]] <- gap("new"); q[[paste0("sigma_", w)]] <- sg("new"); q[[paste0("dl_", w)]] <- dl("new"); rownames(q) <- NULL; rows[[i]] <- q }
  x <- do.call(rbind, rows); e2 <- do.call(rbind, e2)
  list(x = x, proof = data.frame(season = SE, dates = length(f), team_dates = length(e1), rating_within_0.02 = mean(e1 <= .02 + 1e-9), rating_largest = max(e1), live_dates = paste(unique(e2$date), collapse = ", "),
                                 live_weights = paste(live_weights, collapse = ", "), live_largest = max(e2$off), forecasts = nrow(x), chance_largest = max(e3), daily_without_box_score = sum(is.na(x$dl) & x$as_of == x$game_date)))
}
ho_proved <- function(p) all(p$rating_within_0.02 >= .999) && all(p$live_largest <= .02 + 1e-9) && all(p$chance_largest <= .0002)

# daily and weekly: ho_prepare() output plus the ratings columns, Cup finals still in
ho_score <- function(daily, weekly, n_boot = HO_BOOT, seed = HO_SEED) {
  if (!setequal(daily$game_id, weekly$game_id)) stop("daily and weekly cover different games")
  new <- function(d) fx_apply(d, list(weight = HO_WEIGHT), "update"); D <- daily; K <- weekly; D$q <- new(D); K$q <- new(K)
  slope <- function(z, p, w = NULL) { z$x <- qlogis(p); if (is.null(w)) oc_slope(z) else oc_interval(z, oc_slope, w) }
  sets <- setNames(list(D[!D$cup_final, ], D[!D$cup_final & D$season == 2025, ], D[!D$cup_final & D$season == 2026, ], K[!K$cup_final, ], D[!D$cup_final & D$min_played >= 10, ], D), HO_CHECKS)
  gain <- function(z) mean(z$ll - .fx_ll(z$q, z$y))
  I <- do.call(rbind, lapply(HO_CHECKS, function(ch) { z <- sets[[ch]]; do.call(rbind, lapply(OC_BLOCKS, function(b) { w <- oc_weights(z, b, n_boot, seed); g <- z$ll - .fx_ll(z$q, z$y); v <- colSums(w * g) / colSums(w)
    s0 <- slope(z, z$p, w); s1 <- slope(z, z$q, w)
    data.frame(check = ch, block = b, n = nrow(z), stat = c("gain", "slope now", "slope fixed"), est = c(mean(g), slope(z, z$p), slope(z, z$q)), lo = c(quantile(v, .025), s0[["lo"]], s1[["lo"]]), hi = c(quantile(v, .975), s0[["hi"]], s1[["hi"]]),
               blocks = attr(w, "k"), optimistic = attr(w, "k") < 30, row.names = NULL) })) })); rownames(I) <- NULL
  test <- function(z) ho_pass(gain(z), vapply(HO_SEASONS, function(s) gain(z[z$season == s, ]), 0), slope(z, z$q), slope(z, z$p))
  A <- D[!D$cup_final & !is.na(D$dl) & !is.na(D$dl_12), ]; A$p <- .fx_p(A$gap + A$dl + FX_HOME * A$home_on + A$sched, A$sigma); A$q <- .fx_p(A$gap_12 + A$dl_12 + FX_HOME * A$home_on + A$sched, A$sigma_12)
  part <- function(name, z) do.call(rbind, lapply(c(now = "p", update = "q"), function(k) { p <- z[[k]]; f <- p >= .5
    data.frame(part = name, forecast = c(p = "now", q = "update")[[k]], games = nrow(z), log_loss = mean(.fx_ll(p, z$y)), brier = mean((p - z$y)^2), slope = slope(z, p), favorite_chance = mean(pmax(p, 1 - p)), favorites_won = sum(ifelse(f, z$y, 1 - z$y))) }))
  M <- sets[["main"]]; g <- I[I$stat == "gain", ]; m <- g[g$check == "main", ]
  parts <- rbind(part("both seasons, daily", M), part("both seasons, weekly", sets[["weekly forecasts"]]), part(oc_label(2025), sets[[2]]), part(oc_label(2026), sets[[3]]), part("a team's first 10 games", M[M$min_played < 10, ]), part("players who appeared", A)); rownames(parts) <- NULL
  passes <- test(M); passes_w <- test(sets[["weekly forecasts"]])
  list(passes = passes, passes_weekly = passes_w, weekly_disagrees = passes != passes_w, gain = gain(M), season_gains = setNames(as.list(vapply(HO_SEASONS, function(s) gain(M[M$season == s, ]), 0)), oc_label(HO_SEASONS)),
       slope = list(now = slope(M, M$p), fixed = slope(M, M$q)), zero_inside = any(round(m$lo, 4) <= 0 & round(m$hi, 4) >= 0), verdict = ho_verdict(g), detectable = max((m$hi - m$lo) / 2), intervals = I, parts = parts,
       games_without_box_score = sum(!D$cup_final) - nrow(A), forecasts = data.frame(D[, c("season", "game_id", "game_date", "home", "away", "y", "cup_final", "min_played")], p_now = D$p, p_update = D$q, weekly_now = K$p[match(D$game_id, K$game_id)], weekly_update = K$q[match(D$game_id, K$game_id)]))
}

# Scored once: stat-study v1.3 recipe 3, plus the run log committed on the way out.
ho_stage <- function(name, dir = "docs/research", load_fn, score_fn, crash = c("none", "during_load", "after_scoring")) {
  crash <- match.arg(crash); f <- function(x) file.path(dir, paste0(name, x)); marker <- f("_scoring"); receipt <- f("_receipt.log"); runlog <- f("_run.log")
  git <- function(...) suppressWarnings(system2("git", shQuote(c(...)), stdout = TRUE, stderr = TRUE)); ok <- function(...) is.null(attr(git(...), "status"))
  commit <- function(path, msg) { git("add", "-f", path); b <- git("commit", "-q", "-m", msg, "--", path); if (!is.null(attr(b, "status"))) stop("could not commit ", path, ": ", paste(b, collapse = " ")) }
  if (file.exists(marker) || length(git("log", "--all", "--oneline", "--", marker))) stop("holdout seen once: stop, ask the owner; no rerun")
  for (p in f(c("_frozen.json", "_fit_results.json"))) if (!ok("ls-files", "--error-unmatch", p) || !ok("diff", "--quiet", "HEAD", "--", p)) stop(p, " is not committed, or differs from HEAD")
  if (length(git("status", "--porcelain", "--ignored=no"))) stop("working tree is not clean")
  cat(sprintf("%s\tscript_commit=%s\tfrozen_md5=%s\n", format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), git("rev-parse", "HEAD"), unname(tools::md5sum(f("_frozen.json")))), file = receipt, append = TRUE)
  commit(receipt, paste("holdout receipt:", name))
  con <- file(runlog, open = "at"); sink(con); sink(con, type = "message")
  on.exit({ sink(type = "message"); sink(); close(con); commit(runlog, paste("holdout run log:", name)) }, add = TRUE)
  now <- function() format(Sys.time(), tz = "UTC"); cat("holdout run start", now(), "UTC\n")
  tryCatch({
    h <- load_fn(); if (crash == "during_load") stop("simulated crash while loading the holdout")
    writeLines(now(), marker); cat("scoring marker written", now(), "UTC\n"); commit(marker, paste("holdout scoring marker:", name))
    r <- score_fn(h); if (crash == "after_scoring") stop("simulated crash after scoring")
    cat("holdout run end", now(), "UTC\n"); invisible(r)
  }, error = function(e) { cat("ERROR:", conditionMessage(e), "\n"); stop(e) })
}
