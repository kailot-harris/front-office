# ==============================================================================
# tests/test_home_components.R - R/home_components.R (NBA_analytics#568)
#
# Synthetic inputs only; no network, no cache. Checks the event rules on
# hand-made plays, the per-game counts, that both sets of margin parts add up
# exactly, the bootstrap shape and centring, and the trend/step fit on series
# with a known shape.
#
# Usage: Rscript tests/test_home_components.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "R", "home_components.R"))

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (!isTRUE(cond)) { failures <<- failures + 1L; cat("FAIL:", label, "\n") }
}

# ---- event rules -----------------------------------------------------------------
pl <- data.frame(
  type = c("Jump Shot", "Jump Shot", "Jump Shot", "Layup Shot", "Free Throw - 1 of 2", "Free Throw - 2 of 2",
           "Bad Pass\nTurnover", "Traveling", "No Turnover", "Offensive Rebound", "Offensive Rebound",
           "Personal Foul", "Technical Foul", "Offensive Foul Turnover", "Offensive Charge", "No Foul", "Shooting Foul"),
  text = c("A makes 26-foot three point jumper", "A misses 25-foot three point jumper", "A misses 23-foot jumper",
           "A makes layup", "A makes free throw 1 of 2", "A misses free throw 2 of 2", "", "", "", "A offensive rebound",
           "team rebound", "", "", "", "", "", ""),
  shooting = c(TRUE, TRUE, TRUE, TRUE, TRUE, TRUE, rep(FALSE, 11)),
  scoring = c(TRUE, FALSE, FALSE, TRUE, TRUE, FALSE, rep(FALSE, 11)),
  sv = c(3, 0, 0, 2, 1, 0, rep(0, 11)),
  dist = c(26, 25, 23, 1, NA, NA, rep(NA, 11)),
  ath = c(1, 1, 1, 1, 1, 1, 1, 1, 1, 1, NA, 1, 1, 1, 1, 1, 1), stringsAsFactors = FALSE)
f <- hc_classify(pl$type, pl$text, pl$shooting, pl$scoring, pl$sv, pl$dist, pl$ath)
ok("three attempts: made by value, missed by text or distance", identical(which(f$fg3a), 1:3))
ok("three made only by score value", identical(which(f$fg3m), 1L))
ok("two attempt and make", identical(which(f$fg2a), 4L) && identical(which(f$fg2m), 4L))
ok("free throws", identical(which(f$fta), 5:6) && identical(which(f$ftm), 5L))
ok("turnovers: Turnover types and Traveling, not No Turnover", identical(which(f$tov), c(7L, 8L, 14L)))
ok("offensive rebounds: player only", identical(which(f$orb), 10L))
ok("personal fouls: no technical, no turnover row, no 'No Foul'", identical(which(f$pf), c(12L, 15L, 17L)))

fp <- hc_classify(pl$type, pl$text, pl$shooting, pl$scoring, pl$sv, pl$dist, pl$ath,
                  points_attempted = c(3, 3, 2, 2, 1, 1, rep(NA, 11)))
ok("points_attempted decides missed threes where present", identical(which(fp$fg3a), 1:2) && identical(which(fp$fg2a), 3:4))

# ---- game counts -------------------------------------------------------------------
d <- data.frame(game_id = c(rep("g1", 6), rep("g2", 3)), period_number = c(1, 1, 2, 4, 5, 1, 1, 1, 3),
                side = c("home", "away", "home", "away", "home", NA, "away", "away", "home"),
                type_text = c("Jump Shot", "Jump Shot", "Free Throw - 1 of 1", "Lost Ball Turnover", "Jump Shot",
                              "End Period", "Offensive Rebound", "Layup Shot", "Personal Foul"),
                text = c("x makes 24-foot three point jumper", "y misses 10-foot jumper", "", "", "x makes jumper", "", "r", "", ""),
                shooting_play = c(TRUE, TRUE, TRUE, FALSE, TRUE, FALSE, FALSE, TRUE, FALSE),
                scoring_play = c(TRUE, FALSE, TRUE, FALSE, TRUE, FALSE, FALSE, TRUE, FALSE),
                score_value = c(3, 0, 1, 0, 2, 0, 0, 2, 0), shot_distance = c(24, 10, NA, NA, 15, NA, NA, 1, NA),
                athlete_id_1 = c(1, 2, 1, 2, 1, NA, 3, 3, 4), stringsAsFactors = FALSE)
gc <- hc_game_counts(d)
ok("one row per game", identical(gc$game_id, c("g1", "g2")))
ok("overtime left out", gc$home_fg2a[1] == 0 && gc$home_fg3m[1] == 1 && gc$home_ftm[1] == 1)
ok("away counts", gc$away_fg2a[1] == 1 && gc$away_tov[1] == 1 && gc$away_orb[2] == 1 && gc$away_fg2m[2] == 1)
ok("home foul in game 2", gc$home_pf[2] == 1 && gc$away_pf[2] == 0)
ok("full game includes overtime", hc_game_counts(d, Inf)$home_fg2a[1] == 1)
ok("missing column stops", inherits(try(hc_game_counts(d[, -2]), silent = TRUE), "try-error"))

# ---- parts add up ------------------------------------------------------------------
mk <- function(pts, poss, fg3a, fg3m, fg2a, fg2m, fta, ftm, tov, orb, pf)
  c(pts = pts, poss = poss, fg3a = fg3a, fg3m = fg3m, fg2a = fg2a, fg2m = fg2m, fta = fta, ftm = ftm, tov = tov, orb = orb, pf = pf)
h <- mk(112, 100, 35, 13, 52, 27, 24, 19, 13, 11, 19)
a <- mk(108, 99.5, 36, 12.5, 51, 26, 21.5, 16.5, 13.8, 10.4, 20.2)
cp <- hc_components(h, a)
sc <- c("three_attempts", "three_accuracy", "two_attempts", "two_accuracy", "ft_attempts", "ft_accuracy", "scoring_residual")
po <- c("pace", "turnovers", "offensive_rebounds", "shot_making", "possession_residual")
ok("margin", abs(cp[["margin"]] - 4) < 1e-12)
ok("scoring parts add up", abs(sum(cp[sc]) - cp[["margin"]]) < 1e-9)
ok("possession parts add up", abs(sum(cp[po]) - cp[["margin"]]) < 1e-9)
ok("scoring residual = points not from counted shots",
   abs(cp[["scoring_residual"]] - (4 - ((3 * 13 + 2 * 27 + 19) - (3 * 12.5 + 2 * 26 + 16.5)))) < 1e-12)
ok("fewer home turnovers is a positive part", cp[["turnovers"]] > 0)
ok("fouls difference", abs(cp[["fouls_diff"]] + 1.2) < 1e-12)
same <- hc_components(h, h)
ok("identical sides give zero parts", all(abs(same[c("margin", sc, po)]) < 1e-12))

# ---- bootstrap ----------------------------------------------------------------------
set.seed(568)
n <- 400
ks <- c("pts", "poss", HC_COUNTS)
G <- data.frame(game_id = sprintf("g%03d", 1:n), game_date = rep(1:100, each = 4))
for (k in ks) { G[[paste0("home_", k)]] <- rpois(n, h[[k]]); G[[paste0("away_", k)]] <- rpois(n, a[[k]]) }
B <- hc_boot(G, G$game_id, 300)
P <- hc_point(G)
ok("bootstrap shape", nrow(B) == 300 && identical(colnames(B), names(P)))
ok("bootstrap centred on the point estimate", abs(mean(B[, "margin"]) - P[["margin"]]) < 0.3)
ok("parts add up in every resample", max(abs(rowSums(B[, po]) - B[, "margin"])) < 1e-9)
Bd <- hc_boot(G, G$game_date, 300)
ok("date bootstrap runs", nrow(Bd) == 300 && all(is.finite(Bd[, "margin"])))

# home-and-road team block: team strength cancels, full draw gives the point estimate
Gt <- data.frame(game_id = sprintf("t%02d", 1:12), home = rep(c("A", "B", "C"), 4),
                 away = c("B", "C", "A", "C", "A", "B", "B", "C", "A", "C", "A", "B"))
for (k in ks) { Gt[[paste0("home_", k)]] <- 10; Gt[[paste0("away_", k)]] <- 10 }
str_ <- c(A = 6, B = 0, C = -6)                       # team strength in points, no home advantage
Gt$home_pts <- 100 + str_[Gt$home]; Gt$away_pts <- 100 + str_[Gt$away]
set.seed(1)
Bp <- hc_boot_pair(Gt, Gt$home, Gt$away, 400)
Bh <- hc_boot(Gt, Gt$home, 400)
ok("pair block: no home advantage and strength cancels -> margin 0 in every draw", max(abs(Bp[, "margin"])) < 1e-9)
ok("home-only block lets strength in", sd(Bh[, "margin"]) > 1)
ok("pair block counts each game twice when every block is drawn once", {
  ksx <- c("pts", "poss", HC_COUNTS); X <- cbind(as.matrix(Gt[, c(paste0("home_", ksx), paste0("away_", ksx))]), games = 1)
  tot <- rowsum(X, Gt$home) + rowsum(X, Gt$away)[rownames(rowsum(X, Gt$home)), ]
  sum(tot[, "games"]) == 2 * nrow(Gt) })

# render rounding does not depend on the C library: halves round away from zero
local({
  ex <- parse(file.path(REPO_ROOT, "tools", "home_components_render.R"))
  e <- new.env()
  for (x in ex) if (is.call(x) && identical(x[[1]], as.name("<-")) && identical(x[[2]], as.name("num"))) eval(x, e)
  ok("render: -0.0505 at 3 decimals is -0.051", identical(e$num(-0.0505, 3), "-0.051"))
  ok("render: 0.0505 at 3 decimals is 0.051", identical(e$num(0.0505, 3), "0.051"))
  ok("render: 2.675 at 2 decimals is 2.68", identical(e$num(2.675, 2), "2.68"))
})

# render check: the committed write-up and PR body equal a fresh render of the JSON
rd <- file.path(REPO_ROOT, "tools", "home_components_render.R")
if (file.exists(file.path(REPO_ROOT, "docs", "research", "home_components_study_results.json"))) {
  owd <- setwd(REPO_ROOT)
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c(shQuote(rd), "--check"), stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status"); st <- if (is.null(st)) 0L else st
  setwd(owd)
  ok("rendered write-up and PR body match the results JSON", st == 0)
  if (st != 0) cat("  render --check said (exit ", st, "):\n", paste0("    ", out, collapse = "\n"), "\n", sep = "")
}

# ---- trend against step -----------------------------------------------------------
x <- c(2007:2012, 2014, 2018, 2019, 2021:2026)
se <- rep(0.3, length(x))
lin_y <- 4 - 0.15 * (x - 2007)
t1 <- hc_trend_step(x, lin_y, se)
ok("exact line: slope recovered", abs(t1$slope_per_season + 0.15) < 1e-9)
ok("exact line: linear has the lower out-of-sample error", t1$loo_mean_sq[["linear"]] < t1$loo_mean_sq[["step"]])
step_y <- ifelse(x >= 2021, 1.5, 3.5)
t2 <- hc_trend_step(x, step_y, se)
ok("exact step: cut and size recovered", t2$step_cut == 2021 && abs(t2$step_size + 2) < 1e-9)
ok("exact step: step has the lower out-of-sample error", t2$loo_mean_sq[["step"]] < t2$loo_mean_sq[["linear"]])
ok("cut keeps three seasons a side", {
  t3 <- hc_trend_step(x, c(rep(0, 13), 5, 5), se); sum(x >= t3$step_cut) >= 3 })

# ---- verdict words -------------------------------------------------------------------
v <- hc_verdict(list(game = c(-1.6, -0.3), date = c(-1.5, -0.4), team = c(-2.0, -0.1)))
ok("all below zero: shrank", v$words == "shrank" && abs(v$detectable - 0.95) < 1e-12)
ok("all above zero: grew", hc_verdict(list(a = c(0.1, 0.5), b = c(0.2, 0.4)))$words == "grew")
ok("mixed: checks disagree", hc_verdict(list(a = c(-1, -0.1), b = c(-1, 0.2)))$words == "cannot be told apart (checks disagree)")
ok("all contain zero", hc_verdict(list(a = c(-1, 0.1), b = c(-0.5, 0.3)))$words == "cannot be told apart")
ok("an end that rounds to 0 touches zero", hc_verdict(list(a = c(-1, -0.004)))$words == "cannot be told apart")
ok("trend fit without leave-one-out", is.null(hc_trend_step(x, lin_y, se, loo = FALSE)$loo))

cat(sprintf("%d checks, %d failures\n", checks, failures))
if (failures > 0) quit(status = 1)
