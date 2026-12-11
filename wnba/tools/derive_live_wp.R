# ==============================================================================
# tools/derive_live_wp.R - fit and validate the WNBA in-game win probability
# (front-office#401, epic #333)
#
# The model is the shared live formula (R/live_wp.R; front-office shared-ui/
# live/wp/) with WNBA settings. This script fits those settings on past WNBA
# seasons and checks the model on seasons it never saw:
#
#   training seasons  : 2019-2023 (fits)
#   held-out seasons  : 2024-2025 (validation; nothing here is fitted on them)
#
# Fits, all on the training seasons only:
#   home edge  h      = mean(final home margin - rating difference), leaving out
#                       2020 (the Bradenton bubble: no home court was played)
#   in-game sigma     = the sigma with the lowest log loss over every in-game
#                       moment (0.1-point grid), reported beside the sigma used
#                       (WNBA_MARGIN_SIGMA). The live model starts from the
#                       published pre-game probability through the shared
#                       pregameMargin() rule, as the curves and live cards do.
#   points per possession, offensive rebound rate (possession term), read from
#                       the play-by-play with R/live_possession.R
#
# Pre-game starting point in the back-test. The site's pre-game margin is a
# rating difference plus the home edge (build_matchups_dataset.R:
# (home_net - away_net) + WNBA_HCA). Ratings published for a finished season
# know its results, so they cannot be used to test that season. The back-test
# therefore rates each team by its mean point margin over its previous
# ROLLING_WINDOW_SIZE games that season, strictly before tip-off
# (rolling_margin_model.R, the site's own pre-game back-test), and adds h.
# The pre-game-only baseline is that same starting probability held for the
# whole game, so the comparison isolates what the in-game part adds.
#
# Scored moments: every play with game time left (f > 0), against the final
# result. A game is scored only if both teams had played that season (no
# rating otherwise: no figure).
#
# Writes docs/live_wp_calibration.md and web/public/data/live_wp_validation.json
# (read by the methodology page). Not a pipeline stage: re-run once a season.
#
# Usage: Rscript tools/derive_live_wp.R
#   Play-by-play: $WNBA_PBP_CACHE (default cache/wnba_espn_pbp_cache.rds, the
#   wehoop::load_wnba_pbp() cache). Team box scores: $WNBA_TEAM_BOX (default
#   config.R CACHE_TEAM_BOX). Both are read only.
# ==============================================================================

if (sys.nframe() == 0L) local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (length(f)) setwd(normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE))
})
suppressPackageStartupMessages({
  library(dplyr)
  library(jsonlite)
})
source("config.R")
source("rolling_margin_model.R")
source("R/live_wp.R")
source("R/live_possession.R")

TRAIN_SEASONS <- 2019:2023
HOLDOUT_SEASONS <- 2024:2025
NEUTRAL_SITE_SEASONS <- 2020L    # bubble season: not used for the home edge
SIGMA_GRID <- seq(10, 18, by = 0.1)

PBP_PATH <- Sys.getenv("WNBA_PBP_CACHE", file.path(CACHE_DIR, "wnba_espn_pbp_cache.rds"))
BOX_PATH <- Sys.getenv("WNBA_TEAM_BOX", CACHE_TEAM_BOX)

clock_to_sec <- function(x) {
  x <- as.character(x)
  ifelse(grepl(":", x),
         suppressWarnings(as.numeric(sub(":.*", "", x)) * 60 + as.numeric(sub(".*:", "", x))),
         suppressWarnings(as.numeric(x)))
}

# ---- Pre-game rating difference (no look-ahead) --------------------------------

pregame_rating_diff <- function(box) {
  # hca = 0 gives pnorm(diff / sigma); back the difference out of it. The clamp
  # in rolling_margin_model.R only binds beyond 3.7 sigma (52 points), which no
  # rolling difference reaches.
  pr <- rolling_margin_game_predictions(box, hca = 0, sigma = WNBA_MARGIN_SIGMA)
  pr$rating_diff <- WNBA_MARGIN_SIGMA * stats::qnorm(pr$.pred_Win)
  home <- box %>% filter(team_home_away == "home") %>%
    transmute(game_id = as.character(game_id), final_margin = team_score - opponent_team_score) %>%
    distinct(game_id, .keep_all = TRUE)
  pr %>% mutate(game_id = as.character(game_id)) %>%
    inner_join(home, by = "game_id") %>%
    select(game_id, season, rating_diff, final_margin)
}

fit_home_edge <- function(g) {
  tr <- g %>% filter(season %in% TRAIN_SEASONS, !season %in% NEUTRAL_SITE_SEASONS)
  r <- tr$final_margin - tr$rating_diff
  list(value = mean(r), se = stats::sd(r) / sqrt(length(r)), games = length(r),
       seasons = sort(unique(tr$season)))
}

# ---- Play-by-play states ----------------------------------------------------------

load_states <- function(seasons) {
  p <- readRDS(PBP_PATH)
  p <- as.data.frame(p[p$season %in% seasons, c(
    "game_id", "season", "sequence_number", "type_text", "period_number", "clock_display_value",
    "home_score", "away_score", "team_id", "home_team_id", "away_team_id", "shooting_play", "scoring_play"
  )])
  p$game_id <- as.character(p$game_id)
  p$sequence_number <- as.numeric(p$sequence_number)
  p <- p[order(p$game_id, p$sequence_number), ]
  p$side <- ifelse(p$team_id == p$home_team_id, "home", ifelse(p$team_id == p$away_team_id, "away", NA))
  p$state <- NA_character_
  for (idx in split(seq_len(nrow(p)), p$game_id)) {
    p$state[idx] <- possession_states(p$type_text[idx], p$side[idx], p$shooting_play[idx] %in% TRUE, p$scoring_play[idx] %in% TRUE)
  }
  p$prev <- ave(p$state, p$game_id, FUN = function(s) c("none", head(s, -1)))
  p$clock_sec <- clock_to_sec(p$clock_display_value)
  # A game counts only if its feed ends on a decided score.
  last <- !duplicated(p$game_id, fromLast = TRUE)
  fin <- p[last, c("game_id", "home_score", "away_score")]
  fin <- fin[fin$home_score != fin$away_score, ]
  p <- p[p$game_id %in% fin$game_id, ]
  p$y <- as.numeric(setNames(fin$home_score > fin$away_score, fin$game_id)[p$game_id])
  p
}

derive_rates <- function(p) {
  owner <- ifelse(p$state %in% c("home", "loose_home"), "home", ifelse(p$state %in% c("away", "loose_away"), "away", NA))
  poss <- 0; pts <- 0
  for (idx in split(seq_len(nrow(p)), p$game_id)) {
    o <- owner[idx]; o <- o[!is.na(o)]
    poss <- poss + 1 + sum(o[-1] != o[-length(o)])
    last <- tail(idx, 1)
    pts <- pts + p$home_score[last] + p$away_score[last]
  }
  reb <- p$type_text %in% c("Offensive Rebound", "Defensive Rebound") & grepl("^loose", p$prev)
  act <- !is.na(p$side) & ((p$shooting_play %in% TRUE & !startsWith(p$type_text, "Free Throw")) | .poss_is_turnover(p$type_text))
  known <- act & p$prev %in% c("home", "away")
  follow_up <- c(FALSE, head(p$type_text, -1) %in% c("Offensive Foul", "Offensive Charge")) & grepl("Turnover", p$type_text)
  list(
    games = length(unique(p$game_id)),
    possessions_per_game = poss / length(unique(p$game_id)),
    points_per_possession = pts / poss,
    rebounds = sum(reb),
    offensive_rebound_rate = sum(reb & p$type_text == "Offensive Rebound") / sum(reb),
    actor_state_known = mean(p$prev[act] %in% c("home", "away")),
    actor_agreement = mean((p$prev == p$side)[known & !follow_up])
  )
}

#' Scored moments: plays with game time left and a pre-game margin. `m_site` is
#' the site-style pre-game margin (rating difference + home edge) and `p0` the
#' pre-game probability published from it (pnorm(m_site / WNBA_MARGIN_SIGMA)).
moments <- function(p, games, h) {
  p$m_site <- (games$rating_diff + h)[match(p$game_id, games$game_id)]
  p$f <- live_remaining_fraction(p$period_number, p$clock_sec)
  keep <- !is.na(p$m_site) & !is.na(p$f) & p$f > 0 & !is.na(p$period_number) & p$period_number >= 1 &
    !(p$type_text %in% c("End Period", "End Game"))
  p <- p[keep, ]
  p$p0 <- live_norm_cdf(p$m_site / WNBA_MARGIN_SIGMA)
  p$lead <- p$home_score - p$away_score
  p
}

#' The live model's starting margin for each moment: the shared pregameMargin()
#' rule applied to (m_site, p0) with the live sigma, so the tip-off value is p0.
live_margin <- function(mo, sigma) {
  g <- !duplicated(mo$game_id)
  m <- vapply(which(g), function(i) live_pregame_margin(mo$m_site[i], mo$p0[i], sigma)$margin, numeric(1))
  setNames(m, mo$game_id[g])[mo$game_id]
}

score <- function(mo, sigma, ppp, oreb) {
  a <- possession_points(mo$state, ppp, oreb)
  m <- unname(live_margin(mo, sigma))
  list(
    live = live_home_wp_in(mo$lead, mo$period_number, mo$clock_sec, m, sigma, a),
    score_only = live_home_wp_in(mo$lead, mo$period_number, mo$clock_sec, m, sigma, 0),
    pregame = mo$p0
  )
}

clip <- function(x) pmin(pmax(x, 1e-6), 1 - 1e-6)
log_loss <- function(w, y) mean(-(y * log(clip(w)) + (1 - y) * log(1 - clip(w))))
brier <- function(w, y) mean((w - y)^2)

fit_sigma <- function(mo, ppp, oreb) {
  ll <- vapply(SIGMA_GRID, function(s) log_loss(score(mo, s, ppp, oreb)$live, mo$y), numeric(1))
  list(value = SIGMA_GRID[which.min(ll)], grid_log_loss = setNames(ll, SIGMA_GRID))
}

calibration_table <- function(w, y) {
  bin <- cut(w, breaks = seq(0, 1, by = 0.1), include.lowest = TRUE)
  t <- data.frame(bin = levels(bin),
                  plays = as.integer(tapply(w, bin, length)),
                  mean_predicted = as.numeric(tapply(w, bin, mean)),
                  observed = as.numeric(tapply(y, bin, mean)))
  t$plays[is.na(t$plays)] <- 0L
  t
}

evaluate <- function(mo, sigma, ppp, oreb) {
  s <- score(mo, sigma, ppp, oreb)
  y <- mo$y
  q <- pmin(mo$period_number, 5L)
  by_q <- lapply(split(seq_along(y), q), function(i) list(
    plays = length(i), brier_live = brier(s$live[i], y[i]), brier_pregame = brier(s$pregame[i], y[i])))
  names(by_q) <- ifelse(names(by_q) == "5", "OT", paste0("Q", names(by_q)))
  # Brier gain over the pre-game baseline with a game-clustered standard error (the ratio
  # estimator's linearised variance; moments within a game are not independent). No random
  # resampling, so the interval is the same on every run.
  d <- tapply(((s$pregame - y)^2) - ((s$live - y)^2), mo$game_id, sum)
  n <- tapply(y, mo$game_id, length)
  gain <- sum(d) / sum(n)
  g <- length(d)
  se <- sqrt(g / (g - 1) * sum((d - gain * n)^2)) / sum(n)
  cal <- calibration_table(s$live, y)
  list(
    games = length(unique(mo$game_id)), plays = length(y),
    brier = c(live = brier(s$live, y), score_only = brier(s$score_only, y), pregame = brier(s$pregame, y)),
    log_loss = c(live = log_loss(s$live, y), score_only = log_loss(s$score_only, y), pregame = log_loss(s$pregame, y)),
    brier_gain_ci = gain + c(-1, 1) * stats::qnorm(0.975) * se,
    by_quarter = by_q,
    calibration = cal,
    calibration_mean_abs_pp = 100 * sum(cal$plays * abs(cal$mean_predicted - cal$observed), na.rm = TRUE) / sum(cal$plays),
    pregame_calibration = calibration_table(s$pregame[!duplicated(mo$game_id)], y[!duplicated(mo$game_id)])
  )
}

# ---- Report --------------------------------------------------------------------

write_outputs <- function(fit, used, ev, rates) {
  f4 <- function(x) sprintf("%.4f", x)
  pct <- function(x) sprintf("%.1f%%", 100 * x)
  cal_rows <- function(t) sprintf("| %s | %s | %s | %s | %+.1f |", t$bin, format(t$plays, big.mark = ","),
                                  ifelse(is.na(t$mean_predicted), "-", pct(t$mean_predicted)),
                                  ifelse(is.na(t$observed), "-", pct(t$observed)),
                                  100 * (t$observed - t$mean_predicted))
  q_rows <- vapply(names(ev$by_quarter), function(k) {
    b <- ev$by_quarter[[k]]
    sprintf("| %s | %s | %s | %s |", k, format(b$plays, big.mark = ","), f4(b$brier_live), f4(b$brier_pregame))
  }, character(1))
  lines <- c(
    "# WNBA in-game win probability: fit and held-out validation",
    "",
    sprintf("Generated by `tools/derive_live_wp.R` on %s (front-office#401).", format(Sys.Date())),
    "",
    "## Model",
    "",
    "The shared live formula (front-office#352, `shared-ui/live/wp/`) with WNBA settings:",
    "",
    "`P(home win) = Phi((lead + a + m * f) / (sigma * sqrt(f)))`",
    "",
    "- `f`: share of the 40-minute regulation left (four 10-minute quarters); in overtime, the 5-minute period's clock over 40 minutes.",
    "- `m`: pre-game expected home margin from the site's WNBA ratings, home edge included.",
    "- `a`: possession term (half a possession's value to the team with the ball; less after a miss while the rebound is loose).",
    "- A missing input gives no figure.",
    "",
    sprintf("## Settings (fitted on %s)", paste(range(TRAIN_SEASONS), collapse = "-")),
    "",
    "| setting | fitted | used (config.R) |",
    "|---|---|---|",
    sprintf("| home edge (points) | %.2f (SE %.2f, %d games, %s; 2020 bubble left out) | %.2f |",
            fit$home_edge$value, fit$home_edge$se, fit$home_edge$games, paste(fit$home_edge$seasons, collapse = ", "), used$home_edge),
    sprintf("| sigma (points) | %.1f (lowest in-game log loss; %.4f there vs %.4f at %.1f) | %.1f (WNBA_MARGIN_SIGMA, also the pre-game sigma) |",
            fit$sigma$value, min(fit$sigma$grid_log_loss), fit$sigma$grid_log_loss[[sprintf("%g", used$sigma)]], used$sigma, used$sigma),
    sprintf("| points per possession | %s | %s |", f4(rates$points_per_possession), used$ppp),
    sprintf("| offensive rebound rate | %s (%s rebounds) | %s |", f4(rates$offensive_rebound_rate), format(rates$rebounds, big.mark = ","), used$oreb),
    "",
    sprintf("Possession read check: on shots and turnovers, the team read from the plays before was known %.1f%% of the time and matched the acting team %.1f%% of the time.",
            100 * rates$actor_state_known, 100 * rates$actor_agreement),
    "",
    sprintf("## Held-out validation (%s: %d games, %s in-game moments)", paste(HOLDOUT_SEASONS, collapse = " and "), ev$games, format(ev$plays, big.mark = ",")),
    "",
    "Every play with time left is scored against the final result. The pre-game-only baseline holds the starting probability all game.",
    "",
    "| | in-game model | score only (no possession term) | pre-game only |",
    "|---|---|---|---|",
    sprintf("| Brier score | %s | %s | %s |", f4(ev$brier[["live"]]), f4(ev$brier[["score_only"]]), f4(ev$brier[["pregame"]])),
    sprintf("| log loss | %s | %s | %s |", f4(ev$log_loss[["live"]]), f4(ev$log_loss[["score_only"]]), f4(ev$log_loss[["pregame"]])),
    "",
    sprintf("Brier gain over pre-game only: %s; 95%% interval from a game-clustered standard error [%s, %s].",
            f4(ev$brier[["pregame"]] - ev$brier[["live"]]), f4(ev$brier_gain_ci[1]), f4(ev$brier_gain_ci[2])),
    "",
    "### By quarter",
    "",
    "| period | moments | Brier, in-game | Brier, pre-game only |",
    "|---|---:|---:|---:|",
    q_rows,
    "",
    sprintf("### Calibration (in-game model; mean absolute gap %.1f points)", ev$calibration_mean_abs_pp),
    "",
    "| predicted | moments | mean predicted | observed home wins | gap (points) |",
    "|---|---:|---:|---:|---:|",
    cal_rows(ev$calibration),
    "",
    "### Calibration of the pre-game starting point (one row per game)",
    "",
    "| predicted | games | mean predicted | observed home wins | gap (points) |",
    "|---|---:|---:|---:|---:|",
    cal_rows(ev$pregame_calibration),
    "",
    "The back-test rates teams by rolling point margin (strictly before tip-off), because the ratings published",
    "for a finished season already contain its results. The published curves start from the site's ratings."
  )
  writeLines(lines, "docs/live_wp_calibration.md", useBytes = TRUE)

  tab <- function(t) lapply(seq_len(nrow(t)), function(i) list(
    bin = t$bin[i], n = t$plays[i],
    mean_predicted = if (is.na(t$mean_predicted[i])) NULL else round(t$mean_predicted[i], 4),
    observed = if (is.na(t$observed[i])) NULL else round(t$observed[i], 4)))
  out <- list(
    schema_version = 1L,
    generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
    issue = "front-office#401",
    training_seasons = TRAIN_SEASONS,
    holdout_seasons = HOLDOUT_SEASONS,
    settings = list(
      regulation_minutes = LIVE_REGULATION_SEC / 60, quarter_minutes = LIVE_REGULATION_PERIOD_SEC / 60,
      overtime_minutes = LIVE_OT_PERIOD_SEC / 60,
      home_edge_points = used$home_edge, home_edge_fitted = round(fit$home_edge$value, 2),
      home_edge_fitted_se = round(fit$home_edge$se, 2), home_edge_games = fit$home_edge$games,
      margin_sigma = used$sigma, margin_sigma_fitted = fit$sigma$value,
      points_per_possession = used$ppp, offensive_rebound_rate = used$oreb
    ),
    holdout = list(
      games = ev$games, moments = ev$plays,
      brier = as.list(round(ev$brier, 4)), log_loss = as.list(round(ev$log_loss, 4)),
      brier_gain_ci95 = round(ev$brier_gain_ci, 4),
      by_quarter = lapply(ev$by_quarter, function(b) list(n = b$plays, brier_live = round(b$brier_live, 4), brier_pregame = round(b$brier_pregame, 4))),
      calibration = tab(ev$calibration),
      calibration_mean_abs_gap = round(ev$calibration_mean_abs_pp / 100, 4)
    )
  )
  jsonlite::write_json(out, WEB_JSON_LIVE_WP_VALIDATION, auto_unbox = TRUE, pretty = TRUE, digits = NA)
}

if (sys.nframe() == 0L) {
  box <- readRDS(BOX_PATH)
  box <- box[!is.na(box$team_score) & !is.na(box$opponent_team_score), ]
  games <- pregame_rating_diff(box)
  h <- fit_home_edge(games)
  message(sprintf("home edge fitted: %.3f (SE %.3f, %d games); config WNBA_HCA %.2f", h$value, h$se, h$games, WNBA_HCA))

  p <- load_states(c(TRAIN_SEASONS, HOLDOUT_SEASONS))
  rates <- derive_rates(p[p$season %in% TRAIN_SEASONS, ])
  print(unlist(rates), digits = 6)
  used <- list(home_edge = WNBA_HCA, sigma = WNBA_MARGIN_SIGMA,
               ppp = WNBA_LIVE_POINTS_PER_POSSESSION, oreb = WNBA_LIVE_OFFENSIVE_REBOUND_RATE)

  train <- moments(p[p$season %in% TRAIN_SEASONS, ], games, used$home_edge)
  sg <- fit_sigma(train, rates$points_per_possession, rates$offensive_rebound_rate)
  message(sprintf("in-game sigma fitted: %.1f; config WNBA_MARGIN_SIGMA %.1f", sg$value, WNBA_MARGIN_SIGMA))

  hold <- moments(p[p$season %in% HOLDOUT_SEASONS, ], games, used$home_edge)
  ev <- evaluate(hold, used$sigma, used$ppp, used$oreb)
  str(ev[c("games", "plays", "brier", "log_loss", "brier_gain_ci", "calibration_mean_abs_pp")])
  write_outputs(list(home_edge = h, sigma = sg), used, ev, rates)
  message(">>> derive_live_wp: wrote docs/live_wp_calibration.md and web/public/data/live_wp_validation.json")
}
