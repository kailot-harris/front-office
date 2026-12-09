# ==============================================================================
# tests/test_defensive_onoff.R - helpers for the defensive reliability study
# (front-office#335 RS-1). Synthetic data only; no cache, no network.
#
# Usage: Rscript tests/test_defensive_onoff.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label)) else {
    failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label))
  }
}

source(file.path(REPO_ROOT, "R", "defensive_onoff.R"))

# 1. Zones
z <- classify_shot_zone(x = c(0, 30, 60, 150, -230, 0, 230, 0),
                        y = c(10, 20, 120, 100, 50, 250, 95, NA),
                        shot_value = c(2, 2, 2, 2, 3, 3, 3, 3))
ok("zones: rim, rim, paint, mid, corner3, ATB3, ATB3 above the break, NA coordinate",
   identical(z, c("rim", "rim", "paint", "mid_range", "corner_3", "above_break_3", "above_break_3", NA)))
ok("zone: a 2 outside the lane width is mid-range", classify_shot_zone(90, 60, 2) == "mid_range")

# 2. Clock
ok("clock PT11M40.00S = 700 s", clock_to_seconds("PT11M40.00S") == 700)
ok("clock PT00M05.50S = 5.5 s", clock_to_seconds("PT00M05.50S") == 5.5)
ok("bad clock is NA", is.na(clock_to_seconds("12:00")))

# 3. On-floor equals off-floor gives zero
ok("deterrence: identical on/off shares give 0",
   isTRUE(all.equal(onoff_deterrence(30, 100, 60, 200), 0)))
ok("contest: identical on/off accuracy gives 0",
   isTRUE(all.equal(onoff_contest(18, 30, 36, 60), 0)))
ok("deterrence sign: more zone shots on floor is positive", onoff_deterrence(40, 100, 20, 100) > 0)
ok("deterrence: no off-floor shots is NA", is.na(onoff_deterrence(30, 100, 0, 0)))
ok("contest: no on-floor zone shots is NA", is.na(onoff_contest(0, 0, 5, 10)))

# 4. Join + on/off counts on a synthetic game
poss <- data.frame(game_id = "g1", period = 1L,
  offense_team_id = c("A", "B", "A", "B"), defense_team_id = c("B", "A", "B", "A"),
  start_seconds_remaining = c(720, 700, 680, 660), end_seconds_remaining = c(700, 680, 660, 640),
  def_player_1 = c("b1", "a1", "b1", "a1"), def_player_2 = c("b2", "a2", "b2", "a2"),
  def_player_3 = c("b3", "a3", "b3", "a3"), def_player_4 = c("b4", "a4", "b4", "a4"),
  def_player_5 = c("b5", "a5", "b6", "a6"), stringsAsFactors = FALSE)
shots <- data.frame(game_id = "g1", period = 1L, team_id = c("A", "B", "A", "A", "B"),
  secs = c(710, 690, 670, 700, 999), made = c(TRUE, FALSE, FALSE, TRUE, TRUE),
  zone = c("rim", "rim", "corner_3", "rim", "rim"), stringsAsFactors = FALSE)
js <- join_shots_to_lineups(shots, poss)
ok("join: shot at 710 by A faces defence B with b5", identical(js$def_5[1], "b5"))
ok("join: shot at 670 by A faces b6 (second A possession)", identical(js$def_5[3], "b6"))
ok("join: boundary shot at 700 goes to the earlier A possession", identical(js$def_5[4], "b5"))
ok("join: shot with no possession has NA defenders", is.na(js$def_1[5]) && is.na(js$defense_team_id[5]))
pg <- player_game_onoff(js)
b5 <- pg[pg$player_id == "b5", ]; b1 <- pg[pg$player_id == "b1", ]
ok("on/off: b1 faced all 3 A shots, 0 off", b1$on_all == 3 && b1$off_all == 0)
ok("on/off: b5 faced 2 rim shots on, 1 corner 3 off",
   b5$on_att_rim == 2 && b5$on_made_rim == 2 && b5$off_att_corner_3 == 1 && b5$off_all == 1)
tg <- team_game_shots(js)
ok("team: defence B faced 3 shots, 2 at the rim", tg$att_all[tg$team_id == "B"] == 3 && tg$att_rim[tg$team_id == "B"] == 2)

# 5. Synthetic player whose on and off samples are identical -> measures are exactly 0
d <- data.frame(on_att_rim = 10, on_all = 40, off_att_rim = 5, off_all = 20,
                on_made_rim = 6, off_made_rim = 3)
ok("synthetic on == off (scaled) gives deterrence 0 and contest 0",
   onoff_deterrence(d$on_att_rim, d$on_all, d$off_att_rim, d$off_all) == 0 &&
     onoff_contest(d$on_made_rim, d$on_att_rim, d$off_made_rim, d$off_att_rim) == 0)

# 6. Rim proxies match build_defense_dataset.R arithmetic
rp <- rim_proxy_values(min = 1000, blk = 50, dreb = 200, pos = "C",
                       n_pg = 0, n_sg = 0, n_sf = 2, n_pf = 6, n_c = 12, max_blk = 3.6)
# hand computation: blk36 1.8, dreb36 7.2; smoothed pg .8 sg 1.2 sf 5 pf 10 c 18 (tot 35)
# pf% 28.6, c% = 100 - (2.3 + 3.4 + 14.3 + 28.6) = 51.4 -> presence .8
rf <- (1.8 / 3.6) * 0.65 + (7.2 / 12) * 0.20 + 0.80 * 0.15
ok("rimDfgDelta matches the producer formula", isTRUE(all.equal(rp$rim_dfg_delta, round(2.2 - rf * 16.5, 1))))
ok("rimDeterrenceIndex matches the producer formula", isTRUE(all.equal(rp$rim_deterrence_index, round(rf * 10, 1))))
rp0 <- rim_proxy_values(1000, 50, 200, "C", 0, 0, 0, 0, 0, 3.6)
ok("rim proxies are NA without matchup events (producer publishes null)",
   is.na(rp0$rim_dfg_delta) && is.na(rp0$rim_deterrence_index))
ok("positions: PG/SG -> G, SF/PF -> F, C -> C",
   identical(normalise_espn_position(c("PG", "SG", "G", "SF", "PF", "F", "C", "X")),
             c("G", "G", "G", "F", "F", "F", "C", NA)))

# 7. Shrinkage helpers
n <- c(50, 100, 200, 400); r <- n / (n + 150)
ok("fit_shrinkage_k recovers K = 150", abs(fit_shrinkage_k(n, r) - 150) < 0.5)
ok("blend_with_prior: n = K gives the midpoint", blend_with_prior(0.1, 150, 0.3, 150) == 0.2)

# 8. cum_frame_multi + first_reach
dd <- data.frame(ps = c(1, 1, 1, 2, 2), k = c(1, 2, 3, 1, 2))
cf <- cum_frame_multi(dd, list(a = c(1, 2, 3, 4, 5)), unit = c(10, 10, 10, 30, 1), grp = dd$ps)
fr <- first_reach(cf, 20)
ok("cum_frame_multi + first_reach: shortest run of whole games reaching n",
   identical(fr$a, c(3, 4)) && identical(fr$cu, c(20, 30)))

cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
