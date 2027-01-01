# ==============================================================================
# R/live_wp_playoffs.R - functions for the study of the live win chance on playoff games
# (NFL_analytics#516). Rules: docs/research/live_wp_playoffs_rules.md/.json. Research only: no
# production script sources this file. The model itself is tools/live_wp_model/, unmodified;
# lwp_source() loads it. Needs R/postseason_ratings.R for the verdict words.
# ==============================================================================
lwp_source <- function(root = ".") {
  for (f in c("config.R", "R/postseason_ratings.R", file.path("tools/live_wp_model", c("features.R", "plays.R", "models.R", "gate.R", "export.R"))))
    source(file.path(root, f))
}

# One season's play table for both groups. lw_build_plays() keeps regular-season rows only, so it
# gets a copy with the playoff rows relabelled; the real label comes back by game id.
# `games` = the issue 535 per-game file.
lwp_plays <- function(pbp, games) {
  type <- unique(pbp[c("game_id", "season_type")])
  if (anyDuplicated(type$game_id) || !all(type$season_type %in% c("REG", "POST"))) stop("a game has no single season type")
  relabelled <- pbp; relabelled$season_type <- "REG"
  p <- lw_build_plays(relabelled, data.frame(game_id = games$game_id, projected_margin = games$margin_forecast))
  g <- games[match(p$game_id, games$game_id), ]
  p$post <- type$season_type[match(p$game_id, type$game_id)] == "POST"
  if (!identical(p$post, g$game_type != "REG")) stop("the play data and the game file disagree on which games are playoffs")
  p$game_type <- g$game_type; p$neutral <- g$neutral; p$home_team_season <- g$home_team_season; p$qb_shift <- g$qb_shift
  row.names(p) <- NULL
  p
}

# Rows a season's fit may see: earlier regular seasons, all periods.
lwp_train_rows <- function(plays, season, first) which(!plays$post & plays$season >= first & plays$season < season)

lwp_guard <- function(train, season) {
  if (!nrow(train)) stop("no training plays for ", season)
  if (any(train$post)) stop("a playoff play is in training for ", season)
  if (any(train$season >= season)) stop("a play of ", season, " or later is in training for ", season)
}

# The shipped specification fitted for one scored season.
lwp_fit <- function(plays, season, first) {
  train <- plays[lwp_train_rows(plays, season, first), ]
  lwp_guard(train, season)
  ep <- lw_fit_ep_table(train)
  x <- lw_features(train, ep)
  spec <- lw_fit_family("logistic", "full", x, train$y, train$season)$spec
  # Before 2012 every scored overtime play was tied, so the overtime lead term is zero throughout and has
  # no coefficient. It is set to zero, which changes no regulation chance: the term is zero there too.
  unset <- names(spec$coef)[vapply(spec$coef, is.null, NA)]
  for (k in unset) {
    if (!grepl("is_ot", k, fixed = TRUE) || any(lw_feature_value(x, k) != 0)) stop("the fit for ", season, " has no coefficient for ", k)
    spec$coef[[k]] <- 0
  }
  list(season = season, spec = spec, ep = ep, train_plays = nrow(train), set_to_zero = unset)
}

lwp_model_chance <- function(fit, rows) lw_sigmoid(lw_eval_spec(fit$spec, lw_features(rows, fit$ep)))
lwp_base_chance <- function(rows) lw_old_wp(rows$lead, rows$period, rows$clockSec, rows$pregameMargin, NFL_MARGIN_SIGMA)

# Both chances for `rows`, each season by its own fit.
lwp_score <- function(fits, rows) {
  at <- match(rows$season, vapply(fits, function(f) as.integer(f$season), 0L))
  if (anyNA(at)) stop("a play's season has no fit")
  rows$p <- NA_real_
  for (k in unique(at)) rows$p[at == k] <- lwp_model_chance(fits[[k]], rows[at == k, ])
  rows$b <- lwp_base_chance(rows)
  if (anyNA(rows$p) || anyNA(rows$b)) stop("a play has no chance")
  rows
}

# Brier score beyond what the chances themselves expect; zero on average when they are right.
lwp_own <- function(p, y) (p - y)^2 - p * (1 - p)

LWP_SUMS <- c("plays", "logloss_model", "logloss_baseline", "brier_model", "brier_baseline", "own_model")

# Per-game sums; every comparison is a ratio of these.
lwp_game_sums <- function(d) {
  s <- rowsum(cbind(1, lw_logloss_vec(d$p, d$y), lw_logloss_vec(d$b, d$y), (d$p - d$y)^2, (d$b - d$y)^2, lwp_own(d$p, d$y)), d$game_id, reorder = FALSE)
  colnames(s) <- LWP_SUMS
  g <- d[match(rownames(s), d$game_id), c("game_id", "season", "game_type", "neutral", "home_team_season", "post", "y")]
  names(g)[names(g) == "y"] <- "home_won"
  g$game <- g$game_id
  cbind(g, s, row.names = NULL)
}

# The four comparisons from summed columns. `po` and `re`: matrices with columns LWP_SUMS.
lwp_figures <- function(po, re) {
  m <- function(x, col) x[, col] / x[, "plays"]
  adv <- function(x, score) m(x, paste0(score, "_model")) - m(x, paste0(score, "_baseline"))
  cbind(playoff_advantage = adv(po, "logloss"), advantage_change = adv(po, "logloss") - adv(re, "logloss"),
        own_gap = m(po, "own_model") - m(re, "own_model"), playoff_advantage_brier = adv(po, "brier"))
}
LWP_BOTH_GROUPS <- c("advantage_change", "own_gap")

# Every comparison under every check for one block choice, from one set of draws. All blocks are drawn
# each time; a game a check leaves out adds nothing.
lwp_intervals <- function(g, block, checks, n_boot, seed, level) {
  id <- match(g[[block]], unique(g[[block]])); k <- max(id)
  S <- as.matrix(g[LWP_SUMS])
  set.seed(seed)
  w <- matrix(0, k, n_boot)
  for (i in seq_len(n_boot)) w[, i] <- tabulate(sample.int(k, k, replace = TRUE), k)
  one <- function(use) rowsum(S * use, id)
  do.call(rbind, lapply(names(checks), function(ck) {
    po <- one(checks[[ck]] & g$post); re <- one(checks[[ck]] & !g$post)
    est <- lwp_figures(t(colSums(po)), t(colSums(re)))
    b <- lwp_figures(crossprod(w, po), crossprod(w, re))
    if (!all(is.finite(b))) stop("a resample held no play of one group")
    q <- apply(b, 2, quantile, probs = c((1 - level) / 2, (1 + level) / 2), names = FALSE)
    has <- function(both) length(unique(id[checks[[ck]] & (both | g$post)]))
    data.frame(comparison = colnames(b), check = ck, block = block, estimate = est[1, ], lo = q[1, ], hi = q[2, ],
               n_blocks = vapply(colnames(b) %in% LWP_BOTH_GROUPS, has, 0L), row.names = NULL)
  }))
}

lwp_checks <- function(g, seasons) c(
  list("all games" = rep(TRUE, nrow(g)), "without 2020" = g$season != 2020, "without neutral-site games" = !g$neutral),
  setNames(lapply(seasons, function(s) g$season != s), paste("without season", seasons)))

lwp_comparisons <- function(g, rules, n_boot = rules$n_boot) {
  checks <- lwp_checks(g, rules$seasons$scored[1]:rules$seasons$scored[2])
  iv <- do.call(rbind, lapply(rules$blocks, function(b) lwp_intervals(g, b, checks, n_boot, rules$seed, rules$interval_level)))
  sapply(c(rules$primary$name, names(rules$secondary)), function(n) {
    x <- iv[iv$comparison == n, -1]; main <- x[x$check == rules$checks[1], ]
    small <- rules$smallest_difference[[if (n %in% c("own_gap", "playoff_advantage_brier")) "brier" else "logloss"]]
    out <- list(estimate = main$estimate[1], smallest_difference = small, detectable = max((main$hi - main$lo) / 2),
                verdict = psr_verdict(x$lo, x$hi, small), intervals = x)
    out$too_few_to_judge <- startsWith(out$verdict, "cannot be told apart") && out$detectable > small
    out
  }, simplify = FALSE)
}

LWP_KEPT_HALF <- 0.025      # rules JSON, pass_mark: half of the shipped model's 0.04977
LWP_RECENT_FIRST <- 2018L   # rules JSON, pass_mark: the bake-off's own seasons

# The pass mark. `d` = playoff plays with both chances, `g` = per-game sums of both groups.
lwp_answer <- function(cmp, g, d) {
  worse <- vapply(c("playoff_advantage", "advantage_change", "own_gap"), function(n) startsWith(cmp[[n]]$verdict, "worse"), NA)
  ch <- cmp$advantage_change$intervals
  recent <- g[g$season >= LWP_RECENT_FIRST, ]
  r <- lwp_figures(t(colSums(recent[recent$post, LWP_SUMS])), t(colSums(recent[!recent$post, LWP_SUMS])))[1, ]
  ece <- c(model = lw_ece(d$p, d$y), baseline = lw_ece(d$b, d$y))
  top <- max(ch$hi[ch$check == "all games"])
  yes <- c(advantage_better = startsWith(cmp$playoff_advantage$verdict, "better"), kept_half = top < LWP_KEPT_HALF,
           calibration = ece[["model"]] <= ece[["baseline"]],
           recent_seasons = r[["playoff_advantage"]] < 0 && r[["advantage_change"]] < LWP_KEPT_HALF)
  list(answer = if (any(worse)) "no" else if (all(yes)) "yes" else "cannot tell", worse = as.list(worse), yes = as.list(yes),
       kept_half_top = top, calibration_error = as.list(ece),
       recent = list(games = sum(recent$post), playoff_advantage = r[["playoff_advantage"]], advantage_change = r[["advantage_change"]]))
}

# Planted fault: the live model's chance goes to the wrong club in n playoff games.
lwp_plant_wrong_club <- function(d, n, seed) {
  ids <- sort(unique(d$game_id[d$post]))
  set.seed(seed)
  hit <- d$game_id %in% sample(ids, n)
  d$p[hit] <- 1 - d$p[hit]
  d
}

# Shown without a verdict: both models' scores for a set of plays.
lwp_level <- function(d) data.frame(games = length(unique(d$game_id)), plays = nrow(d),
  logloss_model = mean(lw_logloss_vec(d$p, d$y)), logloss_baseline = mean(lw_logloss_vec(d$b, d$y)),
  brier_model = lw_brier(d$p, d$y), brier_baseline = lw_brier(d$b, d$y), expected_brier_model = mean(d$p * (1 - d$p)),
  calibration_error_model = lw_ece(d$p, d$y), calibration_error_baseline = lw_ece(d$b, d$y))
lwp_levels <- function(d, by) do.call(rbind, lapply(split(d, d[[by]]), function(x) cbind(setNames(data.frame(x[[by]][1]), by), lwp_level(x), row.names = NULL)))

# The calibration error's own groups, with the games behind each.
lwp_bins <- function(p, d, bins = LIVE_WP_ECE_BINS) {
  k <- ceiling(rank(p, ties.method = "first") * bins / length(p))
  one <- function(v, f) as.vector(tapply(v, k, f))
  data.frame(group = seq_len(bins), plays = one(p, length), games = one(d$game_id, function(x) length(unique(x))),
             low = one(p, min), high = one(p, max), chance = one(p, mean), home_won = one(d$y, mean))
}
