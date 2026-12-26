# Second derivation for the arena-effect study (NBA_analytics#626): from the raw
# ESPN files to the headline figures with data.table, sharing no function with
# R/arena_effect.R, R/defensive_onoff.R or R/team_shot_defence.R (only the files,
# readRDS and base R's cor). Compares with the results file; stops on a difference.
# Usage: Rscript tools/arena_effect_second_derivation.R [--plant]
#   --plant moves one season's rim limit from 4 to 4.5 ft, to show the check can fail.
suppressPackageStartupMessages({library(data.table); library(jsonlite)})
plant <- "--plant" %in% commandArgs(TRUE)
res <- fromJSON("docs/research/arena_effect_study_results.json"); ys <- res$settings$seasons_fresh
one <- function(y) {
  p <- as.data.table(readRDS(sprintf("cache/arena/pbp_%d.rds", y)))
  if (!"points_attempted" %in% names(p)) p[, points_attempted := NA_real_]
  p <- p[shooting_play == TRUE & season_type == 2 & !(tolower(type_text) %like% "free throw")]
  p[, `:=`(ft_x = coordinate_x_raw - 25, ft_y = coordinate_y_raw - 1.25, hit = !is.na(scoring_play) & scoring_play)]
  p[, dist := sqrt(ft_x^2 + ft_y^2)]
  p[, far := dist >= 23.75 | (abs(ft_x) >= 22 & ft_y <= 9.25)]
  p[, three := fcase(points_attempted == 3, TRUE, points_attempted == 2, FALSE, hit & score_value == 3, TRUE, hit & score_value == 2, FALSE,
                     tolower(text) %like% "three point|3-pt|3 point", TRUE, default = NA)]
  p[is.na(three), three := far]
  lim <- if (plant && y == ys[1]) 4.5 else 4
  p[, `:=`(rim = !three & dist <= lim, lane = !three & dist > lim & abs(ft_x) < 8 & ft_y < 14.25)]
  homes <- p[, uniqueN(game_id), by = home_team_id][V1 >= 8, home_team_id]
  p <- p[home_team_id %in% homes & away_team_id %in% homes]
  g <- p[, .(n = .N, rim = sum(rim), lane = sum(lane)), by = .(game_id, day = as.Date(game_date), home_team_id, away_team_id, shooter = team_id)]
  g[, `:=`(season = y, at_home_shooter = shooter == home_team_id)]
  g[, defender := fifelse(at_home_shooter, away_team_id, home_team_id)][]
}
G <- rbindlist(lapply(ys, one)); out <- list()
for (z in c("rim", "lane")) {
  G[, k := get(z)]
  D <- G[, .(season, game_id, day, team = defender, home = !at_home_shooter, k, n)]
  setorder(D, season, team, home, day, game_id); D[, odd := seq_len(.N) %% 2L == 1L, by = .(season, team, home)]
  d <- D[, .(oh = sum(k[home]) / sum(n[home]), or = sum(k[!home]) / sum(n[!home]), a = sum(k[odd]) / sum(n[odd]), b = sum(k[!odd]) / sum(n[!odd])), by = .(season, team)]
  vr <- function(k, n) { r <- sum(k) / sum(n); m <- length(k); (m / (m - 1)) * sum((k - r * n)^2) / sum(n)^2 }
  o <- G[, .(gap = sum(k[at_home_shooter]) / sum(n[at_home_shooter]) - sum(k[!at_home_shooter]) / sum(n[!at_home_shooter]),
             noise = vr(k[at_home_shooter], n[at_home_shooter]) + vr(k[!at_home_shooter], n[!at_home_shooter])), by = .(season, team = shooter)]
  d <- merge(d, o, by = c("season", "team")); d[, og := oh - or]
  cols <- c("oh", "or", "a", "b", "gap", "og"); d[, (cols) := lapply(.SD, function(v) v - mean(v)), by = season, .SDcols = cols]
  s <- 1 - mean(d$noise) / mean(d$gap^2)
  out[[z]] <- c(r_odd_even = cor(d$a, d$b), r_home_road = cor(d$oh, d$or), diff = cor(d$oh, d$or) - cor(d$a, d$b), r_gap = cor(d$gap, d$og),
                shrink = s, r_home_road_adj = cor(d$oh - s * d$gap, d$or))
}
cmp <- rbindlist(lapply(c(rim = "share_rim", lane = "share_paint"), function(m) { z <- if (m == "share_rim") "rim" else "lane"
  data.table(measure = m, figure = names(out[[z]]), study = sapply(names(out[[z]]), function(f) res$measures[[m]][[f]]$est), second = round(out[[z]], 4)) }))
cmp[, difference := round(second - study, 4)]; print(cmp)
if (any(abs(cmp$difference) > 5e-4)) stop("SECOND DERIVATION DIFFERS")
if (!plant) fwrite(cmp, "docs/research/arena_effect_second_derivation.csv"); cat("SECOND DERIVATION AGREES\n")
