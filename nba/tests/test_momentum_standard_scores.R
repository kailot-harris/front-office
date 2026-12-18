# ==============================================================================
# tests/test_momentum_standard_scores.R - tests for R/momentum_standard_scores.R
# (front-office#479). Plain R (no testthat) so CI can run it directly.
#
# Usage: Rscript tests/test_momentum_standard_scores.R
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
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label)) else {
    failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label))
  }
}

source(file.path(REPO_ROOT, "R", "standard_scores.R"))
source(file.path(REPO_ROOT, "R", "momentum_standard_scores.R"))
`%||%` <- function(x, y) if (is.null(x)) y else x

make_mock_payload <- function(n_teams = 12L, win_games = 18L) {
  rows <- lapply(seq_len(n_teams), function(i) {
    list(
      team = sprintf("T%02d", i),
      games_in_window = win_games,
      ratings = list(
        ortg = list(value = 105 + i, rank = n_teams - i + 1L),
        drtg = list(value = 115 - i, rank = i),
        net  = list(value = -10 + 2 * i, rank = n_teams - i + 1L)
      )
    )
  })
  list(
    season = "2026-27",
    boards = list("18" = list(window = 18L, rows = rows))
  )
}

p <- make_mock_payload(n_teams = 12L, win_games = 18L)
out <- attach_momentum_standard_scores(p)
ss <- out$standard_scores
ok("convention_version is 1", identical(ss$convention_version, 1L))
ok("season is 2026-27", identical(ss$season, "2026-27"))
ok("ratings.ortg is ranked at 18 games", identical(ss$stats[["ratings.ortg"]]$status, "ranked"))
ok("ratings.ortg league peer_groups is 12", identical(ss$stats[["ratings.ortg"]]$peer_groups$league, 12L))
ok("ratings.drtg is early_read", identical(ss$stats[["ratings.drtg"]]$status, "early_read"))
ok("ratings.net is early_read", identical(ss$stats[["ratings.net"]]$status, "early_read"))

r1 <- out$boards[["18"]]$rows[[1]]$ratings
ok("ortg percentile_league is strictly between 0 and 100",
   is.numeric(r1$ortg$percentile_league) && r1$ortg$percentile_league > 0 && r1$ortg$percentile_league < 100)
ok("ortg z_league is numeric", is.numeric(r1$ortg$z_league))
ok("drtg percentile_league is null", is.null(r1$drtg$percentile_league))
ok("drtg z_league is null", is.null(r1$drtg$z_league))
ok("net percentile_league is null", is.null(r1$net$percentile_league))
ok("net z_league is null", is.null(r1$net$z_league))

p_small <- make_mock_payload(n_teams = 8L, win_games = 18L)
out_small <- attach_momentum_standard_scores(p_small)
ok("small peer group (< 10) sets league count to 0",
   identical(out_small$standard_scores$stats[["ratings.ortg"]]$peer_groups$league, 0L))
ok("small peer group (< 10) yields null percentile_league",
   is.null(out_small$boards[["18"]]$rows[[1]]$ratings$ortg$percentile_league))

cat(sprintf("\n%d checks, %d failure(s)\n", checks, failures))
if (failures > 0L) quit(status = 1L)
