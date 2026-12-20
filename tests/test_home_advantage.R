# ==============================================================================
# tests/test_home_advantage.R - R/home_advantage.R (NBA_analytics#561)
#
# Synthetic inputs only; no network, no cache. Checks the block bootstrap, the
# Elo-style league and team home terms against a plain game-by-game loop, that
# a result on or after a date cannot move the term used before it (look-ahead),
# the prior home/road sums, the split-half reliability on data with and without
# a real team trait, the probit shift, and the schedule terms.
#
# Usage: Rscript tests/test_home_advantage.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "R", "q13_forecast.R"))
source(file.path(REPO_ROOT, "R", "home_advantage.R"))

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

# ---- block bootstrap -------------------------------------------------------------
set.seed(561)
S <- cbind(a = rnorm(300), b = rnorm(300) + 1)
blk <- rep(1:60, each = 5)
B1 <- ha_boot_means(S, blk, 500)
ok("block bootstrap returns n_boot rows", nrow(B1) == 500 && ncol(B1) == 2)
ok("block bootstrap centred on the column means", all(abs(colMeans(B1) - colMeans(S)) < 0.05))
one <- ha_boot_means(matrix(rep(2, 50)), seq_len(50), 20)
ok("constant column gives the constant", all(abs(one - 2) < 1e-12))
# blocks with all-equal rows inside: block bootstrap wider than row bootstrap
Sb <- matrix(rep(rnorm(40), each = 10))
w_blk <- diff(ha_q95(ha_boot_means(Sb, rep(1:40, each = 10), 1000)[, 1]))
w_row <- diff(ha_q95(ha_boot_means(Sb, seq_len(400), 1000)[, 1]))
ok("block bootstrap wider than game bootstrap when rows repeat within blocks", w_blk > 2 * w_row)

# ---- Elo league term against a plain loop ------------------------------------------
n <- 200
date <- as.Date("2020-01-01") + sort(sample(0:80, n, TRUE))
D <- rnorm(n, 0, 5); y <- rbinom(n, 1, 0.58); mg <- rnorm(n, 3, 12)
slow_league <- function(type, K, cpl = 0.03, beta = 0.9) {
  h <- 0.3; out <- numeric(n)
  for (dd in unique(date)) {
    i <- which(date == dd); out[i] <- h
    st <- 0
    for (g in i) st <- st + if (type == "win") K * (y[g] - plogis(h + 0.1 * D[g])) else K * cpl * (mg[g] - (h / cpl + beta * D[g]))
    h <- h + st
  }
  out
}
ok("league win update equals plain loop", max(abs(ha_elo_league(date, D, y, mg, 0.1, 0.3, 0.01, "win") - slow_league("win", 0.01))) < 1e-12)
ok("league margin update equals plain loop",
   max(abs(ha_elo_league(date, D, y, mg, 0.1, 0.3, 0.001, "margin", cpl = 0.03, beta = 0.9) - slow_league("margin", 0.001))) < 1e-12)
ok("K = 0 keeps the start value", all(ha_elo_league(date, D, y, mg, 0.1, 0.3, 0, "win") == 0.3))
ok("games on one date share a term", all(tapply(ha_elo_league(date, D, y, mg, 0.1, 0.3, 0.01), date, function(v) length(unique(v))) == 1))
cut <- date[100]
y2 <- y; y2[date >= cut] <- 1 - y2[date >= cut]
h1 <- ha_elo_league(date, D, y, mg, 0.1, 0.3, 0.02); h2 <- ha_elo_league(date, D, y2, mg, 0.1, 0.3, 0.02)
ok("look-ahead: flipping results on or after a date leaves terms up to that date unchanged",
   all(h1[date <= cut] == h2[date <= cut]) && any(h1[date > cut] != h2[date > cut]))
ok("unsorted dates refused", inherits(try(ha_elo_league(rev(date), D, y, mg, 0.1, 0, 0.01), silent = TRUE), "try-error"))
ok("not-updating games do not move the term",
   all(ha_elo_league(date, D, y, mg, 0.1, 0.3, 0.05, update = rep(FALSE, n)) == 0.3))

# ---- Elo team term ------------------------------------------------------------------
tdate <- as.Date("2020-01-01") + 0:59
home <- rep(c("AAA", "BBB", "CCC"), 20)
yt <- rep(c(1, 0, 1), 20); Dt <- rep(0, 60); mt <- rep(c(5, -5, 2), 20)
ht <- ha_elo_team(tdate, home, Dt, yt, mt, 0.1, 0.2, 0.05, "win")
ok("team term starts at h0", all(ht[1:3] == 0.2))
ok("team that keeps winning at home rises", ht[58] > ht[1] && ht[59] < ht[2])
ok("a team's term moves only on its own home games", ht[4] == 0.2 + 0.05 * (1 - plogis(0.2)) && ht[5] == 0.2 - 0.05 * plogis(0.2))
ok("named start values used", ha_elo_team(tdate, home, Dt, yt, mt, 0.1, c(AAA = 1, BBB = 2, CCC = 3), 0)[2] == 2)

# ---- prior home/road sums -------------------------------------------------------------
key <- rep("T", 6); dd <- as.Date("2021-01-01") + c(0, 1, 1, 3, 4, 5)
ish <- c(TRUE, FALSE, TRUE, TRUE, FALSE, TRUE); mm <- c(10, -4, 6, 2, -8, 1)
P <- ha_prior_home_road(key, dd, ish, mm)
ok("prior sums: first game sees nothing", all(P[1, ] == 0))
ok("prior sums: two rows on one date see the same history", all(P[2, ] == P[3, ]) && P[2, "sum_home"] == 10)
ok("prior sums: home and road kept apart", P[6, "n_home"] == 3 && P[6, "sum_home"] == 18 && P[6, "n_road"] == 2 && P[6, "sum_road"] == -12)

# ---- split-half reliability -------------------------------------------------------------
sim_units <- function(trait_sd) {
  do.call(rbind, lapply(1:200, function(u) {
    tr <- rnorm(1, 0, trait_sd); st <- rnorm(1, 0, 5)
    data.frame(unit = u, date = 1:82, is_home = rep(c(TRUE, FALSE), 41),
               margin = st + ifelse(rep(c(TRUE, FALSE), 41), tr, -tr) + rnorm(82, 0, 12))
  }))
}
set.seed(561)
z <- sim_units(0); t <- sim_units(6)
r0 <- ha_split_half(z$unit, z$date, z$is_home, z$margin, 20)
r6 <- ha_split_half(t$unit, t$date, t$is_home, t$margin, 20)
ok("no trait: split-half r near 0 at 20 per half", abs(r0$r[20]) < 0.2)
ok("real trait: split-half r high at 20 per half", r6$r[20] > 0.6)
ok("team strength cancels (no trait, large strength): r stays near 0", abs(r0$r[10]) < 0.2)
ok("Spearman-Brown reported", all(abs(r6$spearman_brown - 2 * r6$r / (1 + r6$r)) < 1e-12))
# hand case: unit with 4 home, 4 road games
hc <- data.frame(unit = 1, date = 1:8, is_home = rep(c(TRUE, FALSE), 4), margin = c(10, -2, 4, 0, 6, -6, 8, 2))
o <- order(hc$is_home, hc$date)
ok("split-half needs min units", is.null(ha_split_half(hc$unit, hc$date, hc$is_home, hc$margin, 2)))

# ---- probit shift, schedule terms ------------------------------------------------------
ok("probit shift: zero change keeps p", abs(ha_probit_shift(0.63, 0) - 0.63) < 1e-12)
ok("probit shift: -2.4 points from an even-strength 2.4-point home term gives 0.5",
   abs(ha_probit_shift(pnorm(2.4 / 11.8), -2.4) - 0.5) < 1e-12)
ok("probit shift lowers p when home term lowered", ha_probit_shift(0.7, -1) < 0.7)
rk <- c("s", "s", "s", "s", "t"); rd <- as.Date("2022-01-01") + c(0, 1, 3, 10, 5)
ok("rest days: first game gets cap, then capped gaps", all(ha_rest_days(rk, rd) == c(3, 1, 2, 3, 3)))
ok("rest days: order of input rows does not matter", all(ha_rest_days(rev(rk), rev(rd)) == rev(c(3, 1, 2, 3, 3))))
tzc <- ha_tz_crossed(c("v", "v", "v"), as.Date("2022-01-01") + 0:2, tz_venue = c(-8, -5, -5), tz_own = rep(-5, 3))
ok("time zones crossed: from own home first, then from previous venue", all(tzc == c(3, 3, 0)))

# ---- left-out season never moves a tuning path (review of PR 571) -----------------------
ns <- 300
sdate <- as.Date("2020-01-01") + sort(sample(0:400, ns, TRUE))
sseason <- ifelse(sdate < as.Date("2020-06-01"), 1L, ifelse(sdate < as.Date("2020-10-01"), 2L, 3L))
stype <- rep(2L, ns); sD <- rnorm(ns, 0, 5); sy <- rbinom(ns, 1, 0.6); sm <- rnorm(ns, 3, 12)
msk <- ha_update_mask(stype, sseason, 2L)
ok("mask leaves out exactly the left-out season", all(msk == (sseason != 2L)))
ok("mask leaves out postseason games", !any(ha_update_mask(c(2L, 3L), c(1L, 1L))[2]))
y_flip <- sy; y_flip[sseason == 2L] <- 1 - y_flip[sseason == 2L]
p1 <- ha_elo_league(sdate, sD, sy, sm, 0.1, 0.3, 0.02, "win", update = msk)
p2 <- ha_elo_league(sdate, sD, y_flip, sm, 0.1, 0.3, 0.02, "win", update = msk)
ok("with the mask, flipping the left-out season's results moves no term in any season", all(p1 == p2))
p3 <- ha_elo_league(sdate, sD, y_flip, sm, 0.1, 0.3, 0.02, "win", update = stype == 2L)
p4 <- ha_elo_league(sdate, sD, sy, sm, 0.1, 0.3, 0.02, "win", update = stype == 2L)
ok("without the mask (the first version) the later season's terms move", any(p3[sseason == 3L] != p4[sseason == 3L]))
ok("with the mask, the term is held across the left-out season",
   length(unique(p1[sseason == 2L])) == 1 && p1[which(sseason == 3L)[1]] == p1[which(sseason == 2L)[1]])

# the same for the per-team path and for the margin update (second review of PR 571)
steam <- sample(c("DEN", "UTA", "BOS"), ns, TRUE)
m_flip <- sm; m_flip[sseason == 2L] <- -m_flip[sseason == 2L]
paths <- list(
  league_margin = function(y, m, u) ha_elo_league(sdate, sD, y, m, 0.1, 0.3, 0.001, "margin", cpl = 0.04, beta = 0.4, update = u),
  team_win      = function(y, m, u) ha_elo_team(sdate, steam, sD, y, m, 0.1, 0.3, 0.02, "win", update = u),
  team_margin   = function(y, m, u) ha_elo_team(sdate, steam, sD, y, m, 0.1, 0.3, 0.01, "margin", cpl = 0.04, beta = 0.4, update = u))
for (nm in names(paths)) {
  f <- paths[[nm]]
  ok(paste0(nm, ": with the mask, flipping the left-out season's results moves no term"),
     all(f(sy, sm, msk) == f(y_flip, m_flip, msk)))
  ok(paste0(nm, ": with the first version's rule (all regular-season games update) later terms move"),
     any(f(sy, sm, stype == 2L)[sseason == 3L] != f(y_flip, m_flip, stype == 2L)[sseason == 3L]))
}

# ---- home-term curve and reading constants -------------------------------------------------
pc <- c(0.3, 0.6, 0.8)
C <- ha_home_curve(pc, c(0, 2.4), 2.4, 11.8)
ok("curve column at the logged term returns the logged probabilities", max(abs(C[, "H2.4"] - pc)) < 1e-12)
ok("curve column at 0 lowers every probability", all(C[, "H0.0"] < pc))
tf <- tempfile(fileext = ".R"); writeLines(c("# x", "HCA_POINTS <- 2.40  # note", "MARGIN_SIGMA = 11.8", "f <- function() 1"), tf)
ok("reads constants from an R file without running it",
   ha_read_constant(tf, "HCA_POINTS") == 2.4 && ha_read_constant(tf, "MARGIN_SIGMA") == 11.8)
ok("missing constant refused", inherits(try(ha_read_constant(tf, "NOPE"), silent = TRUE), "try-error"))

# ---- study script call sites (review of PR 571, second round) ------------------------------
# A text check of tools/home_advantage_study.R, not a run of it: the helper tests above cannot
# see a call site that forgets the mask. HA_STUDY_SCRIPT points it at another copy (used to show
# it fails on the first version of the script).
src_path <- Sys.getenv("HA_STUDY_SCRIPT", "tools/home_advantage_study.R")
src <- paste(readLines(src_path, warn = FALSE), collapse = "\n")
tune_body <- regmatches(src, regexpr("tune <- function\\(g, fp, train, ts_train, upd\\) \\{.*?\\n\\}", src))
ok("every Elo-style path inside tune() passes the update mask",
   length(tune_body) == 1 && length(gregexpr("ha_elo_(league|team)\\(", tune_body)[[1]]) == 4 &&
   length(gregexpr("update = upd\\)", tune_body)[[1]]) == 4)
loop <- regmatches(src, regexpr("for \\(s in FIT\\) \\{\\n    train <- g\\$season != s.*?\\n  \\}", src))  # the leave-one-season-out loop
ok("the leave-one-season-out tune() calls use the mask built with ha_update_mask(..., s)",
   length(loop) == 1 && grepl("upd_tr <- ha_update_mask\\(g\\$season_type, g\\$season, s\\)", loop) &&
   length(gregexpr("tune\\(", loop)[[1]]) == length(gregexpr("upd_tr\\)", loop)[[1]]) &&
   !grepl("tune\\([^\n]*[^_]upd\\)", loop))
ok("the in-run blind check stops on a failure and compares the grids",
   length(loop) == 1 && grepl("\"grids\"", loop) && grepl("if \\(!blind\\[\\[as.character\\(s\\)\\]\\]\\) stop\\(", loop))
ok("the fit phase never writes the committed frozen file once the holdout is scored",
   grepl("frozen_out <- if \\(file.exists\\(HOLD_JSON\\)\\) file.path\\(OWN", src) &&
   grepl("frozen_out, digits = NA\\)", src) && !grepl("FROZEN_JSON, digits = NA\\)", src))

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0) quit(status = 1)
