# ==============================================================================
# What the in-season ratings change (NBA_analytics#637) would have done to this
# season's logged forecasts. Exploratory: reads only, writes one CSV, tunes nothing.
#   NBA_COMPARE_CACHE=<cache folder> Rscript tools/in_season_ratings_compare.R <out.csv>
# Each forecast is redone as of the date it was logged, with games before that date.
# Simplifications: line-ups come from the last team each player appeared for (dated
# rosters start on 2026-12-14), injuries are not applied to either version, and the
# game's uncertainty (sigma_game) stays as logged.
# ==============================================================================
suppressPackageStartupMessages(library(dplyr))
out <- commandArgs(TRUE)[1]; if (is.na(out)) stop("give the output file")
cache <- Sys.getenv("NBA_COMPARE_CACHE"); if (!dir.exists(cache)) stop("NBA_COMPARE_CACHE is not a folder")
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
bu <- new.env(parent = globalenv()); source("roster_bottom_up_engine.R", local = bu)
bu$CACHE_DIR <- cache; bu$CACHE_PLAYER_BOX <- file.path(cache, "player_box_scores_cache.rds")
SE <- bu$CURRENT_SEASON; BOX_SHARE <- .35 + .20 + .20   # the shots and profile ratings are built on the box-score rating

box <- as.data.frame(readRDS(file.path(cache, sprintf("nba_player_box_%d.rds", SE))))
prev <- as.data.frame(readRDS(bu$CACHE_PLAYER_BOX)); prev <- prev[prev$season == SE - 1, ]
ens <- as.data.frame(readRDS(file.path(cache, "ensemble_team_ratings.rds"))); teams <- sort(as.character(ens$team_name))
last_team <- function(x, D) {
  x <- x[as.Date(x$game_date) < D & x$team_name %in% teams, ]; x <- x[order(as.Date(x$game_date)), ]; x <- x[!duplicated(x$athlete_id, fromLast = TRUE), ]
  data.frame(team_name = as.character(x$team_name), player_id = as.integer(x$athlete_id), player_name = as.character(x$athlete_display_name),
             position = as.character(x$athlete_position_abbreviation), stringsAsFactors = FALSE)
}
regulars <- { m <- tapply(as.numeric(prev$minutes), prev$athlete_id, sum, na.rm = TRUE); as.integer(names(m)[m >= 1200]) }
rosters_on <- function(D) { a <- last_team(box, D); b <- last_team(prev, D); as_tibble(rbind(a, b[b$player_id %in% setdiff(regulars, a$player_id), ])) }
team_ratings <- function(ro, P) { v <- vapply(teams, function(t) bu$compute_team_live_rating(t, ro, P)$net_rating, 0); v - mean(v) }
off <- bu$get_player_bpm_ratings(in_season = FALSE)
change_on <- function(D, ro = rosters_on(D)) team_ratings(ro, bu$get_player_bpm_ratings(in_season = TRUE, as_of = D)) - team_ratings(ro, off)

L <- as.data.frame(readRDS(file.path(cache, "prediction_accuracy_log.rds")))
L <- L[L$season == SE & L$log_source == "LOGGED_PREGAME" & L$status == "RESOLVED" & is.finite(L$sigma_game) & !is.na(L$target_home_win), ]
if (anyDuplicated(L$game_id)) stop("a game is logged twice")
L$as_of <- as.Date(format(as.POSIXct(L$prediction_timestamp, tz = "UTC"), "%Y-%m-%d", tz = "America/New_York"))
if (any(L$as_of > as.Date(L$game_date))) stop("a forecast is dated after its game")
gap <- rowSums(L[, c("comp_bottom_up", "comp_rapm", "comp_shot_fatigue", "comp_embeddings", "comp_home_court")]) + ifelse(is.na(L$comp_schedule), 0, L$comp_schedule)
redo <- pnorm(gap / L$sigma_game); cat(sprintf("stored parts give back the logged chance within %.4f\n", max(abs(redo - L$predicted_home_win_prob))))
if (max(abs(redo - L$predicted_home_win_prob)) > .002) stop("the logged forecasts could not be rebuilt from their parts")
days <- sort(unique(L$as_of)); ch <- lapply(days, change_on); names(ch) <- format(days)
L$change <- mapply(function(d, h, a) BOX_SHARE * unname(ch[[d]][h] - ch[[d]][a]), format(L$as_of), L$home_team, L$away_team)
if (anyNA(L$change)) stop("a team has no rating")
clip <- function(p) pmin(.9999, pmax(.0001, p)); L$now <- clip(redo); L$new <- clip(pnorm((gap + L$change) / L$sigma_game)); y <- as.numeric(L$actual_winner == L$home_team)
if (!identical(y == 1, L$target_home_win == "Win") || any(!L$actual_winner %in% teams)) stop("the logged result and the logged winner disagree")
ll <- function(p) -(y * log(p) + (1 - y) * log(1 - p)); slope <- function(p, i = TRUE) unname(coef(glm(y[i] ~ qlogis(p[i]), family = binomial()))[2])
report <- function(name, i) { if (sum(i) < 20) return(cat(sprintf("%s: %d games, too few\n", name, sum(i))))
  cat(sprintf("%s: %d games | log-loss %.4f now, %.4f changed | slope %.2f, %.2f | favorites won %d, %d | average favorite chance %.3f, %.3f\n", name, sum(i), mean(ll(L$now)[i]), mean(ll(L$new)[i]),
    slope(L$now, i), slope(L$new, i), sum(((L$now >= .5) == y)[i]), sum(((L$new >= .5) == y)[i]), mean(pmax(L$now, 1 - L$now)[i]), mean(pmax(L$new, 1 - L$new)[i]))) }
report("all logged forecasts with stored parts", rep(TRUE, nrow(L)))
report("made within a day of the game", as.Date(L$game_date) - L$as_of <= 1); report("made earlier in the week", as.Date(L$game_date) - L$as_of > 1)
set.seed(637); g <- ll(L$now) - ll(L$new)
for (b in c("week", "home team")) { k <- if (b == "week") format(as.Date(L$game_date), "%G-%V") else L$home_team; s <- split(seq_along(g), k)
  v <- replicate(2000, { i <- unlist(s[sample(length(s), replace = TRUE)]); mean(g[i]) }); cat(sprintf("gain %.4f (%.4f to %.4f; %d %s blocks)\n", mean(g), quantile(v, .025), quantile(v, .975), length(s), b)) }
write.csv(L[, c("game_id", "game_date", "as_of", "home_team", "away_team", "target_home_win", "now", "new", "change", "sigma_game")], out, row.names = FALSE)

# --- what it would do to the season projections, on the current published ratings ---
D <- max(as.Date(box$game_date)) + 1; d <- change_on(D, as_tibble(as.data.frame(readRDS(file.path(cache, "active_rosters_cache.rds")))))
r0 <- setNames(as.numeric(ens$ensemble_net_rating), ens$team_name)[teams]; r1 <- r0 + BOX_SHARE * d
S <- as.data.frame(readRDS(file.path(cache, sprintf("matchups_schedule_%d.rds", SE)))); S <- S[as.Date(S$game_date) >= D & S$home_short_display_name %in% teams & S$away_short_display_name %in% teams, ]
wins <- function(r) { p <- pnorm((r[S$home_short_display_name] - r[S$away_short_display_name] + 2.4) / 11.8); h <- tapply(p, factor(S$home_short_display_name, teams), sum); a <- tapply(1 - p, factor(S$away_short_display_name, teams), sum); ifelse(is.na(h), 0, h) + ifelse(is.na(a), 0, a) }
z <- data.frame(team = teams, rating_now = r0, rating_changed = round(r1, 2), wins_left_change = round(wins(r1) - wins(r0), 1), row.names = NULL)
cat(sprintf("\nteam ratings as of %s: standard deviation %.2f now, %.2f changed; %d games left (simple estimate, not the season simulator)\n", D, sd(r0), sd(r1), nrow(S)))
print(z[order(-z$wins_left_change), ], row.names = FALSE)
