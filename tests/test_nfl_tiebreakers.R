# ==============================================================================
# tests/test_nfl_tiebreakers.R - the tie-breaking procedure in nfl_tiebreakers.R
# (NFL_analytics#540). Offline; no cache needed.
#   One club advances per tie-break; all the others then start again at step 1.
#   Clubs from different divisions, three or more: head-to-head counts only as a
#   sweep (one club beat all the others, or lost to all of them).
#   Clubs from one division, three or more: best record in games among the clubs.
#   Two clubs: best record in games between them.
# Run: Rscript tests/test_nfl_tiebreakers.R
# ==============================================================================
failures <- 0L
ok <- function(label, cond, detail = NULL) {
  if (isTRUE(cond)) cat(sprintf("[PASS] %s\n", label))
  else { cat(sprintf("[FAIL] %s%s\n", label, if (is.null(detail)) "" else paste0(" -- ", detail))); failures <<- failures + 1L }
}
root_dir <- if (file.exists("config.R")) getwd() else normalizePath("..", winslash = "/")
setwd(root_dir)
suppressPackageStartupMessages({ library(dplyr); source("config.R"); source("nfl_tiebreakers.R") })

schedule <- function(away, away_score, home, home_score) {
  data.frame(season = CURRENT_SEASON, game_type = "REG", home_team = home, away_team = away,
             home_score = as.integer(home_score), away_score = as.integer(away_score), stringsAsFactors = FALSE)
}
# "A>B" = A beat B, "A=B" = they tied.
results <- function(...) {
  x <- c(...)
  p <- strsplit(x, "[>=]")
  tied <- grepl("=", x, fixed = TRUE)
  schedule(vapply(p, `[`, "", 1L), ifelse(tied, 17L, 24L), vapply(p, `[`, "", 2L), 17L)
}
order_is <- function(label, sch, group, expected, resolve = resolve_wildcard_ties) {
  t <- build_tiebreak_data(sch)
  # Every input order must give the same answer.
  got <- unique(lapply(list(group, rev(group), sort(group)), resolve, game_log = t$game_log, records = t$records))
  ok(label, length(got) == 1L && identical(got[[1]], expected),
     sprintf("expected %s, got %s", paste(expected, collapse = " "),
             paste(vapply(got, paste, "", collapse = " "), collapse = " | ")))
}

# ---- 2014 NFC: three division winners at 12-4 ----
# Every regular-season game of the three clubs (nflverse schedules): away, points, home, points.
# Dallas beat Seattle, Seattle beat Green Bay, Dallas and Green Bay did not meet: no sweep. The next
# step, conference record, gives Seattle 10-2, Green Bay 9-3, Dallas 8-4, the order they were seeded.
nfc_2014 <- utils::read.table(text = "
GB 16 SEA 36
SF 28 DAL 17
DAL 26 TEN 10
NYJ 24 GB 31
SEA 21 SD 30
DAL 34 STL 31
DEN 20 SEA 26
GB 7 DET 19
GB 38 CHI 17
NO 17 DAL 38
HOU 17 DAL 20
MIN 10 GB 42
SEA 27 WAS 17
DAL 30 SEA 23
GB 27 MIA 24
CAR 17 GB 38
NYG 21 DAL 31
SEA 26 STL 28
GB 23 NO 44
SEA 13 CAR 9
WAS 20 DAL 17
ARI 28 DAL 17
OAK 24 SEA 30
CHI 14 GB 55
DAL 31 JAX 17
NYG 17 SEA 38
PHI 20 GB 53
SEA 20 KC 24
ARI 3 SEA 19
DAL 31 NYG 28
GB 24 MIN 21
NE 21 GB 26
PHI 33 DAL 10
SEA 19 SF 3
ATL 37 GB 43
DAL 41 CHI 28
SEA 24 PHI 14
DAL 38 PHI 27
GB 13 BUF 21
SF 7 SEA 17
GB 20 TB 3
IND 7 DAL 42
SEA 35 ARI 6
DAL 44 WAS 17
DET 20 GB 30
STL 6 SEA 20
", col.names = c("away", "away_score", "home", "home_score"), stringsAsFactors = FALSE)
sch_2014 <- schedule(nfc_2014$away, nfc_2014$away_score, nfc_2014$home, nfc_2014$home_score)
rec <- build_tiebreak_data(sch_2014)$records
ok("TB-1 the 2014 games hold all 16 of each club, 12-4 each",
   all(rec$wins[rec$team %in% c("SEA", "GB", "DAL")] == 12L) && all(rec$games_played[rec$team %in% c("SEA", "GB", "DAL")] == 16L))
order_is("TB-2 2014 NFC: no sweep, so Seattle, Green Bay, Dallas", sch_2014, c("DAL", "GB", "SEA"), c("SEA", "GB", "DAL"))

# ---- Made-up cases. DAL, GB, CAR, SEA are from the four NFC divisions. ----
# Conference games against clubs outside the tie set the conference records:
# SEA 3-0, CAR 2-1, GB 1-2, DAL 0-3, so conference record alone gives SEA, CAR, GB, DAL.
others <- c("SEA>ARI", "SEA>LA", "SEA>SF", "CAR>ATL", "CAR>NO", "TB>CAR", "GB>CHI", "DET>GB", "MIN>GB",
            "NYG>DAL", "PHI>DAL", "WAS>DAL")
four <- c("CAR", "DAL", "GB", "SEA")

order_is("TB-3 a sweep decides first place against conference record",
         results(others, "DAL>GB", "DAL>SEA"), c("DAL", "GB", "SEA"), c("DAL", "SEA", "GB"))
order_is("TB-4 a sweep decides first place only; the others start again, with no sweep among them",
         results(others, "DAL>SEA", "DAL>CAR", "DAL>GB", "GB>SEA"), four, c("DAL", "SEA", "CAR", "GB"))
order_is("TB-5 a club that lost to all the others is last; the rest start again, with no sweep among them",
         results(others, "DAL>SEA", "CAR>SEA", "GB>SEA", "DAL>CAR"), four, c("CAR", "GB", "DAL", "SEA"))
order_is("TB-6 clubs that have not all met, no sweep: conference record decides",
         results(others, "GB>SEA", "SEA>DAL"), c("DAL", "GB", "SEA"), c("SEA", "GB", "DAL"))
order_is("TB-7 one of the clubs met neither of the others: conference record decides",
         results(others, "GB>DAL"), c("DAL", "GB", "SEA"), c("SEA", "GB", "DAL"))
order_is("TB-8 four clubs all met, no sweep: the better record among them does not count",
         results(others, "SEA>NO", "SEA>CAR", "GB>SEA", "DAL>SEA", "CAR>GB", "CAR>DAL", "GB>DAL"), four,
         c("SEA", "CAR", "GB", "DAL"))
order_is("TB-9 a tied game is not a win, so there is no sweep",
         results(others, "DAL>GB", "DAL=SEA"), c("DAL", "GB", "SEA"), c("SEA", "DAL", "GB"))
order_is("TB-10 two clubs left go back to head-to-head between the two",
         results(others, "SEA>DAL", "SEA>GB", "DAL>GB"), c("DAL", "GB", "SEA"), c("SEA", "DAL", "GB"))
order_is("TB-11 two clubs: head-to-head still decides",
         results(others, "DAL>SEA"), c("DAL", "SEA"), c("DAL", "SEA"))

# ---- One division, three clubs: the league's list says best record among the clubs, not a sweep ----
# Among the three: PHI 3-1, NYG 2-2, DAL 1-3. Division records are 3-3 each, and NYG has the best
# conference record, so NYG would come first if this step were skipped for want of a sweep.
order_is("TB-12 one division: best record in games among the clubs decides without a sweep",
         results("PHI>NYG", "NYG>PHI", "PHI>DAL", "PHI>DAL", "NYG>DAL", "DAL>NYG",
                 "WAS>PHI", "WAS>PHI", "NYG>WAS", "WAS>NYG", "DAL>WAS", "DAL>WAS", "NYG>CHI"),
         c("DAL", "NYG", "PHI"), c("PHI", "NYG", "DAL"), resolve_division_ties)

# ---- One club advances, then the others start again at step 1 ----
# 2004 NFC, the last two places: the Rams (LA here), New Orleans and Minnesota at 8-8. All regular-season
# games of the three (nflverse schedules, with today's club codes). Conference records are 7-5, 6-6 and 5-7. The Rams advance on
# theirs; the other two then go back to head-to-head, and Minnesota had won at New Orleans.
nfc_2004 <- utils::read.table(text = "
ARI 10 LA 17
DAL 17 MIN 35
SEA 21 NO 7
MIN 16 PHI 27
SF 27 NO 30
LA 17 ATL 34
CHI 22 MIN 27
NO 28 LA 25
NO 10 ARI 34
LA 24 SF 14
MIN 34 HOU 28
LA 33 SEA 27
TB 20 NO 17
MIN 38 NO 31
TB 21 LA 28
NO 31 LV 26
LA 14 MIA 31
TEN 3 MIN 20
NYG 34 MIN 13
MIN 28 IND 31
NE 40 LA 22
NO 17 LAC 43
KC 20 NO 27
MIN 31 GB 34
SEA 12 LA 23
DEN 34 NO 13
DET 19 MIN 22
LA 17 BUF 37
JAX 16 MIN 27
NO 21 ATL 24
LA 17 GB 45
CAR 32 NO 21
MIN 14 CHI 24
SF 6 LA 16
NO 27 DAL 13
SEA 27 MIN 23
LA 7 CAR 20
MIN 28 DET 27
NO 21 TB 17
LA 7 ARI 31
ATL 13 NO 26
GB 34 MIN 31
PHI 7 LA 20
MIN 18 WAS 21
NO 21 CAR 18
NYJ 29 LA 32
", col.names = c("away", "away_score", "home", "home_score"), stringsAsFactors = FALSE)
sch_2004 <- schedule(nfc_2004$away, nfc_2004$away_score, nfc_2004$home, nfc_2004$home_score)
rec <- build_tiebreak_data(sch_2004)$records
ok("TB-13 the 2004 games hold all 16 of each club, 8-8 each",
   all(rec$wins[rec$team %in% c("LA", "MIN", "NO")] == 8L) && all(rec$games_played[rec$team %in% c("LA", "MIN", "NO")] == 16L))
order_is("TB-14 2004 NFC: the Rams advance, then Minnesota over New Orleans on head-to-head",
         sch_2004, c("LA", "MIN", "NO"), c("LA", "MIN", "NO"))

# Head-to-head among the three is 2-2 each; against WAS, PHI is 2-0, DAL 1-1, NYG 0-2. PHI wins on
# division record. NYG then beats DAL, having won both of their games.
order_is("TB-15 one division: the second place goes back to head-to-head between the two left",
         results("PHI>NYG", "PHI>NYG", "NYG>DAL", "NYG>DAL", "DAL>PHI", "DAL>PHI",
                 "PHI>WAS", "PHI>WAS", "DAL>WAS", "WAS>DAL", "WAS>NYG", "WAS>NYG"),
         c("DAL", "NYG", "PHI"), c("PHI", "NYG", "DAL"), resolve_division_ties)

# SEA and LA share a division and SEA beat LA. LA waits until SEA is placed, then is compared with GB,
# which has the better conference record (1-2 against 0-1).
order_is("TB-16 a held-back division rival is compared again, not placed right behind its rival",
         results(others), c("GB", "LA", "SEA"), c("SEA", "GB", "LA"))
order_is("TB-17 a held-back division rival can still win the next place",
         results(others, "LA>GB"), c("GB", "LA", "SEA"), c("SEA", "LA", "GB"))

# GB has played no conference game, so conference record cannot compare the three. Strength of victory
# can: GB beat KC (1-1), the clubs the others beat are 0-1. SEA then beats DAL on conference record.
order_is("TB-18 early season: a step that one of the clubs has no figure for is skipped",
         results("SEA>ARI", "NYG>DAL", "DAL>BUF", "GB>KC", "KC>LV"), c("DAL", "GB", "SEA"), c("GB", "SEA", "DAL"))

cat(sprintf("\n=== NFL Tiebreakers Summary: %d failure(s) ===\n", failures))
if (failures > 0L) quit(status = 1L)
