# ==============================================================================
# tests/test_defence_deterrence.R
# Offline tests for build_defence_deterrence.R and defence_deterrence.json (front-office#339).
#   1. Classification: 6 pass cells from pass_location x pass_length; 7 run lanes from
#      run_location with run_gap (middle is one lane); anything else has no cell.
#   2. Synthetic: a defence whose opponents behave exactly as they do against everyone else
#      gets a zero shift on every statistic.
#   3. Opponent weighting: the expected share / rate weights each opponent by its plays in
#      this defence's sample (hand-computed case), and the comparison excludes this defence.
#   4. Bootstrap weights reproduce the unweighted result at multiplicity 1; halves are the
#      odd and even games in week order.
#   5. Tier rule: owner bars, full-sample agreement AND sample minimum.
#   6. The published JSON (when present): 32 teams, 6 cells, 7 lanes, generated_at, an
#      interval for every shown figure, tiers consistent with data in `reliability`, no
#      defender names, no betting terms.
#   7. Coarser groupings and pooled contest (front-office#358): one-field classification,
#      inside/outside runs, pooled contest = play-weighted mean of the cell shifts, the
#      default-view rule, and the published groupings, default and pooling report.
# Runs via:  Rscript tests/test_defence_deterrence.R
# ==============================================================================

suppressPackageStartupMessages(library(jsonlite))
root_dir <- if (file.exists("config.R")) getwd() else if (file.exists("../config.R")) normalizePath("..", winslash = "/") else getwd()
setwd(root_dir)
source("config.R")
source("build_defence_deterrence.R")

failures <- 0L
ok <- function(label, cond, detail = NULL) {
  pass <- isTRUE(cond)
  cat(sprintf("[%s] %s%s\n", if (pass) "PASS" else "FAIL", label, if (!is.null(detail)) paste0("  -- ", detail) else ""))
  if (!pass) failures <<- failures + 1L
}
near <- function(a, b, tol = 1e-9) isTRUE(all(abs(a - b) < tol))

# ---- 1. Classification --------------------------------------------------------
ok("pass cells: 6 cells in config", identical(DETERRENCE_PASS_CELLS,
   c("short_left", "short_middle", "short_right", "deep_left", "deep_middle", "deep_right")))
ok("run lanes: 7 lanes left end to right end", length(DETERRENCE_RUN_LANES) == 7L &&
   DETERRENCE_RUN_LANES[1] == "left_end" && DETERRENCE_RUN_LANES[7] == "right_end")
ok("pass cell classification",
   identical(deter_classify_pass_cell(c("left", "Middle", "right", NA, "left"), c("deep", "short", "deep", "short", NA)),
             c("deep_left", "short_middle", "deep_right", NA, NA)))
ok("run lane classification",
   identical(deter_classify_run_lane(c("left", "middle", "right", "right", "left", NA), c("end", NA, "guard", NA, "tackle", "end")),
             c("left_end", "middle", "right_guard", NA, "left_tackle", NA)))

ok("inside/outside: middle and guard gaps inside, tackle and end outside",
   identical(deter_classify_run_io(c("middle", "left", "right", "left", "right", NA, "left"), c(NA, "guard", "tackle", "end", NA, "end", "x")),
             c("inside", "inside", "outside", "outside", NA, NA, NA)))
ok("one-field classification keeps only the allowed values",
   identical(deter_classify_one(c("Left", "middle", "deep", NA), DETERRENCE_PASS_DIRECTION_CATS), c("left", "middle", NA, NA)))
ok("owner bars unchanged by the coarser groupings", DETERRENCE_RANK_AT == 0.7 && DETERRENCE_EARLY_AT == 0.5)
ok("six groupings: grid and lanes as detail, four coarser",
   identical(names(DETERRENCE_VIEWS), c("pass_grid", "pass_direction", "pass_depth", "run_lanes", "run_direction", "run_inside_outside")) &&
   sum(vapply(DETERRENCE_VIEWS, function(v) isTRUE(v$detail), logical(1))) == 2L)
pbp_fake <- data.frame(
  season = CURRENT_SEASON, game_id = "g1", week = 1L, play_id = 1:6, posteam = "KC", defteam = "BUF",
  play_type = c("pass", "pass", "pass", "run", "run", "run"),
  pass_location = c("left", "right", NA, NA, NA, NA), pass_length = c("deep", NA, "short", NA, NA, NA),
  air_yards = c(20, 5, 3, NA, NA, NA), run_location = c(NA, NA, NA, "left", "middle", "right"),
  run_gap = c(NA, NA, NA, "end", NA, NA), qb_scramble = 0, two_point_attempt = 0, success = 1, epa = 0.1,
  stringsAsFactors = FALSE)
pp <- deter_prepare_plays(pbp_fake, CURRENT_SEASON)
ok("plays with only one field charted enter the one-field groupings",
   nrow(pp) == 6L && identical(pp$pass_grid, c("deep_left", NA, NA, NA, NA, NA)) &&
   identical(pp$pass_direction, c("left", "right", NA, NA, NA, NA)) && identical(pp$pass_depth, c("deep", NA, "short", NA, NA, NA)) &&
   identical(pp$run_lanes, c(NA, NA, NA, "left_end", "middle", NA)) && identical(pp$run_direction, c(NA, NA, NA, "left", "middle", "right")) &&
   identical(pp$run_inside_outside, c(NA, NA, NA, "outside", "inside", NA)))
ok("view plays carry the grouping's category", identical(deter_view_plays(pp, "pass_direction")$cat, c("left", "right")))

# ---- Synthetic helpers --------------------------------------------------------
TEAMS <- c("A", "B", "C", "D")
CATS <- c("x", "y")
mk <- function(off, def, cat, n, success = 0, epa = 0, game = paste(off, def), week = 1) {
  data.frame(posteam = rep(off, n), defteam = rep(def, n), cat = rep(cat, n), success = rep(success, n),
             epa = rep(epa, n), game_id = rep(game, n), week = rep(week, n), play_id = seq_len(n),
             stringsAsFactors = FALSE)
}

# ---- 2. Equal-to-league defence gives zero shift ------------------------------
# Every offence throws 30% to x (success 0.5, EPA 0.2) and 70% to y (success 0.4, EPA -0.1)
# against every defence, with different volumes per pairing.
rows <- list()
for (o in TEAMS) for (d in setdiff(TEAMS, o)) {
  k <- match(o, TEAMS) + match(d, TEAMS)   # volume differs by pairing; mix does not
  rows[[length(rows) + 1]] <- rbind(mk(o, d, "x", 15L * k, 1, 0.4), mk(o, d, "x", 15L * k, 0, 0),
                                    mk(o, d, "y", 28L * k, 1, 0.1), mk(o, d, "y", 42L * k, 0, -0.3))
}
eq <- do.call(rbind, rows)
tot <- deter_totals(eq, CATS, TEAMS)
for (di in seq_along(TEAMS)) {
  m <- deter_measures(eq[eq$defteam == TEAMS[di], ], deter_baseline_excluding(tot, di), TEAMS, CATS)
  ok(sprintf("equal-to-league defense %s: zero shift on all statistics", TEAMS[di]),
     near(deter_shift(m, "deterrence"), 0) && near(deter_shift(m, "success_rate"), 0) && near(deter_shift(m, "epa_per_play"), 0),
     sprintf("det=%s sr=%s", paste(round(deter_shift(m, "deterrence"), 12), collapse = ","),
             paste(round(deter_shift(m, "success_rate"), 12), collapse = ",")))
}

# ---- 3. Opponent weighting (hand-computed) ------------------------------------
# Defence A faces B (10 plays, all to x) and C (30 plays, all to y).
# Against everyone else: B throws to x 50% of the time, C 10%.
w <- rbind(
  mk("B", "A", "x", 10, success = 1, epa = 0.5),
  mk("C", "A", "y", 30, success = 0, epa = -0.2),
  mk("B", "D", "x", 20, success = 0, epa = 0.1), mk("B", "D", "y", 20, success = 1, epa = 0.3),
  mk("C", "D", "x", 5, success = 1, epa = 1.0), mk("C", "D", "y", 45, success = 1, epa = 0.2),
  mk("D", "B", "x", 4, success = 0, epa = 0), mk("D", "B", "y", 4, success = 0, epa = 0))
tw <- deter_totals(w, CATS, TEAMS)
bA <- deter_baseline_excluding(tw, 1L)
ok("baseline excludes this defense: B's share to x against others is 0.5", near(bA$share[2, 1], 0.5))
ok("baseline excludes this defense: C's share to x against others is 0.1", near(bA$share[3, 1], 0.1))
mA <- deter_measures(w[w$defteam == "A", ], bA, TEAMS, CATS)
# Expected x share = (10 * 0.5 + 30 * 0.1) / 40 = 0.2; observed = 10 / 40 = 0.25 -> +5.0 points.
ok("deterrence weights opponents by plays: expected 20%, observed 25%, shift +5.0",
   near(mA$share_exp[1], 0.2) && near(mA$share_obs[1], 0.25) && near(deter_shift(mA, "deterrence")[1], 5))
# Contest in x: only B has plays in x against A (10); B's success in x against others = 0 -> expected 0,
# observed 1 -> +100 points; EPA expected 0.1, observed 0.5 -> +0.4.
ok("contest compares the same offenses in the cell", near(deter_shift(mA, "success_rate")[1], 100) &&
   near(deter_shift(mA, "epa_per_play")[1], 0.4))
# Contest in y: only C (30 plays); C's success in y against others = 1 -> shift -100; EPA 0.2 -> -0.4.
ok("contest in y: shift -100 points, EPA -0.4", near(deter_shift(mA, "success_rate")[2], -100) &&
   near(deter_shift(mA, "epa_per_play")[2], -0.4))
# A different volume mix changes only the weights: 30 B plays and 10 C plays -> expected (15 + 1) / 40 = 0.4.
w2 <- rbind(w[!(w$defteam == "A"), ], mk("B", "A", "x", 30), mk("C", "A", "y", 10))
m2 <- deter_measures(w2[w2$defteam == "A", ], deter_baseline_excluding(deter_totals(w2, CATS, TEAMS), 1L), TEAMS, CATS)
ok("weights follow the opponents' plays in the sample", near(m2$share_exp[1], 0.4))

# Pooled contest (front-office#358): play-weighted mean of the cell shifts.
# x: 10 plays, +100 points; y: 30 plays, -100 points -> (1000 - 3000) / 40 = -50.
pA <- deter_pooled(mA)
ok("pooled contest is the play-weighted mean of the cell shifts",
   near(deter_shift(pA, "success_rate"), -50) && near(deter_shift(pA, "epa_per_play"), (10 * 0.4 + 30 * -0.4) / 40) && pA$plays == 40)
m_eq <- deter_measures(eq[eq$defteam == "A", ], deter_baseline_excluding(tot, 1L), TEAMS, CATS)
ok("pooled contest of an equal-to-league defense is zero",
   near(deter_shift(deter_pooled(m_eq), "success_rate"), 0) && near(deter_shift(deter_pooled(m_eq), "epa_per_play"), 0))

# Default-view rule: finest grouping with most figures shown; otherwise the largest shown share.
vr <- list(list(id = "g", family = "pass", categories = 1:6, shown_share = 0.6, ranked = 0),
           list(id = "d", family = "pass", categories = 1:3, shown_share = 0.9, ranked = 5),
           list(id = "l", family = "run", categories = 1:7, shown_share = 0.2, ranked = 0),
           list(id = "r", family = "run", categories = 1:3, shown_share = 0.3, ranked = 0),
           list(id = "io", family = "run", categories = 1:2, shown_share = 0.3, ranked = 4))
ok("default: finest grouping where most figures are shown", deter_pick_default(vr, "pass")$view == "g" && deter_pick_default(vr, "pass")$majority_shown)
ok("default when none has a majority: largest share, then more ranked", deter_pick_default(vr, "run")$view == "io" && !deter_pick_default(vr, "run")$majority_shown)

# ---- 4. Bootstrap weights and halves -------------------------------------------
sA <- w[w$defteam == "A", ]
ok("unit weights equal the unweighted measures",
   isTRUE(all.equal(deter_measures(sA, bA, TEAMS, CATS, w = rep(1, nrow(sA))), mA)))
ok("weight 2 on every play leaves shares and rates unchanged",
   isTRUE(all.equal(deter_measures(sA, bA, TEAMS, CATS, w = rep(2, nrow(sA)))$share_obs, mA$share_obs)))
hp <- rbind(mk("B", "A", "x", 2, game = "g1", week = 1), mk("C", "A", "x", 2, game = "g2", week = 2),
            mk("B", "A", "y", 2, game = "g3", week = 3), mk("C", "A", "y", 2, game = "g4", week = 4))
h <- deter_halves(hp[c(7:8, 1:6), ])
ok("halves: odd games (weeks 1, 3) and even games (weeks 2, 4)",
   setequal(unique(h$A$game_id), c("g1", "g3")) && setequal(unique(h$B$game_id), c("g2", "g4")))

# ---- 5. Tier rule ------------------------------------------------------------------
ok("owner bars", DETERRENCE_RANK_AT == 0.7 && DETERRENCE_EARLY_AT == 0.5)
ok("ranked needs agreement >= 0.7 and the ranked minimum", deter_tier(400, 100, 300, 0.75) == "ranked")
ok("agreement 0.6 caps at early read", deter_tier(400, 100, 300, 0.6) == "early_read")
ok("below the early minimum is hidden", deter_tier(50, 100, 300, 0.9) == "hidden")
ok("agreement below 0.5 is hidden whatever the sample", deter_tier(1000, 10, 20, 0.49) == "hidden")
ok("no minimum reached on the grid is hidden", deter_tier(1000, NULL, NULL, 0.9) == "hidden")

# ---- 6. Published JSON ---------------------------------------------------------------
path <- WEB_JSON_DEFENCE_DETERRENCE
if (!file.exists(path)) {
  cat(sprintf("[SKIP] %s not present\n", path))
} else {
  raw <- paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  j <- fromJSON(raw, simplifyVector = FALSE)
  ok("generated_at is UTC ISO-8601", grepl("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z$", j$generated_at))
  ok("current season only", j$season == CURRENT_SEASON)
  ok("32 teams, all of NFL_TEAMS", length(j$teams) == 32L && setequal(vapply(j$teams, `[[`, "", "team"), names(NFL_TEAMS)))
  ok("6 pass cells and 7 run lanes per team",
     all(vapply(j$teams, function(t) length(t$pass_grid) == 6L && length(t$run_lanes) == 7L, logical(1))))
  rel <- setNames(j$reliability$measures, vapply(j$reliability$measures, `[[`, "", "measure_id"))
  fine <- Filter(function(m) m$view %in% c("pass_grid", "run_lanes") && m$category != "all", j$reliability$measures)
  ok("reliability covers the 39 detail measures (6 x 3 + 7 x 3)", length(fine) == 39L)
  ok("reliability covers every grouping: 39 detail + 4 pooled + 30 coarser", length(rel) == 73L)
  ok("schema 1.1 with groupings, default view and pooling report",
     identical(j$schema_version, "1.1") && length(j$views) == 6L && length(j$pooling) == 4L &&
     j$default_view$pass$view %in% c("pass_grid", "pass_direction", "pass_depth") &&
     j$default_view$run$view %in% c("run_lanes", "run_direction", "run_inside_outside"))
  ok("view tier counts add up to teams x categories x 3",
     all(vapply(j$views, function(v) v$figures == 32L * length(v$categories) * 3L &&
                  v$ranked + v$early_read + v$hidden == v$figures, logical(1))))
  bad_v <- character(0)
  for (t in j$teams) {
    for (vid in c("pass_direction", "pass_depth", "run_direction", "run_inside_outside")) {
      cells <- t$views[[vid]]
      if (length(cells) != length(DETERRENCE_VIEWS[[vid]]$cats)) bad_v <- c(bad_v, sprintf("%s %s length", t$team, vid))
      for (c in cells) for (s in DETER_STATS) {
        f <- c[[s]]; r <- rel[[paste(vid, c$id, s, sep = ".")]]
        if (is.null(r)) { bad_v <- c(bad_v, sprintf("%s %s.%s.%s no reliability", t$team, vid, c$id, s)); next }
        if (f$tier != "hidden" && (is.null(f$value) || is.null(f$lo) || is.null(f$hi))) bad_v <- c(bad_v, sprintf("%s %s %s no interval", t$team, vid, c$id))
        if (f$tier == "hidden" && !is.null(f$value)) bad_v <- c(bad_v, sprintf("%s %s %s hidden value", t$team, vid, c$id))
        if (f$tier == "ranked" && (is.null(r$full_season$r_sb) || r$full_season$r_sb < 0.7 || f$sample < r$min_sample_ranked))
          bad_v <- c(bad_v, sprintf("%s %s %s ranked without qualifying", t$team, vid, c$id))
      }
    }
    for (fam in c("pass", "run")) {
      pc <- t$pooled_contest[[fam]]
      for (s in c("success_rate", "epa_per_play")) {
        f <- pc[[s]]; r <- rel[[paste(fam, "all", s, sep = ".")]]
        if (is.null(f) || is.null(r)) { bad_v <- c(bad_v, sprintf("%s pooled %s %s missing", t$team, fam, s)); next }
        if (f$tier != "hidden" && (is.null(f$lo) || is.null(f$hi))) bad_v <- c(bad_v, sprintf("%s pooled %s %s no interval", t$team, fam, s))
        if (f$tier == "ranked" && (r$full_season$r_sb < 0.7 || f$sample < r$min_sample_ranked)) bad_v <- c(bad_v, sprintf("%s pooled ranked", t$team))
      }
    }
  }
  ok("coarser groupings and pooled contest: intervals and tiers follow the reliability data", !length(bad_v), paste(head(bad_v, 5), collapse = "; "))
  bad <- character(0)
  for (t in j$teams) for (fam in c("pass", "run")) {
    cells <- if (fam == "pass") t$pass_grid else t$run_lanes
    for (c in cells) {
      if (!is.numeric(c$plays)) bad <- c(bad, sprintf("%s %s plays", t$team, c$id))
      for (s in DETER_STATS) {
        f <- c[[s]]; r <- rel[[paste(fam, c$id, s, sep = ".")]]
        shown <- f$tier != "hidden"
        if (shown && (is.null(f$value) || is.null(f$lo) || is.null(f$hi))) bad <- c(bad, sprintf("%s %s %s no interval", t$team, c$id, s))
        if (!shown && !is.null(f$value)) bad <- c(bad, sprintf("%s %s %s hidden value published", t$team, c$id, s))
        if (f$tier == "ranked" && (is.null(r$full_season$r_sb) || r$full_season$r_sb < 0.7 || f$sample < r$min_sample_ranked || is.null(f$percentile)))
          bad <- c(bad, sprintf("%s %s %s ranked without qualifying", t$team, c$id, s))
        if (f$tier == "early_read" && (is.null(r$full_season$r_sb) || r$full_season$r_sb < 0.5 || f$sample < r$min_sample_early_read || !is.null(f$percentile)))
          bad <- c(bad, sprintf("%s %s %s early read inconsistent", t$team, c$id, s))
      }
    }
  }
  ok("every shown figure has an interval; tiers follow the reliability data", !length(bad), paste(head(bad, 5), collapse = "; "))
  ok("no defender or player fields (key names)", !grepl('"[a-z_]*(player|defender|gsis|passer|rusher)[a-z_]*":', raw, ignore.case = TRUE))
  ok("no betting terms", !grepl("\\b(bet|bets|betting|wager|stake|moneyline|parlay|sportsbook|bookmaker|vig|vigorish|gambling|spread|spreads|over/under|implied_probability|market_odds)\\b", raw, ignore.case = TRUE))
}

# ---- Static checks on the builder ------------------------------------------------------
src <- paste(readLines("build_defence_deterrence.R", warn = FALSE), collapse = "\n")
ok("builder reads only the current-season cache", grepl("CACHE_DNA_PBP", src) && !grepl("load_pbp\\(seasons\\s*=\\s*[0-9]", src))
ok("builder has no betting terms", !grepl("\\b(bet|bets|betting|wager|moneyline|parlay|sportsbook|bookmaker|gambling|spread)\\b", src, ignore.case = TRUE))

cat(sprintf("\n%d failure(s)\n", failures))
if (failures > 0) quit(status = 1)
