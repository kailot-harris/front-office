# ==============================================================================
# tools/derive_live_possession.R - possession term for the live win probability
#
# 1. Derives the two inputs of the possession term from a finished season's
#    play-by-play, reading possession with R/live_possession.R (the mirror of
#    web/lib/live/possession.ts):
#      points per possession  = all points / possessions
#      offensive rebound rate = offensive / all rebounds that follow a missed shot
# 2. Back-tests the possession-aware live win probability against the score-only
#    formula on the next season's games to date, scoring every play against the
#    final result, with the logged pre-game margin (as the live page uses it).
# 3. Writes docs/live_possession_backtest.md.
#
# The values used live are config.R LIVE_POINTS_PER_POSSESSION and
# LIVE_OFFENSIVE_REBOUND_RATE; this script prints what the data says next to them
# and back-tests the config values. Not a pipeline stage: re-run once a season.
#
# Usage: Rscript tools/derive_live_possession.R [derive_season] [test_season]
#   defaults 2026 2027 (hoopR season years). Play-by-play is read from
#   $NBA_PBP_CACHE_DIR (read-only; e.g. the primary checkout's cache/) or cache/.
# ==============================================================================

local({
  argv <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", argv[grepl("^--file=", argv)])
  if (length(f)) setwd(normalizePath(dirname(dirname(f[1])), winslash = "/", mustWork = FALSE))
})
source("config.R")
source("R/live_possession.R")

args <- commandArgs(trailingOnly = TRUE)
DERIVE_SEASON <- if (length(args) >= 1) args[1] else "2026"
TEST_SEASON   <- if (length(args) >= 2) args[2] else "2027"
CACHE_DIR <- Sys.getenv("NBA_PBP_CACHE_DIR", "cache")

load_pbp_states <- function(season) {
  p <- as.data.frame(readRDS(file.path(CACHE_DIR, sprintf("nba_pbp_%s.rds", season))))
  p <- p[order(p$game_id, p$sequence_number), ]
  p$side <- ifelse(p$team_id == p$home_team_id, "home", ifelse(p$team_id == p$away_team_id, "away", NA))
  p$state <- NA_character_
  for (g in split(seq_len(nrow(p)), p$game_id)) {
    p$state[g] <- possession_states(p$type_text[g], p$side[g], p$shooting_play[g] %in% TRUE, p$scoring_play[g] %in% TRUE)
  }
  p$prev <- ave(p$state, p$game_id, FUN = function(s) c("none", head(s, -1)))
  p
}

derive_rates <- function(p) {
  owner <- ifelse(p$state %in% c("home", "loose_home"), "home", ifelse(p$state %in% c("away", "loose_away"), "away", NA))
  poss <- 0; pts <- 0
  for (g in split(seq_len(nrow(p)), p$game_id)) {
    o <- owner[g]; o <- o[!is.na(o)]
    poss <- poss + 1 + sum(o[-1] != o[-length(o)])
    last <- tail(g, 1)
    pts <- pts + p$home_score[last] + p$away_score[last]
  }
  reb <- p$type_text %in% c("Offensive Rebound", "Defensive Rebound") & grepl("^loose", p$prev)
  # Check: on a shot or turnover, the state before it should be the acting side.
  act <- !is.na(p$side) & ((p$shooting_play %in% TRUE & !startsWith(p$type_text, "Free Throw")) | .poss_is_turnover(p$type_text))
  known <- act & p$prev %in% c("home", "away")
  # An offensive foul is followed by its turnover play; both say the same thing.
  follow_up <- c(FALSE, head(p$type_text, -1) %in% c("Offensive Foul", "Offensive Charge")) & grepl("Turnover", p$type_text)
  list(
    games = length(unique(p$game_id)),
    possessions_per_game = poss / length(unique(p$game_id)),
    points_per_possession = pts / poss,
    rebounds = sum(reb),
    offensive_rebound_rate = sum(reb & p$type_text == "Offensive Rebound") / sum(reb),
    actor_plays = sum(act),
    actor_state_known = mean(p$prev[act] %in% c("home", "away")),
    actor_agreement = mean((p$prev == p$side)[known & !follow_up])
  )
}

pregame_margins <- function(sigma) {
  lg <- as.data.frame(readRDS(file.path(CACHE_DIR, "prediction_accuracy_log.rds")))
  lg <- lg[!duplicated(lg$game_id), ]
  m <- lg$predicted_margin; pr <- lg$predicted_home_win_prob
  # Same rule as web/lib/live/liveWp.ts pregameMargin(): use the logged margin unless it
  # misses the logged probability by more than the tip-off gate, then back it out.
  gate <- 0.01
  imp <- !is.na(pr) & pr > 0 & pr < 1 & (is.na(m) | abs(pnorm(m / sigma) - pr) > gate)
  m[imp] <- sigma * qnorm(pr[imp])
  setNames(m, as.character(lg$game_id))
}

clock_sec <- function(x) {
  x <- as.character(x)
  ifelse(grepl(":", x), as.numeric(sub(":.*", "", x)) * 60 + as.numeric(sub(".*:", "", x)), suppressWarnings(as.numeric(x)))
}

backtest <- function(p, ppp, oreb, sigma) {
  p$m <- pregame_margins(sigma)[as.character(p$game_id)]
  p <- p[!is.na(p$m), ]
  last <- !duplicated(p$game_id, fromLast = TRUE)
  win <- setNames(as.numeric(p$home_score[last] > p$away_score[last]), p$game_id[last])
  p$y <- win[as.character(p$game_id)]
  per <- p$period_number; cl <- clock_sec(p$clock_display_value)
  f <- ifelse(per <= 4, (4 - per) * 720 + pmin(cl, 720), pmin(cl, 300)) / 2880
  keep <- !is.na(f) & f > 0 & !(p$type_text %in% c("End Period", "End Game"))
  p <- p[keep, ]; f <- f[keep]
  lead <- p$home_score - p$away_score
  adj <- possession_points(p$state, ppp, oreb)
  wp0 <- pnorm((lead + p$m * f) / (sigma * sqrt(f)))
  wp1 <- pnorm((lead + adj + p$m * f) / (sigma * sqrt(f)))
  clip <- function(x) pmin(pmax(x, 1e-6), 1 - 1e-6)
  ll <- function(w) -(p$y * log(clip(w)) + (1 - p$y) * log(1 - clip(w)))
  l0 <- ll(wp0); l1 <- ll(wp1)
  late <- f <= 300 / 2880
  d <- tapply(l1 - l0, p$game_id, sum); n <- tapply(l1 - l0, p$game_id, length)
  set.seed(20261204)
  boot <- replicate(2000, { i <- sample(length(d), replace = TRUE); sum(d[i]) / sum(n[i]) })
  list(
    games = length(d), plays = length(l0),
    ll = c(score_only = mean(l0), possession = mean(l1)),
    brier = c(score_only = mean((wp0 - p$y)^2), possession = mean((wp1 - p$y)^2)),
    late_plays = sum(late),
    ll_late = c(score_only = mean(l0[late]), possession = mean(l1[late])),
    diff = mean(l1 - l0), ci = unname(quantile(boot, c(0.025, 0.975)))
  )
}

write_report <- function(r, b, path = "docs/live_possession_backtest.md") {
  f4 <- function(x) sprintf("%.4f", x); f5 <- function(x) sprintf("%.5f", x)
  gate <- b$ci[2] < 0
  lines <- c(
    "# Live win probability: possession term back-test",
    "",
    sprintf("Generated by `tools/derive_live_possession.R` on %s.", format(Sys.Date())),
    "",
    "## Model",
    "",
    "`P(home win) = Phi((lead + a + m * f) / (sigma * sqrt(f)))`, where `a` is the possession term in home points:",
    "",
    "- `+V/2` when home has the ball, `-V/2` when away has it",
    "- after a missed shot, the shooter's side is worth `(2p - 1) * V/2` until the rebound",
    "- `0` when possession is unknown (tip-off, between periods)",
    "",
    "`V` is points per possession and `p` the offensive rebound rate. So a steal or other turnover moves the",
    "lead term by `V`, a defensive rebound by `p * V`, an offensive rebound and a miss (or block) by `(1 - p) * V`.",
    "",
    sprintf("## Derivation (season %s, %d games)", DERIVE_SEASON, r$games),
    "",
    "| | from the data | config.R (used live) |",
    "|---|---|---|",
    sprintf("| points per possession | %s | %s |", f4(r$points_per_possession), LIVE_POINTS_PER_POSSESSION),
    sprintf("| offensive rebound rate | %s (%s rebounds) | %s |", f4(r$offensive_rebound_rate), format(r$rebounds, big.mark = ","), LIVE_OFFENSIVE_REBOUND_RATE),
    sprintf("| possessions per game (both teams) | %.1f | |", r$possessions_per_game),
    "",
    sprintf("Possession check: on %s shots and turnovers, the side read from the plays before it was known %.1f%% of the time and matched the acting team %.1f%% of the time.",
            format(r$actor_plays, big.mark = ","), 100 * r$actor_state_known, 100 * r$actor_agreement),
    "",
    sprintf("## Back-test (season %s to date, %d games with a logged pre-game margin, %s plays)", TEST_SEASON, b$games, format(b$plays, big.mark = ",")),
    "",
    "Every in-play moment is scored against the final result.",
    "",
    "| | possession-aware | score-only (before) |",
    "|---|---|---|",
    sprintf("| log loss | %s | %s |", f5(b$ll[["possession"]]), f5(b$ll[["score_only"]])),
    sprintf("| Brier | %s | %s |", f5(b$brier[["possession"]]), f5(b$brier[["score_only"]])),
    sprintf("| log loss, last 5 minutes and OT (%s plays) | %s | %s |", format(b$late_plays, big.mark = ","), f5(b$ll_late[["possession"]]), f5(b$ll_late[["score_only"]])),
    "",
    sprintf("Log-loss difference (possession - score-only): %s; game-clustered bootstrap 95%% interval [%s, %s].", f5(b$diff), f5(b$ci[1]), f5(b$ci[2])),
    "",
    if (gate) "**Gate passed**: the possession-aware formula is better, and the interval excludes zero." else "**Gate not passed**: do not ship the possession term."
  )
  writeLines(lines, path, useBytes = TRUE)
  invisible(gate)
}

if (sys.nframe() == 0L || identical(Sys.getenv("NBA_RUN_DERIVE_POSSESSION"), "1")) {
  r <- derive_rates(load_pbp_states(DERIVE_SEASON))
  str(r)
  b <- backtest(load_pbp_states(TEST_SEASON), LIVE_POINTS_PER_POSSESSION, LIVE_OFFENSIVE_REBOUND_RATE, MARGIN_SIGMA)
  str(b)
  gate <- write_report(r, b)
  message(sprintf(">>> derive_live_possession: wrote docs/live_possession_backtest.md (gate %s)", if (gate) "passed" else "NOT passed"))
}
