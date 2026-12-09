# ==============================================================================
# tests/test_adjusted_defence.R - helpers for the adjusted defence study
# (front-office#338 DS-2). Small hand-built inputs only; no cache, no network.
#
# Usage: Rscript tests/test_adjusted_defence.R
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

suppressPackageStartupMessages(library(Matrix))
source(file.path(REPO_ROOT, "R", "defensive_onoff.R"))
source(file.path(REPO_ROOT, "R", "adjusted_defence.R"))

# 1. Shot -> possession join (same rule as RS-1's join_shots_to_lineups)
poss <- data.frame(game_id = "g1", period = 1L, offense_team_id = c("A", "B", "A"),
  start_seconds_remaining = c(720, 700, 680), end_seconds_remaining = c(700, 680, 660),
  stringsAsFactors = FALSE)
shots <- data.frame(game_id = "g1", period = 1L, team_id = c("A", "A", "B", "A"),
  secs = c(710, 700, 690, 999), stringsAsFactors = FALSE)
pid <- join_shots_to_possessions(shots, poss)
ok("join: shot inside a possession of its team", identical(pid[1], 1L))
ok("join: boundary shot goes to the earlier possession (larger start)", identical(pid[2], 1L))
ok("join: shot of team B finds B's possession", identical(pid[3], 2L))
ok("join: shot with no possession is NA", is.na(pid[4]))

# 2. Design: D and O blocks, five ones each per row
def <- matrix(c("a", "b", "c", "d", "e",
                "a", "b", "c", "d", "f"), nrow = 2, byrow = TRUE)
off <- matrix(c("v", "w", "x", "y", "z",
                "v", "w", "x", "y", "a"), nrow = 2, byrow = TRUE)
pl <- sort(unique(c(def, off)))
X <- build_player_design(def, off, pl)
ok("design: 2 x (2 * players) columns", nrow(X) == 2 && ncol(X) == 2 * length(pl))
ok("design: ten ones per row", all(rowSums(X) == 10))
ok("design: player 'a' appears as defender and as offence in separate columns",
   X[1, "D:a"] == 1 && X[2, "D:a"] == 1 && X[2, "O:a"] == 1 && X[1, "O:a"] == 0)

# 3. Ridge solve: closed form, shrinks to zero, prior pulls toward beta0
XtX <- matrix(c(4, 1, 1, 3), 2); Xty <- c(2, 1)
b <- ridge_solve(XtX, Xty, 1)
ok("ridge_solve matches solve(XtX + lambda I, Xty)", isTRUE(all.equal(b, as.numeric(solve(XtX + diag(2), Xty)))))
ok("ridge_solve: huge lambda shrinks to ~0", max(abs(ridge_solve(XtX, Xty, 1e9))) < 1e-8)
ok("ridge_solve: huge lambda with a prior returns the prior",
   isTRUE(all.equal(ridge_solve(XtX, Xty, 1e9, c(0.3, -0.2)), c(0.3, -0.2), tolerance = 1e-6)))
bp <- ridge_path_eigen(XtX, Xty, c(1, 10), beta0 = c(0.1, 0.2))
ok("ridge_path_eigen equals ridge_solve at each lambda (with prior)",
   isTRUE(all.equal(bp[, 1], ridge_solve(XtX, Xty, 1, c(0.1, 0.2)))) &&
     isTRUE(all.equal(bp[, 2], ridge_solve(XtX, Xty, 10, c(0.1, 0.2)))))

# 4. ridge_fit_rows: weights of 2 equal duplicating the rows
Xs <- Matrix(c(1, 0, 1, 0, 1, 1, 1, 1, 0), 3, sparse = TRUE); y <- c(1, 0, 1)
f2 <- ridge_fit_rows(Xs, y, 2, w = c(2, 1, 1))
f1 <- ridge_fit_rows(rbind(Xs[1, , drop = FALSE], Xs), c(1, y), 2)
ok("ridge_fit_rows: weight 2 equals a duplicated row", isTRUE(all.equal(f2$beta, f1$beta)) && isTRUE(all.equal(f2$mean, f1$mean)))
ok("ridge_fit_rows: zero weight drops the row",
   isTRUE(all.equal(ridge_fit_rows(Xs, y, 2, w = c(1, 1, 0))$beta, ridge_fit_rows(Xs[1:2, ], y[1:2], 2)$beta)))

# 5. Cross-validation: an outcome fully explained by the players picks the small lambda
Xc <- Matrix(diag(4)[rep(1:4, 10), ], sparse = TRUE)
yc <- rep(c(1, 0, 1, 0), 10)
folds <- rep(1:5, length.out = 40)
cv <- ridge_cv(Xc, yc, folds, c(0.1, 1000))
ok("ridge_cv: a clean signal chooses the small lambda", cv[[1]]$lambda == 0.1)
cv2 <- ridge_cv(Xc, cbind(yc, 1 - yc), folds, c(0.1, 1000))
ok("ridge_cv: several outcomes return one result each", length(cv2) == 2 && cv2[[2]]$lambda == 0.1)

# 6. Folds and halves are whole games
gid <- c("g3", "g1", "g2", "g1", "g4", "g3")
fo <- game_folds(gid, K = 2L, seed = 1L)
ok("game_folds: every row of a game in one fold", fo[2] == fo[4] && fo[1] == fo[6])
h <- odd_even_games(gid)
ok("odd_even_games: schedule order g1 A, g2 B, g3 A, g4 B", identical(h, c("A", "A", "B", "A", "B", "A")))

# 7. Split-half threshold curve: identical halves give r = 1; too few players NA
bA <- seq(-1, 1, length.out = 40); nA <- rep(c(100, 1000), 20)
W <- matrix(1, 40, 3)
tc <- threshold_curve(bA, bA, nA, nA, c(50, 500, 5000), W, min_players = 10L)
ok("threshold_curve: identical halves r = 1 at n = 50", isTRUE(all.equal(tc$curve$r[1], 1)))
ok("threshold_curve: n = 500 keeps only the 20 large-sample defenders", tc$curve$n_players[2] == 20)
ok("threshold_curve: no defender reaches n = 5000 -> NA", is.na(tc$curve$r[3]) && tc$curve$n_players[3] == 0)
ok("threshold_curve: Spearman-Brown of 1 is 1", isTRUE(all.equal(tc$curve$r_sb[1], 1)))

# 8. On-floor overlap and groups
team <- rep("T", 10)
P <- matrix(c("a", "b", "c", "d", "e"), nrow = 10, ncol = 5, byrow = TRUE)
P[10, 5] <- "f"                       # e sits once; f plays one possession
ov <- onfloor_overlap(team, P, min_share = 0.9, min_poss = 5L)
ok("overlap: f below the possession minimum is ignored", !any(c(ov$player_a, ov$player_b) == "f"))
ok("overlap: a-e share 9 of e's 9 possessions (100%)",
   any(ov$player_a == "a" & ov$player_b == "e" & ov$share_of_smaller == 1))
ok("overlap: all 10 pairs of a..e listed", nrow(ov) == 10)
ov2 <- onfloor_overlap(team, P, min_share = 0.9, min_poss = 50L)
ok("overlap: nobody over the minimum -> empty frame", nrow(ov2) == 0)
g <- overlap_groups(c("a", "b", "x"), c("b", "c", "y"))
gn <- overlap_groups(c(1628369, 1628401), c(1628401, 202331))
ok("overlap_groups: numeric NBA ids are treated as ids, not positions", length(gn) == 1 && length(gn[[1]]) == 3)
ovn <- onfloor_overlap(team, matrix(c(1, 2, 3, 4, 5), nrow = 10, ncol = 5, byrow = TRUE), 0.9, 5L)
ok("overlap: numeric ids come back as character ids", nrow(ovn) == 10 && is.character(ovn$player_a))
ok("overlap_groups: a-b-c and x-y", length(g) == 2 && identical(g[[1]], c("a", "b", "c")) && identical(g[[2]], c("x", "y")))

cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
