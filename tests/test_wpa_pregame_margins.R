# ==============================================================================
# tests/test_wpa_pregame_margins.R - R/wpa_pregame_margins.R (NBA_analytics#676)
# Made-up seasons only; no network, no cache. The look-ahead test runs the same
# functions tools/wpa_pregame_margins.R calls and is shown failing on two planted leaks.
# Usage: Rscript tests/test_wpa_pregame_margins.R
# ==============================================================================
REPO_ROOT <- local({
  f <- sub("^--file=", "", grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE))
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  normalizePath(if (basename(base) == "tests") file.path(base, "..") else base, winslash = "/")
})
for (f in c("q13_forecast.R", "prior_season.R", "wpa_pregame_margins.R")) source(file.path(REPO_ROOT, "R", f))
failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label)) else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
stops <- function(e) inherits(try(e, silent = TRUE), "try-error")

teams <- c("SEA", "OKC", "BOS", "NY", "LAL", "GS")[-1]; teams <- c(teams, "CHI")
CONST <- c(rho = 0.5, m = 20, intercept = 0.4, slope = 0.15); SIGMA <- 11.8
made_up <- function(season, start, seed) {
  set.seed(seed)
  s <- expand.grid(home = teams, away = teams, round = 1:3, stringsAsFactors = FALSE); s <- s[s$home != s$away, ]
  s <- s[sample(nrow(s)), ]
  s$date <- as.Date(start) + (seq_len(nrow(s)) - 1L) %/% 2L          # two games a day; a team can play both
  s$game_id <- paste0(season, sprintf("%03d", seq_len(nrow(s))))
  hp <- rpois(nrow(s), 112); ap <- rpois(nrow(s), 109); hn <- rpois(nrow(s), 98); an <- rpois(nrow(s), 98)
  mk <- function(team, pf, nf, pa, na) data.frame(season = as.integer(season), game_id = s$game_id, date = s$date, season_type = 2L,
                                                  team = team, pf = pf, nf = nf, pa = pa, na = na, stringsAsFactors = FALSE)
  list(sched = s[c("game_id", "date", "home", "away")], rows = rbind(mk(s$home, hp, hn, ap, an), mk(s$away, ap, an, hp, hn)), y = hp - ap)
}
A <- made_up(2025L, "2024-10-20", 1); B <- made_up(2026L, "2025-10-20", 2)
tr <- rbind(A$rows, B$rows)
build <- function(x) wpm_margins(x, B$sched, 2026L, CONST, SIGMA, 2.4)
M <- build(tr)

# slow sums, one game at a time
slow <- function(i) {
  est <- sapply(c(B$sched$home[i], B$sched$away[i]), function(tm) {
    e <- B$rows[B$rows$team == tm & B$rows$date < B$sched$date[i], ]; q <- A$rows[A$rows$team == tm, ]
    r <- if (nrow(e)) 100 * (sum(e$pf) / sum(e$nf) - sum(e$pa) / sum(e$na)) else 0
    prior <- 100 * (sum(q$pf) / sum(q$nf) - sum(q$pa) / sum(q$na))
    (nrow(e) * r + 20 * 0.5 * prior) / (nrow(e) + 20)
  })
  SIGMA * qnorm(1 / (1 + exp(-(0.4 + 0.15 * (est[1] - est[2])))))
}
ok("every margin equals a slow sum over earlier dates", isTRUE(all.equal(M$margin, unname(sapply(seq_len(nrow(M)), slow)))))
ok("first-day games use last season only", all(M$n_home[M$date == min(M$date)] == 0) && isTRUE(all.equal(M$est_home[1], 0.5 * M$prior_home[1])))
ok("the start probability is the stored probability", isTRUE(all.equal(pnorm(M$margin / SIGMA), M$p_home)))
ok("fixed-home form is the rating gap plus the home points", isTRUE(all.equal(M$margin_fixed_home, M$est_home - M$est_away + 2.4)))

# a game without play-by-play: same margin, and not counted as an earlier game later on
gone <- B$sched$game_id[40]; N <- build(tr[tr$game_id != gone, ])
later <- which(M$home == M$home[40] & M$date > M$date[40])[1]
ok("a game without rows keeps its margin", identical(N$margin[40], M$margin[40]))
ok("a game without rows is not counted later", N$n_home[later] == M$n_home[later] - 1)

# look-ahead
cuts <- sort(unique(B$sched$date))
L <- wpm_lookahead(tr, 2026L, cuts, build, 676L)
ok("no margin on or before a cut date moves when later results change (every date)", nrow(L) == length(cuts) && all(L$moved_to_cut == 0))
ok("the test sees later margins move", all(L$moved_later[L$games_later > 10] > 0))
leak_day <- function(x) { x$date[x$season == 2026L] <- x$date[x$season == 2026L] - 1; build(x) }        # planted: same-day results get in
ok("planted leak 1 (same-day results) is caught", sum(wpm_lookahead(tr, 2026L, cuts, leak_day, 676L)$moved_to_cut) > 0)
leak_season <- function(x) { y <- x[x$season == 2026L, ]; y$season <- 2025L; y$date <- y$date - 365      # planted: this season's finals as the prior
  build(rbind(y, x[x$season == 2026L, ])) }
ok("planted leak 2 (full-season rating as the starting point) is caught", sum(wpm_lookahead(tr, 2026L, cuts, leak_season, 676L)$moved_to_cut) > 0)

# refusals
ok("stops without the season before", stops(build(B$rows)))
ok("stops when a team has no rating last season", stops(build(tr[!(tr$season == 2025L & tr$team == "CHI"), ])))
ok("a moved franchise finds its earlier name", { x <- tr; x$team[x$season == 2025L & x$team == "OKC"] <- "SEA"; identical(build(x)$margin, M$margin) })

# calibration and comparison helpers
wk <- format(B$sched$date, "%Y-%W")
K <- wpm_calibration(M$margin, B$y, M$home, M$away, wk, 200L, 676L)
ok("fifths hold every game once", sum(K$rows$games[1:5]) == nrow(M) && K$rows$games[6] == nrow(M))
ok("fifth means match a direct split", isTRUE(all.equal(K$rows$mean_result[1], mean(B$y[order(M$margin)[seq_len(K$rows$games[1])]]))))
ok("slope matches lm()", isTRUE(all.equal(K$slope, unname(coef(lm(B$y ~ M$margin))[2]))))
K2 <- wpm_calibration(M$margin, M$margin + 5, M$home, M$away, wk, 200L, 676L)
ok("a planted 5-point tilt shows in every fifth", all(abs(K2$rows$difference - 5) < 1e-9) && all(K2$rows$team_low > 4.99))
C <- wpm_compare(M$margin, M$margin + 2, M$date)
ok("comparison finds a planted 2-point gap in every month", all(abs(C$mean_difference - 2) < 1e-9) && C$games[nrow(C)] == nrow(M))

cat(sprintf("\n%d checks, %d failed\n", checks, failures))
if (failures) quit(status = 1)
