# ==============================================================================
# tests/test_three_point_fouls.R - R/three_point_fouls.R on a small synthetic
# game: free-throw parsing, trip grouping, the fouled-three rule (and-one with
# a clock gap, a flagrant typed as technical, a lone FT after a flopping
# technical), points on the trip, and flagrant-foul linking.
#
# Usage: Rscript tests/test_three_point_fouls.R
# ==============================================================================

REPO_ROOT <- local({
  args <- commandArgs(trailingOnly = FALSE)
  f <- sub("^--file=", "", args[grepl("^--file=", args)])
  base <- if (length(f) == 1L) dirname(normalizePath(f)) else getwd()
  if (basename(base) == "tests") normalizePath(file.path(base, ".."), winslash = "/", mustWork = FALSE)
  else normalizePath(base, winslash = "/", mustWork = FALSE)
})

failures <- 0L
checks   <- 0L
ok <- function(label, cond) {
  checks <<- checks + 1L
  if (isTRUE(cond)) cat(sprintf("  PASS  %s\n", label))
  else { failures <<- failures + 1L; cat(sprintf("  FAIL  %s\n", label)) }
}

source(file.path(REPO_ROOT, "R", "live_possession.R"))
source(file.path(REPO_ROOT, "R", "three_point_fouls.R"))

# ---- tpf_parse_ft ----
p <- tpf_parse_ft(c("Free Throw - Flagrant 2 of 3", "Free Throw - 1 of 1", "Free Throw - Technical",
                    "Free Throw - Clear Path 1 of 2", "Jump Shot"))
ok("parse: flagrant k/n", p$ft_kind[1] == "flagrant" && p$ft_k[1] == 2L && p$ft_n[1] == 3L)
ok("parse: regular 1 of 1", p$ft_kind[2] == "regular" && p$ft_n[2] == 1L)
ok("parse: technical has no n", p$ft_kind[3] == "technical" && is.na(p$ft_n[3]))
ok("parse: clear path", p$ft_kind[4] == "clear_path")
ok("parse: non-FT", !p$is_ft[5] && is.na(p$ft_kind[5]))
ok("clock seconds", identical(tpf_clock_seconds(c("4:47", "0:35.5", "12:00")), c(287, 35.5, 720)))

# ---- synthetic game: H = home (team 1), A = away (team 2) ----
row <- function(type, text, clock, team, athlete, scoring = FALSE, value = 0, shooting = FALSE, period = 1L)
  data.frame(type_text = type, text = text, clock_display_value = clock, team_id = team,
             athlete_id_1 = athlete, athlete_name_1 = athlete, scoring_play = scoring,
             score_value = value, shooting_play = shooting, period_number = period,
             stringsAsFactors = FALSE)
plays <- rbind(
  # 1. and-one flagrant, clock 1 s apart: H1 makes three at 4:47, flagrant at 4:46, 1 of 1 made,
  #    then H2 makes a layup before A gets the ball: trip = 3 + 1 + 2 = 6.
  row("Jump Shot", "H1 makes 25-foot three point jumper", "4:47", "1", "H1", TRUE, 3, TRUE),
  row("Flagrant Foul Type 1", "A1 flagrant foul type 1", "4:46", "2", "A1"),
  row("Free Throw - Flagrant 1 of 1", "H1 makes free throw flagrant 1 of 1", "4:46", "1", "H1", TRUE, 1, TRUE),
  row("Layup Shot", "H2 makes layup", "4:30", "1", "H2", TRUE, 2, TRUE),
  row("Jump Shot", "A2 misses jumper", "4:10", "2", "A2", FALSE, 0, TRUE),
  row("Defensive Rebound", "H2 defensive rebound", "4:09", "1", "H2"),
  # 2. flagrant on a missed three, FTs typed technical (3 rows, no technical foul): 2 of 3 made,
  #    then H turns it over: trip = 2.
  row("Flagrant Foul Type 1", "A2 flagrant foul type 1", "3:50", "2", "A2"),
  row("Free Throw - Technical", "H3 makes technical free throw", "3:50", "1", "H3", TRUE, 1, TRUE),
  row("Free Throw - Technical", "H3 misses technical free throw", "3:50", "1", "H3", FALSE, 0, TRUE),
  row("Free Throw - Technical", "H3 makes technical free throw", "3:50", "1", "H3", TRUE, 1, TRUE),
  row("Bad Pass\nTurnover", "H3 bad pass turnover", "3:40", "1", "H3"),
  # 3. lone FT after a made three that follows a flopping technical, not a shooting foul.
  row("Jump Shot", "A1 makes 24-foot three point jumper", "3:20", "2", "A1", TRUE, 3, TRUE),
  row("Flopping Technical", "H1 flopping technical foul", "3:18", "1", "H1"),
  row("Free Throw - 1 of 1", "A1 makes free throw 1 of 1", "3:18", "2", "A1", TRUE, 1, TRUE),
  # 4. ordinary shooting foul on a missed three: 3 of 3 made, then the ball goes to H.
  row("Shooting Foul", "H2 shooting foul", "2:00", "1", "H2"),
  row("Free Throw - 1 of 3", "A3 makes free throw 1 of 3", "2:00", "2", "A3", TRUE, 1, TRUE),
  row("Free Throw - 2 of 3", "A3 makes free throw 2 of 3", "2:00", "2", "A3", TRUE, 1, TRUE),
  row("Free Throw - 3 of 3", "A3 makes free throw 3 of 3", "2:00", "2", "A3", TRUE, 1, TRUE),
  row("Jump Shot", "H1 misses jumper", "1:40", "1", "H1", FALSE, 0, TRUE),
  # 5. made two plus a regular and-one: not on a three.
  row("Layup Shot", "A1 makes layup", "1:20", "2", "A1", TRUE, 2, TRUE),
  row("Shooting Foul", "H3 shooting foul", "1:20", "1", "H3"),
  row("Free Throw - 1 of 1", "A1 misses free throw 1 of 1", "1:20", "2", "A1", FALSE, 0, TRUE),
  row("Defensive Rebound", "H1 defensive rebound", "1:20", "1", "H1"),
  # 6. flagrant 3-FT trip at the end of period 1; the next scoring play is in period 2.
  row("Flagrant Foul Type 1", "H2 flagrant foul type 1", "0:01", "1", "H2"),
  row("Free Throw - Flagrant 1 of 3", "A2 makes free throw flagrant 1 of 3", "0:01", "2", "A2", TRUE, 1, TRUE),
  row("Free Throw - Flagrant 2 of 3", "A2 makes free throw flagrant 2 of 3", "0:01", "2", "A2", TRUE, 1, TRUE),
  row("Free Throw - Flagrant 3 of 3", "A2 misses free throw flagrant 3 of 3", "0:01", "2", "A2", FALSE, 0, TRUE),
  row("Offensive Rebound", "A team rebound", "0:01", "2", "A2"),
  row("Layup Shot", "A2 makes layup", "11:40", "2", "A2", TRUE, 2, TRUE, period = 2L)
)
plays$game_id <- "G1"; plays$sequence_number <- seq_len(nrow(plays))
plays$home_team_id <- "1"; plays$away_team_id <- "2"
plays$game_date <- "2026-11-01"; plays$season_type <- 2L
plays <- rbind(plays, plays[1, ])          # a repeated row, dropped by tpf_prepare()

d <- tpf_prepare(plays)
ok("prepare: duplicate row dropped and counted", attr(d, "duplicates_dropped") == 1L && nrow(d) == nrow(plays) - 1L)
ok("prepare: stops on a missing column", inherits(try(tpf_prepare(plays[, -1]), silent = TRUE), "try-error"))

trips <- tpf_trips(d)
ok("trips: five numbered trips (flagrant 1 of 1, 1 of 1, 3 of 3, 1 of 1, flagrant 3)", nrow(trips) == 5L)
tt <- tpf_technical_typed_trips(d)
ok("technical-typed: one flagrant trip found", !is.null(tt) && nrow(tt) == 1L && tt$typed_technical && tt$ft_n == 3L && tt$ft_made == 2L)
trips <- rbind(trips, tt); trips <- trips[order(trips$first_row), ]
cls <- tpf_classify_trips(d, trips)
by_shooter <- function(a, kind) cls[d$athlete_id_1[cls$first_row] == a & cls$ft_kind == kind, ]
c1 <- by_shooter("H1", "flagrant"); c2 <- cls[cls$typed_technical, ]; c3 <- cls[d$clock_display_value[cls$first_row] == "3:18", ]
c4 <- by_shooter("A3", "regular"); c5 <- cls[d$clock_display_value[cls$first_row] == "1:20", ]
c6 <- by_shooter("A2", "flagrant")
ok("and-one 1 s after the made three: made3 under v2", c1$shot == "made3" && c1$on_three && c1$shot_clock_gap == 1)
ok("and-one 1 s after the made three: missed by v1", !c1$on_three_v1)
ok("and-one links the flagrant foul", d$type_text[c1$foul_row] == "Flagrant Foul Type 1")
ok("technical-typed flagrant: missed three under v2, not v1", c2$shot == "missed3" && c2$on_three && !c2$on_three_v1)
ok("lone FT after a flopping technical: not on a three under v2", !c3$on_three && is.na(c3$foul_row))
ok("ordinary 3-FT trip: missed three, shooting foul linked", c4$on_three && c4$on_three_v1 && d$type_text[c4$foul_row] == "Shooting Foul")
ok("made two and-one: not on a three", c5$shot == "made2" && !c5$on_three)

pts <- function(cl) {
  rows <- cl$first_row:cl$last_row
  rows <- rows[d$is_ft[rows] & d$athlete_id_1[rows] == d$athlete_id_1[cl$first_row]]
  start <- if (!is.na(cl$shot_row)) cl$shot_row else if (!is.na(cl$foul_row)) cl$foul_row else cl$first_row
  tpf_trip_points(d, start, rows)
}
p1 <- pts(c1); p2 <- pts(c2); p4 <- pts(c4); p6 <- pts(c6)
ok("points: made three + FT + layup = 6", p1$points == 6 && p1$points_after_fts == 2 && !p1$out_of_order)
ok("points: technical-typed trip counts its own FTs (2)", p2$points == 2 && p2$technical_points == 0)
ok("points: 3 of 3 then the ball goes over = 3", p4$points == 3)
ok("points: trip stops at the end of the period (2, not 4)", p6$points == 2 && d$period_number[p6$end_row] == 1L)

ff <- tpf_flagrant_fouls(d, cls)
ok("flagrant fouls: three found", nrow(ff) == 3L)
ok("flagrant fouls: the and-one flagrant links its trip", cls$first_row[ff$trip_index[1]] == c1$first_row)
ok("flagrant fouls: the technical-typed flagrant links its trip", cls$typed_technical[ff$trip_index[2]])

cat(sprintf("\n%d checks, %d failure(s).\n", checks, failures))
if (failures > 0L) quit(status = 1L)
cat("ALL CHECKS PASSED\n")
