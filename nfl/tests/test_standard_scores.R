# ==============================================================================
# tests/test_standard_scores.R - percentile and z-score convention ZS-1, NFL
# (front-office#386; spec front-office#344; port of NBA_analytics#455's tests).
# Small hand-built inputs only; no cache, no network.
#
# Usage: Rscript tests/test_standard_scores.R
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
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label)) else {
    failures <<- failures + 1L; cat(sprintf("[FAIL] %s\n", label))
  }
}
near <- function(a, b, tol = 1e-9) isTRUE(all.equal(a, b, tolerance = tol))
is_err <- function(expr) inherits(tryCatch(expr, error = function(e) e), "error")

source(file.path(REPO_ROOT, "R", "standard_scores.R"))

# 1. Mid-rank percentile ------------------------------------------------------
p <- percentile_midrank(c(1, 2, 2, 3))
ok("percentile: hand values 12.5 / 50 / 50 / 87.5 with a tie", identical(p, c(12.5, 50, 50, 87.5)))
ok("percentile: tied values share one percentile", p[2] == p[3])
p10 <- percentile_midrank(1:10)
ok("percentile: lowest of 10 is 5, highest is 95 (never 0 or 100)",
   p10[1] == 5 && p10[10] == 95 && all(p10 > 0 & p10 < 100))
ok("percentile: a lone member is 50", percentile_midrank(7) == 50)
ok("percentile: all tied gives 50 for each", all(percentile_midrank(rep(3, 5)) == 50))
ok("percentile: follows the raw value (higher x, higher percentile)",
   all(diff(percentile_midrank(c(-3, -1, 0, 4))) > 0))
ok("percentile: NA x gives NA and NA peers are dropped",
   identical(percentile_midrank(c(1, NA, 3), c(1, NA, 3)), c(25, NA, 75)))
ok("percentile: rounded to 1 dp from unrounded values (1/3 of 3 -> 16.7)",
   percentile_midrank(1, c(1, 2, 3)) == 16.7)
ok("percentile: digits = NULL keeps the unrounded value",
   near(percentile_midrank(1, c(1, 2, 3), digits = NULL), 100 / 6))
p200 <- percentile_midrank(1:200)
ok("percentile: 200 members, extremes 0.2 and 99.8 (never 0 or 100 after rounding)",
   p200[1] == 0.2 && p200[200] == 99.8)

# 2. Transforms ---------------------------------------------------------------
lo <- z_transform(0, "logit", attempts = 10)
hi <- z_transform(1, "logit", attempts = 10)
ok("empirical logit at 0%: ln(0.5 / 10.5)", near(lo, log(0.5 / 10.5)))
ok("empirical logit at 100%: ln(10.5 / 0.5), finite and symmetric",
   near(hi, log(10.5 / 0.5)) && is.finite(hi) && near(hi, -lo))
ok("empirical logit at 50% is 0", near(z_transform(0.5, "logit", attempts = 40), 0))
ok("logit refuses a percent-scale rate", is_err(z_transform(45, "logit", attempts = 10)))
ok("logit refuses missing attempts", is_err(z_transform(0.4, "logit")))
ok("log: ln(x) for x > 0, NA for 0 and negative",
   identical(is.na(z_transform(c(exp(1), 0, -1), "log")), c(FALSE, TRUE, TRUE)) &&
   near(z_transform(exp(1), "log"), 1))
ok("sqrt: NA for a negative value", is.na(z_transform(-4, "sqrt")) && z_transform(9, "sqrt") == 3)
ok("normal_score: qnorm of the unrounded mid-rank percentile",
   near(z_transform(c(1, 2, 3), "normal_score"), qnorm(c(1, 3, 5) / 6)))
ok("unknown z_type is refused", is_err(z_transform(1, "cube")))

# 3. Skewness and the z_type actually used -----------------------------------
ok("skewness of a symmetric set is 0", near(sample_skewness(1:11), 0))
x_skew <- c(rep(1, 10), 50)
ok("skewness of a long right tail is > 1", sample_skewness(x_skew) > 1)
ok("skewness matches G1 hand formula for 1,2,10",
   near(sample_skewness(c(1, 2, 10)), {
     d <- c(1, 2, 10) - mean(c(1, 2, 10)); g1 <- mean(d^3) / mean(d^2)^1.5
     g1 * sqrt(3 * 2) / 1 }))
rz <- resolve_z_type(x_skew, "plain", "sqrt")
ok("skewness switch: plain with |skewness| > 1 moves to its named transform",
   rz$z_type == "sqrt" && rz$declared == "plain" && rz$switched)
rz2 <- resolve_z_type(1:11, "plain", "sqrt")
ok("skewness switch: symmetric plain stat stays plain", rz2$z_type == "plain" && !rz2$switched)
ok("skewness switch: left tail (skewness < -1) also moves",
   resolve_z_type(c(rep(50, 10), 1), "plain", "normal_score")$z_type == "normal_score")
ok("skewness switch: no named transform given is an error",
   is_err(resolve_z_type(x_skew, "plain")))
ok("skewness switch: a declared transform is never moved by skewness",
   resolve_z_type(x_skew, "logit")$z_type == "logit")
rz3 <- resolve_z_type(c(-1, 1:12), "sqrt")
ok("sqrt falls back to normal_score when a peer value is negative (rushing yards)",
   rz3$z_type == "normal_score" && rz3$switched)
ok("sqrt stays sqrt with no negative peer", resolve_z_type(0:12, "sqrt")$z_type == "sqrt")

# 4. One peer group -----------------------------------------------------------
g <- group_scores(1:10, rep(TRUE, 10), "plain")
ok("plain z: (10 - 5.5) / sd(1:10) = 1.49 (sample sd, 2 dp)",
   g$z[10] == round(4.5 / sd(1:10), 2) && g$z[10] == 1.49 && g$n == 10L)
ok("plain z: mean member is 0 on a symmetric group", near(mean(g$z), 0))
xl <- c(0, NA, 2^(1:10))
gl <- group_scores(xl, rep(TRUE, 12), "log")
ok("log: zero and missing are left out of the peer group",
   is.na(gl$z[1]) && is.na(gl$percentile[1]) && is.na(gl$z[2]) && gl$n == 10L)
ok("log: the smallest positive value has percentile 5 among the 10", gl$percentile[3] == 5)
g9 <- group_scores(1:9, rep(TRUE, 9), "plain")
ok("group of 9 gives NA for every member and n 0", all(is.na(g9$z)) &&
   all(is.na(g9$percentile)) && g9$n == 0L)
glg <- group_scores(c(0, 1, rep(0.5, 8)), rep(TRUE, 10), "logit", attempts = rep(20, 10))
ok("logit group: 0% and 100% members get finite z of opposite sign",
   is.finite(glg$z[1]) && is.finite(glg$z[2]) && glg$z[1] < 0 && glg$z[2] > 0)
gns <- group_scores(c(-30, 0:8, 400), rep(TRUE, 11), "normal_score")
ok("normal_score group: z from rank only (an extreme value does not stretch it)",
   gns$z[11] == round((qnorm(21 / 22) - mean(qnorm((2 * (1:11) - 1) / 22))) /
                        sd(qnorm((2 * (1:11) - 1) / 22)), 2))

# 5. NFL position groups (decision 6) -----------------------------------------
ok("mapping: offence QB / RB / WR / TE (FB and HB are RB)",
   identical(nfl_position_group(c("QB", "RB", "FB", "HB", "WR", "TE")),
             c("QB", "RB", "RB", "RB", "WR", "TE")))
ok("mapping: defensive line DE / DT / NT / DL / EDGE / IDL -> DL",
   all(nfl_position_group(c("DE", "DT", "NT", "DL", "EDGE", "IDL")) == "DL"))
ok("mapping: linebackers LB / ILB / MLB / OLB -> LB",
   all(nfl_position_group(c("LB", "ILB", "MLB", "OLB")) == "LB"))
ok("mapping: secondary CB / S / SS / FS / SAF / DB / NB -> DB",
   all(nfl_position_group(c("CB", "S", "SS", "FS", "SAF", "DB", "NB")) == "DB"))
ok("mapping: case and spaces ignored",
   identical(nfl_position_group(c(" cb", "de ")), c("DB", "DL")))
ok("mapping: OL, K, P, unknown and missing have no group",
   all(is.na(nfl_position_group(c("T", "G", "C", "OL", "K", "P", "LS", "XYZ", NA)))))
ok("mapping: every position string on the current leader cards has a group",
   !anyNA(nfl_position_group(c("QB", "RB", "WR", "TE", "CB", "MLB", "SAF", "DE", "LB", "DT", "OLB"))))

# Seven groups, sizes 10 to 16, plus one OL row (league only) and one QB below
# the sample minimum.
grp_sizes <- c(QB = 11, RB = 12, WR = 13, TE = 14, DL = 15, LB = 16, DB = 10)
pos <- rep(names(grp_sizes), grp_sizes)
x <- unlist(lapply(grp_sizes, function(k) seq_len(k) * 1.0), use.names = FALSE)
pos <- c(pos, NA); x <- c(x, 5)
smp <- rep(20, length(x)); smp[1] <- 3
ss <- standard_scores(x, pos, sample = smp, sample_minimum = 10,
                      declared = "plain", skew_transform = "sqrt")
sc <- ss$scores
for (pg in names(grp_sizes)) {
  m <- which(pos == pg & smp >= 10)
  k <- length(m)
  ok(sprintf("standard_scores: %s position z and percentile are within-%s (%d members)", pg, pg, k),
     k >= 10 && ss$peer_groups$position[[pg]] == k &&
       identical(sc$percentile_position[m], percentile_midrank(x[m])) &&
       identical(sc$z_position[m], round((x[m] - mean(x[m])) / sd(x[m]), 2)))
}
ok("standard_scores: QB below the sample minimum leaves 10 QBs and gets NA everywhere",
   ss$peer_groups$position$QB == 10L && is.na(sc$percentile_league[1]) &&
   is.na(sc$z_league[1]) && is.na(sc$percentile_position[1]) && is.na(sc$z_position[1]))
ok("standard_scores: a row with no position group gets league values only",
   !is.na(sc$percentile_league[length(x)]) && is.na(sc$percentile_position[length(x)]))
ok("standard_scores: league count is every qualified row",
   ss$peer_groups$league == sum(smp >= 10))
ok("standard_scores: peer_groups lists all seven NFL groups in order",
   identical(names(ss$peer_groups$position), SS_NFL_POSITIONS))
ok("standard_scores: raw position strings are refused (map them first)",
   is_err(standard_scores(1:12, rep("CB", 12), sample = rep(20, 12), sample_minimum = 1,
                          declared = "plain", skew_transform = "sqrt")))
pos9 <- c(rep("LB", 9), rep("DB", 12))
ss9 <- standard_scores(c(1:9, 1:12), pos9, sample = rep(20, 21), sample_minimum = 10,
                       declared = "plain", skew_transform = "sqrt")
ok("standard_scores: LB group of 9 gives NA position values, not merged with DB",
   all(is.na(ss9$scores$z_position[1:9])) && all(is.na(ss9$scores$percentile_position[1:9])) &&
   ss9$peer_groups$position$LB == 0L && ss9$peer_groups$position$DB == 12L &&
   all(!is.na(ss9$scores$z_league[1:9])))
ss_na <- standard_scores(x, pos, sample = smp, sample_minimum = NA,
                         declared = "plain", skew_transform = "sqrt")
ok("standard_scores: NA minimum (curve never reaches 0.7) qualifies nobody",
   all(is.na(ss_na$scores$percentile_league)) && ss_na$peer_groups$league == 0L)
xs <- c(rep(1, 20), 60, 70)
ss_sk <- standard_scores(xs, NULL, sample = rep(20, 22), sample_minimum = 10,
                         declared = "plain", skew_transform = "sqrt")
ok("standard_scores: skewed plain stat is scored with sqrt and says so",
   ss_sk$z_type$z_type == "sqrt" &&
   near(ss_sk$scores$z_league[22], round((sqrt(70) - mean(sqrt(xs))) / sd(sqrt(xs)), 2)))
ok("standard_scores: team stats (no position) have league columns only",
   !("z_position" %in% names(ss_sk$scores)) && is.null(ss_sk$peer_groups$position))
ry <- c(-12, seq(5, 110, length.out = 11))
ss_ry <- standard_scores(ry, rep("RB", 12), sample = rep(8, 12), sample_minimum = 2,
                         declared = "sqrt")
ok("standard_scores: rushing yards per game with a negative value uses normal_score",
   ss_ry$z_type$z_type == "normal_score" && !anyNA(ss_ry$scores$z_position))
rate <- c(0, 1, seq(0.3, 0.7, length.out = 10)); att <- c(5, 5, rep(100, 10))
ss_lg <- standard_scores(rate, rep("WR", 12), sample = att, sample_minimum = 5,
                         declared = "logit", attempts = att)
ok("standard_scores: catch rate 0% and 100% on a logit stat get finite z",
   all(is.finite(ss_lg$scores$z_position[1:2])))

# 6. Traded players: season totals (decision 8) -------------------------------
rows <- data.frame(player_id = c("a", "b", "a", "c"), team = c("BUF", "KC", "MIA", "DET"),
                   position = c("WR", "TE", "WR", "RB"), week_last = c(6, 13, 13, 13),
                   rec_yards = c(300, 500, 200, NA), targets = c(30, 60, 20, 4),
                   stringsAsFactors = FALSE)
tot <- ss_season_totals(rows, "player_id", c("rec_yards", "targets"),
                        keep_cols = c("team", "position"), order_col = "week_last")
a <- tot[tot$player_id == "a", ]
ok("traded player: one row, counts summed over both teams",
   nrow(tot) == 3L && a$rec_yards == 500 && a$targets == 50)
ok("traded player: rate from the season totals (500 / 50 = 10), not an average of rates",
   a$rec_yards / a$targets == 10)
ok("traded player: team and position from the most recent row",
   a$team == "MIA" && a$position == "WR")
ok("season totals: an all-missing count stays NA, a one-team player is unchanged",
   is.na(tot$rec_yards[tot$player_id == "c"]) && tot$targets[tot$player_id == "b"] == 60)

# 7. Outlier ------------------------------------------------------------------
o <- standard_outlier(c(1.995, 1.994, -2, 2.00, NA, -1.9949))
ok("outlier: z 1.995 rounds to 2.00 and counts", o$is_outlier[1] && o$direction[1] == "up")
ok("outlier: z 1.994 rounds to 1.99 and does not", !o$is_outlier[2] && is.na(o$direction[2]))
ok("outlier: z -2 counts, direction down", o$is_outlier[3] && o$direction[3] == "down")
ok("outlier: exactly 2.00 counts (inclusive)", o$is_outlier[4])
ok("outlier: NA z is not an outlier", !o$is_outlier[5] && is.na(o$direction[5]))
ok("outlier: -1.9949 rounds to -1.99 and does not", !o$is_outlier[6])
sc2 <- data.frame(z_league = c(2.1, 0), z_position = c(0, -2.3))
ok("outlier: players use the position z", identical(outlier_z_for_level(sc2, "player"), c(0, -2.3)))
ok("outlier: teams use the league z", identical(outlier_z_for_level(sc2, "team"), c(2.1, 0)))

# 8. Reliability status -------------------------------------------------------
st <- reliability_status(c(2, 3, 6, 7, 40, NA), ranked_minimum = 7, early_read_minimum = 3)
ok("status: hidden / early_read / early_read / ranked / ranked / hidden",
   identical(st, c("hidden", "early_read", "early_read", "ranked", "ranked", "hidden")))
ok("status: no ranked minimum caps at early_read",
   identical(reliability_status(c(1, 500), NA, 100), c("hidden", "early_read")))
ok("status: no minimum at all is hidden",
   identical(reliability_status(c(1, 5000), NA, NA), c("hidden", "hidden")))
scr <- data.frame(percentile_league = c(10, 50, 90), z_league = c(-1, 0, 1),
                  percentile_position = c(10, 50, 90), z_position = c(-1, 0, 1))
ar <- apply_reliability(scr, c("hidden", "early_read", "ranked"))
ok("early_read and hidden give NA percentile and z; ranked keeps them",
   all(is.na(unlist(ar[1:2, ]))) && identical(unlist(ar[3, ], use.names = FALSE), c(90, 1, 90, 1)))

# 9. Minimums from study curves (hand-built list in the NFL study's shape) ----
cur <- function(n, r) lapply(seq_along(n), function(i) list(n = n[i], n_players = 100, r = r[i]))
cx <- function(p5, p7) list(split_half = list(list(bar = 0.5, point = p5), list(bar = 0.6, point = NULL),
                                              list(bar = 0.7, point = p7), list(bar = 0.8, point = NULL)))
study <- list(
  settings = list(grid_games = 1:5, grid_dropbacks = c(10, 25, 50), grid_carries = c(10, 20, 30),
                  grid_targets = c(5, 10), grid_def_snaps = c(25, 50, 100)),
  stats = list(
    pass_ypg = list(label = "Passing yards per game", group = "passing", unit = "games",
                    unit_label = "games played",
                    split_half = cur(1:5, c(0.3, 0.55, 0.69, 0.70, 0.8)), crossings = cx(2, 4)),
    sack_rate = list(label = "Sack rate", group = "passing", unit = "dropbacks", unit_label = "dropbacks",
                     split_half = cur(c(10, 25, 50), c(0.1, 0.52, 0.48)), crossings = cx(25, NULL)),
    rush_yac = list(label = "Yards after contact", group = "rushing", unit = "pfr_carries",
                    unit_label = "carries (PFR)",
                    split_half = list(list(n = 10, r = 0.2), list(n = 20, r = 0.3), list(n = 30, r = NULL)),
                    crossings = cx(NULL, NULL)),
    press_ps = list(label = "Pressures per 100 defensive snaps", group = "defense", unit = "def_snaps",
                    unit_label = "defensive snaps", split_half = cur(c(25, 50, 100), c(0.49, 0.6, 0.72)),
                    crossings = cx(50, 100))))
dm <- derive_reliability_minimums(study)
b <- dm[dm$key == "pass_ypg", ]
ok("minimums: ranked = first grid n with r >= 0.7 (0.69 does not count)",
   b$ranked_minimum == 4 && b$early_read_minimum == 2 && b$unit == "games")
sr <- dm[dm$key == "sack_rate", ]
ok("minimums: curve that reaches 0.5 then dips keeps the first crossing; 0.7 never -> NA",
   sr$early_read_minimum == 25 && is.na(sr$ranked_minimum))
yc <- dm[dm$key == "rush_yac", ]
ok("minimums: never reaching 0.5 gives NA for both; a null r point is skipped",
   is.na(yc$ranked_minimum) && is.na(yc$early_read_minimum) && yc$max_split_half_r == 0.3)
ok("minimums: defensive snaps unit uses grid_def_snaps (0.49 is not 0.5)",
   dm$early_read_minimum[dm$key == "press_ps"] == 50 && dm$ranked_minimum[dm$key == "press_ps"] == 100)
ok("minimums: agree with the study's own crossing points", all(dm$matches_published))
bad <- study; bad$stats$pass_ypg$split_half <- lapply(bad$stats$pass_ypg$split_half,
                                                      function(p) { p$r <- NULL; p })
ok("minimums: a curve without r stops with an error", is_err(derive_reliability_minimums(bad)))
bad2 <- study; bad2$stats$pass_ypg$split_half <- cur(c(1, 2, 99), c(0.1, 0.2, 0.9))
ok("minimums: a curve off the settings grid stops with an error", is_err(derive_reliability_minimums(bad2)))
bad3 <- study; bad3$stats$pass_ypg$unit <- "furlongs"
ok("minimums: a unit with no settings grid stops with an error", is_err(derive_reliability_minimums(bad3)))

# 10. Players-hub inventory rows ----------------------------------------------
hub <- ss_nfl_players_hub_stats()
ok("hub: 32 ranked Players-hub rows (inventory section 5: NFL Players 32 / 40)", nrow(hub) == 32L)
ok("hub: ids unique and every z_type is a convention type",
   !anyDuplicated(hub$id) && all(hub$z_type %in% SS_Z_TYPES))
ok("hub: season totals and stats off the study have no curve (pending_335)",
   all(is.na(hub$study_key[hub$sample_unit == "season_total"])) &&
   all(is.na(hub$study_key[hub$file != "player_leaders.json"])))

# 11. standard_scores block ---------------------------------------------------
meta <- list(
  pass_ypg = standard_score_stat_meta("sqrt", FALSE, ss$peer_groups, "games", b,
                                      split_half_at_minimum = 0.70),
  sack_rate = standard_score_stat_meta("logit", TRUE, ss$peer_groups, "dropbacks", sr,
                                       split_half_at_minimum = 0.52),
  rush_yac = standard_score_stat_meta("plain", FALSE, list(league = 0L), "designed_carries", yc),
  sacks = standard_score_stat_meta("sqrt", FALSE, ss$peer_groups, "season_total", NULL))
ok("meta: ranked / early_read / hidden / pending_335",
   meta$pass_ypg$status == "ranked" && meta$sack_rate$status == "early_read" &&
   meta$rush_yac$status == "hidden" && meta$sacks$status == "pending_335")
ok("meta: sample_minimum follows the status",
   meta$pass_ypg$sample_minimum == 4 && meta$sack_rate$sample_minimum == 25 &&
   is.na(meta$rush_yac$sample_minimum))
blk <- build_standard_scores_block("2026", meta)
ok("block: top-level fields per spec 3.6",
   identical(names(blk$standard_scores), c("convention_version", "season", "outlier_abs_z", "stats")) &&
   blk$standard_scores$convention_version == 1L && blk$standard_scores$outlier_abs_z == 2)
ok("block: each stat carries the seven spec fields",
   identical(names(blk$standard_scores$stats$pass_ypg),
             c("z_type", "lower_is_better", "peer_groups", "sample_unit",
               "sample_minimum", "split_half_agreement", "status")))
if (requireNamespace("jsonlite", quietly = TRUE)) {
  js <- jsonlite::fromJSON(jsonlite::toJSON(blk, auto_unbox = TRUE, na = "null", digits = NA),
                           simplifyVector = FALSE)
  ok("block JSON: position counts as an object, NA as null",
     js$standard_scores$stats$pass_ypg$peer_groups$position$DL == 15 &&
     is.null(js$standard_scores$stats$sacks$sample_minimum))
}
ok("block: unknown status is refused", is_err(
  build_standard_scores_block("2026", list(a = list(status = "maybe", z_type = "plain")))))

# Zero rows must not error.
zero <- standard_scores(numeric(0), position = character(0), sample = numeric(0),
                        sample_minimum = 0, declared = "plain")
ok("zero rows: empty scores with all four columns",
   nrow(zero$scores) == 0L &&
     identical(names(zero$scores), c("percentile_league", "z_league", "percentile_position", "z_position")))

cat(sprintf("\n%d check(s), %d failure(s)\n", checks, failures))
if (failures > 0L) quit(status = 1L)
