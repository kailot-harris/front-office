# ==============================================================================
# tests/test_team_shot_quality.R
#
# Rolling shot quality on both ends for the Momentum Board (front-office#327, MB-3),
# on small hand-built inputs (no cache needed):
#   1. attempts from play-by-play: RS-1 zones, shot type, defence, free throws out
#   2. zone x shot-type rates use the shot-charts empirical-Bayes rule
#   3. xefg / actual / gap and the interval (method and level)
#   4. shrinkage rule 1: xefg (both ends) -> the team's own season xefg (5 and 10 only)
#   5. shrinkage rule 2: defensive gap -> zero
#   6. shrinkage rule 3: offensive gap -> the team's own season offensive gap
#   7. shrinkage never narrows the interval
#   8. no gap rank when the interval includes zero, and the reading says so in words
#   9. payload shape: four windows, both ends, every field; missing play-by-play -> null
#
# Usage: Rscript tests/test_team_shot_quality.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L
ok <- function(label, cond) {
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}
near <- function(a, b, tol = 1e-9) isTRUE(all(abs(a - b) < tol))

env <- new.env(parent = globalenv())
for (f in c("defensive_onoff.R", "team_shot_defence.R", "team_shot_quality.R")) {
  sys.source(file.path(REPO_ROOT, "R", f), envir = env)
}

# Team-game frame in tsq_attach() shape. Per game: attempts n, actual numerator a,
# expected numerator x, variance numerator v, on each end.
mk_games <- function(team, off, def, start = as.Date("2026-10-20"), complete = TRUE) {
  k <- nrow(off)
  data.frame(team = team, game_id = paste0(team, seq_len(k)), game_date = start + seq_len(k) - 1L,
             off_n = off$n, off_a = off$a, off_x = off$x, off_v = off$v,
             def_n = def$n, def_a = def$a, def_x = def$x, def_v = def$v,
             tsq_complete = complete, stringsAsFactors = FALSE)
}
# k games with constant per-game numbers.
const <- function(k, n, a, x, v = n * 0.3) data.frame(n = rep(n, k), a = rep(a, k), x = rep(x, k), v = rep(v, k))

cat("\n1. attempts from play-by-play\n")
pbp <- data.frame(
  game_id = "g1", team_id = c("1", "1", "2", "2", "1"), home_team_id = "1", away_team_id = "2",
  shooting_play = TRUE, season_type = 2,
  type_text = c("Driving Layup Shot", "Jump Shot", "Jump Shot", "Free Throw - 1 of 2", "Dunk Shot"),
  scoring_play = c(TRUE, FALSE, TRUE, TRUE, TRUE), points_attempted = c(2, 3, 3, 1, 2),
  # ESPN raw feet: hoop at (25, 1.25). Rim, corner 3, above-the-break 3, FT, rim.
  coordinate_x_raw = c(25, 2, 25, 25, 25), coordinate_y_raw = c(2, 3, 28, 15, 1.5),
  shot_family = c("layup", "jump_shot", "jump_shot", NA, "dunk"), stringsAsFactors = FALSE)
s <- env$tsq_shots(pbp)
ok("free throws are dropped", nrow(s) == 4L)
ok("zones are RS-1's classify_shot_zone", identical(s$zone, c("rim", "corner_3", "above_break_3", "rim")))
ok("shot type is the play-by-play shot family", identical(s$shot_type, c("layup", "jump_shot", "jump_shot", "dunk")))
ok("the defence is the other team in the game", identical(s$defense_team_id, c("2", "2", "1", "2")))
ok("value is points attempted", identical(s$value, c(2L, 3L, 3L, 2L)))

cat("\n2. zone x shot-type rates (shot-charts empirical Bayes)\n")
sh <- data.frame(zone = c(rep("rim", 10), rep("rim", 30)), shot_type = c(rep("dunk", 10), rep("layup", 30)),
                 made = c(rep(TRUE, 9), FALSE, rep(TRUE, 15), rep(FALSE, 15)), stringsAsFactors = FALSE)
cells <- env$tsq_cell_rates(sh)
zr <- 24 / 40
dunk <- cells[cells$shot_type == "dunk", ]
ok("cell rate = (makes + 15 x zone rate) / (attempts + 15)", near(dunk$rate, (9 + 15 * zr) / (10 + 15)))
ok("zone rate is the zone's league make rate", near(dunk$zone_rate, zr))
sh$p <- env$tsq_expected_rate(sh, cells)
ok("each attempt gets its cell's rate", near(sh$p[1], dunk$rate) && near(sh$p[40], cells$rate[cells$shot_type == "layup"]))

cat("\n3. xefg, actual, gap and the interval\n")
r <- env$tsq_end_raw(n = 100, a = 55, x = 52, v = 30)
ok("xefg = expected numerator / attempts", near(r$xefg, 0.52))
ok("actual = actual numerator / attempts", near(r$actual, 0.55))
ok("gap = actual - xefg", near(r$gap, 0.03))
ok("se = sqrt(sum w^2 p (1 - p)) / attempts", near(r$se, sqrt(30) / 100))
ok("interval level is 95% (z = 1.96)", env$TSQ_INTERVAL_LEVEL == 0.95 && env$TSQ_INTERVAL_Z == 1.96)

# Two teams, 20 games. Team A: hot recent offence, opponents hot recently.
# Season A offence: games 1-15 gap 0, games 16-20 gap +0.10 -> season gap +0.025.
offA <- rbind(const(15, 100, 50, 50), const(5, 100, 60, 50))
defA <- rbind(const(15, 100, 52, 52), const(5, 100, 60, 52))
offB <- const(20, 100, 53, 53); defB <- const(20, 100, 53, 53)
g <- rbind(mk_games("AAA", offA, defA), mk_games("BBB", offB, defB))
season <- env$tsq_window_frame(g, NA_integer_)
f5 <- env$tsq_window_frame(g, 5L, season)
f18 <- env$tsq_window_frame(g, 18L, season)
a5 <- f5[f5$team == "AAA", ]; aS <- season[season$team == "AAA", ]
M <- env$TSQ_PRIOR_WEIGHT; n5 <- 500

cat("\n4. rule 1: xefg -> the team's own season xefg, both ends\n")
# Make the window's shot mix differ from the season's so the rule is visible.
g2 <- g; g2$off_x[g2$team == "AAA" & g2$game_id %in% paste0("AAA", 16:20)] <- 56
g2$def_x[g2$team == "AAA" & g2$game_id %in% paste0("AAA", 16:20)] <- 48
s2 <- env$tsq_window_frame(g2, NA_integer_); w2 <- env$tsq_window_frame(g2, 5L, s2)
a2 <- w2[w2$team == "AAA", ]; as2 <- s2[s2$team == "AAA", ]
ok("offence xefg = (n x window + 15 x season) / (n + 15)",
   near(a2$off_xefg, (n5 * 0.56 + M * as2$off_xefg_raw) / (n5 + M)))
ok("defence xefg = (n x window + 15 x season) / (n + 15)",
   near(a2$def_xefg, (n5 * 0.48 + M * as2$def_xefg_raw) / (n5 + M)))
ok("shrunk xefg lies between the window value and the season value (both ends)",
   a2$off_xefg < 0.56 && a2$off_xefg > as2$off_xefg_raw && a2$def_xefg > 0.48 && a2$def_xefg < as2$def_xefg_raw)
w10 <- env$tsq_window_frame(g2, 10L, s2)
ok("the 10-game window is shrunk too", !near(w10$off_xefg[w10$team == "AAA"], w10$off_xefg_raw[w10$team == "AAA"]))

cat("\n5. rule 2: defensive gap -> zero\n")
ok("defensive gap raw over the last 5 = +0.08", near(a5$def_gap_raw, 0.08))
ok("defensive gap = n x raw / (n + 15) (target zero)", near(a5$def_gap, n5 * 0.08 / (n5 + M)))
ok("defensive gap target is zero, not the season defensive gap",
   a5$def_gap_target == 0 && !near(aS$def_gap_raw, 0))

cat("\n6. rule 3: offensive gap -> the team's own season offensive gap\n")
ok("season offensive gap = +0.025", near(aS$off_gap_raw, 0.025))
ok("offensive gap = (n x raw + 15 x season gap) / (n + 15)",
   near(a5$off_gap, (n5 * 0.10 + M * 0.025) / (n5 + M)))
ok("offensive gap target is the season offensive gap", near(a5$off_gap_target, 0.025))

cat("\n   18-game and season windows are not shrunk\n")
a18 <- f18[f18$team == "AAA", ]
ok("18-game values equal the measured ones", near(a18$off_gap, a18$off_gap_raw) && near(a18$def_gap, a18$def_gap_raw) &&
   near(a18$off_xefg, a18$off_xefg_raw))
ok("season values equal the measured ones", near(aS$def_gap, aS$def_gap_raw))

cat("\n7. shrinkage never narrows the interval\n")
ok("5-game interval width = 2 x 1.96 x the unshrunk se",
   near(a5$def_gap_high - a5$def_gap_low, 2 * 1.96 * a5$def_se) && near(a5$def_se, sqrt(5 * 30) / n5))
ok("interval is centred on the shrunk gap", near((a5$off_gap_high + a5$off_gap_low) / 2, a5$off_gap))

cat("\n8. no gap rank when the interval includes zero\n")
# BBB: gap 0 -> interval includes zero. AAA last 5: gap +0.10 at se ~0.024 -> excludes zero.
b5 <- f5[f5$team == "BBB", ]
ok("an interval including zero is flagged", isTRUE(b5$off_includes_zero))
ok("and its gap has no rank", is.na(b5$off_gap_rank) && is.na(b5$def_gap_rank))
ok("an interval excluding zero keeps its rank", isTRUE(!a5$off_includes_zero) && a5$off_gap_rank == 1L)
ok("xefg is still ranked for both teams", all(!is.na(f5$off_xefg_rank)) && all(!is.na(f5$def_xefg_rank)))
ok("the reading says so in words", identical(env$tsq_reading(0.01, TRUE, "defence"), "not distinguishable from expected"))
ok("readings outside zero name the direction",
   identical(env$tsq_reading(0.05, FALSE, "offence"), "making more than expected") &&
   identical(env$tsq_reading(-0.05, FALSE, "defence"), "opponents making less than expected"))
ok("defence xefg rank 1 = the lowest allowed",
   { ff <- env$tsq_window_frame(g2, 5L, s2); ff$def_xefg_rank[which.min(ff$def_xefg)] == 1L })

cat("\n9. payload\n")
cells_df <- data.frame(key = "rim|dunk", zone = "rim", shot_type = "dunk", attempts = 10L, made = 9L,
                       zone_rate = 0.6, rate = 0.7, stringsAsFactors = FALSE)
pl <- env$tsq_payload(g, cells_df, c(5L, 10L, 18L), c(AAA = "Alpha", BBB = "Beta"), default_window = 18L)
b <- pl$block
ok("four windows", identical(b$windows, c("5", "10", "18", "season")))
fields <- c("xefg", "actual_efg", "gap", "gap_low", "gap_high")
ok("every team has every field on both ends in every window",
   all(vapply(b$windows, function(k) all(vapply(b$by_window[[k]]$rows, function(r)
     all(vapply(fields, function(fl) !is.null(r$offence[[fl]]) && !is.null(r$defence[[fl]]), logical(1))), logical(1))), logical(1))))
ok("5 and 10 are marked shrunk, 18 and season are not",
   isTRUE(b$by_window[["5"]]$shrunk) && isTRUE(b$by_window[["10"]]$shrunk) &&
   !isTRUE(b$by_window[["18"]]$shrunk) && !isTRUE(b$by_window$season$shrunk))
rb <- Filter(function(r) r$team == "BBB", b$by_window[["5"]]$rows)[[1]]
ok("an interval including zero publishes gap_rank null with the reason",
   is.null(rb$offence$gap_rank) && grepl("includes zero", rb$offence$null_reasons$gap_rank))
ok("the methods state all three shrinkage rules",
   grepl("toward zero", pl$methods$shrinkage$defensive_gap) && grepl("season offensive gap", pl$methods$shrinkage$offensive_gap) &&
   grepl("season expected eFG", pl$methods$shrinkage$xefg))
ok("the methods state the interval method and level", pl$methods$interval$level == 0.95 && nzchar(pl$methods$interval$method))
gm <- g; gm$tsq_complete[gm$team == "BBB" & gm$game_id == "BBB20"] <- FALSE
gm[gm$game_id == "BBB20", c("off_n", "off_a", "off_x", "off_v")] <- NA
pm <- env$tsq_payload(gm, cells_df, c(5L, 10L, 18L), c(AAA = "Alpha", BBB = "Beta"))
rm5 <- Filter(function(r) r$team == "BBB", pm$block$by_window[["5"]]$rows)[[1]]
ok("missing play-by-play leaves values null with a reason",
   is.null(rm5$offence$gap) && is.null(rm5$offence$xefg) && grepl("play-by-play missing", rm5$offence$null_reasons$row))
terms <- "\\b(bet|bets|betting|wager|stake|moneyline|parlay|spread|spreads|sportsbook|bookmaker|vig|gambling)\\b|over/under"
txt <- paste(unlist(pl$methods), unlist(lapply(b$by_window, function(w) unlist(w$rows))), collapse = " ")
ok("no betting terms in the block or its methods", !grepl(terms, txt, ignore.case = TRUE))

cat(sprintf("\n%s: %d failure(s)\n", if (failures == 0L) "OK" else "FAILED", failures))
if (failures > 0L) quit(status = 1L)
