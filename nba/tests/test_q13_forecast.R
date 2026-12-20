# ==============================================================================
# tests/test_q13_forecast.R - R/q13_forecast.R (NBA_analytics#559)
#
# Synthetic inputs only; no network, no cache. Checks the walk-forward sums
# against a slow filter-and-sum, that nothing on or after a game's date can move
# its rating (the look-ahead test), the team-game table on a small hand-made
# game, the reliability curve fit, the scores, the calibration table, the game
# bootstrap, and that the home-record baseline used by the study is the forecast
# ledger's own function given only earlier dates.
#
# Usage: Rscript tests/test_q13_forecast.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
suppressWarnings(suppressMessages(library(jsonlite)))
suppressWarnings(suppressMessages(library(dplyr)))
source(file.path(REPO_ROOT, "pbp_cache_utils.R"))
source(file.path(REPO_ROOT, "R", "live_possession.R"))
source(file.path(REPO_ROOT, "R", "fourth_quarter.R"))
source(file.path(REPO_ROOT, "R", "q13_forecast.R"))

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

# ---- qf_prior_sums against a slow filter-and-sum --------------------------------
set.seed(559)
n <- 400
key <- sample(c("2024 AAA", "2024 BBB", "2025 AAA", "2025 CCC"), n, TRUE)
date <- as.Date("2024-01-01") + sample(0:120, n, TRUE)        # repeated dates on purpose
X <- cbind(p = rpois(n, 80), q = rpois(n, 75))
fast <- qf_prior_sums(key, date, X)
slow <- t(sapply(seq_len(n), function(i) {
  e <- key == key[i] & date < date[i]
  c(p = sum(X[e, "p"]), q = sum(X[e, "q"]), n_prior = sum(e))
}))
ok("prior sums equal the slow filter-and-sum", isTRUE(all.equal(unname(fast), unname(slow))))
ok("prior sums keep the input row order and names", identical(colnames(fast), c("p", "q", "n_prior")))
ok("first game of a key has nothing before it", all(fast[sapply(seq_len(n), function(i) !any(key == key[i] & date < date[i])), ] == 0))
ok("the garbage-time rule constant is the #556 rule and the default of qf_team_games()",
   identical(QF_GARBAGE_RULE, c(25, 20, 15)) && identical(eval(formals(qf_team_games)$garbage_rule), QF_GARBAGE_RULE))
ok("missing sums are refused", inherits(try(qf_prior_sums(key, date, replace(X, 3, NA)), silent = TRUE), "try-error"))
one <- qf_prior_sums("k", as.Date("2024-01-01"), matrix(5, 1, 1))
ok("a single row works", nrow(one) == 1 && all(one == 0))

# ---- look-ahead: changing a date's rows or later ones never moves that date's value -----
cutd <- as.Date("2024-03-01")
X2 <- X; late <- date >= cutd
X2[late, ] <- X2[late, ] * 7 + 13
f2 <- qf_prior_sums(key, date, X2)
ok("rows on or before the cut date are unchanged when later data changes",
   isTRUE(all.equal(fast[date <= cutd, ], f2[date <= cutd, ])))
ok("the test can fail: later rows do change", any(fast[date > cutd, "p"] != f2[date > cutd, "p"]))
keep <- date < cutd
f3 <- qf_prior_sums(key[keep], date[keep], X[keep, , drop = FALSE])
ok("dropping all later rows leaves earlier values identical", isTRUE(all.equal(fast[keep, ], f3)))

# ---- qf_rating ---------------------------------------------------------------------------
ok("rating is net points per 100 possessions", isTRUE(all.equal(qf_rating(110, 100, 100, 100), 10)))
ok("no possessions gives the league mean", identical(qf_rating(0, 0, 0, 0), 0))
ok("empty value can be NA", is.na(qf_rating(0, 0, 0, 0, empty = NA_real_)))

# ---- reliability curve --------------------------------------------------------------------
ok("qf_rel", isTRUE(all.equal(qf_rel(c(0, 10, 30), 10), c(0, 0.5, 0.75))))
ng <- 1:41
ok("qf_fit_k recovers a known k", abs(qf_fit_k(ng, ng / (ng + 12)) - 12) < 0.01)
set.seed(1)
U <- 200; G <- 40
skill <- rnorm(U, 0, 5)
unit <- rep(sprintf("u%03d", seq_len(U)), each = G)
ord <- rep(seq_len(G), U)
nf <- rep(100, U * G); na <- rep(100, U * G)
pf <- 100 + rep(skill, each = G) + rnorm(U * G, 0, 12); pa <- rep(100, U * G)
M <- qf_half_matrices(unit, ord, pf, nf, pa, na, 20)
ok("half matrices: unit x n", all(dim(M$A) == c(U, 20)) && all(dim(M$B) == c(U, 20)))
i1 <- which(unit == "u001")
ok("half A at n = 3 is games 1, 3, 5", isTRUE(all.equal(unname(M$A["u001", 3]), mean(pf[i1][c(1, 3, 5)]) - 100)))
ok("half B at n = 2 is games 2, 4", isTRUE(all.equal(unname(M$B["u001", 2]), mean(pf[i1][c(2, 4)]) - 100)))
cv <- qf_curve(M, NULL, 30)
ok("curve rises with games", cv$r[20] > cv$r[1] && nrow(cv) == 20)
kk <- qf_fit_k(cv$n, cv$r)                       # true k = 12^2 / 5^2 = 5.76
ok("fitted k is near the simulated value", kk > 3.5 && kk < 9)
ok("a short half gives NA beyond its length", {
  Ms <- qf_half_matrices(c(rep("a", 5), rep("b", 2)), c(1:5, 1:2), rep(100, 7), rep(100, 7), rep(90, 7), rep(100, 7), 3)
  is.na(Ms$B["a", 3]) && !is.na(Ms$A["a", 3]) && is.na(Ms$A["b", 2])
})
ok("curve drops grid points with too few units", is.null(qf_curve(M, rownames(M$A)[1:10], 30)))

# ---- map, scores, calibration, bootstrap ----------------------------------------------------
set.seed(2)
dd <- rnorm(5000, 0, 5); yy <- rbinom(5000, 1, plogis(0.4 + 0.15 * dd))
co <- qf_fit_map(dd, yy)
ok("logistic map recovers intercept and slope", abs(co[["intercept"]] - 0.4) < 0.1 && abs(co[["slope"]] - 0.15) < 0.02)
ok("predict at zero difference is the intercept", isTRUE(all.equal(qf_predict(co, 0), plogis(co[["intercept"]]))))
ok("brier by hand", isTRUE(all.equal(qf_brier(c(0.7, 0.2), c(1, 1)), c(0.09, 0.64))))
ok("log-loss by hand", isTRUE(all.equal(qf_logloss(c(0.5, 0.8), c(1, 0)), c(-log(0.5), -log(0.2)))))
ok("log-loss is clamped", is.finite(qf_logloss(1, 0)) && isTRUE(all.equal(qf_logloss(1, 0), -log(1e-6))))
ok("accuracy, with 0.5 scoring half", identical(qf_accuracy(c(0.6, 0.6, 0.5, 0.4), c(1, 0, 1, 0)), c(1, 0, 0.5, 1)))
ff <- qf_fifths(seq(0.05, 0.95, length.out = 100), rep(c(0, 1), 50))
ok("fifths are equal-count and ordered", all(ff$games == 20) && !is.unsorted(ff$mean_forecast) && sum(ff$home_wins) == 50)
S <- cbind(a = c(1, 2, 3, 4), b = c(4, 3, 2, 1))
set.seed(3); b1 <- qf_boot_means(S, 500); set.seed(3); b2 <- qf_boot_means(S, 500)
ok("bootstrap is reproducible from the seed", identical(b1, b2) && nrow(b1) == 500)
ok("bootstrap resamples whole games (a + b stays 5)", all(abs(rowSums(b1) - 5) < 1e-12))
ok("bootstrap means centre on the sample mean", abs(mean(b1[, "a"]) - 2.5) < 0.1)

# ---- qf_team_games on a small hand-made season ----------------------------------------------
# 21 games so both teams count as league teams; each game: one made 2 per side per
# quarter, plus an extra home 3 in quarter 4, so home wins 11-8.
mk_game <- function(gid, day) {
  rows <- list(); hs <- 0; as <- 0; k <- 0
  add <- function(per, type, team, shoot, score, val, clock) {
    k <<- k + 1
    if (score && team == "1") hs <<- hs + val
    if (score && team == "2") as <<- as + val
    rows[[k]] <<- data.frame(game_id = gid, game_date = as.character(as.Date("2024-01-01") + day), season_type = 2L,
      period_number = per, clock_display_value = clock, home_score = hs, away_score = as, type_text = type,
      team_id = team, home_team_id = "1", away_team_id = "2", home_team_abbrev = "HOM", away_team_abbrev = "AWY",
      shooting_play = shoot, scoring_play = score, score_value = val, game_play_number = k, stringsAsFactors = FALSE)
  }
  for (per in 1:4) {
    add(per, "Jump Shot", "1", TRUE, TRUE, 2, "10:00")
    add(per, "Jump Shot", "2", TRUE, TRUE, 2, "9:00")
    if (per == 4) add(per, "Jump Shot", "1", TRUE, TRUE, 3, "8:00")
    add(per, "End Period", NA, FALSE, FALSE, 0, "0:00")
  }
  do.call(rbind, rows)
}
pbp <- do.call(rbind, lapply(1:21, function(i) mk_game(sprintf("g%02d", i), i)))
r <- qf_team_games(pbp)
tg <- r$tg
ok("team-game table: two rows per game", nrow(tg) == 42 && r$counts$regular_games_kept == 21)
h <- tg[tg$home & tg$game_id == "g01", ]
# The event count gives the home side 2 possessions a quarter here: its opening made shot,
# and the ball it is handed after the away make (no play follows before the period ends).
ok("quarter 1 points and possessions", h$off_pts_q1 == 2 && h$def_pts_q1 == 2 && h$off_poss_q1 == 2 && h$def_poss_q1 == 1)
ok("quarters 1-3 points and possessions", h$off_pts_q13 == 6 && h$def_pts_q13 == 6 && h$off_poss_q13 == 6 && h$def_poss_q13 == 3)
aw <- tg[!tg$home & tg$game_id == "g01", ]
ok("the away row mirrors the home row", aw$off_poss_q13 == 3 && aw$def_poss_q13 == 6 && aw$final_for == 8 && aw$off_pts_q4_all == 2)
ok("fourth quarter points", h$off_pts_q4_all == 5 && h$def_pts_q4_all == 2 && h$off_pts_q4_main == 5)
ok("final score and winner", h$final_for == 11 && h$final_against == 8 && h$periods == 4)
ok("box-score possession estimate (one shot each per quarter)", h$off_est_q13 == 3 && h$off_est_q4 == 2)
bad <- pbp; bad$home_score[bad$game_id == "g05" & bad$game_play_number == 3] <- 0   # running score goes down
rb <- qf_team_games(bad)
ok("a game whose running score decreases is dropped and counted", rb$counts$regular_games_bad_any == 1 && !"g05" %in% rb$tg$game_id)
ok("missing columns are refused", inherits(try(qf_team_games(pbp[, setdiff(names(pbp), "clock_display_value")]), silent = TRUE), "try-error"))

# ---- the home-record baseline is the ledger's function on earlier dates only ------------------
Sys.setenv(NBA_SKIP_STAGE_AUTORUN = "1")
L <- new.env(); sys.source(file.path(REPO_ROOT, "tools", "build_forecast_ledger.R"), envir = L)
dts <- as.POSIXct(c("2024-01-01", "2024-01-02", "2024-01-03", "2024-01-03"), tz = "UTC")
res <- data.frame(home_team = c("A", "B", "A", "C"), away_team = c("B", "A", "C", "B"), home_won = c(TRUE, TRUE, FALSE, TRUE),
                  game_start = dts, stringsAsFactors = FALSE)
bl <- L$baseline_home_record(res$home_team, res$away_team, dts, res, 0.58)
ok("first game: both records empty, so the previous season's home share", isTRUE(all.equal(bl[1], 0.58)))
# game 3 (A hosts C on Jan 3): A is 1-1, C has not played; game 4 the same day is not known
pa <- (1 + 5) / (2 + 10); pc <- 0.5
neutral <- (pa - pa * pc) / (pa + pc - 2 * pa * pc)
ok("third game uses earlier dates only", isTRUE(all.equal(bl[3], plogis(qlogis(neutral) + qlogis(0.58)))))
res2 <- res; res2$home_won[3:4] <- !res2$home_won[3:4]
ok("same-day results do not move the baseline", identical(bl, L$baseline_home_record(res$home_team, res$away_team, dts, res2, 0.58)))

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0L) quit(status = 1)
