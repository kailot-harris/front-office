# Synthetic seasons in the real file formats (ESPN play-by-play, NBA Stats shots,
# stints) for the arena-effect study's tests and rehearsal. No real data.
# Each building adds the same amount to both teams' rim share (sd_arena).
ae_synth_season <- function(season, sd_team = .02, sd_arena = .03, shots = 40) {
  T <- 101:130; def <- setNames(rnorm(30, 0, sd_team), T); bld <- setNames(rnorm(30, 0, sd_arena), T)
  g <- expand.grid(home = T, away = T); g <- g[g$home != g$away, ]; g <- rbind(g, g[sample(nrow(g), 360), ]); g <- g[sample(nrow(g)), ]
  n <- nrow(g); g$id <- season * 1e4 + seq_len(n); g$date <- as.Date(paste0(season - 1, "-10-20")) + seq_len(n) %/% 8
  i <- rep(seq_len(n), each = 2 * shots); k <- length(i); play <- rep(seq_len(2 * shots), n)
  athome <- runif(k) < .5; off <- ifelse(athome, g$home[i], g$away[i]); de <- ifelse(athome, g$away[i], g$home[i])
  p <- pmin(pmax(.25 + def[as.character(de)] + bld[as.character(g$home[i])], .02), .6)
  z <- ifelse(runif(k) < p, 1L, sample(2:5, k, TRUE, c(.25, .2, .15, .4)))
  made <- runif(k) < c(.65, .43, .41, .38, .35)[z]; val <- c(2, 2, 2, 3, 3)[z]
  x <- c(25, 25, 25, 2.5, 25)[z]; y <- c(2, 9, 18, 2, 26)[z]
  late <- season >= 2025
  espn <- data.frame(id = seq_len(k), game_id = g$id[i], game_play_number = play, period_number = 1L + (play > shots), game_date = as.character(g$date[i]),
    team_id = off, home_team_id = g$home[i], away_team_id = g$away[i], shooting_play = TRUE, type_text = "Jump Shot",
    text = ifelse(val == 3, "misses 26-foot three point jumper", "misses shot"), scoring_play = made, score_value = ifelse(made, val, 0),
    season_type = 2L, coordinate_x_raw = x, coordinate_y_raw = y)
  if (season >= 2021) espn$points_attempted <- if (late) val else NA_real_
  nba <- data.frame(game_id = sprintf("002%07d", g$id[i] %% 1e7), team_id = 1610612000 + off, period = 1L, clock = "PT01M00.00S",
    shot_result = ifelse(made, "Made", "Missed"), shot_value = val, x_legacy = (x - 25) * 10, y_legacy = y * 10)
  one <- function(home, half) { tm <- if (home) g$home else g$away
    pl <- t(sapply(tm, function(a) paste0(a, "-", sample(8, 5))))
    data.frame(season = season, stint_key = rep(paste(g$id, half), 5), game_id = rep(g$id, 5), period = half, is_home = home,
               first_play = (half - 1) * shots + 1, last_play = half * shots, player_id = as.vector(pl)) }
  list(espn = espn, nba = nba, stints = rbind(one(TRUE, 1L), one(FALSE, 1L), one(TRUE, 2L), one(FALSE, 2L)))
}
