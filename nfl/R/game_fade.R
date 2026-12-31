# ==============================================================================
# R/game_fade.R - functions for the study of how fast older games fade in the ratings
# (NFL_analytics#536). Rules: docs/research/game_fade_rules.md/.json. Research only: no
# production script sources this file. Needs R/neutral_home_term.R, R/garbage_time.R and dplyr.
# ==============================================================================

# A club's rating after each of its games, from its per-game figures in date order, this game included.
# version$type: "window" (last `size` games alike), "half_life" (weight 0.5^(games ago / version$games),
# across seasons) or "season" (this season's games alike).
gf_roll <- function(x, season, version, size) {
  if (anyNA(x) || length(x) != length(season)) stop("a game has no figure or no season")
  switch(version$type,
    window = gt_roll(x, size),
    half_life = vapply(seq_along(x), function(i) { w <- 0.5^((i - seq_len(i)) / version$games); sum(w * x[seq_len(i)]) / sum(w) }, 0),
    season = unsplit(lapply(split(x, season), function(v) cumsum(v) / seq_along(v)), season),
    stop("unknown fade ", version$type))
}

# Production's ratings table with only its two rating columns rebuilt under `version`.
gf_table <- function(epa, version, size) {
  epa <- dplyr::arrange(epa, team, game_date, week)
  column <- c(off_epa_per_play = "off_epa_per_play_roll", def_epa_per_play_allowed = "def_epa_per_play_allowed_roll")
  rows <- split(seq_len(nrow(epa)), epa$team)
  for (s in names(column)) for (j in rows) epa[[column[[s]]]][j] <- gf_roll(epa[[s]][j], epa$season[j], version, size)
  epa
}

# Every version's forecasts, all through nht_forecasts(). `versions` starts with production, which
# uses the table as it is.
gf_forecasts <- function(m, epa, sch, fatigue, starters, seasons, versions) {
  if (names(versions)[1] != "production") stop("production must come first")
  lapply(setNames(names(versions), names(versions)), function(v)
    nht_forecasts(m, if (v == "production") epa else gf_table(epa, versions[[v]], m$ROLLING_WINDOW_SIZE), sch, fatigue, starters, seasons))
}

# The one gate every pick goes through: stops on a game of `season` or later, on a playoff game, on a tie.
gf_fit_input <- function(rows, season) {
  if (!nrow(rows)) stop("no games to pick on")
  if (any(rows$season >= season)) stop("a game of season ", season, " or later reached the pick")
  if (any(rows$postseason) || anyNA(rows$y)) stop("a playoff game or a tie reached the pick")
  rows
}

# Squared misses of the win chance, one column per version.
gf_misses <- function(rows, versions) vapply(versions, function(v) nht_brier(rows[[paste0("p_", v)]], rows$y), numeric(nrow(rows)))

# The version with the lowest mean Brier score; a tie goes to the one listed first.
gf_pick <- function(rows, season, versions) versions[which.min(colMeans(gf_misses(gf_fit_input(rows, season), versions)))]

# The pick for each season of `score`, from regular-season games of `first` to the season before.
gf_picks <- function(d, first, score, versions) {
  k <- d$season >= first & !d$postseason & !is.na(d$y)
  setNames(vapply(score, function(s) gf_pick(d[k & d$season < s, ], s, versions), ""), score)
}

# Adds p_picked and half_picked: each season's games under that season's pick. Other seasons are dropped.
gf_add_picked <- function(d, picks) {
  d <- d[d$season %in% names(picks), ]
  for (x in c("p", "half")) {
    m <- as.matrix(d[paste0(x, "_", unique(picks))])
    d[[paste0(x, "_picked")]] <- m[cbind(seq_len(nrow(d)), match(picks[as.character(d$season)], unique(picks)))]
  }
  d
}

# Share of block resamples in which each version would be picked.
gf_pick_shares <- function(rows, versions, block, n_boot, seed) {
  s <- rowsum(cbind(gf_misses(rows, versions), n = 1), rows[[block]]); k <- nrow(s)
  set.seed(seed)
  hit <- vapply(seq_len(n_boot), function(i) { t <- colSums(s[sample.int(k, k, replace = TRUE), , drop = FALSE]); which.min(t[versions] / t[["n"]]) }, 0L)
  setNames(tabulate(hit, length(versions)) / n_boot, versions)
}
