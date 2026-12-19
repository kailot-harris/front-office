# ==============================================================================
# tests/test_home_by_state.R - R/home_by_state.R (NBA_analytics#564)
#
# Synthetic inputs only; no network, no cache.
# Usage: Rscript tests/test_home_by_state.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})
source(file.path(REPO_ROOT, "R", "home_by_state.R"))

failures <- 0L; checks <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

# fouls
ty <- c("Personal Foul", "Shooting Foul", "Offensive Foul", "Technical Foul", "Double Technical Foul",
        "Flagrant Foul Type 1", "Loose Ball Foul", "Jump Shot", NA, "Offensive Charge")
ok("personal fouls: foul types, not technicals", identical(hbs_is_personal_foul(ty),
   c(TRUE, TRUE, TRUE, FALSE, FALSE, TRUE, TRUE, FALSE, FALSE, TRUE)))
ok("free throws", identical(hbs_is_free_throw(c("Free Throw - 1 of 2", "Free Throw - Technical", "Jump Shot", NA)),
   c(TRUE, TRUE, FALSE, FALSE)))

# close and late
ok("close-late: Q4 5:00 margin 5", hbs_is_close_late(4, 300, -5))
ok("close-late: Q4 5:01 is not", !hbs_is_close_late(4, 301, 0))
ok("close-late: Q4 margin 6 is not", !hbs_is_close_late(4, 10, 6))
ok("close-late: OT any clock", hbs_is_close_late(5, 299.9 + 0, 3) && hbs_is_close_late(6, 300, 0))
ok("close-late: Q3 is not", !hbs_is_close_late(3, 10, 0))
ok("close-late: NA seconds in Q4 is not", !hbs_is_close_late(4, NA, 0))
ok("close-late: OT with NA seconds still late", hbs_is_close_late(5, NA, 2))
ok("close-late: NA margin is not", !hbs_is_close_late(5, 100, NA))

ok("start margin: after the start row", identical(hbs_start_margin(c(4, 4, 4), c(7, 7, NA), c(FALSE, TRUE, FALSE)), c(7, 4, 4)))
ok("quarter labels", identical(hbs_quarter_label(c(1, 4, 5, 7)), c("Q1", "Q4", "OT", "OT")))

# possession in progress
g <- c("a", "a", "a", "a", "a", "b", "b")
p <- c(1, 1, 1, 2, 2, 1, 1)
ip <- hbs_in_progress(g, p, c(2L, 2L, 5L, 6L))
ok("in progress: before any start is NA", is.na(ip[1]))
ok("in progress: carries within period", identical(ip[2:3], c(2L, 2L)))
ok("in progress: does not cross a period", is.na(ip[4]))
ok("in progress: new start in period 2", ip[5] == 5L)
ok("in progress: new game", identical(ip[6:7], c(6L, 6L)))

# play rows: a handover row belongs to the possession before it
pr <- hbs_play_row(g, p, ip, c(FALSE, TRUE, FALSE, FALSE, TRUE, TRUE, FALSE))
ok("play row: handover with no earlier possession is NA", is.na(pr[2]))
ok("play row: ordinary play uses possession in progress", pr[3] == 2L)
ok("play row: handover row goes to the previous possession", is.na(pr[5]) && is.na(pr[6]))
pr2 <- hbs_play_row(c("a", "a", "a"), c(1, 1, 1), c(1L, 1L, 3L), c(TRUE, FALSE, TRUE))
ok("play row: made basket row credited to earlier possession", identical(pr2, c(NA, 1L, 1L)))

# quarter-start margin
qm <- hbs_quarter_start_margin(c("a", "a", "a", "a", "b"), c(1, 1, 2, 3, 1), c(0, 2, 5, 9, 3), c(0, 0, 4, 4, 0))
ok("quarter start margins", identical(qm$margin, c(0, 2, 1, 0)) && identical(qm$period, c(1L, 2L, 3L, 1L)))

# per 100
ok("per100", isTRUE(all.equal(hbs_per100(110, 100, 100, 100), 10)))

# bootstrap weights: whole blocks move together, totals preserved
set.seed(1)
blk <- c("d1", "d1", "d2", "d3", "d3", "d3")
W <- hbs_boot_weights(blk, 50)
ok("weights: dims", identical(dim(W), c(50L, 6L)))
ok("weights: items in a block share a weight", all(W[, 1] == W[, 2]) && all(W[, 4] == W[, 6]))
ok("weights: block draws sum to number of blocks", all(W[, 1] + W[, 3] + W[, 4] == 3))
ok("q95 needs 10 values", all(is.na(hbs_q95(1:5))) && identical(length(hbs_q95(1:100)), 2L))

# ---- Look-ahead: the study's own statistics path, with a planted future season ----------
# Synthetic games for two "older" seasons and one "future" season, run through the same
# functions the study script calls (hbs_summarise_group, hbs_compare, hbs_team_rel,
# hbs_home_win) with the same seeds and row selection. Then the future season's outcomes are
# changed and everything is rerun: every older-season figure, interval and draw must be
# identical. The study tunes nothing (no fitted values), so this is the whole check.
set.seed(1)
teams <- c("AAA", "BBB", "CCC", "DDD")
mk_games <- function(season, n) {
  pr <- t(replicate(n, sample(teams, 2)))
  data.frame(game_id = paste0(season, sprintf("%04d", seq_len(n))), season = season, season_type = 2L,
             game_date = as.character(as.Date(sprintf("%d-11-01", season)) + seq_len(n) %/% 2),
             home_team_abbrev = pr[, 1], away_team_abbrev = pr[, 2], stringsAsFactors = FALSE)
}
Gs <- rbind(mk_games(2001L, 120), mk_games(2002L, 120), mk_games(2003L, 120))
cells <- c("Q1|drop", "GAME|drop", "GAME|keep", "CL|drop", "CL|keep", "REST|drop", "REST|keep")
vals <- c("n", "hp", "ap", "hpo", "apo", "hf", "af", "hpf", "apf", "hpf2", "apf2")
cn <- c("ALL::n", as.vector(outer(cells, vals, function(a, b) paste0(a, "::", b))))
Xs <- matrix(0, nrow(Gs), length(cn), dimnames = list(NULL, cn))
Xs[, "ALL::n"] <- 1
for (k in cells) {
  Xs[, paste0(k, "::n")] <- 1
  Xs[, paste0(k, "::hpo")] <- rpois(nrow(Gs), 20) + 1; Xs[, paste0(k, "::apo")] <- rpois(nrow(Gs), 20) + 1
  Xs[, paste0(k, "::hp")] <- rpois(nrow(Gs), 22); Xs[, paste0(k, "::ap")] <- rpois(nrow(Gs), 21)
  for (v in c("hf", "af", "hpf", "apf", "hpf2", "apf2")) Xs[, paste0(k, "::", v)] <- rpois(nrow(Gs), 4)
}
OLD <- c(2001L, 2002L); FUT <- 2003L
run_path <- function(X, G) {
  cell_names <- setdiff(unique(sub("::.*$", "", colnames(X))), "ALL")
  reg <- G$season_type == 2L
  groups <- list(older = which(reg & G$season %in% OLD), s2001 = which(reg & G$season == 2001L),
                 future = which(reg & G$season == FUT))
  res <- list()
  for (k in names(groups)) { set.seed(564L); res[[k]] <- hbs_summarise_group(X, G, groups[[k]], k, cell_names, 200, 300L) }
  ps <- list()
  for (s in OLD) { set.seed(564L + s); ps[[as.character(s)]] <- hbs_summarise_group(X, G, which(reg & G$season == s),
                                                                                   as.character(s), cell_names, 200, 300L, dates = FALSE)$table }
  ck <- intersect(c("CL|drop::per100", "GAME|drop::per100", "CL_minus_REST|drop::per100"), colnames(res$older$draws$game))
  list(res = res, ps = ps,
       cmp_old = hbs_compare(res, "s2001", "older", ck), cmp_fut = hbs_compare(res, "future", "older", ck),
       rel = hbs_team_rel(X, G, which(reg & G$season %in% OLD), "CL|drop", "cl", 564L, 3L, 0.7, 0.5),
       hw = hbs_home_win(X, groups$older))
}
a1 <- run_path(Xs, Gs)
Xf <- Xs; fut <- Gs$season == FUT
for (k in cells) { Xf[fut, paste0(k, "::hp")] <- Xf[fut, paste0(k, "::hp")] + 30; Xf[fut, paste0(k, "::hf")] <- 0 }
a2 <- run_path(Xf, Gs)
ok("look-ahead: future change does change the future group (test is live)",
   !identical(a1$res$future$table$estimate, a2$res$future$table$estimate))
ok("look-ahead: older-group table (estimates, both intervals, counts) unchanged",
   identical(a1$res$older$table, a2$res$older$table))
ok("look-ahead: older-group bootstrap draws unchanged", identical(a1$res$older$draws, a2$res$older$draws))
ok("look-ahead: single older season unchanged", identical(a1$res$s2001$table, a2$res$s2001$table))
ok("look-ahead: per-season tables unchanged", identical(a1$ps, a2$ps))
ok("look-ahead: older-vs-older comparison unchanged", identical(a1$cmp_old, a2$cmp_old))
ok("look-ahead: team reliability over older rows unchanged", identical(a1$rel, a2$rel) && !is.null(a1$rel$r))
ok("look-ahead: older home-win share unchanged", identical(a1$hw, a2$hw))
ok("look-ahead: within-group quarter comparison unchanged",
   identical(hbs_compare_within(a1$res$older, "older", "Q1|drop::per100", "GAME|drop::per100"),
             hbs_compare_within(a2$res$older, "older", "Q1|drop::per100", "GAME|drop::per100")))
ok("blocks: three block choices with counts", all(c("lo_team", "blocks_team", "verdict", "mde") %in% names(a1$res$older$table)) &&
   a1$res$older$table$blocks_team[1] == length(unique(paste(Gs$season, Gs$home_team_abbrev)[Gs$season %in% OLD])))
ok("verdict: all exclude / none / mixed", identical(hbs_verdict(c(1, 2), c(3, 4))$verdict, "beyond chance") &&
   identical(hbs_verdict(c(-1, -2), c(3, 4))$verdict, "cannot be told apart") &&
   identical(hbs_verdict(c(1, -2), c(3, 4))$verdict, "checks disagree") &&
   isTRUE(all.equal(hbs_verdict(c(-1, -2), c(1, 4))$mde, 2.8 * 3 / 1.96)))
ok("look-ahead: CL minus REST is CL minus REST", isTRUE(all.equal(
   a1$res$older$table$estimate[a1$res$older$table$key == "CL_minus_REST|drop::per100"],
   a1$res$older$table$estimate[a1$res$older$table$key == "CL|drop::per100"] -
   a1$res$older$table$estimate[a1$res$older$table$key == "REST|drop::per100"])))

cat(sprintf("\n%d checks, %d failures\n", checks, failures))
if (failures > 0) quit(status = 1)
