# ==============================================================================
# tests/test_standard_scores.R - percentile and z-score convention ZS-1
# (kailot-harris/front-office#384; spec front-office#344; ported from
# NBA_analytics#455). Small hand-built inputs, plus one read of the tracked
# study file docs/research/leader_reliability_study_results.json; no cache, no
# network. Prints [PASS]/[FAIL] lines for .github/scripts/run-tests.R.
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

# 2. Transforms ---------------------------------------------------------------
lo <- z_transform(0, "logit", attempts = 10)
hi <- z_transform(1, "logit", attempts = 10)
ok("empirical logit at 0%: ln(0.5 / 10.5)", near(lo, log(0.5 / 10.5)))
ok("empirical logit at 100%: ln(10.5 / 0.5), finite and symmetric",
   near(hi, log(10.5 / 0.5)) && is.finite(hi) && near(hi, -lo))
ok("empirical logit at 50% is 0", near(z_transform(0.5, "logit", attempts = 40), 0))
ok("logit refuses a percent-scale rate",
   inherits(tryCatch(z_transform(45, "logit", attempts = 10), error = function(e) e), "error"))
ok("logit refuses missing attempts",
   inherits(tryCatch(z_transform(0.4, "logit"), error = function(e) e), "error"))
ok("log: ln(x) for x > 0, NA for 0 and negative",
   identical(is.na(z_transform(c(exp(1), 0, -1), "log")), c(FALSE, TRUE, TRUE)) &&
   near(z_transform(exp(1), "log"), 1))
ok("sqrt: NA for a negative value", is.na(z_transform(-4, "sqrt")) && z_transform(9, "sqrt") == 3)
ok("normal_score: qnorm of the unrounded mid-rank percentile",
   near(z_transform(c(1, 2, 3), "normal_score"), qnorm(c(1, 3, 5) / 6)))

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
ok("skewness switch: no named transform given is an error",
   inherits(tryCatch(resolve_z_type(x_skew, "plain"), error = function(e) e), "error"))
rz3 <- resolve_z_type(c(-1, 1:12), "sqrt")
ok("sqrt falls back to normal_score when a peer value is negative",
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

# 5. League and position for one stat ----------------------------------------
set.seed(1)
pos <- c(rep("G", 9), rep("F", 10), rep("C", 12))
x <- c(1:9, 11:20, 21:32)
smp <- rep(20, length(x)); smp[31] <- 5
ss <- standard_scores(x, pos, sample = smp, sample_minimum = 10,
                      declared = "plain", skew_transform = "sqrt")
sc <- ss$scores
ok("standard_scores: G group of 9 gives NA position percentile and z",
   all(is.na(sc$percentile_position[pos == "G"])) && all(is.na(sc$z_position[pos == "G"])))
ok("standard_scores: G players still get a league percentile",
   all(!is.na(sc$percentile_league[pos == "G"])))
ok("standard_scores: player below the sample minimum gets NA everywhere",
   is.na(sc$percentile_league[31]) && is.na(sc$z_league[31]) && is.na(sc$percentile_position[31]))
ok("standard_scores: counts are the members actually used",
   ss$peer_groups$league == 30L && ss$peer_groups$position$G == 0L &&
   ss$peer_groups$position$F == 10L && ss$peer_groups$position$C == 11L)
ok("standard_scores: F position percentile is the within-F mid-rank",
   sc$percentile_position[pos == "F"][1] == 5)
ok("standard_scores: z_type reported", ss$z_type$z_type == "plain")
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

# 5b. Each WNBA position group (G, F, C) with 10+ members ----------------------
ok("WNBA position groups are G, F, C", identical(SS_WNBA_POSITIONS, c("G", "F", "C")))
pos3 <- c(rep("G", 10), rep("F", 11), rep("C", 12))
x3 <- c(1:10, 101:111, 1001:1012)
ss3 <- standard_scores(x3, pos3, sample = rep(30, 33), sample_minimum = 10,
                       declared = "plain", skew_transform = "sqrt")
s3 <- ss3$scores
ok("position G (10): lowest 5.0, highest 95.0, top z (10 - 5.5) / sd(1:10) = 1.49",
   s3$percentile_position[1] == 5 && s3$percentile_position[10] == 95 &&
   s3$z_position[10] == round(4.5 / sd(1:10), 2) && ss3$peer_groups$position$G == 10L)
ok("position F (11): lowest 100 * 0.5 / 11 = 4.5, top z 5 / sd(1:11) = 1.51",
   s3$percentile_position[11] == round(50 / 11, 1) && s3$percentile_position[11] == 4.5 &&
   s3$z_position[21] == round(5 / sd(1:11), 2) && s3$z_position[21] == 1.51 &&
   ss3$peer_groups$position$F == 11L)
ok("position C (12): lowest 100 * 0.5 / 12 = 4.2, top z 5.5 / sd(1:12) = 1.53",
   s3$percentile_position[22] == 4.2 && s3$z_position[33] == round(5.5 / sd(1:12), 2) &&
   s3$z_position[33] == 1.53 && ss3$peer_groups$position$C == 12L)
ok("position groups are ranked within themselves, league across all 33",
   ss3$peer_groups$league == 33L && s3$percentile_league[33] == round(100 * 32.5 / 33, 1))
for (p in c("G", "F", "C")) {
  pos9 <- pos3; drop <- which(pos9 == p)[seq_len(sum(pos9 == p) - 9L)]
  pos9[drop] <- NA
  s9 <- standard_scores(x3, pos9, sample = rep(30, 33), sample_minimum = 10,
                        declared = "plain", skew_transform = "sqrt")
  ok(sprintf("position %s with 9 members gives NA for each of them; others unchanged", p),
     all(is.na(s9$scores$z_position[which(pos9 == p)])) &&
     all(is.na(s9$scores$percentile_position[which(pos9 == p)])) &&
     s9$peer_groups$position[[p]] == 0L &&
     all(!is.na(s9$scores$z_position[!is.na(pos9) & pos9 != p])))
}

# 5c. Traded players on season totals ------------------------------------------
tr <- data.frame(player_id = c("a", "b", "a", "c"), team = c("LVA", "NYL", "SEA", "MIN"),
                 position = c("G", "F", "G", "C"), games = c(10, 40, 25, 38),
                 fgm = c(30, 200, 80, 150), fga = c(70, 400, 160, 300),
                 stringsAsFactors = FALSE)
tt <- season_total_rows(tr, "player_id", c("games", "fgm", "fga"))
ok("traded: one row per player, season totals across teams",
   nrow(tt) == 3L && identical(tt$player_id, c("a", "b", "c")) &&
   tt$games[1] == 35 && tt$fgm[1] == 110 && tt$fga[1] == 230 && tt$n_teams[1] == 2L)
ok("traded: a rate recomputed from the summed parts, not averaged",
   near(tt$fgm[1] / tt$fga[1], 110 / 230) && !near(110 / 230, mean(c(30 / 70, 80 / 160))))
ok("traded: single-team players unchanged", tt$games[2] == 40 && tt$n_teams[2] == 1L)
ok("traded: missing column stops with an error",
   inherits(tryCatch(season_total_rows(tr, "player_id", "pts"), error = function(e) e), "error"))

# 6. Outlier ------------------------------------------------------------------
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

# 7. Reliability status -------------------------------------------------------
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

# 8. Minimums from study curves (hand-built list in the real shape) -----------
cur <- function(n, r) lapply(seq_along(n), function(i) list(n = n[i], n_players = 100, r = r[i]))
cx <- function(p5, p7) list(list(bar = 0.5, point = p5), list(bar = 0.6, point = NULL),
                            list(bar = 0.7, point = p7), list(bar = 0.8, point = NULL))
meth <- list(
  settings = list(grid_games = 1:5, grid_attempts = c(10, 20, 30), grid_minutes = c(25, 50),
                  rapm_thresholds_per_side_per_half = c(100, 200, 300)),
  stats = list(
    blk = list(label = "Blocks per game", unit = "games", unit_label = "games",
               split_half = cur(1:5, c(0.3, 0.55, 0.69, 0.70, 0.8)),
               crossings = list(split_half = cx(2, 4))),
    fg3_pct = list(label = "3-point %", unit = "fg3a", unit_label = "3-point attempts",
                   split_half = cur(c(10, 20, 30), c(0.1, 0.52, 0.48)),
                   crossings = list(split_half = cx(20, NULL)))),
  minimums = list(list(key = "drapm", label = "Defensive RAPM", unit = "possessions_per_side")),
  rapm = list(available = TRUE,
              thresholds = list(list(measure = "drapm", lo = 100, r = 0.3),
                                list(measure = "drapm", lo = 200, r = 0.42),
                                list(measure = "drapm", lo = 300, r = 0.41)),
              crossings = list(drapm = list(split_half = cx(NULL, NULL)))))
dm <- derive_reliability_minimums(meth)
b <- dm[dm$key == "blk", ]
ok("minimums: blk ranked = first grid n with r >= 0.7 (0.69 does not count)",
   b$ranked_minimum == 4 && b$early_read_minimum == 2 && b$unit == "games")
f3 <- dm[dm$key == "fg3_pct", ]
ok("minimums: curve that reaches 0.5 then dips keeps the first crossing; 0.7 never -> NA",
   f3$early_read_minimum == 20 && is.na(f3$ranked_minimum))
d <- dm[dm$key == "drapm", ]
ok("minimums: RAPM never reaching 0.5 gives NA for both",
   is.na(d$ranked_minimum) && is.na(d$early_read_minimum) && d$unit == "possessions_per_side")
ok("minimums: agree with the study's own crossing points", all(dm$matches_published))
bad <- meth; bad$stats$blk$split_half <- lapply(bad$stats$blk$split_half, function(p) { p$r <- NULL; p })
ok("minimums: a curve without r stops with an error",
   inherits(tryCatch(derive_reliability_minimums(bad), error = function(e) e), "error"))
bad2 <- meth; bad2$stats$blk$split_half <- cur(c(1, 2, 99), c(0.1, 0.2, 0.9))
ok("minimums: a curve off the settings grid stops with an error",
   inherits(tryCatch(derive_reliability_minimums(bad2), error = function(e) e), "error"))

# 9. standard_scores block ----------------------------------------------------
meta <- list(
  blk = standard_score_stat_meta("sqrt", FALSE, ss$peer_groups, "games", b,
                                 split_half_at_minimum = 0.70),
  fg3_pct = standard_score_stat_meta("logit", FALSE, ss$peer_groups, "fg3a", f3,
                                     split_half_at_minimum = 0.52),
  drapm = standard_score_stat_meta("plain", FALSE, list(league = 0L), "possessions_per_side", d),
  clutchPpp = standard_score_stat_meta("plain", FALSE, ss$peer_groups, "clutch scoring plays", NULL))
ok("meta: ranked / early_read / hidden / pending_335",
   meta$blk$status == "ranked" && meta$fg3_pct$status == "early_read" &&
   meta$drapm$status == "hidden" && meta$clutchPpp$status == "pending_335")
ok("meta: sample_minimum follows the status",
   meta$blk$sample_minimum == 4 && meta$fg3_pct$sample_minimum == 20 && is.na(meta$drapm$sample_minimum))
blk <- build_standard_scores_block("2026", meta)
ok("block: top-level fields per spec 3.6",
   identical(names(blk$standard_scores), c("convention_version", "season", "outlier_abs_z", "stats")) &&
   blk$standard_scores$convention_version == 1L && blk$standard_scores$outlier_abs_z == 2)
ok("block: each stat carries the seven spec fields",
   identical(names(blk$standard_scores$stats$blk),
             c("z_type", "lower_is_better", "peer_groups", "sample_unit",
               "sample_minimum", "split_half_agreement", "status")))
if (requireNamespace("jsonlite", quietly = TRUE)) {
  js <- jsonlite::fromJSON(jsonlite::toJSON(blk, auto_unbox = TRUE, na = "null", digits = NA),
                           simplifyVector = FALSE)
  ok("block JSON: position counts as an object, NA as null",
     js$standard_scores$stats$blk$peer_groups$position$F == 10 &&
     is.null(js$standard_scores$stats$clutchPpp$sample_minimum))
}
ok("block: unknown status is refused", inherits(tryCatch(
  build_standard_scores_block("2026", list(a = list(status = "maybe", z_type = "plain"))),
  error = function(e) e), "error"))
pj <- standard_score_stat_meta("sqrt", FALSE, ss$peer_groups, "games", basis = "projection")
ok("meta: projection basis is ranked with no split-half gate (owner decision 2026-12-09)",
   pj$status == "ranked" && is.na(pj$sample_minimum) && is.na(pj$split_half_agreement) &&
   identical(pj$basis, "projection"))
ok("meta: observed stats leave basis out (schema default observed)", is.null(meta$blk$basis))
ok("meta: unknown basis is refused", inherits(tryCatch(
  standard_score_stat_meta("sqrt", FALSE, list(league = 0L), "games", basis = "guess"),
  error = function(e) e), "error"))

# 10. The WNBA study file (tracked; WNBA_analytics#267) -----------------------
study_path <- file.path(REPO_ROOT, "docs", "research", "leader_reliability_study_results.json")
ok("study file is present", file.exists(study_path))
if (file.exists(study_path) && requireNamespace("jsonlite", quietly = TRUE)) {
  wj <- jsonlite::fromJSON(study_path, simplifyVector = FALSE)
  wm <- derive_reliability_minimums(wj)
  ok("study: 18 leader-study stats plus orapm, drapm, total_rapm",
     nrow(wm) == 21L && all(c("orapm", "drapm", "total_rapm") %in% wm$key) &&
     sum(wm$source == "leader_study") == 18L && sum(wm$source == "rapm") == 3L)
  ok("study: every derived minimum matches the study's own crossing point",
     all(wm$matches_published))
  ok("study: RAPM unit falls back to possessions_per_side (no minimums block)",
     all(wm$unit[wm$source == "rapm"] == "possessions_per_side"))
}

# Zero rows (e.g. a simulator run with no rotation players) must not error.
zero <- standard_scores(numeric(0), position = character(0), sample = numeric(0),
                        sample_minimum = 0, declared = "plain")
ok("zero rows: empty scores with all four columns",
   nrow(zero$scores) == 0L &&
     identical(names(zero$scores), c("percentile_league", "z_league", "percentile_position", "z_position")))
cat(sprintf("\n%d check(s), %d failure(s)\n", checks, failures))
if (failures > 0L) quit(status = 1L)
