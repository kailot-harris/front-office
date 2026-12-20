# ==============================================================================
# tests/test_prior_season.R - R/prior_season.R (NBA_analytics#563)
#
# Synthetic inputs only; no network, no cache. Checks the franchise map, season
# finals and first-n / rest-of-season ratings against slow sums, the blend's
# limiting cases, Elo against a hand calculation and its season carry-over, the
# crossover, and the block bootstrap.
#
# Usage: Rscript tests/test_prior_season.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "R", "q13_forecast.R"))
source(file.path(REPO_ROOT, "R", "prior_season.R"))

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

# ---- franchise map ---------------------------------------------------------------------
ok("relocations map to one franchise", identical(ps_franchise(c("SEA", "OKC", "NJ", "BKN", "NOH", "NO")),
                                                 c("OKC", "OKC", "BKN", "BKN", "NO", "NO")))
ok("unlisted abbreviations map to themselves", identical(ps_franchise(c("BOS", "LAL")), c("BOS", "LAL")))

# ---- season finals and first-n / rest -------------------------------------------------
set.seed(563)
n <- 300
season <- sample(2023:2024, n, TRUE); team <- sample(c("AAA", "BBB", "CCC"), n, TRUE)
st <- sample(c(2L, 2L, 2L, 3L), n, TRUE)
pf <- rpois(n, 110); nf <- rpois(n, 100); pa <- rpois(n, 108); na <- rpois(n, 100)
fin <- ps_season_finals(season, team, st, pf, nf, pa, na)
slow_fin <- sapply(seq_len(nrow(fin)), function(i) { e <- season == fin$season[i] & team == fin$team[i] & st == 2L
  100 * (sum(pf[e]) / sum(nf[e]) - sum(pa[e]) / sum(na[e])) })
ok("season finals equal a slow sum over regular-season games", isTRUE(all.equal(fin$rating, slow_fin)))
ok("postseason games are left out of the finals", sum(fin$games) == sum(st == 2L))

unit <- paste(season, team); ord <- sample(n)
AN <- ps_after_n(unit, ord, pf, nf, pa, na, 10)
u1 <- rownames(AN$first)[1]; s <- which(unit == u1); s <- s[order(ord[s])]
r_slow <- function(i) 100 * (sum(pf[i]) / sum(nf[i]) - sum(pa[i]) / sum(na[i]))
ok("first-n rating equals a slow sum (n = 1, 5, 10)", isTRUE(all.equal(AN$first[u1, c(1, 5, 10)],
                                                                      sapply(c(1, 5, 10), function(k) r_slow(s[1:k])))))
ok("rest-of-season rating equals a slow sum (n = 1, 5, 10)", isTRUE(all.equal(AN$rest[u1, c(1, 5, 10)],
                                                                             sapply(c(1, 5, 10), function(k) r_slow(s[-(1:k)])))))
short <- ps_after_n(c("x", "x", "x"), 1:3, c(1, 2, 3), c(1, 1, 1), c(1, 1, 1), c(1, 1, 1), 5)
ok("no value where fewer than n + 1 games", all(is.na(short$first[1, 3:5])) && !is.na(short$first[1, 2]))

# ---- blend -----------------------------------------------------------------------------
r <- c(5, -3, 0); nn <- c(0, 10, 40); pr <- c(4, NA, -2)
ok("no prior: blend is n / (n + m) times the rating", isTRUE(all.equal(ps_blend(r, nn, c(NA, NA, NA), 10, 0.7),
                                                                       nn / (nn + 10) * r)))
ok("no games: blend is rho times the prior", isTRUE(all.equal(ps_blend(5, 0, 4, 10, 0.7), 0.7 * 4)))
ok("hand value: (10 x 2 + 20 x 0.5 x 6) / 30", isTRUE(all.equal(ps_blend(2, 10, 6, 20, 0.5), (20 + 60) / 30)))
ok("fading prior: tau = Inf equals no fading", isTRUE(all.equal(ps_blend(r, nn, pr, 10, 0.7, Inf), ps_blend(r, nn, pr, 10, 0.7))))
ok("fading prior: hand value", isTRUE(all.equal(ps_blend(2, 10, 6, 20, 0.5, 10), (20 + 20 * exp(-1) * 3) / 30)))

# ---- Elo -------------------------------------------------------------------------------
g <- data.frame(season = c(2023L, 2023L, 2024L), home = c("A", "B", "A"), away = c("B", "A", "B"), home_win = c(1, 1, 0))
p <- ps_elo(g, K = 20, H = 50, carry_pull = 0.25)
p1 <- 1 / (1 + 10^(-50 / 400)); d1 <- 20 * (1 - p1)               # A 1500 + d1, B 1500 - d1
p2 <- 1 / (1 + 10^(-((1500 - d1) + 50 - (1500 + d1)) / 400)); d2 <- 20 * (1 - p2)
RA <- 1500 + d1 - d2; RB <- 1500 - d1 + d2
RA3 <- 1500 + 0.75 * (RA - 1500); RB3 <- 1500 + 0.75 * (RB - 1500)
p3 <- 1 / (1 + 10^(-(RA3 + 50 - RB3) / 400))
ok("Elo matches a hand calculation over two games and a season change", isTRUE(all.equal(p, c(p1, p2, p3))))
g2 <- g; g2$season[3] <- 2025L
ok("Elo resets to 1500 when the previous season is absent", isTRUE(all.equal(ps_elo(g2, 20, 50, 0.25)[3], p1)))
g3 <- g; g3$home_win[3] <- 1
ok("Elo: a game's own result does not move its forecast", identical(ps_elo(g, 20, 50, 0.25), ps_elo(g3, 20, 50, 0.25)))
ok("Elo with full pull equals a reset", isTRUE(all.equal(ps_elo(g, 20, 50, 1)[3], p1)))

# ---- crossover and block bootstrap ----------------------------------------------------
ok("crossover is the first n where a reaches b", identical(ps_crossover(1:5, c(.1, .2, .5, .4, .6), rep(.45, 5)), 3L))
ok("crossover is NA when never reached", is.na(ps_crossover(1:3, c(.1, .2, .3), rep(.5, 3))))
S <- matrix(c(1, 2, 3, 4, 10, 20), ncol = 1); blk <- c("a", "a", "b", "b", "c", "c")
set.seed(1); bm <- ps_block_means(S, blk, 500)
ok("block bootstrap only gives means made of whole blocks", all(round(bm * 6) %% 1 == 0) && all(bm >= 1.5 & bm <= 15))
ok("block bootstrap centres near the mean", abs(mean(bm) - mean(S)) < 1)

# ---- two-way block bootstrap ------------------------------------------------------------
S2 <- matrix(c(1, 2, 3, 4), ncol = 1); b1 <- c("x", "x", "y", "y"); b2 <- c("y", "z", "z", "x")
set.seed(2); tw <- ps_twoway_block_means(S2, b1, b2, 400)
ok("two-way block: a row counts through both of its blocks", isTRUE(all.equal(
  { cnt <- c(x = 1, y = 0, z = 0); w <- cnt[b1] + cnt[b2]; sum(S2 * w) / sum(w) }, (1 + 2 + 4) / 3)))
ok("two-way block: resampled means stay within the data range", all(tw >= 1 & tw <= 4))
ok("two-way block: centres near the mean", abs(mean(tw) - 2.5) < 0.3)

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0L) quit(status = 1)
