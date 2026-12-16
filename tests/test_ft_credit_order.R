# NBA_analytics#525: points from free throws belong to the lineup on the floor
# when the foul was committed. Small hand-built play sequences, one per case.
# Usage: Rscript tests/test_ft_credit_order.R
.n <- 0L; .f <- 0L
ok <- function(cond, label) {
  .n <<- .n + 1L
  if (isTRUE(cond)) cat("  PASS", label, "\n") else { .f <<- .f + 1L; cat("  FAIL", label, "\n") }
}
root <- if (file.exists("stint_clock_utils.R")) "." else ".."
source(file.path(root, "pbp_cache_utils.R"))
source(file.path(root, "stint_clock_utils.R"))
source(file.path(root, "build_rotation_events.R"))

# one row: id | type | actor | other | clock seconds left | points scored (home)
r <- function(id, type, a1 = NA, a2 = NA, clock = 600, pts = 0, period = 1)
  data.frame(id = id, type_text = type, athlete_id_1 = a1, athlete_id_2 = a2,
             clock_minutes = clock %/% 60, clock_seconds = clock %% 60, pts = pts,
             period_number = period, stringsAsFactors = FALSE)
game <- function(...) {
  g <- rbind(...)
  g$game_id <- "g1"; g$game_play_number <- seq_len(nrow(g))
  g$home_score <- cumsum(g$pts); g$away_score <- 0
  g$scoring_play <- g$pts > 0; g$shooting_play <- grepl("Free Throw|Shot", g$type_text)
  g$score_value <- g$pts
  g$order_index <- seq_len(nrow(g))
  g
}
ids <- function(g) apply_ft_credit_order(g)$id
swap <- function(id, inn, out, clock = 600, period = 1) r(id, "Substitution", inn, out, clock, 0, period)
ft <- function(id, k, n, who = "h1", pts = 1, clock = 600, label = "") 
  r(id, sprintf("Free Throw - %s%d of %d", label, k, n), who, NA, clock, pts)

cat("-- two-shot trip\n")
g <- game(r("foul", "Shooting Foul", "a1"), swap("s0", "a6", "a1"), ft("f1", 1, 2), swap("s1", "a7", "a2"), ft("f2", 2, 2), r("x", "Jump Shot", "a6", clock = 580))
ok(identical(ids(g), c("foul", "f1", "f2", "s0", "s1", "x")), "subs after the foul and between free throws take effect after the last one")
o <- apply_ft_credit_order(g)
ok(identical(o$game_play_number, 1:6) && identical(o$home_score, c(0, 1, 2, 2, 2, 2)), "play numbers follow the new order and moved rows carry the running score")
ok(identical(ft_credit_play_number(g), c(1L, 4L, 2L, 5L, 3L, 6L)), "credit_play maps each original row to its new number")
ok(identical(ids(o), o$id), "applying the rule twice changes nothing")
g <- game(swap("s0", "a6", "a1"), r("foul", "Shooting Foul", "a2"), ft("f1", 1, 2), ft("f2", 2, 2), swap("s1", "a7", "a3"))
ok(identical(ids(g), g$id), "subs before the foul or after the last free throw stay put")

cat("-- and-one\n")
g <- game(r("shot", "Jump Shot", "h1", pts = 2), r("foul", "Shooting Foul", "a1"), r("to", "Full Timeout"), swap("s", "a6", "a1"), ft("f1", 1, 1))
ok(identical(ids(g), c("shot", "foul", "to", "f1", "s")), "sub moves after the single free throw, past a timeout")

cat("-- three shots, timeout inside the trip\n")
g <- game(r("foul", "Shooting Foul", "a1"), ft("f1", 1, 3), r("to", "Full Timeout"), swap("s", "a6", "a1"), ft("f2", 2, 3), ft("f3", 3, 3))
ok(identical(ids(g), c("foul", "f1", "to", "f2", "f3", "s")), "sub moves after 3 of 3")

cat("-- technical\n")
g <- game(r("tech", "Technical Foul", "a1"), swap("s", "h6", "h2"), ft("t", 1, 1, "h1"), r("x", "Jump Shot", "h6", clock = 580))
g$type_text[g$id == "t"] <- "Free Throw - Technical"
ok(identical(ids(g), c("tech", "t", "s", "x")), "technical free throw stays with the lineup at the technical")
g$athlete_id_1[g$id == "t"] <- "h6"
ok(identical(ids(g), g$id), "a player subbed in to shoot it was on the floor: his sub stays")

cat("-- flagrant and clear path\n")
for (lab in c("Flagrant ", "Clear Path ")) {
  g <- game(r("foul", paste0(trimws(lab), " Foul"), "a1"), ft("f1", 1, 2, label = lab), swap("s", "a6", "a1"), ft("f2", 2, 2, label = lab))
  ok(identical(ids(g), c("foul", "f1", "f2", "s")), paste(trimws(lab), "trip"))
}

cat("-- injured shooter replaced\n")
g <- game(r("foul", "Shooting Foul", "a1"), swap("inj", "h6", "h1"), swap("s", "a6", "a1"), ft("f1", 1, 2, "h6"), ft("f2", 2, 2, "h6"))
ok(identical(ids(g), c("foul", "inj", "f1", "f2", "s")), "the replacement shooter's sub stays, the other moves")

cat("-- missed last free throw, lane violation, rebound\n")
g <- game(r("foul", "Shooting Foul", "a1"), ft("f1", 1, 2), r("lane", "Lane", "a2"), swap("s", "a6", "a1"), ft("f2", 2, 2, pts = 0), r("reb", "Defensive Rebound", "a6"))
ok(identical(ids(g), c("foul", "f1", "lane", "f2", "s", "reb")), "the rebound comes after the substitution (new lineup)")

cat("-- cases left in feed order\n")
g <- game(r("foul", "Double Personal Foul", "a1", "h1"), swap("s", "a6", "a1"), r("x", "Jump Shot", "a6"))
ok(identical(ids(g), g$id), "double foul with no free throws")
g <- game(r("foul", "Shooting Foul", "a1"), ft("f1", 1, 2), swap("s", "a6", "a1"), r("x", "Jump Shot", "a6"))
ok(identical(ids(g), g$id), "no last free throw logged")
g <- game(r("foul", "Shooting Foul", "a1"), ft("f1", 1, 2), swap("s", "a6", "a1", clock = 600), ft("f2", 2, 2, clock = 598))
ok(identical(ids(g), g$id), "sub at a different clock from the last free throw (minutes never move)")
g <- game(r("foul", "Shooting Foul", "a1", period = 1), ft("f1", 1, 2), r("end", "End Period"), swap("s", "a6", "a1", period = 2), r("f2", "Free Throw - 2 of 2", "h1", period = 2))
ok(identical(ids(g), g$id), "a trip cut by a period end is not joined across periods")

cat("-- join: rebound of a missed free throw stays with the new lineup\n")
g <- game(r("foul", "Shooting Foul", "a1"), ft("f1", 1, 2), swap("s", "a6", "a1"), ft("f2", 2, 2, pts = 0), r("reb", "Defensive Rebound", "a2"))
o <- apply_ft_credit_order(g)
side <- setNames(c(rep(TRUE, 5), rep(FALSE, 6)), c(paste0("h", 1:5), paste0("a", 1:6)))
ev <- classify_game_events(o, side)
st <- do.call(rbind, lapply(1:2, function(k) data.frame(
  stint_key = paste0("g1-1-", k), period = 1, start_clock = c(0, 120)[k], end_clock = c(120, 720)[k],
  first_play = c(1, 4)[k], last_play = c(3, 5)[k],
  player_id = c(paste0("h", 1:5), if (k == 1) paste0("a", 1:5) else paste0("a", 2:6)),
  is_home = c(rep(TRUE, 5), rep(FALSE, 5)))))
j <- join_events_to_stints(ev, st)
ok(identical(j$stint_key[j$kind == "fta"], c("g1-1-1", "g1-1-1")), "both free throws with the lineup at the foul")
ok(identical(j$stint_key[j$kind == "dreb"], "g1-1-2"), "the rebound with the new lineup")

cat("-- a one-shot free throw inside a longer trip\n")
g <- game(r("foul", "Shooting Foul", "a1"), ft("f1", 1, 3), ft("f2", 2, 3), swap("s", "a6", "a1"), r("dt", "Delay Technical"), ft("t", 1, 1, "h2"), ft("f3", 3, 3))
ok(identical(ids(g), c("foul", "f1", "f2", "dt", "t", "f3", "s")), "a delay technical logged as 1 of 1 does not cut the three-shot trip")

cat("-- flagrant foul logged before an and-one\n")
g <- game(r("sf", "Shooting Foul", "a1"), r("fl", "Flagrant Foul Type 2", "h1"), ft("one", 1, 1, "h2"), swap("s", "h6", "h1"),
          ft("f1", 1, 2, "a2", label = "Flagrant "), ft("f2", 2, 2, "a2", label = "Flagrant "))
ok(identical(ids(g), c("sf", "fl", "one", "f1", "f2", "s")), "the flagrant trip reaches back past the and-one to its own foul")

cat("-- zero-length stint with a bench technical\n")
sk <- data.frame(stint_key = c("k1", "k2", "k3"), period = 1, start_clock = c(0, 100, 100), end_clock = c(100, 100, 200), net_points = c(0, 1, 0))
five <- function(last) list(home = c(paste0("h", 1:4), last), away = paste0("a", 1:5))
fv <- list(k1 = five("h5"), k2 = five("h6"), k3 = five("h6"))
zev <- data.frame(stint_key = "k2", player_id = c("bench", "h6"), assist_id = NA_character_, is_home = TRUE,
                  kind = c("foul", "fta"), ft_rule = TRUE)
ok(identical(merge_zero_length_stints(sk, zev, fv)$members[[2]], c("k3", "k2")), "the foul by a player off the floor does not decide where the free throw goes")
zev$ft_rule <- FALSE
ok(identical(merge_zero_length_stints(sk, zev, fv)$members[[1]], c("k1", "k2")), "older data merges as before")

cat("-- minutes follow the clock of each substitution\n")
g <- game(r("foul", "Shooting Foul", "a1", clock = 261), swap("s", "a6", "a1", clock = 261), ft("f", 1, 1, clock = 261), swap("s2", "a7", "a2", clock = 243),
          r("x", "Jump Shot", "a6", clock = 242), r("y", "Defensive Rebound", "h1", clock = 242), r("z", "Jump Shot", "h2", clock = 232),
          r("w", "Defensive Rebound", "a7", clock = 232), r("u", "Jump Shot", "a3", clock = 220), r("v", "Jump Shot", "h3", clock = 210))
g$game_date <- "2026-12-01"; g$season <- 2027; g$home_team_abbrev <- "NY"; g$away_team_abbrev <- "BOS"
roster <- data.frame(player_id = c(paste0("h", 1:5), paste0("a", 1:7)), is_home = rep(c(TRUE, FALSE), c(5, 7)),
                     starter = c(rep(TRUE, 10), FALSE, FALSE), team = rep(c("NYK", "BOS"), c(5, 7)))
st <- extract_game_stints(g, roster)
on <- function(p) sum(st$minutes[st$player_id == p])
ok(isTRUE(all.equal(on("a1"), (720 - 261) / 60)) && isTRUE(all.equal(on("a2"), (720 - 243) / 60)),
   "a moved substitution does not drag a later one back to its clock")

cat("-- substitution run loop\n")
# the moved substitution is the first row of its run; a later one follows directly
run_g <- function(clock_na = FALSE) {
  g <- game(r("foul", "Shooting Foul", "a1", clock = 261), swap("s", "a6", "a1", clock = 261), ft("f", 1, 1, clock = 261),
            swap("s2", "a7", "a2", clock = 243), r("x", "Jump Shot", "a6", clock = 242), r("y", "Defensive Rebound", "h1", clock = 242),
            r("z", "Jump Shot", "h2", clock = 232), r("w", "Defensive Rebound", "a7", clock = 232),
            r("u", "Jump Shot", "a3", clock = 220), r("v", "Jump Shot", "h3", clock = 210))
  if (clock_na) g$clock_minutes[g$id == "s2"] <- g$clock_seconds[g$id == "s2"] <- NA
  g$game_date <- "2026-12-01"; g$season <- 2027; g$home_team_abbrev <- "NY"; g$away_team_abbrev <- "BOS"
  g
}
st <- extract_game_stints(run_g(), roster)
ok(identical(ids(run_g())[3:4], c("s", "s2")) && isTRUE(all.equal(on("a1"), (720 - 261) / 60)) &&
   isTRUE(all.equal(on("a2"), (720 - 243) / 60)), "a moved substitution first in its run keeps its own clock")
st <- extract_game_stints(run_g(TRUE), roster)
ok(isTRUE(all.equal(on("a1"), (720 - 261) / 60)) && isTRUE(all.equal(on("a2"), (720 - 261) / 60)),
   "a substitution with no clock takes the previous row's clock, without error")

cat("-- which games the rule applies to\n")
d <- game(r("foul", "Shooting Foul", "a1"), ft("f1", 1, 2), swap("s", "a6", "a1"), ft("f2", 2, 2))
d$order_index[2] <- d$order_index[1]
ok(identical(ids(d), d$id) && !pbp_has_play_order(d$order_index), "duplicate order_index: nothing moves, as in the reorder step")
d$order_index <- seq_len(4); d$game_play_number[2] <- 1L
ok(identical(ft_credit_play_number(d), d$game_play_number), "duplicate play numbers: nothing moves")

cat("-- data without order_index is left as it was\n")
g <- game(r("foul", "Shooting Foul", "a1"), ft("f1", 1, 2), swap("s", "a6", "a1"), ft("f2", 2, 2))
old <- g; old$order_index <- NULL
ok(identical(ids(old), old$id) && identical(ft_credit_play_number(old), old$game_play_number), "no order_index column: nothing moves")
g$order_index[2] <- NA
ok(identical(ids(g), g$id), "a game with any missing order_index: nothing moves")

cat(sprintf("\n%d checks, %d failed\n", .n, .f))
if (.f) quit(status = 1)
