# ==============================================================================
# tools/q13_forecast_rederive.R - second derivation of the headline holdout
# scores of the first-three-quarters backtest (NBA_analytics#559).
#
# A different code path from tools/q13_forecast_study.R, on purpose:
#   * possessions: the per-play possession_states() loop in R/live_possession.R
#     and a plain loop over plays, not the vectorised R/fourth_quarter.R;
#   * points through three quarters: the running score at the last play of
#     quarter 3, not summed score changes;
#   * ratings: filter the team's earlier dates and sum, game by game;
#   * winners: the team box-score cache, not the play-by-play final score.
# The intercept, slope and k are read from the frozen model. The game list is
# the holdout games CSV the study wrote. Also prints one game worked in full.
#
# Usage: Rscript tools/q13_forecast_rederive.R     (after the holdout phase)
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
source("pbp_cache_utils.R")
source("R/live_possession.R")

SEED <- 559L
PBP_DIR <- Sys.getenv("Q13_PBP_DIR", file.path("..", "fourth-quarter-556", "cache", "q4"))
SHARED <- Sys.getenv("Q13_SHARED_CACHE", file.path("..", "..", "cache"))
BOX_PATH <- Sys.getenv("Q13_BOX", file.path("..", "..", "box_scores_cache.rds"))
OUT <- file.path("docs", "research")
FZ <- fromJSON(file.path(OUT, "q13_forecast_frozen.json"))
HOLD <- fromJSON(file.path(OUT, "q13_forecast_holdout_results.json"))
games <- read.csv(file.path(OUT, "q13_forecast_holdout_games.csv"), stringsAsFactors = FALSE)
games$game_id <- as.character(games$game_id); games$game_date <- as.Date(games$game_date)

one_game <- function(p) {
  p <- p[order(p$game_play_number), ]
  side <- ifelse(!is.na(p$team_id) & p$team_id == p$home_team_id, "home",
                 ifelse(!is.na(p$team_id) & p$team_id == p$away_team_id, "away", NA))
  type <- as.character(p$type_text); type[is.na(type)] <- ""
  shooting <- !is.na(p$shooting_play) & as.logical(p$shooting_play)
  scoring <- !is.na(p$scoring_play) & as.logical(p$scoring_play)
  st <- possession_states(type, side, shooting, scoring)
  cnt <- c(home = 0, away = 0)
  prev_owner <- NA; prev_state <- "none"; prev_period <- NA
  for (i in seq_len(nrow(p))) {
    per <- p$period_number[i]
    if (is.na(prev_period) || per != prev_period) { prev_owner <- NA; prev_state <- "none" }
    owner <- sub("^loose_", "", st[i]); if (owner == "none") owner <- NA
    if (per <= 3 && !is.na(owner) && (is.na(prev_owner) || owner != prev_owner)) {
      cnt[owner] <- cnt[owner] + 1
      if (prev_state == "none" && !is.na(side[i]) && side[i] != owner) cnt[side[i]] <- cnt[side[i]] + 1
    }
    prev_owner <- owner; prev_state <- st[i]; prev_period <- per
  }
  q3 <- p[p$period_number <= 3, ]
  c(home_pts = max(as.numeric(q3$home_score)), away_pts = max(as.numeric(q3$away_score)),
    home_poss = cnt[["home"]], away_poss = cnt[["away"]])
}

rows <- list()
for (s in c(2025L, 2026L)) {
  f <- if (s == 2026L) file.path(SHARED, "nba_pbp_2026.rds") else file.path(PBP_DIR, "pbp_2025.rds")
  d <- as.data.frame(pbp_apply_play_order(as.data.frame(readRDS(f)), tag = "rederive"))
  d$game_id <- as.character(d$game_id)
  for (cl in c("team_id", "home_team_id", "away_team_id")) d[[cl]] <- as.character(d[[cl]])
  d <- d[d$game_id %in% games$game_id[games$season == s], ]
  d <- d[!duplicated(d[, c("game_id", "game_play_number", "type_text", "team_id", "home_score", "away_score",
                           "clock_display_value", "period_number", "scoring_play", "shooting_play", "score_value",
                           "game_date", "season_type", "home_team_id", "away_team_id", "home_team_abbrev", "away_team_abbrev")]), ]
  message(sprintf("%d: %d games, per-play loop ...", s, length(unique(d$game_id))))
  sp <- split(d, d$game_id)
  m <- t(vapply(sp, one_game, numeric(4)))
  rows[[as.character(s)]] <- data.frame(game_id = rownames(m), m, stringsAsFactors = FALSE)
}
q <- do.call(rbind, rows)
g <- merge(games, q, by = "game_id")
if (nrow(g) != nrow(games)) stop("games lost in the merge")
box <- readRDS(BOX_PATH)
hb <- box[box$team_home_away == "home", c("game_id", "team_winner")]
g$box_home_win <- as.numeric(as.logical(hb$team_winner[match(g$game_id, as.character(hb$game_id))]))
if (anyNA(g$box_home_win)) stop("a holdout game is missing from the box-score cache")

# team-game rows, then each game's ratings by filter-and-sum
tgm <- rbind(data.frame(season = g$season, date = g$game_date, team = g$home, pf = g$home_pts, nf = g$home_poss, pa = g$away_pts, na = g$away_poss),
             data.frame(season = g$season, date = g$game_date, team = g$away, pf = g$away_pts, nf = g$away_poss, pa = g$home_pts, na = g$home_poss))
rate <- function(season, team, date) {
  e <- tgm[tgm$season == season & tgm$team == team & tgm$date < date, ]
  if (!nrow(e)) return(c(n = 0, r = 0, pf = 0, nf = 0, pa = 0, na = 0))
  c(n = nrow(e), r = 100 * (sum(e$pf) / sum(e$nf) - sum(e$pa) / sum(e$na)), pf = sum(e$pf), nf = sum(e$nf), pa = sum(e$pa), na = sum(e$na))
}
H <- t(mapply(rate, g$season, g$home, g$game_date)); A <- t(mapply(rate, g$season, g$away, g$game_date))
co <- function(m) FZ$coefficients[FZ$coefficients$model == m, ]
kb <- FZ$k$b
g$p_b <- plogis(co("b")$intercept + co("b")$slope * (H[, "r"] - A[, "r"]))
g$p_b_shrunk <- plogis(co("b_shrunk")$intercept + co("b_shrunk")$slope *
                         (H[, "n"] / (H[, "n"] + kb) * H[, "r"] - A[, "n"] / (A[, "n"] + kb) * A[, "r"]))
reg <- g$season_type == 2
study <- HOLD$pooled$scores
sv <- function(m, col) study[[col]][study$set == "holdout_regular_all" & study$model == m]
res <- data.frame(model = c("b", "b_shrunk"),
                  games = sum(reg),
                  brier_rederived = c(mean((g$p_b[reg] - g$box_home_win[reg])^2), mean((g$p_b_shrunk[reg] - g$box_home_win[reg])^2)),
                  brier_study = c(sv("b", "brier"), sv("b_shrunk", "brier")),
                  study_games = c(sv("b", "games"), sv("b_shrunk", "games")))
res$abs_difference <- abs(res$brier_rederived - res$brier_study)
res$largest_probability_gap_vs_csv <- c(max(abs(g$p_b[reg] - g$b[reg])), max(abs(g$p_b_shrunk[reg] - g$b_shrunk[reg])))
print(res, digits = 8)

# one regular-season game worked in full (seeded pick among games with 30+ earlier games a side)
set.seed(SEED)
i <- sample(which(reg & H[, "n"] >= 30 & A[, "n"] >= 30), 1)
ex <- list(game_id = g$game_id[i], date = format(g$game_date[i]), home = g$home[i], away = g$away[i],
           home_earlier_games = H[i, "n"], home_q13_points_for = H[i, "pf"], home_q13_possessions = H[i, "nf"],
           home_q13_points_against = H[i, "pa"], home_q13_opponent_possessions = H[i, "na"], home_rating = H[i, "r"],
           away_earlier_games = A[i, "n"], away_q13_points_for = A[i, "pf"], away_q13_possessions = A[i, "nf"],
           away_q13_points_against = A[i, "pa"], away_q13_opponent_possessions = A[i, "na"], away_rating = A[i, "r"],
           intercept = co("b")$intercept, slope = co("b")$slope, forecast_b = g$p_b[i],
           k = kb, intercept_shrunk = co("b_shrunk")$intercept, slope_shrunk = co("b_shrunk")$slope, forecast_b_shrunk = g$p_b_shrunk[i],
           home_points = g$home_points[i], away_points = g$away_points[i], home_won_box_cache = g$box_home_win[i],
           brier_b = (g$p_b[i] - g$box_home_win[i])^2, brier_b_shrunk = (g$p_b_shrunk[i] - g$box_home_win[i])^2)
ex <- lapply(ex, unname)
str(ex)
write(toJSON(list(issue = 559L, note = "second derivation of the holdout regular-season Brier, different code path",
                  generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), results = res, worked_game = ex),
             auto_unbox = TRUE, digits = 6, na = "null", pretty = TRUE), file.path(OUT, "q13_forecast_rederive.json"))
