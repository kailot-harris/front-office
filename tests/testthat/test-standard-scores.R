# tests/testthat/test-standard-scores.R - percentile and z-score convention
# ZS-1 (kailot-harris/front-office#385; spec front-office#344; port of the
# NBA_analytics#455 checks). Small hand-built inputs only; no cache, no
# network. The last block reads the committed study JSON, read only.
#
# Paths are taken from the repo root (MLB_PROJECT_DIR, set by helper-common.R,
# or two levels up); the working directory is not changed.

ss_root <- Sys.getenv("MLB_PROJECT_DIR")
if (!nzchar(ss_root) || !file.exists(file.path(ss_root, "R", "standard_scores.R"))) {
  ss_root <- if (file.exists(file.path("R", "standard_scores.R"))) "." else file.path("..", "..")
}
source(file.path(ss_root, "R", "standard_scores.R"))

near <- function(a, b, tol = 1e-9) isTRUE(all.equal(a, b, tolerance = tol))

# 1. Mid-rank percentile ------------------------------------------------------
test_that("percentile: mid-rank with ties, never 0 or 100, 1 dp", {
  p <- percentile_midrank(c(1, 2, 2, 3))
  expect_identical(p, c(12.5, 50, 50, 87.5))
  expect_equal(p[2], p[3])                        # tied values share one value
  p10 <- percentile_midrank(1:10)
  expect_equal(p10[1], 5)
  expect_equal(p10[10], 95)
  expect_true(all(p10 > 0 & p10 < 100))
  expect_equal(percentile_midrank(7), 50)         # a lone member
  expect_true(all(percentile_midrank(rep(3, 5)) == 50))
  expect_true(all(diff(percentile_midrank(c(-3, -1, 0, 4))) > 0))  # follows raw value
  expect_identical(percentile_midrank(c(1, NA, 3), c(1, NA, 3)), c(25, NA, 75))
  expect_equal(percentile_midrank(1, c(1, 2, 3)), 16.7)            # 100/6 -> 16.7
  expect_true(near(percentile_midrank(1, c(1, 2, 3), digits = NULL), 100 / 6))
})

# 2. Transforms ---------------------------------------------------------------
test_that("empirical logit is finite and symmetric at 0% and 100%", {
  lo <- z_transform(0, "logit", attempts = 10)
  hi <- z_transform(1, "logit", attempts = 10)
  expect_true(near(lo, log(0.5 / 10.5)))
  expect_true(near(hi, log(10.5 / 0.5)))
  expect_true(is.finite(hi) && near(hi, -lo))
  expect_true(near(z_transform(0.5, "logit", attempts = 40), 0))
  expect_error(z_transform(45, "logit", attempts = 10))   # percent scale refused
  expect_error(z_transform(0.4, "logit"))                 # attempts required
})

test_that("log, sqrt and normal_score transforms", {
  expect_identical(is.na(z_transform(c(exp(1), 0, -1), "log")), c(FALSE, TRUE, TRUE))
  expect_true(near(z_transform(exp(1), "log"), 1))
  expect_true(is.na(z_transform(-4, "sqrt")))
  expect_equal(z_transform(9, "sqrt"), 3)
  expect_true(near(z_transform(c(1, 2, 3), "normal_score"), qnorm(c(1, 3, 5) / 6)))
})

# 3. Skewness and the z_type actually used -----------------------------------
test_that("skewness switch and sqrt -> normal_score fallback", {
  expect_true(near(sample_skewness(1:11), 0))
  x_skew <- c(rep(1, 10), 50)
  expect_gt(sample_skewness(x_skew), 1)
  d <- c(1, 2, 10) - mean(c(1, 2, 10)); g1 <- mean(d^3) / mean(d^2)^1.5
  expect_true(near(sample_skewness(c(1, 2, 10)), g1 * sqrt(3 * 2) / 1))
  rz <- resolve_z_type(x_skew, "plain", "sqrt")
  expect_true(rz$z_type == "sqrt" && rz$declared == "plain" && rz$switched)
  rz2 <- resolve_z_type(1:11, "plain", "sqrt")
  expect_true(rz2$z_type == "plain" && !rz2$switched)
  expect_error(resolve_z_type(x_skew, "plain"))
  rz3 <- resolve_z_type(c(-1, 1:12), "sqrt")
  expect_true(rz3$z_type == "normal_score" && rz3$switched)
  expect_equal(resolve_z_type(0:12, "sqrt")$z_type, "sqrt")
})

# 4. One peer group -----------------------------------------------------------
test_that("plain z is (x - mean) / sample sd, rounded to 2 dp", {
  g <- group_scores(1:10, rep(TRUE, 10), "plain")
  expect_equal(g$z[10], round(4.5 / sd(1:10), 2))
  expect_equal(g$z[10], 1.49)
  expect_equal(g$n, 10L)
  expect_true(near(mean(g$z), 0))
})

test_that("log leaves zero and missing values out of the peer group", {
  gl <- group_scores(c(0, NA, 2^(1:10)), rep(TRUE, 12), "log")
  expect_true(is.na(gl$z[1]) && is.na(gl$percentile[1]) && is.na(gl$z[2]))
  expect_equal(gl$n, 10L)
  expect_equal(gl$percentile[3], 5)
})

test_that("a group of 9 gives NA for every member", {
  g9 <- group_scores(1:9, rep(TRUE, 9), "plain")
  expect_true(all(is.na(g9$z)) && all(is.na(g9$percentile)))
  expect_equal(g9$n, 0L)
})

test_that("logit group: 0% and 100% members get finite z of opposite sign", {
  glg <- group_scores(c(0, 1, rep(0.5, 8)), rep(TRUE, 10), "logit", attempts = rep(20, 10))
  expect_true(is.finite(glg$z[1]) && is.finite(glg$z[2]))
  expect_lt(glg$z[1], 0)
  expect_gt(glg$z[2], 0)
})

# 5. League and MLB position groups for one stat ------------------------------
test_that("batter groups IF / OF / C_DH: each scored within itself", {
  pos <- c(rep("IF", 12), rep("OF", 10), rep("C_DH", 9))
  x <- c(1:12, 101:110, 201:209)
  smp <- rep(300, length(x)); smp[12] <- 40     # one IF below the minimum
  ss <- standard_scores(x, pos, sample = smp, sample_minimum = 100,
                        declared = "plain", skew_transform = "sqrt")
  sc <- ss$scores
  expect_identical(names(ss$peer_groups$position), c("IF", "OF", "C_DH"))
  expect_equal(ss$peer_groups$league, 30L)
  expect_equal(ss$peer_groups$position$IF, 11L)
  expect_equal(ss$peer_groups$position$OF, 10L)
  expect_equal(ss$peer_groups$position$C_DH, 0L)  # 9 members -> NA
  # IF: lowest of 11 qualified is 100 * 0.5 / 11 = 4.5; OF lowest of 10 is 5
  expect_equal(sc$percentile_position[1], round(100 * 0.5 / 11, 1))
  expect_equal(sc$percentile_position[13], 5)
  expect_equal(sc$percentile_position[22], 95)
  expect_true(all(is.na(sc$percentile_position[pos == "C_DH"])))
  expect_true(all(is.na(sc$z_position[pos == "C_DH"])))
  expect_true(all(!is.na(sc$percentile_league[pos == "C_DH"])))  # still in league
  expect_true(is.na(sc$percentile_league[12]) && is.na(sc$z_league[12]) &&
              is.na(sc$percentile_position[12]))
  # OF z within OF: (110 - 105.5) / sd(1:10)
  expect_equal(sc$z_position[22], round(4.5 / sd(1:10), 2))
})

test_that("pitcher groups SP / RP: each scored within itself", {
  pos <- c(rep("SP", 10), rep("RP", 15))
  x <- c(seq(3, 4.8, by = 0.2), seq(2, 4.8, by = 0.2))
  ss <- standard_scores(x, pos, sample = rep(500, 25), sample_minimum = 250,
                        declared = "plain", skew_transform = "sqrt")
  expect_identical(names(ss$peer_groups$position), c("SP", "RP"))
  expect_equal(ss$peer_groups$position$SP, 10L)
  expect_equal(ss$peer_groups$position$RP, 15L)
  expect_equal(ss$scores$percentile_position[1], 5)              # lowest SP of 10
  expect_equal(ss$scores$percentile_position[11], round(100 * 0.5 / 15, 1))
  # Relievers-only stat (saves): positions = "RP"
  rp <- standard_scores(x, pos, sample = rep(30, 25), sample_minimum = 15,
                        declared = "sqrt", positions = "RP")
  expect_identical(names(rp$peer_groups$position), "RP")
  expect_true(all(is.na(rp$scores$percentile_position[pos == "SP"])))
})

test_that("position set: batter and pitcher groups are not mixed", {
  expect_identical(mlb_position_set(c("IF", NA, "OF")), SS_MLB_BATTER_POSITIONS)
  expect_identical(mlb_position_set(c("RP", "SP")), SS_MLB_PITCHER_POSITIONS)
  expect_error(mlb_position_set(c("IF", "SP")))
  expect_error(mlb_position_set(c("G")))
})

test_that("NA minimum qualifies nobody; skewed plain stat moves to sqrt", {
  pos <- rep(c("IF", "OF"), each = 11)
  x <- c(1:11, 1:11)
  ss_na <- standard_scores(x, pos, sample = rep(300, 22), sample_minimum = NA,
                           declared = "plain", skew_transform = "sqrt")
  expect_true(all(is.na(ss_na$scores$percentile_league)))
  expect_equal(ss_na$peer_groups$league, 0L)
  xs <- c(rep(1, 20), 60, 70)
  ss_sk <- standard_scores(xs, NULL, sample = rep(20, 22), sample_minimum = 10,
                           declared = "plain", skew_transform = "sqrt")
  expect_equal(ss_sk$z_type$z_type, "sqrt")
  expect_equal(ss_sk$scores$z_league[22],
               round((sqrt(70) - mean(sqrt(xs))) / sd(sqrt(xs)), 2))
  expect_false("z_position" %in% names(ss_sk$scores))   # teams: league only
  expect_null(ss_sk$peer_groups$position)
})

test_that("zero rows do not error", {
  zero <- standard_scores(numeric(0), position = character(0), sample = numeric(0),
                          sample_minimum = 0, declared = "plain")
  expect_equal(nrow(zero$scores), 0L)
  expect_identical(names(zero$scores),
                   c("percentile_league", "z_league", "percentile_position", "z_position"))
})

# 6. Traded players -----------------------------------------------------------
test_that("traded players are ranked on season totals across teams", {
  rows <- data.frame(player_id = c(1, 2, 2, 3), team = c("NYY", "SEA", "BOS", "LAD"),
                     position = c("IF", "OF", "OF", "C_DH"),
                     pa = c(500, 200, 300, 450), h = c(150, 40, 110, 100),
                     ab = c(450, 180, 270, 400), stringsAsFactors = FALSE)
  tot <- season_total_rows(rows, "player_id", c("pa", "h", "ab"))
  expect_equal(nrow(tot), 3L)
  expect_equal(tot$pa[tot$player_id == 2], 500)
  expect_equal(tot$h[tot$player_id == 2], 150)
  expect_equal(tot$n_team_rows, c(1L, 2L, 1L))
  # season AVG from summed components, not the mean of the two team AVGs
  avg <- tot$h / tot$ab
  expect_equal(avg[2], 150 / 450)
  expect_false(near(avg[2], mean(c(40 / 180, 110 / 270))))
  back <- scores_to_team_rows(data.frame(v = c(10, 20, 30)), tot$player_id, rows$player_id)
  expect_equal(back$v, c(10, 20, 20, 30))
  expect_error(season_total_rows(rows, "player_id", "bf"))
})

# 7. Outlier ------------------------------------------------------------------
test_that("outlier on the 2 dp z: 1.995 counts, 1.994 does not", {
  o <- standard_outlier(c(1.995, 1.994, -2, 2.00, NA, -1.9949))
  expect_true(o$is_outlier[1]); expect_equal(o$direction[1], "up")
  expect_false(o$is_outlier[2]); expect_true(is.na(o$direction[2]))
  expect_true(o$is_outlier[3]); expect_equal(o$direction[3], "down")
  expect_true(o$is_outlier[4])
  expect_false(o$is_outlier[5]); expect_true(is.na(o$direction[5]))
  expect_false(o$is_outlier[6])
  sc2 <- data.frame(z_league = c(2.1, 0), z_position = c(0, -2.3))
  expect_identical(outlier_z_for_level(sc2, "player"), c(0, -2.3))
  expect_identical(outlier_z_for_level(sc2, "team"), c(2.1, 0))
})

# 8. Reliability status -------------------------------------------------------
test_that("ranked / early_read / hidden, and NA unless ranked", {
  st <- reliability_status(c(20, 30, 60, 70, 400, NA), ranked_minimum = 70,
                           early_read_minimum = 30)
  expect_identical(st, c("hidden", "early_read", "early_read", "ranked", "ranked", "hidden"))
  expect_identical(reliability_status(c(10, 500), NA, 100), c("hidden", "early_read"))
  expect_identical(reliability_status(c(10, 5000), NA, NA), c("hidden", "hidden"))
  scr <- data.frame(percentile_league = c(10, 50, 90), z_league = c(-1, 0, 1),
                    percentile_position = c(10, 50, 90), z_position = c(-1, 0, 1))
  ar <- apply_reliability(scr, c("hidden", "early_read", "ranked"))
  expect_true(all(is.na(unlist(ar[1:2, ]))))
  expect_identical(unlist(ar[3, ], use.names = FALSE), c(90, 1, 90, 1))
})

# 9. Minimums from study curves (hand-built list in the MLB study's shape) ----
cur <- function(n, r) lapply(seq_along(n), function(i) list(n = n[i], n_players = 100, r = r[i]))
cx <- function(p5, p7) list(list(bar = 0.5, point = p5), list(bar = 0.6, point = NULL),
                            list(bar = 0.7, point = p7), list(bar = 0.8, point = NULL))
study <- list(
  settings = list(grid_pa = c(10, 20, 30), grid_bf = c(10, 20, 30, 40),
                  grid_appearances = 1:5),
  stats = list(
    k_pct = list(label = "Strikeout rate (K%)", group = "batting", unit = "pa",
                 unit_label = "plate appearances",
                 split_half = cur(c(10, 20, 30), c(0.55, 0.69, 0.70)),
                 crossings = list(split_half = cx(10, 30))),
    era = list(label = "ERA", group = "pitching", unit = "bf", unit_label = "batters faced",
               split_half = cur(c(10, 20, 30, 40), c(0.1, 0.52, 0.48, 0.6)),
               crossings = list(split_half = cx(20, NULL))),
    sv_rel = list(label = "Saves per relief appearance", group = "pitching_volume",
                  unit = "app", unit_label = "relief appearances",
                  split_half = cur(1:5, c(0.1, 0.2, 0.3, 0.4, 0.45)),
                  crossings = list(split_half = cx(NULL, NULL)))))

test_that("minimums: first grid n reaching 0.7 / 0.5; NA when never reached", {
  dm <- derive_reliability_minimums(study)
  k <- dm[dm$key == "k_pct", ]
  expect_equal(k$ranked_minimum, 30)        # 0.69 does not count
  expect_equal(k$early_read_minimum, 10)
  expect_equal(k$unit, "pa")
  e <- dm[dm$key == "era", ]
  expect_equal(e$early_read_minimum, 20)    # first crossing kept after a dip
  expect_true(is.na(e$ranked_minimum))
  s <- dm[dm$key == "sv_rel", ]
  expect_true(is.na(s$ranked_minimum) && is.na(s$early_read_minimum))
  expect_true(all(dm$matches_published))
  bad <- study; bad$stats$k_pct$split_half <- lapply(bad$stats$k_pct$split_half,
                                                     function(p) { p$r <- NULL; p })
  expect_error(derive_reliability_minimums(bad))
  bad2 <- study; bad2$stats$k_pct$split_half <- cur(c(10, 20, 99), c(0.1, 0.2, 0.9))
  expect_error(derive_reliability_minimums(bad2))
})

test_that("Players-hub rows: study minimums, never, or pending_335", {
  dm <- derive_reliability_minimums(study)
  hub <- data.frame(inventory_id = c("A", "B", "C", "D"),
                    stat = c("k_pct", "era", "saves", "proj_woba"),
                    study_key = c("k_pct", "era", "sv_rel", NA), stringsAsFactors = FALSE)
  ph <- players_hub_minimums(dm, hub)
  expect_identical(ph$ranked, c("30", "never", "never", "pending_335"))
  expect_identical(ph$early_read, c("10", "20", "never", "pending_335"))
  expect_identical(ph$status, c("ranked", "early_read", "hidden", "pending_335"))
  hub$study_key[1] <- "nope"
  expect_error(players_hub_minimums(dm, hub))
  # The real inventory table: every row has a z_type and unit; projections and
  # stats without a curve map to no study key; no stat1_* names (decision 20).
  expect_true(all(SS_MLB_PLAYERS_HUB$z_type %in% SS_Z_TYPES))
  expect_true(all(nzchar(SS_MLB_PLAYERS_HUB$unit)))
  expect_true(all(is.na(SS_MLB_PLAYERS_HUB$study_key[SS_MLB_PLAYERS_HUB$basis == "projection"])))
  expect_false(any(grepl("stat[0-9]|count[0-9]", SS_MLB_PLAYERS_HUB$stat)))
})

# 10. standard_scores block ---------------------------------------------------
test_that("standard_scores block per spec 3.6", {
  dm <- derive_reliability_minimums(study)
  pg <- list(league = 30L, position = list(IF = 11L, OF = 10L, C_DH = 0L))
  meta <- list(
    k_pct = standard_score_stat_meta("logit", TRUE, pg, "pa", dm[dm$key == "k_pct", ],
                                     split_half_at_minimum = 0.70),
    era = standard_score_stat_meta("normal_score", TRUE, pg, "bf", dm[dm$key == "era", ],
                                   split_half_at_minimum = 0.52),
    saves = standard_score_stat_meta("sqrt", FALSE, list(league = 0L), "relief_app",
                                     dm[dm$key == "sv_rel", ]),
    proj_woba = standard_score_stat_meta("plain", FALSE, pg, "pa", NULL))
  expect_identical(vapply(meta, `[[`, "", "status"),
                   c(k_pct = "ranked", era = "early_read", saves = "hidden",
                     proj_woba = "pending_335"))
  expect_equal(meta$k_pct$sample_minimum, 30)
  expect_equal(meta$era$sample_minimum, 20)
  expect_true(is.na(meta$saves$sample_minimum))
  blk <- build_standard_scores_block("2026", meta)
  expect_identical(names(blk$standard_scores),
                   c("convention_version", "season", "outlier_abs_z", "stats"))
  expect_equal(blk$standard_scores$convention_version, 1L)
  expect_equal(blk$standard_scores$outlier_abs_z, 2)
  expect_identical(names(blk$standard_scores$stats$k_pct),
                   c("z_type", "lower_is_better", "peer_groups", "sample_unit",
                     "sample_minimum", "split_half_agreement", "status"))
  js <- jsonlite::fromJSON(jsonlite::toJSON(blk, auto_unbox = TRUE, na = "null", digits = NA),
                           simplifyVector = FALSE)
  expect_equal(js$standard_scores$stats$k_pct$peer_groups$position$OF, 10)
  expect_null(js$standard_scores$stats$proj_woba$sample_minimum)
  expect_error(build_standard_scores_block("2026",
    list(a = list(status = "maybe", z_type = "plain"))))
})

# 11. The committed study JSON (read only) -------------------------------------
test_that("the MLB study JSON gives minimums that match its own crossings", {
  path <- file.path(ss_root, "docs", "research", "leader_reliability_study_results.json")
  skip_if_not(file.exists(path))
  st <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  dm <- derive_reliability_minimums(st)
  expect_equal(nrow(dm), length(st$stats))
  expect_true(all(dm$matches_published))
  ph <- players_hub_minimums(dm)
  expect_equal(nrow(ph), nrow(SS_MLB_PLAYERS_HUB))
  expect_true(all(!is.na(match(na.omit(SS_MLB_PLAYERS_HUB$study_key), dm$key))))
})
