# Usage: Rscript tests/test_arena_shot_location.R  (offline, synthetic games only)
f <- sub("^--file=", "", commandArgs(FALSE)[grepl("^--file=", commandArgs(FALSE))])
if (length(f) == 1L) setwd(file.path(dirname(normalizePath(f)), ".."))
passes <- 0L; failures <- 0L
ok <- function(label, cond) if (isTRUE(cond)) { passes <<- passes + 1L; cat("  PASS ", label, "\n") } else { failures <<- failures + 1L; cat("  FAIL ", label, "\n") }
source("R/defensive_onoff.R"); source("R/team_shot_defence.R"); source("R/arena_shot_location.R")

cat("[1] Constants and zones\n")
ok("constants match the rules", identical(c(ASL_RIM_FT, ASL_LANE_SPLIT_FT, ASL_LANE_HALF_FT, ASL_LANE_TOP_FT, ASL_CORNER_X_FT, ASL_CORNER_Y_FT, ASL_ARC_FT, ASL_DEEP_FT, ASL_FAR_FT, ASL_TOP_DEG, ASL_DUNK_FT),
   c(4, 9, 8, 14.25, 22, 9.25, 23.75, 27, 40, 25, 2)))
ok("zones by hand", identical(asl_zone(c(0, 0, 0, 12, 22.5, 0, 0, 0, 0, NA), c(1, 6, 12, 5, 3, 25, 28, 45, 4, 1)),
   c("rim", "short_lane", "long_lane", "mid", "corner3", "near3", "deep3", "far", "rim", NA)))
g <- expand.grid(x = 0:50, y = -5:45); xy <- espn_raw_to_legacy(g$x, g$y); z <- asl_zone(xy$x / 10, xy$y / 10); r <- classify_shot_zone(xy$x, xy$y, 2)
ok("rim equals the site's rim on every whole-foot cell", identical(z == "rim", r == "rim"))
ok("lane equals the site's paint on every whole-foot cell", identical(z %in% c("short_lane", "long_lane"), r == "paint"))
ok("clock forms agree", identical(asl_clock(c("11:40", "35.2", "PT11M40.00S", "PT00M35.20S")), c(700, 35, 700, 35)))

ok("only the stand-in location is a placeholder", identical(asl_placeholder(c(25, 25, 24, NA, 25), c(-8, 1, -8, -8, NA)), c(TRUE, FALSE, FALSE, FALSE, FALSE)))

cat("[2] Fit recovers planted shifts\n")
set.seed(627); rec <- as.numeric(scale(rnorm(30), scale = FALSE)) * 3; beh <- as.numeric(scale(rnorm(30), scale = FALSE)) * 3
run <- function(rec, beh, n = 6) { f <- lapply(seq_len(n), function(s) asl_fit(asl_team_games(asl_synthetic(s, rec, beh, seed = s)), meas = ASL_ZONES))
  list(U = do.call(rbind, lapply(f, `[[`, "U")), V = do.call(rbind, lapply(f, `[[`, "V")), season = rep(seq_len(n), each = 30), fit = f) }
sd_of <- function(a) asl_shared_sd(a$U[, "rim"], a$V[, "rim"], a$season); true_sd <- sqrt(sum(rec^2) / 29)
a <- run(rec, rep(0, 30)); b <- run(rep(0, 30), rep(0, 30)); h <- run(rep(0, 30), beh)
cat(sprintf("  planted shared SD %.2f: got %.2f; no shift: %.2f; home behaviour only (SD %.2f): %.2f\n", true_sd, sd_of(a), sd_of(b), sqrt(sum(beh^2) / 29), sd_of(h)))
ok("planted recording shift: shared SD within 15%", abs(sd_of(a) / true_sd - 1) < 0.15)
ok("no shift: shared SD under 0.7 points", abs(sd_of(b)) < 0.7)
ok("home behaviour alone: shared SD under 1.0 point", abs(sd_of(h)) < 1.0)
ok("home behaviour shows in U minus V", cor(rowMeans(sapply(h$fit, function(f) (f$U - f$V)[, "rim"])), beh) > 0.9)
ok("U and V sum to zero", max(abs(c(colSums(a$fit[[1]]$U), colSums(a$fit[[1]]$V)))) < 1e-8)
ok("trade slopes sum to -1", abs(sum(sapply(setdiff(ASL_ZONES, "rim"), function(z) asl_trade(a$U, a$V, "rim", z))) + 1) < 1e-8)
x1 <- asl_team_games(asl_synthetic(1, rec, seed = 1)); one <- asl_fit(x1, "rim"); w <- x1$den[, "rim"]; d <- transform(x1$tg, y = x1$num[, "rim"] / w, w = w)
C <- options(contrasts = c("contr.sum", "contr.poly")); d$h <- d$is_home - 0.5
l <- lm(y ~ h + factor(off) + factor(def) + factor(home):I(1 * is_home) + factor(home):I(1 * !is_home), d, weights = w); options(C)
pr <- asl_design(x1$tg); ok("same fitted values as lm()", isTRUE(all.equal(unname(fitted(l)), {
  W <- t(pr * w); as.numeric(pr %*% solve(W %*% pr, W %*% d$y)) }, tolerance = 1e-6)))

cat("[3] Steps, matching, verdicts\n")
se <- rep(1, 15); pen <- asl_penalty(matrix(1, 2, 15), 627, n_sim = 400)
ok("a planted step is dated", identical(asl_segment(c(rep(0, 7), rep(6, 8)), se, pen), 8L))
ok("a flat series has no step", length(asl_segment(rep(1, 15), se, pen)) == 0)
e <- data.frame(game_id = "1", period = 1, clock = c(700, 700, 600), off = 1, made = c(TRUE, FALSE, TRUE), home = 1, x = c(1, 2, 3), y = 5, zone = "short_lane")
s <- e[c(3, 2, 1), ]; ok("matching is by key, not order", all(asl_match(e, s)$gap == 0) && nrow(asl_match(e, s)) == 3)
s$x[1] <- 9; ok("planted location error is seen", max(asl_match(e, s)$gap) == 6)
mk <- function(g, cl) data.frame(game_id = g, period = 1, clock = cl, home = 1, away = 2, off = rep(1:2, 10), made = TRUE)
es <- rbind(mk("a", 1:20), mk("b", 101:120), mk("c", 301:320)); ns <- rbind(mk("n2", 101:120), mk("n1", c(1:18, 500, 501)), mk("n3", 401:420))
ns <- data.frame(game_id = ns$game_id, season_type_id = "2", period = 1, clock = sprintf("PT%02dM%02d.00S", ns$clock %/% 60, ns$clock %% 60), team_id = ns$off + 10, shot_result = "Made")
ok("games paired by times; a game with no partner stays unpaired", identical(asl_pair_games(ns, es, c("11" = 1L, "12" = 2L))[c(1, 21, 41)], c("n1", "n2", NA)))
ok("verdict words", identical(c(asl_verdict(list(c(1.2, 2), c(1.1, 2)), 1), asl_verdict(list(c(.4, 2)), 1), asl_verdict(list(c(-1, 1)), 1), asl_verdict(list(c(-1, 1), c(.1, 1)), 1)),
   c("arenas differ", "arenas differ, by less than the difference that matters", "cannot be told apart", "cannot be told apart (checks disagree)")))
cat(sprintf("\n%d passed, %d failed\n", passes, failures)); if (failures) quit(status = 1)
