# ==============================================================================
# tests/test_absence_forecast.R - R/absence_forecast.R (NBA_analytics#569)
#
# Synthetic inputs only; no network, no cache. Checks seconds on the floor and
# plus-minus on a small hand-made game, the earlier-games-only weights, the
# "left the roster" rule, that nothing on or after a game's date moves its
# missing share (look-ahead), the leaking control, the bins and the bootstrap.
#
# Usage: Rscript tests/test_absence_forecast.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "pbp_cache_utils.R"))
source(file.path(REPO_ROOT, "R", "live_possession.R"))
source(file.path(REPO_ROOT, "R", "fourth_quarter.R"))
source(file.path(REPO_ROOT, "R", "absence_forecast.R"))

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (!isTRUE(cond)) { failures <<- failures + 1L; cat("FAIL:", label, "\n") } else cat("ok:  ", label, "\n")
}

# ---- one hand-made game: two periods --------------------------------------------------
# Home team 1 (H1..H6), away team 2 (A1..A5). Period 1: H1 scores 2 at 10:00 (2-0),
# A1 scores 3 at 8:00 (2-3), H6 enters for H1 at 6:00, H6 scores 2 at 3:00 (4-3), end.
# Period 2: H1 acts first (a rebound) so he started it; H6 does not appear; H2 scores
# 2 at 5:00 (6-3), end. H3, H4, H5 and A2..A5 have one row in each period (fouls).
row <- function(per, clk, type, team, a1, a2 = NA, hs, as) data.frame(
  game_id = "g1", game_date = "2024-01-01", season_type = 2L, period_number = per, clock_display_value = clk,
  type_text = type, team_id = team, home_team_id = "1", away_team_id = "2", home_team_abbrev = "HOM",
  away_team_abbrev = "AWY", athlete_id_1 = a1, athlete_id_2 = a2, athlete_id_3 = NA, home_score = hs,
  away_score = as, stringsAsFactors = FALSE)
fouls <- function(per, clk, hs, as) do.call(rbind, c(
  lapply(c("H2", "H3", "H4", "H5")[if (per == 1) 1:4 else 2:4], function(p) row(per, clk, "Personal Foul", "1", p, hs = hs, as = as)),
  lapply(c("A1", "A2", "A3", "A4", "A5"), function(p) row(per, clk, "Personal Foul", "2", p, hs = hs, as = as))))
d <- rbind(
  row(1, "11:50", "Personal Foul", "1", "H1", hs = 0, as = 0),
  fouls(1, "11:00", 0, 0),
  row(1, "10:00", "Jump Shot", "1", "H1", hs = 2, as = 0),
  row(1, "8:00", "Jump Shot", "2", "A1", hs = 2, as = 3),
  row(1, "6:00", "Substitution", "1", "H6", "H1", hs = 2, as = 3),
  row(1, "3:00", "Jump Shot", "1", "H6", hs = 4, as = 3),
  row(1, "0:00", "End Period", NA, NA, hs = 4, as = 3),
  row(2, "11:30", "Defensive Rebound", "1", "H1", hs = 4, as = 3),
  fouls(2, "11:00", 4, 3),
  row(2, "5:00", "Jump Shot", "1", "H2", hs = 6, as = 3),
  row(2, "0:00", "End Period", NA, NA, hs = 6, as = 3))
d$game_play_number <- seq_len(nrow(d))
r <- ab_player_games(d)
pg <- r$pg
s <- setNames(pg$secs, pg$player); pm <- setNames(pg$pm, pg$player)
ok("H1: 6:00 in period 1 + 12:00 in period 2", s[["H1"]] == 360 + 720)
ok("H6: 6:00 in period 1 only", s[["H6"]] == 360)
ok("H2 on for both periods", s[["H2"]] == 1440)
ok("H1 plus-minus: -1 in period 1 (2-3 while on), +2 in period 2", pm[["H1"]] == 1)
ok("H6 plus-minus +2", pm[["H6"]] == 2)
ok("A1 plus-minus is the away view: -(6-3)", pm[["A1"]] == -3)
ok("teams assigned", all(pg$team[pg$player %in% c("H1", "H6")] == "HOM") && all(pg$team[startsWith(pg$player, "A")] == "AWY"))
ok("home on-floor seconds sum to 5 x game seconds", sum(pg$secs[pg$team == "HOM"]) == 5 * 1440)
ok("five on the floor at each period start, both teams", all(r$periods$on_at_start == 5))

# ---- absences from earlier games --------------------------------------------------------
# Team T plays on days 1..6. P1 plays 30 min every game but misses day 4 and 5;
# P2 plays 20 min every game; P3 plays 1 min on day 1 only (not a regular);
# P4 plays 20 min for T on days 1-2, then for team U from day 3 (left the roster).
mk <- function(day, team, player, mins, pm = 0) data.frame(season = 2024L, game_id = paste0(team, day),
  game_date = as.Date("2024-01-01") + day, team = team, player = player, secs = mins * 60, pm = pm, stringsAsFactors = FALSE)
pg2 <- rbind(
  do.call(rbind, lapply(c(1, 2, 3, 6), function(x) mk(x, "T", "P1", 30, 4))),
  do.call(rbind, lapply(1:6, function(x) mk(x, "T", "P2", 20, -2))),
  mk(1, "T", "P3", 1),
  do.call(rbind, lapply(1:2, function(x) mk(x, "T", "P4", 20))),
  do.call(rbind, lapply(3:6, function(x) mk(x, "U", "P4", 20))))
tgm <- unique(pg2[, c("season", "game_id", "game_date", "team")])
a <- ab_absence(pg2, tgm, reg_min = 0.05, min_prior = 3L, s0 = 0)
t4 <- a$tg[a$tg$game_id == "T4", ]
w1 <- (3 * 30) / (3 * 30 + 3 * 20 + 1 + 2 * 20)      # P1's share over days 1-3
ok("day 4: P1 absent, weight from days 1-3 only", abs(t4$miss_share - w1) < 1e-12 && t4$absent_regulars == 1)
ok("day 4: P4 left the roster, not counted absent", t4$left_roster == 1)
ok("days 1-3: early (fewer than 3 earlier games), share 0", all(a$tg$early[a$tg$game_id %in% c("T1", "T2", "T3")]) &&
     all(a$tg$miss_share[a$tg$game_id %in% c("T1", "T2", "T3")] == 0))
t5 <- a$tg[a$tg$game_id == "T5", ]
w1b <- (3 * 30) / (3 * 30 + 4 * 20 + 1 + 2 * 20)
ok("day 5: weight uses days 1-4 (P1 earned no time on day 4)", abs(t5$miss_share - w1b) < 1e-12)
# value with s0 = 0: P1 on-floor net per 48 = 2880 * 12 / 5400 = 6.4; team per 48 over days 1-4
v_team <- 2880 * (3 * 4 + 4 * -2) / (3 * 1800 + 4 * 1200 + 60 + 2 * 1200)
ok("day 5: value-weighted = w * (player per 48 - team per 48)", abs(t5$miss_value - w1b * (6.4 - v_team)) < 1e-9)
ok("absent list has one row per absent regular", nrow(a$absent) == sum(a$tg$absent_regulars))

# look-ahead: scramble everything on or after day 5; days 1-5 shares must not move
pg3 <- pg2
late <- pg3$game_date >= as.Date("2024-01-01") + 5
pg3$secs[late] <- pg3$secs[late] * 3 + 7; pg3$pm[late] <- -pg3$pm[late] + 5
a3 <- ab_absence(pg3, tgm, reg_min = 0.05, min_prior = 3L, s0 = 0)
m <- match(a$tg$game_id, a3$tg$game_id)
keep <- a$tg$game_date <= as.Date("2024-01-01") + 5
ok("look-ahead: shares on or before the cut unchanged", all(abs(a$tg$miss_share[keep] - a3$tg$miss_share[m][keep]) < 1e-12) &&
     all(abs(a$tg$miss_value[keep] - a3$tg$miss_value[m][keep]) < 1e-12))
al <- ab_absence(pg2, tgm, reg_min = 0.05, min_prior = 3L, s0 = 0, leak = TRUE)
ok("leaking control differs (uses the whole season)", abs(al$tg$miss_share[al$tg$game_id == "T4"] - w1) > 1e-6)
ok("two games on one date refused", inherits(try(ab_absence(pg2, rbind(tgm, transform(tgm[1, ], game_id = "dup")), 0.05), silent = TRUE), "try-error"))

# ---- bins, weeks, bootstrap -------------------------------------------------------------------
ok("bins: edges", identical(as.character(ab_bin(c(-0.2, -0.03, 0, 0.03, 0.2))),
                            c("home >0.10 to 0.20 more", "within 0.03 (home <=0.03 more, away <0.03 more)",
                              "within 0.03 (home <=0.03 more, away <0.03 more)", "away 0.03 to <0.10 more", "away missing >=0.20 more")))
ok("week block starts Monday", ab_week_block("2026-12-18") == "2026-12-14" && ab_week_block("2026-12-14") == "2026-12-14")
set.seed(1)
S <- cbind(x = c(1, 1, 3, 3), y = c(0, 2, 0, 2))
B <- ab_cluster_boot(S, c("a", "a", "b", "b"), 400)
ok("cluster bootstrap: resampled means take only cluster-mixture values", all(B[, "x"] %in% c(1, 2, 3)) && all(abs(B[, "y"] - 1) < 1e-12))
ok("cluster bootstrap centred", abs(mean(B[, "x"]) - 2) < 0.15)

# ---- held data: hand-check packs must never be tracked (owner, 2026-12-20) ------------------
tracked <- suppressWarnings(system2("git", c("ls-files", "--", "docs/research/absence_handcheck/packs"), stdout = TRUE))
ok("no hand-check pack file is tracked under docs/research/absence_handcheck/packs/",
   is.null(attr(tracked, "status")) && length(tracked) == 0)
for (rf in file.path("docs", "research", "absence_handcheck", c("reader_2024.csv", "reader_2027.csv"))) {
  if (!file.exists(rf)) next
  rh <- read.csv(rf, stringsAsFactors = FALSE)
  ok(paste("reader record holds no free-text play column:", basename(rf)),
     !"example_play_or_none" %in% names(rh) && "example_play_ref" %in% names(rh) &&
       all(rh$example_play_ref %in% c("", "none") | grepl("^[0-9]+ plays\\.csv row [0-9]+ \\(period [0-9]+ [0-9:.]+\\)$", rh$example_play_ref)))
}

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0) quit(status = 1)
