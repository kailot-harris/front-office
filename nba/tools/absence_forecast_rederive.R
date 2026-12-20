# ==============================================================================
# tools/absence_forecast_rederive.R - second derivation of the headline of the
# missing-players forecast study (NBA_analytics#569). Research only.
#
# A different code path and a different source:
#  1. The headline holdout Brier difference (miss minus ref) straight from the
#     saved per-game CSV.
#  2. The missing share rebuilt from the PLAYER BOX SCORE (minutes, not
#     play-by-play), with a plain filter-and-sum per team-game (not ab_absence()),
#     then the frozen `miss` model applied and scored again.
#  3. Per team-game agreement of the two absent-regular lists (box vs play-by-play).
# Writes docs/research/absence_forecast_rederive.json. Seed 569 (no randomness used).
# Usage: Rscript tools/absence_forecast_rederive.R
# ==============================================================================
suppressWarnings(suppressMessages(library(jsonlite)))
SHARED <- Sys.getenv("ABS_SHARED_CACHE", file.path("..", "..", "cache"))
OUT <- file.path("docs", "research")
FZ <- fromJSON(file.path(OUT, "absence_forecast_frozen.json"), simplifyVector = TRUE)
g <- read.csv(file.path(OUT, "absence_forecast_holdout_games.csv"), stringsAsFactors = FALSE)
g$game_id <- as.character(g$game_id)
reg <- g$season_type == 2
brier <- function(p, y) mean((p - y)^2)
part1 <- list(games = sum(reg), ref = brier(g$ref[reg], g$home_win[reg]), miss = brier(g$miss[reg], g$home_win[reg]),
              value = brier(g$value[reg], g$home_win[reg]))
part1$miss_minus_ref <- part1$miss - part1$ref
part1$value_minus_ref <- part1$value - part1$ref

# 2. box-score route
box <- readRDS(file.path(SHARED, "player_box_scores_cache.rds"))
box <- box[as.integer(box$season) %in% c(2025L, 2026L) & box$game_id %in% g$game_id, ]
box$game_id <- as.character(box$game_id); box$player <- as.character(box$athlete_id)
box$min <- suppressWarnings(as.numeric(box$minutes)); box$min[is.na(box$min)] <- 0
box$side <- box$home_away
box$date <- as.Date(box$game_date)
box$season <- as.integer(box$season)
box$team <- as.character(box$team_id)
played <- box[box$min > 0, ]
tgames <- unique(box[, c("season", "game_id", "date", "team", "side")])
miss_box <- numeric(nrow(tgames)); lists_box <- character(nrow(tgames))
for (i in seq_len(nrow(tgames))) {
  t <- tgames[i, ]
  e <- played[played$season == t$season & played$team == t$team & played$date < t$date, ]
  ngames <- length(unique(e$game_id))
  if (ngames < 3) next
  w <- tapply(e$min, e$player, sum) / sum(e$min)
  here <- played$player[played$game_id == t$game_id & played$team == t$team]
  cand <- names(w)[w >= 0.05 & !names(w) %in% here]
  keep <- vapply(cand, function(p) { z <- played[played$season == t$season & played$player == p & played$date < t$date, ]
    z$team[which.max(z$date)] == t$team }, TRUE)
  miss_box[i] <- sum(w[cand[keep]])
  lists_box[i] <- paste(sort(cand[keep]), collapse = ";")
}
tgames$miss_box <- miss_box; tgames$list_box <- lists_box
h <- tgames[tgames$side == "home", ]; a <- tgames[tgames$side == "away", ]
g$miss_home_box <- h$miss_box[match(g$game_id, h$game_id)]
g$miss_away_box <- a$miss_box[match(g$game_id, a$game_id)]
ok <- reg & !is.na(g$miss_home_box) & !is.na(g$miss_away_box)
co_ref <- unlist(FZ$coefficients$ref); co_m <- unlist(FZ$coefficients$miss)
D <- (qlogis(g$ref) - co_ref[1]) / co_ref[2]            # the rating difference, backed out of the saved forecast
p_box <- plogis(co_m[1] + co_m[2] * D + co_m[3] * (g$miss_away_box - g$miss_home_box))
part2 <- list(games = sum(ok), not_in_box = sum(reg) - sum(ok),
              ref = brier(g$ref[ok], g$home_win[ok]), miss_box = brier(p_box[ok], g$home_win[ok]),
              miss_pbp_same_games = brier(g$miss[ok], g$home_win[ok]),
              correlation_of_missing_share_difference = cor(g$miss_away_box[ok] - g$miss_home_box[ok], g$miss_diff[ok]),
              note = "rating difference backed out of the saved ref forecast (rounded to 5 decimals)")
part2$miss_box_minus_ref <- part2$miss_box - part2$ref

# 3. absent lists, box vs play-by-play (play-by-play lists from the study's cache)
S <- lapply(c(2025L, 2026L), function(s) readRDS(file.path("cache", "absence", sprintf("season_%d.rds", s))))
source("pbp_cache_utils.R"); source("R/fourth_quarter.R"); source("R/absence_forecast.R")
pg <- do.call(rbind, lapply(S, `[[`, "pg")); tgm <- do.call(rbind, lapply(S, function(x) x$tg[, c("season", "game_id", "game_date", "team")]))
ab <- ab_absence(pg, tgm, 0.05, 3L, 30000)
abs_pbp <- ab$absent[ab$absent$game_id %in% g$game_id[reg], ]
key_pbp <- paste(abs_pbp$game_id, abs_pbp$player)
bl <- tgames[tgames$game_id %in% g$game_id[reg] & tgames$list_box != "", ]
key_box <- unlist(mapply(function(gid, l) paste(gid, strsplit(l, ";")[[1]]), bl$game_id, bl$list_box, USE.NAMES = FALSE))
part3 <- list(absent_regulars_pbp = length(key_pbp), absent_regulars_box = length(key_box),
              in_both = length(intersect(key_pbp, key_box)),
              pbp_only = length(setdiff(key_pbp, key_box)), box_only = length(setdiff(key_box, key_pbp)),
              pbp_only_examples = head(setdiff(key_pbp, key_box), 15), box_only_examples = head(setdiff(key_box, key_pbp), 15))
# the pbp-only and box-only cases: did the player play per the other source?
pb <- strsplit(setdiff(key_pbp, key_box), " ")
part3$pbp_only_with_box_minutes <- sum(vapply(pb, function(x) any(box$game_id == x[1] & box$player == x[2] & box$min > 0), TRUE))
bo <- strsplit(setdiff(key_box, key_pbp), " ")
part3$box_only_appearing_in_pbp <- sum(vapply(bo, function(x) any(pg$game_id == x[1] & pg$player == x[2]), TRUE))

write(toJSON(list(issue = 569L, generated_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
                  from_saved_csv = part1, box_score_route = part2, absent_lists_box_vs_pbp = part3),
             auto_unbox = TRUE, digits = 5, na = "null", pretty = TRUE), file.path(OUT, "absence_forecast_rederive.json"))
print(part1); print(part2); print(part3)
