# ==============================================================================
# tests/test_home_advantage.R  (WNBA_analytics#398)
#
# Unit tests for R/home_advantage.R. Synthetic inputs only (no cache files).
# Base R + dplyr, [PASS]/[FAIL] lines, non-zero exit on failure (repo convention).
# Usage (repo root): Rscript tests/test_home_advantage.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE) else base
})
setwd(REPO_ROOT)
suppressPackageStartupMessages(library(dplyr))
source("rolling_margin_model.R")
source("R/home_advantage.R")

failures <- 0L; checks <- 0L
check <- function(ok, label) {
  checks <<- checks + 1L
  if (isTRUE(ok)) cat("[PASS]", label, "\n") else { failures <<- failures + 1L; cat("[FAIL]", label, "\n") }
}

# ---- a small synthetic league: 4 teams, double round robin x3, one season ----
make_box <- function(season = 2030L, seed = 1L, start = as.Date("2030-05-01")) {
  set.seed(seed)
  teams <- c("AAA", "BBB", "CCC", "DDD")
  rows <- list(); gid <- 0L; day <- 0L
  for (rep in 1:3) for (i in teams) for (j in teams) if (i != j) {
    gid <- gid + 1L; day <- (gid + 1L) %/% 2L
    hs <- 80L + sample(0:20, 1); as <- 80L + sample(0:20, 1); if (hs == as) hs <- hs + 1L
    d <- start + day
    id <- paste0(season, sprintf("%03d", gid))
    rows[[length(rows) + 1]] <- data.frame(game_id = id, season = season, season_type = 2L, game_date = d,
      team_short_display_name = i, team_abbreviation = i, opponent_team_short_display_name = j,
      opponent_team_abbreviation = j, team_home_away = "home", team_score = hs,
      opponent_team_score = as, team_winner = hs > as)
    rows[[length(rows) + 1]] <- data.frame(game_id = id, season = season, season_type = 2L, game_date = d,
      team_short_display_name = j, team_abbreviation = j, opponent_team_short_display_name = i,
      opponent_team_abbreviation = i, team_home_away = "away", team_score = as,
      opponent_team_score = hs, team_winner = as > hs)
  }
  do.call(rbind, rows)
}
box <- make_box()

# 1. rating difference recovered from the production function matches a direct
#    computation of the same rolling means (window 3).
rd <- ha_rating_diff(box, window_size = 3)
g <- ha_game_rows(box)
long <- rbind(data.frame(game_id = g$game_id, d = g$game_date, team = g$home_team, m = g$home_margin),
              data.frame(game_id = g$game_id, d = g$game_date, team = g$away_team, m = -g$home_margin))
long <- long[order(long$team, long$d, long$game_id), ]
long$roll <- ave(long$m, long$team, FUN = function(x) {
  lg <- c(NA, x[-length(x)])
  vapply(seq_along(lg), function(i) { if (i <= 1) return(NA_real_); mean(lg[max(1, i - 3):i], na.rm = TRUE) }, 0)
})
hr <- merge(g, long[, c("game_id", "team", "roll")], by.x = c("game_id", "home_team"), by.y = c("game_id", "team"))
hr <- merge(hr, setNames(long[, c("game_id", "team", "roll")], c("game_id", "away_team", "roll_a")))
hr$direct <- hr$roll - hr$roll_a
cmp <- merge(rd, hr[!is.na(hr$direct), c("game_id", "direct")], by = "game_id")
check(nrow(cmp) == nrow(rd) && nrow(cmp) > 0 && max(abs(cmp$rating_diff - cmp$direct)) < 1e-6,
      sprintf("rating difference recovered to 1e-6 (%d games)", nrow(cmp)))

# 1b. Look-ahead of ha_rating_diff() (not of the study script's loop): changing a later game's score does not move the
#     rating difference of any game on or before an earlier date.
cutd <- sort(unique(box$game_date))[10]
box2 <- box; late <- box2$game_date > cutd
box2$team_score[late] <- box2$team_score[late] + 30
rd2 <- ha_rating_diff(box2, window_size = 3)
early_ids <- unique(box$game_id[box$game_date <= cutd])
m12 <- merge(rd[rd$game_id %in% early_ids, ], rd2, by = "game_id")
check(nrow(m12) > 0 && max(abs(m12$rating_diff.x - m12$rating_diff.y)) < 1e-9,
      "rating difference of earlier games unchanged when later scores change")

# 2. ha_game_rows refuses a game with two home rows.
bad <- box; bad$team_home_away[2] <- "home"
check(inherits(try(ha_game_rows(bad), silent = TRUE), "try-error"), "refuses a game with two home rows")
bad2 <- box; bad2$team_score[5] <- NA
check(inherits(try(ha_game_rows(bad2), silent = TRUE), "try-error"), "refuses missing scores")

# 3. Cup final finder: add one extra AAA-BBB game alone on its own day.
extra <- box[box$game_id == box$game_id[1], ]
extra$game_id <- "2030999"; extra$game_date <- max(box$game_date) + 10
gx <- ha_game_rows(rbind(box, extra))
cf <- ha_find_cup_finals(gx)
check(identical(as.vector(cf), "2030999"), "finds the extra lone-day meeting of the two teams with one game more")
lone <- extra; lone$game_id <- "2030998"; lone$game_date <- max(box$game_date) + 20
gy <- ha_game_rows(rbind(box, extra, lone, transform(extra, game_id = "2030997", game_date = max(box$game_date) + 30)))
cf2 <- ha_find_cup_finals(gy)
# Amendment 1: two lone-day meetings -> the one numbered furthest from the median.
lone2 <- extra; lone2$game_id <- "2030050"; lone2$game_date <- max(box$game_date) + 40
two <- ha_game_rows(rbind(box, extra, lone2))
check(length(ha_find_cup_finals(two)) == 0L, "a +2 pattern is not taken as a Cup final")
tb <- box; tb$game_id[tb$game_id == "2030001"] <- "2030500"
g3 <- ha_game_rows(rbind(tb, extra))
g3$game_date[g3$game_id == "2030500"] <- max(box$game_date) + 50   # a second lone-day AAA-BBB meeting
pick <- ha_find_cup_finals(g3)
check(identical(as.vector(pick), "2030999"), "two lone-day meetings: picks the id furthest from the season median")
check(length(cf2) == 0L, "no pick when the extra-game rule is not met (counts differ by more than one)")
check(length(ha_find_cup_finals(g)) == 0L, "finds nothing when no team has an extra game")

# 4. Running path: no look-ahead within a season, and the day rule.
gg <- g; gg$rating_diff <- 0; gg$resid <- gg$home_margin
p1 <- ha_running_path(gg, k = 0.1, h0 = 2)
check(abs(p1$h_pre[order(gg$game_date)][1] - 2) < 1e-12, "first game day uses the starting value")
cut <- sort(unique(gg$game_date))[10]
gg2 <- gg; gg2$resid[gg2$game_date >= cut] <- gg2$resid[gg2$game_date >= cut] + 50
p2 <- ha_running_path(gg2, k = 0.1, h0 = 2)
early <- gg$game_date <= cut
check(max(abs(p1$h_pre[early] - p2$h_pre[early])) < 1e-12,
      "forecasts on or before a day do not move when that day's and later results change")

# 5. Leave-one-season-out: the left-out season's results cannot reach k, the
#    entering value, or any forecast before the game's own day.
mk <- function(s, seed) { b <- make_box(s, seed, as.Date(paste0(s, "-05-01"))); x <- ha_game_rows(b)
  x <- merge(x, ha_rating_diff(b, 3), by = "game_id"); x$resid <- x$home_margin - x$rating_diff; x }
all_g <- do.call(rbind, lapply(1:4, function(i) mk(2030L + i, i)))
fits <- 2031:2034; kg <- c(0.002, 0.01, 0.05)
base_run <- ha_running_loso(all_g, 2033L, fits, kg, 2.4, 14)
pert <- all_g; sel <- pert$season == 2033L
pert$home_margin[sel] <- -pert$home_margin[sel] * 3; pert$resid[sel] <- pert$home_margin[sel] - pert$rating_diff[sel]
pert$home_win[sel] <- 1L - pert$home_win[sel]
pert_run <- ha_running_loso(pert, 2033L, fits, kg, 2.4, 14)
check(identical(base_run$k, pert_run$k), "left-out season's results do not change the chosen k")
check(identical(base_run$h_enter, pert_run$h_enter), "left-out season's results do not change the entering value")
first_day <- min(all_g$game_date[all_g$season == 2033L])
fd <- base_run$game_id %in% all_g$game_id[all_g$game_date == first_day]
check(all(base_run$h_pre[fd] == pert_run$h_pre[fd]), "first-day forecasts of the left-out season unchanged")
# and later seasons never feed the entering value
manual <- ha_running_path(all_g[all_g$season %in% c(2031L, 2032L), ], base_run$k, 2.4)$h_end
check(isTRUE(all.equal(manual, base_run$h_enter)), "entering value = path over the earlier fit seasons only")

# 6. Fixed fit recovers a planted home term.
set.seed(398); n <- 4000; d <- rnorm(n, 0, 5); y <- as.integer(rnorm(n, d + 3, 14) > 0)
check(abs(ha_fit_fixed(d, y, 14) - 3) < 0.8, "fixed fit recovers a planted 3-point home term within 0.8")

# 7. Block bootstrap keeps blocks whole and reports the block count.
df <- data.frame(v = c(rep(1, 5), rep(0, 5)), b = rep(c("x", "y"), each = 5))
bb <- ha_block_boot(df, df$b, function(z) mean(z$v), 200, 398)
check(bb$n_blocks == 2L && bb$lo == 0 && bb$hi == 1, "block bootstrap draws whole blocks (means only 0, .5, 1)")

# 8. Week key: Monday start.
check(identical(ha_week_key(2030, as.Date(c("2030-06-02", "2030-06-03", "2030-06-09"))),
                c("2030_2030-05-27", "2030_2030-06-03", "2030_2030-06-03")), "week key starts on Monday")

# 9. Split-half: a perfectly repeatable trait gives r = 1.
tg <- do.call(rbind, lapply(1:6, function(u) data.frame(unit = u, game_date = as.Date("2030-05-01") + 1:16,
  game_id = paste(u, 1:16), is_home = rep(c(TRUE, FALSE), 8), resid = ifelse(rep(c(TRUE, FALSE), 8), u, 0))))
tg$resid <- tg$resid + rep(c(0.1, -0.1, 0.2, -0.2), 24)
sh <- ha_split_half(tg, 3)
check(sh$units == 6L && sh$r > 0.99, "split-half r near 1 for a fixed team trait")
check(abs(ha_spearman_brown(0.5) - 2 / 3) < 1e-12, "Spearman-Brown of 0.5 is 2/3")

cat(sprintf("\n%d checks, %d failed\n", checks, failures))
if (failures > 0L) quit(status = 1L)
