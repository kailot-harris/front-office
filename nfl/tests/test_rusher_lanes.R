# ==============================================================================
# tests/test_rusher_lanes.R
# Offline tests for build_rusher_lanes.R and the rushing/ files (front-office#340).
#   1. Carries: designed carries only (no scrambles, kneels, two-point tries); the seven lanes
#      of the defence view; a carry with no recorded lane counts only as without a lane.
#   2. Synthetic: a rusher whose carries in every lane match the league's gets a zero
#      difference on every figure, per lane and overall.
#   3. Hand-computed league figures and differences.
#   4. Halves are odd and even games in week order (a one-game rusher has an empty half B).
#   5. Split-half curve: finds a minimum when rushers differ steadily, finds none on noise.
#   6. Tier rule: owner bars; no minimum means hidden.
#   7. The published files (when present): one file per index rusher, seven lanes in order,
#      league figure on every lane, hidden figures withhold the value, tiers consistent with
#      the index minimums, the limit sentence, no betting terms.
# Runs via:  Rscript tests/test_rusher_lanes.R
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))
root_dir <- if (file.exists("config.R")) getwd() else if (file.exists("../config.R")) normalizePath("..", winslash = "/") else getwd()
setwd(root_dir)
source("config.R")
source("build_rusher_lanes.R")

failures <- 0L
ok <- function(label, cond, detail = NULL) {
  pass <- isTRUE(cond)
  cat(sprintf("[%s] %s%s\n", if (pass) "PASS" else "FAIL", label, if (!is.null(detail)) paste0("  -- ", detail) else ""))
  if (!pass) failures <<- failures + 1L
}
near <- function(a, b, tol = 1e-9) isTRUE(all(abs(a - b) < tol))
LANES <- DETERRENCE_RUN_LANES

# Synthetic play-by-play rows.
pbp_rows <- function(rusher, n, loc, gap, yards, success, epa, week = 1, game = paste0("g", week),
                     scramble = 0, kneel = 0, two_pt = 0, play_type = "run") {
  data.frame(season = 2026L, season_type = "REG", week = week, game_id = game, play_id = seq_len(n),
             posteam = "AAA", play_type = play_type, rush_attempt = 1, qb_scramble = scramble, qb_kneel = kneel,
             two_point_attempt = two_pt, rusher_player_id = rusher, rusher_player_name = paste0("R.", rusher),
             rushing_yards = yards, run_location = loc, run_gap = gap, success = success, epa = epa,
             stringsAsFactors = FALSE)
}

# ---- 1. Carries ---------------------------------------------------------------
ok("seven lanes, left end to right end", length(LANES) == 7L && LANES[1] == "left_end" && LANES[4] == "middle" && LANES[7] == "right_end")
p1 <- rbind(
  pbp_rows("r1", 3, "left", "end", 5, 1, 0.3),
  pbp_rows("r1", 2, "middle", NA, 2, 0, -0.1),
  pbp_rows("r1", 1, "right", NA, 4, 1, 0.2),                 # no gap on a side run: no lane
  pbp_rows("r1", 1, "left", "guard", 9, 1, 1, scramble = 1), # scramble: not a designed carry
  pbp_rows("r1", 1, NA, NA, -1, 0, -0.5, kneel = 1),         # kneel
  pbp_rows("r1", 1, "left", "tackle", 2, 1, 0.5, two_pt = 1),# two-point try
  pbp_rows("r1", 1, "left", "tackle", 2, 1, 0.5, play_type = "pass"))
p1$season[nrow(p1)] <- 2026L
c1 <- rl_prepare_carries(p1, 2026L)
ok("designed carries only (scramble, kneel, two-point and pass rows dropped)", nrow(c1) == 6L)
ok("lanes classified; side run with no gap has no lane", identical(sum(is.na(c1$lane)), 1L) &&
   all(c1$lane[!is.na(c1$lane)] %in% c("left_end", "middle")))
p1b <- rbind(p1, transform(pbp_rows("r1", 2, "left", "end", 5, 1, 0.3), season = 2025L))
ok("other seasons are not used", nrow(rl_prepare_carries(p1b, 2026L)) == 6L)
raw1 <- rl_rusher_raw(c1, rl_league(c1[!is.na(c1$lane), ], LANES), LANES)
ok("carries without a lane are counted apart", raw1$carries_without_lane == 1L && raw1$overall$carries == 5L)

# ---- 2. Equal-to-league rusher gives zero difference -------------------------
# Every rusher has the same mix in every lane: per lane, yards 2 and 6 (in equal numbers),
# success 0/1 and EPA -0.2/0.4; volumes differ by rusher and lane.
rows <- list()
for (ri in 1:4) for (li in seq_along(LANES)) {
  parts <- strsplit(LANES[li], "_")[[1]]
  loc <- parts[1]; gap <- if (length(parts) > 1) parts[2] else NA
  k <- ri + li
  rows[[length(rows) + 1]] <- rbind(pbp_rows(paste0("r", ri), k, loc, gap, 6 + li, 1, 0.4 + li / 10),
                                    pbp_rows(paste0("r", ri), k, loc, gap, 2 - li, 0, -0.2 - li / 10))
}
eq <- rl_prepare_carries(do.call(rbind, rows), 2026L)
lg <- rl_league(eq, LANES)
for (ri in 1:4) {
  r <- rl_rusher_raw(eq[eq$rusher_player_id == paste0("r", ri), ], lg, LANES)
  lane_diffs <- unlist(lapply(LANES, function(k) vapply(RL_STATS, function(s) r$lanes[[k]][[s]]$difference, 0)))
  ok(sprintf("equal-to-league rusher r%d: zero difference in all 7 lanes x 3 figures", ri), near(lane_diffs, 0) && length(lane_diffs) == 21L,
     paste(round(lane_diffs, 12), collapse = ","))
}
# Overall is only league-equal when the lane mix matches too: a rusher with the league's lane mix.
mix <- do.call(rbind, lapply(seq_along(LANES), function(li) {
  parts <- strsplit(LANES[li], "_")[[1]]
  rbind(pbp_rows("solo", 10, parts[1], if (length(parts) > 1) parts[2] else NA, 4, 1, 0.1),
        pbp_rows("solo", 10, parts[1], if (length(parts) > 1) parts[2] else NA, 4, 0, 0.1))
}))
mixc <- rl_prepare_carries(mix, 2026L)
r_solo <- rl_rusher_raw(mixc, rl_league(mixc, LANES), LANES)
ok("a rusher equal to the league overall: zero overall difference", near(vapply(RL_STATS, function(s) r_solo$overall[[s]]$difference, 0), 0))

# ---- 3. Hand-computed ---------------------------------------------------------
hc <- rl_prepare_carries(rbind(
  pbp_rows("a", 2, "middle", NA, c(10, 0), c(1, 0), c(1, -0.2)),
  pbp_rows("b", 2, "middle", NA, c(2, 4), c(0, 1), c(-0.4, 0.2))), 2026L)
lgh <- rl_league(hc, LANES)
ra <- rl_rusher_raw(hc[hc$rusher_player_id == "a", ], lgh, LANES)
ok("league middle: 4 carries, 4.0 yards per carry, 50% success, EPA 0.15",
   lgh$lanes$middle$carries == 4 && near(lgh$lanes$middle$yards_per_carry, 4) && near(lgh$lanes$middle$success_rate, 50) &&
     near(lgh$lanes$middle$epa_per_carry, 0.15))
ok("rusher a middle: 5.0 ypc (+1.0), 50% (0), EPA 0.40 (+0.25)",
   near(ra$lanes$middle$yards_per_carry$value, 5) && near(ra$lanes$middle$yards_per_carry$difference, 1) &&
     near(ra$lanes$middle$success_rate$difference, 0) && near(ra$lanes$middle$epa_per_carry$difference, 0.25))
ok("empty lane: zero carries and no value", ra$lanes$left_end$carries == 0 && is.na(ra$lanes$left_end$epa_per_carry$value))

# ---- 4. Halves ----------------------------------------------------------------
hv <- rl_prepare_carries(rbind(pbp_rows("h", 1, "middle", NA, 1, 1, 0, week = 3), pbp_rows("h", 1, "middle", NA, 1, 1, 0, week = 1),
                               pbp_rows("h", 1, "middle", NA, 1, 1, 0, week = 2), pbp_rows("one", 1, "middle", NA, 1, 1, 0, week = 5)), 2026L)
hh <- rl_halves(hv)
ok("halves: odd games (weeks 1, 3) in A, even (week 2) in B", identical(sort(unique(hh$h$A$week)), c(1, 3)) && identical(unique(hh$h$B$week), 2))
ok("a one-game rusher has an empty half B", nrow(hh$one$A) == 1L && nrow(hh$one$B) == 0L)

# ---- 5. Split-half curve --------------------------------------------------------
set.seed(1)
mk_season <- function(signal) {
  out <- list()
  for (ri in 1:60) {
    mu <- if (signal) (ri - 30) / 10 else 0
    for (w in 1:12) out[[length(out) + 1]] <- pbp_rows(sprintf("s%02d", ri), 8, "middle", NA, 0, 0, mu + rnorm(8, 0, 0.5), week = w)
  }
  rl_prepare_carries(do.call(rbind, out), 2026L)
}
W <- matrix(1, 60, 20)
cur_sig <- rl_reliability_curve(rl_halves(mk_season(TRUE)), "middle", "epa_per_carry", c(5, 10, 20), 30, W)
cur_noise <- rl_reliability_curve(rl_halves(mk_season(FALSE)), "middle", "epa_per_carry", c(5, 10, 20), 30, W)
ok("steady differences between rushers: a minimum is found (2n at the first crossing)",
   identical(cur_sig$early$min_sample, 10) && identical(cur_sig$ranked$min_sample, 10))
ok("pure noise: no usable minimum", is.null(cur_noise$early$min_sample) && is.null(cur_noise$ranked$min_sample))

# ---- 6. Tier rule ---------------------------------------------------------------
ok("tier: ranked at the 0.7 minimum", rl_tier(60, 20, 60) == "ranked")
ok("tier: early read between the minimums", rl_tier(40, 20, 60) == "early_read")
ok("tier: hidden below the 0.5 minimum", rl_tier(10, 20, 60) == "hidden")
ok("tier: hidden when the curve never reaches a bar", rl_tier(500, NULL, NULL) == "hidden")
ok("tier bars are the owner's", DETERRENCE_RANK_AT == 0.7 && DETERRENCE_EARLY_AT == 0.5)

# ---- 7. Published files -----------------------------------------------------------
if (file.exists(WEB_JSON_RUSHING_INDEX)) {
  idx <- fromJSON(WEB_JSON_RUSHING_INDEX, simplifyVector = FALSE)
  ids <- vapply(idx$rushers, `[[`, "", "player_id")
  files <- sub("[.]json$", "", list.files(WEB_RUSHING_DIR, pattern = "^[0-9]{2}-[0-9]+[.]json$"))
  ok("index: generated_at, season, rushers", !is.null(idx$generated_at) && idx$season == CURRENT_SEASON && length(ids) > 0)
  ok("one file per index rusher and no other", setequal(ids, files) && !anyDuplicated(ids), sprintf("%d index, %d files", length(ids), length(files)))
  mins <- setNames(idx$minimums, vapply(idx$minimums, `[[`, "", "measure_id"))
  ok("minimums: 7 lanes + overall x 3 figures, marked proposed", length(mins) == 24L && all(vapply(mins, function(m) m$status == "proposed", NA)))
  ok("index limits name play-by-play lanes, not field coordinates", any(grepl("not field coordinates", unlist(idx$limits))))
  bad <- character(0)
  for (pid in ids) {
    f <- fromJSON(file.path(WEB_RUSHING_DIR, paste0(pid, ".json")), simplifyVector = FALSE)
    if (!identical(vapply(f$lanes, `[[`, "", "id"), LANES)) bad <- c(bad, paste(pid, "lane order"))
    if (sum(vapply(f$lanes, `[[`, 0, "carries")) != f$laned_carries) bad <- c(bad, paste(pid, "lane carries"))
    for (ln in c(f$lanes, list(c(list(id = "overall"), f$overall)))) for (s in RL_STATS) {
      g <- ln[[s]]; m <- mins[[paste(ln$id, s, sep = ".")]]
      if (is.null(g$league)) bad <- c(bad, paste(pid, ln$id, s, "league"))
      want <- rl_tier(g$sample, m$min_carries_early_read, m$min_carries_ranked)
      if (!(g$tier == want || (g$tier == "hidden" && is.null(g$value)))) bad <- c(bad, paste(pid, ln$id, s, "tier"))
      if (g$tier == "hidden" && (!is.null(g$value) || !is.null(g$difference))) bad <- c(bad, paste(pid, ln$id, s, "hidden value"))
      if (g$tier != "ranked" && (!is.null(g$percentile) || !is.null(g$z))) bad <- c(bad, paste(pid, ln$id, s, "unranked percentile"))
    }
  }
  ok("every rusher file: 7 lanes in order, carries add up, league on every figure, tiers follow the minimums",
     length(bad) == 0L, paste(head(bad, 5), collapse = "; "))
  txt <- tolower(paste(c(readLines(WEB_JSON_RUSHING_INDEX, warn = FALSE),
                         readLines(file.path(WEB_RUSHING_DIR, paste0(ids[1], ".json")), warn = FALSE)), collapse = " "))
  banned <- c("\\bbet", "wager", "\\bstake", "moneyline", "parlay", "sportsbook", "bookmaker", "\\bvig\\b", "gambling",
              "\\bspreads?\\b", "over/under", "implied_probability", "market_odds")
  hits <- banned[vapply(banned, function(b) grepl(b, txt), NA)]
  ok("no betting terms in the published files", length(hits) == 0L, paste(hits, collapse = ","))
} else {
  cat("[SKIP] published rushing files not present\n")
}

cat(sprintf("\n%s: %d failure(s)\n", if (failures == 0L) "ALL PASS" else "FAILED", failures))
if (failures > 0L) quit(status = 1L)
