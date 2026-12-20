# ==============================================================================
# tests/test_rest_travel.R - R/rest_travel.R (NBA_analytics#570)
#
# Synthetic schedules only; no network, no cache. Checks rest days, back-to-backs,
# third game in four nights, road-trip / home-stand index, miles and time zones on
# a hand-made schedule; that the vectorised production drag equals production's
# own calculate_travel_fatigue() on every pair of arenas and rest values; that a
# feature never moves when later games are removed (look-ahead); and the two
# cluster bootstraps.
#
# Usage: Rscript tests/test_rest_travel.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "R", "rest_travel.R"))
FTE <- new.env()
local({ old <- setwd(tempdir()); on.exit(setwd(old))   # no config.R there: library only
  suppressWarnings(suppressMessages(sys.source(file.path(REPO_ROOT, "fatigue_travel_engine.R"), envir = FTE))) })

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

# ---- hand-made schedule for team BOS -------------------------------------------
d <- as.Date("2025-01-01")
games <- data.frame(season = 2025, game_id = paste0("g", 1:6),
                    game_date = d + c(0, 1, 3, 4, 8, 9),
                    home = c("BOS", "LAL", "GS", "DEN", "BOS", "BOS"),
                    away = c("NY", "BOS", "BOS", "BOS", "LAL", "DEN"), stringsAsFactors = FALSE)
ts <- rt_team_schedule(games)
b <- ts[ts$team == "BOS", ]
ok("rest days: first game NA, then 0, 1, 0, 3, 0", identical(b$rest, c(NA, 0, 1, 0, 3, 0)))
ok("back-to-back flags", identical(b$b2b, c(FALSE, TRUE, FALSE, TRUE, FALSE, TRUE)))
# BOS games on days 0,1,3,4,8,9: game 3 (day 3) has days 0..3 -> 3 games; game 4 (day 4) has 1,3,4 -> yes
ok("third game in four nights", identical(b$three_in_four, c(FALSE, FALSE, TRUE, TRUE, FALSE, FALSE)))
ok("road trip / home stand index", identical(b$run_index, c(1L, 1L, 2L, 3L, 1L, 2L)))
ok("previous venue", identical(b$prev_venue, c(NA, "BOS", "LAL", "GS", "DEN", "BOS")))
arena <- as.data.frame(FTE$ARENA_DB)
tt <- rt_add_travel(ts, arena, FTE$arena_code)
bt <- tt[tt$team == "BOS", ]
ref_miles <- c(0, FTE$haversine_dist_miles(42.3662, -71.0621, 34.0430, -118.2673))
ok("miles: first game 0, Boston to Los Angeles as production computes it", isTRUE(all.equal(bt$miles[1:2], ref_miles)))
ok("time zones: Boston to LA is 3 west", bt$tz_shift[2] == -3 && bt$tz_west[2] == 3 && bt$tz_east[2] == 0)
ok("time zones: Denver to Boston is 2 east", bt$tz_shift[5] == 2 && bt$tz_east[5] == 2)
ok("altitude: San Francisco to Denver on a back-to-back", bt$alt_b2b[4] && !bt$alt_rested[4])
ok("same-arena home stand: 0 miles", bt$miles[6] == 0)
ok("ESPN code GS maps to the arena table", is.finite(tt$miles[tt$team == "GS"][1]))
unk <- rt_add_travel(rt_team_schedule(data.frame(season = 2025, game_id = c("x1", "x2"), game_date = d + 0:1,
  home = c("SEA", "BOS"), away = c("BOS", "SEA"))), arena, FTE$arena_code)
ok("unknown arena gives NA drag, never 0", all(is.na(unk$prod_drag[!unk$first_game])) && !any(unk$arena_known[!unk$first_game]))

# ---- vectorised drag equals production's function on every arena pair -------------
codes <- arena$team
grid <- expand.grid(dest = codes, orig = codes, rest = 0:3, stringsAsFactors = FALSE)
prod <- mapply(function(de, or, r) FTE$calculate_travel_fatigue(de, or, days_rest = r, is_back_to_back = r == 0)$fatigue_drag_pts,
               grid$dest, grid$orig, grid$rest)
vi <- match(grid$dest, arena$team); oi <- match(grid$orig, arena$team)
mine <- rt_prod_drag(rt_haversine(arena$lat[oi], arena$lon[oi], arena$lat[vi], arena$lon[vi]),
                     arena$timezone_offset[vi] - arena$timezone_offset[oi], arena$altitude_ft[vi], arena$altitude_ft[oi], grid$rest)
ok(sprintf("rt_prod_drag equals calculate_travel_fatigue on %d arena pairs x rest", nrow(grid)), isTRUE(all.equal(unname(mine), unname(prod))))
ok("first game drag is 0, as production", rt_prod_drag(500, 1, 100, 100, 1, has_prev = FALSE) == 0)
ok("drag uses production constants", identical(RT_PROD$b2b, 1.85) && identical(RT_PROD$per_1000_miles, 0.40))

# ---- look-ahead: features of a game do not change when later games are removed ------
set.seed(570)
teams <- codes[1:8]
g2 <- do.call(rbind, lapply(1:60, function(i) { p <- sample(teams, 2)
  data.frame(season = 2025, game_id = paste0("r", i), game_date = d + i %/% 2 * 1 + (i %% 2) * 0, home = p[1], away = p[2]) }))
g2 <- g2[!duplicated(paste(g2$home, g2$game_date)) & !duplicated(paste(g2$away, g2$game_date)), ]
g2 <- g2[!(paste(g2$home, g2$game_date) %in% paste(g2$away, g2$game_date)), ]
full <- rt_add_travel(rt_team_schedule(g2), arena)
cut <- d + 15
part <- rt_add_travel(rt_team_schedule(g2[g2$game_date <= cut, ]), arena)
cols <- c("rest", "b2b", "three_in_four", "run_index", "miles", "tz_shift", "prod_drag")
kf <- paste(full$game_id, full$team); kp <- paste(part$game_id, part$team)
m <- match(kp, kf)
ok("features on or before a cut unchanged when later games are removed",
   identical(lapply(full[m, cols], unname), lapply(part[, cols], unname)))
gf <- rt_game_features(full, c("rest", "miles"))
ok("game features: one row per game", nrow(gf) == nrow(g2) && all(c("h_rest", "a_miles") %in% names(gf)))

# ---- bootstraps ---------------------------------------------------------------------
M <- cbind(x = c(1, 2, 3, 4), y = c(0, 0, 1, 1))
bm <- rt_boot_means(M, c(1, 1, 2, 2), 200, seed = 1)
ok("cluster bootstrap: each draw is a mean of whole clusters", all(bm[, "x"] %in% c(1.5, 2.5, 3.5)))
set.seed(2); x <- rnorm(300); y <- 1 + 2 * x + rnorm(300, sd = 0.1)
bc <- rt_boot_coef(cbind(1, x), y, seq_along(y), 200, seed = 3)
ok("coefficient bootstrap centres on the fit", abs(mean(bc[, 2]) - 2) < 0.02)
ok("rt_q95 refuses fewer than 10 values", all(is.na(rt_q95(1:5))))
ok("rt_team_schedule stops on a team with two games on one date",
   inherits(try(rt_team_schedule(data.frame(season = 1, game_id = c("a", "b"), game_date = d, home = c("A", "A"), away = c("B", "C"))), silent = TRUE), "try-error"))

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0L) quit(status = 1)
